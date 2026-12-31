// BHMapPickerViewController.m - 全屏地图选点页
//
// 功能：
//  - 全屏 MKMapView（标记为插件内部地图，定位 Hook 白名单放行）+ 居中大头针 + 底部实时反地理编码卡片
//  - 顶部搜索框：MKLocalSearchCompleter / MKLocalSearch 全球地名搜索 + 用户主动点击的 OpenStreetMap Nominatim 兜底
//  - 右上角：「输入坐标」（latitude, longitude / 地图链接，支持 WGS-84 / GCJ-02 / BD-09 归一化）与「切换底图」
//  - 「应用此位置」：>15 km 跨距确认 → 保存配置 → resetAnchorToCurrentConfig → BHLocationHookNotifyLocationChanged

#import "BHMapPickerViewController.h"
#import "BHPluginConfig.h"
#import "BHCoordTransform.h"
#import "BHLocationEngine.h"
#import "BHLocationHook.h"
#import <MapKit/MapKit.h>
#import <CoreLocation/CoreLocation.h>
#import <math.h>

typedef NS_ENUM(NSInteger, BHMapSearchMode) {
    BHMapSearchModeNone       = 0,
    BHMapSearchModeCompletions = 1,
    BHMapSearchModeMapItems   = 2,
    BHMapSearchModeOSM        = 3,
};

static NSString *BHLocalizedNameFromPlacemark(CLPlacemark *p) {
    if (!p) return nil;
    NSString *name = p.name;
    if (name.length == 0) name = p.locality;
    if (name.length == 0) name = p.administrativeArea;
    if (name.length == 0) name = p.country;
    if (name.length == 0) return nil;
    NSMutableArray<NSString *> *extras = [NSMutableArray array];
    if (p.locality.length > 0 && ![name containsString:p.locality]) [extras addObject:p.locality];
    if (p.country.length > 0 && ![name containsString:p.country]) [extras addObject:p.country];
    NSString *full = extras.count > 0 ? [NSString stringWithFormat:@"%@ · %@", name, [extras componentsJoinedByString:@", "]] : name;
    return full.length > 90 ? [full substringToIndex:90] : full;
}

static UIButton *BHMakePickerButton(NSString *title, UIColor *bg, UIColor *fg) {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    [b setTitle:title forState:UIControlStateNormal];
    [b setTitleColor:fg forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    b.titleLabel.adjustsFontSizeToFitWidth = YES;
    b.titleLabel.minimumScaleFactor = 0.8;
    b.backgroundColor = bg;
    b.layer.cornerRadius = 12.0;
    b.translatesAutoresizingMaskIntoConstraints = NO;
    return b;
}

@interface BHMapPickerViewController ()
    <MKMapViewDelegate, UISearchBarDelegate, MKLocalSearchCompleterDelegate, UITableViewDataSource, UITableViewDelegate>

@property (nonatomic, strong) MKMapView *mapView;
@property (nonatomic, strong) UIImageView *pinView;
@property (nonatomic, strong) UISearchBar *searchBar;
@property (nonatomic, strong) UITableView *suggestionTable;
@property (nonatomic, strong) UIView *bottomCard;
@property (nonatomic, strong) UILabel *nameLabel;
@property (nonatomic, strong) UILabel *detailLabel;
@property (nonatomic, strong) UIButton *applyButton;
@property (nonatomic, strong) UIButton *favoriteButton;
@property (nonatomic, strong) UILabel *attributionLabel;

@property (nonatomic, strong) MKLocalSearchCompleter *completer;
@property (nonatomic, strong) MKLocalSearch *localSearch;
@property (nonatomic, strong) CLGeocoder *geocoder;
@property (nonatomic, assign) BHMapSearchMode searchMode;
@property (nonatomic, copy) NSArray<MKLocalSearchCompletion *> *completions;
@property (nonatomic, copy) NSArray<MKMapItem *> *mapItems;
@property (nonatomic, copy) NSArray<NSDictionary *> *osmResults;
@property (nonatomic, copy) NSString *currentQuery;
@property (nonatomic, copy) NSString *osmError;
@property (nonatomic, assign) BOOL osmLoading;
@property (nonatomic, assign) NSUInteger osmGeneration;
@property (nonatomic, strong) NSURLSessionDataTask *osmTask;

@property (nonatomic, copy) NSString *resolvedName;
@property (nonatomic, assign) CLLocationCoordinate2D currentCoordinate; // 统一存储标准 WGS-84
@property (nonatomic, strong) MKTileOverlay *tileOverlay;
@property (nonatomic, assign) BOOL didInitialRegion;
@property (nonatomic, assign) NSUInteger geocodeGeneration;
@property (nonatomic, assign) BOOL skipNextReverseGeocode;
@end

@implementation BHMapPickerViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"选择位置";
    self.view.backgroundColor = [UIColor systemBackgroundColor];
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;

    // 必须在任何定位活动之前标记：插件内部地图不参与定位 Hook 劫持
    // 注意：setupBottomCard 必须在 setupSuggestionTable 之前调用（后者约束依赖 self.bottomCard.topAnchor）
    [self setupMap];
    [self setupNavigationItems];
    [self setupSearchBar];
    [self setupBottomCard];
    [self setupSuggestionTable];
    [self setupAttributionLabel];

    self.completer = [[MKLocalSearchCompleter alloc] init];
    self.completer.delegate = self;
    if (@available(iOS 13.0, *)) {
        self.completer.resultTypes = MKLocalSearchCompleterResultTypeAddress | MKLocalSearchCompleterResultTypePointOfInterest;
    }
    self.geocoder = [[CLGeocoder alloc] init];

    BHPluginConfig *config = [BHPluginConfig sharedConfig];
    if (config.fakeLocationConfigured && BHIsValidCoordinate(config.fakeLatitude, config.fakeLongitude)) {
        self.resolvedName = config.fakeLocationName;
    } else {
        self.resolvedName = @"拖动地图或搜索地点";
    }
    self.currentCoordinate = kCLLocationCoordinate2DInvalid;
    self.searchMode = BHMapSearchModeNone;
    self.completions = @[];
    self.mapItems = @[];
    self.osmResults = @[];

    [self applyTileMode];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    if (!self.didInitialRegion && self.mapView.bounds.size.width > 10 && self.mapView.bounds.size.height > 10) {
        self.didInitialRegion = YES;
        [self centerMapInitially];
    }
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self refreshFavoriteButton];
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(performReverseGeocode) object:nil];
    [self.geocoder cancelGeocode];
    [self.localSearch cancel];
    self.osmGeneration++;
    [self.osmTask cancel];
    self.osmTask = nil;
}

- (void)dealloc {
    [NSObject cancelPreviousPerformRequestsWithTarget:self];
    [self.geocoder cancelGeocode];
    [self.localSearch cancel];
    [self.osmTask cancel];
}

#pragma mark - UI Setup

- (void)setupMap {
    self.mapView = [[MKMapView alloc] initWithFrame:CGRectZero];
    self.mapView.translatesAutoresizingMaskIntoConstraints = NO;
    self.mapView.delegate = self;
    self.mapView.showsCompass = YES;
    self.mapView.showsScale = YES;
    self.mapView.showsUserLocation = NO; // 不申请/不显示真实定位，避免干扰
    [self.view addSubview:self.mapView];
    [NSLayoutConstraint activateConstraints:@[
        [self.mapView.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [self.mapView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.mapView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.mapView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
    ]];
    BHMarkInternalMapView(self.mapView);

    // 居中大头针（图片底部尖端对准地图中心）
    UIImageSymbolConfiguration *symCfg = [UIImageSymbolConfiguration configurationWithPointSize:38 weight:UIImageSymbolWeightBold];
    UIImage *pinImage = [UIImage systemImageNamed:@"mappin.circle.fill" withConfiguration:symCfg];
    self.pinView = [[UIImageView alloc] initWithImage:pinImage];
    self.pinView.translatesAutoresizingMaskIntoConstraints = NO;
    self.pinView.tintColor = [UIColor systemRedColor];
    self.pinView.contentMode = UIViewContentModeScaleAspectFit;
    self.pinView.layer.shadowColor = [UIColor blackColor].CGColor;
    self.pinView.layer.shadowOpacity = 0.35;
    self.pinView.layer.shadowRadius = 4.0;
    self.pinView.layer.shadowOffset = CGSizeMake(0, 2);
    self.pinView.userInteractionEnabled = NO;
    [self.view addSubview:self.pinView];
    [NSLayoutConstraint activateConstraints:@[
        [self.pinView.centerXAnchor constraintEqualToAnchor:self.mapView.centerXAnchor],
        [self.pinView.bottomAnchor constraintEqualToAnchor:self.mapView.centerYAnchor constant:4.0],
        [self.pinView.widthAnchor constraintEqualToConstant:46.0],
        [self.pinView.heightAnchor constraintEqualToConstant:46.0],
    ]];
}

- (void)setupNavigationItems {
    UIBarButtonItem *inputItem = [[UIBarButtonItem alloc] initWithTitle:@"输入坐标"
                                                                  style:UIBarButtonItemStylePlain
                                                                 target:self
                                                                 action:@selector(showCoordinateInput)];
    inputItem.accessibilityLabel = @"输入坐标或地图链接";
    UIBarButtonItem *tileItem = [[UIBarButtonItem alloc] initWithTitle:@"底图"
                                                                 style:UIBarButtonItemStylePlain
                                                                target:self
                                                                action:@selector(toggleTileSource)];
    tileItem.accessibilityLabel = @"切换底图";
    inputItem.tintColor = [UIColor systemGreenColor];
    tileItem.tintColor = [UIColor systemGreenColor];
    self.navigationItem.rightBarButtonItems = @[inputItem, tileItem];
}

- (void)setupSearchBar {
    self.searchBar = [[UISearchBar alloc] initWithFrame:CGRectZero];
    self.searchBar.translatesAutoresizingMaskIntoConstraints = NO;
    self.searchBar.delegate = self;
    self.searchBar.placeholder = @"搜索全球地名 / 地址 / 地标";
    self.searchBar.searchBarStyle = UISearchBarStyleMinimal;
    self.searchBar.returnKeyType = UIReturnKeySearch;
    self.searchBar.enablesReturnKeyAutomatically = NO;
    self.searchBar.autocorrectionType = UITextAutocorrectionTypeNo;
    self.searchBar.backgroundImage = [[UIImage alloc] init];
    self.searchBar.backgroundColor = [UIColor secondarySystemBackgroundColor];
    self.searchBar.layer.cornerRadius = 12.0;
    self.searchBar.layer.masksToBounds = YES;
    if (@available(iOS 13.0, *)) {
        self.searchBar.searchTextField.backgroundColor = [UIColor clearColor];
        self.searchBar.searchTextField.font = [UIFont systemFontOfSize:15 weight:UIFontWeightRegular];
        self.searchBar.searchTextField.textColor = [UIColor labelColor];
    }
    [self.view addSubview:self.searchBar];
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [self.searchBar.topAnchor constraintEqualToAnchor:safe.topAnchor constant:6.0],
        [self.searchBar.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:12.0],
        [self.searchBar.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-12.0],
        [self.searchBar.heightAnchor constraintEqualToConstant:48.0],
    ]];
}

- (void)setupSuggestionTable {
    self.suggestionTable = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    self.suggestionTable.translatesAutoresizingMaskIntoConstraints = NO;
    self.suggestionTable.dataSource = self;
    self.suggestionTable.delegate = self;
    self.suggestionTable.rowHeight = 56.0;
    self.suggestionTable.backgroundColor = [UIColor secondarySystemBackgroundColor];
    self.suggestionTable.layer.cornerRadius = 12.0;
    self.suggestionTable.layer.masksToBounds = YES;
    self.suggestionTable.separatorColor = [UIColor separatorColor];
    self.suggestionTable.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    self.suggestionTable.hidden = YES;
    [self.view addSubview:self.suggestionTable];
    [NSLayoutConstraint activateConstraints:@[
        [self.suggestionTable.topAnchor constraintEqualToAnchor:self.searchBar.bottomAnchor constant:6.0],
        [self.suggestionTable.leadingAnchor constraintEqualToAnchor:self.searchBar.leadingAnchor],
        [self.suggestionTable.trailingAnchor constraintEqualToAnchor:self.searchBar.trailingAnchor],
        [self.suggestionTable.bottomAnchor constraintEqualToAnchor:self.bottomCard.topAnchor constant:-8.0],
    ]];
}

- (void)setupBottomCard {
    self.bottomCard = [[UIView alloc] initWithFrame:CGRectZero];
    self.bottomCard.translatesAutoresizingMaskIntoConstraints = NO;
    self.bottomCard.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
    self.bottomCard.layer.cornerRadius = 20.0;
    self.bottomCard.layer.maskedCorners = kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner;
    self.bottomCard.layer.masksToBounds = YES;
    [self.view addSubview:self.bottomCard];

    self.nameLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.nameLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.nameLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightBold];
    self.nameLabel.textColor = [UIColor labelColor];
    self.nameLabel.numberOfLines = 1;
    self.nameLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    self.nameLabel.text = @"拖动地图或搜索地点";
    [self.bottomCard addSubview:self.nameLabel];

    self.detailLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.detailLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.detailLabel.font = [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightRegular];
    self.detailLabel.textColor = [UIColor secondaryLabelColor];
    self.detailLabel.numberOfLines = 2;
    self.detailLabel.text = @"WGS-84  --, --";
    [self.bottomCard addSubview:self.detailLabel];

    self.applyButton = BHMakePickerButton(@"应用此位置", [UIColor colorWithRed:0.03 green:0.72 blue:0.36 alpha:1.0], [UIColor whiteColor]);
    [self.applyButton addTarget:self action:@selector(applyTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.bottomCard addSubview:self.applyButton];

    self.favoriteButton = BHMakePickerButton(@"收藏", [UIColor secondarySystemFillColor], [UIColor systemGreenColor]);
    [self.favoriteButton addTarget:self action:@selector(favoriteTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.bottomCard addSubview:self.favoriteButton];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [self.bottomCard.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.bottomCard.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.bottomCard.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [self.bottomCard.topAnchor constraintEqualToAnchor:self.nameLabel.topAnchor constant:-14.0],

        [self.nameLabel.leadingAnchor constraintEqualToAnchor:self.bottomCard.leadingAnchor constant:16.0],
        [self.nameLabel.trailingAnchor constraintLessThanOrEqualToAnchor:self.bottomCard.trailingAnchor constant:-16.0],

        [self.detailLabel.topAnchor constraintEqualToAnchor:self.nameLabel.bottomAnchor constant:3.0],
        [self.detailLabel.leadingAnchor constraintEqualToAnchor:self.nameLabel.leadingAnchor],
        [self.detailLabel.trailingAnchor constraintLessThanOrEqualToAnchor:self.bottomCard.trailingAnchor constant:-16.0],

        [self.applyButton.topAnchor constraintEqualToAnchor:self.detailLabel.bottomAnchor constant:12.0],
        [self.applyButton.leadingAnchor constraintEqualToAnchor:self.bottomCard.leadingAnchor constant:16.0],
        [self.applyButton.heightAnchor constraintEqualToConstant:46.0],
        [self.applyButton.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-10.0],

        [self.favoriteButton.leadingAnchor constraintEqualToAnchor:self.applyButton.trailingAnchor constant:10.0],
        [self.favoriteButton.trailingAnchor constraintEqualToAnchor:self.bottomCard.trailingAnchor constant:-16.0],
        [self.favoriteButton.centerYAnchor constraintEqualToAnchor:self.applyButton.centerYAnchor],
        [self.favoriteButton.heightAnchor constraintEqualToAnchor:self.applyButton.heightAnchor],
        [self.favoriteButton.widthAnchor constraintEqualToConstant:96.0],
    ]];
}

- (void)setupAttributionLabel {
    self.attributionLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.attributionLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.attributionLabel.font = [UIFont systemFontOfSize:10 weight:UIFontWeightRegular];
    self.attributionLabel.textColor = [UIColor darkGrayColor];
    self.attributionLabel.backgroundColor = [[UIColor whiteColor] colorWithAlphaComponent:0.75];
    self.attributionLabel.textAlignment = NSTextAlignmentRight;
    self.attributionLabel.layer.cornerRadius = 4.0;
    self.attributionLabel.layer.masksToBounds = YES;
    self.attributionLabel.hidden = YES;
    [self.view addSubview:self.attributionLabel];
    [NSLayoutConstraint activateConstraints:@[
        [self.attributionLabel.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-8.0],
        [self.attributionLabel.bottomAnchor constraintEqualToAnchor:self.bottomCard.topAnchor constant:-4.0],
    ]];
}

#pragma mark - Display <-> Canonical WGS-84 conversion

/// Apple MapKit 原生底图在国内大陆区域使用高德 GCJ-02 坐标系；OSM / Esri 瓦片为全球纯 WGS-84。
- (BOOL)isMapUsingAppleNativeMainlandGCJ02 {
    return [BHPluginConfig sharedConfig].mapTileMode == 0;
}

- (CLLocationCoordinate2D)displayCoordinateFromWGS84:(CLLocationCoordinate2D)wgs {
    if (!BHIsValidCoordinate(wgs.latitude, wgs.longitude)) return wgs;
    if ([self isMapUsingAppleNativeMainlandGCJ02] && BHIsInMainlandChina(wgs.latitude, wgs.longitude)) {
        return BHWGS84ToGCJ02(wgs);
    }
    return wgs;
}

- (CLLocationCoordinate2D)wgs84CoordinateFromDisplay:(CLLocationCoordinate2D)disp {
    if (!BHIsValidCoordinate(disp.latitude, disp.longitude)) return disp;
    if ([self isMapUsingAppleNativeMainlandGCJ02] && BHIsInMainlandChina(disp.latitude, disp.longitude)) {
        return BHGCJ02ToWGS84(disp);
    }
    return disp;
}

#pragma mark - Initial state

- (void)centerMapInitially {
    BHPluginConfig *config = [BHPluginConfig sharedConfig];
    CLLocationCoordinate2D wgsCenter;
    MKCoordinateSpan span;
    if (config.fakeLocationConfigured && BHIsValidCoordinate(config.fakeLatitude, config.fakeLongitude)) {
        wgsCenter = CLLocationCoordinate2DMake(config.fakeLatitude, config.fakeLongitude);
        span = MKCoordinateSpanMake(0.012, 0.012);
    } else {
        wgsCenter = CLLocationCoordinate2DMake(39.9042, 116.4074);
        span = MKCoordinateSpanMake(18.0, 24.0);
    }
    CLLocationCoordinate2D displayCenter = [self displayCoordinateFromWGS84:wgsCenter];
    [self.mapView setRegion:MKCoordinateRegionMake(displayCenter, span) animated:NO];
    [self updateCoordinateDisplay];
    [self refreshFavoriteButton];
    self.completer.region = [self searchRegion];
}

- (MKCoordinateRegion)searchRegion {
    MKCoordinateRegion region = self.mapView.region;
    if (!isfinite(region.span.latitudeDelta) || region.span.latitudeDelta <= 0) {
        region = MKCoordinateRegionMake(CLLocationCoordinate2DMake(20.0, 0.0), MKCoordinateSpanMake(60.0, 120.0));
    }
    if (region.span.latitudeDelta < 0.4) region.span.latitudeDelta = 0.4;
    if (region.span.longitudeDelta < 0.4) region.span.longitudeDelta = 0.4;
    if (region.span.latitudeDelta > 130.0) region.span.latitudeDelta = 130.0;
    if (region.span.longitudeDelta > 350.0) region.span.longitudeDelta = 350.0;
    return region;
}

#pragma mark - Coordinate display / reverse geocode

- (void)updateNameLabel {
    NSString *name = self.resolvedName.length > 0 ? self.resolvedName : @"拖动地图选择位置";
    self.nameLabel.text = name;
}

- (void)updateCoordinateDisplay {
    CLLocationCoordinate2D rawCenter = self.mapView.centerCoordinate;
    if (!BHIsValidCoordinate(rawCenter.latitude, rawCenter.longitude)) return;
    CLLocationCoordinate2D c = [self wgs84CoordinateFromDisplay:rawCenter];
    self.currentCoordinate = c;
    BOOL mainland = BHIsInMainlandChina(c.latitude, c.longitude);
    self.detailLabel.text = [NSString stringWithFormat:@"WGS-84  %.6f, %.6f\n%@",
                             c.latitude, c.longitude,
                             mainland ? @"中国大陆 · GCJ-02 纠偏" : @"海外/港澳台 · 零偏移"];
    [self updateNameLabel];
}

- (void)scheduleReverseGeocode {
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(performReverseGeocode) object:nil];
    [self performSelector:@selector(performReverseGeocode) withObject:nil afterDelay:0.4];
}

- (void)performReverseGeocode {
    CLLocationCoordinate2D requestedCoord = self.currentCoordinate;
    if (!BHIsValidCoordinate(requestedCoord.latitude, requestedCoord.longitude)) return;
    [self.geocoder cancelGeocode];
    self.geocodeGeneration++;
    NSUInteger gen = self.geocodeGeneration;
    CLLocation *loc = [[CLLocation alloc] initWithLatitude:requestedCoord.latitude longitude:requestedCoord.longitude];
    __weak typeof(self) weakSelf = self;
    [self.geocoder reverseGeocodeLocation:loc preferredLocale:nil completionHandler:^(NSArray<CLPlacemark *> *placemarks, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            BHMapPickerViewController *strongSelf = weakSelf;
            if (!strongSelf || strongSelf.geocodeGeneration != gen) return;
            if (error || placemarks.count == 0) return;
            // 仅比对发起请求时的地图中心与当前中心是否已大幅拖走（不比对 p.location，避免国内 GCJ-02 偏移或郊区地标被误丢弃）
            if (BHDistanceMeters(requestedCoord, strongSelf.currentCoordinate) > 80.0) return;
            CLPlacemark *p = placemarks.firstObject;
            NSString *name = BHLocalizedNameFromPlacemark(p);
            if (name.length > 0) {
                strongSelf.resolvedName = name;
                [strongSelf updateNameLabel];
            }
        });
    }];
}

#pragma mark - MKMapViewDelegate

- (void)mapViewDidChangeVisibleRegion:(MKMapView *)mapView {
    [self updateCoordinateDisplay];
}

- (void)mapView:(MKMapView *)mapView regionDidChangeAnimated:(BOOL)animated {
    [self updateCoordinateDisplay];
    [self refreshFavoriteButton];
    if (self.skipNextReverseGeocode) {
        self.skipNextReverseGeocode = NO;
    } else {
        [self scheduleReverseGeocode];
    }
    self.completer.region = [self searchRegion];
}

- (MKOverlayRenderer *)mapView:(MKMapView *)mapView rendererForOverlay:(id<MKOverlay>)overlay {
    if ([overlay isKindOfClass:[MKTileOverlay class]]) {
        return [[MKTileOverlayRenderer alloc] initWithTileOverlay:(MKTileOverlay *)overlay];
    }
    return [[MKOverlayRenderer alloc] initWithOverlay:overlay];
}

#pragma mark - Tile source

- (void)applyTileMode {
    BHPluginConfig *config = [BHPluginConfig sharedConfig];
    if (self.tileOverlay) {
        [self.mapView removeOverlay:self.tileOverlay];
        self.tileOverlay = nil;
    }
    if (config.mapTileMode == 1) {
        BOOL esri = (config.mapTileProvider == 1);
        NSString *template = esri
            ? @"https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}"
            : @"https://tile.openstreetmap.org/{z}/{x}/{y}.png";
        MKTileOverlay *overlay = [[MKTileOverlay alloc] initWithURLTemplate:template];
        overlay.canReplaceMapContent = YES;
        overlay.maximumZ = 19;
        overlay.minimumZ = 0;
        self.tileOverlay = overlay;
        [self.mapView addOverlay:overlay level:MKOverlayLevelAboveLabels];
        self.attributionLabel.text = esri ? @" © Esri, Maxar, Earthstar Geographics "
                                          : @" © OpenStreetMap contributors ";
        self.attributionLabel.hidden = NO;
    } else {
        self.attributionLabel.hidden = YES;
    }
}

- (void)toggleTileSource {
    BHPluginConfig *config = [BHPluginConfig sharedConfig];
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"切换底图"
                                                                   message:@"Apple 原生底图在国内自动走 GCJ-02 管线；OSM / Esri 为全球纯 WGS-84 瓦片。"
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) weakSelf = self;
    void (^switchTileKeepingPoint)(NSInteger, NSInteger) = ^(NSInteger mode, NSInteger provider) {
        BHMapPickerViewController *strongSelf = weakSelf;
        if (!strongSelf) return;
        // 切换底图前保存当前标准 WGS-84 坐标，切换后按新底图坐标系重新居中，防止视觉大头针漂移 500 m
        CLLocationCoordinate2D savedWGS = strongSelf.currentCoordinate;
        config.mapTileMode = mode;
        config.mapTileProvider = provider;
        [config saveConfig];
        [strongSelf applyTileMode];
        if (BHIsValidCoordinate(savedWGS.latitude, savedWGS.longitude)) {
            CLLocationCoordinate2D newDisp = [strongSelf displayCoordinateFromWGS84:savedWGS];
            strongSelf.skipNextReverseGeocode = YES;
            [strongSelf.mapView setCenterCoordinate:newDisp animated:NO];
            [strongSelf updateCoordinateDisplay];
        }
    };
    UIAlertAction *apple = [UIAlertAction actionWithTitle:(config.mapTileMode == 0 ? @"✓ Apple MapKit 原生" : @"Apple MapKit 原生") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        switchTileKeepingPoint(0, config.mapTileProvider);
    }];
    NSString *osmTitle = (config.mapTileMode == 1 && config.mapTileProvider == 0) ? @"✓ OSM 标准地图瓦片（纯 WGS-84）" : @"OSM 标准地图瓦片（纯 WGS-84）";
    NSString *esriTitle = (config.mapTileMode == 1 && config.mapTileProvider == 1) ? @"✓ Esri 世界影像（纯 WGS-84）" : @"Esri 世界影像（纯 WGS-84）";
    UIAlertAction *osm = [UIAlertAction actionWithTitle:osmTitle style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        switchTileKeepingPoint(1, 0);
    }];
    UIAlertAction *esri = [UIAlertAction actionWithTitle:esriTitle style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        switchTileKeepingPoint(1, 1);
    }];
    UIAlertAction *cancel = [UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil];
    [sheet addAction:apple];
    [sheet addAction:osm];
    [sheet addAction:esri];
    [sheet addAction:cancel];
    if (sheet.popoverPresentationController) {
        sheet.popoverPresentationController.barButtonItem = self.navigationItem.rightBarButtonItems.lastObject;
    }
    [self presentViewController:sheet animated:YES completion:nil];
}

#pragma mark - Coordinate input

- (void)showCoordinateInput {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"输入坐标或地图链接"
                                                                   message:@"坐标格式：纬度, 经度（例 39.9042, 116.4074）。\n地图链接会按来源自动识别坐标系（高德/腾讯 GCJ-02、百度 BD-09、Apple/Google WGS-84）；手动坐标请点选下方对应坐标系。"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"纬度, 经度 或 粘贴地图链接";
        tf.autocapitalizationType = UITextAutocapitalizationTypeNone;
        tf.autocorrectionType = UITextAutocorrectionTypeNo;
        tf.keyboardType = UIKeyboardTypeDefault;
        tf.clearButtonMode = UITextFieldViewModeWhileEditing;
    }];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"WGS-84" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [weakSelf handleCoordinateInputText:alert.textFields.firstObject.text system:BHCoordinateSystemWGS84];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"GCJ-02" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [weakSelf handleCoordinateInputText:alert.textFields.firstObject.text system:BHCoordinateSystemGCJ02];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"BD-09" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [weakSelf handleCoordinateInputText:alert.textFields.firstObject.text system:BHCoordinateSystemBD09];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)handleCoordinateInputText:(NSString *)text system:(BHCoordinateSystem)system {
    CLLocationCoordinate2D coord = kCLLocationCoordinate2DInvalid;
    NSString *desc = nil;
    NSString *err = nil;
    if (!BHParseCoordinateInput(text, system, &coord, &desc, &err)) {
        [self presentSimpleAlertWithTitle:@"无法解析坐标" message:(err ?: @"请检查输入格式")];
        return;
    }
    self.resolvedName = desc.length > 0 ? desc : @"已解析坐标";
    [self selectCoordinate:coord name:nil];
}

- (void)presentSimpleAlertWithTitle:(NSString *)title message:(NSString *)message {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

#pragma mark - Search (Apple MapKit)

- (void)hideSuggestions {
    self.suggestionTable.hidden = YES;
    [self.view endEditing:YES];
    self.searchBar.showsCancelButton = NO;
}

- (void)showSuggestions {
    self.suggestionTable.hidden = NO;
    [self.view bringSubviewToFront:self.suggestionTable];
    [self.suggestionTable reloadData];
}

- (void)dismissSearchResults {
    self.osmGeneration++;
    [self.osmTask cancel];
    self.osmTask = nil;
    self.osmLoading = NO;
    [self.localSearch cancel];
    self.localSearch = nil;
    self.searchMode = BHMapSearchModeNone;
    self.completions = @[];
    self.mapItems = @[];
    self.osmResults = @[];
    self.osmError = nil;
    self.currentQuery = @"";
    if (self.searchBar.text.length > 0) self.searchBar.text = @"";
    self.suggestionTable.hidden = YES;
    [self.view endEditing:YES];
    self.searchBar.showsCancelButton = NO;
    [self.suggestionTable reloadData];
}

- (void)searchBarTextDidBeginEditing:(UISearchBar *)searchBar {
    searchBar.showsCancelButton = YES;
}

- (void)searchBarCancelButtonClicked:(UISearchBar *)searchBar {
    [self dismissSearchResults];
}

- (void)searchBar:(UISearchBar *)searchBar textDidChange:(NSString *)searchText {
    NSString *q = [searchText stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    self.currentQuery = q;
    self.osmGeneration++;
    [self.osmTask cancel];
    self.osmTask = nil;
    self.osmLoading = NO;
    self.osmError = nil;
    self.mapItems = @[];
    self.osmResults = @[];
    self.completions = @[];

    if (q.length < 2) {
        self.searchMode = BHMapSearchModeNone;
        self.suggestionTable.hidden = YES;
        [self.suggestionTable reloadData];
        return;
    }
    self.searchMode = BHMapSearchModeCompletions;
    self.completer.region = [self searchRegion];
    self.completer.queryFragment = q;
    [self showSuggestions];
}

- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar {
    NSString *q = [searchBar.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (q.length == 0) return;
    [searchBar resignFirstResponder];
    [self runLocalSearchWithQuery:q region:[self searchRegion]];
}

- (void)runLocalSearchWithQuery:(NSString *)query region:(MKCoordinateRegion)region {
    self.currentQuery = query;
    self.osmError = nil;
    self.osmResults = @[];
    [self.localSearch cancel];
    MKLocalSearchRequest *request = [[MKLocalSearchRequest alloc] init];
    request.naturalLanguageQuery = query;
    request.region = region;
    if (@available(iOS 13.0, *)) {
        request.resultTypes = MKLocalSearchResultTypeAddress | MKLocalSearchResultTypePointOfInterest;
    }
    MKLocalSearch *search = [[MKLocalSearch alloc] initWithRequest:request];
    self.localSearch = search;
    [self showSuggestions];
    __weak typeof(self) weakSelf = self;
    [search startWithCompletionHandler:^(MKLocalSearchResponse *response, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            BHMapPickerViewController *strongSelf = weakSelf;
            if (!strongSelf) return;
            if (strongSelf.localSearch != search) return; // 已被新的搜索取代
            strongSelf.localSearch = nil;
            if (error || response.mapItems.count == 0) {
                strongSelf.mapItems = @[];
                strongSelf.searchMode = BHMapSearchModeMapItems;
                strongSelf.osmError = [NSString stringWithFormat:@"Apple 地图未找到结果%@。请按回车重试，或点击下方使用 OpenStreetMap 兜底搜索。",
                                       error.localizedDescription.length > 0 ? [NSString stringWithFormat:@"（%@）", error.localizedDescription] : @""];
                [strongSelf showSuggestions];
                return;
            }
            NSMutableArray<MKMapItem *> *items = [NSMutableArray array];
            for (MKMapItem *item in response.mapItems) {
                [items addObject:item];
                if (items.count >= 12) break;
            }
            strongSelf.mapItems = items;
            strongSelf.searchMode = BHMapSearchModeMapItems;
            [strongSelf showSuggestions];
        });
    }];
}

- (void)completerDidUpdateResults:(MKLocalSearchCompleter *)completer {
    NSArray<MKLocalSearchCompletion *> *results = completer.results;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (completer != self.completer) return;
        if (self.searchMode != BHMapSearchModeCompletions) return;
        NSArray<MKLocalSearchCompletion *> *trimmed = results ?: @[];
        if (trimmed.count > 12) trimmed = [trimmed subarrayWithRange:NSMakeRange(0, 12)];
        self.completions = trimmed;
        [self.suggestionTable reloadData];
    });
}

- (void)completer:(MKLocalSearchCompleter *)completer didFailWithError:(NSError *)error {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (completer != self.completer) return;
        if (self.searchMode != BHMapSearchModeCompletions) return;
        self.completions = @[];
        [self.suggestionTable reloadData];
    });
}

#pragma mark - Search (OpenStreetMap Nominatim, 仅用户主动点击)

- (void)runNominatimSearch {
    NSString *q = [self.currentQuery stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (q.length == 0) return;
    self.osmGeneration++;
    NSUInteger generation = self.osmGeneration;
    [self.osmTask cancel];
    self.osmTask = nil;
    self.osmLoading = YES;
    self.osmError = nil;
    self.osmResults = @[];
    self.searchMode = BHMapSearchModeOSM;
    [self showSuggestions];

    NSString *lang = [NSLocale preferredLanguages].firstObject ?: @"zh-CN";
    NSURLComponents *components = [NSURLComponents componentsWithString:@"https://nominatim.openstreetmap.org/search"];
    components.queryItems = @[
        [NSURLQueryItem queryItemWithName:@"format" value:@"jsonv2"],
        [NSURLQueryItem queryItemWithName:@"limit" value:@"10"],
        [NSURLQueryItem queryItemWithName:@"addressdetails" value:@"1"],
        [NSURLQueryItem queryItemWithName:@"accept-language" value:lang],
        [NSURLQueryItem queryItemWithName:@"q" value:q],
    ];
    if (!components.URL) {
        self.osmLoading = NO;
        self.osmError = @"无法构造 OpenStreetMap 搜索请求";
        [self.suggestionTable reloadData];
        return;
    }
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:components.URL];
    request.timeoutInterval = 15.0;
    request.HTTPMethod = @"GET";
    // 合规 User-Agent：明确标识应用与用途；仅在用户主动点击后发起单次请求，不做任何后台/自动网络外联
    [request setValue:@"BHWeChatPlugin/1.4.0 (iOS location picker; https://github.com/bohu6888/BHWeChatPlugin)" forHTTPHeaderField:@"User-Agent"];
    [request setValue:@"application/json" forHTTPHeaderField:@"Accept"];

    __weak typeof(self) weakSelf = self;
    NSURLSessionDataTask *task = [[NSURLSession sharedSession] dataTaskWithRequest:request
        completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSArray<NSDictionary *> *parsed = @[];
        NSString *failure = nil;
        if (error) {
            failure = [NSString stringWithFormat:@"OpenStreetMap 搜索失败：%@", error.localizedDescription];
        } else {
            NSInteger status = [response isKindOfClass:[NSHTTPURLResponse class]] ? ((NSHTTPURLResponse *)response).statusCode : 0;
            if (status < 200 || status >= 300 || data.length == 0) {
                failure = [NSString stringWithFormat:@"OpenStreetMap 搜索失败（HTTP %ld）", (long)status];
            } else {
                id json = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
                if (![json isKindOfClass:[NSArray class]]) {
                    failure = @"OpenStreetMap 返回了无法解析的数据";
                } else {
                    NSMutableArray<NSDictionary *> *results = [NSMutableArray array];
                    for (id item in (NSArray *)json) {
                        if (![item isKindOfClass:[NSDictionary class]]) continue;
                        NSDictionary *d = (NSDictionary *)item;
                        NSString *latS = [d[@"lat"] isKindOfClass:[NSString class]] ? d[@"lat"] : nil;
                        NSString *lonS = [d[@"lon"] isKindOfClass:[NSString class]] ? d[@"lon"] : nil;
                        if (!latS || !lonS) continue;
                        double lat = latS.doubleValue, lon = lonS.doubleValue;
                        if (!BHIsValidCoordinate(lat, lon)) continue;
                        NSString *name = [d[@"display_name"] isKindOfClass:[NSString class]] ? d[@"display_name"] : @"未命名地点";
                        [results addObject:@{ @"name": name, @"latitude": @(lat), @"longitude": @(lon) }];
                        if (results.count >= 10) break;
                    }
                    parsed = results;
                    if (results.count == 0) failure = @"OpenStreetMap 未找到匹配地点";
                }
            }
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            BHMapPickerViewController *strongSelf = weakSelf;
            if (!strongSelf) return;
            if (strongSelf.osmGeneration != generation) return; // 已被新请求/取消取代
            strongSelf.osmTask = nil;
            strongSelf.osmLoading = NO;
            strongSelf.osmResults = parsed;
            strongSelf.osmError = failure;
            [strongSelf.suggestionTable reloadData];
        });
    }];
    self.osmTask = task;
    [task resume];
}

#pragma mark - Suggestion table

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 2;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (section == 0) {
        switch (self.searchMode) {
            case BHMapSearchModeCompletions: return self.completions.count;
            case BHMapSearchModeMapItems:    return self.mapItems.count;
            case BHMapSearchModeOSM:         return self.osmResults.count;
            default: return 0;
        }
    }
    return self.currentQuery.length > 0 ? 1 : 0;
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 1) return self.osmError;
    return nil;
}

- (UITableViewCell *)subtitleCellWithTitle:(NSString *)title subtitle:(NSString *)subtitle accent:(BOOL)accent {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    cell.backgroundColor = [UIColor secondarySystemBackgroundColor];
    cell.textLabel.text = title;
    cell.textLabel.font = [UIFont systemFontOfSize:15 weight:accent ? UIFontWeightSemibold : UIFontWeightMedium];
    cell.textLabel.textColor = accent ? [UIColor systemBlueColor] : [UIColor labelColor];
    cell.textLabel.numberOfLines = 1;
    cell.textLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    cell.detailTextLabel.text = subtitle;
    cell.detailTextLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightRegular];
    cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];
    cell.detailTextLabel.numberOfLines = 1;
    cell.detailTextLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    return cell;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section == 1) {
        if (self.osmLoading) {
            return [self subtitleCellWithTitle:@"正在通过 OpenStreetMap（Nominatim）搜索…" subtitle:@"仅在你主动点击后发起单次网络请求" accent:NO];
        }
        NSString *title = [NSString stringWithFormat:@"使用 OpenStreetMap（Nominatim）搜索“%@”", self.currentQuery];
        return [self subtitleCellWithTitle:title subtitle:@"全球兜底搜索 · 仅在点击后请求一次" accent:YES];
    }
    if (self.searchMode == BHMapSearchModeCompletions) {
        if (indexPath.row >= (NSInteger)self.completions.count) return [self subtitleCellWithTitle:@"" subtitle:nil accent:NO];
        MKLocalSearchCompletion *completion = self.completions[indexPath.row];
        return [self subtitleCellWithTitle:completion.title subtitle:completion.subtitle accent:NO];
    }
    if (self.searchMode == BHMapSearchModeMapItems) {
        if (indexPath.row >= (NSInteger)self.mapItems.count) return [self subtitleCellWithTitle:@"" subtitle:nil accent:NO];
        MKMapItem *item = self.mapItems[indexPath.row];
        CLPlacemark *pm = item.placemark;
        NSMutableArray<NSString *> *parts = [NSMutableArray array];
        if (pm.locality.length > 0) [parts addObject:pm.locality];
        else if (pm.administrativeArea.length > 0) [parts addObject:pm.administrativeArea];
        if (pm.country.length > 0) [parts addObject:pm.country];
        CLLocationCoordinate2D pc = pm.location ? pm.location.coordinate : kCLLocationCoordinate2DInvalid;
        NSString *subtitle = parts.count > 0 ? [parts componentsJoinedByString:@", "]
            : [NSString stringWithFormat:@"%.5f, %.5f", pc.latitude, pc.longitude];
        return [self subtitleCellWithTitle:(item.name.length > 0 ? item.name : @"未命名地点") subtitle:subtitle accent:NO];
    }
    if (self.searchMode == BHMapSearchModeOSM) {
        if (indexPath.row >= (NSInteger)self.osmResults.count) return [self subtitleCellWithTitle:@"" subtitle:nil accent:NO];
        NSDictionary *d = self.osmResults[indexPath.row];
        NSString *name = [d[@"name"] isKindOfClass:[NSString class]] ? d[@"name"] : @"未命名地点";
        NSNumber *lat = d[@"latitude"], *lng = d[@"longitude"];
        NSString *subtitle = [NSString stringWithFormat:@"WGS-84  %.5f, %.5f", lat.doubleValue, lng.doubleValue];
        return [self subtitleCellWithTitle:name subtitle:subtitle accent:NO];
    }
    return [self subtitleCellWithTitle:@"" subtitle:nil accent:NO];
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    BHPluginConfig *config = [BHPluginConfig sharedConfig];
    if (indexPath.section == 1) {
        if (self.osmLoading) return;
        [self runNominatimSearch];
        return;
    }
    if (self.searchMode == BHMapSearchModeCompletions) {
        if (indexPath.row >= (NSInteger)self.completions.count) return;
        MKLocalSearchCompletion *completion = self.completions[indexPath.row];
        NSMutableString *q = [NSMutableString stringWithString:completion.title ?: @""];
        if (completion.subtitle.length > 0) [q appendFormat:@" %@", completion.subtitle];
        [self.view endEditing:YES];
        [self runLocalSearchWithQuery:q region:[self searchRegion]];
        return;
    }
    if (self.searchMode == BHMapSearchModeMapItems) {
        if (indexPath.row >= (NSInteger)self.mapItems.count) return;
        MKMapItem *item = self.mapItems[indexPath.row];
        // Apple MKLocalSearch 在中国大陆返回 GCJ-02（高德数据），港澳台与海外为 WGS-84；先归一化为标准 WGS-84
        CLLocationCoordinate2D raw = item.placemark.coordinate;
        CLLocationCoordinate2D wgs = BHIsInMainlandChina(raw.latitude, raw.longitude) ? BHGCJ02ToWGS84(raw) : raw;
        [self selectCoordinate:wgs name:item.name];
        return;
    }
    if (self.searchMode == BHMapSearchModeOSM) {
        if (indexPath.row >= (NSInteger)self.osmResults.count) return;
        NSDictionary *d = self.osmResults[indexPath.row];
        NSNumber *lat = d[@"latitude"], *lng = d[@"longitude"];
        if (!lat || !lng) return;
        NSString *name = [d[@"name"] isKindOfClass:[NSString class]] ? d[@"name"] : nil;
        if (name.length > 90) name = [name substringToIndex:90];
        [self selectCoordinate:CLLocationCoordinate2DMake(lat.doubleValue, lng.doubleValue) name:name];
        return;
    }
    (void)config;
}

- (void)selectCoordinate:(CLLocationCoordinate2D)coord name:(NSString *)name {
    // coord 约定为标准 WGS-84
    if (!BHIsValidCoordinate(coord.latitude, coord.longitude)) return;
    [self dismissSearchResults];
    BOOL hasExplicitName = NO;
    if (name.length > 0) {
        NSString *trimmed = [name stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (trimmed.length > 0) {
            self.resolvedName = trimmed.length > 90 ? [trimmed substringToIndex:90] : trimmed;
            hasExplicitName = YES;
        }
    }
    self.skipNextReverseGeocode = hasExplicitName;
    CLLocationCoordinate2D displayCoord = [self displayCoordinateFromWGS84:coord];
    MKCoordinateRegion region = MKCoordinateRegionMake(displayCoord, MKCoordinateSpanMake(0.01, 0.01));
    [self.mapView setRegion:region animated:YES];
    self.currentCoordinate = coord;
    [self updateCoordinateDisplay];
    if (!hasExplicitName) {
        [self scheduleReverseGeocode];
    }
}

#pragma mark - Apply / Favorite

- (void)refreshFavoriteButton {
    if (!BHIsValidCoordinate(self.currentCoordinate.latitude, self.currentCoordinate.longitude)) return;
    BHPluginConfig *config = [BHPluginConfig sharedConfig];
    BOOL saved = [config isLocationSavedNearLatitude:self.currentCoordinate.latitude longitude:self.currentCoordinate.longitude];
    [self.favoriteButton setTitle:(saved ? @"已收藏" : @"收藏") forState:UIControlStateNormal];
}

- (void)applyTapped {
    BHPluginConfig *config = [BHPluginConfig sharedConfig];
    CLLocationCoordinate2D coord = [self wgs84CoordinateFromDisplay:self.mapView.centerCoordinate];
    if (!BHIsValidCoordinate(coord.latitude, coord.longitude)) return;
    NSString *name = self.resolvedName;
    if (name.length == 0 || [name isEqualToString:@"拖动地图或搜索地点"] ||
        [name isEqualToString:@"拖动地图选择位置"] || [name isEqualToString:@"未知地点"]) {
        name = [NSString stringWithFormat:@"%.4f, %.4f", coord.latitude, coord.longitude];
    }
    double altitude = config.fakeAltitude;
    double distance = 0.0;
    if (BHShouldWarnForLargeJump(coord.latitude, coord.longitude, &distance)) {
        NSString *msg = [NSString stringWithFormat:@"“%@” 与上一次应用的位置相距 %.2f km（超过 15 km）。\n跨度过大可能触发位置风控，确定仍要切换吗？",
                         name, distance / 1000.0];
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"跨距瞬移提醒"
                                                                       message:msg
                                                                preferredStyle:UIAlertControllerStyleAlert];
        __weak typeof(self) weakSelf = self;
        [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        [alert addAction:[UIAlertAction actionWithTitle:@"仍然应用" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
            [weakSelf commitApplyLatitude:coord.latitude longitude:coord.longitude altitude:altitude name:name];
        }]];
        [self presentViewController:alert animated:YES completion:nil];
        return;
    }
    [self commitApplyLatitude:coord.latitude longitude:coord.longitude altitude:altitude name:name];
}

- (void)commitApplyLatitude:(double)lat longitude:(double)lng altitude:(double)altitude name:(NSString *)name {
    BHApplyFakeLocation(lat, lng, altitude, name);
    BHPluginConfig *config = [BHPluginConfig sharedConfig];
    [self refreshFavoriteButton];
    NSString *title = config.enableFakeLocation ? @"已应用此位置" : @"已保存目标位置";
    NSString *msg = config.enableFakeLocation
        ? [NSString stringWithFormat:@"虚拟定位已生效：%@", name]
        : [NSString stringWithFormat:@"“%@” 已保存。请返回上一页打开“开启虚拟定位”总开关后生效。", name];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                                                                   message:msg
                                                            preferredStyle:UIAlertControllerStyleAlert];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [weakSelf.navigationController popViewControllerAnimated:YES];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)favoriteTapped {
    CLLocationCoordinate2D coord = [self wgs84CoordinateFromDisplay:self.mapView.centerCoordinate];
    if (!BHIsValidCoordinate(coord.latitude, coord.longitude)) return;
    BHPluginConfig *config = [BHPluginConfig sharedConfig];
    NSString *name = self.resolvedName.length > 0 ? self.resolvedName : [NSString stringWithFormat:@"%.4f, %.4f", coord.latitude, coord.longitude];
    NSInteger result = [config addSavedLocationWithName:name
                                               latitude:coord.latitude
                                              longitude:coord.longitude
                                               altitude:config.fakeAltitude];
    if (result == 0) {
        [self refreshFavoriteButton];
        [self presentSimpleAlertWithTitle:@"已收藏" message:[NSString stringWithFormat:@"“%@” 已加入常用地点收藏夹。", name]];
    } else if (result == 1) {
        [self refreshFavoriteButton];
        [self presentSimpleAlertWithTitle:@"已收藏过" message:@"该地点附近 30 m 内已有收藏，无需重复添加。"];
    } else {
        [self presentSimpleAlertWithTitle:@"收藏夹已满" message:@"最多可收藏 50 个常用地点，请先在虚拟定位设置页左滑删除部分收藏。"];
    }
}

@end
