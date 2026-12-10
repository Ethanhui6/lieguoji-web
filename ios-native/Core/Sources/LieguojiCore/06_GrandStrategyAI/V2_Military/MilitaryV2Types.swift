import Foundation

/// v39.2.1 「兵法天枢 V2」全栈军队智能公共基础类型、兰彻斯特战损预测器、时代兵法矩阵与确定性数学库。
/// 所有 `V2_Military` 子引擎共享本文件的强类型数据结构，严格零浮点非确定性、零外部随机数、零 Golden 影响。
public enum MilitaryV2 {

    // MARK: - 1. 确定性哈希与伪随机采样（100% 可重放）

    @inline(__always)
    public static func fnv1a64(_ text: String, seed: UInt64 = 14695981039346656037) -> UInt64 {
        var h = seed
        for b in text.utf8 {
            h ^= UInt64(b)
            h &*= 1099511628211
        }
        return h
    }

    @inline(__always)
    public static func deterministicUnit(_ key: String, day: Int, salt: UInt64 = 0) -> Double {
        var h = fnv1a64(key, seed: 14695981039346656037 ^ salt)
        h ^= UInt64(bitPattern: Int64(day)) &* 0x9E3779B97F4A7C15
        h ^= h >> 30
        h &*= 0xBF58476D1CE4E5B9
        h ^= h >> 27
        h &*= 0x94D049BB133111EB
        h ^= h >> 31
        let masked = h & 0x001F_FFFF_FFFF_FFFF
        return Double(masked) / Double(0x0020_0000_0000_0000 as UInt64)
    }

    @inline(__always)
    public static func deterministicSigned(_ key: String, day: Int, salt: UInt64 = 0) -> Double {
        deterministicUnit(key, day: day, salt: salt) * 2.0 - 1.0
    }

    @inline(__always)
    public static func clamp(_ v: Double, _ lo: Double, _ hi: Double) -> Double {
        guard v.isFinite else { return lo }
        return min(hi, max(lo, v))
    }

    @inline(__always)
    public static func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double {
        let k = clamp(t, 0.0, 1.0)
        return a + (b - a) * k
    }

    @inline(__always)
    public static func smoothstep(_ edge0: Double, _ edge1: Double, _ x: Double) -> Double {
        guard edge1 > edge0 else { return x >= edge1 ? 1.0 : 0.0 }
        let t = clamp((x - edge0) / (edge1 - edge0), 0.0, 1.0)
        return t * t * (3.0 - 2.0 * t)
    }

    // MARK: - 2. 时代战争形态参数矩阵（古代 / 中古 / 火药 / 一战 / 二战 / 现代）

    public struct EraWarfareProfile: Equatable, Sendable {
        public let era: HistoricalEra
        /// 有效突破宽度（每条突破轴线最适宜同时投入的军团数量）。
        public let optimalSpearheadCorps: Int
        /// 典型战役持续周期（天）。
        public let campaignCycleDays: Int
        /// 要塞正面强攻折损权重（一战壕沟期极高，二战机械化下降）。
        public let fortFrontalPenalty: Double
        /// 大河强渡战术代价权重。
        public let riverCrossingFriction: Double
        /// 严冬与泥泞对进攻的滞涩系数。
        public let seasonalAttritionWeight: Double
        /// 战略预备队推荐占比（0.15–0.28）。
        public let recommendedReserveShare: Double
        /// 侧翼钳形合围战术偏好倍率。
        public let encirclementAffinity: Double
        /// 跨海两栖与海权联合作战权重。
        public let amphibiousAffinity: Double
        /// 航空制空与近距空中支援权重（古代为 0）。
        public let airIntegrationWeight: Double
        /// 防拉锯乒乓最小兵力优势门槛（默认 1.25–1.42）。
        public let antiPingPongOddsFloor: Double
        /// 纵深补给线脆弱度系数（现代机械化部队对油弹补给最敏感）。
        public let logisticsSensitivity: Double
        /// 残军轮换撤出前线阈值（剩余兵力占比）。
        public let rotationHealthFloor: Double

        public init(
            era: HistoricalEra,
            optimalSpearheadCorps: Int,
            campaignCycleDays: Int,
            fortFrontalPenalty: Double,
            riverCrossingFriction: Double,
            seasonalAttritionWeight: Double,
            recommendedReserveShare: Double,
            encirclementAffinity: Double,
            amphibiousAffinity: Double,
            airIntegrationWeight: Double,
            antiPingPongOddsFloor: Double,
            logisticsSensitivity: Double,
            rotationHealthFloor: Double
        ) {
            self.era = era
            self.optimalSpearheadCorps = optimalSpearheadCorps
            self.campaignCycleDays = campaignCycleDays
            self.fortFrontalPenalty = fortFrontalPenalty
            self.riverCrossingFriction = riverCrossingFriction
            self.seasonalAttritionWeight = seasonalAttritionWeight
            self.recommendedReserveShare = recommendedReserveShare
            self.encirclementAffinity = encirclementAffinity
            self.amphibiousAffinity = amphibiousAffinity
            self.airIntegrationWeight = airIntegrationWeight
            self.antiPingPongOddsFloor = antiPingPongOddsFloor
            self.logisticsSensitivity = logisticsSensitivity
            self.rotationHealthFloor = rotationHealthFloor
        }
    }

    /// 按历史时代返回完整的作战形态参数矩阵。
    public static func eraProfile(for era: HistoricalEra) -> EraWarfareProfile {
        switch era {
        case .antiquity:
            return EraWarfareProfile(
                era: .antiquity,
                optimalSpearheadCorps: 3,
                campaignCycleDays: 28,
                fortFrontalPenalty: 1.28,
                riverCrossingFriction: 1.32,
                seasonalAttritionWeight: 1.25,
                recommendedReserveShare: 0.18,
                encirclementAffinity: 1.18,
                amphibiousAffinity: 0.65,
                airIntegrationWeight: 0.0,
                antiPingPongOddsFloor: 1.25,
                logisticsSensitivity: 1.05,
                rotationHealthFloor: 0.36
            )
        case .medieval:
            return EraWarfareProfile(
                era: .medieval,
                optimalSpearheadCorps: 3,
                campaignCycleDays: 32,
                fortFrontalPenalty: 1.42,
                riverCrossingFriction: 1.28,
                seasonalAttritionWeight: 1.30,
                recommendedReserveShare: 0.20,
                encirclementAffinity: 1.12,
                amphibiousAffinity: 0.72,
                airIntegrationWeight: 0.0,
                antiPingPongOddsFloor: 1.28,
                logisticsSensitivity: 1.02,
                rotationHealthFloor: 0.38
            )
        case .gunpowder:
            return EraWarfareProfile(
                era: .gunpowder,
                optimalSpearheadCorps: 4,
                campaignCycleDays: 26,
                fortFrontalPenalty: 1.22,
                riverCrossingFriction: 1.18,
                seasonalAttritionWeight: 1.18,
                recommendedReserveShare: 0.22,
                encirclementAffinity: 1.24,
                amphibiousAffinity: 1.12,
                airIntegrationWeight: 0.0,
                antiPingPongOddsFloor: 1.26,
                logisticsSensitivity: 1.12,
                rotationHealthFloor: 0.40
            )
        case .ww1:
            return EraWarfareProfile(
                era: .ww1,
                optimalSpearheadCorps: 5,
                campaignCycleDays: 34,
                fortFrontalPenalty: 1.62,
                riverCrossingFriction: 1.24,
                seasonalAttritionWeight: 1.22,
                recommendedReserveShare: 0.26,
                encirclementAffinity: 1.08,
                amphibiousAffinity: 0.96,
                airIntegrationWeight: 0.45,
                antiPingPongOddsFloor: 1.38,
                logisticsSensitivity: 1.24,
                rotationHealthFloor: 0.44
            )
        case .ww2:
            return EraWarfareProfile(
                era: .ww2,
                optimalSpearheadCorps: 5,
                campaignCycleDays: 22,
                fortFrontalPenalty: 1.12,
                riverCrossingFriction: 1.10,
                seasonalAttritionWeight: 1.28,
                recommendedReserveShare: 0.22,
                encirclementAffinity: 1.45,
                amphibiousAffinity: 1.28,
                airIntegrationWeight: 1.18,
                antiPingPongOddsFloor: 1.26,
                logisticsSensitivity: 1.36,
                rotationHealthFloor: 0.42
            )
        case .modern:
            return EraWarfareProfile(
                era: .modern,
                optimalSpearheadCorps: 4,
                campaignCycleDays: 18,
                fortFrontalPenalty: 1.02,
                riverCrossingFriction: 0.95,
                seasonalAttritionWeight: 0.95,
                recommendedReserveShare: 0.20,
                encirclementAffinity: 1.38,
                amphibiousAffinity: 1.35,
                airIntegrationWeight: 1.42,
                antiPingPongOddsFloor: 1.24,
                logisticsSensitivity: 1.42,
                rotationHealthFloor: 0.45
            )
        }
    }

    // MARK: - 3. 兵种战场职责与协同表

    public enum UnitTacticalClass: String, Codable, CaseIterable, Sendable {
        case lineInfantry = "line_infantry"       // 线列/步兵主力：占线、守城、拉锯持久战
        case heavyShock = "heavy_shock"           // 重装突击/装甲集群：突破要塞与正面缺口
        case fastMobile = "fast_mobile"           // 轻骑/机步/突击骑兵：钳形穿插、切粮道、追击
        case fireSupport = "fire_support"         // 弓弩/重炮/火箭炮：破城、阵地压制
        case eliteGuard = "elite_guard"           // 精锐近卫/王牌师：关键方向定海神针
        case militiaGarrison = "militia_garrison" // 卫戍守备/乡勇：固守后方与巩固占领区

        public var label: String {
            switch self {
            case .lineInfantry:    return "主力步阵"
            case .heavyShock:      return "重装突击"
            case .fastMobile:      return "高速穿插"
            case .fireSupport:     return "炮火支援"
            case .eliteGuard:      return "王牌近卫"
            case .militiaGarrison: return "地方守备"
            }
        }
    }

    /// 将游戏内兵种键与五部编制映射为统一 V2 战术兵种分类。
    public static func classifyUnit(unitKey: String, branch: Regimes.ArmyBranch? = nil) -> UnitTacticalClass {
        if let branch {
            switch branch {
            case .guardCorps: return .eliteGuard
            case .siege:      return .fireSupport
            case .vanguard:   return .fastMobile
            case .garrison:   return .militiaGarrison
            case .field:      break
            }
        }
        if unitKey == "Elite" { return .eliteGuard }
        if let spec = UnitKinds.byKey[unitKey] {
            switch spec.role {
            case .cavalry, .horseArcher: return .fastMobile
            case .heavy:                 return spec.speed >= 1.15 ? .fastMobile : .heavyShock
            case .elephant:              return .heavyShock
            case .elite:                 return .eliteGuard
            case .archer, .crossbow:     return .fireSupport
            case .shield, .spear:        return .lineInfantry
            case .infantry:              return .lineInfantry
            }
        }
        let lower = unitKey.lowercased()
        if lower.contains("cav") || lower.contains("armor") || lower.contains("tank") || lower.contains("mech") || lower.contains("motor") {
            return .fastMobile
        }
        if lower.contains("art") || lower.contains("siege") || lower.contains("cannon") || lower.contains("arch") {
            return .fireSupport
        }
        if lower.contains("guard") || lower.contains("elite") {
            return .eliteGuard
        }
        return .lineInfantry
    }

    // MARK: - 4. 地形与季节战术修正表

    public struct TerrainTacticalProfile: Equatable, Sendable {
        public let biomeId: Int
        public let isMountain: Bool
        public let hasMajorRiver: Bool
        public let attackMultiplier: Double
        public let defenseMultiplier: Double
        public let mobileSpeedFactor: Double
        public let encirclementEase: Double
        public let supplyThroughput: Double
        public let ambushBonus: Double

        public var isChokepointTerrain: Bool {
            isMountain || hasMajorRiver || biomeId == 11 || biomeId == 12
        }
    }

    /// 精确计算单个州郡对攻守、机动、穿插与补给吞吐的综合地形参数。
    public static func terrainTacticalProfile(biome: Int, isMountain: Bool, hasMajorRiver: Bool, month: Int) -> TerrainTacticalProfile {
        let season = WorldSeason.of(month: month)
        var atk = 1.0
        var def = 1.0
        var mob = 1.0
        var enc = 1.0
        var sup = 1.0
        var amb = 0.0

        switch biome {
        case 0: // 海滨
            atk = 0.98; def = 1.04; mob = 1.00; enc = 0.86; sup = 1.12; amb = 0.02
        case 1: // 炎热荒漠
            atk = 0.92; def = 0.96; mob = 0.88; enc = 1.10; sup = 0.62; amb = 0.06
        case 2: // 寒冷荒漠
            atk = 0.90; def = 1.02; mob = 0.84; enc = 1.05; sup = 0.58; amb = 0.08
        case 3, 4: // 稀树草原 / 草原平畴（最宜大纵深穿插与双翼包抄）
            atk = 1.06; def = 0.96; mob = 1.18; enc = 1.28; sup = 1.15; amb = 0.00
        case 5, 6: // 季雨林 / 温带森林
            atk = 0.94; def = 1.12; mob = 0.86; enc = 0.90; sup = 0.92; amb = 0.16
        case 7, 8: // 热带雨林 / 温带雨林
            atk = 0.84; def = 1.20; mob = 0.72; enc = 0.76; sup = 0.74; amb = 0.24
        case 9: // 针叶林
            atk = 0.88; def = 1.15; mob = 0.78; enc = 0.82; sup = 0.80; amb = 0.20
        case 10, 11: // 苔原 / 冰川
            atk = 0.78; def = 1.22; mob = 0.65; enc = 0.74; sup = 0.54; amb = 0.14
        case 12: // 沼泽
            atk = 0.76; def = 1.26; mob = 0.60; enc = 0.68; sup = 0.66; amb = 0.22
        default:
            break
        }

        if isMountain {
            atk *= 0.82
            def *= 1.28
            mob *= 0.68
            enc *= 0.72
            sup *= 0.74
            amb += 0.18
        }
        if hasMajorRiver {
            atk *= 0.84
            def *= 1.18
            mob *= 0.86
            enc *= 0.88
            sup *= 1.06 // 河流亦利于水路补给
        }

        // 季节耦合：深冬严寒与春季泥泞极大制约进攻锋芒
        switch season {
        case .winter:
            let coldZone = isMountain || biome == 2 || biome == 9 || biome == 10 || biome == 11
            atk *= coldZone ? 0.78 : 0.90
            mob *= coldZone ? 0.74 : 0.88
            sup *= coldZone ? 0.76 : 0.90
        case .spring:
            // 春融泥泞对湿地、沼泽、黑土草原机动略减
            if biome == 12 || biome == 6 || biome == 9 {
                mob *= 0.88
                atk *= 0.95
            }
        case .summer:
            if biome == 1 {
                sup *= 0.82
                atk *= 0.92
            } else {
                mob *= 1.04
            }
        case .autumn:
            sup *= 1.06 // 秋收粮草充沛，黄金战季
        }

        return TerrainTacticalProfile(
            biomeId: biome,
            isMountain: isMountain,
            hasMajorRiver: hasMajorRiver,
            attackMultiplier: clamp(atk, 0.55, 1.25),
            defenseMultiplier: clamp(def, 0.80, 1.75),
            mobileSpeedFactor: clamp(mob, 0.45, 1.30),
            encirclementEase: clamp(enc, 0.50, 1.40),
            supplyThroughput: clamp(sup, 0.42, 1.30),
            ambushBonus: clamp(amb, 0.0, 0.40)
        )
    }

    // MARK: - 5. 兰彻斯特战损与胜率预测引擎（Lanchester Hybrid Predictor）

    public struct CombatPredictionInput: Equatable, Sendable {
        public let attackerTroops: Double
        public let defenderFieldTroops: Double
        public let defenderGarrisonTroops: Double
        public let attackerQuality: Double
        public let defenderQuality: Double
        public let defenseLevel: Double
        public let terrain: TerrainTacticalProfile
        public let attackerAirAdvantage: Double // -0.25 .. +0.25
        public let attackerNavalSupport: Double // 0.0 .. 0.30
        public let isReliefPincerAgainstAttacker: Bool
        public let isCounterSiegeConsolidating: Bool
        public let isAmphibiousLanding: Bool
        public let attackerSupplyRatio: Double
        public let defenderSupplyRatio: Double
        public let attackerCombinedArmsBonus: Double // 0.0 .. 0.25
        public let defenderCombinedArmsBonus: Double // 0.0 .. 0.25

        public init(
            attackerTroops: Double,
            defenderFieldTroops: Double,
            defenderGarrisonTroops: Double,
            attackerQuality: Double = 1.0,
            defenderQuality: Double = 1.0,
            defenseLevel: Double = 1.0,
            terrain: TerrainTacticalProfile,
            attackerAirAdvantage: Double = 0.0,
            attackerNavalSupport: Double = 0.0,
            isReliefPincerAgainstAttacker: Bool = false,
            isCounterSiegeConsolidating: Bool = false,
            isAmphibiousLanding: Bool = false,
            attackerSupplyRatio: Double = 1.0,
            defenderSupplyRatio: Double = 1.0,
            attackerCombinedArmsBonus: Double = 0.0,
            defenderCombinedArmsBonus: Double = 0.0
        ) {
            self.attackerTroops = attackerTroops
            self.defenderFieldTroops = defenderFieldTroops
            self.defenderGarrisonTroops = defenderGarrisonTroops
            self.attackerQuality = attackerQuality
            self.defenderQuality = defenderQuality
            self.defenseLevel = defenseLevel
            self.terrain = terrain
            self.attackerAirAdvantage = attackerAirAdvantage
            self.attackerNavalSupport = attackerNavalSupport
            self.isReliefPincerAgainstAttacker = isReliefPincerAgainstAttacker
            self.isCounterSiegeConsolidating = isCounterSiegeConsolidating
            self.isAmphibiousLanding = isAmphibiousLanding
            self.attackerSupplyRatio = attackerSupplyRatio
            self.defenderSupplyRatio = defenderSupplyRatio
            self.attackerCombinedArmsBonus = attackerCombinedArmsBonus
            self.defenderCombinedArmsBonus = defenderCombinedArmsBonus
        }
    }

    public struct CombatPrediction: Equatable, Sendable {
        /// 攻方等效综合战力比（> 1.0 攻优，< 1.0 守优）。
        public let effectiveOddsRatio: Double
        /// 攻方胜率预测（0.0–1.0）。
        public let winProbability: Double
        /// 预估攻方伤亡比例（0.0–1.0）。
        public let expectedAttackerLossFrac: Double
        /// 预估守方伤亡比例（0.0–1.0）。
        public let expectedDefenderLossFrac: Double
        /// 预估攻克所需天数（野战 + 围城）。
        public let estimatedDaysToCapture: Double
        /// 综合战损性价比评分（高胜率、低己损、快破城为佳）。
        public let exchangeEfficiency: Double
        /// 是否属于「不可贸然单军硬冲」的高风险绞肉战。
        public let isMeatGrinder: Bool
    }

    /// 基于兰彻斯特混合律（野战开阔趋近平方律 N^1.55，山地要塞狭窄正面趋近线性律 N^1.12）
    /// 预测战役胜率、双向战损与破城天数，为战役规划、防乒乓门槛与解围调度提供统一数学依据。
    public static func predictCombat(_ input: CombatPredictionInput) -> CombatPrediction {
        let atkN = max(0.0, input.attackerTroops)
        let defField = max(0.0, input.defenderFieldTroops)
        let defGar = max(0.0, input.defenderGarrisonTroops)

        // 巩固期内守备军临时工事折合 0.72×，完整城防折合 1.08×
        let garMult = input.isCounterSiegeConsolidating ? 0.72 : (1.0 + max(0.0, input.defenseLevel - 1.0) * 0.10)
        let totalDefN = defField + defGar * garMult

        if atkN <= 1.0 {
            return CombatPrediction(
                effectiveOddsRatio: 0.0,
                winProbability: 0.0,
                expectedAttackerLossFrac: 1.0,
                expectedDefenderLossFrac: 0.0,
                estimatedDaysToCapture: 999.0,
                exchangeEfficiency: 0.0,
                isMeatGrinder: true
            )
        }
        if totalDefN <= 120.0 && input.defenseLevel <= 1.25 {
            return CombatPrediction(
                effectiveOddsRatio: 8.0,
                winProbability: 0.99,
                expectedAttackerLossFrac: 0.01,
                expectedDefenderLossFrac: 1.0,
                estimatedDaysToCapture: 1.0,
                exchangeEfficiency: 10.0,
                isMeatGrinder: false
            )
        }

        // 地形越崎岖/城防越高，战场正面越窄，兰彻斯特指数越接近线性（人数堆叠边际递减）
        let narrowness = clamp((input.terrain.isMountain ? 0.25 : 0.0)
            + (input.terrain.hasMajorRiver ? 0.12 : 0.0)
            + max(0.0, input.defenseLevel - 1.0) * 0.055, 0.0, 0.45)
        let lanchesterExp = 1.55 - narrowness * 0.95 // 1.12 .. 1.55

        var atkEff = input.attackerQuality
            * input.terrain.attackMultiplier
            * (0.55 + clamp(input.attackerSupplyRatio, 0.0, 1.0) * 0.45)
            * (1.0 + clamp(input.attackerAirAdvantage, -0.25, 0.25))
            * (1.0 + clamp(input.attackerNavalSupport, 0.0, 0.32))
            * (1.0 + clamp(input.attackerCombinedArmsBonus, 0.0, 0.25))
        if input.isAmphibiousLanding {
            let landingPenalty = 0.56 + clamp(input.attackerNavalSupport, 0.0, 0.32) * 1.15
            atkEff *= clamp(landingPenalty, 0.55, 0.94)
        }
        if input.isReliefPincerAgainstAttacker {
            atkEff *= 0.78
        }

        let fortBonus = input.isCounterSiegeConsolidating
            ? (1.0 + max(0.0, input.defenseLevel - 1.0) * 0.07)
            : (1.0 + max(0.0, input.defenseLevel - 1.0) * 0.16)
        var defEff = input.defenderQuality
            * input.terrain.defenseMultiplier
            * fortBonus
            * (0.58 + clamp(input.defenderSupplyRatio, 0.0, 1.0) * 0.42)
            * (1.0 - clamp(input.attackerAirAdvantage, 0.0, 0.25) * 0.35)
            * (1.0 + clamp(input.defenderCombinedArmsBonus, 0.0, 0.25))
        if input.isReliefPincerAgainstAttacker {
            defEff *= 1.14
        }

        let atkPower = pow(atkN, lanchesterExp) * max(0.20, atkEff)
        let defPower = pow(max(120.0, totalDefN), lanchesterExp) * max(0.20, defEff)
        let rawRatio = atkPower / max(1.0, defPower)
        let oddsRatio = clamp(pow(rawRatio, 1.0 / max(1.0, lanchesterExp)), 0.05, 12.0)

        // Logistic 胜率曲线（oddsRatio = 1.0 时 50%，1.35 时 ~77%，1.75 时 ~91%）
        let logOdds = log(max(0.05, oddsRatio))
        let winProb = clamp(1.0 / (1.0 + exp(-3.4 * logOdds)), 0.02, 0.99)

        let atkLoss: Double
        let defLoss: Double
        if oddsRatio >= 1.0 {
            let inv = 1.0 / oddsRatio
            atkLoss = clamp(0.10 + pow(inv, 1.45) * 0.52, 0.04, 0.78)
            defLoss = clamp(0.42 + (1.0 - inv) * 0.52, 0.35, 0.96)
        } else {
            atkLoss = clamp(0.42 + (1.0 - oddsRatio) * 0.48, 0.35, 0.94)
            defLoss = clamp(0.10 + pow(oddsRatio, 1.45) * 0.46, 0.05, 0.75)
        }

        // 估算破城所需天数：野战阶段 + 城防围攻阶段
        let fieldDays = defField > 150.0 ? clamp(3.0 + (defField / max(500.0, atkN)) * 10.0, 2.0, 28.0) : 0.0
        let baseSiegeDays = (input.isCounterSiegeConsolidating ? 4.5 : 8.5) * (0.7 + input.defenseLevel * 0.42)
        let siegeDays = clamp(baseSiegeDays / max(0.45, min(2.8, oddsRatio)), 2.0, 55.0)
        let totalDays = fieldDays + siegeDays

        let exchange = (defLoss * max(1.0, totalDefN)) / max(100.0, atkLoss * atkN)
        let meatGrinder = (oddsRatio < 1.15 && input.defenseLevel >= 3.0)
            || (atkLoss >= 0.46 && winProb < 0.65)
            || (input.terrain.isMountain && input.defenseLevel >= 5.0 && oddsRatio < 1.55)

        return CombatPrediction(
            effectiveOddsRatio: oddsRatio,
            winProbability: winProb,
            expectedAttackerLossFrac: atkLoss,
            expectedDefenderLossFrac: defLoss,
            estimatedDaysToCapture: totalDays,
            exchangeEfficiency: clamp(exchange, 0.05, 10.0),
            isMeatGrinder: meatGrinder
        )
    }

    // MARK: - 6. 全引擎共享战役与军令指令结构体

    /// V2 军队角色分配（由 `ArmyGroupReserveAI` 决定并供所有下层微操模块读取）。
    public enum ArmyOperationalRole: String, Codable, CaseIterable, Sendable {
        case mainSpearhead = "main_spearhead"       // 主攻锋矢集团
        case flankingPincer = "flanking_pincer"     // 钳形包抄翼侧
        case pinningFixer = "pinning_fixer"         // 牵制钉死敌重兵/坚城
        case strategicReserve = "strategic_reserve" // 战区战略预备队（15–25%）
        case reliefColumn = "relief_column"         // 紧急解围纵队
        case siegeTrain = "siege_train"             // 重炮攻城纵队
        case consolidationGuard = "consolidation"   // 占领区巩固警戒军
        case logisticsRaider = "logistics_raider"   // 敌后断粮破袭轻骑/机步
        case amphibiousAssault = "amphibious"       // 两栖登陆突击军
        case coastalDefense = "coastal_defense"     // 海防岸备守军
        case recoveryRotation = "recovery_rotation" // 残军撤离休整轮换

        public var label: String {
            switch self {
            case .mainSpearhead:      return "主攻锋矢"
            case .flankingPincer:     return "钳形翼侧"
            case .pinningFixer:       return "正面牵制"
            case .strategicReserve:   return "战略预备"
            case .reliefColumn:       return "星夜解围"
            case .siegeTrain:         return "重炮攻坚"
            case .consolidationGuard: return "巩固占区"
            case .logisticsRaider:    return "断粮破袭"
            case .amphibiousAssault:  return "两栖突击"
            case .coastalDefense:     return "海防戒备"
            case .recoveryRotation:   return "轮换休整"
            }
        }
    }

    /// 八大成体系战役兵法学说（由 `CampaignDoctrinePlannerAI` 依据时代、地形、兵力与名将自动择优）。
    public enum OperationalDoctrine: String, Codable, CaseIterable, Sendable {
        case cannaeDoubleEnvelopment = "cannae_pincer"        // 双翼钳形合围（坎尼/巴格拉季昂）
        case schwerpunktBreakthrough = "schwerpunkt_blitz"    // 中央闪击突破（重点穿插直捣中枢）
        case fabianLureAndCounterPocket = "fabian_lure"       // 诱敌深入反包围（费边/天炉战法）
        case echelonRiverMountainDefense = "echelon_defense"  // 大河山地纵深梯次防御
        case feintAndMainAxisSurprise = "feint_surprise"      // 声东击西佯攻转主攻
        case scorchedEarthAttrition = "scorched_attrition"    // 焦土坚壁消耗持久战
        case interiorLinesDefeatInDetail = "interior_lines"   // 内线机动各各击破（拿破仑中央位置）
        case deepGuerrillaRaiding = "deep_guerrilla"          // 敌后纵深破袭粮道游击战

        public var title: String {
            switch self {
            case .cannaeDoubleEnvelopment:    return "双翼钳形合围"
            case .schwerpunktBreakthrough:    return "重点闪击突破"
            case .fabianLureAndCounterPocket: return "诱敌深入反包"
            case .echelonRiverMountainDefense:return "险隘纵深梯防"
            case .feintAndMainAxisSurprise:   return "声东击西破局"
            case .scorchedEarthAttrition:     return "坚壁清野消耗"
            case .interiorLinesDefeatInDetail:return "内线各各击破"
            case .deepGuerrillaRaiding:       return "纵深断粮游击"
            }
        }

        public var isOffensive: Bool {
            switch self {
            case .cannaeDoubleEnvelopment, .schwerpunktBreakthrough, .feintAndMainAxisSurprise, .interiorLinesDefeatInDetail:
                return true
            case .fabianLureAndCounterPocket, .echelonRiverMountainDefense, .scorchedEarthAttrition, .deepGuerrillaRaiding:
                return false
            }
        }
    }

    /// 战役推进阶段状态机。
    public enum CampaignPhase: String, Codable, CaseIterable, Sendable {
        case preparation = "preparation"     // 兵力集结、炮兵与后勤前推
        case shaping = "shaping"             // 佯攻牵制、夺取制空制海、削弱侧翼
        case mainAssault = "main_assault"    // 主攻锋矢总攻突破
        case exploitation = "exploitation"   // 预备队与快速部队投入纵深扩张/合围封口
        case consolidation = "consolidation" // 稳固新占城防、肃清包围圈残敌、补给休整
        case pivot = "pivot"                 // 攻势受阻，主动转移主攻轴线

        public var label: String {
            switch self {
            case .preparation:   return "集结展开"
            case .shaping:       return "佯动塑势"
            case .mainAssault:   return "主力总攻"
            case .exploitation:  return "纵深扩张"
            case .consolidation: return "巩固收口"
            case .pivot:         return "转轴换向"
            }
        }
    }

    /// 单个军团的高速纯值快照（单日单遍构建，跨全套 13 个 V2 模块零 JS 查表复用）。
    public struct ArmySnap: Equatable, Sendable {
        public let id: String
        public let nationId: String
        public let nationIdx: Int
        public let provinceIdx: Int
        public let provinceId: String
        public let troops: Double
        public let fullStrength: Double
        public let morale: Double
        public let supplies: Double
        public let unitKey: String
        public let tacticalClass: UnitTacticalClass
        public let speed: Double
        public let isFighting: Bool
        public let isRetreating: Bool
        public let isMoving: Bool
        public let isEmbarked: Bool
        public let isManual: Bool
        public let commanderMilitary: Int
        public let x: Double
        public let y: Double

        /// 当前兵力完整度（0.0–1.0）。
        public var healthRatio: Double {
            fullStrength > 1.0 ? clamp(troops / fullStrength, 0.0, 1.0) : clamp(troops / 5000.0, 0.0, 1.0)
        }

        /// 当前综合战备评分（0.0–1.0）。
        public var readiness: Double {
            let h = healthRatio
            let m = clamp(morale / 100.0, 0.0, 1.0)
            let s = clamp(supplies / 100.0, 0.0, 1.0)
            return h * 0.45 + m * 0.30 + s * 0.25
        }
    }

    /// 单个州郡的高速纯值快照（单遍汇总兵力、守备军、城防、地形与补给）。
    public struct ProvinceSnap: Equatable, Sendable {
        public let index: Int
        public let id: String
        public let name: String
        public let controllerIdx: Int
        public let legalOwnerIdx: Int
        public let x: Double
        public let y: Double
        public let defenseLevel: Double
        public let garrisonTroops: Double
        public let garrisonMax: Double
        public let isConsolidating: Bool
        public let consolidationRemainingDays: Int
        public let recentFlipCount: Int
        public let isEmptyCity: Bool
        public let isUnderSiege: Bool
        public let siegeResistanceRatio: Double
        public let isCapital: Bool
        public let isPort: Bool
        public let isBlockaded: Bool
        public let population: Double
        public let grain: Double
        public let terrain: TerrainTacticalProfile
        public let disaster: String?
        public let friendlyTroops: Double
        public let alliedTroops: Double
        public let enemyTroops: Double
        public let friendlyArmyCount: Int
        public let enemyArmyCount: Int
        public let supplyHops: Int
    }

    /// 统一 V2 军团调度建议指令（各模块评分后汇聚至 `GrandMilitaryCoordinatorV2` 统一仲裁并去冲突执行）。
    public struct TacticalDirective: Equatable, Sendable {
        public let armyId: String
        public let targetProvinceIdx: Int
        public let role: ArmyOperationalRole
        public let priority: Double
        public let isRetreat: Bool
        public let formationHint: String?
        public let fieldOrderHint: String?
        public let sourceModule: String
        public let rationale: String

        public init(
            armyId: String,
            targetProvinceIdx: Int,
            role: ArmyOperationalRole,
            priority: Double,
            isRetreat: Bool = false,
            formationHint: String? = nil,
            fieldOrderHint: String? = nil,
            sourceModule: String,
            rationale: String
        ) {
            self.armyId = armyId
            self.targetProvinceIdx = targetProvinceIdx
            self.role = role
            self.priority = priority
            self.isRetreat = isRetreat
            self.formationHint = formationHint
            self.fieldOrderHint = fieldOrderHint
            self.sourceModule = sourceModule
            self.rationale = rationale
        }
    }

    /// 单国当日完整军事态势上下文（供所有 13 个 V2 模块一次性读取，零重复遍历 `r.world`）。
    public struct NationBattleContext: Sendable {
        public let nationId: String
        public let nationIdx: Int
        public let day: Int
        public let month: Int
        public let era: HistoricalEra
        public let eraProfile: EraWarfareProfile
        public let aiProfile: AIProfile.Profile
        public let strategicPlan: StrategicAI.StrategicPlan
        public let provinces: [ProvinceSnap]
        public let myArmies: [ArmySnap]
        public let alliedArmies: [ArmySnap]
        public let enemyArmies: [ArmySnap]
        public let enemyNationIndices: [Int]
        public let alliedNationIndices: [Int]
        public let capitalProvinceIdx: Int?
        public let myTotalTroops: Double
        public let enemyTotalTroops: Double
        public let treasuryGold: Double
        public let militaryTech: Int
        public let airEnabled: Bool

        public var powerRatio: Double {
            myTotalTroops / max(500.0, enemyTotalTroops)
        }
    }

    /// 从 `WorldSoA` 与 `space` 单遍构建单个参战国的 `NationBattleContext`（确定性排序，时间复杂度 O(P + A)）。
    public static func buildNationContext(
        _ r: JS,
        nationId: String,
        nationIdx: Int,
        soa: WorldSoA,
        space: [Armies.Located],
        day: Int
    ) -> NationBattleContext {
        let month = max(1, min(12, r.life.isNull ? ((day / 30) % 12 + 1) : r.life.currentDate.month.asInt))
        let era = HistoricalEra.current(r)
        let eProf = eraProfile(for: era)
        let aiProf = AIProfile.evaluate(r, nationId: nationId, soa: soa)
        let stratPlan = StrategicAI.currentPlan(r, nationId: nationId)
            ?? StrategicAI.evaluateNation(r, nationId: nationId, nationIdx: nationIdx, soa: soa, day: day)
        let pCount = soa.provinceCount

        var enemyIndices = [Int]()
        var alliedIndices = [Int]()
        for j in 0..<soa.nationCount where j != nationIdx {
            if soa.isAtWar(nationIdx, j) {
                enemyIndices.append(j)
            } else if soa.hasAccess(nationIdx, j) {
                alliedIndices.append(j)
            }
        }
        let enemySet = Set(enemyIndices)
        let alliedSet = Set(alliedIndices)

        let manualSet: Set<String> = {
            var s = Set<String>()
            if !r.voyages.isNull && r.voyages.manualArmies.isArray {
                for x in r.voyages.manualArmies.asArray {
                    if let v = x.optionalString { s.insert(v) }
                }
            }
            if !r.regimes.isNull && !r.regimes.manualArmies.isNull {
                for k in r.regimes.manualArmies.objectKeys { s.insert(k) }
            }
            return s
        }()

        // 单遍扫描全军，汇总本国、友军与敌军快照及分州兵力
        var myArmies = [ArmySnap]()
        var alliedArmies = [ArmySnap]()
        var enemyArmies = [ArmySnap]()
        var fTroopsByProv = [Double](repeating: 0.0, count: pCount)
        var aTroopsByProv = [Double](repeating: 0.0, count: pCount)
        var eTroopsByProv = [Double](repeating: 0.0, count: pCount)
        var fCountByProv = [Int](repeating: 0, count: pCount)
        var eCountByProv = [Int](repeating: 0, count: pCount)
        var friendlyOccMask = ContiguousArray<UInt8>(repeating: 0, count: pCount)
        var myTotal = 0.0
        var foeTotal = 0.0

        for loc in space {
            let a = loc.army
            let troops = a.fieldNumber("troops")
            let st = a.fieldString("status")
            guard troops > 0.0, st != "destroyed" else { continue }
            let aid = a.fieldString("id")
            let nid = a.fieldString("nationId")
            guard let ni = soa.nationIndex[nid] else { continue }
            let isMine = (ni == nationIdx)
            let isAlly = alliedSet.contains(ni)
            let isEnemy = enemySet.contains(ni)
            guard isMine || isAlly || isEnemy else { continue }

            let pid = loc.province?.fieldString("id") ?? a.fieldString("provinceId")
            let pi = soa.provIndex[pid] ?? -1
            let uKey = r.units.isNull ? "Infantry" : (r.units[aid].optionalString ?? "Infantry")
            let branch = Regimes.armyBranch(r, armyId: aid, unitKey: uKey)
            let tClass = classifyUnit(unitKey: uKey, branch: branch)
            let full = (!r.tactics.isNull && !r.tactics.forces.isNull)
                ? max(troops, r.tactics.forces[aid].fullStrength.optionalNumber ?? max(troops, 4000.0))
                : max(troops, 4000.0)
            let cmdMil = MilitaryDoctrines.commander(r, armyId: aid)?.military ?? Int(aiProf.militaryTalent.rounded())
            let trStatus = loc.travel.fieldString("status")
            let embarked = !r.regimes.embarked.isNull && r.regimes.embarked[aid].isTruthy
            let px = (pi >= 0 && pi < pCount) ? soa.provCenterX[pi] : 0.0
            let py = (pi >= 0 && pi < pCount) ? soa.provCenterY[pi] : 0.0

            let snap = ArmySnap(
                id: aid,
                nationId: nid,
                nationIdx: ni,
                provinceIdx: pi,
                provinceId: pid,
                troops: troops,
                fullStrength: full,
                morale: clamp(a.morale.optionalNumber ?? 78.0, 0.0, 100.0),
                supplies: clamp(a.supplies.optionalNumber ?? 82.0, 0.0, 100.0),
                unitKey: uKey,
                tacticalClass: tClass,
                speed: CombatReader.unitSpeed(uKey),
                isFighting: st == "fighting",
                isRetreating: st == "retreating",
                isMoving: trStatus == "moving" || trStatus == "blocked",
                isEmbarked: embarked,
                isManual: manualSet.contains(aid),
                commanderMilitary: cmdMil,
                x: px,
                y: py
            )

            if isMine {
                myArmies.append(snap)
                myTotal += troops
                if pi >= 0 && pi < pCount {
                    fTroopsByProv[pi] += troops
                    fCountByProv[pi] += 1
                    friendlyOccMask[pi] = 1
                }
            } else if isAlly {
                alliedArmies.append(snap)
                if pi >= 0 && pi < pCount {
                    aTroopsByProv[pi] += troops
                }
            } else if isEnemy {
                enemyArmies.append(snap)
                foeTotal += troops
                if pi >= 0 && pi < pCount {
                    eTroopsByProv[pi] += troops
                    eCountByProv[pi] += 1
                }
            }
        }

        myArmies.sort { a, b in
            if abs(a.troops - b.troops) > 1e-3 { return a.troops > b.troops }
            return Collate.less(a.id, b.id)
        }
        alliedArmies.sort { Collate.less($0.id, $1.id) }
        enemyArmies.sort { Collate.less($0.id, $1.id) }

        // 收集活跃围城、都城与民生库存
        var siegeRatioByProv = [Int: Double]()
        if !r.occupation.isNull && !r.occupation.sieges.isNull {
            for sg in r.occupation.sieges.asArray {
                if let pi = soa.provIndex[sg.fieldString("provinceId")] {
                    let mx = max(1.0, sg.fieldNumber("maximum"))
                    let cur = max(0.0, sg.fieldNumber("resistance"))
                    siegeRatioByProv[pi] = clamp(cur / mx, 0.0, 1.0)
                }
            }
        }
        var capitalProvs = Set<Int>()
        var myCapitalIdx: Int? = nil
        for c in r.world.cities.asArray where c.isCapital.isTruthy {
            if let pi = soa.provIndex[c.fieldString("provinceId")] {
                capitalProvs.insert(pi)
                if Int(soa.provController[pi]) == nationIdx && myCapitalIdx == nil {
                    myCapitalIdx = pi
                }
            }
        }

        var popByProv = [Double](repeating: 30_000.0, count: pCount)
        var grainByProv = [Double](repeating: 4_000.0, count: pCount)
        for st in r.world.statecraft.provinces.asArray {
            if let pi = soa.provIndex[st.fieldString("provinceId")], pi >= 0 && pi < pCount {
                popByProv[pi] = max(0.0, st.population.optionalNumber ?? 30_000.0)
                grainByProv[pi] = max(0.0, st.grain.optionalNumber ?? 4_000.0)
            }
        }

        let sField = soa.supplyField(r, nationIdx: nationIdx, friendlyOccupiedMask: friendlyOccMask)
        let provsArr = r.world.provinces.asArray
        let upperProvs = r.upperCombat.isNull ? JS.null : r.upperCombat.provinces
        let landProvs = r.terrainContext.isNull ? JS.null : r.terrainContext.provinces

        var provSnaps = [ProvinceSnap]()
        provSnaps.reserveCapacity(pCount)
        for pi in 0..<pCount {
            let pid = soa.provIds[pi]
            let pObj: JS? = pi < provsArr.count ? provsArr[pi] : nil
            let defLevel = upperProvs.isNull ? 1.0 : CombatReader.effectiveProvinceDefense(upperProvs[pid])
            let hasRiv = (pObj?.hasRiver.isTruthy == true)
                || (!landProvs.isNull && landProvs[pid].hasMajorRiver.isTruthy)
            let tProf = terrainTacticalProfile(
                biome: Int(soa.provMainBiome[pi]),
                isMountain: soa.provIsMountain[pi] != 0,
                hasMajorRiver: hasRiv,
                month: month
            )
            let gSnap = SiegeGarrisonEngine.snapshot(r, provinceId: pid)
            let isPort = soa.provIsPort[pi] != 0
            let isBlock = isPort && soa.isPortBlockaded(r, provIdx: pi)
            let hops = pi < sField.hops.count ? Int(sField.hops[pi]) : Int(Int16.max)
            let siegeRat = siegeRatioByProv[pi]

            provSnaps.append(ProvinceSnap(
                index: pi,
                id: pid,
                name: soa.provNames[pi],
                controllerIdx: Int(soa.provController[pi]),
                legalOwnerIdx: Int(soa.provLegalOwner[pi]),
                x: soa.provCenterX[pi],
                y: soa.provCenterY[pi],
                defenseLevel: defLevel,
                garrisonTroops: gSnap?.troops ?? 0.0,
                garrisonMax: gSnap?.maxTroops ?? 0.0,
                isConsolidating: gSnap?.isConsolidating(day: day) ?? false,
                consolidationRemainingDays: gSnap?.consolidationRemainingDays(day: day) ?? 0,
                recentFlipCount: gSnap?.recentFlipCount ?? 0,
                isEmptyCity: gSnap?.isEmptyCity ?? false,
                isUnderSiege: siegeRat != nil,
                siegeResistanceRatio: siegeRat ?? 1.0,
                isCapital: capitalProvs.contains(pi),
                isPort: isPort,
                isBlockaded: isBlock,
                population: popByProv[pi],
                grain: grainByProv[pi],
                terrain: tProf,
                disaster: Regimes.disasterAt(r, pid),
                friendlyTroops: fTroopsByProv[pi],
                alliedTroops: aTroopsByProv[pi],
                enemyTroops: eTroopsByProv[pi],
                friendlyArmyCount: fCountByProv[pi],
                enemyArmyCount: eCountByProv[pi],
                supplyHops: hops
            ))
        }

        let gold = r.finance.isNull ? 500.0 : (r.finance.nations[nationId].gold.optionalNumber ?? 500.0)
        let milTech = WorldDepth.techLevel(r, nation: nationId, branch: .military)
        let airOn = AirForceKernel.isAirWarfareEnabled(era: era)

        return NationBattleContext(
            nationId: nationId,
            nationIdx: nationIdx,
            day: day,
            month: month,
            era: era,
            eraProfile: eProf,
            aiProfile: aiProf,
            strategicPlan: stratPlan,
            provinces: provSnaps,
            myArmies: myArmies,
            alliedArmies: alliedArmies,
            enemyArmies: enemyArmies,
            enemyNationIndices: enemyIndices,
            alliedNationIndices: alliedIndices,
            capitalProvinceIdx: myCapitalIdx,
            myTotalTroops: myTotal,
            enemyTotalTroops: foeTotal,
            treasuryGold: gold,
            militaryTech: milTech,
            airEnabled: airOn
        )
    }
}
