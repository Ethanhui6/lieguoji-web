import XCTest
import Foundation
@testable import LieguojiCore

/// v30.0.0（Build 239）Stage H 性能深化回归门禁测试：
/// 1. `NativeView` 按国真实内容指纹 `nationViewSig` 跨越 3 日/5 日缓存周期零误失命中，且冷热全字段 100% 逐一相等；
/// 2. `WorldExtras` `ArmyLedger.campaigns` 惰性 O(C+N) `isCapitalProv` 取代每步 O(N×C) 全城扫描，空战事零开销返回且都城会战播报 100% 保留；
/// 3. `RunWindow.motion` 紧凑 `activeMovers` 索引写回 + 条件 `Armies.space`、`Nobility` 纯值前置算分 Top-10 剪枝 + 史实按国分桶、`Daily.frame/economy` 与 `ArmyOrders` 优化在 31 日双局（不经中间 `cleanup()`）保持 100% 确定性重放一致。
final class V300StageHPerformanceTests: XCTestCase {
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
        let built = try NativeCreation.generate(opt, inputs: inputs, worldId: "v30-\(seed)", runId: "run-\(seed)")
        let engine = try NativeEngine(created: built)
        engine.enableAppRules()
        return engine
    }

    func testNationViewSigCrossCycleParityAndCachePreservation() throws {
        defer { cleanup() }
        let engine = try makeTestEngine(seed: "v30-view-sig")

        // 跨越第 3 日（dispKey 翻页）与第 5 日（techCacheKey 翻页），校验热缓存与清空重建 100% 逐字段相等
        for day in 1...6 {
            engine.advance(days: 1)
            let warm = engine.gameState(includeLabels: false, slim: false)
            if day == 3 || day == 5 || day == 6 {
                let warmSlim = engine.gameState(includeLabels: false, slim: true)
                engine.armyViewCache.removeAll()
                let coldSlim = engine.gameState(includeLabels: false, slim: true)
                XCTAssertEqual(warmSlim.armies, coldSlim.armies, "第 \(day) 日 slim 视图冷热缓存必须完全一致")

                // 恢复 full 热态并对比冷态
                _ = engine.gameState(includeLabels: false, slim: false)
                let warmFull = engine.gameState(includeLabels: false, slim: false)
                engine.armyViewCache.removeAll()
                let coldFull = engine.gameState(includeLabels: false, slim: false)
                XCTAssertEqual(warmFull.armies, coldFull.armies, "第 \(day) 日 full 视图冷热缓存必须完全一致")
                XCTAssertEqual(warm.armies, coldFull.armies, "第 \(day) 日跨周期首帧热态必须与冷重建完全一致")
            }
        }
    }

    func testArmyLedgerCampaignsLazyCapitalDetection() throws {
        defer { cleanup() }
        let engine = try makeTestEngine(seed: "v30-campaigns")
        let r = engine.run
        let wasLedger = ArmyLedger.on
        ArmyLedger.on = true
        defer { ArmyLedger.on = wasLedger }

        // 无交锋时安全空返
        ArmyLedger.campaigns(r, [])

        // 在第一国首都制造一场 14,000 人规模的都城保卫战（12,000 <= peak < 24,000，必须触发惰性 isCapitalProv 判定并播报！）
        let nations = r.world.nations.asArray
        XCTAssertGreaterThanOrEqual(nations.count, 2)
        let n0 = nations[0].fieldString("id")
        let n1 = nations[1].fieldString("id")
        let capCityId = try XCTUnwrap(nations[0].capitalId.optionalString)
        let capCity = try XCTUnwrap(r.world.cities.asArray.first(where: { $0.fieldString("id") == capCityId }))
        let capProvId = capCity.fieldString("provinceId")
        let capProv = try XCTUnwrap(r.world.provinces.asArray.first(where: { $0.fieldString("id") == capProvId }))

        func fakeFightingArmy(_ id: String, nation: String, troops: Int) -> Armies.Located {
            let a = JS.object()
            a.id = JS.str(id)
            a.nationId = JS.str(nation)
            a.troops = JS.int(troops)
            a.status = JS.str("fighting")
            return Armies.Located(army: a, travel: JS.object(), province: capProv, cell: 0)
        }

        let beforeCount = r.chronicle.entries.length
        ArmyLedger.campaigns(r, [
            fakeFightingArmy("v30-cap-1", nation: n0, troops: 7000),
            fakeFightingArmy("v30-cap-2", nation: n1, troops: 7000)
        ])
        XCTAssertEqual(r.chronicle.entries.length, beforeCount + 1, "都城保卫战（1.4万人）必须经由惰性 isCapitalProv 正常播报")
    }

    func testStageHFullMonthCrossWorldDeterminism() throws {
        defer { cleanup() }

        func runMonth() throws -> GameState {
            let engine = try makeTestEngine(seed: "v30-det-month")
            for _ in 0..<31 {
                engine.advance(days: 1)
                _ = engine.gameState(includeLabels: false, slim: false)
            }
            return engine.gameState(includeLabels: false, slim: false)
        }

        // 不调用中间 cleanup()，强制核验跨世界缓存零污染与 31 日全链路确定性重放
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
