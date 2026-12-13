import Foundation
@testable import LieguojiCore

/// Standalone replay against the archived islands-1 day 1893 and islands-2
/// day 645 saves. Run with the same inputs on the parent and the candidate.
/// Compare the two day-1895 JSON exports as objects, ignoring dictionary order.
/// The snapshots are read only. The optional legacy switch is for the parent.
@main enum IslandOrdersProbe {
    static func main() throws {
        let args = CommandLine.arguments
        precondition(args.count == 5 || (args.count == 6 && args[5] == "--legacy"),
                     "IslandOrdersProbe Resources islands1-1893.lgj islands2-645.lgj result.json [--legacy]")
        let legacy = args.count == 6
        let resources = URL(fileURLWithPath: args[1], isDirectory: true)
        func data(_ file: String) throws -> Data {
            try Data(contentsOf: resources.appendingPathComponent(file))
        }
        try NativeEngine.loadCatalogs(traits: data("Catalog/traits.json"),
                                     nobleCultures: data("Catalog/noble-cultures.json"),
                                     cultures: data("World/cultures.json"))
        func load(_ bytes: Data) throws -> NativeEngine {
            let engine = try NativeEngine(world: bytes, requirePlayableMap: true)
            engine.enableAppRules()
            return engine
        }
        let travel = try load(Data(contentsOf: URL(fileURLWithPath: args[2])))
        precondition(travel.run.world.day.asInt == 1893)
        travel.advance(days: 1)
        travel.advance(days: 1)
        precondition(travel.run.world.day.asInt == 1895 && travel.run.clock.tick.asInt == 227400)
        let result = travel.run.jsonData(reserveCapacity: 2_000_000)
        try result.write(to: URL(fileURLWithPath: args[4]), options: .withoutOverwriting)

        // An AI preview is held for the very next issue. It must not make
        // an otherwise legal manual move require a second tap.
        if !legacy {
            let preview = try load(Data(contentsOf: URL(fileURLWithPath: args[2])))
            preview.advance(days: 1)
            let r = preview.run
            let action = ArmyOrders.Action.move(province: 15, retreat: false)
            for id in ["force-183","force-185","force-186","force-187","force-191","force-199"] {
                let refusal = ArmyOrders.reason(r, id, action)
                precondition(refusal?.contains("护航") == true)
                guard case .success(let first) = ArmyOrders.resolve(r, id, action, player: true),
                      case .success(let again) = ArmyOrders.resolve(r, id, action, player: true) else {
                    preconditionFailure("Manual order inherited AI refusal for \\(id)")
                }
                precondition(first.travel.nodes.length > 1 && first.travel.nodes.json == again.travel.nodes.json)
                precondition(ArmyOrders.reason(r, id, action) == refusal)
            }
            print("Six immediate manual route checks passed, autonomous escort policy unchanged")
        }

        // Loading the second world must not carry permissions from the first.
        let landing = try load(Data(contentsOf: URL(fileURLWithPath: args[3])))
        precondition(landing.run.world.day.asInt == 645)
        let bridge = Armies.bridge!
        landing.advance(days: 1)
        let r = landing.run
        for (id, registered, cell) in [("force-43", "p-17", 1480), ("force-71", "p-1", 1408)] {
            let archive = r.armyRetirement.records[id]
            precondition(archive.army.provinceId.optionalString == registered)
            let actual = bridge.graph.location(bridge.travel(archive.travel)).cell
            precondition(actual == cell && bridge.graph.provinces[actual] == 6)
            let reports = r.regimes.armyRemovals.asArray.filter { $0.id.optionalString == id }
            precondition(reports.count == 1 && reports[0].reason.optionalString == "combat")
            precondition(reports[0].day.asInt == 645)
            precondition(reports[0].provinceId.optionalString == (legacy ? registered : "p-6"))
            print(id, "actual", actual, "registered", registered, "reported", reports[0].provinceId.asString)
        }
        let saved = try landing.saveV4(title: "Island orders", embedStatics: true).archive
        let loaded = try load(saved)
        let state = loaded.gameState(includeLabels: false)
        precondition(state.day == 646)
        for (id, original) in [("force-43",17), ("force-71",1)] {
            let item = state.removedArmies?.first { $0.id == id }
            precondition(item?.province == (legacy ? original : 6))
        }
        print("Two island worlds, retirements and V4 report locations passed")
    }
}
