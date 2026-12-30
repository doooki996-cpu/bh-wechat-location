// BHPluginConfig.m - Plugin configuration implementation

#import "BHPluginConfig.h"
#import <objc/message.h>
#import <math.h>
#import "BHCoordTransform.h"

id BHGetService(Class cls) {
    if (!cls) return nil;
    @try {
        // 微信 8.0.79 / 8.0.80+ 核心机制：[[MMContext currentContext] getService:cls]
        Class ctxCls = NSClassFromString(@"MMContext");
        SEL getSvcSel = NSSelectorFromString(@"getService:");
        if (ctxCls) {
            SEL curSel = NSSelectorFromString(@"currentContext");
            if ([ctxCls respondsToSelector:curSel]) {
                id ctx = ((id(*)(id, SEL))objc_msgSend)(ctxCls, curSel);
                if (ctx && [ctx respondsToSelector:getSvcSel]) {
                    id svc = ((id(*)(id, SEL, Class))objc_msgSend)(ctx, getSvcSel, cls);
                    if (svc) return svc;
                }
                if (ctx && [ctx respondsToSelector:NSSelectorFromString(@"serviceCenter")]) {
                    id sc = ((id(*)(id, SEL))objc_msgSend)(ctx, NSSelectorFromString(@"serviceCenter"));
                    if (sc && [sc respondsToSelector:getSvcSel]) {
                        id svc = ((id(*)(id, SEL, Class))objc_msgSend)(sc, getSvcSel, cls);
                        if (svc) return svc;
                    }
                }
            }
            SEL activeSel = NSSelectorFromString(@"activeUserContext");
            if ([ctxCls respondsToSelector:activeSel]) {
                id actx = ((id(*)(id, SEL))objc_msgSend)(ctxCls, activeSel);
                if (actx && [actx respondsToSelector:getSvcSel]) {
                    id svc = ((id(*)(id, SEL, Class))objc_msgSend)(actx, getSvcSel, cls);
                    if (svc) return svc;
                }
            }
        }
        // 兼容旧版微信 (< 8.0.79)：[[MMServiceCenter defaultCenter] getService:cls]
        Class centerCls = NSClassFromString(@"MMServiceCenter");
        SEL defSel = NSSelectorFromString(@"defaultCenter");
        if (centerCls && [centerCls respondsToSelector:defSel]) {
            id center = ((id(*)(id, SEL))objc_msgSend)(centerCls, defSel);
            if (center && [center respondsToSelector:getSvcSel]) {
                return ((id(*)(id, SEL, Class))objc_msgSend)(center, getSvcSel, cls);
            }
        }
    } @catch (NSException *e) {}
    return nil;
}

UIImage *BHStyledIconImage(NSString *symbolName, UIColor *bgColor) {
    CGSize size = CGSizeMake(28.0, 28.0);
    UIGraphicsBeginImageContextWithOptions(size, NO, 0.0);
    UIBezierPath *path = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, size.width, size.height) cornerRadius:7.0];
    [bgColor ?: [UIColor systemGreenColor] setFill];
    [path fill];
    if (@available(iOS 13.0, *)) {
        UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:14.0 weight:UIImageSymbolWeightSemibold];
        UIImage *sym = [[UIImage systemImageNamed:symbolName withConfiguration:cfg] imageWithTintColor:[UIColor whiteColor] renderingMode:UIImageRenderingModeAlwaysOriginal];
        if (sym) {
            CGSize symSize = sym.size;
            CGRect rect = CGRectMake((size.width - symSize.width) * 0.5, (size.height - symSize.height) * 0.5, symSize.width, symSize.height);
            [sym drawInRect:rect];
        }
    }
    UIImage *result = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return [result imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
}

static NSString *BHHiddenUserLookupKey(void) {
    return @"BHHiddenUserLookup";
}

static BOOL BHIsThreadInsideHiddenUserLookup(void) {
    NSString *key = BHHiddenUserLookupKey();
    NSMutableDictionary *thread = [[NSThread currentThread] threadDictionary];
    return [thread[key] boolValue];
}

static void BHSetThreadInsideHiddenUserLookup(BOOL inside) {
    NSString *key = BHHiddenUserLookupKey();
    NSMutableDictionary *thread = [[NSThread currentThread] threadDictionary];
    if (inside) {
        thread[key] = @YES;
    } else {
        [thread removeObjectForKey:key];
    }
}

static inline double BHConfigClamp(double value, double lo, double hi) {
    if (!isfinite(value)) return lo;
    return value < lo ? lo : (value > hi ? hi : value);
}

@implementation BHPluginConfig

+ (instancetype)sharedConfig {
    static BHPluginConfig *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[BHPluginConfig alloc] init];
        [instance loadConfig];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        // 所有功能默认全部强制关闭 (NO)
        _enableCallKit          = NO;
        _enableSessionBox       = NO;
        _hideFriendList         = [NSMutableDictionary dictionary];
        _hideRoomList           = [NSMutableDictionary dictionary];
        _hidePassword           = @"123";
        _sessionBoxUnlocked     = NO;
        _hidePluginSettings     = NO;
        _showMessageBadge       = YES;
        _hideAllFavorites       = NO;
        _shakeToHide            = NO;
        _autoHangupVoip         = NO;
        _hangupDelay            = 0;
        _autoReplyHangup        = NO;
        _autoReplyDelay         = 0;
        _autoReplyContent       = @"等下在忙";
        _fakeNotification       = NO;
        _fakeNotifyTitle        = @"微信团队";
        _fakeNotifyContent      = @"[应用消息]";
        _customSound            = NO;
        _customSoundName        = @"NewMail";
        _enableAntiRevoke       = NO;
        _disableRevokeTip       = NO;
        _enableForwardMsg       = NO;
        _enableForwardVoice     = NO;
        _enableVoiceToText      = NO;
        _enableRoomVoiceToText  = NO;
        _enableChatVoiceToText  = NO;
        _enableHideTimelineIcon = NO;
        _enableBackgroundBlur   = NO;
        _enableQuickQuote       = NO;

        // 虚拟定位：默认全部关闭 / 安全默认值
        _enableFakeLocation     = NO;
        _fakeLocationConfigured = NO;
        _fakeLatitude           = 0.0;
        _fakeLongitude          = 0.0;
        _fakeAltitude           = 35.0;
        _fakeLocationName       = @"未设置位置";
        _locationMoveMode       = 0;       // 静止微漂移
        _wanderRadiusMeters     = 150.0;   // 20 ~ 2000
        _wanderSpeedMps         = 1.3;     // 0.5 ~ 12.0
        _warnOnLargeJump        = YES;     // > 15 km 跨距提醒
        _lastAppliedLat         = 0.0;
        _lastAppliedLng         = 0.0;
        _lastAppliedTime        = 0.0;
        _mapTileMode            = 0;       // Apple MapKit 原生
        _mapTileProvider        = 0;       // OSM
        _savedLocations         = [NSMutableArray array];
    }
    return self;
}

- (void)saveConfig {
    NSMutableDictionary *dict = [NSMutableDictionary dictionary];
    dict[@"enableCallKit"]          = @(self.enableCallKit);
    dict[@"enableSessionBox"]       = @(self.enableSessionBox);
    dict[@"hideFriendList"]         = self.hideFriendList ?: @{};
    dict[@"hideRoomList"]           = self.hideRoomList ?: @{};
    dict[@"hidePassword"]           = self.hidePassword ?: @"123";
    dict[@"hidePluginSettings"]     = @(self.hidePluginSettings);
    dict[@"showMessageBadge"]       = @(self.showMessageBadge);
    dict[@"hideAllFavorites"]       = @(self.hideAllFavorites);
    dict[@"shakeToHide"]            = @(self.shakeToHide);
    dict[@"autoHangupVoip"]         = @(self.autoHangupVoip);
    dict[@"hangupDelay"]            = @(self.hangupDelay);
    dict[@"autoReplyHangup"]        = @(self.autoReplyHangup);
    dict[@"autoReplyDelay"]         = @(self.autoReplyDelay);
    dict[@"autoReplyContent"]       = self.autoReplyContent ?: @"等下在忙";
    dict[@"fakeNotification"]       = @(self.fakeNotification);
    dict[@"fakeNotifyTitle"]        = self.fakeNotifyTitle ?: @"微信团队";
    dict[@"fakeNotifyContent"]      = self.fakeNotifyContent ?: @"[应用消息]";
    dict[@"customSound"]            = @(self.customSound);
    dict[@"customSoundName"]        = self.customSoundName ?: @"NewMail";
    dict[@"enableAntiRevoke"]       = @(self.enableAntiRevoke);
    dict[@"disableRevokeTip"]       = @(self.disableRevokeTip);
    dict[@"enableForwardMsg"]       = @(self.enableForwardMsg);
    dict[@"enableForwardVoice"]     = @(self.enableForwardVoice);
    dict[@"enableVoiceToText"]      = @(self.enableVoiceToText);
    dict[@"enableRoomVoiceToText"]  = @(self.enableRoomVoiceToText);
    dict[@"enableChatVoiceToText"]  = @(self.enableChatVoiceToText);
    dict[@"enableHideTimelineIcon"] = @(self.enableHideTimelineIcon);
    dict[@"enableBackgroundBlur"]   = @(self.enableBackgroundBlur);
    dict[@"enableQuickQuote"]       = @(self.enableQuickQuote);

    // 虚拟定位
    dict[@"enableFakeLocation"]     = @(self.enableFakeLocation);
    dict[@"fakeLocationConfigured"] = @(self.fakeLocationConfigured);
    dict[@"fakeLatitude"]           = @(isfinite(self.fakeLatitude) ? self.fakeLatitude : 0.0);
    dict[@"fakeLongitude"]          = @(isfinite(self.fakeLongitude) ? self.fakeLongitude : 0.0);
    dict[@"fakeAltitude"]           = @(isfinite(self.fakeAltitude) ? self.fakeAltitude : 35.0);
    dict[@"fakeLocationName"]       = self.fakeLocationName ?: @"未设置位置";
    dict[@"locationMoveMode"]       = @(self.locationMoveMode);
    dict[@"wanderRadiusMeters"]     = @(self.wanderRadiusMeters);
    dict[@"wanderSpeedMps"]         = @(self.wanderSpeedMps);
    dict[@"warnOnLargeJump"]        = @(self.warnOnLargeJump);
    dict[@"lastAppliedLat"]         = @(self.lastAppliedLat);
    dict[@"lastAppliedLng"]         = @(self.lastAppliedLng);
    dict[@"lastAppliedTime"]        = @(self.lastAppliedTime);
    dict[@"mapTileMode"]            = @(self.mapTileMode);
    dict[@"mapTileProvider"]        = @(self.mapTileProvider);
    dict[@"savedLocations"]         = self.savedLocations ?: @[];
    [[NSUserDefaults standardUserDefaults] setObject:dict forKey:kBHConfigKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

- (void)loadConfig {
    // 清理旧版本可能存留的配置缓存
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:@"com.bh.wechat.plugin.config"];
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:@"com.bh.wechat.plugin.config.v2"];
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:@"com.bh.wechat.plugin.config.v3"];
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:@"com.bh.wechat.plugin.config.v4"];
    
    NSDictionary *dict = [[NSUserDefaults standardUserDefaults] dictionaryForKey:kBHConfigKey];
    if (!dict) {
        // 初次加载：严格保持全为 NO
        return;
    }

    if (dict[@"enableCallKit"])          self.enableCallKit          = [dict[@"enableCallKit"] boolValue];
    if (dict[@"enableSessionBox"])       self.enableSessionBox       = [dict[@"enableSessionBox"] boolValue];
    if (dict[@"hideFriendList"])         self.hideFriendList         = [dict[@"hideFriendList"] mutableCopy];
    if (dict[@"hideRoomList"])           self.hideRoomList           = [dict[@"hideRoomList"] mutableCopy];
    if (dict[@"hidePassword"])           self.hidePassword           = dict[@"hidePassword"];
    if (dict[@"hidePluginSettings"])     self.hidePluginSettings     = [dict[@"hidePluginSettings"] boolValue];
    if (dict[@"showMessageBadge"])       self.showMessageBadge       = [dict[@"showMessageBadge"] boolValue];
    if (dict[@"hideAllFavorites"])       self.hideAllFavorites       = [dict[@"hideAllFavorites"] boolValue];
    if (dict[@"shakeToHide"])            self.shakeToHide            = [dict[@"shakeToHide"] boolValue];
    if (dict[@"autoHangupVoip"])         self.autoHangupVoip         = [dict[@"autoHangupVoip"] boolValue];
    if (dict[@"hangupDelay"])            self.hangupDelay            = [dict[@"hangupDelay"] integerValue];
    if (dict[@"autoReplyHangup"])        self.autoReplyHangup        = [dict[@"autoReplyHangup"] boolValue];
    if (dict[@"autoReplyDelay"])         self.autoReplyDelay         = [dict[@"autoReplyDelay"] integerValue];
    if (dict[@"autoReplyContent"])       self.autoReplyContent       = dict[@"autoReplyContent"];
    if (dict[@"fakeNotification"])       self.fakeNotification       = [dict[@"fakeNotification"] boolValue];
    if (dict[@"fakeNotifyTitle"])        self.fakeNotifyTitle        = dict[@"fakeNotifyTitle"];
    if (dict[@"fakeNotifyContent"])      self.fakeNotifyContent      = dict[@"fakeNotifyContent"];
    if (dict[@"customSound"])            self.customSound            = [dict[@"customSound"] boolValue];
    if (dict[@"customSoundName"])        self.customSoundName        = dict[@"customSoundName"];
    if (dict[@"enableAntiRevoke"])       self.enableAntiRevoke       = [dict[@"enableAntiRevoke"] boolValue];
    if (dict[@"disableRevokeTip"])       self.disableRevokeTip       = [dict[@"disableRevokeTip"] boolValue];
    if (dict[@"enableForwardMsg"])       self.enableForwardMsg       = [dict[@"enableForwardMsg"] boolValue];
    if (dict[@"enableForwardVoice"])     self.enableForwardVoice     = [dict[@"enableForwardVoice"] boolValue];
    if (dict[@"enableVoiceToText"])      self.enableVoiceToText      = [dict[@"enableVoiceToText"] boolValue];
    if (dict[@"enableRoomVoiceToText"])  self.enableRoomVoiceToText  = [dict[@"enableRoomVoiceToText"] boolValue];
    if (dict[@"enableChatVoiceToText"])  self.enableChatVoiceToText  = [dict[@"enableChatVoiceToText"] boolValue];
    if (dict[@"enableHideTimelineIcon"]) self.enableHideTimelineIcon = [dict[@"enableHideTimelineIcon"] boolValue];
    if (dict[@"enableBackgroundBlur"])   self.enableBackgroundBlur   = [dict[@"enableBackgroundBlur"] boolValue];
    if (dict[@"enableQuickQuote"])       self.enableQuickQuote       = [dict[@"enableQuickQuote"] boolValue];

    // ---------- 虚拟定位（缺失字段保持安全默认值，兼容旧配置） ----------
    if (dict[@"enableFakeLocation"])     self.enableFakeLocation     = [dict[@"enableFakeLocation"] boolValue];
    if (dict[@"fakeLocationConfigured"]) self.fakeLocationConfigured = [dict[@"fakeLocationConfigured"] boolValue];
    if (dict[@"fakeLatitude"])           self.fakeLatitude           = [dict[@"fakeLatitude"] doubleValue];
    if (dict[@"fakeLongitude"])          self.fakeLongitude          = [dict[@"fakeLongitude"] doubleValue];
    if (dict[@"fakeAltitude"])           self.fakeAltitude           = [dict[@"fakeAltitude"] doubleValue];
    if (dict[@"fakeLocationName"])       self.fakeLocationName       = dict[@"fakeLocationName"];
    if (dict[@"locationMoveMode"])       self.locationMoveMode       = [dict[@"locationMoveMode"] integerValue];
    if (dict[@"wanderRadiusMeters"])     self.wanderRadiusMeters     = [dict[@"wanderRadiusMeters"] doubleValue];
    if (dict[@"wanderSpeedMps"])         self.wanderSpeedMps         = [dict[@"wanderSpeedMps"] doubleValue];
    if (dict[@"warnOnLargeJump"])        self.warnOnLargeJump        = [dict[@"warnOnLargeJump"] boolValue];
    if (dict[@"lastAppliedLat"])         self.lastAppliedLat         = [dict[@"lastAppliedLat"] doubleValue];
    if (dict[@"lastAppliedLng"])         self.lastAppliedLng         = [dict[@"lastAppliedLng"] doubleValue];
    if (dict[@"lastAppliedTime"])        self.lastAppliedTime        = [dict[@"lastAppliedTime"] doubleValue];
    if (dict[@"mapTileMode"])            self.mapTileMode            = [dict[@"mapTileMode"] integerValue];
    if (dict[@"mapTileProvider"])        self.mapTileProvider        = [dict[@"mapTileProvider"] integerValue];

    // 数值清洗 / 范围约束
    self.locationMoveMode = (NSInteger)BHConfigClamp((double)self.locationMoveMode, 0.0, 2.0);
    self.wanderRadiusMeters = BHConfigClamp(self.wanderRadiusMeters, 20.0, 2000.0);
    self.wanderSpeedMps = BHConfigClamp(self.wanderSpeedMps, 0.5, 12.0);
    self.fakeAltitude = isfinite(self.fakeAltitude) ? BHConfigClamp(self.fakeAltitude, -1000.0, 12000.0) : 35.0;
    self.mapTileMode = (NSInteger)BHConfigClamp((double)self.mapTileMode, 0.0, 1.0);
    self.mapTileProvider = (NSInteger)BHConfigClamp((double)self.mapTileProvider, 0.0, 1.0);
    if (![self.fakeLocationName isKindOfClass:[NSString class]] || self.fakeLocationName.length == 0) {
        self.fakeLocationName = @"未设置位置";
    }
    if (!(BHIsValidCoordinate(self.fakeLatitude, self.fakeLongitude))) {
        self.fakeLatitude = 0.0;
        self.fakeLongitude = 0.0;
        self.fakeLocationConfigured = NO;
    }
    // 兼容：旧数据中已有非零目标坐标但缺少 configured 标记
    if (!self.fakeLocationConfigured &&
        (fabs(self.fakeLatitude) > 1e-9 || fabs(self.fakeLongitude) > 1e-9)) {
        self.fakeLocationConfigured = YES;
    }
    if (!isfinite(self.lastAppliedLat) || !BHIsValidCoordinate(self.lastAppliedLat, self.lastAppliedLng)) {
        self.lastAppliedLat = 0.0;
        self.lastAppliedLng = 0.0;
    }
    if (!isfinite(self.lastAppliedTime) || self.lastAppliedTime < 0.0) self.lastAppliedTime = 0.0;

    // 收藏夹清洗（仅接受合法坐标的安全字典，最多 50 条）
    NSMutableArray<NSDictionary *> *cleanSaved = [NSMutableArray array];
    id rawSaved = dict[@"savedLocations"];
    if ([rawSaved isKindOfClass:[NSArray class]]) {
        for (id item in (NSArray *)rawSaved) {
            if (cleanSaved.count >= kBHLocationMaxSaved) break;
            if (![item isKindOfClass:[NSDictionary class]]) continue;
            NSDictionary *d = (NSDictionary *)item;
            id latObj = d[@"latitude"], lngObj = d[@"longitude"];
            if (![latObj isKindOfClass:[NSNumber class]] || ![lngObj isKindOfClass:[NSNumber class]]) continue;
            double lat = [latObj doubleValue], lng = [lngObj doubleValue];
            if (!BHIsValidCoordinate(lat, lng)) continue;
            NSString *name = [d[@"name"] isKindOfClass:[NSString class]] ? d[@"name"] : @"未命名地点";
            double alt = [d[@"altitude"] isKindOfClass:[NSNumber class]] ? [d[@"altitude"] doubleValue] : 35.0;
            if (!isfinite(alt)) alt = 35.0;
            NSNumber *addedAt = [d[@"addedAt"] isKindOfClass:[NSNumber class]] ? d[@"addedAt"] : @0;
            [cleanSaved addObject:@{
                @"name": name,
                @"latitude": @(lat),
                @"longitude": @(lng),
                @"altitude": @(BHConfigClamp(alt, -1000.0, 12000.0)),
                @"addedAt": addedAt,
            }];
        }
    }
    self.savedLocations = cleanSaved;

    // 一次性迁移：将现有配置中的「显示消息角标」默认开启，使聊天隐藏时顶部消息总数与角标正常计入密友未读数
    NSString *badgeMigratedKey = @"com.bh.wechat.plugin.badge_default_v6";
    if (![[NSUserDefaults standardUserDefaults] boolForKey:badgeMigratedKey]) {
        self.showMessageBadge = YES;
        [[NSUserDefaults standardUserDefaults] setBool:YES forKey:badgeMigratedKey];
        [self saveConfig];
    }
}

- (BOOL)isUserHidden:(NSString *)userName {
    if (!userName || userName.length == 0) return NO;
    if (self.isSelectingContacts) return NO; // 选人界面中不隐藏，确保勾选与已选头像正常加载
    if (self.sessionBoxUnlocked) return NO;
    if (!self.enableSessionBox) return NO;
    
    NSString *clean = [userName stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (clean.length == 0) return NO;
    
    // 直接命中精准 wxid
    if (self.hideFriendList[clean] != nil || self.hideRoomList[clean] != nil) {
        return YES;
    }
    
    // 模糊比对小写 wxid / alias
    NSString *lowerUser = clean.lowercaseString;
    for (NSString *key in self.hideFriendList.allKeys) {
        if ([key.lowercaseString isEqualToString:lowerUser]) return YES;
    }
    for (NSString *key in self.hideRoomList.allKeys) {
        if ([key.lowercaseString isEqualToString:lowerUser]) return YES;
    }

    // CContactMgr methods are hooked for contact filtering. Resolving an alias
    // from inside that filter can otherwise call back into isUserHidden: and
    // recurse until the process crashes. Unknown values only need one lookup.
    if (BHIsThreadInsideHiddenUserLookup()) return NO;
    BHSetThreadInsideHiddenUserLookup(YES);
    
    // 通过 CContactMgr 查询其真实 wxid 和 alias
    @try {
        Class contactMgrCls = NSClassFromString(@"CContactMgr");
        id contactMgr = BHGetService(contactMgrCls);
        if (contactMgr) {
            SEL selGet = NSSelectorFromString(@"getContactByName:");
            if ([contactMgr respondsToSelector:selGet]) {
                id c = ((id(*)(id, SEL, id))objc_msgSend)(contactMgr, selGet, clean);
                if (c) {
                    NSString *realWxid = [c respondsToSelector:@selector(m_nsUsrName)] ? [c performSelector:@selector(m_nsUsrName)] : nil;
                    if (realWxid && (self.hideFriendList[realWxid] != nil || self.hideRoomList[realWxid] != nil)) {
                        BHSetThreadInsideHiddenUserLookup(NO);
                        return YES;
                    }
                    SEL selAlias = NSSelectorFromString(@"m_nsAliasName");
                    NSString *alias = [c respondsToSelector:selAlias] ? ((id(*)(id, SEL))objc_msgSend)(c, selAlias) : nil;
                    if (alias && (self.hideFriendList[alias] != nil || self.hideRoomList[alias] != nil)) {
                        BHSetThreadInsideHiddenUserLookup(NO);
                        return YES;
                    }
                }
            }
        }
    } @catch (NSException *e) {}
    
    BHSetThreadInsideHiddenUserLookup(NO);
    return NO;
}

- (void)addHiddenUser:(NSString *)userName {
    if (!userName || userName.length == 0) return;
    if ([userName hasSuffix:@"@chatroom"]) {
        self.hideRoomList[userName] = @YES;
    } else {
        self.hideFriendList[userName] = @YES;
    }
    // 自动通过 CContactMgr 查询并补充其真实 wxid 和微信号，双向绑定
    @try {
        Class contactMgrCls = NSClassFromString(@"CContactMgr");
        id contactMgr = BHGetService(contactMgrCls);
        if (contactMgr) {
            SEL selGet = NSSelectorFromString(@"getContactByName:");
            if ([contactMgr respondsToSelector:selGet]) {
                id c = ((id(*)(id, SEL, id))objc_msgSend)(contactMgr, selGet, userName);
                if (c) {
                    NSString *wxid = [c respondsToSelector:@selector(m_nsUsrName)] ? [c performSelector:@selector(m_nsUsrName)] : nil;
                    if (wxid && wxid.length > 0) {
                        if ([wxid hasSuffix:@"@chatroom"]) self.hideRoomList[wxid] = @YES;
                        else self.hideFriendList[wxid] = @YES;
                    }
                    SEL selAlias = NSSelectorFromString(@"m_nsAliasName");
                    NSString *alias = [c respondsToSelector:selAlias] ? ((id(*)(id, SEL))objc_msgSend)(c, selAlias) : nil;
                    if (alias && alias.length > 0) {
                        self.hideFriendList[alias] = @YES;
                    }
                }
            }
        }
    } @catch (NSException *e) {}
    [self saveConfig];
    
    // 若密友已开启且处于锁定状态，立即刷新会话与通讯录隐藏状态
    if (self.enableSessionBox && !self.sessionBoxUnlocked) {
        BHTriggerMiyouLock(YES, nil);
    }
}

- (void)removeHiddenUser:(NSString *)userName {
    if (!userName || userName.length == 0) return;
    [self.hideFriendList removeObjectForKey:userName];
    [self.hideRoomList removeObjectForKey:userName];
    [self saveConfig];
    if (self.enableSessionBox) {
        BHTriggerMiyouLock(!self.sessionBoxUnlocked, nil);
    }
}

- (NSInteger)addSavedLocationWithName:(NSString *)name
                             latitude:(double)latitude
                            longitude:(double)longitude
                             altitude:(double)altitude {
    if (!BHIsValidCoordinate(latitude, longitude)) return 1;
    if (!self.savedLocations) self.savedLocations = [NSMutableArray array];
    NSString *cleanName = [name stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (cleanName.length == 0) cleanName = @"未命名地点";
    if (cleanName.length > 80) cleanName = [cleanName substringToIndex:80];
    double safeAlt = isfinite(altitude) ? BHConfigClamp(altitude, -1000.0, 12000.0) : 35.0;

    CLLocationCoordinate2D target = CLLocationCoordinate2DMake(latitude, longitude);
    for (NSDictionary *d in self.savedLocations) {
        NSNumber *latObj = d[@"latitude"], *lngObj = d[@"longitude"];
        if (![latObj isKindOfClass:[NSNumber class]] || ![lngObj isKindOfClass:[NSNumber class]]) continue;
        CLLocationCoordinate2D existing = CLLocationCoordinate2DMake(latObj.doubleValue, lngObj.doubleValue);
        if (BHDistanceMeters(existing, target) <= 30.0) {
            return 1; // 附近已有收藏
        }
    }
    if (self.savedLocations.count >= kBHLocationMaxSaved) {
        return 2; // 已满 50 条
    }
    [self.savedLocations addObject:@{
        @"name": cleanName,
        @"latitude": @(latitude),
        @"longitude": @(longitude),
        @"altitude": @(safeAlt),
        @"addedAt": @([[NSDate date] timeIntervalSince1970]),
    }];
    [self saveConfig];
    return 0;
}

- (BOOL)isLocationSavedNearLatitude:(double)latitude longitude:(double)longitude {
    if (!BHIsValidCoordinate(latitude, longitude)) return NO;
    CLLocationCoordinate2D target = CLLocationCoordinate2DMake(latitude, longitude);
    for (NSDictionary *d in self.savedLocations) {
        NSNumber *latObj = d[@"latitude"], *lngObj = d[@"longitude"];
        if (![latObj isKindOfClass:[NSNumber class]] || ![lngObj isKindOfClass:[NSNumber class]]) continue;
        if (BHDistanceMeters(CLLocationCoordinate2DMake(latObj.doubleValue, lngObj.doubleValue), target) <= 30.0) {
            return YES;
        }
    }
    return NO;
}

- (void)removeSavedLocationAtIndex:(NSUInteger)index {
    if (index >= self.savedLocations.count) return;
    [self.savedLocations removeObjectAtIndex:index];
    [self saveConfig];
}

@end
