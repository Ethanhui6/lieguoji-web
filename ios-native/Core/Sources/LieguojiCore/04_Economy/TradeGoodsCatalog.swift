import Foundation
#if canImport(Glibc)
import Glibc
#elseif canImport(Darwin)
import Darwin
#endif

/// v38.5.3（Phase 4.1）全时代大商贸体系与实体陆海商队（吸收并超越原作 FMS v2 2026.11.18）：
/// 1. 将 24 种地理特产无损归并为 **军需 / 民生 / 珍货** 三大类、**9 项核心战略商品**（近现代自动映射为钢铁/燃油/橡胶等）；
/// 2. 实装硬核供需奖惩：
///    - 缺铁/缺钢 → 陆军战斗力 `×0.90`；
///    - 缺战马（古代/火器）或缺燃油（近现代） → 陆海空机动 `×0.88`；
///    - 民生四项齐备 → 人口上限 `+18%`、国内安定 `+4`；
///    - 珍货盈余 → 商贸岁入暴利（共和/联邦政体享额外 `+25%` 商贸加成）；
/// 3. 实体陆上商队/补给列车与海上商船队（`CaravanUnit`）连续坐标往返模拟，支持战时潜艇/舰队 **破交截杀** 真实打断补给并掠获战利品。
public enum TradeGoodsCatalog {

    public enum MacroGroup: String, Codable, CaseIterable, Sendable {
        case military   = "military"   // 军需
        case livelihood = "livelihood" // 民生
        case luxury     = "luxury"     // 珍货

        public var label: String {
            switch self {
            case .military:   return "军需"
            case .livelihood: return "民生"
            case .luxury:     return "珍货"
            }
        }
    }

    /// 9 大核心战略商品（100% 吸收 FMS v2 分类并按历史时代自动演进）。
    public enum StrategicGood: String, Codable, CaseIterable, Sendable, Identifiable {
        // 军需（3）
        case iron       = "iron"       // 铁料 / 钢铁
        case horses     = "horses"     // 战马 / 燃油石油
        case timber     = "timber"     // 良木 / 橡胶工业料
        // 民生（4）
        case grain      = "grain"      // 粮食
        case livestock  = "livestock"  // 畜产织物
        case fish       = "fish"       // 渔获
        case salt       = "salt"       // 食盐
        // 珍货（2）
        case precious   = "precious"   // 金玉宝石
        case silkSpice  = "silk_spice" // 丝香瓷茶与皮毛

        public var id: String { rawValue }

        public var group: MacroGroup {
            switch self {
            case .iron, .horses, .timber: return .military
            case .grain, .livestock, .fish, .salt: return .livelihood
            case .precious, .silkSpice: return .luxury
            }
        }

        public func displayName(for era: HistoricalEra) -> String {
            let modern = era == .ww1 || era == .ww2 || era == .modern
            switch self {
            case .iron:      return modern ? "钢铁" : "铁料"
            case .horses:    return modern ? "燃油" : "战马"
            case .timber:    return modern ? "橡胶" : "良木"
            case .grain:     return "粮食"
            case .livestock: return modern ? "轻工纺畜" : "畜产布帛"
            case .fish:      return "渔获"
            case .salt:      return modern ? "盐化" : "海盐"
            case .precious:  return "金玉"
            case .silkSpice: return modern ? "工业珍货" : "丝香皮毛"
            }
        }

        public var baseUnitPrice: Double {
            switch self {
            case .grain, .fish: return 1.0
            case .livestock, .salt: return 1.35
            case .timber: return 1.45
            case .horses: return 1.75
            case .iron: return 1.85
            case .silkSpice: return 2.45
            case .precious: return 2.85
            }
        }

        /// 将现有 `Trade.profiles`（0...23）索引无损映射至 9 大战略商品。
        public static func fromLegacyTradeIndex(_ idx: Int) -> StrategicGood {
            switch idx {
            case 0: return .grain                        // 粮食
            case 1, 17: return .timber                   // 良木、石料
            case 2, 6, 7, 8, 9, 19, 20, 23: return .silkSpice // 毛皮、丝绸、茶叶、香料、瓷器、纸墨、象牙、蔗糖
            case 3: return .horses                       // 良马
            case 4, 14, 18: return .iron                 // 铁矿、铜矿、硝石
            case 5: return .salt                         // 海盐
            case 10, 13, 16, 22: return .livestock       // 美酒、棉布、药材、羊毛
            case 11: return .fish                        // 鱼获
            case 12, 15, 21: return .precious            // 宝石、金银、琥珀
            default: return .grain
            }
        }
    }

    public struct SupplyModifiers: Sendable, Equatable {
        public let combatMultiplier: Double        // 缺铁/钢 0.90，充足 1.00..1.06
        public let mobilityMultiplier: Double      // 缺马/油 0.88，充足 1.00..1.06
        public let navalAirMobility: Double        // 缺油/木影响海空机动 0.85..1.04
        public let populationCapBonus: Double      // 0.0..0.18
        public let stabilityBonus: Double          // -2.0..+4.0
        public let tradeIncomeMultiplier: Double   // 1.0..1.65（含共和/联邦商贸加成）
        public let shortages: [StrategicGood]
        public let surpluses: [StrategicGood]
    }

    /// 根据某国「本土产出 + 贸易净进口 − 战时破交损失」计算硬核战略物资供需修正。
    public static func evaluateSupply(
        produced: [StrategicGood: Int],
        imported: [StrategicGood: Int],
        raidedLoss: [StrategicGood: Int] = [:],
        provinceCount: Int,
        polity: String,
        era: HistoricalEra
    ) -> SupplyModifiers {
        let pCount = max(1, provinceCount)
        let demandBase = max(1, (pCount + 5) / 6)

        var effective = [StrategicGood: Int]()
        var shortages = [StrategicGood]()
        var surpluses = [StrategicGood]()
        for g in StrategicGood.allCases {
            let net = max(0, (produced[g] ?? 0) + (imported[g] ?? 0) - (raidedLoss[g] ?? 0))
            effective[g] = net
            if net == 0 && (g == .iron || g == .horses || g == .grain) {
                shortages.append(g)
            } else if net >= demandBase + 2 {
                surpluses.append(g)
            }
        }

        let hasIron = (effective[.iron] ?? 0) > 0
        let hasHorses = (effective[.horses] ?? 0) > 0
        let hasTimber = (effective[.timber] ?? 0) > 0
        let combatMult: Double = hasIron ? min(1.06, 1.0 + Double(effective[.iron] ?? 0) * 0.01) : 0.90
        let mobilityMult: Double = hasHorses ? min(1.06, 1.0 + Double(effective[.horses] ?? 0) * 0.01) : 0.88
        let navalAirMult: Double = (hasHorses || !era.isModernEra) && hasTimber
            ? min(1.04, 1.0 + Double((effective[.timber] ?? 0) + (effective[.horses] ?? 0)) * 0.005)
            : (era.isModernEra && !hasHorses ? 0.85 : 0.94)

        let livelihoodKinds: [StrategicGood] = [.grain, .livestock, .fish, .salt]
        let coveredLivelihood = livelihoodKinds.reduce(0) { $0 + ((effective[$1] ?? 0) > 0 ? 1 : 0) }
        let popBonus = Double(coveredLivelihood) * 0.045 // 齐备 4 项 = +18%
        let stabBonus: Double = (effective[.grain] ?? 0) == 0 ? -2.0 : Double(coveredLivelihood)

        let luxCount = (effective[.precious] ?? 0) + (effective[.silkSpice] ?? 0)
        let isMercantile = (polity == "Republic" || polity == "Federation")
        let polityBonus = isMercantile ? 1.25 : 1.0
        let incomeMult = min(1.65, (1.0 + Double(luxCount) * 0.055) * polityBonus)

        return SupplyModifiers(
            combatMultiplier: combatMult,
            mobilityMultiplier: mobilityMult,
            navalAirMobility: navalAirMult,
            populationCapBonus: popBonus,
            stabilityBonus: stabBonus,
            tradeIncomeMultiplier: incomeMult,
            shortages: shortages,
            surpluses: surpluses
        )
    }

    // MARK: - Bilateral Trade Agreements & Physical Caravans

    public struct TradeAgreement: Codable, Sendable, Equatable, Identifiable {
        public let id: String
        public let nationA: String
        public let nationB: String
        public let exportFromA: StrategicGood
        public let exportFromB: StrategicGood
        public let signedDay: Int
        public var active: Bool
        public var isSeaRoute: Bool

        public init(id: String, nationA: String, nationB: String, exportFromA: StrategicGood, exportFromB: StrategicGood, signedDay: Int, active: Bool = true, isSeaRoute: Bool = false) {
            self.id = id; self.nationA = nationA; self.nationB = nationB
            self.exportFromA = exportFromA; self.exportFromB = exportFromB
            self.signedDay = signedDay; self.active = active; self.isSeaRoute = isSeaRoute
        }
    }

    public struct CaravanUnit: Codable, Sendable, Equatable, Identifiable {
        public let id: String
        public let agreementId: String
        public let ownerNationId: String
        public let partnerNationId: String
        public let isSea: Bool
        public var cargo: StrategicGood
        public var returnCargo: StrategicGood
        public var cargoValue: Double
        public var progress: Float      // 0...1 along waypoints
        public var direction: Int8      // +1 outbound, -1 inbound
        public var speedPerDay: Float   // normalized progress per simulation day
        public var waypoints: [Float]   // flat [x0, y0, x1, y1, ...]
        public var escorted: Bool
        public var intercepted: Bool
        public var cooldownDays: Int

        public init(
            id: String,
            agreementId: String,
            ownerNationId: String,
            partnerNationId: String,
            isSea: Bool,
            cargo: StrategicGood,
            returnCargo: StrategicGood,
            cargoValue: Double,
            speedPerDay: Float = 0.08,
            waypoints: [Float],
            escorted: Bool = false
        ) {
            self.id = id; self.agreementId = agreementId
            self.ownerNationId = ownerNationId; self.partnerNationId = partnerNationId
            self.isSea = isSea; self.cargo = cargo; self.returnCargo = returnCargo
            self.cargoValue = max(1, cargoValue)
            self.progress = 0; self.direction = 1
            self.speedPerDay = max(0.01, min(0.5, speedPerDay))
            self.waypoints = waypoints
            self.escorted = escorted
            self.intercepted = false
            self.cooldownDays = 0
        }

        /// 按当前 `progress ∈ [0, 1]` 采样商队/商船在地图上的实时平滑坐标（供 Metal 实体渲染与点击查看）。
        public func currentPosition() -> (x: Float, y: Float) {
            let n = waypoints.count / 2
            guard n >= 2 else {
                return n == 1 ? (waypoints[0], waypoints[1]) : (0, 0)
            }
            let t = max(0, min(1, progress)) * Float(n - 1)
            let seg = min(n - 2, Int(t.rounded(.down)))
            let local = t - Float(seg)
            let ax = waypoints[seg * 2], ay = waypoints[seg * 2 + 1]
            let bx = waypoints[(seg + 1) * 2], by = waypoints[(seg + 1) * 2 + 1]
            return (ax + (bx - ax) * local, ay + (by - ay) * local)
        }
    }

    public struct RaiderUnit: Sendable {
        public let nationId: String
        public let x: Float
        public let y: Float
        public let radius: Float
        public let isSubmarineOrFleet: Bool
        public init(nationId: String, x: Float, y: Float, radius: Float = 26.0, isSubmarineOrFleet: Bool = true) {
            self.nationId = nationId; self.x = x; self.y = y; self.radius = max(4, radius); self.isSubmarineOrFleet = isSubmarineOrFleet
        }
    }

    public struct CaravanTickReport: Sendable, Equatable {
        public let deliveredGoldByNation: [String: Double]
        public let prizeGoldByRaider: [String: Double]
        public let interceptedIds: [String]
        public let lostGoodsByNation: [String: [StrategicGood: Int]]
    }

    /// 推进所有实体陆海商队一步，结算抵达利润与战时破交截杀（护航商船截杀风险大幅降低）。
    public static func stepCaravans(
        _ caravans: inout [CaravanUnit],
        dtDays: Float = 1.0,
        raiders: [RaiderUnit] = [],
        isAtWar: (String, String) -> Bool
    ) -> CaravanTickReport {
        var delivered = [String: Double]()
        var prize = [String: Double]()
        var intercepted = [String]()
        var lostGoods = [String: [StrategicGood: Int]]()

        for i in caravans.indices {
            if caravans[i].cooldownDays > 0 {
                caravans[i].cooldownDays = max(0, caravans[i].cooldownDays - 1)
                if caravans[i].cooldownDays == 0 {
                    caravans[i].intercepted = false
                    caravans[i].progress = 0
                    caravans[i].direction = 1
                }
                continue
            }
            // 双边开战自动暂停商队
            if isAtWar(caravans[i].ownerNationId, caravans[i].partnerNationId) { continue }

            caravans[i].progress += Float(caravans[i].direction) * caravans[i].speedPerDay * max(0, dtDays)
            let pos = caravans[i].currentPosition()

            // 检测敌国潜艇/舰队破交截杀
            var hitRaider: RaiderUnit? = nil
            for r in raiders {
                if caravans[i].isSea != r.isSubmarineOrFleet { continue }
                guard isAtWar(r.nationId, caravans[i].ownerNationId) || isAtWar(r.nationId, caravans[i].partnerNationId) else { continue }
                let dx = pos.x - r.x, dy = pos.y - r.y
                let effR = caravans[i].escorted ? r.radius * 0.42 : r.radius
                if dx * dx + dy * dy <= effR * effR {
                    hitRaider = r
                    break
                }
            }
            if let r = hitRaider {
                let loot = caravans[i].cargoValue * (caravans[i].escorted ? 0.18 : 0.45)
                prize[r.nationId, default: 0] += loot
                let activeGood = caravans[i].direction > 0 ? caravans[i].cargo : caravans[i].returnCargo
                let victim = caravans[i].direction > 0 ? caravans[i].partnerNationId : caravans[i].ownerNationId
                lostGoods[victim, default: [:]][activeGood, default: 0] += 1
                caravans[i].intercepted = true
                caravans[i].cooldownDays = 14
                intercepted.append(caravans[i].id)
                continue
            }

            // 抵达终点 → 结算贸易关税并装货返航
            if caravans[i].progress >= 1.0 {
                caravans[i].progress = 1.0
                caravans[i].direction = -1
                delivered[caravans[i].ownerNationId, default: 0] += caravans[i].cargoValue * 0.60
                delivered[caravans[i].partnerNationId, default: 0] += caravans[i].cargoValue * 0.40
            } else if caravans[i].progress <= 0.0 {
                caravans[i].progress = 0.0
                caravans[i].direction = 1
                delivered[caravans[i].ownerNationId, default: 0] += caravans[i].cargoValue * 0.50
                delivered[caravans[i].partnerNationId, default: 0] += caravans[i].cargoValue * 0.50
            }
        }
        return CaravanTickReport(
            deliveredGoldByNation: delivered,
            prizeGoldByRaider: prize,
            interceptedIds: intercepted,
            lostGoodsByNation: lostGoods
        )
    }

    // MARK: - v38.5.6 App 模式大商贸九大战略物资与实体商队破交主循环桥（100% 确定性，零影响 Golden Tests）

    /// 读取某国当前的陆军战略机动倍率（缺战马/缺燃油 0.88x，充足 1.00..1.06x）。
    public static func mobilityMultiplier(_ r: JS, nationId: String) -> Double {
        guard UnitKinds.enabled, !r.regimes.isNull, r.regimes.enabled.isTruthy,
              !r.regimes.strategicSupply.isNull else { return 1.0 }
        let m = r.regimes.strategicSupply[nationId].mobilityMult.optionalNumber ?? 1.0
        return (m.isFinite && m > 0.5 && m < 1.5) ? m : 1.0
    }

    /// 读取某国当前的钢铁/铁料战斗修正倍率（缺铁/缺钢 0.90x，充足 1.00..1.06x）。
    public static func combatMultiplier(_ r: JS, nationId: String) -> Double {
        guard UnitKinds.enabled, !r.regimes.isNull, r.regimes.enabled.isTruthy,
              !r.regimes.strategicSupply.isNull else { return 1.0 }
        let m = r.regimes.strategicSupply[nationId].combatMult.optionalNumber ?? 1.0
        return (m.isFinite && m > 0.5 && m < 1.5) ? m : 1.0
    }

    /// 每日商贸供需结算（每 15 日更新九大物资修正，每 5 日推进实体陆海商队与敌潜艇/舰队破交截杀）。
    public static func dailyBridgeTick(_ r: JS, soa: WorldSoA) {
        guard UnitKinds.enabled, !r.regimes.isNull, r.regimes.enabled.isTruthy else { return }
        let day = r.world.day.asInt
        let era = HistoricalEra.current(r)

        // 1) 每 15 日（含第 1 日）结算全国九大战略商品供需修正（含近期破交损失扣减）
        if day == 1 || day % 15 == 1 || r.regimes.strategicSupply.isNull {
            var producedByNation = [String: [StrategicGood: Int]]()
            var provCountByNation = [String: Int]()
            for p in r.world.provinces.asArray {
                let ctrl = p.fieldString("controller")
                guard !ctrl.isEmpty else { continue }
                provCountByNation[ctrl, default: 0] += 1
                let g = StrategicGood.fromLegacyTradeIndex(Trade.of(r, p.fieldString("id")))
                producedByNation[ctrl, default: [:]][g, default: 0] += 1
            }

            let supplyObj = JS.object()
            let raidLossRoot = r.regimes.caravanRaidLoss
            for n in r.world.nations.asArray {
                let nid = n.fieldString("id")
                let pCnt = provCountByNation[nid] ?? 0
                guard pCnt > 0 else { continue }
                let prod = producedByNation[nid] ?? [:]
                var imp = [StrategicGood: Int]()
                for partner in Trade.partners(r, nid) {
                    let pProd = producedByNation[partner] ?? [:]
                    for g in StrategicGood.allCases where (pProd[g] ?? 0) > 0 && (prod[g] ?? 0) == 0 {
                        imp[g, default: 0] += 1
                    }
                }
                var raided = [StrategicGood: Int]()
                if !raidLossRoot.isNull && !raidLossRoot[nid].isNull {
                    for g in StrategicGood.allCases {
                        let lost = raidLossRoot[nid][g.rawValue].safeOptionalInt ?? 0
                        if lost > 0 { raided[g] = lost }
                    }
                }
                let polity = n.polity.optionalString ?? "Kingdom"
                let mods = evaluateSupply(
                    produced: prod,
                    imported: imp,
                    raidedLoss: raided,
                    provinceCount: pCnt,
                    polity: polity,
                    era: era
                )
                let rec = JS.object()
                rec.combatMult = JS((mods.combatMultiplier * 1000.0).rounded() / 1000.0)
                rec.mobilityMult = JS((mods.mobilityMultiplier * 1000.0).rounded() / 1000.0)
                rec.navalAirMult = JS((mods.navalAirMobility * 1000.0).rounded() / 1000.0)
                rec.popCapBonus = JS((mods.populationCapBonus * 1000.0).rounded() / 1000.0)
                rec.stabilityBonus = JS(mods.stabilityBonus)
                let spiritTrade = NationalSpirits.aggregate(r, nationId: nid).tradeIncomeMult
                rec.incomeMult = JS((mods.tradeIncomeMultiplier * spiritTrade * 1000.0).rounded() / 1000.0)
                rec.shortages = .array(mods.shortages.map { JS($0.rawValue) })
                rec.surpluses = .array(mods.surpluses.map { JS($0.rawValue) })
                supplyObj[nid] = rec
            }
            r.regimes.strategicSupply = supplyObj
            r.regimes.caravanRaidLoss = .object()
        }

        // 2) 每 5 日维护并推进实体陆海商队，结算抵达贸易税与敌破交舰队/潜艇截杀战利品
        guard day == 1 || day % 5 == 0 || r.regimes.caravans.isNull else { return }

        // 读取或初始化持久化商队列表
        var caravans = [CaravanUnit]()
        if !r.regimes.caravans.isNull && r.regimes.caravans.isArray {
            for item in r.regimes.caravans.asArray {
                let id = item.fieldString("id")
                let own = item.fieldString("owner")
                let ptr = item.fieldString("partner")
                guard !id.isEmpty, !own.isEmpty, !ptr.isEmpty else { continue }
                let cargo = StrategicGood(rawValue: item.fieldString("cargo")) ?? .grain
                let retCargo = StrategicGood(rawValue: item.fieldString("retCargo")) ?? .iron
                let pts = item.waypoints.asArray.map { Float($0.asNumber) }
                guard pts.count >= 4 else { continue }
                var cu = CaravanUnit(
                    id: id,
                    agreementId: id,
                    ownerNationId: own,
                    partnerNationId: ptr,
                    isSea: item.isSea.isTruthy,
                    cargo: cargo,
                    returnCargo: retCargo,
                    cargoValue: max(4.0, item.cargoValue.optionalNumber ?? 12.0),
                    speedPerDay: Float(item.speed.optionalNumber ?? 0.08),
                    waypoints: pts,
                    escorted: item.escorted.isTruthy
                )
                cu.progress = Float(item.progress.optionalNumber ?? 0.0)
                cu.direction = (item.direction.safeOptionalInt ?? 1) >= 0 ? 1 : -1
                cu.intercepted = item.intercepted.isTruthy
                cu.cooldownDays = item.cooldown.safeOptionalInt ?? 0
                caravans.append(cu)
            }
        }

        // 周期性补充活跃贸易伙伴商队（上限 36 支，保证 O(1) 开销与 100% 确定性）
        if caravans.count < 24 || day % 30 == 1 {
            var capPos = [String: (x: Float, y: Float, feat: Int)]()
            var provFeat = [String: (x: Float, y: Float, feat: Int)]()
            for p in r.world.provinces.asArray {
                provFeat[p.fieldString("id")] = (Float(p.center.x.asNumber), Float(p.center.y.asNumber), p.landFeature.safeOptionalInt ?? 0)
            }
            for c in r.world.cities.asArray where c.isCapital.isTruthy {
                let nid = c.fieldString("nationId"), pid = c.fieldString("provinceId")
                if let pf = provFeat[pid], !nid.isEmpty { capPos[nid] = pf }
            }
            var seenPairs = Set(caravans.map { $0.ownerNationId < $0.partnerNationId ? "\($0.ownerNationId)|\($0.partnerNationId)" : "\($0.partnerNationId)|\($0.ownerNationId)" })
            let nationIds = r.world.nations.asArray.map { $0.fieldString("id") }.sorted()
            for nid in nationIds {
                if caravans.count >= 36 { break }
                guard let aPos = capPos[nid] else { continue }
                for ptr in Trade.partners(r, nid).prefix(2) {
                    if caravans.count >= 36 { break }
                    guard let bPos = capPos[ptr], nid != ptr else { continue }
                    let pairKey = nid < ptr ? "\(nid)|\(ptr)" : "\(ptr)|\(nid)"
                    guard seenPairs.insert(pairKey).inserted else { continue }
                    let isSea = (aPos.feat != bPos.feat)
                    let midX = (aPos.x + bPos.x) * 0.5
                    let midY = (aPos.y + bPos.y) * 0.5
                    let cu = CaravanUnit(
                        id: "cv-\(pairKey)",
                        agreementId: "ag-\(pairKey)",
                        ownerNationId: nid,
                        partnerNationId: ptr,
                        isSea: isSea,
                        cargo: isSea ? .silkSpice : .iron,
                        returnCargo: isSea ? .horses : .grain,
                        cargoValue: isSea ? 18.0 : 12.0,
                        speedPerDay: isSea ? 0.065 : 0.08,
                        waypoints: [aPos.x, aPos.y, midX, midY, bPos.x, bPos.y],
                        escorted: false
                    )
                    caravans.append(cu)
                }
            }
        }

        // 收集战时敌方破交/封锁舰队作为海上破交 Raider
        var raiders = [RaiderUnit]()
        if soa.warCount > 0, let bridge = Armies.bridge, !r.navy.isNull, !r.navy.fleets.isNull {
            let g = bridge.graph
            for fl in r.navy.fleets.asArray where fl.status.asString != "lost" && fl.ships.asInt > 0 {
                let fid = fl.id.asString
                let meta = MaritimeWarfare.fleetMeta(r, fleet: fl)
                guard meta.mission == .raid || meta.mission == .blockade || meta.gunboats >= 2 else { continue }
                let rec = r.fleetPositions.records[fid]
                guard !rec.isNull else { continue }
                let pt = g.location(bridge.travel(rec)).point
                raiders.append(RaiderUnit(
                    nationId: fl.nationId.asString,
                    x: Float(pt.x),
                    y: Float(pt.y),
                    radius: meta.mission == .raid ? 44.0 : 30.0,
                    isSubmarineOrFleet: true
                ))
            }
        }

        let report = stepCaravans(&caravans, dtDays: 5.0, raiders: raiders) { a, b in soa.isAtWar(a, b) }

        // 将实体商队抵港关税与破交战利品入账国库（按稳定键序）
        if !r.finance.isNull && !r.finance.nations.isNull {
            for nid in report.deliveredGoldByNation.keys.sorted() {
                let incMult = r.regimes.strategicSupply[nid].incomeMult.optionalNumber ?? 1.0
                let add = (report.deliveredGoldByNation[nid] ?? 0) * max(0.8, min(1.65, incMult))
                if add > 0, !r.finance.nations[nid].isNull {
                    let cur = r.finance.nations[nid].gold.optionalNumber ?? 0
                    r.finance.nations[nid].gold = JS(cur + add)
                }
            }
            for nid in report.prizeGoldByRaider.keys.sorted() {
                let prize = report.prizeGoldByRaider[nid] ?? 0
                if prize > 0, !r.finance.nations[nid].isNull {
                    let cur = r.finance.nations[nid].gold.optionalNumber ?? 0
                    r.finance.nations[nid].gold = JS(cur + prize)
                }
            }
        }
        if !report.lostGoodsByNation.isEmpty {
            if r.regimes.caravanRaidLoss.isNull { r.regimes.caravanRaidLoss = .object() }
            for nid in report.lostGoodsByNation.keys.sorted() {
                if r.regimes.caravanRaidLoss[nid].isNull { r.regimes.caravanRaidLoss[nid] = .object() }
                for (good, cnt) in report.lostGoodsByNation[nid] ?? [:] {
                    let prev = r.regimes.caravanRaidLoss[nid][good.rawValue].safeOptionalInt ?? 0
                    r.regimes.caravanRaidLoss[nid][good.rawValue] = JS(prev + cnt)
                }
            }
        }

        // 回写持久化商队状态
        var saved = [JS]()
        saved.reserveCapacity(caravans.count)
        for c in caravans {
            let o = JS.object()
            o.id = JS(c.id); o.owner = JS(c.ownerNationId); o.partner = JS(c.partnerNationId)
            o.isSea = JS(c.isSea); o.cargo = JS(c.cargo.rawValue); o.retCargo = JS(c.returnCargo.rawValue)
            o.cargoValue = JS(c.cargoValue); o.speed = JS(Double(c.speedPerDay))
            o.progress = JS(Double(c.progress)); o.direction = JS(Int(c.direction))
            o.escorted = JS(c.escorted); o.intercepted = JS(c.intercepted); o.cooldown = JS(c.cooldownDays)
            o.waypoints = .array(c.waypoints.map { JS(Double($0)) })
            saved.append(o)
        }
        r.regimes.caravans = .array(saved)
    }
}
