import Foundation
import LieguojiCore

/// The Metal battle quads have a fixed radius in screen points. Keep world
/// anchors so a pan can reveal a battle without waiting for another game day.
struct BattleViewport {
    private var effects = [SIMD2<Float>]()
    private var arrows = [(SIMD2<Float>, SIMD2<Float>, SIMD2<Float>)]()
    private var lastCamera: MapCamera?
    private var lastSize = CGSize.zero
    private var result = (effects: false, arrows: false)

    mutating func reset() {
        resetEffects()
        arrows.removeAll(keepingCapacity: true)
    }

    mutating func resetArrows() {
        arrows.removeAll(keepingCapacity: true)
        lastCamera = nil
    }

    mutating func resetEffects() {
        effects.removeAll(keepingCapacity: true)
        lastCamera = nil
    }

    mutating func include(_ point: SIMD2<Float>) {
        effects.append(point)
        lastCamera = nil
    }

    mutating func includeArrow(_ start: SIMD2<Float>, _ control: SIMD2<Float>, _ end: SIMD2<Float>) {
        arrows.append((start, control, end))
        lastCamera = nil
    }

    mutating func visible(_ camera: MapCamera, size: CGSize) -> (effects: Bool, arrows: Bool) {
        if lastCamera == camera, lastSize == size { return result }
        guard camera.isValid, size.width > 0, size.height > 0 else { return (!effects.isEmpty, !arrows.isEmpty) }
        lastCamera = camera
        lastSize = size
        let w = Double(size.width) * 0.5, h = Double(size.height) * 0.5
        func point(_ p: SIMD2<Float>) -> (x: Double, y: Double) {
            camera.screenDelta(Double(p.x) - camera.centerX, Double(p.y) - camera.centerY)
        }
        // Largest shader quad is 30 pt at up to 1.45 icon zoom. Leave an extra
        // margin for Float rounding at the largest map scale.
        result.effects = effects.contains {
            let v = point($0)
            return abs(v.x) <= w + 48 && abs(v.y) <= h + 48
        }
        // All points of a quadratic curve are inside its control hull.
        // Endpoints alone would lose arrows passing across the viewport.
        result.arrows = arrows.contains { curve in
            let a = point(curve.0), c = point(curve.1), b = point(curve.2)
            return min(a.x, c.x, b.x) <= w + 24 && max(a.x, c.x, b.x) >= -w - 24 &&
                   min(a.y, c.y, b.y) <= h + 24 && max(a.y, c.y, b.y) >= -h - 24
        }
        return result
    }
}
