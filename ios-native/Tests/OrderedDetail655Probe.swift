import Foundation
import Dispatch
@testable import LieguojiCore

@main enum OrderedDetail655Probe {
    static func say(_ s: String) { FileHandle.standardOutput.write(Data((s + "\n").utf8)) }
    static func fail(_ s: String) -> NSError {
        NSError(domain: "OrderedDetail655Probe", code: 1, userInfo: [NSLocalizedDescriptionKey: s])
    }

    static func main() throws {
        let args = CommandLine.arguments
        guard args.count == 5, let tier = MapResolutionTier(rawValue: args[2]) else {
            throw fail("OrderedDetail655Probe Resources 20k|60k|120k HotPack|- id,id,...")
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
        guard let map = built.directWorldMap, map.cellCount == tier.expectedCells,
              map.meta.regionalMapRegion == scenario.region else { throw fail("missing or incorrect direct map") }
        let atlasArt = MapLayers.ornaments(map).vertices
        let survey = MapLayers.surveyDetail(map, mouths: RiverMouth.find(map, lakes: Set(InlandWater.displayLakeCells(map))))
        let fine = survey.mesh.vertices
        let total = atlasArt.count / 6 + fine.count / 6
        var actual = [Int](repeating: 0, count: 90)
        var elapsed = [UInt64](repeating: 0, count: 90)
        func checkLayer(_ layer: String, _ vertices: [Float], _ range: Range<Int>, _ primitive: Int) throws {
            guard !range.isEmpty else { return }
            precondition(range.count.isMultiple(of: primitive))
            let start = DispatchTime.now().uptimeNanoseconds
            guard let index = OrderedDetailTiles(vertices: vertices, range: range, primitive: primitive,
                                                  width: map.width, height: map.height) else { throw fail(layer) }
            let built = DispatchTime.now().uptimeNanoseconds - start
            var selected = [UInt32]()
            var submitted = 0
            var full = 0
            var staged = CGRect.null
            for i in 0..<90 {
                let phase = i / 30
                let t = Double(i % 30) / 29
                let scale = [13.0, 4.8 + t * 8.2, 13.0 - t * 8.2][phase]
                let x = Double(map.width) * (0.08 + 0.84 * (phase == 2 ? (1 - t) : t))
                let y = Double(map.height) * (0.48 + sin(t * 5) * 0.26)
                let camera = MapCamera(centerX: x, centerY: y, scale: scale)
                    .oriented(heading: phase == 0 ? 0 : t * 0.44, pitch: MapCamera.tabletopPitch(at: scale))
                let e = camera.halfExtents(width: 390, height: 844)
                let visible = CGRect(x: x - e.x * 1.08, y: y - e.y * 1.08, width: e.x * 2.16, height: e.y * 2.16)
                let before = DispatchTime.now().uptimeNanoseconds
                if !staged.contains(visible) || staged.width > visible.width * 2 || staged.height > visible.height * 2 {
                    staged = visible.insetBy(dx: -0.18 * visible.width, dy: -0.18 * visible.height)
                    if range.count < 384 || !index.indices(in: staged, into: &selected) || selected.count == range.count {
                        staged = .null
                        full += 1
                    }
                }
                elapsed[i] += DispatchTime.now().uptimeNanoseconds - before
                let n = staged.isNull ? range.count : selected.count
                submitted += n
                actual[i] += n
                if staged.isNull { continue }
                precondition(selected.count.isMultiple(of: primitive))
                var cursor = 0
                for offset in stride(from: 0, to: range.count, by: primitive) {
                    if cursor < selected.count, selected[cursor] == UInt32(offset) {
                        for k in 0..<primitive { precondition(selected[cursor+k] == UInt32(offset+k)) }
                        cursor += primitive
                        continue
                    }
                    // 每个被省略的原始图元，必须整个包围盒都在实际视野外。
                    var left = true, right = true, above = true, below = true
                    for k in 0..<primitive {
                        let j = (range.lowerBound + offset + k) * 6
                        let px = Double(vertices[j]), py = Double(vertices[j+1])
                        left = left && px < visible.minX
                        right = right && px > visible.maxX
                        above = above && py < visible.minY
                        below = below && py > visible.maxY
                    }
                    precondition(left || right || above || below, "omitted visible primitive")
                }
                precondition(cursor == selected.count)
            }
            say("\(layer) vertices \(range.count) build_us \(built/1000) full \(full) submitted \(submitted)")
        }
        try checkLayer("ornaments", atlasArt, 0..<(atlasArt.count/6), 3)
        try checkLayer("detail", fine, 0..<survey.roadStart, 3)
        try checkLayer("roads", fine, survey.roadStart..<(fine.count/6), 6)
        say("PASS \(name) all \(total) per_frame mean \(actual.reduce(0,+)/90) near \(actual.prefix(30).reduce(0,+)/30) P95_us \(elapsed.sorted()[85]/1000)")
    }
}
