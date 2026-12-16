import Foundation

struct PersonRecordLines: Equatable {
    struct Episode: Decodable, Equatable, Identifiable {
        let id: String
        let title: String
        let day: Int
        let choice: String
        let historical: Bool
        let manual: Bool

        var caption: String {
            "第\(day)日 · \(manual ? "玩家" : "自动") · \(historical ? "史实路线" : "改写路线")"
        }
    }

    private static let invalidIDs: Set<String> = ["null", "nil", "undefined", "nan", "none"]

    let notes: [String]
    let episodes: [Episode]

    var isEmpty: Bool { notes.isEmpty && episodes.isEmpty }
    var heading: String {
        episodes.isEmpty ? "人物履历" : "人物履历 · \(episodes.count) 件本局大事"
    }

    init(
        role: String,
        historicalTitle: String?,
        relation: String?,
        recordedBirthYear: Int?,
        episodes: [Episode]?
    ) {
        let cleanRole = Self.trimmed(role) ?? ""
        var builtNotes: [String] = []
        if let title = Self.trimmed(historicalTitle), title != cleanRole {
            builtNotes.append("史载称谓 · \(title)")
        }
        if let year = recordedBirthYear, (-9998...9999).contains(year), year != 0 {
            builtNotes.append("史载生年 · \(year < 0 ? "公元前\(-year)年" : "公元\(year)年")")
        }
        if let info = Self.trimmed(relation) {
            builtNotes.append("史料 · \(info)")
        }
        self.notes = builtNotes

        let ordered = (episodes ?? []).enumerated().compactMap { index, raw -> (Int, Episode)? in
            guard raw.day >= 0,
                  let id = Self.validID(raw.id),
                  let title = Self.trimmed(raw.title),
                  let choice = Self.trimmed(raw.choice) else { return nil }
            let item = Episode(id: id, title: title, day: raw.day, choice: choice, historical: raw.historical, manual: raw.manual)
            return (index, item)
        }.sorted { lhs, rhs in
            lhs.1.day != rhs.1.day ? lhs.1.day > rhs.1.day : lhs.0 > rhs.0
        }

        var seen = Set<String>()
        var kept: [Episode] = []
        for (_, episode) in ordered where seen.insert(episode.id).inserted {
            kept.append(episode)
            if kept.count == 8 { break }
        }
        self.episodes = kept
    }

    private static func trimmed(_ value: String?) -> String? {
        guard let raw = value else { return nil }
        let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return clean.isEmpty ? nil : clean
    }

    private static func validID(_ raw: String) -> String? {
        guard let id = trimmed(raw),
              id.rangeOfCharacter(from: .whitespacesAndNewlines) == nil,
              id.rangeOfCharacter(from: .controlCharacters) == nil,
              id.rangeOfCharacter(from: .alphanumerics) != nil,
              !invalidIDs.contains(id.lowercased()) else { return nil }
        return id
    }
}
