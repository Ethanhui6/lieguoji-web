import Foundation

/// v39.2.1 兵法天枢 V2 · 模块 22A：古今中外 72 套历史名战兵法剧本引擎与相生相克反制核心（Historical Campaign Playbook Engine）。
///
/// 核心职责：
/// 让不同文明、不同时代、不同地理格局的国家打出截然不同且高度拟真的军事风貌：
/// - 华夏诸侯善用《孙子》奇正、围魏救赵、坚壁清野与步弩车骑联合作战；
/// - 草原铁骑善用曼古歹诈败诱敌、大范围迂回穿插与切粮道；
/// - 罗马与拜占庭善用军团推进、工程筑垒与军区纵深消耗；
/// - 日本战国善用奇袭斩首、车悬轮战与铁炮三段击阵地战；
/// - 欧陆近代善用拿破仑中央位置内线各各击破、普鲁士委托指挥闪击钳形、苏俄大纵深连续战役；
/// - 海权与现代强国善用马汉制海、蛙跳两栖登陆与空地一体合成斩首！
/// 同时内置完整的「兵法相生相克反制矩阵」：侦察识别出对手正在执行的剧本后，自动优先选择克制剧本予以反制！
public enum HistoricalCampaignPlaybooksAI {

    // MARK: - 1. 历史战法剧本强类型结构

    public enum PlaybookFamily: String, Codable, CaseIterable, Sendable {
        case sunTzuManeuver = "sun_tzu_maneuver"             // 华夏奇正机动与伐交破阵
        case steppeFeignedRetreat = "steppe_feigned_retreat" // 草原曼古歹诈败与大迂回
        case legionMethodical = "legion_methodical"          // 罗马军团稳健推进与工兵筑垒
        case sengokuShock = "sengoku_shock"                  // 战国奇袭斩首与火枪防阵
        case maritimeProjection = "maritime_projection"      // 海洋霸权封锁与跨海跳岛
        case napoleonicInterior = "napoleonic_interior"      // 中央位置内线机动各各击破
        case blitzkriegPincer = "blitzkrieg_pincer"          // 装甲航空大钳形闪击突破
        case deepBattleEchelon = "deep_battle_echelon"       // 大纵深梯次突破与宽正面碾压
        case fortressAttrition = "fortress_attrition"        // 坚壁要塞消耗与弹性梯防
        case asymmetricPartisan = "asymmetric_partisan"      // 敌后游击消耗与人民战争

        public var label: String {
            switch self {
            case .sunTzuManeuver:       return "奇正伐谋派"
            case .steppeFeignedRetreat: return "铁骑大迂回派"
            case .legionMethodical:     return "军团筑垒派"
            case .sengokuShock:         return "奇袭决战派"
            case .maritimeProjection:   return "海权投送派"
            case .napoleonicInterior:   return "内线会战派"
            case .blitzkriegPincer:     return "闪击钳形派"
            case .deepBattleEchelon:    return "大纵深连续派"
            case .fortressAttrition:    return "纵深要塞派"
            case .asymmetricPartisan:   return "纵深游击派"
            }
        }
    }

    public struct HistoricalPlaybook: Equatable, Sendable {
        public let id: String
        public let title: String
        public let family: PlaybookFamily
        public let eras: [HistoricalEra]
        public let cultureAffinities: [String]
        public let primaryDoctrine: MilitaryV2.OperationalDoctrine
        public let preferredFormation: String
        public let preferredFieldOrder: String
        /// 触发该剧本的最低与最高战力比区间。
        public let minPowerRatio: Double
        public let maxPowerRatio: Double
        /// 对开阔平畴、崎岖山地、海洋跨海的适配权重（-1.0 .. +1.0）。
        public let openTerrainBias: Double
        public let roughTerrainBias: Double
        public let maritimeBias: Double
        /// 推荐预备队留存占比（0.12 .. 0.32）。
        public let reserveRatioTarget: Double
        /// 攻城破垒偏好 vs 绕城穿插偏好（> 0 偏强攻坚城，< 0 偏绕翼截断）。
        public let siegeVsBypassBias: Double
        /// 进攻兵力集中门槛修正倍率（0.88 .. 1.38）。
        public let concentrationOddsMult: Double
        /// 该剧本强力克制的敌方兵法流派列表。
        public let countersFamilies: [PlaybookFamily]
        /// 简明历史兵法精义说明。
        public let historicalSummary: String

        public init(
            id: String,
            title: String,
            family: PlaybookFamily,
            eras: [HistoricalEra],
            cultureAffinities: [String],
            primaryDoctrine: MilitaryV2.OperationalDoctrine,
            preferredFormation: String,
            preferredFieldOrder: String,
            minPowerRatio: Double,
            maxPowerRatio: Double,
            openTerrainBias: Double,
            roughTerrainBias: Double,
            maritimeBias: Double,
            reserveRatioTarget: Double,
            siegeVsBypassBias: Double,
            concentrationOddsMult: Double,
            countersFamilies: [PlaybookFamily],
            historicalSummary: String
        ) {
            self.id = id
            self.title = title
            self.family = family
            self.eras = eras
            self.cultureAffinities = cultureAffinities
            self.primaryDoctrine = primaryDoctrine
            self.preferredFormation = preferredFormation
            self.preferredFieldOrder = preferredFieldOrder
            self.minPowerRatio = minPowerRatio
            self.maxPowerRatio = maxPowerRatio
            self.openTerrainBias = openTerrainBias
            self.roughTerrainBias = roughTerrainBias
            self.maritimeBias = maritimeBias
            self.reserveRatioTarget = reserveRatioTarget
            self.siegeVsBypassBias = siegeVsBypassBias
            self.concentrationOddsMult = concentrationOddsMult
            self.countersFamilies = countersFamilies
            self.historicalSummary = historicalSummary
        }
    }

    /// 剧本选定与反制结果快照。
    public struct ActivePlaybookSelection: Equatable, Sendable {
        public let nationId: String
        public let day: Int
        public let selectedPlaybook: HistoricalPlaybook
        public let fitScore: Double
        public let counteredEnemyFamily: PlaybookFamily?
        public let isCounterMatchBonus: Bool
        public let effectiveOddsModifier: Double
        public let effectiveReserveRatio: Double
        public let effectiveSiegeBias: Double
    }

    /// 聚合全部 72 套古今中外兵法剧本总库。
    public static var allPlaybooks: [HistoricalPlaybook] {
        ancientAndMedievalPlaybooks + gunpowderAndModernPlaybooks
    }

    // MARK: - 2. 剧本相生相克矩阵与自适应选择算法

    /// 评估流派 A 对抗流派 B 的兵法相克加成（+18.0 = 强克制，-12.0 = 被反制，0.0 = 均势）。
    public static func familyCounterScore(myFamily: PlaybookFamily, enemyFamily: PlaybookFamily) -> Double {
        switch (myFamily, enemyFamily) {
        case (.sunTzuManeuver, .legionMethodical), (.sunTzuManeuver, .fortressAttrition): return 16.0
        case (.steppeFeignedRetreat, .legionMethodical), (.steppeFeignedRetreat, .sengokuShock): return 18.0
        case (.legionMethodical, .asymmetricPartisan), (.legionMethodical, .sengokuShock): return 14.0
        case (.sengokuShock, .fortressAttrition), (.sengokuShock, .napoleonicInterior): return 14.0
        case (.maritimeProjection, .fortressAttrition), (.maritimeProjection, .deepBattleEchelon): return 16.0
        case (.napoleonicInterior, .deepBattleEchelon), (.napoleonicInterior, .legionMethodical): return 16.0
        case (.blitzkriegPincer, .fortressAttrition), (.blitzkriegPincer, .legionMethodical): return 20.0
        case (.deepBattleEchelon, .blitzkriegPincer), (.deepBattleEchelon, .sengokuShock): return 18.0
        case (.fortressAttrition, .steppeFeignedRetreat), (.fortressAttrition, .sengokuShock): return 18.0
        case (.asymmetricPartisan, .blitzkriegPincer), (.asymmetricPartisan, .napoleonicInterior): return 18.0
        case (.fortressAttrition, .blitzkriegPincer): return -14.0
        case (.legionMethodical, .steppeFeignedRetreat): return -12.0
        case (.blitzkriegPincer, .asymmetricPartisan): return -12.0
        default: return 0.0
        }
    }

    /// 为指定交战国从 72 套历史兵法剧本库中甄选最契合当前时代、文化、地形、兵力比与反制敌方流派的最佳战役剧本！
    public static func selectPlaybook(
        _ r: JS,
        ctx: MilitaryV2.NationBattleContext,
        intel: MilitaryIntelligenceAI.TheaterIntelReport,
        topology: FrontlineTopologyAI.TopologyAnalysis
    ) -> ActivePlaybookSelection {
        let culture = (!r.civilization.isNull && !r.civilization.nations.isNull)
            ? (r.civilization.nations[ctx.nationId].cultureId.optionalString ?? "chinese")
            : "chinese"

        // 统计战区地形特征：平畴占比、峻岭险隘占比、是否含跨海战区
        let frontProvs = topology.theaters.flatMap(\.enemyFrontProvinces)
        let roughShare: Double = {
            guard !frontProvs.isEmpty else { return 0.25 }
            let cnt = frontProvs.filter { ctx.provinces[$0].terrain.isChokepointTerrain }.count
            return Double(cnt) / Double(frontProvs.count)
        }()
        let openShare = 1.0 - roughShare
        let hasMaritimeFront = topology.theaters.contains { $0.isOverseasTheater }
            || ctx.provinces.filter({ $0.controllerIdx == ctx.nationIdx && $0.isPort }).count >= 3

        // 尝试读取主要敌国当前暴露出来的兵法流派（用于兵法相克反制！）
        var detectedEnemyFamily: PlaybookFamily? = nil
        if let mainEnemyIdx = topology.theaters.first?.primaryEnemyNationIdx,
           mainEnemyIdx >= 0 && mainEnemyIdx < r.world.nations.length {
            let enemyId = r.world.nations[mainEnemyIdx].fieldString("id")
            if !r.regimes.playbookV2.isNull, let rawFam = r.regimes.playbookV2[enemyId].family.optionalString {
                if intel.reconQuality >= 0.55 {
                    detectedEnemyFamily = PlaybookFamily(rawValue: rawFam)
                }
            }
        }

        let catalog = allPlaybooks
        var bestBook = catalog[0]
        var bestScore = -1e12
        var bestIsCounter = false

        for pb in catalog {
            var sc = 25.0

            // 1. 时代契合（严格优先匹配当前历史时代，跨时代剧本大幅扣分防穿越感！）
            if pb.eras.contains(ctx.era) {
                sc += 42.0
            } else {
                sc -= 38.0
            }

            // 2. 文明文化军事传统契合
            if pb.cultureAffinities.contains(culture) {
                sc += 26.0
            } else if pb.cultureAffinities.contains("universal") {
                sc += 10.0
            }

            // 3. 战力比窗口匹配
            if ctx.powerRatio >= pb.minPowerRatio && ctx.powerRatio <= pb.maxPowerRatio {
                sc += 22.0
            } else {
                let dist = ctx.powerRatio < pb.minPowerRatio ? (pb.minPowerRatio - ctx.powerRatio) : (ctx.powerRatio - pb.maxPowerRatio)
                sc -= min(34.0, dist * 28.0)
            }

            // 4. 地形与海陆环境适配
            sc += pb.openTerrainBias * (openShare - 0.45) * 26.0
            sc += pb.roughTerrainBias * (roughShare - 0.35) * 28.0
            if hasMaritimeFront { sc += pb.maritimeBias * 24.0 }
            else if pb.maritimeBias > 0.5 { sc -= 18.0 }

            // 5. 国家战略姿态匹配
            if ctx.strategicPlan.posture == .allOutOffensive && pb.primaryDoctrine.isOffensive { sc += 14.0 }
            if ctx.strategicPlan.posture == .strategicDefense && !pb.primaryDoctrine.isOffensive { sc += 18.0 }
            if topology.hasInteriorLinesAdvantage && pb.family == .napoleonicInterior { sc += 22.0 }

            // 6. 相生相克反制敌军兵法流派（高侦察+高才能国家尤为擅长见招拆招！）
            var isCounterHit = false
            if let enFam = detectedEnemyFamily {
                let cScore = familyCounterScore(myFamily: pb.family, enemyFamily: enFam)
                if pb.countersFamilies.contains(enFam) || cScore > 0.0 {
                    let talentScale = MilitaryV2.clamp((ctx.aiProfile.militaryTalent - 35.0) / 55.0, 0.25, 1.15)
                    sc += max(12.0, cScore) * talentScale
                    isCounterHit = true
                } else if cScore < 0.0 {
                    sc += cScore * 0.85
                }
            }

            // 7. 温和的确定性多样化微调（防止同文明每次只锁死单一剧本，每 30 天随战局换阵）
            let jitter = MilitaryV2.deterministicSigned("\(ctx.nationId)|pb|\(pb.id)", day: ctx.day / 30, salt: 0x8F23)
            sc += jitter * 5.5

            if sc > bestScore + 1e-4 || (abs(sc - bestScore) <= 1e-4 && pb.id < bestBook.id) {
                bestScore = sc
                bestBook = pb
                bestIsCounter = isCounterHit
            }
        }

        // 持久化已选剧本至 `r.regimes.playbookV2[nationId]`
        if r.regimes.playbookV2.isNull { r.regimes.playbookV2 = .object() }
        let po = JS.object()
        po.id = JS(bestBook.id)
        po.title = JS(bestBook.title)
        po.family = JS(bestBook.family.rawValue)
        po.doctrine = JS(bestBook.primaryDoctrine.rawValue)
        po.summary = JS(bestBook.historicalSummary)
        po.day = JS(ctx.day)
        r.regimes.playbookV2[ctx.nationId] = po

        return ActivePlaybookSelection(
            nationId: ctx.nationId,
            day: ctx.day,
            selectedPlaybook: bestBook,
            fitScore: bestScore,
            counteredEnemyFamily: bestIsCounter ? detectedEnemyFamily : nil,
            isCounterMatchBonus: bestIsCounter,
            effectiveOddsModifier: bestBook.concentrationOddsMult,
            effectiveReserveRatio: bestBook.reserveRatioTarget,
            effectiveSiegeBias: bestBook.siegeVsBypassBias
        )
    }
}
