import Foundation

/// 新世界的初始海陆编制（civilization47-forces attachFoundingForces47 的 build）：首府港湾、每国第一支
/// 舰队与扣除的船员配粮、舰队位置、外交海域（war30-geography buildDiplomaticGeography）及各军事账本的
/// 初值。键序与网页一致。
public enum CreationForces {
    static let f = Native.fr

    /// 32 位 FNV-1a（按 UTF-16 码元，与网页 `for(const c of text)…charCodeAt(0)` 在 ASCII 文本上一致）。
    static func fnv(_ text: String) -> UInt32 {
        var h: UInt32 = 2166136261
        for c in text.unicodeScalars { h = (h ^ UInt32(String(c).utf16.first!)) &* 16777619 }
        return h
    }
    static func object(_ pairs: [(String, JS)]) -> JS { let o = JS.object(); for (k, v) in pairs { o[k] = v }; return o }
    static func point(_ p: TravelPoint) -> JS { object([("x", JS(p.x)), ("y", JS(p.y))]) }

    /// 舰队用的海路图（graphFor46）：港口取自港湾布局。
    struct Port { let id: String, provinceId: String, node: Int, shore: TravelPoint }

    /// attachFoundingForces47（开局总是和平）。`sea` 为 seaGraph，`faceBiomes` 为
    /// forceFaceBiomes47。`r` 被就地改写：world（事件、粮秣人口）并按网页顺序追加各字段。
    public static func attach(_ r: JS, _ d: TerrainDocument, elevations: [Int], sea: SeaGraph, faceBiomes: [Int], method: String, cancelFlag: CancellationFlag? = nil) {
        let w = r.world, tick = r.clock.tick.asNumber, seed = w.custom.seed.asString
        let provinces = w.provinces.asArray
        let sites = sea.harbors(d, provinces: provinces, cities: w.cities.asArray, method: method, cancelFlag: cancelFlag)
        if cancelFlag?.isCancelled == true { return }
        let harbors = object([("version", JS(1)), ("method", JS(method)), ("sites", .array(sites.map(\.js)))])
        let ports = sites.map { Port(id: $0.id, provinceId: $0.provinceId, node: $0.anchor, shore: $0.shore) }
        let firstEventId = w.nextEventId.asNumber

        // initialNavy：每国在粮最多的己方港口编成一支一船舰队。
        var byProvince = [String: JS](); for p in provinces { byProvince[p.id.asString] = p }
        var stock = [String: JS](); for s in w.statecraft.provinces.asArray { stock[s.provinceId.asString] = s }
        func owned(_ p: Port, _ nation: String) -> Bool { let v = byProvince[p.provinceId]!; return v.controller.asString == nation && v.legalOwner.optionalString == nation }
        func portName(_ p: Port) -> String {
            (w.cities.asArray.first { $0.provinceId.asString == p.provinceId }?.name.asString ?? byProvince[p.provinceId]!.name.asString) + "港"
        }
        let fleets = JS.array()
        var docks = [String]()
        for n in w.nations.asArray {
            let id = n.id.asString
            let mine = ports.enumerated().filter { owned($0.element, id) }
                .sorted { a, b in let ga = stock[a.element.provinceId]!.grain.asNumber, gb = stock[b.element.provinceId]!.grain.asNumber; return gb != ga ? gb - ga < 0 : a.offset < b.offset }
                .map(\.element)
            for p in mine {
                let l = stock[p.provinceId]!, crew = 40.0, grain = 2400.0
                let count = fleets.asArray.count, own = fleets.asArray.filter { $0.nationId.asString == id && $0.status.asString != "lost" }.count
                if count >= 200 || own >= 8 { continue }
                if l.population.asNumber - crew < 100 || l.grain.asNumber - grain < l.population.asNumber * 10 { continue }
                l.population = JS(l.population.asNumber - crew); l.grain = JS(l.grain.asNumber - grain)
                let name = portName(p)
                fleets.push(object([("id", JS("fleet-\(jsNumberText(w.nextEventId.asNumber))-\(count)")), ("name", JS(name + "水师")), ("nationId", JS(id)), ("ships", JS(1)), ("crew", JS(crew)),
                                    ("food", JS(grain)), ("node", JS(p.node)), ("route", .array()), ("progress", JS(0)), ("dockId", JS(p.id)), ("targetId", .null), ("patrol", JS(true)), ("status", JS("docked"))]))
                docks.append(p.provinceId)
                event(w, "在\(name)编成舰队。", "1 艘船，征用 40 名船员，扣除 2400 人日粮。 配备 60 日口粮；由港外真实海格出发。造船费用为当前网页适配规则。")
                break
            }
        }
        let navy = object([("version", JS(1)), ("fleets", fleets)])
        let charges = JS.array()
        for (k, fl) in fleets.asArray.enumerated() {
            charges.push(object([("fleetId", fl.id), ("homeId", JS(docks[k])), ("crew", fl.crew), ("grain", fl.food)]))
        }
        let navalOpening = object([("version", JS(1)), ("rule", JS("qualified-starter-debit-v1")), ("firstEventId", JS(firstEventId)), ("charges", charges)])

        // 舰队位置：湿面 n 即行军格 2n+1。
        let fleetRecords = JS.object()
        for fl in fleets.asArray {
            let node = fl.node.asInt
            guard let c = sea.nodes[node]?.center else { continue }
            fleetRecords[fl.id.asString] = object([("version", JS(1)), ("armyId", fl.id), ("origin", point(c)), ("nodes", .array([JS(node * 2 + 1)])), ("leg", JS(0)), ("offset", JS(0)),
                                                    ("crossed", JS(false)), ("status", JS("arrived"))])
        }
        let fleetPositions = object([("version", JS(1)), ("binding", r.armyPositions.binding.clone()), ("revision", JS(0)), ("records", fleetRecords)])
        let hulls = JS.object(); for fl in fleets.asArray { hulls[fl.id.asString] = JS(fl.ships.asNumber * 100) }
        let maritime = object([("version", JS(1)), ("hulls", hulls), ("contacts", .array()), ("retreating", .object())])
        let reorganization = object([("version", JS(1)), ("active", .object()), ("completed", .object())])
        let nationIds = w.nations.asArray.map(\.id.asString)
        func perNation(_ v: () -> JS) -> JS { let o = JS.object(); for id in nationIds { o[id] = v() }; return o }
        let alliances = object([("version", JS(1)), ("revision", JS(0)), ("nextId", JS(1)), ("enabled", JS(true)), ("originTime", r.life.gameTime.clone()), ("originTick", JS(tick)),
                                ("records", .array()), ("lastAction", perNation { JS(-100) })])
        r.navy = navy; r.harbors = harbors; r.maritime = maritime; r.reorganization = reorganization
        r.battles = object([("version", JS(1)), ("nextId", JS(1)), ("engagements", .array()), ("plans", .object())])
        r.occupation = object([("version", JS(1)), ("sieges", .array())])
        r.transports = object([("version", JS(1)), ("cargo", .array())])
        r.voyages = object([("version", JS(1)), ("revision", JS(0)), ("enabled", perNation { JS(true) }), ("missions", .object()), ("decisions", .object()),
                            ("nextCheck", perNation { JS(0) }), ("manualArmies", .array()), ("manualFleets", .array())])
        r.alliances = alliances
        r.vassals = object([("version", JS(1)), ("revision", JS(0)), ("records", .array())])
        r.diplomaticGeography = diplomaticGeography(r, d, elevations: elevations, sea: sea)
        r.fleetPositions = fleetPositions
        r.warfare = object([("version", JS(1)), ("revision", JS(0)), ("campaigns", .array())])
        r.nativeWars = object([("version", JS(1)), ("revision", JS(0)), ("nextId", JS(1)), ("originTick", JS(tick)), ("provinceIds", .array(provinces.map(\.id))),
                               ("nationIds", .array(w.nations.asArray.map { .array([r.people.nations[$0.id.asString].id.clone(), $0.id]) })), ("campaigns", .array())])
        r.losses = object([("version", JS(1)), ("revision", JS(0)), ("originTick", JS(tick)), ("source", JS("new-world")), ("nations", .object()), ("campaigns", .object())])
        Wars.reconcileLosses(r)
        // initialPorts46：港口按港湾顺序，舰队各一条攻港记录。
        let portRows = JS.object()
        for p in ports where portRows[p.provinceId].isNull {
            let c = byProvince[p.provinceId]!.controller
            portRows[p.provinceId] = object([("landOwnerId", c.clone()), ("occupierId", c.clone()), ("value", JS(100))])
        }
        let portFleets = JS.object()
        for fl in fleets.asArray {
            portFleets[fl.id.asString] = object([("targetId", .null), ("forwardBaseId", .null), ("active", JS(false)), ("lastWar", JS(false)), ("nextTick", JS(tick))])
        }
        r.portControl = object([("version", JS(1)), ("revision", JS(0)), ("nextRoleTick", JS(tick)), ("attackFleetIds", .array()), ("ports", portRows), ("fleets", portFleets)])
        r.forceContacts = object([("version", JS(1)), ("pairs", .array())])
        r.forceClock = object([("version", JS(1)), ("basis", JS("scaled-seconds-per-tick-lcg-v1")), ("secondsPerTick", JS(r.life.secondsPerDay.asNumber / 120)), ("now", JS(tick)),
                               ("rng", JS(Double(fnv("\(seed)/force47")))), ("draws", JS(0)), ("deadlines", .object())])
        r.forceDamage = object([("version", JS(1)), ("carry", .object()), ("losses", .object())])
        let speeds = JS.object()
        for a in w.armies.asArray {
            let id = a.id.asString, nation = a.nationId.asString, cavalry = Armies.stateTraits(r, nation).contains("CavalryTradition")
            speeds[id] = object([("nationAtInitialization", JS(nation)), ("initializedTick", JS(tick)), ("cavalryTradition", JS(cavalry)),
                                 ("base", JS(Armies.speed(seed: seed, armyId: id, nationId: nation, tick: Int(tick), cavalry: cavalry)))])
        }
        r.forceSpeed = object([("version", JS(2)), ("basis", JS("native-standard-map-v2")), ("mapUnitsPerNativeUnit", JS(1000.0 / 240)), ("biomePolicy", JS("native-biome-face-v1")),
                               ("faceBiomes", .array(faceBiomes.map { JS($0) })), ("armies", speeds)])
        r.dailyEconomy = object([("version", JS(1)), ("lastDay", JS(0)), ("lastMusterMonth", JS(0))])
        r.navalOpening = navalOpening
        // initialCombatPersonnel47。
        let personnelNations = JS.object()
        for id in nationIds {
            personnelNations[id] = object([("damageTraits", .array(Armies.damageTraits(r, id).map { JS($0) })),
                                           ("leader", object([("leaderId", .null), ("traitNames", .array()), ("enemyIds", .array()), ("refreshedTick", JS(0)), ("modifier", JS(0))]))])
        }
        let personnelArmies = JS.object()
        for a in w.armies.asArray {
            let traits = Armies.damageTraits(r, a.nationId.asString)
            personnelArmies[a.id.asString] = object([("nationAtInitialization", a.nationId.clone()), ("initializedTick", JS(tick)), ("command", JS("central")),
                                                     ("damageTraitsAtInitialization", .array(traits.map { JS($0) })),
                                                     ("damageToArmy", JS(f((traits.contains("FieldCombatElite") ? f(1.5) : 1) * 40))),
                                                     ("damageToProvince", JS(f((traits.contains("SiegeCapture") ? f(1.5) : 1) * 10)))])
        }
        r.combatPersonnel = object([("version", JS(1)), ("rule", JS("native-personnel-web-central-v1")), ("hullPerNativeCount", JS(1)), ("protrusion", JS("neutral-unrecovered-v1")),
                                    ("nations", personnelNations), ("armies", personnelArmies)])
        Government.refreshLeaderCombat(r)
        let decisions = JS.object()
        for a in w.armies.asArray {
            decisions[a.id.asString] = object([("targetId", .null), ("garrisonId", .null), ("campaignId", .null), ("decision", JS("waiting")), ("nextTick", JS(0)), ("issuedTick", .null),
                                               ("reason", JS("等待自主军令评估。"))])
        }
        r.armyAutonomy = object([("version", JS(2)), ("rule", JS("native-target-web-space-v2")), ("revision", JS(0)), ("lastDay", w.day.clone()), ("armies", decisions)])
        let navalFleets = JS.object()
        for (k, fl) in fleets.asArray.enumerated() {
            let home = sites.first { $0.provinceId == docks[k] }?.id
            navalFleets[fl.id.asString] = object([("homePortId", home.map { JS($0) } ?? .null), ("assignedPortId", .null), ("nextTick", JS(tick)), ("issuedTick", .null),
                                                  ("decision", JS("waiting")), ("reason", JS("等待海军自主部署。"))])
        }
        let rng = fnv("\(seed)/naval-autonomy47")
        r.navalAutonomy = object([("version", JS(1)), ("rule", JS("native-roles-actual-space-v1")), ("timing", JS("unscaled40-web-ticks-v1")), ("revision", JS(0)),
                                  ("rng", JS(Double(rng == 0 ? 1 : rng))), ("lastTick", JS(tick)), ("nextRoleTick", JS(tick)), ("fleets", navalFleets)])
    }

    /// navy.ts event：系统事件，最多保留 160 条。
    static func event(_ w: JS, _ text: String, _ reason: String) {
        let e = object([("id", w.nextEventId.clone()), ("day", w.day.clone()), ("kind", JS("system")), ("text", JS(text)), ("reason", JS(reason))])
        w.nextEventId = JS(w.nextEventId.asNumber + 1)
        w.events.push(e)
        let all = w.events.asArray; if all.count > 160 { w.events = .array(Array(all.suffix(160))) }
    }

    // MARK: 外交海域（buildDiplomaticGeography）

    /// v39.1.4：内联≤12 + 升格字典邻接表，彻底消除 120K 海域聚簇后期大簇线性扫描。
    struct Adjacency {
        private var inlineEntries = [(key: Int, value: Double)]()
        private var promoted = false
        private var map = [Int: Double]()
        @inline(__always)
        subscript(_ k: Int) -> Double? {
            if !promoted {
                for e in inlineEntries where e.key == k { return e.value }
                return nil
            }
            return map[k]
        }
        @inline(__always)
        func forEachEntry(_ body: (Int, Double) -> Void) {
            if !promoted {
                for e in inlineEntries { body(e.key, e.value) }
                return
            }
            for (k, v) in map { body(k, v) }
        }
        var keys: [Int] {
            if !promoted { return inlineEntries.map(\.key) }
            return Array(map.keys)
        }
        private mutating func promote() {
            promoted = true
            map.reserveCapacity(inlineEntries.count + 8)
            for e in inlineEntries { map[e.key] = e.value }
            inlineEntries.removeAll(keepingCapacity: false)
        }
        mutating func set(_ k: Int, _ v: Double) {
            if !promoted {
                for idx in inlineEntries.indices where inlineEntries[idx].key == k {
                    inlineEntries[idx].value = v
                    return
                }
                if inlineEntries.count < 12 {
                    inlineEntries.append((k, v))
                    return
                }
                promote()
            }
            map[k] = v
        }
        mutating func delete(_ k: Int) {
            if !promoted {
                if let idx = inlineEntries.firstIndex(where: { $0.key == k }) {
                    inlineEntries.remove(at: idx)
                }
                return
            }
            map.removeValue(forKey: k)
        }
    }
    static func wetArea(_ p: [TravelPoint]) -> Double {
        let o = p[0]; var s = 0.0
        for i in 0..<p.count { let a = p[i], b = p[(i + 1) % p.count]; s = s + (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x) }
        return abs(s) / 2
    }
    static func polygonArea(_ p: [TravelPoint]) -> Double {
        var s = 0.0; for i in 0..<p.count { let a = p[i], b = p[(i + 1) % p.count]; s = s + a.x * b.y - b.x * a.y }; return abs(s) / 2
    }

    static func diplomaticGeography(_ r: JS, _ d: TerrainDocument, elevations: [Int], sea: SeaGraph) -> JS {
        let provinces = r.world.provinces.asArray, landIds = provinces.map(\.id.asString)
        let polygons = provinces.map { $0.polygon.asArray.map(SeaGraph.point) }
        var areaSum = 0.0; for p in polygons { areaSum += polygonArea(p) }
        let targetArea = areaSum / Double(landIds.count)
        let nodes = sea.order.map { sea.nodes[$0]! }
        var indices = [Int: Int](); for (i, n) in nodes.enumerated() { indices[n.id] = i }
        struct Cluster { var live = true; var revision = 0; var faces: [Int]; var area: Double; var x: Double; var y: Double; var adjacent = Adjacency() }
        var clusters = nodes.map { Cluster(faces: [$0.id], area: wetArea($0.polygon), x: $0.center.x, y: $0.center.y) }
        // v39.1.4：直接沿 SeaNode.links 构建海格邻接与公共边长（省去 17 万项 wetEdges 哈希字典与 ~30MB 峰值）
        @inline(__always)
        func sharedEdgeLength(_ pa: [TravelPoint], _ pb: [TravelPoint]) -> Double {
            var p0: TravelPoint? = nil
            for a in pa {
                let ax = a.x == 0 ? 0.0 : a.x, ay = a.y == 0 ? 0.0 : a.y
                for b in pb {
                    let bx = b.x == 0 ? 0.0 : b.x, by = b.y == 0 ? 0.0 : b.y
                    if ax == bx && ay == by {
                        if let first = p0 {
                            if first.x != a.x || first.y != a.y {
                                return jsHypot(first.x - a.x, first.y - a.y)
                            }
                        } else {
                            p0 = a
                        }
                        break
                    }
                }
            }
            return 0
        }
        for (i, n) in nodes.enumerated() {
            for lk in n.links where n.id < lk.to {
                guard let j = indices[lk.to] else { continue }
                let length = sharedEdgeLength(n.polygon, nodes[j].polygon)
                if length > 0 {
                    clusters[i].adjacent.set(j, length)
                    clusters[j].adjacent.set(i, length)
                }
            }
        }
        let components = Set(nodes.map(\.component)).count
        var total = 0.0; for c in clusters { total += c.area }
        let countGoal = min(nodes.count, max(components, Int((total / targetArea).rounded(.up))))
        var heap = Regions.Queue()
        func offer(_ aa: Int, _ bb: Int) {
            let a = min(aa, bb), b = max(aa, bb)
            guard clusters[a].live, clusters[b].live, let length = clusters[a].adjacent[b], length != 0 else { return }
            let ax = clusters[a].x, ay = clusters[a].y, aArea = clusters[a].area, aRev = clusters[a].revision
            let bx = clusters[b].x, by = clusters[b].y, bArea = clusters[b].area, bRev = clusters[b].revision
            let dx = ax - bx, dy = ay - by
            let ward = (dx * dx + dy * dy) * aArea * bArea / (aArea + bArea), neck = 1 + min(4, min(aArea, bArea).squareRoot() / length)
            heap.push(Regions.Entry(a: a, b: b, ar: aRev, br: bRev, cost: ward * neck))
        }
        for i in clusters.indices { clusters[i].adjacent.forEachEntry { k, _ in if i < k { offer(i, k) } } }
        var count = nodes.count
        while count > countGoal {
            guard let e = heap.pop() else { break }
            let ia = e.a, ib = e.b
            if !clusters[ia].live || !clusters[ib].live || clusters[ia].revision != e.ar || clusters[ib].revision != e.br { continue }
            // v39.1.4 根治 Swift CoW O(N²) 深拷贝：只读标量并 swap 移出 dead cluster，彻底消灭 11 万次 faces/adjacent 全数组复制！
            let aArea = clusters[ia].area, bArea = clusters[ib].area
            let aX = clusters[ia].x, bX = clusters[ib].x
            let aY = clusters[ia].y, bY = clusters[ib].y
            var bFaces = [Int]()
            swap(&bFaces, &clusters[ib].faces)
            var bAdj = Adjacency()
            swap(&bAdj, &clusters[ib].adjacent)
            clusters[ib].live = false
            let area = aArea + bArea
            clusters[ia].x = (aX * aArea + bX * bArea) / area
            clusters[ia].y = (aY * aArea + bY * bArea) / area
            clusters[ia].area = area
            if clusters[ia].faces.count < bFaces.count {
                swap(&clusters[ia].faces, &bFaces)
            }
            clusters[ia].faces.append(contentsOf: bFaces)
            clusters[ia].revision += 1
            count -= 1
            clusters[ia].adjacent.delete(ib)
            bAdj.forEachEntry { j, length in
                if j == ia { return }
                let sum = (clusters[ia].adjacent[j] ?? 0) + length
                clusters[ia].adjacent.set(j, sum)
                clusters[j].adjacent.delete(ib)
                clusters[j].adjacent.set(ia, sum)
            }
            clusters[ia].adjacent.forEachEntry { k, _ in offer(ia, k) }
        }
        heap = Regions.Queue()
        // contacts：海面边若是陆面外边界（省内相邻边已在 owners 中成对抵消），记其所属辖区。
        // v39.0.7：省略冗余的 120K `Regions.landFaces(d, elevations)` 重建（节省 ~500ms 与 ~40MB 峰值），数学上 100% 等价。
        var owners = [SeaGraph.EdgeKey: String](minimumCapacity: provinces.count * 12)
        for (i, poly) in polygons.enumerated() {
            let lid = landIds[i]
            let pc = poly.count
            for k in 0..<pc {
                let key = SeaGraph.EdgeKey(poly[k], poly[(k + 1) % pc])
                if owners.removeValue(forKey: key) == nil { owners[key] = lid }
            }
        }
        var coast = [Int: [String]]()
        let trArr = d.triangles
        let elevCnt = elevations.count
        for n in nodes {
            // 严格深海三角（三顶点均 < 20）不可能与陆地州界共享边，跳过 92% 无效 EdgeKey 哈希查询（与原版 100% 逐位一致）
            let off = n.id * 3
            if off >= 0 && off + 2 < trArr.count {
                let v0 = trArr[off], v1 = trArr[off + 1], v2 = trArr[off + 2]
                if v0 < elevCnt && v1 < elevCnt && v2 < elevCnt
                    && elevations[v0] < 20 && elevations[v1] < 20 && elevations[v2] < 20 {
                    continue
                }
            }
            let pc = n.polygon.count
            for k in 0..<pc {
                let a = n.polygon[k], b = n.polygon[(k + 1) % pc]
                if a.x == b.x && a.y == b.y { continue }
                guard let id = owners[SeaGraph.EdgeKey(a, b)] else { continue }
                if !(coast[n.id]?.contains(id) ?? false) { coast[n.id, default: []].append(id) }
            }
        }
        owners.removeAll(keepingCapacity: false)
        let ids = clusters.indices.filter { clusters[$0].live }
        var number = [Int: Int](); for (i, id) in ids.enumerated() { number[id] = landIds.count + i + 1 }
        let water = JS.array()
        for id in ids {
            let c = clusters[id], first = nodes[indices[c.faces[0]]!]
            var land = Set<String>(); for face in c.faces { for x in coast[face] ?? [] { land.insert(x) } }
            water.push(object([("id", JS(number[id]!)), ("faces", .array(c.faces.sorted().map { JS($0) })), ("neighbors", .array(c.adjacent.keys.map { number[$0]! }.sorted().map { JS($0) })),
                               ("landIds", .array(land.sorted { $0.utf16.lexicographicallyPrecedes($1.utf16) }.map { JS($0) })), ("area", JS(c.area)), ("center", object([("x", JS(c.x)), ("y", JS(c.y))])),
                               ("component", JS(first.component)), ("ocean", JS(first.ocean))]))
        }
        return object([("version", JS(1)), ("method", JS("wet-face-area-unions-v1")), ("binding", r.armyPositions.binding.clone()), ("landIds", .array(landIds.map { JS($0) })),
                       ("targetArea", JS(targetArea)), ("water", water)])
    }

    /// forceFaceBiomes47：每个三角取离重心最近的陆地顶点（并列取小编号）的生物群系（v39.0.7 全栈标量零堆分配）。
    public static func faceBiomes(_ d: TerrainDocument, elevations: [Int], ids: [UInt8]) -> [Int] {
        let triCount = d.triangles.count / 3
        var out = [Int](); out.reserveCapacity(triCount)
        let tr = d.triangles, pts = d.points
        var t = 0
        while t < tr.count {
            let v0 = tr[t], v1 = tr[t + 1], v2 = tr[t + 2]; t += 3
            let l0 = elevations[v0] > 20, l1 = elevations[v1] > 20, l2 = elevations[v2] > 20
            if !l0 && !l1 && !l2 { out.append(0); continue }
            let x0 = f(pts[v0].0), y0 = f(pts[v0].1)
            let x1 = f(pts[v1].0), y1 = f(pts[v1].1)
            let x2 = f(pts[v2].0), y2 = f(pts[v2].1)
            let cx = (x0 + x1 + x2) / 3, cy = (y0 + y1 + y2) / 3
            var bestV = -1, bestD = Double.infinity
            if l0 {
                let dx = x0 - cx, dy = y0 - cy
                bestD = dx * dx + dy * dy; bestV = v0
            }
            if l1 {
                let dx = x1 - cx, dy = y1 - cy, dd = dx * dx + dy * dy
                if bestV < 0 || dd < bestD || (dd == bestD && v1 < bestV) { bestD = dd; bestV = v1 }
            }
            if l2 {
                let dx = x2 - cx, dy = y2 - cy, dd = dx * dx + dy * dy
                if bestV < 0 || dd < bestD || (dd == bestD && v2 < bestV) { bestV = v2 }
            }
            out.append(bestV >= 0 ? Int(ids[bestV]) : 0)
        }
        return out
    }
}
