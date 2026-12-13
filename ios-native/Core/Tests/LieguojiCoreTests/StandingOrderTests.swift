import XCTest
@testable import LieguojiCore

final class StandingOrderTests: XCTestCase {
    func testReviewKeepsTheStartOfTheSameDuty() {
        let row = JS.object()
        ArmyOrders.holdAssignment(row, post: "capital", duty: "guarding", tick: 0, changed: false)
        row.decision = JS("guarding")
        ArmyOrders.holdAssignment(row, post: "capital", duty: "guarding", tick: 240, changed: false)
        XCTAssertEqual(row.issuedTick.safeOptionalInt, 0)
        ArmyOrders.holdAssignment(row, post: "border", duty: "guarding", tick: 360, changed: false)
        XCTAssertEqual(row.targetId.optionalString, "border")
        XCTAssertEqual(row.issuedTick.safeOptionalInt, 360)
        ArmyOrders.holdAssignment(row, post: "border", duty: "staging", tick: 480, changed: false)
        XCTAssertEqual(row.issuedTick.safeOptionalInt, 480)
        row.decision = JS("staging")
        ArmyOrders.holdAssignment(row, post: "border", duty: "staging", tick: 600, changed: false)
        XCTAssertEqual(row.issuedTick.safeOptionalInt, 480)
        ArmyOrders.holdAssignment(row, post: "border", duty: "staging", tick: 720, changed: true)
        XCTAssertEqual(row.issuedTick.safeOptionalInt, 720)
    }

    func testInvalidOrCampaignClockIsNotInherited() {
        let row = JS.object()
        row.targetId = JS("port")
        row.decision = JS("guarding")
        for invalid in [JS.null, JS(-1), JS(999)] {
            row.issuedTick = invalid
            ArmyOrders.holdAssignment(row, post: "port", duty: "guarding", tick: 120, changed: false)
            XCTAssertEqual(row.issuedTick.safeOptionalInt, 120)
        }
        row.campaignId = JS(0)
        ArmyOrders.holdAssignment(row, post: "port", duty: "guarding", tick: 240, changed: false)
        XCTAssertTrue(row.campaignId.isNull)
        XCTAssertEqual(row.issuedTick.safeOptionalInt, 240)
    }
}
