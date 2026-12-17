import Foundation
@testable import LieguojiCore

/// Build separately with the render-side CPU types. The optional original
/// implementation is used only to compare the same generated world in memory.
@main enum Landscape655Probe {
    typealias P = SIMD2<Float>
    typealias Site = LandscapePlots.Site

    static func say(_ s: String) { FileHandle.standardOutput.write(Data((s + "\n").utf8)) }
    static func fail(_ s: String) -> NSError {
        NSError(domain: "Landscape655Probe", code: 1, userInfo: [NSLocalizedDescriptionKey: s])
    }

    static func main() throws {
        let args = CommandLine.arguments
        guard args.count == 5, let tier = MapResolutionTier(rawValue: args[2]) else {
            throw fail("Landscape655Probe Resources 20k|60k|120k HotPack|- id,id,...")
        }
        let root = URL(fileURLWithPath: args[1], isDirectory: true)
        let atlas = root.appendingPathComponent("HistoricalAtlas")
        let hot = args[3] == "-" ? nil : URL(fileURLWithPath: args[3], isDirectory: true)
        ContentPackRuntime.registerDirectory(root.appendingPathComponent("ContentPacks"))
        HistoricalBasemaps.registerDefaultAtlasDirectory(atlas)
        HistoricalBasemaps.loadAtlasDirectory(atlas)
        _ = AdminContourAtlas.register(url: atlas.appendingPathComponent("admin_atlas_v1.lga1"))
        func read(_ file: String) throws -> Data { try Data(contentsOf: root.appendingPathComponent(file)) }
        try NativeEngine.loadCatalogs(traits: read("Catalog/traits.json"), nobleCultures: read("Catalog/noble-cultures.json"),
                                      cultures: read("World/cultures.json"))
        try OpeningGovernment.loadResources(read("Catalog/biome-resources.json"))
        if let hot { HistoricalBasemaps.loadAtlasDirectory(hot.appendingPathComponent("HDMeshes"), forTier: tier) }
        let loaded = try MeshCatalog.loadInputs(tier: tier, hotPackRoot: hot, bundleWorldURL: root.appendingPathComponent("World"))
        guard loaded.actualTier == tier, loaded.inputs.document.points.count == tier.expectedCells else { throw fail("map fallback") }
        let ids = args[4].split(separator: ",").map(String.init)
        guard !ids.isEmpty else { throw fail("empty scenario list") }
        for id in ids {
            guard let scenario = HistoricalScenarios.allScenarios.first(where: { $0.isOfficial && $0.id == id }) else { throw fail(id) }
            try check(scenario, tier, loaded.inputs, atlas)
        }
    }

    static func check(_ scenario: HistoricalScenario, _ tier: MapResolutionTier, _ inputs: CreationMap.Inputs, _ atlas: URL) throws {
        Session.releaseWorldGlobals()
        let name = "\(tier.rawValue) \(scenario.id)"
        say("START \(name)")
        guard let field = RegionalPlayfield.prepare(scenario, document: inputs.document, atlas: atlas) else { throw fail("no regional map") }
        var options = NativeCreation.Options(seed: "real-\(scenario.id)", template: "continents", count: scenario.nations.count,
                                             cityCount: scenario.provinceCount, relations: "historical")
        options.historicalScenario = scenario
        options.realisticGeography = true
        options.organicBorders = true
        options.historicalRoute = "historical"
        options.eventControl = "historical"
        options.provinceGranularity = .ultraFine
        let built = try field.withMap {
            try NativeCreation.generate(options, inputs: inputs, worldId: scenario.id, runId: "regional",
                                        topologyProvider: EmptyScenarioTopologyProvider(), deferStaticsEncoding: true)
        }
        guard var map = built.directWorldMap, let graph = built.travelGraph, map.cellCount == tier.expectedCells,
              map.meta.regionalMapRegion == scenario.region else { throw fail("missing or incorrect direct map") }
        // NativeEngine.attachBuiltMap derives these approach roads from the same graph.
        map.cityRoads = graph.cityRoads(for: map, scale: built.run.scale.asNumber)
        say("MAP \(name) roads=\(map.cityRoads.count) cells=\(map.cellCount) edges=\(map.edges.count) riverFloats=\(map.rivers.count) towns=\(map.meta.cities.count)")
        let picker = CellPicker(map: map)
        let towns = SettlementLayout(map, picker: picker)
        var lots = [SIMD3<Float>](repeating: .zero, count: map.meta.cities.count)
        towns.forEachTownFootprint { i, center, radius in lots[i] = SIMD3(center.x, center.y, radius) }
        let relief = MountainRelief(map)
        func build() -> LandscapePlots {
            relief.vertices.withUnsafeBufferPointer { LandscapePlots.prepare(map, relief: $0, lots: lots, historical: true) }
        }
        let start = DispatchTime.now().uptimeNanoseconds
        let plots = build()
        let first = DispatchTime.now().uptimeNanoseconds - start
        let packed = outputs(plots)
        let green = plots.ground.reduce(plots.trees.count) { $0 + $1.count }
        let fields = plots.fields.count, banks = plots.banks.count
        let slope = plots.fields.filter { plots.supports[P($0.x, $0.y)] != nil }.count
        say("SITES \(name) ground=\(green) banks=\(banks) fields=\(fields) slopes=\(slope) supports=\(plots.supports.count) firstUs=\(first / 1000)")
        precondition(green > 0 && green <= 2048 && banks <= 1024 && fields <= 1024 && plots.supports.count <= 2048)
        precondition(plots.packedTrees.count + plots.packedGround.reduce(0) { $0 + $1.count } == green)
        precondition(plots.packedBanks.count == banks && plots.fieldIntakes.count <= fields)
        #if LANDSCAPE_655_COMPARE
        let old = relief.vertices.withUnsafeBufferPointer { OriginalPlots.prepare(map, relief: $0, lots: lots, historical: true) }
        if tier == .ultra120K {
            precondition(old.trees.isEmpty && old.ground.allSatisfy(\.isEmpty) && old.banks.isEmpty && old.fields.isEmpty)
        } else {
            precondition(plots.trees == old.trees && plots.ground == old.ground && plots.banks == old.banks &&
                         plots.supports == old.supports)
            let original = ([old.packedTrees] + old.packedGround + [old.packedBanks]).map { group in
                group.map { p in [p.x, p.y, p.scale, p.cosW, p.sinW, p.basisZ, p.basisW, p.offset.x, p.offset.y, p.offset.z, p.offset.w].map(\.bitPattern) }
            }
            precondition(original == packed)
        }
        say("COMPARE \(name) PASS")
        #endif
        var times = [UInt64]()
        for _ in 0..<21 {
            let t = DispatchTime.now().uptimeNanoseconds
            let repeatPlots = build()
            times.append(DispatchTime.now().uptimeNanoseconds - t)
            precondition(outputs(repeatPlots) == packed && repeatPlots.supports == plots.supports &&
                         repeatPlots.fields == plots.fields && repeatPlots.fieldIntakes == plots.fieldIntakes)
        }
        let water = RiverBankIndex(map.rivers)
        let settled = Set(map.meta.cities.map(\.province))
        var roadGrid = LandscapeClearance(width: map.width, height: map.height, spacing: 2)
        for road in map.cityRoads { roadGrid.reserve(road) }
        var verified = 0
        func verify(_ site: Site, radius: Float) -> Int {
            let point = P(site.x, site.y)
            guard let i = picker.cell(atX: site.x, y: site.y), map.isLand(i), map.province[i] >= 0,
                  site.z > 0, site.w.isFinite, !roadGrid.contains(point), water.nearest(to: point, within: radius) == nil else {
                preconditionFailure("Invalid land placement \(site) in \(name)")
            }
            if map.elevation[i] >= 44 {
                guard let support = plots.supports[point], support.z > 0, support.w >= 44 else {
                    preconditionFailure("Unsupported hillside in \(name)")
                }
            }
            verified += 1
            return i
        }
        for kind in GroundPatch.allCases {
            for site in plots.ground[kind.rawValue] {
                let i = verify(site, radius: kind.radius * site.z)
                precondition(GroundPatch(map, cell: i) == kind)
            }
        }
        for site in plots.trees {
            let i = verify(site, radius: 1)
            precondition(GroundPatch(map, cell: i) == .pine)
        }
        for site in plots.banks { _ = verify(site, radius: 0.52) }
        for site in plots.fields {
            let i = verify(site, radius: site.z * 1.51)
            precondition(settled.contains(Int(map.province[i])))
        }
        // Count eligible anchors near official capitals, without claiming a Metal frame.
        let all = plots.trees + plots.ground.flatMap { $0 } + plots.banks + plots.fields
        let counts = map.meta.nations.compactMap { nation -> Int? in
            guard map.meta.cities.indices.contains(nation.capital) else { return nil }
            let city = map.meta.cities[nation.capital]
            let camera = MapCamera(centerX: Double(city.x), centerY: Double(city.y), scale: 13)
                .oriented(heading: 0, pitch: MapCamera.tabletopPitch(at: 13))
            return all.reduce(0) { n, site in
                let p = camera.toScreen(x: Double(site.x), y: Double(site.y), viewport: (402, 874))
                return n + ((0..<402).contains(p.x) && (0..<874).contains(p.y) ? 1 : 0)
            }
        }
        say("ANCHORS \(name) capitalsWithSitesAt13x=\(counts.filter { $0 > 0 }.count)/\(counts.count) peak=\(counts.max() ?? 0)")
        times.sort()
        say("PASS \(name) verified=\(verified) medianUs=\(times[10] / 1000) p95Us=\(times[19] / 1000)")
    }

    static func outputs(_ plots: LandscapePlots) -> [[[UInt32]]] {
        let groups = [plots.packedTrees] + plots.packedGround + [plots.packedBanks]
        return groups.map { group in
            group.map { p in
                [p.x, p.y, p.scale, p.cosW, p.sinW, p.basisZ, p.basisW, p.offset.x, p.offset.y, p.offset.z, p.offset.w].map(\.bitPattern)
            }
        }
    }
}
