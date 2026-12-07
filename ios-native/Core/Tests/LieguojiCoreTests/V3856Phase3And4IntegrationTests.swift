import XCTest
import Foundation
@testable import LieguojiCore

/// v38.5.6（Build 263）Phase 3/4 核心主循环真实接线与确定性验收测试：
/// 1. 战略海区制海权 (`SeaZoneControl.dailyBridgeTick`) 实装产出 `r.regimes.seaZones`，受损舰队（船体 < 42%）自动切换返坞维修；
/// 2. 三层战区指挥部 (`TheaterCommandAI.dailyBridgeTick`) 实装识别马奇诺超级要塞线并产出 `r.regimes.theaterPlans`；
/// 3. 大商贸九大战略物资与实体商队 (`TradeGoodsCatalog.dailyBridgeTick`) 实装写入 `strategicSupply` 与 `caravans` 并联动机动/战斗修正；
/// 4. 家族与军政派系实权监控 (`DynastyLineageEngine.monthlyBridgeTick`) 写入 `factionPower`；
/// 5. 国家史册六维走势与政权谱系树 (`HistoricalChronicleAtlas.dailyBridgeTick`) 写入 `chronicleSeries` 与 `genealogy`；
/// 6. 全部五大系统同种子双次推演 100% 确定性一致。
final class V3856Phase3And4IntegrationTests: XCTestCase {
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

    private func launchScenario(_ id: String, seed: String) throws -> NativeEngine {
        guard let sc = HistoricalScenarios.scenario(id: id) else {
            throw NSError(domain: "V3856Phase3And4IntegrationTests", code: 1, userInfo: [NSLocalizedDescriptionKey: "Missing scenario \(id)"])
        }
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
        let built = try NativeCreation.generate(opt, inputs: inputs, worldId: "v3856-\(id)", runId: "run-v3856-\(id)")
        let engine = try NativeEngine(world: Data(built.json.utf8))
        engine.enableAppRules()
        return engine
    }

    func testPhase3And4BridgesPopulateLiveStateInWW2Europe() throws {
        defer { cleanup() }
        let engine = try launchScenario("ww2_europe_1939", seed: "v3856-ww2-bridges")
        engine.advance(days: 6)
        let r = engine.run

        // 1. 战略海区制海权
        XCTAssertFalse(r.regimes.seaZones.isNull, "推演后必须生成战略海区制海权汇总")
        XCTAssertGreaterThanOrEqual(r.regimes.seaZones.objectCount, 1, "1939 二战欧陆至少存在 1 个活跃战略海区")

        // 验证受损舰队自动切返坞维修状态机
        if let firstFleet = r.navy.fleets.asArray.first(where: { $0.status.asString != "lost" && $0.ships.asInt > 0 }) {
            let fid = firstFleet.id.asString
            let maxHull = Double(firstFleet.ships.asInt) * 100.0
            r.maritime.hulls[fid] = JS(maxHull * 0.25)
            engine.advance(days: 2)
            XCTAssertEqual(r.regimes.fleetMeta[fid].mission.optionalString, "refit", "船体跌破 42% 的非锁定舰队必须自动切为返坞维修")
        }

        // 2. 三层战区指挥部（识别德法马奇诺超级要塞）
        XCTAssertFalse(r.regimes.theaterPlans.isNull, "交战期间必须实时生成三层战区方案")
        let gerId = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "germany"))
        let gerPlan = r.regimes.theaterPlans[gerId]
        XCTAssertFalse(gerPlan.isNull, "德国应拥有活跃战区方案")
        XCTAssertGreaterThan(gerPlan.superFortTargets.length, 0, "德国战区方案应识别到法德边界 Lv.6+ 马奇诺超级要塞")

        // 3. 大商贸九大战略物资与实体商队
        XCTAssertFalse(r.regimes.strategicSupply.isNull, "推演后必须结算各国九大战略物资供需修正")
        XCTAssertGreaterThanOrEqual(r.regimes.strategicSupply.objectCount, 4)
        let mob = TradeGoodsCatalog.mobilityMultiplier(r, nationId: gerId)
        XCTAssertGreaterThanOrEqual(mob, 0.85)
        XCTAssertLessThanOrEqual(mob, 1.10)
        XCTAssertFalse(r.regimes.caravans.isNull, "实体商队列表必须初始化并推进")

        // 4. 家族与军政派系实权监控
        XCTAssertFalse(r.regimes.factionPower.isNull, "推演后必须生成家族与派系实权监控表")
        XCTAssertGreaterThanOrEqual(r.regimes.factionPower.objectCount, 4)

        // 5. 国家史册六维走势与世界政权谱系树
        XCTAssertFalse(r.regimes.genealogy.isNull, "世界政权谱系树必须记录开国政权")
        XCTAssertGreaterThanOrEqual(r.regimes.genealogy.objectCount, 4)
        XCTAssertFalse(r.regimes.chronicleSeries.isNull, "国家史册六维走势必须在开局记录首期快照")
        XCTAssertGreaterThanOrEqual(r.regimes.chronicleSeries[gerId].length, 1)
    }

    func testPhase3And4BridgesAre100PercentDeterministic() throws {
        defer { cleanup() }
        let e1 = try launchScenario("china_1931", seed: "v3856-det-check")
        e1.advance(days: 10)
        let snap1 = (
            seaZones: e1.run.regimes.seaZones.jsonData(),
            supply: e1.run.regimes.strategicSupply.jsonData(),
            caravans: e1.run.regimes.caravans.jsonData(),
            faction: e1.run.regimes.factionPower.jsonData(),
            genealogy: e1.run.regimes.genealogy.jsonData(),
            series: e1.run.regimes.chronicleSeries.jsonData()
        )
        cleanup()

        let e2 = try launchScenario("china_1931", seed: "v3856-det-check")
        e2.advance(days: 10)
        let snap2 = (
            seaZones: e2.run.regimes.seaZones.jsonData(),
            supply: e2.run.regimes.strategicSupply.jsonData(),
            caravans: e2.run.regimes.caravans.jsonData(),
            faction: e2.run.regimes.factionPower.jsonData(),
            genealogy: e2.run.regimes.genealogy.jsonData(),
            series: e2.run.regimes.chronicleSeries.jsonData()
        )

        XCTAssertEqual(snap1.seaZones, snap2.seaZones, "海区制海权必须 100% 确定性一致")
        XCTAssertEqual(snap1.supply, snap2.supply, "九大战略物资修正必须 100% 确定性一致")
        XCTAssertEqual(snap1.caravans, snap2.caravans, "实体商队状态必须 100% 确定性一致")
        XCTAssertEqual(snap1.faction, snap2.faction, "家族与派系实权必须 100% 确定性一致")
        XCTAssertEqual(snap1.genealogy, snap2.genealogy, "政权谱系树必须 100% 确定性一致")
        XCTAssertEqual(snap1.series, snap2.series, "六维国力走势必须 100% 确定性一致")
    }
}
