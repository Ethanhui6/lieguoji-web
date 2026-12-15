// Resources path followed by optional scenario IDs. Use the same wire format
// with a previously linked engine by passing --explicit-heights on Windows.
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
        let inputs = CreationMap.Inputs(
            base: try WorldMap.load(directory: root.appendingPathComponent("World")),
            grid: try TerrainGraph(data: read("World/grid20k.bin")),
            edges: try CreationMap.GridEdges(data: read("World/edges20k.bin")),
            document: try TerrainDocument(data: read("World/doc20k.bin"))
        )
        let flags = CommandLine.arguments.dropFirst(2)
        let ids = Set(flags.filter { !$0.hasPrefix("--") })
        var total = 0, sites = 0
        for region in HistoricalRegion.allCases where region != .custom {
            let group = HistoricalScenarios.allScenarios.filter { $0.region == region && (ids.isEmpty || ids.contains($0.id)) }
            guard let first = group.first else { continue }
            let old = HistoricalBasemaps.generateHeights(region: region, document: inputs.document)
            let raw = first.regionalHeights(document: inputs.document, atlas: atlas)
            precondition(old.count == raw.count && raw.count == 19_928)
            let changed = zip(old, raw).filter { $0 != $1 }
            precondition(changed.allSatisfy { ($0 >= 20) != ($1 >= 20) })
            precondition(RegionalCoastline.map(for: first, atlas: atlas) != nil)
            if !flags.contains("--explicit-heights") {
                guard RegionalCoastline.map(for: first) != nil && first.regionalHeights(document: inputs.document) == raw
                else { fatalError("Put the HistoricalAtlas/Coasts folder beside the probe executable") }
            }
            var carved = raw.map(Int.init)
            HistoricalGeography.carveRiverValleys(region: region, elevations: &carved, graph: inputs.grid)
            report("REGION \(region.rawValue) changed \(changed.count) to-land \(changed.filter { $1 >= 20 }.count)")
            for sc in group {
                var opt = NativeCreation.Options(seed: "real-\(sc.id)", template: "continents",
                                                 count: sc.nations.count, cityCount: sc.provinceCount, relations: "historical")
                opt.historicalScenario = sc
                opt.historicalRoute = "historical"
                if flags.contains("--explicit-heights") { opt.heights = raw }
                report("START \(sc.id)")
                let built = try NativeCreation.generate(opt, inputs: inputs, worldId: sc.id, runId: "regional",
                                                        deferStaticsEncoding: true)
                let nations = built.run.world.nations.asArray, provinces = built.run.world.provinces.asArray
                let owners = Set(provinces.map { $0.controller.asString })
                let missing = nations.filter { !owners.contains($0.id.asString) }.map { $0.name.asString }
                report("BUILT \(sc.id) nations \(nations.count)/\(sc.nations.count) provinces \(provinces.count) without-control \(missing)")
                guard let map = built.directWorldMap else { fatalError("Missing live map \(sc.id)") }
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
