// BHLocationTests.m - 虚拟定位核心单测（macOS 本机 `make test` 运行，也可在 GitHub Actions macos-15 上跑）
// 覆盖：大陆/港澳台/海外判定、WGS84<->GCJ02 往返 < 0.1 m、BD09、日期变更线/高纬位移、坐标/链接解析、
//       BHLocationEngine 三种模式连续 1000 步（越界/NaN/精度/来源标记/时间间隔与步长非固定周期）。

#import <Foundation/Foundation.h>
#import <CoreLocation/CoreLocation.h>
#import <MapKit/MapKit.h>
#import <QuartzCore/QuartzCore.h>
#import <math.h>
#include <stdio.h>
#import "BHCoordTransform.h"
#import "BHLocationEngine.h"

static int gChecks = 0;
static int gFailures = 0;

#define CHECK(cond, fmt, ...) do { \
    gChecks++; \
    if (cond) { \
        printf("  [PASS] " fmt "\n", ##__VA_ARGS__); \
    } else { \
        gFailures++; \
        printf("  [FAIL] " fmt "  // %s:%d\n", ##__VA_ARGS__, __FILE__, __LINE__); \
    } \
} while (0)

static CLLocationCoordinate2D BHC(double lat, double lng) {
    return CLLocationCoordinate2DMake(lat, lng);
}

static double BHNear(CLLocationCoordinate2D a, CLLocationCoordinate2D b) {
    return BHDistanceMeters(a, b);
}

// ============================================================
// 1. 中国大陆城市：判定 + 往返精度
// ============================================================
static void testMainlandCities(void) {
    printf("\n== 中国大陆城市：BHIsInMainlandChina == YES 且 WGS84 -> GCJ02 -> WGS84 往返 < 0.1 m ==\n");
    struct { const char *name; double lat, lng; } cities[] = {
        {"Beijing",         39.9042, 116.4074},
        {"Shanghai",        31.2304, 121.4737},
        {"Shenzhen",        22.5431, 114.0579},
        {"Shenzhen Luohu",  22.5320, 114.1135},
        {"Shenzhen Shekou", 22.4820, 113.9170},
        {"Zhuhai Gongbei",  22.2280, 113.5520},
        {"Zhuhai Hengqin",  22.1470, 113.5200},
        {"Chengdu",         30.5728, 104.0668},
        {"Lhasa",           29.6520,  91.1721},
        {"Guangzhou",       23.1291, 113.2644},
        {"Urumqi",          43.8256,  87.6168},
        {"Haikou",          20.0440, 110.1999},
        {"Sanya",           18.2528, 109.5119},
        {"Weihai",          37.5131, 122.1204},
        {"Xiamen",          24.4458, 118.0670},
    };
    for (size_t i = 0; i < sizeof(cities) / sizeof(cities[0]); i++) {
        CLLocationCoordinate2D w = BHC(cities[i].lat, cities[i].lng);
        char label[160];
        snprintf(label, sizeof(label), "%s in mainland", cities[i].name);
        CHECK(BHIsInMainlandChina(w.latitude, w.longitude), "%s", label);

        CLLocationCoordinate2D g = BHWGS84ToGCJ02(w);
        double offset = BHDistanceMeters(w, g);
        snprintf(label, sizeof(label), "%s WGS84->GCJ02 offset (50 m, 900 m)", cities[i].name);
        CHECK(offset > 50.0 && offset < 900.0, "%s (actual %.2f m)", label, offset);

        CLLocationCoordinate2D back = BHGCJ02ToWGS84(g);
        double err = BHDistanceMeters(w, back);
        snprintf(label, sizeof(label), "%s GCJ02->WGS84 roundtrip error < 0.1 m", cities[i].name);
        CHECK(err < 0.1, "%s (actual %.6f m)", label, err);
    }
}

// ============================================================
// 2. 港澳台及海外：NO，转换零偏移（误差 == 0.0 m）
// ============================================================
static void testNonMainland(void) {
    printf("\n== 香港/澳门/台北及海外城市：判定为 NO，转换误差 == 0.0 m ==\n");
    struct { const char *name; double lat, lng; } places[] = {
        {"Hong Kong", 22.3193, 114.1694},
        {"Macau",     22.1987, 113.5439},
        {"Taipei",    25.0330, 121.5654},
        {"Tokyo",     35.6762, 139.6503},
        {"Seoul",     37.5665, 126.9780},
        {"Singapore",  1.3521, 103.8198},
        {"New York",  40.7128, -74.0060},
        {"London",    51.5074,  -0.1278},
        {"Paris",     48.8566,   2.3522},
        {"Sydney",   -33.8688, 151.2093},
        {"Cape Town",-33.9249,  18.4241},
        {"Reykjavik", 64.1466, -21.9426},
    };
    for (size_t i = 0; i < sizeof(places) / sizeof(places[0]); i++) {
        CLLocationCoordinate2D w = BHC(places[i].lat, places[i].lng);
        char label[160];
        snprintf(label, sizeof(label), "%s NOT in mainland", places[i].name);
        CHECK(!BHIsInMainlandChina(w.latitude, w.longitude), "%s", label);

        CLLocationCoordinate2D g = BHWGS84ToGCJ02(w);
        snprintf(label, sizeof(label), "%s WGS84->GCJ02 zero offset (== 0.0 m)", places[i].name);
        CHECK(g.latitude == w.latitude && g.longitude == w.longitude &&
              BHDistanceMeters(w, g) == 0.0, "%s", label);

        CLLocationCoordinate2D gw = BHGCJ02ToWGS84(w);
        snprintf(label, sizeof(label), "%s GCJ02->WGS84 zero offset (== 0.0 m)", places[i].name);
        CHECK(gw.latitude == w.latitude && gw.longitude == w.longitude &&
              BHDistanceMeters(w, gw) == 0.0, "%s", label);

        CLLocationCoordinate2D bd = BHBD09ToWGS84(w);
        snprintf(label, sizeof(label), "%s BD09->WGS84 zero offset (== 0.0 m)", places[i].name);
        CHECK(bd.latitude == w.latitude && bd.longitude == w.longitude &&
              BHDistanceMeters(w, bd) == 0.0, "%s", label);
    }
}

// ============================================================
// 3. BD09 往返 + 输入校验
// ============================================================
static void testBD09AndValidation(void) {
    printf("\n== BD-09 往返与输入校验 ==\n");
    CLLocationCoordinate2D bj = BHC(39.9042, 116.4074);
    CLLocationCoordinate2D bd = BHWGS84ToBD09(bj);
    CHECK(BHDistanceMeters(bj, bd) > 100.0, "Beijing WGS84->BD09 offset > 100 m");
    CHECK(BHDistanceMeters(bj, BHBD09ToWGS84(bd)) < 0.1, "Beijing BD09->WGS84 roundtrip < 0.1 m");

    CHECK(BHIsValidCoordinate(39.9, 116.4), "valid coordinate accepted");
    CHECK(!BHIsValidCoordinate(NAN, 116.4), "NaN rejected");
    CHECK(!BHIsValidCoordinate(91.0, 0.0), "lat > 90 rejected");
    CHECK(!BHIsValidCoordinate(0.0, 181.0), "lng > 180 rejected");
    CHECK(!BHIsInMainlandChina(0.0, 0.0), "null island not in mainland");
    CHECK(!BHIsInMainlandChina(NAN, 0.0), "NaN not in mainland");
}

// ============================================================
// 4. 日期变更线 & 高纬位移
// ============================================================
static void testDatelineAndHighLatitude(void) {
    printf("\n== 日期变更线（lng = 179.999）与高纬（64°N）位移距离 ==\n");
    CLLocationCoordinate2D origin = BHC(0.0, 179.999);
    CLLocationCoordinate2D east = BHOffsetCoordinate(origin, 0.0, 500.0);
    CHECK(east.longitude < -179.0 && east.longitude >= -180.0,
          "dateline wrap: 179.999E + 500 m east -> negative longitude (got %.6f)", east.longitude);
    CHECK(fabs(BHDistanceMeters(origin, east) - 500.0) < 0.05,
          "dateline 500 m east distance accurate (%.4f m)", BHDistanceMeters(origin, east));

    CLLocationCoordinate2D diag = BHOffsetCoordinate(origin, 300.0, -400.0);
    CHECK(fabs(BHDistanceMeters(origin, diag) - 500.0) < 0.05,
          "dateline 500 m diagonal distance accurate (%.4f m)", BHDistanceMeters(origin, diag));

    CLLocationCoordinate2D high = BHC(64.1466, -21.9426);
    CLLocationCoordinate2D hE = BHOffsetCoordinate(high, 0.0, 1000.0);
    CHECK(fabs(BHDistanceMeters(high, hE) - 1000.0) < 0.1,
          "64N: 1000 m east distance accurate (%.4f m)", BHDistanceMeters(high, hE));
    CHECK(fabs((hE.longitude - high.longitude) - 0.0207) < 0.0015,
          "64N: cos(lat) scaling applied (dlng %.6f)", hE.longitude - high.longitude);
    CLLocationCoordinate2D hN = BHOffsetCoordinate(high, 1000.0, 0.0);
    CHECK(fabs(BHDistanceMeters(high, hN) - 1000.0) < 0.1,
          "64N: 1000 m north distance accurate (%.4f m)", BHDistanceMeters(high, hN));
    CLLocationCoordinate2D hD = BHOffsetCoordinate(high, 600.0, -800.0);
    CHECK(fabs(BHDistanceMeters(high, hD) - 1000.0) < 0.15,
          "64N: 1000 m diagonal distance accurate (%.4f m)", BHDistanceMeters(high, hD));

    double bE = BHBearingDegrees(origin, east);
    CHECK(fabs(bE - 90.0) < 0.01, "bearing due east == 90 deg (%.4f)", bE);
    double bN = BHBearingDegrees(high, hN);
    CHECK(fabs(bN - 0.0) < 0.01 || fabs(bN - 360.0) < 0.01, "bearing due north == 0 deg (%.4f)", bN);
    double bS = BHBearingDegrees(high, BHOffsetCoordinate(high, -1000.0, 0.0));
    CHECK(fabs(bS - 180.0) < 0.01, "bearing due south == 180 deg (%.4f)", bS);
    double bW = BHBearingDegrees(origin, BHOffsetCoordinate(origin, 0.0, -500.0));
    CHECK(fabs(bW - 270.0) < 0.01, "bearing due west == 270 deg (%.4f)", bW);

    CLLocationCoordinate2D polar = BHOffsetCoordinate(BHC(89.99, 10.0), 100000.0, 100.0);
    CHECK(BHIsValidCoordinate(polar.latitude, polar.longitude) && polar.latitude <= 89.9000001,
          "polar clamp keeps coordinate valid and lat <= 89.9 (%.4f)", polar.latitude);
}

// ============================================================
// 5. 坐标文本与地图链接解析
// ============================================================
static void testCoordinateParsing(void) {
    printf("\n== 坐标文本 / 地图链接解析并归一化 WGS-84 ==\n");
    CLLocationCoordinate2D out = kCLLocationCoordinate2DInvalid;
    NSString *desc = nil;
    NSString *err = nil;

    BOOL ok = BHParseCoordinateInput(@"39.9042, 116.4074", BHCoordinateSystemWGS84, &out, &desc, &err);
    CHECK(ok && BHNear(out, BHC(39.9042, 116.4074)) < 0.01, "plain WGS-84 text parsed (%s)", (desc ?: @"nil").UTF8String);

    ok = BHParseCoordinateInput(@" 31.2304，121.4737 ", BHCoordinateSystemWGS84, &out, &desc, &err);
    CHECK(ok && BHNear(out, BHC(31.2304, 121.4737)) < 0.01, "plain text with full-width comma parsed");

    CLLocationCoordinate2D bj = BHC(39.9042, 116.4074);
    CLLocationCoordinate2D gcj = BHWGS84ToGCJ02(bj);
    NSString *gcjText = [NSString stringWithFormat:@"%.8f, %.8f", gcj.latitude, gcj.longitude];
    ok = BHParseCoordinateInput(gcjText, BHCoordinateSystemGCJ02, &out, &desc, &err);
    CHECK(ok && BHNear(out, bj) < 0.1, "GCJ-02 text normalized to WGS-84 (< 0.1 m, err=%.4f m)", BHNear(out, bj));

    CLLocationCoordinate2D bd = BHWGS84ToBD09(bj);
    NSString *bdText = [NSString stringWithFormat:@"%.8f,%.8f", bd.latitude, bd.longitude];
    ok = BHParseCoordinateInput(bdText, BHCoordinateSystemBD09, &out, &desc, &err);
    CHECK(ok && BHNear(out, bj) < 0.1, "BD-09 text normalized to WGS-84 (< 0.1 m, err=%.4f m)", BHNear(out, bj));

    ok = BHParseCoordinateInput(@"91, 116", BHCoordinateSystemWGS84, &out, &desc, &err);
    CHECK(!ok && err.length > 0, "out-of-range coordinate rejected (%s)", (err ?: @"").UTF8String);
    ok = BHParseCoordinateInput(@"not a coordinate", BHCoordinateSystemWGS84, &out, &desc, &err);
    CHECK(!ok && err.length > 0, "garbage text rejected");
    ok = BHParseCoordinateInput(@"", BHCoordinateSystemWGS84, &out, &desc, &err);
    CHECK(!ok, "empty input rejected");

    // Apple Maps: ll=lat,lng (WGS-84)
    ok = BHParseCoordinateInput(@"https://maps.apple.com/?ll=37.3349,-122.0090&q=Apple%20Park", BHCoordinateSystemWGS84, &out, &desc, &err);
    CHECK(ok && BHNear(out, BHC(37.3349, -122.0090)) < 0.5, "Apple Maps ll= link parsed (%s)", (desc ?: @"nil").UTF8String);

    // Google Maps: 优先精确图钉 !3d!4d
    ok = BHParseCoordinateInput(@"https://www.google.com/maps/place/Eiffel+Tower/@48.8583701,2.2944813,17z/data=!3m1!4b1!4m6!3m5!1s0x0:0x0!8m2!3d48.8583736!4d2.2922926", BHCoordinateSystemWGS84, &out, &desc, &err);
    CHECK(ok && BHNear(out, BHC(48.8583736, 2.2922926)) < 0.5, "Google !3d!4d pin parsed (%s)", (desc ?: @"nil").UTF8String);

    ok = BHParseCoordinateInput(@"https://www.google.com/maps/@37.4218,-122.0840,15z", BHCoordinateSystemWGS84, &out, &desc, &err);
    CHECK(ok && BHNear(out, BHC(37.4218, -122.0840)) < 0.5, "Google @lat,lng viewport parsed");

    // 高德: position=lng,lat (GCJ-02) -> WGS-84
    CLLocationCoordinate2D shGCJ = BHC(31.2304, 121.4737);
    NSString *amap = [NSString stringWithFormat:@"https://uri.amap.com/marker?position=%.7f,%.7f&name=sh", shGCJ.longitude, shGCJ.latitude];
    ok = BHParseCoordinateInput(amap, BHCoordinateSystemWGS84, &out, &desc, &err);
    CHECK(ok && BHNear(out, BHGCJ02ToWGS84(shGCJ)) < 0.5, "AMap position=lng,lat link normalized (%s)", (desc ?: @"nil").UTF8String);
    CHECK(ok && BHNear(out, shGCJ) > 100.0, "AMap GCJ-02 -> WGS-84 actually shifted (> 100 m)");

    // 百度: location=lat,lng (BD-09) -> WGS-84
    ok = BHParseCoordinateInput(@"https://api.map.baidu.com/marker?location=39.915,116.404&title=bj&content=test&output=html", BHCoordinateSystemWGS84, &out, &desc, &err);
    CHECK(ok && BHNear(out, BHBD09ToWGS84(BHC(39.915, 116.404))) < 0.5, "Baidu location=lat,lng link normalized (%s)", (desc ?: @"nil").UTF8String);
    CHECK(ok && BHNear(out, BHC(39.915, 116.404)) > 100.0, "Baidu BD-09 -> WGS-84 actually shifted (> 100 m)");

    // 腾讯: marker=coord:lat,lng (GCJ-02) -> WGS-84
    CLLocationCoordinate2D bjTextGCJ = BHC(39.9042, 116.4074);
    ok = BHParseCoordinateInput(@"https://apis.map.qq.com/uri/v1/marker?marker=coord:39.9042,116.4074;title:bj&referer=myapp", BHCoordinateSystemWGS84, &out, &desc, &err);
    CHECK(ok && BHNear(out, BHGCJ02ToWGS84(bjTextGCJ)) < 0.5, "Tencent coord:lat,lng link normalized (%s)", (desc ?: @"nil").UTF8String);

    // geo: URI (WGS-84)
    ok = BHParseCoordinateInput(@"geo:37.3349,-122.0090?z=17", BHCoordinateSystemWGS84, &out, &desc, &err);
    CHECK(ok && BHNear(out, BHC(37.3349, -122.0090)) < 0.5, "geo: URI parsed (WGS-84)");

    // Apple Maps 香港 -> 零偏移
    ok = BHParseCoordinateInput(@"https://maps.apple.com/?ll=22.3193,114.1694", BHCoordinateSystemWGS84, &out, &desc, &err);
    CHECK(ok && out.latitude == 22.3193 && out.longitude == 114.1694, "Hong Kong link keeps zero offset (exact)");

    ok = BHParseCoordinateInput(@"https://example.com/no-coordinates-here", BHCoordinateSystemWGS84, &out, &desc, &err);
    CHECK(!ok && err.length > 0, "link without coordinates rejected with error");
}

// ============================================================
// 6. 运动引擎：连续 1000 步
// ============================================================
static void runEngineMode(NSInteger mode, double radius, double speed, double maxDistanceFromTarget, BOOL expectMoving) {
    const double targetLat = 39.9042, targetLng = 116.4074, targetAlt = 35.0;
    CLLocationCoordinate2D target = BHC(targetLat, targetLng);
    BHLocationEngine *engine = [BHLocationEngine sharedEngine];
    [engine configureWithLatitude:targetLat longitude:targetLng altitude:targetAlt
                             mode:mode radiusMeters:radius speedMps:speed];

    BOOL inBounds = YES;
    BOOL accuracyOk = YES;
    BOOL sourceOk = YES;
    BOOL semanticsOk = YES;
    BOOL moving = NO;
    BOOL firstOk = YES;
    NSMutableSet<NSNumber *> *stepDistinct = [NSMutableSet set];
    NSMutableSet<NSNumber *> *intervalDistinct = [NSMutableSet set];
    double sumReportedSpeedDt = 0.0;
    double sumActualStepDist = 0.0;
    double maxObservedDistance = 0.0;
    double minObservedDistance = 1e9;
    CLLocation *prev = nil;
    CFTimeInterval t = CACurrentMediaTime();
    const int steps = 1000;

    for (int i = 0; i < steps; i++) {
        // 不规则时间间隔 0.22 ~ 1.00 s（远超固定周期）
        double dt = 0.22 + 0.78 * fabs(sin((double)i * 1.37 + 0.11));
        t += dt;
        CLLocation *loc = [engine syntheticLocationAtMediaTime:t];
        if (!loc) { inBounds = NO; firstOk = NO; break; }
        double lat = loc.coordinate.latitude, lng = loc.coordinate.longitude;

        if (!isfinite(lat) || !isfinite(lng) || lat < -90.0 || lat > 90.0 || lng < -180.0 || lng > 180.0) inBounds = NO;
        if (!isfinite(loc.altitude) || !isfinite(loc.horizontalAccuracy) || !isfinite(loc.verticalAccuracy) ||
            !isfinite(loc.speed) || !isfinite(loc.course)) accuracyOk = NO;
        if (loc.horizontalAccuracy < 5.0 || loc.horizontalAccuracy > 15.0) accuracyOk = NO;
        if (loc.verticalAccuracy < 4.0 || loc.verticalAccuracy > 10.0) accuracyOk = NO;
        if (fabs(loc.altitude - targetAlt) > 0.4001) accuracyOk = NO;
        if (fabs([loc.timestamp timeIntervalSinceNow]) > 5.0) accuracyOk = NO;

        if (@available(macOS 12.0, iOS 15.0, *)) {
            CLLocationSourceInformation *info = loc.sourceInformation;
            if (!info || info.isSimulatedBySoftware || info.isProducedByAccessory) sourceOk = NO;
        }

        double d = BHDistanceMeters(target, loc.coordinate);
        if (d > maxObservedDistance) maxObservedDistance = d;
        if (d < minObservedDistance) minObservedDistance = d;
        if (d > maxDistanceFromTarget) inBounds = NO;

        if (mode == 1) {
            if (loc.speed < 0.0 || loc.speed > speed * 1.4 + 1.0) semanticsOk = NO;
            if (loc.speed > 1e-4) {
                if (loc.course < 0.0 || loc.course >= 360.0) semanticsOk = NO;
            } else {
                if (loc.course != -1.0) semanticsOk = NO;
            }
            if (loc.speed > 0.05) moving = YES;
        } else {
            if (loc.speed != 0.0) semanticsOk = NO;
            if (loc.course != -1.0) semanticsOk = NO;
        }

        if (prev) {
            double stepDist = BHDistanceMeters(prev.coordinate, loc.coordinate);
            sumActualStepDist += stepDist;
            [stepDistinct addObject:@(llround(stepDist * 10000.0))];
            [intervalDistinct addObject:@(llround(dt * 1000.0))];
            if (mode == 1) sumReportedSpeedDt += loc.speed * dt;
        }
        prev = loc;
    }

    char label[200];
    snprintf(label, sizeof(label), "mode %ld: 1000 steps all finite/in bounds (observed distance %.1f..%.1f m, limit %.1f m)", (long)mode, minObservedDistance, maxObservedDistance, maxDistanceFromTarget);
    CHECK(firstOk && inBounds, "%s", label);
    snprintf(label, sizeof(label), "mode %ld: hAcc in [5,15], vAcc in [4,10], altitude within +-0.4 m, fresh timestamp", (long)mode);
    CHECK(accuracyOk, "%s", label);
    snprintf(label, sizeof(label), "mode %ld: sourceInformation.isSimulatedBySoftware == NO && isProducedByAccessory == NO", (long)mode);
    CHECK(sourceOk, "%s", label);
    snprintf(label, sizeof(label), "mode %ld: course/speed semantics valid (wander: course in [0,360), speed >= 0; others: speed == 0, course == -1)", (long)mode);
    CHECK(semanticsOk, "%s", label);
    if (expectMoving) {
        snprintf(label, sizeof(label), "mode %ld: wander actually moves (has speed > 0.05 m/s)", (long)mode);
        CHECK(moving, "%s", label);
        double ratio = sumReportedSpeedDt > 0.01 ? sumActualStepDist / sumReportedSpeedDt : 0.0;
        // 实际步长含 ±0.38 m 高斯抖动，小半径/低速时噪声占比更高，故使用宽容但有意义的区间
        snprintf(label, sizeof(label), "mode %ld: reported speed matches actual displacement on average (ratio %.3f in [0.45, 2.20])", (long)mode, ratio);
        CHECK(ratio > 0.45 && ratio < 2.20, "%s", label);
    }
    snprintf(label, sizeof(label), "mode %ld: step distances non-fixed period (%lu distinct values / 1000 steps)", (long)mode, (unsigned long)stepDistinct.count);
    CHECK(stepDistinct.count > 30, "%s", label);
    snprintf(label, sizeof(label), "mode %ld: time intervals non-fixed period (%lu distinct values / 1000 steps)", (long)mode, (unsigned long)intervalDistinct.count);
    CHECK(intervalDistinct.count > 30, "%s", label);
}

static void testEngine(void) {
    printf("\n== BHLocationEngine：三种模式各连续推进 1000 步 ==\n");
    // 静止微漂移：3~8 m 随机周期缓漂 + 高斯抖动
    runEngineMode(BHLocationMoveModeStaticDrift, 150.0, 1.3, 8.0, NO);
    // 区域随机漫游：半径 150 m
    runEngineMode(BHLocationMoveModeWander, 150.0, 1.3, 150.0 + 1.0, YES);
    // 区域随机漫游：半径下限 20 m / 速度下限 0.5 m/s
    runEngineMode(BHLocationMoveModeWander, 20.0, 0.5, 20.0 + 1.0, YES);
    // 区域随机漫游：上限半径 2000 m / 上限速度 12 m/s
    runEngineMode(BHLocationMoveModeWander, 2000.0, 12.0, 2000.0 + 1.0, YES);
    // 纯定点：±0.3 m 极微噪声
    runEngineMode(BHLocationMoveModeFixed, 150.0, 1.3, 0.6, NO);

    // 目标点未配置时安全返回 nil
    BHLocationEngine *engine = [BHLocationEngine sharedEngine];
    [engine configureWithLatitude:NAN longitude:NAN altitude:35.0 mode:0 radiusMeters:150.0 speedMps:1.3];
    CHECK([engine currentSyntheticLocation] == nil, "invalid target => currentSyntheticLocation returns nil (safe)");
}

int main(void) {
    @autoreleasepool {
        printf("=== BHLocationTests (macOS host) ===\n");
        testMainlandCities();
        testNonMainland();
        testBD09AndValidation();
        testDatelineAndHighLatitude();
        testCoordinateParsing();
        testEngine();
        printf("\n=== %d checks, %d failure(s) ===\n", gChecks, gFailures);
    }
    return gFailures == 0 ? 0 : 1;
}
