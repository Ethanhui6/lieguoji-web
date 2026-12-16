#if MAP_OVERLAY_PROBE
import Foundation
import LieguojiCore
@main
struct MapOverlayProbe {
    private struct SweepReport {
        let forwardRelayouts: Int
        let reverseRelayouts: Int
        let worstError: Double

        var totalRelayouts: Int {
            forwardRelayouts + reverseRelayouts
        }
    }

    private static let errorLimit: Double = 1e-6
    private static let screenProbes: [(Double, Double)] = [
        (0.0, 0.0),
        (180.0, 0.0),
        (-180.0, 0.0),
        (0.0, 320.0),
        (0.0, -320.0),
        (220.0, 380.0),
        (-220.0, 380.0),
        (220.0, -380.0),
        (-220.0, -380.0),
        (420.0, -260.0),
        (-350.0, 145.0)
    ]

    static func main() {
        let sweep = verifyZoomSweep()
        verifyPinchPicking()
        verifyThresholdContracts()
        verifyDegenerateInputs()
        print(
            "MapOverlayProbe passed: forwardRelayouts=\(sweep.forwardRelayouts), " +
            "reverseRelayouts=\(sweep.reverseRelayouts), " +
            "totalRelayouts=\(sweep.totalRelayouts), " +
            "worstError=\(sweep.worstError)"
        )
    }

    private static func verifyZoomSweep() -> SweepReport {
        let minScale = 6.0
        let maxScale = 22.0
        let stepsPerDirection = 240
        let heading = 0.37

        func camera(at t: Double) -> MapCamera {
            let scale = minScale * pow(maxScale / minScale, t)
            let pitch = MapCamera.tabletopPitch(at: scale)
            let centerX = 128.5 + 14.0 * sin(t * Double.pi) + 4.5 * t
            let centerY = -72.25 + 11.0 * cos(t * Double.pi) - 3.75 * t
            return MapCamera(centerX: centerX, centerY: centerY, scale: scale)
                .oriented(heading: heading, pitch: pitch)
        }

        var anchor = camera(at: 0.0)
        var forwardRelayouts = 0
        var reverseRelayouts = 0
        var worstError = 0.0

        guard let initialTransform = MapOverlayProjection.transform(from: anchor, to: anchor) else {
            fail("Identity camera transform returned nil at scale=\(anchor.scale)")
        }
        worstError = max(worstError, maxCoordinateError(anchor: anchor, current: anchor, transform: initialTransform))

        for step in 1...stepsPerDirection {
            let t = Double(step) / Double(stepsPerDirection)
            let current = camera(at: t)
            if let transform = MapOverlayProjection.transform(from: anchor, to: current) {
                let err = maxCoordinateError(anchor: anchor, current: current, transform: transform)
                worstError = max(worstError, err)
                require(err < errorLimit, "Forward step \(step) error \(err) >= \(errorLimit)")
            } else {
                forwardRelayouts += 1
                anchor = current
                guard let resetTransform = MapOverlayProjection.transform(from: anchor, to: current) else {
                    fail("Reset camera transform returned nil on forward step \(step)")
                }
                let err = maxCoordinateError(anchor: anchor, current: current, transform: resetTransform)
                worstError = max(worstError, err)
                require(err < errorLimit, "Forward reset step \(step) error \(err) >= \(errorLimit)")
            }
        }

        for step in 1...stepsPerDirection {
            let t = Double(stepsPerDirection - step) / Double(stepsPerDirection)
            let current = camera(at: t)
            if let transform = MapOverlayProjection.transform(from: anchor, to: current) {
                let err = maxCoordinateError(anchor: anchor, current: current, transform: transform)
                worstError = max(worstError, err)
                require(err < errorLimit, "Reverse step \(step) error \(err) >= \(errorLimit)")
            } else {
                reverseRelayouts += 1
                anchor = current
                guard let resetTransform = MapOverlayProjection.transform(from: anchor, to: current) else {
                    fail("Reset camera transform returned nil on reverse step \(step)")
                }
                let err = maxCoordinateError(anchor: anchor, current: current, transform: resetTransform)
                worstError = max(worstError, err)
                require(err < errorLimit, "Reverse reset step \(step) error \(err) >= \(errorLimit)")
            }
        }

        let report = SweepReport(
            forwardRelayouts: forwardRelayouts,
            reverseRelayouts: reverseRelayouts,
            worstError: worstError
        )
        require(report.worstError.isFinite && report.worstError < errorLimit, "Worst error \(report.worstError) >= \(errorLimit)")
        require(report.forwardRelayouts >= 1 && report.reverseRelayouts >= 1, "Expected relayouts in both directions")
        // Each 240-step direction must independently retain at least 95% reuse.
        require(report.forwardRelayouts * 20 <= stepsPerDirection, "Forward reuse below 95%")
        require(report.reverseRelayouts * 20 <= stepsPerDirection, "Reverse reuse below 95%")
        return report
    }

    private static func verifyPinchPicking() {
        let size = (width: 1600.0, height: 900.0)
        for viewport in [(width: 390.0, height: 844.0), (width: 1024.0, height: 768.0)] {
            for heading in [0.0, 0.75, -1.8] {
                let bounds = MapCamera.scaleBounds(map: size, viewport: viewport)
                let x = viewport.width * 0.31, y = viewport.height * 0.65
                var camera = MapCamera(centerX: 800, centerY: 450, scale: 6)
                    .oriented(heading: heading, pitch: 0)
                let picked = camera.toWorld(x: x, y: y, viewport: viewport)
                for target in [22.0, 6.0] {
                    var anchor = camera, rebuilds = 0
                    let factor = pow(target / camera.scale, 1.0 / 240.0)
                    for _ in 0..<240 {
                        camera = camera.zoomed(by: factor, anchorX: x, anchorY: y, viewport: viewport,
                                               bounds: bounds, tabletop: true).clamped(map: size, viewport: viewport)
                        if let t = MapOverlayProjection.transform(from: anchor, to: camera) {
                            let a = anchor.screenDelta(picked.x - anchor.centerX, picked.y - anchor.centerY)
                            let out = t.apply(a.x, a.y)
                            require(hypot(out.x + viewport.width / 2 - x, out.y + viewport.height / 2 - y) < errorLimit,
                                    "Pinch carried the selected city away from the finger")
                        } else {
                            anchor = camera
                            rebuilds += 1
                        }
                    }
                    let after = camera.toWorld(x: x, y: y, viewport: viewport)
                    require(hypot(after.x - picked.x, after.y - picked.y) < errorLimit, "Wrong site after release")
                    require(rebuilds <= 12, "Pinch reuse below 95%")
                }
            }
        }
    }

    private static func verifyThresholdContracts() {
        let basePitch = MapCamera.tabletopPitch(at: 10.0)
        let base = MapCamera(centerX: 42.0, centerY: -18.5, scale: 10.0)
            .oriented(heading: 0.45, pitch: basePitch)

        let tinyHeadingCurrent = MapCamera(centerX: 43.2, centerY: -17.9, scale: 12.5)
            .oriented(heading: 0.45 + 0.0005, pitch: basePitch)
        guard let tinyHeadingTransform = MapOverlayProjection.transform(from: base, to: tinyHeadingCurrent) else {
            fail("Small heading delta within tolerance unexpectedly returned nil")
        }
        let tinyHeadingError = maxCoordinateError(anchor: base, current: tinyHeadingCurrent, transform: tinyHeadingTransform)
        require(tinyHeadingError < errorLimit, "Small heading delta error \(tinyHeadingError) >= \(errorLimit)")

        let wrappedAnchor = MapCamera(centerX: 42.0, centerY: -18.5, scale: 10.0)
            .oriented(heading: Double.pi - 0.0002, pitch: basePitch)
        let wrappedCurrent = MapCamera(centerX: 42.8, centerY: -19.1, scale: 11.2)
            .oriented(heading: -Double.pi + 0.0002, pitch: basePitch)
        guard let wrappedTransform = MapOverlayProjection.transform(from: wrappedAnchor, to: wrappedCurrent) else {
            fail("Wrapped heading near pi unexpectedly returned nil")
        }
        let wrappedError = maxCoordinateError(anchor: wrappedAnchor, current: wrappedCurrent, transform: wrappedTransform)
        require(wrappedError < errorLimit, "Wrapped heading error \(wrappedError) >= \(errorLimit)")

        for turn in [0.05, -0.05, 0.25, Double.pi * 0.5, Double.pi] {
            let turned = MapCamera(centerX: 42.0, centerY: -18.5, scale: 10.0)
                .oriented(heading: 0.45 + turn, pitch: basePitch)
            require(
                MapOverlayProjection.transform(from: base, to: turned) == nil,
                "Large heading delta \(turn) must return nil"
            )
        }

        for acceptedScaleRatio in [0.52, 1.92] {
            let scaled = MapCamera(centerX: 41.0, centerY: -17.0, scale: 10.0 * acceptedScaleRatio)
                .oriented(heading: 0.45, pitch: basePitch)
            guard let transform = MapOverlayProjection.transform(from: base, to: scaled) else {
                fail("Boundary scale ratio \(acceptedScaleRatio) unexpectedly returned nil")
            }
            let err = maxCoordinateError(anchor: base, current: scaled, transform: transform)
            require(err < errorLimit, "Boundary scale ratio \(acceptedScaleRatio) error \(err) >= \(errorLimit)")
        }

        for rejectedScaleRatio in [0.519, 1.921] {
            let scaled = MapCamera(centerX: 41.0, centerY: -17.0, scale: 10.0 * rejectedScaleRatio)
                .oriented(heading: 0.45, pitch: basePitch)
            require(
                MapOverlayProjection.transform(from: base, to: scaled) == nil,
                "Out-of-range scale ratio \(rejectedScaleRatio) must return nil"
            )
        }

        let flat = MapCamera(centerX: 10.0, centerY: 20.0, scale: 12.0)
            .oriented(heading: 0.2, pitch: 0.0)
        let withinPitch = MapCamera(centerX: 11.5, centerY: 19.2, scale: 14.0)
            .oriented(heading: 0.2, pitch: acos(0.965))
        if MapOverlayProjection.foreshorteningRatioRange.contains(cos(withinPitch.pitch) / cos(flat.pitch)) {
            guard let forwardPitchTransform = MapOverlayProjection.transform(from: flat, to: withinPitch) else {
                fail("Foreshortening within 4% unexpectedly returned nil")
            }
            let forwardErr = maxCoordinateError(anchor: flat, current: withinPitch, transform: forwardPitchTransform)
            require(forwardErr < errorLimit, "Foreshortening within 4% forward error \(forwardErr) >= \(errorLimit)")

            guard let reversePitchTransform = MapOverlayProjection.transform(from: withinPitch, to: flat) else {
                fail("Reverse foreshortening within 4% unexpectedly returned nil")
            }
            let reverseErr = maxCoordinateError(anchor: withinPitch, current: flat, transform: reversePitchTransform)
            require(reverseErr < errorLimit, "Foreshortening within 4% reverse error \(reverseErr) >= \(errorLimit)")
        }

        let beyondPitch = MapCamera(centerX: 11.5, centerY: 19.2, scale: 14.0)
            .oriented(heading: 0.2, pitch: acos(0.95))
        if !MapOverlayProjection.foreshorteningRatioRange.contains(cos(beyondPitch.pitch) / cos(flat.pitch)) {
            require(
                MapOverlayProjection.transform(from: flat, to: beyondPitch) == nil,
                "Foreshortening deviation > 4% must return nil"
            )
            require(
                MapOverlayProjection.transform(from: beyondPitch, to: flat) == nil,
                "Reverse foreshortening deviation > 4% must return nil"
            )
        }
    }

    private static func verifyDegenerateInputs() {
        let valid = MapCamera(centerX: 10.0, centerY: -5.0, scale: 10.0)
            .oriented(heading: 0.5, pitch: 0.2)

        // MapCamera sanitizes invalid values in init. Exercise its writable fields instead.
        for value in [Double.nan, Double.infinity, -Double.infinity] {
            var x = valid, y = valid
            x.centerX = value
            y.centerY = value
            for bad in [x, y] {
                require(MapOverlayProjection.transform(from: valid, to: bad) == nil, "Invalid current center")
                require(MapOverlayProjection.transform(from: bad, to: valid) == nil, "Invalid anchor center")
            }
            require(valid.oriented(heading: value, pitch: 0.1) == valid, "Invalid heading was applied")
            require(valid.oriented(heading: 0.1, pitch: value) == valid, "Invalid pitch was applied")
        }

        let hugePos = MapCamera(centerX: 1e308, centerY: 0.0, scale: 10.0).oriented(heading: 0.5, pitch: 0.2)
        let hugeNeg = MapCamera(centerX: -1e308, centerY: 0.0, scale: 10.0).oriented(heading: 0.5, pitch: 0.2)
        require(MapOverlayProjection.transform(from: hugePos, to: hugeNeg) == nil, "Overflowing translation must return nil")
        require(MapOverlayProjection.transform(from: hugeNeg, to: hugePos) == nil, "Overflowing reverse translation must return nil")

        for badScale in [0.0, -1.0, 1e-8, Double.nan, Double.infinity, -Double.infinity] {
            var bad = valid
            bad.scale = badScale
            require(MapOverlayProjection.transform(from: valid, to: bad) == nil, "Invalid target scale")
            require(MapOverlayProjection.transform(from: bad, to: valid) == nil, "Invalid anchor scale")
            require(MapOverlayProjection.transform(from: bad, to: bad) == nil, "Invalid self scale")
        }
    }

    private static func maxCoordinateError(
        anchor: MapCamera,
        current: MapCamera,
        transform: MapOverlayProjection.Transform
    ) -> Double {
        var worst = 0.0
        for (sx, sy) in screenProbes {
            let (wdx, wdy) = anchor.worldDelta(sx, sy)
            let wx = anchor.centerX + wdx
            let wy = anchor.centerY + wdy

            let (ax, ay) = anchor.screenDelta(wx - anchor.centerX, wy - anchor.centerY)
            let (px, py) = transform.apply(ax, ay)
            let (ex, ey) = current.screenDelta(wx - current.centerX, wy - current.centerY)
            let err = hypot(px - ex, py - ey)
            require(err.isFinite, "Non-finite coordinate error encountered")
            worst = max(worst, err)
        }
        return worst
    }

    private static func require(_ condition: Bool, _ message: String) {
        if !condition {
            fail(message)
        }
    }

    private static func fail(_ message: String) -> Never {
        fatalError("MapOverlayProbe failed: \(message)")
    }
}
#endif
