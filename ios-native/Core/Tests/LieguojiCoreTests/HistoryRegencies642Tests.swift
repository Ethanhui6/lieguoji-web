import Foundation
import XCTest
@testable import LieguojiCore

final class HistoryRegencies642Tests: XCTestCase {
    private func start() throws -> NativeEngine {
        let sc = try XCTUnwrap(HistoricalScenarios.scenario(id: "napoleon_1812"))
        let inputs = try NativeCreationTests.inputs()
        HistoricalBasemaps.loadAtlasDirectory(NativeCreationTests.resources.appendingPathComponent("HistoricalAtlas"))
        var options = NativeCreation.Options(seed: "royal-1812", template: "continents", count: sc.nations.count,
            cityCount: sc.provinceCount, relations: "historical", naming: "historical-names", cultures: [])
        options.historicalScenario = sc
        options.historicalRoute = "historical"
        let built = try NativeCreation.generate(options, inputs: inputs, worldId: "regencies", runId: "kings")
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

    private struct Court {
        let key: String
        let sovereign: String
        let age: Int
        let regent: String
        let regentAge: Int
        let office: String
        let reign: String
    }

    private let courts = [
        Court(key: "britain", sovereign: "乔治三世", age: 74, regent: "乔治", regentAge: 49,
              office: "罗伯特·詹金逊", reign: "乔治四世"),
        Court(key: "portugal", sovereign: "玛丽亚一世", age: 77, regent: "若昂", regentAge: 45,
              office: "若昂", reign: "若昂六世"),
        Court(key: "sweden", sovereign: "卡尔十三世", age: 63, regent: "卡尔·约翰", regentAge: 49,
              office: "卡尔·约翰", reign: "卡尔十四世·贝尔纳多特")
    ]

    func testRegentsHoldNoInventedLocalOfficeAndAgesPersist() throws {
        let game = try start()
        let loaded = try NativeEngine(world: game.save())
        for r in [game.run, loaded.run] {
            for court in courts {
                let id = try XCTUnwrap(HistoricalEvents.nationId(r, specId: court.key))
                let leader = try XCTUnwrap(People.person(r, r.people.nations[id].leaderId.asInt))
                XCTAssertEqual(leader.identity.name.optionalString, court.sovereign)
                XCTAssertEqual(leader.age.asInt, court.age)
                XCTAssertEqual(r.chronicle.leaders[id].asArray.last?.name.optionalString, court.sovereign)
                let official = Regimes.activeHistoricalHeadOfGov(r, nationId: id,
                    currentLeaderId: leader.id.asInt, currentRulerName: court.sovereign)
                XCTAssertEqual(official?.name, court.office)
                let queue = r.regimes.historicalSuccessors[id]
                let regent = try XCTUnwrap(HistoricalRoster.peekNextSuccessor(r, nationId: id, excludingPersonId: leader.id.asInt))
                XCTAssertEqual(regent.id.asInt, queue[0].personId.asInt)
                XCTAssertEqual(regent.identity.name.optionalString, court.regent)
                XCTAssertEqual(regent.age.asInt, court.regentAge)
                XCTAssertEqual(r.life.persons[String(regent.id.asInt)].age.asInt, court.regentAge)
                XCTAssertEqual(regent.fatherId.asInt, court.key == "britain" ? leader.id.asInt : 0)
                XCTAssertEqual(regent.motherId.asInt, court.key == "portugal" ? leader.id.asInt : 0)
                XCTAssertEqual(regent.familyId.asInt == leader.familyId.asInt, court.key != "sweden")
                XCTAssertFalse(Offices.book(r, id).assignments.asArray.contains { $0.holderId.asInt == regent.id.asInt })
                XCTAssertFalse(r.kin.persons.objectValues.contains { $0.identity.name.optionalString == court.reign })
            }
            let uk = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "britain"))
            let cabinet = try XCTUnwrap(Offices.book(r, uk).assignments.asArray.first { $0.officeId.optionalString == "Chancellor" })
            let premier = try XCTUnwrap(People.person(r, cabinet.holderId.asInt))
            XCTAssertEqual(premier.identity.name.optionalString, "罗伯特·詹金逊")
            XCTAssertEqual(premier.age.asInt, 42)
            let appointments = Offices.book(r, uk).assignments.asArray
            for (key, name) in [("Steward", "尼古拉斯·范西塔特"), ("Marshal", "阿瑟·韦尔斯利")] {
                let position = try XCTUnwrap(appointments.first { $0.officeId.optionalString == key })
                XCTAssertEqual(People.person(r, position.holderId.asInt)?.identity.name.optionalString, name)
            }
            let posts = Regimes.book(r, uk).posts
            for (key, name) in [("admiral", "爱德华·佩柳"), ("envoy", "罗伯特·斯图尔特")] {
                let pid = posts[key].asInt
                XCTAssertEqual(People.person(r, pid)?.identity.name.optionalString, name)
                XCTAssertFalse(appointments.contains { $0.holderId.asInt == pid })
            }
            let france = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "france"))
            let kingOfRome = try XCTUnwrap(People.person(r, r.regimes.historicalSuccessors[france][0].personId.asInt))
            XCTAssertEqual(kingOfRome.identity.name.optionalString, "拿破仑·弗朗索瓦")
            XCTAssertEqual(kingOfRome.age.asInt, 1)
            XCTAssertEqual(kingOfRome.historicalTitle.optionalString, "罗马王")
            XCTAssertEqual(kingOfRome.fatherId.asInt, r.people.nations[france].leaderId.asInt)
            XCTAssertFalse(Offices.book(r, france).assignments.asArray.contains { $0.holderId.asInt == kingOfRome.id.asInt })
            for key in ["ottoman", "spain"] {
                let id = try XCTUnwrap(HistoricalEvents.nationId(r, specId: key))
                XCTAssertNil(HistoricalRoster.peekNextSuccessor(r, nationId: id, excludingPersonId: r.people.nations[id].leaderId.asInt))
                XCTAssertGreaterThan(r.regimes.historicalSuccessors[id].length, 0)
            }
            for absent in ["卡斯伯特·科林伍德", "维多利亚", "伊莎贝拉二世", "亚历山大二世", "弗朗茨·约瑟夫一世", "阿卜杜勒-迈吉德一世"] {
                XCTAssertFalse(r.kin.persons.objectValues.contains { $0.identity.name.optionalString == absent }, absent)
            }
            XCTAssertEqual(r.regimes.historicalFleets[uk].admirals.asArray.map { $0.name.asString }, ["爱德华·佩柳"])
        }
    }

    func testRegnalNamesAppearOnlyOnSuccessionAndReuseTheSamePerson() throws {
        let game = try start()
        let r = game.run
        for court in courts {
            let id = try XCTUnwrap(HistoricalEvents.nationId(r, specId: court.key))
            let previous = try XCTUnwrap(People.person(r, r.people.nations[id].leaderId.asInt))
            let pid = r.regimes.historicalSuccessors[id][0].personId.asInt
            XCTAssertGreaterThan(pid, 0)
            XCTAssertTrue(People.resolveKnownSuccession(r, id, previous, cause: "succession"))
            let saved = try NativeEngine(world: game.save())
            for run in [r, saved.run] {
                XCTAssertEqual(run.people.nations[id].leaderId.asInt, pid)
                XCTAssertEqual(run.people.persons[String(pid)].name.optionalString, court.reign)
                XCTAssertEqual(run.chronicle.leaders[id].asArray.last?.name.optionalString, court.reign)
                XCTAssertEqual(run.kin.persons.objectValues.filter { $0.identity.name.optionalString == court.reign }.count, 1)
                XCTAssertNotEqual(run.regimes.historicalSuccessors[id][0].personId.asInt, pid)
                XCTAssertNil(Regimes.activeHistoricalHeadOfGov(run, nationId: id, currentLeaderId: pid, currentRulerName: court.reign))
            }
        }
    }
}
