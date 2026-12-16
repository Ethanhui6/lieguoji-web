import Foundation
import LieguojiCore

/// 国家页的地名与定位共用同一座城。新立国也可以有都城，不能用开局国家数截断实时索引。
struct NationLiveSeat: Equatable, Sendable {
    let name: String
    let province: Int
    let city: Int

    static func resolve(nation: Int, state: GameState, map: WorldMap) -> NationLiveSeat? {
        guard state.nations.indices.contains(nation), state.nations[nation].alive else { return nil }
        let live = state.nations[nation]
        let index: Int
        if let capital = live.capital {
            // -1 明确表示无都城。战时临时失去控制也不应自行推定迁都。
            index = capital
        } else {
            guard map.meta.nations.indices.contains(nation) else { return nil }
            let original = map.meta.nations[nation]
            if let id = live.id, id.isEmpty || id != original.id { return nil }
            index = original.capital
        }
        guard map.meta.cities.indices.contains(index) else { return nil }
        let seat = map.meta.cities[index]
        let province = seat.province
        guard map.meta.provinces.indices.contains(province),
              state.owners.indices.contains(province),
              map.width.isFinite, map.height.isFinite, map.width > 0, map.height > 0,
              seat.x.isFinite, seat.y.isFinite, seat.x >= 0, seat.x <= map.width,
              seat.y >= 0, seat.y <= map.height else { return nil }
        // 只有缺少实时都城字段的旧资料才借用开局城，且须核实原属和现属。
        if live.capital == nil {
            guard map.meta.provinces[province].nation == nation,
                  state.owners[province] == nation else { return nil }
        }
        let name = seat.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        return NationLiveSeat(name: name, province: province, city: index)
    }
}
