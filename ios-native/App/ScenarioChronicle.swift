import Foundation
import LieguojiCore

/// 剧本馆显示用索引。始终保留剧本原有的国家顺序与标识，筛选只改变目录。
enum ScenarioChronicle {
    enum Situation: String, CaseIterable, Identifiable {
        case all = "全部局势", war = "已有战事", alliance = "已有同盟", quiet = "尚未开战"
        var id: String { rawValue }

        func includes(_ scenario: HistoricalScenario) -> Bool {
            switch self {
            case .all: return true
            case .war: return !scenario.openingWars.isEmpty
            case .alliance: return !scenario.openingAlliances.isEmpty
            case .quiet: return scenario.openingWars.isEmpty
            }
        }
    }

    enum Era: String, CaseIterable {
        case modern = "近现代", early = "近世", ancient = "古代与中古"
        init(year: Int) {
            self = year >= 1900 ? .modern : (year >= 1500 ? .early : .ancient)
        }
    }

    struct Volume: Identifiable {
        let era: Era
        let items: [HistoricalScenario]
        var id: String { era.rawValue }
    }

    static func volumes(_ scenarios: [HistoricalScenario], situation: Situation) -> [Volume] {
        let sorted = scenarios.filter(situation.includes).sorted { left, right in
            (left.year, left.startMonth ?? 1, left.startDay ?? 1, left.id)
                < (right.year, right.startMonth ?? 1, right.startDay ?? 1, right.id)
        }
        return Era.allCases.compactMap { era in
            let items = sorted.filter { Era(year: $0.year) == era }
            return items.isEmpty ? nil : Volume(era: era, items: items)
        }
    }

    static func situation(_ scenario: HistoricalScenario) -> String {
        let wars = scenario.openingWars.count
        let state = wars == 0 ? "尚未开战" : "\(wars) 场战事"
        let alliances = scenario.openingAlliances.count
        return "\(scenario.nations.count) 国 · \(state)" + (alliances == 0 ? "" : " · \(alliances) 同盟")
    }

    static func date(_ scenario: HistoricalScenario) -> String {
        guard let month = scenario.startMonth, (1...12).contains(month) else { return scenario.yearDisplayText }
        let base = "\(scenario.yearDisplayText)\(month)月"
        guard let day = scenario.startDay, (1...31).contains(day) else { return base }
        return "\(base)\(day)日"
    }

    /// 内置名册与图集中的序号都对应原剧本。外部包可能增删或重排国家。
    nonisolated static func original(for scenario: HistoricalScenario) -> HistoricalScenario? {
        guard scenario.isOfficial else { return nil }
        let catalogs = [HistoricalScenarios.officialScenarios, HistoricalScenarios.expansionScenarios,
                        HistoricalScenarios.expansionScenariosV23, HistoricalScenarios.expansionScenariosV39]
        return catalogs.joined().first(where: { $0.id == scenario.id })
    }

    nonisolated static func rosters(for scenario: HistoricalScenario) -> [HistoricalNationRoster] {
        rosters(for: scenario, original: original(for: scenario))
    }

    nonisolated static func rosters(for scenario: HistoricalScenario, original: HistoricalScenario?) -> [HistoricalNationRoster] {
        guard scenario.isOfficial, let original, original.id == scenario.id else { return [] }
        let rows = HistoricalRoster.roster(scenarioId: scenario.id)
        let bySlot = Dictionary(grouping: rows, by: \.nationIndex)
        let source = Nations(original), current = Nations(scenario)
        return scenario.nations.indices.compactMap { index in
            let id = scenario.nations[index].id
            guard current.index(for: id) == index, let slot = source.index(for: id),
                  let matches = bySlot[slot], matches.count == 1, var row = matches.first else { return nil }
            row.nationIndex = index
            return row
        }
    }

    /// 推荐、搜索和实际开局共用同一剧本内的唯一标识。缺失或重号时只展示资料。
    struct Nations {
        private let nations: [HistoricalNationSpec]
        private let indicesByID: [String: Int]

        nonisolated init(_ scenario: HistoricalScenario) {
            nations = scenario.nations
            var indices = [String: Int]()
            for (index, nation) in scenario.nations.enumerated() {
                guard !nation.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
                indices[nation.id] = indices[nation.id] == nil ? index : -1
            }
            indicesByID = indices
        }

        nonisolated func index(for id: String?) -> Int? {
            guard let id, let index = indicesByID[id], index >= 0 else { return nil }
            return index
        }

        func nation(_ id: String?) -> HistoricalNationSpec? {
            guard let index = index(for: id) else { return nil }
            return nations[index]
        }

        func name(_ id: String) -> String {
            guard let country = nation(id) else { return "未注明势力" }
            return country.shortName.isEmpty ? country.name : country.shortName
        }

        func matching(_ search: String, rosters: [HistoricalNationRoster],
                      additionalTerms: [Int: [String]] = [:]) -> [Int] {
            let term = search.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !term.isEmpty else { return Array(nations.indices) }
            return nations.indices.filter { index in
                let n = nations[index]
                if [n.name, n.shortName, n.capitalName].contains(where: { $0.localizedCaseInsensitiveContains(term) }) {
                    return true
                }
                if additionalTerms[index]?.contains(where: { $0.localizedCaseInsensitiveContains(term) }) == true {
                    return true
                }
                let leader = ScenarioOpeningLeader(nation: n, index: index, rosters: rosters)
                return leader?.name.localizedCaseInsensitiveContains(term) == true
                    || leader?.secondary?.localizedCaseInsensitiveContains(term) == true
            }
        }
    }
}

/// 与剧本所用底图一一对应，地区不按剧名猜测。
enum AtlasRegionFilter: String, CaseIterable, Identifiable {
    case all = "all"
    case huaxia = "huaxia"
    case china = "china"
    case europe = "europe"
    case mediterranean = "mediterranean"
    case eastAsiaJapan = "east_asia_japan"
    case japanDetail = "japan_detail"
    case world = "world"

    var id: String { rawValue }
    var title: String {
        switch self {
        case .all: return "全部"
        case .huaxia: return "华夏精图"
        case .china: return "中国"
        case .europe: return "欧洲"
        case .mediterranean: return "地中海"
        case .eastAsiaJapan: return "东亚日本"
        case .japanDetail: return "日本列岛"
        case .world: return "世界"
        }
    }

    func matches(_ region: HistoricalRegion) -> Bool {
        switch self {
        case .all: return true
        case .huaxia: return region == .huaxia
        case .china: return region == .china
        case .europe: return region == .europe
        case .mediterranean: return region == .mediterranean
        case .eastAsiaJapan: return region == .eastAsiaJapan
        case .japanDetail: return region == .japanDetail
        case .world: return region == .world
        }
    }
}
