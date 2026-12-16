import Foundation
import XCTest
@testable import LieguojiCore

final class HistoryRoster662Tests: XCTestCase {
    private struct Cabinet {
        let key: String
        let leader: String
        let minister: String
        let office: String
        let diplomat: String
        let next: String
        let year: Int
        let month: Int
        let day: Int
    }

    private let cabinets = [
        Cabinet(key: "turkey_1962", leader: "伊斯梅特·伊纳尼", minister: "费里特·梅伦", office: "Steward",
                diplomat: "费里敦·杰马尔·埃尔金", next: "苏阿特·海里·于尔居普吕", year: 1965, month: 2, day: 20),
        Cabinet(key: "poland_1962", leader: "瓦迪斯瓦夫·哥穆尔卡", minister: "约瑟夫·西伦凯维兹", office: "Chancellor",
                diplomat: "亚当·拉帕茨基", next: "爱德华·盖莱克", year: 1970, month: 12, day: 20)
    ]

    private func load(_ archive: Data) throws -> NativeEngine {
        let game = try NativeEngine(world: archive)
        game.enableAppRules()
        return game
    }

    private func start() throws -> NativeEngine {
        let enabled = UnitKinds.enabled, temper = DeclarationEngine.temper, pact = DeclarationEngine.pact
        let stance = DeclarationEngine.stance, autonomy = ArmyAutonomy.temper
        addTeardownBlock {
            Session.uninstall()
            UnitKinds.enabled = enabled
            DeclarationEngine.temper = temper
            DeclarationEngine.pact = pact
            DeclarationEngine.stance = stance
            ArmyAutonomy.temper = autonomy
        }
        let scene = try XCTUnwrap(HistoricalScenarios.scenario(id: "cuban_1962"))
        let inputs = try NativeCreationTests.inputs()
        HistoricalBasemaps.loadAtlasDirectory(NativeCreationTests.resources.appendingPathComponent("HistoricalAtlas"))
        var options = NativeCreation.Options(seed: "history-cuban_1962", template: "continents", count: scene.nations.count,
            cityCount: scene.provinceCount, relations: "historical", naming: "historical-names", cultures: [])
        options.historicalScenario = scene
        options.historicalRoute = "historical"
        options.eventControl = "historical"
        let made = try NativeCreation.generate(options, inputs: inputs, worldId: scene.id, runId: "roster662")
        return try load(Data(made.json.utf8))
    }

    func testOpeningAndRestoredCabinetsKeepTheForeignMinistersInTheirOwnPosts() throws {
        var game = try start()
        for restored in [false, true] {
            if restored { game = try load(game.save()) }
            let r = game.run
            for cabinet in cabinets {
                let nid = try XCTUnwrap(HistoricalEvents.nationId(r, specId: cabinet.key))
                let sid = try XCTUnwrap(r.people.nations[nid].id.safeOptionalInt)
                let leader = try XCTUnwrap(HistoricalTransitions.leader(r, nid))
                XCTAssertEqual(leader.identity.name.optionalString, cabinet.leader)
                XCTAssertEqual(game.people(nid)[0].name.optionalString, cabinet.leader)
                XCTAssertEqual(r.chronicle.leaders[nid].asArray.last?.name.optionalString, cabinet.leader)
                let minister = try XCTUnwrap(Offices.holder(r, nid, cabinet.office, sid), cabinet.key)
                XCTAssertEqual(minister.identity.name.optionalString, cabinet.minister)
                let posts = Regimes.book(r, nid).posts
                let position = cabinet.office == "Chancellor" ? "personnel" : "revenue"
                XCTAssertEqual(posts[position].safeOptionalInt, minister.id.safeOptionalInt)
                let pid = try XCTUnwrap(posts["rites"].safeOptionalInt, cabinet.diplomat)
                XCTAssertEqual(posts["envoy"].safeOptionalInt, pid)
                let diplomat = try XCTUnwrap(People.person(r, pid))
                XCTAssertEqual(diplomat.identity.name.optionalString, cabinet.diplomat)
                XCTAssertEqual(diplomat.stateId.safeOptionalInt, sid)
                XCTAssertEqual(diplomat.historicalTitle.optionalString, "外交部长")
                for key in ["personnel", "revenue", "treasury"] {
                    XCTAssertNotEqual(posts[key].safeOptionalInt, pid, cabinet.diplomat)
                }
                XCTAssertFalse(Offices.book(r, nid).assignments.asArray.contains {
                    $0.holderId.safeOptionalInt == pid && ["Chancellor", "Steward"].contains($0.officeId.asString)
                }, cabinet.diplomat)
                XCTAssertNil(HistoricalRoster.peekNextSuccessor(r, nationId: nid, excludingPersonId: leader.id.asInt))
            }
        }
    }

    // Isolate queue eligibility from elections and random deaths. Advancing the
    // calendar alone must never install the newly eligible person in office.
    private func date(_ r: JS, _ year: Int, _ month: Int, _ day: Int) throws {
        let offset = try XCTUnwrap(r.regimes.calendar.offset.safeOptionalInt)
        r.life.currentDate.year = JS(year - offset)
        r.life.currentDate.month = JS(month)
        r.life.currentDate.day = JS(day)
        XCTAssertEqual(HistoricalEra.displayYear(r), year)
    }

    func testEarliestSuccessionDatesSurviveSaveWithoutReplacingIncumbents() throws {
        var game = try start()
        for cabinet in cabinets {
            let nid = try XCTUnwrap(HistoricalEvents.nationId(game.run, specId: cabinet.key))
            let leader = try XCTUnwrap(HistoricalTransitions.leader(game.run, nid))
            let current = leader.id.asInt
            let y = cabinet.year, m = cabinet.month, d = cabinet.day
            for (year, month, day) in [(y - 1, 12, 31), (y, 1, 1), (y, m, d - 1)] {
                try date(game.run, year, month, day)
                if month == m && day == d - 1 { game = try load(game.saveCompressed()) }
                let r = game.run
                XCTAssertEqual(HistoricalEra.displayYear(r), year)
                XCTAssertEqual(r.life.currentDate.month.safeOptionalInt, month)
                XCTAssertEqual(r.life.currentDate.day.safeOptionalInt, day)
                let head = r.regimes.historicalSuccessors[nid][0]
                XCTAssertEqual(head.name.optionalString, cabinet.next)
                XCTAssertEqual(head.earliestYear.safeOptionalInt, y)
                XCTAssertEqual(head["earliestMonth"].safeOptionalInt, m)
                XCTAssertEqual(head["earliestDay"].safeOptionalInt, d)
                XCTAssertNil(HistoricalRoster.peekNextSuccessor(r, nationId: nid, excludingPersonId: current))
                XCTAssertNil(HistoricalRoster.popNextSuccessor(r, nationId: nid, excludingPersonId: current))
                XCTAssertEqual(r.regimes.historicalSuccessors[nid][0].name.optionalString, cabinet.next)
                XCTAssertEqual(r.people.nations[nid].leaderId.safeOptionalInt, current)
            }
            try date(game.run, y, m, d)
            let candidate = try XCTUnwrap(HistoricalRoster.peekNextSuccessor(game.run, nationId: nid, excludingPersonId: current))
            XCTAssertEqual(candidate.identity.name.optionalString, cabinet.next)
            XCTAssertEqual(game.run.regimes.historicalSuccessors[nid][0].personId.safeOptionalInt, candidate.id.asInt)
            XCTAssertEqual(game.run.people.nations[nid].leaderId.safeOptionalInt, current)
            game = try load(game.saveCompressed())
            XCTAssertEqual(game.run.regimes.historicalSuccessors[nid][0].personId.safeOptionalInt, candidate.id.asInt)
            XCTAssertEqual(game.run.people.nations[nid].leaderId.safeOptionalInt, current)
            try date(game.run, y, m, d + 1)
            let same = try XCTUnwrap(HistoricalRoster.peekNextSuccessor(game.run, nationId: nid, excludingPersonId: current))
            XCTAssertEqual(same.id.asInt, candidate.id.asInt)
            XCTAssertTrue(HistoricalRoster.matchesQueueHead(game.run, nationId: nid, person: same))
            XCTAssertEqual(HistoricalTransitions.leader(game.run, nid)?.identity.name.optionalString, cabinet.leader)
        }
    }
}
