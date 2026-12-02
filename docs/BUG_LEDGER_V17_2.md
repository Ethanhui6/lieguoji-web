# 列国纪 v17.2.0 (Build 216) 真实树状水系 × 四大地形纠偏 × 制图笔刷实证台账

本台账按实证规范记录 v17.2.0（Build 216）全部代码改动、路径与行号。未在真机/Instruments 采样的耗时与帧率数值标注 `not measured`。

---

## 一、真实树状流域水系与历史水系扩容（#001 ～ #017）

1. **Priority-Flood + 融雪汇流 + Strahler 分级树状支流 + 湖泊**
   - `ios-native/Core/Sources/LieguojiCore/Climate.swift:241-555`：新增 `Climate.RiverBranch`、`Climate.LakeCluster`、`Climate.Hydrology` 与 `Climate.realisticHydrology(...)`；保留原有 `Climate.rivers(...)` 与 `Climate.surface(...)` 逐字节兼容全部网页对照 Golden Tests。
2. **幂律河宽、切线汇口、坡度曲流、三角洲、湖面与文化命名**
   - `ios-native/Core/Sources/LieguojiCore/CreationMap.swift:40-69, 360-690, 728-743`：新增 `CreationMap.buildRealisticRivers(...)` 与 `CreationMap.nameRealisticRivers(...)`，支持支流 30°–55° 切线顺流汇入、$w \propto Q^{0.45}$ 幂律渐宽、平原 S 弯与山地峡谷区分、沿海大河三角洲双侧分汊、有机闭合湖泊水带以及文化绑定江河名册。
3. **河流急弯防翻转 & 四季河流水色流转**
   - `ios-native/Core/Sources/LieguojiCore/MapLayers.swift:252-270`：`stylizedRiverMesh` 新增急弯交叉翻转保护。
   - `ios-native/Render/MapRenderer.swift:2222-2244`：利用 CPU 预计算 `u.seasonWeights` 驱动江河春汛/夏盛/秋澄/冬寒水色微调（零片元额外开销）。
4. **冲积肥沃度与大河渡河天险防御**
   - `ios-native/Core/Sources/LieguojiCore/NativeCreation.swift:17-20, 93-96, 177-266`：新增 `NativeCreation.Options.realisticGeography`（默认 `false` 保护 Golden Tests，`GameModel.swift:4033` 对移动端新世界默认开启 `true`）；大河沿线州郡挂载 `hasMajorRiver` / `riverName` / `riverOrder`、提升冲积人口/粮产并增加守险值。
   - `ios-native/Core/Sources/LieguojiCore/CombatReader.swift:69-80`：在 `Regimes.enabled` 下为 `hasMajorRiver` 州郡启用大河渡河防御加成，并随军备科技工程架桥部分抵消。
5. **历史真实水系加密与谷底贴合**
   - `ios-native/Core/Sources/LieguojiCore/HistoricalGeography.swift:295-380, 489-545`：真实水系由 68 条扩充至 94 条（新增 26 条东亚/欧洲/美洲/南亚核心干支流），新增 `valleySnap` 谷底高程微调与 Tier-3 大江入海口三角洲分汊。

---

## 二、四大山河格局彻底纠偏与高密网格修复（#018 ～ #030）

1. **空间哈希 $O(1)$ 查询 + 20K/60K/120K 密度自适应 + 六大格局 + 后验质检**
   - `ios-native/Core/Sources/LieguojiCore/Terrain.swift:279-670`：新增 `TerrainGenerator.ValidationStats`、`SpatialHash`、`validate(graph:heights:template:)` 与 `generateRealistic(graph:seed:template:)`；保留 `TerrainGenerator.generate(...)` 供 `TerrainTests` / `NativeCreationTests` 零回归对照。彻底重写 `pangea`、`continents`、`archipelago`、`highIsland` 并新增 `inlandSea`（内海环陆）、`twinStrait`（双陆夹峡）。
2. **预览缩略图与缩略图图标同步升级**
   - `ios-native/Core/Sources/LieguojiCore/Preview.swift:34-46, 415-430, 533, 602-720`：`exactStandardThumbnail` 接入 `generateRealistic` 并光栅化真实分支河流与湖泊；`PreviewWorld.terrain` 为自绘地图实时生成树状河流网格。
   - `ios-native/App/LieguojiApp.swift:151-155`、`ios-native/App/TitleViews.swift:698-706, 1409-1440`、`ios-native/App/GameModel.swift:1201, 4033`：同步接入六大格局与新版有机海岸缩略图。

---

## 三、自绘地图 3 枚专业级舆图笔刷（#031 ～ #033）

- `ios-native/App/MapEditor.swift:24-100, 266-445, 612, 1814`：新增「分支河流笔（`.river`）」「地质山脊笔（`.ridge`）」「雕岸笔（`.coast`）」，自绘地图重置模板同步切换至 `generateRealistic`。
- `ios-native/App/InkIcons.swift:25-28, 99-101, 374-386, 463-482`：新增 `.river` / `.ridge` / `.coast` 三枚规范 1.5pt 手绘矢量图标。

---

## 四、文档规范、单元测试与核验说明（#034 ～ #035）

- 新增 `docs/ROADMAP_V17_2_TO_V17_9.md`（260 项全局计划表），重写 `docs/UI_DESIGN_SPEC.md`（V17.2+ 7 张权威速查总表与 10 条审查铁律），更新 `AGENTS.md` 强制引用 UI 规范。
- 新增 `ios-native/Core/Tests/LieguojiCoreTests/V172OverhaulTests.swift` 覆盖六大地形格局质检、树状水系干支流、真实地理建世与历史水系扩容。
- 实机端到端生成耗时与渲染帧率：`not measured`（本地 Windows 无真机 Xcode Instruments，由 GitHub Actions macOS 跑全量 `swift test`、Xcode 构建与模拟器截图验证）。
