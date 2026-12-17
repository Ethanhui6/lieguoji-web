import Foundation

/// v8.0.0 真实历史事件链引擎与「史实路线 / 架空路线」控制系统：
/// - 玩家开启历史剧本时可自由选择：
///   1. `historical`（史实路线）：严格按历史年月推进重大事件（德奥合并、慕尼黑协定、九一八事变、七七事变、
///      白色方案闪击波兰、苏德密约瓜分波兰、黄色方案绕道低地三国、维希停战、巴巴罗萨、偷袭珍珠港、八月风暴等），
///      AI 100% 遵循史实分支并锁死历史同盟阵营，绝不无故退盟背刺；
///   2. `sandbox`（架空路线）：历史事件依旧按期触发，但玩家与 AI 均可自由选择历史分歧支线（如奥地利拒并、
///      东北军死战、波兰割让但泽、日本北进苏联、法国死守本土等），演义全新架空世界线！
/// - 每一条事件均具备真实引擎层实效（领土吞并、割地瓜分、成立附庸、强制宣战、锁盟参战、战役闪电战 Buff、
///   全球紧张度与工业产能剧变），并推送图文并茂的历史事件报刊弹窗供玩家实时批阅或抉择。
public enum HistoricalEvents {

    public struct Choice: Codable, Equatable, Sendable {
        public let title: String
        public let subtitle: String
        public let isHistorical: Bool
        public let effectCode: String
        /// v38.7.9 可选 AI 自由演义基础权重（向后兼容旧内容包，缺省 nil 时由引擎按史实/架空默认权重计算）。
        public let aiWeight: Double?

        public init(title: String, subtitle: String, isHistorical: Bool, effectCode: String, aiWeight: Double? = nil) {
            self.title = title
            self.subtitle = subtitle
            self.isHistorical = isHistorical
            self.effectCode = effectCode
            self.aiWeight = aiWeight
        }
    }

    /// v17.4.0 形势驱动事件条件（彻底告别「不看战局死按日期硬触发」的穿越弹窗）。
    public indirect enum EventCondition: Sendable {
        /// 指定势力控制包含关键词的要城数量 ≥ minMatches
        case controlsCity(specId: String, keywords: [String], minMatches: Int)
        /// 进攻方实控原属防守方的州郡比例（或防守方失地率）≥ minRatio
        case occupiedRatio(attackerSpec: String, victimSpec: String, minRatio: Double)
        /// 指定势力的活跃陆军已抵达包含关键词的要城或其 `maxHops` 跳邻州内（兵临城下）
        case armyNearCity(specId: String, keywords: [String], maxHops: Int)
        /// 指定势力当前实控州数 ≥ minCount / ≤ maxCount
        case provinceCountAtLeast(specId: String, minCount: Int)
        case provinceCountAtMost(specId: String, maxCount: Int)
        /// 外交交战 / 和平状态
        case atWar(String, String)
        case atPeace(String, String)
        /// 历史事件前置 / 互斥
        case eventFired(String)
        case eventNotFired(String)
        /// 势力存活 / 灭亡
        /// A named living participant from this state, optionally the current ruler.
        case participant(specId: String, name: String, leader: Bool)
        case nationAlive(String)
        case nationDead(String)
        /// 厌战度/战争损耗达到阈值（0–100）
        case minWarExhaustion(specId: String, threshold: Double)
        /// 季节月份窗口（如俄国严冬 [11, 12, 1, 2]）
        case seasonMonths([Int])
        /// 任一子条件满足即成立（OR 组合）
        case anyOf([EventCondition])
        /// 全部子条件同时满足方成立（v19.0.0 严格 AND 组合，杜绝未占领完东北就凭 2 城提前成立满洲国）
        case allOf([EventCondition])
    }

    /// v19.0.0 三类明确事件触发分层：
    /// - `chronicle`：全球/时代纪年背景事件（纯时间推进，不凭空割地建傀儡）
    /// - `situation`：实时战局/实控触发事件（严格以地图占领/要城/交战为准）
    /// - `causal`：前置因果链事件（依上游事件结果衍生）
    public enum TriggerKind: String, Codable, Sendable {
        case chronicle
        case situation
        case causal
    }

    /// 供局内「史实风云推演台」实时展示每条待发事件的战局进度（v21.0.0 增补量化达成比例 `progressRatio`）。
    public struct EventConditionProgress: Codable, Equatable, Sendable {
        public let label: String
        public let met: Bool
        public let detail: String
        /// 0.0...1.0 量化达成度（供推演台绘制宣纸进度条；向后兼容旧解码默认为 nil）
        public let progressRatio: Double?

        public init(label: String, met: Bool, detail: String, progressRatio: Double? = nil) {
            self.label = label
            self.met = met
            self.detail = detail
            self.progressRatio = progressRatio
        }
    }

    public struct EventStatusSnapshot: Codable, Equatable, Sendable, Identifiable {
        public let id: String
        public let title: String
        public let dateLabel: String
        public let triggerYear: Int
        public let status: String // "pending" | "ready" | "fired" | "obsolete"
        public let conditions: [EventConditionProgress]
        /// v21.0.0 触发分层（"situation" / "causal" / "chronicle"）
        public let triggerKind: String?
        /// v21.0.0 综合达成进度 0.0...1.0
        public let overallProgress: Double?
        /// v21.0.0 上游前置因果事件中文标题列表
        public let prerequisiteTitles: [String]?
        public let decision: DecisionSnapshot?

        public init(
            id: String,
            title: String,
            dateLabel: String,
            triggerYear: Int,
            status: String,
            conditions: [EventConditionProgress],
            triggerKind: String? = nil,
            overallProgress: Double? = nil,
            prerequisiteTitles: [String]? = nil,
            decision: DecisionSnapshot? = nil
        ) {
            self.id = id
            self.title = title
            self.dateLabel = dateLabel
            self.triggerYear = triggerYear
            self.status = status
            self.conditions = conditions
            self.triggerKind = triggerKind
            self.overallProgress = overallProgress
            self.prerequisiteTitles = prerequisiteTitles
            self.decision = decision
        }
    }

    public struct EventSpec: Sendable {
        public let id: String
        public let scenarioIds: Set<String>
        /// 触发所需游戏日下限（或目标年份+月份）
        public let triggerYear: Int
        public let triggerMonth: Int
        public let minDay: Int
        /// Day within the scenario's calendar. Nil means only the month is documented.
        public let triggerDay: Int?
        public let requiresHistoricalChoice: Bool
        public let title: String
        public let headline: String
        public let dateLabel: String
        public let body: String
        public let effectSummary: String
        /// 对应 `EventScrolls/<illustration>.png` 卷轴插图键名
        public let illustration: String
        /// 主导决策国家（HistoricalNationSpec.id）
        public let actorSpecId: String
        public let targetSpecId: String?
        public let choices: [Choice]
        // MARK: v14.0.0 局势前置条件（全部默认 nil，保持目录定义向后兼容）
        /// 必须已触发过某前置历史事件
        public let requiresEvent: String?
        /// 若某事件已触发则本事件不再触发（互斥分支）
        public let forbidsEvent: String?
        /// 要求指定双方当前正处于交战状态
        public let requireAtWar: (String, String)?
        /// 要求指定双方当前处于和平状态
        public let requireAtPeace: (String, String)?
        /// 要求主导方相对目标方的综合国力比 ≥ 该值（防止弱国凭空吞并/胁迫强国）
        public let minPowerRatio: Double?
        /// 要求目标方当前实控州占初始领土比例 ≤ 该值（如维希停战/罗马尼亚倒戈只在战局崩盘时触发！）
        public let maxTargetControlRatio: Double?
        // MARK: v17.4.0 形势驱动条件、架空过期与允许目标已亡国（如伪满洲国建国于东北全境陷落之后）
        public let conditions: [EventCondition]
        public let obsoleteIf: [EventCondition]
        public let maxYear: Int?
        public let allowDeadTarget: Bool

        private static func hasSituationCondition(_ cond: EventCondition) -> Bool {
            switch cond {
            case .controlsCity, .occupiedRatio, .armyNearCity, .provinceCountAtLeast,
                 .provinceCountAtMost, .atWar, .atPeace, .minWarExhaustion, .participant:
                return true
            case .eventFired, .eventNotFired, .nationAlive, .nationDead, .seasonMonths:
                return false
            case let .anyOf(subs):
                return subs.contains(where: hasSituationCondition)
            case let .allOf(subs):
                return subs.contains(where: hasSituationCondition)
            }
        }

        private static func hasCausalCondition(_ cond: EventCondition) -> Bool {
            switch cond {
            case .eventFired, .eventNotFired:
                return true
            case let .anyOf(subs):
                return subs.contains(where: hasCausalCondition)
            case let .allOf(subs):
                return subs.contains(where: hasCausalCondition)
            default:
                return false
            }
        }

        /// 自动推断事件所属触发分层（战局实控优先 > 前置因果链 > 纯编年背景）。
        public var inferredTriggerKind: TriggerKind {
            if requireAtWar != nil || maxTargetControlRatio != nil || conditions.contains(where: Self.hasSituationCondition) {
                return .situation
            }
            if requiresEvent != nil || forbidsEvent != nil || conditions.contains(where: Self.hasCausalCondition) {
                return .causal
            }
            return .chronicle
        }

        public init(
            id: String,
            scenarioIds: Set<String>,
            triggerYear: Int,
            triggerMonth: Int,
            minDay: Int,
            title: String,
            headline: String,
            dateLabel: String,
            body: String,
            effectSummary: String,
            illustration: String,
            actorSpecId: String,
            targetSpecId: String?,
            choices: [Choice],
            requiresEvent: String? = nil,
            forbidsEvent: String? = nil,
            requireAtWar: (String, String)? = nil,
            requireAtPeace: (String, String)? = nil,
            minPowerRatio: Double? = nil,
            maxTargetControlRatio: Double? = nil,
            conditions: [EventCondition] = [],
            obsoleteIf: [EventCondition] = [],
            maxYear: Int? = nil,
            allowDeadTarget: Bool = false,
            triggerDay: Int? = nil,
            requiresHistoricalChoice: Bool = false
        ) {
            self.triggerDay = triggerDay
            self.requiresHistoricalChoice = requiresHistoricalChoice
            self.id = id; self.scenarioIds = scenarioIds
            self.triggerYear = triggerYear; self.triggerMonth = triggerMonth; self.minDay = minDay
            self.title = title; self.headline = headline; self.dateLabel = dateLabel
            self.body = body; self.effectSummary = effectSummary; self.illustration = illustration
            self.actorSpecId = actorSpecId; self.targetSpecId = targetSpecId; self.choices = choices
            self.requiresEvent = requiresEvent; self.forbidsEvent = forbidsEvent
            self.requireAtWar = requireAtWar; self.requireAtPeace = requireAtPeace
            self.minPowerRatio = minPowerRatio; self.maxTargetControlRatio = maxTargetControlRatio
            self.conditions = conditions; self.obsoleteIf = obsoleteIf
            self.maxYear = maxYear; self.allowDeadTarget = allowDeadTarget
        }
    }

    public struct PendingModal: Codable, Equatable, Sendable {
        public let id: String
        public let title: String
        public let headline: String
        public let dateLabel: String
        public let body: String
        public let effectSummary: String
        public let illustration: String
        public let isHistoricalRoute: Bool
        public let choices: [Choice]
        public var actorName: String? = nil
        public var actorColor: String? = nil
        public var targetName: String? = nil
        public var targetColor: String? = nil
        public var focusProvince: Int? = nil
        public var resolved: Bool? = nil
        public var appliedEffectCode: String? = nil
        // v14.0.0：双方实时军力/工业/疆域对比与已生效分支标题（供 HOI4 级事件报刊弹窗渲染）
        public var actorTroops: Int? = nil
        public var actorIC: Int? = nil
        public var actorProvinces: Int? = nil
        public var targetTroops: Int? = nil
        public var targetIC: Int? = nil
        public var targetProvinces: Int? = nil
        public var chosenTitle: String? = nil
        public var triggerReason: String? = nil
        public var recoveryReason: String? = nil
    }

    // MARK: - 路线判定与初始化

    public static func isHistoricalRoute(_ r: JS) -> Bool {
        guard !r.regimes.isNull else { return false }
        guard !r.regimes.historicalScenarioId.isNull else { return false }
        let mode = r.regimes.historicalRoute.optionalString ?? "historical"
        return mode == "historical"
    }

    public static func routeLabel(_ r: JS) -> String {
        isHistoricalRoute(r) ? "史实路线" : "架空路线"
    }

    /// v16.0.0 事件主导权模式：`"decide"`（亲手掌控全部历史分支）/ `"historical"`（严格按史实自动推演）/ `"random"`（AI 自由架空演义）。
    public static func eventControlMode(_ r: JS) -> String {
        guard !r.regimes.isNull else { return "historical" }
        if let explicit = r.regimes.eventControl.optionalString,
           explicit == "decide" || explicit == "historical" || explicit == "random" {
            return explicit
        }
        if r.regimes.playerInteractiveEvents.isTruthy && !isHistoricalRoute(r) {
            return "decide"
        }
        return isHistoricalRoute(r) ? "historical" : "random"
    }

    @discardableResult
    public static func setEventControl(_ r: JS, mode: String) -> (ok: Bool, reason: String) {
        Regimes.enable(r)
        let norm = mode.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let clean: String
        switch norm {
        case "decide", "manual", "hoi4", "player": clean = "decide"
        case "historical", "auto", "hist": clean = "historical"
        case "random", "sandbox", "ai": clean = "random"
        default: return (false, "无效的事件控制模式。")
        }
        r.regimes.eventControl = JS(clean)
        r.regimes.playerInteractiveEvents = JS(clean == "decide")
        // v38.5.4：从「亲手抉择」切回「史实自动 / 自由演义」时，立刻自动结算当前挂起事件，防止时间仍被旧弹窗卡死！
        if clean != "decide", !r.regimes.pendingEvent.isNull, !r.regimes.pendingEvent.resolved.isTruthy {
            let pid = r.regimes.pendingEvent.id.optionalString ?? ""
            let histIdx = queuedChoice(r, card: r.regimes.pendingEvent, mode: clean)
            let switched = (r.regimes["historyRevision"].safeOptionalInt ?? 0) >= 712
            _ = resolveChoice(r, eventId: pid, choiceIndex: histIdx, manual: !switched)
        }
        switch clean {
        case "decide": return (true, "已切换为「亲手抉择」：重大历史事件将由你亲自拍板走向")
        case "historical": return (true, "已切换为「史实自动」：重大事件将严格依史实自动推进")
        default: return (true, "已切换为「自由演义」：列国将依实力自由抉择架空分支")
        }
    }

    @discardableResult
    public static func setHistoricalRoute(_ r: JS, route: String) -> (ok: Bool, reason: String) {
        Regimes.enable(r)
        let clean = (route == "sandbox") ? "sandbox" : "historical"
        r.regimes.historicalRoute = JS(clean)
        return (true, clean == "historical" ? "已切回史实路线与阵营锁盟" : "已切至架空路线，列国可自由改写同盟与世界线")
    }

    /// v17.1.0：是否存在等待玩家亲自拍板的未决历史事件。
    /// 用户铁律：未批阅前绝不自动超时、绝不偷偷推进模拟时间！
    public static func hasBlockingPendingEvent(_ r: JS) -> Bool {
        guard UnitKinds.enabled, !r.regimes.isNull, r.regimes.enabled.isTruthy else { return false }
        let pe = r.regimes.pendingEvent
        return !pe.isNull && !pe.resolved.isTruthy
    }

    /// v17.4.0 局内「史实自由度」三档：`strict`（严格史实）/ `dynamic`（形势动态推演，默认）/ `sandbox`（彻底沙盒）。
    public static func historicalFreedom(_ r: JS) -> String {
        guard !r.regimes.isNull else { return "dynamic" }
        if let v = r.regimes.historicalFreedom.optionalString,
           v == "strict" || v == "dynamic" || v == "sandbox" {
            return v
        }
        return isHistoricalRoute(r) ? "dynamic" : "sandbox"
    }

    @discardableResult
    public static func setHistoricalFreedom(_ r: JS, mode: String) -> (ok: Bool, reason: String) {
        Regimes.enable(r)
        let clean: String
        switch mode.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "strict": clean = "strict"
        case "sandbox": clean = "sandbox"
        default: clean = "dynamic"
        }
        r.regimes.historicalFreedom = JS(clean)
        if clean == "sandbox" {
            r.regimes.historicalRoute = JS("sandbox")
        } else {
            r.regimes.historicalRoute = JS("historical")
        }
        switch clean {
        case "strict": return (true, "已切为「严格史实」：阵营锁盟与历史战局严格按史实演绎")
        case "sandbox": return (true, "已切为「彻底沙盒」：放宽历史事件枷锁，列国自由博弈")
        default: return (true, "已切为「动态推演」：历史事件严格依实时地图战局动态触发")
        }
    }

    // MARK: - v17.4.0 历史主战停战锁（根治九一八/抗战/二战/拿破仑异常提前停战）

    private static func warLockKey(_ a: String, _ b: String) -> String {
        a < b ? "\(a)|\(b)" : "\(b)|\(a)"
    }

    /// 锁定两支势力在指定年份之前禁止 AI 自动签署中途停战协议（不阻拦玩家手动干预停战或一方彻底亡国）。
    public static func lockHistoricalWar(_ r: JS, a: String, b: String, untilYear: Int, reason: String = "") {
        guard a != b else { return }
        Regimes.enable(r)
        if r.regimes.warLocks.isNull { r.regimes.warLocks = .object() }
        let key = warLockKey(a, b)
        let entry = JS.object()
        entry.untilYear = JS(untilYear)
        entry.reason = JS(reason)
        entry.sinceDay = r.world.day.clone()
        r.regimes.warLocks[key] = entry
    }

    /// 解除两支势力的历史停战锁（供投降/停战事件或玩家手动干预使用）。
    public static func unlockHistoricalWar(_ r: JS, a: String, b: String) {
        guard !r.regimes.isNull, !r.regimes.warLocks.isNull else { return }
        r.regimes.warLocks.delete(warLockKey(a, b))
    }

    /// 检查双方当前是否处于未到期的历史停战锁之下（彻底沙盒模式下自动放宽）。
    public static func isWarLocked(_ r: JS, a: String, b: String) -> Bool {
        guard UnitKinds.enabled, !r.regimes.isNull, !r.regimes.warLocks.isNull else { return false }
        if historicalFreedom(r) == "sandbox" { return false }
        let entry = r.regimes.warLocks[warLockKey(a, b)]
        guard !entry.isNull else { return false }
        let untilYear = entry.untilYear.safeOptionalInt ?? 9999
        let curYear = HistoricalEra.displayYear(r)
        if curYear >= untilYear {
            r.regimes.warLocks.delete(warLockKey(a, b))
            return false
        }
        return true
    }

    /// v17.1.0/v17.4.0：永久中立国判定（支持被攻击后显式写入 `false` 立即解除中立，绝不再死锁！）。
    public static func isPermanentNeutral(_ r: JS, nationId: String) -> Bool {
        guard UnitKinds.enabled, !r.regimes.isNull else { return false }
        if !r.regimes.neutralNations.isNull && !r.regimes.neutralNations[nationId].isNull {
            return r.regimes.neutralNations[nationId].isTruthy
        }
        if !r.regimes.historicalSpecIds.isNull,
           let specId = r.regimes.historicalSpecIds[nationId].optionalString {
            if specId == "switzerland" { return true }
            if isHistoricalRoute(r),
               let scId = r.regimes.historicalScenarioId.optionalString,
               HistoricalScenarios.permanentNeutralSpecs(for: scId).contains(specId) {
                return true
            }
        }
        return false
    }

    /// 动态开启或解除某国永久中立地位（解除时显式记录 `false`，避免被默认名录重新覆盖）。
    public static func setPermanentNeutral(_ r: JS, nationId: String, neutral: Bool) {
        Regimes.enable(r)
        if r.regimes.neutralNations.isNull { r.regimes.neutralNations = .object() }
        r.regimes.neutralNations[nationId] = JS(neutral)
    }

    public static func initScenario(_ r: JS, scenario: HistoricalScenario, route: String, specIdToNationId: [String: String]) {
        Regimes.enable(r)
        let cleanRoute = (route == "sandbox") ? "sandbox" : "historical"
        r.regimes.historicalRoute = JS(cleanRoute)
        if scenario.isOfficial && HistoricalScenarios.scenario(id: scenario.id) != nil {
            r.regimes["historyRevision"] = JS(ThirdPartyEventPolicy.revision)
            r.regimes["historyTriggers"] = JS.object()
            if scenario.id == "cuban_1962" { r.regimes["borderCeasefire661"] = JS(true) }
            r.regimes["historyChoices"] = JS.object()
            r.regimes["historyBackground"] = JS.object()
            let startMonth = scenario.startMonth ?? 1
            let startDay = scenario.startDay ?? 1
            for ev in eventsByScenario[scenario.id] ?? [] {
                let pastMonth = (ev.triggerYear, ev.triggerMonth) < (scenario.year, startMonth)
                let pastDay = ev.triggerYear == scenario.year && ev.triggerMonth == startMonth &&
                    (ev.triggerDay.map { $0 < startDay } ?? false)
                if pastMonth || pastDay { r.regimes["historyBackground"][ev.id] = JS(true) }
            }
        }
        if scenario.chronologyVersion == 1 {
            r.regimes["chronologyVersion"] = JS(1)
            r.regimes["historyDivergence"] = JS.object()
        }
        r.regimes.firedEvents = .object()
        r.regimes.pendingEvent = .null
        let mapObj = JS.object()
        let revObj = JS.object()
        for (specId, nid) in specIdToNationId {
            mapObj[specId] = JS(nid)
            revObj[nid] = JS(specId)
        }
        r.regimes.historicalSpecToNation = mapObj
        r.regimes.historicalSpecIds = revObj
        // v17.1.0：初始化史实永久中立国名录（瑞士在所有现代剧本永久武装中立；史实路线下亦保护瑞典/爱尔兰/葡萄牙/西班牙/土耳其等真实中立国）
        let neutralObj = JS.object()
        let neutralSpecs = HistoricalScenarios.permanentNeutralSpecs(for: scenario.id)
        for specId in neutralSpecs {
            if let nid = specIdToNationId[specId] {
                if specId == "switzerland" || cleanRoute == "historical" {
                    neutralObj[nid] = JS(true)
                }
            }
        }
        r.regimes.neutralNations = neutralObj
        // v14.0.0：记录开局各国实控州基数，供维希停战/意大利停战/罗马尼亚倒戈等条件触发事件精确判断战损比例！
        let initCounts = JS.object()
        var provCountByNation = [String: Int]()
        for p in r.world.provinces.asArray {
            if let ctrl = p.controller.optionalString { provCountByNation[ctrl, default: 0] += 1 }
        }
        for (nid, cnt) in provCountByNation { initCounts[nid] = JS(cnt) }
        r.regimes.initialProvCounts = initCounts

        // 依据历史剧本为每个国家设定真实初始军事学说、十二维开局国家精神，并立即把史实名将挂编至主力军团
        let era = HistoricalEra.current(r)
        for spec in scenario.nations {
            guard let nid = specIdToNationId[spec.id] else { continue }
            let docId = MilitaryDoctrines.defaultDoctrine(scenarioId: scenario.id, specId: spec.id, culture: spec.culture, era: era)
            _ = MilitaryDoctrines.setDoctrine(r, nationId: nid, doctrineId: docId, announce: false)
        }
        NationalSpirits.applyScenarioOpeningSpirits(r, scenario: scenario, specIdToNationId: specIdToNationId)
        MilitaryDoctrines.assignHistoricalCommanders(r)
    }

    public static func nationId(_ r: JS, specId: String) -> String? {
        guard !r.regimes.isNull, !r.regimes.historicalSpecToNation.isNull else { return nil }
        return r.regimes.historicalSpecToNation[specId].optionalString
    }

    // MARK: - 435+ 真实世界史重大历史事件库（覆盖全部 12 大官方剧本 · 支持 v21 外部脚本热更覆写）

    public static var allEvents: [EventSpec] { resolvedCatalog().all }

    /// v16.0.0 / v21.0.0 / v22.0.0 / v23.0.0：直接复用 `resolvedCatalog()` 预构建 O(1) 缓存表（零逐日字典拷贝，含全部核心、资料片与外部热更事件）。
    private static var eventsByScenario: [String: [EventSpec]] {
        resolvedCatalog().byScenario
    }

    public static var eventById: [String: EventSpec] {
        resolvedCatalog().byId
    }

    // MARK: - 每日低开销检查（按剧本预索引扫描，零拖慢模拟帧）

    public static func isProjection(eventId: String) -> Bool {
        guard let event = eventById[eventId] else { return false }
        return event.scenarioIds.contains("modern_2025") ||
            ((event.scenarioIds.contains("tang_755") || event.scenarioIds.contains("wudai_936")) &&
             event.dateLabel.contains("局势推演"))
    }

    static func followsCalendar(_ r: JS, _ ev: EventSpec, year: Int, month: Int, day: Int) -> Bool {
        // Old saves and scenarios without a specific date still use their pacing floor.
        let revised = (r.regimes["historyRevision"].safeOptionalInt ?? 0) >= 624
        // 古代诸役相隔数代，演义路线也不能让次年人物提前参战。
        if (r.regimes["historyRevision"].safeOptionalInt ?? 0) >= 643,
           ev.scenarioIds.contains(where: { $0 == "chunqiu_632bce" || $0 == "zhanguo_260bce" || $0 == "hanwu_133bce" }) {
            return day >= ev.minDay && (year, month) >= (ev.triggerYear, ev.triggerMonth)
        }
        if (r.regimes["historyRevision"].safeOptionalInt ?? 0) >= 650,
           ev.scenarioIds.contains(where: { $0 == "sengoku_1560" || $0 == "jiawu_1894" }),
           !isHistoricalRoute(r) {
            let today = r.life.currentDate.day.safeOptionalInt ?? r.world.date.day.safeOptionalInt ?? 1
            guard (year, month, today) >= (ev.triggerYear, ev.triggerMonth, ev.triggerDay ?? 1) else { return false }
        }
        if revised && isHistoricalRoute(r) {
            if let d = ev.triggerDay {
                let today = r.life.currentDate.day.safeOptionalInt ?? r.world.date.day.safeOptionalInt ?? 1
                return (year, month, today) >= (ev.triggerYear, ev.triggerMonth, d)
            }
            return day >= ev.minDay && (year, month) >= (ev.triggerYear, ev.triggerMonth)
        }
        guard day >= ev.minDay else { return false }
        let calendarReached = year > ev.triggerYear || (year == ev.triggerYear && month >= ev.triggerMonth)
        if r.regimes["chronologyVersion"].safeOptionalInt == 1 {
            if isHistoricalRoute(r) { return calendarReached }
            // Free play has no date-only intervention. Events based on the situation
            // or a prior choice can still fire and use deterministic AI weights.
            return ev.inferredTriggerKind != .chronicle && year >= ev.triggerYear - 1
        }
        if !ev.conditions.isEmpty && historicalFreedom(r) != "strict" { return year >= ev.triggerYear - 1 }
        return calendarReached
    }

    // The newspaper may be on screen before the player has made a decision.
    // Persist the outcome separately, including acknowledgements and index zero.
    // In the earlier opening, a ceasefire is possible through the 1934 pact
    // or the Xi’an settlement. Mobilizing in July cannot overturn a refusal.
    private static func chinaTalksAgreed(_ r: JS) -> Bool {
        let choices = r.regimes["historyChoices"]
        if (r.regimes["historyRevision"].safeOptionalInt ?? 0) < 624 { return true }
        let early = choices["early_united_front_1934"]
        return choices["xian_incident_1936"]["historical"].isTruthy ||
            (!early.isNull && early["index"].safeOptionalInt == 1)
    }

    private static func mobilizationForReform(_ r: JS, _ ev: EventSpec) -> String? {
        guard ev.id == "china_red_army_reorganization_1937",
              (r.regimes["historyRevision"].safeOptionalInt ?? 0) >= 624 else { return nil }
        switch r.regimes.historicalScenarioId.optionalString {
        case "china_1931": return "marco_polo_1937"
        case "china_1937": return "v3904_c37_lugouqiao"
        default: return nil
        }
    }

    static func branchBlock(_ r: JS, _ ev: EventSpec) -> String? {
        if let july = mobilizationForReform(r, ev) {
            let reply = r.regimes["historyChoices"][july]
            if reply.isNull { return "七七事变尚未作出动员决定。" }
            if !reply["historical"].isTruthy { return "七月已选择另一个动员方案，未按原定进程改编。" }
            if july == "marco_polo_1937" && !chinaTalksAgreed(r) { return "此前未就国共合作达成协议。" }
        }
        guard ev.requiresHistoricalChoice, let req = ev.requiresEvent,
              (r.regimes["historyRevision"].safeOptionalInt ?? 0) >= 624 else { return nil }
        if r.regimes["historyBackground"][req].isTruthy { return nil }
        let result = r.regimes["historyChoices"][req]
        if result.isNull { return "前一件事还未作出决定" }
        return result["historical"].isTruthy ? nil : "此前已选择另一条走向"
    }

    /// Keep the first missed date, even if the reason changes before a later
    /// offer. Only a new offer may mark recovery. Reading the tracker is pure.
    private static func noteDivergence(_ r: JS, id: String, day: Int, reason: String, announce title: String? = nil) {
        let revision = r.regimes["historyRevision"].safeOptionalInt ?? 0
        guard revision >= 712 || ((r.regimes["chronologyVersion"].safeOptionalInt == 1 || revision >= 624) && isHistoricalRoute(r)) else { return }
        if r.regimes["historyDivergence"].isNull { r.regimes["historyDivergence"] = JS.object() }
        let first = r.regimes["historyDivergence"][id].isNull
        if first {
            let record = JS.object()
            record.day = JS(day)
            record.reason = JS(reason)
            r.regimes["historyDivergence"][id] = record
        }
        if revision >= 712 {
            let record = r.regimes["historyDivergence"][id]
            if record["lastBlockReason"].optionalString != reason { record["lastBlockReason"] = JS(reason) }
            if !record["recoveryReason"].isNull { record.delete("recoveryReason") }
        }
        guard first, let title, isHistoricalRoute(r) else { return }
        _ = People.announce(r, kind: "event", text: "史实偏离 · \(title)未按期发生。\(reason)",
                            reason: "历史走向", nations: [], province: nil)
    }

    private static func noteDivergence(_ r: JS, event: EventSpec, day: Int, reason: String) {
        noteDivergence(r, id: event.id, day: day, reason: reason, announce: event.title)
    }

    private static func noteRecovery(_ r: JS, event: EventSpec, day: Int) {
        let record = r.regimes["historyDivergence"][event.id]
        guard let start = record.day.safeOptionalInt else { return }
        let elapsed = max(0, day - start)
        let when = day == 0 ? "开局" : "第\(day)日"
        let wait = elapsed > 0 ? "，距首次暂缓\(elapsed)日" : ""
        record["recoveryReason"] = JS("\(when)重新满足条件\(wait)")
        record.delete("heldEffect")
    }

    private enum Eligibility {
        case ready(String, String?)
        case blocked(String, final: Bool)
    }

    private static func powerProgress(_ ev: EventSpec, ctx: inout ConditionEvalContext) -> EventConditionProgress? {
        guard let threshold = ev.minPowerRatio else { return nil }
        let r = ctx.r
        guard let a = nationId(r, specId: ev.actorSpecId), let spec = ev.targetSpecId,
              let b = nationId(r, specId: spec), a != b, ctx.isAlive(a), ctx.isAlive(b) else {
            return EventConditionProgress(label: "国力对比", met: false, detail: "双方未齐全", progressRatio: 0)
        }
        let value = ctx.power(a) / ctx.power(b)
        let names = "\(Vassals.name(r, a))国力相当于\(Vassals.name(r, b))的"
        let detail = "\(Int((100 * value).rounded()))%，需至少\(Int((100 * threshold).rounded()))%"
        return EventConditionProgress(label: "国力对比", met: value >= threshold,
                                      detail: names + detail, progressRatio: min(1, value / max(0.01, threshold)))
    }

    /// Read-only, shared by the automatic and manual paths. A newspaper can
    /// stay pending across a save, a government change or a treaty.
    private static func liveEligibility(_ ev: EventSpec, ctx: inout ConditionEvalContext, historicalOnly: Bool = false) -> Eligibility {
        let r = ctx.r
        guard let actor = nationId(r, specId: ev.actorSpecId), ctx.isAlive(actor) else {
            return .blocked("发起方已经退出当前局势。", final: false)
        }
        let target = ev.targetSpecId.flatMap { nationId(r, specId: $0) }
        if ctx.checksFront, target == actor, ev.targetSpecId != ev.actorSpecId {
            return .blocked("双方已归于同一势力，原来的两方关系不再成立。", final: false)
        }
        if ev.targetSpecId != nil && !ev.allowDeadTarget {
            guard let target, ctx.isAlive(target) else { return .blocked("目标势力已不在场。", final: false) }
        }
        if let reason = HistoricalParticipants.reason(r, for: ev) { return .blocked(reason, final: true) }
        if HistoricalTransitions.mismatch(r, event: ev.id) { return .blocked("当事人已经不在位。", final: true) }
        if let req = ev.requiresEvent, !ctx.hasOccurred(req) {
            return .blocked("前置事件「\(eventById[req]?.title ?? req)」尚未发生。", final: false)
        }
        if let reason = branchBlock(r, ev) {
            let previous = ev.requiresEvent ?? mobilizationForReform(r, ev)
            let settled = previous.map { !r.regimes["historyChoices"][$0].isNull } ?? false
            return .blocked(reason, final: settled)
        }
        if let other = ev.forbidsEvent, ctx.hasOccurred(other) {
            return .blocked("已经走向另一条历史分支。", final: ctx.liveRules)
        }
        if let (a, b) = ev.requireAtWar {
            let check = evaluateCondition(.atWar(a, b), ctx: &ctx)
            if !check.met {
                return .blocked(ctx.rechecksDelays ? "\(check.label) · \(check.detail)" : "所需的交战关系不成立。", final: false)
            }
        }
        if let (a, b) = ev.requireAtPeace {
            let check = evaluateCondition(.atPeace(a, b), ctx: &ctx)
            guard nationId(r, specId: a) != nil, nationId(r, specId: b) != nil, check.met else {
                return .blocked(ctx.rechecksDelays ? "\(check.label) · \(check.detail)" : "尚未满足和平条件。", final: false)
            }
        }
        if ctx.rechecksDelays {
            if let gate = powerProgress(ev, ctx: &ctx), !gate.met { return .blocked(gate.detail, final: false) }
        } else if let ratio = ev.minPowerRatio, let target, ctx.isAlive(target) {
            let a = max(1.0, War26.compositePower(r, actor).total)
            let b = max(1.0, War26.compositePower(r, target).total)
            guard a / b >= ratio else { return .blocked("双方国力对比尚未达到条件。", final: false) }
        }
        if let ratio = ev.maxTargetControlRatio {
            if let target {
                let actual = ctx.controlRatio(target)
                if actual > ratio {
                    let detail = ctx.rechecksDelays
                        ? "\(Vassals.name(r, target))实控州数为开局的\(Int((actual * 100).rounded()))%，需降至\(Int((ratio * 100).rounded()))%或以下。"
                        : "实控疆域仍高于事件门槛。"
                    return .blocked(detail, final: false)
                }
            } else if ctx.rechecksDelays {
                return .blocked("目标势力尚未登场，无法核对疆域。", final: false)
            }
        }
        for condition in ev.conditions {
            let check = evaluateCondition(condition, ctx: &ctx)
            if !check.met { return .blocked("\(check.label) · \(check.detail)", final: false) }
        }
        // A declined war order must not reopen the same question every day
        // while the treaty is still in force. A different reply was available
        // on the original card and a newly offered card never executes itself.
        if ctx.rechecksDelays, let code = r.regimes["historyDivergence"][ev.id]["heldEffect"].optionalString,
           ev.choices.contains(where: { $0.effectCode == code }) {
            let held = ctx.checksThirdParty ? evaluateThirdParty(code, ev: ev, ctx: &ctx).filteredEffectCode : code
            if let reason = truceBlock(r, effect: held) { return .blocked(reason, final: false) }
        }
        if ctx.liveRules, let primary = ev.choices.first(where: \.isHistorical) ?? ev.choices.first,
           let reason = choiceBlock(primary.effectCode, ev: ev, ctx: &ctx) {
            let maySteer = !historicalOnly || (ctx.checksThirdParty &&
                evaluateThirdParty(primary.effectCode, ev: ev, ctx: &ctx).canRedirectHistorical)
            if !maySteer || !ev.choices.contains(where: {
                $0.effectCode != primary.effectCode && choiceBlock($0.effectCode, ev: ev, ctx: &ctx) == nil &&
                    (!ctx.checksFront || reversal(r, ev: ev, actorNid: actor, targetNid: target, evalCtx: &ctx,
                                                  curDay: r.world.day.asInt, effect: $0.effectCode) == nil)
            }) {
                return .blocked(reason, final: !ctx.rechecksDelays)
            }
        }
        return .ready(actor, target)
    }

    /// Only cite an actually satisfied clause. The tracker deliberately shows
    /// both branches of an OR, including the one that did not happen.
    private static func matchedFact(_ condition: EventCondition, ctx: inout ConditionEvalContext) -> String? {
        switch condition {
        case let .anyOf(branches), let .allOf(branches):
            for branch in branches where evaluateCondition(branch, ctx: &ctx).met {
                if let fact = matchedFact(branch, ctx: &ctx) { return fact }
            }
            return nil
        case let .nationDead(spec), let .nationAlive(spec):
            guard let nid = nationId(ctx.r, specId: spec),
                  let nation = ctx.r.world.nations.asArray.first(where: { $0.id.optionalString == nid }),
                  let name = nation.name.optionalString else { return nil }
            return name + (ctx.isAlive(nid) ? "仍在场" : "已失去全部州郡")
        case .seasonMonths:
            return "时令已到\(ctx.curMonth)月"
        default:
            let result = evaluateCondition(condition, ctx: &ctx)
            guard result.met else { return nil }
            return result.label + "（" + result.detail + "）"
        }
    }

    /// Include every satisfied fact in a winning branch. A true leaf of a
    /// failed conjunction does not explain why the enclosing OR succeeded.
    private static func appendEvidence(_ condition: EventCondition, ctx: inout ConditionEvalContext,
                                       to facts: inout [String]) {
        guard evaluateCondition(condition, ctx: &ctx).met else { return }
        switch condition {
        case let .allOf(parts), let .anyOf(parts):
            for part in parts { appendEvidence(part, ctx: &ctx, to: &facts) }
        default:
            if let detail = matchedFact(condition, ctx: &ctx), !facts.contains(detail) { facts.append(detail) }
        }
    }

    private static func triggerEvidence(_ ev: EventSpec, actor: String, target: String?,
                                        ctx: inout ConditionEvalContext) -> String {
        let r = ctx.r
        var facts = [String]()
        if let (a, b) = ev.requireAtWar, let detail = matchedFact(.atWar(a, b), ctx: &ctx) { facts.append(detail) }
        if let (a, b) = ev.requireAtPeace, let detail = matchedFact(.atPeace(a, b), ctx: &ctx) { facts.append(detail) }
        for condition in ev.conditions {
            if ctx.completeEvidence {
                appendEvidence(condition, ctx: &ctx, to: &facts)
            } else if facts.count < 2, let detail = matchedFact(condition, ctx: &ctx), !facts.contains(detail) {
                facts.append(detail)
            }
        }
        if ctx.rechecksDelays, let progress = powerProgress(ev, ctx: &ctx), progress.met { facts.append(progress.detail) }
        if let target, ev.maxTargetControlRatio != nil, facts.count < 2 || ctx.rechecksDelays {
            facts.append("目标实控州数为开局的\(Int((100 * ctx.controlRatio(target)).rounded()))%")
        }
        if let req = ev.requiresEvent, let previous = eventById[req], ctx.completeEvidence || facts.count < 2 {
            if let title = r.regimes["historyChoices"][req]["title"].optionalString {
                facts.append("「\(previous.title)」选择了\(title)")
            } else {
                facts.append("「\(previous.title)」已发生")
            }
        }
        if facts.isEmpty, let name = r.world.nations.asArray.first(where: { $0.id.optionalString == actor })?.name.optionalString {
            facts.append("\(name)实控\(ctx.controlCount(actor))州")
        }
        let when = r.world.day.safeOptionalInt == 0 ? "开局" : "第\(r.world.day.asInt)日"
        return ([when] + facts).joined(separator: " · ")
    }

    private static func currentMonth(_ r: JS) -> Int {
        if let m = r.life.currentDate.month.safeOptionalInt, (1...12).contains(m) { return m }
        if let m = r.world.date.month.safeOptionalInt, (1...12).contains(m) { return m }
        return max(1, min(12, (r.world.day.asInt % 365) / 30 + 1))
    }

    /// Use the actual truce in this world, not a historical date or a guessed
    /// alliance. A pact may be deliberately broken by an authored event.
    private static func truceBlock(_ r: JS, effect: String) -> String? {
        let revised = (r.regimes["historyRevision"].safeOptionalInt ?? 0) >= 712
        // These operations can declare a war even when the script does not
        // contain a separate war clause. Reject the entire option before any
        // of its earlier clauses grant money, troops or a decision.
        guard effect.contains("war:") || (revised && (effect.contains("assault_city:") ||
            effect.contains("amphibious_assault:") || effect.contains("annex:"))) else { return nil }
        for instruction in effect.split(separator: "|") {
            let parts = revised ? effectParts(String(instruction))
                : instruction.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
            guard parts.count >= 3, parts[0] == "war" ||
                  (revised && (parts[0] == "assault_city" || parts[0] == "amphibious_assault" || parts[0] == "annex")),
                  let a = nationId(r, specId: parts[1]),
                  let b = nationId(r, specId: parts[2]), let relation = Wars.relation(r, a, b),
                  relation.status.optionalString != "war", let until = relation.truceUntilDay.safeOptionalInt,
                  until > r.world.day.asInt else { continue }
            if (r.regimes["historyRevision"].safeOptionalInt ?? 0) >= 712 {
                return "\(Vassals.name(r, a))与\(Vassals.name(r, b))已停战，休战期还剩\(until - r.world.day.asInt)日。"
            }
            return "双方已停战，休战期还剩\(until - r.world.day.asInt)日。"
        }
        return nil
    }

    // Check the real signatories before recording a decision or granting the
    // first reward in a compound order. They can differ from the card's two
    // speakers. A fallen target may still be discussed, but cannot sign.
    private static func evaluateThirdParty(_ effect: String, ev: EventSpec, ctx: inout ConditionEvalContext)
        -> ThirdPartyEventPolicy.ChoiceEvaluation {
        let run = ctx.r
        var specs: Set<String> = [ev.actorSpecId]
        if let target = ev.targetSpecId { specs.insert(target) }
        for clause in effect.split(separator: "|") {
            let parts = effectParts(String(clause))
            specs.formUnion(parts.dropFirst())
            if parts.first == "united_front", parts.count >= 6 {
                specs.formUnion(parts[5].split(separator: ",").map(String.init))
            }
        }
        var nations = [String: ThirdPartyEventPolicy.NationState]()
        for spec in specs where !spec.isEmpty {
            guard let nation = nationId(run, specId: spec),
                  run.world.nations.asArray.contains(where: { $0.id.optionalString == nation }) else { continue }
            nations[spec] = .init(specId: spec, nationId: nation, name: Vassals.name(run, nation),
                                  alive: ctx.isAlive(nation), permanentNeutral: isPermanentNeutral(run, nationId: nation))
        }
        func partners(_ nation: String) -> Set<String> {
            let members = Vassals.allianceOf(run, nation)?.members.asArray.compactMap { $0.optionalString } ?? []
            return Set(members).union(DiplomacyDeep.defensePartners(run, of: nation)).subtracting([nation])
        }
        return ThirdPartyEventPolicy.evaluateChoice(effectCode: effect, actorSpec: ev.actorSpecId,
                                                      targetSpec: ev.targetSpecId, nations: nations) { left, right in
            guard let first = nations[left]?.nationId, let second = nations[right]?.nationId else { return .init() }
            let relation = Wars.relation(run, first, second)
            let firstPartners = partners(first), secondPartners = partners(second)
            func opposes(_ nation: String, _ allies: Set<String>) -> Bool {
                allies.contains { $0 != nation && ctx.isAlive($0) && Wars.relation(run, nation, $0)?.status.optionalString == "war" }
            }
            return .init(atWar: relation?.status.optionalString == "war",
                         truceDaysLeft: max(0, (relation?.truceUntilDay.safeOptionalInt ?? 0) - run.world.day.asInt),
                         allied: Alliances.areAllies(run, first, second) || firstPartners.contains(second) || secondPartners.contains(first),
                         hasPact: DiplomacyDeep.hasTreaty(run, first, second, kind: "pact"),
                         opposingAllies: opposes(first, secondPartners) || opposes(second, firstPartners))
        }
    }

    private static func choiceBlock(_ effect: String, ev: EventSpec? = nil, ctx: inout ConditionEvalContext) -> String? {
        var effect = effect
        if ctx.checksThirdParty, let ev {
            let evaluation = evaluateThirdParty(effect, ev: ev, ctx: &ctx)
            if let reason = evaluation.blockedReason { return reason }
            effect = evaluation.filteredEffectCode
        }
        let r = ctx.r
        if let reason = truceBlock(r, effect: effect) { return reason }
        guard ctx.checksFront else { return nil }
        for clause in effect.split(separator: "|") {
            let parts = effectParts(String(clause))
            guard parts.count >= 3 else { continue }
            let op = parts[0]
            switch op {
            case "annex", "annex_if_controlled", "form_union", "puppet_split", "vassal",
                 "cede", "cede_east", "cede_region", "war", "assault_city", "amphibious_assault":
                break
            default: continue
            }
            guard let a = nationId(r, specId: parts[1]), let b = nationId(r, specId: parts[2]),
                  a != b, ctx.isAlive(a), ctx.isAlive(b) else { return "当事双方已不齐全，原方案暂时无法执行。" }
            switch op {
            case "annex_if_controlled":
                guard parts.count >= 4, let pct = Double(parts[3]), pct.isFinite, (0...100).contains(pct) else {
                    return "缺少有效的占领比例。"
                }
                let gate = evaluateCondition(.occupiedRatio(attackerSpec: parts[1], victimSpec: parts[2],
                                                            minRatio: pct / 100), ctx: &ctx)
                if !gate.met { return "\(gate.label) · \(gate.detail)" }
            case "annex":
                if ctx.power(a) / ctx.power(b) < 0.75 { return "\(Vassals.name(r, a))国力不足，无法吞并\(Vassals.name(r, b))。" }
            case "cede", "cede_east", "cede_region":
                guard ctx.controlCount(a) >= 2 else { return "\(Vassals.name(r, a))仅余一州，无地可割。" }
                if op == "cede_region" {
                    // Opening deployments may refer to the old capital. Later
                    // offers must not silently substitute an unrelated province.
                    if parts.count >= 5 {
                        let capital = Rebellion.capitalProvince(r, a)
                        let sites = ctx.matchingProvinces(keywords: parts[3].split(separator: "/").map(String.init))
                        let opening = r.world.day.asInt <= 30
                        guard (opening && sites.isEmpty) || sites.contains(where: {
                            $0.controller.optionalString == a && (opening || $0.id.optionalString != capital)
                        })
                        else { return "\(Vassals.name(r, a))已无可割让的指定地区（\(parts[3])）。" }
                    }
                } else if wouldRefuseCession(r, from: a, to: b) {
                    return "\(Vassals.name(r, a))仍占兵力优势并控制大部疆域，割地条件未成立。"
                }
            default: break
            }
        }
        return nil
    }

    private static func wouldRefuseCession(_ r: JS, from: String, to: String) -> Bool {
        guard Wars.relation(r, from, to)?.status.asString == "war" else { return false }
        let defender = nationSummaryStats(r, nid: from), recipient = nationSummaryStats(r, nid: to)
        let initial = r.regimes.initialProvCounts[from].optionalNumber ?? Double(max(1, defender.provinces))
        return Double(defender.troops) >= Double(max(1, recipient.troops)) * 1.5
            && Double(defender.provinces) >= initial * 0.90
    }

    /// A content update may reuse an event ID. Never validate today's
    /// conditions and then execute a removed option from yesterday's save.
    private static func sameOffer(_ r: JS, card: JS, event: EventSpec) -> Bool {
        if let actor = card["offeredActor"].optionalString {
            let target = event.targetSpecId.flatMap { nationId(r, specId: $0) }
            guard nationId(r, specId: event.actorSpecId) == actor, card["offeredTarget"].optionalString == target else { return false }
        }
        let options = card.choices.asArray
        guard options.count == event.choices.count else { return false }
        for (stored, current) in zip(options, event.choices) {
            if stored.effectCode.optionalString != current.effectCode || stored.title.optionalString != current.title
                || stored.isHistorical.isTruthy != current.isHistorical { return false }
        }
        return true
    }

    /// Return a reason only if this card must be withdrawn. Resolved notices
    /// and older saves keep the rules that were in force when they were saved.
    private static func withdrawIfStale(_ r: JS, card: JS, chosenEffect: String? = nil) -> String? {
        guard !card.resolved.isTruthy, let id = card.id.optionalString else { return nil }
        let revision = r.regimes["historyRevision"].safeOptionalInt ?? 0
        let event = eventById[id]
        let scenario = r.regimes.historicalScenarioId.optionalString ?? ""
        let reason: String
        var permanent = true
        var heldEffect: String?
        if revision >= 701 && !card["triggerReason"].isNull {
            if !r.regimes["historyChoices"][id].isNull { return "这件事已作出决定。" }
            // A duplicate waiting in the queue must preserve why and when
            // the original offer was withdrawn.
            let priorRecord = r.regimes["historyDivergence"][id]
            if !r.regimes.obsoleteEvents[id].isNull || (revision >= 712 && r.regimes.firedEvents[id].isNull),
               let prior = priorRecord["lastBlockReason"].optionalString ?? priorRecord.reason.optionalString,
               !prior.isEmpty { return prior }
            if let event, event.scenarioIds.contains(scenario) {
                let year = HistoricalEra.displayYear(r), day = r.world.day.asInt
                var ctx = ConditionEvalContext(r: r, curYear: year, curMonth: currentMonth(r))
                if !r.regimes.obsoleteEvents[id].isNull || (event.maxYear.map { year > $0 } ?? false) {
                    reason = "已经超过事件适用期限。"
                } else if ctx.rechecksDelays && !followsCalendar(r, event, year: year, month: ctx.curMonth, day: day) {
                    reason = "尚未到达事件日期。"
                    permanent = false
                } else if ctx.rechecksDelays && !sameOffer(r, card: card, event: event) {
                    reason = "当事方或选项已经更新，请按当前局势重新决定。"
                    permanent = false
                } else if let failed = event.obsoleteIf.lazy.map({ evaluateCondition($0, ctx: &ctx) }).first(where: { $0.met }) {
                    reason = "\(failed.label) · \(failed.detail)"
                } else {
                    switch liveEligibility(event, ctx: &ctx) {
                    case let .blocked(detail, final):
                        reason = detail
                        permanent = final
                    case let .ready(actor, target):
                        if let code = chosenEffect, let conflict = choiceBlock(code, ev: event, ctx: &ctx) {
                            reason = conflict
                            if truceBlock(r, effect: code) != nil { heldEffect = code }
                            permanent = false
                        } else if let reversed = reversal(r, ev: event, actorNid: actor,
                                      targetNid: target, evalCtx: &ctx, curDay: day,
                                      effect: chosenEffect, allowAlternatives: chosenEffect == nil) {
                            reason = reversed.reason
                            if ctx.checksFront, chosenEffect != nil { permanent = false }
                        } else { return nil }
                    }
                }
            } else {
                reason = "当前剧本已经没有这件事。"
            }
            // The flag was set when the question was offered. A withdrawn
            // question is not a decision and cannot unlock a follow-up.
            r.regimes.firedEvents.delete(id)
            if revision >= 712 {
                noteDivergence(r, id: id, day: r.world.day.asInt, reason: reason)
                if let heldEffect { r.regimes["historyDivergence"][id]["heldEffect"] = JS(heldEffect) }
                if !permanent { return reason }
            } else {
                if r.regimes["historyDivergence"].isNull { r.regimes["historyDivergence"] = JS.object() }
                let entry = JS.object()
                entry.day = r.world.day.clone()
                entry.reason = JS(reason)
                r.regimes["historyDivergence"][id] = entry
            }
        } else {
            guard revision >= 643,
                  ["chunqiu_632bce", "zhanguo_260bce", "hanwu_133bce", "wudai_936", "sengoku_1560", "jiawu_1894"].contains(scenario),
                  let event, let invalid = HistoricalParticipants.reason(r, for: event) else { return nil }
            reason = invalid
            noteDivergence(r, event: event, day: r.world.day.asInt, reason: reason)
        }
        if r.regimes.obsoleteEvents.isNull { r.regimes.obsoleteEvents = .object() }
        r.regimes.obsoleteEvents[id] = r.world.day.clone()
        return reason
    }

    /// Switching from a paused newspaper uses the same weights and day seed
    /// as processing the event in that mode from the outset.
    private static func automaticChoice(_ ev: EventSpec, actorNid: String, targetNid: String?,
                                        historical: Bool, ctx: inout ConditionEvalContext) -> Int {
        let r = ctx.r, curDay = ctx.r.world.day.asInt
        let pickedIndex: Int
        let primaryIndex = ev.choices.firstIndex(where: \.isHistorical) ?? 0
        var followPrimary = historical
        if historical, ctx.checksThirdParty, ev.choices.count > 1 {
            let code = ev.choices[primaryIndex].effectCode
            followPrimary = choiceBlock(code, ev: ev, ctx: &ctx) == nil &&
                reversal(r, ev: ev, actorNid: actorNid, targetNid: targetNid, evalCtx: &ctx, curDay: curDay, effect: code) == nil
        }
        if followPrimary || ev.choices.count <= 1 {
            pickedIndex = primaryIndex
        } else {
            let seed = "\(r.world.custom.seed.optionalString ?? "")|\(ev.id)|\(curDay)"
            let altCount = max(1, ev.choices.filter { !$0.isHistorical }.count)
            var powerRatio = 1.0
            if let tNid = targetNid, ctx.isAlive(tNid) {
                powerRatio = ctx.power(actorNid) / ctx.power(tNid)
            }
            var weights = [Double]()
            weights.reserveCapacity(ev.choices.count)
            var totalW = 0.0
            for ch in ev.choices {
                var w = max(0.02, ch.aiWeight ?? (ch.isHistorical ? 0.64 : 0.36 / Double(altCount)))
                let code = ch.effectCode
                if ctx.liveRules, choiceBlock(code, ev: ev, ctx: &ctx) != nil ||
                    (ctx.checksFront && reversal(r, ev: ev, actorNid: actorNid, targetNid: targetNid,
                                                evalCtx: &ctx, curDay: curDay, effect: code) != nil) {
                    weights.append(0)
                    continue
                }
                let isAggressive = code.contains("war:") || code.contains("annex:") || code.contains("amphibious_assault:")
                let isConciliatory = code.contains("peace:") || code.contains("pact:") || code == "ack"
                if powerRatio < 0.75 {
                    if ch.isHistorical { w *= 0.62 }
                    if isAggressive { w *= 0.55 }
                    if isConciliatory { w *= 1.55 }
                } else if powerRatio > 1.65 {
                    if ch.isHistorical { w *= 1.25 }
                    if isAggressive { w *= 1.35 }
                }
                weights.append(w)
                totalW += w
            }
            let threshold = (Double(Opening.hash(seed) % 10_000) / 10_000.0) * max(0.0001, totalW)
            var acc = 0.0
            var chosen = primaryIndex
            for (ci, w) in weights.enumerated() where w > 0 {
                acc += w
                if threshold <= acc {
                    chosen = ci
                    break
                }
            }
            pickedIndex = chosen
        }
        return pickedIndex
    }

    private static func queuedChoice(_ r: JS, card: JS, mode: String) -> Int {
        let fallback = card.choices.asArray.firstIndex { $0.isHistorical.isTruthy } ?? 0
        let revision = r.regimes["historyRevision"].safeOptionalInt ?? 0
        guard mode == "random" || (mode == "historical" && revision >= ThirdPartyEventPolicy.revision), revision >= 722,
              let id = card.id.optionalString, let event = eventById[id],
              !card["triggerReason"].isNull, sameOffer(r, card: card, event: event),
              let actor = nationId(r, specId: event.actorSpecId) else { return fallback }
        let target = event.targetSpecId.flatMap { nationId(r, specId: $0) }
        var ctx = ConditionEvalContext(r: r, curYear: HistoricalEra.displayYear(r), curMonth: currentMonth(r))
        if mode == "historical", case .blocked = liveEligibility(event, ctx: &ctx, historicalOnly: true) { return fallback }
        return automaticChoice(event, actorNid: actor, targetNid: target, historical: mode == "historical", ctx: &ctx)
    }

    private static func presentNextCard(_ r: JS) {
        guard r.regimes.pendingEvent.isNull, r.regimes.eventQueue.isArray, r.regimes.eventQueue.length > 0 else { return }
        let revision = r.regimes["historyRevision"].safeOptionalInt ?? 0
        let mode = eventControlMode(r)
        // A resolved bulletin stays readable. Pending choices behind it must
        // recheck the situation left by each preceding decision in turn.
        let initialCount = r.regimes.eventQueue.length
        for _ in 0..<initialCount {
            guard r.regimes.pendingEvent.isNull, let card = r.regimes.eventQueue.asArray.first else { return }
            r.regimes.eventQueue = .array(Array(r.regimes.eventQueue.asArray.dropFirst()))
            if revision >= 722, mode != "decide", !card.resolved.isTruthy,
               !card["triggerReason"].isNull, let id = card.id.optionalString, !id.isEmpty {
                r.regimes.pendingEvent = card
                let index = queuedChoice(r, card: card, mode: mode)
                _ = resolveChoice(r, eventId: id, choiceIndex: index, manual: false, advanceQueue: false)
                continue
            }
            if revision >= 701, withdrawIfStale(r, card: card) != nil { continue }
            r.regimes.pendingEvent = card
            return
        }
    }

    public static func tickDay(_ r: JS) {
        guard UnitKinds.enabled, !r.regimes.isNull, r.regimes.enabled.isTruthy else { return }
        guard let scId = r.regimes.historicalScenarioId.optionalString, !scId.isEmpty else { return }
        guard let scenarioEvents = eventsByScenario[scId], !scenarioEvents.isEmpty else { return }
        let curDay = r.world.day.safeOptionalInt ?? 0
        let controlMode = eventControlMode(r)
        // v17.1.0 铁律：未批阅的历史事件绝不自动超时、绝不偷偷自动落地！不点就不能推动历史进程。
        // 仅在「史实自动」模式下已自动落地的号外简报，满 14 日或被下一条事件替代时才自然收起。
        if !r.regimes.pendingEvent.isNull {
            let firedDay = r.regimes.pendingEvent.firedDay.asInt
            if !r.regimes.pendingEvent.resolved.isTruthy {
                return
            } else if curDay - firedDay >= 14 {
                r.regimes.pendingEvent = .null
            }
        }
        // 若事件队列中有同月并发触发的待批事件，优先出队呈现
        presentNextCard(r)
        // 只要当前存在尚未批阅的事件，绝不让同日新事件将其覆盖！
        if !r.regimes.pendingEvent.isNull && !r.regimes.pendingEvent.resolved.isTruthy { return }
        let curYear = HistoricalEra.displayYear(r)
        let curMonth = currentMonth(r)
        let historical = isHistoricalRoute(r)
        let revised = (r.regimes["historyRevision"].safeOptionalInt ?? 0) >= 624
        let timeline = r.regimes["chronologyVersion"].safeOptionalInt == 1 || revised
        if r.regimes.firedEvents.isNull { r.regimes.firedEvents = .object() }
        if r.regimes.obsoleteEvents.isNull { r.regimes.obsoleteEvents = .object() }

        // 每 30 天顺手检查是否有新组建军团尚未挂编历史名将
        if curDay > 0 && curDay % 30 == 0 {
            MilitaryDoctrines.assignHistoricalCommanders(r)
        }

        let interactiveSandbox = r.regimes.playerInteractiveEvents.isTruthy
        HistoricalTransitions.advance(r, year: curYear, month: curMonth,
                                      day: r.life.currentDate.day.safeOptionalInt ?? r.world.date.day.safeOptionalInt ?? 1)
        HistoricalDiplomacy.advance(r, year: curYear, month: curMonth,
                                    day: r.life.currentDate.day.safeOptionalInt ?? r.world.date.day.safeOptionalInt ?? 1)
        let scenarioDef = HistoricalScenarios.scenario(id: scId)
        let scenarioStartYear = scenarioDef?.year ?? curYear
        let scenarioStartMonth = scenarioDef?.startMonth ?? 1
        var evalCtx = ConditionEvalContext(r: r, curYear: curYear, curMonth: curMonth)

        // v38.7.9 月度事件节流账本：将 1940-5 等单月扎堆 4–7 条事件的波峰平滑分散至相邻数日/次月，避免玩家被连环弹窗淹没且绝不丢事件。
        let monthKey = curYear * 12 + curMonth
        if r.regimes.eventMonthKey.safeOptionalInt != monthKey {
            r.regimes.eventMonthKey = JS(monthKey)
            r.regimes.eventMonthChronicle = JS(0)
            r.regimes.eventMonthTotal = JS(0)
        }
        var monthChronicle = r.regimes.eventMonthChronicle.safeOptionalInt ?? 0
        var monthTotal = r.regimes.eventMonthTotal.safeOptionalInt ?? 0
        let isInteractiveMode = (controlMode == "decide" || (interactiveSandbox && !historical))
        let maxMonthChronicle = (curYear == scenarioStartYear && curMonth == scenarioStartMonth) ? 3 : 2
        let maxMonthTotal = isInteractiveMode
            ? ((curYear == scenarioStartYear && curMonth == scenarioStartMonth) ? 3 : 2)
            : ((curYear == scenarioStartYear && curMonth == scenarioStartMonth) ? 4 : 4)

        var firedThisTick = 0
        for ev in scenarioEvents {
            guard r.regimes["historyBackground"][ev.id].isNull,
                  r.regimes.firedEvents[ev.id].isNull else { continue }
            guard r.regimes.obsoleteEvents[ev.id].isNull else { continue }

            let hasSituationGate = !ev.conditions.isEmpty
            let due = followsCalendar(r, ev, year: curYear, month: curMonth, day: curDay)
            if timeline && !due { continue }
            if let maxY = ev.maxYear, curYear > maxY {
                r.regimes.obsoleteEvents[ev.id] = JS(curDay)
                noteDivergence(r, event: ev, day: curDay, reason: "已超过事件适用年份 \(maxY) 年。")
                continue
            }
            if let obsolete = ev.obsoleteIf.lazy.map({ evaluateCondition($0, ctx: &evalCtx) }).first(where: { $0.met }) {
                r.regimes.obsoleteEvents[ev.id] = JS(curDay)
                noteDivergence(r, event: ev, day: curDay, reason: "\(obsolete.label) · \(obsolete.detail)")
                continue
            }
            guard due else { continue }

            // 月度节流：交互弹窗模式（decide）严格按月封顶并每日至多 1 条，避免连环弹窗刷屏；
            // 自动推演模式（顶部非阻塞快报）保留单日最多 2 条平滑节奏，且不阻断跨月跳转后的逾期史实事件补发。
            // Exact calendar events can share a month (e.g. the thirteen days of October).
            // Keep the manual one-at-a-time barrier, without moving the fourth card into November.
            let isPrologue = (revised && ev.triggerDay != nil) || (ev.minDay <= 10 && ev.triggerYear == scenarioStartYear && ev.triggerMonth <= scenarioStartMonth)
            let isOverdueBacklog = (ev.triggerYear * 12 + ev.triggerMonth) < (monthKey - 1)
            if !isPrologue && isInteractiveMode {
                if monthTotal >= maxMonthTotal { break }
                if !hasSituationGate && ev.requiresEvent == nil && monthChronicle >= maxMonthChronicle { continue }
            } else if !isPrologue && !isInteractiveMode && !isOverdueBacklog && firedThisTick >= 2 {
                break
            }

            let actorNid: String
            let targetNid: String?
            let autoFollowHistorical = (controlMode == "historical") || (historical && controlMode != "random")
            // A truce can preclude the scripted outcome while leaving a peaceful reply available.
            switch liveEligibility(ev, ctx: &evalCtx, historicalOnly: !isInteractiveMode && autoFollowHistorical) {
            case let .blocked(reason, final):
                if final { r.regimes.obsoleteEvents[ev.id] = JS(curDay) }
                noteDivergence(r, event: ev, day: curDay, reason: reason)
                continue
            case let .ready(actor, target):
                actorNid = actor
                targetNid = target
            }

            // v38.6.0 史实行为引擎「形势合理性 + 玩家偏史蝴蝶效应容错」守卫：
            // 绝不出现“法国稳守巴黎反推莱茵河却弹维希投降”或“上海未失却强行扣地迁都”的荒诞脚本杀！
            if checkButterflyEffectAndSanity(r, ev: ev, actorNid: actorNid, targetNid: targetNid,
                evalCtx: &evalCtx, curDay: curDay, allowAlternatives: isInteractiveMode || !autoFollowHistorical) {
                // The award can restore morale above the rest threshold.
                if evalCtx.checksFront { evalCtx = ConditionEvalContext(r: r, curYear: curYear, curMonth: curMonth) }
                continue
            }

            if evalCtx.liveRules {
                if r.regimes["historyTriggers"].isNull { r.regimes["historyTriggers"] = JS.object() }
                r.regimes["historyTriggers"][ev.id] = JS(triggerEvidence(ev, actor: actorNid, target: targetNid, ctx: &evalCtx))
            }
            if evalCtx.rechecksDelays { noteRecovery(r, event: ev, day: curDay) }
            // 标记触发并更新月度节流计数
            r.regimes.firedEvents[ev.id] = JS(curDay)
            firedThisTick += 1
            monthTotal += 1
            r.regimes.eventMonthTotal = JS(monthTotal)
            if !hasSituationGate && ev.requiresEvent == nil {
                monthChronicle += 1
                r.regimes.eventMonthChronicle = JS(monthChronicle)
            }

            // v16.0.0 / v17.4.0 / v38.5.4 / v38.7.9：仅在玩家明确选择「亲手抉择」或沙盒交互模式时才弹出未批阅暂停模态（每日至多 1 条，杜绝连环轰炸）；
            // 选择「史实自动 / 自由演义」时即使涉及玩家国家也顺畅自动推演并走顶部非阻塞快报，彻底消除动不动自动暂停！
            if isInteractiveMode && ev.choices.count > 1 {
                enqueueOrShowPendingModal(r, ev: ev, historical: historical)
                return
            }

            // 自动结算分支：史实自动遵循史实分支；自由演义结合 Choice.aiWeight、双方综合国力比与进攻/避战倾向确定性加权抉择！
            let pickedIndex = automaticChoice(ev, actorNid: actorNid, targetNid: targetNid,
                                                historical: autoFollowHistorical, ctx: &evalCtx)
            let choice = ev.choices[pickedIndex]
            recordLiveDecision(ev, index: pickedIndex, historical: choice.isHistorical, title: choice.title,
                               manual: false, code: choice.effectCode, ctx: &evalCtx)
            applyEffectCode(r, code: choice.effectCode, ev: ev, chosenTitle: choice.title)
            enqueueOrShowPendingModal(r, ev: ev, historical: historical, resolvedChoiceIndex: pickedIndex)
            // A first decision can transfer provinces, create a state or move
            // troops. Never use a pre-decision index for a second event today.
            if evalCtx.liveRules {
                evalCtx = ConditionEvalContext(r: r, curYear: curYear, curMonth: curMonth)
            } else {
                evalCtx.livingNations = nil
            }
            if firedThisTick >= 2 { return }
        }
    }

    // MARK: - v38.6.0 玩家偏史蝴蝶效应容错守卫 + 近现代敌后游击抵抗系统

    /// One read-only ruling for the tracker, the automatic path and a
    /// previously offered card. Only the automatic commit grants a reward.
    private struct Reversal {
        let victor: String
        let defender: String
        let reason: String
    }

    private static func reversal(
        _ r: JS, ev: EventSpec, actorNid: String, targetNid: String?,
        evalCtx: inout ConditionEvalContext, curDay: Int, effect: String? = nil, allowAlternatives: Bool = false
    ) -> Reversal? {
        guard curDay > 30 else { return nil }
        let histEffect = (ev.choices.first(where: \.isHistorical) ?? ev.choices.first)?.effectCode ?? ""
        if evalCtx.checksFront {
            // The Vichy card is spoken by France to Germany. The clause,
            // not speaker order or a word in the headline, identifies the
            // country which would lose its territory.
            let code = effect ?? histEffect
            for clause in code.split(separator: "|") {
                let parts = effectParts(String(clause))
                guard parts.count >= 3 else { continue }
                let taking: Int
                switch parts[0] {
                case "cede", "cede_east", "cede_region": taking = 2
                case "annex", "annex_if_controlled", "puppet_split", "vassal", "create_puppet", "create_puppet_region": taking = 1
                default: continue
                }
                guard let winner = nationId(r, specId: parts[taking]), let victim = nationId(r, specId: parts[3 - taking]),
                      winner != victim, evalCtx.isAlive(winner), evalCtx.isAlive(victim),
                      let reason = reversalReason(r, actorNid: winner, defender: victim, evalCtx: &evalCtx,
                          surrender: parts[0] == "puppet_split" || ev.title.contains("投降") || ev.title.contains("维希"))
                else { continue }
                if allowAlternatives || (evalCtx.checksThirdParty && effect == nil &&
                    evaluateThirdParty(code, ev: ev, ctx: &evalCtx).canRedirectHistorical) {
                    for other in ev.choices where other.effectCode != code {
                        if choiceBlock(other.effectCode, ev: ev, ctx: &evalCtx) == nil,
                           reversal(r, ev: ev, actorNid: actorNid, targetNid: targetNid, evalCtx: &evalCtx,
                                    curDay: curDay, effect: other.effectCode) == nil { return nil }
                    }
                }
                return Reversal(victor: winner, defender: victim, reason: reason)
            }
            return nil
        }
        guard let tNid = targetNid, evalCtx.isAlive(tNid) else { return nil }
        let lowerEff = histEffect.lowercased()
        let isDefeatOrCedeScript = lowerEff.contains("cede") || lowerEff.contains("annex")
            || lowerEff.contains("puppet") || lowerEff.contains("vassal")
            || ev.title.contains("投降") || ev.title.contains("维希") || ev.title.contains("迁都")
            || ev.title.contains("瓜分") || ev.title.contains("流亡") || ev.title.contains("沦陷")
        guard isDefeatOrCedeScript else { return nil }
        let surrender = ev.title.contains("投降") || ev.title.contains("维希")
            || ev.title.contains("迁都") || ev.title.contains("流亡")
        guard let reason = reversalReason(r, actorNid: actorNid, defender: tNid, evalCtx: &evalCtx,
                                          surrender: surrender) else { return nil }
        return Reversal(victor: actorNid, defender: tNid, reason: reason)
    }

    private static func reversalReason(_ r: JS, actorNid: String, defender tNid: String,
                                       evalCtx: inout ConditionEvalContext, surrender: Bool) -> String? {
        let targetRatio = evalCtx.controlRatio(tNid)
        let targetProvs = evalCtx.controlCount(tNid)
        let actorProvs = evalCtx.controlCount(actorNid)
        let capPid = Rebellion.capitalProvince(r, tNid)
        var capSafe = false
        if let capPid, let capProv = evalCtx.ensureProvs()[capPid], capProv.controller.optionalString == tNid {
            let capNbs = capProv.neighbors.asArray.map(\.asString)
            let provMap = evalCtx.ensureProvs()
            let enemyAtGate = capNbs.contains { nb in provMap[nb]?.controller.optionalString == actorNid }
            capSafe = !enemyAtGate
            if evalCtx.rechecksDelays && capSafe {
                let vicinity = Set(capNbs + [capPid])
                // Provinces may still be held while a hostile army is already
                // outside the capital. Count other active belligerents too.
                func hostile(_ id: String) -> Bool {
                    id != tNid && Wars.relation(r, id, tNid)?.status.optionalString == "war"
                }
                var underPressure = capNbs.contains { neighbor in
                    guard let controller = provMap[neighbor]?.controller.optionalString else { return false }
                    return hostile(controller)
                }
                if !underPressure {
                    for relation in r.world.statecraft.relations.asArray where relation.status.optionalString == "war" {
                        let a = relation.a.optionalString, b = relation.b.optionalString
                        guard let enemy = (a == tNid ? b : (b == tNid ? a : nil)) else { continue }
                        if !evalCtx.armyProvinces(nationId: enemy).isDisjoint(with: vicinity) {
                            underPressure = true
                            break
                        }
                    }
                }
                capSafe = !underPressure
            }
        }

        let playerNation = r.regimes.playerNationId.optionalString ?? ""
        let targetIsPlayer = (!playerNation.isEmpty && playerNation == tNid)

        let actorRatio = evalCtx.controlRatio(actorNid)
        let holdsCapital = surrender && capSafe && targetRatio >= 0.68
        let counterattack = targetIsPlayer && targetRatio >= 0.85 && capSafe && (targetProvs > actorProvs || actorRatio < 0.72)
        guard holdsCapital || counterattack || (targetRatio >= 0.92 && actorRatio < 0.55) else { return nil }
        guard evalCtx.rechecksDelays else { return "战局已经逆转，原先的处分不再适用。" }
        let target = "\(Vassals.name(r, tNid))实控\(targetProvs)州，为开局的\(Int((100 * targetRatio).rounded()))%"
        if holdsCapital { return "战局逆转，\(target)，首都仍在己方手中，附近无敌军压境。" }
        let actor = "\(Vassals.name(r, actorNid))实控\(actorProvs)州，为开局的\(Int((100 * actorRatio).rounded()))%"
        let capital = counterattack ? "，首都仍由己方控制" : ""
        return "战局逆转，\(target)\(capital)。\(actor)。"
    }

    /// 校验含强制割地/迁都/投降/瓜分效果的历史事件是否与当前实时地图战局严重背离。
    /// 若目标国实控完整、首都无虞或已主动打破史实反推对手，则淘汰该僵化脚本并触发「逆转史实 · 蝴蝶效应」嘉奖分支，返回 `true` 跳过原脚本。
    @discardableResult
    static func checkButterflyEffectAndSanity(
        _ r: JS,
        ev: EventSpec,
        actorNid: String,
        targetNid: String?,
        evalCtx: inout ConditionEvalContext,
        curDay: Int,
        apply: Bool = true,
        allowAlternatives: Bool = false
    ) -> Bool {
        guard let outcome = reversal(r, ev: ev, actorNid: actorNid, targetNid: targetNid,
            evalCtx: &evalCtx, curDay: curDay, allowAlternatives: allowAlternatives) else { return false }
        let tNid = outcome.defender, reason = outcome.reason
        if !apply || (evalCtx.rechecksDelays && !r.regimes.butterflyEvents[ev.id].isNull) { return true }
        let capPid = Rebellion.capitalProvince(r, tNid)
        r.regimes.obsoleteEvents[ev.id] = JS(curDay)
        if r.regimes.butterflyEvents.isNull { r.regimes.butterflyEvents = .object() }
        let rec = JS.object()
        rec.day = JS(curDay)
        rec.title = JS("逆转史实：\(ev.title)未曾发生")
        rec.target = JS(tNid)
        if evalCtx.rechecksDelays {
            rec.reason = JS(reason)
            noteDivergence(r, id: ev.id, day: curDay, reason: reason)
        }
        r.regimes.butterflyEvents[ev.id] = rec

        // 给予破局方国运、军费与三军士气嘉奖，并写入编年史
        if !r.finance.nations[tNid].isNull {
            r.finance.nations[tNid].gold = JS((r.finance.nations[tNid].gold.optionalNumber ?? 0) + 220.0)
        }
        if !r.upperCombat.nations[tNid].isNull {
            let curD = r.upperCombat.nations[tNid].destiny.optionalNumber ?? 50.0
            r.upperCombat.nations[tNid].destiny = JS(min(100.0, curD + 10.0))
        }
        for a in r.world.armies.asArray where a.fieldString("nationId") == tNid && a.fieldNumber("troops") > 0 {
            a.morale = JS(min(100.0, (a.morale.optionalNumber ?? 70.0) + 12.0))
        }
        let targetName = r.world.nations.asArray.first(where: { $0.fieldString("id") == tNid })?.fieldString("name") ?? tNid
        _ = People.announce(
            r,
            kind: "event",
            text: "蝴蝶效应：\(targetName)稳守疆土打破宿命，「\(ev.title)」未能上演，全军士气大振！",
            reason: evalCtx.rechecksDelays ? reason : "历史分支改写",
            nations: [tNid, outcome.victor],
            province: capPid
        )
        return true
    }

    /// v38.6.0 近现代史实剧本敌后游击抵抗（每 5 日）：
    /// 替代泛滥的杂牌独立起义国，在战时被占领的异国领土上持续消耗占领军补给与小额兵力，还原真实敌后抗战与游击牵制。
    public static func applyOccupiedGuerrillaResistance(_ r: JS, soa: WorldSoA) {
        guard UnitKinds.enabled, !r.regimes.isNull, r.regimes.enabled.isTruthy else { return }
        let day = r.world.day.asInt
        guard day > 0 && day % 5 == 0 else { return }
        guard Rebellion.rebelMode(r) == "historical", HistoricalEra.current(r).isModernEra else { return }

        var occupiedHostile = [String: String]() // provinceId -> legalOwner
        for p in r.world.provinces.asArray {
            let pid = p.fieldString("id")
            let ctrl = p.fieldString("controller")
            guard let legal = p.legalOwner.optionalString, !legal.isEmpty, legal != ctrl else { continue }
            guard let ci = soa.nationIndex[ctrl], let li = soa.nationIndex[legal], soa.isAtWar(ci, li) else { continue }
            occupiedHostile[pid] = legal
        }
        guard !occupiedHostile.isEmpty else { return }
        if r.regimes.guerrillaActivity.isNull { r.regimes.guerrillaActivity = .object() }

        for a in r.world.armies.asArray {
            let troops = a.fieldNumber("troops")
            guard troops > 200, a.fieldString("status") != "destroyed" else { continue }
            let pid = a.fieldString("provinceId")
            guard occupiedHostile[pid] != nil else { continue }
            let nid = a.fieldString("nationId")
            guard let pi = soa.provIndex[pid], Int(soa.provController[pi]) == soa.nationIndex[nid] else { continue }
            // 敌后破袭：降低补给与微量战损，不凭空刷出无关杂牌政权
            a.supplies = JS.num(max(8.0, a.fieldNumber("supplies") - 2.2))
            let wear = max(1, Int((troops * 0.0045).rounded()))
            a.troops = JS(max(120, Int(troops) - wear))
            let prev = r.regimes.guerrillaActivity[pid].safeOptionalInt ?? 0
            r.regimes.guerrillaActivity[pid] = JS(min(100, prev + 1))
        }
    }

    // MARK: - v17.4.0 形势条件求值器与「史实风云推演台」进度查询（#069 / #090 / #079）

    struct ConditionEvalContext {
        let r: JS
        let curYear: Int
        let curMonth: Int
        var livingNations: Set<String>?
        let liveRules: Bool
        let rechecksDelays: Bool
        let completeEvidence: Bool
        let checksFront: Bool
        let checksThirdParty: Bool

        mutating func isAlive(_ id: String) -> Bool {
            if livingNations == nil { livingNations = Vassals.livingNations(r) }
            return livingNations?.contains(id) == true
        }

        private var powerByNation: [String: Double] = [:]
        mutating func power(_ nation: String) -> Double {
            if let value = powerByNation[nation] { return value }
            let value = max(1.0, War26.compositePower(r, nation).total)
            powerByNation[nation] = value
            return value
        }

        func hasOccurred(_ id: String) -> Bool {
            if r.regimes["historyBackground"][id].isTruthy { return true }
            guard !r.regimes.firedEvents[id].isNull else { return false }
            guard rechecksDelays, r.regimes["historyChoices"][id].isNull else { return true }
            func awaiting(_ card: JS) -> Bool { card.id.optionalString == id && !card.resolved.isTruthy }
            return !awaiting(r.regimes.pendingEvent) && !r.regimes.eventQueue.asArray.contains(where: awaiting)
        }

        private var provCounts: [String: Int]? = nil
        private var occupiedCounts: [String: [String: Int]]? = nil

        mutating func occupied(by attacker: String, from victim: String) -> Int {
            if occupiedCounts == nil {
                var counts = [String: [String: Int]]()
                for p in r.world.provinces.asArray {
                    if let owner = p.legalOwner.optionalString, let control = p.controller.optionalString, owner != control {
                        counts[control, default: [:]][owner, default: 0] += 1
                    }
                }
                occupiedCounts = counts
            }
            return occupiedCounts?[attacker]?[victim] ?? 0
        }
        private var provById: [String: JS]? = nil
        private var cityNamesByProv: [String: [String]]? = nil
        private var armyProvsByNation: [String: Set<String>]? = nil
        private var restingProvsByNation = [String: Set<String>]()

        init(r: JS, curYear: Int, curMonth: Int) {
            self.r = r; self.curYear = curYear; self.curMonth = curMonth
            let revision = r.regimes["historyRevision"].safeOptionalInt ?? 0
            liveRules = revision >= 701
            rechecksDelays = revision >= 712
            completeEvidence = revision >= 722
            checksFront = revision >= 732
            checksThirdParty = revision >= ThirdPartyEventPolicy.revision
        }

        mutating func ensureProvs() -> [String: JS] {
            if let cached = provById { return cached }
            var map = [String: JS]()
            var cnt = [String: Int]()
            for p in r.world.provinces.asArray {
                let pid = p.id.asString
                map[pid] = p
                if let ctrl = p.controller.optionalString { cnt[ctrl, default: 0] += 1 }
            }
            provById = map
            provCounts = cnt
            return map
        }

        mutating func controlCount(_ nid: String) -> Int {
            _ = ensureProvs()
            return provCounts?[nid] ?? 0
        }

        mutating func controlRatio(_ nid: String) -> Double {
            let cur = controlCount(nid)
            let initial = (!r.regimes.initialProvCounts.isNull ? r.regimes.initialProvCounts[nid].optionalNumber : nil).map { max(1.0, $0) } ?? max(1.0, Double(max(1, cur)))
            return Double(cur) / initial
        }

        mutating func ensureCityNames() -> [String: [String]] {
            if let cached = cityNamesByProv { return cached }
            var map = [String: [String]]()
            for c in r.world.cities.asArray {
                if let pid = c.provinceId.optionalString, let nm = c.name.optionalString {
                    map[pid, default: []].append(nm)
                }
            }
            cityNamesByProv = map
            return map
        }

        mutating func matchingProvinces(keywords: [String]) -> [JS] {
            let cities = ensureCityNames()
            var out = [JS]()
            for p in r.world.provinces.asArray {
                let pn = p.name.optionalString ?? ""
                let cNames = cities[p.id.asString] ?? []
                if keywords.contains(where: { kw in pn.contains(kw) || cNames.contains(where: { $0.contains(kw) }) }) {
                    out.append(p)
                }
            }
            return out
        }

        mutating func armyProvinces(nationId nid: String) -> Set<String> {
            if armyProvsByNation == nil {
                var map = [String: Set<String>]()
                if checksFront {
                    // Share the strategic rest rule. A force at the gates that
                    // cannot set out again is not evidence of an active siege.
                    let alive = livingNations ?? Vassals.livingNations(r)
                    livingNations = alive
                    var resting = [String: Set<String>]()
                    func add(_ a: JS, province: String?) {
                        guard let an = a.nationId.optionalString, alive.contains(an), let province,
                              a.troops.asNumber > 100, a.status.optionalString != "destroyed",
                              a.status.optionalString != "retreating" else { return }
                        if WarCouncil.restReason(morale: a.morale.asNumber, supplies: a.supplies.asNumber) != nil {
                            resting[an, default: []].insert(province)
                        } else {
                            map[an, default: []].insert(province)
                        }
                    }
                    if Armies.bridge != nil {
                        for spot in Armies.space(r) where !spot.travel.isNull {
                            add(spot.army, province: spot.province?.id.optionalString)
                        }
                    } else {
                        for a in r.world.armies.asArray { add(a, province: a.provinceId.optionalString) }
                    }
                    restingProvsByNation = resting
                } else if rechecksDelays && Armies.bridge != nil {
                    // A unit in transit can retain its previous province ID.
                    // Do not count a ship at sea or a withdrawing force as a siege.
                    for spot in Armies.space(r) where spot.army.troops.asNumber > 100 &&
                        spot.army.status.optionalString != "retreating" && !spot.travel.isNull {
                        if let an = spot.army.nationId.optionalString, let pid = spot.province?.id.optionalString {
                            map[an, default: []].insert(pid)
                        }
                    }
                } else {
                    for a in r.world.armies.asArray where a.status.asString != "destroyed" && a.troops.asNumber > 100 {
                        if let an = a.nationId.optionalString, let pid = a.provinceId.optionalString {
                            map[an, default: []].insert(pid)
                        }
                    }
                }
                armyProvsByNation = map
            }
            return armyProvsByNation?[nid] ?? []
        }

        func restingNear(_ area: Set<String>, nation: String) -> Bool {
            restingProvsByNation[nation]?.isDisjoint(with: area) == false
        }
    }

    private static func evaluateCondition(_ cond: EventCondition, ctx: inout ConditionEvalContext) -> EventConditionProgress {
        let r = ctx.r
        switch cond {
        case let .controlsCity(specId, keywords, minMatches):
            guard let nid = nationId(r, specId: specId) else {
                return EventConditionProgress(label: "控制要城", met: false, detail: "势力未登场", progressRatio: 0.0)
            }
            let targets = ctx.matchingProvinces(keywords: keywords)
            let held = targets.filter { $0.controller.optionalString == nid }.count
            // If a named site is absent on this map, the remaining site
            // cannot silently count as two different strongholds.
            let needed = max(1, ctx.liveRules ? minMatches : min(minMatches, max(1, targets.count)))
            let who = Vassals.name(r, nid)
            let cityLabel = keywords.prefix(3).joined(separator: "/")
            let met = !targets.isEmpty && held >= needed
            let ratio = targets.isEmpty ? 0.0 : min(1.0, Double(held) / Double(needed))
            return EventConditionProgress(
                label: "\(who)控制 \(cityLabel)",
                met: met,
                detail: "\(held)/\(needed) 城",
                progressRatio: ratio
            )

        case let .occupiedRatio(attackerSpec, victimSpec, minRatio):
            guard let atk = nationId(r, specId: attackerSpec), let vic = nationId(r, specId: victimSpec) else {
                return EventConditionProgress(label: "战区占领率", met: false, detail: "双方未齐全", progressRatio: 0.0)
            }
            let initVic = (!r.regimes.initialProvCounts.isNull ? r.regimes.initialProvCounts[vic].optionalNumber : nil).map { max(1.0, $0) } ?? Double(max(1, ctx.controlCount(vic)))
            let curVic = Double(ctx.controlCount(vic))
            let lossRatio = max(0.0, min(1.0, (initVic - curVic) / initVic))
            let held = min(1.0, Double(ctx.occupied(by: atk, from: vic)) / initVic)
            // A third party's gains are not this country's gains. Existing worlds
            // without the new chronology policy retain their recorded rules.
            let occRatio = ctx.liveRules || r.regimes["chronologyVersion"].safeOptionalInt == 1
                ? held : max(lossRatio, held)
            let pct = Int((occRatio * 100).rounded())
            let reqPct = Int((minRatio * 100).rounded())
            let prog = min(1.0, max(0.0, occRatio / max(0.01, minRatio)))
            return EventConditionProgress(
                label: "\(Vassals.name(r, atk))占领\(Vassals.name(r, vic))",
                met: occRatio >= minRatio,
                detail: "\(pct)% / 需\(reqPct)%",
                progressRatio: prog
            )

        case let .armyNearCity(specId, keywords, maxHops):
            guard let nid = nationId(r, specId: specId) else {
                return EventConditionProgress(label: "兵临城下", met: false, detail: "势力未登场", progressRatio: 0.0)
            }
            let targets = ctx.matchingProvinces(keywords: keywords)
            let armyProvs = ctx.armyProvinces(nationId: nid)
            let provMap = ctx.ensureProvs()
            var frontier = Set(targets.map(\.id.asString))
            var visited = frontier
            for _ in 0..<max(0, maxHops) {
                if frontier.isEmpty || !armyProvs.isDisjoint(with: frontier) { break }
                var next = Set<String>()
                for pid in frontier {
                    if let p = provMap[pid] {
                        for nb in p.neighbors.asArray {
                            let nbid = nb.asString
                            if visited.insert(nbid).inserted { next.insert(nbid) }
                        }
                    }
                }
                frontier = next
            }
            let near = !armyProvs.isDisjoint(with: visited)
            let detail: String
            if ctx.checksFront && near { detail = "已有军粮与士气充足的部队抵近" }
            else if ctx.restingNear(visited, nation: nid) { detail = "附近部队军粮或士气不足，尚需休整" }
            else { detail = near ? "已抵近前线" : "距城超 \(maxHops) 跳" }
            let cityLabel = keywords.prefix(2).joined(separator: "/")
            return EventConditionProgress(
                label: "\(Vassals.name(r, nid))逼近\(cityLabel)",
                met: near,
                detail: detail,
                progressRatio: near ? 1.0 : 0.0
            )

        case let .provinceCountAtLeast(specId, minCount):
            guard let nid = nationId(r, specId: specId) else {
                return EventConditionProgress(label: "领土规模", met: false, detail: "0/\(minCount)州", progressRatio: 0.0)
            }
            let cur = ctx.controlCount(nid)
            let prog = min(1.0, Double(cur) / Double(max(1, minCount)))
            return EventConditionProgress(label: "\(Vassals.name(r, nid))拥地 ≥\(minCount)州", met: cur >= minCount, detail: "\(cur)/\(minCount)州", progressRatio: prog)

        case let .provinceCountAtMost(specId, maxCount):
            guard let nid = nationId(r, specId: specId) else {
                return EventConditionProgress(label: "领土萎缩", met: !ctx.rechecksDelays,
                                              detail: ctx.rechecksDelays ? "该势力尚未登场" : "0州",
                                              progressRatio: ctx.rechecksDelays ? 0 : 1)
            }
            let cur = ctx.controlCount(nid)
            let prog = cur <= maxCount ? 1.0 : min(0.95, Double(max(1, maxCount)) / Double(max(1, cur)))
            return EventConditionProgress(label: "\(Vassals.name(r, nid))仅余 ≤\(maxCount)州", met: cur <= maxCount, detail: "\(cur)州", progressRatio: prog)

        case let .atWar(sa, sb):
            guard let na = nationId(r, specId: sa), let nb = nationId(r, specId: sb) else {
                return EventConditionProgress(label: "交战状态", met: false, detail: "未开战", progressRatio: 0.0)
            }
            if ctx.liveRules && (na == nb || !ctx.isAlive(na) || !ctx.isAlive(nb)) {
                return EventConditionProgress(label: "交战状态", met: false, detail: "交战双方已不齐全", progressRatio: 0)
            }
            let war = Wars.relation(r, na, nb)?.status.asString == "war"
            return EventConditionProgress(label: "\(Vassals.name(r, na))与\(Vassals.name(r, nb))交战", met: war, detail: war ? "激战中" : "和平", progressRatio: war ? 1.0 : 0.0)

        case let .atPeace(sa, sb):
            guard let na = nationId(r, specId: sa), let nb = nationId(r, specId: sb) else {
                return EventConditionProgress(label: "和平状态", met: !ctx.liveRules,
                    detail: ctx.liveRules ? "双方未齐全" : "和平", progressRatio: ctx.liveRules ? 0 : 1)
            }
            if ctx.liveRules && (na == nb || !ctx.isAlive(na) || !ctx.isAlive(nb)) {
                return EventConditionProgress(label: "和平状态", met: false, detail: "双方已不齐全", progressRatio: 0)
            }
            let peace = Wars.relation(r, na, nb)?.status.asString != "war"
            return EventConditionProgress(label: "\(Vassals.name(r, na))与\(Vassals.name(r, nb))和平", met: peace, detail: peace ? "和平" : "交战", progressRatio: peace ? 1.0 : 0.0)

        case let .eventFired(eid):
            let fired = ctx.hasOccurred(eid)
            let title = eventById[eid]?.title ?? eid
            return EventConditionProgress(label: "前置：\(title)", met: fired, detail: fired ? "已发生" : "待发生", progressRatio: fired ? 1.0 : 0.0)

        case let .eventNotFired(eid):
            let notFired = !ctx.hasOccurred(eid)
            let title = eventById[eid]?.title ?? eid
            return EventConditionProgress(label: "未发生：\(title)", met: notFired, detail: notFired ? "符合" : "已偏离", progressRatio: notFired ? 1.0 : 0.0)

        case let .participant(specId, name, leader):
            let present = nationId(r, specId: specId).map { nation -> Bool in
                guard ctx.isAlive(nation), let sid = r.people.nations[nation].id.safeOptionalInt, sid > 0 else { return false }
                if leader {
                    guard let ruler = HistoricalTransitions.leader(r, nation) else { return false }
                    return ruler.stateId.safeOptionalInt == sid && ruler.identity.name.optionalString == name
                }
                return r.kin.persons.objectValues.contains {
                    $0.isAlive.isTruthy && $0.stateId.safeOptionalInt == sid && $0.identity.name.optionalString == name
                }
            } ?? false
            return EventConditionProgress(label: name, met: present,
                detail: leader ? (present ? "仍在位" : "已不在位") : (present ? "在世且仍效力本方" : "已不在本方的在世人物中"),
                progressRatio: present ? 1 : 0)
        case let .nationAlive(specId):
            let alive = nationId(r, specId: specId).map { ctx.isAlive($0) } ?? false
            return EventConditionProgress(label: "政权存续", met: alive, detail: alive ? "存活" : "已亡", progressRatio: alive ? 1.0 : 0.0)

        case let .nationDead(specId):
            if ctx.rechecksDelays, nationId(r, specId: specId) == nil {
                return EventConditionProgress(label: "政权倾覆", met: false, detail: "该势力尚未登场", progressRatio: 0)
            }
            let dead = nationId(r, specId: specId).map { !ctx.isAlive($0) } ?? true
            return EventConditionProgress(label: "政权倾覆", met: dead, detail: dead ? "已亡" : "仍存", progressRatio: dead ? 1.0 : 0.0)

        case let .minWarExhaustion(specId, threshold):
            guard let nid = nationId(r, specId: specId) else {
                return EventConditionProgress(label: "国内厌战", met: false, detail: "0%", progressRatio: 0.0)
            }
            let ws = NuclearWarfare.warSupport(r, nationId: nid)
            let exhaust = max(0.0, min(100.0, 100.0 - ws))
            let prog = min(1.0, max(0.0, exhaust / max(1.0, threshold)))
            return EventConditionProgress(label: "\(Vassals.name(r, nid))厌战度", met: exhaust >= threshold, detail: "\(Int(exhaust))% / 需\(Int(threshold))%", progressRatio: prog)

        case let .seasonMonths(months):
            let met = months.contains(ctx.curMonth)
            return EventConditionProgress(label: "严冬时令", met: met, detail: met ? "\(ctx.curMonth)月(吻合)" : "当前\(ctx.curMonth)月", progressRatio: met ? 1.0 : 0.0)

        case let .anyOf(subs):
            var subRes = [EventConditionProgress]()
            var anyMet = false
            var bestRatio = 0.0
            for s in subs {
                let res = evaluateCondition(s, ctx: &ctx)
                subRes.append(res)
                if res.met { anyMet = true }
                bestRatio = max(bestRatio, res.progressRatio ?? (res.met ? 1.0 : 0.0))
            }
            let joined = subRes.map { "\($0.label)(\($0.detail))" }.joined(separator: " 或 ")
            return EventConditionProgress(label: "任一达成", met: anyMet, detail: joined, progressRatio: anyMet ? 1.0 : bestRatio)

        case let .allOf(subs):
            var subRes = [EventConditionProgress]()
            var allMet = !subs.isEmpty
            var sumRatio = 0.0
            for s in subs {
                let res = evaluateCondition(s, ctx: &ctx)
                subRes.append(res)
                if !res.met { allMet = false }
                sumRatio += res.progressRatio ?? (res.met ? 1.0 : 0.0)
            }
            let joined = subRes.map { "\($0.label)(\($0.detail))" }.joined(separator: " 且 ")
            let avgRatio = subs.isEmpty ? 0.0 : (sumRatio / Double(subs.count))
            return EventConditionProgress(label: "全部满足", met: allMet, detail: joined, progressRatio: allMet ? 1.0 : avgRatio)
        }
    }

    /// 供局内「史实风云推演台」查询当前剧本所有待触发/已触发/已淘汰的历史事件及战局条件进度（#090 / v21.0.0 全透明量化进度条与因果链）。
    public static func upcomingEventStatuses(_ r: JS) -> [EventStatusSnapshot] {
        guard UnitKinds.enabled, !r.regimes.isNull,
              let scId = r.regimes.historicalScenarioId.optionalString,
              let list = eventsByScenario[scId] else { return [] }
        let curDay = r.world.day.safeOptionalInt ?? 0
        let curYear = HistoricalEra.displayYear(r)
        let curMonth = currentMonth(r)
        let byId = eventById
        let mode = eventControlMode(r)
        let historical = isHistoricalRoute(r)
        let interactive = mode == "decide" || (r.regimes.playerInteractiveEvents.isTruthy && !historical)
        let followsPrimary = mode == "historical" || (historical && mode != "random")
        var ctx = ConditionEvalContext(r: r, curYear: curYear, curMonth: curMonth)
        var out = [EventStatusSnapshot]()
        out.reserveCapacity(list.count)
        for ev in list {
            if r.regimes["historyBackground"][ev.id].isTruthy { continue }
            let fired = !r.regimes.firedEvents.isNull && !r.regimes.firedEvents[ev.id].isNull
            let obs = !r.regimes.obsoleteEvents.isNull && !r.regimes.obsoleteEvents[ev.id].isNull
            var progs = [EventConditionProgress]()
            // Decisions and reversals describe a specific day. Do not attach
            // today's ruler, front line or power balance to that old record.
            let decision = decisionSnapshot(r, ev)
            let settled = ctx.rechecksDelays && (obs || (fired && decision?.awaiting != true))
            if settled {
                if obs, let reason = decision?.lastBlockReason ?? decision?.reason {
                    progs.append(EventConditionProgress(label: "当时局势", met: false, detail: reason))
                } else if let reason = decision?.triggerReason {
                    progs.append(EventConditionProgress(label: "触发时局势", met: true, detail: reason))
                }
            } else {
                if let req = ev.requiresEvent, !r.regimes["historyBackground"][req].isTruthy {
                    progs.append(evaluateCondition(.eventFired(req), ctx: &ctx))
                }
                if let forb = ev.forbidsEvent {
                    progs.append(evaluateCondition(.eventNotFired(forb), ctx: &ctx))
                }
                for c in ev.conditions {
                    progs.append(evaluateCondition(c, ctx: &ctx))
                }
                if let (wa, wb) = ev.requireAtWar {
                    progs.append(evaluateCondition(.atWar(wa, wb), ctx: &ctx))
                }
                if let (pa, pb) = ev.requireAtPeace {
                    progs.append(evaluateCondition(.atPeace(pa, pb), ctx: &ctx))
                }
                if ctx.rechecksDelays, let power = powerProgress(ev, ctx: &ctx) { progs.append(power) }
                if let maxRatio = ev.maxTargetControlRatio, let tid = ev.targetSpecId, let tn = nationId(r, specId: tid) {
                    let initT = (!r.regimes.initialProvCounts.isNull ? r.regimes.initialProvCounts[tn].optionalNumber : nil).map { max(1.0, $0) } ?? Double(max(1, ctx.controlCount(tn)))
                    let curT = Double(ctx.controlCount(tn))
                    let ratio = ctx.rechecksDelays ? curT / initT : max(0.0, min(1.0, curT / initT))
                    let neededLoss = max(0.01, 1.0 - maxRatio)
                    let curLoss = max(0.0, 1.0 - ratio)
                    let prog = min(1.0, curLoss / neededLoss)
                    progs.append(EventConditionProgress(
                        label: "\(Vassals.name(r, tn))实控率 ≤\(Int((maxRatio * 100).rounded()))%",
                        met: ratio <= maxRatio,
                        detail: "当前 \(Int((ratio * 100).rounded()))%",
                        progressRatio: prog
                    ))
                }
            }
            var prereqIds = [String]()
            var dummyRefs = [String](), dummySpecs = [String]()
            if let req = ev.requiresEvent { prereqIds.append(req) }
            for c in ev.conditions {
                collectConditionRefs(c, firedDeps: &prereqIds, allEventRefs: &dummyRefs, specRefs: &dummySpecs)
            }
            var prereqTitles = [String]()
            var seenPre = Set<String>()
            for pid in prereqIds where seenPre.insert(pid).inserted {
                prereqTitles.append(byId[pid]?.title ?? pid)
            }

            if !ctx.liveRules, !fired, let reason = HistoricalParticipants.reason(r, for: ev) {
                progs.append(EventConditionProgress(label: "当事人", met: false, detail: reason))
            }
            if !settled, let reason = branchBlock(r, ev) {
                progs.append(EventConditionProgress(label: "前次抉择", met: false, detail: reason))
            }
            let optIn = r.regimes["chronologyVersion"].safeOptionalInt == 1
            let currentPolicy = optIn || (r.regimes["historyRevision"].safeOptionalInt ?? 0) >= 624
            let freeChronicle = optIn && !isHistoricalRoute(r) && ev.inferredTriggerKind == .chronicle
            if currentPolicy && !fired && !obs {
                if freeChronicle { continue }
                if !followsCalendar(r, ev, year: curYear, month: curMonth, day: curDay) {
                    progs.append(EventConditionProgress(label: "时间条件", met: false, detail: "尚未到达事件窗口"))
                } else if ctx.liveRules {
                    // The first delay remains part of the record. It does not
                    // veto a later recovery of the city or the alliance.
                    if let expiry = ev.maxYear, curYear > expiry {
                        progs.append(EventConditionProgress(label: "适用期限", met: false, detail: "已过期"))
                    } else if let obsolete = ev.obsoleteIf.lazy.map({ evaluateCondition($0, ctx: &ctx) }).first(where: { $0.met }) {
                        progs.append(EventConditionProgress(label: "局势已变", met: false, detail: obsolete.label))
                    } else if progs.allSatisfy(\.met) {
                        switch liveEligibility(ev, ctx: &ctx, historicalOnly: ctx.rechecksDelays && !interactive && followsPrimary) {
                        case let .blocked(reason, _):
                            progs.append(EventConditionProgress(label: "当前局势", met: false, detail: reason))
                        case let .ready(actor, target):
                            if ctx.rechecksDelays, let outcome = reversal(r, ev: ev, actorNid: actor,
                                    targetNid: target, evalCtx: &ctx, curDay: curDay,
                                    allowAlternatives: interactive || !followsPrimary) {
                                progs.append(EventConditionProgress(label: "局势逆转", met: false, detail: outcome.reason))
                            } else if progs.isEmpty {
                                progs.append(EventConditionProgress(label: "当前局势", met: true, detail: "已到事件窗口"))
                            }
                        }
                    }
                } else if let reason = r.regimes["historyDivergence"][ev.id].reason.optionalString {
                    progs.append(EventConditionProgress(label: "史实偏离", met: false, detail: reason))
                }
            }
            let status: String
            if fired { status = "fired" }
            else if obs { status = "obsolete" }
            else if !progs.isEmpty && progs.allSatisfy(\.met) { status = "ready" }
            else { status = "pending" }

            let overallProg: Double
            if fired || status == "ready" {
                overallProg = 1.0
            } else if obs {
                overallProg = 0.0
            } else if !progs.isEmpty {
                let sum = progs.reduce(0.0) { $0 + ($1.progressRatio ?? ($1.met ? 1.0 : 0.0)) }
                overallProg = max(0.0, min(0.99, sum / Double(progs.count)))
            } else if ev.minDay > 0 {
                overallProg = max(0.0, min(1.0, Double(curDay) / Double(ev.minDay)))
            } else {
                overallProg = 0.0
            }

            out.append(EventStatusSnapshot(
                id: ev.id,
                title: ev.title,
                dateLabel: ev.dateLabel,
                triggerYear: ev.triggerYear,
                status: status,
                conditions: progs,
                triggerKind: ev.inferredTriggerKind.rawValue,
                overallProgress: overallProg,
                prerequisiteTitles: prereqTitles.isEmpty ? nil : prereqTitles,
                decision: decision
            ))
        }
        return out
    }

    /// 供 `ArmyOrders` / `WarCouncil` 战前 60–90 日预布防读取即将爆发战事的战略重心（#079）。
    public static func preWarStagingHints(_ r: JS, nationId nid: String) -> [String] {
        guard UnitKinds.enabled, !r.regimes.isNull,
              let scId = r.regimes.historicalScenarioId.optionalString,
              let specId = r.regimes.historicalSpecIds[nid].optionalString else { return [] }
        let curDay = r.world.day.safeOptionalInt ?? 0
        var hints = [String]()
        switch scId {
        case "china_1931":
            if specId == "roc" {
                if r.regimes.firedEvents["jan28_shanghai_1932"].isNull && curDay <= 180 { hints.append(contentsOf: ["上海", "苏州", "南京"]) }
                if r.regimes.firedEvents["songhu_1937"].isNull && curDay >= 420 { hints.append(contentsOf: ["上海", "北平", "天津", "南京"]) }
            } else if specId == "japan" {
                if r.regimes.firedEvents["mukden_1931"].isNull { hints.append(contentsOf: ["旅大", "平壤", "汉城"]) }
                if r.regimes.firedEvents["jan28_shanghai_1932"].isNull && curDay >= 55 { hints.append(contentsOf: ["旅大", "台北", "上海"]) }
            } else if specId == "northeast" {
                hints.append(contentsOf: ["沈阳", "长春", "锦州", "哈尔滨"])
            }
        case "china_1937":
            if specId == "roc" {
                hints.append(contentsOf: ["北平", "天津", "上海", "南京", "徐州", "武汉", "广州"])
            } else if specId == "cpc" {
                hints.append(contentsOf: ["延安", "太原", "大同"])
            } else if specId == "japan" {
                hints.append(contentsOf: ["旅大", "山海关", "上海", "青岛", "台北", "广州"])
            } else if specId == "shanxi" {
                hints.append(contentsOf: ["太原", "大同", "忻州"])
            } else if specId == "shandong" {
                hints.append(contentsOf: ["济南", "青岛", "烟台"])
            }
        case "ww2_eve_1936":
            if specId == "germany" { hints.append(contentsOf: ["柏林", "柯尼斯堡", "科隆"]) }
            if specId == "poland" { hints.append(contentsOf: ["华沙", "克拉科夫", "波兹南"]) }
            if specId == "france" { hints.append(contentsOf: ["巴黎", "梅斯", "色当", "里尔"]) }
        case "ww2_europe_1939":
            if specId == "germany" && r.regimes.firedEvents["barbarossa_1941"].isNull && curDay >= 420 {
                hints.append(contentsOf: ["华沙", "柯尼斯堡", "布列斯特"])
            } else if specId == "ussr" && r.regimes.firedEvents["barbarossa_1941"].isNull {
                hints.append(contentsOf: ["明斯克", "基辅", "列宁格勒", "莫斯科"])
            }
        case "napoleon_1812":
            if specId == "france" { hints.append(contentsOf: ["华沙", "维尔纽斯", "斯摩棱斯克", "莫斯科"]) }
            if specId == "russia" { hints.append(contentsOf: ["斯摩棱斯克", "莫斯科", "圣彼得堡"]) }
        case "sanguo_208":
            if specId == "sunwu" || specId == "liubei" { hints.append(contentsOf: ["江夏", "襄阳", "建业", "柴桑"]) }
            if specId == "caowei" { hints.append(contentsOf: ["襄阳", "许昌", "南郡"]) }
        default:
            break
        }
        return hints
    }

    /// v18.1.0 解析事件抉择 `effectCode` 为可读的多维属性徽章列表，供事件御卷清晰展示每个分支的进攻/防御/破城/补给/工业/兵源/精神/战和变化。
    public struct EffectBadge: Sendable, Equatable {
        public let text: String
        public let tone: String // "good", "bad", "war", "spirit", "neutral"
        public init(text: String, tone: String) { self.text = text; self.tone = tone }
    }

    /// Archived event choices use buff:nation:days:attack:defense:label.
    /// New scripts and old pending decisions must display and apply the same modifiers.
    static func effectParts(_ clause: String) -> [String] {
        let parts = clause.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        guard parts.first == "buff" else { return clause.split(separator: ":").map(String.init) }
        let result: [String]
        if parts.count == 6 {
            result = ["buff", parts[1], parts[5], parts[3], parts[4], "1", "0", parts[2]]
        } else {
            result = parts
        }
        guard result.count == 8, !result[1].isEmpty, !result[2].isEmpty,
              let duration = Int(result[7]), (1...365000).contains(duration),
              result[3...6].allSatisfy({ Double($0).map { $0.isFinite && abs($0) <= 100000 } == true })
        else { return [] }
        return result
    }

    public static func effectModifierBadges(effectCode: String) -> [EffectBadge] {
        guard !effectCode.isEmpty, effectCode != "ack" else { return [] }
        var out: [EffectBadge] = []
        let clauses = effectCode.split(separator: "|").map(String.init)
        for clause in clauses {
            let p = effectParts(clause)
            guard let op = p.first else { continue }
            switch op {
            case "spirit":
                if p.count >= 3, let sp = NationalSpirits.byId[p[2]] {
                    let dur = (p.count >= 4 ? Int(p[3]) : nil).flatMap { $0 > 0 ? "(\($0)日)" : nil } ?? "(永久)"
                    out.append(EffectBadge(text: "精神【\(sp.name)】\(dur)", tone: sp.isNegative ? "bad" : "spirit"))
                    for tag in sp.modifierTags.prefix(4) {
                        out.append(EffectBadge(text: tag.text, tone: tag.positive ? "good" : "bad"))
                    }
                }
            case "remove_spirit":
                if p.count >= 3, let sp = NationalSpirits.byId[p[2]] {
                    out.append(EffectBadge(text: "解除【\(sp.name)】", tone: sp.isNegative ? "good" : "bad"))
                }
            case "buff":
                if p.count >= 8 {
                    let atk = Int((Double(p[3]) ?? 0).rounded())
                    let def = Int((Double(p[4]) ?? 0).rounded())
                    let spd = Int((((Double(p[5]) ?? 1.0) - 1.0) * 100.0).rounded())
                    let nav = Int((Double(p[6]) ?? 0).rounded())
                    let days = Int(p[7]) ?? 120
                    var segs: [String] = []
                    if atk != 0 { segs.append("攻\(atk > 0 ? "+" : "")\(atk)%") }
                    if def != 0 { segs.append("防\(def > 0 ? "+" : "")\(def)%") }
                    if spd != 0 { segs.append("速\(spd > 0 ? "+" : "")\(spd)%") }
                    if nav != 0 { segs.append("海\(nav > 0 ? "+" : "")\(nav)%") }
                    if !segs.isEmpty {
                        out.append(EffectBadge(text: "\(p[2])(\(days)日) \(segs.joined(separator: "·"))", tone: (atk + def >= 0) ? "good" : "bad"))
                    }
                }
            case "ic":
                if p.count >= 3, let v = Double(p[2]), abs(v) >= 1 {
                    let iv = Int(v.rounded())
                    out.append(EffectBadge(text: "工业产能 \(iv > 0 ? "+" : "")\(iv)", tone: iv > 0 ? "good" : "bad"))
                }
            case "gold":
                if p.count >= 3, let v = Double(p[2]), abs(v) >= 1 {
                    let iv = Int(v.rounded())
                    out.append(EffectBadge(text: "国库 \(iv > 0 ? "+" : "")\(iv)", tone: iv > 0 ? "good" : "bad"))
                }
            case "gold_months":
                if p.count >= 3, let v = Double(p[2]), abs(v) >= 0.1 {
                    out.append(EffectBadge(text: String(format: "岁入 %@%.1f月", v > 0 ? "+" : "", v), tone: v > 0 ? "good" : "bad"))
                }
            case "manpower":
                if p.count >= 3, let v = Double(p[2]), abs(v) >= 1 {
                    let iv = Int(v.rounded())
                    out.append(EffectBadge(text: "兵源人口 \(iv > 0 ? "+" : "")\(iv)%", tone: iv > 0 ? "good" : "bad"))
                }
            case "morale":
                if p.count >= 3, let v = Double(p[2]), abs(v) >= 1 {
                    let iv = Int(v.rounded())
                    out.append(EffectBadge(text: "全军士气 \(iv > 0 ? "+" : "")\(iv)", tone: iv > 0 ? "good" : "bad"))
                }
            case "stability":
                if p.count >= 3, let v = Double(p[2]), abs(v) >= 1 {
                    let iv = Int(v.rounded())
                    out.append(EffectBadge(text: "国运安定 \(iv > 0 ? "+" : "")\(iv)", tone: iv > 0 ? "good" : "bad"))
                }
            case "war_support":
                if p.count >= 3, let v = Double(p[2]), abs(v) >= 1 {
                    let iv = Int(v.rounded())
                    out.append(EffectBadge(text: "战争意志 \(iv > 0 ? "+" : "")\(iv)", tone: iv > 0 ? "good" : "bad"))
                }
            case "fortify":
                if p.count >= 3, let lvl = Int(p[2]) {
                    out.append(EffectBadge(text: "边防筑垒 \(lvl)级", tone: "good"))
                }
            case "fortify_line":
                if p.count >= 5, let lvl = Int(p[4]) {
                    out.append(EffectBadge(text: "定向要塞防线 \(lvl)级", tone: "good"))
                }
            case "naval_stage":
                if p.count >= 4, let ships = Int(p[3]) {
                    let fname = (p.count >= 5 && !p[4].isEmpty) ? p[4] : "特遣舰队"
                    out.append(EffectBadge(text: "\(fname)备战\(p[2])(\(ships)舰)", tone: "spirit"))
                }
            case "amphibious_assault":
                if p.count >= 5, let tr = Int(p[4]) {
                    out.append(EffectBadge(text: "海军护航登陆\(p[3])(\(tr / 1000)k)", tone: "war"))
                }
            case "tech":
                if p.count >= 4, let pts = Int(p[3]) {
                    let bName: String = {
                        switch p[2] {
                        case "military": return "军备"
                        case "economy": return "农商"
                        case "naval": return "海事"
                        default: return "治政"
                        }
                    }()
                    out.append(EffectBadge(text: "\(bName)科研 +\(pts)", tone: "good"))
                }
            case "deploy_army":
                if p.count >= 4, let tr = Int(p[3]) {
                    let nm = p.count >= 6 && !p[5].isEmpty ? p[5] : "精锐兵团"
                    out.append(EffectBadge(text: "部署\(nm)(\(tr / 1000)k)", tone: "spirit"))
                }
            case "assault_city":
                if p.count >= 5, let tr = Int(p[4]) {
                    out.append(EffectBadge(text: "强袭\(p[3])(\(tr / 1000)k)", tone: "war"))
                }
            case "war":
                out.append(EffectBadge(text: "全面宣战", tone: "war"))
            case "ally":
                out.append(EffectBadge(text: "缔结同盟", tone: "good"))
            case "united_front":
                let fname = p.count >= 3 && !p[2].isEmpty ? p[2] : "统一战线"
                out.append(EffectBadge(text: "结成【\(fname)】", tone: "good"))
            case "peace":
                out.append(EffectBadge(text: "停战议和", tone: "neutral"))
            case "create_puppet", "create_puppet_region":
                if p.count >= 5 {
                    out.append(EffectBadge(text: op == "create_puppet_region" ? "整区建立【\(p[4])】" : "建立傀儡【\(p[4])】", tone: "war"))
                }
            case "cede_region":
                if p.count >= 5 {
                    out.append(EffectBadge(text: "割让\(p[3])(\(p[4])州)", tone: "war"))
                }
            case "mobilize_front":
                if p.count >= 3 {
                    let targetName = p[2].split(separator: "/").first.map(String.init) ?? p[2]
                    let cnt = p.count >= 4 ? (Int(p[3]) ?? 2) : 2
                    out.append(EffectBadge(text: "实兵驰援\(targetName)(\(cnt)军)", tone: "good"))
                }
            default:
                break
            }
            if out.count >= 10 { break }
        }
        return out
    }

    private static func enqueueOrShowPendingModal(_ r: JS, ev: EventSpec, historical: Bool, resolvedChoiceIndex: Int? = nil) {
        let obj = buildPendingModalObject(r, ev: ev, historical: historical, resolvedChoiceIndex: resolvedChoiceIndex)
        if r.regimes.pendingEvent.isNull || r.regimes.pendingEvent.resolved.isTruthy {
            r.regimes.pendingEvent = obj
        } else {
            if r.regimes.eventQueue.isNull || !r.regimes.eventQueue.isArray {
                r.regimes.eventQueue = .array()
            }
            r.regimes.eventQueue.push(obj)
        }
    }

    private static func nationSummaryStats(_ r: JS, nid: String) -> (troops: Int, ic: Int, provinces: Int) {
        var troops = 0
        for a in r.world.armies.asArray where a.nationId.optionalString == nid && a.status.asString != "destroyed" {
            troops += max(0, a.troops.asInt)
        }
        let provs = r.world.provinces.asArray.reduce(0) { $0 + ($1.controller.optionalString == nid ? 1 : 0) }
        let icVal = Int(NuclearWarfare.ic(r, nationId: nid).rounded())
        return (troops, icVal, provs)
    }

    private static func buildPendingModalObject(_ r: JS, ev: EventSpec, historical: Bool, resolvedChoiceIndex: Int? = nil) -> JS {
        let obj = JS.object()
        obj.id = JS(ev.id)
        obj.title = JS(ev.title)
        obj.headline = JS(ev.headline)
        obj.dateLabel = JS(ev.dateLabel)
        obj.body = JS(ev.body)
        obj.effectSummary = JS(ev.effectSummary)
        obj.illustration = JS(ev.illustration)
        obj.isHistoricalRoute = JS(historical)
        obj.firedDay = JS(r.world.day.safeOptionalInt ?? 0)
        if let evidence = r.regimes["historyTriggers"][ev.id].optionalString {
            obj["triggerReason"] = JS(evidence)
            if let restored = r.regimes["historyDivergence"][ev.id]["recoveryReason"].optionalString {
                obj["recoveryReason"] = JS(restored)
            }
        }
        // v12.0.0/v14.0.0：写入涉事国家双边信息、国色、实时军力/IC/疆域对比与事发州索引
        let nationsArr = r.world.nations.asArray
        let provsArr = r.world.provinces.asArray
        let actorNid = nationId(r, specId: ev.actorSpecId)
        let targetNid = ev.targetSpecId.flatMap { nationId(r, specId: $0) }
        if (r.regimes["historyRevision"].safeOptionalInt ?? 0) >= 712, resolvedChoiceIndex == nil {
            if let actorNid { obj["offeredActor"] = JS(actorNid) }
            if let targetNid { obj["offeredTarget"] = JS(targetNid) }
        }
        if let actorNid, let an = nationsArr.first(where: { $0.id.optionalString == actorNid }) {
            obj.actorName = JS(an.name.optionalString ?? Vassals.name(r, actorNid))
            obj.actorColor = JS(an.color.optionalString ?? "#B84A39")
            let st = nationSummaryStats(r, nid: actorNid)
            obj.actorTroops = JS(st.troops); obj.actorIC = JS(st.ic); obj.actorProvinces = JS(st.provinces)
        }
        if let targetNid, let tn = nationsArr.first(where: { $0.id.optionalString == targetNid }) {
            obj.targetName = JS(tn.name.optionalString ?? Vassals.name(r, targetNid))
            obj.targetColor = JS(tn.color.optionalString ?? "#4A6B8A")
            let st = nationSummaryStats(r, nid: targetNid)
            obj.targetTroops = JS(st.troops); obj.targetIC = JS(st.ic); obj.targetProvinces = JS(st.provinces)
        }
        let focusNid = targetNid ?? actorNid
        if let focusNid, let capPid = Rebellion.capitalProvince(r, focusNid),
           let pIdx = provsArr.firstIndex(where: { $0.id.optionalString == capPid }) {
            obj.focusProvince = JS(pIdx)
        }
        if let idx = resolvedChoiceIndex {
            obj.resolved = JS(true)
            let c = ev.choices[idx]
            obj.appliedEffectCode = JS(c.effectCode)
            obj.chosenTitle = JS(c.title)
            let cObj = JS.object()
            cObj.title = JS(c.title)
            cObj.subtitle = JS(c.subtitle)
            cObj.isHistorical = JS(c.isHistorical)
            cObj.effectCode = JS("ack")
            obj.choices = .array([cObj])
        } else {
            obj.resolved = JS(false)
            obj.choices = .array(ev.choices.map { c in
                let cObj = JS.object()
                cObj.title = JS(c.title)
                cObj.subtitle = JS(c.subtitle)
                cObj.isHistorical = JS(c.isHistorical)
                cObj.effectCode = JS(c.effectCode)
                return cObj
            })
        }
        return obj
    }

    private static func storePendingModal(_ r: JS, ev: EventSpec, historical: Bool, resolvedChoiceIndex: Int? = nil) {
        r.regimes.pendingEvent = buildPendingModalObject(r, ev: ev, historical: historical, resolvedChoiceIndex: resolvedChoiceIndex)
    }

    public static func pendingModal(_ r: JS) -> PendingModal? {
        guard !r.regimes.isNull, !r.regimes.pendingEvent.isNull else { return nil }
        let e = r.regimes.pendingEvent
        guard let id = e.id.optionalString, !id.isEmpty else { return nil }
        let choices: [Choice] = e.choices.isArray ? e.choices.asArray.map { c in
            Choice(
                title: c.title.optionalString ?? "知悉",
                subtitle: c.subtitle.optionalString ?? "",
                isHistorical: c.isHistorical.isTruthy,
                effectCode: c.effectCode.optionalString ?? "ack"
            )
        } : []
        var m = PendingModal(
            id: id,
            title: e.title.optionalString ?? "历史事件",
            headline: e.headline.optionalString ?? "",
            dateLabel: e.dateLabel.optionalString ?? "",
            body: e.body.optionalString ?? "",
            effectSummary: e.effectSummary.optionalString ?? "",
            illustration: e.illustration.optionalString ?? "",
            isHistoricalRoute: e.isHistoricalRoute.isTruthy,
            choices: choices
        )
        m.actorName = e.actorName.optionalString
        m.actorColor = e.actorColor.optionalString
        m.targetName = e.targetName.optionalString
        m.targetColor = e.targetColor.optionalString
        m.focusProvince = e.focusProvince.safeOptionalInt
        m.resolved = e.resolved.isTruthy
        m.appliedEffectCode = e.appliedEffectCode.optionalString
        m.actorTroops = e.actorTroops.safeOptionalInt
        m.actorIC = e.actorIC.safeOptionalInt
        m.actorProvinces = e.actorProvinces.safeOptionalInt
        m.targetTroops = e.targetTroops.safeOptionalInt
        m.targetIC = e.targetIC.safeOptionalInt
        m.targetProvinces = e.targetProvinces.safeOptionalInt
        m.chosenTitle = e.chosenTitle.optionalString
        m.triggerReason = e["triggerReason"].optionalString
        m.recoveryReason = e["recoveryReason"].optionalString
        return m
    }

    @discardableResult
    public static func resolveChoice(_ r: JS, eventId: String, choiceIndex: Int) -> (ok: Bool, reason: String) {
        resolveChoice(r, eventId: eventId, choiceIndex: choiceIndex, manual: true)
    }

    /// On 27 October the naval report and the talks are separate decisions.
    /// Only the outer caller advances the day’s remaining events. A duplicate or
    /// withdrawn queue entry after the report must not postpone the talks.
    private static func advanceAfterChoice(_ r: JS, accepted: String?) {
        let report = "v39_cb_black_saturday_arkhipov"
        let revision = r.regimes["historyRevision"].safeOptionalInt ?? 0
        let crisis = revision >= 624 && r.regimes.historicalScenarioId.optionalString == "cuban_1962"
        let undecided = crisis && revision >= 722 && r.regimes["historyChoices"][report].isNull
        presentNextCard(r)
        guard crisis, r.regimes.pendingEvent.isNull,
              r.regimes.firedEvents["cb1962_black_saturday_deal"].isNull,
              accepted == report || (undecided && !r.regimes["historyChoices"][report].isNull) else { return }
        tickDay(r)
    }

    private static func recordLiveDecision(_ event: EventSpec, index: Int, historical: Bool, title: String,
                                           manual: Bool, code: String, ctx: inout ConditionEvalContext) {
        var participants = [String]()
        var note: String?
        if ctx.checksThirdParty {
            participants = evaluateThirdParty(code, ev: event, ctx: &ctx).participants
            if !historical, let primary = event.choices.first(where: \.isHistorical),
               let reason = choiceBlock(primary.effectCode, ev: event, ctx: &ctx) {
                note = ThirdPartyEventPolicy.redirectionNote(originalTitle: primary.title, reason: reason)
            }
        }
        recordDecision(ctx.r, id: event.id, index: index, historical: historical, title: title, manual: manual,
                       participants: participants, diversionNote: note)
    }

    private static func resolveChoice(_ r: JS, eventId: String, choiceIndex: Int, manual: Bool, advanceQueue: Bool = true) -> (ok: Bool, reason: String) {
        guard !r.regimes.isNull, !r.regimes.pendingEvent.isNull else { return (true, "已批阅") }
        let cur = r.regimes.pendingEvent
        // v17.1.0：绝不因跨帧/重连重复点击而向玩家报错「事件已过期」；仅当 eventId 与当前挂起事件一致（或空串）时批阅，否则幂等同步
        let curId = cur.id.optionalString ?? ""
        if !eventId.isEmpty && curId != eventId {
            return (true, "事件状态已同步")
        }
        let alreadyResolved = cur.resolved.isTruthy
        let choicesArr = cur.choices.isArray ? cur.choices.asArray : []
        let safeIdx = max(0, min(max(0, choicesArr.count - 1), choiceIndex))
        let code = choicesArr.isEmpty ? "ack" : (choicesArr[safeIdx].effectCode.optionalString ?? "ack")
        let title = choicesArr.isEmpty ? "知悉" : (choicesArr[safeIdx].title.optionalString ?? "知悉")
        r.regimes.pendingEvent = .null
        if let reason = withdrawIfStale(r, card: cur, chosenEffect: code) {
            if advanceQueue { advanceAfterChoice(r, accepted: nil) }
            return (true, reason)
        }
        if !alreadyResolved, choicesArr.indices.contains(safeIdx) {
            let historical = choicesArr[safeIdx].isHistorical.isTruthy
            if let event = eventById[curId], (r.regimes["historyRevision"].safeOptionalInt ?? 0) >= ThirdPartyEventPolicy.revision {
                var ctx = ConditionEvalContext(r: r, curYear: HistoricalEra.displayYear(r), curMonth: currentMonth(r))
                recordLiveDecision(event, index: safeIdx, historical: historical, title: title, manual: manual, code: code, ctx: &ctx)
            } else {
                recordDecision(r, id: curId, index: safeIdx, historical: historical, title: title, manual: manual)
            }
        }
        // The normal automatic path records even a peaceful acknowledgement
        // in the chronicle. Keep that entry on a switch, but never on a reread.
        let automaticAcknowledgement = !manual && code == "ack" && choicesArr.indices.contains(safeIdx)
            && !cur["triggerReason"].isNull && (r.regimes["historyRevision"].safeOptionalInt ?? 0) >= 722
        if !alreadyResolved && (code != "ack" || automaticAcknowledgement) {
            if let ev = eventById[curId] {
                applyEffectCode(r, code: code, ev: ev, chosenTitle: title)
            } else if code != "ack" {
                // 允许测试或自定义动态事件执行真实 effectCode
                let fallbackEv = EventSpec(
                    id: curId, scenarioIds: [], triggerYear: 0, triggerMonth: 1, minDay: 0,
                    title: cur.title.optionalString ?? "历史事件",
                    headline: cur.headline.optionalString ?? "",
                    dateLabel: cur.dateLabel.optionalString ?? "",
                    body: cur.body.optionalString ?? "",
                    effectSummary: cur.effectSummary.optionalString ?? "",
                    illustration: cur.illustration.optionalString ?? "event_fall_weiss_1939",
                    actorSpecId: "", targetSpecId: nil, choices: []
                )
                applyEffectCode(r, code: code, ev: fallbackEv, chosenTitle: title)
            }
        }
        if advanceQueue { advanceAfterChoice(r, accepted: alreadyResolved ? nil : curId) }
        return (true, "已批阅历史事件")
    }

    // MARK: - 真实引擎级效果执行器（吞并、割地、瓜分、附庸、锁盟、宣战、闪电战 Buff、核试）

    private static func applyEffectCode(_ r: JS, code: String, ev: EventSpec, chosenTitle: String) {
        let compatibleCode = HistoricalDiplomacy.compatibleEffect(r, event: ev.id, code: code)
        var evaluation: ThirdPartyEventPolicy.ChoiceEvaluation?
        if (r.regimes["historyRevision"].safeOptionalInt ?? 0) >= ThirdPartyEventPolicy.revision {
            var ctx = ConditionEvalContext(r: r, curYear: HistoricalEra.displayYear(r), curMonth: currentMonth(r))
            evaluation = evaluateThirdParty(compatibleCode, ev: ev, ctx: &ctx)
            guard evaluation?.blockedReason == nil else { return }
        }
        let clauses = (evaluation?.filteredEffectCode ?? compatibleCode).split(separator: "|").map(String.init)
        // A continuous war after refusing Tanggu has no second opening army.
        // Sample the relation before the event can change it.
        let ongoingNorthChinaWar: Bool = {
            guard ev.id == "marco_polo_1937", r.regimes.historicalScenarioId.optionalString == "china_1931",
                  (r.regimes["historyRevision"].safeOptionalInt ?? 0) >= 624,
                  ["tanggu_truce_1933", "v181_tanggu_truce_1933"].contains(where: {
                      r.regimes["historyChoices"][$0]["index"].safeOptionalInt == 1
                  }),
                  let japan = nationId(r, specId: "japan"), let roc = nationId(r, specId: "roc") else { return false }
            return Wars.relation(r, japan, roc)?.status.asString == "war"
        }()
        var involvedNations = evaluation?.participantNationIds ?? []
        if involvedNations.isEmpty {
            if let actor = nationId(r, specId: ev.actorSpecId) { involvedNations.append(actor) }
            if let target = ev.targetSpecId.flatMap({ nationId(r, specId: $0) }), !involvedNations.contains(target) {
                involvedNations.append(target)
            }
        }

        for clause in clauses {
            let parts = effectParts(clause)
            guard let op = parts.first else { continue }
            if ongoingNorthChinaWar && (op == "deploy_army" || op == "assault_city") { continue }
            switch op {
            case "annex":
                if parts.count >= 3,
                   let winner = nationId(r, specId: parts[1]),
                   let victim = nationId(r, specId: parts[2]),
                   winner != victim, Vassals.alive(r, winner), Vassals.alive(r, victim) {
                    // v14.0.0 公平国力守护：若吞并方综合国力远不如目标国（< 0.75×），降级为正面宣战，杜绝弱国凭脚本一键蒸发强国！
                    let wp = max(1.0, War26.compositePower(r, winner).total)
                    let vp = max(1.0, War26.compositePower(r, victim).total)
                    if wp / vp >= 0.75 {
                        annexNation(r, winner: winner, victim: victim)
                    } else {
                        forceHistoricalWar(r, attacker: winner, defender: victim, callAllies: false, reason: ev.title)
                    }
                }
            case "cede", "cede_east":
                if parts.count >= 4,
                   let from = nationId(r, specId: parts[1]),
                   let to = nationId(r, specId: parts[2]),
                   let pct = Int(parts[3]),
                   from != to, Vassals.alive(r, from), Vassals.alive(r, to) {
                    // v14.0.0 公平割地守护：若双方交战且割地方正在大优（兵力 ≥ 对方 1.5× 且本土未丢超 10%），绝不无视战局强行割地！
                    if !wouldRefuseCession(r, from: from, to: to) {
                        cedeProvinces(r, from: from, to: to, percent: pct, preferEast: op == "cede_east")
                    }
                }
            case "puppet_split":
                // v14.0.0 维希停战式分区傀儡：puppet_split:victorSpec:victimSpec:cedePct
                if parts.count >= 4,
                   let victor = nationId(r, specId: parts[1]),
                   let victim = nationId(r, specId: parts[2]),
                   let pct = Int(parts[3]),
                   victor != victim, Vassals.alive(r, victor), Vassals.alive(r, victim) {
                    cedeProvinces(r, from: victim, to: victor, percent: max(15, min(65, pct)), preferEast: false)
                    forceHistoricalPeace(r, a: victor, b: victim)
                    makeHistoricalVassal(r, overlord: victor, vassal: victim, tributeRate: 0.22)
                }
            case "vassal":
                if parts.count >= 3,
                   let lord = nationId(r, specId: parts[1]),
                   let vas = nationId(r, specId: parts[2]),
                   lord != vas, Vassals.alive(r, lord), Vassals.alive(r, vas) {
                    makeHistoricalVassal(r, overlord: lord, vassal: vas, tributeRate: 0.18)
                }
            case "war":
                if parts.count >= 3,
                   let atk = nationId(r, specId: parts[1]),
                   let def = nationId(r, specId: parts[2]),
                   atk != def, Vassals.alive(r, atk), Vassals.alive(r, def) {
                    let callAllies = parts.count >= 4 && parts[3] == "1"
                    let border = ev.id == HistoricalBorder661.event && !callAllies
                        && Wars.relation(r, atk, def)?.status.optionalString != "war"
                    let expectedID = border ? r.nativeWars.nextId.safeOptionalInt : nil
                    forceHistoricalWar(r, attacker: atk, defender: def, callAllies: callAllies, reason: ev.title)
                    if let expectedID { HistoricalBorder661.record(r, expectedID: expectedID) }
                }
            case "peace":
                if parts.count >= 3,
                   let a = nationId(r, specId: parts[1]),
                   let b = nationId(r, specId: parts[2]) {
                    forceHistoricalPeace(r, a: a, b: b)
                }
            case "pact":
                if parts.count >= 4,
                   let a = nationId(r, specId: parts[1]),
                   let b = nationId(r, specId: parts[2]),
                   let yrs = Int(parts[3]) {
                    DiplomacyDeep.upsertTreaty(r, a: a, b: b, kind: "pact", years: yrs)
                }
            case "ally":
                if parts.count >= 3,
                   let a = nationId(r, specId: parts[1]),
                   let b = nationId(r, specId: parts[2]),
                   a != b, Vassals.alive(r, a), Vassals.alive(r, b) {
                    joinOrCreateHistoricalAlliance(r, leader: a, joiner: b, locked: isHistoricalRoute(r))
                }
            case "united_front":
                // united_front:<id>:<name>:<leaderSpec>:<aggressorSpec>:<member1,member2,...>
                if parts.count >= 6,
                   let leader = nationId(r, specId: parts[3]),
                   let agg = nationId(r, specId: parts[4]) {
                    let members = parts[5].split(separator: ",").compactMap { nationId(r, specId: String($0)) }
                    // Only new 1931 mobilization orders request coordination. A pending
                    // six-field legacy order keeps its original settlement semantics.
                    let coordinate = parts.count > 6 && parts[6] == "coordinate" && parts[1] == "uf_china_1931"
                    if coordinate {
                        guard chinaTalksAgreed(r), let cpc = nationId(r, specId: "cpc"),
                              Wars.relation(r, leader, cpc)?.status.asString != "war" else { continue }
                    }
                    _ = UnitedFront.form(r, id: parts[1], name: parts[2], leaderId: leader, aggressorId: agg,
                                         memberIds: members, silent: coordinate, coordinateOnly: coordinate)
                }
            case "buff":
                // buff:specId:label:atk:def:spd:nav:days
                if parts.count >= 8, let nid = nationId(r, specId: parts[1]) {
                    MilitaryDoctrines.grantCampaignBuff(
                        r,
                        nationId: nid,
                        label: parts[2],
                        attackPct: Double(parts[3]) ?? 0,
                        defensePct: Double(parts[4]) ?? 0,
                        speedMult: Double(parts[5]) ?? 1.0,
                        navalPct: Double(parts[6]) ?? 0,
                        durationDays: Int(parts[7]) ?? 120
                    )
                }
            case "ic":
                // v14.0.0：改用 NuclearWarfare.addEventIC 写入永久 eventICBonus，绝不再被月度平滑侵蚀归零！
                if parts.count >= 3, let nid = nationId(r, specId: parts[1]), let delta = Double(parts[2]) {
                    NuclearWarfare.addEventIC(r, nationId: nid, delta: delta)
                }
            case "tension":
                if parts.count >= 2, let delta = Double(parts[1]) {
                    NuclearWarfare.ensureInitialized(r)
                    if !r.regimes.hoi4.isNull {
                        let cur = r.regimes.hoi4.worldTension.optionalNumber ?? 0
                        r.regimes.hoi4.worldTension = JS(min(100.0, max(0.0, cur + delta)))
                    }
                }
            case "nuke":
                if parts.count >= 3, let nid = nationId(r, specId: parts[1]), let cnt = Int(parts[2]) {
                    NuclearWarfare.ensureInitialized(r)
                    if !r.regimes.hoi4.isNull && !r.regimes.hoi4.nations[nid].isNull {
                        let cur = r.regimes.hoi4.nations[nid].nukes.asInt
                        r.regimes.hoi4.nations[nid].nukes = JS(cur + max(1, cnt))
                    }
                }
            case "gold":
                if parts.count >= 3, let nid = nationId(r, specId: parts[1]), let delta = Double(parts[2]) {
                    if !r.finance.isNull && !r.finance.nations.isNull && !r.finance.nations[nid].isNull {
                        let cur = r.finance.nations[nid].gold.optionalNumber ?? 0
                        r.finance.nations[nid].gold = JS(max(0.0, cur + delta))
                    }
                }
            case "gold_months":
                // v14.0.0 按月财政收入动态比例收支（支持正负数，公平适配大中小国与古今经济体量！）
                if parts.count >= 3, let nid = nationId(r, specId: parts[1]), let months = Double(parts[2]) {
                    if !r.finance.isNull && !r.finance.nations.isNull && !r.finance.nations[nid].isNull {
                        let gpm = max(45.0, abs(r.finance.nations[nid].goldPerMonth.optionalNumber ?? 60.0))
                        let cur = r.finance.nations[nid].gold.optionalNumber ?? 0
                        r.finance.nations[nid].gold = JS(max(0.0, cur + gpm * months))
                    }
                }
            case "lend_lease":
                // v14.0.0 真实有代价的租借物资：lend_lease:donorSpec:recipSpec:icDelta:goldMonths
                if parts.count >= 5,
                   let donor = nationId(r, specId: parts[1]),
                   let recip = nationId(r, specId: parts[2]),
                   let icD = Double(parts[3]),
                   let gm = Double(parts[4]),
                   Vassals.alive(r, donor), Vassals.alive(r, recip) {
                    if !r.finance.isNull && !r.finance.nations[donor].isNull {
                        let dgpm = max(45.0, abs(r.finance.nations[donor].goldPerMonth.optionalNumber ?? 60.0))
                        let dcur = r.finance.nations[donor].gold.optionalNumber ?? 0
                        r.finance.nations[donor].gold = JS(max(0.0, dcur - dgpm * max(0.5, gm * 0.6)))
                    }
                    if !r.finance.isNull && !r.finance.nations[recip].isNull {
                        let rgpm = max(55.0, abs(r.finance.nations[recip].goldPerMonth.optionalNumber ?? 70.0))
                        let rcur = r.finance.nations[recip].gold.optionalNumber ?? 0
                        r.finance.nations[recip].gold = JS(max(0.0, rcur + rgpm * gm))
                    }
                    NuclearWarfare.addEventIC(r, nationId: recip, delta: icD)
                }
            case "spawn_army":
                // v14.0.0 紧急成军/叛军起兵：spawn_army:specId:troops:label
                if parts.count >= 4, let nid = nationId(r, specId: parts[1]), let tr = Int(parts[2]), Vassals.alive(r, nid) {
                    spawnHistoricalArmy(r, nationId: nid, troops: max(1200, min(60000, tr)), customName: parts[3])
                }
            case "stability":
                if parts.count >= 3, let nid = nationId(r, specId: parts[1]), let delta = Double(parts[2]) {
                    if !r.destiny.isNull && !r.destiny.nations[nid].isNull {
                        let cur = r.destiny.nations[nid].destiny.optionalNumber ?? 50.0
                        r.destiny.nations[nid].destiny = JS(max(5.0, min(100.0, cur + delta)))
                    }
                }
            case "war_support":
                if parts.count >= 3, let nid = nationId(r, specId: parts[1]), let delta = Double(parts[2]) {
                    NuclearWarfare.adjustWarSupport(r, nationId: nid, delta: delta)
                }
            case "morale":
                if parts.count >= 3, let nid = nationId(r, specId: parts[1]), let delta = Double(parts[2]) {
                    for army in r.world.armies.asArray where army.nationId.optionalString == nid && army.troops.asNumber > 0 {
                        let cur = army.morale.optionalNumber ?? 65
                        army.morale = JS(max(15.0, min(100.0, cur + delta)))
                    }
                }
            case "law":
                if parts.count >= 3, let nid = nationId(r, specId: parts[1]) {
                    if let reform = Regimes.reforms.first(where: { $0.id == parts[2] }) {
                        Regimes.setReform(r, nid, reform, on: true)
                    }
                    // v14.0.0 修复：同步切换 NuclearWarfare 真实动员法案，杜绝法令与经济动员脱节！
                    NuclearWarfare.syncMobilizationFromReform(r, nationId: nid, reformId: parts[2])
                }
            case "create_puppet", "create_puppet_region":
                // v17.1.0 / v38.4.3 因果与整区建国算子：在地图上真实划地成立傀儡政权（如伪满洲国整片东北、斯洛伐克、维希法国、克罗地亚独立国等）
                // 语法：create_puppet:overlordSpec:sourceSpec:newSpec:name:hexColor:capitalHint:pct:rulerName:rulerTitle
                // 或：  create_puppet_region:overlordSpec:sourceSpec:newSpec:name:hexColor:capitalHint:regionTag:rulerName:rulerTitle
                if parts.count >= 8,
                   let overlord = nationId(r, specId: parts[1]),
                   let source = nationId(r, specId: parts[2]),
                   Vassals.alive(r, overlord) {
                    let newSpec = parts[3]
                    let puppetName = parts[4]
                    let hexColor = parts[5]
                    let capHint = parts[6]
                    let isRegionOp = (op == "create_puppet_region")
                    let pct = isRegionOp ? 100 : max(15, min(100, Int(parts[7]) ?? 55))
                    let regionTag = isRegionOp ? parts[7] : (newSpec == "manchukuo" ? "manchuria" : "")
                    let rulerName = parts.count >= 9 ? parts[8] : ""
                    let rulerTitle = parts.count >= 10 ? parts[9] : "执政"
                    if let createdId = createHistoricalPuppetState(
                        r,
                        overlord: overlord,
                        source: source,
                        newSpecId: newSpec,
                        name: puppetName,
                        color: hexColor,
                        capitalHint: capHint,
                        percent: pct,
                        regionTag: regionTag,
                        rulerName: rulerName,
                        rulerTitle: rulerTitle,
                        reason: ev.title
                    ) {
                        if !involvedNations.contains(createdId) { involvedNations.append(createdId) }
                    }
                }
            case "cede_region":
                // v17.1.0 精确区域割让：cede_region:fromSpec:toSpec:cityHint:count
                if parts.count >= 5,
                   let from = nationId(r, specId: parts[1]),
                   let to = nationId(r, specId: parts[2]),
                   let cnt = Int(parts[4]),
                   from != to, Vassals.alive(r, from), Vassals.alive(r, to) {
                    cedeRegionProvinces(r, from: from, to: to, hint: parts[3], count: max(1, cnt))
                }
            case "fortify":
                // v17.1.0 边防/要塞工事修筑：fortify:specId:level（马奇诺防线、齐格菲防线、大西洋壁垒、曼纳海姆防线、长城抗战工事）
                if parts.count >= 3, let nid = nationId(r, specId: parts[1]), let lvl = Int(parts[2]), Vassals.alive(r, nid) {
                    fortifyBorderProvinces(r, nationId: nid, level: max(2, min(10, lvl)))
                }
            case "fortify_line":
                // v38.4.6 定向历史防线算子：fortify_line:specId:facingSpec:cityHints:level
                // 精准在面向指定敌国（如法国对德阿尔萨斯-洛林马奇诺防线）或指定要塞城名列表上修筑高防工事，绝不误给法比平原筑堡！
                if parts.count >= 5, let nid = nationId(r, specId: parts[1]), let lvl = Int(parts[4]), Vassals.alive(r, nid) {
                    let facingNid = parts[2].isEmpty || parts[2] == "*" ? nil : nationId(r, specId: parts[2])
                    let hints = parts[3].split(separator: "/").map(String.init).filter { !$0.isEmpty }
                    fortifyBorderFacing(r, nationId: nid, facingNationId: facingNid, cityHints: hints, level: max(2, min(10, lvl)))
                }
            case "naval_stage":
                // v38.4.5 海军战前筹备/巡弋集结算子：naval_stage:specId:cityHint:ships:fleetName
                if parts.count >= 4, let nid = nationId(r, specId: parts[1]), Vassals.alive(r, nid) {
                    let hint = parts[2]
                    let ships = max(2, min(20, Int(parts[3]) ?? 6))
                    let fleetName = parts.count >= 5 ? parts[4] : ""
                    stageNavalTaskForce(r, nationId: nid, cityHint: hint, ships: ships, fleetName: fleetName)
                }
            case "amphibious_assault":
                // v38.4.5 真实海军护航两栖登陆算子：amphibious_assault:attackerSpec:defenderSpec:cityHint:troops:unitKey:armyName
                // 绝不在敌城内部空降陆军！必须在己方军港登船、由舰队护航经海路抢滩登陆！
                if parts.count >= 5,
                   let atk = nationId(r, specId: parts[1]),
                   let def = nationId(r, specId: parts[2]),
                   atk != def, Vassals.alive(r, atk), Vassals.alive(r, def) {
                    let hint = parts[3]
                    let tr = max(2000, min(80000, Int(parts[4]) ?? 18000))
                    let unitKey = parts.count >= 6 ? parts[5] : "Infantry"
                    let armyName = parts.count >= 7 ? parts[6] : ""
                    if Wars.relation(r, atk, def)?.status.asString != "war" {
                        forceHistoricalWar(r, attacker: atk, defender: def, callAllies: false, reason: ev.title)
                    }
                    _ = executeAmphibiousAssault(r, attackerId: atk, defenderId: def, cityHint: hint, troops: tr, unitKey: unitKey, customName: armyName)
                }
            case "neutral":
                // v17.1.0 永久中立声明/解除：neutral:specId:1|0
                if parts.count >= 3, let nid = nationId(r, specId: parts[1]) {
                    let enable = parts[2] != "0" && parts[2].lowercased() != "false"
                    setPermanentNeutral(r, nationId: nid, neutral: enable)
                }
            case "tech":
                // v17.1.0 军事/经济/海军/治政科研突破：tech:specId:branch:pts
                if parts.count >= 4, let nid = nationId(r, specId: parts[1]), let pts = Int(parts[3]),
                   let branch = WorldDepth.TechBranch(rawValue: parts[2]) {
                    let tb = WorldDepth.techBook(r, nation: nid)
                    let row = tb[branch.rawValue]
                    if !row.isNull {
                        var lv = max(1, min(6, row.level.safeOptionalInt ?? 1))
                        var pr = (row.progress.safeOptionalInt ?? 0) + max(1, pts)
                        while pr >= 100 && lv < 6 { pr -= 100; lv += 1 }
                        if (branch == .military || branch == .naval), lv != (row.level.safeOptionalInt ?? 1) {
                            AIProfile.clearCache()
                        }
                        row.level = JS(lv)
                        row.progress = JS(lv >= 6 ? 100 : min(99, max(0, pr)))
                    }
                }
            case "rename":
                // v17.1.0 政权改名易帜：rename:specId:newName
                if parts.count >= 3, let nid = nationId(r, specId: parts[1]) {
                    let newName = parts[2]
                    if !newName.isEmpty, let nat = r.world.nations.asArray.first(where: { $0.id.asString == nid }) {
                        nat.name = JS(newName)
                        if !r.civilization.isNull && !r.civilization.nations[nid].isNull {
                            r.civilization.nations[nid].name.value = JS(newName)
                            r.civilization.nations[nid].name.custom = JS(newName)
                        }
                    }
                }
            case "manpower":
                // v17.1.0 人口动员/战时迁徙调整：manpower:specId:pctDelta（限幅 -20%..+20%）
                if parts.count >= 3, let nid = nationId(r, specId: parts[1]), let pct = Double(parts[2]), pct.isFinite {
                    let factor = max(0.80, min(1.20, 1.0 + pct / 100.0))
                    let owned = Set(r.world.provinces.asArray.filter { $0.controller.optionalString == nid }.map(\.id.asString))
                    for sp in r.world.statecraft.provinces.asArray where owned.contains(sp.provinceId.asString) {
                        let cur = sp.population.optionalNumber ?? 0
                        if cur > 0 { sp.population = JS(max(200.0, (cur * factor).rounded())) }
                    }
                }
            case "deploy_army":
                // v17.4.0 定点部署精锐军团（#085）：deploy_army:specId:cityHint:troops:unitKey:armyName
                if parts.count >= 4, let nid = nationId(r, specId: parts[1]), Vassals.alive(r, nid) {
                    let hint = parts[2]
                    let tr = max(1500, min(80000, Int(parts[3]) ?? 16000))
                    let unitKey = parts.count >= 5 ? parts[4] : ""
                    let armyName = parts.count >= 6 ? parts[5] : ""
                    deployHistoricalArmyAtCity(r, nationId: nid, cityHint: hint, troops: tr, unitKey: unitKey, customName: armyName)
                }
            case "assault_city":
                // v18.0.0 真实会战强袭算子：assault_city:attackerSpec:defenderSpec:cityHint:troops:unitKey:armyName
                // 确保双方正式交战，并将突击兵团直接两栖登陆/前推至目标要城立即开火（解决淞沪会战只弹窗不打仗！）
                if parts.count >= 5,
                   let atk = nationId(r, specId: parts[1]),
                   let def = nationId(r, specId: parts[2]),
                   atk != def, Vassals.alive(r, atk), Vassals.alive(r, def) {
                    let hint = parts[3]
                    let tr = max(2000, min(80000, Int(parts[4]) ?? 18000))
                    let unitKey = parts.count >= 6 ? parts[5] : "Infantry"
                    let armyName = parts.count >= 7 ? parts[6] : ""
                    if Wars.relation(r, atk, def)?.status.asString != "war" {
                        forceHistoricalWar(r, attacker: atk, defender: def, callAllies: false, reason: ev.title)
                    }
                    _ = deployAssaultArmyAtCity(r, attackerId: atk, defenderId: def, cityHint: hint, troops: tr, unitKey: unitKey, customName: armyName)
                }
            case "lock_war":
                // v17.4.0 历史主战停战锁（#086）：lock_war:specA:specB:untilYear
                if parts.count >= 4,
                   let a = nationId(r, specId: parts[1]),
                   let b = nationId(r, specId: parts[2]),
                   let untilY = Int(parts[3]) {
                    lockHistoricalWar(r, a: a, b: b, untilYear: untilY, reason: ev.title)
                }
            case "unlock_war":
                // v17.4.0 解除历史停战锁（#086）：unlock_war:specA:specB
                if parts.count >= 3,
                   let a = nationId(r, specId: parts[1]),
                   let b = nationId(r, specId: parts[2]) {
                    unlockHistoricalWar(r, a: a, b: b)
                }
            case "transfer_front_army":
                // v17.4.0 战区主力真实战略转移（#087，如长征北上/敦刻尔克撤回）：transfer_front_army:specId:destCityHint:count
                if parts.count >= 3, let nid = nationId(r, specId: parts[1]), Vassals.alive(r, nid) {
                    let destHint = parts[2]
                    let cnt = parts.count >= 4 ? max(1, min(6, Int(parts[3]) ?? 2)) : 2
                    if (r.regimes["historyRevision"].safeOptionalInt ?? 0) >= 712 {
                        let report = dispatchFrontOrders(r, nationId: nid, destCityHint: destHint, count: cnt,
                                                         lockDays: 75, friendlyOnly: true)
                        appendOrderReport(r, id: ev.id, report: report)
                    } else {
                        transferFrontArmies(r, nationId: nid, destCityHint: destHint, count: cnt)
                    }
                }
            case "mobilize_front":
                // v38.5.4 真实跨省实兵调动驰援（非瞬移！在地图上真实行军奔赴战区并锁定目标）：mobilize_front:specId:destCityHint:count[:lockDays]
                if parts.count >= 3, let nid = nationId(r, specId: parts[1]), Vassals.alive(r, nid) {
                    let destHint = parts[2]
                    let cnt = parts.count >= 4 ? max(1, min(8, Int(parts[3]) ?? 3)) : 3
                    let lockDays = parts.count >= 5 ? max(20, min(180, Int(parts[4]) ?? 75)) : 75
                    if let report = dispatchFrontOrders(r, nationId: nid, destCityHint: destHint, count: cnt,
                                                        lockDays: lockDays, friendlyOnly: false) {
                        appendOrderReport(r, id: ev.id, report: report)
                    }
                }
            case "spirit":
                // v18.1.0 挂载十二维国家精神：spirit:specId:spiritId[:days]（days=0 或省略代表永久）
                if parts.count >= 3, let nid = nationId(r, specId: parts[1]) {
                    let spiritId = parts[2]
                    let days = parts.count >= 4 ? (Int(parts[3]) ?? 0) : 0
                    NationalSpirits.grant(r, nationId: nid, spiritId: spiritId, durationDays: max(0, days))
                }
            case "remove_spirit":
                // v18.1.0 移除国家精神（如西安事变解除派系割据、九一八后解除不抵抗令）：remove_spirit:specId:spiritId
                if parts.count >= 3, let nid = nationId(r, specId: parts[1]) {
                    NationalSpirits.remove(r, nationId: nid, spiritId: parts[2])
                }
            case "scorch_province":
                // v17.4.0 焦土坚壁清野（#088，如莫斯科大火）：scorch_province:cityHint:pct
                if parts.count >= 2 {
                    let hint = parts[1]
                    let pct = parts.count >= 3 ? max(15, min(85, Int(parts[2]) ?? 55)) : 55
                    scorchProvinces(r, cityHint: hint, percent: pct)
                }
            case "annex_if_controlled":
                // v17.4.0 仅在实控比例达标后吞并（#089）：annex_if_controlled:victorSpec:victimSpec:minRatioPct
                if parts.count >= 4,
                   let winner = nationId(r, specId: parts[1]),
                   let victim = nationId(r, specId: parts[2]),
                   let minPct = Double(parts[3]),
                   winner != victim, Vassals.alive(r, winner), Vassals.alive(r, victim) {
                    var ctx = ConditionEvalContext(r: r, curYear: HistoricalEra.displayYear(r), curMonth: 1)
                    if evaluateCondition(.occupiedRatio(attackerSpec: parts[1], victimSpec: parts[2], minRatio: minPct / 100.0), ctx: &ctx).met {
                        annexNation(r, winner: winner, victim: victim)
                    }
                }
            case "form_union":
                // v17.4.0 国家合并成联邦/统一阵营（#089）：form_union:leaderSpec:memberSpec:unionName
                if parts.count >= 3,
                   let leader = nationId(r, specId: parts[1]),
                   let member = nationId(r, specId: parts[2]),
                   leader != member, Vassals.alive(r, leader), Vassals.alive(r, member) {
                    annexNation(r, winner: leader, victim: member)
                    if parts.count >= 4, !parts[3].isEmpty,
                       let nat = r.world.nations.asArray.first(where: { $0.id.asString == leader }) {
                        nat.name = JS(parts[3])
                        if !r.civilization.isNull && !r.civilization.nations[leader].isNull {
                            r.civilization.nations[leader].name.value = JS(parts[3])
                            r.civilization.nations[leader].name.custom = JS(parts[3])
                        }
                    }
                }
            case "space":
                // v17.5.0 冷战太空与尖端科技竞赛积分（#132）：space:specId:delta
                if parts.count >= 3, let nid = nationId(r, specId: parts[1]), let delta = Double(parts[2]) {
                    NuclearWarfare.addSpaceRaceScore(r, nationId: nid, delta: delta)
                }
            default:
                break
            }
        }

        var reason = "\(ev.headline) — \(chosenTitle)。\(ev.effectSummary)"
        if let evaluation {
            var names = evaluation.participants
            for nation in involvedNations.dropFirst(evaluation.participantNationIds.count) {
                names.append(Vassals.name(r, nation))
            }
            recordParticipants(r, id: ev.id, participants: names, extraChanges: evaluation.exclusions.map(\.reason))
            if !names.isEmpty { reason += " 参与方：\(names.joined(separator: "、"))。" }
        }
        _ = People.announce(
            r,
            kind: "event",
            text: "【历史大事件】\(ev.title)（\(ev.dateLabel)）",
            reason: reason,
            nations: involvedNations,
            province: nil
        )
    }

    private static func annexNation(_ r: JS, winner: String, victim: String) {
        forceHistoricalPeace(r, a: winner, b: victim)
        var annexedProvIds = Set<String>()
        for p in r.world.provinces.asArray where p.controller.optionalString == victim || p.legalOwner.optionalString == victim {
            p.controller = JS(winner)
            p.legalOwner = JS(winner)
            annexedProvIds.insert(p.id.asString)
        }
        // v11.0.0 同步迁移被吞并国全部城池并清除亡国首都标记
        for c in r.world.cities.asArray {
            if c.nationId.optionalString == victim || annexedProvIds.contains(c.provinceId.asString) {
                c.nationId = JS(winner)
                c.isCapital = JS(false)
            }
        }
        // 清理亡国现役陆军及其全部子账本（位置/速度/编制/自主AI）
        if r.world.armies.isArray {
            var deadIds = [String]()
            var kept = [JS]()
            for a in r.world.armies.asArray {
                if a.nationId.optionalString == victim { deadIds.append(a.id.asString) }
                else { kept.append(a) }
            }
            r.world.armies = .array(kept)
            for aid in deadIds {
                if !r.armyPositions.isNull && !r.armyPositions.records.isNull { r.armyPositions.records.delete(aid) }
                if !r.tactics.isNull && !r.tactics.forces.isNull { r.tactics.forces.delete(aid) }
                if !r.forceSpeed.isNull && !r.forceSpeed.armies.isNull { r.forceSpeed.armies.delete(aid) }
                if !r.armyAutonomy.isNull && !r.armyAutonomy.armies.isNull { r.armyAutonomy.armies.delete(aid) }
            }
        }
        // v11.0.0 修复舰队真实路径 r.navy.fleets（此前误写 r.world.fleets 致亡国幽灵舰队永久残留）
        if !r.navy.isNull && !r.navy.fleets.isNull && r.navy.fleets.isArray {
            var deadFleets = [String]()
            var keptFleets = [JS]()
            for fl in r.navy.fleets.asArray {
                if fl.nationId.optionalString == victim { deadFleets.append(fl.id.asString) }
                else { keptFleets.append(fl) }
            }
            r.navy.fleets = .array(keptFleets)
            for fid in deadFleets {
                if !r.fleetPositions.isNull && !r.fleetPositions.records.isNull { r.fleetPositions.records.delete(fid) }
                if !r.maritime.isNull && !r.maritime.hulls.isNull { r.maritime.hulls.delete(fid) }
            }
        }
        if !r.occupation.isNull && !r.occupation.sieges.isNull {
            let keptSieges = r.occupation.sieges.asArray.filter {
                $0.attacker.optionalString != victim && $0.controller.optionalString != victim && !annexedProvIds.contains($0.provinceId.asString)
            }
            r.occupation.sieges = .array(keptSieges)
        }
        War26.reconcileForces(r, [])
        if Naval.sea != nil { Naval.reconcileLandOwners(r) }
        Vassals.reconcileAlliances(r)
        DiplomacyBridge.reconcile(r)
    }

    private static func cedeProvinces(_ r: JS, from: String, to: String, percent: Int, preferEast: Bool) {
        let held = r.world.provinces.asArray.filter { $0.controller.optionalString == from }
        guard held.count >= 2 else { return }
        let capId = r.world.nations.asArray.first(where: { $0.id.asString == from })?.capitalId.optionalString
        let capProvId = capId.flatMap { cid in r.world.cities.asArray.first(where: { $0.id.asString == cid })?.provinceId.optionalString }
        let targetCount = max(1, min(held.count - 1, Int((Double(held.count) * Double(percent) / 100.0).rounded())))

        let toProvs = r.world.provinces.asArray.filter { $0.controller.optionalString == to }
        let toCx = toProvs.isEmpty ? 0 : toProvs.reduce(0.0) { $0 + $1.center.x.asNumber } / Double(toProvs.count)
        let toCy = toProvs.isEmpty ? 0 : toProvs.reduce(0.0) { $0 + $1.center.y.asNumber } / Double(toProvs.count)

        let sorted = held.filter { $0.id.optionalString != capProvId }.sorted { a, b in
            if preferEast {
                return a.center.x.asNumber > b.center.x.asNumber
            }
            let da = hypot(a.center.x.asNumber - toCx, a.center.y.asNumber - toCy)
            let db = hypot(b.center.x.asNumber - toCx, b.center.y.asNumber - toCy)
            return da < db
        }
        var cededIds = Set<String>()
        for p in sorted.prefix(targetCount) {
            p.controller = JS(to)
            p.legalOwner = JS(to)
            cededIds.insert(p.id.asString)
        }
        // v11.0.0 割地同步更新城池归属、遣返滞留他国军队并更新港口归属
        if !cededIds.isEmpty {
            for c in r.world.cities.asArray where cededIds.contains(c.provinceId.asString) {
                c.nationId = JS(to)
                c.isCapital = JS(false)
            }
            War26.reconcileForces(r, [])
            if Naval.sea != nil { Naval.reconcileLandOwners(r) }
            DiplomacyBridge.reconcile(r)
        }
    }

    private static func makeHistoricalVassal(_ r: JS, overlord lordId: String, vassal vassalId: String, tributeRate: Double) {
        guard lordId != vassalId, Vassals.overlord(r, vassalId) == nil else { return }
        if r.vassals.isNull {
            let v = JS.object()
            v.version = JS(1); v.revision = JS(0); v.enabled = JS(true)
            v.originTime = r.life.gameTime.clone(); v.originTick = r.clock.tick.clone()
            v.records = .array()
            r.vassals = v
        }
        let rec = JS.object()
        rec.overlordId = JS(lordId)
        rec.vassalId = JS(vassalId)
        rec.tributeRate = JS(max(0.05, min(0.35, tributeRate)))
        rec.time = JS(Native.fr(r.life.gameTime.asNumber))
        rec.tick = r.clock.tick.clone()
        rec.updateDay = JS(1)
        rec.endedTick = .null
        rec.endReason = .null
        r.vassals.records.push(rec)
        Vassals.bump(r.vassals)
        DiplomacyDeep.adjustOpinionMod(r, lordId, vassalId, delta: 25)
    }

    private static func spawnHistoricalArmy(_ r: JS, nationId nid: String, troops: Int, customName: String) {
        let capPid = Rebellion.capitalProvince(r, nid)
            ?? r.world.provinces.asArray.first(where: { $0.controller.optionalString == nid })?.id.asString
        guard let home = capPid else { return }
        let beforeCount = r.world.armies.length
        _ = Armies.create(r, nation: nid, home: home, kind: "emergency")
        if r.world.armies.length > beforeCount {
            let a = r.world.armies[r.world.armies.length - 1]
            let aid = a.id.asString
            a.troops = JS(troops)
            if !customName.isEmpty { a.name = JS(customName) }
            if !r.tactics.forces[aid].isNull {
                r.tactics.forces[aid].fullStrength = JS(troops)
            }
        }
    }

    static func forceHistoricalWar(_ r: JS, attacker: String, defender: String, callAllies: Bool, reason: String) {
        if (r.regimes["historyRevision"].safeOptionalInt ?? 0) >= 712,
           let relation = Wars.relation(r, attacker, defender), relation.status.optionalString != "war",
           let until = relation.truceUntilDay.safeOptionalInt, until > r.world.day.asInt { return }
        // v17.4.0 被宣战或主动开战时自动解除永久中立锁，避免挨打不还手（#099）
        if isPermanentNeutral(r, nationId: attacker) { setPermanentNeutral(r, nationId: attacker, neutral: false) }
        if isPermanentNeutral(r, nationId: defender) { setPermanentNeutral(r, nationId: defender, neutral: false) }
        if Wars.relation(r, attacker, defender)?.status.asString == "war" { return }
        DiplomacyDeep.breakTreatiesOnWar(r, attacker, defender)
        DiplomacyDeep.adjustOpinionMod(r, attacker, defender, delta: -60)
        // v15.0.0 修复：先确保 statecraft.relations 存在关系条目，避免 registerHistoricalWarDirectly 因 relation==nil 静默失败导致「无战役幽灵战争（军队永不出兵）」！
        if Wars.relation(r, attacker, defender) == nil {
            let rel = JS.object()
            rel.a = JS(attacker); rel.b = JS(defender); rel.status = JS("peace"); rel.sinceDay = r.world.day.clone()
            r.world.statecraft.relations.push(rel)
        }
        if let scId = r.regimes.historicalScenarioId.optionalString,
           let sc = HistoricalScenarios.scenario(id: scId),
           HistoricalScenarios.registerHistoricalWarDirectly(r, attacker: attacker, defender: defender, casusBelli: reason, scenario: sc, callAllies: callAllies, isOpening: false) {
            War26.reconcileForces(r, [])
            if Naval.sea != nil { Naval.reconcileLandOwners(r) }
            DiplomacyBridge.reconcile(r)
            return
        }
        // 兜底路径：同样注册完整 nativeWars.campaigns 战役，确保 ArmyOrders.enemies() 立即识别并发兵进攻！
        if let rel = Wars.relation(r, attacker, defender) {
            rel.status = JS("war")
            rel.sinceDay = r.world.day.clone()
        }
        let aSid = Wars.stateNumber(r, attacker), dSid = Wars.stateNumber(r, defender)
        if aSid > 0 && dSid > 0 {
            let p0 = JS.object(); p0.stateId = JS(aSid); p0.side = JS(0); p0.isLeader = JS(true)
            let p1 = JS.object(); p1.stateId = JS(dSid); p1.side = JS(1); p1.isLeader = JS(true)
            _ = Wars.register(r, attacker: attacker, defender: defender, goals: .array(), members: .array([p0, p1]))
        }
        if callAllies, let defAl = Vassals.allianceOf(r, defender) {
            for m in defAl.members.asArray.map(\.asString) where m != defender && m != attacker && Vassals.alive(r, m) && !isPermanentNeutral(r, nationId: m) {
                if Wars.relation(r, m, attacker)?.status.asString != "war" {
                    forceHistoricalWar(r, attacker: m, defender: attacker, callAllies: false, reason: "\(reason)·盟约参战")
                }
            }
        }
        War26.reconcileForces(r, [])
        DiplomacyBridge.reconcile(r)
    }

    // MARK: - v17.4.0 因果建国（彻底根治静默失败与伪满不停战）、定点部署、战略迁徙与焦土算子

    /// 按关键词查找目标州（优先己方实控，其次最近己方海港/边境州，确保兵力落位真实可战）。
    public static func locateProvinceByHint(_ r: JS, nationId nid: String, cityHint: String, allowAnyController: Bool = false,
                                            requireKnownSite: Bool = false) -> JS? {
        let hints = cityHint.split(separator: "/").map(String.init).filter { !$0.isEmpty }
        let allProvs = r.world.provinces.asArray
        var cityNamesByProv = [String: [String]]()
        for c in r.world.cities.asArray {
            if let pid = c.provinceId.optionalString, let nm = c.name.optionalString {
                cityNamesByProv[pid, default: []].append(nm)
            }
        }
        // 1. 优先匹配本国实控的关键词要城
        for h in hints {
            if let hit = allProvs.first(where: { p in
                guard p.controller.optionalString == nid else { return false }
                let pn = p.name.optionalString ?? ""
                return pn.contains(h) || (cityNamesByProv[p.id.asString]?.contains(where: { $0.contains(h) }) == true)
            }) {
                return hit
            }
        }
        // 2. 次选：在全图找到关键词地理坐标，返回距离该坐标最近的本国实控州（如日军在上海登陆前集结至最近海港/桥头堡）
        var geoTarget: JS? = nil
        for h in hints {
            if let hit = allProvs.first(where: { p in
                let pn = p.name.optionalString ?? ""
                return pn.contains(h) || (cityNamesByProv[p.id.asString]?.contains(where: { $0.contains(h) }) == true)
            }) {
                geoTarget = hit
                break
            }
        }
        if requireKnownSite && geoTarget == nil { return nil }
        if allowAnyController, let geoTarget { return geoTarget }
        let owned = allProvs.filter { $0.controller.optionalString == nid }
        if let geoTarget, !owned.isEmpty {
            let tx = geoTarget.center.x.asNumber, ty = geoTarget.center.y.asNumber
            return owned.min { a, b in
                hypot(a.center.x.asNumber - tx, a.center.y.asNumber - ty) < hypot(b.center.x.asNumber - tx, b.center.y.asNumber - ty)
            }
        }
        if let capPid = Rebellion.capitalProvince(r, nid),
           let capP = owned.first(where: { $0.id.asString == capPid }) {
            return capP
        }
        return owned.first
    }

    /// v17.4.0 定点部署精锐军团（#077 / #085）：在指定城市/最近己方桥头堡直接部署具名部队，并可选绑定现代/古代兵种。
    @discardableResult
    public static func deployHistoricalArmyAtCity(
        _ r: JS,
        nationId nid: String,
        cityHint: String,
        troops: Int,
        unitKey: String = "",
        customName: String = ""
    ) -> String? {
        guard let targetProv = locateProvinceByHint(r, nationId: nid, cityHint: cityHint) else { return nil }
        let pid = targetProv.id.asString
        let beforeCount = r.world.armies.length
        _ = Armies.create(r, nation: nid, home: pid, kind: "emergency")
        guard r.world.armies.length > beforeCount else { return nil }
        let a = r.world.armies[r.world.armies.length - 1]
        let aid = a.id.asString
        a.troops = JS(troops)
        a.morale = JS(90.0)
        a.supplies = JS(100.0)
        if !customName.isEmpty { a.name = JS(customName) }
        if !r.tactics.isNull && !r.tactics.forces[aid].isNull {
            r.tactics.forces[aid].fullStrength = JS(troops)
        }
        if !unitKey.isEmpty, UnitKinds.byKey[unitKey] != nil {
            if r.units.isNull { r.units = .object() }
            r.units[aid] = JS(unitKey)
        }
        MilitaryDoctrines.assignHistoricalCommanders(r)
        return aid
    }

    /// v18.0.0 真实强袭登陆部署（用于一·二八淞沪抗战、八一三淞沪会战、长城抗战等）：
    /// v38.4.5 彻底废除「空降敌城刷兵」：
    /// - 陆路接壤目标：在紧邻目标的己方前沿州集结并下达真实行军进攻指令；
    /// - 隔海不接壤目标：自动转交 `executeAmphibiousAssault` 走「己方海港登船 + 海军护航渡海登陆」，严禁在敌城内凭空生成陆军！
    @discardableResult
    public static func deployAssaultArmyAtCity(
        _ r: JS,
        attackerId atk: String,
        defenderId def: String,
        cityHint: String,
        troops: Int,
        unitKey: String = "Infantry",
        customName: String = ""
    ) -> String? {
        let revised = (r.regimes["historyRevision"].safeOptionalInt ?? 0) >= 712
        let targetProv = locateProvinceByHint(r, nationId: def, cityHint: cityHint, allowAnyController: true, requireKnownSite: revised)
            ?? locateProvinceByHint(r, nationId: atk, cityHint: cityHint, allowAnyController: true, requireKnownSite: revised)
        guard let targetProv else { return nil }
        let targetPid = targetProv.id.asString
        let allProvs = r.world.provinces.asArray
        let provById = Dictionary(uniqueKeysWithValues: allProvs.map { ($0.id.asString, $0) })
        let provIdxById = RunWindow.provinceIndexById(r)
        let targetCtrl = targetProv.controller.optionalString ?? ""

        // 1. 若目标已由进攻方控制，则直接原地增兵；否则查找与目标陆路接壤（或 2 跳内）的己方/友军前沿州！
        var stagingProv: JS? = (targetCtrl == atk) ? targetProv : nil
        if stagingProv == nil {
            let directNeighbors = targetProv.neighbors.asArray.compactMap { provById[$0.asString] }
            let friendlyAdj = directNeighbors.filter { p in
                let c = p.controller.optionalString ?? ""
                return c == atk || RunWindow.access(r, atk, c)
            }
            if !friendlyAdj.isEmpty {
                let tx = targetProv.center.x.asNumber, ty = targetProv.center.y.asNumber
                stagingProv = friendlyAdj.min {
                    hypot($0.center.x.asNumber - tx, $0.center.y.asNumber - ty) < hypot($1.center.x.asNumber - tx, $1.center.y.asNumber - ty)
                }
            }
        }

        // 2. 若无紧邻陆路前沿州，判定是否隔海跨海作战 → 自动走真实海军两栖登陆（绝不空降敌城！）
        if stagingProv == nil {
            if let ampId = executeAmphibiousAssault(r, attackerId: atk, defenderId: def, cityHint: cityHint, troops: troops, unitKey: unitKey, customName: customName) {
                return ampId
            }
            // 内陆无海路时，在距目标最近的己方州（陆路出发地）部署并发起真实陆路进军
            let tx = targetProv.center.x.asNumber, ty = targetProv.center.y.asNumber
            let owned = allProvs.filter { $0.controller.optionalString == atk }
            stagingProv = owned.min {
                hypot($0.center.x.asNumber - tx, $0.center.y.asNumber - ty) < hypot($1.center.x.asNumber - tx, $1.center.y.asNumber - ty)
            }
        }
        guard let deployProv = stagingProv else { return nil }
        let deployPid = deployProv.id.asString
        let beforeCount = r.world.armies.length
        _ = Armies.create(r, nation: atk, home: deployPid, kind: "emergency")
        guard r.world.armies.length > beforeCount else { return nil }
        let a = r.world.armies[r.world.armies.length - 1]
        let aid = a.id.asString
        a.provinceId = JS(deployPid)
        a.troops = JS(troops)
        a.morale = JS(92.0)
        a.supplies = JS(100.0)
        if !customName.isEmpty { a.name = JS(customName) }
        if !r.tactics.isNull && !r.tactics.forces[aid].isNull {
            r.tactics.forces[aid].fullStrength = JS(troops)
        }
        if !unitKey.isEmpty, UnitKinds.byKey[unitKey] != nil {
            if r.units.isNull { r.units = .object() }
            r.units[aid] = JS(unitKey)
        }
        if let cell = Armies.homeCells[deployPid], !r.armyPositions.isNull && !r.armyPositions.records.isNull {
            let t = JS.object()
            t.version = JS(1); t.armyId = JS(aid); t.origin = deployProv.center.clone(); t.nodes = .array([JS(cell)])
            t.leg = JS(0); t.offset = JS(0); t.crossed = JS(false); t.status = JS("arrived")
            r.armyPositions.records[aid] = t
            Vassals.bump(r.armyPositions)
        }
        if !revised && !r.armyAutonomy.isNull {
            if r.armyAutonomy.armies[aid].isNull { r.armyAutonomy.armies[aid] = JS.object() }
            r.armyAutonomy.armies[aid].targetId = JS(targetPid)
            r.armyAutonomy.armies[aid].decision = JS("attacking")
        }
        if deployPid != targetPid, let targetIdx = provIdxById[targetPid] {
            let reason = "接到前线调令，从\(deployProv.name.asString)向\(targetProv.name.asString)进发。"
            if revised {
                if ArmyOrders.issue(r, aid, .move(province: targetIdx, retreat: false),
                                    coordinatedReason: reason, assignment: "attacking") {
                    registerCampaignOrder(r, armyId: aid, targetProvinceId: targetPid, untilDay: r.world.day.asInt + 70, amphibious: false, role: "assault")
                }
            } else {
                registerCampaignOrder(r, armyId: aid, targetProvinceId: targetPid, untilDay: r.world.day.asInt + 70, amphibious: false, role: "assault")
                _ = ArmyOrders.issue(r, aid, .move(province: targetIdx, retreat: false))
            }
        }
        MilitaryDoctrines.assignHistoricalCommanders(r)
        return aid
    }

    /// v38.4.5 战前海军集结与前出巡弋（如日军第三舰队在东海/长江口外海及佐世保/旅大前进军港提前布防待命）：
    /// 真实调动或编组特遣舰队，并在 `r.regimes.navalStaging` 登记战区海域指令供海军 AI 持续响应。
    public static func stageNavalTaskForce(
        _ r: JS,
        nationId nid: String,
        cityHint: String,
        ships: Int,
        fleetName: String = ""
    ) {
        guard let sea = Naval.sea, !sea.ports.isEmpty else { return }
        Regimes.enable(r)
        let allProvs = r.world.provinces.asArray
        let provById = Dictionary(uniqueKeysWithValues: allProvs.map { ($0.id.asString, $0) })
        let targetProv = locateProvinceByHint(r, nationId: nid, cityHint: cityHint, allowAnyController: true)
        let tx = targetProv?.center.x.asNumber ?? 0
        let ty = targetProv?.center.y.asNumber ?? 0

        // 目标城池对应的目标海港（如上海港）
        let targetPort: Naval.Port? = {
            if let tp = targetProv, let exact = sea.ports.first(where: { $0.provinceId == tp.id.asString }) {
                return exact
            }
            guard targetProv != nil else { return nil }
            return sea.ports.min { hypot($0.center.x - tx, $0.center.y - ty) < hypot($1.center.x - tx, $1.center.y - ty) }
        }()

        // 距离目标最近的己方/友军前进军港（如佐世保/福冈/旅大/台北）
        let friendlyPorts = sea.ports.filter { p in
            guard let land = provById[p.provinceId] else { return false }
            let c = land.controller.optionalString ?? ""
            return c == nid || RunWindow.access(r, nid, c)
        }
        guard !friendlyPorts.isEmpty else { return }
        let forwardPort = friendlyPorts.min {
            hypot($0.center.x - (targetPort?.center.x ?? tx), $0.center.y - (targetPort?.center.y ?? ty))
                < hypot($1.center.x - (targetPort?.center.x ?? tx), $1.center.y - (targetPort?.center.y ?? ty))
        } ?? friendlyPorts[0]

        // 若该国暂无同名舰队或活跃舰队不足，于前进军港编组特遣舰队；否则调动距离最近的现役舰队前出集结
        let activeFleets = Naval.fleets(r).filter { $0.nationId.optionalString == nid && $0.status.asString != "lost" }
        var taskFleet = (!fleetName.isEmpty ? activeFleets.first(where: { $0.name.optionalString == fleetName }) : nil)
            ?? activeFleets.first
        if taskFleet == nil {
            let h = max(1, ships / 3)
            let l = max(1, ships / 2)
            let g = max(0, ships - h - l)
            taskFleet = SeaDominion.launchNewFleet(r, nation: nid, port: forwardPort, heavy: h, light: l, gunboats: g, customName: fleetName.isEmpty ? nil : fleetName)
        } else if let fl = taskFleet {
            let fid = fl.id.asString
            if fl.ships.asInt < ships {
                fl.ships = JS(ships)
                fl.crew = JS(ships * SeaDominion.crewPerShip)
                fl.food = JS(max(fl.food.asNumber, Double(ships * SeaDominion.foodPerShip)))
                if !r.maritime.isNull && !r.maritime.hulls.isNull {
                    r.maritime.hulls[fid] = JS(Double(ships * 100))
                }
            }
            if !fleetName.isEmpty && fl.name.optionalString != fleetName {
                fl.name = JS(fleetName)
            }
        }

        // 记录战前/战时海军集结指令，供 Naval.orders 持续保持第三舰队在目标海区前沿游弋与护航
        if r.regimes.navalStaging.isNull { r.regimes.navalStaging = .object() }
        let st = JS.object()
        st.forwardPortId = JS(forwardPort.id)
        st.targetPortId = targetPort.map { JS($0.id) } ?? .null
        st.targetProvinceId = targetProv.map { JS($0.id.asString) } ?? .null
        st.fleetId = taskFleet.map { JS($0.id.asString) } ?? .null
        st.untilDay = JS(r.world.day.asInt + 365 * 6)
        r.regimes.navalStaging[nid] = st

        if let fl = taskFleet {
            let fid = fl.id.asString
            if !r.regimes.fleetMeta.isNull && !r.regimes.fleetMeta[fid].isNull {
                r.regimes.fleetMeta[fid].mission = JS("escort")
            }
            // 若已处于交战且目标港为敌港，立刻直抵目标港外海护航；和平期则前出至最近己方前沿军港待命
            if let tp = targetPort,
               let tCtrl = provById[tp.provinceId]?.controller.optionalString,
               Wars.relation(r, nid, tCtrl)?.status.asString == "war" {
                _ = Naval.issue(r, fid, .sail(port: tp.id))
            } else {
                _ = Naval.issue(r, fid, .sail(port: forwardPort.id))
            }
        }
    }

    /// v38.4.5 真实海军护航两栖登陆作战（彻底取代上海空降陆军！）：
    /// 1) 核验进攻方必须拥有活跃海军舰队与己方/友军出发海港（若海军被消灭则无法神奇跨海空降）；
    /// 2) 在距离目标滩头最近的**己方出发海港**（如佐世保/福冈/旅大/台北）组建两栖登船兵团（绝不在敌城内部刷兵！）；
    /// 3) 调动护航特遣舰队启航掩护目标滩头海港，并向登陆师团下达真实 `ArmyOrders.issue` 跨海航渡进攻指令！
    @discardableResult
    public static func executeAmphibiousAssault(
        _ r: JS,
        attackerId atk: String,
        defenderId def: String,
        cityHint: String,
        troops: Int,
        unitKey: String = "Infantry",
        customName: String = ""
    ) -> String? {
        guard let sea = Naval.sea, !sea.ports.isEmpty else { return nil }
        let revised = (r.regimes["historyRevision"].safeOptionalInt ?? 0) >= 712
        guard let targetProv = locateProvinceByHint(r, nationId: def, cityHint: cityHint,
                                                    allowAnyController: true, requireKnownSite: revised) else { return nil }
        let targetPid = targetProv.id.asString
        let allProvs = r.world.provinces.asArray
        let provById = Dictionary(uniqueKeysWithValues: allProvs.map { ($0.id.asString, $0) })
        let provIdxById = RunWindow.provinceIndexById(r)
        guard let targetIdx = provIdxById[targetPid] else { return nil }

        // 1. 核验进攻方具备真实海军实力与出发军港（无舰无港绝不允许凭空空降！）
        var reserved = Set<String>()
        if revised {
            reserved.formUnion(r.voyages.manualFleets.asArray.map(\.asString))
            reserved.formUnion(r.transports.cargo.asArray.compactMap { $0.fleetId.optionalString })
        }
        let atkFleets = Naval.fleets(r).filter {
            $0.nationId.optionalString == atk && $0.status.asString != "lost" && $0.ships.asInt > 0
                && !reserved.contains($0.id.asString)
        }
        let friendlyPorts = sea.ports.filter { p in
            guard let land = provById[p.provinceId] else { return false }
            let ctrl = land.controller.optionalString ?? ""
            return ctrl == atk || RunWindow.access(r, atk, ctrl)
        }
        guard !atkFleets.isEmpty, !friendlyPorts.isEmpty else {
            let w = r.world, eid = w.nextEventId.asNumber, e = JS.object()
            e.id = JS(eid); e.day = w.day.clone(); e.kind = JS("system")
            e.text = JS("缺乏海军舰队或出发海港，针对\(targetProv.name.asString)的跨海登陆行动被迫中止")
            e.reason = JS("真实两栖登陆需要己方军港登船与舰队护航，无法在丧失制海权时凭空空降陆军。")
            w.nextEventId = JS(eid + 1); w.events.push(e)
            return nil
        }

        let tx = targetProv.center.x.asNumber, ty = targetProv.center.y.asNumber
        let targetPort = sea.ports.first(where: { $0.provinceId == targetPid })
            ?? sea.ports.min { hypot($0.center.x - tx, $0.center.y - ty) < hypot($1.center.x - tx, $1.center.y - ty) }

        // 优先选择与目标海港同一连通海域、未遭封锁的己方海外军港（如佐世保/福冈/台北/大阪，避免同陆块港口被判陆路漫步），再按航距排序！
        let targetComp = targetPort.map { sea.component($0.node) } ?? -1
        let sameSeaPorts = targetComp >= 0 ? friendlyPorts.filter { sea.component($0.node) == targetComp } : friendlyPorts
        if revised && (targetComp < 0 || sameSeaPorts.isEmpty) { return nil }
        let poolPorts = sameSeaPorts.isEmpty ? friendlyPorts : sameSeaPorts
        let unblockedPorts = poolPorts.filter { !MaritimeWarfare.isPortBlockaded(r, provinceId: $0.provinceId, landOwner: provById[$0.provinceId]?.controller.optionalString ?? atk) }
        if revised && unblockedPorts.isEmpty { return nil }
        let basePorts = unblockedPorts.isEmpty ? poolPorts : unblockedPorts
        let targetFeat: Int? = {
            guard let bridge = Armies.bridge, let tCell = Armies.homeCells[targetPid] else { return nil }
            let geo = ArmyOrders.geography(r, bridge)
            return geo.cellFeature.indices.contains(tCell) ? geo.cellFeature[tCell] : nil
        }()
        let overseasPorts: [Naval.Port] = {
            guard let tFeat = targetFeat, let bridge = Armies.bridge else { return [] }
            let geo = ArmyOrders.geography(r, bridge)
            return basePorts.filter { port in
                guard let c = Armies.homeCells[port.provinceId], geo.cellFeature.indices.contains(c) else { return false }
                return geo.cellFeature[c] != tFeat
            }
        }()
        let sortedCandidates = (overseasPorts.isEmpty ? basePorts : overseasPorts).sorted {
            hypot($0.center.x - tx, $0.center.y - ty) < hypot($1.center.x - tx, $1.center.y - ty)
        }
        let fallbackCandidates = basePorts.filter { p in !sortedCandidates.contains(where: { $0.id == p.id }) }.sorted {
            hypot($0.center.x - tx, $0.center.y - ty) < hypot($1.center.x - tx, $1.center.y - ty)
        }
        let orderedEmbarkPorts = sortedCandidates + fallbackCandidates
        guard let embarkPort = orderedEmbarkPorts.first,
              let embarkProv = provById[embarkPort.provinceId] else { return nil }
        let embarkPid = embarkProv.id.asString

        // 2. 在出发港组建两栖登陆兵团（100% 落位在己方海港，绝不瞬移到敌城内！）
        let beforeCount = r.world.armies.length
        _ = Armies.create(r, nation: atk, home: embarkPid, kind: "emergency")
        guard r.world.armies.length > beforeCount else { return nil }
        let a = r.world.armies[r.world.armies.length - 1]
        let aid = a.id.asString
        a.provinceId = JS(embarkPid)
        a.troops = JS(troops)
        a.morale = JS(92.0)
        a.supplies = JS(100.0)
        if !customName.isEmpty { a.name = JS(customName) }
        if !r.tactics.isNull && !r.tactics.forces[aid].isNull {
            r.tactics.forces[aid].fullStrength = JS(troops)
        }
        if !unitKey.isEmpty, UnitKinds.byKey[unitKey] != nil {
            if r.units.isNull { r.units = .object() }
            r.units[aid] = JS(unitKey)
        }
        func placeArmyAtPort(_ prov: JS) {
            let pid = prov.id.asString
            a.provinceId = JS(pid)
            if let cell = Armies.homeCells[pid], !r.armyPositions.isNull && !r.armyPositions.records.isNull {
                let t = JS.object()
                t.version = JS(1); t.armyId = JS(aid); t.origin = prov.center.clone(); t.nodes = .array([JS(cell)])
                t.leg = JS(0); t.offset = JS(0); t.crossed = JS(false); t.status = JS("arrived")
                r.armyPositions.records[aid] = t
                Vassals.bump(r.armyPositions)
            }
        }
        placeArmyAtPort(embarkProv)
        if !revised && !r.armyAutonomy.isNull {
            if r.armyAutonomy.armies[aid].isNull { r.armyAutonomy.armies[aid] = JS.object() }
            r.armyAutonomy.armies[aid].targetId = JS(targetPid)
            r.armyAutonomy.armies[aid].decision = JS("attacking")
        }
        // The planner reads this tentative campaign to choose a sea route.
        // Drop it if no legal crossing exists. Do not dispatch escorts first.
        registerCampaignOrder(r, armyId: aid, targetProvinceId: targetPid, untilDay: r.world.day.asInt + 95, amphibious: true, role: "assault")
        func escort() {
            guard let tp = targetPort else { return }
            let escortFleets = atkFleets.sorted { a, b in
                if revised, a.ships.asInt == b.ships.asInt { return a.id.asString < b.id.asString }
                return a.ships.asInt > b.ships.asInt
            }
            var accepted = 0
            for fl in escortFleets {
                if accepted >= 2 { break }
                let fid = fl.id.asString
                if revised && !Naval.issue(r, fid, .sail(port: tp.id)) { continue }
                if !r.regimes.fleetMeta.isNull && !r.regimes.fleetMeta[fid].isNull {
                    r.regimes.fleetMeta[fid].mission = JS("escort")
                }
                if !revised { _ = Naval.issue(r, fid, .sail(port: tp.id)) }
                accepted += 1
            }
        }
        if !revised { escort() }
        func launch() -> Bool {
            let reason = "接到渡海调令，从出发港前往\(targetProv.name.asString)。"
            return ArmyOrders.issue(r, aid, .move(province: targetIdx, retreat: false),
                                    coordinatedReason: revised ? reason : nil, assignment: revised ? "attacking" : nil,
                                    landingSea: revised ? targetComp : nil)
        }
        var issued = launch()
        // Only the assembly port of this newly created unit is being chosen.
        // Existing units must always depart from their real current position.
        if !issued {
            for altPort in orderedEmbarkPorts.dropFirst().prefix(3) {
                guard let altProv = provById[altPort.provinceId] else { continue }
                placeArmyAtPort(altProv)
                if launch() { issued = true; break }
            }
        }
        if revised {
            if issued {
                escort()
            } else {
                r.regimes.campaignOrders.delete(aid)
                if a.provinceId.optionalString != embarkPid { placeArmyAtPort(embarkProv) }
            }
        }
        MilitaryDoctrines.assignHistoricalCommanders(r)
        return aid
    }

    /// v38.5.4 登记战役级行军/登陆锁定（供 ArmyOrders 在锁定期内忠实执行历史会战调兵，结束后自动交还常规 AI）。
    public static func registerCampaignOrder(
        _ r: JS,
        armyId aid: String,
        targetProvinceId targetPid: String,
        untilDay: Int,
        amphibious: Bool,
        role: String = "assault"
    ) {
        Regimes.enable(r)
        if r.regimes.campaignOrders.isNull { r.regimes.campaignOrders = .object() }
        let o = JS.object()
        o.targetId = JS(targetPid)
        o.untilDay = JS(untilDay)
        o.amphibious = JS(amphibious)
        o.role = JS(role)
        o.fails = JS(0)
        r.regimes.campaignOrders[aid] = o
    }

    /// v38.5.4 真实跨省实兵调动驰援（非瞬移！挑选己方非交战主力军团，实际下达行军令向目标战区开进并加战役锁定）。
    public static func mobilizeFrontArmies(_ r: JS, nationId nid: String, destCityHint: String, count: Int, lockDays: Int = 75) {
        _ = dispatchFrontOrders(r, nationId: nid, destCityHint: destCityHint, count: count, lockDays: lockDays, friendlyOnly: false)
    }

    private static func appendOrderReport(_ r: JS, id: String, report: String?) {
        guard let report, !r.regimes["historyChoices"][id].isNull else { return }
        let outcome = r.regimes["historyChoices"][id]
        if !outcome["changes"].isArray { outcome["changes"] = .array() }
        outcome["changes"].push(JS(report))
    }

    /// Redeployment and mobilization share arbitration, routes and command
    /// receipts. A retreat to friendly ground cannot target an enemy city.
    private static func dispatchFrontOrders(_ r: JS, nationId nid: String, destCityHint: String,
                                            count: Int, lockDays: Int, friendlyOnly: Bool) -> String? {
        let revised = (r.regimes["historyRevision"].safeOptionalInt ?? 0) >= 712
        guard let destProv = locateProvinceByHint(r, nationId: nid, cityHint: destCityHint,
                                                   allowAnyController: !friendlyOnly, requireKnownSite: revised),
              let destPid = destProv.id.optionalString, let destIdx = RunWindow.provinceIndexById(r)[destPid] else {
            return revised ? "未能在本图确认\(destCityHint)，部队保留原令。" : nil
        }
        let day = r.world.day.asInt
        let manual = revised ? Set(r.voyages.manualArmies.asArray.map(\.asString)) : Set<String>()
        // All candidates are considered at the same instant, before movement.
        // Share their spatial index even when the first few routes are refused.
        let space = revised ? Armies.space(r) : nil
        var current = [String: Armies.Located]()
        if let space {
            for here in space where here.army.nationId.optionalString == nid {
                current[here.army.id.asString] = here
            }
        }
        let candidates = r.world.armies.asArray.filter { a in
            let st = a.status.asString
            guard a.nationId.optionalString == nid, st != "destroyed", st != "fighting", st != "retreating",
                  a.troops.asNumber >= (friendlyOnly ? 1 : 1500) else { return false }
            if !revised { return a.provinceId.optionalString != destPid }
            guard let id = a.id.optionalString, !id.isEmpty, let here = current[id], !here.travel.isNull,
                  let origin = here.province?.id.optionalString, origin != destPid,
                  ArmyOrders.availableForOperation(r, id: id, day: day, manual: manual) else { return false }
            return !UnifiedMilitaryDirector.isMovingUnderOperationalLock(r, armyId: id, day: day)
        }.sorted { a, b in
            if revised, a.troops.asNumber == b.troops.asNumber { return a.id.asString < b.id.asString }
            return a.troops.asNumber > b.troops.asNumber
        }

        var dispatched = 0
        let name = destProv.name.optionalString ?? destCityHint
        let reason = friendlyOnly ? "接到转进令，沿可通行路线前往己方的\(name)。" : "接到驰援令，向\(name)行军。"
        for a in candidates {
            if dispatched >= count { break }
            let aid = a.id.asString
            if ArmyOrders.issue(r, aid, .move(province: destIdx, retreat: false), space: space, here: current[aid],
                                coordinatedReason: revised ? reason : nil, assignment: revised ? "guarding" : nil) {
                registerCampaignOrder(r, armyId: aid, targetProvinceId: destPid, untilDay: day + lockDays, amphibious: false, role: "reinforce")
                // Mobilization may also intend a counterattack on an already hostile city.
                let order = r.regimes.campaignOrders[aid]
                if order.targetId.optionalString == destPid, order.role.optionalString == "reinforce",
                   RunWindow.access(r, nid, destProv.fieldString("controller")) {
                    order.reliefWasFriendly = JS(true)
                }
                if !revised && !r.armyAutonomy.isNull {
                    if r.armyAutonomy.armies[aid].isNull { r.armyAutonomy.armies[aid] = JS.object() }
                    r.armyAutonomy.armies[aid].targetId = JS(destPid)
                    r.armyAutonomy.armies[aid].decision = JS("guarding")
                }
                dispatched += 1
            }
        }
        guard revised else { return nil }
        if candidates.isEmpty { return "\(name)调令暂未执行，当前没有可调部队。" }
        if dispatched == 0 { return "前往\(name)的调令未获准，部队保留原令。" }
        return "已下令\(dispatched)支部队向\(name)行军。"
    }

    /// 仅为 712 之前的存档保留原有事件结算和回放结果。
    private static func transferFrontArmies(_ r: JS, nationId nid: String, destCityHint: String, count: Int) {
        guard let destProv = locateProvinceByHint(r, nationId: nid, cityHint: destCityHint) else { return }
        let destPid = destProv.id.asString
        let destCell = Armies.homeCells[destPid]
        let armies = r.world.armies.asArray.filter {
            $0.nationId.optionalString == nid && $0.status.asString != "destroyed" && $0.provinceId.optionalString != destPid
        }.sorted { $0.troops.asNumber > $1.troops.asNumber }
        for a in armies.prefix(count) {
            let aid = a.id.asString
            a.provinceId = JS(destPid)
            a.status = JS("idle")
            if let cell = destCell, !r.armyPositions.isNull && !r.armyPositions.records.isNull {
                let t = JS.object()
                t.version = JS(1); t.armyId = JS(aid); t.origin = destProv.center.clone(); t.nodes = .array([JS(cell)])
                t.leg = JS(0); t.offset = JS(0); t.crossed = JS(false); t.status = JS("arrived")
                r.armyPositions.records[aid] = t
            }
            if !r.armyAutonomy.isNull && !r.armyAutonomy.armies[aid].isNull {
                r.armyAutonomy.armies[aid].targetId = JS(destPid)
            }
        }
        if !r.armyPositions.isNull { Vassals.bump(r.armyPositions) }
    }

    /// v17.4.0 焦土坚壁清野算子（#088）：真实削减目标城池及周边州郡粮储/补给上限并重创当地滞留敌军补给。
    private static func scorchProvinces(_ r: JS, cityHint: String, percent: Int) {
        let hints = cityHint.split(separator: "/").map(String.init).filter { !$0.isEmpty }
        var ctx = ConditionEvalContext(r: r, curYear: HistoricalEra.displayYear(r), curMonth: 1)
        let matched = ctx.matchingProvinces(keywords: hints)
        guard !matched.isEmpty else { return }
        let factor = max(0.15, 1.0 - Double(percent) / 100.0)
        var scorchedIds = Set<String>()
        for p in matched {
            scorchedIds.insert(p.id.asString)
            for nb in p.neighbors.asArray.prefix(3) { scorchedIds.insert(nb.asString) }
        }
        if !r.world.statecraft.isNull && !r.world.statecraft.provinces.isNull {
            for sp in r.world.statecraft.provinces.asArray where scorchedIds.contains(sp.provinceId.asString) {
                let g = sp.grain.optionalNumber ?? 0
                if g > 0 { sp.grain = JS((g * factor).rounded()) }
            }
        }
        func applyLoss(_ army: JS, in province: String?) {
            guard let province, scorchedIds.contains(province) else { return }
            let sup = army.supplies.optionalNumber ?? 80
            army.supplies = JS(max(8.0, sup * factor))
            let mor = army.morale.optionalNumber ?? 75
            army.morale = JS(max(20.0, mor - Double(percent) * 0.28))
        }
        // Use the same physical location as the approach condition. A stale
        // order can still name the previous province after crossing a gate.
        if ctx.rechecksDelays && Armies.bridge != nil {
            for spot in Armies.space(r) where !spot.travel.isNull {
                applyLoss(spot.army, in: spot.province?.id.optionalString)
            }
        } else {
            for army in r.world.armies.asArray where army.status.asString != "destroyed" {
                applyLoss(army, in: army.provinceId.optionalString)
            }
        }
    }

    /// v38.4.3 精确地理包络判定：判断州郡是否位于中国东北全境（辽/吉/黑/热河/呼伦贝尔兴安），严格排除朝鲜半岛、日本列岛、苏联远东与华北关内。
    private static func isProvinceInManchuriaGeo(_ r: JS, province p: JS) -> Bool {
        guard let scId = r.regimes.historicalScenarioId.optionalString,
              let sc = HistoricalScenarios.scenario(id: scId) else { return false }
        let scale = max(0.001, r.scale.optionalNumber ?? (1000.0 / 1600.0))
        let w = max(1.0, r.world.width.optionalNumber ?? (1000.0 / scale))
        let h = max(1.0, r.world.height.optionalNumber ?? (w * 9.0 / 16.0))
        let geo = HistoricalBasemaps.unproject(
            x: p.center.x.asNumber / scale,
            y: p.center.y.asNumber / scale,
            region: sc.region,
            width: w,
            height: h
        )
        let lon = geo.lon, lat = geo.lat
        // 严格框定东北四省 + 呼伦贝尔（lon 115.4..135.1, lat 38.5..53.7）
        guard lon >= 115.4 && lon <= 135.1 && lat >= 38.5 && lat <= 53.7 else { return false }
        // 严格排除日本列岛（lon > 129.6 且 lat < 45.8 日本海以东）
        if lon > 134.9 { return false }
        // 严格排除朝鲜半岛（鸭绿江/图们江以南）
        if lon >= 124.45 && lat < 40.35 { return false }
        if lon >= 126.2 && lat < 41.35 { return false }
        if lon >= 128.8 && lat < 42.35 { return false }
        // 严格排除俄滨海边疆区东侧沿海（乌苏里江以东）
        if lon > 131.3 && lat < 45.0 { return false }
        // 严格排除华北关内（山海关/长城以南：北平/天津/唐山/河北腹地）
        if lon < 119.6 && lat < 40.45 { return false }
        if lon < 116.8 && lat < 41.2 { return false }
        return true
    }

    /// v17.4.0 / v38.4.3 彻底重构真实傀儡建国（含整区建国，彻底解决伪满洲国画不满整个东北）：
    /// 1. 对 `manchukuo` 或 `regionTag == "manchuria"` 启用地理全境包络，一次性选中整个东北（辽吉黑热河兴安）100% 全部州郡，零空洞、零残缺；
    /// 2. 严格排除宗主国首都、日本本土与朝鲜半岛，绝不误割他国领土；
    /// 3. 强制确保首州含城池（满足 `Founding.foundState` 首都校验）；
    /// 4. 绝不令宗主国与源国异常停战，新傀儡自动继承宗主国对源国及同战区敌国的战争状态！
    @discardableResult
    private static func createHistoricalPuppetState(
        _ r: JS,
        overlord: String,
        source: String,
        newSpecId: String,
        name: String,
        color: String,
        capitalHint: String,
        percent: Int,
        regionTag: String = "",
        rulerName: String,
        rulerTitle: String,
        reason: String
    ) -> String? {
        // 若该傀儡政权已存在且存活，则仅为其补充领土与维持附庸关系，不重复建国
        if let existingId = nationId(r, specId: newSpecId), Vassals.alive(r, existingId) {
            if Vassals.alive(r, source) && source != existingId {
                cedeRegionProvinces(r, from: source, to: existingId, hint: capitalHint, count: 3)
            }
            if Vassals.overlord(r, existingId) == nil {
                makeHistoricalVassal(r, overlord: overlord, vassal: existingId, tributeRate: 0.22)
            }
            return existingId
        }

        let allProvs = r.world.provinces.asArray
        let allCities = r.world.cities.asArray
        let provHasCity = Set(allCities.compactMap(\.provinceId.optionalString))
        let overlordCapId = r.world.nations.asArray.first(where: { $0.id.asString == overlord })?.capitalId.optionalString
        let overlordCapProv = overlordCapId.flatMap { cid in allCities.first(where: { $0.id.asString == cid })?.provinceId.optionalString }
        let sourceProvs = allProvs.filter { $0.controller.optionalString == source }
        let sourceCapId = r.world.nations.asArray.first(where: { $0.id.asString == source })?.capitalId.optionalString
        let sourceCapProv = sourceCapId.flatMap { cid in allCities.first(where: { $0.id.asString == cid })?.provinceId.optionalString }

        // 定位地理锚点（长春/沈阳/哈尔滨/维希/布拉迪斯拉发等）
        let hints = capitalHint.split(separator: "/").map(String.init).filter { !$0.isEmpty }
        var anchor: JS? = nil
        for h in hints {
            if let hit = allProvs.first(where: { p in
                let ctrl = p.controller.optionalString ?? ""
                let legal = p.legalOwner.optionalString ?? ""
                guard ctrl == overlord || ctrl == source || legal == source else { return false }
                let pn = p.name.optionalString ?? ""
                if pn.contains(h) { return true }
                let pid = p.id.asString
                return allCities.contains { $0.provinceId.asString == pid && ($0.name.optionalString ?? "").contains(h) }
            }) {
                anchor = hit
                break
            }
        }

        let initOwnerObj = r.regimes.isNull ? JS.null : r.regimes.initialProvOwner
        let historicalNortheastKeywords: [String] = [
            "长春", "新京", "沈阳", "奉天", "哈尔滨", "吉林", "锦州", "齐齐哈尔", "牡丹江", "佳木斯",
            "安东", "丹东", "四平", "抚顺", "通辽", "承德", "辽阳", "营口", "黑河", "绥化", "白城",
            "延吉", "海拉尔", "满洲里", "赤峰", "朝阳", "阜新", "本溪", "鞍山", "铁岭", "葫芦岛",
            "盘锦", "通化", "辽源", "白山", "松原", "大庆", "伊春", "鹤岗", "双鸭山", "鸡西", "七台河",
            "漠河", "敦化", "珲春", "图们", "梅河口", "公主岭", "扎兰屯", "牙克石", "乌兰浩特",
            "海城", "开原", "瓦房店", "庄河", "凌源", "北安", "嫩江", "富锦", "绥芬河", "大连", "旅大"
        ]
        let isManchukuo = (newSpecId == "manchukuo" || regionTag == "manchuria")
        let fullRegionTakeover = isManchukuo || percent >= 95

        let occupiedFromSource = allProvs.filter { p in
            let pid = p.id.asString
            guard pid != overlordCapProv else { return false }
            let ctrl = p.controller.optionalString ?? ""
            let isOverlordHeld = (ctrl == overlord)
            let isSourceHeld = (ctrl == source)
            guard isOverlordHeld || (isManchukuo && isSourceHeld) else { return false }
            if isManchukuo {
                // 伪满洲国：精确地理东北全境包络优先，绝不漏掉任何东北一州，绝不误割朝鲜/日本/关内！
                if isProvinceInManchuriaGeo(r, province: p) { return true }
                let pn = p.name.optionalString ?? ""
                if historicalNortheastKeywords.contains(where: { pn.contains($0) }) { return true }
                return false
            }
            if p.legalOwner.optionalString == source { return true }
            if !initOwnerObj.isNull && initOwnerObj[pid].optionalString == source { return true }
            return false
        }
        let overlordNonCap = allProvs.filter {
            $0.controller.optionalString == overlord && $0.id.optionalString != overlordCapProv
        }
        let sourceNonCap = sourceProvs.filter { $0.id.optionalString != sourceCapProv }

        var combinedPool = [JS]()
        var seenPids = Set<String>()
        func addToPool(_ list: [JS]) {
            for p in list where seenPids.insert(p.id.asString).inserted {
                combinedPool.append(p)
            }
        }
        addToPool(occupiedFromSource)
        if let anchor, anchor.id.optionalString != overlordCapProv {
            let aCtrl = anchor.controller.optionalString ?? ""
            if aCtrl == overlord || (aCtrl == source && (isManchukuo || sourceProvs.count >= 2)) {
                addToPool([anchor])
            }
        }
        if !isManchukuo && combinedPool.count < 3 {
            if sourceProvs.count >= 2 {
                addToPool(sourceNonCap)
            }
        }
        if combinedPool.isEmpty {
            if let anchor {
                let ax = anchor.center.x.asNumber, ay = anchor.center.y.asNumber
                let nearOverlord = overlordNonCap.filter { hypot($0.center.x.asNumber - ax, $0.center.y.asNumber - ay) < 220.0 }
                addToPool(nearOverlord.isEmpty ? overlordNonCap : nearOverlord)
            } else {
                addToPool(overlordNonCap)
            }
        }
        guard !combinedPool.isEmpty else { return nil }

        let refX: Double
        let refY: Double
        if let anchor {
            refX = anchor.center.x.asNumber
            refY = anchor.center.y.asNumber
        } else {
            refX = combinedPool.reduce(0.0) { $0 + $1.center.x.asNumber } / Double(combinedPool.count)
            refY = combinedPool.reduce(0.0) { $0 + $1.center.y.asNumber } / Double(combinedPool.count)
        }

        // 排序：1) 含城池且命中锚点优先；2) 宗主已占领失地优先；3) 距离锚点由近及远
        let sorted = combinedPool.sorted { a, b in
            let aid = a.id.asString, bid = b.id.asString
            let aHasCity = provHasCity.contains(aid), bHasCity = provHasCity.contains(bid)
            if let anchor {
                if aid == anchor.id.asString && aHasCity { return true }
                if bid == anchor.id.asString && bHasCity { return false }
            }
            let aOcc = (a.controller.optionalString == overlord && a.legalOwner.optionalString == source)
            let bOcc = (b.controller.optionalString == overlord && b.legalOwner.optionalString == source)
            if aOcc != bOcc { return aOcc }
            return hypot(a.center.x.asNumber - refX, a.center.y.asNumber - refY) < hypot(b.center.x.asNumber - refX, b.center.y.asNumber - refY)
        }

        var chosenProvs: [JS]
        if fullRegionTakeover {
            // 整区建国（如伪满洲国覆盖完整东北四省）：100% 完整移交，绝不按 75% 截断留空洞！
            chosenProvs = sorted
        } else {
            let targetBasis = max(occupiedFromSource.count, combinedPool.count)
            let desiredCount = max(2, min(sorted.count, Int((Double(targetBasis) * Double(percent) / 100.0).rounded())))
            chosenProvs = Array(sorted.prefix(max(1, desiredCount)))
        }
        // 保护源国：若源国尚有关外领土以外（如华北平津）或非整区建国，绝不因误删而留东北空洞；仅在非伪满且会误灭源国时保留 1 州
        if !isManchukuo && sourceProvs.count >= 2 {
            let sourceChosen = chosenProvs.filter { $0.controller.optionalString == source }
            if sourceChosen.count >= sourceProvs.count {
                if let keepOne = sourceChosen.last {
                    chosenProvs.removeAll { $0.id.asString == keepOne.id.asString }
                }
            }
        } else if isManchukuo && sourceProvs.count >= 2 {
            // 东北军若仍保有华北（北平/天津等非东北州），东北全境 100% 移交伪满；仅当东北军无任何关内领土且仍有残部时也保证东北 100% 完整划归伪满（不留残洞）
            let guanneiHeld = sourceProvs.filter { !isProvinceInManchuriaGeo(r, province: $0) }
            if !guanneiHeld.isEmpty {
                // 关内仍在，东北 100% 划出无须克扣一格！
            }
        }
        // 绝对保障：所选州列表必须至少包含 1 个拥有真实城池的州放在首位，否则 Founding.foundState 会静默返回空对象！
        if !chosenProvs.contains(where: { provHasCity.contains($0.id.asString) }) {
            if let withCity = sorted.first(where: { provHasCity.contains($0.id.asString) })
                ?? overlordNonCap.first(where: { provHasCity.contains($0.id.asString) }) {
                chosenProvs.insert(withCity, at: 0)
            }
        } else if let firstCityIdx = chosenProvs.firstIndex(where: { provHasCity.contains($0.id.asString) }), firstCityIdx > 0 {
            let capProv = chosenProvs.remove(at: firstCityIdx)
            chosenProvs.insert(capProv, at: 0)
        }
        guard !chosenProvs.isEmpty else { return nil }

        // 以宗主国（或仍存活源国）作为建国母体，并先统一划拨控制权与法理权，确保 Founding.foundState 100% 合法建国！
        let parentId = Vassals.alive(r, overlord) ? overlord : source
        for p in chosenProvs {
            p.controller = JS(parentId)
            p.legalOwner = JS(parentId)
        }
        let provIds = chosenProvs.map(\.id.asString)

        let created = Founding.foundState(r, parent: parentId, provinces: provIds, reason: reason, family: nil)
        guard let newNid = created.nationId.optionalString ?? created.id.optionalString, !newNid.isEmpty else { return nil }

        // 同步全部划入州郡与城池归属、明确首都标志（彻底消除城池归属错位与地图刷新延迟 #100）
        let takenSet = Set(provIds)
        for p in chosenProvs {
            p.controller = JS(newNid)
            p.legalOwner = JS(newNid)
        }
        let newCapId = r.world.nations.asArray.first(where: { $0.id.asString == newNid })?.capitalId.optionalString
        for c in r.world.cities.asArray where takenSet.contains(c.provinceId.asString) {
            c.nationId = JS(newNid)
            c.isCapital = JS(c.id.optionalString == newCapId)
        }

        // 写入精准史实国名、国色、政体、现代政权体制与执政官姓名
        if let nat = r.world.nations.asArray.first(where: { $0.id.asString == newNid }) {
            nat.name = JS(name)
            if color.hasPrefix("#") && color.count == 7 { nat.color = JS(color) }
        }
        if !r.civilization.isNull && !r.civilization.nations[newNid].isNull {
            let era = HistoricalEra.current(r)
            let puppetPolity = era.isModernEra ? (rulerTitle.contains("皇") || rulerTitle.contains("执政") || rulerTitle.contains("王") ? "Kingdom" : "Republic") : "Kingdom"
            r.civilization.nations[newNid].polity = JS(puppetPolity)
            r.civilization.nations[newNid].name.value = JS(name)
            r.civilization.nations[newNid].name.custom = JS(name)
        }
        let b = Regimes.book(r, newNid)
        b.style = JS(HistoricalEra.current(r).isModernEra ? "junta" : "regency")
        b.parties = .null
        if !rulerName.isEmpty {
            let rulerId = r.people.nations[newNid].leaderId.safeOptionalInt ?? 0
            if rulerId > 0, let person = People.person(r, rulerId) {
                person.firstName = JS(rulerName)
                person.lastName = JS("")
                if person.identity.isNull { person.identity = .object() }
                person.identity.name = JS(rulerName)
                person.identity.given = JS(rulerName)
                person.identity.house = JS("")
                for role in person.roles.asArray where role.roleType.optionalString == "NationalLeader" {
                    role.title = JS(rulerTitle)
                }
            }
            if rulerId > 0, !r.people.persons[String(rulerId)].isNull {
                r.people.persons[String(rulerId)].name = JS(rulerName)
                r.people.persons[String(rulerId)].family = JS("")
            }
            if let reigns = r.chronicle.leaders[newNid].isArray ? r.chronicle.leaders[newNid].asArray : nil, let last = reigns.last {
                last.name = JS(rulerName)
                last.regnalName = JS(rulerName)
            }
        }

        // 注册历史剧本 specId 映射与初始州数
        if r.regimes.historicalSpecToNation.isNull { r.regimes.historicalSpecToNation = .object() }
        if r.regimes.historicalSpecIds.isNull { r.regimes.historicalSpecIds = .object() }
        r.regimes.historicalSpecToNation[newSpecId] = JS(newNid)
        r.regimes.historicalSpecIds[newNid] = JS(newSpecId)
        if !r.regimes.initialProvCounts.isNull {
            r.regimes.initialProvCounts[newNid] = JS(provIds.count)
        }
        HistoricalDepthV176.ensureDistinctIdentity(r, nationId: newNid)

        // 建立宗主附庸 + 锁盟 + 驻防兵团（绝不对 overlord↔source 停战！反而让新傀儡协同宗主继续对敌作战 #075）
        forceHistoricalPeace(r, a: overlord, b: newNid)
        makeHistoricalVassal(r, overlord: overlord, vassal: newNid, tributeRate: 0.22)
        joinOrCreateHistoricalAlliance(r, leader: overlord, joiner: newNid, locked: isHistoricalRoute(r))
        // 傀儡自动继承宗主国当前对原敌国（如东北军/中国/反法同盟）的活跃战争状态
        for rel in r.world.statecraft.relations.asArray where rel.status.asString == "war" {
            let ra = rel.a.asString, rb = rel.b.asString
            let foe = (ra == overlord) ? rb : ((rb == overlord) ? ra : nil)
            if let foe, foe != newNid, Vassals.alive(r, foe) {
                forceHistoricalWar(r, attacker: newNid, defender: foe, callAllies: false, reason: "\(name)协同宗主作战")
            }
        }
        _ = deployHistoricalArmyAtCity(r, nationId: newNid, cityHint: capitalHint, troops: 16000, customName: "\(name)警备军")
        if !r.finance.isNull && !r.finance.nations[newNid].isNull {
            let curG = r.finance.nations[newNid].gold.optionalNumber ?? 0
            r.finance.nations[newNid].gold = JS(max(curG, 550.0))
        }
        Wars.reconcileCore(r)
        Wars.reconcileParticipants(r)
        War26.reconcileForces(r, [])
        if Naval.sea != nil { Naval.reconcileLandOwners(r) }
        DiplomacyBridge.reconcile(r)
        Vassals.bump(r.world)
        return newNid
    }

    /// 按历史地名关键词优先割让指定区域的州郡（例如割让热河/察哈尔、苏台德、阿尔萨斯、卡累利阿、克里米亚等）。
    private static func cedeRegionProvinces(_ r: JS, from: String, to: String, hint: String, count: Int) {
        let held = r.world.provinces.asArray.filter { $0.controller.optionalString == from }
        guard held.count >= 2 else { return }
        let capId = r.world.nations.asArray.first(where: { $0.id.asString == from })?.capitalId.optionalString
        let capProvId = capId.flatMap { cid in r.world.cities.asArray.first(where: { $0.id.asString == cid })?.provinceId.optionalString }
        let nonCap = held.filter { $0.id.optionalString != capProvId }
        guard !nonCap.isEmpty else { return }

        let hints = hint.split(separator: "/").map(String.init).filter { !$0.isEmpty }
        var anchor: JS? = nil
        for h in hints {
            if let hit = nonCap.first(where: { p in
                if (p.name.optionalString ?? "").contains(h) { return true }
                let pid = p.id.asString
                return r.world.cities.asArray.contains { $0.provinceId.asString == pid && ($0.name.optionalString ?? "").contains(h) }
            }) {
                anchor = hit
                break
            }
        }
        let toProvs = r.world.provinces.asArray.filter { $0.controller.optionalString == to }
        let refX = anchor?.center.x.asNumber ?? (toProvs.isEmpty ? 0 : toProvs.reduce(0.0) { $0 + $1.center.x.asNumber } / Double(toProvs.count))
        let refY = anchor?.center.y.asNumber ?? (toProvs.isEmpty ? 0 : toProvs.reduce(0.0) { $0 + $1.center.y.asNumber } / Double(toProvs.count))

        let take = max(1, min(nonCap.count, count))
        let sorted = nonCap.sorted { a, b in
            if let anchor {
                if a.id.asString == anchor.id.asString { return true }
                if b.id.asString == anchor.id.asString { return false }
            }
            return hypot(a.center.x.asNumber - refX, a.center.y.asNumber - refY) < hypot(b.center.x.asNumber - refX, b.center.y.asNumber - refY)
        }
        var cededIds = Set<String>()
        for p in sorted.prefix(take) {
            p.controller = JS(to)
            p.legalOwner = JS(to)
            cededIds.insert(p.id.asString)
        }
        if !cededIds.isEmpty {
            for c in r.world.cities.asArray where cededIds.contains(c.provinceId.asString) {
                c.nationId = JS(to)
                c.isCapital = JS(false)
            }
            War26.reconcileForces(r, [])
            if Naval.sea != nil { Naval.reconcileLandOwners(r) }
            DiplomacyBridge.reconcile(r)
        }
    }

    /// 强化指定国家边境与都城的真实防御工事等级（反映马奇诺/齐格菲/大西洋壁垒/曼纳海姆/长城抗战防线）。
    private static func fortifyBorderProvinces(_ r: JS, nationId nid: String, level: Int) {
        guard !r.upperCombat.isNull, !r.upperCombat.provinces.isNull else { return }
        let capPid = Rebellion.capitalProvince(r, nid)
        let owned = r.world.provinces.asArray.filter { $0.controller.optionalString == nid }
        let ownerByPid = Dictionary(uniqueKeysWithValues: r.world.provinces.asArray.map { ($0.id.asString, $0.controller.optionalString ?? "") })
        var fortified = 0
        for p in owned {
            let pid = p.id.asString
            let isBorder = p.neighbors.asArray.contains { (ownerByPid[$0.asString] ?? nid) != nid }
            if pid == capPid || isBorder {
                let row = r.upperCombat.provinces[pid]
                if !row.isNull {
                    let cur = row.storedDefense.optionalNumber ?? 1.0
                    row.storedDefense = JS(max(cur, Double(level)))
                    fortified += 1
                    if fortified >= 10 { break }
                }
            }
        }
    }

    /// v38.4.6 定向历史防线修筑（如马奇诺防线只修在法德边界阿尔萨斯-洛林，法比边界保持轻防！）：
    /// 精准定位 `nationId` 实控州中面向 `facingNationId` 的所有接壤州 + 命中 `cityHints` 的要塞城池，提升防御至 `level`。
    public static func fortifyBorderFacing(
        _ r: JS,
        nationId nid: String,
        facingNationId: String?,
        cityHints: [String],
        level: Int
    ) {
        guard !r.upperCombat.isNull, !r.upperCombat.provinces.isNull else { return }
        let allProvs = r.world.provinces.asArray
        let owned = allProvs.filter { $0.controller.optionalString == nid }
        guard !owned.isEmpty else { return }
        let ownerByPid = Dictionary(uniqueKeysWithValues: allProvs.map { ($0.id.asString, $0.controller.optionalString ?? "") })
        var cityNamesByPid = [String: [String]]()
        for c in r.world.cities.asArray {
            if let pid = c.provinceId.optionalString, let nm = c.name.optionalString {
                cityNamesByPid[pid, default: []].append(nm)
            }
        }
        var targets = [JS]()
        for p in owned {
            let pid = p.id.asString
            let facesTarget = facingNationId.map { fId in
                p.neighbors.asArray.contains { ownerByPid[$0.asString] == fId }
            } ?? false
            let pn = p.name.optionalString ?? ""
            let matchesHint = !cityHints.isEmpty && cityHints.contains { h in
                pn.contains(h) || (cityNamesByPid[pid]?.contains(where: { $0.contains(h) }) == true)
            }
            if facesTarget || matchesHint {
                targets.append(p)
            }
        }
        for p in targets {
            let pid = p.id.asString
            let row = r.upperCombat.provinces[pid]
            if !row.isNull {
                let cur = row.storedDefense.optionalNumber ?? 1.0
                row.storedDefense = JS(max(cur, Double(level)))
            }
        }
    }

    static func forceHistoricalPeace(_ r: JS, a: String, b: String) {
        if let rel = Wars.relation(r, a, b), rel.status.asString == "war" {
            rel.status = JS("peace")
            rel.sinceDay = r.world.day.clone()
            rel.truceUntilDay = JS(r.world.day.asInt + 30)
        }
        // v11.0.0 完整关闭双方涉事战役、围城与接触，杜绝停战次日幽灵交火！
        let sa = Wars.stateNumber(r, a), sb = Wars.stateNumber(r, b)
        if !r.nativeWars.isNull && !r.nativeWars.campaigns.isNull {
            for c in r.nativeWars.campaigns.asArray where c.endedTick.isNull {
                let parts = c.participants.asArray.map(\.stateId.asInt)
                if parts.contains(sa) && parts.contains(sb) && parts.count <= 2 {
                    c.endedTick = r.clock.tick.clone()
                    c.endReason = JS("historical-peace")
                }
            }
            Vassals.bump(r.nativeWars)
        }
        if !r.warfare.isNull && !r.warfare.campaigns.isNull {
            for c in r.warfare.campaigns.asArray where c.endedDay.isNull {
                let ca = c.attacker.optionalString ?? "", cb = c.defender.optionalString ?? ""
                if (ca == a && cb == b) || (ca == b && cb == a) {
                    c.endedDay = r.world.day.clone()
                }
            }
        }
        if !r.occupation.isNull && !r.occupation.sieges.isNull {
            let kept = r.occupation.sieges.asArray.filter { s in
                let att = s.attacker.optionalString ?? "", ctl = s.controller.optionalString ?? ""
                return !((att == a && ctl == b) || (att == b && ctl == a))
            }
            r.occupation.sieges = .array(kept)
        }
        War26.reconcileForces(r, [])
        DiplomacyBridge.reconcile(r)
    }

    private static func joinOrCreateHistoricalAlliance(_ r: JS, leader: String, joiner: String, locked: Bool) {
        guard leader != joiner else { return }
        // v11.0.0 入新盟前必须先退出旧同盟，杜绝一国同时横跨轴心/同盟两大敌对阵营！
        if let oldAl = Vassals.allianceOf(r, joiner) {
            if oldAl.members.asArray.contains(where: { $0.asString == leader }) {
                if locked { oldAl.unbreakable = JS(true) }
                return
            }
            let remaining = oldAl.members.asArray.filter { $0.asString != joiner }
            if remaining.count < 2 {
                oldAl.endedTick = r.clock.tick.clone()
            } else {
                oldAl.members = .array(remaining)
            }
            Vassals.bump(r.alliances)
        }
        if let al = Vassals.allianceOf(r, leader) {
            if !al.members.asArray.contains(where: { $0.asString == joiner }) {
                al.members.push(JS(joiner))
                if locked { al.unbreakable = JS(true) }
                Vassals.bump(r.alliances)
            }
            return
        }
        if r.alliances.isNull {
            let a = JS.object()
            a.version = JS(1); a.revision = JS(0); a.nextId = JS(1); a.enabled = JS(true)
            a.originTime = r.life.gameTime.clone(); a.originTick = r.clock.tick.clone()
            a.records = .array(); a.lastAction = .object()
            r.alliances = a
        }
        let nextId = r.alliances.nextId.asNumber
        r.alliances.nextId = JS(nextId + 1)
        let rec = JS.object()
        rec.id = JS(nextId)
        rec.name = JS("\(Vassals.name(r, leader))历史同盟")
        rec.founders = .array([JS(leader), JS(joiner)])
        rec.members = .array([JS(leader), JS(joiner)])
        rec.startedTime = r.life.gameTime.clone()
        rec.joinedTime = JS(-100)
        rec.startedTick = r.clock.tick.clone()
        rec.endedTick = .null
        rec.unbreakable = JS(locked)
        r.alliances.records.push(rec)
        Vassals.bump(r.alliances)
    }
}
