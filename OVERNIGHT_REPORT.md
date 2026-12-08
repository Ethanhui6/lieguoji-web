# 《列国纪》通宵全自动重构验收报告（`v38.8.2` → `v38.9.1`）

- **日期**：2026-12-08
- **安全回退点**：分支 `backup/before-overnight` @ `b79c1d6d`（`v38.8.2` / Build `281`）
  - 随时一键回退：`git checkout backup/before-overnight`（或硬重置：`git reset --hard backup/before-overnight`）
- **最终代码版本**：`main` @ `4c7c75ce`（`v38.9.1` / Build `290`，严格遵守十进制逐级递增与 `38.8.9 → 38.9.0` 进位）
- **变更规模**（`backup/before-overnight..4c7c75ce`）：**9 个版本提交**，**49 个文件修改**（`+3,103 / -323` 行）
- **最终 CI 结论**：**全线全绿**（`quality-gates` ✅、`core-linux` **489/489 零失败** ✅、无签名 iOS `archive` ✅、iOS 模拟器 `screenshots` **47 张 PNG + 全部遥测门禁通过** ✅）

---

## 一、昨晚完成了哪些功能与重构

### 1. 逐项回应你提出的核心问题
| 你的要求 / 痛点 | 落地方案与版本 |
|---|---|
| **空军飞行路径有问题** | `v38.8.7` + `v38.9.0`：修复向东飞行弧线倒挂向下耷拉；地面阴影改为沿机场—目标真实地面弦垂直投落（起降汇合、巡航分离）；按法向 `sqrt(1+slope²)` 统一弧线与尾迹线宽；取消抵达后原地瞬移，升级为「去程高弧突击 → 目标上空盘旋 → 返航低弧掉头归巢」完整往返（战略轰炸三机人字编队）；修复极短航程 `archW` 尖塔畸变；航程校验收紧至 `0.98×` 航程圈内，实时拦截易手机场与停战后残留航线。 |
| **河流太假、不够真实** | `v38.8.8` + `v38.9.0` + `v38.9.1`：离线内置 **Natural Earth 1:10,000,000** 实测水系与湖泊二进制库 `ne10m_hydro.bin`（`LGH1` v1，**290.1 KB**）：**1,860 条真实河流（44,048 实测河曲点）+ 1,021 座真实凹多边形湖泊（21,583 卫星岸线点）**；首尾 20% 多点海拔均值 + 临海检测自动判别源头与河口；未裁剪先耳切 + 闭合湖岸免收尖 + 首尾切线平均；河谷山影浮雕同步沿 1:10M 实测河曲下切；**修复随机/自绘地图湖泊中心镂空成棕褐圆环的渲染 Bug**，并在自绘实时预览中补齐湖泊。 |
| **缩略图错误、裁切、闪烁、卡顿** | `v38.8.9` + `v38.9.0` + `v38.9.1`：选图卡片与开局过渡画框 `.scaledToFill()` 改为 `.scaledToFit()`（不再裁切美洲、日本、英国与西域）；历史缩略图直接光栅化 1:10M 实测河流与扫描线填充真实湖泊（免跑随机假河）；补齐 60K/120K 下的 `upsampleScenarioGISFrom20K` 与 `nationCount` 精确校验；`cacheKey` 升级全内容 FNV-1a 哈希（改地形/归属/国色/迁都即刻刷新）；去除随机预览 40 州取整差异并用两级缓存（`baseTerrain` + `Climate.Surface`）消除步进器重算卡顿；建世页势力范围预览改为**一步直出精确版图**（彻底告别「先闪纯地形/假势力再跳出势力范围」）；柔化雪峰过白与随机细支流过粗过艳。 |
| **超大地图与更详细地理数据** | `v38.8.9` + `v38.9.0` + `v38.9.1`：60K 高精上限升至 **1,600 州 / 56 国**，120K 史诗上限升至 **3,200 州 / 80 国**（同步对齐 `MeshCatalog`、`Preview`、`MapEditor` 与 `AuthoredProvinceTopology` 锚点上限）；修复 `NativeCreation.swift` 在旧版 60K/120K 热更包中 `coldwar_1950`（12 vs 28 国）短路退回粗糙 Voronoi 的 Bug；`bake-expansion-gis.mjs` 新增 `--tier=60k|120k`，已在本地 `.autopilot/hotpack-v7-build/HDMeshes/` 实测重烘 **24/24 全剧本**（注：见第四节热更包说明）。 |
| **剧本史实、领土、无人区、事件、领导人** | `v38.8.3`–`v38.8.5` + `v38.8.9`–`v38.9.0`：消除单国内陆湖刺眼红圈高亮；正式接入双轨「国家元首 + 政府首脑」并补录 11 位史实首相/宰相，手动改任或大选更迭时即时清零静态旧人名；校准关键大国人口/常备军梯度倍率并新增「亿」档格式；**8 部 V23 扩展剧本事件全部从 5 条翻倍至 10 条**（+40 条因果分支事件，全库 **563 条**）；为**全部 12 部扩展剧本补齐史实边疆/荒漠/极地无人区留白（`-2`）**并锁定全部战略锚点及 1 环邻格（香港 `uk_1946` 严守 8 格 / ≤3 州）。 |
| **自定义随机地图地貌（学习地形侵蚀 Mod）** | `v38.8.9` + `v38.9.0`：接入原本沉睡的 `PixelHydrology.generateTectonicHeights` + `erodeGridHeights`，在建世页与自绘编辑器新增第 7 套地貌 **「板块造山」（`tectonic`）**，配专属雪峰山脊微缩剪影、说明文案与有机域翘曲海岸边缘。 |
| **面板流畅度、修正接线与触控规范** | `v38.8.6` + `v38.9.0`：`NationSheet` 次级卡片错峰挂载（命中缓存时主内容即时呈现）；国家精神新增 4 项实效接线（外交威望、反谍戒备、基建费用接入城防及州郡四大基建、同化成本接入文教/国教敕令，累计 10 项新维度生效）；沙盘工坊常用按钮与国家页竖签热区扩至 `≥44pt`；去重 `release_notes.json` 两条历史重复版本（门禁警告 `2 → 0`）。 |

### 2. Git 提交记录（`backup/before-overnight..4c7c75ce`）
| 提交 | 版本 / Build | 摘要 |
|---|---|---|
| `a06c9972` | `38.8.3` / 282 | 抑制单国内陆湖国界红圈高亮（保留跨国共享湖高亮）；去重 `release_notes.json` |
| `4b2cf0ac` | `38.8.4` / 283 | 接入双轨 `historicalHeadOfGov` 并补录 11 位史实政府首脑；校准人口/军力倍率；新增「亿」格式 |
| `55f5391d` | `38.8.5` / 284 | 8 部 V23 扩展剧本事件 5→10 翻倍（+40 条，全库 `563` 条，双端同步 `historical_events_v1.lgcp`） |
| `e302a06d` | `38.8.6` / 285 | `NationSheet` 次级卡片错峰挂载；接入 4 项 `NationalSpirits` 维度；扩充 44pt 触控热区 |
| `ff37aaec` | `38.8.7` / 286 | 空军航线重做（始终向上拱起往返弧线、地面弦投影、均匀法向线宽、三机编队、航程/易手/停战校验） |
| `276a4ec0` | `38.8.8` / 287 | 离线烘焙并接入 Natural Earth 1:10M 实测水系库 `ne10m_hydro.bin`（1,860 河 + 1,021 湖，290 KB） |
| `c68008aa` | `38.8.9` / 288 | 缩略图对齐 1:10M 水系与 60K/120K 掩膜、12 部扩展剧本无人区留白、`tectonic` 模板、60K/120K 上限提升 |
| `ef3162ef` | `38.9.0` / 289 | 修复 `V16OverhaulTests` 顶点核算 + 落地阶段 4 第 1 轮红蓝对抗 8 项高 ROI 改进 |
| `4c7c75ce` | `38.9.1` / 290 | 落地阶段 4 第 2 轮红蓝对抗改进（随机/自绘湖泊实心深水、选图一步直出消闪烁、湖岸闭合切线平滑、3200 锚点上限） |

### 3. 核心改动文件清单（49 项归类）
- **地理水系与地图生成**：`ios-native/Core/Sources/LieguojiCore/02_GeographyGIS/{HistoricalGeography,HistoricalBasemaps,MapLayers,CreationMap,Terrain,PixelHydrology,MeshCatalog,NativeCreation,AuthoredProvinceTopology}.swift`、`ios-native/Core/Sources/LieguojiCore/01_CoreKernel/Preview.swift`
- **空军与 Metal 渲染**：`ios-native/Core/Sources/LieguojiCore/03_Warfare/AirForceKernel.swift`、`ios-native/Render/MapShaders.swift`
- **政体、经济与剧本**：`ios-native/Core/Sources/LieguojiCore/01_CoreKernel/Custom.swift`、`04_Economy/WorldDepth.swift`、`05_DiplomacyPolity/{PolitySystem,NationInfo,NationDecrees,DiplomacyDeep,Heads}.swift`、`07_ContentRuntime/{HistoricalScenarios,HistoricalScenariosExpansionV23}.swift`
- **SwiftUI 界面与交互**：`ios-native/App/{AppTheme,TitleViews,HistoricalWorkshopViews,MapEditor,NationSheet,SandboxModWorkshopSheet}.swift`
- **离线资产管线与二进制包**：`asset-pipeline/{bake-ne10m-hydro,bake-expansion-gis,build-events-v3879,build-events-v3885}.mjs`、`ios-native/Resources/HistoricalAtlas/{ne10m_hydro.bin,scenarios_gis.bin,atlas_core_v2.lgg2}`、App 与 SPM 双端 `ContentPacks/{historical_events_v1.lgcp,manifest.json}`
- **自动化测试与版本说明**：`ios-native/Core/Tests/LieguojiCoreTests/{PreviewTests,V16OverhaulTests,V172OverhaulTests,V230M3PlusOverhaulTests,V381EpicOverhaulTests,V383ContentPackAndModularTests,V3855ArrowAndAirForceTests}.swift`、`asset-pipeline/content-pack-compiler.test.mjs`、`ios-native/project.yml`、`CHANGELOG.md`、`ios-native/Resources/Catalog/release_notes.json`

---

## 二、EGM 盲审与「左右互搏」两轮对抗辩论总结

### 阶段 2：计划表金鱼盲审（3 个无历史上下文 `egm-*` 审查代理）
- 剔除重造渲染管线、强改底层二进制 ABI 等过度设计，锁定以 `38.8.3 → 38.8.6` 小步快跑与增量测试门禁为主线（详见会话产物 `OVERNIGHT_PLAN.md`）。

### 阶段 4 第 1 轮：红方（`egm-design`）× 蓝方（`egm-inventive-catalyst`）
- **采纳并落地（`v38.9.0`）**：
  1. 贴边湖泊先对未裁剪原始环做 `earClipPolygon` 再剔除越界三角，消除硬 `clamp` 制造的自交破面；闭合湖岸前发 `-99_999` 免收尖哨兵，消除起点 3 段凹陷缺口。
  2. 1:10M 河流流向判定由首尾单格升级为首尾 20% 多点海拔均值 + 临海检测，杜绝低洼湖盆/高堤岸致整河倒流。
  3. 扩展剧本无人区新增 `lockedAnchor` 及非飞地 1 环同属邻格保护；`rome_218bce` 距离阈值由 `0.44` 放宽至 `0.62`（无人区 `49.3% → 42.8%`，保住高卢/伊比利亚/安息边疆）。
  4. 空军短程 `archW` 去掉 `10.0` 硬下限（改为 `min(74.0, max(1.8, L * 0.22))`），消除短途 6.7× 尖塔畸变。
  5. `Preview.build` 与 `MapEditor` 上限统一对齐 `480 / 1,600 / 3,200` 州与 `80` 国；`PreviewCacheStore` 增加 `baseTerrain` 两级缓存（未变 `cleaned` 时同时跳过造山与 Priority-Flood）。
  6. 补全「板块造山」UI：`templateArt["tectonic"]`、动态 `"\(Names.templates.count) 套真实地貌"`、`TerrainSilhouette` 专属碰撞雪峰剪影，并为 `generateTectonicHeights` 四周入海加 fBm 域翘曲防方框感。
  7. `WorldDepth.buildProvinceInfra` 接入 `buildCostMult`；`Custom.appointOffice("Chancellor")` 与 `Heads.watchPremier` 换人时清零 `historicalHeadOfGov[id]`；`NationSheet` 命中缓存时即时置 `bodyReady = true`；`buildRiverMesh` 延迟分配 `mainRiverCells`。
- **驳回 / 拒绝 YAGNI**：
  - 驳回 `diplomacyWeightPct` 仅读 `b` 的误报（`opinion(r, a, b)` 语义即「a 对 b 的好感」，仅计 `b` 正确）。
  - 保留 `AirForceKernel` 既有 `kind` 语义（`0` 制空、`1` 2 机近距支援 CAS、`2` 3 机重型战略轰炸人字编队）。
  - 拒绝重写 `LGH1` 格式补微湖岛洞、拒绝取消 `tectonic` `260px` 光栅限幅（保 `<20ms` 预览）、拒绝 120K 河谷扩 2 环（增耗且糊边）、拒绝 `cacheKey` 绑点数致切分辨率重渲 24 张小图。

### 阶段 4 第 2 轮：红方（`egm-zoom-out`）× 蓝方（`egm-implementation-readiness`）
- **采纳并落地（`v38.9.1`）**：
  1. **重大视觉修复**：`CreationMap.swift` 随机/自绘地图湖泊原以 16 个径向 quad 发射，湖心被着色器判为 `across=+1.0` 丢弃并描棕岸，实为「中空棕环甜甜圈」——改为复用 `[A, B, C, A, B, C]` 湖心深水三角哨兵 + 闭合羽化湖岸带，并在 `Preview.previewRiverMesh` 补齐自绘预览湖泊（同步补单测 `V172OverhaulTests`）。
  2. **消闪烁 + 提速**：移除建世页 `.nations` 模式下 `terrain == nil` 先画 `.relief` 再覆写政区的两段式闪烁，一步直出精确版图；`PreviewCacheStore` 新增 `Climate.Surface` LRU 缓存，调国家数零重复算气候地表。
  3. `HistoricalGeography.appendUniformRibbon` 闭合环首尾切线环绕平均，消除湖岸衔接微缝。
  4. `AuthoredProvinceTopology.swift:576` 锚点软上限 `2400 → 3200`；清理 `TitleViews.swift` 废弃死代码 `ScalePreset/scalePresets`。
- **驳回 / 拒绝 YAGNI**：
  - 拒绝推翻 `WorldMap` `[Float]` 河湖二进制协议；拒绝将 `MapEditor.maxNations` 在 20K 降回 24（否则打开 28 国的 `ww2_eve_1936` / `coldwar_1950` 会被截断）；拒绝为缩略图额外常驻第二份 20K `WorldMap` 占内存。

---

## 三、全部构建、测试、CI 与截图的真实核验结果

### 1. 本地校验（`v38.9.1` @ `4c7c75ce`）
- `node scripts/check-quality-gates.mjs --strict-colors`：**通过**（`swift=263, notes=322, packs=2, rawColors=0/0`）
- `node --test asset-pipeline/*.test.mjs`：**9 / 9 通过**（`167.9 ms`）
- `npm run lint`（ESLint）：**通过**
- `npx tsc --noEmit`：**通过**
- `npm run secret-scan`：**通过**（全库 1,719 个版本 + `pre-push` 增量 29 个版本，0 泄露）

### 2. GitHub Actions 远程 CI 记录
| 阶段 / 版本 | Run 链接 | `quality-gates` | `core-linux` | `archive` (IPA) | `screenshots` | 备注 |
|---|---|---|---|---|---|---|
| 基线 `v38.8.2` (`b79c1d6d`) | [47920161221](https://github.com/Ethanhui6/lieguoji-web/actions/runs/47920161221) / [47920218031](https://github.com/Ethanhui6/lieguoji-web/actions/runs/47920218031) | ✅ | ✅ `485/485` | ✅ | ✅ `47` PNG | `backup/before-overnight` 基线 |
| Wave A `v38.8.6` (`e302a06d`) | [47968975177](https://github.com/Ethanhui6/lieguoji-web/actions/runs/47968975177) | ✅ | ✅ `487/487` | ✅ | skipped | `644.3s`，`LIEGUOJI_BENCH 13.87 ms/day` |
| Wave B `v38.8.9` (`c68008aa`) | [47975174051](https://github.com/Ethanhui6/lieguoji-web/actions/runs/47975174051) | ✅ | ❌ `488/489` | ✅ | skipped | 仅 `V16OverhaulTests:142` 旧纯河道公式断言失败，已在 `v38.9.0` 修复 |
| **最终 `v38.9.1` (`4c7c75ce`) push** | **[47979901851](https://github.com/Ethanhui6/lieguoji-web/actions/runs/47979901851)** | **✅** | **✅ `489/489`（0 失败，3 跳过）** | **✅** | skipped | 全部 11 部 `SCENARIO_AUDIT` **`warnings=none`**（见下） |
| **最终 `v38.9.1` (`4c7c75ce`) 截图** | **[47979903326](https://github.com/Ethanhui6/lieguoji-web/actions/runs/47979903326)** | **✅** | skipped | **✅** | **✅ `47` PNG** | 产物 `16134432526`（`158.9 MB`，SHA-256 `a00089e8...`） |

- **11 部去重 `SCENARIO_AUDIT` 全零警告**（`dup=0, dirty=0, splinters=0, butterfly=0`）：
  `rome_218bce`（54/54 100%）、`ming_qing_1644`（33/33 100%）、`hanwu_133bce`（26/26 100%）、`cuban_1962`（60/60 100%）、`sanguo_208`（53/53 100%）、`sengoku_1560`（77/77 100%）、`mediterranean_533`（16/16 100%）、`jiawu_1894`（43/44 98%）、`china_1931`（99/102 97%）、`ww2_europe_1939`（108/111 97%）、`liberation_1946`（41/44 93%）。
- **基准与模拟器遥测（诚实说明 VM 波动）**：
  - `47979901851` 的 Linux Runner 总测时 `1085.9s`（较 `47968975177` 的 `644.3s` 慢约 **1.68×**），因此 `LIEGUOJI_BENCH` 报 `open=242.3ms, ms/day=23.18`（`47968975177` 为 `125.6ms, 13.87 ms/day`）。
  - `47979903326` 的 macOS 模拟器 Runner 同理较基线 `47920218031` 慢约 **1.60×–1.66×**（同款未改动的 `web-generate` 从 `18.27s → 29.28s`，`web-startup` 从 `2.61s → 4.34s`）；原生 `swift` 建图 `3.702s`（仍比网页引擎快 **7.9×**）。
  - 遥测门禁全绿：`tour-status` `finished=true`、`advance-ownership` `passed=true (backwards=0)`、`color-contrast` `passed=true (borderLeast=64.25)`、`map-unrolled` `passed=true (0.550s)`、`name-placement` `passed=true (12/12, maxAngle=0)`、`name-stability` `passed=true (blinks=0, moved=0, 3915 frames)`、`wash-demo` `ceasefire.passed=true, gpuMs.avg=0.158ms, p95 callbackGap=16.67ms`。
  - `panel-profile`：`province/army/ranking` 均保持 `p95=16.67ms`；`nation` `p95=39.32ms, avg=31.46ms`（含 1 次软件模拟器宿主尖峰 `maxMs=1253.96ms`，基线为 `298.69ms`，需真机实测确认）。
- **关键截图目视核验（5 张）**：
  - `53-scenario-918-nation.png`：单国内陆湖（洪泽/高邮/太湖/鄱阳/洞庭）红圈高亮彻底消除，外围国界朱砂描边锐利，`TW-Kai` 国家抽屉排版工整无遮挡。
  - `54-scenario-ww2.png`：欧洲 1:10M 实测水系柔和细腻，巴拉顿湖与北欧湖群轮廓自然无破洞（备注：在深绿/深棕大国底色上河道偏克制雅致，若你希望河道更醒目，后续可 1 行调亮/微增 `widthBoost`）。
  - `03-world.png`：随机地图内陆湖泊全部为**实心青绿深水 + 柔和岸线波纹**，彻底无中空棕环。
  - `01c-new-world.png`：随机预览雪峰柔和无刺眼纯白雪条，支流纤细连续，「7 套真实地貌」标题清晰可见，无空白闪烁。
  - `52-scenario-918-closeup.png`：东北与朝鲜半岛水系连续无破洞（备注：存在 2 处既有地名/国名微压字——「委员会」与「哈尔滨」、「帝国」与「安州」，留待后续标签避让微调）。

### 3. 尚未测得 / 未自动发布项
- 本地为 Windows 10（无本地 Xcode/Swift/Python），Swift 编译与测试均在 GitHub Actions 远程 Linux/macOS 完成；未运行本地 Python `server.py`。
- 未在物理 iPhone 真机实测 120Hz ProMotion 滑动手感、发热与续航（`panel-profile` 的 `nation` 单次 1.25s 尖峰受云端软件模拟器 CPU 负载影响）。
- **60K/120K 热更包待同步发布**：已在本地（gitignored）重烘好完整 24/24 剧本的 `.autopilot/hotpack-v7-build/HDMeshes/scenarios_gis_60k.bin`（`2,812.3 KB`）与 `scenarios_gis_120k.bin`（`5,631.2 KB`）。为避免破坏线上 `hotpack-v7-manifest.json` 的 SHA-256 校验，**未擅自覆盖远端 Release**；且当前客户端已具备自动从 20K 权威掩膜上采样的离线兜底，等你准备更新 `hotpack-v7` 时再一并上传并刷新 manifest 即可。

---

## 四、明早建议重点亲自试玩 / 验收的 3 个地方

1. **二战 1939 欧洲剧本 — 空军往返航线 + 1:1000 万实测河湖**：
   开局推进数日触发德波空战，观察各方向（尤其向东与短途）战机是否**全部向上拱起、影机分离且贴合地面弦、抵达目标后盘旋掉头低弧返航**（战略轰炸三机编队），同时拉近查看莱茵河、多瑙河、维斯瓦河、巴拉顿湖与北欧湖群的自然弯曲与岸线衔接（并确认河道显眼程度是否合你胃口）。
2. **九一八 1931 中国剧本 — 选中中华民国核验湖泊、双轨领袖与国家精神**：
   点选「中华民国国民政府」，确认洪泽/鄱阳/洞庭/太湖**不再套刺眼红圈**；打开国家抽屉与内阁页确认双轨「元首 + 首脑」（亦可看一战 1914 英法德俄意或甲午大清李鸿章/日本伊藤博文），并尝试手动改任宰相验证静态旧名即时交接；在州郡修建水利/市集/城防核验 `buildCostMult` 费用生效。
3. **选图页与随机建世页 — 完整不裁切缩略图、无人区留白、零闪烁与「板块造山」**：
   浏览 `cuban_1962`、`rome_218bce`、`chunqiu_632bce`、`wudai_936` 卡片，确认 16:9 版图**完整等比不裁边**、河流湖泊为真实 1:10M、无关边疆/极地/沙漠正确留白；切到随机建世页，下滑选第 7 套 **「板块造山」** 地貌，切「势力范围」视图与拖动州数/国家数步进器，确认**不再先闪纯地形再跳出国界**，进入游戏后确认随机内陆湖泊为饱满实心深水；再挑一部 V23 剧本（如春秋/汉武/解放战争/古巴危机）体验翻倍后的 10 条因果事件链。
