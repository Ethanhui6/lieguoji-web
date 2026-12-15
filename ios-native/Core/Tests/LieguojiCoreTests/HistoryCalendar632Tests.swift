import Foundation
import XCTest
@testable import LieguojiCore

final class HistoryCalendar632Tests: XCTestCase {
    private func clock(_ year: Int, _ month: Int, _ day: Int) -> JS {
        let r = JS.object()
        r.regimes = .object()
        r.regimes["historyRevision"] = JS(624)
        r.regimes["historyChoices"] = .object()
        r.regimes.historicalScenarioId = JS("ww2_eve_1936")
        r.regimes.historicalRoute = JS("historical")
        r.life = .object()
        r.life.currentDate = .object()
        r.life.currentDate.year = JS(year)
        r.life.currentDate.month = JS(month)
        r.life.currentDate.day = JS(day)
        return r
    }

    func testEveryDatedEventUsesCalendarNotDaysElapsed() throws {
        var checked = 0
        let r = clock(1900, 1, 1)
        for ev in HistoricalEvents.allEvents {
            guard let d = ev.triggerDay else { continue }
            checked += 1
            XCTAssertTrue((1...DiplomacyCalendar.monthLength(ev.triggerYear, ev.triggerMonth)).contains(d), ev.id)
            let prev = DiplomacyCalendar.fromDayNumber(DiplomacyCalendar.dayNumber((ev.triggerYear, ev.triggerMonth, d)) - 1)
            r.life.currentDate.day = JS(prev.day)
            XCTAssertFalse(HistoricalEvents.followsCalendar(r, ev, year: prev.year, month: prev.month, day: 50000), ev.id)
            r.life.currentDate.day = JS(d)
            XCTAssertTrue(HistoricalEvents.followsCalendar(r, ev, year: ev.triggerYear, month: ev.triggerMonth, day: 0), ev.id)
        }
        XCTAssertGreaterThanOrEqual(checked, 280)
        let event = try XCTUnwrap(HistoricalEvents.eventById["rhineland_1936"])
        XCTAssertEqual(event.triggerDay, 7)
        r.regimes["historyRevision"] = .null
        XCTAssertFalse(HistoricalEvents.followsCalendar(r, event, year: 1936, month: 3, day: 0))
        XCTAssertTrue(HistoricalEvents.followsCalendar(r, event, year: 1936, month: 3, day: 64))
        XCTAssertTrue(HistoricalEvents.isProjection(eventId: "v39_m25_20_multipolar_accord_2030"))
        XCTAssertFalse(HistoricalEvents.isProjection(eventId: event.id))
    }

    func testUnresolvedAndDeclinedDecisionsBlockBothKoreanBattles() throws {
        let r = clock(1950, 10, 19)
        let source = "v39_kr_05_pva_cross_yalu"
        for id in ["v39_kr_06_unsan_chongchon", "v39_kr_07_chosin_reservoir"] {
            let event = try XCTUnwrap(HistoricalEvents.eventById[id])
            XCTAssertEqual(event.requiresEvent, source)
            XCTAssertNotNil(HistoricalEvents.branchBlock(r, event))
            let declined = JS.object()
            declined["historical"] = JS(false)
            r.regimes["historyChoices"][source] = declined
            XCTAssertNotNil(HistoricalEvents.branchBlock(r, event))
            declined["historical"] = JS(true)
            XCTAssertNil(HistoricalEvents.branchBlock(r, event))
            r.regimes["historyChoices"] = .object()
        }
    }
}
