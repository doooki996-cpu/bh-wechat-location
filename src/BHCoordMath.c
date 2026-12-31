// BHCoordMath.c - 纯 C 坐标数学实现：WGS-84 / GCJ-02 / BD-09、大陆多边形、Haversine、位移与方位角

#include "BHCoordMath.h"
#include <math.h>
#include <stddef.h>

static const double BH_PI = 3.14159265358979323846;
static const double BH_DEG2RAD = 3.14159265358979323846 / 180.0;
static const double BH_RAD2DEG = 180.0 / 3.14159265358979323846;
static const double BH_EARTH_RADIUS_M = 6371008.8;   // IUGG 平均地球半径
static const double BH_GCJ_A = 6378245.0;            // 克拉索夫斯基椭球长半轴
static const double BH_GCJ_EE = 0.00669342162296594323;

// ============================================================
// 中国大陆边界多边形（纬度, 经度），射线法
// 沿国界/海岸顺时针一周；海南岛单独作为多边形。港澳台另行显式排除。
// ============================================================
static const double kMainlandPoly[][2] = {
    {53.55,123.27},{53.30,124.50},{52.80,125.80},{51.70,126.60},{50.30,127.30},
    {49.80,128.60},{48.90,130.00},{48.40,131.50},{48.30,133.00},{48.35,134.70},
    {47.70,134.20},{47.20,133.80},{46.20,133.20},{45.30,133.10},{44.90,132.00},
    {44.20,131.30},{43.50,131.20},{42.90,130.60},{42.50,130.50},{42.10,129.70},
    {41.50,128.30},{41.50,126.80},{40.50,125.00},{39.80,124.40},{39.50,123.20},
    {39.10,122.20},{38.85,121.55},{39.30,121.30},{39.95,121.65},{40.40,121.60},
    {40.95,121.10},{40.60,120.30},{39.95,119.60},{39.30,118.30},{38.95,117.60},
    {38.20,118.00},{37.80,119.20},{37.40,119.80},{37.85,120.70},{37.60,121.45},
    {37.58,122.15},{37.45,122.72},{36.85,122.60},{36.20,121.00},{35.90,120.30},{35.00,119.40},{34.50,119.80},
    {33.50,120.50},{32.50,121.20},{32.00,121.80},{31.20,121.90},{30.50,121.00},
    {30.20,122.20},{29.00,121.80},{28.20,121.50},{27.50,120.70},{26.50,120.00},
    {25.50,119.70},{24.80,118.70},{24.00,117.80},{23.40,117.00},{22.80,116.00},
    {22.62,114.80},{22.58,114.56},{22.48,114.52},{22.46,113.92},{22.44,113.84},
    {22.30,113.68},{22.24,113.60},{22.10,113.56},{22.05,113.45},{21.90,112.50},
    {21.60,111.50},{21.50,110.80},
    {21.20,110.50},{20.90,110.00},{20.20,109.90},{21.50,108.00},{22.00,106.70},
    {22.80,106.20},{23.30,105.50},{22.80,104.50},{22.50,103.90},{22.80,103.00},
    {22.40,101.70},{21.20,101.70},{21.20,101.60},{22.00,101.00},{22.50,99.90},
    {23.50,99.20},{24.50,98.90},{25.50,98.00},{26.00,98.50},{27.50,98.30},
    {28.20,97.50},{28.50,96.50},{27.80,96.20},{27.20,95.00},{27.50,93.50},
    {27.00,92.00},{27.80,89.50},{28.20,88.50},{28.00,87.00},{28.30,86.00},
    {27.90,85.00},{28.00,84.00},{29.20,82.50},{30.00,81.50},{30.00,80.50},
    {31.00,79.50},{32.00,78.80},{33.00,78.50},{34.00,78.50},{34.50,78.00},
    {35.50,78.00},{36.00,77.00},{36.50,76.00},{37.00,75.50},{37.50,74.80},
    {38.50,74.00},{39.50,73.80},{40.00,74.00},{40.20,73.80},{40.60,74.50},
    {41.00,75.00},{42.00,75.20},{42.30,75.50},{42.90,76.50},{43.00,78.00},
    {43.20,80.00},{44.50,80.50},{45.00,81.50},{45.50,82.50},{46.50,83.00},
    {47.00,85.00},{48.00,85.50},{49.00,87.30},{49.20,87.80},{49.80,88.50},
    {50.50,89.50},{51.00,90.00},{50.00,91.00},{50.20,93.00},{49.80,95.00},
    {50.20,97.00},{50.50,98.50},{51.50,100.00},{51.80,102.00},{51.00,103.50},
    {50.30,105.50},{50.20,106.50},{50.40,108.00},{49.50,109.50},{49.90,110.50},
    {49.20,112.00},{49.60,113.50},{49.00,115.00},{48.80,116.00},{49.50,117.50},
    {49.80,119.00},{49.50,120.00},{49.80,120.50},{50.50,121.50},{51.50,122.00},
    {52.50,122.80},{53.00,123.00}
};

static const double kHainanPoly[][2] = {
    {20.15,110.30},{20.00,110.60},{19.50,111.00},{18.80,110.80},{18.40,110.10},
    {18.20,109.50},{18.50,108.90},{19.20,108.60},{19.70,109.20},{20.00,109.80}
};

// 香港特别行政区（含新界、九龙、港岛、大屿山等），北界紧贴深圳河/深圳湾，不吞并深圳罗湖与蛇口
static const double kHongKongPoly[][2] = {
    {22.550,114.440},{22.548,114.225},{22.538,114.165},{22.528,114.114},
    {22.515,114.070},{22.492,114.010},{22.468,113.975},{22.400,113.910},
    {22.320,113.840},{22.200,113.830},{22.130,113.920},{22.150,114.050},
    {22.200,114.150},{22.250,114.220},{22.180,114.300},{22.200,114.400},
    {22.280,114.440}
};

// 澳门特别行政区（澳门半岛、氹仔、路环、路氹城），北界止于关闸(22.2145)、西界止于内港/十字门水道，不吞并珠海拱北与横琴
static const double kMacauPoly[][2] = {
    {22.2145,113.534},{22.2145,113.568},{22.175,113.598},{22.110,113.598},
    {22.105,113.548},{22.175,113.542},{22.185,113.533}
};

// 台湾岛（不含大陆沿海岛屿）
static const double kTaiwanPoly[][2] = {
    {25.350,121.550},{25.000,122.000},{24.000,121.900},{23.000,121.500},
    {22.000,121.000},{21.850,120.700},{22.500,120.300},{23.500,120.100},
    {24.500,120.700},{25.100,121.200}
};

static bool bh_point_in_poly(double lat, double lng, const double poly[][2], size_t count) {
    bool inside = false;
    for (size_t i = 0, j = count - 1; i < count; j = i++) {
        double yi = poly[i][0], xi = poly[i][1];
        double yj = poly[j][0], xj = poly[j][1];
        // 射线向 +经度 方向发射
        if (((yi > lat) != (yj > lat)) &&
            (lng < (xj - xi) * (lat - yi) / (yj - yi) + xi)) {
            inside = !inside;
        }
    }
    return inside;
}

bool BHMathIsValid(double lat, double lng) {
    return isfinite(lat) && isfinite(lng) && lat >= -90.0 && lat <= 90.0 && lng >= -180.0 && lng <= 180.0;
}

bool BHMathIsInMainlandChina(double lat, double lng) {
    if (!BHMathIsValid(lat, lng)) return false;
    // 1) 显式排除香港、澳门、台湾
    if (bh_point_in_poly(lat, lng, kHongKongPoly, sizeof(kHongKongPoly) / sizeof(kHongKongPoly[0]))) return false;
    if (bh_point_in_poly(lat, lng, kMacauPoly, sizeof(kMacauPoly) / sizeof(kMacauPoly[0]))) return false;
    if (bh_point_in_poly(lat, lng, kTaiwanPoly, sizeof(kTaiwanPoly) / sizeof(kTaiwanPoly[0]))) return false;
    // 2) 大陆主体 + 海南岛
    if (bh_point_in_poly(lat, lng, kMainlandPoly, sizeof(kMainlandPoly) / sizeof(kMainlandPoly[0]))) return true;
    if (bh_point_in_poly(lat, lng, kHainanPoly, sizeof(kHainanPoly) / sizeof(kHainanPoly[0]))) return true;
    return false;
}

static double bh_transform_lat(double x, double y) {
    double ret = -100.0 + 2.0 * x + 3.0 * y + 0.2 * y * y + 0.1 * x * y + 0.2 * sqrt(fabs(x));
    ret += (20.0 * sin(6.0 * x * BH_PI) + 20.0 * sin(2.0 * x * BH_PI)) * 2.0 / 3.0;
    ret += (20.0 * sin(y * BH_PI) + 40.0 * sin(y / 3.0 * BH_PI)) * 2.0 / 3.0;
    ret += (160.0 * sin(y / 12.0 * BH_PI) + 320.0 * sin(y * BH_PI / 30.0)) * 2.0 / 3.0;
    return ret;
}

static double bh_transform_lng(double x, double y) {
    double ret = 300.0 + x + 2.0 * y + 0.1 * x * x + 0.1 * x * y + 0.1 * sqrt(fabs(x));
    ret += (20.0 * sin(6.0 * x * BH_PI) + 20.0 * sin(2.0 * x * BH_PI)) * 2.0 / 3.0;
    ret += (20.0 * sin(x * BH_PI) + 40.0 * sin(x / 3.0 * BH_PI)) * 2.0 / 3.0;
    ret += (150.0 * sin(x / 12.0 * BH_PI) + 300.0 * sin(x / 30.0 * BH_PI)) * 2.0 / 3.0;
    return ret;
}

static BHCoord bh_wgs84_to_gcj02_raw(BHCoord c) {
    double dLat = bh_transform_lat(c.lng - 105.0, c.lat - 35.0);
    double dLng = bh_transform_lng(c.lng - 105.0, c.lat - 35.0);
    double radLat = c.lat * BH_DEG2RAD;
    double magic = sin(radLat);
    magic = 1.0 - BH_GCJ_EE * magic * magic;
    double sqrtMagic = sqrt(magic);
    dLat = (dLat * 180.0) / ((BH_GCJ_A * (1.0 - BH_GCJ_EE)) / (magic * sqrtMagic) * BH_PI);
    dLng = (dLng * 180.0) / (BH_GCJ_A / sqrtMagic * cos(radLat) * BH_PI);
    c.lat += dLat;
    c.lng += dLng;
    return c;
}

BHCoord BHMathWGS84ToGCJ02(BHCoord c) {
    if (!BHMathIsValid(c.lat, c.lng)) return c;
    if (!BHMathIsInMainlandChina(c.lat, c.lng)) return c; // 港澳台及海外零偏移
    return bh_wgs84_to_gcj02_raw(c);
}

BHCoord BHMathGCJ02ToWGS84(BHCoord c) {
    if (!BHMathIsValid(c.lat, c.lng)) return c;
    if (!BHMathIsInMainlandChina(c.lat, c.lng)) return c; // 港澳台及海外零偏移
    // 不动点迭代使用无边界截断的 raw 公式，防止近边境点在多边形边缘震荡
    BHCoord wgs = c;
    for (int i = 0; i < 30; i++) {
        BHCoord g = bh_wgs84_to_gcj02_raw(wgs);
        double dLat = g.lat - c.lat;
        double dLng = g.lng - c.lng;
        wgs.lat -= dLat;
        wgs.lng -= dLng;
        if (fabs(dLat) < 1e-12 && fabs(dLng) < 1e-12) break;
    }
    return wgs;
}

static BHCoord bh_gcj02_to_bd09(BHCoord g) {
    double x = g.lng, y = g.lat;
    double z = sqrt(x * x + y * y) + 0.00002 * sin(y * BH_DEG2RAD * 3000.0);
    double theta = atan2(y, x) + 0.000003 * cos(x * BH_DEG2RAD * 3000.0);
    BHCoord out;
    out.lng = z * cos(theta) + 0.0065;
    out.lat = z * sin(theta) + 0.006;
    return out;
}

static BHCoord bh_bd09_to_gcj02(BHCoord b) {
    double x = b.lng - 0.0065, y = b.lat - 0.006;
    double z = sqrt(x * x + y * y) - 0.00002 * sin(y * BH_DEG2RAD * 3000.0);
    double theta = atan2(y, x) - 0.000003 * cos(x * BH_DEG2RAD * 3000.0);
    BHCoord out;
    out.lng = z * cos(theta);
    out.lat = z * sin(theta);
    return out;
}

BHCoord BHMathGCJ02ToBD09(BHCoord c) {
    if (!BHMathIsValid(c.lat, c.lng)) return c;
    if (!BHMathIsInMainlandChina(c.lat, c.lng)) return c;
    return bh_gcj02_to_bd09(c);
}

BHCoord BHMathWGS84ToBD09(BHCoord c) {
    if (!BHMathIsValid(c.lat, c.lng)) return c;
    if (!BHMathIsInMainlandChina(c.lat, c.lng)) return c; // 港澳台及海外零偏移
    return bh_gcj02_to_bd09(BHMathWGS84ToGCJ02(c));
}

BHCoord BHMathBD09ToWGS84(BHCoord c) {
    if (!BHMathIsValid(c.lat, c.lng)) return c;
    if (!BHMathIsInMainlandChina(c.lat, c.lng)) return c; // 港澳台及海外零偏移原样返回
    // 解析近似初值后做不动点迭代，精确求 GCJ-02 -> BD-09 的逆（消除解析逆公式 ~0.1 m 的残差）
    BHCoord gcj = bh_bd09_to_gcj02(c);
    for (int i = 0; i < 20; i++) {
        BHCoord f = bh_gcj02_to_bd09(gcj);
        double dLat = f.lat - c.lat;
        double dLng = f.lng - c.lng;
        gcj.lat -= dLat;
        gcj.lng -= dLng;
        if (fabs(dLat) < 1e-13 && fabs(dLng) < 1e-13) break;
    }
    return BHMathGCJ02ToWGS84(gcj);
}

BHCoord BHMathToWGS84(BHCoord c, int system) {
    switch (system) {
        case 1: return BHMathGCJ02ToWGS84(c);
        case 2: return BHMathBD09ToWGS84(c);
        default: return c;
    }
}

double BHMathDistanceMeters(BHCoord a, BHCoord b) {
    if (!BHMathIsValid(a.lat, a.lng) || !BHMathIsValid(b.lat, b.lng)) return 0.0;
    double lat1 = a.lat * BH_DEG2RAD, lat2 = b.lat * BH_DEG2RAD;
    double dLat = lat2 - lat1;
    double dLng = (b.lng - a.lng) * BH_DEG2RAD;
    double sinLat = sin(dLat * 0.5);
    double sinLng = sin(dLng * 0.5);
    double h = sinLat * sinLat + cos(lat1) * cos(lat2) * sinLng * sinLng;
    if (h > 1.0) h = 1.0;
    if (h < 0.0) h = 0.0;
    return 2.0 * BH_EARTH_RADIUS_M * asin(sqrt(h));
}

BHCoord BHMathOffset(BHCoord origin, double dNorthMeters, double dEastMeters) {
    if (!BHMathIsValid(origin.lat, origin.lng)) return origin;
    if (!isfinite(dNorthMeters) || !isfinite(dEastMeters)) return origin;

    double lat = origin.lat + (dNorthMeters / BH_EARTH_RADIUS_M) * BH_RAD2DEG;
    if (lat > 89.9) lat = 89.9;
    if (lat < -89.9) lat = -89.9;

    double cosLat = cos(lat * BH_DEG2RAD);
    if (cosLat < 1e-6) cosLat = 1e-6; // 极区安全下限（配合 [-89.9, 89.9] 限制）

    double lng = origin.lng + (dEastMeters / (BH_EARTH_RADIUS_M * cosLat)) * BH_RAD2DEG;
    // 归一化到 [-180, 180)，安全跨越日期变更线
    lng = fmod(lng + 180.0, 360.0);
    if (lng < 0.0) lng += 360.0;
    lng -= 180.0;

    BHCoord out;
    out.lat = lat;
    out.lng = lng;
    return out;
}

double BHMathBearingDegrees(BHCoord from, BHCoord to) {
    if (!BHMathIsValid(from.lat, from.lng) || !BHMathIsValid(to.lat, to.lng)) return 0.0;
    if (from.lat == to.lat && from.lng == to.lng) return 0.0;
    double lat1 = from.lat * BH_DEG2RAD;
    double lat2 = to.lat * BH_DEG2RAD;
    double dLng = (to.lng - from.lng) * BH_DEG2RAD;
    double y = sin(dLng) * cos(lat2);
    double x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLng);
    double deg = atan2(y, x) * BH_RAD2DEG;
    if (deg < 0.0) deg += 360.0;
    if (deg >= 360.0) deg = 0.0;
    return deg;
}
