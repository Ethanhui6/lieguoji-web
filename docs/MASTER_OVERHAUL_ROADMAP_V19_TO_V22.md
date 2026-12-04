# 《列国纪》长期架构重构与 2GB+ 内容更新执行总路线图（v19.0 → v22.0）

> **已确认技术与产品拍板（2026-12-03）**：
> 1. **技术栈路线（选项 A）**：保持 **Swift + Metal** 原生 iOS 栈不换语言，按 M0 → M3 原地将 `LieguojiCore` 的 4,850 处 `class JS` 动态字典重铸为原生 Swift `struct`/SoA，并精简 Metal 与拆解巨石文件。
> 2. **算力定位（同意）**：默认回归**纯本机确定性推演（0ms 零卡顿，对标《文明时代》架构）**；3 Mbps 云服退出默认单机推流，转型为存档同步、工坊与资产分发中心。
> 3. **2GB+ 内容包托管（对象存储 CDN 优先）**：全部 6 大模块化 `.lgjpack` 资产包（净压缩体量 ~2.35 GB，零水分）优先托管在 **腾讯云 COS / Cloudflare R2 对象存储 CDN**（通过 `LGJ_ASSET_CDN_BASE` 与 `CloudConfig.assetCDNBase` 下发），彻底绕开 GitHub 慢速限流。

---

## 阶段总览与里程碑进度

- [x] **M0（v19.0.0 · Build 227）—— 紧急止血、回归原作逻辑与 8 大肉眼痛点清零**
  - [x] `M0-01` 默认切回纯本机原生算力（`autoRemote` 独立 v19 键默认 `false`），告别 3Mbps 云服整形拖累
  - [x] `M0-02` 地图生成回归原作 FMS Voronoi BFS 构造配方（废除对称椭圆与 6×4 规则网格，支持 6 大格局 × 60K/120K 密度自适应）
  - [x] `M0-03` 统一全剧本精致圆形城标（消除方/圆割裂）并提高显现缩放门槛（州治 `scale >= 2.05`、郡县 `>= 3.20`、要塞/港口 `>= 2.10`），远中景不挡视角
  - [x] `M0-04` 根治地图名字闪烁（切断移动军队每帧参与排版重算 + `preferredAnchors` 持久化方位记忆 + 平滑 Alpha 过渡 + 预热前 72 城字形）
  - [x] `M0-05` 全 12 剧本真实历史政权国名大清扫（日本回归「大日本帝国」、美国回归「美利坚合众国」、苏联/伪满洲国/阿拔斯王朝/西德/波兰/南斯拉夫/巴西全线归位）+ 解除历史剧本僵化州数限制
  - [x] `M0-06` 事件引擎新增 `.allOf` 严格与条件与 `TriggerKind` 三类分层，收紧伪满洲国（须实质占领东北 ≥78% 且控 ≥2 核心枢纽，或东北彻底覆灭）及长城/南京/武汉/新加坡/意大利/波茨坦门禁
  - [x] `M0-07` 剧本加载过渡页去 30Hz 空转并升级为宋韵「卷首史话」（展示历史背景、核心脉络与主要势力导览）
  - [x] `M0-08` 地图视觉动效做减法（新增默认开启的「精简地图动效（高帧清雅）」与默认静海开关）+ 接入对象存储 CDN（COS/R2）优先托管通道

- [x] **M1（v20.0.0 · Build 228）—— 引擎换心手术：热路径加速、GPU 实例化与巨石拆解**
  - [x] `M1-01` 建立 `LieguojiBench` 离线确定性压测与分段耗时基线表（接入 CI Release 实测对照）
  - [x] `M1-02` 热路径全面迁入 `WorldSoA` / 批处理结构体与 O(1) 缓存（`CombatReader.protruding`、`ArmyOrders`、`WarCouncil`、`ForceMotion.NationSpeedContext`、`War26.compositePowerBatch`、`NativeView.gameState`、`Daily.economy`、`NationalSpirits`、`Offices`、`RunWindow.advance`；冷路径保留 `JS` 存档与 Golden 100% 兼容）
  - [x] `M1-03` 军队/舰队 Metal 管线升级 64B `SpriteInstance` 纯 GPU Instanced 硬件实例化（CPU→GPU 带宽直降 6×）并清除无效 `armyObstacles` 逐帧投影循环
  - [x] `M1-04` 首批巨石单文件拆解落地（`MapShaders.swift`、`AppTheme.swift`、`ReleaseNotesSheet.swift`、`HistoricalScenarioBriefings.swift`；其余剧本数据表留待 M2/M3 外部化）
  - [x] `M1-05` 收敛纯数据 `EngineCommand` / `EngineSnapshot` / `EngineBoundaryEnvelope` 强类型边界（`EngineBoundary.swift`）

- [x] **M2（v21.0.0 · Build 229）—— 剧本「真实行政区划拓扑制」与策略平衡深化**
  - [x] `M2-01` 历史剧本彻底脱离随机 Voronoi 重切，全面落地三层真实历史行政区划锚定拓扑引擎（`AuthoredProvinceTopology`：都城/战略枢纽/时代府州 + 历史行政大区 2.8× 边界阻力 + 硬锚点 1e12 防吞并 + 960/2400/4800 上限解锁 + 直绑城名坐标，覆盖全 12 部官方剧本）
  - [x] `M2-02` 深度事件引擎 v2（全库 435+ 事件三色 DFS DAG 静态校验 + 外部 JSON 脚本化热更与环路原子拒收 + 量化进度与分层筛选升级版「史记 · 风云推演台」）
  - [x] `M2-03` 战争、补给、外交、和约与 AI 平衡大修（战后单州内陆孤岛治愈、无锁定僵尸战月度收敛、多线濒溃敌国集火收尾与防蛇形冒进、`ScenarioBalanceAuditor` + `LieguojiBench --audit-scenarios` CI 自动化多剧本平衡回归）

- [x] **M3（v22.0.0 · Build 230）—— 2.2 GB+ 零水分模块化内容资料片、对象存储 CDN 管线与 16+ 史诗剧本扩容**
  - [x] `M3-01` 搭建零依赖独立 `asset-pipeline/` 自动化质检与分发管线（Magic Bytes / ≤94 MiB 分片 / 事件 DAG / 剧本 Schema / SHA-256 清单 / 纯 Node AWS SigV4 腾讯云 COS & Cloudflare R2 增量上传 + 单元测试），对接平台服 `LGJ_ASSET_CDN_BASE`
  - [x] `M3-02` 实装 4 部全新旗舰史诗剧本（布匿战争 218BCE / 十字军东征 1187 / 明清易代 1644 / 普法战争 1870，连同 12 核心剧本共 16 部内置）+ `synthesizeAnchorOwnerMask` 自动行政拓扑 + 外部 JSON 热更剧本引擎（HotPack v15 首批上线第 17 部热更剧本《查士丁尼中兴 533》）+ 零依赖多时代高速百科索引 `EncyclopediaIndex`
  - [x] `M3-03` 实装 24 条资料片专属事件 + HotPack v15 外部 DAG 事件热更直挂（全库 459+ 事件 0 错误 0 警告）+ 全套 2.22 GB 模块化高精资产（60K/120K 拓扑、25.6K 地形瓦片、7,289+ 纯中文城池与名将大典、84 套时代兵模、52 幅事件画卷、48 名将肖像、24 首交响 + 49 拟音）+ App 端单模块精准释放空间管理面板

- [x] **M3+（v23.0.0 · Build 231）—— 24 部全史诗剧本满配 × 跨时代古今地名 × 局内宋韵史典速查 × 广州 2.07 GB 专线闭环**
  - [x] `M3+-01` 补全 8 大旗舰历史剧本（春秋前632 / 汉武前133 / 五代936 / 鸦片1840 / 甲午1894 / 北伐1927 / 解放战争1946 / 古巴导弹危机1962），内置官方剧本正式达成完整 **24 部**（叠加 HotPack 热更 25+ 部），新增 40 条深度 DAG 事件（全库 **499+ 条事件 0 错误 0 警告**）与 8 份宋韵卷首史话
  - [x] `M3+-02` 新建纯值类型跨时代古今地名映射引擎 `EraCityNameResolver`（60+ 座千年名城按剧本年代自动映射真城名并接入 `EncyclopediaIndex` 双向别名检索）
  - [x] `M3+-03` 严格按 `UI_DESIGN_SPEC.md` 在「史记」抽屉实装「史典速查」全典离线搜索页签 + 消除 `HistoricalEvents.tickDay` 逐日事件字典拷贝热路径开销 + 2.07 GB 全量 306 项资源上线广州服直连专线
