import Foundation

/// One snapshot of the contacts reported by the simulation. A shared stretch
/// of ground does not make two different opponents fighting on it allies.
struct BattleFronts {
    struct Unit {
        let id: String
        let nation: Int
        let point: SIMD2<Float>
    }

    struct Target: Equatable {
        let opponent: String
        let direction: SIMD2<Float>
        let midpoint: SIMD2<Float>
        fileprivate let distanceSquared: Float
    }

    struct Facing: Equatable {
        fileprivate var primary: Target
        fileprivate var others = [Target]()
        var opponent: String { primary.opponent }
        var direction: SIMD2<Float> { primary.direction }
        var midpoint: SIMD2<Float> { primary.midpoint }

        // The simulated contact can arrive before its final steps have
        // appeared on screen. Keep any already-present opponent in play.
        fileprivate func target(_ id: String) -> Target? {
            primary.opponent == id ? primary : others.first { $0.opponent == id }
        }

        // A flag faces one enemy. The ink belongs to every actual encounter,
        // including a contact that neither side picked as its main bearing.
        func forEachReady(excluding approaching: (String) -> Bool, _ visit: (Target) -> Void) {
            if !approaching(primary.opponent) { visit(primary) }
            for item in others where !approaching(item.opponent) { visit(item) }
        }

        func ready(preferred: String? = nil, excluding approaching: (String) -> Bool) -> Target? {
            // The last opponent actually on screen may be a secondary contact.
            // A newcomer finishing its approach must not steal that facing.
            if let preferred, let held = target(preferred), !approaching(preferred) { return held }
            if !approaching(primary.opponent) { return primary }
            var nearest: Target?
            for item in others where !approaching(item.opponent) {
                if let best = nearest, best.distanceSquared < item.distanceSquared ||
                    (best.distanceSquared == item.distanceSquared && best.opponent <= item.opponent) { continue }
                nearest = item
            }
            return nearest
        }
    }

    struct Contact {
        let left: Int
        let right: Int
        let key: String
    }

    private(set) var contacts = [Contact]()
    private(set) var facing = [String: Facing]()

    init() {}

    // MapEffects positions the entire layer, not just the 44 pt bar. The
    // label sits 42 pt above the anchor, the naval art ends 29 pt below it
    // and the outer chevrons reach 28 pt sideways. Leave a little clearance.
    private static let badgeLanes: [(CGFloat, CGFloat)] = [
        (0, 0), (1, 0), (-1, 0), (0, -1), (0, 1),
        (1, -1), (-1, -1), (1, 1), (-1, 1),
        (2, 0), (-2, 0), (0, -2), (0, 2)
    ]

    static func badge(_ anchor: CGPoint, scale: CGFloat, detail: Bool,
                      occupied: [CGPoint], viewport: CGSize,
                      blocked: (CGRect) -> Bool = { _ in false }) -> CGPoint? {
        guard scale.isFinite, scale > 0, anchor.x.isFinite, anchor.y.isFinite,
              viewport.width.isFinite, viewport.height.isFinite else { return nil }
        let side = 30 * scale, top = 43 * scale, bottom = 30 * scale
        let right = viewport.width - side, lower = viewport.height - bottom
        guard side <= right, top <= lower,
              anchor.x >= -side, anchor.x <= viewport.width + side,
              anchor.y >= -bottom, anchor.y <= viewport.height + top else { return nil }
        let x = min(right, max(side, anchor.x)), y = min(lower, max(top, anchor.y))
        // Both the pan and zoom paths use these stable, bounded slots.
        // The overview keeps a single mark, close-ups can also use rows.
        for (dx, dy) in badgeLanes.prefix(detail ? badgeLanes.count : 1) {
            let p = CGPoint(x: x + dx * 62 * scale, y: y + dy * 75 * scale)
            guard p.x >= side, p.x <= right, p.y >= top, p.y <= lower else { continue }
            if !occupied.contains(where: { abs($0.x - p.x) < 2 * side && abs($0.y - p.y) < top + bottom }) {
                let footprint = CGRect(x: p.x - side, y: p.y - top, width: 2 * side, height: top + bottom)
                if !blocked(footprint) { return p }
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
        // Coincident anchors have no bearing. Keep the last one for this
        // pair, or let the two symbols face one another in stable ID order.
        let fallback: SIMD2<Float> = id < opponent ? SIMD2(1, 0) : SIMD2(-1, 0)
        let target = Target(opponent: opponent, direction: axis ?? previous?.target(opponent)?.direction ?? fallback,
                            midpoint: mid, distanceSquared: distance)
        guard let chosen = facing[id]?.primary else {
            facing[id] = Facing(primary: target)
            return
        }
        let keep = chosen.opponent == previous?.opponent || (opponent != previous?.opponent &&
            (distance > chosen.distanceSquared || (distance == chosen.distanceSquared && opponent >= chosen.opponent)))
        facing[id]?.others.append(keep ? target : chosen)
        if !keep { facing[id]?.primary = target }
    }

    /// Rotate along the short arc. A linear blend can get stuck facing away
    /// precisely when the new enemy is directly behind the old one.
    static func turn(from old: SIMD2<Float>?, to target: SIMD2<Float>, step: Float,
                     limit: Float = .infinity) -> SIMD2<Float> {
        guard let old, step < 1 else { return target }
        let dot = max(-1, min(1, old.x * target.x + old.y * target.y))
        if dot > 0.9999 { return target }
        let cross = old.x * target.y - old.y * target.x
        let arc = atan2(abs(cross) < 0.000001 ? 0 : cross, dot) * max(0, step)
        let angle = max(-limit, min(limit, arc))
        let c = cos(angle), s = sin(angle)
        return SIMD2(c * old.x - s * old.y, s * old.x + c * old.y)
    }

    /// Ease into the final bearing, but cap the initial sweep on a slow frame.
    static func combatTurn(from old: SIMD2<Float>?, to target: SIMD2<Float>,
                           elapsed: Double, immediate: Bool) -> SIMD2<Float> {
        guard !immediate, let old, old != target else { return target }
        let dt = Float(min(0.05, max(0, elapsed)))
        return turn(from: old, to: target, step: 1 - exp(-dt * 18), limit: dt * 3.5 * .pi)
    }
}
