import XCTest
import Foundation
@testable import LieguojiCore

/// v17.4.0 形势驱动历史事件、防异常停战、淞沪/要城驻军与莫斯科焦土条件回归测试（#102）：
/// 1. `china_1931` 开局淞沪/上海前线存在真实驻防部队（第十九路军）；
/// 2. `manchukuo_1932` 在日军未占领东北前绝不提前触发，占领 ≥55% 或 ≥2 座东北要城后方才触发，
///    点击成立必建真傀儡国（溥仪执政、实控州郡、日本附庸），且中日/日东北锁战不异常停火；
/// 3. `moscow_fire_1812` 在法军远离莫斯科时绝不提前烧城，兵临莫斯科 1 跳内方才触发并真实焦土降粮降补给；
/// 4. 历史主战停战锁与三档「史实自由度」切换及风云推演台进度快照；
/// 5. 玩家强攻永久中立国时中立锁自动解除（不再因 fallback 名录重新锁死）。
final class V174OverhaulTests: XCTestCase {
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
            throw NSError(domain: "V174OverhaulTests", code: 1, userInfo: [NSLocalizedDescriptionKey: "Missing scenario \(id)"])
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
        let built = try NativeCreation.generate(opt, inputs: inputs, worldId: "v174-\(id)", runId: "run-v174-\(id)")
        let engine = try NativeEngine(world: Data(built.json.utf8))
        engine.enableAppRules()
        return engine
    }

    private func setScenarioDate(_ r: JS, year: Int, month: Int, day: Int) {
        let offset = (!r.regimes.isNull && !r.regimes.calendar.isNull)
            ? Int(r.regimes.calendar.offset.optionalNumber ?? 0)
            : 0
        let rawYear = max(1, year - offset)
        if !r.life.isNull && !r.life.currentDate.isNull {
            r.life.currentDate.year = JS(rawYear)
            r.life.currentDate.month = JS(month)
            r.life.currentDate.day = JS(15)
        }
        r.world.day = JS(day)
    }

    func testOptInTimelineRespectsDateAndKeepsPlayerChanges() throws {
        defer { cleanup() }
        let engine = try launchScenario("china_1931", seed: "chronology-opt-in")
        let r = engine.run
        r.regimes["chronologyVersion"] = JS(1)
        r.regimes["historyDivergence"] = JS.object()
        let ev = try XCTUnwrap(HistoricalEvents.eventById["manchukuo_1932"])
        XCTAssertFalse(HistoricalEvents.followsCalendar(r, ev, year: ev.triggerYear - 1, month: 12, day: 365))
        XCTAssertTrue(HistoricalEvents.followsCalendar(r, ev, year: ev.triggerYear, month: ev.triggerMonth, day: 365))
        setScenarioDate(r, year: ev.triggerYear, month: ev.triggerMonth, day: 365)
        r.regimes.pendingEvent = .null
        r.regimes.eventQueue = .array([])
        r.regimes.firedEvents = .object()
        r.regimes.obsoleteEvents = .object()
        for other in HistoricalEvents.allEvents where other.id != ev.id {
            r.regimes.firedEvents[other.id] = JS(10)
        }
        HistoricalEvents.tickDay(r)
        XCTAssertTrue(r.regimes.firedEvents[ev.id].isNull)
        let record = r.regimes["historyDivergence"][ev.id]
        XCTAssertFalse(record.reason.asString.isEmpty)
        let oldDay = record.day.asInt
        r.world.day = JS(366)
        HistoricalEvents.tickDay(r)
        XCTAssertEqual(r.regimes["historyDivergence"][ev.id].day.asInt, oldDay)
        let original = try XCTUnwrap(HistoricalEvents.allEvents.first { $0.inferredTriggerKind == .chronicle })
        _ = HistoricalEvents.setHistoricalRoute(r, route: "sandbox")
        XCTAssertFalse(HistoricalEvents.followsCalendar(r, original, year: original.triggerYear + 1, month: 12, day: 10_000))
        XCTAssertTrue(HistoricalEvents.followsCalendar(r, ev, year: ev.triggerYear, month: 12, day: 10_000))
        r.regimes["chronologyVersion"] = .null
        XCTAssertTrue(HistoricalEvents.followsCalendar(r, original, year: original.triggerYear + 1, month: 12, day: 10_000))
    }

    func testOccupationCountsOnlyNamedController() {
        let r = JS.object()
        r.world = JS.object()
        r.world.provinces = .array(["third", "owner", "third", "first"].enumerated().map { i, control in
            let p = JS.object()
            p.id = JS("p\(i)")
            p.legalOwner = JS("owner")
            p.controller = JS(control)
            return p
        })
        var ctx = HistoricalEvents.ConditionEvalContext(r: r, curYear: 1932, curMonth: 3)
        XCTAssertEqual(ctx.occupied(by: "first", from: "owner"), 1)
        XCTAssertEqual(ctx.occupied(by: "third", from: "owner"), 2)
        XCTAssertEqual(ctx.occupied(by: "owner", from: "owner"), 0)
    }

    // MARK: - 1. 1931 开局上海前线必须有驻防部队（#077）

    func testChina1931OpeningStationsArmyAtShanghai() throws {
        defer { cleanup() }
        let engine = try launchScenario("china_1931", seed: "v174-shanghai")
        let r = engine.run

        guard let roc = HistoricalEvents.nationId(r, specId: "roc") else {
            XCTFail("缺少国民政府 roc")
            return
        }
        let shanghaiProv = HistoricalEvents.locateProvinceByHint(r, nationId: roc, cityHint: "上海/苏州")
        XCTAssertNotNil(shanghaiProv, "1931 剧本国民政府应能定位上海/苏州战区")
        if let sp = shanghaiProv {
            let pid = sp.id.asString
            let rocArmiesAtShanghai = r.world.armies.asArray.filter {
                $0.nationId.optionalString == roc && $0.provinceId.optionalString == pid && $0.troops.asNumber > 1000
            }
            XCTAssertFalse(rocArmiesAtShanghai.isEmpty, "1931 开局必须在上海/苏州提前驻扎国民革命军部队（第十九路军）")
        }
    }

    // MARK: - 2. 伪满洲国形势门控 + 真建国 + 锁战不异常停火（#072 #073 #074 #075 #100）

    func testManchukuoRequiresOccupationCreatesPuppetAndNeverPrematureTruces() throws {
        defer { cleanup() }
        let engine = try launchScenario("china_1931", seed: "v174-manchukuo-gate")
        let r = engine.run
        _ = HistoricalEvents.setEventControl(r, mode: "decide")

        guard let jpn = HistoricalEvents.nationId(r, specId: "japan"),
              let ne = HistoricalEvents.nationId(r, specId: "northeast") else {
            XCTFail("缺少 japan 或 northeast")
            return
        }

        // 先假设九一八已触发但日军尚未攻占东北（仅交战，未占城/未达 55% 失地）
        r.regimes.firedEvents["mukden_1931"] = JS(10)
        r.regimes.firedEvents["jiangqiao_1931"] = JS(30)
        r.regimes.firedEvents["jan28_shanghai_1932"] = JS(70)
        let jpnIdx = r.world.nations.asArray.firstIndex { $0.id.asString == jpn }!
        let neIdx = r.world.nations.asArray.firstIndex { $0.id.asString == ne }!
        _ = engine.politics(declare: true, jpnIdx, neIdx)
        setScenarioDate(r, year: 1932, month: 3, day: 115)

        HistoricalEvents.tickDay(r)
        XCTAssertTrue(
            r.regimes.firedEvents["manchukuo_1932"].isNull,
            "日军尚未占领东北前，绝不得仅因到达 1932 年 3 月就提前触发伪满洲国成立！"
        )

        // 1) 仅攻占东北 45%（或仅 2 座边缘城）时，v19.0.0 严格门禁绝不提前触发伪满洲国！
        let neProvs = r.world.provinces.asArray.filter { $0.controller.optionalString == ne }
        let partialTake = max(1, min(max(1, neProvs.count - 1), Int((Double(neProvs.count) * 0.45).rounded(.down))))
        for p in neProvs.prefix(partialTake) {
            p.controller = JS(jpn)
            p.legalOwner = JS(ne)
        }
        r.regimes.pendingEvent = .null
        r.regimes.eventQueue = .array([])
        HistoricalEvents.tickDay(r)
        XCTAssertTrue(
            r.regimes.firedEvents["manchukuo_1932"].isNull,
            "东北尚未实质占领大部（仅占 45%）前，绝不得提前触发伪满洲国成立！"
        )

        // 2) 模拟日军实质攻占 ≥85% 东北州郡（含沈阳/长春/哈尔滨核心城且留至少 1 州检验日-东北战线锁战）后，方才触发伪满洲国成立
        var coreIds = Set<String>()
        for hint in ["沈阳", "长春", "哈尔滨"] {
            if let cp = HistoricalEvents.locateProvinceByHint(r, nationId: ne, cityHint: hint, allowAnyController: true),
               cp.controller.optionalString == ne || cp.legalOwner.optionalString == ne {
                cp.controller = JS(jpn)
                cp.legalOwner = JS(ne)
                coreIds.insert(cp.id.asString)
            }
        }
        let nonCoreProvs = neProvs.filter { !coreIds.contains($0.id.asString) }
        let fullTake = max(2, Int((Double(neProvs.count) * 0.85).rounded(.up)))
        let safeTake = min(max(1, neProvs.count - 1), fullTake)
        var taken = neProvs.filter { $0.controller.optionalString == jpn }.count
        // 严留最后一个非核心州归东北军，避免东北提前亡国导致后续锁战验证失去对象
        for p in nonCoreProvs.dropLast() where taken < safeTake {
            if p.controller.optionalString != jpn {
                p.controller = JS(jpn)
                p.legalOwner = JS(ne)
                taken += 1
            }
        }
        r.regimes.pendingEvent = .null
        r.regimes.eventQueue = .array([])
        HistoricalEvents.tickDay(r)

        let firedManchukuo = !r.regimes.firedEvents["manchukuo_1932"].isNull
        XCTAssertTrue(firedManchukuo, "日军实质攻占东北 ≥78% 疆域及核心枢纽后，应立即触发伪满洲国成立事件")

        if let pending = HistoricalEvents.pendingModal(r), pending.id == "manchukuo_1932" {
            let res = HistoricalEvents.resolveChoice(r, eventId: pending.id, choiceIndex: 0)
            XCTAssertTrue(res.ok)
        }

        let mkNid = HistoricalEvents.nationId(r, specId: "manchukuo")
        XCTAssertNotNil(mkNid, "点击成立伪满洲国后地图上必须真实创建伪满洲国实体")
        if let mkId = mkNid {
            let mkProvs = r.world.provinces.asArray.filter { $0.controller.optionalString == mkId }.count
            XCTAssertGreaterThan(mkProvs, 0, "伪满洲国必须拥有真实领土州郡")
            XCTAssertEqual(Vassals.overlord(r, mkId), jpn, "伪满洲国必须登记为日本附庸")
            let ruler = Regimes.ruler(r, mkId).map { NativeEngine.displayPersonName($0) } ?? ""
            XCTAssertTrue(ruler.contains("溥仪"), "伪满洲国执政应为溥仪，实际：\(ruler)")
        }

        // 核心核验：成立伪满后日军与东北军不得莫名停战，且已加挂历史主战停战锁！
        XCTAssertEqual(
            Wars.relation(r, jpn, ne)?.status.asString,
            "war",
            "成立伪满洲国后绝不可自动停战，日军与东北军仍应处于交战状态"
        )
        XCTAssertTrue(
            HistoricalEvents.isWarLocked(r, a: jpn, b: ne),
            "九一八与伪满事件落地后应对日-东北战线加挂历史停战锁，防止 AI 异常停火"
        )
    }

    // MARK: - 3. 拿破仑莫斯科大火：未临城绝不烧城，临城即触发真焦土（#076 #088）

    func testNapoleonMoscowFireRequiresFrenchApproachAndScorchesSupplies() throws {
        defer { cleanup() }
        let engine = try launchScenario("napoleon_1812", seed: "v174-moscow-fire")
        let r = engine.run
        _ = HistoricalEvents.setEventControl(r, mode: "decide")

        guard let fra = HistoricalEvents.nationId(r, specId: "france"),
              let rus = HistoricalEvents.nationId(r, specId: "russia") else {
            XCTFail("缺少 france 或 russia")
            return
        }

        // 定位莫斯科所在州（允许任意控制者），确保俄国控制莫斯科，并将全部法军移回巴黎远离莫斯科
        guard let moscowProv = HistoricalEvents.locateProvinceByHint(r, nationId: rus, cityHint: "莫斯科/Moscow", allowAnyController: true),
              let parisProv = HistoricalEvents.locateProvinceByHint(r, nationId: fra, cityHint: "巴黎/Paris", allowAnyController: true) else {
            XCTFail("拿破仑剧本应能定位莫斯科与巴黎")
            return
        }
        moscowProv.controller = JS(rus)
        let bridge = try XCTUnwrap(Armies.bridge)
        func station(_ army: JS, at province: JS) throws {
            let index = try XCTUnwrap(r.world.provinces.asArray.firstIndex { $0.id.asString == province.id.asString })
            let cell = try XCTUnwrap(bridge.graph.targetCell(province: index))
            let rec = JS.object()
            rec.version = JS(1)
            rec.armyId = army.id.clone()
            bridge.write(.stationed(at: bridge.graph.targets[index], cell: cell), to: rec)
            r.armyPositions.records[army.id.asString] = rec
            army.provinceId = province.id.clone()
            RunWindow.noteTravelRecordMutation()
            WorldSoA.clearSharedCache()
        }
        for a in r.world.armies.asArray where a.nationId.optionalString == fra {
            try station(a, at: parisProv)
        }
        // 把前置已发事件跳过，只测试 1812 年 9 月法军远在巴黎时是否会荒谬触发莫斯科大火
        r.regimes.firedEvents["niemen_crossing_1812"] = JS(5)
        r.regimes.firedEvents["salamanca_1812"] = JS(25)
        r.regimes.firedEvents["smolensk_scorched_1812"] = JS(40)
        r.regimes.firedEvents["borodino_1812"] = JS(55)
        r.regimes.firedEvents["ottoman_danube_1812"] = JS(12)
        r.regimes.firedEvents["vilnius_entry_1812"] = JS(26)
        r.regimes.firedEvents["continental_system_crack_1812"] = JS(95)
        setScenarioDate(r, year: 1812, month: 9, day: 100)

        HistoricalEvents.tickDay(r)
        XCTAssertTrue(
            r.regimes.firedEvents["moscow_fire_1812"].isNull,
            "法军远在巴黎尚未逼近莫斯科前，绝不得触发莫斯科大火！"
        )

        // 现在将一支法军主力直接推入莫斯科城下并记录补给
        guard let frArmy = r.world.armies.asArray.first(where: {
            $0.nationId.optionalString == fra && $0.status.asString != "destroyed" &&
                $0.status.asString != "retreating" && $0.troops.asNumber > 100
        }) else {
            XCTFail("法国应至少拥有一支活跃陆军")
            return
        }
        // A stale province ID alone must not cause the event. Conversely,
        // crossing the gate must count even before the old ID is refreshed.
        frArmy.provinceId = moscowProv.id.clone()
        r.regimes.pendingEvent = .null
        HistoricalEvents.tickDay(r)
        XCTAssertTrue(r.regimes.firedEvents["moscow_fire_1812"].isNull)
        try station(frArmy, at: moscowProv)
        frArmy.provinceId = parisProv.id.clone()
        frArmy.supplies = JS(90.0)
        r.regimes.pendingEvent = .null
        XCTAssertEqual(Armies.space(r).first { $0.army === frArmy }?.province?.id.optionalString,
                       moscowProv.id.optionalString)
        HistoricalEvents.tickDay(r)
        XCTAssertFalse(
            r.regimes.firedEvents["moscow_fire_1812"].isNull,
            "法军兵临莫斯科城下后，应立即触发莫斯科大火事件"
        )
        let pending = try XCTUnwrap(HistoricalEvents.pendingModal(r))
        XCTAssertEqual(pending.id, "moscow_fire_1812")
        let res = HistoricalEvents.resolveChoice(r, eventId: pending.id, choiceIndex: 0)
        XCTAssertTrue(res.ok)
        XCTAssertLessThan(frArmy.supplies.asNumber, 85.0, "焦土应影响实际驻留的部队")
    }

    // MARK: - 4. 史实自由度三档切换 + 风云推演台快照 + 永久中立遇袭解锁（#090 #099 #101）

    func testFreedomSwitchTrackerSnapshotAndNeutralUnlock() throws {
        defer { cleanup() }
        let engine = try launchScenario("ww2_europe_1939", seed: "v174-freedom-neutral")
        let r = engine.run

        guard let ger = HistoricalEvents.nationId(r, specId: "germany"),
              let pol = HistoricalEvents.nationId(r, specId: "poland"),
              let swiss = HistoricalEvents.nationId(r, specId: "switzerland") else {
            XCTFail("缺少 1939 核心国家")
            return
        }

        // 风云推演台进度快照
        let statuses = HistoricalEvents.upcomingEventStatuses(r)
        XCTAssertGreaterThan(statuses.count, 10, "1939 剧本风云推演台应返回丰富的历史事件进度列表")

        // 历史停战锁与自由度三档联动
        HistoricalEvents.lockHistoricalWar(r, a: ger, b: pol, untilYear: 1945, reason: "测试锁战")
        _ = HistoricalEvents.setHistoricalFreedom(r, mode: "dynamic")
        XCTAssertTrue(HistoricalEvents.isWarLocked(r, a: ger, b: pol))
        _ = HistoricalEvents.setHistoricalFreedom(r, mode: "sandbox")
        XCTAssertFalse(HistoricalEvents.isWarLocked(r, a: ger, b: pol), "切至彻底沙盒模式后历史停战锁应自动放宽")

        // 永久中立国遇袭必须自动解除中立锁（#099）
        _ = HistoricalEvents.setHistoricalFreedom(r, mode: "strict")
        XCTAssertTrue(HistoricalEvents.isPermanentNeutral(r, nationId: swiss))
        let gerIdx = r.world.nations.asArray.firstIndex { $0.id.asString == ger }!
        let swissIdx = r.world.nations.asArray.firstIndex { $0.id.asString == swiss }!
        _ = engine.politics(declare: true, gerIdx, swissIdx)
        XCTAssertFalse(
            HistoricalEvents.isPermanentNeutral(r, nationId: swiss),
            "玩家强攻永久中立国后，中立锁必须彻底解除（不得被历史默认名录重新覆盖锁死）"
        )
    }
}
