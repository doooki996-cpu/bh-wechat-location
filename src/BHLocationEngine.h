// BHLocationEngine.h - 虚拟定位运动引擎（静止微漂移 / 区域随机漫游 / 纯定点）
// 线程安全单例（os_unfair_lock）；所有输出均为标准 WGS-84 坐标。

#import <Foundation/Foundation.h>
#import <CoreLocation/CoreLocation.h>
#import <QuartzCore/QuartzCore.h>
#import <TargetConditionals.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, BHLocationMoveMode) {
    BHLocationMoveModeStaticDrift = 0, // 静止微漂移（默认）
    BHLocationMoveModeWander      = 1, // 区域随机漫游
    BHLocationMoveModeFixed       = 2, // 纯定点
};

@interface BHLocationEngine : NSObject

+ (instancetype)sharedEngine;

/// 显式配置目标点并重置锚点（WGS-84）。半径自动约束 [20, 2000]，速度自动约束 [0.5, 12]。
- (void)configureWithLatitude:(double)latitude
                    longitude:(double)longitude
                     altitude:(double)altitude
                         mode:(NSInteger)mode
                 radiusMeters:(double)radius
                     speedMps:(double)speed;

/// iOS：从 BHPluginConfig 读取当前配置并重置锚点（切换目标/模式/半径/速度时调用）。
- (void)resetAnchorToCurrentConfig;

/// 线程安全地读取当前模拟定位是否处于有效开启状态（内部受 os_unfair_lock 保护）。
@property (nonatomic, readonly) BOOL isSimulationActive;

/// iOS：同步 BHPluginConfig 的总开关与配置快照到线程安全引擎状态。
- (void)syncActiveStateFromConfig;

/// 以当前单调时钟 CACurrentMediaTime() 推演并构造 CLLocation。
- (nullable CLLocation *)currentSyntheticLocation;

/// 以给定单调时钟时间推演（单测用）。时间回退或超大跨度均做了安全处理，不会瞬移。
- (nullable CLLocation *)syntheticLocationAtMediaTime:(CFTimeInterval)mediaTime;

/// 当前配置的目标点（未配置时为 kCLLocationCoordinate2DInvalid）。
@property (nonatomic, readonly) CLLocationCoordinate2D targetCoordinate;

@end

#if TARGET_OS_IPHONE
/// 是否需要弹出 >15 km 跨距瞬移提醒；outDistanceMeters 返回与上次应用点的距离（米）。
BOOL BHShouldWarnForLargeJump(double lat, double lng, double * _Nullable outDistanceMeters);
/// 保存目标点（WGS-84）→ lastApplied* → saveConfig → resetAnchor → 通知所有活跃 manager 热刷新。
void BHApplyFakeLocation(double lat, double lng, double altitude, NSString * _Nullable name);
#endif

NS_ASSUME_NONNULL_END
