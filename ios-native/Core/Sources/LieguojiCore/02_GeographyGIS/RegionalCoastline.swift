import Foundation

/// New games and the atlas share this projection. Older saves retain their
/// terrain frame. A Pacific sheet unwraps Hawaii across the date line.
public struct RegionalProjection: Sendable {
    public let region: HistoricalRegion
    public let west, south, east, north: Double
    public let aspect: Double
    private let origin: SIMD2<Double>
    private let height: Double
    private let center, sin0, cos0: Double
    private static let rad = Double.pi / 180
    private static let m = sqrt(3.0) / 2

    public init?(region: HistoricalRegion) {
        let bounds: (Double, Double, Double, Double)
        switch region {
        case .china: bounds = (73, 15.5, 146.5, 54)
        case .huaxia: bounds = (95.5, 15.5, 130, 45)
        case .japanDetail: bounds = (128.2, 29.6, 146.6, 46.2)
        case .europe: bounds = (-25, 31.5, 55, 72)
        case .eastAsiaJapan: bounds = (84, -12, 212, 56)
        case .mediterranean: bounds = (-11.5, 23, 56, 56)
        case .world: bounds = (-180, -90, 180, 90)
        case .custom: return nil
        }
        let (w, s, e, n) = bounds
        let mid = (w + e) * 0.5
        let phi = (s + n) * 0.5 * Self.rad
        let sn = sin(phi), cs = cos(phi)
        self.region = region
        (west, south, east, north) = bounds
        (center, sin0, cos0) = (mid, sn, cs)
        // Outline edges are curved in both projections.
        var maxX = 0.0, minY = Double.infinity, maxY = -Double.infinity
        for i in 0...256 {
            let t = Double(i) / 256, x = w + t * (e - w), y = s + t * (n - s)
            for (lon, lat) in [(w, y), (e, y), (x, s), (x, n)] {
                let p = Self.raw(lon - mid, lat, sn, cs, region == .world)
                maxX = max(maxX, abs(p.x))
                minY = min(minY, p.y)
                maxY = max(maxY, p.y)
            }
        }
        let pad = (maxY - minY) * 0.012
        height = maxY - minY + 2 * pad
        origin = SIMD2(-maxX - pad, maxY + pad)
        aspect = 2 * (maxX + pad) / height
    }

    // Equal Earth for the globe, spherical Lambert azimuthal equal-area
    // around each regional centre. Both use the same scale on both axes.
    private static func equalEarth(_ t: Double) -> (y: Double, derivative: Double) {
        let z = t * t, q = z * z * z
        let a = 1.340264, b = -0.081106, c = 0.000893, d = 0.003796
        return (t * (a + b * z + q * (c + d * z)), a + 3 * b * z + q * (7 * c + 9 * d * z))
    }

    private static func raw(_ delta: Double, _ lat: Double, _ sn: Double, _ cs: Double,
                            _ global: Bool) -> SIMD2<Double> {
        let lambda = delta * rad, phi = lat * rad
        if global {
            let t = asin(m * sin(phi)), f = equalEarth(t)
            return SIMD2(lambda * cos(t) / (m * f.derivative), f.y)
        }
        let a = cos(phi) * cos(lambda), b = sin(phi)
        let k = sqrt(2 / (1 + sn * b + cs * a))
        return SIMD2(k * cos(phi) * sin(lambda), k * (cs * b - sn * a))
    }

    public func longitude(_ lon: Double) -> Double {
        east > 180 && lon < 0 && lon >= -180 ? lon + 360 : lon
    }

    /// Coordinates span 0...aspect horizontally and 0...1 from top to bottom.
    public func project(lon: Double, lat: Double) -> SIMD2<Double>? {
        let x = longitude(lon)
        guard (west...east).contains(x), (south...north).contains(lat) else { return nil }
        let p = Self.raw(x - center, lat, sin0, cos0, region == .world)
        return SIMD2(p.x - origin.x, origin.y - p.y) / height
    }

    // River segments can have one end beyond the sheet. Project the full
    // segment and let the mesh clip it instead of clamping it to the coast.
    func pathPoint(lon: Double, lat: Double, width w: Double, height h: Double) -> (x: Double, y: Double) {
        let q = Self.raw(longitude(lon) - center, lat, sin0, cos0, region == .world)
        let k = min(w / aspect, h)
        guard q.x.isFinite, q.y.isFinite else { return (-w, -h) }
        return (w * 0.5 + ((q.x - origin.x) / height - aspect * 0.5) * k,
                h * 0.5 + ((origin.y - q.y) / height - 0.5) * k)
    }

    public func unproject(_ point: SIMD2<Double>) -> (lon: Double, lat: Double)? {
        let x = point.x * height + origin.x, y = origin.y - point.y * height
        guard x.isFinite, y.isFinite else { return nil }
        let lambda, phi: Double
        if region == .world {
            guard abs(y) <= Self.equalEarth(.pi / 3).y + 1e-10 else { return nil }
            var t = y
            for _ in 0..<10 {
                let f = Self.equalEarth(t)
                t -= (f.y - y) / f.derivative
            }
            phi = asin(max(-1, min(1, sin(t) / Self.m)))
            lambda = x * Self.m * Self.equalEarth(t).derivative / cos(t)
        } else {
            let r = hypot(x, y)
            guard r <= 2 else { return nil }
            let c = 2 * asin(r * 0.5), k = r > 0 ? sin(c) / r : 1
            phi = asin(max(-1, min(1, cos(c) * sin0 + y * k * cos0)))
            lambda = atan2(x * k, cos0 * cos(c) - y * k * sin0)
        }
        let lon = center + lambda / Self.rad, lat = phi / Self.rad
        let eps = 0.00001
        guard (west - eps...east + eps).contains(lon), (south - eps...north + eps).contains(lat) else { return nil }
        let clamped = min(east, max(west, lon))
        return (clamped > 180 ? clamped - 360 : clamped, min(north, max(south, lat)))
    }
}

public extension HistoricalScenario {
    var usesRegionalCoastline: Bool {
        isOfficial && region != .custom && customHeightsBase64 == nil &&
            customProvinceCells == nil && customOwnerGridBase64 == nil
    }
}

/// The same ground/lake polygons drive both the map and terrain sampling.
/// This contains no nation borders. Rivers are paths, not strips of ocean.
public struct RegionalCoastline: Sendable {
    public enum Surface: String, Codable, Sendable { case sea, lake, land }
    public struct Contour: Sendable {
        /// 0 land, 1 lake, 2 + Natural Earth river rank.
        public let layer: Int
        public let vertices: [SIMD2<Int32>]
    }
    public static let scale = 100_000.0
    public let projection: RegionalProjection
    public let contours: [Contour]
    private let rows: [[Edge]]
    private static let rowCount = 2048
    private struct Edge: Sendable {
        let a, b: SIMD2<Int32>
        let lake: Bool
    }
    private static func row(_ y: Int32, _ p: RegionalProjection) -> Int {
        let t = (Double(y) / scale - p.south) / (p.north - p.south)
        return max(0, min(rowCount - 1, Int(t * Double(rowCount))))
    }

    public func surface(lon: Double, lat: Double) -> Surface? {
        let p = projection, x = p.longitude(lon)
        guard (p.west...p.east).contains(x), (p.south...p.north).contains(lat) else { return nil }
        let u = Int32((x * Self.scale).rounded()), v = Int32((lat * Self.scale).rounded())
        var land = false, lake = false
        for edge in rows[Self.row(v, p)] {
            let a = edge.a, b = edge.b
            guard a.y <= v && v < b.y && u < max(a.x, b.x) else { continue }
            if Int64(u - a.x) * Int64(b.y - a.y) < Int64(v - a.y) * Int64(b.x - a.x) {
                if edge.lake { lake.toggle() } else { land.toggle() }
            }
        }
        return lake ? .lake : (land ? .land : .sea)
    }

    public static func load(region: HistoricalRegion, atlas: URL) -> Self? {
        let url = atlas.appendingPathComponent("Coasts").appendingPathComponent(region.rawValue + ".lgc")
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              (80...10_000_000).contains(size),
              let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return nil }
        return Self(region: region, data: data)
    }

    public init?(region: HistoricalRegion, data: Data) {
        guard (80...10_000_000).contains(data.count), let p = RegionalProjection(region: region) else { return nil }
        let bytes = [UInt8](data), end = bytes.count - 32
        guard bytes.prefix(4).elementsEqual("LGC1".utf8),
              bytes[8..<24].prefix(while: { $0 != 0 }).elementsEqual(region.rawValue.utf8),
              bytes[end...].elementsEqual(GISPackLoader.sha256Bytes(bytes, count: end)) else { return nil }
        func i32(_ i: Int) -> Int32 {
            Int32(bytes[i]) | Int32(bytes[i + 1]) << 8 | Int32(bytes[i + 2]) << 16 | Int32(bytes[i + 3]) << 24
        }
        let paths = Int(i32(40)), count = Int(i32(44))
        let w = i32(24), s = i32(28), e = i32(32), n = i32(36)
        guard i32(4) == 1, [w, s, e, n] == [p.west, p.south, p.east, p.north].map({ Int32(($0 * Self.scale).rounded()) }),
              (1...60_000).contains(paths), (3...1_100_000).contains(count),
              48 + 8 * (paths + count) == end else { return nil }
        var bins = [[Edge]](repeating: [], count: Self.rowCount)
        var lines = [Contour](), offset = 48, edgeCount = 0
        for _ in 0..<paths {
            guard offset + 8 <= end else { return nil }
            let kind = Int(i32(offset)), length = Int(i32(offset + 4))
            offset += 8
            guard (0...12).contains(kind), length >= (kind < 2 ? 3 : 2), offset + length * 8 <= end else { return nil }
            var points = [SIMD2<Int32>]()
            points.reserveCapacity(length)
            for _ in 0..<length {
                let x = i32(offset), y = i32(offset + 4)
                guard (w...e).contains(x), (s...n).contains(y) else { return nil }
                points.append(SIMD2(x, y))
                offset += 8
            }
            if kind < 2 {
                var a = points[length - 1]
                for b in points {
                    defer { a = b }
                    if a.y == b.y { continue }
                    let edge = a.y < b.y ? Edge(a: a, b: b, lake: kind == 1) : Edge(a: b, b: a, lake: kind == 1)
                    let lo = Self.row(edge.a.y, p), hi = Self.row(edge.b.y, p)
                    edgeCount += hi - lo + 1
                    guard edgeCount <= 2_500_000 else { return nil }
                    for bin in lo...hi { bins[bin].append(edge) }
                }
            }
            lines.append(Contour(layer: kind, vertices: points))
        }
        guard offset == end, lines.first?.layer == 0 else { return nil }
        projection = p
        contours = lines
        rows = bins
    }
}

public extension RegionalCoastline {
    /// Keep just the most recent region. Never hold the lock during file IO.
    private final class Recent: @unchecked Sendable {
        private let lock = NSLock()
        private var entry: (URL, RegionalCoastline)?
        func read(region: HistoricalRegion, atlas: URL) -> RegionalCoastline? {
            lock.lock()
            if let (url, value) = entry, atlas == url, value.projection.region == region {
                lock.unlock()
                return value
            }
            lock.unlock()
            guard let value = RegionalCoastline.load(region: region, atlas: atlas) else { return nil }
            lock.lock()
            entry = (atlas, value)
            lock.unlock()
            return value
        }
    }

    private static let recent = Recent()

    // Rendering a saved map has a projection but need not have the original scenario.
    internal static func map(for region: HistoricalRegion, atlas: URL) -> Self? {
        guard region != .custom else { return nil }
        return recent.read(region: region, atlas: atlas)
    }

    static func map(for scenario: HistoricalScenario,
                    atlas: URL? = Bundle.main.url(forResource: "HistoricalAtlas", withExtension: nil)) -> Self? {
        guard scenario.usesRegionalCoastline, let atlas else { return nil }
        return map(for: scenario.region, atlas: atlas)
    }

    /// Classify each cell at its real coordinates. Preserve DEM / bathymetry
    /// wherever the original land class agrees. Do not stretch a saved frame
    /// or claim land in padding outside the historical owner mask.
    func refining(_ heights: [UInt8], document: TerrainDocument) -> [UInt8] {
        guard heights.count == document.points.count else { return heights }
        let region = projection.region
        var output = heights
        for (i, point) in document.points.enumerated() {
            let ll = HistoricalBasemaps.unproject(x: point.0, y: point.1, region: region,
                                                   width: document.width, height: document.height)
            guard (region.lonMin...region.lonMax).contains(ll.lon),
                  (region.latMin...region.latMax).contains(ll.lat),
                  let water = surface(lon: ll.lon, lat: ll.lat) else { continue }
            if water == .land {
                if heights[i] < 20 { output[i] = 23 }
            } else if heights[i] >= 20 {
                output[i] = water == .lake ? 16 : 18
            }
        }
        return output
    }
}

public extension HistoricalScenario {
    func regionalHeights(document: TerrainDocument,
                         atlas: URL? = Bundle.main.url(forResource: "HistoricalAtlas", withExtension: nil)) -> [UInt8] {
        if let map = RegionalPlayfield.current, map.scenarioID == id, map.heights.count == document.points.count {
            return map.heights
        }
        if let map = RegionalPlayfield.prepare(self, document: document, atlas: atlas) { return map.heights }
        return HistoricalBasemaps.generateHeights(region: region, document: document)
    }
}
