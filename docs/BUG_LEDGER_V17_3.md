# 列国纪 v17.3.0（Build 217）实证整改台账

| 项目 | 根因位置 | 修复落地 | 验证方式 |
|---|---|---|---|
| 六大地形格局海平面基准偏低（v17.2.0 `core-linux` 21 处 `landRatio` 断言失败） | `ios-native/Core/Sources/LieguojiCore/Terrain.swift:559-773`（公式未加 `20.0` 海平面偏置，且 `archipelago` 岛弧粘连、`twinStrait` 外海边界偏宽） | 全面以 `h = 20.0` 为海平面基准重构六大格局高程场；`archipelago` 改用 6×4 波状岛弧网格+清晰岛间航道；`twinStrait` 改用有界东西双洲+蜿蜒中峡与两座咽喉岛 | 本地 Node 12–37 种子仿真全绿 + GitHub Actions `core-linux` `swift test` |
| 选图页预览点一下卡顿等待 | `ios-native/Core/Sources/LieguojiCore/Preview.swift:524-588` 每次点击同步重算地形+去礁+水文+完整 `Regions.partition`+重建 `CellPicker` | 新增 `PixelIndexCache`、`Terrain/Hydrology LRU(16)`、`Political LRU(16)`、两阶段渐进管线（`fastPreviewStage1` / `exactPoliticalStage2`）、80ms 防抖与后台 2 种子预摇队列；自绘编辑器复用 `PreviewWorld.cachedHeights` | `V173OverhaulTests.testTwoStagePreviewPipelineAndLRUCaches` + CI 模拟器截图 |
| 新世界页面风格陈旧、控件不齐、匿名元组风险与残余系统字体 | `ios-native/App/TitleViews.swift:592-1266`、`ios-native/App/HistoricalWorkshopViews.swift:221-418,1174`、`ios-native/App/PaperControls.swift:72-174` | 严格对照 `docs/UI_DESIGN_SPEC.md` 全面重做宋韵三段切换器、鎏金细丝卷轴画框、三态预览胶囊、全屏捏合详览、山河种子簿、两道折栏、底部固定操作坞、横屏/iPad 双栏布局、12 部历史剧本按时代分卷、工坊 MapChart 入口卡、16 枚新工笔图标，并清零全部 `.font(.system)` | 全仓静态扫描零 `.font(.system)` + `npm run check` + CI Xcode Archive & Simulator Tour |
