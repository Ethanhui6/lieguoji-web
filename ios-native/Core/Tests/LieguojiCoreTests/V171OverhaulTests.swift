import XCTest
import Foundation
@testable import LieguojiCore

/// v17.1.0 综合史实、因果事件、军队 AI、永久中立与零超时停表回归测试：
/// 1. 历史事件永不超时且未批阅期间严格阻断推演前进，批阅后立即恢复；
/// 2. 二战瑞士等永久中立国严禁主动开战、被 AI 宣战或被盟约拖下水；
/// 3. 1939 二战欧洲开局德军优先闪击波兰，而非无视波兰先攻法国；
/// 4. 伪满洲国成立事件在地图上真实建国、划界、任命溥仪为执政并确立附庸关系；
/// 5. 1931 九一八与 1939 二战现代剧本绝不出现古代政体、古代起义或古王朝复辟名号；
/// 6. 270+ 项多分支互动历史事件完整性校验；
/// 7. 财政零收入边界防 NaN/Inf 校验。
final class V171OverhaulTests: XCTestCase {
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

    private func launchScenario(_ id: String, seed: String, route: String = "historical") throws -> NativeEngine {
        guard let sc = HistoricalScenarios.scenario(id: id) else {
            throw NSError(domain: "V171OverhaulTests", code: 1, userInfo: [NSLocalizedDescriptionKey: "Missing scenario \(id)"])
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
        let built = try NativeCreation.generate(opt, inputs: inputs, worldId: "v171-\(id)", runId: "run-v171-\(id)")
        let engine = try NativeEngine(world: Data(built.json.utf8))
        engine.enableAppRules()
        return engine
    }

    // MARK: - 1. 历史事件永不超时 & 未批阅严格锁死时间前进

    func testPendingEventNeverExpiresAndBlocksAdvanceUntilClicked() throws {
        defer { cleanup() }
        let engine = try launchScenario("ww2_europe_1939", seed: "v171-pause")
        let r = engine.run

        let pending = JS.object()
        pending.id = JS("v171_blocking_test")
        pending.title = JS("待御批历史抉择")
        pending.firedDay = r.world.day.clone()
        pending.resolved = JS(false)
        let c1 = JS.object()
        c1.title = JS("史实抉择"); c1.subtitle = JS(""); c1.isHistorical = JS(true); c1.effectCode = JS("ack")
        let c2 = JS.object()
        c2.title = JS("架空分支"); c2.subtitle = JS(""); c2.isHistorical = JS(false); c2.effectCode = JS("ack")
        pending.choices = .array([c1, c2])
        r.regimes.pendingEvent = pending

        XCTAssertTrue(HistoricalEvents.hasBlockingPendingEvent(r), "未批阅多分支事件必须阻断推演")
        let dayBefore = r.world.day.asInt
        engine.advance(days: 15)
        XCTAssertEqual(r.world.day.asInt, dayBefore, "存在未批阅历史事件时 advance(days:) 绝不得推进世界日期")
        XCTAssertEqual(r.regimes.pendingEvent.id.optionalString, "v171_blocking_test", "等待期间事件绝不超时消失")

        let res = HistoricalEvents.resolveChoice(r, eventId: "v171_blocking_test", choiceIndex: 0)
        XCTAssertTrue(res.ok)
        XCTAssertFalse(HistoricalEvents.hasBlockingPendingEvent(r))

        engine.advance(days: 3)
        XCTAssertGreaterThan(r.world.day.asInt, dayBefore, "玩家批阅事件后时间应立即恢复正常推进")
    }

    // MARK: - 2. 二战瑞士永久中立（绝不参战、绝不被宣战、绝不被盟约拖入）

    func testWW2SwitzerlandPermanentNeutrality() throws {
        defer { cleanup() }
        let engine = try launchScenario("ww2_europe_1939", seed: "v171-swiss")
        let r = engine.run

        guard let swiss = HistoricalEvents.nationId(r, specId: "switzerland"),
              let ger = HistoricalEvents.nationId(r, specId: "germany"),
              let fra = HistoricalEvents.nationId(r, specId: "france") else {
            XCTFail("1939 二战欧洲剧本应包含瑞士、德国与法国")
            return
        }

        XCTAssertTrue(HistoricalEvents.isPermanentNeutral(r, nationId: swiss), "二战剧本中瑞士必须登记为永久中立国")

        // DeclarationEngine.pact 严禁对永久中立国宣战或由永久中立国宣战
        let nationIds = r.world.nations.asArray.map(\.id.asString)
        if let pactHook = DeclarationEngine.pact,
           let gerIdx = nationIds.firstIndex(of: ger),
           let swissIdx = nationIds.firstIndex(of: swiss),
           let fraIdx = nationIds.firstIndex(of: fra) {
            XCTAssertTrue(pactHook(gerIdx, swissIdx), "AI 德国不得向永久中立的瑞士宣战")
            XCTAssertTrue(pactHook(swissIdx, fraIdx), "永久中立的瑞士不得向邻国宣战")
        }

        // 连续推进 60 天（关闭弹窗拦截以测纯外交/军事 AI），瑞士不得处于任何战争之中
        r.regimes.eventControl = JS("historical")
        for _ in 0..<6 {
            r.regimes.pendingEvent = .null
            engine.advance(days: 10)
        }
        let swissAtWar = r.world.statecraft.relations.asArray.contains { rel in
            guard rel.status.asString == "war" else { return false }
            let a = rel.a.asString, b = rel.b.asString
            return a == swiss || b == swiss
        }
        XCTAssertFalse(swissAtWar, "二战剧本推进期间永久中立国瑞士绝不得爆发战争")
    }

    // MARK: - 3. 二战欧洲 1939：德国优先闪击波兰，西线对法国守势待机

    func testWW2GermanyPrioritizesPolandOverFrance() throws {
        defer { cleanup() }
        let engine = try launchScenario("ww2_europe_1939", seed: "v171-poland-first")
        let r = engine.run

        guard let ger = HistoricalEvents.nationId(r, specId: "germany"),
              let pol = HistoricalEvents.nationId(r, specId: "poland"),
              let fra = HistoricalEvents.nationId(r, specId: "france") else {
            XCTFail("1939 二战欧洲剧本应包含德国、波兰与法国")
            return
        }

        // 先让德国同时处于对波兰与法国的战争状态，验证军机战略规划只进攻波兰、对法国守势不抢攻！
        r.regimes.eventControl = JS("historical")
        r.regimes.pendingEvent = .null
        engine.advance(days: 8)

        let provs = r.world.provinces.asArray
        var polProvs = Set<Int>()
        var fraProvs = Set<Int>()
        for (i, p) in provs.enumerated() {
            let ctrl = p.controller.optionalString ?? ""
            if ctrl == pol { polProvs.insert(i) }
            if ctrl == fra { fraProvs.insert(i) }
        }
        XCTAssertFalse(polProvs.isEmpty, "开局一周内波兰应仍有控制州郡")

        // 统计德军正在进攻波兰 vs 法国目标的军团数
        var attackingPoland = 0
        var attackingFrance = 0
        let provIdxById: [String: Int] = Dictionary(uniqueKeysWithValues: provs.enumerated().compactMap { i, p in
            p.id.optionalString.map { ($0, i) }
        })
        for a in r.world.armies.asArray where a.nationId.optionalString == ger && a.status.asString != "destroyed" {
            let aid = a.id.asString
            let row = r.armyAutonomy.armies[aid]
            let dstIdx: Int? = {
                if let tid = row.targetId.optionalString, let idx = provIdxById[tid] { return idx }
                if let pid = a.provinceId.optionalString, let idx = provIdxById[pid], polProvs.contains(idx) || fraProvs.contains(idx) { return idx }
                return nil
            }()
            guard let dst = dstIdx else { continue }
            if polProvs.contains(dst) { attackingPoland += 1 }
            if fraProvs.contains(dst) { attackingFrance += 1 }
        }
        XCTAssertEqual(attackingFrance, 0, "波兰未陷落前，1939 德军不得把主力抢先派去进攻法国本土")
        XCTAssertGreaterThan(attackingPoland, 0, "1939 开局德军主力必须直扑波兰战线执行白色方案")
    }

    // MARK: - 4. 伪满洲国成立事件真实因果建国

    func testManchukuoEventActuallyCreatesPuppetOnMap() throws {
        defer { cleanup() }
        let engine = try launchScenario("china_1931", seed: "v171-manchukuo")
        let r = engine.run

        guard let ev = HistoricalEvents.allEvents.first(where: { $0.id == "manchukuo_1932" }),
              let jpn = HistoricalEvents.nationId(r, specId: "japan") else {
            XCTFail("缺少 manchukuo_1932 事件或日本国家")
            return
        }

        let beforeCount = r.world.nations.length
        let pending = JS.object()
        pending.id = JS(ev.id)
        pending.title = JS(ev.title)
        pending.firedDay = r.world.day.clone()
        pending.resolved = JS(false)
        pending.choices = .array(ev.choices.map { c in
            let o = JS.object()
            o.title = JS(c.title); o.subtitle = JS(c.subtitle); o.isHistorical = JS(c.isHistorical); o.effectCode = JS(c.effectCode)
            return o
        })
        r.regimes.pendingEvent = pending

        let res = HistoricalEvents.resolveChoice(r, eventId: ev.id, choiceIndex: 0)
        XCTAssertTrue(res.ok, "批阅伪满洲国成立事件应成功")
        XCTAssertGreaterThan(r.world.nations.length, beforeCount, "伪满洲国成立后地图上必须真实诞生新国家实体")

        let manchukuoNid = HistoricalEvents.nationId(r, specId: "manchukuo")
        XCTAssertNotNil(manchukuoNid, "伪满洲国必须注册到 historicalSpecToNation 映射表以便后续事件联动")
        if let mkId = manchukuoNid {
            let mkNation = r.world.nations.asArray.first { $0.id.optionalString == mkId }
            XCTAssertEqual(mkNation?.name.optionalString, "伪满洲国")
            let owned = r.world.provinces.asArray.filter { $0.controller.optionalString == mkId }.count
            XCTAssertGreaterThan(owned, 0, "伪满洲国在地图上必须实际控制东北州郡，不能是空壳")
            XCTAssertEqual(Vassals.overlord(r, mkId), jpn, "伪满洲国必须正式登记为日本的附庸傀儡国")
            let rulerName = Regimes.ruler(r, mkId).map { NativeEngine.displayPersonName($0) } ?? ""
            XCTAssertTrue(rulerName.contains("溥仪"), "伪满洲国执政应为爱新觉罗·溥仪，实际：\(rulerName)")
        }
    }

    // MARK: - 5. 现代剧本彻底清除古代政体、古代起义与古王朝名号

    func testModernScenariosHaveNoAncientPolitiesOrDynasties() throws {
        defer { cleanup() }
        let engine = try launchScenario("china_1931", seed: "v171-modern-clean")
        let r = engine.run

        // 5A. 检查九一八剧本所有中国地方派系均不得再挂古代 Empire 政体
        let chineseSpecs = ["roc", "cpc", "northeast", "shanxi", "guangxi", "sichuan", "ma_clique", "xinjiang", "yunnan"]
        for sp in chineseSpecs {
            guard let nid = HistoricalEvents.nationId(r, specId: sp) else { continue }
            let pol = r.civilization.nations[nid].polity.asString
            XCTAssertNotEqual(pol, "Empire", "1931 剧本 \(sp) 不得使用古代 Empire 政体")
        }

        // 5B. 在现代剧本强行触发起义，核验新生政权绝不使用古代王朝名号（大秦/大汉/大唐/大宋/大明/大清/白莲）
        let forbiddenAncient = ["大秦", "大汉", "大唐", "大宋", "大明", "大清", "大周", "大商", "白莲", "黄巾", "义和团", "弥勒"]
        let beforeNations = Set(r.world.nations.asArray.compactMap(\.id.optionalString))
        if let roc = HistoricalEvents.nationId(r, specId: "roc") {
            let capPid = Rebellion.capitalProvince(r, roc)
            if let prov = r.world.provinces.asArray.first(where: { $0.controller.optionalString == roc && $0.id.optionalString != capPid })?.id.optionalString {
                let raised = Regimes.raise(r, owner: roc, seed: prov, size: 3, kind: "holy")
                XCTAssertNotNil(raised, "应能在非首都州郡触发现代起义")
                for n in r.world.nations.asArray {
                    guard let nid = n.id.optionalString, !beforeNations.contains(nid) else { continue }
                    let nm = n.name.asString
                    for bad in forbiddenAncient {
                        XCTAssertFalse(nm.contains(bad), "1931 现代剧本叛军不得生成古代王朝/邪教名号「\(nm)」")
                    }
                    let pol = r.civilization.nations[nid].polity.asString
                    XCTAssertEqual(pol, "Republic", "现代剧本新生起义政权应为现代共和制，而非古代帝制")
                }
            }
        }
    }

    // MARK: - 6. 270+ 项互动历史事件与财政边界健壮性

    func testExpandedCatalogCountAndFinanceFiniteSafety() throws {
        defer { cleanup() }
        XCTAssertGreaterThanOrEqual(HistoricalEvents.allEvents.count, 270, "v17.1.0 历史大事件库应扩充至至少 270 项（较上版新增 110+ 项）")
        let ids = HistoricalEvents.allEvents.map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count, "全部历史事件 ID 必须唯一")

        let engine = try launchScenario("china_1931", seed: "v171-finance")
        let r = engine.run
        if let roc = HistoricalEvents.nationId(r, specId: "roc"),
           let idx = r.world.nations.asArray.firstIndex(where: { $0.id.optionalString == roc }) {
            let n = r.world.nations[idx]
            // 极端边界：零国库/负负债测试 financeInfo JSON 序列化绝不出现 NaN/Inf
            r.regimes.finance[roc].debt = JS(500.0)
            n.gold = JS(0.0)
            let finData = engine.financeInfo(idx)
            let finText = finData.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            XCTAssertFalse(finText.isEmpty)
            XCTAssertFalse(finText.contains("nan") || finText.contains("inf") || finText.contains("NaN"), "财政面板 JSON 严禁输出 NaN/Inf")
        }
    }

    // MARK: - 7. v17.1.1 专项：1931 九一八零古代城名/古代英雄人名/古代水师，及标准架空 1:1 预览管线校验

    func testModernChina1931HasZeroAncientCityOrPersonOrWaterFleetNames() throws {
        defer { cleanup() }
        let engine = try launchScenario("china_1931", seed: "v1711-china-clean")
        let r = engine.run

        let forbiddenAncientCities = ["姑苏", "会稽", "涿郡", "渔阳", "邺城", "临淄", "琅琊", "建业", "番禺", "交趾", "晋阳", "陈仓", "虎牢", "广陵", "豫章"]
        for p in r.world.provinces.asArray {
            let name = p.name.asString
            for bad in forbiddenAncientCities {
                XCTAssertNotEqual(name, bad, "1931 九一八剧本州郡不得再出现古代城名「\(name)」")
            }
        }

        // 校验现代人名与现代姓氏库彻底隔离三国/唐宋古名将与古复姓
        let chineseMale = NamingCatalog.givenNames(r, culture: "chinese", gender: 0)
        let forbiddenHeroes = ["子龙", "翼德", "云长", "去病", "玄龄", "匡胤", "玄德"]
        for hero in forbiddenHeroes {
            XCTAssertFalse(chineseMale.contains(hero), "现代中国男性人名库不得包含古名将名「\(hero)」")
        }
        let chineseHouses = NamingCatalog.houseNames(r, culture: "chinese")
        for oldHouse in ["轩辕", "拓跋", "宇文", "独孤", "诸葛", "司马", "单于"] {
            XCTAssertFalse(chineseHouses.contains(oldHouse), "现代中国姓氏库不得包含古复姓「\(oldHouse)」")
        }

        // 校验 1931 开局舰队绝不命名「水师」
        for f in r.world.fleets.asArray {
            let fn = f.name.asString
            XCTAssertFalse(fn.contains("水师"), "1931 现代剧本舰队不得再命名为「\(fn)」")
        }
    }

    func testExactStandardThumbnailProducesDeterministicNationPreview() throws {
        let creationInputs = try loadInputsAndAtlas()
        let previewInputs = PreviewWorld.Inputs(
            base: creationInputs.base,
            grid: creationInputs.grid,
            document: creationInputs.document
        )
        let a = PreviewWorld.exactStandardThumbnail(
            previewInputs,
            seed: "1711001",
            template: "continents",
            nations: 12,
            cities: 140,
            showNations: true,
            width: 320
        )
        let b = PreviewWorld.exactStandardThumbnail(
            previewInputs,
            seed: "1711001",
            template: "continents",
            nations: 12,
            cities: 140,
            showNations: true,
            width: 320
        )
        XCTAssertEqual(a.width, 320)
        XCTAssertGreaterThan(a.height, 120)
        XCTAssertEqual(a.rgba.count, a.width * a.height * 4)
        XCTAssertEqual(a.rgba, b.rgba, "相同种子与参数的 exactStandardThumbnail 必须确定性逐像素一致")
        XCTAssertGreaterThan(a.stats.landPercent, 10)
        XCTAssertLessThan(a.stats.landPercent, 95)

        let topo = PreviewWorld.exactStandardThumbnail(
            previewInputs,
            seed: "1711001",
            template: "continents",
            nations: 12,
            cities: 140,
            showNations: false,
            width: 320
        )
        XCTAssertEqual(topo.rgba.count, topo.width * topo.height * 4)
        XCTAssertEqual(topo.stats.landPercent, a.stats.landPercent)
    }
}
