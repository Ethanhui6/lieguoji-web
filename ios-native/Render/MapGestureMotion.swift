import Foundation
import LieguojiCore

/// Pan translation is cumulative. Clearing the recognizer every sample also
/// clears UIKit's velocity, including the last sample before lift-off.
struct MapPanMotion {
    private var previous = CGPoint.zero
    private var velocity = CGPoint.zero
    private var lastTime = 0.0
    private static let stopSpeed = 24.0
    private static let decayRate = -1000 * log(0.988)
    // Match the former 60 Hz displacement at each 1/60 s boundary, down to
    // the precise 24 pt/s cutoff. Other frame rates sample that same curve.
    private static let displacement = (1.0 / 60) / -expm1(-decayRate / 60)

    var isMoving: Bool { velocity != .zero }

    mutating func resetTranslation() { previous = .zero }

    mutating func delta(_ translation: CGPoint) -> CGPoint {
        guard translation.x.isFinite, translation.y.isFinite else { return .zero }
        let result = CGPoint(x: translation.x - previous.x, y: translation.y - previous.y)
        previous = translation
        return result
    }

    mutating func stop() { velocity = .zero }

    mutating func release(_ raw: CGPoint, at now: Double, allowAfter: Double) {
        stop()
        let speed = hypot(raw.x, raw.y)
        guard now.isFinite, now >= allowAfter, speed.isFinite, speed > 220 else { return }
        let gain = min(1, 1100 / speed) * 0.65
        velocity = CGPoint(x: raw.x * gain, y: raw.y * gain)
        lastTime = now
    }

    mutating func advance(_ camera: MapCamera, at now: Double,
                          map: (width: Double, height: Double),
                          viewport: (width: Double, height: Double), margin: Double) -> MapCamera? {
        guard isMoving, now.isFinite, now > lastTime else { return nil }
        let dt = now - lastTime
        lastTime = now
        let cutoff = Self.stopSpeed / Double(hypot(velocity.x, velocity.y))
        let decay = exp(-Self.decayRate * dt)
        let seconds = Self.displacement * (1 - max(cutoff, decay))
        let next = camera.panned(dx: Double(velocity.x) * seconds, dy: Double(velocity.y) * seconds)
            .clamped(map: map, viewport: viewport, margin: margin)
        // Keep the tangential component until both axes are pinned.
        if decay <= cutoff || (next.centerX == camera.centerX && next.centerY == camera.centerY) {
            stop()
        } else {
            velocity = CGPoint(x: velocity.x * decay, y: velocity.y * decay)
        }
        return next
    }
}

/// Only zoom gestures pin a world point. Long-distance focus and replay
/// requests retain the existing arc and orientation interpolation.
struct MapCameraFlight {
    let from: MapCamera
    let to: MapCamera
    let start: Double
    let duration: Double
    let zoomAnchor: CGPoint?
    let tabletop: Bool

    func sample(_ t: Double, viewport: (width: Double, height: Double),
                bounds: ClosedRange<Double>) -> MapCamera {
        guard let anchor = zoomAnchor else { return MapCamera.arcInterpolate(from, to, t, bounds: bounds) }
        if t <= 0 { return from }
        if t >= 1 { return to }
        let factor = exp(log(to.scale / from.scale) * t)
        return from.zoomed(by: factor, anchorX: Double(anchor.x), anchorY: Double(anchor.y),
                           viewport: viewport, bounds: bounds, tabletop: tabletop)
    }
}
