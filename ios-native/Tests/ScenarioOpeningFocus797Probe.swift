import Foundation
import LieguojiCore

/// 与 Render/ScenarioOpeningFocus.swift、OpeningCameraFlight.swift 一起编译。
/// 参数为 ios-native/Resources 路径和一个官方剧本 ID。
@main enum ScenarioOpeningFocus797Probe {
    static func main() throws {
        let base = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let id = CommandLine.arguments[2]
        let atlas = base.appendingPathComponent("HistoricalAtlas")
        ContentPackRuntime.registerDirectory(base.appendingPathComponent("ContentPacks"))
        HistoricalBasemaps.registerDefaultAtlasDirectory(atlas)
        HistoricalBasemaps.loadAtlasDirectory(atlas)
        func read(_ file: String) throws -> Data { try Data(contentsOf: base.appendingPathComponent(file)) }
        try NativeEngine.loadCatalogs(traits: read("Catalog/traits.json"),
                                      nobleCultures: read("Catalog/noble-cultures.json"),
                                      cultures: read("World/cultures.json"))
        try OpeningGovernment.loadResources(read("Catalog/biome-resources.json"))
        let inputs = try MeshCatalog.loadInputs(tier: .standard20K, hotPackRoot: nil,
                                               bundleWorldURL: base.appendingPathComponent("World")).inputs
        let scenario = HistoricalScenarios.scenario(id: id)!
        let field = RegionalPlayfield.prepare(scenario, document: inputs.document, atlas: atlas)!
        var options = NativeCreation.Options(seed: "real-\(id)", template: "continents",
            count: scenario.nations.count, cityCount: scenario.provinceCount, relations: "historical")
        options.historicalScenario = scenario
        options.realisticGeography = true
        options.organicBorders = true
        options.provinceGranularity = .ultraFine
        let built = try field.withMap {
            try NativeCreation.generate(options, inputs: inputs, worldId: id, runId: "opening",
                topologyProvider: EmptyScenarioTopologyProvider(), deferStaticsEncoding: true)
        }
        let engine = try built.prebuiltEngine ?? NativeEngine(created: built)
        try engine.reinstallGlobals()
        engine.enableAppRules()
        let original = verify(scenario, engine: engine, map: engine.directMap!)
        let service = EngineService()
        let opened = service.handle("open", ["requirePlayableMap": true, "withoutMap": true], payload: engine.save())
        precondition(opened.ok, opened.reason)
        let copy = verify(scenario, engine: service.engine!, map: opened.directMap!)
        precondition(original == copy && original.count == scenario.nations.count)
        print("PASS \(id) \(original.count) capitals, new and restored, 3 viewports, identity and ownership fallbacks")
    }

    static func verify(_ scenario: HistoricalScenario, engine: NativeEngine, map: WorldMap) -> [String: SIMD2<Double>] {
        typealias Focus = ScenarioOpeningFocus
        let state = engine.gameState(includeLabels: false)
        let size = (Double(map.width), Double(map.height))
        let first = scenario.nations[0]
        var invalid = scenario
        invalid.isOfficial = false
        precondition(!Focus.accepts(first.id, in: invalid))
        invalid = scenario
        invalid.nations.append(first)
        precondition(!Focus.accepts(first.id, in: invalid))
        for blank in ["", " \t\n", "　"] {
            invalid = scenario
            invalid.nations[0].id = blank
            precondition(!Focus.accepts(blank, in: invalid))
            invalid = scenario
            invalid.id = blank
            precondition(!Focus.accepts(first.id, in: invalid))
        }
        precondition(Focus.nationID(in: engine.run, scenarioID: "wrong", specID: first.id) == nil)
        precondition(Focus.nationID(in: engine.run, scenarioID: scenario.id, specID: "missing") == nil)
        var sites = [String: SIMD2<Double>]()
        for spec in scenario.nations.reversed() {
            precondition(Focus.accepts(spec.id, in: scenario))
            let selected = Focus.Selection(spec.id, in: scenario)!
            precondition(selected.nation(in: scenario) == spec)
            let id = Focus.nationID(in: engine.run, scenarioID: scenario.id, specID: spec.id)!
            let index = state.nations.firstIndex { $0.id == id }!
            let capital = map.meta.cities[state.nations[index].capital!]
            let site = Focus.site(nationID: id, map: map, state: state)!
            precondition(site == SIMD2(Double(capital.x), Double(capital.y)) && state.owners[capital.province] == index)
            let slot = scenario.nations.firstIndex(where: { $0.id == spec.id })!
            if let label = HistoricalBasemaps.scenarioAnchors(id: scenario.id).first(where: {
                $0.role == .capital && Int($0.nationIndex) == slot && $0.name != spec.capitalName
            }) {
                print("\(scenario.id) \(spec.id) 剧本 \(spec.capitalName) 图集 \(label.name) 落城 \(capital.name) \(site)")
            }
            sites[spec.id] = site
            for viewport in [(390.0, 844.0), (844.0, 390.0), (1024.0, 1366.0)] {
                let target = Focus.camera(at: site, map: size, viewport: viewport)
                let flight = OpeningCameraFlight(target: target, map: size, viewport: viewport, capitals: [])
                precondition(flight.sample(0).scale >= target.scale - 1e-8 && flight.sample(0.57).scale >= target.scale - 1e-8 && flight.sample(0).scale >= flight.sample(0.57).scale - 1e-8)
                precondition(flight.sample(OpeningCameraFlight.settled) == target && flight.sample(1) == target)
                let screen = target.toScreen(x: site.x, y: site.y, viewport: viewport)
                precondition(screen.x == viewport.0 / 2 && screen.y == viewport.1 / 2)
            }
            if spec.id == first.id {
                var switching = scenario
                switching.id += "-other"
                precondition(selected.nation(in: switching) == nil)
                switching = scenario
                switching.nations.reverse()
                precondition(selected.nation(in: switching) == spec)
                switching.nations[switching.nations.count - 1].capitalName += "改"
                precondition(selected.nation(in: switching) == nil)
                switching = scenario
                switching.nations.append(first)
                precondition(selected.nation(in: switching) == nil)
                precondition(Focus.Selection(first.id, in: switching) == nil)
                var duplicateMap = map
                duplicateMap.meta.nations.append(map.meta.nations[index])
                precondition(Focus.site(nationID: id, map: duplicateMap, state: state) == nil)
                var lost = state
                lost.owners[capital.province] = -1
                let fallback = Focus.site(nationID: id, map: map, state: lost)
                let city = map.meta.cities.first { lost.owners[$0.province] == index }
                let other = map.meta.provinces.enumerated().first { lost.owners[$0.offset] == index }?.element
                let provinceSite = other.map { SIMD2(Double($0.x), Double($0.y)) }
                precondition(fallback == (city.map { SIMD2(Double($0.x), Double($0.y)) } ?? provinceSite))
                var noCities = map
                noCities.meta.cities = []
                precondition(Focus.site(nationID: id, map: noCities, state: lost) == provinceSite)
                lost.owners = lost.owners.map { $0 == index ? -1 : $0 }
                precondition(Focus.site(nationID: id, map: map, state: lost) == nil)
                lost = state
                lost.nations[(index + 1) % state.nations.count].id = id
                precondition(Focus.site(nationID: id, map: map, state: lost) == nil)
            }
        }
        return sites
    }
}
