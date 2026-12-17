import Foundation

// 每次兵情快照只保留同国同州存在第二支驻军的候选。没有同驻军队时，
// 缩远也不必额外访问军标。绝不从显示用的“万”字反算兵力。
struct GarrisonRoster {
    struct Strength {
        let count: Int
        let capacity: Int
    }
    private struct Post: Hashable {
        let nation: Int
        let province: Int
    }
    private var first: [Post: (String, Strength)] = [:]
    private(set) var matches: [String: Strength] = [:]

    mutating func add(id: String, nation: Int, province: Int, count: Int, capacity: Int) {
        guard !id.isEmpty, nation >= 0, province >= 0, count > 0 else { return }
        let key = Post(nation: nation, province: province)
        let strength = Strength(count: count, capacity: max(count, capacity))
        if let other = first[key] {
            guard other.0 != id else { return }
            matches[other.0] = other.1
            matches[id] = strength
        } else {
            first[key] = (id, strength)
        }
    }
}

struct TroopSummaryLayout {
    struct Hit {
        let rect: CGRect
        let ids: [String]
    }
    private var grouping = TroopBadgeGroups()
    private var distant = false
    private(set) var clusterRadius: Float = 24
    private var covered: Set<Int> = []
    private var hits: [Hit] = []
    private var labels: [Int: String] = [:]
    private(set) var members: [TroopBadgeGroups.Member] = []

    mutating func clear() {
        hits.removeAll(keepingCapacity: true)
        covered.removeAll(keepingCapacity: true)
        members.removeAll(keepingCapacity: true)
    }

    mutating func begin(scale: Double) -> Bool {
        // 两个阈值之间沿用上一帧，捏合停在分界处不会反复拆合。
        _ = begin(scale: scale, visibleUnits: 0, mountainShare: 0, militaryView: false)
        clusterRadius = 24
        return distant
    }

    mutating func begin(scale: Double, visibleUnits: Int, mountainShare: Float,
                        militaryView: Bool) -> MountainClusterPolicy.ClusterConfig {
        let cfg = MountainClusterPolicy.clusterConfig(scale: scale, wasMerging: distant, visibleUnits: visibleUnits,
                                                      mountainShare: mountainShare, militaryView: militaryView)
        distant = cfg.mergeActive
        clusterRadius = cfg.radius
        return cfg
    }

    mutating func add(_ member: TroopBadgeGroups.Member) {
        members.append(member)
    }

    mutating func collect(radius: Float? = nil) -> [TroopBadgeGroups.Group] {
        guard distant, members.count > 1 else { return [] }
        return grouping.collect(members, radius: radius ?? clusterRadius)
    }

    mutating func label(_ count: Int) -> String {
        if let cached = labels[count] { return cached }
        let value = count < 10_000 ? "合\(count)" : String(format: "合%.1f万", Double(count) / 10_000)
        if labels.count >= 256 { labels.removeAll(keepingCapacity: true) }
        labels[count] = value
        return value
    }

    // 只有确实避让成功的合计牌才占用成员。放不下时仍尝试原来的单军牌。
    mutating func placed(_ group: TroopBadgeGroups.Group, rect: CGRect, ids: [String]) {
        guard ids.count == group.members.count, ids.count > 1, !rect.isEmpty else { return }
        covered.formUnion(group.members)
        hits.append(Hit(rect: rect, ids: ids))
    }

    func contains(_ index: Int) -> Bool {
        !covered.isEmpty && covered.contains(index)
    }

    func hit(at point: CGPoint) -> [String]? {
        guard point.x.isFinite, point.y.isFinite else { return nil }
        return hits.first { $0.rect.contains(point) }?.ids
    }
}
