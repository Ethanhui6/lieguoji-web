#if TROOP_GROUP_PROBE
import Foundation
import Dispatch

@main
struct TroopGroupProbe {
    typealias Member = TroopBadgeGroups.Member
    static func m(_ i: Int, _ x: Float, _ y: Float = 0, _ n: Int = 1, _ p: Int = 2, _ t: Int = 1500) -> Member {
        Member(index: i, nation: n, province: p, x: x, y: y, count: t, capacity: 2000)
    }

    static func main() {
        var roster = GarrisonRoster()
        roster.add(id: "A", nation: 0, province: 1, count: 4, capacity: 1)
        roster.add(id: "A", nation: 0, province: 1, count: 4, capacity: 1)
        roster.add(id: "B", nation: 1, province: 1, count: 4, capacity: 5)
        roster.add(id: "C", nation: 0, province: 2, count: 4, capacity: 1)
        precondition(roster.matches.isEmpty)
        roster.add(id: "D", nation: 0, province: 1, count: 5, capacity: 7)
        precondition(roster.matches.count == 2 && roster.matches["A"]?.capacity == 4 && roster.matches["D"]?.count == 5)
        var builder = TroopBadgeGroups()
        let bad = [m(-2, 0), m(2, .infinity), m(17, .nan), m(9, 0, 0, -1), m(31, 0, 0, 0, -2), m(6, 0, 0, 1, 2, 0)]
        let chain = [m(9, -4), m(5, 4), m(3, 12), m(11, 4), m(12, 5), m(12, 0), m(10, 6, 0, 2), m(51, 6, 0, 1, 5)]
        let groups = builder.collect(bad + chain, radius: 8)
        precondition(groups.map(\.members) == [[9,5,11],[3,12]])
        precondition(groups[0].count == 4500 && groups[1].capacity == 4000)
        for invalid: Float in [0, -1, .nan, .infinity] {
            precondition(builder.collect(chain, radius: invalid).isEmpty)
        }
        let maxed = builder.collect([m(88, 1, 1, 0, 0, Int.max), m(12, 2, 1, 0, 0)], radius: 8)
        precondition(maxed.count == 1 && maxed[0].count == Int.max && maxed[0].capacity == Int.max)
        let limit: Float = .greatestFiniteMagnitude
        precondition(builder.collect([m(6, limit), m(4, -limit), m(2, limit)], radius: .leastNonzeroMagnitude).first?.members == [6,2])
        var layout = TroopSummaryLayout()
        precondition(!layout.begin(scale: .nan) && !layout.begin(scale: 1.9))
        precondition(layout.begin(scale: 1.5) && layout.begin(scale: 1.9))
        layout.add(m(2, 24))
        layout.add(m(9, 0))
        let group = layout.collect()[0]
        let rect = CGRect(x: 101, y: 110, width: 47, height: 16)
        let point = CGPoint(x: 106, y: 121)
        precondition(layout.hit(at: point) == nil && !layout.contains(2))
        layout.placed(group, rect: rect, ids: ["A", "D"])
        precondition(layout.contains(2) && layout.contains(9) && !layout.contains(4))
        precondition(layout.hit(at: point) == ["A", "D"])
        precondition(layout.hit(at: CGPoint(x: 106, y: 128)) == nil)
        precondition(layout.label(9999) == "合9999" && layout.label(16250) == "合1.6万")
        layout.clear()
        precondition(layout.hit(at: point) == nil && !layout.contains(9) && layout.collect().isEmpty)
        precondition(!layout.begin(scale: 2.12) && !layout.begin(scale: 1.9))
        for n in [60, 600, 6000] {
            let pile = (0..<n).map { m($0, -12) }
            let before = DispatchTime.now().uptimeNanoseconds
            for _ in 0..<200 {
                let result = builder.collect(pile, radius: 24)
                precondition(result.count == 1 && result[0].members.count == n && result[0].count == n * 1500)
            }
            print(n, "units 200 iterations, us/call", Double(DispatchTime.now().uptimeNanoseconds - before) / 200_000)
        }
        print("PASS troop groups, distance, ties, overflow, roster, zoom, placement and expiry")
    }
}
#endif
