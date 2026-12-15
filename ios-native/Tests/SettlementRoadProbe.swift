import Foundation
import LieguojiCore

/// Standalone client. Build with the Core library and Render/{SettlementLayout,
/// SettlementMarch,SettlementGrade,RiverBankIndex,RiverCrossings,SettlementRoads}.
/// Pass the Resources folder and, optionally, the Sui/Tang capital save directory
/// used by SettlementMarchProbe and a china_1931 save. No test adds nodes
/// or moves a live army.
@main enum SettlementRoadProbe {
    typealias P = SIMD2<Float>
    static func checkWater() {
        let river = RiverCrossings([-1,-1,1,-1,-1,1, 1,-1,1,1,-1,1])
        let lake = RiverCrossings([-1,-1,1,-1,-1,1, -1,-1,1,-1,-1,1])
        let a = P(-3,0), b = P(3,0)
        let merged = SettlementRoads.spans(points:[a,.zero,b],water:river)!
        precondition(merged.count == 1 && abs(merged[0].first-2) < 0.0001 && abs(merged[0].last-4) < 0.0001)
        precondition(SettlementRoads.spans(points:[a,.zero],water:river) == nil)
        precondition(SettlementRoads.spans(points:[.zero,b],water:river) == nil)
        precondition(SettlementRoads.spans(points:[a,b],water:lake) == nil)
        let raised = P(0,1.12)
        precondition(river.spans(from:a+raised,to:b+raised).isEmpty)
        precondition(river.roadway(from:a+raised,to:b+raised,halfWidth:0.16)?.count == 1)
        precondition(river.roadway(from:a+raised,to:b+raised,halfWidth:0.08) == [])
        precondition(river.roadway(from:a,to:b,halfWidth:0) == nil)
        print("PASS bend, shoulders, lake, broken and wet abutments")
    }

    static func capitals(_ map: WorldMap) -> [Int:Bool] {
        var result = [Int:Bool]()
        for n in map.meta.nations { result[n.capital] = n.culture == "chinese" }
        return result
    }

    /// Run on a worker. The bundled base map has no travel graph, so exercise
    /// its real dry plots with test-only approaches. Saves use their own links.
    static func checkPreparedRoutes(_ map: WorldMap, modern: Bool) {
        let picker = CellPicker(map: map)
        let layout = SettlementLayout(map, picker: picker)
        let caps = capitals(map)
        let camera = MapCamera(centerX: 0, centerY: 0, scale: 34).oriented(heading: 0.3, pitch: 0.61)
        var sites = [SettlementLayout.Instance]()
        var links = map.cityRoads
        for (i, city) in map.meta.cities.enumerated() {
            var lens = camera
            lens.centerX = Double(city.x)
            lens.centerY = Double(city.y)
            let visible = layout.visible(camera: lens, viewport: (428,926), modern: modern, capitals: caps, previous: [])
            guard let site = visible.first(where: { $0.city == i }) else { continue }
            sites.append(site)
            if map.cityRoads.isEmpty {
                let start = site.anchor - P(0,8)
                links.append(CityRoad(city: i, province: city.province, fromID: Int32(2*i), toID: Int32(2*i+1),
                                      start: start, crossing: (start + site.anchor)*0.5, end: site.anchor))
            }
            if sites.count == 32 { break }
        }
        let roads = layout.roads ?? SettlementRoads(map: map, picker: picker, roads: links)
        let original = SettlementRoutes(sites, roads: roads)
        let vertices = original.mesh(for: sites)
        precondition(!vertices.isEmpty && vertices.allSatisfy(\.isFinite))
        var polls = 0
        let snapshot = SettlementRoutes.prepare(sites, roads: roads) { polls += 1; return false }!
        precondition(snapshot.mesh == vertices && snapshot.routes.mesh(for: sites) == vertices)
        let shifted = Array(sites.dropFirst().reversed())
        let reuse = SettlementRoutes.prepare(shifted, roads: roads, previous: snapshot.routes) { false }!
        precondition(reuse.mesh == SettlementRoutes(shifted, roads: roads).mesh(for: shifted))
        let restored = SettlementRoutes.prepare(sites, roads: roads, previous: reuse.routes) { false }!
        precondition(restored.mesh == vertices && restored.routes.mesh(for: sites) == vertices)
        var positions = 0
        for site in sites {
            for road in roads.links[site.city] ?? [] {
                for gate in [CityGate.north, .east, .south, .west] {
                    let p = (road.crossing + road.end)*0.5
                    let before = original.position(city: site.city, gate: gate, confirmed: p, display: p, camera: camera)
                    let after = restored.routes.position(city: site.city, gate: gate, confirmed: p, display: p, camera: camera)
                    precondition(before == after)
                    if before != nil { positions += 1 }
                }
            }
        }
        precondition(positions > 0 && polls > sites.count)
        for limit in [1, polls / 2, polls] {
            var seen = 0
            let cancelled = SettlementRoutes.prepare(sites, roads: roads) { seen += 1; return seen >= limit }
            precondition(cancelled == nil && seen == limit)
        }
        precondition(SettlementRoutes.prepare([], roads: roads, previous: original) { false }?.mesh == [])
        precondition(SettlementRoutes.prepare([], roads: roads, previous: original) { true } == nil)
        precondition(snapshot.routes.mesh(for: sites) == vertices)
        print("PASS prepared routes", sites.count, "sites", vertices.count / 7, "vertices",
              positions, "positions, cancellation before/during/after, empty view and reuse")
    }

    static func checkEmblems(_ map: WorldMap, layout: SettlementLayout, picker: CellPicker) {
        let viewport = (width:428.0,height:926.0)
        var hits = 0, corrected = 0, moved = 0
        for (i,c) in map.meta.cities.enumerated() where !c.name.isEmpty {
            let anchor = P(c.x,c.y), center = layout.lakeCenters[anchor] ?? anchor
            guard let cell = picker.cell(atX:center.x,y:center.y), map.meta.provinces.indices.contains(c.province) else { continue }
            let lens = MapCamera(centerX:Double(center.x)-0.75,centerY:Double(center.y)+0.5,scale:4)
                .oriented(heading:Double(i%8)*Double.pi/4,pitch:0)
            let point = lens.toScreen(x:Double(center.x),y:Double(center.y),viewport:viewport)
            let xy = P(Float(point.x),Float(point.y))
            var layer = SettlementLayout.Emblems()
            layer.begin(lens,width:428,height:926)
            layer.add(c.province,at:xy,radius:2.5)
            precondition(layer.matches(lens,viewport:viewport) && !layer.matches(lens,viewport:(926,428)))
            let atTouch = SettlementLayout.Inspection(camera:lens,sites:[],emblems:layer)
            layer.clear()
            precondition(!layer.matches(lens,viewport:viewport))
            precondition(atTouch.cityProvince(at:center,map:map) == c.province)
            precondition(atTouch.pressProvince(at:center,map:map,picker:picker) == c.province)
            let near = lens.toWorld(x:point.x+2.4,y:point.y,viewport:viewport)
            let outside = lens.toWorld(x:point.x+2.6,y:point.y,viewport:viewport)
            if near.x >= 0, near.y >= 0, near.x < Double(map.width), near.y < Double(map.height) {
                precondition(atTouch.cityProvince(at:P(Float(near.x),Float(near.y)),map:map) == c.province)
            }
            precondition(atTouch.cityProvince(at:P(Float(outside.x),Float(outside.y)),map:map) == nil)
            var shifted = lens
            shifted.centerX += 1
            precondition(!atTouch.emblems.matches(shifted,viewport:viewport))
            precondition(layer.province(at:center,camera:lens,map:map) == nil)
            if Int(map.province[cell]) != c.province { corrected += 1 }
            if center != anchor { moved += 1 }
            hits += 1
        }
        precondition(hits > 0)
        print("Flat emblem tap and hold",hits,"offset from anchor",moved,"different underlying province",corrected)
    }

    static func checkApproaches(_ map: WorldMap, modern: Bool) {
        let picker = CellPicker(map:map)
        let layout = SettlementLayout(map,picker:picker), roads = layout.roads!, stations = capitals(map)
        checkEmblems(map,layout:layout,picker:picker)
        var earth = 0, stone = 0, gravel = 0, hongKong = 0
        var eased = 0, bridges = 0, shores = 0
        var inlandTurns = 0, harbourTurns = 0
        var narrow = 0, tails = 0, restored = [String]()
        var inspected = 0, foreign = 0, drySeats = 0, piers = 0
        var mouths = 0, turnarounds = 0, junctions = 0
        var extended = 0, tapered = 0
        var oldBridges = 0, bridgeExtensions = 0, palaceExtensions = 0
        var sample = [String:Int]()
        var landings = [String](), compact = [String](), remaining = 0
        var walkwayCities = Set<Int>(), rescued = Set<String>()
        var outsideWalks = 0, curvedWalks = 0
        var bounds = [Int:(P,Float)]()
        layout.forEachTownFootprint { city,center,radius in bounds[city] = (center,radius) }
        var aligned = 0, restoredHome = 0
        for (i,c) in map.meta.cities.enumerated() {
            let lens = MapCamera(centerX:Double(c.x),centerY:Double(c.y),scale:34).oriented(heading:0,pitch:0.61)
            let visible = layout.visible(camera:lens,viewport:(428,926),modern:modern,capitals:stations,previous:[])
            guard let site = visible.first(where: { $0.city == i }) else { continue }
            let anchor = P(c.x,c.y), distant = layout.lakeCenters[anchor] ?? anchor
            precondition(site.anchor == anchor && distant == site.center, "Jump on zoom \(c.name)")
            if distant != anchor {
                guard let cell = picker.cell(atX:distant.x,y:distant.y), map.isLand(cell) else {
                    preconditionFailure("Wet emblem \(c.name)")
                }
                precondition((roads.links[i] ?? []).allSatisfy { $0.end == anchor })
                if let prior = picker.cell(atX:anchor.x,y:anchor.y), map.isLand(prior),
                   Int(map.province[prior]) != c.province && Int(map.province[cell]) == c.province {
                    restoredHome += 1
                }
                aligned += 1
            }
            let inspection = SettlementLayout.Inspection(camera:lens,sites:visible)
            let bare = SettlementLayout.Inspection(camera:lens,sites:[])
            func check(_ p: P) {
                precondition(inspection.cityProvince(at:p,map:map) == c.province)
                precondition(inspection.pressProvince(at:p,map:map,picker:picker) == c.province)
            }
            check(site.center)
            if let bank = site.bank, !bank.sea, !bank.lake {
                func home(_ p: P) -> Bool {
                    guard let cell = picker.cell(atX:p.x,y:p.y), map.isLand(cell) else { return false }
                    return Int(map.province[cell]) == c.province
                }
                let path = site.quayWalk(to:bank)
                let scale = site.factor*bank.quayScale
                let steps = [path.start,path.near,path.mid,path.far,path.end]
                for (a,b) in zip(steps,steps.dropFirst()) where a != b {
                    let d = b-a, length = hypot(d.x,d.y)
                    guard length > 0.001 else { continue }
                    let side = P(-d.y,d.x)*(scale/length)
                    for t: Float in [0.25,0.5,0.75] {
                        let p = a+d*t
                        guard !site.contains(p) else { continue }
                        let basis = SIMD4<Float>(lens.basis)
                        let raw = p-P(basis.y,basis.x)*(0.012*scale*basis.w/basis.z)
                        let ground = SettlementGrade.unproject(raw,around:site.center,slope:site.grade,camera:lens)
                        guard !site.containsBuilding(ground), !site.containsWaterfront(raw) else { continue }
                        check(raw)
                        precondition(site.containsRiverWalk(raw,camera:lens))
                        walkwayCities.insert(i)
                        if path.near != path.mid { curvedWalks += 1 }
                        if home(site.center), !home(raw) { rescued.insert(c.name) }
                        let clear = raw+side*0.25
                        if !site.containsRiverWalk(clear,camera:lens), !site.contains(clear),
                           inspection.cityProvince(at:clear,map:map) == nil {
                            precondition(inspection.pressProvince(at:clear,map:map,picker:picker) ==
                                         bare.pressProvince(at:clear,map:map,picker:picker))
                            outsideWalks += 1
                        }
                    }
                }
                if home(site.center) && (!home(path.start) || !home(path.end)) { remaining += 1 }
                let selected = modern ? ["长沙","兴义","奈比多","玉树","营口"] : ["绛州","甘孜","广州"]
                if modern && (c.name == "玉树" || c.name == "营口") {
                    let yushu = c.name == "玉树"
                    let prior = yushu ? P(561.3413,509.44864) : P(1038.2814,331.80804)
                    let lanes = (roads.links[i] ?? []).compactMap { roads.approach($0,site:site) }
                    let gates = lanes.map { $0.gate.rawValue }.sorted()
                    let spans = lanes.reduce(0) { $0 + $1.bridges.count }
                    print("Fixed river target",c.name,site.anchor,"home",site.center,"gates",gates,"bridges",spans)
                    precondition(!home(prior) && home(site.center) && home(path.start) && home(path.end))
                    precondition(roads.drySetback(from:prior,to:site.center))
                    precondition(gates == (yushu ? [2] : [1,2,3]) && spans == (yushu ? 0 : 2))
                    for zoom in [13.0,24,48] {
                        let camera = MapCamera(centerX:Double(site.center.x),centerY:Double(site.center.y),scale:zoom)
                            .oriented(heading:0.76,pitch:0.61)
                        let shown = layout.visible(camera:camera,viewport:(428,926),modern:true,capitals:stations,previous:visible)
                        let town = shown.first { $0.city == i }
                        precondition(town?.anchor == anchor && town?.center == site.center && town?.bank == bank)
                    }
                }
                if (modern && c.name == "枣庄") || (!modern && c.name == "渝州") {
                    let gates = (roads.links[i] ?? []).compactMap { roads.approach($0,site:site)?.gate }
                    print("Narrow bank",c.name,site.center,bank.point,"scale",bank.quayScale,"gates",gates)
                    precondition(gates.count >= (modern ? 2 : 3) && bank.quayScale < 1)
                    let n = bank.outward, tangent = P(-n.y,n.x)
                    for side: Float in [-1,-0.5,0,0.5,1] {
                        let lip = bank.point+tangent*(1.38*scale*side)
                        let a = lip-n*(0.06*scale), b = lip-n*(1.45*scale)
                        precondition(home(a) && home(b) && roads.drySetback(from:a,to:b))
                    }
                    for (a,b) in zip(steps,steps.dropFirst()) where a != b {
                        let d = b-a, side = P(-d.y,d.x)*(0.15*scale/hypot(d.x,d.y))
                        for offset in [-side,P.zero,side] {
                            precondition(roads.drySetback(from:a+offset,to:b+offset))
                            for u: Float in [0,0.25,0.5,0.75,1] { precondition(home(a+offset+d*u)) }
                        }
                    }
                }
                if !modern && c.name == "广州" && c.province == 251 {
                    precondition(!home(site.anchor) && home(site.center) && home(path.start) && home(path.end))
                    let gates = (roads.links[i] ?? []).compactMap { roads.approach($0,site:site)?.gate.rawValue }
                    precondition(gates.sorted() == [2,4])
                    for zoom in [13.0,24,48] {
                        let camera = MapCamera(centerX:Double(site.center.x),centerY:Double(site.center.y),scale:zoom)
                            .oriented(heading:0.76,pitch:0.61)
                        let shown = layout.visible(camera:camera,viewport:(428,926),modern:false,capitals:stations,previous:visible)
                        let town = shown.first { $0.city == i }
                        precondition(town?.center == site.center && town?.bank == bank)
                    }
                    print("Guangzhou bank and gates",bank.point,gates,"anchor",site.anchor,"district",site.center)
                }
                if bank.quayScale < 1 || selected.contains(c.name), home(path.start), home(path.end) {
                    let (center,radius) = bounds[i]!
                    let scale = site.factor*bank.quayScale
                    precondition(center == site.center && bank.distance + 1.95*scale <= radius+0.001)
                    if bank.quayScale < 1 {
                        let t = P(-bank.outward.y,bank.outward.x)
                        let platform = bank.point-bank.outward*(scale*0.70)
                        check(platform)
                        precondition(site.containsWaterfront(platform+t*(1.32*scale)))
                        precondition(!site.containsWaterfront(platform+t*(1.45*scale)))
                        let v = bank.point-path.end
                        precondition(abs(hypot(v.x,v.y)-1.18*scale) < 0.001)
                        compact.append(c.name)
                    }
                    let walk = [path.start,path.near,path.mid,path.far,path.end]
                    for p in walk {
                        let v = p-center
                        precondition(home(p) && hypot(v.x,v.y) <= radius)
                    }
                    for (a,b) in zip(walk,walk.dropFirst()) where a != b {
                        precondition(roads.drySetback(from:a,to:b))
                    }
                    landings.append(c.name)
                }
            }
            inspected += 1
            if site.displayOnly { drySeats += 1 }
            if let original = bare.pressProvince(at:site.center,map:map,picker:picker), original != c.province {
                foreign += 1
                precondition(bare.cityProvince(at:site.center,map:map) == nil)
            }
            if let shore = site.bank, shore.sea {
                let tip = shore.point+shore.outward*(site.factor*0.83)
                if let cell = picker.cell(atX:tip.x,y:tip.y), !map.isLand(cell) {
                    check(tip)
                    precondition(bare.pressProvince(at:tip,map:map,picker:picker) == nil)
                    piers += 1
                }
                if modern {
                    let drawn = SettlementRoutes(visible,roads:roads)
                    let ends = drawn.streetEnds.filter { $0.city == i }
                    for end in ends {
                        precondition((roads.links[i] ?? []).contains { $0.start == end.point })
                        if end.branches.count == 1 { turnarounds += 1 } else { junctions += 1 }
                        var curb = [Float]()
                        end.appendMesh(to:&curb)
                        precondition(!curb.isEmpty && curb.count.isMultiple(of:21) && curb.allSatisfy(\.isFinite))
                        for j in stride(from:0,to:curb.count,by:7) {
                            let p = P(curb[j],curb[j+1]), delta = p-end.point
                            precondition(hypot(delta.x,delta.y) <= end.radius+0.0002)
                            precondition(map.isLand(picker.cell(atX:p.x,y:p.y)!))
                            precondition(roads.drySetback(from:end.point,to:p) || end.point == p)
                            precondition(!visible.contains(where: { $0.contains(p) }))
                        }
                    }
                    if c.name == "香港" {
                        precondition(ends.count == 1 && ends[0].branches.count == 1)
                        print("HK stone turning space",ends[0].point,"radius",ends[0].radius)
                    }
                }
            }
            for road in roads.links[i] ?? [] {
                guard let plain = roads.lane(road,site:site) else {
                    guard let lane = roads.shoreConnection(road,site:site,avoiding:visible) else { continue }
                    precondition(site.bank != nil && !site.displayOnly && lane.bridges.isEmpty)
                    let street = SettlementMarch.Street(gate:lane.gate,palace:site.shape == 3,medium:site.medium)
                    precondition(lane.points.last == site.center+street.apron*site.factor)
                    for (a,b) in zip(lane.points,lane.points.dropFirst()) {
                        let d = b-a, n = P(-d.y,d.x)*(lane.halfWidth/hypot(d.x,d.y))
                        for offset in [-n,P.zero,n] { precondition(roads.drySetback(from:a+offset,to:b+offset)) }
                    }
                    if lane.finalLegOnly {
                        precondition(lane.points.first == road.crossing && lane.progress(at:road.crossing,strict:true) == 0)
                        precondition(lane.progress(at:road.start,strict:true) == nil)
                        precondition(lane.progress(at:(road.start+road.crossing)*0.5,strict:false) == nil)
                        precondition(lane.progress(at:road.end,strict:true) == 1)
                        tails += 1
                    } else {
                        precondition(lane.points.first == road.start && lane.halfWidth == 0.055)
                        narrow += 1
                    }
                    var mesh = [Float]()
                    for link in roads.links[i]! {
                        let drawn = roads.approach(link,site:site) ?? roads.shoreConnection(link,site:site,avoiding:visible)
                        if let drawn { drawn.appendMesh(to:&mesh,countryEnd:roads.countryEnd(drawn,at:site)) }
                    }
                    let scene = SettlementRoutes(visible,roads:roads)
                    for end in scene.streetEnds where end.city == i { end.appendMesh(to:&mesh) }
                    precondition(scene.mesh(for:[site]) == mesh && !mesh.isEmpty)
                    restored.append(c.name)
                    continue
                }
                let lane = roads.approach(road,site:site)!
                if let end = roads.countryEnd(lane,at:site) {
                    precondition(!modern && !lane.finalLegOnly)
                    var data = [Float]()
                    lane.appendMesh(to:&data,countryEnd:end)
                    precondition(!data.isEmpty && data[6] == 0 && data.allSatisfy(\.isFinite))
                    let outer = (P(data[0],data[1])+P(data[7],data[8]))*0.5
                    precondition(outer == (end.upstream?.start ?? road.start))
                    precondition(lane.points.first == road.start && lane.progress(at:road.start,strict:true) == 0)
                    if !lane.bridges.isEmpty {
                        // All timber, coping and joint vertices are opaque.
                        // The dirt road has translucent edges and wheel tracks.
                        func deck(_ mesh: [Float]) -> [Float] {
                            var result = [Float]()
                            for j in stride(from:0,to:mesh.count,by:7) where mesh[j+6] == 1 {
                                result.append(contentsOf:mesh[j...j+6])
                            }
                            return result
                        }
                        var prior = [Float]()
                        lane.appendMesh(to:&prior)
                        let original = deck(prior)
                        precondition(!original.isEmpty && deck(data) == original)
                        oldBridges += lane.bridges.count
                        if end.upstream != nil { bridgeExtensions += 1 }
                    }
                    if site.shape == 3 && end.upstream != nil { palaceExtensions += 1 }
                    if c.name == "长安" {
                        print("Palace entry",lane.gate,"spans",lane.bridges.count,"upstream",end.upstream?.fromID as Any)
                    }
                    if let leg = end.upstream {
                        precondition(leg == road.upstream && leg.fromID != road.toID && leg.fromID != road.fromID)
                        for (a,b) in [(leg.start,leg.crossing),(leg.crossing,road.start)] {
                            let d = b-a, n = P(-d.y,d.x)*(lane.halfWidth/hypot(d.x,d.y))
                            for shift in [-n,P.zero,n] { precondition(roads.drySetback(from:a+shift,to:b+shift)) }
                        }
                        if c.name == "于阗" || c.name == "平州" { sample[c.name,default:0] += 1 }
                        extended += 1
                    } else { tapered += 1 }
                }
                if let width = lane.streetMouth {
                    precondition(modern && site.medium && width > 0 && width <= lane.halfWidth && lane.bridges.isEmpty)
                    mouths += 1
                }
                precondition(lane.road == plain.road && lane.gate == plain.gate && lane.halfWidth == plain.halfWidth)
                precondition(lane.points.first == plain.points.first && lane.points.suffix(2) == plain.points.suffix(2))
                if !plain.bridges.isEmpty { precondition(lane == plain); bridges += 1 }
                if let n = site.bank?.outward ?? site.frontageDirection {
                    shores += 1
                    if lane != plain {
                        let gate = plain.points[2]-plain.points[3]
                        precondition(gate.x*n.x+gate.y*n.y < 0)
                        for point in lane.points.dropFirst().dropLast(2) {
                            let d = point-site.center
                            precondition(d.x*n.x+d.y*n.y < -lane.halfWidth)
                        }
                        var hidden = site
                        hidden.bank = nil
                        hidden.frontageDirection = n
                        precondition(roads.approach(road,site:hidden) == lane)
                        if site.bank?.sea == true { harbourTurns += 1 }
                        else { inlandTurns += 1 }
                    }
                }
                if lane != plain {
                    precondition(lane.bridges.isEmpty && plain.points.count == 4 && lane.points.count > 4)
                    let k = lane.points.firstIndex(of:road.crossing)!
                    func cosine(_ a: P, _ b: P, _ c: P) -> Float {
                        let u = b-a, v = c-b
                        return (u.x*v.x+u.y*v.y)/(hypot(u.x,u.y)*hypot(v.x,v.y))
                    }
                    let oldAngle = cosine(plain.points[0],road.crossing,plain.points[2])
                    precondition(cosine(lane.points[k-1],road.crossing,lane.points[k+1]) > oldAngle)
                    for (a,b) in zip(lane.points,lane.points.dropFirst()) {
                        precondition(roads.drySetback(from:a,to:b))
                    }
                    let fraction = lane.progress(at:road.crossing,strict:true)!
                    let err = lane.position(at:fraction,camera:lens)! - road.crossing
                    precondition(hypot(err.x,err.y) < 0.001)
                    if eased == 0 {
                        let scene = SettlementRoutes([site],roads:roads)
                        var drawn = [Float]()
                        for link in roads.links[i]! {
                            let shown = roads.approach(link,site:site) ?? roads.shoreConnection(link,site:site,avoiding:[site])
                            if let shown { shown.appendMesh(to:&drawn,countryEnd:roads.countryEnd(shown,at:site)) }
                        }
                        precondition(scene.mesh(for:[site]) == drawn)
                    }
                    eased += 1
                }
                var mesh = [Float]()
                lane.appendMesh(to:&mesh)
                precondition(!mesh.isEmpty && mesh.count.isMultiple(of:42) && mesh.allSatisfy(\.isFinite))
                func uses(_ r: Float, _ g: Float, _ b: Float) -> Bool {
                    stride(from:3,to:mesh.count,by:7).contains { mesh[$0] == r && mesh[$0+1] == g && mesh[$0+2] == b }
                }
                precondition(uses(0.52,0.39,0.25) == !modern)
                if !modern {
                    precondition(lane.surface == .earth && uses(0.81,0.68,0.46))
                    earth += 1
                } else if site.medium || site.frontageDirection != nil {
                    precondition(lane.surface == .stone && uses(0.65,0.65,0.62) && uses(0.81,0.80,0.75))
                    stone += 1
                    if c.name == "香港" { hongKong += 1 }
                } else {
                    precondition(lane.surface == .gravel && uses(0.57,0.57,0.53))
                    gravel += 1
                }
            }
        }
        if modern {
            precondition(stone > 0 && gravel > 0 && hongKong > 0 && mouths > 0 && turnarounds > 0)
            print("Street mouths",mouths,"turning spaces",turnarounds,"shared node paving",junctions)
        }
        else {
            precondition(earth > 0 && extended > 0 && tapered > 0)
            precondition(bridgeExtensions > 0 && palaceExtensions > 0 && oldBridges > 0)
            print("Bridge roads extended",bridgeExtensions,"palace roads extended",palaceExtensions,"unchanged spans",oldBridges)
            print("Real upstream connections",extended,"unextended tapers",tapered,"tour",sample)
        }
        precondition(eased > 0 && bridges > 0 && shores > 0)
        precondition(foreign > 0 && piers > 0)
        print("Same emblem and street centres",inspected,"offset from original target",aligned,"back on home ground",restoredHome)
        print("Home river landings",landings,"compact",compact,"remaining border paths",remaining)
        precondition(!walkwayCities.isEmpty && curvedWalks > 0 && outsideWalks > 0)
        print("Walks beyond buildings",walkwayCities.count,"curved samples",curvedWalks,
              "off-path checks",outsideWalks,"different underlying ground",rescued.sorted())
        precondition(!landings.isEmpty)
        print("Matching tap and press",inspected,"foreign ground",foreign,"display-only seats",drySeats,"pier tips",piers)
        precondition(inlandTurns+harbourTurns > 0)
        precondition(tails > 0)
        print("Restored full",narrow,"final sections",tails,restored)
        print("Rounded",eased,"unchanged bridge approaches",bridges,"waterfront approaches",shores,
              "landward turns at rivers",inlandTurns,"at coasts and lakes",harbourTurns)
        print("Passable approaches: earth",earth,"stone",stone,"gravel",gravel,"Hong Kong",hongKong)
    }

    static func checkGround(_ map: WorldMap) {
        let picker = CellPicker(map:map)
        let layout = SettlementLayout(map,picker:picker)
        let stations = capitals(map)
        let size = (width:428.0,height:926.0)
        var hits = 0, shores = 0, inland = 0
        var worst = 0.0
        let empty = SettlementLayout.Inspection(camera:MapCamera(centerX:0,centerY:0,scale:34),sites:[])
        var land = 0, water = 0
        for i in 0..<map.cellCount {
            let p = P(map.sites[2*i],map.sites[2*i+1])
            guard picker.cell(atX:p.x,y:p.y) == i else { continue }
            let province = empty.pressProvince(at:p,map:map,picker:picker)
            if !map.isLand(i) {
                precondition(province == nil)
                water += 1
            } else if map.province[i] >= 0 {
                precondition(province == Int(map.province[i]))
                land += 1
            }
            if land >= 32 && water >= 32 { break }
        }
        precondition(land > 0 && water > 0)
        print("Press without a settlement: province",land,"empty water",water)
        for (i,city) in map.meta.cities.enumerated() {
            let top = MapCamera(centerX:Double(city.x),centerY:Double(city.y),scale:34)
            for turn in 0..<8 {
                let lens = top.oriented(heading:Double(turn)*Double.pi/4,pitch:38*Double.pi/180)
                let visible = layout.visible(camera:lens,viewport:size,modern:false,capitals:stations,previous:[])
                guard let site = visible.first(where:{$0.city == i}) else { continue }
                precondition(site.province == city.province && site.anchor == P(city.x,city.y))
                if turn == 0 {
                    if site.bank == nil { inland += 1 } else { shores += 1 }
                }
                let g = site.grade
                precondition(hypot(g.x,g.y) <= 0.05801)
                for x: Float in [-0.97,0,0.97] {
                    for y: Float in [-0.97,0,0.97] {
                        let d = site.half*P(x,y), p = d+site.center
                        precondition(map.isLand(picker.cell(atX:p.x,y:p.y)!))
                        let q = lens.toScreen(x:Double(p.x),y:Double(p.y),viewport:size)
                        let h = Double(d.x*g.x+d.y*g.y)
                        let world = lens.toWorld(x:q.x,y:q.y-h*lens.basis.w*lens.scale,viewport:size)
                        let hit = SettlementGrade.unproject(P(Float(world.x),Float(world.y)),
                                                            around:site.center,slope:g,camera:lens)
                        precondition(site.contains(hit))
                        let press = SettlementLayout.Inspection(camera:lens,sites:visible)
                        precondition(press.pressProvince(at:P(Float(world.x),Float(world.y)),map:map,picker:picker) == site.province)
                        worst = max(worst,Double(hypot(hit.x-p.x,hit.y-p.y))*lens.scale)
                        hits += 1
                    }
                }
            }
        }
        precondition(inland > 0 && shores > 0 && hits == map.meta.cities.count*72 && worst < 0.05)
        var flat = map
        flat.elevation = Array(repeating:25,count:map.cellCount)
        let level = SettlementGrade(flat)
        for c in map.meta.cities { precondition(level.slope(at:P(c.x,c.y)) == .zero) }
        print("PASS dry sites",inland,"waterfront",shores,"8 directions",hits,"maxErrorPt",worst)
    }

    static func checkJourney(_ data: Data, day: Int, roundTrip: Bool) throws -> [CityRoad] {
        let engine = try NativeEngine(world:data,requirePlayableMap:true)
        engine.enableAppRules()
        let state = engine.gameState(includeLabels:false)
        let a = state.armies.first { $0.id == "force-4" }!
        precondition(state.day == day && a.troops == 1700 && a.nation == 0 && a.cityGate == .north)
        precondition(a.travel == (day == 36 ? "arrived" : "moving"))
        precondition((day == 36 ? a.province : a.destination) == 85)
        let map = engine.directMap!, city = map.meta.cities[85]
        if day == 34 && roundTrip { checkApproaches(map,modern:false) }
        let layout = SettlementLayout(map), routes = layout.roads!
        let lens = MapCamera(centerX:Double(city.x),centerY:Double(city.y),scale:34).oriented(heading:0,pitch:0.61)
        let visible = layout.visible(camera:lens,viewport:(390,844),modern:false,capitals:capitals(map),previous:[])
        let site = visible.first { $0.city == 85 }!
        precondition(site.factor > 0.34 && site.detailed && site.anchor == P(city.x,city.y))
        let picker = CellPicker(map:map), rivers = RiverBankIndex(map.rivers)
        let plot = picker.cell(atX:site.center.x,y:site.center.y)!
        precondition(map.isLand(plot) && Int(map.province[plot]) == site.province)
        for row in -7...7 {
            for col in -7...7 {
                let p = site.center + site.half * P(Float(col)/7, Float(row)/7)
                precondition(map.isLand(picker.cell(atX:p.x,y:p.y)!))
                precondition(rivers.nearest(to:p,within:0.0001) == nil)
            }
        }
        let road = map.cityRoads.first { $0.city == 85 && $0.fromID == 3682 && $0.toID == 3660 }!
        let path = routes.lane(road,site:site)!
        let scene = SettlementRoutes(visible,roads:routes)
        let pos = P(a.x,a.y)
        let mark = scene.position(city:85,gate:.north,confirmed:pos,display:pos,camera:lens)
        if day < 36 { precondition(mark != nil, "day \(day) at \(pos) differs from \(road)") }
        precondition(scene.position(city:85,gate:.north,confirmed:pos+P(15,15),display:pos,camera:lens) == nil)
        precondition(scene.position(city:-1,gate:.north,confirmed:pos,display:pos,camera:lens) == nil)
        let bad = CityRoad(city:85,province:84,fromID:road.fromID,toID:road.toID,
                           start:road.start,crossing:road.crossing,end:road.end)
        precondition(routes.lane(bad,site:site) == nil)
        precondition(path.bridges.count == 1 && path.gate == .north && path.points.contains(road.crossing))
        let street = SettlementMarch.Street(gate:.north,palace:true)
        precondition(path.points.last == site.center+street.apron*site.factor)
        let mesh = scene.mesh(for:visible)
        let shifted = Array(visible.dropLast())
        let reuse = SettlementRoutes(shifted,roads:routes,previous:scene)
        let rebuilt = SettlementRoutes(shifted,roads:routes)
        precondition(reuse.mesh(for:shifted) == rebuilt.mesh(for:shifted))
        let restoredScene = SettlementRoutes(visible,roads:routes,previous:reuse)
        precondition(restoredScene.mesh(for:visible) == mesh)
        if day < 36 {
            var projected = SettlementMarch(site:site,nation:a.nation,gate:.north,arrived:false,now:0)
            projected.followApproach(mark!)
            precondition(projected.position == mark! && projected.progress == 0 && !projected.pending)
        }
        precondition(!mesh.isEmpty && mesh.count.isMultiple(of:42) && mesh.allSatisfy(\.isFinite))
        var last = path.position(at:0,camera:lens)!
        for n in 1...256 {
            let q = path.position(at:Float(n)/256,camera:lens)!
            precondition(hypot(q.x-last.x,q.y-last.y) < 0.045)
            last = q
        }
        print("day",day,a.id,a.troops,a.travel,"city",site.city,"inbound",map.cityRoads.count,
              "road",road.fromID,road.toID,"progress",path.progress(at:pos,strict:true) as Any,
              "visible bytes",mesh.count*4)
        if roundTrip {
            let save = try engine.saveV4(title:"city entry",embedStatics:true)
            let restored = try checkJourney(save.archive,day:day,roundTrip:false)
            precondition(restored == map.cityRoads)
        }
        return map.cityRoads
    }

    static func main() async throws {
        checkWater()
        let args = CommandLine.arguments
        guard args.count > 1 else { return }
        let base = URL(fileURLWithPath:args[1],isDirectory:true)
        let map = try WorldMap.load(directory:base.appendingPathComponent("World"))
        checkGround(map)
        await Task.detached { checkPreparedRoutes(map, modern: false) }.value
        guard args.count > 2 else { return }
        func read(_ p:String) throws -> Data { try Data(contentsOf:base.appendingPathComponent(p)) }
        try NativeEngine.loadCatalogs(traits:read("Catalog/traits.json"),nobleCultures:read("Catalog/noble-cultures.json"),
                                      cultures:read("World/cultures.json"))
        let saves = URL(fileURLWithPath:args[2],isDirectory:true)
        if args.count > 3 {
            let data = try Data(contentsOf:URL(fileURLWithPath:args[3]))
            let engine = try NativeEngine(world:data,requirePlayableMap:true)
            engine.enableAppRules()
            precondition(engine.gameState(includeLabels:false).historicalEra == "ww2")
            checkApproaches(engine.directMap!,modern:true)
            let historical = engine.directMap!
            await Task.detached { checkPreparedRoutes(historical, modern: true) }.value
        }
        for day in [34,35,36] {
            let archive = try Data(contentsOf:saves.appendingPathComponent("capital-\(day).lgj"))
            _ = try checkJourney(archive,day:day,roundTrip:true)
        }
        print("PASS Chang'an road, bridge, unit, continuous path and V4 reload")
    }
}
