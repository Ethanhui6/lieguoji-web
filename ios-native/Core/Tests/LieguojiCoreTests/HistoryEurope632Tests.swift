import Foundation
import XCTest
@testable import LieguojiCore

final class HistoryEurope632Tests: XCTestCase {
    private func start(_ id: String, _ control: String = "historical") throws -> NativeEngine {
        let sc = try XCTUnwrap(HistoricalScenarios.scenario(id: id))
        let inputs = try NativeCreationTests.inputs()
        HistoricalBasemaps.loadAtlasDirectory(NativeCreationTests.resources.appendingPathComponent("HistoricalAtlas"))
        var opt = NativeCreation.Options(seed: "history-\(id)", template: "continents", count: sc.nations.count,
            cityCount: sc.provinceCount, relations: "historical", naming: "historical-names", cultures: [])
        opt.historicalScenario = sc
        opt.historicalRoute = "historical"
        opt.eventControl = control
        let made = try NativeCreation.generate(opt, inputs: inputs, worldId: id, runId: "new-\(id)")
        let game = try NativeEngine(world: Data(made.json.utf8))
        game.enableAppRules()
        return game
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

    func testSeparateCabinetAndPresidency() throws {
        let engine = try start("ww2_eve_1936")
        let r = engine.run
        let f = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "france"))
        let s = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "spain"))
        func advance(_ m: Int, _ d: Int) {
            r.life.currentDate.month = JS(m)
            r.life.currentDate.day = JS(d)
            HistoricalTransitions.advance(r, year: 1936, month: m, day: d)
        }
        advance(1, 23)
        XCTAssertEqual(r.regimes.historicalHeadOfGov[f].name.optionalString, "皮埃尔·赖伐尔")
        advance(1, 24)
        XCTAssertEqual(r.regimes.historicalHeadOfGov[f].name.optionalString, "阿尔贝·萨罗")
        advance(2, 19)
        XCTAssertEqual(r.regimes.historicalHeadOfGov[s].name.optionalString, "曼努埃尔·阿萨尼亚")
        advance(4, 8)
        XCTAssertEqual(HistoricalTransitions.leader(r, s)?.identity.name.optionalString, "迭戈·马丁内斯·巴里奥")
        advance(5, 10)
        XCTAssertEqual(r.regimes.historicalHeadOfGov[s].name.optionalString, "奥古斯托·巴尔西亚")
        advance(5, 11)
        XCTAssertEqual(HistoricalTransitions.leader(r, s)?.identity.name.optionalString, "曼努埃尔·阿萨尼亚")
        advance(5, 13)
        XCTAssertEqual(r.regimes.historicalHeadOfGov[s].name.optionalString, "圣地亚哥·卡萨雷斯·基罗加")
        let before = try engine.save()
        r.regimes.historicalHeadOfGov[f].name = JS("自行任命")
        advance(6, 4)
        XCTAssertEqual(r.regimes.historicalHeadOfGov[f].name.optionalString, "自行任命")
        let restored = try NativeEngine(world: before)
        restored.enableAppRules()
        HistoricalTransitions.advance(restored.run, year: 1936, month: 6, day: 4)
        XCTAssertEqual(restored.run.regimes.historicalHeadOfGov[f].name.optionalString, "莱昂·布鲁姆")
        XCTAssertEqual(HistoricalTransitions.leader(restored.run, f)?.identity.name.optionalString, "阿尔贝·勒布伦")
    }

    func testFinnishCommanderBecomesPresidentInAugust() throws {
        let game = try start("europe_1944")
        let r = game.run
        let f = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "finland_1944"))
        HistoricalTransitions.advance(r, year: 1944, month: 8, day: 3)
        XCTAssertEqual(HistoricalTransitions.leader(r, f)?.identity.name.optionalString, "里斯托·吕蒂")
        HistoricalTransitions.advance(r, year: 1944, month: 8, day: 4)
        XCTAssertEqual(HistoricalTransitions.leader(r, f)?.identity.name.optionalString, "卡尔·曼纳海姆")
        XCTAssertEqual(r.kin.persons.objectValues.filter {
            $0.stateId.asInt == r.people.nations[f].id.asInt && $0.identity.name.optionalString == "卡尔·曼纳海姆"
        }.count, 1)
    }
}
