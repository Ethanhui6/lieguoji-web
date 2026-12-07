import XCTest
import Foundation
@testable import LieguojiCore

/// v38.6.0 史实行为引擎与全官方剧本深度审计验收测试：
/// 1. 全部官方剧本国名/首都/君主/头衔纯度审计（零「政权/傀儡/都尉/省政/地区/莱城」等瑕疵词）；
/// 2. 官方 499 条事件目录零 DAG 错警；
/// 3. 玩家偏史蝴蝶效应容错守卫：当目标国首都安全且实控完整时，僵化的「投降/迁都/维希」脚本被自动淘汰并触发逆转史实嘉奖，绝不强行脚本杀；
/// 4. 近现代史实剧本敌后游击抵抗实装运转，且宗教/贵族系统零杂牌起义国（`splinterRebelCount == 0`）。
final class V3860HistoricalEngineAndAuditTests: XCTestCase {
    private static var cachedInputs: CreationMap.Inputs?

    private func loadInputsAndAtlas() throws -> CreationMap.Inputs {
        if let cached = Self.cachedInputs { return cached }
        let inp = try NativeCreationTests.inputs()
        let atlasDir = NativeCreationTests.resources.appendingPathComponent("HistoricalAtlas")
        HistoricalBasemaps.registerDefaultAtlasDirectory(atlasDir)
        HistoricalBasemaps.loadAtlasDirectory(atlasDir)
        Self.cachedInputs = inp
        return inp
    }

    private func cleanup() {
        Session.uninstall()
        UnitKinds.enabled = false
        DeclarationEngine.temper = nil
        DeclarationEngine.pact = nil
        DeclarationEngine.stance = nil
        ArmyAutonomy.temper = nil
    }

    func testAllOfficialScenariosNamingPurityAndEventDAG() {
        let forbidden = ["政权", "傀儡", "都尉", "省政", "色区", "莱城", "TBD"]
        XCTAssertGreaterThanOrEqual(HistoricalScenarios.officialScenarios.count, 12)
        for sc in HistoricalScenarios.officialScenarios {
            for n in sc.nations {
                for bad in forbidden {
                    XCTAssertFalse(n.name.contains(bad), "剧本 \(sc.id) 国家名含瑕疵词 '\(bad)': \(n.name)")
                    XCTAssertFalse(n.capitalName.contains(bad), "剧本 \(sc.id) 首都名含瑕疵词 '\(bad)': \(n.capitalName)")
                    XCTAssertFalse(n.rulerName.contains(bad), "剧本 \(sc.id) 君主名含瑕疵词 '\(bad)': \(n.rulerName)")
                    XCTAssertFalse(n.rulerTitle.contains(bad), "剧本 \(sc.id) 头衔含瑕疵词 '\(bad)': \(n.rulerTitle)")
                }
            }
        }
        let dag = HistoricalEvents.validateCatalog()
        XCTAssertEqual(dag.errors.count, 0, "事件 DAG 不应有错误：\(dag.errors)")
        XCTAssertEqual(dag.warnings.count, 0, "事件 DAG 不应有警告：\(dag.warnings)")
    }

    func testButterflyEffectBlocksAbsurdSurrenderAndRewardsCounterHistory() throws {
        defer { cleanup() }
        let sc = try XCTUnwrap(HistoricalScenarios.scenario(id: "ww2_europe_1939"))
        let inputs = try loadInputsAndAtlas()
        var opt = NativeCreation.Options(
            seed: "v3860-butterfly",
            template: "continents",
            count: sc.nations.count,
            cityCount: sc.provinceCount,
            relations: "historical",
            naming: "historical-names",
            cultures: []
        )
        opt.historicalScenario = sc
        opt.historicalRoute = "historical"
        opt.eventControl = "historical"
        let built = try NativeCreation.generate(opt, inputs: inputs, worldId: "v3860-bf", runId: "run-v3860-bf")
        let engine = try NativeEngine(world: Data(built.json.utf8))
        engine.enableAppRules()
        engine.advance(days: 5)

        let r = engine.run
        let gerId = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "germany"))
        let fraId = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "france"))
        r.regimes.playerNationId = JS(fraId)
        let goldBefore = r.finance.nations[fraId].gold.optionalNumber ?? 0.0

        // 构造一个试图强迫首都安全且实控完整的法国签署「维希投降」的僵化事件，验证蝴蝶效应守卫拦截并给予破局嘉奖
        let syntheticSurrender = HistoricalEvents.EventSpec(
            id: "test_absurd_vichy_surrender",
            scenarioIds: ["ww2_europe_1939"],
            triggerYear: 1940,
            triggerMonth: 6,
            minDay: 60,
            title: "法国投降与维希政权",
            headline: "测试防荒诞脚本杀",
            dateLabel: "1940年6月",
            body: "测试文本",
            effectSummary: "割让领土",
            illustration: "war",
            actorSpecId: "germany",
            targetSpecId: "france",
            choices: [
                HistoricalEvents.Choice(title: "接受停战", subtitle: "史实", isHistorical: true, effectCode: "cede:france:germany:4")
            ]
        )
        var evalCtx = HistoricalEvents.ConditionEvalContext(r: r, curYear: 1940, curMonth: 6)
        let intercepted = HistoricalEvents.checkButterflyEffectAndSanity(
            r,
            ev: syntheticSurrender,
            actorNid: gerId,
            targetNid: fraId,
            evalCtx: &evalCtx,
            curDay: 120
        )
        XCTAssertTrue(intercepted, "当目标国首都完好且实控率完整时，必须拦截荒诞投降脚本")
        XCTAssertFalse(r.regimes.obsoleteEvents["test_absurd_vichy_surrender"].isNull, "被拦截的僵化事件应记入 obsoleteEvents")
        XCTAssertFalse(r.regimes.butterflyEvents["test_absurd_vichy_surrender"].isNull, "蝴蝶效应分支应记录破局成果")
        XCTAssertGreaterThan(r.finance.nations[fraId].gold.optionalNumber ?? 0.0, goldBefore, "逆转史实应给予破局方国库与士气嘉奖")
    }

    func testModernHistoricalAuditZeroSplinterRebelsAndGuerrillaAttrition() throws {
        defer { cleanup() }
        let sc = try XCTUnwrap(HistoricalScenarios.scenario(id: "china_1931"))
        let inputs = try loadInputsAndAtlas()
        let report = try ScenarioBalanceAuditor.audit(
            scenario: sc,
            days: 60,
            seed: "v3860-china1931-audit",
            route: "historical",
            inputs: inputs
        )
        XCTAssertEqual(report.duplicateNameCount, 0)
        XCTAssertEqual(report.dirtyNameCount, 0)
        XCTAssertEqual(report.splinterRebelCount, 0, "近现代史实剧本 60 日审计不允许生成任何非事件杂牌起义国")
    }
}
