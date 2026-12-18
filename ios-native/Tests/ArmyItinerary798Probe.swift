import Foundation
import LieguojiCore

/// 链接 LieguojiCore、ArmyDispatch、ArmyItinerary、MarchLine、UnitOrderLedger、
/// ArmyOrderExplanationModel、ArmyCommandPhrase 和 PassageManifest。
/// 可选参数为 ios-native/Resources 的目录，传入后会用真实战国剧本下达、追加、改派和撤销军令。
@main enum ArmyItinerary798Probe {
    private static func army(_ note: String?, travel: String = "moving", status: String = "idle",
                             destination: Int? = 4, aboard: Bool = false) throws -> GameState.Army {
        var fields: [String: Any] = [
            "id": "march", "name": "第七军", "nation": 2, "troops": 1234, "unit": "Infantry",
            "travel": travel, "status": status, "province": 3, "supplies": 81,
            "morale": 72, "x": 20, "y": 30, "manual": true, "embarked": aboard
        ]
        if let destination { fields["destination"] = destination }
        if let note { fields["routeNote"] = note }
        let data = try JSONSerialization.data(withJSONObject: fields)
        return try JSONDecoder().decode(GameState.Army.self, from: data)
    }

    static func main() throws {
        func read(_ a: GameState.Army, fighting: Bool = false, blocked: Bool = false, atSea: Bool = false,
                  stage: String? = nil, valid: Bool = true, paused: Bool = false, pending: Bool = false) -> ArmyItinerary {
            ArmyItinerary(army: a, fighting: fighting, blocked: blocked, atSea: atSea,
                          passageStage: stage, hasTarget: valid, paused: paused, pending: pending)
        }
        for mask in 0..<16 {
            let retreat = mask & 1 == 1
            let note = MarchRouteReading.Summary(days: 4, sea: mask & 2 != 0, mountain: mask & 4 != 0,
                                                  rough: mask & 8 != 0, landing: false).text(retreating: retreat)
            let moving = try army(note, status: retreat ? "retreating" : "idle")
            let row = read(moving)
            precondition(row.days == 4 && row.text == "本段约 4 日抵达")
            precondition(row.route.map { $0 + "，约 4 日抵达" } == note)
            precondition(read(moving, paused: true).text == "恢复后本段约 4 日抵达")
            let interrupted = [
                read(moving, fighting: true), read(moving, blocked: true), read(moving, atSea: true),
                read(moving, pending: true), read(moving, valid: false),
                read(try army(note, status: retreat ? "idle" : "retreating")),
                read(try army(note, travel: "blocked")), read(try army(note, travel: "halted")),
                read(try army(note, travel: "arrived")), read(try army(note, travel: "waiting")),
                read(try army(note, status: "fighting")), read(try army(note, destination: nil)),
                read(try army(note, destination: -1)), read(try army(note, aboard: true))
            ]
            precondition(interrupted.allSatisfy { $0.days == nil && $0.route == nil })
        }
        let afloat = try army("陆路行军，约 2 日抵达", status: "embarked")
        precondition(read(afloat, stage: "paused").text == "停航中")
        precondition(read(afloat, stage: "returning").text == "返航时间待定")
        for invalid in ["陆路行军，约 0 日抵达", "陆路行军，约 3 日抵达旧目标", "3 日内复查", "陆路撤退，约 3 日抵达",
                        "陆路行军，约 -3 日抵达", "陆路行军，约 ٣ 日抵达", String(repeating: "军", count: 300)] {
            let row = read(try army(invalid))
            precondition(row.route == nil && row.days == nil)
        }
        var slim = try army(nil)
        slim.pathSpeed = 12
        slim.pathPoints = [0, 0, 120, 120]
        slim.dispatchNote = "陆路行军，约 10 日抵达"
        precondition(read(slim).days == nil)
        print("PASS 16 terrain and direction variants, 224 interruptions, passage, invalid notes, slim frame")
        if let root = CommandLine.arguments.dropFirst().first {
            try exerciseOrders(URL(fileURLWithPath: root, isDirectory: true))
        }
    }

    private static func exerciseOrders(_ root: URL) throws {
        let atlas = root.appendingPathComponent("HistoricalAtlas")
        ContentPackRuntime.registerDirectory(root.appendingPathComponent("ContentPacks"))
        HistoricalBasemaps.registerDefaultAtlasDirectory(atlas)
        HistoricalBasemaps.loadAtlasDirectory(atlas)
        func read(_ file: String) throws -> Data { try Data(contentsOf: root.appendingPathComponent(file)) }
        try NativeEngine.loadCatalogs(traits: read("Catalog/traits.json"), nobleCultures: read("Catalog/noble-cultures.json"),
                                      cultures: read("World/cultures.json"))
        try OpeningGovernment.loadResources(read("Catalog/biome-resources.json"))
        let inputs = try MeshCatalog.loadInputs(tier: .standard20K, hotPackRoot: nil,
                                                bundleWorldURL: root.appendingPathComponent("World")).inputs
        let id = "zhanguo_260bce"
        let scenario = HistoricalScenarios.scenario(id: id)!
        let field = RegionalPlayfield.prepare(scenario, document: inputs.document, atlas: atlas)!
        var options = NativeCreation.Options(seed: "real-\(id)", template: "continents",
            count: scenario.nations.count, cityCount: scenario.provinceCount, relations: "historical")
        options.historicalScenario = scenario
        options.realisticGeography = true
        options.organicBorders = true
        options.provinceGranularity = .ultraFine
        let world = try field.withMap {
            try NativeCreation.generate(options, inputs: inputs, worldId: id, runId: "itinerary",
                topologyProvider: EmptyScenarioTopologyProvider(), deferStaticsEncoding: true)
        }
        let engine = try world.prebuiltEngine ?? NativeEngine(created: world)
        try engine.reinstallGlobals()
        engine.enableAppRules()
        let state = engine.gameState(includeLabels: false)
        let map = engine.directMap!
        try checkReport(map: map)
        for unit in state.armies where unit.troops > 0 && unit.status != "fighting" && unit.province >= 0 {
            let targets = state.owners.indices.filter { state.owners[$0] == unit.nation && $0 != unit.province }
            guard targets.count >= 2 else { continue }
            func current(_ slim: Bool = false) -> GameState.Army {
                engine.gameState(includeLabels: false, slim: slim).armies.first { $0.id == unit.id }!
            }
            func itinerary(_ row: GameState.Army) -> ArmyItinerary {
                let report = ArmyDispatch(row, state: state, map: map)
                precondition(report.origin == map.meta.provinces[row.province].name)
                if row.travel == "moving", let d = row.destination, d >= 0, d != row.province {
                    precondition(report.destination == map.meta.provinces[d].name)
                } else if row.travel == "halted" {
                    precondition(report.destination == nil && report.task == "原地停驻")
                }
                return report.itinerary(row, paused: false)
            }
            for to in targets.prefix(10) {
                guard engine.order(armyId: unit.id, provinceIndex: to).ok else { continue }
                let ordered = current()
                guard ordered.destination == to, let first = itinerary(ordered).days else { continue }
                precondition(itinerary(current(true)).days == nil)
                for next in targets.prefix(10) where next != to {
                    guard engine.rtsWaypointOrder(armyIds: [unit.id], nation: unit.nation, province: next,
                                                  defend: false, append: true).ok else { continue }
                    let queued = current()
                    precondition(queued.destination == to && itinerary(queued).days == first)
                    guard engine.order(armyId: unit.id, provinceIndex: next).ok else { continue }
                    let changed = current()
                    guard changed.destination == next, let second = itinerary(changed).days, first != second else { break }
                    precondition(engine.holdArmy(unit.id).ok)
                    let held = current()
                    precondition(held.travel != "moving" && itinerary(held).days == nil && itinerary(held).route == nil)
                    print("PASS \(id) current leg \(first) days, append unchanged, retarget \(second) days, halt cleared")
                    return
                }
            }
        }
        preconditionFailure("No two reachable orders with different estimates")
    }

    static func checkReport(map: WorldMap) throws {
        func report(_ stage: String, loaded: Bool, embarked: Bool, duplicated: Bool = false) throws -> ArmyDispatch {
            let fixture = """
            {"day":1,"date":{"year":618,"month":1,"day":1},"owners":[],"nations":[],"wars":[],"sieges":[],"events":[],
             "armies":[{"id":"a","name":"甲","nation":0,"troops":400,"unit":"army","status":"idle","travel":"moving",
                        "province":3,"destination":4,"supplies":100,"morale":90,"x":3,"y":4,"manual":false,"embarked":\(embarked)}],
             "fleets":[{"id":"f","name":"乙","nation":0,"ships":2,"crew":400,"food":3000,"hull":1,"status":"sailing",
                        "travel":"moving","x":3,"y":4,"decision":"transport","reason":"","port":0,"manual":false,"patrol":false}],
             "passages":[{"id":"t","armyId":"a","fleetId":"f","stage":"\(stage)","loaded":\(loaded),"history":[],
                          "plannedProvince":2,"destinationPortId":"new"}]}
            """
            var state = try JSONDecoder().decode(GameState.self, from: Data(fixture.utf8))
            var port = GameState.Port(province: 1, x: 3, y: 4, owner: 0, occupier: 0, value: 50)
            port.id = "new"
            state.ports = [port]
            if duplicated { state.passages = (state.passages ?? []) + (state.passages ?? []) }
            return ArmyDispatch(state.armies[0], state: state, map: map)
        }
        let waiting = try report("boarding", loaded: false, embarked: false)
        precondition(waiting.hasPassage && !waiting.needsLanding && waiting.carrier == nil)
        let sailing = try report("sailing", loaded: true, embarked: true)
        precondition(sailing.needsLanding && sailing.carrier?.id == "f")
        let paused = try report("paused", loaded: true, embarked: true)
        precondition(paused.task == "海上停航" && paused.destination == nil)
        let returning = try report("returning", loaded: true, embarked: true)
        precondition(returning.destination?.hasPrefix(map.meta.provinces[1].name) == true)
        let landing = try report("landing", loaded: false, embarked: false)
        precondition(landing.needsLanding && landing.task == "正在下船")
        let invalid = try report("sailing", loaded: true, embarked: true, duplicated: true)
        precondition(invalid.carrier == nil && invalid.destination == nil)
        let expired = try report("closed", loaded: false, embarked: false)
        precondition(!expired.atSea && !expired.hasPassage)
        print("PASS 7 passage states, port priority, inactive and conflicting assignments")
    }
}
