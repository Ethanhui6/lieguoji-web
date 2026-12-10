import Foundation

/// v39.2.1 经世济民 V2 · 模块 3：吏治整肃、占领区民族抚绥与内乱预警引擎（Domestic Stability AI）。
///
/// 核心职责：
/// 让 AI 君主与内阁能够有章法地应对腐败攀升、异族新附州郡叛乱隐患与朝局动荡，
/// 杜绝大国一旦扩张便因全境死板高压而一夜四分五裂，或贪腐 85% 坐视国运崩盘的僵化表现：
/// 1. **贪腐专项稽查整肃（Targeted Anti-Corruption Audits）**：
///    - 当腐化度超过警戒线（`>= 36%`）且本季稳定预算充裕时，拨款推行廉政考课稽查，
///      依执政者政务才能真实压低 `Finance.corruption` 并适度修复国运；
/// 2. **新附与异文化州郡因地制宜抚绥策略（Adaptive Provincial Ethnic Policy）**：
///    - 扫描叛乱风险（`Rebellion.provinceChance`）及刚攻占巩固期州郡（`SiegeGarrisonEngine.snapshot`）；
///    - 战时高危叛乱州（`chance >= 18` 或巩固期）自动切换 `"autonomy"`（因俗而治暂缓激变，防止后院起火）；
///    - 和平稳定、国运充沛且吏治清明的非核心州郡逐步转为 `"assimilate"`（文教礼乐同化归心）；
///    - 严禁长期无脑 `"strict"` 压榨把可稳住的富庶省逼成死敌义军！
/// 3. **朝局政变风险监测与安抚（Coup Outlook Stabilization）**：
///    - 读取 `Regimes.coupOutlook`，在风险偏高时记录精准内政警报并投入稳定拨款安抚朝堂，稳住中枢政令畅通。
public enum DomesticStabilityAI {

    // MARK: - 1. 内政稳态决策模型

    public enum DomesticFocus: String, Codable, CaseIterable, Sendable {
        case antiCorruptionSweep = "anti_corruption"   // 整肃吏治：优先压制贪腐保税基
        case pacifyOccupiedLands = "pacify_occupied"   // 抚绥新附：安抚异族与新占州郡防民变
        case steadyCourtCoupGuard = "court_guard"      // 稳固中枢：化解朝堂政变与国运滑坡
        case culturalIntegration = "integration"       // 文教归心：和平期润物无声促进融合
        case calmGovernance = "calm_governance"        // 海晏河清：内政平稳，余力尽归民生

        public var label: String {
            switch self {
            case .antiCorruptionSweep:  return "整肃吏治"
            case .pacifyOccupiedLands:  return "抚绥新附"
            case .steadyCourtCoupGuard: return "稳固朝纲"
            case .culturalIntegration:  return "文教归心"
            case .calmGovernance:       return "海晏河清"
            }
        }
    }

    public struct StabilityDecision: Equatable, Sendable {
        public let nationId: String
        public let monthKey: Int
        public let focus: DomesticFocus
        public let corruptionBefore: Double
        public let corruptionAfter: Double
        public let highRiskProvinceCount: Int
        public let adjustedPolicyCount: Int
        public let budgetSpent: Double
        public let summaryNote: String
    }

    // MARK: - 2. 月度内政整肃与抚绥总入口

    public static func evaluateAndAct(
        _ r: JS,
        nationId id: String,
        monthKey: Int,
        atWar: Bool,
        destiny: Double,
        adminSkill: Int,
        landProvs: [JS],
        stabilityBudget: Double,
        addDestiny: (Double) -> Void
    ) -> StabilityDecision {
        let day = r.world.day.asInt
        let corrBefore = Finance.corruption(r, id)
        var corrAfter = corrBefore
        let coupRisk = Regimes.coupOutlook(r, id)
        let fin = r.finance.nations[id]
        var remainingBudget = max(0.0, stabilityBudget)
        var spent = 0.0

        // 1. 统计本国非核心新占州与高叛乱隐患州
        let rebEnabled = !r.foundings.isNull && r.foundings.enabled.isTruthy
        var highRiskCount = 0
        var occupiedCount = 0
        var adjustedPolicies = 0
        let nationCulture = r.world.nations.asArray.first(where: { $0.fieldString("id") == id })?.fieldString("culture") ?? ""

        if r.regimes.ethnicPolicy.isNull { r.regimes.ethnicPolicy = .object() }

        for prov in landProvs.prefix(40) {
            let pid = prov.id.asString
            let legal = prov.fieldString("legalOwner")
            let pCult = prov.fieldString("culture")
            let isForeign = (!legal.isEmpty && legal != id) || (!nationCulture.isEmpty && !pCult.isEmpty && pCult != nationCulture)
            if !legal.isEmpty && legal != id { occupiedCount += 1 }

            let rebPct = rebEnabled ? (Rebellion.provinceChance(r, id, pid) ?? 0) : 0
            let consolidating = SiegeGarrisonEngine.snapshot(r, provinceId: pid)?.isConsolidating(day: day) ?? false
            if rebPct >= 14 || consolidating { highRiskCount += 1 }

            guard isForeign, adjustedPolicies < 3 else { continue }
            let curPol = r.regimes.ethnicPolicy[pid].optionalString ?? "autonomy"
            let desiredPol: String
            if rebPct >= 16 || consolidating || (atWar && destiny < 52.0) {
                desiredPol = "autonomy"   // 战时与高危期因俗而治，绝不逼反后方
            } else if !atWar && rebPct <= 6 && destiny >= 58.0 && corrBefore < 42.0 && adminSkill >= 55 {
                desiredPol = "assimilate" // 盛世清明方行文教融合
            } else {
                desiredPol = (curPol == "strict") ? "autonomy" : curPol
            }
            if desiredPol != curPol {
                r.regimes.ethnicPolicy[pid] = JS(desiredPol)
                adjustedPolicies += 1
            }
        }

        // 2. 判定主攻内政焦点
        let isHighCoupRisk = coupRisk.risk >= 45
        let focus: DomesticFocus
        if isHighCoupRisk || destiny < 35.0 {
            focus = .steadyCourtCoupGuard
        } else if corrBefore >= 38.0 {
            focus = .antiCorruptionSweep
        } else if highRiskCount >= 2 {
            focus = .pacifyOccupiedLands
        } else if !atWar && occupiedCount >= 1 && destiny >= 58.0 {
            focus = .culturalIntegration
        } else {
            focus = .calmGovernance
        }

        // 3. 按冷静期执行专项反腐考课或朝堂安抚拨款（每 6 个月最多 1 次，防止数值膨胀）
        if r.regimes.stabilityV2Meta.isNull { r.regimes.stabilityV2Meta = .object() }
        let meta = r.regimes.stabilityV2Meta[id].isNull ? JS.object() : r.regimes.stabilityV2Meta[id]
        let lastAuditMonth = meta.lastAuditMonth.safeOptionalInt ?? -99

        if !fin.isNull && (monthKey - lastAuditMonth) >= 6 {
            let gold = fin.gold.optionalNumber ?? 0.0
            if focus == .antiCorruptionSweep && remainingBudget >= 95.0 && gold >= 220.0 {
                let cost = min(180.0, max(95.0, remainingBudget * 0.65))
                fin.gold = JS(max(0.0, gold - cost).rounded())
                let reduction = MilitaryV2.clamp(2.8 + Double(max(0, adminSkill - 45)) * 0.075, 2.5, 6.8)
                corrAfter = max(0.0, corrBefore - reduction)
                Finance.setCorruption(r, id, corrAfter)
                addDestiny(0.45)
                spent += cost
                remainingBudget -= cost
                meta.lastAuditMonth = JS(monthKey)
            } else if focus == .steadyCourtCoupGuard && remainingBudget >= 100.0 && gold >= 220.0 {
                let cost = min(190.0, max(100.0, remainingBudget * 0.68))
                fin.gold = JS(max(0.0, gold - cost).rounded())
                let destBoost = MilitaryV2.clamp(1.1 + Double(max(0, adminSkill - 45)) * 0.025, 1.0, 2.4)
                addDestiny(destBoost)
                spent += cost
                remainingBudget -= cost
                meta.lastAuditMonth = JS(monthKey)
            }
        }

        meta.focus = JS(focus.rawValue)
        meta.focusLabel = JS(focus.label)
        meta.highRiskCount = JS(highRiskCount)
        meta.monthKey = JS(monthKey)
        r.regimes.stabilityV2Meta[id] = meta

        let detail: String
        if corrAfter < corrBefore - 0.1 {
            detail = "推行考课稽查，吏治腐化由 \(Int(corrBefore.rounded()))% 降至 \(Int(corrAfter.rounded()))%"
        } else if spent > 0.0 {
            detail = "颁赏安抚朝野百官，稳固中枢政令与国运"
        } else if adjustedPolicies > 0 {
            detail = "调整 \(adjustedPolicies) 处新附州郡抚绥方略，化解地方民变隐患"
        } else {
            detail = highRiskCount > 0 ? "严密关注 \(highRiskCount) 处隐患州郡动向，暂保平稳" : "郡县安堵，腐化维持在 \(Int(corrBefore.rounded()))%"
        }

        return StabilityDecision(
            nationId: id,
            monthKey: monthKey,
            focus: focus,
            corruptionBefore: corrBefore,
            corruptionAfter: corrAfter,
            highRiskProvinceCount: highRiskCount,
            adjustedPolicyCount: adjustedPolicies,
            budgetSpent: spent,
            summaryNote: "\(focus.label)：\(detail)"
        )
    }
}
