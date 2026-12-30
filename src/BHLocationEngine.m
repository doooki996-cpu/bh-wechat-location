// BHLocationEngine.m - 虚拟定位运动引擎实现
// 关键约束：
//  - 使用 POSIX 单调时钟 CACurrentMediaTime() 与真实时间差 dt 推进，严禁固定周期匀速
//  - 使用 iOS 13.4+ 完整公开 CLLocation 构造器（sourceInformation 标记为真实来源，isSimulatedBySoftware == NO）
//  - horizontalAccuracy ∈ [5, 14] m，verticalAccuracy ∈ [4, 10] m，altitude 基于目标海拔 ±0.4 m，timestamp 恒为当前时间
//  - 切后台恢复后按受限步长衔接，避免瞬移

#import "BHLocationEngine.h"
#import "BHCoordTransform.h"
#import <os/lock.h>
#import <math.h>
#import <stdlib.h>
#import <unistd.h>
#import <TargetConditionals.h>
#if TARGET_OS_IPHONE
#import "BHPluginConfig.h"
#import "BHLocationHook.h"
#endif

typedef struct {
    os_unfair_lock lock;

    BOOL configured;
    double lat, lng, altitude;
    NSInteger mode;            // 0 static / 1 wander / 2 fixed
    double radius;             // meters
    double speed;              // m/s
    double anchorTime;
    double lastTime;
    double lastStepTime;       // effective dt of last advance (wander speed calc)
    double phase1, phase2;

    // PRNG (xorshift64*)
    uint64_t rngState;
    BOOL hasSpareGauss;
    double spareGauss;

    // static drift
    BOOL segValid;
    double segStartTime, segDuration;
    double segStartN, segStartE, segEndN, segEndE;

    // wander
    double offN, offE;         // current position offset from target (meters)
    double wpN, wpE;           // current waypoint offset
    double speedNow;
    double pauseUntil;         // 0 = not paused
    double nextDecisionTime;
    BOOL hasLastOut;
    double lastOutN, lastOutE;
    double lastCourse;         // [0, 360)
} BHEngineState;

static BHEngineState gState = { .lock = OS_UNFAIR_LOCK_INIT };
static const double kBHStaticJitterSigma = 0.20;
static const double kBHStaticJitterMax   = 0.30;
static const double kBHWanderJitterSigma = 0.22;
static const double kBHWanderJitterMax   = 0.38;
static const double kBHFixedJitterSigma  = 0.12;
static const double kBHFixedJitterMax    = 0.30;
static const double kBHWanderMaxSegmentR = 0.985;

static inline double BHClampD(double v, double lo, double hi) {
    return v < lo ? lo : (v > hi ? hi : v);
}

// ---------------- PRNG ----------------
static inline uint64_t bh_rng_next(uint64_t *s) {
    uint64_t x = *s;
    x ^= x >> 12;
    x ^= x << 25;
    x ^= x >> 27;
    *s = x;
    return x * 0x2545F4914F6CDD1DULL;
}

static inline double bh_rand01(BHEngineState *st) {
    return (double)(bh_rng_next(&st->rngState) >> 11) * (1.0 / 9007199254740992.0);
}

static inline double bh_rand_range(BHEngineState *st, double lo, double hi) {
    return lo + (hi - lo) * bh_rand01(st);
}

static double bh_rand_gauss(BHEngineState *st) {
    if (st->hasSpareGauss) {
        st->hasSpareGauss = NO;
        return st->spareGauss;
    }
    double u1 = 0.0, u2 = 0.0;
    do { u1 = bh_rand01(st); } while (u1 < 1e-12);
    u2 = bh_rand01(st);
    double mag = sqrt(-2.0 * log(u1));
    double ang = 2.0 * M_PI * u2;
    st->spareGauss = mag * sin(ang);
    st->hasSpareGauss = YES;
    return mag * cos(ang);
}

static void bh_jitter(BHEngineState *st, double sigma, double maxRadius, double *outN, double *outE) {
    double n = bh_rand_gauss(st) * sigma;
    double e = bh_rand_gauss(st) * sigma;
    double r = hypot(n, e);
    if (r > maxRadius && r > 0.0) {
        double s = maxRadius / r;
        n *= s;
        e *= s;
    }
    *outN = n;
    *outE = e;
}

static void bh_reseed(BHEngineState *st) {
    uint64_t seed = (uint64_t)(CACurrentMediaTime() * 1e9)
                  ^ ((uint64_t)getpid() << 32)
                  ^ 0x9E3779B97F4A7C15ULL;
    if (seed == 0) seed = 0xD1B54A32D192ED03ULL;
    st->rngState = seed;
    st->hasSpareGauss = NO;
    st->spareGauss = 0.0;
}

// ---------------- Wander waypoint ----------------
static void bh_pick_waypoint(BHEngineState *st) {
    double R = st->radius;
    if (R < 1.0) R = 20.0;
    double bestN = 0.0, bestE = 0.0;
    BOOL have = NO;
    for (int attempt = 0; attempt < 24; attempt++) {
        double n = 0.0, e = 0.0;
        double sel = bh_rand01(st);
        if (sel < 0.65) {
            // 65%：从当前位置短跳
            double ang = bh_rand01(st) * 2.0 * M_PI;
            double d = bh_rand_range(st, 0.16 * R + 3.0, 0.55 * R);
            n = st->offN + d * cos(ang);
            e = st->offE + d * sin(ang);
        } else {
            // 35%：目标点周围圆内高斯采样（σ≈0.42R），拒绝圆外点
            n = bh_rand_gauss(st) * (0.42 * R);
            e = bh_rand_gauss(st) * (0.42 * R);
        }
        double r = hypot(n, e);
        if (r <= R * kBHWanderMaxSegmentR) {
            bestN = n;
            bestE = e;
            have = YES;
            double distCur = hypot(n - st->offN, e - st->offE);
            double minMove = fmax(2.0, 0.08 * R);
            if (distCur >= minMove || attempt >= 10) break;
        }
    }
    if (!have) {
        double ang = bh_rand01(st) * 2.0 * M_PI;
        double rr = R * bh_rand_range(st, 0.25, 0.60);
        bestN = rr * cos(ang);
        bestE = rr * sin(ang);
    }
    st->wpN = bestN;
    st->wpE = bestE;
}

// ---------------- Static drift ----------------
static void bh_static_advance(BHEngineState *st, double now, double *outN, double *outE) {
    if (!st->segValid || now - st->segStartTime >= st->segDuration) {
        double curN = 0.0, curE = 0.0;
        if (st->segValid && st->segDuration > 1e-6) {
            double t = (now - st->segStartTime) / st->segDuration;
            t = BHClampD(t, 0.0, 1.0);
            double s = t * t * (3.0 - 2.0 * t);
            curN = st->segStartN + (st->segEndN - st->segStartN) * s;
            curE = st->segStartE + (st->segEndE - st->segStartE) * s;
        }
        st->segValid = YES;
        st->segStartTime = now;
        st->segDuration = bh_rand_range(st, 3.0, 8.0); // 3 ~ 8 s 随机周期
        st->segStartN = curN;
        st->segStartE = curE;
        double ang = bh_rand01(st) * 2.0 * M_PI;
        double rr = 1.0 + sqrt(bh_rand01(st)) * 5.5;   // 1.0 ~ 6.5 m，避免总停在原地
        st->segEndN = rr * cos(ang);
        st->segEndE = rr * sin(ang);
    }
    double t = (now - st->segStartTime) / st->segDuration;
    t = BHClampD(t, 0.0, 1.0);
    double s = t * t * (3.0 - 2.0 * t); // smoothstep：段首尾速度为零，缓入缓出
    *outN = st->segStartN + (st->segEndN - st->segStartN) * s;
    *outE = st->segStartE + (st->segEndE - st->segStartE) * s;
}

// ---------------- Wander advance ----------------
static void bh_wander_advance(BHEngineState *st, double now) {
    if (now < st->lastTime) {
        st->lastTime = now;
        st->lastStepTime = 0.0;
        return;
    }
    double dt = now - st->lastTime;
    if (dt > 4.0) {
        dt = 1.0;        // 长时间后台/挂起恢复：仅推进 1 s，避免瞬间瞬移
    } else if (dt > 3.0) {
        dt = 3.0;
    }
    st->lastTime = now;
    st->lastStepTime = dt;
    if (dt <= 0.0) return;

    if (st->pauseUntil > 0.0) {
        if (now < st->pauseUntil) {
            st->speedNow = 0.0;
            return;
        }
        st->pauseUntil = 0.0;
        bh_pick_waypoint(st);
    }

    // 动态速度波动（自然非线性）
    double wobble = 1.0 + 0.28 * sin(now * 0.173 + st->phase1) + 0.17 * sin(now * 0.413 + st->phase2);
    wobble = BHClampD(wobble, 0.55, 1.25);
    double targetSpeed = st->speed * wobble;
    double k = 1.0 - exp(-dt / 1.2);
    st->speedNow += (targetSpeed - st->speedNow) * k;
    if (st->speedNow < 0.05) st->speedNow = 0.05;

    double dN = st->wpN - st->offN;
    double dE = st->wpE - st->offE;
    double dist = hypot(dN, dE);
    double arriveR = fmax(1.0, 0.03 * st->radius);
    if (dist < arriveR) {
        bh_pick_waypoint(st);
        dN = st->wpN - st->offN;
        dE = st->wpE - st->offE;
        dist = hypot(dN, dE);
        if (dist < 1e-6) return;
    }
    double step = st->speedNow * dt;
    if (step >= dist) {
        st->offN = st->wpN;
        st->offE = st->wpE;
        bh_pick_waypoint(st);
        st->speedNow *= 0.55; // 到达航点后短暂减速
    } else {
        double f = step / dist;
        st->offN += dN * f;
        st->offE += dE * f;
    }

    double r = hypot(st->offN, st->offE);
    if (r > st->radius && r > 0.0) {
        double s = st->radius / r;
        st->offN *= s;
        st->offE *= s;
        bh_pick_waypoint(st);
    }

    // 随机决策：偶发停顿 / 更换航点
    if (now >= st->nextDecisionTime) {
        double roll = bh_rand01(st);
        if (roll < 0.12) {
            st->pauseUntil = now + bh_rand_range(st, 2.0, 6.0); // 2 ~ 6 s 停顿
            st->speedNow = 0.0;
            st->nextDecisionTime = st->pauseUntil + bh_rand_range(st, 0.8, 2.5);
        } else {
            if (roll < 0.27) bh_pick_waypoint(st);
            st->nextDecisionTime = now + bh_rand_range(st, 1.5, 4.5);
        }
    }
}

// ---------------- Accuracy / accuracy drift ----------------
static double bh_h_accuracy(BHEngineState *st, double elapsed) {
    double v = 8.5 + 2.0 * sin(elapsed * 0.37 + st->phase1) + 1.2 * sin(elapsed * 0.91 + st->phase2);
    return BHClampD(v, 5.0, 14.0);
}

static double bh_v_accuracy(BHEngineState *st, double elapsed) {
    double v = 7.0 + 1.8 * sin(elapsed * 0.23 + st->phase1 * 0.7) + 0.9 * sin(elapsed * 0.61 + st->phase2 * 0.5);
    return BHClampD(v, 4.0, 10.0);
}

static CLLocation *bh_make_location(CLLocationCoordinate2D coord, double altitude, double hAcc,
                                    double vAcc, double course, double speed, BOOL movingMode) {
    NSDate *ts = [NSDate date];
    double courseAcc = -1.0;
    double speedAcc = 0.3;
    if (movingMode && course >= 0.0) {
        courseAcc = 20.0;
        speedAcc = fmax(0.2, speed * 0.2);
    }
    if (@available(iOS 15.0, macOS 12.0, *)) {
        CLLocationSourceInformation *src = [[CLLocationSourceInformation alloc]
            initWithSoftwareSimulationState:NO andExternalAccessoryState:NO];
        return [[CLLocation alloc] initWithCoordinate:coord
                                             altitude:altitude
                                   horizontalAccuracy:hAcc
                                     verticalAccuracy:vAcc
                                               course:course
                                        courseAccuracy:courseAcc
                                                speed:speed
                                         speedAccuracy:speedAcc
                                             timestamp:ts
                                            sourceInfo:src];
    }
    return [[CLLocation alloc] initWithCoordinate:coord
                                         altitude:altitude
                               horizontalAccuracy:hAcc
                                 verticalAccuracy:vAcc
                                           course:course
                                            speed:speed
                                        timestamp:ts];
}

@implementation BHLocationEngine

+ (instancetype)sharedEngine {
    static BHLocationEngine *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[BHLocationEngine alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        os_unfair_lock_lock(&gState.lock);
        gState.configured = NO;
        gState.lat = 0.0;
        gState.lng = 0.0;
        gState.altitude = 35.0;
        gState.mode = 0;
        gState.radius = 150.0;
        gState.speed = 1.3;
        gState.anchorTime = CACurrentMediaTime();
        gState.lastTime = gState.anchorTime;
        gState.phase1 = 0.7;
        gState.phase2 = 2.1;
        gState.lastCourse = 0.0;
        os_unfair_lock_unlock(&gState.lock);
    }
    return self;
}

- (void)configureWithLatitude:(double)latitude
                    longitude:(double)longitude
                     altitude:(double)altitude
                         mode:(NSInteger)mode
                 radiusMeters:(double)radius
                     speedMps:(double)speed {
    BOOL valid = BHIsValidCoordinate(latitude, longitude);
    os_unfair_lock_lock(&gState.lock);
    gState.configured = valid;
    if (valid) {
        gState.lat = latitude;
        gState.lng = longitude;
        gState.altitude = isfinite(altitude) ? altitude : 35.0;
        gState.mode = mode < 0 ? 0 : (mode > 2 ? 2 : mode);
        gState.radius = BHClampD(isfinite(radius) ? radius : 150.0, 20.0, 2000.0);
        gState.speed = BHClampD(isfinite(speed) ? speed : 1.3, 0.5, 12.0);

        bh_reseed(&gState);
        double now = CACurrentMediaTime();
        gState.anchorTime = now;
        gState.lastTime = now;
        gState.lastStepTime = 0.0;
        gState.phase1 = bh_rand01(&gState) * 2.0 * M_PI;
        gState.phase2 = bh_rand01(&gState) * 2.0 * M_PI;

        // reset static
        gState.segValid = NO;
        gState.segStartTime = now;
        gState.segDuration = 0.0;
        gState.segStartN = gState.segStartE = 0.0;
        gState.segEndN = gState.segEndE = 0.0;

        // reset wander
        gState.offN = gState.offE = 0.0;
        gState.wpN = gState.wpE = 0.0;
        gState.speedNow = 0.0;
        gState.pauseUntil = 0.0;
        gState.hasLastOut = NO;
        gState.lastOutN = gState.lastOutE = 0.0;
        gState.lastCourse = 0.0;
        bh_pick_waypoint(&gState);
        gState.nextDecisionTime = now + bh_rand_range(&gState, 1.5, 4.5);
    }
    os_unfair_lock_unlock(&gState.lock);
}

- (void)resetAnchorToCurrentConfig {
#if TARGET_OS_IPHONE
    BHPluginConfig *cfg = [BHPluginConfig sharedConfig];
    [self configureWithLatitude:cfg.fakeLatitude
                      longitude:cfg.fakeLongitude
                       altitude:cfg.fakeAltitude
                           mode:cfg.locationMoveMode
                   radiusMeters:cfg.wanderRadiusMeters
                       speedMps:cfg.wanderSpeedMps];
#endif
}

- (CLLocation *)currentSyntheticLocation {
    return [self syntheticLocationAtMediaTime:CACurrentMediaTime()];
}

- (CLLocation *)syntheticLocationAtMediaTime:(CFTimeInterval)mediaTime {
    os_unfair_lock_lock(&gState.lock);
    if (!gState.configured) {
        os_unfair_lock_unlock(&gState.lock);
        return nil;
    }
    double baseN = 0.0, baseE = 0.0;
    double course = -1.0, speed = 0.0;

    if (gState.mode == BHLocationMoveModeWander) {
        bh_wander_advance(&gState, mediaTime);
        baseN = gState.offN;
        baseE = gState.offE;
        double dtUsed = gState.lastStepTime;
        double dN = baseN - gState.lastOutN;
        double dE = baseE - gState.lastOutE;
        double moved = hypot(dN, dE);
        if (gState.hasLastOut && dtUsed > 1e-6 && moved > 1e-4) {
            speed = moved / dtUsed;
            double deg = atan2(dE, dN) * 180.0 / M_PI;
            if (deg < 0.0) deg += 360.0;
            if (deg >= 360.0) deg = 0.0;
            gState.lastCourse = deg;
        } else {
            speed = 0.0;
        }
        gState.hasLastOut = YES;
        gState.lastOutN = baseN;
        gState.lastOutE = baseE;
        course = gState.lastCourse;
    } else if (gState.mode == BHLocationMoveModeStaticDrift) {
        bh_static_advance(&gState, mediaTime, &baseN, &baseE);
        gState.lastTime = mediaTime;
        gState.lastStepTime = 0.0;
        course = -1.0;
        speed = 0.0;
    } else {
        baseN = 0.0;
        baseE = 0.0;
        gState.lastTime = mediaTime;
        gState.lastStepTime = 0.0;
        course = -1.0;
        speed = 0.0;
    }

    double jn = 0.0, je = 0.0;
    if (gState.mode == BHLocationMoveModeWander) {
        bh_jitter(&gState, kBHWanderJitterSigma, kBHWanderJitterMax, &jn, &je);
    } else if (gState.mode == BHLocationMoveModeStaticDrift) {
        bh_jitter(&gState, kBHStaticJitterSigma, kBHStaticJitterMax, &jn, &je);
    } else {
        bh_jitter(&gState, kBHFixedJitterSigma, kBHFixedJitterMax, &jn, &je);
    }

    CLLocationCoordinate2D target = CLLocationCoordinate2DMake(gState.lat, gState.lng);
    CLLocationCoordinate2D coord = BHOffsetCoordinate(target, baseN + jn, baseE + je);
    if (!BHIsValidCoordinate(coord.latitude, coord.longitude)) {
        coord = target;
        course = gState.mode == BHLocationMoveModeWander ? gState.lastCourse : -1.0;
        speed = 0.0;
    }

    double elapsed = mediaTime - gState.anchorTime;
    if (!isfinite(elapsed)) elapsed = 0.0;
    double hAcc = bh_h_accuracy(&gState, elapsed);
    double vAcc = bh_v_accuracy(&gState, elapsed);
    double alt = gState.altitude + 0.4 * sin(elapsed * 0.17 + gState.phase1);
    double outCourse = course;
    if (gState.mode == BHLocationMoveModeWander) {
        outCourse = gState.lastCourse;
        if (outCourse < 0.0 || outCourse >= 360.0) outCourse = 0.0;
    }

    BOOL movingMode = (gState.mode == BHLocationMoveModeWander);
    CLLocation *loc = bh_make_location(coord, alt, hAcc, vAcc, outCourse, speed, movingMode);
    os_unfair_lock_unlock(&gState.lock);
    return loc;
}

- (CLLocationCoordinate2D)targetCoordinate {
    os_unfair_lock_lock(&gState.lock);
    CLLocationCoordinate2D c = gState.configured
        ? CLLocationCoordinate2DMake(gState.lat, gState.lng)
        : kCLLocationCoordinate2DInvalid;
    os_unfair_lock_unlock(&gState.lock);
    return c;
}

@end

#if TARGET_OS_IPHONE
BOOL BHShouldWarnForLargeJump(double lat, double lng, double *outDistanceMeters) {
    if (outDistanceMeters) *outDistanceMeters = 0.0;
    if (!BHIsValidCoordinate(lat, lng)) return NO;
    BHPluginConfig *cfg = [BHPluginConfig sharedConfig];
    if (!cfg.warnOnLargeJump) return NO;
    if (!cfg.fakeLocationConfigured || cfg.lastAppliedTime <= 0.0) return NO;
    if (!BHIsValidCoordinate(cfg.lastAppliedLat, cfg.lastAppliedLng)) return NO;
    double dist = BHDistanceMeters(CLLocationCoordinate2DMake(cfg.lastAppliedLat, cfg.lastAppliedLng),
                                   CLLocationCoordinate2DMake(lat, lng));
    if (outDistanceMeters) *outDistanceMeters = dist;
    return dist > 15000.0;
}

void BHApplyFakeLocation(double lat, double lng, double altitude, NSString *name) {
    if (!BHIsValidCoordinate(lat, lng)) return;
    BHPluginConfig *cfg = [BHPluginConfig sharedConfig];
    cfg.fakeLatitude = lat;
    cfg.fakeLongitude = lng;
    if (isfinite(altitude)) {
        cfg.fakeAltitude = BHClampD(altitude, -1000.0, 12000.0);
    }
    NSString *clean = [name stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (clean.length == 0) clean = @"自定义位置";
    if (clean.length > 80) clean = [clean substringToIndex:80];
    cfg.fakeLocationName = clean;
    cfg.fakeLocationConfigured = YES;
    cfg.lastAppliedLat = lat;
    cfg.lastAppliedLng = lng;
    cfg.lastAppliedTime = [[NSDate date] timeIntervalSince1970];
    [cfg saveConfig];
    [[BHLocationEngine sharedEngine] resetAnchorToCurrentConfig];
    BHLocationHookNotifyLocationChanged();
}
#endif
