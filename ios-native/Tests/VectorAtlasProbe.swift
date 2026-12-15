import Foundation
import LieguojiCore

/// Pass the output directory of asset-pipeline/bake-vector-atlas.py and ios-native/Resources.
/// This checks the offline substrate, independently of the simulator.
@main enum VectorAtlasProbe {
    static func main() throws {
        precondition((3...4).contains(CommandLine.arguments.count),
                     "VectorAtlasProbe <atlas-directory> <resources-directory> [audit.json]")
        let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let resources = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
        ContentPackRuntime.registerDirectory(resources.appendingPathComponent("ContentPacks"))
        let all = HistoricalScenarios.allScenarios
        var audit: [[String: Any]] = []
        for region in [HistoricalRegion.china, .huaxia] {
            let bytes = try Data(contentsOf: root.appendingPathComponent(region.rawValue + ".lgvt"))
            let key = region == .china ? "china_1931" : "sui_tang_618"
            let scenarios = all.filter { $0.region == region }
            guard let first = scenarios.first(where: { $0.id == key }),
                  let atlas = try GISPackLoader.loadVectorAtlas(in: root, for: first) else {
                throw GISPackLoader.ParseError.invalidHeader
            }
            var custom = first
            custom.customProvinceCells = [0, 1]
            let disabled = try GISPackLoader.loadVectorAtlas(in: root, for: custom)
            let absent = try GISPackLoader.loadVectorAtlas(in: root.appendingPathComponent("missing"), for: first)
            precondition(disabled == nil && absent == nil)
            let wrong: HistoricalRegion = region == .china ? .huaxia : .china
            precondition((try? VectorAtlas(data: bytes, region: wrong)) == nil)
            var corrupt = bytes
            corrupt[48] ^= 1
            precondition((try? VectorAtlas(data: corrupt, region: region)) == nil)
            precondition((try? VectorAtlas(data: bytes.dropLast(), region: region)) == nil)
            precondition(atlas.faceIndex(lon: .nan, lat: 32) == nil)
            precondition(atlas.faceIndex(lon: region.lonMin - 0.01, lat: 31) == nil)

            var links = 0
            for (i, face) in atlas.faces.enumerated() {
                for side in 0..<3 {
                    let peer = Int(face.neighbors[side])
                    if peer < 0 { continue }
                    let back = atlas.faces[peer]
                    precondition((0..<3).contains { s in
                        back.neighbors[s] == i && back.vertices[s] == face.vertices[(side+1)%3]
                            && back.vertices[(s+1)%3] == face.vertices[side]
                    })
                    links += 1
                }
            }
            precondition(links > 0)
            for y in 0...48 {
                for x in 0...80 {
                    let lon = region.lonMin + (region.lonMax - region.lonMin) * Double(x) / 80
                    let lat = region.latMin + (region.latMax - region.latMin) * Double(y) / 48
                    precondition(atlas.faceIndex(lon: lon, lat: lat) != nil)
                }
            }
            let pins: [(String, Double, Double, UInt32)] = [
                ("北京", 116.407, 39.904, 110000), ("上海", 121.474, 31.230, 310000),
                ("南京", 118.797, 32.06, 320100), ("西安", 108.94, 34.26, 610100),
                ("台北", 121.565, 25.034, 710000), ("海南", 109.7, 19.1, 2),
                ("九一八·香港", 114.17, 22.30, 810000), ("地名库·香港", 114.17, 22.32, 810000),
                ("维港西侧水面", 114.16, 22.31, 0), ("澳门", 113.544, 22.189, 820000),
                ("渤海", 119.8, 38.6, 0), ("台湾海峡", 119.5, 24.3, 0),
                ("太湖", 120.17, 31.2, 1)
            ]
            var failures = 0
            for (name, lon, lat, expected) in pins {
                guard let i = atlas.faceIndex(lon: lon, lat: lat) else {
                    fatalError("Missing triangle at \(name)")
                }
                let face = atlas.faces[i]
                let actual: UInt32 = !face.isLand ? (face.isLake ? 1 : 0) : (face.administrativeCode ?? 2)
                if expected == 2 ? !face.isLand : actual != expected {
                    failures += 1
                    print("Mismatch", region.rawValue, name, lon, lat, "expected", expected, "got", actual)
                }
            }
            print(region.rawValue, "points", atlas.points.count, "faces", atlas.faces.count,
                  "shared sides", links/2, "coverage", 81*49, "pins", pins.count - failures,
                  "of", pins.count, atlas.fingerprint)
            precondition(failures == 0)
            var dry = 0, count = 0
            for (w, h) in [(512.0, 288.0), (1180.0, 820.0)] {
                let view = VectorAtlas.Projection(atlas: atlas, width: w, height: h)!
                precondition(view.faceIndex(x: -.infinity, y: 0) == nil)
                precondition(view.faceIndex(x: 0, y: 0) == nil)
                for i in stride(from: 0, to: view.points.count, by: 199) {
                    let p = view.points[i], ll = atlas.points[i]
                    let hit = view.faceIndex(x: p.x, y: p.y)
                    precondition(hit != nil && hit == atlas.faceIndex(
                        lon: Double(ll.x) / VectorAtlas.scale, lat: Double(ll.y) / VectorAtlas.scale))
                }
                for sc in scenarios {
                    for nation in sc.nations {
                        let lon = nation.capitalLon, lat = nation.capitalLat
                        let expected = atlas.faceIndex(lon: lon, lat: lat)
                        let xy = HistoricalBasemaps.project(lon: lon, lat: lat, region: region, width: w, height: h)
                        precondition(view.faceIndex(x: xy.x, y: xy.y) == expected)
                        if w == 512 {
                            count += 1
                            let onLand = expected.map { atlas.faces[$0].isLand } ?? false
                            var record: [String: Any] = [
                                "region": region.rawValue, "scenario": sc.id, "title": sc.title,
                                "nation": nation.name, "city": nation.capitalName, "lon": lon, "lat": lat, "land": onLand
                            ]
                            if onLand {
                                dry += 1
                            } else {
                                print("Review", sc.id, nation.capitalName, lon, lat, expected == nil ? "outside" : "water")
                                // Inspect only. These are spatial constraints, not evidence of historical ownership.
                                let required: [String: UInt32] = ["厦门": 350200, "澳门": 820000, "香港": 810000]
                                let code = required[nation.capitalName]
                                let site = atlas.landSite(lon: lon, lat: lat) { _, face in
                                    code == nil || face.administrativeCode == code
                                }
                                if let site {
                                    precondition(atlas.faceIndex(lon: site.lon, lat: site.lat) == site.face)
                                    precondition(site.offsetKM <= 1 && atlas.faces[site.face].isLand)
                                    print("Candidate", nation.capitalName, site.lon, site.lat, site.offsetKM, "km")
                                    record["candidate"] = [site.lon, site.lat, site.offsetKM]
                                } else {
                                    print("No compatible shore within 1 km", nation.capitalName)
                                }
                            }
                            audit.append(record)
                        }
                    }
                }
            }
            print(region.rawValue, "scenarios", scenarios.count, "land capitals", dry, "of", count, "projection sizes 2")
        }
        if CommandLine.arguments.count == 4 {
            let json = try JSONSerialization.data(withJSONObject: audit, options: [.sortedKeys])
            try json.write(to: URL(fileURLWithPath: CommandLine.arguments[3]), options: .atomic)
        }
    }
}
