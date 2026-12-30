// BHCoordMath.h - 纯 C 坐标数学核心（零框架依赖，可在 Windows/Linux/macOS 直接单测）

#ifndef BH_COORD_MATH_H
#define BH_COORD_MATH_H

#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
    double lat;
    double lng;
} BHCoord;

bool BHMathIsValid(double lat, double lng);

/// 中国大陆（不含香港、澳门、台湾）多边形判定
bool BHMathIsInMainlandChina(double lat, double lng);

BHCoord BHMathWGS84ToGCJ02(BHCoord c);
BHCoord BHMathGCJ02ToWGS84(BHCoord c);
BHCoord BHMathBD09ToWGS84(BHCoord c);
BHCoord BHMathGCJ02ToBD09(BHCoord c);
BHCoord BHMathWGS84ToBD09(BHCoord c);

/// system: 0 = WGS84, 1 = GCJ02, 2 = BD09
BHCoord BHMathToWGS84(BHCoord c, int system);

double BHMathDistanceMeters(BHCoord a, BHCoord b);
BHCoord BHMathOffset(BHCoord origin, double dNorthMeters, double dEastMeters);
double BHMathBearingDegrees(BHCoord from, BHCoord to);

#ifdef __cplusplus
}
#endif

#endif // BH_COORD_MATH_H
