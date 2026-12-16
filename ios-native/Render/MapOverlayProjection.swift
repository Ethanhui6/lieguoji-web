import Foundation
import LieguojiCore

public enum MapOverlayProjection {
    public struct Transform: Sendable, Equatable {
        public let a: Double
        public let b: Double
        public let c: Double
        public let d: Double
        public let tx: Double
        public let ty: Double

        public init(
            a: Double,
            b: Double,
            c: Double,
            d: Double,
            tx: Double,
            ty: Double
        ) {
            self.a = a
            self.b = b
            self.c = c
            self.d = d
            self.tx = tx
            self.ty = ty
        }

        public func apply(_ x: Double, _ y: Double) -> (x: Double, y: Double) {
            (
                x: a * x + c * y + tx,
                y: b * x + d * y + ty
            )
        }
    }

    public static let scaleRatioRange: ClosedRange<Double> = 0.52...1.92
    public static let maxForeshorteningDeviation: Double = 0.04
    public static let foreshorteningRatioRange: ClosedRange<Double> = (1 - maxForeshorteningDeviation)...(1 + maxForeshorteningDeviation)
    public static let maxHeadingDelta: Double = 0.001
    public static let minCosPitch: Double = 1e-3
    public static let minDeterminant: Double = 1e-6

    public static func transform(from anchor: MapCamera, to current: MapCamera) -> Transform? {
        guard anchor.isValid, current.isValid else { return nil }
        let scaleRatio = current.scale / anchor.scale
        guard scaleRatio.isFinite,
              scaleRatioRange.contains(scaleRatio) else {
            return nil
        }

        let halfPi = Double.pi * 0.5
        guard abs(anchor.pitch) < halfPi,
              abs(current.pitch) < halfPi else {
            return nil
        }

        let anchorCosPitch = anchor.basis.z
        let currentCosPitch = current.basis.z
        guard anchorCosPitch.isFinite,
              currentCosPitch.isFinite,
              anchorCosPitch > minCosPitch,
              currentCosPitch > minCosPitch else {
            return nil
        }

        let foreshorteningRatio = currentCosPitch / anchorCosPitch
        guard foreshorteningRatio.isFinite,
              foreshorteningRatioRange.contains(foreshorteningRatio) else {
            return nil
        }

        let anchorCosHeading = anchor.basis.x
        let anchorSinHeading = anchor.basis.y
        let currentCosHeading = current.basis.x
        let currentSinHeading = current.basis.y

        let rawCosDelta = currentCosHeading * anchorCosHeading + currentSinHeading * anchorSinHeading
        let rawSinDelta = currentSinHeading * anchorCosHeading - currentCosHeading * anchorSinHeading
        let deltaHeading = atan2(rawSinDelta, rawCosDelta)
        guard deltaHeading.isFinite,
              abs(deltaHeading) <= maxHeadingDelta else {
            return nil
        }

        let cosDelta: Double
        let sinDelta: Double
        if deltaHeading == 0.0 {
            cosDelta = 1.0
            sinDelta = 0.0
        } else {
            cosDelta = rawCosDelta
            sinDelta = rawSinDelta
        }

        let a = scaleRatio * cosDelta
        let b = sinDelta == 0.0 ? 0.0 : scaleRatio * currentCosPitch * sinDelta
        let c = sinDelta == 0.0 ? 0.0 : -scaleRatio * (sinDelta / anchorCosPitch)
        let d = scaleRatio * foreshorteningRatio * cosDelta

        let worldCenterDeltaX = anchor.centerX - current.centerX
        let worldCenterDeltaY = anchor.centerY - current.centerY
        guard worldCenterDeltaX.isFinite,
              worldCenterDeltaY.isFinite else {
            return nil
        }

        let (tx, ty) = current.screenDelta(worldCenterDeltaX, worldCenterDeltaY)
        let determinant = a * d - b * c
        guard a.isFinite,
              b.isFinite,
              c.isFinite,
              d.isFinite,
              tx.isFinite,
              ty.isFinite,
              determinant.isFinite,
              determinant > minDeterminant else {
            return nil
        }

        return Transform(a: a, b: b, c: c, d: d, tx: tx, ty: ty)
    }
}
