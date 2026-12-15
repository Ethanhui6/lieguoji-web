// Run beside a copy of HistoricalAtlas/Coasts with the Resources directory
// and optional official scenario IDs. Exercise the same inputs as the app.
import Foundation
import LieguojiCore

@main enum RegionalCreationProbe {
    static func report(_ text: String) { FileHandle.standardOutput.write(Data((text + "\n").utf8)) }
    static func main() throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let atlas = root.appendingPathComponent("HistoricalAtlas")
        ContentPackRuntime.registerDirectory(root.appendingPathComponent("ContentPacks"))
        HistoricalBasemaps.registerDefaultAtlasDirectory(atlas)
        HistoricalBasemaps.loadAtlasDirectory(atlas)
        _ = AdminContourAtlas.register(url: atlas.appendingPathComponent("admin_atlas_v1.lga1"))
        func read(_ name: String) throws -> Data { try Data(contentsOf: root.appendingPathComponent(name)) }
        try NativeEngine.loadCatalogs(traits: read("Catalog/traits.json"),
                                      nobleCultures: read("Catalog/noble-cultures.json"), cultures: read("World/cultures.json"))
        try OpeningGovernment.loadResources(read("Catalog/biome-resources.json"))
        let pack = ProcessInfo.processInfo.environment["LGJ_CI_HOTPACK_ROOT"].map { URL(fileURLWithPath: $0, isDirectory: true) }
        let hdTier: MapResolutionTier = ProcessInfo.processInfo.environment["LGJ_PROBE_TIER"] == "60k" ? .high60K : .ultra120K
        let tier: MapResolutionTier = pack == nil ? .standard20K : hdTier
        if let pack { HistoricalBasemaps.loadAtlasDirectory(pack.appendingPathComponent("HDMeshes"), forTier: tier) }
        let loaded = try MeshCatalog.loadInputs(tier: tier, hotPackRoot: pack, bundleWorldURL: root.appendingPathComponent("World"))
        precondition(loaded.actualTier == tier)
        let inputs = loaded.inputs
        report("TIER \(tier.rawValue) points \(inputs.document.points.count)")
        let ids = Set(CommandLine.arguments.dropFirst(2))
        var total = 0, sites = 0
        for region in HistoricalRegion.allCases where region != .custom {
            let group = HistoricalScenarios.allScenarios.filter { $0.region == region && (ids.isEmpty || ids.contains($0.id)) }
            guard let first = group.first else { continue }
            let old = HistoricalBasemaps.generateHeights(region: region, document: inputs.document)
            let doc = inputs.document
            guard let coast = RegionalCoastline.map(for: first, atlas: atlas) else { fatalError("Missing atlas") }
            report("REGION \(region.rawValue)")
            for sc in group {
                guard let field = RegionalPlayfield.prepare(sc, document: doc) else {
                    fatalError("Put the HistoricalAtlas/Coasts folder beside the probe executable")
                }
                let raw = field.heights
                precondition(old.count == raw.count && raw.count == inputs.grid.points.count && raw != old)
                let mask = field.geography?.ownerMask
                var islandPins = 0
                for (i, pt) in doc.points.enumerated() {
                    let ll = field.projection.coordinates(x: pt.0, y: pt.1, width: doc.width, height: doc.height)
                    let ground = ll.flatMap { coast.surface(lon: $0.lon, lat: $0.lat) } == .land
                    if ground { precondition(raw[i] >= 20) }
                    if raw[i] >= 20 && !ground { islandPins += 1 }
                    if raw[i] < 20, let mask { precondition(mask[i] == -1) }
                }
                precondition(islandPins <= sc.nations.count + 2)
                var carved = raw.map(Int.init)
                field.withMap {
                    HistoricalGeography.carveRiverValleys(region: region, elevations: &carved, graph: inputs.grid)
                }
                report("GRID \(sc.id) owned \(mask?.filter { $0 >= 0 }.count ?? -1) pins \(islandPins)")
                var opt = NativeCreation.Options(seed: "real-\(sc.id)", template: "continents",
                                                 count: sc.nations.count, cityCount: sc.provinceCount, relations: "historical")
                opt.historicalScenario = sc
                opt.historicalRoute = "historical"
                report("START \(sc.id)")
                let built = try NativeCreation.generate(opt, inputs: inputs, worldId: sc.id, runId: "regional",
                                                        deferStaticsEncoding: true)
                let nations = built.run.world.nations.asArray, provinces = built.run.world.provinces.asArray
                let owners = Set(provinces.map { $0.controller.asString })
                let missing = nations.filter { !owners.contains($0.id.asString) }.map { $0.name.asString }
                report("BUILT \(sc.id) nations \(nations.count)/\(sc.nations.count) provinces \(provinces.count) without-control \(missing)")
                guard let map = built.directWorldMap else { fatalError("Missing live map \(sc.id)") }
                guard let bytes = built.rawMapBinary, let metadata = built.rawMapMeta else { fatalError("No encoded map") }
                let restored = try WorldMap(binary: bytes, meta: JSONDecoder().decode(WorldMeta.self, from: Data(metadata.json.utf8)))
                precondition(restored.meta.regionalMapRegion == region && map.meta.regionalMapRegion == region)
                precondition(restored.elevation == map.elevation && restored.province == map.province)
                precondition(map.elevation.indices.allSatisfy { restored.nation(ofCell: $0) == map.nation(ofCell: $0) })
                guard let graph = built.travelGraph, let start = graph.provinces.firstIndex(where: { $0 >= 0 }),
                      let end = graph.provinces.lastIndex(where: { $0 >= 0 && $0 != graph.provinces[start] }) else {
                    fatalError("Missing travel graph")
                }
                let route = graph.path(from: start, to: end, allowSea: true, canEnterProvince: { _ in true })
                report("ROUTE \(sc.id) nodes \(route?.nodes.count ?? 0)")
                let picker = CellPicker(map: restored)
                let capitals = map.meta.nations.map { map.meta.cities[$0.capital] }
                let missed = capitals.filter { city in
                    guard let hit = picker.cell(atX: city.x, y: city.y) else { return true }
                    return Int(restored.province[hit]) != city.province
                }
                report("PICK \(sc.id) missed \(missed.count) of \(capitals.count) \(missed.map(\.name))")
                precondition(missed.isEmpty, "A capital cannot be selected in its own province")
                let crossings = ["ww2_europe_1939": ("伦敦", "巴黎"), "sengoku_1560": ("清洲", "冈丰"),
                                 "modern_2025": ("华盛顿", "东京"), "pacific_1941": ("东京", "马尼拉")]
                if let (a, b) = crossings[sc.id] {
                    func node(_ name: String) -> Int? {
                        guard let i = sc.nations.firstIndex(where: { $0.capitalName == name }) else { return nil }
                        return graph.targetCell(province: capitals[i].province)
                    }
                    guard let from = node(a), let to = node(b) else { fatalError("Missing capital destination") }
                    let crossing = graph.path(from: from, to: to, allowSea: true, canEnterProvince: { _ in true })
                    precondition(crossing?.nodes.contains(where: { graph.isSea($0) }) == true, "Expected a sea crossing")
                    report("CROSS \(sc.id) \(a)-\(b) nodes \(crossing?.nodes.count ?? 0) sea \(crossing?.nodes.filter { graph.isSea($0) }.count ?? 0)")
                }
                let waterWithOwner = map.elevation.indices.filter { map.elevation[$0] < 20 && map.province[$0] >= 0 }
                let mismatch = zip(map.elevation, carved).filter { Int($0) != $1 }.count
                let invalid = map.meta.nations.enumerated().filter { i, nation in
                    guard map.meta.cities.indices.contains(nation.capital) else { return true }
                    let province = map.meta.cities[nation.capital].province
                    return !map.meta.provinces.indices.contains(province) || map.meta.provinces[province].nation != i
                }
                report("MAP \(sc.id) mismatches \(mismatch) owned-water \(waterWithOwner.count) capital-ownership \(invalid.count)")
                precondition(nations.count == sc.nations.count && !provinces.isEmpty && missing.isEmpty)
                precondition(map.elevation.count == raw.count && mismatch == 0 && waterWithOwner.isEmpty && invalid.isEmpty)
                sites += sc.nations.count
                total += 1
            }
        }
        precondition(ids.isEmpty ? total == 38 : total == ids.count)
        report("PASS scenarios \(total) nations \(sites)")
    }
}
