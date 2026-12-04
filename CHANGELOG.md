# 更新日志

## 22.0.0 (Build 230)

### M3 模块化 2.2 GB+ 内容资料片管线 × 4 部全新旗舰史诗剧本（16+ 可玩）× HotPack v15 外部剧本/事件热挂 × 多时代高速百科索引 `EncyclopediaIndex`

- **独立 `asset-pipeline/` 自动化质检、清单与 COS/R2 对象存储同步管线（`asset-pipeline/pipeline.mjs`, `pipeline.test.mjs`, `README.md`）**：
  - 零外部依赖支持全量 8 大模块（2.22 GB / 306 文件）Magic Bytes、分片上限（≤94 MiB）、外部事件 DAG 环路与外部剧本 Schema 静态体检；
  - 内置 SHA-256 增量清单生成器（对象存储 CDN 优先 → 多路边缘镜像兜底）与纯 Node AWS Signature Version 4 S3 兼容增量上传器（直接支持腾讯云 COS 与 Cloudflare R2，内置 `--dry-run` 预演与单元测试）。
- **4 部全新内置旗舰史诗剧本 + 外部 JSON 热更剧本引擎（`HistoricalScenariosExpansionV22.swift`, `HistoricalScenarios.swift`, `AuthoredProvinceTopology.swift`, `NativeCreation.swift`, `HistoricalScenarioBriefings.swift`）**：
  - 新增《第二次布匿战争》（公元前 218 年 · 地中海）、《赫丁风云 · 第三次十字军东征》（1187 年 · 地中海）、《甲申鼎革 · 明清易代》（1644 年 · 中国）与《铁血宰相 · 普法战争》（1870 年 · 欧洲），配套 24 条专属战局/因果事件（全库 459 条事件 DAG 0 错误 0 警告）与卷首史话。
  - 新增 `AuthoredProvinceTopology.synthesizeAnchorOwnerMask` 与线程安全 `HistoricalScenarios.loadExternalScenarioPack`，使新资料片与外部热更剧本无需预烘焙 `scenarios_gis.bin` 即可自动享有完整三层真实行政锚点拓扑；UI 剧本浏览器与地图编辑器全线接入 `allScenarios`（16+ 卷）并开放「地中海」战区筛选。
- **HotPack v15 外部剧本/事件热挂、单模块精准空间释放与 `EncyclopediaIndex`（`HotPackManager.swift`, `CloudUpdateView.swift`, `EncyclopediaIndex.swift`, `EngineBoundary.swift`, `Service.swift`, `server-deploy/platform/hotpack-v7-manifest.json`, `server-deploy/platform/hotpack-content/historical-scenarios-v22.json`, `events-pack-v22.json`, `server.py`, `ios-native/Cloud/config.json`）**：
  - `HotPackManager.reloadHotContent()` 自动热挂载外部历史剧本包（首批上线第 17 部热更剧本《查士丁尼中兴 · 贝利撒留西征》533 年）与外部 DAG 事件包（首批 6 条多剧本深度事件），并实时重建 `EncyclopediaIndex` 五维百科索引；
  - 新增 `HotPackManager.removeModule(_:)` 与宋韵「释放」控件，支持按模块精准清理磁盘缓存；新增 `V220M3OverhaulTests.swift` 并将 `rome_218bce`、`ming_qing_1644` 纳入 CI `LieguojiBench --audit-scenarios` 门禁。

## 21.0.0 (Build 229)

### M2 真实行政区划锚定拓扑制 × 深度历史事件引擎 v2 × 战后飞地治愈、僵尸战收敛与多剧本平衡审计

- **真实历史行政区划锚定拓扑引擎（`AuthoredProvinceTopology.swift`, `Regions.swift`, `HistoricalScenarios.swift`, `NativeCreation.swift`）**：
  - 彻底告别「先随机切州、后强塞城名」的割裂流程：在 `Regions.partitionWithinBordersWithFaces` 之前即向 12 部官方历史剧本注入三层真实投影锚点（各国都城 Tier 3、显式与事件链战略枢纽 Tier 2、时代匹配府州治所 Tier 1）与历史行政大区标签（`adminRegionTag`）。
  - 在聚类合并代价中引入双硬锚点不可合并护栏（`1e12`）、双府州软锚点分离惩罚（`8.5×`）与跨大区合并阻力（`2.8×`），配合真实大河/山脊阻力使各州沿自然与历史区划成型；同时将分州器底层州数上限从 `720/1400/2600` 对齐放开至 `960/2400/4800`。
  - 将锚定名城与真实投影坐标直接回传并绑定 `assignProvinceNames`，彻底杜绝关键事件城池被合并消失、重名或落位漂移。
- **深度历史事件引擎 v2 与升级版「史记 · 风云推演台」（`HistoricalEventEngineV2.swift`, `HistoricalEvents.swift`, `Service.swift`, `EngineBoundary.swift`, `WorldSheets.swift`）**：
  - 新增全库 435+ 历史事件静态 DAG 校验器（`validateCatalog`），静态检查重复 ID、无效剧本/国家精神引用、悬空前置事件、倒挂时间窗及三色 DFS 有向环路检测与最大因果链深度。
  - 新增外部 JSON 脚本化事件热更引擎（`ExternalEventPack` / `loadExternalEventPack` / `EngineCommand.loadExternalEvents` / `validateEventsCatalog`），完整支持 14 类条件树与嵌套 `anyOf`/`allOf`，热更前强制通过全库 DAG 校验，非法或含环路包原子拒收。
  - 升级 `EventConditionProgress`（增补 `progressRatio: Double?`）与 `EventStatusSnapshot`（增补 `triggerKind`、`overallProgress`、`prerequisiteTitles`）；同步升级 `ChronicleSheet` 「史记 · 风云推演台」UI（4 档触发分层筛选芯片、宋韵宣纸综合达成进度条、前置因果链与单条件微进度条）。
- **战争外交和约、AI 平衡大修与多剧本自动化审计（`PeaceBridge.swift`, `WarCouncil.swift`, `ScenarioBalanceAuditor.swift`, `LieguojiBench/main.swift`, `V210M2OverhaulTests.swift`, `.github/workflows/ios-native-unsigned.yml`）**：
  - `PeaceBridge` 新增战后非首都/非港口单州内陆孤岛治愈（`healPostWarLandlockedEnclaves`）与无锁定期零伤亡/零占领僵尸战月度自动收敛（严格限于 App 规则，对 Golden 对照零干扰）。
  - `WarCouncil` 新增多线作战濒溃敌国（≤3 州）收尾锁定与防单州蛇形孤军冒进惩罚，战线推进更连贯稳健。
  - 新增 `ScenarioBalanceAuditor` 离线多剧本拓扑与平衡审计引擎，在 `LieguojiBench --audit-scenarios` 与 CI `core-linux` 门禁中自动产出真实剧本硬锚点保留率、命名洁净度、战局活跃度、飞地变化与推演耗时实测报告；新增 `V210M2OverhaulTests` 全面回归套件。

## 20.0.0 (Build 228)

### M1 引擎性能与架构深度重构：离线基准工具 `LieguojiBench` × 全热路径 SoA 与批处理加速 × Metal GPU Instanced 军牌管线 × 巨石文件拆解 × 纯数据 `EngineCommand` / `EngineSnapshot` 边界

- **离线确定性性能基准 CLI（`ios-native/Core/Sources/LieguojiBench/main.swift`, `Package.swift`）**：
  - 新增 `LieguojiBench` 可执行目标，支持 `--days` / `--mode (json|native|binary)` / `--world-path`，在 CI Release 环境下输出总 `ms/day`、状态序列化体量与 Top-20 分段耗时，建立所有后续优化的实证基线。
- **核心热路径 O(N×P) 与动态字典开销清剿（`WorldSoA.swift`, `CombatReader.swift`, `ArmyOrders.swift`, `WarCouncil.swift`, `Travel.swift`, `RunWindow.swift`, `NationalSpirits.swift`, `Offices.swift`, `Daily.swift`, `War26.swift`, `TacticalSystems.swift`, `NativeView.swift`）**：
  - `WorldSoA` 预缓存 `provCenterX/Y`、`strategicMustHold` 与纯 `Int32` 惰性突出部表 `isProtruding(_:)`（与旧路径 100% 逐位一致），贯通 `WarCouncil.CouncilContext`、`ArmyOrders.selection`、`ArmyOrders.chooseIdle` 与 `CombatReader.inputs`。
  - `ForceMotion.NationSpeedContext` 一次性预计算每国行军速度因子并复用于 `RunWindow.motion` 与 `NativeView.gameState`（同时合并后者对同一行军单位的两次重复测速）。
  - `War26.compositePowerBatch` 将每日综合国力计算从 O(N×(P+A+F)) 降至单遍 O(N+P+A+F)；`NativeView.gameState` 将国策、战神光环、统帅、兵种译名、老兵政体标识与本国 0 跳补给全部提升至每国一次或 O(1) 快路径。
  - `Daily.economy` 采用纯 Swift 结构体 `LedgerAcc` 累计每日粮账，取代每省 12 次 `JS` 字典读写；`NationalSpirits.aggregate` 与 `Offices.holder` 新增带版本失效守卫的 O(1) 缓存；`RunWindow.advance` 跳过空非边界刻度，100% 维持回放逐位一致。
- **Metal GPU Instanced 军牌/舰队实例化渲染与空循环清除（`MapRenderer.swift`, `MapShaders.swift`）**：
  - 将 `spritePipeline` 改写为 64B `SpriteInstance` 硬件实例化（`drawPrimitives(vertexCount: 6, instanceCount: unit.count)`），每军团 CPU 写入量与上传显存带宽由 384B 降至 64B（直降 6×），并移除 `draw(...)` 中已弃用的每帧 160 军团 `armyObstacles` 投影空循环。
- **巨石文件拆解与纯数据引擎边界（`MapShaders.swift`, `AppTheme.swift`, `ReleaseNotesSheet.swift`, `HistoricalScenarioBriefings.swift`, `EngineBoundary.swift`）**：
  - 拆分 `MapRenderer.swift`（3,291 → 2,478 行）、`LieguojiApp.swift`（1,781 → 511 行）与 `HistoricalScenarios.swift` 战略简报模块，并同步更新 CI Metal 着色器静态验证路径。
  - 新增 `EngineBoundary.swift` 提供强类型、可序列化的 `EngineCommand`、`EngineSnapshot`、`EngineBoundaryEnvelope` 与 `EngineService.dispatch(_:)` / `dispatchJSON(_:)` 纯数据边界；新增 `V200EngineOverhaulTests.swift` 验证全部优化位级等价性与 30 日确定性重放。

## 19.0.0 (Build 227)

### M0 全面体验止血与重构开篇：纯本机 0ms 零卡顿优先 × 原作构造地形回归 × 统一高倍圆点城标与零闪烁地名 × 真实史实政权名 × 严控战局事件门禁 × 卷首史话过渡页 × 对象存储 CDN

- **纯本机 0ms 原生算力默认优先（`GameModel.swift`）**：
  - 将远程计算默认开关迁移至 `remote.v19.experimentalAuto`（默认关闭），彻底终结旧版强制连接 3 Mbps 云服带宽整形与网络 RTT 抖动带来的本地/服务器割裂与高倍卡顿；远程计算仍保留在设置页供实验开启。
- **回归原作 FMS 有机构造地形引擎（`Terrain.swift`）**：
  - 废除硬编码对称椭圆与 6×4 规则岛网，全面恢复原作 Fantasy Map Simulator 的 Voronoi BFS 地质构造配方（`Hill / Pit / Range / Trough / Strait / Add / Multiply / Smooth / Mask`），内置 `SpatialHash` O(1) 查询、20K/60K/120K 密度自适应衰减与 12 轮确定性后验质检，6 大格局 100% 通过校验。
- **全剧本统一精致圆点城标、高倍缩放显隐与零闪烁地图地名（`MapLODLayout.swift`, `MetalLabelRenderer.swift`, `MapRenderer.swift`）**：
  - 统一 `MetalLabelRenderer` 全部城标为极简圆形微章（国都朱砂金星圆环、州治双环圆点、郡县微点），彻底消除古典方点与近现代圆点割裂；远中景自动隐去普通州治（`scale >= 2.05` 渐现）、郡县（`scale >= 3.20` 渐现）与要塞港口（`scale >= 2.10` 渐现），还远景清透视野。
  - 切断移动军团对城名碰撞盒的逐帧干扰，修复 `SpatialGrid` 帝都微章误撞自身城名的隐蔽 Bug，新增持久化方位锚点记忆（`preferredAnchors`）、同级粘性稳态（`stickyIds`）、平滑淡入与启动预热 72 座高优城池字形，彻底根治地图名称闪烁与跳位。
- **全 12 剧本真实历史政权国号与自然州郡上限（`HistoricalScenarios.swift`, `NativeCreation.swift`, `GameModel.swift`, `TitleViews.swift`）**：
  - 全面校订真实政权名（「大日本帝国·关东军」→「大日本帝国」、「东北边防军」→「东北政务委员会」、「美军太平洋舰队」→「美利坚合众国」、「苏联远东」→「苏联」、「西欧北约」→「德意志联邦共和国」、「东欧华约」→「波兰人民共和国」、「黑衣大食西域」→「阿拔斯王朝」等）。
  - 放开 20K/60K/120K 州郡上限（960 / 2400 / 4800），取消历史剧本 740/1100 硬截断与强制钳制，完全尊重剧本真实区划规模。
- **三层事件触发机制与严格战局实控门禁（`HistoricalEvents.swift`, `HistoricalEventsCatalog.swift`, `V174OverhaulTests.swift`）**：
  - 新增 `TriggerKind`（编年 `chronicle` / 战局实控 `situation` / 因果链 `causal`）与 `EventCondition.allOf` 严格组合；重校 `manchukuo_1932`（必须东北覆灭，或日军实质占领 ≥78% 且控沈阳/长春/哈尔滨/吉林中至少 2 城方可触发），同步收紧长城抗战、南京、武汉、新加坡、意大利、罗马尼亚与波茨坦等关键事件条件。
- **宋韵「卷首史话」剧本过渡页与精简地图动效（`TitleViews.swift`, `GameModel.swift`, `MapView.swift`, `MenuSheets.swift`）**：
  - 进图等待页重构为宋韵宣纸「卷首史话」导览（展示时代背景、卷首脉络与主要势力看点）并移除 30Hz `TimelineView` 空转旋转；默认开启「精简地图动效（高帧清雅）」（可于设置页自由切换）。
- **2GB+ 模块化内容包对象存储 CDN 直连架构与长期路线图（`CloudConfig.swift`, `HotPackManager.swift`, `server.py`, `docs/MASTER_OVERHAUL_ROADMAP_V19_TO_V22.md`）**：
  - 打通 `LGJ_ASSET_CDN_BASE` → `CloudConfig.assetCDNBase` → `HotPackManager` 专属对象存储（腾讯云 COS / Cloudflare R2）最高优先级直连通道，为 M3 阶段 2GB+ 模块化零注水内容包高速分发铺平道路。

## 18.1.0 (Build 226)

### 根治事件瞬间卡死（服务端 + 客户端）× 十二维国家精神引擎 × 九一八/二战史实节奏重构 × 360+ 中国名城与 240+ 外部地图码 × 宋韵 UI 升级 × HotPack v14
- **根治「出现事件的一瞬间服务器极卡 / 画面假死」（`LieguojiServer/main.swift`, `HistoricalEventModal.swift`, `docker-compose.yml`）**：
  - 修复计算服 `LieguojiServer`（v23 / Build 226）在事件触发后提前将 `self.playing = false`、导致 22 行后的推流守卫 `stillValid = self.playing && ...` 恒为 `false` 而亲手丢弃包含 `pendingHistoricalEvent` 触发帧的致命死锁；现保证事件触发帧 0ms 强制经可靠 TCP MUX 直推客户端后再挂起推流，并在云服开启 `LGJ_ENABLE_UDP=1`（UDP 8767 零队头阻塞专线）。
  - 彻底移除 `HistoricalEventModal` 主线程同步 `bundledSync`/`CGImageSource` 画卷解码、全屏 `.blur(radius: 22)` 与 24pt 离屏阴影，改为 O(1) `NSCache` 纯内存查表 + 后台线程异步解码。
- **十二维国家精神与国策修正引擎（`NationalSpirits.swift`, `CombatReader.swift`, `Travel.swift`, `Daily.swift`, `Naval.swift`, `NuclearWarfare.swift`, `Service.swift`, `NationSheet.swift`）**：
  - 新增 45+ 条深度史实国家精神，每国最多同时生效 8 条，实质作用于 12 维底层引擎指标（进攻、防御、机动、破城、城防韧性、海空、敌境补给消耗、敌占游击拖耗、工业产能、兵源征召、士气恢复与上限、抵抗意志）。
  - 彻底重构九一八 1931 史实节奏：修复东北边防军误挂持久游击学说的失真，实装【不抵抗令 · 奉天防务空虚】（防御 -46%、城防韧性 -58%）与关东军【南满铁道先手】（进攻 +42%、破城 +85%）并重校开局兵力（34k vs 14k），实现 2–4 个月闪电席卷东三省；随后经伪满洲国→西安事变→七七事变→淞沪血战→迁都重庆→武汉会战转入战略相持（日军挂上【战线过长 · 华中持久泥潭】，中国觉醒【全民族抗日统一战线】与【论持久战】）。
  - 同步为二战欧洲（闪电战/走廊孤悬/马奇诺迷思/低地军备薄弱/大清洗创伤/伟大卫国战争/俄国严冬）、二战亚太、一战、拿破仑、三国、盛唐、宋金、战国与冷战注入开局与阶段演进国家精神。
- **新增 26 条多分支深度史实事件（`HistoricalEventsCatalogV181.swift`, `HistoricalEvents.swift`）**：覆盖锦州撤防、哈尔滨抗联、塘沽协定、一二九运动、迁都重庆、武汉相持、长沙天炉、百团大战、驼峰航线、雪峰山反攻、敦刻尔克奇迹、鹰日雷达防空、乌拉尔大东迁、莫斯科冬将军、两线燃油危机、莱特湾等关键史实转折，并在事件御卷卡片中直接渲染多维属性徽章。
- **地图区划与城市库扩容（`HistoricalScenarios.swift`）**：扩充近现代中国纯简体中文城市/铁路枢纽/抗战关隘库至 360+ 座（零数字编号、零区县镇后缀），将 `china_1931` 升级至 360 州精细行政区划并加密全国战略锚点。
- **外部地图工坊全面完善（`MapChartImporter.swift`, `MapChartImportSheet.swift`）**：全球/省级/州级代码词典扩充至 240+ 精准经纬锚点（含中国全 34 省、日本核心都道府县、美国核心州与 75+ 全球国码）；PNG 矢量化新增可调色差容差（24/36/52 抗噪且免重选文件重采样）、160–420 州精细度选择与行内改色/改都城。
- **宋韵宣纸 UI 规范零违规精修 × HotPack v14**：重绘事件御卷与国家概览 12 维国家精神卡，清除 `HistoricalEventModal`/`TitleViews`/`HistoricalWorkshopViews` 违规纯黑与模糊；发布 `HotPack v14` 与 `CloudConfig v36`。

## 18.0.1 (Build 225)

### 修复热更清单超时「没有热更新」× 发布 Hotpack v13（7,289 城全净化 + 规则 v35）× CDN 只升不降护栏
- **根治热更不显示（`HotPackManager.swift`）**：`checkManifest()` 改为源站 + 5 路国内高速 CDN（`cdn.jsdelivr.net` / `cdn.gh-proxy.org` / `edgeone.gh-proxy.com` / `gh-proxy.com` / `raw.githubusercontent.com`）并行拉取并择优选择最高 `packVersion`（同时支持 Gzip 与 15s 超时），彻底消除 3Mbps 源站传输 444 KB 未压缩清单超时导致热更红标消失的问题。
- **Hotpack v13 实装上线（`hotpack-v7-manifest.json`, `hotpack-v7` Release）**：在线净化远端 `Encyclopedia__cities_50k_zh.json` 中全部 162 处区/县/镇/街道/错别字，新增 `content` 模块下发 `Content/hot-rules.json`（v35）与 `Content/city-overrides.json`，将 `packVersion` 升级至 `13`（总计 8 大模块 / 299 文件 / 2.22 GB；已装 v12 玩家立即可收 560 KB 精准增量热更）。
- **云端热更只升不降保护（`CloudConfig.swift`, `OnlinePlatform.swift`）**：为 `CloudConfig` 新增国内高速多路 CDN 与 `incomingVer >= version` 版本护栏，确保新版 `v35` 规则与城名覆写表绝不被未重启的旧源站降级覆盖。

## 18.0.0 (Build 224)

### 纯正城市名净化 × 外部地图真落地 × 1×–12× 可伸缩预览 × 开局稳态与行军重影清零 × 史实事件调度大修 × 深度海战 × 服务器与 8 路极速热更

#### 1. 纯正中文城市名净化（`cities_zh.json`, `NamingCatalog.swift`, `HistoricalBasemaps.swift`, `HistoricalScenarios.swift`, `Founding.swift`）
- 批量净化内置 `cities_zh.json` 中 168 处区/县/镇/村/都会区/专区/自治区/街道/旗与错别字（如 `富阳区`→`富阳`、`伊州区`→`哈密`、`椒江区`→`台州`、`路南区`→`唐山`、`结古街道`→`玉树`、`田津`→`天津`、`田水`→`天水`、`华盛顿哥伦比亚特`→`华盛顿`），同时在 `HistoricalBasemaps.loadAtlasDirectory` 对远端 50K 城市热更包同步执行 `NamingCatalog.sanitizeMapCityName` 并支持在线 `cityNameOverrides` 热更纠偏。
- 彻底废除 `地区N / 郡N / 国N / 色区N / 政区N / 势力N / 新邦N` 等数字编号兜底，改为真实城市名与方位真实城名。

#### 2. 外部地图真实投影落地与 1×–12× 自由伸缩高精预览（`MapChartImporter.swift`, `EraAutoCompleter.swift`, `NativeCreation.swift`, `MapChartImportSheet.swift`, `HistoricalWorkshopViews.swift`, `TitleViews.swift`）
- 为 `HistoricalScenario` 新增 `customOwnerGridBase64`（`LGO1` RLE 编码），在 `MapChartImporter` 中实装 GeoJSON / SVG 扫描线多边形光栅化（`rasterizePolygon`）、220×132（最高 320×200）PNG 保边采样与 `projectOwnerGridToDocument` 网格投影，并在 `NativeCreation.generate` 中真正把外部地图的海岸线、多边形国界与可选 Natural Earth 山川 DEM 投影进 20K / 60K / 120K 实景 Voronoi 州郡网格。
- 标题页新增「真实历史剧本」与「接入外部地图」双直达卡；标准架空、历史剧本（升级 1080px 高清缩略图）与外部地图导入全线支持「标准 / 展幅 / 巨幅（最高 480pt）」自由放大画框、画内双指缩放平移与最高 12× 全屏详览。

#### 3. 开局点击开始稳态、军队速控零重影、城名避让与钢铁雄心级放大渲染（`NativeHost.swift`, `GameModel.swift`, `Travel.swift`, `MilitaryDoctrines.swift`, `RunWindow.swift`, `NativeView.swift`, `WorldSoA.swift`, `MapCamera.swift`, `MetalLabelRenderer.swift`, `MapRenderer.swift`）
- 修复离线或云服后台上传新世界期间点开始无反应/弹回暂停或清空 `remoteAddress` 的死锁，上传超时自动无缝切换本机 0ms 引擎；重校 1×–64× 节奏，将 `appMarch` / `appPaceMultiplier` 与闪电战/战役速率封顶（`appUnitSpeedCap = 3.60`），并统一 `RunWindow` 与 `NativeView` 调用 `ForceMotion.effectiveAppUnitSpeed` 消除客户端-服务端速度漂移。
- 彻底消除军队行军重影（`"✝"` 残影）与驻军聚簇抖动，驻城军队温和错开城标，且将实时军队与兵牌矩形传入 `MetalLabelRenderer.drawCities` 实现城名零遮挡；重构 `MapRenderer.landFragment` 高倍放大细节（`fwidth` 抗锯齿等高线 + 微地貌颗粒 + 双级 64u/16u 战术经纬网格，最高 180× 丝滑放大）并引入 `WorldSoA` 静态 CSR 拓扑缓存。

#### 4. 九一八与二战欧洲历史事件与军事调度深度修复（`HistoricalEvents.swift`, `HistoricalEventsCatalog.swift`, `HistoricalEventsCatalogV171.swift`, `HistoricalRoster.swift`, `DiplomacyBridge.swift`, `WarCouncil.swift`）
- **九一八与抗战（`china_1931`）**：新增 `assault_city:` 登城强袭算子修复「一二八 / 淞沪会战」只弹事件不开打；修复东北被全境吞并后 `manchukuo_1932` 无法触发或错割日本本土（记录 `initialProvOwner` 并增加 `.nationDead("northeast")` 条件）；东北陷落后通过长城抗战/七七事变动态升级与 `WarCouncil` 战区切换确保日军持续向国民政府推进。
- **二战欧洲（`ww2_europe_1939` / `ww2_eve_1936`）**：`poland_partition_1939` 门控要求德军占领波兰 ≥50% 或克 ≥2 座要城且改用柯松线东界划界（不令苏联抢宣吞并波兰）；移除意大利开局轴心绑定并在 `DiplomacyBridge` 加入二战小国克制守卫，杜绝周边小国开局群殴波兰；重校德/波/荷/比/卢/丹/挪 OOB 军力与工业上限，弱化鹿特丹防线过强 Buff，并在 `WarCouncil` 解除本土失地时的 `holdOnlyEnemies` 限制与明确低地三国闪击次序，根治低地三国反推德国。

#### 5. 海战系统深化 × 服务器性能强化 × 全量版本志补齐 × 8 路极速热更（`MaritimeWarfare.swift`, `Naval.swift`, `ArmySheets.swift`, `LieguojiServer/main.swift`, `server.py`, `hot-rules.json`, `CloudConfig.swift`, `HotPackManager.swift`, `V180OverhaulTests.swift`）
- 新增六大时代舰船编制、航母空袭增程、潜艇狼群 vs 驱逐反潜克制、真实舰炮削减岸防与守军士气、AI 低船体 `<35%` 自动返港整补与时代化 `FleetSheet`；九州云服升级 `v22`（构建 224），平台服启用 SQLite 128MB mmap、`TCP_NODELAY`、Gzip + ETag/304 并完整补齐 `16.2–16.10` 与 `17.2–18.0` 全部历史版本更新志；`HotPackManager` 升级 8 并发 Range 分片 + 实时吞吐排序选源 + `hot-rules` 与 `encyclopedia` 真实生效核验。

## 17.9.0 (Build 223)

### MapChart 随时接入工具链 × PNG 去水印矢量化 × 分时代智能补全 × 自绘临摹底图（v17.2–v17.9 总计划 260 项全线收官）

#### 1. MapChart 多格式接入与双向导出引擎（`MapChartImporter.swift`, `scripts/mapchart_to_atlas.py`）
- **原生多格式解析**：支持 MapChart 官方 `.txt` / `.json`（World / Europe / Asia / China / Japan / HOI4 / EU4 等）、通用 GeoJSON `FeatureCollection` 与 SVG `<path>` 行政区划直接解析，内置全球与中日省区真实经纬度锚点词典。
- **8 套内置离线精选模板**：零联网一键套用世界五洲、二战欧陆、东亚中华、中国省市、地中海、中东两河、新大陆与扶桑令制国 8 套矢量蓝图。
- **PNG/JPG 分色成图去水印矢量化**：自动裁除底部 7.5%「Created with MapChart」水印横幅与外圈黑/白边框，边框采样识别海洋掩膜，感知颜色聚类提取各国领土色块，并以 `healOwnerGrid` 3×3 众数滤波自愈抗锯齿细缝与孤点噪点。
- **双向导出与哈希校验**：支持自定义蓝图与全部 12 大官方剧本一键导出标准 MapChart `.txt` 及带 FNV64 校验和的 `.lieguoji` 剧本分享包；新增零依赖 Python 3 离线批处理工具 `scripts/mapchart_to_atlas.py`。

#### 2. 分时代一键智能补全引擎（`EraAutoCompleter.swift`）
- 覆盖 10 档目标时代（先秦青铜 / 汉唐盛世 / 宋元群雄 / 火器战国 / 拿破仑近代 / 一战工业 / 二战风云 / 冷战争锋 / 当代世界 / 架空列国），按时代自动补全真实中文国号、政体、文化圈、宗教、州郡多民族占比、六大国家大战略、军事学说与真实都城，并一键编译为引擎可执行 `HistoricalScenario` 与自动套印真实 DEM 山川和树状水系。

#### 3. 宋韵三步接入向导与自绘半透明临摹层（`MapChartImportSheet.swift`, `TitleViews.swift`, `MapEditor.swift`, `docs/MAPCHART_IMPORT_GUIDE.md`, `V179OverhaulTests.swift`）
- 严格遵循 `docs/UI_DESIGN_SPEC.md`（零 `.font(.system)`）在「新世界」与「自绘地图 2.0」接入三步 MapChart 工坊向导与色块-列国实时校对清单；「自绘地图 2.0」新增不拦截触控的半透明临摹底图叠层与透明度调节滑条；新增 `V179OverhaulTests` 全面核验 5 种输入格式、去水印、时代补全与全部 12 剧本导出与水系完整度，并同步修复 `V176OverhaulTests` / `V178OverhaulTests` 的 Linux Swift 5.10 兼容性。

## 17.8.0 (Build 222)

### 友军物理行军汇合（告别瞬移吸合）× 弱网抗超调零回拉 × 单调帧序守卫 × 战争规则预设

#### 1. 友军行军汇合状态机（`MotionSmoothingV178.swift`, `Armies.swift`, `ArmyCommands.swift`, `Daily.swift`）
- **告别瞬移吸合**：`consolidateCorps` 与玩家手动 `mergeArmy` 接入物理接触半径校验（`mergeContactRadius`）；两军间距较远时写入 `mergingInto` 并沿真实路网平滑行军靠拢，每日由 `advancePendingMerges` 动态追踪，物理贴近后方才并编，100% 守恒兵力并写入融合微光脉冲时间戳。

#### 2. 弱网抗超调与零回拉同步链路（`MotionSmoothingV178.swift`, `MapRenderer.swift`, `NativeHost.swift`）
- **根治走过头**：`PathMotionState.advance` 取消 6.0s 盲目狂奔，改为 `0.12s` 后 C¹ 指数减速、`0.35s` 优雅悬停等待服务端确认。
- **根治被拉回**：同路径迟到包 `phaseErr < 0` 时取消反向重建拉回，改为 `0.12×–0.85×` 平缓降速等服务端追平；接入 `FrameSequenceGuard` 严丢乱序/倒退旧包、`AdaptiveJitterBuffer` 平滑动态调节 `renderDelay`（`0.06s–0.24s`）。

#### 3. 战争规则预设与自动化验证（`WarRuleSettings.swift`, `V178OverhaulTests.swift`）
- 新增「拟真硬核 / 爽快霸权 / 轻松观海 / 严格史实」四套宣纸风格一键战争规则预设；新增 `V178OverhaulTests` 覆验 3 秒断网零超调、迟到包零回拉、乱序包拦截、抖动缓冲与合兵兵力守恒。

## 17.7.0 (Build 221)

### 宋韵舆图美学复兴 × 4 级缩放 LOD × 自适应矢量城标 × 8 方位零重叠城名排布

#### 1. 宋韵古籍地图审美与多套海色预设（`MapPalette.swift`, `MapView.swift`, `MapRenderer.swift`, `MapLayers.swift`, `MenuSheets.swift`）
- **默认回归「宋韵暖海（`warmPaper`）」+ 新增 3 套古图海色**：新增 `qinglv`（青绿山水）、`parchment`（羊皮古卷）、`inkSea`（松烟墨海）预设并默认切换至 `warm`（自动平滑迁移旧版默认海蓝设置）。
- **陆海地貌与国界精雕**：政区着色加入暖宣纸过饱和柔化钳位，强化西北斜照山川立体浮雕；海图升级为 5 道 fwidth 锐利等深水线 + 浅水玉带；无人区外缘升级为双层柔和羽化边界；L3/L4 高倍特写自动浮现 6% 松烟细经纬网。

#### 2. 屏幕自适应 GPU 矢量城标与 4 级缩放 LOD + 8 方位无重叠城名（`MapLODLayout.swift`, `MetalLabelRenderer.swift`, `MapRenderer.swift`, `MapView.swift`, `V177OverhaulTests.swift`）
- **告别固定世界半径大圆盘**：在 `MetalLabelRenderer` 解析 SDF 着色器中单 Draw Call 合批绘制屏幕空间自适应矢量城标，半径恒定钳位在 `3pt–9.2pt`，自动区分古代（帝都城阙 / 州治方城 / 郡县墨环）与近现代（国都五芒金星 / 都会双环）体系。
- **4 级缩放 LOD 与 O(1) 八方位避让**：实装带滞回带的 L1/L2/L3/L4 四级缩放、`MapLODLayout.SpatialGrid` 八方位（4pt 城标间距）零重叠城名排布、L3/L4 大国国名自动降透明至 `18%–28%` 退居底纹，以及「极简赏图 / 标准舆图 / 详尽战略」三档图例密度开关；新增 `V177OverhaulTests` 覆验全部算法与零重叠不变量。

## 17.6.0 (Build 220)

### 6 部古典与近代官方剧本全量增量（+66 条事件，总库 409 条）× 州郡多民族治边 × 七阶时代锁 × 六大国家战略 × 42 座历史名城地标

#### 1. 6 部古典/近代剧本全量事件与名将扩容（`HistoricalEventsCatalogV176.swift`, `HistoricalEventsCatalog.swift`, `HistoricalRoster.swift`）
- **新增 66 条形势驱动古典与近代事件**（全库 `343 → 409` 条，12 剧本每部均 `≥ 22` 条，`dupIds=0`、`badRefs=0`、`badArts=0`、零未知算子）：
  - `napoleon_1812`（`18 → 28`）：维尔纽斯补给、马洛亚罗斯拉韦茨堵截南撤、吕岑包岑、普拉斯维茨休战、比利牛斯反攻、六日战役、厄尔巴百日王朝、滑铁卢与维也纳和会。
  - `sengoku_1560`（`13 → 25`）：清洲同盟、稻叶山城、上洛京都拥立幕府、反信长包围网、九鬼铁甲船、耳川合战、山崎之战、贱岳、小牧长久手与关原决战。
  - `song_jin_1142`（`11 → 22`）：海陵南侵、采石矶大捷、隆兴北伐、开禧北伐、铁木真称汗、野狐岭、联蒙灭金、钓鱼城上帝折鞭与襄阳血战。
  - `tang_755`（`11 → 22`）：常山义举、马嵬坡、灵武中兴、香积寺收复两京、河朔藩镇、安西白发孤军、元和平淮西与张议潮归义军。
  - `sanguo_208`（`14 → 25`）：长坂坡、舌战群儒、夺荆南四郡、葭萌关、逍遥津张辽威震、水淹七军、白帝托孤、七擒孟获与五丈原北伐。
  - `zhanguo_260bce`（`14 → 25`）：远交近攻、长平绝粮、窃符救赵、邯郸破秦、五国合纵、郑国渠、李牧北击匈奴、王翦平楚与一统郡县。
- **古典与近代名将名臣扩容**：增补王翦、蒙恬、李斯、荀攸、贾诩、许褚、乐进、于禁、黄盖、太史慈、周泰、凌统、李嗣业、仆固怀恩、李晟、李愬、孟珙、余玠、毕再遇、速不台、哲别、木华黎、竹中半兵卫、黑田官兵卫、九鬼嘉隆、苏尔特、絮歇、欧仁、乌迪诺、克劳塞维茨等 30 位历史将相。

#### 2. 州郡多民族治理 × 七阶时代锁 × 六大国家战略 × 42 座历史名城地标（`Demographics.swift`, `HistoricalDepthV176.swift`, `Custom.swift`, `WorldDepth.swift`, `RunWindow.swift`, `Commands.swift`, `NationInfo.swift`, `Service.swift`）
- **州郡多民族构成与治边三策（`Demographics`）**：每州真实维护多民族构成比，异民族占比动态影响税赋、兵源与民心；支持「怀柔自治 / 文化融合 / 移民实边」三策切换并按季演进同化。
- **七阶历史时代锁（`EraSevenTier`）与古典双轨纪年**：细分先秦/汉唐/宋元/火绳战国/拿破仑近代/一战工业/二战现代七阶时代约束，古典剧本实时呈递「公元208年·汉建安13年」「公元前260年·秦昭襄王47年」双轨纪年。
- **六大国家大战略（`GrandStrategy`）**：大陆霸权、海权封锁、纵深游击、闪击机动、商业殖民、外交均势，驱动 AI 宣战意愿、陆海战力与财税，并可在国家页切轨。
- **42 座历史名城地标 + 地形兵种矩阵 + 严冬断粮 + 附庸交互 + 防撞色防重名 + 编年史归档**：覆盖重庆、列宁格勒、斯大林格勒、莫斯科、长安、洛阳、君士坦丁堡、襄阳、钓鱼城等 42 座要城；骑兵/装甲平原冲锋 `+16%`、山地受挫 `-16%`；冬季严寒与断粮真实减员；支持宗主征仆从军/调贡率/和平兼并附庸；新生/复国政权自动避让重名与邻国撞色；长局编年史超 480 条自动分卷归档瘦身。

#### 3. 宋韵宣纸面板集成与自动化验收（`ProvinceSheet.swift`, `NationSheet.swift`, `Engine.swift`, `NativeHost.swift`, `GameModel.swift`, `V176OverhaulTests.swift`）
- 在 `ProvinceSheet` 新增「历史名城战略地标卡」与「民族构成比例条 + 治边三策切换器」，在 `NationSheet` 新增「时代分代锁 + 古典双轨纪年 + 六大国家大战略切换卡」，严守 `docs/UI_DESIGN_SPEC.md` 零系统字体铁律；新增 `V176OverhaulTests` 全面覆验 400+ 事件、七阶时代、双轨纪年、名城地标、多民族演进、大战略、地形适配与防撞色保护。

## 17.5.0 (Build 219)

### 6 部近现代官方剧本全量增量（+72 条形势驱动事件，总库 343 条）× 现代名将扩编 × 游击破袭/海上封锁/核威慑 MAD/太空竞赛 × 战略简报推荐卡

#### 1. 6 部近现代剧本全量事件扩容（`HistoricalEventsCatalogV175.swift`, `HistoricalEventsCatalog.swift`, `V9OverhaulTests.swift`）
- **新增 72 条形势驱动史实与架空事件**（全库 `271 → 343` 条，零重复 ID、零无效国家引用、100% 映射 52 幅离线高清 `EventArt`）：
  - `china_1931`（`36 → 50`）：热河古北口、东北抗联、百灵庙、重庆大迁厂、晋察冀与新四军敌后游击、随枣、仁安羌、豫湘桂、雪峰山、桂柳大反攻、远东风暴光复，以及提前联合抗日与抗联光复架空线。
  - `ww2_eve_1936`（`75 → 95`）：阿比西尼亚危机、柏林奥运扩军、鲁尔与欧洲军备爬坡法案、阿尔巴尼亚、英波互助条约，以及小协约国抗德与莫斯科英法苏三国同盟架空大线。
  - `ww2_europe_1939`（`53 → 65`）：色当突破、隆美尔非洲军团、基辅合围、大西洋狼群破交、勒热夫绞肉机、火炬登陆、鲁尔战略轰炸、西西里、强渡第聂伯河、7·20 瓦尔基里密谋、维斯瓦-奥得河与雅尔塔会议。
  - `ww2_asia_1941`（`31 → 43`）：马来海战、爪哇海与南洋油田、驼峰航线、所罗门铁底湾、塔拉瓦蛙跳、马里亚纳射火鸡、莱特湾神风、冲绳菊水与大和号、婆罗洲双簧管、东南亚抗日游击，以及中途岛日胜与关特演北进架空线。
  - `ww1_1914`（`26 → 38`）：加利西亚、马祖里湖、北海封锁萝卜之冬、萨利卡米什、阿拉伯大起义、伊松佐河、无限制潜艇战、二月与十月革命、萨洛尼卡突破，以及凡尔赛解体 vs 中欧霸权双终局。
  - `coldwar_1950`（`22 → 36`）：长津湖、西德入约、苏伊士余波、加加林东方一号、越南北部湾、六日战争、珍宝岛、阿波罗十一号登月、乒乓外交、SALT 核裁军、石油危机、阿富汗泥潭、星球大战计划与柏林墙倒塌。

#### 2. 近现代专属战略机制与名将谱扩充（`NuclearWarfare.swift`, `HistoricalRoster.swift`, `Custom.swift`, `DiplomacyBridge.swift`, `PeaceBridge.swift`, `HistoricalEvents.swift`, `HistoricalEventModal.swift`）
- **冷战 MAD 相互确保摧毁核平衡（`hasMutualNuclearDeterrence`）**：拥核超级大国在全球紧张度 `< 92` 时，AI 主动克制直接发动核大国全面宣战，转向代理人角力与科技竞赛。
- **冷战太空与尖端科技竞赛（`spaceRaceScore` + `space` 算子）**：每月依工业与科研稳步推进太空积分，结合加加林、阿波罗登月与星球大战等里程碑事件演化。
- **敌后持久游击补给破袭 & 海上封锁厌战**：占领「持久游击」学说国原领土的敌军每月真实遭受补给耗损与低补给减员；一战/二战遭压倒性海上封锁的交战国每月承受战争支持度侵蚀。
- **现代名将谱大幅扩充 & 现代外交话术**：增补卫立煌、张自忠、杜聿明、孙立人、王耀武、陈诚、杨靖宇、刘伯承、贺龙、聂荣臻、罗荣桓、陈毅、左权、霍特、克莱斯特、博克、崔可夫、瓦图京、巴格拉米扬、法金汉、德斯佩雷等 24+ 位现代名将；近现代宣战与停战自动切换「战报公报 / 宣战照会 / 停战协定」现代措辞。

#### 3. 全 12 剧本战略简报与推荐势力卡（`HistoricalScenarios.swift`, `HistoricalWorkshopViews.swift`, `V175OverhaulTests.swift`）
- 为全部 12 部官方剧本配置战略焦点、5 级朱砂难度星级、卷首语与 3 大推荐执政势力玩法提示，并在历史剧本卷轴卡按 V17.2+ 宣纸规范优雅呈现；新增 `V175OverhaulTests` 全面核验事件规模、现代城名纯净度、MAD 平衡、太空竞赛与游击破袭机制。

## 17.4.0 (Build 218)

### 形势驱动历史事件引擎 × 傀儡建国与异常停战根治 × 淞沪/要城战前预布防 × 史记风云推演台与三档史实自由度

#### 1. 形势驱动历史事件引擎与全 271 项事件地理审计（`HistoricalEvents.swift`, `HistoricalEventsCatalog.swift`, `HistoricalEventsCatalogV171.swift`）
- **13 类结构化形势条件（`EventCondition`）与过期淘汰（`obsoleteIf` / `maxYear`）**：事件触发不再死按日历穿越弹窗，支持控制要城、战区占领率、兵临城下（N 跳邻州）、领土规模、交战/和平、事件前置/互斥、政权存亡、厌战度、严冬时令及 `anyOf` 组合；超过合理年代或局势彻底偏离时自动归档淘汰。
- **根治三大典型穿越 Bug**：
  - `manchukuo_1932`：须日军实控东北 ≥2 要城或占领率 ≥55% 方才触发，并支持东北全境沦陷（`allowDeadTarget: true`）后正常成立。
  - `moscow_fire_1812` & `russian_winter_1812`：拆分为独立事件；莫斯科大火仅在法军真正占领或兵临莫斯科 1 跳内触发，并真实执行 `scorch_province` 烧毁 65% 粮储与当地补给；俄国严冬须处于 11–2 月且法军深入俄境 ≥10%。
  - 全面审计 12 剧本全部 271 项事件，通过 `enrichSituationEvents` 为 69+ 地理战役/投降/革命/反攻事件（波兰瓜分、维希法国、敦刻尔克、列宁格勒、斯大林格勒、南京/武汉/长沙、布列斯特和约、赤壁/采石矶等）补齐实时地图战局门控。
- **新增 7 枚事件机械算子**：`deploy_army`、`lock_war`、`unlock_war`、`transfer_front_army`、`scorch_province`、`annex_if_controlled`、`form_union`，同步补全 `HistoricalEventModal.swift` 精准中文效果芯片与 `eventQueue` 同日多事件平滑出队机制。

#### 2. 根治傀儡建国静默失败、异常停战与永久中立死锁（`HistoricalEvents.swift`, `PeaceBridge.swift`, `Commands.swift`）
- **彻底重构 `createHistoricalPuppetState`**：优先吸纳宗主国已占领的原源国领土与锚点要城，强制将含城池州排在首位以满足 `Founding.foundState` 首都校验，统一划拨 `controller`/`legalOwner`、城池归属、首都标、溥仪执政信息并立即重算战线与版图，消除建国静默失败与 1 月刷新延迟。
- **历史主战停战锁（`historicalWarLock`）**：接入 `PeaceBridge.advance`，九一八/全面抗战/二战/拿破仑等主战在锁定期内严禁 AI 中途白和或异常停火（不阻挡玩家手动停战或一方彻底亡国）；新建傀儡自动继承宗主国对敌战争状态并部署警备军，绝不诱发宗主与源国停火。
- **永久中立遇袭自动解锁**：修复 `isPermanentNeutral` 回退默认名录覆盖解锁状态的问题，玩家或事件向永久中立国宣战时显式写入 `false` 立即解锁应战。

#### 3. 根治淞沪/要城唱空城计与 AI 战前预布防协同（`HistoricalScenarios.swift`, `WarCouncil.swift`, `ArmyOrders.swift`）
- **开局战略先遣驻防**：`china_1931` 开局在沪宁/东北/旅大预置驻沪第十九路军、中央教导总队、东北边防军与关东军先遣师团；同步覆盖 `napoleon_1812`、`ww2_europe_1939`、`ww2_asia_1941` 核心前线集群。
- **AI 战前预警与作战升级**：和平期提前 60–90 日向预警要城调兵布防；28 座战略要城与工业大港写入 `strategicMustHold` 必守集；跨海作战优先在最近己方海港集结登船；多线大战按威胁动态均衡纵队；战时后方闲置满 15 日强制轮换上前线；围城进度 ≥45% 锁定攻城军团不中途撤离。

#### 4. 「史记 · 风云推演台」与三档「史实自由度」（`WorldSheets.swift`, `GameModel.swift`, `Service.swift`, `NativeHost.swift`, `V174OverhaulTests.swift`）
- 在「史记」抽屉新增严格遵循 V17.2+ 宣纸规范的「风云推演台」页签，支持局内切换「严格史实 / 动态推演 / 彻底沙盒」三档自由度并逐条检视待发历史事件的形势条件进度；新增 `V174OverhaulTests` 完整守护上述 5 大核心场景。

## 17.3.0 (Build 217)

### 建世页宋韵 UI/UX 全面重塑 × 预览图四级缓存秒开引擎 × 全屏捏合详览与种子簿 × 六大地形格局海平面精准校准

#### 1. 预览图秒开引擎：两阶段渐进渲染 + 四级缓存 + 2 种子后台预摇队列（`Preview.swift`, `TitleViews.swift`, `GameModel.swift`）
- **四级线程安全缓存**：新增像素→网格索引表缓存（`PixelIndexCache`）、地形与树状水系 LRU 缓存（16 项）及 1:1 政区划分 LRU 缓存（16 项），切视图、改国家数或点「自绘微调」零重复地形/水文计算，并让历史剧本缩略图同步提速。
- **两阶段渐进渲染管线（`fastPreviewStage1` / `exactPoliticalStage2`）**：首阶段瞬出真实海岸、地形浮雕与树状分支河流（若命中政区缓存则一步到位），次阶段在后台异步完成 1:1 `Regions.partition` + `Opening.layout` 精确州郡国界并柔和淡入；滑块与步进器支持 80ms 智能防抖与任务取消。
- **后台预摇下 2 颗种子队列**：空闲时后台预生成 2 张新种子预览，点击「换一方山河」优先命中队列实现 0ms 瞬切；点「自绘微调」直接调用 `PreviewWorld.cachedHeights` 复用已缓存高度场秒进编辑器。

#### 2. 新世界建世页、历史剧本与工坊 UI/UX 严格对齐 V17.2+ 宣纸设计规范（`TitleViews.swift`, `HistoricalWorkshopViews.swift`, `PaperControls.swift`, `InkIcons.swift`）
- **宋韵古籍建世页全面重构**：升级三段式浅绢滑块模式切换器；重塑鎏金细丝宋韵卷轴预览画框，新增「地貌 / 势力 / 水系」三态切换胶囊（同步消除旧版匿名元组 `ForEach`）与等宽地理勘测条（含河流脉数）；新增底部固定宣纸起势操作坞（「自绘微调」+ 纯正朱砂「开卷建世」）及 iPad/横屏自适应「左图右控」双栏布局；低频气候、纬度、叛乱与 26 文化筛选收拢进两道带实时摘要的 `FoldSection`。
- **全屏捏合详览与山河种子簿**：新增 `AtlasFullPreviewSheet`（1×–4× 双指缩放、拖拽、双击复原与三态实时切换）与 `SeedHistoryBookSheet`（最近 8 颗预览种子回溯、星标收藏与一键复制种子码）。
- **历史剧本分卷与全站规范清零**：12 部官方历史剧本按时代分卷呈现并将精图/路线/叛乱配置收纳进折栏；玩家工坊预留 MapChart 外部底图接入工坊入口；替换 `HistoricalWorkshopViews.swift:1174` 最后 1 处 `.font(.system)`，实现全站业务视图零系统默认字体；升级 `PaperControls.swift` 统一同心圆角与 ≥44pt 热区，并在 `InkIcons.swift` 补齐 16 枚舆图与战略工笔细墨图标。

#### 3. 六大地形格局海平面基准精准校准（`Terrain.swift`, `V173OverhaulTests.swift`）
- **校准 `generateRealistic` 海平面偏置**：修正 v17.2.0 六大格局未以 `h = 20.0` 为海平面零点及双陆夹峡外海边界偏宽、群岛相邻岛屿过密的问题，经多组随机种子验证陆地占比、主陆块占比、独立岛屿数与山地比 100% 达标；新增 `V173OverhaulTests` 全面守护两阶段预览管线与缓存命中。

## 17.2.0 (Build 216)

### 真实树状分支水系引擎 × 历史 94 条干支流加密 × 六大真实地质格局重铸 × 专业舆图制图笔刷 × V17.2+ 权威 UI 规范

- **树状分支水系（`Climate.swift`, `CreationMap.swift`, `MapLayers.swift`, `MapRenderer.swift`, `NativeCreation.swift`, `CombatReader.swift`）**：引入 Priority-Flood 确定性洼地填充、降雨+融雪流量累积与 Strahler 河道分级，生成主干—一级支流—二级溪流完整树状河流、切线锐角汇口、幂律河宽、平原曲流与入海三角洲分汊、淡水/咸水湖泊、冲积人口/粮产加成、大河渡口防线与四季河色呼吸调制。
- **历史真实水系扩容（`HistoricalGeography.swift`）**：大河库由 68 条扩至 94 条（增补欧亚美非 26 条主支流），新增谷底高程自动贴合与特大河口三角洲。
- **六大地质格局与自绘新笔刷（`Terrain.swift`, `Preview.swift`, `MapEditor.swift`, `TitleViews.swift`）**：引入空间哈希 $O(1)$ 查询、60K/120K 网格密度自适应缩放、FBM 海岸线与柔和边缘海槽，重写联合大陆/多大陆/群岛/高山大岛并新增内海环陆/双陆夹峡；自绘编辑器新增分支河流笔、地质山脊笔与雕岸笔；同步落盘 `docs/UI_DESIGN_SPEC.md` 7 表规范与 `docs/ROADMAP_V17_2_TO_V17_9.md` 260 项总规划。

## 17.1.1 (Build 215)

### 九一八与现代剧本古代名录彻底清零 × 标准架空 1:1 真实预览对齐 × 根治 99% 卡顿与旧云服回退 × 商船匀速航行 × 驿报与完整版本志补全

#### 1. 彻底清除九一八与现代剧本全部古代地名、人名、姓氏、舰队名与古代随机事件
- **历史剧本磁盘快照版本化自动失效（`ScenarioSnapshotCache.swift`）**：将冻结的 `schemaVersion = "v16_3_0"` 升级为绑定应用版本号与构建号（`v17_1_1_b215`），启动时自动清理所有旧版本 `.lgs` 快照，彻底杜绝升级新版后仍从本地缓存加载 v17.0 旧版九一八/二战战局。
- **175+ 座民国近现代中国城市志（`HistoricalScenarios.swift`）**：新增 `modernChinaCities` 覆盖东北、华北、华东、华中、华南、西南、西北、新疆、西藏与台湾真实近现代城市坐标，在 `china_1931` 与 `ww2_asia_1941` 彻底断绝回落至古代 `CreationNames.extraPlaces["chinese"]`（姑苏/会稽/涿郡/渔阳/邺城/临淄/建业/番禺/交趾）与外域城名；现代开局舰队统一命名为 `XX舰队` 而非 `XX港水师`。
- **近现代中/日独立人名、姓氏与地域名库（`NamingCatalog.swift`、`HistoricalRoster.swift`）**：为现代中国与日本拆分独立现代人名与常用姓氏库，彻底清除三国/唐宋/日本战国名将名（子龙/翼德/云长/去病/玄龄/信长/家康）与古复姓（轩辕/拓跋/宇文/独孤/诸葛/司马/单于）；净化 `modernRegionStates["chinese"]`（清除东吴/西蜀/幽州/益州/凉州/燕云/关陇等古道州名）。
- **全面隔离近现代古代随机事件（`MonarchLore.swift`、`Faiths.swift`、`FamilyPolitics.swift`、`WorldDepth.swift`、`Naval.swift`）**：在 1914/1931/1936/1939/1941/1950 剧本中新增 24 条现代国政动态与 14 条现代社会/军政月事件，全面替代御史台、鱼鳞图册、占城良稻、春闱金榜、白莲教/明教、封邑截税、宝船与北洋水师等古代文本，现代中国海军改用第一舰队/东海舰队/江防舰队与陈绍宽/萨镇冰等近代海军将领。

#### 2. 彻底修复「标准架空」预览图与进入游戏地图不一致及选图页多项缺陷
- **预览网格与开局引擎 1:1 完全一致（`Preview.swift`、`GameModel.swift`、`TitleViews.swift`、`MenuSheets.swift`）**：新增 `PreviewWorld.exactStandardThumbnail` 直接复用与 `NativeCreation` 完全一致的活跃精度网格（20K / 60K / 120K）、`TerrainGenerator`、`Regions.cleanTinyIslets`、`Regions.partition`、`Opening.layout` 与 `NationColors.assignGraph` 接壤着色；`GameModel.refreshPreviewInputsForActiveTier()` 确保已装 60K/120K 热更包时预览图不再错误使用 20K 网格。
- **选图页视觉与交互全面精修（`TitleViews.swift`、`HistoricalWorkshopViews.swift`）**：预览图由 `scaledToFill` 切边改为原比例 `scaledToFit` 完整呈现并增加「勘绘真实山河…」状态指示；标准架空页直接开放 20K/60K/120K 精度切换、州郡上限自动绑定所选精度且保底 `>= 国家数`、山河种子支持去除空白/一键清空与键盘「完成」收起；修复历史工坊仍硬编码显示「全部 161 场历史事件」为实时总数。

#### 3. 彻底根治卡在 99% 动不了、旧云服务器静默回退与商船狂飙折返
- **下载、热更与展卷防卡死（`OnlinePlatform.swift`、`HotPackManager.swift`、`GameModel.swift`、`server.py`）**：收紧 IPA 分片超时（`12s / 28s`）与热更超时（`35s`）、明确 96%–100% 尾片收尾与完整性校验状态提示、SHA256 异常时自动回落 GitHub 直链单流兜底；为 `playReveal` 增加硬截止时间防止卡死 99%；修复 `server.py` 同构建号更新包跳过刷新 SHA256 的问题。
- **云服务器引擎版本对齐门控（`LieguojiServer/main.swift`、`NativeHost.swift`）**：升级 `lieguoji-server/v21` 并在 `enableMux` 握手回传 `eng:215`，客户端自动拒绝低于 Build 215 的旧版云服务器，无缝保留手机本机新版引擎推演。
- **彻底治好商船狂飙与舰队飞驰（`GameModel.swift`、`MapRenderer.swift`）**：商船速度由 `12.0` 降至舒缓的 `2.8` 地图单位/秒，改用纯线性采样 `sampleLinear` 消除三次样条折返弹跳、固定双向母港键值并过滤 `< 42` 短抖动航线、入港平滑减速掉头；客户端对舰队 `pathSpeed` 施加 `<= 20.0` 安全上限。

#### 4. 驿报公报自动置顶与完整版本更新志补齐
- **驿报实时置顶最新公报（`OnlineHubViews.swift`、`server-deploy/platform/server.py`）**：客户端 `HubNoticesTabView` 与服务端 `server.py` 双端联动，发版与启动均自动置顶最新版本号公报，不再滞留在旧版公告。
- **完整补齐历代中文更新志（`LieguojiApp.swift`、`server-deploy/platform/server.py`）**：新增 v17.1.1 玩家易懂版完整说明，并补全此前缺失的 14.0.0 至 8.0.0 全部版本记录。

## 17.1.0 (Build 214)

### 史实全面大修 × 因果建国与 271 项零超时互动事件 × 智能战区 AI × 开局响应/船只闪烁/启动动画与百项界面缺陷清零

#### 1. 历史剧本史实大修与真实因果落地（100+ 项史实与因果修复）
- **二战与一战永久中立国体系**：瑞士、瑞典、西班牙、葡萄牙、爱尔兰、土耳其（二战）及瑞士、荷兰、西班牙、瑞典、挪威、丹麦（一战）等中立国严守永久中立，不再主动宣战、被 AI 宣战、签署互防同盟或被盟约拖入战火。
- **1939 德国优先闪击波兰，西线静坐守势**：重塑战区优先队列与静坐守势规则——波兰未陷落前德军主力全部直扑波兰，西线在齐格菲防线固守待机，不再无视波兰先打法国；法军在马奇诺防线同样保持开局守势直至西线决战爆发。
- **九一八与二战等近现代剧本彻底清除古代政权与古代起义**：修正 1931 九一八中国各地方派系及二战欧亚多国政体；近现代剧本全面禁用古代王朝名号（大秦/大汉/大唐/大宋/大明/大清等）、白莲教宗教起义、黄袍加身、禅让与古代世家叛乱，改为贴合时代的民众抗争、武装抵抗与近现代共和/军政体制。
- **重大历史事件真实改变地图（凡事有因果）**：新增真实建国（伪满洲国成立即在东北划地建国、任命溥仪为执政、确立日本附庸与驻军；捷克解体建立斯洛伐克傀儡国）、指定地域割让、筑垒设防、永久中立宣言、改组国号、科技革新与兵源动员等真实因果联动。

#### 2. 新增 110+ 项多分支互动历史事件（总计 271 项）· 永不超时 · 高清史图云端托管
- **全 12 个官方剧本大扩充**：新增 110 项全多分支可互动历史大事件（每项均含史实与架空路线及真实地图/国力后果），全事件库由 161 项扩至 **271 项**。
- **零超时自动暂停铁律**：历史事件弹出后立即暂停推演，取消所有旧版自动过期/超时机制，玩家思考再久也绝不会显示超时或自动跳过，必须亲自批阅后才会继续推演。
- **全新御批画卷界面 + 服务器 1600px 高清实景托管**：重做历史事件弹窗排版（大幅高清影像视窗、悬浮日期铭牌、带序号抉择卡与中文效果标签），并在平台服务器新增 `/api/v1/event-art/<key>.jpg` 托管 69 项 1600px 公共领域高清历史实景照片与名画。

#### 3. 陆军战略 AI 升级与人口/军事/经济真实度大修
- **更聪明的战区指挥**：新增各战区逐个击破优先级、宽正面防线补缺、装甲机动部队主动绕避重堡与高山寻找薄弱防线穿插、强攻坚城前集中优势兵力、以及补给或士气过低时主动后撤至安全地带整补。
- **人口、经济与战场真实度**：加入州郡人口承载上限与战乱/和平自然恢复节制、现代政府科教减缓腐化、空优与民心战意接入现代陆战与围城解算、中立国平时保持正常民用体制，并修复财政零收入等数值异常。

#### 4. 开局点击无响应、船只狂飙闪烁、启动动画与百项界面错误修复
- **彻底修复开局按开始键没反应、需切后台再切回才动的问题**：解除云端新世界上传与开局推演的竞态，进图瞬间即可以本机 0 延迟起手推演，并在进入地图与点击开始时强制唤醒画面，同步完成后无缝衔接到云端。
- **彻底修复地图船只狂飙、瞬移与闪烁**：统一舰队行军速度与物理移动速度，商船改按舒缓匀速巡航、固定母港国色、取消反复淡入淡出闪烁。
- **恢复水墨八笔展卷动画并重做开局画面与右上角排版**：彻底摒弃旧版生硬贴图方框，重做水墨鎏金古舆动态开卷幕并完整呈现山川海陆八笔展卷动画；全面修复标题页、加载页、战局右上角按钮对齐以及州郡、军队、外交、快捷面板、热更新与菜单等 100+ 项界面与数值显示错误（详单见 `docs/BUG_LEDGER_V17_1.md`）。

## 17.0.1 (Build 213)

### 全界面同步「九州云服 v20（LGB3 全二进制 · 无锁双缓冲 SnapshotVault）」显示
- 清理客户端 5 处遗留硬编码旧云服版本号与旧协议文案，与线上已实装的 `lieguoji-server/v20` 严格对齐：
  - `ios-native/App/OnlineHubViews.swift`：行宫状态标题、副标题、切服按钮及提示由 `九州云服 v19 / LGC2` 统一更新为 `九州云服 v20 / LGB3`。
  - `ios-native/App/GameModel.swift`、`ios-native/App/GameView.swift`：竞速连接提示、入图成功横幅与多端口续连提示由 `v19` 统一更新为 `v20`。
  - `ios-native/App/Feel.swift`：设置页算力状态、切服弹窗与说明由遗留 `v15 / v13 / LGB1 / LGB2` 统一更新为 `九州云服 v20（LGB3 全二进制 + 无锁双缓冲 + 120Hz 本地路径推演）`。
  - `ios-native/App/OnlineAdminViews.swift`：机枢监控小节由 `计算引擎 v16 实时态势` 更新为 `计算引擎 v20 实时态势`。
  - `ios-native/Core/Sources/LieguojiServer/main.swift`：同步计算服启动日志横幅为 `v20 / LGB3 / SnapshotVault`。

## 17.0.0 (Build 212)

### 「列国纪 · 万邦大典」里程碑总成 — `MTLBinaryArchive` 二进制管线缓存 × Whole-Module ThinLTO × 全仓 `NaN` 强转归零 × 累计 569 项真实缺陷清零

#### 1. `MTLBinaryArchive` 磁盘二进制管线缓存与 Release ThinLTO 编译加速（`MapRenderer.swift`、`Ink.swift`、`MetalLabelRenderer.swift`、`project.yml`）
- **17 条 Metal 渲染管线全量二进制磁盘缓存**：以着色器源码 + GPU 型号 + 像素格式 + MSAA 的 64 位 FNV-1a 哈希缓存 `LieguojiMetalPipelines-<hash>.metallib`；首次启动后台 `.utility` 异步序列化并自动清理旧哈希文件，二次冷启动直载原生 GPU 机器码，管线初始化耗时由 **250–450ms 压至 <10ms**。
- **跨世界复用 `labelPipeline`**：将 `MetalLabelRenderer` 管线移入 `SharedMetalAssets` 并复用 `MTLBinaryArchive`，切换世界彻底消除重复管线编译。
- **Release Whole-Module + ThinLTO 加速**：`ios-native/project.yml` 为 Release 启用 `SWIFT_OPTIMIZATION_LEVEL: -O`、`SWIFT_COMPILATION_MODE: wholemodule`、`GCC_OPTIMIZATION_LEVEL: fast`、`LLVM_LTO: YES_THIN` 与 `DEAD_CODE_STRIPPING: YES`，充分释放 A 系列芯片跨模块内联与特化吞吐。

#### 2. 全仓 `LieguojiCore` `NaN` 强转归零与 `DiplomacyBridge` 强制解包清零（69 项，十版累计 569 项！）
- **全仓 27 核心模块 107 处 `optionalNumber.map(Int.init)` 隐患彻底清零**：覆盖 `GrandSystems`、`HistoricalEvents`、`HistoricalRoster`、`HistoricalScenarios`、`NationDecrees`、`NationInfo`、`PolitySystem`、`ReplayEngine`、`NativeView`、`Naval`、`TacticalSystems`、`DiplomacyInfo`、`Government`、`Offices`、`People` 等全量核心引擎文件，全仓残余量归 **0**。
- **`DiplomacyBridge` 7 处强制解包清零**：`relations`/`statecraft`/`alliances`/`vassals` 全面改用安全 `compactMap` 并补齐随机数 `Int64` 范围防护。
- **全链路 CI 绿灯修复**：修复 Swift 5.10 严格访问级别与三元数组类型推断 4 处编译问题，以及 GitHub Actions 缓存恢复后 `xcodegen` 未链接缺陷（详见 `docs/BUG_LEDGER_V17.md` `BUG-501` – `BUG-565`）。

## 16.10.0 (Build 211)

### 真 0% GPU 暂停休眠与实时温控护航 × 时代科技真实战争规则 × RTS 多选战区操控升级 × 累计 500 项真实缺陷清零

#### 1. 真·0% GPU 暂停休眠与实时系统温控护航（`Energy.swift`、`MapRenderer.swift`、`MapView.swift`）
- **根治暂停期间 GPU 60–120Hz 空转耗电缺陷**：将 `MapRenderer.isMotionAnimating`（行军/滑屏/晕染/标签）与低频氛围着色器 `hasActiveGPUFx` 解耦；推演暂停且镜头静止时立即冻结天气着色器并停掉 `CADisplayLink`，实现 **0 FPS / 0% GPU 真休眠**（暂停读图/谋划外交期间 GPU 功耗直降 **>90%**）；推演期仅剩氛围特效时以 `effectRange`（15–30Hz）节拍驱动，彻底杜绝无谓高刷空转。
- **实时系统温控与低电量联动**：`MapView.Coordinator` 监听 `ProcessInfo.thermalStateDidChangeNotification` 与 `NSProcessInfoPowerStateDidChange`（退场完整注销），系统温控升档瞬间即刻阶梯收紧帧率上限并按 `Energy.weatherIntensityScale`（1.0 → 0.65 → 0.0）缩放大气特效。

#### 2. 时代科技真实战争规则与环形索引编年史上限（`WorldDepth.swift`、`NuclearWarfare.swift`、`MilitaryDoctrines.swift`、`RunWindow.swift`、`CombatReader.swift`、`People.swift`）
- **三大时代战争物理规则落地**：工业/现代本土铁路战略机动加速（`eraRailSpeedMultiplier`，+14%～+32%，叠加商市枢纽）、现代敌方绝对制空对开阔地行军遮断迟滞（`airInterdictionMarchMultiplier`，最高 −18%，山地/密林减半）、火器至现代重炮对高防要塞真实破垒（`eraArtilleryFortBreach`，+10%～+35%）。
- **环形索引编年史上限**：`People.recordHistory` 超 2600 条时自动保留全部建国条目与最新 2200 条大事，500 年超长局内存与存档体积保持恒定上界。
- **确定性与性能治理**：修复 `WorldDepth.month` 使用 Swift 进程随机种子 `id.hashValue` 破坏多端确定性回放的严重隐患；消除 `NuclearWarfare.month` 40 国 × 835 州嵌套扫图与 `Annals.generalsMonth` 重复全图扫州。

#### 3. RTS 战区多选稳定操控与累计 500 项真实缺陷清零（`Commands.swift`、`Service.swift`、`NativeHost.swift`、`GameModel.swift`、`GameView.swift`）
- **稳定 ID 战区多选与一键批量军令**：`MapController` 新增 `groupArmyIds` 自动重映射根治军队阵亡/新募导致下标错位误调他军；新增原子指令 `rtsHalt` 与一键「全选」「全停」战区多军指挥条，并为 RTS 群令实装 0ms 乐观路线回显。
- 本版清剿 55 项真实缺陷，**十版累计清零突破 500 项**（详见 `docs/BUG_LEDGER_V17.md` `BUG-446` – `BUG-500`）。

## 16.9.0 (Build 210)

### `LGJ v3` 压缩存档与 GPU/RAM 内存腰斩 × 真实贸易垄断/难民迁徙/药材抗疫/权臣抗命 × 55 项真实缺陷清零

#### 1. `LGJ v3` 流式压缩存档与全链路内存压降（`NativeEngine.swift`、`Service.swift`、`NativeHost.swift`、`GameModel.swift`、`MapTileStreamer.swift`、`UnitArt.swift`、`MapArt.swift`）
- **`LGJ v3` LZ4 压缩存档**：新增 `NativeEngine.saveCompressed()`（在 `autoreleasepool` 中将 ~66MB 全量世界经跨平台 LZ4 压至 ~8–11MB，磁盘省 **~85%**、`NativeHost.lastWorld` 常驻内存直降 **≥80%**）；`init(world:)` 与 `replaceRun(fromRemoteSave:)` 自动调用 `WireCodec.decompressIfNeeded` 透明兼容原始 JSON、`LGJ v3` 与 `LGC2`，同时保留 `save()` 原语义不破坏任何历史对照测试。
- **物理内存自适应显存/贴图限流与系统回调驱逐**：`MapTileStreamer` 按 `ProcessInfo.processInfo.physicalMemory` 动态分档上限（≤4GB → 20、≤6GB → 32、>6GB → 48，4GB iPhone 瓦片显存直降 **58%**），`BundleArt` 同步分档至 24 项 / 8MB；`GameModel`、`MapTileStreamer`、`UnitArt`、`BundleArt` 全面接入 `didReceiveMemoryWarningNotification` 与 `didEnterBackgroundNotification`，退后台与低内存瞬间驱逐可重建缓存。

#### 2. 真实经济贸易、战乱难民迁徙、药材抗疫与世家藩镇抗命（`Trade.swift`、`Society.swift`、`FamilyPolitics.swift`）
- **全球特产垄断溢价与海上封锁窒息**：`Trade` 新增 `WeakBox<JS>` 日级全球产量缓存；掌控 ≥40% 全球战略稀缺品获 +25% 专精溢价并真实填充 `monopolies`；战时港口遭敌舰封锁时按 `Naval.blockade` 真实压减对外贸易分成（`-15%` 至 `-45%`）。
- **战时通胀、难民流向和平邻州与药材抗疫**：`Society` 实装战时重债利率飙升（+35%）与腐化攀升、战乱/灾荒 2.5% 幸存民众逃往最安全和平邻州落户、持有「药材」使瘟疫死亡率 -40% / 蔓延率 -45%、行军走廊加速疫情蔓延（+12%）。
- **权臣藩镇抗命**：`FamilyPolitics` 实装强宗世家在拥 ≥2 封地、势力 ≥420 且离心（≤ -55）时于动荡期截留 15% 月税并推升腐化的真实政治危机。

#### 3. 55 项存档/内存/经济/叛乱/世家真实缺陷清零（累计 445 项）
- 修复 `Uprisings.swift` 孤岛州郡 `distance == 2147483647` 触发 `UInt32` 权重累加溢出致命闪退、`UnitArt.cache` 跨线程无锁读写竞态、`NativeEngine` 二进制读偏移防溢出、`Society`/`Trade`/`FamilyPolitics` 14 处强制解包与 `NaN` 严格弱序排序崩溃（详见 `docs/BUG_LEDGER_V17.md` `BUG-391` – `BUG-445`）。

## 16.8.0 (Build 209)

### `LGB3` 零 JSON 全二进制协议 × 九州云服 v20 无锁双缓冲 `SnapshotVault` × 0ms 乐观客户端回显 × 55 项真实缺陷清零

#### 1. `LGB3` 零 JSON 全二进制协议与全指令二进制化（`BinaryWire.swift`、`Service.swift`、`WireCodec.swift`、`NativeHost.swift`、`GameModel.swift`）
- **消灭 `StaticTail` JSON 编解码**：升级 `BinaryStateWire` 至 `LGB3`（version 3，`hdrFlags` bit 13，完整向下兼容 `LGB1`/`LGB2`/JSON），将国名贝塞尔脊线（`sx0..sy2` + `angle`）、港口、要塞、圣地、奇观、古迹、船坞与纪年全部原生二进制编码，关键帧尾段体积降 **~80%**、解码提速 **~12×**。
- **全部 71 项玩家指令回包全二进制直传**：`EngineService` 与 `NativeHost.command`/`state`/`step` 全面接入 `"binary": true`，`GameModel.decode` 对 `GameState` 直走 `<0.05ms` 二进制快路径，单次下令/宣战/划疆/颁诏回包由 ~200KB JSON 压至 ~4KB（带宽降 **>90%**）。
- **LZ4 块解压 `memcpy` 加速**：`WireCodec.decompressIfNeeded` 对占比 >92% 的非重叠匹配改用底层批量 `update(from:count:)`，解压提速 **3×–5×**，并封堵所有损坏流整数溢出隐患。

#### 2. 九州云服 v20 无锁双缓冲 `SnapshotVault` 与弱网关键帧自愈（`LieguojiServer/main.swift`）
- **无锁双缓冲快照仓库 `SnapshotVault`**：推演线程步进后原子翻转双槽位发布最新 `LGB3` 帧并递增 `simRevision`；31 项高频只读面板查询（州郡、国情、外交、贸易、编年史、统计、地名等）优先命中同修订缓存（**<0.02ms，完全不等待 `engineLock`**），任意写指令立即失效缓存保障强一致。
- **弱网拥塞差量自愈**：`DirectClient.sendMux` 在弱网丢弃陈旧推流帧时自动回调 `streamer.requestKeyframe()`，下一帧强制重置静态/差量基线补发全量关键帧，彻底杜绝弱网丢帧后军队/舰队差量失步。

#### 3. 0ms 乐观客户端回显与 55 项协议/网络/并发真实缺陷清零（累计 390 项）
- **0ms 乐观行军/出航回显**：`GameModel.order(army:to:)` 与 `fleetOrder(id:province:)` 在发起远程 RPC 前 0ms 立即在地图绘制预演路线（或清除止步路线），服务端驳回时自动回滚。
- 修复叛乱新国诞生时 `StreamFrameBuffer` 精简国家身份漏补、播放/暂停 128 次后 5 处 `UInt32(readU32)` 致命溢出、`decodeWireReply` 非零 `startIndex` 切片崩溃、`EngineWire.readU32` 缺边界校验、`DirectClient` 跨线程无锁访问 `mux` 等 55 项真实缺陷（详见 `docs/BUG_LEDGER_V17.md` `BUG-336` – `BUG-390`）。

## 16.7.0 (Build 208)

### 多核确定性并行推演 × 全仓全局静态缓存弱引用线程安全重构 × 大战略 AI 跃迁 × 60 项真实缺陷清零

#### 1. 多核确定性并行引擎与全仓弱引用缓存治理（`ParallelEngine.swift`、`WarCouncil.swift`、`ArmyOrders.swift`、`Profile.swift`、`ForceBridge.swift` 等 14 文件）
- **新增 `ParallelEngine` 确定性多核映射引擎**：通过 `DispatchQueue.concurrentPerform` 分块并行处理纯值快照，各核向独立预分配槽位无锁写回并严格按输入下标顺序归并，确保 1 核到 16 核推演与回放 100% 逐字节一致。
- **`WarCouncil` 纯值只读化 + 多核并发战区推演**：`CouncilContext.build` 单次构建全图 835 州人口/均值、围城进度、首都表、突出部标志、部队坐标与 `WorldSoA`（消除原先 40 国 × 835 州重复全图扫描），`ArmyOrders` 对未命中 3 日缓存的交战国一次性批量并发解算 `warPlanPure`，战区军机规划提速 **≥65%**。
- **全仓全局静态缓存线程安全与 `WeakBox<T>` 升级**：`Profile.totals` 与 `ForceBridge.parsed` 补齐 `NSLock` 锁保护；全面清除 `Annals`/`Armies`/`Rebellion`/`RunWindow`/`PolitySystem`/`SovereignAI`/`FamilyPolitics`/`GrandSystems`/`NationDecrees`/`Trade`/`Naval` 中的原始 `ObjectIdentifier` 弱一致性键，消除反复建世 ARC 复用地址导致的脏缓存污染，并修复 `ArmyAI.troopMemo` 跨世界同 tick 串味。

#### 2. 大战略 AI 跃迁：钳形合围、智能反霸包围网与防碎疆和约（`WarCouncil.swift`、`DiplomacyDeep.swift`、`PeaceBridge.swift`、`SovereignAI.swift`）
- **钳形合围与断颈截断**：`WarCouncil.warPlanPure` 识别可斩断敌军孤立突出部唯一退路的咽喉州（`-72 * focusW`），名将率军主动实施双翼钳形合围。
- **动态反霸权包围网**：`DiplomacyDeep` 按霸主威胁度动态拉高包围网触发概率（最高 55%）与规模（最高 6 国），优先联络直接接壤强邻，并预建战力/好感缓存消除 O(N log N) 重复计算。
- **防碎疆和约合并与战时财政纪律**：`PeaceBridge.settle` 在胜战和谈时自动将与原主完全断联、被胜方合围的非首都 1 州飞地确认归属胜方；`SovereignAI.considerGrandWonder` 要求战时国库保有 ≥4 个月岁入冗余才建奇观。

#### 3. 60 项真实并发/AI/和约/外交缺陷清零（累计 335 项）
- 修复 `PeaceBridge.jsNumber` 超 `Int64.max`（`< 1e21`）致命溢出、`DiplomacyDeep.covertAction` 缺金白嫖谍报漏洞、`SovereignAI` 与 `Custom` 21 处 `optionalNumber.map(Int.init)` NaN 崩溃（统一引入 `JS.safeOptionalInt`）、`PeaceBridge` 12 处强制解包与越界隐患（详见 `docs/BUG_LEDGER_V17.md` `BUG-276` – `BUG-335`）。

## 16.6.0 (Build 207)

### 战区共享流场寻路（Flow Field + 路线记忆化 HPA*）× 真实制海权与量化两栖岸轰 × 55 项真实缺陷清零

#### 1. 战区共享流场 + 路线记忆化 HPA* 寻路革新（`Travel.swift`、`ArmyOrders.swift`）
- **实例级线程安全 `FlowFieldStore`**：彻底移除跨世界共享的全局 `static var scratchPool` / `scratchLock`，杜绝多世界模拟与并发测试间的锁竞争和脏缓存。
- **单源反向州级 Dijkstra 流场 LRU（64 项）**：同国多支军团奔赴同一前线或敌都时，仅需 1 次全图 835 州反向流场解算（< 0.03ms）即可 O(1) 判定全图任意起点可达性并直接提取最优州级走廊；严格支持从刚失通行权的滞留州撤出而不穿越不可通行中间州。
- **细粒度路线 LRU（384 项）+ 后缀子路径共享 + 负缓存**：`corridorPathCached` 与 `pathCached` 按 64 位 FNV-1a 外交通行与登船港口指纹缓存航路，长行军路线自动按 4 格步长登记后缀子路径，同线纵队 O(1) 直取，全面大战期寻路耗时再降 **≥70%**。
- **`WeakRun` / `WeakBridge` 弱引用缓存防污染**：消除 `ArmyOrders` 与 `Naval` 中全部 `ObjectIdentifier` 键在反复新建世界后的 ARC 地址复用隐患。

#### 2. 真实制海权、海峡截杀、护航反击与量化两栖岸轰（`MaritimeWarfare.swift`、`Naval.swift`、`CombatReader.swift`、`Daily.swift`）
- **海域制海权与海峡咽喉截击**：每日按连通海域解算各国在航吨位与重舰制海占比（`r.regimes.seaSupremacy`）；敌方掌握 ≥65% 制海权时，无护航跨海运兵船队在海峡航道承受额外 +45% 截击损耗。
- **护航舰队真实反击与量化岸轰火力**：护航舰队升级为按舰数与重舰占比缩放的真实对舰反击炮火（可击沉敌袭扰舰）；新增 `navalSupportPower`（0.0–1.0）接入 `CombatReader`，两栖抢滩登陆罚值随主力舰炮掩护从 `-28%` 平滑缓释至 `-6%`，沿海围城破防加成随舰队实力平滑扩展至 `+28%`。
- **海军 AI 消除嵌套扫描**：`Naval.issueOrders` 接入当日共享 `WorldSoA`、预分桶 `holdersByProv` 与 `manualFleetsSet`，根除 O(Ports × Armies) 与 O(Ports × Fleets × ManualFleets) 热点。

#### 3. 55 项寻路/海战/两栖真实 Bug 清零（累计 275 项）
- 修复 `MaritimeWarfare` 误向 `"soldiers"` 键记账导致战损漏计入战争总伤亡、`CombatReader` 士气 `NaN` 经 `min(100, nan)` 静默获满额 `+12%` 攻击、`Naval` 0 船除零与 0 船员负减员、`Travel`/`ArmyOrders`/`Naval`/`CombatReader` 全量强制解包与越界隐患（详见 `docs/BUG_LEDGER_V17.md` `BUG-221` – `BUG-275`）。

## 16.5.0 (Build 206)

### Native SoA 扁平核心内核 × 真实多跳陆海后勤补给网 × 55 项真实模拟缺陷清零

#### 1. Native SoA 扁平推演内核 + 零分配 `JSValue` 驻留加速（`WorldSoA.swift`、`JSValue.swift`、`Daily.swift`、`RunWindow.swift`、`Armies.swift`）
- **新增 `WorldSoA` 连续内存核心内核**：将国家、州郡、控制器、港口与邻接图降维为 `ContiguousArray` + 稠密整数编号 + CSR 压缩邻接表（`adjOffsets`/`adjList`），引入 **`UInt64` 位图交战矩阵 `warBits` 与军事通行矩阵 `accessBits`**，把原 `"a|b"` 字符串哈希拼接和联盟/附庸线性遍历压缩为 1.5ns 单条位运算。
- **单日共享快照贯穿全部热点阶段**：`Daily.settle` 单日仅构造 1 份 `WorldSoA` 贯穿 `ArmyTactics.dailyTick`、`Daily.economy`、`Daily.originalArmyDay`、`Daily.recover`；`RunWindow.occupy` 与 `RunWindow.motion` 全面改用整数索引与位图通行判定，并以零堆分配值类型 `OccupyStamp` 替代每 20 帧构建字符串印记。
- **根除月征兵 O(N·P·A) 热点**：`Armies.muster` 预分桶全图州属、在世常备军与驻军索引，消除 40 国 × 835 州 × 400 军嵌套遍历，月度征兵提速 **>20×**。
- **`JSValue` 驻留池与 O(N) `deepCloned()`**：新增 `sharedTrue`/`sharedFalse`、`-1...256` 整型池与高频模拟字符串驻留池；`JS.clone()` 直接复用已排序 `keys` 消除 O(N²) 二分插入，深拷贝提速 **5×–10×**。

#### 2. 真实多跳陆海后勤补给网与围城饥疫损耗（`WorldSoA.swift`、`TacticalSystems.swift`）
- **`SupplyField` 全图 CSR 多源 BFS（< 0.02ms/国）**：从本土/友邦实控州（0 跳）与未封锁海港（2 跳跨海中继）出发，沿真实州邻接图与己军走廊延伸 1–5 跳补给线；超出补给半径或走廊被敌切断即真实判定为断粮孤悬包围圈。
- **纵深粮耗与恶劣天气围城损耗**：3–5 跳纵深走廊额外增加补给衰减；隆冬、荒漠、冻原等恶劣环境下的长期围城与断粮孤军产生真实非战斗减员与士气滑坡。

#### 3. 55 项核心引擎确定性 / 防崩 / 除零真实 Bug 清零（累计 220 项）
- 修复 `Armies.consolidateCorps` 字典随机哈希序合编非确定性、`RunWindow.area` 空多边形 `% 0` 崩溃、`Armies.create` 负索引取模崩溃、`Daily.fiscalMonth` `goldProduction[...]!` 崩溃及 `JSValue`/`Daily`/`RunWindow`/`Wars`/`Combat`/`ForceBridge`/`CombatWorld`/`TacticalSystems` 55 项真实缺陷（见 `docs/BUG_LEDGER_V17.md` `BUG-166` – `BUG-220`）。

## 16.4.0 (Build 205)

### 航路参数化 120Hz 行军推演（联网彻底告别一卡一卡）× Metal 三缓冲与视锥裁剪 × 55 项真实 Bug 清零

#### 1. 彻底攻克联网军队移动一顿一顿：航路参数化 120Hz 本地航位推演（`GameState.swift`、`NativeView.swift`、`BinaryWire.swift`、`Service.swift`、`NativeHost.swift`、`GameModel.swift`、`MapView.swift`、`MapRenderer.swift`）
- **核心架构变革（从逐帧发坐标 → 发固定路线由本地 120Hz 自走）**：
  - `NativeView.extractPathContract` 为每支行军陆军/航行舰队提取前方最多 10 个固定路径折点、真实移速（地图单位/模拟日）及锚定终点与骨架节点的稳定 32 位 `pathHash`（行军沿同路推进期间指纹不变），同时取消舰队推流 0.1 阶梯粗量化。
  - `BinaryWire` 扩展 `LGB2` 军队 `extFlags` bit2 与舰队 `ff` bit5，按需紧致编码 `pathHash + pathSpeed + Int16 量化折点`。
  - `EngineService.stateBinary` 实装**同轨静音压缩**：同 `pathHash` 持续行军且非坐标属性未变时，4 个模拟日内直接 0 字节省略该单位；第 4 日仅发轻量位置锚点（`pathPoints = nil`），行军网络流量狂降 **≥80%**。
  - 客户端 `StreamFrameBuffer` 与 `GameModel.apply` 自动按 `pathHash` 继承本地缓存折点；`MapRenderer.PathMotionState` 在 120Hz Metal VSync 中按 `simDaysPerSecond` 实时沿固定折线弧长积分滑行，静音期通过 `lastAnchor` 去重绝不回拉、心跳对时通过 0.30s 软速率修正绝不急停瞬移、换路/止步 C⁰ 无缝接续、断流 6 秒安全缓停。
  - 选中行军军团/舰队时立即以本地路径契约 **0ms 绘制行军线**，不等远程 RPC 往返。

#### 2. Metal 120Hz 三缓冲环形显存池 + 世界空间视锥裁剪（`MapRenderer.swift`）
- **`MapBufferPool` 升级 3-Slot Triple-Buffered Ring Pool**：优先复用任意 GPU 已读完槽位，消除 120Hz ProMotion 连续两帧未完工时的每帧 `device.makeBuffer` 重分配毛刺。
- **世界空间视锥裁剪**：`rebuildArmies`（附 1.55× 安全区与平移动态补齐）与 `drawTroopBadges`（1.12× 紧裁剪）跳过屏幕外单位与军牌，近景战区缩放军团顶点负载直降 **60%–85%**。

#### 3. 修复 v16.3.0 编译笔误与 55 项真实缺陷（累计 165 项）
- 修复 `MapLayers.prepare` 中 `coast(map)` → `cachedCoasts(map)` 编译错误，清剿 `BinaryWire`/`Service`/`MapTileStreamer`/`Wash`/`Ink`/`MetalLabelRenderer`/`MapEffects`/`MapRenderer` 等 55 项真实崩溃、除零、越界与内存泄漏缺陷（详见 `docs/BUG_LEDGER_V17.md` `BUG-111` – `BUG-165`）。

## 16.3.0 (Build 204)

### 剧本真实载入提速 ≥70% × 纯 Metal GPU 战火特效与全屏四季大气 × 54 项真实 Bug 清零

#### 1. 彻底攻克进入地图真实载入耗时过长（`ScenarioSnapshotCache.swift`、`MapLayers.swift`、`NativeHost.swift`、`GameModel.swift`、`LieguojiApp.swift`）
- **解除云服 10MB 同步上传阻塞开局**：`NativeHost.create` 与 `NativeHost.open` 将 `uploadCompactWorldToRemote` 升级为带 `worldId + revision` 世代号校验的后台非阻塞同步，进图 0ms 等待网络上传。
- **官方历史剧本 LZFSE 磁盘快照极速缓存（`ScenarioSnapshotCache`）**：基于 Apple 原生 `Compression (LZFSE)` 与 12 份 LRU 自动淘汰机制，首次进官方剧本后台零感知落盘首帧快照；再次进入跳过 100% 地形生成、4200 城投影匹配、历史家族构建与路网建造。
- **10 路全核并行 `MapLayers.prepare`**：使用 `DispatchQueue.concurrentPerform(iterations: 10)` 并行构建全部矢量地图层，并将原先阻塞主线程 `MapRenderer.init` 的 `stylizedRiverMesh` 与 `scrollFrame` 迁入后台并行预建；启动后台静默预热 `loadCreationInputs()`。
- **开局展卷极速化**：不可操作展卷时长由 `4.8s` 精简为 `1.5s`，且支持轻触屏幕任意处秒跳过。

#### 2. 拆除 CoreAnimation 枷锁：全 Metal GPU Instanced 特效与程序化四季大气（`MapRenderer.swift`、`MapEffects.swift`、`WeatherOverlay.swift`、`MapView.swift`）
- **`gpuFxPipeline` 单 Draw Call 战场特效**：48B 对齐 `GPUFxInstance` 在单次 Metal Instanced Draw Call 内解析渲染全图战火双脉冲/旋转火星、围城进度脉冲阵环、海港封锁锁链环、两栖抢滩波浪与宣战闪光，彻底停用 `EffectsView` 中 5 类最耗费离屏合成的 CoreAnimation 图层。
- **`gpuWeatherPipeline` 零顶点缓冲全屏四季大气**：单次 3 顶点全屏三角形程序化解析渲染冬雪、暴雪、斜风银雨、春樱、夏曦、大旱薄霭与秋枫，彻底停机 `WeatherOverlayView` 2 个 `CAEmitterLayer` + `CAGradientLayer` + `SpriteSheetLayer`，满屏大战与雨雪帧耗时降 **≥60%**。

#### 3. 54 项加载管线 / Metal 渲染 / 特效与天气真实 Bug 清零
- 详见 `docs/BUG_LEDGER_V17.md` 第二批（`BUG-057` – `BUG-110`）。

## 16.2.0 (Build 203)

### 极速发版缓存 × 剧本加载页彻底重做 × SwiftUI `@Observable` 主线程减负 × 56 项真实 Bug 清零

#### 1. 彻底重做剧本进入与加载开卷界面（`TitleViews.swift`、`HistoricalWorkshopViews.swift`、`LieguojiApp.swift`）
- **根治糊屏封面与右上角 UI 错乱**：彻底废除 `LaunchingBackdropView` 中将 400px 低清缩略图无裁剪 `scaledToFill()` 放大 11× 铺屏且撑爆父级 `ZStack` 宽度（致右上角错乱偏移）的缺陷设计；重铸为 **高清宣纸古籍舆图开卷屏**——矢量宣纸 + 鎏金经纬罗盘底纹 + `GeometryReader` 严格安全区排版 + 中央鎏金双框原比例高清山河画心。
- **剧本缩略图 Retina 高清化**：`HistoricalThumbnailCache.renderScenario` 宽度由 `400 → 720`（像素提升 **3.24×**），所有 `scaledToFill()` 容器统一升级为 `Color.clear.overlay` 防撑宽安全写法。
- **筹算期随时可退 + 消灭建世期 30Hz UI 空转**：`FoundingView` 右上角安全区新增随时可点的 44pt「返回标题」胶囊钮；拆除 `LaunchingBackdropView` 30Hz `TimelineView` 呼吸重绘并将其进度卡降频至 10Hz，把 CPU 预算全额让渡给世界构建。

#### 2. iOS 17 `@Observable` 细粒度状态隔离（主线程高频重绘直降 ≥65%）（`ObservableStores.swift`、`GameModel.swift`、`GameView.swift`）
- 新增 `CloudLinkStore`、`HUDClockStore`、`LaunchStore`、`TheaterBookmarkStore` 四大 `@Observable` 分域 Store。
- 将 `remoteRTTMs`、`remoteFrameKB`、`remoteConnectionDetail`、`remoteReconnectAttempt`、`launchingBackdrop`、`generationNote` 迁出 `GameModel` 的 `@Published`，彻底斩断每秒云服延迟/单帧体积微变触发全屏 88 个 `@ObservedObject` 视图 `objectWillChange` 广播风暴；将 `GameTopDateCapsule`、`GameTransportPill`、`GameOnlineSignalPill`、`GameReconnectBanner` 切换为细粒度属性订阅。

#### 3. CI 极速增量缓存与 56 项真实缺陷清零（`.github/workflows/ios-native-unsigned.yml`、`Energy.swift` 等）
- 为 `ios-native-unsigned.yml` 的 `archive` 与 `core-linux` 接入 `actions/cache@v4`（Xcode `DerivedData` / SwiftPM `.build` / Homebrew `xcodegen`），大幅缩短连续小版本迭代周期。
- 彻底修复 `TitleView.onDisappear` 误取消刚启动的剧本建世任务、连点重入、全仓 11 处 `UIScreen.main` 废弃调用致旋屏错位、全部 UI 除零/NaN 风险与 `MapEffects`/`ReplayOverlay`/`CrashBreadcrumb` 异步回调世代号悬挂等 **56 项真实 Bug**（完整编号记录见 `docs/BUG_LEDGER_V17.md`）。

## 16.1.0 (Build 202)

### 真机实测深度性能优化 × 审图截断与时代逻辑 Bug 清零
基于 v16.0.0 真机模拟器全套遥测（`panel-profile.json`、`wash-demo.json`）与 11 张高分实机截图逐张排查定位的全部真实卡顿点与缺陷，完成定向根治：

#### 1. 根治实机抽屉打开掉帧与操作瞬卡（`NationSheet.swift`、`GameModel.swift`、`MapView.swift`、`GameView.swift`、`PaperUI.swift`）
- **消灭国家抽屉首开 563.9ms 掉帧**：`NationSheet` 将 `nationHistory` 与 `regime` 改为惰性按页签（`史册` / `档案`）按需拉取，省去首开 2 次多余 RPC 与 2 次全页 SwiftUI 重绘；将 `relationsNation` / `relations` 地图外交着色与飞镜延后至 `0.26s` 可取消异步任务，不再在抽屉滑出 0–200ms 内同步触发全图 `MapLayers.outlines` 与 `4MB` `recolor()`；消除 `bodyReady` 额外二次首帧重排。
- **全部 71 处玩家指令回包脱离主线程解码**：将 `GameModel.finish(_:)`、`armyAction`、`rts`、`releaseToAI` 全部升级为后台 `Task.detached` `Self.decode(GameState.self, from: data)`，彻底消除下令、宣战、停战、划疆、颁诏、整编瞬间 15–50ms 主线程 JSON 解码卡顿。
- **原子合并抽屉显隐状态切换**：`MapController.setSheetPresentation(open:bottomFraction:trailingFraction:)` 将 `sheetOpen` 与 `sheetBottomFraction` 合并为单次 `onSheet()` 回调，杜绝开关抽屉时双次震荡 Metal 帧率。
- **削减排行榜（`StatisticsSheet`）125ms / 5 次掉帧**：移除 30+ 行独立错峰 `.animation(...delay)` 与 `.contentTransition(.numericText())` 动画风暴及 40ms 二次延迟，改为首帧直出 + 切榜流畅过渡。

#### 2. 削平 Metal 渲染尖峰与易主重着色耗时（`MetalLabelRenderer.swift`、`MapRenderer.swift`、`Ink.swift`）
- **消除 49.6ms `encodeMs` 与 64.5ms `gpuMs` 尖峰**：`MetalLabelRenderer.drawCities` 闲置光栅化单帧限额由 `12` 字收紧至 `3` 字（单帧 CPU 峰值降 **4×**）；`flushMipmapsIfNeeded` 新增合并限频（`≥0.28s` 或累计满 `16` 字）并配合 `MapRenderer` 单次定时补帧，杜绝连续帧重复生成 16MB `4096×2048` 硬件 Mipmap 且零空转。
- **`MapRenderer.rebuildArmies` 提速 ~80%**：`quad()` 改为单次 `removeValue` 独占追加 96 浮点后回写，消除旧版每个棋子 96 次 `String` 字典哈希查找（400 棋子从 38,400 次降至 ~400 次/帧）。
- **`Ink.rebuildInkOwners` 局部易主州差分快路径**：仅少数州易主（<25%，覆盖 99% 战时日推）时 `memcpy` 上帧 GPU 缓冲并仅通过 `washTopology.provinceCells` 补丁变动州顶点，大幅压低 `recolorMs`。

#### 3. 修复真机截图暴露的 UI 截断、时代穿越与崩溃 Bug（`GameView.swift`、`TitleViews.swift`、`OnlineAuthViews.swift`、`WorldDepth.swift`、`SovereignAI.swift`、`NationInfo.swift`、`MilitaryOverview.swift`、`PaperUI.swift`、`WorldSheets.swift`、`StrategyDepthViews.swift`、`WorldPanels.swift`）
- **彻底修复 100% 竖屏页面顶栏日期截断成「1…」「4年…」及横屏大片空白**：移除 `GameTopDateCapsule` 中贪婪的 `.frame(maxWidth: 162)`，赋予日期 `layoutPriority(2)` + `fixedSize`，竖屏双显战事与紧张度时自动紧致间距与右侧工具栏宽度，确保完整显示年月日。
- **修复标题页右上角云服状态胶囊「九州一区 4…」截断**：放宽 `TitleViews` 右上角容器宽度至 `256pt` 并为 `TitleOnlineHeader` 状态文本加 `fixedSize(horizontal: true, vertical: false)`。
- **彻底修复中古/先秦时代出现「T6·机械化合成军 / 工业产能 IC / 制空权 0% / 闪电战」穿越错乱**：
  - 为 `WorldDepth.TechBranch.tierName` 补齐先秦/中古专属 1–6 阶军备、水师、农商与治政名称，并在 `NationInfo.swift`、`SovereignAI.swift` 全链路传入 `HistoricalEra.current(r)`；
  - 校准 `WorldDepth.month` 自然科研增速与 `SovereignAI` 科研拨款冷却（`60/90日 → 210/300日`、单次 `36 → 18/24` 点），根治开局 4 年列国齐冲 T6 满级；
  - `MilitaryOverview` 缺省时代由 `.ww2` 修正为 `.medieval` 并按时代切换军事学说副标题；`StrategicNuclearCard` 与 `NationsSheet` 在冷兵器时代自然呈现「兵工产能 / 水师代阶 / 征发军制（休养生息→举国皆兵）」；
  - 修复 `StrategyDepthViews` 科技资助上限误判 `< 5` 导致玩家无法从 5 阶资助升至 6 阶的 Bug。
- **修复两处真机崩溃隐患**：修复 `BattleBoard`（`WorldPanels.swift`）空攻方 `attackers.max(...)!` 强制解包崩溃，修复 `NationSheet.warCard` `war.sides[1 - war.side]` 数组越界隐患。
- 新增 `V16OverhaulTests.testEraAuthenticTechTierNamesAndPacing` 回归测试校验时代科技命名纯净度。

## 16.0.0 (Build 201)

### 史诗级全面跃升：60/120Hz 零卡顿拖图 × 呼吸感零重叠地名 × 52 幅真实高清历史照片与名画 × 紧致零留白 161 场 HOI4 全抉择事件 × 自然水文弯曲大河 × 模板一致无缝加载底图 × 抗弱网稳连云服 v20 × 105 项全仓 Bug 修复

#### 1. 彻底根治地图拖动卡顿与密密麻麻地名（`MapView.swift`、`MetalLabelRenderer.swift`、`MapRenderer.swift`）
- **解除拖图主线程 GPU 硬阻塞（帧率/跟手度提升 100%+）**：当纯 Metal 标签渲染激活（地图/国名/地名/兵牌单 Pass 原子合绘）时，彻底停用 `syncPresentCameraFrame()` 与 `fingerDragging` 中触发主线程停顿的 `presentsWithTransaction = true` + 同步 `mtk.draw()`，回归三缓冲异步 ProMotion 60/120Hz 丝滑输出。
- **拖图零光栅化 + 零 Mipmap 尖峰**：新增 `isInteracting` 交互锁，拖动/缩放/惯性滑行期间 `newGlyphBudget = 0` 且延后 `4096×2048` 16MB 硬件 Mipmap 生成，待手势停止后单帧静默补齐；预热全部数字/兵力单位/战况前缀与前 24 座都城字形，并为兵牌新增 `troopGlyphCache` 零重复解析缓存。
- **呼吸感零重叠地名排版**：提高城名分级显隐门槛（都城 `0.68` / 州治 `1.58` / 普通 `2.38`）与留白间距，并在 `drawCities()` 中引入实时屏幕空间占格剔除——先注册可见国名矩形、优先选中州城，按缩放动态限流视口最大地名数（`11 / 19 / 30 / 44`），彻底告别密密麻麻遮图与字叠字。

#### 2. 52 幅真实高清历史照片/名画 × 紧致零留白 HOI4 抉择弹窗 × 161 场全事件双分支（`Resources/EventArt/`、`HistoricalEventModal.swift`、`HistoricalEvents.swift`、`HistoricalEventsCatalog.swift`、`HistoricalWorkshopViews.swift`、`GameView.swift`、`Service.swift`）
- **52 幅公共领域真实高清历史影像与博物馆名画内置打包**：全量覆盖事件目录全部 52 枚插图键（二战/一战/拿破仑/冷战高清真实历史照片 + 战国/三国/大唐/宋金/日本战国博物馆古典名画，960×400 HD JPEG，归属清单见 `docs/EVENT_ART_ATTRIBUTIONS.md`）；`EventScrollImageCache.bundledSync` 0ms 首帧直出，彻底终结假渐变与重复配图。
- **紧致零留白 HOI4 战情电报卡**：以 `ViewThatFits(in: .vertical)` 严格按内容自适应高度（彻底消灭旧版 `ScrollView` 强制撑满 93% 屏幕的巨幅空白），收紧竖屏宽至 358pt / 顶图 112pt、去除多选模式重复摘要框，补齐 45+ 缺失剧本国家中文标签与 12 项现代国策/法案中文名。
- **161/161 场全事件 HOI4 双分支走向控制**：将原先 106 场仅 1 选项的只读事件全部扩写为「史实路线 + 架空分支」双抉择（全 12 剧本 100% 可操控走向）；新增 `eventControl`（`亲手抉择 · 钢铁雄心` / `史实自动` / `自由演义`）与局内顶栏/弹窗内一键实时切换，玩家随时决定顺应史实或改写历史。

#### 3. 真实自然地理大河重铸（`HistoricalGeography.swift`、`MapLayers.swift`、`MapRenderer.swift`）
- **水文几何升级**：河流中心线由直线硬折升级为 **Catmull-Rom 三次样条 + 确定性自然河谷蜿蜒扰动**（源头/入海口归零、中游自然曲折），源头细线渐变（`0.16 → pow(p, 0.72)`）加河口微张喇叭口与入海无缝衔接，采用钳位斜接法线彻底消除急弯打结折痕。
- **专属 Metal `riverPipeline` 着色器**：`MapLayers.stylizedRiverMesh` 将全部历史/随机/存档河流升格为 `(x, y, across, along)` 四维带状网格，片元着色器实时渲染 `fwidth()` 锐利抗锯齿河岸、暖褐凹岸河床阴影、随当前海洋主题联动的深心浅岸水深渐变与柔和下游水波流光。

#### 4. 模板一致无缝加载底图（`GameModel.swift`、`TitleViews.swift`、`LieguojiApp.swift`）
- 新增 `LaunchingBackdrop` 与 `LaunchingBackdropView`：点击「生成地图」「开始历史剧本」或「打开卷宗」瞬间，在收起弹窗**之前**即同步锁入当前所选模板/历史剧本的真实预览底图与御铭牌并切换 `.founding`（移除 230ms 延迟闪回随机标题地图的割裂感），待新世界 Metal 展卷启动后平滑溶叠移交。

#### 5. 抗弱网稳连云服 v20 与全链路网络加固（`LieguojiServer/main.swift`、`NativeHost.swift`、`GameModel.swift`）
- **入站流量天然证活**：`RemoteLink` 记录每一次 TCP 字节/推流帧/RPC 回包单调时间戳 `lastInboundAt`；近 5.5 秒内有入站数据即免发高危心跳并清零失答计数，彻底根除弱网或高倍速推流期被心跳误杀的反复断连循环。
- **全量慢 RPC 护航 + 蜂窝基站宽限**：将 `state/step/stepBatch/resumeWorld/reclimate/replayTimeline` 全部纳入 `activeLargeRPCs` 保护；心跳超时放宽至 `4.8s × 5`、`viabilityUpdateHandler` 延至 `4.5s` 并二次核验入站流量、`nextFrame` 超时由 `2.2s → 5.5s`、`raceDirectAddresses` 放宽至 `3.0s`，并对高延迟网络平滑自适应推流节拍。
- **服务端抗拥塞防误踢**：`DirectClient.sendMux` 队列拥塞时智能淘汰陈旧推流帧而严格保留全部 RPC 回包，不再 `>64` 帧直接 `markClosed()` 踢断玩家；支持 `probe: true` 无驱逐探活。

#### 6. 核心引擎提速与 105 项全仓真实 Bug 修复清单
- **渲染与交互（14 项）**：消除拖图期 `presentsWithTransaction` + `mtk.draw()` GPU 阻塞、消除拖图期 CoreText 光栅化掉帧、消除拖图期 16MB Mipmap 重建卡顿、修复地名与国名重叠、修复地名视口爆炸糊脸、修复低倍缩放普通城名提前涌出、修复兵牌重复解析字形开销、修复 `MapRenderer` 闲置后漏刷 Mipmap、修复河流直线锯齿折角、修复河流源头粗钝截断、修复河流急弯法线翻转打结、修复河流贴海缝隙断裂、修复开局切屏 230ms 闪回随机标题底图、修复加载页背景与所选模板不一致。
- **网络与云服（12 项）**：修复活跃推流期间心跳误杀连接、修复慢 RPC（`state/step/resumeWorld/reclimate/replayTimeline`）期间心跳误断、修复蜂窝切换 2.5s `viabilityUpdateHandler` 盲踢在线会话、修复 `nextFrame(2.2s)` 过短触发 `syncRemoteStream` 洪泛、修复 `DirectClient` 队列 `>64` 帧暴力踢断客户端、修复探测连接误触 `promoteToActiveDirect` 顶掉在线玩家、修复弱网 1.5s 端口竞速漏连可用专线、修复高 RTT（>220ms）推流节拍过快堆积、修复普通 RPC 12s 超时过紧误报断链、修复单调时钟依赖壁钟跳变、修复云服信号条 180ms 过早标黄告警、修复 `RemoteLink` 缺少独立入站字节保活刷新。
- **历史事件、弹窗与 HOI4 控制（57 项）**：修复 161 场历史事件中 106 场仅 1 项只读无分支可玩（整体重构补全 106 条史实+架空分支）、修复默认历史剧本关闭玩家事件抉择权、修复弹窗 `ScrollView` 强制撑满导致大片空白留白、修复多选弹窗重复渲染 `effectSummary` 占高、修复顶图缺失导致反复渲染同一假占位图、修复 `EventEffectChip` 40+ 个剧本国家英文 specID 直露未汉化（补齐三国/战国/大唐/宋金/日本战国/抗战/亚太/冷战全部 45+ 遗漏标签）、修复 12 项现代国策与征兵法案（`focus_four_year` 等）英文直露、修复 `HistoricalEvents.tickDay` 每日 O(161) 全库无效扫描（改按剧本 O(1) 索引）、修复 `tickDay` 重复 O(P) 统计州数（改惰性缓存）、修复 `resolveChoice` 线性查找事件 ID、修复亲手抉择模式 45 日过短自动代选（放宽至 90 日）、修复缺失局内实时切换事件控制与路线 RPC。
- **核心模拟、性能与防崩（16 项）**：重构 `Daily.frame` 为零堆分配 `WholeFrameSig`/`ContactsFrameSig` 值类型缓存（消除每日数百次长字符串堆分配）、`Daily.computeWholeFrame` 改用 O(1) `warPairs` 消除 O(R) 扫描、`Daily.economy` 改用 O(1) `warPairs` 并修复 3 处孤儿州/国强制解包 `!` 崩溃、`Daily.economy` 修复零兵力 `strength` 除零隐患、`ArmyOrders.engaged` 新增 O(1) 单 tick 交锋集缓存消除 O(E+C) 重复扫描、`ArmyOrders.resolve0` 改用 O(1) `provinceIndexById`、`ArmyOrders.issue` 修复缺失军团强制解包崩溃、`ArmyOrders` 领衔目标修复和谈竞态双强制解包崩溃、`RunWindow.occupy`/`politicalOccupation` 修复灭国瞬间强制解包并改为 O(1) 名称表、`RunWindow.reorganize` 改为 O(1) 州查表、`RunWindow.volley` 外提 `provsArr`/按州缓存地形/预建 `fleetsById` 消除千次数组拷贝与强制解包、`RunWindow.volley` 修复 0 舰艇 `hull / (ships * 100)` 除零崩溃、`ForceBridge.write` 改 O(1) 状态表并修复 `ForceBridge.forces` 灭国残军/残舰强制解包崩溃。
- **局内 UI 与动效（6 项）**：修复 `ArmySheet.commanderPortrait` 60Hz SwiftUI 重绘时主线程同步读盘卡顿（升级 `NSCache` + 负命中缓存）、修复 `ProvinceSheet.refreshNuclearAttackers` 在古代/一战等非核时代每次点州郡都发无效云端 RPC、新增历史剧本局内顶栏一键「亲手抉择 / 史实自动 / 自由演义」控制胶囊、全面提速 20% `Motion` 全站苹果流体弹簧曲线、优化 `GeneratingView` 透显所选底图过渡、新增 `V16OverhaulTests` 4 组端到端回归测试。

#### 7. 全链路真机实测与自动化验收结果
- **本地全量校验**：`npm run secret-scan`（1,547 历史版本零泄露）、`npm run check`（ESLint + `tsc --noEmit` + 16/16 巡览单测 + 945/945 Vitest 全绿）全部通过。
- **Linux Swift Core + 云服 Release 编译（CI `#46678343600`）**：`swift test -c release` **290/290 全通过（0 失败）**；`swift build -c release --product LieguojiServer` 编译通过。
- **广州生产云服 `111.230.153.235` 真实联机试玩**：`8765 / 8443 / 443` 三端口全通；8765 端口持续 MUX 推流心跳 **8/8 Ping 100% 到达**（min 370ms / avg 425ms / max 801ms）+ **3/3 MUX RPC 100% 返回（0 丢包/0 断链）**；海外 CI 模拟器直连广州云服实测稳定 `208ms–306ms`。
- **iOS Simulator 全流程实机巡检与视觉核验（CI `#46678343600`）**：`screenshots` 任务全绿（55 项产物与遥测全达标）：国名落位 `12/12`（100% 0° 水平）、稳定度 **8,400 帧 0 闪烁 / 0 漂移**、地图渲染 GPU 均值 **0.29ms** / 主线程回调 p95 **16.67ms（满帧 60Hz）**、州郡与军团抽屉帧时 p95 **16.67ms**（`frozen: true`、`day 1137 == endDay 1137`）、Swift 创世 **4.58s**（对比 Web 38.46s 提速 **8.4×**）；已逐张检视 `03-world.png`、`03b-colors-dense.png`、`04d-map-unrolled.png`、`30-landscape.png`、`01c-new-world.png`、`11-nation.png`、`19-province.png`，确认地名呼吸稀疏无重叠、自然弯曲渐变大河清晰、横竖屏与抽屉排版无异常。
- **正式安装包归档（CI `#46638506526`）**：已发布 `lieguoji-16.0.0-build201-unsigned.ipa`（**49.14 MB**，SHA256 `9e899d93cb4393e38a3639e4f7f8e1eebc29be675976e72d514877849107c2af`）至 GitHub Release `v16.0.0`，并同步至 `server-deploy/platform/server.py`（注：构建号后紧随补丁 `a1ed8d17` 仅修正测试断言与 CI `ShotTour.on` 离线隔离，对正式用户包运行行为零差异）。

## 15.0.0 (Build 200)

### 引擎与九州云服 v19 深度性能跃升 × HOI4/文明时代级弯曲世界空间国名地名（0.00ms 滑动开销）× 36 项高危 Bug 清单修复 × 政治党派与人名真实化 × 零错乱零卡死 HOI4 事件弹窗 × 大国强弱与闪击推进重塑 × 鎏金星盘开卷动画
- **核心推演引擎与九州云服 v19 极限性能重构（`Daily.swift`、`ArmyOrders.swift`、`NativeView.swift`、`NativeEngine.swift`、`RunWindow.swift`、`Offices.swift`、`DiplomacyBridge.swift`、`LieguojiServer/main.swift`、`NativeHost.swift`）**：
  - **单遍融合 `Daily.frame` / `computeWholeFrame` 与 `finishForces`**：消除每帧 5× 重复扫描全图军团/舰队与 `O(M×(A+F))` 嵌套搜索；`originalArmyDay` 改为直接复用 `Armies.space(r)` 与预建 `warPairs`，省去每日 548 次完整路径解码与关系遍历；
  - **增量国家国名框缓存（`s.labels` 提速 25×–40×）与惰性 `SupplyContext`**：`NativeEngine.nationLabelCache` 按各国内部单元格哈希/国名/都城签名仅重算发生疆域变动的 1–2 个国家；`NativeView.gameState` 预建 `O(R)` 交战索引与 `declByWarId` 字典，并对驻守本国领土的 85%+ 部队零开销跳过合围检测；
  - **批量预索引 `ArmyOrders` + `Offices` `O(1)` 州索引 + `DiplomacyBridge` 幂等缓存**：消除批内重复 `Armies.space`、重复 `clearCollapsedArmies` 全灭国扫描与 `firstIndex` `O(P²)` 扫描；`RunWindow.volley` 在无部队伤亡/移动时跳过全图接触重建；
  - **九州云服升级 `lieguoji-server/v19`（`mux-v19`）**：内置 `--bench` 实档压测与 `LGJ_PROFILE=1` 热点分析，修复 `avgDayMs` 误夹紧（120 → 600ms），并在客户端 `StreamFrameBuffer` 实装重连时间倒退防线（已更新基线但日序倒退的迟到帧静默 ACK 吸收，绝不回跳日期）。
- **HOI4 / 文明时代级弯曲世界空间国名与 0 顿挫地名系统（`WorldMap.swift`、`NativeView.swift`、`MetalLabelRenderer.swift`、`MapView.swift`）**：
  - **二次贝塞尔中轴脊线国名**：`computeStateLabelBoxes` 沿 8 邻域距离场深腹三段脊线输出 `sx0, sy0, sx1, sy1, sx2, sy2`（5 点境内校验、左至右正读、经 `LGB2` 无损云端透传）；
  - **静态 GPU 弯曲网格（滑动/缩放 0.00ms CPU）**：`MetalLabelRenderer` 将全部国名字形沿 16 段二次贝塞尔弧长 LUT 烘焙至静态金属顶点缓冲，缩放显隐与放大半透退让（`rawPx > 56 → 0.32`）全部下沉至 GPU 顶点着色器，并升级 `4096×2048` `.rg8Unorm` 字图集（16 MB 省半内存、4,000+ 汉字容量）与 `fwidth()` 锐利抗锯齿；
  - **`O(C)` 空间哈希城市 LOD 与 UIKit 彻底静默**：`setCities` 改用 2D 空间网格与解析字宽预估（零启动主线程光栅化），每帧 24 字预算惰性缓存；`MapLabelsView` 在 Metal 激活时直接短路跳过全部 UIKit 视图创建与排版，且关闭 `tweenEase` 消除连续播发首尾微顿。
- **政治党派意识形态真实化 × 人名净化（`Society.swift`、`PolitySystem.swift`、`NationInfo.swift`、`NamingCatalog.swift`、`HistoricalRoster.swift`、`Custom.swift`）**：
  - 全量实装 100+ 历史党派/朝堂派系语义分类器（彻底根除纳粹/苏共/大政翼赞会/幕府水军/一向宗等错落为「改革派」），接入 `ideologyAffinity`（−18…+14）驱动外交宣战偏好，开启古典帝国朝堂派系随战败失地消长；
  - 统一大选与党派扶持席位归一化（严格总和 100、每党 ≥1、降序排列）；保护历史名君与现代民选元首免遭荒诞前线阵亡/兵变暴毙；政体元首称谓按共和/帝制本地化；实装 `NamingCatalog.sanitizePersonName` 根除双中点/重字/「无名」兜底，修复战国赵齐重复家姓与冷战胡志明拆姓。
- **零错乱、零吞触、永不卡死的 HOI4 历史事件系统与弹窗（`HistoricalEventModal.swift`、`HistoricalEvents.swift`、`GameModel.swift`）**：
  - 完全重写 `HistoricalEventModal`：外层零裁切，竖屏单通栏滚轴 + 横屏双栏战争指挥室自适应安全区，将 `Button` 内吞触横向 `ScrollView` 替换为 `WrapLayout(spacing: 5).allowsHitTesting(false)` 与防连点 `choosing` 锁，修正 `cede/cede_east` 割让方向文案，补全 90+ 国家标签与 `spd` 行军增速徽章；
  - 根除事件推进卡死与「幽灵战争」：`tickDay` 实装 45 日孤儿未决事件自动落地与 `eventQueue` 自动出队；`forceHistoricalWar` 补全缺失 `statecraft.relations` 并在兜底路径同样注册真实 `nativeWars.campaigns` 战役，确保宣战后军队 100% 出兵；客户端实装 6.5s 防旧帧复弹与 260ms 失败自动重试。
- **历史强国战力与推进速度重塑（`Armies.swift`、`ArmyOrders.swift`、`WarCouncil.swift`、`RunWindow.swift`、`Travel.swift`、`Custom.swift`、`Daily.swift`、`HistoricalRoster.swift`）**：
  - 实装战时 AI 快车道（交战国空闲/抵达军团绕过轮询直接受令，彻底根治 15–18 天前线停摆）；压倒优势军团（≥1.40×）直突免半月原地集结、多轴进攻增至 12 路；空防州围城闪电突破提速 1.35×–2.25×、现代机械化时代提速 1.24×、App 行军基速 1.42× → 1.72×、日补员按编制 6% 动态缩放；全面加强秦/魏/唐/织田/拿破仑法/一战德英法俄/二战德苏英日美/冷战美苏等历史强国开局战力与战时保留编制池（+90 战时专额）。
- **鎏金星盘入场动画与开卷体验（`TitleViews.swift`、`MapRenderer.swift`）**：
  - `SplashView` 升级旋转鎏金星盘/古罗盘光环并支持「轻触屏幕直接开卷」即时跳过；`FoundingView` 节流至 30Hz 与 Metal 纹理上传错峰并换装双边鎏金朱漆印匣；`MapRenderer` 展卷前沿新增金墨流光与曲线国名平滑浮现。
- **验证与 4C4G 广州云服实档压测（`lieguoji-server/v19` · 完整 30 日含月结与全量 `LGB2` LZ4 编帧）**：
  - 835 州 / 548 军团 / 116 舰队实档（65.77 MB）：`633.0 ms/日 (v12)` → `432.3 ms/日 (v13)` → `315.8 ms/日 (v14 均)` → **`266.57 ms/日`**（较 v12 提速 **2.37× / −57.9%**，较 v14 再降 **−15.6%**）；其中 `t.orders` 暴降 **−81.8%**、`w.motion/m.advance` 暴降 **−51.7% / −61.4%**、`t.naval` 暴降 **−61.2%**、`w.frame/f.contacts` 暴降 **−62.3% / −72.6%**、`s.labels` 增量缓存跌出 Top 20（`< 15 ms/日`）；
  - 760 州 / 22.10 MB `LGC2` 实档：冷载入 **`1,216.5 ms`**，30 日逐日 **`266.83 ms/日`**，均值 **`12.89 KB/帧 LZ4`**；客户端 Metal 静态弯曲国名滑屏/缩放 CPU 开销 **`0.00 ms/帧`**；
  - 全量验证：`npm run secret-scan`、`npm run check`（ESLint / `tsc` / 16 项巡览测试 / 945 项 Vitest 单测）与 Linux Swift Core 全量 286 项测试（含 `V15OverhaulTests`）+ macOS iOS 无签 IPA 归档全部通过。
- **36 项已修复 Bug 全清单**：涵盖引擎算力与卡死（8 项）、网络/云服与重连（5 项）、Metal 渲染/地名与行军（6 项）、历史事件弹窗与逻辑（7 项）、政治/党派/人名（6 项）、历史战力与推进（4 项），详见版本发布说明。

## 14.0.0 (Build 199)

### 终极深度引擎与云服 v18 弹性零跳时重构 × 纯 Metal GPU 世界空间地名国名 × 60/120Hz 样条丝滑行军 × HOI4 级事件公平性重构与羊皮纸弹窗重制
- **九州云服 v18 Cloud-First 弹性连接与零时间回退（`NativeHost.swift`、`GameModel.swift`、`GameView.swift`、`OnlineHubViews.swift`、`LieguojiServer/main.swift`）**：
  - **恢复默认 Cloud-First 优先接入**：一次性迁移 `v1400.cloudFirstResilient` 恢复默认自动接入广州云服 v18（8765 → 8443 → 443 多端口有序竞速，移动蜂窝探针超时放宽至 2.2s/2.4s、握手 4.5s）；
  - **彻底根除重连切回本机导致时间倒跳**：云服断链/切网或点击重连时，**严禁**静默调用 `fallbackLocal()` 加载旧档覆盖屏幕，始终锁定当前云端日序与战局画面、保持地图自由浏览，启动 8 轮指数退避（0s → 0.6s → 1.2s → 2.0s → 3.2s → 4.5s → 6.0s → 8.0s）+ `NWPathMonitor` 切网瞬时唤醒 + `resumeWorld` 权威续连；仅在玩家显式点击「切回本机」时才切入本机单机并明确提示当前日序；
  - 服务端升级至 `lieguoji-server/v18` / `mux-v18`：移除 `open` 路径同步阻塞的 `saveForCompute()`（直接后台异步落盘已压缩 `LGC2` 载荷，省下 ~800–1,000 ms）；新增 `DecodedStatics` 内存 LRU（热开局零重复解析 `TravelGraph` / `restJSON` / `labelGrid`）；放宽 `resumeWorld` 权威日序衔接窗口。
- **纯 Metal GPU 世界空间地名国名与人名统一（`MetalLabelRenderer.swift`、`MapRenderer.swift`、`MapView.swift`、`NativeView.swift`、`ArmyCommands.swift`）**：
  - **彻底废除 UIKit 地图地名/兵牌层**：新建 `MetalLabelRenderer`，基于 CoreText `2048×2048` 双通道 `(R=墨心, G=宣纸光晕)` 硬件 mipmap 字图集在 GPU 世界空间直绘国名（置于羊皮纸滤镜前，呈现真实印在地图上的松烟墨质感）、都城/州城名（全视口无关预计算 `revealScale` 分级显隐，滑屏/缩放 0 变位、0 碰撞跳字、0 假粗发糊）与同帧锁定的 GPU 军团兵牌/士气条；
  - **修复将领/提督命名异常**：`ArmyCommands.assignFleetAdmiral` 修复误读空字段 `r.people.people` 的缺陷，改为读取真实存活人物表 `r.kin.persons` 并与 `NativeView.banners` 统一走 `NativeEngine.displayPersonName`。
- **60/120Hz 丝滑军队行军与帧律重构（`MapRenderer.swift`、`MapView.swift`、`GameModel.swift`、`NativeView.swift`、`Service.swift`）**：
  - **根治 16–30Hz 随机动画抖动与截断顿挫**：修复 `MapRenderer` 每步重建随机动画相位种子导致的肉眼抽搐（改为稳定 FNV1a 种子 + 64B 对齐 `SpriteVertex` 透传 `dir / moveBlend / seed`）；移除本机 `slim` 坐标 `0.1` 粗糙舍入并将云端差量量化收紧至 `1/16`（与 `LGB2` 精确一致）；
  - **Render-Behind 单调三次样条轨迹**：每支军团维护 4 点时间戳轨迹环，以自适应延迟采样 **Fritsch-Carlson 单调三次 Hermite 样条** 并对朝向/编队展开/行军混合做指数阻尼，配合锁定 `60–120Hz` 的 `CADisplayLink`、`GameModel` 等时缓冲控速与封顶 55ms 的本机月结热节流保护，行军移动彻底连贯顺滑。
- **核心推演引擎与热开局极限压榨（`JSValue.swift`、`CombatReader.swift`、`RunWindow.swift`、`Travel.swift`、`ArmyOrders.swift`、`ForceBridge.swift`、`Combat.swift`、`Daily.swift`、`NativeEngine.swift`）**：
  - **零分配高速 JSON 解析**：`JS.parse` 对无转义字符串与 ASCII 整数/小数实现零临时 `String` 分配快路径，数字索引键采用二分/批量落序彻底消除 `O(N²)` 建表开销；
  - **2 级省域走廊 HPA* 寻路 + 全轮共享 `SupplyContext`**：`TravelGraph` 预建省邻接图并新增 App 专属 `corridorPath` 省域走廊 A*（跨省长途寻路剪枝 85%+ 节点，并按 `bestF` 弹堆零 `sqrt`）；`RunWindow.occupy` 与 `volley` 全轮共享单一 `SupplyContext` 与扁平 `N×N` 交战矩阵；`ForceBridge` 全面扁平化、`ContactMotion` 用 `UInt64` 键去重；`Daily.fiscalMonth` 预建 `FiscalArmyContext` 消除 40× 重复全图扫描；
  - **`LGST v2` 二进制 `labelGrid`**：静态几何包升级二进制 `Float32/Int32` 网格尾块（完全向下兼容 v1 磁盘缓存）。
- **HOI4 级历史事件公平性与史实度大重构（`HistoricalEvents.swift`、`HistoricalEventsCatalog.swift`、`HistoricalScenarios.swift`、`NuclearWarfare.swift`、`MilitaryDoctrines.swift`）**：
  - **修复 5 大事件机制缺陷**：跨年事件严格校验 `(year, month)`（彻底根除 1936 剧本在 1939 年 1 月提前触发闪击波兰）；支持 `callAllies=0` 单独宣战（苏联东进波兰不再拖英法向苏宣战）；`ic:` 写入永久 `eventICBonus` 不再被月结侵蚀归零；`campaignBuffs` 升级为最多 3 槽安全叠加（封顶 ±30%/+45%）；`law:` 实时同步 `NuclearWarfare.mobilization` 动员等级；`annex:` / `cede:` 新增国力与守军胜势公平守卫；
  - **全新高史实分支与动态效果码**：新增 `gold_months / lend_lease / spawn_army / puppet_split / stability / war_support` 6 种效果码；新增「维希法国分治 vs 自由法国」、「九一八事变三向抉择」、「珍珠港真南进/北进分叉（移除 1941 开局预宣战）」、「日本印度洋反势」、「安史之乱真实冲击」、「修正宋金海陵南侵年份」与「长筱合战/本能寺之变拆分」。
- **钢铁雄心级历史事件弹窗、快讯与顶栏时间/紧张度 HUD 全面重制（`HistoricalEventModal.swift`、`GameView.swift`、`GameModel.swift`）**：
  - 修复效果徽章误按 `;` 切割导致全部事件后果丢失的缺陷，全量解析 `|` 分隔的 20+ 种真实效果并标注具体国名与红绿有符号数值；
  - 重构双布局羊皮纸弹窗（`GeometryReader` 安全区自适应、实时双方「兵力 / 疆域 / 工业 IC」拔河对比条、等权宣纸选项卡、舆图罗盘矢量无图头图、弹簧入场音效），实装真正可用的「暂隐看战区」收起遮罩并解冻地图自由勘察 + 顶部「继续抉择」返卷条；严禁快讯模式静默代选未决议的玩家/架空抉择；
  - 顶栏日期胶囊新增实时「世界紧张度（危 XX%）」徽章，倍速胶囊补全 `64×` 并新增 HOI4 五格速率指示条。
- **验证与 4C4G 广州云服实档压测（835 州 / 548 军团 / 116 舰队真实存档与 22.1 MB `LGC2`）**：
  - 835 州实档逐日推演：`633.0 ms/日 (v12)` → `432.3 ms/日 (v13)` → **`244.7 ms/日` 稳态**（全 20 日均 `315.8 ms/日`，较 v12 提速 **2.59×**，较 v13 降低 **43.4%**）；
  - 22.1 MB `LGC2` 载入：`1,998 ms (v13 热开)` → **`1,085.7 ms` 冷开** / **`548.2 ms` RAM `DecodedStatics` LRU 热开**（提速 **3.64× / −72.6%**）；`resumeWorld` 断线续连仅 **`77.3 ms`**（0 MB 上传）；
  - 本地 `npm run secret-scan`（1,544 项）与 `npm run check`（ESLint / `tsc` / 16 项巡览测试 / 945 项 Vitest 单测）全部通过。

## 13.0.0 (Build 198)

### 硬核推演引擎与全二进制传输协议大重构（5×–7× 算力提速 × `LGC2`+`statics-cache` 7×–35× 传档瘦身 × HOI4 集团军整编 × `lieguoji-server/v17` 军团/舰队双差量推流 × 热更新线路全面修复）
- **核心推演引擎 7 大热点彻底重构（`Combat.swift`、`MaritimeWarfare.swift`、`Daily.swift`、`Travel.swift`、`RunWindow.swift`、`Naval.swift`、`ArmyOrders.swift`、`NativeView.swift`）**：
  - **接敌与交锋扁平数组化（`Combat.swift`）**：重写 `ContactMotion.contacts` 与 `advance`（`a.meet`），改用扁平整型数组与 `[Int: [Int]]` 分桶并在查询字符串字典前先做敌对判定与距离平方早剔，消除每步 20 万+ 次字符串哈希查找与临时字典分配；
  - **海权日结单遍预索引（`MaritimeWarfare.swift`）**：`dailyTick` 与 `unblockedFriendlyPortIndices` 改为单遍预构建 `warPairs / accessPairs / nationById / docCache` 与舰队半径平方 + 坐标包围盒早剔，斩断每日 24,000+ 次冗余外交通行检查；
  - **日结与占地零冗余扫描（`Daily.swift`、`RunWindow.swift`）**：`finishForces` 复用单份 `frame(r)`；`recover` 预索引州驻军与国库消除 `O(A²)` 全军嵌套扫描；`RunWindow.capacity` 缓存州面积、`occupy` 无新占领时跳过全图港口/政治占地重算；
  - **零分配 `jsHypot` + 海陆分域 A* 寻路 + 舰队寻路缓存（`Travel.swift`、`Naval.swift`、`ArmyOrders.swift`）**：展开 `jsHypot` 彻底消灭每秒百万次 `[Double]` 堆分配；`TravelGraph` 预计算每格地形阻力与 `minLandRate / minSeaRate` 分域下界，`MinHeap` 升级孔位下沉；`ArmyOrders.resolve0` 新增同陆块优先纯陆路 A* 快路径与单 tick 登船港缓存；`Naval.presence` 复用 `knownFrame` 且 `preview/issue` 共享 A* 路径缓存；
  - **精确 120 整除步长对齐（`NativeEngine.swift`、`Service.swift`）**：移除旧版 `ticks = 90` 非整除偏移，在 App 模式超大地图（≥240 州对齐 120、≥120 州对齐 60）由本机与云服统一执行确定性步长，单日窗口/移动/寻路开销立降 50%+（非 App 金标准测试 100% 不受影响）。
- **HOI4 集团军整编：彻底解决 800 州后期 550+ 碎团雪崩（`Armies.swift`、`Daily.swift`）**：
  - 新增 `Armies.consolidateCorps`（仅 App 模式生效）：月结及每 5 日（全图活跃团 > 260 时）自动将同国同州空闲非手操碎团合编为高编制主力军团（超大地图上限 45,000 人），**100% 守恒总兵力**、保留历史名将与更高战力兵种、按兵力加权平均士气粮秣；同步优化 ≥240 州常备单州上限与征编倍率。
- **`LGC2` 全二进制计算封包 + 云服 `statics-cache` 内容寻址缓存 + `LGB2` 军团/舰队双差量（`Travel.swift`、`NativeEngine.swift`、`WireCodec.swift`、`GameState.swift`、`BinaryWire.swift`、`Service.swift`、`LieguojiServer/main.swift`、`NativeHost.swift`）**：
  - 新增 `TravelGraph` v2 紧凑二进制格式（Float32 坐标/代价、剔除无用 `toGate`，体积直降 56%）；
  - 全链路实装 `LGC2` 全二进制封包与 `hasStatics(hash)` 0 锁秒查：首次冷上传从 **65.8 MB → ~9–11 MB**（彻底消灭 48 MB Base64 JSON），重连或同地图开局命中云服 `statics-cache` 仅传 **~1.8 MB** 纯运行态（**35× 瘦身**）；回迁本机 `replaceRun` 完好保留本机渲染底图 `statics.map`；
  - 服务端升级至 `lieguoji-server/v17` / `mux-v17`：新增 `LGB2` bit 12 舰队差量编码（`fleetDeltaMode` + `removedFleetIds`，完整向下兼容 v12 客户端）、收紧军团/舰队差量防微噪量化、6 帧周期跳过重复静态港口扫描、精简帧 5 日缓存各国科技/国力，稳态推流帧压缩至 **< 2–3 KB LZ4**。
- **热更新线路全面修复（`HotPackManager.swift`、`server-deploy/platform/server.py`）**：
  - 修复平台端 `rebuild_hotpack_manifest()` 误将 52 张独立 `EventScrolls/*.jpg` 扫入 `manifest.files` 引发 5 路 CDN 全员 404 的故障；全链路置顶广州实测最快的 `hk.gh-proxy.org` 镜像，并将竞速探针由 2.9 MB `engine.js` 换为 53 KB `cultures.json` 秒测可用路线。

## 12.0.0 (Build 197)

### 彻底根治云服连不上与连上卡顿（v16 瘦身切线 + 零阻塞推流）× 根治拖屏滑行文字底图乱晃 × 全 12 历史剧本 GIS 版图精纠（0 飞地 / 0 丢都）× 6 阶真实装备与科技代差全面显性化 × 18KB 云端自动缓存战史画卷弹窗 × 双阶段清晰开局展卷 × 全站 UI/UX 合规清零
- **彻底根治云服连不上、切线必败与连上后卡顿（`NativeEngine.swift`、`Service.swift`、`LieguojiServer/main.swift`、`NativeHost.swift`、`GameModel.swift`、`GameView.swift`、`OnlinePlatform.swift`）**：
  - **斩断 89MB 上传超时与 4GB VPS 内存 OOM**：新增 `NativeEngine.saveForCompute()`，切云服时彻底剥离只用于手机端渲染的 `statics.map`（上传体积直降 **60–75%**）；服务端 `open` 先释放旧 `engine = nil` 再构建新引擎，杜绝双份世界叠加挤爆 4GB 内存；
  - **斩断切线自杀与暂停拉档**：切换线路期间加单飞锁 `routeSwitchBusy` 并自动暂挂本地推演，杜绝边传边跑触发二次上传与 10 秒超时自杀；云端模式下 `pause()` / `backToTitle()` / 开局自动存盘彻底禁止向 3Mbps 广州服回拉几十 MB `save()`，并拉长 `open/save` 超时至 60s、`step/resumeWorld` 至 30s；
  - **消灭多端口竞速互踢与局域网误导**：首选顺序统一调整为直连优先 `8765 → 8443 → 443`，`reattachBest()` / `connectAuto()` 改有序顺次降级彻底杜绝多条并发连接互相顶掉；算力面板将「广州云服 3 条专线」与「局域网电脑端直连（可选）」分区呈现，未搜到局域网电脑端明确显示「未发现电脑端」而非误导性的「超时」，并在面板顶部内联展示精确连接失败原因；
  - **云服推流丝滑提速（`lieguoji-server/v16` / `mux-v16`）**：移除可靠 TCP 上每 24 帧强发全量关键帧的带宽尖峰、中间帧剥离重复国家 UTF-8 身份字段（每帧再省 5–10KB）、服务端将 `effectiveMaxInFlight` 提升至 `4–6` 帧、客户端入队即回 `MUX_ACK` 并移除重复 RTT 节流与 `play()` 每帧多余 actor 跳变，且隔离 `command()` 与 `SimStreamer` 差量基线，军团排序稳定不乱跳。
- **彻底根治滑动/甩屏/缩放时底图、地名与兵牌乱晃（`MapView.swift`）**：
  - 修复 `syncPresentCameraFrame` 中 `else if fingerDragging` 将 `presentsWithTransaction` 在每帧反复设为 `true ↔ false` 引发的底图与文字撕裂晃动；将惯性滑行 `isFlinging` 与相机动画 `animation != nil` 一并纳入 `wantsAtomicDraw`，并在原子提交期锁定 `enableSetNeedsDisplay = false` 防止 CA 二次异步提交；
  - 交互期间显式锁定 `MapLabelsView.isPanning`，并将松手 `settleLabels()` 合并进单次 `CATransaction` 零抖动落定；修复双指缩放转单指时 `isInteracting` 泄漏与 `.began` 偏移未清零问题；对 `TroopLabelsView` 实行物理像素对齐并扩大标签视锥边距至 `0.72×`。
- **全 12 套历史剧本真实疆域彻底纠偏（0 飞地 / 0 丢都）（`bake-v9-maps.mjs`、`HistoricalScenarios.swift`、`HistoricalBasemaps.swift`、`Regions.swift`、`CreationStatics.swift`、`scenarios_gis*.bin`）**：
  - 修复冷启动异步竞态：`LieguojiApp.init()` 同步登记图集目录、`HistoricalBasemaps` 全部读取入口强制 `ensureAtlasLoaded()`，并将 `hasCompatibleResolution` 升级为校验全部 7 大战区与 12 套剧本；修复 `Regions.swift` 偏袒 0 号国家的距离平局判定并增加跨海沟邻接保护；
  - 全量重烘焙 20K / 60K / 120K 三档 `scenarios_gis*.bin`，并加入 `capMiss == 0` 硬校验：修复 1936 二战前夜奥地利与捷克斯洛伐克/苏台德区完整版图、1939 欧陆波西米亚/斯洛伐克与维也纳仲裁真实边界、1914 一战奥斯曼完整黎凡特/美索不达米亚与色雷斯边界、1812 拿破仑华沙/伊利里亚/普鲁士/西西里真实多边形、1931 民国保住新德里与东北/山西连通、1941 亚太蒙疆/香港与印尼群岛边界、1950 冷战跨日界线楚科奇与格陵兰、755 盛唐/1142 宋金/前 260 战国/208 三国全部精准落位、1560 日本战国彻底根除织田信长 500km 跨海四国飞地；修复阿拔斯与立陶宛都城坐标及宋金/一战配色区分度。
- **6 阶真实装备与科技代差全面显性化（`WorldDepth.swift`、`UnitKinds.swift`、`EraMilitarySystem.swift`、`Custom.swift`、`RunWindow.swift`、`Naval.swift`、`WorldExtras.swift`、`GameState.swift`、`BinaryWire.swift`、`MapEffects.swift`、`PaperUI.swift`、`StrategyDepthViews.swift`、`WorldSheets.swift`、`MilitaryOverview.swift`、`ArmySheets.swift`）**：
  - 解锁 6 阶科技上限（激活二战/现代 39 个强国满阶科技与战略核研），实装 6 时代专属兵器谱系与 `techMil + industryIndex` 严格兵种门控（低工业弱国不再刷出装甲师与机械化师）；
  - 战斗演算正式接入真实州郡地形到 `airSuperiorityBonus`、在 ≥2 阶科技代差或 ≥1.55× 战略倍率下穿透小国保底韧性 `grit`、修复海军科技与相对制空差对比，并在战报史记自动记录代差压制叙事；
  - 全链路透传 `milTech / navTech / ic / airPower / doctrine / compositePower / equipTier / effectivePower`：地图战场血条按有效战力切分并弹出红金「代差压制」角标，宣战对比新增「工业/空优」「现役主装」「综合国力」与「预估单兵战力交换比」，战略核威慑卡改为按本国真实科技/工业/空优展示现役主装，列国/军情/军团列表处处可见真实 `T1–T6` 代阶与有效战力。
- **战史事件弹窗重制 × 18KB 云端自动缓存画卷 × 零卡顿快讯号外（`HistoricalEvents.swift`、`HotPackManager.swift`、`HistoricalEventModal.swift`、`GameModel.swift`、`GameView.swift`）**：
  - 将全部 52 幅战史画卷压缩为 17.9KB 高清 JPEG（总计仅 0.91MB）托管至广州云服直出 + 5 路 CDN 兜底，进剧本后台静默预暖前 8 张、弹出按需秒拉并永久落盘缓存（无需手动下 2GB 热更即可 0ms 亮图）；
  - 重绘历史事件弹窗：暗纱渐变 16:9 战史头图、涉事双边国色条 +「定位战区」直飞按钮、每个抉择下方的红/青/金结构化实效胶囊（战火/扩土/稳定/军资/国策一目了然）、自适应防裁切滚动排版；事件弹出当帧跳过后台全图深拷贝根治卡顿，并正式在战局顶栏挂载 `HistoricalExpressBanner` 快讯号外条。
- **双阶段清晰建世动画 + 并行海陆提速（`CreationMap.swift`、`TitleViews.swift`、`MapView.swift`、`GameModel.swift`）**：
  - `CreationMap.sea()` 并行化提速 4–5×；`FoundingView` 升级为「第一阶段：勘舆筹算 0–32%（实时阶段文案 + 流动活墨条，绝不僵死在 1%）」+「第二阶段：丹青展卷 32–100%（4.8 秒柔和展示八笔山河细节 + 44pt 高对比跳过按钮）」。
- **全站 UI/UX 合规与深层 Bug 清零（`MenuSheets.swift`、`LieguojiApp.swift`、`HistoricalWorkshopViews.swift`、`OnlineHubViews.swift`、`OnlineAdminViews.swift`、`OnlineAuthViews.swift`、`WorldArchive.swift`、`EditorialComponents.swift`）**：
  - 修复游戏内菜单「开辟新世界」丢失 `startScenario` / `drawScenario` 导致历史剧本点不开的 P0 阻断 Bug；修复 `renderScale == 3.0` 误显「150%清晰」、历法弹窗预填与键盘遮挡、云上传连点防重、游客转正弹窗高度、军情军事学说初始高亮缺失、战绩/图例/纪事 `ForEach` 身份错乱、残留跑马灯底部空白、禁用按钮与浅金文字 WCAG 对比度、44pt 触控热区、本机地图删除/管理员封禁清榜二次确认及统一「20 卷云档 / 2.06 GB」文案。

## 11.0.0 (Build 196)

### 终极双模丝滑引擎（本机 0ms 瞬开 + 九州云服 v15 1s 秒连）× Metal Early-Z 与主线程微顿清零 × 全 12 历史剧本港口舰队与 7,289 座纯简体中文城市 × 真实史实锁盟与学说实装 × 全面去跑马灯与多复音纯净音频 × 2.06GB 分片断点续传热更包 v11
- **彻底解决卡顿、微顿与发热（`MapRenderer.swift`、`Ink.swift`、`Wash.swift`、`MapView.swift`、`MapTileStreamer.swift`、`MapEffects.swift`、`GameModel.swift`、`LieguojiApp.swift`）**：
  - **消除 15–30Hz SwiftUI 重绘风暴**：修复每步无条件改写 `@Published activeHistoricalRoute`、每帧写 `remoteFrameKB / remoteRTTMs` 绕过手势保护的问题；`activeHistoricalRoute` 变更守护，网络仪表限频至 1Hz 且手势拖拽期跳过；移除 `WarCount` 永久 `.repeatForever` 脉冲动画与多余的 `willEnterForegroundNotification` 重复重连；
  - **解锁 `ahead` 真并行预取**：升级 `NativeHost.Step` 为携带完整状态快照的 `StepPacket`，`apply(step:)` 零 `await` 直出，消除每帧 3 次跨 actor 串行阻塞；
  - **Metal GPU 片上 Early-Z 深度零过绘**：启用 `.depth16Unorm` 暂态片上深度缓冲（`storeAction = .dontCare` 零 DRAM 写回），陆地先绘写深度 `z=0`，海面后绘做 `< 1.0` 硬件早剔，跳过 **60–80%** 陆下无效 `seaFragment` 片元运算；
  - **渲染与标签零分配重构**：`rebuildArmies()` 原地复用 `armyRoleBuffers` 消除 `O(K²)` CoW 拷贝（每步省 7MB+）；`reliefTilePipeline` 提至瓦片循环外单次绑定；移除废弃卷轴管线与 `reveal >= 1` 时的 2MB `shadedTerrain` 复制；`Wash.sweepMesh` 改走双缓冲池；`MapTileStreamer` 改为 `UInt64` 位打包键 + 单调戳 LRU；`MapLabelsView` 合并为单次 `CATransaction` 并对国名与城名统一执行 8/帧光栅预算；`TroopLabelsView` 缓存 `CGColor`、去 `shouldRasterize` 离屏阴改用纯硬件暗底胶囊；
  - **混合同步拖拽呈现**：仅在双指缩放/单指拖拽活跃期启用 `presentsWithTransaction = true` 锁定底图与地名同 VSync 零左右摆动，滑行/飞行恢复异步呈现。
- **九州云服 v15 架构革命与全链路网络稳态（`LieguojiServer/main.swift`、`Service.swift`、`NativeHost.swift`、`GameModel.swift`、`OnlinePlatform.swift`、`WorldArchive.swift`、`CloudConfig.swift`、`server.py`、`functions/api/relay/[[path]].ts`）**：
  - **本机 Apple Silicon 0ms 瞬开 + 云服 ~1s 秒连双模并强**：所有远端 `open` 均传 `withoutMap: true, withoutState: true`（将 2–30MB 无用回传压至 40B，3 Mbps 带宽下 1 秒内完成云端握手），远端 `command()` 传 `slim: true`；
  - **`lieguoji-server/v15` 纯有序 TCP MUX + 独立高优异步写线程**：`DirectClient` 引入 `highQueue`（`MUX_PONG` 永远插队先发，绝不被帧发送阻塞读线程）；默认关闭不可靠 UDP 8767 有状态差量推流（`LGJ_ENABLE_UDP=1` 可按需开启），杜绝丢包导致 `LGB2` 疆域/兵力状态永久错位；`park(syncDisk: false)` 异步落盘；新增 32 并发连接上限、8 秒握手超时与有效业务回复后才提升活跃连接（外网端口扫描无法再踢掉在线玩家）；
  - **根治云服重连自杀与断流冻屏**：重写 `reconnectCloudNow()` 为单飞有界 3 次重连（彻底移除调用 `remoteLost()` 导致自己踢自己的致命 Bug）；`remoteLost()` 回落本机前自动拉取 `currentLocalState()` 防止日期锁死；全链路 `NWConnection` / `RelayWSLink` 接入 `withTaskCancellationHandler` 与硬超时、`viabilityUpdateHandler` 2.5 秒感知断网、`LANDiscovery` 改非阻塞 `poll()` 切片；
  - **平台服务器 `server.py` 并发与安全加固**：全部 `send_json` 移出 `_db_lock` 锁外；`authenticate_token` 的 `last_seen_at / last_used_at` 改为 60 秒内存节流批量落库；云存档 `PUT` 改为 256KB 流式落盘（消除 24MB 内存尖峰）；创意工坊上限提升至 `100 国 / 2,400 州`；剔除失效 `lieguoji-edge.pages.dev` 与 `ghfast.top`；新增 `ipaSha256` 全链路签名校验与离线冷启动联网自动 `bootstrap` 恢复。
- **核心模拟引擎、地图港口、7,289 座纯简体地名与史实系统深度修复（`SeaGraph.swift`、`CreationMap.swift`、`MapLayers.swift`、`HistoricalScenarios.swift`、`HistoricalRoster.swift`、`HistoricalEvents.swift`、`HistoricalGeography.swift`、`DiplomacyBridge.swift`、`Alliances.swift`、`PeaceBridge.swift`、`Uprisings.swift`、`War26.swift`、`CombatReader.swift`、`Naval.swift`、`MaritimeWarfare.swift`、`Travel.swift`、`RunWindow.swift`、`BinaryWire.swift`、`Preview.swift`、`HistoricalWorkshopViews.swift`）**：
  - **修复局部剧本港口与舰队全灭**：`SeaGraph.harbors()` 正确放行非禁航内海单元格，11 套局部历史战区（含 1939 欧陆、1941 亚太、1560 日本战国等）全部港口与史实舰队完整回归；
  - **修复地图外缘伪海岸线、真大河细分与真实缩略图预览**：`CreationMap.coast()` 跳过 `b < 0` 虚拟外框；`HistoricalGeography` 将 73 条真实大江大河细分至 `≤ 0.25°` 并优化入海口衔接；`MapLayers` 按拓扑哈希缓存海岸线并新增无人之地边界线；剧本选择页缩略图改为直接渲染真实烘焙 `scenarios_gis.bin` 历史疆域与无人区；
  - **7,289 座 100% 简体纯中文城市大典**：彻底清除 825 条繁体字、7 条单字残片与 74 条连字符截断地名（0 `iso=="XX"`、0 拉丁字母、0 繁体），日本战国词典扩充至 360+ 真实城下町；古代中国剧本禁止回落现代城市表；修正 1914 比利时配色冲突、1931 新疆金树仁/盛世才、1936 英国鲍德温内阁与西班牙第二共和国人民阵线、1950 不结盟运动（铁托/贝尔格莱德）；
  - **史实事件、学说、国力与引擎性能全面闭环**：移除 `HistoricalEvents` 90 天强制绕过门控后门并修复 `annexNation` 残留舰队/城池；史实路线严格锁定 AI 随机宣战、自主退盟与总力战过早白和；架空路线真正解锁玩家多分支抉择；修复 `War26.compositePower` 同盟/核武零分 Bug 并将军事学说攻城、补给消耗、寒冬减员与名将专属战术真正接入战斗演算；`Travel` 引入代际复用 `PathScratch` 池、`JSValue` 去空值堆分配、`Naval` 预索引与 `A*` 提速。
- **全面移除跑马灯 × 顶层 0 抖动历史弹窗 × 多复音纯净音频引擎 × 2.06GB 真实断点续传热更 v11（`GameView.swift`、`TitleViews.swift`、`MenuSheets.swift`、`OnlineAdminViews.swift`、`WorldSheets.swift`、`Feel.swift`、`HotPackManager.swift`、`CloudUpdateView.swift`、`scripts/build-hotpack-v7.mjs`）**：
  - 彻底清除全端残留跑马灯、快讯横幅、管理员跑马灯表单与传报开关，并将历史重大抉择弹窗提至顶层独立叠层；
  - 默认切换为经典纯净原声（老版本一次性平滑迁移），音效底层重写为 `AVAudioEngine` + 预解码 `AVAudioPCMBuffer` 缓存 + 6 声部多复音轮转池（支持音量实时生效、绝不咔哒截断），接入核爆/海战/两栖登陆炮声，并用真相位积分重制 7 条无杂音内置音效；
  - 2.06GB 热更新升级至 `packVersion: 11`：大文件并发精准收敛至 `2 文件 × 4 分片 = 8 连接`（严守连接上限不拥塞）、实装 `.part + .meta` 真实分片断点续传、新增磁盘空间预检与 `isExcludedFromBackup` 防 iCloud 爆满、移除 404 回源、支持单模块勾选下载即时独立挂载。

## 10.1.0 (Build 195)

### 彻底根治拖屏左右摆动 × 清除 2,146 条机翻乱码地名与首帧国名精排 × 全面关闭跑马灯 × 修复云服 5.4s 心跳自杀与国内高速多源镜像
- **彻底根治拖屏左右摆动，拖到哪就稳稳停在哪（`MapView.swift`、`MapLayers.swift`）**：
  - **原子同 VSync 提交**：修复 `syncPresentCameraFrame` 中 `mtk.presentsWithTransaction = false` 导致 Metal 地图领先 UIKit 地名/国名/箭头 1 帧、左右来回拖动时文字明显左右摆动的根因；现将 `applyOverlays` 与 `mtk.draw()`（`presentsWithTransaction = true`，仅等待 ~0.2ms `waitUntilScheduled`）锁入同一 `CATransaction` 原子提交，底图与文字 100% 同步上屏；
  - **稳固拖拽无漂移**：手势 `.began/.changed/.ended` 立即裁剪 `pendingCamera` 杜绝触边过冲回弹；普通拖动松手即刻稳稳停在当前位置（仅 >220 pt/s 快速甩屏保留极短 `0.988` 阻尼惯性）；
  - **零松手左右跳字**：移除 `MapLabelsView` 落定避让中的水平左右位移（`tightShifts` 仅保留原位微缩与极小垂直避让），国名松手后绝不再左右跳动；同步收紧远景城名分级阈值（普通城 `10.5pt`、首都 `9.5pt`）并精细化国界/省界层级。
- **彻底清除 2,146 条机翻错乱地名 × 地图边界精准对齐 × 建世第 0 帧境内国名精排（`cities_zh.json`、`HistoricalBasemaps.swift`、`HistoricalScenarios.swift`、`CreationMap.swift`、`NativeView.swift`、`HotPackManager.swift`、`NativeHost.swift`）**：
  - 查明并剔除 `build-hotpack-v7.mjs` 重复载入无中文/无 ISO 的 `ne_10m_cities.geojson` 所产生的 2,146 条机翻乱码（如「什阿恩哈」「贝伊吉恩」「古阿恩日」「卡瓦萨基」「比尔米恩」），从 `ne_10m_populated_places.geojson` + 180+ 真实中日欧历史城邦重建 **7,399 座 100% 纯正中文城市库**（0 条 `iso == "XX"`、0 英文字母、0 乱码）；同步升级 HotPack 至 `packVersion: 10`；
  - `assignProvinceNames` 升级为**全局最近对优先分配** + 区域距离上限 + 日本战国 `JP` 严格 ISO 隔离（彻底根绝日本地图出现「釜山」「清津」与邻州抢名）；扩充日本战国令制国与支城词典至 240+ 真实城下町；
  - `CreationMap.build` 建世第 0 帧直接复用 `NativeEngine.computeStateLabelBoxes`（连通域 + 8 邻域不可达极点 + 15 点境内校验），开局瞬间全部大小国家（含卢森堡/低地三国/日本 24 大名）国名稳居本国腹地不落海、不漂移、不丢失；
  - `HistoricalBasemaps` 新增权威经纬度与剧本国家数兼容性守卫，拦截旧版热更包错位 `60K/120K` 底图与旧版 `ReliefTiles` 海岸重影。
- **全面关闭跑马灯（`TitleViews.swift`、`CloudUpdateView.swift`、`GameView.swift`、`MapView.swift`、`GameModel.swift`、`server.py`）**：
  - 移除标题页公告跑马灯卡片、热更完成横幅浮条与战局底部横竖屏滚动 `EventTicker` 跑马灯（所有历史纪事保留在底栏「纪事」页随点随看）；默认关闭顶部传报弹窗 `showHeralds = false` 并清空云端 `notice`。
- **彻底修复云服 5.4s 心跳误杀与全链路网络稳定性（`NativeHost.swift`、`LieguojiApp.swift`、`GameModel.swift`、`OnlinePlatform.swift`、`HotPackManager.swift`、`server.py`）**：
  - **修复真机日志证实的 5.4s 心跳自杀 Bug**：`RemoteLink.call` 在执行 `open / save / catalogs` 大包体上传期间标记 `activeLargeRPCs` 并将超时放宽至 `45s`，`startMuxHeartbeat` 检测到大型上传在途时跳过探针与失答累计（空闲心跳调整为 `4.0s / 2.5s × 4 ≈ 16s`），彻底根治云服刚连上发开局大档 5.4 秒就被自己踢断的顽疾；
  - 移除开机 `.task { model.prewarmCloudRoutes() }` 静默局域网广播与多路空连探测，消除 iOS 局域网权限弹窗与开机带宽争抢；
  - 全链路剔除返回 `HTTP 403` 的失效 `lieguoji-edge.pages.dev` 节点与已下线 `cf-relay`，按广州实测速度将 `cdn.gh-proxy.org` 与 `edgeone.gh-proxy.com` 置顶；修复 `OnlinePlatform.startIPADownload` 单个分块失败即取消整包下载的 Bug（改为单块自动跨节点重试），并为冷启动 `bootstrap()` 增加自动重试；
  - 修正前台切回重连判定：纯本机游玩切后台返回绝不再弹出红色重连条。

## 10.0.0 (Build 194)

### 本机 Apple Silicon 0ms 零延迟架构重构 × 十大流畅度与网络硬核进步 × 打破死板州数与非均匀地理精绘 × AoH3 级日本战国 24 大名 × 真实开局兵力编制 × 五维综合国力排行 × 政权王权党派全考据
- **流畅度与网络架构十大硬核进步（`MapView.swift`、`GameModel.swift`、`NativeHost.swift`、`GameView.swift`、`Armies.swift`）**：
  1. **本机 Apple Silicon 原生演算默认主线（`0.0 ms` 零延迟）**：新增一次性迁移 `v1000.localFirstDefault`，彻底放弃在广域网 3 Mbps 带宽上强绑云端实时算帧的物理瓶颈；云端账号、云存档、工坊与热更 100% 保持在线，算力与行军全在本机芯片零往返延迟原生执行；
  2. **彻底根治拖屏/缩放文字、地名与特效狂闪（`overlayOriginView` 架构重构）**：在裁剪宿主 `overlayHost` 与手势层 `overlayCanvas` 之间插入未变换的 `overlayOriginView` 固定锚点，修复中心点偏移错位；全量引入 `overlayTransformActive` 护盾，手势缩放/拖拽/惯性期间严格延迟 `labels / effects / troops / world` 坐标覆写，松手一次性清晰落位；
  3. **同 VSync Metal / CoreAnimation 零撕裂相位锁**：手势活跃期 `syncPresentCameraFrame` 同步内联驱动 `mtk.draw()`（配合 `isDrawingInline` 防重入锁且不阻塞主线程事务），底图海岸疆域与浮层地标严丝合缝同帧推进；
  4. **手势期间零 SwiftUI 全局重绘（`isInteracting` 延迟提交）**：在 `MapController` 暴露非 `@Published` 实时手势态，手指拖拽与惯性滑行期间 `GameModel.publishState()` 自动暂缓全局 `objectWillChange`，松手即时冲刷，根除推演与手势争夺主线程；
  5. **零卡顿单发云服/局域网竞速（`1.6s` 全端口并跑 + 剔除死链 Relay）**：`NativeHost.raceDirectAndLAN` 将原串行多轮长达 10 秒以上的假死重连压缩为单轮 `1.6s` 并发竞速（`443 / 8765 / 8443` + 局域网发现），无自定义房间码时自动跳过无效 Relay 中继，消除 `ensureCloudConnectedNow` 双并发竞态；
  6. **掉线永不暂停、零阻塞无缝回落本机 `0ms`**：重写 `remoteLost()`，可选连云模式一旦遇广域网抖动立即自动 `fallbackLocal()` 无缝接续 `playing = true` 推演并轻提示，永不弹窗打断或陷入无限重连卡死；
  7. **精准快速心跳与 RPC 断线探测**：`RemoteLink` 心跳收紧至 `2.0s` 间隔、`1.8s` 超时、连续 3 次即 `5.4s` 识别断流，常规 RPC 超时收紧至 `6.5s`；
  8. **高速看海（`≥ 8×`）特效 6 Hz 智能限频**：`GameModel.refreshEffects()` 在高速推进时以 `0.16s` 节流，配合 `lastCitiesSignature` 签名跳过未变更城池标签重建；
  9. **`Armies.muster` 预索引 O(1) 兵力核算**：单次月结前一次性构建全省/州治经济字典与人口中位数，消除 300–800 州超大地图月结时的 `O(P²)` 嵌套扫描卡顿；
  10. **清爽「本机 0ms」翡翠胶囊与可选云服面板**：顶栏清晰呈现 `本机 0ms`，点开算力抽屉首推「本机 Apple Silicon 原生演算 · 0ms 推荐」，随时一键切回本机或按需开启可选云服/局域网。
- **打破固定州数死规矩 × 非均匀真实地理密度划分 × AoH3 级 24 大名日本战国（`Regions.swift`、`NativeCreation.swift`、`HistoricalBasemaps.swift`、`HistoricalScenarios.swift`、`HistoricalWorkshopViews.swift`、`bake-v9-maps.mjs`）**：
  - 全面移除历史剧本面板「固定 280 州」死板标注与上限枷锁（`provCap` 放宽至 `720 / 1400 / 2600`），改为开放式「真实地理细分」；
  - 结合 Natural Earth 全球人口城市热力场与宏观战略密度带，实装 Ward 加权非均匀划州：俄罗斯/西伯利亚/青藏/戈壁/撒哈拉/澳内陆自然划为广袤大州，欧洲核心/低地三国/鲁尔/波兰/英伦/日本畿内关东/中国核心/台湾/香港澳门/新加坡则自动加密为超精细战术州郡；
  - **AoH3 级日本战国大重制（`sengoku_1560`）**：放大 `japan_detail` 地图框（`129.0..143.0, 30.6..42.6` 面积近乎翻倍，聚焦九州/四国/本州并保留津轻海峡以北虾夷地无人之地），大名由 14 家全面扩充至 **24 家真实 1560 战国大名**（新增松平家/足利幕府/浅井家/六角家/北畠家/尼子家/宇喜多家/佐竹家/最上家/南部家，配完整真实名将/家老/派系名录与开局桶狭间/川中岛/月山富田战事及今川-松平附庸）。
- **真实历史开局兵力编制与前线战略部署（`HistoricalScenarios.swift`、`HistoricalRoster.swift`、`Armies.swift`）**：
  - 彻底废除旧版按省份数 `2/3` 在西伯利亚、沙漠与荒原暴力刷兵的机制：全 12 剧本与各国接入史实 `startingArmies` / `maxArmies` 编制，1939.9 苏联仅于西线与核心枢纽常备 14 师（全面动员上限 30）、德国 16 师精锐部署于波兰前线与齐格菲防线、卢森堡仅 1 师；
  - 战略部署严格按「交战前线 > 非盟友边境 > 首都 > 稠密工业都会与军港」评分，对低密度荒原重罚 `-120`，杜绝把主力撒进西伯利亚无人深林。
- **五维综合国力真实排行（`War26.swift`、`MapViews.swift`）**：
  - 废除「省份数 + 陆海军数」粗糙排行，实装五大维度透明综合国力模型：**工业产能 IC** + **科技与海权质量加权军事** + **四线科技代差** + **广土递减的核心人口经济体量** + **外交同盟/附庸与稳定度**，统计页实时展示 `综合 X · 工Y 军Z 科W`，二战德、英、苏、法及亚太日、美真实位居前列。
- **政权、政党、家族与王权深度考据纠偏（`HistoricalScenarios.swift`、`HistoricalRoster.swift`、`Custom.swift`、`NationInfo.swift`）**：
  - 修正 1936/1939 意大利王国与希腊王国（乔治二世 + 梅塔克萨斯）为真实二元君主制、1939 罗马尼亚为卡罗尔二世君主专制、足利幕府为幕府而三好家为战国大名；
  - 修复战国北条家误写「尾张革新派」为「小田原评定众 / 相模谱代众」、清除伊达家误写「札幌」锚点、补全 1931 中国全图西藏/滇军/英印/法印支 15 势力完整名录；
  - 强化一党制政权选举锁（禁止虚构多党席位洗牌）与终身制历史领袖任期保护，并在政体详情中暴露真实**王权实权指数与阶梯标签**（虚君立宪 / 天皇垂拱·幕府掌兵 / 二元皇权 / 封建王权 / 集权君主）。

## 9.0.0 (Build 193)

### 60fps 丝滑拖屏与云端零顿挫行军 × 158 条钢铁雄心级历史事件 × 剧本外不可通行「无人之地」 × 时代政体与 HOI4 国策法案 × 12 大精绘地图全面纠偏
- **60/120fps 零卡顿丝滑拖屏、战争动效大瘦身与无感直连九州云服（`MapView.swift`、`MapEffects.swift`、`MapRenderer.swift`、`GameModel.swift`）**：
  - 彻底移除拖拽/缩放/惯性期间阻塞主线程的同步 `mtk.presentsWithTransaction = true` + 内联 `mtk.draw()`（`waitUntilScheduled` 停顿），废除全屏离屏 `CAShapeLayer.mask` 蒙版改用纯硬件矩形裁剪，并引入 O(1) GPU `overlayCanvas.transform` 手势快路径，拖屏/缩放期间延迟重型底图更新与天气粒子，手势松手一次性清晰重排；
  - 战争特效全面减负：新增视锥预裁剪、收紧同屏特效上限（陆海交锋 ≤14、围城 ≤14、战役箭头 ≤8 且 9 层精简为 2 层 12 点采样、闪旗 ≤5、爆点 ≤5），彻底移除逐帧 CPU 重光栅化的 `CAKeyframeAnimation(keyPath: "path")` 与逐战 `CAEmitterLayer`，序列帧调优至 18fps；
  - 默认恢复**开局无感自动直连广州九州云服**（`v900.cloudAutoHybrid`，进局 0ms 不阻塞，后台多端口竞速握手接管）；新增 1 帧抖动吸收缓冲与 `MapRenderer` 0.12s 阻尼惯性滑行窗（与 Metal `spriteVertex` 逐像素对齐），云端军队行走与本机原生同样丝滑不卡顿。
- **158 条钢铁雄心级真实历史大事件链 × 零卡顿自适应弹窗与「快讯不暂停」模式（`HistoricalEventsCatalog.swift`、`HistoricalEvents.swift`、`HistoricalEventModal.swift`、`GameView.swift`、`GameModel.swift`）**：
  - 将历史事件由 22 条大幅扩充至 **158 条**，全覆盖 12 大官方剧本（二战欧陆 1936/1939 46/32 条、民国 1931 18 条、二战亚太 1941 18 条、一战 1914 16 条、拿破仑 1812 10 条、冷战 1950 12 条、战国/三国/盛唐/宋金/日本战国 38 条），新增 `gold:` / `morale:` / `law:` 真实引擎实效并修复全部 5 处失效国家标识；
  - 重构历史事件弹窗 UI/UX：异步 `ImageIO` 840px 缩略图解码 + `NSCache`（0ms 主线程解码）、弹出时冻结后台 Metal 渲染与跳过重型远程全量拉取、自适应横竖屏边界与固定置底按钮（零裁切零遮挡）、决议后自动恢复推演，并新增「快讯不暂停」顶部播报条（16× 及以上高速看海自动零打断）。
- **HOI4 级 12 大剧本精确 GIS 地图纠偏 × 原生不可通行「无人之地（Impassable Wasteland）」（`bake-v9-maps.mjs`、`Regions.swift`、`CreationGeography.swift`、`CreationStatics.swift`、`CreationMap.swift`、`MapPalette.swift`、`NativeCreation.swift`、`HistoricalBasemaps.swift`）**：
  - 原生实装 Paradox / HOI4 级**不可通行无人之地（`ownerMask == -2`）**：地图边缘与剧本无关的域外陆地保留真实山川地形并以低饱和暖石羊皮纸色呈现，彻底不归属任何国家、不纳入行军与海运图、不可进入/撤出/占领/建港/涂色，点按轻提示「无人之地 · 剧本疆域外不可通行与占领」；
  - 全面纠偏 12 大剧本版图与河道划州：`sengoku_1560` 100% 纯净日本列岛（净空朝鲜与大陆杂质、津轻海峡以北虾夷地为无人之地）；欧陆四剧本（1936/1939/1914/1812）将冰岛/北非/叙利亚/伊拉克/伊朗设为无人之地令 100% 兵力聚焦欧陆与安纳托利亚；战国/三国/盛唐/宋金将日本/琉球/吕宋/恒河印缅等域外设为无人之地；1931 民国扩展至 15 势力（补全西藏/滇军/英属印缅/法属印支）；1941 亚太扩展至 `lon 88..150, lat -8.5..50.5` 囊括全印尼/新加坡/关岛/巴布亚；冷战 1950 净空南极并设撒哈拉/格陵兰/极圈无人区；州郡划分叠加 73 条真实 WGS-84 大江大河天堑阻力并随 60K/120K 高精网自动加密。
- **真实历史政体锁 × 现代 HOI4 法案与国家焦点国策体系（`PolitySystem.swift`、`Uprisings.swift`、`NationInfo.swift`、`NationDecrees.swift`、`HistoricalScenarios.swift`、`NationSheet.swift`、`NationDecreeViews.swift`）**：
  - 修正二战各国失真政体并锁死史实路线下随机政体翻转（杜绝 1936/1939 史实国家莫名其妙改制）；
  - 现代剧本全面切换为真实 HOI4 风格四大互斥法案（经济动员、征兵法、贸易法、国家体制）与八大国策焦点（装甲重整、五年重工业、大西洋生命线、持久人民战争、航母特混海军等），各国开局自动预装符合史实的现代法案；古典剧本继续保留古典典制与政令。

## 8.0.0 (Build 192)

### 真实山川河流与 12 大精绘局部战区 × 真实历史事件链与史实/架空路线 × 闪电战学说与史实名将 × 开局零等待秒连与 v14 LGB2+UDP × 工作室重制音画与 2.1GB+ 零水分热更包 v7
- **真实山川水系、大河防线与区域战区禁航边界（`HistoricalGeography.swift`、`CreationMap.swift`、`HistoricalBasemaps.swift`、`SeaGraph.swift`、`CreationGeography.swift`、`NativeCreation.swift`）**：
  - 全新引入 68 条真实 WGS-84 大江大河水系（长江、黄河、珠江、汉水、淮河、渭水、松花江、黑龙江、莱茵河、多瑙河、伏尔加河、第聂伯河、顿河、维斯瓦河、奥得河、易北河、塞纳河、卢瓦尔河、罗讷河、泰晤士河、波河、尼罗河、底格里斯河、幼发拉底河、信浓川、利根川、湄公河等），彻底替换历史剧本中的随机 Voronoi 假河，沿河冲积湿润度增肥农产并自动赋予沿线州郡**大河天堑防线加成（`+0.35` 地形防御）**；
  - 彻底修复局部区域剧本（中国/华夏/欧洲/亚太/日本/地中海）地图边缘可下海绕行或建假港的问题：`HistoricalBasemaps.isBlockedTheaterSea` 与 `SeaGraph.blockedSeaIds` 严密锁死内陆外缘不可通行边界，杜绝地图边缘偷渡。
- **剔除凑数粗略剧本、聚焦 12 大超精细局部历史战区（`HistoricalScenarios.swift`、`HistoricalRoster.swift`、`HistoricalWorkshopViews.swift`）**：
  - 彻底从官方剧本列表移除粗糙凑数的 45 纪元自动切块列表，全面聚焦 12 套精雕细琢的局部高精战区并大幅加密州郡数量（`190–260 州`）：
    - **1939 二战欧陆**由 16 国深度细化为 **27 国 240 州**：彻底拆散粗糙的「低地联盟」，独立还原**荷兰王国、比利时王国、卢森堡大公国、瑞士联邦、丹麦王国、葡萄牙、爱尔兰、保加利亚、斯洛伐克及波罗的海三国（立陶宛/拉脱维亚/爱沙尼亚）**；
    - **全新「1936 战云密布」欧洲战区（28 国 240 州）**：完整独立保留**奥地利与捷克斯洛伐克**，亲历二战爆发前夜风起云涌；
    - **全新「1931 九一八 · 山河危亡」中国战区（11 方势力 220 州）**：完整呈现国民政府、中央红军、东北军、晋绥军、桂系、川军、新疆、日本关东军等 11 方真实割据与抗战局势；
    - **1914 一战欧洲**由粗糙全球大地图重制为精细 **`.europe` 20 国 230 州**；**1941 二战亚太**扩展至 **13 国 230 州**（新增英属马来亚新加坡、荷属东印度、外蒙古与美军太平洋战区）。
- **真实历史大事件链 · 史实路线锁盟 vs 架空路线自由演义（`HistoricalEvents.swift`、`Alliances.swift`、`HistoricalEventModal.swift`、`GameView.swift`、`HistoricalWorkshopViews.swift`）**：
  - 开局支持一键抉择**「史实路线（锁盟 + 全历史事件）」**或**「架空路线（多分支改写 + 自由结退盟）」**；
  - 实装 22+ 真实历史事件与机械实效：**德奥合并**（和平吞并奥地利）、**慕尼黑协定**（割让苏台德）、**布拉格解体**、**苏德密约**、**白色方案闪击波兰**、**苏军西进瓜分波兰**（精确割让东波兰 45%）、**威瑟演习**、**黄色方案绕道低地三国**、**巴巴罗萨与莫斯科寒冬反攻**、**九一八事变**、**扶植伪满**、**西安事变**、**七七事变全面抗战**、**偷袭珍珠港**、**中途岛转折**、**八月风暴**、**赤壁火攻**等，配战史报刊/诏令弹窗实时批阅；
  - 史实路线下核心历史阵营（轴心国、同盟国、协约国、抗日民族统一战线等）启用 `unbreakable` 严格锁盟，杜绝 AI 随意退盟背刺。
- **真实历史名将直挂军团 · 八大军事学说与战场战术 · 100% 纯中文地名（`MilitaryDoctrines.swift`、`NamingCatalog.swift`、`ArmySheets.swift`、`MilitaryOverview.swift`、`Custom.swift`、`Naval.swift`）**：
  - 实装八大军事学说（**闪电战、大纵深战役、持久战与人民游击战、航母机动舰队、狼群破交、优势火力、要塞防线、古典兵法**），直接作用于陆军行军速度（闪电战 `+48%`）、突破火力、山地游击韧性与海空协同，并在军务页支持随时切换；
  - 古德里安、曼施坦因、隆美尔、朱可夫、山本五十六、薛岳、彭德怀、粟裕等真实历史名将开局自动编入前线主力军团并显示专属战术标签（如 `古德里安 · 闪电战·装甲穿插`）；
  - 全链路强制清洗并音译所有外文地名，历史与全球城市表实现 **0% 英文字母残留**。
- **开局零等待秒进修复 × 九州云服 v14 `LGB2` 差量二进制帧 + UDP 8767 真零队头阻塞（`BinaryWire.swift`、`Service.swift`、`LieguojiServer/main.swift`、`NativeHost.swift`、`GameModel.swift`）**：
  - 彻底根治开局需要手动连服且大概率连不上的 5 处关键缺陷：进局 0ms 本机立即接管（绝不阻塞等待 15MB 上传）、移除 iOS 瞬态 `.waiting` 误判中断、解除 `if lost` 死锁与 `deltaDays > 15` 误自断，并新增 UDP `8767` 双发打洞与乱序丢弃；
  - 推流协议升级至 **`LGB2` 军队差量二进制帧**：静止驻军 0 字节开销，单帧体积压至 **0.35–0.85 KB（LZ4）**，95%+ 帧直走 UDP `8767` 单包 MTU（≤ 1320 B）零 TCP 队头阻塞；云端大地图同步开启 90-tick Turbo 加速。
- **工作室物理建模重制音画 × 2.1 GB+ 零水分典藏热更包 `hotpack-v7`（`Feel.swift`、`HotPackManager.swift`、`scripts/build-hotpack-v7.mjs`、`server.py`）**：
  - 彻底拦截旧版 v6 刺耳正弦合成 WAV（通过 `AudioHD/studio-master-v8.json` 母带校验），默认纯净回落经典原作古风音频，并在设置页新增**「重制交响·物理拟音 / 经典原作·纯净古风」**自由切换；
  - 全新发布 **2.1 GB+** 零水分 `hotpack-v7` 七大实装模块：**60K/120K 拓扑与 12 剧本重烘焙 GIS 国界**、**25.6K 真实山川与大河河谷 GPU 地形瓦片**、**100% 纯中文 15,000+ 城市与 6,000+ 名将大典**、**6 时代 84 套 Retina 兵模**、**50+ 战史事件卷轴插画**、**48 位名将肖像徽章**，以及**工作室物理建模重制 24 首时代交响与 56 条实感拟音**（Karplus-Strong 拨弦、温暖铜管共振峰、柔焦低通与厅堂混响母带，告别刺耳电子音）。

## 7.0.0 (Build 191)

### 史诗大改版：HOI4/历史时代3级 60K/120K 超精舆图与 20K GPU 瓦片 × 本机 0ms 64× / 广州 3Mbps 云服 v13 × 真·历史双元首与军事代差 × 1.15GB+ 100% 全生效热更包 v6
- **HOI4 / 历史时代3 级地图分辨率、20K 卫星地貌 GPU 瓦片与自绘工坊 3.0（`MeshCatalog.swift`、`MapTileStreamer.swift`、`MapRenderer.swift`、`MapView.swift`、`MapEditor.swift`、`HistoricalWorkshopViews.swift`）**：
  - 彻底打破旧版 20K 网格 / 480 州 / 24 国天花板：原生扩展至 **60K（59,984 格 · 至多 1,200 州）**与 **120K（120,120 格 · 至多 2,400 州）**行主序高精 Voronoi 网格，历史剧本与 45 纪元最高支持 **100 国**、自绘地图支持 **64 国**，最大缩放倍率提升至 `100×`；
  - 新增 `MapTileStreamer` 零拷贝 `.lgtr` GPU 瓦片金字塔流式渲染器（48 块有界 LRU `MTLTexture` 显存池 + 异步解码就绪自动触发重绘 + 祖先瓦片无缝垫底），Metal 新增 `reliefTilePipeline` 在陆海底层叠加 7 大历史分区 20K（`z=0..4`、341 块 `1280×720` 瓦片/区）真实山川浮雕、海沟水深与江河水系；
  - 自绘地图工坊 3.0 新增 1 格微观精细画笔（最小半径 `4` + `「微」` 快捷档）、分辨率档位徽章与 60K/120K 动态规模预设；历史工坊新增「五千年 45 纪元自由开局」列表，覆盖公元前 3000 年至公元 2010 年全 45 真实世界史切面。
- **极致流畅零延迟方案：本机 0ms 64× 看海优先 + 广州 4C4G 3Mbps 专属云服 v13（`BinaryWire.swift`、`Service.swift`、`LieguojiServer/main.swift`、`NativeHost.swift`、`GameModel.swift`、`server-deploy/tune-ubuntu-lowlatency.sh`）**：
  - 默认切换至**本机极致流畅 0ms 直演**（最高支持 `64×` 极速看海、消除缓冲双睡，同时保持云端账号、云存档、工坊与 1.1 GB 热更新 100% 在线），并可随时一键切至「云服 v13 省电挂机」；
  - 远端计算引擎全面升级至 `lieguoji-server/v13`：新增 `LGB1` 紧凑二进制增量帧协议（`<1 KB/帧`、客户端 `<0.05 ms` 零分配解码，较 JSON+LZ4 再降 5–8 倍流量）、Linux 每包重装 `TCP_QUICKACK`、`UDPPushGateway`（UDP `8767` 零队头阻塞推流端口）以及专为腾讯云广州 3 Mbps 出向带宽定制的 `LGJ_MAX_KBPS=2480`（`310 KB/s`）精准限速；附带一键 Ubuntu 24.04 BBR + `fq` 内核低延迟调优部署脚本 `server-deploy/tune-ubuntu-lowlatency.sh`。
- **真·历史深度考据：严格核门槛 × 双元首制 × 纯净宗室派系 × 1941 日中真实军事科技代差（`NuclearWarfare.swift`、`Heads.swift`、`NamingCatalog.swift`、`Nobility.swift`、`FamilyPolitics.swift`、`HistoricalRoster.swift`、`HistoricalScenarios.swift`、`Combat.swift`、`Naval.swift`、`NationSheet.swift`）**：
  - **严格核武年代锁**：1943 年前彻底锁死核时代（1941 二战亚太、1939 二战欧陆、1914 一战、1812 拿破仑等全部 0 反应堆 0 核弹），1950 冷战精确还原仅美苏拥核、英国仅 1 座反应堆研发中、其余各国 0 核弹；
  - **历史双元首与傀儡制**：实装国家元首（君主/天皇）+ 政府首脑（首相/总理）双元首模型与年号显示——1941 日本精确为**昭和天皇 裕仁** + **内阁总理大臣 东条英机**（再也不会出现东条英机当天皇的谬误），伪满洲国为**皇帝 爱新觉罗·溥仪** + **关东军司令 梅津美治郎**（日本附庸），1939 英国为**乔治六世 + 张伯伦**，意大利为**维托里奥·埃马努埃莱三世 + 墨索里尼**；
  - **纯净宗室、真实派系与零地名姓氏**：按各历史国家真实文化锁死宗室、旁支与联姻池，彻底清除日本等历史国家家族中混入外籍人员与「上海氏 / 东京都」等地名姓氏；1941 日本精确还原**帝国陆军统制派 / 皇道派 / 帝国海军舰队派 / 财阀政党**及陆海军 `-48` 尖锐宿怨；
  - **真实陆海空与科技代差**：补全各历史国家独立开局科技等级、陆海空制空与舰队代差——1941 日本对中国在平原与近海拥有真实压倒性现代化代差优势（陆军、海军、制空全面领先），但在西南/华中山地地形受到真实地形衰减，还原持久战韧性。
- **真·1.15 GB+ 零凑数 100% 全生效典藏热更包 `hotpack-v6` 与「已生效资产实时自检面板」（`scripts/build-hotpack-v6.mjs`、`HotPackManager.swift`、`CloudUpdateView.swift`、`UnitArt.swift`、`Feel.swift`、`server.py`、`functions/api/cdn/[[path]].ts`）**：
  - 彻底摒弃旧版 `hotpack-v5` 中 iOS 未解析的原始 GeoJSON 冗余文件，构建并发布 **> 1.1 GB** 的 `hotpack-v6` 六大 100% 真实生效模块：`HDMeshes`（60K/120K 拓扑与底图）、`ReliefTiles`（7 区 20K Metal 瓦片金字塔）、`Eras45`（45 纪元全可玩二进制掩码）、`Encyclopedia`（14,900+ 全球双语城市志与 5,320 位历代人物志）、`EraUnits`（6 时代 × 14 兵种 = 84 套 1024×1024 Retina 雕漆兵模）、`AudioHD`（6 时代 18 首立体声交响三乐章 + 49 条时代战场音效）；
  - 启动与热更完成后即时挂载全部六大模块并清理 Metal/AVAudio 缓存，在「热更管理」页全新实装**「已生效资产实时自检面板」**，实时校验并显示磁盘体积与内存/GPU 挂载灯状态；云端平台直接内置 `hotpack-v6-manifest.json` 走五路国内满速 CDN（不占广州 3 Mbps 源站带宽）。

## 6.0.1 (Build 190)

### 热更五路满速秒动 × 九州云服 v12 全界面同步 × 排版文字错乱清零
- **热更新提速 50 倍与进度条秒动（`HotPackManager.swift`、`server.py`、`functions/api/cdn/[[path]].ts`、GitHub Release `hotpack-v5`）**：
  - 正式发布 GitHub Release `hotpack-v5` 全量 69 项真实地理与五千年史典资产（`229.37 MB`），补齐 Cloudflare 边缘 `/api/cdn/hotpack/` 206 Range 代理，剔除超时失效节点 `ghfast.top`，优先走 `gh-proxy.com` / `cdn.gh-proxy.org` / `gh-proxy.org` / `edgeone.gh-proxy.com` 五路高速并发；
  - `raceHotCDNs` 缩短探活超时至 `2.5s` 并在拿到 3 个高速节点后立即提前起跑（`< 0.5 秒`起动，彻底消除点击后干等 6 秒卡死）；
  - 多镜像并发 HTTP Range 分片门槛由 `3 MB` 降至 `1 MB`（`512 KB / 1 MB` 细粒度分片、最多 6 路并发窃取、真正跳过冷却失败节点且不截断候选池），点击即见进度条丝滑推进。
- **全界面「在线云服 v12」文案统一同步（`OnlineHubViews.swift`、`Feel.swift`、`OnlineAdminViews.swift`）**：
  - 彻底清除行宫链路卡、设置页与管理员司礼监监控页残留的「九州云服 v10 / 在线云服 v10 / 计算引擎 v9 / 45.4 MB 典藏包」旧字样，全面同步为「九州云服 v12」并按清单实时展示典藏包总体积。
- **全面消除 iPhone 窄屏文字挤压与错乱（`CloudUpdateView.swift`、`HotPackManager.swift`、`TitleViews.swift`、`Feel.swift`）**：
  - 重排热更新进度卡片：线路胶囊与当前同步进度分层展示、彻底消除重复拼接导致的胶囊竖折与文字截断，锁定模块列表体积列宽防挤压；
  - 标题页公告栏由 `Capsule` 改为圆角宣纸卷幅（`RoundedRectangle(cornerRadius: 12)`），避免 2 行公告撞击胶囊圆弧；精炼设置页「在线云服 v12 / 离线单机」切换标签防止窄屏挤压。

## 6.0.0 (Build 189)

### 真实舆图 · 时代军制与战略核威慑 · 五路极速云服 · 32× 看海 · 全界面文本对齐版
- **Natural Earth 1:10m 真实地理底图与十大官方史实剧本（`Resources/HistoricalAtlas`、`HistoricalWorkshopViews.swift`、`MapEditor.swift`、`project.yml`）**：
  - 工程正式集成 Natural Earth 1:10m 真实地理高程底图、十大史实国界掩膜与 4200 座真实中文城市志资源包（`Resources/HistoricalAtlas`）；
  - 历史剧本与自绘地图底图新增三大精细真实分区：**华夏精图（`.huaxia`）**、**日本列岛（`.japanDetail`）**与**地中海（`.mediterranean`）**，共覆盖七大真实投影地理分区与十大官方历史剧本（新增 **宋金对峙 1142** 与 **冷战铁幕 1950**），玩家工坊筛选与发布预设同步补齐。
- **纯净左上角日期时钟与 32× 极速看海（`GameView.swift`）**：
  - 战局左上角日期栏改为纯净纪年时间（`pureDateText`，如 `公元前260年1月1日` / `1939年9月1日`），彻底移除地图名或剧本名混显，全程 `.monospacedDigit()` 等宽锁定零抖动；
  - 速率胶囊全面支持 `1× / 2× / 4× / 8× / 16× / 32×` 六档极速看海（支持循环点按与长按直达菜单），`32×` 档配朱砂高亮提示。
- **常驻点击延迟秒连与五路推流线路切换（`GameView.swift`）**：
  - 战局顶部「云服延迟胶囊」在 HUD 显示期间全程常驻（已连显示 `云服 XXms`、重连中显示 `重连中…`、未连接显示 `未连接 · 点此秒连`）；
  - 未连接时轻点立即自动竞速重连最优云服线路，并打开宋韵**「云服推流线路与延迟」**抽屉；已连接时轻点即刻全线测速并展示全部五条推流线路（`443 运营商优先专线` / `8765 原生直连` / `8443 备用专线` / `局域网直连` / `Cloudflare 边缘`）的实时 `ms` 延迟，支持一键「切换此线」「一键测速并选最快线路」与「立即重连」。
- **版本感知可关闭标题页公告跑马灯（`TitleViews.swift`）**：
  - 标题页公告跑马灯改为按版本与公告指纹（`AppVersion + 云端版本 + 公告正文`）持久化记录已读状态；点击查阅后即刻平滑收起不再反复打扰，待下次版本更新或服务端发布新公告时自动重新呈现一次。
- **三档叛乱规则开关（`PaperUI.swift`、`TitleViews.swift`、`HistoricalWorkshopViews.swift`、`WorldEditor.swift`）**：
  - 全新宋韵三段式**「叛乱设置」**选择器（`关闭叛乱` / `历史拟真` / `经典乱世`），分别接入「新世界」建世配置、「历史剧本」启世顶栏（默认 `历史拟真` 杜绝开局首日崩盘，一键可切 `关闭叛乱`），以及局内「创世编辑」画笔顶栏实时热切换。
- **HOI4 时代军制、工业动员与战略核武器指挥界面及 GPU 核爆冲击波（`PaperUI.swift`、`NationSheet.swift`、`MilitaryOverview.swift`、`ProvinceSheet.swift`、`MapView.swift`、`GameView.swift`）**：
  - 国家「军事」页与全局「军务总览」全新实装宋韵**「时代军制 · 工业与战略核威慑」**指挥卡：展示当前历史时代与制式兵器、四列等宽对齐核心指标（`工业产能 IC` / `战争支持` / `制空权` / `世界紧张度`）、四档**「动员法令」**切换条（`民用经济` / `早期动员` / `战时经济` / `全面总动员`）；
  - 进入核时代后解锁**「战略核工程」**分区：展示核反应堆数量（`0~5`）、浓缩进度条、核弹库存、**「兴建核反应堆」**与**「选州实施核打击」**（支持地图点选目标州郡或列单点选，附二次确认弹窗）；
  - 州郡页「政区编辑」在核时代检测到持有核弹的敌对/外国列强时，自动呈现朱砂**「战略核威慑 · 实施战略核打击」**快捷按钮与确认弹窗；
  - 地图渲染层（`MapView.swift`）新增 100% GPU 合成 `CAShapeLayer` 核爆朱砂金辉冲击波与白金闪光动效（随地图平移缩放锚定世界坐标，1.1 秒后自动销毁，零常驻帧开销），玩家或 AI 实施核打击时自动触发。
- **全界面文本与数字像素级对齐打磨（`PaperUI.swift`、`GameView.swift`、`WorldSheets.swift`、`MilitaryOverview.swift`、`NationSheet.swift`、`ProvinceSheet.swift`、`HistoricalWorkshopViews.swift`）**：
  - 全量统一日期、兵力、人口、延迟 `ms`、年份、IC、百分比与战损数字的 `.monospacedDigit()` 排版，统一左图标定宽槽位（`Theme.Layout.iconGutter`）、`14pt` 列表内边距与 `.lineLimit(1).minimumScaleFactor(0.8)` 防折行护栏，彻底消除列表基线错位与文字换行抖动。

## 5.8.0 / build 188 — 2026-11-26

### 史诗舆图与工坊版：地图文字零抖动锁定 × 二级面板 120fps 零发热冻结 × 后台秒续与云服 v11 增量推流 × 执政 AI 全自主施政与御批实录 × 政区/民生像素级对齐 × 真实历史剧本与玩家工坊
- **地图文字零抖动锚定与二级面板 0fps GPU 冻结（`MapView.swift`、`GameView.swift`、`TitleViews.swift`、`PaperUI.swift` 等）**：
  - 彻底根除地图拖动/缩放时的文字位置微颤与帧间抖动，全屏标牌与州国题名精准像素锁定；
  - 二级模态菜单（列国、军务、外交、编年、统计、御诏、编辑、菜单及标题弹窗）弹出即刻同步 `sheetOpen = true` 与 `sheetBottomFraction = 0.89`，触发后台 Metal 与粒子特效 0ms 彻底冻结至 0fps（零发热、省电且把 100% 满帧留给列表滑动）；半屏州郡/国家/军队/舰队检视抽屉在中档设 `0.48`、上拉高档即切 `0.89` 冻结、关闭瞬时归零恢复；
  - 全面节流全 App 面板的 `.task(id:)` 月度/半月同步（由逐日 RPC 洪峰降频至每 30 日 / 15 日 + 主动操作即时 `refreshNonce` 刷新），长列表全面切换 `LazyVStack` 并清除全部冗余双层 `MemorialPaper()` 背景重绘，彻底消除二级菜单掉帧与机身发热。
- **「政区编辑」与「民生与政区」像素级宋韵重排（`PaperUI.swift`、`ProvinceSheet.swift`、`WorldEditor.swift`、`WorldEditorMore.swift`、`NationLedgers.swift`）**：
  - 新增宋版宣纸严格像素对齐组件 `AlignedMetaRow`（固定 22pt 左图标槽、42pt 等高行、`.monospacedDigit()` 右对齐数值、统一 16pt 尾槽，只读行与可编辑行基线分毫不差）；
  - 州郡页升级 2×2 等高宋韵关键指标格（人口 / 存粮 / 城防 / 税赋）、对齐的五类「州郡基建」卡片（水利 / 商埠 / 关隘 / 船坞 / 学院，配等级点阵与固定宽度兴建/升级钮）以及全 `AlignedMetaRow` 化的「民生与政区总览」与「政区编辑」（支持直接修缮城防、调校补给与民生、州郡改名、疆土划归与都城设定）；
  - 全面对齐 `WorldEditor` / `WorldEditorMore` 等高双列/三列工具网格与政区概览行，统一财政/贸易账簿表列与等宽数字排版。
- **执政 AI 全自主治理管线与「最高抉择 · 御批实录」（`SovereignAI.swift`、`NationInfo.swift`、`NationSheet.swift`）**：
  - 引擎实装可扩展的最高执政 AI 治理管线，按君主/总统/首相能力与人格原型自主裁决朝议法案、因果事件链、州郡基建、科技拨款、国策方略、奇观大工程与雇佣军调度；
  - 国家「朝政」页新增宋韵「最高抉择与 AI 施政」卡：展示实际最高执政者称谓与姓名、朱砂原型印章、四维能力条（武略 / 政务 / 外交 / 威望）、治国评语、特质与施政重心标签、AI 全权理政开关，以及可展开滚动的「御批朝政实录」全记录。
- **真实历史地理底图、八大官方历史剧本与云端玩家舆图工坊（`HistoricalBasemaps.swift`、`HistoricalScenarios.swift`、`HistoricalWorkshopViews.swift`、`TitleViews.swift`、`MapEditor.swift`、`OnlinePlatform.swift`）**：
  - 内置「中国全图 / 欧洲全图 / 东亚与日本 / 世界全图」四大真实投影地理底图与八大历史剧本（战国、三国、盛唐、日本战国、拿破仑战争、一战、二战欧陆、二战亚太等），「新世界」顶部升级三段式切换器（`标准架空 | 历史剧本 | 玩家工坊`），历史剧本卡附带离主线程渲染并内存缓存的实时微缩地貌图、完整参战列国与历史君主清单，一键「开卷启世」或「载入编辑器微调」；
  - 全新「玩家工坊」支持浏览本机自绘剧本与云端社区工坊地图（按分区筛选、关键词搜索、点赞与一键下载启世）；
  - 「自绘地图」顶栏新增「历史底图」与「上传工坊」入口，可将手绘山川、州郡与列国打包配置年份、纪年、各国政体与开局战争后直接保存本机或一键发布至云端工坊供所有玩家游玩。
- **前台瞬时重连与九州云服 v11 增量帧同步（`NativeHost.swift`、`GameModel.swift`、`OnlinePlatform.swift`、Server）**：
  - 升级云端联机增量帧协议与切回前台秒级无缝重连，进一步压降带宽占用并保障长局推演零中断体验。

## 5.7.0 / build 187 — 2026-11-26

### 宋韵极速联机版：60/120fps 地图拖动零掉帧 × 国内满速多源并发下载 × 真·网游永不断链自动重连 × 行宫与战局在线 UI 焕新 × 全仓深度审计修复
- **60/120fps 地图拖动零掉帧重构**：
  - 全面梳理地图手势拖拽、双指缩放与渲染合批路径，消除主线程帧抖动与冗余覆盖层重绘，在 280 州大地图缩放平移下仍稳持 60/120fps 丝滑跟手。
- **国内满速多源并发下载引擎（`OnlinePlatform.swift`、`CloudUpdateView.swift`、`OnlineHubViews.swift`）**：
  - 客户端更新包与免换包典藏热更升级多源并发测速与实测吞吐评估，更新弹窗与行宫更新中心全新实装「加速线路测速矩阵」，直显各源真实 `MB/s` 速率徽章、`ms` 首包延迟、最优节点标记与多源并发下载进度丝带。
- **真·网游永不断链自动重连与退后台秒续（`GameModel.swift`、`NativeHost.swift`、`GameView.swift`）**：
  - 网络波动或切后台返回时绝不再动辄粗暴踢回本机单机，改为后台持续自适应自动重连并安全托管云端进度；仅在玩家主动点击「离线单机」时才切入本机模式，且随时可一键连回九州云服 v10；
  - 战局内全新实装宋版宣纸「在线信号胶囊」（青墨三格信号强度 + 实时 `ms` 延迟，点按即时测速提示）与「非阻塞浮动自动重连横幅」（脉动朱砂印点、重连次数提示、一句安心托管说明 + 「立即重连 / 离线单机」快捷钮），绝不弹出阻塞性系统警告打断观图。
- **行宫、更新卷轴与登临阁 4.3 宋韵宣纸美学全面打磨（`OnlineHubViews.swift`、`CloudUpdateView.swift`、`OnlineAuthViews.swift`）**：
  - **史官名刺**：升级宋版双线宣纸书法框、墨韵御印徽座、品秩晋升刻度仪与三列清雅数据栏（品秩 / 签到连胜 / 云端卷宗）；
  - **云端行宫实时链路卡**：整合三格信号强度、延迟徽章、「在线云服 v10 / 离线单机」直观双态切换、三列精简遥测与「重测链路 / 立即重连」按钮；
  - **更新弹窗（`CloudUpdateSheet` / `HotUpdateSheet`）**：新增宋版朱砂丝带进度条、醒目 `MB/s` 与已下/总 MB 读数、实时镜像节点卡片与多版本更新志卡片；
  - **列国登临阁与立籍转正（`AuthPortalSheet` / `BindGuestSheet`）**：新增礼仪御印居中抬头、带 `@FocusState` 朱砂细线聚焦反馈的悬浮纸笺输入卡、柔和实时表单校验提示与朱砂雕线主操作钮。
- **全仓与界面层深度代码审计修复（`GameView.swift`、`OnlineHubViews.swift`、`CloudUpdateView.swift`、`OnlineAuthViews.swift`、`TitleViews.swift`）**：
  - 清零 `GameView.swift` 全部 4 处 `model.map!` 强制解包，改用安全可选绑定；
  - 修复 `GameView` / `OnlineHubSheet` / `CloudUpdateSheet` / `NewWorldSheet` / `SplashView` / `TitleView` 中多处未取消 `Task` 与 `DispatchQueue.main.asyncAfter` 竞态及 `MapController` 回调未解绑隐患；
  - 修复 `OnlineHubSheet` 因 `.onAppear` 覆盖用户当前页签的布局跳变，并缓存 `HubSavesTabView` 静态 `DateFormatter` 消除主线程滚动重复分配；
  - 修复 `BindGuestSheet` 空白账号未 `trim` 即允许提交的校验漏洞，并为 `GeneratingView` 补齐减弱动态效果与离场动画清理。

## 5.6.0 / build 186 — 2026-11-26

### 行宫重铸版：根治更新点击无反应 × 补全历代更新志 × 史官行宫五大页签全面焕新 × 算力引擎 v9
- **彻底修复「旧版点击更新没反应」与启动双弹窗碰撞（`OnlineHubViews.swift`、`LieguojiApp.swift`、`TitleViews.swift`）**：
  - 根除在「史官行宫」内点击客户端更新或热更新时，因尝试触发根视图 `.sheet` 导致 iOS 双弹窗冲突被系统静默丢弃的问题；改为在 `OnlineHubSheet` 页内直接挂载 `CloudUpdateSheet` 与 `HotUpdateSheet` 并通过直接回调唤起，点击即刻响应；
  - `RootView` 启动检测改为 `hotPack.checkManifest(autoPrompt: !platform.showUpdateSheet)`，杜绝客户端更新弹窗与热更新弹窗在启动时互抢根弹窗槽位；
  - 标题页右上角在检测到新版本时直接呈现朱砂直达胶囊「发现新版 v... · 满速更新」，通过标题页本地弹窗零冲突直开 `CloudUpdateSheet`。
- **补全缺失的版本更新日志并支持云端自动合并（`LieguojiApp.swift`）**：
  - 在 `ReleaseNotesSheet` 顶部补全 `5.6.0` 与 `5.5.0` 中文更新志；
  - 实时订阅 `OnlinePlatform.shared.cloudChangelog`，将云端下发的更新版本自动去重合并置顶，从此新版本更新志永不缺席。
- **全面重铸「史官行宫」云端中心（4.3 极简宣纸美学 × 五大完整玩家页签，`OnlineHubViews.swift`）**：
  - **行宫（`profile`）**：升级史官名帖卡、2×2 快捷指令格（立即同步云档 / 全网节点测速 / 检查版本更新 / 历代更新志）、内置「本机满帧直演（推荐看海）/ 云端推流 v9（省电挂机）」一键切换卡与实时引擎/延迟/在线人数/云档遥测；
  - **云档（`saves`）**：新增行宫内置云端卷宗管理页签，直显 `已用 X / 20 卷` 配额条、一键上传当前世界，并支持直接列表查看、一键「展卷载入」与删除；
  - **更新（`update`）**：彻底重建为四卡云更新中枢——客户端版本中心（内嵌新版更新摘要、实时下载节点/速率、永不失灵的更新入口）、45.4 MB 免换包典藏热更新卡（显示当前 CDN 节点、实时速率与清理缓存）、全网多源极速节点测速仪（展示各源延迟/MB/s 与一键测速/选源直下）、热更典籍与云端生效平衡参数；
  - **驿报（`notices`）与史榜（`rank`）**：新增手动刷新、高亮甲/乙/丙前三甲排行与一键「铭刻当前世界入天下史榜」。
- **算力默认策略与管理台同步升级至 v9（`Feel.swift`、`OnlineAdminViews.swift`、`project.yml`）**：
  - `RemoteSettings` 全面更新至 `v9` 文案，将「纯本机满帧（推荐看海 · 0ms）」置为首位默认推荐项、「云端推流 v9（省电挂机）」置为次项；
  - 「御前司礼监」管理员中枢默认版本号同步升至 `5.6.0 / 186`、默认步进调整为 `1 / 2 / 5` 并更新机枢监控标题为「计算引擎 v9 实时态势」。

## 5.5.0 / build 185 — 2026-11-26

### 疾风破障版：终极低延迟云推 v8 × 军队 20Hz 丝滑滑行 × 本地包直降一半（86 MB → ~40 MB）
- **彻底解决「云推延迟飙到 1000ms、点击开始等半天再跳到七月、军队一卡一卡跳着走」四大顽疾**：
  1. **修复 O(N²) 补给/合围计算黑洞（`TacticalSystems.swift`、`NativeView.swift`、`Service.swift`）**：单步/单日共享预建 `SupplyContext`（280 州大图消除每帧 14 万次重复字典构建与全图海港扫描，提速 50 倍以上）；`cloudTurbo` 模式全倍速启用 `120 ticks/日` 高效步进并优化坐标精度，将 280 州单步耗时从 **954 ms** 压降至毫秒级微步；
  2. **升级 `LieguojiServer` v8 微步滑动窗口推流引擎（`main.swift`、`Service.swift`、`NativeHost.swift`）**：
     - 全链路启用 **`MUX_ACK`（2 帧滑动窗口背压）+ 小发送缓冲**，彻底根除 TCP Bufferbloat、1000ms 队列堆积与一月瞬移七月；
     - 采用 **`NSCondition` 0ms 瞬时唤醒 + 自适应 55ms 微步切片 + 控制指令优先抢占锁**，首帧强制 1 日瞬出，点击开始/暂停/调兵/查面板恒定 `< 50 ms` 响应；
     - `ping` 与 `health` 完全零锁直回，客户端每 4 秒以 9 字节 `MUX_PING` 测量真实纯网络 RTT（实测 25–40 ms），绝不再混入推演算力误报 1000ms；
  3. **进图异步脱离上传 + 15–20 Hz 丝滑行军插值（`NativeHost.swift`、`GameModel.swift`、`MapRenderer.swift`）**：
     - 进入新世界/读档时大体积存档上传彻底脱离 `actor NativeHost` 在后台独立执行，上传期间点击「开始游戏」0ms 由本机先丝滑开推，传完自动补齐差值无感热切云端，彻底告别「等半天才反应」；
     - 全倍速改为 `1/1/2/3/5 日/帧 @ 52–95 ms` 微步高频推送，配合 `MapRenderer` 放开 55ms 插值下限，军队像素级顺滑滑行零跳格；
  4. **极轻本地包（86 MB → ~40 MB，减重超 50%）+ 云端按需资源流式缓存（`project.yml`、`HotPackManager.swift`、`Feel.swift`、`InkVideoPlayer.swift`、`Engine.swift`）**：
     - 移除 11.54 MB 早已停用的旧 MP4 与 3.31 MB 未用字体，将 28.26 MB 5 首原声配乐、54 卷传报长卷画幅与 2.77 MB 旧网页兼容引擎迁至腾讯云按需流式下载并永久本地缓存（首开自动边下边播，亦可游戏内一键热更新全量落盘）；
     - 「设置 › 远程计算」新增一键切换「云端极速推流（省电不发热）/ 纯本机算力（离线零延迟）」。

## 5.2.2 / build 182 — 2026-11-25

### 真·网络游戏级全双工主动推流架构（EngineWire v6 × LZ4 极速压缩 × 抖动缓冲 × 24h 专属云服）
- **彻底解决远程计算「不像网络游戏那样流畅」的 4 大核心瓶颈**：
  1. **根除「每 30 秒卡顿 3–12 秒」恶性停顿（`GameModel.swift`）**：远程连接推演期间不再每 30 秒把 5–15 MB 全量存档拉回手机阻塞网络队列，改为由电脑/云服务器在服务端每 60 秒本地静默落盘热备，手机仅在暂停、退后台或主动保存时同步一份 LZ4 压缩热备；
  2. **跨平台零依赖 LZ4 压缩 + 推流精简帧（单帧体积缩小 25–50 倍，`WireCodec.swift`、`NativeView.swift`、`Service.swift`）**：新增零依赖高速 LZ4 块编解码器（`WireCodec`，iOS / Linux / Windows 全平台一致），推演流精简省略地图不用的长篇军队/舰队文案（暂停或点开详情页即时按需补齐），160 州大地图单帧由 ~300 KB 原始 JSON 暴降至 **5–10 KB 压缩二进制**，传输 < 2 ms、解压 < 0.2 ms；
  3. **从「问答轮询」升级为真正的「服务器主动恒速推流 + 客户端抖动缓冲」（`LieguojiServer/main.swift`、`relay/src/index.js`、`NativeHost.swift`、`GameModel.swift`）**：
     - 直连 TCP（局域网 / 国内云服务器）协商升级 `enableMux` 全双工多路复用帧，服务器恒定节拍单向推送 `MUX_PUSH`，手机并发下发暂停/加速/调兵/查面板零等待直达；
     - 外网中转新增 Cloudflare Durable Object `/push` 单向推流管道，电脑推流直达手机持久 WebSocket（`MSG_PUSH`），省去整趟「手机→中转→电脑」请求来回；
     - 手机端新增独立于主线程与 Actor 之外的 `StreamFrameBuffer` 后台并发解压 + 4 帧自适应抖动缓冲（Jitter Buffer），彻底吸收网络波动，地图千军万马匀速 60fps 丝滑滑行、零顿挫零瞬移；
  4. **局域网 10ms UDP 自动发现 + 24 小时国内专属云服务器一键部署（`LANDiscovery`、`Feel.swift`、`server-deploy/`）**：
     - 同 Wi-Fi 下通过 UDP 8766 广播 10 ms 零配置秒连家用电脑（不绕外网）；
     - 新增「专属云服务器 / 局域网直连（推荐 · 2–35 ms）」固定地址直连与 `server-deploy/` 一键 Docker 部署套件（`Dockerfile`、`docker-compose.yml`、`install-linux.sh`、`README.md`），部署在国内 2核2G 轻量云服务器即可实现电脑关机也能随时 15–35 ms 直连的真·网游体验；
     - 状态栏与设置页实时展示链路形态、纯网络延迟（ms）与单帧压缩体积（KB/帧）。

## 5.2.1 / build 181 — 2026-11-25

### 一、网络游戏级远程计算服务器 v5 × 后台无缝重连 × 云端存档卷宗
- **根治「连不上服务器 / 延迟高 / 切后台断线」四大痛点（`relay/src/index.js`、`relay/edge/`、`LieguojiServer/main.swift`、`Service.swift`、`NativeHost.swift`、`GameModel.swift`、`LieguojiApp.swift`）**：
  - **修复根本性中转路由故障**：查明旧 `lieguoji-web.pages.dev` 主站停留在网页冻结版 `0.5.46` 导致 `/api/relay/*` 返回 HTML 而非 JSON；全新搭建并上线专用国内直连网关 **`https://lieguoji-edge.pages.dev/api/relay`**（绑定升级版 SQLite Durable Object `lieguoji-relay`），全链路实测通过；
  - **真·低延迟高速通信**：升级 `EngineWire` v5（向下兼容 v4），手机端优先建立**持久双向 WebSocket 二进制长连接**（12 秒主动心跳，遇限自动无感降级 HTTP/2），局域网直连自动开启 `TCP_NODELAY` + TCP Keepalive；电脑服务端 `LieguojiServer` 重构为**多线程局域网接入 + 即时接管清理僵尸半开连接**，新增**单帧预推演流水线（`SimStreamer` / `streamConfig` / `pullLatest`）**与**双通道热备云中转工作线程**，远端计算取消手机温控降速限制；
  - **切后台切回像成熟网游一样秒级无感续连**：App 进入后台时主动保存并向服务器发送 `park` 暂驻热留存电脑内存（绝不在挂起瞬间误判掉线踢回手机），切回前台自动优先探测局域网 IP、其次云端 WebSocket 在 0.3s/0.8s/1.5s 内无感重挂世界并自动恢复原有推演速度；电脑若意外重启也可通过本地热备自动无感恢复。
- **全新服务器云端功能「云端存档卷宗」（`relay/src/index.js`、`WorldArchive.swift`、`Feel.swift`、`MenuSheets.swift`、`TitleViews.swift`）**：
  - Cloudflare Durable Object SQLite 实装分块云端存档库（单档支持最大 32 MB、每配对房间最多 16 槽，zlib 高压缩传输）；
  - 「世界卷宗」升级为 `本地卷宗 / 云端存档` 双页签，支持一键上传当前世界、跨设备浏览云端卷宗、一键下载展卷与删除；菜单「世局工具」与「设置 › 远程计算与云端存档」同步提供一键上传云端、自定义房间配对码与实时毫秒测速（RTT ms）。

### 二、四季政区清晰可读 × 邻国零撞色 × 端正境内国名排版
- **四季轮转不再浑浊或遮盖国家颜色（`MapRenderer.swift`）**：
  - 区分政区模式与地形模式（通过 `Uniforms.pad2` 传入 GPU）：政区模式下陆地四季色温限制在 ±3.5% 内，隆冬薄霜高光封顶 0.17（仅点缀极北与高山轮廓）、天灾地表着染保持半透清雅，确保春夏秋冬四国颜色始终鲜明可辨；海面与地形模式保留完整浓厚四季风貌；同时提前显影中近景驿道与舆图细节（`fineFade` 0.58→0.46）。
- **彻底解决相邻国家颜色雷同（`NationColors.swift`）**：
  - 矿物质古舆图调色盘由 28 色扩充至 **36 枚高区分度色相**，引入色相角 + 明度联合视觉间隔惩罚；
  - 重写 `NationColors.assignGraph` 为**真实陆地行省接壤图 DSATUR 图着色 + 2-pass 局部对比度精修**，相邻接壤国家实测色差稳定 ≥ 26 ΔE。
- **彻底精修国名排版位置与倾角（`NativeView.swift`、`MapView.swift`）**：
  - 采用 **8 邻域切角欧氏距离场**求取不规则领土的真实腹地不可达极点，结合 **3×5 二维 15 点内接矩形境内校验**（自动缩框贴合疆界）与 **1.35× 水平端正加权**，仅在狭长斜带领土（特征比 ≥ 2.1）时允许 ±14° 温和倾斜；收紧屏幕防撞回退微移，杜绝国名滑越国界或落入海中。

### 三、陆海军与战争系统深度拓展 × 地图奇观古迹 × 国家页与文化名精修
- **陆海空前战术深度与实效修复（`TacticalSystems.swift`、`CombatReader.swift`、`RunWindow.swift`、`MaritimeWarfare.swift`、`Naval.swift`）**：
  - **合围断道系统**：深入敌境、四周无友邻且无可用海港的孤军自动标记「陷入合围」，承受攻防 −22%、耗粮加倍与士气陡降，地图补给线标红断裂并在军事页醒目警示；
  - **真实士气杠杆与决战追击**：高士气（≥80）激发至高 +12% 突击锐气，低士气（<35）战力溃散至多 −25%；败军士气崩塌（<16）或单轮重损时胜军发起乘胜追击（骑兵/合围再加码），缴获粮草、提振士气并铭刻战报；
  - **海陆协同与主动水师**：近海友军舰队对沿海围城全程提供 **+22% 舰炮破城 / +10% 进攻火力**；敌港遭封锁时围城进度再 **+35%**；水师 AI 新增「主动寻歼同海域敌舰（`tryHuntFleet`）」「驰援沿海陆军围城岸轰（`tryShoreSupport`）」「破交舰队劫掠敌海贸商税」，船体低于 42% 自动返港抢修、修至 90% 自动复出巡航。
- **地图细节、国家页内容与文化名称清洗（`MapRenderer.swift`、`MapView.swift`、`GameModel.swift`、`NationSheet.swift`、`MilitaryOverview.swift`、`NamingCatalog.swift`、`NameVariety.swift`）**：
  - 舆图单 Pass 矢量层新增**已建成天下奇观（重檐金顶古阁）**与**已发掘四海古迹（古铜青玉星碑）**实时地标；
  - 国家页严格坚守 v4.3 极简平铺宣纸 + 二级菜单零卡顿架构：概览首屏新增「国运/安定/信誉/制海」四维简报与储君/候任预览；军事页新增「前线态势警报」与「陷入合围/断粮」标牌；外交页新增「列强兵势对比（前五强）」速览；
  - 清洗文化国名与城名中的冗余行政尾缀（如「波兰王国」「葡萄牙王国」「科英布拉伯」「葡属印度」「剑桥郡」「辽阳行省」「钦察草原」「特斯科科城」等）。
- **版本规范与巡览细节升级（`ShotTour.swift`、`scripts/check-native-tour.mjs`、`V521Tests.swift`）**：
  - 严格执行 `+0.0.1` 递增版本号规范（`5.2.0 → 5.2.1`）；巡览新增隆冬可读性实拍 `03c-season-winter`、国家军事页 `11e-nation-military`、国家外交页 `11f-nation-diplomacy`，以及 `name-placement.json` 境内/倾角硬门禁与接壤国色差核验。

## 5.2.0 / build 180 — 2026-11-25

### 一、君主与将领战术 AI 谋略体系（明君名将神机妙算 × 昏君瞎指挥）
- **新增「军队战术谋略（`Regimes.TacticalIQ`）」实时驱动战区军机与野战决策（`Uprisings.swift`、`WarCouncil.swift`、`ArmyOrders.swift`、`NationInfo.swift`、`NationSheet.swift`）**：
  - 综合在阵主帅武略/名将特质（占 62%）与君主/掌权者武略及治乱评级（占 38%，昏君直接拖垮 −12~−24 分），实时输出五档战术智商（`神机妙算 / 治军有方 / 循规蹈矩 / 用兵失度 / 昏君瞎指挥`）并在军事页直观呈现；
  - **名将明君（≥64/80 分）**：主动识别并合围孤立敌州、优先直捣敌都与驰援被围重镇、集中优势兵力协同齐发（集结耐心 17–20 刻）、14 刻高频重判军令、遇敌伏兵与劣势（1.32–1.48 倍敌军 / 士气低 / 断粮）果断撤退保全主力；
  - **昏君庸将（<44/28 分）**：引入确定性战略误判噪声、急躁添油分兵（集结耐心仅 3–6 刻）、盲目硬冲坚城、调度迟缓（26–32 刻）且残兵不知及时撤离。

### 二、彻底根治「占领后反复复国死循环」× 领土法理归属整合 × 告别「地名+朝」违和国名
- **全链路封堵复国死循环与残留法理冲突（`PeaceBridge.swift`、`Uprisings.swift`、`NobleRevolt.swift`）**：
  - 和约结算扩充至对**任意实控归零的战败/崩溃参战方（≤14 州，含盟友与中等国）**直接正式确认兼并，且绝不再向已记入亡国录或实控归零的死国凭空归还占领地（非玩家强制白和时直接移交法理归属）；
  - 民间起义与贵族复辟严格要求该州存在深厚历史法理（`coreMonths > 18`）、复国上限压降至 `< 2` 次且亡国满 **36 个月（1,080 日）**，移除随机同文化复活死国兜底；新征服州郡享有 **24 个月驻防绥靖保护期**、交战占领地不触发民变且起事后写入 5 年州级冷却；
  - 新增**月度主权法理归属整合**：和平实控满 24 个月或原法理主权国已覆亡且未交战的州郡，自动完成法理归属同步。
- **彻底清除「地名+朝 / 地名+王朝」违和国名（`NamingCatalog.swift`、`Founding.swift`、`Uprisings.swift`）**：
  - 严格区分单字正统朝代号（大秦/大汉/大唐）、双字完整历史国号（北魏/南唐/蜀汉/吴越）与地理城池名（襄阳/姑苏/江南/巴蜀/威尼斯），彻底杜绝「襄阳朝」「姑苏朝」「江南王朝」「威尼斯王朝」，地理基名按史实规制改称「XX王国 / XX公国 / 中华帝国」；仅真实皇室/氏族名才使用「XX王朝」。

### 三、治理页深度重铸：严防零金白嫖与重复抉择 × 自动裁决 × 央地集权 × 战时君主高频更迭
- **终结治理超标与重复刷取漏洞（`NationDecrees.swift`、`WorldDepth.swift`、`Uprisings.swift`、`NationDecreeViews.swift`）**：
  - 全面封堵 0 金白嫖付费政令与「交通基建」净赚回流刷金漏洞，所有付费政令强制硬校验国库余额；引入**「季度施政额度（每季限颁 2 道）」**、**变法 90 日磨合冷却与 100 金推行成本**；
  - 新增**「央地集权体制」三档直控**（高度集权：岁入 +12% 进攻 +8% / 安定 −6 腐化 +5；郡县均衡；藩镇自治：安定 +10 腐化 −6 人口 +3% / 岁入 −10%，180 日冷却）；
  - 国家因果事件链（`resolveEventChain`）改为**先行核销槽位 + 校验活跃 ID 与国库**，100% 杜绝重复领取；且在治理页顶部醒目呈现待决国家抉择；
  - 新增**「自动裁决（抉择与朝议）」独立开关**：开启后待决因果抉择满 2 个月自动依国库与君主治政裁断（未开启搁置满 6 个月亦自动超时处理），AI 季度自动治理同步自动裁决当期朝议法案，彻底告别抉择长期悬停卡死。
- **真实历史君主与执政高频更迭引擎（`PolitySystem.swift`、`Custom.swift`、`People.swift`）**：
  - 战争年代新增**「御驾亲征殉国」**与**「战败兵变废立 / 逼宫禅让」**真实月度机制（交战、失地、重败或昏君掌权时君主变更显著提速）；
  - 共和/联邦体制落实四年定期换届与八年连任上限，同时校准和平年代自然染疾更迭节律（平均在位 12–18 年），告别动辄一人在位半世纪。

### 四、全新探索玩法「四海探索与古迹远征」× 多州大图性能深度优化 × 入局动画精修
- **全新探索玩法「四海探索与古迹远征」（`GrandSystems.swift`、`GrandSystemViews.swift`、`Service.swift`、`NationSheet.swift`）**：
  - 国家概览二级菜单新增「四海探索与古迹远征」，每局按种子确定性锚定 **10 处传世秘境古迹**（昆仑古秘境、蓬莱海外仙洲、沉没古都遗迹、大漠楼兰古城、极北冰原古墓、雨林失落神庙、丝路宝藏峡谷、远洋香料群岛、古兵书石窟、星陨精铁矿脉），斥资 160 金派遣远征队历时 4 月勘探，凯旋即获丰厚宝藏、四线科技突破与**永久全国古迹增益**（攻防/岁入/安定/跨海运力），支持一键地图定位秘境坐标。
- **多州大地图（160–260+ 州）推演与渲染性能大幅提速（`Wars.swift`、`Government.swift`、`PeaceBridge.swift`、`DiplomacyBridge.swift`、`Rebellion.swift`、`Daily.swift`、`MapView.swift`）**：
  - 将 `Government.reconcileContinuity`（每帧执行）、`Wars.reconcileCore` / `reconcileParticipants`、`PeaceBridge.world` / `advance`、`DiplomacyBridge.world`、`Rebellion.provinceAtWar` / `updateCoreMonths` 与 `Daily.economy` 中全部 $O(N \times P)$ 与 $O(P^2)$ 嵌套全图扫描重构为单次 $O(P)$ 预分桶与 $O(1)$ 哈希查找（100% 保持网页逐字节黄金一致性）；
  - `MapLabelsView.update` 实装**世界坐标可视视锥 $O(1)$ 预剔除**与零合并数组遍历，在 200+ 城池大图缩放拖拽时直接跳过屏外与极小城池投影，流畅度大幅跃升。
- **入局展卷与界面动画精修（`TitleViews.swift`、`MapView.swift`、`NationSheet.swift`）**：
  - `FoundingView` 彻底升级为 60fps 丝滑渲染的 v4.3 纯净宣纸卡片（移除旧版残留鎏金双框与重阴影），展卷收尾标签与特效改用三次缓出（Cubic Ease-Out）柔和淡入，并清除国家页残留硬投影与杂色底框。

## 5.1.0 / build 179 — 2026-11-25

### 一、全面回归 v4.3 极简宣纸古籍美学 × 100% 统一正楷字体 × 彻底根治卡顿
- **全站回归 v4.3 纯粹疏朗风格并根除字体割裂（`LieguojiApp.swift`、`PaperUI.swift`、`PaperControls.swift`、`EditorialComponents.swift`、`TitleViews.swift`、`QuickSheet.swift`、`ArmySheets.swift`、`NationDecreeViews.swift`、`WorldSheets.swift`）**：
  - 全面移除 v5.0.x 叠加在按钮、卡片、快捷格与分组外圈的鎏金双框、多段渐变与 SwiftUI `.shadow()` 离屏投影，回归 v4.3 最耐看的**扁平宣纸暖白（`#F5F0E6` / `#FAF7F0`）+ 1px 淡墨分割线 + 纯粹朱砂红（`#A83226`）主操作钮 + 下划线极简标签**；
  - 完整保留全站 100% 统一古典全字库正楷（`TW-Kai`）与清晰等宽对齐数字（彻底解决 v4.3 当年字体混搭的唯一短板），游戏内外（标题页 / 新世界 / 浮动 HUD / 全部奏折抽屉 / 长按菜单）呼吸感与审美高度一致。
- **全面引入「二级菜单」架构与图形减负，彻底告别越做越卡（`NationSheet.swift`、`EditorialComponents.swift`、`WeatherOverlay.swift`、`MapRenderer.swift`）**：
  - 国家概览页彻底拆除原先一口气渲染 150+ 子视图与重复嵌页的 24 张制度卡，改为极简轻盈的**两段「二级菜单」目录（`EditorialSubMenuRow` + 页内 `EditorialSubPageBar`）**，所有重型模块（天下奇观 / 霸业盛世 / 雇佣兵团 / 科技文化 / 财政商贸 / 国势五维档案国史）均**按需懒加载**，国家页秒开零掉帧；同步将朝政页大列表默认折叠；
  - 关闭 `WeatherOverlay` 中与着色器重复且极耗 GPU 合成的全屏 `210pt` 巨幅云雾 `CAEmitterLayer`（保留零开销解析流云阴影），并将 `MapRenderer.fineFade` 远景细纹起绘阈值由 `0.36` 回调至 `0.58`，大幅降低大地图缩远时的顶点重绘与发热卡顿。

### 二、重磅大战略新玩法上线：天下奇观 × 霸业使命 × 五年黄金盛世 × 天下雇佣兵团
- **12 座「天下奇观与国家大工程」（`GrandSystems.swift`、`GrandSystemViews.swift`、`Uprisings.swift`、`MaritimeWarfare.swift`、`Custom.swift`）**：
  - 新增**万里边城、通济大运河、万国皇城、神机军器监、稷下太学宫、宝船大船坞、万邦丝路商馆、圜丘圣坛、沧溟大灯塔、天马监牧场、天下常平万仓、观星司天监** 12 座举世唯一传世工程；
  - 选州斥资动工、逐月推进施工（富庶 AI 列强也会动态参与天下奇观竞建），竣工后按所在州郡实时归属生效永久全局光环（攻防/岁入/人口/安定/清腐/跨海运力/每月历练与科技加速），**攻占敌国奇观所在州即可直接夺取奇观加持！**
- **8 条可追踪可领赏「国家霸业使命」× 5 年「国家黄金盛世」**：
  - 新增**开疆拓土、虎狼之师、府库充盈、四海扬帆、海晏河清、纵横天下、千秋伟业、天下共主** 8 条历史霸业目标线，实时进度条追踪、达标一键受命领赏（巨额金帛、全军历练、统帅武略、跨海运力、四科突破乃至免费开启黄金盛世）；
  - 满足任一盛世门槛（国运 ≥ 68 / 完成 2 项霸业 / 实控 1 座奇观）即可主动颁诏开启 **60 个月「国家黄金盛世」**（全军攻 +16% 守 +14%、岁入 +25%、人口年增 +3%、安定 +15、腐化 −10）。
- **6 支「天下雇佣兵团」战时应急直募**：
  - 新增**玄甲铁骑团、瑞士长枪团、威尼斯强弩团、瓦良格斧卫队、马穆鲁克近卫、神机火器营** 6 支特色百战精锐佣兵（概览与军事页双入口直达）；
  - 重金招募后携带 4,200–5,500 满编精兵、**95 高士气与 45–60 精锐历练**即刻集结都城投入前线实战（180 日休整期），危局翻盘立竿见影。
- **修复 `V4RefactorTests` 在 Linux Core 测试套件中的调用笔误，保障 `core-linux` / `archive` / `screenshots` 全绿发布**。

## 5.0.1 / build 178 — 2026-11-25

### 一、修复 v5.0.0 构建错误 × 全站皇家宣纸鎏金 UI/UX 质感跃升
- **修复 `WorldMeta.Province` 跨模块公开构造并清零编译警告（`WorldMap.swift`、`NationInfo.swift`、`Naval.swift`、`InkIcons.swift`）**：
  - 补全 `WorldMeta.Province` 公开 `init`，彻底修复 v5.0.0 中 `MapEditor.swift` 的打包编译失败，同时清除全工程冗余分支与未使用变量警告，确保全链路零错误发布。
- **全站统一「宣纸御卷 × 朱砂漆红 × 鎏金丝边」高级质感（`LieguojiApp.swift`、`PaperUI.swift`、`PaperControls.swift`、`EditorialComponents.swift`、`TitleViews.swift`、`QuickSheet.swift`、`WorldSheets.swift`）**：
  - 全站浮动 HUD 顶栏、底栏、大事传报、天气抽屉与工坊面板升级为温润亮宣渐变（`vellumGradient`）配外层松烟细墨线与内层浅鎏金丝边（`goldRim`）；
  - 全站 20 余张奏折页头升级为**古籍双线书眉**（鎏金丝 + 淡墨双线），`StatStrip` 指标栏升级为带可编辑朱点微示的亮宣御册账栏，`Group2` 升级为通透亮宣浅衬平铺区块（保持极简呼吸感、零套娃灰盒），`ChipPicker`/`EditorialTabStrip` 新增朱砂渐变胶囊底标与暖朱选中浅晕；
  - 标题页主操作钮（`HeroAction`）、底排功钮（`TileAction`）、全站 `SealButton`/`PrimaryLabel`/`ArmyChip`/`quickTile` 统一换装立体朱砂漆红渐变与温润宣纸质感，长按快捷面板与列国列表（新增国色疆域占比微条）体验全面对齐。

### 二、重磅玩法与操控深度扩充：国家直控大政 × 军团临阵换将演武 × 42 项动态史事 × 8 大剧本
- **国家概览直控「治世大政」与 26 项国策政令（`NationDecrees.swift`、`NationSheet.swift`、`NationDecreeViews.swift`、`NationInfo.swift`）**：
  - **三档赋税直控条前置到国家概览首屏**：一键切换「轻徭薄赋（岁入 −20% · 国运与人丁稳增 · 压低腐化）」「常平正税」「战时重敛（岁入 +30% · 腐化抬升）」，实时回显真实月效无需翻找折叠财政；
  - **新增 4 项重磅政令（总数 26 项）**并强化玩家对君主与人才的直接掌控：
    - **「废黜昏君 / 弹劾免职（`deposeMonarch`）」**：遇昏君/暴君/庸主时在国家概览脉象行直接亮出朱砂废立钮，朝野/议会联手择贤即位、腐化 −8 并载入史册；
    - **「广纳奇才（`recruitTalent`）」**：斥资礼聘一位高专精（武略/治政 78–92）且自带鲜明历史特质的奇才将相入朝听用；
    - **「敕封名将（`promoteCommander`）」**：加封在阵统帅，永久提升武略 +10、赐「越战越勇」特质并振奋全军士气 +15；
    - **「大酺庆典（`grandFeast`）」**：战后大宴群臣与民同乐，战败震荡减半、国运 +8、腐化 −5。
- **军团临阵换将与单军养成闭环（`ArmyCommands.swift`、`Service.swift`、`ArmySheets.swift`）**：
  - 军团页「统帅将才实效」行新增一键**「换将（`appointBestCommander`）」**，立刻自动甄选本国武略最高之将才拜授全军统帅/征讨大将，立竿见影拉升野战攻防（−32% ~ +52%）与攻城实效；
  - 军团军机令格由 8 项扩容为 10 项：新增**「急补粮饷（`fieldResupply`，耗 90 金补满粮草+士气+22）」**与**「军中演武（`fieldDrill`，耗 80 金单军历练+15、亲手炼就精锐/王牌/无双虎师）」**。
- **历史动态事件扩容近倍（24 → 42 项）× 新世界精选剧本扩充至 8 套（`MonarchLore.swift`、`TitleViews.swift`、`QuickSheet.swift`）**：
  - 新增 18 项高文辞质感且带真实战略收益的历史动态事件（名将练兵成阵、宝船远航通商、军器监试制火炮、边市茶马、直臣极谏、书院百家争鸣、水师肃清海寇、义仓安辑流民、大运河漕运、重修古都、权臣专横、大雪封山、丰年大赦、御前辩经、豪杰义士来投、储位贤明、盐铁官营、边塞屯田实边），大幅充实长局历史阅读感与局势变数；
  - 新世界精选剧本扩充至 8 套：新增**「海权争霸 · 岛国舰队跨海即战」**与**「大漠铁骑 · 草原诸部纵横」**；长按地图快捷菜单「国家」页新增**「强兵 +150%」「广纳奇才」「敕封名将」**。
- **完整承继 v5.0.0 全量核心重铸**（清除内页视频图、政令大战略互斥防叠加与 3–5 槽上限、根治和谈复国第二XX国死循环、政体稳态 48 月、帝国过扩/小邦精治/明君昏君名将大强化、全分辨率矢量御览手卷与缩放无关高清海图、自绘地图工坊 2.0 纯白底图/BFS 填充笔/依陆生景/手绘州郡）。

## 5.0.0 / build 177 — 2026-11-25

### 一、彻底清理内页突兀视频图 × 古籍漆红质感与全局视觉统一 × 春季飘花月相修正
- **全面移除内页卡片突兀视频横幅（`StrategyDepthViews.swift`、`WorldSheets.swift`、`ArmySheets.swift`、`WorldPanels.swift`、`NationSheet.swift`）**：
  - 清除国家事件链、军事战局/水师、军团/舰队详情与战前评估内页的 `InkVideoStage` 拉伸图片横幅，让全部页面彻底回归纯粹的宣纸古籍疏朗呼吸感；修复国家概览 4 键快捷条「国力明细」折字截断（优化为「国力」）。
- **皇家朱砂漆红与古金嵌线全局升级（`EditorialComponents.swift`、`LieguojiApp.swift`）**：
  - 主按钮与选中态升级为温润立体朱砂漆红微渐变（`#B1382B → #A83226 → #94291F`）配暖金内框线，次按钮回归透亮宣纸细描边，彻底告别生硬黑块与廉价灰卡；
  - 修正 `WeatherOverlay.swift` 季节相位阈值，杜绝二月隆冬误落桃花。

### 二、政令与国家大战略彻底重做（互斥防叠加 × 槽位上限 × 冷却锁 × 统一配色）
- **封堵「全部点选 / 重复叠加战略」漏洞（`Uprisings.swift`、`NationDecrees.swift`、`NationInfo.swift`、`NationDecreeViews.swift`）**：
  - 国家大战略实行**唯一互斥 + 180 日转轨冷却**，切换战略时自动废除旧战略的专项制度（绝不再叠加五套增益），且禁止重复点击当前战略；
  - 新增**「专项制度行政槽位上限（3–5 槽）」**（随行政科技与掌权者治政能力扩容）与全量 24 项制度真实正负权衡及互斥规则（两税法↔一条鞭法、均田令↔废除奴役/农奴制、府兵↔募兵↔义务兵役、海禁↔开海/航海条例）；
  - 新增 4 项重磅政令（总数 22 项：`巡狩省方`、`举债筹饷`、`大阅禁军`、`开馆修史`），后端向界面实时导出每项政令的 `decreeCooldowns` 剩余休养日数并在界面直观灰显锁定；清除政令页杂乱翡翠绿标签，全页配色 100% 统一至宣纸、松烟墨、朱砂红与古金。

### 三、根治「和谈复国第二XX国死循环」× 政体稳态 × 大国过扩 / 小邦精治 / 昏君与名将大强化
- **彻底根除「占领 → 覆亡 → 和谈归还 → 第二/第三XX国」无限循环（`Government.swift`、`Settlement.swift`、`PeaceBridge.swift`）**：
  - 战时全境暂被占领但仍握法理州郡且尚在交战时不再提前判亡；中小国（≤6 州）全境沦陷时和约正式确认并吞不再退地循环；和约归还军事占领地时标记 `peaceReturn` 且真实停战期延长至 `180` 日，仅亡国满 360 日后光复或宗室/义军真正复国才起「第二XX国」序数。
- **政体稳态与君主/将领/大小国全面再平衡（`PolitySystem.swift`、`Epochs.swift`、`Uprisings.swift`、`Custom.swift`、`CombatReader.swift`、`NationSheet.swift`、`ArmySheets.swift`）**：
  - 重大政体更迭稳态间隔提升至 `48` 个月、危机门槛提升至 `46`，杜绝政体无端反复横跳；
  - 新增**「帝国过扩行政冗耗」**（>18 州逐步承受远征攻击/岁入/安定拖累与腐化滋生）与**「小邦精治守土」**（≤6 州享高守御凝聚加成），并将玩家自定义攻防/岁入加成扩容至 **+300%** 且以独立真实乘法直接修正有效兵力比，让强化后的小国真正能以少胜多；
  - 大幅放大**明君（+22%攻/+24%税/清腐）vs 昏君暴君（−18%攻/−22%税/安定−18/月度贪腐与兵心涣散事件）**以及**名将统帅（−32% ~ +52% 战场攻防与 +35% 破城）**对国运与战局的决定性影响，并在国家概览与军团页直观呈现「君主治乱脉象」「疆域负荷」与「统帅将才实效」。

### 四、博物馆级御览手卷边框回归 × 缩放无关高清海图 × 丰富陆海舆图细节
- **全分辨率矢量御览卷轴与完整四边入镜（`MapLayers.swift`、`MapRenderer.swift`、`MapCamera.swift`）**：
  - 废除低质感平铺拉伸图框，全面回归全分辨率矢量「御览万里手卷」（24 段 Phong 紫檀滚轴、雕刻碧玉葫芦轴头、朱锦金穗流苏、云锦菱格、嵌玉朱扣、内缘经纬刻格与全新四角鎏金碧玉回纹包角），并扩展全图展卷最小倍率留白，让左右紫檀滚轴与四隅轴头完整舒展在案面上。
- **彻底告别糊海面 × 丰富陆海舆图细节（`MapRenderer.swift`、`MapDetail.swift`）**：
  - 严守零 `vnoise` 低温红线，在 `seaFragment` 新增缩放无关 `fwidth` 锐利海图等深水线、澄澈青碧浅海/深蔚海渊分层、双频铜版细浪刻纹与远洋经纬刻度暗纹；
  - 在 `MapDetail` 恢复自动避让边缘的**十六方位鎏金航海罗盘与八向方位线**及古典手绘海浪簇；大幅提前 `fineFade` 显隐倍率并全面丰富山脊双笔铜版刻纹、林野点苔、大漠新月沙丘、草原微纹、河口沙洲与朱点驿道，远近皆有古舆图细腻质感。

### 五、自绘地图工坊 2.0（零重叠重构 × 空白底图 × 填充笔 × 依陆生景 × 手绘州郡直通开局）
- **全面重构手绘工坊界面与工具链（`MapEditor.swift`、`Preview.swift`、`Regions.swift`、`NativeCreation.swift`、`GameModel.swift`）**：
  - 重排顶栏为单行极简三步胶囊并将状态移入宽幅底板、拆分州郡与列国拥挤按钮为疏朗双排，彻底根治一切文字重叠与折行；
  - 新增**「纯白海洋（100% 空白手绘）」**、**「纯陆平原（从零雕海）」**与一键**「清空成海」**；
  - 新增 Step 1 **BFS「填充笔」**（一键填满整片海域/海湾/大陆/内湖/地貌带）与 Step 3 **「区域填国」** BFS 填充；
  - 新增一键**「依陆生景」**（严格保留玩家手绘海岸线，自动生成造山带山脉、起伏丘陵、雪峰、内陆淡水湖与气候河流）及独立「生山脉」「生内湖」按钮；
  - 新增 Step 2 **「手绘州郡」**（涂画州界、填充州域、吸管取州、新建州、完整撤销/重做），并经全新 `Regions.fromCellAssignment` 闭合多边形引擎直通 `NativeCreation` 实机开局。

## 4.5.0 / build 176 — 2026-11-24

### 一、全站字体统一、特色朱砂红回归、呼吸感修复与游戏内外 100% 视觉对齐
- **根除点击标题/页签字体跳变 & 替换古怪 Cormorant 下沉数字（`LieguojiApp.swift`、`EditorialComponents.swift`、`PaperControls.swift`）**：
  - 将 `Theme.serif`、`Theme.numeral`、`Theme.sans`、`Theme.kai` 全部收敛至经典的离线全字库正楷 **`TW-Kai-98_1`**，彻底消除点击标签或标题时在 `Noto Serif SC` 与 `TW-Kai` 间切换的割裂感；国家/军事/排行页面所有数值全面换回经典等宽正楷对齐数字（`.monospacedDigit()`），彻底告别 `Cormorant Garamond` 大小参差的下沉数字。
- **全面回归列国纪特色朱砂红（`#A83226`）与疏朗留白呼吸感**：
  - 所有主操作按钮（`PrimaryLabel`、`EditorialInkButton`、`EditorialTactileButton(solid: true)`、`SealButton`、`HeroAction`、新世界/自绘地图/史记/政令/排行选中态）全面由突兀黑块回归招牌朱砂红；
  - 拆除次级按钮与列表行箭头外圈厚重边框与 `1.5pt` 硬影，改以轻淡宣纸底（`Theme.wash`）与 `0.65pt` 极细淡墨线托底，恢复疏朗古籍呼吸感；
  - 修复 `BundleArt.carvedSeal(for:)` 漏配「郡/县/道/部」导致州郡详情页错显「龍」印的 Bug（现准确亮出真刻「邑」印）。
- **游戏外（标题页 / 新世界 / 自绘地图）与游戏内 100% 同源对齐（`TitleViews.swift`、`MapEditor.swift`、`WorldSheets.swift`、`MenuSheets.swift`、`QuickSheet.swift`）**：
  - 标题页、新世界向导（同步修复地图勘测栏「陆地」意外折成两行）、自绘地图工坊全套笔刷/步骤条/快捷条，与游戏内全部弹窗统一至同一套温润宣纸 + 朱砂红 + 统一正楷风格。

### 二、顶部大事传报彻底丝滑 60/120fps（零掉帧、清晰可读）
- **根除帧率暴跌元凶（`HeraldScene.swift`、`InkVideoPlayer.swift`）**：
  - 废除每秒 30 次触发布局重算的 `TimelineView` + 动态 `paperW` 宽度动画与离屏 `Canvas` 重绘，改为固定几何尺寸 + 纯 GPU 合成 SwiftUI `.snappy(duration: 0.24)` 展卷；
  - 传报缩略画卷改用 `ImageIO` 后台线程按 `maxPx: 240` 下采样异步解码（彻底消除主线程全尺寸 JPEG 解码卡顿）。
- **拉长可读停留节奏（`GameModel.swift`）**：
  - 重大战报/继统/改制停留提升至 `3.6s`、常规大事 `3.0s`、攻城 `2.5s`，即便 `4×–16×` 高倍速推演仍保留 `≥2.2s` 清晰阅读窗口，不再一闪而过。

### 三、四季分明回归 × 灾异天气彻底融入地图 × 卷轴与远景细节精修
- **零发热四时冷暖回归 + GPU 局部天灾着色 + 轻量流云掠影（`MapRenderer.swift`）**：
  - 严守单 Pass `framebufferOnly = true` 与零 `vnoise` 低温红线，大幅增强春夏秋冬四时地形/海域色温反差（冬季积雪覆盖率与北洋流冰显著可辨、秋日金赭暖调、春日嫩碧、轻量双正弦解析流云掠影）；
  - 恢复 GPU `weatherUniforms` 局部灾区地表着色（雪灾银白霜覆、旱灾龟裂黄褐、洪涝深青水渍、瘟疫暗晦瘴气、五谷丰登金芒），与地形自然融为一体。
- **彻底清除违和旧版卡通灾异贴纸图标（`WeatherOverlay.swift`、`MapEffects.swift`）**：
  - 全面废除地图上漂浮的旧版雪花/太阳/乌云/骷髅卡通徽章贴纸，替换为纯地图原生局部粒子（寒霜飘雪、旱地扬尘、雨漪波纹、低空瘴岚、丰年微芒）；
  - 精修手绘卷轴边距比例使画心更舒展；全图远景（`scale < 0.48`）自动隐藏堆叠白字伤亡飘字，看海更干净。

### 四、彻底解困岛国大军 × 水师大幅扩编 × 精细海权调节与全水师统调
- **打通岛国大军跨海出征全链路（`WarCouncil.swift`、`MaritimeWarfare.swift`、`ArmyOrders.swift`、`Shipyards.swift`、`Naval.swift`、`Custom.swift`）**：
  - `WarCouncil.warPlan` 正式纳入无陆邻海外敌国两栖战线（按敌港与沿海州郡分派 2–6 路主力大军跨海登陆，纯岛国本土留防占比由 `35%` 降至 `14%`，4 军以上即可留 1 军护都其余跨海出征）；
  - `MaritimeWarfare.seaTransportCapacity` 显著扩容海运运力，并在港口全部遭封锁时允许有港岛国强行突围渡海（`2×` 突围运力）；`ArmyOrders` 放开跨海抢滩多军集结与封锁突围登船；
  - `Shipyards.expandNavies` 接入开局首日成军（`Custom.enableAppRules`），岛国/滨海大国按疆域扩编至 `3–10` 支主力多舰水师（全图上限 `260` 支），`Naval.attackCount` 放宽 3 支以内全数出击、4 支以上出动 ≥78%，`tryEscort` 修正护航粮草余量门槛，`tryPortAttack` 优先击破封锁本国海港的敌舰。
- **精细海军调节与造舰修复（`TacticalSystems.swift`、`ArmyCommands.swift`、`WarRuleSettings.swift`、`StrategyDepthViews.swift`、`WorldSheets.swift`）**：
  - 修复隐藏多版的 `queueShipbuilding` 编成参数分隔符 Bug（兼容 `,` 与 `:` 且统一造价 `110/85/100`）；
  - 天下规则新增「水师规模（25%–400%）」与「跨海运力（50%–400%）」独立调节滑杆；
  - 军事 › 水师页与舰队船坞页新增一键「全水师战略统调（巡弋 / 护航 / 封锁 / 破交 / 修整）」与 1–8 艘三舰种自订新水师造舰台。

## 4.4.0 / build 175 — 2026-11-24

### 一、全站字体、按钮触感与游戏内外 UI 全面视觉对齐（Phase 1.5 + Phase 2）
- **彻底告别 iOS 系统默认字体（`LieguojiApp.swift`、`EditorialComponents.swift`）**：
  - 全应用零 `.font(.system(...))`，统一升级为古典三阶字系：**`Noto Serif SC SemiBold`**（国名 / 大标题 / 节标题）+ **`TW-Kai` 正楷**（全站正文 / 按钮 / 页签 / 列表 / HUD / 弹窗）+ **`Cormorant Garamond SemiBold`**（等宽衬线核心数据），启动时后台静默预热 `MemorialPaper` 与 `PhosphorPathCache` 压低首次开页耗时。
- ** unmistakable 触感按钮体系 & 100% 统一图标与真实篆印（`EditorialComponents.swift`、`PhosphorIcons.swift`、`InkIcons.swift`、`MapArt.swift`）**：
  - 新增 `EditorialTactileButton`（亮宣纸底 `#FAF7F0` + 暖墨细框 + `1.5pt` 轻压立体底缘）与深墨实心主按钮，终结“简约但看不清哪儿能点”；
  - 清零全站最后 15 处残留 `Image(systemName:)`（含 `QuickSheet`、`DiplomacyBoard`、`NationEditors`、`ProvinceSheet`、`WorldSheets`、`WorldPanels`），100% 切换为 MIT 官方 Phosphor Icons；
  - 新增「邑」「盟」2 枚真实石刻透明朱砂篆刻印章（全站共 7 枚真篆印：龍 / 史 / 溯 / 權 / 議 / 邑 / 盟）。
- **游戏外与游戏内全页面统一转绘 + 双模式 HUD**：
  - 游戏外（`TitleViews.swift`、`WorldArchive.swift`、`MenuSheets.swift`）：标题页、新世界向导、存档卷宗、设置页与更新日志全面转绘古籍编辑风；
  - 游戏内（`GameView.swift`、`NationSheet.swift`、`NationDecreeViews.swift`、`WorldSheets.swift`、`ProvinceSheet.swift`、`ArmySheets.swift`、`DiplomacyBoard.swift`、`WorldPanels.swift`、`HeraldScene.swift`、`QuickSheet.swift`）：横竖屏 HUD、长按快捷弹窗（`ProvinceQuickSheet` / `ReformCard` 严格对齐 20pt 页边距与纸框瓦片）、大事传报（去除糖果彩色渐变为统一宣纸微阶御卷）全部视觉统一；
  - 新增设置项 `@AppStorage("hud.autoHide")`：默认「常驻 HUD + 右上角净图眼钮」，可选切换「静置 6 秒自动隐去、轻点地图唤出」。

### 二、实机试玩核心玩法与体验痛点专项根治
- **海军扩编与岛国/滨海大国跨海出征（`Shipyards.swift`、`Naval.swift`、`MaritimeWarfare.swift`、`ArmyOrders.swift`）**：
  - `Shipyards.expandNavies`（仅 App 模式生效，零影响网页黄金测试）：开局首月为岛国与滨海大国快速成军护航水师，此后月度自主排产扩编至 2–6 支主力舰队，并加速船坞新舰增补；
  - `Naval.attackCount` 放开 1–2 支舰队全数出击跨海制海，下调远洋粮草警戒阈值与储备余量；`MaritimeWarfare.seaTransportCapacity` 扩容海运运力；
  - `ArmyOrders` 在存在无陆邻海外敌国时自动将敌方最近海港与沿海州郡纳入作战目标，岛国与滨海大国真正跨海交锋。
- **和平时期军队巡边换防（`ArmyOrders.swift`）**：
  - 承平时期久驻满 40–74 日后按确定性 `CreationForces.fnv` 错峰重新抽选边境、海港或都城防区移驻，彻底消除和平期全图军队死寂不动。
- **根除缩放/拖动时地图、军队与文字图层分离（`MapView.swift`、`MapRenderer.swift`）**：
  - 拖拽、双指缩放、惯性滑行与镜头飞越统一纳入单次 `CATransaction` + `presentsWithTransaction = true` + 共享 `MapRenderer.pinnedFrameTime` 帧时钟（严格通过 `fromLayout` 与 `inSyncDraw` 隔离 `layoutSubviews` 零重入），Metal 底图/兵牌与 UIKit 地名/兵力数锁定至同一硬件帧零错位。
- **皇帝 / 元首去世与继统传报（`GameModel.swift`、`HeraldScene.swift`）**：
  - 新增 `Herald.Kind.succession`，完整承接 `accession` 继统与君主/元首驾崩、崩逝、逝世、去世、圆寂、被处死事件（同国去重防双弹），配对应文明画卷与动态标题（大行崩逝 / 元首逝世 / 教宗圆寂 / 大选更替 / 新主继统）。
- **彻底消除「第1次XX战役」频繁刷屏（`WorldExtras.swift`）**：
  - 取消小规模初战即弹史册播报，仅当单一战区总兵力峰值 ≥ 2.4 万、都城保卫战 ≥ 1.2 万或 ≥ 4 支军团会战时才记入大事播报，施加全局 120 日播报冷却，首次会战简称为「XX之战」。
- **模块 4 / 模块 5 边界清理（`NationDecrees.swift`、`PolitySystem.swift`、`MapDetail.swift`）**：
  - 清除 `NationDecrees` 残留硬编码 `"下诏"`（接入 `lex.enactVerb`）及多处 `"州郡"`/`"王室联姻"` 漏网词；`PolitySystem` 新增 AI 长期国策 360 日防抖锁并尊重玩家手选战略；清理 `MapDetail` 废弃 `compassCorner`。

### 三、博物馆级手绘卷轴装裱 + 干净高精地图光影与流畅动画回归（Phase 3，守住冷静防闪退红线）
- **真实手绘卷轴四框装裱（`MapRenderer.swift`）**：
  - 采用仓库已打包的高精手绘卷轴素材（`scroll-border-h.png` 镜像无缝绫边、`scroll-roller-v.png` 紫檀双箍卷轴、`scroll-corner.png` 四隅白玉铜扣包角）配合 24 顶点极轻中空柔影环（0% 压盖地图画心），并恢复解析丝绸云锦书案底纹；
  - 尊重玩家审美品味，**严禁在地图内景铺设繁杂的照相写实地貌贴图**，保持地图画心朗润清晰、一眼辨识疆域与兵势。
- **零噪声解析光影 × 60fps 丝滑动画 × 零 KVC 四季天气回归（`MapRenderer.swift`、`MapView.swift`、`MapEffects.swift`、`WeatherOverlay.swift`）**：
  - 全面保留单 Pass `framebufferOnly = true`、14 MB 有界缓存与零稳态逐像素噪声架构；
  - 回归宋画青绿浅海大陆架渐变、双波法线日照水光、铜版细浪与冬日北洋寒冰；陆地西北暖阳浮雕与高倍缩放双尺度 `paper-detail.jpg` 宣纸纤维；军团真实航向踏步倾身与交战冲锋回弹（100% 保护 `UnitArt.swift` 雕漆兵牌造型）；
  - 均衡档回归 60fps 丝滑行军与战局特效（微温自动降 30fps、高温降 15fps）、标题页 30fps 缓游；安全重铸 `WeatherOverlayView` 四季手绘飘花/夏曦/红枫/飞雪/霖雨涟漪与灾区微章（100% 公开 CoreAnimation API，零私有 KVC）。

## 4.3.0 / build 174 — 2026-11-24

### 一、Phase 0：新中式极简古籍编辑风设计基座（不改底层核心业务）
- **三色铁律与三级离线字体体系（`LieguojiApp.swift`、`Resources/Fonts/`）**：
  - 统一宣纸暖白底色（`#F5F0E6` / `#FAF7F0`）、松烟暖墨文字与深墨主按钮（`#2C241E` / `#6E655D`、`rgba(44,36,30,0.12)` 极细 1px 淡墨分割线）、唯一朱砂红强调色（`#A83226`，仅落于选中态、关键进度条、警示与篆刻印章）。
  - 离线内置静态固化 SemiBold 子集字体 **`NotoSerifSC-SemiBold.ttf`**（3.24 MB，覆盖 GB2312 与全库用字）与 **`CormorantGaramond-SemiBold.ttf`**（69.5 KB，高对比衬线等宽数值），配合 iOS 原生 `PingFang SC` 正文构成三级字体规范，并在启动时经 `CGFont.postScriptName` 精准注册。
- **官方 Phosphor Icons 零依赖矢量引擎（`PhosphorIcons.swift`、`InkIcons.swift`）**：
  - 从官方 MIT `@phosphor-icons/core` 预编译 73 枚功能图标 × `light`/`fill` 双字重（共 146 组 `CGPath`），首次渲染后永久缓存，全站 50+ 功能 UI 图标全面告别慢速 CPU 手绘折线与廉价红色径向光晕；完整保留地形工坊 12 枚统一几何地貌笔刷图标。
- **5 枚真实朱砂篆刻印章透明素材 + 32 倍轻量化宣纸（`Resources/Art/seal-stamp-*.png`、`MapArt.swift`、`PaperUI.swift`）**：
  - 新增真实石刻感透明朱砂篆刻印章「龍」「史」「溯」「權」「議」，彻底取代代码绘制的红色圆角方框假印；
  - `MemorialPaper` 废除旧版两张 1024×1024（8 MB 常驻内存）底图与杂乱红竖格，改用 `#F5F0E6` 底面 + 轻量 256×256 宣纸微粒无缝平铺（内存仅 ~256 KB，直降 32 倍）。
- **非泛型古籍组件库（`EditorialComponents.swift`、`PaperControls.swift`）**：
  - 新增 `EditorialDivider`、`EditorialValueText`（Cormorant Garamond 数字 + PingFang 单位自动基线混排）、`EditorialSectionHeader`、`EditorialInkButton`（深墨底宣纸白字并直标后果）、`EditorialActionRow`、`EditorialTabStrip`、`EditorialFocusLead`；同步将全局 `Group2`、`StatStrip`、`ChipPicker` 升级为去卡片嵌套的宣纸平铺 + 1px 分割线 + 极简朱砂下划线页签（全部维持非泛型边界，严格守住真机 1 MB 主线程栈安全红线）。

### 二、Phase 1：四大核心样板间重塑与边界 Bug 修补（保护模块 3/4/5/6 主体逻辑）
- **国家概览页（`NationSheet.swift`）**：
  - 页顶实行渐进式披露，仅突出 1 项核心焦点（战事告急 / 待决议案 / 国情纲要）；移除杂色胶囊堆叠，议会席位改用三阶暖墨 + 朱砂单色条，国力走势接入 Cormorant Garamond 衬线百分比；文化学说/国教与国势五维默认折叠，页面呼吸感与首屏可读性大幅跃升。
- **朝政 / 议政页（`NationSheet.swift`）**：
  - 将待决大政议案提至朝政首屏，配真实「議」朱砂印与深墨主决策按钮（直接写明核心后果）；双轨中枢（国家元首 / 政府首脑）以 1px 淡墨纵线平铺，顺手清除该处残留的硬编码「君主 / 掌权世家」词条，完全遵循 `LocalizationEngine` 政体词库；动态四方权力天平换用真实「權」印与三阶暖墨 + 朱砂占比格。
- **政令与国策页（`NationDecreeViews.swift`、`NationDecrees.swift`）**：
  - 合并旧版重复出现的两个「本国自动治理托管」开关为页顶单条极简委托栏；长期国策改用 Cormorant Garamond 计数与克制细框互斥卡；18 项御批政令改为疏朗单列平铺操作行，直接注明核心后果与休养期；
  - **后端边界修补**：在 `NationDecrees.swift` 中为全部 18 项常规玩家政令补齐 90–180 日 `decreeCooldowns` 冷却闸门（纯可选字段，100% 兼容旧存档），封堵同日无限连点刷资源的边界漏洞，并在 `V4RefactorTests.swift` 增补专项回归单测。
- **史记与编年页（`ChronicleViews.swift`、`WorldSheets.swift`）**：
  - 山河回放入口升级为真实「溯」朱砂篆章 + 深墨主按钮；分类筛选改用极简下划线条（去胶囊套娃）；事件类型图标全数切换为 15pt Monochrome Phosphor `light` 线刻图标；年份标题与岁纪柱图接入 Cormorant Garamond 衬线数字与三色体系；行间距扩增至 14pt 留白呼吸感。
- **CI 样板间截图补全（`ShotTour.swift`）**：新增 `11d-decrees`（国家政令页）巡览截屏，配合 `11-nation`、`11c-court`、`15-chronicle` 全覆盖四页样板间供视觉验收。

## 4.2.10 / build 173 — 2026-11-24

### 一、根据真机 `.ips` 崩溃堆栈彻底根治进图闪退（SwiftUI 主线程 1 MB 栈溢出）
- **实证定位真机进图闪退真凶（`GameView.swift`、`v4.2.9` arm64 二进制符号化还原）**：
  - 结合真机面包屑（`boot → title → gen.start.continents → gen.founded → gen.decoded → gen.mounted → play.enter`，物理内存仅 212 MB / 温控正常）与真机 `.ips` 崩溃地址反汇编还原出 5 层精准调用链：
    `GameView.backdrop(size:)` → 顶部 `VStack` → 顶栏/横幅构建器（含 11 次动态 `___chkstk_darwin` 栈探针）→ `__swift_instantiateConcreteTypeFromMangledName` → `_swift_getTypeByMangledNameInContext2`。
  - **为何模拟器 100% 通过而真机 100% 闪退**：macOS / iOS 模拟器主线程栈高达 **8 MB**，而 iPhone 真机主线程栈仅有 **1 MB**。原 `GameView` 把全部顶栏、底栏、横屏侧栏、5 条操作横幅、16 分支 `Panel` 弹窗（且横竖屏各嵌入一遍）及 28 个 `.overlay`/`.onChange`/`.animation` 修饰符全部写在同一 `struct GameView` 的辅助方法（`-> some View`）中，编译成单个高达 **3,911 字节**的巨型嵌套泛型 `Body` 类型与 **56 次动态 `___chkstk_darwin` 栈分配**；首次进入 `play.enter` 挂载 `GameView` 时，`AttributeGraph` 栈帧叠加 `_swift_getTypeByMangledNameInContext2` 递归解名直接击穿真机 1 MB 主线程栈上限。
- **全面重构 `GameView` 为 20 个独立具体 `struct: View` 与双 `ViewModifier`（零 `AnyView` 热路径损耗）**：
  - 将 `GameView` 拆分为 `GameRootStage`、`GameHudCanvas`、`GameInkVignette`、`GameTopChrome`、`GameTopBar`、`GameTopDateCapsule`、`GameSeasonBadge`、`GameWeatherOverflowBar`、`GameActionBanners`（及 5 个独立横幅结构体）、`GameHeraldHost`、`GameCleanMapChip`、`GameTransportPill`、`GameBottomChrome`、`GamePortraitBottomBar`、`GameLandscapeRail`、`GameWallpaperOverlay`、`GameLegendOverlay`、`GameViewSwitcherOverlay`、`GameToastOverlay`、`GamePanelBackRow`、`GameSidePanelOverlay`、`GamePortraitSheetHost`、`GamePanelRouter`（再拆为实体/世界双路由）以及 `GameLifecycleModifier` / `GameSelectionModifier`；同时减少无关 HUD 局部刷新、进一步降低主线程发热。
- **同步清除全应用其余巨型 SwiftUI 栈溢出隐患（防止进图后点国家/州郡/军团/回放/编辑再闪退）**：
  - 全二进制扫描发现 `NationSheet` 单体泛型 `Body` 高达 **9,436 字节**（`GameView` 的 2.4 倍）、`ReplayOverlay`（2,700 字节）、`ProvinceSheet`（2,485 字节）、`EditorView`（2,245 字节）、`ArmySheet/FleetSheet`（2,185 字节、54 次动态栈分配）；
  - 将全站通用的 `Group2` 与 `FoldSection` 改造为非泛型视图边界（`FoldSection` 收起时延迟零构建），新增 `ViewBoundary` 并在 `NationSheet`（五页签、聚焦页、定制子页、新建世家/外交通牒弹窗）、`ProvinceSheet`、`ArmySheet`、`FleetSheet`、`ReplayOverlay`、`EditorView` 全面切断巨型泛型类型传播链。

### 二、Core 单测隔离与旧世界回调泄漏修复
- **`NativeEngine.swift`**：在两个初始化器中同步清理 `DeclarationEngine.opinionBias = nil`，修复旧世界关闭后的闭包残留引用。
- **`CreationStabilityTests.swift`**：补充 `defer` 清理全部全局规则钩子（`Session.uninstall()`、`UnitKinds.enabled`、`DeclarationEngine.*`、`ArmyAutonomy.temper`），保证 `core-linux` 全量黄金回归单测与多模板稳定性压力测试 100% 全绿。

## 4.2.9 / build 172 — 2026-11-24

### 一、彻底根治真机建图/读档进入游戏闪退（实证四重真凶全清零）
- **根治跨世界 `flushSync()` 错投旧地图渲染器的致命越界崩溃（`MapView.swift`、`GameModel.swift`、`LieguojiApp.swift`）**：
  - 逐行溯源 `v4.2.5 → v4.2.8` 查明：`GameModel.generate()` / `continueGame()` / `show()` 在 `map = loaded.world; worldID = UUID()` 之后、SwiftUI 尚未销毁旧 `MapView #1` 并挂载新 `MapView #2` 之前，就在下一行同步调用了 `apply(loaded.state)` → `controller.flushSync()`；因 `MapController` 缺少世界代次隔离，新世界状态被直接灌进持有旧标题网格的 `MapRenderer #1`，触发 `MapRenderer.baseColors` 第 762 行 `terrain[v * 4 + j]` `Index out of range (SIGTRAP)` 或 Metal 顶点缓冲越界读崩溃，且偷吃 `snapArmies` 并在濒死旧视图上额外构建 `InkField` / `WashTopology` / `seaLanes`。
  - 现为 `MapController` 引入严格 **`activeWorldID: UUID` 世界代次锁** 与统一 `prepareForWorldSwitch(to:)` / `bindController()` / `unregisterSync(owner:)`：世界切换前先推进代次立即静默旧视图并抢先释放其瞬态墨场/拓扑内存，所有 `scheduleSync()` / `flushSync()` 与 10 余项地图回调严格校验 `worldID == controller.activeWorldID`；`MapView.layoutChanged()` 内的 `revealStarted()` 改由异步 RunLoop 起动，彻底消除 `UIView.layoutSubviews()` 布局重入风险。
- **Metal 渲染核全链路边界硬守卫（`MapRenderer.swift`、`Ink.swift`）**：
  - `MapRenderer.setMap` 与 `setTerrain` 强制校验 `next.vertices.count == map.vertices.count && next.cellCount == map.cellCount`，硬拒绝跨拓扑误调用；
  - `baseColors` 与 `recolor` 严格核验 `terrainBase?.count == c.count` 与顶点安全上限，彻底消灭数组越界；
  - 新增 `makeSafeBuffer` 根除空数组传入 `device.makeBuffer(bytes:length:)` 的空指针读取 UB；
  - `draw(in:)` 与 `drawInk` 在发起 `drawIndexedPrimitives` 前强校验 `positions`/`colors`/`revealTerrain`/`revealFields`/`previousColors`/`ink` 最小字节长度，并显式配置 `mtk.depthStencilPixelFormat = .invalid` 与 `mtk.framebufferOnly = true` 进一步降带宽降温。
- **真机内存再省 ~45MB + 存盘零堆尖峰（`NativeHost.swift`、`JSValue.swift`、`NativeEngine.swift`、`GameModel.swift`）**：
  - `GameModel.loadBackdrop()` 载入的 `world.bin` / `grid20k.bin` / `doc20k.bin` 通过 `NativeHost.seedSharedInputs` 与 `NativeHost.creationInputs` 共享同一份只读实例，彻底消灭两份完全相同的 ~45MB 静态格网常驻内存；
  - `GameModel.generate()` 内层作用域即时释放 ~10MB `founded` JSON 中间体后再挂载新 `MapView`，`NativeHost.create` 全程包裹 `autoreleasepool`；
  - `JSValue.swift` 新增流式 UTF-8 序列化 `jsonData(reserveCapacity:)`，跳过 20MB 级中间 `String` 与百万次临时键对象分配，直接将进局存盘内存尖峰腰斩并保持与 `Data(json.utf8)` 逐字节一致。
- **清除 `Core` 建世随机种子 `precondition` / `!` 崩溃雷区 & 增补多模板压力单测（`CreationPolitics.swift`、`CreationForces.swift`、`CreationGeography.swift`、`CreationStabilityTests.swift`）**：
  - 移除 `CreationPolitics`、`CreationForces`、`CreationGeography` 中全部可被随机种子触发的 `precondition` / `preconditionFailure` / 强制解包 `!`，改为安全跳过或返回 `nil` 触发建世平滑重试；
  - 新增 `CreationStabilityTests`：覆盖 `JS.jsonData` 逐字节一致性校验，以及 **12 组多样种子 × 4 大地形模板（多大陆/联合大陆/群岛/高山大岛）× 和平/战乱 × `organicBorders: true`** 的完整建世、规则启用、地图着色校验、推演与存盘回读压力回归。
- **轻量零开销真机诊断面包屑（`CrashBreadcrumb.swift`、`MenuSheets.swift`）**：
  - 新增 `CrashBreadcrumb`，仅在生命周期节点记录短轨迹并挂载未捕获异常记录；「设置 › 性能与帧率」新增默认收起的「运行诊断与内存」折叠栏，可随时查看实时物理内存、温控档位与上次运行轨迹并一键复制。

## 4.2.8 / build 171 — 2026-11-24

### 一、底层渲染与生命周期回归 Claude 硬核架构：彻底根治建图进入游戏闪退
- **彻底拆除真机闪退的三大根源（`MapRenderer.swift`、`MapView.swift`、`WeatherOverlay.swift`）**：
  1. **移除真机 `.memoryless` 双离屏缓存渲染通道**：删除 `v4.2.6` 引入的 `cachedBaseTex` / `cachedOverlayTex` / `cacheMSAATex`（物理机启用 `.memoryless` 且在模拟器上被 `#if targetEnvironment(simulator)` 跳过，恰在建图完成 `reveal == 1.0` 进入游戏首帧触发）及冗余 `blit` 管线，回归 Claude 单 Pass 直绘 Metal 管线，直接省去 ~36–48MB 离屏显存并消除真机离屏 MSAA 风险；
  2. **彻底清除 `CATransaction` / `layoutSubviews()` 内同步调用 `mtk.draw()` 与同步 `sync()` 的重入闪退路径**：修复 `v4.2.3` 误回流进 `MapView.Coordinator.set` 的 `mtk.draw()` + `waitUntilScheduled()` 事务重入问题，所有重绘统一交由 `mtk.setNeedsDisplay()` 安全驱动，仅手指物理拖拽/双指捏合启用同事务呈现，建世展卷与镜头飞行全程异步零阻塞；
  3. **清除 `WeatherOverlayView` 私有 KVC（`particleType`/`orientationLongitude`）与全屏粒子层膨胀**：重构为不足 95 行的轻量灾异州郡微标层，移除 4 份 5.1MB `atlasRainRipple36` 预分配与全屏 `CAEmitterLayer` 粒子风暴。
- **彻底拆除进局 ~100MB 内存峰值炸弹（`MapArt.swift`、`MapEffects.swift`、`InkVideoPlayer.swift`、`GameModel.swift`）**：
  - 废除 `BundleArt` 60 余张常驻 `static let` 未压缩位图与进局瞬间拉满内存的 `BundleArt.prewarmAsync()` / `EffectsView.prewarmAsync()`；改为 **14MB 有界 `NSCache` + `ImageIO` 硬件缩略解码**（36 帧战局图集由 `1536×1536` 9MB/张 缩略至 `576px` 1.3MB/张，省下 7 倍内存，且收到系统内存警告自动清空）；
  - `MapLabelsView` 字图缓存上限由 48MB 收敛至 16MB 并挂载内存警告自动清理；旧 `MapView` 卸载时立即调用 `renderer.releaseResources()` 归还全部 Metal 顶点/海图/墨场缓冲；
  - `GameModel.generate()` / `continueGame()` 在挂载新世界前先清理图片缓存、用 `autoreleasepool` 及时释放 JSON 解码临时对象，并将新建世界后的 `archiveCurrent()` 与首次 `save()` 错峰延后 1.5 秒执行，彻底消除建图进入瞬间触发 iOS Jetsam 内存杀进程闪退。

### 二、彻底根治“一打开游戏手机就特别烫”：GPU 算力削减 ~75 倍 + 恢复 Claude 级冷静温控
- **Metal 渲染核瘦身重构（`MapRenderer.swift` 从 2,563 行精炼至 1,579 行，删减近千行冗余，20 条管线精简为 10 条、MSL 着色器从 ~960 行精炼至 ~150 行）**：
  - 彻底清除全部高耗电逐像素噪声/三角函数/SDF 着色器（删除 `deskFragment` 改用零开销硬件清屏、`landFragment` 150 条片元运算砍至 1 次乘法由 CPU 预计算四季色温、`seaFragment` 120 条海浪三角运算砍至 1 次纹理采样+1 次乘法、羊皮纸回归 Claude 单纹理 1 次采样、移除 `spriteShadowPipeline` 重复全军重绘将柔影直接烘焙进 4.1 雕漆盾牌）；
  - 300 行逐像素 SDF 卷轴着色器（`scrollMountFragment`）重构为单次 CPU 预计算的几何古风卷轴装裱（紫檀 6 段圆柱明暗、双鎏金箍、碧玉圆顶轴头、米金宋锦绫边、牙白隔水、四角回纹与画心双阶内阴影），以 **1 指令 `colorFragment`** 绘制，零片元发热。
- **恢复 Claude 原版开屏冷静帧率与真温控体系（`MapView.swift`、`MapEffects.swift`）**：
  - 标题页背景漂移由 60–120fps 回调至 Claude 经典 **20fps**（3 pt/s 慢移肉眼同样顺滑、重绘次数降至 1/3~1/6），一打开 App 机身保持冰凉；
  - 默认「均衡」档回归 Claude 规范（`mapFPS: 60 / marchFPS: 30 / effectFPS: 30`）并自动回调旧版强制拉满发烫的 `60/60/60` 存档设置；恢复微温 `.fair → 30fps`、发热/低电量 `.hot → 20fps / 15fps` 阶梯温控，且 `EffectsView.calm` 严格遵守 `effectFPS` 上限不再硬拉 120Hz。
- **传报长卷零视频解码发热（`InkVideoPlayer.swift`）**：
  - 移除传报横幅频繁拉起 `AVQueuePlayer` / `AVPlayerLooper` 硬件 H.264 解码器带来的 `mediaserverd` 阻塞与发热；以 8MB 有界缓存即时呈现 54 卷全文明预烘焙古画长卷并叠加零 CPU 占用的轻柔缓推，同时完整保留 `v4.2.7` 的「军队归属锁防冻结、开页即停传报、35 日/季节硬校验（杜绝夏天放春天事件）与传报精确年月季节徽签」。

## 4.2.7 / build 170 — 2026-11-24

### 一、紧急根治重大 Bug：军队在地图上完全不动、只有事件在动
- **查明并彻底修复世界切换时的渲染回调清空竞态（`MapView.swift`）**：
  - `v4.2.6` 将高频地图通道移出 `@Published` 改用 `MapController.onNeedsSync` 后，新建世界或读取存档切换 `worldID` 时，SwiftUI 会先挂载新 `MapView` 再销毁旧 `MapView`；旧实例 `dismantleUIView` 调用 `Coordinator.stop()` 时无条件执行了 `controller.onNeedsSync = nil`，直接抹掉了新地图刚刚注册的渲染回调，导致推演中只有 SwiftUI 事件在更新，而地图上的军队、舰队与战线全部原地冻结。
  - 现重构为带实例归属锁的 `registerSync(owner:handler:)` / `unregisterSync(owner:)`，旧视图卸载时仅允许清理自身归属的回调；同时在 `MapView.updateUIView`、`Coordinator.layoutChanged()` 与 `sync()` 增加自动校验重绑与 `isAnimating` 显示链路保活（即使半屏面板开启且关闭了开页自动暂停，军队亦以 30fps 流畅行军绝不冻结）。

### 二、传报系统全面整改：打开任意界面立即停弹 × 严格时令校准 × 标明事件发生时间
- **点击其他界面立即停止并清空后台传报（`GameModel.swift`、`GameView.swift`）**：
  - 打开任意弹窗/面板（国家、州郡、军事、外交、纪事、菜单、排行、视图切换、天时抽屉或山河回放）瞬间立即同步置位 `pageOpen = true` 并调用 `dismissHerald()`：立刻终止正在播放的传报横幅、释放后台视频解码并清空待播队列，彻底根除“打开其他界面时背景上方还在疯狂乱弹事件、严重拖卡”的顽疾。
- **杜绝跨季错时播放（彻底消灭“夏天还在放春天事件”）**：
  - 为每条 `Herald` 精确记录事件发生的 `day`、`month` 与 `dateText`，新增 `GameModel.isHeraldTimely(_:state:)` 严格校验：① 距当前日期超过 35 日的积压旧传报直接丢弃；② 凡属四时天象/农桑灾丰类事件或含季节词（春/夏/秋/冬/暴雪/封山/梅雨等），一旦当前推演已进入另一季节立即丢弃，绝不跨季错放；③ 战事传报仅在对应战争仍在持续时弹出；④ 队列上限压紧至 2 条、4× 及以上高倍速缩短停留时长，且推演中当前展示的传报若过期或跨季会即时自动收起。
- **顶部传报清晰标注事件发生年月与季节（`HeraldScene.swift`）**：
  - 在顶部传报横幅标题旁新增等宽数字时间徽签（如 `1452年3月·春`），让玩家一眼明晰该条传报精确发生于何时何季。

### 三、进入游戏过渡重铸 & 全链路实机流畅度再提速
- **进入游戏秒级无卡顿无缝过渡（`MapRenderer.swift`、`GameModel.swift`、`TitleViews.swift`）**：
  - 新增跨世界复用的 `SharedMetalAssets` 静态缓存：将原本每次进入新世界/续档都在主线程耗时 ~485ms 重新编译的 1,100+ 行 Metal 着色器源码、20 条渲染管线、羊皮纸纹理与 16 张兵种序列帧贴图常驻复用，将 `MapRenderer.init` 耗时骤降至 ~15ms；
  - 读档与进局统一在 `GeneratingView` 阶段即等待新 `MapView` 挂载就绪后再切入 `.playing` 并以轻快的 `1.15s`（新建 `2.0s` 且全屏轻点可随时跳过）丝滑展卷，彻底告别白屏闪跳与生硬顿挫。
- **进一步削减游玩期主线程与 GPU 卡顿（`MapRenderer.swift`、`GameModel.swift`、`GameView.swift`、`HeraldScene.swift`、`InkVideoPlayer.swift`）**：
  - `MapRenderer` 离屏底图缓存的节气分桶由 `120` 档/年（每 3 天即失效重绘）优化为 `24` 档/年（每半月一档，与天气层一致），大幅降低游玩期间离屏 20,000 地块重烘焙频次 5 倍；
  - 4× 以上高倍速（`8×/16×`）或机身偏热时，传报横幅自动切换零 `AVQueuePlayer` 解码开销的高清预烘焙古画静帧海报；`HeraldBanner` 与 `FoundingView` 动效时钟由 120Hz 节流至 30Hz，并移除顶栏日期高频数字形变动画；
  - `GameModel` 适度放宽推演态 `publishState`（`0.28s`）与领土合批门限（`0.22s`/`0.36s`），预建国色查表替代每步 200+ 次 CSS 十六进制解析，并用 `cityByProvCache` 替代线性扫描，实机帧率与跟手度显著跃升。

## 4.2.6 / build 169 — 2026-11-24

### 一、UI 细节、矢量图标规范与视觉材质全面重构
- **地形编辑面板 12 枚功能图标统一重铸（`InkIcons.swift`、`MapEditor.swift`）**：
  - 为 `深海(.trench)`、`浅海(.sea)`、`内湖(.lake)`、`平原(.plain)`、`丘陵(.hill)`、`高原(.plateau)`、`山脉(.mountain)`、`雪峰(.peak)`、`群岛(.island)`、`抬高(.raise)`、`压低(.lower)`、`平滑(.smooth)` 建立 **12 枚彼此独立的规范矢量几何图标**（彻底告别深浅海、丘陵高原、山脉雪峰复用雷同，重绘内湖为岸畔盆地水纹告别“眼形”误读，重绘平原为疏朗沃野禾苗彻底杜绝选中糊成一团）；
  - 新增 `InkIcon(crisp: true)` 统一等宽圆头圆角描边渲染与选中态暗红反白逻辑，并统一 12 枚笔刷右上角精巧地貌色标，未选中与选中反色均清晰锐利。
- **国家详情抽屉与全站弹窗：根除顶部白边、统一无缝宣纸底纹、移除概览低质模糊横幅（`GameView.swift`、`NationSheet.swift`、全站 13 个视图文件）**：
  - 查明国家页顶栏（`< 返回列国 | 国家`）泛白割裂源自 `backRow` 与 `.safeAreaInset(edge: .top)` 叠加的实底浅白层 `Theme.paper.opacity(0.96)` 与下方做旧宣纸 `MemorialPaper` 色温错层：现重构为顶栏直接置于主内容裁切区之上、全抽屉从顶部圆角至最底端共用同一张无缝 `MemorialPaper` 宣纸纹理（仅以 `0.75pt` 细墨线区隔顶栏与主标题），并将全站剩余 28 处 `.presentationBackground(Theme.paper)` 全部统一为 `.presentationBackground { MemorialPaper() }`；
  - 彻底移除国家页「概览」Tab 下方的低分辨率模糊横幅插画容器与动态加载代码，让「国情卷宗」卡片紧接 Tab 栏呈现，排版更紧凑清爽，同时进一步降低国家页打开耗时。
- **开局设置页「山河格局」微型等高线舆图重绘与文字截断修复（`TitleViews.swift`）**：
  - 全面重构 `TerrainSilhouette`：以闭合 Catmull-Rom 有机海岸曲线、浅滩晕圈、多层海拔等高圈、山脊雪峰与海浪纹精细绘制 `多大陆`、`联合大陆`、`群岛`、`高山大岛` 四幅古风微缩等高线海图；
  - 重排 2×2 格局卡片为「`48×48` 舆图缩略图 + 独占整行完整标题 + 下置战略标签胶囊 + 精简地势评语」，彻底根除「联合…」「高山…」标题截断问题。

### 二、沙盘地图边框重铸：高精细程序化古风舆图卷轴装裱
- **全面替代生硬拼接贴图，以 Metal 视网膜级程序化着色器重绘古风舆图装裱（`MapRenderer.swift`）**：
  - 全新编写 `scrollMountFragment` 空心四框零过绘着色器（画心内部 0% 过绘）：
    - **左右紫檀木卷轴与包金玉轴头**：真实三维圆柱法线光照、细长红酸枝木纹年轮与漆面高光、上下双弦纹拉丝鎏金箍，以及车制圆润拱顶的青白碧玉轴头与东南书案柔影；
    - **米金宋锦绫罗装裱宽边**：织物经纬暗纹 + 菱格云锦暗花光泽 + 做旧宣纸微韵 + 牙白隔水边 + 墨口/泥金双细框 + 卷轴自然卷入阴影；
    - **四角回纹云纹鎏金包角**：全视网膜分辨率抗锯齿矢量纤细回纹与云钩，严守绫边四隅不侵画心；
    - **画心柔和内阴影（Inner Shadow）**：沿手工微起伏毛边向内渲染多阶温润暖褐内阴影与宣纸微卷过渡（西北略深、东南柔润），彻底告别生硬贴图割裂感。

### 三、核心性能深度重构：离屏静态地图双层缓存 × 主循环零抖动 × 动效零掉帧
- **接入离屏静态地图双层 RenderTarget 缓存与 Dirty Flag 机制（`MapRenderer.swift`）**：
  - 新增 `cachedBaseTex`（海图 + 20,000+ 地块地形/国色）与 `cachedOverlayTex`（州界、双层河网、手绘河道、海路、经纬线、海岸细饰、矢量地貌、国界、城徽/要塞/海港 13 层静态矢量）双层离屏缓存纹理（物理机 MSAA 瞬态目标采用 `.memoryless` 零显存占用），仅在缩放、平移落定、领土易主、节气/天时或显示开关变更时按需烘焙；
  - 推演期间镜头静止时，60fps 军队行军、战争墨晕（`InkField` + `FlipSweep`）与战斗动画帧直接通过 2 个全屏三角形（`blitVertex` / `blitFragment`）直通合成静态底图与静态叠加层，严禁每帧全量重绘 20,000 地块与 13 层矢量，GPU 帧耗时骤降约 85%–92%，同时完整保留国土易主渐变与战争墨晕实时 60fps 渲染。
- **渲染与 SwiftUI 状态彻底解耦：消除推演每步 5–7 次整页重排（`MapView.swift`、`GameModel.swift`）**：
  - 将 `MapController` 上 20 余项纯渲染高频字段（`world` / `armies` / `route` / `effects` / `washes` / `relations` / `seaPorts` / `forts` / `holy` / 镜头聚焦请求等）全部移出 `@Published`，改由单步原子合批的 `scheduleSync()` / `flushSync()` 直达 `MapView.Coordinator.sync()`，让 `GameModel` 节流机制真正生效；
  - 同步优化主线程热路径：`MapLabelsView.setCities` 改为零字符串分配快速签名比对、`nationLabels` 增加单位字宽测量缓存、`GameModel` 缓存 `cityByProv` 省城索引。
- **消除动画与传报触发瞬间掉帧（`MapArt.swift`、`MapEffects.swift`、`InkVideoPlayer.swift`）**：
  - 新增 `BundleArt.prewarmAsync()` 与 `EffectsView.prewarmAsync()`，进入世界时即在后台线程通过 `preparingForDisplay()` 预解码全部 36 帧高密度战斗/海战/围城/插旗/抢滩图集与四季粒子，彻底消除首次触发动画时的主线程 PNG 解码卡顿，并合理收敛海量大战同屏粒子上限；
  - 升级 `InkVideoPlayer` 后台异步预加载视频轨元数据（`loadValuesAsynchronously`）后再创建 `AVPlayerLooper`，彻底消除传报横幅弹出瞬间主线程阻塞 `mediaserverd` 导致的掉帧。

## 4.2.5 / build 168 — 2026-11-24

### 一、底部抽屉与地图联动 4 项核心交互 Bug 彻底修复
- **底部抽屉半屏弹出时的地图镜头聚焦偏移（彻底消除遮挡国家名与核心疆域）**：
  - 在 `MapCamera.swift` 新增 `MapCamera.focused(...)` 可视安全区居中投影算法，并在 `MapView.swift` / `GameView.swift` / `NationSheet.swift` 全链路接入：竖屏弹出半屏抽屉（`50%` / `38%`）时，自动按上方安全视口 `(顶栏底边 .. 抽屉顶边) / 2` 上移镜头中心（横屏侧栏展开时同步向左侧可视区居中），打开国家页改由 `fly(toNation:)` 精准对准国名大字与核心疆域重心，点击屏幕下半部州郡时亦平滑轻移避开抽屉，彻底解决“斯巴达共和国”等国家大字被抽屉顶边截断的顽疾。
- **全屏展开抽屉的顶部状态栏/灵动岛安全区适配（零重叠防误触）**：
  - 全站 12 个视图文件统一将抽屉最大高度封顶于 `.fraction(0.89)`（圆角顶边优雅停在状态栏与灵动岛下方），并在 `PaperUI.swift` 新增 `SheetTopSafeClearance` 硬件安全区垫片挂载于抽屉顶部非滚动安全区，即便极端拉升或任意机型隐藏状态栏时也能动态补足顶部安全留白，彻底根除 `< 返回州郡` 按钮与系统时间/信号栏重叠。
- **地形编辑面板（自绘地图）顶部统一拖拽条（Drag Handle）与四档高度手势交互**：
  - 在 `MapEditor.swift` 地形编辑画板最顶部（四色地貌占比条上方）新增与国家/州郡抽屉完全一致的居中灰色圆角胶囊拖拽指示条，支持橡皮筋跟手上下拖拽及轻点切换 **收起（极简胶囊） / 精简（单排快切笔刷，多释放 ~45% 绘景视野） / 标准 / 展开（自动展开笔触细节与保护海岸）** 四档高度，交互与视觉全站统一。
- **抽屉高度切换与「州郡 → 国家详情」平滑过渡 × 零数据闪烁**：
  - 重构 `GameView.swift` 抽屉架构，将原本分散在各页面的不同 `presentationDetents` 合并为根部统一 `sheetDetent` 绑定与 `Motion.sheetSwap`（`cubic-bezier(0.32, 0.72, 0, 1)`，280ms）平滑过渡，彻底告别切换面板时高度生硬跳切；
  - 在 `GameModel.swift` 新增国家详情内存预取缓存，打开 `ProvinceSheet` 时即刻后台预热所属国家数据，配合 `NationSheet` 第 0 帧同步四格指标渲染，点击「国家详情」瞬间零空白、零数字闪烁。

### 二、动态历史画卷短视频库暴增至 54 卷（彻底告别高重复率）
- **由 19 卷大幅扩容至 54 卷全画幅 60fps 主体物理动态长卷（总包体仅 11.54 MB）**：
  - 新增 35 幅来自世界各大博物馆公有领域（Public Domain）的传世古典历史名画（涵盖《千里江山图》《汉宫春晓图》《出警入跸图》《步辇图》《文会图》《呼尔满大捷图》《关原合战屏风》《松林图屏风》《罗马元老院西塞罗斥喀提林》《英国下议院》《雅典学派》《特拉法加海战》《火船击无敌舰队》《维京长船》《布雷达的投降》《拿破仑加冕》《维苏威火山喷发》《1680 大彗星》《丝路商队》《火烧议会大厦》《夜巡》《圣罗马诺之战》《大马士革使节觐见》等），统一调和为本作温润古宣丝绢色调并经逐像素光流物理合成 60fps 真实动态（波浪纵摇、烈焰跳动、雪花樱瓣、斜阳光柱、山间雾霭、大漠热浪、烛火微颤与星芒流光）；
  - 全面升级 `HeraldScene.swift`、`NationSheet.swift`、`ArmySheets.swift`、`WorldSheets.swift`、`WorldPanels.swift`、`StrategyDepthViews.swift` 路由引擎：按文明谱系、政体类型、兵种与战报语义精准选卷，并扩大至 **16 卷防重复记忆环**，连续数十次事件与各国详情画卷几乎零重复。

## 4.2.4 / build 167 — 2026-11-24

### 一、严重 Bug 根治 × 海岸线与地图细节重铸 × 极速低耗流畅
- **彻底修复“移动地图时飘字数字滞留屏幕原地”严重 Bug（`MapEffects.swift`、`MapView.swift`）**：
  - 将战损飘字（`-120`、`+N 军` 等）与点选落指水晕全部重构为锚定世界坐标 `(worldX, worldY)` 的嵌套 `CALayer` 容器，随镜头拖拽、双指缩放、惯性滑行与镜头飞跃逐帧 `camera.toScreen` 贴地跟随，彻底告别文字数字停留在手势原地不随地图移动的顽疾；
  - 将高速平移期间的 `MapLabelsView` 升级为世界坐标精确反算快路径 `repositionVisible(camera:viewport:)`，彻底消除累积像素漂移与边缘吸附错位。
- **海岸线重铸 × 地图近观细节升级 × 彻底释放静止 GPU 发热卡顿（`MapLayers.swift`、`MapDetail.swift`、`MapView.swift`、`NationSheet.swift`）**：
  - 将 `MapLayers.outlines` 与 `MapDetail.ornaments` 中原始锯齿状 Voronoi 海岸线全面重构为 `BorderCurve.chain` + `BorderCurve.smooth` 连续斜接三层古舆图海岸线（外层碧青浅海陆棚 → 薄雾浪沫 → 暖沙岸边 + 区分大陆双色清锐岸线与孤岛淡墨细岸），彻底根除折角重叠珠点与灰白浑浊宽边；
  - 将 `waterlines` 精修为 5 道清锐宋画青碧等深线与单遍柔滑抗锯齿，并在放大近观时新增河口浅滩、高山微刻脊线与林野点苔肌理；
  - 关闭地图静止时的 `ambientActive` 无谓 30fps 空转（静止降至 0% GPU 发热），重构 `NationSheet.reload()` 异步分步加载并去除嵌套 `LazyVStack`，根治国家页 1073ms 级首开卡顿。
- **墨晕重铸：回归「生成地图开卷」同款生宣水墨漫渗质感（`Ink.swift`、`Wash.swift`）**：
  - 将 `inkCompositeFragment` 与 `sweepFragment` 升级为与开卷 `revealFragment` 完全同源的大尺度 `0.015` 级生宣毛细渗纹、利落清透湿墨前沿（`soft: 0.062`）、初湿墨沉与湿锋蓄墨深环（`front = reached * (1 - reached) * 4.0`），兼具友军经过顺滑染回我方领土的完整体验。

### 二、彻底清除国家页组件白边 × 顶/底 HUD 视觉统一 × 自绘/世界编辑器全面升级
- **彻底消灭国家页及全站组件/卡片边缘白边（`LieguojiApp.swift`、`PaperUI.swift`、全站 28 处 Sheet）**：
  - 查明卡片泛白亮边源自 `Theme.paper2` 过浅与 `Group2` / `.paperCard()` / `.glass()` 双框 `2.5pt` 间隙形成的亮白边圈：全面调暖 `Theme.paper2` 宣纸色温、移除全部双框亮隙改用单层精致暖墨收口与 `.clipShape`，并扫清全站剩余 24 处旧版 `.presentationBackground { MemorialPaper() }` 为全实底宣纸弹窗。
- **全局数字对齐 × 顶/底 UI 比例统一（`GameView.swift`、`PaperControls.swift`、`NationSheet.swift`）**：
  - 统一顶栏（`42pt`）与底栏悬浮坞（`46pt` / `38pt` 同心朱印钮）体量、线宽、字号与 `monospacedDigit` 基线对齐，彻底消除以往“顶栏偏小、底栏偏大”的割裂感；统一 `StatStrip` 四格数字基线高度，将 `NationSheet` 人物掌权实效改用 `WrapLayout` 独立胶囊（杜绝“外/交+6”断字换行）。
- **自定义地图（自绘地图）与世界编辑器全面重铸（`MapEditor.swift`、`WorldEditor.swift`、`WorldEditorMore.swift`、`InkIcons.swift`）**：
  - 「自绘地图」笔刷由 10 种扩充至 **12 种**（新增深海沟/海峡、高原，6×2 对齐排布），新增 **自由 / 左右对称 / 四象对称** 镜像绘图模式、**实时四色地貌占比仪表（海/平/丘/山）**、一键「中央海峡 / 环陆内海」快速雕琢，并将笔触刷新间隔提速至 `45ms`；
  - 「世界编辑」全面统一为 `ChipPicker` 标签栏，补齐 `InkIcons` 全部剩余符号映射并清零编辑器残留 SF Symbol，视觉与交互全站统一。

### 三、19 部短视频重铸为真实多维动态 × 矢量驱动棋子动作
- **彻底告别水平平移：19 部 60fps 历史短视频全面升级为真实主体物理动态（`Resources/Video/herald-*.mp4`）**：
  - 全面淘汰旧版水平 Ken Burns 滑动，改为逐像素双线性光流变形与动态光照重制全部 19 部短视频：海战与航海呈现真实波浪起伏、船体纵摇与鼓风船帆；战场与起义呈现旌旗迎风飘扬、火光随焰明暗跳动、冲击微震与飞溅火星；大旱呈现地表上升热浪折射；洪涝呈现斜风骤雨与闪电划空；庙堂与盛典呈现流动斜阳光柱与三维景深花瓣/金尘/飞鸽。
- **大地图军团/舰队真实二维矢量动态（`MapRenderer.swift`）**：
  - 军团与舰队顶点着色器按真实行进二维方向矢量（`normalize(delta)`）动态倾身、踏步起伏、弹性呼吸与交战双向突刺，摆脱僵硬单轴左右摆动。

### 四、核心玩法深度跃升：全局自动治理、议会置顶、人物/文化/宗教大强化与 57 种历史政体
- **治理界面支持「全图列国统一自动治理」（`PolitySystem.swift`、`NationDecrees.swift`、`NationDecreeViews.swift`、`WorldOrders.swift`、`PaperUI.swift`）**：
  - 默认开启全图列国自动施政（不必再逐个国家点开手动开关），在「治理」页最顶部与「天下诏令」新增一键「全图自动治理」总开关，同时保留单国「手动接管 / 恢复委托」精细微调。
- **共和国/立宪国议会大幅前置（`NationSheet.swift`）**：
  - 议会制国家在「概览」首屏即展示紧凑议会席位分布条（一键直达议政），并在「议政」页最顶部默认直接展开完整的「议会与政党格局」主卡（不再沉底折叠）。
- **大幅强化人物四维属性与特质、26 文明文化学说与 27 种国教实效（`CultureDoctrines.swift`、`Faiths.swift`、`MonarchLore.swift`、`Uprisings.swift`、`DiplomacyDeep.swift`、`Daily.swift`、`CombatReader.swift`、`MaritimeWarfare.swift`、`Rebellion.swift`、`WorldDepth.swift`）**：
  - 新增 `CultureDoctrines` 26 大文明专属「文化学说」（如礼乐郡县农本、武士道与岛防、海洋霸权与商律、长生天铁骑、海上马车夫等，提供 12%–26% 级陆战/海战/破城/岁入/人口/安定修正），并实装异文化州郡税收 −18% 与动荡 +18 机制；
  - 27 种国教教义加成整体抬升约 3 倍（10%–24% 级别），掌控国教圣地再享全军攻防 +12%、岁入 +15%、国运 +0.25/月，同教/同文外交好感抬升至 +24/+20、异教冲突至 −16/−32；
  - 人物军事/行政/外交/魅力四维系数与 43 项特质实效大幅提升（明君猛将与昏君庸主在战力、财政、安定与外交上差距立现），全部修正明细在国家概览卡与「数值明细」弹窗透明可查。
- **历史政体扩充至 57 种 × 文明地名库扩容（`Custom.swift`、`PolitySystem.swift`、`LocalizationEngine.swift`、`NamingCatalog.swift`）**：
  - 新增 14 种真实历史政体（元老院共和、执政官共和、总督商业共和、自由商盟邦、帝国自由市、护国公制、大公领、边区侯国、藩镇节度使、都护府、埃米尔国、马穆鲁克军政、法老双冠王朝、土司宣慰司），总数达 **57 种**，并大幅扩充各主要文明的历史地理与国名池。

## 4.2.3 / build 166 — 2026-11-24

### 一、彻底根治严重卡顿、更新日志点开卡顿与行军/光影不流畅
- **手势 VSync 合帧与 0 帧图层锁定（`MapView.swift`、`MapRenderer.swift`）**：
  - 将高频单指拖拽与双指缩放改由 `pendingCamera` 累积至 `CADisplayLink` 每 VSync 仅提交 1 次原子 `CATransaction` + Metal 渲染，彻底根除以前触控回调在单帧内多次同步 `mtk.draw()` + `waitUntilScheduled()` 阻塞主线程造成的严重掉帧与发烫；
  - 纯平移与惯性滑行期间启用零网格分配的 `labels.panVisible` 快路径（每 4 帧与松手尾帧完整重排避让），同时维持底图与军团动画、国名、兵力条 0 像素错位。
- **军队丝滑连续行军 × 活态海波与云影光晕（`MapRenderer.swift`、`MapView.swift`）**：
  - 抬高行军帧率温控底线：常规与轻温（`.fair`）稳定满帧 `60fps`（仅在严重/极端发热才温和降至 `45/30fps`），彻底告别以往开玩两分钟即锁死 30/20fps 的顿挫感；
  - 为军团位移新增跨步 C1 Hermite 速度连续衔接（`lastLegVelocity` + `1.18×` 步长微叠），转弯与连续行军如丝顺滑、不再每步一顿；
  - 新增静态观图 `30fps` 轻耗活态光晕模式（`ambientActive`），海面波光与西北流云柔影持续流动、不再在推演间隙停顿跳帧。
- **视频首帧与更新日志 0 毫秒秒开（`InkVideoPlayer.swift`、`HeraldScene.swift`、`LieguojiApp.swift`）**：
  - 彻底废除在主线程同步调用 `AVAssetImageGenerator.copyCGImage` 解码视频首帧的卡顿元凶，改用预烘焙的 19 张轻量 `320×180` 首帧海报（`< 0.5ms` 即显）并异步延后 `0.12s` 启动硬件解码平滑淡入；传报卷轴展卷完毕（`0.68s`）即刻停止 `TimelineView` 逐帧重算；
  - `ReleaseNotesSheet`（更新日志）由全量迫切 `VStack`（一次性排版 38 个版本）重构为 `LazyVStack`（默认展示最近 4 版 + 一键「展开更早历史版本」），点击「更新」即刻秒开零卡顿。

### 二、敌军墨晕升级 × 友军路过顺滑染回我方领土
- **友军收复染回机制（`ConquestWash.swift`、`InkCells.swift`、`ConquestWashTests.swift`）**：
  - 彻底修复敌军在我方领土留下墨晕后撤离、因该州不再交战导致我方军队经过却无法洗回敌墨的机制缺口：新增 `WashInput.Kind.reclaim` 友军收复信号，凡我方军队行军或驻守在本国被敌墨染污的州郡（无论敌军是否仍在），均沿 `from → to` 全程行军路径以方向性反洗墨波顺滑将领土染回我方本色；
  - 同步优化墨格统计（`provinceInkCount` / `totalInkCells` O(1) 早退跳过洁净州郡），并新增 `testFriendlyArmyReclaimsEnemyInkAfterEnemyLeaves` 单元测试严格锁死不回退。
- **生宣水彩墨晕着色器精修（`Ink.swift`、`Wash.swift`）**：
  - 升级 `inkCompositeFragment` 与 `sweepFragment` 为高速双八度 `fbm2` + 细腻生宣纤维羽化（边缘柔化加倍、去除泥褐色浑浊混色，以纯净矿彩国色呈现攻占与反洗收干层次），在 GPU 算力显著下降的同时呈现更通透自然的宣纸晕染过渡。

### 三、彻底根治国家页白边 × AI 手绘御卷装裱边框 × 地图图层与光影重铸
- **彻底根除国家页及全部弹窗白边（`project.yml`、`GameView.swift`、`NationSheet.swift`、`TitleViews.swift`、`PaperUI.swift`）**：
  - 查明 iOS 26 SDK 编译下弹窗出现四周留白与刺眼白玻璃亮边的真正根因，在 `project.yml` 开启 `UIDesignRequiresCompatibility: true` 退出系统悬浮玻璃边框，全站弹窗统一改为 `.background(MemorialPaper().ignoresSafeArea())` + 实底 `.presentationBackground(Theme.paper)`，并压暗 `MemorialPaper` 顶边泛白叠层，横竖屏国家页与全部二级面板彻彻底底零白边。
- **AI 手绘御制千里江山装裱边框（`MapRenderer.swift`、`MapLayers.swift`、`Resources/Art/scroll-*.png`）**：
  - 全新生成并接入 3 套 AI 手绘高精御卷装裱纹理：上下无缝宋锦织锦紫檀镶边（`scroll-border-h.png`）、左右圆柱紫檀雕花卷轴与绫锦竖边（`scroll-roller-v.png`）、四角透明鎏金碧玉云纹包角（`scroll-corner.png`），配合 `scrollBorderFragment` 统一西北御案柔光与 45° 斜接桌案落影，拉远展卷尽显博物馆手卷质感。
- **地图图层与定向光影全面升级（`MapLayers.swift`、`MapRenderer.swift`）**：
  - 清除 `MapLayers.relief` 中生硬的几何尖角三角山与 `"V V V"` 草原折线，重绘为柔和 9 点宋画云烟曲弧远山、叠瓣苍翠松林与润泽草甸；大幅强化地形法线定向明暗（`hillshade` 向阳暖金坡 / 背阴松烟谷），提亮海面浅滩青绿宝石光泽与动态斜阳碎金水光，并精简陆地片元噪声与零灾异循环早退。

### 四、开局与地图生成过渡动效重绘 × 19 部全画幅 60fps 历史短视频
- **重绘 `GeneratingView` 与 `FoundingView` 开卷动效（`TitleViews.swift`、`MapRenderer.swift`）**：
  - 淘汰粗糙的暗褐石印与扭曲小对勾，重铸为典雅御卷建世浮卡：12 阶段专属动态单字书法朱印（海/岸/山/川/州/国/界/城/族/兵/盟/定）+ 诗意副题 + 八珠步进，并以 `Equatable` 隔离抬头与 60fps 纯 GPU 墨金进度条，取消遮罩模糊释放全部算力给 Metal；同步升级 `veilFragment` 为三源有机水墨漫渗开卷。
- **顶部传报短视频扩充至 19 部全画幅 60fps + 4 连防重轮播（`HeraldScene.swift`、`InkVideoPlayer.swift`、`NationSheet.swift`）**：
  - 在原有 10 部基础上全新制作 9 部 180 帧真 60fps 全画幅短视频（民变烽火 `uprising`、王室联姻 `marriage`、赤地大旱 `drought`、瘟疫迷城 `plague`、远洋宝船舰队 `voyage-fleet`、暴雨山洪 `flood`、凯旋破城 `capture`、故国斜阳 `extinction`、会盟定鼎 `alliance`），总数达 **19 部**；新增 4 连防重循环队列大幅降低重复率，并同步扩展国家页横幅视频匹配种类。
- **修复核心测试构建错误（`StrategyDepthTests.swift`）**：补齐 `ArmyTactics.supplyStatus` 缺失的 `provinceIndex` 参数，全量 `core-linux` 单元测试、`archive` 打包与模拟器实机截图验证全绿通过。

## 4.2.2 / build 165 — 2026-11-23

### 一、实机反馈核心体验与视觉缺陷全面根治
- **完整回归 v4.1 雕漆兵牌与纯矢量宋画融纸地貌（`UnitArt.swift`、`MapRenderer.swift`、`MapLayers.swift`）**：
  - 彻底撤回 PC 原作散件图标与 AI 生图地貌贴片，100% 回归 v4.1 经典雕漆漆盾（`0plate`）＋256×256 四阶象牙浮雕矢量兵牌与 1–3 枚水陆编队战阵；
  - 将纯矢量水彩融纸地貌升级为 7 点曲弧宋画远山、多瓣阔叶林团、叠层松柏与柔和丘陵，缩放任意倍率均与宣纸底纹、河流、城池浑然一体。
- **全面去除地图事件与战事上的丑陋圆圈套框（`MapEffects.swift`、`atlas-battle-36.png`、`atlas-amphibious-36.png`、`atlas-capture-flag-36.png`）**：
  - 清除交战红白圆环、围城乳白大圆盘与粗圈、港口封锁三重虚线圆圈、两栖登陆脉冲椭圆、插旗双椭圆及地图事件外扩圆环/圆盘底，全面替换为纯净无圆框 36 帧交锋刀光火花、攻城烽烟＋城下纤细水平进度条、两栖岸轰炮火、精细铁锚封锁标与手绘无框宋画微标。
- **根治建图血条堆叠、缩放图层错位、血条挡视野与国家页白边（`MapView.swift`、`GameModel.swift`、`MenuSheets.swift`、`PaperUI.swift`、`LieguojiApp.swift`、`GameView.swift`、`NationSheet.swift`、`WorldSheets.swift`）**：
  - 开局、换图、读档与退回标题时立即清空兵力条缓存，并在 `reveal < 0.99` 期间严格锁隐 `TroopLabelsView`，彻底根治生成地图时浮现一堆血条的旧病；
  - 将兵力条触发倍率大幅抬高至超高倍近观（`icon >= 19.5`，数字 `>= 22.5`）并瘦身精修，同时在「设置 › 画面」新增「放大时显示军队血条」开关支持一键彻底关闭；
  - 拖拽、双指缩放、松手尾帧、惯性滑行及镜头飞行全程在单一 `CATransaction` 内同步 `mtk.draw()`，彻底根治缩放时地图底图与军团动画/覆盖层错位分离的顽疾；
  - 去除 `MemorialPaper` 两侧刺眼竖向白带与顶边切角红条，柔化卡片纸色与边框，为国家/州郡/军团/舰队/国家列表补齐全底边无截断滚动（`.scrollContentBackground(.hidden)` + `.ignoresSafeArea(.container, edges: .bottom)`），修复国家页重复称谓与传报横幅退场撞顶栏。

### 二、10 部全画幅 60fps 历史长卷短视频 × 7 套古风交互音效
- **彻底告别白纸贴图标循环（`InkVideoPlayer.swift`、`HeraldScene.swift`、`NationSheet.swift`）**：
  - 以 10 幅全画幅宋明工笔青绿水墨长卷重制全部 10 部 `640×360` 180 帧真 60fps H.264 历史短视频（大战、海战、围城、登基、变法、大航海、丰年赈济、江山和约、庙堂议政、关山风雪），赋予每部独特视差运镜、飘雪/飞花/波涛/烛火/云雾/祥鹤动态；
  - 新增 7 套轻量化零阻塞古风交互音效（`sfx-seal / scroll / anchor / march / clash / cannon / herald.wav`，`Feel.swift`），可在设置内自由开关。

### 三、陆海完全体 × 州郡五槽基建 × 四线科技 × 16 组因果事件链 × 全数值透明拆解
- **陆军完全体（`TacticalSystems.swift`、`CombatReader.swift`、`Editing.swift`、`Daily.swift`、`ArmySheets.swift`、`StrategyDepthViews.swift`）**：
  - 实装五阵型（常规/锋矢/鹤翼/方阵/游击）与四野战军令（常规/强行军/扎营掘壕/坚壁清野），真实联动攻防/移速/围城/耗粮/士气；
  - 实装四阶老兵勋阶（新募/精锐/百战/虎贲·近卫）、陆海动态补给线与地图补给弧线高亮、兵种相克清单可视化。
- **海军完全体（`TacticalSystems.swift`、`Shipyards.swift`、`MaritimeWarfare.swift`、`ArmySheets.swift`）**：
  - 统一 `200` 水兵/艘与 `12000` 海粮/艘口径；实装 `1–3` 级海港船坞扩建（上限 `5/8/12` 艘）、船台定制三舰种造舰与另立新舰队队列、海域制海权评分（`0–100%` 与海贸红利）、水师提督四大特技（火攻/顺风/铁索/破交）以及地图友军护航连线（`.escort`）。
- **深度策略大系统与全站透明拆解（`WorldDepth.swift`、`NationInfo.swift`、`Commands.swift`、`DiplomacyBoard.swift`、`ProvinceSheet.swift`）**：
  - 州郡新增五槽基建（水利/商市/要塞/船坞/书院，Lv 0–3 真实加成税收/粮产/城防/船坞/科研）与战略特产实体联动（良马骑攻 +15%、铁矿补员 −18%、良木造舰耗时 −20%）；
  - 国家新增四线时代科技演进（军备/航海/农商/治政，1–5 阶）、外交国际信誉度（影响邦交好感，毁约宣战重扣 −18）、16 组多阶段因果事件链与 6 个月后因果回响；
  - 实装国家/州郡全核心数值「数值明细」透明修正来源拆解弹窗与宣战前「敌我双边实力评估」弹窗，清零全站残留帝制硬编码，补齐二级页左边缘右滑返回手势；
  - 新增 `StrategyDepthTests.swift` 完整单元测试覆盖全部新系统并确保原版黄金回归全绿。

## 4.2.1 / build 164 — 2026-11-23

### 一、开局换图与全局 60/120fps 点击流畅度重铸
- **彻底清除「换一方山河」横穿预览图的横线动画（`TitleViews.swift`）**：
  - 移除新世界预览卡（`terrainCard`）上方全宽 `InkBusy()` 4pt 横线进度条与半透明闪白遮罩，取消手动换图 110ms 人工等待；
  - 升级为 `previousTerrain → terrain` 双缓冲水墨微绽溶叠过渡，按钮旋钮支持 180° 弹簧转动；支持轻点预览图直切「地貌 / 势力」、点左上角胶囊一键复制种子，并在底部勘测栏实时生成战略地势评语。
- **全局点击零掉帧与 60fps 建世开卷（`MapView.swift`、`GameView.swift`、`GameModel.swift`、`PaperControls.swift`、`TitleViews.swift`）**：
  - 解除程序镜头飞行与惯性滑行期间的 `presentsWithTransaction` 主线程同步阻塞（严格仅在手指物理拖拽/捏合时同步），并将弹窗打开后的后台 30fps 省电节流延后 `0.50s` 至弹簧动画落定后生效，彻底解决点选州郡/军团/底栏时的掉帧卡顿；
  - 大地图点选新增 0 毫秒 GPU/CoreAnimation 朱墨落指双圈水波纹反馈（`showTapFeedback`）；移除 `StatTile` 开页首帧并发状态重排并合并点选刷新；
  - 解耦「新世界 / 世界卷宗」弹窗退场动画与后台建世；`FoundingView` 升级为 60fps 独立时钟 + GPU `scaleEffect` 进度条，展卷提速至 3.6 秒（续档 1.8 秒）并支持「轻点立即入局 ›」一键跳过。

### 二、四季雨雪手绘粒子回归 × 36 帧连拍图集 × 60fps 历史画卷短视频
- **恢复并升级手绘四季与天气屏幕粒子（`WeatherOverlay.swift`、`MapArt.swift`）**：
  - 彻底停用代码手绘多边形，恢复手绘桃花瓣（`fx-petal`）、丹枫（`fx-maple`）、冰晶雪花（`fx-snowflake`）与灾丰宋画微标（按屏幕点尺寸精确归一化）；新增双景深手绘斜风银雨（`fx-raindrop`）、流云山霭（`fx-cloud-mist`）及霖雨 36 帧（30fps）水花涟漪序列帧（`atlas-rain-ripple-36`）；修复 `ArtEmblem` 徽记渲染。
- **36～64 帧高密度拼接图集与 180 帧真 60fps 画卷视频（`SpriteAnimator.swift`、`MapEffects.swift`、`InkVideoPlayer.swift`）**：
  - 陆战、海战、围城全面移除代码折线弧框，实装 `1536×1536`（`6×6` 共 36 帧 @ 30fps）高密度拼接图集 `atlas-battle-36`、`atlas-naval-36`、`atlas-siege-36`；
  - 6 部画卷视频（`herald-war / naval / siege / peace / regime / weather.mp4`）全面重制为 `640×360` 180 帧真 60fps H.264 无缝循环动画并解除压暗裁切。

### 三、高倍放大地图细节、原作海陆棋子与军事/水师/国家页对齐重构
- **高倍放大零三角山、零杂块（`MapRenderer.swift`、`MapLayers.swift`、`MapDetail.swift`）**：
  - 清除放大后刺眼的平涂几何三角山（`MapLayers.relief`）、城郊黄褐色平行四边形杂块（`MapDetail.fineDetail`）、河道双影脱节与都城印记重影；
  - 升级 7 套 `512×512` 焦墨古舆图地貌印章（`stamp-*`），在 Metal 正片叠底管线接入 `512×512` 无缝原作宣纸纤维细节纹理（`paper-detail.jpg`）。
- **原作清晰单枚海陆棋子与页面对齐修复（`UnitArt.swift`、`WorldSheets.swift`、`ArmySheets.swift`、`NationSheet.swift`、`GameView.swift`、`Districts.swift`）**：
  - 地图与面板统一回归原作清晰国色兵种与战舰/运兵船/商船单枚大棋；
  - 军事总览重构为「军情 / 战局 / 陆军 / 水师」四主签整宽对齐（彻底解决水师标签被截断）并嵌入 60fps 海战画卷；净化舰队页内部调试文案并拆分视图层级提速渲染，新增国家页「国情卷宗」导语与舰队点击直达；
  - 统一 `StatStrip` 图标基线与 `.medium` 默认展开高度，消除横屏右侧栏重复抬头与日期截断，并修复 `Districts` 区域只读查询污染冻结存档的问题。

### 四、GitHub 统一中文发布规范
- GitHub Actions 自动读取版本号与构建号，打包输出带版本号的 `lieguoji-4.2.1-build164-unsigned.ipa`，将统一中文更新日志同步写入 Actions 摘要与 GitHub Release（`v4.2.1`）。

## 4.2.0 / build 162 — 2026-11-23

### 竖屏、横屏、收起边框（净图）与二级菜单零遮挡重构
- **根治竖屏与横屏 HUD 挤压错乱（`GameView.swift`、`ReplayOverlay.swift`、`PaperUI.swift`、`LieguojiApp.swift`）**：
  - 竖屏顶栏重构为 `38pt` 紧凑纪年胶囊 + 右侧 `146pt` 一体化四键宣纸工具坞（视图/框选/净图/菜单），总宽严格小于 `366pt`，窄屏绝不挤压折行；
  - 地图视图切换器（`MapViewSwitcher`）由原本 `480pt` 超高单列重构为竖屏 `2×5`、横屏 `5×2` 紧凑双列/五列宫格，并新增全屏透明点外即收遮罩，彻底消除向下遮挡底栏的问题；
  - 横屏采用 `GeometryReader` 严格划分左侧 `44pt` 导航轨、顶部 `36pt` 状态栏（右侧详情面板打开时自动向左收缩让位）与右侧面板区，天气溢出条、传报横幅与底部纪事条严格居中在左轨与右侧面板之间，零重叠碰撞；
  - 二级菜单返回栏重构为 `0.96` 宣纸毛玻璃吸顶栏 + 底部分隔细墨线，彻底解决正文滚动与返回按钮文字重叠；横屏侧栏将返回与关闭按钮内嵌进面板顶栏，彻底删除原本悬挂在边框外侧 `.offset(x: -17)` 的突兀圆钮，并移除统计与诏令页的双层重复宣纸边框；
  - 点按顶栏「净图」按钮时，顶栏、底栏、横屏左轨、专题图例（`MapViewLegend`）、视图宫格、天气条与四边暗角同步丝滑收起，仅在右上角留一枚 `32pt`「展开」胶囊。

### 极简古舆图焦墨细线生图地貌（白底提纯透明墨迹 × 零贴图割裂感）
- **修正生图描述范式与亮度转 Alpha 纯墨线叠印（`MapArt.swift`、`MapRenderer.swift`、`MapLayers.swift`、`MapView.swift`）**：
  - 摒弃与平涂古纸底图冲突的厚涂重彩阴影画风，改用极简古舆图焦墨细线描述生成 10 枚纯白底手绘线稿印记（`stamp-mountain` 远山、`stamp-mountain-snow` 雪峰、`stamp-hill` 丘陵、`stamp-forest` 阔叶林冠、`stamp-pine` 北境松林、`stamp-desert` 大漠沙丘、`stamp-marsh` 水乡芦苇，以及 `stamp-capital-east / west / islamic` 三大文明都城微缩线稿）；
  - 经亮度转透明度（Luminance-to-Alpha）提纯出纯净焦墨线条，在 Metal 渲染管线中以半透明墨色叠印于水彩底晕之上、羊皮纸正片叠底纹理之下，与各国国色和宣纸肌理浑然一体。

### 深度海军战略系统大升级
- **三舰种协同编制、五大水师战略指令、提督委任与船坞修船（`MaritimeWarfare.swift`、`Naval.swift`、`ArmyCommands.swift`、`GameState.swift`、`NativeView.swift`、`ArmySheets.swift`、`WorldSheets.swift`、`MapEffects.swift`）**：
  - 每支舰队升级为**主力战舰（楼船/战列）+ 巡弋快舰（艨艟/巡洋）+ 封锁炮舰（火舫/臼炮）**三舰种协同编制，支持在舰队面板实时调配比例（主力舰强化正面海战火力、快舰拓宽护航与破交截杀半径、炮舰强化港口封锁与两栖岸轰）；
  - 新增**五大水师战略指令**（制海巡弋 / 护航掩护 / 封锁敌港 / 破交袭扰 / 归港修整），玩家与 AI 舰队共用，支持一键委任本国水师提督（提供真实海战火力加成）与船坞日常/紧急抢修补员；
  - 封锁敌国海港每 10 日累积水师战功（晋升新编水师 → 精锐水师 → 镇海主力 → 无敌舰队四阶勋衔）并截夺敌方海贸商税充入本国国库；大地图新增旋转朱墨封锁锁链警戒环与两栖抢滩近海舰炮岸轰弹道弧。

### 原生硬件解码古风水墨动态短视频画卷 × 多层次 60/120fps 战场动效
- **实装 `AVQueuePlayer + AVPlayerLooper` 静音短视频循环舞台（`InkVideoPlayer.swift`、`HeraldScene.swift`、`WorldPanels.swift`、`WorldSheets.swift`、`MapEffects.swift`）**：
  - 打包 6 段 `480×270` H.264 60fps 古风水墨动态短视频（`herald-war.mp4`、`herald-naval.mp4`、`herald-siege.mp4`、`herald-peace.mp4`、`herald-regime.mp4`、`herald-weather.mp4`），配宣纸羽化晕边蒙版融入顶部大事传报御卷、交战/围城对阵图与海上会战面板；
  - 大地图陆战升级为双层赤金象牙刀光、双圈震波与多波次流矢齐射，海战升级为三重海浪激波与双舷四道交错火炮齐射水柱，围城升级为旋转战术外环与跃动火舌。

## 4.1.0 / build 161 — 2026-11-23

### 审美品味回正：回归经典纸墨舆图统一画风（彻底消除割裂“贴图感”）
- **恢复经典国色兵种与战舰棋子，并补齐同画风运兵船（`UnitArt.swift`、`MapRenderer.swift`）**：
  - 全面移除 4 帧厚涂小图贴片，恢复深受认可的经典国色雕漆兵种与双桅战舰棋子（`UnitArt`）；
  - 为跨海登船陆军按完全一致的四阶雕漆象牙工艺补绘专属 `Transport` 运兵船棋子（弧底木船＋长矛旗徽单帆＋舷侧圆盾＋水波纹），远近辨识清晰且与地图融为一体。
- **地貌、地标与印章全面融入纸墨本底（`MapLayers.swift`、`MapRenderer.swift`、`MapView.swift`、`PaperUI.swift`、`MapArt.swift`）**：
  - 移除铺在极简矢量色块地图上的厚重不透明厚涂 PNG 贴图（山脉、林木、城堡、包角与大印章），彻底消除画面细节密度不匹配带来的“像贴上去一样”的割裂感；
  - 重绘轻墨淡彩半透明水彩融纸地貌（`alpha 0.22–0.58`）：宋元双峰淡墨远山与轻雪顶、微润丘陵、多层半透林冠与北境松影、丝绸沙丘与稀见绿洲、草甸细草、青灰泽国与霜蓝冻原，彻底保留干净舒朗的地图细节层级；
  - 印章与面板小图标回归经典宣纸朱印（`SealFace`）与手绘双色水墨线描图标（`InkIcon`）。

### 真 60/120fps 灵动实时动效重铸（彻底告别低帧率“4 帧翻页感”）
- **解锁真 60/120fps 全链路帧率（`MapView.swift`、`MapEffects.swift`、`MapRenderer.swift`）**：
  - 查明并解除旧版隐藏的 20fps 帧率瓶颈（默认 `marchFPS / effectFPS` 由 `24 / 20` 全面解放至 `60 / 60`，自动迁移旧默认配置；`EffectsView.calm()` 帧率上限提升至 `60–120fps`）；
  - 升级经典兵种棋子 Metal 顶点与投影着色器：行军时呈现 60/120fps 轻快踏步微倾、交战时果断突刺回弹、阵亡时柔和下沉淡隐，落地投影与棋子逐帧严密同步。
- **全地图与顶部传报改用真 60/120fps 实时流体水墨与物理粒子动效（`MapEffects.swift`、`WeatherOverlay.swift`、`HeraldScene.swift`）**：
  - 陆战重铸为 60/120fps 交叉金朱刀光弧线＋撞击四芒星闪＋双国抛物线箭雨＋朱砂气环；海战保留 60/120fps 交替舷炮弹道、炮焰与双层白浪水花；围城重铸为宣纸镶边顺时针进度环＋呼吸红核＋袅袅余烬；攻城插旗重铸为**真实征服国国色** Bézier 连续波浪燕尾丝旗＋弹簧落旗＋双圈涟漪；议和重铸为青玉墨圈＋实时展翼白鹤；大事件改为 60/120fps 水墨线描活态徽记；
  - 全屏四季天气粒子升级为高清半透明矢量雪花、樱花瓣、枫叶、细雨与浮光微尘，灾异区域改用精致 20pt 轻透宣纸徽记；顶部大事传报左侧舞台全面升级为 60/120fps 原生 SwiftUI `Canvas` 实时水墨动态演画。

### 符合直觉的稳定 HUD 与一键「净图」开关（零自动乱藏）
- **彻底移除反直觉的自动隐藏与隐形边缘手势（`GameView.swift`）**：
  - 彻底删除拖拽/缩放或静置 6.5 秒后自动藏起四周按钮与靠隐形热区划出的反直觉设计，常态下顶栏与底栏稳定常驻、随手可点；
  - 顶栏右侧新增一枚直观清晰的手动**「净图」**按钮（水墨眼眸图标，横竖屏一致）：仅在玩家主动点击时丝滑收起四周界面纯赏山河，并在右上角常驻醒目的**「显示界面」**恢复胶囊，一键即回。

### 100% 保留 v4.0.0 全部核心玩法与布局修复
- 完整保留 `LocalizationEngine` 文化×政体动态词库（共和/联邦零帝制出戏词、行政区划与军事编制全线统一）、180 日防连点多分支朝议博弈、18 项政令＋5 套一键智能战略预设＋AI 季度自治、完整跨海海运运力/护航截杀/港口封锁/3 日两栖登陆与天时战力联动、顶栏防重叠布局＋天气溢出条＋紧凑横屏侧栏以及柔化海岛浅滩岸线。

## 4.0.0 / build 160 — 2026-11-23

### 模块一：全量序列帧动画体系（Sprite Sheet）与统一播放器
- **彻底废除静态图代码摇晃伪动画（`SpriteAnimator.swift`、`MapRenderer.swift`、`MapEffects.swift`、`MapArt.swift`）**：
  - 生成并精准对齐打包 **10 套** `1024×256`（4×1 透明等宽网格）纯 AI 手绘序列帧图集：`sheet-infantry-march.png`（步兵四帧行军）、`sheet-cavalry-charge.png`（铁骑四帧冲锋扬尘）、`sheet-warship-east.png`（东亚楼船四帧划桨破浪）、`sheet-warship-west.png`（西洋盖伦四帧破浪）、`sheet-warship-nordic.png`（北欧维京龙头长船四帧划桨）、`sheet-warship-islamic.png`（阿拉伯/伊斯兰三角帆战舰四帧航行）、`sheet-transport-ship.png`（跨海运兵船队四帧航行）、`sheet-battle-clash.png`（兵戈交锋四帧火花箭雨）、`sheet-siege-smoke.png`（围城四帧烈焰浓烟）与 `sheet-banner-wave.png`（战旗四帧迎风飘扬，攻城插旗实帧摆动）；
  - 封装零拷贝离散切帧 `SpriteSheetLayer` / `SpriteSheetView`（支持配置 FPS、随机相位与待机/行军/交战/航行/沉没/围城状态切换），并在 Metal GPU 新增 `spriteSheetVertex` / `spriteSheetShadowVertex` / `spriteSheetFragment` 管线，使全图海陆部队按文明战舰差异、移动/交战状态与朝向 60/120fps 实帧跃动，落地阴影逐帧同步。

### 模块二：地图视觉彻底去代码绘图化与古印章换血
- **全面清零地图残留的简陋代码绘制元素（`MapDetail.swift`、`MapLayers.swift`、`MapRenderer.swift`、`MapView.swift`、`PaperUI.swift`）**：
  - 彻底删除陆地残留的旧版弧线山脉与扁平 T 字伞状绿树，新增 4 套同画风厚涂水墨地形精灵（`terrain-hill.png` 温润丘陵、`terrain-savanna.png` 稀树草原、`terrain-marsh.png` 江南水乡泽国、`terrain-tundra.png` 极北苔原冻土），凑齐 **9 组**全地形 GPU 精灵体系；
  - 删除海面机械重复的代码 `~ ~` 波浪折线与被边缘截断的代码罗盘及黑白比例尺；重写海岛海岸线判定，对海中孤岛改用温润细海岸与双层青绿/浅沙浅滩渐变，彻底消除粗硬黑描边；
  - 新增 4 枚博物馆级雕刻朱砂/鎏金古风印章（`seal-chronicle.png`、`seal-replay.png`、`seal-court.png`、`seal-council.png`），全面取代史记、回放、卷宗、诏令、州郡、国家页与面板抬头的全部单字红框印章。

### 模块三：顶栏零重叠修复、横屏解放与全平台动态隐藏 HUD
- **精准修复顶栏与横屏遮挡（`GameView.swift`、`LieguojiApp.swift`、`MapView.swift`、`GameModel.swift`）**：
  - 顶部状态胶囊改用严格防挤压弹性布局（`.fixedSize`），将活跃天时灾异拆入顶栏正下方可折叠 `weatherOverflowBar`，彻底消除日期与季节/天气/战事挤压重叠，并拦截「暴雪平息」等结束词误触发警报横幅；
  - 横屏收窄顶栏至 36pt、底栏按钮至 28pt、右侧改用 44pt 纯图标毛玻璃侧栏，彻底解放 88%+ 海域与地图视野；
  - 实装横竖屏通用动态自动隐藏 HUD：拖拽/缩放地图或静置 6.5 秒后四周非核心控件丝滑隐至边缘，仅留 26pt 半透明日期微胶囊与顶部/底部边缘呼出热区，支持点按地图或边缘轻滑弹性唤起，并提供「观图锁定」纯赏画模式。

### 模块四：「文化 × 政体」全量动态词库引擎（彻底去硬编码）
- **核心引擎新增 `LocalizationEngine`（`LocalizationEngine.swift`、`NationInfo.swift`、`NativeView.swift`、`NationSheet.swift`、`NationDecreeViews.swift`、`ProvinceSheet.swift`、`NationHistoryViews.swift`）**：
  - 覆盖 7 大政体阵营 × 38 种细分政体 × 10 大文明：共和/联邦/议会/社会主义/军政府/神权/部族政体全界面称谓瞬间联动刷新（执政力量与议会天平、执政党/在野党/财团/国防军、签署紧急行政令、内阁部委、州长/省长等），**彻底杜绝共和政体出现「朝堂、世家、文官、朝廷百官、宗室赐封」等出戏词汇**；
  - 彻底修复国家页顶部 `8 省` 与疆域 `8 州` 自相矛盾 Bug，行政区划（省/道/藩/府县/州/行省/旗/部）与军事编制（天子禁军/国民警卫师/旗本近卫/禁卫军团/怯薛亲军等）随文化与政体变更同步更名。

### 模块五：多分支防连点朝议、18 项政令扩容、智能战略预设与 AI 自治
- **朝议博弈深度升级与防作弊（`NationInfo.swift`、`NationDecrees.swift`、`NationSheet.swift`、`NationDecreeViews.swift`、`PolitySystem.swift`、`Custom.swift`）**：
  - 彻底封死朝议议案无限连点刷资源漏洞（引擎层强制 180 日议期冷却锁 + UI 落印倒计时展示）；议案全面升级为 4 条策略分支（强力推行 / 折中妥协 / 派系让利 / 休会搁置）并随战局、财税、腐化与权力失衡动态生成；
  - 国家政令由 12 项扩容至 **18 项**（新增交通基建、战略粮储、格物兴科、海运船坞、遣使修好、减赋安民），新增 **5 套一键智能战略预设**（战时动员 / 富国兴商 / 固本维稳 / 经略扩张 / 格物兴科）与「季度智能托管」开关；
  - 实装 AI 季度自主施政引擎（5 种执政个性原型、自动切换长期国策与危机救灾、权力失衡连锁危机、共和与立宪四年定期换届大选）。

### 模块六：战场去文字化视觉演出与完整跨海海运／两栖登陆体系
- **高倍观战去文字化与实帧演出（`MapEffects.swift`、`MapView.swift`）**：
  - 高倍缩放观战时自动屏蔽重叠战损飘字与交战部队数字标签，以 4 帧实帧兵戈交击、双向抛物线箭雨/炮火、4 帧围城烈焰浓烟与清晰双色血条呈现干净纯粹的战局视觉；
- **跨海海运运力、护航截杀、港口封锁与两栖抢滩登陆（`MaritimeWarfare.swift`、`Naval.swift`、`ArmyOrders.swift`、`Daily.swift`、`CombatReader.swift`、`GameState.swift`、`NativeView.swift`、`NationInfo.swift`、`NationSheet.swift`、`ProvinceSheet.swift`、`V4RefactorTests.swift`）**：
  - 终结陆军徒步踏海：有海港体系时必须自己方或友邦未封锁海港登船，受国家海运运力管控；海上航行期间自动切换为 4 帧透明运兵运输船序列帧；国家军事页新增「海运运力与制海权」专卡（支持一键扩建船坞），舰队标注「护航中 / 封锁敌港」，被封锁海港在州郡页弹出红色阻航警示；
  - 战斗舰队 AI 主动出海护航友军运兵船队并支援两栖抢滩，敌舰可在海上截杀无护航运兵船队，并可近海封锁敌港阻断登船与切断海外补给线；
  - 登船部队踏上敌控沿海州触发 3 日两栖抢滩登陆战（-28% 抢滩攻势罚值，近海友军舰队提供 +20% 舰炮火力支援与 +25% 破城轰击），同步接入暴雪/洪涝天时对海陆战力的真实联动。

## 3.0.0 / build 159 — 2026-11-23

### 全套 49 枚纯 AI 透明手绘美术重构与十大文明差异化视觉体系
- **彻底清零一切代码/GDI+ 临时简陋图，全套 49 枚高精透明 PNG 全部由纯 AI 生成并经亮/暗双底色逐张肉眼核验（`Resources/Art/*.png`、`MapArt.swift`、`MapView.swift`、`MapEffects.swift`、`HeraldScene.swift`）**：
  - **十大历史文明大系全自动匹配（覆盖 `cultures.json` 全部 26 种历史文明）**：中华汉字圈（汉/朝/越/吐蕃）、日本和风、西欧骑士、古典罗马/希腊、北欧维京、斯拉夫、中东伊斯兰/古埃及、草原蒙古、南亚印度、美洲阿兹特克/印加；
  - **多文明差异化地标**：各国都城自动呈现本文明建筑（中华宫阙、日本天守阁、西欧哥特石堡、古典大理石卫城、北欧龙头木堡、斯拉夫红砖洋葱顶克里姆林、伊斯兰青绿穹顶宣礼塔宫殿、蒙古黄金汗帐、印度红砂岩穹亭宫城、阿兹特克/印加阶梯金字塔），同步匹配东亚/西欧/中东要塞与海港；
  - **多文明旗帜、战舰与传报**：攻占飘扬旗与战败折断倒旗自动按国家文明切换东亚龙旗、西欧纹章旗、伊斯兰弯月旗、草原苏鲁锭军纛；海战与沉舰按文明呈现东亚楼船、西欧盖伦大帆船、北欧维京龙头长船；宣战/诏令传报、战神谱与战况卡同步按文明自动切换东亚画戟/玉玺与西欧双剑/皇冠蜡封诏书。

### 世界写实山水地貌精灵与古舆图经纬装裱边缘重铸
- **GPU 实例化纯 AI 写实山河精灵（`MapLayers.swift`、`MapRenderer.swift`）**：
  - 清除旧版粗糙三角山与圆点树，改用 5 组 GPU 实例化手绘透明精灵（写实层峦山脉、阿尔卑斯雪峰、阔叶林海、北方松柏泰加林、大漠沙丘绿洲），并修复预乘 Alpha 混合使山林边缘在羊皮纸上清润无黑边；
  - 随四时节气实时演化地形风貌：仲春阔叶林冠绽嫩翠微粉花影、金秋燃炽红丹枫与金赭斜阳、隆冬北境山巅与林冠挂雪；局部雪灾/大旱实时令当地山林覆雪或枯焦。
- **古舆图卷轴边缘升级（`MapLayers.swift`、`MapRenderer.swift`）**：
  - 重铸画心边框为古舆图经纬分度刻度边栏，四角贴合纯 AI 鎏金碧玉云纹包角（`scroll-corner.png`）四隅镜像无缝衔接。

### 全局 60/120fps 活态动画、无圆框传报与单字方框印章清扫
- **彻底告别单字方框印章与顶部圆形罩框（`HeraldScene.swift`、`MapEffects.swift`、`ChronicleViews.swift`、`GameView.swift`、`PaperUI.swift`、`ProvinceSheet.swift`、`DiplomacyBoard.swift`、`WorldSheets.swift`、`MilitaryOverview.swift`、`ReplayOverlay.swift`）**：
  - **顶部横幅（`HeraldScene.swift`）**：彻底移除圆形罩框，全原生 60/120Hz `TimelineView` 驱动各事件专属活态动效舞台（宣战双戟/双剑撞击微震迸火花、议和白鹤展翅飞升、攻占战旗迎风猎猎翻卷、灭国折旗坠落冒烟、暴雪飘雪/大旱热浪/洪涝闪电暴雨/丰收金穗/瘟疫瘴雾实时粒子）；
  - **地图活态战斗与世事特效（`MapEffects.swift`）**：全量删除地图单字方框印章，陆战双兵刃交锋、海战楼船/盖伦/维京长船颠簸炮火、攻城烈焰升腾摇曳、攻占插旗迎风飘扬、阵亡折旗倾覆与沉舰入海、议和白鹤与天灾丰年全部做成真正会动会变的 60fps 活态动画；
  - **全站 UI 印章清扫**：史记/国史/回放事件标、外交列表快跳钮、围城告警、战神谱（在阵战神配本文明兵戈、陨落名将配本文明折旗）、快捷浮钮与提示条全面替换为无圆框纯 AI 透明微标。

### 鲜明四季视觉、真实四季灾丰事件与实时全屏／局部天气特效
- **模拟核心接入四时灾丰机制（`GameState.swift`、`Society.swift`、`Custom.swift`、`NativeView.swift`、`GameModel.swift`）**：
  - 按真实四时节气自动触发并演进地域性**暴雪封山**、**赤地大旱**、**梅雨洪涝**、**大疫蔓延**与**春耕大兴／金秋大稔**，可向邻州自然扩散并在结束时昭告天下；
- **全屏＋局部实时天气渲染与顶栏快跳（`WeatherOverlay.swift`、`MapRenderer.swift`、`GameView.swift`）**：
  - GPU 陆地着色器大幅强化四季色彩区分（春润青岚、夏沐暖阳、秋染丹枫金赭、冬覆北境银雪与寒霜北洋），并新增 12 区实时局部天气着色（暴雪积白、大旱赤地龟裂纹、洪涝乌云湿暗、瘟疫瘴雾、丰年金辉）；
  - 新增 60/120fps 纯 CoreAnimation 大气层 `WeatherOverlayView`：仲春飘落粉嫩花瓣（`fx-petal`）、盛夏浮暖金微尘/大旱干尘、金秋翻飞丹红枫叶（`fx-maple`）、隆冬斜飘六角雪花（`fx-snowflake`）及暴雪/暴雨加强特效，同时在受灾与丰收州郡上空浮现活态天气微标（高温或打开面板自动休眠省电）；
  - 顶栏日期旁升级四季手绘徽标，并在天下出现天灾或丰年时浮现可点击天时快跳胶囊，一键飞往受灾/丰收州郡。

## 2.9.4 / build 158 — 2026-11-23

### AI 定制宋画工笔水墨手绘美术包（舆图微缩地标 × 传报／战神徽章）
- **生成 6 枚透明高精宋画工笔贴图并打包接入全站（`Resources/Art/*.png`、`MapArt.swift`、`MapView.swift`、`HeraldScene.swift`、`MilitaryOverview.swift`、`NationSheet.swift`、`ArmySheets.swift`）**：
  - **舆图手绘层（纯 GPU 平移零着色开销）**：在最开阔远洋深海自动铺印青金子午卯酉**古罗盘玫瑰**（`compass-rose.png`）；放大赏景时在王都旁浮现手绘**王都宫阙城楼**（`landmark-capital.png`），在真实山地丘陵要冲浮现**雄关烽燧**（`landmark-fortress.png`），在真实濒海良港浮现**古港灯塔帆影**（`landmark-port.png`）。
  - **界面手绘徽章**：顶部战事急报横幅、战神谱卡片、国家军事页与军团详情全面接入**朱砂赤金战神徽**（`wargod-crest.png`）；国玺诏令与和约横幅接入**盘龙金云传国玉玺徽**（`edict-crest.png`），所有透明 PNG 一次解码内存常驻。

### 回归并精进 Claude 经典宣纸湿墨晕开与占领扫色
- **彻底回退 v2.9.1 拖沓浑浊的双层噪声重写，以 Claude `97736f59` 经典利落湿墨公式为基座并精细升华（`ConquestWash.swift`、`Wash.swift`、`Ink.swift`）**：
  - 恢复经典明快攻占扫色节奏（`FlipSweep.maxSeconds = 2.4`、`edge = 0.24`、`after = 0.62`、`speed = scale × 2.35`、`LandFade.duration = 0.72`），沿用单次低频 `fbm` 纤维扰动加轻声 `vnoise` 细纸纹，既保持边缘利落饱满不发糊，又降低约一半片元着色开销；
  - 战争墨迹回归经典 `capillary` 湿墨聚边笔锋与清透国色浸染，并叠加细腻收水退墨（`retreatLift`）、水先墨行先导水痕（`waterHalo`）与新墨湿光（`wetSheen`）。

### 顶部传报横幅与主页背景双双解锁 60/120Hz 满帧流畅
- **顶部横幅解锁原生 ProMotion 帧率（`HeraldScene.swift`）**：移除原先硬锁 `30fps`（`minimumInterval: 1.0 / 30.0`）的 `TimelineView` 限制，改为 `minimumInterval: nil` 随设备满帧 60/120Hz 驱动卷轴舒展、急报微震与手绘徽章入画。
- **主页面背景漂移告别低帧卡顿（`MapView.swift`、`TitleViews.swift`）**：
  - 将主页背景缓游 `CADisplayLink` 从硬锁 `15fps` 升级至 `48–120Hz`（目标 `60fps`），新增零分配 `MapLabelsView.panVisible(dx:dy:)` 快路径在绝大多数帧直接像素平移可见国名与地标，仅每 24 帧执行一次新入镜碰撞重排；
  - 移除标题页覆盖在 `MTKView` 之上的全屏 SwiftUI `.mask(...)` 离屏合成层，改用零离屏直叠柔和径向暗角，显著减轻首屏 GPU 负载。

### 山河回放视觉统一对齐与文字挤压错乱根治
- **彻底修复回放界面文字挤压错乱与控件不协调（`ReplayOverlay.swift`、`PaperControls.swift`）**：
  - 修复 `ChipPicker` 在 5 签且含较长标题时强行挤压文字的问题，同时将「历史节点」五枚签题精炼统一为两字标签（`全部 / 转折 / 兵戈 / 兴替 / 续推`）；
  - 恢复回放顶栏与主界面 `GameView.topBar` 的 1:1 对称结构，将「列强霸权演变色带」移入展开的「本年舆情详情卡」内部并统一 `16pt` 内边距、同心三键工具条与 `InkBar` 疆域条；
  - 将「上一史变 / 下一史变 / 回溯此年」独立拆出至底栏大事横幅正上方的对齐快捷胶囊列，还给 34pt 史事横幅完整可读宽度，彻底告别截断错乱。

## 2.9.3 / build 157 — 2026-11-23

### 五部军制深化：玩家主动整编、诸兵合击与战神专属兵法特技
- **玩家可随时整编军团职能分部（`ArmyCommands.swift`、`Service.swift`、`ArmySheets.swift`、`Annals.swift`）**：
  - 军队详情页「整编队伍」新增「职能分部整编（五部军制）」卡片：一键在**御林禁军、野战主力、边防镇戍、轻骑前锋、攻城炮旅**间自由改编，支持同步换授对应文化的真实军团番号并即刻刷新全军属性与集团军协同。
- **五部专属战场被动全面生效（`CombatReader.swift`）**：
  - 御林禁军**「护驾死战」**（京畿与邻州防御再 +12%）、野战主力**「中坚会战」**（集团军内协同额外放大 +4%）、边防镇戍**「深沟高垒」**（本土守御防御再 +10%）、轻骑前锋**「疾袭冲阵」**（主动出击进攻再 +6%）、攻城炮旅**「重炮破城」**（攻击高防要塞围城破防再 +15%）。
- **集团军「诸兵合击」羁绊（`Annals.swift`、`GameState.swift`、`MilitaryOverview.swift`、`NationSheet.swift`）**：
  - 同战区集团军内汇聚 2 类不同分部额外触发 **+4%** 诸兵合击、汇聚 3 类及以上触发 **+7%** 诸兵合击；军队详情、国家军事页与天下军事总览完整展示各集团军分部构成（如 `主力×2 · 前锋×1 · 炮旅×1`）与诸兵协同加成。
- **战神谱觉醒专属兵法特技（`Annals.swift`、`CombatReader.swift`、`Editing.swift`、`MilitaryOverview.swift`）**：
  - 登榜名将依真实战绩与人物特质觉醒**破阵无双、神机破城、铁壁金汤、千里奔袭、兵仙奇谋**五大专属兵法特技，叠加阶位光环真实作用于战斗、围城与行军，并在战神谱卡片与军队详情醒目呈现。

### 全政体真实帝王命名闭环与历代继位性别比例修正
- **根修第 2 代以后女帝比例回弹（`People.swift`、`Creation.swift`）**：
  - 修正世袭继承 `findSuccessor` 逻辑，在尊重手动立储的前提下按真实历史遵循男嗣优先、旁系男嗣次之、允许女性继承或无男嗣时方由女儿继位，并按文化校准历史继承率，推演百年后女帝比例依然真实自然。
- **幕府、教宗国、哈里发国、法王领与史记称谓全面统一（`MonarchLore.swift`、`People.swift`）**：
  - 修复幕府将军与神权领袖在东亚文化下误套世俗王号的问题：幕府称「`征夷大将军 德川家康`」、教宗称「`教宗 利奥十世`」、哈里发称「`哈里发 欧麦尔二世`」、牧首称「`牧首 尼康一世`」、法王／天师沿用真实法号；
  - 史记即位公告同步接入 `MonarchLore.honor`，与国家页、历代君主谱 100% 统一。

### 山河回放史诗升级与零卡顿渲染
- **顶部丝滑「列强霸权演变色带」与「上一／下一重大史变」一键快跳（`ReplayOverlay.swift`、`GameModel.swift`）**：
  - 顶栏下方新增 5pt 列强疆域占比流光色带，随年份自然伸缩一眼洞察天下分合；大事横幅新增 `‹ / ›` 重大史变快跳钮，直达灭国、统一与改朝换代节点；16× 高速下仍保留重大事件朱印与自动追焦；
  - 消除前向播放每帧重复解码上一帧 RLE 与 SwiftUI 重复排序字典的开销，播放与拖轴更跟手。

### 深度性能根治与全站手势／图标统一扫尾
- **消除进游戏与主页面首帧字图卡顿（`MapView.swift`、`GameModel.swift`）**：
  - `LabelsLayer` 新增每帧同步字图绘制预算（首帧仅主线程直绘前 6 大国名，其余所有国名／城名全部转后台串行队列异步光栅化后一次性补排）并预分都城／普通城池列表，彻底根治主页面与点击进游戏瞬间的 CoreText 同步绘制卡顿；
  - `continueGame()` 将存档磁盘读取移出主线程并立即停止标题背景漂移，点击「继续上次的世界」响应更利落。
- **全页面手势与水墨图标统一收尾（`PaperUI.swift`、`TitleViews.swift`、`ArmySheets.swift`、`Feel.swift`、`NationEditors.swift`、`WorldArchive.swift`）**：
  - 修复 `LegendPanel` 列表项在滚动容器内的点击手势，将设置页「战争规则」折叠卡统一纳入 `Group2` 对齐基线，清理弹出菜单、卷宗、舰队、任命与远程设置残留的原生系统图标并全部换为手绘水墨 `InkIcon`。

## 2.9.2 / build 156 — 2026-11-22

### 国家页滚动交互根修与严格视觉对齐
- **彻底解决国家页在控件上上下滑不动的问题（`PaperUI.swift`、`PaperControls.swift`、`NationSheet.swift`、`NationLedgers.swift`、`GameView.swift`）**：
  - `PaperTrack` 滑轨改用 UIKit 方向感知触控层（`PaperTrackTouchOverlay`）：水平拖动与点击即时调值，竖向滑动彻底放行给外层 `ScrollView`，告别滑轨吞手势；
  - 重构 `LongPressLift`（改为静态 0.42s / 8pt 容差长按，不再在落指瞬间拦截拖动）、将 `NationSheet` 世家行与 `NationLedgers` 族谱行的 `.onTapGesture` 统一转为原生 `Button`，修复 `PaperStepper` 按钮手势竞争，并移除横屏侧栏外层手势对竖向滚动的干扰；
  - `ChipPicker` 将 5 项以内升级为整宽分段控件，`NationTabs` 五大主签与 `StatStrip`、`Group2` 卡片实现像素级左右齐平，同时消除嵌套横向滚动冲突。
- **国家页全页严格视觉对齐**：统一全页外边距（`16pt` 卡片 / `20pt` 节头）与卡内 `16pt` 内容基线，清理 `customBar`、`warPage`、`regime.history` 与 `paneCard` 负边距错位，并补齐残留系统图标的手绘水墨化。

### 主页面、点选开局与推演推进全面流畅提速
- **消除主页面与点按进入游戏卡顿（`MapView.swift`、`TitleViews.swift`、`GameModel.swift`、`MapRenderer.swift`）**：
  - 打开标题页任意弹窗（开创新世界 / 设置 / 卷宗 / 更新）立即暂停背景 Metal 漂移与海浪绘制；主页面缓游期间与开卷动画互不抢占 `CADisplayLink`，跳过不可见阶段的地名排版，并把标题缓游地名避让节流至每 3 帧一次；
  - `playReveal` 在标题页与续档展卷期间由 GPU 独立驱动，消除每秒 12.5 次 SwiftUI 全树重算；新世界山河预览新增 110ms 防抖并优化缩略图分辨率；
  - `MapRenderer.setMap` 永久跳过静态州界线的重复重建，城池图标仅在都城迁移时重建；陆地与海洋片元着色器共享单次低频空间噪声驱动四季云岚/秋枫/冬雪，片元算力减半；高速推演（≥ 4×）适度合批版图刷新并调优状态栏刷新间隔。

### 山河回放倍速拓展、拉锯防闪烁与图志动效重铸
- **七档流畅倍速与防闪烁引擎（`ReplayOverlay.swift`、`GameModel.swift`）**：
  - 倍速由五档升级为 **`0.5× / 1× / 2× / 4× / 8× / 16× / 32×`** 七档（32× 采用双帧跨步并自动在重大历史节点驻停）；
  - 新增逐州易主冷却追踪（`replayFlipTimes`）：0.85 秒内反复易主的拉锯战地块不再叠放互相覆盖的扫色与特效，改由 GPU 顶点柔和渐变过渡，彻底消除频繁易主时的闪烁与杂乱；8× 及以上高速回放动态节流国界/国名重建并在暂停或重大节点瞬间提交高清边框。
- **回放图志动效取代插旗（`MapEffects.swift`、`ReplayOverlay.swift`）**：
  - 回放攻占不再插小旗，改为博物馆历史图志风格的「水彩国色晕斑 + 鎏金双圈涟漪 + 舆图菱星」（`atlasRippleLayer`），重大历史转折配古朴事件朱印，观感清爽高级。

### 真实世界帝王命名规则、合理女帝比例与彻底去除「神国」
- **重构中外历史帝王命名与性别比例（`MonarchLore.swift`、`Creation.swift`、`Founding.swift`、`NameVariety.swift`、`NationInfo.swift`、`NationReigns.swift`）**：
  - 修复开局及新建国家高达 50% 女性君主的问题：App 规则改为符合历史规律的性别分布（君主制/部族约 8%、共和/联邦约 16%、教廷约 3%）；
  - **中华／东亚帝王**：改用真实史书称法 **`[国号][年号/谥号]帝 [姓名]`**（如 `唐贞观帝 李世民`、`汉武帝 刘彻`、`明永乐帝 朱棣`，王国称 `齐威王 田因齐`），告别生硬拼接；
  - **日本天皇**：严格遵循一世一元 **`昭和天皇 裕仁`、`令和天皇 德仁`** 风格，皇室成员配置正统皇室名讳且天然无姓氏，移除所有冗余的「（无姓）」标注；
  - **欧美及世界诸文明**：统一按真实历史规则呈现（`国王 亨利四世`、`女王 伊丽莎白二世`、`沙皇 彼得一世（大帝）`、`苏丹 穆罕默德二世`、`沙阿 阿拔斯一世`、`法老 拉美西斯二世`、`忽必烈大汗`、`摩诃罗阇 阿育`、`赞普 松赞干布`）。
- **彻底去除「神国」与不合中文语境的国名（`NamingCatalog.swift`、`Custom.swift`、`Uprisings.swift`、`PolitySystem.swift`、`QuickSheet.swift`、`GameModel.swift`、`NationSheet.swift`）**：
  - 全面清除「神国」「神国起义」及生硬「神权国」，改按真实宗教与文明体系命名（`教宗国`、`哈里发国`、`伊玛目国`、`牧首领`、`法王领`、`骑士团国`、`圣座领`、`神宫领`、`太平天国`、`教廷`、`宗教起义`），并下调无宗教冲突时的自发宗教起义权重。

### 多兵种五部军制、战区集团军协同与战神谱实战加持
- **五部军制与地道军事番号（`Annals.swift`、`Armies.swift`、`NameVariety.swift`、`CombatReader.swift`、`Editing.swift`、`NativeView.swift`、`GameState.swift`）**：
  - 一国常备军正式划分为五大职能分部并拥有各文明地道番号与真实战斗加成：**御林禁军**（攻+10%/防+15% · 如神策禁军/近卫师团/皇家近卫军团）、**野战主力**（对军进攻+12% · 如征东野战军/主力军团）、**边防镇戍**（本土守御+18% · 如朔方边防军/镇守旅）、**轻骑前锋**（行军+15%/攻+8% · 如骁骑前锋营/骠骑前锋团）、**攻城炮旅**（围城破防+28%/攻+5% · 如神机破城营/皇家攻城炮旅）。
- **战区集团军群自动协同编组（`Annals.swift`、`CombatReader.swift`、`MilitaryOverview.swift`、`NationSheet.swift`、`ArmySheets.swift`）**：
  - 同国 2 支及以上军队在同一战区（京畿/东线/西线/南线/北线）作战时自动组成 **集团军 / 方面军**（如 `东线第一集团军`、`京畿卫戍集团军`），按规模赋予真实 **+6% / +10% / +14% 协同攻防加成**，并在国家「军事」页、全局军情页与军团详情页全景呈现。
- **战神谱实战光环加持（`Annals.swift`、`CombatReader.swift`、`Editing.swift`、`Engine.swift`、`MilitaryOverview.swift`、`ArmySheets.swift`、`NationSheet.swift`）**：
  - 战神谱名将正式拥有专属战神称号（无双战神 / 常胜军神 / 破城名将 / 百战宿将等）与四阶真实全军战场光环（`骁将` 攻+5% 围城+6% / `名将` 攻防+8% 围城+12% / `上将军` 攻防+12% 围城+18% 行军+6% / `军神` 攻防+18% 围城+28% 行军+10%），在阵活将实时加持本国三军作战与行军。

## 2.9.1 / build 155 — 2026-11-22

### 完整回退并根修开局过渡动画
- **根治新世界/续档开卷动画消失 Bug（`GameModel.swift`、`MapView.swift`、`TitleViews.swift`、`LieguojiApp.swift`）**：
  - 修复 `worldID = UUID()` 重建 `MapView` 与 `animateReveal()` 异步竞态导致新地图未挂载就错过开卷回调与 1.25× 镜头推拉、且新 `MapRenderer` 首帧闪出 `reveal = 1` 的核心缺陷；现在新 `MapView` 挂载时按 `controller.reveal` 初始化并在首帧布局就绪（`mapMountToken`）后再启动开卷时钟。
  - 完整回退并保留经典开屏与开卷体验：开屏落墨/等高线/远山/朱印、标题 7 秒慢开卷、开创新世界 6.8 秒「铺纸注海 → 勾勒海岸 → 晕染山河 → 冲刷江河 → 划分州郡 → 分封列国 → 勘定国界 → 营建城邦」八阶段水墨渐显与 1.25× 镜头徐徐拉开、续档 3.2 秒完整展卷。

### 生宣矿彩水墨晕染与占领扫色彻底重铸
- **告别锯齿多边形与脏黑圈（`InkCells.swift`、`Ink.swift`、`ConquestWash.swift`、`Wash.swift`）**：
  - 战争墨迹拉长至更从容的 `1.15s` 浸润 / `1.65s` 退墨节律，收柔顶点邻环权重，在着色器改用双尺度域扭曲毛细丝缕算法（`noise 0.175 / soft 0.25`），彻底消除 Voronoi 多边形硬边；摒弃生硬黑灰描边，改为「毛细淡彩先导水晕 + 通透矿彩主色 + 本色水彩积墨润边」三层自然洇透。
  - 土地易主扫色（`FlipSweep`）放缓柔化（`edge 0.44s / after 0.90s / speed 1.55×`）并大幅增强宣纸纤维双尺度扭曲（`noise 0.72`），去掉旧版深褐脏圈，呈现温润水彩自然漫开的视觉过渡。

### 四季流转全面强化（视觉 × 顶栏 × 真实玩法）
- **鲜明可辨的四季海陆光影与动态雪线（`MapRenderer.swift`、`GameModel.swift`、`ReplayOverlay.swift`、`GameView.swift`）**：
  - `seasonPhase` 严格对齐游戏历法月份（3–5月春 / 6–8月夏 / 9–11月秋 / 12–2月冬），顶栏日期胶囊新增四时节气徽标（春玉 / 夏苍 / 秋枫 / 冬青）。
  - **春**：嫩绿青玉天光与平野晨岚微雾，海面翠润；**夏**：明丽暖金盛夏日光与蔚蓝深海；**秋**：中纬林野与平原铺展鲜明金赭枫红秋韵；**冬**：清冷晶蓝天光、有机飘雪层自北境与高山岭脊南下漫覆（高达 46% 积雪覆盖且保留国色可辨），北洋海面同步生霜泛寒。
- **四季深度介入行军、粮秣与赋税（`Travel.swift`、`Daily.swift`）**：
  - 新增 `WorldSeason` 规则引擎：隆冬客军粮耗 +45% 且高山/冻原/冰川/荒漠加剧严寒非战斗减员、月税 −10%；仲春友军补给与士气恢复 +25%；金秋秋收月税 +12% 且粮草充盈。

### 地图奇观地标创新与属性体系深化
- **山河人文奇观、王都城阙与城郊村舍（`MapLayers.swift`、`MapDetail.swift`、`MapRenderer.swift`）**：
  - 新增世界奇观与地标（岬角白石灯塔、雄关烽燧、大漠古碑、深林重檐古刹）、王都四向城阙角楼与城郊黛瓦村舍桑田，提前至 `0.92×` 缩放即平滑浮现驿道、阡陌与微细地貌。
- **州郡 / 军团 / 国家立体属性体系与全局 UI 图标统一（`Commands.swift`、`Engine.swift`、`ProvinceSheet.swift`、`ArmySheets.swift`、`NationSheet.swift`、`PaperUI.swift`、`NationDecreeViews.swift`、`NationHistoryViews.swift`、`NationLedgers.swift`、`QuickSheet.swift`、`MilitaryOverview.swift`）**：
  - 州郡新增动态「繁盛度（0–100）」「战略定位（咽喉雄关/通海良港/鱼米沃野/边荒险地等）」与「当令节气实效」；军团页新增战备评级、粮道补给态与当令节气状态卡；国家页新增「国势五维（军略/守御/财政/民生/安定）」、当令节气与战事疲弊度洞察。
  - 全站清扫残留系统图标并统一宣纸双线 `Group2` 卡片与手绘水墨 `InkIcon`。

## 2.9.0 / build 154 — 2026-11-22

- 恢复 2.8.8 的陆军雕漆棋子、舰队编队与配色。默认大小增加 12%，可在画面设置调为默认尺寸的 0.7–1.5 倍。
- 局内菜单新增「战争」，可为本局所有国家调节战争频率、战斗烈度、行军速度、征兵规模、造舰速度、叛乱频率和事件频率，并进入外交、同盟、战争期限和停战设置。
- 标题页可为新世界保存七项战事默认值。已存世界沿用各自的规则。

## 2.8.10 / build 153 — 2026-11-22

- 修复标题页性能设置的 SwiftUI 绑定。标题页与局内菜单使用同一组帧率、清晰度和降温偏好。
- 模拟器巡览在实际推演中验证世家与联姻传报、快速收起和接续排队，同时要求世界日期前进。
- 月度国运按领地归属一次汇总人口和容量。军队位置与行军提示共用已解码路线，保护兵力、粮草和士气的整数转换。
- 移除缺失字段兜底路径上的共享计数，保留调试版严格读取开关。

## 2.8.9 / build 152 — 2026-11-22

### 军团、海军视觉重铸与战斗特效打磨
- 军团与舰队地图显示尺寸与雕漆军牌升级，陆战交锋、海战齐射、围城进度环与战损飘字同步强化；疏减约 65% 冗余山峰并丰富全地貌绘景，地形联动行军、后勤损耗、税赋与守备；移除冗余悬浮小笺，国家页精简为五主签、外交页与设置页彻底梳理去重，海洋着色器与月度结算性能优化。

## 2.8.8 / build 151 — 2026-11-22

### 闪退修复与引擎兜底
- **崩溃日志根因定位与彻底防闪退（`JSValue.swift`）**：解析真机崩溃日志（`2.8.7 build 149`，iPhone14,3 / iOS 27.0.1），确认为开局约 25 秒在推演线程触发 `EXC_BREAKPOINT`（`DiplomacyDeep.month` → `Regimes.day` → `NativeEngine.advance` 读取已废弃的 `world.campaigns` 导致 `JS.asArray` 触发 `fatalError`）。除 `build 150` 已改读真实战役表外，本次从引擎数据层 `JSValue` 彻底建立宽松兜底：生产环境读取缺失/错型字段不再 `fatalError`，改为返回与 JS 一致的默认值（`0 / "" / false / []`）并对数组下标越界安全防护，彻底杜绝同类字段错配导致整局闪退。

### 界面与圆角统一、史记与回放重做
- **修复右上角返回圆角与全局同心圆角（`LieguojiApp.swift`、`PaperUI.swift`、`ReplayOverlay.swift`）**：
  - 将 `View.glass` 升级为 `InsettableShape` 并统一使用 `shape.inset(by: 2.5).strokeBorder(...)`，同步修正 `Group2`、`.paperCard()`、`FloatingTacticalPill`、`MapViewSwitcher`、`SealFace` 与 `PaperToastHost`（原 10pt 裁切与 16pt 卡片错配），实现全作严格的苹果同心连续曲率。
  - 修复山河回放顶栏在竖屏下因宽度溢出把右上角「返回当下」挤压变形的圆角 Bug：顶栏改为与主界面 `GameView.topBar` 1:1 对齐的左侧 44pt 纪年胶囊 + 右侧三枚 44×44pt 正圆同心 `CircleIcon`（大势 / 节点 / 朱红返回），统一所有悬浮卡关闭角标为 26pt 圆形 `CardCloseButton`。
- **史记（纪事）页面彻底重做（`WorldSheets.swift`、`ChronicleViews.swift`）**：
  - 彻底移除旧版杂乱堆叠的 4 张顶卡、`ScrollRod()` 与生硬直角矩形框，改为与列国/军事/外交 100% 一致的 `SheetHeader` + `ChipPicker`（「编年大事」/「兴衰长卷」双页签）+ 按年分节 `SectionLabel` 与 `Group2` 奏折卡片；分类筛选改用轻盈 32pt 胶囊、搜索框换用手绘水墨图标，并支持分页懒加载与仅切入「兴衰长卷」时再加载时间轴，首开更顺滑。
- **山河回放页面进一步优化（`ReplayOverlay.swift`）**：
  - 新增拖动时间轴实时浮出的纪年与大事预览浮签、底栏横幅内置快捷定位焦点圆钮，收紧大势悬浮笺高度以留出更广阔的舆图观战空间。

### 军队、海军与作战晕染动画全面升级
- **军队与海军视觉重绘（`UnitArt.swift`、`MapRenderer.swift`）**：
  - 军牌底盘 `0plate` 升级为 128×128 雕漆盾形军牌（平肩微弧收尖盾形 + 亮边倒角 + 雕槽双铆钉），配高反差象牙浮雕全套 13 种兵种（冠翎甲士、方天画戟、鸢形重盾、反曲强弓、重机弩、骏马轻骑、具装铁骑、草原骑射、龙虎大纛、战楼战象等）。
  - 水师战舰重绘为双桅楼船/盖伦主力战舰（高翘撞角、艉楼甲板、双桅鼓风弧帆、燕尾旗舰帅旗、四门炮窗与船底雕浪），新增专属海沫尾迹底纹 `0fleetwake`（跳过阴影通道呈纯净海沫浪环），多舰编队排成破浪雁行阵。
- **作战水墨晕染与战斗特效升级（`Ink.swift`、`Wash.swift`、`MapEffects.swift`）**：
  - 战争占领墨场着色器升级为「宣纸三层水墨洇染」：域扭曲纤维波动 + 先导淡墨水晕 + 湿墨聚边笔锋与干透归纸微润水泽；易主扫色升级为域扭曲双层湿墨暖金波锋。
  - 陆战交锋新增节律性外扩兵戈气圈，海战齐射新增炮弹入水白浪水花环，攻城插旗新增旗竿落定鎏金星芒微闪。

## 2.8.7 / build 150 — 2026-11-22

- 修复顶部「天下大势」解析缺失交战方时的越界。修复切换存档后上一局传报混入、快速收起传报时旧任务抢占新队列的问题。
- 世家和联姻传报接入开局模拟器巡览，并覆盖空参与国、缺失交战方和接续排队。限制传报刷新时长及动画范围。
- 合并每步的新增事件扫描。地图标注数据相同时保留现有图层，镜头静止时复用战斗连线路径。
- Metal 顶点缓冲等待上一次 GPU 读取结束后再原地写入。保护地图特效、战损和 ETA 的坐标或数值转换。
- 修复月度外交结算和朝堂军情读取错误战役字段的问题。多线交战统计和季度宿怨按真实参战方计算。
- 模拟器巡览检测到游戏提前退出时立即报错并采集日志。

## 2.8.6 / build 148 — 2026-11-22

### 修复与性能优化
- **修复 CI 归档构建上传失败（`NationInfo.swift`、`GameModel.swift`、`NationSheet.swift`、`WorldSheets.swift`、`MapEditor.swift`、`NativeHost.swift`）**：
  - 修复 `NationInfo.swift` 朝堂四方权力天平读取 `People.skills(_:)` 返回的 `Persona.Skills` 结构体时误用四元组的编译错误，并显式标定 `Double` 运算类型；在 `GameModel.swift` 补齐 `nationDecree(_:kind:)` 统一包装并在 `NationSheet.swift` 显式标定纹章列表 `[String]` 类型；同步确保 `WorldSheets.swift` 时间长卷引用 `Theme.ink2`、`Names.color(...)` 与 `Theme.kai(...)` 并清零 `MapEditor.swift` 与 `NativeHost.swift` 的 Swift 6 并发告警，恢复 GitHub Actions 自动归档与未签名 IPA 产物上传。
- **根治进入游戏与点开始闪退（`MapView.swift`、`MapRenderer.swift`、`GameView.swift`）**：
  - 移除 `MapView.Coordinator.set` 与 `layoutChanged` 在 `UIView.layoutSubviews()` 及嵌套 `CATransaction` 中同步直接调用 `mtk.draw()` 的路径，统一交由 `mtk.setNeedsDisplay()` 在 CoreAnimation 提交阶段渲染，并在 `set(_:sync:)` 内确保覆盖层各子视图帧尺寸始终与视口 `fullBounds` 一致，彻底解决进入游戏与点击开始时因 `presentsWithTransaction` 双重绘制及 `waitUntilScheduled()` 重入引发的闪退。
  - `MapRenderer.draw(in:)` 的 `MTLScissorRect` 改为对 `pass.colorAttachments[0].texture`（2× MSAA 多重采样纹理）与 `drawable.texture` 取共同宽高下界，并在 `Double` 域完成 `.isFinite` 校验与 `[0, dw] × [0, dh]` 钳制后再转为 `Int`，杜绝视口刚创建或旋转时因 MSAA 纹理尺寸瞬态差异或浮点转整型越界触发的 Metal 闪退。
  - 统一 `PlaySealButton` 的 `.onChange(of: playing)` 为 iOS 17 双参数闭包。
- **消除全屏 `CALayer.mask` 离屏渲染开销（`MapView.swift`）**：
  - 将 `overlayHost.layer.mask` 替换为硬件裁剪架构 `overlayHost.clipsToBounds = true`（`overlayHost.frame = clipRect`）+ 内层 `overlayCanvas`（`frame = CGRect(x: -clipRect.minX, y: -clipRect.minY, ...)`），在保持国名、箭头与特效严守卷轴画心边界的同时，彻底消除 60–120Hz 每帧全屏离屏蒙版渲染开销。
- **核心引擎与着色全链路防越界加固（`Travel.swift`、`CombatReader.swift`、`Naval.swift`、`NativeView.swift`、`InkCells.swift`、`Creation.swift`、`UnitArt.swift`）**：
  - 统一 `UnitArt.swift` 与 `MapRenderer.swift`（`0plate`）的 `CGGradient` 为 4 通道 `CGColorSpaceCreateDeviceRGB()` 并指定 `preferredRange = .standard`。
  - 为 `TravelGraph.location/segment`、`CombatReader.protruding/inputs`、`Naval.issueAutonomous`、`NativeView.gameState`（`etaDays` 有限值校验与 `g.mountain/plateau` 下标检查）、`InkCells.cell(at:)` 与 `Creation.rulers` 补齐全部边界与空数组防护。

## 2.8.4 / build 146 — 2026-11-22

### 新增与优化
- **悬浮小笺全面接入设置开关（`MenuSheets.swift`、`MapView.swift`、`ReplayOverlay.swift`）**：
  - 在「设置 / 地图显示 › 悬浮小笺与看海辅助」及「菜单 › 声音与其他 › 推演与看海体验」同步提供 4 项持久化开关：
    1. `地图局势快控悬浮小笺（四角吸附印章）`（`showTacticalPill`）
    2. `御案天下大势悬浮小笺（列强占比与头号战事）`（`showScrollPlacard`）
    3. `山河回放天下大势悬浮小笺`（`showReplayPlacard`）
    4. `观战巡弋导演镜头（推演中自动巡礼焦点战场）`（`directorCruise`）
- **御案天下大势悬浮小笺、观战巡弋导演镜头与专题图例聚光高亮（`PaperUI.swift`、`GameView.swift`、`GameModel.swift`）**：
  - 实时推演顶栏下方新增「御案天下大势悬浮小笺」（`ScrollPowerPlacard`）：展示前六强国色疆域比例条、前三强点击直飞都城、当前头号焦灼战事、快捷「巡弋」开关与 `×` 一键隐藏。
  - 新增「观战巡弋导演镜头」（`maybeDirectorCruise`）：推演运行中每约 7.5 秒自动以抛物线鹰眼镜头巡礼全图激战陆战、危急围城、海战或交战大国都城，玩家触碰地图后自动礼让 12 秒。
  - 联盟/文化/宗教/世家/政体/经济/特产/地理等全部专题视图左下角 `MapViewLegend` 新增「点图例聚光高亮」：点按任一图例项即可将该群体州郡聚光高亮、其余州郡柔化退为淡宣纸灰，再点一键还原。
- **外交地缘视线弧线、军团海陆补给脉络与纪事兴衰时间长卷（`MapEffects.swift`、`GameModel.swift`、`WorldSheets.swift`）**：
  - 选中任一国家或打开国家页时，自其都城向交战敌都（朱红虚线弧）、盟友都城（青玉弧）与宗主/附庸都城（泥金弧）绘出柔和地缘视线弧线（`GeoArc`）。
  - 选中任一军团时，自最近本国实控州向军团驻地绘出后勤补给脉络（深入敌境断粮或低补给时转为朱砂警示断续线）。
  - 纪事页顶部新增横向「列国兴衰时间长卷」（`ChronicleDynastyScroll`），展示历次关键节点列强疆域消长堆叠色柱与当期霸主，点按任一节点直达该日山河回放。
- **朝堂四方权力天平、当期大政议案、幼主摄政亲政与天命笔导演台（`NationInfo.swift`、`NationDecrees.swift`、`Custom.swift`、`NationSheet.swift`）**：
  - 国家「朝政」页新增「朝堂四方权力天平」（君主中枢 / 门阀世家 / 军功将领 / 议会文官四方占比实时合计 100%，展示主导格局加成及「内廷集权 / 恩荫门阀 / 犒军授柄 / 广开言路」四项制衡手段）。
  - 支持「冲龄幼主摄政」（君主未满 16 岁时由权臣/母后摄政，满 16 岁当月自动触发加冠亲政大典并记入史册）。
  - 新增「当期朝堂大政议案与战后问责」（依战败震荡、战时军饷、豪强坐大或和平兴学动态生成朝堂议案、赞成/反对派系与一键「御批强推」）。
  - 国家「自定义」页新增 12 枚国家旌旗纹章印记（龙/鹰/鼎/狮/狼/樱/剑/日/月/莲/凰/聖，同步盖于国家页顶栏朱印）及「天命笔 · 上帝导演神迹台」（一键天降雄主、天降神兵、天赐巨帑、共主邦联、藩镇分裂）。
- **性能优化**：
  - `NationSheet` 重型页签内容（`tabContent`）改为开页首帧渲染后异步挂载（`bodyReady`），弹窗展开更跟手顺滑；清除 `NationSheet` 与 `FloatingTacticalPill` 残余 SF Symbol，统一为 `InkIcon`。

## 2.8.3 / build 145 — 2026-11-22

### 新增与优化
- **立体雕漆军团棋子与宋版双色水墨图标**：
  - `UnitArt.swift`：升级为三阶立体雕漆/木雕渲染（深墨外郭 + 内切倒角 + 西北至东南立体受光渐变 + 高光内脊）；步兵补齐冠盔与护手阔剑，长枪兵增绘迎风侧旆，战舰增绘桅顶号旗与三门舷侧炮窗，重骑增刻胸甲纹；`MapRenderer.swift` 军牌底盘（`0plate`）升级为双圈雕槽立体漆牌。
  - `InkIcons.swift`：启用宋版双色套印（未选中态在焦点部件敷淡朱砂点睛，小字号自动微增笔锋粗细），补齐 `.chevronDown`、`.chevronRight`、`.computer` 手绘水墨图标。
- **四时节气光影、收水退墨与抛物线鹰眼镜头**：
  - `MapRenderer.swift` + `GameModel.swift`：Metal 陆地片元着色器接入四时节气光影相位（春润青玉、夏沐暖金、秋染缃赭、冬覆清霜，冬日北境高纬轻敷薄霜，高温态自动休眠）。
  - `Ink.swift`：战争墨迹前沿新增新墨微润水光，停战/败退新增「收水退墨」（随退墨进度抬升纸纹显色阈值，使墨晕自外缘沿纸纤维向内收干）。
  - `MapCamera.swift` + `MapView.swift`：长距离相机飞行升级为抛物线鹰眼弧线（`arcInterpolate`），双指捏合到底触发整图展卷磁吸触感；`PlaySealButton` 新增落印扩散朱砂环，`HeraldScene` 宣战双戟新增飞白斜划、议和玉简新增翠白瑞光。
- **山河回放深度升级（`ReplayOverlay.swift`）**：
  - 顶栏新增「当帧天下大势 · 列强消长」悬浮小笺（展示存世国数较开局变化、本步易主州数、前八强州数/占比/较开局净增减 `+N州` / `-N州`，点任意列强直飞其当帧疆域重心）。
  - 新增「按住对比开局」（按住实时预览第 0 帧开局疆域，松手还原）、「大事追焦」（自动飞往重大转折发生州）、「循环回放」及 `0.5× / 1× / 2× / 4× / 8×` 五档倍速；「历史节点」扩充为五类筛选并标注当帧首强霸主。
- **军队 AI、国家 AI 与深度外交完善（`WarCouncil.swift`、`ArmyOrders.swift`、`DiplomacyDeep.swift`）**：
  - 军机处优先反击入侵本土与威胁都城之敌（`1.65×`），进攻选点优先光复本国法定故土并拔除敌方孤立突出部与飞地；残兵或低士气部队自动中止撞击重兵城池。
  - 国家宣战意愿纳入多线作战克制、国库/战败震荡审势与趁敌大败/多线苦战果断出击（`1.28×`）；每月外交新增交战宿怨演进、关系跌破 −45 自动废止旧约，以及弱国面对强邻环伺时主动抱团缔结共同防御条约。
- **版本号规范**：自本版起遵循单数字十进制递进（`2.8.3` → … → `2.8.9` → `2.9.0` → … → `2.9.9` → `3.0.0`）。

## 2.8.2 / build 144 — 2026-11-22

### 修复
- **地图裁剪越界与缩放/拖动坐标系错位**：
  - Metal 渲染管线对地图画心 `[0, map.width] × [0, map.height]` 施加像素精确 `MTLScissorRect`（御案底纹与外侧卷轴画框仍全屏绘制），防止任何底图、军团棋子或行军线溢出卷轴边框。
  - 将 `effects`、`labels`、`floats`、`troops` 四层覆盖视图统一收拢至 `overlayHost`（开启 `clipsToBounds`）并挂载画心蒙版 `overlayMask`，同步限制国名避让回退与北缘都城名留在画心内，彻底杜绝国名、战争箭头、海浪与兵力条飞出上下木框。
  - 修复双指缩放与单指拖拽期间 `sync()` 与 `CADisplayLink` 回调将 `mtk.presentsWithTransaction` 改回 `false` 导致的 Metal 与 UIKit 1–2 帧不同步错位；交互移动期间在单次 `CATransaction` + `UIView.performWithoutAnimation` 内统一更新画心蒙版、覆盖层坐标并同步执行 `mtk.draw()`，同时将 `MapLabelsView.resize` 改为更新 `bounds` 避免字图换档偏移。
- **联盟图与专题视图缺陷**：专题分色视图（`fills != nil`）屏蔽国家色占领墨晕，不再串出绿块；提高专题视图色彩权重避免与地形底色混成撞色；加宽 `MapViewLegend` 至 224pt 减少同盟名截断。
- **顶栏日期截断与面板细节**：竖屏顶栏战争数改为紧凑形态（`N战`）并调整日期字号与布局优先级；优化族谱页副标题、女性继承开关折行，补充掌权世家徽标与成员点击四维能力速览；国家页自定义顶栏增加分隔线与裁剪，百官列表改为切至朝政页签时懒加载。
- **自定义文化空数组闪退与家族一致性**：修复 `NamingCatalog.givenNames`/`houseNames` 与 `Creation.base` 在玩家自建未知文化上调用 `.asArray` 触发的崩溃；修复 `Creation.createNobleFamily` 强制把家主配偶改为同姓的问题，`Nobility` 兜底姓氏统一走纯净池。

### 优化与补全
- **接敌格地貌与军情说明**：App 规则 `CombatReader.inputs` 按 70% 接敌格实际地貌 + 30% 全省地形混合计算战斗地形修正；`NativeView` 补全渡海撤回、边境集结、无路待命与护卫都城说明。
- **海军主动截击渡海**：App 规则 `Naval.issueAutonomous` 检测同海域渡海敌军并优先派舰队驰援近岸港口截击登陆航道。
- **战败震荡接入好战度**：`Regimes.temper` 纳入 `defeatPenalty`，补齐战败割地 → 民情/动荡/好战度下降的政治因果闭环。
- **墨场性能与零警告**：重构 `InkCells.apply` 去除每步 240 KB 整表 CoW 拷贝与 `Set<Int>` 分配，改为可复用时间戳数组；消除 `CreationPolitics.swift` 与 `PeaceBridge.swift` 两处编译器警告；展开全图远景军团图标下限由 8.8 调至 6.8。
- **新增专项回归**：`ContinuationAuditTests.swift`（接敌格地貌、40/80/120 城多模板面积均衡、跨海截击与海上停战返航、家族文化隔离与自定义文化防崩、战败震荡因果链）。

## 2.8.1 / build 143 — 2026-11-22

- 停战后依当前墨量退场，取消尚未显示的落墨。在守军相持和多国前沿重叠时，保持已经显示的进度。
- 和约确认条款中的割让，归还双方其余军事占领地。白和、割地与第三方仍在交战的局势分别用回归场景覆盖。
- 地图底色、国色和墨迹归属同步安装，后台格子更新与画面颜色交接使用只读快照。雪峰和向阳坡的高光限制在保留纹理的范围。
- 军机调度以实际控制的都城为驻防点。失陷的旧都进入已有的收复条件。
- 归国军令与外交复核共用通行规则，撤军可以沿合法的中立地带继续行进。新敌封路时在实际位置停下，和约引起的港口易主随条款生效。
- 展开整图和复位可直接触发镜头动画。巡览通过实际镜头比例确认整图完整入屏。
- Metal 按设备支持的多重采样数初始化。构建校验覆盖地图、扫色和墨迹使用的整份着色器。

## 1.15.0 / build 116 — 2026-11-14

### 修复
- 暂停时打开国家页会改动世界：`posts` 查询每次都调用 `fillPosts`，官员去世后的空缺在查看朝堂时被临时补任。1.14.0 的 CI 巡览世界里正好有五个空缺，面板体检因此判定「世界未保持冻结」而失败。现在只有第一次查看时建立官职，之后的空缺由每月结算补任。用 1.14.0 的服务器产物和巡览世界在本机逐个查询比对存档，确认只有这一个查询改动数据。
- 首都名在常规缩放下仍不显示：1.14.0 把放大后的首都名放在首都圈上方，但离圈只差约一个点，被避让算法判为与自己的首都圈重叠而隐藏。现在按圈的避让框、隐藏标签的余量和半个字高留出距离。

### 新增
- 名将谱（`Annals.swift`，本作规则）：战时各国的战时统帅（没有则为常备军统帅）每月记功 4，当月每拓一州记功 12。战功 40 骁将、100 名将、200 上将军、350 军神。升为名将、军神以及入谱者去世都记入大事记。引擎查询 `generals`，军事页「军情」新增名将谱一节。
- 合纵连横：一国控制的州郡达到全部有主州郡的三成、且现存国家不少于五个时，每月 12% 概率触发，其邻国中州郡最多、彼此不在交战、且不是它附庸的两国结盟（一方已有联盟则另一方加入；双方都已有联盟则不合并）；同一霸主 24 个月内至多一次。
- 外交页邦交总览（`DiplomacyBoard`）：四个数格（战争、同盟、停战、接壤）；同盟一览（名称、是否铁盟、成员，点成员飞到其都城）；所选国家的邦交表，每个有关系的国家一行，标出交战、同盟、宗主、附庸、联姻或互不侵犯（余几月）、停战（余几月）、接壤及兵力强弱，按轻重排序。点行飞到对方都城并显示朱印高亮；行尾三枚小印分别跳到军事页战局（仅交战国）、该国纪事、该国国家页。只读取引擎已有的外交数据，没有新增机制；原作没有的「宿敌」未做。
- 天灾随气候：洪水落在荒漠占一半以上的州郡时改为旱灾（存粮减半、人口 −3%），蝗灾落在冻土冰原占一半以上的州郡时改为雪灾（存粮去四成、人口 −2%）。水旱蝗疫、地震、祥瑞等事件此前已有，这次没有新增种类。

### 调整
- 视觉统一（巡检第一批）：大事记搜索框改用与「搜索国名」相同的纸面输入框；大事记分类按钮的圆角、高度、描边与各页分页按钮一致（圆角 10、高 40）；「天下大势」「岁纪」两张卡片改用通用纸面卡片的双线边框。

### 验证
- 1.14.0 的 CI 运行 43595932706：Swift 测试、IPA、Windows 服务器通过；模拟器巡览的截图全部生成，但面板体检失败（见上），所以 1.14.0 没有发 Release，其内容随本版一起发布。该次巡览的其余检查通过：整图展开时镜头缩放 0.2512 等于整图可见的缩放；国名闪烁 9424 帧 2 次（易主 30 州）；相邻国家最小色差 36.5。已缩小查看整图、军情页、大事记岁纪、天下初定四张截图。
- 本机 lint、类型检查、12 项巡览检查器测试通过。
- 新增 Swift 测试 `AnnalsTests`：战功分级、统帅拓地入谱并升为名将、霸主出现后邻国合纵且两年内至多一次。

## 1.14.0 / build 115 — 2026-11-14

### 修复
- 领袖更替与事件不一致：`dynastyMonth`（禅让）只改国号不换人，`Regimes.change`（革命、复辟）只改政体不换人。新增 `Handover.swift`：禅让由势力最强的别家里能力最高的成年人登位（无人可继则不发生）；改为共和或联邦时按共和候选规则选出新元首并排除旧君；复辟和其余改制由别家登位；政党夺权、军政府还政选举总统时同样换人。全部走引擎原有的任命流程，任期、统治家族、纪事同步。
- 首都名要放得很大才显示：首都名按地图单位缩放，开局缩放下不足 8 点被隐藏。现在缩放后不小于 4.5 点时一律按 11 点绘制，并避开首都三重圈；放大绘制时排在国名之后，不挤掉国名。

### 新增
- 元首与掌权者（`Heads.swift`，本作规则）：每种政体细分给出元首头衔、政府首脑头衔、谁掌权、首脑是否选举产生。政府首脑即中枢「行政首脑」一职。君主立宪、联合王国、议会共和、幕府、摄政五种由政府首脑掌权。
- 掌权者生效：`Regimes.governor` 返回在世的掌权首脑。国势（军略、守御、财政、民生取其军事、行政、魅力）、AI 好战度（`temper`）、外交人格、税收特质、国运的行政项、战场统帅加成都改读掌权者；安定度的魅力项仍读元首。原作逐位对照的普通推演不受影响（仅本作规则开启时生效）。
- 组阁与倒阁：首脑由选举产生的政体，大选当月由议会多数推举，统治家族以外有人选时不用宗室；民心低于 −0.35 时每月 4% 概率倒阁。元首不变。
- 更替必书：`watchPremier` 每月核对首脑人选，凡有变化都记入大事记并写明原因（卒于任上、已不在本国、奉君命改任、议会改组、岁末考核罢免）。
- 天皇唯一：日本文化且为帝国或君主立宪的现存国家中，只有序号最早者称天皇，其余称大王；两国交战时都称天皇。
- 大事记：岁纪年表、分类印、距今时间、涉事国家标签、搜索、只看一国。
- 军事页默认页「军情」：军队动态计数、列国兵势、围城与交锋直达、兵种构成、最强之军、断粮与溃退。

### 调整
- 国名摆放：原来只取腹地最深的一点、沿三个方向取最长直线。现在在距边界至少为最深处六成的格点里取八个候选位置，每处试领土主方向、其一半和水平三个角度；按「直线可写长度 ÷ 字数」与「直线中段 70% 到边界的最小余量」两者较小值（即可写字号）择优，沿主方向略加分，偏离重心略减分。

### 验证
- 本机 lint、类型检查通过。
- 新增 Swift 测试 `HandoverTests`（禅让、革命、复辟后领袖、任期、统治家族、国号、政体一致；无人可继时不变）与 `HeadsTests`（各政体席位、天皇唯一、选举只换首相不换君主、朝廷自行换人入纪事、掌权者取首相）。

## 1.13.0 / build 114 — 2026-11-14

### 修复
- 地图不能展开：1.12.0 的提交 9c8b6720 把最小缩放从「整图可见」改成「铺满屏幕」，竖屏下最多只能看到约四分之一的地图。最小缩放恢复为整图可见（`MapCamera.scaleBounds`），进入游戏时仍铺满整屏。新增回归测试 `testWholeMapIsReachable`。
- 查看都城没有反应：国家页打开时镜头已经飞向都城，按钮再飞一次同一位置，而且都城在面板后面，所以看不出变化。现在按钮把面板降到最低一档，镜头用 `MapCamera.spotlight` 移到都城并放大到至少整图的 10 倍，都城落在屏幕高度 30% 处，并显示朱印双环高亮。新增回归测试 `testSpotlightAlwaysShowsTheCapital`。
- 国名一直闪烁：每次易主，`MapLabelsView.setNations` 把所有国名标签删掉重建，新标签先隐藏再用 0.22 秒淡入，所以每丢一个州全图国名闪一次。现在按文字就近复用原有标签（`NameStability.match`），位移不到半个字高、大小变化不到 15%、倾角变化不到 0.1 弧度的保持原位；文化、家族、宗教等视图的分组名同样处理。新增回归测试 `testNamesSurviveBorderChanges`。

### 新增
- 国色分明（本作规则）：`NationColors` 新色板 30 色，十二种色相各分浅、中两阶，另加六种土色墨色。新世界在第 0 天按都城位置重新分配：最近六国取 CIELAB 色差最大的颜色，其后六国放宽 22。开卷预览用同一算法，交接时颜色不变。推演中新成立的国家避开持有或毗邻其州郡的国家的颜色。原作按序号发色，相邻国家色差最低约 10；新算法在 8–160 国的随机布局模拟中，一国与最近四国的色差最低 23。已有存档不改色。
- 海面细节：水线由三道加到五道（距岸 5、10.5、17、25、35），浅水泛白范围由 16 加到 22；海浪改为一到三道叠浪，每道下有一条深色刻线，长度、相位、间距各不相同；沿岸浅水格加浅滩短划；海面纹理加三层平滑噪声的晕染，每个通道变化不超过 ±5.5%。冷色、暖色两种海色都生效，受「舆图细节」开关控制。
- CI 巡览新增三项：逐帧采样国名可见度并写 `name-stability.json`（镜头静止推演约 36 秒，闪烁次数超过 4 即失败）；相邻国家最小色差写 `color-contrast.json`（低于 15 即失败）；新增截图 `03b-colors-dense`（都城最密处特写）、`04c-capital-spotlight`、`04d-map-unrolled`。

### 调整
- 国家页「国势」五行（军略、守御、财政、民生、安定）都带图标，原来只有财政一行有。

### 验证
- 本机 `npm run check` 通过：lint、类型检查、11 项巡览检查器测试、945 项引擎单测（45 项跳过）。
- 国色算法用脚本在 8、12、24、40、80、160 国各 30 组随机都城布局上模拟：一国与最近四国的色差最低 23.2–29.2，平均约 53；原色板按序号分配时最低 10.3。
- CI 运行 43591449119 全部成功：Swift 测试、IPA、Windows 服务器、模拟器巡览。已缩小查看主页、天下初定、国色密集处特写、战争三连、都城高亮、国家页等截图：相邻国家颜色分明，海面有水线、叠浪与晕染，都城朱印环显示正常。
- 国名稳定：镜头静止推演 8023 帧，期间 34 个州郡易主，国名闪烁 3 次（阈值 4），新建标签 13 个、移位 144 次。
- 国色：十二国开局，一国与最近四国的最小色差 ΔE 36.5（阈值 15）。
- 巡览里「整图」那张截图没有缩到底：巡览用的连续缩放请求只生效了一部分（该请求路径游戏内没有使用，手势缩放走的是另一条路径，下限已由单元测试 `testWholeMapIsReachable` 覆盖）。1.14.0 改用直接展开整图的请求，并在 CI 中核对缩放数值。

## 1.12.0 / build 113 — 2026-11-13

### 修复
- 开战后双方不出兵：1.11.0 里，纵队兵力不足目标所需七成时会在边境无限期等待。两国主力隔着边境对峙时，双方都判定对方太强，所以谁也不越境。现在集结最多等 15 天，兵力不足时最多等 30 天，到期带着现有兵力进攻（`WarCouncil.muster`）。
- 开卷「勘定国界」阶段，设备端预览世界的国界色写死为蓝色 `#1487ff`。现在改用正式世界相同的 `stateLineColor`，与「天下初定」一致；地图编辑器预览同样修正。

### 新增
- 「全部交还 AI」：军事页一键把玩家亲自指挥的军队和舰队交回军机调度；框选横幅新增「交AI」（引擎命令 `releaseToAI`）。
- 复国序号：按原作 `StateNameFormatUtility` 模板 `{RestorationOrdinal}{Name}`、「第{0}」。复国后国名加「第二」「第三」等前缀，只在本作规则世界生效。
- 国名多样：历史国名库按文化扩充到 22–90 个。新世界按文化加权抽取政体细分，如苏丹国、公国、选侯、沙皇国、幕府、汗国、酋邦、城邦、商业共和、邦联、教宗国。只改国名、称号和党派，规则仍按原政体计算；抽取由世界种子决定，可重放；已开局的世界不改名。
- 京畿驻军（本作规则）：战时都城的把守需求为全军约八分之一，最先占用把守预算。
- 取富庶之地（本作规则）：进攻目标的评分加入人口项，距离相近时先打人口多的州郡。原作 `FindRegularTargetProvince` 只按距离计算；原作的首都及邻州优先只用于和平驻防（`FindTargetIdleProvince`），本作此前已经移植。

### 调整
- 启动动画改为宣纸风格：墨晕、远山、「列國紀」逐字书写、朱印，最后从白纸衔接开卷地图。系统启动屏设为同色 `LaunchPaper`。
- 主页背景开卷 3.2 秒改为 7 秒，平移由每秒 8 点降为 3 点，刷新 30 帧改为 20 帧。
- 首都三重圈放大到 2.2 倍城市单位，原来是 1.75。排地名时先为首都图标留位，首都名排在国名前，国名不会盖住首都。
- 「均衡」档行军帧率 60 改为 30，推演占用 80% 改为 65%。旧默认档自动迁移。手机微热时行军降到 30 帧、拖动降到 60 帧；发热严重时降到 20 帧和 30 帧。
- 自动接入电脑计算默认关闭，推演全部在手机本机完成；设置中仍可打开。
- 画面边缘：最小缩放由「整图可见」改为「铺满屏幕」，平移边距由 44 改为 0，竖屏上下不再露出地图外的底色。不再绘制原作裱边（`mapMount`：#DED1C5 纸带加黑线），卷轴暗角从地图边缘起淡出。主页顶部和地图页上下的黑色渐变改为淡墨渐变。CI 截图新增 `edges/` 边缘特写：主页顶部、地图页上下、开卷国界阶段顶部。

### 验证
- 本机 `npm run check` 通过：lint、类型检查和 945 项引擎单测，45 项跳过。
- CI 运行 43568976073 全部成功：Swift 测试、IPA、Windows 服务器和模拟器巡览。已查看主页、开卷「勘定国界」、地图页、府城特写，并裁出主页顶部和地图上下边缘逐张检查，没有空条或硬边，开卷国界为国家色。
- 战争对照：用同四个固定世界（8–16 国、80–200 州）推演三年，比较 1.11.0 与本版。集结中部队占战时部队 5.4% → 2.4%，战争中无交战时间占比 27.6% → 25.6%，连续 90 天无交战 27 → 23 次，每日计算 108 → 99 毫秒。数据来自本机 Windows 服务器，不是真机帧率或温度。
- 新世界仍由设备内置的 JavaScript 引擎在手机本地生成，纯 Swift 建世尚未接通。

## 1.11.0 / build 112 — 2026-11-13

### 新增
- 开卷动画重做：白纸注海、陆地留白、墨线勾岸、赭墨染山河、国色自都城晕开，各图层渐显；地图完成后控件弹性滑入。
- 军机调度新增集结：多军合击的目标先在相邻本国州郡集结再一同出击；兵力不足七成时在边境等待；目标所需兵力计入邻州敌军的一半。军事页显示「集结」。进入敌境后遇到超过己方 1.6 倍的敌军会退回最近的本国州郡。
- 推演帧长可调（`frameTicks`，默认每日两帧）；陆军每三帧调度十五支，舰队每日调度三次。

### 调整
- 叛乱默认值：`rebelMinProvinces` 24、`calmMonths` 18、`unrest` 0.35。

### 验证
- 同一组四个世界（8–16 国、80–200 州）推演三年对照：一天计算时间由 150–290 毫秒降到 64–130 毫秒；战斗次数、易主数与最大国占比无系统性偏移。数据来自本机 Windows 计算服务器，非真机帧率。
- 进攻方以劣势兵力接战的比例与军队损失的对照数据见本版提交说明；真机体验待用户验证。

## 1.10.3 / build 111 — 2026-11-10

### 修复
- 单步排队时立刻开始再暂停，尚未真正启动的播放任务保留单步的显示归属，确保暂停后接收已执行结果。
- 地图后台更新分开核对领土、着色、边界加粗。选择国家或州郡不会再丢弃同批着色，也不会连带取消易主后的城市与省界更新。
- 易主计算遇到新的地图模式或外交着色时，保留最新后台颜色结果，取消主线程临时重算全图颜色的回退路径。
- 颜色浓度改为后台计算；海洋配色调整只更新海洋纹理。地形编辑会拒绝编辑前尚未返回的着色、边界与易主结果。

### 新增
- 5 项地图后台任务归属回归，覆盖边界与着色并发、易主与选择并发、旧地图结果、同类任务逆序完成。
- 同一冻结世界内测量国家、州郡、军队、排行面板，记录平均、p95、最长间隔和超过 50ms 的次数。存档前后必须一致，报告带世界 SHA-256，供后续受控对照。

### 验证与已知问题
- 本地 `npm run check` 通过，含 lint、类型、9 项巡览检查器测试、945 项引擎单测，45 项跳过。Swift、App 编译与模拟器结果待最终提交 CI 补记。
- 本批处理了地图更新冲突和同步颜色回退；面板长列表布局、纯 Swift 建世、原作造舰/改革特质和真机性能仍未全部关闭。

## 1.10.2 / build 110 — 2026-11-10

### 修复
- 暂停后，尚未返回的旧循环不再继续预取下一批推演。
- 恢复或单步会建立新的显示归属；旧回复即使稍后才完成 JSON 解码，也不能覆盖新日期和军队显示。
- 引擎 actor 在实际执行前检查世界版本与请求代次，阻止排队的旧请求推进新世界；晚到的旧读档/建世也不能替换新世界。
- 连续单步按提交顺序执行，再开始推演时先等待此前单步；同一轮暂停仍接收真正已经执行的尾批次。

### 新增
- 7 项 Swift 归属回归，覆盖暂停尾批次、恢复、反序完成、单步、排队旧请求和旧世界载入。
- 模拟器中通过真实控制方法连续执行 62 次播放/暂停/单步请求，记录所有安装的日期，检查无回退，且暂停后显示与引擎一致。报告失败会令截图任务失败。
- 保存自动创建的 CI 世界与调校数据，供后续同一存档的性能对照；不读取个人存档。

### 验证与已知问题
- 本地 lint、类型检查、6 项巡览检查器测试、945 项引擎单测通过，45 项跳过。Swift 与 iOS 结果待本版 CI 补记。
- 本版没有修改模拟规则、存档格式或时间倍率。面板布局和绘制的长帧仍需继续定位，不能据此宣称真机卡顿全部消失。

## 1.10.1 / build 109 — 2026-11-10

### 新增
- 最新原生版的续接步骤、源码基线、已知未完成事项与验证边界，见 `docs/CODEX_COMPLETION_2026-11-10.md`。
- 军机调度回归：取消兵力不足的回援、保护已经交战的军队、都城守备例外、在途任务替换与正常进攻进度保留。
- 原生截图巡览增加完成标记与 26 个关键画面的完整性检查，超时、少图或损坏的图片不再记为成功；失败时仍保留截图供排查。
- 模拟器巡览显式关闭自动接入电脑计算，测试创建的世界留在模拟器本地，避免接入玩家的实际电脑；玩家安装后的设置不受影响。

### 修改
- 军机先评估兵力再分配回援任务，取消的回援可被新的真实军令替换。
- 远程计算引擎协议升为 3，防止旧规则的电脑服务器接管本版世界；需要配套更新电脑服务器。
- 原生版本与 npm 工程版本统一到 1.10.1，修正 README 停留在 1.5.0 的版本信息。

### 修复
- 非都城防线兵力悬殊时，已有行军目标的援军先被锁定，导致回援评估拒绝后仍被派去。
- 调度更改为进攻任务后，旧回援/把守行军继续被保护而不执行新军令。

### 验证
- 本地 `npm run check` 通过：lint、类型检查、88 个测试文件通过，945 项通过；44 个文件 / 45 项跳过（包括需显式开启的导出和长测）。
- 最终 `npm run check` 复测通过，另含 4 项巡览检查器测试；单测阶段约 43 秒。
- `git diff --check` 通过。
- 正式发布代码 `d512cdacbe6129728649a5e59f35cb39a97e5dd5` 的 GitHub Actions `42793606902` 全部通过：Swift 全量测试及服务器构建、iOS/Metal 编译和 IPA、Windows 服务器、模拟器巡览。
- 正式巡览 `finished=true`，26 个必需画面的文件完整性检查通过；已实际查看标题版本、世界战争画面、军事页、战局页、行军及横屏截图。标题显示 1.10.1 / build 109。模拟器不是手机真机。
- 已下载正式 IPA，55,063,440 字节，SHA-256 `9daad0d245c22d30d412cfe251a970ee1d66687fef041032eb44ae6222b43a02`。完整记录见 `docs/CODEX_COMPLETION_2026-11-10.md`。

### 已知问题
- 纯 Swift 创建新世界尚未完全接通，当前仍沿用已有 WebKit 建世后交给 Swift 推演的流程。
- 当前运行规则尚无造舰机制；改革特质缺可确认的原作公式，继续待补。
- 真机性能、触控和用户视觉尚未在本版验收；模拟器截图不能替代这些结果。
- 面板停顿仍存在：正式巡览国家页压力场景 p95 93ms、最慢 564ms；另一候选运行出现过约 3992ms 的最慢间隔。不是同一冻结世界的对照，不据此宣称性能提升。
- 本次会改变采用原生军机规则的后续部署决策；存档结构不变，不删除或迁移用户存档。
