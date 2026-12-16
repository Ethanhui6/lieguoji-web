import Foundation
import XCTest
@testable import LieguojiCore

/// The two land paths share their endpoints. A short pass and a low valley
/// compete; the fifth cell is a sea half-face sharing the ridge's face index.
final class LandformMarchTests: XCTestCase {
    private func diamond(seaY: Double = -6) throws -> TravelGraph {
        let xy: [(Double, Double)] = [(0,0), (10,0), (20,0), (10,5), (10,seaY)]
        let edges = [[1,3,4], [0,2], [1,3,4], [0,2], [0,2]]
        return try graph(xy, edges: edges, faces: [0,1,2,3,1], provinces: [0,1,2,3,-1], targets: [0,1,2,3])
    }

    private func graph(_ xy: [(Double, Double)], edges: [[Int]], faces: [Int], provinces: [Int], targets: [Int]) throws -> TravelGraph {
        var d = Data()
        func write<T: FixedWidthInteger>(_ x: T) {
            withUnsafeBytes(of: x.littleEndian) { d.append(contentsOf: $0) }
        }
        func real(_ x: Double) { write(x.bitPattern) }
        for v: Int32 in [0x5654474c, 3, Int32(xy.count), Int32(edges.reduce(0) { $0 + $1.count }), Int32(targets.count), 4] { write(v) }
        var start: Int32 = 0
        for i in xy.indices {
            write(Int32(i)); write(Int32(faces[i])); write(Int32(provinces[i]))
            real(xy[i].0); real(xy[i].1); write(start)
            start += Int32(edges[i].count)
        }
        write(start)
        for i in xy.indices {
            let (x,y) = xy[i]
            for j in edges[i] {
                let (u,v) = xy[j], distance = hypot(x-u, y-v)
                write(Int32(j)); real((x+u)/2); real((y+v)/2); real(distance); real(distance)
            }
        }
        for i in targets { d.append(0); d.append(0); real(xy[i].0); real(xy[i].1) }
        d.append(contentsOf: [4,4,4,4])
        return try TravelGraph(data: d)
    }

    func testEstimateWalksGatesAndReusesOnlyUnchangedTail() throws {
        let g = try diamond()
        let base = 0.15, tick = 0.05
        func read(_ t: ArmyTravel, previous: MarchEstimate? = nil, speed: Double = 1) -> MarchEstimate? {
            let key = NativeEngine.RouteNoteKey(travel: t, baseSpeed: base, unitSpeed: speed,
                                                secondsPerTick: tick, retreating: false)
            return MarchEstimate.read(key, graph: g, previous: previous)
        }
        var t = ArmyTravel(origin: g.centers[0], nodes: [0, 1, 2])
        let full = try XCTUnwrap(read(t))
        let perTick = ForceMotion.armySpeed(base: base, unitSpeed: 1, cell: 0, graph: g, secondsPerTick: tick)
        func expected(_ d: Double) -> String { "约 \(Int(ceil(d / perTick / Double(SimState.ticksPerDay)))) 日" }
        XCTAssertTrue(full.note.contains(expected(20)), full.note)
        t.crossed = true
        t.offset = 7
        let part = try XCTUnwrap(read(t, previous: full))
        XCTAssertTrue(part.note.contains(expected(13)), part.note)
        XCTAssertEqual(part.note, read(t)?.note)
        XCTAssertEqual(read(t, previous: part, speed: 2)?.note, read(t, speed: 2)?.note)
        t.nodes = [0, 4, 2]
        let sea = try XCTUnwrap(read(t, previous: part))
        XCTAssertTrue(sea.note.contains("渡海"))
        XCTAssertEqual(sea.note, read(t)?.note)
        t.leg = 1
        t.offset = 8
        let ashore = try XCTUnwrap(read(t, previous: sea))
        XCTAssertFalse(ashore.note.contains("渡海"))
        t.nodes = [0, 4, 500]
        XCTAssertNil(read(t, previous: ashore))
        t = ArmyTravel(origin: g.centers[0], nodes: [0])
        t.status = .moving
        t.destination = TravelPoint(x: 2, y: 0)
        XCTAssertTrue(try XCTUnwrap(read(t)).note.contains(expected(2)))
        t.offset = .nan
        XCTAssertNil(read(t))
    }

    func testSixtyDayOldSaveCannotSkipBlockedReturnLeg() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let enabled = UnitKinds.enabled, temper = DeclarationEngine.temper, pact = DeclarationEngine.pact
        let stance = DeclarationEngine.stance, autonomy = ArmyAutonomy.temper
        let priorSea = Naval.sea, priorBridge = Armies.bridge, homes = Armies.homeCells, borders = CombatReader.borders
        defer {
            Session.uninstall()
            Naval.sea = priorSea
            Naval.clearCaches()
            Armies.bridge = priorBridge
            Armies.homeCells = homes
            CombatReader.borders = borders
            UnitKinds.enabled = enabled
            DeclarationEngine.temper = temper
            DeclarationEngine.pact = pact
            DeclarationEngine.stance = stance
            ArmyAutonomy.temper = autonomy
            ArmyOrders.clearWarPlanCache()
            WorldSoA.clearSharedCache()
        }
        let engine = try NativeEngine(world: Data(contentsOf: dir.appendingPathComponent("Golden/bridge-world.json")))
        engine.enableAppRules()
        let r = engine.run, provinces = r.world.provinces.asArray
        let army = try XCTUnwrap(r.world.armies.asArray.first { $0.status.asString == "idle" })
        let id = army.id.asString, nation = army.nationId.asString
        let other = try XCTUnwrap(r.world.nations.asArray.first { $0.id.asString != nation })
        r.world.armies = .array([army])
        r.world.statecraft.relations = .array()
        r.voyages.manualArmies = .array()
        r.battles.engagements = .array()
        r.forceContacts.pairs = .array()
        r.reorganization.active.delete(id)
        for p in provinces { p.controller = other.id.clone(); p.legalOwner = other.id.clone() }
        provinces[2].controller = JS(nation)
        provinces[2].legalOwner = JS(nation)
        army.status = JS("retreating")
        army.provinceId = provinces[0].id.clone()
        r.tactics.forces[id].homeId = provinces[2].id.clone()
        let xy: [(Double, Double)] = [(0,0), (10,0), (20,0), (30,0)]
        func install(_ edges: [[Int]]) throws -> ForceBridge {
            let g = try graph(xy, edges: edges, faces: [0,1,2,3], provinces: [0,1,2,3], targets: [0,1,2,3])
            let bridge = ForceBridge(graph: g)
            Armies.bridge = bridge
            Armies.homeCells = Dictionary(uniqueKeysWithValues: (0..<4).map { (provinces[$0].id.asString, $0) })
            Naval.sea = nil
            ArmyOrders.clearWarPlanCache()
            WorldSoA.clearSharedCache()
            RunWindow.noteTravelRecordMutation()
            return bridge
        }
        let closed = try install([[1], [0], [3], [2]])
        let rec = JS.object(), row = r.armyAutonomy.armies[id]
        rec.version = JS(1)
        rec.armyId = JS(id)
        let start = closed.graph.centers[0]
        closed.write(.stationed(at: start, cell: 0), to: rec)
        r.armyPositions.records[id] = rec
        r.clock.tick = JS(61 * 120)
        row.strandedTick = JS(0)
        row.nextTick = JS(0)
        row.decision = JS("no-route")
        let before = rec.jsonData()
        ArmyOrders.selection(r, [id])
        XCTAssertEqual(r.armyPositions.records[id].jsonData(), before)
        XCTAssertEqual(army.provinceId.asString, provinces[0].id.asString)
        XCTAssertEqual(army.status.asString, "retreating")
        XCTAssertEqual(row.decision.optionalString, "no-route")
        XCTAssertTrue(row.strandedTick.isNull)
        XCTAssertTrue(row.orderReceipts.isNull)
        XCTAssertGreaterThan(row.nextTick.asInt, r.clock.tick.asInt)
        let open = try install([[1], [0,2], [1,3], [2]])
        r.clock.tick = row.nextTick.clone()
        ArmyOrders.selection(r, [id])
        let trip = open.travel(r.armyPositions.records[id])
        XCTAssertEqual(trip.origin, start)
        XCTAssertEqual(trip.nodes, [0,1,2])
        XCTAssertEqual(trip.status, .moving)
        XCTAssertEqual(row.orderReceipts.length, 1)
        XCTAssertEqual(row.orderReceipts[0].source.optionalString, "retreat")
    }

    func testEveryIslandDepartureNeedsItsOwnUsablePort() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let enabled = UnitKinds.enabled, temper = DeclarationEngine.temper, pact = DeclarationEngine.pact
        let stance = DeclarationEngine.stance, autonomy = ArmyAutonomy.temper
        let originalSea = Naval.sea, originalBridge = Armies.bridge, homes = Armies.homeCells, borders = CombatReader.borders
        defer {
            Session.uninstall()
            Naval.sea = originalSea
            Naval.clearCaches()
            Armies.bridge = originalBridge
            Armies.homeCells = homes
            CombatReader.borders = borders
            UnitKinds.enabled = enabled
            DeclarationEngine.temper = temper
            DeclarationEngine.pact = pact
            DeclarationEngine.stance = stance
            ArmyAutonomy.temper = autonomy
        }
        let engine = try NativeEngine(world: Data(contentsOf: dir.appendingPathComponent("Golden/bridge-world.json")))
        engine.enableAppRules()
        let r = engine.run
        let g = try graph([(0,0),(10,0),(20,0),(30,0),(40,0)], edges: [[1],[0,2],[1,3],[2,4],[3]],
                          faces: [0,0,1,1,2], provinces: [0,-1,1,-1,2], targets: [0,2,4])
        let bridge = ForceBridge(graph: g)
        Armies.bridge = bridge
        let a = try XCTUnwrap(r.world.armies.asArray.first { $0.status.asString == "idle" })
        let id = a.id.asString, nation = a.nationId.asString, provinces = r.world.provinces.asArray
        let stranger = try XCTUnwrap(r.world.nations.asArray.first { !RunWindow.access(r, nation, $0.id.asString) })
        r.world.armies = .array([a])
        r.navy.fleets = .array()
        r.forceContacts.pairs = .array()
        r.battles.engagements = .array()
        r.portControl.ports = .object()
        r.regimes.blockadedPorts = .object()
        a.provinceId = provinces[0].id.clone()
        for i in 0...2 { provinces[i].controller = JS(nation) }
        func position(_ t: ArmyTravel) {
            let rec = JS.object()
            rec.version = JS(1); rec.armyId = JS(id)
            bridge.write(t, to: rec)
            r.armyPositions.records[id] = rec
            RunWindow.noteTravelRecordMutation()
        }
        let sea = JS.object()
        sea.components = .array([JS(0),JS(1),JS(2)])
        sea.ports = .array()
        func open(_ province: Int, _ node: Int) {
            let pid = provinces[province].id.asString
            let control = JS.object()
            control.landOwnerId = JS(nation)
            control.occupierId = JS(nation)
            r.portControl.ports[pid] = control
            sea.ports.push(.array([JS("port-\(province)-\(node)"),JS(pid),JS(node),JS(0),JS(0)]))
            Naval.sea = Naval.Sea(sea)
            Vassals.bump(r.portControl)
        }
        open(0,0)
        position(.stationed(at: g.centers[0], cell: 0))
        XCTAssertFalse(engine.order(armyId: id, provinceIndex: 2).ok)
        position(.stationed(at: g.centers[1], cell: 1))
        XCTAssertFalse(engine.order(armyId: id, provinceIndex: 2).ok)
        position(.stationed(at: g.centers[0], cell: 0))
        open(1,0) // A port facing only the first sea cannot serve the second.
        XCTAssertFalse(engine.order(armyId: id, provinceIndex: 2).ok)
        position(.stationed(at: g.centers[0], cell: 0))
        open(1,1)
        let order = engine.order(armyId: id, provinceIndex: 2)
        XCTAssertTrue(order.ok, order.reason)
        let route = bridge.travel(r.armyPositions.records[id])
        XCTAssertEqual(route.nodes, [0,1,2,3,4])
        let port = r.portControl.ports[provinces[1].id.asString]
        port.occupierId = stranger.id.clone()
        Vassals.bump(r.portControl)
        func advanceToStop() {
            for _ in 0..<12 {
                _ = RunWindow.motion(r, seconds: 2000)
                if r.armyPositions.records[id].status.asString != "moving" { break }
            }
        }
        advanceToStop()
        let waiting = bridge.travel(r.armyPositions.records[id])
        XCTAssertEqual(waiting.status, .blocked)
        XCTAssertEqual(g.location(waiting).cell, 2)
        XCTAssertEqual(waiting.nodes, route.nodes)
        func readOrder(slim: Bool = false) throws -> GameState.Army {
            try XCTUnwrap(engine.gameState(includeLabels: false, slim: slim).armies.first { $0.id == id })
        }
        let recordBeforeReading = r.armyPositions.records[id].json
        let stranded = try readOrder()
        XCTAssertEqual(stranded.destination, 2)
        XCTAssertTrue(stranded.routeNote?.contains("出发港已被占领") == true, stranded.routeNote ?? "missing")
        for slim in [true, false, true] {
            let reread = try readOrder(slim: slim)
            XCTAssertEqual(reread.destination, 2)
            XCTAssertEqual(reread.routeNote, stranded.routeNote)
        }
        // The ship can no longer reach the next sea. Do not reuse the old reason for this stationary unit.
        let disconnected = sea.clone()
        disconnected.ports = .array(Array(sea.ports.asArray.prefix(2)))
        Naval.sea = Naval.Sea(disconnected)
        XCTAssertTrue(try readOrder().routeNote?.contains("不通往下一片海域") == true)
        disconnected.ports = .array(Array(sea.ports.asArray.prefix(1)))
        Naval.sea = Naval.Sea(disconnected)
        XCTAssertTrue(try readOrder().routeNote?.contains("本州没有出发港") == true)
        XCTAssertEqual(try readOrder(slim: true).destination, 2)
        Naval.sea = Naval.Sea(sea)
        XCTAssertEqual(r.armyPositions.records[id].json, recordBeforeReading)
        port.occupierId = JS(nation)
        // No other port on this island. Keep its existing emergency exit.
        r.regimes.blockadedPorts[provinces[1].id.asString] = JS(true)
        Vassals.bump(r.portControl)
        let restored = try readOrder()
        XCTAssertFalse(restored.routeNote?.contains("出发港") == true)
        XCTAssertFalse(restored.routeNote?.contains("封锁") == true)
        XCTAssertEqual(r.armyPositions.records[id].json, recordBeforeReading)
        advanceToStop()
        let landed = bridge.travel(r.armyPositions.records[id])
        XCTAssertEqual(landed.status, .arrived)
        XCTAssertEqual(g.location(landed).cell, 4)
        port.occupierId = stranger.id.clone()
        Vassals.bump(r.portControl)
        position(ArmyTravel(origin: g.centers[3], nodes: [3,4]))
        advanceToStop()
        XCTAssertEqual(bridge.travel(r.armyPositions.records[id]).status, .arrived)
        UnitKinds.enabled = false
        position(route)
        advanceToStop()
        XCTAssertEqual(bridge.travel(r.armyPositions.records[id]).status, .arrived)

        // A shorter but disconnected shore must not hide an authorised longer crossing.
        UnitKinds.enabled = true
        port.occupierId = JS(nation)
        r.regimes.blockadedPorts = .object()
        Vassals.bump(r.portControl)
        let split = try graph([(0,0),(10,0),(20,0),(30,0),(40,0),(30,15)],
                              edges: [[1],[0,2],[1,3,5],[2,4],[3,5],[2,4]],
                              faces: [0,0,1,2,2,1], provinces: [0,-1,1,-1,2,-1], targets: [0,2,4])
        let alternate = ForceBridge(graph: split)
        Armies.bridge = alternate
        position(.stationed(at: g.centers[0], cell: 0))
        let rerouted = engine.order(armyId: id, provinceIndex: 2)
        XCTAssertTrue(rerouted.ok, rerouted.reason)
        XCTAssertEqual(alternate.travel(r.armyPositions.records[id]).nodes, [0,1,2,5,4])

        // A retreat already at the gate must keep its exact position and final order.
        let island = try graph([(0,0),(10,0),(20,0),(30,0),(40,0),(20,8),(30,8)],
                               edges: [[1],[0,2],[1,3,5],[2,4],[3,6],[2,6],[5,4]],
                               faces: [0,0,1,1,2,3,1], provinces: [0,-1,1,-1,2,3,-1], targets: [0,2,4,5])
        let shore = ForceBridge(graph: island)
        Armies.bridge = shore
        provinces[3].controller = JS(nation)
        open(3,1)
        let second = r.portControl.ports[provinces[3].id.asString]
        port.occupierId = stranger.id.clone()
        second.occupierId = stranger.id.clone()
        Vassals.bump(r.portControl)
        a.status = JS("retreating")
        var passage = ArmyTravel(origin: island.centers[0], nodes: [0,1,2,3,4])
        passage.leg = 2
        passage.offset = try XCTUnwrap(island.segment(passage)).toGate
        passage.destination = TravelPoint(x: 41, y: 1)
        let before = island.location(passage)
        position(passage)
        r.armyPositions.records[id].version = JS(2)
        _ = RunWindow.motion(r, seconds: 0.25)
        let stopped = shore.travel(r.armyPositions.records[id])
        XCTAssertEqual(stopped.status, .blocked)
        XCTAssertEqual(island.location(stopped).point, before.point)
        let saved = r.armyPositions.records[id].json
        let retreat = try readOrder()
        XCTAssertEqual(retreat.destination, 2)
        XCTAssertTrue(retreat.routeNote?.contains("出发港已被占领") == true)
        XCTAssertEqual(r.armyPositions.records[id].json, saved)
        _ = RunWindow.motion(r, seconds: 0.25)
        XCTAssertEqual(shore.travel(r.armyPositions.records[id]), stopped)
        second.occupierId = JS(nation)
        Vassals.bump(r.portControl)
        _ = RunWindow.motion(r, seconds: 0.25)
        let detour = shore.travel(r.armyPositions.records[id])
        XCTAssertEqual(detour.status, .moving)
        XCTAssertEqual(detour.nodes, [2,5,6,4])
        XCTAssertEqual(island.location(detour).point, before.point)
        XCTAssertEqual(detour.destination, passage.destination)
        XCTAssertEqual(a.status.asString, "retreating")
        r.armyPositions.records[id] = try JS.parse(Data(saved.utf8))
        RunWindow.noteTravelRecordMutation()
        ArmyOrders.clearWarPlanCache()
        _ = RunWindow.motion(r, seconds: 0.25)
        XCTAssertEqual(shore.travel(r.armyPositions.records[id]), detour)
        advanceToStop()
        XCTAssertEqual(island.location(shore.travel(r.armyPositions.records[id])).point, passage.destination)

    }

    private func lakeAcrossUpperPass() -> LakeBarrier {
        var map = WorldMapTests.map
        map.elevation = [Int16](repeating: 50, count: map.cellCount)
        // The upper pass crosses this lake at (5, 2.5), with both
        // centres on dry ground. The lower valley is completely clear.
        let tri: [Float] = [4, 1, 6, 1, 5, 4]
        return LakeBarrier(map, rivers: tri + tri)
    }

    func testLakeDetourUsesDryGatesAndDoesNotLeakIntoCachedGraph() throws {
        let original = try diamond()
        let table: [UInt8] = [1,1,1,1]
        func route(_ graph: TravelGraph) -> [Int]? {
            graph.corridorPathCached(from: 0, to: 3, allowTable: table, allowHash: 1)?.nodes
        }
        XCTAssertEqual(route(original), [0,3])
        var wet = original
        let water = lakeAcrossUpperPass()
        wet.installLakes(water, scale: 1, source: water.encoded)
        XCTAssertEqual(route(wet), [0,1,2,3])
        XCTAssertEqual(route(wet), [0,1,2,3])
        XCTAssertEqual(route(original), [0,3])
        XCTAssertNil(wet.path(from: 0, to: 3, allowSea: false, canEnterProvince: { $0 != 1 }))
        XCTAssertEqual(wet.path(from: 0, to: 3, allowSea: false, canEnterProvince: { _ in true },
                                aStar: true)?.nodes, [0,1,2,3])
        XCTAssertTrue(wet.landRouteIsDry([0,1,2,3], origin: wet.centers[0], destination: wet.targets[3]))
        XCTAssertFalse(wet.landRouteIsDry([0,3], origin: wet.centers[0], destination: wet.targets[3]))
    }

    func testBoardingAndLandingUseOnlyDryShoreHalves() throws {
        var map = WorldMapTests.map
        map.elevation = [Int16](repeating: 50, count: map.cellCount)
        var g = try diamond(seaY: 8)
        // The 0–4 shore gate is at (5,4). The lake is between 0 and that gate.
        let tri: [Float] = [2,1.8, 3,1.8, 2.5,2.4]
        let water = LakeBarrier(map, rivers: tri + tri)
        g.installLakes(water, scale: 1, source: water.encoded)
        XCTAssertEqual(g.path(from: 0, to: 4, canEnterProvince: { _ in true })?.nodes, [0,1,2,4])
        XCTAssertEqual(g.path(from: 4, to: 0, canEnterProvince: { _ in true })?.nodes, [4,2,1,0])
        XCTAssertNil(g.path(from: 0, to: 4, canEnterProvince: { $0 == 0 }))
        XCTAssertNil(g.path(from: 4, to: 0, canEnterProvince: { $0 == 0 }))
        XCTAssertFalse(g.landRouteIsDry([0,4], origin: g.centers[0], destination: nil))
        XCTAssertFalse(g.landRouteIsDry([4,0], origin: g.centers[4], destination: nil))

        let shore = TravelPoint(x: 4, y: 3.2)
        XCTAssertTrue(g.landRouteIsDry([0,4], origin: shore, destination: nil))
        XCTAssertTrue(g.landRouteIsDry([4,0], origin: g.centers[4], destination: shore))
        XCTAssertEqual(g.exactPath(from: 0, to: 4, origin: shore, destination: g.centers[4],
            allowSea: true, canEnterProvince: { $0 == 0 })?.nodes, [0,4])
        XCTAssertEqual(g.exactPath(from: 4, to: 0, origin: g.centers[4], destination: shore,
            allowSea: true, canEnterProvince: { $0 == 0 })?.nodes, [4,0])

        let board = ArmyTravel(origin: g.centers[0], nodes: [0,4])
        let land = ArmyTravel(origin: g.centers[4], nodes: [4,0])
        var aboard = board
        aboard.offset = try XCTUnwrap(g.segment(board)).toGate
        aboard.crossed = true
        var motions = [board, land, aboard]
        let rules = ForceMotion.Rules(canEnter: { _,_ in true }, speed: { _,_ in 1 })
        _ = ForceMotion.phase(&motions, graph: g, seconds: 100, rules: rules, stopAtEvent: false)
        XCTAssertEqual(motions.map { $0.status }, [.blocked,.blocked,.arrived])
        XCTAssertEqual(g.location(motions[0]).point, board.origin)
        XCTAssertEqual(g.location(motions[1]).point, land.origin)

        let wet: [Float] = [7,5.7, 8,5.7, 7.5,6.6]
        let seaOnly = LakeBarrier(map, rivers: wet + wet)
        g.installLakes(seaOnly, scale: 1, source: seaOnly.encoded)
        XCTAssertTrue(g.crossesLake(g.centers[4], shore))
        XCTAssertEqual(g.path(from: 0, to: 4, canEnterProvince: { _ in true })?.nodes, [0,4])
        XCTAssertEqual(g.path(from: 4, to: 0, canEnterProvince: { _ in true })?.nodes, [4,0])
        motions = [board,land]
        _ = ForceMotion.phase(&motions, graph: g, seconds: 100, rules: rules, stopAtEvent: false)
        XCTAssertEqual(motions.map { $0.status }, [.arrived,.arrived])
    }

    func testSavedRouteOnlyChecksRemainingDistanceAndLocalOrdersStopAtDestination() throws {
        var g = try diamond()
        let water = lakeAcrossUpperPass()
        g.installLakes(water, scale: 1, source: water.encoded)
        let rules = ForceMotion.Rules(canEnter: { _,_ in true }, speed: { _,_ in 1 })
        var inbound = ArmyTravel(origin: g.centers[0], nodes: [0,3])
        let leg = try XCTUnwrap(g.segment(inbound))
        var marches = [inbound]
        _ = ForceMotion.phase(&marches, graph: g, seconds: 100, rules: rules, stopAtEvent: false)
        XCTAssertEqual(marches[0].status, .blocked)
        XCTAssertEqual(g.location(marches[0]).point, inbound.origin)
        inbound.crossed = true
        inbound.offset = leg.distance * 0.9
        XCTAssertTrue(g.remainingLegIsDry(inbound, leg))
        var local = ArmyTravel(origin: TravelPoint(x: 3, y: 2), nodes: [0])
        local.status = .moving
        local.destination = TravelPoint(x: 7, y: 2)
        XCTAssertFalse(g.landRouteIsDry(local.nodes, origin: local.origin, destination: local.destination))
        var dry = local
        dry.destination = TravelPoint(x: 3.5, y: 2)
        marches = [local,dry,inbound]
        _ = ForceMotion.phase(&marches, graph: g, seconds: 100, rules: rules, stopAtEvent: false)
        XCTAssertEqual(marches[0].status, .blocked)
        XCTAssertEqual(marches[1].status, .arrived)
        XCTAssertEqual(marches[1].leg, 0)
        XCTAssertEqual(g.location(marches[1]).point, dry.destination)
        XCTAssertEqual(marches[2].status, .arrived)
    }

    private func recover(_ travel: ArmyTravel, on g: TravelGraph, denied: Set<Int> = [],
                         passenger: Bool = false, retreat: Bool = false) -> ArmyTravel {
        let b = ForceBridge(graph: g), r = JS.object(), army = JS.object(), record = JS.object()
        r.world = .object()
        r.regimes = .object()
        r.regimes.enabled = JS(true)
        r.armyPositions = .object()
        r.armyPositions.records = .object()
        r.world.provinces = .array((0..<4).map { i in
            let province = JS.object()
            province.controller = JS(denied.contains(i) ? "foreign" : "home")
            return province
        })
        army.id = JS("army")
        army.nationId = JS("home")
        army.status = JS(retreat ? "retreating" : "moving")
        army.troops = JS(100)
        r.world.armies = .array([army])
        if passenger {
            r.regimes.passages = .object()
            r.regimes.passages["army"] = .object()
            r.regimes.passages["army"].loaded = JS(true)
        }
        record.version = JS(travel.destination == nil ? 1 : 2)
        b.write(travel, to: record)
        r.armyPositions.records["army"] = record
        ArmyOrders.recoverLakeRoutes(r, bridge: b)
        let once = b.travel(r.armyPositions.records["army"])
        XCTAssertEqual(b.travel(record), travel)
        ArmyOrders.recoverLakeRoutes(r, bridge: b)
        XCTAssertEqual(b.travel(r.armyPositions.records["army"]), once)
        XCTAssertEqual(army.status.asString, retreat ? "retreating" : "moving")
        if passenger { XCTAssertTrue(r.regimes.passages["army"].loaded.isTruthy) }
        return once
    }

    func testOldMarchRewindsThroughWetGateAndKeepsOrderAndAccess() throws {
        var map = WorldMapTests.map
        map.elevation = [Int16](repeating: 50, count: map.cellCount)
        var g = try diamond()
        let tri: [Float] = [4,2, 6,2, 5,4]
        let water = LakeBarrier(map, rivers: tri + tri)
        g.installLakes(water, scale: 1, source: water.encoded)
        var old = ArmyTravel(origin: g.centers[0], nodes: [0,3])
        let leg = try XCTUnwrap(g.segment(old))
        for crossed in [false,true] {
            old.crossed = crossed
            old.offset = leg.toGate * (crossed ? 1.02 : 0.98)
            old.status = crossed ? .blocked : .moving
            XCTAssertTrue(g.isLakePoint(g.location(old).point))
            let fixed = recover(old, on: g)
            XCTAssertEqual(fixed.status, .moving)
            XCTAssertEqual(fixed.nodes, [0,1,2,3])
            XCTAssertEqual(fixed.destination, g.centers[3])
            XCTAssertEqual(fixed.origin.x, 4, accuracy: 0.0001)
            XCTAssertFalse(g.isLakePoint(fixed.origin))
            XCTAssertFalse(g.crossesLake(old.origin, fixed.origin))
            XCTAssertTrue(g.landRouteIsDry(fixed.nodes, origin: fixed.origin, destination: fixed.destination))
            let stopped = recover(old, on: g, denied: [1])
            XCTAssertEqual(stopped.status, .blocked)
            XCTAssertEqual(stopped.nodes, old.nodes)
            XCTAssertEqual(g.location(stopped).cell, 0)
            XCTAssertEqual(g.location(stopped).point, fixed.origin)
            XCTAssertEqual(recover(old, on: g, denied: [1], retreat: true), fixed)
            XCTAssertEqual(recover(old, on: g, passenger: true), old)
        }
        XCTAssertEqual(recover(old, on: g, denied: [0]), old)
        var untraceable = ArmyTravel(origin: g.location(old).point, nodes: [0,3])
        untraceable.status = .blocked
        XCTAssertEqual(recover(untraceable, on: g), untraceable)
        var waterRoute = old
        waterRoute.nodes += [2,4]
        XCTAssertEqual(recover(waterRoute, on: g), waterRoute)
        old.offset = leg.distance * 0.9
        XCTAssertEqual(recover(old, on: g), old)
    }

    func testOldLocalMarchReturnsToFirstNarrowDryStripOnly() throws {
        var map = WorldMapTests.map
        map.elevation = [Int16](repeating: 50, count: map.cellCount)
        var g = try diamond()
        let a: [Float] = [2,1, 4,1, 3,3]
        let b: [Float] = [3.0001,1, 5.0001,1, 4.0001,3]
        let water = LakeBarrier(map, rivers: a + a + b + b)
        g.installLakes(water, scale: 2, source: water.encoded)
        var old = ArmyTravel(origin: TravelPoint(x: 2, y: 4), nodes: [0])
        old.destination = TravelPoint(x: 18, y: 4)
        old.status = .moving
        old.offset = 6
        XCTAssertTrue(g.isLakePoint(g.location(old).point))
        let fixed = recover(old, on: g, denied: [1,2,3])
        let bank = g.location(fixed).point
        XCTAssertEqual(fixed.status, .blocked)
        XCTAssertEqual(fixed.destination, old.destination)
        XCTAssertGreaterThan(bank.x, 7)
        XCTAssertLessThan(bank.x, 7.0002)
        XCTAssertEqual(bank.y, 4)
        XCTAssertFalse(g.isLakePoint(bank))
    }

    private func seconds(_ g: TravelGraph, route: [Int]) -> Double {
        var motions = [ArmyTravel(origin: g.centers[0], nodes: route)]
        let rules = ForceMotion.Rules(canEnter: { _,_ in true }, speed: { _, cell in
            ForceMotion.armySpeed(base: 1, unitSpeed: 1, cell: cell, graph: g, secondsPerTick: 1)
        })
        var duration = 0.0
        for _ in 0..<(route.count * 2) where motions[0].status == .moving {
            duration += ForceMotion.phase(&motions, graph: g, seconds: 100, rules: rules, stopAtEvent: true).elapsed
        }
        XCTAssertEqual(motions[0].status, .arrived)
        return duration
    }

    func testPackingAndGradeAreStableAtWaterAndSaddles() throws {
        let h = [19, 70, 89, 28, 34, 78, 55, 62, 66, 63, 74, 80, 52, 54, 56]
        let packed = CreationStatics.landformBands(triangles: Array(h.indices), elevations: h)
        XCTAssertEqual(try XCTUnwrap(Data(base64Encoded: packed)), Data([0b11100100, 0]))
        for (a,b,c,grade): (Int,Int,Int,UInt8) in [(19,70,89,0), (24,25,25,0), (52,54,56,0),
                                                  (28,34,78,1), (58,61,64,2), (66,72,75,3)] {
            for (x,y,z) in [(a,b,c),(a,c,b),(b,a,c),(b,c,a),(c,a,b),(c,b,a)] {
                XCTAssertEqual(Landform.grade(x,y,z), grade)
            }
        }
    }

    func testCostMotionAndRouteCacheChangeTogetherWithoutOpeningBlockedLand() throws {
        let enabled = UnitKinds.enabled
        defer { UnitKinds.enabled = enabled }
        UnitKinds.enabled = true
        let base = try diamond()
        let pass = [0,1,2], valley = [0,3,2]
        func route(_ g: TravelGraph) -> [Int]? {
            g.corridorPathCached(from: 0, to: 2, allowTable: [1,1,1,1], allowHash: 1)?.nodes
        }
        XCTAssertEqual(route(base), pass)
        var g = base
        let ridge = Data([3 << 2]).base64EncodedString()
        XCTAssertTrue(try g.installLandforms(ridge))
        XCTAssertEqual(g.flowCacheStats().routes, 0)
        XCTAssertEqual(route(g), valley)
        XCTAssertEqual(route(base), pass)
        XCTAssertFalse(try g.installLandforms(ridge))
        XCTAssertEqual(g.flowCacheStats().routes, 1)
        XCTAssertEqual(g.path(from: 0, to: 2, allowSea: false, canEnterProvince: { _ in true })?.nodes, pass)
        let onlyPass = try XCTUnwrap(g.path(from: 0, to: 2, allowSea: false, canEnterProvince: { $0 != 3 }, terrainCost: true))
        XCTAssertEqual(onlyPass.nodes, pass)
        XCTAssertEqual(onlyPass.cost, 10 / 0.70 + 10, accuracy: 0.00001)
        XCTAssertNil(g.path(from: 0, to: 2, allowSea: false, canEnterProvince: { $0 == 2 }, terrainCost: true))
        XCTAssertEqual(g.areSeaCellsUnchanged(comparedWith: base), true)
        let plain = seconds(base, route: pass), uphill = seconds(g, route: pass), bypass = seconds(g, route: valley)
        XCTAssertGreaterThan(uphill, bypass)
        XCTAssertGreaterThan(bypass, plain)
        XCTAssertEqual(uphill / plain, (1 + 1 / 0.70) / 2, accuracy: 1e-9)
        UnitKinds.enabled = false
        XCTAssertEqual(route(g), pass)
        XCTAssertEqual(seconds(g, route: pass), seconds(base, route: pass))
        UnitKinds.enabled = true
        XCTAssertEqual(route(g), valley)
        XCTAssertThrowsError(try g.installLandforms("!"))
        XCTAssertThrowsError(try g.installLandforms(Data([0,0]).base64EncodedString()))
        XCTAssertEqual(route(g), valley)
        XCTAssertTrue(try g.installLandforms(Data([1 << 2]).base64EncodedString()))
        XCTAssertEqual(route(g), pass)
        XCTAssertTrue(try g.installLandforms(nil))
        XCTAssertEqual(g.appCellTerrainMult, base.appCellTerrainMult)
        print("Landform 0→1→2 plain \(plain)s, ridge \(uphill)s. 0→3→2 valley \(bypass)s. Blocked land stays blocked.")
    }

    func testNativeBuildReinstallComputeAndLocalSave() throws {
        let enabled = UnitKinds.enabled
        defer { Session.uninstall(); UnitKinds.enabled = enabled }
        let input = try NativeCreationTests.inputs()
        let options = NativeCreation.Options(seed: "landform-433", template: "continents", count: 8, cityCount: 80)
        let world = try NativeCreation.generate(options, inputs: input, worldId: "landform-433",
                                                runId: "landform-run-433", deferStaticsEncoding: true)
        let engine = try NativeEngine(created: world)
        engine.enableAppRules()
        let original = try XCTUnwrap(engine.travelGraph)
        let payload = try XCTUnwrap(world.statics.landformBandsV1.optionalString)
        let data = try XCTUnwrap(Data(base64Encoded: payload))
        XCTAssertEqual(data.count, (original.faceBiomes.count + 3) / 4)
        let hash = engine.computeStaticsHash
        let old = try XCTUnwrap(world.travelGraph)
        let changed = original.provinces.indices.filter { old.appCellTerrainMult[$0] != original.appCellTerrainMult[$0] }
        XCTAssertFalse(changed.isEmpty)
        XCTAssertTrue(changed.allSatisfy { !original.isSea($0) })
        try engine.reinstallGlobals()
        XCTAssertEqual(engine.travelGraph?.appCellTerrainMult, original.appCellTerrainMult)
        XCTAssertEqual(hash, engine.computeStaticsHash)
        let archive = try engine.saveV4()
        let reread = try NativeEngine(world: archive.archive, requirePlayableMap: true)
        XCTAssertEqual(reread.travelGraph?.appCellTerrainMult, original.appCellTerrainMult)
        XCTAssertEqual(reread.computeStaticsHash, hash)
        var decoded: NativeEngine.DecodedStatics?
        let cloud = try NativeEngine(world: engine.saveForCompute(), onStaticsParsed: { _,x in decoded = x })
        XCTAssertEqual(cloud.travelGraph?.appCellTerrainMult, original.appCellTerrainMult)
        XCTAssertEqual(cloud.computeStaticsHash, hash)
        let warm = try NativeEngine(world: engine.saveRunOnlyForCompute(), decodedStaticsResolver: { _ in decoded })
        XCTAssertEqual(warm.travelGraph?.appCellTerrainMult, original.appCellTerrainMult)
        var altered = data
        let face = Int(original.faces[try XCTUnwrap(changed.first)])
        altered[face / 4] ^= UInt8(1 << ((face & 3) * 2))
        engine.statics.landformBandsV1 = JS(altered.base64EncodedString())
        try engine.reinstallGlobals()
        XCTAssertNotEqual(engine.computeStaticsHash, hash)
        let modified = try NativeEngine(world: engine.saveV4().archive, requirePlayableMap: true)
        XCTAssertEqual(modified.travelGraph?.appCellTerrainMult, engine.travelGraph?.appCellTerrainMult)
        XCTAssertNotEqual(modified.travelGraph?.appCellTerrainMult, original.appCellTerrainMult)
        engine.statics.landformBandsV1 = JS(123)
        XCTAssertThrowsError(try engine.reinstallGlobals())
        XCTAssertEqual(modified.travelGraph?.appCellTerrainMult, engine.travelGraph?.appCellTerrainMult)
        engine.statics.landformBandsV1 = .null
        try engine.reinstallGlobals()
        XCTAssertEqual(engine.travelGraph?.appCellTerrainMult, old.appCellTerrainMult)
        print("Landform native \(original.faceBiomes.count) faces, \(data.count) bytes, \(changed.count) changed cells. Hash \(hash), compact, RAM and local reload checked.")
    }
}

private extension TravelGraph {
    func areSeaCellsUnchanged(comparedWith base: TravelGraph) -> Bool {
        func speed(_ graph: TravelGraph) -> Double {
            ForceMotion.armySpeed(base: 1, unitSpeed: 1, cell: 4, graph: graph, secondsPerTick: 1)
        }
        return isSea(4) && base.isSea(4) && appCellTerrainMult[4] == 1 && speed(self) == speed(base)
    }
}
