#if BATTLE_VIEWPORT_PROBE
import Foundation
import LieguojiCore

@main struct BattleViewportProbe {
    static func main() {
        var v = BattleViewport()
        let phone = CGSize(width: 390, height: 844)
        let start = MapCamera(centerX: 800, centerY: 450, scale: 10)
        let other = MapCamera(centerX: 200, centerY: 300, scale: 10)
        for i in 0..<48 { v.include(SIMD2(200, 300 + Float(i))) }
        for _ in 0..<240 { precondition(!v.visible(start, size: phone).effects) }
        precondition(v.visible(other, size: phone).effects)
        v.includeArrow(SIMD2(700, 450), SIMD2(800, 450), SIMD2(900, 450))
        precondition(v.visible(start, size: phone).arrows)
        precondition(!v.visible(other, size: phone).arrows)
        v.include(SIMD2(823, 450))
        precondition(v.visible(start, size: phone).effects)
        v.reset()
        precondition(!v.visible(start, size: phone).effects && !v.visible(start, size: phone).arrows)
        v.include(SIMD2(832, 450))
        precondition(!v.visible(start, size: phone).effects)
        precondition(v.visible(start, size: CGSize(width: 844, height: 390)).effects)
        precondition(v.visible(start.oriented(heading: .pi / 2, pitch: 0.53), size: phone).effects)
        for i in 0..<360 {
            let angle = Double(i) / 180.0 * .pi
            let cam = start.oriented(heading: angle, pitch: 0.64)
            let delta = cam.worldDelta(211, 435)
            v.reset()
            v.include(SIMD2(Float(cam.centerX + delta.x), Float(cam.centerY + delta.y)))
            precondition(v.visible(cam, size: phone).effects)
        }
        print("Battle viewport passed: 240 quiet checks, crossing curve, resize, reset, 360 headings")
    }
}
#endif
