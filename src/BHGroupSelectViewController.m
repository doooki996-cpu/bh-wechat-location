// BHGroupSelectViewController.m - 群聊选择列表实现 (工业级高鲁棒性防闪退 + 纯原生UISearchBar)

#import "BHGroupSelectViewController.h"
#import "WeChatHeaders.h"
#import "BHPluginConfig.h"

@interface BHGroupSelectViewController () <UISearchBarDelegate>
@property (nonatomic, strong) NSMutableArray *allRooms;
@property (nonatomic, strong) NSArray *filteredRooms;
@property (nonatomic, strong) NSMutableSet *selectedUserNames;
@property (nonatomic, strong) UISearchBar *searchBar;
@end

@implementation BHGroupSelectViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"选择群聊";
    self.tableView.backgroundColor = [UIColor systemGroupedBackgroundColor];
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    self.allRooms = [NSMutableArray array];
    self.selectedUserNames = [NSMutableSet set];
    
    // Pre-select already hidden rooms
    NSDictionary *existing = [BHPluginConfig sharedConfig].hideRoomList;
    for (NSString *key in existing.allKeys) {
        [self.selectedUserNames addObject:key];
    }
    
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc]
        initWithTitle:@"取消" style:UIBarButtonItemStylePlain target:self action:@selector(cancelAction)];
    
    [self updateDoneButtonTitle];
    
    self.searchBar = [[UISearchBar alloc] initWithFrame:CGRectMake(0, 0, self.view.bounds.size.width, 50)];
    self.searchBar.placeholder = @"搜索群聊名称";
    self.searchBar.delegate = self;
    self.searchBar.searchBarStyle = UISearchBarStyleMinimal;
    self.tableView.tableHeaderView = self.searchBar;
    
    [self loadGroupChats];
}

- (void)updateDoneButtonTitle {
    NSString *doneTitle = self.selectedUserNames.count > 0 ?
        [NSString stringWithFormat:@"完成 (%lu)", (unsigned long)self.selectedUserNames.count] : @"完成";
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
        initWithTitle:doneTitle style:UIBarButtonItemStyleDone target:self action:@selector(doneAction)];
}

- (void)cancelAction {
    [self.view endEditing:YES];
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)doneAction {
    [self.view endEditing:YES];
    if ([self.delegate respondsToSelector:@selector(didSelectGroupChats:)]) {
        [self.delegate didSelectGroupChats:self.selectedUserNames.allObjects];
    }
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)loadGroupChats {
    NSMutableDictionary *uniqueRooms = [NSMutableDictionary dictionary];
    
    // 1. From MMNewSessionMgr sessions (100% safe)
    @try {
        Class sessionMgrCls = NSClassFromString(@"MMNewSessionMgr") ?: NSClassFromString(@"MMSessionMgr");
        id mgr = BHGetService(sessionMgrCls);
        if (mgr) {
            if ([mgr respondsToSelector:NSSelectorFromString(@"GetSessionInfoList")]) {
                NSArray *sessions = [mgr performSelector:NSSelectorFromString(@"GetSessionInfoList")];
                for (id session in sessions) {
                    NSString *usr = nil;
                    if ([session respondsToSelector:@selector(m_nsUserName)]) {
                        usr = [session performSelector:@selector(m_nsUserName)];
                    }
                    if (usr && [usr hasSuffix:@"@chatroom"] && !uniqueRooms[usr]) {
                        if ([session respondsToSelector:@selector(m_contact)]) {
                            id contact = [session performSelector:@selector(m_contact)];
                            if (contact) uniqueRooms[usr] = contact;
                        }
                    }
                }
            }
        }
    } @catch (NSException *e) {}
    
    // 2. From CContactMgr
    @try {
        Class contactMgrCls = NSClassFromString(@"CContactMgr");
        id contactMgr = BHGetService(contactMgrCls);
        if (contactMgr) {
            if ([contactMgr respondsToSelector:NSSelectorFromString(@"getAllChatRoomContact")]) {
                NSArray *rooms = [contactMgr performSelector:NSSelectorFromString(@"getAllChatRoomContact")];
                if ([rooms isKindOfClass:[NSArray class]]) {
                    for (CContact *contact in rooms) {
                        if ([contact respondsToSelector:@selector(m_nsUsrName)] && contact.m_nsUsrName.length > 0) {
                            uniqueRooms[contact.m_nsUsrName] = contact;
                        }
                    }
                }
            }
        }
    } @catch (NSException *e) {}
    
    // 确保已有已选群聊不丢失
    @try {
        Class contactMgrCls = NSClassFromString(@"CContactMgr");
        id contactMgr = BHGetService(contactMgrCls);
        if (contactMgr) {
            for (NSString *roomName in self.selectedUserNames) {
                if (!uniqueRooms[roomName] && [contactMgr respondsToSelector:NSSelectorFromString(@"getContactByName:")]) {
                    id c = [contactMgr performSelector:NSSelectorFromString(@"getContactByName:") withObject:roomName];
                    if (c) uniqueRooms[roomName] = c;
                }
            }
        }
    } @catch (NSException *e) {}
    
    self.allRooms = [uniqueRooms.allValues mutableCopy];
    [self.allRooms sortUsingComparator:^NSComparisonResult(id obj1, id obj2) {
        NSString *n1 = [obj1 respondsToSelector:@selector(getContactDisplayName)] ? [obj1 performSelector:@selector(getContactDisplayName)] : @"";
        NSString *n2 = [obj2 respondsToSelector:@selector(getContactDisplayName)] ? [obj2 performSelector:@selector(getContactDisplayName)] : @"";
        return [n1 localizedCompare:n2];
    }];
    
    self.filteredRooms = self.allRooms;
    [self.tableView reloadData];
}

#pragma mark - UISearchBarDelegate

- (void)searchBar:(UISearchBar *)searchBar textDidChange:(NSString *)searchText {
    NSString *text = [searchText stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (text.length == 0) {
        self.filteredRooms = self.allRooms;
    } else {
        NSPredicate *pred = [NSPredicate predicateWithBlock:^BOOL(id evaluatedObject, NSDictionary *bindings) {
            NSString *name = [evaluatedObject respondsToSelector:@selector(getContactDisplayName)] ?
                [evaluatedObject performSelector:@selector(getContactDisplayName)] : @"";
            NSString *nick = [evaluatedObject respondsToSelector:@selector(m_nsNickName)] ?
                [evaluatedObject performSelector:@selector(m_nsNickName)] : @"";
            return [name localizedCaseInsensitiveContainsString:text] || [nick localizedCaseInsensitiveContainsString:text];
        }];
        self.filteredRooms = [self.allRooms filteredArrayUsingPredicate:pred];
    }
    [self.tableView reloadData];
}

- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar {
    [searchBar resignFirstResponder];
}

#pragma mark - Table View

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.filteredRooms.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"RoomCell"];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"RoomCell"];
    }
    
    id room = self.filteredRooms[indexPath.row];
    NSString *displayName = @"群聊";
    NSString *userName = @"";
    if ([room respondsToSelector:@selector(getContactDisplayName)]) {
        displayName = [room performSelector:@selector(getContactDisplayName)];
    }
    if ([room respondsToSelector:@selector(m_nsUsrName)]) {
        userName = [room performSelector:@selector(m_nsUsrName)];
    }
    
    cell.textLabel.text = displayName.length > 0 ? displayName : @"未命名群聊";
    cell.detailTextLabel.text = userName;
    
    if ([self.selectedUserNames containsObject:userName]) {
        cell.accessoryType = UITableViewCellAccessoryCheckmark;
    } else {
        cell.accessoryType = UITableViewCellAccessoryNone;
    }
    
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    id room = self.filteredRooms[indexPath.row];
    NSString *userName = [room respondsToSelector:@selector(m_nsUsrName)] ? [room performSelector:@selector(m_nsUsrName)] : nil;
    if (!userName) return;
    
    if ([self.selectedUserNames containsObject:userName]) {
        [self.selectedUserNames removeObject:userName];
    } else {
        [self.selectedUserNames addObject:userName];
    }
    [self updateDoneButtonTitle];
    [tableView reloadRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationNone];
}

@end

