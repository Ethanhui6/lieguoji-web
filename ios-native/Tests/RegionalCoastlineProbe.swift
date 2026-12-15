// Compile with LieguojiCore. Arguments: Resources directory and output JSON.
import Foundation
import LieguojiCore

@main enum RegionalCoastlineProbe {
    struct Site: Codable {
        let scenario, title, region, nation, city: String
        let capital: Bool
        let lon, lat, x, y: Double
        let surface: RegionalCoastline.Surface
    }
    static func main() throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let atlas = root.appendingPathComponent("HistoricalAtlas")
        ContentPackRuntime.registerDirectory(root.appendingPathComponent("ContentPacks"))
        let scenarios = HistoricalScenarios.allScenarios
        precondition(scenarios.count == 38 && scenarios.allSatisfy(\.usesRegionalCoastline))
        var custom = scenarios[0]
        custom.customHeightsBase64 = "AA=="
        precondition(!custom.usesRegionalCoastline)
        custom = scenarios[0]
        custom.isOfficial = false
        precondition(!custom.usesRegionalCoastline && RegionalProjection(region: .custom) == nil)
        var result: [Site] = []
        for region in HistoricalRegion.allCases where region != .custom {
            guard let coast = RegionalCoastline.load(region: region, atlas: atlas) else {
                fatalError("Invalid \(region) file")
            }
            let p = coast.projection
            let cases: [(Double, Double, RegionalCoastline.Surface)]
            switch region {
            case .japanDetail:
                cases = [(141.35, 43.06, .land), (135.76, 35.01, .land), (136.1, 35.25, .lake),
                         (138.09, 36.05, .lake), (138.37, 38.04, .land), (141, 35, .sea), (134.28, 34.5, .land)]
            case .world:
                cases = [(-157.86, 21.31, .land), (-73.98, 40.74, .land), (0, 0, .sea), (-20, -22.5, .sea)]
            case .europe:
                cases = [(-0.12, 51.51, .land), (14.2, 37.6, .land), (3, 56, .sea), (-19, 65, .land)]
            case .mediterranean:
                cases = [(12.5, 41.9, .land), (15, 34, .sea)]
            case .eastAsiaJapan:
                cases = [(-157.86, 21.31, .land), (202.14, 21.31, .land), (180, 33, .sea), (139.7, 35.7, .land)]
            case .huaxia, .china:
                cases = [(121, 24, .land), (109.7, 19.2, .land), (116.4, 39.9, .land), (123, 24, .sea)]
            case .custom: fatalError()
            }
            for (x, y, expected) in cases {
                precondition(coast.surface(lon: x, lat: y) == expected, "Check \(region) \(x) \(y)")
            }
            for u in 0...36 {
                for v in 0...18 {
                    let lon = p.west + (p.east - p.west) * (Double(u) / 36)
                    let lat = p.south + (p.north - p.south) * (Double(v) / 18)
                    guard let xy = p.project(lon: lon, lat: lat), let ll = p.unproject(xy),
                          (0...p.aspect).contains(xy.x), (0...1.0).contains(xy.y),
                          abs(p.longitude(ll.lon) - lon) < 0.00001, abs(ll.lat - lat) < 0.00001 else {
                        fatalError("Round trip \(region) \(lon) \(lat)")
                    }
                }
            }
            precondition(p.project(lon: .nan, lat: 0) == nil && p.unproject(SIMD2(-1, 2)) == nil)
            if region == .japanDetail {
                let url = atlas.appendingPathComponent("Coasts/japan_detail.lgc")
                var bytes = try Data(contentsOf: url)
                precondition(RegionalCoastline(region: .china, data: bytes) == nil)
                bytes[85] ^= 1
                precondition(RegionalCoastline(region: region, data: bytes) == nil)
                precondition(RegionalCoastline(region: region, data: bytes.prefix(79)) == nil)
            }
            let start = result.count
            for s in scenarios where s.region == region {
                for n in s.nations {
                    func sample(_ city: String, _ lon: Double, _ lat: Double, _ capital: Bool) {
                        guard let surface = coast.surface(lon: lon, lat: lat), let xy = p.project(lon: lon, lat: lat) else {
                            fatalError("Outside \(s.id) \(city) \(lon) \(lat)")
                        }
                        result.append(Site(scenario: s.id, title: s.title, region: region.rawValue, nation: n.name, city: city,
                                           capital: capital, lon: lon, lat: lat, x: xy.x, y: xy.y, surface: surface))
                    }
                    sample(n.capitalName, n.capitalLon, n.capitalLat, true)
                    for a in n.anchors { sample(a.provinceName, a.lon, a.lat, false) }
                }
            }
            let group = result.dropFirst(start), wet = group.filter { $0.surface != .land }
            print(region.rawValue, "sites", group.count, "capitals", group.filter(\.capital).count,
                  "wet", wet.count, "wet capitals", wet.filter(\.capital).count)
        }
        precondition(Set(result.map(\.scenario)).count == 38 && result.filter(\.capital).count == 537)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        try encoder.encode(result).write(to: URL(fileURLWithPath: CommandLine.arguments[2]), options: .atomic)
        print("PASS", result.count, "sites", 7 * 37 * 19, "round trips")
    }
}
