import Foundation

/// v39.2.1 兵法天枢 V2 · 模块 39：14 大军事学说深度协同参数与敌我学说相克指南（Military Doctrines Synergy Catalog）。
///
/// 核心职责：
/// 将游戏内全部 14 种 `MilitaryDoctrines.DoctrineId` 深度接入「兵法天枢 V2」全栈军事 AI，
/// 使国家切换学说时不再只是改几个静态百分比数值，而是真正彻底改变该国军队的行为艺术：
/// - 闪电战（`blitzkrieg`）：宽翼大钳、极速穿插、绕堡不死磕、激进追击、优先近距空援；
/// - 大纵深（`deepBattle`）：多轴并进、重炮集群、高预备队梯次投入、抗严冬；
/// - 持久游击（`protractedGuerrilla`）/ 人民战争（`peoplesWar`）：坚壁焦土、敌后破粮、高防退守、拉长消耗；
/// - 航母机动（`carrierTaskForce`）/ 跳岛两栖（`islandHopping`）/ 狼群破交（`wolfpack`）：制海封锁、远洋截运、蛙跳越岛；
/// - 优势火力（`superiorFirepower`）/ 重炮破垒（`siegeArtillery`）：重炮集中、步炮护卫、系统拔城；
/// - 阵地大计（`grandBattleplan`）：三道纵深防线、高集结门槛、严格防乒乓；
/// - 草原游骑（`steppeNomadHorde`）/ 具装铁甲（`cataphractShock`）/ 古典机动（`classicalManeuver`）/ 现代空地一体（`airLandBattle`）各具鲜明战术灵魂！
public enum MilitaryDoctrinesSynergyCatalog {

    public struct DoctrineAIProfile: Equatable, Sendable {
        public let doctrineId: MilitaryDoctrines.DoctrineId
        /// 推荐主战役兵法。
        public let primaryOperationalDoctrine: MilitaryV2.OperationalDoctrine
        /// 次选后备兵法（在劣势或防守时平滑切换）。
        public let fallbackDefensiveDoctrine: MilitaryV2.OperationalDoctrine
        /// 偏好的前 3 项奇正战法。
        public let preferredGambits: [CommanderTacticalDoctrineMatrix.BattlefieldGambit]
        /// 偏好的兵种分类排序。
        public let preferredUnitPriority: [MilitaryV2.UnitTacticalClass]
        /// 突破锋矢宽度（每条主攻轴最多投入军团数）。
        public let spearheadCorpsCap: Int
        /// 推荐预备队留存比例。
        public let reserveRatioTarget: Double
        /// 进攻兵力集中门槛乘数（> 1.0 更稳健防乒乓，< 1.0 更凌厉）。
        public let assaultConcentrationMult: Double
        /// 对高防超级要塞绕行倾向（0.0 = 死磕破垒，1.0 = 坚决绕翼断供）。
        public let superFortBypassPreference: Double
        /// 钳形合围积极度权重（0.60–1.50）。
        public let encirclementAggression: Double
        /// 触发星夜解围的紧迫门槛偏移（负值表示更爱解围救城）。
        public let reliefReadinessBias: Double
        /// 跨海两栖与海权封锁投入权重。
        public let maritimeProjectionBias: Double
        /// 航空制空与密接支援依赖权重。
        public let airIntegrationBias: Double
        /// 克劳塞维茨胜利顶点警惕度（越高越懂得适时短停巩固）。
        public let culminationCaution: Double
        /// 战术行为精要说明。
        public let tacticalFlavorNote: String
    }

    public static func profile(for id: MilitaryDoctrines.DoctrineId) -> DoctrineAIProfile {
        switch id {
        case .blitzkrieg:
            return DoctrineAIProfile(
                doctrineId: .blitzkrieg,
                primaryOperationalDoctrine: .cannaeDoubleEnvelopment,
                fallbackDefensiveDoctrine: .fabianLureAndCounterPocket,
                preferredGambits: [.concealedFlankBypass, .decapitationThrust, .hammerAndAnvil],
                preferredUnitPriority: [.fastMobile, .heavyShock, .eliteGuard, .fireSupport],
                spearheadCorpsCap: 5, reserveRatioTarget: 0.18, assaultConcentrationMult: 0.94,
                superFortBypassPreference: 0.92, encirclementAggression: 1.48, reliefReadinessBias: -0.05,
                maritimeProjectionBias: 0.70, airIntegrationBias: 1.38, culminationCaution: 0.58,
                tacticalFlavorNote: "装甲与高速锋矢绕堡穿插、双翼钳形合围，配密接空援疾进斩首"
            )
        case .deepBattle:
            return DoctrineAIProfile(
                doctrineId: .deepBattle,
                primaryOperationalDoctrine: .schwerpunktBreakthrough,
                fallbackDefensiveDoctrine: .echelonRiverMountainDefense,
                preferredGambits: [.counterPocketSurge, .winterExhaustionStrike, .tenSidesAmbush],
                preferredUnitPriority: [.heavyShock, .fireSupport, .lineInfantry, .fastMobile],
                spearheadCorpsCap: 6, reserveRatioTarget: 0.25, assaultConcentrationMult: 1.06,
                superFortBypassPreference: 0.55, encirclementAggression: 1.30, reliefReadinessBias: 0.00,
                maritimeProjectionBias: 0.55, airIntegrationBias: 1.15, culminationCaution: 0.72,
                tacticalFlavorNote: "重炮破口、多梯队连续投入大纵深扩张，辅以严冬大反攻"
            )
        case .protractedGuerrilla:
            return DoctrineAIProfile(
                doctrineId: .protractedGuerrilla,
                primaryOperationalDoctrine: .deepGuerrillaRaiding,
                fallbackDefensiveDoctrine: .scorchedEarthAttrition,
                preferredGambits: [.fireSupplyRaid, .scorchedDelayTrap, .weiJiuZhaoIndirect],
                preferredUnitPriority: [.fastMobile, .lineInfantry, .militiaGarrison],
                spearheadCorpsCap: 3, reserveRatioTarget: 0.26, assaultConcentrationMult: 1.24,
                superFortBypassPreference: 0.95, encirclementAggression: 1.15, reliefReadinessBias: 0.10,
                maritimeProjectionBias: 0.45, airIntegrationBias: 0.65, culminationCaution: 0.88,
                tacticalFlavorNote: "避实击虚、敌后破袭粮道与坚壁清野，绝不在敌强锋下硬拼消耗"
            )
        case .carrierTaskForce:
            return DoctrineAIProfile(
                doctrineId: .carrierTaskForce,
                primaryOperationalDoctrine: .feintAndMainAxisSurprise,
                fallbackDefensiveDoctrine: .echelonRiverMountainDefense,
                preferredGambits: [.portSeizureStrangle, .strikeAtHalfCrossing, .leapfrogFortress],
                preferredUnitPriority: [.fastMobile, .heavyShock, .fireSupport],
                spearheadCorpsCap: 4, reserveRatioTarget: 0.22, assaultConcentrationMult: 1.08,
                superFortBypassPreference: 0.80, encirclementAggression: 1.12, reliefReadinessBias: 0.00,
                maritimeProjectionBias: 1.50, airIntegrationBias: 1.45, culminationCaution: 0.78,
                tacticalFlavorNote: "以绝对海空制权护航两栖夺港、封锁断粮并绕过孤立强敌"
            )
        case .wolfpack:
            return DoctrineAIProfile(
                doctrineId: .wolfpack,
                primaryOperationalDoctrine: .deepGuerrillaRaiding,
                fallbackDefensiveDoctrine: .fabianLureAndCounterPocket,
                preferredGambits: [.portSeizureStrangle, .fireSupplyRaid, .bridgeCutIsolation],
                preferredUnitPriority: [.fastMobile, .lineInfantry, .fireSupport],
                spearheadCorpsCap: 4, reserveRatioTarget: 0.22, assaultConcentrationMult: 1.12,
                superFortBypassPreference: 0.85, encirclementAggression: 1.22, reliefReadinessBias: 0.04,
                maritimeProjectionBias: 1.35, airIntegrationBias: 0.95, culminationCaution: 0.76,
                tacticalFlavorNote: "海军破交猎杀运兵船与商路，陆上专剪敌海港与后勤咽喉"
            )
        case .superiorFirepower:
            return DoctrineAIProfile(
                doctrineId: .superiorFirepower,
                primaryOperationalDoctrine: .schwerpunktBreakthrough,
                fallbackDefensiveDoctrine: .echelonRiverMountainDefense,
                preferredGambits: [.kurumaWheelRotation, .reverseHostAssault, .portSeizureStrangle],
                preferredUnitPriority: [.fireSupport, .lineInfantry, .heavyShock, .eliteGuard],
                spearheadCorpsCap: 5, reserveRatioTarget: 0.24, assaultConcentrationMult: 1.15,
                superFortBypassPreference: 0.35, encirclementAggression: 1.05, reliefReadinessBias: -0.06,
                maritimeProjectionBias: 1.10, airIntegrationBias: 1.35, culminationCaution: 0.84,
                tacticalFlavorNote: "密集重炮与空中火力覆盖先行消耗，以压倒性交换比稳步推进"
            )
        case .grandBattleplan:
            return DoctrineAIProfile(
                doctrineId: .grandBattleplan,
                primaryOperationalDoctrine: .echelonRiverMountainDefense,
                fallbackDefensiveDoctrine: .echelonRiverMountainDefense,
                preferredGambits: [.mutualCampSupport, .reverseHostAssault, .kurumaWheelRotation],
                preferredUnitPriority: [.lineInfantry, .fireSupport, .militiaGarrison, .eliteGuard],
                spearheadCorpsCap: 4, reserveRatioTarget: 0.28, assaultConcentrationMult: 1.28,
                superFortBypassPreference: 0.45, encirclementAggression: 0.96, reliefReadinessBias: -0.10,
                maritimeProjectionBias: 0.90, airIntegrationBias: 1.05, culminationCaution: 0.92,
                tacticalFlavorNote: "严密三道纵深防线与同步 H-Hour 大会战，极低容错杜绝乒乓拉锯"
            )
        case .classicalManeuver:
            return DoctrineAIProfile(
                doctrineId: .classicalManeuver,
                primaryOperationalDoctrine: .interiorLinesDefeatInDetail,
                fallbackDefensiveDoctrine: .fabianLureAndCounterPocket,
                preferredGambits: [.obliqueOrderFlank, .weiJiuZhaoIndirect, .hammerAndAnvil],
                preferredUnitPriority: [.lineInfantry, .fastMobile, .eliteGuard, .fireSupport],
                spearheadCorpsCap: 4, reserveRatioTarget: 0.22, assaultConcentrationMult: 1.04,
                superFortBypassPreference: 0.72, encirclementAggression: 1.28, reliefReadinessBias: -0.05,
                maritimeProjectionBias: 0.85, airIntegrationBias: 0.85, culminationCaution: 0.74,
                tacticalFlavorNote: "斜行卷翼、内线各各击破与声东击西，兼具优雅机动与稳固法度"
            )
        case .islandHopping:
            return DoctrineAIProfile(
                doctrineId: .islandHopping,
                primaryOperationalDoctrine: .feintAndMainAxisSurprise,
                fallbackDefensiveDoctrine: .echelonRiverMountainDefense,
                preferredGambits: [.leapfrogFortress, .portSeizureStrangle, .strikeAtHalfCrossing],
                preferredUnitPriority: [.fastMobile, .heavyShock, .fireSupport],
                spearheadCorpsCap: 4, reserveRatioTarget: 0.20, assaultConcentrationMult: 1.06,
                superFortBypassPreference: 0.94, encirclementAggression: 1.18, reliefReadinessBias: -0.04,
                maritimeProjectionBias: 1.55, airIntegrationBias: 1.40, culminationCaution: 0.76,
                tacticalFlavorNote: "四阶段蛙跳越岛夺港，绕开孤立强敌堡垒直锁敌海运生命线"
            )
        case .siegeArtillery:
            return DoctrineAIProfile(
                doctrineId: .siegeArtillery,
                primaryOperationalDoctrine: .schwerpunktBreakthrough,
                fallbackDefensiveDoctrine: .echelonRiverMountainDefense,
                preferredGambits: [.portSeizureStrangle, .kurumaWheelRotation, .tenSidesAmbush],
                preferredUnitPriority: [.fireSupport, .heavyShock, .lineInfantry],
                spearheadCorpsCap: 5, reserveRatioTarget: 0.22, assaultConcentrationMult: 1.16,
                superFortBypassPreference: 0.18, encirclementAggression: 1.02, reliefReadinessBias: -0.02,
                maritimeProjectionBias: 0.80, airIntegrationBias: 1.00, culminationCaution: 0.80,
                tacticalFlavorNote: "集中重炮群专啃名城坚塞，辅以步兵护翼阻援打援步步为营"
            )
        case .cataphractShock:
            return DoctrineAIProfile(
                doctrineId: .cataphractShock,
                primaryOperationalDoctrine: .schwerpunktBreakthrough,
                fallbackDefensiveDoctrine: .fabianLureAndCounterPocket,
                preferredGambits: [.hammerAndAnvil, .decapitationThrust, .strikeAtHalfCrossing],
                preferredUnitPriority: [.heavyShock, .fastMobile, .eliteGuard],
                spearheadCorpsCap: 4, reserveRatioTarget: 0.18, assaultConcentrationMult: 0.96,
                superFortBypassPreference: 0.70, encirclementAggression: 1.24, reliefReadinessBias: -0.06,
                maritimeProjectionBias: 0.60, airIntegrationBias: 0.85, culminationCaution: 0.64,
                tacticalFlavorNote: "具装重甲集群正面冲阵劈开战线，轻骑翼侧紧随收割追击"
            )
        case .steppeNomadHorde:
            return DoctrineAIProfile(
                doctrineId: .steppeNomadHorde,
                primaryOperationalDoctrine: .cannaeDoubleEnvelopment,
                fallbackDefensiveDoctrine: .fabianLureAndCounterPocket,
                preferredGambits: [.fireSupplyRaid, .bridgeCutIsolation, .counterPocketSurge],
                preferredUnitPriority: [.fastMobile, .heavyShock, .eliteGuard],
                spearheadCorpsCap: 5, reserveRatioTarget: 0.20, assaultConcentrationMult: 0.94,
                superFortBypassPreference: 0.95, encirclementAggression: 1.50, reliefReadinessBias: 0.02,
                maritimeProjectionBias: 0.35, airIntegrationBias: 0.70, culminationCaution: 0.62,
                tacticalFlavorNote: "大范围铁骑迂回诈败、断粮切桥与千里大合围，专克笨重正面步阵"
            )
        case .peoplesWar:
            return DoctrineAIProfile(
                doctrineId: .peoplesWar,
                primaryOperationalDoctrine: .fabianLureAndCounterPocket,
                fallbackDefensiveDoctrine: .scorchedEarthAttrition,
                preferredGambits: [.scorchedDelayTrap, .counterPocketSurge, .mutualCampSupport],
                preferredUnitPriority: [.lineInfantry, .militiaGarrison, .fastMobile],
                spearheadCorpsCap: 4, reserveRatioTarget: 0.28, assaultConcentrationMult: 1.22,
                superFortBypassPreference: 0.85, encirclementAggression: 1.20, reliefReadinessBias: -0.08,
                maritimeProjectionBias: 0.50, airIntegrationBias: 0.75, culminationCaution: 0.90,
                tacticalFlavorNote: "以辽阔纵深与顽强守城耗尽入侵者锐气，再四面合围反攻光复山河"
            )
        case .airLandBattle:
            return DoctrineAIProfile(
                doctrineId: .airLandBattle,
                primaryOperationalDoctrine: .cannaeDoubleEnvelopment,
                fallbackDefensiveDoctrine: .interiorLinesDefeatInDetail,
                preferredGambits: [.decapitationThrust, .bridgeCutIsolation, .concealedFlankBypass],
                preferredUnitPriority: [.fastMobile, .heavyShock, .fireSupport, .eliteGuard],
                spearheadCorpsCap: 5, reserveRatioTarget: 0.20, assaultConcentrationMult: 0.98,
                superFortBypassPreference: 0.86, encirclementAggression: 1.42, reliefReadinessBias: -0.08,
                maritimeProjectionBias: 1.25, airIntegrationBias: 1.55, culminationCaution: 0.76,
                tacticalFlavorNote: "现代海空陆立体协同：先制空遮断二梯队，再装甲与空降同步垂直合围！"
            )
        }
    }

    /// 针对敌国军事学说返回实时反制调节建议（供 `GrandMilitaryCoordinatorV2` 调参）。
    public static func counterAdjustments(against enemyDoctrine: MilitaryDoctrines.DoctrineId) -> (extraReserve: Double, extraFlankGuard: Double, preferCounterRaid: Bool) {
        switch enemyDoctrine {
        case .blitzkrieg, .steppeNomadHorde, .airLandBattle, .cataphractShock:
            return (0.05, 0.35, false)
        case .siegeArtillery, .grandBattleplan, .superiorFirepower:
            return (0.02, 0.10, true)
        case .carrierTaskForce, .islandHopping, .wolfpack:
            return (0.03, 0.15, false)
        case .protractedGuerrilla, .peoplesWar:
            return (0.04, 0.20, false)
        case .deepBattle, .classicalManeuver:
            return (0.04, 0.25, true)
        }
    }
}
