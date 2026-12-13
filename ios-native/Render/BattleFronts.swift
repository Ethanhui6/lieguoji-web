import Foundation

/// One snapshot of the contacts reported by the simulation. A shared stretch
/// of ground does not make two different opponents fighting on it allies.
struct BattleFronts {
    struct Unit {
        let id: String
        let nation: Int
        let point: SIMD2<Float>
    }

    struct Facing: Equatable {
        let opponent: String
        let direction: SIMD2<Float>
        let midpoint: SIMD2<Float>
        fileprivate let distanceSquared: Float
    }

    struct Contact {
        let left: Int
        let right: Int
        let key: String
    }

    private(set) var contacts = [Contact]()
    private(set) var facing = [String: Facing]()

    init() {}

    /// Keep the overview sparse. Up close, give up to three adjacent
    /// engagements separate bars, without shifting the armies or their ink.
    static func badge(_ anchor: CGPoint, scale: CGFloat, detail: Bool,
                      occupied: [CGPoint], viewport: CGSize) -> CGPoint? {
        for lane in 0..<(detail ? 3 : 1) {
            let offset = CGFloat(lane == 1 ? 1 : (lane == 2 ? -1 : 0)) * 54 * scale
            let p = CGPoint(x: anchor.x + offset, y: anchor.y)
            if lane != 0 && (p.x < 25 * scale || p.x + 25 * scale > viewport.width) { continue }
            if !occupied.contains(where: { abs($0.x - p.x) < 50 * scale && abs($0.y - p.y) < 36 * scale }) {
                return p
            }
        }
        return nil
    }

    init(pairs: [[Int]]?, previous: [String: Facing], unit: (Int) -> Unit?) {
        guard let pairs, !pairs.isEmpty else { return }
        var seen = Set<SIMD2<Int>>()
        contacts.reserveCapacity(pairs.count)
        for pair in pairs where pair.count == 2 {
            let i = pair[0], j = pair[1]
            guard i != j, seen.insert(SIMD2(min(i,j), max(i,j))).inserted,
                  let a = unit(i), let b = unit(j), a.id != b.id, a.nation != b.nation,
                  a.nation >= 0, b.nation >= 0 else { continue }
            let delta = b.point - a.point
            let d2 = delta.x * delta.x + delta.y * delta.y
            let mid = a.point * 0.5 + b.point * 0.5
            guard d2.isFinite, let x = Int(exactly: (mid.x / 6).rounded(.down)),
                  let y = Int(exactly: (mid.y / 6).rounded(.down)) else { continue }
            let first = a.nation < b.nation
            let key = "\(x):\(y):\(min(a.nation,b.nation)):\(max(a.nation,b.nation))"
            contacts.append(Contact(left: first ? i : j, right: first ? j : i, key: key))
            let axis = d2 > 0.000001 ? delta / d2.squareRoot() : nil
            choose(a.id, b.id, axis: axis, distance: d2, mid: mid, previous: previous[a.id])
            choose(b.id, a.id, axis: axis.map { -$0 }, distance: d2, mid: mid, previous: previous[b.id])
        }
    }

    private mutating func choose(_ id: String, _ opponent: String, axis: SIMD2<Float>?,
                                 distance: Float, mid: SIMD2<Float>, previous: Facing?) {
        if let chosen = facing[id] {
            if chosen.opponent == previous?.opponent { return }
            if opponent != previous?.opponent && (distance > chosen.distanceSquared ||
                (distance == chosen.distanceSquared && opponent >= chosen.opponent)) { return }
        }
        // Coincident anchors have no bearing. Keep the last one for this
        // pair, or let the two symbols face one another in stable ID order.
        let fallback: SIMD2<Float> = id < opponent ? SIMD2(1, 0) : SIMD2(-1, 0)
        let prior = previous?.opponent == opponent ? previous?.direction : nil
        facing[id] = Facing(opponent: opponent, direction: axis ?? prior ?? fallback,
                            midpoint: mid, distanceSquared: distance)
    }

    /// Rotate along the short arc. A linear blend can get stuck facing away
    /// precisely when the new enemy is directly behind the old one.
    static func turn(from old: SIMD2<Float>?, to target: SIMD2<Float>, step: Float) -> SIMD2<Float> {
        guard let old, step < 1 else { return target }
        let dot = max(-1, min(1, old.x * target.x + old.y * target.y))
        if dot > 0.9999 { return target }
        let cross = old.x * target.y - old.y * target.x
        let angle = atan2(abs(cross) < 0.000001 ? 0 : cross, dot) * max(0, step)
        let c = cos(angle), s = sin(angle)
        return SIMD2(c * old.x - s * old.y, s * old.x + c * old.y)
    }
}
