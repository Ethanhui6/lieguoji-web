import Foundation

/// Lazy, read-only atlas for inspection and labels. It never changes province
/// generation, names already saved in a world, or a scenario's political map.
public struct HistoricalGazetteer: Sendable {
    public enum Kind: UInt8, Sendable, CaseIterable {
        case city, administration, landform, lake, sea, strait, river, pass, port
    }

    public struct Place: Identifiable, Sendable {
        /// Natural Earth feature ID, leading stream segment, or Wikidata item.
        public let id: String
        public let name: String
        public let kind: Kind
        public let category: String
        /// A present-day orientation aid only. No historical ownership is inferred.
        public let modernRegion, countryCode: String
        public let lon, lat: Double
        public let rank: Int
        public let aliases: [String]
        /// Documented label window, not a claim of continuous operation.
        public let fromYear, throughYear: Int?
        fileprivate let lineage: EraCityNameResolver.CityLineage?
        fileprivate let index: Int

        /// Suppress period-specific gates when the year is missing or outside
        /// their documented window. Natural passes remain terrain references.
        public func isRelevant(in year: Int?) -> Bool {
            guard let year else { return fromYear == nil && throughYear == nil }
            return (fromYear ?? Int.min) <= year && year <= (throughYear ?? Int.max)
        }

        /// The game's era label. Historical names share the modern reference
        /// point and are never counted as separate settlements.
        public func name(in year: Int) -> String {
            lineage?.spans.first { $0.fromYear <= year && year <= $0.toYear }?.name ?? name
        }
    }

    public struct Hit: Sendable {
        public let place: Place
        /// Distance to a point, river segment, or generalized label area.
        /// An enclosing area has distance zero. This is not a navigation metric.
        public let distanceKm: Double
    }

    /// First access reads the bundled index. Invoke on a background task.
    public static let shared = load(atlas: Bundle.main.url(forResource: "HistoricalAtlas", withExtension: nil))
    public let places: [Place]
    private let shapes: [[[SIMD2<Double>]]]
    private let bands: [[Int]]

    public static func load(atlas: URL?) -> HistoricalGazetteer? {
        guard let url = atlas?.appendingPathComponent("Gazetteer/places.lgp"),
              let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              (40...8_000_000).contains(size),
              let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return nil }
        return Self(data: data)
    }

    /// Geographic paths in (longitude, latitude) order. Disconnected river
    /// sections and separate rings must never be joined by the renderer.
    public func paths(for place: Place) -> [[SIMD2<Double>]] {
        guard places.indices.contains(place.index), places[place.index].id == place.id else { return [] }
        return shapes[place.index]
    }

    /// Exact, then prefix, then substring. Include same-name places in different
    /// countries. An alternate name can match its place only once.
    public func search(_ query: String, limit: Int = 12) -> [Place] {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard limit > 0, !text.isEmpty else { return [] }
        var buckets = [[Int]](repeating: [], count: 4)
        for place in places {
            var priority = 4
            func score(_ name: String, alias: Bool) {
                let value = name.lowercased()
                if value == text { priority = min(priority, alias ? 1 : 0) }
                else if value.hasPrefix(text) { priority = min(priority, 2) }
                else if value.contains(text) { priority = min(priority, 3) }
            }
            score(place.name, alias: false)
            for name in place.aliases where priority > 1 { score(name, alias: true) }
            if priority < 4, buckets[priority].count < limit { buckets[priority].append(place.index) }
            if buckets[0].count == limit { break }
        }
        return buckets.joined().prefix(limit).map { places[$0] }
    }

    public func nearby(lon: Double, lat: Double, withinKm: Double = 80,
                       kinds: Set<Kind>? = nil, limit: Int = 6) -> [Hit] {
        guard lon.isFinite, (-90...90).contains(lat), withinKm.isFinite, withinKm >= 0,
              limit > 0, kinds?.isEmpty != true else { return [] }
        let x = Self.longitude(lon)
        let span = min(180, withinKm / 110)
        let range = Self.band(lat - span)...Self.band(lat + span)
        var seen = Set<Int>()
        var result = [Hit]()
        for band in range {
            for i in bands[band] where seen.insert(i).inserted {
                let place = places[i]
                guard kinds?.contains(place.kind) != false else { continue }
                let km = distance(from: SIMD2(x, lat), to: place)
                if km <= withinKm { result.append(Hit(place: place, distanceKm: km)) }
            }
        }
        result.sort {
            if $0.distanceKm != $1.distanceKm { return $0.distanceKm < $1.distanceKm }
            return $0.place.index < $1.place.index
        }
        return Array(result.prefix(limit))
    }

    private static func band(_ lat: Double) -> Int { max(0, min(179, Int(floor(lat + 90)))) }
    private static func longitude(_ lon: Double) -> Double {
        let x = lon.truncatingRemainder(dividingBy: 360)
        return x > 180 ? x - 360 : (x < -180 ? x + 360 : x)
    }

    private func distance(from p: SIMD2<Double>, to place: Place) -> Double {
        let rad = Double.pi / 180
        let cosLat = cos(p.y * rad)
        let paths = shapes[place.index]
        if paths.isEmpty {
            let dx = sin(Self.longitude(place.lon - p.x) * rad / 2)
            let dy = sin((place.lat - p.y) * rad / 2)
            let h = dy * dy + cosLat * cos(place.lat * rad) * dx * dx
            return 12_742 * asin(sqrt(min(1, max(0, h))))
        }
        // Measure each segment in the local tangent plane, wrapping its origin
        // as a unit so a query on the opposite hemisphere cannot cut the line.
        var minimum = Double.infinity
        var inside = false
        for path in paths {
            var a = path[0]
            for b in path.dropFirst() {
                if place.kind != .river, (a.y > p.y) != (b.y > p.y),
                   p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x {
                    inside.toggle()
                }
                let x = Self.longitude(a.x - p.x) * cosLat, y = a.y - p.y
                let dx = (b.x - a.x) * cosLat, dy = b.y - a.y
                let d2 = dx * dx + dy * dy
                let t = d2 > 0 ? min(1, max(0, -(x * dx + y * dy) / d2)) : 0
                let u = x + t * dx, v = y + t * dy
                minimum = min(minimum, u * u + v * v)
                a = b
            }
        }
        return inside ? 0 : sqrt(minimum) * rad * 6_371
    }

    private static let names = Dictionary(uniqueKeysWithValues: EraCityNameResolver.allLineages.map { ($0.modernName, $0) })
    private static func lineage(for name: String, code: String) -> EraCityNameResolver.CityLineage? {
        // The source includes three Londons and both Taiyuan and Thái Nguyên.
        if name == "伦敦" && code != "GB" || name == "太原" && code != "CN" { return nil }
        if name == "胡志明" && code == "VN" { return names["胡志明市"] }
        if name == "海参崴" && code == "RU" { return names["符拉迪沃斯托克"] }
        return names[name]
    }

    /// Only the bundled LGP1 is read. Bad or mismatched input must leave the
    /// legacy names and saved worlds available, with no partial index.
    init?(data: Data) {
        guard (40...8_000_000).contains(data.count) else { return nil }
        let bytes = [UInt8](data)
        let end = bytes.count - 32
        guard bytes.prefix(4).elementsEqual("LGP1".utf8),
              bytes[end...].elementsEqual(GISPackLoader.sha256Bytes(bytes, count: end)) else { return nil }
        func u16(_ i: Int) -> Int { Int(bytes[i]) | Int(bytes[i + 1]) << 8 }
        func u32(_ i: Int) -> UInt32 { UInt32(u16(i)) | UInt32(u16(i + 2)) << 16 }
        func point(_ i: Int) -> SIMD2<Double>? {
            let x = Double(Int32(bitPattern: u32(i))) / 100_000
            let y = Double(Int32(bitPattern: u32(i + 4))) / 100_000
            guard (-180...180).contains(x), (-90...90).contains(y) else { return nil }
            return SIMD2(x, y)
        }
        let count = Int(u32(4))
        guard (1...50_000).contains(count) else { return nil }
        var entries = [Place](), paths = [[[SIMD2<Double>]]]()
        entries.reserveCapacity(count)
        paths.reserveCapacity(count)
        var bands = [[Int]](repeating: [], count: 180)
        var ids = Set<UInt32>()
        var i = 8
        for index in 0..<count {
            guard i + 18 <= end, let pt = point(i + 4), let kind = Kind(rawValue: bytes[i + 13]) else { return nil }
            let key = u32(i), rank = Int(bytes[i + 12]), length = u16(i + 14), pathCount = u16(i + 16)
            i += 18
            let isWikidata = key & 0x8000_0000 != 0
            var fromYear: Int?, throughYear: Int?
            if isWikidata {
                guard i + 4 <= end, kind == .pass, key != 0x8000_0000, pathCount == 0 else { return nil }
                let first = Int(Int16(bitPattern: UInt16(u16(i))))
                let last = Int(Int16(bitPattern: UInt16(u16(i + 2))))
                guard first == 0 || last == 0 || first <= last else { return nil }
                fromYear = first == 0 ? nil : first
                throughYear = last == 0 ? nil : last
                i += 4
            }
            guard key > 0, ids.insert(key).inserted, rank <= 15, i + length <= end,
                  pathCount <= 512, length <= 4096,
                  let text = String(bytes: bytes[i..<(i + length)], encoding: .utf8) else { return nil }
            i += length
            let fields = text.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard fields.count >= 4, !fields[0].isEmpty, !fields[1].isEmpty else { return nil }
            let name = fields[0], code = fields[3]
            let lineage = kind == .city ? Self.lineage(for: name, code: code) : nil
            var aliases = Array(fields.dropFirst(4))
            for alias in lineage?.allDistinctNames ?? [] where alias != name && !aliases.contains(alias) {
                aliases.append(alias)
            }
            let id = isWikidata ? "wd:Q\(key & 0x7fff_ffff)" : (kind == .river ? "river:\(key)" : "ne:\(key)")
            entries.append(Place(id: id, name: name, kind: kind, category: fields[1], modernRegion: fields[2],
                                 countryCode: code, lon: pt.x, lat: pt.y, rank: rank, aliases: aliases,
                                 fromYear: fromYear, throughYear: throughYear, lineage: lineage, index: index))
            var geometry = [[SIMD2<Double>]]()
            var low = pt.y, high = pt.y
            for _ in 0..<pathCount {
                guard i + 2 <= end else { return nil }
                let size = u16(i)
                i += 2
                guard size >= 2, i + size * 8 <= end else { return nil }
                var path = [SIMD2<Double>]()
                path.reserveCapacity(size)
                for _ in 0..<size {
                    guard let coord = point(i) else { return nil }
                    if let last = path.last, abs(last.x - coord.x) > 180 { return nil }
                    path.append(coord)
                    low = min(low, coord.y)
                    high = max(high, coord.y)
                    i += 8
                }
                guard kind == .river || (size >= 4 && path.first == path.last) else { return nil }
                geometry.append(path)
            }
            paths.append(geometry)
            for band in Self.band(low)...Self.band(high) { bands[band].append(index) }
        }
        guard i == end else { return nil }
        places = entries
        shapes = paths
        self.bands = bands
    }
}
