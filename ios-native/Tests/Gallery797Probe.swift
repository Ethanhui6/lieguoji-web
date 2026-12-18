import Foundation
import LieguojiCore

/// 单独链接 LieguojiCore 与 App 下的 ScenarioChronicle、ScenarioOpeningLeader 和 ScenarioNationPreview。
@main enum Gallery797Probe {
    // 固定首发目录。前 12 部属于主馆，后 26 部属于归档。每行为标识、年、月、日、国数。
    static let expected = [
        "zhanguo_260bce -260 4 1 10",
        "sanguo_208 208 10 1 9",
        "tang_755 755 12 16 8",
        "song_jin_1142 1142 1 1 8",
        "sengoku_1560 1560 5 19 24",
        "napoleon_1812 1812 6 24 10",
        "ww1_1914 1914 8 1 20",
        "china_1931 1931 9 18 15",
        "ww2_eve_1936 1936 1 1 28",
        "ww2_europe_1939 1939 9 1 27",
        "ww2_asia_1941 1941 12 1 13",
        "coldwar_1950 1950 6 1 28",
        "rome_218bce -218 5 1 10",
        "crusades_1187 1187 7 4 10",
        "ming_qing_1644 1644 5 20 9",
        "europe_1870 1870 7 19 14",
        "china_1937 1937 7 7 19",
        "chunqiu_632bce -632 4 1 10",
        "hanwu_133bce -133 6 1 8",
        "wudai_936 936 12 15 10",
        "opium_1840 1840 6 1 8",
        "jiawu_1894 1894 7 25 7",
        "beifa_1927 1927 4 1 9",
        "liberation_1946 1946 6 26 6",
        "cuban_1962 1962 10 16 14",
        "chu_han_206bce -206 5 1 12",
        "sui_tang_618 618 5 20 13",
        "mongol_1234 1234 6 1 12",
        "yuan_ming_1360 1360 6 1 12",
        "thirty_years_1618 1618 5 23 17",
        "seven_years_1756 1756 8 29 16",
        "victorian_1836 1836 1 1 22",
        "warlords_1920 1920 7 14 15",
        "barbarossa_1941 1941 6 22 18",
        "pacific_1941 1941 12 7 14",
        "europe_1944 1944 6 6 16",
        "korean_1950 1950 10 19 12",
        "modern_2025 2025 1 1 25",
    ]
    static func main() {
        let core = HistoricalScenarios.coreScenarios
        let archive = HistoricalScenarios.archivedScenarios
        let all = HistoricalScenarios.allScenarios
        precondition(core.count == 12 && archive.count == 26 && all.count == 38)
        precondition(core + archive == all && Set(all.map(\.id)).count == 38)
        for (line, s) in zip(expected, all) {
            let actual = "\(s.id) \(s.year) \(s.startMonth ?? 0) \(s.startDay ?? 0) \(s.nations.count)"
            precondition(actual == line, actual)
            let year = s.year < 0 ? "公元前\(abs(s.year))年" : "公元\(s.year)年"
            precondition(ScenarioChronicle.date(s) == "\(year)\(s.startMonth!)月\(s.startDay!)日", s.id)
            precondition(s.isOfficial && !s.title.isEmpty && !s.subtitle.isEmpty && !s.description.isEmpty, s.id)
        }
        precondition(ScenarioChronicle.Era(year: 1499) == .ancient)
        precondition(ScenarioChronicle.Era(year: 1500) == .early)
        precondition(ScenarioChronicle.Era(year: 1899) == .early)
        precondition(ScenarioChronicle.Era(year: 1900) == .modern)
        checkVolumes(core, counts: [12,9,10,3])
        checkVolumes(archive, counts: [26,22,21,4])
        checkVolumes(all, counts: [38,31,31,7])
        print("PASS 12 main + 26 archive, dates, era order, situations, ties")
        var recommended = 0, countries = 0, leaders = 0
        let catalog = HistoricalEvents.allEvents
        for s in all {
            let index = ScenarioChronicle.Nations(s)
            let rosters = ScenarioChronicle.rosters(for: s)
            let raw = HistoricalRoster.roster(scenarioId: s.id)
            precondition(rosters.count == s.nations.count)
            for row in rosters {
                precondition(raw.first { $0.nationIndex == row.nationIndex }?.founder.name == row.founder.name, s.id)
            }
            let selections = index.matching("  \n", rosters: rosters)
            precondition(selections == Array(s.nations.indices), s.id)
            precondition(index.matching("不存在的势力XYZ", rosters: rosters).isEmpty, s.id)
            precondition(index.nation(nil) == nil && index.nation("missing") == nil)
            let briefing = HistoricalScenarios.briefing(for: s.id)!
            precondition(briefing.scenarioId == s.id && !briefing.recommended.isEmpty)
            for rec in briefing.recommended {
                precondition(index.nation(rec.id) == s.nations.first { $0.id == rec.id } && index.nation(rec.id) != nil, s.id)
                recommended += 1
            }
            for war in s.openingWars {
                precondition(index.nation(war.attackerId) != nil && index.nation(war.defenderId) != nil && war.attackerId != war.defenderId, s.id)
            }
            for alliance in s.openingAlliances {
                precondition(Set(alliance.memberIds).count >= 2 && alliance.memberIds.allSatisfy { index.nation($0) != nil }, s.id)
            }
            for i in selections {
                let n = s.nations[i], key = "\(s.id)/\(i)/\(n.id)"
                countries += 1
                precondition(index.nation(n.id) == n, key)
                precondition(index.name(n.id) == (n.shortName.isEmpty ? n.name : n.shortName), key)
                let leader = ScenarioOpeningLeader(nation: n, index: i, rosters: rosters)!
                let terms = [n.name, n.shortName, n.capitalName, leader.name, leader.secondary ?? ""]
                for term in terms where !term.isEmpty {
                    let results = index.matching("  \(term)\n", rosters: rosters)
                    precondition(results.contains(i) && results == results.sorted() && Set(results).count == results.count, "\(key) \(term)")
                }
                if leader.secondary != nil {
                    precondition(index.matching(n.rulerName, rosters: rosters).contains(i), key)
                    leaders += 1
                }
                precondition(index.matching(n.rulerName, rosters: []).contains(i), key)
                let missing = ScenarioNationPreview(scenarioID: "missing", nationIndex: i, nationID: n.id, rosters: rosters, catalog: catalog)
                precondition(missing.isEmpty, key)
            }
        }
        precondition(countries == 538 && recommended == 114 && leaders == 2)
        checkSwitchAndMissing(all)
        checkRegions()
        checkRosterReordering(all)
        print("PASS \(countries) nations, \(recommended) recommendations, \(leaders) dual offices, original indexes, focus, missing and duplicate IDs")
    }

    static func checkVolumes(_ group: [HistoricalScenario], counts: [Int]) {
        let choices: [ScenarioChronicle.Situation] = [.all, .war, .alliance, .quiet]
        for (situation, expectedCount) in zip(choices, counts) {
            let volumes = ScenarioChronicle.volumes(Array(group.reversed()), situation: situation)
            let matches = volumes.flatMap(\.items)
            precondition(matches.count == expectedCount)
            let expected = group.filter { scenario in
                switch situation {
                case .all: return true
                case .war: return !scenario.openingWars.isEmpty
                case .quiet: return scenario.openingWars.isEmpty
                case .alliance: return !scenario.openingAlliances.isEmpty
                }
            }
            precondition(Set(matches.map(\.id)) == Set(expected.map(\.id)))
            let eras: [ScenarioChronicle.Era] = [.modern, .early, .ancient]
            precondition(volumes.map(\.era) == eras.filter { era in expected.contains { ScenarioChronicle.Era(year: $0.year) == era } })
            for volume in volumes {
                precondition(!volume.items.isEmpty)
                for (a,b) in zip(volume.items,volume.items.dropFirst()) {
                    precondition((a.year,a.startMonth!,a.startDay!,a.id) < (b.year,b.startMonth!,b.startDay!,b.id))
                }
            }
        }
        precondition(ScenarioChronicle.volumes([], situation: .all).isEmpty)
    }

    static func checkRosterReordering(_ all: [HistoricalScenario]) {
        // 只在独立探针进程中安装临时剧本，结束后还原。原剧本和覆盖剧本的 ID 相同。
        precondition(HistoricalScenarios.externalScenarioCount == 0)
        defer { HistoricalScenarios.resetExternalScenarios() }
        let original = all.first { $0.id == "zhanguo_260bce" }!
        let originalRows = ScenarioChronicle.rosters(for: original)
        let baseline = ScenarioNationPreview(scenarioID: original.id, nationIndex: 1, nationID: "zhao",
                                             rosters: originalRows, catalog: HistoricalEvents.allEvents)
        var changed = original
        changed.nations.swapAt(0, 1)
        let pack = HistoricalScenarios.HistoricalScenarioPack(packId: "chronicle-test", scenarios: [changed])
        precondition(HistoricalScenarios.loadExternalScenarioPack(pack).ok)
        let replacement = HistoricalScenarios.scenario(id: original.id)!
        let remapped = ScenarioChronicle.rosters(for: replacement)
        precondition(replacement.nations[0].id == "zhao" && remapped[0].founder.name == "赵丹")
        precondition(replacement.nations[1].id == "qin" && remapped[1].founder.name == "嬴稷")
        let result = ScenarioNationPreview(scenarioID: replacement.id, nationIndex: 0, nationID: "zhao",
                                           rosters: remapped, catalog: HistoricalEvents.allEvents)
        precondition(result == baseline && !baseline.isEmpty)
        precondition(ScenarioChronicle.Nations(replacement).matching("赵丹", rosters: remapped) == [0])
        precondition(ScenarioChronicle.Nations(replacement).matching("嬴稷", rosters: remapped) == [1])

        changed.nations.removeFirst()
        changed.nations[1].id = "new_nation"
        changed.nations[2].id = changed.nations[3].id
        changed.nations[4].id = "\n"
        let partial = ScenarioChronicle.rosters(for: changed)
        precondition(partial.first?.nationIndex == 0 && partial.first?.founder.name == "嬴稷")
        precondition(partial.map(\.nationIndex) == changed.nations.indices.filter { !(1...4).contains($0) })
        changed.isOfficial = false
        precondition(ScenarioChronicle.rosters(for: changed).isEmpty)
        changed.isOfficial = true
        changed.id = "unknown"
        precondition(ScenarioChronicle.rosters(for: changed).isEmpty)
        for s in all {
            var reversed = s
            reversed.nations.reverse()
            let rows = ScenarioChronicle.rosters(for: reversed)
            let source = ScenarioChronicle.rosters(for: s)
            precondition(rows.map(\.nationIndex) == Array(reversed.nations.indices), s.id)
            precondition(rows.map(\.founder.name) == Array(source.map(\.founder.name).reversed()), s.id)
        }
        print("PASS external reorder, removal, duplicate and unknown countries, all 538 reversed roster slots")
    }

    static func checkSwitchAndMissing(_ all: [HistoricalScenario]) {
        let first = all.first { $0.id == "china_1931" }!
        let second = all.first { $0.id == "china_1937" }!
        let a = ScenarioChronicle.Nations(first), b = ScenarioChronicle.Nations(second)
        let shared = Set(first.nations.map(\.id)).intersection(second.nations.map(\.id))
        precondition(!shared.isEmpty)
        for id in shared {
            precondition(a.nation(id) == first.nations.first { $0.id == id })
            precondition(b.nation(id) == second.nations.first { $0.id == id })
        }
        let unique = first.nations.first { b.nation($0.id) == nil }!
        precondition(a.nation(unique.id) != nil && b.nation(unique.id) == nil)
        var malformed = first
        malformed.nations[1].id = malformed.nations[0].id
        malformed.nations[2].id = malformed.nations[0].id
        malformed.nations[3].id = " \n"
        let index = ScenarioChronicle.Nations(malformed)
        precondition(index.nation(first.nations[0].id) == nil && index.nation(" \n") == nil)
        precondition(index.nation(malformed.nations[4].id) == malformed.nations[4])
        malformed.startMonth = nil
        precondition(ScenarioChronicle.date(malformed) == malformed.yearDisplayText)
        malformed.startMonth = 13
        precondition(ScenarioChronicle.date(malformed) == malformed.yearDisplayText)
        malformed.startMonth = 6
        malformed.startDay = 32
        precondition(ScenarioChronicle.date(malformed) == malformed.yearDisplayText + "6月")
        malformed.startDay = 1
        var tie = malformed
        tie.id = "AAA"
        let order = ScenarioChronicle.volumes([malformed, tie], situation: .all).flatMap(\.items).map(\.id)
        precondition(order == ["AAA", malformed.id])
    }
}

extension Gallery797Probe {
    static func checkRegions() {
        let all = HistoricalScenarios.allScenarios
        let expected = ["all": 38, "huaxia": 7, "china": 11, "europe": 9, "mediterranean": 2, "east_asia_japan": 4, "japan_detail": 1, "world": 4]
        for region in AtlasRegionFilter.allCases {
            let group = all.filter { region.matches($0.region) }
            precondition(group.count == expected[region.rawValue], region.rawValue)
            for situation in ScenarioChronicle.Situation.allCases {
                let merged = [HistoricalScenarios.coreScenarios, HistoricalScenarios.archivedScenarios].flatMap { catalog in
                    ScenarioChronicle.volumes(catalog.filter { region.matches($0.region) }, situation: situation).flatMap(\.items)
                }
                let matches = group.filter(situation.includes)
                precondition(Set(merged.map(\.id)) == Set(matches.map(\.id)) && merged.count == matches.count)
            }
        }
        print("PASS seven regions and all, 32 region/situation combinations")
    }
}
