// BHCoordMathTests.c - 纯 C 坐标数学核心本机测试（不依赖 Apple 框架，Windows/Linux/macOS 均可编译运行）
// 编译: clang -std=c11 -Isrc Tests/BHCoordMathTests.c src/BHCoordMath.c -lm -o build/BHCoordMathTests

#include <stdio.h>
#include <stdlib.h>
#include <math.h>
#include <string.h>
#include "BHCoordMath.h"

static int g_failures = 0;
static int g_checks = 0;

#define CHECK(cond, name) do { \
    g_checks++; \
    if (!(cond)) { g_failures++; printf("  [FAIL] %s  (%s:%d)\n", name, __FILE__, __LINE__); } \
    else { printf("  [PASS] %s\n", name); } \
} while (0)

static double dist(BHCoord a, BHCoord b) { return BHMathDistanceMeters(a, b); }

static void test_mainland_cities(void) {
    printf("\n== 中国大陆城市：判定 + WGS84/GCJ02 往返 < 0.1 m ==\n");
    const struct { const char *name; double lat, lng; } cities[] = {
        {"Beijing",         39.9042, 116.4074},
        {"Shanghai",        31.2304, 121.4737},
        {"Shenzhen",        22.5431, 114.0579},
        {"Shenzhen Luohu",  22.5320, 114.1135},
        {"Shenzhen Shekou", 22.4820, 113.9170},
        {"Zhuhai Gongbei",  22.2280, 113.5520},
        {"Zhuhai Hengqin",  22.1470, 113.5200},
        {"Guangzhou",       23.1291, 113.2644},
        {"Chengdu",         30.5728, 104.0668},
        {"Lhasa",           29.6520,  91.1721},
        {"Urumqi",          43.8256,  87.6168},
        {"Haikou",          20.0440, 110.1999},
        {"Sanya",           18.2528, 109.5119},
        {"Weihai",          37.5131, 122.1204},
        {"Xiamen",          24.4458, 118.0670},
        {"Chongqing",       29.5630, 106.5516},
    };
    for (size_t i = 0; i < sizeof(cities) / sizeof(cities[0]); i++) {
        BHCoord w = { cities[i].lat, cities[i].lng };
        char label[128];
        snprintf(label, sizeof(label), "%s in mainland", cities[i].name);
        CHECK(BHMathIsInMainlandChina(w.lat, w.lng), label);
        BHCoord g = BHMathWGS84ToGCJ02(w);
        snprintf(label, sizeof(label), "%s WGS84->GCJ02 offset in (50m, 900m)", cities[i].name);
        double off = dist(w, g);
        CHECK(off > 50.0 && off < 900.0, label);
        BHCoord back = BHMathGCJ02ToWGS84(g);
        snprintf(label, sizeof(label), "%s GCJ02->WGS84 roundtrip < 0.1 m", cities[i].name);
        CHECK(dist(w, back) < 0.1, label);
    }
}

static void test_non_mainland(void) {
    printf("\n== 港澳台及海外：判定为 NO，转换零偏移（误差 == 0.0 m） ==\n");
    const struct { const char *name; double lat, lng; } places[] = {
        {"Hong Kong",         22.3193, 114.1694},
        {"Hong Kong Airport", 22.3080, 113.9185},
        {"Macau",             22.1987, 113.5439},
        {"Macau Taipa",       22.1566, 113.5594},
        {"Taipei",            25.0330, 121.5654},
        {"Kaohsiung",         22.6273, 120.3014},
        {"Tokyo",             35.6762, 139.6503},
        {"Seoul",             37.5665, 126.9780},
        {"Singapore",          1.3521, 103.8198},
        {"New York",          40.7128, -74.0060},
        {"London",            51.5074,  -0.1278},
        {"Paris",             48.8566,   2.3522},
        {"Sydney",           -33.8688, 151.2093},
        {"Cape Town",        -33.9249,  18.4241},
        {"Reykjavik",         64.1466, -21.9426},
    };
    for (size_t i = 0; i < sizeof(places) / sizeof(places[0]); i++) {
        BHCoord w = { places[i].lat, places[i].lng };
        char label[128];
        snprintf(label, sizeof(label), "%s NOT in mainland", places[i].name);
        CHECK(!BHMathIsInMainlandChina(w.lat, w.lng), label);
        BHCoord g = BHMathWGS84ToGCJ02(w);
        snprintf(label, sizeof(label), "%s WGS84->GCJ02 zero offset (== 0.0 m)", places[i].name);
        CHECK(g.lat == w.lat && g.lng == w.lng && dist(w, g) == 0.0, label);
        BHCoord bw = BHMathGCJ02ToWGS84(w);
        snprintf(label, sizeof(label), "%s GCJ02->WGS84 zero offset (== 0.0 m)", places[i].name);
        CHECK(bw.lat == w.lat && bw.lng == w.lng && dist(w, bw) == 0.0, label);
        BHCoord bd = BHMathBD09ToWGS84(w);
        snprintf(label, sizeof(label), "%s BD09->WGS84 zero offset (== 0.0 m)", places[i].name);
        CHECK(bd.lat == w.lat && bd.lng == w.lng && dist(w, bd) == 0.0, label);
    }
}

static void test_bd09_roundtrip(void) {
    printf("\n== BD-09 与 WGS-84 往返（大陆） ==\n");
    BHCoord bj = { 39.9042, 116.4074 };
    BHCoord bd = BHMathWGS84ToBD09(bj);
    CHECK(dist(bj, bd) > 100.0, "Beijing WGS84->BD09 offset > 100 m");
    BHCoord back = BHMathBD09ToWGS84(bd);
    CHECK(dist(bj, back) < 0.1, "Beijing BD09->WGS84 roundtrip < 0.1 m");
    BHCoord gcj = BHMathWGS84ToGCJ02(bj);
    CHECK(dist(BHMathGCJ02ToWGS84(gcj), bj) < 0.1, "Beijing GCJ02 roundtrip < 0.1 m");
}

static void test_dateline_and_high_lat(void) {
    printf("\n== 日期变更线（lng=179.999）与高纬（64°N）位移距离 ==\n");
    BHCoord origin = { 0.0, 179.999 };
    BHCoord moved = BHMathOffset(origin, 0.0, 500.0);
    CHECK(moved.lng < -179.0 && moved.lng >= -180.0, "dateline wrap: 179.999E + 500m east -> negative longitude");
    CHECK(fabs(dist(origin, moved) - 500.0) < 0.05, "dateline 500 m east displacement distance accurate (<0.05 m)");

    BHCoord w = BHMathOffset(origin, 300.0, -400.0);
    CHECK(fabs(dist(origin, w) - 500.0) < 0.05, "dateline 500 m diagonal displacement accurate (<0.05 m)");
    CHECK(w.lng > 179.0 || w.lng < -179.0, "dateline 400 m west keeps longitude near +-180");

    BHCoord high = { 64.1466, -21.9426 };
    BHCoord hE = BHMathOffset(high, 0.0, 1000.0);
    CHECK(fabs(dist(high, hE) - 1000.0) < 0.1, "64N: 1000 m east distance accurate (<0.1 m)");
    CHECK(fabs((hE.lng - high.lng) - 0.0207) < 0.0015, "64N: cos(lat) scaling applied to longitude delta");
    BHCoord hN = BHMathOffset(high, 1000.0, 0.0);
    CHECK(fabs(dist(high, hN) - 1000.0) < 0.1, "64N: 1000 m north distance accurate (<0.1 m)");
    BHCoord hD = BHMathOffset(high, 600.0, -800.0);
    CHECK(fabs(dist(high, hD) - 1000.0) < 0.15, "64N: 1000 m diagonal distance accurate (<0.15 m)");

    double bN = BHMathBearingDegrees(origin, moved);
    CHECK(fabs(bN - 90.0) < 0.01, "bearing due east = 90 deg");
    double bH = BHMathBearingDegrees(high, hN);
    CHECK(fabs(bH - 0.0) < 0.01 || fabs(bH - 360.0) < 0.01, "bearing due north = 0 deg");
    double bS = BHMathBearingDegrees(high, BHMathOffset(high, -1000.0, 0.0));
    CHECK(fabs(bS - 180.0) < 0.01, "bearing due south = 180 deg");
    double bW = BHMathBearingDegrees(origin, BHMathOffset(origin, 0.0, -500.0));
    CHECK(fabs(bW - 270.0) < 0.01, "bearing due west = 270 deg");

    BHCoord polar = BHMathOffset((BHCoord){ 89.99, 10.0 }, 100000.0, 100.0);
    CHECK(BHMathIsValid(polar.lat, polar.lng), "polar clamp keeps coordinate valid");
    CHECK(polar.lat <= 89.9000001, "polar clamp latitude <= 89.9");
}

static void test_validation_and_systems(void) {
    printf("\n== 输入校验与坐标系归一化 ==\n");
    CHECK(BHMathIsValid(39.9, 116.4), "valid coordinate accepted");
    CHECK(!BHMathIsValid(NAN, 116.4), "NaN rejected");
    CHECK(!BHMathIsValid(91.0, 0.0), "lat > 90 rejected");
    CHECK(!BHMathIsValid(0.0, 181.0), "lng > 180 rejected");
    CHECK(!BHMathIsInMainlandChina(0.0, 0.0), "null island not in mainland");

    BHCoord tokyo = { 35.6762, 139.6503 };
    BHCoord w = BHMathToWGS84(tokyo, 1); // GCJ02 input outside mainland -> pass-through
    CHECK(w.lat == tokyo.lat && w.lng == tokyo.lng, "GCJ02 input overseas normalized unchanged");
    BHCoord bj = { 39.9042, 116.4074 };
    BHCoord bjGcj = BHMathWGS84ToGCJ02(bj);
    BHCoord bjBack = BHMathToWGS84(bjGcj, 1);
    CHECK(dist(bj, bjBack) < 0.1, "GCJ02 input in mainland normalized to WGS84 (<0.1 m)");
    BHCoord bjBd = BHMathToWGS84(BHMathWGS84ToBD09(bj), 2);
    CHECK(dist(bj, bjBd) < 0.1, "BD09 input in mainland normalized to WGS84 (<0.1 m)");
}

int main(void) {
    printf("=== BHCoordMath tests ===\n");
    test_mainland_cities();
    test_non_mainland();
    test_bd09_roundtrip();
    test_dateline_and_high_lat();
    test_validation_and_systems();
    printf("\n=== %d checks, %d failure(s) ===\n", g_checks, g_failures);
    return g_failures == 0 ? 0 : 1;
}
