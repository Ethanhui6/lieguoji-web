import Foundation

/// v39.1.9 第三层：陆、海、空三军战术效用 AI 与有限状态机（Utility AI + FSM，100% 确定性）。
/// 职责：
/// - 为陆军（6 态）、海军（3 舰种分工）、空军（6 态，严格近现代时代门控）提供统一、可测试、带迟滞防抖的效用决策核心；
/// - 将 `AIProfile`（军事才能噪点、战力误判、撤退止损阈值、五大作战学说权衡）落实到每一支部队的具体行动选择中。
public enum TacticalUtilityAI {

    // MARK: - 陆军 6 态 FSM

    public enum ArmyState: String, Codable, CaseIterable, Sendable {
        case idle = "idle"
        case regroup = "regroup"
        case attack = "attack"
        case defend = "defend"
        case retreat = "retreat"
        case waitForTransport = "wait_for_transport"

        public var badgeLabel: String {
            switch self {
            case .idle:             return "待命"
            case .regroup:          return "集结整编"
            case .attack:           return "进攻推进"
            case .defend:           return "固守防御"
            case .retreat:          return "撤退修整"
            case .waitForTransport: return "集结待航"
            }
        }
    }

    public struct ArmyContext: Sendable {
        public let armyId: String
        public let troops: Double
        public let fullTroops: Double
        public let morale: Double       // 0...100
        public let supplies: Double     // 0...100
        public let localFriendlyPower: Double
        public let localEnemyPower: Double
        public let targetIsCrossSea: Bool
        public let seaReady: Bool
        public let homelandInvaded: Bool
        public let atWar: Bool
        public let currentState: ArmyState
        public let currentScore: Double
        public let lockActive: Bool
        public let day: Int

        public init(
            armyId: String,
            troops: Double,
            fullTroops: Double,
            morale: Double,
            supplies: Double,
            localFriendlyPower: Double,
            localEnemyPower: Double,
            targetIsCrossSea: Bool,
            seaReady: Bool,
            homelandInvaded: Bool,
            atWar: Bool,
            currentState: ArmyState,
            currentScore: Double,
            lockActive: Bool,
            day: Int
        ) {
            self.armyId = armyId
            self.troops = troops
            self.fullTroops = max(1.0, fullTroops)
            self.morale = morale
            self.supplies = supplies
            self.localFriendlyPower = localFriendlyPower
            self.localEnemyPower = localEnemyPower
            self.targetIsCrossSea = targetIsCrossSea
            self.seaReady = seaReady
            self.homelandInvaded = homelandInvaded
            self.atWar = atWar
            self.currentState = currentState
            self.currentScore = currentScore
            self.lockActive = lockActive
            self.day = day
        }
    }

    public struct ArmyDecision: Equatable, Sendable {
        public let state: ArmyState
        public let score: Double
        public let switched: Bool
    }

    /// 评估单支陆军当前最优战术状态（内含迟滞阈值 25%、兵力误判、撤退止损与小部队集结约束）。
    public static func evaluateArmy(context: ArmyContext, profile: AIProfile.Profile) -> ArmyDecision {
        let cfg = AIConfig.current
        let hpRatio = context.troops / context.fullTroops
        let emergencyRetreat = hpRatio <= profile.retreatThreshold
            || context.morale < (15.0 + profile.retreatThreshold * 50.0)
            || context.supplies <= (profile.militaryTalent >= 65 ? 14.0 : 5.0)
        if emergencyRetreat && context.atWar {
            return ArmyDecision(state: .retreat, score: 150.0, switched: context.currentState != .retreat)
        }
        if !context.atWar {
            return ArmyDecision(state: .idle, score: 20.0, switched: context.currentState != .idle)
        }

        let estEnemy = AIProfile.estimatedEnemyPower(
            truePower: context.localEnemyPower,
            profile: profile,
            seedKey: context.armyId,
            day: context.day
        )
        let myTeam = max(context.troops, context.localFriendlyPower)
        let odds = estEnemy > 1.0 ? (myTeam / estEnemy) : 3.0

        var scores: [(ArmyState, Double)] = []
        // 1. 集结整编：兵力过碎或敌强我弱且将领有集结意识
        let tinyArmy = context.troops < cfg.autoMerge.minExpeditionaryArmyTroops
        var regroupSc = 15.0
        if tinyArmy { regroupSc += 45.0 + profile.militaryTalent * 0.45 }
        if odds < profile.attackOddsThreshold && estEnemy > 100.0 {
            regroupSc += (profile.attackOddsThreshold - odds) * 35.0 * (0.4 + 0.6 * (profile.militaryTalent / 100.0))
        }
        scores.append((.regroup, regroupSc))

        // 2. 等待跨海护航/运输
        if context.targetIsCrossSea && !context.seaReady {
            let waitSc = 70.0 + (profile.requiresStrictEscort ? 35.0 : (profile.isLooseCoordination ? -35.0 : 5.0))
            scores.append((.waitForTransport, waitSc))
        }

        // 3. 进攻推进
        var atkSc = 48.0 * profile.attackWeight
        if odds >= profile.attackOddsThreshold {
            atkSc += min(45.0, (odds - profile.attackOddsThreshold + 0.35) * 32.0)
        } else {
            atkSc *= max(0.30, odds / max(0.1, profile.attackOddsThreshold))
        }
        if context.targetIsCrossSea {
            atkSc *= profile.amphibiousWeight
            if !context.seaReady && profile.requiresStrictEscort { atkSc *= 0.25 }
        }
        scores.append((.attack, atkSc))

        // 4. 固守防御
        var defSc = 35.0 * profile.defenseWeight
        if context.homelandInvaded { defSc += 55.0 }
        if odds < 0.95 { defSc += 25.0 }
        scores.append((.defend, defSc))

        // 施加才能决定的效用评估噪点（高才 ±5%，低才 ±35%）
        let noisy = scores.map { (st, raw) -> (ArmyState, Double) in
            let v = AIProfile.noisyUtility(baseScore: raw, profile: profile, seedKey: "\(context.armyId)|\(st.rawValue)", day: context.day)
            return (st, v)
        }
        let best = noisy.max(by: { a, b in
            if abs(a.1 - b.1) > 1e-4 { return a.1 < b.1 }
            return a.0.rawValue > b.0.rawValue
        }) ?? (.idle, 10.0)

        // 迟滞防抖：在状态锁有效期内，或新状态评分未超出当前评分 ≥25% 时维持原状态
        if context.lockActive && context.currentState != .idle {
            return ArmyDecision(state: context.currentState, score: max(context.currentScore, best.1), switched: false)
        }
        if context.currentState != .idle && best.0 != context.currentState && context.currentScore > 0 {
            if best.1 < context.currentScore * cfg.antiJitter.hysteresisSwitchRatio {
                return ArmyDecision(state: context.currentState, score: context.currentScore, switched: false)
            }
        }
        return ArmyDecision(state: best.0, score: best.1, switched: best.0 != context.currentState)
    }

    // MARK: - 海军 3 舰种分工（战 / 运 / 守）

    public enum NavalRole: String, Codable, Sendable {
        case capital = "capital"       // 战：主力战舰
        case transport = "transport"   // 运：运输船队
        case escort = "escort"         // 守：守卫/护航舰

        public var shortMark: String {
            switch self {
            case .capital:   return "战"
            case .transport: return "运"
            case .escort:    return "守"
            }
        }
    }

    public enum NavalAction: String, Codable, Sendable {
        case refit = "refit"
        case huntEnemyFleet = "hunt_fleet"
        case blockadeAndBombard = "blockade_bombard"
        case escortConvoy = "escort_convoy"
        case outerRingPatrol = "outer_ring_patrol"

        public var badgeLabel: String {
            switch self {
            case .refit:              return "撤退维修"
            case .huntEnemyFleet:     return "寻歼敌舰"
            case .blockadeAndBombard: return "封锁炮击"
            case .escortConvoy:       return "护航中"
            case .outerRingPatrol:    return "外环警戒"
            }
        }
    }

    public struct NavalContext: Sendable {
        public let fleetId: String
        public let role: NavalRole
        public let hullRatio: Double
        public let foodRatio: Double
        public let atWar: Bool
        public let enemyFleetInZone: Bool
        public let friendlyConvoyNeedsEscort: Bool
        public let enemyCoastOrPortAvailable: Bool
        public let currentAction: NavalAction
        public let currentScore: Double
        public let lockActive: Bool
        public let day: Int

        public init(
            fleetId: String,
            role: NavalRole,
            hullRatio: Double,
            foodRatio: Double,
            atWar: Bool,
            enemyFleetInZone: Bool,
            friendlyConvoyNeedsEscort: Bool,
            enemyCoastOrPortAvailable: Bool,
            currentAction: NavalAction,
            currentScore: Double,
            lockActive: Bool,
            day: Int
        ) {
            self.fleetId = fleetId
            self.role = role
            self.hullRatio = hullRatio
            self.foodRatio = foodRatio
            self.atWar = atWar
            self.enemyFleetInZone = enemyFleetInZone
            self.friendlyConvoyNeedsEscort = friendlyConvoyNeedsEscort
            self.enemyCoastOrPortAvailable = enemyCoastOrPortAvailable
            self.currentAction = currentAction
            self.currentScore = currentScore
            self.lockActive = lockActive
            self.day = day
        }
    }

    /// 依据舰队角色（战/守/运）与国家才能评估海军最优行动，严格遵守 25% 迟滞与止损维修阈值。
    public static func evaluateFleet(context: NavalContext, profile: AIProfile.Profile) -> (action: NavalAction, score: Double) {
        let cfg = AIConfig.current
        if context.hullRatio < profile.retreatThreshold || context.foodRatio < 0.22 {
            return (.refit, 160.0)
        }
        if !context.atWar {
            return (.outerRingPatrol, 40.0)
        }

        var cands: [(NavalAction, Double)] = [(.outerRingPatrol, 25.0)]
        switch context.role {
        case .capital:
            if context.enemyFleetInZone { cands.append((.huntEnemyFleet, 95.0 * profile.seaControlWeight)) }
            if context.enemyCoastOrPortAvailable { cands.append((.blockadeAndBombard, 86.0 * profile.seaControlWeight)) }
            if context.friendlyConvoyNeedsEscort { cands.append((.escortConvoy, 76.0 * (0.6 + 0.4 * profile.coordinationLevel))) }
        case .escort:
            if context.friendlyConvoyNeedsEscort { cands.append((.escortConvoy, 102.0 * (0.7 + 0.45 * profile.coordinationLevel))) }
            if context.enemyFleetInZone { cands.append((.huntEnemyFleet, 78.0 * profile.seaControlWeight)) }
            if context.enemyCoastOrPortAvailable { cands.append((.blockadeAndBombard, 68.0 * profile.amphibiousWeight)) }
        case .transport:
            if context.friendlyConvoyNeedsEscort { cands.append((.escortConvoy, 88.0)) }
        }

        let scored = cands.map { (act, raw) in
            (act, AIProfile.noisyUtility(baseScore: raw, profile: profile, seedKey: "\(context.fleetId)|\(act.rawValue)", day: context.day))
        }
        let best = scored.max(by: { a, b in
            if abs(a.1 - b.1) > 1e-4 { return a.1 < b.1 }
            return a.0.rawValue > b.0.rawValue
        }) ?? (.outerRingPatrol, 25.0)

        if context.lockActive && context.currentAction != .outerRingPatrol {
            return (context.currentAction, max(context.currentScore, best.1))
        }
        if context.currentAction != best.0 && context.currentScore > 0 && best.1 < context.currentScore * cfg.antiJitter.hysteresisSwitchRatio {
            return (context.currentAction, context.currentScore)
        }
        return best
    }

    // MARK: - 空军 6 态 FSM（严格近现代时代门控）

    public enum AirMissionState: String, Codable, CaseIterable, Sendable {
        case standby = "standby"
        case airSuperiority = "air_superiority"
        case intercept = "intercept"
        case cas = "cas"
        case navalStrike = "naval_strike"
        case rtb = "rtb"

        public var badgeLabel: String {
            switch self {
            case .standby:        return "机场待命"
            case .airSuperiority: return "夺取制空"
            case .intercept:      return "防空拦截"
            case .cas:            return "对地支援"
            case .navalStrike:    return "对海打击"
            case .rtb:            return "返航补给"
            }
        }
    }

    public struct AirContext: Sendable {
        public let baseId: String
        public let era: HistoricalEra
        public let atWar: Bool
        public let readiness: Double         // 0...1（油料弹药/完好率）
        public let localSuperiority: Double  // 0...1
        public let enemyAirThreat: Bool
        public let activeGroundBattle: Bool
        public let enemyFleetInRange: Bool
        public let jointAmphibiousRequested: Bool
        public let day: Int

        public init(
            baseId: String,
            era: HistoricalEra,
            atWar: Bool,
            readiness: Double,
            localSuperiority: Double,
            enemyAirThreat: Bool,
            activeGroundBattle: Bool,
            enemyFleetInRange: Bool,
            jointAmphibiousRequested: Bool,
            day: Int
        ) {
            self.baseId = baseId
            self.era = era
            self.atWar = atWar
            self.readiness = readiness
            self.localSuperiority = localSuperiority
            self.enemyAirThreat = enemyAirThreat
            self.activeGroundBattle = activeGroundBattle
            self.enemyFleetInRange = enemyFleetInRange
            self.jointAmphibiousRequested = jointAmphibiousRequested
            self.day = day
        }
    }

    /// 评估航空基地本轮出击任务：古代/中世纪/火药时代零算力恒返回 `.standby`；油弹不足或战损严重强制 `.rtb`。
    public static func evaluateAirBase(context: AirContext, profile: AIProfile.Profile) -> AirMissionState {
        guard AirForceKernel.isAirWarfareEnabled(era: context.era) else { return .standby }
        guard context.atWar else { return .standby }
        // 高才国在整备度/油弹跌破撤退线时主动返航保机，低才国易透支出击导致高损耗
        let rtbFloor = max(0.18, min(0.45, profile.retreatThreshold * 0.95))
        if context.readiness < rtbFloor { return .rtb }

        var cands: [(AirMissionState, Double)] = []
        if context.enemyAirThreat {
            cands.append((.intercept, 96.0 * max(0.8, profile.airStrikeWeight)))
        }
        if context.localSuperiority < 0.55 {
            cands.append((.airSuperiority, (88.0 + (context.jointAmphibiousRequested ? 18.0 : 0.0)) * max(0.8, profile.airStrikeWeight)))
        }
        if context.enemyFleetInRange {
            let navBonus = context.jointAmphibiousRequested ? 26.0 : 0.0
            cands.append((.navalStrike, (84.0 + navBonus) * max(0.85, (profile.airStrikeWeight + profile.seaControlWeight) * 0.5)))
        }
        if context.activeGroundBattle {
            let casBonus = AIConfig.current.traitTradeOffs.airSuperiority.casPriorityBonus
            cands.append((.cas, 82.0 * max(0.8, profile.airStrikeWeight) * (profile.traits.airSuperiority > 0.25 ? casBonus : 1.0)))
        }
        if cands.isEmpty { return .standby }

        let best = cands.map { (st, raw) in
            (st, AIProfile.noisyUtility(baseScore: raw, profile: profile, seedKey: "\(context.baseId)|air|\(st.rawValue)", day: context.day))
        }.max(by: { a, b in
            if abs(a.1 - b.1) > 1e-4 { return a.1 < b.1 }
            return a.0.rawValue > b.0.rawValue
        })
        return best?.0 ?? .standby
    }
}
