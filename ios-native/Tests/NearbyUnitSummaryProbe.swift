#if NEARBY_UNIT_SUMMARY_PROBE
import Foundation

@main
enum NearbyUnitSummaryProbe {
    struct Hit: NearbyUnitIdentity {
        let key: String
        let fleet: Bool
        init(_ id: String, fleet: Bool = false) { self.key = id; self.fleet = fleet }
    }

    final class Visits {
        var keys = 0
        var details = 0
    }

    struct Unit: Identifiable {
        let key: String
        let nation: Int
        let count: Int
        let status: String
        let visits: Visits?
        var id: String { visits?.keys += 1; return key }
        init(_ key: String, _ nation: Int, _ count: Int, _ status: String = "", visits: Visits? = nil) {
            self.key = key
            self.nation = nation
            self.count = count
            self.status = status
            self.visits = visits
        }
    }

    static func summary(_ hits: [Hit], _ armies: [Unit], _ fleets: [Unit] = []) -> NearbyUnitSummary<Hit> {
        func detail(_ unit: Unit) -> (nation: Int, count: Int, status: String) {
            unit.visits?.details += 1
            return (unit.nation, unit.count, unit.status)
        }
        return NearbyUnitSummary(members: hits, armies: armies, fleets: fleets, army: detail, fleet: detail)
    }

    static func main() {
        let a = Hit("A"), ship = Hit("A", fleet: true), b = Hit("B"), c = Hit("C")
        let otherShip = Hit("D", fleet: true)
        let hits = [ship, a, b, otherShip, c, a, ship, Hit("missing"), Hit("")]
        let armies = [Unit("B", 3, 12000), Unit("A", 3, 500), Unit("C", 9, 250),
                      Unit("elsewhere", 3, 99999), Unit("", 9, 400)]
        let fleets = [Unit("D", 9, 7), Unit("A", 9, 12), Unit("elsewhere", 9, 101)]
        let first = summary(hits, armies, fleets)
        precondition(first.showsTotals && first.indices.count == 5)
        precondition(first.indices[a] == 1 && first.indices[ship] == 1)
        precondition(first.indices[b] == 0 && first.indices[c] == 2 && first.indices[otherShip] == 0)
        precondition(first.nations.map(\.id) == [9, 3])
        precondition(first.nations[0].detail == "陆军 1 支 · 250 人　舰队 2 支 · 19 艘")
        precondition(first.nations[1].detail == "陆军 2 支 · 12500 人")

        // The live arrays can be reordered or replaced on the same day.
        let next = summary(hits, [Unit("new", 4, 800), Unit("A", 7, 0), Unit("B", 3, 500, "destroyed"),
                                  Unit("C", 7, 120, "retreating")],
                           [Unit("A", 2, 5, "lost"), Unit("D", 8, 3)])
        precondition(next.indices.count == 2 && next.indices[ship] == nil && next.indices[a] == nil)
        precondition(next.indices[c] == 3 && next.indices[otherShip] == 1)
        precondition(next.nations.map(\.id) == [8, 7] && next.nations[0].detail == "舰队 1 支 · 3 艘")
        precondition(!summary([a, a, ship], armies, [Unit("A", 4, 0)]).showsTotals)
        precondition(summary([a], [Unit("A", 3, 0), Unit("A", 4, 500)]).indices.isEmpty)

        let overflow = summary([a, b], [Unit("A", 1, Int.max), Unit("B", 1, 1)])
        precondition(overflow.nations.first?.troops == Int.max)

        let land = Visits(), sea = Visits()
        let many = (0..<4096).map { Unit("army-\($0)", $0 % 7, 10, visits: land) }
        let allShips = (0..<512).map { Unit("fleet-\($0)", $0 % 5, 2, visits: sea) }
        let empty = summary([], many, allShips)
        precondition(!empty.showsTotals && land.keys == 0 && sea.keys == 0)
        let crowded = (0..<60).map { Hit("army-\($0 * 60)") }
        let result = summary(crowded, many, allShips)
        precondition(result.indices.count == 60 && result.nations.count == 7)
        precondition(result.nations.reduce(0) { $0 + $1.troops } == 600)
        precondition(land.keys == 3541 && land.details == 60 && sea.keys == 0 && sea.details == 0)
        print("NearbyUnitSummaryProbe passed: 60 hits, \(land.keys) ID reads, \(land.details) details, \(sea.keys) unrelated fleet reads")
    }
}
#endif
