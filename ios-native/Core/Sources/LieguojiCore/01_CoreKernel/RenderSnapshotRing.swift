import Foundation

/// v38.5.5（Phase 2）不可变三缓冲渲染快照环（`RenderSnapshotRing`）：
/// 将后台推演线程与前台 120Hz Metal / SwiftUI 渲染线程彻底解耦，零 `JSONEncoder`/`JSONDecoder` 往返：
/// - 写端（推演线程）原子发布最新不可变值快照并单调递增 `generation`；
/// - 若渲染线程尚未消费旧帧，自动折叠覆盖（coalesce），杜绝 64× 极速推演时主线程堆积数百旧帧引发卡顿与内存暴涨；
/// - 读端（120Hz VSync）以极短自旋/互斥锁 O(1) 取得只读快照引用，绝不阻塞后台 `step()`。
public final class RenderSnapshotRing<Snapshot: Sendable>: @unchecked Sendable {
    public struct Stats: Sendable, Equatable {
        public let published: UInt64
        public let consumed: UInt64
        public let coalesced: UInt64
        public let latestGeneration: UInt64
    }

    private let lock = NSLock()
    private var slots: [Snapshot?] = [nil, nil, nil]
    private var slotGenerations: [UInt64] = [0, 0, 0]
    private var writeCursor: Int = 0
    private var latestSlot: Int = -1
    private var lastConsumedGen: UInt64 = 0
    private var publishedCount: UInt64 = 0
    private var consumedCount: UInt64 = 0
    private var coalescedCount: UInt64 = 0
    private var generation: UInt64 = 0

    public init() {}

    /// 发布一份新的不可变快照，返回单调递增的帧版本号 `generation`。
    @discardableResult
    public func publish(_ snapshot: Snapshot) -> UInt64 {
        lock.lock()
        if latestSlot >= 0 && slotGenerations[latestSlot] > lastConsumedGen {
            coalescedCount &+= 1
        }
        generation &+= 1
        let gen = generation
        let target = writeCursor
        slots[target] = snapshot
        slotGenerations[target] = gen
        latestSlot = target
        writeCursor = (writeCursor + 1) % 3
        publishedCount &+= 1
        lock.unlock()
        return gen
    }

    /// 仅当存在比 `afterGeneration` 更新的快照时返回之（渲染线程 120Hz 零冗余重绘）。
    public func readIfNewer(after afterGeneration: UInt64) -> (generation: UInt64, snapshot: Snapshot)? {
        lock.lock()
        defer { lock.unlock() }
        guard latestSlot >= 0 else { return nil }
        let gen = slotGenerations[latestSlot]
        guard gen > afterGeneration, let snap = slots[latestSlot] else { return nil }
        if gen > lastConsumedGen {
            lastConsumedGen = gen
            consumedCount &+= 1
        }
        return (gen, snap)
    }

    /// 直接读取最近一次已发布的快照（不推进 `consumed` 计数，供只读 UI 面板查询）。
    public func peekLatest() -> (generation: UInt64, snapshot: Snapshot)? {
        lock.lock()
        defer { lock.unlock() }
        guard latestSlot >= 0, let snap = slots[latestSlot] else { return nil }
        return (slotGenerations[latestSlot], snap)
    }

    public var stats: Stats {
        lock.lock()
        defer { lock.unlock() }
        return Stats(
            published: publishedCount,
            consumed: consumedCount,
            coalesced: coalescedCount,
            latestGeneration: generation
        )
    }

    public func reset() {
        lock.lock()
        slots = [nil, nil, nil]
        slotGenerations = [0, 0, 0]
        writeCursor = 0
        latestSlot = -1
        lastConsumedGen = 0
        lock.unlock()
    }
}

/// 极简纯值渲染帧快照（供 Metal GPU Instanced 120Hz 插值与领土差量上传，零 JS 引用）。
public struct CompactWorldSnapshot: Sendable, Equatable {
    public struct ArmyStamp: Sendable, Equatable {
        public let idHash: UInt64
        public let nation: Int32
        public let province: Int32
        public let troops: Int32
        public let x: Float
        public let y: Float
        public let headingX: Float
        public let headingY: Float
        public let moraleRatio: Float
        public let flags: UInt16 // bit0=fighting, bit1=moving, bit2=embarked, bit3=encircled, bit4=retreating
        public init(idHash: UInt64, nation: Int32, province: Int32, troops: Int32, x: Float, y: Float, headingX: Float = 1, headingY: Float = 0, moraleRatio: Float = 1, flags: UInt16 = 0) {
            self.idHash = idHash; self.nation = nation; self.province = province; self.troops = troops
            self.x = x; self.y = y; self.headingX = headingX; self.headingY = headingY
            self.moraleRatio = moraleRatio; self.flags = flags
        }
    }

    public struct FleetStamp: Sendable, Equatable {
        public let idHash: UInt64
        public let nation: Int32
        public let ships: Int32
        public let x: Float
        public let y: Float
        public let flags: UInt16 // bit0=fighting, bit1=moving, bit2=escorting, bit3=blockading
        public init(idHash: UInt64, nation: Int32, ships: Int32, x: Float, y: Float, flags: UInt16 = 0) {
            self.idHash = idHash; self.nation = nation; self.ships = ships; self.x = x; self.y = y; self.flags = flags
        }
    }

    public struct OwnerDiff: Sendable, Equatable {
        public let province: Int32
        public let owner: Int32
        public init(province: Int32, owner: Int32) { self.province = province; self.owner = owner }
    }

    public let day: Int
    public let year: Int
    public let month: Int
    public let dayOfMonth: Int
    public let ownersHash: UInt64
    public let ownerDiffs: ContiguousArray<OwnerDiff>
    public let armies: ContiguousArray<ArmyStamp>
    public let fleets: ContiguousArray<FleetStamp>

    public init(
        day: Int,
        year: Int,
        month: Int,
        dayOfMonth: Int,
        ownersHash: UInt64,
        ownerDiffs: ContiguousArray<OwnerDiff>,
        armies: ContiguousArray<ArmyStamp>,
        fleets: ContiguousArray<FleetStamp>
    ) {
        self.day = day; self.year = year; self.month = month; self.dayOfMonth = dayOfMonth
        self.ownersHash = ownersHash; self.ownerDiffs = ownerDiffs; self.armies = armies; self.fleets = fleets
    }

    /// 直接从 `GameState`（无 JSON 编解码）构建极简纯值快照并计算与上一帧 `previousOwners` 的差量州列表。
    public static func from(state: GameState, previousOwners: inout [Int]) -> CompactWorldSnapshot {
        var diffs = ContiguousArray<OwnerDiff>()
        if let delta = state.ownersDelta, !delta.isEmpty {
            diffs.reserveCapacity(delta.count / 2)
            var i = 0
            while i + 1 < delta.count {
                let p = delta[i], o = delta[i + 1]
                diffs.append(OwnerDiff(province: Int32(p), owner: Int32(o)))
                if p >= 0 && p < previousOwners.count { previousOwners[p] = o }
                i += 2
            }
        } else if !state.owners.isEmpty {
            if previousOwners.count != state.owners.count {
                previousOwners = state.owners
                diffs.reserveCapacity(state.owners.count)
                for (p, o) in state.owners.enumerated() {
                    diffs.append(OwnerDiff(province: Int32(p), owner: Int32(o)))
                }
            } else {
                for p in 0..<state.owners.count where previousOwners[p] != state.owners[p] {
                    previousOwners[p] = state.owners[p]
                    diffs.append(OwnerDiff(province: Int32(p), owner: Int32(state.owners[p])))
                }
            }
        }
        var h: UInt64 = 14695981039346656037
        for o in previousOwners { h = (h ^ UInt64(bitPattern: Int64(o))) &* 1099511628211 }

        var aOut = ContiguousArray<ArmyStamp>()
        aOut.reserveCapacity(state.armies.count)
        for a in state.armies {
            var flg: UInt16 = 0
            if a.status == "fighting" { flg |= 1 }
            if a.travel == "moving" { flg |= 2 }
            if a.embarked == true { flg |= 4 }
            if a.encircled == true { flg |= 8 }
            if a.status == "retreating" { flg |= 16 }
            var hx: Float = 1, hy: Float = 0
            if let pts = a.pathPoints, pts.count >= 2 {
                let dx = pts[0] - a.x, dy = pts[1] - a.y
                let d = (dx * dx + dy * dy).squareRoot()
                if d > 1e-4 { hx = dx / d; hy = dy / d }
            }
            aOut.append(ArmyStamp(
                idHash: stableHash(a.id),
                nation: Int32(a.nation),
                province: Int32(a.province),
                troops: Int32(a.troops),
                x: a.x, y: a.y,
                headingX: hx, headingY: hy,
                moraleRatio: max(0, min(1, Float(a.morale) / 100.0)),
                flags: flg
            ))
        }
        var fOut = ContiguousArray<FleetStamp>()
        if let fleets = state.fleets {
            fOut.reserveCapacity(fleets.count)
            for fl in fleets {
                var flg: UInt16 = 0
                if fl.status == "fighting" { flg |= 1 }
                if fl.travel == "moving" { flg |= 2 }
                if fl.escorting == true { flg |= 4 }
                if fl.blockading == true { flg |= 8 }
                fOut.append(FleetStamp(
                    idHash: stableHash(fl.id),
                    nation: Int32(fl.nation),
                    ships: Int32(fl.ships),
                    x: fl.x, y: fl.y,
                    flags: flg
                ))
            }
        }
        return CompactWorldSnapshot(
            day: state.day,
            year: state.displayYear,
            month: state.date.month,
            dayOfMonth: state.date.day,
            ownersHash: h,
            ownerDiffs: diffs,
            armies: aOut,
            fleets: fOut
        )
    }

    @inline(__always)
    private static func stableHash(_ s: String) -> UInt64 {
        var h: UInt64 = 14695981039346656037
        for b in s.utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
        return h
    }
}
