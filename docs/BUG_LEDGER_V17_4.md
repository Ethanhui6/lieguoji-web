# 《列国纪》v17.4.0 (Build 218) 缺陷与改造台账（#069 ～ #103）

## 一、核心痛点根治实证

| 编号 | 问题现象 | 根因定位 | 修复方案与落点 | 验收状态 |
|---|---|---|---|---|
| `#069`–`#071` | 历史事件不看地图形势、死按日历穿越弹窗 | `HistoricalEvents.tickDay` 仅校验日期与极少数布尔标记 | 引入 13 类 `EventCondition` 实时形势求值器、`obsoleteIf`/`maxYear` 淘汰与形势灵活触发窗口（`HistoricalEvents.swift:29-54,461-524,645-780`） | 待 CI `swift test` 实测 |
| `#072`–`#075`, `#100` | 九一八未占东北就弹伪满洲国；点了「是」未建国且莫名停战 | (1) 无占城/占领率条件且阻断 `allowDeadTarget`; (2) `createHistoricalPuppetState` 未吸纳宗主占领失地且未保证首州含城池致 `Founding.foundState` 静默返回空对象; (3) `PeaceBridge.advance` 无停战锁 | 新增占领 ≥55%/≥2 要城门控与 `allowDeadTarget: true`；重构 `createHistoricalPuppetState` 保证首州含城、同步城池/执政/战线并继承宗主战争；新增 `historicalWarLock` 接入 `PeaceBridge.advance`（`HistoricalEvents.swift:271-307,1706-1931`; `PeaceBridge.swift:467-490`） | 待 CI `V174OverhaulTests` 实测 |
| `#076`, `#088` | 拿破仑未打到莫斯科就触发烧城 | `HistoricalEventsCatalogV171.swift:1170` `moscow_fire_1812` 仅检查交战和 `minDay: 88` | 为 `moscow_fire_1812` 绑定占领或兵临莫斯科 1 跳内门控及 `scorch_province` 焦土算子，拆分 `russian_winter_1812` 严冬与深入俄境条件（`HistoricalEventsCatalogV171.swift:1169-1193`; `HistoricalEventsCatalog.swift:1895-1922`） | 待 CI `V174OverhaulTests` 实测 |
| `#077`, `#079`–`#084` | 淞沪会战无兵在上海；AI 要城唱空城计、围城半途撤离、后方挂机 | 开局无战略前线守军、无战前预布防与战略要城权重、无围城锁定 | 新增 4 大重点剧本开局先遣部队（驻沪十九路军等）、战前 60–90 天预布防提示、28 城 `strategicMustHold`、两栖海港集结、多线均衡、15 日后方轮换、≥45% 围城锁定（`HistoricalScenarios.swift:1607-1635`; `WarCouncil.swift:361-380,693-704,802-824`; `ArmyOrders.swift:1009-1029,1073-1089`） | 待 CI `V174OverhaulTests` 实测 |
| `#078`, `#095`–`#098` | 其余 12 剧本存在未打到目标地就触发战役/崩盘事件 | 缺少统一地理形势审计表 | 新增 `enrichSituationEvents` 覆盖 69+ 校验通过的真实事件 ID 与剧本 specId（零重复、零无效引用，静态脚本实测 271/271 通过）（`HistoricalEventsCatalog.swift:22-135`） | 静态审计已通过，待 CI `V9OverhaulTests` 实测 |
| `#090`–`#092`, `#101` | 局内无法预见事件条件进度、无法切换史实自由度、同日事件偶发覆盖 | 缺少状态快照 RPC 与 UI 面板 | 新增 `upcomingEventStatuses` / `setHistoricalFreedom` RPC、`ChronicleSheet`「风云推演台」页签（零 `.font(.system`，严守 `docs/UI_DESIGN_SPEC.md`）、`eventQueue` 与新算子中文签（`WorldSheets.swift:1017-1042,1372-1556`; `HistoricalEventModal.swift:425-456`） | 零系统字体已核验，待 CI 实测 |
| `#099` | 玩家强攻永久中立国后中立锁未解除 | `isPermanentNeutral` 删除键后回退默认名录重新返回 `true` | `setPermanentNeutral` 显式写入 `JS(false)`，`Commands.politics` 与 `forceHistoricalWar` 开战即自动解锁（`HistoricalEvents.swift:310-332,1525-1526`; `Commands.swift:75-77`） | 待 CI `V174OverhaulTests` 实测 |

## 二、自查记录
- 静态脚本 `audit_v174_events.mjs` 实测：
  - 总事件数 `271`，重复 ID `0`（提前发现并合并原重复 `moscow_fire_1812`）；
  - 全部 12 剧本 `actorSpecId`/`targetSpecId`/`effectCode` 国家引用错误 `0`；
  - 69 条 `geoRules` 键名与国家 `specId` 失配 `0`；
  - `ios-native/App/*.swift` `.font(.system` 命中 `0`。
- 同步更新 `V9OverhaulTests.swift:81-91` 注册 7 枚新算子，确保旧单测全绿。
- 实机帧率/功耗：`not measured`（本机无 macOS/iOS 编译器，Swift 编译/测试/IPA/模拟器截图由 GitHub Actions `ios-native-unsigned.yml` 执行验收）。
