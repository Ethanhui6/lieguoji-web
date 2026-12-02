# 列国纪 v16.2.0 → v17.0.0 全栈性能演进基线账本

基线起点：`v16.1.0` (Build 202, commit `051f3fb2`)

## 1. 基线定量指标（v16.1.0 实测/源码审计实锤）

| 维度 | v16.1.0 基线 | 瓶颈根因 | v17.0.0 目标 |
| :--- | :--- | :--- | :--- |
| CI 日常小版本出包耗时 | `archive` 16m36s / 全套 32m–42m | 每次冷装 `xcodegen` + 无 DerivedData / SwiftPM 缓存 | **4–6m**（降 ≥65%） |
| SwiftUI 主线程广播源 | 88 视图观察单体 `GameModel`（76 `@Published`），全 App 154 `@Published` | 每次 RTT/FrameKB/加载进度/状态微变触发全树 `objectWillChange` | `@Observable` 细粒度隔离，高频广播降 **≥80%** |
| 开局剧本加载页 UI | 400px 缩略图无裁剪 `scaledToFill()` 放大 11× + 30Hz `TimelineView` | 糊屏 + `ZStack` 被撑宽至 ~1500pt 致右上角错乱 + 建世期空转重绘 | 高清宣纸典籍画心 + 0 错乱 + 0 30Hz 空转 |
| 剧本真实载入时间 | 10–25s 串行冷建世 + 10MB 冷上传云服 | 重复生成地形/4200城匹配/路网/全图矢量 + 冷上传 `LGC2` | **≤1.5–3s**（预烘焙静态缓存 + 渐进上屏 + 0MB 握手） |
| 联网军队行军流畅度 | 逐帧 `(x, y)` 坐标推送 + 撞尾急刹车 | 服务端算日 ~244ms 抖动触发 `evalT >= last.t` 减速急停→猛蹿 | **航路参数化 120Hz 本地自主推进**，行军流量降 **≥80%** |
| 战火/天气渲染层 | 64 处 `CAShapeLayer`/`CAEmitterLayer`/`CAGradientLayer` 叠在 Metal 上 | CoreAnimation 离屏合成与 `CGPath` 主线程重建打断 120Hz | **100% 纯 Metal GPU Instanced Shader** |
| Metal 场景绘制 | CPU 逐帧顶点拼接 + 单缓冲同步 | 缺少三缓冲环状显存、全要素 GPU Instancing 与 3 级 LOD | 三缓冲 + 48B Instance 单 Draw Call + 视锥剔除 |
| 核心推演引擎（835 州/日） | 244–315 ms/日（4C4G VPS），3,955 处 `JS` 动态查表 | `class JS` 字符串字典查表 + ARC 堆分配 + 逐团 A* + 91 处全局静态态阻碍并行 | **`WorldSoA` + 流场寻路 + 多核并行 ≤10ms/日（25×+）** |
| JSON 序列化热点 | 63 处 `JSONDecoder` 调用 | 详情面板与指令仍走大 JSON + 云服单锁 `engineLock` | **`LGB3` 全二进制直传 + 云服 v20 无锁双缓冲** |

## 2. 逐版本实绩记录

- **v16.2.0 (Build 203)**：CI 增量缓存落地（DerivedData/SwiftPM/xcodegen）；引入 iOS 17 `@Observable` 4 大隔离 Store，斩断 RTT/FrameKB/开局加载进度触发的全屏 88 视图 `objectWillChange` 风暴；彻底重做高清剧本开卷屏（缩略图 400→720px，像素 3.24×，彻底根除右上角布局撑爆与 30Hz 加载空转）；清剿 56 项 UI/安全区/除零/生命周期真实 Bug。
- **v16.3.0 (Build 204)**：彻底解除 `NativeHost.create`/`open` 10MB 云服上传开局阻塞；实装官方历史剧本 Apple 原生 LZFSE 磁盘快照秒载缓存（再次进图跳过 100% 地形/4200 城/路网重建，加载降 ≥70%–85%）；`MapLayers.prepare` 升级 10 路全核并发并预建河流与卷轴装裱；强制展卷由 4.8s 精简至 1.5s 且轻触秒跳过；新增纯 Metal `gpuFxPipeline`（单 Draw Call Instanced 战火/围城/封锁/登陆/闪光）与 `gpuWeatherPipeline`（零缓冲全屏四季大气），全面停机 CoreAnimation 粒子与离屏合成层（大战与天气帧耗时降 ≥60%）；清剿 54 项真实缺陷（累计 110 项）。
- **v16.4.0 (Build 205)**：实装**航路参数化 120Hz 本地航位推演（Path-Parametric Dead Reckoning）**全链路（`NativeView` 路线契约 + `LGB2` 紧致编码 + `EngineService` 4 日同轨静音压缩 + `MapRenderer.PathMotionState` 120Hz 弧长滑行与无回拉对时），彻底消灭联网军队一卡一卡、行军带宽降 **≥80%**、选军画线 0ms 秒出；`MapBufferPool` 升级 3-Slot Triple-Buffered Ring Pool；新增世界空间军团/军牌视锥裁剪（近景 GPU 顶点降 60%–85%）；修复 `v16.3.0` `MapLayers.prepare` 编译错误及 55 项真实协议/渲染/内存缺陷（累计 165 项）。CI 增量缓存实测已将 `archive` 耗时从 23m38s 砍半至 ~12m。
- **v16.5.0 (Build 206)**：引入 `WorldSoA` 扁平连续内存核心内核（`ContiguousArray` + CSR 邻接表 + O(1) `UInt64` 位图交战/军事通行矩阵）贯穿 `Daily`/`RunWindow`/`ArmyTactics`/`Armies`；升级真实多跳陆海后勤补给 BFS（单国 <0.02ms，涵盖走廊延伸/海港中继/寒冬荒漠围城损耗/包围圈断粮）；`JSValue` 实装基础类型驻留池与 O(N) `deepCloned()`（深拷贝 5×–10× 提速）；消灭 `Armies.muster` O(N·P·A) 热点（>20× 提速）与 `RunWindow.advance` 每 20 帧字符串印记分配；清剿 55 项核心模拟真实缺陷（累计 220 项）。
- **v16.6.0 (Build 207)**：`TravelGraph` 实装实例私有线程安全 `FlowFieldStore`（清零跨世界全局 `scratchPool`）、单源反向州级 Dijkstra 流场 LRU（64 项，全图 <0.03ms）与细粒度路线 LRU（384 项，含不可达负缓存与每 4 格后缀子路径复用），配合 `ArmyOrders` 64 位策略指纹将百团混战寻路耗时再降 **≥70%**；实装每日连通海域制海权、海峡咽喉截杀、护航缩放反击与 `CombatReader` 量化近海舰炮岸轰；`Naval.issueOrders` 接入 `WorldSoA` + 预分桶消除 O(Ports×Armies) 与 O(Ports×Fleets×ManualFleets) 热点；清剿 55 项寻路/海战/两栖真实缺陷（累计 275 项）。
- **v16.7.0 (Build 208)**：新增 `ParallelEngine` 确定性多核并行引擎与 `WeakBox<T>`；重构 `WarCouncil.CouncilContext` 为纯值只读快照（单次构建 835 州人口/围城/首都/突出部/`WorldSoA`，消除 N×835 重复扫描）并由 `ArmyOrders` 多核并发解算交战国战略计划（战区规划提速 **≥65%**）；全仓 14 个核心模块清零 `ObjectIdentifier` 地址复用隐患与无锁全局字典竞态；大战略 AI 实装钳形合围断颈、动态 6 国反霸包围网、胜战防碎疆飞地合并与战时奇观财政纪律；清剿 60 项并发/AI/和约/外交真实缺陷（累计 335 项）。
- **v16.8.0 (Build 209)**：升级协议至 `LGB3` 零 JSON 全二进制（消除 `StaticTail` 关键帧 JSON 编解码，尾段降 ~80%、解码快 ~12×），全部 71 项玩家指令回包全二进制直传（单次指令带宽降 >90%），`WireCodec` LZ4 解压升级 `memcpy` 快路径提速 3×–5×；云服升级 `lieguoji-server/v20` 引入无锁双缓冲 `SnapshotVault`（31 项只读面板查询同修订 <0.02ms 零 `engineLock` 命中）与弱网拥塞关键帧自愈；客户端实装 0ms 乐观行军/出航路线回显；清剿 55 项协议/网络/并发真实缺陷（累计 390 项）。
- **v16.9.0 (Build 210)**：引入 `LGJ v3` LZ4 流式压缩存档（`saveCompressed()`，66MB 存档压至 ~8–11MB，磁盘省 85%、`lastWorld` 常驻内存直降 ≥80%）；`MapTileStreamer` 与 `BundleArt` 按物理内存动态分档显存/贴图上限（4GB iPhone 瓦片显存直降 58%）并接入全套低内存/后台驱逐回调；实装全球特产垄断溢价、战时封锁贸易窒息、战时重债通胀、战乱难民迁徙、药材抗疫与权臣藩镇抗命；清剿 55 项存档/内存/经济/世家/叛乱真实缺陷（累计 445 项）。
- **v16.10.0 (Build 211)**：解耦 `isMotionAnimating` 与 `hasActiveGPUFx` 根治暂停态 60–120Hz 空转耗电，实现暂停 0 FPS / 0% GPU 真休眠（暂停功耗降 >90%）、氛围特效 15–30Hz 降频与系统温控/低电量实时通知联动；实装铁路战略机动、现代制空行军遮断与重炮要塞破防三大时代战争规则；实装环形编年史 2200 条容量上限杜绝 500 年超长局膨胀；升级 RTS 稳定 ID 战区多选、一键「全选/全停」与 0ms 乐观多军路线回显；清剿 55 项真实缺陷（累计突破 500 项！）。
- **v17.0.0 (Build 212 · 万邦大典)**：全 17 条 Metal 管线接入 `MTLBinaryArchive` 磁盘二进制缓存（二次冷启管线构建 250–450ms → <10ms），`MetalLabelRenderer` 管线跨世界复用；Release 构建启用 Whole-Module Optimization + `LLVM_LTO: YES_THIN` + `DEAD_CODE_STRIPPING`；全仓 `LieguojiCore` 27 文件剩余 107 处 `optionalNumber.map(Int.init)` NaN 强转彻底归零，移除 `DiplomacyBridge` 全部 7 处强制解包，修复 Swift 5.10 编译与 CI 缓存链接缺陷；清剿 69 项真实缺陷（**十版累计清零 569 项真实缺陷**），经 Linux Swift 全量单测与 macOS Xcode Release IPA 完整验收！
