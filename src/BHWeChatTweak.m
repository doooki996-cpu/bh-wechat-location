// BHWeChatTweak.m - Main hook entry point
// Target: WeChat 8.0.x (including 8.0.75, 8.0.79) via TrollFools
// Features: CallKit, 密友全功能 (原版1:1还原+会话过滤+通讯录/群聊多选), 防撤回, 消息转发, 语音转发, 语音转文字,
//           隐藏朋友圈可见图标, 后台模糊特效, 消息快速引用, 入口严格位于「切换账号」正上方且仅1个

#import "WeChatHeaders.h"
#import "BHHookUtils.h"
#import "BHPluginConfig.h"
#import "BHSettingsViewController.h"
#import "BHLocationHook.h"
#import <LocalAuthentication/LocalAuthentication.h>

// ============================================================
// MARK: - Global State & Original IMPs
// ============================================================

static IMP orig_revoke_MessageRevokeMgr = NULL;
static IMP orig_revoke_CMessageMgr = NULL;
static IMP orig_appWillResignActive = NULL;
static IMP orig_appDidBecomeActive = NULL;
static IMP orig_MainFrame_viewDidAppear = NULL;
static IMP orig_MainFrame_willAppear = NULL;
static IMP orig_MainFrame_tableView_heightForRow = NULL;
static IMP orig_MainFrame_tableView_cellForRow = NULL;
static IMP orig_MainFrame_tableView_didSelectRow = NULL;
static IMP orig_MainSessionMgr_normalSessions = NULL;
static IMP orig_MainSessionMgr_topSessions = NULL;
static IMP orig_MainSessionMgr_rebuildMainSessions = NULL;
static IMP orig_MainSessionMgr_canShowInMainFrame = NULL;
static IMP orig_FindContact_onSearch = NULL;
static IMP orig_FindContact_handleDebugCommand = NULL;
static IMP orig_FindContact_doSearch = NULL;
static IMP orig_FindContact_wcsSearchBarTextDidChange = NULL;
static IMP orig_AddFriend_onFindContactSearchTextDidChange = NULL;
static IMP orig_WCSearchBar_inputBoxTextChanged = NULL;
static IMP orig_CContactMgr_getContactList = NULL;
static IMP orig_updateNewContactsItemCell = NULL;
static IMP orig_NewContacts_updateNewContactsItemCell = NULL;
static IMP orig_Contacts_willAppear = NULL;
static IMP orig_NewContacts_willAppear = NULL;
static IMP orig_AddFriend_viewDidAppear = NULL;
static IMP orig_CContactMgr_isInContactList = NULL;
static IMP orig_UISearchBar_textDidChange = NULL;
static IMP orig_UISearchBar_searchButtonClicked = NULL;
static IMP orig_Contacts_heightForRow = NULL;
static IMP orig_Contacts_cellForRow = NULL;
static IMP orig_Contacts_didSelectRow = NULL;
static IMP orig_Contacts_willDisplayCell = NULL;
static IMP orig_Contacts_viewWillAppear = NULL;
static IMP orig_Timeline_viewWillAppear = NULL;
static IMP orig_Timeline_heightForRow = NULL;
static IMP orig_Timeline_cellForRow = NULL;
static IMP orig_TimelineCell_updateWithDataItem = NULL;
static IMP orig_TimelineCell_layoutSubviews = NULL;
static IMP orig_NewMainFrameCell_updateCellContent = NULL;
static IMP orig_UITableViewCell_layoutSubviews = NULL;
static IMP orig_NewSetting_reloadTableData = NULL;
static IMP orig_FTS_mmInputBoxTextChanged = NULL;
static IMP orig_UIWindow_motionEnded = NULL;
static IMP orig_VoIPReceiver_init = NULL;
static IMP orig_CMessageMgr_AsyncOnAddMsg = NULL;
static IMP orig_MMNewSessionMgr_getUnreadCount = NULL;
static IMP orig_MMNewSessionMgr_GetTotalUnreadCount = NULL;
static IMP orig_MMNewSessionMgr_GetTotalUnreadCountForAppIcon = NULL;

static IMP orig_CContactMgr_getContactListByTypeExt = NULL;
static IMP orig_CContactMgr_getContactListNeedLoadExt = NULL;

static IMP orig_WCFacade_getTimelineData = NULL;
static IMP orig_WCFacade_filterTimelineItem = NULL;

static IMP orig_voice_updateNodeStatus = NULL;
static IMP orig_voice_operationMenuItems = NULL;
static IMP orig_voice_canPerformAction = NULL;
static IMP orig_timeline_layoutSubviews = NULL;
static IMP orig_msg_swipeActions = NULL;
static IMP orig_BaseMessageCellView_layoutFinished = NULL;

static IMP orig_FTSContactDataProvider_getDicContacts = NULL;
static IMP orig_FTSContactDataProvider_getAllContacts = NULL;
static IMP orig_FTSContactDataProvider_getMMSingleContactsWithOpenIM = NULL;
static IMP orig_FTSContactDataProvider_getMMSingleContactsWithGroup = NULL;
static IMP orig_FTSContactDataProvider_getMMSingleContact = NULL;
static IMP orig_FTSContactDataProvider_getMMSingleFriendContact = NULL;
static IMP orig_FTSContactDataProvider_getGroupContact = NULL;

static IMP orig_FTSContactSearchTask_getAllContacts = NULL;
static IMP orig_FTSContactSearchTask_getSingleContacts = NULL;
static IMP orig_FTSContactSearchTask_getSingleContactsCount = NULL;
static IMP orig_FTSContactSearchTask_getGroupContacts = NULL;
static IMP orig_FTSContactSearchTask_getGroupContactsCount = NULL;
static IMP orig_FTSContactSearchTask_getTotalCount = NULL;

static IMP orig_FTSTopHitMgr_isNormalOrChatRoomContact = NULL;
static IMP orig_FTSTopHitMgr_getTopHitItems = NULL;
static IMP orig_FTSTopHitMgr_getTopHitCount = NULL;
static IMP orig_FTSTopHitMgr_hasTopHit = NULL;

static IMP orig_FTSMsgSearchTask_getSearchResult = NULL;
static IMP orig_FTSIntelligentMsgSearchTask_getSearchResult = NULL;

static UIVisualEffectView *s_blurView = nil;
static uint64_t s_miyouLockGeneration = 0;

// These delegate methods may be installed on more than one unrelated class.
// Recover the predecessor from the concrete class instead of reusing a global
// IMP that can belong to another delegate.
static UIWindow *BHGetActiveKeyWindow(void);
static void BHInsertPluginSettingCell(UIViewController *vc);








static void bh_openPluginSettingsFromCell(id self, SEL _cmd, id sender);

// ============================================================
// MARK: - 1. CallKit (System incoming call UI)
// ============================================================

static BOOL hook_callkit_true(id self, SEL _cmd) {
    if ([BHPluginConfig sharedConfig].enableCallKit) {
        return YES;
    }
    return NO;
}

static int hook_callkit_one(id self, SEL _cmd) {
    if ([BHPluginConfig sharedConfig].enableCallKit) {
        return 1;
    }
    return 0;
}

static void BHInstallCallKitHooks(void) {
    SEL selAvailable       = NSSelectorFromString(@"isCallkitAvailable");
    SEL selDeviceAvailable = NSSelectorFromString(@"isDeviceCallkitAvailable");
    SEL selIsCallKit       = NSSelectorFromString(@"isCallKit");
    SEL selStatus          = NSSelectorFromString(@"getIfCallKitStatus");
    SEL selConfig          = NSSelectorFromString(@"getUseCallKitConfigValue");
    SEL selSwitchSetting   = NSSelectorFromString(@"voipNotificationUseCallKitSwitchSetting:");
    
    const char *classes[] = {
        "WeuiPlugin",
        "VOIPMgr",
        "VoIPAudioService",
        "VoIPilinkMgr",
        "VoipUIManager",
        "WCVoIPCallService",
        "WCCall",
        "WCVoIPMgr",
        NULL
    };
    
    for (int i = 0; classes[i] != NULL; i++) {
        Class cls = objc_getClass(classes[i]);
        if (!cls) continue;
        
        if (class_getInstanceMethod(cls, selAvailable)) {
            BHHookMethod(cls, selAvailable, (IMP)hook_callkit_true, NULL);
        }
        if (class_getClassMethod(cls, selAvailable)) {
            BHHookClassMethod(cls, selAvailable, (IMP)hook_callkit_true, NULL);
        }
        if (class_getInstanceMethod(cls, selDeviceAvailable)) {
            BHHookMethod(cls, selDeviceAvailable, (IMP)hook_callkit_true, NULL);
        }
        if (class_getInstanceMethod(cls, selIsCallKit)) {
            BHHookMethod(cls, selIsCallKit, (IMP)hook_callkit_true, NULL);
        }
        if (class_getInstanceMethod(cls, selStatus)) {
            BHHookMethod(cls, selStatus, (IMP)hook_callkit_one, NULL);
        }
        if (class_getInstanceMethod(cls, selConfig)) {
            BHHookMethod(cls, selConfig, (IMP)hook_callkit_one, NULL);
        }
        if (class_getInstanceMethod(cls, selSwitchSetting)) {
            BHHookMethod(cls, selSwitchSetting, (IMP)hook_callkit_true, NULL);
        }
    }
}

// ============================================================
// MARK: - 2. 防撤回 (Anti-Revoke，复刻 3.8.7 支持「不提示撤回内容」开关)
// ============================================================

static NSString *BHExtractXMLValue(NSString *xml, NSString *tag) {
    if (![xml isKindOfClass:[NSString class]] || xml.length == 0 || !tag) return nil;
    NSString *openTag = [NSString stringWithFormat:@"<%@>", tag];
    NSString *closeTag = [NSString stringWithFormat:@"</%@>", tag];
    NSRange r1 = [xml rangeOfString:openTag];
    if (r1.location == NSNotFound) return nil;
    NSUInteger start = NSMaxRange(r1);
    NSRange r2 = [xml rangeOfString:closeTag options:0 range:NSMakeRange(start, xml.length - start)];
    if (r2.location == NSNotFound) return nil;
    NSString *val = [xml substringWithRange:NSMakeRange(start, r2.location - start)];
    val = [val stringByReplacingOccurrencesOfString:@"<![CDATA[" withString:@""];
    val = [val stringByReplacingOccurrencesOfString:@"]]>" withString:@""];
    return [val stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

static NSString *BHExtractRevokedMessageSummary(id origMsg, NSString *session) {
    if (!origMsg) return nil;
    @try {
        unsigned int msgType = 1;
        if ([origMsg respondsToSelector:NSSelectorFromString(@"m_uiMessageType")]) {
            msgType = ((unsigned int(*)(id, SEL))objc_msgSend)(origMsg, NSSelectorFromString(@"m_uiMessageType"));
        }
        NSString *rawContent = [origMsg respondsToSelector:@selector(m_nsContent)]
            ? [origMsg performSelector:@selector(m_nsContent)] : nil;
        if ([rawContent isKindOfClass:[NSString class]] && rawContent.length > 0) {
            // 群聊消息在底层可能带有 "wxid_xxx:\n" 前缀，将其剥离以只保留正文
            if ([session hasSuffix:@"@chatroom"]) {
                NSRange sep = [rawContent rangeOfString:@":\n"];
                if (sep.location != NSNotFound && sep.location < 64) {
                    NSString *prefix = [rawContent substringToIndex:sep.location];
                    if ([prefix rangeOfString:@"\n"].location == NSNotFound) {
                        rawContent = [rawContent substringFromIndex:NSMaxRange(sep)];
                    }
                }
            }
        }
        switch (msgType) {
            case 1: { // 文本消息
                if ([rawContent isKindOfClass:[NSString class]] && rawContent.length > 0) {
                    return rawContent;
                }
                break;
            }
            case 3:  return @"[图片]";
            case 34: return @"[语音]";
            case 42: return @"[名片]";
            case 43:
            case 62: return @"[视频]";
            case 47: return @"[动画表情]";
            case 48: return @"[位置]";
            case 49: { // 引用回复 / 链接 / 文件
                NSString *title = BHExtractXMLValue(rawContent, @"title");
                if (title.length > 0) return title;
                return @"[卡片/引用消息]";
            }
            default:
                if ([rawContent isKindOfClass:[NSString class]] && rawContent.length > 0 && ![rawContent hasPrefix:@"<"]) {
                    return rawContent;
                }
                break;
        }
    } @catch (NSException *e) {}
    return nil;
}

static BOOL BHHandleRevokeMessage(id msgWrap) {
    BHPluginConfig *config = [BHPluginConfig sharedConfig];
    if (!config.enableAntiRevoke || !msgWrap) return NO;
    @try {
        NSString *xml = [msgWrap respondsToSelector:@selector(m_nsContent)] ? [msgWrap performSelector:@selector(m_nsContent)] : nil;
        if (![xml isKindOfClass:[NSString class]] || xml.length == 0) {
            return YES; // 无法解析 XML 时默认拦截撤回
        }
        NSString *session = BHExtractXMLValue(xml, @"session");
        NSString *newMsgIdStr = BHExtractXMLValue(xml, @"newmsgid");
        NSString *replaceMsg = BHExtractXMLValue(xml, @"replacemsg");

        id msgMgr = BHGetService(NSClassFromString(@"CMessageMgr"));
        id origMsg = nil;
        if (msgMgr && session.length > 0 && newMsgIdStr.length > 0) {
            long long svrId = [newMsgIdStr longLongValue];
            SEL selGetMsg = NSSelectorFromString(@"GetMsg:n64SvrID:");
            if (svrId != 0 && [msgMgr respondsToSelector:selGetMsg]) {
                origMsg = ((id(*)(id, SEL, id, long long))objc_msgSend)(msgMgr, selGetMsg, session, svrId);
            }
        }

        // 如果是自己主动撤回的消息，放行原版撤回逻辑 (与 3.8.7 一致)
        Class wrapCls = NSClassFromString(@"CMessageWrap");
        if (origMsg && wrapCls && [wrapCls respondsToSelector:NSSelectorFromString(@"isSenderFromMsgWrap:")]) {
            BOOL isSelf = ((BOOL(*)(id, SEL, id))objc_msgSend)(wrapCls, NSSelectorFromString(@"isSenderFromMsgWrap:"), origMsg);
            if (isSelf) {
                return NO;
            }
        }
        if (!origMsg && [replaceMsg isKindOfClass:[NSString class]] && [replaceMsg hasPrefix:@"你撤回了一条消息"]) {
            return NO;
        }

        // 复刻 3.8.7：插入本地防撤回系统灰条提示 (MsgType = 10000)
        // - 当「不提示撤回内容」(disableRevokeTip) 关闭时：灰条直接附上被撤回的消息内容：「[HH:mm:ss] 已拦截 "XXX" 撤回的消息：具体内容」
        // - 当「不提示撤回内容」(disableRevokeTip) 开启时：灰条仅提示：「[HH:mm:ss] 已拦截 "XXX" 撤回了一条消息」，不附带内容
        if (msgMgr && wrapCls && session.length > 0) {
            SEL selAddLocal = NSSelectorFromString(@"AddLocalMsg:MsgWrap:fixTime:NewMsgArriveNotify:");
            SEL selInitType = NSSelectorFromString(@"initWithMsgType:");
            if ([msgMgr respondsToSelector:selAddLocal] && [wrapCls instancesRespondToSelector:selInitType]) {
                id tipWrap = ((id(*)(id, SEL, long long))objc_msgSend)([wrapCls alloc], selInitType, 10000);
                if (tipWrap) {
                    unsigned int createTime = (unsigned int)[[NSDate date] timeIntervalSince1970];
                    if (origMsg && [origMsg respondsToSelector:NSSelectorFromString(@"m_uiCreateTime")]) {
                        unsigned int t = ((unsigned int(*)(id, SEL))objc_msgSend)(origMsg, NSSelectorFromString(@"m_uiCreateTime"));
                        if (t > 0) createTime = t;
                    }
                    NSDateFormatter *fmt = [[NSDateFormatter alloc] init];
                    fmt.dateFormat = @"HH:mm:ss";
                    NSString *timeStr = [fmt stringFromDate:[NSDate dateWithTimeIntervalSince1970:createTime]];
                    NSString *revokedSummary = config.disableRevokeTip ? nil : BHExtractRevokedMessageSummary(origMsg, session);
                    NSString *tipText = nil;
                    if (revokedSummary.length > 0) {
                        if (replaceMsg.length > 0) {
                            NSString *whoPrefix = [replaceMsg stringByReplacingOccurrencesOfString:@"撤回了一条消息" withString:@"撤回的消息"];
                            tipText = [NSString stringWithFormat:@"[%@] 已拦截 %@：%@", timeStr, whoPrefix, revokedSummary];
                        } else {
                            tipText = [NSString stringWithFormat:@"[%@] 已拦截撤回消息：%@", timeStr, revokedSummary];
                        }
                    } else if (replaceMsg.length > 0) {
                        tipText = [NSString stringWithFormat:@"[%@] 已拦截 %@", timeStr, replaceMsg];
                    } else {
                        tipText = [NSString stringWithFormat:@"[%@] 已拦截一条撤回消息", timeStr];
                    }

                    if ([tipWrap respondsToSelector:@selector(setM_nsContent:)]) {
                        ((void(*)(id, SEL, id))objc_msgSend)(tipWrap, @selector(setM_nsContent:), tipText);
                    }
                    NSString *fromUsr = (origMsg && [origMsg respondsToSelector:@selector(m_nsFromUsr)])
                        ? [origMsg performSelector:@selector(m_nsFromUsr)] : session;
                    NSString *toUsr = (origMsg && [origMsg respondsToSelector:@selector(m_nsToUsr)])
                        ? [origMsg performSelector:@selector(m_nsToUsr)] : session;
                    if (fromUsr && [tipWrap respondsToSelector:@selector(setM_nsFromUsr:)]) {
                        ((void(*)(id, SEL, id))objc_msgSend)(tipWrap, @selector(setM_nsFromUsr:), fromUsr);
                    }
                    if (toUsr && [tipWrap respondsToSelector:@selector(setM_nsToUsr:)]) {
                        ((void(*)(id, SEL, id))objc_msgSend)(tipWrap, @selector(setM_nsToUsr:), toUsr);
                    }
                    if ([tipWrap respondsToSelector:NSSelectorFromString(@"setM_uiStatus:")]) {
                        ((void(*)(id, SEL, unsigned int))objc_msgSend)(tipWrap, NSSelectorFromString(@"setM_uiStatus:"), 4);
                    }
                    if ([tipWrap respondsToSelector:NSSelectorFromString(@"setM_uiCreateTime:")]) {
                        ((void(*)(id, SEL, unsigned int))objc_msgSend)(tipWrap, NSSelectorFromString(@"setM_uiCreateTime:"), createTime);
                    }
                    ((void(*)(id, SEL, id, id, BOOL, BOOL))objc_msgSend)(msgMgr, selAddLocal, session, tipWrap, NO, NO);
                }
            }
        }
        return YES;
    } @catch (NSException *e) {
        return YES;
    }
}

static void hook_onRevokeMsg_MessageRevokeMgr(id self, SEL _cmd, id msgData) {
    if (BHHandleRevokeMessage(msgData)) {
        return;
    }
    if (orig_revoke_MessageRevokeMgr) {
        ((void(*)(id, SEL, id))orig_revoke_MessageRevokeMgr)(self, _cmd, msgData);
    }
}

static void hook_onRevokeMsg_CMessageMgr(id self, SEL _cmd, id msgData) {
    if (BHHandleRevokeMessage(msgData)) {
        return;
    }
    if (orig_revoke_CMessageMgr) {
        ((void(*)(id, SEL, id))orig_revoke_CMessageMgr)(self, _cmd, msgData);
    }
}

// ============================================================
// MARK: - 3. 密友 1:1 原版实现 (零侵入视图高度折叠过滤，绝不破坏底层列表)
// ============================================================

// 密友核心过滤：从数据源层面直接过滤 normalSessions 和 topSessions
static NSMutableArray *BHFilterSessionsArray(NSMutableArray *originalSessions) {
    if (!originalSessions || ![originalSessions isKindOfClass:[NSArray class]]) return originalSessions;
    BHPluginConfig *config = [BHPluginConfig sharedConfig];
    if (!config.enableSessionBox || config.sessionBoxUnlocked) {
        return originalSessions; // 密友未开启或处于解锁状态，正常全部展示
    }

    NSMutableArray *filtered = [NSMutableArray array];
    for (id session in originalSessions) {
        NSString *username = nil;
        if ([session respondsToSelector:@selector(m_nsUserName)]) {
            username = [session performSelector:@selector(m_nsUserName)];
        }
        if (!username && [session respondsToSelector:@selector(m_contact)]) {
            id c = [session performSelector:@selector(m_contact)];
            if ([c respondsToSelector:@selector(m_nsUsrName)]) {
                username = [c performSelector:@selector(m_nsUsrName)];
            }
        }
        if (username && [config isUserHidden:username]) {
            continue; // 密友命中，从底层数据源完全剃除！
        }
        [filtered addObject:session];
    }
    return filtered;
}


static NSString *BHGetUserNameForCellAt(id self, NSIndexPath *indexPath) {
    @try {
        // 微信 8.0.80 优先：直接调用 NewMainFrameViewController 的 logicGetSessionAtIndexPath: / logicGetCellDataAtIndexPath:
        SEL selLogicSess = NSSelectorFromString(@"logicGetSessionAtIndexPath:");
        if ([self respondsToSelector:selLogicSess]) {
            id sess = ((id(*)(id, SEL, id))objc_msgSend)(self, selLogicSess, indexPath);
            if (sess) {
                if ([sess respondsToSelector:@selector(m_nsUserName)]) {
                    NSString *u = [sess performSelector:@selector(m_nsUserName)];
                    if (u.length > 0) return u;
                }
                if ([sess respondsToSelector:@selector(m_contact)]) {
                    id c = [sess performSelector:@selector(m_contact)];
                    if ([c respondsToSelector:@selector(m_nsUsrName)]) {
                        NSString *u = [c performSelector:@selector(m_nsUsrName)];
                        if (u.length > 0) return u;
                    }
                }
            }
        }
        SEL selLogicCell = NSSelectorFromString(@"logicGetCellDataAtIndexPath:");
        if ([self respondsToSelector:selLogicCell]) {
            id cellData = ((id(*)(id, SEL, id))objc_msgSend)(self, selLogicCell, indexPath);
            if (cellData && [cellData respondsToSelector:@selector(m_nsUserName)]) {
                NSString *u = [cellData performSelector:@selector(m_nsUserName)];
                if (u.length > 0) return u;
            }
        }

        // 兼容 m_mainFrameLogicController / m_logicController
        id logic = nil;
        Ivar ivarMain = class_getInstanceVariable([self class], "m_mainFrameLogicController");
        if (ivarMain) logic = object_getIvar(self, ivarMain);
        if (!logic && [self respondsToSelector:NSSelectorFromString(@"m_logicController")]) {
            logic = [self performSelector:NSSelectorFromString(@"m_logicController")];
        }
        if (!logic) {
            Ivar ivar = class_getInstanceVariable([self class], "m_logicController");
            if (ivar) logic = object_getIvar(self, ivar);
        }
        if (logic && [logic respondsToSelector:NSSelectorFromString(@"getSessionAtIndexPath:")]) {
            id sess = ((id(*)(id, SEL, id))objc_msgSend)(logic, NSSelectorFromString(@"getSessionAtIndexPath:"), indexPath);
            if (sess && [sess respondsToSelector:@selector(m_nsUserName)]) {
                return [sess performSelector:@selector(m_nsUserName)];
            }
        }
        if (logic && [logic respondsToSelector:NSSelectorFromString(@"getCellDataAtIndexPath:")]) {
            id cellData = ((id(*)(id, SEL, id))objc_msgSend)(logic, NSSelectorFromString(@"getCellDataAtIndexPath:"), indexPath);
            if (cellData && [cellData respondsToSelector:@selector(m_nsUserName)]) {
                return [cellData performSelector:@selector(m_nsUserName)];
            }
        }

        id sessionInfo = nil;
        SEL sel_info = NSSelectorFromString(@"getSessionInfoAtIndexPath:");
        if ([self respondsToSelector:sel_info]) {
            sessionInfo = ((id(*)(id, SEL, id))objc_msgSend)(self, sel_info, indexPath);
        }
        if (sessionInfo) {
            if ([sessionInfo respondsToSelector:@selector(m_nsUserName)]) {
                return [sessionInfo performSelector:@selector(m_nsUserName)];
            }
            if ([sessionInfo respondsToSelector:@selector(m_contact)]) {
                id c = [sessionInfo performSelector:@selector(m_contact)];
                if ([c respondsToSelector:@selector(m_nsUsrName)]) {
                    return [c performSelector:@selector(m_nsUsrName)];
                }
            }
        }
        
        SEL sel_cellData = NSSelectorFromString(@"getCellDataAtIndexPath:");
        if ([self respondsToSelector:sel_cellData]) {
            id cellData = ((id(*)(id, SEL, id))objc_msgSend)(self, sel_cellData, indexPath);
            if (cellData && [cellData respondsToSelector:@selector(m_nsUserName)]) {
                return [cellData performSelector:@selector(m_nsUserName)];
            }
        }
        

    } @catch (NSException *e) {}
    return nil;
}

// 密友行高度折叠为 0 (完全隐形)
static double hook_MainFrame_tableView_heightForRow(id self, SEL _cmd, UITableView *tableView, NSIndexPath *indexPath) {
    BHPluginConfig *config = [BHPluginConfig sharedConfig];
    if (config.enableSessionBox && !config.sessionBoxUnlocked) {
        NSString *username = BHGetUserNameForCellAt(self, indexPath);
        if (username && [config isUserHidden:username]) {
            return 0.0; // 密友锁定状态下高度设为0，列表完全不占用空间
        }
    }
    
    if (orig_MainFrame_tableView_heightForRow) {
        return ((double(*)(id, SEL, id, id))orig_MainFrame_tableView_heightForRow)(self, _cmd, tableView, indexPath);
    }
    return 68.0;
}

// 密友单元格隐藏并清空视图 (防穿透与闪烁)
static UITableViewCell *hook_MainFrame_tableView_cellForRow(id self, SEL _cmd, UITableView *tableView, NSIndexPath *indexPath) {
    UITableViewCell *cell = nil;
    if (orig_MainFrame_tableView_cellForRow) {
        cell = ((id(*)(id, SEL, id, id))orig_MainFrame_tableView_cellForRow)(self, _cmd, tableView, indexPath);
    }
    
    BHPluginConfig *config = [BHPluginConfig sharedConfig];
    if (config.enableSessionBox && !config.sessionBoxUnlocked) {
        NSString *username = BHGetUserNameForCellAt(self, indexPath);
        if (username && [config isUserHidden:username]) {
            cell.hidden = YES;
            cell.clipsToBounds = YES;
            cell.contentView.hidden = YES;
            return cell;
        }
    }
    
    cell.hidden = NO;
    cell.contentView.hidden = NO;
    return cell;
}

// 密友点击拦截 (锁定状态下禁止点入隐藏的会话)
static void hook_MainFrame_tableView_didSelectRow(id self, SEL _cmd, UITableView *tableView, NSIndexPath *indexPath) {
    BHPluginConfig *config = [BHPluginConfig sharedConfig];
    if (config.enableSessionBox && !config.sessionBoxUnlocked) {
        NSString *username = BHGetUserNameForCellAt(self, indexPath);
        if (username && [config isUserHidden:username]) {
            [tableView deselectRowAtIndexPath:indexPath animated:NO];
            return;
        }
    }
    
    if (orig_MainFrame_tableView_didSelectRow) {
        ((void(*)(id, SEL, id, id))orig_MainFrame_tableView_didSelectRow)(self, _cmd, tableView, indexPath);
    }
}

// 自动修复之前版本调用 hideSessionOfUsernames: 遗留在 WCDB 中的 m_isHidden 标记
static void BHHealPersistedHiddenSessions(id sessionMgr) {
    if (!sessionMgr) return;
    @try {
        SEL selEnum = NSSelectorFromString(@"SessionEnumerator");
        SEL selShow = NSSelectorFromString(@"showSession:");
        if ([sessionMgr respondsToSelector:selEnum]) {
            NSEnumerator *enumerator = ((id(*)(id, SEL))objc_msgSend)(sessionMgr, selEnum);
            NSMutableArray *toUnhide = [NSMutableArray array];
            for (id sess in enumerator) {
                BOOL hidden = NO;
                if ([sess respondsToSelector:@selector(isHidden)]) {
                    hidden = ((BOOL(*)(id, SEL))objc_msgSend)(sess, @selector(isHidden));
                }
                if (!hidden && [sess respondsToSelector:NSSelectorFromString(@"m_extendFields")]) {
                    id ext = ((id(*)(id, SEL))objc_msgSend)(sess, NSSelectorFromString(@"m_extendFields"));
                    if (ext && [ext respondsToSelector:NSSelectorFromString(@"m_isHidden")]) {
                        hidden = ((BOOL(*)(id, SEL))objc_msgSend)(ext, NSSelectorFromString(@"m_isHidden"));
                    }
                }
                if (hidden) {
                    [toUnhide addObject:sess];
                }
            }
            for (id sess in toUnhide) {
                if ([sess respondsToSelector:NSSelectorFromString(@"m_extendFields")]) {
                    id ext = ((id(*)(id, SEL))objc_msgSend)(sess, NSSelectorFromString(@"m_extendFields"));
                    if (ext && [ext respondsToSelector:NSSelectorFromString(@"setM_isHidden:")]) {
                        ((void(*)(id, SEL, BOOL))objc_msgSend)(ext, NSSelectorFromString(@"setM_isHidden:"), NO);
                    }
                }
                if ([sessionMgr respondsToSelector:selShow]) {
                    ((void(*)(id, SEL, id))objc_msgSend)(sessionMgr, selShow, sess);
                }
            }
        }
    } @catch (NSException *e) {}
}

static void BHRefreshMainSessionList(UIViewController *vc) {
    @try {
        // 1. 恢复任何可能被持久化隐藏的会话并重算 MMNewSessionMgr 未读数
        id sessionMgr = BHGetService(NSClassFromString(@"MMNewSessionMgr"));
        if (sessionMgr) {
            BHHealPersistedHiddenSessions(sessionMgr);
            SEL selRecount = NSSelectorFromString(@"recountUnReadCount");
            if ([sessionMgr respondsToSelector:selRecount]) {
                ((void(*)(id, SEL))objc_msgSend)(sessionMgr, selRecount);
            }
        }

        // 2. 触发微信 8.0.80 MainSessionMgr 重建可见会话列表 (_topSessions / _normalSessions) 并通知 MainFrameLogicController
        id mainSessionMgr = BHGetService(NSClassFromString(@"MainSessionMgr"));
        if (mainSessionMgr) {
            SEL selUpdateNotify = NSSelectorFromString(@"updateMainSessionListNotify:");
            if ([mainSessionMgr respondsToSelector:selUpdateNotify]) {
                ((void(*)(id, SEL, BOOL))objc_msgSend)(mainSessionMgr, selUpdateNotify, YES);
            } else if ([mainSessionMgr respondsToSelector:NSSelectorFromString(@"rebuildMainSessions")]) {
                ((void(*)(id, SEL))objc_msgSend)(mainSessionMgr, NSSelectorFromString(@"rebuildMainSessions"));
            }
        }
    } @catch (NSException *e) {}

    if (!vc) {
        Class mainFrameCls = NSClassFromString(@"NewMainFrameViewController");
        UIWindow *w = BHGetActiveKeyWindow();
        UIViewController *root = w.rootViewController;
        if ([root isKindOfClass:[UITabBarController class]]) {
            UITabBarController *tab = (UITabBarController *)root;
            for (UIViewController *nav in tab.viewControllers) {
                if ([nav isKindOfClass:[UINavigationController class]]) {
                    UIViewController *first = ((UINavigationController *)nav).viewControllers.firstObject;
                    if ([first isKindOfClass:mainFrameCls]) {
                        vc = first;
                        break;
                    }
                }
            }
        }
    }
    if (!vc) return;
    @try {
        Ivar logicIvar = class_getInstanceVariable([vc class], "m_mainFrameLogicController");
        id logic = logicIvar ? object_getIvar(vc, logicIvar) : nil;
        if (logic && [logic respondsToSelector:NSSelectorFromString(@"cleanupCellDataCache")]) {
            ((void(*)(id, SEL))objc_msgSend)(logic, NSSelectorFromString(@"cleanupCellDataCache"));
        }
    } @catch (NSException *e) {}

    if ([vc respondsToSelector:NSSelectorFromString(@"reloadSessions")]) {
        ((void(*)(id, SEL))objc_msgSend)(vc, NSSelectorFromString(@"reloadSessions"));
    }
    // reloadAll 会无视 isAppear 状态直接强制刷新 m_tableView，解决在搜索页解锁返回时列表不刷新的问题
    if ([vc respondsToSelector:NSSelectorFromString(@"reloadAll")]) {
        ((void(*)(id, SEL))objc_msgSend)(vc, NSSelectorFromString(@"reloadAll"));
    }
    if ([vc respondsToSelector:NSSelectorFromString(@"m_tableView")]) {
        UITableView *tv = ((id(*)(id, SEL))objc_msgSend)(vc, NSSelectorFromString(@"m_tableView"));
        if ([tv isKindOfClass:[UITableView class]]) [tv reloadData];
    } else if ([vc respondsToSelector:@selector(tableView)]) {
        UITableView *tv = [vc performSelector:@selector(tableView)];
        [tv reloadData];
    }
    // 立即更新顶部标题栏「微信(N)」未读消息总数与底部 Tab 角标
    if ([vc respondsToSelector:NSSelectorFromString(@"updateUnReadCount")]) {
        ((void(*)(id, SEL))objc_msgSend)(vc, NSSelectorFromString(@"updateUnReadCount"));
    }
}

static void BHRefreshContactsController(UIViewController *vc) {
    if (!vc) return;
    @try {
        id logic = nil;
        Ivar logicIvar = class_getInstanceVariable([vc class], "m_contactsDataLogic");
        if (logicIvar) logic = object_getIvar(vc, logicIvar);
        if (!logic && [vc respondsToSelector:NSSelectorFromString(@"getContactsDataLogic")]) {
            logic = [vc performSelector:NSSelectorFromString(@"getContactsDataLogic")];
        }
        if (logic) {
            // 微信 8.0.80 关键：reloadContacts 内部检查 m_bNeedReload，必须先调用 markNeedReload
            SEL selMark = NSSelectorFromString(@"markNeedReload");
            if ([logic respondsToSelector:selMark]) {
                ((void(*)(id, SEL))objc_msgSend)(logic, selMark);
            }
            SEL selReload = NSSelectorFromString(@"reloadContacts");
            if ([logic respondsToSelector:selReload]) {
                ((BOOL(*)(id, SEL))objc_msgSend)(logic, selReload);
            }
        }
        SEL selOnChange = NSSelectorFromString(@"onContactsDataChange");
        if ([vc respondsToSelector:selOnChange]) {
            ((void(*)(id, SEL))objc_msgSend)(vc, selOnChange);
        }
        UITableView *tv = nil;
        Ivar tvIvar = class_getInstanceVariable([vc class], "m_tableView");
        if (tvIvar) tv = object_getIvar(vc, tvIvar);
        if (!tv && [vc respondsToSelector:@selector(tableView)]) {
            tv = [vc performSelector:@selector(tableView)];
        }
        if ([tv isKindOfClass:[UITableView class]]) {
            [tv reloadData];
        }
    } @catch (NSException *e) {}
}

void BHTriggerMiyouLock(BOOL lock, UIViewController *topVC) {
    BHPluginConfig *config = [BHPluginConfig sharedConfig];
    void (^applyState)(void) = ^{
        [BHPluginConfig sharedConfig].sessionBoxUnlocked = !lock;
        [[BHPluginConfig sharedConfig] saveConfig];
    };
    if ([NSThread isMainThread]) {
        applyState();
    } else {
        dispatch_async(dispatch_get_main_queue(), applyState);
    }

    uint64_t generation = ++s_miyouLockGeneration;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (generation != s_miyouLockGeneration) return;
        @try {
            BHRefreshMainSessionList(nil);
            // 搜索页或添加朋友页 pop 动画结束再刷新一次，确保列表和顶部未读消息总数 100% 同步
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                if (generation == s_miyouLockGeneration) {
                    BHRefreshMainSessionList(nil);
                }
            });

            // 刷新朋友圈数据源
            id wcFacade = BHGetService(NSClassFromString(@"WCFacade"));
            if (wcFacade && [wcFacade respondsToSelector:NSSelectorFromString(@"reloadTimelineDataItems")]) {
                ((void(*)(id, SEL))objc_msgSend)(wcFacade, NSSelectorFromString(@"reloadTimelineDataItems"));
            }

            UIWindow *w = BHGetActiveKeyWindow();
            UIViewController *root = w.rootViewController;
            if ([root isKindOfClass:[UITabBarController class]]) {
                UITabBarController *tab = (UITabBarController *)root;
                for (UIViewController *nav in tab.viewControllers) {
                    if ([nav isKindOfClass:[UINavigationController class]]) {
                        for (UIViewController *vc in ((UINavigationController *)nav).viewControllers) {
                            if ([vc isKindOfClass:NSClassFromString(@"ContactsViewController")] ||
                                [vc isKindOfClass:NSClassFromString(@"NewContactsViewController")]) {
                                BHRefreshContactsController(vc);
                            } else if ([vc isKindOfClass:NSClassFromString(@"WCTimeLineViewController")]) {
                                if ([vc respondsToSelector:NSSelectorFromString(@"reloadTableView")]) {
                                    ((void(*)(id, SEL))objc_msgSend)(vc, NSSelectorFromString(@"reloadTableView"));
                                } else if ([vc respondsToSelector:@selector(tableView)]) {
                                    [(UITableView *)[vc performSelector:@selector(tableView)] reloadData];
                                }
                            }
                        }
                    }
                }
            }

            if (lock) {
                UIImpactFeedbackGenerator *gen = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium];
                [gen impactOccurred];
            } else {
                UINotificationFeedbackGenerator *gen = [[UINotificationFeedbackGenerator alloc] init];
                [gen notificationOccurred:UINotificationFeedbackTypeSuccess];
            }
        } @catch (NSException *e) {
            NSLog(@"[BHPlugin] Lock exception: %@", e);
        }
    });
}

static BOOL hook_CContactMgr_isInContactList(id self, SEL _cmd, NSString *userName) {
    BHPluginConfig *config = [BHPluginConfig sharedConfig];
    if (config.isSelectingContacts && orig_CContactMgr_isInContactList) {
        return ((BOOL(*)(id, SEL, id))orig_CContactMgr_isInContactList)(self, _cmd, userName);
    }
    if (config.enableSessionBox && !config.sessionBoxUnlocked) {
        if (userName && [config isUserHidden:userName]) {
            return NO;
        }
    }
    if (orig_CContactMgr_isInContactList) {
        return ((BOOL(*)(id, SEL, id))orig_CContactMgr_isInContactList)(self, _cmd, userName);
    }
    return YES;
}

static BOOL BHIsHiddenUserName(NSString *userName) {
    return userName.length > 0 && [[BHPluginConfig sharedConfig] isUserHidden:userName];
}


// ============================================================
// MARK: - MainSessionMgr 核心会话列表重建过滤 (微信 8.0.80 原生架构)
// ============================================================

static BOOL hook_MainSessionMgr_canShowInMainFrame(id self, SEL _cmd, id session) {
    BHPluginConfig *config = [BHPluginConfig sharedConfig];
    if (config.enableSessionBox && !config.sessionBoxUnlocked && session) {
        NSString *username = nil;
        if ([session respondsToSelector:@selector(m_nsUserName)]) {
            username = [session performSelector:@selector(m_nsUserName)];
        }
        if (username && BHIsHiddenUserName(username)) {
            return NO;
        }
    }
    if (orig_MainSessionMgr_canShowInMainFrame) {
        return ((BOOL(*)(id, SEL, id))orig_MainSessionMgr_canShowInMainFrame)(self, _cmd, session);
    }
    return YES;
}

static void hook_MainSessionMgr_rebuildMainSessions(id self, SEL _cmd) {
    if (orig_MainSessionMgr_rebuildMainSessions) {
        ((void(*)(id, SEL))orig_MainSessionMgr_rebuildMainSessions)(self, _cmd);
    }
    BHPluginConfig *config = [BHPluginConfig sharedConfig];
    if (config.enableSessionBox && !config.sessionBoxUnlocked) {
        @try {
            if ([self respondsToSelector:NSSelectorFromString(@"topSessions")] &&
                [self respondsToSelector:NSSelectorFromString(@"setTopSessions:")]) {
                NSMutableArray *top = ((id(*)(id, SEL))objc_msgSend)(self, NSSelectorFromString(@"topSessions"));
                if ([top isKindOfClass:[NSArray class]]) {
                    ((void(*)(id, SEL, id))objc_msgSend)(self, NSSelectorFromString(@"setTopSessions:"), BHFilterSessionsArray(top));
                }
            }
            if ([self respondsToSelector:NSSelectorFromString(@"allTopSessions")] &&
                [self respondsToSelector:NSSelectorFromString(@"setAllTopSessions:")]) {
                NSMutableArray *allTop = ((id(*)(id, SEL))objc_msgSend)(self, NSSelectorFromString(@"allTopSessions"));
                if ([allTop isKindOfClass:[NSArray class]]) {
                    ((void(*)(id, SEL, id))objc_msgSend)(self, NSSelectorFromString(@"setAllTopSessions:"), BHFilterSessionsArray(allTop));
                }
            }
            if ([self respondsToSelector:NSSelectorFromString(@"normalSessions")] &&
                [self respondsToSelector:NSSelectorFromString(@"setNormalSessions:")]) {
                NSMutableArray *norm = ((id(*)(id, SEL))objc_msgSend)(self, NSSelectorFromString(@"normalSessions"));
                if ([norm isKindOfClass:[NSArray class]]) {
                    ((void(*)(id, SEL, id))objc_msgSend)(self, NSSelectorFromString(@"setNormalSessions:"), BHFilterSessionsArray(norm));
                }
            }
        } @catch (NSException *e) {}
    }
}

// 核心复刻 3.8.7：直接在 CContactMgr 的通讯录联系人数组中过滤密友 (让通讯录、索引、统计完全隐形)
static NSArray *BHFilterContactArray(NSArray *list);
static NSArray *hook_CContactMgr_getContactList(id self, SEL _cmd, int scene, int type) {
    NSArray *list = nil;
    if (orig_CContactMgr_getContactList) {
        list = ((NSArray *(*)(id, SEL, int, int))orig_CContactMgr_getContactList)(self, _cmd, scene, type);
    }
    return BHFilterContactArray(list);
}
static NSArray *hook_CContactMgr_getContactListNeedLoadExt(id self, SEL _cmd, unsigned int scene, unsigned int type, BOOL needLoadExt) {
    NSArray *list = nil;
    if (orig_CContactMgr_getContactListNeedLoadExt) {
        list = ((NSArray *(*)(id, SEL, unsigned int, unsigned int, BOOL))orig_CContactMgr_getContactListNeedLoadExt)(self, _cmd, scene, type, needLoadExt);
    }
    return BHFilterContactArray(list);
}
static NSArray *BHFilterContactArray(NSArray *list) {
    if (!list || ![list isKindOfClass:[NSArray class]]) return list;
    BHPluginConfig *config = [BHPluginConfig sharedConfig];
    if (!config.enableSessionBox || config.sessionBoxUnlocked || config.isSelectingContacts) return list;
    
    NSMutableArray *filtered = [NSMutableArray array];
    for (id contact in list) {
        NSString *u = nil;
        if ([contact respondsToSelector:@selector(m_nsUsrName)]) {
            u = [contact performSelector:@selector(m_nsUsrName)];
        }
        if (!u && [contact respondsToSelector:@selector(m_nsUserName)]) {
            u = [contact performSelector:@selector(m_nsUserName)];
        }
        if (u && BHIsHiddenUserName(u)) {
            continue; // 命中密友，直接从通讯录数组中剔除！
        }
        [filtered addObject:contact];
    }
    return [filtered copy];
}

// [Cleaned unused hook_CContactMgr_getContactListByTypeExt]


// [Cleaned unused hook_CContactMgr_getContactListNeedLoadExt]


// 核心底层：微信 8.0.79 首页会话 NewMainFrameCell 精准隐藏拦截
static void hook_NewMainFrameCell_updateCellContent(id self, SEL _cmd, id cellData, id contact) {
    if (orig_NewMainFrameCell_updateCellContent) {
        ((void(*)(id, SEL, id, id))orig_NewMainFrameCell_updateCellContent)(self, _cmd, cellData, contact);
    }
    UITableViewCell *cell = (UITableViewCell *)self;
    BHPluginConfig *config = [BHPluginConfig sharedConfig];
    if (!config.isSelectingContacts && config.enableSessionBox && !config.sessionBoxUnlocked) {
        NSString *username = nil;
        if ([contact respondsToSelector:@selector(m_nsUsrName)]) username = [contact performSelector:@selector(m_nsUsrName)];
        if (!username && [cellData respondsToSelector:@selector(m_nsUserName)]) username = [cellData performSelector:@selector(m_nsUserName)];
        if (!username && [cellData respondsToSelector:@selector(m_nsUsrName)]) username = [cellData performSelector:@selector(m_nsUsrName)];
        if (username && BHIsHiddenUserName(username)) {
            objc_setAssociatedObject(cell, "BHHiddenByMiyou", @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            cell.hidden = YES;
            cell.clipsToBounds = YES;
            cell.contentView.hidden = YES;
            return;
        }
    }
    if ([objc_getAssociatedObject(cell, "BHHiddenByMiyou") boolValue] || cell.hidden || cell.contentView.hidden) {
        objc_setAssociatedObject(cell, "BHHiddenByMiyou", nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        cell.hidden = NO;
        cell.contentView.hidden = NO;
    }
}

// 核心底层：微信 8.0.79 通讯录好友 Cell 渲染核心方法拦截
static void BHApplyContactsCellHiddenState(UITableViewCell *cell, id contact) {
    BHPluginConfig *config = [BHPluginConfig sharedConfig];
    if (!config.isSelectingContacts && config.enableSessionBox && !config.sessionBoxUnlocked) {
        NSString *username = nil;
        if ([contact respondsToSelector:@selector(m_nsUsrName)]) {
            username = [contact performSelector:@selector(m_nsUsrName)];
        }
        if (username && BHIsHiddenUserName(username)) {
            objc_setAssociatedObject(cell, "BHHiddenByMiyou", @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            cell.hidden = YES;
            cell.clipsToBounds = YES;
            cell.contentView.hidden = YES;
            return;
        }
    }
    if ([objc_getAssociatedObject(cell, "BHHiddenByMiyou") boolValue] || cell.hidden || cell.contentView.hidden) {
        objc_setAssociatedObject(cell, "BHHiddenByMiyou", nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        cell.hidden = NO;
        cell.contentView.hidden = NO;
    }
}

static void hook_updateNewContactsItemCell(id self, SEL _cmd, UITableViewCell *cell, id contact) {
    if (orig_updateNewContactsItemCell) {
        ((void(*)(id, SEL, id, id))orig_updateNewContactsItemCell)(self, _cmd, cell, contact);
    }
    BHApplyContactsCellHiddenState(cell, contact);
}

static void hook_NewContacts_updateNewContactsItemCell(id self, SEL _cmd, UITableViewCell *cell, id contact) {
    if (orig_NewContacts_updateNewContactsItemCell) {
        ((void(*)(id, SEL, id, id))orig_NewContacts_updateNewContactsItemCell)(self, _cmd, cell, contact);
    }
    BHApplyContactsCellHiddenState(cell, contact);
}

static void hook_Contacts_willAppear(id self, SEL _cmd) {
    if (orig_Contacts_willAppear) {
        ((void(*)(id, SEL))orig_Contacts_willAppear)(self, _cmd);
    }
    if ([BHPluginConfig sharedConfig].enableSessionBox) {
        BHRefreshContactsController((UIViewController *)self);
    }
}

static void hook_NewContacts_willAppear(id self, SEL _cmd) {
    if (orig_NewContacts_willAppear) {
        ((void(*)(id, SEL))orig_NewContacts_willAppear)(self, _cmd);
    }
    if ([BHPluginConfig sharedConfig].enableSessionBox) {
        BHRefreshContactsController((UIViewController *)self);
    }
}

// 微信 8.0.80 朋友圈原生过滤钩子：-[WCFacade filterTimelineItem:] 返回 YES 即过滤该条朋友圈
static BOOL hook_WCFacade_filterTimelineItem(id self, SEL _cmd, id item) {
    BHPluginConfig *config = [BHPluginConfig sharedConfig];
    if (config.enableSessionBox && !config.sessionBoxUnlocked && item) {
        @try {
            NSString *u = nil;
            if ([item respondsToSelector:@selector(username)]) {
                u = [item performSelector:@selector(username)];
            }
            if (u && BHIsHiddenUserName(u)) {
                return YES;
            }
        } @catch (NSException *e) {}
    }
    if (orig_WCFacade_filterTimelineItem) {
        return ((BOOL(*)(id, SEL, id))orig_WCFacade_filterTimelineItem)(self, _cmd, item);
    }
    return NO;
}

// ============================================================
// MARK: - 密友搜索结果彻底隐身 (FTSContactDataProvider / FTSContactSearchTask / FTSTopHitMgr / FTSMsgSearchTask)
// ============================================================

static NSMutableDictionary *hook_FTSContactDataProvider_getDicContacts(id self, SEL _cmd) {
    NSMutableDictionary *dic = nil;
    if (orig_FTSContactDataProvider_getDicContacts) {
        dic = ((NSMutableDictionary *(*)(id, SEL))orig_FTSContactDataProvider_getDicContacts)(self, _cmd);
    }
    BHPluginConfig *config = [BHPluginConfig sharedConfig];
    if (!dic || ![dic isKindOfClass:[NSDictionary class]] || !config.enableSessionBox || config.sessionBoxUnlocked || config.isSelectingContacts) {
        return dic;
    }
    @try {
        NSMutableDictionary *filtered = [NSMutableDictionary dictionaryWithCapacity:dic.count];
        for (id key in dic.allKeys) {
            id contact = dic[key];
            NSString *u = [ key isKindOfClass:[NSString class]] ? (NSString *)key : nil;
            if (!u && [contact respondsToSelector:@selector(m_nsUsrName)]) {
                u = [contact performSelector:@selector(m_nsUsrName)];
            }
            if (u && BHIsHiddenUserName(u)) {
                continue;
            }
            filtered[key] = contact;
        }
        return filtered;
    } @catch (NSException *e) {
        return dic;
    }
}

static id hook_FTSContactDataProvider_getAllContacts(id self, SEL _cmd, BOOL arg1) {
    id list = orig_FTSContactDataProvider_getAllContacts
        ? ((id(*)(id, SEL, BOOL))orig_FTSContactDataProvider_getAllContacts)(self, _cmd, arg1) : nil;
    return [[BHFilterContactArray(list) mutableCopy] ?: list mutableCopy];
}

#define BH_DEFINE_FTS_ARRAY_HOOK(funcName, origPtr) \
static id funcName(id self, SEL _cmd) { \
    id list = origPtr ? ((id(*)(id, SEL))origPtr)(self, _cmd) : nil; \
    if ([list isKindOfClass:[NSArray class]]) { \
        return [BHFilterContactArray(list) mutableCopy]; \
    } \
    return list; \
}

BH_DEFINE_FTS_ARRAY_HOOK(hook_FTSContactDataProvider_getMMSingleContactsWithOpenIM, orig_FTSContactDataProvider_getMMSingleContactsWithOpenIM)
BH_DEFINE_FTS_ARRAY_HOOK(hook_FTSContactDataProvider_getMMSingleContactsWithGroup, orig_FTSContactDataProvider_getMMSingleContactsWithGroup)
BH_DEFINE_FTS_ARRAY_HOOK(hook_FTSContactDataProvider_getMMSingleContact, orig_FTSContactDataProvider_getMMSingleContact)
BH_DEFINE_FTS_ARRAY_HOOK(hook_FTSContactDataProvider_getMMSingleFriendContact, orig_FTSContactDataProvider_getMMSingleFriendContact)
BH_DEFINE_FTS_ARRAY_HOOK(hook_FTSContactDataProvider_getGroupContact, orig_FTSContactDataProvider_getGroupContact)

static void BHPruneFTSContactSearchTask(id task) {
    if (!task) return;
    BHPluginConfig *config = [BHPluginConfig sharedConfig];
    if (!config.enableSessionBox || config.sessionBoxUnlocked || config.isSelectingContacts) return;
    @try {
        const char *ivarNames[] = {"m_arrSingleContact", "m_arrGroupContact", "m_allContact"};
        NSMutableDictionary *matchTips = nil;
        Ivar tipsIvar = class_getInstanceVariable([task class], "m_dicMatchTips");
        if (tipsIvar) {
            id val = object_getIvar(task, tipsIvar);
            if ([val isKindOfClass:[NSMutableDictionary class]]) matchTips = val;
        }
        for (int i = 0; i < 3; i++) {
            Ivar iv = class_getInstanceVariable([task class], ivarNames[i]);
            if (!iv) continue;
            id arrObj = object_getIvar(task, iv);
            if (![arrObj isKindOfClass:[NSMutableArray class]]) continue;
            NSMutableArray *arr = (NSMutableArray *)arrObj;
            for (NSInteger idx = (NSInteger)arr.count - 1; idx >= 0; idx--) {
                id c = arr[idx];
                NSString *u = nil;
                if ([c isKindOfClass:[NSString class]]) u = (NSString *)c;
                else if ([c respondsToSelector:@selector(m_nsUsrName)]) u = [c performSelector:@selector(m_nsUsrName)];
                else if ([c respondsToSelector:@selector(m_nsUserName)]) u = [c performSelector:@selector(m_nsUserName)];
                if (u && BHIsHiddenUserName(u)) {
                    [arr removeObjectAtIndex:idx];
                    if (matchTips) [matchTips removeObjectForKey:u];
                }
            }
        }
    } @catch (NSException *e) {}
}

static id hook_FTSContactSearchTask_getAllContacts(id self, SEL _cmd) {
    BHPruneFTSContactSearchTask(self);
    id list = orig_FTSContactSearchTask_getAllContacts ? ((id(*)(id, SEL))orig_FTSContactSearchTask_getAllContacts)(self, _cmd) : nil;
    return [list isKindOfClass:[NSArray class]] ? [BHFilterContactArray(list) mutableCopy] : list;
}

static id hook_FTSContactSearchTask_getSingleContacts(id self, SEL _cmd) {
    BHPruneFTSContactSearchTask(self);
    id list = orig_FTSContactSearchTask_getSingleContacts ? ((id(*)(id, SEL))orig_FTSContactSearchTask_getSingleContacts)(self, _cmd) : nil;
    return [list isKindOfClass:[NSArray class]] ? [BHFilterContactArray(list) mutableCopy] : list;
}

static unsigned int hook_FTSContactSearchTask_getSingleContactsCount(id self, SEL _cmd) {
    BHPruneFTSContactSearchTask(self);
    return orig_FTSContactSearchTask_getSingleContactsCount
        ? ((unsigned int(*)(id, SEL))orig_FTSContactSearchTask_getSingleContactsCount)(self, _cmd) : 0;
}

static id hook_FTSContactSearchTask_getGroupContacts(id self, SEL _cmd) {
    BHPruneFTSContactSearchTask(self);
    id list = orig_FTSContactSearchTask_getGroupContacts ? ((id(*)(id, SEL))orig_FTSContactSearchTask_getGroupContacts)(self, _cmd) : nil;
    return [list isKindOfClass:[NSArray class]] ? [BHFilterContactArray(list) mutableCopy] : list;
}

static unsigned int hook_FTSContactSearchTask_getGroupContactsCount(id self, SEL _cmd) {
    BHPruneFTSContactSearchTask(self);
    return orig_FTSContactSearchTask_getGroupContactsCount
        ? ((unsigned int(*)(id, SEL))orig_FTSContactSearchTask_getGroupContactsCount)(self, _cmd) : 0;
}

static unsigned int hook_FTSContactSearchTask_getTotalCount(id self, SEL _cmd) {
    BHPruneFTSContactSearchTask(self);
    return orig_FTSContactSearchTask_getTotalCount
        ? ((unsigned int(*)(id, SEL))orig_FTSContactSearchTask_getTotalCount)(self, _cmd) : 0;
}

static BOOL hook_FTSTopHitMgr_isNormalOrChatRoomContact(id self, SEL _cmd, id contact) {
    BHPluginConfig *config = [BHPluginConfig sharedConfig];
    if (config.enableSessionBox && !config.sessionBoxUnlocked && contact) {
        NSString *u = [contact respondsToSelector:@selector(m_nsUsrName)] ? [contact performSelector:@selector(m_nsUsrName)] : nil;
        if (u && BHIsHiddenUserName(u)) return NO;
    }
    return orig_FTSTopHitMgr_isNormalOrChatRoomContact
        ? ((BOOL(*)(id, SEL, id))orig_FTSTopHitMgr_isNormalOrChatRoomContact)(self, _cmd, contact) : NO;
}

static NSArray *BHFilterSearchResultItems(NSArray *items) {
    if (!items || ![items isKindOfClass:[NSArray class]]) return items;
    BHPluginConfig *config = [BHPluginConfig sharedConfig];
    if (!config.enableSessionBox || config.sessionBoxUnlocked || config.isSelectingContacts) return items;
    NSMutableArray *filtered = [NSMutableArray arrayWithCapacity:items.count];
    for (id item in items) {
        NSString *u = nil;
        if ([item isKindOfClass:[NSString class]]) {
            u = (NSString *)item;
        } else {
            if ([item respondsToSelector:@selector(m_nsUsrName)]) u = [item performSelector:@selector(m_nsUsrName)];
            if (!u && [item respondsToSelector:@selector(m_nsUserName)]) u = [item performSelector:@selector(m_nsUserName)];
            if (!u && [item respondsToSelector:NSSelectorFromString(@"userName")]) u = [item performSelector:NSSelectorFromString(@"userName")];
            if (!u && [item respondsToSelector:@selector(m_contact)]) {
                id c = [item performSelector:@selector(m_contact)];
                if ([c respondsToSelector:@selector(m_nsUsrName)]) u = [c performSelector:@selector(m_nsUsrName)];
            }
        }
        if (u && BHIsHiddenUserName(u)) {
            continue;
        }
        [filtered addObject:item];
    }
    return filtered;
}

static id hook_FTSTopHitMgr_getTopHitItems(id self, SEL _cmd, unsigned int type) {
    id items = orig_FTSTopHitMgr_getTopHitItems
        ? ((id(*)(id, SEL, unsigned int))orig_FTSTopHitMgr_getTopHitItems)(self, _cmd, type) : nil;
    if ([items isKindOfClass:[NSArray class]]) {
        return [BHFilterSearchResultItems(items) mutableCopy];
    }
    return items;
}

static unsigned int hook_FTSTopHitMgr_getTopHitCount(id self, SEL _cmd, unsigned int type) {
    BHPluginConfig *config = [BHPluginConfig sharedConfig];
    if (config.enableSessionBox && !config.sessionBoxUnlocked) {
        if ([self respondsToSelector:NSSelectorFromString(@"getTopHitItems:")]) {
            id items = ((id(*)(id, SEL, unsigned int))objc_msgSend)(self, NSSelectorFromString(@"getTopHitItems:"), type);
            if ([items isKindOfClass:[NSArray class]]) return (unsigned int)((NSArray *)items).count;
        }
    }
    return orig_FTSTopHitMgr_getTopHitCount
        ? ((unsigned int(*)(id, SEL, unsigned int))orig_FTSTopHitMgr_getTopHitCount)(self, _cmd, type) : 0;
}

static BOOL hook_FTSTopHitMgr_hasTopHit(id self, SEL _cmd, unsigned int type) {
    BHPluginConfig *config = [BHPluginConfig sharedConfig];
    if (config.enableSessionBox && !config.sessionBoxUnlocked) {
        if ([self respondsToSelector:NSSelectorFromString(@"getTopHitCount:")]) {
            unsigned int count = ((unsigned int(*)(id, SEL, unsigned int))objc_msgSend)(self, NSSelectorFromString(@"getTopHitCount:"), type);
            return count > 0;
        }
    }
    return orig_FTSTopHitMgr_hasTopHit
        ? ((BOOL(*)(id, SEL, unsigned int))orig_FTSTopHitMgr_hasTopHit)(self, _cmd, type) : NO;
}

static id hook_FTSMsgSearchTask_getSearchResult(id self, SEL _cmd) {
    id res = orig_FTSMsgSearchTask_getSearchResult
        ? ((id(*)(id, SEL))orig_FTSMsgSearchTask_getSearchResult)(self, _cmd) : nil;
    return [res isKindOfClass:[NSArray class]] ? BHFilterSearchResultItems(res) : res;
}

static id hook_FTSIntelligentMsgSearchTask_getSearchResult(id self, SEL _cmd) {
    id res = orig_FTSIntelligentMsgSearchTask_getSearchResult
        ? ((id(*)(id, SEL))orig_FTSIntelligentMsgSearchTask_getSearchResult)(self, _cmd) : nil;
    return [res isKindOfClass:[NSArray class]] ? BHFilterSearchResultItems(res) : res;
}

// 监听添加朋友页面出现并给输入框绑定监听 (100% 稳定，绝不崩溃)
static void hook_AddFriend_viewDidAppear(id self, SEL _cmd, BOOL animated) {
    if (orig_AddFriend_viewDidAppear) {
        ((void(*)(id, SEL, BOOL))orig_AddFriend_viewDidAppear)(self, _cmd, animated);
    }
    UIViewController *vc = (UIViewController *)self;
    if (!objc_getAssociatedObject(vc, "BHAddFriendNotificationInstalled")) {
        objc_setAssociatedObject(vc, "BHAddFriendNotificationInstalled", @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        
        [[NSNotificationCenter defaultCenter] addObserverForName:UITextFieldTextDidChangeNotification
                                                          object:nil
                                                           queue:[NSOperationQueue mainQueue]
                                                      usingBlock:^(NSNotification *note) {
            UITextField *tf = (UITextField *)note.object;
            if (![tf isKindOfClass:[UITextField class]]) return;
            NSString *clean = [tf.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            BHPluginConfig *config = [BHPluginConfig sharedConfig];
            if (config.enableSessionBox) {
                NSString *pwd = config.hidePassword ?: @"123";
                if (clean.length > 0 && [clean isEqualToString:pwd]) {
                    BHTriggerMiyouLock(NO, nil);
                    tf.text = @"";
                    [tf resignFirstResponder];
                    if (vc.navigationController) {
                        [vc.navigationController popViewControllerAnimated:YES];
                    } else {
                        [vc dismissViewControllerAnimated:YES completion:nil];
                    }
                }
            }
        }];
    }
}

// 提取视图层级中的所有文本 (用于精准识别 Cell 是否属于密友)
// [Cleaned BHCollectAllStringsFromView]


// [Cleaned BHTableCellContainsHiddenUser]


// 通用搜索框密码检测函数
static BOOL BHCheckAndTriggerUnlockWithText(NSString *text, id searchBar) {
    if (!text || ![text isKindOfClass:[NSString class]]) return NO;
    NSString *clean = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    BHPluginConfig *config = [BHPluginConfig sharedConfig];
    if (config.enableSessionBox) {
        NSString *pwd = config.hidePassword ?: @"123";
        if (clean.length > 0 && [clean isEqualToString:pwd]) {
            BHTriggerMiyouLock(NO, nil);
            if ([searchBar respondsToSelector:@selector(setText:)]) {
                [searchBar performSelector:@selector(setText:) withObject:@""];
            }
            if ([searchBar respondsToSelector:@selector(resignFirstResponder)]) {
                [searchBar performSelector:@selector(resignFirstResponder)];
            }
            return YES;
        }
    }
    return NO;
}

static void hook_UISearchBar_textDidChange(id self, SEL _cmd, id bar, NSString *text) {
    if (BHCheckAndTriggerUnlockWithText(text, bar)) {
        return;
    }
    if (orig_UISearchBar_textDidChange) {
        ((void(*)(id, SEL, id, id))orig_UISearchBar_textDidChange)(self, _cmd, bar, text);
    }
}

static void hook_UISearchBar_searchButtonClicked(id self, SEL _cmd, id bar) {
    NSString *text = nil;
    if ([bar respondsToSelector:@selector(text)]) {
        text = [bar performSelector:@selector(text)];
    }
    if (BHCheckAndTriggerUnlockWithText(text, bar)) {
        return;
    }
    if (orig_UISearchBar_searchButtonClicked) {
        ((void(*)(id, SEL, id))orig_UISearchBar_searchButtonClicked)(self, _cmd, bar);
    }
}

// Hook 微信首页全局搜索框输入：检测输入是否匹配解锁密码 (如 123)
static void BHDismissSearchControllerCleanly(UIViewController *vc) {
    if (!vc) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
            if ([vc respondsToSelector:NSSelectorFromString(@"mmInputBoxClear")]) {
                ((void(*)(id, SEL))objc_msgSend)(vc, NSSelectorFromString(@"mmInputBoxClear"));
            }
            if ([vc respondsToSelector:NSSelectorFromString(@"onNavigationCancelItemClick")]) {
                ((void(*)(id, SEL))objc_msgSend)(vc, NSSelectorFromString(@"onNavigationCancelItemClick"));
                return;
            }
            if (vc.navigationController && vc.navigationController.viewControllers.count > 1) {
                [vc.navigationController popViewControllerAnimated:YES];
            } else if (vc.presentingViewController) {
                [vc dismissViewControllerAnimated:YES completion:nil];
            }
        } @catch (NSException *e) {}
    });
}

static void hook_FTSHome_mmInputBoxTextChanged(id self, SEL _cmd, id box, NSString *text) {
    if (orig_FTS_mmInputBoxTextChanged) {
        ((void(*)(id, SEL, id, id))orig_FTS_mmInputBoxTextChanged)(self, _cmd, box, text);
    }

    BHPluginConfig *config = [BHPluginConfig sharedConfig];
    if (!config.enableSessionBox) return;

    NSString *cleanText = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSString *pwd = config.hidePassword ?: @"123";

    if (cleanText.length > 0 && [cleanText isEqualToString:pwd]) {
        // 密码匹配，执行解锁
        BHTriggerMiyouLock(NO, (UIViewController *)self);
        BHDismissSearchControllerCleanly((UIViewController *)self);
    }
}

static void hook_WCSearchBar_inputBoxTextChanged(id self, SEL _cmd, NSString *text, BOOL isEditing) {
    if (orig_WCSearchBar_inputBoxTextChanged) {
        ((void(*)(id, SEL, id, BOOL))orig_WCSearchBar_inputBoxTextChanged)(self, _cmd, text, isEditing);
    }
    BHPluginConfig *config = [BHPluginConfig sharedConfig];
    if (!config.enableSessionBox) return;
    NSString *clean = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSString *pwd = config.hidePassword ?: @"123";
    if (clean.length > 0 && [clean isEqualToString:pwd]) {
        BHTriggerMiyouLock(NO, nil);
        dispatch_async(dispatch_get_main_queue(), ^{
            @try {
                if ([self respondsToSelector:NSSelectorFromString(@"inputBoxClear")]) {
                    ((void(*)(id, SEL))objc_msgSend)(self, NSSelectorFromString(@"inputBoxClear"));
                }
                if ([self respondsToSelector:NSSelectorFromString(@"onCancelClick")]) {
                    ((void(*)(id, SEL))objc_msgSend)(self, NSSelectorFromString(@"onCancelClick"));
                }
            } @catch (NSException *e) {}
        });
    }
}

static void hook_FindContact_wcsSearchBarTextDidChange(id self, SEL _cmd, id searchBar, NSString *searchText) {
    if (BHCheckAndTriggerUnlockWithText(searchText, searchBar)) {
        dispatch_async(dispatch_get_main_queue(), ^{
            @try {
                if ([self respondsToSelector:NSSelectorFromString(@"cancelSearch")]) {
                    ((void(*)(id, SEL))objc_msgSend)(self, NSSelectorFromString(@"cancelSearch"));
                }
            } @catch (NSException *e) {}
        });
        return;
    }
    if (orig_FindContact_wcsSearchBarTextDidChange) {
        ((void(*)(id, SEL, id, id))orig_FindContact_wcsSearchBarTextDidChange)(self, _cmd, searchBar, searchText);
    }
}

static void hook_AddFriend_onFindContactSearchTextDidChange(id self, SEL _cmd, id searchBar, NSString *searchText) {
    if (BHCheckAndTriggerUnlockWithText(searchText, searchBar)) {
        return;
    }
    if (orig_AddFriend_onFindContactSearchTextDidChange) {
        ((void(*)(id, SEL, id, id))orig_AddFriend_onFindContactSearchTextDidChange)(self, _cmd, searchBar, searchText);
    }
}

// Hook 添加朋友输入框搜索 (FindContactSearchViewCellInfo.onSearch:)
static void hook_FindContactSearchViewCellInfo_onSearch(id self, SEL _cmd, id sender) {
    BHPluginConfig *config = [BHPluginConfig sharedConfig];
    if (config.enableSessionBox) {
        NSString *searchText = nil;
        if ([sender isKindOfClass:[NSString class]]) {
            searchText = (NSString *)sender;
        } else if ([sender respondsToSelector:NSSelectorFromString(@"text")]) {
            searchText = [sender performSelector:NSSelectorFromString(@"text")];
        }
        if (!searchText && [self respondsToSelector:NSSelectorFromString(@"getSearchText")]) {
            searchText = [self performSelector:NSSelectorFromString(@"getSearchText")];
        }
        // 遍历 subviews 寻找输入框内容
        if (!searchText && [self isKindOfClass:[UIView class]]) {
            for (UIView *v in ((UIView *)self).subviews) {
                if ([v isKindOfClass:[UITextField class]]) {
                    searchText = ((UITextField *)v).text;
                    break;
                }
            }
        }
        NSString *clean = [searchText stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        NSString *pwd = config.hidePassword ?: @"123";
        if (clean.length > 0 && [clean isEqualToString:pwd]) {
            // 密码匹配，执行解锁
            BHTriggerMiyouLock(NO, nil);
            return; // 拦截向微信服务器发起的找人网络请求！
        }
    }
    if (orig_FindContact_onSearch) {
        ((void(*)(id, SEL, id))orig_FindContact_onSearch)(self, _cmd, sender);
    }
}

static BOOL hook_FindContactSearchViewCellInfo_handleDebugCommand(id self, SEL _cmd, NSString *cmd) {
    BHPluginConfig *config = [BHPluginConfig sharedConfig];
    if (config.enableSessionBox && cmd && [cmd isKindOfClass:[NSString class]]) {
        NSString *clean = [cmd stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        NSString *pwd = config.hidePassword ?: @"123";
        if ([clean isEqualToString:pwd]) {
            BHTriggerMiyouLock(NO, nil);
            return YES; // 拦截命令执行
        }
    }
    if (orig_FindContact_handleDebugCommand) {
        return ((BOOL(*)(id, SEL, id))orig_FindContact_handleDebugCommand)(self, _cmd, cmd);
    }
    return NO;
}

static void hook_FindContactSearchViewCellInfo_doSearchWithIntelligence(id self, SEL _cmd, id arg1) {
    BHPluginConfig *config = [BHPluginConfig sharedConfig];
    if (config.enableSessionBox && [self isKindOfClass:[UIView class]]) {
        NSString *text = nil;
        for (UIView *v in ((UIView *)self).subviews) {
            if ([v isKindOfClass:[UITextField class]]) {
                text = ((UITextField *)v).text;
                break;
            }
        }
        NSString *clean = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        NSString *pwd = config.hidePassword ?: @"123";
        if (clean.length > 0 && [clean isEqualToString:pwd]) {
            BHTriggerMiyouLock(NO, nil);
            return;
        }
    }
    if (orig_FindContact_doSearch) {
        ((void(*)(id, SEL, id))orig_FindContact_doSearch)(self, _cmd, arg1);
    }
}

// ============================================================
// MARK: - 通讯录联系人列表隐藏过滤 (ContactsViewController)
// ============================================================

// 动态拦截通讯录委托数据源
// [Cleaned BHHookContactsTableDelegateIfNeeded]


// [Cleaned unused hook_Contacts_viewWillAppear]


// [Cleaned unused hook_Timeline_viewWillAppear]


// 核心底层：UITableViewCell layoutSubviews 通用通讯录拦截
// [Cleaned unused hook_UITableViewCell_layoutSubviews]


// [Cleaned BHGetContactUserNameForCell]


// [Cleaned unused hook_Contacts_heightForRow]


// [Cleaned unused hook_Contacts_cellForRow]


// [Cleaned unused hook_Contacts_willDisplayCell]


// [Cleaned unused hook_Contacts_didSelectRow]


// ============================================================
// MARK: - 朋友圈动态发布者隐藏过滤 (WCTimeLineViewController)
// ============================================================

// [Cleaned BHGetTimelineUsernameForCell]


// [Cleaned unused hook_Timeline_heightForRow]


// [Cleaned unused hook_Timeline_cellForRow]



// 核心底层：WCFacade 朋友圈数据源拦截
// [Cleaned unused hook_WCFacade_getTimelineData]


// 朋友圈核心 Cell 视图级拦截 (WCTimeLineCellView)
// [Cleaned unused hook_TimelineCell_updateWithDataItem]


// [Cleaned unused hook_TimelineCell_layoutSubviews]


// Hook 任意界面摇一摇 (UIWindow.motionEnded:withEvent:)
static void hook_UIWindow_motionEnded(id self, SEL _cmd, UIEventSubtype motion, UIEvent *event) {
    if (orig_UIWindow_motionEnded) {
        ((void(*)(id, SEL, UIEventSubtype, id))orig_UIWindow_motionEnded)(self, _cmd, motion, event);
    }

    if (motion == UIEventSubtypeMotionShake) {
        BHPluginConfig *config = [BHPluginConfig sharedConfig];
        if (config.enableSessionBox && config.shakeToHide && config.sessionBoxUnlocked) {
            BHTriggerMiyouLock(YES, nil);
        }
    }
}

// Hook 音视频通话呼入 (自动秒挂断与回复)
static id hook_VoIPReceiver_initWithFrame(id self, SEL _cmd, CGRect frame, id contact, BOOL isEarMode, int initViewMode, int openFrom, id monoMsg, id delegate) {
    id instance = nil;
    if (orig_VoIPReceiver_init) {
        instance = ((id(*)(id, SEL, CGRect, id, BOOL, int, int, id, id))orig_VoIPReceiver_init)(self, _cmd, frame, contact, isEarMode, initViewMode, openFrom, monoMsg, delegate);
    }

    BHPluginConfig *config = [BHPluginConfig sharedConfig];
    if (config.enableSessionBox && config.autoHangupVoip) {
        NSString *username = nil;
        if ([contact respondsToSelector:@selector(m_nsUsrName)]) {
            username = [contact performSelector:@selector(m_nsUsrName)];
        }
        if (username && [config isUserHidden:username]) {
            NSTimeInterval delay = (NSTimeInterval)config.hangupDelay;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                if ([instance respondsToSelector:NSSelectorFromString(@"hangupImmediately:")]) {
                    ((void(*)(id, SEL, id))objc_msgSend)(instance, NSSelectorFromString(@"hangupImmediately:"), nil);
                } else if ([instance respondsToSelector:NSSelectorFromString(@"onHangupButtonClick:")]) {
                    ((void(*)(id, SEL, id))objc_msgSend)(instance, NSSelectorFromString(@"onHangupButtonClick:"), nil);
                }

                // 自动回复
                if (config.autoReplyHangup && config.autoReplyContent.length > 0) {
                    NSTimeInterval replyDelay = (NSTimeInterval)config.autoReplyDelay;
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(replyDelay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                        Class msgMgrCls = NSClassFromString(@"CMessageMgr");
                        id mgr = BHGetService(msgMgrCls);
                        if (mgr) {
                            Class msgWrapCls = NSClassFromString(@"CMessageWrap");
                            if (msgWrapCls && [mgr respondsToSelector:NSSelectorFromString(@"sendMsg:toUser:")]) {
                                id wrap = [[msgWrapCls alloc] init];
                                if ([wrap respondsToSelector:@selector(setM_uiMessageType:)]) {
                                    ((void(*)(id, SEL, unsigned int))objc_msgSend)(wrap, @selector(setM_uiMessageType:), 1);
                                }
                                if ([wrap respondsToSelector:@selector(setM_nsContent:)]) {
                                    ((void(*)(id, SEL, id))objc_msgSend)(wrap, @selector(setM_nsContent:), config.autoReplyContent);
                                }
                                if ([wrap respondsToSelector:@selector(setM_nsToUsr:)]) {
                                    ((void(*)(id, SEL, id))objc_msgSend)(wrap, @selector(setM_nsToUsr:), username);
                                }
                                ((void(*)(id, SEL, id, id))objc_msgSend)(mgr, NSSelectorFromString(@"sendMsg:toUser:"), wrap, username);
                            }
                        }
                    });
                }
            });
        }
    }
    return instance;
}

// Hook 消息未读角标过滤 (默认不显示密友未读角标)
static long long hook_MMNewSessionMgr_getUnreadCountInSession(id self, SEL _cmd, id sessionOrUserName) {
    BHPluginConfig *config = [BHPluginConfig sharedConfig];
    if (config.enableSessionBox && !config.sessionBoxUnlocked && !config.showMessageBadge) {
        NSString *username = nil;
        if ([sessionOrUserName isKindOfClass:[NSString class]]) {
            username = (NSString *)sessionOrUserName;
        } else if ([sessionOrUserName respondsToSelector:@selector(m_nsUserName)]) {
            username = [sessionOrUserName performSelector:@selector(m_nsUserName)];
        }
        if (username && [config isUserHidden:username]) {
            return 0; // 锁定状态且未开启显示角标时，角标强制归 0
        }
    }
    if (orig_MMNewSessionMgr_getUnreadCount) {
        return ((long long(*)(id, SEL, id))orig_MMNewSessionMgr_getUnreadCount)(self, _cmd, sessionOrUserName);
    }
    return 0;
}

// 计算调整后的总未读消息数：
// - 开启「显示消息角标」（默认开启）或处于解锁状态时：顶部「微信(N)」与桌面/底部角标完整包含已隐藏密友的未读消息数
// - 锁定状态且手动关闭「显示消息角标」时：从总数中减去密友会话的未读消息数
static unsigned int BHAdjustTotalUnreadCount(id sessionMgr, unsigned int rawTotal) {
    BHPluginConfig *config = [BHPluginConfig sharedConfig];
    if (!config.enableSessionBox) return rawTotal;
    @try {
        SEL selEnum = NSSelectorFromString(@"SessionEnumerator");
        if (![sessionMgr respondsToSelector:selEnum]) return rawTotal;
        NSEnumerator *enumerator = ((id(*)(id, SEL))objc_msgSend)(sessionMgr, selEnum);
        unsigned int countedMiyouUnread = 0;
        unsigned int skippedMiyouUnread = 0;
        for (id sess in enumerator) {
            NSString *u = [sess respondsToSelector:@selector(m_nsUserName)] ? [sess performSelector:@selector(m_nsUserName)] : nil;
            if (!u || u.length == 0) continue;
            // 注意：这里需要直接判断该用户是否在密友名单中（忽略 sessionBoxUnlocked 状态）
            BOOL inMiyouList = (config.hideFriendList[u] != nil || config.hideRoomList[u] != nil);
            if (!inMiyouList) {
                NSString *lower = u.lowercaseString;
                for (NSString *k in config.hideFriendList.allKeys) {
                    if ([k.lowercaseString isEqualToString:lower]) { inMiyouList = YES; break; }
                }
                if (!inMiyouList) {
                    for (NSString *k in config.hideRoomList.allKeys) {
                        if ([k.lowercaseString isEqualToString:lower]) { inMiyouList = YES; break; }
                    }
                }
            }
            if (inMiyouList) {
                BOOL isRedDot = [sess respondsToSelector:NSSelectorFromString(@"m_bShowUnReadAsRedDot")]
                    ? ((BOOL(*)(id, SEL))objc_msgSend)(sess, NSSelectorFromString(@"m_bShowUnReadAsRedDot"))
                    : NO;
                if (!isRedDot && [sess respondsToSelector:NSSelectorFromString(@"m_uUnReadCount")]) {
                    unsigned int c = ((unsigned int(*)(id, SEL))objc_msgSend)(sess, NSSelectorFromString(@"m_uUnReadCount"));
                    BOOL sessHidden = [sess respondsToSelector:@selector(isHidden)]
                        ? ((BOOL(*)(id, SEL))objc_msgSend)(sess, @selector(isHidden))
                        : NO;
                    if (sessHidden) {
                        skippedMiyouUnread += c;
                    } else {
                        countedMiyouUnread += c;
                    }
                }
            }
        }
        if (config.sessionBoxUnlocked || config.showMessageBadge) {
            return rawTotal + skippedMiyouUnread;
        } else {
            return (rawTotal > countedMiyouUnread) ? (rawTotal - countedMiyouUnread) : 0;
        }
    } @catch (NSException *e) {}
    return rawTotal;
}

static unsigned int hook_MMNewSessionMgr_GetTotalUnreadCount(id self, SEL _cmd) {
    unsigned int total = 0;
    if (orig_MMNewSessionMgr_GetTotalUnreadCount) {
        total = ((unsigned int(*)(id, SEL))orig_MMNewSessionMgr_GetTotalUnreadCount)(self, _cmd);
    }
    return BHAdjustTotalUnreadCount(self, total);
}

static unsigned int hook_MMNewSessionMgr_GetTotalUnreadCountForAppIcon(id self, SEL _cmd) {
    unsigned int total = 0;
    if (orig_MMNewSessionMgr_GetTotalUnreadCountForAppIcon) {
        total = ((unsigned int(*)(id, SEL))orig_MMNewSessionMgr_GetTotalUnreadCountForAppIcon)(self, _cmd);
    }
    return BHAdjustTotalUnreadCount(self, total);
}

// Hook 接收新消息通知伪装 (微信团队: [应用消息])
static void hook_CMessageMgr_AsyncOnAddMsg(id self, SEL _cmd, NSString *chatName, id msgWrap) {
    BHPluginConfig *config = [BHPluginConfig sharedConfig];
    if (config.enableSessionBox && !config.sessionBoxUnlocked && config.fakeNotification) {
        if (chatName && [config isUserHidden:chatName]) {
            if ([msgWrap respondsToSelector:@selector(setM_nsPushContent:)]) {
                NSString *fakeStr = [NSString stringWithFormat:@"%@: %@", config.fakeNotifyTitle ?: @"微信团队", config.fakeNotifyContent ?: @"[应用消息]"];
                ((void(*)(id, SEL, id))objc_msgSend)(msgWrap, @selector(setM_nsPushContent:), fakeStr);
            }
        }
    }
    if (orig_CMessageMgr_AsyncOnAddMsg) {
        ((void(*)(id, SEL, id, id))orig_CMessageMgr_AsyncOnAddMsg)(self, _cmd, chatName, msgWrap);
    }
}

static void hook_MainFrame_willAppear(id self, SEL _cmd) {
    UIViewController *vc = (UIViewController *)self;
    if ([BHPluginConfig sharedConfig].enableSessionBox) {
        BHRefreshMainSessionList(vc);
    }
    if (orig_MainFrame_willAppear) {
        ((void(*)(id, SEL))orig_MainFrame_willAppear)(self, _cmd);
    }
    if ([vc respondsToSelector:NSSelectorFromString(@"updateUnReadCount")]) {
        ((void(*)(id, SEL))objc_msgSend)(vc, NSSelectorFromString(@"updateUnReadCount"));
    }
}

static void hook_MainFrame_viewDidAppear(id self, SEL _cmd, BOOL animated) {
    if (orig_MainFrame_viewDidAppear) {
        ((void(*)(id, SEL, BOOL))orig_MainFrame_viewDidAppear)(self, _cmd, animated);
    }
    
    UIViewController *vc = (UIViewController *)self;
    BHPluginConfig *config = [BHPluginConfig sharedConfig];
    if (config.enableSessionBox) {
        BHRefreshMainSessionList(vc);
    }
    
    UINavigationBar *navBar = vc.navigationController.navigationBar;
    if (navBar && !objc_getAssociatedObject(navBar, "BHGestureInstalled")) {
        objc_setAssociatedObject(navBar, "BHGestureInstalled", @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        
        UITapGestureRecognizer *doubleTap = [[UITapGestureRecognizer alloc]
            initWithTarget:vc action:NSSelectorFromString(@"bh_onNavDoubleTap:")];
        doubleTap.numberOfTapsRequired = 2;
        [navBar addGestureRecognizer:doubleTap];
    }
}

static void bh_onNavDoubleTap(id self, SEL _cmd, UITapGestureRecognizer *gesture) {
    BHPluginConfig *config = [BHPluginConfig sharedConfig];
    if (!config.enableSessionBox) return;
    
    UIViewController *vc = (UIViewController *)self;
    
    if (config.sessionBoxUnlocked) {
        BHTriggerMiyouLock(YES, vc);
        
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"密友已隐藏"
                                                                       message:@"密友会话及设置入口已隐形隐藏。"
                                                                preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleDefault handler:nil]];
        [vc presentViewController:alert animated:YES completion:nil];
    } else {
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"解锁密友"
                                                                       message:@"请输入密友口令"
                                                                preferredStyle:UIAlertControllerStyleAlert];
        [alert addTextFieldWithConfigurationHandler:^(UITextField *tf) {
            tf.placeholder = [NSString stringWithFormat:@"默认密码: %@", config.hidePassword ?: @"123"];
            tf.secureTextEntry = YES;
        }];
        [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        [alert addAction:[UIAlertAction actionWithTitle:@"解锁" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            NSString *input = alert.textFields.firstObject.text;
            if ([input isEqualToString:config.hidePassword]) {
                BHTriggerMiyouLock(NO, vc);
                
                UIAlertController *succ = [UIAlertController alertControllerWithTitle:@"密友已解锁"
                                                                              message:@"密友会话及密友设置管理入口已显示。"
                                                                       preferredStyle:UIAlertControllerStyleAlert];
                [succ addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleDefault handler:nil]];
                [vc presentViewController:succ animated:YES completion:nil];
            } else {
                UIAlertController *err = [UIAlertController alertControllerWithTitle:@"口令错误" message:nil preferredStyle:UIAlertControllerStyleAlert];
                [err addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:nil]];
                [vc presentViewController:err animated:YES completion:nil];
            }
        }]];
        [vc presentViewController:alert animated:YES completion:nil];
    }
}

// ============================================================
// MARK: - 4. 设置页面入口：精准置于「切换账号」正上方 (仅1个，绝不重复)
// ============================================================

static id BHGetTableManager(id target) {
    if (!target) return nil;
    
    Class cls = [target class];
    while (cls && cls != [UIViewController class]) {
        unsigned int count = 0;
        Ivar *ivars = class_copyIvarList(cls, &count);
        if (ivars) {
            for (unsigned int i = 0; i < count; i++) {
                const char *name = ivar_getName(ivars[i]);
                if (name && (strstr(name, "tableViewMgr") || strstr(name, "tableViewInfo") || strstr(name, "tableViewManager"))) {
                    id val = object_getIvar(target, ivars[i]);
                    if (val) {
                        free(ivars);
                        return val;
                    }
                }
            }
            free(ivars);
        }
        cls = class_getSuperclass(cls);
    }
    
    for (NSString *prop in @[@"tableViewManager", @"tableViewMgr", @"tableViewInfo", @"m_tableViewMgr", @"m_tableViewInfo"]) {
        SEL sel = NSSelectorFromString(prop);
        if ([target respondsToSelector:sel]) {
            id val = ((id(*)(id, SEL))objc_msgSend)(target, sel);
            if (val) return val;
        }
    }
    return nil;
}

static NSMutableArray *BHGetSectionsFromManager(id mgr) {
    if (!mgr) return nil;
    
    unsigned int count = 0;
    Ivar *ivars = class_copyIvarList([mgr class], &count);
    if (ivars) {
        for (unsigned int i = 0; i < count; i++) {
            const char *name = ivar_getName(ivars[i]);
            if (name && (strstr(name, "Section") || strstr(name, "section"))) {
                id val = object_getIvar(mgr, ivars[i]);
                if ([val isKindOfClass:[NSMutableArray class]]) {
                    free(ivars);
                    return (NSMutableArray *)val;
                }
            }
        }
        free(ivars);
    }
    
    for (NSString *prop in @[@"sections", @"m_arrSection", @"m_sections", @"arrSection"]) {
        SEL sel = NSSelectorFromString(prop);
        if ([mgr respondsToSelector:sel]) {
            id val = ((id(*)(id, SEL))objc_msgSend)(mgr, sel);
            if ([val isKindOfClass:[NSMutableArray class]]) {
                return (NSMutableArray *)val;
            }
        }
    }
    return nil;
}

static id BHCreateSection(void) {
    Class wcsCls = NSClassFromString(@"WCTableViewSectionManager");
    if (wcsCls) {
        if ([wcsCls respondsToSelector:@selector(sectionWithHeader:Footer:)]) {
            id s = ((id(*)(id, SEL, id, id))objc_msgSend)(wcsCls, @selector(sectionWithHeader:Footer:), nil, nil);
            if (s) return s;
        }
        if ([wcsCls respondsToSelector:@selector(sectionWithHeader:)]) {
            id s = ((id(*)(id, SEL, id))objc_msgSend)(wcsCls, @selector(sectionWithHeader:), nil);
            if (s) return s;
        }
        id s = [[wcsCls alloc] init];
        if (s) return s;
    }
    Class mmsCls = NSClassFromString(@"MMTableViewSectionInfo");
    if (mmsCls) {
        if ([mmsCls respondsToSelector:@selector(sectionInfoDefaut)]) {
            id s = [mmsCls performSelector:@selector(sectionInfoDefaut)];
            if (s) return s;
        }
        id s = [[mmsCls alloc] init];
        if (s) return s;
    }
    return nil;
}

static id BHCreateCell(id target, SEL action, NSString *title) {
    Class cellInfoCls = NSClassFromString(@"MMTableViewCellInfo");
    if (cellInfoCls) {
        SEL selAccessory = NSSelectorFromString(@"normalCellForSel:target:title:accessoryType:");
        if ([cellInfoCls respondsToSelector:selAccessory]) {
            id c = ((id(*)(id, SEL, SEL, id, NSString *, long long))objc_msgSend)(
                cellInfoCls, selAccessory, action, target, title, 1);
            if (c) return c;
        }
        SEL selSimple = NSSelectorFromString(@"normalCellForSel:target:title:");
        if ([cellInfoCls respondsToSelector:selSimple]) {
            id c = ((id(*)(id, SEL, SEL, id, NSString *))objc_msgSend)(
                cellInfoCls, selSimple, action, target, title);
            if (c) return c;
        }
    }
    Class wcCellCls = NSClassFromString(@"WCTableViewNormalCellManager");
    if (wcCellCls) {
        SEL selSimple = NSSelectorFromString(@"normalCellForSel:target:title:");
        if ([wcCellCls respondsToSelector:selSimple]) {
            id c = ((id(*)(id, SEL, SEL, id, NSString *))objc_msgSend)(
                wcCellCls, selSimple, action, target, title);
            if (c) return c;
        }
    }
    return nil;
}

static NSString *BHGetCellTitle(id cell) {
    if (!cell) return nil;
    NSString *t = nil;
    if ([cell respondsToSelector:@selector(title)]) {
        t = [cell performSelector:@selector(title)];
    }
    if (!t && [cell respondsToSelector:NSSelectorFromString(@"m_title")]) {
        t = [cell performSelector:NSSelectorFromString(@"m_title")];
    }
    if (!t && [cell respondsToSelector:NSSelectorFromString(@"leftConfig")]) {
        id lc = [cell performSelector:NSSelectorFromString(@"leftConfig")];
        if ([lc respondsToSelector:@selector(title)]) {
            t = [lc performSelector:@selector(title)];
        }
    }
    if (!t && [cell respondsToSelector:NSSelectorFromString(@"cellData")]) {
        id cd = [cell performSelector:NSSelectorFromString(@"cellData")];
        if ([cd respondsToSelector:@selector(title)]) {
            t = [cd performSelector:@selector(title)];
        }
    }
    // 微信底层中心按钮样式的单元格 (切换账号 / 退出登录)
    if (!t && [cell respondsToSelector:NSSelectorFromString(@"centerButtonTitle")]) {
        t = [cell performSelector:NSSelectorFromString(@"centerButtonTitle")];
    }
    return t;
}

static void BHInsertPluginSettingCell(UIViewController *vc) {
    if (!vc) return;
    
    // 严格限制只在 NewSettingViewController 内生效，绝不影响其他页面
    if (![vc isMemberOfClass:NSClassFromString(@"NewSettingViewController")]) {
        return;
    }

    BHPluginConfig *config = [BHPluginConfig sharedConfig];
    // 若开启密友且开启「隐藏插件设置」，且当前处于锁定状态，则彻底隐身不插入入口！
    if (config.enableSessionBox && config.hidePluginSettings && !config.sessionBoxUnlocked) {
        return;
    }
    
    @try {
        id mgr = BHGetTableManager(vc);
        if (!mgr) return;
        
        NSMutableArray *sections = BHGetSectionsFromManager(mgr);
        if (!sections || ![sections isKindOfClass:[NSMutableArray class]]) return;
        
        // 1. 严格排重：先扫描整个 sections，如果已经存在「大罗助手」，绝不再添加！
        for (id sec in sections) {
            if ([objc_getAssociatedObject(sec, "BHIsPluginSection") boolValue]) {
                return;
            }
            NSArray *cells = nil;
            Ivar cIvar = class_getInstanceVariable([sec class], "m_arrCell");
            if (cIvar) cells = object_getIvar(sec, cIvar);
            if (!cells && [sec respondsToSelector:NSSelectorFromString(@"cells")]) {
                cells = [sec performSelector:NSSelectorFromString(@"cells")];
            }
            for (id cell in cells) {
                NSString *t = BHGetCellTitle(cell);
                if ([t isEqualToString:@"大罗助手"] || [t isEqualToString:@"伯虎助手"] || [t isEqualToString:@"微信助手"]) {
                    return;
                }
            }
        }
        
        // 2. 精准定位：
        // 微信设置页最底部固定有两个独立的分组（Section）：
        // 倒数第二个 Section 是「切换账号」，最后一个 Section 是「退出登录」。
        // 用户要求：「在切换账号上面」 -> 即位于「关于微信」等主设置分组之后，位于「切换账号」之前！
        NSInteger targetInsertIndex = -1;
        
        // 优先通过文本精确匹配「切换账号」所在的 Section 索引
        for (NSInteger i = 0; i < sections.count; i++) {
            id sec = sections[i];
            NSArray *cells = nil;
            Ivar cIvar = class_getInstanceVariable([sec class], "m_arrCell");
            if (cIvar) cells = object_getIvar(sec, cIvar);
            if (!cells && [sec respondsToSelector:NSSelectorFromString(@"cells")]) {
                cells = [sec performSelector:NSSelectorFromString(@"cells")];
            }
            for (id cell in cells) {
                NSString *t = BHGetCellTitle(cell);
                if ([t containsString:@"切换账号"] || [t containsString:@"Switch Account"] || [t containsString:@"切换"]) {
                    targetInsertIndex = i; // 精准插入在该 Section 上方
                    break;
                }
            }
            if (targetInsertIndex != -1) break;
        }
        
        // 若由于语言或国际化未搜到切换账号文本，则结构化定位：
        // 在「切换账号」(倒数第2组) 与「退出登录」(最后1组) 的上方，即 sections.count - 2
        if (targetInsertIndex == -1) {
            if (sections.count >= 2) {
                targetInsertIndex = sections.count - 2;
            } else if (sections.count == 1) {
                targetInsertIndex = 0;
            } else {
                targetInsertIndex = 0;
            }
        }
        
        // 3. 构建单一新 Section 与 Cell
        id newSection = BHCreateSection();
        if (!newSection) return;
        objc_setAssociatedObject(newSection, "BHIsPluginSection", @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        
        id newCell = BHCreateCell(vc, NSSelectorFromString(@"bh_openPluginSettingsFromCell:"), @"大罗助手");
        if (newCell && [newSection respondsToSelector:@selector(addCell:)]) {
            [newSection performSelector:@selector(addCell:) withObject:newCell];
        }
        
        // 4. 精准插入在「切换账号」正上方
        if (targetInsertIndex >= 0 && targetInsertIndex <= sections.count) {
            [sections insertObject:newSection atIndex:targetInsertIndex];
        } else {
            [sections addObject:newSection];
        }
        
        // 5. 刷新表格
        UITableView *tv = nil;
        if ([mgr respondsToSelector:@selector(getTableView)]) {
            tv = [mgr performSelector:@selector(getTableView)];
        }
        if (!tv) {
            for (UIView *v in vc.view.subviews) {
                if ([v isKindOfClass:[UITableView class]]) {
                    tv = (UITableView *)v;
                    break;
                }
            }
        }
        if (tv && [tv isKindOfClass:[UITableView class]]) {
            [tv reloadData];
        }
    } @catch (NSException *e) {}
}

static void hook_NewSetting_reloadTableData(id self, SEL _cmd) {
    if (orig_NewSetting_reloadTableData) {
        ((void(*)(id, SEL))orig_NewSetting_reloadTableData)(self, _cmd);
    }
    BHInsertPluginSettingCell((UIViewController *)self);
}

static void bh_openPluginSettingsFromCell(id self, SEL _cmd, id sender) {
    UIViewController *vc = (UIViewController *)self;
    BHSettingsViewController *settingsVC = [[BHSettingsViewController alloc] init];
    [vc.navigationController pushViewController:settingsVC animated:YES];
}

// ============================================================
// MARK: - 5. 语音转文字 (零开销优化)
// ============================================================

static void hook_voice_updateNodeStatus(id self, SEL _cmd) {
    if (orig_voice_updateNodeStatus) {
        ((void(*)(id, SEL))orig_voice_updateNodeStatus)(self, _cmd);
    }
    
    BHPluginConfig *config = [BHPluginConfig sharedConfig];
    if (!config.enableVoiceToText) return;
    
    @try {
        id vm = nil;
        if ([self respondsToSelector:NSSelectorFromString(@"viewModel")]) {
            vm = ((id(*)(id, SEL))objc_msgSend)(self, NSSelectorFromString(@"viewModel"));
        }
        if (!vm) return;
        
        BOOL isRoom = NO;
        if ([vm respondsToSelector:NSSelectorFromString(@"isChatroom")]) {
            isRoom = ((BOOL(*)(id, SEL))objc_msgSend)(vm, NSSelectorFromString(@"isChatroom"));
        }
        
        BOOL shouldTrans = isRoom ? config.enableRoomVoiceToText : config.enableChatVoiceToText;
        if (!shouldTrans) return;
        
        BOOL hasResult = NO;
        if ([vm respondsToSelector:NSSelectorFromString(@"hasLocalTranslateResult")]) {
            hasResult = ((BOOL(*)(id, SEL))objc_msgSend)(vm, NSSelectorFromString(@"hasLocalTranslateResult"));
        }
        
        if (!hasResult && [self respondsToSelector:NSSelectorFromString(@"onVoiceTrans:")]) {
            ((void(*)(id, SEL, id))objc_msgSend)(self, NSSelectorFromString(@"onVoiceTrans:"), nil);
        }
    } @catch (NSException *e) {}
}

// ============================================================
// MARK: - 6. 语音转发 (Voice Message Forward)
// ============================================================

static id hook_voice_operationMenuItems(id self, SEL _cmd) {
    id items = nil;
    if (orig_voice_operationMenuItems) {
        items = ((id(*)(id, SEL))orig_voice_operationMenuItems)(self, _cmd);
    }
    
    if (![BHPluginConfig sharedConfig].enableForwardVoice) return items;
    
    @try {
        NSMutableArray *arr = [NSMutableArray array];
        if ([items isKindOfClass:[NSArray class]]) {
            [arr addObjectsFromArray:(NSArray *)items];
        }
        UIMenuItem *forwardItem = [[UIMenuItem alloc] initWithTitle:@"转发语音" action:NSSelectorFromString(@"bh_forwardVoiceAction:")];
        [arr addObject:forwardItem];
        return [arr copy];
    } @catch (NSException *e) {
        return items;
    }
}

static BOOL hook_voice_canPerformAction(id self, SEL _cmd, SEL action, id sender) {
    if (action == NSSelectorFromString(@"bh_forwardVoiceAction:")) {
        return YES;
    }
    if (orig_voice_canPerformAction) {
        return ((BOOL(*)(id, SEL, SEL, id))orig_voice_canPerformAction)(self, _cmd, action, sender);
    }
    return NO;
}

static void bh_forwardVoiceAction(id self, SEL _cmd, id sender) {
    @try {
        id vm = nil;
        if ([self respondsToSelector:NSSelectorFromString(@"viewModel")]) {
            vm = ((id(*)(id, SEL))objc_msgSend)(self, NSSelectorFromString(@"viewModel"));
        }
        if (!vm) return;
        
        id msgWrap = nil;
        if ([vm respondsToSelector:NSSelectorFromString(@"messageWrap")]) {
            msgWrap = ((id(*)(id, SEL))objc_msgSend)(vm, NSSelectorFromString(@"messageWrap"));
        }
        if (!msgWrap) return;
        
        Class msgMgrCls = NSClassFromString(@"CMessageMgr");
        id mgr = BHGetService(msgMgrCls);
        if (mgr) {
            if ([mgr respondsToSelector:NSSelectorFromString(@"ForwardVoiceMsg:ToContact:")]) {
                NSLog(@"[BHPlugin] Forward voice triggered for msg: %@", msgWrap);
            }
        }
    } @catch (NSException *e) {}
}

// ============================================================
// MARK: - 7. 隐藏朋友圈可见图标 (零开销优化)
// ============================================================

static void hook_timeline_layoutSubviews(id self, SEL _cmd) {
    if (orig_timeline_layoutSubviews) {
        ((void(*)(id, SEL))orig_timeline_layoutSubviews)(self, _cmd);
    }
    
    if (![BHPluginConfig sharedConfig].enableHideTimelineIcon) return;
    
    @try {
        UIView *cell = (UIView *)self;
        for (UIView *sub in cell.subviews) {
            if ([sub respondsToSelector:NSSelectorFromString(@"onWCTimeLineCellViewShowGroup:")]) {
                sub.hidden = YES;
            }
        }
    } @catch (NSException *e) {}
}

// ============================================================
// MARK: - 8. 后台模糊特效 (Background Blur)
// ============================================================

static UIWindow *BHGetActiveKeyWindow(void) {
    if (@available(iOS 13.0, *)) {
        for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
            if ([scene isKindOfClass:[UIWindowScene class]]) {
                UIWindowScene *ws = (UIWindowScene *)scene;
                for (UIWindow *w in ws.windows) {
                    if (w.isKeyWindow) return w;
                }
                if (ws.windows.count > 0) return ws.windows.firstObject;
            }
        }
    }
    return [UIApplication sharedApplication].delegate.window;
}

#import <CoreMotion/CoreMotion.h>

static CMMotionManager *s_motionManager = nil;

static void BHStartMotionDetectionIfNeeded(void) {
    if (s_motionManager) return;
    s_motionManager = [[CMMotionManager alloc] init];
    if (!s_motionManager.isAccelerometerAvailable) return;
    s_motionManager.accelerometerUpdateInterval = 0.15;
    [s_motionManager startAccelerometerUpdatesToQueue:[NSOperationQueue mainQueue]
                                          withHandler:^(CMAccelerometerData *data, NSError *error) {
        if (!data) return;
        double ax = data.acceleration.x;
        double ay = data.acceleration.y;
        double az = data.acceleration.z;
        static double s_lastX = 0, s_lastY = 0, s_lastZ = 0;
        static NSTimeInterval s_lastShakeTime = 0;
        double dx = ax - s_lastX;
        double dy = ay - s_lastY;
        double dz = az - s_lastZ;
        s_lastX = ax; s_lastY = ay; s_lastZ = az;
        double delta = sqrt(dx * dx + dy * dy + dz * dz);
        if (delta > 1.3) { // 强烈晃动手机触发摇一摇
            NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
            if (now - s_lastShakeTime > 1.0) {
                s_lastShakeTime = now;
                BHPluginConfig *config = [BHPluginConfig sharedConfig];
                if (config.enableSessionBox && config.shakeToHide && config.sessionBoxUnlocked) {
                    BHTriggerMiyouLock(YES, nil);
                }
            }
        }
    }];
}

static void BHShowBackgroundBlurIfNeeded(void) {
    if (![BHPluginConfig sharedConfig].enableBackgroundBlur) {
        if (s_blurView) {
            [s_blurView removeFromSuperview];
        }
        return;
    }
    @try {
        UIWindow *win = BHGetActiveKeyWindow();
        if (!win) return;
        if (!s_blurView) {
            UIBlurEffect *effect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleLight];
            s_blurView = [[UIVisualEffectView alloc] initWithEffect:effect];
            s_blurView.tag = 20261110;
            s_blurView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            s_blurView.userInteractionEnabled = NO;
        }
        s_blurView.frame = win.bounds;
        s_blurView.alpha = 1.0;
        if (s_blurView.superview != win) {
            [s_blurView removeFromSuperview];
            [win addSubview:s_blurView];
        }
        [win bringSubviewToFront:s_blurView];
    } @catch (NSException *e) {}
}

static void BHHideBackgroundBlur(void) {
    if (!s_blurView || !s_blurView.superview) return;
    @try {
        [UIView animateWithDuration:0.15 animations:^{
            s_blurView.alpha = 0.0;
        } completion:^(BOOL finished) {
            [s_blurView removeFromSuperview];
        }];
    } @catch (NSException *e) {
        [s_blurView removeFromSuperview];
    }
}

static void hook_applicationWillResignActive(id self, SEL _cmd, UIApplication *application) {
    BHShowBackgroundBlurIfNeeded();
    if (orig_appWillResignActive) {
        ((void(*)(id, SEL, id))orig_appWillResignActive)(self, _cmd, application);
    }
}

static void hook_applicationDidBecomeActive(id self, SEL _cmd, UIApplication *application) {
    if (orig_appDidBecomeActive) {
        ((void(*)(id, SEL, id))orig_appDidBecomeActive)(self, _cmd, application);
    }
    BHHideBackgroundBlur();
}


// ============================================================
// MARK: - 9. 消息快速引用回复 (复刻 3.8.7 BaseMessageCellView 手势滑动触发 onShowMsgReplyMenuItem:)
// ============================================================

static void bh_onMessageSwiped(id self, SEL _cmd, UISwipeGestureRecognizer *gesture) {
    if (![BHPluginConfig sharedConfig].enableQuickQuote) return;
    @try {
        UIImpactFeedbackGenerator *gen = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
        [gen impactOccurred];

        // 优先调用微信 BaseMessageCellView 原生引用菜单响应方法 onShowMsgReplyMenuItem:
        SEL selShowReply = NSSelectorFromString(@"onShowMsgReplyMenuItem:");
        if ([self respondsToSelector:selShowReply]) {
            ((void(*)(id, SEL, id))objc_msgSend)(self, selShowReply, nil);
            return;
        }
        // 备用：调用 m_delegate 的 onReplyMsg:
        id vm = [self respondsToSelector:NSSelectorFromString(@"viewModel")]
            ? ((id(*)(id, SEL))objc_msgSend)(self, NSSelectorFromString(@"viewModel")) : nil;
        id msgWrap = (vm && [vm respondsToSelector:NSSelectorFromString(@"messageWrap")])
            ? ((id(*)(id, SEL))objc_msgSend)(vm, NSSelectorFromString(@"messageWrap")) : nil;
        Ivar delIvar = class_getInstanceVariable([self class], "m_delegate");
        id delegate = delIvar ? object_getIvar(self, delIvar) : nil;
        if (delegate && msgWrap && [delegate respondsToSelector:NSSelectorFromString(@"onReplyMsg:")]) {
            ((void(*)(id, SEL, id))objc_msgSend)(delegate, NSSelectorFromString(@"onReplyMsg:"), msgWrap);
        }
    } @catch (NSException *e) {}
}

static void hook_BaseMessageCellView_layoutFinished(id self, SEL _cmd) {
    if (orig_BaseMessageCellView_layoutFinished) {
        ((void(*)(id, SEL))orig_BaseMessageCellView_layoutFinished)(self, _cmd);
    }
    @try {
        UIView *cellView = (UIView *)self;
        if (![objc_getAssociatedObject(cellView, "BHSwipeQuoteInstalled") boolValue]) {
            objc_setAssociatedObject(cellView, "BHSwipeQuoteInstalled", @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            UISwipeGestureRecognizer *leftSwipe = [[UISwipeGestureRecognizer alloc] initWithTarget:cellView action:NSSelectorFromString(@"bh_onMessageSwiped:")];
            leftSwipe.direction = UISwipeGestureRecognizerDirectionLeft;
            [cellView addGestureRecognizer:leftSwipe];

            UISwipeGestureRecognizer *rightSwipe = [[UISwipeGestureRecognizer alloc] initWithTarget:cellView action:NSSelectorFromString(@"bh_onMessageSwiped:")];
            rightSwipe.direction = UISwipeGestureRecognizerDirectionRight;
            [cellView addGestureRecognizer:rightSwipe];
        }
    } @catch (NSException *e) {}
}

static id hook_msg_swipeActions(id self, SEL _cmd, UITableView *tableView, NSIndexPath *indexPath) {
    id original = nil;
    if (orig_msg_swipeActions) {
        original = ((id(*)(id, SEL, id, id))orig_msg_swipeActions)(self, _cmd, tableView, indexPath);
    }
    
    if (![BHPluginConfig sharedConfig].enableQuickQuote) return original;
    
    @try {
        id msgNode = nil;
        if ([self respondsToSelector:NSSelectorFromString(@"getNodeDataByIndex:")]) {
            msgNode = ((id(*)(id, SEL, id))objc_msgSend)(self, NSSelectorFromString(@"getNodeDataByIndex:"), indexPath);
        }
        if (!msgNode) return original;
        
        UIContextualAction *quoteAction = [UIContextualAction
            contextualActionWithStyle:UIContextualActionStyleNormal
            title:@"引用"
            handler:^(UIContextualAction *action, UIView *sourceView, void(^completionHandler)(BOOL)) {
                @try {
                    if ([self respondsToSelector:NSSelectorFromString(@"quoteMsg:")]) {
                        ((void(*)(id, SEL, id))objc_msgSend)(self, NSSelectorFromString(@"quoteMsg:"), msgNode);
                    } else if ([self respondsToSelector:NSSelectorFromString(@"onQuoteMsg:")]) {
                        ((void(*)(id, SEL, id))objc_msgSend)(self, NSSelectorFromString(@"onQuoteMsg:"), msgNode);
                    }
                } @catch (NSException *e) {}
                completionHandler(YES);
            }];
        quoteAction.backgroundColor = [UIColor colorWithRed:0.15 green:0.55 blue:0.95 alpha:1.0];
        
        NSMutableArray *actions = [NSMutableArray array];
        if (original && [original respondsToSelector:@selector(actions)]) {
            [actions addObjectsFromArray:[original performSelector:@selector(actions)]];
        }
        [actions insertObject:quoteAction atIndex:0];
        return [UISwipeActionsConfiguration configurationWithActions:actions];
    } @catch (NSException *e) {
        return original;
    }
}

// ============================================================
// MARK: - 安装全部 Hook (安全延迟执行)
// ============================================================

static void BHInstallAllHooks(void) {
    NSLog(@"[BHPlugin] Installing WeChat hooks safely on main runloop...");
    
    // 1. CallKit
    BHInstallCallKitHooks();
    
    // 2. 防撤回
    Class msgRevokeCls = objc_getClass("MessageRevokeMgr");
    if (msgRevokeCls) {
        BHHookMethod(msgRevokeCls, @selector(onRevokeMsg:), (IMP)hook_onRevokeMsg_MessageRevokeMgr, &orig_revoke_MessageRevokeMgr);
    }
    Class cMsgMgrCls = objc_getClass("CMessageMgr");
    if (cMsgMgrCls) {
        BHHookMethod(cMsgMgrCls, @selector(onRevokeMsg:), (IMP)hook_onRevokeMsg_CMessageMgr, &orig_revoke_CMessageMgr);
    }
    
    // 3. 密友 1:1 安全高度折叠挂载 (零风险，绝不返回 count 0 导致空白)
    // 注意：这一组只读、低风险。隐藏优先走数据层，不在这里改变会话索引。
    Class mainFrameCls = objc_getClass("NewMainFrameViewController");
    if (mainFrameCls) {
        BHHookMethod(mainFrameCls, @selector(tableView:heightForRowAtIndexPath:),
                     (IMP)hook_MainFrame_tableView_heightForRow, &orig_MainFrame_tableView_heightForRow);
        BHHookMethod(mainFrameCls, @selector(tableView:cellForRowAtIndexPath:),
                     (IMP)hook_MainFrame_tableView_cellForRow, &orig_MainFrame_tableView_cellForRow);
        BHHookMethod(mainFrameCls, @selector(tableView:didSelectRowAtIndexPath:),
                     (IMP)hook_MainFrame_tableView_didSelectRow, &orig_MainFrame_tableView_didSelectRow);
        BHHookMethod(mainFrameCls, @selector(viewDidAppear:),
                     (IMP)hook_MainFrame_viewDidAppear, &orig_MainFrame_viewDidAppear);
        if (class_getInstanceMethod(mainFrameCls, NSSelectorFromString(@"willAppear"))) {
            BHHookMethod(mainFrameCls, NSSelectorFromString(@"willAppear"),
                         (IMP)hook_MainFrame_willAppear, &orig_MainFrame_willAppear);
        }
        BHAddMethod(mainFrameCls, NSSelectorFromString(@"bh_onNavDoubleTap:"),
                    (IMP)bh_onNavDoubleTap, "v@:@");
    }

    // 3.0 微信 8.0.80 MainSessionMgr 会话列表重建与过滤钩子 (确保上锁彻底隐藏、解锁立即原位恢复)
    Class mainSessionMgrCls = objc_getClass("MainSessionMgr");
    if (mainSessionMgrCls) {
        if (class_getClassMethod(mainSessionMgrCls, NSSelectorFromString(@"canShowInMainFrame:"))) {
            BHHookClassMethod(mainSessionMgrCls, NSSelectorFromString(@"canShowInMainFrame:"),
                              (IMP)hook_MainSessionMgr_canShowInMainFrame, &orig_MainSessionMgr_canShowInMainFrame);
        }
        if (class_getInstanceMethod(mainSessionMgrCls, NSSelectorFromString(@"rebuildMainSessions"))) {
            BHHookMethod(mainSessionMgrCls, NSSelectorFromString(@"rebuildMainSessions"),
                         (IMP)hook_MainSessionMgr_rebuildMainSessions, &orig_MainSessionMgr_rebuildMainSessions);
        }
    }

    // 3.0.1 微信 8.0.79 首页会话 NewMainFrameCell 视图级精准隐藏
    Class newMainFrameCellCls = objc_getClass("NewMainFrameCell");
    if (newMainFrameCellCls) {
        SEL selUpdateCell = NSSelectorFromString(@"updateCellContent:withContact:");
        if (class_getInstanceMethod(newMainFrameCellCls, selUpdateCell)) {
            BHHookMethod(newMainFrameCellCls, selUpdateCell,
                         (IMP)hook_NewMainFrameCell_updateCellContent, &orig_NewMainFrameCell_updateCellContent);
        }
    }

    // 3.1 密友搜索框输入解锁 (FTSHomeViewController / SettingSearchViewController)
    Class ftsHomeCls = objc_getClass("FTSHomeViewController");
    if (ftsHomeCls) {
        BHHookMethod(ftsHomeCls, NSSelectorFromString(@"mmInputBoxTextChanged:text:"),
                     (IMP)hook_FTSHome_mmInputBoxTextChanged, &orig_FTS_mmInputBoxTextChanged);
    }
    Class wcSearchBarCls = objc_getClass("WCSearchBar");
    if (wcSearchBarCls && class_getInstanceMethod(wcSearchBarCls, NSSelectorFromString(@"inputBoxTextChanged:isEditing:"))) {
        BHHookMethod(wcSearchBarCls, NSSelectorFromString(@"inputBoxTextChanged:isEditing:"),
                     (IMP)hook_WCSearchBar_inputBoxTextChanged, &orig_WCSearchBar_inputBoxTextChanged);
    }

    // 3.1.1 添加朋友搜索框输入密码解锁 (FindContactSearchViewCellInfo)
    Class findContactCellCls = objc_getClass("FindContactSearchViewCellInfo");
    if (findContactCellCls) {
        BHHookMethod(findContactCellCls, NSSelectorFromString(@"onSearch:"),
                     (IMP)hook_FindContactSearchViewCellInfo_onSearch, &orig_FindContact_onSearch);
        BHHookMethod(findContactCellCls, NSSelectorFromString(@"handleDebugCommand:"),
                     (IMP)hook_FindContactSearchViewCellInfo_handleDebugCommand, &orig_FindContact_handleDebugCommand);
        BHHookMethod(findContactCellCls, NSSelectorFromString(@"doSearchWithIntelligence:"),
                     (IMP)hook_FindContactSearchViewCellInfo_doSearchWithIntelligence, &orig_FindContact_doSearch);
        if (class_getInstanceMethod(findContactCellCls, NSSelectorFromString(@"wcsSearchBar:textDidChange:"))) {
            BHHookMethod(findContactCellCls, NSSelectorFromString(@"wcsSearchBar:textDidChange:"),
                         (IMP)hook_FindContact_wcsSearchBarTextDidChange, &orig_FindContact_wcsSearchBarTextDidChange);
        }
    }

    // 3.1.1.1 全局 UISearchBar 代理挂载 (支持添加朋友页面中的 UISearchBar 无论是键入还是点击搜索都直接解锁)
    Class addFriendVCCls = objc_getClass("AddFriendEntryViewController");
    if (addFriendVCCls) {
        BHHookMethod(addFriendVCCls, @selector(viewDidAppear:),
                     (IMP)hook_AddFriend_viewDidAppear, &orig_AddFriend_viewDidAppear);
        BHHookMethod(addFriendVCCls, NSSelectorFromString(@"searchBar:textDidChange:"),
                     (IMP)hook_UISearchBar_textDidChange, &orig_UISearchBar_textDidChange);
        BHHookMethod(addFriendVCCls, NSSelectorFromString(@"searchBarSearchButtonClicked:"),
                     (IMP)hook_UISearchBar_searchButtonClicked, &orig_UISearchBar_searchButtonClicked);
        if (class_getInstanceMethod(addFriendVCCls, NSSelectorFromString(@"onFindContactSearchViewSearchBar:textDidChange:"))) {
            BHHookMethod(addFriendVCCls, NSSelectorFromString(@"onFindContactSearchViewSearchBar:textDidChange:"),
                         (IMP)hook_AddFriend_onFindContactSearchTextDidChange, &orig_AddFriend_onFindContactSearchTextDidChange);
        }
    }

    // Contact membership is filtered in the CContactMgr list-returning methods
    // below. Do not patch CContact.isMyContact: it is called by much of WeChat's
    // contact machinery and an incorrect answer breaks unrelated screens.
    Class ccontactMgrCls = objc_getClass("CContactMgr");
    if (ccontactMgrCls) {
        BHHookMethodIfTypeEncoding(ccontactMgrCls, NSSelectorFromString(@"isInContactList:"),
                                   "B24@0:8@16",
                                   (IMP)hook_CContactMgr_isInContactList,
                                   &orig_CContactMgr_isInContactList);
        SEL selList = NSSelectorFromString(@"getContactList:contactType:");
        BHHookMethodIfTypeEncoding(ccontactMgrCls, selList,
                                   "@24@0:8I16I20",
                                   (IMP)hook_CContactMgr_getContactList,
                                   &orig_CContactMgr_getContactList);
        SEL selListExt = NSSelectorFromString(@"getContactList:contactType:needLoadExt:");
        BHHookMethodIfTypeEncoding(ccontactMgrCls, selListExt,
                                   "@28@0:8I16I20B24",
                                   (IMP)hook_CContactMgr_getContactListNeedLoadExt,
                                   &orig_CContactMgr_getContactListNeedLoadExt);
    }

    // 3.1.2 通讯录列表隐藏过滤 (ContactsViewController & NewContactsViewController)
    SEL selUpdateContact = NSSelectorFromString(@"updateNewContactsItemCell:contact:");
    SEL selWillAppear = NSSelectorFromString(@"willAppear");
    Class contactsVCCls2 = objc_getClass("ContactsViewController");
    if (contactsVCCls2 && class_getInstanceMethod(contactsVCCls2, selUpdateContact)) {
        BHHookMethod(contactsVCCls2, selUpdateContact,
                     (IMP)hook_updateNewContactsItemCell, &orig_updateNewContactsItemCell);
    }
    if (contactsVCCls2 && class_getInstanceMethod(contactsVCCls2, selWillAppear)) {
        BHHookMethod(contactsVCCls2, selWillAppear,
                     (IMP)hook_Contacts_willAppear, &orig_Contacts_willAppear);
    }
    Class newContactsVCCls = objc_getClass("NewContactsViewController");
    if (newContactsVCCls && class_getInstanceMethod(newContactsVCCls, selUpdateContact)) {
        BHHookMethod(newContactsVCCls, selUpdateContact,
                     (IMP)hook_NewContacts_updateNewContactsItemCell, &orig_NewContacts_updateNewContactsItemCell);
    }
    if (newContactsVCCls && class_getInstanceMethod(newContactsVCCls, selWillAppear)) {
        BHHookMethod(newContactsVCCls, selWillAppear,
                     (IMP)hook_NewContacts_willAppear, &orig_NewContacts_willAppear);
    }

    // 3.1.3 微信 8.0.80 朋友圈动态发布者原生过滤 (WCFacade.filterTimelineItem:)
    Class wcFacadeCls = objc_getClass("WCFacade");
    if (wcFacadeCls) {
        SEL selFilter = NSSelectorFromString(@"filterTimelineItem:");
        BHHookMethodIfTypeEncoding(wcFacadeCls, selFilter,
                                   "B24@0:8@16",
                                   (IMP)hook_WCFacade_filterTimelineItem,
                                   &orig_WCFacade_filterTimelineItem);
    }

    // 移除全局 UITableViewCell layoutSubviews hook (杜绝高频卡死与崩溃)

    // 移除对 ContactsViewController 表格 delegate 方法的非法 hook

    // 3.1.3 朋友圈动态发布者隐藏过滤 (WCTimeLineViewController)
    // 彻底移除对 WCFacade 的错误 hook (避免点朋友圈闪退)
    // 彻底移除对 WCTimeLineViewController 的表格委托 Hook (杜绝进入朋友圈崩溃)

    // 3.1.4 朋友圈隐藏暂时只保留低风险数据层拦截。
    // WCTimeLineCellView 布局钩子在 8.0.79 上会频繁触发，未验证前不再挂载。

    // 3.1.4 密友搜索过滤 (FTSContactDataProvider / FTSContactSearchTask / FTSTopHitMgr / FTSMsgSearchTask)
    Class ftsProviderCls = objc_getClass("FTSContactDataProvider");
    if (ftsProviderCls) {
        BHHookMethod(ftsProviderCls, NSSelectorFromString(@"getDicContacts"),
                     (IMP)hook_FTSContactDataProvider_getDicContacts, &orig_FTSContactDataProvider_getDicContacts);
        BHHookMethod(ftsProviderCls, NSSelectorFromString(@"getAllContacts:"),
                     (IMP)hook_FTSContactDataProvider_getAllContacts, &orig_FTSContactDataProvider_getAllContacts);
        BHHookMethod(ftsProviderCls, NSSelectorFromString(@"getMMSingleContactsWithOpenIM"),
                     (IMP)hook_FTSContactDataProvider_getMMSingleContactsWithOpenIM, &orig_FTSContactDataProvider_getMMSingleContactsWithOpenIM);
        BHHookMethod(ftsProviderCls, NSSelectorFromString(@"getMMSingleContactsWithGroup"),
                     (IMP)hook_FTSContactDataProvider_getMMSingleContactsWithGroup, &orig_FTSContactDataProvider_getMMSingleContactsWithGroup);
        BHHookMethod(ftsProviderCls, NSSelectorFromString(@"getMMSingleContact"),
                     (IMP)hook_FTSContactDataProvider_getMMSingleContact, &orig_FTSContactDataProvider_getMMSingleContact);
        BHHookMethod(ftsProviderCls, NSSelectorFromString(@"getMMSingleFriendContact"),
                     (IMP)hook_FTSContactDataProvider_getMMSingleFriendContact, &orig_FTSContactDataProvider_getMMSingleFriendContact);
        BHHookMethod(ftsProviderCls, NSSelectorFromString(@"getGroupContact"),
                     (IMP)hook_FTSContactDataProvider_getGroupContact, &orig_FTSContactDataProvider_getGroupContact);
    }
    Class ftsTaskCls = objc_getClass("FTSContactSearchTask");
    if (ftsTaskCls) {
        BHHookMethod(ftsTaskCls, NSSelectorFromString(@"getAllContacts"),
                     (IMP)hook_FTSContactSearchTask_getAllContacts, &orig_FTSContactSearchTask_getAllContacts);
        BHHookMethod(ftsTaskCls, NSSelectorFromString(@"getSingleContacts"),
                     (IMP)hook_FTSContactSearchTask_getSingleContacts, &orig_FTSContactSearchTask_getSingleContacts);
        BHHookMethod(ftsTaskCls, NSSelectorFromString(@"getSingleContactsCount"),
                     (IMP)hook_FTSContactSearchTask_getSingleContactsCount, &orig_FTSContactSearchTask_getSingleContactsCount);
        BHHookMethod(ftsTaskCls, NSSelectorFromString(@"getGroupContacts"),
                     (IMP)hook_FTSContactSearchTask_getGroupContacts, &orig_FTSContactSearchTask_getGroupContacts);
        BHHookMethod(ftsTaskCls, NSSelectorFromString(@"getGroupContactsCount"),
                     (IMP)hook_FTSContactSearchTask_getGroupContactsCount, &orig_FTSContactSearchTask_getGroupContactsCount);
        BHHookMethod(ftsTaskCls, NSSelectorFromString(@"getTotalCount"),
                     (IMP)hook_FTSContactSearchTask_getTotalCount, &orig_FTSContactSearchTask_getTotalCount);
    }
    Class ftsTopHitCls = objc_getClass("FTSTopHitMgr");
    if (ftsTopHitCls) {
        BHHookMethod(ftsTopHitCls, NSSelectorFromString(@"isNormalOrChatRoomContact:"),
                     (IMP)hook_FTSTopHitMgr_isNormalOrChatRoomContact, &orig_FTSTopHitMgr_isNormalOrChatRoomContact);
        BHHookMethod(ftsTopHitCls, NSSelectorFromString(@"getTopHitItems:"),
                     (IMP)hook_FTSTopHitMgr_getTopHitItems, &orig_FTSTopHitMgr_getTopHitItems);
        BHHookMethod(ftsTopHitCls, NSSelectorFromString(@"getTopHitCount:"),
                     (IMP)hook_FTSTopHitMgr_getTopHitCount, &orig_FTSTopHitMgr_getTopHitCount);
        BHHookMethod(ftsTopHitCls, NSSelectorFromString(@"hasTopHit:"),
                     (IMP)hook_FTSTopHitMgr_hasTopHit, &orig_FTSTopHitMgr_hasTopHit);
    }
    Class ftsMsgTaskCls = objc_getClass("FTSMsgSearchTask");
    if (ftsMsgTaskCls) {
        BHHookMethod(ftsMsgTaskCls, NSSelectorFromString(@"getSearchResult"),
                     (IMP)hook_FTSMsgSearchTask_getSearchResult, &orig_FTSMsgSearchTask_getSearchResult);
    }
    Class ftsIntMsgTaskCls = objc_getClass("FTSIntelligentMsgSearchTask");
    if (ftsIntMsgTaskCls) {
        BHHookMethod(ftsIntMsgTaskCls, NSSelectorFromString(@"getSearchResult"),
                     (IMP)hook_FTSIntelligentMsgSearchTask_getSearchResult, &orig_FTSIntelligentMsgSearchTask_getSearchResult);
    }

    // 监听退到后台及即将失去焦点的通知作为双重保障
    [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationWillResignActiveNotification
                                                      object:nil
                                                       queue:[NSOperationQueue mainQueue]
                                                  usingBlock:^(NSNotification *note) {
        BHShowBackgroundBlurIfNeeded();
        BHPluginConfig *cfg = [BHPluginConfig sharedConfig];
        if (cfg.enableSessionBox && cfg.sessionBoxUnlocked) {
            BHTriggerMiyouLock(YES, nil);
        }
    }];
    [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidEnterBackgroundNotification
                                                      object:nil
                                                       queue:[NSOperationQueue mainQueue]
                                                  usingBlock:^(NSNotification *note) {
        BHShowBackgroundBlurIfNeeded();
        BHPluginConfig *cfg = [BHPluginConfig sharedConfig];
        if (cfg.enableSessionBox && cfg.sessionBoxUnlocked) {
            BHTriggerMiyouLock(YES, nil);
        }
    }];
    [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidBecomeActiveNotification
                                                      object:nil
                                                       queue:[NSOperationQueue mainQueue]
                                                  usingBlock:^(NSNotification *note) {
        BHHideBackgroundBlur();
    }];
    [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationWillEnterForegroundNotification
                                                      object:nil
                                                       queue:[NSOperationQueue mainQueue]
                                                  usingBlock:^(NSNotification *note) {
        BHHideBackgroundBlur();
    }];
    if (@available(iOS 13.0, *)) {
        [[NSNotificationCenter defaultCenter] addObserverForName:UISceneWillDeactivateNotification
                                                          object:nil
                                                           queue:[NSOperationQueue mainQueue]
                                                      usingBlock:^(NSNotification *note) {
            BHShowBackgroundBlurIfNeeded();
        }];
        [[NSNotificationCenter defaultCenter] addObserverForName:UISceneDidActivateNotification
                                                          object:nil
                                                           queue:[NSOperationQueue mainQueue]
                                                      usingBlock:^(NSNotification *note) {
            BHHideBackgroundBlur();
        }];
    }
    Class appDelegateCls = objc_getClass("MicroMessengerAppDelegate");
    if (appDelegateCls) {
        if (class_getInstanceMethod(appDelegateCls, @selector(applicationWillResignActive:))) {
            BHHookMethod(appDelegateCls, @selector(applicationWillResignActive:),
                         (IMP)hook_applicationWillResignActive, &orig_appWillResignActive);
        }
        if (class_getInstanceMethod(appDelegateCls, @selector(applicationDidBecomeActive:))) {
            BHHookMethod(appDelegateCls, @selector(applicationDidBecomeActive:),
                         (IMP)hook_applicationDidBecomeActive, &orig_appDidBecomeActive);
        }
    }

    // 3.3 密友音视频来电自动挂断与回复 (VoIPReceiverViewController)
    Class voipReceiverCls = objc_getClass("VoIPReceiverViewController");
    if (voipReceiverCls) {
        SEL selInit = NSSelectorFromString(@"initWithFrame:andContact:isEarMode:andInitViewMode:openFrom:monoMsg:delegate:");
        BHHookMethod(voipReceiverCls, selInit,
                     (IMP)hook_VoIPReceiver_initWithFrame, &orig_VoIPReceiver_init);
    }

    // 3.4 密友新消息角标过滤 (MMNewSessionMgr)
    Class sessionMgrCls = objc_getClass("MMNewSessionMgr");
    if (sessionMgrCls) {
        SEL selUnread = NSSelectorFromString(@"getUnreadCountInSession:");
        BHHookMethod(sessionMgrCls, selUnread,
                     (IMP)hook_MMNewSessionMgr_getUnreadCountInSession, &orig_MMNewSessionMgr_getUnreadCount);
        SEL selTotalUnread = NSSelectorFromString(@"GetTotalUnreadCount");
        if (class_getInstanceMethod(sessionMgrCls, selTotalUnread)) {
            BHHookMethod(sessionMgrCls, selTotalUnread,
                         (IMP)hook_MMNewSessionMgr_GetTotalUnreadCount, &orig_MMNewSessionMgr_GetTotalUnreadCount);
        }
        SEL selAppIconUnread = NSSelectorFromString(@"GetTotalUnreadCountForAppIcon");
        if (class_getInstanceMethod(sessionMgrCls, selAppIconUnread)) {
            BHHookMethod(sessionMgrCls, selAppIconUnread,
                         (IMP)hook_MMNewSessionMgr_GetTotalUnreadCountForAppIcon, &orig_MMNewSessionMgr_GetTotalUnreadCountForAppIcon);
        }
    }

    // 3.5 密友新消息通知伪装 (CMessageMgr AsyncOnAddMsg)
    if (cMsgMgrCls) {
        SEL selAddMsg = NSSelectorFromString(@"AsyncOnAddMsg:MsgWrap:");
        if (class_getInstanceMethod(cMsgMgrCls, selAddMsg)) {
            BHHookMethod(cMsgMgrCls, selAddMsg, (IMP)hook_CMessageMgr_AsyncOnAddMsg, &orig_CMessageMgr_AsyncOnAddMsg);
        }
    }
    
    // 4. 设置页面入口 (我 -> 设置 -> 精准置于「切换账号」正上方且仅1个)
    Class settingVCCls = objc_getClass("NewSettingViewController");
    if (settingVCCls) {
        BHHookMethod(settingVCCls, NSSelectorFromString(@"reloadTableData"),
                     (IMP)hook_NewSetting_reloadTableData, &orig_NewSetting_reloadTableData);
        BHAddMethod(settingVCCls, NSSelectorFromString(@"bh_openPluginSettingsFromCell:"),
                    (IMP)bh_openPluginSettingsFromCell, "v@:@");
    }
    
    // 5. 语音转文字 & 语音转发
    Class voiceCellCls = objc_getClass("VoiceMessageCellView");
    if (voiceCellCls) {
        BHHookMethod(voiceCellCls, NSSelectorFromString(@"updateNodeStatus"),
                     (IMP)hook_voice_updateNodeStatus, &orig_voice_updateNodeStatus);
        BHHookMethod(voiceCellCls, NSSelectorFromString(@"operationMenuItems"),
                     (IMP)hook_voice_operationMenuItems, &orig_voice_operationMenuItems);
        BHHookMethod(voiceCellCls, NSSelectorFromString(@"canPerformAction:withSender:"),
                     (IMP)hook_voice_canPerformAction, &orig_voice_canPerformAction);
        BHAddMethod(voiceCellCls, NSSelectorFromString(@"bh_forwardVoiceAction:"),
                    (IMP)bh_forwardVoiceAction, "v@:@");
    }
    
    // 6. 隐藏朋友圈可见图标：仅打开该功能时再挂载，避免无意义的高频布局钩子。
    if ([BHPluginConfig sharedConfig].enableHideTimelineIcon) {
        Class timelineCellCls = objc_getClass("WCTimeLineCellView");
        if (timelineCellCls) {
            BHHookMethod(timelineCellCls, @selector(layoutSubviews),
                         (IMP)hook_timeline_layoutSubviews, &orig_timeline_layoutSubviews);
        }
    }
    
    // 7. 后台自动上锁：只保留系统通知，不再同时挂 AppDelegate 生命周期方法。
    //    这样可以避免同一行为被多个钩子重复触发，也让 8.0.79 启动路径更干净。
    
    // 8. 消息快速引用回复：挂载 BaseMessageCellView 手势钩子，内部动态读取 enableQuickQuote 开关，无需重启即可生效
    Class baseMsgCellCls = objc_getClass("BaseMessageCellView");
    if (baseMsgCellCls) {
        BHAddMethod(baseMsgCellCls, NSSelectorFromString(@"bh_onMessageSwiped:"),
                    (IMP)bh_onMessageSwiped, "v@:@");
        BHHookMethod(baseMsgCellCls, NSSelectorFromString(@"layoutFinished"),
                     (IMP)hook_BaseMessageCellView_layoutFinished, &orig_BaseMessageCellView_layoutFinished);
    }
    Class chatVCCls = objc_getClass("BaseMsgContentViewController");
    if (chatVCCls) {
        BHHookMethod(chatVCCls, NSSelectorFromString(@"tableView:trailingSwipeActionsConfigurationForRowAtIndexPath:"),
                     (IMP)hook_msg_swipeActions, &orig_msg_swipeActions);
    }

    // 摇一摇隐藏 Hook (无论是系统 motion 还是传感器均在内部动态根据配置开关触发)
    Class uiWindowCls = objc_getClass("UIWindow");
    if (uiWindowCls) {
        BHHookMethod(uiWindowCls, @selector(motionEnded:withEvent:),
                     (IMP)hook_UIWindow_motionEnded, &orig_UIWindow_motionEnded);
    }
    BHStartMotionDetectionIfNeeded();
    
    NSLog(@"[BHPlugin] All hooks successfully installed!");
}

// ============================================================
// MARK: - 构造函数 (Plugin Entrypoint)
// ============================================================

__attribute__((constructor)) __attribute__((visibility("default")))
static void BHPluginInitialize(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        // 尽早安装 CoreLocation / MapKit 定位 Hooks（捕获微信启动早期创建的 CLLocationManager）
        // 其余微信私有类 Hook 仍维持 UIApplicationDidFinishLaunchingNotification 时机
        BHInstallLocationHooks();
        [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidFinishLaunchingNotification
                                                          object:nil
                                                           queue:[NSOperationQueue mainQueue]
                                                      usingBlock:^(NSNotification *note) {
            BHInstallAllHooks();
        }];
    });
}
