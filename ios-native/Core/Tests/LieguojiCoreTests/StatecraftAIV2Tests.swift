import XCTest
@testable import LieguojiCore

final class StatecraftAIV2Tests: XCTestCase {

    /// 验证经典 Golden 模式（`regimes.enabled == false`）下治国 V2 引擎完全静默零副作用。
    func testGoldenModeIsolation() {
        let r = JS.object()
        r.regimes = JS.object()
        r.regimes.enabled = JS(false)
        let res = StatecraftCoordinatorV2.month(
            r,
            nationId: "n1",
            monthKey: 12,
            atWar: false,
            corruption: 15.0,
            destiny: 60.0,
            adminSkill: 70,
            militarySkill: 65,
            diplomaticSkill: 60,
            capitalPid: "p1",
            addDestiny: { _ in XCTFail("Golden mode must not mutate destiny") }
        )
        XCTAssertNil(res)
    }

    /// 验证财政姿态在和平充裕、全面危战与战后低国运场景下切换合理且严格确定性。
    func testFiscalBudgetStanceSelectionAndDeterminism() {
        func makeRuntime(gold: Double, income: Double, escRung: Int) -> JS {
            let r = JS.object()
            r.world = JS.object()
            r.world.day = JS(180)
            r.world.nations = .array()
            r.world.relations = .array()
            r.regimes = JS.object()
            r.regimes.enabled = JS(true)
            r.regimes.escalationV2 = JS.object()
            let esc = JS.object()
            esc.rung = JS(escRung)
            r.regimes.escalationV2["n1"] = esc
            r.finance = JS.object()
            r.finance.nations = JS.object()
            let fn = JS.object()
            fn.gold = JS(gold)
            fn.goldPerMonth = JS(income)
            r.finance.nations["n1"] = fn
            return r
        }

        let peaceR = makeRuntime(gold: 2_400, income: 180, escRung: 1)
        let peaceDec = FiscalBudgetAI.evaluateAndApply(
            peaceR, nationId: "n1", monthKey: 10, atWar: false,
            corruption: 18, destiny: 70, adminSkill: 75, militarySkill: 60,
            landProvs: [], addDestiny: { _ in }
        )
        XCTAssertEqual(peaceDec.stance, .peacetimeGrowth)
        XCTAssertEqual(peaceDec.recommendedTaxKey, "light")

        let warR1 = makeRuntime(gold: 280, income: 120, escRung: 4)
        let warDec1 = FiscalBudgetAI.evaluateAndApply(
            warR1, nationId: "n1", monthKey: 10, atWar: true,
            corruption: 22, destiny: 55, adminSkill: 65, militarySkill: 80,
            landProvs: [], addDestiny: { _ in }
        )
        XCTAssertEqual(warDec1.stance, .totalWar)
        XCTAssertEqual(warDec1.recommendedTaxKey, "heavy")

        let warR2 = makeRuntime(gold: 280, income: 120, escRung: 4)
        let warDec2 = FiscalBudgetAI.evaluateAndApply(
            warR2, nationId: "n1", monthKey: 10, atWar: true,
            corruption: 22, destiny: 55, adminSkill: 65, militarySkill: 80,
            landProvs: [], addDestiny: { _ in }
        )
        XCTAssertEqual(warDec1, warDec2)

        let recoverR = makeRuntime(gold: 900, income: 120, escRung: 1)
        let recoverDec = FiscalBudgetAI.evaluateAndApply(
            recoverR, nationId: "n1", monthKey: 10, atWar: false,
            corruption: 54, destiny: 36, adminSkill: 70, militarySkill: 50,
            landProvs: [], addDestiny: { _ in }
        )
        XCTAssertEqual(recoverDec.stance, .postWarReconstruction)
        XCTAssertEqual(recoverDec.recommendedTaxKey, "light")
    }
}
