import XCTest
@testable import LieguojiCore

final class ReplayCursorTests: XCTestCase {
    func testShrinkingChronicleKeepsNewPeaceExactlyOnce() {
        let r = JS.object()
        r.world = .object()
        r.world.day = JS(10)
        r.regimes = .object()
        r.regimes.enabled = JS(true)
        r.chronicle = .object()
        r.life = .object()
        r.life.currentDate = .object()
        let p = JS.object()
        p.id = JS("p")
        p.controller = JS("a")
        r.world.provinces = .array([p])
        let n = JS.object()
        n.id = JS("a")
        n.name = JS("甲")
        r.world.nations = .array([n])
        func event(_ id: Int, _ day: Int) -> JS {
            let e = JS.object()
            e.id = JS(id)
            e.day = JS(day)
            e.kind = JS("peace")
            e.text = JS("停战\(id)")
            return e
        }
        let original = (1...480).map { event($0, 10) }
        r.chronicle.entries = .array(original)
        ReplayEngine.capture(r, force: true)
        r.chronicle.entries = .array(Array(original.suffix(420)) + [event(481, 15)])
        r.world.day = JS(15)
        ReplayEngine.capture(r)
        r.world.day = JS(20)
        ReplayEngine.capture(r)
        let frames = r.regimes.replay.frames.asArray
        XCTAssertEqual(frames.count, 2)
        XCTAssertEqual(frames.last?.headline.optionalString, "停战481")
        XCTAssertEqual(frames.last?.eventIDs.asArray.map(\.asInt), [481])
        XCTAssertEqual(r.regimes.replay.lastEntryID.asInt, 481)
        r.regimes.replay.lastEntryID = .null
        r.regimes.replay.lastEntryCount = JS(480)
        r.chronicle.entries.push(event(482, 21))
        r.world.day = JS(21)
        ReplayEngine.capture(r)
        XCTAssertEqual(r.regimes.replay.frames.asArray.last?.eventIDs.asArray.map(\.asInt), [482])
    }
}
