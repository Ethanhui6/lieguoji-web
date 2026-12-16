import Foundation
#if canImport(LieguojiCore)
import LieguojiCore
#endif

/// The draw pass and display link share one visibility query. The camera is
/// orthographic, so undoing its tilt makes the visible area a rotated rectangle
/// in world space. All geometry here is independent of the animation clock.
struct SkyViewport {
    private struct Flight {
        let midpoint: SIMD2<Double>
        let direction: SIMD2<Double>
        let halfLength: Double
        let halfWidth: Double
        let expires: Float
    }

    // A ring with no sweep is visible but must not keep the display link alive.
    private var resting = [SIMD3<Float>]()
    private var moving: [SIMD3<Float>]
    private var flights = [Flight]()
    private var lastCamera: MapCamera?
    private var lastSize = CGSize.zero
    private var hasStatic = false
    private var visibleUntil = -Float.infinity

    init(storms: [SIMD3<Float>] = [], ground: [SIMD3<Float>] = []) {
        moving = storms
        resting = ground
    }

    mutating func reset() {
        resting.removeAll(keepingCapacity: true)
        moving.removeAll(keepingCapacity: true)
        flights.removeAll(keepingCapacity: true)
        lastCamera = nil
    }

    mutating func includeRing(center: SIMD2<Float>, radius: Float, animated: Bool) {
        let circle = SIMD3(center.x, center.y, max(12, radius))
        if animated { moving.append(circle) } else { resting.append(circle) }
        lastCamera = nil
    }

    mutating func includeFlight(from start: SIMD2<Float>, to end: SIMD2<Float>, expires: Float?) {
        let d = end - start
        let length = (d.x * d.x + d.y * d.y).squareRoot()
        guard length.isFinite, length >= 1 else { return }
        // Match gpuAirVertex. Both the outbound and the lower return arc
        // fit in the same oriented band. Keep both sides at the direction
        // threshold where Metal and the CPU can round in opposite directions.
        let tangent = d / length
        let normal = SIMD2(-tangent.y, tangent.x)
        let up = abs(normal.y) >= 0.18 ? (normal.y < 0 ? normal : -normal)
                                      : (normal.x >= 0 ? normal : -normal)
        let arch = min(74, max(1.8, length * 0.22))
        let uncertain = abs(abs(normal.y) - 0.18) < 0.0001
        let center = (start + end) * 0.5 + up * (uncertain ? 0 : arch * 0.5)
        flights.append(Flight(midpoint: SIMD2<Double>(center), direction: SIMD2<Double>(tangent),
                              halfLength: Double(length) * 0.5,
                              halfWidth: Double(arch) * (uncertain ? 1 : 0.5),
                              expires: expires ?? .infinity))
        lastCamera = nil
    }

    mutating func visibility(camera: MapCamera, size: CGSize, time: Float = 0) -> (draw: Bool, animate: Bool) {
        if lastCamera != camera || lastSize != size {
            guard camera.isValid, size.width > 0, size.height > 0 else {
                let live = !moving.isEmpty || flights.contains { $0.expires > time }
                return (!resting.isEmpty || live, live)
            }
            lastCamera = camera
            lastSize = size
            let lens = Lens(camera: camera, size: size)
            hasStatic = resting.contains(where: lens.intersects)
            visibleUntil = moving.contains(where: lens.intersects) ? .infinity : -.infinity
            for path in flights {
                if visibleUntil == .infinity { break }
                if path.expires > visibleUntil && lens.intersects(path) { visibleUntil = path.expires }
            }
        }
        // A fading flight can expire while the camera holds still. The
        // maximum expiry among visible paths avoids a fresh scan every tick.
        let live = visibleUntil > time
        return (hasStatic || live, live)
    }

    private struct Lens {
        let center: SIMD2<Double>
        let c: Double, s: Double
        let w: Double, h: Double
        let pixel: Double

        init(camera: MapCamera, size: CGSize) {
            center = SIMD2(camera.centerX, camera.centerY)
            c = camera.basis.x
            s = camera.basis.y
            pixel = 1 / (camera.scale * camera.basis.z)
            w = Double(size.width) / (2 * camera.scale)
            h = Double(size.height) * pixel * 0.5
        }

        func intersects(_ disk: SIMD3<Float>) -> Bool {
            let x = Double(disk.x) - center.x, y = Double(disk.y) - center.y
            let dx = max(0, abs(c * x - s * y) - w)
            let dy = max(0, abs(s * x + c * y) - h)
            let radius = Double(disk.z) + pixel
            return dx * dx + dy * dy <= radius * radius
        }

        func intersects(_ path: Flight) -> Bool {
            let d = path.midpoint - center
            let x = c * d.x - s * d.y, y = s * d.x + c * d.y
            let u = c * path.direction.x - s * path.direction.y
            let v = s * path.direction.x + c * path.direction.y
            // The vertex shader pads each local axis by 35 pt. A 52 pt
            // margin includes the rotated corners and fixed-size end effects.
            let margin = 52 * pixel
            let a = abs(u), b = abs(v)
            return abs(x) <= w + margin + a * path.halfLength + b * path.halfWidth
                && abs(y) <= h + margin + b * path.halfLength + a * path.halfWidth
                && abs(u * x + v * y) <= path.halfLength + margin + a * w + b * h
                && abs(u * y - v * x) <= path.halfWidth + margin + b * w + a * h
        }
    }
}
