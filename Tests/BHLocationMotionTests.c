// BHLocationMotionTests.c - 纯 C 运动核心本机测试（Windows/Linux/macOS 均可直接编译运行）
// 覆盖与 Tests/BHLocationTests.m 中引擎部分等价的断言：
//   - 三种模式各连续 1000 步：合法/有限/不越界、hAcc∈[5,15]、vAcc∈[4,10]、海拔 35±0.4 m
//   - 静止/定点的 speed==0、course==-1；漫游的 course∈[0,360)、speed 与实际位移一致
//   - 时间间隔与步长非固定周期；长间隔（切后台）不瞬移；未配置/非法目标安全返回 false
// 编译: gcc -std=c11 -O2 -Isrc Tests/BHLocationMotionTests.c src/BHLocationMotion.c src/BHCoordMath.c -lm

#include <stdio.h>
#include <math.h>
#include <string.h>
#include "BHLocationMotion.h"
#include "BHCoordMath.h"

static int g_checks = 0;
static int g_failures = 0;

#define CHECK(cond, label) do { \
    g_checks++; \
    if (cond) { printf("  [PASS] %s\n", label); } \
    else { g_failures++; printf("  [FAIL] %s  (%s:%d)\n", label, __FILE__, __LINE__); } \
} while (0)

static int count_distinct(const double *values, int n, double scale) {
    static long long keys[1200];
    int count = 0;
    for (int i = 0; i < n; i++) {
        long long k = (long long)llround(values[i] * scale);
        int seen = 0;
        for (int j = 0; j < count; j++) {
            if (keys[j] == k) { seen = 1; break; }
        }
        if (!seen) keys[count++] = k;
    }
    return count;
}

static void run_mode(int mode, double radius, double speed, double maxDistanceFromTarget,
                     int expectMoving, const char *title) {
    const double targetLat = 39.9042, targetLng = 116.4074, targetAlt = 35.0;
    BHCoord target = { targetLat, targetLng };
    BHLocationMotionState st;
    BHLocationMotionReset(&st, 0.0);
    uint64_t seed = 0x1234ABCDULL + (uint64_t)mode * 7919ULL + (uint64_t)(radius * 10.0);
    BHLocationMotionConfigure(&st, targetLat, targetLng, targetAlt, mode, radius, speed, 1000.0, seed);

    int inBoundsOK = 1, accuracyOK = 1, semanticsOK = 1, validOK = 1;
    int moving = 0;
    double stepDistances[1000];
    double intervals[1000];
    int nSteps = 0;
    double sumReportedSpeedDt = 0.0, sumActualStepDist = 0.0;
    double maxObserved = 0.0, minObserved = 1e9;
    BHLocationMotionSample prev;
    memset(&prev, 0, sizeof(prev));
    int hasPrev = 0;
    double t = 1000.0;

    for (int i = 0; i < 1000; i++) {
        double dt = 0.22 + 0.78 * fabs(sin((double)i * 1.37 + 0.11)); // 0.22 ~ 1.00 s 不规则
        t += dt;
        BHLocationMotionSample s;
        memset(&s, 0, sizeof(s));
        bool ok = BHLocationMotionAdvance(&st, t, &s);
        if (!ok || !s.valid) { validOK = 0; break; }

        if (!isfinite(s.latitude) || !isfinite(s.longitude) ||
            !BHMathIsValid(s.latitude, s.longitude)) inBoundsOK = 0;
        if (!isfinite(s.horizontalAccuracy) || !isfinite(s.verticalAccuracy) ||
            !isfinite(s.altitude) || !isfinite(s.speed) || !isfinite(s.course)) accuracyOK = 0;
        if (s.horizontalAccuracy < 5.0 || s.horizontalAccuracy > 15.0) accuracyOK = 0;
        if (s.verticalAccuracy < 4.0 || s.verticalAccuracy > 10.0) accuracyOK = 0;
        if (fabs(s.altitude - targetAlt) > 0.4001) accuracyOK = 0;

        BHCoord p = { s.latitude, s.longitude };
        double d = BHMathDistanceMeters(target, p);
        if (d > maxObserved) maxObserved = d;
        if (d < minObserved) minObserved = d;
        if (d > maxDistanceFromTarget) inBoundsOK = 0;

        if (mode == BHLocationMotionModeWander) {
            if (s.speed < 0.0 || s.speed > speed * 1.4 + 1.0) semanticsOK = 0;
            if (s.speed > 1e-4) {
                if (s.course < 0.0 || s.course >= 360.0) semanticsOK = 0;
            } else {
                if (s.course != -1.0) semanticsOK = 0;
            }
            if (s.speed > 0.05) moving = 1;
        } else {
            if (s.speed != 0.0 || s.course != -1.0) semanticsOK = 0;
        }

        if (hasPrev) {
            BHCoord pp = { prev.latitude, prev.longitude };
            double stepDist = BHMathDistanceMeters(pp, p);
            intervals[nSteps] = dt;
            stepDistances[nSteps] = stepDist;
            nSteps++;
            sumActualStepDist += stepDist;
            if (mode == BHLocationMotionModeWander) sumReportedSpeedDt += s.speed * dt;
        }
        prev = s;
        hasPrev = 1;
    }

    char label[256];
    snprintf(label, sizeof(label), "%s: 1000 steps valid/finite/in bounds (distance %.1f..%.1f m, limit %.1f m)",
             title, minObserved, maxObserved, maxDistanceFromTarget);
    CHECK(validOK && inBoundsOK, label);
    snprintf(label, sizeof(label), "%s: hAcc in [5,15], vAcc in [4,10], altitude within 35 +- 0.4 m", title);
    CHECK(accuracyOK, label);
    snprintf(label, sizeof(label), "%s: course/speed semantics valid", title);
    CHECK(semanticsOK, label);

    if (expectMoving) {
        snprintf(label, sizeof(label), "%s: actually moves (speed > 0.05 m/s observed)", title);
        CHECK(moving, label);
        double ratio = sumReportedSpeedDt > 0.01 ? sumActualStepDist / sumReportedSpeedDt : 0.0;
        snprintf(label, sizeof(label), "%s: reported speed matches actual displacement on average (ratio %.3f in [0.45, 2.20])", title, ratio);
        CHECK(ratio > 0.45 && ratio < 2.20, label);
    }

    int distinctSteps = count_distinct(stepDistances, nSteps, 10000.0);
    int distinctIntervals = count_distinct(intervals, nSteps, 1000.0);
    snprintf(label, sizeof(label), "%s: step distances non-fixed period (%d distinct / %d steps)", title, distinctSteps, nSteps);
    CHECK(nSteps == 999 && distinctSteps > 30, label);
    snprintf(label, sizeof(label), "%s: time intervals non-fixed period (%d distinct / %d steps)", title, distinctIntervals, nSteps);
    CHECK(nSteps == 999 && distinctIntervals > 30, label);
}

static void test_background_no_teleport(void) {
    printf("\n== 长间隔（切后台 3600 s）不瞬移 ==\n");
    BHLocationMotionState st;
    BHLocationMotionReset(&st, 0.0);
    BHLocationMotionConfigure(&st, 39.9042, 116.4074, 35.0, BHLocationMotionModeWander, 150.0, 12.0, 1000.0, 42);
    BHLocationMotionSample a, b;
    BHLocationMotionAdvance(&st, 1000.5, &a);
    BHLocationMotionAdvance(&st, 4600.5, &b); // 1 小时后恢复
    BHCoord ca = { a.latitude, a.longitude };
    BHCoord cb = { b.latitude, b.longitude };
    BHCoord target = { 39.9042, 116.4074 };
    double jump = BHMathDistanceMeters(ca, cb);
    char label[192];
    snprintf(label, sizeof(label), "background resume step bounded (%.2f m < 25 m; no 3600 s teleport)", jump);
    CHECK(jump < 25.0, label);
    snprintf(label, sizeof(label), "background resume still inside roam circle (%.2f m <= 150.4 m)", BHMathDistanceMeters(target, cb));
    CHECK(BHMathDistanceMeters(target, cb) <= 150.4, label);

    // 时间回退：不崩溃、不产生非法值
    BHLocationMotionSample c;
    bool ok = BHLocationMotionAdvance(&st, 1000.2, &c);
    snprintf(label, sizeof(label), "backward clock step handled safely (valid=%d, |lat|=%.3f)", ok ? 1 : 0, fabs(c.latitude));
    CHECK(ok && BHMathIsValid(c.latitude, c.longitude), label);
}

static void test_unconfigured_safe(void) {
    printf("\n== 未配置 / 非法目标安全返回 false ==\n");
    BHLocationMotionState st;
    BHLocationMotionSample s;
    BHLocationMotionReset(&st, 0.0);
    CHECK(!BHLocationMotionAdvance(&st, 1.0, &s), "unconfigured state returns false");
    BHLocationMotionConfigure(&st, NAN, NAN, 35.0, 0, 150.0, 1.3, 1.0, 0);
    CHECK(!BHLocationMotionAdvance(&st, 2.0, &s), "NaN target returns false");
    BHLocationMotionConfigure(&st, 91.0, 116.0, 35.0, 0, 150.0, 1.3, 1.0, 0);
    CHECK(!BHLocationMotionAdvance(&st, 2.0, &s), "out-of-range target returns false");
}

int main(void) {
    printf("=== BHLocationMotion tests (pure C core, natively executed) ===\n");
    printf("\n== 静止微漂移（radius 150, speed 1.3, limit 8.0 m） ==\n");
    run_mode(BHLocationMotionModeStaticDrift, 150.0, 1.3, 8.0, 0, "static-drift");
    printf("\n== 区域随机漫游（radius 150, speed 1.3） ==\n");
    run_mode(BHLocationMotionModeWander, 150.0, 1.3, 151.0, 1, "wander 150m/1.3");
    printf("\n== 区域随机漫游（下界 radius 20, speed 0.5） ==\n");
    run_mode(BHLocationMotionModeWander, 20.0, 0.5, 21.0, 1, "wander 20m/0.5");
    printf("\n== 区域随机漫游（上界 radius 2000, speed 12） ==\n");
    run_mode(BHLocationMotionModeWander, 2000.0, 12.0, 2001.0, 1, "wander 2000m/12");
    printf("\n== 纯定点（radius 150, speed 1.3, limit 0.6 m） ==\n");
    run_mode(BHLocationMotionModeFixed, 150.0, 1.3, 0.6, 0, "fixed");
    test_background_no_teleport();
    test_unconfigured_safe();
    printf("\n=== %d checks, %d failure(s) ===\n", g_checks, g_failures);
    return g_failures == 0 ? 0 : 1;
}
