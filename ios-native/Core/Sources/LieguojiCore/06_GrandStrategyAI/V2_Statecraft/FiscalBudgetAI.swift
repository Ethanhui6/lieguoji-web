import Foundation

/// v39.2.1 经世济民 V2 · 模块 1：国家财政预算与战时经济调控引擎（Fiscal Budget AI）。
///
/// 核心职责：
/// 与「兵法天枢 V2」的战时动员续航（`mobilizationV2`）与战争升级阶梯（`escalationV2`）深度闭环联动，
/// 彻底告别传统 AI「和平期也横征暴敛激起民变、打大战国库见底却仍放任轻税破产、荒年有钱不赈灾」的短视治国：
/// 1. **四大宏观财政姿态状态机（Fiscal Stance FSM）**：
///    - `peacetimeGrowth`（休养生息）：和平且国库充盈 → 优先推行轻徭薄赋，涵养人口、压低腐败与提振国运；
///    - `mobilization`（整军备战）：常规战争或国库缓冲不足 → 维持常税平衡，预留军费应急池并重点补军科与边防；
///    - `totalWar`（战时统制）：多线大战/四五级卫国血战/军费濒枯 → 果断启用重税救急筹饷，暂停非关键奢华开支；
///    - `postWarReconstruction`（战后复苏）：刚历惨烈战损、国运低迷或饥荒蔓延 → 降税减负、拨银购粮救灾安民；
/// 2. **真实税率无缝调控（`r.regimes.tax[nationId]`）**：
///    - 结合至少 3 个月的调税冷静期（防每月频繁在 light/normal/heavy 间抖动）；
/// 3. **急荒拨银赈粮（Emergency Famine Grain Relief）**：
///    - 检测本国面临饥荒或存粮严重短缺（`grain < population * 0.45`）的高人口州郡，在保障国库安全底线下拨银补粮，
///      防止饥荒连锁诱发大规模流民起义与前线补给断绝；
/// 4. **四分法月度预算包（Budget Allocation Envelope）**：
///    - 精确划出 `warChestReserve`、`infraBudget`、`techBudget` 与 `stabilityReliefBudget` 供下游治国模块按额花钱，严防爆库破产！
public enum FiscalBudgetAI {

    // MARK: - 1. 财政姿态与预算包模型

    public enum FiscalStance: String, Codable, CaseIterable, Sendable {
        case peacetimeGrowth = "peacetime_growth"
        case mobilization = "mobilization"
        case totalWar = "total_war"
        case postWarReconstruction = "post_war_reconstruction"

        public var label: String {
            switch self {
            case .peacetimeGrowth:       return "休养生息·轻赋藏富"
            case .mobilization:          return "整军备战·量入为出"
            case .totalWar:              return "战时统制·竭力筹饷"
            case .postWarReconstruction: return "战后复苏·减赋赈民"
            }
        }
    }

    public struct FiscalDecision: Equatable, Sendable {
        public let nationId: String
        public let monthKey: Int
        public let stance: FiscalStance
        public let recommendedTaxKey: String
        public let appliedTaxChange: Bool
        public let treasuryGold: Double
        public let monthlyIncome: Double
        public let runwayMonths: Double
        public let warChestReserve: Double
        public let infraBudget: Double
        public let techBudget: Double
        public let stabilityReliefBudget: Double
        public let emergencyReliefSpent: Double
        public let relievedProvinceCount: Int
        public let summaryNote: String
    }

    // MARK: - 2. 月度财政预算评估与执行总入口

    public static func evaluateAndApply(
        _ r: JS,
        nationId id: String,
        monthKey: Int,
        atWar: Bool,
        corruption: Double,
        destiny: Double,
        adminSkill: Int,
        militarySkill: Int,
        landProvs: [JS],
        addDestiny: (Double) -> Void
    ) -> FiscalDecision {
        let fin = r.finance.nations[id]
        var gold = fin.isNull ? 0.0 : max(0.0, fin.gold.optionalNumber ?? 0.0)
        let rawInc = fin.isNull ? 1.0 : (fin.goldPerMonth.optionalNumber ?? 1.0)
        let income = max(1.0, rawInc.isFinite ? rawInc : 1.0)
        let runwayMonths = gold / income

        // 读取军队 AI V2 导出的战争升级阶梯与续航压力信号（军政闭环）
        let escRung: Int = (!r.regimes.escalationV2.isNull && !r.regimes.escalationV2[id].isNull)
            ? (r.regimes.escalationV2[id].rung.safeOptionalInt ?? 1)
            : (atWar ? 2 : 1)
        let mobTempo: String = (!r.regimes.mobilizationV2.isNull && !r.regimes.mobilizationV2[id].isNull)
            ? (r.regimes.mobilizationV2[id].tempo.optionalString ?? "normal")
            : "normal"
        let hasDefeatShock = Regimes.defeatPenalty(r, id) > 0.01

        // 统计灾荒州郡与低粮州郡数量
        var disasterCount = 0
        var lowGrainProvs = [(prov: JS, pid: String, stock: JS, deficit: Double, pop: Double)]()
        for prov in landProvs {
            let pid = prov.id.asString
            let dis = Regimes.disasterAt(r, pid)
            let isFamine = (dis == "famine")
            if dis != nil { disasterCount += 1 }
            if let st = Regimes.monthStock(r, pid) {
                let pop = max(1000.0, st.population.optionalNumber ?? 5000.0)
                let grain = max(0.0, st.grain.optionalNumber ?? 4000.0)
                let safeFloor = pop * (isFamine ? 0.85 : 0.42)
                if isFamine || grain < safeFloor {
                    lowGrainProvs.append((prov, pid, st, max(500.0, safeFloor - grain), pop))
                }
            }
        }
        let disasterShare = Double(disasterCount) / Double(max(1, landProvs.count))

        // 1. 判定宏观财政姿态
        let stance: FiscalStance
        if atWar && (escRung >= 4 || mobTempo == "emergency_preservation" || runwayMonths < 3.5 || gold < 260.0) {
            stance = .totalWar
        } else if atWar || runwayMonths < 4.5 || escRung >= 3 {
            stance = .mobilization
        } else if hasDefeatShock || destiny < 42.0 || disasterShare >= 0.22 || corruption >= 48.0 {
            stance = .postWarReconstruction
        } else {
            stance = .peacetimeGrowth
        }

        // 2. 依据财政姿态、国运与腐化决定最优税率档位
        let targetTax: String
        switch stance {
        case .totalWar:
            targetTax = (destiny >= 26.0 && corruption < 72.0) ? "heavy" : "normal"
        case .mobilization:
            if gold < income * 3.0 && destiny >= 38.0 {
                targetTax = "heavy"
            } else if gold >= income * 14.0 && corruption >= 32.0 {
                targetTax = "light"
            } else {
                targetTax = "normal"
            }
        case .postWarReconstruction:
            targetTax = gold >= income * 3.2 ? "light" : "normal"
        case .peacetimeGrowth:
            if gold >= income * 7.5 || corruption >= 30.0 || destiny < 62.0 {
                targetTax = "light"
            } else if gold < income * 2.2 {
                targetTax = "heavy"
            } else {
                targetTax = "normal"
            }
        }

        // 带 4 个月冷静期的真实税率切换，避免频繁变税震荡民心
        if r.regimes.tax.isNull { r.regimes.tax = .object() }
        if r.regimes.fiscalV2Meta.isNull { r.regimes.fiscalV2Meta = .object() }
        let meta = r.regimes.fiscalV2Meta[id].isNull ? JS.object() : r.regimes.fiscalV2Meta[id]
        let lastTaxMonth = meta.lastTaxMonth.safeOptionalInt ?? -99
        let currentTax = r.regimes.tax[id].optionalString ?? "normal"
        var taxChanged = false
        let urgentTaxShift = (stance == .totalWar && currentTax == "light") || (destiny < 22.0 && currentTax == "heavy")
        if targetTax != currentTax && ((monthKey - lastTaxMonth) >= 4 || urgentTaxShift) {
            r.regimes.tax[id] = JS(targetTax)
            meta.lastTaxMonth = JS(monthKey)
            taxChanged = true
        }

        // 3. 急荒开仓拨银赈粮（每次最多救助 2 处最危急的高人口州郡）
        let reserveMult: Double
        switch stance {
        case .peacetimeGrowth:       reserveMult = 2.8
        case .mobilization:          reserveMult = 3.8
        case .totalWar:              reserveMult = 5.2
        case .postWarReconstruction: reserveMult = 2.2
        }
        let warChestReserve = max(140.0, income * reserveMult)
        var reliefSpent = 0.0
        var relievedCount = 0

        if !lowGrainProvs.isEmpty && !fin.isNull && gold > warChestReserve * 0.72 + 75.0 {
            let ranked = lowGrainProvs.sorted { a, b in
                if abs(a.pop - b.pop) > 1.0 { return a.pop > b.pop }
                return Collate.less(a.pid, b.pid)
            }
            for item in ranked.prefix(2) {
                let grantCost = min(130.0, max(55.0, item.deficit * 0.008))
                guard gold - grantCost >= warChestReserve * 0.68 else { break }
                gold -= grantCost
                fin.gold = JS(gold.rounded())
                let curG = max(0.0, item.stock.grain.optionalNumber ?? 0.0)
                let grainAdded = (grantCost * 115.0 * (1.0 + Double(max(0, adminSkill - 50)) * 0.005)).rounded()
                item.stock.grain = JS(curG + grainAdded)
                reliefSpent += grantCost
                relievedCount += 1
            }
            if relievedCount > 0 {
                addDestiny(min(0.8, Double(relievedCount) * 0.35))
            }
        }

        // 4. 划分可供下游治国 V2 引擎支配的净余预算包
        let surplus = max(0.0, gold - warChestReserve)
        let infraShare: Double
        let techShare: Double
        let stabilityShare: Double
        switch stance {
        case .peacetimeGrowth:
            infraShare = 0.52; techShare = 0.32; stabilityShare = 0.16
        case .mobilization:
            let milBias = MilitaryV2.clamp(Double(militarySkill - 50) / 200.0, -0.06, 0.10)
            infraShare = 0.44; techShare = 0.40 + milBias; stabilityShare = 0.16 - milBias
        case .totalWar:
            infraShare = 0.36; techShare = 0.38; stabilityShare = 0.26
        case .postWarReconstruction:
            infraShare = 0.42; techShare = 0.20; stabilityShare = 0.38
        }

        meta.stance = JS(stance.rawValue)
        meta.stanceLabel = JS(stance.label)
        meta.monthKey = JS(monthKey)
        r.regimes.fiscalV2Meta[id] = meta

        let taxName = Finance.policies.first(where: { $0.key == (taxChanged ? targetTax : currentTax) })?.name ?? "常税"
        let reliefText = relievedCount > 0 ? "，并拨银赈济 \(relievedCount) 处缺粮州郡" : ""
        let note = "\(stance.label)（现行\(taxName)，国库可支约 \(Int(min(99.0, runwayMonths).rounded())) 月）\(reliefText)"

        return FiscalDecision(
            nationId: id,
            monthKey: monthKey,
            stance: stance,
            recommendedTaxKey: targetTax,
            appliedTaxChange: taxChanged,
            treasuryGold: gold,
            monthlyIncome: income,
            runwayMonths: runwayMonths,
            warChestReserve: warChestReserve,
            infraBudget: surplus * infraShare,
            techBudget: surplus * techShare,
            stabilityReliefBudget: surplus * stabilityShare,
            emergencyReliefSpent: reliefSpent,
            relievedProvinceCount: relievedCount,
            summaryNote: note
        )
    }
}
