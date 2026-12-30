// BHCoordTransform.h - Coordinate datum conversion & geo math (pure C, testable on macOS)

#ifndef BH_COORD_TRANSFORM_H
#define BH_COORD_TRANSFORM_H

#import <Foundation/Foundation.h>
#import <CoreLocation/CoreLocation.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef NS_ENUM(NSInteger, BHCoordinateSystem) {
    BHCoordinateSystemWGS84 = 0,
    BHCoordinateSystemGCJ02 = 1,
    BHCoordinateSystemBD09  = 2,
};

/// 坐标是否在合法经纬度范围且非 NaN/Inf。
BOOL BHIsValidCoordinate(double lat, double lng);

/// 中国大陆（不含香港、澳门、台湾）多边形判定：射线法 + 大陆边界多边形 + 港澳台显式排除。
BOOL BHIsInMainlandChina(double lat, double lng);

/// WGS-84 -> GCJ-02。仅中国大陆（多边形内）应用偏移；港澳台及海外原样返回（零偏移）。
CLLocationCoordinate2D BHWGS84ToGCJ02(CLLocationCoordinate2D coord);

/// GCJ-02 -> WGS-84（迭代法，往返误差 < 0.1 m）。中国大陆以外原样返回。
CLLocationCoordinate2D BHGCJ02ToWGS84(CLLocationCoordinate2D coord);

/// BD-09 -> WGS-84。中国大陆以外（含港澳台）原样返回（零偏移）。
CLLocationCoordinate2D BHBD09ToWGS84(CLLocationCoordinate2D coord);

/// GCJ-02 -> BD-09（仅大陆，用于测试与反向验证）。
CLLocationCoordinate2D BHGCJ02ToBD09(CLLocationCoordinate2D coord);
/// WGS-84 -> BD-09（仅大陆）。
CLLocationCoordinate2D BHWGS84ToBD09(CLLocationCoordinate2D coord);

/// 任意坐标系 -> WGS-84。
CLLocationCoordinate2D BHCoordinateToWGS84(CLLocationCoordinate2D coord, BHCoordinateSystem system);

/// Haversine 大圆距离（米）。对日期变更线天然安全。
double BHDistanceMeters(CLLocationCoordinate2D a, CLLocationCoordinate2D b);

/// 以 origin 为基准，向北 dNorthMeters、向东 dEastMeters 偏移（考虑 cos(lat) 高纬缩放，
/// 安全处理 ±180° 日期变更线与极区；输出纬度限制在 [-89.9, 89.9]）。
CLLocationCoordinate2D BHOffsetCoordinate(CLLocationCoordinate2D origin, double dNorthMeters, double dEastMeters);

/// 从 from 指向 to 的方位角 [0, 360)。同点返回 0。
double BHBearingDegrees(CLLocationCoordinate2D from, CLLocationCoordinate2D to);

/// 解析纯坐标文本（"纬度, 经度"，支持中英文逗号/分号/空白分隔）或地图链接（Apple/Google/高德/腾讯/百度/geo:）。
/// 纯坐标文本按 sourceSystem 解释；地图链接按来源自动识别坐标系（高德/腾讯=GCJ-02，百度=BD-09，Apple/Google/geo=WGS-84）。
/// 输出统一归一化为标准 WGS-84。成功返回 YES；失败返回 NO 并写入 outError。
BOOL BHParseCoordinateInput(NSString *text,
                            BHCoordinateSystem sourceSystem,
                            CLLocationCoordinate2D *outWGS84,
                            NSString **outSourceDescription,
                            NSString **outError);

/// 坐标系中文名称（"WGS-84" / "GCJ-02" / "BD-09"）。
NSString *BHCoordinateSystemName(BHCoordinateSystem system);

#ifdef __cplusplus
}
#endif

#endif // BH_COORD_TRANSFORM_H
