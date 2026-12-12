# 列国纪 UI / UX 3.2「金线卷首」统一视觉与 60fps 动效规范（V39.3.5+ 现行标准）

> **强制适用范围**：本规范与仓库根目录 [DESIGN.md](../DESIGN.md)（`Gilt Frontispiece` 含 `## Project overrides`）及 `ios-native/App/{GiltTokens,GiltMotion,GiltComponents}.swift` 互为唯一真相源，全面取代旧版混合宣纸/大胶囊规范，适用于《列国纪》全部页面、开屏、标题页、剧本馆、工坊、抽屉、弹窗与地图浮条。

---

## 一、核心升级理念：金线卷首（Gilt Frontispiece）唯一视觉与交互秩序

1. **双外观语义自适应（统一定义于 `GiltTokens.Palette`，`AppTheme` 仅做兼容转发）**：
   - **金线宣卷（`vellum` · Light 默认）**：`#FFFFFF` 书页纯卡 / `#F8F8F6` 栏底与抽屉底纸 / `#3A3F42` 印刷柔炭墨 / `#6F7578` 次墨 / `#9C9FA0` 弱墨 / `#E3E2DD` 1pt 分割线 / `#C8BB93` 1pt 淡金纯线徽章与发丝装饰 / `#A8996A` 深哑金刻线 / `#62A5C0` 交互青（小字用高对比 `#2E6A83`）/ `#F3ECD3` 淡金荧光底晕。
   - **青岩金卷（`obsidian` · Dark 夜间观战）**：`#141516` 纯暗书页 / `#1B1C1D` 暗栏 / `#E6E4DE` 暖象牙墨 / `#2C2D2E` 细线 / `#A99C74` 暗淡金线 / `#7DBAD3` 暗交互青，叠加 **`Obsidian Mist` 地图玻璃浮条**（零脏黑投影、`0.9pt` 方向高光描边）。
   - 切换外观时自动激活 `InkSpreadShape` 120Hz 墨滴破屏涟漪过渡与轻柔触觉反馈（尊重 `accessibilityReduceMotion`）。
2. **战棋语义克制补充**：牛血暗朱砂 `Theme.seal`（`#8A2B26` / `#C45A50`）仅承载战事预警、宣战、撤退与高危破坏操作，克制青玉 `Theme.jade`（`#2F5D4E` / `#66A891`）承载和平/通航；**淡金严格只画 1pt 细线、盾徽与 2pt 进度刻线，绝不填实为按钮背景或投影**。
3. **统一干练建筑圆角（告别满屏大胶囊与 20pt 浮岛）**：
   - 芯片 / 金线重点卡 / 分段滑块：`4pt`（`GiltTokens.Radius.chip` / `card`）；
   - 批注便签 / 输入框 / 按钮 / 开关：`6pt`（`GiltTokens.Radius.note` / `control`）；
   - 地图悬浮顶栏、底栏、微操条、横屏侧轨、图层盘：`8pt`（`GiltTokens.Radius.hud`）；
   - 底部抽屉与横屏侧栏外缘：`18pt`（`GiltTokens.Radius.sheet`）；严禁卡片嵌套卡片、严禁每页顶部左盾右印双标叠压。
4. **全站 60fps 物理弹簧与自动触觉（`GiltMotion` + `GiltSpringButtonStyle`）**：
   - 全站按钮统一使用 `.giltStandard` / `.giltPrimary` / `.giltRow` / `.giltSubtle`（`PressStyle` 已桥接至此），彻底清除无手感的 `.buttonStyle(.plain)`；
   - 页内前后推进统一采用 `GiltTransitions.pageSlide(backward:)` + `GiltMotion.pagePush`，抽屉切档位自动触发 `GiltHaptics.shared.detent()`；
   - 高危确认动作优先使用 `GiltHoldConfirmButton`（长按蓄力防误触），档案列表支持 `GiltSwipeRow` 弹性侧滑操作。

---

## 二、核心语义 Token（唯一定义于 `ios-native/App/GiltTokens.swift`）

| 语义角色 | Swift Token | 方案 A · 金线宣卷（Light） | 方案 B · 青岩金卷（Dark） |
|---|---|---|---|
| **书页纯卡面** | `GiltTokens.Palette.canvas` (`Theme.folioSurface`) | `#FFFFFF` 素白 | `#141516` 深岩 |
| **抽屉与栏底** | `GiltTokens.Palette.bar` (`Theme.paper`) | `#F8F8F6` 栏白 | `#1B1C1D` 暗栏 |
| **浅阶纸衬** | `GiltTokens.Palette.surfaceRaised` (`Theme.paperLight`) | `#FCFCFA` 浅纸 | `#18191B` 暗衬 |
| **次级凹槽底** | `GiltTokens.Palette.wash` (`Theme.wash`) | `#F2F1EC` 浅绢 | `#222426` 深槽 |
| **地图悬浮玻璃** | `GiltTokens.Palette.hudSurface` (`Theme.cloudGlass`) | 素白 `88%` + `.ultraThinMaterial` | 深岩 `82%` + `.ultraThinMaterial` |
| **主 / 副 / 弱墨** | `ink` / `secondary` / `tertiary` | `#3A3F42` / `#6F7578` / `#9C9FA0` | `#E6E4DE` / `#A4A6A4` / `#6E7172` |
| **1pt 发丝线 / 淡金线** | `hairline` / `gold` / `goldDeep` | `#E3E2DD` / `#C8BB93` / `#A8996A` | `#2C2D2E` / `#A99C74` / `#C8BB93` |
| **交互青 / 高对比青字** | `teal` / `tealInk` / `mark` | `#62A5C0` / `#2E6A83` / `#F3ECD3` | `#7DBAD3` / `#8AC6DF` / `#3A3524` |
| **战棋语义色** | `cinnabar` (`Theme.seal`) / `celadon` (`Theme.jade`) | `#8A2B26` / `#2F5D4E` | `#C45A50` / `#66A891` |
| **强调底前景色** | `onAccent` (`Theme.onAccent`) | `#FBF9F4` 暖象牙（恒定高对比） | `#FBF9F4` 暖象牙（恒定高对比） |
| **环境轻影** | `shadowSoft` / `shadowLift` | 柔雾黑 `4.5%` / `7.5%` | `0%`（深色严格零脏影） |

---

## 三、交互与门禁铁律

1. 【全站纯楷】`ios-native/App` 严禁 `.font(.system(...))`，一律使用 `Theme.*`。
2. 【Token 唯一】非 `AppTheme.swift` 严禁新增裸 `Color.*` 或内联 RGB；彩色/深色底面文字一律使用 `Theme.onAccent`，禁止混用会随暗色反转的 `Theme.paperLight`。
3. 【同心连续圆角】严禁内层圆角 ≥ 外层圆角 − 内边距；统一 `style: .continuous`。
4. 【单层光学材质】悬浮舱走 `.glass(_:)` 或 `CloudFloatingDeck`，内容组走 `FolioCard` / `Group2`。
5. 【长按按住拖选】地图长按采用 6 扇区拇指防遮挡连续拖拽径向轮盘（`began → changed → ended`），松手即发、死区取消、轻按原地松手驻留点选。
6. 【剧本冻结精修】主剧本馆默认聚焦最初 12 部基础经典，其余 26 部收入折叠归档区，严禁盲目堆砌未打磨新剧本。
7. 【确定性隔离】`LieguojiCore` 新规则严守 `UnitKinds.enabled && r.regimes.enabled.isTruthy`，零破坏 Golden Tests。
8. 【门禁闭环】每次提交须通过 `node scripts/check-quality-gates.mjs --strict-colors`、仓库 lint/typecheck 与 GitHub Actions 全量测试验收。

## 39.5 版原生界面与动效约定

沿用卷首、舆图、原字库、章印、军标与面板中的操作。网页动效样例仅用于比较手势，视觉验收请对照同一设备、场景和缩放下的 iOS 实机或模拟器画面。不要用网页样例替换原生视图。

- 界面设烟墨金、白纸金线、青碧舆图与跟随系统。切换保留原有深浅色选择、当前世界与页面位置。采用 [Stringers 墨滴展开](https://stringers.io/motion/?m=ink-drop-circular-theme-flip) 的局部扩散思路，约 420 毫秒，连续选择以最后一次为准。开启减弱动态效果时短淡化。地图可独立切换彩色势力和青绿山水，保持镜头不动。
- 保留原有可调大小的军标。同国近邻可以在远景聚合显示，放大后展开，渲染层不可修改兵力或部队归属。
- 国家、军务、外交使用底部抽屉。参考 [多档拖动](https://stringers.io/motion/?m=multi-detent-spring-sheet) 和 [弹性接续](https://stringers.io/motion/?m=split-screen-elastic-sheet)，检查分档、下钻、返回、旋转和连续点击。不得牺牲查看地图、国家详情、外交关系和调度部队的能力。
- 储存管理应能列出存档、地图档位和剧本用量。清理时要说明受保护内容。真实历史和架空演义从剧本开局选择，是否亲自抉择单独设置。
