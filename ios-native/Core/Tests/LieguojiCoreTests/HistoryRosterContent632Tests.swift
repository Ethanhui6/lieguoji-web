import Foundation
import XCTest
@testable import LieguojiCore

final class HistoryRosterContent632Tests: XCTestCase {
    func testOfficialRowsByCountryAndHistoricalDate() throws {
        let all = HistoricalRoster.scenarios
        XCTAssertEqual(all.count, 38)
        XCTAssertEqual(all.values.reduce(0) { $0 + $1.count }, 538)
        for (id, nations) in all {
            XCTAssertEqual(Set(nations.map { $0.nationIndex }), Set(nations.indices), id)
            var seen = [String: Int]()
            for n in nations {
                for p in [n.founder] + n.notables + n.successors {
                    XCTAssertFalse(p.name.isEmpty, id)
                    let aliases = ["先辈", "先臣", "先贤", "旧部", "后裔", "遗弟子"]
                    XCTAssertFalse(aliases.contains { p.name.contains($0) }, "\(id) \(p.name)")
                    if let first = p.earliestYear, let last = p.deathYear {
                        XCTAssertLessThanOrEqual(first, last, "\(id) \(p.name)")
                    }
                    // 当代职务可以同名，罗马尼亚和保加利亚、普鲁士和荷兰也各有同名君主。
                    if id == "modern_2025" || (id == "ww1_1914" && p.name == "斐迪南一世")
                        || (id == "victorian_1836" && p.name == "威廉一世") { continue }
                    if let previous = seen[p.name] {
                        XCTAssertEqual(previous, n.nationIndex, "\(id) \(p.name)")
                    }
                    seen[p.name] = n.nationIndex
                }
            }
        }
        func country(_ id: String, _ index: Int) throws -> HistoricalNationRoster {
            try XCTUnwrap(all[id]?.first { $0.nationIndex == index })
        }
        let korea = try country("opium_1840", 3)
        XCTAssertEqual(korea.founder.name, "李烉")
        XCTAssertEqual(korea.founder.age, 12)
        XCTAssertEqual(korea.successors.first?.name, "李昪")
        let roc = try country("china_1937", 0)
        XCTAssertEqual(roc.founder.name, "林森")
        XCTAssertEqual(roc.successors.first?.earliestYear, 1943)
        XCTAssertEqual(roc.notables.filter { $0.name == "蒋中正" }.count, 1)
        let wu = try country("sanguo_208", 1)
        XCTAssertEqual(wu.founder.title, "讨虏将军")
        XCTAssertEqual(wu.successors.compactMap { $0.birthYear }, [243, 235, 242])
        XCTAssertFalse(wu.notables.contains { $0.name == "太史慈" })
        let tang = try country("tang_755", 0)
        XCTAssertEqual(tang.founder.age, 70)
        XCTAssertEqual(tang.notables.first { $0.name == "李愬" }?.earliestYear, 817)
        let brazil = try country("coldwar_1950", 10)
        XCTAssertEqual(brazil.successors.first?.name, "热图利奥·瓦加斯")
        XCTAssertFalse(brazil.notables.contains { $0.name == "胡安·庇隆" })
    }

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
