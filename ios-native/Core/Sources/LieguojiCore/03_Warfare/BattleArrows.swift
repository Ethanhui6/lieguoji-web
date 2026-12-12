import Foundation

/// The original province battle arrows (battle-arrows47 BattleArrowState47, after
/// Province.UpdateAttackArrow 0x45E030 / EnableBattleArrow 0x452120):
/// - a province of at least 6 cells held by a state keeps its arrows while any army targets it;
///   with none they are dropped and its arrow-start set is cleared;
/// - an arrow is dropped once its source province no longer belongs to the attacker;
/// - new arrows only when the province has none: the enemy armies targeting it are grouped by
///   state, the two largest groups each get 1 (more than 1 army), 2 (more than 5) or 3 (more than 7)
///   arrows from their own neighbouring provinces, the largest first, skipping a neighbour this
///   province already attacks;
/// - an arrow runs neighbour centre → this centre, bent through the border crossing of the cell
///   path, pushed outwards by 0.3 × the shorter half; a path under 2.4 units stops the province's
///   arrows for that update.
/// Presentation only: it reads the run and never changes it.
/// App worlds resolve reciprocal fronts from current orders in province order, including after reload.
/// Classic worlds retain the original history-dependent rule above.
public final class BattleArrows {
    public struct Arrow: Sendable {
        public let source: Int, target: Int, attacker: Int, defender: Int
        public let start: TravelPoint, control: TravelPoint, end: TravelPoint
        public let born: Int
    }
    private var arrows = [Int: [Arrow]]()
    private var starts = [Int: Set<Int>]()
    private var mids = [Int64: TravelPoint?]()
    private var neighbors: [[Int]]?
    private var appFront: (owners: [Int], targets: [Int: [Int]])?
    public init() {}
    public var all: [Arrow] { arrows.keys.sorted().flatMap { arrows[$0]! } }

    static let unitsPerMap = 240.0 / 1600, minCells = 6, minLength = 2.4
    static func count(_ armies: Int) -> Int { armies > 7 ? 3 : armies > 5 ? 2 : armies > 1 ? 1 : 0 }

    /// provinceNeighbors47: provinces whose land cells touch, in cell order.
    static func neighbors(_ g: TravelGraph) -> [[Int]] {
        g.byProvince.enumerated().map { province, cells in
            var list = [Int]()
            for c in cells { for k in g.linkStart[c]..<g.linkStart[c + 1] { let q = Int(g.provinces[g.linkTo[k]]); if q >= 0 && q != province && !list.contains(q) { list.append(q) } } }
            return list
        }
    }
    /// pathMidPoint47: the first border crossing of the cheapest cell path between the two centres.
    static func midPoint(_ g: TravelGraph, _ from: Int, _ to: Int, _ centers: [TravelPoint]) -> TravelPoint? {
        let allowed = Set(g.byProvince[from] + g.byProvince[to])
        func nearest(_ p: Int) -> Int {
            var best = -1, d = Double.infinity
            for c in g.byProvince[p] { let e = jsHypot(g.centers[c].x - centers[p].x, g.centers[c].y - centers[p].y); if e < d { d = e; best = c } }
            return best
        }
        let start = nearest(from), goal = nearest(to)
        if start < 0 || goal < 0 { return nil }
        var dist = [start: 0.0], prev = [Int: Int](), open = [start]
        while !open.isEmpty {
            var at = -1, low = Double.infinity, index = 0
            for (i, c) in open.enumerated() { let d = dist[c]!; if d < low { low = d; at = c; index = i } }
            open.remove(at: index)
            if at == goal { break }
            for k in g.linkStart[at]..<g.linkStart[at + 1] {
                let b = g.linkTo[k]; if !allowed.contains(b) { continue }
                let d = low + g.linkDistance[k]
                if d < (dist[b] ?? .infinity) { dist[b] = d; prev[b] = at; if !open.contains(b) { open.append(b) } }
            }
        }
        if dist[goal] == nil { return nil }
        var path = [goal]; while path[0] != start { path.insert(prev[path[0]]!, at: 0) }
        for i in 0..<(path.count - 1) where g.provinces[path[i]] != g.provinces[path[i + 1]] {
            let a = g.centers[path[i]], b = g.centers[path[i + 1]]
            return TravelPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
        }
        return nil
    }

    /// One Province.Update pass in province order; `day` stamps new arrows (they grow in over 1 s).
    /// v26.0.0：支持复用 `WorldSoA` 的省索引、归属、中心坐标与 O(1) 位图交战矩阵，无目标且无存量箭头时直接 O(1) 跳过全图遍历！
    public func update(_ r: JS, day: Int, soa: WorldSoA? = nil) {
        guard let g = Armies.bridge?.graph else { return }
        if neighbors == nil { neighbors = Self.neighbors(g) }
        let provinces = r.world.provinces.asArray, nations = r.world.nations.asArray
        let pCount = provinces.count
        let useSoA = (soa != nil && soa!.provinceCount == pCount && soa!.nationCount == nations.count)
        let nationIndex: [String: Int]
        let provinceIndex: [String: Int]
        if let soa, useSoA {
            nationIndex = soa.nationIndex
            provinceIndex = soa.provIndex
        } else {
            var ni = [String: Int](minimumCapacity: nations.count)
            for (i, n) in nations.enumerated() { ni[n.fieldString("id")] = i }
            var pi = [String: Int](minimumCapacity: pCount)
            for (i, p) in provinces.enumerated() { pi[p.fieldString("id")] = i }
            nationIndex = ni
            provinceIndex = pi
        }
        // The states of the living armies targeting each province, in army order.
        var targeting = [Int: [Int]]()
        let autoArmies = r.armyAutonomy.armies
        for a in r.world.armies.asArray where a.fieldNumber("troops") > 0 && a.fieldString("status") != "destroyed" {
            guard let t = autoArmies[a.fieldString("id")].targetId.optionalString, let p = provinceIndex[t], let n = nationIndex[a.fieldString("nationId")] else { continue }
            targeting[p, default: []].append(n)
        }
        if targeting.isEmpty {
            arrows.removeAll(keepingCapacity: true)
            starts.removeAll(keepingCapacity: true)
            appFront = nil
            return
        }
        let owner: [Int]
        var lazyCenters: [TravelPoint]? = nil
        if let soa, useSoA {
            var ow = [Int]()
            ow.reserveCapacity(pCount)
            for i in 0..<pCount { ow.append(Int(soa.provController[i])) }
            owner = ow
        } else {
            owner = provinces.map { nationIndex[$0.fieldString("controller")] ?? -1 }
        }
        func ensureCenters() -> [TravelPoint] {
            if let c = lazyCenters { return c }
            let built: [TravelPoint]
            if let soa, useSoA {
                var arr = [TravelPoint]()
                arr.reserveCapacity(pCount)
                for i in 0..<pCount { arr.append(TravelPoint(x: soa.provCenterX[i], y: soa.provCenterY[i])) }
                built = arr
            } else {
                built = provinces.map { TravelPoint(x: $0.center.x.asNumber, y: $0.center.y.asNumber) }
            }
            lazyCenters = built
            return built
        }
        let scale = r.scale.asNumber
        // Only states at war with the province's holder draw arrows on it: an army marching home after
        // the peace (or a garrison) targets a province too, and used to keep the war's arrows standing.
        var wars = [Int64: Bool]()
        func war(_ a: Int, _ b: Int) -> Bool {
            guard a >= 0, b >= 0, a != b else { return false }
            if let soa, useSoA { return soa.isAtWar(a, b) }
            let k = Int64(min(a, b)) << 32 | Int64(max(a, b))
            if let v = wars[k] { return v }
            let v = RunWindow.atWar(r, nations[a].fieldString("id"), nations[b].fieldString("id")); wars[k] = v; return v
        }
        let app = UnitKinds.enabled && !r.regimes.isNull && r.regimes.enabled.isTruthy
        var previous = [Int: [Arrow]]()
        if app {
            // Two armies can attack one another. Keeping whichever arrow was seen first reversed
            // the displayed direction after reopening a save. Rebuild on changes in the actual
            // front, retaining the animation timestamp of each surviving arrow.
            var active = [Int: [Int]](minimumCapacity: targeting.count)
            for (p, ids) in targeting where owner[p] >= 0 {
                let hostile = ids.filter { war($0, owner[p]) }
                if !hostile.isEmpty { active[p] = hostile }
            }
            if let last = appFront, last.owners == owner, last.targets == active { return }
            appFront = (owner, active)
            targeting = active
            previous = arrows
            arrows = [:]
            starts.removeAll(keepingCapacity: true)
        } else {
            appFront = nil
        }
        for p in provinces.indices {
            if g.byProvince.indices.contains(p) == false || g.byProvince[p].count < Self.minCells || owner[p] < 0 { continue }
            if app && targeting[p] == nil { continue }
            let armies = app ? (targeting[p] ?? []) : (targeting[p] ?? []).filter { war($0, owner[p]) }
            if armies.isEmpty { arrows[p] = nil; starts[p]?.removeAll(); continue }
            let kept = (arrows[p] ?? []).filter { owner[$0.source] == $0.attacker && war($0.attacker, owner[p]) }
            if !kept.isEmpty { arrows[p] = kept; continue }
            arrows[p] = nil
            // EnableBattleArrow.
            var counts = [(Int, Int)]()
            for s in armies where s != owner[p] { if let i = counts.firstIndex(where: { $0.0 == s }) { counts[i].1 += 1 } else { counts.append((s, 1)) } }
            // Largest groups first; a stable sort keeps the first-seen state on a tie.
            var order = Array(counts.indices)
            order.sort { x, y in counts[x].1 != counts[y].1 ? counts[x].1 > counts[y].1 : x < y }
            let groups = order.prefix(2).map { counts[$0] }
            if groups.isEmpty { continue }
            let centers = ensureCenters()
            var byState = [Int: [Int]]()
            for n in neighbors![p] { byState[owner[n], default: []].append(n) }
            var made = [Arrow](), set = starts[p] ?? []
            outer: for (state, count) in groups {
                let sources = byState[state] ?? []
                var rank = Array(sources.indices)
                rank.sort { x, y in
                    let cx = g.byProvince[sources[x]].count, cy = g.byProvince[sources[y]].count
                    return cx != cy ? cx > cy : x < y
                }
                let picks = rank.prefix(Self.count(count)).map { sources[$0] }
                for n in picks {
                    if starts[n]?.contains(p) == true { continue }
                    let key = Int64(n) << 32 | Int64(p)
                    if mids[key] == nil { mids[key] = .some(Self.midPoint(g, n, p, centers)) }
                    guard let mid = mids[key]! else { break outer }
                    func units(_ a: TravelPoint, _ b: TravelPoint) -> Double { jsHypot(a.x - b.x, a.y - b.y) / scale * Self.unitsPerMap }
                    let d1 = units(centers[n], mid), d2 = units(mid, centers[p])
                    if d1 + d2 < Self.minLength { break outer }
                    let vx = mid.x - (centers[n].x + centers[p].x) / 2, vy = mid.y - (centers[n].y + centers[p].y) / 2, len = jsHypot(vx, vy)
                    let push = min(d1, d2) * 0.3 / Self.unitsPerMap * scale
                    let control = len > 1e-9 ? TravelPoint(x: mid.x + vx / len * push, y: mid.y + vy / len * push) : mid
                    let born = previous[p]?.first {
                        $0.source == n && $0.attacker == owner[n] && $0.defender == owner[p]
                    }?.born ?? day
                    made.append(Arrow(source: n, target: p, attacker: owner[n], defender: owner[p], start: centers[n], control: control, end: centers[p], born: born))
                    set.insert(n)
                }
            }
            starts[p] = set
            if !made.isEmpty { arrows[p] = made }
        }
    }
}
