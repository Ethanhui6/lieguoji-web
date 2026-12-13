import Foundation
import LieguojiCore

/// 归属单个面板，关闭时一起释放。禁止以日期或数量猜测内容相同。
/// 输入数组由 Swift 写时复制共享，未改动时相等比较可直接命中同一片存储。
final class PanelReading<Key: Equatable, Value> {
    private var last: (key: Key, value: Value)?

    func read(_ key: Key, build: () -> Value) -> Value {
        if let last, last.key == key { return last.value }
        let value = build()
        last = (key, value)
        return value
    }
}

/// 与 ProvinceBattleSnapshot 的读取范围一致。外交、接战与伤亡都可能在同一天更新。
struct ProvinceReadingKey: Equatable {
    let world: UUID
    let province: Int
    let day: Int
    let owner: Int?
    let nations: [GameState.Nation]
    let wars: [GameState.War]
    let sieges: [GameState.Siege]
    let siegeAttacker: Int?
    let contacts: [[Int]]?
    let events: [GameState.Event]
    let removals: [GameState.ArmyRemoval]?
    let armies: [GameState.Army]

    init(world: UUID, province: Int, state: GameState, siegeAttacker: Int? = nil) {
        self.siegeAttacker = siegeAttacker
        self.world = world
        self.province = province
        day = state.day
        owner = state.owners.indices.contains(province) ? state.owners[province] : nil
        nations = state.nations
        wars = state.wars
        sieges = state.sieges
        contacts = state.contacts
        events = state.events
        removals = state.removedArmies
        armies = state.armies
    }
}

/// 两个榜单只需前五与前四。按原序遍历，兵力相同的后到者排在已有条目之后。
struct ArmyHighlights {
    let strongest: [Int]
    let troubled: [Int]
    let counts: [(title: String, value: Int, hot: Bool)]
    let powers: [Power]
    let kinds: [Share]

    struct Power: Identifiable { let id: Int; let troops: Int; let armies: Int }
    struct Share: Identifiable { let id: String; let troops: Int }

    init(_ armies: [GameState.Army], labels: [String: String]) {
        var top = [Int](), bad = [Int]()
        top.reserveCapacity(6)
        bad.reserveCapacity(5)
        var byNation = [Int: (troops: Int, count: Int)]()
        var byKind = [String: Int]()
        var moving = 0, fighting = 0, sieging = 0, resting = 0

        func offer(_ index: Int, to list: inout [Int], limit: Int) {
            let strength = armies[index].troops
            if list.count == limit, let last = list.last, armies[last].troops >= strength { return }
            let at = list.firstIndex { armies[$0].troops < strength } ?? list.endIndex
            list.insert(index, at: at)
            if list.count > limit { list.removeLast() }
        }

        for (index, army) in armies.enumerated() {
            offer(index, to: &top, limit: 5)
            if army.encircled == true || army.supplies <= 0 || army.status == "retreating" {
                offer(index, to: &bad, limit: 4)
            }
            if army.status == "fighting" { fighting += 1 }
            else if army.status == "sieging" { sieging += 1 }
            else if army.travel == "moving" { moving += 1 }
            else { resting += 1 }
            var sum = byNation[army.nation] ?? (troops: 0, count: 0)
            sum.troops += army.troops
            sum.count += 1
            byNation[army.nation] = sum
            byKind[labels[army.unit] ?? army.unit, default: 0] += army.troops
        }
        strongest = top
        troubled = bad
        counts = [("交战", fighting, fighting > 0), ("围城", sieging, sieging > 0), ("行军", moving, false), ("驻守", resting, false)]
        powers = Array(byNation.map { Power(id: $0.key, troops: $0.value.troops, armies: $0.value.count) }
            .sorted { $0.troops != $1.troops ? $0.troops > $1.troops : $0.id < $1.id }.prefix(6))
        kinds = Array(byKind.map { Share(id: $0.key, troops: $0.value) }
            .sorted { $0.troops != $1.troops ? $0.troops > $1.troops : $0.id < $1.id }.prefix(6))
    }
}
