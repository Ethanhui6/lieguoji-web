import Foundation
import LieguojiCore

/// Start the shared colour and camera clock with the overview submission.
/// If drawing is suspended, the launch must still make progress on its own.
struct OpeningFrameClock {
    private let requested: Double
    private let serial: Int
    private var firstDraw: Double?
    private static let limit = 0.45

    init(requested: Double, serial: Int, moving: Bool) {
        self.requested = requested
        self.serial = serial
        firstDraw = moving ? nil : requested
    }

    mutating func submitted(at time: Double, serial: Int) {
        guard firstDraw == nil, serial == self.serial, time.isFinite, time >= requested else { return }
        firstDraw = min(time, requested + Self.limit)
    }

    func elapsed(at now: Double) -> Double {
        max(0, now - (firstDraw ?? (requested + Self.limit)))
    }
}

/// A world-space route sampled by the same reveal value as the terrain and borders.
/// Plan once per entrance. A slow drawable cannot leave a second animation running
/// after the player takes control.
struct OpeningCameraFlight {
    let target: MapCamera
    private let overview: MapCamera
    private let approach: MapCamera
    // At 6.8 s this reserves just over a second at rest for the first
    // country names. The reveal clock also controls colour and borders.
    static let settled: Float = 0.85
    static let departure: Float = 0.12

    /// The tour pins stages for screenshots. Invert the live clock to record
    /// the intended time separately from the host's screenshot delay.
    static func elapsed(at stage: Float, duration: Double, eased: Bool) -> Double {
        let t = min(1, max(0, Double(stage)))
        let position = eased ? 2 * t / (1.24 + sqrt(1.24 * 1.24 - 0.96 * t)) : t
        return position * duration
    }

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
        // Compare the chart aspect itself. A chosen capital deliberately
        // lands closer than cover and must not turn a phone into a strip map.
        if cover.scale > fit.scale * 5.5 {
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
        if stage < 0.56 {
            let progress = ease(Self.departure, 0.56)
            var frame = MapCamera.interpolate(overview, approach, progress)
            // A distant capital otherwise crosses the screen fastest at the
            // highest zoom. Cover more distance while the chart is still wide.
            let ratio = approach.scale / overview.scale
            let travel = hypot(overview.centerX - approach.centerX, overview.centerY - approach.centerY)
            if ratio > 1.01, travel * overview.scale > 48, progress > 0, progress < 1 {
                let passage = (1 - pow(ratio, -progress)) / (1 - 1 / ratio)
                frame.centerX = overview.centerX + (approach.centerX - overview.centerX) * passage
                frame.centerY = overview.centerY + (approach.centerY - overview.centerY) * passage
            }
            return frame
        }
        return MapCamera.interpolate(approach, target, ease(0.585, Self.settled))
    }
}
