# 列国纪 UI / UX 2.0 典藏秩序设计规范（V39.2.0+ 新标准）

> **强制适用范围**：本规范正式取代过时的 V17.2 静态平面纸页硬性方案，成为《列国纪》全部新旧页面、标题页、设置中心、剧本典藏馆、自定义副本工坊、长按微操轮盘、抽屉与地图 HUD 的**唯一视觉与交互真相源**。

---

## 一、核心升级理念：从「扁平单纸表格」到「宋韵青绿典藏 · 四阶流体秩序」

1. **四阶空间材质景深**：拒绝所有元素平铺在单层米白纸上，用清晰可辨的四阶材质建立呼吸感与主次秩序。
2. **全站统一组件骨架**：清零 `SheetHeader`/`MemorialHeader` 与 `SectionLabel`/`EditorialSectionHeader` 的双轨分裂，全站所有面板共用一套精装册页卡、弹性滑块分段器与统一页头。
3. **120Hz 弹性物理动效**：淘汰生硬的 `150ms .opacity` 死切，所有抽屉、分段、展开、按钮与长按轮盘均使用经过调校的欠阻尼物理弹簧与错峰编排。
4. **强类型双态图标体系**：全面基于 256×256 官方 Phosphor Icons（未选轻线 `.light`，选中实心 `.fill`）+ 地形专绘轮廓，严禁再靠裸 SF Symbol 字符串凑数兜底。

---

## 二、四阶材质与色彩 Token 表（定义于 `ios-native/App/AppTheme.swift`）

| 空间层级 / 语义 | Swift Token | 视觉角色与使用场景 | 禁令 |
|---|---|---|---|
| **L0 · 舆图画布** | `MapPalette.Ocean.warmPaper` / `Theme.seaColor(_:)` | 实时 Metal 宋画舆图与标题黄金山河取景底画 | 严禁标题开屏全屏只拍到一片海 |
| **L1 · 云绢悬浮舱** | `Theme.cloudGlass` / `Theme.cloudGlassStroke` | 标题主操作浮岛、局内悬浮顶栏/指挥坞、长按提示胶囊 | 严禁刺眼冷白毛玻璃或过暗黑罩 |
| **L2 · 精装册页卡** | `Theme.folioSurface` / `Theme.folioBorder` / `Theme.shadowSoft` | 全部 `Group2`、`FolioCard`、剧本卡、设置组、家族/国家卡片 | 严禁多层卡片嵌套套娃 |
| **L3 · 朱砂印匣焦点** | `Theme.cinnabarGradient` / `Theme.seal` / `Theme.goldRim` | 主行动钮、选中分段滑块、篆刻印章、关键战况御卷 | 严禁大面积铺满整屏 |
| **宣纸主底面** | `Theme.paper`（`#F5F0E6`） | 抽屉与页面基底（配合 `MemorialPaper` 微纤维宣纸肌理） | 严禁纯白 `#FFFFFF` |
| **次级底衬** | `Theme.wash`（`#EBE4D8`） | 分段器底槽、进度条底槽、次要标签衬底 | 严禁作整页大底 |
| **松烟墨系** | `Theme.ink`（`#241D17`）/ `Theme.ink2`（`#5E564E`）/ `Theme.hairline` | 标题、正文、注脚与极细 `0.75pt` 淡墨分隔线 | 严禁纯黑 `#000000` 或系统 `.gray` |
| **典藏语义色** | `Theme.gold`（荣誉/典章）、`Theme.jade`（正面/生态/和平）、`Theme.seal`（战事/焦点/警示） | 语义色条、指标徽记、轻浅底色（`goldWash` / `jadeWash` / `sealWash`） | 严禁高饱和霓虹色或裸 `Color.*` |

---

## 三、排版六阶标尺（全站纯正楷 `TW-Kai-98_1`）

| 阶梯 | Swift API | 字号 & 字距 | 适用场景 |
|---|---|---|---|
| **匾额大字** | `Theme.TypeScale.hero` / `Theme.kai(48–56)` | `28–56pt`，字距 `2.4` | 标题页题名、开篇卷首大标 |
| **抽屉页头** | `Theme.TypeScale.sheetTitle` / `Theme.serif(25)` | `25pt`（侧栏 `22pt`），字距 `2.0` | `SheetHeader` / `MemorialHeader` |
| **分节主标** | `Theme.TypeScale.section` / `Theme.serif(16.5)` | `16–16.5pt`，字距 `1.5` | 卡片组头、剧本名、国家名 |
| **标准正文** | `Theme.body`（`sans(14.8)`） | `14.8pt`，行距 `5pt` | 列表正文、史话长文、事件叙述 |
| **控件标签** | `Theme.label`（`sans(13.2)`） | `13.2pt`，字距 `0.4` | 分段器、芯片、网格操作钮 |
| **注释与数值** | `Theme.caption`（`12.2pt`）+ `EditorialValueText` | `≥ 11.5pt`，小数点负字距收紧 | 日期、指标卡、兵力/国库/年份 |

---

## 四、空间尺度、圆角与标准组件选型表

| 尺度 / 组件 | 权威定义 | 代码来源 |
|---|---|---|
| 边距与间距 | `pageInset = 22pt`，`cardPadding = 16–18pt`，`stackGap = 16pt`，`sectionGap = 24pt`，`iconGutter = 24pt` | `AppTheme.swift` |
| 同心圆角层级 | `cornerSheet = 28pt` → `cornerCard = 14pt` → `cornerControl = 10pt` → `cornerChip = 7pt` | `AppTheme.swift` |
| 触控安全红线 | 所有可点击按钮热区 `≥ 44 × 44pt`；弹窗最高 `.fraction(0.89)` 防撞灵动岛 | `check-quality-gates.mjs` |
| 精装卡片容器 | `FolioCard` / 升级后的 `Group2`（统带亮宣卡面 + 细边 + 轻投影） | `AtlasDesignSystemV2.swift` / `LieguojiApp.swift` |
| 云绢悬浮岛 | `CloudFloatingDeck`（用于标题页浮岛与悬浮操作舱） | `AtlasDesignSystemV2.swift` |
| 弹性分段器 | `AtlasSegmentBar` / `ChipPicker`（`matchedGeometryEffect` 流体滑块） | `AtlasDesignSystemV2.swift` / `PaperControls.swift` |
| 统一页头/节头 | `SheetHeader` / `MemorialHeader` / `AtlasSectionHeader` / `SectionLabel`（视觉完全统一） | `LieguojiApp.swift` / `PaperUI.swift` / `AtlasDesignSystemV2.swift` |
| 长按双层交互 | `RadialActionWheel`（8 方位上下文弹性轮盘）+ `ProvinceQuickSheet`（6 模块全能天命台） | `RadialActionWheel.swift` / `QuickSheet.swift` |

---

## 五、120Hz 弹性物理动效规范（`Motion` V2）

| Token | 物理参数 | 适用场景 | 性能与无障碍红线 |
|---|---|---|---|
| `Motion.springSheet` | `.spring(response: 0.42, dampingFraction: 0.84)` | 抽屉滑入、大面板展开、全屏详览 | 全链路响应 `accessibilityReduceMotion` |
| `Motion.springSegment` | `.spring(response: 0.34, dampingFraction: 0.78)` | 分段器朱砂滑块、分页内容切换 | 可打断，快速连点零抽搐 |
| `Motion.springCard` | `.spring(response: 0.38, dampingFraction: 0.80)` | 卡片展开折叠、列表重排、详情揭示 | 禁止在 `60fps Canvas` 内 `.blur()` |
| `Motion.springPress` | `.spring(response: 0.24, dampingFraction: 0.64)` | `PressStyle` 按钮按压下沉与微过冲回弹 | 配合 `GameFeel` 轻触觉反馈 |
| `Motion.springWheel` | `.spring(response: 0.32, dampingFraction: 0.70)` | 长按 8 方位环形微操盘弹射绽放与磁吸高亮 | 顺时针 14ms 错峰步长 |
| `Motion.springBreathe` | `.spring(response: 0.52, dampingFraction: 0.86)` | 标题入场、卷首封面景深切换、开局退场 | 仅作用于 GPU 合成属性（`scale`/`offset`/`opacity`） |
| `Motion.stagger(_:)` | `0.024s × min(idx, 10)` | 卡片列表、推荐势力、功能网格阶梯浮现 | 上限 10 项防长列表末项滞后 |

---

## 六、10 条强制防跑偏铁律（V2.0）

1. 【全站纯楷】全站 `App/` 严禁 `.font(.system(...))`，一律使用 `Theme.*` 与 `EditorialValueText`。
2. 【Token 唯一】非 `AppTheme.swift` 严禁新增裸 `Color.*`、独立系统色或内联 `Color(red:)`。
3. 【四阶秩序】悬浮岛走 `CloudFloatingDeck`，内容组走 `FolioCard` / `Group2`，严禁裸线表与圆角卡同屏割裂。
4. 【弹性过渡】严禁对页面切换、分页切换、卡片展开使用呆板瞬切；必须配 `Motion.spring*` 与方向/缩放组合过渡。
5. 【手势零冲突】列表内图片/缩略图严禁挂载无条件 `DragGesture` 或 `MagnificationGesture`，防吞噬 `ScrollView` 滚动。
6. 【触控与安全区】交互热区 `≥ 44×44pt`，抽屉最高 `.fraction(0.89)`，`LaunchOverlayHost` 外层禁 `.ignoresSafeArea()`。
7. 【统一精绘图标】所有功能入口优先使用 `PhosphorIcon` / `InkIcon` 强类型枚举，严禁新增未映射字符串兜底。
8. 【黄金山河取景】开局与封面图须校验陆地丰度与海岸线熵，绝不允许全屏皆海。
9. 【确定性隔离】所有 `LieguojiCore` 拟真新规则严守 `UnitKinds.enabled && r.regimes.enabled.isTruthy`，零破坏经典 Golden Tests。
10. 【门禁闭环】每次提交须通过 `npm run check`、`node scripts/check-quality-gates.mjs` 与 GitHub Actions 全量 Swift 测试及截图验收。
