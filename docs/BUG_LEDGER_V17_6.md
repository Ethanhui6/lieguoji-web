# 《列国纪》v17.6.0 (Build 220) 古典剧本全量增量与多民族/七时代/大战略核验台账（#142 ～ #176）

## 一、实证清单

| 模块 | 落点文件与行号 | 实证结果 |
|---|---|---|
| 6 部古典/近代事件扩容（+66 条） | `ios-native/Core/Sources/LieguojiCore/HistoricalEventsCatalogV176.swift`, `HistoricalEventsCatalog.swift:18` | 全 12 剧本事件库 `343 → 409` 条（每部 ≥22 条），脚本实测 `dupIds=0`、`badRefs=0`、`badArts=0`、未知算子 `0` |
| 古典名将谱扩充（+30 名将） | `ios-native/Core/Sources/LieguojiCore/HistoricalRoster.swift:1525-2855` | 实测纯 notables：`zhanguo_260bce` 34、`sanguo_208` 46、`tang_755` 25、`song_jin_1142` 29、`sengoku_1560` 63、`napoleon_1812` 38 |
| 州郡多民族与治边三策 | `ios-native/Core/Sources/LieguojiCore/Demographics.swift`, `WorldDepth.swift:107`, `Commands.swift:225`, `ProvinceSheet.swift:603-671` | 异民族税赋/征兵/民心实时折算 + 怀柔自治/文化融合/移民实边三策 + 季步进同化 |
| 七阶时代锁 / 六大战略 / 42 名城地标 / 双轨纪年 / 严冬断粮 / 地形矩阵 / 附庸交互 / 防撞色 / 编年史归档 | `ios-native/Core/Sources/LieguojiCore/HistoricalDepthV176.swift`, `Custom.swift:380-420,1049`, `RunWindow.swift:288-302`, `NationInfo.swift:395-405`, `Service.swift:930-955`, `HistoricalEvents.swift:1915`, `NationSheet.swift:1036-1086` | 严守 `docs/UI_DESIGN_SPEC.md` 宣纸规范，`system_font_hits=0`；全部新规则仅在 `UnitKinds.enabled && r.regimes.enabled` 生效 |
| 自动化测试套件 | `ios-native/Core/Tests/LieguojiCoreTests/V176OverhaulTests.swift` | 覆盖 409 事件、7 时代、双轨纪年、42 名城、多民族演进、大战略、地形适配、防撞色与古典名将规模；待 CI `swift test` 实测 |

## 二、未实测项标注
- 实机 FPS、10 年真机无人观察长跑耗电与内存曲线：`not measured`（核心单测、无签 IPA 与模拟器截图由 GitHub Actions `ios-native-unsigned.yml` 验收）。
