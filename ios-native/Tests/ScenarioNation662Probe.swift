import Foundation
import LieguojiCore

@main enum ScenarioNation662Probe {
    static func main() {
        let catalog = HistoricalEvents.allEvents
        let scenarios = HistoricalScenarios.allScenarios
        var total = 0, noPeople = 0, noHeir = 0, noEvent = 0, empty = 0
        var differingDeclarations = 0
        var dualOfficeScenarios = Set<String>()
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
                let key = "\(scenario.id)/\(nation.id)"
                guard let row = rosters.first(where: { $0.nationIndex == index }),
                      let leader = ScenarioOpeningLeader(nation: nation, index: index, rosters: rosters) else {
                    preconditionFailure("Missing or ambiguous opening leader for \(key)")
                }
                let founder = row.founder
                precondition(leader.name == founder.name && leader.title == founder.title &&
                             leader.military == founder.military && leader.administrative == founder.administrative, key)
                if nation.rulerName != founder.name || nation.rulerTitle != founder.title ||
                    nation.rulerMilitary != founder.military || nation.rulerAdmin != founder.administrative {
                    differingDeclarations += 1
                }
                if nation.id == "italy" && ["ww2_eve_1936", "ww2_europe_1939"].contains(scenario.id) {
                    precondition(leader.name == "维托里奥·埃马努埃莱三世" && leader.title == "意大利国王", key)
                    precondition(nation.rulerName == "贝尼托·墨索里尼" &&
                                 leader.secondary?.contains("贝尼托·墨索里尼") == true &&
                                 leader.secondary?.contains("国家领袖·首相") == true, key)
                    var withoutOfficer = row
                    withoutOfficer.notables.removeAll { $0.name == nation.rulerName }
                    guard let kingOnly = ScenarioOpeningLeader(nation: nation, index: index, rosters: [withoutOfficer]) else {
                        preconditionFailure("Missing king after removing prime minister for \(key)")
                    }
                    precondition(kingOnly.name == founder.name && kingOnly.secondary == nil, key)
                    dualOfficeScenarios.insert(scenario.id)
                } else {
                    precondition(leader.secondary == nil, key)
                }

                // 模拟该国缺册，保留相邻各国记录，防止按数组位置取错人。
                let others = rosters.filter { $0.nationIndex != index }
                guard let fallback = ScenarioOpeningLeader(nation: nation, index: index, rosters: others) else {
                    preconditionFailure("Missing declaration fallback for \(key)")
                }
                precondition(fallback.name == nation.rulerName && fallback.title == nation.rulerTitle &&
                             fallback.military == nation.rulerMilitary && fallback.administrative == nation.rulerAdmin &&
                             fallback.secondary == nil, key)
                precondition(ScenarioOpeningLeader(nation: nation, index: index, rosters: rosters + [row]) == nil, key)
                precondition(ScenarioOpeningLeader(nation: nation, index: -1, rosters: rosters) == nil, key)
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
        print("Opening leader differences", differingDeclarations, "dual office", dualOfficeScenarios.sorted())
        precondition(differingDeclarations == 182)
        precondition(dualOfficeScenarios == ["ww2_eve_1936", "ww2_europe_1939"])
    }
}
