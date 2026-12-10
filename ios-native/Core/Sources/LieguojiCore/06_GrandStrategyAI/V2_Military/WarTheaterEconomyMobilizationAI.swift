import Foundation

/// v39.2.1 兵法天枢 V2 · 模块 20：战时动员节律、人力粮秣续航与精锐补员分流引擎（War Theater Economy & Mobilization AI）。
///
/// 核心职责：
/// 解决 AI 在长期大战中「国库赤字破产还无脑硬攻」「兵员枯竭却把新兵全填进二线杂牌军」「粮尽饿死也不懂打一段歇一段」的失真问题：
/// 1. **30 / 60 / 90 日战争续航预测（Sustainability Forecast）**：
///    - 结合当前国库、月净收支、全国存粮、在编军团日粮耗与在围城消耗，估算还能维持高强度进攻的天数；
/// 2. **四大战役作战节律自动切换（Operational Tempo Controller）**：
///    - `blitzTempo`（闪击高速）：粮钱充沛且敌方脆弱，全速压上速战速决；
///    - `sustainedTempo`（稳健推进）：标准战役攻防节奏，平衡战损与补员；
///    - `economyOfForce`（节约兵力）：人力或国库吃紧，压低无谓进攻只打高交换比战机；
///    - `emergencyPreservation`（保本止损）：濒临破产或断粮崩溃，全线收缩固守、优先休整并向外交模块发出停战建议；
/// 3. **精锐老兵军团优先补员分流（Reinforcement Triage）**：
///    - 识别战损严重但勋阶/将领极高的王牌军团，输出优先保护与休整清单，避免把老兵精锐当炮灰消耗；
/// 4. **向治国财政模块输出战时动员需求（`r.regimes.mobilizationV2[nationId]`）**：实现军政深度联动！
public enum WarTheaterEconomyMobilizationAI {

    // MARK: - 1. 战时续航与节律强类型结构

    public enum OperationalTempo: String, Codable, CaseIterable, Sendable {
        case blitzTempo = "blitz_tempo"
        case sustainedTempo = "sustained_tempo"
        case economyOfForce = "economy_of_force"
        case emergencyPreservation = "emergency_preservation"

        public var label: String {
            switch self {
            case .blitzTempo:            return "雷霆速决"
            case .sustainedTempo:        return "稳扎稳打"
            case .economyOfForce:        return "节兵蓄力"
            case .emergencyPreservation: return "保本止损"
            }
        }

        /// 对进攻门槛的倍率修正（> 1.0 表示更谨慎，要求更高兵力优势才出击）。
        public var assaultOddsMultiplier: Double {
            switch self {
            case .blitzTempo:            return 0.92
            case .sustainedTempo:        return 1.00
            case .economyOfForce:        return 1.18
            case .emergencyPreservation: return 1.45
            }
        }
    }

    public struct SustainabilityForecast: Equatable, Sendable {
        public let nationId: String
        public let day: Int
        public let tempo: OperationalTempo
        public let treasuryGold: Double
        public let monthlyNetGold: Double
        public let totalNationalGrain: Double
        public let estimatedDailyGrainBurn: Double
        /// 预计当前粮储在高强度作战下可支撑的天数（0–360）。
        public let grainRunwayDays: Double
        /// 预计当前国库在高强度作战下可支撑的月数（0–60）。
        public let treasuryRunwayMonths: Double
        /// 全军平均兵力完整度（0.0–1.0）。
        public let armyStrengthHealth: Double
        /// 全军平均补给水平（0.0–100.0）。
        public let averageSupplyLevel: Double
        /// 综合战争疲劳指数（0.0–1.0；≥ 0.72 建议主动寻求体面停战或转入守势）。
        public let warExhaustionIndex: Double
        /// 优先保命休整的王牌精锐军团 ID 列表。
        public let protectedVeteranArmyIds: [String]
        /// 建议合编清理的极度碎小残部 ID 列表。
        public let fragmentedArmyIds: [String]
        /// 是否建议向治国/外交 AI 发出「寻求体面停战」预警。
        public let advisePeaceNegotiation: Bool
    }

    // MARK: - 2. 战时动员续航评估主入口

    public static func evaluate(
        _ r: JS,
        ctx: MilitaryV2.NationBattleContext,
        intel: MilitaryIntelligenceAI.TheaterIntelReport
    ) -> SustainabilityForecast {
        let fin = r.finance.isNull ? JS.null : r.finance.nations[ctx.nationId]
        let gold = fin.isNull ? ctx.treasuryGold : (fin.gold.optionalNumber ?? ctx.treasuryGold)
        let grossPerMonth = fin.isNull ? 0.0 : (fin.goldPerMonth.optionalNumber ?? 0.0)
        let armyCost = fin.isNull ? 0.0 : (fin.armyCostGold.optionalNumber ?? 0.0)
        let netGold = grossPerMonth - armyCost

        var totalGrain = 0.0
        var totalPop = 0.0
        var besiegedOwned = 0
        var ownedCount = 0
        for p in ctx.provinces where p.controllerIdx == ctx.nationIdx {
            ownedCount += 1
            totalGrain += p.grain
            totalPop += p.population
            if p.isUnderSiege { besiegedOwned += 1 }
        }

        // 估算每日陆军作战粮耗（战时每万人约耗粮 28–42）
        let fightingShare: Double = {
            guard !ctx.myArmies.isEmpty else { return 0.2 }
            let fCnt = ctx.myArmies.filter { $0.isFighting || $0.isMoving }.count
            return Double(fCnt) / Double(ctx.myArmies.count)
        }()
        let dailyGrainBurn = max(50.0, (ctx.myTotalTroops / 1_000.0) * (2.6 + fightingShare * 2.2) + (totalPop / 100_000.0) * 18.0)
        let grainRunway = MilitaryV2.clamp(totalGrain / dailyGrainBurn, 0.0, 360.0)

        let treasuryRunway: Double
        if netGold >= 0.0 {
            treasuryRunway = 60.0
        } else {
            let deficit = max(1.0, -netGold)
            treasuryRunway = gold <= 0.0 ? 0.0 : MilitaryV2.clamp(gold / deficit, 0.0, 60.0)
        }

        var healthSum = 0.0
        var supSum = 0.0
        var troopsSum = 0.0
        var veterans = [String]()
        var fragments = [String]()

        for a in ctx.myArmies {
            healthSum += a.healthRatio * a.troops
            supSum += a.supplies * a.troops
            troopsSum += a.troops

            let vetInfo = ArmyTactics.veterancyInfo(r, armyId: a.id, nationId: ctx.nationId)
            if (vetInfo.rank >= 2 || a.tacticalClass == .eliteGuard || a.commanderMilitary >= 78) && a.healthRatio < 0.55 {
                veterans.append(a.id)
            }
            if a.troops < max(550.0, a.fullStrength * 0.16) && !a.isFighting {
                fragments.append(a.id)
            }
        }
        let avgHealth = troopsSum > 1.0 ? MilitaryV2.clamp(healthSum / troopsSum, 0.0, 1.0) : 0.5
        let avgSup = troopsSum > 1.0 ? MilitaryV2.clamp(supSum / troopsSum, 0.0, 100.0) : 50.0

        // 综合战争疲劳指数（融合国库赤字、粮道吃紧、全军战损、本土沦陷/被围比例）
        var exhaustion = 0.0
        if gold < 0.0 { exhaustion += 0.30 }
        else if treasuryRunway < 4.0 { exhaustion += (4.0 - treasuryRunway) * 0.06 }
        if grainRunway < 45.0 { exhaustion += (45.0 - grainRunway) / 45.0 * 0.25 }
        exhaustion += max(0.0, 0.80 - avgHealth) * 0.45
        exhaustion += max(0.0, 68.0 - avgSup) / 68.0 * 0.20
        if ownedCount > 0 {
            exhaustion += (Double(besiegedOwned) / Double(ownedCount)) * 0.35
        }
        exhaustion = MilitaryV2.clamp(exhaustion, 0.0, 1.0)

        // 确定当前最优作战节律
        let tempo: OperationalTempo
        if exhaustion >= 0.72 || (gold < -80.0 && avgHealth < 0.55) || grainRunway < 14.0 {
            tempo = .emergencyPreservation
        } else if exhaustion >= 0.48 || treasuryRunway < 5.0 || avgHealth < 0.62 {
            tempo = .economyOfForce
        } else if ctx.powerRatio >= 1.25 && avgHealth >= 0.75 && avgSup >= 68.0 && gold >= 200.0 && grainRunway >= 55.0 {
            tempo = .blitzTempo
        } else {
            tempo = .sustainedTempo
        }

        let advisePeace = (exhaustion >= 0.70 && ctx.powerRatio < 1.10)
            || (tempo == .emergencyPreservation && intel.perceivedThreatRatio >= 1.15)

        // 写入战时动员建议至 `r.regimes.mobilizationV2[nationId]` 供治国财政与外交模块读取
        if r.regimes.mobilizationV2.isNull { r.regimes.mobilizationV2 = .object() }
        let mob = JS.object()
        mob.day = JS(ctx.day)
        mob.tempo = JS(tempo.rawValue)
        mob.exhaustion = JS(exhaustion)
        mob.grainRunway = JS(grainRunway)
        mob.treasuryRunway = JS(treasuryRunway)
        mob.advisePeace = JS(advisePeace)
        mob.needEmergencyGrain = JS(grainRunway < 30.0)
        mob.needFiscalRelief = JS(gold < 50.0 && netGold < 0.0)
        r.regimes.mobilizationV2[ctx.nationId] = mob

        return SustainabilityForecast(
            nationId: ctx.nationId,
            day: ctx.day,
            tempo: tempo,
            treasuryGold: gold,
            monthlyNetGold: netGold,
            totalNationalGrain: totalGrain,
            estimatedDailyGrainBurn: dailyGrainBurn,
            grainRunwayDays: grainRunway,
            treasuryRunwayMonths: treasuryRunway,
            armyStrengthHealth: avgHealth,
            averageSupplyLevel: avgSup,
            warExhaustionIndex: exhaustion,
            protectedVeteranArmyIds: veterans.sorted(by: Collate.less),
            fragmentedArmyIds: fragments.sorted(by: Collate.less),
            advisePeaceNegotiation: advisePeace
        )
    }
}
