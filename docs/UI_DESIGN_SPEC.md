# 列国纪 UI / UX 3.0 典藏秩序设计规范（V39.2.5+ 现行标准）

> **强制适用范围**：本规范取代 V39.2.0 规范，成为《列国纪》全部页面、标题页、设置中心、剧本馆、长按拖拽径向轮盘、抽屉与地图 HUD 的**唯一视觉与交互真相源**。

---

## 一、核心升级理念：双外观苹果静雅秩序（A 宣纸刊本 × B 青岩御图）

1. **双外观语义自适应**：默认提供 **方案 A「宣纸刊本」**（浅色暖宣 `#F5F1E8` + 松烟墨 `#1F1A15`）与 **方案 B「青岩御图」**（深色玄石 `#14181C` + 烟熏玻璃 + 暖象牙 `#ECE7DD`），并支持随系统昼夜自动切换。
2. **严格苹果同心连续圆角**：全站使用 `.continuous` 超椭圆曲率，嵌套容器遵守 `R_outer = R_inner + padding`（`cornerSheet 32 → cornerDeck 24 → cornerCard 20 → cornerControl 12 → cornerChip 8`；分段器外槽 `16 = 内滑块 12 + 内距 4`）。
3. **去 AI 味五清零**：
   - 清零卡片顶部渐变彩条；
   - 清零悬浮岛金外框 + 白内框双层嵌套描边（改用 `.ultraThinMaterial` + 语义半透润色 + 单道 `0.55pt` 细边）；
   - 清零高光三段式漆面渐变与大面积鎏金边框，主强调色回归克制哑光单色 `Theme.seal`；
   - 清零分节标题左侧竖彩条与右侧渐变淡出横线，回归疏朗纯楷与呼吸留白；
   - 清零多层卡片套娃，优先使用单层卡面 + `0.55pt` `Theme.hairline` 分割线。
4. **全站纯楷精修（`TW-Kai-98_1`）**：保持唯一离线正楷字族不变，通过抬高小字号光学下限（正文 `15pt`、标签 `13.5pt`、注释 `12.4pt`、下限兜底 `11.6–12.2pt`）、疏朗字距、主副墨阶与 `.monospacedDigit()` 保证清晰耐读。
5. **120Hz 物理弹簧**：权威 6 枚可打断弹簧（`snappyPress` / `fluidSegment` / `cardExpand` / `sheetPresent` / `radialBloom` / `cameraBreathe`），全量兼容 `accessibilityReduceMotion`。

---

## 二、核心语义 Token（定义于 `ios-native/App/AppTheme.swift`）

| 语义角色 | Swift Token | 方案 A · 宣纸刊本（Light） | 方案 B · 青岩御图（Dark） |
|---|---|---|---|
| **抽屉主底面** | `Theme.paper` | `#F5F1E8` 暖宣 | `#14181C` 玄石 |
| **浅阶衬底** | `Theme.paperLight` | `#FAF7F1` 亮宣 | `#1B2026` 暗岩 |
| **L2 册页卡面** | `Theme.folioSurface` | `#FCFBF7` 素宣 | `#1F252C` 青岩 |
| **L2 单道细边** | `Theme.folioBorder` | 暖墨 `10%` | 暖象牙 `11%` |
| **L1 玻璃润色** | `Theme.cloudGlass` | 暖宣 `78%` + `.ultraThinMaterial` | 玄石 `76%` + `.ultraThinMaterial` |
| **L1 玻璃细边** | `Theme.cloudGlassStroke` | 暖墨 `12%` | 暖白 `16%` |
| **次级凹槽底** | `Theme.wash` | `#ECE6DA` 浅绢 | `#262D36` 深槽 |
| **主 / 副墨字** | `Theme.ink` / `Theme.ink2` | `#1F1A15` / `#5B534B` | `#ECE7DD` / `#A49F96` |
| **强调底前景色** | `Theme.onAccent` | `#FBF9F4` 暖象牙（恒定高对比） | `#FBF9F4` 暖象牙（恒定高对比） |
| **哑光语义色** | `Theme.seal` / `Theme.jade` / `Theme.gold` | `#9E2E24` / `#385D4F` / `#7D602F` | `#C95244` / `#6FAD94` / `#CEAC6B` |
| **环境轻影** | `Theme.shadowSoft` / `Theme.shadowLift` | 暖墨 `5.5%` / `11.5%` | 纯暗 `28%` / `42%` |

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
