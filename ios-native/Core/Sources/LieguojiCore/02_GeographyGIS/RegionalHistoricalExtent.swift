import Foundation

/// Additional land in the regional frame has no corresponding cell in the
/// earlier raster. Only consult an exact-year source for that uncovered area.
struct RegionalHistoricalExtent {
    private struct Record: Decodable {
        let schema: Int
        let scenario, region: String
        let year: Int
        let polygons: [Shape]
        struct Shape: Decodable {
            let nation: String
            let rings: [[[Double]]]
        }
    }

    private struct Polygon {
        let owner: Int8
        let rings: [[SIMD2<Double>]]
        let west, east, south, north: Double

        init?(_ shape: Record.Shape, owner: Int8, frame: RegionalProjection) {
            guard !shape.rings.isEmpty else { return nil }
            var parts = [[SIMD2<Double>]]()
            for ring in shape.rings {
                guard ring.count >= 4, ring.first == ring.last else { return nil }
                var line = [SIMD2<Double>]()
                for point in ring {
                    guard point.count == 2, (frame.west...frame.east).contains(point[0]),
                          (frame.south...frame.north).contains(point[1]) else { return nil }
                    line.append(SIMD2(point[0], point[1]))
                }
                parts.append(line)
            }
            let xs = parts[0].map(\.x), ys = parts[0].map(\.y)
            self.owner = owner
            self.rings = parts
            west = xs.min()!
            east = xs.max()!
            south = ys.min()!
            north = ys.max()!
        }

        func contains(_ x: Double, _ y: Double) -> Bool {
            guard west <= x, x <= east, south <= y, y <= north else { return false }
            for (index, ring) in rings.enumerated() {
                var inside = false
                for i in 1..<ring.count {
                    let a = ring[i - 1], b = ring[i]
                    if (a.y > y) != (b.y > y), x < a.x + (y - a.y) * (b.x - a.x) / (b.y - a.y) {
                        inside.toggle()
                    }
                }
                if index == 0 ? !inside : inside { return false }
            }
            return true
        }
    }

    private let polygons: [Polygon]
    private let region: HistoricalRegion

    init?(_ scenario: HistoricalScenario, atlas: URL) {
        guard scenario.usesRegionalCoastline, scenario.id == "ww1_1914",
              scenario.year == 1914, scenario.region == .europe,
              let frame = RegionalProjection(region: scenario.region) else { return nil }
        func layer(_ file: String) -> [Polygon]? {
            let url = atlas.appendingPathComponent("History/" + file)
            guard let bytes = try? Data(contentsOf: url), bytes.count < 2_000_000,
                  let record = try? JSONDecoder().decode(Record.self, from: bytes),
                  record.schema == 1, record.scenario == scenario.id, record.year == scenario.year,
                  record.region == scenario.region.rawValue, !record.polygons.isEmpty else { return nil }
            var shapes = [Polygon]()
            for shape in record.polygons {
                guard let i = scenario.nations.firstIndex(where: { $0.id == shape.nation }),
                      let n = Int8(exactly: i), let polygon = Polygon(shape, owner: n, frame: frame) else { return nil }
                shapes.append(polygon)
            }
            return shapes
        }
        guard let base = layer("1914.json") else { return nil }
        // Preserve the verified base in installations without the supplement.
        polygons = base + (layer("1914_additions.json") ?? [])
        region = scenario.region
    }

    // Only the 2025 scenario merged the two Koreas under Seoul. The northern
    // area has no faction in this roster. Keep it outside playable territory.
    static func excludeDPRK(_ scenario: HistoricalScenario, atlas: URL, projection: RegionalProjection,
                            document: TerrainDocument, owners: inout [Int8]) {
        guard scenario.id == "modern_2025", scenario.usesRegionalCoastline,
              scenario.year == 2025, scenario.region == .world,
              !scenario.nations.contains(where: { $0.id == "north_korea" }),
              let south = scenario.nations.firstIndex(where: { $0.id == "south_korea" }),
              let bytes = try? Data(contentsOf: atlas.appendingPathComponent("History/2010_dprk.json")),
              bytes.count < 100_000, let record = try? JSONDecoder().decode(Record.self, from: bytes),
              record.schema == 1, record.scenario == scenario.id, record.year == 2010,
              record.region == scenario.region.rawValue, !record.polygons.isEmpty,
              record.polygons.allSatisfy({ $0.nation == "north_korea" }) else { return }
        let shapes = record.polygons.compactMap { Polygon($0, owner: -2, frame: projection) }
        guard shapes.count == record.polygons.count else { return }
        for (i, pt) in document.points.enumerated() where Int(owners[i]) == south {
            guard let ll = projection.coordinates(x: pt.0, y: pt.1, width: document.width, height: document.height),
                  shapes.contains(where: { $0.contains(ll.lon, ll.lat) }) else { continue }
            owners[i] = -2
        }
    }

    func owner(lon: Double, lat: Double) -> Int8? {
        guard !(region.lonMin...region.lonMax).contains(lon) || !(region.latMin...region.latMax).contains(lat)
            else { return nil }
        var result: Int8?
        for polygon in polygons where polygon.contains(lon, lat) {
            if let result, result != polygon.owner { return nil }
            result = polygon.owner
        }
        return result
    }
}
