# 《列国纪》Wave 1（v38.9.2–v38.9.4）止血重构设计稿

* **Author:** Ethanhui6
* **Status:** Implemented（Wave 1 已按 `v38.9.2` / `v38.9.3` / `v38.9.4` 三个十进制版本完成实施）
* **Date:** 2026-12-07
* **基线版本:** `main @ 4c7c75ce`（`v38.9.1` / Build `290`）
* **目标版本:** `v38.9.2 – v38.9.4`（Build `291–293`，按 `AGENTS.md` 十进制逐级递增，分 3 个独立可回滚版本交付）
* **前置文档:** [concepts_brief.md](file:///c:/Users/Administrator/.gemini/antigravity/brain/5b3ce21c-2658-4160-a271-cea10cfb361c/concepts_brief.md)
* **目标仓库:** `D:\游戏\架空地图模拟器`

---

## Overview

`v38.9.1` 在远程 20K 模拟器 CI 全绿，但在物理真机 iPhone 13 Pro Max（A15，6 GB 内存，已安装 `hotpack-v7` 热更包）开启 120K 最高细节档后无法进入游戏，且加载页与国家页存在直接可见的安全区遮挡、多层横线叠层与触控热区不足问题。

本设计稿严格聚焦 **Wave 1（先止血）**，在同一份文档内按 3 个顺序、可独立编译与回滚的十进制版本切分：

1. **`v38.9.2`（Build `291`）— 120K 建图卡死止血、并发取消与内存驻留收敛**：解除建图主路径算力爆炸、无限重试、单 actor 锁死、假取消竞态与多档网格/图集并发双读，补齐持久化子阶段诊断面包屑，阻断 60K/120K 回退 `WKWebView`。
2. **`v38.9.3`（Build `292`）— 加载态收敛与关键 UI 修复**：合并分裂的建世状态机与进度源，修正加载页右上角「返回标题」安全区与 `GeneratingView` 缺失退出钮，补齐慢加载耗时提示与一键降级入口，修复国家页上方多层横线叠层、双返回条、关闭钮跳变、触控热区不足与首开跳动。
3. **`v38.9.4`（Build `293`）— CI 120K 实测门禁与静态质量防线**：在每次 `push` / `PR` 必跑的 `core-linux` 引入真实 `HDMeshes/120k` 冷建图与内存峰值门禁（附超时保护与 `scripts/**`/`asset-pipeline/**` 触发路径），收严 `check-quality-gates.mjs` 漏检项，清理 `ShotTour` 无效网页对照，并补齐 `!ShotTour` 顶栏安全区冒烟校验。

Wave 2（24 部历史剧本离线固定省界与 `hotpack-v8` 隔离发布）、Wave 3（常驻 `WorldSoA` 权威热循环与跨海护航/声明式战役 AI）、Wave 4（ProMotion 温控分级与全站 UI 存量清查）**不在本稿展开具体改造方案**，仅在技术方案中保留最小接口预留，避免返工并控制上下文与变更面。

---

## The Problem

在 iPhone 13 Pro Max 实机试玩 `v38.9.1` 时，玩家遇到 4 类叠加故障，而现有远程 CI 未拦截其中任何一项：

1. **120K 最高细节开局永久卡死且无反馈、无法真取消**
   - 玩家点击开局后，加载卡左下角文案固定停在 `"正在生成地形"`，右下角固定停在 `"筹算阶段 1/4"`，既无真实阶段推进，也没有已耗时显示或慢加载降级入口（原 `FoundingView` 的 20 秒放弃提示被 `LaunchingBackdropView` 遮挡，玩家根本看不到）。
   - 底层在 `foundingStage == 0` 内串联执行多处高复杂度无索引扫描、海量 `String` / `[Int]` 临时堆分配与 `while found == nil` 按 `1.15×` 逐级加 `cityCount` 的全轮重试；进入阶段 `2/4` 后 `SeaGraph.harbors` 又存在 `O(P × F)`（约 7.68 亿次含临时数组分配）的暴力点包含。
   - 建图在单 `actor NativeHost` 内同步阻塞且无取消检查；玩家点「返回标题」仅重置 UI，旧任务继续占死 actor，立即重开新局会排在旧任务后面继续卡住，且旧任务退出时的 `defer` 会误清**新局**的防重入锁 `launchInFlight`。

2. **6 GB 机身内存峰值无防护、存在并发双读与 Web 引擎回退风险**
   - 启动预热与标题背景图/立即开局之间缺乏 single-flight 去重，且 `loadCreationInputs()` 在读盘前释放互斥锁，容易触发 120K 二进制并发双读。
   - `creationInputsCache` 永不驱逐，多档分辨率输入同时常驻；`HistoricalBasemaps` 启动即全量加载 `20k/60k/120k` 三套底图与剧本掩膜；`CreationMap` 在直传模式下仍执行冗余 `JSON` 往返与完整 `Base64` 编码并分配约 36 万个 `JS` 对象；开局有战事时会构造两次 `NativeEngine`；`MapRenderer.prepared` 在取消/异常中止窗口未主动置空（正常挂载已由 `MapRenderer.swift:658` 释放）。
   - 非历史剧本若在 60K/120K 建图失败，会回退到 `WKWebView` 网页引擎，直接触碰 WebContent 内存上限。
   - `CrashBreadcrumb` 仅写 `UserDefaults` 且建图内部零子阶段打点，iOS Jetsam 强杀后无法定位卡死或爆内存的具体阶段。

3. **加载页与国家页存在直接可见的布局错乱与规范违规**
   - `LaunchingBackdropView` 被内外双重 `.ignoresSafeArea()` 包裹，导致 `GeometryReader` 读取 `geo.safeAreaInsets.top == 0`，右上角「返回标题」按钮停在距物理屏顶 `12pt` 处，直接撞进灵动岛/状态栏；`FoundingView` 右上角按钮高仅 `34pt` 且硬编码 `10pt` 顶距；`GeneratingView` 没有任何取消/返回入口。
   - 打开国家页（尤其从州郡跳转带返回栈时），顶部连续叠加 `GamePanelBackRow` 通栏横线、`SheetHeader` 缩进横线、`StatStrip` 3 条竖线与底线、`ChipPicker` 底线与 `1.8pt` 朱砂下划线、概览四维简报上下线及 `Group2` 上下线，形成 4–6 层平行横线；进入概览二级页时还叠出双返回栏，关闭钮位置随栈深度跳变，`GamePanelBackRow` 返回钮高仅 `30pt`（低于 `44pt` 规范），首开 `48ms` 延迟挂载与 `LazyVStack` 叠加造成高度跳动。

4. **远程 CI 存在系统性盲区，制造「全绿假象」**
   - 仓库仅提交 `20k` 资产，`HDMeshes/120k/*`（约 `46 MB`）不在 Git 中；相关单测仅写 1 字节假文件测路径存在性，`LieguojiBench` 写死 `20k`。
   - `core-linux` 未设 `timeout-minutes`（默认 360 分钟），触发路径遗漏 `scripts/**` 与 `asset-pipeline/**`。
   - `screenshots` 仅手动触发、显式排除 `Max` 机型，且 `if !ShotTour.on` 直接隐藏了加载页右上角「返回标题」按钮。
   - `scripts/check-quality-gates.mjs` 只检查 `Color.red` 等系统色名而漏掉 40+ 处 `Color(red:green:blue:)`，`smallFrameRe` 只统计打印从不阻断，也不检查 `detent > 0.89`。

**为什么必须按 Wave 1（3 个连续版本）先止血**：开发机为 Windows 10（无本地 Xcode/Swift），一切 Swift 编译、单测与打包都依赖远程 CI。先恢复 120K 可进图、修清高频 UI 缺陷并闭合 CI 门禁，才能为 Wave 2–4 的离线省界、军队 AI 与 `WorldSoA` 改造提供可靠的安全网；拆为 `.2 / .3 / .4` 保证每次推送改动集中、定位直接、回滚粒度清晰。

---

## Goals

* **G1 — 解除 120K 卡死并建立可测建图耗时预算（`v38.9.2`）**
  * iPhone 13 Pro Max（A15，6 GB RAM，已装 `hotpack-v7`）在 120K 最高细节档下可稳定完成建图并进入对局，消除无限停留在 `1/4` 的现象。
  * 目标红线（真机实测为准）：随机与历史 120K 冷建图 `≤ 6s`（已由作者裁决 `OQ1` 采用通用加速 + 共享 `UniformGrid2D` 索引）；命中快照二次进图 `≤ 1.5s`。
  * `LieguojiBench --tier 120k` 在 Linux CI 实测并记录冷建图分段耗时，设置确定性上限断言。

* **G2 — 压低峰值内存并消除双读与多档常驻（`v38.9.2`）**
  * iPhone 13 Pro Max 120K 建图与入局阶段峰值物理内存 `< 1.8 GB`；Linux `core-linux` 代理门禁 `VmHWM < 700 MB`。
  * `creationInputsCache` 改为单槽位（容量 `1`），启动预热与开局读盘实行 single-flight 去重；底图与剧本掩膜按当前选中分辨率档位按需加载。
  * 直传建图路径消除冗余 `JSON` 往返与 `Base64` 编码、消除开局有战事时的二次 `NativeEngine` 构造；在取消/异常路径补齐 `MapRenderer.prepared = nil`（正常挂载路径已由 `MapRenderer.swift:658` 释放）。
  * 严禁 60K/120K 建图失败时回退 `WKWebView` 网页引擎。

* **G3 — 真实进度、真取消、慢加载降级与可观测性（`v38.9.2` + `v38.9.3`）**
  * 建图子阶段进度与中文提示文案同步更新（不再全程停在 `"正在生成地形"` / `1/4`）。
  * 用户点击「返回标题」后 `≤ 1s` 内返回标题页；后台建图脱离 `NativeHost` actor 并在循环检查点响应取消，释放中间态且不阻塞后续新局；`launchInFlight` 绑定 `worldEpoch` / `launchToken`，杜绝旧任务误清锁。
  * 冷建图超过 `8–10s` 时，主加载卡直接展示已耗时与「取消返回」「改用 60K 快速开局」按钮；建图失败弹窗提供一键降级重试。
  * 建图子阶段写入轻量持久化原子面包屑（含子阶段标识与当前内存占用 MB），支持 iOS Jetsam 重启后定位。

* **G4 — 修复加载页与国家页阻塞级 UI 缺陷（`v38.9.3`）**
  * 收敛 `.generating` / `.founding` 与双 `foundingStage` 为单一 `LaunchStore` 状态源。
  * 加载页右上角「返回标题」严格位于状态栏/灵动岛安全区下方，全态触控热区 `≥ 44×44pt`；`GeneratingView` 补齐退出按钮；移除加载页裸 `Color(red:green:blue:)`。
  * 国家页与面板容器遵循「容器负责边线、内容不自画重复外框」，消除顶部 4–6 层平行横线与通栏/缩进混用，消除双返回条叠层，固定关闭钮唯一视觉锚点，返回钮与国家页内关键控件补足 `≥ 44×44pt` 热区，消除首开 `48ms` 重排跳动。

* **G5 — 闭合远程 CI 120K 与 UI 静态/冒烟门禁（`v38.9.4`）**
  * `core-linux` 每次 `push` / `PR` 自动缓存/拉取并 SHA-256 校验 `HDMeshes/120k/*`，执行真实 120K 建图与 `VmHWM` 门禁，配置明确 `timeout-minutes`；补齐 `scripts/**` 与 `asset-pipeline/**` 触发路径。
  * `scripts/check-quality-gates.mjs` 补齐内联 `Color(red:green:blue:)` / `.gray`、`smallFrameRe`（`< 44pt`）与 `detent > 0.89` 阻断规则（存量债采用基线/棘轮，新增即 fail）。
  * 移除 `ShotTour` 中的 `timeWebFounding`；增设覆盖 `!ShotTour` 顶栏安全区与国家页顶部的轻量冒烟校验。

* **G6 — 兼容保护、发布纪律与 Wave 2–4 接口预留（全程）**
  * 既有 489 项网页 Golden Tests 零漂移，既有 `LGC4` 存档 100% 可正常读取。
  * `v38.9.2`、`v38.9.3`、`v38.9.4` 逐级递增 `MARKETING_VERSION` 与 `CURRENT_PROJECT_VERSION`（`291/292/293`），玩家更新说明不含内部类名或工程黑话，每版打独立 Git Tag 保留回退基线。
  * 为 Wave 2–4 预留最小接口边界（离线固定拓扑加载协议、`HotPack` 版本字段与 `ScenarioSnapshotCache` 键扩展位、`WorldSoA` 只读/可写边界、CI 门禁扩展点），不提前实现 Wave 2–4 主体逻辑。

---

## Non-Goals

* **NG1 — 不在 Wave 1 重做 24 部历史剧本离线固定省界或发布 `hotpack-v8`**：外部历史矢量数据源编译、`LGG2 v3` 固定 `cellProvince` 与新热更包资产上传全部归入 **Wave 2**（`v38.9.5–v38.9.9`）。
* **NG2 — 不在 Wave 1 覆写线上 `hotpack-v7-manifest.json`**：避免破坏未升级的 `v38.9.1` 及更早线上客户端。
* **NG3 — 不在 Wave 1 全面重构香港等飞地几何掩膜与 24 剧本城市名库**：含 `uk_1946` ISO 错配在内的全图地名/飞地精度问题留待 **Wave 2** 随权威城市库一并收口，避免在即将淘汰的运行时掩膜上反复打补丁。
* **NG4 — 不在 Wave 1 改造军队 AI、跨海护航或切换 `WorldSoA` 为唯一可写源**：归入 **Wave 3**（`v39.0.0–v39.0.4`）。
* **NG5 — 不在 Wave 1 清零全站存量裸色、`< 44pt` 热区、`> 0.89` detent 与 `.repeatForever` 动画**：Wave 1 仅修复加载页、国家页与面板返回栏，其余页面通过静态门禁锁死存量上限（禁止新增），统一在 **Wave 4**（`v39.0.5–v39.0.7`）清零。
* **NG6 — 不在 Wave 1 接入 `TerrainComputePipeline` 或改动 ProMotion 温控状态机**：前者在 [concepts_brief.md](file:///c:/Users/Administrator/.gemini/antigravity/brain/5b3ce21c-2658-4160-a271-cea10cfb361c/concepts_brief.md) 已标记为冗余死代码，后者归入 **Wave 4**。
* **NG7 — 不删除 `JS` 兼容层或改动 `src/` 网页端推演规则**，不新增战线画笔、和平会议、租借法案等玩法功能。

---

## Open Questions

* **OQ4（延续至 Wave 2–4 的前置未决项，不阻塞 Wave 1 起草）**：历史剧本是否锁定单套权威固定省界（取消 3 档粒度滑块）；Wave 3 `LGCP` 声明式战役包首批覆盖 4–6 部核心大战还是分批覆盖全部 24 部；Wave 4 是否删除 `TerrainComputePipeline.swift` 死代码。

> 注：原 `OQ2`（静态门禁存量处理）按仓库 `check-quality-gates.mjs` 既有 `MAX_RAW_COLORS` 惯例收口为顶部数字棘轮上限；原 `OQ3`（CI 120K 资产拉取失败策略）收口为直连 GitHub Release、重试 3 次、SHA-256 校验与失败即阻断。

---

## Critical User Journeys (CUJs)

### CUJ 1：120K 最高细节冷开局正常入局

* **Given**：玩家使用 iPhone 13 Pro Max（6 GB RAM），已安装 `v38.9.2+` 与 `hotpack-v7`（含 `HDMeshes/120k`），分辨率设为 `120K 史诗`、州郡粒度设为最高，且目标剧本/随机图尚无本地 `LGS1` 快照。
* **When**：玩家在标题页/选图页点击开局进入新世界。
* **Then**：
  * 加载页实时按真实子阶段更新中文说明与进度（不再永久停在 `"正在生成地形"` 与 `1/4`）；
  * 建图在预算时间内完成并进入地图（峰值物理内存 `< 1.8 GB`，不触发 Jetsam 强杀，不回退 `WKWebView`）；
  * 后台释放临时建图输入与 `MapLayers.Prepared` 副本，仅保留单档活跃缓存；
  * 首日纯净快照落盘后，二次重开同一剧本在 `≤ 1.5s` 内完成入局。

### CUJ 2：建图途中取消返回标题并立即重开另一局

* **Given**：玩家正在 120K 建图过程中，处于主加载页（含剧本导览卡、纯生成态或展卷前准备态）。
* **When**：玩家点击右上角「返回标题」按钮，回到标题页后在 1 秒内立即点击另一个剧本或随机地图开局。
* **Then**：
  * 「返回标题」按钮完整位于状态栏/灵动岛安全区下方，无遮挡且点击热区 `≥ 44×44pt`；
  * 点击后 `≤ 1s` 切回标题页；
  * 旧建图任务在协作取消检查点中止并释放中间内存，不占死 `NativeHost` actor；
  * 新局立即开始计算，不排在旧任务之后；旧任务退出时的清理逻辑不会误清当前新局的 `launchInFlight` 防重入锁，也不会把旧世界状态写回屏幕。

### CUJ 3：建图慢加载或异常时的降级恢复与事后诊断

* **Given**：玩家在老设备、低内存压力或缺失/损坏的 120K 热更包环境下发起 120K 开局。
* **When**：冷建图耗时超过 `8–10s`，或建图过程中抛出校验/数据错误，或进程被 iOS Jetsam 终止后玩家重新打开 App。
* **Then**：
  * 超过 `8–10s` 时，主加载卡直接显示已耗时与「取消返回」「改用 60K 快速开局」两个可点击操作（热区 `≥ 44pt`），不再被隐藏在不可见视图层中；
  * 若建图抛错，错误弹窗明确给出原因摘要与「改用 60K 重试 / 改用 20K 重试 / 返回标题」按钮，不静默回退 `WKWebView`；
  * 若发生 Jetsam 强杀，下次启动可从持久化面包屑文件读出最后停留的建图子阶段与当时内存占用（MB）。

### CUJ 4：从州郡详情跳转打开国家页并进入概览二级子页

* **Given**：玩家已进入对局（竖屏底部抽屉或横屏右侧弹性侧栏），先点选任意州郡打开州郡面板。
* **When**：玩家从州郡面板跳转打开所属国家页，切换五页签，再点入概览二级子页（如奇观/财政/档案）并返回。
* **Then**：
  * 国家页顶部仅保留清晰、对齐的单层分割线，无 4–6 条平行横线贴脸叠层，无通栏与缩进线混用；
  * 进入概览二级子页时不再垂直叠出两条 `< 返回...` 横栏；
  * 关闭按钮在有/无导航历史栈时保持固定视觉锚点，不随深度跳变；
  * 返回按钮与关键交互控件点击热区 `≥ 44×44pt`；
  * 国家页首开与页签切换无 `48ms` 延迟挂载引起的明显高度跳动。

### CUJ 5：推送变更触发远程 CI 120K 与 UI 规范拦截

* **Given**：开发者在 Windows 10 上修改 `ios-native/Core`、`ios-native/App`、`scripts/check-quality-gates.mjs` 或 `asset-pipeline/` 并推送至 `main` 或发起 PR。
* **When**：GitHub Actions 运行 `ios-native-unsigned.yml`。
* **Then**：
  * `quality-gates` 正常触发并拦截任何新增 `Color(red:green:blue:)` / 裸色、`< 44pt` 热区、`detent > 0.89`、`.font(.system)`、禁词与黑话更新日志；
  * `core-linux` 在显式 `timeout-minutes` 限制内完成 489+ 既有单测（含 Golden Tests 零漂移）以及基于 SHA-256 校验过的真实 `HDMeshes/120k` 的建图耗时与 `VmHWM < 700 MB` 基准校验；
  * 模拟器 UI 冒烟不再执行 `timeWebFounding`，且能真实渲染并校验加载页右上角「返回标题」顶栏安全区与国家页顶部布局。

---

## Technical Plan (Architecture)

> **已锁定架构裁决（`OQ1`）**：作者选定「跨模式通用加速 + 复用轻量 `UniformGrid2D` 均匀网格索引同步加速历史分州与上采样」。`UniformGrid2D` 本体在 Wave 2 后继续复用于港口、随机/自绘与渲染；仅 `Regions.partitionWithinBordersWithFaces` 内约 30–40 行调用代码标记为 Wave 2 退役点。
>
> **源码复核修正**：核查 [MapRenderer.swift](file:///d:/游戏/架空地图模拟器/ios-native/Render/MapRenderer.swift#L657-L658) 确认正常挂载时已执行 `Self.prepared = nil`，与 [concepts_brief.md](file:///c:/Users/Administrator/.gemini/antigravity/brain/5b3ce21c-2658-4160-a271-cea10cfb361c/concepts_brief.md) 中「上传后未释放」的表述存在偏差；真正滞留窗口位于取消/异常中止路径，本稿在对应清理点补齐 `MapRenderer.prepared = nil`。

### 总体数据流与版本边界

```mermaid
flowchart LR
    UI["TitleView / NewWorldSheet"] --> GM["GameModel (launchToken / worldEpoch)"]
    GM --> LS["LaunchStore (@Observable 单一状态源)"]
    LS --> LO["LoadingOverlay (外层保留 SafeArea)"]
    GM --> WCR["Off-Actor WorldCreationRunner (Task.detached)"]
    WCR --> SF["Single-Flight InputsLoader (单槽位 LRU=1)"]
    SF --> HB["HistoricalBasemaps (按活跃档位按需加载)"]
    WCR --> NC["NativeCreation.generate (CreationContext + CancellationFlag)"]
    NC --> UG["UniformGrid2D + EdgeID + 保序 Adjacency"]
    NC --> TP["ScenarioTopologyProvider (Wave 2 预留空壳)"]
    NC --> CB["CrashBreadcrumb (原子文件落盘 stage + memMB)"]
    WCR -- "校验 revision 且未取消" --> NH["actor NativeHost.adoptCreated (轻量提交)"]
    NH --> MR["MapRenderer (挂载取走并置空 prepared)"]
```

---

### 一、`v38.9.2`（Build `291`）：120K 建图算力止血

#### 1.1 共享 `UniformGrid2D` 均匀空间网格桶

在 `ios-native/Core/Sources/LieguojiCore/02_GeographyGIS/` 新增无状态值类型 `UniformGrid2D`（`Sendable`），采用平坦 CSR 索引布局（`offsets: [Int]`、`items: [Int]`），避免嵌套 `[[Int]]` 堆碎片。行列数按 `sqrt(itemCount)` 钳位至 `[32, 256]`，提供点插入、AABB 线段/三角面插入、点邻域遍历与逐圈递增半径最近邻查询（平手时严格按 `itemIndex` 升序决胜，保持与原线性扫描完全一致的确定性）。

`UniformGrid2D` 统一接入 5 处高复杂度热点：

| 接入点 | 文件与现状行号 | 原复杂度（120K / 3,200 州） | 改造后复杂度 | Wave 2 生命周期 |
| :--- | :--- | :--- | :--- | :--- |
| 港口三角面定位 | [SeaGraph.swift](file:///d:/游戏/架空地图模拟器/ios-native/Core/Sources/LieguojiCore/02_GeographyGIS/SeaGraph.swift#L144-L163) | `O(P × F) ≈ 7.68 亿`（且每次 `(0..<3).map` 堆分配） | `O(P)` 均摊 + 3 次标量叉积零分配 | 长期保留 |
| 地貌印章与浮雕避城 | [MapLayers.swift](file:///d:/游戏/架空地图模拟器/ios-native/Core/Sources/LieguojiCore/02_GeographyGIS/MapLayers.swift#L361), `#L458` | `O(C × P) ≈ 3.84 亿` | `O(C)` 均摊 | 长期保留 |
| 历史未命中陆面最近邻 | [Regions.swift](file:///d:/游戏/架空地图模拟器/ios-native/Core/Sources/LieguojiCore/02_GeographyGIS/Regions.swift#L258-L270) | `O(unowned × owned)` | 逐圈扩桶（保留跨海兜底） | 历史路径 Wave 2 退役 |
| 历史锚点吸附 | [Regions.swift](file:///d:/游戏/架空地图模拟器/ios-native/Core/Sources/LieguojiCore/02_GeographyGIS/Regions.swift#L378-L399) | `O(A × F) ≈ 4 亿+` | 逐圈扩桶（受 `maxSnapDistSq` 上界裁剪，都城不限） | 历史路径 Wave 2 退役 |
| 历史大河分界阻力 | [Regions.swift](file:///d:/游戏/架空地图模拟器/ios-native/Core/Sources/LieguojiCore/02_GeographyGIS/Regions.swift#L496-L516) | `O(E × R)` 全量扫河段 | 河段 AABB 写入网格桶，边中点仅查单桶 | 历史路径 Wave 2 退役 |

同步优化 [HistoricalBasemaps.swift](file:///d:/游戏/架空地图模拟器/ios-native/Core/Sources/LieguojiCore/02_GeographyGIS/HistoricalBasemaps.swift#L728-L799) 的 `upsampleScenarioGISFrom20K`：
- 当 `radius in [1, 2, 4, 8, 16]` 未命中有效陆格时，不再对每个孤立点执行 `for idx in srcOwners.indices`（`O(N × 20,000)`）；改为先在 20K `Ref20KGrid` 桶网格上做一次多源 BFS 预填最近非空桶，将最坏查询压至 `O(1)` 桶定位。

#### 1.2 整型拓扑键与保序 `Adjacency`（`Regions.swift`）

- **`Vertex` 零字符串化**（[Regions.swift](file:///d:/游戏/架空地图模拟器/ios-native/Core/Sources/LieguojiCore/02_GeographyGIS/Regions.swift#L7)）：新增 `public let id: UInt64`（原始格点 `i` 编码 `UInt64(i)`；海岸插值点 `(a < b)` 编码 `(1 << 63) | (UInt64(a) << 31) | UInt64(b)`，支持超过 20 亿顶点）。原 `public var key: String` 改为惰性计算属性（仅调试/外部调用时拼 `"p\(i)"` 或 `"e\(a):\(b)"`），保外部源码兼容。
- **值类型边键 `EdgeID`**：以 `struct EdgeID: Hashable, Sendable { let lo: UInt64; let hi: UInt64 }`（16 字节栈值，零堆分配）替换 `landFaces`、`edgeOwner` 与 `mergeRing`（`#L14-L77`）中的 `String` 拼接键。
- **保序 `Adjacency` 墓碑索引**（`#L81-L87`）：Golden Tests 依赖 JavaScript `Map` 的插入顺序（`delete` 后再 `set` 追加到末尾），因此**不能使用破坏顺序的 swap-remove**。改为 `keys: [Int]` + `indexByKey: [Int: Int]` + `tombstones: Int`，`delete(k)` 将 `keys[pos] = -1`（`O(1)`），当 `tombstones > keys.count / 2` 时原地压缩；遍历跳过 `-1`，既保逐位确定性又消除 `keys.removeAll` 线性开销。

#### 1.3 `CreationGeography.buildTravel` 去分配与重试风暴切断

- **复用 `landFaces`**：`openingWithNames` 将 `Regions` 已生成的陆地三角面直接传入 `buildTravel(..., precomputedFaces:)`，跳过 [CreationGeography.swift](file:///d:/游戏/架空地图模拟器/ios-native/Core/Sources/LieguojiCore/02_GeographyGIS/CreationGeography.swift#L99) 的第二次全量三角裁剪。
- **值类型 `TriKey`**：将第 97 行 `[Int]` 排序数组字典键（120K 约 24 万次堆分配）替换为 `struct TriKey: Hashable { let a, b, c: UInt32 }`（构造时 3 次比较排升序）。
- **自适应粗格分桶**：将第 92–94 行硬编码 `32×32` 改为按 `provinces.count` 选择 `32`（`≤ 480` 州）、`64`（`≤ 1,600` 州）或 `128`（`> 1,600` 州），将 3,200 州每桶均摊多边形点包含数降至原来的 `1/16`。
- **切断重试风暴**（[NativeCreation.swift](file:///d:/游戏/架空地图模拟器/ios-native/Core/Sources/LieguojiCore/02_GeographyGIS/NativeCreation.swift#L158-L169)）：
  - 将 `upsampleScenarioGISFrom20K` 与 `bakedScenarioGIS` 查询提到 `while found == nil` 之外，整局只执行 1 次；
  - 历史剧本取消无上限 `1.15×` 递增至 `4800` 的循环，改为**最多重试 2 次**；`buildTravel` 改为返回结构化诊断结果（区分 `emptyProvince` / `ambiguousFace` / `areaMismatch` / `nonManifoldEdge`），超限即抛出含诊断码的 `CreationError` 供前端弹出降级重试卡。随机/自绘保留原步进逻辑并接入取消检查。

#### 1.4 消除冗余 `Base64`/`JSON` 往返与二次 `NativeEngine` 构造

- [CreationMap.swift](file:///d:/游戏/架空地图模拟器/ios-native/Core/Sources/LieguojiCore/02_GeographyGIS/CreationMap.swift#L864-L897)：当 `wantDirectWorldMap == true` 时，直接构造 Swift `WorldMeta` 结构体与 `WorldMap(binary: out, meta: directMeta)`，跳过 `meta.jsonData` → `JSONDecoder` 往返与 `out.base64EncodedString()`（仅在旧路径/需要序列化 `statics.map` 时惰性生成）；将第 864 行 `"grid": "20k"` 修正为按 `g.points.count` 映射的 `"20k" / "60k" / "120k"`；`labelGrid` 改以原生 `[Float]` / `[Int32]` 伴随结构存储，消除 120K 下约 36 万个 `JS` 对象分配（旧 `statics.labelGrid` 接口按需惰性投影）。
- [NativeCreation.swift](file:///d:/游戏/架空地图模拟器/ios-native/Core/Sources/LieguojiCore/02_GeographyGIS/NativeCreation.swift#L203), `#L245`：开局存在战事时，将内部创建的 `NativeEngine` 挂入 `NativeCreation.World.prebuiltEngine` 交接给 [NativeHost.swift](file:///d:/游戏/架空地图模拟器/ios-native/App/NativeHost.swift#L1809) 复用，消除二次静态几何与 `TravelGraph` 挂载。

#### 1.5 建图期 `static var` 去污染（`CreationClimateConfig`）

- 新增 `public struct CreationClimateConfig: Sendable { public var north, south, precipitationInput, temperatureOffset: Double }`。
- `NativeCreation.generate`、`Climate.surface` 与 `Climate.grid` 接收显式 `climate: CreationClimateConfig`（默认参数回读 [Climate.swift](file:///d:/游戏/架空地图模拟器/ios-native/Core/Sources/LieguojiCore/02_GeographyGIS/Climate.swift#L27) 旧 `static var`，保持 Golden Tests 与既有单测零签名破坏）。
- 仅在单机 `adoptCreated` 提交瞬间同步 `UnitKinds` 与 `Armies.bridge`/`homeCells`/`CombatReader.borders`/`War26.ports`，禁止后台被取消的建图任务覆写当前活跃对局的全局静态表。

---

### 二、`v38.9.2`（Build `291`）：Actor 解耦、真取消、内存驻留与可观测性

#### 2.1 脱离 `NativeHost` Actor 与协作取消

- **跨平台 `CancellationFlag`**（同时支持 iOS 与 Linux `swift:5.10` 容器）：封装 `NSLock` + `Bool`（供后台建图循环每 `1024` 步批量读取 1 次，摊销开销可忽略），在取消时与 `Task.isCancelled` 联动。
- **两段式 `NativeHost.create`**：
  1. `nonisolated` 后台执行：`Task.detached(priority: .userInitiated)` 中调用 `InputsLoader.load(tier:)` 与 `NativeCreation.generate(..., cancelFlag:)`，**全程不占用 `actor NativeHost` 执行器**。
  2. Actor 原子提交：回到 `actor NativeHost`，校验 `advances.revision == revision && !cancelFlag.isCancelled` 后调用 `adoptCreated(_:)`；若已取消或世界已切换，直接丢弃 `World` 并释放内存。
- **取消检查点**：`Regions.landFaces`、`Regions.partitionWithinBordersWithFaces`（锚点循环 & Ward 堆合并）、`Regions.partition`、`SeaGraph.init` / `harbors`、`CreationGeography.buildTravel`、`upsampleScenarioGISFrom20K`、`MapLayers.prepare`。
- **Token 化防重入锁**：`GameModel` 每次调用 `launchNewWorld` / `launchHistoricalScenario` 分配递增 `launchToken: UInt64`（写入 `launchStore.activeToken`）。`Task` 的 `defer` 仅在 `launchStore.activeToken == token` 时将 `launchInFlight` 置 `false`；`cancelGeneration()` 立即置 `activeCancelFlag.cancel()`、递增 `worldEpoch` 与 `activeToken`、清 `MapRenderer.prepared = nil` 并返回标题页。

#### 2.2 单槽位缓存、Single-Flight 读盘与按需图集

- **单槽位 `creationInputsCache`**：容量硬锁为 `1`（仅驻留最近一次活跃 `MapResolutionTier`）。切换至 60K/120K 前先置空旧档并触发 `autoreleasepool` 回收；发起 120K 建图前释放标题页 20K backdrop 冗余顶点缓冲；统一 `GameModel.previewInputs` 与 `NativeHost` 底层 `TerrainGraph`/`TerrainDocument` 共享引用。
- **Single-Flight `InputsLoader`**：将 [NativeHost.swift](file:///d:/游戏/架空地图模拟器/ios-native/App/NativeHost.swift#L1764-L1788) 改为在 `inputsLock` 下登记/复用 `[MapResolutionTier: Task<CreationMap.Inputs, Error>]`，[LieguojiApp.swift](file:///d:/游戏/架空地图模拟器/ios-native/App/LieguojiApp.swift#L31) 启动预热与用户立即开局等待同一个 `Task`，杜绝并发双读 120K 二进制。
- **按需加载底图与剧本掩膜**：[HistoricalBasemaps.swift](file:///d:/游戏/架空地图模拟器/ios-native/Core/Sources/LieguojiCore/02_GeographyGIS/HistoricalBasemaps.swift#L496-L508) 新增 `loadAtlasDirectory(_:forTier:)`，仅读活跃档位对应的 `basemaps*.bin` / `scenarios_gis*.bin`（仅 60K/120K 缺失匹配掩膜触发上采样时才懒加载 `20k` 掩膜）；切档时主动清除非活跃高精掩膜释放内存。`mergeBasemaps` 因 `isCompatibleBounds` 丢弃条目时记录结构化警告至 `CrashBreadcrumb`，不再静默连带丢弃 `scenarios_gis_120k.bin`。
- **阻断 60K/120K 回退 `WKWebView`**：[GameModel+FoundingAndEvents.swift](file:///d:/游戏/架空地图模拟器/ios-native/App/GameModel+FoundingAndEvents.swift#L20-L28) 仅允许 `standard20K` 且非历史剧本回退 `ensureLegacyEngine()`；`high60K` / `ultra120K` 失败直接抛错走降级弹窗。

#### 2.3 细粒度进度与持久化原子面包屑

- **6 阶段真实进度契约**：

| `stageIndex` | `code` | 中文 `note`（同步写入 `LaunchStore.note`） | 触发位置 |
| :---: | :--- | :--- | :--- |
| `0` | `load_inputs` | `正在载入舆图网格` | `InputsLoader.load(tier:)` 开始 |
| `1` | `terrain` | `正在生成地形与水系` | 高程生成、`carveRiverValleys`、`Climate.surface` |
| `2` | `partition` | `正在划定州郡疆域` | `openingWithNames` / `Regions` 聚类 |
| `3` | `travel` | `正在构建陆海路网与港口` | `SeaGraph`、`buildTravel`、`harbors` |
| `4` | `forces` | `正在部署列国政权与部队` | `CreationForces`、历史覆写、外交 |
| `5` | `layers` | `正在装配舆图渲染层` | `CreationMap.buildWithDirect`、`MapLayers.prepare` |

- **原子文件面包屑**（[CrashBreadcrumb.swift](file:///d:/游戏/架空地图模拟器/ios-native/App/CrashBreadcrumb.swift)）：保留既有 `UserDefaults` 键兼容「设置 → 诊断」界面，同时每次 `mark(_:)` 原子覆写 `Library/Caches/lgj_last_breadcrumb.txt`（内容为 `stage|physFootprintMB|tier|scenarioId|epochSec`，单次 `< 128B`；仅在生命周期与 6 个建图子阶段写入，零帧循环 I/O）。冷启动 `install()` 优先读取该文件作为 `previousStage` 兜底，捕获 `UserDefaults` 来不及刷盘的 Jetsam 强杀现场。

---

### 三、`v38.9.3`（Build `292`）：加载态收敛与关键 UI 修复

#### 3.1 单一 `LaunchStore` 状态机

- 删除 `MapController.foundingStage`（[MapView.swift](file:///d:/游戏/架空地图模拟器/ios-native/Render/MapView.swift#L323)）。
- 合并 `GameModel.Phase` 中重复的 `.generating` 与 `.founding` 渲染分支为单一 `.loading`（或保留枚举别名映射避免大面积改调用点，外层路由统一走 `LaunchOverlayHost`），所有进度由 `@Observable LaunchStore` 唯一持有：`mode`（`.founding` / `.loadingSave` / `.revealing`）、`activeToken`、`stageIndex`、`stageTotal`（`6`）、`note`、`startedAt: Date`、`readyToEnter`、`revealStarted`、`currentTier`。
- `LieguojiApp.swift:57-77` 不再同时叠挂 `LaunchingBackdropView` + `GeneratingView` + `FoundingView`，消除提示互相遮挡。

#### 3.2 加载页安全区、统一顶栏与慢加载降级

- **安全区修复**：移除 [LieguojiApp.swift](file:///d:/游戏/架空地图模拟器/ios-native/App/LieguojiApp.swift#L66) 与 [TitleViews.swift](file:///d:/游戏/架空地图模拟器/ios-native/App/TitleViews.swift#L2724) 套在 `GeometryReader` 外层的 `.ignoresSafeArea()`。仅让背景材质层（`MemorialPaper`、`RadialGradient`、`InkHills`）调用 `.ignoresSafeArea()`，前景 `VStack` 直接遵守系统安全区并附加 `padding(.top, 8)`（灵动岛机型自动落于安全区下方）。
- **共享 `LoadingTopBar`**：供 `LaunchingBackdropView`、`GeneratingView`、`FoundingView` 复用；右上角按钮视觉胶囊高 `36pt`，外层 `.frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())` 满足 [UI_DESIGN_SPEC.md](file:///d:/游戏/架空地图模拟器/docs/UI_DESIGN_SPEC.md#L50)；「返回标题」使用左返回箭头图标，「跳过展卷」使用 `.play`；`GeneratingView` 接入取消回调支持读档中途退回标题。
- **裸色替换**：[TitleViews.swift](file:///d:/游戏/架空地图模拟器/ios-native/App/TitleViews.swift#L2533) 改为 `Theme.seaColor(ocean)`。
- **慢加载恢复与失败降级**：
  - `LaunchingBackdropView` 底部行动坞通过低频 `1 Hz` `TimelineView` 计算 `elapsed = now - launchStore.startedAt`；当 `elapsed >= 8s` 且 `!ready` 时，直接就地展开恢复条：显示 `已耗时 Xs`、**「取消返回」**与**「改用 60K 快速开局」**（当前为 60K 时显示「改用 20K 快速开局」，20K 时仅显示「取消返回」），按钮热区均为 `≥ 44pt`。
  - [LieguojiApp.swift](file:///d:/游戏/架空地图模拟器/ios-native/App/LieguojiApp.swift#L139-L142) 失败弹窗扩展可选 `LaunchFailureContext`（记录失败的 `NewWorld` 参数与档位），在 120K/60K 建图失败时直接提供「改用 60K 重试」「改用 20K 重试」「知道了」。

#### 3.3 国家页线条叠层、双返回条、关闭钮锚点与首开跳动

```text
改造前（从州郡进国家页再进二级页，最多 6 条平行线 + 2 条返回栏）:
  [GamePanelBackRow] ────────── (通栏 0.75pt, 返回钮 30pt)
  [EditorialSubPageBar] ─────── (缩进 22pt, 第 2 条返回栏!)
  [SheetHeader]       ───────── (缩进 22pt)
  [StatStrip]         ───|──|── (3 竖线 + 缩进 22pt 底线)
  [ChipPicker]        ════════─ (1.8pt 朱砂条 + 缩进 22pt 底线)
  [miniBrief]         ───────── (顶线 + 底线)
  [Group2]            ───────── (顶线 + 底线)

改造后（单边界归属，固定锚点，每处仅 1 条缩进 22pt 细线）:
  [GamePanelBackRow]  ───────── (缩进 22pt; 代理页内二级返回; 返回钮 >=44pt; 侧栏关闭钮固定右上角)
  [SheetHeader]       ───────── (缩进 22pt; 标题与四格数值唯一分界)
  [StatStrip]           |  |  | (仅保留列间竖线，取消底线，由下方 ChipPicker 统一收底)
  [ChipPicker]        ══─────── (1.8pt 朱砂激活条 + 缩进 22pt 底线)
  [miniBrief / Group2]          (相邻区块间单线分隔，禁止双线贴脸)
```

- **关闭钮锚点固定**：横屏侧栏 `GameSidePanelOverlay` 顶部统一由单行 `SidePanelChromeBar` 持有右上角 `CardCloseButton`（无论 `lastTrail` 是否为空位置恒定）；`SheetHeader` 在 `inSidePanel` 模式下不再重复渲染关闭钮。
- **双返回条消重**：通过轻量 `Binding`/回调让 `NationSheet` 在 `overviewSub != nil` 且 `hasBackBar == true` 时将子页标题与「返回概览」动作托管给外层 `GamePanelBackRow`，不再在页内叠画第二条 `EditorialSubPageBar`。
- **消除 `48ms` 首开跳动**：[NationSheet.swift](file:///d:/游戏/架空地图模拟器/ios-native/App/NationSheet.swift#L232-L240) 命中 `cachedNationInfo`（即使 `spiritsSnapshot` 仍在异步拉取）即在第 0 帧置 `bodyReady = true`，`nationalSpiritsOverviewCard` 采用固定最小占位或插入于四维简报下方且禁止首帧触发 `ChipPicker` `matchedGeometryEffect` 位移。
- **触达文件裸色与热区清理**：`GameView.swift:921` 返回钮外扩 `minHeight: 44`；`GameView.swift:1015` 阴影色改 `Theme.ink.opacity(0.18)`；`NationSheet.swift:83` 默认色改 `Theme.seal`；`NationSheet.swift:1109` 战略学说钮扩至 `minHeight: 44`；`LieguojiApp.swift:510` `.gray` 改 `Theme.ink2.opacity(0.45)`；`TitleViews.swift:2682` 暂停倒计时钮扩至 `minHeight: 44`。

---

### 四、`v38.9.4`（Build `293`）：CI 120K 实测门禁与静态质量防线

- **Workflow 触发与超时**（[ios-native-unsigned.yml](file:///d:/游戏/架空地图模拟器/.github/workflows/ios-native-unsigned.yml)）：
  - `push` 与 `pull_request` 的 `paths` 新增 `scripts/**`、`asset-pipeline/**`；
  - `core-linux` 新增 `timeout-minutes: 35`；
  - `core-linux` 新增「拉取并校验 120K 测试网格」步骤：用 `actions/cache@v4` 缓存 `.ci-cache/hotpack-120k`，未命中时从 GitHub Release `hotpack-v7` 下载 `HDMeshes/120k/{doc120k,edges120k,grid120k,world120k}.bin` 与 `basemaps_120k.bin`（约 `46 MB`），对照仓内 `server-deploy/platform/hotpack-v7-manifest.json` 的 SHA-256 逐文件校验（不提交大文件入 Git）。
- **`LieguojiBench` 120K 基准模式**（[main.swift](file:///d:/游戏/架空地图模拟器/ios-native/Core/Sources/LieguojiBench/main.swift)）：
  - 新增 `--tier 120k --hotpack-root <dir> --bench-create --max-rss-mb 700 --max-create-sec <N>` 参数；
  - 实测 1 局随机 120K（如 `continents`，`80 国 / 2,800 州`）与 1 局历史 120K（如 `ww2_europe_1939`，`ultra` 粒度）的分段建图耗时，并读取 Linux `/proc/self/status` `VmHWM`（macOS 读 `task_vm_info.phys_footprint`）；超限返回非零退出码阻断 CI。
- **静态门禁加严**（[check-quality-gates.mjs](file:///d:/游戏/架空地图模拟器/scripts/check-quality-gates.mjs)）：
  - 新增内联 `Color(red:` / `UIColor(` 扫描（排除 `AppTheme.swift`）与独立 `.gray`/系统色名扫描；
  - `smallFrameRe` 改为带计数棘轮上限的 `fail()` 校验（并精准忽略装饰性 `0.75–4pt` 分割线/圆点）；
  - 新增 `.presentationDetents` 浮点检测（拦截 `> 0.89`，按棘轮锁死 `MenuSheets`/`MapEditor` 存量至 Wave 4 清理）；
  - 新增 App 与 SPM `ContentPacks/manifest.json` 字节一致校验；
  - 新增 `LaunchingBackdropView` / `LoadingOverlay` 外层禁止 `.ignoresSafeArea()` 回归检查。
- **`ShotTour` 瘦身与 `!ShotTour` 安全区断言**：
  - 删除 [ShotTour.swift](file:///d:/游戏/架空地图模拟器/ios-native/App/ShotTour.swift#L98) 的 `timeWebFounding` 调用（已核实 [check-native-tour.mjs](file:///d:/游戏/架空地图模拟器/scripts/check-native-tour.mjs#L19-L20) 仅要求 `founding.swift` 有效且 `!founding.web`）；
  - 保留 `02-founding~02e-borders` 既有截图锚点，额外采集 `loading-chrome.json` 几何探针（临时开启 `ShotTour.showLoadingChrome = true` 渲染真实右上角「返回标题」按钮，验证 `button.minY >= safeAreaTop` 且 `hitHeight >= 44`），由 `check-native-tour.mjs` 校验；
  - `screenshots` 模拟器选机增加 `workflow_dispatch` 可选输入（默认保 Pro，支持选 `Pro Max` 复现 13/16 Pro Max 比例）。

---

### 五、Wave 2–4 接口预留（只定最小契约，不展开实现）

| 后续波次 | 预留位置 | 最小接口契约（Wave 1 行为） |
| :--- | :--- | :--- |
| **Wave 2（离线固定省界）** | `LieguojiCore/02_GeographyGIS/` | 定义 `protocol ScenarioTopologyProvider`（方法 `cellAssignment(for scenarioId: String, cellCount: Int) -> PrebakedTopology?`）；Wave 1 默认返回 `nil` 走现有运行时分州；标注 `Regions` 内 3 处历史 `UniformGrid2D` 接入点为 Wave 2 移除位 |
| **Wave 2（HotPack 隔离）** | `HotPackManager.swift` / `ScenarioSnapshotCache.swift` | `HotPackManifest` 增加可选 `minAppVersion: String?` 与 `schemaVersion: Int?`（缺省兼容 `v7`，不改远端 `hotpack-v7-manifest.json`）；`ScenarioSnapshotCache.cacheKey` 增加 `hotPackFingerprint` 参数（Wave 1 立即混入本地已装 `HDMeshes` 版本/哈希，防热更命中旧快照） |
| **Wave 2（`LGC4` 存档）** | `SaveFormatV4.swift` | 仅保留 `topologyRevision` 扩展注释，Wave 1 **不改变**现有 `LGC4` 二进制头布局，保证 100% 向后兼容 |
| **Wave 3（常驻 `WorldSoA` & AI）** | `NativeCreation.World` | 保持平坦值类型输出（`directWorldMap` + `travelGraph` + `prebuiltEngine`），不新增跨模块 `JS` 动态字典写依赖 |
| **Wave 4（全站 UI & 温控）** | `scripts/check-quality-gates.mjs` | 将裸色、小热区、超限 `detent` 棘轮基线集中声明为顶部常量表，Wave 4 逐项压降归零；不接入 `TerrainComputePipeline` |

---

## Alternatives Considered

以下记录 Wave 1 头脑风暴与起草阶段明确否决的备选方案。作者亲选否决项统一标注 `Rejected by author:`；归属 Wave 2–4 的前置否决项在文末简表追溯，不在此展开。

### Alternative A：将全部 Wave 1 压缩为单个版本 `v38.9.2 / Build 291`（或缩水为无 CI 门禁的最小补丁）

* **Pros**：只消耗 1 个十进制补丁号（距 `39.0.0` 余 7 个），减少 2 次更新日志与远程发版流程；最小补丁方案还可更早产出可进图 IPA。
* **Cons**：单版全量跨 `Core`/`App`/`Render`/`scripts`/CI 约 15+ 文件，任一子模块在远程 macOS CI 失败即阻塞整包且只能整批回滚；最小补丁则让 `v38.9.2` 在缺少 120K CI 防回归门禁的情况下上线。
* **Reason for Rejection**：Rejected by author: 作者确认遵循 [concepts_brief.md](file:///c:/Users/Administrator/.gemini/antigravity/brain/5b3ce21c-2658-4160-a271-cea10cfb361c/concepts_brief.md#L202) 计划表，将 Wave 1 保留在同一份设计稿内但拆为 `v38.9.2`、`v38.9.3`、`v38.9.4` 三个独立可测、可回滚的连续版本。

### Alternative B（`OQ1`）：Wave 1 仅做跨模式通用加速，跳过历史分州锚点/河段索引

* **Pros**：Wave 2 切离线固定 `cellProvince` 后代码 100% 保留，无任何过渡期退役代码，改动面最小。
* **Cons**：在 Wave 2 发布前，历史剧本 120K 仍需执行约 `3,200 × ~130K` 次锚点暴力扫描与全量 `realRiverSegs` 线性扫描，冷建图仍可能超过 `6s`。
* **Reason for Rejection**：Rejected by author: 作者选定复用共享 `UniformGrid2D` 同步加速历史分州与上采样，以约 30–40 行明确标注退役点的接线代码换取 `v38.9.2` 历史剧本 120K 立即解除扫描瓶颈。

### Alternative C（`OQ1`）：Wave 1 过渡期对历史剧本 120K 州数/锚点做临时封顶或自动降档至 60K

* **Pros**：无需编写历史分州空间索引，可在 `v38.9.2` 直接压低历史剧本冷建图耗时与峰值内存。
* **Cons**：削减玩家在 120K 最高细节档下的历史州郡细粒度，需增加临时 UI 解释并在 Wave 2 再次拆除限制。
* **Reason for Rejection**：Rejected by author: 违背最高细节完整可玩的目标预期，且引入临时 UI 与二次清理成本。

### Alternative D：`Regions.Adjacency.delete` 使用 `swap-remove`

* **Pros**：实现最简，无墓碑字段与周期压缩逻辑，删除恒为 `O(1)`。
* **Cons**：将末尾元素换入删除槽位会破坏 [Regions.swift](file:///d:/游戏/架空地图模拟器/ios-native/Core/Sources/LieguojiCore/02_GeographyGIS/Regions.swift#L80-L87) 原本模拟的 JavaScript `Map` 插入顺序语义（`delete` 后 `set` 追加末尾）。
* **Reason for Rejection**：Rejected during technical drafting: 邻居迭代顺序变化会影响堆入队/平手次序，存在破坏 20K 网页对照 Golden Tests 逐位确定性的高风险；改用 `-1` 墓碑 + 过半压缩兼顾均摊 `O(1)` 与严格保序。

### Alternative E：使用 `os_unfair_lock` 实现跨线程 `CancellationFlag`

* **Pros**：在 iOS/macOS 上体积小、无 Objective-C 桥接开销。
* **Cons**：`os_unfair_lock` 属于 Darwin 平台 API，无法在 Ubuntu `swift:5.10` 容器的 `core-linux` 任务中编译（若强用需维护 `#if canImport(os)` 双分支）。
* **Reason for Rejection**：Rejected during technical drafting: `CancellationFlag` 在建图循环中每 `1,024` 步仅读取 1 次，跨平台 `NSLock` 的摊销开销可忽略且无需条件编译双分支。

### Alternative F：保留 60K/120K 建图失败时自动回退至 `WKWebView` 网页引擎

* **Pros**：名义上多一层兜底通道，无需修改 [GameModel+FoundingAndEvents.swift](file:///d:/游戏/架空地图模拟器/ios-native/App/GameModel+FoundingAndEvents.swift#L20-L28)。
* **Cons**：120K 网格数据传入 `WKWebView` 会立即触碰 WebContent 进程内存上限崩溃或长时间假死，掩盖真实 Swift 报错。
* **Reason for Rejection**：Rejected in brainstorm（[concepts_brief.md](file:///c:/Users/Administrator/.gemini/antigravity/brain/5b3ce21c-2658-4160-a271-cea10cfb361c/concepts_brief.md#L187-L188)）: 仅保留 `20K` 非历史剧本回退路径，60K/120K 失败改为显式弹窗提示并提供降档重试。

### Alternative G：常驻多档 `creationInputsCache`（20K + 60K + 120K）换取切档免读盘

* **Pros**：玩家在 20K/60K/120K 之间反复切换时省去重新读盘与解码耗时。
* **Cons**：iPhone 13 Pro Max 仅有 6 GB 物理内存（Jetsam 安全线约 `2.8–3.0 GB`），多档全量 `WorldMap`/`TerrainGraph`/`TerrainDocument`/`GridEdges` 同时驻留直接推高峰值突破 `< 1.8 GB` 红线。
* **Reason for Rejection**：Rejected in brainstorm（`egm-design` 评审）: 改为容量 `1` 的单槽位缓存 + single-flight 去重，切档先释旧再读新。

### Alternative H：将 46 MB `HDMeshes/120k/*` 直接提交进 Git 仓库供 CI 读取

* **Pros**：`core-linux` 无需联网下载资产，免去外网抖动风险。
* **Cons**：把数十 MB 二进制永久写入 Git 历史（后续每次网格重烘都会成倍膨胀仓库体积），且与现有 `hotpack-v7` 分发机制重复。
* **Reason for Rejection**：Rejected during technical drafting: 改为 `actions/cache@v4` 缓存 + 从 GitHub Release `hotpack-v7` 按仓内 `hotpack-v7-manifest.json` SHA-256 逐文件校验拉取。

### Alternative I：将 Wave 1–4 全部改动压入单次通宵大包一次性发布

* **Pros**：看似减少多次 PR/CI 往返等待。
* **Cons**：`v38.8.3 → v38.9.1`（49 文件 `+3,103/-323` 行）已验证在缺少 120K CI 与 `!ShotTour` 门禁下，单次大包极易出现「CI 全绿、真机进不去」且难以定位根因。
* **Reason for Rejection**：Rejected in brainstorm（[concepts_brief.md](file:///c:/Users/Administrator/.gemini/antigravity/brain/5b3ce21c-2658-4160-a271-cea10cfb361c/concepts_brief.md#L189-L190)）: 严格按 Wave 1–4 分波独立发布与真机验收。

### 追溯简记：归属 Wave 2–4 的前置否决项

以下 6 项来自 [concepts_brief.md](file:///c:/Users/Administrator/.gemini/antigravity/brain/5b3ce21c-2658-4160-a271-cea10cfb361c/concepts_brief.md#L173-L186)，属于 Wave 2–4 范畴，本稿仅保留索引不展开：
1. 长期仅靠运行时 120K Voronoi 调参修补历史省界/香港/城名（`#1`）；
2. 脱离 `WorldMap` ABI 新建纯矢量任意多边形拓扑引擎（`#2`）；
3. 直接覆写线上 `hotpack-v7-manifest.json` 推送新格式（`#3`）；
4. `JS` 与 `WorldSoA` 双向双写或一刀切删除 `JS` AST（`#4`）；
5. 逐剧本硬编码 `if scenario` 进军脚本（`#5`）；
6. 将冗余死代码 `TerrainComputePipeline.swift` 接入主渲染（`#6`）。

---

## Non-Functional Requirements

* **Performance & Latency**：`v38.9.2` 落地后，真机 iPhone 13 Pro Max 120K 最高细节冷建图目标 `≤ 6s`、快照二次进图 `≤ 1.5s`、点击「返回标题」UI 响应 `≤ 1s`；Linux CI `LieguojiBench --tier 120k` 考虑共享 VM `1.6–1.7×` 波动（见 [OVERNIGHT_REPORT.md](file:///d:/游戏/架空地图模拟器/OVERNIGHT_REPORT.md#L99)），设置宽裕但可拦截数量级退化的超时红线（具体秒数在 `v38.9.4` 首次跑出真实 Linux 基线后按 `baseline × 1.8` 锚定）。
* **Memory & Stability**：真机 120K 建图与入局峰值 `phys_footprint < 1.8 GB`（低于 iOS ~2.8–3.0 GB Jetsam 线 ≥ 1 GB 余量）；Linux Core `VmHWM < 700 MB`。
* **Determinism & Compatibility**：20K 既有 489 项 `core-linux` 测试（含网页 Golden Tests）零漂移；所有 `UniformGrid2D` 平手决胜按索引升序；`Regions.Adjacency` 严格保持 JS `Map` 插入顺序；现有 `LGC4` 存档 100% 可读；`v38.9.1` 线上客户端不受任何影响（不触碰 `hotpack-v7-manifest.json`）。
* **Rollout & Rollback**：按 `v38.9.2` → `v38.9.3` → `v38.9.4` 顺序推送 `main`，每版经 `quality-gates` + `core-linux` + `archive` 全绿后打不可变回退标签（`tag/v38.9.2` 等）；若任一版在真机 13 Pro Max 出现回归，可通过前序 GitHub Release IPA 直接回装，代码侧通过 `git revert` 新建递增补丁号（严禁改写已推送历史）。

---

---

### Additional Resources

* [concepts_brief.md](file:///c:/Users/Administrator/.gemini/antigravity/brain/5b3ce21c-2658-4160-a271-cea10cfb361c/concepts_brief.md) — 7 路金鱼盲审综合前置摘要
* [AGENTS.md](file:///d:/游戏/架空地图模拟器/AGENTS.md) — 十进制版本号铁律与仓库执行规则
* [UI_DESIGN_SPEC.md](file:///d:/游戏/架空地图模拟器/docs/UI_DESIGN_SPEC.md) — 色彩、正楷字体、空间尺度、组件与动效权威规范
* [OVERNIGHT_REPORT.md](file:///d:/游戏/架空地图模拟器/OVERNIGHT_REPORT.md) — `v38.8.2 → v38.9.1` 验收基线与热更包未发布记录
* [NEXT_GEN_SMOOTH_ARCHITECTURE_V24_PLUS.md](file:///d:/游戏/架空地图模拟器/docs/NEXT_GEN_SMOOTH_ARCHITECTURE_V24_PLUS.md) — 长期架构演进蓝图

### Future Improvements

* **Wave 2（`v38.9.5–v38.9.9`）**：24 部历史剧本 `LGG2 v3` 离线预编译固定省界、香港等全图飞地与实测经纬度城市库、修复 `uk_1946` ISO 错配、`hotpack-v8-manifest.json` 原子切换与回滚、App/SPM 单一 `ContentPacks` 源、移除本稿标注的 `Regions` 历史 `UniformGrid2D` 过渡接线。
* **Wave 3（`v39.0.0–v39.0.4`）**：`WorldSoA` 升格为每日热循环唯一可写源、`ArmyOrders` ↔ `Naval` 跨海护航闭环、`TheaterCommandAI` 接入真实补给场与港口封锁、`LGCP` 声明式史实战役目标包。
* **Wave 4（`v39.0.5–v39.0.7`）**：ProMotion `30/60/120 Hz` 温控降帧状态机、清零本稿锁定的全站 UI 棘轮存量债（裸色 / `<44pt` / `detent > 0.89` / 无保护 `.repeatForever`）、统一 `UI_DESIGN_SPEC.md` 字体术语、清理废弃 `FrontGuard`/`ArmyAI` 与 `TerrainComputePipeline` 死代码。

---

## Detailed Implementation Plan

> 本节为单一统一实施清单，按 `v38.9.2` → `v38.9.3` → `v38.9.4` 顺序列出**全部新建与修改文件**及改动依据。**不包含生产实现代码**（仅含 API 签名、数据结构字段与行为契约）。SwiftPM（[Package.swift](file:///d:/游戏/架空地图模拟器/ios-native/Core/Package.swift)）与 XcodeGen（[project.yml](file:///d:/游戏/架空地图模拟器/ios-native/project.yml)）均自动扫描源码目录，无需手动登记新增 `.swift` 文件。

### Target Files to Create/Modify

#### 阶段 1A：`v38.9.2`（Build `291`）— 120K 建图加速、Actor 解耦/取消、内存驻留与可观测性

##### 1. [UniformGrid2D.swift](file:///d:/游戏/架空地图模拟器/ios-native/Core/Sources/LieguojiCore/02_GeographyGIS/UniformGrid2D.swift)（Create）
* **Type / Scope**：Swift Core 模块（`LieguojiCore` / 地理空间索引）
* **Proposed Changes**：新建共享值类型 `public struct UniformGrid2D: Sendable`，采用平坦 CSR 布局（`cols: Int`、`rows: Int`、`minX/minY/invCellW/invCellH: Double`、`offsets: [Int]`、`items: [Int]`）。提供三组构造与查询接口：`init(points:bounds:targetCellCount:)`、`init(boxes:bounds:targetCellCount:)`、`forEachInCell(x:y:_:)`、`forEachInBox(minX:minY:maxX:maxY:_:)` 与 `nearest(toX:y:maxDistSq:distanceSq:)`（逐圈扩桶并在距离平手时严格按 `itemIndex` 升序决胜；行列数按 `sqrt(count)` 钳位至 `[32, 256]`）。
* **Rationale**：统一替代 5 处 `O(N×M)` 暴力扫描，零嵌套数组堆碎片，跨随机/历史/港口/渲染复用并保持 100% 确定性。

##### 2. [CreationSupport.swift](file:///d:/游戏/架空地图模拟器/ios-native/Core/Sources/LieguojiCore/02_GeographyGIS/CreationSupport.swift)（Create）
* **Type / Scope**：Swift Core 模块（并发取消、进度契约、气候上下文与 Wave 2 预留协议）
* **Proposed Changes**：
  * `public final class CancellationFlag: @unchecked Sendable`：基于跨平台 `NSLock` + `Bool`（兼容 Ubuntu `swift:5.10`），提供 `cancel()`、`isCancelled: Bool`、`throwIfCancelled() throws`（抛 `CancellationError`）。
  * `public struct CreationProgress: Sendable`：`stageIndex: Int`（`0...5`）、`stageTotal: Int`（`6`）、`code: String`、`note: String`。
  * `public struct CreationClimateConfig: Sendable`：`north`、`south`、`precipitationInput`、`temperatureOffset: Double`（提供 `static var currentLegacy: CreationClimateConfig` 兼容旧 `Climate` 静态字段）。
  * **Wave 2 接口预留**：`public struct PrebakedTopology: Sendable` 与 `public protocol ScenarioTopologyProvider: Sendable { func cellAssignment(for scenarioId: String, cellCount: Int) -> PrebakedTopology? }`，默认实现 `EmptyScenarioTopologyProvider` 恒返回 `nil`。
* **Rationale**：将跨平台取消、6 阶段真实进度、无全局污染的气候值配置与 Wave 2 拓扑扩展边界收敛到单一轻量文件。

##### 3. [Regions.swift](file:///d:/游戏/架空地图模拟器/ios-native/Core/Sources/LieguojiCore/02_GeographyGIS/Regions.swift)（Modify）
* **Type / Scope**：Swift Core 模块（网格裁剪与州郡聚类）
* **Proposed Changes**：
  * `Vertex`（`#L7`）新增 `public let id: UInt64`（格点 `i` 存 `UInt64(i)`，插值点 `a < b` 存 `(1 << 63) | (UInt64(a) << 31) | UInt64(b)`），原 `public var key: String` 改为惰性计算属性。
  * 新增私有 `EdgeID: Hashable, Sendable { let lo: UInt64; let hi: UInt64 }` 替换 `edgeKey`（`#L14`）、`landFaces`（`#L25-L60`）、`mergeRing`（`#L63-L77`）及 `edgeOwner`（`#L537-L554`）中的全部 `String` 字典键。
  * `Adjacency`（`#L81-L87`）新增 `indexByKey: [Int: Int]` 与 `tombstones: Int`，`delete` 改为写 `-1` 墓碑（均摊 `O(1)`，超半数压缩），保持 JS `Map` 插入顺序。
  * 在 `partitionWithinBordersWithFaces` 接入 `UniformGrid2D` 加速：① 未命中面最近邻（`#L258-L270`）；② 锚点吸附（`#L378-L399`，`capital` 不设半径上限，其余用 `maxSnapDistSq` 裁剪）；③ `riverResistance`（`#L496-L516`，河段 AABB 建桶）。三处历史调用均加 `// WAVE2-RETIRE:` 注释标记。
  * 在 `landFaces`、`partitionWithinBordersWithFaces`（锚点与堆合并循环）及 `partition` 主循环每 `1,024` 步检查可选参数 `cancelFlag: CancellationFlag?`。
* **Rationale**：消除 120K 阶段 `1/4` 的 `~4 亿次` 锚点扫描、`String` 键堆分配与 `keys.removeAll` 线性开销，并支持真取消。

##### 4. [SeaGraph.swift](file:///d:/游戏/架空地图模拟器/ios-native/Core/Sources/LieguojiCore/02_GeographyGIS/SeaGraph.swift)（Modify）
* **Type / Scope**：Swift Core 模块（海域连通图与港口定位）
* **Proposed Changes**：
  * `harbors(_:provinces:cities:method:cancelFlag:)`（`#L118-L165`）：为 `faces` 构建 `UniformGrid2D`（按三角面 AABB 写入），将 `#L153` 的 `faces.firstIndex(where:)` 改为查 `pos` 所在单桶（平手取最小面下标）；同时将 `#L144-L147` 的 `inside(_:_:)` 改为 3 次标量叉积，消除 `(0..<3).map` 临时数组分配；按 `cities` 预建 `[String: JS]` 字典替代 `#L151` 的 `cities.first(where:)`。
  * 在 `init`（`#L43-L115`）与 `harbors` 循环中每 `1,024` 步检查 `cancelFlag`。
* **Rationale**：根治 120K 阶段 `2/4` 约 `7.68 亿次`（含堆分配）的港口定位爆炸。

##### 5. [CreationGeography.swift](file:///d:/游戏/架空地图模拟器/ios-native/Core/Sources/LieguojiCore/02_GeographyGIS/CreationGeography.swift)（Modify）
* **Type / Scope**：Swift Core 模块（陆海行军图构建）
* **Proposed Changes**：
  * 新增 `public enum TravelBuildFailure: String, Sendable`（`emptyProvince` / `unassignedFace` / `ambiguousFace` / `areaMismatch` / `nonManifoldEdge`）与 `buildTravelDetailed(..., precomputedFaces: [Regions.Face]? = nil, cancelFlag: CancellationFlag? = nil) -> Result<Graph, TravelBuildFailure>`；既有 `buildTravel(...) -> Graph?` 保留为薄包装。
  * 第 97 行 `sources` 字典键由 `[Int]` 排序数组改为值类型 `TriKey(a: UInt32, b: UInt32, c: UInt32)`。
  * 第 99 行优先复用 `precomputedFaces`，消除二次 `Regions.landFaces`。
  * 第 92–94 行 `32×32` 粗格分桶按 `provinces.count` 自适应为 `32`（`≤ 480`）、`64`（`≤ 1,600`）或 `128`（`> 1,600`）。
  * 在面归属与边配对循环每 `1,024` 步检查 `cancelFlag`。
* **Rationale**：减少 ~24 万次 `[Int]` 堆分配与二次三角裁剪，降低 3,200 州点包含冲突，并输出可诊断失败原因。

##### 6. [Climate.swift](file:///d:/游戏/架空地图模拟器/ios-native/Core/Sources/LieguojiCore/02_GeographyGIS/Climate.swift)（Modify）
* **Type / Scope**：Swift Core 模块（气候与地表群系）
* **Proposed Changes**：为 `surface(...)` 与 `grid(...)` 增加可选参数 `config: CreationClimateConfig? = nil`（为 `nil` 时回读第 27 行既有 `static var`），内部计算统一读局部 `cfg` 而非全局变量。
* **Rationale**：解除并发/取消重开时后台建图对全局 `Climate.*` 静态变量的竞态覆写，同时保旧测试兼容。

##### 7. [HistoricalBasemaps.swift](file:///d:/游戏/架空地图模拟器/ios-native/Core/Sources/LieguojiCore/02_GeographyGIS/HistoricalBasemaps.swift)（Modify）
* **Type / Scope**：Swift Core 模块（离线历史底图与上采样）
* **Proposed Changes**：
  * 新增 `loadAtlasDirectory(_ dirURL: URL, forTier tier: MapResolutionTier)` 与 `evictNonActiveTiers(keeping tier: MapResolutionTier)`：仅加载当前活跃档位对应的 `basemaps*.bin` / `scenarios_gis*.bin`（仅上采样需要时懒加载 `20k`）；保留旧无参 `loadAtlasDirectory(_:)` 供单测/工具兼容。
  * `mergeBasemaps`（`#L225-L234`）因 `isCompatibleBounds` 丢弃条目时，通过可选回调记录结构化丢弃日志（不再静默连带丢弃 `scenarios_gis_120k.bin`）。
  * `upsampleScenarioGISFrom20K`（`#L728-L806`）：在 `Ref20KGrid` 桶网格上预做一次多源 BFS 记录每个空桶的最近非空桶坐标，消除 `#L783-L793` 的 `O(N × 20,000)` 全表扫描；接入每 `1,024` 步 `cancelFlag` 检查。
* **Rationale**：避免冷启动一次性常驻三套分辨率图集，消除上采样最坏情况退化与静默掩膜丢弃盲区。

##### 8. [CreationMap.swift](file:///d:/游戏/架空地图模拟器/ios-native/Core/Sources/LieguojiCore/02_GeographyGIS/CreationMap.swift)（Modify）
* **Type / Scope**：Swift Core 模块（世界地图二进制与元数据拼装）
* **Proposed Changes**：
  * `buildWithDirect`（`#L858-L888`）：当 `wantDirectWorldMap == true` 时直接组装 Swift `WorldMeta` 构造 `WorldMap(binary: out, meta: directMeta)`，跳过 `meta.jsonData` → `JSONDecoder` 往返，并跳过 `out.base64EncodedString()`（仅保留轻量占位或惰性编码路径供 `.web`/序列化导出按需生成）。
  * 将 `#L864` 硬编码 `"grid": "20k"` 改为按 `g.points.count` 映射 `"20k" / "60k" / "120k"`。
  * 新增 `CompactLabelGrid`（`cellsX: Int`、`points: [Double]`、`cells: [Int32]`）供原生直传，避免 `#L891-L898` 为 120K 分配 ~36 万个 `JS` 枚举对象；旧 `labelGrid(...) -> JS` 按需惰性转换。
* **Rationale**：削减 120K 建图末期的巨额瞬态内存峰与无意义编解码耗时。

##### 9. [NativeCreation.swift](file:///d:/游戏/架空地图模拟器/ios-native/Core/Sources/LieguojiCore/02_GeographyGIS/NativeCreation.swift)（Modify）
* **Type / Scope**：Swift Core 模块（建世编排器）
* **Proposed Changes**：
  * `World` 返回结构体新增可选 `prebuiltEngine: NativeEngine?`（`#L203, #L245` 开局有战事时复用内部实例交接给 `NativeHost`，消除二次构造）与 `compactLabelGrid`。
  * `generate` 新增可选参数 `climate: CreationClimateConfig? = nil`、`cancelFlag: CancellationFlag? = nil`、`topologyProvider: (any ScenarioTopologyProvider)? = nil`（Wave 2 预留）、`stageProgress: ((CreationProgress) -> Void)? = nil`（保留旧 `progress: ((String) -> Void)?` 兼容）。
  * 按 6 阶段契约发出 `terrain` → `partition` → `travel` → `forces` → `layers`。
  * 将 `bakedScenarioGIS` / `upsampleScenarioGISFrom20K` 查询提到 `while found == nil`（`#L158-L169`）之前只算 1 次；历史剧本最多重试 **2 次**，超限抛含 `TravelBuildFailure.rawValue` 的 `CreationError`。
  * `openingWithNames` 复用 `Regions` 产出的 `faces` 传给 `buildTravelDetailed`。
  * 避免在后台建图阶段提前写全局 `Climate.*`；保留 `defer` 保护。
* **Rationale**：切断重试风暴、消除二次引擎构造与重复上采样、打通 6 阶段真实进度与 Wave 2 拓扑扩展点。

##### 10. [MapLayers.swift](file:///d:/游戏/架空地图模拟器/ios-native/Core/Sources/LieguojiCore/02_GeographyGIS/MapLayers.swift)（Modify）
* **Type / Scope**：Swift Core 模块（渲染网格预构建）
* **Proposed Changes**：
  * `terrainStamps(_:)`（`#L361`）与 `relief(_:)`（`#L458`）中的 `nearCity(_:_:_:)` 改用 `UniformGrid2D` 查城市点邻域；`prepare(_:cancelFlag:)` 支持协作取消检查点。
* **Rationale**：消除 120K 建图末期 `MapLayers.prepare` 每地形点线性扫描 `3,200` 城池的耗时。

##### 11. [SaveFormatV4.swift](file:///d:/游戏/架空地图模拟器/ios-native/Core/Sources/LieguojiCore/01_CoreKernel/SaveFormatV4.swift)（Modify）
* **Type / Scope**：Swift Core 模块（`LGC4` 存档头）
* **Proposed Changes**：仅在 `SaveHeader`（`#L15-L30`）追加 Wave 2 `topologyRevision` 扩展注释，**不修改**任何字段或二进制编码布局。
* **Rationale**：显式锁定 Wave 2 演进位，确保 Wave 1 与现有 `LGC4` 存档 100% 兼容。

##### 12. [NativeHost.swift](file:///d:/游戏/架空地图模拟器/ios-native/App/NativeHost.swift)（Modify）
* **Type / Scope**：iOS App 引擎托管层
* **Proposed Changes**：
  * 将 `creationInputsCache`（`#L1717`）改为单槽位（仅保留 1 档 `MapResolutionTier`），切档前先释放旧槽位并调用 `HistoricalBasemaps.evictNonActiveTiers(keeping:)`。
  * 新增 single-flight `inFlightInputLoads: [MapResolutionTier: Task<CreationMap.Inputs, Error>]`（在 `inputsLock` 下登记/复用），替换 `#L1764-L1788` 放锁并发读盘逻辑。
  * 将 `create(...)`（`#L1791-L1828`）拆为 `nonisolated static func buildWorldOffActor(options:tier:cancelFlag:stageProgress:) async throws -> NativeCreation.World`（运行于 `Task.detached`）与 `actor` 内的轻量 `adoptCreated(_:world:revision:runId:) throws -> Made`（优先复用 `built.prebuiltEngine`）。
  * 仅在 `adoptCreated` 提交瞬间同步活跃对局静态钩子，防止被取消任务污染现役世界。
* **Rationale**：彻底解除单 `actor` 同步阻塞与并发双读 120K，控制 `< 1.8 GB` 峰值内存。

##### 13. [HotPackManager.swift](file:///d:/游戏/架空地图模拟器/ios-native/App/HotPackManager.swift)（Modify）
* **Type / Scope**：iOS App 热更清单模型（Wave 2 预留）
* **Proposed Changes**：在 `HotPackManifest`（`#L26-L35`）追加可选解码字段 `let minAppVersion: String?` 与 `let schemaVersion: Int?`（不改变现有 `v7` 下载与清单路径）；新增 `nonisolated static func activeGISFingerprint(for tier: MapResolutionTier) -> String` 返回已装包版本与该档 `HDMeshes` 文件校验摘要。
* **Rationale**：为 Wave 2 `hotpack-v8` 隔离预留向后兼容字段，并为 `ScenarioSnapshotCache` 提供热更指纹。

##### 14. [ScenarioSnapshotCache.swift](file:///d:/游戏/架空地图模拟器/ios-native/App/ScenarioSnapshotCache.swift)（Modify）
* **Type / Scope**：iOS App `LGS1` 剧本快照缓存
* **Proposed Changes**：`cacheKey(scenario:tier:rebelMode:relations:hotPackFingerprint:)`（`#L50-L71`）增加 `hotPackFingerprint: String = ""` 并拼入 FNV-1a 哈希源串（`#L64`）。
* **Rationale**：防止更新热更包而 App 版本未变时命中过期拓扑快照。

##### 15. [CrashBreadcrumb.swift](file:///d:/游戏/架空地图模拟器/ios-native/App/CrashBreadcrumb.swift)（Modify）
* **Type / Scope**：iOS App 轻量诊断面包屑
* **Proposed Changes**：在 `recordLocked(_:)`（`#L43-L50`）保留 `UserDefaults` 写入，同时原子覆写 `Library/Caches/lgj_last_breadcrumb.txt`（格式 `stage|memMB|context|epochSec`，`< 128B`）；`install()`（`#L20-L35`）冷启动优先读该文件补全 `previousStage` 并支持输出上次末态内存 MB。
* **Rationale**：解决 iOS Jetsam 强杀时 `UserDefaults` 尚未刷盘导致无法定位卡死/OOM 子阶段的问题。

##### 16. [GameModel.swift](file:///d:/游戏/架空地图模拟器/ios-native/App/GameModel.swift)（Modify）
* **Type / Scope**：iOS App 主状态协调层
* **Proposed Changes**：
  * 新增 `struct LaunchFailureContext`（保存失败时的 `NewWorld` 参数与 `failedTier`）及 `@Published var launchFailureContext: LaunchFailureContext?`。
  * 持有 `private var activeCancelFlag: CancellationFlag?` 与递增 `launchToken: UInt64`；`launchNewWorld` / `launchHistoricalScenario`（`#L1344-L1364`）的 `defer` 仅在 `launchStore.activeToken == token` 时清 `launchInFlight = false`。
  * `cancelGeneration()`（`#L1393-L1408`）、`toTitle()`（`#L1409-L1417`）与 `generate` `catch` 块（`#L1916-L1921`）立即触发 `activeCancelFlag?.cancel()` 并置 `MapRenderer.prepared = nil`。
  * 120K 建图启动前释放标题页 20K backdrop 冗余几何；`loadBackdrop()`（`#L1420-L1440`）与 `NativeHost` 共享 `single-flight` 输入缓存。
  * 调用 `ScenarioSnapshotCache.cacheKey` 时传入 `HotPackManager.activeGISFingerprint(for:)`；对 `generate` 中每个阶段调用 `CrashBreadcrumb.mark`。
* **Rationale**：修复假取消锁死与 `defer` 误清防重入锁竞态，堵住取消/异常时的 `MapRenderer.prepared` 内存滞留。

##### 17. [GameModel+FoundingAndEvents.swift](file:///d:/游戏/架空地图模拟器/ios-native/App/GameModel+FoundingAndEvents.swift)（Modify）
* **Type / Scope**：iOS App 建世桥接扩展
* **Proposed Changes**：
  * 将 `noteFoundingStage(_:)`（`#L7-L10`）升级为接收 `CreationProgress`，同步更新 `launchStore.stageIndex`、`launchStore.stageTotal`、`launchStore.note` 并打点 `CrashBreadcrumb.mark`。
  * `found(...)`（`#L14-L30`）改为调用 off-actor 建图 + `adoptCreated`，并在 `catch` 中仅当 `NativeHost.selectedResolutionTier == .standard20K && options.historicalScenario == nil` 时才回退 `ensureLegacyEngine()`；60K/120K 直接向上抛出。
* **Rationale**：消除 `"正在生成地形 / 1/4"` 文案假死，阻断 60K/120K 塞入 `WKWebView` 引发 OOM。

##### 18. [LieguojiApp.swift](file:///d:/游戏/架空地图模拟器/ios-native/App/LieguojiApp.swift)（Modify — `v38.9.2` 部分）
* **Type / Scope**：iOS App 启动入口
* **Proposed Changes**：`init()`（`#L24-L32`）后台预热改为调用 `HistoricalBasemaps.loadAtlasDirectory(atlasURL, forTier: NativeHost.selectedResolutionTier)` 与 single-flight `NativeHost.loadCreationInputs()`，并将 `isCompatibleBounds` 丢弃回调接入 `CrashBreadcrumb`。
* **Rationale**：消除冷启动全读三套图集与并发双读 120K 网格。

##### 19. [V3892CreationStopgapTests.swift](file:///d:/游戏/架空地图模拟器/ios-native/Core/Tests/LieguojiCoreTests/V3892CreationStopgapTests.swift)（Create）
* **Type / Scope**：XCTest 核心单测（Linux + macOS 运行）
* **Proposed Changes**：覆盖 ① `UniformGrid2D` 与线性暴搜逐位一致（含等距平手升序决胜、跨空桶扩圈）；② `Regions.Vertex.id` / `EdgeID` 与 `key` 惰性拼装等价性；③ `Regions.Adjacency` 连续 `set`/`delete`/再 `set`/压缩后插入顺序与 JS `Map` 完全一致；④ `CancellationFlag` 中途取消在 `Regions`/`SeaGraph`/`buildTravel` 及时抛出 `CancellationError`；⑤ `CreationClimateConfig` 并行调用不污染全局 `Climate.*`；⑥ 历史剧本 `buildTravelDetailed` 失败最多重试 2 次且返回结构化 `TravelBuildFailure`；⑦ `EmptyScenarioTopologyProvider` 默认返回 `nil`。
* **Rationale**：为 `v38.9.2` 全部底层改动建立确定性与边界回归测试。

##### 20. `v38.9.2` 发版元数据（Modify）
* [project.yml](file:///d:/游戏/架空地图模拟器/ios-native/project.yml#L63-L64)：`MARKETING_VERSION: "38.9.2"`、`CURRENT_PROJECT_VERSION: "291"`。
* [release_notes.json](file:///d:/游戏/架空地图模拟器/ios-native/Resources/Catalog/release_notes.json) 与 [CHANGELOG.md](file:///d:/游戏/架空地图模拟器/CHANGELOG.md)：新增面向玩家的纯中文更新说明（按「流畅与不卡顿 / 问题修复」分类，零内部类名与工程黑话；注：`ReleaseNotesSheet.swift` 懒加载 `release_notes.json`，无需改动）。

---

#### 阶段 1B：`v38.9.3`（Build `292`）— 加载态收敛与关键 UI 缺陷修复

##### 21. [ObservableStores.swift](file:///d:/游戏/架空地图模拟器/ios-native/App/ObservableStores.swift)（Modify）
* **Type / Scope**：iOS App 状态 Store
* **Proposed Changes**：将 `LaunchStore`（`#L88-L109`）收敛为唯一加载状态源，新增 `enum Mode { case idle, founding, loadingSave, revealing }`、`mode`、`activeToken: UInt64`、`stageIndex: Int`、`stageTotal: Int`（默认 `6`）、`startedAt: Date`、`currentTier: MapResolutionTier`；`reset(expectedToken:)` 支持按 token 安全重置。
* **Rationale**：消除 `LaunchStore.foundingStage` 与 `MapController.foundingStage` 双处分裂。

##### 22. [MapView.swift](file:///d:/游戏/架空地图模拟器/ios-native/Render/MapView.swift)（Modify）
* **Type / Scope**：Metal 视图控制器
* **Proposed Changes**：删除重复的 `@Published var foundingStage = 0`（`#L323`）及所有残留引用。
* **Rationale**：彻底移除死副本，避免建世期无关 `@Published` 广播触发 `MapController` 订阅者重绘。

##### 23. [LieguojiApp.swift](file:///d:/游戏/架空地图模拟器/ios-native/App/LieguojiApp.swift)（Modify — `v38.9.3` 部分）
* **Type / Scope**：iOS App 根视图与通用面板组件
* **Proposed Changes**：
  * `#L57-L77` 收敛为单一 `LaunchOverlayHost` 分发（按 `launchStore.mode` 互斥呈现，不再三层叠挂），**移除外层 `.ignoresSafeArea()`**。
  * `#L139-L147` 失败弹窗读取 `model.launchFailureContext`，在 60K/120K 失败时提供 `≥ 44pt`「改用 60K 重试」「改用 20K 重试」「知道了」按钮。
  * `SheetHeader`（`#L407-L456`）在 `inSidePanel == true` 时不再渲染 `CardCloseButton`（交由侧栏固定顶栏持有），并在 `hasBackBar == true` 时收紧顶距。
  * `Group2`（`#L470-L482`）增加可选参数 `showTopRule: Bool = true`、`showBottomRule: Bool = true`（默认值保其他页面兼容）。
  * `NationChip`（`#L510`）将裸 `.gray` 改为 `Theme.ink2.opacity(0.45)`。
* **Rationale**：根治 `geo.safeAreaInsets.top == 0`、失败无降级重试、关闭钮随栈深跳变与 `Group2` 双线叠加。

##### 24. [TitleViews.swift](file:///d:/游戏/架空地图模拟器/ios-native/App/TitleViews.swift)（Modify）
* **Type / Scope**：iOS App 加载与建世视图
* **Proposed Changes**：
  * 提取共享 `LoadingTopBar`（右对齐，视觉胶囊 `36pt`，外扩透明热区 `minWidth: 44, minHeight: 44`，返回使用左箭头图标，跳过展卷使用 `.play`；受 `!ShotTour.on || ShotTour.showLoadingChrome` 门控并上报按钮 `CGRect` 供 `v38.9.4` 几何探针复用）。
  * `LaunchingBackdropView`（`#L2427-L2727`）：移除 `#L2724` 套在 `GeometryReader` 外层的 `.ignoresSafeArea()`（仅背景 `MemorialPaper`/`RadialGradient`/`InkHills` 忽略安全区）；复用 `LoadingTopBar`；将 `#L2533` 裸 RGB 替换为 `Theme.seaColor(ocean)`；将 `#L2682` 暂停倒计时钮热区扩至 `minHeight: 44`；进度区读取 `launchStore.stageIndex + 1` / `launchStore.stageTotal` 与 `launchStore.note`；新增 `1 Hz` `TimelineView` 检查 `elapsed >= 8s && !ready`，就地展示已耗时与「取消返回」「改用 60K/20K 快速开局」恢复条（热区 `≥ 44pt`）。
  * `GeneratingView`（`#L2730-L2792`）：接入 `onCancel` 与 `LoadingTopBar`，补齐读档退出入口。
  * `FoundingView`（`#L2799-L2960`）：改为读取 `launchStore`，复用 `LoadingTopBar`（消除 `#L2888` `34pt` 小按钮与 `#L2897` 硬编码 `10pt` 顶距）。
* **Rationale**：彻底修复右上角返回 UI 贴顶撞灵动岛、触控不达标、读档无退出与慢加载无降级入口。

##### 25. [GameView.swift](file:///d:/游戏/架空地图模拟器/ios-native/App/GameView.swift)（Modify）
* **Type / Scope**：iOS App 面板容器与返回栏
* **Proposed Changes**：
  * `GamePanelBackRow`（`#L894-L944`）：底部分割线（`#L941`）增加 `.padding(.horizontal, Theme.Layout.pageInset)` 与 `SheetHeader` 对齐；返回钮（`#L921`）外扩透明热区至 `minHeight: 44`；新增可选 `subPageOverride: (parentTitle: String, title: String, onBack: () -> Void)?` 代理页内二级返回。
  * `GameSidePanelOverlay`（`#L984-L1016`）：无论 `lastTrail` 是否为空，顶部固定渲染统一 `SidePanelChromeBar` 将 `CardCloseButton` 锁死在右上角同一锚点；将 `#L1015` 裸阴影色改为 `Theme.ink.opacity(0.18)`。
* **Rationale**：消除通栏/缩进线错位、双返回条叠压、关闭钮跳变、`30pt` 返回钮与裸色违规。

##### 26. [PaperControls.swift](file:///d:/游戏/架空地图模拟器/ios-native/App/PaperControls.swift)（Modify）
* **Type / Scope**：iOS App 公共控件
* **Proposed Changes**：`StatStrip`（`#L232-L255`）增加可选参数 `var showBottomRule: Bool = true`，仅当 `showBottomRule` 为真时绘制 `#L251` 底线（默认值保 `ProvinceSheet` 等既有调用方不变）。
* **Rationale**：允许国家页在紧邻 `ChipPicker`（自带底线）时关闭 `StatStrip` 重复横线。

##### 27. [NationSheet.swift](file:///d:/游戏/架空地图模拟器/ios-native/App/NationSheet.swift)（Modify）
* **Type / Scope**：iOS App 国家面板
* **Proposed Changes**：
  * `#L157-L170` 调用 `StatStrip(tiles: ..., showBottomRule: false)` 消除与 `NationTabs`/`ChipPicker` 之间的双横线。
  * `#L760-L761` `miniBrief` 与相邻 `EditorialDivider` / `Group2` 按「单边界归属」去除重复顶底线。
  * `#L669` 当外层 `hasBackBar == true` 时，将 `overviewSub` 返回信息通过环境/回调交由 `GamePanelBackRow` 呈现，隐藏页内第二条 `EditorialSubPageBar`。
  * `#L232-L240` 命中 `cachedNationInfo` 时第 0 帧即置 `bodyReady = true`（不因 `spiritsSnapshot` 未就绪而延迟 `48ms` 重排），稳定顶部骨架高度。
  * `#L83` `customColor` 初值改 `Theme.seal`；`#L1109` 战略学说按钮热区扩至 `minHeight: 44`。
* **Rationale**：直接修复用户反馈的国家页上方线条错乱、双返回栏、首开跳动与热区/裸色缺陷。

##### 28. [EditorialComponents.swift](file:///d:/游戏/架空地图模拟器/ios-native/App/EditorialComponents.swift)（Modify）
* **Type / Scope**：iOS App 二级子页返回条
* **Proposed Changes**：`EditorialSubPageBar`（`#L423-L458`）左侧返回钮热区扩至 `minHeight: 44`，与 `GamePanelBackRow` 保持统一视觉高度与 `pageInset` 缩进。
* **Rationale**：保证无外层返回栈时页内二级返回栏同样满足 `44pt` 规范与缩进对齐。

##### 29. [GameModel.swift](file:///d:/游戏/架空地图模拟器/ios-native/App/GameModel.swift)（Modify — `v38.9.3` 部分）
* **Type / Scope**：iOS App 加载降级动作
* **Proposed Changes**：新增 `retryLaunchWithDowngradedTier(_ target: MapResolutionTier)`（先取消当前任务、切换 `NativeHost.selectedResolutionTier = target`、清空单槽位旧输入并重放 `NewWorld`），供 `8s` 慢加载恢复条与失败弹窗复用；移除对 `controller.foundingStage` 的全部写入，改为写 `launchStore`。
* **Rationale**：打通慢加载与失败后一键降级至 60K/20K 的闭环。

##### 30. `v38.9.3` 发版元数据（Modify）
* [project.yml](file:///d:/游戏/架空地图模拟器/ios-native/project.yml#L63-L64)：`MARKETING_VERSION: "38.9.3"`、`CURRENT_PROJECT_VERSION: "292"`。
* [release_notes.json](file:///d:/游戏/架空地图模拟器/ios-native/Resources/Catalog/release_notes.json) 与 [CHANGELOG.md](file:///d:/游戏/架空地图模拟器/CHANGELOG.md)：新增纯中文玩家更新说明（零黑话）。

---

#### 阶段 1C：`v38.9.4`（Build `293`）— CI 120K 实测门禁与静态质量防线

##### 31. [main.swift](file:///d:/游戏/架空地图模拟器/ios-native/Core/Sources/LieguojiBench/main.swift)（Modify）
* **Type / Scope**：Swift 离线性能基准 CLI（`LieguojiBench`）
* **Proposed Changes**：新增命令行参数 `--tier <20k|60k|120k>`、`--hotpack-root <dir>`、`--bench-create`、`--max-rss-mb <int>`、`--max-create-sec <double>`。通过 `MeshCatalog.loadInputs(tier:hotPackRoot:bundleWorldURL:)` 与 `HistoricalBasemaps.loadAtlasDirectory(_:forTier:)` 实测 1 局随机 120K（`continents`，`80 国 / 2,800 州`）与 1 局历史 120K（`ww2_europe_1939`，`ultra` 粒度）的分段建图耗时；采集 Linux `/proc/self/status` `VmHWM`（macOS 读 `task_vm_info.phys_footprint`），打印结构化 `CREATE_BENCH_120K` 日志，超限时返回退出码 `1`。
* **Rationale**：将 120K 建图卡死与内存峰值拦截前移到每次 `push` / `PR` 必跑的 `core-linux`。

##### 32. [fetch-ci-120k-meshes.mjs](file:///d:/游戏/架空地图模拟器/scripts/fetch-ci-120k-meshes.mjs)（Create）
* **Type / Scope**：Node.js 24 CI 资产拉取与校验脚本
* **Proposed Changes**：读取仓内 [hotpack-v7-manifest.json](file:///d:/游戏/架空地图模拟器/server-deploy/platform/hotpack-v7-manifest.json)，筛选 `HDMeshes/120k/{doc120k,edges120k,grid120k,world120k}.bin` 与 `HDMeshes/basemaps_120k.bin`（若存在），**仅从官方 GitHub Release 直链**（`https://github.com/Ethanhui6/lieguoji-web/releases/download/hotpack-v7/HDMeshes__120k__*.bin`，不使用第三方代理或明文 HTTP IP）下载至目标目录；命中缓存且 `size + sha256` 匹配则跳过；网络失败指数退避重试 **3 次**，仍失败或哈希不符即退出非零阻断（fail-closed）。
* **Rationale**：避免把 `46 MB` 二进制提交入 Git，同时规避文件名 `/` 与 `__` 扁平化陷阱和第三方代理风险。

##### 33. [check-quality-gates.mjs](file:///d:/游戏/架空地图模拟器/scripts/check-quality-gates.mjs)（Modify）
* **Type / Scope**：Node.js 24 静态质量门禁
* **Proposed Changes**：
  * 顶部集中声明棘轮基线常量表（供 Wave 4 压降归零）：`MAX_INLINE_RGB_COLORS`、`MAX_SMALL_INTERACTIVE_FRAMES`、`MAX_OVER_DETENTS`（初值设为 `v38.9.3` 合并后的实测精确计数，超限即 `fail()`）。
  * 扩展 `#L465` 扫描：新增内联 `Color(red:` / `UIColor(`（排除 `AppTheme.swift`）及独立系统色（`.gray` 等）；将 `#L466` `smallFrameRe` 过滤装饰性 `< 10pt` 分割线/圆点并接入 `fail()`；新增 `.presentationDetents` 浮点检测（拦截 `> 0.89`）。
  * 新增加载页安全区回归扫描：禁止在 `LaunchingBackdropView` / `LaunchOverlayHost` 外层调用点直接链式调用 `.ignoresSafeArea()`。
  * 新增 App（`ios-native/Resources/ContentPacks/manifest.json`）与 SPM（`ios-native/Core/Sources/LieguojiCore/Resources/ContentPacks/manifest.json`）字节一致校验。
* **Rationale**：修补 `rawColors=0/0` 假绿与 `smallFrameRe` 只打印不阻断的漏洞，防止新债务流入。

##### 34. [ShotTour.swift](file:///d:/游戏/架空地图模拟器/ios-native/App/ShotTour.swift)（Modify）
* **Type / Scope**：iOS 模拟器自动化巡览驱动
* **Proposed Changes**：删除 `#L98` `await timeWebFounding(model, options)` 及 `#L108-L128` 废弃方法（保留 `02-founding~02e-borders` 与 `swift` 建图计时）；新增 `static var showLoadingChrome = false`，在开局建图前短暂开启渲染真实 `LoadingTopBar` 写出 `Documents/loading-chrome.json`（含 `buttonMinY`、`safeAreaTop`、`hitWidth`、`hitHeight`、`deviceName`）并截取 `02-loading-chrome.png`。
* **Rationale**：消除每次巡览 ~30s 无效 WebKit 耗时，闭合 `!ShotTour.on` 隐藏返回钮的盲区。

##### 35. [check-native-tour.mjs](file:///d:/游戏/架空地图模拟器/scripts/check-native-tour.mjs)（Modify）
* **Type / Scope**：Node.js 24 模拟器巡览遥测校验器
* **Proposed Changes**：校验 `loading-chrome.json` 存在且 `buttonMinY >= safeAreaTop`、`hitWidth >= 44`、`hitHeight >= 44`（保留 `#L19-L20` `founding.swift` 且 `!founding.web` 断言不变）。
* **Rationale**：将加载页顶栏安全区与触控热区固化为自动化硬门禁。

##### 36. [check-native-tour.test.mjs](file:///d:/游戏/架空地图模拟器/scripts/check-native-tour.test.mjs)（Modify）
* **Type / Scope**：Node.js 单测
* **Proposed Changes**：补齐无 `web-generate` 字段时 `founding-time.json` 仍通过的用例，以及 `loading-chrome.json` 通过 / `buttonMinY < safeAreaTop` 拦截 / `hitHeight < 44` 拦截 3 组用例。
* **Rationale**：验证门禁脚本本身无误报、无漏报。

##### 37. [ios-native-unsigned.yml](file:///d:/游戏/架空地图模拟器/.github/workflows/ios-native-unsigned.yml)（Modify）
* **Type / Scope**：GitHub Actions CI 工作流
* **Proposed Changes**：
  * `push` / `pull_request` `paths`（`#L19-L25`）追加 `scripts/**` 与 `asset-pipeline/**`。
  * `quality-gates` 增加 `timeout-minutes: 10` 并追加 `node --test scripts/check-native-tour.test.mjs`。
  * `core-linux`（`#L38-L55`）增加 `timeout-minutes: 35`、`actions/cache@v4` 缓存 `.ci-cache/hotpack-120k`、执行 `node scripts/fetch-ci-120k-meshes.mjs`（注：`swift:5.10` 容器若无 `node`，改为在宿主机预拉取或使用容器内置 `python3`/独立拉取 job 通过 artifact/cache 传递，实施前核对容器工具），并追加 `LieguojiBench --tier 120k --hotpack-root .ci-cache/hotpack-120k --bench-create --max-rss-mb 700` 步骤（首跑锚定 `--max-create-sec` 为 `baseline × 1.8`）。
  * `screenshots`（`#L213-L234`）在 `workflow_dispatch.inputs` 新增可选 `simulator_class`（`pro` / `pro-max`），不再硬编码永久排除 `Max` 机型。
* **Rationale**：彻底消除 `scripts/**` 不触发 CI、`core-linux` 360 分钟挂死与缺失 120K/Max 覆盖的漏洞。

##### 38. [V3857EpicMapAndSmoothnessTests.swift](file:///d:/游戏/架空地图模拟器/ios-native/Core/Tests/LieguojiCoreTests/V3857EpicMapAndSmoothnessTests.swift)（Modify）
* **Type / Scope**：XCTest 核心单测
* **Proposed Changes**：保留既有临时目录 `isAvailable` 路径单测；新增环境变量门控测试（当 `LGJ_CI_HOTPACK_ROOT` 非空时加载真实 120K 网格验证 1 局随机与 1 局历史剧本建图成功且 `provinces.count > 0`；未设环境变量时通过 `XCTSkip` 显式标注跳过）。
* **Rationale**：补齐原本仅写 1 字节假文件的伪覆盖。

##### 39. `v38.9.4` 发版元数据（Modify）
* [project.yml](file:///d:/游戏/架空地图模拟器/ios-native/project.yml#L63-L64)：`MARKETING_VERSION: "38.9.4"`、`CURRENT_PROJECT_VERSION: "293"`。
* [release_notes.json](file:///d:/游戏/架空地图模拟器/ios-native/Resources/Catalog/release_notes.json) 与 [CHANGELOG.md](file:///d:/游戏/架空地图模拟器/CHANGELOG.md)：新增纯中文玩家更新说明（零黑话）。

---

### Verification Plan

每个版本（`v38.9.2`、`v38.9.3`、`v38.9.4`）推送前均需执行本地预检，推送后均需在 GitHub Actions 核验全绿并打不可变 Git Tag（`git tag v38.9.X`）：

* **本地静态与脚本校验（Windows 10 / Node.js 24）**：
  * `node scripts/check-quality-gates.mjs --strict-colors`（要求 **0 err / 0 warn**，棘轮计数不超上限）
  * `node --test scripts/check-native-tour.test.mjs` 与 `node --test asset-pipeline/*.test.mjs`（全通过）
  * `npm run lint`、`npx tsc --noEmit`、`npm run secret-scan`（全通过，严禁跳过 `pre-push` hook）
* **远程 Swift 编译与单元测试（GitHub Actions `core-linux`，Ubuntu `swift:5.10`，限时 `35 min`）**：
  * `swift test -c release -Xswiftc -enable-testing --package-path ios-native/Core`：既有 489 项（含网页 Golden Tests）+ `V3892CreationStopgapTests` 全绿零漂移；
  * `swift build -c release --product LieguojiServer` 与 `LieguojiBench` 成功；
  * `v38.9.4` 起：`LieguojiBench --tier 120k --bench-create --max-rss-mb 700` 通过并输出分段耗时与 `VmHWM`（`core-linux` 若无 `node` 则由前置步骤校验拉取 `HDMeshes/120k`）。
* **远程 iOS 构建与模拟器冒烟（GitHub Actions `macos-26`）**：
  * 每版 `archive` 无签名 IPA 成功产出 GitHub Release；
  * `v38.9.3` 与 `v38.9.4` 手动触发 `workflow_dispatch`（`run_screenshots=true`，分别覆盖默认 `Pro` 与 `Pro Max`）：目视验收 `02-loading-chrome.png`（确认右上角「返回标题」位于安全区下方）与 `53-scenario-918-nation.png`（确认国家页顶部无多层叠线），确认 `loading-chrome.json` 断言与 `panel-profile.json` 通过。
* **真机实测卡点（iPhone 13 Pro Max，A15 / 6 GB RAM，已装 `hotpack-v7`）**：
  * `v38.9.2` 验收：120K 最高细节冷开局（随机 + 历史各 ≥ 2 局）稳定进图，记录实测冷建图秒数（目标 `≤ 6s`）、二次命中快照秒数（目标 `≤ 1.5s`）、峰值内存（目标 `< 1.8 GB`）、取消后 1s 内重开不排队；
  * `v38.9.3` 验收：核查加载页右上角「返回标题」与灵动岛间距、读档页退出钮、人为慢加载/错误降级重试按钮、竖屏抽屉与横屏侧栏国家页顶部线条与关闭钮固定锚点；
  * 未在物理真机测得前，远程 Linux / 模拟器数据不得替代真机结论，报告须如实标注 `not measured on device`。

*Drafted with EGM*
