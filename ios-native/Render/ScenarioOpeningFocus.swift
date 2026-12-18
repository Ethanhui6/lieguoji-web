import Foundation
import LieguojiCore

/// 剧本馆选国只改变首帧构图。目录顺序和国名都会变，始终按本局的国家 ID 找城。
enum ScenarioOpeningFocus {
    /// 两个年代可以沿用同一个国家 ID。只允许原剧本内的同一份国家设定继续聚焦。
    struct Selection: Equatable {
        private let scenarioID: String
        private let region: HistoricalRegion
        private let country: HistoricalNationSpec

        init?(_ id: String, in scenario: HistoricalScenario) {
            guard ScenarioOpeningFocus.accepts(id, in: scenario),
                  let nation = scenario.nations.first(where: { $0.id == id }) else { return nil }
            scenarioID = scenario.id
            region = scenario.region
            country = nation
        }

        func nation(in scenario: HistoricalScenario) -> HistoricalNationSpec? {
            guard scenario.id == scenarioID, scenario.region == region,
                  ScenarioOpeningFocus.accepts(country.id, in: scenario),
                  scenario.nations.contains(country) else { return nil }
            return country
        }
    }

    private static func validID(_ id: String) -> Bool {
        !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    static func accepts(_ specID: String, in scenario: HistoricalScenario) -> Bool {
        guard scenario.isOfficial, validID(scenario.id), validID(specID),
              let i = scenario.nations.firstIndex(where: { $0.id == specID }) else { return false }
        return i == scenario.nations.lastIndex(where: { $0.id == specID })
    }

    static func nationID(in run: JS, scenarioID: String, specID: String) -> String? {
        guard validID(scenarioID), validID(specID), run.regimes.historicalScenarioId.optionalString == scenarioID,
              let id = HistoricalEvents.nationId(run, specId: specID), validID(id),
              run.regimes.historicalSpecIds[id].optionalString == specID else { return nil }
        // 拒绝不完整的双向映射，不能由字典遍历顺序决定同名国家的镜头。
        let reverse = run.regimes.historicalSpecIds
        let forward = run.regimes.historicalSpecToNation
        guard !reverse.objectKeys.contains(where: { $0 != id && reverse[$0].optionalString == specID }),
              !forward.objectKeys.contains(where: { $0 != specID && forward[$0].optionalString == id }) else { return nil }
        return id
    }

    static func site(nationID: String, map: WorldMap, state: GameState) -> SIMD2<Double>? {
        guard validID(nationID),
              let index = state.nations.firstIndex(where: { $0.id == nationID }),
              index == state.nations.lastIndex(where: { $0.id == nationID }),
              state.nations[index].alive, map.meta.nations.indices.contains(index),
              map.meta.nations[index].id == nationID,
              !map.meta.nations.indices.contains(where: { $0 != index && map.meta.nations[$0].id == nationID }) else { return nil }
        func owned(_ province: Int) -> Bool {
            state.owners.indices.contains(province) && state.owners[province] == index
                && map.meta.provinces.indices.contains(province) && map.meta.provinces[province].nation == index
        }
        func point(_ x: Float, _ y: Float) -> SIMD2<Double>? {
            guard x.isFinite, y.isFinite, x >= 0, x <= map.width, y >= 0, y <= map.height else { return nil }
            return SIMD2(Double(x), Double(y))
        }
        let capital = state.nations[index].capital ?? map.meta.nations[index].capital
        if map.meta.cities.indices.contains(capital) {
            let city = map.meta.cities[capital]
            if owned(city.province), let site = point(city.x, city.y) { return site }
        }
        // 失都时优先落在实控城点，避开细长海岸或离岛州郡的几何中心。
        for city in map.meta.cities where owned(city.province) {
            if let site = point(city.x, city.y) { return site }
        }
        for (i, province) in map.meta.provinces.enumerated() where owned(i) {
            if let site = point(province.x, province.y) { return site }
        }
        return nil
    }

    static func camera(at site: SIMD2<Double>, map: (width: Double, height: Double),
                       viewport: (width: Double, height: Double)) -> MapCamera {
        // 既露出周边形势，也保留开卷的横移和回落。超过两倍铺屏比例会走旧存档近景分支。
        let cover = MapCamera.cover(map: map, viewport: viewport)
        return MapCamera(centerX: site.x, centerY: site.y, scale: cover.scale * 1.85)
    }
}
