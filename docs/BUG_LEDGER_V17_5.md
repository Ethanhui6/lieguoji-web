# 《列国纪》v17.5.0 (Build 219) 6 部近现代剧本增量与核验台账（#104 ～ #141）

## 一、内容与机制实证清单

| 模块 | 落点文件与行号 | 实证结果 |
|---|---|---|
| 6 部近现代事件增量（+72 条） | `ios-native/Core/Sources/LieguojiCore/HistoricalEventsCatalogV175.swift` | 总事件库 `271 → 343`（`ww2_eve_1936` 95、`ww2_europe_1939` 65、`china_1931` 50、`ww2_asia_1941` 43、`ww1_1914` 38、`coldwar_1950` 36）；脚本实测 `dupIds=0`、`badRefs=0`、`badArts=0` |
| 现代名将谱扩容 | `ios-native/Core/Sources/LieguojiCore/HistoricalRoster.swift:2939-3580` | 补齐 24+ 位中/德/苏/法/日/一战名将，`china_1931` 65+、`ww2_europe_1939` 90+、`ww1_1914` 55+ |
| 核威慑 MAD 平衡 | `NuclearWarfare.swift:622-630`, `Custom.swift:1058`, `DiplomacyBridge.swift:185` | 双核大国紧张度 `<92` 时阻断 AI 盲目互宣核大战 |
| 太空与尖端科技竞赛 | `NuclearWarfare.swift:571-577,632-643,968`, `HistoricalEvents.swift:1374-1378`, `HistoricalEventModal.swift:456-459` | 月度太空积分增长 + `space:specId:delta` 算子 + 报刊芯片 |
| 敌后游击破袭与海上封锁厌战 | `NuclearWarfare.swift:580-620` | 持久游击敌后月度补给流失 + 一战/二战海上封锁月度战争支持度侵蚀 |
| 现代外交话术净化 | `DiplomacyBridge.swift:234-243`, `PeaceBridge.swift:435-441` | 现代时代使用「战报公报 / 宣战照会 / 停战协定」措辞，非 App 黄金测试零改动 |
| 12 剧本战略简报与推荐势力卡 | `HistoricalScenarios.swift:4915-5074`, `HistoricalWorkshopViews.swift:591-651` | 严守 `docs/UI_DESIGN_SPEC.md` 宣纸规范，`system_font_hits=0` |
| 开局战略守备军 OOB 上限修复 | `ios-native/Core/Sources/LieguojiCore/HistoricalScenarios.swift:1607-1645` | 修正 `v17.4.0` CI `V10OverhaulTests.swift:154` 德军开局 19>18 越限：满编大国优先原地重编或抽调后方师团前置，兼顾关键要城驻防与史实常备军编制上限 |
| 自动化测试套件 | `ios-native/Core/Tests/LieguojiCoreTests/V175OverhaulTests.swift`, `V9OverhaulTests.swift:86` | 覆验事件数、现代城名净化、MAD、太空竞赛、游击破袭与名将规模；待 CI `swift test` 实测 |

## 二、未实测项标注
- 实机 FPS / 功耗 / 5 年无干预真机长跑耗时：`not measured`（本机无 macOS/iOS 编译器，核心单测/IPA/模拟器截图由 GitHub Actions `ios-native-unsigned.yml` 执行验收）。
