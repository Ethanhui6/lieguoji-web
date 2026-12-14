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
