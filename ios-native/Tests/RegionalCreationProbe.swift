// Run beside a copy of HistoricalAtlas/Coasts with the Resources directory
// and optional official scenario IDs. Exercise the same inputs as the app.
import Foundation
import LieguojiCore

@main enum RegionalCreationProbe {
    static func report(_ text: String) { FileHandle.standardOutput.write(Data((text + "\n").utf8)) }
    // Optional per-scenario diagnostics use the same decoded map and picker as the round trip.
    // A legacy raster's extent is not a historical border. Count out-of-frame land separately
    // from the cells still lacking an owner after province generation.
    private struct Capital: Encodable {
        let id, name, actualName: String
        let lon, lat: Double
        let placedLon, placedLat, shiftKm: Double?
        let origin: String
        let sameProvince: Bool
    }
    private struct Survey: Encodable {
        let id, region, tier: String
        let land, outsideLegacy, unowned, outsideUnowned, unprojectable: Int
        let capitals: [Capital]
    }
    static func survey(_ out: URL, _ sc: HistoricalScenario, _ tier: MapResolutionTier,
                       _ field: RegionalPlayfield, _ map: WorldMap) throws {
        let region = sc.region, width = Double(map.width), height = Double(map.height)
        var land = 0, extra = 0, unowned = 0, unclaimed = 0, unknown = 0
        for i in map.elevation.indices where map.isLand(i) {
            land += 1
            let empty = map.nation(ofCell: i) == nil
            if empty { unowned += 1 }
            guard let ll = field.projection.coordinates(x: Double(map.sites[2 * i]), y: Double(map.sites[2 * i + 1]),
                                                        width: width, height: height) else {
                unknown += 1
                continue
            }
            if !(region.lonMin...region.lonMax).contains(ll.lon) || !(region.latMin...region.latMax).contains(ll.lat) {
                extra += 1
                if empty { unclaimed += 1 }
            }
        }
        precondition(map.meta.nations.count == sc.nations.count)
        let picker = CellPicker(map: map)
        let locations = zip(sc.nations, map.meta.nations).map { spec, state -> Capital in
            let city = map.meta.cities[state.capital]
            let ll = field.projection.coordinates(x: Double(city.x), y: Double(city.y), width: width, height: height)
            let km = ll.map { point -> Double in
                let rad = Double.pi / 180
                let dx = sin((point.lon - spec.capitalLon) * rad * 0.5)
                let dy = sin((point.lat - spec.capitalLat) * rad * 0.5)
                let h = dy * dy + cos(point.lat * rad) * cos(spec.capitalLat * rad) * dx * dx
                return 12_742.0 * asin(sqrt(min(1.0, max(0.0, h))))
            }
            let home = field.projection.point(lon: spec.capitalLon, lat: spec.capitalLat, width: width, height: height)
                .flatMap { picker.cell(atX: Float($0.x), y: Float($0.y)) }
            let origin = home.map { cell in
                guard map.isLand(cell) else { return "water" }
                return map.nation(ofCell: cell).map { sc.nations[$0].id } ?? "unowned"
            } ?? "outside"
            return Capital(id: spec.id, name: spec.capitalName, actualName: city.name,
                           lon: spec.capitalLon, lat: spec.capitalLat, placedLon: ll?.lon, placedLat: ll?.lat, shiftKm: km,
                           origin: origin, sameProvince: home.map { Int(map.province[$0]) == city.province } ?? false)
        }
        let survey = Survey(id: sc.id, region: region.rawValue, tier: tier.rawValue,
                            land: land, outsideLegacy: extra, unowned: unowned, outsideUnowned: unclaimed,
                            unprojectable: unknown, capitals: locations)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        try encoder.encode(survey).write(to: out.appendingPathComponent("\(sc.id)-\(tier.rawValue).json"), options: .atomic)
    }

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
        let screens: [(width: Double, height: Double)] = [(390, 844), (844, 390), (1024, 1366)]
        for screen in screens {
            let size = (Double(inputs.base.width), Double(inputs.base.height))
            precondition(MapCamera.opening(for: inputs.base, viewport: screen) == .cover(map: size, viewport: screen))
        }
        precondition(MapCamera(centerX: 0, centerY: 0, scale: 0.5).regionalShorePickRadius == 20)
        precondition(MapCamera(centerX: 0, centerY: 0, scale: 1.6).regionalShorePickRadius < 11)
        precondition(MapCamera(centerX: 0, centerY: 0, scale: 2.4).regionalShorePickRadius == 0)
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
                if let path = ProcessInfo.processInfo.environment["LGJ_SITE_AUDIT_DIR"], !path.isEmpty {
                    try survey(URL(fileURLWithPath: path, isDirectory: true), sc, tier, field, restored)
                }
                guard let graph = built.travelGraph, let start = graph.provinces.firstIndex(where: { $0 >= 0 }),
                      let end = graph.provinces.lastIndex(where: { $0 >= 0 && $0 != graph.provinces[start] }) else {
                    fatalError("Missing travel graph")
                }
                let route = graph.path(from: start, to: end, allowSea: true, canEnterProvince: { _ in true })
                report("ROUTE \(sc.id) nodes \(route?.nodes.count ?? 0)")
                let picker = CellPicker(map: restored)
                let capitals = map.meta.nations.map { map.meta.cities[$0.capital] }
                if route == nil {
                    // A mesh face centre over an inland lake is not a valid city destination.
                    // Check both the rendered water and the route between the actual seats.
                    let scale = built.run.scale.asNumber
                    let wet = [start, end].filter { i in
                        let x = graph.centers[i].x / scale, y = graph.centers[i].y / scale
                        guard let ll = field.projection.coordinates(x: x, y: y, width: doc.width, height: doc.height),
                              let hit = picker.cell(atX: Float(x), y: Float(y)) else { return false }
                        return !restored.isLand(hit) && coast.surface(lon: ll.lon, lat: ll.lat) == .lake
                    }
                    precondition(!wet.isEmpty, "Unexpectedly disconnected land point")
                    guard let a = graph.targetCell(province: Int(graph.provinces[start])),
                          let b = graph.targetCell(province: Int(graph.provinces[end])),
                          let seats = graph.path(from: a, to: b, allowSea: true, canEnterProvince: { _ in true }) else {
                        fatalError("No valid route between province seats")
                    }
                    report("LAKE \(sc.id) blocked \(wet.count) seat-route \(seats.nodes.count)")
                }
                for screen in screens {
                    let camera = MapCamera.opening(for: restored, viewport: screen)
                    let offscreen = capitals.filter { city in
                        let p = camera.toScreen(x: Double(city.x), y: Double(city.y), viewport: screen)
                        guard (0..<screen.width).contains(p.x), (0..<screen.height).contains(p.y) else { return true }
                        let w = camera.toWorld(x: p.x, y: p.y, viewport: screen)
                        guard let hit = picker.cell(atX: Float(w.x), y: Float(w.y)) else { return true }
                        return Int(restored.province[hit]) != city.province
                    }
                    report("FRAME \(sc.id) \(Int(screen.width))x\(Int(screen.height)) scale \(camera.scale) missed \(offscreen.map(\.name))")
                    precondition(offscreen.isEmpty, "Opening camera dropped a capital")
                }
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
