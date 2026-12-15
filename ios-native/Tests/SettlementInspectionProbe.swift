import Foundation
import LieguojiCore

/// Build with the six Render sources used by SettlementRoadProbe. Pass Resources and,
/// optionally, official scenario IDs with HistoricalAtlas/Coasts next to the executable.
@main enum SettlementInspectionProbe {
    typealias Point = SIMD2<Float>
    typealias Inspection = SettlementLayout.Inspection

    static func verify(_ map: WorldMap, id: String, modern: Bool) {
        let picker = CellPicker(map: map)
        let layout = SettlementLayout(map, picker: picker)
        var capitals: [Int: Bool] = [:]
        for nation in map.meta.nations { capitals[nation.capital] = nation.culture == "chinese" }
        var models = 0, missing = 0, sea = 0, lake = 0, river = 0, checks = 0, water = 0
        var wetSites = 0, dryPierTips = 0
        var checkedOpposite = false
        let size = (width: 428.0, height: 926.0)
        let targets = Set(["武汉","上海","香港","新加坡","威尼斯","伊斯坦布尔","温州","湖州"])
        for (index, city) in map.meta.cities.enumerated() {
            let base = MapCamera(centerX: Double(city.x), centerY: Double(city.y), scale: 34)
            for turn in 0..<8 {
                let lens = base.oriented(heading: Double(turn) * .pi / 4, pitch: 0.61)
                let visible = layout.visible(camera: lens, viewport: size, modern: modern, capitals: capitals, previous: [])
                guard let site = visible.first(where: { $0.city == index }) else {
                    if turn == 0 {
                        missing += 1
                        print(id, "noModel", city.name, index)
                    }
                    break
                }
                let frame = Inspection(camera: lens, sites: visible)
                precondition(site.anchor == Point(city.x, city.y) && site.province == city.province)
                func check(_ p: Point, z: Float = 0) {
                    let screen = lens.toScreen(x: Double(p.x), y: Double(p.y), viewport: size)
                    let ground = lens.toWorld(x: screen.x, y: screen.y - Double(z) * lens.basis.w * lens.scale, viewport: size)
                    let raw = Point(Float(ground.x), Float(ground.y))
                    let land = picker.cell(atX: raw.x, y: raw.y).flatMap { map.isLand($0) ? Int(map.province[$0]) : nil }
                    let tap = frame.cityProvince(at: raw, map: map, landProvince: land)
                    let press = frame.pressProvince(at: raw, map: map, picker: picker)
                    precondition(tap == city.province && press == tap, "\(id) \(city.name) \(turn) \(raw) \(land as Any) \(tap as Any) \(press as Any)")
                    checks += 1
                }
                check(site.center)
                if turn == 0 {
                    models += 1
                    let dry = picker.cell(atX: site.center.x, y: site.center.y).map { map.isLand($0) } == true
                    if !dry { wetSites += 1 }
                    if targets.contains(city.name) {
                        let tipWet = site.bank.flatMap { bank -> Bool? in
                            guard bank.sea else { return nil }
                            let tip = bank.point + bank.outward * (1.05*site.factor*bank.quayScale)
                            return picker.cell(atX: tip.x, y: tip.y).map { !map.isLand($0) }
                        }
                        print(id, city.name, site.bank?.shore as Any, "dry", dry, "tipWet", tipWet as Any,
                              "displayOnly", site.displayOnly)
                    }
                }
                if site.shape == 3 {
                    for gate in [Point(0,3.94),Point(0,-3.94),Point(4.36,0.41),Point(-4.36,0.41)] {
                        let offset = gate * site.factor
                        check(site.center + offset, z: offset.x * site.grade.x + offset.y * site.grade.y)
                    }
                }
                guard let bank = site.bank else { continue }
                if turn == 0 {
                    switch bank.shore {
                    case .sea: sea += 1
                    case .lake: lake += 1
                    case .river: river += 1
                    }
                }
                let scale = site.factor * bank.quayScale, n = bank.outward
                let path = site.quayWalk(to: bank)
                let points = [path.start, path.near, path.mid, path.far, path.end]
                for (a,b) in zip(points,points.dropFirst()) where hypot(a.x-b.x,a.y-b.y) > 0.001 {
                    check((a+b)*0.5, z: 0.012*scale)
                }
                check(bank.point - n * (0.65*scale), z: 0.12*scale)
                guard bank.sea else { continue }
                let tip = bank.point + n * (1.05*scale)
                check(tip, z: 0.12*scale)
                guard turn == 0 else { continue }
                if picker.cell(atX: tip.x, y: tip.y).map({ map.isLand($0) }) != false {
                    dryPierTips += 1
                    print(id, "dryPier", city.name, index)
                }
                // Keep the exact rendered pier and picker. On a copy only, make the tip's
                // underlying wet face the opposite shore, then an unclaimed dry face.
                if !checkedOpposite, let cell = picker.cell(atX: tip.x, y: tip.y), !map.isLand(cell),
                   let other = map.meta.provinces.indices.first(where: { $0 != city.province }) {
                    var opposite = map
                    opposite.elevation[cell] = WorldMap.seaLevel
                    for ground in [other, -1] {
                        opposite.province[cell] = Int32(ground)
                        precondition(frame.cityProvince(at: tip, map: opposite, landProvince: ground) == nil)
                        precondition(frame.pressProvince(at: tip, map: opposite, picker: picker) == (ground < 0 ? nil : ground))
                    }
                    checkedOpposite = true
                }
                let empty = bank.point + n * (2.5*scale)
                if let cell = picker.cell(atX: empty.x, y: empty.y), !map.isLand(cell) {
                    precondition(frame.cityProvince(at: empty, map: map) == nil)
                    precondition(frame.pressProvince(at: empty, map: map, picker: picker) == nil)
                    water += 1
                }
            }
        }
        precondition(models > 0 && checks >= 8 * models && wetSites == 0 && dryPierTips == 0)
        if id == "World" { precondition(checkedOpposite && water > 0) }
        print("PASS", id, "models", models, "noModel", missing, "sea", sea, "lake", lake, "river", river,
              "tap+hold", checks, "emptyWater", water, "oppositeFixture", checkedOpposite)
    }

    static func main() throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let world = root.appendingPathComponent("World")
        verify(try WorldMap.load(directory: world), id: "World", modern: false)
        let ids = Set(CommandLine.arguments.dropFirst(2))
        guard !ids.isEmpty else { return }
        let atlas = root.appendingPathComponent("HistoricalAtlas")
        ContentPackRuntime.registerDirectory(root.appendingPathComponent("ContentPacks"))
        HistoricalBasemaps.registerDefaultAtlasDirectory(atlas)
        HistoricalBasemaps.loadAtlasDirectory(atlas)
        _ = AdminContourAtlas.register(url: atlas.appendingPathComponent("admin_atlas_v1.lga1"))
        func read(_ name: String) throws -> Data { try Data(contentsOf: root.appendingPathComponent(name)) }
        try NativeEngine.loadCatalogs(traits: read("Catalog/traits.json"), nobleCultures: read("Catalog/noble-cultures.json"),
                                      cultures: read("World/cultures.json"))
        try OpeningGovernment.loadResources(read("Catalog/biome-resources.json"))
        let loaded = try MeshCatalog.loadInputs(tier: .standard20K, hotPackRoot: nil, bundleWorldURL: world)
        let scenarios = HistoricalScenarios.allScenarios.filter { ids.contains($0.id) }
        precondition(scenarios.count == ids.count)
        for sc in scenarios {
            var options = NativeCreation.Options(seed: "real-\(sc.id)", template: "continents", count: sc.nations.count,
                                                 cityCount: sc.provinceCount, relations: "historical")
            options.historicalScenario = sc
            options.historicalRoute = "historical"
            let built = try NativeCreation.generate(options, inputs: loaded.inputs, worldId: sc.id, runId: "regional",
                                                    deferStaticsEncoding: true)
            // The host installs approach roads on the engine map, not the raw creation output.
            let engine: NativeEngine
            if let ready = built.prebuiltEngine {
                try ready.reinstallGlobals()
                engine = ready
            } else {
                engine = try NativeEngine(created: built)
            }
            guard let map = engine.directMap, map.meta.regionalMapRegion == sc.region,
                  !map.cityRoads.isEmpty else { fatalError("No regional map or approach graph: \(sc.id)") }
            verify(map, id: sc.id, modern: sc.year >= 1900)
        }
    }
}
