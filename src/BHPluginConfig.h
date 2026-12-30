// BHPluginConfig.h - Plugin configuration singleton

#ifndef BH_PLUGIN_CONFIG_H
#define BH_PLUGIN_CONFIG_H

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

#define kBHPluginVersion @"1.4.0"
#define kBHConfigKey @"com.bh.wechat.plugin.config.v5"
#define kBHLocationMaxSaved 50

// 兼容微信 8.0.79 / 8.0.80+ (MMContext) 与旧版 (MMServiceCenter) 的通用服务获取函数
id BHGetService(Class cls);

// 生成 iOS 原生圆角彩色图标徽章 (28x28)
UIImage *BHStyledIconImage(NSString *symbolName, UIColor *bgColor);

@interface BHPluginConfig : NSObject

// CallKit
@property (nonatomic, assign) BOOL enableCallKit;

// 密友 (Private friend / Session Box)
@property (nonatomic, assign) BOOL enableSessionBox;
@property (nonatomic, strong) NSMutableDictionary *hideFriendList;
@property (nonatomic, strong) NSMutableDictionary *hideRoomList;
@property (nonatomic, copy)   NSString *hidePassword;
@property (nonatomic, assign) BOOL sessionBoxUnlocked;
@property (nonatomic, assign) BOOL isSelectingContacts;

// 密友核心开关 (按原版设计)
@property (nonatomic, assign) BOOL hidePluginSettings;   // 隐藏插件设置 (锁定后彻底隐藏助手入口)
@property (nonatomic, assign) BOOL showMessageBadge;     // 显示消息角标 (默认NO不显示)
@property (nonatomic, assign) BOOL hideAllFavorites;     // 隐藏所有收藏
@property (nonatomic, assign) BOOL shakeToHide;          // 摇一摇隐藏密友

// 音视频挂断设置 (仅对密友生效)
@property (nonatomic, assign) BOOL autoHangupVoip;       // 自动挂断视频/语音
@property (nonatomic, assign) NSInteger hangupDelay;     // 延时挂断秒数 (0~5秒)
@property (nonatomic, assign) BOOL autoReplyHangup;      // 挂断自动回复
@property (nonatomic, assign) NSInteger autoReplyDelay;  // 自动回复延时秒数
@property (nonatomic, copy)   NSString *autoReplyContent;// 挂断回复内容 (默认: 等下在忙)

// 通知伪装设置
@property (nonatomic, assign) BOOL fakeNotification;     // 伪装通知
@property (nonatomic, copy)   NSString *fakeNotifyTitle; // 通知标题 (默认: 微信团队)
@property (nonatomic, copy)   NSString *fakeNotifyContent;// 通知内容 (默认: [应用消息])
@property (nonatomic, assign) BOOL customSound;          // 个性通知
@property (nonatomic, copy)   NSString *customSoundName; // 通知铃声 (默认: NewMail)

// 防撤回
@property (nonatomic, assign) BOOL enableAntiRevoke;
@property (nonatomic, assign) BOOL disableRevokeTip;     // 不提示撤回内容 (复刻 3.8.7 mIsNoRevokeContent)

// 消息转发
@property (nonatomic, assign) BOOL enableForwardMsg;

// 语音转发
@property (nonatomic, assign) BOOL enableForwardVoice;

// 语音转文字
@property (nonatomic, assign) BOOL enableVoiceToText;
@property (nonatomic, assign) BOOL enableRoomVoiceToText;
@property (nonatomic, assign) BOOL enableChatVoiceToText;

// 隐藏朋友圈可见图标
@property (nonatomic, assign) BOOL enableHideTimelineIcon;

// 后台模糊特效
@property (nonatomic, assign) BOOL enableBackgroundBlur;

// 消息快速引用
@property (nonatomic, assign) BOOL enableQuickQuote;

// ============================================================
// 虚拟定位（全球任意地点）— 所有坐标统一以标准 WGS-84 存储
// ============================================================
@property (nonatomic, assign) BOOL enableFakeLocation;        // 总开关，默认 NO
@property (nonatomic, assign) BOOL fakeLocationConfigured;    // 是否已应用过目标点（避免 0,0 与“未设置”歧义）
@property (nonatomic, assign) double fakeLatitude;            // WGS-84 纬度
@property (nonatomic, assign) double fakeLongitude;           // WGS-84 经度
@property (nonatomic, assign) double fakeAltitude;            // 默认 35.0 m
@property (nonatomic, copy)   NSString *fakeLocationName;     // 默认 @"未设置位置"
@property (nonatomic, assign) NSInteger locationMoveMode;     // 0 静止微漂移(默认) / 1 区域随机漫游 / 2 纯定点
@property (nonatomic, assign) double wanderRadiusMeters;      // 默认 150.0，范围 20 ~ 2000
@property (nonatomic, assign) double wanderSpeedMps;          // 默认 1.3，范围 0.5 ~ 12.0
@property (nonatomic, assign) BOOL warnOnLargeJump;           // 默认 YES，跨距 > 15000 m 提醒
@property (nonatomic, assign) double lastAppliedLat;          // 上次应用目标（WGS-84）
@property (nonatomic, assign) double lastAppliedLng;
@property (nonatomic, assign) double lastAppliedTime;         // timeIntervalSince1970，0 表示从未应用
@property (nonatomic, assign) NSInteger mapTileMode;          // 0 Apple MapKit 原生 / 1 全球纯 WGS-84 瓦片
@property (nonatomic, assign) NSInteger mapTileProvider;      // mapTileMode==1 时：0 OSM / 1 Esri 影像
@property (nonatomic, strong) NSMutableArray<NSDictionary *> *savedLocations; // 收藏夹，上限 50 条

+ (instancetype)sharedConfig;
- (void)saveConfig;
- (void)loadConfig;

- (BOOL)isUserHidden:(NSString *)userName;
- (void)addHiddenUser:(NSString *)userName;
- (void)removeHiddenUser:(NSString *)userName;

// 收藏夹（虚拟定位常用地点）：返回 0=已添加，1=附近已存在，2=已满(50)
- (NSInteger)addSavedLocationWithName:(NSString *)name
                             latitude:(double)latitude
                            longitude:(double)longitude
                             altitude:(double)altitude;
- (BOOL)isLocationSavedNearLatitude:(double)latitude longitude:(double)longitude;
- (void)removeSavedLocationAtIndex:(NSUInteger)index;

// 全局密友锁定/解锁触发器
void BHTriggerMiyouLock(BOOL lock, UIViewController *topVC);

@end

#endif
