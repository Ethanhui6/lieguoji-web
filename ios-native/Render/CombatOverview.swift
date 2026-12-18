import Foundation
import LieguojiCore

/// Keep the existing close-up pass. Only at overview scale do simultaneous
/// incidents compete for the first few places across the whole viewport.
struct CombatOverview {
    typealias Marker = BattleFeedback.Marker
    typealias Budget = ScaleAdaptiveCombatBudget

    struct Label: Equatable {
        let index: Int
        let title: String
        let rect: CGRect
    }

    private var layout = CombatMarkerLayout()
    private var projected = [Budget.Candidate]()
    private var sources = [Int]()
    private var besieged = [CGRect]()
    private(set) var labels = [Label]()

    mutating func arrange(_ marks: [Marker], camera: MapCamera, viewport: CGSize,
                          enabled: Bool, highLoad: Bool, now: Double, cityClearance: CGFloat = 0,
                          battleCrests: [CGPoint] = [],
                          blocked: (CGRect) -> Bool = { _ in false }) {
        labels.removeAll(keepingCapacity: true)
        projected.removeAll(keepingCapacity: true)
        sources.removeAll(keepingCapacity: true)
        guard enabled, now.isFinite, camera.isValid, camera.scale >= 0.88 else { return }
        layout.begin(viewport: viewport, highLoad: highLoad)
        guard !layout.isFull else { return }
        let distant = camera.scale < 1.75
        let size = (width: Double(viewport.width), height: Double(viewport.height))
        // Protect the city even when a breakthrough has higher priority than its siege.
        // Only the already selected, visible fronts are visited at close range.
        besieged.removeAll(keepingCapacity: true)
        if !distant, cityClearance.isFinite, cityClearance > 18 {
            let radius = min(100, cityClearance)
            let screen = CGRect(origin: .zero, size: viewport)
            for mark in marks where mark.role == .siege && mark.expires > now {
                guard mark.x.isFinite, mark.y.isFinite, camera.scale >= mark.minimumScale else { continue }
                let p = camera.toScreen(x: mark.x, y: mark.y, viewport: size)
                let area = CGRect(x: CGFloat(p.x) - radius, y: CGFloat(p.y) - radius,
                                  width: 2 * radius, height: 2 * radius)
                if screen.intersects(area) { besieged.append(area) }
            }
        }
        let protectCrests = !distant && cityClearance.isFinite && cityClearance > 18
        let badgeScale = CGFloat(max(0.8, min(1.2, camera.scale / 2)))
        let sites = besieged
        func occupied(_ rect: CGRect) -> Bool {
            if protectCrests && battleCrests.contains(where: { center in
                CGRect(x: center.x - 30 * badgeScale, y: center.y - 43 * badgeScale,
                       width: 60 * badgeScale, height: 73 * badgeScale).intersects(rect)
            }) { return true }
            return sites.contains { $0.intersects(rect) } || blocked(rect.insetBy(dx: -2, dy: -1))
        }
        for (i, mark) in marks.enumerated() where mark.expires > now {
            if !distant && layout.isFull { break }
            // Far away an unconfirmed heading adds no directional information.
            // Keep routed retreats and named outcomes, and the near-view summary.
            if distant && mark.role == .retreat && mark.heading == nil { continue }
            // MapCamera falls back to the centre on invalid input. Such a
            // fallback would announce an incident at the wrong location.
            guard mark.x.isFinite, mark.y.isFinite, camera.scale >= mark.minimumScale else { continue }
            let p = camera.toScreen(x: mark.x, y: mark.y, viewport: size)
            guard p.x.isFinite, p.y.isFinite, p.x >= 0, p.x <= size.width,
                  p.y >= 0, p.y <= size.height else { continue }
            let point = CGPoint(x: p.x, y: p.y)
            if !distant, mark.role == .retreat {
                // Several units leaving one front should read as one local event.
                guard !labels.contains(where: { label in
                    marks[label.index].role == .retreat &&
                    abs(label.rect.midX - point.x) < 108 && abs(label.rect.midY - point.y) < 98
                }) else { continue }
            }
            if !distant {
                let title = mark.caption(camera: camera)
                let lift = sites.contains { $0.contains(point) } ? cityClearance : 0
                if let rect = layout.place(anchor: point, title: title, clearance: lift, blocked: occupied) {
                    labels.append(Label(index: i, title: title, rect: rect))
                } else if mark.role == .siege, title != "围城",
                          let rect = layout.place(anchor: point, title: "围城", clearance: lift, blocked: occupied) {
                    // Preserve the actual incident when city badges leave
                    // room for two characters but not the full percentage.
                    labels.append(Label(index: i, title: "围城", rect: rect))
                } else if mark.role == .contact, title != mark.title,
                          let rect = layout.place(anchor: point, title: mark.title, clearance: lift, blocked: occupied) {
                    // At a crowded screen edge keep the short contact cue.
                    labels.append(Label(index: i, title: mark.title, rect: rect))
                }
                continue
            }
            let kind: Budget.Kind
            switch mark.role {
            case .siege: kind = .siege
            case .retreat: kind = .retreat
            case .contact: kind = .contact
            case .outcome: kind = mark.breakthrough ? .breakthrough : .outcome
            }
            projected.append(.init(index: projected.count, kind: kind, point: point))
            sources.append(i)
        }
        guard !projected.isEmpty else { return }
        let order = Budget.order(projected, viewport: viewport, scale: camera.scale, highLoad: highLoad)
        // The selection order is by importance. It doesn't change map anchors.
        for slot in order {
            let i = sources[slot]
            if layout.isFull { break }
            let mark = marks[i]
            let title: String
            switch mark.role {
            case .siege: title = "围城"
            case .retreat: title = "退却"
            case .outcome: title = mark.breakthrough ? "突破" : mark.title
            case .contact: title = mark.title
            }
            if let rect = layout.place(anchor: projected[slot].point, title: title, blocked: blocked) {
                labels.append(Label(index: i, title: title, rect: rect))
            }
        }
    }
}
