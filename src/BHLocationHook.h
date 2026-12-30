// BHLocationHook.h - CoreLocation / MapKit 定位全链路 Hook（只在本地定义方法的类上 Hook，_Thread_local 重入守卫）
// 第一版只 Hook CoreLocation / MapKit 公开类，不触碰微信私有 MMLocationMgr / TencentLBS。

#ifndef BH_LOCATION_HOOK_H
#define BH_LOCATION_HOOK_H

#import <Foundation/Foundation.h>
#import <objc/runtime.h>

#ifdef __cplusplus
extern "C" {
#endif

/// 安装全部定位 Hooks（应在插件构造函数中尽早调用；内部 dispatch_once 幂等）。
void BHInstallLocationHooks(void);

/// 应用新位置/切换开关后调用：为已知 manager 补挂 delegate、启动或停止推送定时器、并立即向活跃 manager 热刷新。
void BHLocationHookNotifyLocationChanged(void);

/// 标记插件自身创建的 CLLocationManager / MKMapView：Hook 一律放行其原实现（不劫持选点页）。
void BHMarkInternalLocationManager(id manager);
void BHMarkInternalMapView(id mapView);

/// 仅在 cls 自己本地定义了 selector 时安装 Hook（class_copyMethodList 查找）并全局去重，避免继承链递归。
BOOL BHInstallLocalInstanceHook(Class cls, SEL selector, IMP replacement, IMP *outOriginal);

#ifdef __cplusplus
}
#endif

#endif // BH_LOCATION_HOOK_H
