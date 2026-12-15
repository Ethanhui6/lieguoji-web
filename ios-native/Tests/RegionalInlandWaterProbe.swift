import Foundation
@testable import LieguojiCore

/// Compile with an enable-testing Core and the same six Render sources as
/// SettlementInspectionProbe. Pass ios-native/Resources as the first argument.
/// Place HistoricalAtlas/Coasts next to the executable, as in the app bundle.
@main enum RegionalInlandWaterProbe {
    static func main() throws {
        let resources = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let atlas = resources.appendingPathComponent("HistoricalAtlas")
        let world = resources.appendingPathComponent("World")
        ContentPackRuntime.registerDirectory(resources.appendingPathComponent("ContentPacks"))
        HistoricalBasemaps.registerDefaultAtlasDirectory(atlas)
        HistoricalBasemaps.loadAtlasDirectory(atlas)
        _ = AdminContourAtlas.register(url: atlas.appendingPathComponent("admin_atlas_v1.lga1"))
        func read(_ name: String) throws -> Data { try Data(contentsOf: resources.appendingPathComponent(name)) }
        try NativeEngine.loadCatalogs(traits: read("Catalog/traits.json"), nobleCultures: read("Catalog/noble-cultures.json"),
                                      cultures: read("World/cultures.json"))
        try OpeningGovernment.loadResources(read("Catalog/biome-resources.json"))
        let loaded = try MeshCatalog.loadInputs(tier: .standard20K, hotPackRoot: nil, bundleWorldURL: world)
        let id = "ww2_europe_1939"
        guard let scenario = HistoricalScenarios.scenario(id: id),
              let coast = RegionalCoastline.load(region: .europe, atlas: atlas) else { fatalError("Missing European data") }
        var options = NativeCreation.Options(seed: "real-" + id, template: "continents", count: scenario.nations.count,
                                             cityCount: scenario.provinceCount, relations: "historical")
        options.historicalScenario = scenario
        options.historicalRoute = "historical"
        let built = try NativeCreation.generate(options, inputs: loaded.inputs, worldId: id, runId: "regional",
                                                deferStaticsEncoding: true)
        let engine: NativeEngine
        if let ready = built.prebuiltEngine {
            try ready.reinstallGlobals()
            engine = ready
        } else {
            engine = try NativeEngine(created: built)
        }
        guard let map = engine.directMap, map.meta.regionalMapRegion == .europe else { fatalError("Missing map projection") }

        let topology = InlandWater.lakeCells(map)
        let display = InlandWater.displayLakeCells(map, atlas: atlas)
        let enclosed = Set(topology), retained = Set(display)
        let marine = enclosed.subtracting(retained)
        precondition(!marine.isEmpty && !retained.isEmpty && retained.isSubset(of: enclosed))
        precondition(InlandWater.displayLakeCells(map) == display)
        precondition(InlandWater.displayLakeCells(map, atlas: nil) == topology)
        precondition(InlandWater.displayLakeCells(map, atlas: world) == topology)
        precondition(InlandWater.mask(map) == InlandWater.mask(map, cells: display))

        func surface(_ i: Int) -> RegionalCoastline.Surface? {
            let ll = coast.projection.coordinates(x: Double(map.sites[2*i]), y: Double(map.sites[2*i+1]),
                                                  width: Double(map.width), height: Double(map.height))
            return ll.flatMap { coast.surface(lon: $0.lon, lat: $0.lat) }
        }
        precondition(marine == enclosed.filter { surface($0) == .sea })
        let confirmedLakes = enclosed.filter { surface($0) == .lake }
        precondition(!confirmedLakes.isEmpty && confirmedLakes == retained)

        // The 20K mesh merges a lagoon near 19.87 E, 54.59 N with the Baltic.
        // Keep the source lake and sea on opposite sides of that shared edge.
        var balticBoundary = false
        var mixed: (Int, Int)?
        for edge in map.edges {
            let a = Int(edge.a), b = Int(edge.b)
            if (marine.contains(a) && retained.contains(b)) || (marine.contains(b) && retained.contains(a)) {
                let i = retained.contains(a) ? a : b
                if let ll = coast.projection.coordinates(x: Double(map.sites[2*i]), y: Double(map.sites[2*i+1]),
                                                         width: Double(map.width), height: Double(map.height)),
                   abs(ll.lon - 19.87) < 0.1 && abs(ll.lat - 54.59) < 0.1 {
                    balticBoundary = true
                }
            }
            if mixed == nil, marine.contains(a), map.isLand(b), surface(b) == .land { mixed = (a,b) }
        }
        precondition(balticBoundary)
        // A neighbouring land sample made wet in a private copy instead
        // signals an uncertain component. Keep both cells unchanged.
        guard let (a,b) = mixed else { fatalError("No enclosed coastal pair") }
        var copy = map
        copy.elevation = [Int16](repeating: 42, count: map.cellCount)
        copy.elevation[a] = 12
        copy.elevation[b] = 12
        precondition(Set(InlandWater.displayLakeCells(copy, atlas: atlas)) == [a,b])

        // Strip only the projection marker. Both maps must still produce
        // byte-identical barriers, including the originally enclosed sea.
        var legacy = map
        var meta = try JSONSerialization.jsonObject(with: JSONEncoder().encode(map.meta)) as! [String: Any]
        var source = map.meta.source ?? [:]
        source.removeValue(forKey: "regionalMapV1")
        meta["source"] = source
        legacy.meta = try JSONDecoder().decode(WorldMeta.self, from: JSONSerialization.data(withJSONObject: meta))
        precondition(legacy.meta.regionalMapRegion == nil)
        precondition(InlandWater.displayLakeCells(legacy, atlas: atlas) == topology)
        precondition(InlandWater.mask(legacy) == InlandWater.mask(legacy, cells: topology))
        let barrier = LakeBarrier(map).encoded
        precondition(barrier != nil && barrier == LakeBarrier(legacy).encoded)
        precondition(InlandWater.lakeCells(map) == topology)

        guard let index = map.meta.cities.firstIndex(where: { $0.name == "伊斯坦布尔" }) else { fatalError("Missing Istanbul") }
        let city = map.meta.cities[index]
        let picker = CellPicker(map: map)
        let layout = SettlementLayout(map, picker: picker)
        let lens = MapCamera(centerX: Double(city.x), centerY: Double(city.y), scale: 34).oriented(heading: 0, pitch: 0.61)
        var capitals: [Int: Bool] = [:]
        for nation in map.meta.nations { capitals[nation.capital] = nation.culture == "chinese" }
        let visible = layout.visible(camera: lens, viewport: (428,926), modern: true, capitals: capitals, previous: [])
        guard let bank = visible.first(where: { $0.city == index })?.bank else { fatalError("No Istanbul waterfront") }
        let wet = bank.point + bank.outward * 0.05
        guard let cell = picker.cell(atX: wet.x, y: wet.y), marine.contains(cell),
              bank.sea && !bank.lake else { fatalError("Istanbul waterfront did not use the verified sea") }
        print("PASS", id, "Istanbul", cell, bank.shore, "enclosed", enclosed.count,
              "marine", marine.count, "display lakes", retained.count, "atlas lakes", confirmedLakes.count,
              "Baltic lagoon preserved, mixed land pair and missing atlas retained, legacy barrier identical")
    }
}
