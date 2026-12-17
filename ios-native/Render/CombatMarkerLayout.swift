import Foundation

/// Entire path swept by a 22 pt caption, including the 1.06× arrival.
enum BattleFloatLayout {
    static func path(width: CGFloat, stagger: CGFloat) -> CGRect? {
        guard width.isFinite, width > 0, width <= 136, stagger.isFinite else { return nil }
        let half = ceil(width * 0.53) + 2
        return CGRect(x: -half, y: -58 - stagger, width: 2 * half, height: 54)
    }

    static func visible(_ path: CGRect, viewport: CGSize, scale: Double) -> Bool {
        scale >= 1.75 && scale < 6 && viewport.width >= 64 && viewport.height >= 64 &&
        CGRect(origin: .zero, size: viewport).insetBy(dx: 6, dy: 6).contains(path)
    }
}

struct CombatMarkerLayout {
    private struct Placed {
        let rect: CGRect
        let anchor: CGPoint
        let title: String
    }

    private static let margin: CGFloat = 6, labelHeight: CGFloat = 20, gap: CGFloat = 2
    private static let sameAnchorRadiusSq: CGFloat = 36
    private static let offsets: [(CGFloat, CGFloat)] = [
        (0, -44), (0, 22), (0, -68), (0, 46),
        (-24, -44), (24, -44), (-24, 22), (24, 22),
        (-48, -44), (48, -44), (-48, 22), (48, 22),
        (-24, -68), (24, -68), (-24, 46), (24, 46),
        (-48, -68), (48, -68), (-48, 46), (48, 46)
    ]

    private var viewport = CGSize(width: 0, height: 0)
    private var maxCount = 0
    private var placed: [Placed] = []

    init() { placed.reserveCapacity(14) }
    var isFull: Bool { placed.count >= maxCount }

    mutating func begin(viewport: CGSize, highLoad: Bool) {
        placed.removeAll(keepingCapacity: true)
        let valid = viewport.width.isFinite && viewport.height.isFinite
            && viewport.width > Self.margin * 2
            && viewport.height >= Self.labelHeight + Self.margin * 2
        self.viewport = valid ? viewport : CGSize(width: 0, height: 0)
        self.maxCount = valid ? (highLoad ? 8 : 14) : 0
    }

    mutating func place(anchor: CGPoint, title: String, clearance: CGFloat = 0, blocked: (CGRect) -> Bool = { _ in false }) -> CGRect? {
        guard !isFull, anchor.x.isFinite, anchor.y.isFinite,
              anchor.x >= 0, anchor.x <= viewport.width,
              anchor.y >= 0, anchor.y <= viewport.height else { return nil }

        let usableWidth = viewport.width - Self.margin * 2
        var count = 0
        var hasVisible = false
        for ch in title {
            count += 1
            if !ch.isWhitespace { hasVisible = true }
            if CGFloat(count) * 13 + 12 > usableWidth { return nil }
        }
        guard hasVisible else { return nil }

        for item in placed where item.title == title {
            let dx = item.anchor.x - anchor.x, dy = item.anchor.y - anchor.y
            if dx * dx + dy * dy <= Self.sameAnchorRadiusSq { return nil }
        }

        let width = CGFloat(count) * 13 + 12, halfW = width * 0.5
        let maxOriginX = viewport.width - Self.margin - width
        let maxOriginY = viewport.height - Self.margin - Self.labelHeight
        let maxCenterDX = max(48.5, min(halfW + Self.margin + 0.5, 84))

        let lift = clearance.isFinite ? max(0, min(100, clearance) - 18) : 0
        for (dx, dy) in Self.offsets {
            let y = anchor.y + dy + (dy < 0 ? -lift : lift)
            if y < Self.margin || y > maxOriginY { continue }
            let x = min(max(anchor.x + dx - halfW, Self.margin), maxOriginX)
            if abs(x + halfW - anchor.x) > maxCenterDX { continue }
            let rect = CGRect(origin: CGPoint(x: x, y: y), size: CGSize(width: width, height: Self.labelHeight))
            if !overlapsPlaced(rect) && !blocked(rect) {
                placed.append(Placed(rect: rect, anchor: anchor, title: title))
                return rect
            }
        }
        return nil
    }

    static func siegeTitle(remaining: Double) -> String {
        guard remaining.isFinite, remaining >= 0, remaining <= 1 else { return "围城" }
        if remaining == 0 { return "城防余 0%" }
        if remaining < 0.01 { return "城防余<1%" }
        if remaining == 1 { return "城防余 100%" }
        return "城防余 \(min(99, max(1, Int((remaining * 100).rounded()))))%"
    }

    private func overlapsPlaced(_ rect: CGRect) -> Bool {
        let x1 = rect.origin.x, x2 = x1 + rect.size.width
        let y1 = rect.origin.y, y2 = y1 + rect.size.height
        for item in placed {
            let r = item.rect
            if x1 < r.origin.x + r.size.width + Self.gap && r.origin.x < x2 + Self.gap
                && y1 < r.origin.y + r.size.height + Self.gap && r.origin.y < y2 + Self.gap {
                return true
            }
        }
        return false
    }
}
