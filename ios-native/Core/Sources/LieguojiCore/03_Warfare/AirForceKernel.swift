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

    // MARK: - v38.5.5 轻量实战接线桥（零底层重构：仅在 App 近现代航空时代自动同步机场航程、雷达链与活跃战区出击）

    /// 在每日结算中安全刷新近现代各国战略机场、局部制空权与活跃空军出击任务（古代/火器时代 0 开销跳过）。
    public static func dailyBridgeTick(_ r: JS, soa: WorldSoA) {
        guard UnitKinds.enabled, !r.regimes.isNull, r.regimes.enabled.isTruthy else { return }
        let era = HistoricalEra.current(r)
        guard isAirWarfareEnabled(era: era) else {
            if !r.regimes.airBases.isNull { r.regimes.airBases = .null }
            if !r.regimes.airSorties.isNull { r.regimes.airSorties = .null }
            return
        }
        let day = r.world.day.asInt
        let needsBaseRefresh = r.regimes.airBases.isNull || r.regimes.airBases.objectCount == 0 || (day % 15 == 1)
        let provs = r.world.provinces.asArray
        let scale = max(0.001, r.scale.optionalNumber ?? (1000.0 / 1600.0))
        let mapW = max(200.0, r.world.width.optionalNumber ?? (1000.0 / scale))
        let rangeScale = (mapW * scale) / 1000.0

        if needsBaseRefresh {
            var capProvByNation = [String: String]()
            var cityProvSet = Set<String>()
            for c in r.world.cities.asArray {
                let pid = c.fieldString("provinceId")
                if !pid.isEmpty { cityProvSet.insert(pid) }
                if c.isCapital.isTruthy {
                    let nid = c.fieldString("nationId")
                    if !nid.isEmpty && !pid.isEmpty { capProvByNation[nid] = pid }
                }
            }
            var popByProv = [String: Double](minimumCapacity: provs.count)
            for sp in r.world.statecraft.provinces.asArray {
                popByProv[sp.fieldString("provinceId")] = sp.fieldNumber("population")
            }
            var provsByNation = [String: [JS]]()
            for p in provs {
                let ctrl = p.fieldString("controller")
                if !ctrl.isEmpty { provsByNation[ctrl, default: []].append(p) }
            }

            let basesObj = JS.object()
            let baseRangeBase = (era == .ww1) ? 105.0 : (era == .modern ? 195.0 : 145.0)
            for n in r.world.nations.asArray {
                let nid = n.fieldString("id")
                guard let owned = provsByNation[nid], !owned.isEmpty else { continue }
                let ic = max(0.0, NuclearWarfare.ic(r, nationId: nid))
                let airScore = (!r.regimes.hoi4.isNull && !r.regimes.hoi4.nations[nid].isNull)
                    ? max(0.0, r.regimes.hoi4.nations[nid].airPower.optionalNumber ?? 0.0) : 0.0
                if owned.count < 2 && ic < 12 && airScore < 10 { continue }

                let maxBases = owned.count >= 18 ? 4 : (owned.count >= 7 ? 3 : (owned.count >= 3 ? 2 : 1))
                let capPid = capProvByNation[nid]
                let sortedOwned = owned.sorted { a, b in
                    let ap = a.fieldString("id"), bp = b.fieldString("id")
                    if ap == capPid { return true }
                    if bp == capPid { return false }
                    let ac = cityProvSet.contains(ap) ? 1 : 0
                    let bc = cityProvSet.contains(bp) ? 1 : 0
                    if ac != bc { return ac > bc }
                    let pa = popByProv[ap] ?? 0, pb = popByProv[bp] ?? 0
                    return pa != pb ? pa > pb : ap < bp
                }

                // 尽量保持机场空间分散（相距至少 0.65 倍航程），避免所有航程圈挤在同一堆！
                var chosen = [JS]()
                let minSpacing = baseRangeBase * rangeScale * 0.58
                for cand in sortedOwned {
                    if chosen.count >= maxBases { break }
                    let cx = cand.center.x.asNumber, cy = cand.center.y.asNumber
                    let tooClose = chosen.contains { prev in
                        hypot(prev.center.x.asNumber - cx, prev.center.y.asNumber - cy) < minSpacing
                    }
                    if !tooClose || chosen.isEmpty { chosen.append(cand) }
                }

                let baseLevel = max(1, min(5, 1 + Int((ic / 36.0 + airScore / 30.0).rounded(.down))))
                let radarLvl = (era == .ww1) ? 0 : max(0, min(3, Int(((ic + airScore) / 55.0).rounded(.down))))
                for (slotIdx, p) in chosen.enumerated() {
                    let pid = p.fieldString("id")
                    let lvl = max(1, baseLevel - (slotIdx == 0 ? 0 : 1))
                    let aircraft = max(12, min(lvl * 40, Int(Double(lvl * 24) * (0.65 + min(1.0, airScore / 80.0) * 0.65))))
                    let rangeWorld = baseRangeBase * rangeScale * (0.86 + Double(lvl) * 0.09)
                    let prevSup = r.regimes.airBases[pid].superiority.optionalNumber ?? 0.55
                    let b = JS.object()
                    b.nationId = JS(nid)
                    b.level = JS(lvl)
                    b.radar = JS(slotIdx == 0 ? max(1, radarLvl) : radarLvl)
                    b.aa = JS(min(5, lvl))
                    b.aircraft = JS(aircraft)
                    b.range = JS(rangeWorld)
                    b.superiority = JS(max(0.15, min(0.95, prevSup)))
                    basesObj[pid] = b
                }
            }
            r.regimes.airBases = basesObj
        }

        // 每 2 日在交战态下刷新活跃空军出击航线与局部制空权
        guard soa.warCount > 0 else {
            if !r.regimes.airSorties.isNull && r.regimes.airSorties.length > 0 {
                r.regimes.airSorties = .array([])
            }
            return
        }
        guard day % 2 == 0 || r.regimes.airSorties.isNull else { return }

        let basesObj = r.regimes.airBases
        guard !basesObj.isNull, basesObj.objectCount > 0 else { return }

        // 收集活跃交战/围城/前线热点州
        var hotTargetPids = [String: Int]() // pid -> priority (3=battle, 2=siege, 1=border war front)
        for sg in r.occupation.sieges.asArray {
            let pid = sg.fieldString("provinceId")
            if !pid.isEmpty { hotTargetPids[pid] = max(hotTargetPids[pid] ?? 0, 2) }
        }
        for a in r.world.armies.asArray where a.fieldNumber("troops") > 0 && a.fieldString("status") == "fighting" {
            let pid = a.fieldString("provinceId")
            if !pid.isEmpty { hotTargetPids[pid] = 3 }
        }
        if hotTargetPids.count < 16 {
            for p in provs {
                let pid = p.fieldString("id")
                guard let pi = soa.provIndex[pid] else { continue }
                let ci = Int(soa.provController[pi])
                guard ci >= 0 && ci < soa.nationCount && soa.hasAnyWar[ci] != 0 else { continue }
                let start = Int(soa.adjOffsets[pi]), end = Int(soa.adjOffsets[pi + 1])
                var touchesEnemy = false
                for eIdx in start..<end {
                    let nb = Int(soa.adjList[eIdx])
                    let nci = Int(soa.provController[nb])
                    if nci >= 0 && soa.isAtWar(ci, nci) { touchesEnemy = true; break }
                }
                if touchesEnemy && hotTargetPids[pid] == nil {
                    hotTargetPids[pid] = 1
                }
            }
        }

        // 整理所有活跃机场条目（按稳定顺序，保证 100% 确定性！）
        struct BaseRec {
            let pid: String; let nationId: String; let nationIdx: Int
            let x: Double; let y: Double; let range: Double; let power: Double
        }
        var baseRecs = [BaseRec]()
        for pid in basesObj.objectKeys.sorted() {
            let b = basesObj[pid]
            guard let pi = soa.provIndex[pid], pi >= 0 && pi < provs.count else { continue }
            let p = provs[pi]
            let ctrl = p.fieldString("controller")
            guard let ni = soa.nationIndex[ctrl] else { continue }
            b.nationId = JS(ctrl)
            let ac = max(8.0, b.aircraft.optionalNumber ?? 20.0)
            let rad = 1.0 + (b.radar.optionalNumber ?? 0.0) * 0.22
            let rng = max(40.0, b.range.optionalNumber ?? (150.0 * rangeScale))
            let airSpiritMult = max(0.50, 1.0 + NationalSpirits.aggregate(r, nationId: ctrl).airAttackPct / 100.0)
            baseRecs.append(BaseRec(pid: pid, nationId: ctrl, nationIdx: ni, x: soa.provCenterX[pi], y: soa.provCenterY[pi], range: rng, power: ac * rad * airSpiritMult))
        }

        let sortedTargets = hotTargetPids.keys.sorted { a, b in
            let pa = hotTargetPids[a] ?? 0, pb = hotTargetPids[b] ?? 0
            return pa != pb ? pa > pb : a < b
        }

        // v38.5.9 空军智能前调（每 5 日）：将后方远离战区的冗余机群转场至主战区前沿机场，集中夺取局部制空权与 CAS 支援
        if day % 5 == 0 && !sortedTargets.isEmpty && baseRecs.count >= 2 {
            var hasHotInRange = Set<String>()
            for base in baseRecs where soa.hasAnyWar[base.nationIdx] != 0 {
                for tPid in sortedTargets {
                    guard let tpi = soa.provIndex[tPid], tpi >= 0 && tpi < soa.provinceCount else { continue }
                    let tci = Int(soa.provController[tpi])
                    guard tci >= 0 && tci < soa.nationCount && (soa.isAtWar(base.nationIdx, tci) || tci == base.nationIdx) else { continue }
                    if hypot(soa.provCenterX[tpi] - base.x, soa.provCenterY[tpi] - base.y) <= base.range * 0.98 {
                        hasHotInRange.insert(base.pid)
                        break
                    }
                }
            }
            var byNation = [String: [BaseRec]]()
            for base in baseRecs where soa.hasAnyWar[base.nationIdx] != 0 {
                byNation[base.nationId, default: []].append(base)
            }
            for nid in byNation.keys.sorted() {
                guard let group = byNation[nid], group.count >= 2 else { continue }
                let front = group.filter { hasHotInRange.contains($0.pid) && (basesObj[$0.pid].aircraft.optionalNumber ?? 0) < 54 }
                let rear = group.filter { !hasHotInRange.contains($0.pid) && (basesObj[$0.pid].aircraft.optionalNumber ?? 0) >= 34 }
                if let donor = rear.first, let receiver = front.first {
                    let curD = basesObj[donor.pid].aircraft.optionalNumber ?? 34
                    let curR = basesObj[receiver.pid].aircraft.optionalNumber ?? 20
                    let shift = min(10.0, max(0.0, curD - 20.0))
                    if shift >= 4.0 {
                        basesObj[donor.pid].aircraft = JS(Int((curD - shift).rounded()))
                        basesObj[receiver.pid].aircraft = JS(Int((curR + shift).rounded()))
                    }
                }
            }
        }

        var sorties = [JS]()
        sorties.reserveCapacity(18)
        var casHitProvs = [(pid: String, attackerId: String, power: Double)]()
        var navalStrikes = [(fleetId: String, attackerId: String, power: Double)]()

        // v39.1.9 采集同海域敌舰位置与 L2 战役空援请求（严格保留近现代时代门控，冷兵器时代零运行）
        let liveFleetLocations: [(id: String, nationIdx: Int, x: Double, y: Double, nearestProvId: String?)] = {
            guard let bridge = Armies.bridge, !r.navy.isNull, !r.navy.fleets.isNull else { return [] }
            let g = bridge.graph
            var list = [(String, Int, Double, Double, String?)]()
            for fl in r.navy.fleets.asArray where fl.status.asString != "lost" && fl.ships.asInt > 0 {
                let fid = fl.id.asString
                guard let fni = soa.nationIndex[fl.nationId.asString], !r.fleetPositions.records[fid].isNull else { continue }
                let pt = g.location(bridge.travel(r.fleetPositions.records[fid])).point
                // 找到离该敌舰最近的港口/州用于绘制空袭出击航线
                var nearPid: String? = nil
                var bestD = Double.infinity
                for port in (Naval.sea?.ports ?? []) {
                    let d = hypot(port.center.x - pt.x, port.center.y - pt.y)
                    if d < bestD { bestD = d; nearPid = port.provinceId }
                }
                list.append((fid, fni, pt.x, pt.y, nearPid))
            }
            return list
        }()

        // 统计战区敌军兵力密度，让对地支援 CAS 优先打击敌军最密集或正在激战的战区
        var troopsDensityByProv = [String: Double]()
        for a in r.world.armies.asArray where a.fieldNumber("troops") > 0 && a.fieldString("status") != "destroyed" {
            let pid = a.fieldString("provinceId")
            if !pid.isEmpty { troopsDensityByProv[pid, default: 0] += a.fieldNumber("troops") }
        }

        for base in baseRecs {
            guard soa.hasAnyWar[base.nationIdx] != 0 else {
                // 和平/未战时快速恢复机场油弹与整备度
                let curR = basesObj[base.pid].readiness.optionalNumber ?? 1.0
                basesObj[base.pid].readiness = JS(min(1.0, curR + 0.20))
                basesObj[base.pid].aiStateTag = JS(TacticalUtilityAI.AirMissionState.standby.badgeLabel)
                continue
            }
            if sorties.count >= 18 { break }

            let prof = AIProfile.evaluate(r, nationId: base.nationId, soa: soa)
            let prevReadiness = basesObj[base.pid].readiness.optionalNumber ?? 0.90
            let prevSup = basesObj[base.pid].superiority.optionalNumber ?? 0.55

            // 读取 L2 战役层的空军协同请求（两栖抢滩制空/对海/CAS）
            var jointTargets = Set<String>()
            if !r.regimes.airRequests.isNull, r.regimes.airRequests[base.nationId].isArray {
                for req in r.regimes.airRequests[base.nationId].asArray {
                    if let tPid = req.targetProvId.optionalString, !tPid.isEmpty {
                        jointTargets.insert(tPid)
                    }
                }
            }

            // 检查航程内是否存在敌机威胁、激战陆军与敌方舰队
            let enemyAirInRange = baseRecs.contains { other in
                other.nationIdx != base.nationIdx && soa.isAtWar(base.nationIdx, other.nationIdx)
                    && hypot(other.x - base.x, other.y - base.y) <= (base.range + other.range) * 0.75
            }
            let enemyFleetTarget = liveFleetLocations.first { fl in
                soa.isAtWar(base.nationIdx, fl.nationIdx) && hypot(fl.x - base.x, fl.y - base.y) <= base.range * 0.98
            }

            var bestTarget: (pid: String, score: Double, kind: Int)? = nil
            for tPid in sortedTargets {
                guard let tpi = soa.provIndex[tPid], tpi >= 0 && tpi < soa.provinceCount else { continue }
                let tci = Int(soa.provController[tpi])
                guard tci >= 0 && tci < soa.nationCount else { continue }
                let isEnemyLand = soa.isAtWar(base.nationIdx, tci)
                let isOwnFront = (tci == base.nationIdx) && ((hotTargetPids[tPid] ?? 0) >= 2)
                guard isEnemyLand || isOwnFront else { continue }
                let dist = hypot(soa.provCenterX[tpi] - base.x, soa.provCenterY[tpi] - base.y)
                guard dist > 6.0 && dist <= base.range * 0.98 else { continue }
                let prio = Double(hotTargetPids[tPid] ?? 1)
                let densityBonus = min(45.0, (troopsDensityByProv[tPid] ?? 0.0) / 300.0)
                let jointBonus = jointTargets.contains(tPid) ? 40.0 : 0.0
                var sc = prio * 100.0 + densityBonus + jointBonus - dist * 0.15 + (isEnemyLand ? 25.0 : 0.0)
                sc = AIProfile.noisyUtility(baseScore: sc, profile: prof, seedKey: "\(base.pid)|airTgt|\(tPid)", day: day)
                let kind: Int = isOwnFront ? 0 : (prio >= 2.0 ? 1 : 2)
                if bestTarget == nil || sc > bestTarget!.score {
                    bestTarget = (tPid, sc, kind)
                }
            }

            // 用 6 态空军 FSM 决定本轮任务（机场待命 / 夺取制空 / 防空拦截 / 对地支援 / 对海打击 / 返航补给）
            let airMission = TacticalUtilityAI.evaluateAirBase(
                context: .init(
                    baseId: base.pid,
                    era: era,
                    atWar: true,
                    readiness: prevReadiness,
                    localSuperiority: prevSup,
                    enemyAirThreat: enemyAirInRange,
                    activeGroundBattle: bestTarget != nil,
                    enemyFleetInRange: enemyFleetTarget != nil,
                    jointAmphibiousRequested: !jointTargets.isEmpty,
                    day: day
                ),
                profile: prof
            )
            basesObj[base.pid].aiStateTag = JS(airMission.badgeLabel)

            if airMission == .rtb || airMission == .standby {
                basesObj[base.pid].readiness = JS(min(1.0, prevReadiness + 0.22))
                continue
            }

            // 执行空军出击并扣除整备/油弹（空权至上学说高出击率伴随更快整备损耗 Trade-off）
            let burn = 0.14 * prof.airReadinessBurnMult
            basesObj[base.pid].readiness = JS(max(0.05, prevReadiness - burn))

            if airMission == .navalStrike, let fleetTgt = enemyFleetTarget {
                // 对海打击：直接削弱航程内敌方主力舰船体并生成掠海打击航线！
                let tx = fleetTgt.x, ty = fleetTgt.y
                var friendlyPow = base.power, enemyPow = 0.0
                for other in baseRecs where other.pid != base.pid {
                    let d = hypot(other.x - tx, other.y - ty)
                    guard d <= other.range * 1.15 else { continue }
                    if other.nationIdx == base.nationIdx { friendlyPow += other.power * 0.7 }
                    else if soa.isAtWar(base.nationIdx, other.nationIdx) { enemyPow += other.power }
                }
                let sup = friendlyPow / max(1.0, friendlyPow + enemyPow)
                basesObj[base.pid].superiority = JS((sup * 100.0).rounded() / 100.0)
                navalStrikes.append((fleetTgt.id, base.nationId, sup * max(0.6, prof.airStrikeWeight)))
                if let nearPid = fleetTgt.nearestProvId, nearPid != base.pid {
                    let s = JS.object()
                    s.from = JS(base.pid); s.to = JS(nearPid); s.nationId = JS(base.nationId)
                    s.kind = JS(2); s.intensity = JS(max(0.45, min(1.0, 0.50 + sup * 0.50)))
                    sorties.append(s)
                }
                continue
            }

            guard let target = bestTarget, let targetPi = soa.provIndex[target.pid], targetPi >= 0 && targetPi < soa.provinceCount else { continue }

            // 计算目标空域局部制空权（我方航程内机场总战力 vs 敌方航程内机场总战力）
            let tx = soa.provCenterX[targetPi], ty = soa.provCenterY[targetPi]
            var friendlyPow = base.power, enemyPow = 0.0
            for other in baseRecs where other.pid != base.pid {
                let d = hypot(other.x - tx, other.y - ty)
                guard d <= other.range * 1.15 else { continue }
                if other.nationIdx == base.nationIdx { friendlyPow += other.power * 0.7 }
                else if soa.isAtWar(base.nationIdx, other.nationIdx) { enemyPow += other.power }
            }
            let sup = friendlyPow / max(1.0, friendlyPow + enemyPow)
            basesObj[base.pid].superiority = JS((sup * 100.0).rounded() / 100.0)

            let resolvedKind: Int = (airMission == .intercept || airMission == .airSuperiority) ? 0 : (airMission == .cas ? 1 : target.kind)
            let s = JS.object()
            s.from = JS(base.pid)
            s.to = JS(target.pid)
            s.nationId = JS(base.nationId)
            s.kind = JS(resolvedKind)
            s.intensity = JS(max(0.35, min(1.0, 0.45 + sup * 0.55)))
            sorties.append(s)

            if resolvedKind >= 1 && sup >= 0.48 {
                casHitProvs.append((target.pid, base.nationId, sup))
            }
        }
        r.regimes.airSorties = .array(sorties)

        // 对海空袭实际舰船损毁回馈（防止无脑纯海军忽视制空权）
        if !navalStrikes.isEmpty && !r.maritime.isNull && !r.maritime.hulls.isNull {
            for hit in navalStrikes {
                guard let curHull = r.maritime.hulls[hit.fleetId].optionalNumber, curHull > 20.0 else { continue }
                let dmg = min(curHull * 0.14, 12.0 + hit.power * 18.0)
                r.maritime.hulls[hit.fleetId] = JS(max(15.0, (curHull - dmg).rounded()))
            }
        }

        // 每 4 日将实战制空与近距支援 CAS 温和回馈到前线敌军士气/补给，让空军优势真正改变战局！
        if day % 4 == 0 && !casHitProvs.isEmpty {
            let hitByProv = Dictionary(casHitProvs.map { ($0.pid, ($0.attackerId, $0.power)) }, uniquingKeysWith: { a, b in a.1 >= b.1 ? a : b })
            for a in r.world.armies.asArray where a.fieldNumber("troops") > 0 && a.fieldString("status") != "destroyed" {
                let pid = a.fieldString("provinceId")
                guard let hit = hitByProv[pid] else { continue }
                let an = a.fieldString("nationId")
                guard let ni1 = soa.nationIndex[hit.0], let ni2 = soa.nationIndex[an], soa.isAtWar(ni1, ni2) else { continue }
                let sup = hit.1
                let curMorale = a.morale.optionalNumber ?? 75.0
                let curSup = a.supplies.optionalNumber ?? 80.0
                a.morale = JS(max(22.0, curMorale - (1.2 + sup * 1.4)))
                a.supplies = JS(max(15.0, curSup - (1.5 + sup * 1.8)))
            }
        }
    }

    /// 导出当前世界的实体机场航程与活跃出击航线供 `GameState` 与 Metal 渲染层直接使用。
    public static func snapshotOverlays(
        _ r: JS,
        provIndex pi: [String: Int],
        nationIndex ni: [String: Int],
        scale: Double
    ) -> (bases: [GameState.AirbaseOverlay], sorties: [GameState.AirSortieOverlay]) {
        guard UnitKinds.enabled, !r.regimes.isNull, r.regimes.enabled.isTruthy,
              isAirWarfareEnabled(era: HistoricalEra.current(r)) else { return ([], []) }
        let safeScale = max(0.001, scale)
        var bases = [GameState.AirbaseOverlay]()
        let provArr = r.world.provinces.asArray
        var liveBaseRange = [Int: (nation: Int, rangeWorld: Double, x: Double, y: Double)]()
        if !r.regimes.airBases.isNull {
            for pid in r.regimes.airBases.objectKeys.sorted() {
                guard let pIdx = pi[pid], provArr.indices.contains(pIdx) else { continue }
                let b = r.regimes.airBases[pid]
                let liveCtrl = provArr[pIdx].fieldString("controller")
                let nid = !liveCtrl.isEmpty ? liveCtrl : (b.nationId.optionalString ?? "")
                guard let nIdx = ni[nid] else { continue }
                let rngWorld = (b.range.optionalNumber ?? 140.0) / safeScale
                bases.append(GameState.AirbaseOverlay(
                    province: pIdx,
                    nation: nIdx,
                    level: b.level.safeOptionalInt ?? 1,
                    radar: b.radar.safeOptionalInt ?? 0,
                    aircraft: b.aircraft.safeOptionalInt ?? 24,
                    range: rngWorld,
                    superiority: b.superiority.optionalNumber ?? 0.55
                ))
                liveBaseRange[pIdx] = (nIdx, rngWorld, provArr[pIdx].center.x.asNumber / safeScale, provArr[pIdx].center.y.asNumber / safeScale)
            }
        }
        var sorties = [GameState.AirSortieOverlay]()
        if !r.regimes.airSorties.isNull && r.regimes.airSorties.isArray {
            var warPairs = Set<String>()
            if !r.world.statecraft.isNull && !r.world.statecraft.relations.isNull {
                for rel in r.world.statecraft.relations.asArray where rel.status.asString == "war" {
                    let a = rel.a.asString, b = rel.b.asString
                    warPairs.insert(a < b ? "\(a)|\(b)" : "\(b)|\(a)")
                }
            }
            for s in r.regimes.airSorties.asArray {
                guard let fPid = s.from.optionalString, let tPid = s.to.optionalString,
                      let nid = s.nationId.optionalString,
                      let fIdx = pi[fPid], let tIdx = pi[tPid], fIdx != tIdx,
                      provArr.indices.contains(fIdx), provArr.indices.contains(tIdx),
                      let nIdx = ni[nid] else { continue }
                // v38.8.7：实时拦截易手机场、超航程圈越界或停战后的僵尸出击航线
                guard let baseInfo = liveBaseRange[fIdx], baseInfo.nation == nIdx else { continue }
                let kind = s.kind.safeOptionalInt ?? 1
                let tCtrl = provArr[tIdx].fieldString("controller")
                if kind >= 1 {
                    let key = nid < tCtrl ? "\(nid)|\(tCtrl)" : "\(tCtrl)|\(nid)"
                    guard warPairs.contains(key) else { continue }
                } else {
                    guard tCtrl == nid else { continue }
                }
                let tx = provArr[tIdx].center.x.asNumber / safeScale
                let ty = provArr[tIdx].center.y.asNumber / safeScale
                let distWorld = hypot(tx - baseInfo.x, ty - baseInfo.y)
                guard distWorld > 1.0 && distWorld <= baseInfo.rangeWorld * 1.02 else { continue }
                sorties.append(GameState.AirSortieOverlay(
                    from: fIdx,
                    to: tIdx,
                    nation: nIdx,
                    kind: kind,
                    intensity: s.intensity.optionalNumber ?? 0.75
                ))
            }
        }
        return (bases, sorties)
    }

    /// v38.5.8 真实运行态伞兵空降前检桥：校验目标州在当前航程内的我方机场飞机总数（≥12 架）与局部制空权（≥60%）。
    public static func validateLiveAirborneDrop(
        _ r: JS,
        nationId: String,
        targetProvinceId: String
    ) -> AirborneDropVerdict {
        let era = HistoricalEra.current(r)
        guard isAirWarfareEnabled(era: era) else {
            return validateAirborneDrop(
                era: era,
                transportWings: [],
                baseCoords: [:],
                targetX: 0,
                targetY: 0,
                localAirSuperiority: 0,
                defenderAALevel: 0,
                techLevel: 1
            )
        }
        var targetXY: (x: Double, y: Double)? = nil
        var provCenter = [String: (x: Double, y: Double)]()
        for p in r.world.provinces.asArray {
            let pid = p.fieldString("id")
            let xy = (x: p.center.x.asNumber, y: p.center.y.asNumber)
            provCenter[pid] = xy
            if pid == targetProvinceId { targetXY = xy }
        }
        guard let txy = targetXY else {
            return AirborneDropVerdict(allowed: false, reason: "目标州不存在", initialSupplyDays: 0, expectedDropLossRatio: 0)
        }
        var friendlyPower = 0.0
        var enemyPower = 0.0
        var transportWings = [AirWing]()
        var inRangeBaseCoords = [String: (x: Double, y: Double)]()
        let warSet: Set<String> = {
            var s = Set<String>()
            for rel in r.world.statecraft.relations.asArray where rel.status.asString == "war" {
                let a = rel.a.asString, b = rel.b.asString
                if a == nationId { s.insert(b) } else if b == nationId { s.insert(a) }
            }
            return s
        }()
        if !r.regimes.isNull && !r.regimes.airBases.isNull {
            for pid in r.regimes.airBases.objectKeys.sorted() {
                guard let bxy = provCenter[pid] else { continue }
                let b = r.regimes.airBases[pid]
                guard let bnid = b.nationId.optionalString else { continue }
                let ac = b.aircraft.safeOptionalInt ?? 0
                let rng = max(40.0, b.range.optionalNumber ?? 140.0)
                let dist = hypot(txy.x - bxy.x, txy.y - bxy.y)
                guard ac > 0 && dist <= rng * 1.15 else { continue }
                let rad = 1.0 + (b.radar.optionalNumber ?? 0.0) * 0.22
                if bnid == nationId {
                    friendlyPower += Double(ac) * rad
                    transportWings.append(AirWing(
                        id: "live-tr-\(pid)",
                        nationId: nationId,
                        name: "空运联队",
                        homeProvinceId: pid,
                        type: .transport,
                        aircraft: ac,
                        maxAircraft: max(40, ac),
                        mission: .airborneDrop,
                        targetZoneId: targetProvinceId
                    ))
                    inRangeBaseCoords[pid] = txy
                } else if warSet.contains(bnid) {
                    enemyPower += Double(ac) * rad
                }
            }
        }
        let sup = (friendlyPower + enemyPower) > 0 ? (friendlyPower / (friendlyPower + enemyPower)) : 0.0
        let defAA = r.regimes.airBases.isNull ? 0 : (r.regimes.airBases[targetProvinceId].aa.safeOptionalInt ?? 0)
        let milTech = WorldDepth.techLevel(r, nation: nationId, branch: .military)
        return validateAirborneDrop(
            era: era,
            transportWings: transportWings,
            baseCoords: inRangeBaseCoords,
            targetX: txy.x,
            targetY: txy.y,
            localAirSuperiority: sup,
            defenderAALevel: defAA,
            techLevel: milTech
        )
    }

    /// v39.0.9：实时局部空域制空权加成（根据覆盖战区州郡的双方机场飞机数、雷达链与高炮实时解算，返回 0.84...1.26）。
    public static func localAirSuperiorityBonus(
        _ r: JS,
        nationId: String,
        enemyId: String,
        at province: JS,
        terrain: String? = nil
    ) -> Double {
        guard UnitKinds.enabled, !r.regimes.isNull, !r.regimes.airBases.isNull, r.regimes.airBases.objectCount > 0 else { return 1.0 }
        let era = HistoricalEra.current(r)
        guard isAirWarfareEnabled(era: era) else { return 1.0 }
        let tx = province.center.x.asNumber, ty = province.center.y.asNumber
        let soa = WorldSoA.shared(for: r)
        var myPow = 0.0, foePow = 0.0
        r.regimes.airBases.forEachEntry { pid, b in
            guard let bnid = b.optFieldString("nationId"), bnid == nationId || bnid == enemyId else { return }
            let ac = b.optFieldNumber("aircraft") ?? 0
            guard ac > 0 else { return }
            guard let pi = soa.provIndex[pid], pi >= 0 && pi < soa.provCenterX.count else { return }
            let rng = max(40.0, b.optFieldNumber("range") ?? 140.0)
            let dx = tx - soa.provCenterX[pi], dy = ty - soa.provCenterY[pi]
            guard abs(dx) <= rng * 1.15 && abs(dy) <= rng * 1.15 && (dx * dx + dy * dy) <= (rng * 1.15) * (rng * 1.15) else { return }
            let rad = 1.0 + (b.optFieldNumber("radar") ?? 0) * 0.22
            let powVal = ac * rad
            if bnid == nationId { myPow += powVal } else { foePow += powVal }
        }
        guard myPow + foePow >= 6.0 else { return 1.0 }
        let share = myPow / (myPow + foePow)
        let terrainFactor: Double = terrain == "mountain" ? 0.55 : (terrain == "forest" ? 0.75 : 1.0)
        let delta = (share - 0.5) * 0.52 * terrainFactor
        return max(0.84, min(1.26, 1.0 + delta))
    }
}
