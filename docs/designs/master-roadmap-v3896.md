# 《列国纪》综合重构与缺陷清零主路线图（v38.9.6 / Build 295 合并交付）

* **基线提交**: `main @ 5f0f86fa`（已含 `v38.9.2–v38.9.5` 全部 Wave 1 提速、UI 安全区、图块阴影清理、ISO 命名初修与零系统裸色收口）
* **发布方式**: 本地按里程碑分段提交、全量通过本地静态与单测门禁后，**合并为单一版本 `v38.9.6`（Build `295`）一次性推送至 `origin/main`**，触发完整远程 CI（`quality-gates`、`fetch-120k-meshes`、`core-linux` 含 120K `< 700 MB` & `< 30s` 红线、`archive` 与 `screenshots`）。

---

## 里程碑总览

### Milestone 1 — Wave 1 120K 内存峰值收口（`< 700 MB` 红线）
- **现状（`5f0f86fa` 实测）**:
  - `china_1931`: `createSec = 8.960s`、`peakMB = 627 MB`（已通过）
  - `ww2_europe_1939`: `createSec = 9.242s`、`peakMB = 727 MB`（距 `700 MB` 红线仅超 `27 MB`）
  - `sandbox_continents`: `createSec = 8.153s`、`peakMB = 727 MB`
- **改造**:
  - `CreationStatics.swift`: 将 `[[Int: Int]](repeating: [:], count: n)`（12 万个独立 Swift Dictionary 堆对象，约 `25 MB` + 严重堆碎片）替换为 3 槽位平铺 `Int32` 投票数组 + 极少溢出字典，峰值直降 `~25 MB`，结果按 `provinceId` 升序平局规则与原逻辑 100% 等价。
  - `LieguojiBench/main.swift`: 在 `#if os(Linux)` 下于顺序多剧本压测之间、释放世界全局缓存后调用 `malloc_trim(0)`，避免 glibc `brk` arena 跨用例虚占峰值。

### Milestone 2 — 开局国名缺失与「天下雇佣兵团 / 霸业」空白根治
- **自定义 / 随机建图开局国名不显示**:
  - `CreationMap.swift` & `NativeCreation.swift`: 新增显式 `fitLabels: Bool` 参数（应用侧全模式均为 `true`，旧 Golden 入口保持默认不变），确保随机与自绘地图开局首帧即生成曲型高可读国名盒，不再漏掉单省国或产出零宽盒。
  - `Service.swift`: `enableAppRules` 后主动清空 `lastOwners` / `lastNationSig` 脏缓存，确保首帧 `state()` 刷新国名。
  - `GameModel.swift`: `foundCustomWorld` 与 `generate` 强制复位 `controller.mode = .political`、`mapView = .state` 并清空 `viewLabels`/`viewFills`/`viewKey`；`decodeFinalNative` 对空国名做防覆盖守卫并兜底由质心合成国名盒。
- **「天下雇佣兵团」与「霸业」空白**:
  - `GrandSystemViews.swift`: 将 `NationWondersSubPage`、`NationAmbitionsSubPage`、`NationMercenariesSubPage`、`NationExplorationSubPage` 内层 `Group2` 中的 `LazyVStack` 全部改为 `VStack(spacing: 0)`，根除 iOS 17–26 嵌套 `LazyVStack-in-AnyView-in-LazyVStack` 塌缩为 0 高度的问题；补充 `.task(id: nation)`、`failed` 错误与重试按钮及空列表兜底提示。
  - `GrandSystems.swift`: 为 `grandInfo(_:)` 数值字段增加 `.isFinite` 保护，避免 `NaN` 序列化为 `null` 导致客户端静默解码失败。
  - 单元测试：覆盖 `GrandInfoData` 全字段解码与随机建图首帧全国家非空国名断言。

### Milestone 3 — 全站 UI 图标统一为原作 Phosphor Icons 体系
- 补全 `PhosphorIcons.swift` 缺失的 256×256 官方 Phosphor `.light` / `.fill` 路径（魔杖、广播/云端、指南针、星辰、脉冲心电、握手、双剑、书卷、盾徽、钱币、望远镜、锚、旗帜、版图等）。
- 升级 `InkIcons.swift`：将 16 个仍走手绘细线的 `InkGlyph` 全部映射至 `PhosphorGlyph`，修补 `GameActionLabel.glyph(for:)` 的 SF Symbol 映射表（消除 `.settings` 齿轮误兜底）。
- 统一补齐「世局工具」（`MenuSheets.swift`）、「天下奇观 / 霸业 / 天下雇佣兵团 / 四海探索」（`GrandSystemViews.swift`）、「沙盘与工坊」（`SandboxModWorkshopSheet.swift`）以及其它局内新功能的 Phosphor 图标。

### Milestone 4 — 恢复经典战场与地图动画（含独立开关）+ 山河回放全面升级
- **战场与地图动画恢复 + 开关**:
  - `DisplaySettings`（`MapView.swift`）与 `MenuSheets.swift`: 将 `reducedMapFX` 默认改为 `false`（关闭精简），新增并持久化独立开关：**战场刀兵与攻城动画**（`battleAnimations`，默认开启）、**海浪与天象动效**（`ambientMapFX`，默认开启）、**精简地图动效（高帧省电）**（`reducedMapFX`，默认关闭）。
  - `MapEffects.swift` & `MapRenderer.swift`: 解除 `useMetalCoreFX` 对经典精灵层的屏蔽；恢复原作 40 帧 `battle-sword.png`（5×8 刀刃交叉动效，辅以兵力对比条、强弱差徽章与粒子火花）、攻城烽火与进度条、海战炮火、两栖登陆、占领旗帜与战箭，同时保留 Metal GPU 地面冲击波与天象（避免重复叠画，并受视口裁剪与温控帧率保护）。
- **山河回放全面改进（`ReplayOverlay.swift`）**:
  - 修正国名盒未除以 `MapLayers.fontUnit` 导致放大 `6.67×` 且漂移落海的缺陷，锚定至实控核心州郡质心并平滑过渡。
  - 恢复回放中的征服战箭、占领涟漪与战场交锋动画，提供回放特效开关。
  - 新增可折叠「列强疆域实时竞速条（Bar-Chart Race）」、纯净观影全屏模式、重磅史事即时播报横幅，并将回放控制条按钮全部补齐至 `≥ 44×44pt` 触控热区。

### Milestone 5 — Wave 2 地图细节、安全热更与存档演进
- `HotPackManager.swift`: 暂存目录原子安装 + `previous/` 1 步回滚；版本感知 `bestAtlasDirectoryURL()`（在 schema 与版本校验通过时允许新热更图集覆盖旧内置包）；兼容 `hotpack-v8-manifest.json`（`schemaVersion <= 2`，绝不破坏存量 `hotpack-v7`）；保留 `excludedV1Regions` 防阴影回退。
- `SaveFormatV4.swift`: `SaveHeader` 增加向后兼容可选字段 `topologyRevision: Int?`。
- `HistoricalScenarios.swift`: 审计并修复剩余跨国 ISO 污染（如日本 `["JP","KR","KP","TW","CN"]` 越界命名）、跨国 `1.1°` 锚点借名与香港/澳门/新加坡/直布罗陀等飞地精准命名定位。
- `MapView.swift`: 新增小飞地触屏点选兜底（缩小视图点选香港、新加坡等极小州郡时按屏幕像素半径做邻近飞地兜底命中）。

### Milestone 6 — Wave 3 史实军队 AI 与 Wave 4 体验/规范收口
- `TheaterCommandAI.swift`: 接入真实 `WorldSoA.supplyField` 与港口封锁识别，取代原有 1 跳邻格补给粗判；新增**声明式史实战役目标**（带生效前提、失效衰减与玩家破局自动回退通用防线机制），严格隔离在 `UnitKinds.enabled && r.regimes.enabled.isTruthy` 下以保持 489+ Golden Tests 零漂移。
- `ArmyOrders.swift` & `Naval.swift`: 打通跨海登陆海军护航契约（登陆前校验友军制海权与分派护航舰队、避让敌方主力舰队无护航自杀渡海、沿海攻城协同海军封锁）。
- 单元测试：增加 60 日同种子状态哈希确定性校验、史实战役目标与破局回退测试、跨海护航测试与真实补给封锁测试。
- Wave 4 收口：核查 `Energy.swift` 温控与暂停降帧；为 `.repeatForever` 动效补齐 `reduceMotion`/可见性保护；清零可消除的裸色/小热区并向下锁定 `check-quality-gates.mjs` 阈值；同步 `UI_DESIGN_SPEC.md` 术语并核查清理无引用死代码。

### Milestone 7 — 统一版本号与单次合并推送
- 升级 `ios-native/project.yml` 至 `38.9.6` / Build `295`，以纯玩家视角的中文文案更新 `release_notes.json` 与 `CHANGELOG.md`。
- 全量通过本地质量门禁、Node 单测、密钥扫描、lint 与 typecheck 后，执行唯一一次 `git push origin main` 并跟进全套远程 CI 验收与 Pro Max 截图校验。
