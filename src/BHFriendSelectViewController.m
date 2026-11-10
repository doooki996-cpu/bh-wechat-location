// BHFriendSelectViewController.m - plugin-owned friend/group picker

#import "BHFriendSelectViewController.h"
#import "BHPluginConfig.h"
#import <objc/runtime.h>
#import <objc/message.h>

@interface BHFriendSelectViewController () <UISearchBarDelegate, UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) NSArray *allItems;
@property (nonatomic, strong) NSArray *filteredItems;
@property (nonatomic, strong) NSArray<NSString *> *sectionTitles;
@property (nonatomic, strong) NSArray<NSArray *> *sectionedItems;
@property (nonatomic, assign) BOOL isSearching;
@property (nonatomic, strong) NSMutableOrderedSet *selectedUserNames;
@property (nonatomic, strong) NSMutableDictionary *contactsByUserName;
@property (nonatomic, strong) UISearchBar *searchBar;
@property (nonatomic, strong) UIButton *viewSelectedButton;
@property (nonatomic, strong) UIView *bottomBar;
@property (nonatomic, strong) UIScrollView *avatarScrollView;
@property (nonatomic, strong) UIButton *expandButton;
@property (nonatomic, strong) UIButton *doneButton;
@property (nonatomic, strong) UILabel *emptyTipLabel;
@end

@interface BHSelectedListViewController : UITableViewController
@property (nonatomic, weak) BHFriendSelectViewController *owner;
@property (nonatomic, strong) NSMutableArray<NSString *> *userNames;
@end


@implementation BHFriendSelectViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    @try {
        self.title = self.isGroup ? @"选择群聊" : @"选择朋友";
        self.view.backgroundColor = [UIColor systemGroupedBackgroundColor];

        self.selectedUserNames = [NSMutableOrderedSet orderedSet];
        self.contactsByUserName = [NSMutableDictionary dictionary];
        NSDictionary *existing = self.selectedContacts
            ?: (self.isGroup
                ? [BHPluginConfig sharedConfig].hideRoomList
                : [BHPluginConfig sharedConfig].hideFriendList);
        if ([existing isKindOfClass:[NSDictionary class]]) {
            for (id key in existing.allKeys) {
                if ([key isKindOfClass:[NSString class]]) {
                    [self.selectedUserNames addObject:key];
                }
            }
        }

        self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc]
            initWithTitle:@"取消" style:UIBarButtonItemStylePlain target:self action:@selector(cancelAction)];
        [self updateDoneTitle];

        self.searchBar = [[UISearchBar alloc] initWithFrame:CGRectMake(0, 0, self.view.bounds.size.width, 50)];
        self.searchBar.placeholder = self.isGroup ? @"搜索群聊名称" : @"搜索好友";
        self.searchBar.delegate = self;
        self.searchBar.searchBarStyle = UISearchBarStyleMinimal;
        [self.searchBar sizeToFit];

        [self buildBottomBar];
        [self setupTableView];
        self.tableView.tableHeaderView = self.searchBar;
        [self loadItems];
    } @catch (NSException *e) {
        NSLog(@"[BHPlugin] BHFriendSelectViewController viewDidLoad exception: %@", e);
    }
}

- (void)dealloc {
    [BHPluginConfig sharedConfig].isSelectingContacts = NO;
    self.searchBar.delegate = nil;
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    if (self.isBeingDismissed || self.navigationController.isBeingDismissed) {
        [BHPluginConfig sharedConfig].isSelectingContacts = NO;
    }
}

- (void)viewWillLayoutSubviews {
    [super viewWillLayoutSubviews];
    if (self.searchBar.bounds.size.width < 1) {
        self.searchBar.frame = CGRectMake(0, 0, self.view.bounds.size.width, 44);
    }
}

- (void)cancelAction {
    [BHPluginConfig sharedConfig].isSelectingContacts = NO;
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)doneAction {
    [BHPluginConfig sharedConfig].isSelectingContacts = NO;
    if ([self.delegate respondsToSelector:@selector(didSelectContacts:isGroup:)]) {
        [self.delegate didSelectContacts:self.selectedUserNames.array isGroup:self.isGroup];
    }
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)updateDoneTitle {
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
        initWithTitle:[NSString stringWithFormat:@"完成 (%lu)", (unsigned long)self.selectedUserNames.count]
        style:UIBarButtonItemStyleDone target:self action:@selector(doneAction)];
}

- (void)buildBottomBar {
    CGFloat barH = 56.0;
    UIView *bar = [[UIView alloc] initWithFrame:CGRectMake(0, self.view.bounds.size.height - barH, self.view.bounds.size.width, barH)];
    self.bottomBar = bar;
    bar.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleTopMargin;
    bar.backgroundColor = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
        return tc.userInterfaceStyle == UIUserInterfaceStyleDark ? [UIColor colorWithWhite:0.15 alpha:0.98] : [UIColor colorWithWhite:0.97 alpha:0.98];
    }];

    UIView *line = [[UIView alloc] initWithFrame:CGRectMake(0, 0, bar.bounds.size.width, 0.5)];
    line.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    line.backgroundColor = [UIColor separatorColor];
    [bar addSubview:line];

    // 展开按钮 (小上拉箭头)
    self.expandButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.expandButton.frame = CGRectMake(6, 8, 36, 40);
    [self.expandButton setTitle:@"^" forState:UIControlStateNormal];
    self.expandButton.titleLabel.font = [UIFont systemFontOfSize:18 weight:UIFontWeightBold];
    [self.expandButton setTitleColor:[UIColor secondaryLabelColor] forState:UIControlStateNormal];
    [self.expandButton addTarget:self action:@selector(showSelectedListAction) forControlEvents:UIControlEventTouchUpInside];
    [bar addSubview:self.expandButton];

    // 绿色完成按钮
    self.doneButton = [UIButton buttonWithType:UIButtonTypeCustom];
    self.doneButton.frame = CGRectMake(bar.bounds.size.width - 104, 9, 94, 38);
    self.doneButton.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
    self.doneButton.backgroundColor = [UIColor colorWithRed:0.07 green:0.75 blue:0.38 alpha:1.0];
    self.doneButton.layer.cornerRadius = 6.0;
    self.doneButton.clipsToBounds = YES;
    self.doneButton.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
    [self.doneButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    [self.doneButton addTarget:self action:@selector(doneAction) forControlEvents:UIControlEventTouchUpInside];
    [bar addSubview:self.doneButton];

    // 空提示标签
    self.emptyTipLabel = [[UILabel alloc] initWithFrame:CGRectMake(46, 17, bar.bounds.size.width - 156, 22)];
    self.emptyTipLabel.font = [UIFont systemFontOfSize:13];
    self.emptyTipLabel.textColor = [UIColor secondaryLabelColor];
    self.emptyTipLabel.text = self.isGroup ? @"未选择群聊" : @"未选择好友";
    [bar addSubview:self.emptyTipLabel];

    // 已选头像横向滑动视图
    self.avatarScrollView = [[UIScrollView alloc] initWithFrame:CGRectMake(46, 8, bar.bounds.size.width - 156, 40)];
    self.avatarScrollView.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    self.avatarScrollView.showsHorizontalScrollIndicator = NO;
    self.avatarScrollView.alwaysBounceHorizontal = YES;
    [bar addSubview:self.avatarScrollView];

    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(showSelectedListAction)];
    [self.avatarScrollView addGestureRecognizer:tap];

    [self.view addSubview:bar];
}

- (void)setupTableView {
    self.tableView = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStyleGrouped];
    self.tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    self.tableView.backgroundColor = [UIColor systemGroupedBackgroundColor];
    self.tableView.contentInset = UIEdgeInsetsMake(0, 0, 64, 0);
    self.tableView.sectionIndexColor = [UIColor labelColor];
    self.tableView.sectionIndexBackgroundColor = [UIColor clearColor];
    [self.view addSubview:self.tableView];
    [self.view bringSubviewToFront:self.bottomBar];
}

- (id)serviceForClass:(Class)cls {
    return BHGetService(cls);
}

- (NSString *)userNameForContact:(id)contact {
    if (!contact || ![contact respondsToSelector:@selector(isEqual:)]) return nil;
    @try {
        if ([contact respondsToSelector:@selector(m_nsUsrName)]) {
            id u = [contact performSelector:@selector(m_nsUsrName)];
            if ([u isKindOfClass:[NSString class]] && ((NSString *)u).length > 0) return u;
        }
        if ([contact respondsToSelector:@selector(m_nsUserName)]) {
            id u = [contact performSelector:@selector(m_nsUserName)];
            if ([u isKindOfClass:[NSString class]] && ((NSString *)u).length > 0) return u;
        }
    } @catch (NSException *e) {}
    return nil;
}

- (NSString *)displayNameForContact:(id)contact {
    if (!contact || ![contact respondsToSelector:@selector(isEqual:)]) return self.isGroup ? @"微信群聊" : @"微信好友";
    @try {
        if ([contact respondsToSelector:@selector(m_nsRemark)]) {
            NSString *remark = [contact performSelector:@selector(m_nsRemark)];
            if ([remark isKindOfClass:[NSString class]] && remark.length > 0) return remark;
        }
        if ([contact respondsToSelector:@selector(getContactDisplayName)]) {
            NSString *name = [contact performSelector:@selector(getContactDisplayName)];
            if ([name isKindOfClass:[NSString class]] && name.length > 0) return name;
        }
        if ([contact respondsToSelector:@selector(m_nsNickName)]) {
            NSString *name = [contact performSelector:@selector(m_nsNickName)];
            if ([name isKindOfClass:[NSString class]] && name.length > 0) return name;
        }
    } @catch (NSException *e) {}
    return self.isGroup ? @"微信群聊" : @"微信好友";
}

- (BOOL)isSystemOrInvalidFriendUserName:(NSString *)u contact:(id)c {
    if (!u || u.length == 0) return YES;
    if ([u hasSuffix:@"@chatroom"] || [u hasSuffix:@"@im.chatroom"] || [u hasSuffix:@"@openim.chatroom"]) return YES;
    if ([u hasPrefix:@"gh_"]) return YES;
    static NSSet *s_sys = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        s_sys = [NSSet setWithArray:@[
            @"filehelper", @"fmessage", @"qqmail", @"floatbottle",
            @"medianote", @"newsapp", @"weibo", @"qmessage",
            @"tmessage", @"notifymessage", @"weixin", @"brandsessionholder",
            @"brandservicesessionholder", @"officialaccounts", @"helper_entry",
            @"voiceinputapp", @"voipapp", @" masssendapp", @"masssendapp",
            @"blogapp", @" readerapp", @"readerapp", @"feedsapp"
        ]];
    });
    if ([s_sys containsObject:u.lowercaseString]) return YES;
    if (c) {
        @try {
            if ([c respondsToSelector:NSSelectorFromString(@"isChatroom")] && ((BOOL(*)(id, SEL))objc_msgSend)(c, NSSelectorFromString(@"isChatroom"))) return YES;
            if ([c respondsToSelector:NSSelectorFromString(@"isBrandContact")] && ((BOOL(*)(id, SEL))objc_msgSend)(c, NSSelectorFromString(@"isBrandContact"))) return YES;
            if ([c respondsToSelector:NSSelectorFromString(@"m_isPlugin")] && ((BOOL(*)(id, SEL))objc_msgSend)(c, NSSelectorFromString(@"m_isPlugin"))) return YES;
            if ([c respondsToSelector:NSSelectorFromString(@"isHolderContact")] && ((BOOL(*)(id, SEL))objc_msgSend)(c, NSSelectorFromString(@"isHolderContact"))) return YES;
            if ([c respondsToSelector:NSSelectorFromString(@"isWeixinTeamContact")] && ((BOOL(*)(id, SEL))objc_msgSend)(c, NSSelectorFromString(@"isWeixinTeamContact"))) return YES;
            if ([c respondsToSelector:NSSelectorFromString(@"isSelf")] && ((BOOL(*)(id, SEL))objc_msgSend)(c, NSSelectorFromString(@"isSelf"))) return YES;
        } @catch (NSException *e) {}
    }
    return NO;
}

- (NSString *)firstLetterForContact:(id)contact {
    NSString *name = [self displayNameForContact:contact];
    if (!name || name.length == 0) return @"#";
    NSMutableString *ms = [name mutableCopy];
    CFStringTransform((__bridge CFMutableStringRef)ms, NULL, kCFStringTransformToLatin, false);
    CFStringTransform((__bridge CFMutableStringRef)ms, NULL, kCFStringTransformStripCombiningMarks, false);
    NSString *trimmed = [ms stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trimmed.length > 0) {
        unichar ch = [trimmed.uppercaseString characterAtIndex:0];
        if (ch >= 'A' && ch <= 'Z') {
            return [NSString stringWithCharacters:&ch length:1];
        }
    }
    return @"#";
}

- (void)rebuildSections {
    if (self.isSearching || self.isGroup) {
        self.sectionTitles = @[];
        self.sectionedItems = @[self.filteredItems ?: @[]];
        return;
    }
    NSMutableDictionary<NSString *, NSMutableArray *> *buckets = [NSMutableDictionary dictionary];
    for (id c in self.filteredItems) {
        NSString *letter = [self firstLetterForContact:c];
        if (!buckets[letter]) buckets[letter] = [NSMutableArray array];
        [buckets[letter] addObject:c];
    }
    NSMutableArray<NSString *> *titles = [NSMutableArray array];
    for (char ch = 'A'; ch <= 'Z'; ch++) {
        NSString *k = [NSString stringWithFormat:@"%c", ch];
        if (buckets[k].count > 0) [titles addObject:k];
    }
    if (buckets[@"#"].count > 0) [titles addObject:@"#"];

    NSMutableArray<NSArray *> *sections = [NSMutableArray array];
    for (NSString *t in titles) {
        [sections addObject:buckets[t]];
    }
    self.sectionTitles = titles;
    self.sectionedItems = sections;
}

- (void)loadItems {
    [BHPluginConfig sharedConfig].isSelectingContacts = YES;
    NSMutableArray *items = [NSMutableArray array];
    NSString *source = @"none";
    @try {
        id contactMgr = [self serviceForClass:NSClassFromString(@"CContactMgr")];
        SEL getContactSel = NSSelectorFromString(@"getContactByName:");

        if (self.isGroup) {
            // 1. 从 MMNewSessionMgr 当前会话列表中提取群聊
            id sessionMgr = [self serviceForClass:NSClassFromString(@"MMNewSessionMgr")];
            if (sessionMgr) {
                SEL infoListSel = NSSelectorFromString(@"GetSessionInfoList");
                if ([sessionMgr respondsToSelector:infoListSel]) {
                    @try {
                        NSArray *sessions = ((id(*)(id, SEL))objc_msgSend)(sessionMgr, infoListSel);
                        if ([sessions isKindOfClass:[NSArray class]]) {
                            for (id sess in sessions) {
                                NSString *u = [sess respondsToSelector:@selector(m_nsUserName)] ? [sess performSelector:@selector(m_nsUserName)] : nil;
                                if (u && [u hasSuffix:@"@chatroom"]) {
                                    id c = [sess respondsToSelector:@selector(m_contact)] ? [sess performSelector:@selector(m_contact)] : nil;
                                    if (!c && contactMgr && [contactMgr respondsToSelector:getContactSel]) {
                                        c = ((id(*)(id, SEL, id))objc_msgSend)(contactMgr, getContactSel, u);
                                    }
                                    if (c) [items addObject:c];
                                }
                            }
                        }
                    } @catch (NSException *e) {}
                }
            }
            // 2. 从 CContactMgr 获取保存的群聊及缓存中的所有 @chatroom
            if (contactMgr) {
                SEL listSel = NSSelectorFromString(@"getContactList:contactType:");
                if ([contactMgr respondsToSelector:listSel]) {
                    @try {
                        NSArray *l1 = ((id(*)(id, SEL, unsigned int, unsigned int))objc_msgSend)(contactMgr, listSel, 1, 0);
                        if ([l1 isKindOfClass:[NSArray class]]) {
                            for (id c in l1) {
                                NSString *u = [self userNameForContact:c];
                                if ([u hasSuffix:@"@chatroom"]) [items addObject:c];
                            }
                        }
                    } @catch (NSException *e) {}
                    @try {
                        NSArray *l2 = ((id(*)(id, SEL, unsigned int, unsigned int))objc_msgSend)(contactMgr, listSel, 2, 0xffffffff);
                        if ([l2 isKindOfClass:[NSArray class]]) {
                            for (id c in l2) {
                                NSString *u = [self userNameForContact:c];
                                if ([u hasSuffix:@"@chatroom"]) [items addObject:c];
                            }
                        }
                    } @catch (NSException *e) {}
                }
                for (NSString *selName in @[@"getAllContactUserNameFromCache", @"getAllContactUserName"]) {
                    SEL allSel = NSSelectorFromString(selName);
                    if ([contactMgr respondsToSelector:allSel] && [contactMgr respondsToSelector:getContactSel]) {
                        @try {
                            id userList = ((id(*)(id, SEL))objc_msgSend)(contactMgr, allSel);
                            if ([userList isKindOfClass:[NSArray class]]) {
                                for (id u in userList) {
                                    if ([u isKindOfClass:[NSString class]] && [(NSString *)u hasSuffix:@"@chatroom"]) {
                                        id c = ((id(*)(id, SEL, id))objc_msgSend)(contactMgr, getContactSel, u);
                                        if (c) [items addObject:c];
                                    }
                                }
                            }
                        } @catch (NSException *e) {}
                    }
                }
            }
            source = @"GroupCombined";
        } else if (contactMgr) {
            // 好友列表：优先使用微信 8.0.80 原生 ContactsDataLogic 相同的 getContactList:1 contactType:0
            SEL listSel = NSSelectorFromString(@"getContactList:contactType:");
            if ([contactMgr respondsToSelector:listSel]) {
                @try {
                    id list = ((id(*)(id, SEL, unsigned int, unsigned int))objc_msgSend)(contactMgr, listSel, 1, 0);
                    if ([list isKindOfClass:[NSArray class]] && ((NSArray *)list).count > 0) {
                        for (id c in list) {
                            if (!c) continue;
                            NSString *u = [self userNameForContact:c];
                            if ([self isSystemOrInvalidFriendUserName:u contact:c]) continue;
                            [items addObject:c];
                        }
                        source = @"CContactMgr.getContactList(1,0)";
                    }
                } @catch (NSException *e) {
                    NSLog(@"[BHPlugin][Picker] getContactList failed: %@", e);
                }
            }

            // 备用兜底：若特定类型未取到，调用 getAllContactUserNameFromCache / getAllContactUserName 遍历加载
            if (items.count == 0) {
                for (NSString *selName in @[@"getAllContactUserNameFromCache", @"getAllContactUserName"]) {
                    SEL allUserSel = NSSelectorFromString(selName);
                    if ([contactMgr respondsToSelector:allUserSel] && [contactMgr respondsToSelector:getContactSel]) {
                        @try {
                            id userList = ((id(*)(id, SEL))objc_msgSend)(contactMgr, allUserSel);
                            if ([userList isKindOfClass:[NSArray class]]) {
                                for (id u in userList) {
                                    if (![u isKindOfClass:[NSString class]] || ((NSString *)u).length == 0) continue;
                                    NSString *userName = (NSString *)u;
                                    if ([self isSystemOrInvalidFriendUserName:userName contact:nil]) continue;
                                    id contact = ((id(*)(id, SEL, id))objc_msgSend)(contactMgr, getContactSel, userName);
                                    if (contact && ![self isSystemOrInvalidFriendUserName:userName contact:contact]) {
                                        [items addObject:contact];
                                    }
                                }
                                if (items.count > 0) {
                                    source = selName;
                                    break;
                                }
                            }
                        } @catch (NSException *e) {
                            NSLog(@"[BHPlugin][Picker] %@ failed: %@", selName, e);
                        }
                    }
                }
            }
        }

        // 确保已选中的联系人在字典中有对象，保证底部头像与展开列表显示真实昵称
        if (contactMgr && [contactMgr respondsToSelector:getContactSel]) {
            for (NSString *selUsr in self.selectedUserNames) {
                if (!self.contactsByUserName[selUsr]) {
                    @try {
                        id c = ((id(*)(id, SEL, id))objc_msgSend)(contactMgr, getContactSel, selUsr);
                        if (c) {
                            self.contactsByUserName[selUsr] = c;
                            if (self.isGroup == [selUsr hasSuffix:@"@chatroom"]) {
                                [items addObject:c];
                            }
                        }
                    } @catch (NSException *e) {}
                }
            }
        }
    } @catch (NSException *e) {
        NSLog(@"[BHPlugin][Picker] loadItems total failed: %@", e);
    } @finally {
        [BHPluginConfig sharedConfig].isSelectingContacts = NO;
    }

    NSMutableArray *cleaned = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    for (id contact in items) {
        NSString *u = [self userNameForContact:contact];
        if (!u || u.length == 0 || [seen containsObject:u]) continue;
        [seen addObject:u];
        self.contactsByUserName[u] = contact;
        [cleaned addObject:contact];
    }
    [cleaned sortUsingComparator:^NSComparisonResult(id a, id b) {
        return [[self displayNameForContact:a] localizedCompare:[self displayNameForContact:b]];
    }];
    self.allItems = cleaned;
    self.filteredItems = cleaned;
    [self rebuildSections];
    NSLog(@"[BHPlugin][Picker] isGroup=%d source=%@ raw=%lu clean=%lu preselect=%lu contacts=%lu",
          self.isGroup, source, (unsigned long)items.count, (unsigned long)cleaned.count,
          (unsigned long)self.selectedUserNames.count, (unsigned long)self.contactsByUserName.count);
    [self.tableView reloadData];
    [self refreshSelectedBar];
}

- (void)refreshSelectedBar {
    NSUInteger count = self.selectedUserNames.count;
    NSString *doneTitle = count > 0 ? [NSString stringWithFormat:@"完成 (%lu)", (unsigned long)count] : @"完成";
    [self.doneButton setTitle:doneTitle forState:UIControlStateNormal];
    self.doneButton.enabled = YES;
    self.doneButton.alpha = 1.0;

    if (count == 0) {
        self.emptyTipLabel.hidden = NO;
        self.avatarScrollView.hidden = YES;
        self.expandButton.enabled = NO;
        self.expandButton.alpha = 0.4;
    } else {
        self.emptyTipLabel.hidden = YES;
        self.avatarScrollView.hidden = NO;
        self.expandButton.enabled = YES;
        self.expandButton.alpha = 1.0;

        for (UIView *sub in [self.avatarScrollView.subviews copy]) {
            [sub removeFromSuperview];
        }

        CGFloat x = 0;
        CGFloat itemW = 38;
        CGFloat itemH = 38;
        CGFloat padding = 6;
        for (NSString *u in self.selectedUserNames) {
            UIImageView *iv = [[UIImageView alloc] initWithFrame:CGRectMake(x, 1, itemW, itemH)];
            iv.layer.cornerRadius = 4.0;
            iv.clipsToBounds = YES;
            iv.contentMode = UIViewContentModeScaleAspectFill;
            iv.image = [self avatarForUserName:u];
            [self.avatarScrollView addSubview:iv];
            x += itemW + padding;
        }
        self.avatarScrollView.contentSize = CGSizeMake(x, 40);
        // 自动滚动到最右端
        if (x > self.avatarScrollView.bounds.size.width) {
            [self.avatarScrollView setContentOffset:CGPointMake(x - self.avatarScrollView.bounds.size.width, 0) animated:YES];
        }
    }
}

- (void)searchBar:(UISearchBar *)searchBar textDidChange:(NSString *)searchText {
    NSString *text = [searchText stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (text.length == 0) {
        self.isSearching = NO;
        self.filteredItems = self.allItems;
    } else {
        self.isSearching = YES;
        self.filteredItems = [self.allItems filteredArrayUsingPredicate:
            [NSPredicate predicateWithBlock:^BOOL(id contact, NSDictionary *bindings) {
                NSString *name = [self displayNameForContact:contact];
                NSString *u = [self userNameForContact:contact] ?: @"";
                return [name localizedCaseInsensitiveContainsString:text] || [u localizedCaseInsensitiveContainsString:text];
            }]];
    }
    [self rebuildSections];
    [self.tableView reloadData];
}

- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar {
    [searchBar resignFirstResponder];
}

#pragma mark - Table view

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return self.sectionedItems.count > 0 ? self.sectionedItems.count : 1;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (section < self.sectionedItems.count) {
        return self.sectionedItems[section].count;
    }
    return 0;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (self.isGroup) {
        return section == 0 ? @"群聊" : nil;
    }
    if (section < self.sectionTitles.count) {
        return self.sectionTitles[section];
    }
    return nil;
}

- (NSArray<NSString *> *)sectionIndexTitlesForTableView:(UITableView *)tableView {
    if (self.isSearching || self.isGroup) return nil;
    return self.sectionTitles;
}

- (id)contactAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section < self.sectionedItems.count) {
        NSArray *sec = self.sectionedItems[indexPath.section];
        if (indexPath.row < sec.count) {
            return sec[indexPath.row];
        }
    }
    return nil;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *const reuse = @"BHContactPickerCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:reuse];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:reuse];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    }
    id contact = [self contactAtIndexPath:indexPath];
    NSString *u = [self userNameForContact:contact];
    cell.textLabel.text = [self displayNameForContact:contact];
    cell.detailTextLabel.text = u ?: @"";
    cell.imageView.image = [self avatarForUserName:u];
    cell.accessoryType = [self.selectedUserNames containsObject:u] ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    return cell;
}

- (UIImage *)avatarForUserName:(NSString *)u {
    if (!u) return nil;
    id contact = self.contactsByUserName[u] ?: u;
    UIImage *cached = objc_getAssociatedObject(contact, "BHPluginPickerAvatar");
    if (cached) return cached;
    
    UIImage *image = nil;
    // 1. 优先直接调用微信 8.0.80 CBaseContact 原生头像方法 getContactHeadImage
    if (contact && contact != u && [contact respondsToSelector:NSSelectorFromString(@"getContactHeadImage")]) {
        @try {
            image = ((id(*)(id, SEL))objc_msgSend)(contact, NSSelectorFromString(@"getContactHeadImage"));
        } @catch (NSException *e) {}
    }
    // 2. 尝试通过 MMHeadImageMgr 获取 (category = 0)
    id manager = [self serviceForClass:NSClassFromString(@"MMHeadImageMgr")];
    if (!image && manager) {
        SEL getHeadSel = NSSelectorFromString(@"getHeadImage:withCategory:");
        if ([manager respondsToSelector:getHeadSel]) {
            @try {
                image = ((id(*)(id, SEL, id, unsigned char))objc_msgSend)(manager, getHeadSel, u, 0);
            } @catch (NSException *e) {}
        }
        // 备用接口 getCachedHeaderImageForUsername:headImgUrl:
        if (!image) {
            SEL cachedSel = NSSelectorFromString(@"getCachedHeaderImageForUsername:headImgUrl:");
            if ([manager respondsToSelector:cachedSel]) {
                @try {
                    NSString *url = nil;
                    if ([contact respondsToSelector:@selector(m_nsHeadImgUrl)]) {
                        url = [contact performSelector:@selector(m_nsHeadImgUrl)];
                    }
                    image = ((id(*)(id, SEL, id, id))objc_msgSend)(manager, cachedSel, u, url);
                } @catch (NSException *e) {}
            }
        }
    }
    
    if (!image) {
        // 动态绘制带昵称首字的圆形彩色占位头像，绝不显示白图
        CGFloat side = 40.0;
        CGSize size = CGSizeMake(side, side);
        NSString *name = [self displayNameForContact:contact];
        UIGraphicsBeginImageContextWithOptions(size, NO, 0.0);
        CGContextRef ctx = UIGraphicsGetCurrentContext();
        
        // 根据用户名 hash 生成柔和独特的背景色
        NSUInteger hash = [u hash];
        CGFloat r = ((hash & 0xFF0000) >> 16) / 255.0 * 0.4 + 0.4;
        CGFloat g = ((hash & 0x00FF00) >> 8) / 255.0 * 0.4 + 0.4;
        CGFloat b = (hash & 0x0000FF) / 255.0 * 0.4 + 0.4;
        CGContextSetFillColorWithColor(ctx, [UIColor colorWithRed:r green:g blue:b alpha:1.0].CGColor);
        CGContextFillEllipseInRect(ctx, CGRectMake(0, 0, side, side));
        
        NSMutableParagraphStyle *style = [[NSMutableParagraphStyle alloc] init];
        style.alignment = NSTextAlignmentCenter;
        NSDictionary *attrs = @{
            NSFontAttributeName: [UIFont systemFontOfSize:16 weight:UIFontWeightBold],
            NSForegroundColorAttributeName: [UIColor whiteColor],
            NSParagraphStyleAttributeName: style
        };
        NSString *mark = name.length > 0 ? [name substringToIndex:1] : (self.isGroup ? @"群" : @"友");
        [mark drawInRect:CGRectMake(0, 9, side, side - 12) withAttributes:attrs];
        image = UIGraphicsGetImageFromCurrentImageContext();
        UIGraphicsEndImageContext();
    }
    
    if (image) {
        objc_setAssociatedObject(contact, "BHPluginPickerAvatar", image, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return image;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:NO];
    id contact = [self contactAtIndexPath:indexPath];
    NSString *u = [self userNameForContact:contact];
    if (!u) return;
    if ([self.selectedUserNames containsObject:u]) {
        [self.selectedUserNames removeObject:u];
    } else {
        [self.selectedUserNames addObject:u];
    }
    @try {
        [tableView reloadRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationNone];
    } @catch (NSException *e) {
        [tableView reloadData];
    }
    [self updateDoneTitle];
    [self refreshSelectedBar];
}

- (void)tableView:(UITableView *)tableView accessoryButtonTappedForRowWithIndexPath:(NSIndexPath *)indexPath {
    [self tableView:tableView didSelectRowAtIndexPath:indexPath];
}

- (id)contactForUserName:(NSString *)u {
    return self.contactsByUserName[u];
}

- (void)removeSelectedUserName:(NSString *)u {
    if (u) {
        [self.selectedUserNames removeObject:u];
        [self.tableView reloadData];
        [self updateDoneTitle];
        [self refreshSelectedBar];
    }
}

- (void)showSelectedListAction {
    if (self.selectedUserNames.count == 0) return;
    BHSelectedListViewController *listVC = [[BHSelectedListViewController alloc] initWithStyle:UITableViewStylePlain];
    listVC.owner = self;
    NSMutableArray *orderedNames = [[self.selectedUserNames array] mutableCopy];
    [orderedNames sortUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
        return [[self displayNameForContact:self.contactsByUserName[a]]
            localizedCompare:[self displayNameForContact:self.contactsByUserName[b]]];
    }];
    listVC.userNames = orderedNames;
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:listVC];
    nav.modalPresentationStyle = UIModalPresentationPageSheet;
    [self presentViewController:nav animated:YES completion:nil];
}
@end

@implementation BHSelectedListViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = self.owner.isGroup ? @"已选群聊" : @"已选好友";
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"完成" style:UIBarButtonItemStyleDone target:self action:@selector(onClose)];
    self.tableView.tableFooterView = [[UIView alloc] init];
}

- (void)onClose {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.userNames.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *const reuse = @"BHSelectedContactCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:reuse];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:reuse];
    }
    NSString *u = self.userNames[indexPath.row];
    id contact = [self.owner contactForUserName:u];
    cell.textLabel.text = [self.owner displayNameForContact:contact];
    cell.detailTextLabel.text = u ?: @"";
    cell.imageView.image = [self.owner avatarForUserName:u];
    UIButton *removeBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [removeBtn setTitle:@"取消" forState:UIControlStateNormal];
    [removeBtn setTitleColor:[UIColor systemRedColor] forState:UIControlStateNormal];
    removeBtn.frame = CGRectMake(0, 0, 50, 30);
    removeBtn.tag = indexPath.row;
    [removeBtn addTarget:self action:@selector(onRemoveContact:) forControlEvents:UIControlEventTouchUpInside];
    cell.accessoryView = removeBtn;
    return cell;
}

- (void)onRemoveContact:(UIButton *)btn {
    NSInteger row = btn.tag;
    if (row < 0 || row >= self.userNames.count) return;
    NSString *u = self.userNames[row];
    [self.userNames removeObjectAtIndex:row];
    [self.owner removeSelectedUserName:u];
    [self.tableView reloadData];
}

@end
