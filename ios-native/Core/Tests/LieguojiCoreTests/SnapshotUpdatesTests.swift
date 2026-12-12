import XCTest
@testable import LieguojiCore

final class SnapshotUpdatesTests: XCTestCase {
    private func army(_ id: String, hash: UInt32 = 11) -> GameState.Army {
        GameState.Army(id: id, name: id, nation: 0, troops: 99, unit: "Infantry", status: "idle",
                       travel: "moving", province: 0, supplies: 20, morale: 40, x: 1, y: 2, manual: false,
                       destination: nil, mission: nil, pathHash: hash)
    }

    private func fleet(_ id: String) -> GameState.Fleet {
        GameState.Fleet(id: id, name: id, nation: 0, ships: 3, crew: 12, food: 5, hull: 1,
                        status: "sailing", travel: "moving", x: 1, y: 2, decision: "", reason: "",
                        port: 0, manual: false, patrol: true, pathHash: 20)
    }

    private func state(_ units: [GameState.Army]) -> GameState {
        GameState(day: 5, date: .init(year: 1, month: 1, day: 6), owners: [], labels: nil,
                  nations: [], armies: units, wars: [], sieges: [], events: [])
    }

    func testPartialUpdatesRetainOrderSpeedAndDeletionPrecedence() {
        var base = state([army("a"), army("b"), army("c")])
        base.armies[0].pathPoints = [1, 2, 3, 4]
        base.armies[0].pathSpeed = 5
        base.armies[2].pathPoints = [11, 12]
        base.fleets = [fleet("north"), fleet("south")]
        base.fleets?[1].pathPoints = [7, 8]
        var next = state([army("c", hash: 22), army("d"), army("a"), army("b"), army("d")])
        next.armies[4].troops = 101
        next.armyDeltaMode = true
        next.removedArmyIds = ["b", "gone"]
        next.fleets = [fleet("south"), fleet("west")]
        next.fleetDeltaMode = true
        next.removedFleetIds = ["north"]
        next.resolveUnitUpdates(from: base)
        XCTAssertEqual(next.armies.map(\.id), ["a", "c", "d"])
        XCTAssertEqual(next.armies[0].pathSpeed, 5)
        XCTAssertEqual(next.armies[0].pathPoints, [1, 2, 3, 4])
        XCTAssertNil(next.armies[1].pathPoints)
        XCTAssertEqual(next.armies.last?.troops, 101)
        XCTAssertEqual(next.fleets?.map(\.id), ["south", "west"])
        XCTAssertEqual(next.fleets?.first?.pathPoints, [7, 8])
        XCTAssertNil(next.removedArmyIds)
        XCTAssertNil(next.removedFleetIds)
        XCTAssertEqual(base.armies.map(\.id), ["a", "b", "c"])
    }

    func testFullReorderedFramesAndEmptyDeltas() {
        var base = state([army("a"), army("b")])
        base.armies[0].pathPoints = [1, 2]
        base.armies[1].pathPoints = [8, 9]
        var next = state([army("b"), army("a"), army("new")])
        next.resolveUnitUpdates(from: base)
        XCTAssertEqual(next.armies[0].pathPoints, [8, 9])
        XCTAssertEqual(next.armies[1].pathPoints, [1, 2])
        XCTAssertNil(next.armies[2].pathPoints)
        var idle = state([])
        idle.armyDeltaMode = true
        idle.fleetDeltaMode = true
        idle.fleets = [fleet("first")]
        idle.resolveUnitUpdates(from: base)
        XCTAssertEqual(idle.armies, base.armies)
        XCTAssertEqual(idle.fleets?.first?.id, "first")
        XCTAssertEqual(idle.fleetDeltaMode, false)
    }

    func testEventsUseWholeRecordAndOccurrenceCount() {
        let a = GameState.Event(day: 1, text: "丰收", kind: "a", province: 2)
        let b = GameState.Event(day: 1, text: "丰收", kind: "a", province: 3)
        let c = GameState.Event(day: 2, text: "丰收", kind: "a", province: 2)
        let d = GameState.Event(day: 1, text: "丰收", kind: "b", province: 2)
        XCTAssertEqual(GameState.Event.additions(previous: [a, a], current: [b, a]), [b])
        XCTAssertEqual(GameState.Event.additions(previous: [a], current: [a, a, b, c, d]), [a, b, c, d])
        XCTAssertTrue(GameState.Event.additions(previous: [a, b], current: [b, a]).isEmpty)
    }

    func testRoutesHandleReuseReplacementAndInvalidPairs() {
        var cache = VisibleRouteCache()
        var path = (0..<128).map { Float($0) }
        cache.beginFrame()
        let first = cache.points(id: "a", flat: path)
        cache.endFrame()
        cache.beginFrame()
        let second = cache.points(id: "a", flat: path)
        XCTAssertTrue(first.withUnsafeBufferPointer { a in second.withUnsafeBufferPointer { b in a.baseAddress == b.baseAddress } })
        path[2] = 7
        XCTAssertEqual(cache.points(id: "a", flat: path)[1].x, 7)
        XCTAssertEqual(cache.points(id: "bad", flat: [0, 1, .nan, 4, 5, .infinity, 7]), [SIMD2<Float>(0, 1)])
        cache.endFrame()
        cache.beginFrame()
        XCTAssertTrue(cache.points(id: "a", flat: nil).isEmpty)
        cache.endFrame()
    }
}
