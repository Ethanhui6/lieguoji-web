import Foundation
import LieguojiCore

/// 单独链接 LieguojiCore。
/// 参数为 ios-native/Resources 路径和 zhanguo_260bce 或 modern_2025。
@main enum ArmyOrders798Probe {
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
        let service = EngineService()
        let opened = service.handle("open", ["requirePlayableMap": true, "withoutMap": true], payload: engine.save())
        precondition(opened.ok, opened.reason)
        // 与 NativeHost 一致，open 会重装引擎全局量，需再开启正式 App 规则。
        service.engine!.enableAppRules()
        verify(service, id: id)
    }

    static func verify(_ service: EngineService, id: String) {
        typealias Army = GameState.Army
        let engine = service.engine!
        let initial = engine.gameState(includeLabels: false)
        // 两个 20K 试验世界都从第二支军队开始，再解散其前一支，让原下标指向第三支。
        precondition(initial.armies.count >= 3)
        let selected = initial.armies[1]
        let other = initial.armies[0]
        let key = selected.id
        let nation = selected.nation
        let candidates = initial.owners.indices.filter {
            initial.owners[$0] == nation && $0 != selected.province
        }
        precondition(candidates.count >= 2 && key != other.id)
        let p = candidates.first!, q = candidates.last!
        var checks = 0
        func army(_ state: GameState) -> Army {
            let found = state.armies.filter { $0.id == key }
            precondition(found.count == 1 && found[0].nation == nation)
            return found[0]
        }
        func command(_ kind: String, _ arguments: [String: Any] = [:]) -> Army {
            var request: [String: Any] = ["armyId": key, "directState": true]
            request.merge(arguments) { _, new in new }
            let reply = service.handle(kind, request)
            precondition(reply.ok, kind + " " + reply.reason)
            return army(reply.gameState!)
        }
        func check(_ a: Army, target: Int?, previous: Army? = nil, _ tag: String) {
            let slim = engine.gameState(includeLabels: false, slim: true)
            let live = army(slim)
            let full = army(engine.gameState(includeLabels: false))
            let route = engine.route(armyId: key)

            precondition(live.travel == a.travel && live.manual && live.manual == a.manual)
            precondition([live, a, full].allSatisfy { ($0.destination ?? -1) == (target ?? -1) }, tag + " destination")
            precondition(full.x == live.x && full.y == live.y && a.x == live.x && a.y == live.y)
            precondition(full.province == live.province && a.province == live.province)
            precondition(full.pathHash == live.pathHash && a.pathHash == live.pathHash)
            precondition(!route.isEmpty && abs(Float(route[0][0]) - live.x) < 0.01 && abs(Float(route[0][1]) - live.y) < 0.01)
            if let previous {
                precondition(live.x == previous.x && live.y == previous.y && live.province == previous.province)
            }
            if target != nil {
                precondition(live.travel == "moving" && live.pathHash != nil && route.count > 1)
                precondition(full.routeNote?.contains("日抵达") == true && full.routeNote == a.routeNote)
                precondition(engine.selectedMarchNote(for: live, day: slim.day) == full.routeNote, tag + " ETA mismatch")
                precondition(engine.selectedMarchNote(for: live, day: slim.day + 1) == nil)
            } else {
                precondition(live.travel == "halted" && route.count == 1)
                precondition(live.pathHash == nil && live.pathPoints == nil && live.pathSpeed == nil)
                precondition(full.routeNote == nil && live.routeNote == nil && full.dispatchNote == nil)
                precondition(engine.selectedMarchNote(for: live, day: slim.day) == nil)
            }
            checks += 1
        }
        let first = command("order", ["province": p])
        check(first, target: p, previous: selected, "first")
        let untouched = engine.gameState(includeLabels: false).armies[0]
        precondition(other.id == untouched.id && other.travel == untouched.travel && other.manual == untouched.manual)
        precondition(!service.handle("order", ["armyId": key, "province": initial.owners.count]).ok)
        check(first, target: p, previous: first, "rejected")
        let retired = service.handle("disbandArmy", ["armyId": other.id, "directState": true])
        precondition(retired.ok, retired.reason)
        let shifted = retired.gameState!
        precondition(shifted.armies[0].id == key && shifted.armies[1].id != key)
        precondition(!service.handle("order", ["armyId": other.id, "province": p]).ok)
        check(army(shifted), target: p, previous: first, "renumber")
        engine.advance(days: 1)
        // 先查精简帧，不得靠同日全帧预热。
        let nextSlim = engine.gameState(includeLabels: false, slim: true)
        let cold = engine.selectedMarchNote(for: army(nextSlim), day: nextSlim.day)
        let movedState = engine.gameState(includeLabels: false)
        let moved = army(movedState)
        precondition(cold != nil && cold == moved.routeNote)
        precondition(movedState.day > initial.day && (moved.x != first.x || moved.y != first.y))
        check(moved, target: p, "day")
        precondition(engine.selectedMarchNote(for: first, day: initial.day) == nil)
        precondition(engine.selectedMarchNote(for: first, day: movedState.day) == nil)
        let auto = command("armyManual", ["manual": false])
        precondition(!auto.manual && auto.destination == p)
        precondition(engine.selectedMarchNote(for: moved, day: movedState.day) == nil)
        precondition(engine.selectedMarchNote(for: auto, day: movedState.day) == auto.routeNote)
        let resumed = command("armyManual", ["manual": true])
        precondition(engine.selectedMarchNote(for: auto, day: movedState.day) == nil)
        check(resumed, target: p, previous: moved, "manual")
        let queued = command("rtsWaypoint", ["armyIds": [key], "nation": nation, "province": q, "defend": false, "append": true])
        precondition(engine.run.regimes.armyWaypoints[key].asArray.map(\.asInt) == [q])
        check(queued, target: p, previous: moved, "queue")
        let redirected = command("order", ["province": q])
        precondition(redirected.pathHash != first.pathHash && engine.run.regimes.armyWaypoints[key].asArray.isEmpty)
        check(redirected, target: q, previous: moved, "redirect")
        precondition(engine.selectedMarchNote(for: queued, day: movedState.day) == nil)
        let stopped = command("order", ["province": -1])
        check(stopped, target: nil, previous: redirected, "halt")
        precondition(engine.selectedMarchNote(for: redirected, day: movedState.day) == nil)
        engine.advance(days: 1)
        check(army(engine.gameState(includeLabels: false)), target: nil, previous: stopped, "stationary")
        let second = command("order", ["province": p])
        check(second, target: p, previous: stopped, "restart")
        let held = command("holdArmy")
        check(held, target: nil, previous: second, "hold")
        let third = command("order", ["province": q])
        check(third, target: q, previous: held, "resume")
        let withdrawal = command("retreat", ["province": p])
        precondition(withdrawal.status == "retreating")
        check(withdrawal, target: p, previous: third, "retreat")
        let batchHalt = command("rtsHalt", ["armyIds": [key], "nation": nation])
        check(batchHalt, target: nil, previous: withdrawal, "batch")
        let spare = engine.gameState(includeLabels: false).armies[1]
        precondition(spare.id != key)
        let copy = EngineService()
        let restored = copy.handle("open", ["requirePlayableMap": true, "withoutMap": true], payload: engine.save())
        precondition(restored.ok, restored.reason)
        copy.engine!.enableAppRules()
        let reloaded = army(copy.engine!.gameState(includeLabels: false))
        precondition(reloaded.travel == "halted" && reloaded.manual && (reloaded.destination ?? -1) < 0)
        precondition(reloaded.x == batchHalt.x && reloaded.y == batchHalt.y)
        print("PASS \(id) \(checks) order checks, stable identity, ETA, control, queue, retreat, 3 halt paths and save/load")
    }
}
