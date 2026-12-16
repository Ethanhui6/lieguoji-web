import Foundation

/// Choose a coarse mesh query by what the player can actually see.
/// A portrait viewport at modest zoom can already exclude most of a wide map.
enum ViewportCoverage {
    static func clipped(_ visible: CGRect, mapWidth: Float, mapHeight: Float) -> CGRect {
        guard mapWidth.isFinite, mapHeight.isFinite, mapWidth > 0, mapHeight > 0,
              visible.size.width > 0, visible.size.height > 0, !visible.isNull, !visible.isInfinite,
              visible.minX.isFinite, visible.maxX.isFinite, visible.minY.isFinite,
              visible.maxY.isFinite else { return .null }
        let width = CGFloat(mapWidth), height = CGFloat(mapHeight)
        let spanX = min(width, visible.maxX) - max(0, visible.minX)
        let spanY = min(height, visible.maxY) - max(0, visible.minY)
        // Keep a single draw near the full overview. Never clip off the safety margin.
        guard spanX > 0, spanY > 0, spanX * spanY < width * height * 0.75 else { return .null }
        return visible
    }
}
