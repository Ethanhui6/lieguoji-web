# Bug & Feature Audit Ledger — v17.9.0（Build 223）

## 范围
对应总计划表 `docs/ROADMAP_V17_2_TO_V17_9.md` 第八阶段（**#235 ～ #260**）：MapChart 随时接入工具链 × PNG 分色图去水印颜色聚类矢量化 × GeoJSON/SVG × 分时代自动补全引擎 × 自绘地图半透明临摹底图 × 离线热更包 CLI × 260 项总计划闭环收官。

## 本版本交付与修复清单
1. **`MapChartImporter.swift`（#235–#241 / #255 / #256）**：
   - 原生解析 MapChart 官方 `.txt` / `.json`（`groups` / `paths` / `label` / `colorHex`），内置全球与中日省区真实经纬度锚点词典；
   - 内置 8 套精选离线矢量 MapChart 模板（世界五洲、二战欧陆、东亚中华、中国省市、地中海、中东两河、新大陆、扶桑令制国）；
   - PNG/JPG RGBA 分色成图自动剥离底部 7.5% `Created with MapChart` 水印横幅与外圈白边 + 边框采样海洋掩膜 + 感知颜色聚类 + `healOwnerGrid` 3×3 抗锯齿细缝与孤点自愈；
   - 支持通用 GeoJSON（`FeatureCollection`）与 SVG `<path>` 政区直接导入，支持双向导出 `.txt` 与确定性 FNV64 校验和。
2. **`EraAutoCompleter.swift`（#242–#246 / #255）**：
   - 10 档历史时代预设覆盖七阶时代，按时代自动补全真实中文国号、政体、文化、宗教、州郡多民族占比、六大国家大战略、军事学说与真实都城；
   - 一键编译为可执行 `HistoricalScenario` 并支持 `.lieguoji` 剧本分享包 JSON 导出。
3. **`MapChartImportSheet.swift` & `TitleViews.swift` & `MapEditor.swift`（#247–#249）**：
   - 三步宋韵宣纸接入向导（严格遵循 `docs/UI_DESIGN_SPEC.md`，零 `.font(.system)`），接入「新世界」建世入口与「自绘地图 2.0」顶栏；
   - 「自绘地图 2.0」新增半透明参考临摹底图叠层（透明度 12%–82% 滑条、一键显隐与清除，不拦截画笔触控）。
4. **`scripts/mapchart_to_atlas.py` & `docs/MAPCHART_IMPORT_GUIDE.md` & `V179OverhaulTests.swift`（#254 / #258 / #259）**：
   - 零依赖 Python 3 离线编译 CLI；完整中文创作指南；5 组确定性单测并同步修复 `V176OverhaulTests.swift` 与 `V178OverhaulTests.swift` 的 Linux Swift 5.10 编译兼容性。
