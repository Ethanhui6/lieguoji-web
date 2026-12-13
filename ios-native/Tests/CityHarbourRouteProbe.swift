import Foundation
import LieguojiCore

/// Standalone client. Link LieguojiCore and Render/{PassageManifest,HarbourGangway,
/// SettlementGrade,SettlementLayout,SettlementMarch,SettlementRoads,RiverBankIndex,RiverCrossings}.
/// Pass Resources and the archived 412 approved/islands-2/step-365.lgj. All orders and
/// checkpoints stay in memory. No edits to ownership, paths, troops, or voyage records.
@main enum CityHarbourRouteProbe {
    typealias Point = SIMD2<Float>
    static let army = "force-43", ship = "fleet-custom-0-6", voyage = "passage-9"
    static let port = "port-p-15-0"

    static func check(_ state: GameState, compact: Bool = false) {
        let d = state.day, manifest = PassageManifest(state)
        let a = state.armies.first { $0.id == army }!
        let f = state.fleets!.first { $0.id == ship }!
        let passage = state.passages?.first { $0.id == voyage }
        let loaded = (483...496).contains(d)
        let crossing = d == 481 || d == 482 || d == 497
        let nearGate = (382...386).contains(d) || (500...505).contains(d)
        precondition(a.nation == state.owners[15] && a.nation == f.nation && a.troops > 0)
        precondition(a.cityGate == (nearGate ? .west : nil), "wrong gate on \(d)")
        precondition(manifest.carrier(for: army) == (loaded ? ship : nil))
        precondition(manifest.passenger(on: ship) == (loaded ? army : nil))
        precondition(manifest.crossing(army) == crossing && manifest.atBerth(ship) == crossing)
        if crossing && !compact {
            let ramp = manifest.transfer(for: a)!
            precondition(ramp.province == 15 && ramp.landing == (d == 497))
            precondition(ramp.ship == Point(f.x,f.y))
        } else if !crossing { precondition(manifest.transfer(for: a) == nil) }
        if loaded {
            precondition(a.embarked == true && a.province == -1 && a.x == f.x && a.y == f.y)
            precondition(a.troops == 4800 && passage?.loaded == true && passage?.fleetId == ship)
        }
        if d >= 389 && d < 498 {
            precondition(passage?.armyId == army && manifest.trip(for: army) == passage)
        } else { precondition(manifest.trip(for: army) == nil) }
        switch d {
        case 365...381: precondition(passage == nil)
        case 382...386: precondition(a.destination == 15 && a.travel == "moving")
        case 387...388: precondition(a.province == 15 && a.destination == 3)
        case 389: precondition(passage?.stage == "requested")
        case 390...479:
            precondition(passage?.stage == "meeting" && passage?.originPortId == port)
            precondition(a.province == 15 && a.travel == (d < 401 ? "moving" : "arrived"))
        case 480:
            precondition(passage?.stage == "waiting" && passage?.reason?.contains("舰粮不足") == true)
            precondition(manifest.mark(for: army) == "候船" && manifest.mark(on: ship) == nil)
        case 481...482: precondition(manifest.mark(for: army) == "登船")
        case 483...487:
            precondition(passage?.stage == "sailing" && passage?.destinationPortId == "port-p-6-0")
            precondition(manifest.mark(on: ship) == "载军")
        case 488...496:
            precondition(passage?.stage == "returning" && passage?.destinationPortId == port)
            precondition(passage?.plannedProvince == nil && manifest.mark(on: ship) == "改港")
        case 497:
            precondition(passage?.stage == "landing" && passage?.loaded == false)
            precondition(passage?.plannedProvince == nil && passage?.destinationPortId == port)
            precondition(passage?.history.last?.portProvince == 15 && passage?.history.last?.portId == port)
            precondition(a.embarked == true && a.province == -1 && a.destination == 15)
            precondition(manifest.mark(for: army) == "离舰" && manifest.mark(on: ship) == "靠泊")
        case 498...499:
            precondition(passage?.stage == "closed" && passage?.lastTick == 59760)
            precondition(a.province == 15 && a.embarked != true && a.travel == "moving")
        case 500...504: precondition(a.manual && a.destination == 15 && a.travel == "moving")
        case 505: precondition(a.manual && a.province == 15 && a.travel == "arrived")
        case 506: precondition(a.manual && a.destination == 8 && a.travel == "moving")
        default: preconditionFailure("unexpected day \(d)")
        }
    }

    static func main() throws {
        let args = CommandLine.arguments
        precondition(args.count == 3, "Expected Resources and islands-2/step-365.lgj")
        let resources = URL(fileURLWithPath: args[1], isDirectory: true)
        func read(_ path: String) throws -> Data { try Data(contentsOf: resources.appendingPathComponent(path)) }
        try NativeEngine.loadCatalogs(traits: read("Catalog/traits.json"),
                                      nobleCultures: read("Catalog/noble-cultures.json"),
                                      cultures: read("World/cultures.json"))
        func load(_ bytes: Data) throws -> NativeEngine {
            let engine = try NativeEngine(world: bytes, requirePlayableMap: true)
            engine.enableAppRules()
            return engine
        }
        let engine = try load(Data(contentsOf: URL(fileURLWithPath: args[2])))
        let map = engine.directMap!, picker = CellPicker(map: map), layout = SettlementLayout(map)
        let city = map.meta.cities[15]
        precondition(city.name == "越后" && city.province == 15 && layout.firstCity[15] == 15)
        let camera = MapCamera(centerX: Double(city.x), centerY: Double(city.y), scale: 34)
            .oriented(heading: 0, pitch: MapCamera.tabletopPitch(at: 34))
        var capitals: [Int: Bool] = [:]
        for n in map.meta.nations where map.meta.cities.indices.contains(n.capital) {
            capitals[n.capital] = n.culture == "chinese"
        }
        let sites = layout.visible(camera: camera, viewport: (390,844), modern: false,
                                   capitals: capitals, previous: [])
        let site = sites.first { $0.city == 15 }!
        var prior: GameState?, walk: SettlementMarch?
        var cityTarget = "", cityNode = -1
        var checkpoints: [(Int,Data)] = []
        for day in 365...506 {
            if day > 365 { engine.advance(days: 1) }
            let state = engine.gameState(includeLabels: false, refreshPorts: true)
            precondition(state.day == day)
            check(state)
            check(BinaryStateWire.decode(BinaryStateWire.encode(state))!, compact: true)
            if let prior {
                let patch = BinaryStateWire.encodeLGB4Delta(previous: prior, current: state)!
                check(BinaryStateWire.decodeLGB4Delta(base: prior, delta: patch)!)
            }
            prior = state
            let a = state.armies.first { $0.id == army }!
            let path = engine.run.armyPositions.records[army]
            // At the next daily snapshot the new order is already under way.
            // Its origin and first cell must equal the preceding city endpoint.
            if day == 386 {
                cityTarget = path.destination.json
                cityNode = path.nodes.asArray.last!.asInt
            }
            if day == 387 { precondition(path.origin.json == cityTarget && path.nodes[0].asInt == cityNode) }
            if let ramp = PassageManifest(state).transfer(for: a) {
                let bridge = HarbourGangway(ship: ramp.ship, land: ramp.land, province: ramp.province,
                                            picker: picker, map: map)!
                print(day, "gangway", bridge.ship, bridge.shore, bridge.land)
            }
            if day >= 500 {
                let xy = a.pathPoints ?? []
                let points = stride(from: 0, to: xy.count-1, by: 2).map { Point(xy[$0],xy[$0+1]) }
                for frame in 0..<(day == 505 ? 61 : 1) {
                    walk = SettlementMarch.project(previous: walk, sites: [15:site], nation: a.nation,
                        province: a.travel == "moving" ? a.destination : a.province,
                        gate: a.cityGate, travel: a.travel, raw: Point(a.x,a.y), waypoints: points,
                        closingTail: false, now: Double(day)*2 + Double(frame)/60, playing: true, reduced: false)
                }
                if day < 505 { precondition(walk?.gate == .west && walk?.progress == 0) }
                if day == 505 { precondition(walk?.progress == 1 && Point(a.x,a.y) == site.anchor) }
                if day == 506 { precondition(walk?.exiting == true && walk?.gate == .south) }
                print(day, a.travel, walk!.gate, walk!.progress, walk!.position)
            }
            if [386,387,480,481,483,488,497,498,504,505,506].contains(day) {
                checkpoints.append((day,try engine.saveV4(title: "S03.5", embedStatics: true).archive))
            }
            // The unaltered expedition fights in enemy territory. A peace command
            // invalidates the hostile port, so the same ship must find a friendly berth.
            let result: (ok: Bool, reason: String)
            switch day {
            case 487: result = engine.politics(declare: false, 1, 0)
            case 499: result = engine.order(armyId: army, provinceIndex: 15)
            case 505: result = engine.order(armyId: army, provinceIndex: 8)
            default: continue
            }
            precondition(result.ok, result.reason)
            print(day, result.reason)
        }
        for (day, bytes) in checkpoints {
            let replay = try load(bytes)
            let state = replay.gameState(includeLabels: false, refreshPorts: true)
            precondition(state.day == day)
            check(state)
        }
        print("islands-2 passage-9: 142 days, 142 binary frames, 141 deltas, 11 reloads")
    }
}
