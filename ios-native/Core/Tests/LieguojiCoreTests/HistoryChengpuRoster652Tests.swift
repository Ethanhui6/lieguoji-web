import Foundation
import XCTest
@testable import LieguojiCore

final class HistoryChengpuRoster652Tests: XCTestCase {
    private func start() throws -> NativeEngine {
        let sc = try XCTUnwrap(HistoricalScenarios.scenario(id: "chunqiu_632bce"))
        let inputs = try NativeCreationTests.inputs()
        HistoricalBasemaps.loadAtlasDirectory(NativeCreationTests.resources.appendingPathComponent("HistoricalAtlas"))
        var options = NativeCreation.Options(seed: "chengpu-roster", template: "continents", count: sc.nations.count,
            cityCount: sc.provinceCount, relations: "historical", naming: "historical-names", cultures: [])
        options.historicalScenario = sc
        options.historicalRoute = "historical"
        let built = try NativeCreation.generate(options, inputs: inputs, worldId: "chengpu", runId: "roster")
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

    private func nation(_ run: JS, _ key: String) throws -> String {
        try XCTUnwrap(HistoricalEvents.nationId(run, specId: key + "_632"))
    }

    private func people(_ run: JS, named name: String) -> [JS] {
        run.kin.persons.objectValues.filter { $0.identity.name.optionalString == name }
    }

    func testRulersParticipantsAndOfficesSurviveReload() throws {
        let game = try start()
        let loaded = try NativeEngine(world: game.save())
        let keys = ["jin", "chu", "qi", "qin", "song", "zheng", "lu", "yan", "wu", "yue"]
        let rulers = ["姬重耳", "熊恽", "姜潘", "嬴任好", "子王臣", "姬捷", "姬申", "燕襄公", "吴君（名待考）", "越君（名待考）"]
        let roster = try XCTUnwrap(HistoricalRoster.scenarios["chunqiu_632bce"])
        for r in [game.run, loaded.run] {
            XCTAssertEqual(HistoricalEra.displayYear(r), -632)
            for (index, key) in keys.enumerated() {
                let id = try nation(r, key)
                let ruler = try XCTUnwrap(People.person(r, r.people.nations[id].leaderId.asInt))
                XCTAssertEqual(ruler.identity.name.optionalString, rulers[index])
                XCTAssertEqual(ruler["historicalAgeEvidence"].optionalString, "unknown")
                XCTAssertEqual(r.chronicle.leaders[id].asArray.last?.name.optionalString, rulers[index])
                let row = try XCTUnwrap(roster.first { $0.nationIndex == index })
                let assignments = Offices.book(r, id).assignments.asArray
                for spec in row.notables {
                    let matches = people(r, named: spec.name)
                    guard (spec.earliestYear ?? -632) <= -632 else {
                        XCTAssertTrue(matches.isEmpty, spec.name)
                        continue
                    }
                    XCTAssertEqual(matches.count, 1, spec.name)
                    let person = try XCTUnwrap(matches.first)
                    XCTAssertEqual(person["historicalAgeEvidence"].optionalString, "unknown", spec.name)
                    XCTAssertEqual(person.stateId.asInt, r.people.nations[id].id.asInt, spec.name)
                    let posts = assignments.filter { $0.holderId.asInt == person.id.asInt }
                    if spec.role == "Diplomat" || spec.role == "WarCommander" {
                        XCTAssertFalse(posts.contains { ["Governor", "Steward", "Chancellor"].contains($0.officeId.asString) }, spec.name)
                    }
                    if ["先轸", "成得臣", "国归父", "小子憖"].contains(spec.name) {
                        XCTAssertTrue(posts.contains { $0.officeId.optionalString == "Marshal" }, spec.name)
                    }
                }
            }
            for name in ["郤縠", "原轸", "姬庄", "姬去齐", "姒无壬", "熊侣", "华元", "姬欢", "烛之武"] {
                XCTAssertTrue(people(r, named: name).isEmpty, name)
            }
        }
    }

    func testAdmissionAndSuccessionRespectBCEYearsAndReusePeople() throws {
        let original = try start()
        let game = try NativeEngine(world: original.save())
        let r = game.run
        let jin = try nation(r, "jin"), chu = try nation(r, "chu")
        func move(to year: Int) {
            r.life.currentDate.year = JS(year - r.regimes.calendar.offset.asInt)
            XCTAssertEqual(HistoricalEra.displayYear(r), year)
            HistoricalRoster.admitDueNotables(r)
            XCTAssertEqual(HistoricalRoster.admitDueNotables(r), 0)
        }
        func admit(_ key: String, _ name: String) throws {
            let id = try nation(r, key)
            let found = people(r, named: name)
            XCTAssertEqual(found.count, 1, name)
            XCTAssertEqual(try XCTUnwrap(found.first).stateId.asInt, r.people.nations[id].id.asInt, name)
            XCTAssertEqual(found.first?["historicalAgeEvidence"].optionalString, "unknown", name)
        }
        func succeed(_ id: String, _ name: String, _ title: String) throws {
            let current = r.people.nations[id].leaderId.asInt
            let preview = try XCTUnwrap(HistoricalRoster.peekNextSuccessor(r, nationId: id, excludingPersonId: current))
            XCTAssertEqual(preview.identity.name.optionalString, name)
            XCTAssertNotEqual(preview.historicalTitle.optionalString, title)
            let next = try XCTUnwrap(HistoricalRoster.popNextSuccessor(r, nationId: id, excludingPersonId: current))
            XCTAssertEqual(preview.id.asInt, next.id.asInt)
            XCTAssertEqual(next.historicalTitle.optionalString, title)
            XCTAssertEqual(next["historicalAgeEvidence"].optionalString, "unknown")
            XCTAssertEqual(people(r, named: name).count, 1)
        }
        move(to: -631)
        XCTAssertTrue(people(r, named: "烛之武").isEmpty)
        move(to: -630)
        try admit("zheng", "烛之武")
        XCTAssertTrue(people(r, named: "孟明视").isEmpty)
        XCTAssertNil(HistoricalRoster.peekNextSuccessor(r, nationId: jin, excludingPersonId: 0))
        move(to: -628)
        try admit("qin", "孟明视")
        try succeed(jin, "姬欢", "晋襄公")
        move(to: -626)
        try succeed(chu, "熊商臣", "楚穆王")
        XCTAssertTrue(people(r, named: "由余").isEmpty)
        move(to: -625)
        try admit("qin", "由余")
        move(to: -614)
        XCTAssertNil(HistoricalRoster.peekNextSuccessor(r, nationId: chu, excludingPersonId: 0))
        move(to: -613)
        try succeed(chu, "熊侣", "楚庄王")
        XCTAssertTrue(people(r, named: "华元").isEmpty)
        move(to: -611)
        try admit("song", "华元")
        let xun = try XCTUnwrap(people(r, named: "荀林父").first).id.asInt
        move(to: -598)
        XCTAssertTrue(people(r, named: "先縠").isEmpty)
        move(to: -597)
        try admit("jin", "先縠")
        try admit("jin", "栾书")
        try admit("chu", "潘尪")
        XCTAssertEqual(people(r, named: "荀林父").map { $0.id.asInt }, [xun])
        move(to: -580)
        try admit("chu", "子重")
        XCTAssertTrue(people(r, named: "士燮").isEmpty)
        move(to: -579)
        try admit("jin", "士燮")
        try admit("chu", "公子罢")
        try admit("chu", "许偃")
        let loaded = try NativeEngine(world: game.save())
        XCTAssertEqual(people(loaded.run, named: "华元").count, 1)
        XCTAssertEqual(people(loaded.run, named: "士燮").count, 1)
        XCTAssertEqual(HistoricalRoster.admitDueNotables(loaded.run), 0)
    }
}
