import XCTest
import Foundation
@testable import LieguojiCore

/// v39.3.1 历史地图剧本疆域真实性、锚点归属一致性与非史实内陆假飞地清除回归测试。
final class HistoricalBorderAuthenticityV3931Tests: XCTestCase {

    private func repoRootURL() -> URL {
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 { url.deleteLastPathComponent() }
        return url
    }

    private func loadInputsAndAtlas() throws -> CreationMap.Inputs {
        let root = repoRootURL()
        let atlasDir = root.appendingPathComponent("ios-native/Resources/HistoricalAtlas")
        HistoricalBasemaps.registerDefaultAtlasDirectory(atlasDir)
        HistoricalBasemaps.loadAtlasDirectory(atlasDir)
        let worldDir = root.appendingPathComponent("ios-native/Resources/World")
        let bin = try Data(contentsOf: worldDir.appendingPathComponent("world.bin"))
        let json = try Data(contentsOf: worldDir.appendingPathComponent("world.json"))
        let doc = try TerrainDocument.decode(binary: bin, json: json)
        return CreationMap.Inputs(document: doc)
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
        let engine = try NativeEngine(created: built)
        engine.enableAppRules()
        return (sc, engine)
    }

    func testChina1931OwnershipAndReducedLandlockedEnclaves() throws {
        defer { HistoricalBasemaps.resetLoadedAtlasForTesting() }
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
        XCTAssertGreaterThanOrEqual(report.hardAnchorCoverage, 0.94, "1931 剧本硬锚点保留率应 ≥ 94%")
        XCTAssertLessThanOrEqual(report.enclaveCount, 1, "1931 剧本非史实内陆假飞地应显著消除")

        // 核验北平/天津归属东北（张学良），重庆归属川康（刘湘），且旅大/台北等沿海飞地完好保留
        var ownerByProvName = [String: String]()
        var nationSpecById = [String: String]()
        for n in engine.run.world.nations.asArray {
            nationSpecById[n.id.asString] = n.historicalSpecId.asString
        }
        for p in engine.run.world.provinces.asArray {
            let ctrl = p.controller.asString
            ownerByProvName[p.name.asString] = nationSpecById[ctrl] ?? ctrl
        }
        XCTAssertEqual(ownerByProvName["北平"], "northeast", "1931年9月北平应归属东北政务委员会")
        XCTAssertEqual(ownerByProvName["天津"], "northeast", "1931年9月天津应归属东北政务委员会")
        XCTAssertEqual(ownerByProvName["重庆"], "sichuan", "1931年9月重庆应归属川康地方")
        XCTAssertEqual(ownerByProvName["台北"], "japan", "1931年台北沿海岛屿领土应完好保留")
    }

    func testRome218BCEHippoRegiusGeographyAndHighAnchorCoverage() throws {
        defer { HistoricalBasemaps.resetLoadedAtlasForTesting() }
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
        XCTAssertGreaterThanOrEqual(report.hardAnchorCoverage, 0.92, "第二次布匿战争硬锚点保留率应 ≥ 92%")
        XCTAssertEqual(report.enclaveCount, 0, "第二次布匿战争不应出现非史实内陆假飞地")
    }

    func testWW2Europe1939PreservesCoastalEastPrussiaWithoutLandlockedSplinters() throws {
        defer { HistoricalBasemaps.resetLoadedAtlasForTesting() }
        let inputs = try loadInputsAndAtlas()
        let (sc, engine) = try launchScenario("ww2_europe_1939", inputs: inputs)
        let report = ScenarioBalanceAuditor.auditTopologyFromRun(
            scenario: sc,
            run: engine.run,
            width: inputs.document.width,
            height: inputs.document.height
        )
        print("V3931_AUTH ww2_europe_1939 provs=\(report.provinceCount) hard=\(report.hardAnchorPreserved)/\(report.hardAnchorTotal) cov=\(String(format: "%.1f%%", report.hardAnchorCoverage * 100)) enclaves=\(report.enclaveCount)")

        XCTAssertTrue(report.duplicateNames.isEmpty)
        XCTAssertTrue(report.dirtyNames.isEmpty)
        XCTAssertGreaterThanOrEqual(report.hardAnchorCoverage, 0.94, "1939 欧洲剧本硬锚点保留率应 ≥ 94%")
        XCTAssertEqual(report.enclaveCount, 0, "1939 欧洲剧本非史实内陆碎块应归零")

        var nationSpecById = [String: String]()
        for n in engine.run.world.nations.asArray {
            nationSpecById[n.id.asString] = n.historicalSpecId.asString
        }
        let konigsberg = engine.run.world.provinces.asArray.first { $0.name.asString == "柯尼斯堡" }
        XCTAssertNotNil(konigsberg, "东普鲁士沿海飞地柯尼斯堡必须完好保留")
        if let kb = konigsberg {
            XCTAssertEqual(nationSpecById[kb.controller.asString], "germany")
        }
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
