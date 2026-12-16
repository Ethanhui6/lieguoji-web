import Foundation
import XCTest
@testable import LieguojiCore

final class HistoryWeiHan652Tests: XCTestCase {
    override func tearDown() {
        Session.uninstall()
        UnitKinds.enabled = false
        DeclarationEngine.temper = nil
        DeclarationEngine.pact = nil
        DeclarationEngine.stance = nil
        ArmyAutonomy.temper = nil
        super.tearDown()
    }

    private func start(_ id: String) throws -> NativeEngine {
        let scenario = try XCTUnwrap(HistoricalScenarios.scenario(id: id))
        let inputs = try NativeCreationTests.inputs()
        HistoricalBasemaps.loadAtlasDirectory(NativeCreationTests.resources.appendingPathComponent("HistoricalAtlas"))
        var options = NativeCreation.Options(
            seed: "theaters629-\(id)", template: "continents", count: scenario.nations.count,
            cityCount: scenario.provinceCount, relations: "historical", naming: "historical-names", cultures: []
        )
        options.historicalScenario = scenario
        options.historicalRoute = "historical"
        options.eventControl = "historical"
        let made = try NativeCreation.generate(options, inputs: inputs, worldId: "world-\(id)", runId: "run-\(id)")
        let engine = try NativeEngine(world: Data(made.json.utf8))
        engine.enableAppRules()
        return engine
    }

    // Use real scenario maps and event execution. Keep unrelated events out of
    // the test when advancing directly to a date instead of playing every day.
    private func focus(_ r: JS, on ids: Set<String>) {
        r.regimes.pendingEvent = .null
        r.regimes.eventQueue = .array()
        r.regimes.obsoleteEvents = .object()
        for event in HistoricalEvents.allEvents where !ids.contains(event.id) {
            r.regimes.obsoleteEvents[event.id] = JS(1)
        }
    }

    private func tick(_ r: JS, _ year: Int, _ month: Int, _ day: Int) throws {
        let sc = try XCTUnwrap(HistoricalScenarios.scenario(id: r.regimes.historicalScenarioId.asString))
        let start = DiplomacyCalendar.dayNumber((sc.year, sc.startMonth ?? 1, sc.startDay ?? 1))
        r.world.day = JS(1 + DiplomacyCalendar.dayNumber((year, month, day)) - start)
        r.life.currentDate.year = JS(year - (r.regimes.calendar.offset.safeOptionalInt ?? 0))
        r.life.currentDate.month = JS(month)
        r.life.currentDate.day = JS(day)
        XCTAssertEqual(HistoricalEra.displayYear(r), year)
        HistoricalEvents.tickDay(r)
    }

    private func check(_ r: JS, _ event: String) {
        XCTAssertTrue(r.regimes["historyChoices"][event]["historical"].isTruthy, "\(event) 未按历史选择。\(r.regimes.obsoleteEvents[event])")
    }
    private func war(_ r: JS, _ first: String, _ second: String) throws -> Bool {
        let a = try XCTUnwrap(HistoricalEvents.nationId(r, specId: first))
        let b = try XCTUnwrap(HistoricalEvents.nationId(r, specId: second))
        return Wars.relation(r, a, b)?.status.optionalString == "war"
    }
    private func alive(_ r: JS, _ name: String) -> JS? {
        r.kin.persons.objectValues.first { $0.identity.name.optionalString == name && $0.isAlive.isTruthy }
    }
    private let change = "changping_260bce", enclose = "changping_starve_260bce"
    private let order = "handan_rescue_257bce", tally = "xinlingjun_qiefu_257bce", relief = "handan_siege_relief_257bce"
    private let recall = "v39_zg_xunling_coalition", allies = "five_states_hezhong_247bce", pass = "hezhong_hanguguan_247bce"
    private let mayi = "v652_hw_mayi", north = "hw133_wei_qing_henan", west = "hw133_huo_qubing_hexi"
    private let envoy = "hw133_zhang_qian_silkroad", mobei = "v3885_hw_mobei_campaign"

    func testWeiMilitaryCommandAndSuccession() throws {
        let engine = try start("zhanguo_260bce")
        let r = engine.run
        focus(r, on: [change,enclose,order,tally,relief,recall,allies,pass])
        XCTAssertTrue(try war(r,"qin","zhao"))
        for s in ["wei","han","chu","yan"] { XCTAssertFalse(try war(r,"qin",s)) }
        XCTAssertNotNil(alive(r, "王龁"))
        XCTAssertNil(alive(r,"摇"))
        let wei = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "wei"))
        for (year,month,event) in [(-260,7,change),(-260,9,enclose),(-257,3,order),(-257,7,tally),(-257,12,relief),(-247,2,recall),(-247,4,allies),(-247,5,pass)] {
            try tick(r,year,month,2)
            check(r,event)
            if event == order { XCTAssertFalse(try war(r,"qin","wei")) }
            if event == tally { XCTAssertTrue(try war(r,"qin","wei")); XCTAssertNil(alive(r,"晋鄙")) }
            if event == relief { XCTAssertTrue(try war(r,"qin","chu")) }
        }
        for s in ["wei","han","chu","yan","zhao"] { XCTAssertTrue(try war(r,"qin",s)) }
        try tick(r,-243,1,1)
        XCTAssertEqual(HistoricalTransitions.leader(r,wei)?.identity.name.optionalString,"魏增")
        try tick(r,-228,1,1)
        XCTAssertEqual(HistoricalTransitions.leader(r,wei)?.identity.name.optionalString,"魏假")
    }

    func testRetainingLianPoAndBreakingOffAfterReload() throws {
        let engine = try start("zhanguo_260bce")
        let r = engine.run
        focus(r, on:[change,enclose,order,tally])
        XCTAssertTrue(HistoricalEvents.setEventControl(r,mode:"decide").ok)
        try tick(r,-260,7,1)
        XCTAssertEqual(HistoricalEvents.pendingModal(r)?.id,change)
        XCTAssertTrue(HistoricalEvents.resolveChoice(r,eventId:change,choiceIndex:1).ok)
        let restored = try NativeEngine(world:engine.save())
        restored.enableAppRules()
        try tick(restored.run,-260,9,1)
        XCTAssertTrue(restored.run.regimes.firedEvents[enclose].isNull)
        XCTAssertFalse(restored.run.regimes.obsoleteEvents[enclose].isNull)
        try tick(restored.run,-257,7,2)
        XCTAssertTrue(restored.run.regimes.firedEvents[tally].isNull)
        XCTAssertFalse(try war(restored.run,"qin","wei"))
    }

    func testHanAdmissionAndEnvoysDoNotForceAnAlliance() throws {
        let engine = try start("hanwu_133bce")
        let r = engine.run
        let han = try XCTUnwrap(HistoricalEvents.nationId(r,specId:"han_133"))
        let hun = try XCTUnwrap(HistoricalEvents.nationId(r,specId:"xiongnu_133"))
        let wusun = try XCTUnwrap(HistoricalEvents.nationId(r,specId:"wusun_133"))
        focus(r,on:[mayi,north,west,mobei,envoy])
        for name in ["安归","卫青","张骞","霍去病","杨仆"] { XCTAssertNil(alive(r,name),name) }
        XCTAssertFalse(try war(r,"han_133","xiongnu_133"))
        try tick(r,-133,6,2)
        check(r,mayi)
        XCTAssertTrue(try war(r,"han_133","xiongnu_133"))
        try tick(r,-129,5,1)
        XCTAssertNotNil(alive(r,"卫青"))
        XCTAssertNil(alive(r,"张骞"))
        try tick(r,-127,3,1)
        check(r,north)
        let future = try XCTUnwrap(alive(r,"伊稚斜"))
        try tick(r,-126,2,1)
        XCTAssertNotNil(alive(r,"张骞"))
        XCTAssertEqual(HistoricalTransitions.leader(r,hun)?.id.asInt,future.id.asInt)
        try tick(r,-121,5,2)
        check(r,west)
        try tick(r,-119,6,2)
        check(r,mobei)
        try tick(r,-119,8,2)
        check(r,envoy)
        XCTAssertFalse(Alliances.areAllies(r,han,wusun))
        try tick(r,-87,2,2)
        XCTAssertEqual(HistoricalTransitions.leader(r,han)?.identity.name.optionalString,"刘弗陵")
    }

    func testMayiTreatyAndPendingParticipantLoss() throws {
        let engine = try start("hanwu_133bce")
        let r = engine.run
        focus(r,on:[mayi,north,west])
        XCTAssertTrue(HistoricalEvents.setEventControl(r,mode:"decide").ok)
        try tick(r,-133,6,2)
        XCTAssertEqual(HistoricalEvents.pendingModal(r)?.id,mayi)
        let pending = try engine.save()
        XCTAssertTrue(HistoricalEvents.resolveChoice(r,eventId:mayi,choiceIndex:1).ok)
        try tick(r,-127,3,2)
        XCTAssertTrue(r.regimes.firedEvents[north].isNull)
        XCTAssertFalse(try war(r,"han_133","xiongnu_133"))
        let restored = try NativeEngine(world:pending)
        restored.enableAppRules()
        let other = restored.run
        People.die(other,try XCTUnwrap(alive(other,"王恢")))
        let result = HistoricalEvents.resolveChoice(other,eventId:mayi,choiceIndex:0)
        XCTAssertTrue(result.reason.contains("王恢"))
        XCTAssertTrue(other.regimes["historyChoices"][mayi].isNull)
        XCTAssertFalse(try war(other,"han_133","xiongnu_133"))
    }

    func testAgeEvidenceAcrossNationFamilyAndUserChange() throws {
        let engine = try start("zhanguo_260bce")
        let r = engine.run
        let p = try XCTUnwrap(alive(r,"魏圉"))
        let id = p.id.asInt
        let info = try JS.parse(XCTUnwrap(engine.nationInfo(4)))
        XCTAssertEqual(info.ruler["ageEvidence"].optionalString,"unknown")
        XCTAssertEqual(try JS.parse(XCTUnwrap(engine.nationInfo(8))).ruler["ageEvidence"].optionalString,"collective")
        let tree = try JSONDecoder().decode(FamilyTree.self,from:XCTUnwrap(engine.familyTree(String(p.familyId.asInt))))
        XCTAssertEqual(tree.byId[id]?.ageEvidence,"unknown")
        let saved = try NativeEngine(world:engine.save())
        saved.enableAppRules()
        XCTAssertEqual(try JS.parse(XCTUnwrap(saved.nationInfo(4))).ruler["ageEvidence"].optionalString,"unknown")
        XCTAssertTrue(saved.renamePerson(id,first:nil,last:nil,age:39).ok)
        let changed = try JS.parse(XCTUnwrap(saved.nationInfo(4)))
        XCTAssertEqual(changed.ruler.age.asInt,39)
        XCTAssertEqual(changed.ruler["ageEvidence"].optionalString,"simulation")
        let legacy = try XCTUnwrap(People.person(saved.run,id))
        legacy.delete("historicalAgeEvidence")
        XCTAssertTrue(try JS.parse(XCTUnwrap(saved.nationInfo(4))).ruler["ageEvidence"].isNull)
    }
}
