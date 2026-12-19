import Foundation
import LieguojiCore

/// Rank a handful of resting places in the map's point coordinates. The map,
/// its hit targets and the permanent navigation bar never follow a notice.
enum MapNoticePlacement {
    enum Kind { case news, dock, toast }

    private struct Choice {
        let rect: CGRect
        var selected = false
        var corner = false
        var route = false
        var troops = 0
        var cost: Int {
            (selected ? 1000 : 0) + (corner ? 100 : 0) + (route ? 50 : 0) + min(40, troops)
        }
    }

    static func offset(kind: Kind, anchor: CGRect, viewport: CGSize, hud: MapHUDLayout,
                       camera: MapCamera, map: CGSize, roller: CGFloat,
                       troops: [MapAnnotationLayout.ProjectedTroop], selected: (Int) -> Bool,
                       route: [SIMD2<Float>], previous: CGSize = .zero, positioned: Bool = false) -> CGSize {
        guard camera.isValid, !anchor.isEmpty, !anchor.isInfinite, !anchor.isNull,
              viewport.width.isFinite, viewport.height.isFinite,
              viewport.width >= anchor.width, viewport.height >= anchor.height else { return .zero }
        let edge = hud.insets
        let left = edge.leading + (edge.rail == true ? 62 : 12)
        let right = viewport.width - edge.trailing - max(12, edge.sidebar) - anchor.width
        let middle = viewport.height / 2
        let ceiling = edge.top + (hud.visible ? max(48, hud.top) : 0) + 8
        let floor = viewport.height - edge.bottom - hud.bottom - hud.dockLift - 8
        // A notice and a command strip can coexist. Keep them on their own
        // sides of the map and leave the centre open for the target reticle.
        let start: CGFloat
        let limit: CGFloat
        switch kind {
        case .news:
            start = anchor.minY
            limit = max(start, min(middle - 12, floor) - anchor.height)
        case .dock:
            start = anchor.minY
            limit = min(start, max(middle + 12, ceiling))
        case .toast:
            start = max(ceiling, min(anchor.minY, floor - anchor.height))
            limit = min(start, max(middle + 12, ceiling))
        }
        var choices = [Choice]()
        let gap = max(50, anchor.height + 12)
        let direction: CGFloat = kind == .news ? 1 : -1
        for row in 0...2 {
            let y = start + direction * min(abs(limit - start), CGFloat(row) * gap)
            func add(_ x: CGFloat) {
                choices.append(Choice(rect: CGRect(origin: CGPoint(x: x, y: y), size: anchor.size)))
            }
            add(anchor.minX)
            if kind != .dock && right > left {
                if anchor.minX - left > 24 { add(left) }
                if right - anchor.minX > 24 { add(right) }
            }
            if y == limit { break }
        }
        let vp = (Double(viewport.width), Double(viewport.height))
        func point(_ x: Double, _ y: Double) -> CGPoint {
            let p = camera.toScreen(x: x, y: y, viewport: vp)
            return CGPoint(x: p.x, y: p.y)
        }
        // Protect the end caps even on a tilted chart. A bounding box of the
        // entire map would put all four corners in the wrong place after rotation.
        let cap = min(96, max(30, roller + 8))
        for x in [0, Double(map.width)] {
            for y in [0, Double(map.height)] {
                let p = point(x, y)
                let area = CGRect(x: p.x - cap, y: p.y - cap, width: 2 * cap, height: 2 * cap)
                for i in choices.indices where choices[i].rect.intersects(area) { choices[i].corner = true }
            }
        }
        // Reuse the submitted pass, including displaced banners and fleet icons.
        // No simulation lookup, roster copy or second troop projection.
        for troop in troops where troop.inViewport {
            let x = CGFloat(troop.sx), y = CGFloat(troop.sy)
            let r = max(23, CGFloat(troop.markerSize) * 0.65 + 5)
            if kind == .news ? y - r - 18 > middle : y + r + 18 < middle { continue }
            let area = CGRect(x: x - r, y: y - r - 18, width: 2*r, height: 2*r + 36)
            let picked = selected(troop.spriteIdx)
            for i in choices.indices where choices[i].rect.intersects(area) {
                choices[i].troops += 1
                if picked { choices[i].selected = true }
            }
        }
        var last: CGPoint?
        for p in route {
            guard p.x.isFinite, p.y.isFinite else { last = nil; continue }
            let next = point(Double(p.x), Double(p.y))
            if let last {
                for i in choices.indices where !choices[i].route {
                    choices[i].route = crosses(last, next, choices[i].rect.insetBy(dx: -9, dy: -9))
                }
            }
            last = next
        }
        // A passing bystander must not make a button alternate between two
        // equally good positions. Prefer the settled position on ties.
        let old = anchor.offsetBy(dx: previous.width, dy: previous.height)
        var best = choices[0]
        for choice in choices.dropFirst() where choice.cost < best.cost ||
            (choice.cost == best.cost && choice.rect == old) { best = choice }
        // The unshifted position is also a real resting place. Two nearby armies
        // can straddle a slot boundary for several consecutive updates. Switch
        // only for a meaningful improvement, except for protected targets.
        if positioned || previous != .zero,
           let settled = choices.first(where: {
               abs($0.rect.minX - old.minX) < 0.5 && abs($0.rect.minY - old.minY) < 0.5
           }),
           settled.selected == best.selected, settled.corner == best.corner,
           settled.route == best.route, settled.troops <= best.troops + 2 {
            return CGSize(width: settled.rect.minX - anchor.minX, height: settled.rect.minY - anchor.minY)
        }
        return CGSize(width: best.rect.minX - anchor.minX, height: best.rect.minY - anchor.minY)
    }

    /// Clip a real segment. Checking only waypoints misses long crossings, while
    /// the bounding box of a diagonal rejects empty space on both sides.
    static func crosses(_ a: CGPoint, _ b: CGPoint, _ box: CGRect) -> Bool {
        var lo: CGFloat = 0, hi: CGFloat = 1
        func clip(_ start: CGFloat, _ end: CGFloat, _ lower: CGFloat, _ upper: CGFloat) -> Bool {
            if start == end { return start >= lower && start <= upper }
            let u = (lower - start) / (end - start), v = (upper - start) / (end - start)
            lo = max(lo, min(u, v))
            hi = min(hi, max(u, v))
            return lo <= hi
        }
        return clip(a.x, b.x, box.minX, box.maxX) && clip(a.y, b.y, box.minY, box.maxY)
    }
}
