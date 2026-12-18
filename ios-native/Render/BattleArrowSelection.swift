import Foundation
import LieguojiCore

/// Limit arrows by what can be read at this camera, never by the order in
/// which battles outside the viewport happen to reach the renderer.
struct BattleArrowSelection {
    private var anchor: MapCamera?
    private var size = CGSize.zero
    private var military = false
    private var chosen: [MapEffects.Arrow] = []

    mutating func update(_ arrows: [MapEffects.Arrow], camera: MapCamera, viewport: CGSize,
                         military detail: Bool, changed: Bool, settled: Bool) -> [MapEffects.Arrow]? {
        if !changed, size == viewport, military == detail, let old = anchor {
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
        let selected = Self.visible(arrows,camera:camera,viewport:viewport,military:detail)
        if !changed && selected == chosen { return nil }
        chosen = selected
        return selected
    }

    static func visible(_ arrows: [MapEffects.Arrow], camera: MapCamera, viewport: CGSize,
                        military: Bool) -> [MapEffects.Arrow] {
        guard !arrows.isEmpty, camera.isValid, viewport.width > 0, viewport.height > 0 else { return [] }
        let w = Double(viewport.width)*0.5, h = Double(viewport.height)*0.5
        let limit = military ? 14 : (viewport.width < 460 ? 5 : 9)
        let separation: Double = military ? 20 : 46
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
            tips.append(tip)
            result.append(a)
            if result.count == limit { break }
        }
        return result
    }
}
