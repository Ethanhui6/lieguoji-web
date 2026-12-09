import XCTest
@testable import LieguojiCore

final class UnifiedMilitaryDirectorTests: XCTestCase {

    private func makeRun(appEnabled: Bool, armyStatus: String = "moving") -> JS {
        UnitKinds.enabled = appEnabled
        let r = JS.object()
        let reg = JS.object()
        reg.enabled = JS.bool(appEnabled)
        r.regimes = reg

        let pos = JS.object()
        let recs = JS.object()
        let aRec = JS.object()
        aRec.status = JS.str(armyStatus)
        recs["a1"] = aRec
        pos.records = recs
        r.armyPositions = pos

        let world = JS.object()
        let a1 = JS.object()
        a1.id = JS.str("a1")
        a1.troops = JS.int(5000)
        a1.status = JS.str("idle")
        world.armies = .array([a1])
        world.day = JS.int(10)
        r.world = world
        return r
    }

    override func tearDown() {
        UnitKinds.enabled = false
        super.tearDown()
    }

    func testDefaultDailyV2PipelineDisabledForSingleAuthorityPerformance() {
        XCTAssertFalse(GrandMilitaryCoordinatorV2.enableDailyV2Pipeline)
    }

    func testGoldenModeBypassesLocksCompletely() {
        let r = makeRun(appEnabled: false, armyStatus: "moving")
        UnifiedMilitaryDirector.recordCommitment(r, armyId: "a1", targetProvinceIdx: 5, authority: .operational, score: 80, commitDays: 10, day: 10)
        XCTAssertTrue(r.regimes.cmdLock.isNull)
        XCTAssertTrue(UnifiedMilitaryDirector.shouldAcceptOrder(r, armyId: "a1", nationIdx: 0, targetProvinceIdx: 5, authority: .tactical, score: 10, soa: nil, day: 10))
        XCTAssertTrue(UnifiedMilitaryDirector.shouldAcceptHalt(r, armyId: "a1", authority: .tactical, day: 10))
    }

    func testCommitmentLockPreventsThrashingAndDeduplicatesSameTarget() {
        let r = makeRun(appEnabled: true, armyStatus: "moving")
        UnifiedMilitaryDirector.recordCommitment(r, armyId: "a1", targetProvinceIdx: 12, authority: .operational, score: 80, commitDays: 8, day: 10)

        // 同目标在途去重
        XCTAssertFalse(UnifiedMilitaryDirector.shouldAcceptOrder(r, armyId: "a1", nationIdx: 0, targetProvinceIdx: 12, authority: .emergency, score: 120, soa: nil, day: 12))
        // 低权限无法覆盖在途战役锁，也无法急停
        XCTAssertFalse(UnifiedMilitaryDirector.shouldAcceptOrder(r, armyId: "a1", nationIdx: 0, targetProvinceIdx: 14, authority: .tactical, score: 200, soa: nil, day: 12))
        XCTAssertFalse(UnifiedMilitaryDirector.shouldAcceptHalt(r, armyId: "a1", authority: .tactical, day: 12))
        // 同权限需满足 ≥ 1.25× 迟滞门槛
        XCTAssertFalse(UnifiedMilitaryDirector.shouldAcceptOrder(r, armyId: "a1", nationIdx: 0, targetProvinceIdx: 14, authority: .operational, score: 95, soa: nil, day: 12))
        XCTAssertTrue(UnifiedMilitaryDirector.shouldAcceptOrder(r, armyId: "a1", nationIdx: 0, targetProvinceIdx: 14, authority: .operational, score: 101, soa: nil, day: 12))
        // 紧急权限可立即打破
        XCTAssertTrue(UnifiedMilitaryDirector.shouldAcceptOrder(r, armyId: "a1", nationIdx: 0, targetProvinceIdx: 3, authority: .emergency, score: 90, soa: nil, day: 12))
        // 到期后自动放行
        XCTAssertTrue(UnifiedMilitaryDirector.shouldAcceptOrder(r, armyId: "a1", nationIdx: 0, targetProvinceIdx: 14, authority: .tactical, score: 40, soa: nil, day: 19))
    }

    func testIdleArmyClearAndPruneExpiredLocks() {
        let r = makeRun(appEnabled: true, armyStatus: "arrived")
        UnifiedMilitaryDirector.recordCommitment(r, armyId: "a1", targetProvinceIdx: 7, authority: .operational, score: 80, commitDays: 5, day: 10)
        // 已到达/静止的部队不受跨目标锁死
        XCTAssertTrue(UnifiedMilitaryDirector.shouldAcceptOrder(r, armyId: "a1", nationIdx: 0, targetProvinceIdx: 9, authority: .tactical, score: 50, soa: nil, day: 11))

        UnifiedMilitaryDirector.recordCommitment(r, armyId: "dead_army", targetProvinceIdx: 2, authority: .tactical, score: 50, commitDays: 20, day: 10)
        UnifiedMilitaryDirector.pruneExpiredLocks(r, day: 12)
        XCTAssertFalse(r.regimes.cmdLock["a1"].isNull)
        XCTAssertTrue(r.regimes.cmdLock["dead_army"].isNull)

        UnifiedMilitaryDirector.clearCommitment(r, armyId: "a1")
        XCTAssertTrue(r.regimes.cmdLock["a1"].isNull)
    }
}
