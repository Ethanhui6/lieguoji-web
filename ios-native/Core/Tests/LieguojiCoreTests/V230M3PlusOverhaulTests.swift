import XCTest
import Foundation
@testable import LieguojiCore

/// v23.0.0（Stage M3+ / Build 231）全面回归与门禁测试：
/// 1. 完整 24 部内置历史剧本（12 核心 + 4 v22 + 8 v23）均配备卷首史话、真实政权名（零军区/舰队/方位污染）与 499+ 全库零错误零警告 DAG 事件；
/// 2. 跨时代古今地名自动映射引擎 `EraCityNameResolver` 精度校验 + `EncyclopediaIndex` 跨时代别名搜索；
/// 3. 代表性新剧本（汉武大帝 / 甲午风云 / 解放战争 / 古巴导弹危机）在真实 20K 舆图上自动接入三层行政锚点拓扑、零重名零脏名并可稳定推演。
final class V230M3PlusOverhaulTests: XCTestCase {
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

    func testAll24BuiltInScenariosBriefingsAuthenticNamesAndFull499EventDAG() throws {
        defer { cleanup() }
        HistoricalEvents.resetExternalEvents()
        HistoricalScenarios.resetExternalScenarios()

        XCTAssertEqual(HistoricalScenarios.officialScenarios.count, 12)
        XCTAssertEqual(HistoricalScenarios.expansionScenarios.count, 4)
        XCTAssertEqual(HistoricalScenarios.expansionScenariosV23.count, 9)
        XCTAssertEqual(HistoricalScenarios.expansionScenariosV39.count, 13)
        XCTAssertEqual(HistoricalScenarios.allScenarios.count, 38, "内置历史剧本应完整达到 38 部")

        let forbiddenRegimeSubstrings = ["关东军", "舰队", "边防军", "苏联远东", "黑衣大食西域", "西欧北约", "东欧华约", "巴西与拉美", "川军与西南"]
        var seenScenarioIds = Set<String>()
        for sc in HistoricalScenarios.allScenarios {
            XCTAssertTrue(seenScenarioIds.insert(sc.id).inserted, "剧本 ID 重复：\(sc.id)")
            XCTAssertGreaterThanOrEqual(sc.nations.count, 5, "剧本 \(sc.id) 国家数量偏少")
            XCTAssertNotNil(HistoricalScenarios.briefing(for: sc.id), "剧本 \(sc.id) 缺少卷首史话简报")
            for n in sc.nations {
                for bad in forbiddenRegimeSubstrings {
                    XCTAssertFalse(n.name.contains(bad), "剧本 \(sc.id) 政权名 \(n.name) 含有违规词「\(bad)」")
                }
            }
        }

        let newV23Ids = [
            "chunqiu_632bce", "hanwu_133bce", "wudai_936", "opium_1840",
            "jiawu_1894", "beifa_1927", "liberation_1946", "cuban_1962",
        ]
        for id in newV23Ids {
            let evs = HistoricalScenarios.expansionEventsByScenario[id] ?? []
            XCTAssertGreaterThanOrEqual(evs.count, 10, "v23 新剧本 \(id) 至少应具备 10 条专属历史事件")
        }

        let report = HistoricalEvents.validateCatalog()
        print("V23_FULL_EVENT_DAG total=\(report.totalEvents) situation=\(report.situationCount) causal=\(report.causalCount) chronicle=\(report.chronicleCount) maxDepth=\(report.maxDagDepth) errors=\(report.errors.count) warnings=\(report.warnings.count)")
        for iss in report.issues {
            print("  DAG_ISSUE [\(iss.severity.rawValue)/\(iss.code)] \(iss.eventId): \(iss.message)")
        }
        XCTAssertGreaterThanOrEqual(report.totalEvents, 499, "全量事件库应突破 499 条")
        XCTAssertTrue(report.isValid, "全量 24 剧本事件库不得存在任何 DAG 错误")
        XCTAssertTrue(report.warnings.isEmpty, "全量 24 剧本事件库应保持零警告")
    }

    func testEraCityNameResolverCrossEraAccuracyAndEncyclopediaAliases() throws {
        defer { cleanup() }
        _ = try loadInputsAndAtlas()

        // 华夏/中国跨时代边界年份核验
        XCTAssertEqual(EraCityNameResolver.resolve("北京", year: -632), "蓟城")
        XCTAssertEqual(EraCityNameResolver.resolve("北京", year: 1142), "燕京")
        XCTAssertEqual(EraCityNameResolver.resolve("北京", year: 1931), "北平")
        XCTAssertEqual(EraCityNameResolver.resolve("北京", year: 1962), "北京")
        XCTAssertEqual(EraCityNameResolver.resolve("西安", year: -260), "咸阳")
        XCTAssertEqual(EraCityNameResolver.resolve("西安", year: 755), "长安")
        XCTAssertEqual(EraCityNameResolver.resolve("西安", year: 1927), "西安")
        XCTAssertEqual(EraCityNameResolver.resolve("沈阳", year: 1644), "盛京")
        XCTAssertEqual(EraCityNameResolver.resolve("沈阳", year: 1894), "奉天")
        XCTAssertEqual(EraCityNameResolver.resolve("沈阳", year: 1946), "沈阳")
        XCTAssertEqual(EraCityNameResolver.resolve("南京", year: 208), "金陵")
        XCTAssertEqual(EraCityNameResolver.resolve("南京", year: 220), "建业")
        XCTAssertEqual(EraCityNameResolver.resolve("南京", year: 936), "江宁")
        XCTAssertEqual(EraCityNameResolver.resolve("南京", year: 1142), "建康")
        XCTAssertEqual(EraCityNameResolver.resolve("杭州", year: 1142), "临安")

        // 东亚与欧亚俄国地中海跨时代核验
        XCTAssertEqual(EraCityNameResolver.resolve("东京", year: 1840), "江户")
        XCTAssertEqual(EraCityNameResolver.resolve("东京", year: 1894), "东京")
        XCTAssertEqual(EraCityNameResolver.resolve("首尔", year: 1894), "汉城")
        XCTAssertEqual(EraCityNameResolver.resolve("胡志明市", year: 1962), "西贡")
        XCTAssertEqual(EraCityNameResolver.resolve("伊斯坦布尔", year: -218), "拜占庭")
        XCTAssertEqual(EraCityNameResolver.resolve("伊斯坦布尔", year: 1914), "君士坦丁堡")
        XCTAssertEqual(EraCityNameResolver.resolve("伊斯坦布尔", year: 1962), "伊斯坦布尔")
        XCTAssertEqual(EraCityNameResolver.resolve("圣彼得堡", year: 1914), "彼得格勒")
        XCTAssertEqual(EraCityNameResolver.resolve("圣彼得堡", year: 1939), "列宁格勒")
        XCTAssertEqual(EraCityNameResolver.resolve("伏尔加格勒", year: 1941), "斯大林格勒")
        XCTAssertEqual(EraCityNameResolver.resolve("加里宁格勒", year: 1939), "柯尼斯堡")
        XCTAssertEqual(EraCityNameResolver.resolve("格但斯克", year: 1939), "但泽")

        // 双向古今别名百科检索
        let stats = EncyclopediaIndex.shared.rebuild()
        XCTAssertGreaterThanOrEqual(stats.scenarioCount, 24)
        XCTAssertGreaterThanOrEqual(stats.eventCount, 499)

        let fengtianHits = EncyclopediaIndex.shared.search(query: "奉天", kind: .city, limit: 5)
        XCTAssertFalse(fengtianHits.isEmpty, "搜古名「奉天」应命中沈阳古今沿革")
        let constHits = EncyclopediaIndex.shared.search(query: "君士坦丁堡", kind: .city, limit: 5)
        XCTAssertFalse(constHits.isEmpty, "搜古名「君士坦丁堡」应命中伊斯坦布尔古今沿革")
        let cubanHits = EncyclopediaIndex.shared.search(query: "古巴导弹危机", kind: .scenario, limit: 5)
        XCTAssertEqual(cubanHits.first?.id, "sc:cuban_1962")
    }

    func testNewV23ScenariosGenerateCleanAuthoredTopologyAndSimulate() throws {
        defer { cleanup() }
        let inputs = try loadInputsAndAtlas()

        let targets: [(id: String, hubs: [String])] = [
            ("hanwu_133bce", ["长安", "洛阳", "番禺"]),
            ("jiawu_1894", ["北京", "威海卫", "东京", "汉城"]),
            ("liberation_1946", ["延安", "南京", "北平", "沈阳"]),
            ("cuban_1962", ["华盛顿", "莫斯科", "北京", "哈瓦那"]),
        ]
        for target in targets {
            let sc = try XCTUnwrap(HistoricalScenarios.scenario(id: target.id))
            let audit = try ScenarioBalanceAuditor.audit(
                scenario: sc,
                days: 30,
                seed: "v23-audit-\(target.id)",
                route: "historical",
                inputs: inputs
            )
            print(audit.summaryLine)
            XCTAssertEqual(audit.duplicateNameCount, 0, "\(target.id) 不得存在重名州")
            XCTAssertEqual(audit.dirtyNameCount, 0, "\(target.id) 不得存在脏州名")
            XCTAssertGreaterThanOrEqual(audit.hardAnchorCoverage, 0.70, "\(target.id) 硬锚点覆盖率不足")
            XCTAssertGreaterThanOrEqual(audit.survivingNations, 4)

            var opt = NativeCreation.Options(
                seed: "v23-hubs-\(target.id)", template: "continents", count: sc.nations.count,
                cityCount: sc.provinceCount, relations: "historical", naming: "historical-names", cultures: []
            )
            opt.historicalScenario = sc
            opt.historicalRoute = "historical"
            let built = try NativeCreation.generate(opt, inputs: inputs, worldId: "v23-\(target.id)", runId: "run-v23-\(target.id)")
            let engine = try NativeEngine(created: built)
            engine.enableAppRules()
            let provNames = Set(engine.run.world.provinces.asArray.map { $0.name.asString })
            for hub in target.hubs {
                XCTAssertTrue(provNames.contains(hub), "v23 新剧本 \(target.id) 应完整保留名城 \(hub)")
            }
            let tracker = HistoricalEvents.upcomingEventStatuses(engine.run)
            XCTAssertGreaterThanOrEqual(tracker.count, 10, "v23 新剧本 \(target.id) 风云推演台应可见至少 10 条专属事件")
        }
    }
}
