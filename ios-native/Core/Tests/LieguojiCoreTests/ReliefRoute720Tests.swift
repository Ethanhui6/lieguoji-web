import XCTest
@testable import LieguojiCore

final class ReliefRoute720Tests: XCTestCase {
    private typealias Snap = ArmyOrders.CouncilForceSnap

    private func unit(_ id: String, _ p: Int, troops: Double = 1600, to: Int? = nil,
                      morale: Double = 90, supplies: Double = 90) -> Snap {
        Snap(id: id, nation: "home", troops: troops, x: [0, 1, 0.5, 6, 100, 0.1, -10][p], y: 0,
             cell: p, provinceIndex: p, provinceController: "home", manual: false, retreating: false,
             reorganizing: false, fighting: false, still: to == nil, pledge: nil, ordered: to,
             waited: 0, morale: morale, supplies: supplies, troopRatio: 1.0, resting: false, isFast: false)
    }

    // The reserve one coordinate away must cross a neutral corridor or detour
    // through the pass at 100. The other reserve has a clear approach of six.
    private func plan(_ units: [Snap], access: Bool, detour: Bool = false,
                      capital: Int = 0, invaders: Double = 1000, dryFront: Bool = true) -> [String: WarCouncil.Duty] {
        let ids = ["city", "near", "gate", "reserve", "pass", "island", "foe"]
        let owners = ["home", "home", "neutral", "home", "home", "home", "red"]
        let land = [0, 0, 0, 0, 0, 1, 0]
        var roads = [[2, 3, 4, 6], detour ? [2, 4] : [2], [0, 1], [0], detour ? [0, 1] : [0], [], [0]]
        if !dryFront { roads[0].removeAll { $0 == 6 }; roads[6] = [] }
        let geo = ArmyOrders.Geography(cellFeature: land, coasts: [0, 5],
            provinceFeature: Dictionary(uniqueKeysWithValues: zip(ids, land)), landNeighbors: roads)
        let context = ArmyOrders.CouncilContext(
            provIds: ids, provControllers: owners, provLegalOwners: owners.map { Optional($0) }, contestedByOwner: [:],
            provCenters: [(0,0),(1,0),(0.5,0),(6,0),(100,0),(0.1,0),(-10,0)],
            provNeighbors: [[1,2,3,4,5,6],[0,2],[0,1],[0],[0],[0],[0]],
            protrudingFlags: Array(repeating: false, count: 7), provDefense: Array(repeating: 1, count: 7),
            provMountain: Array(repeating: false, count: 7),
            provinceAt: Dictionary(uniqueKeysWithValues: zip(ids, ids.indices)),
            ownedBy: ["home":[0,1,3,4,5], "neutral":[2], "red":[6]],
            presentTroopsByProv: [["red":invaders],[:],[:],[:],[:],[:],[:]], geo: geo,
            forcesOf: ["home":units], strength: ["home":units.reduce(0) { $0 + $1.troops }, "red":1000],
            people: ["home":50000,"red":50000], meanPopulation: 50000, sieges: [],
            capitalByNation: ["home":capital], iqByNation: [:], retreatFloorByNation: [:], nationIndex: ["home":0,"neutral":1,"red":2],
            accessBits: [access ? 3 : 1, 2, 4], wordStride: 1, nationCount: 3, ports: [], portPidSet: [],
            seed: "relief720", blunderDayBucket: 0, worldDay: 1, scenarioId: "", isHistoricalRoute: false,
            specByNation: [:], firedEvents: [], unitKindsEnabled: true,
            strategicMustHold: [], theaterBreach: [:], theaterPinches: [:], theaterSuperForts: [:])
        return ArmyOrders.warPlanPure(nation: "home", enemies: ["red"], context)
    }

    func testMuster730LakeBorderAndReadinessChangeTheActualCouncilPlan() {
        let saved = CombatReader.borders
        CombatReader.borders = []
        defer { CombatReader.borders = saved }
        let ready = unit("r", 3)
        let open = plan([ready], access: false, invaders: 0)
        XCTAssertEqual(open["r"], .attack(6))
        XCTAssertNil(plan([ready], access: false, invaders: 0, dryFront: false)["r"])
        for tired in [unit("r", 3, morale: 22), unit("r", 3, supplies: 18)] {
            XCTAssertEqual(plan([tired], access: false, invaders: 0)["r"], .hold(3))
            XCTAssertEqual(plan([tired], access: false)["r"], .defend(0))
        }
        XCTAssertEqual(plan([unit("r", 3, morale: 26, supplies: 26)], access: false, invaders: 0), open)
    }

    func testAccessReopeningAndDetourUseTheRealLandGraph() {
        let units = [unit("near", 1), unit("reserve", 3), unit("island", 5)]
        for detour in [false, true] {
            let closed = plan(units, access: false, detour: detour)
            XCTAssertEqual(closed["reserve"], .defend(0))
            XCTAssertNotEqual(closed["near"], .defend(0))
            XCTAssertNotEqual(closed["island"], .defend(0))
            XCTAssertEqual(plan(Array(units.reversed()), access: false, detour: detour), closed)
            XCTAssertEqual(plan(units, access: true, detour: detour)["near"], .defend(0))
        }
    }

    func testNoPhantomNumbersAndNoDiversionOfAnAcceptedCrossing() {
        let small = unit("small", 3, troops: 300)
        let closed = plan([small, unit("marooned", 1, to: 0), unit("island", 5)], access: false, capital: 4)
        XCTAssertFalse(closed.values.contains(.defend(0)))
        let inbound = plan([unit("vessel", 5, to: 0), small], access: false)
        XCTAssertEqual(inbound["vessel"], .defend(0))
        XCTAssertNotEqual(inbound["small"], .defend(0))
    }
}
