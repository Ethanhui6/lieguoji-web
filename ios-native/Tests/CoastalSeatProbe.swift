import Foundation
@testable import LieguojiCore

/// Read-only check on the Sui/Tang day-34 archive. The simulation has a
/// valid land target at each of these city coordinates, the view has water.
@main enum CoastalSeatProbe {
    typealias P = SIMD2<Float>
    static func main() throws {
        precondition(CommandLine.arguments.count == 3, "CoastalSeatProbe Resources capital-34.lgj")
        let base = URL(fileURLWithPath: CommandLine.arguments[1])
        let archive = URL(fileURLWithPath: CommandLine.arguments[2])
        func read(_ s: String) throws -> Data { try Data(contentsOf:base.appendingPathComponent(s)) }
        try NativeEngine.loadCatalogs(traits:read("Catalog/traits.json"), nobleCultures:read("Catalog/noble-cultures.json"),
                                      cultures:read("World/cultures.json"))
        let engine = try NativeEngine(world:Data(contentsOf:archive),requirePlayableMap:true)
        engine.enableAppRules()
        let map = engine.directMap!, picker = CellPicker(map:map)
        let before = engine.run.armyPositions.json
        let sample = [190,229,238,268,303,306,322,330,380,401,446]
        let layout = SettlementLayout(map,picker:picker)
        let roads = layout.roads!
        var capitals: [Int:Bool] = [:]
        for n in map.meta.nations { capitals[n.capital] = n.culture == "chinese" }
        var unsupported = map
        unsupported.cityRoads = []
        let fallback = SettlementLayout(unsupported, picker:picker)
        var count = 0, samples = 0
        for i in sample {
            let c = map.meta.cities[i], p = P(c.x,c.y)
            let original = picker.cell(atX:p.x,y:p.y)!
            let wet = !map.isLand(original)
            precondition(wet)
            let inbound = roads.links[i] ?? []
            precondition(inbound.allSatisfy { $0.end == p })
            // The water-aware graph rejects both old approaches into Lake
            // Tai. Without a real approach, Huzhou must keep its emblem only.
            if inbound.isEmpty {
                precondition(i == 190 && InlandWater.lakeCells(map).contains(original))
                precondition(layout.lakeCenters[p] == nil)
            }
            let cam = MapCamera(centerX:Double(c.x),centerY:Double(c.y),scale:34)
            let viewport = (width:428.0,height:926.0)
            var found = 0
            for k in 0..<8 {
                let lens = cam.oriented(heading:Double(k)*Double.pi/4,pitch:38*Double.pi/180)
                let sites = layout.visible(camera:lens,viewport:viewport,modern:false,capitals:capitals,previous:[])
                if inbound.isEmpty {
                    precondition(!sites.contains { $0.city == i })
                    continue
                }
                guard let item = sites.first(where:{$0.city == i}) else { continue }
                precondition(item.displayOnly && item.anchor == p && item.province == c.province)
                precondition(item.contains(item.center))
                if item.contains(p) {
                    // Only a visible pier can be picked on the water side.
                    guard let bank = item.bank, bank.sea else { preconditionFailure("Wet body") }
                    let v = p - bank.point
                    precondition(v.x * bank.outward.x + v.y * bank.outward.y >= 0)
                }
                precondition(inbound.allSatisfy { roads.lane($0,site:item) == nil })
                for travel in ["moving","arrived"] {
                    let march = SettlementMarch.project(previous:nil, sites:[c.province:item],
                        nation:0, province:c.province, gate:.north, travel:travel, raw:p, waypoints:[],
                        closingTail:false, now:1, playing:true, reduced:false)
                    precondition(march == nil)
                }
                let land = picker.cell(atX:item.center.x,y:item.center.y)!
                precondition(map.isLand(land) && Int(map.province[land]) == c.province)
                for a in -5...5 {
                    for b in -5...5 {
                        let q = item.center + item.half * P(Float(a)/5,Float(b)/5)
                        precondition(map.isLand(picker.cell(atX:q.x,y:q.y)!))
                        samples += 1
                    }
                }
                found += 1
                if i == 190 { precondition(item.bank?.lake == true) }
                if i == 303 { precondition(land == 5385) } // nearer shore belongs to 314
                if k == 0 { print(i,c.name,original,"->",land,item.center,item.factor) }
                precondition(!fallback.visible(camera:lens,viewport:viewport,modern:false,capitals:capitals,previous:[]).contains{$0.city == i})
            }
            precondition(found == (inbound.isEmpty ? 0 : 8), "Missing coast model \(i)")
            count += found
        }
        print("views",count,"ground",samples)
        // A world-space move of the display centre must keep the actual
        // court, gate and quay foundations inside the province at every
        // camera heading, without rewriting the old road graph.
        var samplesInProvince = 0
        let compact: Set<Int> = [19,22,23,30,37,135,145,200]
        let formerlyConnected: [Int:[CityGate]] = [
            135:[.south,.north], 200:[.west,.north,.south],
            19:[.south,.east], 23:[.south,.west,.north], 145:[.south,.west,.north],
            22:[.west,.south,.east], 30:[.south,.north,.east], 37:[.west,.north,.east],
            128:[.south,.east], 198:[.east,.south,.north], 281:[.east,.west], 303:[]
        ]
        for i in formerlyConnected.keys.sorted() {
            let city = map.meta.cities[i], anchor = P(city.x,city.y)
            let links = roads.links[i]!
            precondition(links.allSatisfy { $0.end == anchor && $0.province == city.province })
            func check(_ point: P) {
                guard let cell = picker.cell(atX:point.x,y:point.y) else { preconditionFailure("Outside world") }
                precondition(map.isLand(cell) && Int(map.province[cell]) == city.province,
                             "Foreign foundation, city \(i) at \(point)")
                samplesInProvince += 1
            }
            var reference: P?
            for zoom in [13.0,23.0,34.0] {
                let cam = MapCamera(centerX:Double(city.x),centerY:Double(city.y),scale:zoom)
                for k in 0..<8 {
                    let lens = cam.oriented(heading:Double(k)*Double.pi/4,pitch:0.61)
                    let views = layout.visible(camera:lens,viewport:(428,926),modern:false,capitals:capitals,previous:[])
                    guard let view = views.first(where:{ $0.city == i }) else { preconditionFailure("Lost seat \(i)") }
                    precondition(view.anchor == anchor && view.province == city.province && view.contains(view.center))
                    if let reference { precondition(reference == view.center) } else { reference = view.center }
                    if zoom == 34 && !compact.contains(i) { precondition(view.detailed) }
                    let lanes = links.compactMap { roads.lane($0,site:view) }
                    let gates = lanes.map { $0.gate }
                    precondition(formerlyConnected[i]!.allSatisfy { gates.contains($0) })
                    if compact.contains(i) {
                        precondition(!view.medium && !view.displayOnly && view.center != view.anchor)
                        if i == 135 || i == 200 {
                            let d = view.center-anchor
                            precondition(hypot(d.x,d.y) <= 5.6 && view.bank == nil)
                            precondition(roads.drySetback(from:anchor,to:view.center))
                        }
                        // Yuezhou originally had two usable land gates. Its
                        // third graph edge did not provide a safe approach.
                        if i == 19 { precondition(lanes.count >= 2 && view.bank == nil) }
                        else { precondition(links.count == lanes.count) }
                    } else if i == 303 {
                        guard let shore = view.bank else { preconditionFailure("Lost quay") }
                        precondition(view.displayOnly && lanes.isEmpty && shore.sea && !shore.lake)
                        let n = shore.outward, t = P(n.y,-n.x)
                        for j in -12...12 {
                            let x = Float(j)/12 * 1.62
                            for y: Float in [0.02,0.56,1.12] {
                                check(shore.point + (t*x - n*y)*view.factor)
                            }
                        }
                        let tip = shore.point + n * view.factor
                        precondition(!map.isLand(picker.cell(atX:tip.x,y:tip.y)!))
                    } else {
                        precondition(view.shape == 3 && !view.displayOnly)
                        check(view.center + P(0,3.97) * view.factor)
                    }
                    for a in -6...6 {
                        for b in -6...6 {
                            check(view.center + view.half * P(Float(a)/6,Float(b)/6))
                        }
                    }
                }
            }
        }
        print("Province footprint samples",samplesInProvince)

        // Opposite banks, foreign province and missing dry anchor support.
        func hidden(_ test:WorldMap) -> Bool {
            let c = test.meta.cities[190]
            let lens = MapCamera(centerX:Double(c.x),centerY:Double(c.y),scale:34)
                .oriented(heading:0,pitch:38*Double.pi/180)
            let view = SettlementLayout(test).visible(camera:lens,viewport:(428,926),modern:false,
                                                      capitals:capitals,previous:[])
            return !view.contains { $0.city == 190 }
        }
        var split = map
        split.province[10085] = 190
        precondition(hidden(split))
        var foreign = map
        foreign.province[10271] = 218
        precondition(hidden(foreign))
        precondition(engine.run.armyPositions.json == before)
    }
}
