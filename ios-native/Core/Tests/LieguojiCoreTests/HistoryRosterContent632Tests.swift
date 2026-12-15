import Foundation
import XCTest
@testable import LieguojiCore

final class HistoryRosterContent632Tests: XCTestCase {
    func testJapanDeferredAppointmentsAndSuccessionSurviveReload() throws {
        defer {
            Session.uninstall()
            UnitKinds.enabled = false
            DeclarationEngine.temper = nil
            DeclarationEngine.pact = nil
            DeclarationEngine.stance = nil
            ArmyAutonomy.temper = nil
        }
        let sc = try XCTUnwrap(HistoricalScenarios.scenario(id: "sengoku_1560"))
        let inputs = try NativeCreationTests.inputs()
        HistoricalBasemaps.loadAtlasDirectory(NativeCreationTests.resources.appendingPathComponent("HistoricalAtlas"))
        var options = NativeCreation.Options(
            seed: "japan-626", template: "continents", count: sc.nations.count,
            cityCount: sc.provinceCount, relations: "historical", naming: "historical-names", cultures: []
        )
        options.historicalScenario = sc
        options.historicalRoute = "historical"
        let built = try NativeCreation.generate(options, inputs: inputs, worldId: "world626", runId: "run626")
        let opening = try NativeEngine(world: Data(built.json.utf8))
        let game = try NativeEngine(world: opening.save())
        let r = game.run
        let oda = r.world.nations[0].id.asString
        let date = r.world.nations[9].id.asString
        let saito = r.world.nations[12].id.asString
        let kitabatake = r.world.nations[18].id.asString
        func entries(_ name: String) -> [JS] {
            r.kin.persons.objectValues.filter { $0.identity.name.optionalString == name }
        }
        for name in ["朝仓宗滴", "竹中半兵卫", "明智光秀", "伊达政宗", "织田秀信", "片仓景纲", "德川秀忠"] {
            XCTAssertTrue(entries(name).isEmpty, name)
        }
        XCTAssertEqual(entries("九鬼嘉隆").count, 1)
        XCTAssertEqual(entries("九鬼嘉隆").first?.stateId.asInt, r.people.nations[kitabatake].id.asInt)
        XCTAssertNil(HistoricalRoster.popNextSuccessor(r, nationId: oda, excludingPersonId: 0))
        XCTAssertEqual(r.regimes.historicalSuccessors[oda][1].name.optionalString, "织田秀信")
        XCTAssertEqual(r.regimes.historicalSuccessors[date][1].birthYear.safeOptionalInt, 1567)
        XCTAssertEqual(HistoricalRoster.admitDueNotables(r), 0)
        r.life.currentDate.year = JS(3)
        XCTAssertEqual(HistoricalRoster.admitDueNotables(r), 1)
        let takenaka = try XCTUnwrap(entries("竹中半兵卫").first)
        XCTAssertEqual(takenaka.stateId.asInt, r.people.nations[saito].id.asInt)
        XCTAssertEqual(takenaka.age.asInt, 18)
        takenaka.isAlive = JS(false)
        XCTAssertEqual(HistoricalRoster.admitDueNotables(r), 0)
        XCTAssertEqual(entries("竹中半兵卫").count, 1)
        // 把织田领地全部转出，明智光秀和黑田官兵卫不能被塞给占领者。
        for p in r.world.provinces.asArray where p.controller.optionalString == oda { p.controller = JS(saito) }
        r.life.currentDate.year = JS(23)
        HistoricalRoster.admitDueNotables(r)
        XCTAssertTrue(entries("明智光秀").isEmpty)
        XCTAssertTrue(entries("黑田官兵卫").isEmpty)
        XCTAssertFalse(takenaka.isAlive.asBool)
        XCTAssertEqual(entries("竹中半兵卫").count, 1)
        XCTAssertEqual(HistoricalRoster.popNextSuccessor(r, nationId: date, excludingPersonId: 0)?.identity.name.optionalString, "伊达辉宗")
        XCTAssertNil(HistoricalRoster.popNextSuccessor(r, nationId: date, excludingPersonId: 0))
        r.life.currentDate.year = JS(25)
        let masamune = try XCTUnwrap(HistoricalRoster.popNextSuccessor(r, nationId: date, excludingPersonId: 0))
        XCTAssertEqual(masamune.identity.name.optionalString, "伊达政宗")
        XCTAssertEqual(masamune.age.asInt, 17)
    }
}
