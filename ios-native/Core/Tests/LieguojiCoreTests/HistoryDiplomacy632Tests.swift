import Foundation
import XCTest
@testable import LieguojiCore

final class HistoryDiplomacy632Tests: XCTestCase {
    private func start(_ id: String, route: String = "historical", control: String = "historical") throws -> NativeEngine {
        let scene = try XCTUnwrap(HistoricalScenarios.scenario(id: id))
        let inputs = try NativeCreationTests.inputs()
        HistoricalBasemaps.loadAtlasDirectory(NativeCreationTests.resources.appendingPathComponent("HistoricalAtlas"))
        var options = NativeCreation.Options(
            seed: "diplomacy625-\(id)", template: "continents", count: scene.nations.count,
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

    func testAugust1914EscalatesInDateOrder() throws {
        let engine = try start("ww1_1914")
        let r = engine.run
        var expected: Set<String> = [pair("austria_hungary", "serbia"), pair("germany", "russia")]
        XCTAssertEqual(wars(r), expected)
        XCTAssertEqual(try kind(r, "germany", "belgium"), "争端对峙")
        XCTAssertEqual(try kind(r, "germany", "switzerland"), "武装中立")
        engine.advance(days: 1)
        XCTAssertEqual(wars(r), expected)
        engine.advance(days: 1)
        XCTAssertEqual(r.life.currentDate.day.asInt, 3)
        expected.insert(pair("germany", "france"))
        XCTAssertEqual(wars(r), expected)
        engine.advance(days: 1)
        XCTAssertEqual(r.life.currentDate.day.asInt, 4)
        expected.formUnion([pair("germany", "belgium"), pair("britain", "germany")])
        XCTAssertEqual(wars(r), expected)
        XCTAssertEqual(try kind(r, "germany", "belgium"), "交战")
        engine.advance(days: 2)
        expected.insert(pair("austria_hungary", "russia"))
        expected.insert(pair("serbia", "germany"))
        XCTAssertEqual(wars(r), expected)
    }

    func testSeptember1939ResponseSurvivesSaveAndOnlyFiresOnce() throws {
        let engine = try start("ww2_europe_1939")
        var expected: Set<String> = [pair("germany", "poland"), pair("slovakia", "poland")]
        XCTAssertEqual(wars(engine.run), expected)
        XCTAssertEqual(try kind(engine.run, "uk", "poland"), "防务协定")
        XCTAssertTrue(engine.run.regimes["historyChoices"]["fall_weiss_1939"]["historical"].isTruthy)
        engine.advance(days: 1)
        XCTAssertEqual(wars(engine.run), expected)
        let restored = try NativeEngine(world: engine.save())
        restored.enableAppRules()
        restored.advance(days: 1)
        let r = restored.run
        XCTAssertEqual(r.life.currentDate.day.asInt, 3)
        expected.formUnion([pair("uk", "germany"), pair("france", "germany")])
        XCTAssertEqual(wars(r), expected)
        let count = r.nativeWars.campaigns.length
        HistoricalEvents.tickDay(r)
        XCTAssertEqual(r.nativeWars.campaigns.length, count)
    }

    func testPolishNegotiationDoesNotDragInBritainOrFrance() throws {
        let engine = try start("ww2_europe_1939", control: "decide")
        let r = engine.run
        XCTAssertEqual(r.regimes.pendingEvent.id.optionalString, "fall_weiss_1939")
        XCTAssertTrue(HistoricalEvents.resolveChoice(r, eventId: "fall_weiss_1939", choiceIndex: 1).ok)
        XCTAssertFalse(r.regimes["historyChoices"]["fall_weiss_1939"]["historical"].isTruthy)
        _ = HistoricalEvents.setEventControl(r, mode: "historical")
        engine.advance(days: 3)
        XCTAssertEqual(r.life.currentDate.day.asInt, 4)
        XCTAssertTrue(wars(r).isEmpty)
    }

    func testNoForcedResponseOnSandboxOrLegacyRuns() throws {
        let engine = try start("ww1_1914", route: "sandbox", control: "random")
        let r = engine.run
        let opening = wars(r)
        HistoricalDiplomacy.advance(r, year: 1914, month: 8, day: 3)
        XCTAssertEqual(wars(r), opening)
        r.regimes.historicalRoute = JS("historical")
        r.regimes.delete("historyRevision")
        HistoricalDiplomacy.advance(r, year: 1914, month: 8, day: 3)
        XCTAssertEqual(wars(r), opening)
    }

    func testKoreanTheaterSeparatesCrossingAndFirstContact() throws {
        let engine = try start("korean_1950")
        let r = engine.run
        var expected: Set<String> = [pair("dprk", "rok"), pair("dprk", "usa_un"),
                                     pair("vietminh_1950", "french_ic_1950")]
        XCTAssertEqual(wars(r), expected)
        XCTAssertEqual(try kind(r, "dprk", "ussr"), "军援协助")
        XCTAssertEqual(try kind(r, "usa_un", "japan_sc"), "军援协助")
        engine.advance(days: 5)
        XCTAssertEqual(wars(r), expected)
        engine.advance(days: 1)
        expected.insert(pair("prc", "rok"))
        XCTAssertEqual(r.life.currentDate.day.asInt, 25)
        XCTAssertEqual(wars(r), expected)
        engine.advance(days: 7)
        expected.insert(pair("prc", "usa_un"))
        XCTAssertEqual(r.life.currentDate.month.asInt, 11)
        XCTAssertEqual(r.life.currentDate.day.asInt, 1)
        XCTAssertEqual(wars(r), expected)
    }

    func testColdWarGuaranteesAndRegionalConflict() throws {
        let engine = try start("coldwar_1950")
        let r = engine.run
        XCTAssertTrue(wars(r).isEmpty)
        XCTAssertEqual(try kind(r, "usa", "uk"), "同盟")
        for other in ["west_europe", "japan", "australia"] {
            XCTAssertNotEqual(try kind(r, "usa", other), "同盟")
        }
        engine.advance(days: 23)
        XCTAssertTrue(wars(r).isEmpty)
        engine.advance(days: 1)
        XCTAssertEqual(wars(r), [pair("korea_north", "korea_south")])
        engine.advance(days: 2)
        XCTAssertEqual(wars(r), [pair("korea_north", "korea_south"), pair("usa", "korea_north")])
    }

    func testCubaReceivesAidOutsideWarsawPact() throws {
        let engine = try start("cuban_1962")
        let r = engine.run
        XCTAssertTrue(wars(r).isEmpty)
        XCTAssertEqual(try kind(r, "usa_1962", "japan_1962"), "防务协定")
        XCTAssertEqual(try kind(r, "usa_1962", "australia_1962"), "防务协定")
        XCTAssertEqual(try kind(r, "ussr_1962", "poland_1962"), "同盟")
        XCTAssertEqual(try kind(r, "ussr_1962", "cuba_1962"), "军援协助")
    }

    func testEconomicPartnersAndSupportersStayOutOfWar() throws {
        let engine = try start("modern_2025")
        let r = engine.run
        XCTAssertEqual(wars(r), [pair("russia", "ukraine")])
        XCTAssertEqual(try kind(r, "usa", "ukraine"), "军援协助")
        XCTAssertNotEqual(try kind(r, "russia", "brazil"), "同盟")
        XCTAssertNotEqual(try kind(r, "russia", "china"), "同盟")
        XCTAssertEqual(try kind(r, "usa", "japan"), "防务协定")
    }
}
