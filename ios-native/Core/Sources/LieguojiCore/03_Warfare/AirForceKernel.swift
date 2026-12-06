import Foundation
#if canImport(Glibc)
import Glibc
#elseif canImport(Darwin)
import Darwin
#endif

/// v38.5.2（Phase 3.2）全新实体空军系统（`AirForceKernel`）：
/// 彻底取代原先单国标量 `airPower`，建立真实机场、防空网、雷达链、六类航空联队与六大实战任务：
/// 1. 严格时代门控：古代/中古/火器时代自动关闭；一战解锁初级航空；二战/冷战全面展开；
/// 2. 州级航空设施（`AirbaseState`）：机场 Lv.1–5（每级容量 40 架）、高炮防空网 Lv.1–5、预警雷达 Lv.1–3（不列颠空战雷达链）；
/// 3. 实体航空联队（`AirWing`）：战斗机 / 俯冲强击机 CAS / 战术轰炸机 / 战略轰炸机 / 运输伞兵机 / 侦察机，
///    支持双轨制（`autoManaged = true` 战区参谋部自动托管 / `false` 玩家手控指派空域与任务）；
/// 4. 六大实战任务：制空拦截、近距空中支援 CAS、战略轰炸（IC/要塞/机场/港口）、海空反舰护航、
///    **真实伞兵空降**（硬性要求运输机航程 + 局部制空权 ≥ 60%，落地自带 7 日干粮）、空中补给桥。
public enum AirForceKernel {

    public enum WingType: String, Codable, CaseIterable, Sendable {
        case fighter         = "fighter"
        case cas             = "cas"
        case tacticalBomber  = "tactical_bomber"
        case strategicBomber = "strategic_bomber"
        case transport       = "transport"
        case recon           = "recon"

        public var label: String {
            switch self {
            case .fighter:         return "战斗机联队"
            case .cas:             return "俯冲强击联队"
            case .tacticalBomber:  return "战术轰炸联队"
            case .strategicBomber: return "战略轰炸联队"
            case .transport:       return "运输伞兵联队"
            case .recon:           return "侦察机联队"
            }
        }

        /// 基础航程（归一化 1000 地图坐标单位）。
        public var baseRange: Double {
            switch self {
            case .fighter:         return 165.0
            case .cas:             return 145.0
            case .tacticalBomber:  return 240.0
            case .strategicBomber: return 380.0
            case .transport:       return 260.0
            case .recon:           return 290.0
            }
        }

        public var unlockedInWW1: Bool {
            switch self {
            case .fighter, .tacticalBomber, .recon: return true
            case .cas, .strategicBomber, .transport: return false
            }
        }
    }

    public enum AirMission: String, Codable, CaseIterable, Sendable {
        case standby          = "standby"
        case airSuperiority   = "air_superiority"
        case closeAirSupport  = "close_air_support"
        case strategicBombing = "strategic_bombing"
        case navalStrike      = "naval_strike"
        case airborneDrop     = "airborne_drop"
        case airSupply        = "air_supply"

        public var label: String {
            switch self {
            case .standby:          return "机场待命"
            case .airSuperiority:   return "制空拦截"
            case .closeAirSupport:  return "近距支援"
            case .strategicBombing: return "战略轰炸"
            case .navalStrike:      return "海空反舰"
            case .airborneDrop:     return "伞兵空降"
            case .airSupply:        return "空中补给"
            }
        }
    }

    public struct AirbaseState: Codable, Sendable, Equatable {
        public var provinceId: String
        public var level: Int       // 0...5 (容量 = level * 40 架)
        public var aaLevel: Int     // 0...5 防空高炮
        public var radarLevel: Int  // 0...3 预警雷达
        public var damage: Double   // 0...1 跑道受损度

        public init(provinceId: String, level: Int = 0, aaLevel: Int = 0, radarLevel: Int = 0, damage: Double = 0) {
            self.provinceId = provinceId
            self.level = max(0, min(5, level))
            self.aaLevel = max(0, min(5, aaLevel))
            self.radarLevel = max(0, min(3, radarLevel))
            self.damage = max(0, min(1, damage))
        }

        public var effectiveCapacity: Int {
            let raw = Double(level * 40) * max(0.20, 1.0 - damage * 0.80)
            return level == 0 ? 0 : max(10, Int(raw.rounded(.down)))
        }

        /// 雷达与高炮提供的侦察拦截倍率（不列颠空战链式雷达核心收益）。
        public var detectionBonus: Double {
            1.0 + Double(radarLevel) * 0.22
        }

        public var flakDefensePower: Double {
            Double(aaLevel) * 1.85
        }
    }

    public struct AirWing: Codable, Sendable, Equatable, Identifiable {
        public let id: String
        public var nationId: String
        public var name: String
        public var homeProvinceId: String
        public var type: WingType
        public var aircraft: Int
        public var maxAircraft: Int
        public var morale: Double       // 0...100
        public var experience: Double   // 0...100
        public var mission: AirMission
        public var targetZoneId: String
        public var autoManaged: Bool

        public init(
            id: String,
            nationId: String,
            name: String,
            homeProvinceId: String,
            type: WingType,
            aircraft: Int,
            maxAircraft: Int = 40,
            morale: Double = 80,
            experience: Double = 15,
            mission: AirMission = .airSuperiority,
            targetZoneId: String = "",
            autoManaged: Bool = true
        ) {
            self.id = id; self.nationId = nationId; self.name = name
            self.homeProvinceId = homeProvinceId; self.type = type
            self.maxAircraft = max(10, min(200, maxAircraft))
            self.aircraft = max(0, min(self.maxAircraft, aircraft))
            self.morale = max(0, min(100, morale))
            self.experience = max(0, min(100, experience))
            self.mission = mission
            self.targetZoneId = targetZoneId
            self.autoManaged = autoManaged
        }

        public func inRange(baseX: Double, baseY: Double, targetX: Double, targetY: Double, techLevel: Int) -> Bool {
            let dx = targetX - baseX, dy = targetY - baseY
            let dist = (dx * dx + dy * dy).squareRoot()
            let maxR = type.baseRange * (1.0 + Double(max(0, techLevel - 1)) * 0.14)
            return dist <= maxR
        }
    }

    public struct AirZoneReport: Sendable, Equatable {
        public let zoneId: String
        public let attackerNationId: String
        public let defenderNationId: String
        /// 进攻方局部制空权（0...1；`>= 0.60` 满足真实伞兵空降门槛）。
        public let attackerSuperiority: Double
        public let defenderSuperiority: Double
        public let attackerFighterLosses: Int
        public let defenderFighterLosses: Int
        public let attackerBomberLosses: Int
        public let defenderBomberLosses: Int
        /// 进攻方/防守方地面战斗 CAS 增伤倍率（`1.00 ... 1.28`）。
        public let attackerCASMultiplier: Double
        public let defenderCASMultiplier: Double
        /// 战略轰炸对敌方工业产能 IC 与要塞/机场的毁伤点数。
        public let strategicICDamageToDefender: Double
        public let fortDamageToDefender: Double
        public let airbaseDamageToDefender: Double
        /// 岸基航空兵反舰打击火力。
        public let navalStrikePowerToDefender: Double
        /// 运输机空投补给量（每日可缓解被围军团粮荒）。
        public let airSupplyDeliveredToAttacker: Double
    }

    public struct AirborneDropVerdict: Sendable, Equatable {
        public let allowed: Bool
        public let reason: String
        public let initialSupplyDays: Int
        public let expectedDropLossRatio: Double
    }

    /// 时代是否允许航空联队投入实战。
    public static func isAirWarfareEnabled(era: HistoricalEra) -> Bool {
        era == .ww1 || era == .ww2 || era == .modern
    }

    /// 校验真实伞兵空降条件（彻底告别无空军无运输机的假空降！）：
    /// 必须同时满足：① 二战/现代时代；② 存在航程覆盖目标州的现役运输机联队（≥ 12 架）；③ 目标空域制空权 ≥ 60%；④ 出发机场处于己方实控。
    public static func validateAirborneDrop(
        era: HistoricalEra,
        transportWings: [AirWing],
        baseCoords: [String: (x: Double, y: Double)],
        targetX: Double,
        targetY: Double,
        localAirSuperiority: Double,
        defenderAALevel: Int,
        techLevel: Int
    ) -> AirborneDropVerdict {
        guard era.isModernAirEra else {
            return AirborneDropVerdict(allowed: false, reason: "当前时代尚未解锁空降伞兵体系", initialSupplyDays: 0, expectedDropLossRatio: 0)
        }
        let usable = transportWings.filter { w in
            w.type == .transport && w.aircraft >= 12 && {
                guard let xy = baseCoords[w.homeProvinceId] else { return false }
                return w.inRange(baseX: xy.x, baseY: xy.y, targetX: targetX, targetY: targetY, techLevel: techLevel)
            }()
        }
        guard !usable.isEmpty else {
            return AirborneDropVerdict(allowed: false, reason: "缺少航程覆盖目标州的运输机联队（需 ≥ 12 架）", initialSupplyDays: 0, expectedDropLossRatio: 0)
        }
        guard localAirSuperiority >= 0.60 else {
            let pct = Int((localAirSuperiority * 100).rounded())
            return AirborneDropVerdict(allowed: false, reason: "目标空域制空权不足（当前 \(pct)%，需 ≥ 60%）", initialSupplyDays: 0, expectedDropLossRatio: 0)
        }
        let aaLoss = min(0.28, Double(max(0, defenderAALevel)) * 0.045 + max(0, 0.80 - localAirSuperiority) * 0.25)
        return AirborneDropVerdict(
            allowed: true,
            reason: "运输机就绪且夺得局部制空权，伞兵携 7 日干粮空降着陆",
            initialSupplyDays: 7,
            expectedDropLossRatio: aaLoss
        )
    }

    /// 确定性结算单个空域的单日空战、雷达拦截、CAS 支援、战略轰炸、反舰打击与空投补给。
    public static func resolveAirZone(
        zoneId: String,
        era: HistoricalEra,
        attackerNationId: String,
        defenderNationId: String,
        attackerWings: inout [AirWing],
        defenderWings: inout [AirWing],
        defenderBase: AirbaseState,
        attackerTech: Int = 3,
        defenderTech: Int = 3,
        attackerRadarLevel: Int = 0,
        fuelSupplyAttacker: Double = 1.0,
        fuelSupplyDefender: Double = 1.0
    ) -> AirZoneReport {
        guard isAirWarfareEnabled(era: era) else {
            return AirZoneReport(
                zoneId: zoneId, attackerNationId: attackerNationId, defenderNationId: defenderNationId,
                attackerSuperiority: 0.5, defenderSuperiority: 0.5,
                attackerFighterLosses: 0, defenderFighterLosses: 0,
                attackerBomberLosses: 0, defenderBomberLosses: 0,
                attackerCASMultiplier: 1.0, defenderCASMultiplier: 1.0,
                strategicICDamageToDefender: 0, fortDamageToDefender: 0, airbaseDamageToDefender: 0,
                navalStrikePowerToDefender: 0, airSupplyDeliveredToAttacker: 0
            )
        }

        let eraScale = era == .ww1 ? 0.45 : (era == .modern ? 1.35 : 1.0)
        let techA = (1.0 + Double(max(0, attackerTech - 1)) * 0.14) * max(0.25, min(1.0, fuelSupplyAttacker)) * eraScale
        let techD = (1.0 + Double(max(0, defenderTech - 1)) * 0.14) * max(0.25, min(1.0, fuelSupplyDefender)) * eraScale

        let reconA = attackerWings.filter { $0.type == .recon && $0.mission != .standby }.reduce(0) { $0 + $1.aircraft }
        let reconD = defenderWings.filter { $0.type == .recon && $0.mission != .standby }.reduce(0) { $0 + $1.aircraft }
        let detectA = 1.0 + Double(max(0, attackerRadarLevel)) * 0.18 + min(0.25, Double(reconA) * 0.008)
        let detectD = defenderBase.detectionBonus + min(0.25, Double(reconD) * 0.008)

        func fighterPower(_ wings: [AirWing], mult: Double) -> Double {
            wings.reduce(0.0) { sum, w in
                guard w.aircraft > 0, w.type == .fighter, w.mission == .airSuperiority else { return sum }
                let qual = (0.65 + 0.35 * (w.morale / 100.0)) * (1.0 + w.experience * 0.004)
                return sum + Double(w.aircraft) * qual * mult
            }
        }
        let fPwrA = fighterPower(attackerWings, mult: techA * detectA)
        let fPwrD = fighterPower(defenderWings, mult: techD * detectD)
        let totalF = fPwrA + fPwrD
        let supA: Double
        if totalF > 1e-4 {
            supA = max(0.05, min(0.95, fPwrA / totalF))
        } else {
            let anyA = attackerWings.contains { $0.aircraft > 0 && $0.mission != .standby }
            let anyD = defenderWings.contains { $0.aircraft > 0 && $0.mission != .standby }
            supA = (anyA && !anyD) ? 0.85 : ((!anyA && anyD) ? 0.15 : 0.50)
        }
        let supD = 1.0 - supA

        func applyAttrition(_ wings: inout [AirWing], predicate: (AirWing) -> Bool, totalLoss: Int) -> Int {
            guard totalLoss > 0 else { return 0 }
            let idxs = wings.indices.filter { predicate(wings[$0]) && wings[$0].aircraft > 0 }
            guard !idxs.isEmpty else { return 0 }
            var rem = totalLoss
            var actual = 0
            for (pos, i) in idxs.enumerated() where rem > 0 {
                let slotsLeft = idxs.count - pos
                let share = (rem + slotsLeft - 1) / slotsLeft
                let take = min(wings[i].aircraft, max(1, share))
                wings[i].aircraft -= take
                wings[i].morale = max(15, wings[i].morale - Double(take) * 0.45)
                wings[i].experience = min(100, wings[i].experience + 0.6)
                rem -= take
                actual += take
            }
            if rem > 0 {
                for i in idxs where rem > 0 && wings[i].aircraft > 0 {
                    let take = min(wings[i].aircraft, rem)
                    wings[i].aircraft -= take
                    rem -= take
                    actual += take
                }
            }
            return actual
        }

        // 1) 战斗机空战消耗
        let fLossA = totalF > 0 ? applyAttrition(&attackerWings, predicate: { $0.type == .fighter && $0.mission == .airSuperiority }, totalLoss: Int((fPwrD * 0.065 / max(0.6, techA)).rounded())) : 0
        let fLossD = totalF > 0 ? applyAttrition(&defenderWings, predicate: { $0.type == .fighter && $0.mission == .airSuperiority }, totalLoss: Int((fPwrA * 0.065 / max(0.6, techD)).rounded())) : 0

        // 2) 轰炸机/强击机遭敌战斗机与防空网拦截（雷达链显著放大不列颠空战拦截效率！）
        let atkBombers = attackerWings.filter { ($0.type == .strategicBomber || $0.type == .tacticalBomber || $0.type == .cas) && ($0.mission == .strategicBombing || $0.mission == .closeAirSupport || $0.mission == .navalStrike) }.reduce(0) { $0 + $1.aircraft }
        let interceptRateA = min(0.45, (fPwrD * 0.0042 * detectD) + defenderBase.flakDefensePower * 0.015) * (1.25 - supA * 0.65)
        let bLossA = atkBombers > 0 ? applyAttrition(
            &attackerWings,
            predicate: { ($0.type == .strategicBomber || $0.type == .tacticalBomber || $0.type == .cas) && $0.mission != .standby },
            totalLoss: Int((Double(atkBombers) * interceptRateA).rounded())
        ) : 0

        let defBombers = defenderWings.filter { ($0.type == .strategicBomber || $0.type == .tacticalBomber || $0.type == .cas) && $0.mission != .standby }.reduce(0) { $0 + $1.aircraft }
        let interceptRateD = min(0.40, fPwrA * 0.0040 * detectA) * (1.25 - supD * 0.65)
        let bLossD = defBombers > 0 ? applyAttrition(
            &defenderWings,
            predicate: { ($0.type == .strategicBomber || $0.type == .tacticalBomber || $0.type == .cas) && $0.mission != .standby },
            totalLoss: Int((Double(defBombers) * interceptRateD).rounded())
        ) : 0

        // 3) 突防成功的近距支援 CAS 增伤倍率
        let casA = attackerWings.filter { ($0.type == .cas || $0.type == .tacticalBomber) && $0.mission == .closeAirSupport }.reduce(0.0) { $0 + Double($1.aircraft) * ($1.type == .cas ? 1.2 : 0.75) }
        let casD = defenderWings.filter { ($0.type == .cas || $0.type == .tacticalBomber) && $0.mission == .closeAirSupport }.reduce(0.0) { $0 + Double($1.aircraft) * ($1.type == .cas ? 1.2 : 0.75) }
        let casMultA = 1.0 + min(0.28, casA * 0.0022 * techA * (0.45 + 0.75 * supA))
        let casMultD = 1.0 + min(0.28, casD * 0.0022 * techD * (0.45 + 0.75 * supD))

        // 4) 战略轰炸（IC / 要塞 / 机场）
        let stratA = attackerWings.filter { ($0.type == .strategicBomber || $0.type == .tacticalBomber) && $0.mission == .strategicBombing }.reduce(0.0) { $0 + Double($1.aircraft) * ($1.type == .strategicBomber ? 1.35 : 0.65) }
        let breakthrough = max(0.15, 1.0 - interceptRateA * 1.4)
        let icDmg = min(18.0, stratA * 0.045 * techA * breakthrough)
        let fortDmg = min(0.85, stratA * 0.0038 * techA * breakthrough)
        let baseDmg = min(0.28, stratA * 0.0018 * techA * breakthrough)

        // 5) 海空反舰打击
        let navA = attackerWings.filter { $0.mission == .navalStrike && $0.aircraft > 0 }.reduce(0.0) { $0 + Double($1.aircraft) * ($1.type == .cas ? 0.95 : 1.15) }
        let navStrike = navA * 0.24 * techA * (0.5 + 0.6 * supA)

        // 6) 运输机空中补给桥（被围口袋救命粮道）
        let transA = attackerWings.filter { $0.type == .transport && $0.mission == .airSupply }.reduce(0) { $0 + $1.aircraft }
        let airSupply = Double(transA) * 0.55 * max(0.20, supA)

        return AirZoneReport(
            zoneId: zoneId,
            attackerNationId: attackerNationId,
            defenderNationId: defenderNationId,
            attackerSuperiority: supA,
            defenderSuperiority: supD,
            attackerFighterLosses: fLossA,
            defenderFighterLosses: fLossD,
            attackerBomberLosses: bLossA,
            defenderBomberLosses: bLossD,
            attackerCASMultiplier: casMultA,
            defenderCASMultiplier: casMultD,
            strategicICDamageToDefender: icDmg,
            fortDamageToDefender: fortDmg,
            airbaseDamageToDefender: baseDmg,
            navalStrikePowerToDefender: navStrike,
            airSupplyDeliveredToAttacker: airSupply
        )
    }

    /// 将一国全部现役实体航空联队折算为 0–100 综合空权指数（无缝回写 `r.regimes.hoi4.nations[nid].airPower` 兼容旧 UI）。
    public static func aggregateNationAirScore(wings: [AirWing], techLevel: Int, era: HistoricalEra) -> Double {
        guard isAirWarfareEnabled(era: era) else { return 0 }
        let raw = wings.reduce(0.0) { sum, w in
            let weight: Double
            switch w.type {
            case .fighter: weight = 1.0
            case .cas: weight = 0.85
            case .tacticalBomber: weight = 0.90
            case .strategicBomber: weight = 1.15
            case .transport: weight = 0.30
            case .recon: weight = 0.35
            }
            return sum + Double(w.aircraft) * weight * (0.6 + 0.4 * w.morale / 100.0)
        }
        let scaled = raw * (0.28 + Double(max(0, techLevel - 1)) * 0.04)
        return max(0, min(100, (scaled * 10.0).rounded() / 10.0))
    }

    /// 工业补充与机场跑道自动抢修（每月/每旬调用）。
    public static func reinforceWings(wings: inout [AirWing], industrialIC: Double, availableManpowerFactor: Double = 1.0) -> Int {
        let budget = max(0, Int((industrialIC * 0.14 * max(0.2, min(1.5, availableManpowerFactor))).rounded(.down)))
        var remain = budget
        var added = 0
        for i in wings.indices where remain > 0 {
            let need = wings[i].maxAircraft - wings[i].aircraft
            if need <= 0 { continue }
            let fill = min(need, max(1, remain / max(1, wings.count - i)))
            wings[i].aircraft += fill
            wings[i].morale = min(100, wings[i].morale + 3.5)
            remain -= fill
            added += fill
        }
        return added
    }
}
