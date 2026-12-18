import Foundation

@main
struct TabletopProbe {
    static func main() {
        var worst = 0.0, count = 0, corners = 0
        let map = (width: 1600.0, height: 900.0)
        for vp in [(390.0,844.0), (844,390), (430,932), (1024,768)] {
            let bounds = MapCamera.scaleBounds(map: map, viewport: vp)
            for i in 0..<360 {
                let angle = Double(i) * .pi / 180
                for scale in [6.0, 8, 12, 18, 23, 33] {
                    let cam = MapCamera(centerX: 740, centerY: 435, scale: scale)
                        .oriented(heading: angle, pitch: MapCamera.tabletopPitch(at: scale))
                    let gpuBasis = SIMD4<Float>(cam.basis)
                    let e = cam.halfExtents(width: vp.0, height: vp.1)
                    for pt in [(0.0,0.0), (vp.0,0.0), (0.0,vp.1),vp,(vp.0*0.23,vp.1*0.72)] {
                        let w = cam.toWorld(x: pt.0, y: pt.1, viewport: vp)
                        precondition(abs(w.x - cam.centerX) <= e.x + 1e-6 && abs(w.y - cam.centerY) <= e.y + 1e-6)
                        let x = Float(w.x) - Float(cam.centerX), y = Float(w.y) - Float(cam.centerY)
                        let sx = (gpuBasis.x*x - gpuBasis.y*y) * Float(scale)
                        let sy = (gpuBasis.y*x + gpuBasis.x*y) * Float(scale)*gpuBasis.z
                        worst = max(worst, hypot(Double(sx)+vp.0/2-pt.0, Double(sy)+vp.1/2-pt.1))
                        let z = cam.zoomed(by: 1.14, anchorX: pt.0, anchorY: pt.1, viewport: vp, bounds: bounds, tabletop: true, turn: 0.1)
                        let t = z.panned(dx: -4.75, dy: 6.4).toScreen(x: w.x,y:w.y,viewport: vp)
                        precondition(hypot(t.x-pt.0+4.75,t.y-pt.1-6.4) < 1e-6)
                        count += 1
                    }
                    let panel = MapCamera.focused(worldX: 140, worldY: 250, scale: scale, viewport: vp,
                        bottomFraction: 0.42, heading: angle, pitch: cam.pitch)
                    let pin = panel.toScreen(x: 140, y: 250, viewport: vp)
                    precondition(abs(pin.x - vp.0/2) < 1e-6 && abs(pin.y - (96+max(136,vp.1*0.58))/2) < 1e-6)
                    let out = cam.zoomed(by: 0.01, anchorX: 0,anchorY: 0,viewport: vp,bounds: bounds,tabletop: true)
                    precondition(out.pitch == 0 && out.heading == 0)
                    let clamped = MapCamera(centerX: 1,centerY: 1,scale: scale).oriented(heading: angle,pitch: cam.pitch).clamped(map:map, viewport:vp)
                    precondition(clamped.centerX >= e.x - 1e-6 && clamped.centerY >= e.y - 1e-6)
                    let room = min(176, min(vp.0, vp.1) * 0.40)
                    for x in [0.0, map.width] {
                        for y in [0.0, map.height] {
                            let ask = MapCamera(centerX: x, centerY: y, scale: scale)
                                .oriented(heading: angle, pitch: cam.pitch)
                            let landed = ask.clamped(map: map, viewport: vp, margin: room / scale)
                            let p = landed.toScreen(x: x, y: y, viewport: vp)
                            precondition(min(p.x, vp.0 - p.x) >= room - 1e-6)
                            precondition(min(p.y, vp.1 - p.y) >= room * cam.basis.z - 1e-6)
                            precondition(landed.clamped(map: map, viewport: vp, margin: room / scale) == landed)
                            let picked = landed.toWorld(x: p.x, y: p.y, viewport: vp)
                            precondition(hypot(picked.x - x, picked.y - y) < 1e-6)
                            corners += 1
                        }
                    }
                }
            }
        }
        // A small tilt near the western edge exposes both left corners despite a full scissor.
        let phone = (390.0, 844.0)
        let edge = MapCamera(centerX: 0, centerY: 450, scale: 12)
            .oriented(heading: 0.05, pitch: MapCamera.tabletopPitch(at: 12))
            .clamped(map: map, viewport: phone, margin: 26)
        let box = edge.screenBounds(map: map, viewport: phone)
        precondition(box.minX < 0 && box.minY < 0 && box.maxX > phone.0 && box.maxY > phone.1)
        precondition(edge.toWorld(x: 0, y: 0, viewport: phone).x < 0 && edge.exposesDesk(map: map, viewport: phone))
        precondition(!edge.clamped(map: map, viewport: phone).exposesDesk(map: map, viewport: phone))
        precondition(worst < 0.01)
        print("PASS \(corners) rotated corner landings, margin, repeated clamp and inverse pick")
        print("PASS \(count) projection, inverse, pan and zoom samples, 360 headings, 4 viewports, worst projected error \(worst) pt")
    }
}
