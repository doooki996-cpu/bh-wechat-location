// BHSessionBoxViewController.m - 密友功能设置 (1:1 严格复刻原版 3.8.7)

#import "BHSessionBoxViewController.h"
#import "BHPluginConfig.h"
#import "WeChatHeaders.h"
#import "BHFriendSelectViewController.h"
#import "BHNotificationSettingsViewController.h"
#import <objc/runtime.h>
#import <objc/message.h>

@interface BHSessionBoxViewController () <BHFriendSelectDelegate>
@property (nonatomic, assign) BOOL currentSelectIsGroup;
@property (nonatomic, assign) BOOL contactPickerPresenting;
@property (nonatomic, assign) BOOL contactPickerFinishing;
@property (nonatomic, strong) id retainedContactPicker;
@property (nonatomic, strong) UINavigationController *contactPickerNavigationController;
@property (nonatomic, assign) NSUInteger pickerPresentationGeneration;
@property (nonatomic, strong) id retainedLegacyPickerView;
@end

@implementation BHSessionBoxViewController

- (instancetype)init {
    if (@available(iOS 13.0, *)) {
        return [super initWithStyle:UITableViewStyleInsetGrouped];
    }
    return [super initWithStyle:UITableViewStyleGrouped];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"密友功能设置";
    self.tableView.backgroundColor = [UIColor systemGroupedBackgroundColor];
    self.tableView.rowHeight = 50.0;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.tableView reloadData];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [self clearContactSelectionStateIfNeeded];
}

- (void)dealloc {
    if (_contactPickerPresenting) {
        [BHPluginConfig sharedConfig].isSelectingContacts = NO;
    }
    [NSObject cancelPreviousPerformRequestsWithTarget:self];
}

- (void)clearContactSelectionStateIfNeeded {
    if (self.contactPickerFinishing) return;
    if (self.contactPickerNavigationController &&
        self.contactPickerNavigationController.presentingViewController) {
        return;
    }
    if (self.presentedViewController) {
        return;
    }
    if (self.contactPickerPresenting || [BHPluginConfig sharedConfig].isSelectingContacts) {
        self.pickerPresentationGeneration++;
        self.contactPickerPresenting = NO;
        self.retainedContactPicker = nil;
        self.contactPickerNavigationController = nil;
        self.contactPickerFinishing = NO;
        [BHPluginConfig sharedConfig].isSelectingContacts = NO;
    }
}

#pragma mark - Table View Data Source

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 2;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (section == 0) {
        return 9; // 开启密友、隐藏插件设置、通知设置、密友列表、密群列表、解锁密码、显示消息角标、隐藏所有收藏、摇一摇隐藏密友
    }
    return 5; // 自动挂断视频/语音、延时挂断、挂断自动回复、自动回复延时、挂断回复内容
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (section == 0) return @"密友设置";
    return @"音视频挂断设置 - 仅对密友生效";
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 0) {
        return [@[
            @"⚠️ 隐藏插件设置:默认情况下，开启密友以后会自动隐藏密友相关的设置项，除非解锁密友模式，否则不能打开密友功能设置，打开隐藏设置项会彻底隐藏插件设置的入口，解锁密友模式才能进行功能设置",
            @"⚠️ 解锁密码: 请牢记您设置的密码，忘记密码无法找回，忘记密码无法找回，忘记密码无法找回！！！",
            @"设置密码并开启密友以后，在微信首页的搜索框输入您设置的密码解锁密友模式",
            @"默认不会显示密友新消息角标，开启显示消息角标后可显示密友新消息的角标",
            @"摇一摇隐藏密友: 在任意页面摇一摇隐藏好友"
        ] componentsJoinedByString:@"\n"];
    }
    return @"默认会秒挂断视频/音频消息，延时挂断会卡微信，建议不超过5秒！";
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"MiyouSettingCell"];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:@"MiyouSettingCell"];
    }

    cell.accessoryView = nil;
    cell.accessoryType = UITableViewCellAccessoryNone;
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    cell.textLabel.textColor = [UIColor labelColor];
    cell.textLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightRegular];
    cell.detailTextLabel.text = nil;
    cell.imageView.image = nil;

    BHPluginConfig *config = [BHPluginConfig sharedConfig];

    UISwitch *toggle = [[UISwitch alloc] init];
    toggle.onTintColor = [UIColor colorWithRed:0.03 green:0.75 blue:0.38 alpha:1.0];
    toggle.tag = indexPath.section * 100 + indexPath.row;
    [toggle addTarget:self action:@selector(toggleChanged:) forControlEvents:UIControlEventValueChanged];

    if (indexPath.section == 0) {
        switch (indexPath.row) {
            case 0:
                cell.textLabel.text = @"开启密友";
                cell.imageView.image = BHStyledIconImage(@"lock.shield.fill", [UIColor systemGreenColor]);
                toggle.on = config.enableSessionBox;
                cell.accessoryView = toggle;
                break;
            case 1:
                cell.textLabel.text = @"隐藏插件设置";
                cell.imageView.image = BHStyledIconImage(@"eye.slash.fill", [UIColor systemIndigoColor]);
                toggle.on = config.hidePluginSettings;
                cell.accessoryView = toggle;
                break;
            case 2:
                cell.textLabel.text = @"通知设置";
                cell.imageView.image = BHStyledIconImage(@"bell.badge.fill", [UIColor systemOrangeColor]);
                cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
                cell.selectionStyle = UITableViewCellSelectionStyleDefault;
                break;
            case 3: {
                cell.textLabel.text = @"密友列表";
                cell.imageView.image = BHStyledIconImage(@"person.fill.checkmark", [UIColor systemBlueColor]);
                cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
                cell.selectionStyle = UITableViewCellSelectionStyleDefault;
                NSUInteger count = config.hideFriendList.count;
                cell.detailTextLabel.text = count > 0 ? [NSString stringWithFormat:@"已选 %lu 位好友", (unsigned long)count] : @"未选择";
                break;
            }
            case 4: {
                cell.textLabel.text = @"密群列表";
                cell.imageView.image = BHStyledIconImage(@"person.3.fill", [UIColor systemTealColor]);
                cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
                cell.selectionStyle = UITableViewCellSelectionStyleDefault;
                NSUInteger count = config.hideRoomList.count;
                cell.detailTextLabel.text = count > 0 ? [NSString stringWithFormat:@"已选 %lu 个群聊", (unsigned long)count] : @"未选择";
                break;
            }
            case 5:
                cell.textLabel.text = @"解锁密码";
                cell.imageView.image = BHStyledIconImage(@"key.fill", [UIColor systemYellowColor]);
                cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
                cell.selectionStyle = UITableViewCellSelectionStyleDefault;
                cell.detailTextLabel.text = config.hidePassword ?: @"123";
                break;
            case 6:
                cell.textLabel.text = @"显示消息角标";
                cell.imageView.image = BHStyledIconImage(@"app.badge.fill", [UIColor systemRedColor]);
                toggle.on = config.showMessageBadge;
                cell.accessoryView = toggle;
                break;
            case 7:
                cell.textLabel.text = @"隐藏所有收藏";
                cell.imageView.image = BHStyledIconImage(@"star.slash.fill", [UIColor systemPurpleColor]);
                toggle.on = config.hideAllFavorites;
                cell.accessoryView = toggle;
                break;
            case 8:
                cell.textLabel.text = @"摇一摇隐藏密友";
                cell.imageView.image = BHStyledIconImage(@"iphone.radiowaves.left.and.right", [UIColor systemCyanColor]);
                toggle.on = config.shakeToHide;
                cell.accessoryView = toggle;
                break;
        }
    } else {
        switch (indexPath.row) {
            case 0:
                cell.textLabel.text = @"自动挂断视频/语音";
                cell.imageView.image = BHStyledIconImage(@"phone.down.fill", [UIColor systemRedColor]);
                toggle.on = config.autoHangupVoip;
                cell.accessoryView = toggle;
                break;
            case 1:
                cell.textLabel.text = @"延时挂断";
                cell.imageView.image = BHStyledIconImage(@"timer", [UIColor systemOrangeColor]);
                cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
                cell.selectionStyle = UITableViewCellSelectionStyleDefault;
                cell.detailTextLabel.text = [NSString stringWithFormat:@"%ld", (long)config.hangupDelay];
                break;
            case 2:
                cell.textLabel.text = @"挂断自动回复";
                cell.imageView.image = BHStyledIconImage(@"arrowshape.turn.up.left.fill", [UIColor systemGreenColor]);
                toggle.on = config.autoReplyHangup;
                cell.accessoryView = toggle;
                break;
            case 3:
                cell.textLabel.text = @"自动回复延时";
                cell.imageView.image = BHStyledIconImage(@"clock.arrow.circlepath", [UIColor systemBlueColor]);
                cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
                cell.selectionStyle = UITableViewCellSelectionStyleDefault;
                cell.detailTextLabel.text = [NSString stringWithFormat:@"%ld", (long)config.autoReplyDelay];
                break;
            case 4:
                cell.textLabel.text = @"挂断回复内容";
                cell.imageView.image = BHStyledIconImage(@"text.bubble.fill", [UIColor systemIndigoColor]);
                cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
                cell.selectionStyle = UITableViewCellSelectionStyleDefault;
                cell.detailTextLabel.text = config.autoReplyContent ?: @"等下在忙";
                break;
        }
    }

    return cell;
}

- (void)toggleChanged:(UISwitch *)sender {
    BHPluginConfig *config = [BHPluginConfig sharedConfig];
    NSInteger section = sender.tag / 100;
    NSInteger row = sender.tag % 100;

    if (section == 0) {
        switch (row) {
            case 0: {
                if (!sender.on) {
                    config.enableSessionBox = NO;
                    config.sessionBoxUnlocked = NO;
                    [config saveConfig];
                    [self.tableView reloadData];
                    BHTriggerMiyouLock(NO, nil);
                } else {
                    sender.on = NO;
                    UIAlertController *alert1 = [UIAlertController alertControllerWithTitle:@"开启密友提醒"
                                                                                   message:@"请在下方输入“我已知晓”以确认开启密友功能。开启后在锁定状态下密友会话将被完全隐藏。"
                                                                            preferredStyle:UIAlertControllerStyleAlert];
                    [alert1 addTextFieldWithConfigurationHandler:^(UITextField *tf) {
                        tf.placeholder = @"输入 我已知晓";
                    }];
                    [alert1 addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
                    [alert1 addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:^(UIAlertAction *act1) {
                        NSString *confirmText = [alert1.textFields.firstObject.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
                        if (![confirmText isEqualToString:@"我已知晓"] && ![confirmText isEqualToString:@"确定"]) {
                            UIAlertController *err = [UIAlertController alertControllerWithTitle:@"确认文字不匹配" message:@"密友功能未开启" preferredStyle:UIAlertControllerStyleAlert];
                            [err addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleDefault handler:nil]];
                            [self presentViewController:err animated:YES completion:nil];
                            return;
                        }
                        UIAlertController *alert2 = [UIAlertController alertControllerWithTitle:@"设置密友密码"
                                                                                       message:@"请输入解锁密码（默认 123）。请牢记密码，忘记密码无法找回！"
                                                                                preferredStyle:UIAlertControllerStyleAlert];
                        [alert2 addTextFieldWithConfigurationHandler:^(UITextField *tf2) {
                            tf2.placeholder = @"默认密码: 123";
                            tf2.text = config.hidePassword ?: @"123";
                        }];
                        [alert2 addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
                        [alert2 addAction:[UIAlertAction actionWithTitle:@"确定并开启" style:UIAlertActionStyleDefault handler:^(UIAlertAction *act2) {
                            NSString *pwd = [alert2.textFields.firstObject.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
                            config.hidePassword = pwd.length > 0 ? pwd : @"123";
                            config.enableSessionBox = YES;
                            config.sessionBoxUnlocked = NO; // 开启后立即上锁生效！
                            [config saveConfig];
                            [self.tableView reloadData];
                            BHTriggerMiyouLock(YES, nil); // 立即上锁隐藏密友会话与通讯录
                        }]];
                        [self presentViewController:alert2 animated:YES completion:nil];
                    }]];
                    [self presentViewController:alert1 animated:YES completion:nil];
                }
                return;
            }
            case 1: config.hidePluginSettings = sender.on; break;
            case 6: {
                config.showMessageBadge = sender.on;
                [config saveConfig];
                BHTriggerMiyouLock(!config.sessionBoxUnlocked, nil);
                return;
            }
            case 7: config.hideAllFavorites   = sender.on; break;
            case 8: config.shakeToHide        = sender.on; break;
        }
    } else {
        switch (row) {
            case 0: config.autoHangupVoip  = sender.on; break;
            case 2: config.autoReplyHangup = sender.on; break;
        }
    }
    [config saveConfig];
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    BHPluginConfig *config = [BHPluginConfig sharedConfig];

    if (indexPath.section == 0) {
        switch (indexPath.row) {
            case 2: { // 通知设置
                BHNotificationSettingsViewController *vc = [[BHNotificationSettingsViewController alloc] init];
                [self.navigationController pushViewController:vc animated:YES];
                break;
            }
            case 3: {
                [self openContactPickerForGroup:NO];
                break;
            }
            case 4: {
                [self openContactPickerForGroup:YES];
                break;
            }
            case 5: { // 解锁密码
                UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"设置解锁密码"
                                                                               message:@"设置密码并开启密友后，在微信首页搜索框输入该密码即可解锁密友模式。"
                                                                        preferredStyle:UIAlertControllerStyleAlert];
                [alert addTextFieldWithConfigurationHandler:^(UITextField *tf) {
                    tf.placeholder = @"默认密码: 123";
                    tf.text = config.hidePassword ?: @"123";
                }];
                [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
                [alert addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
                    NSString *pwd = [alert.textFields.firstObject.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
                    config.hidePassword = pwd.length > 0 ? pwd : @"123";
                    [config saveConfig];
                    [self.tableView reloadData];
                }]];
                [self presentViewController:alert animated:YES completion:nil];
                break;
            }
        }
    } else {
        switch (indexPath.row) {
            case 1: { // 延时挂断秒数
                UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"延时挂断时间"
                                                                               message:@"建议不超过5秒"
                                                                        preferredStyle:UIAlertControllerStyleActionSheet];
                for (NSInteger s = 0; s <= 5; s++) {
                    [sheet addAction:[UIAlertAction actionWithTitle:[NSString stringWithFormat:@"%ld 秒", (long)s] style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
                        config.hangupDelay = s;
                        [config saveConfig];
                        [self.tableView reloadData];
                    }]];
                }
                [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
                if (UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPad) {
                    sheet.popoverPresentationController.sourceView = self.view;
                }
                [self presentViewController:sheet animated:YES completion:nil];
                break;
            }
            case 3: { // 自动回复延时
                UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"自动回复延时"
                                                                               message:nil
                                                                        preferredStyle:UIAlertControllerStyleActionSheet];
                for (NSInteger s = 0; s <= 10; s += 2) {
                    [sheet addAction:[UIAlertAction actionWithTitle:[NSString stringWithFormat:@"%ld 秒", (long)s] style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
                        config.autoReplyDelay = s;
                        [config saveConfig];
                        [self.tableView reloadData];
                    }]];
                }
                [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
                if (UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPad) {
                    sheet.popoverPresentationController.sourceView = self.view;
                }
                [self presentViewController:sheet animated:YES completion:nil];
                break;
            }
            case 4: { // 挂断回复内容
                UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"挂断回复内容"
                                                                               message:@"设置自动挂断后自动发送给密友的文字回复"
                                                                        preferredStyle:UIAlertControllerStyleAlert];
                [alert addTextFieldWithConfigurationHandler:^(UITextField *tf) {
                    tf.placeholder = @"等下在忙";
                    tf.text = config.autoReplyContent;
                }];
                [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
                [alert addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
                    NSString *val = alert.textFields.firstObject.text;
                    config.autoReplyContent = val.length > 0 ? val : @"等下在忙";
                    [config saveConfig];
                    [self.tableView reloadData];
                }]];
                [self presentViewController:alert animated:YES completion:nil];
                break;
            }
        }
    }
}


#pragma mark - Plugin-owned contact picker

- (void)openContactPickerForGroup:(BOOL)isGroup {
    if (self.presentedViewController) return;
    @try {
        BHPluginConfig *config = [BHPluginConfig sharedConfig];
        BHFriendSelectViewController *picker = [[BHFriendSelectViewController alloc] init];
        picker.isGroup = isGroup;
        picker.selectedContacts = isGroup ? config.hideRoomList : config.hideFriendList;
        picker.delegate = self;
        UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:picker];
        nav.modalPresentationStyle = UIModalPresentationFullScreen;
        [self presentViewController:nav animated:YES completion:nil];
    } @catch (NSException *e) {
        NSLog(@"[BHPlugin] openContactPickerForGroup exception: %@", e);
        [BHPluginConfig sharedConfig].isSelectingContacts = NO;
    }
}

- (void)didSelectContacts:(NSArray<NSString *> *)selectedUserNames isGroup:(BOOL)isGroup {
    BHPluginConfig *config = [BHPluginConfig sharedConfig];
    config.isSelectingContacts = NO;
    NSMutableDictionary *next = [NSMutableDictionary dictionary];
    for (NSString *u in selectedUserNames) {
        if ([u isKindOfClass:[NSString class]] && u.length > 0) {
            if (isGroup == [u hasSuffix:@"@chatroom"]) next[u] = @YES;
        }
    }
    if (isGroup) config.hideRoomList = next;
    else config.hideFriendList = next;
    [config saveConfig];
    [self.tableView reloadData];

    if (config.enableSessionBox) {
        BHTriggerMiyouLock(YES, nil);
    }
}

@end

