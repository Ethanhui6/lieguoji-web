import Foundation
import LieguojiCore

/// A world-space route sampled by the same reveal value as the terrain and borders.
/// Plan once per entrance. A slow drawable cannot leave a second animation running
/// after the player takes control.
struct OpeningCameraFlight {
    let target: MapCamera
    private let overview: MapCamera
    private let approach: MapCamera
    static let settled: Float = 0.935

    init(target: MapCamera, map: (width: Double, height: Double),
         viewport: (width: Double, height: Double), capitals: [SIMD2<Double>]) {
        self.target = target
        let fit = MapCamera.fit(map: map, viewport: viewport)
        let bounds = MapCamera.scaleBounds(map: map, viewport: viewport)
        let cover = MapCamera.cover(map: map, viewport: viewport)
        // A saved inspection can already be at street level or rotated. Stay on
        // its subject rather than sweeping across the world from an atlas view.
        if target.heading != 0 || target.pitch != 0 || target.scale > cover.scale * 2 {
            var wide = target, near = target
            wide.scale = max(bounds.lowerBound, target.scale * 0.88)
            near.scale = min(bounds.upperBound, target.scale * 1.10)
            overview = wide
            approach = near
            return
        }
        let nearScale = min(bounds.upperBound, max(fit.scale * 1.5, target.scale * 1.25))
        // Extremely narrow custom maps can span nearly the entire 180× zoom
        // range. Bound the travel without increasing the launch duration.
        var wide = fit
        if nearScale > fit.scale * 5.5 {
            wide = target
            wide.scale = nearScale / 5.5
        }
        overview = wide
        let short = min(viewport.width, viewport.height)
        // Pick a real capital near the middle of the final composition. Keep a
        // visible lateral drift even on empty or single-capital custom maps.
        let aim = SIMD2(target.centerX, target.centerY)
        var point = aim + SIMD2(-0.125, -0.072) * (short / nearScale)
        var best = Double.infinity
        for city in capitals {
            guard city.x >= 0, city.x <= map.width, city.y >= 0, city.y <= map.height else { continue }
            let delta = (city - aim) * (nearScale / short)
            let radius = hypot(delta.x, delta.y)
            guard radius >= 0.075, radius <= 0.30 else { continue }
            let score = abs(radius - 0.18) + 0.2 * abs(delta.y)
            if score < best {
                point = city
                best = score
            }
        }
        approach = MapCamera(centerX: point.x, centerY: point.y, scale: nearScale)
            .clamped(map: map, viewport: viewport)
    }

    /// Let the cover fade, move in as the terrain rises, then pull back while
    /// borders spread. Leave the last part still so the names can be read.
    func sample(_ stage: Float) -> MapCamera {
        guard stage.isFinite, stage < Self.settled else { return target }
        func ease(_ a: Float, _ b: Float) -> Double {
            let t = min(1, max(0, Double(stage - a) / Double(b - a)))
            return t * t * (3 - 2 * t)
        }
        if stage < 0.575 {
            return MapCamera.interpolate(overview, approach, ease(0.095, 0.575))
        }
        return MapCamera.interpolate(approach, target, ease(0.59, Self.settled))
    }
}
