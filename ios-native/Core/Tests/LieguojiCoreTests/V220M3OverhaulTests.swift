import XCTest
import Foundation
@testable import LieguojiCore

/// v22.0.0（Stage M3 / Build 230）全面回归与门禁测试：
/// 1. 4 部全新旗舰史诗剧本（第二次布匿战争 / 赫丁十字军 / 明清易代 / 普法战争）+ 24 条专属事件全量 DAG 零错误零警告；
/// 2. 新剧本经由 `synthesizeAnchorOwnerMask` 自动接入三层 `AuthoredProvinceTopology` 真实行政区划引擎并可 45 天确定性稳定推演；
/// 3. 直接读取仓库真实 HotPack v15 JSON（`historical-scenarios-v22.json` 与 `events-pack-v22.json`）经 `EngineService` 边界热挂载并建世；
/// 4. 零依赖多时代高速百科索引 `EncyclopediaIndex` 跨城池/人物/剧本/事件/精神五维检索。
final class V220M3OverhaulTests: XCTestCase {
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
    }

    private func repoRootURL() -> URL {
        // ios-native/Core/Tests/LieguojiCoreTests/V220M3OverhaulTests.swift -> 向上 5 级即仓库根目录
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    // MARK: - 1. 16 部剧本 + 459 条全量事件 DAG 静态校验零错误零警告

    func testAllSixteenScenariosBriefingsAndFull459EventDAGValidation() throws {
        defer { cleanup() }
        HistoricalEvents.resetExternalEvents()
        HistoricalScenarios.resetExternalScenarios()

        XCTAssertEqual(HistoricalScenarios.officialScenarios.count, 12, "既有 12 部 GIS 核心剧本保持不变")
        XCTAssertEqual(HistoricalScenarios.expansionScenarios.count, 4, "M3 应内置 4 部全新旗舰资料片剧本")
        XCTAssertEqual(HistoricalScenarios.allScenarios.count, 16)

        let newIds = ["rome_218bce", "crusades_1187", "ming_qing_1644", "europe_1870"]
        for id in newIds {
            let sc = try XCTUnwrap(HistoricalScenarios.scenario(id: id), "应可通过 scenario(id:) 找到 \(id)")
            XCTAssertGreaterThanOrEqual(sc.nations.count, 9)
            XCTAssertNotNil(HistoricalScenarios.briefing(for: id), "新剧本 \(id) 应配备卷首史话简报")
            let evs = HistoricalScenarios.expansionEventsByScenario[id] ?? []
            XCTAssertGreaterThanOrEqual(evs.count, 6, "新剧本 \(id) 至少应拥有 6 条专属历史事件")
        }

        let combined = HistoricalEvents.allEvents + HistoricalScenarios.expansionScenarioEvents
        let report = HistoricalEvents.validateCatalog(events: combined)
        print("M3_FULL_EVENT_DAG total=\(report.totalEvents) situation=\(report.situationCount) causal=\(report.causalCount) chronicle=\(report.chronicleCount) maxDepth=\(report.maxDagDepth) errors=\(report.errors.count) warnings=\(report.warnings.count)")
        for iss in report.issues {
            print("  DAG_ISSUE [\(iss.severity.rawValue)/\(iss.code)] \(iss.eventId): \(iss.message)")
        }
        XCTAssertGreaterThanOrEqual(report.totalEvents, 459)
        XCTAssertTrue(report.isValid, "含 M3 资料片在内的全量事件库不得存在任何 DAG 错误")
        XCTAssertTrue(report.warnings.isEmpty, "含 M3 资料片在内的全量事件库应保持零警告")
    }

    // MARK: - 2. M3 新资料片剧本自动接管三层行政锚点拓扑与 45 天真实沙盘推演

    func testNewM3ExpansionScenariosGenerateAuthoredTopologyAndSimulateCleanly() throws {
        defer { cleanup() }
        let inputs = try loadInputsAndAtlas()

        for (id, mustHubs) in [("rome_218bce", ["罗马", "迦太基", "安条克", "亚历山大"]), ("ming_qing_1644", ["盛京", "北京", "南京", "成都"])] {
            let sc = try XCTUnwrap(HistoricalScenarios.scenario(id: id))
            let audit = try ScenarioBalanceAuditor.audit(
                scenario: sc,
                days: 45,
                seed: "m3-test-\(id)",
                route: "historical",
                inputs: inputs
            )
            print(audit.summaryLine)
            XCTAssertEqual(audit.duplicateNameCount, 0, "\(id) 不应存在重名州")
            XCTAssertEqual(audit.dirtyNameCount, 0, "\(id) 不应存在脏州名")
            XCTAssertGreaterThanOrEqual(audit.hardAnchorCoverage, 0.70, "\(id) 硬锚点覆盖率偏低：\(audit.hardAnchorPreserved)/\(audit.hardAnchorTotal)")
            XCTAssertGreaterThanOrEqual(audit.survivingNations, 5)
            XCTAssertGreaterThan(audit.msPerDay, 0.0)

            // 验证专属历史事件在局内推演台可见且携带量化进度
            var opt = NativeCreation.Options(
                seed: "m3-ev-\(id)", template: "continents", count: sc.nations.count,
                cityCount: sc.provinceCount, relations: "historical", naming: "historical-names", cultures: []
            )
            opt.historicalScenario = sc
            opt.historicalRoute = "historical"
            let built = try NativeCreation.generate(opt, inputs: inputs, worldId: "m3-ev-\(id)", runId: "run-m3-ev-\(id)")
            let engine = try NativeEngine(created: built)
            engine.enableAppRules()
            let provNames = Set(engine.run.world.provinces.asArray.map { $0.name.asString })
            for hub in mustHubs {
                XCTAssertTrue(provNames.contains(hub), "新剧本 \(id) 应保留关键名城 \(hub)")
            }
            let tracker = HistoricalEvents.upcomingEventStatuses(engine.run)
            XCTAssertGreaterThanOrEqual(tracker.count, 6, "新剧本 \(id) 风云推演台应展示专属事件清单")
        }
    }

    // MARK: - 3. HotPack v15 真实 JSON 剧本包 & 事件包热加载全链路核验

    func testExternalHotPackV22ScenarioAndEventJSONLoadEndToEnd() throws {
        defer { cleanup() }
        let inputs = try loadInputsAndAtlas()
        let contentDir = repoRootURL().appendingPathComponent("server-deploy/platform/hotpack-content")
        let scJSON = try String(contentsOf: contentDir.appendingPathComponent("historical-scenarios-v22.json"), encoding: .utf8)
        let evJSON = try String(contentsOf: contentDir.appendingPathComponent("events-pack-v22.json"), encoding: .utf8)

        let svc = EngineService()
        let scSnap = svc.dispatch(.loadExternalScenarios(packJSON: scJSON))
        XCTAssertTrue(scSnap.ok, "真实 HotPack v15 外部剧本包加载失败：\(scSnap.reason)")
        XCTAssertEqual(HistoricalScenarios.externalScenarioCount, 1)
        XCTAssertEqual(HistoricalScenarios.allScenarios.count, 17)

        let justinian = try XCTUnwrap(HistoricalScenarios.scenario(id: "mediterranean_533"))
        XCTAssertEqual(justinian.nations.count, 6)
        // 验证热更剧本无需预烘焙即可真实建世
        let audit = try ScenarioBalanceAuditor.audit(scenario: justinian, days: 15, seed: "m3-hot-533", route: "historical", inputs: inputs)
        print(audit.summaryLine)
        XCTAssertEqual(audit.duplicateNameCount, 0)
        XCTAssertEqual(audit.dirtyNameCount, 0)

        // 加载真实 HotPack v15 外部事件包并验证零 DAG 错误
        let evSnap = svc.dispatch(.loadExternalEvents(packJSON: evJSON))
        XCTAssertTrue(evSnap.ok, "真实 HotPack v15 外部事件包加载失败：\(evSnap.reason)")
        XCTAssertEqual(HistoricalEvents.externalEventCount, 6)
        XCTAssertNotNil(HistoricalEvents.eventById["v22_ext_china_kunlun_pass_1939"])

        // 反向核验：含重复国家 ID 的非法剧本包必须被原子拒绝且不污染已生效列表
        let badScJSON = ##"{"packVersion":1,"packId":"bad","scenarios":[{"id":"bad_dup","title":"坏","subtitle":"","region":"china","year":1000,"eraName":"","description":"","author":"","isOfficial":false,"provinceCount":60,"nations":[{"id":"a","name":"甲","shortName":"甲","color":"#112233","culture":"chinese","religion":"confucian","polity":"Kingdom","style":"dynasty","capitalLon":116,"capitalLat":39,"capitalName":"京","anchors":[],"rulerName":"王","rulerTitle":"王","rulerMilitary":50,"rulerAdmin":50,"rulerDiplo":50,"rulerCharisma":50,"rulerTraits":[]},{"id":"a","name":"乙","shortName":"乙","color":"#332211","culture":"chinese","religion":"confucian","polity":"Kingdom","style":"dynasty","capitalLon":118,"capitalLat":32,"capitalName":"宁","anchors":[],"rulerName":"侯","rulerTitle":"侯","rulerMilitary":50,"rulerAdmin":50,"rulerDiplo":50,"rulerCharisma":50,"rulerTraits":[]}],"openingWars":[],"openingAlliances":[],"tags":[]}]}"##
        let badSnap = svc.dispatch(.loadExternalScenarios(packJSON: badScJSON))
        XCTAssertFalse(badSnap.ok, "含重复国家 ID 的外部剧本包应原子拒收")
        XCTAssertNil(HistoricalScenarios.scenario(id: "bad_dup"))
        XCTAssertNotNil(HistoricalScenarios.scenario(id: "mediterranean_533"))
    }

    // MARK: - 4. 零依赖多时代百科索引 EncyclopediaIndex

    func testEncyclopediaIndexRebuildsAndSearchesAcrossAllFiveKinds() throws {
        defer { cleanup() }
        _ = try loadInputsAndAtlas()

        let sampleFigs = #"""
        [
          { "id": "fig_saladin", "name": "萨拉丁", "era": "十字军时代", "title": "阿尤布苏丹", "bio": "光复耶路撒冷并与狮心王理查缔结雅法和约的一代明君。" },
          { "id": "fig_hannibal", "name": "汉尼拔", "era": "第二次布匿战争", "title": "迦太基大统帅", "bio": "率领战象翻越阿尔卑斯山并在坎尼创下经典双翼合围。" }
        ]
        """#
        let stats = EncyclopediaIndex.shared.rebuild(extraFiguresData: Data(sampleFigs.utf8))
        print("M3_ENCYCLOPEDIA total=\(stats.totalEntries) cities=\(stats.cityCount) figs=\(stats.figureCount) events=\(stats.eventCount) spirits=\(stats.spiritCount) scenarios=\(stats.scenarioCount)")
        XCTAssertGreaterThanOrEqual(stats.cityCount, 3500)
        XCTAssertEqual(stats.figureCount, 2)
        XCTAssertGreaterThanOrEqual(stats.eventCount, 459)
        XCTAssertGreaterThanOrEqual(stats.spiritCount, 30)
        XCTAssertGreaterThanOrEqual(stats.scenarioCount, 16)

        let cityHits = EncyclopediaIndex.shared.search(query: "沈阳", kind: .city, limit: 5)
        XCTAssertEqual(cityHits.first?.title, "沈阳")

        let scHits = EncyclopediaIndex.shared.search(query: "布匿战争", kind: .scenario, limit: 5)
        XCTAssertEqual(scHits.first?.id, "sc:rome_218bce")

        let figHits = EncyclopediaIndex.shared.search(query: "萨拉丁", kind: .figure, limit: 5)
        XCTAssertEqual(figHits.first?.title, "萨拉丁")

        // 验证 EngineService / EngineCommand 强类型百科检索通道
        let svc = EngineService()
        let snap = svc.dispatch(.searchEncyclopedia(query: "汉尼拔", kind: nil, limit: 10))
        XCTAssertTrue(snap.ok)
        let data = try XCTUnwrap(snap.rawPayload)
        let text = String(decoding: data, as: UTF8.self)
        XCTAssertTrue(text.contains("汉尼拔"))
    }
}
