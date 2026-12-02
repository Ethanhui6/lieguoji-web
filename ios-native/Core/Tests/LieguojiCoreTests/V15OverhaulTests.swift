import XCTest
import Foundation
@testable import LieguojiCore

/// v15.0.0 综合回归测试：
/// 1. HOI4/AoH3 二次贝塞尔曲线国名脊线（sx0..sy2）与国家层增量国名缓存（onlyGroups）精确等价；
/// 2. 政治派系意识形态语义分类器、意识形态外交亲和力、席位归一化与降序排序；
/// 3. 人名净化防重字/防空名、历史剧本名将姓氏修复；
/// 4. 历史事件 45 日孤儿自动落地、队列出队推进与「无战役幽灵战争」修复；
/// 5. 大国开局战力真实度、WarCouncil.muster 强军免滞留直突与海战掠夺国库实写修复。
final class V15OverhaulTests: XCTestCase {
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
            throw NSError(domain: "V15OverhaulTests", code: 1, userInfo: [NSLocalizedDescriptionKey: "Missing scenario \(id)"])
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
        let built = try NativeCreation.generate(opt, inputs: inputs, worldId: "v15-\(id)", runId: "run-v15-\(id)")
        let engine = try NativeEngine(world: Data(built.json.utf8))
        engine.enableAppRules()
        return engine
    }

    // MARK: - 1. 二次贝塞尔曲线国名脊线与增量缓存等价

    func testCurvedBezierLabelBoxesAndIncrementalCacheParity() throws {
        defer { cleanup() }
        let engine = try launchScenario("ww2_europe_1939", seed: "v15-bezier")
        let st1 = engine.gameState(includeLabels: true, slim: false)
        guard let labels = st1.labels, !labels.isEmpty else {
            XCTFail("应生成国家标签框")
            return
        }
        var curvedCount = 0
        for b in labels {
            if let x0 = b.sx0, let y0 = b.sy0, let x1 = b.sx1, let y1 = b.sy1, let x2 = b.sx2, let y2 = b.sy2 {
                XCTAssertTrue(x0.isFinite && y0.isFinite && x1.isFinite && y1.isFinite && x2.isFinite && y2.isFinite)
                XCTAssertLessThanOrEqual(x0, x2 + 0.01, "脊线必须从左至右排布以保证文字正读")
                curvedCount += 1
            }
        }
        XCTAssertGreaterThan(curvedCount, 0, "大国疆域应生成二次贝塞尔曲线国名脊线")

        // 验证 LGB2 二进制帧无损透传二次贝塞尔脊线
        let wire = BinaryStateWire.encode(st1)
        let decoded = BinaryStateWire.decode(wire)
        XCTAssertNotNil(decoded)
        if let dLabels = decoded?.labels, let firstCurved = labels.first(where: { $0.sx0 != nil }) {
            let match = dLabels.first { $0.nation == firstCurved.nation && abs($0.x - firstCurved.x) < 0.05 }
            XCTAssertNotNil(match?.sx0, "LGB2 二进制帧必须完整保留 sx0..sy2 曲线脊线字段")
            XCTAssertEqual(match?.sx1 ?? 0, firstCurved.sx1 ?? 0, accuracy: 0.01)
        }

        // 验证 onlyGroups 增量重算与全量计算结果精确一致
        guard let grid = engine.labelGridCache else {
            XCTFail("缺少 labelGridCache")
            return
        }
        let owners = st1.owners
        let nations = engine.run.world.nations.asArray
        let nameOf: (Int) -> String = { k in k >= 0 && k < nations.count ? (nations[k].name.optionalString ?? "") : "" }
        let fullBoxes = NativeEngine.computeStateLabelBoxes(
            cellsX: grid.cellsX, points: grid.points, cells: grid.cells, owners: owners, fit: true, nameOf: nameOf
        ).asArray
        let targetSet: Set<Int> = [0, 1, 2]
        let subsetBoxes = NativeEngine.computeStateLabelBoxes(
            cellsX: grid.cellsX, points: grid.points, cells: grid.cells, owners: owners, fit: true, nameOf: nameOf, onlyGroups: targetSet
        ).asArray
        let fullFiltered = fullBoxes.filter { targetSet.contains($0.nation.asInt) }
        XCTAssertEqual(subsetBoxes.count, fullFiltered.count)
        for (a, b) in zip(subsetBoxes, fullFiltered) {
            XCTAssertEqual(a.nation.asInt, b.nation.asInt)
            XCTAssertEqual(a.x.asNumber, b.x.asNumber, accuracy: 1e-6)
            XCTAssertEqual(a.y.asNumber, b.y.asNumber, accuracy: 1e-6)
            XCTAssertEqual(a.sx1.optionalNumber ?? 0, b.sx1.optionalNumber ?? 0, accuracy: 1e-6)
        }
    }

    // MARK: - 2. 政治派系意识形态语义分类、外交亲和力与席位守恒

    func testPoliticalIdeologyClassifierAffinityAndSeatNormalization() throws {
        defer { cleanup() }
        // 语义分类器覆盖全部历史/现代党派关键词
        XCTAssertEqual(Regimes.platform("国家社会主义德意志工人党").name, "法西斯")
        XCTAssertEqual(Regimes.platform("大政翼赞会").name, "法西斯")
        XCTAssertEqual(Regimes.platform("全联盟共产党").name, "共产主义")
        XCTAssertEqual(Regimes.platform("波兰统一工人党").name, "共产主义")
        XCTAssertEqual(Regimes.platform("水军海众派").name, "商业派")
        XCTAssertEqual(Regimes.platform("一向宗门徒").name, "宗教保守")
        XCTAssertEqual(Regimes.platform("谱代家臣派").name, "军人派")
        XCTAssertEqual(Regimes.platform("维希总督府").name, "保守主义")
        XCTAssertEqual(Regimes.platform("法家变法派").name, "改革派")
        XCTAssertEqual(Regimes.platform("未知新党派军部").name, "军人派")

        let engine = try launchScenario("ww2_europe_1939", seed: "v15-politics")
        let r = engine.run
        if let ger = HistoricalEvents.nationId(r, specId: "germany"),
           let ita = HistoricalEvents.nationId(r, specId: "italy"),
           let ussr = HistoricalEvents.nationId(r, specId: "ussr") {
            let axisAffinity = Regimes.ideologyAffinity(r, ger, ita)
            let rivalAffinity = Regimes.ideologyAffinity(r, ger, ussr)
            XCTAssertGreaterThan(axisAffinity, 0, "同属法西斯阵营意识形态外交亲和力应为正值")
            XCTAssertLessThan(rivalAffinity, -10, "法西斯与共产主义意识形态外交应天然敌对")
        }

        // 校验议会党派扶持后席位总和严格为 100 且降序排列
        if let uk = HistoricalEvents.nationId(r, specId: "uk"),
           let ukIdx = r.world.nations.asArray.firstIndex(where: { $0.id.asString == uk }) {
            let book = Regimes.book(r, uk)
            if !book.parties.isNull && book.parties.length >= 2 {
                r.finance.nations[uk].gold = JS(50000)
                let act = engine.partyAction(ukIdx, partyIndex: 1, action: "boost")
                XCTAssertTrue(act.ok, "党派扶持应成功执行：\(act.reason)")
                let after = book.parties.asArray.map(\.seats.asInt)
                XCTAssertEqual(after.reduce(0, +), 100, "党派操作后议会总席位必须严格守恒为 100")
                XCTAssertTrue(after.allSatisfy { $0 >= 1 }, "每个党派至少保留 1 席")
                XCTAssertEqual(after, after.sorted(by: >), "席位必须按降序排列")
            }
        }
    }

    // MARK: - 3. 人名净化与历史人物名库修复

    func testNamingSanitizationAndNoAnonymousFallbacks() throws {
        XCTAssertEqual(NamingCatalog.sanitizePersonName("··亚历山大·"), "亚历山大")
        XCTAssertEqual(NamingCatalog.sanitizePersonName("威廉··温莎"), "威廉·温莎")
        XCTAssertEqual(NamingCatalog.sanitizePersonName("威廉·威廉"), "威廉")
        let emptyFallback = NamingCatalog.formatPerson(culture: "chinese", given: "", house: "", gender: 0)
        XCTAssertFalse(emptyFallback.isEmpty)
        XCTAssertFalse(emptyFallback.contains("无名"), "兜底姓名绝不可出现「无名」")

        // 验证冷战胡志明拆姓修复与战国显赫家族姓氏不重复
        let cwList = HistoricalRoster.roster(scenarioId: "coldwar_1950")
        if let vn = cwList.first(where: { $0.founder.name == "胡志明" }) {
            XCTAssertEqual(vn.founder.surname, "胡")
            XCTAssertEqual(vn.founder.given, "志明")
        }
        let zgList = HistoricalRoster.roster(scenarioId: "zhanguo_260bce")
        for nr in zgList where !nr.families.isEmpty {
            let surnames = nr.families.map(\.surname)
            XCTAssertEqual(Set(surnames).count, surnames.count, "战国国家 #\(nr.nationIndex) 家族姓氏不得重复：\(surnames)")
        }
    }

    // MARK: - 4. 历史事件永不超时守卫、批阅出队与幽灵战争修复

    func testHistoricalEventsNeverStallAndGhostWarFix() throws {
        defer { cleanup() }
        let engine = try launchScenario("ww2_europe_1939", seed: "v15-events", route: "sandbox")
        let r = engine.run

        // 4A. v17.1.0 零超时铁律：挂起未批阅的历史事件即便超过 45 天也绝不自动过期跳过，仅在玩家批阅后才顺畅出队下一条！
        r.world.day = JS(100)
        let stuck = JS.object()
        stuck.id = JS("test_stuck_ev")
        stuck.title = JS("测试滞留事件")
        stuck.firedDay = JS(50)
        stuck.resolved = JS(false)
        let ch = JS.object()
        ch.title = JS("默认项"); ch.subtitle = JS(""); ch.isHistorical = JS(true); ch.effectCode = JS("ack")
        stuck.choices = .array([ch])
        r.regimes.pendingEvent = stuck

        let nextEv = JS.object()
        nextEv.id = JS("test_queued_ev")
        nextEv.title = JS("排队后续事件")
        nextEv.firedDay = JS(99)
        nextEv.resolved = JS(false)
        nextEv.choices = .array([ch])
        r.regimes.eventQueue = .array([nextEv])

        HistoricalEvents.tickDay(r)
        XCTAssertEqual(r.regimes.pendingEvent.id.optionalString, "test_stuck_ev", "未批阅事件绝不超时自动跳过，必须等待玩家批阅")
        XCTAssertEqual(r.regimes.eventQueue.length, 1)

        let res0 = HistoricalEvents.resolveChoice(r, eventId: "test_stuck_ev", choiceIndex: 0)
        XCTAssertTrue(res0.ok)
        XCTAssertEqual(r.regimes.pendingEvent.id.optionalString, "test_queued_ev", "批阅当前事件后应自动出队呈现下一条排队事件")
        XCTAssertEqual(r.regimes.eventQueue.length, 0)

        let res = HistoricalEvents.resolveChoice(r, eventId: "test_queued_ev", choiceIndex: 0)
        XCTAssertTrue(res.ok)
        XCTAssertTrue(r.regimes.pendingEvent.isNull)

        // 4B. 幽灵战争修复：删除双方 statecraft.relations 后再触发 war: 效果，仍须创建真实 nativeWars.campaigns 战役！
        guard let swe = HistoricalEvents.nationId(r, specId: "sweden"),
              let fin = HistoricalEvents.nationId(r, specId: "finland") else {
            return
        }
        let filteredRels = r.world.statecraft.relations.asArray.filter {
            !((($0.a.asString == swe && $0.b.asString == fin) || ($0.a.asString == fin && $0.b.asString == swe)))
        }
        r.world.statecraft.relations = .array(filteredRels)
        XCTAssertNil(Wars.relation(r, swe, fin), "前置确认：两国尚无关系条目")

        let warEv = JS.object()
        warEv.id = JS("fall_weiss_1939")
        warEv.title = JS("测试宣战")
        warEv.firedDay = JS(100)
        warEv.resolved = JS(false)
        let wch = JS.object()
        wch.title = JS("宣战"); wch.subtitle = JS(""); wch.isHistorical = JS(true); wch.effectCode = JS("war:sweden:finland:0")
        warEv.choices = .array([wch])
        r.regimes.pendingEvent = warEv

        _ = HistoricalEvents.resolveChoice(r, eventId: "fall_weiss_1939", choiceIndex: 0)
        XCTAssertEqual(Wars.relation(r, swe, fin)?.status.asString, "war", "缺失关系条目时应自动补建并设为 war")
        let hasLiveCampaign = r.nativeWars.campaigns.asArray.contains { c in
            guard c.endedTick.isNull else { return false }
            let a = c.attacker.optionalString, d = c.defender.optionalString
            return (a == swe && d == fin) || (a == fin && d == swe)
        }
        XCTAssertTrue(hasLiveCampaign, "事件宣战必须同步建立 nativeWars.campaigns 战役，杜绝军队永不出兵的幽灵战争！")
    }

    // MARK: - 5. 强军免滞留直突、强国军力平衡与海战掠夺国库实写

    func testGreatPowerBalanceAndBlitzkriegMusterBypass() throws {
        defer { cleanup() }
        // 5A. WarCouncil.muster bypassDominant 对比：经典模式仍会集结，App 压倒优势直突
        let f1 = WarCouncil.Force(id: "a1", troops: 20000, x: 0, y: 0, feature: 1, target: nil, movable: true, province: 0, still: true, pledged: false, waited: 0)
        let f2 = WarCouncil.Force(id: "a2", troops: 20000, x: 10, y: 0, feature: 1, target: nil, movable: true, province: 2, still: true, pledged: false, waited: 0)
        let post = WarCouncil.Post(province: 3, x: 20, y: 0, feature: 1, need: 15000, mustHold: false)
        let duties: [String: WarCouncil.Duty] = ["a1": .attack(3), "a2": .attack(3)]
        let classic = WarCouncil.muster(duties, forces: [f1, f2], attack: [post], rally: [3: 1], patience: 15, bypassDominant: false)
        let blitz = WarCouncil.muster(duties, forces: [f1, f2], attack: [post], rally: [3: 1], patience: 5, bypassDominant: true)
        if case .stage = classic["a2"] {} else { XCTFail("经典模式应保持原有集结行为以保证金标准一致") }
        if case .attack(3) = blitz["a2"] {} else { XCTFail("App 压倒优势（≥1.40×）应直接突击，不再原地集结延误战机") }

        // 5B. 1939 二战欧洲：德国开局综合国力与军团编制上限显著领先波兰
        let engine = try launchScenario("ww2_europe_1939", seed: "v15-power")
        let r = engine.run
        if let ger = HistoricalEvents.nationId(r, specId: "germany"),
           let pol = HistoricalEvents.nationId(r, specId: "poland") {
            let gerPower = War26.compositePower(r, ger).total
            let polPower = War26.compositePower(r, pol).total
            XCTAssertGreaterThan(gerPower, polPower * 1.4, "1939 德国综合国力必须显著领先波兰，体现真实强弱与闪击推进")
            let gerCap = Armies.maxArmiesCap(r, nationId: ger)
            let polCap = Armies.maxArmiesCap(r, nationId: pol)
            XCTAssertGreaterThanOrEqual(gerCap, polCap, "工业强国德国应享有更高常备军团编制上限")
        }
    }
}
