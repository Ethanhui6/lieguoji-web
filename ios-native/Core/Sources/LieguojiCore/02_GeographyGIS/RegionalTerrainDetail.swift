import Foundation

/// Grid dimensions and orientation match scripts/bake-regional-relief.mjs.
/// Creation samples the exact same nearest grid points as before. Only the
/// temporary lighting surface blends adjacent samples between cell centres.
struct RegionalElevationRaster {
    private struct Grid {
        let data: Data
        let width, height: Int
        let west, south, density: Double

        init?(_ atlas: URL, _ file: String, width: Int, height: Int, west: Double, south: Double, density: Double) {
            let url = atlas.appendingPathComponent("Coasts/\(file).dem")
            guard let raw = try? Data(contentsOf: url, options: .mappedIfSafe),
                  raw.count == width * height else { return nil }
            self.data = raw
            self.width = width
            self.height = height
            self.west = west
            self.south = south
            self.density = density
        }

        func sample(_ lon: Double, _ lat: Double, smooth: Bool) -> UInt8? {
            let x = (lon - west) * density, y = (lat - south) * density
            guard x >= 0, y >= 0, x <= Double(width - 1), y <= Double(height - 1) else { return nil }
            let nearest = data[Int(y.rounded()) * width + Int(x.rounded())]
            guard smooth, nearest >= PixelMapAtlas.seaLevel else { return nearest }
            let left = Int(x), lower = Int(y), dx = x - Double(left), dy = y - Double(lower)
            let right = min(width - 1, left + 1)
            let lo = lower * width, hi = min(height - 1, lower + 1) * width
            // Do not blend an adjacent trench into a coastal cliff.
            func land(_ i: Int) -> Double {
                let value = data[i]
                return Double(value >= PixelMapAtlas.seaLevel ? min(100, value) : nearest)
            }
            let a = land(lo + left) * (1 - dx) + land(lo + right) * dx
            let b = land(hi + left) * (1 - dx) + land(hi + right) * dx
            return UInt8(min(100, (a * (1 - dy) + b * dy).rounded()))
        }
    }

    private let primary, fallback: Grid?

    init(atlas: URL, region: HistoricalRegion) {
        var grid: Grid?
        if region == .japanDetail {
            grid = Grid(atlas, "jp", width: 571, height: 541, west: 128, south: 29, density: 30)
        }
        if grid == nil && region != .world {
            grid = Grid(atlas, "eur", width: 1811, height: 861, west: -26, south: -13, density: 10)
        }
        primary = grid
        fallback = region == .eastAsiaJapan || grid == nil
            ? Grid(atlas, "global", width: 1801, height: 901, west: -180, south: -90, density: 5)
            : nil
    }

    var available: Bool { primary != nil || fallback != nil }
    func sample(_ lon: Double, _ lat: Double, smooth: Bool = false) -> UInt8 {
        primary?.sample(lon, lat, smooth: smooth) ?? fallback?.sample(lon, lat, smooth: smooth) ?? 18
    }
}

public extension PixelMapAtlas {
    /// Render-only. Never change the sea mask, playable ground, ownership,
    /// hydrology, or elevation stored in a save. Run on the terrain worker.
    mutating func refineRegionalRelief(region: HistoricalRegion,
                                       atlas: URL? = Bundle.main.url(forResource: "HistoricalAtlas", withExtension: nil)) {
        guard let atlas, let projection = RegionalProjection(region: region) else { return }
        let raster = RegionalElevationRaster(atlas: atlas, region: region)
        guard raster.available else { return }
        let w = Double(worldWidth), h = Double(worldHeight)
        let sx = w / Double(width), sy = h / Double(height)
        for y in 0..<height {
            let mapY = (Double(y) + 0.5) * sy
            for x in 0..<width {
                let i = y * width + x
                let base = elevations[i]
                guard base >= Self.seaLevel,
                      let ll = projection.coordinates(x: (Double(x) + 0.5) * sx, y: mapY, width: w, height: h) else { continue }
                let detail = raster.sample(ll.lon, ll.lat, smooth: true)
                guard detail >= Self.seaLevel else { continue }
                // Retain the relief of the local cells, including carved valleys.
                elevations[i] = UInt8((3 * Int(detail) + Int(base) + 2) / 4)
            }
        }
    }
}
