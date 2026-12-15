import Foundation
import LieguojiCore

/// Link with the renderer's Swift-only settlement sources and LieguojiCore.
/// Optional inputs: Resources, a china_1931 opening, a Sui/Tang save, output dir.
@main enum SettlementArchitectureProbe {
    typealias Arch = SettlementArchitecture
    typealias Model = Arch.Model
    typealias V = PalaceMesh.Vertex
    typealias P = SIMD3<Float>

    static func inspect(_ model: Model, _ vertices: [V]) -> [UInt8] {
        precondition(!vertices.isEmpty && vertices.count%3 == 0)
        var profile = [UInt8](repeating: 0, count: 96*96)
        for i in stride(from:0, to:vertices.count, by:3) {
            func pos(_ j: Int) -> P {
                let v = vertices[i+j], x = v.site.x, y = v.site.y, z = v.site.z
                precondition(v.paint.x.isFinite && v.paint.y.isFinite && v.paint.z.isFinite)
                precondition(z >= 0 && z < (model.capital ? 2.0 : 2.5) && (0...1.1).contains(v.site.w))
                let maxExtent: Float = model.capital ? PalaceMesh.extent : (model.core ? 2.961 : 4.161)
                precondition(max(abs(x),abs(y)) <= maxExtent + 0.001, "Extent exceeded \(model) at \(v.site)")
                if model.capital {
                    let r = hypot(hypot(x, y), z)
                    precondition(r < 5.83 && 0.45 - r * 0.055 > 1.0 / 32.0 && 0.45 + r * 0.055 < 1, "Depth bound \(model)")
                }
                if v.paint.w == 0 {
                    if !model.capital {
                        precondition(abs(x) > 0.195 && abs(y) > 0.15, "Street obstruction \(model) at \(v.site)")
                    }
                    if model.localTown && model != .promenade && y < 0 {
                        // A northern courtyard can turn into the adjacent lot.
                        precondition(y < -0.2 && abs(x) > 0.2 && abs(x) < 2.6, "Turn cuts through \(model) at \(v.site)")
                    }
                    if !model.core {
                        precondition(max(abs(x),abs(y)) > 3.07 && hypot(x,y) < 4.78, "Ward extent \(model) \(v.site)")
                        if y > 3 { precondition(abs(x)>1.35, "Landing obstruction \(model)") }
                    }
                    let key = Int(48+x*10)+96*Int(48+y*10)
                    profile[key] = max(profile[key],UInt8(min(255, z*80)))
                }
                return P(x,y,z)
            }
            let a = pos(0), b = pos(1), c = pos(2)
            let u = b-a, v = c-a
            let cross = P(u.y*v.z-u.z*v.y,u.z*v.x-u.x*v.z,u.x*v.y-u.y*v.x)
            precondition(abs(cross.x)+abs(cross.y)+abs(cross.z)>0.0000005, "Zero area \(model) triangle \(i/3)")
            if vertices[i].paint.w == 0 && !model.capital {
                precondition(a.x*b.x > 0 && a.x*c.x > 0 && a.y*b.y > 0 && a.y*c.y > 0)
            }
            if vertices[i].paint.w == 0 && model.capital && min(a.z, b.z, c.z) < 0.42 {
                // Verify all four capital gate archways remain clear below arch springline z = 0.42.
                let minX = min(a.x, b.x, c.x), maxX = max(a.x, b.x, c.x)
                let minY = min(a.y, b.y, c.y), maxY = max(a.y, b.y, c.y)
                if maxY > 3.25 && minY < 4.05 { precondition(maxX <= -0.30 || minX >= 0.30, "Blocked south gate \(model)") }
                if minY < -3.35 && maxY > -4.05 { precondition(maxX <= -0.30 || minX >= 0.30, "Blocked north gate \(model)") }
                if maxX > 3.75 && minY < 0.66 && maxY > 0.16 { precondition(maxY <= 0.16 || minY >= 0.66, "Blocked east gate \(model)") }
                if minX < -3.75 && minY < 0.66 && maxY > 0.16 { precondition(maxY <= 0.16 || minY >= 0.66, "Blocked west gate \(model)") }
            }
        }
        return profile
    }

    static func selectors() {
        var index = Arch.Index()
        var selected = Set<Int>()
        for style in [0,1]+Array(4...15) {
            for place: Arch.Place in [.ordinary,.shanghai,.hongKong,.nanjing,.canton] {
                for state in 0...4 {
                    index.sites = [.init(style:style,place:place,upland:state==1,junction:state==2,
                                        populated:state==3,reserves:state==4)]
                    for era in ["ancient","ww1","ww2","modern","coldwar"] {
                        for shore in [false,true] {
                            for second in [false,true] {
                                let p = index.plan(city:0,era:era,modern:era != "ancient",capital:false,
                                                   waterfront:shore,alternate:second)
                                if let core = p.centre {
                                    let model = Model(rawValue:core-SettlementArt.count)!
                                    precondition(model.core)
                                    switch model {
                                    case .hillFort: precondition(era == "ancient" && !shore && state == 1)
                                    case .riverFair: precondition(style == 0 && era == "ancient" && shore)
                                    case .promenade: precondition(era != "ancient" && shore && !second && state != 1 && state != 3)
                                    case .bund, .victoria, .republican: precondition(era != "ancient")
                                    default: precondition(era == "ww1" || era == "ww2")
                                    }
                                    selected.insert(core)
                                }
                                if let ward = p.ward {
                                    precondition(Model(rawValue:ward-SettlementArt.count)?.core == false)
                                    selected.insert(ward)
                                }
                                if era == "ancient", style == 0 {
                                    if shore { precondition(p.ward == Model.wares.id) }
                                    else if state == 4 { precondition(p.ward == Model.granaries.id) }
                                    else if state == 0 { precondition(p == Arch.Plan()) }
                                    else if state == 2 { precondition(p.ward == (second ? Model.eastGuild.id : Model.walledMarket.id)) }
                                    else if state == 3 && second { precondition(p.ward == Model.eastGuild.id) }
                                }
                                if era != "ancient" { precondition(p.ward != Model.walledMarket.id) }
                                if era == "ww1" && !shore {
                                    precondition((p.ward == Model.steam.id) == (state == 2))
                                    if state == 3 { precondition(p.ward == Model.courtyardBlocks.id) }
                                }
                            }
                        }
                    }
                }
            }
        }
        for id in [-1,0,1] {
            let safe = index.plan(city:id,era:"ww2",modern:true,capital:id == 0,waterfront:true,alternate:true)
            precondition(safe == Arch.Plan())
        }
        for pattern in 1...2 {
            index.sites = [.init(style:0,place:.ordinary,upland:false,junction:false,
                                 populated:false,reserves:false,pattern:pattern)]
            for modern in [false,true] {
                let era = modern ? "ww2" : "ancient"
                let town = index.plan(city:0,era:era,modern:modern,capital:false,waterfront:false,
                                      alternate:modern,small:true)
                let expected: Model = modern ? .modernMews : (pattern == 1 ? .courtLane : .marketLane)
                precondition(town == Arch.Plan(expected))
                selected.insert(expected.id)
                for shore in [false,true] {
                    let full = index.plan(city:0,era:era,modern:modern,capital:false,
                                          waterfront:shore,alternate:modern)
                    precondition(full.centre != expected.id)
                    if shore {
                        precondition(full == index.plan(city:0,era:era,modern:modern,capital:false,
                                                        waterfront:true,alternate:modern,small:true))
                    }
                }
            }
        }
        index.sites = [.init(style:0,place:.ordinary,upland:true,junction:true,populated:true,reserves:false)]
        for street in [SIMD2<Float>(1,0),SIMD2(-1,0),SIMD2(0,1),SIMD2(0,-1)] {
            func core(_ grade: SIMD2<Float>, _ street: SIMD2<Float>?) -> Int? {
                index.plan(city:0,era:"ww2",modern:true,capital:false,waterfront:false,
                           alternate:false,grade:grade,mainStreet:street).centre
            }
            precondition(core(street * -0.023,street) == Model.passMarket.id)
            precondition(core(street * 0.023,street) == Model.hillStation.id)
            precondition(core(.zero,street) == Model.merchantYard.id)
            precondition(core(.zero,nil) == Model.hillStation.id)
            selected.insert(core(street * -0.023,street)!)
            selected.insert(core(.zero,street)!)
        }
        for shore in [SettlementLayout.Shore.sea, .river, .lake] {
            func town(_ small: Bool, _ modern: Bool = false) -> Arch.Plan {
                index.plan(city:0,era:modern ? "ww2" : "medieval",modern:modern,capital:false,
                           waterfront:true,alternate:false,small:small,grade:SIMD2(0.029,0),shore:shore)
            }
            let expected: Model = shore == .sea ? .coastalDepot : (shore == .river ? .riverArcade : .riverFair)
            precondition(town(true) == Arch.Plan(expected, .wares))
            precondition(town(false) == Arch.Plan(.riverFair, .wares))
            precondition(town(true,true) == town(false,true))
            selected.insert(expected.id)
        }
        let capitalRoutes: [(Int, Model?)] = [
            (0, nil), (1, .capitalWestern), (14, .capitalWestern),
            (4, .capitalJapanese), (5, .capitalIslamic), (6, .capitalClassical),
            (7, .capitalNordic), (8, .capitalSteppe), (9, .capitalIndian),
            (10, .capitalInca), (11, .capitalAztec), (12, .capitalTibetan),
            (13, .capitalSoutheastAsia), (15, .capitalKorean)
        ]
        for (style, expected) in capitalRoutes {
            index.sites = [.init(style: style, place: .ordinary, upland: false, junction: false, populated: true, reserves: false)]
            let capPlan = index.plan(city: 0, era: "ancient", modern: false, capital: true, waterfront: false, alternate: false)
            precondition(capPlan == Arch.Plan(expected), "Capital route mismatch for style \(style)")
            if let expected { selected.insert(expected.id) }
            let modCap = index.plan(city: 0, era: "ww2", modern: true, capital: true, waterfront: false, alternate: false)
            precondition(modCap == Arch.Plan())
        }
        // Slavic / Orthodox civilizations route to bespoke Kremlin & Onion-Dome Capital without shifting SettlementArt IDs.
        index.sites = [.init(style: 7, place: .ordinary, upland: false, junction: false, populated: true, reserves: false, slavic: true)]
        let slavicCap = index.plan(city: 0, era: "ancient", modern: false, capital: true, waterfront: false, alternate: false)
        precondition(slavicCap == Arch.Plan(.capitalSlavic), "Capital route mismatch for slavic")
        selected.insert(Model.capitalSlavic.id)
        precondition(index.plan(city: 0, era: "ww2", modern: true, capital: true, waterfront: false, alternate: false) == Arch.Plan())
        // Verify global landmark reuse for ordinary cities across non-Chinese civilizations & modern/custom eras.
        index.sites = [.init(style: 1, place: .ordinary, upland: false, junction: false, populated: true, reserves: false)]
        precondition(index.plan(city: 0, era: "modern", modern: true, capital: false, waterfront: true, alternate: false).centre == Model.bund.id)
        precondition(index.plan(city: 0, era: "modern", modern: true, capital: false, waterfront: true, alternate: true).centre == Model.victoria.id)
        precondition(index.plan(city: 0, era: "modern", modern: true, capital: false, waterfront: false, alternate: false).centre == Model.republican.id)
        index.sites = [.init(style: 1, place: .ordinary, upland: true, junction: false, populated: false, reserves: false)]
        precondition(index.plan(city: 0, era: "ancient", modern: false, capital: false, waterfront: false, alternate: false).centre == Model.hillFort.id)
        precondition(index.plan(city: 0, era: "ancient", modern: false, capital: false, waterfront: true, alternate: false, small: true, grade: SIMD2(0.03, 0), shore: .sea).centre == Model.coastalDepot.id)
        precondition(selected == Set(Model.allCases.map(\.id)))
        print("Reachable models:", selected.count)
    }

    // Unique nearest-neighbour pairs of the same style and size. Compare
    // actual mesh IDs only. A recolour, a turn or an LOD change never counts.
    struct Town {
        let style: Int
        let at: SIMD2<Float>
        let before, after: Int
    }
    static func compare(_ towns: [Town], label: String = "Small towns") {
        var pairs = Set<Int>(), before = 0, after = 0
        for (a,town) in towns.enumerated() {
            var nearest = -1, best = Float.infinity
            for (b,other) in towns.enumerated() where town.style == other.style && a != b {
                let d = town.at-other.at, squared = d.x*d.x + d.y*d.y
                if squared < best { nearest = b; best = squared }
            }
            guard nearest >= 0 else { continue }
            let key = min(a,nearest)*towns.count + max(a,nearest)
            guard pairs.insert(key).inserted else { continue }
            if town.before == towns[nearest].before { before += 1 }
            if town.after == towns[nearest].after { after += 1 }
        }
        print(label,towns.count,"changed",towns.filter { $0.before != $0.after }.count,
              "same-style pairs",pairs.count,"identical centres",before,"->",after)
        precondition(after < before, "Repeated centres \(before) -> \(after) among \(pairs.count) pairs")
    }

    static func archive(_ path:String, modern:Bool, out:URL) throws {
        let engine = try NativeEngine(world:Data(contentsOf:URL(fileURLWithPath:path)),requirePlayableMap:true)
        engine.enableAppRules()
        let map = engine.directMap!, state = engine.gameState(includeLabels:false)
        let era = state.historicalEra ?? ""
        if modern { precondition(era == "ww2") }
        let styles = SettlementLayout.openingStyles(map)
        let t = Date()
        let arch = Arch.Index(map:map,styles:styles)
        let indexMS = Date().timeIntervalSince(t)*1000
        let pick = CellPicker(map:map)
        let layout = SettlementLayout(map,picker:pick,openingStyles:styles)
        // Round-trip the actual archive. Geometry and the placement selector
        // must rebuild from authoritative inputs without new save fields.
        let restored = try NativeEngine(world:engine.save(),requirePlayableMap:true)
        restored.enableAppRules()
        let secondMap = restored.directMap!
        precondition(restored.gameState(includeLabels:false).historicalEra == state.historicalEra)
        let secondStyles = SettlementLayout.openingStyles(secondMap)
        let secondArch = Arch.Index(map:secondMap,styles:secondStyles)
        precondition(secondArch.sites.count == arch.sites.count && secondStyles == styles)
        let secondLayout = SettlementLayout(secondMap,picker:CellPicker(map:secondMap),openingStyles:secondStyles)
        var caps = [Int:Bool]()
        for n in map.meta.nations where map.meta.cities.indices.contains(n.capital) {
            let p = map.meta.cities[n.capital].province
            caps[n.capital] = styles.indices.contains(p) && styles[p] == 0
        }
        let sacred = Set(state.holy?.map(\.province) ?? [])
        var rows = ["id\tcity\tstyle\tera\tshore\tjunction\tpopulated\treserves\tcentre\tward\tfactor\tnear\tgrade\tanchor\tdrawn\tlanes"]
        var matched = Set<String>(), faces = Set<Int>(), total = 0, capitals = 0, streetFaces = 0
        var smallTowns = [Int: Int]()
        var depots = [String](), galleries = [String](), lakes = 0
        var samples = [Town](), shoreline = [Town]()
        var inland = [Town](), stepped = 0, yards = 0
        let gatehouse = Arch.marketGate()
        var walls = 0, entrances = 0, roadsAtWalls = 0, served = 0
        var directions = Set<Int>()
        for (id,c) in map.meta.cities.enumerated() {
            func item(_ scale:Double) -> SettlementLayout.Instance? {
                let lens = MapCamera(centerX:Double(c.x),centerY:Double(c.y),scale:scale).oriented(heading:0.13,pitch:0.61)
                let s = layout.visible(camera:lens,viewport:(428,926),modern:modern,capitals:caps,previous:[])
                return s.first { $0.city == id }
            }
            guard let s = item(34) else { continue }
            let site = arch.sites[id]
            func plan(_ s:SettlementLayout.Instance) -> Arch.Plan {
                arch.plan(city:id,era:era,modern:s.shape == 2,capital:s.shape == 3,
                          waterfront:s.frontageDirection != nil,alternate:s.alternateWard,small:!s.medium,
                          grade:s.grade,mainStreet:s.mainStreet,shore:s.frontageKind)
            }
            let p = plan(s)
            let after = secondMap.meta.cities[id]
            precondition(after.id == c.id && after.name == c.name && after.province == c.province)
            precondition(secondArch.plan(city:id,era:era,modern:s.shape == 2,capital:s.shape == 3,
                                         waterfront:s.frontageDirection != nil,alternate:s.alternateWard,small:!s.medium,
                                         grade:s.grade,mainStreet:s.mainStreet,shore:s.frontageKind) == p)
            let hasSite = sacred.contains(c.province) && layout.firstCity[c.province] == id
            let original = SettlementArt.centre(s.shape,alternate:s.alternateWard)
            let centre = hasSite ? original : (p.centre ?? original)
            if modern && s.medium && s.frontageDirection == nil && !hasSite {
                let old = arch.plan(city:id,era:era,modern:true,capital:false,waterfront:false,alternate:s.alternateWard)
                inland.append(Town(style:site.style,at:s.anchor,before:old.centre ?? original,after:centre))
                if centre == Model.passMarket.id || centre == Model.merchantYard.id {
                    precondition(s.mainStreet != nil && old.ward == p.ward)
                    if let mid = item(13) { precondition(plan(mid) == p && mid.center == s.center) }
                    if centre == Model.passMarket.id { stepped += 1 } else { yards += 1 }
                }
            }
            if !s.medium && !hasSite && s.shape != 3 {
                let old = arch.plan(city:id,era:era,modern:s.shape == 2,capital:false,
                                    waterfront:s.frontageDirection != nil,alternate:s.alternateWard)
                samples.append(Town(style:site.style,at:s.anchor,before:old.centre ?? original,after:centre))
            }
            let ward = s.medium ? (p.ward ?? SettlementArt.ward(s.shape,alternate:s.alternateWard)) : -1
            precondition(s.anchor == SIMD2(c.x,c.y) && s.contains(s.center))
            if s.shape == 3 { precondition(centre == 3 && ward < 0); capitals += 1 }
            if centre >= SettlementArt.count { faces.insert(centre) }
            if ward >= SettlementArt.count { faces.insert(ward) }
            if let model = Model(rawValue:centre-SettlementArt.count), model.localTown {
                if !s.medium { smallTowns[centre,default:0] += 1 }
                if let mid = item(13) { precondition(plan(mid) == p && mid.center == s.center) }
            }
            let live = (layout.roads?.links[id] ?? []).compactMap { layout.roads?.lane($0,site:s) }
            let lanes = live.count
            if !modern && site.style == 0 && !s.medium && !hasSite && s.shape != 3, let kind = s.frontageKind {
                precondition(s.bank?.shore == kind && ward == -1)
                let old = arch.plan(city:id,era:era,modern:false,capital:false,waterfront:true,
                                    alternate:s.alternateWard,small:true)
                shoreline.append(Town(style:site.style,at:s.anchor,before:old.centre ?? original,after:centre))
                if kind == .lake {
                    precondition(old == p)
                    lakes += 1
                }
                if centre == Model.coastalDepot.id || centre == Model.riverArcade.id {
                    if centre == Model.coastalDepot.id {
                        precondition(kind == .sea)
                        depots.append(c.name)
                    } else {
                        precondition(kind == .river)
                        galleries.append(c.name)
                    }
                    let q = s.quarterTurn, mirror: Float = (s.variation & 4) == 0 ? 1 : -1
                    for v in Arch.mesh(centre,detail:true) where v.paint.w == 0 {
                        let x = v.site.x*mirror, y = v.site.y
                        let at = s.center+SIMD2(x*q.x-y*q.y,x*q.y+y*q.x)*s.factor
                        precondition(s.contains(at) && map.isLand(pick.cell(atX:at.x,y:at.y)!), "Offsite \(c.name)")
                    }
                    if let mid = item(11) {
                        precondition(mid.frontageKind == kind && plan(mid) == p && mid.center == s.center)
                    }
                    if s.displayOnly { precondition(lanes == 0) }
                }
            }
            if ward == Model.walledMarket.id, let roads = layout.roads {
                walls += 1
                let drawn = SettlementRoutes([s],roads:roads)
                var expected = Set<Int>(), found = Set<Int>()
                for lane in live {
                    var data = [Float]()
                    lane.appendMesh(to:&data)
                    if !data.isEmpty {
                        expected.insert(Int(lane.gate.rawValue)-1)
                        roadsAtWalls += 1
                    }
                }
                drawn.marketEntrances(at:s) { side,axis in
                    precondition(found.insert(side).inserted)
                    let end = s.center + SIMD2(-axis.y,axis.x) * (4.16*s.factor)
                    precondition(live.contains { Int($0.gate.rawValue) == side+1 && $0.points.last == end })
                    let mirror: Float = s.variation & 4 == 0 ? 1 : -1
                    for v in gatehouse {
                        let x = v.site.x*mirror, y = v.site.y
                        let at = s.center + SIMD2(x*axis.x-y*axis.y,x*axis.y+y*axis.x)*s.factor
                        let cell = pick.cell(atX:at.x,y:at.y)!
                        precondition(map.isLand(cell), "Wet gate \(c.name)")
                    }
                }
                precondition(found == expected)
                if !found.isEmpty { served += 1 }
                entrances += found.count
                directions.formUnion(found)
                var stale = s
                stale.displayOnly = true
                drawn.marketEntrances(at:stale) { _,_ in preconditionFailure("Obsolete gate") }
            }
            if s.shape != 3, s.frontageDirection == nil, let front = s.mainStreet {
                precondition(SIMD2(-s.quarterTurn.y,s.quarterTurn.x) == front)
                let gate = s.center + front * ((s.medium ? 4.16 : 2.96) * s.factor)
                precondition(live.contains { $0.points.last == gate }, "Unserved front \(c.name)")
                if let far = item(13) { precondition(far.quarterTurn == s.quarterTurn) }
                streetFaces += 1
            }
            if modern, ["上海","香港","南京","广州"].contains(c.name) {
                let expected: [String:Model] = ["上海":.bund,"香港":.victoria,"南京":.republican,"广州":.arcade]
                precondition(centre == expected[c.name]?.id)
                if c.name == "上海" || c.name == "香港" {
                    precondition(ward == (c.name == "上海" ? Model.shikumen.id : Model.hillside.id))
                    precondition(s.detailed && s.factor > 0.45 && s.medium)
                    precondition(state.ports?.contains(where: { $0.province == c.province }) == true)
                    let mid = item(13)!
                    precondition(plan(mid) == p && !mid.detailed && mid.center == s.center && mid.anchor == s.anchor)
                    let lens = MapCamera(centerX:Double(c.x),centerY:Double(c.y),scale:34).oriented(heading:0.13,pitch:0.61)
                    let second = secondLayout.visible(camera:lens,viewport:(428,926),modern:true,capitals:caps,previous:[])
                    precondition(second.first(where: { $0.city == id }) == s)
                    let q = s.quarterTurn, mirror: Float = (s.variation & 4) == 0 ? 1 : -1
                    for face in [centre,ward] {
                        for v in Arch.mesh(face,detail:true) where v.paint.w == 0 {
                            let x = v.site.x*mirror, y = v.site.y
                            let location = s.center+SIMD2(x*q.x-y*q.y,x*q.y+y*q.x)*s.factor
                            precondition(s.contains(location), "Model outside hit area \(c.name)")
                            let cell = pick.cell(atX:location.x,y:location.y)!
                            precondition(map.isLand(cell) && map.province[cell] == c.province, "Wet building \(c.name)")
                        }
                    }
                }
                matched.insert(c.name)
                print(c.name,c.id,"centre",centre,"ward",ward,"scale",s.factor,"bank",s.bank != nil,"lanes",lanes)
            }
            rows.append("\(c.id)\t\(c.name)\t\(site.style)\t\(era)\t\(s.bank != nil)\t\(site.junction)\t\(site.populated)\t\(site.reserves)\t\(centre)\t\(ward)\t\(s.factor)\t\(s.detailed)\t\(s.grade)\t\(s.anchor)\t\(s.center)\t\(lanes)")
            total += 1
        }
        if modern { precondition(matched.count == 4) } else { precondition(capitals > 0) }
        precondition(modern ? walls == 0 : (served > 0 && directions.count == 4))
        print("Market walls",walls,"served",served,"drawn roads",roadsAtWalls,"distinct gatehouses",entrances)
        precondition(streetFaces > 0)
        precondition(!smallTowns.isEmpty)
        compare(samples)
        if modern {
            precondition(stepped > 0 && yards > 0)
            compare(inland,label:"Modern inland centres")
            print("Hillside markets",stepped,"merchant yards",yards)
        } else {
            compare(shoreline,label:"Waterfront small towns")
            print("Coastal depots",depots.count,depots,"river galleries",galleries.count,galleries,"lakes retained",lakes)
            precondition(!depots.isEmpty && !galleries.isEmpty && lakes > 0)
        }
        print("Small towns without an outer ward:",smallTowns)
        print("Archive:",era,"total",total,"palaces",capitals,"road-facing",streetFaces,"new meshes",faces.sorted(),"index ms",indexMS)
        let file = out.appendingPathComponent(modern ? "cities-1931.tsv" : "cities-tang.tsv")
        try rows.joined(separator:"\n").write(to:file,atomically:true,encoding:.utf8)
    }

    static func main() throws {
        selectors()
        let gate = Arch.marketGate()
        precondition(!gate.isEmpty && gate.count <= 540 && gate.count.isMultiple(of:3))
        for i in stride(from:0,to:gate.count,by:3) {
            let tri = gate[i...i+2]
            precondition(tri.allSatisfy { abs($0.site.x) <= 0.75 && (3.60...4.161).contains($0.site.y) })
            if tri.first!.paint.w == 0, tri.contains(where: { $0.site.z < 0.45 }) {
                precondition(tri.allSatisfy { $0.site.x > 0.36 } || tri.allSatisfy { $0.site.x < -0.36 })
            }
        }
        print("Shared gate triangles",gate.count/3,"bytes",gate.count*MemoryLayout<V>.stride)
        var rows = ["shape\tscene\tmiddleTri\tnearTri\tbytes"]
        var profiles = Set<[UInt8]>(), count = 0
        for model in Model.allCases {
            let mid = Arch.mesh(model.id,detail:false), near = Arch.mesh(model.id,detail:true)
            let middleProfile = inspect(model,mid), nearProfile = inspect(model,near)
            precondition(profiles.insert(middleProfile).inserted, "Duplicate silhouette \(model)")
            precondition(near.count > mid.count && nearProfile.contains(where:{$0>0}))
            let bytes = (mid.count+near.count)*MemoryLayout<V>.stride
            if model == .courtLane || model == .marketLane || model == .modernMews
                || model == .coastalDepot || model == .riverArcade {
                precondition(mid.count/3 <= 500 && near.count/3 <= 1250)
            }
            rows.append("\(model.id)\t\(model.caption)\t\(mid.count/3)\t\(near.count/3)\t\(bytes)")
            count += bytes
        }
        print("Distinct roof profiles:",profiles.count,"raw vertex bytes (both levels):",count)
        for high in [false,true] {
            for id in 0..<SettlementArt.count {
                let original = SettlementArt.mesh(id,detail:high)
                let amended = Arch.mesh(id,detail:high)
                precondition(amended.count == original.count || (id == 3 && amended.count > original.count))
                precondition(zip(original,amended).allSatisfy { $0.site == $1.site && $0.paint == $1.paint })
            }
        }
        print("Preserved all",SettlementArt.count,"old meshes and added palace tread details")
        let args = CommandLine.arguments
        guard args.count == 5 else { return }
        let base = URL(fileURLWithPath:args[1]), out = URL(fileURLWithPath:args[4])
        try rows.joined(separator:"\n").write(to:out.appendingPathComponent("model-catalog.tsv"),atomically:true,encoding:.utf8)
        func read(_ file:String) throws -> Data { try Data(contentsOf:base.appendingPathComponent(file)) }
        try NativeEngine.loadCatalogs(traits:read("Catalog/traits.json"),nobleCultures:read("Catalog/noble-cultures.json"),cultures:read("World/cultures.json"))
        let opening = try WorldMap.load(directory:base.appendingPathComponent("World"))
        let real = Arch.Index(map:opening,styles:SettlementLayout.openingStyles(opening))
        let urban = real.sites.filter { $0.populated }.count
        let reserve = real.sites.filter { $0.reserves }.count
        precondition(urban > 0 && reserve > 0 && urban < real.sites.count && reserve < real.sites.count)
        print("Bundled economic map:",real.sites.count,"population group",urban,"grain group",reserve)
        try archive(args[2],modern:true,out:out)
        try archive(args[3],modern:false,out:out)
    }
}
