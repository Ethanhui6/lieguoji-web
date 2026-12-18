import Foundation
import LieguojiCore

/// Limit arrows by what can be read at this camera, never by the order in
/// which battles outside the viewport happen to reach the renderer.
struct BattleArrowSelection {
    private var anchor: MapCamera?
    private var size = CGSize.zero
    private var military = false
    private var route = [SIMD2<Float>]()
    private var chosen: [MapEffects.Arrow] = []

    mutating func update(_ arrows: [MapEffects.Arrow], camera: MapCamera, viewport: CGSize,
                         military detail: Bool, changed: Bool, settled: Bool,
                         protecting order: [SIMD2<Float>] = []) -> [MapEffects.Arrow]? {
        if !changed, size == viewport, military == detail, route == order, let old = anchor {
            if old == camera || (chosen.isEmpty && arrows.isEmpty) { return nil }
            if !settled, old.isValid, camera.isValid {
                let delta = camera.screenDelta(old.centerX-camera.centerX, old.centerY-camera.centerY)
                if abs(delta.x) < 18, abs(delta.y) < 18, abs(camera.scale/old.scale-1) < 0.065,
                   abs(camera.heading-old.heading) < 0.032, abs(camera.pitch-old.pitch) < 0.035 { return nil }
            }
        }
        anchor = camera
        size = viewport
        military = detail
        route = order
        let selected = Self.visible(arrows,camera:camera,viewport:viewport,military:detail,protecting:order)
        if !changed && selected == chosen { return nil }
        chosen = selected
        return selected
    }

    static func visible(_ arrows: [MapEffects.Arrow], camera: MapCamera, viewport: CGSize,
                        military: Bool, protecting order: [SIMD2<Float>] = []) -> [MapEffects.Arrow] {
        guard !arrows.isEmpty, camera.isValid, viewport.width > 0, viewport.height > 0 else { return [] }
        let w = Double(viewport.width)*0.5, h = Double(viewport.height)*0.5
        let limit = military ? 14 : (viewport.width < 460 ? 5 : 9)
        let separation: Double = military ? 20 : 46
        // Front arrows never stand for individual orders. For a long route
        // protect its first and last legs without drawing a shortcut across
        // the omitted turns or scanning every waypoint on each camera move.
        var focus: [(SIMD2<Double>,SIMD2<Double>)] = []
        if order.count >= 2 {
            focus.reserveCapacity(32)
            func project(_ p: SIMD2<Float>) -> SIMD2<Double> {
                let xy = camera.screenDelta(Double(p.x) - camera.centerX, Double(p.y) - camera.centerY)
                return SIMD2(xy.x,xy.y)
            }
            for slot in 0..<min(order.count-1,32) {
                let i = slot < 16 || order.count <= 33 ? slot : order.count - 33 + slot
                let a = project(order[i]), b = project(order[i+1])
                guard a.x.isFinite, a.y.isFinite, b.x.isFinite, b.y.isFinite else { continue }
                focus.append((a,b-a))
            }
        }
        let clearance: Double = military ? 10 : 20
        func masksRoute(_ point: SIMD2<Double>) -> Bool {
            for (a,v) in focus {
                let w = point-a
                let t = max(0, min(1, (w.x*v.x + w.y*v.y) / max(0.0001, v.x*v.x + v.y*v.y)))
                let diff = w - v * t
                if diff.x*diff.x + diff.y*diff.y < clearance*clearance { return true }
            }
            return false
        }
        var tips: [SIMD2<Double>] = []
        var result: [MapEffects.Arrow] = []
        tips.reserveCapacity(limit)
        result.reserveCapacity(limit)
        for a in arrows {
            guard a.sx.isFinite, a.sy.isFinite, a.cx.isFinite, a.cy.isFinite, a.ex.isFinite, a.ey.isFinite else { continue }
            let start = camera.screenDelta(a.sx-camera.centerX,a.sy-camera.centerY)
            let control = camera.screenDelta(a.cx-camera.centerX,a.cy-camera.centerY)
            let end = camera.screenDelta(a.ex-camera.centerX,a.ey-camera.centerY)
            let dx = end.x-start.x, dy = end.y-start.y
            let minimum: Double = military ? 32 : 68
            guard dx*dx+dy*dy >= minimum*minimum else { continue }
            // Match the t=0.78 end of the actual quadratic shaft. Permit
            // crossing routes in the dedicated military view.
            let tip = SIMD2(0.0484*start.x + 0.3432*control.x + 0.6084*end.x,
                            0.0484*start.y + 0.3432*control.y + 0.6084*end.y)
            if abs(tip.x) > w+12 || abs(tip.y) > h+12 {
                guard military, min(start.x,control.x,end.x) <= w+10,
                      max(start.x,control.x,end.x) >= -w-10, min(start.y,control.y,end.y) <= h+10,
                      max(start.y,control.y,end.y) >= -h-10 else { continue }
            }
            if tips.contains(where: { p in
                let d = p-tip
                return d.x*d.x + d.y*d.y < separation*separation
            }) { continue }
            if !focus.isEmpty {
                if masksRoute(tip) { continue }
                if !military {
                    let mid = SIMD2(0.25*start.x + 0.5*control.x + 0.25*end.x,
                                    0.25*start.y + 0.5*control.y + 0.25*end.y)
                    if masksRoute(mid) { continue }
                }
            }
            tips.append(tip)
            result.append(a)
            if result.count == limit { break }
        }
        return result
    }
}
