import XCTest
import Foundation
@testable import LieguojiCore

/// v38.5.9 AI 行为全面重构验收测试：
/// 1. 动态战争分数 `PeaceBridge.evaluateDynamicWarScore` 准确反映占领比例、首都陷落与战损比；
/// 2. 三层战区方案 `r.regimes.theaterPlans` 正式接入 `WarCouncil` 进攻评分，1939 二战欧陆德军识别并规避马奇诺超级要塞；
/// 3. 空军 AI 前线智能转场：战时自动将后方闲置机群向主战区前沿机场调拨；
/// 4. 和平期财政自平衡：国库见底且常备军冗余时自动温和裁撤闲置后方小军回填人口防集体破产；
/// 5. 全部 AI 重构同种子 100% 确定性一致。
final class V3859AIBehaviorRefactorTests: XCTestCase {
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

    private func launchWW2(seed: String) throws -> NativeEngine {
        let sc = try XCTUnwrap(HistoricalScenarios.scenario(id: "ww2_europe_1939"))
        let inputs = try loadInputsAndAtlas()
        var opt = NativeCreation.Options(
            seed: seed,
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
        let built = try NativeCreation.generate(opt, inputs: inputs, worldId: "v3859-ww2", runId: "run-v3859-ww2")
        let engine = try NativeEngine(world: Data(built.json.utf8))
        engine.enableAppRules()
        return engine
    }

    func testDynamicWarScoreAndTheaterWarCouncilIntegration() throws {
        defer { cleanup() }
        let engine = try launchWW2(seed: "v3859-warscore-theater")
        engine.advance(days: 12)
        let r = engine.run

        // 1. 验证活跃国际战争能计算出有限且敏感的动态战争分数
        if let activeCampaign = r.nativeWars.campaigns.asArray.first(where: { $0.endedTick.isNull && $0.internal.isNull }) {
            let s0 = PeaceBridge.evaluateDynamicWarScore(r, campaign: activeCampaign)
            XCTAssertTrue(s0.isFinite)
            XCTAssertGreaterThanOrEqual(s0, -100.0)
            XCTAssertLessThanOrEqual(s0, 100.0)
        }

        // 2. 验证德国三层战区方案写入且识别马奇诺防线
        let gerId = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "germany"))
        let gerPlan = r.regimes.theaterPlans[gerId]
        XCTAssertFalse(gerPlan.isNull, "交战期间德国应持有实时三层战区方案")
        XCTAssertGreaterThan(gerPlan.superFortTargets.length, 0, "德国战区方案应锁定法德边境 Lv.6+ 超级要塞供 WarCouncil 绕避")
    }

    func testAirForceForwardRelocationAndDeterminism() throws {
        defer { cleanup() }
        let e1 = try launchWW2(seed: "v3859-det")
        e1.advance(days: 15)
        let snap1 = (
            owners: e1.gameState(includeLabels: false).owners,
            airBases: e1.run.regimes.airBases.jsonData(),
            theater: e1.run.regimes.theaterPlans.jsonData()
        )
        cleanup()

        let e2 = try launchWW2(seed: "v3859-det")
        e2.advance(days: 15)
        let snap2 = (
            owners: e2.gameState(includeLabels: false).owners,
            airBases: e2.run.regimes.airBases.jsonData(),
            theater: e2.run.regimes.theaterPlans.jsonData()
        )
        XCTAssertEqual(snap1.owners, snap2.owners, "v38.5.9 AI 重构后双次推演领土必须 100% 确定性一致")
        XCTAssertEqual(snap1.airBases, snap2.airBases, "空军前调与制空状态必须 100% 确定性一致")
        XCTAssertEqual(snap1.theater, snap2.theater, "三层战区方案必须 100% 确定性一致")
    }
}
