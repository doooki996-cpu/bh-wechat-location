#ifndef BH_WECHAT_HEADERS_H
#define BH_WECHAT_HEADERS_H

// WeChatHeaders.h - WeChat internal class declarations for hooking
// Reverse-engineered from WeChat 8.0.x arm64

#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>

// ============================================================
// MARK: - Forward declarations
// ============================================================

@class CMessageWrap, CContactMgr, CContact, CMessageMgr, MMServiceCenter;
@class WCAccountService, MMSessionMgr;

// ============================================================
// MARK: - MMServiceCenter (service locator)
// ============================================================

@interface MMServiceCenter : NSObject
+ (instancetype)defaultCenter;
- (id)getService:(Class)cls;
@end

// ============================================================
// MARK: - CMessageWrap (message model)
// ============================================================

@interface CMessageWrap : NSObject
@property (nonatomic, assign) unsigned int m_uiMessageType;
@property (nonatomic, assign) unsigned int m_uiStatus;
@property (nonatomic, assign) unsigned int m_uiMesLocalID;
@property (nonatomic, assign) unsigned long long m_n64MesSvrID;
@property (nonatomic, copy)   NSString *m_nsContent;
@property (nonatomic, copy)   NSString *m_nsFromUsr;
@property (nonatomic, copy)   NSString *m_nsToUsr;
@property (nonatomic, copy)   NSString *m_nsRealChatUsr;
@property (nonatomic, copy)   NSString *m_nsPushContent;
@property (nonatomic, copy)   NSString *m_nsAtUserList;
@property (nonatomic, retain) NSDate   *m_dtCreateTime;
@property (nonatomic, assign) BOOL      m_bIsSender;
- (BOOL)isSendFromSelf;
- (BOOL)isVoiceMsg;
- (NSString *)getDisplayContent;
@end

// ============================================================
// MARK: - CMessageMgr (message manager)
// ============================================================

@interface CMessageMgr : NSObject
- (void)onRevokeMsg:(id)msgData;
- (CMessageWrap *)GetMsg:(NSString *)chatName LocalID:(unsigned int)localID;
- (CMessageWrap *)GetMsg:(NSString *)chatName n64SvrID:(unsigned long long)svrID;
- (void)AddLocalMsg:(NSString *)chatName MsgWrap:(CMessageWrap *)wrap;
- (void)AddEmoticonMsg:(NSString *)chatName MsgWrap:(CMessageWrap *)wrap;
- (id)GetMsgByCreateTime:(NSString *)chatName FromCreateTime:(unsigned int)time Limit:(unsigned int)limit LeftCount:(unsigned int *)count FromSequence:(unsigned int)seq;
- (void)DelMsg:(NSString *)chatName MsgList:(NSArray *)list;
- (void)sendMsg:(CMessageWrap *)wrap toUser:(NSString *)user;
- (void)ForwardMsg:(CMessageWrap *)wrap ToContact:(CContact *)contact;
- (void)ForwardVoiceMsg:(CMessageWrap *)wrap ToContact:(CContact *)contact;
- (void)ResendVoiceMsg:(NSString *)chatName MsgWrap:(CMessageWrap *)wrap;
@end

// ============================================================
// MARK: - CContact (contact model)
// ============================================================

@interface CContact : NSObject
@property (nonatomic, copy) NSString *m_nsUsrName;
@property (nonatomic, copy) NSString *m_nsNickName;
@property (nonatomic, copy) NSString *m_nsRemark;
@property (nonatomic, copy) NSString *m_nsHeadImgUrl;
- (BOOL)isChatroom;
- (BOOL)isBrandContact;
- (NSString *)getContactDisplayName;
@end

// ============================================================
// MARK: - CContactMgr
// ============================================================

@interface CContactMgr : NSObject
- (CContact *)getContactByName:(NSString *)userName;
- (CContact *)getContactForSearchByName:(NSString *)userName;
- (NSArray *)getContactList:(int)scene ContactType:(int)type;
@end

// ============================================================
// MARK: - WCAccountService
// ============================================================

@interface WCAccountService : NSObject
- (NSString *)GetCurrentUserName;
@end

// ============================================================
// MARK: - Session-related
// ============================================================

@interface MMSessionInfo : NSObject
@property (nonatomic, retain) CContact *m_contact;
@property (nonatomic, assign) BOOL m_bIsTop;
@property (nonatomic, assign) unsigned int m_uUnReadCount;
@property (nonatomic, retain) CMessageWrap *m_msgWrap;
- (NSString *)m_nsUserName;
@end

@interface MMSessionMgr : NSObject
- (NSArray *)GetAllSessions;
- (MMSessionInfo *)getSessionInfo:(NSString *)userName;
- (void)deleteSessionWithoutNotify:(NSString *)userName;
@end

// ============================================================
// MARK: - Chat UI
// ============================================================

@interface BaseMsgContentViewController : UIViewController
@property (nonatomic, copy) NSString *m_nsUsrName;
- (void)addMessageNode:(id)node layout:(BOOL)layout addMoreMsg:(BOOL)more;
- (id)GetContact;
@end

@interface BaseMsgContentLogicController : NSObject
@property (nonatomic, copy) NSString *m_nsUsrName;
- (id)GetContact;
@end

@interface MMInputToolView : UIView
- (void)setToolbarHidden:(BOOL)hidden animated:(BOOL)animated;
@end

@interface MMComposeTextView : UITextView
@end

// ============================================================
// MARK: - Timeline / SNS
// ============================================================

@interface WCTimelineDataItem : NSObject
@property (nonatomic, assign) unsigned int createtime;
@end

@interface WCSnsCommentDataItem : NSObject
@end

// ============================================================
// MARK: - MMTableView setting helpers
// ============================================================

@interface MMTableViewInfo : NSObject
- (instancetype)initWithFrame:(CGRect)frame style:(UITableViewStyle)style;
- (UITableView *)getTableView;
- (void)addSection:(id)section;
- (void)clearAllSection;
@end

@interface MMTableViewSectionInfo : NSObject
+ (instancetype)sectionInfoDefaut;
+ (instancetype)sectionInfoHeader:(NSString *)header;
+ (instancetype)sectionInfoHeader:(NSString *)header Footer:(NSString *)footer;
- (void)addCell:(id)cell;
@end

@interface MMTableViewCellInfo : NSObject
+ (instancetype)switchCellForSel:(SEL)sel target:(id)target title:(NSString *)title on:(BOOL)on;
+ (instancetype)normalCellForSel:(SEL)sel target:(id)target title:(NSString *)title accessoryType:(long)type;
+ (instancetype)normalCellForSel:(SEL)sel target:(id)target title:(NSString *)title rightValue:(NSString *)value accessoryType:(long)type;
+ (instancetype)editorCellForSel:(SEL)sel target:(id)target title:(NSString *)title tip:(NSString *)tip focus:(BOOL)focus text:(NSString *)text;
@end

// ============================================================
// MARK: - NewMainFrameViewController (chat list)
// ============================================================

@interface NewMainFrameViewController : UIViewController
@end

// ============================================================
// MARK: - WeChat App Delegate
// ============================================================

@interface MicroMessengerAppDelegate : UIResponder <UIApplicationDelegate>
@end

// ============================================================
// MARK: - FakeMainFrameCellData (session list cells)
// ============================================================

@interface FakeMainFrameCellData : NSObject
@property (nonatomic, copy) NSString *m_nsUserName;
@end

#endif
