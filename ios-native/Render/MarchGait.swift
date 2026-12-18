import Foundation

/// One clock for a moving flag, its last few steps, the street and its gait.
/// Count ordinary low-refresh frames in full. A missed frame or a suspended
/// surface cannot spend the entire time off screen on one giant stride.
enum MarchFrame {
    static let step = 1.0 / 30

    /// Metal lays out both the army and its count during encoding. A timestamp
    /// taken before acquiring the drawable would transfer queue jitter directly
    /// into the stride. Only UIKit needs the earlier, already placed badge pose.
    static func timestamp(now: Double, previous: Double, layerPose: Double?) -> Double {
        let floor = previous.isFinite ? previous : 0
        guard now.isFinite, now >= floor else { return floor }
        guard let pose = layerPose, pose.isFinite, pose >= floor, pose <= now,
              now - pose < 0.05 else { return now }
        return pose
    }

    // Missing from the sparse offset table means centred on the actual
    // formation. Start a newly split stack there instead of jumping outward.
    static func separate(previous: SIMD2<Float>?, destination: SIMD2<Float>,
                         weight: Float, immediate: Bool) -> SIMD2<Float> {
        if immediate { return destination }
        let origin = previous ?? .zero
        return origin + (destination - origin) * weight
    }

    static func elapsed(_ wall: Double) -> Double {
        guard wall.isFinite, wall > 0 else { return 0 }
        if wall <= 0.08 { return wall }
        if wall >= 0.10 { return step }
        // Taper the extra travel instead of snapping at the stall threshold.
        let u = (wall - 0.08) / 0.02
        return 0.08 + (step - 0.08) * u * u * (3 - 2 * u)
    }
}

/// Presentation only. ForceMotion already applies terrain to the march speed.
/// Walk with the rendered column, even when a network correction holds it still.
struct MarchGait {
    private(set) var blend: Float = 0
    private(set) var phase: Float = 0
    private var previous: SIMD2<Float>?
    private var from = SIMD2<Float>.zero
    private var to = SIMD2<Float>.zero
    private var revision: UInt64 = 0
    private var grade: Float = 0

    // One sample pair per new land leg, and only for visible figures.
    // Water, missing data and delayed samples never inherit a previous slope.
    mutating func terrain(from start: SIMD2<Float>, to end: SIMD2<Float>, revision: UInt64,
                          budget: inout Int, height: (SIMD2<Float>) -> Int16?) -> Float {
        if self.revision == revision && from == start && to == end { return grade }
        guard budget > 0 else { return 0 }
        budget -= 1
        from = start
        to = end
        self.revision = revision
        grade = 0
        guard start != end, let a = height(start), let b = height(end) else { return 0 }
        // Elevation is the map's own relative scale. Only use its difference
        // to shape the lift, never to infer a measured altitude or travel time.
        let segment = end - start
        let rise = Float(b) - Float(a)
        grade = min(1, max(-1, rise / max(12, 1.5 * hypot(segment.x, segment.y))))
        return grade
    }

    mutating func advance(position: SIMD2<Float>, speed: Float, dt: Double, damping: Float,
                          walking: Bool, playing: Bool, slope: Float) {
        defer { previous = position }
        guard playing, dt.isFinite, dt > 0 else { return }
        let moving = speed.isFinite && speed > 0.01
        let lift: Float = walking ? 0.83 + slope * 0.16 : 1
        let target = moving ? min(1, speed / 2.2) * lift : 0
        blend += (target - blend) * damping
        guard moving, walking, let previous else { return }
        let delta = position - previous
        let distance = hypot(delta.x, delta.y)
        guard distance.isFinite, distance > 0 else { return }
        // Bound cadence at high simulation speed or on re-entry to the viewport.
        // Accumulating phase avoids jumping to another foot when speed changes.
        let seconds = Float(MarchFrame.elapsed(dt))
        phase += (12 * seconds) * (distance / (distance + 1.8 * seconds))
        if phase >= 2 * Float.pi { phase -= 2 * Float.pi }
    }
}
