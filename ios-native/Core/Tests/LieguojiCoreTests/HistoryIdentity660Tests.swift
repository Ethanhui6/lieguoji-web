import Foundation
import XCTest
@testable import LieguojiCore

final class HistoryIdentity660Tests: XCTestCase {
    override func tearDown() {
        Session.uninstall()
        UnitKinds.enabled = false
        DeclarationEngine.temper = nil
        DeclarationEngine.pact = nil
        DeclarationEngine.stance = nil
        ArmyAutonomy.temper = nil
        super.tearDown()
    }

    private func court() throws -> JS {
        try JS.parse(Data("""
        {
          "world": {"day":1},
          "regimes":{"historicalSuccessors":{"a":[
            {"personId":7,"name":"甲","accessionName":"甲王","accessionTitle":"君主"},
            {"personId":9,"name":"乙","earliestYear":1837}
          ]}},
          "life":{"startDate":{"year":1836,"month":1,"day":1},
                  "currentDate":{"year":1836,"month":1,"day":1},"gameTime":0,"secondsPerDay":0.1,"persons":{}},
          "people":{"nextPersonId":10,"nations":{"a":{"id":1},"b":{"id":2}},"persons":{
            "7":{"id":7,"stateId":1,"nationId":"a","alive":true,"name":"甲"},
            "8":{"id":8,"stateId":1,"nationId":"a","alive":true,"name":"甲"},
            "9":{"id":9,"stateId":1,"nationId":"a","alive":true,"name":"乙"}
          }},
          "kin":{"persons":{
            "7":{"id":7,"stateId":1,"isAlive":true,"identity":{"name":"甲"}},
            "8":{"id":8,"stateId":1,"isAlive":true,"identity":{"name":"甲"}},
            "9":{"id":9,"stateId":1,"isAlive":true,"identity":{"name":"乙"}}
          }}
        }
        """.utf8))
    }

    func testNamesakeCannotClaimBoundSeatAndLegalRenameKeepsIdentity() throws {
        let r = try court()
        let namesake = try XCTUnwrap(People.person(r, 8))
        XCTAssertFalse(HistoricalRoster.matchesQueueHead(r, nationId: "a", person: namesake))
        HistoricalRoster.consumeIfQueueHead(r, nationId: "a", person: namesake)
        XCTAssertEqual(namesake.identity.name.optionalString, "甲")
        XCTAssertTrue(namesake.historicalTitle.isNull)
        XCTAssertEqual(r.regimes.historicalSuccessors["a"].length, 2)

        let heir = try XCTUnwrap(People.person(r, 7))
        heir.identity.name = JS("已改名")
        r.people.persons["7"].name = JS("已改名")
        let loaded = try JS.parse(Data(r.json.utf8))
        let preview = try XCTUnwrap(HistoricalRoster.peekNextSuccessor(loaded, nationId: "a", excludingPersonId: 0))
        XCTAssertEqual(preview.id.asInt, 7)
        XCTAssertEqual(preview.identity.name.optionalString, "已改名")
        XCTAssertTrue(HistoricalRoster.matchesQueueHead(loaded, nationId: "a", person: preview))
        XCTAssertFalse(HistoricalRoster.matchesQueueHead(loaded, nationId: "a", person: heir))
        HistoricalRoster.consumeIfQueueHead(loaded, nationId: "a", person: preview)
        XCTAssertEqual(preview.identity.name.optionalString, "甲王")
        XCTAssertEqual(loaded.people.persons["7"].name.optionalString, "甲王")
        XCTAssertEqual(loaded.regimes.historicalSuccessors["a"][0].personId.asInt, 9)
    }

    func testUnavailableBoundPersonCannotBeReplacedAndFutureHeadIsKept() throws {
        for reason in ["dead", "courtDeath", "foreign", "courtTransfer", "missing", "removed", "replaced"] {
            let r = try court()
            let heir = try XCTUnwrap(People.person(r, 7))
            switch reason {
            case "dead": heir.isAlive = JS(false)
            case "courtDeath": r.people.persons["7"].alive = JS(false)
            case "foreign": heir.stateId = JS(2)
            case "courtTransfer": r.people.persons["7"].nationId = JS("b")
            case "missing": r.kin.persons.delete("7")
            case "removed":
                r.kin.persons.delete("7")
                r.kin.persons.delete("8")
            default: r.kin.persons["7"] = r.kin.persons["8"].clone()
            }
            HistoricalRoster.consumeIfQueueHead(r, nationId: "a", person: heir)
            XCTAssertEqual(r.regimes.historicalSuccessors["a"].length, 2, reason)
            let loaded = try JS.parse(Data(r.json.utf8))
            XCTAssertNil(HistoricalRoster.peekNextSuccessor(loaded, nationId: "a", excludingPersonId: 0), reason)
            XCTAssertNil(HistoricalRoster.popNextSuccessor(loaded, nationId: "a", excludingPersonId: 0), reason)
            XCTAssertEqual(loaded.people.nextPersonId.asInt, 10, reason)
            XCTAssertEqual(loaded.regimes.historicalSuccessors["a"].length, 1, reason)
            XCTAssertEqual(loaded.regimes.historicalSuccessors["a"][0].personId.safeOptionalInt, 9, reason)
            loaded.life.currentDate.year = JS(1837)
            let next = try XCTUnwrap(HistoricalRoster.popNextSuccessor(loaded, nationId: "a", excludingPersonId: 0))
            XCTAssertEqual(next.id.asInt, 9, reason)
            XCTAssertEqual(loaded.regimes.historicalSuccessors["a"].length, 0, reason)
        }
    }

    func testUnboundIncumbentIsNotClonedAndBirthDateBlocksAllEntryPoints() throws {
        let r = try court()
        r.kin.persons.delete("8")
        r.regimes.historicalSuccessors["a"][0].personId = JS(0)
        XCTAssertNil(HistoricalRoster.peekNextSuccessor(r, nationId: "a", excludingPersonId: 7))
        XCTAssertEqual(r.people.nextPersonId.asInt, 10)
        let entry = r.regimes.historicalSuccessors["a"][0]
        XCTAssertEqual(entry.personId.safeOptionalInt, 9)
        entry.birthYear = JS(1837)
        entry.birthMonth = JS(3)
        entry.birthDay = JS(2)
        r.life.currentDate.year = JS(1837)
        r.life.currentDate.month = JS(3)
        let candidate = try XCTUnwrap(People.person(r, 9))
        XCTAssertFalse(HistoricalRoster.matchesQueueHead(r, nationId: "a", person: candidate))
        HistoricalRoster.consumeIfQueueHead(r, nationId: "a", person: candidate)
        XCTAssertNil(HistoricalRoster.popNextSuccessor(r, nationId: "a", excludingPersonId: 0))
        XCTAssertEqual(r.regimes.historicalSuccessors["a"].length, 1)
        r.life.currentDate.day = JS(2)
        XCTAssertTrue(HistoricalRoster.popNextSuccessor(r, nationId: "a", excludingPersonId: 0) === candidate)
    }

    func testUnboundLegacyCourtMemberIsLinkedOnceAndNotRetiredBySpecYear() throws {
        let r = try court()
        r.kin.persons.delete("8")
        r.people.persons.delete("7")
        let entry = r.regimes.historicalSuccessors["a"][0]
        entry.delete("personId")
        let next = try XCTUnwrap(HistoricalRoster.peekNextSuccessor(r, nationId: "a", excludingPersonId: 0))
        XCTAssertEqual(next.id.asInt, 7)
        XCTAssertEqual(entry.personId.safeOptionalInt, 7)
        entry.deathYear = JS(1835)
        XCTAssertTrue(HistoricalRoster.popNextSuccessor(r, nationId: "a", excludingPersonId: 0) === next)
        XCTAssertEqual(r.people.nextPersonId.asInt, 10)
    }

    func testBirthEvidenceCopiesOnlyValidDocumentedYearAndClearsStaleValues() throws {
        let r = try court()
        let p = try XCTUnwrap(People.person(r, 7))
        let entry = JS.object()
        entry.birthYear = JS(1810)
        entry.birthMonth = JS(2)
        entry.birthDay = JS(12)
        HistoricalRoster.setBirthForAge(r, p, age: 25, spec: entry)
        XCTAssertEqual(p["historicalAgeEvidence"].optionalString, "recorded")
        XCTAssertEqual(p["rosterBirthYear"].safeOptionalInt, 1810)
        entry.delete("birthMonth")
        entry.delete("birthDay")
        entry.birthYear = JS(-259)
        HistoricalRoster.setBirthForAge(r, p, age: 25, spec: entry)
        XCTAssertEqual(p["historicalAgeEvidence"].optionalString, "year")
        XCTAssertEqual(p["rosterBirthYear"].safeOptionalInt, -259)
        for evidence in ["unknown", "collective", "estimated"] {
            p["rosterBirthYear"] = JS(1810)
            entry["ageEvidence"] = JS(evidence)
            HistoricalRoster.setBirthForAge(r, p, age: 25, spec: entry)
            XCTAssertFalse(p.has("rosterBirthYear"), evidence)
        }
        entry.delete("ageEvidence")
        for invalid in [JS(0), JS(10000), JS(-9999), JS(1810.5), JS.null] {
            p["rosterBirthYear"] = JS(1810)
            entry.birthYear = invalid
            HistoricalRoster.setBirthForAge(r, p, age: 44, spec: entry)
            XCTAssertFalse(p.has("rosterBirthYear"))
        }
        p["rosterBirthYear"] = JS(1810)
        HistoricalRoster.setBirthForAge(r, p, age: 44)
        XCTAssertFalse(p.has("rosterBirthYear"))
    }

    func testVictoriaSurvivesARealSaveAndOnlyTheBoundPrincessAccedes() throws {
        let scenario = try XCTUnwrap(HistoricalScenarios.scenario(id: "victorian_1836"))
        let inputs = try NativeCreationTests.inputs()
        HistoricalBasemaps.loadAtlasDirectory(NativeCreationTests.resources.appendingPathComponent("HistoricalAtlas"))
        var options = NativeCreation.Options(seed: "identity660", template: "continents", count: scenario.nations.count,
            cityCount: scenario.provinceCount, relations: "historical", naming: "historical-names", cultures: [])
        options.historicalScenario = scenario
        options.historicalRoute = "historical"
        let built = try NativeCreation.generate(options, inputs: inputs, worldId: "identity660", runId: "victoria")
        let game = try NativeEngine(world: Data(built.json.utf8))
        game.enableAppRules()
        let nation = try XCTUnwrap(HistoricalEvents.nationId(game.run, specId: "britain"))
        let id = try XCTUnwrap(game.run.regimes.historicalSuccessors[nation][0].personId.safeOptionalInt)
        let loaded = try NativeEngine(world: game.save())
        loaded.enableAppRules()
        let r = loaded.run
        let original = try XCTUnwrap(People.person(r, id))
        XCTAssertEqual(original["rosterBirthYear"].safeOptionalInt, 1819)
        XCTAssertTrue(HistoricalRoster.matchesQueueHead(r, nationId: nation, person: original))
        XCTAssertTrue(HistoricalTransitions.transfer(r, nation: nation, from: "威廉四世", to: "维多利亚"))
        let after = try NativeEngine(world: loaded.save())
        XCTAssertEqual(after.run.people.nations[nation].leaderId.safeOptionalInt, id)
        XCTAssertEqual(People.person(after.run, id)?.identity.name.optionalString, "维多利亚女王")
        XCTAssertEqual(People.person(after.run, id)?["rosterBirthYear"].safeOptionalInt, 1819)
        XCTAssertNotEqual(after.run.regimes.historicalSuccessors[nation][0].personId.safeOptionalInt, id)
    }
}
