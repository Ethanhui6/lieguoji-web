import Foundation

/// v39.2.1 兵法天枢 V2 · 模块 29：克劳塞维茨「胜利顶点」与突破级联势能检测引擎（Operational Tempo & Culmination AI）。
///
/// 核心职责：
/// 赋予 AI 真正大师级统帅才懂的「收放自如」节奏感：
/// 1. **突破级联乘胜追击（Breakthrough Cascade Pursuit）**：
///    - 追踪近 12 日领土拓展速度与敌军崩盘迹象（敌前线多区段同时出现空城/低士气/大幅减员）；
///    - 一旦确认敌防线发生连锁崩塌，立即切换至 `cascadePursuit`（全速猛追、放宽门槛、严防敌军重整第二道防线！）；
/// 2. **克劳塞维茨「胜利顶点」主动刹车（Culminating Point of Victory）**：
///    - 当我方连续推进导致前锋深入敌境 ≥ 3 跳、全军平均补给跌破 56%、平均战备低于 54% 且新占区大片处于巩固期时，
///      果断下达 `operationalPause`（战役短休整补 5–8 天，全线就地扎营 `entrench`、巩固城防、待粮道跟上再启下一轮攻势！），
///      彻底避免历史名场面「一路平推过头 → 补给拉断 → 遭敌反包惨败」！
public enum OperationalTempoMomentumAI {

    public enum MomentumState: String, Codable, CaseIterable, Sendable {
        case cascadePursuit = "cascade_pursuit"       // 敌防线崩塌，全速乘胜追击！
        case steadyAdvance = "steady_advance"         // 势头良好，稳健推进
        case balancedContest = "balanced_contest"     // 势均力敌，伺机破局
        case culminatingPause = "culminating_pause"   // 触及「胜利顶点」，主动短停整补巩固战果！
        case defensiveRecovery = "defensive_recovery" // 失地承压，收紧防线重整旗鼓

        public var label: String {
            switch self {
            case .cascadePursuit:    return "破竹追击"
            case .steadyAdvance:     return "乘势稳进"
            case .balancedContest:   return "僵持博弈"
            case .culminatingPause:  return "胜利顶点整补"
            case .defensiveRecovery: return "收拢重整"
            }
        }
    }

    public struct MomentumAssessment: Equatable, Sendable {
        public let nationId: String
        public let day: Int
        public let state: MomentumState
        /// 近 10 日净增减实控州数。
        public let recentProvinceDelta: Int
        /// 前线深度拉伸系数（前锋平均补给跳数，越高表示粮道越拉长）。
        public let spearheadStretchHops: Double
        /// 正在巩固期的新占城池数量。
        public let consolidatingFrontierCount: Int
        /// 克劳塞维茨胜利顶点风险值（0.0–1.0；≥ 0.68 触发主动战役停顿巩固）。
        public let culminationRisk: Double
        /// 对全军进攻门槛的最终动态乘数（0.82 追击 .. 1.38 停顿巩固）。
        public let assaultThresholdModifier: Double
        public let directives: [MilitaryV2.TacticalDirective]
    }

    public static func evaluate(
        _ r: JS,
        ctx: MilitaryV2.NationBattleContext,
        intel: MilitaryIntelligenceAI.TheaterIntelReport,
        topology: FrontlineTopologyAI.TopologyAnalysis
    ) -> MomentumAssessment {
        if r.regimes.momentumV2.isNull { r.regimes.momentumV2 = .object() }
        let mem = r.regimes.momentumV2[ctx.nationId]

        let myOwnedNow = ctx.provinces.filter { $0.controllerIdx == ctx.nationIdx }.count
        let consolidatingCount = ctx.provinces.filter { $0.controllerIdx == ctx.nationIdx && $0.isConsolidating }.count

        let prevDay = mem.isNull ? ctx.day : (mem.day.safeOptionalInt ?? ctx.day)
        let prevOwned = mem.isNull ? myOwnedNow : (mem.ownedBaseline.safeOptionalInt ?? myOwnedNow)
        let delta = myOwnedNow - prevOwned

        // 每 10 天滚动刷新一次基准，计算真实 10 日扩张速度
        if mem.isNull || (ctx.day - prevDay >= 10) {
            let nextMem = JS.object()
            nextMem.day = JS(ctx.day)
            nextMem.ownedBaseline = JS(myOwnedNow)
            r.regimes.momentumV2[ctx.nationId] = nextMem
        }

        // 计算前线进攻部队的平均补给跳数拉伸程度与平均补给/士气
        var stretchSum = 0.0
        var supSum = 0.0
        var readySum = 0.0
        var cnt = 0
        for a in ctx.myArmies where a.provinceIdx >= 0 && a.provinceIdx < ctx.provinces.count {
            let hops = min(6, ctx.provinces[a.provinceIdx].supplyHops)
            stretchSum += Double(hops)
            supSum += a.supplies
            readySum += a.readiness
            cnt += 1
        }
        let avgStretch = cnt > 0 ? (stretchSum / Double(cnt)) : 0.0
        let avgSup = cnt > 0 ? (supSum / Double(cnt)) : 80.0
        let avgReady = cnt > 0 ? (readySum / Double(cnt)) : 0.75

        // 计算克劳塞维茨「胜利顶点」过伸风险（推进越快、粮道越长、巩固州越多、全军越疲惫，风险越高！）
        var culpRisk = 0.0
        if delta >= 2 { culpRisk += min(0.25, Double(delta) * 0.05) }
        if avgStretch >= 2.2 { culpRisk += min(0.35, (avgStretch - 1.8) * 0.16) }
        if avgSup < 60.0 { culpRisk += (60.0 - avgSup) / 60.0 * 0.35 }
        if avgReady < 0.62 { culpRisk += (0.62 - avgReady) / 0.62 * 0.30 }
        if consolidatingCount >= 3 { culpRisk += min(0.22, Double(consolidatingCount - 2) * 0.06) }
        culpRisk = MilitaryV2.clamp(culpRisk, 0.0, 1.0)

        // 统计敌军崩溃迹象（多敌国低战备 / 溃退 / 大片空城）
        let enemyCollapsing = intel.dossiers.values.contains { $0.inferredIntent == .retreatRegrouping || $0.averageEnemyReadiness < 0.44 }
        let emptyEnemyFronts = topology.theaters.flatMap(\.enemyFrontProvinces).filter { ctx.provinces[$0].isEmptyCity }.count

        let state: MomentumState
        let thresholdMod: Double
        if culpRisk >= 0.68 && delta >= 1 && !ctx.provinces.contains(where: { $0.controllerIdx == ctx.nationIdx && $0.isCapital && $0.isUnderSiege }) {
            state = .culminatingPause
            thresholdMod = 1.36
        } else if (delta >= 2 || enemyCollapsing || emptyEnemyFronts >= 2) && ctx.powerRatio >= 1.10 && avgSup >= 55.0 {
            state = .cascadePursuit
            thresholdMod = 0.84
        } else if delta >= 1 && ctx.powerRatio >= 1.00 {
            state = .steadyAdvance
            thresholdMod = 0.96
        } else if delta <= -2 || ctx.powerRatio < 0.80 {
            state = .defensiveRecovery
            thresholdMod = 1.24
        } else {
            state = .balancedContest
            thresholdMod = 1.00
        }

        var directives = [MilitaryV2.TacticalDirective]()
        if state == .culminatingPause {
            // 触及胜利顶点：命令疲惫前锋就地扎营巩固（防强弩之末被反包围！），静待粮草回升与新占城防巩固
            for a in ctx.myArmies where !a.isManual && !a.isEmbarked && !a.isFighting && a.provinceIdx >= 0 {
                if a.supplies < 58.0 || a.readiness < 0.56 {
                    directives.append(MilitaryV2.TacticalDirective(
                        armyId: a.id,
                        targetProvinceIdx: a.provinceIdx,
                        role: .consolidationGuard,
                        priority: 78.0,
                        isRetreat: false,
                        formationHint: "phalanx",
                        fieldOrderHint: "entrench",
                        sourceModule: "OperationalTempoMomentumAI",
                        rationale: "触及胜利顶点：前锋补给拉长（余 \(Int(a.supplies))%），主动短停扎营巩固新占城防与粮道"
                    ))
                }
            }
        }

        return MomentumAssessment(
            nationId: ctx.nationId,
            day: ctx.day,
            state: state,
            recentProvinceDelta: delta,
            spearheadStretchHops: avgStretch,
            consolidatingFrontierCount: consolidatingCount,
            culminationRisk: culpRisk,
            assaultThresholdModifier: thresholdMod,
            directives: directives
        )
    }
}
