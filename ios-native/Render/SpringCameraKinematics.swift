import Foundation

struct SpringCameraKinematics: Equatable, Sendable {
    private enum Path: Equatable, Sendable {
        case hyperbolic(r0: Double, delta: Double, absR0: Double, absR1: Double, log1pR0: Double, expm1Delta: Double, onePlusR1: Double)
        case logScale(logSpan: Double, absSpan: Double, expm1Span: Double)
    }

    let duration: Double
    private let fromScale, toScale, logFromScale: Double
    private let scaleBounds: ClosedRange<Double>
    private let path: Path

    init(distance: Double, viewport: CGSize, fromScale: Double, toScale: Double, bounds: ClosedRange<Double>, requested: Double) {
        let hasLower = bounds.lowerBound.isFinite && bounds.lowerBound > 0
        let hasUpper = bounds.upperBound.isFinite && bounds.upperBound > 0
        let minBound = hasLower ? bounds.lowerBound : (hasUpper ? min(1e-4, bounds.upperBound) : 1e-4)
        let maxBound = hasUpper ? max(minBound, bounds.upperBound) : max(minBound, 1.0)
        let s0 = Self.sanitizeScale(fromScale, minBound, maxBound), s1 = Self.sanitizeScale(toScale, minBound, maxBound)
        let shortSide = Self.sanitizeShortSide(viewport)
        let safeDistance = distance.isFinite && distance > 0 ? distance : 0.0
        let baseDuration = requested.isFinite && requested > 0 ? requested : 0.52, maxDuration = max(baseDuration, 1.15)

        let lowEnd = min(s0, s1)
        let u0 = lowEnd / s0, u1 = lowEnd / s1, uLo = lowEnd / max(s0, s1)
        let uLimit = lowEnd / minBound
        let span = (safeDistance / shortSide) * lowEnd
        let uNoBounce = sqrt(max(0.0, (1.0 - uLo) * (1.0 + uLo))), peakLeg = 0.52 * max(0.0, span - 2.0)
        let x = min(min(1.04 * span, peakLeg + hypot(uNoBounce, peakLeg)), Self.limitChord(u0, uLimit) + Self.limitChord(u1, uLimit))
        let logS0 = log(s0), logSpan = log(s1) - logS0

        var resolvedPath: Path?
        var vBound = 0.0
        if x.isFinite && uLo > 0.0 && x > 1e-12 * uLo {
            let uDiff = (u1 - u0) * (u1 + u0)
            let b0 = (uDiff / x + x) / (2.0 * u0), b1 = (uDiff / x - x) / (2.0 * u1)
            let startR = -asinh(b0), endR = -asinh(b1), spanR = endR - startR
            if b0.isFinite && b1.isFinite && spanR.isFinite && spanR > 1e-11 {
                let absStart = abs(startR), absEnd = abs(endR)
                let absMin = (startR <= 0.0 && endR >= 0.0) ? 0.0 : min(absStart, absEnd)
                let sechMin = (2.0 * exp(-absMin)) / (1.0 + exp(-2.0 * absMin))
                vBound = span.isFinite ? (span / x) * spanR * 1.5 * sechMin : .infinity
                resolvedPath = .hyperbolic(
                    r0: startR, delta: spanR, absR0: absStart, absR1: absEnd,
                    log1pR0: log1p(exp(-2.0 * absStart)), expm1Delta: expm1(-2.0 * spanR), onePlusR1: 1.0 + exp(-2.0 * absEnd)
                )
            }
        }
        if let resolvedPath {
            self.path = resolvedPath
        } else {
            let absLog = abs(logSpan)
            vBound = span <= 0.0 ? 0.0
                : (!span.isFinite ? .infinity : (absLog <= 1e-9 ? 1.5 * span : 3.0 * span * absLog / max(1e-18, (1.0 - uLo) * (1.0 + uLo))))
            self.path = .logScale(logSpan: logSpan, absSpan: absLog > 1e-9 ? absLog : 0.0, expm1Span: absLog > 1e-9 ? expm1(-2.0 * absLog) : 0.0)
        }
        self.fromScale = s0
        self.toScale = s1
        self.scaleBounds = minBound...maxBound
        self.logFromScale = logS0
        self.duration = Self.clamp(vBound.isFinite ? vBound / 12.0 : maxDuration, baseDuration, maxDuration)
    }

    func sample(_ time: Double) -> (progress: Double, scale: Double) {
        if time.isNaN || time <= 0.0 { return (0.0, fromScale) }
        if time >= 1.0 { return (1.0, toScale) }
        let tau = time * time * (3.0 - 2.0 * time)
        switch path {
        case let .hyperbolic(r0, delta, absR0, absR1, log1pR0, expm1Delta, onePlusR1):
            let d = tau * delta
            let absTheta = abs(r0 + d)
            let expNeg2 = exp(-2.0 * absTheta)
            let scale = Self.clamp(exp(logFromScale + (absTheta - absR0) + log1p(expNeg2) - log1pR0), scaleBounds.lowerBound, scaleBounds.upperBound)
            let progress = exp((d - delta) + (absR1 - absTheta)) * (expm1(-2.0 * d) / expm1Delta) * (onePlusR1 / (1.0 + expNeg2))
            return (Self.clamp(progress, 0.0, 1.0), scale)
        case let .logScale(logSpan, absSpan, expm1Span):
            let scale = Self.clamp(exp(logFromScale + tau * logSpan), scaleBounds.lowerBound, scaleBounds.upperBound)
            guard absSpan > 0.0 else { return (tau, scale) }
            let ratio = expm1(-2.0 * tau * absSpan) / expm1Span
            let progress = logSpan > 0.0 ? ratio : exp(2.0 * (tau - 1.0) * absSpan) * ratio
            return (Self.clamp(progress, 0.0, 1.0), scale)
        }
    }

    private static func sanitizeShortSide(_ viewport: CGSize) -> Double {
        let w = Double(viewport.width), h = Double(viewport.height)
        if w.isFinite && w > 0 && h.isFinite && h > 0 { return min(w, h) }
        return (w.isFinite && w > 0) ? w : ((h.isFinite && h > 0) ? h : 390.0)
    }

    private static func limitChord(_ u: Double, _ uLimit: Double) -> Double {
        guard uLimit.isFinite else { return .infinity }
        let r = min(1.0, u / uLimit)
        return uLimit * sqrt(max(0.0, (1.0 - r) * (1.0 + r)))
    }

    private static func sanitizeScale(_ value: Double, _ low: Double, _ high: Double) -> Double {
        value.isNaN ? clamp(1.0, low, high) : (value == .infinity ? high : (value <= 0.0 ? low : clamp(value, low, high)))
    }

    private static func clamp(_ value: Double, _ low: Double, _ high: Double) -> Double {
        value.isNaN ? low : min(high, max(low, value))
    }
}
