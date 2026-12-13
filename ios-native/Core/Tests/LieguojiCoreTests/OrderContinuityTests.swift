import Foundation
import XCTest
@testable import LieguojiCore

final class OrderContinuityTests: XCTestCase {
    func testNewAllianceReopensOnlyAffectedAutonomousWaitingOrders() throws {
        let r = try JS.parse(Data(#"""
        {"clock":{"tick":240},"world":{"day":2,"armies":[]},"regimes":{"enabled":true,"mergingInto":{"meeting":"other"}},
         "armyPositions":{"records":{}},"armyAutonomy":{"armies":{}},"voyages":{"manualArmies":["manual"]}}
        """#.utf8))
        for id in ["idle", "manual", "other", "moving", "meeting"] {
            let u = JS.object()
            u.id = JS(id); u.nationId = JS(id == "other" ? "b" : "a")
            r.world.armies.push(u)
            let row = JS.object()
            row.decision = JS("no-route"); row.nextTick = JS(960)
            row.reason = JS("上一条命令受阻"); row.homeReviewAt = JS(960)
            row.homeReviewKey = JS("old")
            r.armyAutonomy.armies[id] = row
            let t = JS.object()
            t.status = JS(id == "moving" ? "moving" : "halted")
            r.armyPositions.records[id] = t
        }
        let positions = r.armyPositions.json
        ArmyOrders.allianceChanged(r, members: ["a"])
        let row = r.armyAutonomy.armies["idle"]
        XCTAssertEqual(row.nextTick.asInt, 240)
        XCTAssertTrue(row.homeReviewAt.isNull && row.homeReviewKey.isNull)
        XCTAssertTrue(row.reason.asString.contains("盟约"))
        XCTAssertEqual(row.decision.asString, "no-route")
        for id in ["other","moving","manual","meeting"] {
            XCTAssertEqual(r.armyAutonomy.armies[id].reason.asString, "上一条命令受阻", id)
            XCTAssertEqual(r.armyAutonomy.armies[id].nextTick.asInt, 960)
        }
        XCTAssertEqual(positions, r.armyPositions.json)
    }

    func testReadOldFrameAndTransmitActualOrderWithoutETA() throws {
        func unit(_ id: String, moving: Bool) -> GameState.Army {
            GameState.Army(id: id, name: "军", nation: 0, troops: 700, unit: "Infantry",
                           status: "idle", travel: moving ? "moving" : "halted", province: 0,
                           supplies: 70, morale: 90, x: 1, y: 4, manual: false, destination: nil, mission: nil)
        }
        var state = GameState(day: 19, date: .init(year: 180, month: 1, day: 20), owners: [],
                              labels: nil, nations: [], armies: [unit("a", moving: true), unit("b", moving: false)],
                              wars: [], sieges: [], events: [])
        let baseline = BinaryStateWire.encode(state)
        XCTAssertNil(try XCTUnwrap(BinaryStateWire.decode(baseline)).armies[0].dispatchNote)
        state.armies[0].duty = "converging"
        state.armies[0].dispatchNote = "接应友军"
        state.armies[0].routeNote = "预计三日"
        state.armies[1].routeNote = "盟约变化，复核中"
        let frame = BinaryStateWire.encode(state)
        XCTAssertTrue(frame.starts(with: baseline))
        let copy = try XCTUnwrap(BinaryStateWire.decode(frame))
        XCTAssertEqual(copy.armies[0].duty, "converging")
        XCTAssertEqual(copy.armies[0].dispatchNote, "接应友军")
        XCTAssertNil(copy.armies[0].routeNote)
        XCTAssertEqual(copy.armies[1].routeNote, "盟约变化，复核中")
        XCTAssertNil(BinaryStateWire.decode(Data(frame.dropLast())))
        var damaged = frame
        damaged[damaged.count - 1] = 255
        XCTAssertNil(BinaryStateWire.decode(damaged))
    }
}
