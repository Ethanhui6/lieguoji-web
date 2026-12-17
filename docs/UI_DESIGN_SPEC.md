# 列国纪 UI / UX 统一视觉与 60fps 动效规范（V40.4+ 三主题现行标准）

> **强制适用范围**：本规范与仓库根目录 [DESIGN.md](../DESIGN.md)（`Brass Fretlight`）及 `ios-native/App/{GiltTokens,AppTheme,GiltMotion,GiltComponents}.swift` 互为唯一真相源，适用于《列国纪》全部页面、开屏、标题页、剧本馆、工坊、行宫、抽屉、弹窗与地图浮条。

---

## 一、核心升级理念：三套主题与高对比秩序

1. **三套外观语义自适应（统一定义于 `GiltTokens.Palette`，`AppTheme` 仅做兼容转发）**：
   - **烟墨金（`obsidian` · 全新安装默认暗色）**：`#0D0E10` 玄石画布 / `#121315` 栏底 / `#18191C` 浮卡 / `#212226` 凹槽 / `#F4F2EE` 暖象牙主墨 / `#A9A8A6` 次墨 / `#2F3136` 1pt 细线 / `#DDB45E` 香槟锻金主行动色（配 `#1A1205` 深墨字）/ `#EA7460` 战火朱锈 / `#5DBCB1` 天青玉。
   - **白纸金线（`vellum` · 暖宣日间明调）**：`#F6F1E8` 暖宣画布 / `#FBF8F2` 栏底 / `#FFFFFF` 浮卡 / `#EDE6DA` 凹槽 / `#1A1612` 松烟主墨 / `#6B6358` 次墨 / `#DDD5C7` 1pt 细线 / `#C98C22` 暖金主行动色 / `#9E3629` 暗朱砂 / `#266664` 青玉。
   - **青碧舆图（`atlas` · 淡青舆图明调）**：`#F7FBFA` 淡青纸面 / `#E8F3F0` 栏底 / `#FFFFFF` 浮卡 / `#D9EEE8` 凹槽 / `#153735` 黛青主墨 / `#3F615C` 次墨 / `#BBD4CE` 1pt 细线 / `#7ADAC1` 碧色主行动色 / `#1D645D` 碧玉。
   - 另支持 **跟随系统（`system`）**，通过窗口级 `GameAppearanceTrait` 驱动 SwiftUI 与 UIKit 离线渲染器同步切换；常规切肤由触点激活 **1.0 秒** 墨滴扩散过渡，开启减弱动态效果时为 **0.14 秒** 短淡出（实值以 `AppearanceTransition.swift` 为准）。
2. **四类实底文字对比铁律与验算口径（三套主题常规文字合成 ≥ 4.5∶1，大字 ≥ 3∶1）**：
   - **纯色恒深底**（`Theme.commandSurface`、`GiltTokens.Palette.mapScrim`、史画暗角与无图兜底）→ 一律用 **`Theme.onAccent`**（恒暖象牙 `#FBF8F2`，6.98–17.5∶1）。图片文字须分别验收亮图、暗图与无图兜底三态。
   - **纯色主金与金属渐变底**（`Theme.amber`、`goldMetallicGradient`）→ 一律用 **`Theme.amberInk`**（恒深墨 `#1A1205`，永不用白字压金色）：纯 `amber` 为 6.40–11.14∶1；渐变按钮须核查字下**最亮与最暗两端**，`goldMetallicGradient` 专用高光/暗部端色在三主题全区间均为 5.47–13.20∶1（烟墨金 6.86–12.17∶1、白纸金线 5.47–9.28∶1、青碧舆图 8.47–13.20∶1）。
   - **主题自适应实心语义底**（`Theme.seal` / `Theme.danger` / `Theme.jade` / `Theme.tealInk`）→ 一律用 **`Theme.onSemanticFill`**（浅色/青碧 `#FBF8F2`，深色烟墨金自动切 `#1A1205`，九组不透明底 5.30–11.28∶1；`cinnabarGradient` 92% 末段合成亦 ≥ 5.54∶1）。
   - **半透明底与禁用态**：半透明层必须按其下方真实底色（`surfaceRaised` / `canvas`）做 Alpha 合成后再核对比度，禁止通过压低彩色按钮透明度（如 `seal.opacity(0.36/0.72)`）表达进行中或禁用态；**进行中**应保持清晰进度条与高对比文字，**禁用态**统一用中性凹槽底 `Theme.wash` + 次墨 `Theme.ink2` + `Theme.hairline` 轮廓（三主题 4.77–6.67∶1）。
   - **自选任意色**（如国色调色板）：优先分离色样与文字——原色仅作为独立色点展示并原样写入，操作按钮文字落在稳定中性底 `Theme.wash` + `Theme.ink`（三主题恒定 10.64–14.51∶1），从根源消除中灰段与任意 RGB 色域上的对比不足。
   - **严禁**拿会随暗色反黑的 `Theme.paper2` / `Theme.paperLight` 做按钮文字，也**严禁**拿会随暗色反白的 `Theme.ink` 做阴影、弹窗压暗幕布或图片暗角。
3. **统一苹果同心连续圆角体系（`GiltTokens.Radius`，对齐历史网页 `ios-polish.css`，全站 `style: .continuous`）**：
   - 独立标签 / 药丸 / 主操作按钮：全胶囊 `Capsule(style: .continuous)`；圆钮与关闭键：`Circle()`；
   - 紧凑芯片 / 格内滑块：`12pt`（`Radius.chip`）；
   - 输入框 / 列表行 / 次级操作按钮：`14pt`（`Radius.control`）；
   - 横幅 / 批注便签 / 轻通知：`18pt`（`Radius.note`）；
   - 标准浮卡与内容分组卡：`20pt`（`Radius.card`）；
   - 地图悬浮玻璃舱 / 底坞：`24pt` 或全胶囊 `Capsule(style: .continuous)`（`Radius.hud`）；
   - 底部抽屉、侧栏、弹窗与对话框外缘：`28pt`（`Radius.sheet`）；严禁卡片嵌套卡片。
4. **全站 60fps 物理弹簧与自动触觉（`GiltMotion` + `GiltSpringButtonStyle`）**：
   - 全站按钮统一使用 `.giltStandard` / `.giltPrimary` / `.giltRow` / `.giltSubtle`（`PressStyle` 已桥接至此），彻底清除无手感的 `.buttonStyle(.plain)`；
   - 页内前后推进统一采用 `GiltTransitions.pageSlide(backward:)` + `GiltMotion.pagePush`，抽屉切档位自动触发 `GiltHaptics.shared.detent()`；
   - 高危确认动作优先使用 `GiltHoldConfirmButton`（长按蓄力防误触），档案列表支持 `GiltSwipeRow` 弹性侧滑操作。

---

## 二、核心语义 Token（唯一定义于 `ios-native/App/GiltTokens.swift`）

| 语义角色 | Swift Token | 烟墨金（`obsidian` 默认） | 白纸金线（`vellum`） | 青碧舆图（`atlas`） |
|---|---|---|---|---|
| **主画布底面** | `GiltTokens.Palette.canvas` (`Theme.folioSurface`) | `#0D0E10` 玄石 | `#F6F1E8` 暖宣 | `#F7FBFA` 淡青 |
| **抽屉与栏底** | `GiltTokens.Palette.bar` (`Theme.paper`) | `#121315` 暗栏 | `#FBF8F2` 栏白 | `#E8F3F0` 青栏 |
| **标准浮卡面** | `GiltTokens.Palette.surfaceRaised` (`Theme.paperLight` / `paper2`) | `#18191C` 炭卡 | `#FFFFFF` 纯卡 | `#FFFFFF` 纯卡 |
| **次级凹槽底** | `GiltTokens.Palette.wash` (`Theme.wash`) | `#212226` 深槽 | `#EDE6DA` 浅绢 | `#D9EEE8` 青槽 |
| **地图悬浮玻璃** | `GiltTokens.Palette.hudSurface` (`Theme.cloudGlass`) | 深岩 `78%` + 材质 | 暖白 `88%` + 材质 | 淡青 `88%` + 材质 |
| **主 / 副 / 弱墨** | `ink` / `secondary` / `tertiary` | `#F4F2EE` / `#A9A8A6` / `#78797C` | `#1A1612` / `#6B6358` / `#A0978A` | `#153735` / `#3F615C` / `#587A76` |
| **1pt 发丝线 / 描边** | `hairline` / `border` | `#2F3136` / `#3F4148` | `#DDD5C7` / `#CEC4B2` | `#BBD4CE` / `#93B4AD` |
| **主行动金 / 暗墨字** | `amber` / `amberInk` | `#DDB45E` / `#1A1205` | `#C98C22` / `#1A1205` | `#7ADAC1` / `#1A1205` |
| **交互焦点 / 选中晕** | `tealInk` / `mark` | `#E8C67C` / 金 `16%` | `#915C09` / `#F9EED8` | `#075A50` / `#C0ECE0` |
| **战棋语义色** | `cinnabar` (`Theme.seal`) / `celadon` (`Theme.jade`) | `#EA7460` / `#5DBCB1` | `#9E3629` / `#266664` | `#9E3629` / `#1D645D` |
| **恒深命令底 / 压暗幕** | `commandSurface` / `mapScrim` | `#345D53` / `#1A1205` | `#255048` / `#1A1205` | `#0E534A` / `#1A1205` |
| **实底前景色** | `onAccent` / `onSemanticFill` | `#FBF8F2` / `#1A1205` | `#FBF8F2` / `#FBF8F2` | `#FBF8F2` / `#FBF8F2` |
| **环境轻影 / 浮层影** | `shadowSoft` / `shadowLift` | `0%`（零脏影）/ 黑 `32%` | 暖墨 `5%` / `9%` | 暖墨 `5%` / `9%` |

---

## 三、交互与门禁铁律

1. 【全站纯楷】`ios-native/App` 严禁 `.font(.system(...))`，一律使用 `Theme.*`。
2. 【Token 唯一与对比】非 `AppTheme.swift` / `GiltTokens.swift` 严禁新增裸 `Color.*` 或内联 RGB；恒深底面用 `Theme.onAccent`，金底用 `Theme.amberInk`，实心语义彩底用 `Theme.onSemanticFill`，阴影与压暗遮罩一律走 `Theme.shadowSoft` / `Theme.shadowLift` / `GiltTokens.Palette.mapScrim`，禁止混用 `Theme.paper2` 做前景或 `Theme.ink` 做阴影与暗幕。
3. 【同心连续圆角】严禁内层圆角 ≥ 外层圆角 − 内边距；统一 `style: .continuous`。
4. 【单层光学材质】悬浮舱走 `.glass(_:)` 或 `CloudFloatingDeck`，内容组走 `FolioCard` / `Group2`。
5. 【长按按住拖选】地图长按采用 6 扇区拇指防遮挡连续拖拽径向轮盘（`began → changed → ended`），松手即发、死区取消、轻按原地松手驻留点选。
6. 【剧本冻结精修】主剧本馆默认聚焦最初 12 部基础经典，其余 26 部收入折叠归档区，严禁盲目堆砌未打磨新剧本。
7. 【确定性隔离】`LieguojiCore` 新规则严守 `UnitKinds.enabled && r.regimes.enabled.isTruthy`，零破坏 Golden Tests。
8. 【门禁闭环】每次提交须通过 `node scripts/check-quality-gates.mjs --strict-colors`、仓库 lint/typecheck 与 GitHub Actions 全量测试验收。

## 39.5 版原生界面与动效约定

沿用卷首、舆图、原字库、章印、军标与面板中的操作。网页动效样例仅用于比较手势，视觉验收请对照同一设备、场景和缩放下的 iOS 实机或模拟器画面。不要用网页样例替换原生视图。

- 界面设烟墨金、白纸金线、青碧舆图与跟随系统。切换保留原有深浅色选择、当前世界与页面位置。采用 [Stringers 墨滴展开](https://stringers.io/motion/?m=ink-drop-circular-theme-flip) 的局部扩散思路，原生实现常规约 1.0 秒（连续选择以最后一次为准），开启减弱动态效果时为 0.14 秒短淡出（见 `AppearanceTransition.swift`）。地图可独立切换彩色势力和青绿山水，保持镜头不动。
- 保留原有可调大小的军标。同国近邻可以在远景聚合显示，放大后展开，渲染层不可修改兵力或部队归属。
- 国家、军务、外交使用底部抽屉。参考 [多档拖动](https://stringers.io/motion/?m=multi-detent-spring-sheet) 和 [弹性接续](https://stringers.io/motion/?m=split-screen-elastic-sheet)，检查分档、下钻、返回、旋转和连续点击。不得牺牲查看地图、国家详情、外交关系和调度部队的能力。
- 储存管理应能列出存档、地图档位和剧本用量。清理时要说明受保护内容。真实历史和架空演义从剧本开局选择，是否亲自抉择单独设置。
