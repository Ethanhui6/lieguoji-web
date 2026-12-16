import Foundation
import LieguojiCore

@main enum ScenarioNation662Probe {
    static func main() {
        let catalog = HistoricalEvents.allEvents
        let scenarios = HistoricalScenarios.allScenarios
        var total = 0, noPeople = 0, noHeir = 0, noEvent = 0, empty = 0
        let start = Date()
        for scenario in scenarios {
            let rosters = HistoricalRoster.roster(scenarioId: scenario.id)
            for (index, nation) in scenario.nations.enumerated() {
                func read(_ slot: Int, _ rows: [HistoricalNationRoster]) -> ScenarioNationPreview {
                    ScenarioNationPreview(scenarioID: scenario.id, nationIndex: slot, nationID: nation.id,
                                          rosters: rows, catalog: catalog)
                }
                let p = read(index, rosters)
                total += 1
                if p.people.isEmpty { noPeople += 1 }
                if p.successors.isEmpty { noHeir += 1 }
                if p.events.isEmpty { noEvent += 1 }
                if p.isEmpty { empty += 1 }
                precondition(p.people.count <= 6 && p.successors.count <= 4 && p.events.count <= 4)
                let events = catalog.filter { $0.scenarioIds.contains(scenario.id) &&
                    ($0.actorSpecId == nation.id || $0.targetSpecId == nation.id) }
                precondition(events.isEmpty == p.events.isEmpty)
                for text in p.events {
                    precondition(events.contains { text.hasSuffix($0.title.trimmingCharacters(in: .whitespacesAndNewlines)) })
                }
                if nation.id == "poland_1962" {
                    precondition(p.people.count == 2 && p.successors.first?.contains("1970 年 12 月 20 日") == true)
                }
                if nation.id == "turkey_1962" {
                    precondition(p.people.count == 2 && p.successors.first?.contains("1965 年 2 月 20 日") == true)
                }
                if index == 0 {
                    precondition(read(-1, rosters).isEmpty)
                    if scenario.nations.count > 1 { precondition(read(1, rosters).isEmpty) }
                    let conflict = read(0, rosters + rosters)
                    precondition(conflict.people.isEmpty && conflict.successors.isEmpty)
                }
            }
        }
        print("Scenario/nation", scenarios.count, total, "no notable, no heir, no event, all empty",
              noPeople, noHeir, noEvent, empty, "seconds including checks", Date().timeIntervalSince(start))
        precondition(scenarios.count == 38 && total == 538 && noPeople == 47 && noHeir == 86 && noEvent == 137 && empty == 19)
    }
}
