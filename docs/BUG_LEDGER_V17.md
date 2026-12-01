# 列国纪 v16.2.0 → v17.0.0 全库真实缺陷清零台账

目标：系统性清剿全栈 500+ 项真实根因缺陷（每版真实修复 50+ 项，逐条对应源码位置与根因，绝不凑数）。

---

## 第一批：v16.2.0 (Build 203) — UI 布局 / 加载页 / 生命周期 / 除零 / 安全区 / 性能重绘（56 项）

### A. 剧本进入加载页与选图 UI（12 项）
- [x] `BUG-001` `TitleViews.swift`: `LaunchingBackdropView` 将 400px 缩略图无约束 `scaledToFill()` 拉伸 11× 铺满屏幕，画面严重模糊如马赛克
- [x] `BUG-002` `TitleViews.swift`: `LaunchingBackdropView` `ZStack` 内 `scaledToFill()` 未限制 frame 与 `.clipped()`，竖屏撑爆父容器宽度至 ~1500pt 导致右上角标签与卡片飞出错位
- [x] `BUG-003` `TitleViews.swift`: `LaunchingBackdropView` 顶部硬编码 `.padding(.top, 58)` 未遵循灵动岛/横屏安全区，与顶部状态/退出钮发生重叠碰撞
- [x] `BUG-004` `TitleViews.swift`: `LaunchingBackdropView` 使用 30Hz `TimelineView(.animation)` 持续重绘全屏呼吸动画，建世高负载阶段抢占主线程 CPU
- [x] `BUG-005` `TitleViews.swift`: `FoundingView` 筹算阶段缺少即时取消返回入口，必须干等 20 秒才出现「放弃，回标题」按钮
- [x] `BUG-006` `TitleViews.swift`: `FoundingView` 进度卡 30Hz `TimelineView` 高频重绘无必要地争抢建世主线程时间片（降频为 10Hz）
- [x] `BUG-007` `TitleViews.swift`: `TitleView.onDisappear` 误取消刚刚触发的 `pendingLaunchTask`（`phase` 切 `.founding` 即销毁 `TitleView`），高概率引发开局任务中途被取消卡死
- [x] `BUG-008` `TitleViews.swift`: 快速连点「生成地图 / 开始剧本」缺少重入锁，可能并发启动两次建世协程
- [x] `BUG-009` `TitleViews.swift`: `terrainCard` 中 `previousTerrain`/`terrain` 使用 `scaledToFill()` 置于 `ZStack` 未用 `Color.clear.overlay` 隔离固有尺寸，窄屏/横屏切换偶发撑宽
- [x] `BUG-010` `HistoricalWorkshopViews.swift`: `HistoricalThumbnailCache.renderScenario` 仅 400px 宽，在 3× Retina 屏上显示模糊（升级至 720px 高清）
- [x] `BUG-011` `HistoricalWorkshopViews.swift`: `HistoricalScenarioThumb` 内 `scaledToFill()` 未用 `Color.clear.overlay` 隔离固有宽度，极端尺寸下可能挤偏右上角地域胶囊
- [x] `BUG-012` `HistoricalWorkshopViews.swift`: `HistoricalScenarioCard` 左下角纪年/时代/开战胶囊与右上角地域胶囊在窄屏大字号下缺少 `minimumScaleFactor` 保护易折行截断

### B. 废弃 `UIScreen.main` 横竖屏错位与错频缺陷（11 项）
- [x] `BUG-013` `PaperUI.swift:1673`: `SheetTopSafeClearance` 回退使用 `UIScreen.main.bounds`，分屏/旋屏时取到旧方向尺寸导致安全区误判
- [x] `BUG-014` `ReplayOverlay.swift:1342`: 回放势力对比卡使用 `UIScreen.main.bounds.width`，横竖屏旋转后卡片宽度滞后或溢出屏幕
- [x] `BUG-015` `MapEffects.swift:238`: 战报飘字 `CATextLayer.contentsScale` 依赖 `UIScreen.main.scale`
- [x] `BUG-016` `MapEffects.swift:381`: 装备代差徽章 `CATextLayer.contentsScale` 依赖 `UIScreen.main.scale`
- [x] `BUG-017` `MapView.swift:798`: `MTKView` 初始化 `contentScaleFactor` 依赖 `UIScreen.main.scale`
- [x] `BUG-018` `MapView.swift:976`: 抽屉收起恢复刷新率依赖 `UIScreen.main.maximumFramesPerSecond`
- [x] `BUG-019` `MapView.swift:1751`: `CADisplayLink` 同步 MTK 刷新率依赖 `UIScreen.main.maximumFramesPerSecond`
- [x] `BUG-020` `MapView.swift:2103`: 设置变更刷新率上限依赖 `UIScreen.main.maximumFramesPerSecond`
- [x] `BUG-021` `MapView.swift:2109`: 设置变更分辨率缩放依赖 `UIScreen.main.scale`
- [x] `BUG-022` `MapView.swift:3156`: 军队血条像素对齐计算依赖 `UIScreen.main.scale`
- [x] `BUG-023` `MapView.swift:3216`: 军队人数 `CATextLayer.contentsScale` 依赖 `UIScreen.main.scale`

### C. SwiftUI 广播风暴与状态同步缺陷（12 项）
- [x] `BUG-024` `GameModel.swift`: `remoteRTTMs` 挂在 `@Published` 上，每次云服延迟波动 1ms 即广播全屏 88 个 `@ObservedObject` 视图重绘
- [x] `BUG-025` `GameModel.swift`: `remoteFrameKB` 挂在 `@Published` 上，每次推流单帧体积变化 0.05KB 即触发全屏 88 个视图 SwiftUI diff
- [x] `BUG-026` `GameModel.swift`: `remoteConnectionDetail` 挂在 `@Published` 上，连线状态文案变化触发无关地图与面板重绘
- [x] `BUG-027` `GameModel.swift`: `launchingBackdrop` / `generationNote` 挂在 `@Published` 上，建世步骤推进触发所有挂起视图树重算
- [x] `BUG-028` `GameModel.swift`: `hudClock` 缺失，日期/月份/战争数/世界紧张度跳动迫使 `GameTopBar` 整体重建
- [x] `BUG-029` `GameModel.swift`: `publishState` 的 `DispatchQueue.main.asyncAfter` 无世代号取消机制，世界切换/回标题后旧节流闭包仍会误发一次 `objectWillChange`
- [x] `BUG-030` `GameModel.swift`: 切换世界 `cancelGeneration()` 未重置 `hudClock`/`launchStore`/`launchTask`，新旧世界状态可能残留串联
- [x] `BUG-031` `GameView.swift`: `GameOnlineSignalPill` 直接订阅整个 `GameModel`，推演每一天都重算网络信号视图
- [x] `BUG-032` `GameView.swift`: `GameTopDateCapsule` 监听整棵 `GameModel`，网络延迟跳动导致日期栏无意义重绘
- [x] `BUG-033` `GameView.swift`: `GameTransportPill` 监听整棵 `GameModel`，与播放/倍速无关的状态变更频繁重绘倍速五格指示器
- [x] `BUG-034` `GameView.swift`: `GameReconnectBanner` 监听整棵 `GameModel`，且未同步显示隔离后的实时重连尝试计数与当前锁定天数
- [x] `BUG-035` `GameModel.swift`: `lastHandledNukeDay` 为 `@Published` 但并无 SwiftUI 视图直接观察，核爆帧白白触发全树广播

### D. 除零 / NaN / 数组越界 / 异步生命周期安全缺陷（21 项）
- [x] `BUG-036` `NationSheet.swift:2110`: `Double(ot.troops) / Double(myTroops)` 在本国兵力为 0（刚被歼灭或纯空城）时除零生成 `Inf`/`NaN`
- [x] `BUG-037` `PaperUI.swift:1633`: 天下前三强占比 `Double(total)` 在异常空地图 `total == 0` 时引发 `Int(NaN)` 运行时崩溃
- [x] `BUG-038` `WorldSheets.swift:976,989`: 疆域占比条与百分比 `total` 未做 `max(1, total)` 防护，空图时除零崩溃
- [x] `BUG-039` `ReplayOverlay.swift:1304,1333`: 回放疆域份额 `totalProvinces` / `maxCount` 缺 `max(1, ...)` 保护，空帧触发 `Int(NaN)` 崩溃
- [x] `BUG-040` `HistoricalWorkshopViews.swift:1765`: 势力分布环形排布 `Double(targetCount)` 缺 `max(1, targetCount)` 保护
- [x] `BUG-041` `CrashBreadcrumb.swift:117`: `DispatchQueue.main.asyncAfter` 无取消令牌，反复连点复制导致状态提前重置闪烁
- [x] `BUG-042` `ReplayOverlay.swift:816`: 节点回溯弹窗关闭后的 `DispatchQueue.main.asyncAfter` 未校验页面是否已退出回放，退出瞬间弹出幽灵确认框
- [x] `BUG-043` `MapEffects.swift:925`: `once(_:after:remove:)` 延迟移除闭包强捕获 `self` 且未校验特效层世代号，切世界后旧定时器可能误删新世界同名图层
- [x] `BUG-044` `MapEffects.swift:918`: `retire(_:)` 淡出动画未做 `CALayer` 空父级检查与残留动画清理
- [x] `BUG-045` `ArmySheets.swift:158`: 将领肖像 `scaledToFill()` 改为安全容器裁剪防异常非方形图撑破标题行
- [x] `BUG-046` `HistoricalEventModal.swift:671`: 事件横幅 `scaledToFill()` 改用 `Color.clear.overlay` 防止极端宽图撑爆弹窗宽度
- [x] `BUG-047` `GameModel.swift:2644`: 战斗代差比较中 `leftPower`/`rightPower` 缺少 `.isFinite` 检查，异常非有限浮点可格式化出 `代差×nan`
- [x] `BUG-048` `GameModel.swift:2019`: 战损飘字坐标汇总缺少 `.isFinite` 过滤，异常坐标会导致 `CATextLayer` 坐标崩溃
- [x] `BUG-049` `GameModel.swift:1800`: `stats.frameKB` 缺少 `.isFinite` 检查，可能将 `NaN` 写入网络遥测显示
- [x] `BUG-050` `GameModel.swift:2025`: `Int(exactly: ...)` 在浮点异常时跳过合理区间，改用有限值夹紧确保海战损毁飘字准确
- [x] `BUG-051` `GameModel.swift:2152`: 季节相位计算在极端异常月日下增加安全边界钳位，防止传给 Metal Uniform 非法负相位
- [x] `BUG-052` `GameModel.swift:1985`: `stepInterval` EMA 平滑缺少 `.isFinite` 保护，防止极罕见系统时钟跳变污染插值步长
- [x] `BUG-053` `GameView.swift:424`: `locate(army:)` 定位镜头增加有效地图坐标范围保护，防止飞镜到 NaN/越界虚空
- [x] `BUG-054` `GameView.swift:278`: `toast` 自动消失任务在连续弹出时偶发被旧 `toastSerial` 误清
- [x] `BUG-055` `TitleViews.swift:31`: `SplashView.finishNow` 的延迟任务在视图提前销毁时未取消
- [x] `BUG-056` `OnlinePlatform.swift:1884`: 分片下载进度 `totalBytes` 未加 `max(1, totalBytes)` 与 `.isFinite` 防护

---

## 第二批：v16.3.0 (Build 204) — 地图载入提速 / 纯 Metal GPU 特效与天气 / 渲染边界安全（54 项，累计 110 项）

### A. 剧本载入耗时与并发管线缺陷（18 项）
- [x] `BUG-057` `NativeHost.swift`: `create()` 返回前同步 `await uploadCompactWorldToRemote` 阻塞等待 10MB 上传云服，严重拖长进图耗时
- [x] `BUG-058` `NativeHost.swift`: `open()` 返回前同步阻塞上传 10MB 世界到云服，读档/缓存命中进图也被弱网拖卡
- [x] `BUG-059` `NativeHost.swift`: 后台云同步缺少 `worldId + revision` 双世代校验，快速切换世界时旧上传失败可能误断新世界云链路
- [x] `BUG-060` `GameModel.swift`: 重复进入同一官方历史剧本每次从零重建地形/4200 城/家族/路网，缺乏磁盘快照复用
- [x] `BUG-061` `ScenarioSnapshotCache.swift`: 磁盘缓存需校验 magic 头与长度上限并支持损坏自动清理自愈
- [x] `BUG-062` `ScenarioSnapshotCache.swift`: 缓存文件需使用原子临时文件写入避免中途强杀 App 留半截脏文件
- [x] `ScenarioSnapshotCache.swift`: `BUG-063` 缓存目录需按访问时间 LRU 限制最多 12 份，防止长期游玩膨胀占用手机空间
- [x] `ScenarioSnapshotCache.swift`: `BUG-064` 缓存键需包含分辨率档位/史实路线/事件主导权/叛乱模式/外交开局，防止不同配置串用快照
- [x] `BUG-065` `MapLayers.swift`: `MapLayers.prepare` 单线程串行构建 8 大地图图层，浪费 iPhone 多核算力拖慢进图
- [x] `BUG-066` `MapLayers.swift`: 多核并发前若未先预热 `boundaries`/`coast`，并发线程会竞争锁重复计算拓扑边界
- [x] `BUG-067` `MapRenderer.swift`: `stylizedRiverMesh` 在主线程 `MTKView` 初始化时同步计算，拉长首次进图主线程卡顿
- [x] `BUG-068` `MapRenderer.swift`: `scrollFrame` 装裱画框网格在主线程 `MapRenderer.init` 同步构建，应并入后台 `Prepared`
- [x] `BUG-069` `LieguojiApp.swift`: 启动标题页期间未预热 `NativeHost.loadCreationInputs()`，导致首次点进剧本触发同步大文件磁盘冷读
- [x] `BUG-070` `GameModel.swift`: `rise(epoch)` 不可操作强制展卷时长 4.8s 过长（精简为 1.5s）
- [x] `BUG-071` `TitleViews.swift`: `FoundingView` 仅允许点击小胶囊跳过展卷，改为轻触屏幕任意位置即可秒进地图
- [x] `BUG-072` `GameModel.swift`: 剧本缓存命中后若规则开关与快照有差异需同步重刷 `enableAppRules`/`applyNewWorldWarRules`/`setRebelMode`
- [x] `BUG-073` `GameModel.swift`: 缓存命中路径进局后禁止重复再写一遍同一快照造成无谓磁盘 I/O
- [x] `BUG-074` `NativeHost.swift`: 创建新世界时提前构造并持有 10MB `lastWorld` 字符串字节副本抬高进图内存峰值

### B. CoreAnimation 特效/天气瓶颈与纯 Metal GPU 化缺陷（22 项）
- [x] `BUG-075` `WeatherOverlay.swift`: 2 个全屏 `CAEmitterLayer` + `CAGradientLayer` + `SpriteSheetLayer` 叠在 `MTKView` 上导致持续离屏合成掉帧
- [x] `BUG-076` `MapEffects.swift`: 混战期间每处交战创建多层 `CALayer`/`CAAnimationGroup` 导致主线程 `CATransaction` 尖峰
- [x] `BUG-077` `MapEffects.swift`: 围城进度圈依赖 CoreAnimation `CAShapeLayer.strokeEnd` 动画频繁重建路径
- [x] `BUG-078` `MapEffects.swift`: 海港封锁警戒圈在 UIKit 图层树反复创建旋转子层
- [x] `BUG-079` `MapEffects.swift`: 两栖登陆波浪动画叠加离屏图层导致缩放期间掉帧
- [x] `BUG-080` `MapEffects.swift`: 战区爆闪 `flashLayers` 频繁插拔子层导致主线程抖动
- [x] `BUG-081` `MapRenderer.swift`: 缺少独立 GPU Instanced 战火/围城/封锁/登陆渲染管线
- [x] `BUG-082` `MapRenderer.swift`: 缺少零顶点缓冲 GPU 全屏四季大气着色器管线
- [x] `BUG-083` `MapRenderer.swift`: `isAnimating` 未纳入 `hasActiveGPUFx`，导致纯 GPU 战火/雨雪在无军队移动时停帧静止
- [x] `BUG-084` `MapView.swift`: `syncWeather` 在拖动/缩放/弹窗打开时未同步关闭 GPU 天气导致背景白算片元
- [x] `BUG-085` `MapView.swift`: `syncWeather` 在抽屉盖住地图 (`mapFrozenForSheet`) 时未同步冻结 GPU 天气
- [x] `BUG-086` `MapView.swift`: 更新 `controller.effects` 时未同步唤醒 Metal `startLink()` 驱动 GPU 战火动画
- [x] `BUG-087` `MapRenderer.swift`: `setGPUEffects` 需过滤 `NaN`/`Inf` 战火/围城/封锁/登陆/闪光坐标，防止破坏顶点变换
- [x] `BUG-088` `MapRenderer.swift`: `setGPUEffects` 围城进度值需夹紧至 `[0.05, 1.0]` 并校验 `.isFinite`，防止片元弧度除零
- [x] `BUG-089` `MapRenderer.swift`: `releaseResources()` 卸载世界时需同步释放 `gpuFxPool`/`gpuFxBuffer` 并清零天气态防跨世界残影
- [x] `BUG-090` `MapRenderer.swift`: `gpuFxFragment` 丢弃 `r > 1.0` 外片元与极低透明度片元，减少 GPU 填充率带宽浪费
- [x] `BUG-091` `MapRenderer.swift`: `gpuWeatherFragment` 对 `viewport` 施加 `max(64.0)` 下限防护，防止 0 宽视口引发片元除零
- [x] `BUG-092` `MapRenderer.swift`: `setGPUWeather` 通过显式 `reduceMotion` 参数接入无障碍减弱动态效果，避免非 `@MainActor` 访问 UIKit 全局态警告
- [x] `BUG-093` `MapRenderer.swift`: `gpuFxInstance` 结构体严格按 48 字节对齐（零 padding 错位），保证 Swift 与 MSL 内存布局 100% 吻合
- [x] `BUG-094` `MapRenderer.swift`: `GPUWeatherUniforms` 严格按 32 字节对齐，保证风向与视口向量零错位
- [x] `BUG-095` `MapRenderer.swift`: `gpuFxVertex` 图标像素半径按 `clamp(u.iconZoom, 0.70, 1.45)` 约束，杜绝极限缩放下特效过巨遮图
- [x] `BUG-096` `MapRenderer.swift`: `setGPUEffects` 使用确定性 FNV-1a 相位种子取代随机相位，杜绝刷新帧时火星/波纹跳变闪烁

### C. 矢量网格与海面纹理边界防护缺陷（14 项）
- [x] `BUG-097` `MapRenderer.swift`: `uploadSea()` 未校验 `seaMask.count == seaWidth * seaHeight`，释放瞬态资源后重绘可能越界
- [x] `BUG-098` `MapRenderer.swift`: `uploadSea()` 未校验 `recolorSea` 返回字节长度即调用 `sea.replace(...)`，异常尺寸存在越界写风险
- [x] `BUG-099` `MapLayers.swift`: `ColoredMesh.vertex` 未过滤 `NaN`/`Inf` 坐标，单点异常可污染整张 Metal 矢量缓冲
- [x] `BUG-100` `MapLayers.swift`: `ColoredMesh.vertex` 未夹紧 `alpha` 到 `[0, 1]`，超界透明值引发混合异常
- [x] `BUG-101` `MapLayers.swift`: `ColoredMesh.fill` 未校验 `earClip` 返回索引在 `0..<count` 内，退化多边形存在越界风险
- [x] `BUG-102` `MapLayers.swift`: `ColoredMesh.fill` 少于 3 顶点时仍进入耳切函数做多余计算
- [x] `BUG-103` `MapLayers.swift`: `ColoredMesh.segment` 极短线段（`length <= 1e-6`）触发浮点下溢法线失真
- [x] `BUG-104` `MapLayers.swift`: `ColoredMesh.segment` 未校验 `width > 0 && width.isFinite`
- [x] `BUG-105` `MapLayers.swift`: 并发 `prepare` 中各图层未隔离写入临界区（已加 `NSLock` 严格写同步）
- [x] `BUG-106` `MapRenderer.swift`: `gpuFxBuffer` 在空特效时未及时清空导致旧战火残留在已平息战区
- [x] `BUG-107` `MapRenderer.swift`: `gpuFxPipeline` 仅在 `stage >= 0.96` 后绘制，避免展卷开局动画期间战火提前浮现穿帮
- [x] `BUG-108` `MapRenderer.swift`: `gpuWeatherPipeline` 仅在 `stage >= 0.98` 后绘制，避免开卷未完成时雪花盖住宣纸
- [x] `BUG-109` `MapRenderer.swift`: `gpuFxPool` 每次绘制记录 `recordRead(in: buffer)`，杜绝 CPU 覆写 GPU 在读实例缓冲产生闪烁
- [x] `BUG-110` `MapEffects.swift`: 开启纯 Metal 核心特效后自动清空旧 `battleLayers`/`siegeLayers`/`flashLayers`/`blockadeLayers`/`landingLayers` 释放显存

---

## 后续批次规划（v16.4.0 → v17.0.0 持续追加 400+ 项）
- **v16.3.0**: 地图加载管线 + CoreAnimation 特效/天气全 Metal 化（目标 50+ 项）
- **v16.4.0**: 航路参数化 120Hz 行军同步 + Metal GPU Instancing/三缓冲/LOD（目标 50+ 项）
- **v16.5.0**: Native SoA 推演内核 + 真实后勤补给线（目标 50+ 项）
- **v16.6.0**: HPA*/流场寻路 + 制海权两栖（目标 50+ 项）
- **v16.7.0**: 多核并行清零全局静态状态 + 大战略 AI（目标 50+ 项）
- **v16.8.0**: `LGB3` 零 JSON 协议 + 云服 v20 无锁双缓冲（目标 50+ 项）
- **v16.9.0**: 真实经济贸易/人口难民/派系 + `LGJ v3` 内存腰斩（目标 50+ 项）
- **v16.10.0**: 时代代差 + RTS 多选操控 + 低发热护航（目标 50+ 项）
- **v17.0.0**: `.metallib` 预编译 + LTO + 全仓缺陷终极清零验收（目标 50+ 项）
