import Foundation
@testable import LieguojiCore

/// Standalone 20k probe. Build with the Render sources listed in SEAT_LOCATION_659.md.
/// Run against the shipped resources. No gameplay coordinates are modified.
@main struct SeatLocation659Probe {
    typealias Point = SIMD2<Float>
    typealias Viewport = (width: Double, height: Double)
    typealias Frame = SettlementLayout.Inspection
    let screens: [Viewport] = [(390, 844), (844, 390), (1024, 1366)]
    let map: WorldMap
    let picker: CellPicker
    let layout: SettlementLayout
    let seats: SeatLocatorIndex
    let capitals: [Int: Bool]
    let tiers: [MapLODLayout.CityTier]
    let order: [Int]
    let labels: CityLabelIndex

    init(_ map: WorldMap) {
        self.map = map
        let picker = CellPicker(map: map)
        self.picker = picker
        seats = SeatLocatorIndex(map: map, picker: picker)
        layout = SettlementLayout(map, picker: picker)
        let styles = SettlementLayout.openingStyles(map)
        var capitals = [Int: Bool]()
        for n in map.meta.nations where map.meta.cities.indices.contains(n.capital) {
            capitals[n.capital] = styles.indices.contains(map.meta.cities[n.capital].province)
        }
        self.capitals = capitals
        let tiers: [MapLODLayout.CityTier] = MapLayers.cityMarks(map).map {
            $0 == .capital ? .capital : ($0 == .provinceSeat ? .provinceSeat : .county)
        }
        // MetalLabelRenderer.setCities sorts by role and then original city index.
        let order = [MapLODLayout.CityTier.capital, .provinceSeat, .county].flatMap { role in
            map.meta.cities.indices.filter { tiers[$0] == role }
        }
        self.tiers = tiers
        self.order = order
        labels = CityLabelIndex(order.map { (tiers[$0], map.meta.cities[$0].province) })
    }

    // Mirror fully revealed ordinary city glyphs, including overlap and rim order.
    // Real model placement, camera, eligibility and hit testing are shared with the app.
    func frame(_ camera: MapCamera, _ vp: Viewport) -> Frame {
        let models = layout.visible(camera: camera, viewport: vp, modern: true, capitals: capitals, previous: [])
        let lots = Set(models.map(\.anchor))
        var inspection = Frame(camera: camera, sites: models)
        inspection.emblems.begin(camera, width: Float(vp.width), height: Float(vp.height))
        let scale = Float(camera.scale)
        for j in labels.visible(scale: scale, selection: nil) ?? Array(order.indices) {
            let i = order[j], city = map.meta.cities[i], tier = tiers[i]
            let anchor = Point(city.x, city.y)
            guard !lots.contains(anchor), !city.name.isEmpty,
                  MapLODLayout.cityEmblemAlpha(tier: tier, scale: scale, selected: false) > 0.02 else { continue }
            let origin = layout.lakeCenters[anchor] ?? anchor
            let p = camera.toScreen(x: Double(origin.x), y: Double(origin.y), viewport: vp)
            guard (-24...vp.width + 24).contains(p.x), (-24...vp.height + 24).contains(p.y) else { continue }
            let radius = MapLODLayout.adaptiveEmblemRadiusPx(tier: tier, scale: scale)
            let rim: Float = tier == .capital ? 0.92 : (tier == .provinceSeat ? 0.76 : 0.68)
            inspection.emblems.add(city.province, at: Point(Float(p.x), Float(p.y)), radius: radius * 1.08 * rim)
        }
        return inspection
    }

    /// The two hosts have real dry cells and at most four provinces in their country.
    /// MapView's open-water and large-neighbour fallback branches cannot apply there.
    func hits(_ point: Point, _ frame: Frame, _ vp: Viewport) -> (Int?, Int?) {
        let p = frame.camera.toScreen(x: Double(point.x), y: Double(point.y), viewport: vp)
        let w = frame.camera.toWorld(x: p.x, y: p.y, viewport: vp)
        let raw = Point(Float(w.x), Float(w.y))
        let land = picker.cell(atX: raw.x, y: raw.y).flatMap { map.isLand($0) ? Int(map.province[$0]) : nil }
        return (frame.cityProvince(at: raw, map: map, landProvince: land) ?? land,
                frame.pressProvince(at: raw, map: map, picker: picker))
    }

    func inspect(_ city: Int, host: Int) {
        let seat = map.meta.cities[city], province = seat.province, raw = Point(seat.x, seat.y)
        let hostOwner = map.meta.provinces[host].nation
        precondition(tiers[city] == .provinceSeat && hostOwner == map.meta.provinces[province].nation)
        precondition(map.meta.provinces.filter { $0.nation == hostOwner }.count <= 4)
        precondition(seats.alternatives(in: host) == [province] && seats.needsMarker(province))
        precondition(!seats.needsMarker(host) && seats.alternatives(in: province).isEmpty)
        precondition(seats.alternatives(in: -1).isEmpty && !seats.needsMarker(map.meta.provinces.count))
        precondition(SettlementLayout.seatPoint(in: -1, map: map, drawn: [], lakeCenters: [:]) == nil)
        let expected = layout.lakeCenters[raw] ?? raw
        let prior = SettlementLayout.seatPoint(in: province, map: map, drawn: [], lakeCenters: [:])
        precondition(prior == raw)
        let ready = SettlementLayout.seatPoint(in: province, map: map, drawn: [], lakeCenters: layout.lakeCenters)
        precondition(ready == expected)
        let dry = picker.cell(atX: expected.x, y: expected.y)!
        precondition(map.isLand(dry) && Int(map.province[dry]) == host)
        print(seat.name, "raw", raw, "displayed", expected, "host", host, "corrected land cell", dry)
        for zoom in [1.6, 2.05, 2.06, 2.6, 4.8, 13, 34] {
            var shown = 0, rawMisses = 0, models = 0, outside = 0
            var distances = [Double]()
            for vp in screens {
                for turn in 0..<8 {
                    let lens = MapCamera(centerX: Double(raw.x), centerY: Double(raw.y), scale: zoom)
                        .oriented(heading: Double(turn) * .pi / 4, pitch: MapCamera.tabletopPitch(at: zoom))
                    let scene = frame(lens, vp), hidden = Frame(camera: lens, sites: [])
                    let point = SettlementLayout.seatPoint(in: province, map: map, drawn: scene.sites, lakeCenters: layout.lakeCenters)!
                    let model = scene.sites.first { $0.city == city }
                    precondition(point == (model?.center ?? expected))
                    precondition(hits(raw, hidden, vp) == (host, host) && hits(point, hidden, vp) == (host, host))
                    precondition(!scene.emblems.matches(lens.panned(dx: 1, dy: 0), viewport: vp))
                    let p = lens.toScreen(x: Double(point.x), y: Double(point.y), viewport: vp)
                    distances.append(hypot(p.x - vp.width / 2, p.y - vp.height / 2))
                    if zoom <= 2.05 {
                        precondition(hits(point, scene, vp) == (host, host))
                    } else {
                        precondition(hits(point, scene, vp) == (province, province))
                        shown += 1
                        if model != nil { models += 1 }
                        else {
                            let r = MapLODLayout.adaptiveEmblemRadiusPx(tier: .provinceSeat, scale: Float(zoom))
                            let q = lens.toWorld(x: p.x + Double(r * 1.08 * 0.76) + 0.25, y: p.y, viewport: vp)
                            let beyond = hits(Point(Float(q.x), Float(q.y)), scene, vp)
                            precondition(beyond.0 != province && beyond.1 != province)
                            outside += 1
                        }
                        if hits(raw, scene, vp) == (host, host) { rawMisses += 1 }
                    }
                }
            }
            precondition(rawMisses == (expected == raw ? 0 : shown))
            print(seat.name, "zoom", zoom, "shown", shown, "models", models, "raw misses", rawMisses,
                  "outside", outside, "offset pt", distances.min()!, distances.max()!)
        }
        checkFlights(province, expected)
    }

    func checkFlights(_ province: Int, _ point: Point) {
        let size = (width: Double(map.width), height: Double(map.height))
        var count = 0
        for vp in screens {
            let bounds = MapCamera.scaleBounds(map: size, viewport: vp)
            let opening = MapCamera.opening(for: map, viewport: vp)
            let bottom = vp.width < vp.height ? 0.50 : 0
            let trailing = bottom == 0 ? 0.38 : 0
            for current in [opening.scale, 13, 34] {
                for spotlight in [false, true] {
                    let base = seats.focusScale(province, current: current, bounds: bounds)
                    let scale = spotlight ? min(bounds.upperBound, max(base, bounds.lowerBound * 10)) : base
                    precondition(scale >= current && bounds.contains(scale))
                    precondition(MapLODLayout.cityEmblemAlpha(tier: .provinceSeat, scale: Float(scale), selected: false) > 0.02)
                    let target = MapCamera.focused(worldX: Double(point.x), worldY: Double(point.y),
                        scale: scale, viewport: vp, bottomFraction: bottom, trailingFraction: trailing,
                        pitch: MapCamera.tabletopPitch(at: scale)).clamped(map: size, viewport: vp, margin: 26)
                    let from = MapCamera(centerX: opening.centerX, centerY: opening.centerY, scale: current)
                    let flight = MapCameraFlight(from: from, to: target, start: 0, duration: spotlight ? 0.72 : 0.48,
                                                 zoomAnchor: nil, tabletop: true, viewport: vp, bounds: bounds)
                    for step in 0...20 {
                        precondition(flight.sample(Double(step) / 20, viewport: vp, bounds: bounds).isValid)
                    }
                    let end = flight.sample(1, viewport: vp, bounds: bounds)
                    let screen = end.toScreen(x: Double(point.x), y: Double(point.y), viewport: vp)
                    precondition((0...vp.width * (1 - trailing)).contains(screen.x))
                    precondition((96...vp.height * (1 - bottom)).contains(screen.y))
                    precondition(hits(point, frame(end, vp), vp) == (province, province))
                    count += 1
                }
            }
        }
        print("PASS", province, count, "flights")
    }

    static func run(_ id: String, _ name: String, inputs: CreationMap.Inputs, atlas: URL) throws {
        Session.releaseWorldGlobals()
        let scenario = HistoricalScenarios.scenario(id: id)!
        let field = RegionalPlayfield.prepare(scenario, document: inputs.document, atlas: atlas)!
        var options = NativeCreation.Options(seed: "real-\(id)", template: "continents", count: scenario.nations.count,
                                             cityCount: scenario.provinceCount, relations: "historical")
        options.historicalScenario = scenario
        options.realisticGeography = true
        options.organicBorders = true
        options.historicalRoute = "historical"
        options.eventControl = "historical"
        options.provinceGranularity = .ultraFine
        let built = try field.withMap {
            try NativeCreation.generate(options, inputs: inputs, worldId: id, runId: "regional",
                topologyProvider: EmptyScenarioTopologyProvider(), deferStaticsEncoding: true)
        }
        let meta = try JSONDecoder().decode(WorldMeta.self, from: Data(built.rawMapMeta!.json.utf8))
        let map = try WorldMap(binary: built.rawMapBinary!, meta: meta)
        precondition(map.cellCount == 19928 && map.province == built.directWorldMap!.province)
        let index = meta.cities.firstIndex { $0.name == name }!
        let city = meta.cities[index], province = city.province
        let graph = built.travelGraph!
        let node = graph.targetCell(province: province)!
        let land = Set(map.province.indices.compactMap { map.isLand($0) ? Int(map.province[$0]) : nil })
        precondition(meta.provinces.indices.filter { !land.contains($0) } == [province])
        precondition(graph.provinces.filter { Int($0) == province }.count == 1)
        precondition(!graph.isSea(node) && Int(graph.provinces[node]) == province)
        let probe = SeatLocation659Probe(map)
        let cell = probe.picker.cell(atX: city.x, y: city.y)!
        let host = Int(map.province[cell])
        precondition(map.isLand(cell) && host != province && meta.provinces.indices.contains(host))
        let neighbour = meta.cities.first { $0.province == host }!
        print(id, name, "seat", province, "cell", cell, "host", host, neighbour.name, "route", node)
        probe.inspect(index, host: host)
        precondition(graph.targetCell(province: province) == node && map.province == built.directWorldMap!.province)
    }

    static func main() throws {
        precondition(CommandLine.arguments.count == 2, "Pass the ios-native/Resources directory")
        let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let atlas = root.appendingPathComponent("HistoricalAtlas")
        ContentPackRuntime.registerDirectory(root.appendingPathComponent("ContentPacks"))
        HistoricalBasemaps.registerDefaultAtlasDirectory(atlas)
        HistoricalBasemaps.loadAtlasDirectory(atlas)
        _ = AdminContourAtlas.register(url: atlas.appendingPathComponent("admin_atlas_v1.lga1"))
        func read(_ p: String) throws -> Data { try Data(contentsOf: root.appendingPathComponent(p)) }
        try NativeEngine.loadCatalogs(traits: read("Catalog/traits.json"), nobleCultures: read("Catalog/noble-cultures.json"),
                                      cultures: read("World/cultures.json"))
        try OpeningGovernment.loadResources(read("Catalog/biome-resources.json"))
        let tier = MapResolutionTier(rawValue: "20k")!
        let loaded = try MeshCatalog.loadInputs(tier: tier, hotPackRoot: nil, bundleWorldURL: root.appendingPathComponent("World"))
        precondition(loaded.actualTier == tier && loaded.inputs.document.points.count == 19928)
        try run("modern_2025", "特拉维夫", inputs: loaded.inputs, atlas: atlas)
        try run("pacific_1941", "太行根据地", inputs: loaded.inputs, atlas: atlas)
    }
}
