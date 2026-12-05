import Foundation

/// The military state of the run in the typed form of the motion and contact ports (force-runtime47
/// actualForces47, force-motion47): armies and fleets with their travel records (cell ids ↔ graph
/// indices), contacts, and the contact reconciliation after a political change.
public final class ForceBridge {
    public let graph: TravelGraph
    let index: [Int: Int]
    var staticRegions: [Int: Int]?
    var staticRegionArray: [Int] = []
    var staticProvinceIds = [String]()
    public init(graph: TravelGraph) {
        self.graph = graph
        var m = [Int: Int](); for (i, id) in graph.ids.enumerated() { m[Int(id)] = i }; index = m
    }
    static let statuses: [String: ArmyTravel.Status] = ["moving": .moving, "arrived": .arrived, "blocked": .blocked, "halted": .halted]
    static func point(_ p: JS) -> TravelPoint { TravelPoint(x: p.x.asNumber, y: p.y.asNumber) }
    static func json(_ p: TravelPoint) -> JS { let o = JS.object(); o.x = JS(p.x); o.y = JS(p.y); return o }

    /// Parsed travel records. Records are replaced (never edited) when a force moves or gets an order,
    /// so a record object parses once; the cache keeps the object alive (its identity cannot be reused)
    /// and re-checks the fields that change with movement.
    private let parseLock = NSLock()
    private var parsed = [ObjectIdentifier: (record: JS, travel: ArmyTravel, nodes: Int, status: String)]()
    public func travel(_ t: JS) -> ArmyTravel {
        parseLock.lock()
        let v = travelLocked(t)
        parseLock.unlock()
        return v
    }
    /// v25.0.0 / v29.0.0：调用方已持有 `parseLock` 时的零重复加锁版本；App 模式下行军记录永不原位修改（恒为 clone/新建），指针命中即免 4 次 JS 字典查表！
    @inline(__always)
    private func travelLocked(_ t: JS) -> ArmyTravel {
        let id = ObjectIdentifier(t)
        if UnitKinds.enabled, let c = parsed[id], c.record === t {
            return c.travel
        }
        let leg = t.fieldInt("leg"), offset = t.fieldNumber("offset"), nodeLen = t.nodes.length, statusStr = t.fieldString("status")
        if let c = parsed[id], c.record === t, c.travel.leg == leg, c.travel.offset == offset, c.nodes == nodeLen, c.status == statusStr {
            return c.travel
        }
        let value = parse(t)
        if parsed.count > 8192 { parsed.removeAll(keepingCapacity: true) }
        parsed[id] = (t, value, nodeLen, statusStr)
        return value
    }
    private func parse(_ t: JS) -> ArmyTravel {
        var a = ArmyTravel(origin: Self.point(t.origin), nodes: t.nodes.asArray.compactMap { index[$0.asInt] })
        a.leg = t.fieldInt("leg"); a.offset = t.fieldNumber("offset"); a.crossed = t.fieldBool("crossed"); a.status = Self.statuses[t.fieldString("status")] ?? .halted
        if t.fieldInt("version") == 2 { a.destination = Self.point(t.destination) }
        return a
    }
    /// 只写行军中会变化的字段（起点、路径、终点与记录相同）。
    func writeProgress(_ a: ArmyTravel, to t: JS) {
        t.leg = JS.int(a.leg); t.offset = JS.num(a.offset); t.crossed = JS.bool(a.crossed)
        t.status = JS.str(Self.statusNames[a.status.rawValue])
    }
    static let statusNames = ["moving", "arrived", "blocked", "halted"]
    /// 记下一条刚写好的记录的解析结果（与 parse(t) 相同），省去下一次解析。
    func remember(_ t: JS, _ a: ArmyTravel) {
        parseLock.lock()
        if parsed.count > 8192 { parsed.removeAll(keepingCapacity: true) }
        parsed[ObjectIdentifier(t)] = (t, a, a.nodes.count, Self.statusNames[a.status.rawValue])
        parseLock.unlock()
    }
    public func write(_ a: ArmyTravel, to t: JS) {
        t.origin = Self.json(a.origin); t.nodes = .array(a.nodes.map { JS(Int(graph.ids[$0])) }); t.leg = JS(a.leg); t.offset = JS(a.offset); t.crossed = JS(a.crossed)
        t.status = JS(Self.statusNames[a.status.rawValue])
        if let d = a.destination { t.destination = Self.json(d) }
    }
    /// v24.0.0/v36.1.0：`forces(r)` 全模式单帧缓存（混入行军记录对象身份，捕获 `reorganize` 等不递增 `revision` 的原位替换）。
    private var forcesCache: (run: WeakBox<JS>, aRev: Double, fRev: Double, tick: Double, nations: Int, armies: Int, fleets: Int, retCount: Int, liveHash: UInt64, value: [MovingForce])?
    public func invalidateForcesCache() { forcesCache = nil }

    /// actualForces47: live armies, then fleets with hulls.
    public func forces(_ r: JS, soa existingSoA: WorldSoA? = nil) -> [MovingForce] {
        let aRev = r.armyPositions.revision.asNumber
        let fRev = r.fleetPositions.revision.asNumber
        let tick = r.clock.tick.asNumber
        let nationCount = existingSoA?.nationCount ?? r.world.nations.length
        let armiesArr = r.world.armies.asArray
        let fleetsArr = r.navy.fleets.isNull ? [] : r.navy.fleets.asArray
        let hullsObj = r.maritime.hulls
        let retObj = r.maritime.retreating
        let armyRecs = r.armyPositions.records
        let fleetRecs = r.fleetPositions.records
        if let c = forcesCache, c.run.ref === r, c.aRev == aRev, c.fRev == fRev, c.tick == tick,
           c.nations == nationCount, c.armies == armiesArr.count, c.fleets == fleetsArr.count {
            var retCount = 0
            var h: UInt64 = 1469598103934665603
            for a in armiesArr where a.fieldNumber("troops") > 0 {
                let st = a.fieldString("status")
                if st == "destroyed" { continue }
                let aid = a.fieldString("id")
                let rec = armyRecs[aid]
                let isRet = st == "retreating"
                if isRet { retCount += 1 }
                h = (h ^ UInt64(bitPattern: Int64(ObjectIdentifier(a).hashValue))) &* 1099511628211
                h = (h ^ UInt64(bitPattern: Int64(ObjectIdentifier(rec).hashValue))) &* 1099511628211
                h = (h ^ UInt64(bitPattern: Int64(a.fieldString("nationId").hashValue))) &* 1099511628211
                if isRet { h ^= 0x9e3779b97f4a7c15 }
            }
            for f in fleetsArr where f.fieldString("status") != "lost" {
                let fid = f.fieldString("id")
                if hullsObj.fieldNumber(fid) <= 0 { continue }
                let rec = fleetRecs[fid]
                let isRet = (retObj[fid].optionalNumber ?? 0) > tick
                if isRet { retCount += 1 }
                h = (h ^ UInt64(bitPattern: Int64(ObjectIdentifier(f).hashValue))) &* 1099511628211
                h = (h ^ UInt64(bitPattern: Int64(ObjectIdentifier(rec).hashValue))) &* 1099511628211
                h = (h ^ UInt64(bitPattern: Int64(f.fieldString("nationId").hashValue))) &* 1099511628211
                if isRet { h ^= 0x517cc1b727220a95 }
            }
            if retCount == c.retCount && h == c.liveHash {
                return c.value
            }
        }
        let nation: [String: Int]
        if let soa = existingSoA {
            nation = soa.nationIndex
        } else {
            let nArr = r.world.nations.asArray
            var m = [String: Int](minimumCapacity: nArr.count)
            for (i, n) in nArr.enumerated() { m[n.fieldString("id")] = i }
            nation = m
        }
        var out = [MovingForce]()
        out.reserveCapacity(armiesArr.count + fleetsArr.count)
        var retCount = 0
        var h: UInt64 = 1469598103934665603
        parseLock.lock()
        for a in armiesArr where a.fieldNumber("troops") > 0 {
            let st = a.fieldString("status")
            if st == "destroyed" { continue }
            let nid = a.fieldString("nationId")
            guard let ni = nation[nid] else { continue }
            let aid = a.fieldString("id")
            let rec = armyRecs[aid]
            let isRet = st == "retreating"
            if isRet { retCount += 1 }
            h = (h ^ UInt64(bitPattern: Int64(ObjectIdentifier(a).hashValue))) &* 1099511628211
            h = (h ^ UInt64(bitPattern: Int64(ObjectIdentifier(rec).hashValue))) &* 1099511628211
            h = (h ^ UInt64(bitPattern: Int64(nid.hashValue))) &* 1099511628211
            if isRet { h ^= 0x9e3779b97f4a7c15 }
            out.append(MovingForce(kind: .army, id: aid, nation: ni, withdrawing: isRet, travel: travelLocked(rec)))
        }
        if !fleetsArr.isEmpty {
            for f in fleetsArr where f.fieldString("status") != "lost" {
                let fid = f.fieldString("id")
                if hullsObj.fieldNumber(fid) <= 0 { continue }
                let nid = f.fieldString("nationId")
                guard let ni = nation[nid] else { continue }
                let rec = fleetRecs[fid]
                let isRet = (retObj[fid].optionalNumber ?? 0) > tick
                if isRet { retCount += 1 }
                h = (h ^ UInt64(bitPattern: Int64(ObjectIdentifier(f).hashValue))) &* 1099511628211
                h = (h ^ UInt64(bitPattern: Int64(ObjectIdentifier(rec).hashValue))) &* 1099511628211
                h = (h ^ UInt64(bitPattern: Int64(nid.hashValue))) &* 1099511628211
                if isRet { h ^= 0x517cc1b727220a95 }
                out.append(MovingForce(kind: .fleet, id: fid, nation: ni, withdrawing: isRet,
                                       travel: travelLocked(rec)))
            }
        }
        parseLock.unlock()
        forcesCache = (WeakBox(r), aRev, fRev, tick, nationCount, armiesArr.count, fleetsArr.count, retCount, h, out)
        return out
    }
    public func contacts(_ r: JS) -> [ForceContact] {
        r.forceContacts.pairs.asArray.map { c in
            ForceContact(a: c.a.asString, b: c.b.asString, cellA: c.cellA.asInt, cellB: c.cellB.asInt, pointA: Self.point(c.pointA), pointB: Self.point(c.pointB), area: c.area.asString)
        }
    }
    public static func json(_ c: ForceContact) -> JS {
        let o = JS.object(); o.a = JS(c.a); o.b = JS(c.b); o.cellA = JS(c.cellA); o.cellB = JS(c.cellB); o.pointA = json(c.pointA); o.pointB = json(c.pointB); o.area = JS(c.area); return o
    }
    /// The engagement distance of app worlds, in engine units: eighteen display units, so columns meet
    /// in the field and at the border, not only at the city they march on.
    public static func engageReach(_ r: JS) -> Double { 18 * max(0.0001, r.scale.optionalNumber ?? 1) }
    /// The motion rules of the run: war between nations, water province of a sea face, province ids.
    public func rules(_ r: JS, soa existingSoA: WorldSoA? = nil, canEnter: @escaping (MovingForce, Int) -> Bool = { _, _ in false }, speed: @escaping (MovingForce, Int) -> Double = { _, _ in 0 }) -> ContactMotion.Rules {
        let enemyFn: (Int, Int) -> Bool
        if let soa = existingSoA {
            enemyFn = { a, b in soa.isAtWar(a, b) }
        } else {
            let nations = r.world.nations.asArray
            let nCount = nations.count
            var nationAt = [String: Int](minimumCapacity: nCount)
            for (i, n) in nations.enumerated() {
                let id = n.id.asString
                if nationAt[id] == nil { nationAt[id] = i }
            }
            // v14.0.0：扁平 N×N Bool 交战矩阵 + 扁平海域表数组，消灭 contacts 内层 Set/Dictionary 哈希开销！
            var warMatrix = [Bool](repeating: false, count: nCount * nCount)
            for p in r.world.statecraft.relations.asArray where p.status.asString == "war" {
                if let a = nationAt[p.a.asString], let b = nationAt[p.b.asString], a != b {
                    warMatrix[a * nCount + b] = true
                    warMatrix[b * nCount + a] = true
                }
            }
            enemyFn = { a, b in a >= 0 && b >= 0 && a < nCount && b < nCount && warMatrix[a * nCount + b] }
        }
        // The water region of each sea face and the province ids are fixed for a world.
        if staticRegions == nil || staticProvinceIds.count != r.world.provinces.length {
            var regions = [Int: Int]()
            var maxFace = -1
            for w in r.diplomaticGeography.water.asArray {
                let wid = w.id.asInt
                for face in w.faces.asArray {
                    let fi = face.asInt
                    regions[fi] = wid
                    if fi > maxFace { maxFace = fi }
                }
            }
            var regArr = [Int](repeating: Int.min, count: max(0, maxFace + 1))
            for (fi, wid) in regions where fi >= 0 && fi < regArr.count { regArr[fi] = wid }
            staticRegions = regions
            staticRegionArray = regArr
            staticProvinceIds = r.world.provinces.asArray.map(\.id.asString)
        }
        let regions = staticRegions ?? [:], regArr = staticRegionArray, provinceIds = staticProvinceIds
        var rules = ContactMotion.Rules(
            enemy: enemyFn,
            canEnter: canEnter,
            speed: speed,
            seaRegion: { f in (f >= 0 && f < regArr.count && regArr[f] != Int.min) ? regArr[f] : (regions[f] ?? -1) },
            provinceID: { ($0 >= 0 && $0 < provinceIds.count) ? provinceIds[$0] : "" }
        )
        rules.physicalContact = r.regimes.enabled.isTruthy
        rules.reach = Self.engageReach(r)
        return rules
    }
    /// reconcileForceContactsOwned47 + the status update of reconcileDiplomaticForces47.
    public func reconcileContacts(_ r: JS) {
        let result = ContactMotion(graph: graph).contacts(forces(r), contacts(r), rules(r))
        r.forceContacts.pairs = .array(result.contacts.map(Self.json))
        for a in r.world.armies.asArray where a.troops.asNumber > 0 && a.status.asString != "destroyed" && a.status.asString != "retreating" {
            a.status = JS.str(result.held.contains("[\"army\",\"\(a.id.asString)\"]") ? "fighting" : "idle")
        }
    }
}
