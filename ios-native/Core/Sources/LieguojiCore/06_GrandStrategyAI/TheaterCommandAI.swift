import Foundation
#if canImport(Glibc)
import Glibc
#elseif canImport(Darwin)
import Darwin
#endif

/// v38.5.2（Phase 3.3）三层通用战区智能大战略 AI（`TheaterCommandAI`）与触屏战线指挥模型：
/// 取代零散硬编码补丁，以统一军事学逻辑驱动所有历史与架空国家：
/// - **战略层（Strategic）**：识别敌我接壤战区、海陆前置条件（跨海先夺制海与制空）；
/// - **战区层（Theater — Frontline Planner）**：自动识别敌军马奇诺级超级要塞线（`def >= 6`）、山地咽喉与平原薄弱突破口；
///   - 对超级要塞线仅派 **少量步兵正面牵制**（绝不拿装甲集群硬撞送人头）；
///   - 集中装甲/骑兵/精锐高机动师于低防翼侧实施 **重点突破（Schwerpunkt）与钳形合围（Encirclement）**；
/// - **战术层（Tactical — Pocket Escape）**：实时监测己方陷入突出部即将被断供合围的军团，主动向后方高连通补给州有序后撤！
/// - **触屏指挥模型（`TouchBattlePlan`）**：为玩家提供 1/2/3/4 战区编组、单指勾画防线/进攻箭头与一键参谋托管的数据契约。
public enum TheaterCommandAI {

    public enum BorderClass: String, Codable, Sendable, Equatable {
        case openBreach     // 平原低防突破口（Schwerpunkt 首选）
        case riverCrossing  // 大河渡口
        case mountainChoke  // 山地咽喉
        case fortified      // 中等要塞（Lv.3.5–5.9）
        case superFortress  // 超级要塞线（Lv.6.0+，如马奇诺防线）
    }

    public struct ProvinceSnapshot: Sendable {
        public let index: Int
        public let ownerNationId: String
        public let defenseLevel: Double
        public let isMountain: Bool
        public let hasMajorRiver: Bool
        public let isCapital: Bool
        public let isPort: Bool
        public let supplied: Bool
        public let x: Double
        public let y: Double
        public let neighbors: [Int]
        public let enemyTroops: Double
        public let friendlyTroops: Double

        public init(
            index: Int,
            ownerNationId: String,
            defenseLevel: Double = 1.0,
            isMountain: Bool = false,
            hasMajorRiver: Bool = false,
            isCapital: Bool = false,
            isPort: Bool = false,
            supplied: Bool = true,
            x: Double,
            y: Double,
            neighbors: [Int],
            enemyTroops: Double = 0,
            friendlyTroops: Double = 0
        ) {
            self.index = index; self.ownerNationId = ownerNationId
            self.defenseLevel = defenseLevel; self.isMountain = isMountain
            self.hasMajorRiver = hasMajorRiver; self.isCapital = isCapital
            self.isPort = isPort; self.supplied = supplied
            self.x = x; self.y = y; self.neighbors = neighbors
            self.enemyTroops = enemyTroops; self.friendlyTroops = friendlyTroops
        }
    }

    public struct ArmySnapshot: Sendable, Equatable {
        public let id: String
        public let provinceIndex: Int
        public let troops: Double
        public let isFast: Bool      // 坦克/装甲/机械化/骑兵
        public let isArtillery: Bool // 攻城/炮兵
        public let morale: Double
        public let supplies: Double

        public init(id: String, provinceIndex: Int, troops: Double, isFast: Bool = false, isArtillery: Bool = false, morale: Double = 80, supplies: Double = 80) {
            self.id = id; self.provinceIndex = provinceIndex; self.troops = troops
            self.isFast = isFast; self.isArtillery = isArtillery
            self.morale = morale; self.supplies = supplies
        }
    }

    public enum TheaterOrderKind: String, Sendable, Equatable {
        case pinFortress        // 牵制敌超级要塞（严禁主动强撞）
        case schwerpunktThrust  // 重点装甲穿插突破薄弱翼侧
        case pincerEncircle     // 斩断颈部形成合围口袋
        case assaultAdvance     // 常规推进
        case retreatToSupply    // 口袋预警·有序撤往后方补给线
        case holdFrontline      // 固守战线
    }

    public struct TheaterOrder: Sendable, Equatable {
        public let armyId: String
        public let kind: TheaterOrderKind
        public let targetProvince: Int
        public let reason: String
    }

    public struct JointPrerequisite: Sendable, Equatable {
        public let readyToEmbark: Bool
        public let needSeaControlZoneId: String?
        public let needAirSuperiorityProvince: Int?
        public let summary: String
    }

    public struct TheaterPlan: Sendable, Equatable {
        public let nationId: String
        public let borderClasses: [Int: BorderClass]
        public let primaryBreachProvince: Int?
        public let encirclementPinchProvinces: [Int]
        public let orders: [TheaterOrder]
    }

    /// 玩家触屏单指战线/箭头/两栖/空域指挥计划（1/2/3/4 战区编组）。
    public struct TouchBattlePlan: Codable, Sendable, Equatable, Identifiable {
        public let id: String
        public let nationId: String
        public var groupSlot: Int            // 1...4 快捷战区编组
        public var title: String
        public var armyIds: [String]
        public var frontlineProvinces: [Int]
        public var arrowPoints: [Float]      // 平铺 [x0, y0, x1, y1, ...]
        public var targetProvinces: [Int]
        public var airZoneId: String?
        public var seaZoneId: String?
        public var autoExecute: Bool

        public init(
            id: String,
            nationId: String,
            groupSlot: Int = 1,
            title: String = "第一战区",
            armyIds: [String] = [],
            frontlineProvinces: [Int] = [],
            arrowPoints: [Float] = [],
            targetProvinces: [Int] = [],
            airZoneId: String? = nil,
            seaZoneId: String? = nil,
            autoExecute: Bool = true
        ) {
            self.id = id; self.nationId = nationId
            self.groupSlot = max(1, min(4, groupSlot))
            self.title = title; self.armyIds = armyIds
            self.frontlineProvinces = frontlineProvinces
            self.arrowPoints = arrowPoints; self.targetProvinces = targetProvinces
            self.airZoneId = airZoneId; self.seaZoneId = seaZoneId
            self.autoExecute = autoExecute
        }
    }

    // MARK: - 1. Classify Enemy Frontier

    public static func classifyBorderProvince(_ p: ProvinceSnapshot) -> BorderClass {
        if p.defenseLevel >= 6.0 { return .superFortress }
        if p.defenseLevel >= 3.5 { return .fortified }
        if p.isMountain { return .mountainChoke }
        if p.hasMajorRiver { return .riverCrossing }
        return .openBreach
    }

    // MARK: - 2. Pocket Threat Detection & Orderly Withdrawal

    /// 识别处于突出部、仅剩 `≤ 1` 条友方退路且周边敌军压境（`>= 1.25×`）的濒危军团，返回最佳后撤补给州。
    public static func detectPocketRetreatTarget(
        army: ArmySnapshot,
        nationId: String,
        enemyNations: Set<String>,
        byIndex: [Int: ProvinceSnapshot]
    ) -> Int? {
        guard let cur = byIndex[army.provinceIndex] else { return nil }
        if cur.isCapital { return nil }
        var friendlyExits = [ProvinceSnapshot]()
        var surroundingEnemyTroops = 0.0
        var enemyNeighbors = 0
        for nbIdx in cur.neighbors {
            guard let nb = byIndex[nbIdx] else { continue }
            if nb.ownerNationId == nationId {
                friendlyExits.append(nb)
            } else if enemyNations.contains(nb.ownerNationId) {
                enemyNeighbors += 1
                surroundingEnemyTroops += nb.enemyTroops
            }
        }
        guard enemyNeighbors >= 2, friendlyExits.count == 1 else { return nil }
        let lowSupply = !cur.supplied || army.supplies < 32.0
        let outnumbered = surroundingEnemyTroops >= max(army.troops, cur.friendlyTroops) * 1.25
        guard lowSupply || outnumbered else { return nil }
        let exit = friendlyExits[0]
        // 仅撤向本身未被敌重兵塞满、且连通度更高的安全后方州
        let exitFriendlyLinks = exit.neighbors.reduce(0) { $0 + (byIndex[$1]?.ownerNationId == nationId ? 1 : 0) }
        guard exit.supplied || exitFriendlyLinks >= 2 else { return nil }
        return exit.index
    }

    // MARK: - 3. Full 3-Tier Theater Plan (Pin Super-Forts + Schwerpunkt Flank + Pincer)

    public static func buildTheaterPlan(
        nationId: String,
        enemyNations: Set<String>,
        provinces: [ProvinceSnapshot],
        armies: [ArmySnapshot]
    ) -> TheaterPlan {
        var byIndex = [Int: ProvinceSnapshot](minimumCapacity: provinces.count)
        for p in provinces { byIndex[p.index] = p }

        var enemyFrontier = [ProvinceSnapshot]()
        var myFrontierFacingSuperFort = [Int]()
        var borderClasses = [Int: BorderClass]()
        var seenEnemy = Set<Int>()

        for p in provinces where p.ownerNationId == nationId {
            var facesSuper = false
            for nbIdx in p.neighbors {
                guard let nb = byIndex[nbIdx], enemyNations.contains(nb.ownerNationId) else { continue }
                let cls = classifyBorderProvince(nb)
                borderClasses[nbIdx] = cls
                if cls == .superFortress { facesSuper = true }
                if seenEnemy.insert(nbIdx).inserted {
                    enemyFrontier.append(nb)
                }
            }
            if facesSuper { myFrontierFacingSuperFort.append(p.index) }
        }
        myFrontierFacingSuperFort.sort()

        // 识别钳形合围「颈部」敌州：拿下该州后，某相邻有敌驻军的敌州将只剩 <= 1 条敌方连通边
        var pinchTargets = [Int]()
        for ep in enemyFrontier {
            let cls = borderClasses[ep.index] ?? .openBreach
            if cls == .superFortress { continue }
            var createsPocket = false
            for adjIdx in ep.neighbors {
                guard let adj = byIndex[adjIdx], enemyNations.contains(adj.ownerNationId), adj.enemyTroops > 0 else { continue }
                let remainEnemyLinks = adj.neighbors.reduce(0) { sum, rIdx in
                    if rIdx == ep.index { return sum }
                    guard let rp = byIndex[rIdx] else { return sum }
                    return sum + (enemyNations.contains(rp.ownerNationId) ? 1 : 0)
                }
                if remainEnemyLinks <= 1 {
                    createsPocket = true
                    break
                }
            }
            if createsPocket { pinchTargets.append(ep.index) }
        }
        pinchTargets.sort()
        let pinchSet = Set(pinchTargets)

        // 为每个敌前沿州打「突破性价比分」（越高越适合装甲重点突破 Schwerpunkt）
        let softExists = enemyFrontier.contains { (borderClasses[$0.index] ?? .openBreach) != .superFortress }
        func breachScore(_ ep: ProvinceSnapshot) -> Double {
            let cls = borderClasses[ep.index] ?? .openBreach
            var s = 100.0
            switch cls {
            case .openBreach:    s += 55.0
            case .riverCrossing: s += 20.0
            case .mountainChoke: s -= 25.0
            case .fortified:     s -= 45.0
            case .superFortress: s -= softExists ? 260.0 : 40.0
            }
            s -= ep.defenseLevel * 18.0
            s -= min(80.0, ep.enemyTroops / 1000.0 * 1.4)
            if ep.isCapital { s += 40.0 }
            if pinchSet.contains(ep.index) { s += 48.0 }
            return s
        }
        let rankedTargets = enemyFrontier.sorted { a, b in
            let sa = breachScore(a), sb = breachScore(b)
            if abs(sa - sb) > 1e-6 { return sa > sb }
            return a.index < b.index
        }
        let primaryBreach = rankedTargets.first(where: { (borderClasses[$0.index] ?? .openBreach) != .superFortress })?.index
            ?? rankedTargets.first?.index

        var orders = [TheaterOrder]()
        var remaining = [ArmySnapshot]()

        // 第一优先级（战术保命）：突出部濒危军团立即有序撤往后方补给州
        for a in armies.sorted(by: { $0.id < $1.id }) {
            if let retreatTo = detectPocketRetreatTarget(army: a, nationId: nationId, enemyNations: enemyNations, byIndex: byIndex) {
                orders.append(TheaterOrder(
                    armyId: a.id,
                    kind: .retreatToSupply,
                    targetProvince: retreatTo,
                    reason: "突出部濒临合围断供，有序收缩至后方补给线"
                ))
            } else {
                remaining.append(a)
            }
        }

        // 第二优先级（正面牵制）：仅派非装甲步兵在己方一侧牵制敌超级要塞（如马奇诺），绝不正面撞墙！
        if softExists && !myFrontierFacingSuperFort.isEmpty && !remaining.isEmpty {
            let infantryCandidates = remaining.filter { !$0.isFast }
            let pinQuota = max(1, min(myFrontierFacingSuperFort.count, Int((Double(infantryCandidates.count) * 0.35).rounded(.down))))
            var pinnedIds = Set<String>()
            for k in 0..<pinQuota {
                let guardProv = myFrontierFacingSuperFort[k % myFrontierFacingSuperFort.count]
                let gp = byIndex[guardProv]
                let pick = infantryCandidates
                    .filter { !pinnedIds.contains($0.id) }
                    .min { x, y in
                        let px = byIndex[x.provinceIndex], py = byIndex[y.provinceIndex]
                        let dx = dist(px, gp), dy = dist(py, gp)
                        if abs(dx - dy) > 1e-6 { return dx < dy }
                        return x.id < y.id
                    }
                if let pick {
                    pinnedIds.insert(pick.id)
                    orders.append(TheaterOrder(
                        armyId: pick.id,
                        kind: .pinFortress,
                        targetProvince: guardProv,
                        reason: "以少量步兵正面牵制超级要塞，掩护主力翼侧迂回"
                    ))
                }
            }
            remaining.removeAll { pinnedIds.contains($0.id) }
        }

        // 第三优先级（Schwerpunkt & 钳形合围）：高机动装甲/骑兵全部集中至最佳低防突破口或合围颈部！
        let offensivePool = rankedTargets.filter { !softExists || (borderClasses[$0.index] ?? .openBreach) != .superFortress }
        if !offensivePool.isEmpty {
            let fastArmies = remaining.filter(\.isFast)
            let slowArmies = remaining.filter { !$0.isFast }

            if let breach = primaryBreach {
                for (idx, a) in fastArmies.enumerated() {
                    let tgt = (idx % 2 == 1 && !pinchTargets.isEmpty) ? pinchTargets[idx % pinchTargets.count] : breach
                    let isPinch = pinchSet.contains(tgt)
                    orders.append(TheaterOrder(
                        armyId: a.id,
                        kind: isPinch ? .pincerEncircle : .schwerpunktThrust,
                        targetProvince: tgt,
                        reason: isPinch ? "装甲快反穿插敌军颈部，实施钳形合围" : "集中机动主力突破低防翼侧（绕开正面要塞）"
                    ))
                }
            }
            for (idx, a) in slowArmies.enumerated() {
                let tgt = offensivePool[idx % min(3, offensivePool.count)].index
                orders.append(TheaterOrder(
                    armyId: a.id,
                    kind: pinchSet.contains(tgt) ? .pincerEncircle : .assaultAdvance,
                    targetProvince: tgt,
                    reason: pinchSet.contains(tgt) ? "协同收口合围口袋" : "沿薄弱战线稳步推进"
                ))
            }
        } else {
            // 无陆路可攻敌州时保持现地警戒
            for a in remaining {
                orders.append(TheaterOrder(
                    armyId: a.id,
                    kind: .holdFrontline,
                    targetProvince: a.provinceIndex,
                    reason: "暂无陆路薄弱突破口，原地固守待机"
                ))
            }
        }

        return TheaterPlan(
            nationId: nationId,
            borderClasses: borderClasses,
            primaryBreachProvince: primaryBreach,
            encirclementPinchProvinces: pinchTargets,
            orders: orders
        )
    }

    // MARK: - 4. Joint Sea / Air / Land Overseas Prerequisite Gate

    /// 跨海联合特遣前置判定：要求先达标海区制海权（默认 ≥ 55%），二战/现代强攻海岸还建议夺取局部制空权（≥ 45%）。
    public static func evaluateJointOverseasPrerequisites(
        seaZoneId: String,
        targetProvince: Int,
        attackerSeaControl: Double,
        attackerAirSuperiority: Double,
        era: HistoricalEra,
        hasActiveEscortFleet: Bool
    ) -> JointPrerequisite {
        let needSea = !hasActiveEscortFleet || attackerSeaControl < 0.55
        let needAir = era.isModernAirEra && attackerAirSuperiority < 0.45
        if !needSea && !needAir {
            return JointPrerequisite(
                readyToEmbark: true,
                needSeaControlZoneId: nil,
                needAirSuperiorityProvince: nil,
                summary: "制海与制空前置均已达标，准予陆军登船启航"
            )
        }
        var parts = [String]()
        if needSea { parts.append("海军夺取 \(SeaZoneControl.zoneName(for: seaZoneId)) 制海权（当前 \(Int((attackerSeaControl * 100).rounded()))%）") }
        if needAir { parts.append("空军前出压制目标滩头空域（当前 \(Int((attackerAirSuperiority * 100).rounded()))%）") }
        return JointPrerequisite(
            readyToEmbark: false,
            needSeaControlZoneId: needSea ? seaZoneId : nil,
            needAirSuperiorityProvince: needAir ? targetProvince : nil,
            summary: "暂缓登船，先执行：" + parts.joined(separator: "、")
        )
    }

    @inline(__always)
    private static func dist(_ a: ProvinceSnapshot?, _ b: ProvinceSnapshot?) -> Double {
        guard let a, let b else { return 1e9 }
        let dx = a.x - b.x, dy = a.y - b.y
        return (dx * dx + dy * dy).squareRoot()
    }

    // MARK: - 5. v38.5.6 App 模式三层战区指挥部主循环桥（马奇诺要塞绕行识别 + 口袋突出部自动保命撤退，100% 确定性）

    /// 在交战态下每 3 日为所有参战国构建三层战区方案：
    /// 1. 识别敌方 Lv.6+ 超级要塞线（如马奇诺）与最佳低防翼侧突破口/合围颈部，写入 `r.regimes.theaterPlans`；
    /// 2. 对陷入突出部即将被断供合围的非玩家/非战役锁定军团，实时下达有序后撤军令（`retreatToSupply`）保住主力。
    public static func dailyBridgeTick(_ r: JS, soa: WorldSoA, space: [Armies.Located]) {
        guard UnitKinds.enabled, !r.regimes.isNull, r.regimes.enabled.isTruthy else { return }
        guard soa.warCount > 0 else {
            if !r.regimes.theaterPlans.isNull && r.regimes.theaterPlans.objectCount > 0 {
                r.regimes.theaterPlans = .object()
            }
            return
        }
        let day = r.world.day.asInt
        guard day == 1 || day % 3 == 0 || r.regimes.theaterPlans.isNull else { return }

        let provs = r.world.provinces.asArray
        let pCount = min(provs.count, soa.provinceCount)
        guard pCount > 0 else { return }

        var capitalProvs = Set<String>()
        for c in r.world.cities.asArray where c.isCapital.isTruthy {
            let pid = c.fieldString("provinceId")
            if !pid.isEmpty { capitalProvs.insert(pid) }
        }
        var portProvs = Set<String>()
        for pt in Naval.sea?.ports ?? [] { portProvs.insert(pt.provinceId) }

        var spaceById = [String: Armies.Located](minimumCapacity: space.count)
        for loc in space { spaceById[loc.army.fieldString("id")] = loc }

        // 按州汇总各国现役兵力
        var troopsByProvNation = [Int: [String: Double]]()
        var armiesByNation = [String: [ArmySnapshot]]()
        var armyJSById = [String: JS]()
        for a in r.world.armies.asArray where a.fieldNumber("troops") > 0 && a.fieldString("status") != "destroyed" {
            let aid = a.fieldString("id")
            let nid = a.fieldString("nationId")
            let pid = a.fieldString("provinceId")
            guard let pi = soa.provIndex[pid], pi >= 0 && pi < pCount else { continue }
            let tr = a.fieldNumber("troops")
            troopsByProvNation[pi, default: [:]][nid, default: 0] += tr
            let uKey = r.units.isNull ? "Infantry" : (r.units[aid].optionalString ?? "Infantry")
            let kind = UnitKinds.byKey[uKey]
            let isFast = (kind?.role == .cavalry || kind?.role == .heavy || kind?.role == .horseArcher || (kind?.speed ?? 1.0) >= 1.25)
            let isArt = (kind?.role == .crossbow)
            armiesByNation[nid, default: []].append(ArmySnapshot(
                id: aid,
                provinceIndex: pi,
                troops: tr,
                isFast: isFast,
                isArtillery: isArt,
                morale: a.morale.optionalNumber ?? 75.0,
                supplies: a.supplies.optionalNumber ?? 80.0
            ))
            armyJSById[aid] = a
        }

        // 预构静态地形/邻接元数据（每个参战国仅做 O(P) 敌我兵力视图映射）
        struct BaseProv {
            let index: Int
            let pid: String
            let owner: String
            let def: Double
            let isMountain: Bool
            let hasRiver: Bool
            let isCapital: Bool
            let isPort: Bool
            let x: Double
            let y: Double
            let neighbors: [Int]
        }
        var baseProvs = [BaseProv]()
        baseProvs.reserveCapacity(pCount)
        let upperProvs = r.upperCombat.isNull ? JS.null : r.upperCombat.provinces
        for pi in 0..<pCount {
            let p = provs[pi]
            let pid = p.fieldString("id")
            let ci = Int(soa.provController[pi])
            let owner = (ci >= 0 && ci < soa.nationCount) ? soa.nationIds[ci] : p.fieldString("controller")
            let def = upperProvs.isNull ? 1.0 : (upperProvs[pid].storedDefense.optionalNumber ?? 1.0)
            let elev = p.elevation.optionalNumber ?? 35.0
            let isMtn = elev >= 70.0 || p.terrain.optionalString == "mountain"
            let hasRiv = p.hasRiver.isTruthy || (p.riverBonus.optionalNumber ?? 0) > 0
            let start = Int(soa.adjOffsets[pi]), end = Int(soa.adjOffsets[pi + 1])
            var nbs = [Int]()
            nbs.reserveCapacity(max(0, end - start))
            for eIdx in start..<end {
                let nb = Int(soa.adjList[eIdx])
                if nb >= 0 && nb < pCount { nbs.append(nb) }
            }
            baseProvs.append(BaseProv(
                index: pi,
                pid: pid,
                owner: owner,
                def: def,
                isMountain: isMtn,
                hasRiver: hasRiv,
                isCapital: capitalProvs.contains(pid),
                isPort: portProvs.contains(pid),
                x: p.center.x.asNumber,
                y: p.center.y.asNumber,
                neighbors: nbs
            ))
        }

        let manualSet: Set<String> = {
            if r.regimes.isNull || r.regimes.manualArmies.isNull { return [] }
            return Set(r.regimes.manualArmies.objectKeys)
        }()
        let campOrders = r.regimes.campaignOrders
        let playerNation = r.regimes.playerNationId.optionalString ?? ""

        let plansObj = JS.object()
        let sortedNationPairs = (0..<soa.nationCount).map { ($0, soa.nationIds[$0]) }.sorted { $0.1 < $1.1 }
        for (ni, nid) in sortedNationPairs {
            guard soa.hasAnyWar[ni] != 0 else { continue }
            var enemySet = Set<String>()
            for ej in 0..<soa.nationCount where soa.isAtWar(ni, ej) {
                enemySet.insert(soa.nationIds[ej])
            }
            guard !enemySet.isEmpty else { continue }
            let myArmies = armiesByNation[nid] ?? []
            guard !myArmies.isEmpty else { continue }

            var provSnaps = [ProvinceSnapshot]()
            provSnaps.reserveCapacity(pCount)
            for bp in baseProvs {
                let tally = troopsByProvNation[bp.index]
                let fTr = tally?[nid] ?? 0.0
                var eTr = 0.0
                if let tally {
                    for (tn, tv) in tally where enemySet.contains(tn) { eTr += tv }
                }
                let supplied = bp.owner == nid ? (bp.isCapital || bp.isPort || bp.neighbors.contains { baseProvs[$0].owner == nid }) : true
                provSnaps.append(ProvinceSnapshot(
                    index: bp.index,
                    ownerNationId: bp.owner,
                    defenseLevel: bp.def,
                    isMountain: bp.isMountain,
                    hasMajorRiver: bp.hasRiver,
                    isCapital: bp.isCapital,
                    isPort: bp.isPort,
                    supplied: supplied,
                    x: bp.x,
                    y: bp.y,
                    neighbors: bp.neighbors,
                    enemyTroops: eTr,
                    friendlyTroops: fTr
                ))
            }

            let plan = buildTheaterPlan(
                nationId: nid,
                enemyNations: enemySet,
                provinces: provSnaps,
                armies: myArmies
            )

            // 仅对非玩家操控、非战役锁定、未在交锋中的濒危突出部军团执行战术保命后撤
            var retreatsIssued = 0
            if nid != playerNation {
                for ord in plan.orders where ord.kind == .retreatToSupply {
                    if manualSet.contains(ord.armyId) { continue }
                    if !campOrders.isNull && !campOrders[ord.armyId].isNull { continue }
                    guard let aJS = armyJSById[ord.armyId],
                          aJS.fieldString("status") != "fighting",
                          aJS.fieldString("status") != "retreating",
                          let loc = spaceById[ord.armyId] else { continue }
                    if ArmyOrders.issue(r, ord.armyId, .move(province: ord.targetProvince, retreat: true), space: space, here: loc, soa: soa) {
                        retreatsIssued += 1
                    }
                }
            }

            let superForts = plan.borderClasses.compactMap { $0.value == .superFortress ? $0.key : nil }.sorted()
            let rec = JS.object()
            rec.primaryBreach = plan.primaryBreachProvince.map { JS(baseProvs[$0].pid) } ?? .null
            rec.pinchTargets = .array(plan.encirclementPinchProvinces.prefix(6).map { JS(baseProvs[$0].pid) })
            rec.superFortTargets = .array(superForts.prefix(8).map { JS(baseProvs[$0].pid) })
            rec.retreatCount = JS(retreatsIssued)
            rec.orderCount = JS(plan.orders.count)
            plansObj[nid] = rec
        }
        r.regimes.theaterPlans = plansObj
    }
}
