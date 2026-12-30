# 伯虎助手 (BHWeChatPlugin)

[![Platform](https://img.shields.io/badge/Platform-iOS%2015.0%2B-blue.svg)](https://www.apple.com/ios/)
[![WeChat](https://img.shields.io/badge/WeChat-%E6%9C%80%E6%96%B0%E7%89%88%E5%B7%B2%E9%80%82%E9%85%8D-07C160.svg)](https://weixin.qq.com/)
[![Version](https://img.shields.io/badge/Version-v1.4.0-brightgreen.svg)](./src/BHPluginConfig.h)
[![License](https://img.shields.io/badge/License-MIT-orange.svg)](./LICENSE)

**伯虎助手 (BHWeChatPlugin)** 是一款专为 iOS 最新版微信（**已完美适配最新版微信**）打造的轻量、纯净增强插件，支持 **自签 IPA 注入**（轻松签 ESign、全能签 GBox、Sideloadly、牛蛙助手等）以及 **TrollFools / 巨魔免越狱注入**。

---

## 📖 项目背景与致敬

本项目参考了 **老猫（25mao）的「微信助手」** 进行逆向分析与重构开发。

由于老猫的微信助手已经停止更新（在最新版微信底层架构升级移除 +[MMServiceCenter defaultCenter] 后出现无法读取联系人列表、闪退及隐藏失效等问题），且原版微信助手体积庞大、功能过于臃肿，因此本项目对其进行了彻底精简与重构：

- **去繁就简**：剔除所有冗余、高耗电与不稳定模块，只保留日常真正需要的高频核心功能，编译后动态库体积仅约 **390 KB**。
- **完美适配最新版微信**：针对新版微信全新的 MMContext 服务发现机制、MainSessionMgr 会话重建管线、ContactsDataLogic 脏标记刷新机制、FTS 全局搜索索引以及 WCFacade 朋友圈过滤接口进行了底层原生级适配。
- **现代化原生 UI**：采用 iOS InsetGrouped 圆角分组卡片、状态总览头部卡片与彩色 SF Symbols 图标徽章，所有功能初始默认关闭，按需开启。

---

## 📸 界面预览

| 微信设置入口 | 伯虎助手主页 (1) | 伯虎助手主页 (2) | 密友功能设置 (1) | 密友功能设置 (2) |
| :---: | :---: | :---: | :---: | :---: |
| ![微信设置入口](./screenshots/01_entry.jpeg) | ![伯虎助手主页1](./screenshots/02_home_top.jpeg) | ![伯虎助手主页2](./screenshots/03_home_bottom.jpeg) | ![密友功能设置1](./screenshots/04_miyou_top.jpeg) | ![密友功能设置2](./screenshots/05_miyou_bottom.jpeg) |

---

## 🔒 核心主打：密友功能（完美适配最新版微信）

伯虎助手将原版最受好评的 **「密友（隐私会话盒子）」** 功能进行了 1:1 深度还原与增强，在最新版微信上稳定流畅运行：

1. **全场景彻底隐身（首页 + 通讯录 + 朋友圈 + 全局搜索）**
   - **首页聊天列表隐身**：基于新版微信的 MainSessionMgr 数据源级过滤与单元格双重防护，锁定状态下密友与密群在首页聊天列表中完全隐形，不留空白行。
   - **通讯录联系人列表隐身**：挂载 CContactMgr 与 ContactsDataLogic，锁定状态下密友从通讯录列表、字母索引及底部联系人总数中彻底隐藏。
   - **朋友圈动态隐身**：基于 -[WCFacade filterTimelineItem:] 原生过滤接口，锁定状态下自动隐藏密友发布的朋友圈动态，进入朋友圈不闪退、不卡顿。
   - **全局搜索彻底隐身**：挂载 FTSContactDataProvider、FTSContactSearchTask、FTSTopHitMgr 与 FTSMsgSearchTask，锁定状态下通过搜索框搜索密友名字、备注、微信号、群名称或聊天记录均完全隐身，无法被搜出。

2. **双入口无痕密码解锁（搜索框 + 添加朋友框）**
   - **微信首页搜索框解锁**：在微信首页顶部搜索框输入您设定的解锁密码（默认 123），无需按回车即可自动匹配解锁、清空输入并无痕返回首页，密友聊天立即原位恢复显示。
   - **添加朋友搜索框解锁**：支持在「添加朋友」页面的搜索输入框中输入解锁密码直接解锁，拦截网络搜人请求并自动退出。
   - **导航栏双击快捷切换**：支持双击微信首页顶部导航栏快速锁定或弹出密码框解锁。

3. **切后台 / 退回桌面 / 摇一摇自动隐藏**
   - **离开微信自动上锁**：无论是上滑退回桌面、呼出多任务后台切换卡片还是锁屏，一旦离开微信活跃界面，密友即自动上锁隐藏，再次进入微信时保持隐身状态。
   - **摇一摇隐藏密友**：开启「摇一摇隐藏密友」后，在微信任意界面轻轻晃动手机，即可伴随触觉震动反馈瞬间隐藏所有密友。

4. **聊天隐藏但顶部消息数量与角标正常显示**
   - **支持「显示消息角标」开关（默认开启）**：做到密友聊天会话在列表中隐身的同时，微信首页顶部的 微信(N) 未读消息总数、底部 Tab 角标及桌面图标角标依然**正常累加已隐藏密友的未读消息数**，既保护隐私又不错过重要消息。
   - 若手动关闭「显示消息角标」，锁定状态下密友的未读消息数将自动从顶部总数与角标中扣除。

5. **好友与群聊独立多选器 + 已选头像预览展开**
   - **严格分离好友与群聊**：「密友列表」仅展示纯好友（自动过滤群聊、公众号与系统号，支持 A–Z 右侧首字母索引与实时搜索）；「密群列表」聚合所有群聊供独立勾选。
   - **底部已选头像栏与展开管理**：勾选密友后底部实时横向展示已选好友/群聊的真实微信头像，点击左下角展开按钮可查看已选名单并一键单独取消。

6. **隐藏插件入口、通知伪装与音视频自动挂断**
   - **隐藏插件设置**：开启后，在密友锁定状态下连同「我 -> 设置 -> 伯虎助手」入口也会彻底隐身，唯有先输入密码解锁密友后才显示设置入口。
   - **后台通知伪装**：支持将后台收到的密友新消息通知伪装成 微信团队: [应用消息]（标题与内容均可自定义），并支持自定义个性通知铃声。
   - **音视频来电自动挂断与自动回复**：仅对密友生效，支持自动秒挂断或延时挂断（0–5 秒）密友打来的语音/视频通话，并可自动发送自定义回复内容（如：等下在忙）。

---

## ✨ 其他精简实用功能

- **全球虚拟定位（v1.4.0 新增，默认关闭）**：
  - 入口位于 **「我 → 设置 → 伯虎助手 → 虚拟定位」**，不创建任何悬浮窗；随密友「隐藏插件设置」联动隐身。
  - 全屏 `MKMapView` 选点 + `MKLocalSearch` / `MKLocalSearchCompleter` 全球地名搜索 + 用户主动触发的 OpenStreetMap Nominatim 兜底、手动输入 `纬度, 经度` 或地图链接（Apple / Google / 高德 / 腾讯 / 百度 / geo:），自动把 WGS-84 / GCJ-02 / BD-09 归一化为标准 WGS-84。
  - 中国大陆按多边形判定并做 GCJ-02 纠偏（配置与 `CLLocationManager` 注入层永远用 WGS-84，由微信原生管线处理国内偏移）；香港、澳门、台湾及海外任意地点零偏移。
  - 三种模式：**静止微漂移**（默认，3~8 秒随机周期缓漂 + 高斯抖动）、**区域随机漫游**（半径 20~2000 m 内非周期随机移动，`speed`/`course` 与实际位移一致）、**纯定点**（±0.3 m 极微噪声）。
  - 物理参数拟真：完整公开 `CLLocation` 构造器（`sourceInformation.isSimulatedBySoftware == NO`）、水平精度 5~14 m、垂直精度 4~10 m、海拔 ±0.4 m 微波动、时间戳恒为当前时间；切后台恢复不瞬移。
  - 常用地点收藏夹（最多 50 条，左滑删除、点击切换）与 >15 km 跨距瞬移确认提醒；Apple MapKit 原生底图 / 全球纯 WGS-84 瓦片（OSM / Esri）可切换。
  - 默认全部关闭：未开启时所有定位 Hook 第一行直接透传原 IMP；仅 Hook 公开的 `CLLocationManager` / `MKUserLocation`，不 Hook `-[CLLocation coordinate]`，不触碰微信私有定位类。
- **消息防撤回 + 不提示撤回内容开关**：
  - **默认显示撤回内容**：当好友或群成员撤回消息时，拦截撤回动作并在聊天中插入系统灰条，直接展示被撤回的具体文字内容（例如：[20:15:30] 已拦截 "张三" 撤回的消息：今晚八点开会；媒体消息提示 [图片]、[语音]、[视频] 等并保留原消息）。
  - **不提示撤回内容开关**：开启后仅提示撤回动作而不附带撤回的具体内容；自己主动撤回的消息不受影响，正常放行。
- **后台模糊特效**：切出微信呼出多任务后台卡片或退到后台时，自动同步覆盖全屏高斯模糊遮罩，回到微信前台时平滑淡出，防止他人窥屏。
- **滑动消息快速引用回复**：在聊天界面向左或向右轻滑任意消息气泡，伴随触觉反馈直接调起微信原生「引用」回复框，开关实时生效无需重启。
- **系统通话集成 (CallKit)**：微信语音与视频来电支持调起 iOS 系统原生电话接听界面。
- **语音与消息增强**：
  - **消息转发增强** & **语音消息转发**（长按语音气泡菜单支持「转发语音」）
  - **群聊 / 私聊语音自动转文字**
  - **隐藏朋友圈可见范围分组图标**

---

## 📝 更新日志 (Changelog)

### v1.4.0
- **新增**：全球虚拟定位（地图选点、全球地名搜索 + OSM 兜底、坐标/地图链接输入与 WGS-84 / GCJ-02 / BD-09 归一化、三种拟真运动模式、收藏夹、>15 km 跨距提醒、底图切换）。
- **新增**：`BHCoordMath` 纯 C 坐标数学核心、`Tests/BHLocationTests.m` 单测、`make test` / `make verify` 目标与 GitHub Actions（`macos-15`）自动构建校验。
- **兼容**：原有密友隐私保护、后台模糊、防撤回、消息/语音转发、语音转文字、快速引用等全部功能与既有配置保持向后兼容。

### v1.3.1
- **新增**：密友锁定状态下彻底屏蔽全局搜索结果（挂载 FTSContactDataProvider、FTSContactSearchTask、FTSTopHitMgr 与 FTSMsgSearchTask），搜名字、备注、微信号、群名或聊天记录均无法搜出已隐藏的密友与密群，解锁后立即恢复正常搜索。
- **修复**：重构「滑动消息快速引用回复」，基于 BaseMessageCellView 手势直接调起微信原生 onShowMsgReplyMenuItem: 引用逻辑，支持开关免重启实时生效。
- **文档**：补充真机界面预览截图与版本迭代记录。

### v1.3
- **优化**：插件正式更名为 **「伯虎助手」**，全面升级为 iOS InsetGrouped 圆角卡片式 UI、顶部状态总览卡片与彩色 SF Symbols 图标徽章。
- **优化**：消息防撤回默认提取并直接显示被撤回的具体消息内容（支持群聊剥离发送人前缀、引用卡片标题识别及多媒体类型识别），配合「不提示撤回内容」开关自由切换。

### v1.2
- **新增**：复刻「不提示撤回内容」开关，并支持自己主动撤回的消息正常放行。
- **修复**：重构并启用「后台模糊特效」，多任务卡片与退后台同步覆盖高斯模糊保护层。

### v1.1
- **适配**：全面适配最新版微信 MMContext 服务发现架构与 MainSessionMgr 会话管理机制，解决好友/群聊选人列表读取、密友会话隐藏与解锁原位恢复、通讯录与朋友圈同步隐身问题。
- **优化**：支持聊天隐藏状态下首页顶部未读消息总数 微信(N) 与角标正常累加显示。

---

## 🛠️ 自签注入与编译指南

### 方式一：直接使用编译好的动态库进行自签注入

1. 获取仓库 build/BHWeChatPlugin.dylib（或 Releases 页面下载最新 BHWeChatPlugin.dylib）。
2. 准备最新版微信砸壳 IPA 包，使用以下任意工具将 BHWeChatPlugin.dylib 注入并签名安装：
   - **自签工具（免越狱）**：轻松签 (ESign)、全能签 (GBox)、Sideloadly、牛蛙助手、AltStore、Feather 等（在「注入库 / 添加动态库」中选择 BHWeChatPlugin.dylib 注入即可）。
   - **巨魔 (TrollStore)**：使用 **TrollFools** 选择微信 App，直接注入 BHWeChatPlugin.dylib。
3. 打开微信 → 进入 **「我」→「设置」** → 在「切换账号」正上方点击 **「伯虎助手」** 即可进入配置。

### 方式二：从源码编译

环境要求：macOS + Xcode Command Line Tools（无需安装 Theos，开箱即编译）：

    git clone https://github.com/bohu6888/BHWeChatPlugin.git
    cd BHWeChatPlugin
    make clean && make
    codesign -f -s - build/BHWeChatPlugin.dylib

编译完成后，产物位于 build/BHWeChatPlugin.dylib。

可选的单测与依赖门禁（macOS）：

    make test      # 运行 BHCoordMathTests + BHLocationMotionTests（纯 C 核心）+ BHLocationTests.m（Objective-C 端到端）
    make verify    # file + otool -L 检查：arm64 dylib，仅系统库，禁止 libsubstrate / ellekit 等

---

## 📁 目录结构

    BHWeChatPlugin/
    ├── Makefile                                   # 纯 Clang 零依赖构建脚本 (arm64)
    ├── README.md                                  # 项目说明文档
    ├── LICENSE                                    # MIT 开源协议
    ├── screenshots/                               # 真机界面预览截图
    ├── build/
    │   └── BHWeChatPlugin.dylib                   # 最新预编译签名动态库 (v1.3.1)
    └── src/
        ├── BHPluginConfig.h / .m                  # 全局配置持久化与 MMContext 跨版本服务获取
        ├── BHWeChatTweak.m                        # 核心 Hook 逻辑 (密友/搜索过滤/防撤回/快速引用/后台模糊等)
        ├── BHSettingsViewController.h / .m        # 「伯虎助手」主设置页 (卡片化 UI)
        ├── BHSessionBoxViewController.h / .m      # 密友功能设置中心
        ├── BHFriendSelectViewController.h / .m    # 好友/群聊独立多选器与底部已选头像展开栏
        ├── BHGroupSelectViewController.h / .m     # 群聊选择器组件
        ├── BHMiyouListViewController.h / .m       # 密友/密群名单管理视图
        ├── BHNotificationSettingsViewController.h / .m # 密友通知伪装与铃声设置
        ├── BHHookUtils.h                          # Objective-C Runtime Method Swizzling 工具
        ├── BHCoordMath.h / .c                     # 纯 C 坐标数学核心（大陆多边形 / GCJ-02 / BD-09 / 位移 / 方位角）
        ├── BHLocationMotion.h / .c                # 纯 C 运动核心（三种模式状态机 / 随机 / 抖动 / 精度），可本机单测
        ├── BHCoordTransform.h / .m                # 坐标转换包装 + 坐标文本 / 地图链接解析
        ├── BHLocationEngine.h / .m                # 虚拟定位引擎（持锁调用 BHLocationMotion 并封装 CLLocation）
        ├── BHLocationHook.h / .m                  # CoreLocation / MapKit 定位 Hook（热开关、重入守卫、内部白名单）
        ├── BHLocationSettingsViewController.h / .m # 虚拟定位设置页
        ├── BHMapPickerViewController.h / .m       # 地图选点 / 搜索 / 坐标输入 / 底图切换
        └── WeChatHeaders.h                        # 微信逆向头文件声明
    ├── Tests/BHLocationTests.m                    # macOS 单测（make test）
    └── .github/workflows/build.yml                # GitHub Actions macos-15：test → build → verify → artifact

---

## ⚠️ 免责声明 (Disclaimer)

1. **学习与研究目的**：本项目（伯虎助手 BHWeChatPlugin）仅供 iOS 逆向工程学习、Objective-C Runtime 技术研究与个人安全测试交流使用，**严禁用于任何商业用途、灰黑产或非法用途**。
2. **合规使用风险自担**：使用第三方插件或自签客户端可能违反腾讯《微信软件许可及服务协议》。请勿在重要生产账号或涉及资金安全的场景中滥用，因使用本项目所导致的任何账号限制、数据丢失或其他一切直接与间接损失，均由使用者本人自行承担，项目作者与贡献者概不负责。
3. **知识产权声明**：微信（WeChat）系腾讯公司（Tencent）的注册商标及著作权产品；本项目致敬并参考了老猫（25mao）微信助手的设计思路，所有源码均以 MIT 协议开源分享，请在下载或参考后的 **24 小时内** 自行删除相关测试产物。
