import XCTest
import Foundation
@testable import LieguojiCore

/// v21.0.0（Stage M2 / Build 229）全面回归与门禁测试：
/// 1. M2-01 真实行政区划锚定拓扑引擎：三大代表剧本（九一八 / 二战欧洲 1939 / 三国赤壁）硬锚点保留率、关键名城落位、零重名零脏名；
/// 2. M2-02 深度历史事件引擎 v2：全库 435+ 事件 DAG 静态校验零错误零环路、外部 JSON 事件包热更新与环路原子拒收、量化进度与分层快照；
/// 3. M2-03 战后内陆单州孤岛治愈、僵尸战收敛守卫与多剧本自动化平衡审计（`ScenarioBalanceAuditor`）。
final class V210M2OverhaulTests: XCTestCase {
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

    private func launchScenario(_ id: String, seed: String, route: String = "historical") throws -> NativeEngine {
        guard let sc = HistoricalScenarios.scenario(id: id) else {
            throw NSError(domain: "V210M2OverhaulTests", code: 1, userInfo: [NSLocalizedDescriptionKey: "Missing scenario \(id)"])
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
        opt.historicalRoute = route
        let built = try NativeCreation.generate(opt, inputs: inputs, worldId: "v210-\(id)", runId: "run-v210-\(id)")
        let engine = try NativeEngine(world: Data(built.json.utf8))
        engine.enableAppRules()
        return engine
    }

    // MARK: - 1. M2-02 全库 435+ 历史事件 DAG 静态校验器

    func testFullEventCatalogPassesStaticDAGValidationWithZeroErrors() throws {
        defer { cleanup() }
        HistoricalEvents.resetExternalEvents()

        let report = HistoricalEvents.validateCatalog()
        print("M2_EVENT_DAG total=\(report.totalEvents) situation=\(report.situationCount) causal=\(report.causalCount) chronicle=\(report.chronicleCount) maxDepth=\(report.maxDagDepth) errors=\(report.errors.count) warnings=\(report.warnings.count)")
        for err in report.errors {
            print("  DAG_ERROR [\(err.code)] \(err.eventId): \(err.message)")
        }

        XCTAssertGreaterThanOrEqual(report.totalEvents, 400, "官方历史事件库应 ≥400 条")
        XCTAssertTrue(report.isValid, "官方历史事件库 DAG 校验发现错误：\(report.errors.map { "\($0.code):\($0.eventId)" }.joined(separator: ", "))")
        XCTAssertTrue(report.errors.isEmpty)
        XCTAssertGreaterThan(report.situationCount, 100)
        XCTAssertGreaterThanOrEqual(report.causalCount, 5)
        XCTAssertGreaterThan(report.chronicleCount, 100)
        XCTAssertGreaterThanOrEqual(report.maxDagDepth, 2)

        // 核验 EngineService / EngineCommand 边界暴露的 DAG 校验接口一致返回成功
        let svc = EngineService()
        let snap = svc.dispatch(.validateEventsCatalog)
        XCTAssertTrue(snap.ok, "EngineCommand.validateEventsCatalog 应返回 ok=true，实际：\(snap.reason)")
        let payload = try XCTUnwrap(snap.rawPayload)
        let decoded = try JSONDecoder().decode(HistoricalEvents.CatalogValidationReport.self, from: payload)
        XCTAssertEqual(decoded.totalEvents, report.totalEvents)
        XCTAssertTrue(decoded.isValid)
    }

    // MARK: - 2. M2-02 外部 JSON 脚本化事件热更与环路原子拒收

    func testExternalEventPackHotReloadAndCycleRejection() throws {
        defer { cleanup() }
        HistoricalEvents.resetExternalEvents()
        let baseCount = HistoricalEvents.allEvents.count

        // A. 通过强类型 EngineCommand 加载合法外部事件包（含嵌套 allOf / controlsCity / atWar 条件）
        let validPackJSON = #"""
        {
          "packVersion": 1,
          "packId": "m2_test_valid_pack",
          "events": [
            {
              "id": "m2_ext_valid_test",
              "scenarioIds": ["china_1931"],
              "triggerYear": 1932,
              "triggerMonth": 4,
              "minDay": 30,
              "title": "工坊热更：松花江防线急报",
              "headline": "外部 JSON 事件包热更新测试事件",
              "dateLabel": "1932年4月",
              "body": "本事件由外部 JSON 扩展包热加载注入，验证全量条件树与实时生效能力。",
              "effectSummary": "强化战备动员",
              "illustration": "military",
              "actorSpecId": "northeast",
              "targetSpecId": "japan",
              "choices": [
                { "title": "坚守防线", "subtitle": "史实选项", "isHistorical": true, "effectCode": "ack" }
              ],
              "conditions": [
                {
                  "type": "allOf",
                  "children": [
                    { "type": "atWar", "specId": "japan", "otherSpecId": "northeast" },
                    { "type": "controlsCity", "specId": "northeast", "keywords": ["哈尔滨", "长春"], "minMatches": 1 }
                  ]
                }
              ]
            }
          ]
        }
        """#

        let svc = EngineService()
        let loadSnap = svc.dispatch(.loadExternalEvents(packJSON: validPackJSON))
        XCTAssertTrue(loadSnap.ok, "合法外部事件包加载失败：\(loadSnap.reason)")
        XCTAssertEqual(HistoricalEvents.externalEventCount, 1)
        XCTAssertEqual(HistoricalEvents.allEvents.count, baseCount + 1)
        XCTAssertNotNil(HistoricalEvents.eventById["m2_ext_valid_test"])

        // B. 构造含循环依赖的非法外部事件包（cyc_a <-> cyc_b），必须被 DAG 校验器原子拒绝且不污染线上目录
        let cyclicPackJSON = #"""
        {
          "packVersion": 1,
          "packId": "m2_test_cyclic_pack",
          "events": [
            {
              "id": "m2_cyc_a",
              "scenarioIds": ["china_1931"],
              "triggerYear": 1933,
              "triggerMonth": 1,
              "minDay": 60,
              "title": "环路事件甲",
              "headline": "非法循环测试",
              "dateLabel": "1933年1月",
              "body": "环路检测测试甲",
              "effectSummary": "无",
              "illustration": "diplomacy",
              "actorSpecId": "roc",
              "choices": [
                { "title": "知悉", "subtitle": "默认", "isHistorical": true, "effectCode": "ack" }
              ],
              "requiresEvent": "m2_cyc_b"
            },
            {
              "id": "m2_cyc_b",
              "scenarioIds": ["china_1931"],
              "triggerYear": 1933,
              "triggerMonth": 2,
              "minDay": 90,
              "title": "环路事件乙",
              "headline": "非法循环测试",
              "dateLabel": "1933年2月",
              "body": "环路检测测试乙",
              "effectSummary": "无",
              "illustration": "diplomacy",
              "actorSpecId": "roc",
              "choices": [
                { "title": "知悉", "subtitle": "默认", "isHistorical": true, "effectCode": "ack" }
              ],
              "requiresEvent": "m2_cyc_a"
            }
          ]
        }
        """#

        let cycRes = HistoricalEvents.loadExternalEventPack(jsonData: Data(cyclicPackJSON.utf8))
        XCTAssertFalse(cycRes.ok, "含环路事件包必须被原子拒绝")
        XCTAssertTrue(cycRes.errors.contains(where: { $0.code == "dag_cycle" }), "错误信息应包含 dag_cycle，实际：\(cycRes.errors)")
        XCTAssertNil(HistoricalEvents.eventById["m2_cyc_a"], "被拒绝事件不得进入激活目录")
        XCTAssertNotNil(HistoricalEvents.eventById["m2_ext_valid_test"], "原子拒收不得破坏此前已生效的合法扩展包")

        HistoricalEvents.resetExternalEvents()
        XCTAssertEqual(HistoricalEvents.externalEventCount, 0)
        XCTAssertEqual(HistoricalEvents.allEvents.count, baseCount)
    }

    // MARK: - 3. M2-02 量化事件进度与触发分层快照

    func testQuantifiedEventStatusProgressAndTriggerKinds() throws {
        defer { cleanup() }
        let engine = try launchScenario("china_1931", seed: "m2-tracker-1931")
        engine.advance(days: 1)

        let statuses = HistoricalEvents.upcomingEventStatuses(engine.run)
        XCTAssertFalse(statuses.isEmpty, "九一八剧本应返回待发历史事件推演清单")

        let validKinds: Set<String> = ["situation", "causal", "chronicle"]
        for item in statuses {
            let kind = try XCTUnwrap(item.triggerKind, "事件 \(item.id) 应标注 triggerKind")
            XCTAssertTrue(validKinds.contains(kind), "非法 triggerKind: \(kind)")
            let prog = try XCTUnwrap(item.overallProgress, "事件 \(item.id) 应输出 overallProgress")
            XCTAssertGreaterThanOrEqual(prog, 0.0)
            XCTAssertLessThanOrEqual(prog, 1.0)
            for c in item.conditions {
                if let r = c.progressRatio {
                    XCTAssertGreaterThanOrEqual(r, 0.0)
                    XCTAssertLessThanOrEqual(r, 1.0)
                }
            }
        }

        // 核验伪满洲国事件在开局第 1 天绝非 ready/fired，且属于战局实控分层并携带量化条件进度
        if let manchu = statuses.first(where: { $0.id.contains("manchu") || $0.title.contains("满洲") }) {
            XCTAssertEqual(manchu.triggerKind, "situation")
            XCTAssertNotEqual(manchu.status, "ready", "东北尚未攻占前伪满洲国事件不应处于 ready 状态")
            XCTAssertNotEqual(manchu.status, "fired", "开局第 1 天不应提前触发伪满洲国事件")
            XCTAssertFalse(manchu.conditions.isEmpty, "伪满洲国事件必须向玩家透明展示实控条件列表")
            XCTAssertLessThan(manchu.overallProgress ?? 1.0, 1.0)
        } else {
            XCTFail("未在九一八推演清单中找到伪满洲国相关事件")
        }
    }

    // MARK: - 4. M2-01 真实行政区划锚定拓扑引擎（三大代表剧本）

    func testAuthoredProvinceTopologyPreservesStrategicHubsAcrossScenarios() throws {
        defer { cleanup() }
        let inputs = try loadInputsAndAtlas()

        let targets: [(id: String, mustContainAnyOf: [[String]], minCoverage: Double)] = [
            ("china_1931", [["沈阳"], ["长春"], ["哈尔滨"], ["锦州"], ["上海"], ["南京"], ["武汉"], ["北平", "北京"]], 0.75),
            ("ww2_europe_1939", [["柏林"], ["华沙"], ["巴黎"], ["伦敦"], ["莫斯科"]], 0.75),
            ("sanguo_208", [["许昌", "洛阳"], ["成都"], ["建业"], ["襄阳"]], 0.75)
        ]

        for spec in targets {
            guard let sc = HistoricalScenarios.scenario(id: spec.id) else {
                XCTFail("Missing scenario \(spec.id)")
                continue
            }
            let engine = try launchScenario(spec.id, seed: "m2-topo-\(spec.id)")
            let report = ScenarioBalanceAuditor.auditTopologyFromRun(
                scenario: sc,
                run: engine.run,
                width: inputs.document.width,
                height: inputs.document.height
            )
            print("M2_TOPO id=\(spec.id) provs=\(report.provinceCount) hardAnchors=\(report.hardAnchorPreserved)/\(report.hardAnchorTotal) cov=\(String(format: "%.1f%%", report.hardAnchorCoverage * 100)) dup=\(report.duplicateNames.count) dirty=\(report.dirtyNames.count) enclaves=\(report.enclaveCount)")

            XCTAssertTrue(report.duplicateNames.isEmpty, "剧本 \(spec.id) 存在重复州名：\(report.duplicateNames)")
            XCTAssertTrue(report.dirtyNames.isEmpty, "剧本 \(spec.id) 存在脏州名：\(report.dirtyNames)")
            XCTAssertGreaterThanOrEqual(report.hardAnchorCoverage, spec.minCoverage, "剧本 \(spec.id) 硬锚点保留率偏低：\(report.hardAnchorPreserved)/\(report.hardAnchorTotal)")

            let allNames = Set(engine.run.world.provinces.asArray.map { $0.name.asString })
            var hitGroups = 0
            for group in spec.mustContainAnyOf {
                if group.contains(where: { allNames.contains($0) }) {
                    hitGroups += 1
                } else {
                    XCTFail("剧本 \(spec.id) 缺少关键战略要城：\(group.joined(separator: "/"))")
                }
            }
            XCTAssertEqual(hitGroups, spec.mustContainAnyOf.count)
        }
    }

    // MARK: - 5. M2-03 战后内陆单州孤岛治愈与首都保护

    func testPostWarLandlockedEnclaveHealingAndCapitalProtection() throws {
        defer { cleanup() }
        let engine = try launchScenario("sanguo_208", seed: "m2-enclave-208")
        let r = engine.run
        let provs = r.world.provinces.asArray
        let portIds = Set((Naval.sea?.ports ?? []).map(\.provinceId))

        // 找一个拥有 ≥3 州的国家 A、其非首都非港口且 ≥2 邻州的内陆州 p，以及另一国 B
        var provById = [String: JS](minimumCapacity: provs.count)
        var counts = [String: Int]()
        for p in provs {
            provById[p.id.asString] = p
            counts[p.controller.asString, default: 0] += 1
        }
        guard let candidate = provs.first(where: { p in
            let own = p.controller.asString
            let pid = p.id.asString
            return (counts[own] ?? 0) >= 3
                && Rebellion.capitalProvince(r, own) != pid
                && !portIds.contains(pid)
                && p.neighbors.asArray.count >= 2
        }) else {
            XCTFail("未找到可用于构造内陆飞地的测试州")
            return
        }
        let ownerA = candidate.controller.asString
        guard let ownerB = counts.keys.sorted().first(where: { $0 != ownerA && (counts[$0] ?? 0) >= 2 }) else {
            XCTFail("未找到对手国家 B")
            return
        }

        // 将 candidate 全部邻州设为对手 B 实控，构造 100% 包围的内陆单州孤岛
        for nb in candidate.neighbors.asArray {
            if let np = provById[nb.asString] {
                np.controller = JS(ownerB)
                np.legalOwner = JS(ownerB)
            }
        }
        let healed = PeaceBridge.healPostWarLandlockedEnclaves(r, endedEnemies: [ownerA: [ownerB], ownerB: [ownerA]])
        XCTAssertGreaterThanOrEqual(healed, 1, "被停战对手 100% 包围的非首都内陆单州飞地应自动并入包围方")
        XCTAssertEqual(candidate.controller.asString, ownerB)
        XCTAssertEqual(candidate.legalOwner.asString, ownerB)

        // 反向核验：首都哪怕四面被围也绝不被飞地规则吞并
        if let capPid = Rebellion.capitalProvince(r, ownerA),
           let capProv = provById[capPid],
           capProv.neighbors.asArray.count >= 2 {
            for nb in capProv.neighbors.asArray {
                if let np = provById[nb.asString] {
                    np.controller = JS(ownerB)
                    np.legalOwner = JS(ownerB)
                }
            }
            _ = PeaceBridge.healPostWarLandlockedEnclaves(r, endedEnemies: [ownerA: [ownerB], ownerB: [ownerA]])
            XCTAssertEqual(capProv.controller.asString, ownerA, "国家首都绝不能被战后飞地治愈误吞")
        }
    }

    // MARK: - 6. M2-03 自动化多剧本平衡审计引擎

    func testScenarioBalanceAuditRunsCleanlyAndDeterministically() throws {
        defer { cleanup() }
        let inputs = try loadInputsAndAtlas()
        guard let sc = HistoricalScenarios.scenario(id: "china_1931") else {
            XCTFail("Missing china_1931")
            return
        }
        let r1 = try ScenarioBalanceAuditor.audit(scenario: sc, days: 45, seed: "m2-audit-det", route: "historical", inputs: inputs)
        print(r1.summaryLine)
        XCTAssertEqual(r1.duplicateNameCount, 0)
        XCTAssertEqual(r1.dirtyNameCount, 0)
        XCTAssertGreaterThanOrEqual(r1.hardAnchorCoverage, 0.75)
        XCTAssertGreaterThanOrEqual(r1.survivingNations, 3)
        XCTAssertGreaterThan(r1.msPerDay, 0.0)
        XCTAssertGreaterThan(r1.provinceCount, 40)

        // 确定性复核：相同种子跑相同天数，疆域易手数与存续国数应完全一致
        let r2 = try ScenarioBalanceAuditor.audit(scenario: sc, days: 45, seed: "m2-audit-det", route: "historical", inputs: inputs)
        XCTAssertEqual(r1.provinceCount, r2.provinceCount)
        XCTAssertEqual(r1.provincesChanged, r2.provincesChanged)
        XCTAssertEqual(r1.survivingNations, r2.survivingNations)
        XCTAssertEqual(r1.eventsFiredCount, r2.eventsFiredCount)
    }
}
