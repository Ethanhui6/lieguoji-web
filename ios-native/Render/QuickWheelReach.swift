import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

public enum QuickWheelReach {
    private static let wheelCount = 6
    private static let wheelRadius = 84.0
    private static let minSwipeDistance = 30.0
    private static let nearCenterThreshold = 12.0
    private static let boundaryEpsilon = 1e-9
    private static let tieEpsilon = 1e-6

    // Screen-space unit vectors clockwise from 12 o'clock (+x right, +y down).
    private static let halfSqrt3 = 3.0.squareRoot() * 0.5
    private static let slotUnitVectors: [(x: Double, y: Double)] = [
        (0.0, -1.0),
        (halfSqrt3, -0.5),
        (halfSqrt3, 0.5),
        (0.0, 1.0),
        (-halfSqrt3, 0.5),
        (-halfSqrt3, -0.5)
    ]

    // Deterministic tie-break: higher on screen first, then clockwise from top.
    private static let tieBreakOrder = [0, 1, 5, 2, 4, 3]

    public static func indices(
        count: Int,
        anchor: CGPoint,
        center: CGPoint,
        favorite: Int?
    ) -> [Int] {
        guard count > 0 else { return [] }
        var order = Array(0..<count)
        guard count == wheelCount,
              let favorite,
              (0..<wheelCount).contains(favorite) else {
            return order
        }

        let anchorX = Double(anchor.x)
        let anchorY = Double(anchor.y)
        let centerX = Double(center.x)
        let centerY = Double(center.y)
        guard anchorX.isFinite, anchorY.isFinite, centerX.isFinite, centerY.isFinite else {
            return order
        }

        let deltaX = centerX - anchorX
        let deltaY = centerY - anchorY
        let shift = hypot(deltaX, deltaY)
        guard deltaX.isFinite, deltaY.isFinite, shift.isFinite else {
            return order
        }

        let targetSlot = shift <= nearCenterThreshold
            ? 0
            : bestReachableSlot(deltaX: deltaX, deltaY: deltaY)

        if targetSlot != favorite {
            order.swapAt(targetSlot, favorite)
        }
        return order
    }

    private static func bestReachableSlot(deltaX: Double, deltaY: Double) -> Int {
        var distances = [Double](repeating: .infinity, count: wheelCount)
        var minDistance = Double.infinity

        for slot in 0..<wheelCount {
            let unit = slotUnitVectors[slot]
            let distance = hypot(deltaX + wheelRadius * unit.x, deltaY + wheelRadius * unit.y)
            if distance.isFinite, distance + boundaryEpsilon >= minSwipeDistance {
                distances[slot] = distance
                if distance < minDistance {
                    minDistance = distance
                }
            }
        }

        guard minDistance.isFinite else { return 0 }
        return tieBreakOrder.first { distances[$0] <= minDistance + tieEpsilon } ?? 0
    }
}
