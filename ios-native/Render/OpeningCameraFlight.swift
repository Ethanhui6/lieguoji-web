import Foundation
import LieguojiCore

/// Start the shared colour and camera clock with the overview submission.
/// If drawing is suspended, the launch must still make progress on its own.
struct OpeningFrameClock {
    private let requested: Double
    private let serial: Int
    private var firstDraw: Double?
    private static let limit = 0.25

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

/// A serene, single-direction camera settle sampled on the same reveal clock as the terrain
/// and borders: gently lands from 1.06× into the target composition (1.03× for restored
/// angled/close views) with zero shrink-to-fit strip, zero neighbor detour, and zero reversal.
struct OpeningCameraFlight {
    let target: MapCamera
    private let start: MapCamera
    static let settled: Float = 0.86
    static let departure: Float = 0.04
    static let peak: Float = 0.86

    /// The tour pins stages for screenshots. Invert the live clock to record
    /// the intended time separately from the host's screenshot delay.
    static func elapsed(at stage: Float, duration: Double, eased: Bool) -> Double {
        let t = min(1, max(0, Double(stage)))
        let position = eased ? 2 * t / (1.24 + sqrt(1.24 * 1.24 - 0.96 * t)) : t
        return position * duration
    }

    init(target: MapCamera, map: (width: Double, height: Double),
         viewport: (width: Double, height: Double), capitals: [SIMD2<Double>]) {
        _ = capitals
        self.target = target
        let bounds = MapCamera.scaleBounds(map: map, viewport: viewport)
        let cover = MapCamera.cover(map: map, viewport: viewport)
        let closeOrAngled = target.heading != 0 || target.pitch != 0 || target.scale > cover.scale * 2
        let factor = closeOrAngled ? 1.03 : 1.06
        var breath = target
        breath.scale = min(bounds.upperBound, max(bounds.lowerBound, target.scale * factor))
        start = breath.clamped(map: map, viewport: viewport)
    }

    /// Gently breathe into the target framing while warm ink blooms across the map,
    /// leaving the final 14% completely still so borders and nation names settle crisply.
    func sample(_ stage: Float) -> MapCamera {
        guard stage.isFinite, stage < Self.settled else { return target }
        if stage <= Self.departure { return start }
        let u = min(1.0, max(0.0, Double(stage - Self.departure) / Double(Self.settled - Self.departure)))
        let smoother = u * u * u * (u * (6.0 * u - 15.0) + 10.0)
        return MapCamera.interpolate(start, target, smoother)
    }
}
