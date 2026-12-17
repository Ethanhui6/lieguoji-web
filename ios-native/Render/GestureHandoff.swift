import Foundation

/// A pan, pinch and turn can deliver their terminal callbacks in any order.
/// The coordinator calls finish only when the last active recognizer lets go.
struct GestureHandoff {
    enum Release: Equatable {
        case settle
        case glide(CGPoint)
        case north(duration: Double)
    }

    private static let turnThreshold = 0.055
    private var fingers = 0
    private var mixed = false
    private var cancelled = false
    private var acceptedTurn = false
    private var mayAlign = false
    private var lastDrag = CGPoint.zero
    private var directTravel = CGPoint.zero
    private var previousTime: Double?
    private var trail = Trail()

    // UIKit's release velocity can still contain the two-finger centroid.
    // Keep only the current, uninterrupted direction after a finger switch.
    private struct Trail {
        var travel = CGPoint.zero
        var velocity = CGPoint.zero
        var start = 0.0
        var last = 0.0
        var samples = 0

        mutating func append(_ delta: CGPoint, since previous: Double?, at now: Double) {
            guard delta != .zero else { return }
            guard let previous, now.isFinite, now > previous, now - previous <= 0.09 else {
                self = Trail()
                return
            }
            if samples > 0 && (now - last > 0.09 || delta.x * velocity.x + delta.y * velocity.y <= 0) {
                self = Trail()
            }
            if samples == 0 { start = previous }
            let dt = now - previous
            let weight = samples == 0 ? 1 : -expm1(-dt / 0.035)
            velocity.x += (delta.x / dt - velocity.x) * weight
            velocity.y += (delta.y / dt - velocity.y) * weight
            travel.x += delta.x
            travel.y += delta.y
            samples += 1
            last = now
        }

        func release(at now: Double) -> CGPoint? {
            guard samples >= 2, last - start >= 0.016, now >= last, now - last <= 0.055,
                  hypot(travel.x, travel.y) >= 12, velocity.x.isFinite, velocity.y.isFinite else { return nil }
            return velocity
        }
    }

    /// During a pinch the pinch recognizer owns all translation. A rotation alone
    /// may still run alongside a two-finger pan.
    mutating func beginPinch() {
        mixed = true
        fingers = 0
        previousTime = nil
        trail = Trail()
    }

    /// Read the current cumulative translation once at lift-off. No recognizer
    /// reset is needed, and the first new movement belongs to the remaining finger.
    mutating func resumePan(_ translation: CGPoint, at now: Double, motion: inout MapPanMotion) {
        beginPinch()
        guard translation.x.isFinite, translation.y.isFinite, now.isFinite else { return }
        fingers = 1
        _ = motion.delta(translation)
        previousTime = now
    }

    mutating func pan(_ translation: CGPoint, touches: Int, began: Bool, at now: Double,
                      motion: inout MapPanMotion) -> CGPoint {
        guard translation.x.isFinite, translation.y.isFinite, now.isFinite else {
            beginPinch()
            return .zero
        }
        // An ended pan normally reports zero touches. Its final translation
        // belongs to the last known finger count.
        let count = touches > 0 ? touches : fingers
        guard count > 0 else { return .zero }
        let newPan = began && !mixed
        if newPan { motion.resetTranslation() }
        let delta = motion.delta(translation)
        let changed = fingers != count && !newPan
        defer { fingers = count; previousTime = now }
        if count > 1 || changed {
            mixed = true
            trail = Trail()
            return changed ? .zero : delta
        }
        if mixed {
            trail.append(delta, since: previousTime, at: now)
            if hypot(trail.travel.x, trail.travel.y) >= 4 { mayAlign = false }
        } else {
            directTravel = translation
            if hypot(delta.x, delta.y) >= 0.5 { lastDrag = delta }
        }
        return delta
    }

    /// The caller clears the recognizer's angle only after accepting a turn.
    mutating func turn(_ radians: Double, began: Bool) -> Double? {
        if began { acceptedTurn = false }
        guard radians.isFinite, radians != 0 else { return nil }
        if acceptedTurn { return radians }
        guard abs(radians) > Self.turnThreshold else { return nil }
        acceptedTurn = true
        mixed = true
        mayAlign = true
        return radians - (radians < 0 ? -Self.turnThreshold : Self.turnThreshold)
    }

    mutating func cancel() { cancelled = true }

    mutating func finish(nativeVelocity: CGPoint = .zero, at now: Double, heading: Double,
                         tabletop: Bool, reduceMotion: Bool) -> Release {
        defer { self = GestureHandoff() }
        guard !cancelled, !reduceMotion, now.isFinite, heading.isFinite else { return .settle }
        if mayAlign, tabletop, abs(heading) > 0, abs(heading) <= Self.turnThreshold {
            return .north(duration: 0.16 + 0.06 * abs(heading) / Self.turnThreshold)
        }
        if !mixed && lastDrag.x * nativeVelocity.x + lastDrag.y * nativeVelocity.y <= 0 { return .settle }
        let velocity: CGPoint? = mixed ? (fingers == 1 ? trail.release(at: now) : nil) : nativeVelocity
        guard let velocity else { return .settle }
        let travel = mixed ? trail.travel : directTravel
        let distance = hypot(travel.x, travel.y), speed = hypot(velocity.x, velocity.y)
        guard distance.isFinite, distance >= 10, speed.isFinite, speed > 220 else { return .settle }
        // A fast but short correction must not coast across the screen.
        let gain = min(1, distance * 24 / speed)
        return .glide(CGPoint(x: velocity.x * gain, y: velocity.y * gain))
    }
}
