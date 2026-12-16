import Foundation

public extension GameState.Siege {
    static func active(in state: GameState, province: Int) -> GameState.Siege? {
        for record in state.sieges where record.province == province {
            if let valid = record.current(in: state) { return valid }
        }
        return nil
    }

    /// Reject obsolete fortifications when the city has already changed hands.
    func current(in state: GameState) -> GameState.Siege? {
        guard progress.isFinite, state.owners.indices.contains(province) else { return nil }
        let holder = state.owners[province]
        guard state.nations.indices.contains(holder), nation == holder || nation == -1 else { return nil }
        let remaining = min(1, max(0, progress > 1 ? progress / 100 : progress))
        let assailant = attacker.flatMap { state.nations.indices.contains($0) && $0 != holder ? $0 : nil }
        return GameState.Siege(province: province, nation: holder, progress: remaining, attacker: assailant)
    }
}

/// Use the same belligerents for the war bar, the map and the province roster.
/// A third country needs an unambiguous side. Sharing a foe is not enough.
public struct WarParticipants: Sendable {
    public let attackers: Set<Int>
    public let defenders: Set<Int>

    public init(_ war: GameState.War, nationCount: Int) {
        var a: Set<Int> = [], d: Set<Int> = []
        let valid = 0..<max(0, nationCount)
        if valid.contains(war.attacker), valid.contains(war.defender), war.attacker != war.defender {
            a.insert(war.attacker)
            d.insert(war.defender)
            let attack = Set(war.participants.filter { $0.nation == war.attacker }.map(\.side))
            let defense = Set(war.participants.filter { $0.nation == war.defender }.map(\.side))
            for p in war.participants where valid.contains(p.nation) {
                guard p.nation != war.attacker, p.nation != war.defender else { continue }
                if attack.count == 1, attack.contains(p.side), !defense.contains(p.side) { a.insert(p.nation) }
                if defense.count == 1, defense.contains(p.side), !attack.contains(p.side) { d.insert(p.nation) }
            }
        }
        let disputed = a.intersection(d)
        attackers = a.subtracting(disputed)
        defenders = d.subtracting(disputed)
    }

    public func opposed(_ x: Int, _ y: Int) -> Bool {
        (attackers.contains(x) && defenders.contains(y)) || (attackers.contains(y) && defenders.contains(x))
    }

    public func sieges(in state: GameState) -> [GameState.Siege] {
        var seen = Set<Int>()
        return state.sieges.compactMap { entry in
            guard let item = entry.current(in: state), let attacker = item.attacker,
                  opposed(item.nation, attacker), seen.insert(item.province).inserted else { return nil }
            return item
        }
    }
}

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
        /// Only present troops. A blocked sea route or low reserves alone
        /// do not establish that a unit has lost its entire supply line.
        public var encircledCount: Int { present.lazy.filter { $0.encircled == true }.count }
        public var cutSupplyCount: Int { present.lazy.filter { $0.supplyState == "cut" }.count }

        public func roster(engagedOnly: Bool) -> [GameState.Army] {
            engagedOnly ? present.filter { engagedIDs.contains($0.id) } : present
        }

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

    public struct Opponent: Identifiable, Sendable {
        public let id: String
        public let nation: Int
        public let name: String
        fileprivate init(_ a: GameState.Army) {
            id = a.id
            nation = a.nation
            name = a.name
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
        public fileprivate(set) var phase: Phase
        public fileprivate(set) var isSiege = false
        public let contactCount: Int
        /// Only the opposing units on this particular front, ordered by stable ID.
        public let opponents: [String: [Opponent]]
        /// Most recent confirmed modifiers per directed local contact.
        public fileprivate(set) var combatFactors: [BattleFactors] = []
        public var engagedShare: Double? {
            let total = Double(left.engagedTroops) + Double(right.engagedTroops)
            return total > 0 ? Double(left.engagedTroops) / total : nil
        }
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

    /// A shared encounter, seen from either side of a province line. Do not
    /// import the neighbour's forces into the local garrison or its totals.
    public struct BorderContact: Identifiable, Sendable {
        public struct ID: Hashable, Sendable {
            let here: String
            let there: String
        }
        public let here: GameState.Army
        public let there: GameState.Army
        public var id: ID { ID(here: here.id, there: there.id) }

        public func involves(_ a: String, _ b: String) -> Bool {
            (here.id == a && there.id == b) || (here.id == b && there.id == a)
        }
    }
    public let borderContacts: [BorderContact]

    /// The army sheet opens the selected unit's fight, not just its nation's
    /// first war here. Prefer a local opponent, then its opposite at the gate.
    public func opponentID(for unit: GameState.Army) -> String? {
        guard !unit.id.isEmpty, unit.province == province, unit.troops > 0,
              unit.status != "destroyed", unit.status != "retreating",
              unit.status != "embarked", unit.embarked != true,
              local.contains(where: { $0.id == unit.id && $0.nation == unit.nation }) else { return nil }
        var best: String?
        for front in fronts {
            guard let foe = front.opponents[unit.id]?.first else { continue }
            if best.map({ foe.id < $0 }) ?? true { best = foe.id }
        }
        return best ?? borderContacts.first { $0.here.id == unit.id }?.there.id
    }

    public let events: [GameState.Event]
    public let removals: [GameState.ArmyRemoval]
    public let siege: GameState.Siege?

    private struct Pair: Hashable {
        let a: Int
        let b: Int
        init(_ first: Int, _ second: Int) { a = min(first, second); b = max(first, second) }
    }

    public init(state: GameState, province: Int, focusNation: Int = -1, reportedAttacker: Int? = nil) {
        self.province = province
        day = state.day
        guard state.owners.indices.contains(province) else {
            local = []; fronts = []; borderContacts = []; events = []; removals = []; siege = nil
            return
        }
        let controller = state.owners[province]
        var localSiege = GameState.Siege.active(in: state, province: province)
        if localSiege?.attacker == nil, let attacker = reportedAttacker,
           attacker != controller, state.nations.indices.contains(attacker) {
            localSiege?.attacker = attacker
        }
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
        var localIndices = Set<Int>()
        for (index, a) in state.armies.enumerated() where a.province == province || a.destination == province {
            guard a.troops > 0, !a.id.isEmpty, a.status != "destroyed",
                  state.nations.indices.contains(a.nation), seen.insert(a.id).inserted else { continue }
            if a.province == province && a.embarked != true && a.status != "embarked" {
                here.append(a)
                if a.status != "retreating" { localIndices.insert(index) }
            } else if a.destination == province && a.travel == "moving" && a.status != "retreating" {
                inbound.append(a)
            }
        }
        local = here
        guard !here.isEmpty else { fronts = []; borderContacts = []; return }
        let nations = Set(here.map(\.nation))
        var contacts = Set<Pair>()
        var border = [BorderContact]()
        var seenBorders = Set<BorderContact.ID>()
        for pair in state.contacts ?? [] where pair.count == 2 {
            let x = pair[0], y = pair[1]
            guard x != y else { continue }
            let xHere = localIndices.contains(x), yHere = localIndices.contains(y)
            if xHere && yHere {
                contacts.insert(Pair(x, y))
                continue
            }
            guard xHere || yHere else { continue }
            let other = xHere ? y : x
            guard state.armies.indices.contains(other) else { continue }
            let a = state.armies[xHere ? x : y], b = state.armies[other]
            guard b.province != province, state.owners.indices.contains(b.province),
                  state.nations.indices.contains(b.nation), a.nation != b.nation,
                  !b.id.isEmpty, a.id != b.id, b.troops > 0, b.embarked != true,
                  b.status != "retreating", b.status != "destroyed", b.status != "embarked",
                  a.x.isFinite, a.y.isFinite, b.x.isFinite, b.y.isFinite else { continue }
            let clash = BorderContact(here: a, there: b)
            if seenBorders.insert(clash.id).inserted { border.append(clash) }
        }
        borderContacts = border.sorted {
            if $0.there.province != $1.there.province { return $0.there.province < $1.there.province }
            if $0.here.id != $1.here.id { return $0.here.id < $1.here.id }
            return $0.there.id < $1.there.id
        }
        // Remote frames can arrive with a reordered roster. Index once by
        // stable IDs, then intersect with each front's live contacts below.
        var factors = [BattleFactors.ID: BattleFactors]()
        for unit in here {
            guard let records = unit.battleFactors else { continue }
            for item in records where item.attackerID == unit.id && item.hasEffect {
                if let newer = factors[item.id], newer.tick >= item.tick { continue }
                factors[item.id] = item
            }
        }
        var results = [Front](), covered = Set<Pair>()
        func append(id: String, war: GameState.War?, left: Set<Int>, right: Set<Int>, first: Int, second: Int) {
            let home = left.contains(controller)
            let visibleLeft = nations.intersection(left), visibleRight = nations.intersection(right)
            guard !visibleRight.isEmpty, home || !visibleLeft.isEmpty else { return }
            var leftIDs = Set<String>(), rightIDs = Set<String>(), contactCount = 0
            var foes = [String: [Opponent]]()
            var readings = [BattleFactors]()
            func include(_ a: GameState.Army, _ b: GameState.Army) {
                let key = BattleFactors.ID(attacker: a.id, opponent: b.id)
                guard let item = factors[key], item.matches(a, b, owner: controller, day: state.day) else { return }
                readings.append(item)
            }
            for pair in contacts {
                let a = state.armies[pair.a], b = state.armies[pair.b]
                if left.contains(a.nation), right.contains(b.nation) {
                    leftIDs.insert(a.id); rightIDs.insert(b.id)
                } else if left.contains(b.nation), right.contains(a.nation) {
                    leftIDs.insert(b.id); rightIDs.insert(a.id)
                } else { continue }
                contactCount += 1
                foes[a.id, default: []].append(Opponent(b))
                foes[b.id, default: []].append(Opponent(a))
                if !factors.isEmpty {
                    include(a, b)
                    include(b, a)
                }
            }
            readings.sort {
                $0.attackerID == $1.attackerID ? $0.opponentID < $1.opponentID : $0.attackerID < $1.attackerID
            }
            for key in foes.keys where (foes[key]?.count ?? 0) > 1 {
                foes[key]?.sort { $0.id < $1.id }
            }
            let l = Side(members: left, lead: home ? controller : first, here: here, enRoute: inbound, engaged: leftIDs)
            let r = Side(members: right, lead: second, here: here, enRoute: inbound, engaged: rightIDs)
            let phase: Front.Phase
            if contactCount > 0 { phase = .engaged }
            else if r.present.isEmpty || (l.present.isEmpty && !l.withdrawing.isEmpty) { phase = .withdrawal }
            else if l.present.isEmpty { phase = .incursion }
            else { phase = .standoff }
            let elapsed = war.flatMap { conflict -> Int? in
                guard conflict.startDay >= 0, conflict.startDay <= state.day else { return nil }
                return state.day - conflict.startDay
            }
            results.append(Front(id: id, war: war, elapsedWarDays: elapsed, defendsProvince: home, left: l, right: r,
                                 phase: phase, contactCount: contactCount, opponents: foes, combatFactors: readings))
            for a in home ? visibleLeft.union([controller]) : visibleLeft {
                for b in visibleRight { covered.insert(Pair(a, b)) }
            }
        }

        // Use explicit war membership. In territory controlled by the original
        // attacker the local roles reverse. Never infer an alliance from a shared foe.
        for war in state.wars {
            guard state.nations.indices.contains(war.attacker), state.nations.indices.contains(war.defender),
                  war.attacker != war.defender else { continue }
            let sides = WarParticipants(war, nationCount: state.nations.count)
            let a = sides.attackers, d = sides.defenders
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
        // Local snapshots identify the attacking nation. Compact or old frames
        // may have only the city owner. Do not mark every war as a siege.
        if let siege = localSiege {
            let candidates = results.indices.filter { index in
                let line = results[index]
                guard line.defendsProvince, !line.right.present.isEmpty else { return false }
                if let attacker = siege.attacker {
                    return line.right.present.contains { $0.nation == attacker }
                }
                return true
            }
            if candidates.count == 1, let index = candidates.first {
                results[index].isSiege = true
                if results[index].phase != .engaged { results[index].phase = .besieged }
            }
        }
        if focusNation >= 0, let i = results.firstIndex(where: { front in
            front.left.nations.contains(focusNation) || front.right.nations.contains(focusNation)
        }), i > 0 { results.insert(results.remove(at: i), at: 0) }
        fronts = results
    }
}
