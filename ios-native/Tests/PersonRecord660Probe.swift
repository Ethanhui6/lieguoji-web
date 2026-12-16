import Foundation

@main enum PersonRecord660Probe {
    static func main() throws {
        typealias Episode = PersonRecordLines.Episode
        func record(_ events: [Episode]?, birth: Int? = nil, title: String? = nil, note: String? = nil) -> PersonRecordLines {
            PersonRecordLines(role: "君主", historicalTitle: title, relation: note, recordedBirthYear: birth, episodes: events)
        }
        let raw = #"{"id":"history_x","title":"会盟","day":11,"choice":"按兵不动","historical":false,"manual":true}"#
        let manual = try JSONDecoder().decode(Episode.self, from: Data(raw.utf8))
        precondition(manual.caption == "第11日 · 玩家 · 改写路线")
        func episode(_ id: String, _ day: Int = 10) -> Episode {
            Episode(id: id, title: "本局会盟", day: day, choice: "赴会", historical: true, manual: false)
        }
        let none = record(nil, birth: 0, title: " 君主 ", note: "  ")
        precondition(none.isEmpty && record([], birth: Int.min).isEmpty && record([], birth: 10000).isEmpty)
        precondition(record([], birth: -636).notes == ["史载生年 · 公元前636年"])
        precondition(record([], birth: 1570, title: "家督", note: "家中重臣").notes.count == 3)
        let lines = record([episode("b"), episode("x", -1), episode("a"), manual, episode("a", 1),
                            episode("  "), episode("bad\nid")])
        precondition(lines.episodes.map(\.id) == ["history_x", "a", "b"])
        precondition(lines.episodes[1].caption == "第10日 · 自动 · 史实路线")
        let many = record((0..<20).map { episode("event_\($0)", $0) })
        precondition(many.episodes.map(\.day) == Array((12...19).reversed()))
        precondition(many.heading.contains("8") && !many.isEmpty)
        print("PASS recorded dates, no fabricated birth year, named choices, same-day ordering, bounded history")
    }
}
