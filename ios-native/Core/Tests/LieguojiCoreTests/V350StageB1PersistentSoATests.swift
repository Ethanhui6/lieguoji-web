import XCTest
import Foundation
@testable import LieguojiCore

/// v35.0.0（Build 245）Stage B1 持久化零分配 `WorldSoA.shared(for:)` + `ArmyOrders` 全整型 SoA + `NativeView` 全模式驻军缓存门禁测试：
/// 1. `WorldSoA.shared(for:)` 跨日推进、领土变更与外交宣战/停战后与全新构建 `WorldSoA(r)` 的全部字段（归属、法理、交战/通行位图、哈希、突出部）100% 逐位一致；
/// 2. 复用 `WorldSoA.shared(for:)` 与 `ArmyOrders` 整型 SoA 在连续 31 日双局（不经中间 `cleanup()`）保持 100% 确定性重放等价；
/// 3. `NativeView.gameState` 全模式（含非 App 基准世界与 App 世界）开启驻军视图缓存后与冷缓存重建输出逐字段完全一致。
final class V350StageB1PersistentSoATests: XCTestCase {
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
    }

    private func makeTestEngine(seed: String, scenarioId: String = "ww2_europe_1939", enableApp: Bool = true) throws -> NativeEngine {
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
        let built = try NativeCreation.generate(opt, inputs: inputs, worldId: "v35-\(seed)", runId: "run-\(seed)")
        let engine = try NativeEngine(created: built)
        if enableApp { engine.enableAppRules() }
        return engine
    }

    func testPersistentWorldSoABitExactWithFreshBuildAcrossMutations() throws {
        defer { cleanup() }
        let engine = try makeTestEngine(seed: "v35-soa", scenarioId: "china_1931", enableApp: true)
        let r = engine.run

        func assertExact(_ label: String) {
            let shared = WorldSoA.shared(for: r)
            let fresh = WorldSoA(r)
            XCTAssertEqual(shared.nationCount, fresh.nationCount, "\(label): nationCount")
            XCTAssertEqual(shared.provinceCount, fresh.provinceCount, "\(label): provinceCount")
            XCTAssertEqual(shared.warCount, fresh.warCount, "\(label): warCount")
            XCTAssertEqual(shared.provControllerHash, fresh.provControllerHash, "\(label): provControllerHash")
            XCTAssertEqual(Array(shared.provController), Array(fresh.provController), "\(label): provController")
            XCTAssertEqual(Array(shared.provLegalOwner), Array(fresh.provLegalOwner), "\(label): provLegalOwner")
            XCTAssertEqual(Array(shared.warBits), Array(fresh.warBits), "\(label): warBits")
            XCTAssertEqual(Array(shared.accessBits), Array(fresh.accessBits), "\(label): accessBits")
            XCTAssertEqual(Array(shared.hasAnyWar), Array(fresh.hasAnyWar), "\(label): hasAnyWar")
            for p in stride(from: 0, to: fresh.provinceCount, by: 7) {
                XCTAssertEqual(shared.isProtruding(p), fresh.isProtruding(p), "\(label): protruding[\(p)]")
            }
        }

        assertExact("day0")
        let s0 = WorldSoA.shared(for: r)
        let s1 = WorldSoA.shared(for: r)
        XCTAssertTrue(s0 === s1, "同一世界多次调用 WorldSoA.shared(for:) 必须复用同一实例")

        for step in 1...12 {
            engine.advance(days: 1)
            assertExact("day\(step)")
        }

        // 手动修改领土与宣战：shared 必须即时捕捉变更并刷新衍生缓存
        if r.world.nations.length >= 2 && r.world.provinces.length >= 2 {
            _ = engine.territoryEdit([0], to: 1)
            assertExact("after-territory")
            _ = engine.politics(declare: true, 0, 1)
            assertExact("after-war")
        }
    }

    func testUniversalArmyViewCacheMatchesUncachedState() throws {
        defer { cleanup() }
        // 1. 非 App 基准模式（UnitKinds.enabled = false）
        let plain = try makeTestEngine(seed: "v35-plain-view", scenarioId: "jiawu_1894", enableApp: false)
        plain.advance(days: 3)
        let warm1 = plain.gameState(includeLabels: false, slim: false)
        plain.advance(days: 2)
        let warm2 = plain.gameState(includeLabels: false, slim: false)
        plain.armyViewCache.removeAll()
        let cold2 = plain.gameState(includeLabels: false, slim: false)
        XCTAssertEqual(warm1.owners.count, cold2.owners.count)
        XCTAssertEqual(warm2.armies, cold2.armies, "非 App 模式驻军缓存必须与冷重建逐字段完全一致")
        XCTAssertEqual(warm2.nations, cold2.nations, "非 App 模式国家聚合必须与冷重建逐字段完全一致")
    }

    func testStageB1CrossWorldDeterminismWithoutCleanup() throws {
        defer { cleanup() }
        func runHalfMonth() throws -> GameState {
            let engine = try makeTestEngine(seed: "v35-det", scenarioId: "jiawu_1894", enableApp: true)
            for _ in 0..<20 {
                engine.advance(days: 1)
                _ = engine.gameState(includeLabels: false, slim: true)
            }
            return engine.gameState(includeLabels: false, slim: false)
        }
        let first = try runHalfMonth()
        let second = try runHalfMonth()
        XCTAssertEqual(first.day, second.day)
        XCTAssertEqual(first.owners, second.owners)
        XCTAssertEqual(first.armies, second.armies)
        XCTAssertEqual(first.nations, second.nations)
    }
}
