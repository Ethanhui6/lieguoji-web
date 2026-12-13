import Foundation

/// Compile with the SettlementArtProbe mesh sources and App/SettlementArchive.swift.
/// Run with the repository root to include the shipped, quantised inlay geometry.
@main enum TownDistrictProbe {
    typealias Vertex = PalaceMesh.Vertex
    typealias Point = SIMD2<Float>

    /// CPU reference for palaceVertex. Inspect every triangle, including the
    /// door lintels that are drawn from a different buffer than their houses.
    static func district(_ v: Vertex) -> Int {
        let p = v.site
        guard p.y < -0.20, abs(p.x) > 0.20 else { return 0 }
        if v.paint.w >= 0.5 && p.z >= 0.0065 && p.z <= 0.013 { return 0 }
        return p.x < 0 ? 1 : 2
    }

    static func check(_ vertices: [Vertex], name: String) {
        precondition(vertices.count > 0 && vertices.count.isMultiple(of: 3))
        var profiles = Set<[UInt8]>()
        for bits in 0...3 {
            var heights = [UInt8](repeating: 0, count: 32*32)
            var changed = 0
            for i in stride(from: 0, to: vertices.count, by: 3) {
                let part = district(vertices[i])
                for j in i...i+2 {
                    let vertex = vertices[j], site = vertex.site
                    precondition(district(vertex) == part, "Torn face \(name) \(i)")
                    let original = Point(site.x, site.y)
                    var p = original
                    if part & bits != 0 {
                        let side: Float = part == 1 ? -1 : 1
                        let center = Point(side*1.40, -1.40)
                        let local = original-center
                        p = center + Point(-side*local.y, side*local.x)
                        precondition(abs(p.x) > 0.195 && p.y < -0.15, "Road obstruction")
                        precondition(max(abs(p.x), abs(p.y)) < 2.72, "Exceeds shore clearance")
                        precondition(p.x * side > 0, "Changed block")
                        changed += 1
                    }
                    // Street ribbons, side lanes, gates and the approach to the quay.
                    if site.y >= 0 || abs(site.x) <= 0.195 || abs(site.y) <= 0.15 ||
                        (vertex.paint.w == 1 && [Float(0.007),0.009,0.011,0.012].contains(site.z)) {
                        precondition(p == original)
                    }
                    if site.z > 0.20 {
                        let cell = Int(p.x*5+16) + 32*Int(p.y*5+16)
                        heights[cell] = max(heights[cell], UInt8(site.z*20))
                    }
                }
            }
            precondition(bits == 0 ? changed == 0 : changed > vertices.count/8)
            precondition(profiles.insert(heights).inserted, "Duplicate rooflines \(name)")
        }
        print(name, vertices.count/3, "triangles,", profiles.count, "distinct roof plans")
    }

    static func main() throws {
        for shape in 0..<SettlementArt.count {
            for seed: UInt32 in [0, 1<<9, 2<<9, 3<<9, .max] {
                let selection = SettlementArt.townLayout(shape, variation: seed)
                precondition((1...4).contains(Int(selection)) && (shape == 0 || selection == 1))
            }
        }
        // Permanent IDs in the Sui/Tang tour: Wancheng/Tangzhou and Puzhou/Yanzhou.
        let selections = ["c-12", "c-23", "c-108", "c-126"].map { id in
            let seed = id.utf8.reduce(UInt32(2166136261)) { ($0 ^ UInt32($1)) &* 16777619 }
            return SettlementArt.townLayout(0, variation: seed)
        }
        precondition(Set(selections).count == 4)
        print("tour layouts", selections)
        for detailed in [false, true] {
            check(SettlementArt.mesh(0, detail: detailed), name: detailed ? "near" : "middle")
        }
        let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let catalog = root.appendingPathComponent("ios-native/Resources/Catalog/settlement-detail.json")
        let editions = try SettlementEdition.read(Data(contentsOf: catalog))
        guard let east = editions.first(where: { $0.parts.contains(where: { $0.shape == 0 }) }) else {
            preconditionFailure("Missing eastern inlays")
        }
        var bytes = Data()
        for key in east.pieces {
            let url = root.appendingPathComponent("asset-pipeline/settlement/v1/" + key + ".bin")
            bytes.append(try Data(contentsOf: url))
        }
        guard let trim = east.geometry(bytes, shape: 0) else { preconditionFailure("Invalid inlays") }
        trim.withUnsafeBytes { raw in
            let stride = MemoryLayout<Vertex>.stride
            check(Swift.stride(from: 0, to: raw.count, by: stride).map {
                raw.loadUnaligned(fromByteOffset: $0, as: Vertex.self)
            }, name: "inlays")
        }
    }
}
