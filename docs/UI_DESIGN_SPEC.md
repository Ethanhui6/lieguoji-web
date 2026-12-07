# 列国纪 UI / UX 权威设计规范速查总表（V17.2+ 统一标准）

> **强制适用范围**：本规范是《列国纪》全部新页面、弹窗、抽屉、工具栏、编辑器、地图图层与动效的**唯一视觉真相源**。**任何 AI 模型、任何新会话**在动工设计或编写 UI 前，必须严格对照本文件全部 7 张标准表执行，严禁自创风格或漂移色值。

---

## 一、核心色彩与材质 Token 表（严禁自造色值）

| 语义角色 | Swift Token | 实证 Hex / Alpha | 代码来源 | 允许使用场景 | 严禁误用 |
|---|---|---|---|---|---|
| 宣纸主底色 | `Theme.paper` | `#F5F0E6` | `ios-native/App/LieguojiApp.swift:61` | 整页背景、底部抽屉主纸面（配合 `MemorialPaper`） | 严禁纯白 `#FFFFFF` 或灰冷底色 |
| 亮宣纸卡片面 | `Theme.paperLight` / `Theme.paper2` | `#FAF7F0` | `ios-native/App/LieguojiApp.swift:62-63` | 独立内容卡、未选中芯片、输入底框 | 严禁半透明毛玻璃导致白边 |
| 浅绢次级底衬 | `Theme.wash` | `#EBE4D8` | `ios-native/App/LieguojiApp.swift:68` | 分段器轨道底色、进度条底槽、折栏收起底衬 | 严禁用于大面积主背景 |
| 松烟主墨 | `Theme.ink` | `#241D17` | `ios-native/App/LieguojiApp.swift:64` | 标题、正文、高优数据、激活图标 | 严禁纯黑 `#000000` |
| 辅助灰墨 | `Theme.ink2` | `#5E564E` | `ios-native/App/LieguojiApp.swift:65` | 副标题、注脚、单位字、未选图标 | 严禁低于 WCAG AA 的过浅灰 |
| 极细淡墨线 | `Theme.hairline` | `#241D17 @ 11%` | `ios-native/App/LieguojiApp.swift:66` | 卡片分割线、`EditorialDivider`（`0.75pt`） | 严禁 `≥1.5pt` 粗黑线 |
| 柔润纸边线 | `Theme.line` | `#241D17 @ 16%` | `ios-native/App/LieguojiApp.swift:67` | 次级按钮外框、输入框边线 | 严禁嵌套块层层套双框 |
| 朱砂印红（主强调） | `Theme.seal` / `Theme.danger` | `#A83226` | `ios-native/App/LieguojiApp.swift:69` | 主按钮、选中态、篆刻印章、战事警示 | 严禁大面积铺满整屏 |
| 沉古金（荣誉/御览） | `Theme.gold` | `#755B2E` | `ios-native/App/LieguojiApp.swift:71` | 典章/爵位/国库/古籍金字（对比度 ≥ 5.5:1） | 严禁刺眼亮黄 |
| 浅鎏金丝 | `Theme.goldRim` | `#D1B06E` | `ios-native/App/LieguojiApp.swift:72` | 御卷内嵌细丝、都城徽标高光 | 严禁用作浅纸正文色 |
| 克制青墨（正面/生态） | `Theme.jade` | `#3F5549` | `ios-native/App/LieguojiApp.swift:70` | 增益数值、和平条约、海陆正向状态 | 严禁荧光绿 |
| 暖宣海洋预设（默认推荐） | `MapPalette.Ocean.warmPaper` | 浅 `#8EAFB1` / 深 `#527C86` | `ios-native/Core/Sources/LieguojiCore/MapPalette.swift:30` | 古舆图默认海域底色与加载背景 | 严禁在古籍风里默认配刺眼荧光蓝 |

---

## 二、字体与排版五阶表（`v38.6.9` 修订：全站纯正楷 `TW-Kai-98_1` 统一，数字原生等宽 + 小数点紧排）

| 阶梯 | Swift API | 实证字号 | 字距 `tracking` | 使用场景 | 铁律 |
|---|---|---|---|---|---|
| 页头大字 | `MemorialHeader` / `Theme.serif(26)`（侧栏 `23`） | `26pt` / `23pt` | `2.2` | 抽屉顶部主标题、奏折国号、历史事件主标题 | 单行 `minimumScaleFactor(0.75)`，配右侧 `Seal` |
| 页面标题 | `Theme.title`（`serif(23)`） | `23pt` | `1.8` | 二级页大标题、开局大标题 | 严禁 `.font(.system(...))` |
| 分节标题 | `Theme.section`（`serif(16.5)`） / `EditorialSectionHeader` | `16–16.5pt` | `1.8` | 卡片组标题、条目主名、国家名 | 下附 `0.75pt` `EditorialDivider` |
| 标准正文 | `Theme.body`（`sans(14.8)`） | `14.8pt` | `0.2–0.5` | 列表主文、事件正文、按钮文案 | 长文行距 `lineSpacing(5)` |
| 控件标签 | `Theme.label`（`sans(13.2)`） | `13.2pt` | `0.4` | 芯片按钮、表单项名、紧凑按钮 | 单行不换行，必要时精简中文 |
| 注释副标 | `Theme.caption`（`sans(12.2)`） | `12.2pt` | `0.2` | 副标题、日期、辅助说明 | 全站字号下限原则上 ≥ `11pt` |
| 数值混排 | `EditorialValueText` + `Theme.numeral(size)` | `11–22pt` | `0` | 兵力、国库、年份、百分比、小数 | 全站统一 `TW-Kai-98_1`（数字 `0–9` 原生半角等宽 `512/1024 em`）；`EditorialValueText` 仅对 ASCII 小数点 `.` 施加 `kerning(-size * 0.25)` 消除过宽空隙，严禁混入 `.system(...)` 黑体数字 |

---

## 三、空间尺度、圆角与光学对齐规范表

| 类别 | Token 名称 | 实证数值 | 代码来源 | 设计用途 |
|---|---|---|---|---|
| 页边距 | `Theme.Layout.pageInset` | `22pt`（HUD 外屏边 `16pt`） | `LieguojiApp.swift:111-122` | 面板左右留白，保持古籍疏朗呼吸感 |
| 卡片内边距 | `Theme.Layout.cardPadding` | `18pt`（紧凑卡 `14pt`） | `LieguojiApp.swift:113` | 独立卡片内部四周留白 |
| 竖向间距 | `stackGap` / `sectionGap` / `rowPadV` | `18pt` / `28pt` / `14pt` | `LieguojiApp.swift:114-116` | 卡片组间距、大节间距、列表行上下内距 |
| 图标通道 | `Theme.Layout.iconGutter` | `22pt` | `LieguojiApp.swift:117` | 列表左侧固定图标宽，所有主副标题左侧落同一纵轴 |
| 顶栏/底栏高度 | `topHeight` / `dockHeight` / `sealButtonSize` / `tickerHeight` | `42pt` / `46pt` / `38pt` / `32pt` | `LieguojiApp.swift:123-126` | 战局顶栏、底部操作坞、印章钮、事件走马灯 |
| 同心圆角 | `cornerSheet` / `cornerCard` / `cornerControl` / `cornerChip` | `26pt` / `10pt` / `8pt` / `6pt` | `LieguojiApp.swift:128-131` | 抽屉外角 → 卡片 → 按钮/控件 → 小芯片严格递减 |
| 触控热区 | 最小交互热区 | `≥ 44 × 44pt` | `PaperUI.swift` | 关闭钮、步进器、折叠开关、地图悬浮胶囊 |
| 光学居中校正 | 非对称图标偏移 | `.play` `x:+1.2pt`；`.rewind` `x:-0.8pt`；`.locate/.crown` `y:-0.4pt` | `InkIcons.swift` | 消除几何居中导致的视觉偏歪 |

---

## 四、标准组件选型对照表（禁止重复造轮子）

| 目标 UI 元素 | 必须复用的现成组件 | 所在文件 | 严禁做法 |
|---|---|---|---|
| 页面/抽屉宣纸背景 | `MemorialPaper(rules:fullBleed:)` | `ios-native/App/PaperUI.swift:13-44` | 禁止裸色背景或 `.ultraThinMaterial` 白边 |
| 面板页头 + 手柄 + 印章 | `MemorialHeader(title:subtitle:seal:)` | `ios-native/App/PaperUI.swift:139-170` | 禁止隐藏系统拖拽条后缺失 `SheetGrabber` |
| 分节标题 + 极细底线 | `EditorialSectionHeader(title:icon:trailing:)` | `ios-native/App/EditorialComponents.swift:79-106` | 禁止黑框或彩色粗条带标题 |
| 1px 淡墨分割线 | `EditorialDivider(inset:)` | `ios-native/App/EditorialComponents.swift:6-14` | 禁止默认系统 `Divider()` 灰冷线 |
| 主操作/次操作按钮 | `EditorialTactileButton` / `EditorialInkButton` | `ios-native/App/EditorialComponents.swift:109-160` | 禁止廉价阴影/渐变胶囊钮 |
| 数值 + 中文单位混排 | `EditorialValueText(_:size:color:)` | `ios-native/App/EditorialComponents.swift:17-48` | 禁止手拼普通 `Text` 导致跳宽 |
| 单选/步进/开关/指标卡 | `ChipPicker` / `PaperStepper` / `PaperSwitch` / `StatTile` / `StatStrip` | `ios-native/App/PaperControls.swift:6-240` | 禁止裸用系统绿色 `Toggle` / 灰色 `Stepper` |
| 图标 | `InkIcon(glyph:)`（主）/ `PhosphorIcon(glyph:weight:.light)`（辅） | `InkIcons.swift` / `PhosphorIcons.swift` | 禁止大面积混用粗细不一的 SF Symbols |
| 篆刻印章 | `Seal(text:size:)`（真篆章优先，回退 `SealFace`） | `ios-native/App/PaperUI.swift:65-136` | 禁止手画纯红实心圆角方块 |
| 次要参数折叠 | `FoldSection`（带动态摘要，最多 2 层） | `ios-native/App/PaperUI.swift` | 禁止把低频参数全平铺在首屏 |

---

## 五、120Hz 物理动效与渲染禁令表

| 动效 Token | 实证定义（`PaperUI.swift:47-62`） | 适用交互 | 性能铁律 |
|---|---|---|---|
| `Motion.tap` | `.snappy(duration: 0.20, extraBounce: 0.05)` | 点按、芯片切换、开关、步进 | 严禁在 `60fps Canvas`/`TimelineView` 调用 `.blur(radius:)` |
| `Motion.panel` | `.snappy(duration: 0.28, extraBounce: 0.03)` | 折叠栏展开、表单局部重排、模式切换 | 严禁对高频动画 `CAShapeLayer` 开启 `shadowRadius` |
| `Motion.sheetSwap` | `.timingCurve(0.32, 0.72, 0, 1, duration: 0.24)` | 抽屉高度切换、抽屉间切换 | 全屏抽屉顶部封顶 `.fraction(0.89)` 防撞灵动岛 |
| `Motion.drift` | `.smooth(duration: 0.38)` | 进度条生长、整页滑入、镜头缓动 | 位移与透明度拆分曲线 |
| `Motion.fade` | `.easeOut(duration: 0.15)` | 纯透明度与颜色轻柔过渡 | 禁止用慢吞吞 `easeInOut` |
| `Motion.reveal` | `.easeOut(duration: 0.36)` | 墨迹展开、图表绘制、页面切换 | 严禁无取消保护的无限动画循环 |
| `Motion.stamp` | `.bouncy(duration: 0.30, extraBounce: 0.18)` | 仅用于朱砂落印、宣战确认、警报跃动 | 严禁滥用于普通表单控件 |
| `Motion.popupOpen` / `popupClose` | 展开 `280ms (0.34,1.56,0.64,1)` / 收起 `160ms (0.4,0,1,1)` | 浮层/图层盘/状态点气泡（`scale 0.96→1, y:±4pt`） | 收起比展开快 43%，`accessibilityReduceMotion` 瞬切 |
| `Motion.categoryOpen` / `categoryClose` | 展开 `spring(1,210,21)` / 收起 `240ms (0.45,0,0.55,1)` | `FoldSection` 折叠栏与侧栏回弹 | 可打断连续接续，零闪回 |
| `Motion.metadataSpring` / `tooltipGlide` | `spring(1,175,20)` / `340ms (0.16,1,0.3,1)` | 列表叠放徽标展开、横屏竖轨流体提示气泡 | 1.1s 自动隐去还海，严禁常驻遮挡 |

---

## 六、舆图视觉与缩放 LOD 规范表

| 图层 | 视觉标准 | 缩放 LOD 行为 |
|---|---|---|
| 海洋底色 | 暖宣青碧（浅 `#8EAFB1` → 深 `#527C86`）+ 5 道宋画等深线 + 细航线虚线 | 远景柔和渐变，近景现浅滩与港口航道 |
| 陆地设色 | 高程暖灰底 × 国色 `0.78` 线性混合 + 定向温和山影浮雕 + 宣纸微粒 | 远景政区清晰，近景地貌肌理凸显 |
| 水系河流 | Strahler 树状分支（干流/支流/溪流），河宽按汇水面积幂律渐宽 | 远景显大江，中近景逐级展开支流与湖泊 |
| 国界与省界 | 国界「内侧国色柔晕带 + 外侧松烟细墨线」；省界中近景显现淡墨细线 | 远景突出大国疆域，近景清晰展露州郡 |
| 城市/要塞/港口 | 屏幕空间自适应矢量微章，按时代切换古代城阙系与近现代都市/星堡系 | 远景仅显都城；中景显州治名城；近景显全城防与港口 |
| 国名与地名 | `TW-Kai` + 柔和宣纸描边；国名沿领土主轴舒展，L3/L4 降透明退居底纹 | 4 级 LOD + 动态网格避让，任意倍率零文字叠压 |

---

## 七、AI 模型防跑偏强制审查提示词（10 条铁律）

```markdown
你正在为 iOS 原生游戏《列国纪》（新中式极简古籍宣纸舆图美学）开发新功能或重构界面。动工前必须读取 `docs/UI_DESIGN_SPEC.md`，并严格遵守以下 10 条铁律：
1. 【全站纯楷】标题、页签、正文、数值与地图地名一律统一使用 `TW-Kai-98_1`（`Theme.title/section/body/label/caption/serif/sans/numeral`）；纯数值、百分比与小数走 `EditorialValueText` 自动收紧小数点间距，全站 `App/` 严禁出现任何 `.font(.system(...))` 混排黑体。
2. 【严格三色】只允许使用 Theme.paper(#F5F0E6) / paperLight(#FAF7F0) / wash / ink(#241D17) / ink2(#5E564E) / hairline / seal(#A83226) / gold(#755B2E) / jade(#3F5549)；严禁纯黑、纯白、毛玻璃白边、深色卡片或高饱和霓虹色。
3. 【底面材质】所有页面与面板底层统一使用 MemorialPaper，严禁裸色背景与卡片多层套娃。
4. 【对齐标尺】遵循 Theme.Layout（pageInset=22, cardPadding=18, stackGap=18, sectionGap=28, iconGutter=22）与 Theme.Control（cornerSheet=26, cornerCard=10, cornerControl=8, cornerChip=6），热区 ≥ 44×44pt。
5. 【现成组件】优先复用 MemorialHeader / EditorialSectionHeader / EditorialDivider / EditorialTactileButton / EditorialInkButton / ChipPicker / PaperStepper / PaperSwitch / StatTile / FoldSection / Seal。
6. 【统一图标】高频界面优先使用 InkIcon(glyph:) / PhosphorIcon(weight:.light)，新图标先补入 InkIcons.swift。
7. 【渐进披露】首屏只保留 3–5 项核心操作/指标，次要选项收入带摘要的 FoldSection，嵌套 ≤ 2 层，绝不留死按钮。
8. 【标准动效】位移/展开/点按严格使用 Motion.tap / panel / sheetSwap / drift / fade / reveal / stamp；禁止 60fps Canvas 内用 .blur() 或高频 shadowRadius。
9. 【确定性保护】所有 LieguojiCore 新规则仅在 regimes.enabled 或显式开启项生效，严禁破坏网页对照 Golden Tests。
10. 【实证验收】交付前核查零 .font(.system)、Swift 5 兼容（ForEach 不用匿名元组）、npm run check 与 swift test 全绿，未测指标如实标 not measured。
```
