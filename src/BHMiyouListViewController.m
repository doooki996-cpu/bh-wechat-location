// BHMiyouListViewController.m - 密友/密群列表管理页面实现

#import "BHMiyouListViewController.h"
#import "BHPluginConfig.h"
#import "WeChatHeaders.h"

@interface BHMiyouListViewController ()
@property (nonatomic, strong) NSMutableArray<NSString *> *userList;
@end

@implementation BHMiyouListViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = self.isGroup ? @"密群列表" : @"密友列表";
    self.tableView.backgroundColor = [UIColor systemGroupedBackgroundColor];
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
        initWithBarButtonSystemItem:UIBarButtonSystemItemAdd
        target:self
        action:@selector(addAction)];
    
    [self loadData];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self loadData];
}

- (void)loadData {
    BHPluginConfig *config = [BHPluginConfig sharedConfig];
    NSDictionary *dict = self.isGroup ? config.hideRoomList : config.hideFriendList;
    NSMutableArray<NSString *> *valid = [NSMutableArray array];
    for (id item in dict.allKeys) {
        if ([item isKindOfClass:[NSString class]] && ((NSString *)item).length > 0) {
            [valid addObject:(NSString *)item];
        }
    }
    [valid sortUsingSelector:@selector(localizedStandardCompare:)];
    self.userList = valid;
    [self.tableView reloadData];
}

- (void)addAction {
    NSString *promptTitle = self.isGroup ? @"添加密群" : @"添加密友";
    NSString *promptMsg = self.isGroup ? @"请输入要隐藏的群聊群名称或群聊ID" : @"请输入要隐藏的好友微信号、手机号或昵称";
    
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:promptTitle
                                                                   message:promptMsg
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = self.isGroup ? @"输入群聊名称或 @chatroom 标识" : @"输入好友微信号或昵称";
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"添加" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSString *input = [alert.textFields.firstObject.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (input.length == 0) return;
        
        // 尝试通过 CContactMgr 精确查找该好友/群聊
        NSString *targetUsr = input;
        @try {
            Class contactMgrCls = NSClassFromString(@"CContactMgr");
            id contactMgr = BHGetService(contactMgrCls);
            if (contactMgr) {
                if ([contactMgr respondsToSelector:NSSelectorFromString(@"getContactByName:")]) {
                    id c = [contactMgr performSelector:NSSelectorFromString(@"getContactByName:") withObject:input];
                    if (c && [c respondsToSelector:@selector(m_nsUsrName)]) {
                        NSString *u = [c performSelector:@selector(m_nsUsrName)];
                        if (u.length > 0) targetUsr = u;
                    }
                }
            }
        } @catch (NSException *e) {}
        
        [[BHPluginConfig sharedConfig] addHiddenUser:targetUsr];
        [self loadData];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

#pragma mark - Table View Data Source

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 1;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.userList.count;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    NSString *typeStr = self.isGroup ? @"群聊" : @"好友";
    return [NSString stringWithFormat:@"已加入名单 (%lu 个%@)", (unsigned long)self.userList.count, typeStr];
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return @"左滑可将条目移出密友名单并恢复正常显示。点击右上角加号可添加新的密友。";
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.row < 0 || indexPath.row >= (NSInteger)self.userList.count) {
        return [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    }
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"MiyouUserCell"];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"MiyouUserCell"];
    }
    
    NSString *userName = self.userList[indexPath.row];
    cell.textLabel.text = userName;
    cell.detailTextLabel.text = userName;
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    
    // 异步或安全尝试解析用户昵称和头像
    @try {
        Class contactMgrCls = NSClassFromString(@"CContactMgr");
        id contactMgr = BHGetService(contactMgrCls);
        if (contactMgr) {
            if ([contactMgr respondsToSelector:NSSelectorFromString(@"getContactByName:")]) {
                id c = [contactMgr performSelector:NSSelectorFromString(@"getContactByName:") withObject:userName];
                if (c) {
                    NSString *name = nil;
                    if ([c respondsToSelector:@selector(getContactDisplayName)]) {
                        name = [c performSelector:@selector(getContactDisplayName)];
                    }
                    if (name.length > 0) {
                        cell.textLabel.text = name;
                    }
                }
            }
        }
    } @catch (NSException *e) {}
    
    return cell;
}

- (BOOL)tableView:(UITableView *)tableView canEditRowAtIndexPath:(NSIndexPath *)indexPath {
    return YES;
}

- (void)tableView:(UITableView *)tableView commitEditingStyle:(UITableViewCellEditingStyle)editingStyle forRowAtIndexPath:(NSIndexPath *)indexPath {
    if (editingStyle == UITableViewCellEditingStyleDelete) {
        if (indexPath.row < 0 || indexPath.row >= (NSInteger)self.userList.count) return;
        NSString *userName = self.userList[indexPath.row];
        [[BHPluginConfig sharedConfig] removeHiddenUser:userName];
        [self.userList removeObjectAtIndex:indexPath.row];
        [tableView deleteRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationAutomatic];
    }
}

@end

