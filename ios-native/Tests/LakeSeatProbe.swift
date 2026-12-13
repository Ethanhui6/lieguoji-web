import Foundation
@testable import LieguojiCore

/// Paired 20K china_1931 archives, generated before and after the placement
/// correction with seed S02-433-china-1931. Exercise the real V4 read path.
@main enum LakeSeatProbe {
    private typealias P = SIMD2<Float>
    private static let inland: Set<Int> = [79, 81, 91, 415, 491]
    private static let ports: Set<Int> = [150, 234]

    private struct Snapshot: Equatable {
        let anchors: [P]
        let display: [P: P]
        let targets: [String]
        let sites: [SettlementLayout.Instance]
        let links: [String]
    }

    static func main() throws {
        let args = CommandLine.arguments
        precondition(args.count == 4, "LakeSeatProbe Resources china-1931-old.lgj china_1931-new.lgj")
        let resources = URL(fileURLWithPath: args[1])
        func read(_ path: String) throws -> Data { try Data(contentsOf: resources.appendingPathComponent(path)) }
        try NativeEngine.loadCatalogs(traits: read("Catalog/traits.json"), nobleCultures: read("Catalog/noble-cultures.json"),
                                      cultures: read("World/cultures.json"))
        var previous: (WorldMap, Snapshot)?
        for file in args.dropFirst(2) {
            let legacy = previous == nil
            let engine = try NativeEngine(world: Data(contentsOf: URL(fileURLWithPath:file)), requirePlayableMap:true)
            engine.enableAppRules()
            let map = engine.directMap!
            let snap = measure(engine, legacy:legacy)
            if let (old, before) = previous {
                precondition(old.elevation == map.elevation && old.province == map.province)
                precondition(old.rivers == map.rivers && old.edges == map.edges)
                precondition(before.targets == snap.targets && before.links == snap.links)
                for (i, city) in map.meta.cities.enumerated() {
                    let original = old.meta.cities[i]
                    precondition(original.id == city.id && original.name == city.name && original.province == city.province)
                    precondition((snap.anchors[i] != before.anchors[i]) == inland.contains(i))
                }
            } else {
                var unsupported = map
                unsupported.cityRoads = []
                let missing = SettlementLayout(unsupported)
                var foreign = map
                for i in foreign.province.indices where inland.contains(Int(foreign.province[i])) { foreign.province[i] = -1 }
                let rejected = SettlementLayout(foreign)
                for i in inland {
                    let anchor = snap.anchors[i]
                    precondition(missing.lakeCenters[anchor] == nil && rejected.lakeCenters[anchor] == nil)
                }
            }
            let archive = try engine.saveV4(title:"lake-shore-roundtrip",embedStatics:true).archive
            let restored = try NativeEngine(world:archive,requirePlayableMap:true)
            restored.enableAppRules()
            let check = measure(restored, legacy:legacy)
            precondition(snap == check, "Reopening changed the graph, location or display")
            previous = (map, snap)
        }
    }

    private static func measure(_ engine: NativeEngine, legacy: Bool) -> Snapshot {
        let map = engine.directMap!, picker = CellPicker(map:map), graph = engine.travelGraph!
        let armies = engine.run.armyPositions.json
        let lakes = Set(InlandWater.lakeCells(map))
        let water = RiverBankIndex(map.rivers)
        let layout = SettlementLayout(map, picker:picker), roads = layout.roads!
        let anchors = map.meta.cities.map { P($0.x,$0.y) }
        let targets = map.meta.provinces.indices.map { i in
            graph.targetCell(province:i).map { String(graph.ids[$0]) } ?? "none"
        }
        let links = map.cityRoads.map { "\($0.city) \($0.province) \($0.fromID) \($0.toID)" }.sorted()
        let wet = Set(anchors.indices.filter { i in
            lakes.contains(picker.cell(atX:anchors[i].x, y:anchors[i].y)!)
        })
        precondition(anchors.count == 560 && wet == (legacy ? inland : []))
        var flags = [Int:Bool]()
        for nation in map.meta.nations { flags[nation.capital] = nation.culture == "chinese" }
        var views = [SettlementLayout.Instance](), samples = 0
        for i in inland.union(ports).sorted() {
            let city = map.meta.cities[i], p = anchors[i]
            let camera = MapCamera(centerX:Double(p.x), centerY:Double(p.y), scale:34)
            let edges = roads.links[i]!
            precondition(edges.allSatisfy { $0.end == p })
            for k in 0..<8 {
                let lens = camera.oriented(heading:Double(k) * .pi / 4, pitch:0.61)
                let visible = layout.visible(camera:lens, viewport:(428,926), modern:true, capitals:flags, previous:[])
                guard let site = visible.first(where: { $0.city == i }) else { preconditionFailure("Missing city \(i)") }
                precondition(site.anchor == p && site.province == city.province && site.contains(site.center))
                precondition(site.displayOnly == wet.contains(i))
                precondition(layout.lakeCenters[p] == site.center)
                let land = picker.cell(atX:site.center.x, y:site.center.y)!
                precondition(Int(map.province[land]) == city.province)
                let lanes = edges.compactMap { roads.lane($0,site:site) }
                if site.displayOnly { precondition(lanes.isEmpty) }
                if ports.contains(i) {
                    precondition(site.medium && site.bank?.sea == true && site.bank?.lake == false && !lanes.isEmpty)
                    for lane in lanes {
                        let v = (lane.road.crossing == p ? lane.road.start : lane.road.crossing) - p
                        let gate: CityGate = abs(v.x) > abs(v.y) ? (v.x > 0 ? .east : .west) : (v.y > 0 ? .south : .north)
                        precondition(lane.gate == gate && lane.points.first == lane.road.start)
                    }
                }
                for a in -4...4 {
                    for b in -4...4 {
                        let q = site.center + site.half * P(Float(a)/4, Float(b)/4)
                        precondition(map.isLand(picker.cell(atX:q.x, y:q.y)!))
                        precondition(water.nearest(to:q,within:0.0001) == nil)
                        samples += 1
                    }
                }
                views.append(site)
            }
        }
        precondition(engine.run.armyPositions.json == armies)
        print("lake anchors",wet.sorted(),"views",views.count,"dry samples",samples,"targets",targets.count,"links",links.count)
        return Snapshot(anchors:anchors,display:layout.lakeCenters,targets:targets,sites:views,links:links)
    }
}
