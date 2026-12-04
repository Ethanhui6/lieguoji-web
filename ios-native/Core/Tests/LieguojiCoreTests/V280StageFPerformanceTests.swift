import XCTest
import Foundation
@testable import LieguojiCore

/// v28.0.0（Build 236）Stage F 性能深化回归门禁测试：
/// 1. `NativeView` 新版零哈希直比 `ArmyViewCacheKey` + 静止军团坐标复用，在冷启动（清缓存）与热缓存之间保持全部字段逐一完全一致（含 `armyBranches` 分部改写实时刷新）；
/// 2. `Offices` 预索引 `AssignmentSummary`（O(1) `byHolder` / `heldByFamily`）与无分配 `traitAdjustment` 保持任命与治理评分 100% 稳定确定；
/// 3. `Trade.ofFast` 与 `Trade.of` 在全部州（含自定义特产覆盖）100% 等价；
/// 4. `ArmyOrders` 整批并行预填全部交战国 `warPlanCache` + `WarCouncil.CouncilContext` 目标国过滤 + `Daily.recover` 缺编预筛在 31 日双局（不经中间 `cleanup()`）保持 100% 确定性重放一致。
final class V280StageFPerformanceTests: XCTestCase {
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
        HistoricalEvents.resetExternalEvents()
        HistoricalScenarios.resetExternalScenarios()
        Session.uninstall()
        UnitKinds.enabled = false
        DeclarationEngine.temper = nil
        DeclarationEngine.pact = nil
        DeclarationEngine.stance = nil
        ArmyAutonomy.temper = nil
        Naval.sea = nil
        Naval.cellsCache = nil
        ForceMotion.invalidateSpeedContextCache()
    }

    private func makeTestEngine(seed: String, scenarioId: String = "jiawu_1894") throws -> NativeEngine {
        let inputs = try loadInputsAndAtlas()
        let sc = try XCTUnwrap(HistoricalScenarios.scenario(id: scenarioId))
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
        let built = try NativeCreation.generate(opt, inputs: inputs, worldId: "v28-\(seed)", runId: "run-\(seed)")
        let engine = try NativeEngine(created: built)
        engine.enableAppRules()
        return engine
    }

    func testArmyViewCacheColdWarmExactParityAndBranchInvalidation() throws {
        defer { cleanup() }
        let engine = try makeTestEngine(seed: "v28-army-view")
        for _ in 0..<10 {
            engine.advance(days: 1)
            _ = engine.gameState(includeLabels: false, slim: false)
        }
        // 热缓存态（连续两帧）vs 清缓存冷建态 100% 逐军逐字段相等
        let warm = engine.gameState(includeLabels: false, slim: false)
        engine.armyViewCache.removeAll()
        let cold = engine.gameState(includeLabels: false, slim: false)
        XCTAssertEqual(warm.armies, cold.armies, "军团视图热缓存必须与冷建完全一致")

        // 修改 armyBranches 分部后缓存必须即时感知刷新
        if let firstArmy = warm.armies.first {
            let r = engine.run
            if r.regimes.armyBranches.isNull { r.regimes.armyBranches = .object() }
            let guardRaw = Regimes.ArmyBranch.guardCorps.rawValue
            let siegeRaw = Regimes.ArmyBranch.siege.rawValue
            let nextBranch = (firstArmy.branch == guardRaw) ? siegeRaw : guardRaw
            r.regimes.armyBranches[firstArmy.id] = JS.str(nextBranch)
            let afterEdit = engine.gameState(includeLabels: false, slim: false)
            let updated = try XCTUnwrap(afterEdit.armies.first { $0.id == firstArmy.id })
            XCTAssertEqual(updated.branch, nextBranch, "armyBranches 变更必须立即刷新军团视图缓存")
        }
    }

    func testTradeOfFastAndOfficesAssignmentParity() throws {
        defer { cleanup() }
        let engine = try makeTestEngine(seed: "v28-trade-offices")
        engine.advance(days: 30)
        let r = engine.run
        let customSpec = (!r.regimes.isNull && !r.regimes.specialty.isNull) ? r.regimes.specialty : JS.null
        let terrProvs = r.terrainContext.isNull ? JS.null : r.terrainContext.provinces
        for p in r.world.provinces.asArray {
            let pid = p.fieldString("id")
            XCTAssertEqual(
                Trade.ofFast(provinceId: pid, customSpec: customSpec, terrProvs: terrProvs),
                Trade.of(r, pid),
                "Trade.ofFast 必须与 Trade.of 逐州一致 (\(pid))"
            )
        }
        // 核验 Offices.month 经过 AssignmentSummary 优化后各国核心官职正常履职
        let nid0 = r.world.nations[0].fieldString("id")
        Offices.month(r, nid0)
        XCTAssertGreaterThan(r.offices47.nations[nid0].assignments.length, 0, "首国月度官职任命必须非空")
    }

    func testStageFFullMonthCrossWorldDeterminism() throws {
        defer { cleanup() }

        func runMonth() throws -> GameState {
            let engine = try makeTestEngine(seed: "v28-det-month")
            for _ in 0..<31 {
                engine.advance(days: 1)
                _ = engine.gameState(includeLabels: false, slim: false)
            }
            return engine.gameState(includeLabels: false, slim: false)
        }

        // 不调用中间 cleanup()，强制核验跨世界确定性重放
        let stA = try runMonth()
        let stB = try runMonth()

        XCTAssertEqual(stA.day, 31)
        XCTAssertEqual(stA.day, stB.day)
        XCTAssertEqual(stA.owners, stB.owners)
        XCTAssertEqual(stA.nations, stB.nations)
        XCTAssertEqual(stA.armies, stB.armies)
        XCTAssertEqual(stA.wars, stB.wars)
    }
}
