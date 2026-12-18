import Foundation
import LieguojiCore

/// 一次读完本剧本的地名和名册。图集的标注供查阅，镜头只用本局实际生成的城点。
struct ScenarioNationPreviewDirectory: Sendable {
    struct Row: Sendable {
        let atlasCapital: String?
        let territory: [String]
        let polity: String
        let sharesCapitalName: Bool
        let sharesNationName: Bool
    }

    struct Source: Equatable, Sendable {
        let id: String
        let region: HistoricalRegion
        let official: Bool
        let nations: [HistoricalNationSpec]

        init(_ scenario: HistoricalScenario) {
            id = scenario.id
            region = scenario.region
            official = scenario.isOfficial
            nations = scenario.nations
        }
    }

    private let source: Source
    let rosters: [HistoricalNationRoster]
    let rows: [Row]
    let searchTerms: [Int: [String]]

    func matches(_ scenario: HistoricalScenario) -> Bool {
        source == Source(scenario)
    }

    init(_ scenario: HistoricalScenario, polityNames: [String: String]) {
        let original = ScenarioChronicle.original(for: scenario)
        let official = original.map(ScenarioChronicle.Nations.init)
        let current = ScenarioChronicle.Nations(scenario)
        let records = ScenarioChronicle.rosters(for: scenario, original: original)
        let places = original?.region == scenario.region ? HistoricalBasemaps.scenarioAnchors(id: scenario.id) : []
        let bySlot = Dictionary(grouping: places, by: { Int($0.nationIndex) })
        let byCapital = Dictionary(grouping: scenario.nations, by: \.capitalName)
        let byName = Dictionary(grouping: scenario.nations, by: \.name)
        var entries: [Row] = []
        var terms: [Int: [String]] = [:]
        for (index, nation) in scenario.nations.enumerated() {
            let slot = current.index(for: nation.id) == index ? official?.index(for: nation.id) : nil
            let anchors = slot.flatMap { bySlot[$0] } ?? []
            let capitals = anchors.filter { $0.role == .capital }
            let printed = capitals.count == 1 ? capitals.first?.name.trimmingCharacters(in: .whitespacesAndNewlines) : nil
            let atlasCapital = printed.flatMap { $0.isEmpty || $0 == nation.capitalName ? nil : $0 }
            var seen: Set<String> = [nation.capitalName]
            if let atlasCapital { seen.insert(atlasCapital) }
            let territory = nation.anchors.map { $0.provinceName.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty && seen.insert($0).inserted }
            let base = polityNames[nation.polity] ?? nation.polity
            let style = Regimes.styles.first { $0.id == nation.style }?.label ?? base
            let polity = base.isEmpty || style.contains(base) ? style : "\(base) · \(style)"
            entries.append(Row(atlasCapital: atlasCapital, territory: territory, polity: polity,
                               sharesCapitalName: (byCapital[nation.capitalName]?.count ?? 0) > 1,
                               sharesNationName: (byName[nation.name]?.count ?? 0) > 1))
            var words = territory + [base, style]
            if let atlasCapital { words.append(atlasCapital) }
            if let record = records.first(where: { $0.nationIndex == index }) {
                words.append(record.founder.title)
                words += (record.notables + record.successors).map(\.name)
            } else {
                words.append(nation.rulerTitle)
            }
            terms[index] = words
        }
        source = Source(scenario)
        rosters = records
        rows = entries
        searchTerms = terms
    }
}
