// BHPluginConfig.h - Plugin configuration singleton

#ifndef BH_PLUGIN_CONFIG_H
#define BH_PLUGIN_CONFIG_H

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

#define kBHPluginVersion @"1.3.1"
#define kBHConfigKey @"com.bh.wechat.plugin.config.v5"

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

+ (instancetype)sharedConfig;
- (void)saveConfig;
- (void)loadConfig;

- (BOOL)isUserHidden:(NSString *)userName;
- (void)addHiddenUser:(NSString *)userName;
- (void)removeHiddenUser:(NSString *)userName;

// 全局密友锁定/解锁触发器
void BHTriggerMiyouLock(BOOL lock, UIViewController *topVC);

@end

#endif
