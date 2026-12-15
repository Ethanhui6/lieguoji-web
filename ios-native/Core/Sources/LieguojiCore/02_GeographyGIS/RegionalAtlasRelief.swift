import Foundation

/// A display-only mask in the atlas's projected rectangle, independent of
/// camera scale and theme. The vector coastline remains the final land clip.
public struct RegionalAtlasRelief: Sendable {
    public let width, height: Int
    /// 8-bit premultiplied white followed by 8-bit alpha, row-major from the top.
    public let grayAlpha: Data

    public static func build(region: HistoricalRegion,
                             atlas: URL? = Bundle.main.url(forResource: "HistoricalAtlas", withExtension: nil),
                             isCancelled: () -> Bool = { false }) -> Self? {
        guard !isCancelled(), let atlas, let projection = RegionalProjection(region: region) else { return nil }
        let raster = RegionalElevationRaster(atlas: atlas, region: region)
        guard raster.available else { return nil }

        // Bound the working set even when the user zooms all the way in.
        let side: Double
        switch region {
        case .world: side = 896
        case .japanDetail: side = 576
        case .eastAsiaJapan, .europe: side = 768
        default: side = 640
        }
        let width = Int((side * min(1, projection.aspect)).rounded())
        let height = Int((side / max(1, projection.aspect)).rounded())
        let dx = projection.aspect / Double(width), dy = 1 / Double(height)
        var elevation = [UInt8](repeating: 0, count: width * height)
        var hasLand = false
        for y in 0..<height {
            guard !isCancelled() else { return nil }
            for x in 0..<width {
                let point = SIMD2((Double(x) + 0.5) * dx, (Double(y) + 0.5) * dy)
                guard let ll = projection.unproject(point) else { continue }
                let value = raster.sample(ll.lon, ll.lat, smooth: true)
                guard value >= PixelMapAtlas.seaLevel else { continue }
                elevation[y * width + x] = value
                hasLand = true
            }
        }
        guard hasLand, !isCancelled() else { return nil }

        // Northwest light. Ignore missing/sea neighbours so the coastline
        // cannot cast a false cliff shadow. Heights are encoded DEM levels.
        var pixels = Data(count: width * height * 2)
        let complete = pixels.withUnsafeMutableBytes { (raw: UnsafeMutableRawBufferPointer) -> Bool in
            let bytes = raw.bindMemory(to: UInt8.self)
            for y in 0..<height {
                guard !isCancelled() else { return false }
                for x in 0..<width {
                    let i = y * width + x, h = elevation[i]
                    guard h != 0 else { continue }
                    func relative(_ j: Int) -> Float {
                        elevation[j] == 0 ? 0 : Float(elevation[j]) - Float(h)
                    }
                    let east = (x + 1 < width ? relative(i + 1) : 0) - (x > 0 ? relative(i - 1) : 0)
                    let south = (y + 1 < height ? relative(i + width) : 0) - (y > 0 ? relative(i - width) : 0)
                    let slope = (east + south) / sqrt(120 + east * east + south * south)
                    let level = min(1, Float(h - PixelMapAtlas.seaLevel) / 55)
                    let alpha = UInt8(clamping: Int(max(12, 34 + 118 * sqrt(level) + 68 * slope).rounded()))
                    bytes[2 * i] = alpha
                    bytes[2 * i + 1] = alpha
                }
            }
            return true
        }
        guard complete, !isCancelled() else { return nil }
        return Self(width: width, height: height, grayAlpha: pixels)
    }
}
