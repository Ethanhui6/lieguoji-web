import Foundation
import LieguojiCore

struct ScenarioNationPreview: Equatable, Sendable {
    let people: [String]
    let successors: [String]
    let events: [String]

    var isEmpty: Bool { people.isEmpty && successors.isEmpty && events.isEmpty }

    init(scenarioID: String, nationIndex: Int, nationID: String, rosters: [HistoricalNationRoster], catalog: [HistoricalEvents.EventSpec]) {
        let canonical = HistoricalScenarios.scenario(id: scenarioID)
        let validIDs = Self.clean(scenarioID) == scenarioID && Self.clean(nationID) == nationID
            && canonical?.nations.indices.contains(nationIndex) == true
            && canonical?.nations[nationIndex].id == nationID
            && canonical?.nations.firstIndex(where: { $0.id == nationID }) == nationIndex
            && canonical?.nations.lastIndex(where: { $0.id == nationID }) == nationIndex
        let roster = validIDs ? Self.uniqueRoster(for: nationIndex, in: rosters) : nil
        self.people = roster.map { Self.projectPeople($0.notables) } ?? []
        self.successors = roster.map { Self.projectSuccessors($0.successors) } ?? []
        self.events = validIDs ? Self.projectEvents(catalog, scenarioID: scenarioID, nationID: nationID) : []
    }

    private static func uniqueRoster(for nationIndex: Int, in rosters: [HistoricalNationRoster]) -> HistoricalNationRoster? {
        guard nationIndex >= 0 else { return nil }
        var match: HistoricalNationRoster?
        for roster in rosters where roster.nationIndex == nationIndex {
            if match != nil { return nil }
            match = roster
        }
        return match
    }

    private static func projectPeople(_ notables: [HistoricalPersonSpec]) -> [String] {
        var result: [String] = [], seen: Set<String> = []
        for person in notables {
            guard let name = clean(person.name), seen.insert(name).inserted else { continue }
            result.append(clean(person.title).map { "\(name) · \($0)" } ?? name)
            if result.count == 6 { break }
        }
        return result
    }

    private static func projectSuccessors(_ successors: [HistoricalPersonSpec]) -> [String] {
        var result: [String] = [], seen: Set<String> = []
        for person in successors {
            guard let name = clean(person.name) else { continue }
            var suffix = person.earliestYear.flatMap(formatYear).map { "最早 \($0)" } ?? "年份待考"
            if let year = person.earliestYear, formatYear(year) != nil,
               let month = person.earliestMonth, (1...12).contains(month) {
                suffix += " \(month) 月"
                if let day = person.earliestDay, (1...31).contains(day) { suffix += " \(day) 日" }
            }
            let entry = "\(name) · \(suffix)"
            guard seen.insert(entry).inserted else { continue }
            result.append(entry)
            if result.count == 4 { break }
        }
        return result
    }

    private static func projectEvents(_ catalog: [HistoricalEvents.EventSpec], scenarioID: String, nationID: String) -> [String] {
        let matched = catalog.enumerated().compactMap { index, event -> (Int, HistoricalEvents.EventSpec, String)? in
            guard event.scenarioIds.contains(scenarioID),
                  event.actorSpecId == nationID || event.targetSpecId == nationID,
                  let title = clean(event.title) else { return nil }
            return (index, event, title)
        }.sorted { lhs, rhs in
            (lhs.1.triggerYear, lhs.1.triggerMonth, lhs.1.triggerDay ?? 0, lhs.1.id, lhs.0)
                < (rhs.1.triggerYear, rhs.1.triggerMonth, rhs.1.triggerDay ?? 0, rhs.1.id, rhs.0)
        }
        var result: [String] = [], seenIDs: Set<String> = []
        for (_, event, title) in matched {
            guard seenIDs.insert(event.id).inserted else { continue }
            result.append(formatYear(event.triggerYear).map { "\($0) · \(title)" } ?? title)
            if result.count == 4 { break }
        }
        return result
    }

    private static func formatYear(_ year: Int) -> String? {
        guard year != 0, year > -100_000, year < 100_000 else { return nil }
        return year < 0 ? "公元前 \(-year) 年" : "\(year) 年"
    }

    private static func clean(_ text: String) -> String? {
        let scalars = String.UnicodeScalarView(text.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) })
        let trimmed = String(scalars).trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
