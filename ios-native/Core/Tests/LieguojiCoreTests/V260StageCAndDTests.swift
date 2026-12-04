import XCTest
import Foundation
@testable import LieguojiCore

/// v26.0.0（Build 234）Stage C + Stage D 性能深化与 UI 零卡顿回归门禁测试：
/// 1. `BattleArrows.update(_:day:soa:)` 复用 `WorldSoA` 路径与无 `soa` 路径 100% 逐字段等价；
/// 2. 财政月结与每日经济批量加速（`Offices.governorIncomeMap` / `WorldDepth.provinceTaxMultiplier` / `CultureDoctrines.provinceTaxFactor` / `Trade.of` / `HistoricalDepthV176.landmark` / `WorldSoA.provControllerHash`）与单省基线逐位等价；
/// 3. Stage C 全链路（惰性 `RunWindow.motion`、`ContactMotion.advance` 空步早退、`ArmyOrders` CSR 邻接表与 `WorldSoA` 通行表、融合 `NativeView` 与 `NationInfo.court` 单遍扫省）跨月结 31 日双局确定性重放 100% 一致。
final class V260StageCAndDTests: XCTestCase {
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
        let built = try NativeCreation.generate(opt, inputs: inputs, worldId: "v26-\(seed)", runId: "run-\(seed)")
        let engine = try NativeEngine(created: built)
        engine.enableAppRules()
        return engine
    }

    func testBattleArrowsSoAExactParity() throws {
        defer { cleanup() }
        let engine = try makeTestEngine(seed: "v26-arrows")
        let arrowsNoSoA = BattleArrows()
        let arrowsWithSoA = BattleArrows()
        for _ in 0..<15 {
            engine.advance(days: 1)
            let day = engine.run.world.day.asInt
            let soa = WorldSoA(engine.run)
            arrowsNoSoA.update(engine.run, day: day, soa: nil)
            arrowsWithSoA.update(engine.run, day: day, soa: soa)
            let a = arrowsNoSoA.all
            let b = arrowsWithSoA.all
            XCTAssertEqual(a.count, b.count, "Day \(day): BattleArrows count mismatch")
            for i in 0..<min(a.count, b.count) {
                XCTAssertEqual(a[i].source, b[i].source)
                XCTAssertEqual(a[i].target, b[i].target)
                XCTAssertEqual(a[i].attacker, b[i].attacker)
                XCTAssertEqual(a[i].defender, b[i].defender)
                XCTAssertEqual(a[i].born, b[i].born)
                XCTAssertEqual(a[i].start, b[i].start)
                XCTAssertEqual(a[i].control, b[i].control)
                XCTAssertEqual(a[i].end, b[i].end)
            }
        }
    }

    func testFiscalBatchHelpersBitExactParity() throws {
        defer { cleanup() }
        let engine = try makeTestEngine(seed: "v26-fiscal")
        engine.advance(days: 30)
        let r = engine.run
        let soa = WorldSoA(r)

        // 1. WorldSoA.provControllerHash 与手算 FNV-1a 逐位一致
        var manualHash: UInt64 = 1469598103934665603
        for p in r.world.provinces.asArray {
            for u in p.fieldString("controller").utf8 {
                manualHash = (manualHash ^ UInt64(u)) &* 1099511628211
            }
            manualHash = (manualHash ^ 0x2c) &* 1099511628211
        }
        XCTAssertEqual(soa.provControllerHash, manualHash, "WorldSoA.provControllerHash 必须与 Daily.frame 哈希逐位一致")

        // 2. 批量 cityByProv / govMap / provinceTaxMultiplier / provinceTaxFactor 与单省基线逐位等价
        var cityByProv = [String: [JS]]()
        for c in r.world.cities.asArray {
            if let pid = c.provinceId.optionalString {
                cityByProv[pid, default: []].append(c)
            }
        }
        let provs = r.world.provinces.asArray
        for nation in r.world.nations.asArray {
            let nid = nation.fieldString("id")
            let govMap = Offices.governorIncomeMap(r, nation: nid)
            let stateCulture = r.civilization.nations[nid].cultureId.optionalString ?? ""
            let gsMult = HistoricalDepthV176.grandStrategy(r, nationId: nid).taxMultiplier
            for (idx, p) in provs.enumerated() where p.fieldString("controller") == nid {
                let pid = p.fieldString("id")
                let expectedGov = Offices.localIncome(r, pid)
                let fastGov = govMap[idx + 1] ?? 1.0
                XCTAssertEqual(fastGov, expectedGov, accuracy: 1e-12, "governorIncomeMap 必须与 localIncome 逐位等价 (\(pid))")

                let expectedTax = WorldDepth.provinceTaxMultiplier(r, provinceId: pid)
                let fastTax = WorldDepth.provinceTaxMultiplier(r, provinceId: pid, province: p, grandStrategyMult: gsMult)
                XCTAssertEqual(fastTax, expectedTax, accuracy: 1e-12, "provinceTaxMultiplier 批量路径必须与基线一致 (\(pid))")

                let expectedCult = CultureDoctrines.provinceTaxFactor(r, nationId: nid, provinceId: pid)
                let fastCult = CultureDoctrines.provinceTaxFactor(r, nationId: nid, provinceId: pid, cityByProv: cityByProv, stateCultureOverride: stateCulture)
                XCTAssertEqual(fastCult, expectedCult, accuracy: 1e-12, "provinceTaxFactor 批量路径必须与基线一致 (\(pid))")
            }
        }

        // 3. Trade.of 静态默认缓存与自定义特产覆盖一致
        if let firstProv = provs.first {
            let pid = firstProv.fieldString("id")
            let baseGood = Trade.of(r, pid)
            XCTAssertEqual(Trade.of(r, pid), baseGood)
            if r.regimes.specialty.isNull { r.regimes.specialty = .object() }
            let overrideGood = (baseGood + 1) % Trade.goods.count
            r.regimes.specialty[pid] = JS.int(overrideGood)
            XCTAssertEqual(Trade.of(r, pid), overrideGood, "自定义特产覆盖必须即时生效而不被默认缓存遮蔽")
        }
    }

    func testStageCFullMonthDeterminismAndNationInfoCourt() throws {
        defer { cleanup() }

        func runMonth() throws -> (GameState, Data) {
            let engine = try makeTestEngine(seed: "v26-det-month")
            for _ in 0..<31 {
                engine.advance(days: 1)
                _ = engine.gameState(includeLabels: false, slim: false)
            }
            let st = engine.gameState(includeLabels: false, slim: false)
            let infoData = try XCTUnwrap(engine.nationInfo(0), "nationInfo(0) 必须返回有效 JSON")
            return (st, infoData)
        }

        let (stA, infoA) = try runMonth()
        let (stB, infoB) = try runMonth()

        XCTAssertEqual(stA.day, 31)
        XCTAssertEqual(stA.day, stB.day)
        XCTAssertEqual(stA.owners, stB.owners)
        XCTAssertEqual(stA.nations, stB.nations)
        XCTAssertEqual(stA.armies, stB.armies)
        XCTAssertEqual(stA.wars, stB.wars)
        XCTAssertEqual(stA.forts, stB.forts)
        XCTAssertEqual(stA.ports, stB.ports)
        XCTAssertEqual(stA.arrows, stB.arrows)
        XCTAssertGreaterThan(infoA.count, 100)
        XCTAssertEqual(infoA, infoB, "双局同种子 31 日后的 nationInfo(0) 必须逐字节一致")
    }
}
