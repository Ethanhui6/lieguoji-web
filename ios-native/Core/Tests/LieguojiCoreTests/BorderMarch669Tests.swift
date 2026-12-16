import Foundation
import XCTest
@testable import LieguojiCore

final class BorderMarch669Tests: XCTestCase {
    private final class March {
        let army = JS.object(), row = JS.object(), receipt = JS.object(), regimes = JS.object()
        let prior = JS.object()
        var trip = ArmyTravel(origin: .init(x: 0, y: 0), nodes: [10, 11, 12, 13])
        var next = WarCouncil.Duty.hold(7)
        var threatened = false
        var quiet: Set<Int> = [2, 7]
        var domestic: Set<Int> = [11, 12, 13]

        init() {
            regimes.enabled = JS(true)
            regimes.manualArmies = .object()
            regimes.manualOrders = .object()
            regimes.armyWaypoints = .object()
            regimes.campaignOrders = .object()
            army.id = JS("column")
            army.status = JS("idle")
            army.morale = JS(80)
            army.supplies = JS(100)
            row.targetId = JS("border")
            row.decision = JS("guarding")
            row.issuedTick = JS(120)
            row.campaignId = JS(-1)
            prior.tick = JS(60)
            prior.targetId = JS("west")
            prior.to = JS("西州")
            prior.action = JS("move")
            prior.source = JS("auto")
            receipt.tick = JS(120)
            receipt.targetId = JS("border")
            receipt.from = JS("西州")
            receipt.action = JS("move")
            receipt.source = JS("auto")
            row.orderReceipts = .array([prior, receipt])
            trip.leg = 1
            trip.offset = 2.75
        }

        func keep() -> Bool {
            ArmyOrders.keepBorderMarch(army: army, row: row, regimes: regimes, duty: next,
                here: 4, post: 2, city: 13, travel: trip, capitalThreatened: threatened,
                quietPost: quiet.contains, friendlyCell: domestic.contains)
        }
    }

    func testFirstRedistributionAndLocalHaltRemainAvailable() {
        let m = March()
        m.row.orderReceipts = .array([m.receipt])
        XCTAssertFalse(m.keep())
        m.row.orderReceipts = .array([m.prior, m.receipt])
        XCTAssertTrue(m.keep())
        m.quiet.insert(4)
        m.next = .hold(4)
        XCTAssertFalse(m.keep())
        m.next = .hold(7)
        m.receipt.from = .null
        XCTAssertFalse(m.keep())
        m.receipt.from = JS("其他地点")
        XCTAssertFalse(m.keep())
    }

    func testAnEarlierInterventionOrUnverifiedReceiptBreaksTheChain() {
        let m = March()
        for source in ["player", "retreat", "coordination", "merge"] {
            m.prior.source = JS(source)
            XCTAssertFalse(m.keep())
        }
        m.prior.source = JS("auto")
        m.prior.action = JS("hold")
        XCTAssertFalse(m.keep())
        m.prior.action = JS("move")
        for invalidTick in [JS(-1), JS.null, JS(120), JS(121)] {
            m.prior.tick = invalidTick
            XCTAssertFalse(m.keep())
        }
        m.prior.tick = JS(119)
        XCTAssertTrue(m.keep())
        for invalidTarget in [JS(""), JS.null, JS("border")] {
            m.prior.targetId = invalidTarget
            XCTAssertFalse(m.keep())
        }
    }

    func testOnlyFuturePathMattersAndReviewDoesNotIssueAnOrder() {
        let m = March()
        let before = m.row.jsonData(), position = m.trip
        for _ in 0..<20 { XCTAssertTrue(m.keep()) }
        XCTAssertEqual(m.row.jsonData(), before)
        XCTAssertEqual(m.trip, position)
        m.domestic.remove(12)
        XCTAssertFalse(m.keep())
        m.domestic.insert(12)
        m.trip.nodes[3] = 11
        XCTAssertFalse(m.keep())
    }

    func testRealThreatOrRestTakesPrecedence() {
        let m = March()
        for job in [WarCouncil.Duty.defend(7), .attack(7), .stage(at: 7, goal: 9), .hold(2)] {
            m.next = job
            XCTAssertFalse(m.keep())
        }
        m.next = .hold(7)
        for atRisk in [2, 7] {
            m.quiet.remove(atRisk)
            XCTAssertFalse(m.keep())
            m.quiet.insert(atRisk)
        }
        m.threatened = true
        XCTAssertFalse(m.keep())
        m.threatened = false
        m.army.morale = JS(25)
        XCTAssertFalse(m.keep())
        m.army.morale = JS(26)
        m.army.supplies = JS(0)
        XCTAssertFalse(m.keep())
        m.army.supplies = JS(26)
        XCTAssertTrue(m.keep())
    }

    func testManualCampaignAndNonAppOrdersAreOutsideThisRule() {
        let m = March()
        for orders in [m.regimes.manualArmies, m.regimes.manualOrders, m.regimes.campaignOrders] {
            orders["column"] = .object()
            XCTAssertFalse(m.keep())
            orders.delete("column")
        }
        m.regimes.armyWaypoints["column"] = .array([JS(5)])
        XCTAssertFalse(m.keep())
        m.regimes.armyWaypoints["column"] = .array()
        XCTAssertTrue(m.keep())
        m.row.campaignId = JS(0)
        XCTAssertFalse(m.keep())
        m.row.campaignId = .null
        m.regimes.enabled = JS(false)
        XCTAssertFalse(m.keep())
    }

    func testStaleGarrisonAndInterruptedMovementCannotClaimProtection() {
        let m = March()
        for status in ["retreating", "fighting"] {
            m.army.status = JS(status)
            XCTAssertFalse(m.keep())
        }
        m.army.status = JS("idle")
        for status in [ArmyTravel.Status.arrived, .halted, .blocked] {
            m.trip.status = status
            XCTAssertFalse(m.keep())
        }
        m.trip.status = .moving
        m.row.decision = JS("supporting")
        XCTAssertFalse(m.keep())
        m.row.decision = JS("guarding")
        m.receipt.tick = JS(119)
        XCTAssertFalse(m.keep())
        m.receipt.tick = JS(120)
        m.receipt.targetId = JS("other")
        XCTAssertFalse(m.keep())
        m.receipt.targetId = JS("border")
        m.receipt.action = JS("retreat")
        XCTAssertFalse(m.keep())
        m.receipt.action = JS("move")
        for source in ["coordination", "merge", "player"] {
            m.receipt.source = JS(source)
            XCTAssertFalse(m.keep())
        }
        m.row.orderReceipts = .array()
        XCTAssertFalse(m.keep())
    }
}
