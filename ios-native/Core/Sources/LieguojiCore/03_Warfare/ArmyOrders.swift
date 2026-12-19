import Foundation

/// The per-frame army orders on the run state (civilization47-army-ai issueArmyBatchOrders47 with the
/// original army rules): five calls rotate over the living armies; each chosen army keeps its task,
/// rests, attacks the best regular target, garrisons, or returns home, and every order goes through the
/// same checks as a player command (army-commands47), with its event and position revision.
public enum ArmyOrders {
    private static let invalidEmbarkReason = "陆军无法从无港海岸直接踏海，需经己方海港登船。"
    /// 仅供最多试探四州的调用。前两种返程按州编号破同距，返乡沿用领地原顺序。
    static func nearestHomes(_ owned: [Int], preserveOrder: Bool = false,
                             eligible: (Int) -> Bool = { _ in true }, distance: (Int) -> Double) -> [Int] {
        var best = [(province: Int, distance: Double)]()
        best.reserveCapacity(min(4, owned.count))
        for p in owned where eligible(p) {
            let d = distance(p)
            var position = best.count
            while position > 0 {
                let prev = best[position - 1]
                guard d < prev.distance || (d == prev.distance && !preserveOrder && p < prev.province) else { break }
                position -= 1
            }
            guard position < 4 else { continue }
            if best.count == 4 { best.removeLast() }
            best.insert((p, d), at: position)
        }
        return best.map(\.province)
    }

    /// First try the nearest posts. If they are all cut off, spend the same
    /// four-route budget on another part of the roster at the next review.
    /// The cursor is an index in the owned list, never an unverified destination.
    static func returnPosts(_ owned: [Int], row: JS, cell: Int, distance: (Int) -> Double) -> (posts: [Int], next: Int?) {
        let nearest = nearestHomes(owned, preserveOrder: true, distance: distance)
        guard owned.count > nearest.count else { return (nearest, nil) }
        guard row.fieldString("decision") == "no-route", row.returnFromCell.safeOptionalInt == cell,
              let start = row.returnCursor.safeOptionalInt, owned.indices.contains(start) else { return (nearest, 0) }
        var posts = [Int](), i = start
        while i < owned.count && posts.count < 4 {
            if !nearest.contains(owned[i]) { posts.append(owned[i]) }
            i += 1
        }
        if posts.isEmpty { return (nearest, 0) }
        return (posts, i < owned.count ? i : nil)
    }

    static func clearReturnSearch(_ row: JS) {
        if !row.returnCursor.isNull {
            row.delete("returnCursor")
            row.delete("returnFromCell")
        }
        if !row.strandedTick.isNull { row.delete("strandedTick") }
    }

    static let f = Native.fr
    static let retry = 20
    final class WeakRun { weak var ref: JS?; init(_ r: JS) { self.ref = r } }
    final class WeakBridge { weak var ref: ForceBridge?; init(_ b: ForceBridge) { self.ref = b } }
    private static var warPlanCache: (weakRun: WeakRun, dayBucket: Int, byNation: [String: (sig: String, plan: [String: WarCouncil.Duty])])?
    public static func clearWarPlanCache() {
        warPlanCache = nil
        failedDepartures = nil
        lastResolve = nil
        engagedCache = nil
        embarkPortCache = nil
        traverseTableCache = nil
        seaCompPowerCache = nil
        clearExits()
        cityProvIdxCache = nil
        embarkCache = nil
        portCache = nil
    }
    private static func encodeDuty(_ d: WarCouncil.Duty) -> String {
        switch d {
        case .defend(let p): return "d:\(p)"
        case .hold(let p): return "h:\(p)"
        case .attack(let p): return "a:\(p)"
        case .stage(at: let a, goal: let g): return "s:\(a):\(g)"
        }
    }
    private static func decodeDuty(_ s: String) -> WarCouncil.Duty? {
        let parts = s.split(separator: ":")
        guard parts.count >= 2, let p = Int(parts[1]) else { return nil }
        switch parts[0] {
        case "d": return .defend(p)
        case "h": return .hold(p)
        case "a": return .attack(p)
        case "s":
            guard parts.count >= 3, let g = Int(parts[2]) else { return nil }
            return .stage(at: p, goal: g)
        default: return nil
        }
    }
    private static func restoreWarPlanCache(_ r: JS, dayBucket: Int) -> [String: (sig: String, plan: [String: WarCouncil.Duty])] {
        guard UnitKinds.enabled, !r.regimes.isNull else { return [:] }
        let snap = r.regimes.warPlanSnap
        guard !snap.isNull, snap.bucket.asInt == dayBucket, !snap.nations.isNull else { return [:] }
        var restored = [String: (sig: String, plan: [String: WarCouncil.Duty])]()
        for (nid, entry) in snap.nations.objectEntries {
            guard let sig = entry.sig.optionalString, !entry.plan.isNull else { continue }
            var map = [String: WarCouncil.Duty]()
            for (aid, raw) in entry.plan.objectEntries {
                if let str = raw.optionalString, let duty = decodeDuty(str) {
                    map[aid] = duty
                }
            }
            restored[nid] = (sig, map)
        }
        return restored
    }
    private static func persistWarPlanEntry(_ r: JS, dayBucket: Int, nation: String, sig: String, plan: [String: WarCouncil.Duty]) {
        guard UnitKinds.enabled, !r.regimes.isNull else { return }
        var snap = r.regimes.warPlanSnap
        if snap.isNull || snap.bucket.asInt != dayBucket || snap.nations.isNull {
            snap = JS.object()
            snap.bucket = JS.int(dayBucket)
            snap.nations = JS.object()
            r.regimes.warPlanSnap = snap
        }
        let entry = JS.object()
        entry.sig = JS(sig)
        let pObj = JS.object()
        for aid in plan.keys.sorted() {
            if let duty = plan[aid] { pObj[aid] = JS(encodeDuty(duty)) }
        }
        entry.plan = pObj
        snap.nations[nation] = entry
    }

    /// Only a recorded, continuous land trail can establish the original
    /// bank. Rewind its progress without changing the saved route or goal.
    private static func previousBank(_ old: ArmyTravel, graph g: TravelGraph,
                                     access: [UInt8]) -> ArmyTravel? {
        guard let water = g.lakes, !old.nodes.contains(where: g.isSea),
              !g.isLakePoint(old.origin), old.offset.isFinite, old.offset >= 0 else { return nil }
        for i in 0..<old.leg where g.link(from: old.nodes[i], to: old.nodes[i+1]) == nil { return nil }
        func scaled(_ p: TravelPoint) -> TravelPoint {
            TravelPoint(x: p.x / g.lakeScale, y: p.y / g.lakeScale)
        }
        var cursor = old
        var throughWater = false
        while let leg = g.segment(cursor) {
            guard cursor.offset <= leg.distance,
                  cursor.crossed ? (!leg.local && cursor.offset >= leg.toGate) : cursor.offset <= leg.toGate
            else { return nil }
            let lower = cursor.crossed ? leg.toGate : 0
            let prior = cursor.crossed ? leg.gate : leg.start
            let at = g.location(cursor).point
            if cursor.offset > lower {
                if let t = water.firstDryFraction(from: scaled(at), toward: scaled(prior)) {
                    cursor.offset -= (cursor.offset - lower) * t
                    let bank = g.location(cursor).point
                    guard !g.isLakePoint(bank), throughWater || g.crossesLake(at, bank) else { return nil }
                    return cursor
                }
                throughWater = throughWater || g.crossesLake(at, prior)
            }
            if cursor.crossed {
                let province = Int(g.provinces[leg.a])
                guard province == Int(g.provinces[leg.b]) ||
                        (access.indices.contains(province) && access[province] != 0) else { return nil }
                cursor.crossed = false
                cursor.offset = leg.toGate
            } else {
                guard cursor.leg > 0 else { return nil }
                cursor.leg -= 1
                guard let previous = g.segment(cursor) else { return nil }
                cursor.crossed = true
                cursor.offset = previous.distance
            }
        }
        return nil
    }

    /// Validate the untravelled polyline, not the original start-to-end
    /// chord. Past crossings, ship records and valid current orders stay put.
    static func recoverLakeRoutes(_ r: JS, bridge: ForceBridge) {
        let graph = bridge.graph
        let records = r.armyPositions.records
        var changed = false
        for army in r.world.armies.asArray {
            let id = army.id.asString
            let rec = records[id]
            let blocked = rec.status.optionalString == "blocked"
            guard (blocked || rec.status.optionalString == "moving"), !CarrierTransit.inService(r, id) else { continue }
            let old = bridge.travel(rec)
            guard old.nodes.count == rec.nodes.length, old.nodes.indices.contains(old.leg),
                  let end = old.nodes.last, let segment = graph.segment(old) else { continue }
            var here = graph.location(old)
            let suffix = old.nodes.dropFirst(old.leg)
            guard !graph.isSea(here.cell), !suffix.contains(where: graph.isSea) else { continue }
            let last = old.destination ?? graph.centers[end]
            if blocked {
                guard graph.isLakePoint(here.point) else { continue }
            } else {
                let tailOK = old.leg+1 >= old.nodes.count-1 ||
                    graph.landRouteIsDry(Array(suffix.dropFirst()), origin: segment.end, destination: last)
                guard !tailOK || !graph.remainingLegIsDry(old, segment) else { continue }
            }
            let nation = army.nationId.asString
            let retreat = army.status.optionalString == "retreating"
            let table = cachedTraverseTable(r, nation: nation, anchor: nil, retreat: retreat).table
            let next = rec.clone()
            if graph.isLakePoint(here.point) {
                if rec.origin.x.optionalNumber?.isFinite == true, rec.origin.y.optionalNumber?.isFinite == true,
                   let bank = previousBank(old, graph: graph, access: table) {
                    here = graph.location(bank)
                    bridge.writeProgress(bank, to: next)
                } else if blocked { continue }
            }
            if !graph.isLakePoint(here.point),
               let path = graph.exactPath(from: here.cell, to: end, origin: here.point,
                    destination: last, allowSea: false,
                    canEnterProvince: { table.indices.contains($0) && table[$0] != 0 }, allowTable: table) {
                var fresh = ArmyTravel(origin: here.point, nodes: path.nodes)
                fresh.destination = last
                fresh.status = EncounterGeometry.touching(here.point, last) ? .arrived : .moving
                next.version = JS(2)
                bridge.write(fresh, to: next)
            } else {
                next.status = JS.str("blocked")
            }
            records[id] = next
            changed = true
        }
        if changed {
            bridge.invalidateForcesCache()
            RunWindow.noteTravelRecordMutation()
        }
    }

    // MARK: Geography (travelFeatures47, provinceGeography47)
    struct Geography {
        let cellFeature: [Int]
        let coasts: Set<Int>
        let provinceFeature: [String: Int]
        var landNeighbors: [[Int]]? = nil
    }
    static var cache: (weakBridge: WeakBridge, value: Geography)?
    static func geography(_ r: JS, _ bridge: ForceBridge) -> Geography {
        let g = bridge.graph
        if let c = cache, c.weakBridge.ref === bridge { return c.value }
        var feature = [Int](repeating: -1, count: g.count), next = 0
        // Province edges predate the optional inland-water mask. Reuse this
        // one-time walk to keep only borders with at least one dry crossing.
        let filterLakes = g.lakeSource != nil
        var dry = [Set<Int>](repeating: [], count: filterLakes ? g.provinceNeighbors.count : 0)
        for start in 0..<g.count where feature[start] < 0 {
            feature[start] = next; var queue = [start], k = 0
            while k < queue.count {
                let a = queue[k]; k += 1
                let p = Int(g.provinces[a])
                for l in g.linkStart[a]..<g.linkStart[a + 1] {
                    let b = g.linkTo[l]
                    if filterLakes, dry.indices.contains(p) {
                        let q = Int(g.provinces[b])
                        if q != p, dry.indices.contains(q), g.landLinkIsDry(l) { dry[p].insert(q) }
                    }
                    if feature[b] < 0 && g.isSea(b) == g.isSea(start) && g.landLinkIsDry(l) {
                        feature[b] = next
                        queue.append(b)
                    }
                }
            }
            next += 1
        }
        var coasts = Set<Int>(), provinceFeature = [String: Int]()
        for (i, p) in r.world.provinces.asArray.enumerated() {
            if let cell = Armies.homeCells[p.id.asString].flatMap({ g.cell(id: $0) }), cell >= 0 && cell < feature.count { provinceFeature[p.id.asString] = feature[cell] }
            if g.byProvince.indices.contains(i), g.byProvince[i].contains(where: { c in (g.linkStart[c]..<g.linkStart[c + 1]).contains { g.isSea(g.linkTo[$0]) && g.mayBoard($0) } }) { coasts.insert(i) }
        }
        let value = Geography(cellFeature: feature, coasts: coasts, provinceFeature: provinceFeature,
                              landNeighbors: filterLakes ? dry.map { $0.sorted() } : g.provinceNeighbors)
        cache = (WeakBridge(bridge), value)
        return value
    }

    // MARK: Commands (army-commands47)
    enum Action: Equatable { case halt; case move(province: Int, retreat: Bool) }
    struct Refused: Error { let reason: String }
    /// v16.0.0 单 tick O(1) 交锋部队哈希集缓存（WeakRun 防 Linux ARC ObjectIdentifier 复用），消除每支军令重复 O(E+C) 线性扫描 engagements 与 forceContacts。
    private static var engagedCache: (weakRun: WeakRun, tick: Double, engCount: Int, pairCount: Int, aRev: Double, ids: Set<String>)?
    static func engaged(_ r: JS, _ a: JS) -> Bool {
        if a.status.asString == "fighting" { return true }
        let id = a.id.asString
        let tick = r.clock.tick.asNumber
        let engs = r.battles.engagements.asArray
        let pairs = r.forceContacts.pairs.asArray
        let aRev = r.armyPositions.revision.asNumber
        if engagedCache == nil || engagedCache!.weakRun.ref !== r || engagedCache!.tick != tick
            || engagedCache!.engCount != engs.count || engagedCache!.pairCount != pairs.count || engagedCache!.aRev != aRev {
            var set = Set<String>()
            for e in engs {
                for aid in e.armies.asArray { set.insert(aid.asString) }
            }
            for p in pairs {
                let pa = p.a.asString, pb = p.b.asString
                if pa.hasPrefix("[\"army\",\"") && pa.hasSuffix("\"]") {
                    set.insert(String(pa.dropFirst(9).dropLast(2)))
                }
                if pb.hasPrefix("[\"army\",\"") && pb.hasSuffix("\"]") {
                    set.insert(String(pb.dropFirst(9).dropLast(2)))
                }
            }
            engagedCache = (WeakRun(r), tick, engs.count, pairs.count, aRev, set)
        }
        return engagedCache!.ids.contains(id)
    }
    static func safeRetreatEnd(_ r: JS, _ here: Armies.Located, _ space: [Armies.Located]) -> Bool {
        guard let p = here.province, !engaged(r, here.army), RunWindow.access(r, here.army.nationId.asString, p.controller.asString) else { return false }
        if UnitKinds.enabled, r.regimes.enabled.isTruthy, let bridge = Armies.bridge {
            let soa = WorldSoA.shared(for: r)
            guard let mine = soa.nationIndex[here.army.nationId.asString] else { return false }
            let local = space.filter { $0.province?.id.asString == p.id.asString && $0.army.status.asString != "retreating" }
            return safeAtRest(r, here, mine, local, bridge, soa, bridge.rules(r, soa: soa))
        }
        return !space.contains { $0.province?.id.asString == p.id.asString && $0.army.status.asString != "retreating" && RunWindow.atWar(r, here.army.nationId.asString, $0.army.nationId.asString) }
    }

    /// Withdrawing columns are excluded from normal contact pairs. Check
    /// where contact would resume if the column stopped withdrawing here.
    static func safeAtRest(_ r: JS, _ here: Armies.Located, _ mine: Int, _ local: [Armies.Located],
                           _ bridge: ForceBridge, _ soa: WorldSoA, _ rules: ContactMotion.Rules) -> Bool {
        let id = here.army.fieldString("id")
        // A halt may have just replaced the record in the caller's snapshot.
        let travel = bridge.travel(r.armyPositions.records[id])
        guard travel.status == .halted || travel.status == .arrived,
              !travel.nodes.isEmpty else { return false }
        let g = bridge.graph, motion = ContactMotion(graph: g)
        let at = g.location(travel)
        guard !g.isSea(at.cell) else { return false }
        let reach = rules.contactReach(sea: false) + EncounterGeometry.contactSlack
        for v in local {
            guard let them = soa.nationIndex[v.army.fieldString("nationId")], soa.isAtWar(mine, them) else { continue }
            let enemy = bridge.travel(v.travel)
            let other = g.location(enemy)
            guard EncounterGeometry.touching(at.point, other.point, reach: reach) else { continue }
            let a = MovingForce(kind: .army, id: id, nation: mine, withdrawing: false, travel: travel)
            let b = MovingForce(kind: .army, id: v.army.fieldString("id"), nation: them, withdrawing: false, travel: enemy)
            if !motion.landObstruction(a, .init(point: at.point, cell: at.cell),
                                       b, .init(point: other.point, cell: other.cell), rules) { return false }
        }
        return true
    }
    /// The provinces with a harbour, kept until the harbour list changes (every candidate route the
    /// army AI checks asked for it).
    static var portCache: (sites: WeakRun, count: Int, set: Set<Int>, ids: Set<String>)?
    static func portProvinces(_ r: JS) -> Set<Int> {
        let sites = r.harbors.sites
        if let c = portCache, c.sites.ref === sites, c.count == sites.length { return c.set }
        let index = RunWindow.provinceIndexById(r)
        var set = Set<Int>()
        var ids = Set<String>()
        for site in sites.asArray {
            let pid = site.provinceId.asString
            ids.insert(pid)
            if let q = index[pid] { set.insert(q) }
        }
        portCache = (WeakRun(sites), sites.length, set, ids)
        return set
    }
    static func portProvinceIds(_ r: JS) -> Set<String> {
        let sites = r.harbors.sites
        if let c = portCache, c.sites.ref === sites, c.count == sites.length { return c.ids }
        _ = portProvinces(r)
        return portCache?.ids ?? []
    }
    /// v27.0.0：城市 ID → 州索引只读缓存（城市所属州在世界运行期恒定不变，消除每批 560 城全量扫描）。
    private static var cityProvIdxCache: (weakRun: WeakRun, cityCount: Int, provCount: Int, byId: [String: Int])?
    private static func cachedCityProvinceIndex(_ r: JS, provinceAt: [String: Int]) -> [String: Int] {
        let cCount = r.world.cities.length
        let pCount = r.world.provinces.length
        if let c = cityProvIdxCache, c.weakRun.ref === r, c.cityCount == cCount, c.provCount == pCount {
            return c.byId
        }
        var map = [String: Int](minimumCapacity: cCount)
        for c in r.world.cities.asArray {
            if let cid = c.id.optionalString, let pi = provinceAt[c.provinceId.asString] {
                map[cid] = pi
            }
        }
        cityProvIdxCache = (WeakRun(r), cCount, pCount, map)
        return map
    }
    /// v27.0.0：军机处 3 日战局方案缓存的相对兵力档位（约 18.9% 步长），避免每日 500 人常规补员/损耗导致逐日全图击穿重建 CouncilContext；
    /// 任何州郡易主、宣战/停战或 ≥19% 战力剧变仍立即重算。
    @inline(__always)
    static func warPlanTroopBand(_ troops: Double) -> Int {
        troops > 0 ? Int(log2(max(1.0, troops)) * 4.0) : 0
    }
    /// Forty average steps of travel (the original's 450 against its average cell spacing), per graph.
    static var embarkCache: (count: Int, cost: Double)?
    static func embarkPenalty(_ g: TravelGraph) -> Double {
        if let c = embarkCache, c.count == g.linkCost.count { return c.cost }
        let v = g.linkCost.isEmpty ? 0 : g.linkCost.reduce(0, +) / Double(g.linkCost.count) * 40
        embarkCache = (g.linkCost.count, v)
        return v
    }

    /// 规划和复核同一道军令时使用相同的军事通行规则。
    static func canTraverse(_ r: JS, nation: String, controller: String, anchor: String?, retreat: Bool) -> Bool {
        if controller == anchor || RunWindow.access(r, nation, controller) { return true }
        let hostile = RunWindow.atWar(r, nation, controller)
        return retreat ? r.regimes.enabled.isTruthy && !hostile : hostile
    }
    /// resolve(): the travel record and target name of an order, or the refusal.
    static func resolve(_ r: JS, _ id: String, _ action: Action, player: Bool = false, space: [Armies.Located]? = nil, here: Armies.Located? = nil, soa: WorldSoA? = nil, presentAtIdx: [[JS]]? = nil, landingSea: Int? = nil) -> Result<(travel: JS, name: String), Refused> {
        // 先 reason() 检查、紧接着 issue() 下达同一道军令时，第二次直接用第一次的寻路结果（只给紧随其后的一次调用用）。
        let memo = lastResolve; lastResolve = nil
        if CarrierTransit.inService(r,id) {
            if !player { return .failure(Refused(reason: "军团正在接驳，保留原航次。")) }
            let passage = r.regimes.passages[id]
            if case .move = action, passage.loaded.isTruthy || passage.stage.optionalString == "landing" ||
                (passage.stage.optionalString == "boarding" && Armies.bridge.map { $0.graph.isSea($0.graph.location($0.travel(r.armyPositions.records[id])).cell) } == true) {
                return .failure(Refused(reason: "军团已登船，请指挥承运舰队靠岸后再行军。"))
            }
        }
        // reason() only previews autonomous orders. A human issuing the
        // same move must go through the player rules on the first attempt.
        if !player, landingSea == nil, let memo, memo.weakRun.ref === r, memo.id == id, memo.action == action,
           memo.revision == r.armyPositions.revision.asNumber, memo.tick == r.clock.tick.asNumber {
            return memo.value
        }
        return Profile.measure("o.resolve") { resolve0(r, id, action, player: player, space: space, here: here, soa: soa, presentAtIdx: presentAtIdx, landingSea: landingSea) }
    }
    nonisolated(unsafe) static var lastResolve: (weakRun: WeakRun, id: String, action: Action, revision: Double, tick: Double, value: Result<(travel: JS, name: String), Refused>)?
    /// v13.0.0/v16.6.0：WeakRun 防 ARC 地址复用 + 附带 64 位策略指纹供 TravelGraph 战区共享流场与路线 LRU 直接复用！
    private static var embarkPortCache: (weakRun: WeakRun, tick: Double, rev: Double, byNation: [String: (ports: Set<Int>, hash: UInt64)])?
    private static var traverseTableCache: (weakRun: WeakRun, tick: Double, provCount: Int, relCount: Int, tables: [String: (table: [UInt8], hash: UInt64)])?
    /// v39.3.8：同 tick / 同舰队版本各连通海域制海战力缓存，消灭每支陆军跨海验路时重复全量扫描与解析所有舰队轨迹。
    private static var seaCompPowerCache: (weakRun: WeakRun, tick: Double, fleetRev: Double, byComp: [Int: [(nation: String, power: Double)]])?
    // Only a *refusal* may be shared. A successful path always starts at the
    // issuing army, with its own Float32 cumulative costs and reservations.
    private struct SeaExit {
        let run: WeakRun, bridge: WeakBridge, tick: Double, nation: String
        let feature: Int, goal: Int, start: Int, province: Int, component: Int
        let access: [UInt8], ports: Set<Int>, components: [Int]
        var region: Set<Int>?

        // An earlier A* found a route, but its escort check failed.
        // Prove that every member can walk back to that start, that none can
        // reach the target on foot and every legal first crossing has the
        // same embark province and sea. Ambiguous geography uses normal A*.
        func reachable(_ g: TravelGraph, _ sea: Naval.Sea) -> Set<Int> {
            func allowed(_ p: Int) -> Bool { access.indices.contains(p) && access[p] > 0 }
            guard allowed(Int(g.provinces[start])) else { return [] }
            var seen: Set<Int> = [start], queue = [start], head = 0
            while head < queue.count {
                let a = queue[head], provinceA = Int(g.provinces[a])
                head += 1
                for i in g.linkStart[a]..<g.linkStart[a+1] {
                    let b = g.linkTo[i], provinceB = Int(g.provinces[b])
                    guard g.landLinkIsDry(i) else { continue }
                    guard b != goal else { return [] }
                    if provinceB < 0 {
                        if ports.contains(provinceA) &&
                            (provinceA != province || sea.component(Int(g.faces[b])) != component) { return [] }
                        continue
                    }
                    guard allowed(provinceB), seen.insert(b).inserted else { continue }
                    // Verify the reverse edge even for imported one-way graphs.
                    // Bound prefix cost far below the 1e9 forbidden-embark penalty.
                    guard queue.count < 2048,
                          let k = (g.linkStart[b]..<g.linkStart[b+1]).first(where: { g.linkTo[$0] == a }),
                          g.landLinkIsDry(k), (0...1024).contains(g.linkCost[k] * g.appCellTerrainMult[a]
                              * (1 + Double(max(0,Int(access[provinceA])-3)) * 1.15)) else { return [] }
                    queue.append(b)
                }
            }
            return seen
        }
    }
    private static let exitLock = NSLock()
    private static var exits: [SeaExit] = []
    private static func clearExits() {
        exitLock.lock(); defer { exitLock.unlock() }
        exits.removeAll(keepingCapacity: true)
    }

    private static func rememberExit(_ r: JS, _ bridge: ForceBridge, _ sea: Naval.Sea, _ nation: String,
                                     _ feature: Int, _ goal: Int, _ start: Int, _ access: [UInt8],
                                     _ ports: Set<Int>, _ province: Int, _ component: Int) {
        exitLock.lock(); defer { exitLock.unlock() }
        let tick = r.clock.tick.asNumber
        if let last = exits.last, last.run.ref !== r || last.bridge.ref !== bridge || last.tick != tick {
            exits.removeAll(keepingCapacity: true)
        }
        guard exits.count < 12, !exits.contains(where: {
            $0.goal == goal && $0.feature == feature && $0.nation == nation
        }) else { return }
        exits.append(SeaExit(run: WeakRun(r), bridge: WeakBridge(bridge), tick: tick, nation: nation,
                             feature: feature, goal: goal, start: start, province: province, component: component,
                             access: access, ports: ports, components: sea.components))
    }

    private static func sharedExit(_ r: JS, _ bridge: ForceBridge, _ sea: Naval.Sea, _ nation: String,
                                   _ feature: Int, _ goal: Int, _ start: Int, _ access: [UInt8],
                                   _ ports: Set<Int>) -> (province: Int, component: Int)? {
        exitLock.lock(); defer { exitLock.unlock() }
        guard let i = exits.firstIndex(where: { $0.goal == goal && $0.feature == feature && $0.nation == nation }),
              exits[i].start != start, exits[i].run.ref === r, exits[i].bridge.ref === bridge,
              exits[i].tick == r.clock.tick.asNumber, exits[i].access == access,
              exits[i].ports == ports, exits[i].components == sea.components else { return nil }
        if exits[i].region == nil {
            let region = exits[i].reachable(bridge.graph, sea)
            exits[i].region = region
        }
        guard exits[i].region?.contains(start) == true else { return nil }
        return (exits[i].province, exits[i].component)
    }


    private static func cachedSeaCompPower(_ r: JS, bridge: ForceBridge) -> [Int: [(nation: String, power: Double)]] {
        guard let sea = Naval.sea else { return [:] }
        let tick = r.clock.tick.asNumber
        let fRev = r.fleetPositions.revision.asNumber
        if let hit = seaCompPowerCache, hit.weakRun.ref === r, hit.tick == tick, hit.fleetRev == fRev {
            return hit.byComp
        }
        let g = bridge.graph
        var byComp = [Int: [(nation: String, power: Double)]]()
        for fl in Naval.fleets(r) where fl.status.asString != "lost" && fl.ships.asNumber > 0 {
            let fid = fl.id.asString
            let fNat = fl.nationId.asString
            let rec = r.fleetPositions.records[fid]
            guard !rec.isNull else { continue }
            let fLoc = g.location(bridge.travel(rec))
            let fFace = g.faces.indices.contains(fLoc.cell) ? Int(g.faces[fLoc.cell]) : -1
            let comp = fFace >= 0 ? sea.component(fFace) : -1
            guard comp >= 0 else { continue }
            let ships = max(1.0, fl.ships.asNumber)
            let hull = min(1.0, max(0.15, (r.maritime.hulls[fid].optionalNumber ?? ships * 100.0) / (ships * 100.0)))
            byComp[comp, default: []].append((fNat, ships * hull))
        }
        seaCompPowerCache = (WeakRun(r), tick, fRev, byComp)
        return byComp
    }
    private static func hashBytes(_ table: [UInt8]) -> UInt64 {
        var h: UInt64 = 14695981039346656037
        for b in table { h = (h ^ UInt64(b)) &* 1099511628211 }
        return h == 0 ? 1 : h
    }
    private static func cachedTraverseTable(_ r: JS, nation: String, anchor: String?, retreat: Bool, soa: WorldSoA? = nil) -> (table: [UInt8], hash: UInt64) {
        let tick = r.clock.tick.asNumber
        let provCount = soa?.provinceCount ?? r.world.provinces.length
        let relCount = r.world.statecraft.relations.length
        if traverseTableCache == nil || traverseTableCache!.weakRun.ref !== r || traverseTableCache!.tick != tick || traverseTableCache!.provCount != provCount || traverseTableCache!.relCount != relCount {
            traverseTableCache = (WeakRun(r), tick, provCount, relCount, [:])
        }
        let key = "\(nation)|\(retreat ? 1 : 0)|\(anchor ?? "")"
        if let hit = traverseTableCache?.tables[key] { return hit }
        let regimesOn = r.regimes.enabled.isTruthy
        let encodeEnemyForts = UnitKinds.enabled && regimesOn && !retreat && !r.upperCombat.isNull && !r.upperCombat.provinces.isNull
        let fortRows = encodeEnemyForts ? r.upperCombat.provinces : JS.null
        let provsForFort = encodeEnemyForts && soa == nil ? r.world.provinces.asArray : []
        @inline(__always)
        func hostilePassCode(_ i: Int) -> UInt8 {
            guard encodeEnemyForts else { return 1 }
            let pid = soa?.provIds[i] ?? provsForFort[i].fieldString("id")
            let rawDef = fortRows[pid].optFieldNumber("storedDefense") ?? 1.0
            if rawDef >= 4.0 && rawDef.isFinite {
                return UInt8(min(10, max(4, Int(rawDef.rounded()))))
            }
            return 1
        }
        var table = [UInt8](repeating: 0, count: provCount)
        if let soa, let nIdx = soa.nationIndex[nation], soa.provinceCount == provCount {
            let anchorIdx: Int? = anchor.flatMap { soa.nationIndex[$0] }
            let hasUnindexedAnchor = (anchor != nil && anchorIdx == nil)
            let provsArr: [JS]? = hasUnindexedAnchor ? r.world.provinces.asArray : nil
            for i in 0..<provCount {
                let cIdx = Int(soa.provController[i])
                if cIdx >= 0 {
                    if soa.hasAccess(nIdx, cIdx) || (anchorIdx != nil && cIdx == anchorIdx!) {
                        table[i] = 1
                    } else {
                        let hostile = soa.isAtWar(nIdx, cIdx)
                        if retreat ? (regimesOn && !hostile) : hostile {
                            table[i] = hostile ? hostilePassCode(i) : 1
                        }
                    }
                } else {
                    if hasUnindexedAnchor, let provsArr, provsArr[i].fieldString("controller") == anchor {
                        table[i] = 1
                    } else if retreat && regimesOn {
                        table[i] = 1
                    }
                }
            }
        } else {
            let provs = r.world.provinces.asArray
            // 一次预计算该国所有外交状态集合，再单遍填充 835 州 UInt8 通行表（O(P) 取代每州 O(Alliances+Vassals+Relations)！）
            var warNations = Set<String>()
            for rel in r.world.statecraft.relations.asArray where rel.status.asString == "war" {
                let a = rel.a.asString, b = rel.b.asString
                if a == nation { warNations.insert(b) } else if b == nation { warNations.insert(a) }
            }
            var accessNations = Set<String>([nation])
            if let anchor { accessNations.insert(anchor) }
            for al in r.alliances.records.asArray where al.endedTick.isNull {
                let members = al.members.asArray.map(\.asString)
                if members.contains(nation) {
                    for m in members where !warNations.contains(m) { accessNations.insert(m) }
                }
            }
            for vs in r.vassals.records.asArray where vs.endedTick.isNull && vs.overlordId.asString == nation {
                let vId = vs.vassalId.asString
                if !warNations.contains(vId) { accessNations.insert(vId) }
            }
            for i in 0..<provs.count {
                let ctrl = provs[i].fieldString("controller")
                if accessNations.contains(ctrl) {
                    table[i] = 1
                } else {
                    let hostile = warNations.contains(ctrl)
                    if retreat ? (regimesOn && !hostile) : hostile {
                        table[i] = hostile ? hostilePassCode(i) : 1
                    }
                }
            }
        }
        let entry = (table: table, hash: hashBytes(table))
        traverseTableCache?.tables[key] = entry
        return entry
    }
    /// A port grants access to its own sea. The island exception can lift
    /// a blockade, but cannot restore a captured port or invent a new one.
    static func canBoard(_ r: JS, nation: String, from dry: Int, to wet: Int, bridge: ForceBridge) -> Bool {
        guard let sea = Naval.sea, !sea.ports.isEmpty else { return true }
        let g = bridge.graph
        guard g.provinces.indices.contains(dry), g.faces.indices.contains(wet) else { return false }
        let index = Int(g.provinces[dry]), component = sea.component(Int(g.faces[wet]))
        guard index >= 0, index < r.world.provinces.length, component >= 0 else { return false }
        let province = r.world.provinces[index], pid = province.fieldString("id")
        guard RunWindow.access(r, nation, province.fieldString("controller")),
              sea.ports.contains(where: { $0.provinceId == pid && sea.component($0.node) == component }) else { return false }
        let control = r.portControl.ports[pid]
        if control.isNull && r.portControl.ports.objectCount > 0 { return false }
        if let holder = control.occupierId.optionalString, !holder.isEmpty, !RunWindow.access(r, nation, holder) { return false }
        let geo = geography(r, bridge)
        return cachedEmbarkPorts(r, nation: nation, landFeature: geo.cellFeature[dry], geo: geo, graph: g).ports.contains(index)
    }

    /// Shared by movement and the order readout. Never replan while reading a save or a frame.
    static func blockedDeparture(_ r: JS, army: JS, travel: ArmyTravel, bridge: ForceBridge) -> Bool {
        let g = bridge.graph, id = army.fieldString("id")
        guard UnitKinds.enabled, r.regimes.enabled.isTruthy, travel.status == .blocked, !travel.crossed,
              r.reorganization.active[id].isNull, !CarrierTransit.inService(r, id),
              let leg = g.segment(travel), !leg.local, !g.isSea(leg.a), g.isSea(leg.b),
              g.remainingLegIsDry(travel, leg) else { return false }
        return !canBoard(r, nation: army.fieldString("nationId"), from: leg.a, to: leg.b, bridge: bridge)
    }

    private struct FailedDeparture: Equatable {
        let travel: ArmyTravel
        let access: UInt64
        let ports: Set<Int>
    }
    private static var failedDepartures: (run: WeakRun, bridge: WeakBridge, rows: [String: FailedDeparture])?

    /// Repair just the interrupted crossing. Keep the booked landfall, later legs and
    /// exact final destination. A missing dry route is retried only when access changes.
    static func rerouteDeparture(_ r: JS, army: JS, travel: ArmyTravel, bridge: ForceBridge, soa: WorldSoA) -> ArmyTravel? {
        guard blockedDeparture(r, army: army, travel: travel, bridge: bridge), let sea = Naval.sea else { return nil }
        let g = bridge.graph, here = g.location(travel), wet = travel.nodes[travel.leg + 1]
        guard let landing = travel.nodes.indices.dropFirst(travel.leg + 2).first(where: { !g.isSea(travel.nodes[$0]) }) else { return nil }
        let geo = geography(r, bridge), island = geo.cellFeature[here.cell], component = sea.component(Int(g.faces[wet]))
        let id = army.fieldString("id"), nation = army.fieldString("nationId")
        let ports = cachedEmbarkPorts(r, nation: nation, landFeature: island, geo: geo, graph: g).ports.filter { index in
            guard g.byProvince.indices.contains(index),
                  let dry = g.byProvince[index].first(where: { geo.cellFeature[$0] == island }) else { return false }
            return canBoard(r, nation: nation, from: dry, to: wet, bridge: bridge)
        }
        guard !ports.isEmpty else { return nil }
        var anchor: String?
        if r.originalArmy47.paths.optionalNumber == 1, let q = soa.provIndex[army.fieldString("provinceId")] {
            anchor = r.world.provinces[q].controller.asString
        }
        let access = cachedTraverseTable(r, nation: nation, anchor: anchor,
                                         retreat: army.fieldString("status") == "retreating", soa: soa)
        if failedDepartures?.run.ref !== r || failedDepartures?.bridge.ref !== bridge {
            failedDepartures = (WeakRun(r), WeakBridge(bridge), [:])
        }
        let key = FailedDeparture(travel: travel, access: access.hash, ports: ports)
        if failedDepartures?.rows[id] == key { return nil }
        let end = travel.nodes[landing], last = landing == travel.nodes.count - 1
        let point = last ? (travel.destination ?? g.centers[end]) : g.centers[end]
        let amphibious = r.regimes.campaignOrders[id].amphibious.isTruthy
        guard let path = g.exactPath(from: here.cell, to: end, origin: here.point, destination: point,
            allowSea: true, canEnterProvince: { access.table.indices.contains($0) && access.table[$0] != 0 },
            seaRate: amphibious ? 0.35 : 0.5, allowTable: access.table,
            canBoard: { dry, water in
                geo.cellFeature[dry] == island && ports.contains(Int(g.provinces[dry])) &&
                    sea.component(Int(g.faces[water])) == component
            }) else {
            if (failedDepartures?.rows.count ?? 0) >= 512 { failedDepartures?.rows.removeAll(keepingCapacity: true) }
            failedDepartures?.rows[id] = key
            return nil
        }
        failedDepartures?.rows[id] = nil
        var fresh = ArmyTravel(origin: here.point, nodes: path.nodes + travel.nodes.dropFirst(landing + 1))
        fresh.destination = travel.destination
        return fresh
    }

    private static func cachedEmbarkPorts(_ r: JS, nation: String, landFeature: Int? = nil, geo: Geography? = nil, graph: TravelGraph? = nil) -> (ports: Set<Int>, hash: UInt64) {
        let tick = r.clock.tick.asNumber, rev = r.portControl.isNull ? 0 : r.portControl.revision.asNumber
        if embarkPortCache == nil || embarkPortCache!.weakRun.ref !== r || embarkPortCache!.tick != tick || embarkPortCache!.rev != rev {
            embarkPortCache = (WeakRun(r), tick, rev, [:])
        }
        let cacheKey = landFeature.map { "\(nation)#\($0)" } ?? nation
        if let hit = embarkPortCache?.byNation[cacheKey] { return hit }
        let unblocked = MaritimeWarfare.unblockedFriendlyPortIndices(r, nation: nation)
        var allowed: Set<Int>
        if !unblocked.isEmpty {
            allowed = unblocked
        } else if let sea = Naval.sea {
            var out = Set<Int>()
            let provs = r.world.provinces.asArray, idxById = RunWindow.provinceIndexById(r)
            for port in sea.ports {
                if let idx = idxById[port.provinceId], idx < provs.count, RunWindow.access(r, nation, provs[idx].controller.asString) {
                    out.insert(idx)
                }
            }
            allowed = out
        } else {
            allowed = []
        }
        // v24.0.0 孤岛破封锁突围兜底：若当前陆地岛屿（如台湾/九州/不列颠）上本国所有海港均暂遭敌舰封锁，
        // 而本国在别处（如日本本土）仍有未封锁海港，旧版 `unblocked` 非空会导致该岛全部大军被 1e9 永久锁死在岛上！
        // 只要该岛上存在己方/友军实控海港，允许该岛海港作为应急突围登船口（交由水师护航/破封锁与海战拦截结算），彻底终结孤岛死锁！
        if let feat = landFeature, feat >= 0, let geo, let g = graph, let sea = Naval.sea {
            let hasUnblockedOnIsland = allowed.contains { pIdx in
                guard let tc = g.targetCell(province: pIdx), geo.cellFeature.indices.contains(tc) else { return false }
                return geo.cellFeature[tc] == feat
            }
            if !hasUnblockedOnIsland {
                let provs = r.world.provinces.asArray, idxById = RunWindow.provinceIndexById(r)
                for port in sea.ports {
                    guard let idx = idxById[port.provinceId], idx < provs.count,
                          RunWindow.access(r, nation, provs[idx].controller.asString),
                          let tc = g.targetCell(province: idx),
                          geo.cellFeature.indices.contains(tc),
                          geo.cellFeature[tc] == feat else { continue }
                    allowed.insert(idx)
                }
            }
        }
        var h: UInt64 = 14695981039346656037
        for p in allowed.sorted() { h = (h ^ UInt64(bitPattern: Int64(p))) &* 1099511628211 }
        let entry = (ports: allowed, hash: h == 0 ? 1 : h)
        embarkPortCache?.byNation[cacheKey] = entry
        return entry
    }
    /// A port in the same geographic component can still be unreachable
    /// because borders are closed. The key invalidates only a short wait.
    private static func isolatedAccess(_ r: JS, nation: String, cell: Int, graph: TravelGraph,
                                       geo: Geography, soa: WorldSoA) -> String? {
        guard UnitKinds.enabled, Naval.sea?.ports.isEmpty == false,
              geo.cellFeature.indices.contains(cell), !graph.isSea(cell) else { return nil }
        let feature = geo.cellFeature[cell]
        let embark = cachedEmbarkPorts(r, nation: nation, landFeature: feature, geo: geo, graph: graph)
        let access = cachedTraverseTable(r, nation: nation, anchor: nation, retreat: false, soa: soa)
        return "\(nation)/\(feature)/\(access.hash)/\(embark.hash)"
    }

    private static func clearHomeReview(_ row: JS) {
        if row.optFieldNumber("homeReviewAt") != nil {
            row.delete("homeReviewAt")
            row.delete("homeReviewKey")
        }
    }

    static func resolve0(_ r: JS, _ id: String, _ action: Action, player: Bool = false, space preSpace: [Armies.Located]? = nil, here preHere: Armies.Located? = nil, soa: WorldSoA? = nil, presentAtIdx: [[JS]]? = nil, landingSea: Int? = nil) -> Result<(travel: JS, name: String), Refused> {
        guard let bridge = Armies.bridge else { return .failure(Refused(reason: "地图路网尚未就绪。")) }
        let g = bridge.graph, space = preSpace ?? Armies.space(r)
        guard let here = preHere ?? space.first(where: { $0.army.id.asString == id }) else { return .failure(Refused(reason: "这支军队不存在或已失去战斗力。")) }
        let a = here.army, nation = a.fieldString("nationId")
        if engaged(r, a) { return .failure(Refused(reason: "交锋中请先脱离交锋，不能用停止或改令取消战斗。")) }
        var retreat = false
        if case .move(_, let v) = action { retreat = v }
        // The occupation gate applies only to legacy, non-retreat orders.
        if !r.regimes.enabled.isTruthy && !retreat {
            let own = soa?.nationIndex[nation] ?? -1
            func enemy(_ other: JS) -> Bool {
                if other.fieldString("status") == "retreating" { return false }
                let id = other.fieldString("nationId")
                if let soa { return soa.isAtWar(own, soa.nationIndex[id] ?? -1) }
                return RunWindow.atWar(r, nation, id)
            }
            let enemiesHere: Bool
            if let soa, own < 0 || soa.hasAnyWar[own] == 0 {
                enemiesHere = false
            } else if let presentAtIdx, here.cell >= 0 && here.cell < g.provinces.count {
                let hpIdx = Int(g.provinces[here.cell])
                if hpIdx >= 0 && hpIdx < presentAtIdx.count {
                    enemiesHere = presentAtIdx[hpIdx].contains(where: enemy)
                } else {
                    enemiesHere = false
                }
            } else {
                enemiesHere = here.province.map { p in
                    let pid = p.fieldString("id")
                    return space.contains {
                        $0.province?.fieldString("id") == pid && enemy($0.army)
                    }
                } ?? false
            }
            let hostile = here.province.map { p in
                if let soa, g.provinces.indices.contains(here.cell) {
                    let index = Int(g.provinces[here.cell])
                    if soa.provController.indices.contains(index), r.world.provinces[index] === p {
                        return soa.isAtWar(own, Int(soa.provController[index]))
                    }
                }
                let ctrl = p.fieldString("controller")
                return soa?.isAtWar(nation, ctrl) ?? RunWindow.atWar(r, nation, ctrl)
            } ?? false
            if hostile || enemiesHere { return .failure(Refused(reason: "当前地区尚未安全，只能撤退或等待交锋与占领完成。")) }
        }
        if a.status.asString == "retreating", case .move = action, !retreat, !safeRetreatEnd(r, here, space) { return .failure(Refused(reason: "撤退途中不能改为进攻，请先抵达安全地区。")) }
        let travel = bridge.travel(here.travel)
        switch action {
        case .halt:
            if travel.status == .arrived || travel.status == .halted { return .failure(Refused(reason: "军队已经停止移动。")) }
            let t = here.travel.clone(); t.status = JS.str("halted"); return .success((t, "当前位置"))
        case .move(let province, let v):
            guard province >= 0 && province < r.world.provinces.length else { return .failure(Refused(reason: "目标地区编号超出地图范围。")) }
            let p = r.world.provinces[province]
            guard let target = g.targetCell(province: province) else { return .failure(Refused(reason: "目标不在当前地图的实际海陆网格中。")) }
            if target == travel.nodes.last && travel.status == .moving {
                // Changing an ordinary march into a withdrawal changes the entry
                // rules. Replan from the current point instead of reusing its path.
                guard UnitKinds.enabled, r.regimes.enabled.isTruthy, v, a.status.asString != "retreating" else {
                    return .failure(Refused(reason: "军队正在前往这个目标。"))
                }
                guard RunWindow.access(r, nation, p.controller.asString) else {
                    return .failure(Refused(reason: "原目标不在友方控制下，请改选可进入的友方城池撤退。"))
                }
            }
            let original = !r.originalArmy47.isNull && r.originalArmy47.paths.optionalNumber == 1
            let anchor: String? = {
                guard original else { return nil }
                let provinceId = a.fieldString("provinceId")
                if let soa, let index = soa.provIndex[provinceId] {
                    let owner = Int(soa.provController[index])
                    if owner >= 0 { return soa.nationIds[owner] }
                }
                let idxById = RunWindow.provinceIndexById(r)
                if let idx = idxById[provinceId], idx < r.world.provinces.length {
                    return r.world.provinces[idx].controller.asString
                }
                return nil
            }()
            let appFast = r.regimes.enabled.isTruthy
            let geo = appFast ? geography(r, bridge) : nil
            let hereFeature: Int? = (appFast && !g.isSea(here.cell) && (geo?.cellFeature.indices.contains(here.cell) == true)) ? geo?.cellFeature[here.cell] : nil
            let allowSea = r.reorganization.active[id].isNull
            let strictMaritime = UnitKinds.enabled && r.regimes.enabled.isTruthy && allowSea && (Naval.sea?.ports.isEmpty == false)
            let embarkEntry = strictMaritime ? cachedEmbarkPorts(r, nation: nation, landFeature: hereFeature, geo: geo, graph: g) : (ports: Set<Int>(), hash: UInt64(0))
            let allowedEmbarkPorts = embarkEntry.ports
            // 港口登船 (app worlds): 有海港体系时严禁陆军从无港海岸徒步踏海，必须自本国或友邦海港登船（孤岛全港遭封锁时允许有限应急突围）。
            let embark: ((Int) -> Double)? = r.regimes.enabled.isTruthy && allowSea ? {
                if strictMaritime {
                    return { q in allowedEmbarkPorts.contains(q) ? 0 : 1_000_000_000 }
                }
                let ports = portProvinces(r), cost = embarkPenalty(g)
                return { q in ports.contains(q) ? 0 : cost }
            }() : nil
            let campaign = r.regimes.campaignOrders[id]
            let isCampaignAmphibious = UnitKinds.enabled && !player && !v && (landingSea != nil ||
                (campaign.amphibious.isTruthy && campaign.targetId.optionalString == p.id.optionalString &&
                 (campaign.untilDay.safeOptionalInt ?? -1) >= r.world.day.asInt))
            // v16.6.0：战区共享流场 + 路线记忆化 HPA*（同国多团奔赴同一目标共享单次反向州级流场与路线后缀复用，寻路耗时再降 ≥70%！）
            let sameLandComp: Bool = {
                guard appFast, let geo, !g.isSea(here.cell), !g.isSea(target),
                      geo.cellFeature.indices.contains(here.cell), geo.cellFeature.indices.contains(target) else { return false }
                return geo.cellFeature[here.cell] == geo.cellFeature[target]
            }()
            let allowEntry = cachedTraverseTable(r, nation: nation, anchor: anchor, retreat: v, soa: soa)
            let allowTbl = allowEntry.table
            let canShare = strictMaritime && !sameLandComp && !player && !v && !isCampaignAmphibious
            func lacksEscort(_ seaComp: Int) -> Bool {
                var friendlyPower = 0.0
                var enemyPower = 0.0
                let seaPowers = cachedSeaCompPower(r, bridge: bridge)
                for entry in seaPowers[seaComp] ?? [] {
                    if entry.nation == nation {
                        friendlyPower += entry.power
                    } else if soa?.isAtWar(nation, entry.nation) ?? RunWindow.atWar(r, nation, entry.nation) {
                        enemyPower += entry.power
                    }
                }
                let prof = AIProfile.evaluate(r, nationId: nation, soa: soa)
                let ratioLimit = prof.requiresStrictEscort ? 1.15 : (prof.isLooseCoordination ? 2.40 : 1.45)
                let minEnemyFloor = prof.requiresStrictEscort ? 1.5 : (prof.isLooseCoordination ? 4.0 : 2.0)
                return enemyPower > max(minEnemyFloor, friendlyPower * ratioLimit)
            }
            func requestEscort(_ embarkProv: Int, _ seaComp: Int) {
                let provs = r.world.provinces.asArray
                let embarkPid = (embarkProv >= 0 && embarkProv < provs.count) ? provs[embarkProv].id.optionalString : nil
                Naval.enqueueEscortRequest(
                    r,
                    nation: nation,
                    embarkProvId: embarkPid,
                    targetProvId: p.id.asString,
                    seaComp: seaComp,
                    priority: 2
                )
            }
            let point = g.location(travel).point
            let destination = appFast ? g.targets[province] : g.centers[target]
            var foundPath: (nodes: [Int], cost: Double)? = nil
            var lakeObstruction = false
            // A shared route is keyed by cell. A unit may be standing on a
            // different bank in that same cell, including a mid-leg re-order.
            func verifyShore(_ sea: Bool) {
                guard g.lakeSource != nil else { return }
                if let path = foundPath {
                    if g.landRouteIsDry(path.nodes, origin: point, destination: destination) { return }
                    lakeObstruction = true
                } else if !g.needsExactDeparture(from: here.cell, at: point) { return }
                foundPath = g.exactPath(from: here.cell, to: target, origin: point, destination: destination,
                    allowSea: sea, canEnterProvince: { allowTbl.indices.contains($0) && allowTbl[$0] != 0 },
                    embark: sea ? embark : nil, seaRate: sea && appFast ? (isCampaignAmphibious ? 0.35 : 0.5) : 1,
                    terrainCost: appFast, allowTable: allowTbl)
            }
            if sameLandComp && !isCampaignAmphibious {
                if UnitKinds.enabled {
                    foundPath = g.corridorPathCached(from: here.cell, to: target, allowTable: allowTbl, allowHash: allowEntry.hash, terrainCost: true)
                } else {
                    foundPath = g.path(from: here.cell, to: target, allowSea: false, canEnterProvince: { q in
                        q >= 0 && q < allowTbl.count && allowTbl[q] != 0
                    }, embark: nil, aStar: true, seaRate: 1, terrainCost: true)
                }
            }
            if !isCampaignAmphibious && (sameLandComp || g.needsExactDeparture(from: here.cell, at: point)) {
                verifyShore(false)
            }
            // Only reuse a passed preflight across this synchronous graph lookup.
            // A later army or a later resolve must see the current reservations.
            var seaPreflight: (capacity: Int, used: Int)? = nil
            if foundPath == nil {
                let canTrySeaFallback: Bool = {
                    if !allowSea { return !sameLandComp }
                    if strictMaritime && g.provinces.indices.contains(here.cell) && g.provinces[here.cell] >= 0 {
                        if allowedEmbarkPorts.isEmpty { return false }
                        let seaCap = MaritimeWarfare.seaTransportCapacity(r, nation: nation)
                        if seaCap <= 0 { return false }
                        let used = MaritimeWarfare.activeSeaTransports(r, nation: nation, excludingArmyId: id)
                        if used >= seaCap { return false }
                        seaPreflight = (seaCap, used)
                    }
                    return true
                }()
                if canTrySeaFallback {
                    if canShare, seaPreflight != nil, let sea = Naval.sea, let feature = hereFeature,
                       let exit = sharedExit(r, bridge, sea, nation, feature, target, here.cell,
                                             allowTbl, allowedEmbarkPorts), lacksEscort(exit.component) {
                        requestEscort(exit.province, exit.component)
                        return .failure(Refused(reason: "敌方主力舰队控海，已通知己方水师前出护航清剿后再行渡海。"))
                    }
                    if UnitKinds.enabled && appFast {
                        foundPath = g.pathCached(from: here.cell, to: target, allowSea: allowSea, allowTable: allowTbl, allowHash: allowEntry.hash, embark: embark, embarkHash: embarkEntry.hash, aStar: true, seaRate: isCampaignAmphibious ? 0.35 : 0.5, terrainCost: true)
                    } else {
                        foundPath = g.path(from: here.cell, to: target, allowSea: allowSea, canEnterProvince: { q in
                            q >= 0 && q < allowTbl.count && allowTbl[q] != 0
                        }, embark: embark, aStar: appFast, seaRate: appFast ? 0.5 : 1, terrainCost: appFast)
                    }
                    verifyShore(allowSea)
                }
            }
            guard var path = foundPath else {
                // A blocked direct edge may have been excluded before a route
                // was built. Only name the lake when this precise leg intersects it.
                if player, g.lakeSource != nil, !g.isSea(here.cell), !g.isSea(target),
                   let edge = g.link(from: here.cell, to: target),
                   g.crossesLake(point, g.gates[edge]) || g.crossesLake(g.gates[edge], destination) {
                    return .failure(Refused(reason: "直达岸路被湖面阻断，当前没有可通行的绕行路线。请改选同岸地点或安排合法运输。"))
                }
                if lakeObstruction {
                    return .failure(Refused(reason: "湖面阻断当前路线，未找到可通行的岸路。请改选同岸地点或安排合法运输。"))
                }
                guard allowSea else {
                    return .failure(Refused(reason: "重编期间保留陆上行军，暂不能进入海域。"))
                }
                // Older worlds use the same no-route response as the web engine.
                // Only suggest checking shore access when lake rules are present.
                let message = g.lakes == nil ? SimState.OrderError.noRoute.message
                    : "未找到可通行的海陆路线，请检查岸路、通行权与可用港口。"
                return .failure(Refused(reason: message))
            }
            // 跨海运力与海港核验：自陆地发起渡海时必须从可用港口出发且具备剩余海运运力
            if strictMaritime {
                func departure(_ i: Int) -> Bool { !g.isSea(path.nodes[i - 1]) && g.isSea(path.nodes[i]) }
                // Route costs are hints. Check every shore, including the next
                // departure of a column whose current position is already at sea.
                if let bad = path.nodes.indices.dropFirst().first(where: {
                    departure($0) && !canBoard(r, nation: nation, from: path.nodes[$0 - 1], to: path.nodes[$0], bridge: bridge)
                }) {
                    guard let other = g.exactPath(from: here.cell, to: target, origin: point, destination: destination,
                        allowSea: true, canEnterProvince: { allowTbl.indices.contains($0) && allowTbl[$0] != 0 },
                        seaRate: isCampaignAmphibious ? 0.35 : 0.5, allowTable: allowTbl,
                        canBoard: { canBoard(r, nation: nation, from: $0, to: $1, bridge: bridge) }) else {
                        let transfer = path.nodes[..<bad].contains(where: g.isSea)
                        return .failure(Refused(reason: transfer ? "中转岛没有通往下一片海域的可用港口，请改选航线。" : invalidEmbarkReason))
                    }
                    path = other
                }
                if let firstWaterIdx = path.nodes.indices.dropFirst().first(where: departure) {
                    let seaCap = seaPreflight?.capacity ?? MaritimeWarfare.seaTransportCapacity(r, nation: nation)
                    guard seaCap > 0 else {
                        return .failure(Refused(reason: "本国无沿海海港，陆军无法登船渡海（请先夺取沿海良港）。"))
                    }
                    let embarkProv = Int(g.provinces[path.nodes[firstWaterIdx - 1]])
                    let inUse = seaPreflight?.used ?? MaritimeWarfare.activeSeaTransports(r, nation: nation, excludingArmyId: id)
                    if inUse >= seaCap {
                        return .failure(Refused(reason: "跨海海运运力已满（当前 \(inUse)/\(seaCap) 支船队），请扩建船坞、增造战舰或调高跨海运力规则。"))
                    }
                    // Wave 3（v38.9.6）陆海协同护航契约（App 模式，仅约束 AI 渡海）：
                    // 跨海登船前评估目标连通海域敌我制海战力；记录护航需求供 `Naval.swift` 水师前出护航，
                    // 若敌方舰队占据明显海权优势且非撤退，拒绝 AI 无护航自杀渡海，待水师清剿航道后再启航！
                    if UnitKinds.enabled && !r.regimes.isNull && r.regimes.enabled.isTruthy && !player && !v && !isCampaignAmphibious,
                       let sea = Naval.sea {
                        let waterCell = path.nodes[firstWaterIdx]
                        let waterFace = g.faces.indices.contains(waterCell) ? Int(g.faces[waterCell]) : -1
                        let seaComp = waterFace >= 0 ? sea.component(waterFace) : -1
                        if seaComp >= 0 {
                            requestEscort(embarkProv, seaComp)
                            if lacksEscort(seaComp) {
                                if canShare, path.cost >= 0, path.cost < 1_000_000, path.nodes.count <= 2048,
                                   let feature = hereFeature {
                                    rememberExit(r, bridge, sea, nation, feature, target, here.cell, allowTbl,
                                                 allowedEmbarkPorts, embarkProv, seaComp)
                                }
                                return .failure(Refused(reason: "敌方主力舰队控海，已通知己方水师前出护航清剿后再行渡海。"))
                            }
                        }
                    }
                }
            }
            let t = JS.object()
            t.version = JS(1); t.armyId = JS(id); t.origin = ForceBridge.json(point); t.nodes = .array(path.nodes.map { JS(Int(g.ids[$0])) })
            t.leg = JS(0); t.offset = JS(0); t.crossed = JS(false); t.status = JS(path.nodes.count == 1 ? "arrived" : "moving")
            if r.regimes.enabled.isTruthy {
                t.version = JS(2); t.destination = ForceBridge.json(g.targets[province])
                t.status = JS(EncounterGeometry.touching(point, g.targets[province]) ? "arrived" : "moving")
            }
            return .success((t, p.name.asString))
        }
    }
    // A legacy unit can have a travel record but no council row. The planner
    // and the issuer must keep references to the same object through note().
    private static func orderRow(_ rows: JS, id: String, create: Bool) -> JS {
        let row = rows[id]
        guard create, row.isNull, !rows.isNull else { return row }
        let initial = JS.object()
        initial.decision = JS("waiting")
        initial.nextTick = JS(0)
        rows[id] = initial
        return initial
    }

    // Receipts live on the existing autonomy row, which Daily.retire removes.
    // Only an actual accepted issue may advance the six-entry history.
    static func recordOrder(_ r: JS, _ id: String, _ action: Action, player: Bool,
                            coordinated: Bool = false, merge: Bool = false, rejected: Bool = false,
                            coordinatedReason: String? = nil) {
        guard r.regimes.enabled.isTruthy else { return }
        let row = orderRow(r.armyAutonomy.armies, id: id, create: !rejected)
        guard !row.isNull else { return }
        let old = r.armyPositions.records[id]
        var from: JS?
        if let bridge = Armies.bridge, !old.isNull,
           ["moving", "blocked"].contains(old.fieldString("status")),
           let cell = bridge.travel(old).nodes.last, bridge.graph.provinces.indices.contains(cell) {
            let index = Int(bridge.graph.provinces[cell])
            if index >= 0 && index < r.world.provinces.length { from = r.world.provinces[index] }
        }
        let target: JS?, verb: String
        switch action {
        case .move(let q, let retreat):
            target = q >= 0 && q < r.world.provinces.length ? r.world.provinces[q] : nil
            verb = merge ? "merge" : retreat ? "retreat" : "move"
        case .halt:
            target = nil
            verb = "hold"
        }
        if rejected {
            // Issuing the same destination is a deduplication, not a change of orders.
            if let q = target?.id.optionalString, q == from?.id.optionalString { return }
            let prior = row.lastRejection
            if prior.day.safeOptionalInt == r.world.day.asInt && prior.action.optionalString == verb
                && prior.targetId.optionalString == target?.id.optionalString { return }
        }
        let event = JS.object()
        event.day = r.world.day.clone()
        event.tick = r.clock.tick.clone()
        event.source = JS(player ? "player" : merge ? "merge" : verb == "retreat" ? "retreat" : coordinated ? "coordination" : "auto")
        event.action = JS(verb)
        if let name = from?.name.optionalString, !name.isEmpty { event.from = JS(String(name.prefix(64))) }
        if let target {
            event.targetId = target.id.clone()
            if let name = target.name.optionalString, !name.isEmpty { event.to = JS(String(name.prefix(64))) }
        }
        if rejected {
            event.reason = JS("现行军令仍在执行，调度未批准这次变更。")
            row.lastRejection = event
            return
        }
        clearReturnSearch(row)
        if player { event.reason = JS(merge ? "玩家指定部队会合。" : verb == "hold" ? "玩家下令停止行军。" : "玩家下达新军令。") }
        else if merge { event.reason = JS("已确认与友军的会合路线。") }
        else if let coordinatedReason, !coordinatedReason.isEmpty {
            event.reason = JS(String(coordinatedReason.prefix(160)))
        }
        else if coordinated {
            event.reason = JS(verb == "retreat" ? "接到撤退令，沿已核准的路线回撤。" : "调度指令已生效。")
        }
        var history = Array(row.orderReceipts.asArray.suffix(5))
        history.append(event)
        row.orderReceipts = .array(history)
    }

    /// A periodic review of a standing assignment is not another order.
    /// Preserve the clock used by rear rotations, but never inherit a future
    /// timestamp, a previous objective or a different assignment.
    static func holdAssignment(_ row: JS, post: String, duty: String, tick: Int, changed: Bool) {
        if changed || row.targetId.optionalString != post || row.decision.optionalString != duty ||
            !row.campaignId.isNull || !(0...max(0, tick)).contains(row.issuedTick.safeOptionalInt ?? -1) {
            row.issuedTick = JS(tick)
        }
        row.targetId = JS(post)
        row.campaignId = .null
    }

    /// Start the wait only when the unit actually gathers. In transit the
    /// pledge reserves a place in the column but contributes no waiting time.
    static func acceptRally(_ row: JS, post: String, goal: String, tick: Int, arrived: Bool, changed: Bool) {
        let same = !changed && row.fieldString("decision") == "staging" &&
            row.pledge.optionalString == goal && row.targetId.optionalString == post
        if !arrived {
            row.pledgeTick = .null
        } else if !same || !(0...max(0, tick)).contains(row.pledgeTick.safeOptionalInt ?? -1) {
            row.pledgeTick = JS(tick)
        }
        row.pledge = JS(goal)
        holdAssignment(row, post: post, duty: "staging", tick: tick, changed: !same)
    }

    /// Allow the first change of post and a local halt. Only interrupt a chain
    /// of recurring autonomous moves, with the last one still owning the trip.
    static func keepBorderMarch(army: JS, row: JS, regimes: JS, duty: WarCouncil.Duty,
                                here: Int, post: Int, city: Int, travel: ArmyTravel, capitalThreatened: Bool,
                                quietPost: (Int) -> Bool, friendlyCell: (Int) -> Bool) -> Bool {
        guard case .hold(let next) = duty, next != post, next != here, !capitalThreatened,
              regimes.enabled.isTruthy, army.fieldString("status") == "idle",
              // The council also uses .hold for a badly depleted force returning to safety.
              (army.optFieldNumber("morale") ?? 80) >= 26, (army.optFieldNumber("supplies") ?? 100) >= 26,
              row.fieldString("decision") == "guarding", (row.campaignId.safeOptionalInt ?? -1) < 0,
              let id = army.optFieldString("id"), !id.isEmpty,
              regimes.manualOrders[id].isNull, regimes.manualArmies[id].isNull,
              regimes.armyWaypoints[id].optionalArray?.isEmpty != false, regimes.campaignOrders[id].isNull,
              travel.status == .moving, travel.nodes.last == city, travel.nodes.indices.contains(travel.leg)
        else { return false }
        let history = row.orderReceipts.asArray
        guard let receipt = history.last, receipt.source.optionalString == "auto",
              receipt.action.optionalString == "move", let issued = row.issuedTick.safeOptionalInt,
              receipt.tick.safeOptionalInt == issued, let target = row.targetId.optionalString,
              !target.isEmpty, receipt.targetId.optionalString == target,
              let prior = history.dropLast().last, prior.source.optionalString == "auto",
              prior.action.optionalString == "move", let earlier = prior.tick.safeOptionalInt,
              earlier >= 0, earlier < issued, let old = prior.targetId.optionalString,
              !old.isEmpty, old != target, let from = receipt.from.optionalString,
              !from.isEmpty, from == prior.to.optionalString,
              quietPost(post), quietPost(next) else { return false }
        return travel.nodes[travel.leg...].allSatisfy(friendlyCell)
    }

    static func annotateOrder(_ row: JS, tick: Int, reason: String) {
        guard row.issuedTick.safeOptionalInt == tick, let target = row.targetId.optionalString,
              let event = row.orderReceipts.asArray.last, event.tick.safeOptionalInt == tick,
              event.targetId.optionalString == target, event.reason.isNull,
              event.source.optionalString == "auto" || event.source.optionalString == "retreat"
        else { return }
        event.reason = JS(String(reason.prefix(160)))
    }


    /// A strategic proposal must not claim a player route, an accepted passage,
    /// a regrouping column or another live campaign merely because it is on land.
    static func availableForOperation(_ r: JS, id: String, day: Int, manual: Set<String>) -> Bool {
        guard !manual.contains(id), r.regimes.manualOrders[id].isNull, r.regimes.manualArmies[id].isNull,
              r.regimes.armyWaypoints[id].optionalArray?.isEmpty != false,
              r.regimes.mergingInto[id].isNull, r.reorganization.active[id].isNull,
              !CarrierTransit.inService(r, id) else { return false }
        let camp = r.regimes.campaignOrders[id]
        return camp.isNull || (camp.untilDay.safeOptionalInt ?? -1) < day
    }

    /// Later planners see an idle formation at its rally as an available reserve.
    /// Protect only a live post and a still-hostile goal, never a stale order label.
    static func isRestingOrGathering(_ r: JS, here: Armies.Located, soa: WorldSoA) -> Bool {
        guard UnitKinds.enabled, r.regimes.enabled.isTruthy else { return false }
        let a = here.army
        let id = a.fieldString("id"), row = r.armyAutonomy.armies[id]
        let nid = a.fieldString("nationId")
        let iq = Regimes.tacticalIQ(r, nation: nid)
        let prof = AIProfile.evaluate(r, nationId: nid, soa: soa)
        let troops = a.fieldNumber("troops")
        let fullStr = max(1.0, r.tactics.isNull ? troops : (r.tactics.forces[id].fullStrength.optionalNumber ?? troops))
        let ratio = max(0.0, min(1.0, troops / fullStr))
        if WarCouncil.restReasonWithHysteresis(
            morale: a.optFieldNumber("morale") ?? 80,
            supplies: a.optFieldNumber("supplies") ?? 100,
            troopRatio: ratio,
            retreatMorale: max(iq.retreatMorale, prof.retreatThreshold * 95.0),
            retreatTroopFloor: prof.retreatThreshold,
            wasResting: row.resting.isTruthy
        ) != nil { return true }
        guard row.fieldString("decision") == "staging",
              let pledge = row.pledge.optionalString, let goal = soa.provIndex[pledge],
              let postID = row.targetId.optionalString, let post = soa.provIndex[postID],
              let nation = soa.nationIndex[nid],
              Int(soa.provController[post]) == nation, soa.isAtWar(nation, Int(soa.provController[goal])),
              r.armyPositions.records[id] === here.travel, let bridge = Armies.bridge else { return false }
        let province = here.province.flatMap { soa.provIndex[$0.fieldString("id")] }
        return WarCouncil.activePost(post, travel: bridge.travel(here.travel), province: province,
                                     targetCell: { bridge.graph.targetCell(province: $0) }) != nil
    }

    /// issueArmyOrderOwned47 (autonomous source). Returns whether the order was valid.
    @discardableResult
    static func issue(_ r: JS, _ id: String, _ action: Action, player: Bool = false, space preSpace: [Armies.Located]? = nil, here preHere: Armies.Located? = nil, soa: WorldSoA? = nil, presentAtIdx: [[JS]]? = nil, bypassLock: Bool = false, coordinatedReason: String? = nil, assignment: String? = nil, landingSea: Int? = nil) -> Bool {
        // Several planning passes can share one spatial snapshot. An intervening
        // order has already replaced its origin. Never rewind to that old point.
        if !player, let preHere, r.regimes.enabled.isTruthy,
           preHere.army.fieldString("id") != id || r.armyPositions.records[id] !== preHere.travel { return false }
        let dayNow = (!player && !bypassLock) ? r.world.day.asInt : 0
        if !player && !bypassLock {
            switch action {
            case .halt:
                if !UnifiedMilitaryDirector.shouldAcceptHalt(r, armyId: id, authority: .tactical, day: dayNow) {
                    recordOrder(r, id, action, player: false, rejected: true)
                    return false
                }
            case .move(let targetIdx, let isRetreat):
                let nationIdx: Int?
                if let soa, let nid = preHere?.army.fieldString("nationId") {
                    nationIdx = soa.nationIndex[nid]
                } else {
                    nationIdx = nil
                }
                let auth: UnifiedMilitaryDirector.OrderAuthority = isRetreat ? .emergency : .tactical
                let score: Double = isRetreat ? 88.0 : 50.0
                if !UnifiedMilitaryDirector.shouldAcceptOrder(r, armyId: id, nationIdx: nationIdx,
                        targetProvinceIdx: targetIdx, authority: auth, score: score, soa: soa, day: dayNow,
                        startingRetreat: isRetreat && preHere?.army.fieldString("status") == "idle") {
                    recordOrder(r, id, action, player: false, rejected: true)
                    return false
                }
            }
        }
        guard case .success(let value) = resolve(r, id, action, player: player, space: preSpace, here: preHere, soa: soa, presentAtIdx: presentAtIdx, landingSea: landingSea) else { return false }
        if let landingSea {
            // A land detour or a different sea cannot be reported as a launch
            // under the escort chosen by this operation.
            guard landingSea >= 0, let bridge = Armies.bridge, let sea = Naval.sea,
                  let water = bridge.travel(value.travel).nodes.first(where: bridge.graph.isSea),
                  bridge.graph.faces.indices.contains(water),
                  sea.component(Int(bridge.graph.faces[water])) == landingSea else { return false }
        }
        guard let a = preHere?.army ?? r.world.armies.asArray.first(where: { $0.id.asString == id }) else { return false }
        recordOrder(r, id, action, player: player, coordinated: bypassLock, coordinatedReason: coordinatedReason)
        r.armyPositions.records[id] = value.travel
        a.route = .array(); a.progress = JS(0)
        let retreat: Bool
        if case .move(_, let requested) = action { retreat = requested }
        else { retreat = a.fieldString("status") == "retreating" }
        let startsRetreat = retreat && a.fieldString("status") != "retreating"
        let status = value.travel.status.asString
        if retreat && ["arrived", "halted"].contains(status) {
            // 仅在撤退并立即停驻/到达时才需安全核验，免除 99% 常规进军无谓重扫全图 548 支军队！
            let spaceNow = preSpace ?? Armies.space(r)
            let hereNow = preHere ?? spaceNow.first { $0.army.id.asString == id }
            let safe = hereNow.map { safeRetreatEnd(r, $0, spaceNow) } ?? false
            a.status = JS(safe ? "idle" : "retreating")
        } else {
            a.status = JS(retreat ? "retreating" : "idle")
        }
        if startsRetreat && a.fieldString("status") == "retreating" && UnitKinds.enabled && r.regimes.enabled.isTruthy {
            BattleNoticeJournal.record(r, .retreat, province: Daily.battleProvince(r, id: id, legacy: ""), army: id)
        }
        // Other directors do not call selection.note(). Only bind an explicitly
        // supplied assignment to a trip after both arbitration and routing pass.
        // Coordinated non-retreat orders with explicit assignment (e.g. OperationalAI
        // port staging or amphibious launch) must also write back targetId/decision so
        // ArmyOrders and AIWatchdog recognize their post instead of pulling them inland.
        if !player, r.regimes.enabled.isTruthy, case .move(let q, let withdrawing) = action,
           (bypassLock && (withdrawing || assignment != nil)) || (!bypassLock && coordinatedReason?.isEmpty == false) {
            let record = r.armyAutonomy.armies[id]
            if !record.isNull {
                cancelHomeWait(r, id)
                if withdrawing { MarchProgress.forgetOrders(record) }
                record.targetId = r.world.provinces[q].id.clone()
                record.issuedTick = r.clock.tick.clone()
                record.campaignId = .null
                record.pledge = .null
                record.pledgeTick = .null
                record.decision = JS(withdrawing ? "returning" : assignment ?? "marching")
                record.reason = record.orderReceipts.asArray.last?.reason.clone() ?? .null
            }
        }
        r.battles.plans.delete(id)
        if player {
            takeover(r, id)
        } else if !bypassLock {
            switch action {
            case .halt:
                UnifiedMilitaryDirector.clearCommitment(r, armyId: id)
            case .move(let targetIdx, let isRetreat):
                if r.regimes.enabled.isTruthy {
                    let row = r.armyAutonomy.armies[id]
                    if isRetreat {
                        MarchProgress.forgetOrders(row)
                    } else if !row.isNull, let soa, let ni = soa.nationIndex[a.fieldString("nationId")], soa.hasAnyWar[ni] != 0,
                              MarchProgress.observe(row, key: "orderTrail", value: targetIdx, day: dayNow) {
                        row.loopUntil = .int(dayNow + 4)
                    }
                }
                if status == "moving" {
                    let estDays = max(5, min(14, (value.travel.nodes.length + 1) / 2))
                    UnifiedMilitaryDirector.recordCommitment(
                        r,
                        armyId: id,
                        targetProvinceIdx: targetIdx,
                        authority: isRetreat ? .emergency : .tactical,
                        score: isRetreat ? 88.0 : 50.0,
                        commitDays: isRetreat ? max(5, min(10, estDays)) : max(6, min(14, estDays)),
                        day: dayNow
                    )
                }
            }
        }
        var halt = false; if case .halt = action { halt = true }
        Daily.event(r, "order", "\(a.name.asString)\(halt ? "停止行军" : "前往" + value.name)", "军令从实际海陆位置生效；连续经过相邻地块，停止或改令不回跳旧城市。")
        Vassals.bump(r.armyPositions)
        return true
    }
    static func cancelHomeWait(_ r: JS, _ id: String) {
        let row = r.armyAutonomy.armies[id]
        clearHomeReview(row)
        if row.optFieldNumber("homeBlockedAt") != nil {
            row.delete("homeBlockedAt")
            row.delete("homeBlockedProvince")
        }
    }
    // 同一时钟内玩家改变通行关系，下一条手令必须按新权限验路。
    static func invalidatePassage() {
        clearExits()
        lastResolve = nil
        embarkPortCache = nil
        traverseTableCache = nil
    }
    /// Alliance changes invalidate a previous denial, not an active journey. Keep
    /// no-route until the scheduler actually resolves it. Never claim a road opened.
    static func allianceChanged(_ r: JS, members: Set<String>) {
        invalidatePassage()
        guard r.regimes.enabled.isTruthy, !members.isEmpty, !r.armyAutonomy.armies.isNull else { return }
        let manual = Set(r.voyages.manualArmies.asArray.map(\.asString))
        for unit in r.world.armies.asArray where members.contains(unit.fieldString("nationId")) {
            let id = unit.fieldString("id"), row = r.armyAutonomy.armies[id]
            guard row.fieldString("decision") == "no-route",
                  !manual.contains(id), r.regimes.manualOrders[id].isNull, r.regimes.manualArmies[id].isNull,
                  r.regimes.mergingInto[id].isNull, !CarrierTransit.inService(r, id),
                  r.armyPositions.records[id].fieldString("status") != "moving" else { continue }
            cancelHomeWait(r, id)
            clearReturnSearch(row)
            if !r.regimes.campaignOrders[id].isNull { r.regimes.campaignOrders[id].delete("retryTick") }
            row.reason = JS("盟约已变，等待重新核对通行路线。")
            row.nextTick = r.clock.tick.clone()
        }
    }
    /// playerTakeover: the army leaves autonomy; an expedition it carried is released.
    static func takeover(_ r: JS, _ id: String) {
        cancelHomeWait(r, id)
        MarchProgress.forgetOrders(r.armyAutonomy.armies[id])
        OperationalAI.releasePassageOnTakeover(r, armyID: id, replacedTravel: true)
        if !r.regimes.watchdog.units.isNull { r.regimes.watchdog.units.delete("a:" + id) }
        MotionSmoothingV178.cancelConvergence(r, donorId: id)
        UnifiedMilitaryDirector.clearCommitment(r, armyId: id)
        UnifiedMilitaryDirector.clearProvinceAvoidance(r, armyId: id)
        if !r.regimes.isNull && !r.regimes.portStaging.isNull { r.regimes.portStaging.delete(id) }
        if !r.armyAutonomy.armies[id].isNull { r.armyAutonomy.armies[id].delete("resting") }
        let s = r.voyages
        if !s.manualArmies.asArray.contains(where: { $0.asString == id }) { s.manualArmies.push(JS(id)) }
        for (nation, mission) in s.missions.objectEntries where mission.armyId.optionalString == id {
            s.missions.delete(nation); s.nextCheck[nation] = JS(r.clock.tick.asNumber + 120)
            let d = JS.object(); d.atTick = r.clock.tick.clone(); d.text = JS("玩家已接管该远征，自动调度不覆盖手动军令。"); s.decisions[nation] = d
            let fleetId = mission.fleetId.optionalString
            if ["assembling", "returning"].contains(mission.phase.optionalString ?? ""), !s.manualFleets.asArray.contains(where: { $0.optionalString == fleetId }),
               !r.transports.cargo.asArray.contains(where: { $0.fleetId.optionalString == fleetId }),
               let fleet = r.navy.fleets.asArray.first(where: { $0.id.optionalString == fleetId }), fleet.status.asString != "lost" { fleet.patrol = JS(true) }
        }
        Vassals.bump(s)
    }
    static func reason(_ r: JS, _ id: String, _ action: Action, space: [Armies.Located]? = nil, here: Armies.Located? = nil, soa: WorldSoA? = nil, presentAtIdx: [[JS]]? = nil) -> String? {
        let value = resolve(r, id, action, space: space, here: here, soa: soa, presentAtIdx: presentAtIdx)
        lastResolve = (WeakRun(r), id, action, r.armyPositions.revision.asNumber, r.clock.tick.asNumber, value)
        if case .failure(let e) = value { return e.reason }
        return nil
    }

    // MARK: Enemies (regularCampaigns47, stateBorderReader55)
    static func enemies(_ r: JS, _ nation: String, idToNation preIdToNation: [Int: String]? = nil, nationToId preNationToId: [String: Int]? = nil, soa: WorldSoA? = nil) -> [(nation: String, campaign: Int)] {
        let ownIndex = soa?.nationIndex[nation] ?? -1
        if let soa, ownIndex < 0 || soa.hasAnyWar[ownIndex] == 0 { return [] }
        let own: Int
        let idToNation: [Int: String]
        if let m1 = preIdToNation, let m2 = preNationToId {
            guard let o = m2[nation] else { return [] }
            own = o; idToNation = m1
        } else {
            let ids = r.nativeWars.nationIds.asArray
            var m = [Int: String](minimumCapacity: ids.count)
            var foundOwn: Int? = nil
            for row in ids {
                let sid = row[0].asInt, nid = row[1].asString
                if m[sid] == nil { m[sid] = nid }
                if foundOwn == nil && nid == nation { foundOwn = sid }
            }
            guard let o = foundOwn else { return [] }
            own = o; idToNation = m
        }
        var out = [(nation: String, campaign: Int)]()
        // 平叛 (本作规则，对应原作 Army.FindRebelProvinceWithHighPriority)：本作世界里内战（叛乱、独立）的
        // 敌国同样是军队的作战目标。原先只算常规战争，叛军与母国的军队互不进攻，内战永不结束；
        // 到第十余年几乎每个大国都挂着几场打不完的内战，又因“在战”与“兵力被牵制”不再对外宣战，全图停摆。
        let rebels = !r.regimes.isNull && r.regimes.enabled.isTruthy
        for c in r.nativeWars.campaigns.asArray where c.endedTick.isNull && (rebels || !c.internal.isTruthy) {
            let parts = c.participants.asArray
            guard let p = parts.first(where: { $0.stateId.asInt == own }) else { continue }
            let mySide = p.side.asInt
            for e in parts where e.side.asInt != mySide {
                guard let id = idToNation[e.stateId.asInt] else { continue }
                let warring = soa.map { $0.isAtWar(ownIndex, $0.nationIndex[id] ?? -1) } ?? RunWindow.atWar(r, nation, id)
                if warring && !out.contains(where: { $0.nation == id }) { out.append((id, c.id.asInt)) }
            }
        }
        return out
    }
    static func stateBorders(_ r: JS, _ nation: String, _ regular: Set<String>, owned: [Int]? = nil, soa: WorldSoA? = nil) -> [Int] {
        var out = [Int](), seen = Set<Int>()
        if let soa, let owned, let myIdx = soa.nationIndex[nation] {
            let pCount = soa.provinceCount, nIds = soa.nationIds, nCount = nIds.count, pCtrl = soa.provController
            guard !regular.isEmpty && !owned.isEmpty else { return [] }
            var targets = [Bool](repeating: false, count: nCount)
            for id in regular { if let index = soa.nationIndex[id] { targets[index] = true } }
            var visited = [Bool](repeating: false, count: pCount)
            for p in owned {
                guard CombatReader.borders.indices.contains(p) else { continue }
                for q in CombatReader.borders[p] where q >= 0 && q < pCount {
                    let qc = Int(pCtrl[q])
                    if qc >= 0 && qc != myIdx && qc < nCount && targets[qc] && !visited[q] {
                        visited[q] = true
                        out.append(q)
                    }
                }
            }
            return out
        }
        let provs = r.world.provinces.asArray
        for (p, province) in provs.enumerated() where province.controller.asString == nation {
            guard CombatReader.borders.indices.contains(p) else { continue }
            for q in CombatReader.borders[p] where q >= 0 && q < provs.count {
                let c = provs[q].controller.asString
                if c != nation && regular.contains(c) && seen.insert(q).inserted { out.append(q) }
            }
        }
        return out
    }

    // MARK: Garrison (native-war army-deployment)
    static func chooseIdle(
        _ r: JS,
        _ a: JS,
        owned: [Int],
        home: Int,
        geo: Geography,
        garrisonCount preGarrison: [String: Int]? = nil,
        nationTroops preTroops: [String: Double]? = nil,
        garrisonCountIdx preGarrisonIdx: ContiguousArray<Int>? = nil,
        nationTroopsIdx preTroopsIdx: ContiguousArray<Double>? = nil,
        soa: WorldSoA? = nil,
        capitalProvinceIdx: Int? = nil
    ) -> Int? {
        let nation = a.nationId.asString, w = r.world
        let app = !r.regimes.isNull && r.regimes.enabled.isTruthy
        let provs = w.provinces.asArray
        let hasSoACsr = (soa != nil && soa!.provinceCount == provs.count && soa!.adjOffsets.count == provs.count + 1)
        let soaCtrl: ContiguousArray<Int32> = hasSoACsr ? soa!.provController : []
        let myIdx = hasSoACsr ? (soa?.nationIndex[nation] ?? -1) : -1
        let useIntSoA = hasSoACsr && myIdx >= 0
        let cp: Int?
        if let capIdx = capitalProvinceIdx {
            cp = capIdx >= 0 ? capIdx : nil
        } else {
            let capitalId = w.nations.asArray.first { $0.id.asString == nation }?.capitalId.optionalString
            cp = w.cities.asArray.first { $0.id.optionalString == capitalId }.flatMap { c in index(r, c.provinceId.asString) }
        }
        func isMine(_ q: Int) -> Bool {
            if useIntSoA { return Int(soaCtrl[q]) == myIdx }
            return provs[q].fieldString("controller") == nation
        }
        func hasAccProv(_ q: Int) -> Bool {
            if useIntSoA, let soa {
                let c = Int(soaCtrl[q])
                return c >= 0 && soa.hasAccess(myIdx, c)
            }
            let other = provs[q].fieldString("controller")
            if let soa { return soa.hasAccess(nation, other) }
            return RunWindow.access(r, nation, other)
        }
        var area = Set<Int>()
        if let cp, isMine(cp) {
            area.insert(cp)
            if hasSoACsr, let soa {
                for e in Int(soa.adjOffsets[cp])..<Int(soa.adjOffsets[cp + 1]) {
                    let q = Int(soa.adjList[e])
                    if isMine(q) { area.insert(q) }
                }
            } else {
                for id in provs[cp].neighbors.asArray { if let q = index(r, id.asString), isMine(q) { area.insert(q) } }
            }
        }
        let fallbackGarrison: [String: Int]?
        let fallbackTroops: [String: Double]?
        if preGarrisonIdx != nil && preTroopsIdx != nil {
            fallbackGarrison = nil; fallbackTroops = nil
        } else if let g = preGarrison, let t = preTroops {
            fallbackGarrison = g; fallbackTroops = t
        } else {
            var gc = [String: Int]()
            var nt = [String: Double]()
            for x in w.armies.asArray where x.troops.asNumber > 0 {
                if let gid = r.armyAutonomy.armies[x.id.asString].garrisonId.optionalString {
                    gc[gid, default: 0] += 1
                }
                if app { nt[x.nationId.asString, default: 0] += x.troops.asNumber }
            }
            fallbackGarrison = gc; fallbackTroops = nt
        }
        let myTroops: Double
        if let tIdx = preTroopsIdx, myIdx >= 0 && myIdx < tIdx.count {
            myTroops = max(1.0, tIdx[myIdx])
        } else {
            myTroops = max(1.0, fallbackTroops?[nation] ?? 1.0)
        }
        var priority = [(Int, Double)](), secondary = [(Int, Double)]()
        func weight(_ p: Int) -> Double { geo.coasts.contains(p) ? 0.5 : 2 }
        func targeting(_ p: Int) -> Int {
            if let gIdx = preGarrisonIdx, p >= 0 && p < gIdx.count { return gIdx[p] }
            return fallbackGarrison?[provs[p].fieldString("id")] ?? 0
        }
        var nsBuf = [Int]()
        nsBuf.reserveCapacity(12)
        for p in owned {
            nsBuf.removeAll(keepingCapacity: true)
            if hasSoACsr, let soa {
                for e in Int(soa.adjOffsets[p])..<Int(soa.adjOffsets[p + 1]) { nsBuf.append(Int(soa.adjList[e])) }
            } else {
                for nb in provs[p].neighbors.asArray { if let qi = index(r, nb.asString) { nsBuf.append(qi) } }
            }
            var hasForeign = false
            var hasAlly = false
            for q in nsBuf {
                if !isMine(q) {
                    hasForeign = true
                    if hasAccProv(q) { hasAlly = true }
                }
            }
            let border = geo.coasts.contains(p) || hasForeign
            if !border || area.contains(p) { continue }
            if targeting(p) >= (hasAlly ? 1 : 4) { continue }
            var wVal = hasAlly ? f(0.2) : weight(p)
            // App 规则边防警觉：面向非盟友强邻的边境权重提至 2.5~3.2×，平时自动屯兵于主要威胁方向
            if app && hasForeign && !hasAlly {
                var rivalPower = 0.0
                for q in nsBuf {
                    if !isMine(q) && !hasAccProv(q) {
                        if useIntSoA, let tIdx = preTroopsIdx {
                            let c = Int(soaCtrl[q])
                            if c >= 0 && c < tIdx.count { rivalPower = max(rivalPower, tIdx[c]) }
                        } else {
                            let other = provs[q].fieldString("controller")
                            rivalPower = max(rivalPower, fallbackTroops?[other] ?? 0)
                        }
                    }
                }
                if rivalPower >= myTroops * 0.45 {
                    wVal = f(wVal * (rivalPower >= myTroops * 0.9 ? 3.2 : 2.2))
                }
            }
            if hasForeign { priority.append((p, wVal)) } else { secondary.append((p, wVal)) }
        }
        for p in owned where area.contains(p) && targeting(p) < 4 { priority.append((p, weight(p))) }
        let random = ArmyAutonomy.garrisonRandom("\(w.custom.seed.asString)/\(a.id.asString)/\(w.day.asInt)/garrison47")
        let list = !priority.isEmpty && !secondary.isEmpty ? (f(random()) < f(0.18) ? secondary : priority) : !priority.isEmpty ? priority : secondary
        if list.isEmpty {
            if owned.contains(home) { return home }
            return owned.isEmpty ? nil : owned[min(owned.count - 1, Int((random() * Double(owned.count)).rounded(.down)))]
        }
        var total = 0.0; for p in list { total = f(total + p.1) }
        if total <= 0 { return list[min(list.count - 1, Int((random() * Double(list.count)).rounded(.down)))].0 }
        let draw = f(f(random()) * total)
        var sum = 0.0
        for p in list { sum = f(sum + p.1); if sum >= draw { return p.0 } }
        return list.last?.0
    }
    static func index(_ r: JS, _ id: String) -> Int? { RunWindow.provinceIndexById(r)[id] }

    // MARK: The batch (army-batch47 consumeArmyBatch47, issueArmySelection47)
    private static func landCampaign(_ order: JS) -> Bool {
        guard !order.isNull, !order.amphibious.isTruthy, !order.capturedHarbour.isTruthy,
              order.passage.isNull else { return false }
        let role = order.role.optionalString ?? "assault"
        return role == "assault" || role == "reinforce"
    }

    enum LandCampaignReview { case keep, markFriendly, lostRelief, neutral }

    /// Old saves can call a deliberate counterattack "reinforce". A hostile
    /// target alone is not evidence of a change since the order was issued.
    static func reviewLandCampaign(role: String, wasFriendly: Bool, friendly: Bool, hostile: Bool) -> LandCampaignReview {
        if friendly { return role == "reinforce" && !wasFriendly ? .markFriendly : .keep }
        if role == "reinforce" && wasFriendly { return .lostRelief }
        return hostile ? .keep : .neutral
    }

    /// The latest accepted receipt, rather than the display label alone, proves
    /// that this exact march was a friendly relief. A new order replaces it.
    private static func lostCouncilPost(_ r: JS, id: String, soa: WorldSoA) -> Int? {
        let row = r.armyAutonomy.armies[id]
        let decision = row.optFieldString("decision")
        guard decision == "supporting" || decision == "guarding", r.regimes.campaignOrders[id].isNull,
              let receipt = row.orderReceipts.asArray.last, let nation = receipt.reliefNation.optionalString,
              let pid = receipt.targetId.optionalString, row.targetId.optionalString == pid,
              let issued = row.issuedTick.safeOptionalInt, issued == receipt.tick.safeOptionalInt,
              let p = soa.provIndex[pid], let ni = soa.nationIndex[nation] else { return nil }
        let owner = Int(soa.provController[p])
        if soa.hasAccess(ni, owner) || (soa.nationIds.indices.contains(owner) && RunWindow.access(r, nation, soa.nationIds[owner])) { return nil }
        let lock = r.regimes.cmdLock[id]
        if (lock.u.safeOptionalInt ?? 0) > r.world.day.asInt {
            let rank = lock.a.safeOptionalInt
            guard lock.t.safeOptionalInt == p,
                  rank == UnifiedMilitaryDirector.OrderAuthority.tactical.rawValue ||
                  (rank == UnifiedMilitaryDirector.OrderAuthority.emergency.rawValue && receipt.source.optionalString == "coordination")
            else { return nil }
        }
        return p
    }

    /// Only protect the part already inside the destination cell, including
    /// a short, same-cell approach. A different point or a blocked trip may be replanned.
    static func enteringPost(_ trip: ArmyTravel, at cell: Int, post: Int, city: TravelPoint) -> Bool {
        guard trip.status == .moving, cell == post, trip.nodes.last == post else { return false }
        if trip.nodes.count == 1 { return trip.destination == city }
        return trip.leg == trip.nodes.count - 2 && trip.crossed
            && (trip.destination == nil || trip.destination == city)
    }

    /// issueArmyBatchOrders47: whether any army was selected this frame.
    @discardableResult
    public static func issueBatch(_ r: JS) -> Bool {
        let app = !r.regimes.isNull && r.regimes.enabled.isTruthy
        let s = r.armyBatch
        if s.isNull || r.clock.tick.asNumber == s.lastTick.asNumber { return false }
        // App worlds: fifteen armies every third frame instead of five every frame. As many armies get
        // their orders in a day, and the whole map is read a third as often to give them.
        if app && r.clock.tick.asNumber - s.lastTick.asNumber < 60 && r.clock.tick.asNumber > s.lastTick.asNumber { return false }
        let allArmies = r.world.armies.asArray
        var live = [String]()
        live.reserveCapacity(allArmies.count)
        var resumedExits = [String]()
        var nationsWithArmies = Set<String>()
        for a in allArmies where a.fieldNumber("troops") > 0 {
            let status = a.fieldString("status")
            if status == "destroyed" { continue }
            let id = a.fieldString("id")
            live.append(id)
            // A newly reopened edge can still lead to a lost city. The ordinary
            // fast lane excludes movers and peaceful nations. Recheck up to six
            // such withdrawals per pass, without consuming the normal cursor.
            if app, resumedExits.count < 6, status == "retreating" {
                let row = r.armyAutonomy.armies[id]
                if row.reviewResumedExit.isTruthy {
                    row.delete("reviewResumedExit")
                    if r.armyPositions.records[id].fieldString("status") == "moving",
                       !r.voyages.manualArmies.asArray.contains(where: { $0.optionalString == id }),
                       r.regimes.manualOrders[id].isNull, r.regimes.manualArmies[id].isNull,
                       r.regimes.armyWaypoints[id].optionalArray?.isEmpty != false,
                       r.regimes.mergingInto[id].isNull, r.regimes.campaignOrders[id].isNull,
                       !CarrierTransit.inService(r, id) { resumedExits.append(id) }
                }
            }
            if app { nationsWithArmies.insert(a.fieldString("nationId")) }
        }
        // v15.0.0 / v27.0.0：仅对仍存在活军的灭亡国清理溃军，且仅当实际清理了溃军时才重筛 live 列表！
        if app, !r.chronicle.isNull, !nationsWithArmies.isEmpty {
            var clearedAny = false
            for nid in nationsWithArmies where r.chronicle.ended.has(nid) {
                Government.clearCollapsedArmies(r, nid)
                clearedAny = true
            }
            if clearedAny {
                live = r.world.armies.asArray.filter { $0.fieldNumber("troops") > 0 && $0.fieldString("status") != "destroyed" }.map { $0.fieldString("id") }
            }
        }
        var cursor = s.cursor.asInt, selected = [String]()
        // 帧长超过 60 刻时每批按比例多给几支军队下令：每日重新评估的军队数与帧长无关（AI 反应速度不变）。
        let perBatch = 15 * max(1, (Daily.frameTicks(r) ?? 60) / 60)
        if !live.isEmpty {
            if app && UnitKinds.enabled {
                // v15.0.0/v39.0.8 战时前线快车道（复用 WorldSoA.hasAnyWar 零 relations 重扫！）
                let fastSoA = WorldSoA.shared(for: r)
                var picked = Set<String>()
                if fastSoA.warCount > 0 {
                    let tickNow = r.clock.tick.asInt
                    let autoArmies = r.armyAutonomy.armies
                    let posRecords = r.armyPositions.records
                    let manualSet = r.voyages.manualArmies.length == 0 ? Set<String>() : Set(r.voyages.manualArmies.asArray.map(\.asString))
                    let fastCap = min(28, max(14, perBatch))
                    let nIdxMap = fastSoA.nationIndex
                    let hasWarArr = fastSoA.hasAnyWar
                    for a in allArmies where a.fieldNumber("troops") > 0 {
                        let st = a.fieldString("status")
                        if st == "destroyed" || st == "fighting" { continue }
                        if selected.count >= fastCap { break }
                        let nid = a.fieldString("nationId")
                        guard let ni = nIdxMap[nid], ni < hasWarArr.count, hasWarArr[ni] != 0 else { continue }
                        let aid = a.fieldString("id")
                        if manualSet.contains(aid) { continue }
                        if autoArmies[aid].nextTick.asInt > tickNow { continue }
                        let trStatus = posRecords[aid].optFieldString("status") ?? "arrived"
                        if trStatus != "moving" && picked.insert(aid).inserted {
                            selected.append(aid)
                        }
                    }
                }
                let todayDay = r.world.day.asInt
                for _ in 0..<min(perBatch, live.count) {
                    if cursor >= live.count { cursor = 0 }
                    let aid = live[cursor]
                    cursor += 1
                    if UnifiedMilitaryDirector.isMovingUnderOperationalLock(r, armyId: aid, day: todayDay) {
                        // Revisit only the matching campaign. A stale campaign must
                        // not supersede a newer destination or emergency order.
                        let lock = r.regimes.cmdLock[aid], order = r.regimes.campaignOrders[aid]
                        if lock.a.safeOptionalInt == UnifiedMilitaryDirector.OrderAuthority.emergency.rawValue {
                            guard lostCouncilPost(r, id: aid, soa: fastSoA) != nil else { continue }
                        } else {
                            guard lock.a.safeOptionalInt == UnifiedMilitaryDirector.OrderAuthority.operational.rawValue,
                                  landCampaign(order), let target = order.targetId.optionalString,
                                  let index = fastSoA.provIndex[target], lock.t.safeOptionalInt == index else { continue }
                        }
                    }
                    if picked.insert(aid).inserted { selected.append(aid) }
                }
            } else {
                for _ in 0..<(app ? min(perBatch, live.count) : 5) { if cursor >= live.count { cursor = 0 }; selected.append(live[cursor]); cursor += 1 }
            }
        }
        for id in resumedExits where !selected.contains(id) && live.contains(id) { selected.append(id) }
        s.cursor = JS(cursor); s.lastTick = r.clock.tick.clone(); s.calls = JS(s.calls.asNumber + Double(selected.count))
        if selected.isEmpty { return false }
        selection(r, selected)
        return true
    }
    static func selection(_ r: JS, _ ids: [String]) {
        guard let bridge = Armies.bridge else { return }
        let g = bridge.graph, state = r.armyAutonomy, geo = Profile.measure("o.geo") { geography(r, bridge) }, tick = r.clock.tick.asInt
        let batchSoA = WorldSoA.shared(for: r)
        let space = Profile.measure("t.space") { Armies.space(r) }
        let held: Set<String>
        if r.forceContacts.pairs.length == 0 {
            held = []
        } else {
            var hSet = Set<String>()
            for c in r.forceContacts.pairs.asArray {
                hSet.insert(c.fieldString("a"))
                hSet.insert(c.fieldString("b"))
            }
            held = hSet
        }
        let ports = portProvinceIds(r)
        // Only the states of this batch's armies (v15.0.0/v30.0.0/v35.0.0：持久化 WorldSoA + 整型索引免字符串字典堆分配！).
        let hasAnyWarGlobal = batchSoA.warCount > 0
        let appRegimesEnabled = !r.regimes.isNull && r.regimes.enabled.isTruthy
        var warMapsBuilt = false
        var warIdToNation = [Int: String]()
        var warNationToId = [String: Int]()
        func ensureWarMaps() {
            if warMapsBuilt { return }
            warMapsBuilt = true
            for row in r.nativeWars.nationIds.asArray {
                let sid = row[0].asInt, nid = row[1].asString
                if warIdToNation[sid] == nil { warIdToNation[sid] = nid }
                if warNationToId[nid] == nil { warNationToId[nid] = sid }
            }
        }
        let soaNationIdxEarly = batchSoA.nationIndex
        let soaHasAnyWarEarly = batchSoA.hasAnyWar
        var enemyMaps = [String: [(nation: String, campaign: Int)]]()
        var enemySets = [String: Set<String>]()
        func enemiesOf(_ n: String) -> [(nation: String, campaign: Int)] {
            if !hasAnyWarGlobal { return [] }
            if let ni = soaNationIdxEarly[n], ni < soaHasAnyWarEarly.count, soaHasAnyWarEarly[ni] == 0 { return [] }
            if let v = enemyMaps[n] { return v }
            ensureWarMaps()
            let v = enemies(r, n, idToNation: warIdToNation, nationToId: warNationToId, soa: batchSoA)
            enemyMaps[n] = v
            return v
        }
        func enemySetOf(_ n: String, _ en: [(nation: String, campaign: Int)]) -> Set<String> {
            if en.isEmpty { return [] }
            if let s = enemySets[n] { return s }
            let s = Set(en.map(\.nation))
            enemySets[n] = s
            return s
        }
        // Read once for the whole batch: snapshot CoW SoA arrays once to avoid per-access class exclusivity checks.
        let provinceList = r.world.provinces.asArray, provinceAt = batchSoA.provIndex
        let pCount = batchSoA.provinceCount, nCount = batchSoA.nationCount
        let soaProvCtrl = batchSoA.provController
        let soaProvLegal = batchSoA.provLegalOwner
        let soaNationIds = batchSoA.nationIds
        let soaNationIdx = batchSoA.nationIndex
        let soaHasAnyWar = batchSoA.hasAnyWar
        let soaProvIds = batchSoA.provIds
        let soaAdjOffsets = batchSoA.adjOffsets
        let soaAdjList = batchSoA.adjList
        let soaCenterX = batchSoA.provCenterX
        let soaCenterY = batchSoA.provCenterY
        // v20.0.0 / v27.0.0：复用城市→州索引缓存构建各国都城所在州索引表（仅遍历各国，消除每批 560 城扫描）
        var nationCapProvIdx = [String: Int](minimumCapacity: nCount)
        do {
            let cityProvIdx = cachedCityProvinceIndex(r, provinceAt: provinceAt)
            for n in r.world.nations.asArray {
                if let capCid = n.capitalId.optionalString, let pi = cityProvIdx[capCid] {
                    nationCapProvIdx[n.fieldString("id")] = pi
                }
            }
        }
        var stagingPostsCache = [String: [Int]]()
        let stateArmiesObj = state.armies
        var armyById = [String: JS](minimumCapacity: r.world.armies.length)
        var batchGarrisonCountIdx = ContiguousArray<Int>(repeating: 0, count: pCount)
        var batchNationTroopsIdx = ContiguousArray<Double>(repeating: 0, count: nCount)
        var batchHeadingOf = [String: [String: Double]]()
        var batchGuardingTarget = [String: Set<String>]() // nation|targetId -> armyIds
        for x in r.world.armies.asArray {
            let xid = x.fieldString("id")
            if armyById[xid] == nil { armyById[xid] = x }
            let xt = x.fieldNumber("troops")
            if xt > 0 && x.fieldString("status") != "destroyed" {
                let xn = x.fieldString("nationId")
                if let xnIdx = soaNationIdx[xn] {
                    batchNationTroopsIdx[xnIdx] += xt
                }
                let xrow = stateArmiesObj[xid]
                if let gid = xrow.optFieldString("garrisonId"), let gpi = provinceAt[gid] {
                    batchGarrisonCountIdx[gpi] += 1
                }
            }
        }
        let manual = r.voyages.manualArmies.length == 0 ? Set<String>() : Set(r.voyages.manualArmies.asArray.map(\.asString))
        var inbound = [String: String]()
        var threats = [String: Set<Int>]()
        var spaceById = [String: Armies.Located](minimumCapacity: space.count)
        var presentAtIdx = [[JS]](repeating: [], count: pCount)
        let gProvs = g.provinces
        for v in space {
            let aid = v.army.fieldString("id")
            if spaceById[aid] == nil { spaceById[aid] = v }
            if v.cell >= 0 && v.cell < gProvs.count {
                let pi = Int(gProvs[v.cell])
                if pi >= 0 && pi < pCount {
                    presentAtIdx[pi].append(v.army)
                    let owner = Int(soaProvCtrl[pi])
                    if appRegimesEnabled && hasAnyWarGlobal && owner >= 0 && owner < nCount,
                       let ni = soaNationIdx[v.army.fieldString("nationId")], batchSoA.isAtWar(owner, ni),
                       v.army.fieldString("status") != "retreating" {
                        threats[soaNationIds[owner], default: []].insert(pi)
                    }
                }
            }
            // Only count real inbound routes. Present troops are counted separately above.
            guard appRegimesEnabled, hasAnyWarGlobal, !manual.contains(aid),
                  v.travel.fieldString("status") == "moving", v.army.fieldString("status") == "idle",
                  r.reorganization.active[aid].isNull, !held.contains(Daily.key("army", aid)),
                  let tid = stateArmiesObj[aid].optFieldString("targetId"), let t = provinceAt[tid],
                  let city = g.targetCell(province: t), bridge.travel(v.travel).nodes.last == city,
                  !gProvs.indices.contains(v.cell) || Int(gProvs[v.cell]) != t else { continue }
            let nation = v.army.fieldString("nationId")
            inbound[aid] = tid
            batchHeadingOf[nation, default: [:]][tid, default: 0] += v.army.fieldNumber("troops")
            if stateArmiesObj[aid].fieldString("decision") == "guarding" || nationCapProvIdx[nation] == t {
                batchGuardingTarget[nation + "|" + tid, default: []].insert(aid)
            }
        }
        var lazyOwnedByIdx: [[Int]]? = nil
        func ensureOwnedByIdx() -> [[Int]] {
            if let existing = lazyOwnedByIdx { return existing }
            var built = [[Int]](repeating: [], count: nCount)
            for i in 0..<pCount {
                let cIdx = Int(soaProvCtrl[i])
                if cIdx >= 0 && cIdx < nCount {
                    built[cIdx].append(i)
                }
            }
            lazyOwnedByIdx = built
            return built
        }
        var lazyOwnedByDict: [String: [Int]]? = nil
        func ownedByDict() -> [String: [Int]] {
            if let d = lazyOwnedByDict { return d }
            let byIdx = ensureOwnedByIdx()
            var d = [String: [Int]](minimumCapacity: nCount)
            for ni in 0..<nCount where !byIdx[ni].isEmpty {
                d[soaNationIds[ni]] = byIdx[ni]
            }
            lazyOwnedByDict = d
            return d
        }
        func ownedOf(_ nation: String) -> [Int] {
            guard let ni = soaNationIdx[nation] else { return [] }
            return ensureOwnedByIdx()[ni]
        }
        func nationTroopsOf(_ nation: String) -> Double {
            guard let ni = soaNationIdx[nation] else { return 0 }
            return batchNationTroopsIdx[ni]
        }
        var bordersOf = [String: [Int]](), lostOf = [String: [Int]](), invadedOf = [String: [Int]]()
        var landBorderEnemiesOf = [String: Set<String>]()
        var protrudingMemo = ContiguousArray<Int8>(repeating: -1, count: pCount)
        @inline(__always) func isProtruding(_ p: Int) -> Bool {
            if p >= 0 && p < protrudingMemo.count {
                let c = protrudingMemo[p]
                if c >= 0 { return c != 0 }
                let v = CombatReader.protruding(r, p, soa: batchSoA)
                protrudingMemo[p] = v ? 1 : 0
                return v
            }
            return CombatReader.protruding(r, p, soa: batchSoA)
        }
        // App worlds: troops each state already has marching on each province (pre-indexed once per batch).
        var headingOf = batchHeadingOf
        var urgentSieges = Set<Int>(), besieged = Set<Int>()
        if appRegimesEnabled && hasAnyWarGlobal && !r.occupation.sieges.isNull {
            for siege in r.occupation.sieges.asArray {
                guard let province = provinceAt[siege.fieldString("provinceId")] else { continue }
                besieged.insert(province)
                let maximum = max(1, siege.maximum.optionalNumber ?? 100)
                if (siege.resistance.optionalNumber ?? maximum) <= maximum * 0.65 { urgentSieges.insert(province) }
            }
        }
        // Same headcount does not imply the same war. Invalidate only the affected nation's
        // three-day plan when a front opens, closes, or crosses the urgent siege threshold.
        func planSignature(_ n: String, _ foes: Set<String>, _ count: Int, _ troops: Double) -> String {
            let front = threats[n]?.sorted().map { (urgentSieges.contains($0) ? "!" : "") + String($0) }.joined(separator: ",") ?? ""
            var signature = [n, foes.sorted().joined(separator: ","), String(count), String(Self.warPlanTroopBand(troops)),
                             String(nationCapProvIdx[n] ?? -1), front].joined(separator: "|")
            // An ally can close the only approach without changing the number
            // of provinces held. Only active relief plans need this input.
            if !front.isEmpty, let ni = soaNationIdx[n] {
                signature += "|r720:\(batchSoA.provControllerHash)"
                let base = ni * batchSoA.wordStride
                for offset in 0..<batchSoA.wordStride {
                    signature += ":\(batchSoA.accessBits[base + offset])"
                }
            }
            return signature
        }
        // v16.7.0 军机调度（多核确定性并行）：一次性批量筛出未命中 3 日缓存的交战国，单次构建纯值只读 CouncilContext 后通过 ParallelEngine 跨核并发解算！
        var plans = [String: [String: WarCouncil.Duty]]()
        var councilContext: CouncilContext?
        let dayBucket = r.world.day.asInt / 3
        if Self.warPlanCache?.weakRun.ref !== r || Self.warPlanCache?.dayBucket != dayBucket {
            let restored = Self.restoreWarPlanCache(r, dayBucket: dayBucket)
            if restored.isEmpty, UnitKinds.enabled, !r.regimes.isNull, !r.regimes.warPlanSnap.isNull, r.regimes.warPlanSnap.bucket.asInt != dayBucket {
                r.regimes.warPlanSnap = .null
            }
            Self.warPlanCache = (WeakRun(r), dayBucket, restored)
        }
        if r.regimes.enabled.isTruthy {
            var missingJobs = [(nation: String, enemySet: Set<String>, sig: String)]()
            var seenBatchNations = Set<String>()
            for id in ids {
                guard let a = armyById[id] else { continue }
                let nation = a.fieldString("nationId")
                guard seenBatchNations.insert(nation).inserted else { continue }
                let en = enemiesOf(nation)
                guard !en.isEmpty else { continue }
                let enemySet = enemySetOf(nation, en)
                let ownCnt = ownedOf(nation).count
                let sig = planSignature(nation, enemySet, ownCnt, nationTroopsOf(nation))
                if UnitKinds.enabled, let cached = Self.warPlanCache?.byNation[nation], cached.sig == sig {
                    plans[nation] = cached.plan
                } else {
                    missingJobs.append((nation, enemySet, sig))
                }
            }
            if !missingJobs.isEmpty {
                // v28.0.0：既然本批已必须构建全图 CouncilContext，顺手把同 3 日周期内所有其余未缓存的交战国一次性并行算完并写入 warPlanCache，
                // 避免次日因 15 军轮换抽中不同交战国而连续 3 天反复重建 560 州 CouncilContext（o.ctx 次数直降 2–3×！）。
                if UnitKinds.enabled {
                    for i in 0..<nCount where soaHasAnyWar[i] != 0 {
                        let nid = soaNationIds[i]
                        guard seenBatchNations.insert(nid).inserted else { continue }
                        let en = enemiesOf(nid)
                        guard !en.isEmpty else { continue }
                        let enemySet = enemySetOf(nid, en)
                        let ownCnt = ensureOwnedByIdx()[i].count
                        let sig = planSignature(nid, enemySet, ownCnt, batchNationTroopsIdx[i])
                        if let cached = Self.warPlanCache?.byNation[nid], cached.sig == sig {
                            plans[nid] = cached.plan
                        } else {
                            missingJobs.append((nid, enemySet, sig))
                        }
                    }
                }
                missingJobs.sort { $0.nation < $1.nation }
                let nationSet = Set(missingJobs.map(\.nation))
                let ctx = Profile.measure("o.ctx") {
                    CouncilContext.build(
                        r, space: space, provinces: provinceList, provinceAt: provinceAt, ownedBy: ownedByDict(),
                        geo: geo, manual: manual, held: held, bridge: bridge, nationsForIQ: nationSet,
                        soa: batchSoA, existingCapitals: nationCapProvIdx, targetNations: nationSet
                    )
                }
                councilContext = ctx
                let computed = Profile.measure("o.plan") {
                    ParallelEngine.deterministicMap(missingJobs, minItems: 2) { _, job in
                        warPlanPure(nation: job.nation, enemies: job.enemySet, ctx)
                    }
                }
                for (i, job) in missingJobs.enumerated() {
                    let v = computed[i]
                    plans[job.nation] = v
                    if UnitKinds.enabled {
                        Self.warPlanCache?.byNation[job.nation] = (job.sig, v)
                        Self.persistWarPlanEntry(r, dayBucket: dayBucket, nation: job.nation, sig: job.sig, plan: v)
                    }
                }
            }
        }
        func plan(_ nation: String, _ enemySet: Set<String>) -> [String: WarCouncil.Duty] {
            if let v = plans[nation] { return v }
            let ownCnt = ownedOf(nation).count
            let sig = planSignature(nation, enemySet, ownCnt, nationTroopsOf(nation))
            if UnitKinds.enabled, let cached = Self.warPlanCache?.byNation[nation], cached.sig == sig {
                plans[nation] = cached.plan
                return cached.plan
            }
            if councilContext == nil {
                councilContext = Profile.measure("o.ctx") {
                    CouncilContext.build(
                        r, space: space, provinces: provinceList, provinceAt: provinceAt, ownedBy: ownedByDict(),
                        geo: geo, manual: manual, held: held, bridge: bridge, nationsForIQ: [nation],
                        soa: batchSoA, existingCapitals: nationCapProvIdx
                    )
                }
            }
            guard let ctx = councilContext else { return [:] }
            let v = Profile.measure("o.plan") { warPlanPure(nation: nation, enemies: enemySet, ctx) }
            plans[nation] = v
            if UnitKinds.enabled {
                Self.warPlanCache?.byNation[nation] = (sig, v)
                Self.persistWarPlanEntry(r, dayBucket: dayBucket, nation: nation, sig: sig, plan: v)
            }
            return v
        }
        // 协助盟友 (app worlds): allied land where an enemy of ours stands or that an enemy holds.
        var alliedOf = [String: [Int]]()
        // v5.2.0 / v39.3.8 君主与名将军事智商 + AIProfile + L1 战略目标集合 + 跨海目标池单批按国缓存
        var iqOf = [String: Regimes.TacticalIQ]()
        var aiProfOf = [String: AIProfile.Profile]()
        var stratTargetsOf = [String: Set<String>]()
        var overseasPoolOf = [String: [Int]]()
        func tacticalIQ(_ nation: String) -> Regimes.TacticalIQ? {
            guard UnitKinds.enabled && !r.regimes.isNull && r.regimes.enabled.isTruthy else { return nil }
            if let v = iqOf[nation] { return v }
            let v = Regimes.tacticalIQ(r, nation: nation)
            iqOf[nation] = v
            return v
        }
        func aiProfile(_ nation: String) -> AIProfile.Profile? {
            guard appRegimesEnabled else { return nil }
            if let v = aiProfOf[nation] { return v }
            let v = AIProfile.evaluate(r, nationId: nation, soa: batchSoA)
            aiProfOf[nation] = v
            return v
        }
        func strategicTargets(_ nation: String) -> Set<String> {
            if let v = stratTargetsOf[nation] { return v }
            let s = StrategicAI.currentPlan(r, nationId: nation).map { Set($0.primaryTargets) } ?? []
            stratTargetsOf[nation] = s
            return s
        }
        func alliedFront(_ nation: String, _ enemySet: Set<String>) -> [Int] {
            if let v = alliedOf[nation] { return v }
            var out = [Int]()
            if let v = Vassals.allianceOf(r, nation) {
                var friendIdx = Set<Int>()
                for m in v.members.asArray {
                    let mid = m.asString
                    if mid != nation, let fi = soaNationIdx[mid] { friendIdx.insert(fi) }
                }
                if !friendIdx.isEmpty {
                    for i in 0..<pCount {
                        let leg = Int(soaProvLegal[i])
                        let ctrl = Int(soaProvCtrl[i])
                        let ownerIdx = leg >= 0 ? leg : ctrl
                        guard friendIdx.contains(ownerIdx) else { continue }
                        let enemyHere = presentAtIdx[i].contains { $0.fieldString("status") != "retreating" && enemySet.contains($0.fieldString("nationId")) }
                        let enemyCtrl = ctrl >= 0 && ctrl < nCount && enemySet.contains(soaNationIds[ctrl])
                        if enemyHere || enemyCtrl { out.append(i) }
                    }
                }
            }
            alliedOf[nation] = out
            return out
        }
        // v38.3.2：App 模式多核批量寻路预热——仅对本批确实即将触发寻路的待命/改道同陆块军团搜集请求，
        // 跳过行军中无需改道的部队与投机次选目标，交由 `TravelGraph.precomputeCorridorsBatch` 多核并行算完后主循环 O(1) 命中！
        if UnitKinds.enabled && r.regimes.enabled.isTruthy && ids.count >= 3 && ParallelEngine.coreCount >= 2 {
            let originalPaths = !r.originalArmy47.isNull && r.originalArmy47.paths.optionalNumber == 1
            let reorgActiveObj = r.reorganization.active
            let hasReorgActive = !reorgActiveObj.isNull && reorgActiveObj.objectCount > 0
            var prepathReqs = [(request: TravelGraph.CorridorBatchRequest, allowTable: [UInt8])]()
            prepathReqs.reserveCapacity(ids.count)
            for id in ids {
                if manual.contains(id) { continue }
                guard let a = armyById[id], let here = spaceById[id] else { continue }
                let aStatus = a.fieldString("status")
                if aStatus == "retreating" || aStatus == "fighting" { continue }
                if !held.isEmpty && held.contains(Daily.key("army", id)) { continue }
                if hasReorgActive && !reorgActiveObj[id].isNull { continue }
                let row = state.armies[id]
                if tick < row.nextTick.asInt { continue }
                let nation = a.fieldString("nationId")
                let nationIdx = soaNationIdx[nation] ?? -1
                let startCell = here.cell
                guard startCell >= 0 && startCell < g.count && !g.isSea(startCell) && geo.cellFeature.indices.contains(startCell) else { continue }
                let startFeat = geo.cellFeature[startCell]
                let hereProvIdx = (startCell < gProvs.count) ? Int(gProvs[startCell]) : -1
                // 已身处敌境时先由主循环按撤退/攻城判定，不投机预寻路
                if hereProvIdx >= 0 && hereProvIdx < pCount && nationIdx >= 0 && batchSoA.isAtWar(nationIdx, Int(soaProvCtrl[hereProvIdx])) {
                    continue
                }

                let ongoing = here.travel.fieldString("status") == "moving"
                let curTargetStr = row.optFieldString("targetId")
                let curTargetIdx = curTargetStr.flatMap { provinceAt[$0] }
                let duty = plans[nation]?[id]
                if ongoing {
                    // 行军中的部队绝大多数会在主循环保留既有路线（line 1187），仅在军机明确召回改道时才预热新路
                    guard let d = duty, d.replaces(target: curTargetIdx, decision: row.fieldString("decision")) else { continue }
                }

                var targetProv: Int = -1
                if let duty {
                    if case .stage(let at, _) = duty {
                        targetProv = at
                    } else {
                        targetProv = duty.province
                    }
                } else if !hasAnyWarGlobal || enemiesOf(nation).isEmpty {
                    if let gidStr = row.optFieldString("garrisonId"), let gid = provinceAt[gidStr], gid != hereProvIdx {
                        targetProv = gid
                    }
                }
                guard targetProv >= 0 && targetProv < pCount && targetProv != hereProvIdx else { continue }
                if ongoing && curTargetStr == soaProvIds[targetProv] { continue }
                let anchor: String? = {
                    guard originalPaths, let idx = provinceAt[a.fieldString("provinceId")], idx >= 0 && idx < pCount else { return nil }
                    let ci = Int(soaProvCtrl[idx])
                    return (ci >= 0 && ci < nCount) ? soaNationIds[ci] : provinceList[idx].fieldString("controller")
                }()
                let allowEntry = cachedTraverseTable(r, nation: nation, anchor: anchor, retreat: false, soa: batchSoA)
                guard let tc = g.targetCell(province: targetProv),
                      tc != startCell && !g.isSea(tc) && geo.cellFeature.indices.contains(tc),
                      geo.cellFeature[tc] == startFeat else { continue }
                prepathReqs.append((TravelGraph.CorridorBatchRequest(start: startCell, end: tc, allowHash: allowEntry.hash, terrainCost: true), allowEntry.table))
            }
            if prepathReqs.count >= 3 {
                Profile.measure("o.prepath") {
                    _ = g.precomputeCorridorsBatch(prepathReqs)
                }
            }
        }
        dispatch: for id in ids {
            if CarrierTransit.inService(r,id) { continue }
            guard let a = armyById[id] else { continue }
            let row = orderRow(stateArmiesObj, id: id, create: appRegimesEnabled)
            let nation = a.fieldString("nationId")
            let nationIdx = soaNationIdx[nation] ?? -1
            let en = enemiesOf(nation), enemySet = enemySetOf(nation, en)
            let iq = tacticalIQ(nation)
            let nationRetry = iq?.retryTicks ?? retry
            func note(_ d: String, _ reason: String, clear: Bool = false) {
                clearHomeReview(row)
                if d != "no-route" && row.optFieldNumber("homeBlockedAt") != nil {
                    row.delete("homeBlockedAt")
                    row.delete("homeBlockedProvince")
                }
                row.decision = JS(d); row.reason = JS(reason); row.nextTick = JS(tick + nationRetry)
                if !clear { annotateOrder(row, tick: tick, reason: reason) }
                if appRegimesEnabled, !clear, d == "supporting" || d == "guarding",
                   row.issuedTick.safeOptionalInt == tick, let pid = row.targetId.optionalString,
                   let p = provinceAt[pid], batchSoA.hasAccess(nationIdx, Int(soaProvCtrl[p])),
                   let receipt = row.orderReceipts.asArray.last, receipt.action.optionalString == "move",
                   receipt.targetId.optionalString == pid, receipt.tick.safeOptionalInt == tick,
                   receipt.source.optionalString == "auto" || receipt.source.optionalString == "coordination" {
                    receipt.reliefNation = JS(nation)
                }
                if let last = row.orderReceipts.asArray.last, last.tick.safeOptionalInt == tick,
                   last.action.optionalString == "hold", last.reason.isNull,
                   r.armyPositions.records[id].fieldString("status") == "halted" {
                    last.reason = JS(String(reason.prefix(160)))
                }
                if clear { row.targetId = .null; row.campaignId = .null; row.issuedTick = .null }
            }
            func controller(_ pid: String) -> String? {
                guard let q = provinceAt[pid] else { return nil }
                let ci = Int(soaProvCtrl[q])
                return (ci >= 0 && ci < nCount) ? soaNationIds[ci] : provinceList[q].fieldString("controller")
            }
            if !en.isEmpty || !row.garrisonId.isNull && controller(row.garrisonId.asString) != nation { row.garrisonId = .null }
            if en.isEmpty && !row.pledge.isNull { row.pledge = .null; row.pledgeTick = .null }
            
            guard let here = spaceById[id] else { row.garrisonId = .null; note("lost", "部队已失去战斗力，保留既有军令历史。", clear: true); continue }
            let hereProvIdx: Int = (here.cell >= 0 && here.cell < gProvs.count) ? Int(gProvs[here.cell]) : -1
            // One reservation per unit, exchanged only when the underlying journey changes.
            func updateTravelBudget() {
                let live = r.armyPositions.records[id]
                guard appRegimesEnabled, hasAnyWarGlobal, live !== here.travel else { return }
                let count = a.fieldNumber("troops")
                if let previous = inbound.removeValue(forKey: id) {
                    headingOf[nation, default: [:]][previous, default: 0] -= count
                    batchGuardingTarget[nation + "|" + previous]?.remove(id)
                }
                guard live.fieldString("status") == "moving", a.fieldString("status") == "idle",
                      let tid = row.optFieldString("targetId"), let t = provinceAt[tid], t != hereProvIdx,
                      let city = g.targetCell(province: t), bridge.travel(live).nodes.last == city else { return }
                inbound[id] = tid
                headingOf[nation, default: [:]][tid, default: 0] += count
                if nationCapProvIdx[nation] == t || row.fieldString("decision") == "guarding" {
                    batchGuardingTarget[nation + "|" + tid, default: []].insert(id)
                }
            }
            defer { updateTravelBudget() }
            // A refused order must not change the displayed goal, troop budget or campaign.
            func halt() -> Bool {
                let accepted = issue(r, id, .halt, space: space, here: here, soa: batchSoA, presentAtIdx: presentAtIdx)
                if !accepted { row.nextTick = JS(tick + nationRetry) }
                return accepted
            }
            func waitForReturn(_ cursor: Int?, reason: String) {
                note("no-route", reason, clear: true)
                clearReturnSearch(row)
                if let cursor {
                    row.returnCursor = JS(cursor)
                    row.returnFromCell = JS(here.cell)
                }
                row.nextTick = JS(tick + max(nationRetry, 360))
            }
            if manual.contains(id) { row.garrisonId = .null; note("manual", "玩家已接管，自主指挥保留其军令。", clear: true); continue }
            if en.isEmpty && r.regimes.enabled.isTruthy { MarchProgress.forgetOrders(row) }
            // v39.1.9：保护正在执行「行军汇合合编」的小部队，绝不被常规 AI 60 tick 后覆盖目标导致港口反复折返抽动！
            if UnitKinds.enabled && !r.regimes.isNull && r.regimes.enabled.isTruthy && !r.regimes.mergingInto.isNull,
               let anchorId = r.regimes.mergingInto[id].optionalString, !anchorId.isEmpty {
                row.aiStateTag = JS("集结合编")
                row.nextTick = JS(tick + max(60, nationRetry))
                continue
            }
            // v44.2.8：保护由 OperationalAI 调度至出发港等待制海/整编的跨海梯队，防止到港停步后立刻被常规陆军 AI 拉回内陆形成港口↔内陆无限拉扯！
            if UnitKinds.enabled && !r.regimes.isNull && r.regimes.enabled.isTruthy && !r.regimes.portStaging.isNull {
                let ps = r.regimes.portStaging[id]
                if !ps.isNull {
                    let curDayPS = r.world.day.asInt
                    let psUntil = ps.untilDay.safeOptionalInt ?? -1
                    let psPortPid = ps.port.optionalString ?? ""
                    let psTargetPid = ps.target.optionalString ?? ""
                    let psPortIdx = provinceAt[psPortPid]
                    let psTargetIdx = provinceAt[psTargetPid]
                    let portFriendly = psPortIdx.map { pIdx in
                        let cIdx = Int(soaProvCtrl[pIdx])
                        return nationIdx >= 0 && (cIdx == nationIdx || (cIdx >= 0 && batchSoA.hasAccess(nationIdx, cIdx)))
                    } ?? false
                    let targetHostile = psTargetIdx.map { tIdx in
                        let cIdx = Int(soaProvCtrl[tIdx])
                        return cIdx >= 0 && cIdx < nCount && enemySet.contains(soaNationIds[cIdx])
                    } ?? false
                    let capSafe = nationCapProvIdx[nation].map { capIdx in
                        !presentAtIdx[capIdx].contains { $0.fieldString("status") != "retreating" && enemySet.contains($0.fieldString("nationId")) }
                    } ?? true
                    let aStatPS = a.fieldString("status")
                    let atOrBoundForPort: Bool = {
                        guard let pIdx = psPortIdx else { return false }
                        if hereProvIdx == pIdx { return true }
                        if here.travel.fieldString("status") == "moving",
                           let city = g.targetCell(province: pIdx),
                           bridge.travel(here.travel).nodes.last == city { return true }
                        return false
                    }()
                    if curDayPS <= psUntil && !en.isEmpty && portFriendly && targetHostile && capSafe
                        && aStatPS == "idle" && (held.isEmpty || !held.contains(Daily.key("army", id)))
                        && atOrBoundForPort {
                        row.targetId = JS(psPortPid)
                        row.decision = JS("staging")
                        row.aiStateTag = JS("港岸待航")
                        row.nextTick = JS(tick + max(60, nationRetry))
                        continue
                    } else {
                        r.regimes.portStaging.delete(id)
                    }
                }
            }
            // v38.5.4 战役级战略调兵与两栖登录目标锁定：确保淞沪会战等重大战役的跨省驰援与渡海强袭军团完成既定集结/抢滩，不被常规 AI 次日随意改派！
            if UnitKinds.enabled && !r.regimes.isNull && r.regimes.enabled.isTruthy && !r.regimes.campaignOrders.isNull {
                let camp = r.regimes.campaignOrders[id]
                if !camp.isNull {
                    let curDayNow = r.world.day.asInt
                    let untilDay = camp.untilDay.safeOptionalInt ?? 0
                    let cTargetPid = camp.targetId.optionalString ?? ""
                    let cRole = camp.role.optionalString ?? "assault"
                    let cTargetIdx = provinceAt[cTargetPid]
                    let aStatNow = a.fieldString("status")
                    let isHeldNow = !held.isEmpty && held.contains(Daily.key("army", id))
                    let portLost = camp.capturedHarbour.isTruthy &&
                        !OperationalAI.heldHarbour(r, cTargetPid, by: nation, soa: batchSoA)
                    // A separate war does not keep this front open. Only a land
                    // column free to manoeuvre can abandon the order here.
                    let review = landCampaign(camp) && aStatNow == "idle" && !isHeldNow
                        && hereProvIdx >= 0 && hereProvIdx < pCount
                        && r.reorganization.active[id].isNull && r.regimes.manualOrders[id].isNull
                        && r.regimes.manualArmies[id].isNull && r.regimes.armyWaypoints[id].optionalArray?.isEmpty != false
                    let outcome: LandCampaignReview
                    if review, let index = cTargetIdx {
                        let owner = Int(soaProvCtrl[index])
                        let friendly = batchSoA.hasAccess(nationIdx, owner) ||
                            (soaNationIds.indices.contains(owner) && RunWindow.access(r, nation, soaNationIds[owner]))
                        outcome = reviewLandCampaign(role: cRole, wasFriendly: camp.reliefWasFriendly.isTruthy,
                                                     friendly: friendly,
                                                     hostile: batchSoA.isAtWar(nationIdx, owner))
                        if outcome == .markFriendly { camp.reliefWasFriendly = JS(true) }
                    } else { outcome = .keep }
                    let lostRelief = outcome == .lostRelief
                    let neutral = outcome == .neutral
                    let outOfSupply = review && (a.optFieldNumber("supplies") ?? 100) <= 0
                        && batchSoA.isAtWar(nationIdx, Int(soaProvCtrl[hereProvIdx]))
                    if (neutral || lostRelief || outOfSupply), let cIdx = cTargetIdx {
                        r.regimes.campaignOrders.delete(id)
                        let lock = r.regimes.cmdLock[id]
                        if lock.t.safeOptionalInt == cIdx,
                           (lock.a.safeOptionalInt ?? 0) <= UnifiedMilitaryDirector.OrderAuthority.operational.rawValue {
                            UnifiedMilitaryDirector.clearCommitment(r, armyId: id)
                        }
                        if row.targetId.optionalString == cTargetPid {
                            MarchProgress.forgetOrders(row)
                            row.nextTick = JS(tick)
                            row.stateLockUntilTick = JS(tick)
                        }
                        if (neutral || lostRelief) && !outOfSupply, here.travel.fieldString("status") == "moving",
                           let city = g.targetCell(province: cIdx), bridge.travel(here.travel).nodes.last == city,
                           halt() {
                            note("waiting", lostRelief ? "受援城池已失守或不再准入，停军重议去向。" : "原目标已不再交战，原地停军，重新核对通行权。", clear: true)
                            continue
                        }
                        // A depleted column reaches the regular retreat check below.
                    } else if portLost || curDayNow > untilDay || cTargetIdx == nil || (cRole == "assault" && en.isEmpty) {
                        r.regimes.campaignOrders.delete(id)
                    } else if let cIdx = cTargetIdx {
                        let ctrlStr = controller(cTargetPid) ?? ""
                        let targetFriendly = (ctrlStr == nation || RunWindow.access(r, nation, ctrlStr))
                        let enemyAtTarget = presentAtIdx[cIdx].contains { $0.fieldString("status") != "retreating" && enemySet.contains($0.fieldString("nationId")) }
                        if cRole == "assault" && targetFriendly && !enemyAtTarget {
                            r.regimes.campaignOrders.delete(id)
                        } else if !isHeldNow && aStatNow != "fighting" && aStatNow != "retreating" {
                            let isMovingNow = here.travel.fieldString("status") == "moving"
                            let relief = cRole == "reinforce"
                            // Entering a province can leave a whole march to the city.
                            // Preserve the real last leg even if the order label is stale.
                            if relief {
                                if !r.reorganization.active[id].isNull {
                                    note("busy", "正在整编，保留驰援任务。")
                                    continue
                                }
                                if isMovingNow, let city = g.targetCell(province: cIdx),
                                   bridge.travel(here.travel).nodes.last == city {
                                    row.targetId = JS(cTargetPid)
                                    if camp.fails.asInt > 0 { camp.fails = JS(0) }
                                    if !camp.retryTick.isNull { camp.delete("retryTick") }
                                    note("supporting", "正沿原路赶往受援城池。")
                                    continue
                                }
                                if !isMovingNow && hereProvIdx == cIdx && RunWindow.atCity(r, here, bridge: bridge) {
                                    row.targetId = JS(cTargetPid)
                                    camp.fails = JS(0)
                                    if !camp.retryTick.isNull { camp.delete("retryTick") }
                                    note("guarding", "援军已到城下，就地固守迎敌。")
                                    continue
                                }
                                if camp.fails.asInt > 0 && row.decision.asString == "no-route" && tick < row.nextTick.asInt { continue }
                            } else if isMovingNow, let city = g.targetCell(province: cIdx),
                                      bridge.travel(here.travel).nodes.last == city {
                                // A coordinated order can supersede a council post. Reissuing its
                                // live destination is rejected as a duplicate, not a failed march.
                                if row.optFieldString("targetId") != cTargetPid {
                                    row.targetId = JS(cTargetPid)
                                    row.campaignId = .null
                                    note("attacking", "沿原路继续前往战役目标。")
                                }
                                if camp.fails.asInt > 0 { camp.fails = JS(0) }
                                if !camp.retryTick.isNull { camp.delete("retryTick") }
                                row.nextTick = JS(tick + nationRetry)
                                continue
                            }
                            if relief || hereProvIdx != cIdx || !RunWindow.atCity(r, here, bridge: bridge) {
                                // A refusal cannot cancel another valid trip. Avoid turning
                                // three scheduler visits in one day into three routing failures.
                                if let retryAt = camp.retryTick.safeOptionalInt, retryAt > tick,
                                   retryAt - tick <= 8 * 120 { continue }
                                if isMovingNow, !UnifiedMilitaryDirector.shouldAcceptOrder(
                                    r, armyId: id, nationIdx: batchSoA.nationIndex[nation],
                                    targetProvinceIdx: cIdx, authority: .tactical, score: 50,
                                    soa: batchSoA, day: curDayNow
                                ) {
                                    camp.retryTick = JS(tick + 120)
                                    continue
                                }
                                if issue(r, id, .move(province: cIdx, retreat: false), space: space, here: here, soa: batchSoA, presentAtIdx: presentAtIdx) {
                                    row.targetId = JS(cTargetPid)
                                    row.issuedTick = JS(tick)
                                    camp.fails = JS(0)
                                    camp.delete("retryTick")
                                    note(relief ? "supporting" : "attacking", relief ? "奉命赶往受援城池。" : "执行战役进攻指令，直扑目标要地。")
                                    continue
                                }
                                let fails = min(2, max(0, camp.fails.asInt)) + 1
                                if fails >= 3 { r.regimes.campaignOrders.delete(id) } else { camp.fails = JS(fails) }
                                let reviewTick = tick + max(nationRetry, fails * 120)
                                if fails < 3 { camp.retryTick = JS(reviewTick) }
                                if !isMovingNow {
                                    let job = relief ? "驰援" : "进军"
                                    note("no-route", fails >= 3 ? job + "连续受阻，等待重新调遣。" : job + "受阻，稍后再寻进城路线。", clear: true)
                                }
                                row.nextTick = JS(reviewTick)
                                continue
                            }
                        }
                    }
                }
            }
            // Status read now (an order earlier in this batch may have set an army retreating).
            func enemyAtIdx(_ pIdx: Int) -> String? {
                guard pIdx >= 0 && pIdx < pCount else { return nil }
                return presentAtIdx[pIdx].first { $0.fieldString("status") != "retreating" && enemySet.contains($0.fieldString("nationId")) }?.fieldString("nationId")
            }
            let targetIdx = row.targetId.isNull ? nil : provinceAt[row.targetId.asString]
            let target = targetIdx.map { provinceList[$0] }
            let originalTargets = !r.regimes.isNull && r.regimes.enabled.isTruthy
            let aiCfg = originalTargets ? AIConfig.current : AIConfig.defaultConfig
            let aiProf: AIProfile.Profile? = originalTargets ? aiProfile(nation) : nil
            let isHeld = !held.isEmpty && held.contains(Daily.key("army", id))
            let aStatus = a.fieldString("status")
            let minStateLockUntil = originalTargets ? (row.stateLockUntilTick.safeOptionalInt ?? 0) : 0
            let antiJitterCooldown = originalTargets
                ? max(nationRetry, Int((aiCfg.antiJitter.armyDecisionCooldownTicks * (aiProf?.decisionIntervalMult ?? 1.0)).rounded()))
                : nationRetry
            // v39.1.9：处于海面但已脱战且停航的陆军运输队，主动就近寻路登岸或回港，绝不永远滞留公海发呆
            if originalTargets, hereProvIdx < 0, !isHeld, aStatus != "fighting", here.travel.fieldString("status") != "moving" {
                if row.fieldString("decision") == "no-route", let due = row.nextTick.safeOptionalInt,
                   due > tick, due - tick <= 8 * 120 { continue }
                let atPt = g.location(bridge.travel(here.travel)).point
                let search = returnPosts(ownedOf(nation), row: row, cell: here.cell) { q in
                    jsHypot(soaCenterX[q] - atPt.x, soaCenterY[q] - atPt.y)
                }
                for q in search.posts {
                    if issue(r, id, .move(province: q, retreat: aStatus == "retreating"), space: space, here: here, soa: batchSoA, presentAtIdx: presentAtIdx) {
                        row.targetId = provinceList[q].id.clone(); row.issuedTick = JS(tick)
                        row.stateLockUntilTick = JS(tick + Int(aiCfg.antiJitter.armyMinStateDurationTicks))
                        row.aiStateTag = JS("返港修整"); row.aiTargetX = JS(soaCenterX[q]); row.aiTargetY = JS(soaCenterY[q]); row.aiLineKind = JS(3)
                        note("returning", "运输船队结束停航，沿可通行的航线返回本国驻地。")
                        continue dispatch
                    }
                }
                if !search.posts.isEmpty {
                    waitForReturn(search.next, reason: "暂时没有可通往本国驻地的航线，船队在原处等候。")
                    continue
                }
            }
            // 敌众我寡 / 兵疲粮尽 (app worlds): an army in enemy land that is not yet in the fight checks
            // local odds as well as morale & supplies. Against overwhelming foes OR when exhausted/starving
            // it falls back to our nearest land to resupply and rally instead of melting away.
            if originalTargets, aStatus != "retreating", !isHeld, aStatus != "fighting",
               !en.isEmpty, hereProvIdx >= 0 && hereProvIdx < pCount {
                let hpCtrlIdx = Int(soaProvCtrl[hereProvIdx])
                if hpCtrlIdx >= 0 && hpCtrlIdx < nCount && enemySet.contains(soaNationIds[hpCtrlIdx]) {
                    func troopsAtIdx(_ pIdx: Int, ours: Bool) -> Double {
                        guard pIdx >= 0 && pIdx < pCount else { return 0 }
                        var sum = 0.0
                        for x in presentAtIdx[pIdx] where x.fieldString("status") != "retreating" {
                            let n = x.fieldString("nationId")
                            if ours ? n == nation : enemySet.contains(n) { sum += x.fieldNumber("troops") }
                        }
                        return sum
                    }
                    var foesNear: Double = troopsAtIdx(hereProvIdx, ours: false), friendsNear: Double = troopsAtIdx(hereProvIdx, ours: true)
                    if let tIdx = targetIdx, tIdx != hereProvIdx {
                        foesNear += troopsAtIdx(tIdx, ours: false)
                        friendsNear += troopsAtIdx(tIdx, ours: true)
                    }
                    let retreatRatio = iq?.retreatRatio ?? 1.6
                    let profRetreatFloor = aiProf?.retreatThreshold ?? 0.25
                    let retreatMorale = max(iq?.retreatMorale ?? 24, profRetreatFloor * 95.0)
                    let fullTroopsEst = max(1.0, r.tactics.forces[id].fullStrength.optionalNumber ?? a.fieldNumber("troops"))
                    let troopRatio = a.fieldNumber("troops") / fullTroopsEst
                    let supplyFloor: Double = (iq?.tier ?? 0) >= 1 ? 14 : 0
                    let outmatched = foesNear > retreatRatio * max(friendsNear, a.fieldNumber("troops"))
                    let exhausted = a.fieldNumber("morale") < retreatMorale || (a.optFieldNumber("supplies") ?? 100) <= supplyFloor || troopRatio <= profRetreatFloor
                    if outmatched || exhausted {
                        let at = g.location(bridge.travel(here.travel)).point
                        let homes = nearestHomes(ownedOf(nation), eligible: {
                            !besieged.contains($0) && enemyAtIdx($0) == nil
                        }) { q in
                            jsHypot(soaCenterX[q] - at.x, soaCenterY[q] - at.y)
                        }
                        var fled = false
                        for q in homes {
                            if reason(r, id, .move(province: q, retreat: true), space: space, here: here, soa: batchSoA, presentAtIdx: presentAtIdx) != nil { continue }
                            guard issue(r, id, .move(province: q, retreat: true), space: space, here: here, soa: batchSoA, presentAtIdx: presentAtIdx) else { row.nextTick = JS(tick + nationRetry); continue dispatch }
                            row.targetId = provinceList[q].id.clone(); row.campaignId = .null; row.issuedTick = JS(tick)
                            row.pledge = .null; row.pledgeTick = .null
                            if exhausted { row.resting = JS(true) }
                            if outmatched {
                                UnifiedMilitaryDirector.recordProvinceAvoidance(r, armyId: id, provinceIdx: hereProvIdx, days: 6, day: r.world.day.asInt)
                            }
                            let why: String
                            if outmatched { why = "敌众我寡，退回本国整顿后再战。" }
                            else if (a.optFieldNumber("supplies") ?? 100) <= supplyFloor { why = "随军余粮不足，退回本国补给。" }
                            else if a.fieldNumber("morale") < retreatMorale { why = "士气低落，退回本国休整。" }
                            else { why = "部队减员过多，退回本国整补。" }
                            note("returning", why)
                            fled = true
                            break
                        }
                        if fled { continue }
                    }
                }
            }
            if isHeld || aStatus == "fighting" || !r.reorganization.active[id].isNull {
                if originalTargets { MarchProgress.forgetOrders(row) }
                note("busy", "正在实际交锋或整编，保留当前任务。"); continue
            }
            let ongoing = here.travel.fieldString("status") == "moving"
            if originalTargets, ongoing, aStatus == "idle", hereProvIdx >= 0, hereProvIdx < pCount,
               batchSoA.hasAccess(nationIdx, Int(soaProvCtrl[hereProvIdx])),
               let lost = lostCouncilPost(r, id: id, soa: batchSoA),
               row.orderReceipts.asArray.last?.reliefNation.optionalString == nation,
               r.regimes.manualOrders[id].isNull, r.regimes.manualArmies[id].isNull,
               r.regimes.armyWaypoints[id].optionalArray?.isEmpty != false,
               let city = g.targetCell(province: lost), bridge.travel(here.travel).nodes.last == city {
                // Keep the actual point on the road. The next review may authorize
                // a counterattack, but a relief is not itself permission to attack.
                let why = "受援城池已经失守或不再准入，停军重议去向。"
                if issue(r, id, .halt, space: space, here: here, soa: batchSoA, presentAtIdx: presentAtIdx,
                         bypassLock: true, coordinatedReason: why) {
                    UnifiedMilitaryDirector.clearCommitment(r, armyId: id)
                    MarchProgress.forgetOrders(row)
                    row.stateLockUntilTick = JS(tick)
                    note("waiting", why, clear: true)
                } else { row.nextTick = JS(tick + nationRetry) }
                continue
            }
            if originalTargets, ongoing, aStatus == "retreating" {
                // A legal exit from a blocked province does not guarantee the old
                // destination is still friendly. Require the same access as at rest.
                if !isHeld, !g.isSea(here.cell), r.regimes.manualOrders[id].isNull,
                   r.regimes.manualArmies[id].isNull, r.regimes.armyWaypoints[id].optionalArray?.isEmpty != false,
                   r.regimes.campaignOrders[id].isNull, !CarrierTransit.inService(r, id),
                   let last = bridge.travel(here.travel).nodes.last, g.provinces.indices.contains(last),
                   case let end = Int(g.provinces[last]), end >= 0, end < pCount,
                   !batchSoA.hasAccess(nationIdx, Int(soaProvCtrl[end])),
                   (row.withdrawReview.safeOptionalInt ?? 0) <= tick {
                    let point = g.location(bridge.travel(here.travel)).point
                    let posts = nearestHomes(ownedOf(nation), preserveOrder: true, eligible: { enemyAtIdx($0) == nil }) {
                        jsHypot(soaCenterX[$0] - point.x, soaCenterY[$0] - point.y)
                    }
                    for q in posts {
                        guard issue(r, id, .move(province: q, retreat: true), space: space, here: here,
                                    soa: batchSoA, presentAtIdx: presentAtIdx) else { continue }
                        row.targetId = JS(soaProvIds[q]); row.campaignId = .null
                        row.issuedTick = JS(tick)
                        row.delete("withdrawReview")
                        note("returning", "原撤退终点已失去通行权，改走核准的返乡路线。")
                        continue dispatch
                    }
                    row.withdrawReview = JS(tick + max(nationRetry, 120))
                    note("returning", "原终点已不可用，沿可通行路段撤离，等待复核驻地。", clear: true)
                    continue
                }
                if row.fieldString("decision") != "returning" {
                    // A legacy travel record knows its end cell but not the order's issuer or date.
                    note("returning", "正在沿撤退路线移动。", clear: true)
                }
                row.nextTick = JS(tick + antiJitterCooldown)
                continue
            }
            // A friendly flag does not end a withdrawal while the province is contested.
            // Never let idle garrison selection halt or replace the retreat in that case.
            if originalTargets, !ongoing, aStatus == "retreating",
               hereProvIdx >= 0, hereProvIdx < pCount, Int(soaProvCtrl[hereProvIdx]) == nationIdx,
               enemyAtIdx(hereProvIdx) != nil {
                if tick < row.nextTick.asInt && row.fieldString("decision") == "no-route" { continue }
                let point = g.location(bridge.travel(here.travel)).point
                let candidates = ownedOf(nation).filter { $0 != hereProvIdx && enemyAtIdx($0) == nil }
                let posts = nearestHomes(candidates, preserveOrder: true) {
                    jsHypot(soaCenterX[$0] - point.x, soaCenterY[$0] - point.y)
                }
                for q in posts {
                    if issue(r, id, .move(province: q, retreat: true), space: space, here: here,
                             soa: batchSoA, presentAtIdx: presentAtIdx) {
                        row.targetId = JS(soaProvIds[q]); row.campaignId = .null
                        row.issuedTick = JS(tick)
                        note("returning", "本州仍有敌军，转往可达的安全驻地。")
                        continue dispatch
                    }
                }
                note("no-route", "本州仍有敌军，暂未找到能撤往的邻近驻地。", clear: true)
                row.nextTick = JS(tick + max(120, nationRetry))
                continue
            }
            let duty: WarCouncil.Duty? = originalTargets && !en.isEmpty && aStatus != "retreating" ? plan(nation, enemySet)[id] : nil
            // A remote sighting in the same province is not a contact. Let the council decide
            // which formation stays and which relieves the other front. A real contact was
            // handled above. Recheck the live threat even when the plan came from a save.
            let relief: Int? = {
                guard case .defend(let p) = duty, p >= 0, p < pCount,
                      Int(soaProvCtrl[p]) == nationIdx, enemyAtIdx(p) != nil else { return nil }
                return p
            }()
            let urgentRelief = relief.map { $0 == nationCapProvIdx[nation] || urgentSieges.contains($0) } ?? false
            // A short loop retains only a real, still contested route. Movement continues.
            // Disengagement, lost access, the capital and an actual encounter take precedence.
            if originalTargets, ongoing, !urgentRelief, aStatus != "retreating", let until = row.loopUntil.safeOptionalInt,
               until > r.world.day.asInt, row.fieldString("decision") != "staging",
               let destination = targetIdx, let city = g.targetCell(province: destination),
               bridge.travel(here.travel).nodes.last == city,
               let owner = controller(soaProvIds[destination]),
               enemySet.contains(owner) || (batchSoA.hasAccess(nation, owner) && enemyAtIdx(destination) != nil),
               nationCapProvIdx[nation].map({ enemyAtIdx($0) == nil }) ?? true {
                row.reason = JS("两地反复调动，先沿原路继续行军。")
                row.nextTick = JS(tick + nationRetry)
                continue
            }
            // A sighting anywhere in this province used to turn every column back.
            // Reuse council strength policy, counting only troops actually holding
            // the city or travelling to it. A mere order or a stale roster is insufficient.
            func localPostCovered() -> Bool {
                guard !urgentRelief, case .attack = duty,
                      Int(soaProvCtrl[hereProvIdx]) == nationIdx, !urgentSieges.contains(hereProvIdx),
                      let city = g.targetCell(province: hereProvIdx) else { return false }
                let capital = nationCapProvIdx[nation] == hereProvIdx
                if ongoing {
                    guard row.fieldString("decision") == "attacking",
                          let goal = targetIdx, let owner = controller(soaProvIds[goal]), enemySet.contains(owner),
                          let destination = g.targetCell(province: goal),
                          bridge.travel(here.travel).nodes.last == destination else { return false }
                } else if !capital || !RunWindow.atCity(r, here, bridge: bridge) {
                    return false
                }
                var foes = 0.0, defenders = 0.0
                for unit in presentAtIdx[hereProvIdx] {
                    let code = unit.fieldString("id"), side = unit.fieldString("nationId")
                    guard code != id, unit.fieldString("status") != "retreating" else { continue }
                    if enemySet.contains(side) {
                        if capital {
                            guard let invader = spaceById[code], !RunWindow.atCity(r, invader, bridge: bridge) else { return false }
                        }
                        foes += unit.fieldNumber("troops")
                        continue
                    }
                    guard side == nation, let post = spaceById[code], r.regimes.mergingInto[code].isNull,
                          r.reorganization.active[code].isNull, !CarrierTransit.inService(r, code) else { continue }
                    let live = r.armyPositions.records[code]
                    if live.fieldString("status") == "moving" {
                        // A marching reinforcement cannot replace a standing capital guard.
                        guard !capital, stateArmiesObj[code].targetId.optionalString == soaProvIds[hereProvIdx],
                              bridge.travel(live).nodes.last == city else { continue }
                    } else if !RunWindow.atCity(r, post, bridge: bridge) { continue }
                    defenders += unit.fieldNumber("troops")
                }
                return foes > 0 && defenders >= foes * 1.25
            }
            // Check the same garrison before dispatch and on the way out. Otherwise
            // an ordinary sortie can be issued and recalled by the same distant sighting.
            var leavingCapital = false
            if originalTargets, aStatus != "retreating", hereProvIdx >= 0 && hereProvIdx < pCount,
               hereProvIdx == targetIdx,
               Int(soaProvCtrl[hereProvIdx]) == nationIdx, enemyAtIdx(hereProvIdx) != nil {
                switch duty {
                case .attack, .hold, .stage:
                    if ongoing, let city = g.targetCell(province: hereProvIdx),
                       bridge.travel(here.travel).nodes.last == city {
                        // Finish an accepted relief march before considering a routine
                        // border assignment. New defence orders are handled separately.
                        row.nextTick = JS(tick + nationRetry)
                        continue
                    }
                    leavingCapital = nationCapProvIdx[nation] == hereProvIdx && !ongoing
                        && RunWindow.atCity(r, here, bridge: bridge)
                default: break
                }
            }
            if originalTargets, aStatus != "retreating", hereProvIdx >= 0 && hereProvIdx < pCount,
               hereProvIdx != targetIdx || leavingCapital, let foe = enemyAtIdx(hereProvIdx),
               relief == nil || relief == hereProvIdx || nationCapProvIdx[nation] == hereProvIdx,
               !localPostCovered() {
                // Already at the meeting point: do not install a one-node "move" every scan.
                let atPost = !ongoing && RunWindow.atCity(r, here, bridge: bridge)
                if atPost || issue(r, id, .move(province: hereProvIdx, retreat: false), space: space, here: here, soa: batchSoA, presentAtIdx: presentAtIdx) {
                    row.targetId = provinceList[hereProvIdx].id.clone()
                    row.campaignId = JS(en.first { $0.nation == foe }?.campaign ?? -1)
                    if !atPost { row.issuedTick = JS(tick) }
                    note("attacking", atPost ? "敌军已入本省，留在城旁接应。" : "当前省有敌军，向本省城池进军迎敌。")
                } else {
                    row.nextTick = JS(tick + nationRetry)
                }
                continue
            }
            // Only a previously failed, idle home army enters this review. The small
            // signal check uses the same permits as resolve0 and never issues a command.
            func homeReview() -> (key: String, relief: [Int], landings: [Int])? {
                guard originalTargets, !en.isEmpty, nationIdx >= 0, aStatus == "idle", !ongoing,
                      hereProvIdx >= 0, hereProvIdx < pCount, Int(soaProvCtrl[hereProvIdx]) == nationIdx,
                      r.regimes.campaignOrders[id].isNull, r.regimes.manualOrders[id].isNull,
                      ["arrived", "halted"].contains(here.travel.fieldString("status")),
                      let access = isolatedAccess(r, nation: nation, cell: here.cell, graph: g, geo: geo, soa: batchSoA)
                else { return nil }
                let feature = geo.cellFeature[here.cell]
                func local(_ q: Int) -> Bool {
                    guard q >= 0, q < pCount, Int(soaProvCtrl[q]) == nationIdx,
                          let c = g.targetCell(province: q), geo.cellFeature.indices.contains(c) else { return false }
                    return geo.cellFeature[c] == feature
                }
                // Relief only for an actual shortfall. Count each inbound formation once.
                var need = [Int]()
                for q in threats[nation] ?? [] where local(q) {
                    var defenders = headingOf[nation]?[soaProvIds[q]] ?? 0
                    var attackers = 0.0
                    for unit in presentAtIdx[q] where unit.fieldString("status") != "retreating" {
                        let side = unit.fieldString("nationId")
                        if side == nation { defenders += unit.fieldNumber("troops") }
                        else if enemySet.contains(side) { attackers += unit.fieldNumber("troops") }
                    }
                    if attackers > defenders { need.append(q) }
                }
                need.sort {
                    let x = urgentSieges.contains($0), y = urgentSieges.contains($1)
                    return x == y ? $0 < $1 : x
                }
                // An accepted voyage with troops still at sea, not just a proposed landing.
                var meet = Set<Int>()
                for (other, destination) in inbound {
                    guard let q = provinceAt[destination], local(q), geo.coasts.contains(q),
                          let v = spaceById[other], v.army.fieldString("nationId") == nation,
                          geo.cellFeature.indices.contains(v.cell), g.isSea(v.cell),
                          !presentAtIdx[q].contains(where: { $0.fieldString("nationId") == nation && $0.fieldString("status") != "retreating" })
                    else { continue }
                    meet.insert(q)
                }
                let landings = meet.sorted()
                let localDuty = duty.flatMap { local($0.province) ? encodeDuty($0) : nil } ?? ""
                let front = need.map { (urgentSieges.contains($0) ? "!" : "") + String($0) }.joined(separator: ",")
                let disembark = landings.map { String($0) }.joined(separator: ",")
                let key = [access, soaProvIds[hereProvIdx], enemySet.sorted().joined(separator: ","),
                           localDuty, front, disembark].joined(separator: "|")
                return (key, need, landings)
            }
            if let until = row.homeReviewAt.safeOptionalInt {
                if row.fieldString("decision") == "no-route", until > tick, until - tick <= 8 * 120,
                   let live = homeReview(), row.optFieldString("homeReviewKey") == live.key {
                    if tick >= row.nextTick.asInt { row.nextTick = JS(min(until, tick + 120)) }
                    continue
                }
                // A new local task, route, permit, war or location invalidates the wait
                // even if this unit is selected before its ordinary polling deadline.
                clearHomeReview(row)
                if row.fieldString("decision") == "no-route" { row.nextTick = JS(tick) }
            }
            if tick < row.nextTick.asInt && !urgentRelief { continue }
            let targetEnemy: String? = targetIdx.flatMap { tIdx in
                let tc = Int(soaProvCtrl[tIdx])
                let ctrl = (tc >= 0 && tc < nCount) ? soaNationIds[tc] : provinceList[tIdx].fieldString("controller")
                return enemySet.contains(ctrl) ? ctrl : batchSoA.hasAccess(nation, ctrl) ? enemyAtIdx(tIdx) : nil
            }
            let targetOwned = targetIdx.map { Int(soaProvCtrl[$0]) == nationIdx && nationIdx >= 0 } ?? false
            let garrisonIsTarget = !row.garrisonId.isNull && row.garrisonId.asString == target?.fieldString("id")
            // A new defensive post or a cancelled relief can replace a marching order. Normal
            // attacks retain their route; held, manual and withdrawing armies remain protected.
            // Finish a valid friendly landing before accepting a routine offensive.
            // Encounters, relief, withdrawals and a change in access take priority.
            if originalTargets, ongoing, case .attack = duty, targetOwned,
               row.fieldString("decision") == "guarding", aStatus == "idle",
               let dest = targetIdx, let post = g.targetCell(province: dest),
               hereProvIdx >= 0, hereProvIdx < pCount, Int(soaProvCtrl[hereProvIdx]) == nationIdx,
               enemyAtIdx(hereProvIdx) == nil, enemyAtIdx(dest) == nil,
               nationCapProvIdx[nation].map({ enemyAtIdx($0) == nil }) ?? true {
                let trip = bridge.travel(here.travel)
                let landing = MarchProgress.finishingLanding(trip, at: here.cell, post: post, isSea: g.isSea)
                let arriving = hereProvIdx == dest && g.targets.indices.contains(dest)
                    && enteringPost(trip, at: here.cell, post: post, city: g.targets[dest])
                if landing || arriving {
                    row.reason = JS(landing ? "已上岸，先走完到守地的最后一段，再复核进军令。" : "已到守地城外，先完成入城，再复核进军令。")
                    row.nextTick = JS(tick + nationRetry)
                    continue
                }
            }
            // The council plan lives for up to three days. Recheck the real
            // destination even when today's plan appears to repeat the order.
            let reviewRally: Bool
            if case .stage = duty, row.fieldString("decision") == "staging" { reviewRally = true }
            else { reviewRally = false }
            let rest: String? = {
                guard originalTargets, UnitKinds.enabled, aStatus == "idle", !en.isEmpty,
                      hereProvIdx >= 0, hereProvIdx < pCount, nationIdx >= 0,
                      Int(soaProvCtrl[hereProvIdx]) == nationIdx, !besieged.contains(hereProvIdx),
                      enemyAtIdx(hereProvIdx) == nil, !ongoing || !targetOwned || row.fieldString("decision") == "staging",
                      r.regimes.campaignOrders[id].isNull, r.regimes.manualOrders[id].isNull,
                      r.regimes.manualArmies[id].isNull, r.regimes.armyWaypoints[id].optionalArray?.isEmpty != false
                else { return nil }
                switch duty {
                case .defend: return nil
                case .attack, .stage, .hold, nil: break
                }
                let fullStr = max(1.0, r.tactics.forces[id].fullStrength.optionalNumber ?? a.fieldNumber("troops"))
                let ratio = max(0.0, min(1.0, a.fieldNumber("troops") / fullStr))
                let profFloor = aiProf?.retreatThreshold ?? 0.25
                let rMorale = max(iq?.retreatMorale ?? 26.0, profFloor * 95.0)
                return WarCouncil.restReasonWithHysteresis(
                    morale: a.optFieldNumber("morale") ?? 80,
                    supplies: a.optFieldNumber("supplies") ?? 100,
                    troopRatio: ratio,
                    retreatMorale: rMorale,
                    retreatTroopFloor: profFloor,
                    wasResting: row.resting.isTruthy
                )
            }()
            if rest == nil && row.resting.isTruthy && aStatus == "idle" {
                row.delete("resting")
            }
            let dutyReplaces: Bool = {
                guard let duty, duty.replaces(target: targetIdx, decision: row.fieldString("decision")) else { return false }
                if originalTargets, case .hold(let holdProv) = duty {
                    let holdIsCapital = nationCapProvIdx[nation] == holdProv
                    let holdThreatened = enemyAtIdx(holdProv) != nil || besieged.contains(holdProv)
                    if !holdIsCapital && !holdThreatened { return false }
                }
                return true
            }()
            let recalled = reviewRally || rest != nil || dutyReplaces
            // App worlds: 行军途中若前方目标突然集结重兵（>1.85× 我方合围兵力），及时中止孤军送死，改交军机重算路线或集结
            var trapAbort = false
            if originalTargets, ongoing, !recalled, row.fieldString("decision") == "attacking",
               hereProvIdx >= 0 && hereProvIdx < pCount && Int(soaProvCtrl[hereProvIdx]) == nationIdx,
               let tIdx = targetIdx {
                let tc = Int(soaProvCtrl[tIdx])
                if tc >= 0 && tc < nCount && enemySet.contains(soaNationIds[tc]) {
                    let tid = soaProvIds[tIdx]
                    let foesThere = presentAtIdx[tIdx].reduce(0.0) { $1.fieldString("status") != "retreating" && enemySet.contains($1.fieldString("nationId")) ? $0 + $1.fieldNumber("troops") : $0 }
                    if foesThere > 0 {
                        let aTroops = a.fieldNumber("troops")
                        let converging = max(aTroops, headingOf[nation]?[tid] ?? aTroops)
                        let abortRatio = iq?.trapAbortRatio ?? 1.85
                        if foesThere > abortRatio * converging { trapAbort = true }
                        // 残兵惜力：名将统军士气低迷或兵力残破时主动止损（morale 量纲 0..100），昏君则放任孤军送死
                        let moraleFloor = iq?.retreatMorale ?? 24.0
                        if (iq?.tier ?? 0) >= 0, (a.optFieldNumber("morale") ?? 80.0) < moraleFloor || aTroops < 320, foesThere > aTroops * 0.75 {
                            trapAbort = true
                        }
                    }
                    if trapAbort {
                        UnifiedMilitaryDirector.recordProvinceAvoidance(r, armyId: id, provinceIdx: tIdx, days: 6, day: r.world.day.asInt)
                    }
                }
            }
            if ongoing && !recalled && !trapAbort && (row.targetId.isNull || targetEnemy != nil || row.fieldString("decision") == "returning" && targetOwned || row.fieldString("decision") == "staging" && targetOwned && !en.isEmpty || row.fieldString("decision") == "guarding" && targetOwned && !en.isEmpty
                           || garrisonIsTarget && targetOwned && en.isEmpty || aStatus == "retreating" || (originalTargets && tick < minStateLockUntil)) {
                if garrisonIsTarget && targetOwned && en.isEmpty { note("garrison", "正在沿原定路线前往驻地，保留既有行军进度。") } else { row.nextTick = JS(tick + antiJitterCooldown) }
                continue
            }
            // App worlds: an army in enemy land keeps marching until it reaches the city it besieges.
            if aStatus != "retreating", hereProvIdx >= 0 && hereProvIdx < pCount,
               batchSoA.isAtWar(nationIdx, Int(soaProvCtrl[hereProvIdx])),
               !originalTargets || RunWindow.atCity(r, here, bridge: bridge) { note("busy", "部队已在敌方真实陆地，等待交锋或地区抵抗结算。"); continue }
            var attack = [Int](), attackSet = Set<Int>()
            func add(_ p: Int) { if attackSet.insert(p).inserted { attack.append(p) } }
            let provinces = provinceList
            let owned = ownedOf(nation)
            let invaded: [Int]
            if en.isEmpty {
                invaded = []
            } else if let cachedInv = invadedOf[nation] {
                invaded = cachedInv
            } else {
                let built = owned.filter { enemyAtIdx($0) != nil }
                invadedOf[nation] = built
                invaded = built
            }
            // 留守都城 (app worlds): at war, a threatened capital (an enemy in it, next to it, or holding a
            // neighbour) keeps one army: the one standing there stays, and when none stands there or is
            // marching there, an army in our own land goes back to it instead of joining the offensive.
            var capitalThreatened = false
            if originalTargets, !en.isEmpty, aStatus != "retreating", owned.count >= 3,
               let ci = nationCapProvIdx[nation], ci >= 0 && ci < pCount, Int(soaProvCtrl[ci]) == nationIdx {
                let cap = soaProvIds[ci]
                var threatened = enemyAtIdx(ci) != nil
                if !threatened {
                    for e in Int(soaAdjOffsets[ci])..<Int(soaAdjOffsets[ci + 1]) {
                        let qi = Int(soaAdjList[e])
                        let qcIdx = Int(soaProvCtrl[qi])
                        let qCtrl = (qcIdx >= 0 && qcIdx < nCount) ? soaNationIds[qcIdx] : ""
                        if enemyAtIdx(qi) != nil || enemySet.contains(qCtrl) {
                            threatened = true; break
                        }
                    }
                }
                capitalThreatened = threatened || besieged.contains(ci)
                if threatened {
                    let mineHere = presentAtIdx[ci].contains { $0.fieldString("nationId") == nation && $0.fieldString("status") != "retreating" && $0.fieldString("id") != id }
                    let capKey = nation + "|" + cap
                    let guardingSet = batchGuardingTarget[capKey] ?? []
                    let mineComing = guardingSet.contains { $0 != id }
                    if hereProvIdx == ci && !mineHere {
                        if ongoing && (targetEnemy != nil || !halt()) { continue }
                        holdAssignment(row, post: cap, duty: "guarding", tick: tick, changed: ongoing)
                        batchGuardingTarget[capKey, default: []].insert(id)
                        note("guarding", "都城告急，留守都城。"); continue
                    }
                    // Do not let the first army visited by the batch preempt the
                    // council's nearer relief. A neighbouring threat with no
                    // actual attack still uses the standing capital guard.
                    let reliefAssigned = !mineHere && !mineComing && enemyAtIdx(ci) != nil &&
                        plan(nation, enemySet).contains { aid, job in
                            job == .defend(ci) && stateArmiesObj[aid].optFieldString("decision") != "no-route"
                        }
                    if !mineHere && !mineComing && !reliefAssigned, hereProvIdx >= 0 && hereProvIdx < pCount && Int(soaProvCtrl[hereProvIdx]) == nationIdx,
                       reason(r, id, .move(province: ci, retreat: false), space: space, here: here, soa: batchSoA, presentAtIdx: presentAtIdx) == nil {
                        guard issue(r, id, .move(province: ci, retreat: false), space: space, here: here, soa: batchSoA, presentAtIdx: presentAtIdx) else { row.nextTick = JS(tick + nationRetry); continue dispatch }
                        row.targetId = JS(cap); row.campaignId = .null; row.issuedTick = JS(tick)
                        batchGuardingTarget[capKey, default: []].insert(id)
                        note("guarding", "都城告急，回师留守都城。"); continue
                    }
                }
            }
            // Actual capital relief took precedence above. A hostile neighbour
            // alone should not push other exhausted columns out of safe posts.
            if let rest {
                if ongoing && !halt() { continue }
                row.resting = JS(true)
                row.pledge = .null; row.pledgeTick = .null
                note("waiting", rest, clear: true)
                row.nextTick = JS(tick + max(120, nationRetry))
                continue
            }
            // Check after capital relief and local contacts. Keep only domestic
            // marches to a post which is still on a border or guards a key city.
            if originalTargets, ongoing, let duty, case .hold(let next) = duty,
               let post = targetIdx, targetOwned, post != next, owned.count >= 3,
               let capital = nationCapProvIdx[nation], capital >= 0, capital < pCount,
               Int(soaProvCtrl[capital]) == nationIdx, capital != next, !capitalThreatened,
               let city = g.targetCell(province: post), hereProvIdx >= 0, hereProvIdx < pCount,
               Int(soaProvCtrl[hereProvIdx]) == nationIdx, enemyAtIdx(hereProvIdx) == nil,
               !besieged.contains(hereProvIdx) {
                let border = Int(soaAdjOffsets[post])..<Int(soaAdjOffsets[post + 1])
                let stillNeeded = post == capital || batchSoA.strategicMustHold.contains(post) || border.contains {
                    let owner = Int(soaProvCtrl[Int(soaAdjList[$0])])
                    return owner >= 0 && owner != nationIdx && !batchSoA.hasAccess(nationIdx, owner)
                }
                if stillNeeded, keepBorderMarch(army: a, row: row, regimes: r.regimes, duty: duty,
                    here: hereProvIdx, post: post, city: city, travel: bridge.travel(here.travel), capitalThreatened: capitalThreatened,
                    quietPost: { p in
                        p >= 0 && p < pCount && Int(soaProvCtrl[p]) == nationIdx &&
                            !besieged.contains(p) && enemyAtIdx(p) == nil
                    }, friendlyCell: { cell in
                        guard gProvs.indices.contains(cell), !g.isSea(cell) else { return false }
                        let p = Int(gProvs[cell])
                        return p >= 0 && p < pCount && Int(soaProvCtrl[p]) == nationIdx
                    }) {
                    row.nextTick = JS(tick + nationRetry)
                    continue
                }
            }
            // 本轮同军、同地、同目的地仅复用已明确拒绝的非许可登船点。
            // 不缓存有效路线、动态运力或护航结果，换军、换帧即销毁。
            var refusedEmbarkPosts: Set<Int> = []
            func checkPost(_ index: Int) -> String? {
                if refusedEmbarkPosts.contains(index) {
                    return invalidEmbarkReason
                }
                let denial = reason(r, id, .move(province: index, retreat: false), space: space, here: here, soa: batchSoA, presentAtIdx: presentAtIdx)
                if denial == invalidEmbarkReason { refusedEmbarkPosts.insert(index) }
                return denial
            }
            let curDayForAvoid = originalTargets ? r.world.day.asInt : 0
            let dutyAvoided: Bool = {
                guard originalTargets, let duty else { return false }
                let dp = duty.province
                if nationCapProvIdx[nation] == dp { return false }
                if case .defend = duty, urgentRelief { return false }
                if UnifiedMilitaryDirector.isProvinceAvoided(r, armyId: id, provinceIdx: dp, day: curDayForAvoid) { return true }
                if case .stage(_, let goal) = duty,
                   UnifiedMilitaryDirector.isProvinceAvoided(r, armyId: id, provinceIdx: goal, day: curDayForAvoid) { return true }
                return false
            }()
            if let duty, !dutyAvoided {
                let p = duty.province
                if case .stage(let at, let goal) = duty {
                    guard at >= 0 && at < pCount && goal >= 0 && goal < pCount else { continue }
                    let goalID = soaProvIds[goal]
                    let hostile = controller(goalID).map { enemySet.contains($0) } ?? false
                    let trip = bridge.travel(here.travel)
                    let sameGoal = row.pledge.optionalString == goalID
                    let approaches = UnitKinds.enabled && geo.landNeighbors?.indices.contains(goal) == true
                        ? geo.landNeighbors?[goal] : nil
                    let accepted = reviewRally && (sameGoal || targetIdx == at)
                        ? WarCouncil.activePost(targetIdx, travel: trip, province: hereProvIdx, targetCell: { g.targetCell(province: $0) })
                        : nil
                    let origin = g.location(trip).point
                    let rally = hostile ? WarCouncil.rallyPost(planned: at, accepted: accepted, safe: { q in
                        q >= 0 && q < pCount && nationIdx >= 0 && Int(soaProvCtrl[q]) == nationIdx &&
                            !besieged.contains(q) && enemyAtIdx(q) == nil &&
                            (q == at || approaches?.contains(q) != false)
                    }, alternatives: {
                        if let approaches { return approaches }
                        let edges = Int(soaAdjOffsets[goal])..<Int(soaAdjOffsets[goal + 1])
                        return edges.map { Int(soaAdjList[$0]) }
                    }, distance: { q in
                        jsHypot(soaCenterX[q] - origin.x, soaCenterY[q] - origin.y)
                    }, canReach: { q in
                        q == hereProvIdx || checkPost(q) == nil
                    }) : nil
                    guard let rally else {
                        // Never let a failed rally turn into a lone attack in
                        // the generic fallback below. Respect unrelated orders.
                        if ongoing && (!reviewRally || !halt()) { row.nextTick = JS(tick + nationRetry); continue }
                        row.pledge = .null; row.pledgeTick = .null
                        note(hostile ? "no-route" : "waiting", hostile ?
                            "暂时没有安全可达的集结地点，留在原地等候改派。" : "原目标已脱离敌方控制，停止集结，等待改派。", clear: true)
                        row.nextTick = JS(tick + max(120, nationRetry))
                        continue
                    }
                    let rallyID = soaProvIds[rally]
                    if ongoing && accepted == rally {
                        // A different objective beyond the same post changes
                        // the pledge only. Do not restart the active journey.
                        if !sameGoal { row.pledge = JS(goalID) }
                        if !row.pledgeTick.isNull { row.pledgeTick = .null }
                        row.nextTick = JS(tick + antiJitterCooldown)
                        continue
                    }
                    if hereProvIdx == rally {
                        if (ongoing || trip.status == .blocked) && !halt() { continue }
                        acceptRally(row, post: rallyID, goal: goalID, tick: tick, arrived: true, changed: ongoing || trip.status == .blocked)
                        note("staging", "已抵达集结地，等候同路部队。")
                    } else {
                        guard issue(r, id, .move(province: rally, retreat: false), space: space, here: here, soa: batchSoA, presentAtIdx: presentAtIdx) else { row.nextTick = JS(tick + nationRetry); continue dispatch }
                        acceptRally(row, post: rallyID, goal: goalID, tick: tick, arrived: false, changed: true)
                        note("staging", rally == at ? "前往集结地与同路部队会合。" : "原集结地不宜前往，改到同一战线的另一处驻地会合。")
                    }
                    continue
                }
                row.pledge = .null; row.pledgeTick = .null
                guard p >= 0 && p < pCount && p < provinces.count else { continue }
                let post = provinces[p], pid = soaProvIds[p], ours = Int(soaProvCtrl[p]) == nationIdx && nationIdx >= 0
                var decision = "attacking", why = "军机调度：主力向前线推进。"
                switch duty {
                case .defend:
                    decision = ours ? "supporting" : "attacking"
                    if urgentRelief { why = nationCapProvIdx[nation] == p ? "都城遭袭，优先回援。" : "守城吃紧，先赶往围城地区解围。" }
                    else { why = ours ? "奉命驰援受袭防区，按两线兵力缺口调拨。" : "奉命夺回失地。" }
                case .hold: decision = "guarding"; why = "军机调度：分兵把守边境。"
                case .attack, .stage: break
                }
                // Retain a real final leg. Crossing the provincial boundary
                // does not mean the column has reached its assigned city.
                if originalTargets, ongoing, let city = g.targetCell(province: p),
                   bridge.travel(here.travel).nodes.last == city {
                    row.nextTick = JS(tick + nationRetry)
                    continue
                }
                if ours && hereProvIdx == p && !ongoing && enemyAtIdx(p) != nil && RunWindow.atCity(r, here, bridge: bridge) {
                    row.targetId = post.id.clone()
                    note("guarding", "已抵达防区，留在城旁迎敌。"); continue
                }
                if ours && hereProvIdx == p && enemyAtIdx(p) == nil {
                    if ongoing && !halt() { continue }
                    holdAssignment(row, post: pid, duty: "guarding", tick: tick, changed: ongoing)
                    note("guarding", why); continue
                }
                if !originalTargets && ongoing && row.optFieldString("targetId") == pid { row.nextTick = JS(tick + retry); continue }
                if checkPost(p) == nil {
                    let sent: Bool
                    if urgentRelief && p == relief {
                        sent = UnifiedMilitaryDirector.issueCoordinated(r, armyId: id, nationIdx: nationIdx,
                            targetProvinceIdx: p, retreat: false, authority: .emergency, score: 88, commitDays: 3,
                            space: space, here: here, soa: batchSoA, reason: why)
                    } else {
                        sent = issue(r, id, .move(province: p, retreat: false), space: space, here: here, soa: batchSoA, presentAtIdx: presentAtIdx)
                    }
                    guard sent else { row.nextTick = JS(tick + nationRetry); continue dispatch }
                    let pc = Int(soaProvCtrl[p])
                    let postCtrl = (pc >= 0 && pc < nCount) ? soaNationIds[pc] : ""
                    let enemy = enemySet.contains(postCtrl) ? postCtrl : enemyAtIdx(p)
                    row.targetId = post.id.clone(); row.campaignId = JS(en.first { $0.nation == enemy }?.campaign ?? -1); row.issuedTick = JS(tick)
                    note(decision, why); continue
                }
            }
            if aStatus != "retreating" && !en.isEmpty {
                if originalTargets {
                    let duty = ArmyAutonomy.ArmyDuty.classify(r.tactics.forces[id].fieldString("kind"))
                    if duty == .notGarrison && ArmyAutonomy.ArmyDuty.rebelSearchAvailable {
                        // Original Garrison would search rebel provinces here. That scorer is not in this client.
                    } else {
                        // 收复失地 (app rules): our own provinces an enemy holds join the invaded ones, so a
                        // garrison retakes occupied and rebel-held land instead of only pushing the border.
                        let lost: [Int]
                        if let cachedLost = lostOf[nation] {
                            lost = cachedLost
                        } else {
                            var l = [Int]()
                            if nationIdx >= 0 {
                                let nI32 = Int32(nationIdx)
                                for pi in 0..<pCount where soaProvLegal[pi] == nI32 {
                                    let ci = Int(soaProvCtrl[pi])
                                    if ci >= 0 && ci < nCount && enemySet.contains(soaNationIds[ci]) {
                                        l.append(pi)
                                    }
                                }
                            }
                            lostOf[nation] = l
                            lost = l
                        }
                        let borders = bordersOf[nation] ?? stateBorders(r, nation, enemySet, owned: owned, soa: batchSoA)
                        bordersOf[nation] = borders
                        for p in ArmyAutonomy.Context.regularCandidateIds(invaded: invaded + lost, borders: borders) { add(p) }
                        // 协助盟友: an ally's invaded or occupied land is ours to relieve as well.
                        for p in alliedFront(nation, enemySet) { add(p) }
                        // 跨海远征（App 模式）：按国缓存陆地接壤敌国集（CSR 邻接表 O(E) 单次预建，消除逐军重扫全境邻省！）
                        let landBorderEnemies: Set<String>
                        if let cached = landBorderEnemiesOf[nation] {
                            landBorderEnemies = cached
                        } else {
                            var found = Set<String>()
                            for i in owned {
                                for e in Int(soaAdjOffsets[i])..<Int(soaAdjOffsets[i + 1]) {
                                    let qi = Int(soaAdjList[e])
                                    let qcIdx = Int(soaProvCtrl[qi])
                                    if qcIdx >= 0 && qcIdx < nCount {
                                        let oc = soaNationIds[qcIdx]
                                        if enemySet.contains(oc) { found.insert(oc) }
                                    }
                                }
                            }
                            landBorderEnemiesOf[nation] = found
                            landBorderEnemies = found
                        }
                        let overseasEnemies = enemySet.subtracting(landBorderEnemies)
                        let bordering = !landBorderEnemies.isEmpty
                        if !overseasEnemies.isEmpty || (attack.isEmpty && !bordering) {
                            let targetFoes = overseasEnemies.isEmpty ? enemySet : overseasEnemies
                            let at = here.travel.origin.isNull ? nil : (x: here.travel.origin.x.asNumber, y: here.travel.origin.y.asNumber)
                            let fallbackIdx = owned.first ?? 0
                            let cx = at?.x ?? (fallbackIdx >= 0 && fallbackIdx < pCount ? soaCenterX[fallbackIdx] : 0)
                            let cy = at?.y ?? (fallbackIdx >= 0 && fallbackIdx < pCount ? soaCenterY[fallbackIdx] : 0)
                            let poolKey = overseasEnemies.isEmpty ? (nation + "|all") : (nation + "|sea")
                            let pool: [Int]
                            if let cachedPool = overseasPoolOf[poolKey] {
                                pool = cachedPool
                            } else {
                                var built = [Int]()
                                for pi in 0..<pCount {
                                    let ci = Int(soaProvCtrl[pi])
                                    if ci >= 0 && ci < nCount && targetFoes.contains(soaNationIds[ci]) {
                                        built.append(pi)
                                    }
                                }
                                overseasPoolOf[poolKey] = built
                                pool = built
                            }
                            let far = pool.sorted { a, b in
                                let pa = ports.contains(soaProvIds[a]) ? 0 : (geo.coasts.contains(a) ? 1 : 2)
                                let pb = ports.contains(soaProvIds[b]) ? 0 : (geo.coasts.contains(b) ? 1 : 2)
                                if pa != pb { return pa < pb }
                                let da = (soaCenterX[a] - cx) * (soaCenterX[a] - cx) + (soaCenterY[a] - cy) * (soaCenterY[a] - cy)
                                let db = (soaCenterX[b] - cx) * (soaCenterX[b] - cx) + (soaCenterY[b] - cy) * (soaCenterY[b] - cy)
                                return da != db ? da < db : a < b
                            }
                            for p in far.prefix(10) { add(p) }
                        }
                    }
                } else {
                    for p in invaded { add(p) }
                    for p in stateBorders(r, nation, enemySet, owned: owned, soa: batchSoA) { add(p) }
                    if invaded.isEmpty {
                        for p in 0..<pCount {
                            let pc = Int(soaProvCtrl[p])
                            guard pc >= 0 && pc != nationIdx && batchSoA.hasAccess(nationIdx, pc) else { continue }
                            if enemyAtIdx(p) != nil { add(p) }
                            for e in Int(soaAdjOffsets[p])..<Int(soaAdjOffsets[p + 1]) {
                                let qi = Int(soaAdjList[e])
                                let qc = Int(soaProvCtrl[qi])
                                if qc >= 0 && qc < nCount && enemySet.contains(soaNationIds[qc]) { add(qi) }
                            }
                        }
                    }
                    for p in 0..<pCount where geo.coasts.contains(p) {
                        let pc = Int(soaProvCtrl[p])
                        if pc >= 0 && pc < nCount && enemySet.contains(soaNationIds[pc]) { add(p) }
                    }
                }
            }
            let currentTrip = bridge.travel(here.travel)
            let location = g.location(currentTrip)
            // An army without a home record (one handed to a rebel state) takes its state's first province
            // as home: it used to be skipped on every pass, so it never received an order again.
            guard let homeIndex = provinceAt[r.tactics.forces[id].fieldString("homeId")] ?? (originalTargets ? owned.first : nil) else { continue }
            let home = (soaCenterX[homeIndex], soaCenterY[homeIndex])
            var candidates = attack.map { p in
                let pid = soaProvIds[p]
                return ArmyAutonomy.Context.Target(id: p, x: soaCenterX[p], y: soaCenterY[p], feature: geo.provinceFeature[pid] ?? -1,
                                                   protruding: isProtruding(p), port: ports.contains(pid))
            }
            // App worlds (兵法): weigh strength before marching. A target held by far more enemy troops than
            // this army and the comrades already marching on it can bring is passed over (our own invaded
            // land excepted: it is always defended), and a target comrades converge on wins over a nearer
            // lone one when it is not much farther (集中兵力).
            if originalTargets && candidates.count > 1 {
                let h = headingOf[nation] ?? [:], mine = a.fieldNumber("troops"), ownTarget = inbound[id]
                let invadedSet = Set(invaded)
                func foes(_ p: Int) -> Double {
                    presentAtIdx[p].reduce(0) { $1.fieldString("status") != "retreating" && enemySet.contains($1.fieldString("nationId")) ? $0 + $1.fieldNumber("troops") : $0 }
                }
                func friends(_ p: Int) -> Double { let pid = soaProvIds[p]; return max(0, (h[pid] ?? 0) - (ownTarget == pid ? mine : 0)) }
                let curDayNow = r.world.day.asInt
                let baseViableRatio = iq?.retreatRatio ?? 1.6
                let viableRatio: Double = {
                    guard let prof = aiProf else { return baseViableRatio }
                    // 结合国力×才能耦合与学说进攻门槛，高才/固守不轻易送死，闪击/高好战更果断
                    return max(0.80, min(2.40, baseViableRatio / max(0.65, prof.attackOddsThreshold)))
                }()
                let viable = candidates.filter { cand in
                    if invadedSet.contains(cand.id) { return true }
                    if UnifiedMilitaryDirector.isProvinceAvoided(r, armyId: id, provinceIdx: cand.id, day: curDayNow) { return false }
                    let trueFoe = foes(cand.id)
                    let estFoe = aiProf.map { AIProfile.estimatedEnemyPower(truePower: trueFoe, profile: $0, seedKey: "\(id)|v|\(cand.id)", day: curDayNow) } ?? trueFoe
                    return estFoe <= viableRatio * (mine + friends(cand.id))
                }
                if !viable.isEmpty { candidates = viable }
                // 优先响应 L1 国家战略层锁定的核心战略目标（若处于可行候选集且本土无紧急受侵）
                if invadedSet.isEmpty {
                    let sSet = strategicTargets(nation)
                    if !sSet.isEmpty {
                        let stratMatches = candidates.filter { sSet.contains(soaProvIds[$0.id]) }
                        if !stratMatches.isEmpty && (aiProf?.militaryTalent ?? 50.0) >= 45.0 {
                            candidates = stratMatches
                        }
                    }
                }
                func dist(_ t: ArmyAutonomy.Context.Target) -> Double { ((t.x - location.point.x) * (t.x - location.point.x) + (t.y - location.point.y) * (t.y - location.point.y)).squareRoot() }
                // 前线分配: our invaded provinces are covered first, each until the troops on their way
                // outweigh the enemy there; only then do armies mass for the attack.
                let uncovered = candidates.filter { invadedSet.contains($0.id) && foes($0.id) * 1.2 > friends($0.id) }
                if !uncovered.isEmpty { candidates = uncovered }
                else {
                    // 分兵合击: 陆地战线按 1.4× 敌军分路推进；跨海两栖登陆允许多路大军集中登陆同一滩头建立稳固桥头堡！
                    let myFeat = geo.cellFeature[location.cell]
                    func needed(_ p: Int) -> Double {
                        let crossSea = (geo.provinceFeature[soaProvIds[p]] ?? -1) != myFeat
                        return crossSea ? max(foes(p) * 2.0, mine * 3.0) : max(foes(p) * 1.4, mine * 1.2)
                    }
                    let open = candidates.filter { friends($0.id) < needed($0.id) }
                    if !open.isEmpty { candidates = open }
                }
                // A new target joins the comrades' count at once, so the next army in this batch sees it.
            }
            var chosen: Int?, why = ""
            // No war target (peace made, or none reachable): the original's Army.Idle — the army is
            // not left standing where it is. Below, at peace in its own land it takes a garrison by
            // FindTargetIdleProvince's weights; in foreign land it first marches home.
            // v15.0.0 彻底消灭无路可通时的 O(P) 全图 A* 风暴（实档 7,985 次/30日 → <150 次！）：
            // App 模式下每支军团单次决策最多试探 4 个失败目标，且一旦跨海运力/无港受阻立即跳过其余跨海目标，
            // 避免 50–120 个不可达敌省在同一 tick 连续触发上百次全图寻路！
            // v39.1.9：禁止零散极小部队（如 225 人）盲目跨海送死，先就近赴港口向主力合编！
            if originalTargets, !en.isEmpty, aStatus != "retreating", hereProvIdx >= 0 && hereProvIdx < pCount,
               a.fieldNumber("troops") < aiCfg.autoMerge.minExpeditionaryArmyTroops,
               let prof = aiProf, prof.militaryTalent >= 35.0 {
                let myFeat = geo.cellFeature[location.cell]
                let hasSameLandTarget = candidates.contains { $0.feature == myFeat }
                if !hasSameLandTarget {
                    let portSet = portProvinces(r)
                    let friendlyPorts = owned.filter { portSet.contains($0) && geo.provinceFeature[soaProvIds[$0]] == myFeat }
                    if let rallyPort = friendlyPorts.min(by: { aIdx, bIdx in
                        let da = jsHypot(soaCenterX[aIdx] - location.point.x, soaCenterY[aIdx] - location.point.y)
                        let db = jsHypot(soaCenterX[bIdx] - location.point.x, soaCenterY[bIdx] - location.point.y)
                        return da != db ? da < db : aIdx < bIdx
                    }) {
                        if hereProvIdx == rallyPort {
                            row.aiStateTag = JS("集结待航"); row.aiTargetX = JS(soaCenterX[rallyPort]); row.aiTargetY = JS(soaCenterY[rallyPort]); row.aiLineKind = JS(3)
                            row.nextTick = JS(tick + antiJitterCooldown)
                            note("staging", "小股部队已在己方港口集结，等待整编为主力后再跨海出击。")
                            continue
                        } else if issue(r, id, .move(province: rallyPort, retreat: false), space: space, here: here, soa: batchSoA, presentAtIdx: presentAtIdx) {
                            row.targetId = provinces[rallyPort].id.clone(); row.issuedTick = JS(tick)
                            row.stateLockUntilTick = JS(tick + Int(aiCfg.antiJitter.armyMinStateDurationTicks))
                            row.aiStateTag = JS("集结待航"); row.aiTargetX = JS(soaCenterX[rallyPort]); row.aiTargetY = JS(soaCenterY[rallyPort]); row.aiLineKind = JS(3)
                            note("staging", "兵力零散，先赴己方港口集结整编，杜绝添油渡海。")
                            continue
                        }
                    }
                }
            }
            var failedAttempts = 0
            var seaBlocked = false
            let myFeature = geo.cellFeature[location.cell]
            while !candidates.isEmpty {
                guard let p = ArmyAutonomy.Context.regularTarget(location.point, home, myFeature, candidates) else { break }
                if originalTargets && seaBlocked && p.feature != myFeature {
                    candidates.removeAll { $0.feature != myFeature }
                    continue
                }
                // The candidate picker can select our own current relief march again (e.g.
                // an allied frontier). The command API rightly refuses an identical move.
                // That refusal is not a routing failure and must never stop a live journey.
                if originalTargets, ongoing, targetIdx == p.id, !trapAbort,
                   batchSoA.hasAccess(nationIdx, Int(soaProvCtrl[p.id])),
                   WarCouncil.activePost(targetIdx, travel: currentTrip, province: hereProvIdx,
                                         targetCell: { g.targetCell(province: $0) }) == p.id {
                    row.nextTick = JS(tick + antiJitterCooldown)
                    continue dispatch
                }
                if let refused = checkPost(p.id) {
                    why = refused
                    candidates.removeAll { $0.id == p.id }
                    if originalTargets {
                        failedAttempts += 1
                        // 仅当真正触发全局海运满载/无港/敌舰封锁时才跳过其余跨海目标，避免单座远岛寻路失败误杀近在咫尺的敌岛（如岛屿 39）！
                        if p.feature != myFeature && (refused.contains("运力已满") || refused.contains("无沿海海港") || refused.contains("控海")) {
                            seaBlocked = true
                            candidates.removeAll { $0.feature != myFeature }
                        }
                        if failedAttempts >= 4 { break }
                    }
                    continue
                }
                // checkPost has validated access. A unit physically at the city can
                // take the post without issuing another zero-distance move. Entry
                // into the province or siege radius alone does not meet this test.
                let atPost = originalTargets && !ongoing && currentTrip.status == .arrived
                    && aStatus != "retreating" && here.province != nil && hereProvIdx == p.id
                    && EncounterGeometry.touching(location.point, g.targets[p.id])
                if !atPost {
                    guard issue(r, id, .move(province: p.id, retreat: false), space: space, here: here, soa: batchSoA, presentAtIdx: presentAtIdx) else { row.nextTick = JS(tick + nationRetry); continue dispatch }
                }
                chosen = p.id
                break
            }
            if let p = chosen {
                let pc = Int(soaProvCtrl[p])
                let c = (pc >= 0 && pc < nCount) ? soaNationIds[pc] : provinces[p].fieldString("controller")
                let enemy = enemySet.contains(c) ? c : (enemyAtIdx(p) ?? en.first?.nation ?? c)
                row.targetId = provinces[p].id.clone()
                if let camp = en.first(where: { $0.nation == enemy })?.campaign ?? en.first?.campaign {
                    row.campaignId = JS(camp)
                }
                row.issuedTick = JS(tick)
                if originalTargets {
                    let crossSeaNow = (geo.provinceFeature[soaProvIds[p]] ?? myFeature) != myFeature
                    row.stateLockUntilTick = JS(tick + Int(aiCfg.antiJitter.armyMinStateDurationTicks))
                    row.aiTargetX = JS(soaCenterX[p]); row.aiTargetY = JS(soaCenterY[p])
                    if c == nation || batchSoA.hasAccess(nation, c) {
                        row.aiStateTag = JS("驰援防守"); row.aiLineKind = JS(2)
                    } else {
                        row.aiStateTag = JS(crossSeaNow ? "跨海登陆" : "正面进攻"); row.aiLineKind = JS(1)
                    }
                }
                note(c == nation || batchSoA.hasAccess(nation, c) ? "supporting" : "attacking", "按原目标优先级选定真实陆地，并通过当前外交通行和海陆路径校验。")
                if originalTargets { row.nextTick = JS(tick + antiJitterCooldown) }
                continue
            }
            if en.isEmpty, hereProvIdx >= 0 && hereProvIdx < pCount && Int(soaProvCtrl[hereProvIdx]) == nationIdx {
                var gid: Int? = row.garrisonId.isNull ? nil : provinceAt[row.garrisonId.asString]
                // v17.4.0 战前 60–90 天危机预布防调度（#079）：即将爆发大战时主动将闲置驻军提前调往上海/平津/华沙/莫斯科/襄阳等前沿要城！
                if originalTargets {
                    let stagedPosts: [Int]
                    if let cached = stagingPostsCache[nation] {
                        stagedPosts = cached
                    } else {
                        let stagingHints = HistoricalEvents.preWarStagingHints(r, nationId: nation)
                        var built = [Int]()
                        if !stagingHints.isEmpty {
                            for h in stagingHints {
                                if let p = HistoricalEvents.locateProvinceByHint(r, nationId: nation, cityHint: h),
                                   let idx = provinceAt[p.id.asString], !built.contains(idx) {
                                    built.append(idx)
                                }
                            }
                        }
                        stagingPostsCache[nation] = built
                        stagedPosts = built
                    }
                    if !stagedPosts.isEmpty {
                        // 优先填补当前尚未驻军的战前预警要城
                        if let unfilled = stagedPosts.first(where: { batchGarrisonCountIdx[$0] == 0 }) {
                            if gid == nil || !stagedPosts.contains(gid!) {
                                gid = unfilled
                            }
                        }
                    }
                }
                let capIdxForNation = nationCapProvIdx[nation] ?? -1
                // 和平巡边换防（App 模式）：久驻一地满 40–74 日后按确定性错峰重新抽选边境/海港/都城防区，避免承平时全图军队彻底静止。
                if originalTargets, owned.count >= 2, let curGid = gid, curGid == hereProvIdx {
                    let rotateDays = 40 + Int(CreationForces.fnv(id) % 35)
                    let since = row.issuedTick.safeOptionalInt ?? tick
                    if tick - since >= rotateDays * 120 {
                        var rotated = chooseIdle(r, a, owned: owned, home: homeIndex, geo: geo, garrisonCountIdx: batchGarrisonCountIdx, nationTroopsIdx: batchNationTroopsIdx, soa: batchSoA, capitalProvinceIdx: capIdxForNation)
                        if rotated == nil || rotated == hereProvIdx {
                            let others = owned.filter { $0 != hereProvIdx }
                            let patrolPool = others.filter { q in
                                if geo.coasts.contains(q) { return true }
                                for e in Int(soaAdjOffsets[q])..<Int(soaAdjOffsets[q + 1]) {
                                    if Int(soaProvCtrl[Int(soaAdjList[e])]) != nationIdx { return true }
                                }
                                return false
                            }
                            let pickList = patrolPool.isEmpty ? others : patrolPool
                            if !pickList.isEmpty {
                                let idx = Int(CreationForces.fnv("\(id)/\(tick)/patrol") % UInt32(pickList.count))
                                rotated = pickList[idx]
                            }
                        }
                        gid = rotated
                    }
                }
                if gid == nil { gid = chooseIdle(r, a, owned: owned, home: homeIndex, geo: geo, garrisonCountIdx: batchGarrisonCountIdx, nationTroopsIdx: batchNationTroopsIdx, soa: batchSoA, capitalProvinceIdx: capIdxForNation) }
                if let gid {
                    let pid = soaProvIds[gid]
                    if let oldGid = row.optFieldString("garrisonId"), oldGid != pid {
                        if let oldIdx = provinceAt[oldGid] { batchGarrisonCountIdx[oldIdx] = max(0, batchGarrisonCountIdx[oldIdx] - 1) }
                        batchGarrisonCountIdx[gid] += 1
                    } else if row.garrisonId.isNull {
                        batchGarrisonCountIdx[gid] += 1
                    }
                    row.garrisonId = JS(pid)
                    if hereProvIdx == gid {
                        if originalTargets, ongoing, let city = g.targetCell(province: gid), currentTrip.nodes.last == city {
                            row.nextTick = JS(tick + nationRetry)
                            continue
                        }
                        if ongoing && !halt() { continue }
                        row.targetId = JS(pid); row.campaignId = .null; if row.issuedTick.isNull { row.issuedTick = JS(tick) }
                        note("garrison", originalTargets ? "驻守已分配的本国地区，按周期巡边换防。" : "驻守已分配的本国地区，保留驻地，不每天重抽。"); continue
                    }
                    if let refused = reason(r, id, .move(province: gid, retreat: false), space: space, here: here, soa: batchSoA, presentAtIdx: presentAtIdx) { why = refused }
                    else {
                        guard issue(r, id, .move(province: gid, retreat: false), space: space, here: here, soa: batchSoA, presentAtIdx: presentAtIdx) else { row.nextTick = JS(tick + nationRetry); continue dispatch }
                        row.targetId = JS(pid); row.campaignId = .null; row.issuedTick = JS(tick); note("garrison", originalTargets ? "按首都圈与边境海港权重巡边移驻。" : "按原作首都圈与边境驻防权重部署，沿真实路线前往驻地。"); continue
                    }
                }
            }
            if hereProvIdx >= 0 && hereProvIdx < pCount && Int(soaProvCtrl[hereProvIdx]) == nationIdx {
                // 仅累计同一己方驻地的自主寻路失败时间。正常调令、手动接管或移动清除旧等待。
                let tracksHomeWait = originalTargets && !en.isEmpty && aStatus == "idle" && !ongoing
                let homeWaitStart: Int? = {
                    guard tracksHomeWait, row.fieldString("decision") == "no-route",
                          row.optFieldString("homeBlockedProvince") == soaProvIds[hereProvIdx],
                          let start = row.homeBlockedAt.safeOptionalInt, start >= 0, start <= tick else { return nil }
                    return start
                }()
                // Do the actual command preflight only on entering or renewing
                // a wait. A land component by itself says nothing about access.
                func hasLocalEmbarkation() -> Bool {
                    let feature = geo.cellFeature[here.cell]
                    let choices = cachedEmbarkPorts(r, nation:nation, landFeature:feature, geo:geo, graph:g).ports
                    for q in choices.sorted() {
                        guard let c = g.targetCell(province:q), geo.cellFeature.indices.contains(c),
                              geo.cellFeature[c] == feature else { continue }
                        if q == hereProvIdx || checkPost(q) == nil { return true }
                    }
                    return false
                }
                if tracksHomeWait, !attack.isEmpty, why == invalidEmbarkReason || !refusedEmbarkPosts.isEmpty,
                   let review = homeReview(), !hasLocalEmbarkation() {
                    // A shared feature is only a shortlist. Every move still passes the
                    // ordinary route checker and the tactical commitment gate.
                    let candidates = review.relief + review.landings.filter { !review.relief.contains($0) }
                    for q in candidates.prefix(4) where q != hereProvIdx && checkPost(q) == nil {
                        guard issue(r, id, .move(province: q, retreat: false), space: space, here: here,
                                    soa: batchSoA, presentAtIdx: presentAtIdx) else {
                            row.nextTick = JS(tick + nationRetry)
                            continue dispatch
                        }
                        row.targetId = JS(soaProvIds[q]); row.campaignId = .null; row.issuedTick = JS(tick)
                        row.pledge = .null; row.pledgeTick = .null
                        let job = review.relief.contains(q) ? "驰援守军不足的本地防区" : "前往沿岸接应正在返航的友军"
                        note("supporting", "原渡海路线受阻，\(job)。")
                        continue dispatch
                    }
                    // This is still a failed route. Never book a fictional garrison,
                    // clear a real journey, or turn a failed crossing into an arrival.
                    let days = 6 + Int(CreationForces.fnv(id) % 3)
                    row.homeBlockedAt = JS(homeWaitStart ?? tick)
                    row.homeBlockedProvince = JS(soaProvIds[hereProvIdx])
                    note("no-route", invalidEmbarkReason + " 当前无法经本地港口出海，就地待援，\(days) 日内复核。", clear: true)
                    row.homeReviewKey = JS(review.key)
                    row.homeReviewAt = JS(tick + days * 120)
                    row.nextTick = JS(tick + 120)
                    continue
                }
                // v17.4.0 战时后方闲置军团 15 日强制轮换上前线（#083）：防止军团在安全后方无限挂机不动
                if originalTargets && !en.isEmpty && !ongoing {
                    let since = homeWaitStart ?? row.issuedTick.safeOptionalInt ?? tick
                    if tick - since >= 15 * 120 {
                        let frontTargets = owned.filter { p in
                            for e in Int(soaAdjOffsets[p])..<Int(soaAdjOffsets[p + 1]) {
                                let qi = Int(soaAdjList[e])
                                let qcIdx = Int(soaProvCtrl[qi])
                                if qcIdx >= 0 && qcIdx < nCount && enemySet.contains(soaNationIds[qcIdx]) { return true }
                            }
                            return false
                        }
                        // 不重复校验刚刚被拒的同一集结地，仍须通过完整移动权限与承诺锁。
                        if let frontIdx = frontTargets.first(where: { $0 != hereProvIdx && (homeWaitStart == nil || $0 != duty?.province) }),
                           checkPost(frontIdx) == nil,
                           issue(r, id, .move(province: frontIdx, retreat: false), space: space, here: here, soa: batchSoA, presentAtIdx: presentAtIdx) {
                            row.targetId = provinces[frontIdx].id.clone()
                            row.issuedTick = JS(tick)
                            note("supporting", "后方休整满十五日，奉令开赴前线防区。")
                            continue
                        }
                    }
                }
                // Only reached after every alternative failed. Keep the actual relief
                // route if its city is still ours and under attack. A replacement
                // that passed routing, a lost city or a real contact takes precedence.
                if originalTargets, ongoing, !attack.isEmpty, !isHeld, aStatus == "idle",
                   targetOwned, targetEnemy != nil, !trapAbort, let q = targetIdx,
                   row.fieldString("decision") == "supporting" || row.fieldString("decision") == "attacking",
                   let city = g.targetCell(province: q), bridge.travel(here.travel).nodes.last == city,
                   !CarrierTransit.inService(r, id) {
                    row.reason = JS("原防区仍有敌情，替代路线未获准，继续前往原防区。")
                    row.nextTick = JS(tick + nationRetry)
                    continue
                }
                if ongoing && !halt() { continue }
                let dec = attack.isEmpty ? "waiting" : "no-route"
                if originalTargets, dec == "no-route", !en.isEmpty, aStatus == "idle",
                   ["arrived", "halted"].contains(r.armyPositions.records[id].fieldString("status")) {
                    row.homeBlockedAt = JS(homeWaitStart ?? tick)
                    row.homeBlockedProvince = JS(soaProvIds[hereProvIdx])
                }
                note(dec, why.isEmpty ? "当前没有可执行的常规战争目标，留在本国驻地。" : why, clear: true)
                if originalTargets && dec == "no-route" { row.nextTick = JS(tick + max(nationRetry, 360)) }
                continue
            }
            let point = location.point
            func homeDistance(_ p: Int) -> Double {
                jsHypot(soaCenterX[p] - point.x, soaCenterY[p] - point.y)
            }
            // 原版规则保持不变。App 在无法返乡时分批查找其他驻地。
            let search = originalTargets ? returnPosts(owned, row: row, cell: here.cell, distance: homeDistance) : nil
            let homes = search?.posts ?? owned.sorted { homeDistance($0) < homeDistance($1) }
            var returning = false
            for p in homes {
                if let refused = reason(r, id, .move(province: p, retreat: true), space: space, here: here, soa: batchSoA, presentAtIdx: presentAtIdx) { why = refused; continue }
                guard issue(r, id, .move(province: p, retreat: true), space: space, here: here, soa: batchSoA, presentAtIdx: presentAtIdx) else { row.nextTick = JS(tick + nationRetry); continue dispatch }
                row.targetId = provinces[p].id.clone(); row.campaignId = .null; row.issuedTick = JS(tick)
                if !originalTargets { row.strandedTick = .null }
                note("returning", "原目标已结束，从实际位置撤回本国。"); returning = true; break
            }
            if !returning {
                if ongoing && (here.province.map { !RunWindow.atWar(r, nation, $0.controller.asString) } ?? true) && !halt() { continue }
                if row.optFieldNumber("homeBlockedAt") != nil {
                    row.delete("homeBlockedAt")
                    row.delete("homeBlockedProvince")
                }
                let reason = why.isEmpty ? "暂时没有符合当前通行权的返乡路线，保留实际位置。" : why
                if originalTargets { waitForReturn(search?.next, reason: reason) }
                else { note("no-route", reason, clear: true) }
            }
        }
        state.lastDay = r.world.day.clone(); state.revision = JS(state.revision.asNumber + 1)
    }
}
