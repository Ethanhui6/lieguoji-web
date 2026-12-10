import Foundation

/// v39.2.1 经世济民 V2 · 模块 5：月度治国总控协调器与朝堂施政奏折生成器（Statecraft Coordinator V2）。
///
/// 核心职责：
/// 在 `SovereignAI.month(...)` 末尾统一串接「财政预算 → 均势外交 → 吏治抚绥 → 长期营建」四大闭环引擎，
/// 与「兵法天枢 V2」军事中枢实现双向数据互通（军事蓝图指引筑垒与科研，战局势能指引税率与媾和），
/// 并将通俗易懂、可读性强的中文月度施政总奏写入 `r.regimes.statecraftV2Report[nationId]`：
/// - 严格受 `UnitKinds.enabled && !r.regimes.isNull && r.regimes.enabled.isTruthy` 门禁保护，对经典 Golden 零影响；
/// - 严格确定性排序与哈希错峰，零随机抖动、零内存泄漏、O(1) 有界州郡扫描开销。
public enum StatecraftCoordinatorV2 {

    public struct StatecraftMonthlyReport: Equatable, Sendable {
        public let nationId: String
        public let monthKey: Int
        public let fiscal: FiscalBudgetAI.FiscalDecision
        public let diplomacy: GrandDiplomacyAI.DiplomacyDecision
        public let stability: DomesticStabilityAI.StabilityDecision
        public let development: LongTermDevelopmentAI.DevelopmentDecision
        public let fingerprint: UInt64
        public let memorialLines: [String]
    }

    @discardableResult
    public static func month(
        _ r: JS,
        nationId id: String,
        monthKey: Int,
        atWar: Bool,
        corruption: Double,
        destiny: Double,
        adminSkill: Int,
        militarySkill: Int,
        diplomaticSkill: Int,
        capitalPid: String?,
        addDestiny: (Double) -> Void
    ) -> StatecraftMonthlyReport? {
        guard UnitKinds.enabled, !r.regimes.isNull, r.regimes.enabled.isTruthy else { return nil }
        let landProvs = Regimes.monthLand(r, id)
        guard !landProvs.isEmpty else { return nil }

        // 1. 财政姿态、税率与急荒赈粮 + 生成净余预算包
        let fiscal = FiscalBudgetAI.evaluateAndApply(
            r,
            nationId: id,
            monthKey: monthKey,
            atWar: atWar,
            corruption: corruption,
            destiny: destiny,
            adminSkill: adminSkill,
            militarySkill: militarySkill,
            landProvs: landProvs,
            addDestiny: addDestiny
        )

        // 2. 均势合纵抗霸、多线缓敌止战与盟约维系
        let diplomacy = GrandDiplomacyAI.evaluateAndAct(
            r,
            nationId: id,
            monthKey: monthKey,
            atWar: atWar,
            diplomaticSkill: diplomaticSkill,
            provinceCount: landProvs.count
        )

        // 3. 贪腐专项稽查、新附州郡因俗抚绥与朝纲稳固
        let stability = DomesticStabilityAI.evaluateAndAct(
            r,
            nationId: id,
            monthKey: monthKey,
            atWar: atWar,
            destiny: destiny,
            adminSkill: adminSkill,
            landProvs: landProvs,
            stabilityBudget: fiscal.stabilityReliefBudget,
            addDestiny: addDestiny
        )

        // 4. 军事割点筑垒蓝图、代差军科追赶与五年州郡专精营建
        let development = LongTermDevelopmentAI.executeRoadmap(
            r,
            nationId: id,
            monthKey: monthKey,
            atWar: atWar,
            corruption: stability.corruptionAfter,
            adminSkill: adminSkill,
            militarySkill: militarySkill,
            capitalPid: capitalPid,
            landProvs: landProvs,
            infraBudget: fiscal.infraBudget,
            techBudget: fiscal.techBudget
        )

        let lines = [
            "【户部财政】\(fiscal.summaryNote)",
            "【礼部邦交】\(diplomacy.summaryNote)",
            "【吏部安民】\(stability.summaryNote)",
            "【工部营建】\(development.summaryNote)"
        ]

        let sig = "\(id)|\(monthKey)|\(fiscal.stance.rawValue)|\(fiscal.recommendedTaxKey)|\(diplomacy.doctrine.rawValue)|\(stability.focus.rawValue)|\(development.track.rawValue)|\(development.builtProvinceId ?? "")"
        let fp = MilitaryV2.fnv1a64(sig)

        // 导出结构化施政总奏供朝堂页面与诊断测试读取
        if r.regimes.statecraftV2Report.isNull { r.regimes.statecraftV2Report = .object() }
        let out = JS.object()
        out.monthKey = JS(monthKey)
        out.fiscalStance = JS(fiscal.stance.label)
        out.diplomacyDoctrine = JS(diplomacy.doctrine.label)
        out.domesticFocus = JS(stability.focus.label)
        out.developmentTrack = JS(development.track.label)
        out.fingerprint = JS(String(fp, radix: 16))
        out.memorial = .array(lines.map { JS($0) })
        r.regimes.statecraftV2Report[id] = out

        return StatecraftMonthlyReport(
            nationId: id,
            monthKey: monthKey,
            fiscal: fiscal,
            diplomacy: diplomacy,
            stability: stability,
            development: development,
            fingerprint: fp,
            memorialLines: lines
        )
    }
}
