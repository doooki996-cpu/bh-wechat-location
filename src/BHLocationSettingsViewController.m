// BHLocationSettingsViewController.m - 虚拟定位设置页
// InsetGrouped 原生 UI：总开关、当前目标点卡片、移动模式/半径/速度、>15 km 跨距提醒、常用地点收藏夹

#import "BHLocationSettingsViewController.h"
#import "BHPluginConfig.h"
#import "BHLocationEngine.h"
#import "BHLocationHook.h"
#import "BHCoordTransform.h"
#import "BHMapPickerViewController.h"
#import <math.h>

typedef NS_ENUM(NSInteger, BHLocationSettingSection) {
    BHLocationSettingSectionMaster = 0,   // 总开关
    BHLocationSettingSectionTarget,       // 当前目标点卡片
    BHLocationSettingSectionBehavior,     // 移动模式 / 半径 / 速度
    BHLocationSettingSectionWarning,      // >15 km 跨距提醒
    BHLocationSettingSectionFavorites,    // 收藏夹
};

typedef NS_ENUM(NSInteger, BHLocationBehaviorRow) {
    BHLocationBehaviorRowMode = 0,
    BHLocationBehaviorRowRadius,
    BHLocationBehaviorRowSpeed,
};

static NSString *BHMoveModeName(NSInteger mode) {
    switch (mode) {
        case 1: return @"区域随机漫游";
        case 2: return @"纯定点";
        default: return @"静止微漂移";
    }
}

@interface BHLocationSettingsViewController ()
@property (nonatomic, strong) UISlider *radiusSlider;
@property (nonatomic, strong) UISlider *speedSlider;
@property (nonatomic, strong) UILabel *radiusValueLabel;
@property (nonatomic, strong) UILabel *speedValueLabel;
@property (nonatomic, strong) UISegmentedControl *modeControl;
@end

@implementation BHLocationSettingsViewController

- (instancetype)init {
    if (@available(iOS 13.0, *)) {
        return [super initWithStyle:UITableViewStyleInsetGrouped];
    }
    return [super initWithStyle:UITableViewStyleGrouped];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"虚拟定位";
    self.tableView.backgroundColor = [UIColor systemGroupedBackgroundColor];
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.tableView reloadData];
}

#pragma mark - Helpers

- (BHPluginConfig *)config {
    return [BHPluginConfig sharedConfig];
}

- (void)presentAlertWithTitle:(NSString *)title message:(NSString *)message {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)openMapPicker {
    BHMapPickerViewController *vc = [[BHMapPickerViewController alloc] init];
    [self.navigationController pushViewController:vc animated:YES];
}

- (void)reloadAfterConfigChange {
    [[BHLocationEngine sharedEngine] resetAnchorToCurrentConfig];
    BHLocationHookNotifyLocationChanged();
    [self.tableView reloadData];
}

#pragma mark - Table data source

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 5;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    switch (section) {
        case BHLocationSettingSectionMaster:    return 1;
        case BHLocationSettingSectionTarget:    return 1;
        case BHLocationSettingSectionBehavior:  return 3;
        case BHLocationSettingSectionWarning:   return 1;
        case BHLocationSettingSectionFavorites: return MAX((NSInteger)self.config.savedLocations.count, 1);
    }
    return 0;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    switch (section) {
        case BHLocationSettingSectionMaster:    return nil;
        case BHLocationSettingSectionTarget:    return @"当前目标点（WGS-84）";
        case BHLocationSettingSectionBehavior:  return @"移动模式与参数";
        case BHLocationSettingSectionWarning:   return @"跨距风控";
        case BHLocationSettingSectionFavorites: return @"常用地点收藏夹（最多 50 条）";
    }
    return nil;
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    switch (section) {
        case BHLocationSettingSectionMaster:
            return @"默认关闭。关闭时所有定位 Hook 直接透传系统原始实现，零开销、无副作用。";
        case BHLocationSettingSectionTarget:
            return @"配置层与 CLLocationManager 注入层统一使用标准 WGS-84：中国大陆由微信原生管线自动做 GCJ-02 纠偏；香港、澳门、台湾及海外任意地点零偏移。";
        case BHLocationSettingSectionBehavior:
            return @"静止微漂移（默认）：3~8 秒随机周期缓漂 + 高斯抖动，speed=0、course=-1；区域随机漫游：半径内非周期随机移动，speed/course 与实际位移一致；纯定点：仅 ±0.3 m 极微噪声。";
        case BHLocationSettingSectionWarning:
            return @"与上一次应用的位置距离超过 15 km 时，应用前会弹窗确认，降低跨区瞬移风控风险。";
        case BHLocationSettingSectionFavorites:
            return @"左滑可删除；点击即可切换到该地点。收藏夹数据仅保存在本机。";
    }
    return nil;
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    switch (indexPath.section) {
        case BHLocationSettingSectionTarget: return 82.0;
        case BHLocationSettingSectionBehavior: return indexPath.row == BHLocationBehaviorRowMode ? 56.0 : 54.0;
        default: return 52.0;
    }
}

- (UIView *)sliderAccessoryWithSlider:(UISlider *)slider label:(UILabel *)label {
    UIView *container = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 176, 32)];
    slider.frame = CGRectMake(0, 0, 116, 32);
    label.frame = CGRectMake(118, 0, 58, 32);
    label.font = [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightMedium];
    label.textAlignment = NSTextAlignmentRight;
    label.textColor = [UIColor secondaryLabelColor];
    [container addSubview:slider];
    [container addSubview:label];
    return container;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    BHPluginConfig *config = self.config;
    NSInteger section = indexPath.section;
    NSInteger row = indexPath.row;

    if (section == BHLocationSettingSectionTarget) {
        UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
        cell.textLabel.text = config.fakeLocationConfigured ? config.fakeLocationName : @"未设置位置";
        cell.textLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
        cell.textLabel.textColor = [UIColor labelColor];
        cell.textLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        cell.imageView.image = BHStyledIconImage(@"mappin.and.ellipse", [UIColor systemRedColor]);
        cell.detailTextLabel.numberOfLines = 2;
        cell.detailTextLabel.font = [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightRegular];
        cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];
        cell.detailTextLabel.text = [self targetDetailText];
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        return cell;
    }

    if (section == BHLocationSettingSectionFavorites) {
        UITableViewCell *cell = nil;
        if (config.savedLocations.count == 0) {
            cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
            cell.textLabel.text = @"暂无收藏地点";
            cell.textLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightRegular];
            cell.textLabel.textColor = [UIColor secondaryLabelColor];
            cell.detailTextLabel.text = @"去地图选点页收藏常用地点";
            cell.detailTextLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightRegular];
            cell.detailTextLabel.textColor = [UIColor tertiaryLabelColor];
            cell.imageView.image = BHStyledIconImage(@"bookmark", [UIColor systemGrayColor]);
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;
            return cell;
        }
        NSDictionary *d = (row < (NSInteger)config.savedLocations.count) ? config.savedLocations[row] : nil;
        NSString *name = [d[@"name"] isKindOfClass:[NSString class]] ? d[@"name"] : @"未命名地点";
        NSNumber *latObj = [d[@"latitude"] isKindOfClass:[NSNumber class]] ? d[@"latitude"] : @0;
        NSNumber *lngObj = [d[@"longitude"] isKindOfClass:[NSNumber class]] ? d[@"longitude"] : @0;
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
        cell.textLabel.text = name;
        cell.textLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightRegular];
        cell.textLabel.textColor = [UIColor labelColor];
        cell.detailTextLabel.text = [NSString stringWithFormat:@"WGS-84  %.6f, %.6f · %@",
                                     latObj.doubleValue, lngObj.doubleValue,
                                     BHIsInMainlandChina(latObj.doubleValue, lngObj.doubleValue) ? @"中国大陆" : @"海外/港澳台"];
        cell.detailTextLabel.font = [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightRegular];
        cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];
        cell.imageView.image = BHStyledIconImage(@"bookmark.fill", [UIColor systemOrangeColor]);
        cell.accessoryType = UITableViewCellAccessoryNone;
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        return cell;
    }

    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
    cell.textLabel.textColor = [UIColor labelColor];
    cell.textLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightRegular];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;

    if (section == BHLocationSettingSectionMaster) {
        cell.textLabel.text = @"开启虚拟定位";
        cell.imageView.image = BHStyledIconImage(@"location.fill", [UIColor systemGreenColor]);
        UISwitch *toggle = [[UISwitch alloc] init];
        toggle.onTintColor = [UIColor colorWithRed:0.03 green:0.75 blue:0.38 alpha:1.0];
        toggle.on = config.enableFakeLocation;
        toggle.tag = section * 100 + row;
        [toggle addTarget:self action:@selector(toggleChanged:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = toggle;
        cell.detailTextLabel.text = config.enableFakeLocation ? @"已开启" : @"默认关闭";
        cell.detailTextLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightRegular];
        cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];
        return cell;
    }

    if (section == BHLocationSettingSectionWarning) {
        cell.textLabel.text = @">15 km 跨距瞬移提醒";
        cell.imageView.image = BHStyledIconImage(@"exclamationmark.triangle.fill", [UIColor systemOrangeColor]);
        UISwitch *toggle = [[UISwitch alloc] init];
        toggle.onTintColor = [UIColor colorWithRed:0.03 green:0.75 blue:0.38 alpha:1.0];
        toggle.on = config.warnOnLargeJump;
        toggle.tag = section * 100 + row;
        [toggle addTarget:self action:@selector(toggleChanged:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = toggle;
        return cell;
    }

    // section == Behavior
    if (row == BHLocationBehaviorRowMode) {
        cell.textLabel.text = @"移动模式";
        cell.imageView.image = BHStyledIconImage(@"figure.walk", [UIColor systemTealColor]);
        UISegmentedControl *seg = [[UISegmentedControl alloc] initWithItems:@[@"静止微漂移", @"区域漫游", @"纯定点"]];
        seg.frame = CGRectMake(0, 0, 238, 32);
        seg.selectedSegmentIndex = MIN(MAX(config.locationMoveMode, 0), 2);
        seg.apportionsSegmentWidthsByContent = YES;
        UIFont *segFont = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
        [seg setTitleTextAttributes:@{ NSFontAttributeName: segFont } forState:UIControlStateNormal];
        [seg setTitleTextAttributes:@{ NSFontAttributeName: segFont } forState:UIControlStateSelected];
        [seg addTarget:self action:@selector(modeChanged:) forControlEvents:UIControlEventValueChanged];
        self.modeControl = seg;
        cell.accessoryView = seg;
        return cell;
    }

    if (row == BHLocationBehaviorRowRadius) {
        cell.textLabel.text = @"漫游半径";
        cell.imageView.image = BHStyledIconImage(@"circle.dashed", [UIColor systemBlueColor]);
        UISlider *slider = [[UISlider alloc] init];
        slider.minimumValue = 20.0;
        slider.maximumValue = 2000.0;
        slider.value = MIN(MAX((float)config.wanderRadiusMeters, 20.0f), 2000.0f);
        slider.continuous = YES;
        slider.minimumTrackTintColor = [UIColor systemGreenColor];
        [slider addTarget:self action:@selector(radiusSliderChanged:) forControlEvents:UIControlEventValueChanged];
        [slider addTarget:self action:@selector(sliderTouchEnded:) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
        UILabel *valueLabel = [[UILabel alloc] init];
        valueLabel.text = [NSString stringWithFormat:@"%.0f m", round(slider.value / 5.0) * 5.0];
        self.radiusSlider = slider;
        self.radiusValueLabel = valueLabel;
        cell.accessoryView = [self sliderAccessoryWithSlider:slider label:valueLabel];
        return cell;
    }

    // row == Speed
    cell.textLabel.text = @"漫游速度";
    cell.imageView.image = BHStyledIconImage(@"speedometer", [UIColor systemPurpleColor]);
    UISlider *slider = [[UISlider alloc] init];
    slider.minimumValue = 0.5;
    slider.maximumValue = 12.0;
    slider.value = MIN(MAX((float)config.wanderSpeedMps, 0.5f), 12.0f);
    slider.continuous = YES;
    slider.minimumTrackTintColor = [UIColor systemGreenColor];
    [slider addTarget:self action:@selector(speedSliderChanged:) forControlEvents:UIControlEventValueChanged];
    [slider addTarget:self action:@selector(sliderTouchEnded:) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
    UILabel *valueLabel = [[UILabel alloc] init];
    valueLabel.text = [NSString stringWithFormat:@"%.1f m/s", round(slider.value * 10.0) / 10.0];
    self.speedSlider = slider;
    self.speedValueLabel = valueLabel;
    cell.accessoryView = [self sliderAccessoryWithSlider:slider label:valueLabel];
    return cell;
}

- (NSString *)targetDetailText {
    BHPluginConfig *config = self.config;
    if (!config.fakeLocationConfigured || !BHIsValidCoordinate(config.fakeLatitude, config.fakeLongitude)) {
        return @"尚未设置 · 点击打开地图选点 / 搜索 / 输入坐标";
    }
    NSString *region = BHIsInMainlandChina(config.fakeLatitude, config.fakeLongitude)
        ? @"中国大陆 · GCJ-02 纠偏" : @"海外/港澳台 · 零偏移";
    return [NSString stringWithFormat:@"WGS-84  %.6f, %.6f\n%@ · 海拔 %.0f m · %@",
            config.fakeLatitude, config.fakeLongitude, region, config.fakeAltitude, BHMoveModeName(config.locationMoveMode)];
}

#pragma mark - Actions

- (void)toggleChanged:(UISwitch *)sender {
    BHPluginConfig *config = self.config;
    NSInteger section = sender.tag / 100;
    if (section == BHLocationSettingSectionMaster) {
        if (sender.on) {
            if (!config.fakeLocationConfigured || !BHIsValidCoordinate(config.fakeLatitude, config.fakeLongitude)) {
                sender.on = NO;
                UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"尚未设置目标位置"
                                                                               message:@"请先在地图上选择地点或输入坐标，再开启虚拟定位。"
                                                                        preferredStyle:UIAlertControllerStyleAlert];
                __weak typeof(self) weakSelf = self;
                [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
                [alert addAction:[UIAlertAction actionWithTitle:@"去选点" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
                    [weakSelf openMapPicker];
                }]];
                [self presentViewController:alert animated:YES completion:nil];
                return;
            }
            config.enableFakeLocation = YES;
            [config saveConfig];
            [self reloadAfterConfigChange];
        } else {
            config.enableFakeLocation = NO;
            [config saveConfig];
            [self reloadAfterConfigChange];
        }
        return;
    }
    if (section == BHLocationSettingSectionWarning) {
        config.warnOnLargeJump = sender.on;
        [config saveConfig];
        return;
    }
}

- (void)modeChanged:(UISegmentedControl *)sender {
    BHPluginConfig *config = self.config;
    config.locationMoveMode = MIN(MAX((NSInteger)sender.selectedSegmentIndex, 0), 2);
    [config saveConfig];
    [self reloadAfterConfigChange];
}

- (void)radiusSliderChanged:(UISlider *)sender {
    double snapped = round((double)sender.value / 5.0) * 5.0;
    snapped = MIN(MAX(snapped, 20.0), 2000.0);
    self.radiusValueLabel.text = [NSString stringWithFormat:@"%.0f m", snapped];
    self.config.wanderRadiusMeters = snapped;
}

- (void)speedSliderChanged:(UISlider *)sender {
    double snapped = round((double)sender.value * 10.0) / 10.0;
    snapped = MIN(MAX(snapped, 0.5), 12.0);
    self.speedValueLabel.text = [NSString stringWithFormat:@"%.1f m/s", snapped];
    self.config.wanderSpeedMps = snapped;
}

- (void)sliderTouchEnded:(UISlider *)sender {
    BHPluginConfig *config = self.config;
    if (sender == self.radiusSlider) {
        double snapped = round((double)sender.value / 5.0) * 5.0;
        config.wanderRadiusMeters = MIN(MAX(snapped, 20.0), 2000.0);
    } else {
        double snapped = round((double)sender.value * 10.0) / 10.0;
        config.wanderSpeedMps = MIN(MAX(snapped, 0.5), 12.0);
    }
    [config saveConfig];
    [self reloadAfterConfigChange];
}

- (void)applySavedLocationAtIndex:(NSUInteger)index {
    BHPluginConfig *config = self.config;
    if (index >= config.savedLocations.count) return;
    NSDictionary *d = config.savedLocations[index];
    NSNumber *latObj = [d[@"latitude"] isKindOfClass:[NSNumber class]] ? d[@"latitude"] : nil;
    NSNumber *lngObj = [d[@"longitude"] isKindOfClass:[NSNumber class]] ? d[@"longitude"] : nil;
    if (!latObj || !lngObj) return;
    double lat = latObj.doubleValue, lng = lngObj.doubleValue;
    if (!BHIsValidCoordinate(lat, lng)) return;
    double alt = [d[@"altitude"] isKindOfClass:[NSNumber class]] ? [d[@"altitude"] doubleValue] : config.fakeAltitude;
    NSString *name = [d[@"name"] isKindOfClass:[NSString class]] ? d[@"name"] : @"未命名地点";

    double distance = 0.0;
    if (BHShouldWarnForLargeJump(lat, lng, &distance)) {
        NSString *msg = [NSString stringWithFormat:@"“%@” 与上一次应用的位置相距 %.2f km（超过 15 km）。\n跨度过大可能触发位置风控，确定仍要切换吗？",
                         name, distance / 1000.0];
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"跨距瞬移提醒"
                                                                       message:msg
                                                                preferredStyle:UIAlertControllerStyleAlert];
        __weak typeof(self) weakSelf = self;
        [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        [alert addAction:[UIAlertAction actionWithTitle:@"仍然应用" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
            BHApplyFakeLocation(lat, lng, alt, name);
            [weakSelf afterApply];
        }]];
        [self presentViewController:alert animated:YES completion:nil];
        return;
    }
    BHApplyFakeLocation(lat, lng, alt, name);
    [self afterApply];
}

- (void)afterApply {
    BHPluginConfig *config = self.config;
    [self.tableView reloadData];
    if (!config.enableFakeLocation) {
        [self presentAlertWithTitle:@"已保存目标位置"
                            message:@"虚拟定位总开关当前处于关闭状态，打开“开启虚拟定位”后即可生效。"];
    }
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    BHPluginConfig *config = self.config;
    if (indexPath.section == BHLocationSettingSectionTarget) {
        [self openMapPicker];
        return;
    }
    if (indexPath.section == BHLocationSettingSectionFavorites) {
        if (config.savedLocations.count == 0) {
            [self openMapPicker];
            return;
        }
        [self applySavedLocationAtIndex:(NSUInteger)indexPath.row];
    }
}

- (UISwipeActionsConfiguration *)tableView:(UITableView *)tableView trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section != BHLocationSettingSectionFavorites) return nil;
    BHPluginConfig *config = self.config;
    if (indexPath.row >= (NSInteger)config.savedLocations.count) return nil;
    __weak typeof(self) weakSelf = self;
    UIContextualAction *deleteAction = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive
                                                                               title:@"删除"
                                                                             handler:^(UIContextualAction *action, UIView *sourceView, void (^completionHandler)(BOOL)) {
        [config removeSavedLocationAtIndex:(NSUInteger)indexPath.row];
        [weakSelf.tableView reloadData];
        completionHandler(YES);
    }];
    UISwipeActionsConfiguration *cfg = [UISwipeActionsConfiguration configurationWithActions:@[deleteAction]];
    cfg.performsFirstActionWithFullSwipe = YES;
    return cfg;
}

@end
