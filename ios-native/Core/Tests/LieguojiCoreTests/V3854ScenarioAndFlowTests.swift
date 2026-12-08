import XCTest
import Foundation
@testable import LieguojiCore

/// v38.5.4（Build 261）核心回归与实证验收测试：
/// 1. 九一八事变 (`china_1931`) 事件时间线严格单调递增、去重互斥且全库 0 Error / 0 Warning；
/// 2. 淞沪会战 (`songhu_1937`) + 杭州湾金山卫登陆 (`chongqing_factory_move_1937`) 真实触发双边大调兵（含战役目标锁定）与海外军港渡海强袭，上海战区经实打激战可被日军攻占；
/// 3. 史实自动模式 (`eventControl = "historical"`) 即使涉及玩家操控国家也绝不强弹强停（`hasBlockingPendingEvent == false`）；
/// 4. 近现代史实剧本 (`rebelMode = "historical"`) 战时占领地与日常推进绝不凭空刷出无关杂牌起义国；
/// 5. 全剧本命名与势力范围修复核验（清零「青宁甘省政/莱城/傀儡皇帝/西域都尉/XX政权」，关岛、弘光帝、郑芝龙、英属香港不吞广东）。
final class V3854ScenarioAndFlowTests: XCTestCase {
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

    private func launchScenario(_ id: String, seed: String, eventControl: String = "historical") throws -> NativeEngine {
        guard let sc = HistoricalScenarios.scenario(id: id) else {
            throw NSError(domain: "V3854ScenarioAndFlowTests", code: 1, userInfo: [NSLocalizedDescriptionKey: "Missing scenario \(id)"])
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
        opt.eventControl = eventControl
        let built = try NativeCreation.generate(opt, inputs: inputs, worldId: "v3854-\(id)", runId: "run-v3854-\(id)")
        let engine = try NativeEngine(world: Data(built.json.utf8))
        engine.enableAppRules()
        return engine
    }

    // MARK: - 1. 九一八事件链时间线校准与去重互斥校验

    func testChina1931TimelineMonotonicAndDeduplicated() throws {
        let report = HistoricalEvents.validateCatalog()
        XCTAssertTrue(report.isValid, "事件库校验不应存在任何错误：\(report.errors)")
        XCTAssertEqual(report.warnings.count, 0, "事件库校验不应存在任何警告：\(report.warnings)")

        let byId = Dictionary(uniqueKeysWithValues: HistoricalEvents.allEvents.map { ($0.id, $0) })
        let mukden = try XCTUnwrap(byId["mukden_1931"])
        let greatWall = try XCTUnwrap(byId["great_wall_1933"])
        let marcoPolo = try XCTUnwrap(byId["marco_polo_1937"])
        let songhu = try XCTUnwrap(byId["songhu_1937"])
        let jinshanwei = try XCTUnwrap(byId["chongqing_factory_move_1937"])

        XCTAssertEqual(mukden.triggerYear, 1931)
        XCTAssertEqual(greatWall.triggerYear, 1933)
        XCTAssertEqual(greatWall.triggerMonth, 3)
        XCTAssertEqual(marcoPolo.triggerYear, 1937, "七七事变触发年份必须归位 1937，不得倒挂到 1933")
        XCTAssertEqual(marcoPolo.triggerMonth, 7)
        XCTAssertEqual(songhu.triggerYear, 1937, "淞沪会战触发年份必须归位 1937，不得倒挂到 1933")
        XCTAssertEqual(songhu.triggerMonth, 8)
        XCTAssertEqual(songhu.requiresEvent, "marco_polo_1937")
        XCTAssertEqual(jinshanwei.requiresEvent, "songhu_1937")
        XCTAssertTrue(songhu.choices[0].effectCode.contains("mobilize_front:roc:"), "淞沪会战必须触发国军真实跨省大调兵")
        XCTAssertTrue(jinshanwei.choices[0].effectCode.contains("amphibious_assault:japan:roc:杭州/上海:"), "金山卫侧翼登陆必须通过两栖登陆算子发起")

        // 核验双胞胎事件已配置 forbidsEvent 互斥
        XCTAssertEqual(byId["tanggu_truce_1933"]?.forbidsEvent, "v181_tanggu_truce_1933")
        XCTAssertEqual(byId["suiyuan_1936"]?.forbidsEvent, "bailingmiao_1936")
        XCTAssertEqual(byId["nanjing_chongqing_relocation_1937"]?.forbidsEvent, "v181_nanjing_chongqing_1937")
        XCTAssertEqual(byId["changsha_1939_china31"]?.forbidsEvent, "v181_changsha_furnace_1939")
        XCTAssertEqual(byId["hundred_regiments_1940"]?.forbidsEvent, "v181_hundred_regiments_1940")
        XCTAssertEqual(byId["xuefeng_1945"]?.forbidsEvent, "v181_xuefeng_victory_1945")
    }

    // MARK: - 2. 淞沪会战：真实跨省调兵 + 两波跨海登陆 + 战役目标锁定与实战推进

    func testSonghu1937TriggersRealMobilizationAndAmphibiousCampaignOrders() throws {
        defer { cleanup() }
        let engine = try launchScenario("china_1931", seed: "v3854-songhu-real")
        let r = engine.run

        let jpnId = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "japan"))
        let rocId = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "roc"))
        let shanghaiProv = try XCTUnwrap(HistoricalEvents.locateProvinceByHint(r, nationId: rocId, cityHint: "上海", allowAnyController: true))
        let shanghaiPid = shanghaiProv.id.asString

        // 触发七七事变 -> 淞沪会战 -> 杭州湾金山卫登陆
        let byId = Dictionary(uniqueKeysWithValues: HistoricalEvents.allEvents.map { ($0.id, $0) })
        func fireHistorical(_ evId: String) throws {
            let ev = try XCTUnwrap(byId[evId])
            let pending = JS.object()
            pending.id = JS(ev.id); pending.title = JS(ev.title); pending.firedDay = r.world.day.clone(); pending.resolved = JS(false)
            pending.choices = .array(ev.choices.map { c in
                let o = JS.object()
                o.title = JS(c.title); o.subtitle = JS(c.subtitle); o.isHistorical = JS(c.isHistorical); o.effectCode = JS(c.effectCode)
                return o
            })
            r.regimes.pendingEvent = pending
            r.regimes.firedEvents[ev.id] = r.world.day.clone()
            let res = HistoricalEvents.resolveChoice(r, eventId: ev.id, choiceIndex: 0)
            XCTAssertTrue(res.ok, "结算事件 \(evId) 失败：\(res.reason)")
        }

        try fireHistorical("marco_polo_1937")
        try fireHistorical("songhu_1937")

        // 1) 验证中日双方均登记了真实战役调兵与两栖登录锁定（r.regimes.campaignOrders）
        XCTAssertFalse(r.regimes.campaignOrders.isNull, "淞沪会战爆发后必须登记真实战役调兵锁定")
        let orderKeys = r.regimes.campaignOrders.objectKeys
        XCTAssertGreaterThanOrEqual(orderKeys.count, 3, "淞沪会战必须同时调动日军渡海突击军与国军跨省驰援主力，实际=\(orderKeys.count)")

        var jpnAmpOrders = 0
        var cnReinforceOrders = 0
        for aid in orderKeys {
            let camp = r.regimes.campaignOrders[aid]
            if camp.amphibious.isTruthy { jpnAmpOrders += 1 }
            if camp.role.optionalString == "reinforce" { cnReinforceOrders += 1 }
        }
        XCTAssertGreaterThanOrEqual(jpnAmpOrders, 2, "淞沪会战必须派出两路日军跨海登陆突击集群")
        XCTAssertGreaterThanOrEqual(cnReinforceOrders, 1, "淞沪会战必须触发国军/川桂跨省实兵驰援调动")

        // 2) 验证日军两栖登陆军均处于实际行军状态（未因海运运力满额或同陆块寻路而静默拒单停摆！）
        let movingJpnAmp = r.world.armies.asArray.filter { a in
            let aid = a.id.asString
            guard a.nationId.optionalString == jpnId,
                  !r.regimes.campaignOrders[aid].isNull,
                  r.regimes.campaignOrders[aid].amphibious.isTruthy else { return false }
            let st = r.armyPositions.records[aid].status.optionalString ?? ""
            return st == "moving"
        }
        XCTAssertGreaterThanOrEqual(movingJpnAmp.count, 2, "日军两栖登陆集群必须真正启航渡海行军，不得在出发港静默丢单发呆")

        // 3) 推进 30 日后再触发第二波金山卫登陆，继续推进并验证上海战区真实交战与易手能力
        engine.advance(days: 30)
        try fireHistorical("chongqing_factory_move_1937")
        var shanghaiCapturedOrContested = false
        for _ in 0..<18 {
            engine.advance(days: 5)
            if shanghaiProv.controller.optionalString == jpnId {
                shanghaiCapturedOrContested = true
                break
            }
            let jpnInShanghai = r.world.armies.asArray.contains {
                $0.nationId.optionalString == jpnId && $0.status.asString != "destroyed" && $0.provinceId.optionalString == shanghaiPid
            }
            if jpnInShanghai { shanghaiCapturedOrContested = true }
        }
        XCTAssertTrue(shanghaiCapturedOrContested, "淞沪会战两波登陆后，日军必须真实渡海抵沪激战或攻占上海")
    }

    // MARK: - 3. 史实自动模式绝不因涉及玩家国而强弹强停

    func testHistoricalControlModeNeverBlocksEvenWhenInvolvingPlayer() throws {
        defer { cleanup() }
        let engine = try launchScenario("china_1931", seed: "v3854-no-pause", eventControl: "historical")
        let r = engine.run
        let rocId = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "roc"))
        let jpnId = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "japan"))
        r.regimes.playerNationId = JS(jpnId)

        // 推进 12 天（必触发 mukden_1931，且直接涉及玩家操控国 japan）
        engine.advance(days: 12)
        XCTAssertFalse(r.regimes.firedEvents["mukden_1931"].isNull, "九一八事变应在开局第 5 日后按期触发")
        XCTAssertFalse(HistoricalEvents.hasBlockingPendingEvent(r), "史实自动模式下即使涉及玩家国家，也绝不得锁死停表等待弹窗")

        // 切到玩家操控国府，同样验证切回史实自动时不会卡住挂起弹窗
        r.regimes.playerNationId = JS(rocId)
        _ = HistoricalEvents.setEventControl(r, mode: "decide")
        let mock = JS.object()
        mock.id = JS("v3854_mock_pending"); mock.title = JS("测试事件"); mock.firedDay = r.world.day.clone(); mock.resolved = JS(false)
        let ch = JS.object(); ch.title = JS("史实"); ch.subtitle = JS(""); ch.isHistorical = JS(true); ch.effectCode = JS("ack")
        mock.choices = .array([ch])
        r.regimes.pendingEvent = mock
        XCTAssertTrue(HistoricalEvents.hasBlockingPendingEvent(r))
        _ = HistoricalEvents.setEventControl(r, mode: "historical")
        XCTAssertFalse(HistoricalEvents.hasBlockingPendingEvent(r), "切换为史实自动时应立刻解除旧挂起事件，避免卡死停表")
    }

    // MARK: - 4. 近现代史实剧本严控无关起义军与杂牌政权

    func testModernHistoricalScenarioBlocksUnrelatedRebels() throws {
        defer { cleanup() }
        let engine = try launchScenario("china_1931", seed: "v3854-no-rebels")
        let r = engine.run
        let jpnId = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "japan"))
        let neId = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "northeast"))

        // 模拟日军占领东北非核心州，尝试触发常规叛乱必须被抑制（绝不凭空生出杂牌独立国）
        if let p = r.world.provinces.asArray.first(where: { $0.controller.optionalString == neId }) {
            p.controller = JS(jpnId)
            p.legalOwner = JS(neId)
            let beforeNations = r.world.nations.length
            let rebelled = Rebellion.tryRebel(r, p.id.asString, force: false)
            XCTAssertFalse(rebelled, "近现代史实剧本战时占领地绝不得随机裂出无关杂牌起义国")
            XCTAssertEqual(r.world.nations.length, beforeNations)
        }
    }

    // MARK: - 5. 全剧本命名与疆域修正核验

    func testScenarioNamingAndTerritoryCorrections() throws {
        defer { cleanup() }
        let c31 = try XCTUnwrap(HistoricalScenarios.scenario(id: "china_1931"))
        XCTAssertEqual(c31.nations.first(where: { $0.id == "ma_clique" })?.name, "甘宁青马氏")
        XCTAssertFalse(c31.nations.first(where: { $0.id == "uk_india" })?.anchors.contains(where: { $0.provinceName == "加德满都" }) ?? true)
        XCTAssertTrue(c31.nations.first(where: { $0.id == "guangxi" })?.anchors.contains(where: { $0.provinceName == "广州" }) ?? false)

        let a41 = try XCTUnwrap(HistoricalScenarios.scenario(id: "ww2_asia_1941"))
        XCTAssertEqual(a41.nations.first(where: { $0.id == "usa_pacific" })?.capitalName, "关岛")
        XCTAssertEqual(a41.nations.first(where: { $0.id == "uk_burma" })?.name, "英属印缅")
        XCTAssertEqual(a41.nations.first(where: { $0.id == "manchukuo" })?.rulerTitle, "康德皇帝")

        let mq = try XCTUnwrap(HistoricalScenarios.scenario(id: "ming_qing_1644"))
        XCTAssertEqual(mq.nations.first(where: { $0.id == "nanming" })?.rulerName, "朱由崧")
        XCTAssertEqual(mq.nations.first(where: { $0.id == "zheng_fleet" })?.rulerName, "郑芝龙")

        let hw = try XCTUnwrap(HistoricalScenarios.scenario(id: "hanwu_133bce"))
        XCTAssertNotEqual(hw.nations.first(where: { $0.id == "xiyu_133" })?.rulerName, "西域都尉")

        let bf = try XCTUnwrap(HistoricalScenarios.scenario(id: "beifa_1927"))
        for n in bf.nations {
            XCTAssertFalse(n.name.hasSuffix("政权"), "北伐剧本不应再出现「\(n.name)」之类生硬称谓")
        }

        // 解放战争英属香港不吞广东
        let eng46 = try launchScenario("liberation_1946", seed: "v3854-hk46")
        let r46 = eng46.run
        let hkId = try XCTUnwrap(HistoricalEvents.nationId(r46, specId: "uk_1946"))
        let hkProvs = r46.world.provinces.asArray.filter { $0.controller.optionalString == hkId }
        XCTAssertLessThanOrEqual(hkProvs.count, 3, "1946 解放战争英属香港不得越界吞并大片广东，实际=\(hkProvs.count)州")
        let badEuropeanHK: Set<String> = ["伦敦", "都柏林", "尼科西亚", "曼彻斯特", "利物浦", "贝尔法斯特", "爱丁堡", "伯明翰"]
        for prov in hkProvs {
            let nm = prov.name.optionalString ?? ""
            XCTAssertFalse(badEuropeanHK.contains(nm), "v38.9.5: uk_1946 英属香港不得错配英伦/塞浦路斯地名，实际=\(nm)")
        }
        // v38.9.5：核验清理核心缓存时关系索引同步安全重置
        Wars.clearCoreCache()
        _ = Wars.relation(r46, hkId, hkId)
    }
}
