import Foundation

/// v21.0.0（M2-02）深度历史事件引擎 v2：
/// 1. **全库 435+ 历史事件 DAG 静态校验器（`validateCatalog`）**：
///    - 全面静态扫描重复 ID、无效剧本引用、无效国家/傀儡引用、悬空前置/互斥事件引用、有向环路（三色 DFS 精确报环路径）、
///      失效国家精神 ID、无历史默认抉择与时间窗倒挂，作为 CI 硬门禁保障全事件图零死链零死锁；
/// 2. **外部 JSON 脚本化事件热更引擎（`ExternalEventPack` / `loadExternalEventPack`）**：
///    - 支持云端热更包或工坊自制剧本按纯 JSON 声明多分支历史事件、全部 14 类嵌套形势条件（含 `anyOf`/`allOf`）与全套算子；
///    - 加载前强制通过完整 DAG 校验，含环路或非法定义时原子拒绝绝不污染线上运行库。
extension HistoricalEvents {

    // MARK: - 1. 静态 DAG 校验模型

    public struct ValidationIssue: Codable, Equatable, Sendable {
        public enum Severity: String, Codable, Sendable {
            case error
            case warning
        }
        public let severity: Severity
        public let eventId: String
        public let code: String
        public let message: String

        public init(severity: Severity, eventId: String, code: String, message: String) {
            self.severity = severity
            self.eventId = eventId
            self.code = code
            self.message = message
        }
    }

    public struct CatalogValidationReport: Codable, Equatable, Sendable {
        public let totalEvents: Int
        public let chronicleCount: Int
        public let situationCount: Int
        public let causalCount: Int
        public let maxDagDepth: Int
        public let perScenarioCounts: [String: Int]
        public let issues: [ValidationIssue]

        public var errors: [ValidationIssue] { issues.filter { $0.severity == .error } }
        public var warnings: [ValidationIssue] { issues.filter { $0.severity == .warning } }
        public var isValid: Bool { errors.isEmpty }
    }

    /// 递归提取条件树中全部引用的事件 ID（区分正向依赖 `eventFired` 与互斥 `eventNotFired`）与国家 specId。
    static func collectConditionRefs(
        _ cond: EventCondition,
        firedDeps: inout [String],
        allEventRefs: inout [String],
        specRefs: inout [String]
    ) {
        switch cond {
        case let .controlsCity(specId, _, _):
            specRefs.append(specId)
        case let .occupiedRatio(atk, vic, _):
            specRefs.append(atk); specRefs.append(vic)
        case let .armyNearCity(specId, _, _):
            specRefs.append(specId)
        case let .provinceCountAtLeast(specId, _):
            specRefs.append(specId)
        case let .provinceCountAtMost(specId, _):
            specRefs.append(specId)
        case let .atWar(a, b):
            specRefs.append(a); specRefs.append(b)
        case let .atPeace(a, b):
            specRefs.append(a); specRefs.append(b)
        case let .eventFired(eid):
            firedDeps.append(eid)
            allEventRefs.append(eid)
        case let .eventNotFired(eid):
            allEventRefs.append(eid)
        case let .nationAlive(specId), let .participant(specId, _, _):
            specRefs.append(specId)
        case let .nationDead(specId):
            specRefs.append(specId)
        case let .minWarExhaustion(specId, _):
            specRefs.append(specId)
        case .seasonMonths:
            break
        case let .anyOf(subs):
            for s in subs { collectConditionRefs(s, firedDeps: &firedDeps, allEventRefs: &allEventRefs, specRefs: &specRefs) }
        case let .allOf(subs):
            for s in subs { collectConditionRefs(s, firedDeps: &firedDeps, allEventRefs: &allEventRefs, specRefs: &specRefs) }
        }
    }

    /// 对指定事件目录（默认当前激活的全量目录）执行全量静态与 DAG 环路校验。
    public static func validateCatalog(events: [EventSpec]? = nil) -> CatalogValidationReport {
        let list = events ?? allEvents
        var issues = [ValidationIssue]()
        let officialScenarioMap = Dictionary(
            uniqueKeysWithValues: HistoricalScenarios.allScenarios.map { ($0.id, Set($0.nations.map(\.id))) }
        )
        // 允许事件运行期动态创建的史实傀儡/分裂政权 specId
        let runtimeDynamicSpecs: Set<String> = [
            "manchukuo", "vichy", "free_france", "slovakia", "croatia", "poland_gg",
            "wang_nanjing", "east_germany", "west_germany", "north_korea", "south_korea",
            "north_vietnam", "south_vietnam", "mengjiang", "rsi_italy", "prc", "roc"
        ]

        var seenIds = Set<String>()
        var byId = [String: EventSpec](minimumCapacity: list.count)
        var perScenario = [String: Int]()
        var chronicleCount = 0, situationCount = 0, causalCount = 0
        var depsByEvent = [String: [String]]()

        for ev in list {
            if !seenIds.insert(ev.id).inserted {
                issues.append(ValidationIssue(severity: .error, eventId: ev.id, code: "duplicate_id", message: "重复事件 ID：\(ev.id)"))
            } else {
                byId[ev.id] = ev
            }
            switch ev.inferredTriggerKind {
            case .chronicle: chronicleCount += 1
            case .situation: situationCount += 1
            case .causal: causalCount += 1
            }
            for sid in ev.scenarioIds {
                perScenario[sid, default: 0] += 1
                if officialScenarioMap[sid] == nil {
                    issues.append(ValidationIssue(severity: .warning, eventId: ev.id, code: "unknown_scenario", message: "未在官方剧本表中的剧本 ID：\(sid)"))
                }
            }
        }

        // 第二遍：校验引用、抉择、国家精神与时间窗，并构建 DAG 邻接表
        for ev in list {
            if ev.choices.isEmpty {
                issues.append(ValidationIssue(severity: .error, eventId: ev.id, code: "empty_choices", message: "事件缺少可选分支"))
            } else if !ev.choices.contains(where: \.isHistorical) {
                issues.append(ValidationIssue(severity: .warning, eventId: ev.id, code: "no_historical_choice", message: "事件缺少默认史实分支（isHistorical=true）"))
            }
            if let day = ev.triggerDay, !(1...DiplomacyCalendar.monthLength(ev.triggerYear, ev.triggerMonth)).contains(day) {
                issues.append(ValidationIssue(severity: .error, eventId: ev.id, code: "invalid_day", message: "事件日期不存在"))
            }
            if ev.requiresHistoricalChoice && ev.requiresEvent == nil {
                issues.append(ValidationIssue(severity: .error, eventId: ev.id, code: "missing_branch", message: "缺少抉择前件"))
            }
            if let maxY = ev.maxYear, maxY < ev.triggerYear {
                issues.append(ValidationIssue(severity: .error, eventId: ev.id, code: "inverted_year_window", message: "过期年份 \(maxY) 早于触发年份 \(ev.triggerYear)"))
            }

            var firedDeps = [String]()
            var allRefs = [String]()
            var specRefs = [String]()
            if let req = ev.requiresEvent { firedDeps.append(req); allRefs.append(req) }
            if let forb = ev.forbidsEvent { allRefs.append(forb) }
            if let (wa, wb) = ev.requireAtWar { specRefs.append(wa); specRefs.append(wb) }
            if let (pa, pb) = ev.requireAtPeace { specRefs.append(pa); specRefs.append(pb) }
            for c in ev.conditions {
                collectConditionRefs(c, firedDeps: &firedDeps, allEventRefs: &allRefs, specRefs: &specRefs)
            }
            var obsoleteFired = [String]()
            for c in ev.obsoleteIf {
                collectConditionRefs(c, firedDeps: &obsoleteFired, allEventRefs: &allRefs, specRefs: &specRefs)
            }
            depsByEvent[ev.id] = firedDeps

            for ref in allRefs where byId[ref] == nil {
                issues.append(ValidationIssue(severity: .error, eventId: ev.id, code: "dangling_event_ref", message: "引用了不存在的事件 ID：\(ref)"))
            }

            // 校验国家精神 ID 与基本算子合法性
            for ch in ev.choices where !ch.effectCode.isEmpty && ch.effectCode != "ack" {
                for clause in ch.effectCode.split(separator: "|") {
                    let parts = clause.split(separator: ":").map(String.init)
                    guard let op = parts.first else { continue }
                    if (op == "spirit" || op == "remove_spirit") && parts.count >= 3 {
                        let spiritId = parts[2]
                        if NationalSpirits.byId[spiritId] == nil {
                            issues.append(ValidationIssue(severity: .error, eventId: ev.id, code: "unknown_spirit", message: "引用了不存在的国家精神 ID：\(spiritId)"))
                        }
                    }
                }
            }

            // A shared event must resolve its participants in each theater separately.
            for sid in ev.scenarioIds.sorted() {
                guard let states = officialScenarioMap[sid] else { continue }
                let valid = states.union(runtimeDynamicSpecs)
                if !ev.actorSpecId.isEmpty && !valid.contains(ev.actorSpecId) {
                    issues.append(ValidationIssue(severity: .warning, eventId: ev.id, code: "unknown_actor", message: "\(sid) 缺少主导势力 \(ev.actorSpecId)"))
                }
                if let tid = ev.targetSpecId, !tid.isEmpty && !valid.contains(tid) {
                    issues.append(ValidationIssue(severity: .warning, eventId: ev.id, code: "unknown_target", message: "\(sid) 缺少目标势力 \(tid)"))
                }
                for spec in Set(specRefs).sorted() where !spec.isEmpty && spec != "*" && !valid.contains(spec) {
                    issues.append(ValidationIssue(severity: .warning, eventId: ev.id, code: "unknown_condition_nation", message: "\(sid) 的条件引用了未入场的势力 \(spec)"))
                }
            }
        }

        // 第三遍：三色 DFS 检测 DAG 环路并计算最大因果链深度
        var color = [String: UInt8](minimumCapacity: byId.count) // 0=未访问, 1=访问中, 2=已完成
        var depthMemo = [String: Int](minimumCapacity: byId.count)
        var maxDepth = 0

        func dfs(_ u: String, stack: inout [String]) -> Int {
            if let d = depthMemo[u] { return d }
            color[u] = 1
            stack.append(u)
            var best = 0
            for dep in (depsByEvent[u] ?? []) where byId[dep] != nil {
                let c = color[dep] ?? 0
                if c == 1 {
                    let cycStart = stack.firstIndex(of: dep) ?? 0
                    let path = (stack[cycStart...] + [dep]).joined(separator: " -> ")
                    issues.append(ValidationIssue(severity: .error, eventId: u, code: "dag_cycle", message: "检测到历史事件前置依赖环路：\(path)"))
                } else {
                    best = max(best, 1 + dfs(dep, stack: &stack))
                }
            }
            stack.removeLast()
            color[u] = 2
            depthMemo[u] = best
            return best
        }

        for id in byId.keys.sorted() where (color[id] ?? 0) == 0 {
            var stack = [String]()
            let d = dfs(id, stack: &stack)
            if d > maxDepth { maxDepth = d }
        }

        return CatalogValidationReport(
            totalEvents: list.count,
            chronicleCount: chronicleCount,
            situationCount: situationCount,
            causalCount: causalCount,
            maxDagDepth: maxDepth,
            perScenarioCounts: perScenario,
            issues: issues
        )
    }

    // MARK: - 2. 外部 JSON 脚本化事件热更引擎

    public struct ExternalConditionNode: Codable, Equatable, Sendable {
        public let type: String
        public let specId: String?
        public let otherSpecId: String?
        public let keywords: [String]?
        public let minMatches: Int?
        public let minRatio: Double?
        public let maxHops: Int?
        public let count: Int?
        public let eventId: String?
        public let threshold: Double?
        public let months: [Int]?
        public let children: [ExternalConditionNode]?
        public let personName: String?

        public init(
            type: String,
            specId: String? = nil,
            otherSpecId: String? = nil,
            keywords: [String]? = nil,
            minMatches: Int? = nil,
            minRatio: Double? = nil,
            maxHops: Int? = nil,
            count: Int? = nil,
            eventId: String? = nil,
            threshold: Double? = nil,
            months: [Int]? = nil,
            children: [ExternalConditionNode]? = nil,
            personName: String? = nil
        ) {
            self.type = type
            self.specId = specId
            self.otherSpecId = otherSpecId
            self.keywords = keywords
            self.minMatches = minMatches
            self.minRatio = minRatio
            self.maxHops = maxHops
            self.count = count
            self.eventId = eventId
            self.threshold = threshold
            self.months = months
            self.children = children
            self.personName = personName
        }

        public func toEventCondition() -> EventCondition? {
            switch type {
            case "controlsCity":
                guard let s = specId, let kws = keywords, !kws.isEmpty else { return nil }
                return .controlsCity(specId: s, keywords: kws, minMatches: max(1, minMatches ?? 1))
            case "occupiedRatio":
                guard let a = specId, let v = otherSpecId, let r = minRatio else { return nil }
                return .occupiedRatio(attackerSpec: a, victimSpec: v, minRatio: max(0.01, min(1.0, r)))
            case "armyNearCity":
                guard let s = specId, let kws = keywords, !kws.isEmpty else { return nil }
                return .armyNearCity(specId: s, keywords: kws, maxHops: max(0, maxHops ?? 2))
            case "provinceCountAtLeast":
                guard let s = specId, let n = count else { return nil }
                return .provinceCountAtLeast(specId: s, minCount: max(1, n))
            case "provinceCountAtMost":
                guard let s = specId, let n = count else { return nil }
                return .provinceCountAtMost(specId: s, maxCount: max(0, n))
            case "atWar":
                guard let a = specId, let b = otherSpecId else { return nil }
                return .atWar(a, b)
            case "atPeace":
                guard let a = specId, let b = otherSpecId else { return nil }
                return .atPeace(a, b)
            case "eventFired":
                guard let eid = eventId, !eid.isEmpty else { return nil }
                return .eventFired(eid)
            case "eventNotFired":
                guard let eid = eventId, !eid.isEmpty else { return nil }
                return .eventNotFired(eid)
            case "personAlive", "leaderIs":
                guard let s = specId, !s.isEmpty,
                      let name = personName?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { return nil }
                return .participant(specId: s, name: name, leader: type == "leaderIs")
            case "nationAlive":
                guard let s = specId else { return nil }
                return .nationAlive(s)
            case "nationDead":
                guard let s = specId else { return nil }
                return .nationDead(s)
            case "minWarExhaustion":
                guard let s = specId, let t = threshold else { return nil }
                return .minWarExhaustion(specId: s, threshold: max(0.0, min(100.0, t)))
            case "seasonMonths":
                guard let ms = months, !ms.isEmpty else { return nil }
                return .seasonMonths(ms)
            case "anyOf", "allOf":
                guard let children, !children.isEmpty else { return nil }
                let subs = children.compactMap { $0.toEventCondition() }
                guard subs.count == children.count else { return nil }
                return type == "anyOf" ? .anyOf(subs) : .allOf(subs)
            default:
                return nil
            }
        }
    }

    public struct ExternalEventRule: Codable, Equatable, Sendable {
        public let id: String
        public let scenarioIds: [String]
        public let triggerYear: Int
        public let triggerMonth: Int
        public let minDay: Int
        public let title: String
        public let headline: String
        public let dateLabel: String
        public let body: String
        public let effectSummary: String
        public let illustration: String
        public let actorSpecId: String
        public let targetSpecId: String?
        public let choices: [Choice]
        public let requiresEvent: String?
        public let forbidsEvent: String?
        public let requireAtWar: [String]?
        public let requireAtPeace: [String]?
        public let minPowerRatio: Double?
        public let maxTargetControlRatio: Double?
        public let conditions: [ExternalConditionNode]?
        public let obsoleteIf: [ExternalConditionNode]?
        public let maxYear: Int?
        public let allowDeadTarget: Bool?
        public var triggerDay: Int? = nil
        public var requiresHistoricalChoice: Bool? = nil

        public func toEventSpec() -> EventSpec {
            let warPair: (String, String)? = (requireAtWar?.count ?? 0) >= 2 ? (requireAtWar![0], requireAtWar![1]) : nil
            let peacePair: (String, String)? = (requireAtPeace?.count ?? 0) >= 2 ? (requireAtPeace![0], requireAtPeace![1]) : nil
            return EventSpec(
                id: id,
                scenarioIds: Set(scenarioIds),
                triggerYear: triggerYear,
                triggerMonth: max(1, min(12, triggerMonth)),
                minDay: max(0, minDay),
                title: title,
                headline: headline,
                dateLabel: dateLabel,
                body: body,
                effectSummary: effectSummary,
                illustration: illustration.isEmpty ? "diplomacy" : illustration,
                actorSpecId: actorSpecId,
                targetSpecId: targetSpecId,
                choices: choices,
                requiresEvent: requiresEvent,
                forbidsEvent: forbidsEvent,
                requireAtWar: warPair,
                requireAtPeace: peacePair,
                minPowerRatio: minPowerRatio,
                maxTargetControlRatio: maxTargetControlRatio,
                conditions: (conditions ?? []).compactMap { $0.toEventCondition() },
                obsoleteIf: (obsoleteIf ?? []).compactMap { $0.toEventCondition() },
                maxYear: maxYear,
                allowDeadTarget: allowDeadTarget ?? false,
                triggerDay: triggerDay, requiresHistoricalChoice: requiresHistoricalChoice ?? false
            )
        }
    }

    public struct ExternalEventPack: Codable, Equatable, Sendable {
        public let packVersion: Int
        public let packId: String
        public let events: [ExternalEventRule]

        public init(packVersion: Int = 1, packId: String, events: [ExternalEventRule]) {
            self.packVersion = packVersion
            self.packId = packId
            self.events = events
        }
    }

    public struct ExternalPackLoadResult: Codable, Equatable, Sendable {
        public let ok: Bool
        public let packId: String
        public let loadedCount: Int
        public let totalCatalogCount: Int
        public let errors: [ValidationIssue]
        public let warnings: [ValidationIssue]
        public let reason: String
    }

    // 线程安全外部事件覆写仓（默认空，零热路径额外开销）
    struct ResolvedCatalog {
        let all: [EventSpec]
        let byScenario: [String: [EventSpec]]
        let byId: [String: EventSpec]
    }

    private static let catalogLock = NSLock()
    private static var externalEventOverrides: [String: EventSpec] = [:]
    private static let allBuiltinEvents: [EventSpec] = {
        var out = [EventSpec]()
        var seen = Set<String>()
        let sources = expandedEvents + HistoricalScenarios.allExpansionScenarioEvents
        out.reserveCapacity(sources.count)
        for ev in sources where seen.insert(ev.id).inserted {
            out.append(ev)
        }
        return out
    }()

    private static let builtinCatalog: ResolvedCatalog = buildCatalog(from: allBuiltinEvents)
    private static var activeCatalogCache: ResolvedCatalog? = nil

    private static func buildCatalog(from list: [EventSpec]) -> ResolvedCatalog {
        var bySc = [String: [EventSpec]]()
        var byId = [String: EventSpec](minimumCapacity: list.count)
        for ev in list { byId[ev.id] = ev }
        // Older packs published these events twice. Keep receipt IDs addressable
        // for saves. A shared ID can still be the only entry in another theater.
        let aliases: Set<String> = [
            "bailingmiao_1936", "v181_changsha_furnace_1939", "v181_hundred_regiments_1940",
            "v181_tanggu_truce_1933", "v181_dec9_movement_1935", "v181_nanjing_chongqing_1937",
            "v181_xuefeng_victory_1945"
        ]
        for ev in list {
            for sid in ev.scenarioIds {
                if sid == "china_1931", aliases.contains(ev.id), let primaryID = ev.forbidsEvent,
                   let primary = byId[primaryID], primary.scenarioIds.contains(sid),
                   primary.forbidsEvent == ev.id, primary.title == ev.title { continue }
                if sid == "ww2_asia_1941",
                   ev.id == "xiangxi_xuefeng_1945" || ev.id == "v39_w2a_west_hunan_1945",
                   let shared = byId["v181_xuefeng_victory_1945"], shared.scenarioIds.contains(sid),
                   shared.title == ev.title { continue }
                bySc[sid, default: []].append(ev)
            }
        }
        return ResolvedCatalog(all: list, byScenario: bySc, byId: byId)
    }

    static func resolvedCatalog() -> ResolvedCatalog {
        catalogLock.lock()
        let cached = activeCatalogCache
        catalogLock.unlock()
        return cached ?? builtinCatalog
    }

    public static var externalEventCount: Int {
        catalogLock.lock()
        let n = externalEventOverrides.count
        catalogLock.unlock()
        return n
    }

    public static func resetExternalEvents() {
        catalogLock.lock()
        externalEventOverrides.removeAll()
        activeCatalogCache = nil
        catalogLock.unlock()
    }

    /// 原子加载并校验外部 JSON 事件脚本包：支持热追加新事件或按 ID 热覆写现有事件，DAG 校验不通过则原子回绝。
    @discardableResult
    public static func loadExternalEventPack(jsonData: Data) -> ExternalPackLoadResult {
        guard let pack = try? JSONDecoder().decode(ExternalEventPack.self, from: jsonData) else {
            return ExternalPackLoadResult(
                ok: false, packId: "", loadedCount: 0, totalCatalogCount: allEvents.count,
                errors: [ValidationIssue(severity: .error, eventId: "", code: "decode_failed", message: "无法解析外部事件包 JSON 结构。")],
                warnings: [], reason: "外部事件包 JSON 解析失败。"
            )
        }
        return loadExternalEventPack(pack)
    }

    @discardableResult
    public static func loadExternalEventPack(_ pack: ExternalEventPack) -> ExternalPackLoadResult {
        // Removing an unknown subcondition from an AND can turn an episode
        // about a particular person into an unconditional calendar event.
        var incoming = [EventSpec]()
        incoming.reserveCapacity(pack.events.count)
        for rule in pack.events {
            let spec = rule.toEventSpec()
            // A one-sided power comparison or an unrepresentable percentage
            // cannot be evaluated and must never turn into an open gate.
            let ratios = [rule.minPowerRatio, rule.maxTargetControlRatio].compactMap { $0 }
            guard ratios.allSatisfy({ $0.isFinite && $0 >= 0 && $0 * 100 < Double(Int.max) }),
                  ratios.isEmpty || rule.targetSpecId?.isEmpty == false,
                  spec.conditions.count == (rule.conditions?.count ?? 0),
                  spec.obsoleteIf.count == (rule.obsoleteIf?.count ?? 0),
                  rule.requireAtWar == nil || spec.requireAtWar != nil,
                  rule.requireAtPeace == nil || spec.requireAtPeace != nil else {
                let issue = ValidationIssue(severity: .error, eventId: rule.id, code: "invalid_condition",
                                            message: "条件缺少参数或含有无法识别的子条件。")
                return ExternalPackLoadResult(ok: false, packId: pack.packId, loadedCount: 0,
                    totalCatalogCount: allEvents.count, errors: [issue], warnings: [], reason: issue.message)
            }
            incoming.append(spec)
        }
        // 检查入包自身是否包含重复 ID
        var incomingSeen = Set<String>()
        var dupIssues = [ValidationIssue]()
        for ev in incoming where !incomingSeen.insert(ev.id).inserted {
            dupIssues.append(ValidationIssue(severity: .error, eventId: ev.id, code: "duplicate_id", message: "外部事件包内存在重复 ID：\(ev.id)"))
        }
        if !dupIssues.isEmpty {
            return ExternalPackLoadResult(
                ok: false, packId: pack.packId, loadedCount: 0, totalCatalogCount: allEvents.count,
                errors: dupIssues, warnings: [], reason: "外部事件包内包含重复事件 ID，已拒绝加载。"
            )
        }

        catalogLock.lock()
        var mergedOverrides = externalEventOverrides
        catalogLock.unlock()
        for ev in incoming {
            mergedOverrides[ev.id] = ev
        }

        // 按内置顺序保留并覆盖同 ID，新增事件按 ID 字典序确定性追加（覆盖全部核心与资料片内置事件）
        var merged = [EventSpec]()
        merged.reserveCapacity(allBuiltinEvents.count + mergedOverrides.count)
        var consumed = Set<String>()
        for base in allBuiltinEvents {
            if let ov = mergedOverrides[base.id] {
                merged.append(ov)
                consumed.insert(base.id)
            } else {
                merged.append(base)
            }
        }
        for key in mergedOverrides.keys.sorted() where !consumed.contains(key) {
            if let ev = mergedOverrides[key] { merged.append(ev) }
        }

        let report = validateCatalog(events: merged)
        if !report.isValid {
            return ExternalPackLoadResult(
                ok: false, packId: pack.packId, loadedCount: 0, totalCatalogCount: allEvents.count,
                errors: report.errors, warnings: report.warnings,
                reason: "外部事件包未通过 DAG 静态校验（\(report.errors.count) 处致命错误），已原子回绝。"
            )
        }

        let built = buildCatalog(from: merged)
        catalogLock.lock()
        externalEventOverrides = mergedOverrides
        activeCatalogCache = built
        catalogLock.unlock()

        return ExternalPackLoadResult(
            ok: true, packId: pack.packId, loadedCount: incoming.count, totalCatalogCount: merged.count,
            errors: [], warnings: report.warnings,
            reason: "已安全载入外部事件包「\(pack.packId)」（\(incoming.count) 条，DAG 最大深度 \(report.maxDagDepth)）。"
        )
    }
}
