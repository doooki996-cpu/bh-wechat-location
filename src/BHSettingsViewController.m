// BHSettingsViewController.m - Plugin settings UI implementation

#import "BHSettingsViewController.h"
#import "BHPluginConfig.h"
#import "WeChatHeaders.h"
#import "BHSessionBoxViewController.h"
#import "BHLocationSettingsViewController.h"

typedef NS_ENUM(NSInteger, BHSettingSectionType) {
    BHSettingSectionCallKit = 0,
    BHSettingSectionPrivacy,      // 密友 (锁定状态下隐形)
    BHSettingSectionLocation,     // 虚拟定位
    BHSettingSectionMessage,      // 消息增强
    BHSettingSectionTimeline,     // 朋友圈
    BHSettingSectionUI,           // 界面模糊
};

@interface BHSettingsViewController ()
@property (nonatomic, strong) NSMutableArray<NSNumber *> *activeSections;
@end

@implementation BHSettingsViewController

- (instancetype)init {
    if (@available(iOS 13.0, *)) {
        return [super initWithStyle:UITableViewStyleInsetGrouped];
    }
    return [super initWithStyle:UITableViewStyleGrouped];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"伯虎助手";
    self.tableView.backgroundColor = [UIColor systemGroupedBackgroundColor];
    self.tableView.rowHeight = 50.0;
    [self rebuildHeaderCard];
    
    // 如果是被 present 打开的，显示完成关闭按钮
    if (self.navigationController.viewControllers.firstObject == self) {
        self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
            initWithTitle:@"完成"
            style:UIBarButtonItemStyleDone
            target:self
            action:@selector(dismissSelf)];
    }
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self reloadSectionsData];
    [self rebuildHeaderCard];
    [self.tableView reloadData];
}

- (void)rebuildHeaderCard {
    BHPluginConfig *config = [BHPluginConfig sharedConfig];
    CGFloat width = self.view.bounds.size.width > 0 ? self.view.bounds.size.width : UIScreen.mainScreen.bounds.size.width;
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, width, 96)];
    header.backgroundColor = [UIColor clearColor];

    UIView *card = [[UIView alloc] initWithFrame:CGRectMake(16, 12, width - 32, 76)];
    card.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    card.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
    card.layer.cornerRadius = 14.0;
    card.layer.masksToBounds = YES;

    UIImageView *logoView = [[UIImageView alloc] initWithFrame:CGRectMake(16, 16, 44, 44)];
    logoView.layer.cornerRadius = 11.0;
    logoView.layer.masksToBounds = YES;
    logoView.backgroundColor = [UIColor colorWithRed:0.03 green:0.75 blue:0.38 alpha:1.0];
    logoView.contentMode = UIViewContentModeCenter;
    if (@available(iOS 13.0, *)) {
        UIImageSymbolConfiguration *symCfg = [UIImageSymbolConfiguration configurationWithPointSize:22 weight:UIImageSymbolWeightBold];
        logoView.image = [[UIImage systemImageNamed:@"shield.lefthalf.filled" withConfiguration:symCfg] imageWithTintColor:[UIColor whiteColor] renderingMode:UIImageRenderingModeAlwaysOriginal];
    }
    [card addSubview:logoView];

    UILabel *titleLabel = [[UILabel alloc] initWithFrame:CGRectMake(72, 16, 110, 22)];
    titleLabel.text = @"伯虎助手";
    titleLabel.font = [UIFont systemFontOfSize:18 weight:UIFontWeightBold];
    titleLabel.textColor = [UIColor labelColor];
    [card addSubview:titleLabel];

    UILabel *verBadge = [[UILabel alloc] initWithFrame:CGRectMake(152, 18, 44, 18)];
    verBadge.frame = CGRectMake(152, 18, 54, 18);
    verBadge.text = [NSString stringWithFormat:@"v%@", kBHPluginVersion];
    verBadge.font = [UIFont systemFontOfSize:11 weight:UIFontWeightSemibold];
    verBadge.textAlignment = NSTextAlignmentCenter;
    verBadge.textColor = [UIColor colorWithRed:0.03 green:0.68 blue:0.34 alpha:1.0];
    verBadge.backgroundColor = [UIColor colorWithRed:0.03 green:0.75 blue:0.38 alpha:0.14];
    verBadge.layer.cornerRadius = 9.0;
    verBadge.layer.masksToBounds = YES;
    [card addSubview:verBadge];

    NSMutableArray *activeTags = [NSMutableArray array];
    if (config.enableSessionBox) [activeTags addObject:@"密友已开启"];
    if (config.enableAntiRevoke) [activeTags addObject:@"防撤回已开启"];
    if (config.enableBackgroundBlur) [activeTags addObject:@"后台模糊已开启"];
    if (config.enableFakeLocation) [activeTags addObject:@"虚拟定位已开启"];
    if (activeTags.count == 0) [activeTags addObject:@"点击下方开关配置功能"];

    UILabel *subLabel = [[UILabel alloc] initWithFrame:CGRectMake(72, 42, card.bounds.size.width - 84, 18)];
    subLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    subLabel.text = [activeTags componentsJoinedByString:@" · "];
    subLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightRegular];
    subLabel.textColor = [UIColor secondaryLabelColor];
    [card addSubview:subLabel];

    [header addSubview:card];
    self.tableView.tableHeaderView = header;
}

- (void)reloadSectionsData {
    BHPluginConfig *config = [BHPluginConfig sharedConfig];
    self.activeSections = [NSMutableArray array];
    
    [self.activeSections addObject:@(BHSettingSectionCallKit)];
    
    // 密友隐私保护配置栏：在助手设置中常驻显示，方便用户随时进入管理
    [self.activeSections addObject:@(BHSettingSectionPrivacy)];

    // 虚拟定位（位于密友设置之后；入口随密友「隐藏插件设置」联动隐身）
    [self.activeSections addObject:@(BHSettingSectionLocation)];

    [self.activeSections addObject:@(BHSettingSectionMessage)];
    [self.activeSections addObject:@(BHSettingSectionTimeline)];
    [self.activeSections addObject:@(BHSettingSectionUI)];
}

- (void)dismissSelf {
    [self dismissViewControllerAnimated:YES completion:nil];
}

#pragma mark - Table view data source

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return self.activeSections.count;
}

- (BHSettingSectionType)sectionTypeForIndex:(NSInteger)section {
    return [self.activeSections[section] integerValue];
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    BHSettingSectionType type = [self sectionTypeForIndex:section];
    switch (type) {
        case BHSettingSectionCallKit:   return @"系统通话集成";
        case BHSettingSectionPrivacy:   return @"密友设置";
        case BHSettingSectionLocation:  return @"虚拟定位";
        case BHSettingSectionMessage:   return @"消息功能增强";
        case BHSettingSectionTimeline:  return @"朋友圈增强";
        case BHSettingSectionUI:        return @"界面隐私保护";
    }
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    BHSettingSectionType type = [self sectionTypeForIndex:section];
    switch (type) {
        case BHSettingSectionCallKit:
            return @"微信语音与视频来电使用 iOS 原生电话接听界面。";
        case BHSettingSectionPrivacy:
            return @"开启密友后，可在微信首页或添加朋友搜索框输入密码解锁密友模式。若开启「隐藏插件设置」，锁定状态下整个伯虎助手入口将完全隐身。";
        case BHSettingSectionLocation:
            return @"全球任意地点虚拟定位：支持地图选点、多语言地址搜索与坐标输入（WGS-84 / GCJ-02 / BD-09）。大陆自动 GCJ-02 纠偏，港澳台及海外零偏移；默认关闭并零开销透传系统定位。";
        case BHSettingSectionMessage:
            return @"包含防撤回、消息转发、语音转发、语音自动转文字以及左右滑动快速引用回复。";
        case BHSettingSectionTimeline:
            return @"浏览朋友圈时自动隐藏他人动态上的可见范围分组图标标识。";
        case BHSettingSectionUI:
            return @"微信切后台或呼出多任务卡片时自动覆盖高斯模糊遮罩，防止泄露聊天。";
    }
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    BHSettingSectionType type = [self sectionTypeForIndex:section];
    switch (type) {
        case BHSettingSectionCallKit:   return 1;
        case BHSettingSectionPrivacy:   return 2;
        case BHSettingSectionLocation:  return 1;
        case BHSettingSectionMessage:   return 7;
        case BHSettingSectionTimeline:  return 1;
        case BHSettingSectionUI:        return 1;
    }
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    BHPluginConfig *config = [BHPluginConfig sharedConfig];
    BHSettingSectionType type = [self sectionTypeForIndex:indexPath.section];
    
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"BHSettingCell"];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1
                                     reuseIdentifier:@"BHSettingCell"];
    }
    
    cell.accessoryView = nil;
    cell.accessoryType = UITableViewCellAccessoryNone;
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    cell.textLabel.textColor = [UIColor labelColor];
    cell.textLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightRegular];
    cell.detailTextLabel.text = nil;
    cell.imageView.image = nil;
    
    UISwitch *toggle = [[UISwitch alloc] init];
    toggle.onTintColor = [UIColor colorWithRed:0.03 green:0.75 blue:0.38 alpha:1.0];
    toggle.tag = (NSInteger)type * 100 + indexPath.row;
    [toggle addTarget:self action:@selector(toggleChanged:) forControlEvents:UIControlEventValueChanged];
    
    switch (type) {
        case BHSettingSectionCallKit: {
            cell.textLabel.text = @"启用 CallKit 系统电话接听";
            cell.imageView.image = BHStyledIconImage(@"phone.fill", [UIColor systemGreenColor]);
            toggle.on = config.enableCallKit;
            cell.accessoryView = toggle;
            break;
        }
        case BHSettingSectionPrivacy: {
            if (indexPath.row == 0) {
                cell.textLabel.text = @"开启密友";
                cell.imageView.image = BHStyledIconImage(@"lock.shield.fill", [UIColor systemIndigoColor]);
                toggle.on = config.enableSessionBox;
                cell.accessoryView = toggle;
            } else {
                cell.textLabel.text = @"密友设置";
                cell.imageView.image = BHStyledIconImage(@"person.2.fill", [UIColor systemBlueColor]);
                cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
                cell.selectionStyle = UITableViewCellSelectionStyleDefault;
                NSUInteger fCount = config.hideFriendList.count;
                NSUInteger rCount = config.hideRoomList.count;
                cell.detailTextLabel.text = (fCount + rCount > 0)
                    ? [NSString stringWithFormat:@"%lu 好友 / %lu 群聊", (unsigned long)fCount, (unsigned long)rCount]
                    : @"未选择";
            }
            break;
        }
        case BHSettingSectionLocation: {
            cell.textLabel.text = @"虚拟定位";
            cell.imageView.image = BHStyledIconImage(@"location.fill", [UIColor systemRedColor]);
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;
            if (config.enableFakeLocation) {
                cell.detailTextLabel.text = @"已开启";
            } else if (config.fakeLocationConfigured) {
                cell.detailTextLabel.text = config.fakeLocationName.length > 0 ? config.fakeLocationName : @"已设置";
            } else {
                cell.detailTextLabel.text = @"未开启";
            }
            break;
        }
        case BHSettingSectionMessage: {
            switch (indexPath.row) {
                case 0:
                    cell.textLabel.text = @"拦截消息撤回 (防撤回)";
                    cell.imageView.image = BHStyledIconImage(@"arrow.uturn.backward", [UIColor systemOrangeColor]);
                    toggle.on = config.enableAntiRevoke;
                    cell.accessoryView = toggle;
                    break;
                case 1:
                    cell.textLabel.text = @"不提示撤回内容";
                    cell.imageView.image = BHStyledIconImage(@"eye.slash.fill", [UIColor systemPurpleColor]);
                    toggle.on = config.disableRevokeTip;
                    cell.accessoryView = toggle;
                    break;
                case 2:
                    cell.textLabel.text = @"消息转发增强";
                    cell.imageView.image = BHStyledIconImage(@"paperplane.fill", [UIColor systemBlueColor]);
                    toggle.on = config.enableForwardMsg;
                    cell.accessoryView = toggle;
                    break;
                case 3:
                    cell.textLabel.text = @"语音消息转发";
                    cell.imageView.image = BHStyledIconImage(@"waveform", [UIColor systemTealColor]);
                    toggle.on = config.enableForwardVoice;
                    cell.accessoryView = toggle;
                    break;
                case 4:
                    cell.textLabel.text = @"群聊语音自动转文字";
                    cell.imageView.image = BHStyledIconImage(@"bubble.left.and.bubble.right.fill", [UIColor systemGreenColor]);
                    toggle.on = config.enableRoomVoiceToText;
                    cell.accessoryView = toggle;
                    break;
                case 5:
                    cell.textLabel.text = @"私聊语音自动转文字";
                    cell.imageView.image = BHStyledIconImage(@"text.bubble.fill", [UIColor systemCyanColor]);
                    toggle.on = config.enableChatVoiceToText;
                    cell.accessoryView = toggle;
                    break;
                case 6:
                    cell.textLabel.text = @"滑动消息快速引用回复";
                    cell.imageView.image = BHStyledIconImage(@"quote.bubble.fill", [UIColor systemIndigoColor]);
                    toggle.on = config.enableQuickQuote;
                    cell.accessoryView = toggle;
                    break;
            }
            break;
        }
        case BHSettingSectionTimeline: {
            cell.textLabel.text = @"隐藏朋友圈可见范围图标";
            cell.imageView.image = BHStyledIconImage(@"sparkles.rectangle.stack.fill", [UIColor systemPinkColor]);
            toggle.on = config.enableHideTimelineIcon;
            cell.accessoryView = toggle;
            break;
        }
        case BHSettingSectionUI: {
            cell.textLabel.text = @"后台模糊特效";
            cell.imageView.image = BHStyledIconImage(@"rectangle.portrait.on.rectangle.portrait.angled.fill", [UIColor systemPurpleColor]);
            toggle.on = config.enableBackgroundBlur;
            cell.accessoryView = toggle;
            break;
        }
    }
    
    return cell;
}

- (void)toggleChanged:(UISwitch *)sender {
    BHPluginConfig *config = [BHPluginConfig sharedConfig];
    BHSettingSectionType type = sender.tag / 100;
    NSInteger row = sender.tag % 100;
    
    switch (type) {
        case BHSettingSectionCallKit:
            config.enableCallKit = sender.on;
            break;
        case BHSettingSectionPrivacy:
            if (!sender.on) {
                config.enableSessionBox = NO;
                config.sessionBoxUnlocked = NO;
                [config saveConfig];
                [self reloadSectionsData];
                [self.tableView reloadData];
                BHTriggerMiyouLock(NO, nil);
            } else {
                // 原版规则：打开开关需要输入文字确认，再输入密码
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
                    // 第二步：输入密码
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
                        config.sessionBoxUnlocked = NO; // 开启后立即上锁并生效隐藏！
                        [config saveConfig];
                        [self reloadSectionsData];
                        [self rebuildHeaderCard];
                        [self.tableView reloadData];
                        BHTriggerMiyouLock(YES, nil);
                    }]];
                    [self presentViewController:alert2 animated:YES completion:nil];
                }]];
                [self presentViewController:alert1 animated:YES completion:nil];
            }
            break;
        case BHSettingSectionMessage:
            switch (row) {
                case 0: config.enableAntiRevoke      = sender.on; break;
                case 1: config.disableRevokeTip      = sender.on; break;
                case 2: config.enableForwardMsg       = sender.on; break;
                case 3: config.enableForwardVoice     = sender.on; break;
                case 4: config.enableRoomVoiceToText  = sender.on; break;
                case 5: config.enableChatVoiceToText  = sender.on; break;
                case 6: config.enableQuickQuote       = sender.on; break;
            }
            break;
        case BHSettingSectionTimeline:
            config.enableHideTimelineIcon = sender.on;
            break;
        case BHSettingSectionUI:
            config.enableBackgroundBlur = sender.on;
            break;
        default:
            break;
    }
    [config saveConfig];
    [self rebuildHeaderCard];
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    BHSettingSectionType type = [self sectionTypeForIndex:indexPath.section];
    
    if (type == BHSettingSectionPrivacy && indexPath.row == 1) {
        BHSessionBoxViewController *vc = [[BHSessionBoxViewController alloc] init];
        [self.navigationController pushViewController:vc animated:YES];
    } else if (type == BHSettingSectionLocation && indexPath.row == 0) {
        BHLocationSettingsViewController *vc = [[BHLocationSettingsViewController alloc] init];
        [self.navigationController pushViewController:vc animated:YES];
    }
}

@end
