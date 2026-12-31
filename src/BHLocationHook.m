// BHLocationHook.m - 虚拟定位 Hook 实现（CoreLocation / MapKit）
//
// 设计红线：
//  1. 绝不 Hook -[CLLocation coordinate]
//  2. 绝不创建悬浮窗 / 额外 UIWindow
//  3. 未开启虚拟定位时，所有 Hook 入口即刻透传原 IMP（零行为副作用）
//  4. 沿继承链定位真正本地定义该 selector 的类，并以每类独立闭包捕获 origIMP（支持 KVO/子类继承且杜绝 super 递归栈溢出）
//  5. _Thread_local 重入守卫（带 @try/@finally）+ 插件自身 manager/mapView 白名单直接放行
//  6. 只 Hook 公开的 CoreLocation / MapKit 类，不碰微信私有定位类

#import "BHLocationHook.h"
#import "BHPluginConfig.h"
#import "BHLocationEngine.h"
#import "BHCoordTransform.h"
#import <CoreLocation/CoreLocation.h>
#import <MapKit/MapKit.h>
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <os/lock.h>
#import <math.h>
#import <stdlib.h>

// ============================================================
// MARK: - 全局状态
// ============================================================

static _Thread_local int BHLocationHookDepth = 0; // 重入守卫（线程局部）

static os_unfair_lock gHookLock = OS_UNFAIR_LOCK_INIT;
static NSMutableSet<NSString *> *gInstalledHookKeys = nil;

static os_unfair_lock gSetLock = OS_UNFAIR_LOCK_INIT;
static NSHashTable *gKnownManagers = nil;        // 调用过 setDelegate:/start* 的 manager
static NSHashTable *gUpdatingManagers = nil;     // 正在 startUpdatingLocation 的 manager
static NSHashTable *gSignificantManagers = nil;  // 正在显著位置变化的 manager
static NSHashTable *gInternalManagers = nil;     // 插件自身 manager
static NSHashTable *gInternalMapViews = nil;     // 插件自身 MKMapView

static IMP orig_setDelegate = NULL;
static IMP orig_location = NULL;
static IMP orig_startUpdatingLocation = NULL;
static IMP orig_stopUpdatingLocation = NULL;
static IMP orig_requestLocation = NULL;
static IMP orig_startMonitoringSignificant = NULL;
static IMP orig_stopMonitoringSignificant = NULL;
static IMP orig_userLocation_location = NULL;

static BOOL gForeground = YES;
static dispatch_source_t gPushTimer = nil; // 仅主线程访问

// 前向声明
static void BHPushAllOnMain(void);
static void BHUpdatePushTimerOnMain(void);

// ============================================================
// MARK: - 基础工具
// ============================================================

static void BHSetAdd(NSHashTable * __strong *tablePtr, id obj) {
    if (!obj) return;
    os_unfair_lock_lock(&gSetLock);
    if (!*tablePtr) *tablePtr = [NSHashTable weakObjectsHashTable];
    [*tablePtr addObject:obj];
    os_unfair_lock_unlock(&gSetLock);
}

static void BHSetRemove(NSHashTable * __strong *tablePtr, id obj) {
    if (!obj) return;
    os_unfair_lock_lock(&gSetLock);
    if (*tablePtr) [*tablePtr removeObject:obj];
    os_unfair_lock_unlock(&gSetLock);
}

static NSArray *BHSetSnapshot(NSHashTable *table) {
    os_unfair_lock_lock(&gSetLock);
    NSArray *arr = table ? [table allObjects] : @[];
    os_unfair_lock_unlock(&gSetLock);
    return arr ?: @[];
}

static NSUInteger BHSetCount(NSHashTable *table) {
    os_unfair_lock_lock(&gSetLock);
    NSUInteger c = table ? table.count : 0;
    os_unfair_lock_unlock(&gSetLock);
    return c;
}

static BOOL BHIsInternalLocationManager(id obj) {
    if (!obj) return NO;
    os_unfair_lock_lock(&gSetLock);
    BOOL inside = gInternalManagers ? [gInternalManagers containsObject:obj] : NO;
    os_unfair_lock_unlock(&gSetLock);
    return inside;
}

void BHMarkInternalLocationManager(id manager) {
    BHSetAdd(&gInternalManagers, manager);
}

void BHMarkInternalMapView(id mapView) {
    if (!mapView) return;
    os_unfair_lock_lock(&gSetLock);
    if (!gInternalMapViews) gInternalMapViews = [NSHashTable weakObjectsHashTable];
    [gInternalMapViews addObject:mapView];
    os_unfair_lock_unlock(&gSetLock);
}

/// 线程安全热开关：通过 BHLocationEngine 内部 os_unfair_lock 快照读取，避免后台线程裸读非原子配置。
static inline BOOL BHLocationSimulationActive(void) {
    return [BHLocationEngine sharedEngine].isSimulationActive;
}

/// 取当前模拟坐标；若引擎尚未按当前配置初始化（例如 App 冷启动后配置里已开启），惰性按配置重置锚点。
static inline CLLocation *BHTakeSyntheticLocation(void) {
    BHLocationEngine *engine = [BHLocationEngine sharedEngine];
    CLLocation *loc = [engine currentSyntheticLocation];
    if (!loc) {
        [engine resetAnchorToCurrentConfig];
        loc = [engine currentSyntheticLocation];
    }
    return loc;
}

// ============================================================
// MARK: - 继承链安全的本地方法查找与独立闭包 Hook
// ============================================================

static Method BHGetLocalMethodOnClass(Class cls, SEL selector) {
    if (!cls || !selector) return NULL;
    unsigned int count = 0;
    Method *methods = class_copyMethodList(cls, &count);
    Method found = NULL;
    if (methods) {
        for (unsigned int i = 0; i < count; i++) {
            if (sel_isEqual(method_getName(methods[i]), selector)) {
                found = methods[i];
                break;
            }
        }
        free(methods);
    }
    return found;
}

/// 沿继承链向上定位真正本地定义 selector 的类（兼容子类继承与 KVO 动态子类 NSKVONotifying_*）。
static Class BHFindDefiningClass(Class cls, SEL selector) {
    for (Class c = cls; c != Nil && c != [NSObject class]; c = class_getSuperclass(c)) {
        if (BHGetLocalMethodOnClass(c, selector) != NULL) {
            return c;
        }
    }
    return Nil;
}

BOOL BHInstallLocalInstanceHook(Class cls, SEL selector, IMP replacement, IMP *outOriginal) {
    if (!cls || !selector || !replacement) return NO;

    Class targetCls = BHFindDefiningClass(cls, selector);
    if (!targetCls) return NO;

    NSString *key = [NSString stringWithFormat:@"%p:%s", targetCls, sel_getName(selector)];
    os_unfair_lock_lock(&gHookLock);
    if (!gInstalledHookKeys) gInstalledHookKeys = [NSMutableSet set];
    if ([gInstalledHookKeys containsObject:key]) {
        os_unfair_lock_unlock(&gHookLock);
        return NO;
    }
    Method local = BHGetLocalMethodOnClass(targetCls, selector);
    if (!local) {
        os_unfair_lock_unlock(&gHookLock);
        return NO;
    }
    IMP orig = method_setImplementation(local, replacement);
    [gInstalledHookKeys addObject:key];
    os_unfair_lock_unlock(&gHookLock);

    if (outOriginal) *outOriginal = orig;
    return YES;
}

/// 为“真正定义 selector 的类”安装独立闭包 Hook：每个类直接捕获自己的 origIMP，
/// 即便父子类都实现了同一回调且子类调用 [super ...]，也绝不会发生递归栈溢出。
static BOOL BHInstallDefiningMethodHookWithBlock(Class cls, SEL selector, IMP (^factory)(IMP origIMP)) {
    if (!cls || !selector || !factory) return NO;

    Class targetCls = BHFindDefiningClass(cls, selector);
    if (!targetCls) return NO;

    NSString *key = [NSString stringWithFormat:@"%p:%s", targetCls, sel_getName(selector)];
    os_unfair_lock_lock(&gHookLock);
    if (!gInstalledHookKeys) gInstalledHookKeys = [NSMutableSet set];
    if ([gInstalledHookKeys containsObject:key]) {
        os_unfair_lock_unlock(&gHookLock);
        return NO;
    }
    Method local = BHGetLocalMethodOnClass(targetCls, selector);
    if (!local) {
        os_unfair_lock_unlock(&gHookLock);
        return NO;
    }
    IMP orig = method_getImplementation(local);
    IMP replacement = factory(orig);
    if (!replacement) {
        os_unfair_lock_unlock(&gHookLock);
        return NO;
    }
    method_setImplementation(local, replacement);
    [gInstalledHookKeys addObject:key];
    os_unfair_lock_unlock(&gHookLock);
    return YES;
}

// ============================================================
// MARK: - Delegate 动态 Hook 与带重入守卫的统一投递
// ============================================================

/// 直接向 delegate 投递模拟坐标（优先新 API，其次旧 API）。
static void BHSendDidUpdateToDelegate(id delegate, CLLocationManager *manager, CLLocation *fake) {
    if (!delegate || !fake) return;
    if ([delegate respondsToSelector:@selector(locationManager:didUpdateLocations:)]) {
        ((void (*)(id, SEL, CLLocationManager *, NSArray *))objc_msgSend)(
            delegate, @selector(locationManager:didUpdateLocations:), manager, @[fake]);
    } else if ([delegate respondsToSelector:@selector(locationManager:didUpdateToLocation:fromLocation:)]) {
        ((void (*)(id, SEL, CLLocationManager *, CLLocation *, CLLocation *))objc_msgSend)(
            delegate, @selector(locationManager:didUpdateToLocation:fromLocation:), manager, fake, nil);
    }
}

/// 统一投递入口：始终带 BHLocationHookDepth++/@finally 保护，避免触发自身 Hook 二次推进引擎或异常锁死。
static void BHDeliverSyntheticToDelegate(id delegate, CLLocationManager *manager, CLLocation *fake) {
    if (!delegate || !fake) return;
    BHLocationHookDepth++;
    @try {
        BHSendDidUpdateToDelegate(delegate, manager, fake);
    } @finally {
        BHLocationHookDepth--;
    }
}

static BOOL BHErrorIsLocationUnknown(NSError *error) {
    return error && [error.domain isEqualToString:kCLErrorDomain] && error.code == kCLErrorLocationUnknown;
}

static void BHInstallDelegateHooksForDelegate(id delegate) {
    if (!delegate) return;
    Class cls = object_getClass(delegate);
    if (!cls) return;

    SEL selModern = @selector(locationManager:didUpdateLocations:);
    BHInstallDefiningMethodHookWithBlock(cls, selModern, ^IMP(IMP origIMP) {
        void (*origFn)(id, SEL, CLLocationManager *, NSArray *) = (void (*)(id, SEL, CLLocationManager *, NSArray *))origIMP;
        return imp_implementationWithBlock(^(id receiver, CLLocationManager *manager, NSArray *locations) {
            if (!BHLocationSimulationActive() || BHLocationHookDepth > 0 || BHIsInternalLocationManager(manager)) {
                origFn(receiver, selModern, manager, locations);
                return;
            }
            CLLocation *fake = BHTakeSyntheticLocation();
            if (!fake) {
                origFn(receiver, selModern, manager, locations);
                return;
            }
            BHLocationHookDepth++;
            @try {
                origFn(receiver, selModern, manager, @[fake]);
            } @finally {
                BHLocationHookDepth--;
            }
        });
    });

    SEL selLegacy = @selector(locationManager:didUpdateToLocation:fromLocation:);
    BHInstallDefiningMethodHookWithBlock(cls, selLegacy, ^IMP(IMP origIMP) {
        void (*origFn)(id, SEL, CLLocationManager *, CLLocation *, CLLocation *) =
            (void (*)(id, SEL, CLLocationManager *, CLLocation *, CLLocation *))origIMP;
        return imp_implementationWithBlock(^(id receiver, CLLocationManager *manager, CLLocation *newLocation, CLLocation *oldLocation) {
            if (!BHLocationSimulationActive() || BHLocationHookDepth > 0 || BHIsInternalLocationManager(manager)) {
                origFn(receiver, selLegacy, manager, newLocation, oldLocation);
                return;
            }
            CLLocation *fake = BHTakeSyntheticLocation();
            if (!fake) {
                origFn(receiver, selLegacy, manager, newLocation, oldLocation);
                return;
            }
            BHLocationHookDepth++;
            @try {
                // 不泄露真实 oldLocation
                origFn(receiver, selLegacy, manager, fake, nil);
            } @finally {
                BHLocationHookDepth--;
            }
        });
    });

    SEL selFail = @selector(locationManager:didFailWithError:);
    BHInstallDefiningMethodHookWithBlock(cls, selFail, ^IMP(IMP origIMP) {
        void (*origFn)(id, SEL, CLLocationManager *, NSError *) =
            (void (*)(id, SEL, CLLocationManager *, NSError *))origIMP;
        return imp_implementationWithBlock(^(id receiver, CLLocationManager *manager, NSError *error) {
            if (!BHLocationSimulationActive() || BHLocationHookDepth > 0 || BHIsInternalLocationManager(manager)) {
                origFn(receiver, selFail, manager, error);
                return;
            }
            if (!BHErrorIsLocationUnknown(error)) {
                origFn(receiver, selFail, manager, error);
                return;
            }
            CLLocation *fake = BHTakeSyntheticLocation();
            if (!fake) {
                origFn(receiver, selFail, manager, error);
                return;
            }
            // 室内定位常见失败：吞掉 kCLErrorLocationUnknown，改为向上层补发模拟坐标
            BHDeliverSyntheticToDelegate(receiver, manager, fake);
        });
    });
}

// ============================================================
// MARK: - CoreLocation Hooks
// ============================================================

static void bh_setDelegate(CLLocationManager *self, SEL _cmd, id<CLLocationManagerDelegate> delegate) {
    if (!orig_setDelegate) return;
    if (!BHLocationSimulationActive() || BHIsInternalLocationManager(self)) {
        // 关闭态：零拦截，直接透传原实现
        ((void (*)(id, SEL, id))orig_setDelegate)(self, _cmd, delegate);
        if (!BHIsInternalLocationManager(self)) {
            // 仅做弱引用登记（不改变任何定位行为），用于运行期热开启时能为已存在的 manager 补挂 delegate Hook
            BHSetAdd(&gKnownManagers, self);
        }
        return;
    }
    if (delegate) {
        BHInstallDelegateHooksForDelegate(delegate);
        BHSetAdd(&gKnownManagers, self);
    }
    ((void (*)(id, SEL, id))orig_setDelegate)(self, _cmd, delegate);
}

static CLLocation *bh_location(CLLocationManager *self, SEL _cmd) {
    if (!orig_location) return nil;
    if (!BHLocationSimulationActive() || BHIsInternalLocationManager(self)) {
        return ((CLLocation *(*)(id, SEL))orig_location)(self, _cmd);
    }
    CLLocation *fake = BHTakeSyntheticLocation();
    if (fake) return fake;
    return ((CLLocation *(*)(id, SEL))orig_location)(self, _cmd);
}

static void bh_startUpdatingLocation(CLLocationManager *self, SEL _cmd) {
    if (!orig_startUpdatingLocation) return;
    ((void (*)(id, SEL))orig_startUpdatingLocation)(self, _cmd);
    if (BHIsInternalLocationManager(self)) return;

    BHSetAdd(&gKnownManagers, self);
    BHSetAdd(&gUpdatingManagers, self);
    if (!BHLocationSimulationActive()) return;

    BHInstallDelegateHooksForDelegate(self.delegate);
    __weak CLLocationManager *weakMgr = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        BHUpdatePushTimerOnMain();
        CLLocationManager *mgr = weakMgr;
        if (!mgr || !BHLocationSimulationActive() || BHIsInternalLocationManager(mgr)) return;
        CLLocation *fake = BHTakeSyntheticLocation();
        if (fake) BHDeliverSyntheticToDelegate(mgr.delegate, mgr, fake);
    });
}

static void bh_stopUpdatingLocation(CLLocationManager *self, SEL _cmd) {
    if (!orig_stopUpdatingLocation) return;
    ((void (*)(id, SEL))orig_stopUpdatingLocation)(self, _cmd);
    BHSetRemove(&gUpdatingManagers, self);
    dispatch_async(dispatch_get_main_queue(), ^{
        BHUpdatePushTimerOnMain();
    });
}

static void bh_requestLocation(CLLocationManager *self, SEL _cmd) {
    if (!orig_requestLocation) return;
    if (!BHLocationSimulationActive() || BHIsInternalLocationManager(self)) {
        ((void (*)(id, SEL))orig_requestLocation)(self, _cmd);
        return;
    }
    ((void (*)(id, SEL))orig_requestLocation)(self, _cmd);
    BHInstallDelegateHooksForDelegate(self.delegate);

    // 异步延迟 0.15 ~ 0.4 s 补发模拟坐标（即使真实单次定位一直没有回调也能收到结果）
    double delay = 0.15 + 0.25 * ((double)arc4random_uniform(1001) / 1000.0);
    __weak CLLocationManager *weakMgr = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        CLLocationManager *mgr = weakMgr;
        if (!mgr || !BHLocationSimulationActive() || BHIsInternalLocationManager(mgr)) return;
        CLLocation *fake = BHTakeSyntheticLocation();
        if (!fake) return;
        BHDeliverSyntheticToDelegate(mgr.delegate, mgr, fake);
    });
}

static void bh_startMonitoringSignificant(CLLocationManager *self, SEL _cmd) {
    if (!orig_startMonitoringSignificant) return;
    ((void (*)(id, SEL))orig_startMonitoringSignificant)(self, _cmd);
    if (BHIsInternalLocationManager(self)) return;

    BHSetAdd(&gKnownManagers, self);
    BHSetAdd(&gSignificantManagers, self);
    if (!BHLocationSimulationActive()) return;

    BHInstallDelegateHooksForDelegate(self.delegate);
    __weak CLLocationManager *weakMgr = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        BHUpdatePushTimerOnMain();
        CLLocationManager *mgr = weakMgr;
        if (!mgr || !BHLocationSimulationActive() || BHIsInternalLocationManager(mgr)) return;
        CLLocation *fake = BHTakeSyntheticLocation();
        if (fake) BHDeliverSyntheticToDelegate(mgr.delegate, mgr, fake);
    });
}

static void bh_stopMonitoringSignificant(CLLocationManager *self, SEL _cmd) {
    if (!orig_stopMonitoringSignificant) return;
    ((void (*)(id, SEL))orig_stopMonitoringSignificant)(self, _cmd);
    BHSetRemove(&gSignificantManagers, self);
    dispatch_async(dispatch_get_main_queue(), ^{
        BHUpdatePushTimerOnMain();
    });
}

// ============================================================
// MARK: - MapKit Hook (-[MKUserLocation location])
// ============================================================

/// 只放行属于插件内部 MKMapView 的 MKUserLocation；其它地图（微信聊天位置、朋友圈地图等）全部注入模拟坐标。
static BOOL BHIsUserLocationOfInternalMapView(MKUserLocation *userLocation) {
    if (!userLocation) return NO;
    // MKMapView 只能在主线程访问；非主线程保守返回 NO（走模拟）
    if (![NSThread isMainThread]) return NO;
    NSArray *maps = BHSetSnapshot(gInternalMapViews);
    if (maps.count == 0) return NO;
    for (id obj in maps) {
        if (![obj isKindOfClass:[MKMapView class]]) continue;
        MKMapView *map = (MKMapView *)obj;
        if (map.userLocation == userLocation) return YES;
    }
    return NO;
}

static CLLocation *bh_userLocation_location(MKUserLocation *self, SEL _cmd) {
    if (!orig_userLocation_location) return nil;
    if (!BHLocationSimulationActive() || BHIsUserLocationOfInternalMapView(self)) {
        return ((CLLocation *(*)(id, SEL))orig_userLocation_location)(self, _cmd);
    }
    CLLocation *fake = BHTakeSyntheticLocation();
    if (fake) return fake;
    return ((CLLocation *(*)(id, SEL))orig_userLocation_location)(self, _cmd);
}

// ============================================================
// MARK: - 主动推送（随机间隔 1.8 ~ 3.5 s，仅前台，同 tick 共享单次样本）
// ============================================================

static double BHRandomPushInterval(void) {
    return 1.8 + 0.001 * (double)arc4random_uniform(1701); // [1.8, 3.500]
}

static void BHPushAllOnMain(void) {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ BHPushAllOnMain(); });
        return;
    }
    if (!BHLocationSimulationActive()) return;
    NSMutableArray *all = [NSMutableArray array];
    [all addObjectsFromArray:BHSetSnapshot(gUpdatingManagers)];
    [all addObjectsFromArray:BHSetSnapshot(gSignificantManagers)];
    if (all.count == 0) return;

    // 每次 tick 仅推进一次状态机，所有活跃 manager 共享同一份一致的位置与速度样本
    CLLocation *sharedFake = BHTakeSyntheticLocation();
    if (!sharedFake) return;

    NSMutableSet *seen = [NSMutableSet set];
    for (id obj in all) {
        if (![obj isKindOfClass:[CLLocationManager class]]) continue;
        if ([seen containsObject:obj]) continue;
        [seen addObject:obj];
        CLLocationManager *mgr = (CLLocationManager *)obj;
        if (BHIsInternalLocationManager(mgr)) continue;
        BHDeliverSyntheticToDelegate(mgr.delegate, mgr, sharedFake);
    }
}

/// 仅在主线程调用。按当前状态（前台 + 模拟开启 + 存在活跃 manager）启动/停止/重排单次随机定时器。
static void BHUpdatePushTimerOnMain(void) {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ BHUpdatePushTimerOnMain(); });
        return;
    }
    BOOL hasManagers = (BHSetCount(gUpdatingManagers) + BHSetCount(gSignificantManagers)) > 0;
    BOOL need = gForeground && BHLocationSimulationActive() && hasManagers;
    if (!need) {
        if (gPushTimer) {
            dispatch_source_cancel(gPushTimer);
            gPushTimer = nil;
        }
        return;
    }
    if (!gPushTimer) {
        gPushTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
        if (!gPushTimer) return;
        dispatch_source_set_event_handler(gPushTimer, ^{
            BHPushAllOnMain();
            BHUpdatePushTimerOnMain(); // 重新评估状态并按新的随机间隔重排；不再需要则取消
        });
        dispatch_resume(gPushTimer);
    }
    // 单次触发：每次重排都换一个 1.8 ~ 3.5 s 的随机间隔，非固定周期
    double interval = BHRandomPushInterval();
    dispatch_source_set_timer(gPushTimer,
                              dispatch_time(DISPATCH_TIME_NOW, (int64_t)(interval * NSEC_PER_SEC)),
                              DISPATCH_TIME_FOREVER,
                              50 * NSEC_PER_MSEC);
}

static void BHSetupForegroundObservers(void) {
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserverForName:UIApplicationDidEnterBackgroundNotification
                    object:nil
                     queue:[NSOperationQueue mainQueue]
                usingBlock:^(NSNotification *note) {
        gForeground = NO;
        BHUpdatePushTimerOnMain();
    }];
    [nc addObserverForName:UIApplicationWillEnterForegroundNotification
                    object:nil
                     queue:[NSOperationQueue mainQueue]
                usingBlock:^(NSNotification *note) {
        gForeground = YES;
        BHUpdatePushTimerOnMain();
        if (BHLocationSimulationActive()) BHPushAllOnMain();
    }];
    [nc addObserverForName:UIApplicationDidBecomeActiveNotification
                    object:nil
                     queue:[NSOperationQueue mainQueue]
                usingBlock:^(NSNotification *note) {
        gForeground = YES;
        BHUpdatePushTimerOnMain();
    }];
}

// ============================================================
// MARK: - 对外入口
// ============================================================

void BHLocationHookNotifyLocationChanged(void) {
    [[BHLocationEngine sharedEngine] syncActiveStateFromConfig];
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ BHLocationHookNotifyLocationChanged(); });
        return;
    }
    // 热开启：为已存在的 manager 补挂 delegate 回调 Hook
    if (BHLocationSimulationActive()) {
        NSArray *known = BHSetSnapshot(gKnownManagers);
        for (id obj in known) {
            if (![obj isKindOfClass:[CLLocationManager class]]) continue;
            if (BHIsInternalLocationManager(obj)) continue;
            CLLocationManager *mgr = (CLLocationManager *)obj;
            BHInstallDelegateHooksForDelegate(mgr.delegate);
        }
    }
    BHUpdatePushTimerOnMain();
    if (BHLocationSimulationActive()) BHPushAllOnMain();
}

void BHInstallLocationHooks(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        [[BHLocationEngine sharedEngine] syncActiveStateFromConfig];
        Class clm = objc_getClass("CLLocationManager");
        if (clm) {
            BHInstallLocalInstanceHook(clm, @selector(setDelegate:), (IMP)bh_setDelegate, &orig_setDelegate);
            BHInstallLocalInstanceHook(clm, @selector(location), (IMP)bh_location, &orig_location);
            BHInstallLocalInstanceHook(clm, @selector(startUpdatingLocation), (IMP)bh_startUpdatingLocation, &orig_startUpdatingLocation);
            BHInstallLocalInstanceHook(clm, @selector(stopUpdatingLocation), (IMP)bh_stopUpdatingLocation, &orig_stopUpdatingLocation);
            BHInstallLocalInstanceHook(clm, @selector(requestLocation), (IMP)bh_requestLocation, &orig_requestLocation);
            BHInstallLocalInstanceHook(clm, @selector(startMonitoringSignificantLocationChanges), (IMP)bh_startMonitoringSignificant, &orig_startMonitoringSignificant);
            BHInstallLocalInstanceHook(clm, @selector(stopMonitoringSignificantLocationChanges), (IMP)bh_stopMonitoringSignificant, &orig_stopMonitoringSignificant);
        }
        Class mul = objc_getClass("MKUserLocation");
        if (mul) {
            BHInstallLocalInstanceHook(mul, @selector(location), (IMP)bh_userLocation_location, &orig_userLocation_location);
        }
        BHSetupForegroundObservers();

        // 默认前台；若 App 启动时已在后台则以后续通知为准
        dispatch_async(dispatch_get_main_queue(), ^{
            UIApplication *app = [UIApplication sharedApplication];
            gForeground = (app.applicationState != UIApplicationStateBackground);
            BHUpdatePushTimerOnMain();
        });
    });
}
