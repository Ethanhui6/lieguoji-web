import XCTest
import Foundation
@testable import LieguojiCore

/// v38.5.5（Build 262）立体空军实装接线与行军箭视觉回归验收测试：
/// 1. 近现代剧本 (`china_1931` / `ww2_europe_1939`) 推演后自动布设空间分散的实体战略机场、雷达与航程半径，交战期实时产出活跃出击机群航线；
/// 2. 古代剧本 (`sanguo_208`) 严格门控零空军数据、零开销；
/// 3. 同种子双次推演空军机场与出击航线 100% 确定性一致。
final class V3855ArrowAndAirForceTests: XCTestCase {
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
            throw NSError(domain: "V3855ArrowAndAirForceTests", code: 1, userInfo: [NSLocalizedDescriptionKey: "Missing scenario \(id)"])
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
        let built = try NativeCreation.generate(opt, inputs: inputs, worldId: "v3855-\(id)", runId: "run-v3855-\(id)")
        let engine = try NativeEngine(world: Data(built.json.utf8))
        engine.enableAppRules()
        return engine
    }

    func testModernScenarioPopulatesAirbasesAndActiveSortiesInWar() throws {
        defer { cleanup() }
        let engine = try launchScenario("ww2_europe_1939", seed: "v3855-ww2-air")
        engine.advance(days: 6)
        let st = engine.gameState(includeLabels: false)

        let bases = st.airbases ?? []
        XCTAssertGreaterThanOrEqual(bases.count, 4, "1939 二战欧陆开局推演后应自动布设多国战略机场")
        for b in bases {
            XCTAssertGreaterThanOrEqual(b.level, 1)
            XCTAssertGreaterThan(b.range, 20.0, "机场航程半径必须为正值世界坐标")
            XCTAssertGreaterThan(b.aircraft, 0)
        }

        let sorties = st.airSorties ?? []
        XCTAssertFalse(sorties.isEmpty, "1939 欧陆开战期间应实时生成活跃空军出击航线")
        let baseByProv = Dictionary(uniqueKeysWithValues: bases.map { ($0.province, $0) })
        let provArr = engine.run.world.provinces.asArray
        let scVal = max(0.001, engine.run.scale.asNumber)
        for s in sorties {
            XCTAssertNotEqual(s.from, s.to)
            XCTAssertGreaterThan(s.intensity, 0.2)
            let b = try XCTUnwrap(baseByProv[s.from], "每条空军出击航线必须起飞自真实存在的己方机场")
            XCTAssertEqual(b.nation, s.nation, "严禁从已被敌国占领的机场发出旧归属航线")
            let p0 = provArr[s.from].center, p1 = provArr[s.to].center
            let distW = hypot(p1.x.asNumber - p0.x.asNumber, p1.y.asNumber - p0.y.asNumber) / scVal
            XCTAssertLessThanOrEqual(distW, b.range * 1.02, "出击目标必须严格落在机场航程圈内")
        }
    }

    func testAncientScenarioHasZeroAirbasesAndZeroSorties() throws {
        defer { cleanup() }
        let engine = try launchScenario("sanguo_208", seed: "v3855-ancient-no-air")
        engine.advance(days: 10)
        let st = engine.gameState(includeLabels: false)

        XCTAssertTrue((st.airbases ?? []).isEmpty, "古代三国剧本绝不应生成空军机场")
        XCTAssertTrue((st.airSorties ?? []).isEmpty, "古代三国剧本绝不应生成空军出击")
    }

    func testAirForceBridgeIsDeterministicAcrossIdenticalSeeds() throws {
        defer { cleanup() }
        let e1 = try launchScenario("china_1931", seed: "v3855-det-air")
        e1.advance(days: 12)
        let s1 = e1.gameState(includeLabels: false)
        cleanup()

        let e2 = try launchScenario("china_1931", seed: "v3855-det-air")
        e2.advance(days: 12)
        let s2 = e2.gameState(includeLabels: false)

        XCTAssertEqual(s1.airbases ?? [], s2.airbases ?? [], "同种子两次推演的机场布设与制空权快照必须 100% 一致")
        XCTAssertEqual(s1.airSorties ?? [], s2.airSorties ?? [], "同种子两次推演的空军出击航线必须 100% 一致")
    }
}
