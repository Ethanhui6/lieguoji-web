import Foundation
import XCTest
@testable import LieguojiCore

final class HistoryCampaign632Tests: XCTestCase {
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
            seed: "campaign632-\(id)", template: "continents", count: scenario.nations.count,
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

    func testLiveCampaignBridgeIndexesActualWarsawWithRuntimeNationIDs() throws {
        let engine = try start("ww2_europe_1939")
        let r = engine.run
        let de = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "germany"))
        let pl = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "poland"))
        XCTAssertNotEqual(de, "germany")
        let day = r.world.day.asInt
        let window = try XCTUnwrap(TheaterCommandAI.campaignWindow(r, nationId: de, day: day))
        XCTAssertEqual(window.objectives.map(\.id), ["de_western_flank"])
        XCTAssertNil(TheaterCommandAI.campaignWindow(r, nationId: pl, day: day))
        let capitalID = try XCTUnwrap(r.world.nations.asArray.first { $0.id.asString == pl }?.capitalId.optionalString)
        let capital = try XCTUnwrap(r.world.cities.asArray.first { $0.id.optionalString == capitalID })
        let pid = capital.provinceId.asString
        let province = try XCTUnwrap(r.world.provinces.asArray.first { $0.id.asString == pid })
        XCTAssertEqual(province.controller.optionalString, pl)
        XCTAssertTrue([capital.name.optionalString, province.name.optionalString].contains { $0?.contains("华沙") ?? false })
        let soa = WorldSoA.shared(for: r)
        TheaterCommandAI.dailyBridgeTick(r, soa: soa, space: Armies.space(r))
        let targets = r.regimes.theaterPlans[de].campaignTargets
        XCTAssertTrue(targets.asArray.contains { $0.asString == pid }, "开局实际目标未包含华沙")
        XCTAssertTrue(r.regimes.theaterPlans[pl].campaignTargets.asArray.isEmpty)
        XCTAssertNil(TheaterCommandAI.campaignWindow(r, nationId: de, day: day + 721))
        r.regimes.historicalRoute = JS("sandbox")
        XCTAssertNil(TheaterCommandAI.campaignWindow(r, nationId: de, day: day))
        r.regimes.historicalRoute = JS("historical")
        r.regimes.delete("historyRevision")
        XCTAssertNil(TheaterCommandAI.campaignWindow(r, nationId: de, day: day))
    }

    func testSameNationInDifferentStartYearsRequiresCorrectChoice() throws {
        let engine = try start("ww1_1914")
        let r = engine.run
        let de = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "germany"))
        XCTAssertNil(TheaterCommandAI.campaignWindow(r, nationId: de, day: r.world.day.asInt))
        engine.advance(days: 3)
        let window = try XCTUnwrap(TheaterCommandAI.campaignWindow(r, nationId: de, day: r.world.day.asInt))
        XCTAssertEqual(window.elapsed, 0)
        XCTAssertEqual(window.objectives.map(\.id), ["de_western_flank"])
        let fr = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "france"))
        XCTAssertNil(TheaterCommandAI.campaignWindow(r, nationId: fr, day: r.world.day.asInt),
                     "法国不能因为国号相同就接到拿破仑时期的目标")
    }

    func testRuntimeOwnerIDStillProtectsTheCapitalAndRejectsNeutralTargets() throws {
        let engine = try start("sengoku_1560")
        let r = engine.run
        let oda = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "oda"))
        let imagawa = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "imagawa"))
        let neutral = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "ashikaga"))
        let ukita = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "ukita"))
        XCTAssertNil(TheaterCommandAI.campaignWindow(r, nationId: ukita, day: 1))
        let window = try XCTUnwrap(TheaterCommandAI.campaignWindow(r, nationId: oda, day: 1))
        XCTAssertEqual(window.objectives.map(\.id), ["sengoku_kyoto_axis"])
        func scores(threatened: Bool) -> [Int: Double] {
            let sample: [TheaterCommandAI.ProvinceSnapshot] = [
                .init(index: 0, ownerNationId: oda, isCapital: true, x: 0, y: 0, neighbors: threatened ? [1] : [2]),
                .init(index: 1, ownerNationId: imagawa, x: 1, y: 0, neighbors: [0]),
                .init(index: 2, ownerNationId: neutral, x: 0, y: 1, neighbors: [0]),
            ]
            return TheaterCommandAI.evaluateHistoricalCampaignObjectivesFast(
                nationId: oda, day: 1, enemyNations: [imagawa], provinces: sample,
                provinceNames: [0: "清洲", 1: "骏府", 2: "京都"], prematchedProvs: nil,
                scopedObjectives: window.objectives
            )
        }
        XCTAssertEqual(Set(scores(threatened: false).keys), [1])
        XCTAssertTrue(scores(threatened: true).isEmpty)
    }
}
