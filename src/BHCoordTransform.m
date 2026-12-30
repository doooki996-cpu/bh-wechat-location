// BHCoordTransform.m - Objective-C 包装：坐标转换 + 地图链接/坐标文本解析
// 坐标系铁律：配置层与 CLLocationManager 注入层永远使用标准 WGS-84。

#import "BHCoordTransform.h"
#import "BHCoordMath.h"
#import <math.h>

#define BH_NUM_STR @"([+-]?\\d{1,3}(?:\\.\\d+)?)"

static inline CLLocationCoordinate2D BHFloatToCoord(BHCoord c) {
    return CLLocationCoordinate2DMake(c.lat, c.lng);
}

static inline BHCoord BHCoordFromCLLocation(CLLocationCoordinate2D c) {
    BHCoord out = { c.latitude, c.longitude };
    return out;
}

BOOL BHIsValidCoordinate(double lat, double lng) {
    return BHMathIsValid(lat, lng);
}

BOOL BHIsInMainlandChina(double lat, double lng) {
    return BHMathIsInMainlandChina(lat, lng);
}

CLLocationCoordinate2D BHWGS84ToGCJ02(CLLocationCoordinate2D coord) {
    return BHFloatToCoord(BHMathWGS84ToGCJ02(BHCoordFromCLLocation(coord)));
}

CLLocationCoordinate2D BHGCJ02ToWGS84(CLLocationCoordinate2D coord) {
    return BHFloatToCoord(BHMathGCJ02ToWGS84(BHCoordFromCLLocation(coord)));
}

CLLocationCoordinate2D BHBD09ToWGS84(CLLocationCoordinate2D coord) {
    return BHFloatToCoord(BHMathBD09ToWGS84(BHCoordFromCLLocation(coord)));
}

CLLocationCoordinate2D BHGCJ02ToBD09(CLLocationCoordinate2D coord) {
    return BHFloatToCoord(BHMathGCJ02ToBD09(BHCoordFromCLLocation(coord)));
}

CLLocationCoordinate2D BHWGS84ToBD09(CLLocationCoordinate2D coord) {
    return BHFloatToCoord(BHMathWGS84ToBD09(BHCoordFromCLLocation(coord)));
}

CLLocationCoordinate2D BHCoordinateToWGS84(CLLocationCoordinate2D coord, BHCoordinateSystem system) {
    BHCoord c = BHMathToWGS84(BHCoordFromCLLocation(coord), (int)system);
    return BHFloatToCoord(c);
}

double BHDistanceMeters(CLLocationCoordinate2D a, CLLocationCoordinate2D b) {
    return BHMathDistanceMeters(BHCoordFromCLLocation(a), BHCoordFromCLLocation(b));
}

CLLocationCoordinate2D BHOffsetCoordinate(CLLocationCoordinate2D origin, double dNorthMeters, double dEastMeters) {
    return BHFloatToCoord(BHMathOffset(BHCoordFromCLLocation(origin), dNorthMeters, dEastMeters));
}

double BHBearingDegrees(CLLocationCoordinate2D from, CLLocationCoordinate2D to) {
    return BHMathBearingDegrees(BHCoordFromCLLocation(from), BHCoordFromCLLocation(to));
}

NSString *BHCoordinateSystemName(BHCoordinateSystem system) {
    switch (system) {
        case BHCoordinateSystemWGS84: return @"WGS-84";
        case BHCoordinateSystemGCJ02: return @"GCJ-02";
        case BHCoordinateSystemBD09:  return @"BD-09";
    }
    return @"WGS-84";
}

#pragma mark - Text / Map link parsing helpers

/// 在 text 中按 pattern 提取前两个捕获组；firstIsLng=YES 表示链接里是 "经度,纬度" 顺序（高德）。
static BOOL BHExtractPair(NSString *text, NSString *pattern, BOOL firstIsLng, double *outLat, double *outLng) {
    if (text.length == 0 || pattern.length == 0) return NO;
    NSError *err = nil;
    NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:pattern
                                                                         options:NSRegularExpressionCaseInsensitive
                                                                           error:&err];
    if (!re) return NO;
    NSTextCheckingResult *m = [re firstMatchInString:text options:0 range:NSMakeRange(0, text.length)];
    if (!m || m.numberOfRanges < 3) return NO;
    NSRange r1 = [m rangeAtIndex:1];
    NSRange r2 = [m rangeAtIndex:2];
    if (r1.location == NSNotFound || r2.location == NSNotFound) return NO;
    double a = [[text substringWithRange:r1] doubleValue];
    double b = [[text substringWithRange:r2] doubleValue];
    if (firstIsLng) {
        *outLng = a;
        *outLat = b;
    } else {
        *outLat = a;
        *outLng = b;
    }
    return isfinite(*outLat) && isfinite(*outLng);
}

static BOOL BHTextLooksLikeLink(NSString *lower) {
    if ([lower hasPrefix:@"http://"] || [lower hasPrefix:@"https://"] || [lower hasPrefix:@"geo:"]) return YES;
    NSArray<NSString *> *markers = @[ @"amap.com", @"baidu.com", @"map.qq.com", @"qq.com/", @"maps.apple.com",
                                      @"maps.google.", @"google.com/maps", @"google.cn/maps", @"maps.bing.com", @"bing.com/maps" ];
    for (NSString *m in markers) {
        if ([lower rangeOfString:m].location != NSNotFound) return YES;
    }
    return NO;
}

BOOL BHParseCoordinateInput(NSString *text,
                            BHCoordinateSystem sourceSystem,
                            CLLocationCoordinate2D *outWGS84,
                            NSString **outSourceDescription,
                            NSString **outError) {
    if (outError) *outError = nil;
    if (outSourceDescription) *outSourceDescription = nil;

    NSString *raw = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (raw.length == 0) {
        if (outError) *outError = @"输入为空";
        return NO;
    }

    NSString *decoded = [raw stringByRemovingPercentEncoding] ?: raw;
    NSString *lower = decoded.lowercaseString;

    // ---------- 1) 地图链接：按来源自动识别坐标系 ----------
    if (BHTextLooksLikeLink(lower)) {
        BOOL ok = NO;
        double lat = 0.0, lng = 0.0;
        BHCoordinateSystem sys = BHCoordinateSystemWGS84;
        NSString *provider = nil;

        if ([lower hasPrefix:@"geo:"]) {
            ok = BHExtractPair(decoded, @"geo:\\s*" BH_NUM_STR @"\\s*,\\s*" BH_NUM_STR, NO, &lat, &lng);
            if (!ok) ok = BHExtractPair(decoded, @"[?&]q=\\s*" BH_NUM_STR @"\\s*,\\s*" BH_NUM_STR, NO, &lat, &lng);
            sys = BHCoordinateSystemWGS84;
            provider = @"geo URI（WGS-84）";
        } else if ([lower rangeOfString:@"amap.com"].location != NSNotFound) {
            // 高德：position=lng,lat（经度在前）
            ok = BHExtractPair(decoded, @"[?&](?:position|location|center)=" BH_NUM_STR @"\\s*,\\s*" BH_NUM_STR, YES, &lat, &lng);
            if (!ok) {
                ok = BHExtractPair(decoded, @"[?&](?:lat|latitude)=" BH_NUM_STR @"[^#]*?[?&](?:lng|lon|longitude)=" BH_NUM_STR, NO, &lat, &lng);
            }
            sys = BHCoordinateSystemGCJ02;
            provider = @"高德地图链接（GCJ-02）";
        } else if ([lower rangeOfString:@"baidu.com"].location != NSNotFound) {
            ok = BHExtractPair(decoded, @"[?&](?:location|latlng|center)=" BH_NUM_STR @"\\s*,\\s*" BH_NUM_STR, NO, &lat, &lng);
            sys = BHCoordinateSystemBD09;
            provider = @"百度地图链接（BD-09）";
        } else if ([lower rangeOfString:@"map.qq.com"].location != NSNotFound || [lower rangeOfString:@"qq.com"].location != NSNotFound) {
            // 腾讯/QQ 地图：coord:lat,lng 或 marker=coord:lat,lng;title:...
            ok = BHExtractPair(decoded, @"coord:" BH_NUM_STR @"\\s*,\\s*" BH_NUM_STR, NO, &lat, &lng);
            if (!ok) ok = BHExtractPair(decoded, @"[?&](?:coord|point|center)=" BH_NUM_STR @"\\s*,\\s*" BH_NUM_STR, NO, &lat, &lng);
            sys = BHCoordinateSystemGCJ02;
            provider = @"腾讯地图链接（GCJ-02）";
        } else if ([lower rangeOfString:@"google."].location != NSNotFound) {
            // Google Maps：优先精确图钉 !3dlat!4dlng，其次视口 @lat,lng，最后 query 参数
            ok = BHExtractPair(decoded, @"!3d" BH_NUM_STR @"!4d" BH_NUM_STR, NO, &lat, &lng);
            if (!ok) ok = BHExtractPair(decoded, @"@" BH_NUM_STR @"\\s*,\\s*" BH_NUM_STR, NO, &lat, &lng);
            if (!ok) ok = BHExtractPair(decoded, @"[?&](?:ll|q|center)=" BH_NUM_STR @"\\s*,\\s*" BH_NUM_STR, NO, &lat, &lng);
            sys = BHCoordinateSystemWGS84;
            provider = @"Google Maps 链接（WGS-84）";
        } else if ([lower rangeOfString:@"apple.com"].location != NSNotFound) {
            // Apple Maps：ll=lat,lng / q=lat,lng / coordinate=lat,lng
            ok = BHExtractPair(decoded, @"[?&](?:ll|sll|q|coordinate|center)=" BH_NUM_STR @"\\s*,\\s*" BH_NUM_STR, NO, &lat, &lng);
            sys = BHCoordinateSystemWGS84;
            provider = @"Apple Maps 链接（WGS-84）";
        } else {
            // 其他通用链接：@lat,lng 或 ll=/q=/center=lat,lng（按 WGS-84 处理）
            ok = BHExtractPair(decoded, @"@" BH_NUM_STR @"\\s*,\\s*" BH_NUM_STR, NO, &lat, &lng);
            if (!ok) ok = BHExtractPair(decoded, @"[?&](?:ll|q|center|coordinate)=" BH_NUM_STR @"\\s*,\\s*" BH_NUM_STR, NO, &lat, &lng);
            sys = BHCoordinateSystemWGS84;
            provider = @"通用地图链接（WGS-84）";
        }

        if (!ok) {
            if (outError) *outError = @"无法从地图链接中解析出坐标。请确认链接包含经纬度（如 Apple 的 ll=、高德的 position=、百度的 location=）";
            return NO;
        }
        if (!BHMathIsValid(lat, lng)) {
            if (outError) *outError = @"链接中的坐标超出合法范围（纬度 -90~90，经度 -180~180）";
            return NO;
        }
        BHCoord w = BHMathToWGS84((BHCoord){ lat, lng }, (int)sys);
        if (outWGS84) *outWGS84 = BHFloatToCoord(w);
        if (outSourceDescription) {
            if (sys == BHCoordinateSystemWGS84) {
                *outSourceDescription = provider;
            } else {
                *outSourceDescription = [NSString stringWithFormat:@"%@ → %@", provider, BHCoordinateSystemName(BHCoordinateSystemWGS84)];
            }
        }
        return YES;
    }

    // ---------- 2) 纯坐标文本："纬度, 经度" ----------
    NSString *coordPattern = [NSString stringWithFormat:@"^\\s*%@\\s*[,，;；\\s]\\s*%@\\s*$", BH_NUM_STR, BH_NUM_STR];
    double lat = 0.0, lng = 0.0;
    if (!BHExtractPair(decoded, coordPattern, NO, &lat, &lng)) {
        if (outError) *outError = @"格式无法识别。请输入“纬度, 经度”（例如 39.9042, 116.4074），或粘贴地图链接";
        return NO;
    }
    if (!BHMathIsValid(lat, lng)) {
        if (outError) *outError = @"坐标超出合法范围：纬度需在 -90~90，经度需在 -180~180";
        return NO;
    }
    BHCoordinateSystem sys = sourceSystem;
    if (sys != BHCoordinateSystemWGS84 && sys != BHCoordinateSystemGCJ02 && sys != BHCoordinateSystemBD09) {
        sys = BHCoordinateSystemWGS84;
    }
    BHCoord w = BHMathToWGS84((BHCoord){ lat, lng }, (int)sys);
    if (outWGS84) *outWGS84 = BHFloatToCoord(w);
    if (outSourceDescription) {
        if (sys == BHCoordinateSystemWGS84) {
            *outSourceDescription = @"坐标文本（WGS-84）";
        } else {
            *outSourceDescription = [NSString stringWithFormat:@"坐标文本（%@ → WGS-84）", BHCoordinateSystemName(sys)];
        }
    }
    return YES;
}
