# 列国纪 v17.1.0 (Build 214) 缺陷清剿、史实修正与系统升级台账

本台账按实证原则记录 v17.1.0（Build 214）实际落地改动与对应代码位置。未做真机压测的宏观性能百分比统一标注 `not measured`，仅陈述真实代码变更与已执行的校验结果。

---

## 一、核心客户端、交互、渲染与网络 Bug 修复

1. **开局点击开始无响应，需切后台再切回才动**
   - `ios-native/App/NativeHost.swift:575-605, 867, 1493, 1560-1568, 1656-1695, 1738`：新增 `worldSyncedToRemote` 与 `isRemoteStreamReady` 状态机；新建/载入世界后台同步云服期间不再发送抢跑 `streamConfig` 也不阻塞本地 `step()`，进图 0ms 即可起手本机推演；后台同步完毕自动追齐日期（上限提至 600 日）并触发 `onRemoteWorldSynced` 无缝原子切流；同步失败触发 `onRemoteSyncFallback` 干净清标不假死。
   - `ios-native/App/GameModel.swift:1110-1135, 1637-1647, 1759-1767, 1939-2035`：进入 `.playing` 与按下 `play()` 时强制清除残留 `sheetOpen` / `modalOpen` 并调用 `controller.wakeForPlay(...)` 唤醒画布；云端推流空闲超时时自动校验待批事件并以 `resetEpoch: true` 重启推流。
   - `ios-native/Render/MapView.swift:243-252`：新增 `MapController.wakeForPlay(clearModal:)` 强制唤醒 Metal 渲染链路。
2. **地图船只超高速乱窜、瞬移与变色闪烁**
   - `ios-native/Core/Sources/LieguojiCore/NativeView.swift:840-852`：修复舰队 `pathSpeed` 误算为 `360`（实际日航程 `55` 的 6.55 倍）导致的客户端超前冲刺→服务端锚点强拉回频闪。
   - `ios-native/App/GameModel.swift:59-61, 3317-3335`：商船改为按真实墙钟恒定舒缓速度（`12` 图格/秒，完全不受 64× 倍速狂飙影响）巡航、固定母港国色消除折返变色频闪、剔除 `<20` 图格超短航线。
   - `ios-native/Render/MapRenderer.swift:1557-1580, 1641-1656`：放宽舰队平滑相位校正阈值，并禁止 `Merchant` / `Port` / `Fleet` 进入淡入 `fading` 与消亡 `dying` 列表，消除闪烁。
3. **启动动画消失、静态方框贴图丑陋与右上角 UI 错位**
   - `ios-native/App/TitleViews.swift:275-315`：修复标题页右上角在线名帖/更新胶囊在窄屏与灵动岛区域挤压碰撞问题（收紧最大宽度与顶边距）。
   - `ios-native/App/TitleViews.swift:1316-1460`：彻底重写 `LaunchingBackdropView`——以 `TimelineView` 实时监听 `controller.revealNow` 令开卷幕在 `reveal > 0.04` 时丝滑淡出，完整呈现 Metal 八笔水墨山河展卷动画；摒弃生硬静态方框截图，改用全屏水墨晕染、双环鎏金经纬仪、动态水墨远山与居中古籍题签。
   - `ios-native/App/TitleViews.swift:1603-1635`：修复加载页右上角「返回标题 / 跳过展卷」按钮顶边距与状态切换。
   - `ios-native/App/GameModel.swift:1676-1680`：恢复 2.4 秒柔和八笔水墨开卷动画时长（支持一键跳过）。
   - `ios-native/App/OnlineAuthViews.swift:70-89`：为标题页右上角昵称增加单行截断与最大宽上限，防止长昵称顶破胶囊。
   - `ios-native/App/GameView.swift:815-845, 925-985, 1137-1225`：修复战局顶栏窄屏日期胶囊挤压右侧工具栏、以及第二行「亲手抉择 + 云服延迟」胶囊垂直错位与固定宽度溢出。
4. **历史事件弹窗超时自动跳过 & 界面重做 & 高清服务器配图**
   - `ios-native/Core/Sources/LieguojiCore/HistoricalEvents.swift:320-415, 530-566`：彻底删除 45/90 日 `staleLimit` 自动过期逻辑与 `"事件已过期"` 报错；新增 `hasBlockingPendingEvent(_:)`。
   - `ios-native/Core/Sources/LieguojiCore/NativeEngine.swift`：`advance(days:)` 每日前后检查 `hasBlockingPendingEvent`，未批阅绝不推进世界日期。
   - `ios-native/Core/Sources/LieguojiServer/main.swift`：`SimStreamer` 检测到未批阅事件时立即暂停推流。
   - `ios-native/App/NativeHost.swift:1947-1956` & `ios-native/App/GameModel.swift:1939-1945, 2382-2388, 4033-4048`：禁止在未批阅事件存在时继续推进，并兜底处理长时间阅览事件后的空闲断连，绝不提示超时。
   - `ios-native/App/HistoricalEventModal.swift`：全面重做御批弹窗（168–176pt 全幅高清影像头图、悬浮墨玉日期铭牌、零超时停表提示、带序号抉择卡、新增 7 类因果算子中文标签并修正旧版 `tech` 误显示「核武」缺陷）；新增 `EventScrollImageCache.loadServerHD` 优先从服务器 `/api/v1/event-art/<key>.jpg` 加载并磁盘持久化 1600px 高清历史影像。
   - `server-deploy/platform/server.py`、`event_art_sources.json`、`sync_hd_event_art.py`：新增 69 项 Wikimedia Commons 公共领域/CC 授权 1600px 高清史图托管、原子缓存与按需拉取接口（含 17 幅单事件专属真实历史影像）。
5. **全界面弹窗与控件细节修复**
   - `ios-native/App/QuickSheet.swift:36-46, 167-185, 240-255`：同步实际城防等级 `info.defense`；现代剧本隐藏古代宗教起义并切换现代起义称谓、过滤古代政体（封建/幕府/汗国/骑士团等）与古代制度（科举/府兵/均田等）；人口/存粮滑块量程对齐 `10_000...20_000_000`。
   - `ios-native/App/ProvinceSheet.swift:154-160, 303-307`：围城进度条与百分比严格截断 `0...1`；人口/存粮滑块扩展至 2,000 万并消除步进错位。
   - `ios-native/App/ArmySheets.swift:26-44, 224-232, 255`：军团列表防多标签挤爆军名；士气与补给条严格截断 `0...1` 且现代剧本称「补给」而非「粮草」；解散确认改用 `Names.wan` 可读兵力。
   - `ios-native/App/DiplomacyBoard.swift:146, 174-188, 212-222`：防按钮文字换行与窄屏截断。
   - `ios-native/App/MenuSheets.swift:107-113, 226-234`：修正昵称品秩换行与自定义年份输入非法整数校验。
   - `ios-native/App/PaperUI.swift:261-266, 329`：地图视角切换宫格与图例单位统一（「州」）。
   - `ios-native/App/CloudUpdateView.swift:71-78, 274-282, 327-332`：热更进度百分比与进度条严格截断 `0...1`。

---

## 二、史实准确性与现代剧本净化（100+ 项覆盖）

1. **永久中立国机制**：
   - `ios-native/Core/Sources/LieguojiCore/HistoricalScenarios.swift`：新增 `permanentNeutralSpecs(for:)`，覆盖二战（瑞士、瑞典、爱尔兰、葡萄牙、西班牙、土耳其）、一战（瑞士、荷兰、西班牙、瑞典、挪威、丹麦）与 1931 剧本（西藏）。
   - `ios-native/Core/Sources/LieguojiCore/HistoricalEvents.swift`、`DiplomacyDeep.swift`、`DiplomacyBridge.swift`、`Custom.swift`、`NuclearWarfare.swift`：全链路禁止永久中立国被 AI 宣战、主动宣战、拉入反霸包围网、签署互防同盟、被盟约拖下水或战前误入总体战经济。
2. **1939 德国优先闪击波兰（不再先打法国）**：
   - `ios-native/Core/Sources/LieguojiCore/WarCouncil.swift`：新增战区先后与静坐守势（`holdOnlyEnemies`）机制——1939 德军在波兰未亡前全力执行白色方案攻波兰，对法/荷比卢保持齐格菲防线守势；法军在马奇诺防线保持静坐守势直至西线大战爆发；同步补齐一战施里芬计划（先比利时后俄国）与 1931 关东军先攻东北逻辑。
3. **九一八 / 二战等近现代剧本政体、起义与王朝全面去古代化**：
   - `ios-native/Core/Sources/LieguojiCore/EraMilitarySystem.swift`：新增 `HistoricalEra.isModernEra`。
   - `ios-native/Core/Sources/LieguojiCore/HistoricalScenarios.swift`：修正 1931 中国 7 大地方派系（东北军/晋绥军/桂系/川军/马家军/新疆/滇军）`Empire/warlord` → `Republic/junta`，修正二战意大利（法西斯王国·墨索里尼）、希腊、保加利亚、泰国等政体错配。
   - `ios-native/Core/Sources/LieguojiCore/Uprisings.swift`、`Founding.swift`、`NobleRevolt.swift`、`DiplomacyDeep.swift`：近现代剧本彻底禁用古代宗教事件（毁寺没产/白莲香会）、古代王朝复辟池（大秦/大汉/大唐/大宋/大明/大清）、黄袍加身、禅让、王室联姻宣称王位与世家门阀叛乱，启用贴合近现代的共和/抗争名号与体制。
4. **因果建国与地图实变算子**：
   - `ios-native/Core/Sources/LieguojiCore/HistoricalEvents.swift`：实装 7 大新因果算子（`create_puppet`、`cede_region`、`fortify`、`neutral`、`tech`、`rename`、`manpower`）。
   - `ios-native/Core/Sources/LieguojiCore/HistoricalEventsCatalog.swift`：升级 `manchukuo_1932`（长春/沈阳/哈尔滨真实建立「伪满洲国」傀儡国并由爱新觉罗·溥仪任执政）、`bohemia_1939`（建立「斯洛伐克共和国」）、`vichy_france_1940`（改组「维希法国」）、`mukden_1931`（精确移交沈阳/锦州）、`france_maginot_1937` / `fall_weiss_1939` / `winter_war_1939` / `swiss_redoubt_1940` / `great_wall_1933`（真实筑垒与中立生效）。

---

## 三、新增 110 项多分支互动历史大事件（161 → 271 项）

- `ios-native/Core/Sources/LieguojiCore/HistoricalEventsCatalogV171.swift`：全新编写 110 项全多分支因果历史事件，覆盖全部 12 个官方历史剧本（二战欧/亚、1936 二战前夜、1931 九一八抗战、1914 一战、1805 拿破仑、1948 冷战、战国、三国、盛唐、宋金、明清、日本战国），每项均包含史实与架空分支、清晰后果算子与高清史图映射。

---

## 四、军队 AI 升级与人口/军事/经济真实度修复

- `ios-native/Core/Sources/LieguojiCore/WarCouncil.swift`：升级 `CouncilForceSnap`（携带 `morale`、`supplies`、`isFast`）与 `CouncilContext`（携带 `provDefense`、`provMountain`、剧本与已触发事件）；实装集中主力各个击破、宽防线填补缺口、装甲机动部队避开重堡/高山寻找侧翼薄弱点突破、强攻要塞兵力倍数集结，以及补给或士气 `<26` 非交战部队自动回撤安全友州休整。
- `ios-native/Core/Sources/LieguojiCore/Finance.swift`：复用 `Regimes.currentMonthIndex` 将月度人口/财政结算由 $O(N \times P)$ 降至 $O(P)$（具体提速幅度：`not measured`）；新增州郡人口承载力 Logistic 阻尼与 NaN 守卫、现代政体科技减腐，修复零/负岁入下负债率除零 NaN。
- `ios-native/Core/Sources/LieguojiCore/CombatReader.swift`：现代陆战与围城接入制空权加成（`NuclearWarfare.airSuperiorityBonus`）与民心战意韧性，并加固乘数有限值约束。
- `ios-native/Core/Sources/LieguojiCore/Daily.swift`：修复人口与存粮 NaN/负值渗透，限制单日极端饥荒人口骤降上限（≤0.35%/日）并补充和平期自然人口恢复，加固 `originalArmyDay` 补给与士气区间。

---

## 五、性能与网络指标说明

- 本次已落地多项真实算法与带宽优化（月度结算 $O(N \times P) \to O(P)$、商船减量免频闪、开局 0ms 本地起手异步云同步、事件高清图本地磁盘持久化缓存与 HTTP ETag/304 复用）。
- 受限于本地 Windows 环境无真机 Xcode Instruments 采样条件，实机端到端帧率/耗时提升百分比标注为 `not measured`，不在台账中虚构数值。
