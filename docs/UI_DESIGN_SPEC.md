# 列国纪 UI / UX 3.1「金线卷首」典藏秩序设计规范（V39.2.8+ 现行标准）

> **强制适用范围**：本规范与仓库根目录 [DESIGN.md](../DESIGN.md)（`Gilt Frontispiece` 含 `## Project overrides`）互为联动，取代 V39.2.5 标准，作为《列国纪》全部页面、标题页、设置中心、剧本馆、长按拖拽径向轮盘、抽屉与地图 HUD 的**唯一视觉与交互真相源**。

---

## 一、核心升级理念：金线卷首（Gilt Frontispiece）× 舆图游戏模式

1. **双外观语义自适应**：
   - **金线宣卷（`vellum` · Light 默认）**：`#FFFFFF` 书页纯卡 / `#F8F8F6` 栏底与宣纸微纹 / `#3A3F42` 印刷柔炭墨 / `#6F7578` 次墨 / `#9C9FA0` 弱墨 / `#E3E2DD` 1pt 分割线 / `#C8BB93` 1pt 淡金纯线徽章与发丝装饰 / `#A8996A` 深哑金刻线 / `#62A5C0` 交互青（小字用高对比 `#2E6A83`）/ `#F3ECD3` 淡金荧光底晕。
   - **青岩金卷（`obsidian` · Dark 夜间观战）**：`#141516` 纯暗书页 / `#1B1C1D` 暗栏 / `#E6E4DE` 暖象牙墨 / `#2C2D2E` 细线 / `#A99C74` 暗淡金线 / `#7DBAD3` 暗交互青，叠加 **`Obsidian Mist` 地图玻璃 HUD**（顶缘冷雾青灰微晕、零脏黑投影、`0.9pt` 方向高光描边）。
   - 切换外观时自动触发 120Hz 轻量墨滴金环扩散过渡层（尊重 `accessibilityReduceMotion`）。
2. **战棋语义克制补充**：保留牛血暗朱砂 `Theme.seal`（`#8A2B26` / `#C45A50`）承载帝印、宣战与危险操作，保留克制青玉 `Theme.jade` 承载和平/通航；**淡金严格只画 1pt 细线与进度刻线，绝不填实为按钮背景或投影**。
3. **混合同心连续圆角**：内页册页卡、批注卡与行内控件收敛为利落典籍方润圆角（`cornerCard 8 → cornerNote 6 → cornerControl 6 → cornerChip 4`，分段器外槽 `10 = 6 + 4`）；浮于实时 Metal 舆图之上的抽屉与浮岛保持苹果舒适人机圆角（`cornerSheet 28 → cornerDeck 20`）。
4. **核心游戏化组件精雕**：
   - `FrontispieceShieldEmblem`：开卷 1pt 纯淡金线描山河盾徽（隐日 13 芒、双叠山脊、错列水波，无填充无投影）；
   - `RadialActionWheel`：按住拖选六向轮盘叠加静默退隐态、单扇区外缘亮弧与连续方位端头微光点、盘心淡金发丝内环与双色悬浮预览胶囊；
   - `EditorialValueText`：主数字满字阶配次墨色 ~60% 基线对齐单位后缀（含 `%`）。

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
