/// Only immutable, device-local geometry is shared. Each renderer replaces its
/// own list on a new frame, so zooming out cannot keep an old city in the queue.
final class SettlementMeshQueue<Owner: AnyObject> {
    enum Job: Hashable {
        case city(Int)
        case precinct(Int)
        case plot(Int)

        // A precinct cut also produces the original mesh for ordinary towns.
        var citySlot: Int? {
            switch self {
            case .city(let slot), .precinct(let slot): return slot
            case .plot: return nil
            }
        }

        private var order: Int {
            switch self {
            case .precinct(let slot): return slot * 3
            case .plot(let slot): return slot * 3 + 1
            case .city(let slot): return slot * 3 + 2
            }
        }

        static func ordered(_ lhs: Self, _ rhs: Self) -> Bool { lhs.order < rhs.order }
    }

    private struct Demand {
        weak var owner: Owner?
        var missing: Set<Job>
    }
    private var visible = [ObjectIdentifier: Demand]()
    private var running = [Job]()

    /// Both the mesh index and the plot index encode detail in the low bit.
    /// The fallback keeps the same culture, district, palace flag and transform.
    static func base(_ slot: Int) -> Int { slot & ~1 }

    func replace(_ owner: Owner, missing: Set<Job>) {
        if missing.isEmpty {
            if !visible.isEmpty { visible.removeValue(forKey: ObjectIdentifier(owner)) }
        } else {
            visible[ObjectIdentifier(owner)] = Demand(owner: owner, missing: missing)
        }
    }

    /// At most one small batch at a time. The next batch is selected from the
    /// latest frame even if its camera has crossed the whole map in between.
    func begin() -> [Job] {
        guard running.isEmpty, !visible.isEmpty else { return [] }
        var pending = Set<Job>()
        for demand in visible.values where demand.owner != nil {
            pending.formUnion(demand.missing)
        }
        for case .precinct(let slot) in pending { pending.remove(.city(slot)) }
        running = Array(pending.sorted(by: Job.ordered).prefix(3))
        return running
    }

    /// Failed allocations stop here too. A later visible frame may retry, but
    /// failure alone must never create a render loop on a paused map.
    func finish(ready: Set<Job>) -> [Owner] {
        var attempted = Set(running)
        for case .precinct(let slot) in running { attempted.insert(.city(slot)) }
        running.removeAll(keepingCapacity: true)
        var redraw = [Owner]()
        for (id, var demand) in visible {
            guard let owner = demand.owner else { visible.removeValue(forKey: id); continue }
            if !demand.missing.isDisjoint(with: ready) { redraw.append(owner) }
            demand.missing.subtract(attempted)
            visible[id] = demand.missing.isEmpty ? nil : demand
        }
        return redraw
    }
}
