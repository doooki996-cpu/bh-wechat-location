// BHLocationEngine.m - 虚拟定位引擎（Objective-C 薄包装）
// 运动状态机/随机算法/物理参数全部位于纯 C 核心 BHLocationMotion（macOS 与 Windows 本机均可直接单测）；
// 本类负责：线程安全锁（os_unfair_lock）、调用核心、把样本封装为 CLLocation（iOS 15+ 完整公开构造器）。

#import "BHLocationEngine.h"
#import "BHCoordTransform.h"
#import "BHLocationMotion.h"
#import <os/lock.h>
#import <math.h>
#import <stdlib.h>
#import <unistd.h>
#import <TargetConditionals.h>
#if TARGET_OS_IPHONE
#import "BHPluginConfig.h"
#import "BHLocationHook.h"
#endif

typedef struct {
    os_unfair_lock lock;
    BHLocationMotionState motion;
    BOOL enabledSnapshot;
    BOOL hasSyncedConfig;
} BHEngineState;

static BHEngineState gEngine = { .lock = OS_UNFAIR_LOCK_INIT };

static CLLocation *bh_make_location(const BHLocationMotionSample *s) {
    NSDate *ts = [NSDate date];
    CLLocationCoordinate2D coord = CLLocationCoordinate2DMake(s->latitude, s->longitude);
    double courseAcc = -1.0;
    double speedAcc = 0.3;
    if (s->course >= 0.0) {
        courseAcc = 20.0;
        speedAcc = fmax(0.2, s->speed * 0.2);
    }
    if (@available(iOS 15.0, macOS 12.0, *)) {
        CLLocationSourceInformation *src = [[CLLocationSourceInformation alloc]
            initWithSoftwareSimulationState:NO andExternalAccessoryState:NO];
        return [[CLLocation alloc] initWithCoordinate:coord
                                             altitude:s->altitude
                                   horizontalAccuracy:s->horizontalAccuracy
                                     verticalAccuracy:s->verticalAccuracy
                                               course:s->course
                                       courseAccuracy:courseAcc
                                                speed:s->speed
                                        speedAccuracy:speedAcc
                                            timestamp:ts
                                           sourceInfo:src];
    }
    return [[CLLocation alloc] initWithCoordinate:coord
                                         altitude:s->altitude
                               horizontalAccuracy:s->horizontalAccuracy
                                 verticalAccuracy:s->verticalAccuracy
                                           course:s->course
                                            speed:s->speed
                                        timestamp:ts];
}

@implementation BHLocationEngine

+ (instancetype)sharedEngine {
    static BHLocationEngine *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[BHLocationEngine alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        os_unfair_lock_lock(&gEngine.lock);
        BHLocationMotionReset(&gEngine.motion, CACurrentMediaTime());
        os_unfair_lock_unlock(&gEngine.lock);
    }
    return self;
}

- (void)configureWithLatitude:(double)latitude
                    longitude:(double)longitude
                     altitude:(double)altitude
                         mode:(NSInteger)mode
                 radiusMeters:(double)radius
                     speedMps:(double)speed {
    BOOL valid = BHIsValidCoordinate(latitude, longitude);
    os_unfair_lock_lock(&gEngine.lock);
    if (!valid) {
        gEngine.motion.configured = false;
        os_unfair_lock_unlock(&gEngine.lock);
        return;
    }
    double now = CACurrentMediaTime();
    uint64_t seed = (uint64_t)(now * 1e9) ^ ((uint64_t)getpid() << 32) ^ 0x9E3779B97F4A7C15ULL;
    if (seed == 0) seed = 0xD1B54A32D192ED03ULL;
    BHLocationMotionConfigure(&gEngine.motion, latitude, longitude, altitude,
                              (int)mode, radius, speed, now, seed);
    os_unfair_lock_unlock(&gEngine.lock);
}

- (void)syncActiveStateFromConfig {
#if TARGET_OS_IPHONE
    BHPluginConfig *cfg = [BHPluginConfig sharedConfig];
    BOOL enabled = cfg.enableFakeLocation && cfg.fakeLocationConfigured &&
                   BHIsValidCoordinate(cfg.fakeLatitude, cfg.fakeLongitude);
    os_unfair_lock_lock(&gEngine.lock);
    gEngine.enabledSnapshot = enabled;
    gEngine.hasSyncedConfig = YES;
    os_unfair_lock_unlock(&gEngine.lock);
#endif
}

- (BOOL)isSimulationActive {
    os_unfair_lock_lock(&gEngine.lock);
    BOOL synced = gEngine.hasSyncedConfig;
    BOOL active = gEngine.enabledSnapshot;
    os_unfair_lock_unlock(&gEngine.lock);
#if TARGET_OS_IPHONE
    if (!synced) {
        [self syncActiveStateFromConfig];
        os_unfair_lock_lock(&gEngine.lock);
        active = gEngine.enabledSnapshot;
        os_unfair_lock_unlock(&gEngine.lock);
    }
#endif
    return active;
}

- (void)resetAnchorToCurrentConfig {
#if TARGET_OS_IPHONE
    BHPluginConfig *cfg = [BHPluginConfig sharedConfig];
    BOOL valid = cfg.fakeLocationConfigured && BHIsValidCoordinate(cfg.fakeLatitude, cfg.fakeLongitude);
    BOOL enabled = cfg.enableFakeLocation && valid;
    if (valid) {
        [self configureWithLatitude:cfg.fakeLatitude
                          longitude:cfg.fakeLongitude
                           altitude:cfg.fakeAltitude
                               mode:cfg.locationMoveMode
                       radiusMeters:cfg.wanderRadiusMeters
                           speedMps:cfg.wanderSpeedMps];
    } else {
        os_unfair_lock_lock(&gEngine.lock);
        gEngine.motion.configured = false;
        os_unfair_lock_unlock(&gEngine.lock);
    }
    os_unfair_lock_lock(&gEngine.lock);
    gEngine.enabledSnapshot = enabled;
    gEngine.hasSyncedConfig = YES;
    os_unfair_lock_unlock(&gEngine.lock);
#endif
}

- (CLLocation *)currentSyntheticLocation {
    return [self syntheticLocationAtMediaTime:CACurrentMediaTime()];
}

- (CLLocation *)syntheticLocationAtMediaTime:(CFTimeInterval)mediaTime {
    os_unfair_lock_lock(&gEngine.lock);
    BHLocationMotionSample sample;
    bool ok = BHLocationMotionAdvance(&gEngine.motion, mediaTime, &sample);
    if (!ok) {
        os_unfair_lock_unlock(&gEngine.lock);
        return nil;
    }
    CLLocation *loc = bh_make_location(&sample);
    os_unfair_lock_unlock(&gEngine.lock);
    return loc;
}

- (CLLocationCoordinate2D)targetCoordinate {
    os_unfair_lock_lock(&gEngine.lock);
    CLLocationCoordinate2D c = gEngine.motion.configured
        ? CLLocationCoordinate2DMake(gEngine.motion.targetLat, gEngine.motion.targetLng)
        : kCLLocationCoordinate2DInvalid;
    os_unfair_lock_unlock(&gEngine.lock);
    return c;
}

@end

#if TARGET_OS_IPHONE
static inline double BHEngineClamp(double v, double lo, double hi) {
    return v < lo ? lo : (v > hi ? hi : v);
}

BOOL BHShouldWarnForLargeJump(double lat, double lng, double *outDistanceMeters) {
    if (outDistanceMeters) *outDistanceMeters = 0.0;
    if (!BHIsValidCoordinate(lat, lng)) return NO;
    BHPluginConfig *cfg = [BHPluginConfig sharedConfig];
    if (!cfg.warnOnLargeJump) return NO;
    if (!cfg.fakeLocationConfigured || cfg.lastAppliedTime <= 0.0) return NO;
    if (!BHIsValidCoordinate(cfg.lastAppliedLat, cfg.lastAppliedLng)) return NO;
    double dist = BHDistanceMeters(CLLocationCoordinate2DMake(cfg.lastAppliedLat, cfg.lastAppliedLng),
                                   CLLocationCoordinate2DMake(lat, lng));
    if (outDistanceMeters) *outDistanceMeters = dist;
    return dist > 15000.0;
}

void BHApplyFakeLocation(double lat, double lng, double altitude, NSString *name) {
    if (!BHIsValidCoordinate(lat, lng)) return;
    BHPluginConfig *cfg = [BHPluginConfig sharedConfig];
    cfg.fakeLatitude = lat;
    cfg.fakeLongitude = lng;
    if (isfinite(altitude)) {
        cfg.fakeAltitude = BHEngineClamp(altitude, -1000.0, 12000.0);
    }
    NSString *clean = [name stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (clean.length == 0) clean = @"自定义位置";
    if (clean.length > 80) clean = [clean substringToIndex:80];
    cfg.fakeLocationName = clean;
    cfg.fakeLocationConfigured = YES;
    cfg.lastAppliedLat = lat;
    cfg.lastAppliedLng = lng;
    cfg.lastAppliedTime = [[NSDate date] timeIntervalSince1970];
    [cfg saveConfig];
    [[BHLocationEngine sharedEngine] resetAnchorToCurrentConfig];
    BHLocationHookNotifyLocationChanged();
}
#endif
