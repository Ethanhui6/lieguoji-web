import Foundation

/// 军机调度 (app worlds, not in the original): a state at war places its armies as one host instead of
/// each army choosing alone. Its land under attack is relieved first, with only as many troops as the
/// enemy there calls for; the borders it is not attacking across keep a holding force; the rest goes
/// forward against one main enemy, a few columns at a time, and keeps going forward from where it is.
/// Everything is read from the current world and the armies' standing orders, so replays agree.
public enum WarCouncil {
    public struct Force: Equatable {
        public let id: String; public let troops: Double; public let x: Double; public let y: Double; public let feature: Int
        /// The province this army is already ordered to.
        public let target: Int?
        /// False while it fights or besieges: it counts where it is bound, but is not called away.
        public let movable: Bool
        /// The province it stands in, and whether it stands still there.
        public let province: Int?
        public let still: Bool
        /// Its target is a post it is gathering for, not yet marching on; and for how many days.
        public let pledged: Bool
        public let waited: Double
        /// An accepted fallback post on the same front can also assemble a column.
        public let rallyPost: Int?
        public init(id: String, troops: Double, x: Double, y: Double, feature: Int, target: Int?, movable: Bool,
                    province: Int? = nil, still: Bool = true, pledged: Bool = false, waited: Double = 0, rallyPost: Int? = nil) {
            self.id = id; self.troops = troops; self.x = x; self.y = y; self.feature = feature; self.target = target; self.movable = movable
            self.province = province; self.still = still; self.pledged = pledged; self.waited = waited
            self.rallyPost = rallyPost
        }
    }
    public struct Post: Equatable {
        public let province: Int; public let x: Double; public let y: Double; public let feature: Int; public let need: Double
        /// Filled however badly the odds stand (the capital).
        public let mustHold: Bool
        public init(province: Int, x: Double, y: Double, feature: Int, need: Double, mustHold: Bool = false) {
            self.province = province; self.x = x; self.y = y; self.feature = feature; self.need = need; self.mustHold = mustHold
        }
    }
    public enum Duty: Equatable {
        case defend(Int), hold(Int), attack(Int)
        /// 集结: wait at `at`, our own land beside the target `goal`, until the column is whole.
        case stage(at: Int, goal: Int)
        /// Where the army is to go now.
        public var province: Int {
            switch self {
            case .defend(let p), .hold(let p), .attack(let p): return p
            case .stage(let at, _): return at
            }
        }
        /// Worth turning an army around for on the march.
        public var urgent: Bool { switch self { case .attack, .stage: return false; case .defend, .hold: return true } }
        /// A refused relief can release a marching defender for another task. Ordinary attacks
        /// keep their route, so fresh plans do not repeatedly restart their progress.
        public func replaces(target: Int?, decision: String) -> Bool {
            guard target != province else { return false }
            return urgent || decision == "supporting" || decision == "guarding" || decision == "staging"
        }
    }

    /// 集结后出击: a target that takes several armies is not attacked one army at a time. Those sent
    /// against it gather first in our own land beside it and go in together, once most of what the
    /// target calls for stands ready or is already on its way in; whoever arrives later follows at once.
    /// A column that has waited past its patience goes with what it has. A column too small for its
    /// target waits twice as long, but never for ever: two hosts facing each other across a border
    /// each found the other too strong and neither crossed (1.11.0), so a declared war was never fought.
    public static func muster(_ duties: [String: Duty], forces: [Force], attack: [Post], rally: [Int: Int], patience: Double = 15, bypassDominant: Bool = false, friendlySupport: [Int: Double] = [:]) -> [String: Duty] {
        var out = duties
        var columns = [Int: [Force]]()
        for f in forces {
            if let duty = duties[f.id], case .attack(let p) = duty { columns[p, default: []].append(f) }
        }
        for post in attack {
            guard let at = rally[post.province], let column = columns[post.province], column.count > 1 else { continue }
            let allied = max(0, friendlySupport[post.province] ?? 0)
            var ready = allied, total = allied, waited = 0.0
            for f in column {
                total += f.troops
                let marching = !f.movable || (f.target == post.province && !f.pledged)
                let sameGoal = f.pledged && f.target == post.province
                let alternate = sameGoal && f.rallyPost != nil && f.province == f.rallyPost
                let gathered = f.still && (f.province == at || alternate)
                if marching || gathered { ready += f.troops }
                // Travelling for days or waiting on another front cannot expire this muster.
                if gathered && sameGoal { waited = max(waited, f.waited) }
            }
            // v15.0.0：强军面对空虚防线或压倒性兵力优势（≥1.40× 需求）直接纵深突进，不再在国境原地苦等半月！
            if bypassDominant && total >= post.need * 1.40 { continue }
            // Too few for this target even all together: the column waits longer for reinforcements,
            // then goes in with what it has.
            let outmatched = total < 0.7 * post.need
            let overdue = waited > (outmatched ? patience * 2 : patience)
            if overdue || (!outmatched && ready >= 0.8 * min(post.need, total)) { continue }
            for f in column where f.movable && !(f.target == post.province && !f.pledged) {
                out[f.id] = .stage(at: at, goal: post.province)
            }
        }
        return out
    }

    /// A retained post must already have a live route or an arrived unit.
    /// The caller supplies only other friendly approaches to this exact goal.
    static func rallyPost(planned: Int, accepted: Int?, safe: (Int) -> Bool,
                          alternatives: () -> [Int], distance: (Int) -> Double,
                          canReach: (Int) -> Bool) -> Int? {
        if let accepted, safe(accepted) { return accepted }
        if safe(planned), canReach(planned) { return planned }
        // Route preflights are expensive. Only inspect other approaches on failure.
        let nearby = ArmyOrders.nearestHomes(alternatives().filter { $0 != planned && safe($0) }, distance: distance)
        return nearby.first(where: canReach)
    }

    static func restReason(morale: Double, supplies: Double) -> String? {
        if supplies < 26 {
            return morale < 26 ? "军粮不足，士气低落，先在本州补给整顿。" : "军粮不足，先在本州补给再出发。"
        }
        return morale < 26 ? "士气低落，先在本州休整再出发。" : nil
    }

    /// 进退滞回休整门禁（Schmitt Trigger）：覆盖敌境撤退触发线，并在休整中提高出征恢复线，根治边境进退鬼畜死循环。
    static func restReasonWithHysteresis(
        morale: Double,
        supplies: Double,
        troopRatio: Double,
        retreatMorale: Double,
        retreatTroopFloor: Double,
        wasResting: Bool
    ) -> String? {
        let enterMorale = max(26.0, retreatMorale)
        let enterSupplies = 26.0
        let enterTroops = max(0.0, retreatTroopFloor)
        let moraleLimit = wasResting ? min(72.0, enterMorale + 16.0) : enterMorale
        let supplyLimit = wasResting ? 48.0 : enterSupplies
        let troopLimit = enterTroops > 0.01 ? (wasResting ? min(0.55, enterTroops + 0.18) : enterTroops) : 0.0
        if supplies < supplyLimit {
            return morale < moraleLimit ? "军粮不足，士气低落，先在本州补给整顿。" : "军粮不足，先在本州补给再出发。"
        }
        if morale < moraleLimit {
            return "士气低落，先在本州休整再出发。"
        }
        if troopLimit > 0.01 && troopRatio <= troopLimit {
            return "兵力减员过多，先在本州整补后再出征。"
        }
        return nil
    }

    /// Orders are intent. Only a matching live route or the unit's actual post can fill a slot.
    static func activePost(_ proposed: Int?, travel: ArmyTravel, province: Int?, targetCell: (Int) -> Int?) -> Int? {
        guard let proposed else { return nil }
        switch travel.status {
        case .moving:
            guard let end = travel.nodes.last, targetCell(proposed) == end else { return nil }
            return proposed
        case .arrived, .halted: return province == proposed ? proposed : nil
        case .blocked: return nil
        }
    }

    static func manualDestination(saved: Int?, travel: ArmyTravel, inCarrierTransit: Bool,
                                  carrierTarget: Int?, provinceAtCell: (Int) -> Int?) -> Int? {
        if inCarrierTransit { return carrierTarget ?? saved }
        guard travel.status == .moving, let end = travel.nodes.last else { return nil }
        return provinceAtCell(end)
    }

    static func distance(_ f: Force, _ p: Post) -> Double {
        let dx = f.x - p.x, dy = f.y - p.y
        guard dx.isFinite && dy.isFinite else { return 1e9 }
        let straight = (dx * dx + dy * dy).squareRoot()
        // Over water is a long way round, however close it looks.
        return f.feature == p.feature ? straight : straight * 3
    }

    /// Fills the posts in order: the armies already bound for a post count first (up to what it needs),
    /// then the nearest free armies. Whatever is left joins the nearest attack.
    public static func assign(forces: [Force], defend: [Post], hold: [Post], holdBudget: Double, attack: [Post], friendlySupport: [Int: Double] = [:]) -> [String: Duty] {
        assign(forces: forces, defend: defend, hold: hold, holdBudget: holdBudget, attack: attack, reliefCosts: nil, friendlySupport: friendlySupport)
    }

    static func assign(forces: [Force], defend: [Post], hold: [Post], holdBudget: Double, attack: [Post],
                       reliefCosts: ((Post, [Force]) -> [String: Double])?,
                       restAt: [String: Int] = [:], rallyGoals: Set<Int> = [], friendlySupport: [Int: Double] = [:]) -> [String: Duty] {
        var duties = [String: Duty]()
        // Do not spend a free reserve before a formation already in contact is counted.
        var free = forces.sorted { $0.movable != $1.movable ? !$0.movable : $0.id < $1.id }
        let contested = Set(defend.map(\.province))

        func fill(_ post: Post, budget: inout Double, routes: [String: Double]? = nil,
                  relief: Bool = false, make: (Int) -> Duty) {
            // Decide whether this post can be relieved before committing any marching armies.
            // Counting them first left an outmatched column assigned even when this check refused
            // the relief. Armies already engaged at the post keep their orders; they cannot leave.
            let committed = free.filter { !$0.movable && $0.target == post.province }
            func available(_ f: Force) -> Bool {
                if !f.movable { return f.target == post.province }
                // A still-active column belongs to its own front even when
                // another front is ranked first today. Relief can recall it.
                if !relief, !post.mustHold, f.pledged, f.rallyPost != nil,
                   let goal = f.target, goal != post.province, rallyGoals.contains(goal) { return false }
                return routes == nil || routes?[f.id] != nil
            }
            let reachable = free.reduce(0.0) { sum, f in
                sum + (available(f) ? f.troops : 0)
            }
            let allied = max(0, friendlySupport[post.province] ?? 0)
            if !ManualHandoffPolicy.canRelieve(reachableAI: reachable, alliedSupport: allied, need: post.need, mustHold: post.mustHold) {
                for f in committed { duties[f.id] = make(post.province) }
                let engaged = Set(committed.map(\.id))
                free.removeAll { engaged.contains($0.id) }
                return
            }
            var have = allied
            var rest = [Force]()
            for f in free {
                if f.target == post.province && (have < post.need || (allied > 0 && !f.movable)) && available(f) { have += f.troops; duties[f.id] = make(post.province) }
                else { rest.append(f) }
            }
            free = rest
            while have < post.need && budget > 0 {
                var best = -1, bestDistance = Double.infinity
                for (i, f) in free.enumerated() where f.movable && available(f) {
                    let d = routes?[f.id] ?? distance(f, post)
                    // A nearby unassigned reserve can fill a gap without exposing a second front.
                    let committedElsewhere = !post.mustHold && f.target.map { $0 != post.province && contested.contains($0) } == true
                    let cost = d * (committedElsewhere ? UnifiedMilitaryDirector.hysteresisRatio : 1)
                    if cost < bestDistance { bestDistance = cost; best = i }
                }
                if best < 0 { return }
                let f = free.remove(at: best)
                have += f.troops; budget -= f.troops
                duties[f.id] = make(post.province)
            }
        }

        var open = Double.infinity
        var assignedTroops = friendlySupport
        func track(_ post: Post, budget: inout Double, make: (Int) -> Duty) {
            let beforeCount = duties.count
            fill(post, budget: &budget, make: make)
            if duties.count > beforeCount {
                var sum = max(0, friendlySupport[post.province] ?? 0)
                for f in forces where duties[f.id] == make(post.province) { sum += f.troops }
                assignedTroops[post.province] = sum
            }
        }
        for post in defend where !free.isEmpty {
            let routes = reliefCosts?(post, free)
            fill(post, budget: &open, routes: routes, relief: true) { .defend($0) }
        }
        // Remove resting formations before budgeting garrisons and assaults.
        // Otherwise the reserve is sent elsewhere and the column leaves short.
        if !restAt.isEmpty {
            free.removeAll { f in
                guard f.movable, let p = restAt[f.id] else { return false }
                duties[f.id] = .hold(p)
                return true
            }
        }
        var reserve = holdBudget
        for post in hold { fill(post, budget: &reserve) { .hold($0) } }
        for post in attack { track(post, budget: &open) { .attack($0) } }
        if !attack.isEmpty {
            for f in free where f.movable {
                // 多轴进攻防扎堆：优先补强尚未溢出（< 2× 需求）的最近进攻目标，避免多余兵力全挤在单一方向。
                var near = attack[0], bestScore = Double.infinity
                for post in attack {
                    let cur = assignedTroops[post.province] ?? 0
                    let overkill = cur >= post.need * 2.0 ? 1.0 : 0.0
                    let ratio = cur / max(1, post.need)
                    let d = distance(f, post)
                    let score = overkill * 1_000_000 + d * (1 + min(2.0, ratio * 0.35))
                    if score < bestScore { bestScore = score; near = post }
                }
                duties[f.id] = .attack(near.province)
                assignedTroops[near.province, default: 0] += f.troops
            }
        }
        return duties
    }
}

extension ArmyOrders {
    /// v16.7.0 纯值只读军机快照（零 `JS` 引用、零锁竞争，支持多核 `ParallelEngine.deterministicMap` 同步并行推演全部交战国战略计划！）。
    struct CouncilForceSnap {
        let id: String
        let nation: String
        let troops: Double
        let x: Double
        let y: Double
        let cell: Int
        let provinceIndex: Int?
        let provinceController: String?
        let manual: Bool
        let retreating: Bool
        let reorganizing: Bool
        let fighting: Bool
        let still: Bool
        let pledge: Int?
        let ordered: Int?
        let waited: Double
        let morale: Double
        let supplies: Double
        let troopRatio: Double
        let resting: Bool
        let isFast: Bool
    }
    struct CouncilSiegeSnap {
        let provinceId: String
        let controller: String
        let prog: Double
    }
    struct CouncilContext {
        let provIds: [String]
        let provControllers: [String]
        let provLegalOwners: [String?]
        let contestedByOwner: [String: [Int]]
        let provCenters: [(x: Double, y: Double)]
        let provNeighbors: [[Int]]
        let protrudingFlags: [Bool]
        let provDefense: [Double]
        let provMountain: [Bool]
        let provinceAt: [String: Int]
        let ownedBy: [String: [Int]]
        /// 每州活跃非溃退驻军按国家聚合的兵力（直接取代每轮重复遍历 `presentAt` 数组）
        let presentTroopsByProv: [[String: Double]]
        let geo: Geography
        let forcesOf: [String: [CouncilForceSnap]]
        let strength: [String: Double]
        let people: [String: Double]
        let meanPopulation: Double
        let sieges: [CouncilSiegeSnap]
        let capitalByNation: [String: Int]
        let iqByNation: [String: Regimes.TacticalIQ]
        let retreatFloorByNation: [String: (morale: Double, troopRatio: Double)]
        /// v36.1.0：纯值通行矩阵快照（零跨线程读取 `WorldSoA` class `var` 属性，确保 `ParallelEngine` 多核绝对线程安全）。
        let nationIndex: [String: Int]
        let accessBits: ContiguousArray<UInt64>
        let wordStride: Int
        let nationCount: Int
        func hasAccess(_ aId: String, _ bId: String) -> Bool {
            if aId == bId { return true }
            guard let a = nationIndex[aId], let b = nationIndex[bId],
                  a >= 0, b >= 0, a < nationCount, b < nationCount else { return false }
            let idx = a * wordStride + (b >> 6)
            guard idx >= 0 && idx < accessBits.count else { return false }
            return (accessBits[idx] & (1 &<< (b & 63))) != 0
        }
        let ports: [Naval.Port]
        let portPidSet: Set<String>
        let seed: String
        let blunderDayBucket: Int
        let worldDay: Int
        let scenarioId: String
        let isHistoricalRoute: Bool
        let specByNation: [String: String]
        let firedEvents: Set<String>
        let unitKindsEnabled: Bool
        /// v17.4.0 战略要城必守索引集（#080：都城与上海/武汉/莫斯科/巴黎/华沙等核心工业港绝不唱空城计）
        let strategicMustHold: Set<Int>
        /// v38.5.9 三层战区指挥部实时映射（`primaryBreach` 主突破口、`pinchTargets` 钳形断颈、`superFortTargets` 马奇诺级绕避要塞）
        let theaterBreach: [String: Int]
        let theaterPinches: [String: Set<Int>]
        let theaterSuperForts: [String: Set<Int>]

        static func build(
            _ r: JS,
            space: [Armies.Located],
            provinces: [JS],
            provinceAt: [String: Int],
            ownedBy: [String: [Int]],
            geo: Geography,
            manual: Set<String>,
            held: Set<String>,
            bridge: ForceBridge,
            nationsForIQ: Set<String>,
            soa existingSoA: WorldSoA? = nil,
            existingCapitals: [String: Int]? = nil,
            targetNations: Set<String>? = nil
        ) -> CouncilContext {
            let soa = existingSoA ?? WorldSoA.shared(for: r)
            let pCount = provinces.count
            let g = bridge.graph
            let state = r.armyAutonomy
            let nowTick = r.clock.tick.asNumber

            var provIds = [String]()
            var provControllers = [String]()
            var provLegalOwners = [String?]()
            var contestedByOwner = [String: [Int]]()
            var provCenters = [(x: Double, y: Double)]()
            var provNeighbors = [[Int]]()
            var protrudingFlags = [Bool]()
            var provDefense = [Double]()
            var provMountain = [Bool]()
            provIds.reserveCapacity(pCount)
            provControllers.reserveCapacity(pCount)
            provLegalOwners.reserveCapacity(pCount)
            provCenters.reserveCapacity(pCount)
            provNeighbors.reserveCapacity(pCount)
            protrudingFlags.reserveCapacity(pCount)
            provDefense.reserveCapacity(pCount)
            provMountain.reserveCapacity(pCount)

            let upperCombatProvs = r.upperCombat.isNull ? JS.null : r.upperCombat.provinces
            let terrainCtxProvs = r.terrainContext.isNull ? JS.null : r.terrainContext.provinces
            let hasSoACsr = (soa.provinceCount == pCount && soa.adjOffsets.count == pCount + 1)
            let useGraphMountain = (g.mountain.count == pCount)

            for i in 0..<pCount {
                let p = provinces[i]
                let pid = hasSoACsr ? soa.provIds[i] : p.fieldString("id")
                provIds.append(pid)
                if hasSoACsr {
                    let cIdx = Int(soa.provController[i])
                    provControllers.append((cIdx >= 0 && cIdx < soa.nationIds.count) ? soa.nationIds[cIdx] : p.fieldString("controller"))
                } else {
                    provControllers.append(p.fieldString("controller"))
                }
                let legal = p.legalOwner.optionalString
                provLegalOwners.append(legal)
                if let legal, legal != provControllers[i] { contestedByOwner[legal, default: []].append(i) }
                if hasSoACsr {
                    provCenters.append((soa.provCenterX[i], soa.provCenterY[i]))
                    let lo = Int(soa.adjOffsets[i]), hi = Int(soa.adjOffsets[i + 1])
                    var nbs = [Int]()
                    nbs.reserveCapacity(hi - lo)
                    for e in lo..<hi { nbs.append(Int(soa.adjList[e])) }
                    provNeighbors.append(nbs)
                    protrudingFlags.append(soa.isProtruding(i))
                } else {
                    let cx = p.center.x.asNumber, cy = p.center.y.asNumber
                    provCenters.append((cx.isFinite ? cx : 0, cy.isFinite ? cy : 0))
                    var nbs = [Int]()
                    for q in p.neighbors.asArray {
                        if let qi = provinceAt[q.asString], qi >= 0 && qi < pCount { nbs.append(qi) }
                    }
                    provNeighbors.append(nbs)
                    protrudingFlags.append(CombatReader.protruding(r, i, soa: soa))
                }
                let defRow = upperCombatProvs.isNull ? JS.null : upperCombatProvs[pid]
                let rawDef = defRow.isNull ? 1.0 : (defRow.storedDefense.optionalNumber ?? 1.0)
                let isFort = !defRow.isNull && !defRow.locked.isTruthy && defRow.manualSet.isTruthy && defRow.manualFortress.isTruthy
                provDefense.append(isFort ? max(3.0, rawDef) : (rawDef.isFinite ? max(1.0, min(10.0, rawDef)) : 1.0))
                if useGraphMountain {
                    provMountain.append(g.mountain[i])
                } else {
                    let tcRow = terrainCtxProvs.isNull ? JS.null : terrainCtxProvs[pid]
                    provMountain.append(!tcRow.isNull && tcRow.mountain.isTruthy)
                }
            }

            var presentTroopsByProv = [[String: Double]](repeating: [:], count: pCount)
            var forcesOf = [String: [CouncilForceSnap]]()
            var strength = [String: Double]()
            let autoArmies = state.armies
            let unitsObj = r.units
            let tacticsForces = r.tactics.isNull ? JS.null : r.tactics.forces
            let reorgActive = r.reorganization.active
            let hasReorg = !reorgActive.isNull && reorgActive.objectCount > 0
            let hasManual = !manual.isEmpty
            let handoffEnabled = UnitKinds.enabled && r.regimes.enabled.isTruthy
            let hasHeld = !held.isEmpty
            for v in space {
                let a = v.army, nid = a.fieldString("nationId")
                let rawTroops = a.fieldNumber("troops")
                let troops = rawTroops.isFinite ? max(0.0, rawTroops) : 0.0
                strength[nid, default: 0] += troops
                let pIdx: Int?
                if v.cell >= 0 && v.cell < g.provinces.count {
                    let q = Int(g.provinces[v.cell])
                    pIdx = (q >= 0 && q < pCount) ? q : nil
                } else {
                    pIdx = v.province.flatMap { provinceAt[$0.fieldString("id")] }
                }
                let statusStr = a.fieldString("status")
                let retreating = (statusStr == "retreating")
                if let pIdx, !retreating {
                    presentTroopsByProv[pIdx][nid, default: 0] += troops
                }
                // v28.0.0：warPlanPure 仅读取待规划国的 forcesOf[nation]；和平国/已命中缓存国跳过 bridge.travel 与 14 次 JS 查表！
                if let targets = targetNations, !targets.contains(nid) { continue }
                let id = a.fieldString("id")
                let travel = bridge.travel(v.travel)
                let at = g.location(travel).point
                let row = autoArmies[id]
                let proposed = row.targetId.optionalString.flatMap { provinceAt[$0] }
                var ordered = WarCouncil.activePost(proposed, travel: travel, province: pIdx, targetCell: { g.targetCell(province: $0) })
                let isManual = hasManual && manual.contains(id)
                let inTransit = handoffEnabled && CarrierTransit.inService(r, id) && (isManual || row.fieldString("decision") == "supporting")
                if inTransit || (handoffEnabled && isManual && ordered == nil && travel.status == .moving) {
                    let port = inTransit ? r.regimes.passages[id].targetProvId.optionalString.flatMap { provinceAt[$0] } : nil
                    ordered = WarCouncil.manualDestination(saved: proposed, travel: travel, inCarrierTransit: inTransit, carrierTarget: port) { cell in
                        guard g.provinces.indices.contains(cell) else { return nil }
                        let index = Int(g.provinces[cell])
                        return provIds.indices.contains(index) ? index : nil
                    }
                }
                // A denied move, lost post, new front or manual order invalidates a saved pledge.
                var pledge: Int?
                if let goalID = row.pledge.optionalString, row.fieldString("decision") == "staging",
                   let goal = provinceAt[goalID], let post = ordered, provControllers.indices.contains(goal),
                   provControllers.indices.contains(post), provControllers[post] == nid,
                   soa.isAtWar(nid, provControllers[goal]) {
                    pledge = goal
                }
                let rawWaited = row.pledgeTick.optionalNumber.map { (nowTick - $0) / 120.0 } ?? 0.0
                let rawMorale = a.morale.optionalNumber ?? 80.0
                let rawSup = a.supplies.optionalNumber ?? 100.0
                let fullStr = max(1.0, tacticsForces.isNull ? troops : (tacticsForces[id].fullStrength.optionalNumber ?? troops))
                let ratio = max(0.0, min(1.0, troops / fullStr))
                let isResting = row.resting.isTruthy
                let uKey = unitsObj[id].optionalString ?? "Infantry"
                let uRole = UnitKinds.byKey[uKey]?.role
                let isFast = (uRole == .cavalry || uRole == .horseArcher || uKey.contains("Panzer") || uKey.contains("Tank") || uKey.contains("Mech") || uKey.contains("Cavalry"))
                let snap = CouncilForceSnap(
                    id: id,
                    nation: nid,
                    troops: troops,
                    x: at.x.isFinite ? at.x : 0,
                    y: at.y.isFinite ? at.y : 0,
                    cell: v.cell,
                    provinceIndex: pIdx,
                    provinceController: pIdx.map { provControllers[$0] },
                    manual: isManual,
                    retreating: retreating,
                    reorganizing: hasReorg && !reorgActive[id].isNull,
                    fighting: (hasHeld && held.contains(Daily.key("army", id))) || statusStr == "fighting",
                    still: !inTransit && (travel.status == .arrived || travel.status == .halted),
                    pledge: pledge,
                    ordered: ordered,
                    waited: rawWaited.isFinite ? max(0, rawWaited) : 0,
                    morale: rawMorale.isFinite ? max(0, min(100, rawMorale)) : 80.0,
                    supplies: rawSup.isFinite ? max(0, min(100, rawSup)) : 100.0,
                    troopRatio: ratio,
                    resting: isResting,
                    isFast: isFast
                )
                forcesOf[nid, default: []].append(snap)
            }

            var people = [String: Double](), populace = 0.0
            for s in r.world.statecraft.provinces.asArray {
                let raw = s.population.optionalNumber ?? 0
                let n = raw.isFinite ? max(0, raw) : 0
                people[s.provinceId.asString] = n; populace += n
            }
            let meanPopulation = max(1.0, populace / Double(max(1, people.count)))

            var sieges = [CouncilSiegeSnap]()
            if !r.occupation.isNull && !r.occupation.sieges.isNull {
                for sg in r.occupation.sieges.asArray {
                    let rawMax = sg.maximum.optionalNumber ?? 100.0
                    let maxR = max(1.0, rawMax.isFinite ? rawMax : 100.0)
                    let rawRem = sg.resistance.optionalNumber ?? maxR
                    let rem = rawRem.isFinite ? rawRem : maxR
                    let prog = max(0.0, min(1.0, 1.0 - rem / maxR))
                    sieges.append(CouncilSiegeSnap(provinceId: sg.provinceId.asString, controller: sg.controller.asString, prog: prog))
                }
            }

            // v20.0.0 / v27.0.0：复用 WorldSoA 战略要城集与前置已建首都索引，消除重复 560 城 JS 扫描！
            let strategicMustHold = soa.strategicMustHold
            let capitalByNation: [String: Int]
            if let pre = existingCapitals {
                capitalByNation = pre
            } else {
                var cityProvById = [String: Int](minimumCapacity: r.world.cities.length)
                for city in r.world.cities.asArray {
                    if let cid = city.id.optionalString, let pid = city.provinceId.optionalString, let idx = provinceAt[pid] {
                        cityProvById[cid] = idx
                    }
                }
                var capMap = [String: Int](minimumCapacity: r.world.nations.length)
                for n in r.world.nations.asArray {
                    let nid = n.id.asString
                    if let cid = n.capitalId.optionalString, let idx = cityProvById[cid] {
                        capMap[nid] = idx
                    }
                }
                capitalByNation = capMap
            }

            var iqByNation = [String: Regimes.TacticalIQ]()
            var retreatFloorByNation = [String: (morale: Double, troopRatio: Double)]()
            if UnitKinds.enabled {
                let appReg = !r.regimes.isNull && r.regimes.enabled.isTruthy
                for nid in nationsForIQ {
                    let iq = Regimes.tacticalIQ(r, nation: nid)
                    iqByNation[nid] = iq
                    if appReg {
                        let prof = AIProfile.evaluate(r, nationId: nid, soa: soa)
                        retreatFloorByNation[nid] = (
                            morale: max(iq.retreatMorale, prof.retreatThreshold * 95.0),
                            troopRatio: prof.retreatThreshold
                        )
                    }
                }
            }

            let ports = Naval.sea?.ports ?? []
            let portPidSet = Set(ports.map(\.provinceId))

            var specByNation = [String: String]()
            var firedEvents = Set<String>()
            let scenarioId = (!r.regimes.isNull ? r.regimes.historicalScenarioId.optionalString : nil) ?? ""
            let isHistRoute = HistoricalEvents.isHistoricalRoute(r)
            if !r.regimes.isNull {
                if !r.regimes.historicalSpecIds.isNull {
                    for (nid, sid) in r.regimes.historicalSpecIds.objectEntries {
                        if let s = sid.optionalString { specByNation[nid] = s }
                    }
                }
                if !r.regimes.firedEvents.isNull {
                    for (eid, v) in r.regimes.firedEvents.objectEntries where v.isTruthy {
                        firedEvents.insert(eid)
                    }
                }
            }

            var theaterBreach = [String: Int]()
            var theaterPinches = [String: Set<Int>]()
            var theaterSuperForts = [String: Set<Int>]()
            if !r.regimes.isNull && !r.regimes.theaterPlans.isNull {
                for (nid, planJS) in r.regimes.theaterPlans.objectEntries {
                    if let bPid = planJS.primaryBreach.optionalString, let bi = provinceAt[bPid] {
                        theaterBreach[nid] = bi
                    }
                    if planJS.pinchTargets.isArray {
                        var pSet = Set<Int>()
                        for item in planJS.pinchTargets.asArray {
                            if let pid = item.optionalString, let pi = provinceAt[pid] { pSet.insert(pi) }
                        }
                        if !pSet.isEmpty { theaterPinches[nid] = pSet }
                    }
                    if planJS.superFortTargets.isArray {
                        var fSet = Set<Int>()
                        for item in planJS.superFortTargets.asArray {
                            if let pid = item.optionalString, let pi = provinceAt[pid] { fSet.insert(pi) }
                        }
                        if !fSet.isEmpty { theaterSuperForts[nid] = fSet }
                    }
                }
            }

            return CouncilContext(
                provIds: provIds,
                provControllers: provControllers,
                provLegalOwners: provLegalOwners,
                contestedByOwner: contestedByOwner,
                provCenters: provCenters,
                provNeighbors: provNeighbors,
                protrudingFlags: protrudingFlags,
                provDefense: provDefense,
                provMountain: provMountain,
                provinceAt: provinceAt,
                ownedBy: ownedBy,
                presentTroopsByProv: presentTroopsByProv,
                geo: geo,
                forcesOf: forcesOf,
                strength: strength,
                people: people,
                meanPopulation: meanPopulation,
                sieges: sieges,
                capitalByNation: capitalByNation,
                iqByNation: iqByNation,
                retreatFloorByNation: retreatFloorByNation,
                nationIndex: soa.nationIndex,
                accessBits: soa.accessBits,
                wordStride: soa.wordStride,
                nationCount: soa.nationCount,
                ports: ports,
                portPidSet: portPidSet,
                seed: r.world.custom.seed.asString,
                blunderDayBucket: r.world.day.asInt / 10,
                worldDay: r.world.day.asInt,
                scenarioId: scenarioId,
                isHistoricalRoute: isHistRoute,
                specByNation: specByNation,
                firedEvents: firedEvents,
                unitKindsEnabled: UnitKinds.enabled && r.regimes.enabled.isTruthy,
                strategicMustHold: strategicMustHold,
                theaterBreach: theaterBreach,
                theaterPinches: theaterPinches,
                theaterSuperForts: theaterSuperForts
            )
        }
    }

    /// One reverse search per threatened post, shared by all reserves. These are
    /// province-level estimates. The actual order still needs a cell route and
    /// eligible port, transport and escort if it crosses water.
    static func reliefCosts(nation: String, enemies: Set<String>, context c: CouncilContext,
                            post: WarCouncil.Post, forces: [WarCouncil.Force]) -> [String: Double] {
        let edges = c.geo.landNeighbors ?? c.provNeighbors
        let count = c.provIds.count
        let goal = post.province
        guard (0..<count).contains(goal), edges.indices.contains(goal) else { return [:] }
        var result = [String: Double](minimumCapacity: forces.count)
        var origins = Set<Int>()
        var candidates = [WarCouncil.Force]()
        for f in forces where f.movable {
            // A verified journey ending at this city can already be at sea.
            // A reserve across the strait without a route cannot fill a land gap.
            if f.province == nil || (f.feature >= 0 && post.feature >= 0 && f.feature != post.feature) {
                if f.target == goal, !f.still, !f.pledged { result[f.id] = WarCouncil.distance(f, post) }
                continue
            }
            guard let p = f.province, (0..<count).contains(p), edges.indices.contains(p) else { continue }
            if p == goal {
                result[f.id] = WarCouncil.distance(f, post)
            } else {
                origins.insert(p)
                candidates.append(f)
            }
        }
        guard !origins.isEmpty else { return result }
        var costs = [Double](repeating: .infinity, count: count)
        var next = [Int](repeating: -1, count: count)
        var heap = MinHeap()
        costs[goal] = 0
        heap.push(0, goal)
        func penalty(_ p: Int) -> Double {
            let terrain = c.provMountain[p] ? 1.85 : 1
            guard p != goal, enemies.contains(c.provControllers[p]), c.provDefense[p] >= 4 else { return terrain }
            return terrain * (1 + (c.provDefense[p].rounded() - 3) * 1.35)
        }
        while let (cost, p) = heap.pop() {
            guard cost == costs[p] else { continue }
            // Count a province once even when many armies start there. The last
            // settled origin needs no outgoing edges. Closed corridors simply
            // exhaust this component, never restart the search for each unit.
            if origins.remove(p) != nil && origins.isEmpty { break }
            // As in the travel graph, a column can exit a newly closed province.
            // The same province cannot serve as a shortcut for another column.
            let owner = c.provControllers[p]
            guard c.hasAccess(nation, owner) || enemies.contains(owner) else { continue }
            let to = c.provCenters[p], multiplier = penalty(p)
            for q in edges[p] where (0..<count).contains(q) && edges.indices.contains(q) {
                let from = c.provCenters[q]
                let candidate = cost + jsHypot(to.x - from.x, to.y - from.y) * multiplier
                if candidate < costs[q] {
                    costs[q] = candidate
                    next[q] = p
                    heap.push(candidate, q)
                }
            }
        }
        for f in candidates {
            guard let p = f.province, next[p] >= 0 else { continue }
            let q = next[p], via = c.provCenters[q]
            let approach = jsHypot(via.x - f.x, via.y - f.y) * penalty(q)
            result[f.id] = max(WarCouncil.distance(f, post), approach + costs[q])
        }
        return result
    }

    /// v16.7.0 纯值只读战区军机规划（支持跨核并行）：含钳形合围突出部截断评分、多轴协调与跨海登陆统筹。
    static func warPlanPure(nation: String, enemies enemySet: Set<String>, _ c: CouncilContext) -> [String: WarCouncil.Duty] {
        let pCount = c.provIds.count
        let owned = c.ownedBy[nation] ?? []
        let iq = c.unitKindsEnabled ? c.iqByNation[nation] : nil
        let focusW = iq?.focusWeight ?? 1.0
        let blunder = iq?.blunderJitter ?? 0.0
        let blunderDayBucket = c.blunderDayBucket
        // 旧都落在敌方控制下时，由「收复失地」评估，不能列为我军安静驻防点。
        let capital = c.capitalByNation[nation].flatMap { ($0 >= 0 && $0 < pCount && c.provControllers[$0] == nation) ? $0 : nil }

        @inline(__always) func foes(_ p: Int) -> Double {
            guard p >= 0 && p < pCount else { return 0 }
            var sum = 0.0
            for (nid, tr) in c.presentTroopsByProv[p] where enemySet.contains(nid) { sum += tr }
            return sum
        }
        @inline(__always) func center(_ p: Int) -> (x: Double, y: Double) {
            guard p >= 0 && p < pCount else { return (0, 0) }
            return c.provCenters[p]
        }

        var invadedFoes = 0.0, homeTroops = 0.0
        for p in owned { invadedFoes += foes(p) }
        let capitalInvaded = capital.map { foes($0) > 0 } ?? false
        let mySnaps = c.forcesOf[nation] ?? []
        for v in mySnaps where v.provinceController == nation { homeTroops += v.troops }
        let homeCrisis = capitalInvaded || (invadedFoes > 0 && invadedFoes > homeTroops * 0.8)

        var enemySiegeOnUs = [String: Double]()
        var ourSiegeOnEnemy = [String: Double]()
        for sg in c.sieges {
            if sg.controller == nation {
                enemySiegeOnUs[sg.provinceId] = max(enemySiegeOnUs[sg.provinceId] ?? 0, sg.prog)
            } else if enemySet.contains(sg.controller) {
                ourSiegeOnEnemy[sg.provinceId] = max(ourSiegeOnEnemy[sg.provinceId] ?? 0, sg.prog)
            }
        }

        let floors = c.retreatFloorByNation[nation] ?? (morale: max(26.0, iq?.retreatMorale ?? 26.0), troopRatio: 0.0)
        var forces = [WarCouncil.Force]()
        var restAt = [String: Int]()
        forces.reserveCapacity(mySnaps.count)
        for v in mySnaps {
            if v.manual || v.retreating || v.reorganizing { continue }
            let inEnemyLand = v.provinceController.map { enemySet.contains($0) } ?? false
            // v17.4.0 围城粘性修复（#084）：围城进度 ≥45% 且未遭压倒性敌军围攻时锁定攻城军团直至拔城，根治 70% 半途撤离拉锯！
            var siegeCommitted = false
            if c.unitKindsEnabled, inEnemyLand, let pIdx = v.provinceIndex, pIdx >= 0 && pIdx < pCount {
                let pid = c.provIds[pIdx]
                if (ourSiegeOnEnemy[pid] ?? 0) >= 0.45 && foes(pIdx) <= v.troops * 1.15 && !capitalInvaded {
                    siegeCommitted = true
                }
            }
            let feat = c.geo.cellFeature.indices.contains(v.cell) ? c.geo.cellFeature[v.cell] : -1
            if c.unitKindsEnabled, !capitalInvaded, !v.fighting, v.provinceController == nation,
               let p = v.provinceIndex, c.provIds.indices.contains(p), foes(p) == 0,
               enemySiegeOnUs[c.provIds[p]] == nil,
               WarCouncil.restReasonWithHysteresis(
                   morale: v.morale, supplies: v.supplies, troopRatio: v.troopRatio,
                   retreatMorale: floors.morale, retreatTroopFloor: floors.troopRatio, wasResting: v.resting
               ) != nil {
                restAt[v.id] = p
            }
            let liveRally = v.pledge != nil && !v.fighting ? v.ordered.flatMap { foes($0) == 0 ? $0 : nil } : nil
            forces.append(WarCouncil.Force(id: v.id, troops: v.troops, x: v.x, y: v.y, feature: feat, target: v.fighting ? v.provinceIndex : (liveRally != nil ? v.pledge : v.ordered),
                                           movable: (!inEnemyLand || homeCrisis) && !v.fighting && !siegeCommitted,
                                           province: v.provinceIndex, still: v.still, pledged: liveRally != nil, waited: v.waited, rallyPost: liveRally))
        }
        guard !forces.isEmpty else { return [:] }
        let mine = forces.reduce(0.0) { $0 + $1.troops }, average = mine / Double(forces.count)

        func post(_ p: Int, need: Double, mustHold: Bool = false) -> WarCouncil.Post {
            let at = center(p)
            let pid = (p >= 0 && p < pCount) ? c.provIds[p] : ""
            return WarCouncil.Post(province: p, x: at.x, y: at.y, feature: c.geo.provinceFeature[pid] ?? -1, need: need, mustHold: mustHold)
        }

        // 守土: land an enemy stands on or has taken from us (都城 > 危城围困 > 重兵来犯).
        let invaded = owned.filter { foes($0) > 0 }
        let invadedSet = Set(invaded)
        // Apply the existing 1.25 switching threshold to ranking only, never inflate required
        // or present troop counts. Capital and siege emergencies still sort first.
        let incomingDefenders = Set(forces.compactMap { f -> Int? in
            guard f.movable && !f.pledged && !f.still, let p = f.target, invadedSet.contains(p) else { return nil }
            return p
        })
        func pressure(_ p: Int, _ troops: Double) -> Double {
            troops * (incomingDefenders.contains(p) ? UnifiedMilitaryDirector.hysteresisRatio : 1)
        }
        let ranked = invaded.map { (p: $0, foes: foes($0), siege: enemySiegeOnUs[c.provIds[$0]] ?? 0) }.sorted { x, y in
            if (x.p == capital) != (y.p == capital) { return x.p == capital }
            let xUrgent = x.siege >= 0.35, yUrgent = y.siege >= 0.35
            if xUrgent != yUrgent { return xUrgent }
            if xUrgent && abs(x.siege - y.siege) > 0.1 { return x.siege > y.siege }
            let a = pressure(x.p, x.foes), b = pressure(y.p, y.foes)
            return a != b ? a > b : x.p < y.p
        }
        var defend = ranked.map { item -> WarCouncil.Post in
            let mult = item.siege >= 0.6 ? 1.38 : 1.25
            return post(item.p, need: max(item.foes * mult, 1), mustHold: item.p == capital)
        }
        let columns = max(2, min(12, (forces.count + 1) / 2)), siege = max(2500, average * 1.5)
        var hostX = 0.0, hostY = 0.0
        for f in forces { hostX += f.x * f.troops; hostY += f.y * f.troops }
        hostX /= max(1, mine); hostY /= max(1, mine)
        func away(_ p: Int) -> Double { let at = center(p); return jsHypot(at.x - hostX, at.y - hostY) }
        let lost = (c.contestedByOwner[nation] ?? []).filter { enemySet.contains(c.provControllers[$0]) && !invadedSet.contains($0) }
        for p in lost.sorted(by: { away($0) != away($1) ? away($0) < away($1) : $0 < $1 }).prefix(columns) { defend.append(post(p, need: max(foes(p) * 1.5, siege))) }

        // Who touches us, and the provinces where they touch.
        var contact = [String: [Int: Double]]()
        for p in owned {
            for qi in c.provNeighbors[p] {
                let other = c.provControllers[qi]
                if other == nation { continue }
                let near = c.presentTroopsByProv[qi][other] ?? 0
                contact[other, default: [:]][p, default: 0] += near
            }
        }

        // 主攻: 纯读接敌边境州（等价于 stateBorders，零 JS 访问）
        var frontier = [String: [Int]]()
        var seenFront = Set<Int>()
        let landEdges = c.unitKindsEnabled ? (c.geo.landNeighbors ?? c.provNeighbors) : c.provNeighbors
        for p in owned {
            let borderList: [Int] = CombatReader.borders.indices.contains(p) ? CombatReader.borders[p] : c.provNeighbors[p]
            var localSeen = Set<Int>()
            for q in borderList where q >= 0 && q < pCount && localSeen.insert(q).inserted {
                // A drawn border across a lake cannot be the last land link
                // of a rally. Let the existing overseas planner handle it.
                if c.unitKindsEnabled && (!landEdges.indices.contains(p) || !landEdges[p].contains(q)) { continue }
                let ctrl = c.provControllers[q]
                if ctrl != nation && enemySet.contains(ctrl) && seenFront.insert(q).inserted {
                    frontier[ctrl, default: []].append(q)
                }
            }
        }
        let hasLandFront = !frontier.isEmpty
        // 跨海远征统筹
        let overseasEnemies = enemySet.subtracting(Set(frontier.keys)).sorted()
        var overseasSet = Set<String>()
        if !overseasEnemies.isEmpty && !c.ports.isEmpty {
            let myPorts = c.ports.filter { port in
                guard let idx = c.provinceAt[port.provinceId], idx >= 0 && idx < pCount else { return false }
                return c.hasAccess(nation, c.provControllers[idx])
            }
            if !myPorts.isEmpty {
                for enemy in overseasEnemies {
                    let enemyProvs = c.ownedBy[enemy] ?? []
                    let beachheads = enemyProvs.filter { c.portPidSet.contains(c.provIds[$0]) || c.geo.coasts.contains($0) }
                    let pool = beachheads.isEmpty ? enemyProvs : beachheads
                    let ranked = pool.sorted { a, b in
                        let pa = c.portPidSet.contains(c.provIds[a]) ? 0 : 1
                        let pb = c.portPidSet.contains(c.provIds[b]) ? 0 : 1
                        if pa != pb { return pa < pb }
                        let ca = center(a), cb = center(b)
                        let da = myPorts.reduce(Double.infinity) { min($0, jsHypot(ca.x - $1.center.x, ca.y - $1.center.y)) }
                        let db = myPorts.reduce(Double.infinity) { min($0, jsHypot(cb.x - $1.center.x, cb.y - $1.center.y)) }
                        return da != db ? da < db : a < b
                    }
                    let chosen = Array(ranked.prefix(6))
                    if !chosen.isEmpty {
                        frontier[enemy] = chosen
                        overseasSet.insert(enemy)
                    }
                }
            }
        }
        var committed = [String: Double]()
        for f in forces {
            if let t = f.target, t >= 0 && t < pCount, enemySet.contains(c.provControllers[t]) {
                committed[c.provControllers[t], default: 0] += f.troops
            }
        }
        var invaders = [String: Double]()
        for p in owned {
            for (nid, tr) in c.presentTroopsByProv[p] where enemySet.contains(nid) { invaders[nid, default: 0] += tr }
        }
        var lostByEnemy = [String: Int]()
        for p in lost { lostByEnemy[c.provControllers[p], default: 0] += 1 }
        var capitalThreatByEnemy = Set<String>()
        if let cp = capital {
            for qi in c.provNeighbors[cp] {
                let ctrl = c.provControllers[qi]
                if enemySet.contains(ctrl) { capitalThreatByEnemy.insert(ctrl) }
            }
        }
        // v17.1.0 历史战区主次次序与钢铁雄心级「静坐战/逐个击破」指令：
        // - 二战欧洲：波兰尚存时，德国必须倾力先闪击波兰、西线仅在齐格菲防线据险固守，绝不先打法国！
        // - 同期法国在波兰战役与静坐战期间依托马奇诺防线重点固守，避免开局盲目孤军冲入莱茵兰打乱历史战局；
        // - 一战 1914 德国按施里芬计划优先主攻比利时/法国，东普鲁士先取守势；
        // - 通用多线作战：优先集中优势兵力逐个击破较弱/首要敌国，次要战线改派边防集群稳固战线防空窗！
        let mySpec = c.specByNation[nation] ?? ""
        var holdOnlyEnemies = Set<String>()
        var primaryForcedEnemy: String? = nil
        if c.unitKindsEnabled && !mySpec.isEmpty {
            let enemyBySpec: [String: String] = Dictionary(
                uniqueKeysWithValues: enemySet.compactMap { nid in
                    guard let sp = c.specByNation[nid] else { return nil }
                    return (sp, nid)
                }
            )
            if c.scenarioId == "ww2_europe_1939" || c.scenarioId == "ww2_eve_1936" {
                if mySpec == "germany" {
                    if let pol = enemyBySpec["poland"], !(c.ownedBy[pol] ?? []).isEmpty {
                        primaryForcedEnemy = pol
                        for westSpec in ["france", "belgium", "netherlands", "luxembourg"] {
                            // v18.0.0 若西线敌军已越界或攻占本土州，立即取消 holdOnly 反推，绝不允许低地三国反推德国！
                            if let wid = enemyBySpec[westSpec], (invaders[wid] ?? 0) <= 0, (lostByEnemy[wid] ?? 0) == 0 {
                                holdOnlyEnemies.insert(wid)
                            }
                        }
                    } else if let den = enemyBySpec["denmark"], !(c.ownedBy[den] ?? []).isEmpty, !c.firedEvents.contains("fall_gelb_1940") {
                        primaryForcedEnemy = den
                        if let fr = enemyBySpec["france"], (invaders[fr] ?? 0) <= 0, (lostByEnemy[fr] ?? 0) == 0 {
                            holdOnlyEnemies.insert(fr)
                        }
                    } else if let lux = enemyBySpec["luxembourg"], !(c.ownedBy[lux] ?? []).isEmpty {
                        primaryForcedEnemy = lux
                    } else if let nld = enemyBySpec["netherlands"], !(c.ownedBy[nld] ?? []).isEmpty {
                        primaryForcedEnemy = nld
                    } else if let bel = enemyBySpec["belgium"], !(c.ownedBy[bel] ?? []).isEmpty {
                        primaryForcedEnemy = bel
                    } else if let nor = enemyBySpec["norway"], !(c.ownedBy[nor] ?? []).isEmpty, !c.firedEvents.contains("fall_gelb_1940") {
                        primaryForcedEnemy = nor
                        if let fr = enemyBySpec["france"], (invaders[fr] ?? 0) <= 0, (lostByEnemy[fr] ?? 0) == 0 {
                            holdOnlyEnemies.insert(fr)
                        }
                    } else if c.isHistoricalRoute && !c.firedEvents.contains("fall_gelb_1940") && c.worldDay < 150 {
                        if let fr = enemyBySpec["france"], (invaders[fr] ?? 0) <= 0, (lostByEnemy[fr] ?? 0) == 0 {
                            holdOnlyEnemies.insert(fr)
                        }
                    }
                } else if mySpec == "france" {
                    let polAlive = c.specByNation.first(where: { $0.value == "poland" }).map { !(c.ownedBy[$0.key] ?? []).isEmpty } ?? false
                    let phonyWar = (polAlive || (c.isHistoricalRoute && !c.firedEvents.contains("fall_gelb_1940") && c.worldDay < 165))
                    if phonyWar, let ger = enemyBySpec["germany"], (invaders[ger] ?? 0) <= 0 && lost.isEmpty {
                        holdOnlyEnemies.insert(ger)
                    }
                }
            } else if c.scenarioId == "ww1_1914" && mySpec == "germany" {
                if let bel = enemyBySpec["belgium"], !(c.ownedBy[bel] ?? []).isEmpty {
                    primaryForcedEnemy = bel
                    if let rus = enemyBySpec["russia"], (invaders[rus] ?? 0) <= 0, (lostByEnemy[rus] ?? 0) == 0 { holdOnlyEnemies.insert(rus) }
                }
            } else if (c.scenarioId == "china_1931" || c.scenarioId == "ww2_asia_1941") && mySpec == "japan" {
                let manchukuoFormed = c.firedEvents.contains("manchukuo_1932") || c.firedEvents.contains("songhu_1937") || c.firedEvents.contains("marco_polo_1937")
                if !manchukuoFormed, let ne = enemyBySpec["northeast"], !(c.ownedBy[ne] ?? []).isEmpty {
                    primaryForcedEnemy = ne
                } else if let roc = enemyBySpec["roc"], !(c.ownedBy[roc] ?? []).isEmpty {
                    // v18.0.0/v38.5.4：伪满建成或全面抗战爆发后，日军立即将主攻重心直指国民政府（华北/沪宁战区），不再被关内东北残部牵制！
                    primaryForcedEnemy = roc
                } else if let ne = enemyBySpec["northeast"], !(c.ownedBy[ne] ?? []).isEmpty {
                    primaryForcedEnemy = ne
                }
            }
        }

        func strength(_ n: String) -> Double { c.strength[n] ?? 0 }
        func standing(_ n: String) -> Double {
            if n == primaryForcedEnemy { return 1_000_000_000.0 }
            if holdOnlyEnemies.contains(n) { return -1_000_000_000.0 }
            let commitScore = committed[n] ?? 0
            let invadeScore = (invaders[n] ?? 0) * 1.65
            let lostScore = Double(lostByEnemy[n] ?? 0) * average * 0.55
            let capScore = capitalThreatByEnemy.contains(n) ? average * 1.25 : 0
            // 逐个击破偏好：本土未遭重创时，更倾向集中拳头先拔除相对薄弱或州数较少的陆路敌国，快速收拢战线！
            let provsN = Double(max(1, (c.ownedBy[n] ?? []).count))
            let knockoutBonus = (!homeCrisis && !overseasSet.contains(n)) ? max(0.0, (24.0 - provsN) * average * 0.22) : 0.0
            // v21.0.0（M2-03）濒溃敌国收尾锁定：敌国仅剩 ≤3 州时坚决集火清盘，避免多线来回摇摆导致残血国久拖不决。
            let finishOffBonus = (c.unitKindsEnabled && !homeCrisis && !overseasSet.contains(n) && provsN <= 3.0) ? (average * 2.4) : 0.0
            // v38.4.6 马奇诺级超级要塞战线规避：若与该敌国接壤的前线全线为 Lv.6+ 超级要塞，且存在其他低防陆路敌国（如波兰/低地三国），
            // 优先集中主力先扫平薄弱侧翼打开绕行通道，不要全军硬撞马奇诺防线！
            var fortWallPenalty = 0.0
            if c.unitKindsEnabled && !overseasSet.contains(n), let frontProvs = frontier[n], !frontProvs.isEmpty {
                let minFrontDef = frontProvs.reduce(Double.infinity) { acc, pi in
                    min(acc, c.provDefense.indices.contains(pi) ? c.provDefense[pi] : 1.0)
                }
                if minFrontDef >= 5.5 {
                    let hasSoftOtherLandFront = frontier.keys.contains { other in
                        guard other != n, !overseasSet.contains(other), let oFront = frontier[other], !oFront.isEmpty else { return false }
                        return oFront.contains { pi in (c.provDefense.indices.contains(pi) ? c.provDefense[pi] : 1.0) < 4.5 }
                    }
                    if hasSoftOtherLandFront {
                        fortWallPenalty = average * (1.8 + min(2.0, (minFrontDef - 5.0) * 0.45))
                    }
                }
            }
            return commitScore + invadeScore + lostScore + capScore + knockoutBonus + finishOffBonus - fortWallPenalty - strength(n) * 0.48
        }
        let order = frontier.keys.sorted { x, y in standing(x) != standing(y) ? standing(x) > standing(y) : x < y }

        // 分守：覆盖都城 + 战略要城工业大港（#080 绝不唱空城计）+ 多线次要战线与马奇诺/齐格菲式连续防线
        var hold = [WarCouncil.Post]()
        let needCapGuard = hasLandFront ? (forces.count >= 2) : (forces.count >= 4)
        if needCapGuard, let cp = capital, !invadedSet.contains(cp) {
            hold.append(post(cp, need: max(average, mine * (hasLandFront ? 0.12 : 0.08)), mustHold: true))
        }
        if c.unitKindsEnabled && forces.count >= 3 {
            let keyOwned = owned.filter { $0 != capital && !invadedSet.contains($0) && c.strategicMustHold.contains($0) }
            for kp in keyOwned.prefix(2) where !hold.contains(where: { $0.province == kp }) {
                hold.append(post(kp, need: max(average * 0.85, mine * 0.09), mustHold: true))
            }
        }
        if forces.count >= 3 || (forces.count >= 2 && !holdOnlyEnemies.isEmpty) {
            let manned = Set(forces.compactMap(\.target))
            let others = contact.keys.filter { ($0 != order.first || holdOnlyEnemies.contains($0)) && !c.hasAccess(nation, $0) }.sorted { x, y in
                let hx = holdOnlyEnemies.contains(x), hy = holdOnlyEnemies.contains(y)
                if hx != hy { return hx }
                let wx = enemySet.contains(x), wy = enemySet.contains(y)
                if wx != wy { return wx }
                return strength(x) != strength(y) ? strength(x) > strength(y) : x < y
            }
            for other in others {
                let atWar = enemySet.contains(other), power = strength(other)
                let forcedHold = holdOnlyEnemies.contains(other)
                if !atWar && !forcedHold && power < mine * 0.2 { continue }
                let total = forcedHold ? max(power * 0.65, mine * 0.30) : (atWar ? power * 0.55 : min(power, mine) * 0.22)
                let holdCap = forcedHold ? 5 : (atWar ? 3 : 1)
                let posts = (contact[other] ?? [:]).sorted { x, y in
                    let mx = manned.contains(x.key), my = manned.contains(y.key)
                    if mx != my { return mx }
                    return x.value != y.value ? x.value > y.value : x.key < y.key
                }.prefix(holdCap)
                for (p, _) in posts where !hold.contains(where: { $0.province == p }) && !invadedSet.contains(p) {
                    hold.append(post(p, need: max(total / Double(max(1, posts.count)), average * 0.65), mustHold: forcedHold))
                }
            }
        }

        // 进军：含大战略「绕堡迂回、钳形合围、断颈截断与逐个击破」评分
        var attack = [WarCouncil.Post]()
        var rally = [Int: Int]()
        let freeTroops = forces.reduce(0.0) { $0 + ($1.movable ? $1.troops : 0) }
        let offensiveOrder = order.filter { !holdOnlyEnemies.contains($0) }
        for (k, enemy) in offensiveOrder.enumerated() {
            // 多线作战集中优势：若首要陆路战线正在激战且我军总兵力不足对手总和的 1.5 倍，则次要陆路战线转入防守（由 hold 接管），绝不分兵两线送死！
            if k >= 1 && !overseasSet.contains(enemy) && primaryForcedEnemy == nil {
                let primaryStr = offensiveOrder.first.map { strength($0) } ?? 0
                if mine < (primaryStr + strength(enemy)) * 1.35 && forces.count < 14 {
                    continue
                }
            }
            let list = frontier[enemy] ?? []
            let bound = forces.filter { f in f.target.map { $0 >= 0 && $0 < pCount && c.provControllers[$0] == enemy } ?? false }
            let host = bound.isEmpty ? forces : bound
            var weight = 0.0, sumX = 0.0, sumY = 0.0
            for f in host { weight += f.troops; sumX += f.x * f.troops; sumY += f.y * f.troops }
            let cx: Double = sumX / max(1, weight), cy: Double = sumY / max(1, weight)
            let enemyCapitalIdx = c.capitalByNation[enemy]
            let heart = enemyCapitalIdx.map { center($0) }
            let targeted = Set(bound.compactMap(\.target))
            let fastShare = Double(mySnaps.filter(\.isFast).count) / Double(max(1, mySnaps.count))
            let hasLowFortBreach = list.contains { pi in
                (c.provDefense.indices.contains(pi) ? c.provDefense[pi] : 1.0) < 4.5
            }
            let hasOtherSoftLandEnemy = offensiveOrder.contains { other in
                guard other != enemy, !overseasSet.contains(other), let oList = frontier[other] else { return false }
                return oList.contains { pi in (c.provDefense.indices.contains(pi) ? c.provDefense[pi] : 1.0) < 4.5 }
            }
            let myBreach = c.theaterBreach[nation]
            let myPinches = c.theaterPinches[nation] ?? []
            let mySuperForts = c.theaterSuperForts[nation] ?? []
            func value(_ p: Int) -> Double {
                let at = center(p)
                let pid = c.provIds[p]
                var v = jsHypot(at.x - cx, at.y - cy)
                if let heart { v += 0.7 * jsHypot(at.x - heart.x, at.y - heart.y) }
                if p == enemyCapitalIdx { v -= 155 * focusW }
                // v38.5.9 战区三层指挥全面接管实战方向：主突薄弱翼侧 + 钳形合围断颈 + 绕开马奇诺级超级要塞
                if c.unitKindsEnabled {
                    if p == myBreach { v -= (135.0 + fastShare * 48.0) * focusW }
                    if myPinches.contains(p) { v -= 110.0 * focusW }
                    if mySuperForts.contains(p) && p != enemyCapitalIdx && (hasLowFortBreach || hasOtherSoftLandEnemy) {
                        v += (240.0 + fastShare * 110.0) * max(0.8, focusW)
                    }
                }
                if let prog = ourSiegeOnEnemy[pid], prog > 0.05 { v -= (90 + prog * 65) * focusW }
                if foes(p) <= 0 { v -= 62 * focusW }
                if targeted.contains(p) { v -= 60 * max(0.5, focusW) }
                if c.protrudingFlags[p] { v -= 42 * focusW }
                if c.provLegalOwners[p] == nation { v -= 55 * max(0.7, focusW) }
                // v38.4.6 深度要塞绕行评估（终结德军强撞马奇诺）：
                // - 中等工事 (2.5..4.5) 适度规避；
                // - 马奇诺级高防要塞 (>= 4.5) 在存在低防突破口或可绕道侧翼时施加重罚（装甲/快反部队加倍惩罚），引导主力走平原翼侧/低地阿登迂回！
                let defLv = c.provDefense.indices.contains(p) ? c.provDefense[p] : 1.0
                if defLv >= 4.5 && p != enemyCapitalIdx {
                    let bypassScale = (hasLowFortBreach || hasOtherSoftLandEnemy) ? 2.85 : 1.35
                    v += (defLv - 2.0) * (95.0 + fastShare * 90.0) * bypassScale * max(0.7, focusW)
                } else if defLv >= 2.5 && p != enemyCapitalIdx {
                    v += (defLv - 1.5) * (58.0 + fastShare * 45.0) * max(0.6, focusW)
                }
                if c.provMountain.indices.contains(p) && c.provMountain[p] && p != enemyCapitalIdx {
                    v += (32.0 + fastShare * 40.0) * max(0.6, focusW)
                }
                var ourAdj = 0, enemyAdj = 0
                var pinchesPocket = false
                for qi in c.provNeighbors[p] {
                    let ctrl = c.provControllers[qi]
                    if ctrl == nation { ourAdj += 1 }
                    else if ctrl == enemy {
                        enemyAdj += 1
                        // v16.7.0 钳形合围判定：若拿下 p 后邻接的敌州 qi 仅剩 ≤1 条敌方退路且内有敌军，则优先斩断颈部合围歼敌！
                        if !pinchesPocket && foes(qi) > 0 {
                            var qiEnemyLinks = 0
                            for rqi in c.provNeighbors[qi] where rqi != p && c.provControllers[rqi] == enemy {
                                qiEnemyLinks += 1
                            }
                            if qiEnemyLinks <= 1 { pinchesPocket = true }
                        }
                    }
                }
                if ourAdj >= 2 && enemyAdj <= 1 { v -= 58 * focusW }
                if ourAdj >= 3 { v -= 32 * focusW }
                if pinchesPocket && ourAdj >= 2 { v -= 82 * focusW }
                // v21.0.0（M2-03）防单州蛇形冒进：避免孤军顶着敌军强行楔入三面受敌的窄突出部（空城或敌都除外），保持连续稳健战线。
                if c.unitKindsEnabled && ourAdj == 1 && enemyAdj >= 3 && p != enemyCapitalIdx && foes(p) > 0 {
                    v += 36 * focusW
                }
                v -= 42 * min(2.5, (c.people[pid] ?? 0) / c.meanPopulation) * max(0.6, focusW)
                if blunder > 1 {
                    let h = Opening.hash("\(c.seed)|iq|\(nation)|\(blunderDayBucket)|\(p)")
                    v += (Double(h % 200) / 100.0 - 1.0) * blunder
                }
                return v
            }
            let sorted = list.map { (p: $0, v: value($0)) }.sorted { x, y in x.v != y.v ? x.v < y.v : x.p < y.p }
            let isOverseasFront = overseasSet.contains(enemy)
            // v17.4.0 多线动态均衡分配（#082）：兵力充足时次要战线保留足够突击纵队，避免全军扎堆单线
            let frontCols = isOverseasFront
                ? max(2, min(6, (forces.count + 1) / 2))
                : (k == 0 ? columns : (forces.count >= 6 ? max(2, columns / 2) : max(1, columns / 3)))
            // v17.4.0 两栖登陆战前港口集结（#081）：跨海远征优先以距离滩头最近的己方海港为登船集结区
            let embarkPortIdx: Int? = isOverseasFront ? c.ports.compactMap { port -> (idx: Int, d: Double)? in
                guard let idx = c.provinceAt[port.provinceId], idx >= 0 && idx < pCount, c.provControllers[idx] == nation, foes(idx) == 0 else { return nil }
                let targetRef: (x: Double, y: Double) = sorted.first.map { center($0.p) } ?? (x: cx, y: cy)
                return (idx, jsHypot(port.center.x - targetRef.x, port.center.y - targetRef.y))
            }.min(by: { $0.d < $1.d })?.idx : nil
            for item in sorted.prefix(frontCols) {
                var nearby = 0.0
                for qi in c.provNeighbors[item.p] where enemySet.contains(c.provControllers[qi]) { nearby += foes(qi) }
                let defLv = c.provDefense.indices.contains(item.p) ? c.provDefense[item.p] : 1.0
                // v38.4.6 严禁主力强撞马奇诺级超级要塞：当存在无超级要塞的突破口或他线软肋时，跳过正面强攻 Lv.6+ 超级要塞，留待 hold 驻防牵制！
                if c.unitKindsEnabled && !isOverseasFront && defLv >= 6.0 && item.p != enemyCapitalIdx && (hasLowFortBreach || hasOtherSoftLandEnemy) {
                    continue
                }
                let fortScale = defLv > 1.5 ? (1.0 + min(1.6, (defLv - 1.0) * 0.28)) : 1.0
                let oddsScale = ((iq?.tier ?? 0) >= 1 ? 1.55 : ((iq?.tier ?? 0) <= -1 ? 1.05 : 1.40)) * fortScale
                let need = max((foes(item.p) + nearby * 0.5) * (isOverseasFront ? 1.65 : oddsScale), isOverseasFront ? max(siege * 1.6, mine * 0.28) : siege * min(1.8, fortScale))
                let skipLimit = (iq?.tier ?? 0) <= -2 ? 2.4 : 1.1
                if need > max(freeTroops, mine * 0.5) * skipLimit && !attack.isEmpty { continue }
                attack.append(post(item.p, need: need))
                if isOverseasFront, let portIdx = embarkPortIdx {
                    rally[item.p] = portIdx
                } else if !isOverseasFront, landEdges.indices.contains(item.p) {
                    // 优先沿用已有部队针对同一目标的安全集结地，禁止随全军质心漂移来回换点。
                    var existingRally = -1
                    for f in forces where f.movable && f.pledged && f.target == item.p {
                        if let rp = f.rallyPost, landEdges[item.p].contains(rp),
                           c.provControllers[rp] == nation, foes(rp) == 0 {
                            if existingRally < 0 || rp < existingRally { existingRally = rp }
                        }
                    }
                    if existingRally >= 0 {
                        rally[item.p] = existingRally
                    } else {
                        var best = -1, bestDistance = Double.infinity
                        for qi in landEdges[item.p] where c.provControllers[qi] == nation && foes(qi) == 0 {
                            let at = center(qi)
                            let d: Double = jsHypot(at.x - cx, at.y - cy)
                            if d < bestDistance || (d == bestDistance && qi < best) { bestDistance = d; best = qi }
                        }
                        if best >= 0 { rally[item.p] = best }
                    }
                }
            }
        }
        let allHoldMode = attack.isEmpty && !holdOnlyEnemies.isEmpty
        let holdBudget = allHoldMode ? mine : (hasLandFront ? (mine * ((iq?.tier ?? 0) >= 1 ? 0.28 : 0.34)) : (mine * 0.14))
        let routes: ((WarCouncil.Post, [WarCouncil.Force]) -> [String: Double])? = c.unitKindsEnabled ? { post, free in
            reliefCosts(nation: nation, enemies: enemySet, context: c, post: post, forces: free)
        } : nil
        var friendlySupport = [Int: Double]()
        if c.unitKindsEnabled {
            let manualUnits = mySnaps.compactMap { v -> ManualHandoffPolicy.ManualUnit? in
                guard v.manual else { return nil }
                return .init(id: v.id, troops: v.troops, province: v.provinceIndex, destination: v.ordered,
                             still: v.still, retreating: v.retreating, reorganizing: v.reorganizing,
                             atSea: v.provinceIndex == nil && !v.still)
            }
            friendlySupport = ManualHandoffPolicy.tallyAlliedPresence(manualUnits: manualUnits)
        }
        var duties = WarCouncil.assign(forces: forces, defend: defend, hold: hold, holdBudget: holdBudget,
                                       attack: attack, reliefCosts: routes, restAt: restAt,
                                       rallyGoals: c.unitKindsEnabled ? Set(rally.keys) : [], friendlySupport: friendlySupport)
        // v17.1.0 补给与士气休整意识：断粮（<26）或士气崩低（<26）的非交战主力暂停无脑冲锋，主动退回最近己方安全州休整补给！
        if c.unitKindsEnabled && !capitalInvaded && !owned.isEmpty {
            let safeFriendly = owned.filter { foes($0) <= 0 }
            if !safeFriendly.isEmpty {
                let snapById = Dictionary(uniqueKeysWithValues: mySnaps.map { ($0.id, $0) })
                for (aid, duty) in duties {
                    guard case .attack = duty, let snap = snapById[aid], !snap.fighting else { continue }
                    if WarCouncil.restReasonWithHysteresis(
                        morale: snap.morale, supplies: snap.supplies, troopRatio: snap.troopRatio,
                        retreatMorale: floors.morale, retreatTroopFloor: floors.troopRatio, wasResting: snap.resting
                    ) != nil {
                        // The entire friendly province is a supply source. A nearer
                        // province centre across a waterway is no reason to leave it.
                        if let local = snap.provinceIndex, snap.provinceController == nation, foes(local) == 0 {
                            duties[aid] = .hold(local)
                            continue
                        }
                        if let fallback = safeFriendly.min(by: { a, b in
                            let ca = center(a), cb = center(b)
                            return jsHypot(ca.x - snap.x, ca.y - snap.y) < jsHypot(cb.x - snap.x, cb.y - snap.y)
                        }) {
                            duties[aid] = .hold(fallback)
                        }
                    }
                }
            }
        }
        return WarCouncil.muster(duties, forces: forces, attack: attack, rally: rally, patience: min(5.0, iq?.musterPatience ?? 5.0), bypassDominant: true, friendlySupport: friendlySupport)
    }
}
