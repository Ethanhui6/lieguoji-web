import Foundation
import LieguojiCore

/// 编入 ScenarioChronicle、ScenarioOpeningLeader、ScenarioNationPreviewDirectory、
/// ScenarioOpeningFocus，传入 ios-native/Resources。仅使用随包发布的图集和名册。
@main enum ScenarioNation810Probe {
    static func main() {
        let resources = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let atlas = resources.appendingPathComponent("HistoricalAtlas")
        ContentPackRuntime.registerDirectory(resources.appendingPathComponent("ContentPacks"))
        HistoricalBasemaps.registerDefaultAtlasDirectory(atlas)
        HistoricalBasemaps.loadAtlasDirectory(atlas)
        let all = HistoricalScenarios.allScenarios
        let labels = ["Kingdom": "王国", "Empire": "帝国", "Republic": "共和国", "Federation": "联邦"]
        var count = 0, places = 0, people = 0, overlaps = 0
        var differences = Set<String>()
        for scenario in all {
            let book = ScenarioNationPreviewDirectory(scenario, polityNames: labels)
            let index = ScenarioChronicle.Nations(scenario)
            precondition(book.matches(scenario) && book.rows.count == scenario.nations.count)
            var reversed = scenario
            reversed.nations.reverse()
            let other = ScenarioNationPreviewDirectory(reversed, polityNames: labels)
            precondition(!book.matches(reversed))
            for (i, nation) in scenario.nations.enumerated() {
                let row = book.rows[i]
                let slot = reversed.nations.count - i - 1
                let key = "\(scenario.id)/\(nation.id)"
                precondition(row.atlasCapital == other.rows[slot].atlasCapital, key)
                precondition(book.rosters[i].founder.name == other.rosters[slot].founder.name, key)
                let selected = ScenarioOpeningFocus.Selection(nation.id, in: scenario)!
                precondition(selected.nation(in: reversed) == nation, key)
                for next in all where next.id != scenario.id && next.nations.contains(where: { $0.id == nation.id }) {
                    precondition(selected.nation(in: next) == nil, key)
                    overlaps += 1
                }
                var searches = [nation.name, nation.capitalName, book.rosters[i].founder.name]
                if let label = row.atlasCapital {
                    differences.insert("\(key) \(nation.capitalName) \(label)")
                    searches.append(label)
                }
                let names = (book.rosters[i].notables + book.rosters[i].successors).map(\.name)
                people += names.count
                places += row.territory.count
                searches += names + row.territory
                if let base = labels[nation.polity] {
                    searches.append(base)
                    precondition(row.polity.contains(base), key)
                }
                if let style = Regimes.styles.first(where: { $0.id == nation.style })?.label {
                    precondition(row.polity.contains(style), key)
                    searches.append(style)
                }
                for term in searches where !term.isEmpty {
                    let matches = index.matching(term, rosters: book.rosters, additionalTerms: book.searchTerms)
                    precondition(matches.contains(i) && matches == matches.sorted(), "\(key) \(term)")
                }
                count += 1
            }
        }
        precondition(all.count == 38 && count == 538 && overlaps > 0)
        precondition(differences == [
            "ww1_1914/norway 克里斯蒂安尼亚 奥斯陆", "china_1937/mengjiang 嘉卜寺 张家口",
            "wudai_936/later_jin_936 晋阳 汴京", "wudai_936/southern_tang_936 江都 江宁",
            "beifa_1927/nra_1927 武汉 南京", "europe_1944/yugoslav_part 维斯岛据点 波斯尼亚解放区"
        ], "\(differences)")
        var same = all[0]
        same.nations[1].name = same.nations[0].name
        same.nations[1].capitalName = same.nations[0].capitalName
        let duplicate = ScenarioNationPreviewDirectory(same, polityNames: labels)
        for i in 0...1 {
            precondition(duplicate.rows[i].sharesNationName && duplicate.rows[i].sharesCapitalName)
            let selection = ScenarioOpeningFocus.Selection(same.nations[i].id, in: same)!
            precondition(selection.nation(in: same) == same.nations[i])
        }
        same.nations[1].id = same.nations[0].id
        let invalid = ScenarioNationPreviewDirectory(same, polityNames: labels)
        precondition(invalid.rows[0].atlasCapital == nil && invalid.rows[1].atlasCapital == nil)
        precondition(!invalid.rosters.contains(where: { $0.nationIndex < 2 }))
        precondition(ScenarioOpeningFocus.Selection(same.nations[0].id, in: same) == nil)
        print("PASS 38 scenarios, \(count) nations, \(places) places, \(people) people, \(overlaps) shared-ID switches, six atlas labels, duplicates and remapping")
    }
}
