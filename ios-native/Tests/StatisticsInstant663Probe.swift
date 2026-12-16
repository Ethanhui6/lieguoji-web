import Foundation
import LieguojiCore

/// StatisticsInstant663Probe <ios-native/Resources> [scenario ID]
/// Compile with StatisticsInstantProjection and the StatisticsRow declaration from PaperUI.
@main enum StatisticsInstant663Probe {
    typealias Nation = GameState.Nation
    typealias Projection = StatisticsInstantProjection

    // Omit absent fields on the wire, as an older snapshot would.
    static func nation(_ id: String?, _ name: String?, _ score: Double?, alive: Bool = true,
                       color: String? = nil) throws -> Nation {
        var fields: [String: Any] = ["alive": alive, "provinces": alive ? 1 : 0, "cities": 0,
            "population": 0, "grain": 0, "troops": 0, "gold": 0, "destiny": 0, "enemies": [Int]()]
        fields["id"] = id
        fields["name"] = name
        fields["compositePower"] = score
        fields["color"] = color
        return try JSONDecoder().decode(Nation.self, from: JSONSerialization.data(withJSONObject: fields))
    }

    static func checkRanking() throws {
        let dead = try nation(nil, nil, nil, alive: false)
        let live = try nation("a", "Twin", 12.5, color: "#112233")
        let all = try [dead, live, nation("b", "Alpha", 12.5), nation("c", "Twin", 12.5),
                       nation("d", "Zero", 0), nation("e", "Beta", 12.75)]
        guard let rows = Projection.power(all) else { preconditionFailure("Valid living nations rejected") }
        precondition(rows.map(\.nation) == [5, 2, 1, 3, 4])
        precondition(rows.map(\.value) == [12.75, 12.5, 12.5, 12.5, 0])
        precondition(rows.map(\.text) == ["综合 13", "综合 13", "综合 13", "综合 13", "综合 0"])
        precondition(rows[2].name == "Twin" && rows[2].color == "#112233" && rows[3].color == nil)
        precondition(StatisticsRow.matches(rows, query: " tWiN\n") == [2, 3])
        precondition(StatisticsRow.matches(rows, query: "综合 0") == [4])
        precondition(StatisticsRow.matches(rows, query: " \n") == nil)
        precondition(StatisticsRow.matches(rows, query: "absent") == [])
        precondition(StatisticsRow.podiumCount(category: "power", count: rows.count, searching: false) == 3)
        precondition(StatisticsRow.podiumCount(category: "power", count: rows.count, searching: true) == 0)
        precondition(Projection.power([]) == nil && Projection.power([dead]) == nil)
        let invalid = try [nation(nil, "B", 1), nation("", "B", 1), nation("b", nil, 1),
                           nation("b", "", 1), nation("b", "B", nil), nation("a", "Other", 2)]
        for row in invalid { precondition(Projection.power([live, row]) == nil) }
        var other = all[2]
        // JSON cannot carry NaN or infinity. Exercise the direct in-process snapshot too.
        for bad in [-0.01, .nan, .infinity, -.infinity, Double(Int.max), Double.greatestFiniteMagnitude] {
            other.compositePower = bad
            precondition(Projection.power([live, other]) == nil, "Accepted unsafe score \(bad)")
        }
        other.compositePower = Double(Int.max).nextDown
        precondition(Projection.power([other])?.first?.value == other.compositePower)
    }

    static func checkOpening() throws {
        let original = try nation("a", "East", 1)
        let renamed = try nation("a", "West", nil, alive: false)
        let replaced = try nation("b", "East", 1)
        let legacy = try nation(nil, "East", nil)
        let otherLegacy = try nation(nil, "West", nil)
        let unnamed = try nation(nil, nil, nil)
        // A formal read may still include a nation that is now extinct, or an old save without ID.
        func canOpen(_ before: [Nation], _ now: [Nation], index: Int = 0) -> Bool {
            let row = StatisticsRow(name: "East", nation: index, value: 1, text: "综合 1", color: nil)
            return Projection.canOpen(row, from: before, now: now)
        }
        precondition(canOpen([original], [renamed]) && canOpen([renamed], [renamed]))
        precondition(!canOpen([original, replaced], [replaced, original]))
        precondition(!canOpen([original], []) && !canOpen([], [original]))
        precondition(!canOpen([original], [original], index: -1))
        precondition(!canOpen([original], [legacy]) && !canOpen([legacy], [original]))
        precondition(canOpen([legacy, otherLegacy], [legacy, otherLegacy]))
        precondition(!canOpen([legacy], [otherLegacy]) && !canOpen([unnamed], [unnamed]))
        precondition(!canOpen([legacy, legacy], [legacy]) && !canOpen([legacy], [legacy, legacy]))
    }

    static func checkReads() {
        let id = UUID()
        func request(_ world: UUID? = nil, epoch: Int = 0, edit: UInt64 = 0,
                     category: String = "power", day: Int = 4, retry: UInt64 = 0) -> StatisticsRead {
            .init(scope: .init(world: world ?? id, epoch: epoch, edit: edit, category: category),
                  publishedDay: day, retry: retry)
        }
        let a = request()
        precondition(a.accepts(request(), cancelled: false))
        precondition(!a.accepts(request(), cancelled: true))
        for b in [request(UUID()), request(epoch: 1), request(edit: 1),
                  request(category: "war"), request(day: 6), request(retry: 1)] {
            precondition(!a.accepts(b, cancelled: false))
        }
        precondition(a.scope == request(day: 5).scope && a.scope == request(retry: 1).scope)
        precondition(a.scope != request(edit: 1).scope && a.scope != request(epoch: 1).scope)
        precondition(StatisticsRead.invalidatesBoard(previous: 1, next: 1))
        precondition(StatisticsRead.invalidatesBoard(previous: 7, next: 4))
        precondition(StatisticsRead.invalidatesBoard(previous: 7, next: nil))
        precondition(!StatisticsRead.invalidatesBoard(previous: 7, next: 8))
        precondition(StatisticsRead.period(start: "甲", end: "甲") == "甲")
        precondition(StatisticsRead.period(start: "甲", end: "乙") == "读取期间 甲 至 乙")
    }

    static func checkEngine(_ base: URL, scenarioID: String) throws {
        func data(_ path: String) throws -> Data { try Data(contentsOf: base.appendingPathComponent(path)) }
        let atlas = base.appendingPathComponent("HistoricalAtlas")
        ContentPackRuntime.registerDirectory(base.appendingPathComponent("ContentPacks"))
        HistoricalBasemaps.registerDefaultAtlasDirectory(atlas)
        HistoricalBasemaps.loadAtlasDirectory(atlas)
        _ = AdminContourAtlas.register(url: atlas.appendingPathComponent("admin_atlas_v1.lga1"))
        try NativeEngine.loadCatalogs(traits: data("Catalog/traits.json"), nobleCultures: data("Catalog/noble-cultures.json"),
                                      cultures: data("World/cultures.json"))
        try OpeningGovernment.loadResources(data("Catalog/biome-resources.json"))
        let inputs = try MeshCatalog.loadInputs(tier: .standard20K, hotPackRoot: nil,
                                                bundleWorldURL: base.appendingPathComponent("World")).inputs
        guard let scene = HistoricalScenarios.scenario(id: scenarioID) else { preconditionFailure(scenarioID) }
        var options = NativeCreation.Options(seed: "instant663-\(scene.id)", template: "continents",
            count: scene.nations.count, cityCount: scene.provinceCount, relations: "historical")
        options.historicalScenario = scene
        options.historicalRoute = "historical"
        options.eventControl = "historical"
        let world = try NativeCreation.generate(options, inputs: inputs, worldId: scene.id, runId: "instant663")
        let engine = try NativeEngine(created: world)
        engine.enableAppRules()
        let frame = engine.gameState(includeLabels: false)
        guard let instant = Projection.power(frame.nations) else { preconditionFailure("No preview for \(scene.id)") }
        let official = try JSONDecoder().decode([StatisticsRow].self, from: engine.statistics("power"))
        precondition(!official.isEmpty && official.count == instant.count)
        for (preview, final) in zip(instant, official) {
            let key = "\(scene.id) \(final.name) #\(final.nation)"
            precondition(preview.nation == final.nation && preview.name == final.name, key)
            precondition(preview.value == final.value && preview.color == final.color, key)
            precondition(preview.text == final.metrics.primary && final.metrics.detail != nil, key)
            precondition(Projection.canOpen(preview, from: frame.nations, now: frame.nations), key)
        }
        if ProcessInfo.processInfo.environment["LGJ_MEASURE_RANKING"] == "1" {
            func measure(_ action: () throws -> [StatisticsRow]) rethrows -> Double {
                var times = [Double](), total = 0.0
                for _ in 0..<41 {
                    let t = DispatchTime.now().uptimeNanoseconds
                    let value = try action()
                    total += value.first?.value ?? 0
                    times.append(Double(DispatchTime.now().uptimeNanoseconds - t)/1_000_000)
                }
                precondition(total > 0 && total.isFinite)
                return times.sorted()[20]
            }
            let previewMs = measure { Projection.power(frame.nations)! }
            let officialMs = try measure { try JSONDecoder().decode([StatisticsRow].self, from: engine.statistics("power")) }
            print(scene.id, "medians in ms", previewMs, officialMs)
        }
        let after = engine.gameState(includeLabels: false)
        precondition(after.day == frame.day && after.nations == frame.nations)
        print("StatisticsInstant663Probe passed", scene.id, "day", frame.day, "matched", official.count)
    }

    static func main() throws {
        let args = CommandLine.arguments
        precondition((2...3).contains(args.count), "StatisticsInstant663Probe <ios-native/Resources> [scenario ID]")
        checkReads()
        try checkRanking()
        try checkOpening()
        try checkEngine(URL(fileURLWithPath: args[1], isDirectory: true),
                        scenarioID: args.count == 3 ? args[2] : "cuban_1962")
    }
}
