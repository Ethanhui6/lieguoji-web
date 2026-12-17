import Foundation

struct TroopBadgeGroups {
    struct Member: Equatable {
        let index: Int
        let nation: Int
        let province: Int
        let x: Float
        let y: Float
        let count: Int
        let capacity: Int
    }

    struct Group: Equatable {
        let anchor: Int
        var members: [Int]
        var count: Int
        var capacity: Int
    }

    private struct ProvinceKey: Hashable {
        let nation: Int
        let province: Int
    }

    private struct BucketKey: Hashable {
        let nation: Int
        let province: Int
        let x: Int64
        let y: Int64
        let exactMask: UInt8
    }

    private struct Anchor {
        let index: Int
        let x: Float
        let y: Float
        var count: Int
        var capacity: Int
        var memberCount: Int
        var firstFollower: Int
        var lastFollower: Int
        var nextInBucket: Int
    }

    private struct Follower {
        let index: Int
        var next: Int
    }

    private static let gridLimit: Double = 67_108_864.0
    private static let cellScale: Double = 1.0 + (1.0 / 65_536.0)

    private var seenIndices: Set<Int> = []
    private var provinceState: [ProvinceKey: Int] = [:]
    private var buckets: [BucketKey: Int] = [:]
    private var anchors: [Anchor] = []
    private var followers: [Follower] = []

    init() {}

    mutating func collect(_ source: [Member], radius: Float) -> [Group] {
        guard radius.isFinite, radius > 0, source.count >= 2 else {
            return []
        }

        if !seenIndices.isEmpty { seenIndices.removeAll(keepingCapacity: true) }
        if !provinceState.isEmpty { provinceState.removeAll(keepingCapacity: true) }
        if !buckets.isEmpty { buckets.removeAll(keepingCapacity: true) }
        if !anchors.isEmpty { anchors.removeAll(keepingCapacity: true) }
        if !followers.isEmpty { followers.removeAll(keepingCapacity: true) }

        let radiusDouble = Double(radius)
        let radiusSq = radiusDouble * radiusDouble
        let cellSize = radiusDouble * Self.cellScale
        var multiGroupCount = 0

        for member in source {
            guard member.index >= 0,
                  member.nation >= 0,
                  member.province >= 0,
                  member.count > 0,
                  member.x.isFinite,
                  member.y.isFinite else {
                continue
            }
            guard seenIndices.insert(member.index).inserted else {
                continue
            }

            let mx = Double(member.x)
            let my = Double(member.y)
            let memberCapacity = max(member.capacity, member.count)
            let provinceKey = ProvinceKey(nation: member.nation, province: member.province)

            if let state = provinceState[provinceKey] {
                if state >= 0 {
                    let dx = mx - Double(anchors[state].x)
                    let dy = my - Double(anchors[state].y)
                    if dx * dx + dy * dy <= radiusSq {
                        attach(
                            memberIndex: member.index,
                            count: member.count,
                            capacity: memberCapacity,
                            to: state,
                            multiGroupCount: &multiGroupCount
                        )
                    } else {
                        provinceState[provinceKey] = -1
                        let firstAnchor = anchors[state]
                        let firstKey = Self.makeBucketKey(
                            nation: member.nation,
                            province: member.province,
                            x: firstAnchor.x,
                            y: firstAnchor.y,
                            cellSize: cellSize
                        )
                        insertIntoBucket(anchorSlot: state, key: firstKey)

                        let newSlot = appendAnchor(
                            index: member.index,
                            x: member.x,
                            y: member.y,
                            count: member.count,
                            capacity: memberCapacity
                        )
                        let newKey = Self.makeBucketKey(
                            nation: member.nation,
                            province: member.province,
                            x: member.x,
                            y: member.y,
                            cellSize: cellSize
                        )
                        insertIntoBucket(anchorSlot: newSlot, key: newKey)
                    }
                } else {
                    let (xKey, exactX) = Self.axisKey(member.x, cellSize: cellSize)
                    let (yKey, exactY) = Self.axisKey(member.y, cellSize: cellSize)
                    let exactMask: UInt8 = (exactX ? 1 : 0) | (exactY ? 2 : 0)

                    let bestAnchor = findNearestAnchor(
                        nation: member.nation,
                        province: member.province,
                        mx: mx,
                        my: my,
                        xKey: xKey,
                        yKey: yKey,
                        exactX: exactX,
                        exactY: exactY,
                        exactMask: exactMask,
                        radiusSq: radiusSq
                    )

                    if bestAnchor >= 0 {
                        attach(
                            memberIndex: member.index,
                            count: member.count,
                            capacity: memberCapacity,
                            to: bestAnchor,
                            multiGroupCount: &multiGroupCount
                        )
                    } else {
                        let newSlot = appendAnchor(
                            index: member.index,
                            x: member.x,
                            y: member.y,
                            count: member.count,
                            capacity: memberCapacity
                        )
                        let newKey = BucketKey(
                            nation: member.nation,
                            province: member.province,
                            x: xKey,
                            y: yKey,
                            exactMask: exactMask
                        )
                        insertIntoBucket(anchorSlot: newSlot, key: newKey)
                    }
                }
            } else {
                let slot = appendAnchor(
                    index: member.index,
                    x: member.x,
                    y: member.y,
                    count: member.count,
                    capacity: memberCapacity
                )
                provinceState[provinceKey] = slot
            }
        }

        guard multiGroupCount > 0 else {
            return []
        }

        var result: [Group] = []
        result.reserveCapacity(multiGroupCount)

        for anchor in anchors where anchor.memberCount >= 2 {
            var members: [Int] = []
            members.reserveCapacity(anchor.memberCount)
            members.append(anchor.index)
            var cursor = anchor.firstFollower
            while cursor >= 0 {
                let follower = followers[cursor]
                members.append(follower.index)
                cursor = follower.next
            }
            result.append(Group(
                anchor: anchor.index,
                members: members,
                count: anchor.count,
                capacity: anchor.capacity
            ))
        }

        return result
    }

    @inline(__always)
    private mutating func appendAnchor(
        index: Int,
        x: Float,
        y: Float,
        count: Int,
        capacity: Int
    ) -> Int {
        let slot = anchors.count
        anchors.append(Anchor(
            index: index,
            x: x,
            y: y,
            count: count,
            capacity: capacity,
            memberCount: 1,
            firstFollower: -1,
            lastFollower: -1,
            nextInBucket: -1
        ))
        return slot
    }

    @inline(__always)
    private mutating func attach(
        memberIndex: Int,
        count: Int,
        capacity: Int,
        to anchorSlot: Int,
        multiGroupCount: inout Int
    ) {
        let followerSlot = followers.count
        followers.append(Follower(index: memberIndex, next: -1))

        let tail = anchors[anchorSlot].lastFollower
        if tail < 0 {
            anchors[anchorSlot].firstFollower = followerSlot
            multiGroupCount += 1
        } else {
            followers[tail].next = followerSlot
        }
        anchors[anchorSlot].lastFollower = followerSlot
        anchors[anchorSlot].memberCount += 1
        anchors[anchorSlot].count = Self.saturatingAdd(anchors[anchorSlot].count, count)
        anchors[anchorSlot].capacity = Self.saturatingAdd(anchors[anchorSlot].capacity, capacity)
    }

    @inline(__always)
    private mutating func insertIntoBucket(anchorSlot: Int, key: BucketKey) {
        anchors[anchorSlot].nextInBucket = buckets.updateValue(anchorSlot, forKey: key) ?? -1
    }

    private func findNearestAnchor(
        nation: Int,
        province: Int,
        mx: Double,
        my: Double,
        xKey: Int64,
        yKey: Int64,
        exactX: Bool,
        exactY: Bool,
        exactMask: UInt8,
        radiusSq: Double
    ) -> Int {
        let dxStart: Int64 = exactX ? 0 : -1
        let dxEnd: Int64 = exactX ? 0 : 1
        let dyStart: Int64 = exactY ? 0 : -1
        let dyEnd: Int64 = exactY ? 0 : 1

        var bestAnchor = -1
        var bestDistSq = Double.infinity

        var dy = dyStart
        while dy <= dyEnd {
            let cy = yKey + dy
            var dx = dxStart
            while dx <= dxEnd {
                let key = BucketKey(
                    nation: nation,
                    province: province,
                    x: xKey + dx,
                    y: cy,
                    exactMask: exactMask
                )
                if var candidate = buckets[key] {
                    while candidate >= 0 {
                        let anchor = anchors[candidate]
                        let diffX = mx - Double(anchor.x)
                        let diffY = my - Double(anchor.y)
                        let distSq = diffX * diffX + diffY * diffY
                        if distSq <= radiusSq {
                            if distSq < bestDistSq || (distSq == bestDistSq && candidate < bestAnchor) {
                                bestDistSq = distSq
                                bestAnchor = candidate
                            }
                        }
                        candidate = anchor.nextInBucket
                    }
                }
                dx += 1
            }
            dy += 1
        }

        return bestAnchor
    }

    @inline(__always)
    private static func makeBucketKey(
        nation: Int,
        province: Int,
        x: Float,
        y: Float,
        cellSize: Double
    ) -> BucketKey {
        let (xKey, exactX) = axisKey(x, cellSize: cellSize)
        let (yKey, exactY) = axisKey(y, cellSize: cellSize)
        let exactMask: UInt8 = (exactX ? 1 : 0) | (exactY ? 2 : 0)
        return BucketKey(
            nation: nation,
            province: province,
            x: xKey,
            y: yKey,
            exactMask: exactMask
        )
    }

    @inline(__always)
    private static func axisKey(_ raw: Float, cellSize: Double) -> (Int64, Bool) {
        let q = Double(raw) / cellSize
        if abs(q) < gridLimit {
            return (Int64(q.rounded(.down)), false)
        }
        return (Int64(raw.bitPattern), true)
    }

    @inline(__always)
    private static func saturatingAdd(_ lhs: Int, _ rhs: Int) -> Int {
        let (sum, overflow) = lhs.addingReportingOverflow(rhs)
        return overflow ? Int.max : sum
    }
}

/// 军事视图的同州兵力合计与普通舆图的军标合并是两件事。后者只按营垒间距、
/// 阵营和陆海类型收拢，锚点始终是实际的首支部队，绝不取移动的平均坐标。
struct MapMarkerGroups {
    private var index = TroopBadgeGroups()
    private var members: [TroopBadgeGroups.Member] = []
    private(set) var hidden: Set<Int> = []
    private(set) var leaders: Set<Int> = []
    private(set) var followers: [String: [String]] = [:]
    private(set) var scale = 0.0

    func needsUpdate(enabled: Bool, zoom: Double) -> Bool {
        let allowed = enabled && zoom.isFinite && zoom > 0 && zoom < (scale > 0 ? 2.95 : 2.55)
        if !allowed { return scale > 0 }
        // 比例在小范围内来回变化时保留既有分组。平移不参与分组。
        return scale == 0 || zoom < scale * 0.90 || zoom > scale * 1.11
    }

    mutating func begin(enabled: Bool, zoom: Double) {
        if needsUpdate(enabled: enabled, zoom: zoom) {
            scale = enabled && zoom.isFinite && zoom > 0 && zoom < (scale > 0 ? 2.95 : 2.55) ? zoom : 0
        }
        members.removeAll(keepingCapacity: true)
        hidden.removeAll(keepingCapacity: true)
        leaders.removeAll(keepingCapacity: true)
        followers.removeAll(keepingCapacity: true)
    }

    mutating func add(_ i: Int, nation: Int, naval: Bool, position: SIMD2<Float>) {
        // 此级别为正俯视，旋转不改变点间距离。
        members.append(.init(index: i, nation: nation, province: naval ? 1 : 0,
                             x: position.x * Float(scale), y: position.y * Float(scale), count: 1, capacity: 1))
    }

    mutating func finish(icon: Float, key: (Int) -> String) {
        for group in index.collect(members, radius: max(16, min(26, icon * 1.12))) {
            leaders.insert(group.anchor)
            hidden.formUnion(group.members.dropFirst())
            followers[key(group.anchor)] = group.members.dropFirst().map(key)
        }
    }
}
