import Foundation
#if canImport(Glibc)
import Glibc
#elseif canImport(Darwin)
import Darwin
#endif

/// v38.5.2（Phase 3.1）真实海区制海权、特遣舰队状态机、五阶段海战结算与四步两栖登陆闭环：
/// 1. 战略海区划分与 0–100% 实时制海权（`SeaZoneControl`）：结合主力舰/航母/巡驱/潜艇编制、任务倍率、舰体完好度、提督加成与近海制空权；
/// 2. 特遣舰队状态机（`TaskForceState`）：巡弋制海 / 两栖战前集结 / 护航运兵 / 滩头岸轰 / 封锁敌港 / 潜艇破交 / 航母突击 / 返坞维修；
/// 3. 五阶段海战解算器（`PhasedNavalBattle`）：侦察索敌 → 舰载机先手空袭 → 主力炮战 → 鱼雷与反潜屏护 → 追击与脱战；
/// 4. 四步两栖登陆闭环（`AmphibiousOperation`）：① 夺取制海权集结 → ② 己方不封锁海港登船 → ③ 护航航渡+岸轰（无制海权遭真实截杀）→ ④ 强行抢滩与海上补给线维系。
/// 全部规则严格隔离在 App 规则模式，绝不影响旧网页逐字节对照 Golden Tests。
public enum SeaZoneControl {

    // MARK: - 1. Strategic Sea Zones

    public struct SeaZoneSpec: Codable, Sendable, Equatable, Identifiable {
        public let id: String
        public let name: String
        public let lonMin: Double
        public let lonMax: Double
        public let latMin: Double
        public let latMax: Double

        public init(id: String, name: String, lonMin: Double, lonMax: Double, latMin: Double, latMax: Double) {
            self.id = id; self.name = name
            self.lonMin = lonMin; self.lonMax = lonMax
            self.latMin = latMin; self.latMax = latMax
        }

        public func contains(lon: Double, lat: Double) -> Bool {
            lon >= lonMin && lon <= lonMax && lat >= latMin && lat <= latMax
        }
    }

    public static let canonicalZones: [SeaZoneSpec] = [
        SeaZoneSpec(id: "bohai_yellow",   name: "渤海与黄海",     lonMin: 117.0, lonMax: 126.8, latMin: 33.5, latMax: 41.2),
        SeaZoneSpec(id: "east_china_sea", name: "东海与长江口",   lonMin: 119.0, lonMax: 131.5, latMin: 24.0, latMax: 33.5),
        SeaZoneSpec(id: "south_china_sea",name: "南海航道",       lonMin: 105.0, lonMax: 122.0, latMin: 2.0,  latMax: 24.0),
        SeaZoneSpec(id: "sea_of_japan",   name: "日本海与对马",   lonMin: 126.8, lonMax: 142.0, latMin: 33.5, latMax: 46.5),
        SeaZoneSpec(id: "west_pacific",   name: "西太平洋海域",   lonMin: 131.5, lonMax: 165.0, latMin: -5.0, latMax: 45.0),
        SeaZoneSpec(id: "english_channel",name: "英吉利海峡",     lonMin: -6.0,  lonMax: 2.5,   latMin: 48.2, latMax: 51.6),
        SeaZoneSpec(id: "north_sea",      name: "北海",           lonMin: -4.0,  lonMax: 10.5,  latMin: 51.6, latMax: 62.0),
        SeaZoneSpec(id: "baltic_sea",     name: "波罗的海",       lonMin: 10.5,  lonMax: 30.5,  latMin: 53.5, latMax: 66.0),
        SeaZoneSpec(id: "mediterranean",  name: "地中海",         lonMin: -6.0,  lonMax: 36.5,  latMin: 30.0, latMax: 45.5),
        SeaZoneSpec(id: "black_sea",      name: "黑海",           lonMin: 27.0,  lonMax: 42.0,  latMin: 40.5, latMax: 47.5),
        SeaZoneSpec(id: "north_atlantic", name: "北大西洋航线",   lonMin: -65.0, lonMax: -6.0,  latMin: 25.0, latMax: 64.0),
        SeaZoneSpec(id: "indian_ocean",   name: "印度洋",         lonMin: 40.0,  lonMax: 105.0, latMin: -35.0, latMax: 26.0),
        SeaZoneSpec(id: "central_pacific",name: "中太平洋战区",   lonMin: 165.0, lonMax: 180.0, latMin: -10.0, latMax: 40.0),
    ]

    /// 根据经纬度解析战略海区 ID；非历史地图或未命中命名海区时按象限生成确定性海域编号。
    public static func zoneId(forLon lon: Double, lat: Double) -> String {
        for z in canonicalZones where z.contains(lon: lon, lat: lat) {
            return z.id
        }
        let qx = Int(((lon + 180.0) / 45.0).rounded(.down))
        let qy = Int(((lat + 90.0) / 30.0).rounded(.down))
        return "ocean_\(max(0, min(7, qx)))_\(max(0, min(5, qy)))"
    }

    public static func zoneName(for id: String) -> String {
        if let hit = canonicalZones.first(where: { $0.id == id }) { return hit.name }
        return "远洋战区"
    }

    // MARK: - 2. Task Force FSM

    public enum TaskForceState: String, Codable, CaseIterable, Sendable {
        case patrol             = "patrol"              // 巡弋制海
        case stagingAmphibious  = "staging_amphibious"  // 两栖战前集结
        case escortingConvoy    = "escorting_convoy"    // 护航运兵船队
        case shoreBombardment   = "shore_bombardment"   // 滩头舰炮岸轰
        case blockadePort       = "blockade_port"       // 封锁敌港
        case convoyRaiding      = "convoy_raiding"      // 潜艇破交袭扰
        case carrierStrike      = "carrier_strike"      // 航母特混突击
        case returningToDock    = "returning_to_dock"   // 受损返航船坞
        case repairing          = "repairing"           // 进坞维修补给

        public var label: String {
            switch self {
            case .patrol:            return "巡弋制海"
            case .stagingAmphibious: return "两栖集结"
            case .escortingConvoy:   return "护航运兵"
            case .shoreBombardment:  return "滩头岸轰"
            case .blockadePort:      return "封锁敌港"
            case .convoyRaiding:     return "破交袭扰"
            case .carrierStrike:     return "航母突击"
            case .returningToDock:   return "返坞途次"
            case .repairing:         return "船坞维修"
            }
        }

        /// 各任务对所在海区制海权的投影权重（返坞/修船不提供制海权）。
        public var projectionMultiplier: Double {
            switch self {
            case .patrol:            return 1.25
            case .carrierStrike:     return 1.30
            case .stagingAmphibious: return 1.15
            case .escortingConvoy:   return 1.10
            case .shoreBombardment:  return 1.00
            case .blockadePort:      return 1.05
            case .convoyRaiding:     return 0.72
            case .returningToDock:   return 0.0
            case .repairing:         return 0.0
            }
        }
    }

    public struct FleetComposition: Codable, Sendable, Equatable {
        public var carriers: Int
        public var battleships: Int
        public var cruisersDestroyers: Int
        public var submarines: Int
        public var transports: Int

        public init(carriers: Int = 0, battleships: Int = 0, cruisersDestroyers: Int = 0, submarines: Int = 0, transports: Int = 0) {
            self.carriers = max(0, carriers)
            self.battleships = max(0, battleships)
            self.cruisersDestroyers = max(0, cruisersDestroyers)
            self.submarines = max(0, submarines)
            self.transports = max(0, transports)
        }

        public var combatShips: Int { carriers + battleships + cruisersDestroyers + submarines }
        public var capitalShips: Int { carriers + battleships }

        /// 屏护比（驱逐/巡洋舰相对主力舰的数量比；`>= 2.0` 时反潜与防雷屏护拉满）。
        public var screenRatio: Double {
            let caps = max(1, capitalShips)
            return min(3.0, Double(cruisersDestroyers) / Double(caps))
        }

        /// 由既有 `MaritimeWarfare.FleetMeta`（三舰种）按历史时代无损映射至细化舰种编制。
        public static func from(meta: MaritimeWarfare.FleetMeta, era: HistoricalEra) -> FleetComposition {
            let h = max(0, meta.heavy)
            let l = max(0, meta.light)
            let g = max(0, meta.gunboats)
            switch era {
            case .ww2, .modern:
                let cv = h >= 3 ? max(1, h / 3) : 0
                let bb = max(0, h - cv)
                return FleetComposition(carriers: cv, battleships: bb, cruisersDestroyers: l, submarines: g, transports: max(1, (h + l) / 4))
            case .ww1:
                return FleetComposition(carriers: 0, battleships: h, cruisersDestroyers: l, submarines: g, transports: max(1, (h + l) / 4))
            default:
                return FleetComposition(carriers: 0, battleships: h, cruisersDestroyers: l, submarines: 0, transports: max(1, g))
            }
        }

        public var baseSeaControlWeight: Double {
            Double(carriers) * 18.0
                + Double(battleships) * 12.0
                + Double(cruisersDestroyers) * 4.5
                + Double(submarines) * 3.2
        }
    }

    public struct TaskForceInput: Sendable, Equatable {
        public let fleetId: String
        public let nationId: String
        public let zoneId: String
        public let state: TaskForceState
        public let composition: FleetComposition
        public let hullRatio: Double       // 0...1
        public let foodRatio: Double       // 0...1
        public let admiralBonusPct: Double // 0...40
        public let navTech: Int            // 1...6
        public let atFriendlyPort: Bool

        public init(
            fleetId: String,
            nationId: String,
            zoneId: String,
            state: TaskForceState,
            composition: FleetComposition,
            hullRatio: Double,
            foodRatio: Double,
            admiralBonusPct: Double = 0,
            navTech: Int = 1,
            atFriendlyPort: Bool = false
        ) {
            self.fleetId = fleetId; self.nationId = nationId; self.zoneId = zoneId
            self.state = state; self.composition = composition
            self.hullRatio = max(0, min(1, hullRatio))
            self.foodRatio = max(0, min(1, foodRatio))
            self.admiralBonusPct = max(0, min(60, admiralBonusPct))
            self.navTech = max(1, min(10, navTech))
            self.atFriendlyPort = atFriendlyPort
        }
    }

    /// 舰队状态机单日自动流转（受损 `< 42%` 或缺粮 `< 18%` 自动返港进坞，修满 `>= 88%` 恢复原战备任务）。
    public static func stepTaskForceState(
        current: TaskForceState,
        desiredActive: TaskForceState,
        hullRatio: Double,
        foodRatio: Double,
        atFriendlyPort: Bool
    ) -> TaskForceState {
        if current == .repairing {
            if hullRatio >= 0.88 && foodRatio >= 0.65 {
                return desiredActive
            }
            return .repairing
        }
        if current == .returningToDock {
            return atFriendlyPort ? .repairing : .returningToDock
        }
        if hullRatio < 0.42 || foodRatio < 0.18 {
            return atFriendlyPort ? .repairing : .returningToDock
        }
        return desiredActive
    }

    // MARK: - 3. Zone Control Evaluation (0–100%)

    public struct ZoneStatus: Sendable, Equatable {
        public let zoneId: String
        public let powerByNation: [String: Double]
        public let shareByNation: [String: Double] // 0...1
        public let totalPower: Double
        public let dominantNationId: String?
        public let dominantShare: Double
        public let contested: Bool

        /// 查询某国（及可选盟友集合）在该海区的联合制海权比例（0...1）。
        public func coalitionControl(nations: Set<String>) -> Double {
            guard totalPower > 1e-6 else { return 0 }
            var sum = 0.0
            for n in nations { sum += powerByNation[n] ?? 0 }
            return max(0, min(1, sum / totalPower))
        }
    }

    /// 确定性汇总各海区制海权（支持叠加岸基海空军制空权修正 `airSupportByZoneNation`）。
    public static func evaluateZones(
        taskForces: [TaskForceInput],
        airSupportByZoneNation: [String: [String: Double]] = [:]
    ) -> [String: ZoneStatus] {
        var raw = [String: [String: Double]]()
        for tf in taskForces {
            let mult = tf.state.projectionMultiplier
            guard mult > 0, tf.composition.combatShips > 0, tf.hullRatio > 0.05 else { continue }
            let techFactor = 1.0 + Double(tf.navTech - 1) * 0.12
            let admFactor = 1.0 + tf.admiralBonusPct * 0.01
            let pwr = tf.composition.baseSeaControlWeight * mult * (0.25 + 0.75 * tf.hullRatio) * techFactor * admFactor
            raw[tf.zoneId, default: [:]][tf.nationId, default: 0] += pwr
        }
        // 叠加岸基航空兵制海/侦察支援（最多额外贡献对应海区制海权权重）
        for (zid, map) in airSupportByZoneNation {
            for (nid, airPwr) in map where airPwr > 0 {
                raw[zid, default: [:]][nid, default: 0] += airPwr
            }
        }
        var out = [String: ZoneStatus](minimumCapacity: raw.count)
        for (zid, byN) in raw {
            let total = byN.values.reduce(0, +)
            var shares = [String: Double](minimumCapacity: byN.count)
            var bestN: String? = nil
            var bestP: Double = -1
            for nid in byN.keys.sorted() {
                let p = byN[nid] ?? 0
                shares[nid] = total > 1e-6 ? p / total : 0
                if p > bestP { bestP = p; bestN = nid }
            }
            let domShare = total > 1e-6 ? max(0, bestP / total) : 0
            let activeSides = byN.values.filter { $0 > total * 0.12 }.count
            out[zid] = ZoneStatus(
                zoneId: zid,
                powerByNation: byN,
                shareByNation: shares,
                totalPower: total,
                dominantNationId: bestN,
                dominantShare: domShare,
                contested: activeSides >= 2 && domShare < 0.70
            )
        }
        return out
    }

    // MARK: - 4. Five-Phase Naval Battle Resolver

    public struct BattleSideInput: Sendable {
        public let nationId: String
        public let composition: FleetComposition
        public let navTech: Int
        public let admiralBonusPct: Double
        public let airSuperiorityShare: Double // 0...1
        public let hasRadar: Bool
        public let era: HistoricalEra

        public init(
            nationId: String,
            composition: FleetComposition,
            navTech: Int = 3,
            admiralBonusPct: Double = 0,
            airSuperiorityShare: Double = 0.5,
            hasRadar: Bool = false,
            era: HistoricalEra = .ww2
        ) {
            self.nationId = nationId; self.composition = composition; self.navTech = max(1, navTech)
            self.admiralBonusPct = max(0, min(60, admiralBonusPct))
            self.airSuperiorityShare = max(0, min(1, airSuperiorityShare))
            self.hasRadar = hasRadar; self.era = era
        }
    }

    public struct PhaseLog: Sendable, Equatable {
        public let phase: String
        public let damageToB: Double
        public let damageToA: Double
        public let summary: String
    }

    public struct BattleOutcome: Sendable, Equatable {
        public let winnerNationId: String? // nil = 平局脱战
        public let survivorA: FleetComposition
        public let survivorB: FleetComposition
        public let lostShipsA: Int
        public let lostShipsB: Int
        public let phases: [PhaseLog]
    }

    /// 确定性五阶段海战结算（侦察索敌 → 航母空袭 → 主力炮战 → 鱼雷反潜 → 追击脱战）。
    public static func resolvePhasedBattle(sideA: BattleSideInput, sideB: BattleSideInput) -> BattleOutcome {
        var a = sideA.composition
        var b = sideB.composition
        let startA = a.combatShips, startB = b.combatShips
        var logs = [PhaseLog]()

        let techA = 1.0 + Double(sideA.navTech - 1) * 0.14
        let techB = 1.0 + Double(sideB.navTech - 1) * 0.14
        let admA = 1.0 + sideA.admiralBonusPct * 0.01
        let admB = 1.0 + sideB.admiralBonusPct * 0.01

        // 阶段 1：侦察索敌（驱逐侦察 + 制空侦察 + 雷达）
        let scoutA = Double(a.cruisersDestroyers) * 1.4 + Double(a.carriers) * 4.0 + sideA.airSuperiorityShare * 12.0 + (sideA.hasRadar ? 8.0 : 0.0)
        let scoutB = Double(b.cruisersDestroyers) * 1.4 + Double(b.carriers) * 4.0 + sideB.airSuperiorityShare * 12.0 + (sideB.hasRadar ? 8.0 : 0.0)
        let surpriseA = scoutA > scoutB * 1.2 ? 1.18 : 1.0
        let surpriseB = scoutB > scoutA * 1.2 ? 1.18 : 1.0
        logs.append(PhaseLog(
            phase: "侦察索敌",
            damageToB: 0, damageToA: 0,
            summary: surpriseA > 1 ? "甲舰队率先锁定敌阵，夺得先手" : (surpriseB > 1 ? "乙舰队抢占侦察优势，先发制人" : "双方前哨同时接敌")
        ))

        func applyLosses(_ fleet: inout FleetComposition, rawDamage: Double, preferCapital: Bool, hitSubs: Bool) {
            var rem = max(0, rawDamage)
            if hitSubs && fleet.submarines > 0 && rem >= 4.0 {
                let sunk = min(fleet.submarines, Int((rem / 5.5).rounded(.down)))
                fleet.submarines -= sunk
                rem -= Double(sunk) * 5.5
            }
            if preferCapital {
                if fleet.battleships > 0 && rem >= 14.0 {
                    let sunk = min(fleet.battleships, Int((rem / 16.0).rounded(.down)))
                    fleet.battleships -= sunk; rem -= Double(sunk) * 16.0
                }
                if fleet.carriers > 0 && rem >= 18.0 {
                    let sunk = min(fleet.carriers, Int((rem / 22.0).rounded(.down)))
                    fleet.carriers -= sunk; rem -= Double(sunk) * 22.0
                }
            }
            if fleet.cruisersDestroyers > 0 && rem >= 5.0 {
                let sunk = min(fleet.cruisersDestroyers, Int((rem / 6.5).rounded(.down)))
                fleet.cruisersDestroyers -= sunk; rem -= Double(sunk) * 6.5
            }
            if !preferCapital {
                if fleet.battleships > 0 && rem >= 15.0 {
                    let sunk = min(fleet.battleships, Int((rem / 17.0).rounded(.down)))
                    fleet.battleships -= sunk; rem -= Double(sunk) * 17.0
                }
                if fleet.carriers > 0 && rem >= 19.0 {
                    let sunk = min(fleet.carriers, Int((rem / 23.0).rounded(.down)))
                    fleet.carriers -= sunk; rem -= Double(sunk) * 23.0
                }
            }
        }

        // 阶段 2：航母舰载机先手空袭（仅二战/现代）
        if sideA.era.isModernAirEra || sideB.era.isModernAirEra {
            let airAtkA = Double(a.carriers) * 11.5 * (0.65 + 0.70 * sideA.airSuperiorityShare) * techA * admA * surpriseA
            let airAtkB = Double(b.carriers) * 11.5 * (0.65 + 0.70 * sideB.airSuperiorityShare) * techB * admB * surpriseB
            if airAtkA > 0 || airAtkB > 0 {
                applyLosses(&b, rawDamage: airAtkA, preferCapital: true, hitSubs: false)
                applyLosses(&a, rawDamage: airAtkB, preferCapital: true, hitSubs: false)
                logs.append(PhaseLog(phase: "舰载机空袭", damageToB: airAtkA, damageToA: airAtkB, summary: "舰载机群展开超视距突击"))
            }
        }

        // 阶段 3：主力舰炮战
        let gunA = (Double(a.battleships) * 8.5 + Double(a.cruisersDestroyers) * 2.4) * techA * admA * surpriseA
        let gunB = (Double(b.battleships) * 8.5 + Double(b.cruisersDestroyers) * 2.4) * techB * admB * surpriseB
        applyLosses(&b, rawDamage: gunA, preferCapital: false, hitSubs: false)
        applyLosses(&a, rawDamage: gunB, preferCapital: false, hitSubs: false)
        logs.append(PhaseLog(phase: "主力炮战", damageToB: gunA, damageToA: gunB, summary: "战列巡洋编队齐射交锋"))

        // 阶段 4：潜艇鱼雷与驱逐反潜屏护
        let subMultA = b.screenRatio < 1.0 ? 1.45 : max(0.35, 1.0 - (b.screenRatio - 1.0) * 0.30)
        let subMultB = a.screenRatio < 1.0 ? 1.45 : max(0.35, 1.0 - (a.screenRatio - 1.0) * 0.30)
        let torpA = Double(a.submarines) * 5.2 * subMultA * techA
        let torpB = Double(b.submarines) * 5.2 * subMultB * techB
        let aswA = Double(a.cruisersDestroyers) * 2.1 * techA
        let aswB = Double(b.cruisersDestroyers) * 2.1 * techB
        if torpA > 0 || torpB > 0 {
            applyLosses(&b, rawDamage: torpA, preferCapital: true, hitSubs: false)
            applyLosses(&a, rawDamage: torpB, preferCapital: true, hitSubs: false)
            applyLosses(&b, rawDamage: aswA, preferCapital: false, hitSubs: true)
            applyLosses(&a, rawDamage: aswB, preferCapital: false, hitSubs: true)
            logs.append(PhaseLog(phase: "鱼雷与反潜", damageToB: torpA + aswA, damageToA: torpB + aswB, summary: "水下狼群突袭与驱逐反潜护航"))
        }

        // 阶段 5：追击与脱战
        let pwrA = a.baseSeaControlWeight, pwrB = b.baseSeaControlWeight
        var pursueToB = 0.0, pursueToA = 0.0
        if pwrA > pwrB * 1.45 && b.combatShips > 0 {
            pursueToB = Double(a.cruisersDestroyers) * 1.8 * techA
            applyLosses(&b, rawDamage: pursueToB, preferCapital: false, hitSubs: false)
        } else if pwrB > pwrA * 1.45 && a.combatShips > 0 {
            pursueToA = Double(b.cruisersDestroyers) * 1.8 * techB
            applyLosses(&a, rawDamage: pursueToA, preferCapital: false, hitSubs: false)
        }
        logs.append(PhaseLog(phase: "追击脱战", damageToB: pursueToB, damageToA: pursueToA, summary: "残余舰队拉烟规避脱离接触"))

        let lostA = max(0, startA - a.combatShips)
        let lostB = max(0, startB - b.combatShips)
        let winner: String?
        if b.combatShips == 0 && a.combatShips > 0 { winner = sideA.nationId }
        else if a.combatShips == 0 && b.combatShips > 0 { winner = sideB.nationId }
        else if pwrA > pwrB * 1.12 { winner = sideA.nationId }
        else if pwrB > pwrA * 1.12 { winner = sideB.nationId }
        else { winner = nil }

        return BattleOutcome(
            winnerNationId: winner,
            survivorA: a,
            survivorB: b,
            lostShipsA: lostA,
            lostShipsB: lostB,
            phases: logs
        )
    }

    // MARK: - 5. Four-Step Realistic Amphibious Operation Loop

    public enum AmphibiousPhase: String, Codable, CaseIterable, Sendable {
        case navalStaging            = "naval_staging"
        case embarking               = "embarking"
        case crossingAndBombardment  = "crossing_and_bombardment"
        case beachheadAssault        = "beachhead_assault"
        case completed               = "completed"
        case aborted                 = "aborted"

        public var label: String {
            switch self {
            case .navalStaging:           return "海军集结夺制海"
            case .embarking:              return "出发港装载登船"
            case .crossingAndBombardment: return "护航航渡与岸轰"
            case .beachheadAssault:       return "抢滩建立滩头阵地"
            case .completed:              return "登陆成功建立补给"
            case .aborted:                return "制海丧失行动中止"
            }
        }
    }

    public struct AmphibiousOperation: Codable, Sendable, Equatable, Identifiable {
        public let id: String
        public let attackerNationId: String
        public let defenderNationId: String
        public let embarkPortProvinceId: String
        public let targetProvinceId: String
        public let seaZoneId: String
        public let armyIds: [String]
        public var escortFleetIds: [String]
        public var phase: AmphibiousPhase
        public var requiredSeaControl: Double
        public var progress: Double          // 0...1 within current phase
        public var waitingDays: Int
        public var bombardmentBonus: Double  // 0...0.35 reduction to defender fort during landing
        public var transportTroopsLost: Int
        public var beachheadSupplyDays: Int

        public init(
            id: String,
            attackerNationId: String,
            defenderNationId: String,
            embarkPortProvinceId: String,
            targetProvinceId: String,
            seaZoneId: String,
            armyIds: [String],
            escortFleetIds: [String],
            requiredSeaControl: Double = 0.55
        ) {
            self.id = id
            self.attackerNationId = attackerNationId
            self.defenderNationId = defenderNationId
            self.embarkPortProvinceId = embarkPortProvinceId
            self.targetProvinceId = targetProvinceId
            self.seaZoneId = seaZoneId
            self.armyIds = armyIds
            self.escortFleetIds = escortFleetIds
            self.phase = .navalStaging
            self.requiredSeaControl = max(0.35, min(0.85, requiredSeaControl))
            self.progress = 0
            self.waitingDays = 0
            self.bombardmentBonus = 0
            self.transportTroopsLost = 0
            self.beachheadSupplyDays = 10
        }
    }

    public struct AmphibiousStepOutput: Sendable, Equatable {
        public let phase: AmphibiousPhase
        public let seaAttritionRatio: Double // 0...0.45 航渡期间遭敌舰截杀比例
        public let fortSuppression: Double   // 0...0.35 护航舰炮岸轰削弱守军城防
        public let seaSupplyIntact: Bool
    }

    /// 推进一次四步两栖登陆行动（单日确定性转移）：
    /// - 无护航舰队或出发港遭封锁/沦陷 → 绝不瞬移空降，直接阻滞或中止；
    /// - 强行在低制海权下航渡 → 真实触发运兵船遭截杀战损！
    public static func stepAmphibious(
        _ op: inout AmphibiousOperation,
        attackerSeaControl: Double,
        activeEscortCapitalShips: Int,
        embarkPortFriendlyAndOpen: Bool,
        targetCaptured: Bool,
        maxStagingWaitDays: Int = 60
    ) -> AmphibiousStepOutput {
        let ctrl = max(0, min(1, attackerSeaControl))
        if targetCaptured && op.phase != .aborted {
            op.phase = .completed
            op.progress = 1.0
            let intact = ctrl >= 0.35 && embarkPortFriendlyAndOpen
            if intact { op.beachheadSupplyDays = min(14, op.beachheadSupplyDays + 2) }
            else { op.beachheadSupplyDays = max(0, op.beachheadSupplyDays - 1) }
            return AmphibiousStepOutput(phase: .completed, seaAttritionRatio: 0, fortSuppression: 0, seaSupplyIntact: intact)
        }

        switch op.phase {
        case .navalStaging:
            op.waitingDays += 1
            guard embarkPortFriendlyAndOpen else {
                if op.waitingDays >= 14 { op.phase = .aborted }
                return AmphibiousStepOutput(phase: op.phase, seaAttritionRatio: 0, fortSuppression: 0, seaSupplyIntact: false)
            }
            if op.escortFleetIds.isEmpty || ctrl <= 0.05 {
                if op.waitingDays >= 10 { op.phase = .aborted }
                return AmphibiousStepOutput(phase: op.phase, seaAttritionRatio: 0, fortSuppression: 0, seaSupplyIntact: false)
            }
            if ctrl >= op.requiredSeaControl {
                op.phase = .embarking
                op.progress = 0
            } else if op.waitingDays >= maxStagingWaitDays {
                op.phase = .aborted
            }
            return AmphibiousStepOutput(phase: op.phase, seaAttritionRatio: 0, fortSuppression: 0, seaSupplyIntact: ctrl >= 0.35)

        case .embarking:
            guard embarkPortFriendlyAndOpen && !op.escortFleetIds.isEmpty else {
                op.phase = .navalStaging
                op.progress = 0
                return AmphibiousStepOutput(phase: .navalStaging, seaAttritionRatio: 0, fortSuppression: 0, seaSupplyIntact: false)
            }
            op.progress = min(1.0, op.progress + 0.25) // 4 天完成登船装载
            if op.progress >= 1.0 {
                op.phase = .crossingAndBombardment
                op.progress = 0
            }
            return AmphibiousStepOutput(phase: op.phase, seaAttritionRatio: 0, fortSuppression: 0, seaSupplyIntact: true)

        case .crossingAndBombardment:
            // 若航渡中途丧失制海权，运兵船队遭受真实海空截杀！
            let deficit = max(0, op.requiredSeaControl - ctrl)
            let attrition = deficit > 0.05 ? min(0.42, deficit * (op.escortFleetIds.isEmpty ? 0.85 : 0.48)) : 0.0
            let bombard = min(0.35, Double(max(0, activeEscortCapitalShips)) * 0.045)
            op.bombardmentBonus = bombard
            op.progress = min(1.0, op.progress + 0.34) // 3 天航渡+岸轰
            if ctrl < 0.10 && op.escortFleetIds.isEmpty {
                op.phase = .aborted
                return AmphibiousStepOutput(phase: .aborted, seaAttritionRatio: attrition, fortSuppression: 0, seaSupplyIntact: false)
            }
            if op.progress >= 1.0 {
                op.phase = .beachheadAssault
                op.progress = 0
                op.beachheadSupplyDays = 10
            }
            return AmphibiousStepOutput(phase: op.phase, seaAttritionRatio: attrition, fortSuppression: bombard, seaSupplyIntact: ctrl >= 0.35)

        case .beachheadAssault:
            let intact = ctrl >= 0.35 && embarkPortFriendlyAndOpen
            if intact {
                op.beachheadSupplyDays = min(12, op.beachheadSupplyDays + 1)
            } else {
                op.beachheadSupplyDays = max(0, op.beachheadSupplyDays - 1)
            }
            let bombard = intact ? min(0.35, Double(max(0, activeEscortCapitalShips)) * 0.045) : 0.0
            op.bombardmentBonus = bombard
            return AmphibiousStepOutput(phase: .beachheadAssault, seaAttritionRatio: 0, fortSuppression: bombard, seaSupplyIntact: intact)

        case .completed, .aborted:
            return AmphibiousStepOutput(phase: op.phase, seaAttritionRatio: 0, fortSuppression: 0, seaSupplyIntact: op.phase == .completed && ctrl >= 0.35)
        }
    }

    // MARK: - 6. v38.5.6 App 模式战略海区制海权与特遣舰队返坞接线桥（100% 确定性，零影响 Golden Tests）

    /// 将坐标 `(x, y)`（模拟归一化尺度）映射至规范战略海区 ID。
    public static func resolveZoneId(_ r: JS, simX: Double, simY: Double) -> String {
        let scale = max(0.001, r.scale.optionalNumber ?? (1000.0 / 1600.0))
        let worldW = max(200.0, r.world.width.optionalNumber ?? (1000.0 / scale))
        let worldH = max(120.0, r.world.height.optionalNumber ?? (worldW * 9.0 / 16.0))
        if !r.regimes.historicalScenarioId.isNull,
           let scId = r.regimes.historicalScenarioId.optionalString,
           let sc = HistoricalScenarios.scenario(id: scId),
           sc.region != .custom {
            let geo = HistoricalBasemaps.unproject(
                x: simX / scale,
                y: simY / scale,
                region: sc.region,
                width: worldW,
                height: worldH
            )
            return zoneId(forLon: geo.lon, lat: geo.lat)
        }
        let simW = max(1.0, worldW * scale)
        let simH = max(1.0, worldH * scale)
        let lon = max(-180.0, min(180.0, (simX / simW) * 360.0 - 180.0))
        let lat = max(-60.0, min(60.0, 60.0 - (simY / simH) * 120.0))
        return zoneId(forLon: lon, lat: lat)
    }

    /// 每日海区制海权汇总与受损舰队返坞状态机同步（每 2 日运行一次，含岸基航空兵近海支援）。
    public static func dailyBridgeTick(_ r: JS, soa: WorldSoA) {
        guard UnitKinds.enabled, !r.regimes.isNull, r.regimes.enabled.isTruthy else { return }
        let day = r.world.day.asInt
        guard day == 1 || day % 2 == 0 || r.regimes.seaZones.isNull else { return }
        guard let bridge = Armies.bridge, !r.navy.isNull, !r.navy.fleets.isNull else { return }

        let era = HistoricalEra.current(r)
        let g = bridge.graph
        let seaPorts = Naval.sea?.ports ?? []
        var taskForces = [TaskForceInput]()

        for fl in r.navy.fleets.asArray where fl.status.asString != "lost" && fl.ships.asInt > 0 {
            let fid = fl.id.asString
            let rec = r.fleetPositions.records[fid]
            guard !rec.isNull else { continue }
            let loc = g.location(bridge.travel(rec))
            let pt = loc.point
            let nid = fl.nationId.asString
            let meta = MaritimeWarfare.fleetMeta(r, fleet: fl)
            let comp = FleetComposition.from(meta: meta, era: era)
            let maxHull = max(100.0, Double(fl.ships.asInt) * 100.0)
            let curHull = r.maritime.hulls[fid].optionalNumber ?? maxHull
            let hullRatio = max(0.0, min(1.0, curHull / maxHull))
            let crewMaxFood = max(100.0, Double(max(1, fl.crew.asInt)) * 30.0)
            let foodRatio = max(0.0, min(1.0, (fl.food.optionalNumber ?? crewMaxFood) / crewMaxFood))

            var atFriendlyPort = false
            let mapScale = r.scale.optionalNumber ?? 1.0
            let harborMap = Naval.harborCells(r)
            for port in seaPorts {
                let nearPort: Bool
                if let sea = Naval.sea {
                    nearPort = PortSlotSystem.isWithinBerthTolerance(
                        point: pt,
                        cell: loc.cell,
                        port: port,
                        scale: mapScale,
                        harborCells: harborMap[port.id],
                        bridge: bridge,
                        sea: sea
                    )
                } else {
                    let dx = pt.x - port.center.x, dy = pt.y - port.center.y
                    nearPort = abs(dx) <= 24 && abs(dy) <= 24 && dx * dx + dy * dy <= 576
                }
                if nearPort {
                    if let pc = r.portControl.isNull ? nil : r.portControl.ports[port.provinceId],
                       !pc.isNull, pc.landOwnerId.optionalString == nid,
                       !MaritimeWarfare.isPortBlockaded(r, provinceId: port.provinceId, landOwner: nid) {
                        atFriendlyPort = true
                        break
                    }
                }
            }

            let curState: TaskForceState
            switch meta.mission {
            case .patrol:   curState = .patrol
            case .escort:   curState = .escortingConvoy
            case .blockade: curState = .blockadePort
            case .raid:     curState = .convoyRaiding
            case .refit:    curState = atFriendlyPort ? .repairing : .returningToDock
            }
            let desiredActive: TaskForceState = (curState == .repairing || curState == .returningToDock) ? .patrol : curState
            let nextState = stepTaskForceState(
                current: curState,
                desiredActive: desiredActive,
                hullRatio: hullRatio,
                foodRatio: foodRatio,
                atFriendlyPort: atFriendlyPort
            )
            // v39.1.9：遵循 Naval 状态锁，不再每日常态覆写正在执行护航/封锁/突袭任务的舰队 mission；
            // 检查真实登船陆军（province == nil）替代空置旧表 r.transports.cargo。
            let playerLocked = !r.regimes.fleetMeta.isNull && r.regimes.fleetMeta[fid].playerMission.isTruthy
            let nowTick = r.clock.tick.asNumber
            let stateLocked = !r.navalAutonomy.isNull && (r.navalAutonomy.fleets[fid].stateLockUntilTick.optionalNumber ?? 0) > nowTick
            if !playerLocked, !r.regimes.fleetMeta.isNull, !r.regimes.fleetMeta[fid].isNull {
                let retreatFloor = AIProfile.retreatThresholdQuick(r, nationId: nid)
                if (hullRatio < retreatFloor || foodRatio < 0.22) && meta.mission != .refit {
                    r.regimes.fleetMeta[fid].mission = JS("refit")
                } else if meta.mission == .refit && hullRatio >= 0.85 && foodRatio >= 0.45 {
                    r.regimes.fleetMeta[fid].mission = JS("patrol")
                } else if !stateLocked && meta.mission != .refit {
                    let hasEmbarkedArmy = r.world.armies.asArray.contains { a in
                        guard a.nationId.optionalString == nid, a.troops.asNumber > 0, a.status.asString != "destroyed" else { return false }
                        let rec = r.armyPositions.records[a.id.asString]
                        guard !rec.isNull else { return false }
                        let aLoc = g.location(bridge.travel(rec))
                        return g.provinces.indices.contains(aLoc.cell) && g.provinces[aLoc.cell] < 0
                    }
                    let atWarNow = soa.nationIndex[nid].map { soa.hasAnyWar[$0] != 0 } ?? false
                    if hasEmbarkedArmy && meta.mission == .patrol {
                        r.regimes.fleetMeta[fid].mission = JS("escort")
                    } else if atWarNow && meta.mission == .patrol && meta.light >= max(2, meta.heavy + 1) && !r.regimes.caravans.isNull && r.regimes.caravans.length > 0 {
                        r.regimes.fleetMeta[fid].mission = JS("raid")
                    }
                }
            }

            let zid = resolveZoneId(r, simX: pt.x, simY: pt.y)
            let navTech = WorldDepth.techLevel(r, nation: nid, branch: .naval)
            taskForces.append(TaskForceInput(
                fleetId: fid,
                nationId: nid,
                zoneId: zid,
                state: nextState,
                composition: comp,
                hullRatio: hullRatio,
                foodRatio: foodRatio,
                admiralBonusPct: Double(meta.admiralBonus),
                navTech: navTech,
                atFriendlyPort: atFriendlyPort
            ))
        }

        // 近现代航空时代：将岸基战略机场的海空侦察/制空投影折入所在海域制海权
        var airSupport = [String: [String: Double]]()
        if AirForceKernel.isAirWarfareEnabled(era: era), !r.regimes.airBases.isNull, r.regimes.airBases.objectCount > 0 {
            var provCenter = [String: (Double, Double)]()
            for p in r.world.provinces.asArray {
                provCenter[p.fieldString("id")] = (p.center.x.asNumber, p.center.y.asNumber)
            }
            for pid in r.regimes.airBases.objectKeys.sorted() {
                guard let ctr = provCenter[pid] else { continue }
                let b = r.regimes.airBases[pid]
                guard let nid = b.nationId.optionalString, !nid.isEmpty else { continue }
                let ac = b.aircraft.optionalNumber ?? 0
                let sup = b.superiority.optionalNumber ?? 0.5
                guard ac > 0 else { continue }
                let zid = resolveZoneId(r, simX: ctr.0, simY: ctr.1)
                airSupport[zid, default: [:]][nid, default: 0] += ac * 0.20 * max(0.25, sup)
            }
        }

        let evaluated = evaluateZones(taskForces: taskForces, airSupportByZoneNation: airSupport)
        let zonesObj = JS.object()
        for zid in evaluated.keys.sorted() {
            guard let z = evaluated[zid] else { continue }
            let entry = JS.object()
            entry.name = JS(zoneName(for: zid))
            entry.dominantNation = z.dominantNationId.map(JS.init) ?? .null
            entry.dominantShare = JS((z.dominantShare * 1000.0).rounded() / 1000.0)
            entry.contested = JS(z.contested)
            entry.totalPower = JS((z.totalPower * 10.0).rounded() / 10.0)
            let sh = JS.object()
            for nid in z.shareByNation.keys.sorted() {
                sh[nid] = JS(((z.shareByNation[nid] ?? 0) * 1000.0).rounded() / 1000.0)
            }
            entry.shares = sh
            zonesObj[zid] = entry
        }
        r.regimes.seaZones = zonesObj
    }

    /// 查询某国在指定战略海区的实时制海权占比（0...1）。
    public static func nationSeaControl(_ r: JS, zoneId: String, nationId: String) -> Double {
        guard !r.regimes.isNull, !r.regimes.seaZones.isNull else { return 0.5 }
        let z = r.regimes.seaZones[zoneId]
        guard !z.isNull, !z.shares.isNull else { return 0.5 }
        return max(0.0, min(1.0, z.shares[nationId].optionalNumber ?? 0.0))
    }
}
