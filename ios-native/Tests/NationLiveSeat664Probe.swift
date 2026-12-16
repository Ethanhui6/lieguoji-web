import Foundation
import LieguojiCore

/// Compile with App/NationLiveSeat.swift and LieguojiCore. No save, assets or UI runtime required.
@main
struct NationLiveSeat664Probe {
    static func main() throws {
        // The first entry deliberately lacks both identity and capital, as in old snapshots.
        let fixture = """
        {"day":2,"date":{"year":1,"month":1,"day":3},"owners":[0,0],
         "armies":[],"events":[],"wars":[],"sieges":[],
         "nations":[
           {"provinces":2,"cities":2,"population":800,"grain":7,"troops":5,"gold":1,"destiny":3,"enemies":[],"alive":true},
           {"id":"new","capital":0,"provinces":1,"cities":1,"population":400,"grain":2,"troops":2,"gold":4,"destiny":7,"enemies":[],"alive":true},
           {"id":"gone","capital":1,"provinces":0,"cities":0,"population":0,"grain":0,"troops":0,"gold":0,"destiny":0,"enemies":[],"alive":false}
         ]}
        """
        var state = try JSONDecoder().decode(GameState.self, from: Data(fixture.utf8))
        var map = try makeMap()
        let original = NationLiveSeat(name: "旧城", province: 0, city: 1)
        let moved = NationLiveSeat(name: "新城", province: 1, city: 0)
        var checks = 0
        func check(_ expected: NationLiveSeat?, _ context: String, nation: Int = 0) {
            let actual = NationLiveSeat.resolve(nation: nation, state: state, map: map)
            precondition(actual == expected, "\(context) → \(String(describing: actual))")
            checks += 1
        }

        check(original, "old snapshot without identity")
        state.nations[0].id = "old"
        state.nations[0].name = "改名后的国号"
        check(original, "same identity after rename")
        state.nations[0].id = "replacement"
        check(nil, "reused slot")
        state.nations[0].id = "old"
        state.owners[0] = 1
        check(nil, "lost original capital without a current report")
        state.owners[0] = 0
        map.meta.provinces[0].nation = 1
        check(nil, "mismatched original province")
        map.meta.provinces[0].nation = 0

        state.nations[0].capital = 0
        check(moved, "current capital overrides opening city")
        state.owners[1] = 1
        check(moved, "temporary occupation does not imply relocation")
        check(moved, "new country outside opening legend", nation: 1)
        state.nations[1].capital = nil
        check(nil, "new country without a capital", nation: 1)
        check(nil, "extinct country with stale city", nation: 2)
        check(nil, "negative nation", nation: -1)
        check(nil, "out-of-range nation", nation: state.nations.count)
        for index in [-1, -2, map.meta.cities.count, Int.max] {
            state.nations[0].capital = index
            check(nil, "invalid explicit capital \(index) cannot revive original city")
        }

        state.nations[0].capital = 0
        state.owners = [0]
        check(nil, "missing province in current frame")
        state.owners = [0, 0, 0]
        func changeCity(province: Int = 1, x: Float = 3, y: Float = 1, name: String = "新城") {
            map.meta.cities[0] = .init(id: "b", name: name, x: x, y: y, province: province)
        }
        changeCity(province: -1)
        check(nil, "negative province")
        changeCity(province: 2)
        check(nil, "province outside map")
        changeCity(x: .nan)
        check(nil, "nonfinite longitude")
        changeCity(y: .infinity)
        check(nil, "nonfinite latitude")
        changeCity(x: -1)
        check(nil, "negative map coordinate")
        changeCity(y: 3)
        check(nil, "outside map bounds")
        changeCity(name: " \n ")
        check(nil, "empty city name")
        changeCity(name: " 新城\n")
        check(moved, "normalized valid city")
        print("NationLiveSeat664Probe passed \(checks) checks")
    }

    // Two adjacent squares. The order of cities is intentionally different from province order.
    private static func makeMap() throws -> WorldMap {
        let meta = WorldMeta(format: "test", version: 2, seed: "seat", template: "custom", grid: "test",
            provinces: [
                .init(id: "p0", name: "甲州", x: 1, y: 1, nation: 0, terrain: "plain"),
                .init(id: "p1", name: "乙州", x: 3, y: 1, nation: 0, terrain: "plain")
            ],
            nations: [.init(id: "old", name: "甲", color: "", line: "", capital: 1, culture: "", polity: "", religion: "")],
            cities: [
                .init(id: "b", name: "新城", x: 3, y: 1, province: 1),
                .init(id: "a", name: "旧城", x: 1, y: 1, province: 0)
            ],
            labels: [], events: [], parchment: .init(x: 0, y: 0, width: 4, height: 2))
        var data = Data()
        func word(_ n: UInt32) { withUnsafeBytes(of: n.littleEndian) { data.append(contentsOf: $0) } }
        func point(_ x: Float, _ y: Float) { word(x.bitPattern); word(y.bitPattern) }
        word(0x574A474C); word(2); point(4, 2)
        word(2); word(8); word(0)
        word(0); word(4); word(8)
        for x: Float in [0, 2] {
            point(x, 0); point(x + 2, 0); point(x + 2, 2); point(x, 2)
        }
        word(0x00290029); word(0) // elevations and padded biomes
        word(0); word(1)          // province indices
        word(0); word(0)          // padded colours
        point(1, 1); point(3, 1)
        word(0); word(0); word(0); word(0)
        return try WorldMap(binary: data, meta: meta)
    }
}
