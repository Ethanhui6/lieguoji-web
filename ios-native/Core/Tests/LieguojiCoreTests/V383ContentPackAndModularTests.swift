import XCTest
import Foundation
@testable import LieguojiCore

final class V383ContentPackAndModularTests: XCTestCase {

    override func tearDown() {
        ContentPackRuntime.resetModPacks()
        super.tearDown()
    }

    // MARK: - 38.2.2 LGCP Binary Container & FIPS 180-4 SHA-256 Integrity

    func testLGCPBinaryEncodeDecodeRoundTripAndTamperRejection() throws {
        let sample = #"{"packVersion":1,"packId":"unit_test_pack","note":"列国纪内容包测试数据重复重复重复重复重复重复重复重复重复重复重复重复重复重复重复重复重复重复重复重复重复重复重复重复重复重复重复重复重复重复重复重复重复重复重复重复重复重复重复重复重复重复重复重复重复重复重复重复重复重复重复重复重复重复"}"#
        let rawJSON = Data(sample.utf8)

        for compress in [false, true] {
            let encoded = ContentPackRuntime.encodePack(
                kind: "events",
                packId: "unit_test_pack",
                jsonData: rawJSON,
                compress: compress
            )
            XCTAssertEqual(Array(encoded.prefix(4)), ContentPackRuntime.magic)
            let decoded = try ContentPackRuntime.decodePack(encoded)
            XCTAssertEqual(decoded.header.version, ContentPackRuntime.formatVersion)
            XCTAssertEqual(decoded.header.kind, "events")
            XCTAssertEqual(decoded.header.packId, "unit_test_pack")
            XCTAssertEqual(decoded.header.sha256Hex.count, 64)
            XCTAssertEqual(decoded.jsonData, rawJSON)

            // 篡改负载任意 1 bit 必须立刻触发 SHA-256 校验失败
            var tampered = encoded
            tampered[30] ^= 0x01
            XCTAssertThrowsError(try ContentPackRuntime.decodePack(tampered)) { err in
                XCTAssertEqual(err as? ContentPackRuntime.LoadError, .checksumMismatch)
            }
        }

        // 破坏魔数必须立刻触发 invalidMagic
        var badMagic = ContentPackRuntime.encodePack(kind: "events", packId: "bad", jsonData: Data("{}".utf8))
        badMagic[0] = 0x00
        XCTAssertThrowsError(try ContentPackRuntime.decodePack(badMagic)) { err in
            XCTAssertEqual(err as? ContentPackRuntime.LoadError, .invalidMagic)
        }
    }

    // MARK: - 38.2.3 Official historical_events_v1.lgcp Exact Parity & DAG Audit

    func testOfficialHistoricalEventsLGCPExactParityAndZeroDAGErrors() {
        let url = ContentPackRuntime.resolvePackURL(named: "historical_events_v1.lgcp")
        XCTAssertNotNil(url, "必须能够从 Bundle.module / Bundle.main / 内容包目录自动定位 historical_events_v1.lgcp")

        let loaded = ContentPackRuntime.loadOfficialEventsPack()
        XCTAssertEqual(loaded.core.count, 454, "核心与扩充历史事件包必须完整载入 454 条事件")
        XCTAssertEqual(loaded.v23.count, 412, "V22/V23/V39 资料片扩展事件必须完整载入 412 条事件")

        let report = HistoricalEvents.validateCatalog()
        XCTAssertEqual(report.totalEvents, 890, "全库事件总数应与 v39.1.3 扩容后完全一致（454 + 412 + 24 = 890）")
        XCTAssertTrue(report.isValid, "DAG 静态校验存在错误：\(report.errors)")
        XCTAssertEqual(report.errors.count, 0)
        XCTAssertEqual(report.warnings.count, 0, "DAG 静态校验存在警告：\(report.warnings)")
    }

    // MARK: - 38.2.4 Official historical_roster_v1.lgcp Exact 12 Scenarios & Leaders

    func testOfficialHistoricalRosterLGCPExact12ScenariosAndKeyLeaders() {
        let url = ContentPackRuntime.resolvePackURL(named: "historical_roster_v1.lgcp")
        XCTAssertNotNil(url, "必须能够自动定位 historical_roster_v1.lgcp")

        let all = HistoricalRoster.scenarios
        XCTAssertEqual(all.count, 38, "必须包含全部 38 部官方与扩展历史剧本名录")
        let totalNations = all.values.reduce(0) { $0 + $1.count }
        XCTAssertEqual(totalNations, 537)

        XCTAssertEqual(all["zhanguo_260bce"]?.count, 10)
        XCTAssertEqual(all["sengoku_1560"]?.count, 24)
        XCTAssertEqual(all["ww2_europe_1939"]?.count, 27)
        XCTAssertEqual(all["ww2_eve_1936"]?.count, 28)
        XCTAssertEqual(all["coldwar_1950"]?.count, 28)
        XCTAssertEqual(all["rome_218bce"]?.count, 10)
        XCTAssertEqual(all["jiawu_1894"]?.count, 7)
        XCTAssertEqual(all["cuban_1962"]?.count, 14)

        // 核对跨时代关键史实人物与 1936 衍生覆写无损一致
        XCTAssertEqual(HistoricalRoster.nationRoster(scenarioId: "zhanguo_260bce", nationIndex: 0)?.founder.name, "嬴稷")
        XCTAssertEqual(HistoricalRoster.nationRoster(scenarioId: "sengoku_1560", nationIndex: 0)?.founder.name, "织田信长")
        XCTAssertEqual(HistoricalRoster.nationRoster(scenarioId: "ww2_eve_1936", nationIndex: 0)?.power.startingArmies, 15)
        XCTAssertEqual(HistoricalRoster.nationRoster(scenarioId: "ww2_eve_1936", nationIndex: 2)?.notables.first?.name, "斯坦利·鲍德温")
        XCTAssertEqual(HistoricalRoster.nationRoster(scenarioId: "ww2_eve_1936", nationIndex: 3)?.founder.name, "阿尔贝·勒布伦")
        XCTAssertEqual(HistoricalRoster.nationRoster(scenarioId: "ww2_eve_1936", nationIndex: 6)?.founder.name, "尼塞托·阿尔卡拉-萨莫拉")
        XCTAssertEqual(HistoricalRoster.nationRoster(scenarioId: "ww2_eve_1936", nationIndex: 15)?.founder.name, "穆斯塔法·凯末尔")
        XCTAssertEqual(HistoricalRoster.nationRoster(scenarioId: "ww2_eve_1936", nationIndex: 23)?.founder.name, "库尔特·许士尼格")
        XCTAssertEqual(HistoricalRoster.nationRoster(scenarioId: "ww2_eve_1936", nationIndex: 24)?.founder.name, "爱德华·贝奈斯")
        XCTAssertEqual(HistoricalRoster.nationRoster(scenarioId: "coldwar_1950", nationIndex: 7)?.founder.name, "贾瓦哈拉尔·尼赫鲁")
        XCTAssertEqual(HistoricalRoster.nationRoster(scenarioId: "coldwar_1950", nationIndex: 8)?.fixedEraName, "昭和")
    }

    // MARK: - 38.2.5 Unified Player Mod .lgcp Install & Service RPC

    func testUnifiedPlayerModLGCPInstallAndReset() throws {
        defer { ContentPackRuntime.resetModPacks() }

        let modEventPack = HistoricalEvents.ExternalEventPack(
            packVersion: 1,
            packId: "player_mod_test_383",
            events: [
                HistoricalEvents.ExternalEventRule(
                    id: "mod_383_custom_treaty",
                    scenarioIds: ["zhanguo_260bce"],
                    triggerYear: -258,
                    triggerMonth: 6,
                    minDay: 30,
                    title: "玩家模组测试盟约",
                    headline: "工坊 LGCP 内容包热加载验证",
                    dateLabel: "前258年夏",
                    body: "验证官方与玩家 Mod 共享同一套 LGCP 二进制内容包引擎。",
                    effectSummary: "秦国国库小幅充实",
                    illustration: "diplomacy",
                    actorSpecId: "qin",
                    targetSpecId: "zhao",
                    choices: [
                        HistoricalEvents.Choice(title: "接受模组事件", subtitle: "史实", isHistorical: true, effectCode: "gold:qin:200")
                    ],
                    requiresEvent: nil,
                    forbidsEvent: nil,
                    requireAtWar: nil,
                    requireAtPeace: nil,
                    minPowerRatio: nil,
                    maxTargetControlRatio: nil,
                    conditions: [.init(type: "nationAlive", specId: "qin")],
                    obsoleteIf: nil,
                    maxYear: -245,
                    allowDeadTarget: nil
                )
            ]
        )
        let evJSON = try JSONEncoder().encode(modEventPack)
        let evLGCP = ContentPackRuntime.encodePack(kind: "events", packId: "player_mod_test_383", jsonData: evJSON, compress: true)

        let svc = EngineService()
        let rpcReply = svc.handle("installContentPack", [:], payload: evLGCP)
        XCTAssertTrue(rpcReply.ok, "installContentPack RPC 应成功载入合法 LGCP 模组包: \(rpcReply.reason)")
        XCTAssertNotNil(HistoricalEvents.eventById["mod_383_custom_treaty"])
        XCTAssertEqual(HistoricalEvents.allEvents.count, 891)

        let statsReply = svc.handle("contentPackStats", [:], payload: nil)
        XCTAssertTrue(statsReply.ok)
        let stats = try JSONDecoder().decode(ContentPackRuntime.RuntimeStats.self, from: statsReply.data ?? Data())
        XCTAssertEqual(stats.installedMods.count, 1)
        XCTAssertEqual(stats.installedMods.first?.packId, "player_mod_test_383")

        ContentPackRuntime.resetModPacks()
        XCTAssertNil(HistoricalEvents.eventById["mod_383_custom_treaty"])
        XCTAssertEqual(HistoricalEvents.allEvents.count, 890)
    }

    // MARK: - 38.3.0 Protocol Alignment

    func testEngineProtocolVersionV383() {
        XCTAssertGreaterThanOrEqual(EngineProtocolVersion.protocolRevision, 40)
        XCTAssertGreaterThanOrEqual(EngineProtocolVersion.serverEngineBuild, 255)
        XCTAssertTrue(EngineProtocolVersion.serverVersionTag.hasPrefix("lieguoji-server/v38."))
    }

    func testTerrainRecipeAndModifierModPackLGCPRoundTripAndTamperRejection() throws {
        defer { ContentPackRuntime.resetModPacks() }

        let recipe = try XCTUnwrap(TerrainRecipePack.builtInPresets.first)
        let recipeData = try recipe.encodeLGCP(compress: true)
        let installRecipe = ContentPackRuntime.installModPack(recipeData)
        XCTAssertTrue(installRecipe.ok, installRecipe.reason)
        XCTAssertEqual(installRecipe.info?.kind, TerrainRecipePack.lgcpKind)
        XCTAssertEqual(ContentPackRuntime.installedTerrainRecipes().count, 1)
        ContentPackRuntime.setActiveTerrainRecipe(recipe)
        XCTAssertEqual(ContentPackRuntime.activeTerrainRecipe()?.packId, recipe.packId)

        // 1-bit tamper rejection
        var tampered = recipeData
        tampered[tampered.count - 4] ^= 0x01
        let badRes = ContentPackRuntime.installModPack(tampered)
        XCTAssertFalse(badRes.ok, "篡改后的地形配方包必须被 SHA-256 拒绝")

        let modPack = try XCTUnwrap(ModifierModPack.builtInPresets.last)
        let modData = try modPack.encodeLGCP(compress: true)
        let installMod = ContentPackRuntime.installModPack(modData)
        XCTAssertTrue(installMod.ok, installMod.reason)
        XCTAssertEqual(installMod.info?.kind, ModifierModPack.lgcpKind)
        XCTAssertEqual(ContentPackRuntime.installedModifierPacks().first?.packId, modPack.packId)
    }

    func testNationalSpirits28DimBackwardCompatDecodeAndBreakdown() throws {
        // 旧版 15 维 JSON（不含 v38.8.0 新增 13 字段）必须平滑解码为中性默认值
        let legacyJSON = """
        {
          "id": "legacy_test_spirit",
          "name": "旧版国情测试",
          "badge": "旧",
          "category": "economy",
          "isNegative": false,
          "description": "兼容旧存档与旧工坊包",
          "attackPct": 12,
          "icMult": 1.15
        }
        """
        let decoded = try JSONDecoder().decode(NationalSpirits.Spec.self, from: Data(legacyJSON.utf8))
        XCTAssertEqual(decoded.attackPct, 12)
        XCTAssertEqual(decoded.icMult, 1.15)
        XCTAssertEqual(decoded.tradeIncomeMult, 1.0)
        XCTAssertEqual(decoded.garrisonDefensePct, 0)
        XCTAssertEqual(decoded.unrestDelta, 0)
        XCTAssertEqual(decoded.attritionMult, 1.0)
        XCTAssertEqual(decoded.mobilizationSpeedMult, 1.0)

        let r = JS.object()
        r.world = JS.object()
        r.world.day = JS(1)
        r.regimes = JS.object()
        r.regimes.enabled = JS(true)
        let prevEnabled = UnitKinds.enabled
        UnitKinds.enabled = true
        defer {
            UnitKinds.enabled = prevEnabled
            NationalSpirits.clearCache()
        }

        let spA = NationalSpirits.Spec(
            id: "test_28_a", name: "海贸兴邦", badge: "贸", category: .economy,
            description: "测试商贸与动员", tradeIncomeMult: 1.25, diplomacyWeightPct: 20, garrisonDefensePct: 12,
            mobilizationSpeedMult: 1.20, unrestDelta: -4, buildCostMult: 0.85, spyDefensePct: 24, coreCostMult: 0.80
        )
        let spB = NationalSpirits.Spec(
            id: "test_28_b", name: "坚壁清野", badge: "壁", category: .military,
            description: "测试驻防叠加与非战损耗", garrisonDefensePct: 8, attritionMult: 0.80
        )
        NationalSpirits.registerCustomSpec(r, spec: spA)
        NationalSpirits.registerCustomSpec(r, spec: spB)
        NationalSpirits.grant(r, nationId: "n0", spiritId: "test_28_a")
        NationalSpirits.grant(r, nationId: "n0", spiritId: "test_28_b")

        let snap = NationalSpirits.snapshot(r, nationId: "n0")
        XCTAssertEqual(snap.aggregate.tradeIncomeMult, 1.25, accuracy: 0.001)
        XCTAssertEqual(snap.aggregate.garrisonDefensePct, 20.0, accuracy: 0.001)
        XCTAssertEqual(snap.aggregate.mobilizationSpeedMult, 1.20, accuracy: 0.001)
        XCTAssertEqual(snap.aggregate.unrestDelta, -4.0, accuracy: 0.001)
        XCTAssertEqual(snap.aggregate.attritionMult, 0.80, accuracy: 0.001)
        XCTAssertEqual(snap.aggregate.diplomacyWeightPct, 20.0, accuracy: 0.001)
        XCTAssertEqual(snap.aggregate.buildCostMult, 0.85, accuracy: 0.001)
        XCTAssertEqual(snap.aggregate.spyDefensePct, 24.0, accuracy: 0.001)
        XCTAssertEqual(snap.aggregate.coreCostMult, 0.80, accuracy: 0.001)

        let breakdown = try XCTUnwrap(snap.breakdown)
        let garrisonRow = try XCTUnwrap(breakdown.first(where: { $0.id == "garrison" }))
        XCTAssertEqual(garrisonRow.contributions.count, 2)
        XCTAssertEqual(garrisonRow.totalText, "+20%")
    }

    func testHistoricalHeadOfGovHandoffAndZeroSelfCollisionAcrossScenarios() {
        // 1. 校验全部 24 部官方剧本不存在「元首与政府首脑同名」或越界倍率
        var hogCount = 0
        var scaledCount = 0
        for sc in HistoricalScenarios.allScenarios {
            for n in sc.nations {
                if let hog = n.headOfGovernment, !hog.isEmpty {
                    hogCount += 1
                    XCTAssertNotEqual(hog, n.rulerName, "\(sc.id)/\(n.id) 元首与政府首脑撞名：\(hog)")
                }
                if let ps = n.historicalPopScale {
                    scaledCount += 1
                    XCTAssertTrue((0.4...2.5).contains(ps), "\(sc.id)/\(n.id) 人口倍率越界：\(ps)")
                }
                if let ascl = n.historicalArmyScale {
                    scaledCount += 1
                    XCTAssertTrue((0.5...2.0).contains(ascl), "\(sc.id)/\(n.id) 军力倍率越界：\(ascl)")
                }
            }
        }
        XCTAssertGreaterThanOrEqual(hogCount, 24)
        XCTAssertGreaterThanOrEqual(scaledCount, 8)

        // 2. 校验开局命中、同名屏蔽、换君自动交接与朝代序数 > 1 自动失效
        let r = JS.object()
        r.regimes = JS.object()
        let book = JS.object()
        let row = JS.object()
        row.name = JS("周恩来")
        row.title = JS("政务院总理")
        row.leaderId = JS(101)
        book["n0"] = row
        r.regimes.historicalHeadOfGov = book
        r.chronicle = JS.object()
        r.chronicle.leaders = JS.object()
        let reign1 = JS.object()
        reign1.order = JS(1)
        r.chronicle.leaders["n0"] = .array([reign1])

        let active = Regimes.activeHistoricalHeadOfGov(r, nationId: "n0", currentLeaderId: 101, currentRulerName: "毛泽东")
        XCTAssertEqual(active?.name, "周恩来")
        XCTAssertEqual(active?.title, "政务院总理")
        XCTAssertNil(Regimes.activeHistoricalHeadOfGov(r, nationId: "n0", currentLeaderId: 101, currentRulerName: "周恩来"))
        XCTAssertNil(Regimes.activeHistoricalHeadOfGov(r, nationId: "n0", currentLeaderId: 202, currentRulerName: "继任者"))
        let reign2 = JS.object()
        reign2.order = JS(2)
        r.chronicle.leaders["n0"] = .array([reign1, reign2])
        XCTAssertNil(Regimes.activeHistoricalHeadOfGov(r, nationId: "n0", currentLeaderId: 101, currentRulerName: "毛泽东"))
    }
}
