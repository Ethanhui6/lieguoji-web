import Foundation
import LieguojiCore

/// Standalone client. Link LieguojiCore and Render/PassageManifest.swift.
/// With no arguments run synthetic cases. For the archived 412 campaigns pass
/// Resources and a directory with islands-2 ship-<day>.lgj and islands-1
/// sea-36524.lgj. All replays run in memory and never rewrite the inputs.
@main enum PassageManifestProbe {
    typealias Trip = GameState.Passage
    static let army = "force-43", ship = "fleet-custom-0-6", voyage = "passage-9"

    static func binary(_ state: GameState) -> GameState {
        let result = BinaryStateWire.decode(BinaryStateWire.encode(state))!
        precondition(result.passages == state.passages)
        return result
    }

    static func delta(_ old: GameState, _ next: GameState) -> GameState {
        let patch = BinaryStateWire.encodeLGB4Delta(previous: old, current: next)!
        let result = BinaryStateWire.decodeLGB4Delta(base: old, delta: patch)!
        precondition(result.passages == next.passages && result.day == next.day)
        return result
    }

    static func checkVoyage(_ state: GameState, hasRations: Bool = true) {
        let day = state.day
        let a = state.armies.filter { $0.id == army }
        let f = (state.fleets ?? []).filter { $0.id == ship }
        let rows = (state.passages ?? []).filter { $0.id == voyage }
        precondition(a.count == 1 && f.count == 1 && rows.count == 1, "roster day \(day)")
        let unit = a[0], vessel = f[0], trip = rows[0]
        let manifest = PassageManifest(state)
        let carried = (483...624).contains(day)
        let paired = (390...625).contains(day) && day != 480
        let live = day < 626
        precondition(trip.armyId == army && unit.nation == vessel.nation)
        precondition(manifest.trip(for: army) == (live ? trip : nil))
        precondition(manifest.trip(on: ship) == (paired ? trip : nil))
        precondition(manifest.carrier(for: army) == (carried ? ship : nil))
        precondition(manifest.passenger(on: ship) == (carried ? army : nil))
        precondition(!manifest.transportIcon(for: unit), "duplicate icon day \(day)")
        precondition((trip.loaded == true) == carried)
        let crossing = day == 481 || day == 482 || day == 625
        precondition(manifest.atBerth(ship) == crossing && manifest.crossing(army) == crossing)
        let ramp = manifest.transfer(for: unit)
        // Compact frames can omit forward waypoints. Never invent a landing from the port marker.
        if crossing && (unit.pathPoints?.count ?? 0) >= 2 {
            precondition(ramp?.ship == SIMD2(vessel.x, vessel.y))
            precondition(ramp?.province == (day == 625 ? 6 : 15))
        } else { precondition(ramp == nil) }
        if day >= 479 { precondition(unit.troops == 4800) }
        if day >= 390 { precondition(trip.originPortId == "port-p-15-0") }
        if day >= 483 { precondition(trip.destinationPortId == "port-p-6-0") }
        switch day {
        case 389:
            precondition(trip.stage == "requested" && trip.fleetId == nil)
        case 390...479:
            precondition(trip.stage == "meeting" && unit.province == 15)
            if day == 479 { precondition(unit.travel == "arrived" && vessel.travel == "moving") }
        case 480:
            precondition(trip.stage == "waiting" && trip.reason?.contains("舰粮不足") == true)
            precondition(trip.fleetId == nil && trip.involves(fleet: ship))
            precondition(unit.travel == "arrived" && vessel.travel == "arrived")
            precondition(manifest.mark(for: army) == "候船" && manifest.mark(on: ship) == nil)
        case 481...482:
            precondition(trip.stage == "boarding" && unit.province == 15 && unit.travel == "moving")
            precondition(vessel.travel == "arrived" && unit.x != vessel.x)
            precondition(manifest.mark(for: army) == "登船" && manifest.mark(on: ship) == "接载")
        case 483...624:
            precondition(trip.stage == "sailing" && trip.capacity == 5000 && unit.embarked == true)
            precondition(unit.x == vessel.x && unit.y == vessel.y && unit.province == -1)
            precondition(trip.history.contains { $0.stage == "aboard" && $0.tick == 57900 })
            precondition(manifest.mark(on: ship) == "载军")
            // Compact binary frames carry the manifest, not the day-end ration slip.
            if hasRations {
                precondition(vessel.rations?.passageID == voyage && vessel.rations?.passengerDue == 160)
                precondition(vessel.rations?.passengerPaid == 160)
            }
        case 625:
            // The army is already unloaded but its first step is still a wet cell.
            precondition(trip.stage == "landing" && unit.embarked == true && trip.loaded == false)
            precondition(unit.x == vessel.x && unit.y == vessel.y && unit.province == -1)
            precondition(unit.destination == 6 && unit.travel == "moving" && vessel.travel == "arrived")
            precondition(manifest.mark(for: army) == "离舰" && manifest.mark(on: ship) == "靠泊")
        case 626...627:
            precondition(trip.stage == "closed" && trip.involves(fleet: ship) && trip.lastTick == 75120)
            precondition(unit.province == 6 && unit.embarked != true && unit.travel == "moving")
            precondition(unit.x != vessel.x && manifest.mark(for: army) == nil && manifest.mark(on: ship) == nil)
        default: preconditionFailure("unexpected day \(day)")
        }
    }

    static func checkOpen(_ state: GameState, hasRations: Bool = true) {
        let manifest = PassageManifest(state)
        let aid = "force-2476", fid = "fleet-custom-35702-203"
        let a = state.armies.first { $0.id == aid }!
        let f = state.fleets!.first { $0.id == fid }!
        let trip = manifest.trip(for: aid)!
        precondition(state.day == 36524 && trip.id == "passage-411" && trip.stage == "sailing")
        precondition(trip.loaded == true && manifest.trip(on: fid) == trip)
        precondition(manifest.carrier(for: aid) == fid && manifest.passenger(on: fid) == aid)
        precondition(a.troops == 4200 && a.x == f.x && a.y == f.y && f.travel == "moving")
        if hasRations { precondition(f.rations?.passengerDue == 140 && f.rations?.passengerPaid == 140) }
        let waiting = manifest.trip(for: "force-2478")!
        precondition(waiting.id == "passage-420" && waiting.stage == "meeting")
        precondition(manifest.carrier(for: waiting.armyId) == nil && manifest.trip(on: waiting.fleetId!) == waiting)
    }

    static func archives(resources: URL, fixtures: URL) throws {
        func read(_ path: String) throws -> Data { try Data(contentsOf: resources.appendingPathComponent(path)) }
        try NativeEngine.loadCatalogs(traits: read("Catalog/traits.json"),
                                      nobleCultures: read("Catalog/noble-cultures.json"),
                                      cultures: read("World/cultures.json"))
        func load(_ file: String) throws -> NativeEngine {
            let engine = try NativeEngine(world: Data(contentsOf: fixtures.appendingPathComponent(file)),
                                          requirePlayableMap: true)
            engine.enableAppRules()
            return engine
        }
        let engine = try load("ship-389.lgj")
        var previous: GameState?
        for day in 389...627 {
            if day != 389 { engine.advance(days: 1) }
            let state = engine.gameState(includeLabels: false, refreshPorts: true)
            precondition(state.day == day)
            checkVoyage(state)
            checkVoyage(binary(state), hasRations: false)
            if let previous { checkVoyage(delta(previous, state)) }
            previous = state
            if day == 480 || day == 625 {
                let portID = day == 480 ? "port-p-15-0" : "port-p-6-0"
                let port = state.ports!.first { $0.id == portID }!
                let f = state.fleets!.first { $0.id == ship }!
                precondition(port.traffic?.berthed.contains(ship) == true)
                precondition(hypot(port.x-f.x, port.y-f.y) > 6)
            }
        }
        print("islands-2 passage-9: 239 days, 239 full frames, 238 deltas, 142 days aboard")
        for day in [390,479,480,481,482,483,487,530,624,625,626,627] {
            let state = try load("ship-\(day).lgj").gameState(includeLabels: false)
            precondition(state.day == day)
            checkVoyage(state)
            checkVoyage(binary(state), hasRations: false)
        }
        let century = try load("sea-36524.lgj")
        let route = century.run.fleetPositions.records["fleet-custom-35702-203"]
        precondition(route.leg.asInt == 29 && route.nodes.length == 53)
        let state = century.gameState(includeLabels: false)
        checkOpen(state)
        checkOpen(binary(state), hasRations: false)
        print("12 checkpoint reloads, islands-1 passage-411 still in transit (29/53), passage-420 meeting")
    }

    // Decode through the public schema so this test can also run without any save files.
    static func synthetic() throws {
        let fixture = """
        {"day":1,"date":{"year":618,"month":1,"day":1},"owners":[],"nations":[],"wars":[],"sieges":[],"events":[],
         "armies":[{"id":"a","name":"A","nation":0,"troops":400,"unit":"army","status":"idle","travel":"arrived",
                    "province":-1,"supplies":100,"morale":90,"x":3,"y":4,"manual":false,"embarked":true}],
         "fleets":[{"id":"f","name":"F","nation":0,"ships":2,"crew":400,"food":3000,"hull":1,"status":"sailing",
                    "travel":"moving","x":3,"y":4,"decision":"transport","reason":"","port":0,"manual":false,"patrol":false}],
         "passages":[{"id":"t","armyId":"a","fleetId":"f","stage":"sailing","loaded":true,"capacity":2000,
                      "history":[{"stage":"meeting","fleetId":"old","tick":1},{"stage":"sailing","fleetId":"f","tick":2}]}]}
        """
        let base = try JSONDecoder().decode(GameState.self, from: Data(fixture.utf8))
        let passage = base.passages![0], unit = base.armies[0], fleet = base.fleets![0]
        func changing<T: Codable>(_ value: T, _ updates: [String: Any]) throws -> T {
            let encoded = try JSONEncoder().encode(value)
            var fields = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
            fields.merge(updates) { _, new in new }
            return try JSONDecoder().decode(T.self, from: JSONSerialization.data(withJSONObject: fields))
        }
        func detached(_ state: GameState) {
            let m = PassageManifest(state)
            for a in state.armies { precondition(m.carrier(for: a.id) == nil) }
            for f in state.fleets ?? [] { precondition(m.passenger(on: f.id) == nil) }
            precondition(m.passenger(on: "f") == nil && m.carrier(for: "a") == nil)
        }
        func loaded(_ state: GameState) {
            let m = PassageManifest(state)
            precondition(m.carrier(for: "a") == "f" && m.passenger(on: "f") == "a")
            precondition(m.trip(for: "a")?.id == "t" && m.trip(on: "f")?.id == "t")
            precondition(m.trip(on: "old") == nil && m.passenger(on: "old") == nil)
            precondition(!m.transportIcon(for: unit))
        }
        loaded(binary(base))
        for stage in ["aboard","sailing","offshore","returning","paused"] {
            var state = base
            state.passages = [try changing(passage, ["stage":stage])]
            if stage == "returning" { state.passages![0].destinationPortId = "alternate" }
            if stage == "paused" { state.armies = [try changing(unit, ["manual":true])] }
            loaded(delta(base, state))
            loaded(binary(state))
            for flag in [false, nil] as [Bool?] {
                state.passages![0].loaded = flag
                detached(state)
            }
        }
        for stage in ["requested","gather","meeting","boarding","landing","waiting"] {
            var state = base
            state.passages = [try changing(passage, ["stage":stage, "loaded":false])]
            if stage == "waiting" { state.passages![0].fleetId = nil }
            detached(state)
            let m = PassageManifest(state)
            precondition(m.trip(for: "a")?.stage == stage && !m.transportIcon(for: unit))
            if stage == "waiting" { precondition(m.trip(on: "f") == nil) }
            state.passages![0].loaded = true
            detached(state)
        }

        // A return voyage clears the original target. Only the actual port
        // and the army's next destination may identify its new bank.
        var back = base
        back.armies = [try changing(unit, ["travel":"moving","pathPoints":[4,6],"destination":15])]
        back.fleets = [try changing(fleet, ["travel":"arrived"])]
        back.passages = [try changing(passage, ["stage":"landing","loaded":false,"destinationPortId":"return"])]
        var pier = GameState.Port(province:15,x:44,y:66,owner:0,occupier:0,value:1)
        pier.id = "return"
        back.ports = [pier]
        let ramp = PassageManifest(back).transfer(for:back.armies[0])
        precondition(ramp == ShoreTransfer(ship:SIMD2(3,4),land:SIMD2(4,6),province:15,landing:true))
        for ports in [[], [pier,pier], [try changing(pier,["id":"old"])], [try changing(pier,["province":7])]] {
            back.ports = ports
            precondition(PassageManifest(back).transfer(for:back.armies[0]) == nil)
        }

        // Cancellation is recorded as a closed trip, never as a current assignment.
        var closed = try changing(passage, ["stage":"closed", "id":"previous", "reason":"岸上改令"])
        closed.loaded = nil
        closed.capacity = nil
        closed.fleetId = nil
        var history = try changing(base, ["day":2])
        history.passages = [closed]
        precondition(closed.involves(fleet: "f"))
        let cancelled = delta(base, history)
        detached(cancelled)
        precondition(PassageManifest(cancelled).trip(for: "a") == nil)
        history.fleets!.append(try changing(fleet, ["id":"old"]))
        for rows in [[closed,passage],[passage,closed]] {
            history.passages = rows
            loaded(binary(history))
            loaded(delta(cancelled, history))
        }
        history.passages = nil
        let legacy = delta(history, history)
        precondition(PassageManifest(legacy).transportIcon(for: unit))
        detached(delta(base, legacy))

        for edits: [String: Any] in [["nation":2],["ships":0],["status":"lost"],["id":"other"]] {
            var state = base
            state.fleets = [try changing(fleet, edits)]
            detached(state)
            precondition(PassageManifest(state).trip(on: "f") == nil)
        }
        for edits: [String: Any] in [["nation":-1],["troops":0],["status":"destroyed"],["id":"other"]] {
            var state = base
            state.armies = [try changing(unit, edits)]
            detached(state)
            precondition(PassageManifest(state).trip(for: "a") == nil)
        }
        for edits: [String: Any] in [["stage":"missing"],["id":""],["armyId":""],["fleetId":"wrong"]] {
            var state = base
            state.passages = [try changing(passage, edits)]
            detached(state)
            precondition(PassageManifest(state).trip(on: "f") == nil)
        }
        var duplicate = base
        duplicate.armies.append(unit)
        detached(duplicate)
        duplicate = base
        duplicate.fleets!.append(fleet)
        detached(duplicate)
        // A lost, empty or foreign second record is just as ambiguous as a
        // live duplicate. Never let roster ordering decide who carries a unit.
        for changes: [String:Any] in [["status":"lost"],["ships":0],["nation":1]] {
            let stale = try changing(fleet,changes)
            for pair in [[stale,fleet],[fleet,stale]] {
                var copy = base
                copy.fleets = pair
                detached(copy)
                precondition(PassageManifest(copy).trip(on:"f") == nil)
            }
        }
        for stage in ["boarding","landing"] {
            var state = base
            state.passages = [try changing(passage,["stage":stage,"loaded":false])]
            let berthed = try changing(fleet,["travel":"arrived"])
            state.fleets = [berthed]
            precondition(PassageManifest(binary(state)).crossing("a"))
            for boats in [[],[fleet],[try changing(berthed,["status":"lost"])],[berthed,berthed]] {
                state.fleets = boats
                let manifest = PassageManifest(state)
                precondition(!manifest.crossing("a") && !manifest.atBerth("f"))
                precondition(manifest.transfer(for:unit) == nil)
                precondition(manifest.mark(on:"f") == nil && manifest.mark(for:"a") == nil)
            }
        }
        for edits in [["id":"u","fleetId":"g"],["id":"u","armyId":"b"],["armyId":"b","fleetId":"g"]] {
            var state = base
            state.armies.append(try changing(unit, ["id":"b"]))
            state.fleets!.append(try changing(fleet, ["id":"g"]))
            let second = try changing(passage, edits)
            for rows in [[passage,second],[second,passage]] {
                state.passages = rows
                detached(state)
            }
        }
        // A roster delta can omit both unchanged participants. Resolve before
        // joining the fresh manifest, and honour independent removal lists.
        for removed in ["none","a","f"] {
            var partial = base
            partial.armies = []
            partial.fleets = []
            partial.armyDeltaMode = true
            partial.fleetDeltaMode = true
            if removed == "a" { partial.removedArmyIds = ["a"] }
            if removed == "f" { partial.removedFleetIds = ["f"] }
            var state = binary(partial)
            state.resolveUnitUpdates(from: base)
            if removed == "none" { loaded(state) } else { detached(state) }
        }
        print("Synthetic stages, history, conflicting assignments and full/delta roster checks passed")
    }

    static func main() throws {
        try synthetic()
        let args = CommandLine.arguments
        if args.count == 1 { return }
        precondition(args.count == 3, "Usage: PassageManifestProbe [Resources fixtures]")
        try archives(resources: URL(fileURLWithPath: args[1]), fixtures: URL(fileURLWithPath: args[2]))
    }
}
