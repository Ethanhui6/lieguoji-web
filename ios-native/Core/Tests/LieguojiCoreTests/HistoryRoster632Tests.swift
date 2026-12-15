import Foundation
import XCTest
@testable import LieguojiCore

final class HistoryRoster632Tests: XCTestCase {
    private func start(_ id: String) throws -> NativeEngine {
        let scenario = try XCTUnwrap(HistoricalScenarios.scenario(id: id))
        let inputs = try NativeCreationTests.inputs()
        HistoricalBasemaps.loadAtlasDirectory(NativeCreationTests.resources.appendingPathComponent("HistoricalAtlas"))
        var options = NativeCreation.Options(
            seed: "roster623-\(id)", template: "continents", count: scenario.nations.count,
            cityCount: scenario.provinceCount, relations: "historical", naming: "historical-names", cultures: []
        )
        options.historicalScenario = scenario
        options.historicalRoute = "historical"
        let built = try NativeCreation.generate(options, inputs: inputs, worldId: "world-\(id)", runId: "run-\(id)")
        let engine = try NativeEngine(world: Data(built.json.utf8))
        engine.enableAppRules()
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

    private func checkAge(_ r: JS, _ name: String, _ age: Int) throws -> JS {
        let p = try XCTUnwrap(r.kin.persons.objectValues.first { $0.identity.name.optionalString == name })
        let record = r.life.persons[String(p.id.asInt)]
        XCTAssertEqual(p.age.safeOptionalInt, age, name)
        XCTAssertEqual(record.age.safeOptionalInt, age, name)
        XCTAssertEqual(record.initialAge.safeOptionalInt, age, name)
        XCTAssertEqual(People.yearSince(r, p.birthTime.asNumber), age, name)
        return p
    }

    func testRegentsDoNotReplaceChildMonarchsAndExactBirthdayIsPreserved() throws {
        let engine = try start("victorian_1836")
        let r = engine.run
        let queen = try checkAge(r, "伊莎贝拉二世", 5)
        XCTAssertEqual(queen.gender.asInt, 1)
        let spain = r.world.nations[9].id.asString
        XCTAssertEqual(queen.id.asInt, r.people.nations[spain].leaderId.asInt)
        XCTAssertEqual(r.regimes.historicalHeadOfGov[spain].name.optionalString, "玛丽亚·克里斯蒂娜")
        let brazil = r.world.nations[15].id.asString
        let pedro = try checkAge(r, "佩德罗二世", 10)
        XCTAssertEqual(pedro.id.asInt, r.people.nations[brazil].leaderId.asInt)
        XCTAssertEqual(r.regimes.historicalHeadOfGov[brazil].name.optionalString, "迪奥戈·费若")
        let start = People.start(r)
        let anniversary = DiplomacyCalendar.dayNumber((start.year, 10, 10)) - DiplomacyCalendar.dayNumber(start)
        let seconds = r.life.secondsPerDay.asNumber
        XCTAssertEqual(People.yearSince(r, queen.birthTime.asNumber, now: Double(anniversary - 1) * seconds), 5)
        XCTAssertEqual(People.yearSince(r, queen.birthTime.asNumber, now: Double(anniversary) * seconds), 6)
    }

    func testElderlyFounderAndHistoricalOfficeHolderRemainTheirOwnAges() throws {
        let engine = try start("barbarossa_1941")
        let r = engine.run
        _ = try checkAge(r, "菲利普·贝当", 85)
        let marshal = try checkAge(r, "卡尔·曼纳海姆", 74)
        let finland = r.world.nations[7].id.asString
        let next = try XCTUnwrap(HistoricalRoster.peekNextSuccessor(r, nationId: finland, excludingPersonId: 0))
        XCTAssertEqual(next.id.asInt, marshal.id.asInt, "兼任继承候选的名将须复用同一份人物档案")
        XCTAssertEqual(r.kin.persons.objectValues.filter { $0.identity.name.optionalString == "卡尔·曼纳海姆" }.count, 1)
    }

    func testQinQueueBlocksTheUnbornAcrossSaveAndPreservesOrderWithoutImperialEra() throws {
        let engine = try start("zhanguo_260bce")
        let r = engine.run
        let qin = r.world.nations[0].id.asString
        XCTAssertEqual(HistoricalEra.displayYear(r), -260)
        let honor = MonarchLore.honor(
            r, nationId: qin, reignId: "qin", order: 1, culture: "chinese", polity: "Kingdom",
            title: "秦昭襄王", person: nil, fallbackName: "嬴稷", reignYears: 6,
            deltaProvs: 4, avgSkill: 85, isActive: false
        )
        XCTAssertEqual(honor.eraName, "")
        XCTAssertEqual(honor.eraYearText, "")
        XCTAssertEqual(honor.styledName, "秦昭襄王 嬴稷")
        XCTAssertEqual(r.regimes.historicalSuccessors[qin].asArray.prefix(3).map { $0.name.asString }, ["嬴柱", "嬴子楚", "嬴政"])
        // 模拟前两名继承者都提前退出。队首待生，重复预览或消费均不得跳过。
        let queue = r.regimes.historicalSuccessors[qin]
        r.regimes.historicalSuccessors[qin] = .array(Array(queue.asArray.dropFirst(2)))
        let loaded = try NativeEngine(world: engine.save()).run
        XCTAssertNil(HistoricalRoster.peekNextSuccessor(loaded, nationId: qin, excludingPersonId: 0))
        XCTAssertNil(HistoricalRoster.popNextSuccessor(loaded, nationId: qin, excludingPersonId: 0))
        XCTAssertEqual(loaded.regimes.historicalSuccessors[qin][0].name.optionalString, "嬴政")
        XCTAssertFalse(loaded.kin.persons.objectValues.contains { $0.identity.name.optionalString == "嬴政" })
        loaded.life.currentDate.year = JS(14)
        XCTAssertEqual(HistoricalEra.displayYear(loaded), -247)
        let first = try XCTUnwrap(HistoricalRoster.peekNextSuccessor(loaded, nationId: qin, excludingPersonId: 0))
        let next = try XCTUnwrap(HistoricalRoster.popNextSuccessor(loaded, nationId: qin, excludingPersonId: 0))
        XCTAssertEqual(first.id.asInt, next.id.asInt)
        XCTAssertEqual(next.identity.name.optionalString, "嬴政")
        XCTAssertEqual(next.age.asInt, 12)
    }
}
