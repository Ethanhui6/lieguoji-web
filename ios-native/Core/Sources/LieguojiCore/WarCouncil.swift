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
        public init(id: String, troops: Double, x: Double, y: Double, feature: Int, target: Int?, movable: Bool,
                    province: Int? = nil, still: Bool = true, pledged: Bool = false, waited: Double = 0) {
            self.id = id; self.troops = troops; self.x = x; self.y = y; self.feature = feature; self.target = target; self.movable = movable
            self.province = province; self.still = still; self.pledged = pledged; self.waited = waited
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
    public static func muster(_ duties: [String: Duty], forces: [Force], attack: [Post], rally: [Int: Int], patience: Double = 15, bypassDominant: Bool = false) -> [String: Duty] {
        var out = duties
        var columns = [Int: [Force]]()
        for f in forces {
            if let duty = duties[f.id], case .attack(let p) = duty { columns[p, default: []].append(f) }
        }
        for post in attack {
            guard let at = rally[post.province], let column = columns[post.province], column.count > 1 else { continue }
            var ready = 0.0, total = 0.0, waited = 0.0
            for f in column {
                total += f.troops
                let marching = !f.movable || (f.target == post.province && !f.pledged)
                let gathered = f.province == at && f.still
                if marching || gathered { ready += f.troops }
                if f.pledged { waited = max(waited, f.waited) }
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

    static func distance(_ f: Force, _ p: Post) -> Double {
        let dx = f.x - p.x, dy = f.y - p.y
        guard dx.isFinite && dy.isFinite else { return 1e9 }
        let straight = (dx * dx + dy * dy).squareRoot()
        // Over water is a long way round, however close it looks.
        return f.feature == p.feature ? straight : straight * 3
    }

    /// Fills the posts in order: the armies already bound for a post count first (up to what it needs),
    /// then the nearest free armies. Whatever is left joins the nearest attack.
    public static func assign(forces: [Force], defend: [Post], hold: [Post], holdBudget: Double, attack: [Post]) -> [String: Duty] {
        var duties = [String: Duty]()
        var free = forces.sorted { $0.id < $1.id }

        func fill(_ post: Post, budget: inout Double, make: (Int) -> Duty) {
            // Decide whether this post can be relieved before committing any marching armies.
            // Counting them first left an outmatched column assigned even when this check refused
            // the relief. Armies already engaged at the post keep their orders; they cannot leave.
            let committed = free.filter { !$0.movable && $0.target == post.province }
            let reachable = free.reduce(0.0) { sum, f in
                sum + (f.movable || f.target == post.province ? f.troops : 0)
            }
            if !post.mustHold && reachable < post.need * 0.5 {
                for f in committed { duties[f.id] = make(post.province) }
                let engaged = Set(committed.map(\.id))
                free.removeAll { engaged.contains($0.id) }
                return
            }
            var have = 0.0
            var rest = [Force]()
            for f in free {
                if f.target == post.province && have < post.need { have += f.troops; duties[f.id] = make(post.province) }
                else { rest.append(f) }
            }
            free = rest
            while have < post.need && budget > 0 {
                var best = -1, bestDistance = Double.infinity
                for (i, f) in free.enumerated() where f.movable {
                    let d = distance(f, post)
                    if d < bestDistance { bestDistance = d; best = i }
                }
                if best < 0 { return }
                let f = free.remove(at: best)
                have += f.troops; budget -= f.troops
                duties[f.id] = make(post.province)
            }
        }

        var open = Double.infinity
        var assignedTroops = [Int: Double]()
        func track(_ post: Post, budget: inout Double, make: (Int) -> Duty) {
            let beforeCount = duties.count
            fill(post, budget: &budget, make: make)
            if duties.count > beforeCount {
                var sum = 0.0
                for f in forces where duties[f.id] == make(post.province) { sum += f.troops }
                assignedTroops[post.province] = sum
            }
        }
        for post in defend { fill(post, budget: &open) { .defend($0) } }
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
        let provCenters: [(x: Double, y: Double)]
        let provNeighbors: [[Int]]
        let protrudingFlags: [Bool]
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
        let soa: WorldSoA
        let ports: [Naval.Port]
        let portPidSet: Set<String>
        let seed: String
        let blunderDayBucket: Int
        let unitKindsEnabled: Bool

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
            nationsForIQ: Set<String>
        ) -> CouncilContext {
            let pCount = provinces.count
            let g = bridge.graph
            let state = r.armyAutonomy
            let nowTick = r.clock.tick.asNumber

            var provIds = [String]()
            var provControllers = [String]()
            var provLegalOwners = [String?]()
            var provCenters = [(x: Double, y: Double)]()
            var provNeighbors = [[Int]]()
            var protrudingFlags = [Bool]()
            provIds.reserveCapacity(pCount)
            provControllers.reserveCapacity(pCount)
            provLegalOwners.reserveCapacity(pCount)
            provCenters.reserveCapacity(pCount)
            provNeighbors.reserveCapacity(pCount)
            protrudingFlags.reserveCapacity(pCount)

            for i in 0..<pCount {
                let p = provinces[i]
                provIds.append(p.id.asString)
                provControllers.append(p.controller.asString)
                provLegalOwners.append(p.legalOwner.optionalString)
                let cx = p.center.x.asNumber, cy = p.center.y.asNumber
                provCenters.append((cx.isFinite ? cx : 0, cy.isFinite ? cy : 0))
                var nbs = [Int]()
                for q in p.neighbors.asArray {
                    if let qi = provinceAt[q.asString], qi >= 0 && qi < pCount { nbs.append(qi) }
                }
                provNeighbors.append(nbs)
                protrudingFlags.append(CombatReader.protruding(r, i))
            }

            var presentTroopsByProv = [[String: Double]](repeating: [:], count: pCount)
            var forcesOf = [String: [CouncilForceSnap]]()
            var strength = [String: Double]()
            for v in space {
                let a = v.army, id = a.id.asString, nid = a.nationId.asString
                let rawTroops = a.troops.asNumber
                let troops = rawTroops.isFinite ? max(0.0, rawTroops) : 0.0
                strength[nid, default: 0] += troops
                let pIdx = v.province.flatMap { provinceAt[$0.id.asString] }
                let retreating = a.status.asString == "retreating"
                if let pIdx, pIdx >= 0 && pIdx < pCount && !retreating {
                    presentTroopsByProv[pIdx][nid, default: 0] += troops
                }
                let at = g.location(bridge.travel(v.travel)).point
                let row = state.armies[id]
                let pledge = row.pledge.optionalString.flatMap { provinceAt[$0] }
                let ordered = row.targetId.optionalString.flatMap { provinceAt[$0] }
                let rawWaited = row.pledgeTick.optionalNumber.map { (nowTick - $0) / 120.0 } ?? 0.0
                let snap = CouncilForceSnap(
                    id: id,
                    nation: nid,
                    troops: troops,
                    x: at.x.isFinite ? at.x : 0,
                    y: at.y.isFinite ? at.y : 0,
                    cell: v.cell,
                    provinceIndex: pIdx,
                    provinceController: pIdx.map { provControllers[$0] },
                    manual: manual.contains(id),
                    retreating: retreating,
                    reorganizing: !r.reorganization.active[id].isNull,
                    fighting: held.contains(Daily.key("army", id)) || a.status.asString == "fighting",
                    still: v.travel.status.asString != "moving",
                    pledge: pledge,
                    ordered: ordered,
                    waited: rawWaited.isFinite ? max(0, rawWaited) : 0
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

            // 单次扫描构建各国首都州索引（消除 warPlan 内多次遍历 r.world.cities）
            var cityProvById = [String: Int]()
            for city in r.world.cities.asArray {
                if let cid = city.id.optionalString, let pid = city.provinceId.optionalString, let idx = provinceAt[pid] {
                    cityProvById[cid] = idx
                }
            }
            var capitalByNation = [String: Int]()
            for n in r.world.nations.asArray {
                let nid = n.id.asString
                if let cid = n.capitalId.optionalString, let idx = cityProvById[cid] {
                    capitalByNation[nid] = idx
                }
            }

            var iqByNation = [String: Regimes.TacticalIQ]()
            if UnitKinds.enabled {
                for nid in nationsForIQ {
                    iqByNation[nid] = Regimes.tacticalIQ(r, nation: nid)
                }
            }

            let ports = Naval.sea?.ports ?? []
            let portPidSet = Set(ports.map(\.provinceId))

            return CouncilContext(
                provIds: provIds,
                provControllers: provControllers,
                provLegalOwners: provLegalOwners,
                provCenters: provCenters,
                provNeighbors: provNeighbors,
                protrudingFlags: protrudingFlags,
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
                soa: WorldSoA(r),
                ports: ports,
                portPidSet: portPidSet,
                seed: r.world.custom.seed.asString,
                blunderDayBucket: r.world.day.asInt / 10,
                unitKindsEnabled: UnitKinds.enabled
            )
        }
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

        var forces = [WarCouncil.Force]()
        forces.reserveCapacity(mySnaps.count)
        for v in mySnaps {
            if v.manual || v.retreating || v.reorganizing { continue }
            let inEnemyLand = v.provinceController.map { enemySet.contains($0) } ?? false
            let feat = c.geo.cellFeature.indices.contains(v.cell) ? c.geo.cellFeature[v.cell] : -1
            forces.append(WarCouncil.Force(id: v.id, troops: v.troops, x: v.x, y: v.y, feature: feat, target: v.pledge ?? v.ordered,
                                           movable: (!inEnemyLand || homeCrisis) && !v.fighting,
                                           province: v.provinceIndex, still: v.still, pledged: v.pledge != nil, waited: v.waited))
        }
        guard !forces.isEmpty else { return [:] }
        let mine = forces.reduce(0.0) { $0 + $1.troops }, average = mine / Double(forces.count)

        func post(_ p: Int, need: Double, mustHold: Bool = false) -> WarCouncil.Post {
            let at = center(p)
            let pid = (p >= 0 && p < pCount) ? c.provIds[p] : ""
            return WarCouncil.Post(province: p, x: at.x, y: at.y, feature: c.geo.provinceFeature[pid] ?? -1, need: need, mustHold: mustHold)
        }

        var enemySiegeOnUs = [String: Double]()
        var ourSiegeOnEnemy = [String: Double]()
        for sg in c.sieges {
            if sg.controller == nation {
                enemySiegeOnUs[sg.provinceId] = max(enemySiegeOnUs[sg.provinceId] ?? 0, sg.prog)
            } else if enemySet.contains(sg.controller) {
                ourSiegeOnEnemy[sg.provinceId] = max(ourSiegeOnEnemy[sg.provinceId] ?? 0, sg.prog)
            }
        }

        // 守土: land an enemy stands on or has taken from us (都城 > 危城围困 > 重兵来犯).
        let invaded = owned.filter { foes($0) > 0 }
        let invadedSet = Set(invaded)
        let ranked = invaded.map { (p: $0, foes: foes($0), siege: enemySiegeOnUs[c.provIds[$0]] ?? 0) }.sorted { x, y in
            if (x.p == capital) != (y.p == capital) { return x.p == capital }
            let xUrgent = x.siege >= 0.35, yUrgent = y.siege >= 0.35
            if xUrgent != yUrgent { return xUrgent }
            if xUrgent && abs(x.siege - y.siege) > 0.1 { return x.siege > y.siege }
            return x.foes != y.foes ? x.foes > y.foes : x.p < y.p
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
        let lost = (0..<pCount).filter { c.provLegalOwners[$0] == nation && enemySet.contains(c.provControllers[$0]) && !invadedSet.contains($0) }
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
        for p in owned {
            let borderList: [Int] = CombatReader.borders.indices.contains(p) ? CombatReader.borders[p] : c.provNeighbors[p]
            var localSeen = Set<Int>()
            for q in borderList where q >= 0 && q < pCount && localSeen.insert(q).inserted {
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
                return c.soa.hasAccess(nation, c.provControllers[idx])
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
        func strength(_ n: String) -> Double { c.strength[n] ?? 0 }
        func standing(_ n: String) -> Double {
            let commitScore = committed[n] ?? 0
            let invadeScore = (invaders[n] ?? 0) * 1.65
            let lostScore = Double(lostByEnemy[n] ?? 0) * average * 0.55
            let capScore = capitalThreatByEnemy.contains(n) ? average * 1.25 : 0
            return commitScore + invadeScore + lostScore + capScore - strength(n) * 0.45
        }
        let order = frontier.keys.sorted { x, y in standing(x) != standing(y) ? standing(x) > standing(y) : x < y }

        // 分守
        var hold = [WarCouncil.Post]()
        let needCapGuard = hasLandFront ? (forces.count >= 2) : (forces.count >= 4)
        if needCapGuard, let cp = capital, !invadedSet.contains(cp) {
            hold.append(post(cp, need: max(average, mine * (hasLandFront ? 0.12 : 0.08)), mustHold: true))
        }
        if forces.count >= 3 {
            let manned = Set(forces.compactMap(\.target))
            let others = contact.keys.filter { $0 != order.first && !c.soa.hasAccess(nation, $0) }.sorted { x, y in
                let wx = enemySet.contains(x), wy = enemySet.contains(y)
                if wx != wy { return wx }
                return strength(x) != strength(y) ? strength(x) > strength(y) : x < y
            }
            for other in others {
                let atWar = enemySet.contains(other), power = strength(other)
                if !atWar && power < mine * 0.2 { continue }
                let total = atWar ? power * 0.5 : min(power, mine) * 0.2
                let posts = (contact[other] ?? [:]).sorted { x, y in
                    let mx = manned.contains(x.key), my = manned.contains(y.key)
                    if mx != my { return mx }
                    return x.value != y.value ? x.value > y.value : x.key < y.key
                }.prefix(atWar ? 2 : 1)
                for (p, _) in posts where !hold.contains(where: { $0.province == p }) && !invadedSet.contains(p) {
                    hold.append(post(p, need: max(total / Double(max(1, posts.count)), average * 0.6)))
                }
            }
        }

        // 进军：含大战略「钳形合围与断颈截断」评分
        var attack = [WarCouncil.Post]()
        var rally = [Int: Int]()
        let freeTroops = forces.reduce(0.0) { $0 + ($1.movable ? $1.troops : 0) }
        for (k, enemy) in order.enumerated() {
            let list = frontier[enemy] ?? []
            let bound = forces.filter { f in f.target.map { $0 >= 0 && $0 < pCount && c.provControllers[$0] == enemy } ?? false }
            let host = bound.isEmpty ? forces : bound
            var weight = 0.0, sumX = 0.0, sumY = 0.0
            for f in host { weight += f.troops; sumX += f.x * f.troops; sumY += f.y * f.troops }
            let cx: Double = sumX / max(1, weight), cy: Double = sumY / max(1, weight)
            let enemyCapitalIdx = c.capitalByNation[enemy]
            let heart = enemyCapitalIdx.map { center($0) }
            let targeted = Set(bound.compactMap(\.target))
            func value(_ p: Int) -> Double {
                let at = center(p)
                let pid = c.provIds[p]
                var v = jsHypot(at.x - cx, at.y - cy)
                if let heart { v += 0.7 * jsHypot(at.x - heart.x, at.y - heart.y) }
                if p == enemyCapitalIdx { v -= 140 * focusW }
                if let prog = ourSiegeOnEnemy[pid], prog > 0.05 { v -= (85 + prog * 60) * focusW }
                if foes(p) <= 0 { v -= 55 * focusW }
                if targeted.contains(p) { v -= 60 * max(0.5, focusW) }
                if c.protrudingFlags[p] { v -= 35 * focusW }
                if c.provLegalOwners[p] == nation { v -= 52 * max(0.7, focusW) }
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
                if ourAdj >= 2 && enemyAdj <= 1 { v -= 54 * focusW }
                if ourAdj >= 3 { v -= 28 * focusW }
                if pinchesPocket && ourAdj >= 2 { v -= 72 * focusW }
                v -= 40 * min(2.5, (c.people[pid] ?? 0) / c.meanPopulation) * max(0.6, focusW)
                if blunder > 1 {
                    let h = Opening.hash("\(c.seed)|iq|\(nation)|\(blunderDayBucket)|\(p)")
                    v += (Double(h % 200) / 100.0 - 1.0) * blunder
                }
                return v
            }
            let sorted = list.map { (p: $0, v: value($0)) }.sorted { x, y in x.v != y.v ? x.v < y.v : x.p < y.p }
            let isOverseasFront = overseasSet.contains(enemy)
            let frontCols = isOverseasFront ? max(2, min(6, (forces.count + 1) / 2)) : (k == 0 ? columns : max(1, columns / 2))
            for item in sorted.prefix(frontCols) {
                var nearby = 0.0
                for qi in c.provNeighbors[item.p] where enemySet.contains(c.provControllers[qi]) { nearby += foes(qi) }
                let oddsScale = (iq?.tier ?? 0) >= 1 ? 1.55 : ((iq?.tier ?? 0) <= -1 ? 1.05 : 1.40)
                let need = max((foes(item.p) + nearby * 0.5) * (isOverseasFront ? 1.65 : oddsScale), isOverseasFront ? max(siege * 1.6, mine * 0.28) : siege)
                let skipLimit = (iq?.tier ?? 0) <= -2 ? 2.4 : 1.1
                if need > max(freeTroops, mine * 0.5) * skipLimit && !attack.isEmpty { continue }
                attack.append(post(item.p, need: need))
                if !isOverseasFront {
                    var best = -1, bestDistance = Double.infinity
                    for qi in c.provNeighbors[item.p] where c.provControllers[qi] == nation && foes(qi) == 0 {
                        let at = center(qi)
                        let d: Double = jsHypot(at.x - cx, at.y - cy)
                        if d < bestDistance || (d == bestDistance && qi < best) { bestDistance = d; best = qi }
                    }
                    if best >= 0 { rally[item.p] = best }
                }
            }
        }
        let holdBudget = hasLandFront ? (mine * ((iq?.tier ?? 0) >= 1 ? 0.28 : 0.34)) : (mine * 0.14)
        let duties = WarCouncil.assign(forces: forces, defend: defend, hold: hold, holdBudget: holdBudget, attack: attack)
        return WarCouncil.muster(duties, forces: forces, attack: attack, rally: rally, patience: min(5.0, iq?.musterPatience ?? 5.0), bypassDominant: true)
    }
}
