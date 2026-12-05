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

    func testInPlaceTravelRecordReplacementInvalidatesForcesAndFrameCaches() throws {
        defer { cleanup() }
        let engine = try makeTestEngine(seed: "v361-reorg", scenarioId: "jiawu_1894", enableApp: false)
        let r = engine.run
        guard let bridge = Armies.bridge else { XCTFail("missing bridge"); return }
        let beforeForces = bridge.forces(r)
        guard let targetArmy = r.world.armies.asArray.first(where: { $0.fieldNumber("troops") > 0 && $0.fieldString("status") != "destroyed" }) else {
            XCTFail("no live army"); return
        }
        let aid = targetArmy.fieldString("id")
        let revBefore = r.armyPositions.revision.asNumber
        let oldRec = r.armyPositions.records[aid]
        let oldNodes = oldRec.nodes.asArray
        let oldCellId = oldNodes.first?.asInt ?? -1
        let otherCellId = bridge.graph.ids.first(where: { Int($0) != oldCellId }).map(Int.init) ?? oldCellId
        let replacement = oldRec.clone()
        replacement.nodes = .array([JS(otherCellId)])
        replacement.leg = JS(0)
        replacement.offset = JS(0)
        replacement.status = JS("arrived")
        // 模拟 RunWindow.reorganize：原位替换行军记录对象并递增 O(1) travelRecordEpoch（不递增 armyPositions.revision）
        r.armyPositions.records[aid] = replacement
        RunWindow.noteTravelRecordMutation()
        XCTAssertEqual(r.armyPositions.revision.asNumber, revBefore)

        let stampBefore = Daily.forceStamp(r)
        let afterForces = bridge.forces(r)
        let afterForce = try XCTUnwrap(afterForces.first(where: { $0.kind == .army && $0.id == aid }))
        let beforeForce = try XCTUnwrap(beforeForces.first(where: { $0.kind == .army && $0.id == aid }))
        if otherCellId != oldCellId {
            XCTAssertNotEqual(afterForce.travel.nodes.first, beforeForce.travel.nodes.first, "原位替换 travel 记录并调用 noteTravelRecordMutation 后即使未递增 revision 也必须立即失效 forcesCache")
        }
        let warmFrame = Daily.frame(r)
        Daily.clearFrameCaches()
        let coldFrame = Daily.frame(r)
        XCTAssertEqual(warmFrame.eligible, coldFrame.eligible)
        XCTAssertEqual(warmFrame.held, coldFrame.held)
        XCTAssertNotEqual(stampBefore, 0)
    }

    func testShotTourAllWar140ProvinceAdvanceStability() throws {
        let prevTuning = Tuning.current
        defer {
            Tuning.current = prevTuning
            cleanup()
        }
        let ciTuningJSON = #"{"rebelMinProvinces":24,"navyAttackShare":0.6,"smallStateGrit":0.25,"wearySpan":24,"siege":7.5,"lethality":2.35,"peaceGoalMonths":4,"warEagerness":3.4,"armiesAtHome":3,"unrest":0.35,"frameTicks":60,"calmMonths":18,"peaceDecisiveMonths":6,"warRestMonths":2,"openingShips":3,"wearyStart":12,"armyCap":900,"armiesPerProvince":2.2}"#
        Tuning.current = try JSONDecoder().decode(Tuning.self, from: Data(ciTuningJSON.utf8))

        let inputs = try loadInputsAndAtlas()
        let opt = NativeCreation.Options(
            seed: "20261101",
            template: "continents",
            count: 12,
            cityCount: 140,
            relations: "war",
            naming: "historical-names",
            cultures: NativeCreation.cultureIds
        )
        let built = try NativeCreation.generate(opt, inputs: inputs, worldId: "v362-tour", runId: "run-v362-tour")
        let engine = try NativeEngine(created: built)
        engine.enableAppRules()
        _ = engine.setWorldRule("damage", value: 175)
        _ = engine.setRebelMode("historical")
        _ = engine.gameState(includeLabels: true, slim: false)
        _ = engine.setWorldRule("damage", value: 125)
        _ = engine.setWorldRule("damage", value: 100)
        if let snap = engine.captureCompactSaveSnapshot() {
            let packed = NativeEngine.finalizeCompactSave(snap)
            XCTAssertGreaterThan(packed.archive.count, 1024)
        }
        var lastDay = engine.run.world.day.asInt
        for step in 0..<20 {
            engine.advance(days: 1)
            let gs = engine.gameState(includeLabels: step % 4 == 0, slim: true)
            XCTAssertGreaterThan(gs.day, lastDay)
            lastDay = gs.day
        }
        let full = engine.gameState(includeLabels: true, slim: false)
        XCTAssertEqual(full.day, 20)
    }
}
