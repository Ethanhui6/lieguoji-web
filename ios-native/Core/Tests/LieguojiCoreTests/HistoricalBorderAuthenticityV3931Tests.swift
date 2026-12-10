import XCTest
import Foundation
@testable import LieguojiCore

/// v39.3.1 历史地图剧本疆域真实性、锚点归属一致性与非史实内陆假飞地清除回归测试。
final class HistoricalBorderAuthenticityV3931Tests: XCTestCase {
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
        Session.uninstall()
        UnitKinds.enabled = false
        DeclarationEngine.temper = nil
        DeclarationEngine.pact = nil
        DeclarationEngine.stance = nil
        ArmyAutonomy.temper = nil
    }

    private func launchScenario(_ id: String, inputs: CreationMap.Inputs) throws -> (HistoricalScenario, NativeEngine) {
        let sc = try XCTUnwrap(HistoricalScenarios.scenario(id: id), "缺少官方剧本 \(id)")
        var opt = NativeCreation.Options(
            seed: "border-auth-v3931-\(id)",
            template: "continents",
            count: sc.nations.count,
            cityCount: sc.provinceCount,
            relations: "historical",
            naming: "historical-names",
            cultures: []
        )
        opt.historicalScenario = sc
        opt.historicalRoute = "historical"
        let built = try NativeCreation.generate(opt, inputs: inputs, worldId: "w-\(id)", runId: "r-\(id)")
        let engine = try NativeEngine(world: Data(built.json.utf8))
        engine.enableAppRules()
        return (sc, engine)
    }

    private func specIdForNation(_ r: JS, nationId: String) -> String {
        guard !r.regimes.isNull, !r.regimes.historicalSpecIds.isNull else { return nationId }
        return r.regimes.historicalSpecIds[nationId].optionalString ?? nationId
    }

    func testChina1931OwnershipAndReducedLandlockedEnclaves() throws {
        defer { cleanup() }
        let inputs = try loadInputsAndAtlas()
        let (sc, engine) = try launchScenario("china_1931", inputs: inputs)
        let report = ScenarioBalanceAuditor.auditTopologyFromRun(
            scenario: sc,
            run: engine.run,
            width: inputs.document.width,
            height: inputs.document.height
        )
        print("V3931_AUTH china_1931 provs=\(report.provinceCount) hard=\(report.hardAnchorPreserved)/\(report.hardAnchorTotal) cov=\(String(format: "%.1f%%", report.hardAnchorCoverage * 100)) enclaves=\(report.enclaveCount)")

        XCTAssertTrue(report.duplicateNames.isEmpty)
        XCTAssertTrue(report.dirtyNames.isEmpty)
        XCTAssertGreaterThanOrEqual(report.hardAnchorCoverage, 0.90, "1931 剧本硬锚点保留率应 ≥ 90%")
        XCTAssertLessThanOrEqual(report.enclaveCount, 1, "1931 剧本非史实内陆假飞地应显著消除")

        var ownerByProvName = [String: String]()
        for p in engine.run.world.provinces.asArray {
            let ctrl = p.controller.asString
            ownerByProvName[p.name.asString] = specIdForNation(engine.run, nationId: ctrl)
        }
        XCTAssertEqual(ownerByProvName["北平"], "northeast", "1931年9月北平应归属东北政务委员会")
        XCTAssertEqual(ownerByProvName["天津"], "northeast", "1931年9月天津应归属东北政务委员会")
        XCTAssertEqual(ownerByProvName["重庆"], "sichuan", "1931年9月重庆应归属川康地方")
        XCTAssertEqual(ownerByProvName["台北"], "japan", "1931年台北沿海岛屿领土应完好保留")
    }

    func testRome218BCEHippoRegiusGeographyAndHighAnchorCoverage() throws {
        defer { cleanup() }
        let inputs = try loadInputsAndAtlas()
        let (sc, engine) = try launchScenario("rome_218bce", inputs: inputs)
        let carthage = try XCTUnwrap(sc.nations.first { $0.id == "carthage" })
        let numidia = try XCTUnwrap(sc.nations.first { $0.id == "numidia" })
        let hippo = try XCTUnwrap(carthage.anchors.first { $0.provinceName == "希波" })
        XCTAssertGreaterThan(hippo.lon, numidia.capitalLon, "迦太基希波（安纳巴）应位于努米底亚都城锡尔塔之东，不再切裂努米底亚")

        let report = ScenarioBalanceAuditor.auditTopologyFromRun(
            scenario: sc,
            run: engine.run,
            width: inputs.document.width,
            height: inputs.document.height
        )
        print("V3931_AUTH rome_218bce provs=\(report.provinceCount) hard=\(report.hardAnchorPreserved)/\(report.hardAnchorTotal) cov=\(String(format: "%.1f%%", report.hardAnchorCoverage * 100)) enclaves=\(report.enclaveCount)")

        XCTAssertTrue(report.duplicateNames.isEmpty)
        XCTAssertTrue(report.dirtyNames.isEmpty)
        XCTAssertGreaterThanOrEqual(report.hardAnchorCoverage, 0.86, "第二次布匿战争硬锚点保留率应 ≥ 86%")
        XCTAssertEqual(report.enclaveCount, 0, "第二次布匿战争不应出现非史实内陆假飞地")

        var ownerByProvName = [String: String]()
        for p in engine.run.world.provinces.asArray {
            ownerByProvName[p.name.asString] = specIdForNation(engine.run, nationId: p.controller.asString)
        }
        XCTAssertEqual(ownerByProvName["罗马"], "rome", "罗马应归属罗马共和国")
        XCTAssertEqual(ownerByProvName["迦太基"], "carthage", "迦太基应归属迦太基")
        XCTAssertEqual(ownerByProvName["新迦太基"], "carthage", "新迦太基应归属迦太基")
        XCTAssertEqual(ownerByProvName["希波"], "carthage", "希波（安纳巴）应归属迦太基")
        XCTAssertEqual(ownerByProvName["锡尔塔"], "numidia", "锡尔塔应归属努米底亚")
    }

    func testWW2Europe1939PreservesCoastalEastPrussiaWithoutLandlockedSplinters() throws {
        defer { cleanup() }
        let inputs = try loadInputsAndAtlas()
        let (sc, engine) = try launchScenario("ww2_europe_1939", inputs: inputs)
        let report = ScenarioBalanceAuditor.auditTopologyFromRun(
            scenario: sc,
            run: engine.run,
            width: inputs.document.width,
            height: inputs.document.height
        )
        let landlocked = ScenarioBalanceAuditor.countLandlockedEnclaves(engine.run)
        print("V3931_AUTH ww2_europe_1939 provs=\(report.provinceCount) hard=\(report.hardAnchorPreserved)/\(report.hardAnchorTotal) cov=\(String(format: "%.1f%%", report.hardAnchorCoverage * 100)) enclaves=\(report.enclaveCount) landlocked=\(landlocked)")

        XCTAssertTrue(report.duplicateNames.isEmpty)
        XCTAssertTrue(report.dirtyNames.isEmpty)
        XCTAssertGreaterThanOrEqual(report.hardAnchorCoverage, 0.90, "1939 欧洲剧本硬锚点保留率应 ≥ 90%")
        XCTAssertEqual(report.enclaveCount, landlocked, "拓扑审计飞地口径应与纯内陆多州飞地口径一致")
        XCTAssertLessThanOrEqual(landlocked, 2, "1939 欧洲剧本非港口飞地应从旧版 5 处显著压降至 ≤ 2（仅保留史实东普鲁士/阿尔巴尼亚/北爱等沿海飞地）")

        var ownerByProvName = [String: String]()
        for p in engine.run.world.provinces.asArray {
            ownerByProvName[p.name.asString] = specIdForNation(engine.run, nationId: p.controller.asString)
        }
        XCTAssertEqual(ownerByProvName["柯尼斯堡"], "germany", "东普鲁士沿海飞地柯尼斯堡必须完好归属德国")
        XCTAssertEqual(ownerByProvName["华沙"], "poland", "华沙应归属波兰")
        XCTAssertEqual(ownerByProvName["巴黎"], "france", "巴黎应归属法国")
        XCTAssertEqual(ownerByProvName["布加勒斯特"], "romania", "布加勒斯特应稳居罗马尼亚境内")
        XCTAssertEqual(ownerByProvName["布拉迪斯拉发"], "slovakia", "布拉迪斯拉发应稳居斯洛伐克境内")
    }

    func testSengoku1560AndZhanguo260BCEHaveNoConflictingAnchors() throws {
        let sengoku = try XCTUnwrap(HistoricalScenarios.scenario(id: "sengoku_1560"))
        let sengokuAnchors = AuthoredProvinceTopology.projectedAnchors(for: sengoku, width: 1400, height: 840, targetProvinceCount: sengoku.provinceCount)
        let odaIdx = try XCTUnwrap(sengoku.nations.firstIndex { $0.id == "oda" })
        XCTAssertFalse(sengokuAnchors.contains { $0.name == "岐阜" && $0.ownerIndex == odaIdx }, "1560年稻叶山城尚未被织田攻克改名岐阜")

        let zhanguo = try XCTUnwrap(HistoricalScenarios.scenario(id: "zhanguo_260bce"))
        let chu = try XCTUnwrap(zhanguo.nations.first { $0.id == "chu" })
        let han = try XCTUnwrap(zhanguo.nations.first { $0.id == "han" })
        for ca in chu.anchors {
            for ha in han.anchors {
                let d = hypot(ca.lon - ha.lon, ca.lat - ha.lat)
                XCTAssertGreaterThan(d, 0.35, "战国剧本楚国 \(ca.provinceName) 与韩国 \(ha.provinceName) 坐标过近碰撞")
            }
        }
    }
}
