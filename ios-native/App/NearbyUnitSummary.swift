import Foundation

/// Army and fleet identifiers occupy separate namespaces.
protocol NearbyUnitIdentity: Hashable {
    var key: String { get }
    var fleet: Bool { get }
}

/// A sparse lookup for the markers that were under the finger. Never retain
/// complete army/fleet arrays or add the country's other units to these totals.
struct NearbyUnitSummary<Member: NearbyUnitIdentity> {
    struct Nation: Identifiable {
        let id: Int
        var armies = 0
        var troops = 0
        var fleets = 0
        var ships = 0

        var detail: String {
            var parts = [String]()
            if armies > 0 { parts.append("陆军 \(armies) 支 · \(troops) 人") }
            if fleets > 0 { parts.append("舰队 \(fleets) 支 · \(ships) 艘") }
            return parts.joined(separator: "　")
        }
    }

    private(set) var indices = [Member: Int]()
    private(set) var nations = [Nation]()
    var showsTotals: Bool { indices.count > 1 }

    init<Army: Identifiable, Fleet: Identifiable>(
        members: [Member], armies: [Army], fleets: [Fleet],
        army: (Army) -> (nation: Int, count: Int, status: String),
        fleet: (Fleet) -> (nation: Int, count: Int, status: String)
    ) where Army.ID == String, Fleet.ID == String {
        var land = Set<String>(), sea = Set<String>()
        for member in members where !member.key.isEmpty {
            if member.fleet { sea.insert(member.key) } else { land.insert(member.key) }
        }
        var armyPositions = Self.positions(in: armies, wanted: &land)
        var fleetPositions = Self.positions(in: fleets, wanted: &sea)
        var nationSlots = [Int: Int]()
        // Resolve the first matching ID just like GameModel, then group in
        // tap order, never dictionary order. Duplicate hits count only once.
        for member in members {
            let index = member.fleet ? fleetPositions.removeValue(forKey: member.key)
                                     : armyPositions.removeValue(forKey: member.key)
            guard let index else { continue }
            let item = member.fleet ? fleet(fleets[index]) : army(armies[index])
            guard item.count > 0, item.status != (member.fleet ? "lost" : "destroyed") else { continue }
            indices[member] = index
            let slot = nationSlots[item.nation] ?? nations.count
            if slot == nations.count {
                nationSlots[item.nation] = slot
                nations.append(Nation(id: item.nation))
            }
            if member.fleet {
                nations[slot].fleets += 1
                nations[slot].ships += min(Int.max - nations[slot].ships, item.count)
            } else {
                nations[slot].armies += 1
                nations[slot].troops += min(Int.max - nations[slot].troops, item.count)
            }
        }
    }

    private static func positions<Unit: Identifiable>(in units: [Unit], wanted: inout Set<String>) -> [String: Int]
        where Unit.ID == String {
        var result = [String: Int](minimumCapacity: wanted.count)
        guard !wanted.isEmpty else { return result }
        for index in units.indices {
            let id = units[index].id
            if wanted.remove(id) == nil { continue }
            result[id] = index
            if wanted.isEmpty { break }
        }
        return result
    }
}
