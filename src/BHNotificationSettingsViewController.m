// BHNotificationSettingsViewController.m - 通知设置 (1:1 还原原版)

#import "BHNotificationSettingsViewController.h"
#import "BHPluginConfig.h"

@interface BHNotificationSettingsViewController ()
@end

@implementation BHNotificationSettingsViewController

- (instancetype)init {
    if (@available(iOS 13.0, *)) {
        return [super initWithStyle:UITableViewStyleInsetGrouped];
    }
    return [super initWithStyle:UITableViewStyleGrouped];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"通知设置";
    self.tableView.backgroundColor = [UIColor systemGroupedBackgroundColor];
    self.tableView.rowHeight = 50.0;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.tableView reloadData];
}

#pragma mark - Table View Data Source

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 1;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return 5;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return nil;
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return [@[
        @"⭕️伪装通知：开启后在后台收到密友消息时会将通知伪装成微信团队:[应用消息]",
        @"⭕️个性通知：当处于后台收到密友消息时会播放个性通知音",
        @"⚠️注意⚠️：因苹果消息推送机制，微信处于后台超过20秒左右就无法伪装消息，如果需要伪装请配合强制后台插件或直接关闭消息显示详情！"
    ] componentsJoinedByString:@"\n"];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"BHNotifyCell"];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:@"BHNotifyCell"];
    }
    cell.accessoryView = nil;
    cell.accessoryType = UITableViewCellAccessoryNone;
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    cell.textLabel.textColor = [UIColor labelColor];
    cell.detailTextLabel.text = nil;

    BHPluginConfig *config = [BHPluginConfig sharedConfig];

    UISwitch *toggle = [[UISwitch alloc] init];
    toggle.onTintColor = [UIColor colorWithRed:0.03 green:0.75 blue:0.38 alpha:1.0];
    toggle.tag = indexPath.row;
    [toggle addTarget:self action:@selector(toggleChanged:) forControlEvents:UIControlEventValueChanged];

    switch (indexPath.row) {
        case 0:
            cell.textLabel.text = @"伪装通知";
            cell.imageView.image = BHStyledIconImage(@"bell.and.waves.left.and.right.fill", [UIColor systemGreenColor]);
            toggle.on = config.fakeNotification;
            cell.accessoryView = toggle;
            break;
        case 1:
            cell.textLabel.text = @"通知标题";
            cell.imageView.image = BHStyledIconImage(@"textformat", [UIColor systemBlueColor]);
            cell.detailTextLabel.text = config.fakeNotifyTitle ?: @"微信团队";
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;
            break;
        case 2:
            cell.textLabel.text = @"通知内容";
            cell.imageView.image = BHStyledIconImage(@"text.alignleft", [UIColor systemIndigoColor]);
            cell.detailTextLabel.text = config.fakeNotifyContent ?: @"[应用消息]";
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;
            break;
        case 3:
            cell.textLabel.text = @"个性通知";
            cell.imageView.image = BHStyledIconImage(@"speaker.wave.2.fill", [UIColor systemOrangeColor]);
            toggle.on = config.customSound;
            cell.accessoryView = toggle;
            break;
        case 4:
            cell.textLabel.text = @"通知铃声";
            cell.imageView.image = BHStyledIconImage(@"music.note", [UIColor systemPinkColor]);
            cell.detailTextLabel.text = config.customSoundName ?: @"NewMail";
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;
            break;
    }

    return cell;
}

- (void)toggleChanged:(UISwitch *)sender {
    BHPluginConfig *config = [BHPluginConfig sharedConfig];
    if (sender.tag == 0) {
        config.fakeNotification = sender.on;
    } else if (sender.tag == 3) {
        config.customSound = sender.on;
    }
    [config saveConfig];
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    BHPluginConfig *config = [BHPluginConfig sharedConfig];

    if (indexPath.row == 1) {
        // 设置伪装通知标题
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"通知标题"
                                                                       message:@"设置伪装通知标题"
                                                                preferredStyle:UIAlertControllerStyleAlert];
        [alert addTextFieldWithConfigurationHandler:^(UITextField *tf) {
            tf.placeholder = @"微信团队";
            tf.text = config.fakeNotifyTitle;
        }];
        [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        [alert addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            NSString *val = alert.textFields.firstObject.text;
            config.fakeNotifyTitle = val.length > 0 ? val : @"微信团队";
            [config saveConfig];
            [self.tableView reloadData];
        }]];
        [self presentViewController:alert animated:YES completion:nil];
    } else if (indexPath.row == 2) {
        // 设置伪装通知内容
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"通知内容"
                                                                       message:@"设置伪装通知内容"
                                                                preferredStyle:UIAlertControllerStyleAlert];
        [alert addTextFieldWithConfigurationHandler:^(UITextField *tf) {
            tf.placeholder = @"[应用消息]";
            tf.text = config.fakeNotifyContent;
        }];
        [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        [alert addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            NSString *val = alert.textFields.firstObject.text;
            config.fakeNotifyContent = val.length > 0 ? val : @"[应用消息]";
            [config saveConfig];
            [self.tableView reloadData];
        }]];
        [self presentViewController:alert animated:YES completion:nil];
    } else if (indexPath.row == 4) {
        // 选择铃声
        UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"选择通知铃声"
                                                                       message:nil
                                                                preferredStyle:UIAlertControllerStyleActionSheet];
        NSArray *sounds = @[@"NewMail", @"Calypso", @"Chime", @"Glass", @"Horn", @"Bell", @"Electronic"];
        for (NSString *s in sounds) {
            [sheet addAction:[UIAlertAction actionWithTitle:s style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
                config.customSoundName = s;
                [config saveConfig];
                [self.tableView reloadData];
            }]];
        }
        [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        if (UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPad) {
            sheet.popoverPresentationController.sourceView = self.view;
        }
        [self presentViewController:sheet animated:YES completion:nil];
    }
}

@end

