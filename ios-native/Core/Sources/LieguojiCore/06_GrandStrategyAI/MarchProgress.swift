// Short, saved histories on the existing autonomy/watchdog records. No world-global cache.
enum MarchProgress {
    /// A guard column that has just stepped ashore still has to cover the last dry link
    /// to its post. A routine new offensive can wait for that link. Never apply a timer
    /// or a percentage to an arbitrary long journey.
    static func finishingLanding(_ route: ArmyTravel, at cell: Int, post: Int,
                                 isSea: (Int) -> Bool) -> Bool {
        let path = route.nodes
        guard route.status == .moving, path.count >= 3, path.last == post,
              route.leg >= 0, route.leg < path.count - 1,
              !isSea(post), !isSea(cell) else { return false }
        let shore = path.count - 2
        let current = route.leg + (route.crossed ? 1 : 0)
        guard current >= shore, path[current] == cell else { return false }
        return !isSea(path[shore]) && isSea(path[shore - 1])
    }

    static let window = 14
    static let maxIdleDays = 30

    /// Only count completed repetitions. A single return trip or a detour is not a loop.
    static func repeated(_ ids: [Int]) -> Bool {
        for period in 2...3 where ids.count >= 3 * period {
            let start = ids.count - 3 * period
            guard Set(ids.suffix(period)).count == period else { continue }
            if (start..<(ids.count - period)).allSatisfy({ ids[$0] == ids[$0 + period] }) { return true }
        }
        return false
    }

    /// Pairs of day and index, at most nine changes. Same stop on consecutive checks counts once.
    static func observe(_ record: JS, key: String, value: Int, day: Int) -> Bool {
        let saved = record[key]
        let old = saved.isArray ? saved.asArray : []
        if old.count >= 2, old.count <= 18, old.count.isMultiple(of: 2),
           old.last?.safeOptionalInt == value, let prior = old[old.count - 2].safeOptionalInt,
           prior <= day, prior > day - window { return false }
        var pairs = [JS]()
        var ids = [Int]()
        if old.count <= 18 && old.count.isMultiple(of: 2) {
            for i in stride(from: 0, to: old.count, by: 2) {
                guard let when = old[i].safeOptionalInt, when <= day, when > day - window,
                      let index = old[i+1].safeOptionalInt, index >= 0 else { continue }
                pairs.append(old[i]); pairs.append(old[i+1]); ids.append(index)
            }
        }
        if ids.last == value { return false }
        ids.append(value)
        pairs.append(.int(day)); pairs.append(.int(value))
        let loop = repeated(ids)
        record[key] = .array(Array(pairs.suffix(loop ? 2 : 18)))
        return loop
    }

    static func forgetOrders(_ row: JS) {
        guard !row.isNull else { return }
        if !row.orderTrail.isNull { row.delete("orderTrail") }
        if !row.loopUntil.isNull { row.delete("loopUntil") }
    }

    // High water mark for the current destination. A longer reroute may move legitimately
    // while failing to beat this mark. Keep that separate from a physically stationary unit.
    struct Sample {
        let advancing: Bool
        let overdue: Bool
        let cycling: Bool
    }

    static func sample(_ record: JS, travel: ArmyTravel, cell: Int, day: Int) -> Sample {
        guard travel.status == .moving, let end = travel.nodes.last else {
            if !record.routeEnd.isNull {
                for key in ["routeEnd", "routeBest", "routeOffset", "routeProgressDay", "routeCells", "routeFrom"] {
                    record.delete(key)
                }
            }
            return Sample(advancing: false, overdue: false, cycling: false)
        }
        let remaining = max(0, travel.nodes.count - 1 - travel.leg)
        let changed = record.routeEnd.safeOptionalInt != end || (record.routeProgressDay.safeOptionalInt ?? day) > day
        let from = travel.nodes.indices.contains(travel.leg) ? travel.nodes[travel.leg] : cell
        let best = record.routeBest.safeOptionalInt ?? Int.max
        let advancing = changed || remaining < best ||
            (remaining == best && record.routeFrom.safeOptionalInt == from && travel.offset > (record.routeOffset.optionalNumber ?? 0) + 0.000001)
        if changed {
            record.routeEnd = .int(end)
            record.delete("routeCells")
        }
        if advancing {
            record.routeBest = .int(remaining)
            record.routeFrom = .int(from)
            record.routeOffset = .num(travel.offset)
            record.routeProgressDay = .int(day)
        }
        let cycling = observe(record, key: "routeCells", value: cell, day: day)
        let overdue = day - (record.routeProgressDay.safeOptionalInt ?? day) >= maxIdleDays
        return Sample(advancing: advancing, overdue: overdue, cycling: cycling && !advancing)
    }
}
