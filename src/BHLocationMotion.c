// BHLocationMotion.c - 虚拟定位运动核心实现（纯 C）
//  - 单调时间差 dt 推进；wander 在长间隔（切后台）仅推进受限步长，避免瞬移
//  - 非周期：随机段长/航点/停顿/速度摆动；静止微漂移 3~8 s 随机段；纯定点仅高斯微噪声
//  - 精度：hAcc 5~14 m、vAcc 4~10 m、altitude 目标海拔 ±0.4 m

#include "BHLocationMotion.h"
#include <math.h>
#include <string.h>

static const double BH_MOTION_PI = 3.14159265358979323846;
static const double kBHStaticJitterSigma = 0.20;
static const double kBHStaticJitterMax   = 0.30;
static const double kBHWanderJitterSigma = 0.22;
static const double kBHWanderJitterMax   = 0.38;
static const double kBHFixedJitterSigma  = 0.12;
static const double kBHFixedJitterMax    = 0.30;
static const double kBHWanderMaxSegmentR = 0.985;

static inline double bh_clamp(double v, double lo, double hi) {
    return v < lo ? lo : (v > hi ? hi : v);
}

// ---------------- PRNG (xorshift64*) ----------------
static inline uint64_t bh_rng_next(uint64_t *s) {
    uint64_t x = *s;
    x ^= x >> 12;
    x ^= x << 25;
    x ^= x >> 27;
    *s = x;
    return x * 0x2545F4914F6CDD1DULL;
}

static inline double bh_rand01(BHLocationMotionState *st) {
    return (double)(bh_rng_next(&st->rngState) >> 11) * (1.0 / 9007199254740992.0);
}

static inline double bh_rand_range(BHLocationMotionState *st, double lo, double hi) {
    return lo + (hi - lo) * bh_rand01(st);
}

static double bh_rand_gauss(BHLocationMotionState *st) {
    if (st->hasSpareGauss) {
        st->hasSpareGauss = false;
        return st->spareGauss;
    }
    double u1 = 0.0, u2 = 0.0;
    do { u1 = bh_rand01(st); } while (u1 < 1e-12);
    u2 = bh_rand01(st);
    double mag = sqrt(-2.0 * log(u1));
    double ang = 2.0 * BH_MOTION_PI * u2;
    st->spareGauss = mag * sin(ang);
    st->hasSpareGauss = true;
    return mag * cos(ang);
}

static void bh_jitter(BHLocationMotionState *st, double sigma, double maxRadius, double *outN, double *outE) {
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

// ---------------- Wander waypoint ----------------
static void bh_pick_waypoint(BHLocationMotionState *st) {
    double R = st->radius;
    if (R < 1.0) R = 20.0;
    double bestN = 0.0, bestE = 0.0;
    bool have = false;
    for (int attempt = 0; attempt < 24; attempt++) {
        double n = 0.0, e = 0.0;
        double sel = bh_rand01(st);
        if (sel < 0.65) {
            // 65%：从当前位置短跳
            double ang = bh_rand01(st) * 2.0 * BH_MOTION_PI;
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
            have = true;
            double distCur = hypot(n - st->offN, e - st->offE);
            double minMove = fmax(2.0, 0.08 * R);
            if (distCur >= minMove || attempt >= 10) break;
        }
    }
    if (!have) {
        double ang = bh_rand01(st) * 2.0 * BH_MOTION_PI;
        double rr = R * bh_rand_range(st, 0.25, 0.60);
        bestN = rr * cos(ang);
        bestE = rr * sin(ang);
    }
    st->wpN = bestN;
    st->wpE = bestE;
}

// ---------------- Static drift ----------------
static void bh_static_advance(BHLocationMotionState *st, double now, double *outN, double *outE) {
    if (!st->segValid || now - st->segStartTime >= st->segDuration) {
        double curN = 0.0, curE = 0.0;
        if (st->segValid && st->segDuration > 1e-6) {
            double t = (now - st->segStartTime) / st->segDuration;
            t = bh_clamp(t, 0.0, 1.0);
            double s = t * t * (3.0 - 2.0 * t);
            curN = st->segStartN + (st->segEndN - st->segStartN) * s;
            curE = st->segStartE + (st->segEndE - st->segStartE) * s;
        }
        st->segValid = true;
        st->segStartTime = now;
        st->segDuration = bh_rand_range(st, 3.0, 8.0); // 3 ~ 8 s 随机周期
        st->segStartN = curN;
        st->segStartE = curE;
        double ang = bh_rand01(st) * 2.0 * BH_MOTION_PI;
        double rr = 1.0 + sqrt(bh_rand01(st)) * 5.5;   // 1.0 ~ 6.5 m
        st->segEndN = rr * cos(ang);
        st->segEndE = rr * sin(ang);
    }
    double t = (now - st->segStartTime) / st->segDuration;
    t = bh_clamp(t, 0.0, 1.0);
    double s = t * t * (3.0 - 2.0 * t); // smoothstep：段首尾速度为零
    *outN = st->segStartN + (st->segEndN - st->segStartN) * s;
    *outE = st->segStartE + (st->segEndE - st->segStartE) * s;
}

// ---------------- Wander advance ----------------
static void bh_wander_advance(BHLocationMotionState *st, double now) {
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

    // 动态速度波动（非线性）
    double wobble = 1.0 + 0.28 * sin(now * 0.173 + st->phase1) + 0.17 * sin(now * 0.413 + st->phase2);
    wobble = bh_clamp(wobble, 0.55, 1.25);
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

// ---------------- Accuracy / altitude ripple ----------------
static double bh_h_accuracy(BHLocationMotionState *st, double elapsed) {
    double v = 8.5 + 2.0 * sin(elapsed * 0.37 + st->phase1) + 1.2 * sin(elapsed * 0.91 + st->phase2);
    return bh_clamp(v, 5.0, 14.0);
}

static double bh_v_accuracy(BHLocationMotionState *st, double elapsed) {
    double v = 7.0 + 1.8 * sin(elapsed * 0.23 + st->phase1 * 0.7) + 0.9 * sin(elapsed * 0.61 + st->phase2 * 0.5);
    return bh_clamp(v, 4.0, 10.0);
}

// ---------------- Public API ----------------
void BHLocationMotionReset(BHLocationMotionState *st, double now) {
    if (!st) return;
    memset(st, 0, sizeof(*st));
    st->configured = false;
    st->altitude = 35.0;
    st->radius = 150.0;
    st->speed = 1.3;
    st->mode = BHLocationMotionModeStaticDrift;
    st->anchorTime = now;
    st->lastTime = now;
    st->phase1 = 0.7;
    st->phase2 = 2.1;
    st->lastCourse = 0.0;
}

void BHLocationMotionConfigure(BHLocationMotionState *st,
                               double latitude, double longitude, double altitude,
                               int mode, double radiusMeters, double speedMps,
                               double now, uint64_t seed) {
    if (!st) return;
    if (!BHMathIsValid(latitude, longitude)) {
        st->configured = false;
        return;
    }
    memset(st, 0, sizeof(*st));
    st->configured = true;
    st->targetLat = latitude;
    st->targetLng = longitude;
    st->altitude = isfinite(altitude) ? altitude : 35.0;
    st->mode = mode < 0 ? 0 : (mode > 2 ? 2 : mode);
    st->radius = bh_clamp(isfinite(radiusMeters) ? radiusMeters : 150.0, 20.0, 2000.0);
    st->speed = bh_clamp(isfinite(speedMps) ? speedMps : 1.3, 0.5, 12.0);

    st->rngState = (seed == 0) ? 0x9E3779B97F4A7C15ULL : seed;
    st->hasSpareGauss = false;
    st->spareGauss = 0.0;

    st->anchorTime = now;
    st->lastTime = now;
    st->lastStepTime = 0.0;
    st->phase1 = bh_rand01(st) * 2.0 * BH_MOTION_PI;
    st->phase2 = bh_rand01(st) * 2.0 * BH_MOTION_PI;

    st->segValid = false;
    st->segStartTime = now;
    st->offN = st->offE = 0.0;
    st->wpN = st->wpE = 0.0;
    st->speedNow = 0.0;
    st->pauseUntil = 0.0;
    st->hasLastOut = false;
    st->lastOutN = st->lastOutE = 0.0;
    st->lastCourse = 0.0;
    bh_pick_waypoint(st);
    st->nextDecisionTime = now + bh_rand_range(st, 1.5, 4.5);
}

bool BHLocationMotionAdvance(BHLocationMotionState *st, double now, BHLocationMotionSample *out) {
    if (!st || !out || !st->configured) return false;
    if (!isfinite(now)) return false;

    double baseN = 0.0, baseE = 0.0;
    double course = -1.0, speed = 0.0;

    if (st->mode == BHLocationMotionModeWander) {
        bh_wander_advance(st, now);
        baseN = st->offN;
        baseE = st->offE;
        double dtUsed = st->lastStepTime;
        double dN = baseN - st->lastOutN;
        double dE = baseE - st->lastOutE;
        double moved = hypot(dN, dE);
        if (st->hasLastOut && dtUsed > 1e-6 && moved > 1e-4) {
            speed = moved / dtUsed;
            double deg = atan2(dE, dN) * 180.0 / BH_MOTION_PI;
            if (deg < 0.0) deg += 360.0;
            if (deg >= 360.0) deg = 0.0;
            st->lastCourse = deg;
        } else {
            speed = 0.0;
        }
        st->hasLastOut = true;
        st->lastOutN = baseN;
        st->lastOutE = baseE;
        course = st->lastCourse;
    } else if (st->mode == BHLocationMotionModeStaticDrift) {
        bh_static_advance(st, now, &baseN, &baseE);
        st->lastTime = now;
        st->lastStepTime = 0.0;
        course = -1.0;
        speed = 0.0;
    } else {
        baseN = 0.0;
        baseE = 0.0;
        st->lastTime = now;
        st->lastStepTime = 0.0;
        course = -1.0;
        speed = 0.0;
    }

    double jn = 0.0, je = 0.0;
    if (st->mode == BHLocationMotionModeWander) {
        bh_jitter(st, kBHWanderJitterSigma, kBHWanderJitterMax, &jn, &je);
    } else if (st->mode == BHLocationMotionModeStaticDrift) {
        bh_jitter(st, kBHStaticJitterSigma, kBHStaticJitterMax, &jn, &je);
    } else {
        bh_jitter(st, kBHFixedJitterSigma, kBHFixedJitterMax, &jn, &je);
    }

    BHCoord target = { st->targetLat, st->targetLng };
    BHCoord coord = BHMathOffset(target, baseN + jn, baseE + je);
    if (!BHMathIsValid(coord.lat, coord.lng)) {
        coord = target;
        course = (st->mode == BHLocationMotionModeWander) ? st->lastCourse : -1.0;
        speed = 0.0;
    }

    double elapsed = now - st->anchorTime;
    if (!isfinite(elapsed)) elapsed = 0.0;
    double hAcc = bh_h_accuracy(st, elapsed);
    double vAcc = bh_v_accuracy(st, elapsed);
    double alt = st->altitude + 0.4 * sin(elapsed * 0.17 + st->phase1);
    double outCourse = course;
    if (st->mode == BHLocationMotionModeWander) {
        if (speed > 1e-4) {
            outCourse = st->lastCourse;
            if (outCourse < 0.0 || outCourse >= 360.0) outCourse = 0.0;
        } else {
            // 停顿或首帧静止时与真实 iOS GPS 语义一致：speed=0, course=-1
            outCourse = -1.0;
        }
    }

    out->valid = true;
    out->latitude = coord.lat;
    out->longitude = coord.lng;
    out->altitude = alt;
    out->horizontalAccuracy = hAcc;
    out->verticalAccuracy = vAcc;
    out->course = outCourse;
    out->speed = speed;
    return true;
}
