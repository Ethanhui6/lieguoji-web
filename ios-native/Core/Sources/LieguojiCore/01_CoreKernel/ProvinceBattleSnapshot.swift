import Foundation

/// One immutable province reading. A war is a diplomatic grouping, a contact is
/// a pair of units. Neither implies that every unit in the province is fighting.
public struct ProvinceBattleSnapshot: Sendable {
    public struct Side: Sendable {
        public let nations: [Int]
        public let present: [GameState.Army]
        public let incoming: [GameState.Army]
        public let withdrawing: [GameState.Army]
        public let troops: Int
        public let engagedTroops: Int
        public let engagedIDs: Set<String>

        fileprivate init(members: Set<Int>, lead: Int, here: [GameState.Army],
                         enRoute: [GameState.Army], engaged: Set<String>) {
            let units = here.filter { members.contains($0.nation) }
            present = units.filter { $0.status != "retreating" }
            withdrawing = units.filter { $0.status == "retreating" }
            incoming = enRoute.filter { members.contains($0.nation) }
            troops = present.reduce(0) { $0 + $1.troops }
            engagedIDs = engaged
            engagedTroops = present.reduce(0) { $0 + (engaged.contains($1.id) ? $1.troops : 0) }
            // Include every actual local affiliation, even when the formal war
            // leader has sent no troops. The controlling state still owns its city.
            let local = Set(present.map(\.nation))
            nations = (local.contains(lead) || local.isEmpty ? [lead] : []) + local.subtracting([lead]).sorted()
        }
    }

    public struct Front: Identifiable, Sendable {
        public enum Phase: Sendable { case engaged, besieged, standoff, withdrawal, incursion }
        public let id: String
        public let war: GameState.War?
        /// Measured at the same tick as the roster. Unavailable for an
        /// informal contact or an inconsistent date from a restored save.
        public let elapsedWarDays: Int?
        public let defendsProvince: Bool
        public let left: Side
        public let right: Side
        public let phase: Phase
        public let contactCount: Int
        public var leftShare: Double? {
            let sum = Double(left.troops) + Double(right.troops)
            return sum > 0 ? Double(left.troops) / sum : nil
        }
    }

    /// province + day + immutable state + the owning view's world identity scope all lookups.
    public let province: Int
    public let day: Int
    public let local: [GameState.Army]
    public let fronts: [Front]
    public let events: [GameState.Event]
    public let removals: [GameState.ArmyRemoval]
    public let siege: GameState.Siege?

    private struct Pair: Hashable {
        let a: Int
        let b: Int
        init(_ first: Int, _ second: Int) { a = min(first, second); b = max(first, second) }
    }

    public init(state: GameState, province: Int, focusNation: Int = -1) {
        self.province = province
        day = state.day
        guard state.owners.indices.contains(province) else {
            local = []; fronts = []; events = []; removals = []; siege = nil
            return
        }
        let controller = state.owners[province]
        let localSiege = state.sieges.first { $0.province == province }
        siege = localSiege
        // The event stream is a rolling window. Only show records actually tied
        // to this place. Events lack a war ID, so do not assign them to a side.
        events = state.events.reversed().filter {
            $0.province == province && $0.day <= state.day && !$0.text.isEmpty &&
            ["battle", "occupation", "military", "siege", "war", "peace"].contains($0.kind)
        }.sorted { $0.day > $1.day }
        removals = (state.removedArmies ?? []).reversed().filter {
            $0.province == province && $0.day <= state.day && $0.reason == "combat"
        }.sorted { $0.day > $1.day }

        var seen = Set<String>(), here = [GameState.Army](), inbound = [GameState.Army]()
        for a in state.armies where a.province == province || a.destination == province {
            guard a.troops > 0, !a.id.isEmpty, a.status != "destroyed",
                  state.nations.indices.contains(a.nation), seen.insert(a.id).inserted else { continue }
            if a.province == province && a.embarked != true && a.status != "embarked" {
                here.append(a)
            } else if a.destination == province && a.travel == "moving" && a.status != "retreating" {
                inbound.append(a)
            }
        }
        local = here
        guard !here.isEmpty else { fronts = []; return }
        let nations = Set(here.map(\.nation))
        let localIDs = Set(here.lazy.filter { $0.status != "retreating" }.map(\.id))
        var contacts = Set<Pair>()
        for pair in state.contacts ?? [] where pair.count == 2 {
            guard state.armies.indices.contains(pair[0]), state.armies.indices.contains(pair[1]) else { continue }
            let a = state.armies[pair[0]], b = state.armies[pair[1]]
            guard a.id != b.id, localIDs.contains(a.id), localIDs.contains(b.id) else { continue }
            contacts.insert(Pair(pair[0], pair[1]))
        }
        var results = [Front](), covered = Set<Pair>()
        func append(id: String, war: GameState.War?, left: Set<Int>, right: Set<Int>, first: Int, second: Int) {
            let home = left.contains(controller)
            let visibleLeft = nations.intersection(left), visibleRight = nations.intersection(right)
            guard !visibleRight.isEmpty, home || !visibleLeft.isEmpty else { return }
            var leftIDs = Set<String>(), rightIDs = Set<String>(), contactCount = 0
            for pair in contacts {
                let a = state.armies[pair.a], b = state.armies[pair.b]
                if left.contains(a.nation), right.contains(b.nation) {
                    leftIDs.insert(a.id); rightIDs.insert(b.id)
                } else if left.contains(b.nation), right.contains(a.nation) {
                    leftIDs.insert(b.id); rightIDs.insert(a.id)
                } else { continue }
                contactCount += 1
            }
            let l = Side(members: left, lead: home ? controller : first, here: here, enRoute: inbound, engaged: leftIDs)
            let r = Side(members: right, lead: second, here: here, enRoute: inbound, engaged: rightIDs)
            let phase: Front.Phase
            if contactCount > 0 { phase = .engaged }
            else if r.present.isEmpty || (l.present.isEmpty && !l.withdrawing.isEmpty) { phase = .withdrawal }
            else if home && localSiege != nil { phase = .besieged }
            else if l.present.isEmpty { phase = .incursion }
            else { phase = .standoff }
            let elapsed = war.flatMap { conflict -> Int? in
                guard conflict.startDay >= 0, conflict.startDay <= state.day else { return nil }
                return state.day - conflict.startDay
            }
            results.append(Front(id: id, war: war, elapsedWarDays: elapsed, defendsProvince: home, left: l, right: r,
                                 phase: phase, contactCount: contactCount))
            for a in home ? visibleLeft.union([controller]) : visibleLeft {
                for b in visibleRight { covered.insert(Pair(a, b)) }
            }
        }

        // Use explicit war membership. In territory controlled by the original
        // attacker the local roles reverse. Never infer an alliance from a shared foe.
        for war in state.wars {
            guard state.nations.indices.contains(war.attacker), state.nations.indices.contains(war.defender),
                  war.attacker != war.defender else { continue }
            var a: Set<Int> = [war.attacker], d: Set<Int> = [war.defender]
            let attackSide = war.participants.first { $0.nation == war.attacker }?.side
            let defenseSide = war.participants.first { $0.nation == war.defender }?.side
            for p in war.participants where state.nations.indices.contains(p.nation) {
                if p.nation == war.attacker || p.nation == war.defender { continue }
                if p.side == attackSide && p.side != defenseSide { a.insert(p.nation) }
                if p.side == defenseSide && p.side != attackSide { d.insert(p.nation) }
            }
            // A corrupt membership cannot put the same unit on both sides.
            let disputed = a.intersection(d)
            a.subtract(disputed); d.subtract(disputed)
            let reverse = a.contains(controller)
            append(id: "war-\(war.id)-\(war.startDay)", war: war, left: reverse ? a : d, right: reverse ? d : a,
                   first: reverse ? war.attacker : war.defender, second: reverse ? war.defender : war.attacker)
        }
        // Older streams may only supply hostile pairs. Split those by actual
        // hostility and avoid re-adding a pair already covered by an active war.
        var known = nations
        if state.nations.indices.contains(controller) { known.insert(controller) }
        for nation in known.sorted() {
            for foe in state.nations[nation].enemies.sorted() where foe != nation && known.contains(foe) {
                let pair = Pair(nation, foe)
                guard !covered.contains(pair) else { continue }
                let left = pair.b == controller ? pair.b : pair.a
                let right = left == pair.a ? pair.b : pair.a
                append(id: "pair-\(pair.a)-\(pair.b)", war: nil, left: [left], right: [right], first: left, second: right)
            }
        }
        if focusNation >= 0, let i = results.firstIndex(where: { front in
            front.left.nations.contains(focusNation) || front.right.nations.contains(focusNation)
        }), i > 0 { results.insert(results.remove(at: i), at: 0) }
        fronts = results
    }
}
