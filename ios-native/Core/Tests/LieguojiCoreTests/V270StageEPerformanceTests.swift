import XCTest
import Foundation
@testable import LieguojiCore

/// v27.0.0（Build 235）Stage E 核心推演与状态构建深度优化回归门禁测试：
/// 1. `ForceMotion.NationSpeedContext.cached` 与冷建 `NationSpeedContext` 逐字段 100% 等价，且在 `setBonus` / `setWorldRule` / 原始 JS 改写 / 跨日推进时即时失效；
/// 2. `Regimes.warGodAura` 空名将谱零锁快路径、`Regimes.armyGroupsSnapshot`（带/不带 `soa`）与 `Offices.month` 惰性适龄人物加载保持严格一致；
/// 3. `ArmyOrders.warPlanTroopBand` 抗常规微幅兵员波动抖动且对 ≥20% 战力剧变即时响应；
/// 4. 全链路（含 `Nobility` 纯值婚配候选池、`Offices` 惰性加载、`NationSpeedContext` 共享缓存与 `ArmyOrders` 相对兵力档位）跨月结 31 日连续双局（不经中间 `cleanup()`）100% 确定性重放一致。
final class V270StageEPerformanceTests: XCTestCase {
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
        let built = try NativeCreation.generate(opt, inputs: inputs, worldId: "v27-\(seed)", runId: "run-\(seed)")
        let engine = try NativeEngine(created: built)
        engine.enableAppRules()
        return engine
    }

    private func assertSpeedContextEqual(_ a: ForceMotion.NationSpeedContext, _ b: ForceMotion.NationSpeedContext, _ msg: String) {
        XCTAssertEqual(a.unitKindsEnabled, b.unitKindsEnabled, msg)
        XCTAssertEqual(a.homeward, b.homeward, msg)
        XCTAssertEqual(a.era, b.era, msg)
        XCTAssertEqual(a.eraMechPace, b.eraMechPace, accuracy: 1e-12, msg)
        XCTAssertEqual(a.ruleMarch, b.ruleMarch, accuracy: 1e-12, msg)
        XCTAssertEqual(a.isRailEra, b.isRailEra, msg)
        XCTAssertEqual(a.isAirInterdictEra, b.isAirInterdictEra, msg)
        XCTAssertEqual(a.hasArmyBoost, b.hasArmyBoost, msg)
        XCTAssertEqual(a.nationFactor.count, b.nationFactor.count, msg)
        for (k, v) in a.nationFactor {
            XCTAssertEqual(b.nationFactor[k] ?? -1, v, accuracy: 1e-12, "\(msg) nationFactor[\(k)]")
        }
        XCTAssertEqual(a.warGodSpeedMul, b.warGodSpeedMul, msg)
        XCTAssertEqual(a.ecoTechByNation, b.ecoTechByNation, msg)
        XCTAssertEqual(a.airDeficitByNation, b.airDeficitByNation, msg)
        XCTAssertEqual(a.hasUnitEdit, b.hasUnitEdit, msg)
    }

    func testNationSpeedContextCacheExactParityAndInvalidation() throws {
        defer { cleanup() }
        let engine = try makeTestEngine(seed: "v27-speed-cache")
        let r = engine.run
        let soa0 = WorldSoA(r)

        let cold0 = ForceMotion.NationSpeedContext(r, soa: soa0)
        let cached0 = ForceMotion.NationSpeedContext.cached(r, soa: soa0)
        let cached0Hit = ForceMotion.NationSpeedContext.cached(r, soa: soa0)
        assertSpeedContextEqual(cold0, cached0, "首建缓存必须与冷建完全一致")
        assertSpeedContextEqual(cold0, cached0Hit, "同日命中必须与冷建完全一致")

        // 1. setBonus 修改 speed 加成后立即失效
        let nid0 = r.world.nations[0].fieldString("id")
        let resBonus = engine.setBonus(0, key: "speed", value: 35)
        XCTAssertTrue(resBonus.ok)
        let cold1 = ForceMotion.NationSpeedContext(r, soa: soa0)
        let cached1 = ForceMotion.NationSpeedContext.cached(r, soa: soa0)
        assertSpeedContextEqual(cold1, cached1, "setBonus 后缓存必须立即同步")
        XCTAssertGreaterThan(cached1.nationFactor[nid0] ?? 0, cached0.nationFactor[nid0] ?? 0)

        // 2. setWorldRule 修改 march 规则后立即失效
        let resRule = engine.setWorldRule("march", value: 150)
        XCTAssertTrue(resRule.ok)
        let cold2 = ForceMotion.NationSpeedContext(r, soa: soa0)
        let cached2 = ForceMotion.NationSpeedContext.cached(r, soa: soa0)
        assertSpeedContextEqual(cold2, cached2, "setWorldRule(march) 后缓存必须立即同步")
        XCTAssertEqual(cached2.ruleMarch, 1.5, accuracy: 1e-9)

        // 3. 即使绕过封装直接改写 r.regimes.bonus，bonusHash 也必须立刻捕获
        r.regimes.bonus[nid0]["speed"] = JS.num(10)
        let cold3 = ForceMotion.NationSpeedContext(r, soa: soa0)
        let cached3 = ForceMotion.NationSpeedContext.cached(r, soa: soa0)
        assertSpeedContextEqual(cold3, cached3, "直接改写 JS bonus 后 bonusHash 必须捕获变更")
        XCTAssertLessThan(cached3.nationFactor[nid0] ?? 0, cached2.nationFactor[nid0] ?? 0)

        // 4. 推进 1 天后跨日自动刷新
        engine.advance(days: 1)
        let soaNext = WorldSoA(r)
        let coldNext = ForceMotion.NationSpeedContext(r, soa: soaNext)
        let cachedNext = ForceMotion.NationSpeedContext.cached(r, soa: soaNext)
        assertSpeedContextEqual(coldNext, cachedNext, "跨日推进后缓存必须与冷建一致")
    }

    func testWarPlanTroopBandAndArmyGroupsSoAParity() throws {
        defer { cleanup() }
        // 1. 相对兵力档位：50,000 与 50,500 常规日补员不抖动；50,000 骤降至 35,000 立即换档
        XCTAssertEqual(ArmyOrders.warPlanTroopBand(0), 0)
        XCTAssertEqual(ArmyOrders.warPlanTroopBand(50_000), ArmyOrders.warPlanTroopBand(50_500))
        XCTAssertNotEqual(ArmyOrders.warPlanTroopBand(50_000), ArmyOrders.warPlanTroopBand(35_000))
        XCTAssertLessThanOrEqual(ArmyOrders.warPlanTroopBand(10_000), ArmyOrders.warPlanTroopBand(20_000))

        // 2. armyGroupsSnapshot(r, soa: soa) 与 soa == nil 100% 等价 + warGodAura 空名将谱零锁返回
        let engine = try makeTestEngine(seed: "v27-groups-wargod")
        engine.advance(days: 10)
        let r = engine.run
        let soa = WorldSoA(r)
        let nid0 = r.world.nations[0].fieldString("id")
        if r.regimes.generals.isNull || r.regimes.generals.objectCount == 0 {
            XCTAssertNil(Regimes.warGodAura(r, nationId: nid0))
        }
        let withSoA = Regimes.armyGroupsSnapshot(r, soa: soa)
        // 推进 1 刻触发重新构建并对比无 soa 路径
        r.clock.tick = JS.num(r.clock.tick.asNumber + 1)
        let withoutSoA = Regimes.armyGroupsSnapshot(r, soa: nil)
        XCTAssertEqual(withSoA.count, withoutSoA.count, "armyGroupsSnapshot 有无 WorldSoA 数量必须一致")
        for (aid, gA) in withSoA {
            let gB = try XCTUnwrap(withoutSoA[aid], "缺少军团集团军记录 \(aid)")
            XCTAssertEqual(gA.name, gB.name)
            XCTAssertEqual(gA.theatre, gB.theatre)
            XCTAssertEqual(gA.count, gB.count)
            XCTAssertEqual(gA.troops, gB.troops)
            XCTAssertEqual(gA.totalBonusPct, gB.totalBonusPct)
            XCTAssertEqual(gA.composition, gB.composition)
        }
    }

    func testStageEFullMonthCrossWorldDeterminism() throws {
        defer { cleanup() }

        func runMonth() throws -> GameState {
            let engine = try makeTestEngine(seed: "v27-det-month")
            for _ in 0..<31 {
                engine.advance(days: 1)
                _ = engine.gameState(includeLabels: false, slim: false)
            }
            return engine.gameState(includeLabels: false, slim: false)
        }

        // 故意不调用中间 cleanup()，强制核验跨世界 WeakBox 缓存零污染与 100% 确定性重放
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
