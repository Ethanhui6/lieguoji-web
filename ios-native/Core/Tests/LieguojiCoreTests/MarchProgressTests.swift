import XCTest
@testable import LieguojiCore

final class MarchProgressTests: XCTestCase {
    func testShortCyclesNeedThreeCompleteRounds() {
        XCTAssertFalse(MarchProgress.repeated([2, 4, 2, 4, 2]))
        XCTAssertTrue(MarchProgress.repeated([2, 4, 2, 4, 2, 4]))
        XCTAssertTrue(MarchProgress.repeated([8, 4, 2, 7, 4, 2, 7, 4, 2, 7]))
        XCTAssertFalse(MarchProgress.repeated([4, 4, 4, 4, 4, 4]))
        XCTAssertFalse(MarchProgress.repeated([2, 4, 2, 4, 7, 4, 2, 4, 7]))
    }

    func testWindowBoundReloadAndTakeover() throws {
        let row = JS.object()
        for d in 0..<5 {
            XCTAssertFalse(MarchProgress.observe(row, key: "orderTrail", value: d % 2, day: d))
        }
        let saved = try JS.parse(Data(row.json.utf8))
        XCTAssertTrue(MarchProgress.observe(saved, key: "orderTrail", value: 1, day: 13))
        XCTAssertFalse(MarchProgress.observe(row, key: "orderTrail", value: 1, day: 14))
        for d in 15...90 {
            XCTAssertFalse(MarchProgress.observe(row, key: "orderTrail", value: d, day: d))
            XCTAssertLessThanOrEqual(row.orderTrail.length, 18)
        }
        row.loopUntil = .int(93)
        MarchProgress.forgetOrders(row)
        XCTAssertTrue(row.orderTrail.isNull && row.loopUntil.isNull)
    }

    func testSlowMovementAndDetour() {
        let record = JS.object()
        var tr = ArmyTravel(origin: .init(x: 0, y: 0), nodes: [3, 4, 5])
        for day in stride(from: 0, through: 40, by: 2) {
            tr.offset = Double(day) / 100
            let result = MarchProgress.sample(record, travel: tr, cell: 3, day: day)
            XCTAssertTrue(result.advancing)
            XCTAssertFalse(result.overdue || result.cycling)
        }
        tr.nodes = [3, 7, 8, 5]
        tr.offset = 0
        XCTAssertFalse(MarchProgress.sample(record, travel: tr, cell: 3, day: 42).advancing)
        tr.leg = 2
        XCTAssertTrue(MarchProgress.sample(record, travel: tr, cell: 8, day: 44).advancing)
        XCTAssertEqual(record.routeBest.asInt, 1)
        XCTAssertFalse(MarchProgress.sample(record, travel: tr, cell: 8, day: 73).overdue)
        XCTAssertTrue(MarchProgress.sample(record, travel: tr, cell: 8, day: 74).overdue)
        tr.status = .arrived
        XCTAssertFalse(MarchProgress.sample(record, travel: tr, cell: 5, day: 75).overdue)
        XCTAssertTrue(record.routeEnd.isNull && record.routeProgressDay.isNull)
    }

    func testNoCreditForChangingPositionWithoutGettingCloser() {
        let record = JS.object()
        var tr = ArmyTravel(origin: .init(x: 0, y: 0), nodes: [0, 1, 5])
        for day in 0...5 {
            tr.nodes = [day % 2, 1 - day % 2, 5]
            let result = MarchProgress.sample(record, travel: tr, cell: day % 2, day: day)
            XCTAssertEqual(result.cycling, day == 5)
            XCTAssertEqual(record.routeProgressDay.asInt, 0)
        }
        tr.nodes = [0, 1, 9]
        XCTAssertTrue(MarchProgress.sample(record, travel: tr, cell: 0, day: 31).advancing)
        XCTAssertEqual(record.routeProgressDay.asInt, 31)
    }
}
