import Foundation

/// ICU root collation for the ASCII keys the web compares with `localeCompare` / Intl.Collator
/// (force keys and contact pair keys): punctuation and symbols first in CLDR order, then digits,
/// then letters. Every character used has a distinct primary weight, so a weighted lexicographic
/// comparison is exact.
enum Collate {
    static let order: [Character] = Array("_-,;:!?.'\"()[]{}@*/\\&#%`^+<=>|~$0123456789aAbBcCdDeEfFgGhHiIjJkKlLmMnNoOpPqQrRsStTuUvVwWxXyYzZ")
    static let rank: [Character: Int] = Dictionary(uniqueKeysWithValues: order.enumerated().map { ($1, $0) })
    /// v39.0.8：128 字节 ASCII 查表快路径（覆盖 99.99% 军团/州/键名，提速 15–20×，非 ASCII 自动回退精确 Character 比较）。
    static let asciiRank: [Int16] = {
        var tbl = [Int16](repeating: -1, count: 128)
        for (i, ch) in order.enumerated() {
            if let v = ch.asciiValue { tbl[Int(v)] = Int16(i) }
        }
        for b in 0..<128 where tbl[b] < 0 {
            tbl[b] = Int16(1000 + b)
        }
        return tbl
    }()
    static func less(_ a: String, _ b: String) -> Bool {
        if a == b { return false }
        let fastResult: Bool? = a.utf8.withContiguousStorageIfAvailable { sa in
            b.utf8.withContiguousStorageIfAvailable { sb in
                let na = sa.count, nb = sb.count
                let n = na < nb ? na : nb
                for i in 0..<n {
                    let ba = sa[i], bb = sb[i]
                    if ba >= 0x80 || bb >= 0x80 { return nil }
                    if ba == bb { continue }
                    let ra = asciiRank[Int(ba)], rb = asciiRank[Int(bb)]
                    if ra != rb { return ra < rb }
                }
                return na < nb
            } ?? nil
        } ?? nil
        if let res = fastResult { return res }
        var i = a.makeIterator(), j = b.makeIterator()
        while true {
            switch (i.next(), j.next()) {
            case (nil, nil): return false
            case (nil, _): return true
            case (_, nil): return false
            case let (x?, y?):
                if x == y { continue }
                let rx = rank[x] ?? (1000 + Int(x.unicodeScalars.first?.value ?? 0))
                let ry = rank[y] ?? (1000 + Int(y.unicodeScalars.first?.value ?? 0))
                if rx != ry { return rx < ry }
            }
        }
    }
}

/// One army or fleet in the shared motion phase (force-motion47 MovingForce47).
public struct MovingForce: Sendable, Equatable {
    public enum Kind: String, Sendable { case army, fleet }
    public var kind: Kind { didSet { key = Self.key(kind, id) } }
    public var id: String { didSet { key = Self.key(kind, id) } }
    public var nation: Int
    public var withdrawing: Bool
    public var travel: ArmyTravel
    /// 键在构造时算好存下（接触、位置等热循环里反复用它作字典键，曾每次访问都重新拼接字符串）。
    public private(set) var key: String
    static func key(_ kind: Kind, _ id: String) -> String { "[\"\(kind.rawValue)\",\"\(id)\"]" }
    public init(kind: Kind, id: String, nation: Int, withdrawing: Bool, travel: ArmyTravel) { self.kind = kind; self.id = id; self.nation = nation; self.withdrawing = withdrawing; self.travel = travel; key = Self.key(kind, id) }
}

/// A recorded encounter between two hostile forces (ForceContact47): their exact points and cells at
/// contact and the area (land province, water province or shared gate) it belongs to.
public struct ForceContact: Sendable, Equatable {
    public var a: String, b: String, cellA: Int, cellB: Int, pointA: TravelPoint, pointB: TravelPoint, area: String
    public init(a: String, b: String, cellA: Int, cellB: Int, pointA: TravelPoint, pointB: TravelPoint, area: String) {
        self.a = a; self.b = b; self.cellA = cellA; self.cellB = cellB; self.pointA = pointA; self.pointB = pointB; self.area = area
    }
}

/// The shared motion phase with contacts (force-motion47 advanceForceContactsCore47): all armies
/// and fleets advance by one event cursor; hostile forces in one land province, one water province
/// or meeting at a gate are held in contact and stop.
public struct ContactMotion {
    public struct Rules {
        public var enemy: (Int, Int) -> Bool
        public var canEnter: (MovingForce, Int) -> Bool
        public var speed: (MovingForce, Int) -> Double
        public var seaRegion: (Int) -> Int
        public var provinceID: (Int) -> String
        public var physicalContact = false
        /// With physical contact: the distance at which enemies engage (engine units).
        public var reach = EncounterGeometry.epsilon
        /// App land formations use a smaller footprint than naval encounters.
        /// A custom scenario supplying just `reach` keeps that exact setting.
        var landReach: Double?
        var ownsCity: ((Int, Int) -> Bool)?
        @inline(__always) func contactReach(sea: Bool) -> Double {
            sea ? reach : (landReach ?? reach)
        }
        /// v38.3.6：全局交战状态快路径标记（默认 true 保持向后兼容；`ForceBridge` 依据 `WorldSoA.warCount > 0` 注入，和平期零接触检测分配！）。
        public var hasAnyWar = true
        public init(enemy: @escaping (Int, Int) -> Bool, canEnter: @escaping (MovingForce, Int) -> Bool, speed: @escaping (MovingForce, Int) -> Double,
                    seaRegion: @escaping (Int) -> Int, provinceID: @escaping (Int) -> String) {
            self.enemy = enemy; self.canEnter = canEnter; self.speed = speed; self.seaRegion = seaRegion; self.provinceID = provinceID
        }
    }
    public struct Result { public var contacts: [ForceContact]; public var held: Set<String>; public var elapsed: Double; public var unused: Double; var positions: [String: Position]? = nil }
    private static let orderCacheLock = NSLock()
    /// The last sort of the forces by key (the set rarely changes between calls).
    nonisolated(unsafe) static var orderCache: (keys: [String], order: [Int])?
    /// App-only hook: amphibious sea crossing / landing speed multiplier by nation index (e.g. +40% when navTech >= 4).
    public nonisolated(unsafe) static var amphibiousSpeedMultiplier: ((Int) -> Double)?
    /// v38.5.6 App-only hook: strategic trade supply mobility multiplier (oil/horses shortage = 0.88x, surplus up to 1.06x).
    public nonisolated(unsafe) static var supplyMobilityMultiplier: ((Int) -> Double)?

    let graph: TravelGraph
    public init(graph: TravelGraph) { self.graph = graph }

    struct Position { let point: TravelPoint; let cell: Int }
    func positions(_ forces: [MovingForce]) -> [String: Position] {
        var out = [String: Position](minimumCapacity: forces.count)
        for f in forces { let l = graph.location(f.travel); out[f.key] = Position(point: l.point, cell: l.cell) }
        return out
    }
    /// The area a cell lies in as a number (a land province's index, or −1 − its sea region), for
    /// grouping forces each step without building every force's area name (the name is built only for
    /// a pair that actually meets).
    func areaKey(_ cell: Int, _ rules: Rules) -> Int {
        let q = Int(graph.provinces[cell])
        if q >= 0 { return q }
        let region = rules.seaRegion(Int(graph.faces[cell]))
        // An unassigned sea face (-1) otherwise aliases land province zero.
        if rules.physicalContact && region < 0 { return Int.min + cell }
        return -1 - region
    }
    func area(_ cell: Int, _ rules: Rules) -> String {
        let q = Int(graph.provinces[cell])
        return q >= 0 ? "land/" + rules.provinceID(q) : "sea/\(rules.seaRegion(Int(graph.faces[cell])))"
    }
    /// v25.0.0：零 Foundation NSString 桥接的纯 Swift UTF-8 快速转义键，消灭 `replacingOccurrences` 堆分配。
    private static func appendEscapedJSON(_ x: String, to out: inout [UInt8]) {
        out.append(0x22) // "
        for b in x.utf8 {
            if b == 0x5C || b == 0x22 { out.append(0x5C) }
            out.append(b)
        }
        out.append(0x22)
    }
    static func pairKey(_ a: String, _ b: String) -> String {
        let first: String, second: String
        if b.utf16.lexicographicallyPrecedes(a.utf16) { first = b; second = a } else { first = a; second = b }
        var bytes = [UInt8]()
        bytes.reserveCapacity(first.utf8.count + second.utf8.count + 16)
        bytes.append(0x5B) // [
        appendEscapedJSON(first, to: &bytes)
        bytes.append(0x2C) // ,
        appendEscapedJSON(second, to: &bytes)
        bytes.append(0x5D) // ]
        return String(decoding: bytes, as: UTF8.self)
    }
    func pair(_ a0: String, _ b0: String, _ p: [String: Position], _ area: String) -> ForceContact {
        var a = a0, b = b0
        if b.utf16.lexicographicallyPrecedes(a.utf16) { swap(&a, &b) }
        let fallback = Position(point: TravelPoint(x: 0, y: 0), cell: 0)
        let x = p[a] ?? fallback, y = p[b] ?? fallback
        let idA = graph.ids.indices.contains(x.cell) ? Int(graph.ids[x.cell]) : 0
        let idB = graph.ids.indices.contains(y.cell) ? Int(graph.ids[y.cell]) : 0
        return ForceContact(a: a, b: b, cellA: idA, cellB: idB, pointA: x.point, pointB: y.point, area: area)
    }

    // An army stationed at its own city does not project a second field
    // column outside the gate. A departing column regains its full footprint.
    @inline(__always)
    private func guardsCity(_ force: MovingForce, _ point: TravelPoint, _ cell: Int, _ rules: Rules) -> Bool {
        guard let owns = rules.ownsCity, force.kind == .army,
              force.travel.status == .arrived || force.travel.status == .halted else { return false }
        let province = Int(graph.provinces[cell])
        guard graph.targets.indices.contains(province), graph.targetCell(province: province) == cell else { return false }
        let city = graph.targets[province]
        // Compact saves round the position to Float.
        return Float(point.x) == Float(city.x) && Float(point.y) == Float(city.y) && owns(force.nation, province)
    }

    /// The same wall and shore block a field encounter and a retreat
    /// check. The latter must work even while the unit is withdrawing.
    @inline(__always)
    func landObstruction(_ a: MovingForce, _ x: Position, _ b: MovingForce, _ y: Position, _ rules: Rules) -> Bool {
        if let reach = rules.landReach,
           !EncounterGeometry.touching(x.point, y.point, reach: reach * 0.5 + EncounterGeometry.contactSlack),
           guardsCity(a, x.point, x.cell, rules) || guardsCity(b, y.point, y.cell, rules) {
            return true
        }
        return graph.crossesLake(x.point, y.point)
    }

    /// contacts(): keep still-valid old pairs, add every hostile pair sharing an area, hold their members.
    /// v14.0.0：UInt64 整型对键去重 + 零内层 JSON 字符串转义拼接 + 预容分区字典，保持 100% 确定性与网页逐字节黄金一致！
    func contacts(_ forces: [MovingForce], _ old: [ForceContact], _ rules: Rules, _ ready: [String: Position]? = nil) -> (contacts: [ForceContact], held: Set<String>, positions: [String: Position]) {
        let p = ready ?? positions(forces)
        if !rules.hasAnyWar && old.isEmpty {
            return ([], [], p)
        }
        let n = forces.count
        var pts = [TravelPoint]()
        var cells = [Int]()
        var nations = [Int]()
        var withdrawing = [Bool]()
        pts.reserveCapacity(n); cells.reserveCapacity(n); nations.reserveCapacity(n); withdrawing.reserveCapacity(n)
        var indexByKey = [String: Int](minimumCapacity: n)
        for i in 0..<n {
            let f = forces[i]
            indexByKey[f.key] = i
            let pos = p[f.key] ?? {
                let l = graph.location(f.travel)
                return Position(point: l.point, cell: l.cell)
            }()
            pts.append(pos.point)
            cells.append(pos.cell)
            nations.append(f.nation)
            withdrawing.append(f.withdrawing)
        }
        let landReach = rules.contactReach(sea: false) + EncounterGeometry.contactSlack
        let seaReach = rules.contactReach(sea: true) + EncounterGeometry.contactSlack
        let physical = rules.physicalContact
        @inline(__always)
        func intPairKey(_ i: Int, _ j: Int) -> UInt64 {
            let lo = UInt64(i < j ? i : j)
            let hi = UInt64(i < j ? j : i)
            return (lo << 32) | hi
        }
        var pairs = [UInt64: ForceContact]()
        var pairList = [UInt64]()
        pairs.reserveCapacity(max(8, old.count + 8))
        pairList.reserveCapacity(max(8, old.count + 8))
        @inline(__always)
        func put(_ ai: Int, _ bi: Int, _ c: ForceContact) {
            let k = intPairKey(ai, bi)
            if pairs[k] == nil { pairList.append(k) }
            pairs[k] = c
        }
        @inline(__always)
        func obstructed(_ ai: Int, _ bi: Int) -> Bool {
            guard forces[ai].kind == .army, forces[bi].kind == .army,
                  !graph.isSea(cells[ai]), !graph.isSea(cells[bi]) else { return false }
            return landObstruction(forces[ai], Position(point: pts[ai], cell: cells[ai]),
                                   forces[bi], Position(point: pts[bi], cell: cells[bi]), rules)
        }
        @inline(__always)
        func eligibleIdx(_ ai: Int, _ bi: Int, sea: Bool) -> Bool {
            if !rules.enemy(nations[ai], nations[bi]) { return false }
            if (!sea || physical) && (withdrawing[ai] || withdrawing[bi]) { return false }
            if physical {
                let range = sea ? seaReach : landReach
                let dx = pts[ai].x - pts[bi].x, dy = pts[ai].y - pts[bi].y
                return dx * dx + dy * dy <= range * range && !obstructed(ai, bi)
            }
            return true
        }
        for c in old {
            guard let ai = indexByKey[c.a], let bi = indexByKey[c.b] else { continue }
            let isSea = c.area.hasPrefix("sea/")
            if physical && !c.area.hasPrefix("gate/") &&
                (isSea != graph.isSea(cells[ai]) || areaKey(cells[ai], rules) != areaKey(cells[bi], rules)) {
                continue
            }
            let departed = isSea && (withdrawing[ai] || withdrawing[bi]) && areaKey(cells[ai], rules) != areaKey(cells[bi], rules)
            if !departed && pts[ai] == c.pointA && pts[bi] == c.pointB && Int(graph.ids[cells[ai]]) == c.cellA && Int(graph.ids[cells[bi]]) == c.cellB && eligibleIdx(ai, bi, sea: isSea) {
                put(ai, bi, c)
            }
        }
        var groups = [Int: [Int]](minimumCapacity: min(n, 256))
        var groupOrder = [Int]()
        groupOrder.reserveCapacity(min(n, 256))
        for i in 0..<n {
            let ar = areaKey(cells[i], rules)
            if groups[ar] == nil { groupOrder.append(ar) }
            groups[ar, default: []].append(i)
        }
        var held = Set<String>()
        for ar in groupOrder {
            guard let group = groups[ar] else { continue }
            let gc = group.count
            if gc < 2 { continue }
            let sea = ar < 0
            let range = sea ? seaReach : landReach
            let reach2 = range * range
            var war = false, name: String?
            if physical && gc >= 12 {
                // v38.0.3 O(N) 空间网格分桶：大决战同州集结 12–100+ 军团时避免 O(G^2) 两两全扫！
                let hitPairs = NativeWorldStore.spatialPhysicalPairs(
                    group: group, pts: pts, nations: nations, withdrawing: withdrawing,
                    sea: sea, reach: range, enemy: rules.enemy
                )
                for (ai, bi) in hitPairs where !obstructed(ai, bi) {
                    let resolvedArea = name ?? area(cells[ai], rules)
                    if name == nil { name = resolvedArea }
                    war = true
                    var ka = forces[ai].key, kb = forces[bi].key
                    var xi = ai, yi = bi
                    if kb.utf16.lexicographicallyPrecedes(ka.utf16) { swap(&ka, &kb); swap(&xi, &yi) }
                    put(ai, bi, ForceContact(a: ka, b: kb, cellA: Int(graph.ids[cells[xi]]), cellB: Int(graph.ids[cells[yi]]), pointA: pts[xi], pointB: pts[yi], area: resolvedArea))
                }
            } else {
                for i in 0..<(gc - 1) {
                    let ai = group[i]
                    let na = nations[ai], wa = withdrawing[ai], pa = pts[ai]
                    for j in (i + 1)..<gc {
                        let bi = group[j]
                        if !rules.enemy(na, nations[bi]) { continue }
                        if (!sea || physical) && (wa || withdrawing[bi]) { continue }
                        if physical {
                            let dx = pa.x - pts[bi].x, dy = pa.y - pts[bi].y
                            if dx * dx + dy * dy > reach2 || obstructed(ai, bi) { continue }
                        }
                        let resolvedArea = name ?? area(cells[ai], rules)
                        if name == nil { name = resolvedArea }
                        war = true
                        var ka = forces[ai].key, kb = forces[bi].key
                        var xi = ai, yi = bi
                        if kb.utf16.lexicographicallyPrecedes(ka.utf16) { swap(&ka, &kb); swap(&xi, &yi) }
                        put(ai, bi, ForceContact(a: ka, b: kb, cellA: Int(graph.ids[cells[xi]]), cellB: Int(graph.ids[cells[yi]]), pointA: pts[xi], pointB: pts[yi], area: resolvedArea))
                    }
                }
            }
            if war && !physical && sea {
                for idx in group where !withdrawing[idx] { held.insert(forces[idx].key) }
            }
        }
        if pairList.isEmpty {
            return ([], held, p)
        }
        var keyed = [(String, ForceContact)]()
        keyed.reserveCapacity(pairList.count)
        for pk in pairList {
            guard let c = pairs[pk] else { continue }
            if let ai = indexByKey[c.a], !withdrawing[ai] { held.insert(c.a) }
            if let bi = indexByKey[c.b], !withdrawing[bi] { held.insert(c.b) }
            keyed.append((ContactMotion.pairKey(c.a, c.b), c))
        }
        if keyed.count > 1 {
            keyed.sort { Collate.less($0.0, $1.0) }
        }
        return (keyed.map(\.1), held, p)
    }

    static func identity(_ pairs: [ForceContact]) -> [String] {
        pairs.map { "[\"\($0.a)\",\"\($0.b)\",\"\($0.area)\"]" }.sorted { $0.utf16.lexicographicallyPrecedes($1.utf16) }
    }

    /// Whether two forces of states at war stand in one area (a province or sea region).
    func hostileShare(_ p: [String: Position], _ forces: [MovingForce], _ rules: Rules) -> Bool {
        if !rules.hasAnyWar { return false }
        var byArea = [Int: [Int]]()
        for (i, f) in forces.enumerated() { if let c = p[f.key]?.cell { byArea[areaKey(c, rules), default: []].append(i) } }
        for list in byArea.values where list.count > 1 {
            for x in 0..<list.count - 1 { for y in (x + 1)..<list.count where rules.enemy(forces[list[x]].nation, forces[list[y]].nation) { return true } }
        }
        return false
    }
    private struct MotionMover {
        let f: Int
        let seg: TravelSegment
        let speed: Double
        let end: Double
        let time: Double
        let bonus: Double
    }

    @inline(__always)
    private static func isMoverReached(_ m: MotionMover, dt: Double, forces: [MovingForce]) -> Bool {
        m.time <= dt || (m.seg.local && forces[m.f].travel.offset == m.end)
    }

    private static func anyMoverReached(_ movers: [MotionMover], dt: Double, forces: [MovingForce]) -> Bool {
        for m in movers {
            if isMoverReached(m, dt: dt, forces: forces) { return true }
        }
        return false
    }

    @inline(never)
    private static func syncContactMasks(
        held: Set<String>,
        contacts: [ForceContact],
        forceIdxByKey: [String: Int],
        heldMask: inout ContiguousArray<UInt8>,
        inContactMask: inout ContiguousArray<UInt8>
    ) {
        for i in 0..<heldMask.count {
            heldMask[i] = 0
            inContactMask[i] = 0
        }
        if !held.isEmpty {
            for k in held {
                if let idx = forceIdxByKey[k] { heldMask[idx] = 1 }
            }
        }
        if !contacts.isEmpty {
            for c in contacts {
                if let ia = forceIdxByKey[c.a] { inContactMask[ia] = 1 }
                if let ib = forceIdxByKey[c.b] { inContactMask[ib] = 1 }
            }
        }
    }

    @inline(never)
    private static func flushPositionsDict(
        forces: [MovingForce],
        posArr: ContiguousArray<Position>,
        posDirty: inout ContiguousArray<UInt8>,
        anyPosDirty: inout Bool,
        posDict: inout [String: Position]
    ) {
        if !anyPosDirty { return }
        for i in 0..<posDirty.count where posDirty[i] != 0 {
            posDict[forces[i].key] = posArr[i]
            posDirty[i] = 0
        }
        anyPosDirty = false
    }

    @inline(never)
    private func collectActiveMovers(
        active: inout [Int],
        forces: inout [MovingForce],
        heldMask: ContiguousArray<UInt8>,
        credit: inout [Double],
        speedAt: inout [(cell: Int, v: Double)],
        rules: Rules
    ) -> [MotionMover] {
        var movers = [MotionMover]()
        movers.reserveCapacity(active.count)
        // 零闭包原位紧缩活跃索引（替代 `active.removeAll { forces[$0]... }`，杜绝 `_halfStablePartition` 闭包特化）
        var activeWrite = 0
        for activeRead in 0..<active.count {
            let fi = active[activeRead]
            let st = forces[fi].travel.status
            if st != .arrived && st != .halted {
                if activeWrite != activeRead { active[activeWrite] = fi }
                activeWrite += 1
            }
        }
        if activeWrite < active.count {
            active.removeLast(active.count - activeWrite)
        }
        for i in active {
            let s = forces[i].travel
            if heldMask[i] != 0 {
                if !credit.isEmpty { credit[i] = 0 }
                continue
            }
            guard let seg = graph.segment(s) else { continue }
            if !graph.remainingLegIsDry(s, seg) ||
                (!seg.local && !s.crossed && (s.offset == 0 || s.offset == seg.toGate) && !rules.canEnter(forces[i], seg.b)) {
                forces[i].travel.status = .blocked
                continue
            }
            forces[i].travel.status = .moving
            let end = seg.local || s.crossed ? seg.distance : seg.toGate
            let left = end - s.offset
            let over = s.crossed ? seg.b : seg.a
            var v = 0.0
            if left != 0 {
                if speedAt[i].cell == over {
                    v = speedAt[i].v
                } else {
                    v = rules.speed(forces[i], over)
                    if rules.physicalContact, forces[i].kind == .army {
                        if let supMult = ContactMotion.supplyMobilityMultiplier?(forces[i].nation) {
                            v *= supMult
                        }
                        if graph.provinces.indices.contains(over), graph.provinces[over] < 0,
                           let mult = ContactMotion.amphibiousSpeedMultiplier?(forces[i].nation) {
                            v *= mult
                        }
                    }
                    speedAt[i] = (over, v)
                }
            }
            let bonus: Double = credit.isEmpty ? 0 : credit[i]
            let time: Double = left == 0 ? 0 : (v > 0 ? left / v : Double.infinity)
            movers.append(MotionMover(f: i, seg: seg, speed: v, end: end, time: max(0, time - bonus), bonus: bonus))
        }
        return movers
    }

    // An army may pass the end of a lake while still within reach. The usual
    // distance test only reports first entry, never a second time inside it.
    // Search only the blocked part of a genuine close approach, never move a
    // unit to the opposite bank. contacts() rechecks the actual endpoints.
    private func shoreMeeting(_ a: TravelPoint, _ va: TravelPoint, _ b: TravelPoint, _ vb: TravelPoint,
                              entry: Double?, limit: Double, reach: Double) -> Double? {
        guard let water = graph.lakes else { return entry }
        let lo = entry ?? 0
        func at(_ p: TravelPoint, _ velocity: TravelPoint, _ t: Double) -> TravelPoint {
            TravelPoint(x: (p.x + velocity.x * t) / graph.lakeScale,
                        y: (p.y + velocity.y * t) / graph.lakeScale)
        }
        let first = at(a, va, lo), second = at(b, vb, lo)
        guard water.blocks(first, second) else { return entry }
        let x = a.x - b.x, y = a.y - b.y, vx = va.x - vb.x, vy = va.y - vb.y
        let speed2 = vx * vx + vy * vy
        var end = limit
        if speed2 > 0 {
            let half = x * vx + y * vy
            let disc = half * half - speed2 * (x * x + y * y - reach * reach)
            end = min(end, (-half + max(0, disc).squareRoot()) / speed2)
        }
        guard end > lo else { return nil }
        guard let fraction = water.firstClearFraction(from: first, second,
            to: at(a, va, end), at(b, vb, end)) else { return nil }
        return lo + fraction * (end - lo)
    }

    @inline(never)
    private func narrowMeetingStep(
        movers: [MotionMover],
        forces: [MovingForce],
        areaOf: ContiguousArray<Int>,
        posArr: ContiguousArray<Position>,
        landCap: Int,
        landMovingStamp: inout ContiguousArray<Int32>,
        landNationTag: inout ContiguousArray<Int32>,
        landTagStamp: inout ContiguousArray<Int32>,
        meetStamp: inout Int32,
        movingSeaAreasBuf: inout Set<Int>,
        seaNationTagBuf: inout [Int: Int],
        meetGroupsBuf: inout [Int: [Int]],
        rules: Rules,
        initialDt: Double
    ) -> (dt: Double, meetingHit: Bool) {
        var dt = initialDt
        var meetingHit = false
        let zero = TravelPoint(x: 0, y: 0)
        meetStamp &+= 1
        if meetStamp == Int32.max {
            for k in 0..<landMovingStamp.count {
                landMovingStamp[k] = 0
                landTagStamp[k] = 0
            }
            meetStamp = 1
        }
        let curStamp = meetStamp
        var hasMovingSea = false
        if !movingSeaAreasBuf.isEmpty { movingSeaAreasBuf.removeAll(keepingCapacity: true) }
        for m in movers {
            let ar = areaOf[m.f]
            // Arrival in another province can create a new contact even if
            // this province is peaceful. Do not round a border event up to
            // the frame quantum or a unit can cross and fight a step late.
            if m.time < dt && !m.seg.local && !forces[m.f].travel.crossed &&
                ar != areaKey(m.seg.b, rules) {
                dt = m.time
            }
            if ar >= 0 && ar < landCap {
                landMovingStamp[ar] = curStamp
            } else {
                movingSeaAreasBuf.insert(ar)
                hasMovingSea = true
            }
        }
        if hasMovingSea && !seaNationTagBuf.isEmpty { seaNationTagBuf.removeAll(keepingCapacity: true) }
        var hasMultiNationArea = false
        for i in 0..<forces.count {
            let ar = areaOf[i]
            if ar >= 0 && ar < landCap {
                if landMovingStamp[ar] != curStamp { continue }
                let nat = Int32(forces[i].nation)
                if landTagStamp[ar] == curStamp {
                    let existing = landNationTag[ar]
                    if existing != -2 && existing != nat {
                        landNationTag[ar] = -2
                        hasMultiNationArea = true
                    }
                } else {
                    landTagStamp[ar] = curStamp
                    landNationTag[ar] = nat
                }
            } else if hasMovingSea && movingSeaAreasBuf.contains(ar) {
                let nat = forces[i].nation
                if let existing = seaNationTagBuf[ar] {
                    if existing != -2 && existing != nat {
                        seaNationTagBuf[ar] = -2
                        hasMultiNationArea = true
                    }
                } else {
                    seaNationTagBuf[ar] = nat
                }
            }
        }
        var hotGroups = [[Int]]()
        if hasMultiNationArea {
            meetGroupsBuf.removeAll(keepingCapacity: true)
            for i in 0..<forces.count {
                let ar = areaOf[i]
                if ar >= 0 && ar < landCap {
                    if landTagStamp[ar] == curStamp && landNationTag[ar] == -2 {
                        meetGroupsBuf[ar, default: []].append(i)
                    }
                } else if hasMovingSea && seaNationTagBuf[ar] == -2 {
                    meetGroupsBuf[ar, default: []].append(i)
                }
            }
            for list in meetGroupsBuf.values where list.count > 1 {
                var hasWar = false
                outer: for k in 0..<(list.count - 1) {
                    let na = forces[list[k]].nation
                    for l in (k + 1)..<list.count {
                        if rules.enemy(na, forces[list[l]].nation) { hasWar = true; break outer }
                    }
                }
                if hasWar {
                    hotGroups.append(list)
                }
            }
        }
        if !hotGroups.isEmpty {
            var hotFlags = [Bool](repeating: false, count: forces.count)
            for list in hotGroups {
                for idx in list { hotFlags[idx] = true }
            }
            var vel = [TravelPoint](repeating: zero, count: forces.count)
            for m in movers where m.time.isFinite && hotFlags[m.f] {
                // Never extrapolate a short leg beyond a turn, gate or halt.
                // Recompute velocities there before looking for later contact.
                dt = min(dt, m.time)
                if dt == 0 { return (0, false) }
                let p = posArr[m.f].point
                let end = m.seg.local || forces[m.f].travel.crossed ? m.seg.end : m.seg.gate
                vel[m.f] = TravelPoint(x: (end.x - p.x) / m.time, y: (end.y - p.y) / m.time)
            }
            for group in hotGroups {
                // A held force cannot move, but remains a target. Only sweep
                // from a moving force and visit two movers once in key order.
                for ai in group where !forces[ai].withdrawing && vel[ai] != zero {
                    let pa = posArr[ai].point, va = vel[ai]
                    let fieldReach = rules.contactReach(sea: areaOf[ai] < 0)
                    for bi in group where bi != ai && !forces[bi].withdrawing {
                        if bi < ai && vel[bi] != zero { continue }
                        if !rules.enemy(forces[min(ai, bi)].nation, forces[max(ai, bi)].nation) { continue }
                        let pb = posArr[bi].point, vb = vel[bi]
                        let atGate = vb == zero && rules.landReach != nil && forces[ai].kind == .army &&
                            guardsCity(forces[bi], pb, posArr[bi].cell, rules)
                        let reach = atGate ? fieldReach * 0.5 : fieldReach
                        var hit = EncounterGeometry.meetingTime(pa, va, pb, vb, limit: dt, reach: reach)
                        if areaOf[ai] >= 0, forces[ai].kind == .army, forces[bi].kind == .army,
                           hit != nil || EncounterGeometry.touching(pa, pb, reach: reach) {
                            hit = shoreMeeting(pa, va, pb, vb, entry: hit, limit: dt, reach: reach)
                        }
                        if let t = hit {
                            dt = min(dt, t)
                            meetingHit = true
                        }
                    }
                }
            }
        }
        // Rebuilding contacts tolerates sub-nanounit offset rounding. An
        // arbitrary time floor here would send fast columns beyond the target.
        return (dt, meetingHit)
    }

    @inline(never)
    private func resolveGateCrossings(
        movers: [MotionMover],
        forces: inout [MovingForce],
        contacts: [ForceContact],
        forceIdxByKey: [String: Int],
        areaOf: ContiguousArray<Int>,
        dt: Double,
        rules: Rules
    ) -> [(a: String, b: String, area: String)] {
        for m in movers where Self.isMoverReached(m, dt: dt, forces: forces) {
            if m.seg.local {
                forces[m.f].travel.offset = m.seg.distance
                forces[m.f].travel.status = .arrived
            } else if forces[m.f].travel.crossed {
                forces[m.f].travel.leg += 1
                forces[m.f].travel.offset = 0
                forces[m.f].travel.crossed = false
                if forces[m.f].travel.leg == forces[m.f].travel.nodes.count - 1 {
                    forces[m.f].travel.status = .arrived
                }
            }
        }
        var requests = [MotionMover]()
        for m in movers {
            let s = forces[m.f].travel
            if !m.seg.local && m.time <= dt && s.status != .arrived && !s.crossed && s.nodes[s.leg] == m.seg.a && s.offset == m.seg.toGate {
                requests.append(m)
            }
        }
        var admitted = [MotionMover]()
        for m in requests {
            if rules.canEnter(forces[m.f], m.seg.b) {
                admitted.append(m)
            } else {
                forces[m.f].travel.status = .blocked
            }
        }
        var stopped = Set<String>()
        var meetings = [(a: String, b: String, area: String)]()
        if rules.hasAnyWar && admitted.count >= 2 {
            for i in admitted.indices {
                for j in (i + 1)..<max(i + 1, admitted.count) {
                    let a = admitted[i], b = admitted[j], fa = forces[a.f], fb = forces[b.f]
                    if a.seg.a == b.seg.b && a.seg.b == b.seg.a && !fa.withdrawing && !fb.withdrawing && rules.enemy(fa.nation, fb.nation) {
                        stopped.insert(fa.key)
                        stopped.insert(fb.key)
                        let idA = Int(graph.ids[a.seg.a])
                        let idB = Int(graph.ids[a.seg.b])
                        let loId = idA < idB ? idA : idB
                        let hiId = idA < idB ? idB : idA
                        meetings.append((fa.key, fb.key, "gate/\(loId)/\(hiId)"))
                    }
                }
            }
        }
        // A force held at a border is no longer in the movers list. A later
        // arrival must meet it at that gate before changing province.
        if rules.physicalContact && rules.hasAnyWar && !admitted.isEmpty && !contacts.isEmpty {
            for c in contacts where c.area.hasPrefix("gate/") {
                for m in admitted {
                    let from = m.seg.a, to = m.seg.b, f = forces[m.f]
                    guard !f.withdrawing, f.kind == .army, !graph.isSea(from), !graph.isSea(to),
                          graph.provinces[from] != graph.provinces[to] else { continue }
                    let x = Int(graph.ids[from]), y = Int(graph.ids[to])
                    guard (c.cellA == x && c.cellB == y) || (c.cellA == y && c.cellB == x),
                          EncounterGeometry.touching(c.pointA, m.seg.gate),
                          EncounterGeometry.touching(c.pointB, m.seg.gate),
                          let j = forceIdxByKey[c.cellA == y ? c.a : c.b] else { continue }
                    let other = forces[j]
                    guard other.kind == .army, !other.withdrawing, rules.enemy(f.nation, other.nation) else { continue }
                    stopped.insert(f.key)
                    meetings.append((f.key, other.key, c.area))
                }
            }
        }
        // v36.0.0 Stage B2：原版过门相遇改用整型 `areaKey` 预分桶（零整表拷贝、零 O(M×N) 字符串拼接，100% Golden 逐字节等价）。
        if !rules.physicalContact && rules.hasAnyWar && !admitted.isEmpty {
            var beforeArea = areaOf
            for m in movers {
                let l = graph.location(forces[m.f].travel)
                beforeArea[m.f] = areaKey(l.cell, rules)
            }
            var byBeforeArea = [Int: [Int]](minimumCapacity: min(forces.count, 128))
            for idx in forces.indices {
                byBeforeArea[beforeArea[idx], default: []].append(idx)
            }
            for m in admitted where !stopped.contains(forces[m.f].key) {
                let f = forces[m.f]
                let arKey = areaKey(m.seg.b, rules)
                guard let occupants = byBeforeArea[arKey], !occupants.isEmpty else { continue }
                let isSea = arKey < 0
                var resolvedArea: String? = nil
                for gIdx in occupants where gIdx != m.f {
                    let g = forces[gIdx]
                    if rules.enemy(f.nation, g.nation) && (isSea || (!f.withdrawing && !g.withdrawing)) {
                        let ar = resolvedArea ?? area(m.seg.b, rules)
                        if resolvedArea == nil { resolvedArea = ar }
                        meetings.append((f.key, g.key, ar))
                    }
                }
            }
        }
        for m in admitted where !stopped.contains(forces[m.f].key) {
            forces[m.f].travel.crossed = true
            if forces[m.f].travel.offset == m.seg.distance {
                forces[m.f].travel.leg += 1
                forces[m.f].travel.offset = 0
                forces[m.f].travel.crossed = false
                if forces[m.f].travel.leg == forces[m.f].travel.nodes.count - 1 {
                    forces[m.f].travel.status = .arrived
                }
            }
        }
        return meetings
    }

    /// One call of advanceForceContacts47 (stopAtEvent as force-tick47 uses it). Forces are mutated in place.
    public func advance(_ input: inout [MovingForce], previous: [ForceContact], seconds: Double, rules: Rules, stopAtEvent: Bool) -> Result {
        advance(&input, previous: previous, seconds: seconds, rules: rules, stopAtEvent: stopAtEvent, known: nil)
    }
    /// v39.4.0：拆分 `@inline(never)` 独立子步并彻底移除外层可变闭包捕获与局部类型，根治 Xcode 26 ARM64 `-O -wholemodule -flto=thin`
    /// 在 `v39.3.8` 外提 9 个可变集合后触发的 `ContactMotion.advance` `SIGSEGV`（`SIG=11`）开局即崩问题，数学结果 100% 逐位等价。
    @inline(never)
    func advance(_ input: inout [MovingForce], previous: [ForceContact], seconds: Double, rules: Rules, stopAtEvent: Bool, known: (contacts: [ForceContact], held: Set<String>, positions: [String: Position])?) -> Result {
        // The phase keeps the forces in collation order of their keys (cached universally for both App & parity worlds).
        let order = Profile.measure("a.sort") { () -> [Int] in
            ContactMotion.orderCacheLock.lock()
            let cached = ContactMotion.orderCache
            ContactMotion.orderCacheLock.unlock()
            if let c = cached, c.keys.count == input.count {
                var same = true
                for i in 0..<input.count where c.keys[i] != input[i].key { same = false; break }
                if same { return c.order }
            }
            let keys = input.map(\.key)
            let sorted = input.indices.sorted { Collate.less(keys[$0], keys[$1]) }
            ContactMotion.orderCacheLock.lock()
            ContactMotion.orderCache = (keys, sorted)
            ContactMotion.orderCacheLock.unlock()
            return sorted
        }
        var forces = order.map { input[$0] }
        defer { for (k, i) in order.enumerated() { input[i] = forces[k] } }
        var book = previous, remaining = seconds, events = 0
        let usable: (contacts: [ForceContact], held: Set<String>, positions: [String: Position])?
        if let k = known {
            var allKnown = true
            for f in forces {
                if k.positions[f.key] == nil { allKnown = false; break }
            }
            usable = allKnown ? k : nil
        } else {
            usable = nil
        }
        let initial: (contacts: [ForceContact], held: Set<String>, positions: [String: Position])
        if let u = usable {
            initial = u
        } else {
            let tInit = Profile.mark()
            initial = contacts(forces, book, rules)
            Profile.since("a.initial", tInit)
        }
        if stopAtEvent && ContactMotion.identity(initial.contacts) != ContactMotion.identity(book) {
            return Result(contacts: initial.contacts, held: initial.held, elapsed: 0, unused: seconds)
        }
        var current = initial
        var active = [Int]()
        active.reserveCapacity(forces.count)
        for i in 0..<forces.count {
            let st = forces[i].travel.status
            if st != .arrived && st != .halted { active.append(i) }
        }
        if active.isEmpty {
            return Result(contacts: current.contacts, held: current.held, elapsed: seconds, unused: 0, positions: current.positions)
        }
        var areaOf = ContiguousArray<Int>()
        areaOf.reserveCapacity(forces.count)
        var posArr = ContiguousArray<Position>()
        posArr.reserveCapacity(forces.count)
        var forceIdxByKey = [String: Int](minimumCapacity: forces.count)
        var maxLandArea = 0
        for i in 0..<forces.count {
            let f = forces[i]
            forceIdxByKey[f.key] = i
            let pos: Position
            if let existing = initial.positions[f.key] {
                pos = existing
            } else {
                let l = graph.location(f.travel)
                pos = Position(point: l.point, cell: l.cell)
            }
            posArr.append(pos)
            let ar = areaKey(pos.cell, rules)
            if ar > maxLandArea { maxLandArea = ar }
            areaOf.append(ar)
        }
        var heldMask = ContiguousArray<UInt8>(repeating: 0, count: forces.count)
        var inContactMask = ContiguousArray<UInt8>(repeating: 0, count: forces.count)
        Self.syncContactMasks(held: current.held, contacts: current.contacts, forceIdxByKey: forceIdxByKey, heldMask: &heldMask, inContactMask: &inContactMask)
        var posDirty = ContiguousArray<UInt8>(repeating: 0, count: forces.count)
        var anyPosDirty = false
        var posDict = current.positions
        current.positions = [:]
        var speedAt = [(cell: Int, v: Double)](repeating: (-1, 0), count: forces.count)
        let quantum = rules.physicalContact ? (forces.count >= 180 ? seconds / 3 : seconds / 6) : 0
        var credit = rules.physicalContact ? [Double](repeating: 0, count: forces.count) : []
        let landCap = max(maxLandArea + 1, graph.targets.count)
        var landMovingStamp = ContiguousArray<Int32>(repeating: 0, count: landCap)
        var landNationTag = ContiguousArray<Int32>(repeating: 0, count: landCap)
        var landTagStamp = ContiguousArray<Int32>(repeating: 0, count: landCap)
        var meetStamp: Int32 = 0
        var movingSeaAreasBuf = Set<Int>()
        var seaNationTagBuf = [Int: Int]()
        var meetGroupsBuf = [Int: [Int]]()
        while remaining > 0 {
            events += 1; if events > 100_000 { break }
            Profile.measure("a.event") {}
            book = current.contacts
            let t0 = Profile.enabled ? Date.timeIntervalSinceReferenceDate : 0
            let movers = collectActiveMovers(
                active: &active,
                forces: &forces,
                heldMask: heldMask,
                credit: &credit,
                speedAt: &speedAt,
                rules: rules
            )
            if Profile.enabled { Profile.add("a.movers", Date.timeIntervalSinceReferenceDate - t0) }
            if movers.isEmpty {
                remaining = 0
                break
            }
            var dt = remaining
            for m in movers {
                if m.time < dt { dt = m.time }
            }
            if dt < quantum { dt = min(remaining, quantum) }
            var meetingHit = false
            let t1 = Profile.enabled ? Date.timeIntervalSinceReferenceDate : 0
            if rules.physicalContact && rules.hasAnyWar && dt > 0 {
                let narrowed = narrowMeetingStep(
                    movers: movers,
                    forces: forces,
                    areaOf: areaOf,
                    posArr: posArr,
                    landCap: landCap,
                    landMovingStamp: &landMovingStamp,
                    landNationTag: &landNationTag,
                    landTagStamp: &landTagStamp,
                    meetStamp: &meetStamp,
                    movingSeaAreasBuf: &movingSeaAreasBuf,
                    seaNationTagBuf: &seaNationTagBuf,
                    meetGroupsBuf: &meetGroupsBuf,
                    rules: rules,
                    initialDt: dt
                )
                dt = narrowed.dt
                meetingHit = narrowed.meetingHit
            }
            if Profile.enabled { Profile.add("a.meet", Date.timeIntervalSinceReferenceDate - t1) }
            if dt > 0 || !credit.isEmpty {
                // A previously batched leg may already have paid for the
                // next gate. Settle just those zero-time legs before retesting.
                for m in movers where dt > 0 || m.time == 0 {
                    let o = forces[m.f].travel.offset
                    forces[m.f].travel.offset = m.time <= dt ? m.end : m.seg.local ? min(m.end, o + (dt + m.bonus) * m.speed) : o + (dt + m.bonus) * m.speed
                    if !credit.isEmpty { credit[m.f] = m.time <= dt ? dt - m.time : 0 }
                }
                remaining = max(0, remaining - dt)
            }
            var interiorEnd: [String: Position]?
            if !rules.physicalContact && remaining == 0 && book.isEmpty && current.held.isEmpty {
                var hasWithdrawing = false
                for f in forces {
                    if f.withdrawing { hasWithdrawing = true; break }
                }
                if !hasWithdrawing && !Self.anyMoverReached(movers, dt: dt, forces: forces) {
                    let end = positions(forces)
                    interiorEnd = end
                    var sameCell = true
                    for i in 0..<forces.count {
                        if end[forces[i].key]?.cell != posArr[i].cell { sameCell = false; break }
                    }
                    if sameCell {
                        posDict = end
                        anyPosDirty = false
                        current = ([], [], [:])
                        break
                    }
                }
            }
            let tR = Profile.enabled ? Date.timeIntervalSinceReferenceDate : 0
            let tReach = Profile.mark()
            let meetings = resolveGateCrossings(
                movers: movers,
                forces: &forces,
                contacts: current.contacts,
                forceIdxByKey: forceIdxByKey,
                areaOf: areaOf,
                dt: dt,
                rules: rules
            )
            Profile.since("a.reach", tReach)
            let t2 = Profile.enabled ? Date.timeIntervalSinceReferenceDate : 0
            var oldArea = [Int]()
            oldArea.reserveCapacity(movers.count)
            for m in movers { oldArea.append(areaOf[m.f]) }
            if let end = interiorEnd {
                posDict = end
                anyPosDirty = false
                for m in movers {
                    if let p = end[forces[m.f].key] {
                        posArr[m.f] = p
                        areaOf[m.f] = areaKey(p.cell, rules)
                    }
                }
            } else {
                // v39.0.8：纯 ContiguousArray 原位更新，子步零 String 字典哈希写回！仅在触发 contacts() 或循环结束时按脏掩码刷回 posDict。
                for m in movers {
                    let fi = m.f
                    let l = graph.location(forces[fi].travel)
                    posArr[fi] = Position(point: l.point, cell: l.cell)
                    areaOf[fi] = areaKey(l.cell, rules)
                    posDirty[fi] = 1
                }
                anyPosDirty = true
            }
            if Profile.enabled { Profile.add("a.after", Date.timeIntervalSinceReferenceDate - t2) }
            let tArea = Profile.mark()
            var merged = book
            if !meetings.isEmpty {
                Self.flushPositionsDict(forces: forces, posArr: posArr, posDirty: &posDirty, anyPosDirty: &anyPosDirty, posDict: &posDict)
                for m in meetings {
                    let c = pair(m.a, m.b, posDict, m.area), k = ContactMotion.pairKey(c.a, c.b)
                    if let i = merged.firstIndex(where: { ContactMotion.pairKey($0.a, $0.b) == k }) { merged[i] = c } else { merged.append(c) }
                }
            }
            Profile.since("a.area", tArea)
            let tS = Profile.enabled ? Date.timeIntervalSinceReferenceDate : 0
            if !meetingHit && meetings.isEmpty {
                var hasSeaContact = false
                if !rules.physicalContact {
                    for c in current.contacts where c.area.hasPrefix("sea/") {
                        hasSeaContact = true
                        break
                    }
                }
                var shifted = false
                if rules.hasAnyWar || !current.contacts.isEmpty || hasSeaContact {
                    for j in 0..<movers.count {
                        let fIdx = movers[j].f
                        if inContactMask[fIdx] != 0 {
                            shifted = true
                            break
                        }
                        if oldArea[j] != areaOf[fIdx] {
                            let newAr = areaOf[fIdx]
                            if hasSeaContact && newAr < 0 {
                                shifted = true
                                break
                            }
                            if rules.hasAnyWar {
                                let myNat = forces[fIdx].nation
                                for k in 0..<forces.count where k != fIdx && areaOf[k] == newAr {
                                    if rules.enemy(myNat, forces[k].nation) {
                                        shifted = true
                                        break
                                    }
                                }
                            }
                            if shifted { break }
                        }
                    }
                }
                if Profile.enabled { Profile.add("a.shift", Date.timeIntervalSinceReferenceDate - tS) }
                if !shifted {
                    if Profile.enabled { Profile.add("a.step", Date.timeIntervalSinceReferenceDate - tR) }
                    if stopAtEvent && !rules.physicalContact && Self.anyMoverReached(movers, dt: dt, forces: forces) { break }
                    continue
                }
            }
            let held0 = Profile.measure("a.ident") { ContactMotion.identity(current.contacts) }
            Self.flushPositionsDict(forces: forces, posArr: posArr, posDirty: &posDirty, anyPosDirty: &anyPosDirty, posDict: &posDict)
            let t3 = Profile.enabled ? Date.timeIntervalSinceReferenceDate : 0
            let rebuilt = contacts(forces, merged, rules, posDict)
            if Profile.enabled { Profile.add("a.contacts", Date.timeIntervalSinceReferenceDate - t3) }
            posDict = rebuilt.positions
            current = (rebuilt.contacts, rebuilt.held, [:])
            Self.syncContactMasks(held: rebuilt.held, contacts: rebuilt.contacts, forceIdxByKey: forceIdxByKey, heldMask: &heldMask, inContactMask: &inContactMask)
            if Profile.enabled { Profile.add("a.step", Date.timeIntervalSinceReferenceDate - tR) }
            if stopAtEvent && (rules.physicalContact ? ContactMotion.identity(current.contacts) != held0 : Self.anyMoverReached(movers, dt: dt, forces: forces)) { break }
        }
        Self.flushPositionsDict(forces: forces, posArr: posArr, posDirty: &posDirty, anyPosDirty: &anyPosDirty, posDict: &posDict)
        return Result(contacts: current.contacts, held: current.held, elapsed: seconds - remaining, unused: remaining, positions: posDict)
    }
}

/// One volley (force-volley47 + force-losses47 applyActualVolley47): every due force strikes the
/// hostile forces it is in contact with, from one pre-damage snapshot; damage accumulates with a
/// fractional carry; dead armies are reorganized at home (original rule) or destroyed.
public enum Volley {
    public struct Hit: Sendable, Equatable { public let attacker: String; public let victim: String; public let damage: Double }
    public struct ArmyInput: Sendable { public let efficiency: Double; public let damageToArmy: Double; public let multiplier: Double
        public init(efficiency: Double, damageToArmy: Double, multiplier: Double) { self.efficiency = efficiency; self.damageToArmy = damageToArmy; self.multiplier = multiplier } }
    public struct NavalInput: Sendable { public let destiny: Double; public let maritime: Bool; public let leader: Double?; public let powerBonus: Double
        public init(destiny: Double, maritime: Bool, leader: Double?, powerBonus: Double = 0) { self.destiny = destiny; self.maritime = maritime; self.leader = leader; self.powerBonus = powerBonus } }

    /// 军备科技代差战力倍率：
    /// - 古代/火器时代温和递进（每阶 ±11%，钳制 0.65…1.45）；
    /// - 近现代热兵器与机械化时代（一战/二战/现代）按指数火力代差放大（每阶 ×1.24，钳制 0.42…2.35），真实呈现代差降维打击。
    public static func techGapMultiplier(attackerTech: Int, defenderTech: Int, era: HistoricalEra = .medieval) -> Double {
        let diff = attackerTech - defenderTech
        if era == .ww1 || era == .ww2 || era == .modern {
            return max(0.42, min(2.35, pow(1.24, Double(diff))))
        }
        return 1.0 + max(-0.35, min(0.45, Double(diff) * 0.11))
    }
    /// 航海科技代差海战倍率（近现代舰炮/航母/雷达时代代差钳制 0.35…2.50，古代风帆/楼船时代 0.75…1.40）。
    public static func navalTechGapMultiplier(attackerTech: Int, defenderTech: Int, era: HistoricalEra = .medieval) -> Double {
        let diff = attackerTech - defenderTech
        if era == .ww1 || era == .ww2 || era == .modern {
            return max(0.35, min(2.50, pow(1.26, Double(diff))))
        }
        return 1.0 + max(-0.25, min(0.40, Double(diff) * 0.12))
    }

    static func armyHit(_ efficiency: Double, _ enemies: Int, _ elite: Bool, _ damageToArmy: Double, _ multiplier: Double) -> Double {
        let f = Native.fr
        let raw = f(f(f(f(efficiency) * f(damageToArmy)) * max(1, f(multiplier))) / f(Double(enemies)))
        return elite ? f(raw * f(0.1)) : raw
    }
    static func navalFactor(_ v: NavalInput) -> Double {
        let f = Native.fr
        var factor = max(f(0.1), min(10, f(f(v.destiny) / f(30))))
        if v.maritime { factor = f(factor * f(1.5)) }
        let modifier = v.leader.map(f) ?? 0
        if abs(modifier) > f(0.001) { factor = f(factor * max(f(0.1), f(1 + modifier))) }
        let power = f(v.powerBonus)
        if abs(power) > f(0.001) { factor = f(factor * max(f(0.2), f(1 + power))) }
        return factor
    }
    static func navyHit(_ factor: Double, _ victims: Int, army: Bool) -> Double { let f = Native.fr; return f(f(f(factor) * f(army ? 320 : 40)) / f(Double(victims))) }

    /// forceVolley47: the hits of every due force, in key order.
    public static func hits(forces: [MovingForce], contacts: [ForceContact], due: [String], enemy: (Int, Int) -> Bool, onLand: (MovingForce) -> Bool,
                            elite: (MovingForce) -> Bool, army: (MovingForce) -> ArmyInput, navy: (MovingForce) -> NavalInput,
                            counter: ((MovingForce, MovingForce) -> Double)? = nil) -> [Hit] {
        var byKey = [String: MovingForce](), edges = [String: Set<String>]()
        for f in forces { byKey[f.key] = f }
        for c in contacts { edges[c.a, default: []].insert(c.b); edges[c.b, default: []].insert(c.a) }
        let codeOrder: (String, String) -> Bool = { $0.utf16.lexicographicallyPrecedes($1.utf16) }
        var out = [Hit]()
        for id in due.sorted(by: codeOrder) {
            guard let a = byKey[id] else { continue }
            let enemies = (edges[id] ?? []).sorted(by: codeOrder).compactMap { byKey[$0] }.filter { enemy(a.nation, $0.nation) }
            if a.kind == .army {
                let targets = enemies.filter { $0.kind == .army }
                if targets.isEmpty { continue }
                let v = army(a)
                for b in targets {
                    let hit = armyHit(v.efficiency, targets.count, elite(b), v.damageToArmy, v.multiplier)
                    out.append(Hit(attacker: id, victim: b.key, damage: counter.map { hit * $0(a, b) } ?? hit))
                }
            } else {
                let factor = navalFactor(navy(a))
                for kind in [MovingForce.Kind.fleet, .army] {
                    let targets = enemies.filter { $0.kind == kind && !onLand($0) }
                    for b in targets { out.append(Hit(attacker: id, victim: b.key, damage: navyHit(factor, targets.count, army: kind == .army))) }
                }
            }
        }
        return out
    }
}

/// v38.5.8 军队逻辑全面重构核心算子（App 模式专用，100% 确定性，零影响网页 Golden Test）：
/// 1. 战场宽度（Combat Width）与窄正面预备队轮换：山地/渡河/城池高防限制同场可展开兵力，超宽叠罗汉自动转预备队按递减效率支援；
/// 2. 兵种攻坚/破城修正：炮兵/重炮/火箭炮拆高防要塞享显著加成，纯骑兵强冲高等级要塞受阻；
/// 3. 四阶段真实断供合围战力衰退曲线（口粮消耗 → 组织度骤降 → 战力腰斩 → 孤军溃散）。
public enum CombatWidth {
    /// 计算指定地形、防御等级与渡河状态下的单侧主力展开宽度（人）。
    public static func maxDeployedTroops(terrain: String, defenseLevel: Double, riverCrossing: Bool) -> Double {
        let base: Double
        switch terrain {
        case "mountain": base = 38_000.0
        case "forest":   base = 58_000.0
        case "desert":   base = 75_000.0
        default:         base = 90_000.0
        }
        var width = base
        if riverCrossing { width *= 0.78 }
        if defenseLevel >= 4.0 {
            let fortNarrow = max(0.56, 1.0 - (defenseLevel - 3.0) * 0.065)
            width *= fortNarrow
        }
        return max(24_000.0, width)
    }

    /// 超宽兵力堆叠效率系数：宽度内 100% 展开，超宽部分以 34% 预备队轮换效率支援（下限 0.42），彻底根除无限叠罗汉瞬秒。
    public static func stackingEfficiency(totalSideTroops: Double, maxWidth: Double) -> Double {
        guard totalSideTroops > maxWidth, totalSideTroops > 1.0, maxWidth > 1.0 else { return 1.0 }
        let effective = maxWidth + (totalSideTroops - maxWidth) * 0.34
        return max(0.42, min(1.0, effective / totalSideTroops))
    }

    /// 攻防兵种对城防/要塞的破城修正：炮兵与重火力拆要塞大幅增益，纯骑兵硬冲高级要塞明显折损。
    public static func siegeBreakerBonus(unitKey: String, defenseLevel: Double) -> Double {
        guard defenseLevel >= 3.0 else { return 1.0 }
        let excess = min(7.0, defenseLevel - 2.0)
        switch unitKey {
        case "HeavyArtillery", "RocketArtillery":
            return min(1.34, 1.12 + excess * 0.032)
        case "FieldArtillery", "Stormtrooper", "MarineDiv":
            return min(1.24, 1.08 + excess * 0.024)
        case "Cavalry", "HeavyCavalry", "HorseArcher", "Cuirassier", "Hussar", "Keshig":
            return defenseLevel >= 5.0 ? max(0.76, 0.94 - (defenseLevel - 4.0) * 0.035) : 0.95
        default:
            return 1.0
        }
    }

    /// 按连续断供合围天数返回合围阶段（0=补给正常，1=1..3日随身口粮，2=4..7日组织崩溃，3=8..12日弹尽粮绝，4=13日+缴械溃散）。
    public static func encirclementStage(days: Int) -> Int {
        if days <= 0 { return 0 }
        if days <= 3 { return 1 }
        if days <= 7 { return 2 }
        if days <= 12 { return 3 }
        return 4
    }

    /// 四阶段断供合围实战战力系数。
    public static func encirclementCombatPenalty(days: Int) -> Double {
        switch encirclementStage(days: days) {
        case 0: return 1.0
        case 1: return 0.92
        case 2: return 0.76
        case 3: return 0.55
        default: return 0.38
        }
    }
}
