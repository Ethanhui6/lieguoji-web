import Foundation
import XCTest
@testable import LieguojiCore

final class LakePlacementTests: XCTestCase {
    func testProceduralWaterMatchesNewSeatsFoundingArmiesAndReload() throws {
        let enabled = UnitKinds.enabled
        defer { Session.uninstall(); UnitKinds.enabled = enabled }
        let inputs = try NativeCreationTests.inputs()
        var options = NativeCreation.Options(seed: "587420", template: "continents", count: 8, cityCount: 80)
        options.organicBorders = true
        options.realisticGeography = true
        let world = try NativeCreation.generate(options, inputs: inputs, worldId: options.seed,
                                                runId: "lake-seats-445", deferStaticsEncoding: true)
        let map = try XCTUnwrap(world.directWorldMap)
        let barrier = LakeBarrier(map)
        let encoded = try XCTUnwrap(barrier.encoded)
        let graph = try XCTUnwrap(world.travelGraph)
        XCTAssertEqual(graph.lakeSource, encoded)
        XCTAssertEqual(world.statics.lakeBarrierV1.optionalString, encoded)
        let scale = world.run.scale.asNumber
        func onMap(_ p: TravelPoint) -> TravelPoint { TravelPoint(x: p.x / scale, y: p.y / scale) }
        XCTAssertEqual(map.meta.cities.count, graph.targets.count)
        for c in map.meta.cities {
            let p = onMap(graph.targets[c.province])
            XCTAssertFalse(barrier.contains(p), c.name)
            XCTAssertFalse(barrier.contains(TravelPoint(x: Double(c.x), y: Double(c.y))), c.name)
            XCTAssertEqual(Float(p.x), c.x)
            XCTAssertEqual(Float(p.y), c.y)
        }
        let records = world.run.armyPositions.records
        XCTAssertGreaterThan(records.objectKeys.count, 0)
        for (id, a) in records.objectEntries {
            let p = TravelPoint(x: a.origin.x.asNumber, y: a.origin.y.asNumber)
            XCTAssertFalse(barrier.contains(onMap(p)), id)
        }
        let engine = try NativeEngine(created: world)
        engine.enableAppRules()
        let archive = try engine.saveV4(title: "lake testing", embedStatics: true)
        let reopened = try NativeEngine(world: archive.archive, requirePlayableMap: true)
        XCTAssertEqual(reopened.travelGraph?.lakeSource, encoded)
        XCTAssertEqual(reopened.travelGraph?.targets, graph.targets)
        XCTAssertEqual(reopened.run.armyPositions.records.json, records.json)
        XCTAssertTrue(reopened.directMap?.rivers == map.rivers)
    }

    func testTwoWetFacesCanMoveOnlyAlongTheirDrySharedGate() throws {
        var map = try WorldMap.load(directory: NativeCreationTests.resources.appendingPathComponent("World"))
        map.elevation = Array(repeating: 40, count: map.cellCount)
        let owners = [Int](repeating: 0, count: map.cellCount)
        let scale = 0.5
        func point(_ x: Double, _ y: Double) -> TravelPoint { TravelPoint(x: x, y: y) }
        func world(_ p: TravelPoint) -> TravelPoint { point(p.x / scale, p.y / scale) }
        func length(_ a: TravelPoint, _ b: TravelPoint) -> Double { hypot(a.x - b.x, a.y - b.y) }
        // Two clipped land triangles share a gate. Each also borders a sea face.
        let top = point(50, 47), bottom = point(50, 53), gate = point(50, 50)
        let left = point(44, 50), right = point(56, 50)
        typealias Cell = CreationGeography.Cell
        let a = Cell(id: 0, face: 0, land: true, province: 0, center: point(48, 50), polygon: [left, top, bottom])
        let b = Cell(id: 2, face: 1, land: true, province: 0, center: point(52, 50), polygon: [top, right, bottom])
        let seaA = Cell(id: 1, face: 0, land: false, province: -1, center: point(46, 48), polygon: [left, point(44, 47), top])
        let seaB = Cell(id: 3, face: 1, land: false, province: -1, center: point(54, 48), polygon: [top, point(56, 47), right])
        func connect(_ from: Cell, _ to: Cell, _ at: TravelPoint) {
            let first = length(from.center, at), last = length(to.center, at)
            from.links.append(.init(to: to.id, gate: at, distance: first + last, toGate: first))
            to.links.append(.init(to: from.id, gate: at, distance: first + last, toGate: last))
        }
        connect(a, b, gate)
        connect(a, seaA, point(47, 48.5))
        connect(b, seaB, point(53, 48.5))
        let graph = CreationGeography.Graph(order: [0, 2, 1, 3], cells: [0: a, 2: b, 1: seaA, 3: seaB], byProvince: [[0, 2]])
        func originalBytes() -> Data {
            CreationGeography.travelBinary(graph, scale: scale, mountain: [false], plateau: [false],
                                            targets: [a.center], faceBiomes: [0, 0])
        }
        let before = originalBytes()
        let run = JS.object(), province = JS.object(), seat = JS.object()
        run.scale = JS(scale)
        run.world = JS.object()
        province.id = JS("p-0")
        seat.provinceId = province.id
        seat.name = JS("湖岸")
        seat.position = Creation.point(a.center.x, a.center.y, 1)
        run.world.cities = .array([seat])
        run.world.provinces = .array([province])
        func pond(_ x: Float) -> [Float] {
            let triangle: [Float] = [x - 1, 99, x + 1, 99, x, 101]
            return triangle + triangle
        }
        let ponds = pond(96) + pond(104)
        let flooded = LakeBarrier(map, rivers: ponds + pond(100))
        let initial = run.json
        XCTAssertTrue(flooded.contains(world(gate)))
        XCTAssertThrowsError(try NativeCreation.settleLakeSeats(run, map: map, owners: owners, travel: graph, lakes: flooded))
        XCTAssertEqual(run.json, initial)
        XCTAssertEqual(originalBytes(), before)

        let water = LakeBarrier(map, rivers: ponds)
        XCTAssertFalse(water.contains(world(gate)))
        let revised = try NativeCreation.settleLakeSeats(run, map: map, owners: owners, travel: graph, lakes: water)
        XCTAssertEqual(originalBytes(), before)
        XCTAssertEqual(revised.order, graph.order)
        XCTAssertEqual(revised.byProvince, graph.byProvince)
        for id in graph.order {
            let old = try XCTUnwrap(graph.cells[id]), new = try XCTUnwrap(revised.cells[id])
            XCTAssertEqual(new.polygon, old.polygon)
            XCTAssertEqual(new.links.map(\.to), old.links.map(\.to))
            XCTAssertEqual(new.links.map(\.gate), old.links.map(\.gate))
            if old.land {
                XCTAssertTrue(water.contains(world(old.center)))
                XCTAssertTrue(CreationGeography.inside(old, new.center))
                XCTAssertFalse(water.contains(world(new.center)))
                XCTAssertFalse(water.blocks(world(new.center), world(gate)))
            } else {
                XCTAssertEqual(new.center, old.center)
            }
            for link in new.links {
                let end = try XCTUnwrap(revised.cells[link.to])
                let first = length(new.center, link.gate), last = length(link.gate, end.center)
                XCTAssertEqual(link.toGate, first, accuracy: 1e-10)
                XCTAssertEqual(link.distance, first + last, accuracy: 1e-10)
            }
        }
        let chosen = point(seat.position.x.asNumber, seat.position.y.asNumber)
        XCTAssertEqual(chosen, revised.cells[a.id]?.center)
        XCTAssertEqual(province.center.json, seat.position.json)
    }

    func testWetProvinceCannotBorrowAForeignOrDisconnectedDrySeat() throws {
        var map = try WorldMap.load(directory: NativeCreationTests.resources.appendingPathComponent("World"))
        map.elevation = Array(repeating: 40, count: map.cellCount)
        let tri: [Float] = [99, 98, 103, 98, 101, 102]
        let water = LakeBarrier(map, rivers: tri + tri)
        let run = JS.object()
        run.scale = JS(0.5)
        run.world = JS.object()
        let province = JS.object()
        province.id = JS("p-0")
        let seat = JS.object()
        seat.position = Creation.point(101, 100, 0.5)
        seat.provinceId = JS("p-0")
        seat.name = JS("湖内")
        run.world.cities = .array([seat])
        run.world.provinces = .array([province])
        func cell(_ id: Int, _ x: Double, _ province: Int) -> CreationGeography.Cell {
            let center = TravelPoint(x: x, y: 50)
            let ring = [TravelPoint(x: x - 0.1, y: 49.9), TravelPoint(x: x + 0.1, y: 49.9),
                        TravelPoint(x: x, y: 50.2)]
            return CreationGeography.Cell(id: id, face: id, land: true, province: province, center: center, polygon: ring)
        }
        let wet = cell(0, 50.5, 0), detached = cell(1, 56, 0), foreign = cell(2, 52, 1)
        wet.links = [.init(to: 2, gate: TravelPoint(x: 51.5, y: 50), distance: 1.5, toGate: 1)]
        let graph = CreationGeography.Graph(order: [0, 1, 2], cells: [0: wet, 1: detached, 2: foreign], byProvince: [[0, 1], [2]])
        let owners = [Int](repeating: 0, count: map.cellCount)
        let before = run.json
        XCTAssertThrowsError(try NativeCreation.settleLakeSeats(run, map: map, owners: owners, travel: graph, lakes: water))
        XCTAssertEqual(before, run.json)
    }
}
