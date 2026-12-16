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

    func testSuccessorWithoutAHouseDoesNotAdoptTheOutgoingRulersSurname() throws {
        let engine = try start("coldwar_1950")
        let r = engine.run
        let nation = r.world.nations[1].id.asString
        let pid = r.people.nations[nation].leaderId.asInt
        let next = try XCTUnwrap(HistoricalRoster.peekNextSuccessor(r, nationId: nation, excludingPersonId: pid))
        XCTAssertEqual(next.identity.name.optionalString, "尼基塔·赫鲁晓夫")
        XCTAssertEqual(next.familyId.asInt, 0)
        XCTAssertEqual(next.originalFamilyId.asInt, 0)
        let restored = try NativeEngine(world: engine.save())
        let again = try XCTUnwrap(HistoricalRoster.peekNextSuccessor(restored.run, nationId: nation, excludingPersonId: pid))
        XCTAssertEqual(again.id.asInt, next.id.asInt)
        XCTAssertEqual(again.familyId.asInt, 0)
        XCTAssertFalse(HistoricalRoster.establishesParent("储位人选", name: "溥仪", title: "皇帝"))
        XCTAssertFalse(HistoricalRoster.establishesParent("养子·米泽藩祖", name: "景虎", title: "当主"))
        XCTAssertFalse(HistoricalRoster.establishesParent("载沣之长子，光绪帝之侄", name: "载湉", title: "光绪帝"))
        XCTAssertTrue(HistoricalRoster.establishesParent("次子", name: "玛丽亚一世", title: "女王"))
    }

    func testMinisterDoesNotBecomeAnUnrelatedHouseHeadOnEntryOrReload() throws {
        let engine = try start("coldwar_1950")
        let saved = engine.save()
        let reloaded = try NativeEngine(world: saved)
        for r in [engine.run, reloaded.run] {
            let nid = r.world.nations[8].id.asString
            let sid = r.people.nations[nid].id.asInt
            let matches = r.kin.persons.objectValues.filter { $0.identity.name.optionalString == "池田勇人" }
            XCTAssertEqual(matches.count, 1)
            let p = try XCTUnwrap(matches.first)
            let pid = p.id.asInt
            XCTAssertEqual(p.lastName.optionalString, "池田")
            XCTAssertEqual(p.stateId.asInt, sid)
            XCTAssertEqual(r.people.persons[String(pid)].nationId.optionalString, nid)
            XCTAssertEqual(p.historicalTitle.optionalString, "大藏大臣")
            XCTAssertTrue(Offices.book(r, nid).assignments.asArray.contains {
                $0.officeId.optionalString == "Steward" && $0.holderId.asInt == pid
            })
            XCTAssertEqual(p.familyId.asInt, 0)
            XCTAssertEqual(p.originalFamilyId.asInt, 0)
            XCTAssertTrue(r.kin.families.objectValues.contains {
                $0.stateId.asInt == sid && $0.surname.optionalString == "丰田"
            })
            for family in r.kin.families.objectValues {
                XCTAssertFalse(family.memberIds.asArray.contains { $0.asInt == pid })
                XCTAssertNotEqual(family.headId.asInt, pid)
                XCTAssertNotEqual(family.heirId.asInt, pid)
            }
        }
    }

    func testExistingMinisterCanAssumeOfficeWithoutBorrowingTheRulingFamily() throws {
        let engine = try start("china_1937")
        let r = engine.run
        let nid = r.world.nations[0].id.asString
        let leader = try XCTUnwrap(People.person(r, r.people.nations[nid].leaderId.asInt))
        let minister = try XCTUnwrap(r.kin.persons.objectValues.first { $0.identity.name.optionalString == "蒋中正" })
        let pid = minister.id.asInt
        XCTAssertEqual(leader.identity.name.optionalString, "林森")
        XCTAssertEqual(minister.familyId.asInt, 0)
        // 确认名册中明列的同姓世家未被一并移除。
        let chen = try XCTUnwrap(r.kin.persons.objectValues.first { $0.identity.name.optionalString == "陈诚" })
        let house = r.kin.families[String(chen.familyId.asInt)]
        XCTAssertEqual(house.surname.optionalString, "陈")
        XCTAssertTrue(house.memberIds.asArray.contains { $0.asInt == chen.id.asInt })
        r.life.currentDate.year = JS(7)
        XCTAssertEqual(HistoricalEra.displayYear(r), 1943)
        XCTAssertTrue(People.resolveKnownSuccession(r, nid, leader, cause: "succession"))
        let reloaded = try NativeEngine(world: engine.save())
        for run in [r, reloaded.run] {
            XCTAssertEqual(run.kin.persons.objectValues.filter { $0.identity.name.optionalString == "蒋中正" }.count, 1)
            XCTAssertEqual(run.people.nations[nid].leaderId.asInt, pid)
            let reign = try XCTUnwrap(run.chronicle.leaders[nid].asArray.last?.id.optionalString)
            XCTAssertEqual(run.sovereignty.reigns[reign].asInt, pid)
            let p = try XCTUnwrap(People.person(run, pid))
            XCTAssertEqual(p.stateId.asInt, run.people.nations[nid].id.asInt)
            XCTAssertEqual(p.familyId.asInt, 0)
            XCTAssertEqual(p.originalFamilyId.asInt, 0)
        }
    }
}
