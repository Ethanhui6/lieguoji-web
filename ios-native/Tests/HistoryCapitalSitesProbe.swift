import Foundation
@testable import LieguojiCore

/// Standalone three-tier creation and picking audit. Arguments and limits in HISTORY_CAPITALS_642.md.
@main enum HistoryCapitalSitesProbe {
    static let tracked: [String: Set<String>] = [
        "modern_2025": ["uk", "israel", "poland"], "victorian_1836": ["sweden_1836"],
        "ww2_asia_1941": ["yanan", "uk_burma"], "zhanguo_260bce": ["chu"]
    ]

    static func log(_ s: String) { FileHandle.standardOutput.write(Data((s + "\n").utf8)) }

    static func run(_ sc: HistoricalScenario, tier: MapResolutionTier, inputs: CreationMap.Inputs, atlas: URL) throws {
        Session.releaseWorldGlobals()
        let field = RegionalPlayfield.prepare(sc, document: inputs.document, atlas: atlas)!
        var options = NativeCreation.Options(seed: "real-\(sc.id)", template: "continents", count: sc.nations.count,
                                             cityCount: sc.provinceCount, relations: "historical")
        options.historicalScenario = sc
        options.realisticGeography = true
        options.organicBorders = true
        options.historicalRoute = "historical"
        options.eventControl = "historical"
        options.provinceGranularity = .ultraFine
        let built = try field.withMap {
            try NativeCreation.generate(options, inputs: inputs, worldId: sc.id, runId: "regional",
                topologyProvider: EmptyScenarioTopologyProvider(), deferStaticsEncoding: true)
        }
        let meta = try JSONDecoder().decode(WorldMeta.self, from: Data(built.rawMapMeta!.json.utf8))
        let saved = try WorldMap(binary: built.rawMapBinary!, meta: meta)
        let original = built.directWorldMap!
        precondition(saved.elevation == original.elevation && saved.province == original.province)
        precondition(saved.meta.regionalMapRegion == sc.region && saved.elevation.count == tier.expectedCells)
        precondition(saved.meta.nations.count == sc.nations.count)
        let w = Double(saved.width), h = Double(saved.height)
        let graph = built.travelGraph!
        let picker = CellPicker(map: saved)
        let screens: [(width: Double, height: Double)] = [(390,844), (844,390), (1024,1366)]
        let cameras = screens.map { MapCamera.opening(for: saved, viewport: $0) }
        var checked = Set<String>()
        for (i, spec) in sc.nations.enumerated() {
            let seat = saved.meta.cities[saved.meta.nations[i].capital]
            let point = field.projection.coordinates(x: Double(seat.x), y: Double(seat.y), width: w, height: h)!
            let source = field.projection.point(lon: spec.capitalLon, lat: spec.capitalLat, width: w, height: h)!
            let origin = picker.cell(atX: Float(source.x), y: Float(source.y))
            let startOwner = origin.flatMap { saved.nation(ofCell: $0) }.map { sc.nations[$0].id } ?? "-"
            let pick = picker.cell(atX: seat.x, y: seat.y)!
            precondition(saved.isLand(pick) && saved.nation(ofCell: pick) == i && Int(saved.province[pick]) == seat.province, spec.id)
            for (v, cam) in zip(screens, cameras) {
                let p = cam.toScreen(x: Double(seat.x), y: Double(seat.y), viewport: v)
                let q = cam.toWorld(x: p.x, y: p.y, viewport: v)
                precondition((0..<v.width).contains(p.x) && (0..<v.height).contains(p.y))
                precondition(picker.cell(atX: Float(q.x), y: Float(q.y)) == pick, spec.id)
            }
            let radians = Double.pi / 180
            let a = sin((point.lat - spec.capitalLat) * radians / 2)
            let b = sin((point.lon - spec.capitalLon) * radians / 2)
            let km = 12742 * asin(sqrt(min(1, a*a + cos(point.lat*radians) * cos(spec.capitalLat*radians) * b*b)))
            let node = graph.targetCell(province: seat.province)!
            let end = graph.targets[seat.province]
            let dry = !graph.isLakePoint(end) && !graph.isSea(node) && Int(graph.provinces[node]) == seat.province
            let trackedSeat = tracked[sc.id]?.contains(spec.id) == true
            var route = false
            if trackedSeat {
                checked.insert(spec.id)
                // Reconstruct a real route to the city, with the last travel gate and city position.
                for k in graph.linkStart[node]..<graph.linkStart[node + 1] {
                    let adjacent = graph.linkTo[k]
                    guard !graph.isSea(adjacent),
                          let path = graph.path(from: adjacent, to: node, allowSea: false, canEnterProvince: { _ in true }),
                          path.nodes.count > 1, path.cost.isFinite,
                          graph.landRouteIsDry(path.nodes, origin: graph.centers[adjacent], destination: end) else { continue }
                    route = true
                    break
                }
            }
            if trackedSeat {
                precondition(dry && route && startOwner == spec.id && km < 10, "Check route, owner or placement for \(spec.id)")
            }
            if trackedSeat || km > 50 {
                log("SITE \(tier.rawValue) \(sc.id) \(spec.id) \(seat.name) \(km) original=\(startOwner) controller=\(sc.nations[i].id) dry=\(dry) route=\(route) ll=\(point.lon),\(point.lat)")
            }
        }
        precondition(checked == (tracked[sc.id] ?? []))
        if tier == .ultra120K && sc.region == .europe {
            let i = 103873
            let ll = field.projection.coordinates(x: Double(saved.sites[2*i]), y: Double(saved.sites[2*i+1]), width: w, height: h)!
            precondition(ll.lat == field.projection.south && saved.nation(ofCell: i) == nil)
            log("EDGE \(sc.id) \(ll.lon),\(ll.lat) unowned")
        }
        log("OK \(tier.rawValue) \(sc.id) seats=\(sc.nations.count) views=\(sc.nations.count * screens.count)")
    }

    static func main() throws {
        let args = CommandLine.arguments
        precondition(args.count == 5, "Resources, tier, HotPack or -, comma-separated scenarios")
        let resources = URL(fileURLWithPath: args[1], isDirectory: true)
        let atlas = resources.appendingPathComponent("HistoricalAtlas")
        let tier = MapResolutionTier(rawValue: args[2])!
        let hot = args[3] == "-" ? nil : URL(fileURLWithPath: args[3], isDirectory: true)
        ContentPackRuntime.registerDirectory(resources.appendingPathComponent("ContentPacks"))
        HistoricalBasemaps.registerDefaultAtlasDirectory(atlas)
        HistoricalBasemaps.loadAtlasDirectory(atlas)
        _ = AdminContourAtlas.register(url: atlas.appendingPathComponent("admin_atlas_v1.lga1"))
        if let hot { HistoricalBasemaps.loadAtlasDirectory(hot.appendingPathComponent("HDMeshes"), forTier: tier) }
        func read(_ p: String) throws -> Data { try Data(contentsOf: resources.appendingPathComponent(p)) }
        try NativeEngine.loadCatalogs(traits: read("Catalog/traits.json"), nobleCultures: read("Catalog/noble-cultures.json"),
                                      cultures: read("World/cultures.json"))
        try OpeningGovernment.loadResources(read("Catalog/biome-resources.json"))
        let loaded = try MeshCatalog.loadInputs(tier: tier, hotPackRoot: hot, bundleWorldURL: resources.appendingPathComponent("World"))
        precondition(loaded.actualTier == tier)
        for id in args[4].split(separator: ",").map(String.init) {
            log("START \(tier.rawValue) \(id)")
            try run(HistoricalScenarios.scenario(id: id)!, tier: tier, inputs: loaded.inputs, atlas: atlas)
        }
    }
}
