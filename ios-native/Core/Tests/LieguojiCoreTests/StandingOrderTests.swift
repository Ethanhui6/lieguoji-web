import Foundation
import XCTest
@testable import LieguojiCore

final class StandingOrderTests: XCTestCase {
    func testCommanderRevisionMatchesReloadOnTheSameDay() throws {
        let enabled = UnitKinds.enabled
        UnitKinds.enabled = true
        defer {
            UnitKinds.enabled = enabled
            AIProfile.clearCache()
            Offices.clearCache()
        }
        let r = try JS.parse(Data(#"""
        {
          "world":{"day":30,"nations":[{"id":"a"}],"armies":[],"provinces":[],"statecraft":{"relations":[]}},
          "people":{"nations":{"a":{"id":7,"leaderId":1}}},
          "kin":{"persons":{
            "1":{"id":1,"isAlive":true,"stateId":7,"base":{"military":35},"traits":[]},
            "2":{"id":2,"isAlive":true,"stateId":7,"base":{"military":85},"traits":[]}
          }},
          "offices47":{"revision":8,"nations":{"a":{"assignments":[]}}},
          "regimes":{"enabled":true,"world":{},"doctrines":{}},
          "navy":{"fleets":[]},"finance":{"nations":{}}
        }
        """#.utf8))
        let before = AIProfile.evaluate(r, nationId: "a")
        let newMarshal = try JS.parse(Data(#"{"officeId":"Marshal","scopeId":7,"holderId":2}"#.utf8))
        r.offices47.nations["a"].assignments.push(newMarshal)
        Offices.revise(r)
        let changed = AIProfile.evaluate(r, nationId: "a")
        let restored = try JS.parse(r.jsonData())
        let loaded = AIProfile.evaluate(restored, nationId: "a")
        XCTAssertLessThan(changed.decisionIntervalMult, before.decisionIntervalMult)
        XCTAssertEqual(changed.decisionIntervalMult, loaded.decisionIntervalMult)
        XCTAssertEqual(changed.militaryTalent, loaded.militaryTalent)
    }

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
