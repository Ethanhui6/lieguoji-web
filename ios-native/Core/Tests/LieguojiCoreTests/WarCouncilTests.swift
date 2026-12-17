import XCTest
@testable import LieguojiCore

/// 军机调度: how a state divides its armies among its posts.
final class WarCouncilTests: XCTestCase {
    private func force(_ id: String, _ x: Double, troops: Double = 2000, target: Int? = nil, movable: Bool = true) -> WarCouncil.Force {
        WarCouncil.Force(id: id, troops: troops, x: x, y: 0, feature: 1, target: target, movable: movable)
    }
    private func post(_ p: Int, _ x: Double, need: Double) -> WarCouncil.Post { WarCouncil.Post(province: p, x: x, y: 0, feature: 1, need: need) }

    func testManual750FullCoverKeepsEngagedButDoesNotRecallReserves() {
        let units = [force("engaged", 0, target: 1, movable: false), force("reserve", 1), force("bound", 2, target: 1)]
        let support = ManualHandoffPolicy.tallyAlliedPresence(manualUnits: [
            .init(id: "guard", troops: 4000, province: 1, destination: 2, still: true)
        ])
        for capital in [false, true] {
            let front = WarCouncil.Post(province: 1, x: 0, y: 0, feature: 1, need: 4000, mustHold: capital)
            let jobs = WarCouncil.assign(forces: units, defend: [front], hold: [], holdBudget: 0, attack: [], friendlySupport: support)
            XCTAssertEqual(jobs, ["engaged": .defend(1)])
        }
    }

    func testManual750ReliefThresholdAndNetShortfall() {
        let units = [force("far", 40), force("near", 1)]
        let front = post(1, 0, need: 10000)
        func plan(_ support: Double, _ forces: [WarCouncil.Force]) -> [String: WarCouncil.Duty] {
            WarCouncil.assign(forces: forces, defend: [front], hold: [], holdBudget: 0, attack: [],
                              reliefCosts: { _, _ in ["near": 1, "far": 40] }, friendlySupport: [1: support])
        }
        XCTAssertTrue(plan(999, units).isEmpty)
        XCTAssertEqual(plan(1000, units), ["near": .defend(1), "far": .defend(1)])
        XCTAssertEqual(plan(8000, units), ["near": .defend(1)])
        XCTAssertEqual(plan(8000, units), plan(8000, units.reversed()))
    }

    func testManual750ReorderAndSeaPassageCountOnlyAtDestination() {
        let trip = ArmyTravel(origin: TravelPoint(x: 0, y: 0), nodes: [10, 30])
        let land = WarCouncil.manualDestination(saved: 2, travel: trip, inCarrierTransit: false, carrierTarget: nil) { $0 / 10 }
        let sea = WarCouncil.manualDestination(saved: 1, travel: trip, inCarrierTransit: true, carrierTarget: 3) { _ in 1 }
        XCTAssertEqual(land, 3)
        XCTAssertEqual(sea, 3)
        XCTAssertEqual(WarCouncil.manualDestination(saved: nil, travel: trip, inCarrierTransit: false, carrierTarget: nil) { $0 / 10 }, 3)
        XCTAssertEqual(WarCouncil.manualDestination(saved: 3, travel: trip, inCarrierTransit: true, carrierTarget: nil) { _ in 1 }, 3)
        var stopped = trip
        stopped.status = .halted
        XCTAssertNil(WarCouncil.manualDestination(saved: 3, travel: stopped, inCarrierTransit: false, carrierTarget: nil) { $0 / 10 })
        let allies: [ManualHandoffPolicy.ManualUnit] = [
            .init(id: "march", troops: 2000, province: 1, destination: land, still: false),
            .init(id: "ship", troops: 3000, province: nil, destination: sea, still: false, atSea: true),
            .init(id: "withdraw", troops: 5000, province: 1, destination: 3, still: false, retreating: true),
            .init(id: "rest", troops: 5000, province: 1, destination: nil, still: true, reorganizing: true)
        ]
        let support = ManualHandoffPolicy.tallyAlliedPresence(manualUnits: allies)
        XCTAssertEqual(support, [3: 5000])
        XCTAssertEqual(support, ManualHandoffPolicy.tallyAlliedPresence(manualUnits: allies.reversed()))
        let jobs = WarCouncil.assign(forces: [force("near", 0)], defend: [post(3, 0, need: 5000), post(2, 1, need: 1000)],
                                     hold: [], holdBudget: 0, attack: [], friendlySupport: support)
        XCTAssertEqual(jobs["near"], .defend(2))
    }

    func testManual750MusterCountsAlliesAsReadyAndInColumn() {
        let orders: [String: WarCouncil.Duty] = ["first": .attack(9), "second": .attack(9)]
        let units = [force("first", 0, troops: 1000, target: 9), force("second", 1, troops: 1000)]
        let goal = post(9, 0, need: 5000)
        XCTAssertEqual(WarCouncil.muster(orders, forces: units, attack: [goal], rally: [9: 5])["second"], .stage(at: 5, goal: 9))
        XCTAssertEqual(WarCouncil.muster(orders, forces: units, attack: [goal], rally: [9: 5], friendlySupport: [9: 3000]), orders)
    }

    func testManual750ReleaseRetainsGuardMarchAndCarrierPost() {
        for (moving, carrier, expected) in [(false, false, 1), (true, false, 3), (false, true, 3)] {
            let intent = ManualHandoffPolicy.resolveReleaseIntent(currentProvince: 1, activeDestination: 3,
                isMoving: moving, inCarrierTransit: carrier, isFriendlyCurrent: true)
            XCTAssertEqual(intent.retainedTarget, expected)
            XCTAssertEqual(intent.preserveCarrier, carrier)
            XCTAssertEqual(intent.decisionTag, expected == 1 ? "guarding" : "supporting")
            let units = [force("released", 100, target: intent.retainedTarget), force("reserve", 0)]
            let jobs = WarCouncil.assign(forces: units, defend: [post(expected, 0, need: 2000)], hold: [], holdBudget: 0, attack: [])
            XCTAssertEqual(jobs, ["released": .defend(expected)])
            XCTAssertEqual(jobs["released"]?.replaces(target: intent.retainedTarget, decision: intent.decisionTag), false)
        }
    }

    func testMuster730KeepsEachLiveColumnOnItsFrontUntilReliefOrClosure() {
        let east = WarCouncil.Force(id: "east", troops: 2000, x: 0, y: 0, feature: 1,
            target: 2, movable: true, province: 3, still: false, pledged: true, rallyPost: 4)
        let reserve = force("reserve", 7)
        let westGoal = post(1, 0, need: 2000), eastGoal = post(2, 100, need: 2000)
        func plan(_ units: [WarCouncil.Force], _ goals: [WarCouncil.Post],
                  relief: [WarCouncil.Post] = []) -> [String: WarCouncil.Duty] {
            WarCouncil.assign(forces: units, defend: relief, hold: [], holdBudget: 0, attack: goals,
                              reliefCosts: nil, rallyGoals: Set(goals.map(\.province)))
        }
        let expected: [String: WarCouncil.Duty] = ["east": .attack(2), "reserve": .attack(1)]
        for order in [[east, reserve], [reserve, east]] {
            XCTAssertEqual(plan(order, [westGoal, eastGoal]), expected)
            XCTAssertEqual(plan(order, [eastGoal, westGoal]), expected)
            XCTAssertEqual(plan(order, [westGoal])["east"], .attack(1))
            XCTAssertEqual(plan(order, [eastGoal], relief: [westGoal])["east"], .defend(1))
        }
    }

    func testMuster730RestingArmyDoesNotUseTheReserveNeededAtAnotherPost() {
        let units = [force("tired", 0), force("ready", 10)]
        let jobs = WarCouncil.assign(forces: units, defend: [], hold: [post(1, 0, need: 2000)],
            holdBudget: 2000, attack: [post(2, 50, need: 2000)], reliefCosts: nil, restAt: ["tired": 3])
        XCTAssertEqual(jobs, ["tired": .hold(3), "ready": .hold(1)])
    }

    func testOnlyAsManyArmiesAsTheInvasionCallsForTurnBack() {
        let forces = (0..<6).map { force("a\($0)", Double($0) * 10) }
        let duties = WarCouncil.assign(forces: forces, defend: [post(1, 0, need: 3000)], hold: [], holdBudget: 0, attack: [post(2, 100, need: 2500)])
        XCTAssertEqual(duties.values.filter { $0 == .defend(1) }.count, 2, "two armies of 2000 cover a need of 3000")
        XCTAssertEqual(duties["a0"], .defend(1), "the nearest go")
        XCTAssertEqual(duties["a1"], .defend(1))
        XCTAssertEqual(duties.values.filter { $0 == .attack(2) }.count, 4, "the rest stay on the offensive")
    }

    func testAnArmyAlreadyBoundForAPostKeepsItInsteadOfANearerOne() {
        let forces = [force("near", 1), force("bound", 500, target: 1)]
        let duties = WarCouncil.assign(forces: forces, defend: [post(1, 0, need: 1000)], hold: [], holdBudget: 0, attack: [post(2, 100, need: 1)])
        XCTAssertEqual(duties["bound"], .defend(1))
        XCTAssertEqual(duties["near"], .attack(2))
    }

    func testABesiegingArmyIsNotCalledAway() {
        let forces = [force("siege", 0, target: 9, movable: false), force("free", 800)]
        let duties = WarCouncil.assign(forces: forces, defend: [post(1, 0, need: 4000)], hold: [], holdBudget: 0, attack: [post(9, 0, need: 1000)])
        XCTAssertEqual(duties["siege"], .attack(9))
        XCTAssertEqual(duties["free"], .defend(1))
    }

    func testAHostTooStrongIsNotFedArmiesOneByOneUnlessItIsTheCapital() {
        let forces = [force("a", 0), force("b", 1)]
        let far = WarCouncil.assign(forces: forces, defend: [post(1, 0, need: 20000)], hold: [], holdBudget: 0, attack: [post(2, 5, need: 1000)])
        XCTAssertEqual(far["a"], .attack(2), "the armies go where they can do some good")
        let capital = WarCouncil.Post(province: 1, x: 0, y: 0, feature: 1, need: 20000, mustHold: true)
        let home = WarCouncil.assign(forces: forces, defend: [capital], hold: [], holdBudget: 0, attack: [post(2, 5, need: 1000)])
        XCTAssertEqual(home["a"], .defend(1), "a capital is held regardless")
    }

    func testHoldingForcesStayWithinTheirBudget() {
        let forces = (0..<4).map { force("a\($0)", Double($0)) }
        let duties = WarCouncil.assign(forces: forces, defend: [], hold: [post(1, 0, need: 2000), post(2, 0, need: 2000), post(3, 0, need: 2000)], holdBudget: 2500, attack: [post(4, 0, need: 1)])
        XCTAssertEqual(duties.values.filter { if case .hold = $0 { return true }; return false }.count, 2)
    }

    func testOutmatchedReliefDoesNotKeepMarchingArmiesCommitted() {
        let forces = [force("bound", 0, target: 1), force("free", 20)]
        let duties = WarCouncil.assign(forces: forces, defend: [post(1, 0, need: 20000)], hold: [], holdBudget: 0, attack: [post(2, 30, need: 1000)])
        XCTAssertEqual(duties["bound"], .attack(2), "a marching order must not commit a hopeless relief before the strength check")
        XCTAssertEqual(duties["free"], .attack(2))
    }

    func testOutmatchedReliefKeepsOnlyArmiesAlreadyEngagedThere() {
        let forces = [force("engaged", 0, target: 1, movable: false), force("bound", 10, target: 1), force("free", 20)]
        let duties = WarCouncil.assign(forces: forces, defend: [post(1, 0, need: 20000)], hold: [], holdBudget: 0, attack: [post(2, 30, need: 1000)])
        XCTAssertEqual(duties["engaged"], .defend(1), "an ongoing battle cannot be recalled")
        XCTAssertEqual(duties["bound"], .attack(2))
        XCTAssertEqual(duties["free"], .attack(2))
    }

    func testBoundReliefStillDefendsAnOutmatchedCapital() {
        let forces = [force("bound", 0, target: 1), force("free", 20)]
        let capital = WarCouncil.Post(province: 1, x: 0, y: 0, feature: 1, need: 20000, mustHold: true)
        let duties = WarCouncil.assign(forces: forces, defend: [capital], hold: [], holdBudget: 0, attack: [post(2, 30, need: 1000)])
        XCTAssertEqual(duties["bound"], .defend(1))
        XCTAssertEqual(duties["free"], .defend(1))
    }

    func testCancelledReliefCanReplaceMarchButOrdinaryAttacksKeepTheirProgress() {
        XCTAssertTrue(WarCouncil.Duty.attack(2).replaces(target: 1, decision: "supporting"))
        XCTAssertTrue(WarCouncil.Duty.attack(2).replaces(target: 1, decision: "guarding"))
        XCTAssertFalse(WarCouncil.Duty.attack(2).replaces(target: 1, decision: "attacking"))
        XCTAssertFalse(WarCouncil.Duty.attack(2).replaces(target: 1, decision: "returning"))
        XCTAssertFalse(WarCouncil.Duty.defend(1).replaces(target: 1, decision: "supporting"))
        XCTAssertTrue(WarCouncil.Duty.defend(2).replaces(target: 1, decision: "attacking"))
    }

    func testAColumnGathersBesideItsTargetAndGoesInTogether() {
        func army(_ id: String, at province: Int?, target: Int? = nil, pledged: Bool = false, waited: Double = 0, movable: Bool = true) -> WarCouncil.Force {
            WarCouncil.Force(id: id, troops: 2000, x: 0, y: 0, feature: 1, target: target, movable: movable, province: province, still: true, pledged: pledged, waited: waited)
        }
        let goal = post(9, 0, need: 6000), orders: [String: WarCouncil.Duty] = ["a": .attack(9), "b": .attack(9), "c": .attack(9)]
        // Nobody is at the gathering place yet: all three are sent there first.
        var forces = [army("a", at: 1), army("b", at: 2), army("c", at: 3)]
        var out = WarCouncil.muster(orders, forces: forces, attack: [goal], rally: [9: 5])
        XCTAssertEqual(out["a"], .stage(at: 5, goal: 9))
        XCTAssertEqual(out["c"], .stage(at: 5, goal: 9))
        // Two of three have gathered: not yet four fifths of the column.
        forces = [army("a", at: 5, target: 9, pledged: true), army("b", at: 5, target: 9, pledged: true), army("c", at: 3, target: 9, pledged: true)]
        out = WarCouncil.muster(orders, forces: forces, attack: [goal], rally: [9: 5])
        XCTAssertEqual(out["a"], .stage(at: 5, goal: 9))
        // All three stand ready: they go in.
        forces = [army("a", at: 5, target: 9, pledged: true), army("b", at: 5, target: 9, pledged: true), army("c", at: 5, target: 9, pledged: true)]
        out = WarCouncil.muster(orders, forces: forces, attack: [goal], rally: [9: 5])
        XCTAssertEqual(out["a"], .attack(9))
        XCTAssertEqual(out["c"], .attack(9))
        // Once two are on the march, the third follows without waiting behind.
        forces = [army("a", at: 5, target: 9), army("b", at: 5, target: 9), army("c", at: 5, target: 9, pledged: true)]
        out = WarCouncil.muster(orders, forces: forces, attack: [goal], rally: [9: 5])
        XCTAssertEqual(out["c"], .attack(9))
        // A column that has waited too long goes with what it has.
        forces = [army("a", at: 5, target: 9, pledged: true, waited: 50), army("b", at: 2), army("c", at: 3)]
        out = WarCouncil.muster(orders, forces: forces, attack: [goal], rally: [9: 5])
        XCTAssertEqual(out["a"], .attack(9))
        // Far too few for the target: they wait twice as long for reinforcements, but never for ever
        // (two hosts at one border each judged the other too strong and the war was never fought).
        let fortress = post(9, 0, need: 20000)
        forces = [army("a", at: 5, target: 9, pledged: true, waited: 20), army("b", at: 5, target: 9, pledged: true, waited: 20), army("c", at: 5, target: 9, pledged: true, waited: 20)]
        out = WarCouncil.muster(orders, forces: forces, attack: [fortress], rally: [9: 5])
        XCTAssertEqual(out["a"], .stage(at: 5, goal: 9))
        forces = [army("a", at: 5, target: 9, pledged: true, waited: 31), army("b", at: 5, target: 9, pledged: true, waited: 31), army("c", at: 5, target: 9, pledged: true, waited: 31)]
        out = WarCouncil.muster(orders, forces: forces, attack: [fortress], rally: [9: 5])
        XCTAssertEqual(out["a"], .attack(9))
        XCTAssertEqual(out["c"], .attack(9))
        // A lone army, and a target with no land of ours beside it, are not held back.
        XCTAssertEqual(WarCouncil.muster(["a": .attack(9)], forces: [army("a", at: 1)], attack: [goal], rally: [9: 5])["a"], .attack(9))
        XCTAssertEqual(WarCouncil.muster(orders, forces: [army("a", at: 1), army("b", at: 2), army("c", at: 3)], attack: [goal], rally: [:])["a"], .attack(9))
        XCTAssertEqual(WarCouncil.Duty.stage(at: 5, goal: 9).province, 5)
        XCTAssertFalse(WarCouncil.Duty.stage(at: 5, goal: 9).urgent)
        XCTAssertTrue(WarCouncil.Duty.attack(9).replaces(target: 5, decision: "staging"))
    }

    func testEveryFreeArmyGetsOrdersAndOnlyDefenceIsWorthARecall() {
        let forces = (0..<5).map { force("a\($0)", Double($0)) }
        let duties = WarCouncil.assign(forces: forces, defend: [], hold: [], holdBudget: 0, attack: [post(4, 0, need: 1)])
        XCTAssertEqual(duties.count, 5)
        XCTAssertFalse(WarCouncil.Duty.attack(1).urgent)
        XCTAssertTrue(WarCouncil.Duty.defend(1).urgent)
        XCTAssertTrue(WarCouncil.Duty.hold(1).urgent)
    }

    func testExpeditionRecallsNonFightingArmiesWhenHomelandInvaded() {
        // 本土危机下（远征主力尚未交战但被设为 movable），军机调度应立即将其转为 .defend 保卫本土/都城
        let exp = force("exp", 500, troops: 8000, target: 9, movable: true)
        let guardHome = force("home", 10, troops: 2000, target: 1, movable: true)
        let invadedCapital = WarCouncil.Post(province: 0, x: 0, y: 0, feature: 1, need: 9000, mustHold: true)
        let duties = WarCouncil.assign(forces: [exp, guardHome], defend: [invadedCapital], hold: [], holdBudget: 0, attack: [post(9, 500, need: 2000)])
        XCTAssertEqual(duties["exp"], .defend(0), "都城/本土危急时，未交战远征军应立即被召回驰援")
        XCTAssertEqual(duties["home"], .defend(0))
    }
}
