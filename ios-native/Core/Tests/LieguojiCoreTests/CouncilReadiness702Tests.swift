import Foundation
import XCTest
@testable import LieguojiCore

final class CouncilReadiness702Tests: XCTestCase {
    func testOnlyTimeAtTheCurrentFrontCounts() {
        let post = WarCouncil.Post(province: 9, x: 0, y: 0, feature: 1, need: 6000)
        let attack: [String: WarCouncil.Duty] = ["a": .attack(9), "b": .attack(9), "c": .attack(9)]
        func force(_ id: String, _ p: Int, _ target: Int?, still: Bool = true, rally: Int? = nil) -> WarCouncil.Force {
            .init(id: id, troops: 2000, x: 0, y: 0, feature: 1, target: target, movable: true,
                  province: p, still: still, pledged: true, waited: 90, rallyPost: rally)
        }
        func order(_ first: WarCouncil.Force) -> WarCouncil.Duty? {
            WarCouncil.muster(attack, forces: [first, force("b", 2, 9), force("c", 3, 9)],
                              attack: [post], rally: [9: 5])["b"]
        }
        XCTAssertEqual(order(force("a", 5, 9, still: false)), .stage(at: 5, goal: 9))
        XCTAssertEqual(order(force("a", 5, 8)), .stage(at: 5, goal: 9))
        XCTAssertEqual(order(force("a", 2, 9)), .stage(at: 5, goal: 9))
        XCTAssertEqual(order(force("a", 5, 9)), .attack(9))
        XCTAssertEqual(order(force("a", 6, 9, rally: 6)), .attack(9))
    }

    func testRetainAnAcceptedRouteAndProbeOnlySafeAlternatives() {
        var checked: [Int] = []
        func pick(_ current: Int?, reachable: Set<Int>) -> Int? {
            WarCouncil.rallyPost(planned: 5, accepted: current,
                safe: { $0 != 7 }, alternatives: { [7, 8, 5, 6] }, distance: { _ in 4 },
                canReach: { checked.append($0); return reachable.contains($0) })
        }
        XCTAssertEqual(pick(8, reachable: [5]), 8)
        XCTAssertTrue(checked.isEmpty)
        XCTAssertEqual(pick(7, reachable: [6, 8]), 6)
        XCTAssertEqual(checked, [5, 6])
        checked.removeAll()
        XCTAssertNil(pick(nil, reachable: [7]))
        XCTAssertEqual(checked, [5, 6, 8])
    }

    func testPledgeStartsOnArrivalAndRetainsItsClockAcrossReload() throws {
        let row = JS.object()
        ArmyOrders.acceptRally(row, post: "A", goal: "B", tick: 12, arrived: false, changed: true)
        row.decision = JS("staging")
        XCTAssertTrue(row.pledgeTick.isNull)
        ArmyOrders.acceptRally(row, post: "A", goal: "B", tick: 800, arrived: true, changed: false)
        XCTAssertEqual(row.pledgeTick.safeOptionalInt, 800)
        let loaded = try JS.parse(row.jsonData())
        ArmyOrders.acceptRally(loaded, post: "A", goal: "B", tick: 900, arrived: true, changed: false)
        XCTAssertEqual(loaded.pledgeTick.safeOptionalInt, 800)
        ArmyOrders.acceptRally(loaded, post: "A", goal: "C", tick: 1000, arrived: true, changed: false)
        XCTAssertEqual(loaded.pledgeTick.safeOptionalInt, 1000)
        ArmyOrders.acceptRally(loaded, post: "D", goal: "C", tick: 1400, arrived: false, changed: true)
        XCTAssertTrue(loaded.pledgeTick.isNull)
        XCTAssertEqual(loaded.issuedTick.safeOptionalInt, 1400)
        XCTAssertNil(WarCouncil.restReason(morale: 26, supplies: 26))
        XCTAssertTrue(WarCouncil.restReason(morale: 25, supplies: 90)?.contains("士气") == true)
        XCTAssertTrue(WarCouncil.restReason(morale: 90, supplies: 25)?.contains("军粮") == true)
    }

    func testWithdrawalRequiresSupplyAndAnUncontestedExitInBothLayouts() {
        typealias T = TheaterCommandAI
        for stride in [1, 10] {
            let army = T.ArmySnapshot(id: "a", provinceIndex: 0, troops: 2000, supplies: 10)
            func check(supplied: Bool, foes: Double, extra: Bool = false, expected: Int?) {
                let map: [T.ProvinceSnapshot] = [
                    .init(index: 0, ownerNationId: "A", x: 0, y: 0, neighbors: [stride, stride * 2, stride * 3] + (extra ? [stride * 4] : [])),
                    .init(index: stride, ownerNationId: "A", supplied: supplied, x: 1, y: 0,
                          neighbors: [0, stride * 4], enemyTroops: foes),
                    .init(index: stride * 2, ownerNationId: "B", x: -1, y: 0, neighbors: [0]),
                    .init(index: stride * 3, ownerNationId: "B", x: 0, y: 1, neighbors: [0]),
                    .init(index: stride * 4, ownerNationId: "A", x: 2, y: 0, neighbors: [stride])
                ]
                let index = Dictionary(uniqueKeysWithValues: map.map { ($0.index, $0) })
                XCTAssertEqual(T.detectPocketRetreatTarget(army: army, nationId: "A", enemyNations: ["B"], byIndex: index), expected)
                let order = T.buildTheaterPlan(nationId: "A", enemyNations: ["B"], provinces: map,
                                               armies: [army]).orders.first { $0.kind == .retreatToSupply }
                XCTAssertEqual(order?.targetProvince, expected)
                if expected != nil { XCTAssertTrue(order?.reason.contains("余粮") == true) }
            }
            check(supplied: false, foes: 0, expected: nil)
            check(supplied: true, foes: 1000, expected: nil)
            check(supplied: true, foes: 0, expected: stride)
            check(supplied: true, foes: 0, extra: true, expected: nil)
            check(supplied: false, foes: 0, extra: true, expected: stride * 4)
            check(supplied: true, foes: 500, extra: true, expected: stride * 4)
        }
    }
}
