import Foundation

/// v39.2.1 兵法天枢 V2 · 模块 21：战局态势推演、胜负势能评估与军政议和参谋引擎（War Outcome Assessment AI）。
///
/// 核心职责：
/// 1. **逐敌国多维战争势能评估（Per-Enemy War Trajectory）**：
///    - 综合领土控制差、核心都城安全度、兵力比、包围圈危局、战争疲劳度与近 15 日领土动量，
///      算出对每个交战敌国的「军事战局分（−100 至 +100）」与「灭国倒计时风险」；
/// 2. **多线作战单独媾和建议（Separate Peace Priority）**：
///    - 当国家同时深陷 2 场以上大战且总兵力吃紧时，识别出最值得先单独停战的次要敌国（或远距无接触敌国），
///      将精准军政建议写入 `r.regimes.warOutcomeV2[nationId]` 供 `GrandDiplomacyAI` 执行「远交近攻、避免两线亡国」；
/// 3. **战略战争目标动态升降级（War Aim Scaling）**：
///    - 大优时切换 `totalVictory`（直取灭国/割让核心重镇）；
///    - 小优僵持时切换 `limitedGains`（拿下关键割点/海港后见好就收）；
///    - 劣势时切换 `survivalDefense`（以死守保都城、拖高敌战损迫敌体面和谈为最高军令）。
public enum WarOutcomeAssessmentAI {

    // MARK: - 1. 战局态势评估数据结构

    public enum StrategicWarAim: String, Codable, CaseIterable, Sendable {
        case totalVictory = "total_victory"         // 全胜推进：剑指敌都彻底瓦解敌军
        case limitedGains = "limited_gains"         // 有限战果：夺取边境要冲/良港后稳固求和
        case stalemateGrind = "stalemate_grind"     // 僵持拉锯：寻找侧翼突破或择机体面停战
        case survivalDefense = "survival_defense"   // 卫国保本：死守核心腹地拖垮强敌锋芒
        case urgentArmistice = "urgent_armistice"   // 危急议和：濒临崩溃，建议外交不惜割地求和保国脉

        public var label: String {
            switch self {
            case .totalVictory:    return "全胜决战"
            case .limitedGains:    return "夺要收官"
            case .stalemateGrind:  return "僵持破局"
            case .survivalDefense: return "卫国死守"
            case .urgentArmistice: return "危急求和"
            }
        }
    }

    public struct EnemyWarBalance: Equatable, Sendable {
        public let enemyNationIdx: Int
        public let enemyNationId: String
        /// 军事态势综合分（−100 濒临灭国，0 势均力敌，+100 彻底碾压）。
        public let militaryScore: Double
        /// 己方相对该敌的局部兵力比。
        public let localPowerRatio: Double
        /// 敌方当前被我占领的法理领土比例。
        public let enemyHomelandOccupiedFrac: Double
        /// 我方当前被该敌占领的法理领土比例。
        public let myHomelandLostFrac: Double
        /// 敌都城是否正处于我方直接威胁/围攻之下。
        public let enemyCapitalEndangered: Bool
        /// 我方都城是否正处于该敌直接威胁/围攻之下。
        public let myCapitalEndangered: Bool
        /// 是否建议优先与该敌单独媾和以摆脱多线作战。
        public let recommendSeparatePeace: Bool
    }

    public struct WarOutcomeReport: Equatable, Sendable {
        public let nationId: String
        public let day: Int
        public let overallWarAim: StrategicWarAim
        public let overallMilitaryScore: Double
        public let perEnemyBalances: [EnemyWarBalance]
        public let priorityKnockoutEnemyId: String?
        public let priorityPeaceEnemyId: String?
        /// 濒临灭国警戒度（0.0–1.0；≥ 0.75 触发全国保都城最高总动员）。
        public let existentialCrisisLevel: Double
    }

    // MARK: - 2. 战局势能评估总入口

    public static func assess(
        _ r: JS,
        ctx: MilitaryV2.NationBattleContext,
        intel: MilitaryIntelligenceAI.TheaterIntelReport,
        topology: FrontlineTopologyAI.TopologyAnalysis,
        mobilization: WarTheaterEconomyMobilizationAI.SustainabilityForecast,
        soa: WorldSoA
    ) -> WarOutcomeReport {
        var myLegalTotal = 0
        var myLegalHeldByMe = 0
        var myLegalLostByEnemy = [Int: Int]()
        var enemyLegalTotal = [Int: Int]()
        var enemyLegalHeldByMe = [Int: Int]()
        var enemyCapEndangered = Set<Int>()

        for p in ctx.provinces {
            if p.legalOwnerIdx == ctx.nationIdx {
                myLegalTotal += 1
                if p.controllerIdx == ctx.nationIdx {
                    myLegalHeldByMe += 1
                } else if ctx.enemyNationIndices.contains(p.controllerIdx) {
                    myLegalLostByEnemy[p.controllerIdx, default: 0] += 1
                }
            }
            if ctx.enemyNationIndices.contains(p.legalOwnerIdx) {
                enemyLegalTotal[p.legalOwnerIdx, default: 0] += 1
                if p.controllerIdx == ctx.nationIdx {
                    enemyLegalHeldByMe[p.legalOwnerIdx, default: 0] += 1
                }
            }
            if p.isCapital && ctx.enemyNationIndices.contains(p.controllerIdx) {
                let dFront = intel.cellsByProvince[p.index]?.distanceFromFront ?? 9
                if p.isUnderSiege || dFront <= 1 {
                    enemyCapEndangered.insert(p.controllerIdx)
                }
            }
        }

        let myCapDanger: Bool = {
            guard let capIdx = ctx.capitalProvinceIdx, capIdx >= 0 && capIdx < ctx.provinces.count else { return true }
            let cp = ctx.provinces[capIdx]
            return cp.isUnderSiege || cp.enemyTroops > 200.0 || topology.frontNodes[capIdx] != nil
        }()

        let myOwnedNow = ctx.provinces.filter { $0.controllerIdx == ctx.nationIdx }.count
        let myLostTotalFrac = myLegalTotal > 0 ? (1.0 - Double(myLegalHeldByMe) / Double(myLegalTotal)) : 0.0

        var balances = [EnemyWarBalance]()
        var scoreSum = 0.0

        for enIdx in ctx.enemyNationIndices.sorted() {
            guard enIdx >= 0 && enIdx < soa.nationCount else { continue }
            let enId = soa.nationIds[enIdx]
            let dos = intel.dossiers[enIdx]
            let enTroops = max(300.0, dos?.estimatedTotalTroops ?? 1_500.0)
            let localRatio = ctx.myTotalTroops / enTroops

            let enLegalCnt = max(1, enemyLegalTotal[enIdx] ?? Int(max(1, soa.nationProvCount[enIdx])))
            let enOccFrac = MilitaryV2.clamp(Double(enemyLegalHeldByMe[enIdx] ?? 0) / Double(enLegalCnt), 0.0, 1.0)
            let myLostFrac = myLegalTotal > 0 ? MilitaryV2.clamp(Double(myLegalLostByEnemy[enIdx] ?? 0) / Double(myLegalTotal), 0.0, 1.0) : 0.0

            let enCapThreat = enemyCapEndangered.contains(enIdx)
            var score = (MilitaryV2.clamp(log(max(0.15, localRatio)), -1.8, 1.8) / 1.8) * 42.0
            score += enOccFrac * 45.0
            score -= myLostFrac * 55.0
            if enCapThreat { score += 18.0 }
            if myCapDanger && myLostFrac > 0.12 { score -= 22.0 }
            score -= mobilization.warExhaustionIndex * 18.0
            score = MilitaryV2.clamp(score, -100.0, 100.0)

            // 判断是否应向该敌国寻求单独停战（多线受敌时的远敌/硬骨头，或双方精疲力竭无进展）
            let isMultiFront = ctx.enemyNationIndices.count >= 2
            let sepPeace = (isMultiFront && score < 12.0 && !enCapThreat && (localRatio < 1.15 || mobilization.warExhaustionIndex >= 0.48))
                || (mobilization.advisePeaceNegotiation && score < 20.0)

            balances.append(EnemyWarBalance(
                enemyNationIdx: enIdx,
                enemyNationId: enId,
                militaryScore: score,
                localPowerRatio: localRatio,
                enemyHomelandOccupiedFrac: enOccFrac,
                myHomelandLostFrac: myLostFrac,
                enemyCapitalEndangered: enCapThreat,
                myCapitalEndangered: myCapDanger,
                recommendSeparatePeace: sepPeace
            ))
            scoreSum += score
        }

        let overallScore = balances.isEmpty ? 0.0 : (scoreSum / Double(balances.count))

        // 评估灭国危急指数（0.0–1.0）
        var crisis = 0.0
        if myOwnedNow <= 2 { crisis += 0.45 }
        crisis += myLostTotalFrac * 0.55
        if myCapDanger { crisis += 0.25 }
        if ctx.powerRatio < 0.55 { crisis += 0.25 }
        crisis += mobilization.warExhaustionIndex * 0.20
        crisis = MilitaryV2.clamp(crisis, 0.0, 1.0)

        // 确定全局军事战争目标
        let aim: StrategicWarAim
        if crisis >= 0.72 || (overallScore <= -42.0 && mobilization.warExhaustionIndex >= 0.62) {
            aim = .urgentArmistice
        } else if overallScore <= -14.0 || myCapDanger {
            aim = .survivalDefense
        } else if overallScore >= 32.0 && ctx.powerRatio >= 1.25 && mobilization.warExhaustionIndex < 0.55 {
            aim = .totalVictory
        } else if overallScore >= 10.0 {
            aim = .limitedGains
        } else {
            aim = .stalemateGrind
        }

        // 选出最容易率先速决击垮的敌国（内线各各击破优先目标）与最建议单独议和的敌国
        let knockoutEnemy = balances.max { a, b in
            if abs(a.militaryScore - b.militaryScore) > 1e-4 { return a.militaryScore < b.militaryScore }
            return a.enemyNationId > b.enemyNationId
        }?.enemyNationId

        let peaceEnemy = balances.filter(\.recommendSeparatePeace).min { a, b in
            if abs(a.militaryScore - b.militaryScore) > 1e-4 { return a.militaryScore < b.militaryScore }
            return a.enemyNationId < b.enemyNationId
        }?.enemyNationId

        // 写入军政联动评估至 `r.regimes.warOutcomeV2[nationId]` 供 `GrandDiplomacyAI` 读取！
        if r.regimes.warOutcomeV2.isNull { r.regimes.warOutcomeV2 = .object() }
        let wo = JS.object()
        wo.day = JS(ctx.day)
        wo.aim = JS(aim.rawValue)
        wo.score = JS(overallScore)
        wo.crisis = JS(crisis)
        wo.knockoutTarget = knockoutEnemy.map(JS.init) ?? .null
        wo.separatePeaceTarget = peaceEnemy.map(JS.init) ?? .null
        r.regimes.warOutcomeV2[ctx.nationId] = wo

        return WarOutcomeReport(
            nationId: ctx.nationId,
            day: ctx.day,
            overallWarAim: aim,
            overallMilitaryScore: overallScore,
            perEnemyBalances: balances,
            priorityKnockoutEnemyId: knockoutEnemy,
            priorityPeaceEnemyId: peaceEnemy,
            existentialCrisisLevel: crisis
        )
    }
}
