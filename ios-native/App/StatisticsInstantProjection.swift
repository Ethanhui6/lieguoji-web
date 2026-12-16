import Foundation
import LieguojiCore

enum StatisticsInstantProjection {
    static func power(_ nations: [GameState.Nation]) -> [StatisticsRow]? {
        var rows: [StatisticsRow] = []
        var seenIDs = Set<String>()
        rows.reserveCapacity(nations.count)
        for (index, nation) in nations.enumerated() where nation.alive {
            guard let id = normalizedID(nation.id),
                  seenIDs.insert(id).inserted,
                  let name = nonEmptyName(nation.name),
                  let power = nation.compositePower,
                  power.isFinite, power >= 0,
                  let displayPower = Int(exactly: power.rounded(.toNearestOrAwayFromZero)) else {
                return nil
            }
            rows.append(StatisticsRow(name: name, nation: index, value: power, text: "综合 \(displayPower)", color: nation.color))
        }
        guard !rows.isEmpty else { return nil }
        rows.sort { lhs, rhs in
            if lhs.value != rhs.value { return lhs.value > rhs.value }
            if lhs.name != rhs.name { return lhs.name < rhs.name }
            return lhs.nation < rhs.nation
        }
        return rows
    }

    static func canOpen(_ row: StatisticsRow, from original: [GameState.Nation], now current: [GameState.Nation]) -> Bool {
        let index = row.nation
        guard original.indices.contains(index), current.indices.contains(index) else { return false }
        let origin = original[index]
        let target = current[index]
        switch (normalizedID(origin.id), normalizedID(target.id)) {
        case let (originID?, targetID?):
            return originID == targetID
                && isUnique(in: original) { normalizedID($0.id) == originID }
                && isUnique(in: current) { normalizedID($0.id) == targetID }
        case (nil, nil):
            guard let originName = nonEmptyName(origin.name), originName == nonEmptyName(target.name) else {
                return false
            }
            return isUnique(in: original) { $0.name == originName }
                && isUnique(in: current) { $0.name == originName }
        default:
            return false
        }
    }

    private static func normalizedID(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        return trimmed
    }

    private static func nonEmptyName(_ value: String?) -> String? {
        guard let value = value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return value
    }

    private static func isUnique(in nations: [GameState.Nation], matching predicate: (GameState.Nation) -> Bool) -> Bool {
        var count = 0
        for nation in nations where predicate(nation) {
            count += 1
            if count > 1 { return false }
        }
        return count == 1
    }
}
