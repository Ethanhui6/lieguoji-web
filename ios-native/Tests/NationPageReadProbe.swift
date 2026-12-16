#if NATION_PAGE_READ_PROBE
import Foundation

/// swiftc -D NATION_PAGE_READ_PROBE App/NationPageRead.swift Tests/NationPageReadProbe.swift -o NationPageReadProbe
@main
struct NationPageReadProbe {
    static func main() {
        typealias Key = NationPageRead
        let world = UUID()
        func key(_ day: Int = 20, epoch: Int = 4, revision: Int = 7,
                 nation: Int = 2, edit: Int = 0, id: UUID? = nil) -> Key {
            Key(owner: .init(world: id ?? world, epoch: epoch, revision: revision, nation: nation),
                publishedDay: day, edit: edit)
        }
        let base = key()
        func page(_ section: Key.Section?, focused: Bool = false,
                  alive: Bool = true, ready: Bool = true) -> Key.Extra? {
            base.extra(ready: ready ? base : nil, focused: focused, alive: alive,
                       overviewHome: section == .spirits, court: section == .posts,
                       history: section == .history, profile: section == .profile)
        }
        let choices: [Key.Section] = [.spirits, .posts, .history, .profile]
        for section in choices {
            precondition(page(section)?.section == section)
            precondition(page(section, focused: true) == nil)
            precondition(page(section, ready: false) == nil)
        }
        precondition(page(nil) == nil)
        precondition(page(.spirits, alive: false) == nil)
        precondition(page(.history) != page(.profile))
        precondition(page(.posts) != page(.spirits))
        precondition(base.accepts(current: base, started: 21, finished: 24, cancelled: false))
        precondition(!base.accepts(current: base, started: 23, finished: 22, cancelled: false))
        precondition(!base.accepts(current: base, started: 23, finished: 24, cancelled: true))
        let first = base.primary(ready: nil, failed: nil)
        precondition(first == key(30).primary(ready: nil, failed: nil))
        precondition(first != key(30).primary(ready: base, failed: nil))
        precondition(first != key(30).primary(ready: nil, failed: base))
        precondition(base.accepts(current: key(30), started: 21, finished: 31, cancelled: false, firstRead: true))
        precondition(!base.accepts(current: key(30), started: 21, finished: 31, cancelled: false))
        for changed in [key(19), key(epoch: 5), key(revision: 8), key(nation: 3), key(edit: 1), key(id: UUID())] {
            precondition(!base.accepts(current: changed, started: 21, finished: 22, cancelled: false, firstRead: true))
            precondition(changed.extra(ready: base, focused: false, alive: true, overviewHome: true,
                                       court: false, history: false, profile: false) == nil)
        }
        let d1 = Key.DateMark(day: 21, text: "936年5月6日")
        let d2 = Key.DateMark(day: 24, text: "936年5月9日")
        precondition(d1.notice(through: d1, currentDay: 21) == nil)
        precondition(d1.notice(through: d1, currentDay: 24) == "详情读取于　936年5月6日")
        precondition(d1.notice(through: d2, currentDay: 24) == "详情读取期间　936年5月6日 至 936年5月9日")
        precondition(base.mayDisplay(whileReading: key(30), currentEdit: 0))
        precondition(!key(30).mayDisplay(whileReading: base, currentEdit: 0))
        precondition(!base.mayDisplay(whileReading: key(30, nation: 1), currentEdit: 0))
        precondition(!base.mayDisplay(whileReading: key(30, edit: 1), currentEdit: 1))
        precondition(!base.mayDisplay(whileReading: base, currentEdit: 1))
        precondition(d2.notice(through: d2, including: d1, until: d1, currentDay: 24)
                     == d1.notice(through: d2, currentDay: 24))
        print("NationPageReadProbe PASS / visibility, cancellation, ownership, day range, edits, first read")
    }
}
#endif
