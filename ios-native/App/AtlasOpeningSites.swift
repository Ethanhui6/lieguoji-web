import Foundation
import LieguojiCore

/// 真实预览的制图输入。沿用同一编号的剧本改了年代、画幅、点位或开局交战方，也要重新制图。
struct AtlasOpeningSites: Equatable, Sendable {
    let id: String
    let year: Int
    let region: HistoricalRegion
    let regional: Bool
    let nations: [HistoricalNationSpec]
    let wars: [HistoricalWarSpec]

    init(_ scenario: HistoricalScenario) {
        id = scenario.id
        year = scenario.year
        region = scenario.region
        regional = scenario.usesRegionalCoastline
        nations = scenario.nations
        wars = scenario.openingWars
    }

    var belligerents: Set<String> {
        Set(wars.flatMap { [$0.attackerId, $0.defenderId] })
    }

    /// 与开局定位的地名清洗、年代沿革共用 Core。只在后台制图时调用。
    /// 保留剧本明确写出的旧名。现代名必须在本地地名志中连同坐标、年代一起命中，
    /// 以免给加拿大的伦敦或越南的太原套上其他国家的沿革。
    func name(_ raw: String, lon: Double, lat: Double,
              gazetteer: () -> HistoricalGazetteer? = { .shared }) -> String {
        let original = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard regional, !original.isEmpty else { return original }
        let clean = NamingCatalog.sanitizeMapCityName(original)
        guard !clean.isEmpty else { return original }
        guard let lineage = EraCityNameResolver.lineage(for: clean),
              lineage.modernName == clean else { return clean }
        let period = EraCityNameResolver.resolve(clean, year: year)
        guard period != clean, let index = gazetteer() else { return clean }
        let nearby = index.nearby(lon: lon, lat: lat, withinKm: 30, kinds: [.city], limit: 24)
        guard nearby.contains(where: {
            $0.place.isRelevant(in: year) && $0.place.name == clean && $0.place.name(in: year) == period
        }) else { return clean }
        return period
    }
}
