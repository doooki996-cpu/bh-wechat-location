// BHLocationMotion.h - 虚拟定位运动核心（纯 C，零框架依赖，可在 Windows/Linux/macOS 本机直接单测）
// 负责：静止微漂移 / 区域随机漫游 / 纯定点 的状态机、随机数、高斯抖动、物理精度与海拔微波动。
// BHLocationEngine (Objective-C) 只是本核心的薄包装：持锁调用、把样本封装为 CLLocation。

#ifndef BH_LOCATION_MOTION_H
#define BH_LOCATION_MOTION_H

#include <stdbool.h>
#include <stdint.h>
#include "BHCoordMath.h"

#ifdef __cplusplus
extern "C" {
#endif

typedef enum {
    BHLocationMotionModeStaticDrift = 0,
    BHLocationMotionModeWander      = 1,
    BHLocationMotionModeFixed       = 2,
} BHLocationMotionMode;

typedef struct {
    bool configured;
    double targetLat, targetLng, altitude;
    int mode;                   // 0 static / 1 wander / 2 fixed
    double radius;              // meters [20, 2000]
    double speed;               // m/s [0.5, 12]
    double anchorTime;
    double lastTime;
    double lastStepTime;        // effective dt of last advance (wander speed calc)
    double phase1, phase2;

    // PRNG (xorshift64*)
    uint64_t rngState;
    bool hasSpareGauss;
    double spareGauss;

    // static drift
    bool segValid;
    double segStartTime, segDuration;
    double segStartN, segStartE, segEndN, segEndE;

    // wander
    double offN, offE;          // current position offset from target (meters)
    double wpN, wpE;            // current waypoint offset
    double speedNow;
    double pauseUntil;          // 0 = not paused
    double nextDecisionTime;
    bool hasLastOut;
    double lastOutN, lastOutE;
    double lastCourse;          // [0, 360)
} BHLocationMotionState;

typedef struct {
    bool valid;
    double latitude, longitude; // WGS-84
    double altitude;            // meters (target altitude +- 0.4 m ripple)
    double horizontalAccuracy;  // [5, 14] m
    double verticalAccuracy;    // [4, 10] m
    double course;              // wander: [0, 360); static/fixed: -1
    double speed;               // wander: actual displacement / dt; static/fixed: 0
} BHLocationMotionSample;

/// 重置为默认未配置状态（target=(0,0), altitude=35, radius=150, speed=1.3, mode=0）。
void BHLocationMotionReset(BHLocationMotionState *st, double now);

/// 配置目标点并重置锚点/随机状态。无效坐标 → configured=false。
/// now 为调用方的单调时钟时间（CACurrentMediaTime 或测试给定时间），seed 为随机种子（0 会替换为常量）。
void BHLocationMotionConfigure(BHLocationMotionState *st,
                               double latitude, double longitude, double altitude,
                               int mode, double radiusMeters, double speedMps,
                               double now, uint64_t seed);

/// 以单调时钟时间 now 推进一步并输出物理样本；未配置/参数无效返回 false。
bool BHLocationMotionAdvance(BHLocationMotionState *st, double now, BHLocationMotionSample *outSample);

#ifdef __cplusplus
}
#endif

#endif // BH_LOCATION_MOTION_H
