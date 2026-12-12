import Foundation

extension GameState.Event {
    /// 按出现次数扣减旧记录，保留新记录的原顺序和同文异地事件。
    public static func additions(previous: [Self], current: [Self]) -> [Self] {
        guard !previous.isEmpty else { return current }
        if current.count >= previous.count && current.starts(with: previous) {
            return Array(current.dropFirst(previous.count))
        }
        var remaining = [Self: Int](minimumCapacity: previous.count)
        for event in previous { remaining[event, default: 0] += 1 }
        return current.filter { event in
            guard let n = remaining[event], n > 0 else { return true }
            remaining[event] = n - 1
            return false
        }
    }
}

private protocol RoutedUnit {
    var id: String { get }
    var pathHash: UInt32? { get }
    var pathSpeed: Float? { get set }
    var pathPoints: [Float]? { get set }
}
extension GameState.Army: RoutedUnit {}
extension GameState.Fleet: RoutedUnit {}

private extension RoutedUnit {
    var needsRoute: Bool { pathPoints == nil && (pathHash ?? 0) != 0 }
    mutating func restoreRoute(from old: Self) {
        guard needsRoute, old.pathHash == pathHash else { return }
        pathPoints = old.pathPoints
        if pathSpeed == nil { pathSpeed = old.pathSpeed }
    }

    /// 只为稳定 ID 存整数下标。无增删时复用旧数组，有变动时只复制一次。
    static func merged(_ base: [Self], changes: [Self], removed: [String]?) -> [Self] {
        guard !changes.isEmpty || removed?.isEmpty == false else { return base }
        var result = base
        if !changes.isEmpty {
            var positions = [String: Int](minimumCapacity: base.count + changes.count)
            for i in base.indices { positions[base[i].id] = i }
            for var update in changes {
                if let i = positions[update.id] {
                    update.restoreRoute(from: result[i])
                    result[i] = update
                } else {
                    positions[update.id] = result.count
                    result.append(update)
                }
            }
        }
        if let removed, !removed.isEmpty {
            let deleted = Set(removed)
            result.removeAll { deleted.contains($0.id) }
        }
        return result
    }

    /// 完整帧保留服务端顺序。只有下标错位且需要补路径时才建索引。
    static func restoreMissing(in units: inout [Self], from base: [Self]) {
        guard !base.isEmpty else { return }
        var positions: [String: Int]?
        for i in units.indices where units[i].needsRoute {
            let id = units[i].id
            if i < base.count && base[i].id == id {
                units[i].restoreRoute(from: base[i])
            } else {
                if positions == nil {
                    var lookup = [String: Int](minimumCapacity: base.count)
                    for j in base.indices where lookup[base[j].id] == nil { lookup[base[j].id] = j }
                    positions = lookup
                }
                if let j = positions?[id] { units[i].restoreRoute(from: base[j]) }
            }
        }
    }
}

extension GameState {
    public mutating func resolveUnitUpdates(from previous: GameState) {
        if armyDeltaMode == true {
            armies = Army.merged(previous.armies, changes: armies, removed: removedArmyIds)
            armyDeltaMode = false
            removedArmyIds = nil
        } else {
            Army.restoreMissing(in: &armies, from: previous.armies)
        }
        if fleetDeltaMode == true {
            fleets = Fleet.merged(previous.fleets ?? [], changes: fleets ?? [], removed: removedFleetIds)
            fleetDeltaMode = false
            removedFleetIds = nil
        } else if fleets != nil, let previousFleets = previous.fleets {
            Fleet.restoreMissing(in: &fleets!, from: previousFleets)
        }
    }
}

/// 保存当前画面一代路径。仅复用完整坐标相等的数组，不能单凭路径摘要复用。
public struct VisibleRouteCache {
    private struct Entry {
        let flat: [Float]
        let points: [SIMD2<Float>]
    }
    private var last: [String: Entry] = [:]
    private var current: [String: Entry] = [:]
    private var storedFloats = 0
    public init() {}

    public mutating func beginFrame() {
        swap(&current, &last)
        current.removeAll(keepingCapacity: true)
        storedFloats = 0
    }
    public mutating func endFrame() {
        last.removeAll(keepingCapacity: true)
    }

    public mutating func points(id: String, flat: [Float]?) -> [SIMD2<Float>] {
        guard let flat, flat.count >= 2 else { return [] }
        if let entry = current[id], entry.flat == flat { return entry.points }
        let keep = flat.count >= 16 && flat.count <= 262_144 - storedFloats && current.count < 2048
        if keep, let old = last[id], old.flat == flat {
            current[id] = old
            storedFloats += flat.count
            return old.points
        }
        var points = [SIMD2<Float>]()
        points.reserveCapacity(flat.count / 2)
        var i = 0
        while i + 1 < flat.count {
            let x = flat[i], y = flat[i + 1]
            if x.isFinite && y.isFinite { points.append(SIMD2(x, y)) }
            i += 2
        }
        if keep {
            current[id] = Entry(flat: flat, points: points)
            storedFloats += flat.count
        }
        return points
    }
}
