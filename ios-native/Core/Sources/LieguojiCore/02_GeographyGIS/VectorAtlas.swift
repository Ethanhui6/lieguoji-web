import Foundation

/// Unprojected regional mesh. An administrative reference is never a
/// historical owner. Points use signed 1/100,000 degrees throughout LGVT v1.
public struct VectorAtlas: Sendable {
    public static let scale = 100_000.0
    public let region: HistoricalRegion
    public let fingerprint: String
    public let points: [SIMD2<Int32>]
    public let faces: [Face]
    private let rows: [[Int32]]
    private static let rowCount = 128
    fileprivate static let maxBytes = 48 + 32 + 250_000 * 8 + 500_000 * 16

    public struct Face: Sendable {
        public let vertices: SIMD3<Int32>
        /// One neighbor per side, from vertex i to (i+1)%3. Only frame edges
        /// can have a missing neighbor.
        public fileprivate(set) var neighbors = SIMD3<Int32>(repeating: -1)
        fileprivate let tag: UInt32
        public var isLand: Bool { tag >= 2 }
        public var isLake: Bool { tag == 1 }
        public var administrativeCode: UInt32? { tag > 2 ? tag : nil }
    }

    private static func row(_ y: Int32, _ region: HistoricalRegion) -> Int {
        let ratio = (Double(y) / scale - region.latMin) / (region.latMax - region.latMin)
        return max(0, min(rowCount - 1, Int(ratio * Double(rowCount))))
    }

    private static func area(_ a: SIMD2<Int32>, _ b: SIMD2<Int32>, _ p: SIMD2<Int32>) -> Int64 {
        Int64(b.x - a.x) * Int64(p.y - a.y) - Int64(b.y - a.y) * Int64(p.x - a.x)
    }

    /// Shared boundaries choose the first face in canonical file order.
    public func faceIndex(lon: Double, lat: Double) -> Int? {
        guard lon.isFinite, lat.isFinite, (region.lonMin...region.lonMax).contains(lon),
              (region.latMin...region.latMax).contains(lat) else { return nil }
        let p = SIMD2(Int32((lon * Self.scale).rounded()), Int32((lat * Self.scale).rounded()))
        for id in rows[Self.row(p.y, region)] {
            let v = faces[Int(id)].vertices
            let a = points[Int(v.x)], b = points[Int(v.y)], c = points[Int(v.z)]
            if Self.area(a, b, p) >= 0 && Self.area(b, c, p) >= 0 && Self.area(c, a, p) >= 0 {
                return Int(id)
            }
        }
        return nil
    }

    public struct LandSite: Sendable {
        public let lon: Double
        public let lat: Double
        public let face: Int
        public let offsetKM: Double
    }

    /// Return a display candidate, never rewrite the scenario's coordinates.
    /// The caller must check ownership, connectivity and any known district.
    /// Local tangent-plane distances are used only within a 3 km search.
    public func landSite(lon: Double, lat: Double, maximumKM: Double = 1,
                         accepts: (Int, Face) -> Bool) -> LandSite? {
        guard (0...3).contains(maximumKM), let original = faceIndex(lon: lon, lat: lat) else { return nil }
        if faces[original].isLand {
            guard accepts(original, faces[original]) else { return nil }
            return LandSite(lon: lon, lat: lat, face: original, offsetKM: 0)
        }
        let kmY = 111.195, kmX = kmY * cos(lat * .pi / 180)
        let origin = SIMD2(lon, lat), units = SIMD2(kmX, kmY)
        let y0 = Int32(((lat - maximumKM / kmY) * Self.scale).rounded(.down))
        let y1 = Int32(((lat + maximumKM / kmY) * Self.scale).rounded(.up))
        func local(_ vertex: Int32) -> SIMD2<Double> {
            let p = points[Int(vertex)]
            return (SIMD2(Double(p.x), Double(p.y)) / Self.scale - origin) * units
        }
        func dot(_ a: SIMD2<Double>, _ b: SIMD2<Double>) -> Double { a.x * b.x + a.y * b.y }
        var best: LandSite?
        var seen = Set<Int32>()
        for row in Self.row(y0, region)...Self.row(y1, region) {
            for index in rows[row] where seen.insert(index).inserted {
                let id = Int(index), face = faces[id]
                guard face.isLand, accepts(id, face) else { continue }
                let v = face.vertices
                let center = (local(v.x) + local(v.y) + local(v.z)) / 3
                for side in 0..<3 {
                    let peer = Int(face.neighbors[side])
                    guard peer >= 0, !faces[peer].isLand else { continue }
                    let a = local(v[side]), edge = local(v[(side + 1) % 3]) - a
                    let shore = a + edge * max(0, min(1, -dot(a, edge) / dot(edge, edge)))
                    if dot(shore, shore) > maximumKM * maximumKM { continue }
                    // Move just inside the dry face and re-pick the quantized coordinate.
                    let inward = center - shore
                    let p = shore + inward * min(1, 0.005 / max(1e-9, sqrt(dot(inward, inward))))
                    let distance = sqrt(dot(p, p))
                    guard distance <= maximumKM else { continue }
                    if let best, distance > best.offsetKM || (distance == best.offsetKM && id >= best.face) { continue }
                    let ll = origin + p / units
                    guard faceIndex(lon: ll.x, lat: ll.y) == id else { continue }
                    best = LandSite(lon: ll.x, lat: ll.y, face: id, offsetKM: distance)
                }
            }
        }
        return best
    }

    public init(data: Data, region: HistoricalRegion) throws {
        typealias Failure = GISPackLoader.ParseError
        guard region == .china || region == .huaxia else { throw Failure.invalidHeader }
        guard data.count >= 48 + 32 else { throw Failure.truncated }
        guard data.count <= Self.maxBytes else { throw Failure.invalidHeader }
        let bytes = [UInt8](data)
        guard bytes.prefix(4).elementsEqual("LGVT".utf8) else { throw Failure.badMagic }
        var offset = 4
        // The fixed header and the complete payload size are checked before
        // reading their respective arrays, including on truncated files.
        func word() -> UInt32 {
            defer { offset += 4 }
            return UInt32(bytes[offset]) | UInt32(bytes[offset+1]) << 8 |
                UInt32(bytes[offset+2]) << 16 | UInt32(bytes[offset+3]) << 24
        }
        let version = word()
        guard version == 1 else { throw Failure.unsupportedVersion(version) }
        let key = Array(region.rawValue.utf8)
        guard bytes[8..<24].elementsEqual(key + [UInt8](repeating: 0, count: 16 - key.count)) else {
            throw Failure.invalidHeader
        }
        offset = 24
        let x0 = Int32(bitPattern: word()), y0 = Int32(bitPattern: word())
        let x1 = Int32(bitPattern: word()), y1 = Int32(bitPattern: word())
        let count = Int(word()), n = Int(word())
        guard [x0, y0, x1, y1] == [region.lonMin, region.latMin, region.lonMax, region.latMax].map({ Int32(($0 * Self.scale).rounded()) }),
              (4...250_000).contains(count), (2...500_000).contains(n),
              bytes.count == 48 + 8 * count + 16 * n + 32 else { throw Failure.invalidHeader }
        let digest = GISPackLoader.sha256Bytes(bytes, count: bytes.count - 32)
        guard bytes.suffix(32).elementsEqual(digest) else { throw Failure.checksumMismatch }
        var points = [SIMD2<Int32>]()
        points.reserveCapacity(count)
        for _ in 0..<count {
            let x = Int32(bitPattern: word()), y = Int32(bitPattern: word())
            guard (x0...x1).contains(x), (y0...y1).contains(y) else { throw Failure.invalidPayload }
            if let last = points.last, x < last.x || (x == last.x && y <= last.y) {
                throw Failure.invalidPayload
            }
            points.append(SIMD2(x, y))
        }
        var rows = [[Int32]](repeating: [], count: Self.rowCount)
        var faces = [Face]()
        faces.reserveCapacity(n)
        var edges = [UInt64: Int]()
        var remaining = 2 * Int64(x1 - x0) * Int64(y1 - y0)
        var rowEntries = 0
        for i in 0..<n {
            let v = SIMD3(Int32(bitPattern: word()), Int32(bitPattern: word()), Int32(bitPattern: word()))
            let tag = word()
            guard v.x >= 0, v.x < v.y, v.x < v.z, v.y < count, v.z < count,
                  tag <= 2 || (100_000...999_999).contains(tag) else { throw Failure.invalidPayload }
            if let prior = faces.last?.vertices, (v.x, v.y, v.z) <= (prior.x, prior.y, prior.z) {
                throw Failure.invalidPayload
            }
            let a = points[Int(v.x)], b = points[Int(v.y)], c = points[Int(v.z)]
            let area = Self.area(a, b, c)
            guard area > 0, area <= remaining else { throw Failure.invalidPayload }
            remaining -= area
            var face = Face(vertices: v, tag: tag)
            for side in 0..<3 {
                let u = v[side], w = v[(side + 1) % 3]
                let pair = UInt64(min(u, w)) << 32 | UInt64(max(u, w))
                if let other = edges[pair] {
                    guard other >= 0, faces[other / 3].vertices[other % 3] == w else {
                        throw Failure.invalidPayload
                    }
                    face.neighbors[side] = Int32(other / 3)
                    faces[other / 3].neighbors[other % 3] = Int32(i)
                    edges[pair] = -1
                } else {
                    edges[pair] = i * 3 + side
                }
            }
            let lo = Self.row(min(a.y, b.y, c.y), region)
            let hi = Self.row(max(a.y, b.y, c.y), region)
            rowEntries += hi - lo + 1
            guard rowEntries <= 4_000_000 else { throw Failure.invalidPayload }
            for row in lo...hi { rows[row].append(Int32(i)) }
            faces.append(face)
        }
        guard remaining == 0 else { throw Failure.invalidPayload }
        for (pair, side) in edges where side >= 0 {
            let a = points[Int(pair >> 32)], b = points[Int(pair & 0xffff_ffff)]
            guard (a.x == b.x && (a.x == x0 || a.x == x1)) ||
                  (a.y == b.y && (a.y == y0 || a.y == y1)) else { throw Failure.invalidPayload }
        }
        self.region = region
        self.fingerprint = GISPackLoader.hexString(digest)
        self.points = points
        self.faces = faces
        self.rows = rows
    }

    /// Map-space geometry and hit testing must use the same projection. Keep
    /// the original integer vertices for classification at shared borders.
    public struct Projection: Sendable {
        public let atlas: VectorAtlas
        public let width: Double
        public let height: Double
        public let points: [SIMD2<Double>]

        public init?(atlas: VectorAtlas, width: Double, height: Double) {
            guard width.isFinite, height.isFinite, width >= 1, height >= 1 else { return nil }
            self.atlas = atlas
            self.width = width
            self.height = height
            self.points = atlas.points.map { p in
                let xy = HistoricalBasemaps.project(
                    lon: Double(p.x) / VectorAtlas.scale, lat: Double(p.y) / VectorAtlas.scale,
                    region: atlas.region, width: width, height: height
                )
                return SIMD2(xy.x, xy.y)
            }
        }

        public func faceIndex(x: Double, y: Double) -> Int? {
            guard x.isFinite, y.isFinite, (0...width).contains(x), (0...height).contains(y) else { return nil }
            let p = HistoricalBasemaps.unproject(x: x, y: y, region: atlas.region, width: width, height: height)
            // Projecting the frame edge and back may move it by a few ulps.
            let r = atlas.region
            guard p.lon >= r.lonMin - 1e-10, p.lon <= r.lonMax + 1e-10,
                  p.lat >= r.latMin - 1e-10, p.lat <= r.latMax + 1e-10 else { return nil }
            return atlas.faceIndex(lon: min(r.lonMax, max(r.lonMin, p.lon)),
                                   lat: min(r.latMax, max(r.latMin, p.lat)))
        }
    }
}

extension GISPackLoader {
    /// No legacy grid indices or nation masks are accepted here. A missing
    /// file is a normal fallback. A present but unusable file reports why.
    public static func loadVectorAtlas(in directory: URL, for scenario: HistoricalScenario) throws -> VectorAtlas? {
        guard scenario.region == .china || scenario.region == .huaxia,
              scenario.isOfficial, scenario.customHeightsBase64 == nil,
              scenario.customProvinceCells == nil, scenario.customOwnerGridBase64 == nil else { return nil }
        let url = directory.appendingPathComponent(scenario.region.rawValue + ".lgvt")
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize
        guard let size, size <= VectorAtlas.maxBytes else { throw ParseError.invalidHeader }
        return try VectorAtlas(data: Data(contentsOf: url, options: .mappedIfSafe), region: scenario.region)
    }
}
