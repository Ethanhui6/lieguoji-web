import Foundation
import XCTest
@testable import LieguojiCore

final class ReplayOrderHistoryTests: XCTestCase {
    func testHistoryCapAndRejectedProposalAreIndependentOfActiveOrders() throws {
        let r = try JS.parse(Data(#"""
        {"world":{"day":5,"provinces":[{"id":"p0","name":"荆州"},{"id":"p1","name":"徐州"}]},
        "regimes":{},"clock":{"tick":600},"armyAutonomy":{"armies":{"a":{}}},"armyPositions":{"records":{}}}
        """#.utf8))
        let row = r.armyAutonomy.armies["a"]
        ArmyOrders.recordOrder(r, "a", .halt, player: true)
        XCTAssertTrue(row.orderReceipts.isNull, "Classic web-compatible state must remain unchanged")
        r.regimes.enabled = JS(true)
        for i in 0..<10 {
            r.clock.tick = JS(600 + i)
            ArmyOrders.recordOrder(r, "a", .move(province: i % 2, retreat: false), player: false)
        }
        XCTAssertEqual(row.orderReceipts.length, 6)
        XCTAssertEqual(row.orderReceipts[0].tick.asInt, 604)
        XCTAssertEqual(row.orderReceipts[5].to.asString, "徐州")
        let before = row.orderReceipts.jsonData()
        ArmyOrders.recordOrder(r, "a", .move(province: 0, retreat: false), player: false, rejected: true)
        XCTAssertEqual(row.lastRejection.targetId.asString, "p0")
        XCTAssertEqual(row.orderReceipts.jsonData(), before)
        row.targetId = JS("p0"); row.issuedTick = JS(609)
        ArmyOrders.annotateOrder(row, tick: 609, reason: "不应沿用")
        XCTAssertTrue(row.orderReceipts[5].reason.isNull)
        row.targetId = JS("p1")
        ArmyOrders.annotateOrder(row, tick: 609, reason: "本次接应")
        r.world.provinces[1].name = JS("新名")
        let saved = try JS.parse(r.jsonData())
        let copy = saved.armyAutonomy.armies["a"]
        XCTAssertEqual(copy.orderReceipts[5].reason.optionalString, "本次接应")
        XCTAssertEqual(copy.orderReceipts[5].to.optionalString, "徐州")
        XCTAssertEqual(copy.lastRejection.targetId.asString, "p0")
    }

    func testReadingAtFrameLimitDoesNotThinTheSavedTimeline() throws {
        let r = try JS.parse(Data(#"""
        {"world":{"nations":[{"id":"a","name":"甲","color":"#987654"}],"provinces":[{"id":"p","controller":"a"}],"cities":[]},
        "regimes":{"enabled":true},"chronicle":{"entries":[]},"life":{"currentDate":{"year":1,"month":1}}}
        """#.utf8))
        for i in 0..<ReplayEngine.maxFrames {
            r.world.day = JS(i)
            r.world.nations[0].name = JS("甲\(i)")
            ReplayEngine.capture(r, force: true)
            if !i.isMultiple(of: 2) { r.regimes.replay.frames[i].major = JS(false) }
        }
        r.world.day = JS(ReplayEngine.maxFrames)
        let e = NativeEngine(run: r)
        let before = e.save()
        let first = try XCTUnwrap(e.replayTimeline())
        XCTAssertEqual(first, e.replayTimeline())
        let read = try JS.parse(first)
        XCTAssertLessThanOrEqual(read.frames.length, ReplayEngine.maxFrames)
        XCTAssertEqual(read.frames.asArray.last?.day.asInt, r.world.day.asInt)
        XCTAssertEqual(r.regimes.replay.frames.length, ReplayEngine.maxFrames)
        XCTAssertEqual(before, e.save())
    }
}
