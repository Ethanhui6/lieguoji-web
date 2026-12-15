import Foundation
import XCTest
@testable import LieguojiCore

final class HistoryCoalitions632Tests: XCTestCase {
    private func start(_ id: String, route: String = "historical", control: String = "historical") throws -> NativeEngine {
        let scene = try XCTUnwrap(HistoricalScenarios.scenario(id: id))
        let inputs = try NativeCreationTests.inputs()
        HistoricalBasemaps.loadAtlasDirectory(NativeCreationTests.resources.appendingPathComponent("HistoricalAtlas"))
        var options = NativeCreation.Options(
            seed: "coalitions632-\(id)", template: "continents", count: scene.nations.count,
            cityCount: scene.provinceCount, relations: "historical", naming: "historical-names", cultures: []
        )
        options.historicalScenario = scene
        options.historicalRoute = route
        options.eventControl = control
        let made = try NativeCreation.generate(options, inputs: inputs, worldId: "world-\(id)", runId: "run-\(id)")
        let engine = try NativeEngine(world: Data(made.json.utf8))
        engine.enableAppRules()
        XCTAssertGreaterThanOrEqual(engine.run.regimes["historyRevision"].safeOptionalInt ?? 0, 624)
        return engine
    }

    override func tearDown() {
        Session.uninstall()
        UnitKinds.enabled = false
        DeclarationEngine.temper = nil
        DeclarationEngine.pact = nil
        DeclarationEngine.stance = nil
        ArmyAutonomy.temper = nil
        super.tearDown()
    }

    private func pair(_ a: String, _ b: String) -> String { [a, b].sorted().joined(separator: "/") }

    private func wars(_ r: JS) -> Set<String> {
        var result = Set<String>()
        for rel in r.world.statecraft.relations.asArray where rel.status.optionalString == "war" {
            let left = rel.a.asString, right = rel.b.asString
            let key = pair(r.regimes.historicalSpecIds[left].optionalString ?? left,
                           r.regimes.historicalSpecIds[right].optionalString ?? right)
            XCTAssertTrue(r.nativeWars.campaigns.asArray.contains {
                $0.endedTick.isNull && Wars.coversPair($0, r.nativeWars, left, right)
            }, "没有实际战役的交战关系 \(key)")
            result.insert(key)
        }
        return result
    }

    private func kind(_ r: JS, _ left: String, _ right: String) throws -> String? {
        let a = try XCTUnwrap(HistoricalEvents.nationId(r, specId: left))
        let b = try XCTUnwrap(HistoricalEvents.nationId(r, specId: right))
        return HistoricalDiplomacy.links(r, nationId: a).first { $0.partnerId == b }?.kind
    }

    // 远期事件隔离到指定日期，其余相关测试用真实每日推演。
    private func reach(_ r: JS, scenario: String, date: DiplomacyCalendar.D, allow: [String]) throws {
        let sc = try XCTUnwrap(HistoricalScenarios.scenario(id: scenario))
        let base = DiplomacyCalendar.dayNumber((sc.year, sc.startMonth ?? 1, sc.startDay ?? 1))
        r.life.currentDate.year = JS(date.year - sc.year + 1)
        r.life.currentDate.month = JS(date.month)
        r.life.currentDate.day = JS(date.day)
        r.world.day = JS(DiplomacyCalendar.dayNumber(date) - base)
        for e in HistoricalEvents.allEvents where e.scenarioIds.contains(scenario) && !allow.contains(e.id) {
            r.regimes.firedEvents[e.id] = JS(1)
        }
        HistoricalEvents.tickDay(r)
    }

    func testOkehazamaPreservesTripleAllianceWithoutInventingThreeOtherFronts() throws {
        let engine = try start("sengoku_1560", control: "decide")
        let r = engine.run
        var expected: Set<String> = [pair("oda", "imagawa"), pair("oda", "matsudaira"),
                                     pair("takeda", "uesugi"), pair("amago", "mori")]
        XCTAssertEqual(wars(r), expected)
        XCTAssertEqual(try kind(r, "hojo", "uesugi"), "争端对峙")
        XCTAssertEqual(try kind(r, "imagawa", "hojo"), "同盟")
        XCTAssertEqual(try kind(r, "imagawa", "takeda"), "同盟")
        let im = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "imagawa"))
        let ma = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "matsudaira"))
        XCTAssertEqual(Vassals.overlord(r, ma), im)
        XCTAssertTrue(HistoricalEvents.resolveChoice(r, eventId: "okehazama_1560", choiceIndex: 0).ok)
        XCTAssertNil(Vassals.overlord(r, ma))
        XCTAssertEqual(wars(r), expected)
        _ = HistoricalEvents.setEventControl(r, mode: "historical")
        let gates = ["odawara_hojo_1564", "kiyosu_alliance_1562"]
        try reach(r, scenario: "sengoku_1560", date: (1561, 3, 2), allow: gates)
        expected.insert(pair("hojo", "uesugi"))
        XCTAssertEqual(wars(r), expected)
        try reach(r, scenario: "sengoku_1560", date: (1562, 1, 10), allow: gates)
        expected.remove(pair("oda", "matsudaira"))
        XCTAssertEqual(wars(r), expected)
        XCTAssertEqual(try kind(r, "oda", "matsudaira"), "同盟")
        XCTAssertEqual(try kind(r, "imagawa", "takeda"), "同盟")
    }

    func testBohemianRevoltDoesNotBreakDutchTruce() throws {
        let r = try start("thirty_years_1618").run
        let revolt = pair("habsburg", "bohemia")
        XCTAssertEqual(wars(r), [revolt, pair("poland_1618", "russia_1618")])
        XCTAssertEqual(try kind(r, "habsburg", "spain"), "同盟")
        XCTAssertEqual(try kind(r, "spain", "netherlands"), "停战协议")
        HistoricalDiplomacy.advance(r, year: 1618, month: 12, day: 11)
        XCTAssertEqual(wars(r), [revolt])
        HistoricalDiplomacy.advance(r, year: 1619, month: 10, day: 8)
        XCTAssertEqual(try kind(r, "habsburg", "bavaria"), "防务协定")
        try reach(r, scenario: "thirty_years_1618", date: (1621, 4, 8), allow: ["v39_ty_02_dutch_truce_end"])
        XCTAssertEqual(wars(r), [revolt])
        try reach(r, scenario: "thirty_years_1618", date: (1621, 4, 9), allow: ["v39_ty_02_dutch_truce_end"])
        XCTAssertEqual(wars(r), [revolt, pair("spain", "netherlands")])
    }

    func testPrussiaDoesNotMobilizePolandOrFutureOpponentsOnAugust29() throws {
        let engine = try start("seven_years_1756")
        let r = engine.run
        var expected: Set<String> = [pair("britain", "france")]
        XCTAssertEqual(wars(r), expected)
        XCTAssertEqual(try kind(r, "prussia", "poland_saxony"), "局部冲突")
        XCTAssertEqual(try kind(r, "britain", "prussia"), "同盟")
        XCTAssertEqual(try kind(r, "britain", "portugal_1756"), "防务协定")
        for (y, m, d, spec) in [(1756, 10, 1, "austria"), (1757, 5, 1, "france"),
                                (1757, 6, 29, "russia"), (1757, 9, 13, "sweden")] {
            HistoricalDiplomacy.advance(r, year: y, month: m, day: d)
            expected.insert(pair("prussia", spec))
            XCTAssertEqual(wars(r), expected)
        }
    }

    func testLegacyPacificEffectsAreCompleteAndNeverAppliedTwice() throws {
        let engine = try start("pacific_1941", control: "decide")
        let r = engine.run
        let id = "v39_pf_01_pearl_harbor"
        let actual = try XCTUnwrap(HistoricalEvents.allEvents.first { $0.id == id }?.choices.first { $0.isHistorical })
        XCTAssertFalse(actual.effectCode.contains("war:japan:malaya_uk:"))
        r.regimes.delete("historyRevision")
        XCTAssertTrue(HistoricalEvents.resolveChoice(r, eventId: id, choiceIndex: 0).ok)
        let expected = Set(["roc", "cpc_1941", "usa", "malaya_uk", "dutch_ei"].map { pair("japan", $0) })
        XCTAssertEqual(wars(r), expected)
        HistoricalDiplomacy.advance(r, year: 1941, month: 12, day: 8)
        XCTAssertEqual(wars(r), expected)
    }

    func testEasternFrontStaggersFourStatesAndKeepsBulgariaOut() throws {
        let engine = try start("barbarossa_1941")
        let r = engine.run
        var expected: Set<String> = [pair("germany", "ussr"), pair("romania", "ussr"), pair("italy", "ussr"),
                                     pair("croatia", "ussr"), pair("germany", "uk"), pair("italy", "uk")]
        XCTAssertEqual(wars(r), expected)
        XCTAssertEqual(try kind(r, "germany", "bulgaria"), "同盟")
        XCTAssertEqual(try kind(r, "germany", "finland"), "军事协作")
        XCTAssertEqual(try kind(r, "uk", "ussr"), "外交接触")
        for (d, entrant) in [(23, "slovakia"), (24, ""), (25, "finland"), (26, ""), (27, "hungary")] {
            engine.advance(days: 1)
            XCTAssertEqual(r.life.currentDate.day.asInt, d)
            if !entrant.isEmpty { expected.insert(pair(entrant, "ussr")) }
            XCTAssertEqual(wars(r), expected)
        }
        HistoricalDiplomacy.advance(r, year: 1941, month: 7, day: 12)
        XCTAssertEqual(try kind(r, "uk", "ussr"), "防务协定")
        XCTAssertEqual(wars(r), expected)
    }

    func testPacificDecisionSurvivesReloadAndDoesNotMobilizeJapaneseDependencies() throws {
        let engine = try start("pacific_1941")
        var expected: Set<String> = [pair("japan", "roc"), pair("japan", "cpc_1941"), pair("japan", "usa")]
        XCTAssertEqual(wars(engine.run), expected)
        let restored = try NativeEngine(world: engine.save())
        restored.enableAppRules()
        restored.advance(days: 1)
        let r = restored.run
        for spec in ["malaya_uk", "dutch_ei", "india_uk", "burma_uk", "australia_ng"] {
            expected.insert(pair("japan", spec))
        }
        XCTAssertEqual(wars(r), expected)
        XCTAssertEqual(try kind(r, "japan", "thailand_1941"), "外交接触")
        HistoricalDiplomacy.advance(r, year: 1941, month: 12, day: 21)
        XCTAssertEqual(try kind(r, "japan", "thailand_1941"), "防务协定")
        XCTAssertEqual(wars(r), expected)
        HistoricalDiplomacy.advance(r, year: 1942, month: 1, day: 25)
        for spec in ["malaya_uk", "india_uk", "burma_uk"] { expected.insert(pair("thailand_1941", spec)) }
        XCTAssertEqual(wars(r), expected)
    }

    func testPacificAlternativeHasNoUSWarOrAmericanRetaliation() throws {
        let engine = try start("pacific_1941", control: "decide")
        let r = engine.run
        let china: Set<String> = [pair("japan", "roc"), pair("japan", "cpc_1941")]
        XCTAssertEqual(wars(r), china)
        XCTAssertTrue(HistoricalEvents.resolveChoice(r, eventId: "v39_pf_01_pearl_harbor", choiceIndex: 1).ok)
        _ = HistoricalEvents.setEventControl(r, mode: "historical")
        engine.advance(days: 1)
        XCTAssertEqual(wars(r), china.union([pair("japan", "dutch_ei"), pair("japan", "malaya_uk")]))
        let raid = try XCTUnwrap(HistoricalEvents.allEvents.first { $0.id == "v39_pf_07_doolittle_raid" })
        XCTAssertNotNil(HistoricalEvents.branchBlock(r, raid))
    }

    func testDecemberFirstScenarioKeepsTerritoriesOutUntilLocalDate() throws {
        let engine = try start("ww2_asia_1941")
        let r = engine.run
        var expected: Set<String> = [pair("japan", "roc"), pair("japan", "yanan")]
        XCTAssertEqual(wars(r), expected)
        XCTAssertEqual(try kind(r, "japan", "thailand"), "外交接触")
        engine.advance(days: 5)
        XCTAssertEqual(wars(r), expected)
        engine.advance(days: 1)
        expected.insert(pair("japan", "usa_pacific"))
        XCTAssertEqual(wars(r), expected)
        engine.advance(days: 1)
        for spec in ["uk_burma", "uk_malaya", "dutch_ei", "philippines"] { expected.insert(pair("japan", spec)) }
        XCTAssertEqual(wars(r), expected)
        XCTAssertEqual(try kind(r, "usa_pacific", "philippines"), "同盟")
        XCTAssertEqual(try kind(r, "roc", "yanan"), "同盟")
    }

    func testDdayAndBalkanArmisticesStayBilateral() throws {
        let r = try start("europe_1944").run
        var expected = Set(["usa", "uk", "ussr", "free_france", "italy_south", "yugoslav_part"].map { pair($0, "germany") })
        for state in ["usa", "uk", "italy_south"] { expected.insert(pair(state, "rsi_italy")) }
        for state in ["usa", "uk", "ussr"] {
            for other in ["romania_1944", "hungary_1944"] { expected.insert(pair(state, other)) }
        }
        for state in ["usa", "uk"] { expected.insert(pair(state, "bulgaria_1944")) }
        for state in ["ussr", "uk"] { expected.insert(pair(state, "finland_1944")) }
        XCTAssertEqual(wars(r), expected)
        let decisions = ["v39_e44_07_romania_bulgaria_flip", "v39_e44_08_finland_moscow_armistice"]
        try reach(r, scenario: "europe_1944", date: (1944, 8, 23), allow: decisions)
        for state in ["usa", "uk", "ussr"] { expected.remove(pair(state, "romania_1944")) }
        XCTAssertEqual(wars(r), expected)
        HistoricalDiplomacy.advance(r, year: 1944, month: 8, day: 24)
        expected.insert(pair("romania_1944", "germany"))
        XCTAssertEqual(wars(r), expected)
        XCTAssertEqual(try kind(r, "hungary_1944", "germany"), "同盟")
        try reach(r, scenario: "europe_1944", date: (1944, 9, 4), allow: decisions)
        HistoricalDiplomacy.advance(r, year: 1944, month: 9, day: 5)
        expected.remove(pair("finland_1944", "ussr"))
        expected.insert(pair("bulgaria_1944", "ussr"))
        XCTAssertEqual(wars(r), expected)
        HistoricalDiplomacy.advance(r, year: 1944, month: 9, day: 8)
        expected.insert(pair("bulgaria_1944", "germany"))
        XCTAssertEqual(wars(r), expected)
        HistoricalDiplomacy.advance(r, year: 1944, month: 9, day: 9)
        for state in ["usa", "uk", "ussr"] { expected.remove(pair(state, "bulgaria_1944")) }
        XCTAssertEqual(wars(r), expected)
        HistoricalDiplomacy.advance(r, year: 1944, month: 9, day: 19)
        expected.remove(pair("finland_1944", "uk"))
        XCTAssertEqual(wars(r), expected)
    }
}
