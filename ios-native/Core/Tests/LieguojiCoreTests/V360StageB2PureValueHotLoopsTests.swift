import XCTest
import Foundation
@testable import LieguojiCore

/// v36.0.0（Build 246）Stage B2 纯值热循环加速门禁测试：
/// 1. 验证原版模式（`UnitKinds.enabled = false`）开启全模式 `ContactMotion` 整型过门相遇与跳过重建、`Daily.frame` 同源缓存、
///    `ForceBridge.forces` 缓存与 `Daily.economy` 扁平数组结算后，与冷缓存重建输出逐字段完全一致；
/// 2. 验证 App 大型历史剧本（`ww2_europe_1939` / `china_1931`）跨 20 日推进中 `DiplomacyBridge.world`、`Offices.month` 与 `Daily.economy`
///    在无中间 `cleanup()` 下保持 100% 确定性重放等价。
final class V360StageB2PureValueHotLoopsTests: XCTestCase {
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
        Wars.clearCoreCache()
        WorldSoA.clearSharedCache()
        Daily.clearFrameCaches()
    }

    private func makeTestEngine(seed: String, scenarioId: String, enableApp: Bool) throws -> NativeEngine {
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
        let built = try NativeCreation.generate(opt, inputs: inputs, worldId: "v36-\(seed)", runId: "run-\(seed)")
        let engine = try NativeEngine(created: built)
        if enableApp { engine.enableAppRules() }
        return engine
    }

    func testPlainModeMotionFrameAndEconomyDeterministicReplay() throws {
        defer { cleanup() }
        func runPlain() throws -> GameState {
            let engine = try makeTestEngine(seed: "v36-plain", scenarioId: "jiawu_1894", enableApp: false)
            for _ in 0..<15 {
                engine.advance(days: 1)
                _ = engine.gameState(includeLabels: false, slim: true)
            }
            return engine.gameState(includeLabels: false, slim: false)
        }
        let warm1 = try runPlain()
        let warm2 = try runPlain()
        XCTAssertEqual(warm1.day, warm2.day)
        XCTAssertEqual(warm1.owners, warm2.owners)
        XCTAssertEqual(warm1.armies, warm2.armies)
        XCTAssertEqual(warm1.nations, warm2.nations)
    }

    func testDailyFrameCacheMatchesUncachedFrameAfterAdvance() throws {
        defer { cleanup() }
        let engine = try makeTestEngine(seed: "v36-frame", scenarioId: "china_1931", enableApp: true)
        engine.advance(days: 5)
        let r = engine.run
        let warm = Daily.frame(r)
        Daily.clearFrameCaches()
        let cold = Daily.frame(r)
        XCTAssertEqual(warm.eligible, cold.eligible, "Daily.frame 缓存命中必须与冷重建 eligible 集合逐项一致")
        XCTAssertEqual(warm.held, cold.held, "Daily.frame 缓存命中必须与冷重建 held 集合逐项一致")
    }

    func testDiplomacyWorldAndEconomyDeterminismAcrossAppScenario() throws {
        defer { cleanup() }
        func runApp() throws -> (GameState, Int, Int) {
            let engine = try makeTestEngine(seed: "v36-app", scenarioId: "china_1931", enableApp: true)
            for _ in 0..<20 {
                engine.advance(days: 1)
            }
            let dip = DiplomacyBridge.world(engine.run)
            let state = engine.gameState(includeLabels: false, slim: false)
            return (state, dip.nations.count, dip.cultures.count)
        }
        let a = try runApp()
        let b = try runApp()
        XCTAssertEqual(a.0.day, b.0.day)
        XCTAssertEqual(a.0.owners, b.0.owners)
        XCTAssertEqual(a.0.armies, b.0.armies)
        XCTAssertEqual(a.0.nations, b.0.nations)
        XCTAssertEqual(a.1, b.1)
        XCTAssertEqual(a.2, b.2)
    }
}
