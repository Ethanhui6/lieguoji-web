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

/// Pin a world point for explicit zoom gestures. Other flights coordinate
/// translation with the available field of view on the same clock.
struct MapCameraFlight {
    let from: MapCamera
    let to: MapCamera
    let start: Double
    let duration: Double
    let zoomAnchor: CGPoint?
    let tabletop: Bool

    private let motion: SpringCameraKinematics?
    private var lastSample: Double
    private var elapsed = 0.0

    /// Advance only on a frame the renderer can consume. A late drawable must
    /// not turn 160 ms of missed callbacks into a single long camera jump.
    /// The simulation clock and direct finger positions never use this clock.
    mutating func progress(at now: Double, waiting: Bool) -> Double? {
        guard now.isFinite, now > lastSample else { return nil }
        let gap = now - lastSample
        // A long suspension must not strand the camera halfway to its target.
        if gap > 0.75 { return 1 }
        guard !waiting else { return nil }
        lastSample = now
        elapsed += min(gap, 1.0 / 24.0)
        return min(1, elapsed / max(0.001, duration))
    }

    init(from: MapCamera, to: MapCamera, start: Double, duration: Double, zoomAnchor: CGPoint?,
         tabletop: Bool, viewport: (width: Double, height: Double), bounds: ClosedRange<Double>) {
        self.from = from
        self.to = to
        self.start = start
        self.lastSample = start
        self.zoomAnchor = zoomAnchor
        self.tabletop = tabletop
        let plan = zoomAnchor == nil ? SpringCameraKinematics(
            distance: hypot(to.centerX - from.centerX, to.centerY - from.centerY),
            viewport: CGSize(width: viewport.width, height: viewport.height),
            fromScale: from.scale, toScale: to.scale, bounds: bounds, requested: duration) : nil
        self.motion = plan
        self.duration = plan?.duration ?? duration
    }

    func sample(_ t: Double, viewport: (width: Double, height: Double),
                bounds: ClosedRange<Double>) -> MapCamera {
        if t <= 0 { return from }
        if !t.isFinite || t >= 1 { return to }
        if let motion {
            let pose = motion.sample(t)
            var value = MapCamera.interpolate(from, to, pose.progress)
            value.scale = min(bounds.upperBound, max(bounds.lowerBound, pose.scale))
            if tabletop {
                // Flatten the board as we pull away. Preserve manually tilted
                // endpoints, so interruption never changes the first pose.
                let k = pose.progress
                let offset = (from.pitch - MapCamera.tabletopPitch(at: from.scale)) * (1 - k)
                    + (to.pitch - MapCamera.tabletopPitch(at: to.scale)) * k
                value = value.oriented(heading: value.heading, pitch: MapCamera.tabletopPitch(at: value.scale) + offset)
            }
            return value
        }
        guard let anchor = zoomAnchor else { return to }
        let eased = t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2
        let factor = exp(log(to.scale / from.scale) * eased)
        return from.zoomed(by: factor, anchorX: Double(anchor.x), anchorY: Double(anchor.y),
                           viewport: viewport, bounds: bounds, tabletop: tabletop)
    }
}
