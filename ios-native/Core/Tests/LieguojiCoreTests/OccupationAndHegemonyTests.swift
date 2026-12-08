import XCTest
@testable import LieguojiCore

final class OccupationAndHegemonyTests: XCTestCase {

    // MARK: - 1. 零飞地盟军占领归属解析

    func testLegalCoreOwnerRestorationForAlliedLiberation() {
        let ctx = OccupationBeneficiary.Context(
            provinceId: "p_xuzhou",
            oldController: "japan",
            legalOwner: "roc",
            initialWarOwner: "roc",
            captor: "sichuan",
            aliveNations: ["roc", "sichuan", "japan"],
            coBelligerents: ["roc", "sichuan"],
            primaryWarLeaders: ["roc"],
            overlordOf: [:],
            adjacentCounts: ["sichuan": 1, "roc": 1],
            adjacentCoreHolders: [],
            isIndependentSeaLanding: false
        )
        let res = OccupationBeneficiary.resolve(ctx)
        XCTAssertEqual(res.beneficiary, "roc")
        XCTAssertEqual(res.reason, .legalRestoration)
    }

    func testPuppetOutsideCoreTransfersToOverlordButKeepsOwnClaimAndCore() {
        // 伪满洲国攻入北平（非核心、非宣称）-> 移交日本
        let beiping = OccupationBeneficiary.Context(
            provinceId: "p_beiping",
            oldController: "roc",
            legalOwner: "roc",
            initialWarOwner: "roc",
            captor: "manchukuo",
            aliveNations: ["japan", "manchukuo", "roc"],
            coBelligerents: ["japan", "manchukuo"],
            primaryWarLeaders: ["japan"],
            overlordOf: ["manchukuo": "japan"],
            vassalClaimPids: ["manchukuo": ["p_rehe", "p_shenyang"]],
            adjacentCounts: ["manchukuo": 2],
            adjacentCoreHolders: ["manchukuo"],
            isIndependentSeaLanding: false
        )
        let resBeiping = OccupationBeneficiary.resolve(beiping)
        XCTAssertEqual(resBeiping.beneficiary, "japan")
        XCTAssertEqual(resBeiping.reason, .overlordFromVassal)

        // 伪满洲国攻克热河（在自身历史宣称集内）-> 保留伪满
        let rehe = OccupationBeneficiary.Context(
            provinceId: "p_rehe",
            oldController: "roc",
            legalOwner: "roc",
            initialWarOwner: "roc",
            captor: "manchukuo",
            aliveNations: ["japan", "manchukuo", "roc"],
            coBelligerents: ["japan", "manchukuo"],
            primaryWarLeaders: ["japan"],
            overlordOf: ["manchukuo": "japan"],
            vassalClaimPids: ["manchukuo": ["p_rehe", "p_shenyang"]],
            adjacentCounts: ["manchukuo": 2],
            adjacentCoreHolders: ["manchukuo"],
            isIndependentSeaLanding: false
        )
        let resRehe = OccupationBeneficiary.resolve(rehe)
        XCTAssertEqual(resRehe.beneficiary, "manchukuo")
        XCTAssertEqual(resRehe.reason, .direct)
    }

    func testNonAdjacentAllyTransfersToAdjacentWarLeaderUnlessSeaLanding() {
        let inland = OccupationBeneficiary.Context(
            provinceId: "p_border",
            oldController: "enemy",
            legalOwner: "enemy",
            initialWarOwner: "enemy",
            captor: "helper",
            aliveNations: ["leader", "helper", "enemy"],
            coBelligerents: ["leader", "helper"],
            primaryWarLeaders: ["leader"],
            overlordOf: [:],
            adjacentCounts: ["leader": 2, "enemy": 2],
            adjacentCoreHolders: ["leader"],
            isIndependentSeaLanding: false
        )
        XCTAssertEqual(OccupationBeneficiary.resolve(inland).beneficiary, "leader")
        XCTAssertEqual(OccupationBeneficiary.resolve(inland).reason, .assistedWarLeader)

        // 独立跨海登陆（如日本登陆上海）保留登陆方占领权
        let landing = OccupationBeneficiary.Context(
            provinceId: "p_shanghai",
            oldController: "roc",
            legalOwner: "roc",
            initialWarOwner: "roc",
            captor: "japan",
            aliveNations: ["japan", "manchukuo", "roc"],
            coBelligerents: ["japan", "manchukuo"],
            primaryWarLeaders: ["japan"],
            overlordOf: ["manchukuo": "japan"],
            adjacentCounts: ["roc": 3],
            adjacentCoreHolders: ["roc"],
            isIndependentSeaLanding: true
        )
        XCTAssertEqual(OccupationBeneficiary.resolve(landing).beneficiary, "japan")
        XCTAssertEqual(OccupationBeneficiary.resolve(landing).reason, .direct)
    }

    func testCumulativeSiegeContributionBeatsLastHitThief() {
        let ctx = OccupationBeneficiary.Context(
            provinceId: "p_fort",
            oldController: "enemy",
            legalOwner: "enemy",
            initialWarOwner: "enemy",
            captor: "allyA",
            aliveNations: ["allyA", "allyB", "enemy"],
            coBelligerents: ["allyA", "allyB"],
            primaryWarLeaders: ["allyA", "allyB"],
            overlordOf: [:],
            adjacentCounts: ["allyA": 1, "allyB": 1],
            adjacentCoreHolders: ["allyA", "allyB"],
            isIndependentSeaLanding: false,
            siegeContributions: ["allyA": 120, "allyB": 880]
        )
        let res = OccupationBeneficiary.resolve(ctx)
        XCTAssertEqual(res.beneficiary, "allyB")
        XCTAssertEqual(res.reason, .highestSiegeContribution)
    }

    // MARK: - 2. 国家霸业：零开局白嫖 + 世界霸主席位 18 月登顶 / 6 月易主

    private func makeHegemonyTestRun(empireProvs: Int, rivalProvs: Int, empireTroops: Int, rivalTroops: Int) -> JS {
        let r = JS.object()
        r.world = JS.object()
        r.world.day = JS(0)
        r.world.nextEventId = JS(1)
        r.world.events = .array([])
        r.world.custom = JS.object()
        let n1 = JS.object(); n1.id = JS("emp"); n1.name = JS("大帝国")
        let n2 = JS.object(); n2.id = JS("riv"); n2.name = JS("劲敌国")
        r.world.nations = .array([n1, n2])
        var provs = [JS]()
        for i in 0..<empireProvs {
            let p = JS.object(); p.id = JS("pe_\(i)"); p.name = JS("帝州\(i)"); p.controller = JS("emp"); p.legalOwner = JS("emp")
            provs.append(p)
        }
        for i in 0..<rivalProvs {
            let p = JS.object(); p.id = JS("pr_\(i)"); p.name = JS("敌州\(i)"); p.controller = JS("riv"); p.legalOwner = JS("riv")
            provs.append(p)
        }
        r.world.provinces = .array(provs)
        let a1 = JS.object(); a1.id = JS("a1"); a1.nationId = JS("emp"); a1.troops = JS(empireTroops); a1.status = JS("idle")
        let a2 = JS.object(); a2.id = JS("a2"); a2.nationId = JS("riv"); a2.troops = JS(rivalTroops); a2.status = JS("idle")
        r.world.armies = .array([a1, a2])
        r.world.statecraft = JS.object(); r.world.statecraft.provinces = .array([]); r.world.statecraft.relations = .array([])
        r.life = JS.object(); r.life.currentDate = JS.object(); r.life.currentDate.year = JS(1937); r.life.currentDate.month = JS(7)
        r.finance = JS.object(); r.finance.nations = JS.object()
        let f1 = JS.object(); f1.gold = JS(9000); f1.income = JS(400); f1.corruption = JS(2)
        let f2 = JS.object(); f2.gold = JS(1200); f2.income = JS(90); f2.corruption = JS(10)
        r.finance.nations["emp"] = f1; r.finance.nations["riv"] = f2
        r.destiny = JS.object(); r.destiny.nations = JS.object()
        let d1 = JS.object(); d1.destiny = JS(88)
        let d2 = JS.object(); d2.destiny = JS(55)
        r.destiny.nations["emp"] = d1; r.destiny.nations["riv"] = d2
        r.alliances = JS.object(); r.alliances.records = .array([])
        r.vassals = JS.object(); r.vassals.records = .array([])
        r.history = JS.object(); r.history.nextEntryId = JS(1); r.history.entries = .array([]); r.history.records = .array([])
        r.chronicle = JS.object(); r.chronicle.nextEntryId = JS(1); r.chronicle.entries = .array([])
        r.clock = JS.object(); r.clock.tick = JS(0)
        r.regimes = JS.object(); r.regimes.enabled = JS(true)
        r.regimes.corruption = JS.object(); r.regimes.corruption["emp"] = JS(2); r.regimes.corruption["riv"] = JS(10)
        return r
    }

    func testHugeEmpireCannotClaimAnyMissionOnDayZeroOrBeforeGate() {
        let prev = UnitKinds.enabled
        UnitKinds.enabled = true
        defer { UnitKinds.enabled = prev }

        let r = makeHegemonyTestRun(empireProvs: 40, rivalProvs: 10, empireTroops: 180_000, rivalTroops: 30_000)
        GrandSystems.captureBaselineIfNeeded(r)

        let day0 = GrandSystems.evaluateMissions(r, nationId: "emp")
        XCTAssertEqual(day0.count, 10)
        XCTAssertEqual(day0.filter(\.done).count, 0, "开局第 0 天任何霸业均不可直接领赏")

        // 即便暴增国库与兵力，未满 180 天仍不可领赏
        r.world.day = JS(120)
        r.finance.nations["emp"].gold = JS(50_000)
        r.world.armies[0].troops = JS(400_000)
        let day120 = GrandSystems.evaluateMissions(r, nationId: "emp")
        XCTAssertEqual(day120.filter(\.done).count, 0, "未满最低经过天数前不可提前领赏")

        // 满 180 天后，确实达成相对增长目标的立基使命解锁
        r.world.day = JS(185)
        let day185 = GrandSystems.evaluateMissions(r, nationId: "emp")
        let doneIds = Set(day185.filter(\.done).map(\.spec.id))
        XCTAssertTrue(doneIds.contains("richTreasury"))
        XCTAssertTrue(doneIds.contains("mightyArmy"))
        XCTAssertFalse(doneIds.contains("expandRealm"), "未净增疆域时开疆拓土不应解锁")
    }

    func testWorldHegemonySeatCrownedAfter18MonthsAndLostAfter6Months() {
        let prev = UnitKinds.enabled
        UnitKinds.enabled = true
        defer { UnitKinds.enabled = prev }

        let r = makeHegemonyTestRun(empireProvs: 20, rivalProvs: 8, empireTroops: 120_000, rivalTroops: 20_000)
        for m in 1...17 {
            GrandSystems.evaluateWorldHegemonies(r, monthKey: m)
        }
        XCTAssertTrue(GrandSystems.heldHegemonySeats(r, nationId: "emp").isEmpty, "第 17 月尚未满 18 月登顶门槛")

        GrandSystems.evaluateWorldHegemonies(r, monthKey: 18)
        XCTAssertTrue(GrandSystems.heldHegemonySeats(r, nationId: "emp").contains("land"), "连续 18 月领先 ≥25% 后应加冕陆权霸主")

        // 劲敌反超后宽限 5 个月仍保留，第 6 个月摘冠
        r.world.armies[0].troops = JS(10_000)
        r.world.armies[1].troops = JS(250_000)
        for m in 19...23 {
            GrandSystems.evaluateWorldHegemonies(r, monthKey: m)
        }
        XCTAssertTrue(GrandSystems.heldHegemonySeats(r, nationId: "emp").contains("land"))
        GrandSystems.evaluateWorldHegemonies(r, monthKey: 24)
        XCTAssertFalse(GrandSystems.heldHegemonySeats(r, nationId: "emp").contains("land"), "失势满 6 个月应失去陆权霸主席位")
    }
}
