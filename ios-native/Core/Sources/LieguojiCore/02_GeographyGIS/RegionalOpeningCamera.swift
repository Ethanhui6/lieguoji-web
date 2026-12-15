import Foundation

public extension MapCamera {
    /// A regional canvas may include side margins wider than Japan itself.
    /// Frame the actual capitals once on entry or reset. "Unroll" still
    /// exposes the entire sheet, including unclaimed land and far islands.
    static func opening(for map: WorldMap, viewport: (width: Double, height: Double)) -> MapCamera {
        let size = (width: Double(map.width), height: Double(map.height))
        let fallback = cover(map: size, viewport: viewport)
        guard let region = map.meta.regionalMapRegion, region != .custom,
              viewport.width.isFinite, viewport.height.isFinite,
              viewport.width > 1, viewport.height > 1 else { return fallback }
        var minX = size.width, minY = size.height, maxX = 0.0, maxY = 0.0, count = 0
        for nation in map.meta.nations where map.meta.cities.indices.contains(nation.capital) {
            let city = map.meta.cities[nation.capital]
            let x = Double(city.x), y = Double(city.y)
            guard x.isFinite, y.isFinite, x >= 0, x <= size.width, y >= 0, y <= size.height else { continue }
            minX = min(minX, x); minY = min(minY, y)
            maxX = max(maxX, x); maxY = max(maxY, y)
            count += 1
        }
        guard count >= 2 else { return fallback }
        // Allow room for the top bar, bottom controls and labels. Keep at
        // least half the regional height so clustered capitals retain context.
        let spanX = max(maxX - minX, size.height * 0.45)
        let spanY = max(maxY - minY, size.height * 0.50)
        let sx = (viewport.width - min(72, viewport.width * 0.16)) / spanX
        let sy = (viewport.height - min(184, viewport.height * 0.30)) / spanY
        let scale = min(sx, sy)
        return MapCamera(centerX: (minX + maxX) * 0.5, centerY: (minY + maxY) * 0.5, scale: scale)
            .clamped(map: size, viewport: viewport)
    }

    /// Keep tiny islands selectable at atlas scale. Give a close-up of a
    /// strait its true water hit, including when the two shores are very close.
    var regionalShorePickRadius: Double {
        min(20, max(0, (2.4 - scale) * 12.5))
    }
}
