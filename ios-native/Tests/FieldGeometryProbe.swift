import Foundation

/// Standalone CPU check. Do not confuse cold atlas generation with frame time.
@main struct FieldGeometryProbe {
    private static func rawAtlas() -> [PalaceMesh.Vertex] {
        var raw = [PalaceMesh.Vertex]()
        raw.reserveCapacity(393_216)
        for key in FieldMiniatures.catalog { raw.append(contentsOf: FieldMiniatures.mesh(key)) }
        return raw
    }

    private static func checkRoundTrip(_ atlas: FieldGeometry) {
        let keys = FieldMiniatures.catalog
        precondition(keys.count == 225 && atlas.ranges.count == keys.count)
        var cursor = 0
        var firstSeen = 0
        for key in keys {
            guard let range = atlas.ranges[key] else { preconditionFailure("Missing \(key.name)") }
            let original = FieldMiniatures.mesh(key)
            precondition(range.lowerBound == cursor && !range.isEmpty && range.count % 3 == 0)
            precondition(range.count == original.count && range.upperBound <= atlas.indices.count)
            let restored = atlas.indices[range].map { index -> PalaceMesh.Vertex in
                let offset = Int(index)
                precondition(offset < atlas.vertices.count && offset <= firstSeen)
                if offset == firstSeen { firstSeen += 1 }
                return atlas.vertices[offset]
            }
            let exact = original.withUnsafeBytes { a in restored.withUnsafeBytes { b in a.elementsEqual(b) } }
            precondition(exact, "Vertex bits or triangle order changed in \(key.name)")
            cursor = range.upperBound
        }
        precondition(firstSeen == atlas.vertices.count && cursor == atlas.indices.count)
    }

    static func main() {
        let atlas = FieldGeometry()
        checkRoundTrip(atlas)
        let raw = atlas.indices.count * MemoryLayout<PalaceMesh.Vertex>.stride
        let vertexBytes = atlas.vertices.count * MemoryLayout<PalaceMesh.Vertex>.stride
        let indexBytes = atlas.indices.count * MemoryLayout<UInt32>.stride
        let indexed = vertexBytes + indexBytes
        precondition(raw <= 12 * 1024 * 1024 && indexed < raw)
        print("Bitwise restored",atlas.ranges.count,"meshes, vertices",atlas.vertices.count,"indices",atlas.indices.count)
        print("Bytes raw",raw,"vertices",vertexBytes,"indices",indexBytes,"total",indexed,"saved",raw-indexed)

        var flat = [Double](), compressed = [Double]()
        func sample<T>(_ build: () -> T, _ verify: (T) -> Void) -> Double {
            let start = DispatchTime.now().uptimeNanoseconds
            let result = build()
            let elapsed = DispatchTime.now().uptimeNanoseconds - start
            verify(result)
            return Double(elapsed)/1_000_000
        }
        func measureRaw() {
            flat.append(sample(rawAtlas) { precondition($0.count == atlas.indices.count) })
        }
        func measureIndexed() {
            compressed.append(sample(FieldGeometry.init) {
                precondition($0.indices == atlas.indices && $0.ranges == atlas.ranges)
            })
        }
        for i in 0..<11 {
            if i % 2 == 0 { measureRaw(); measureIndexed() }
            else { measureIndexed(); measureRaw() }
        }
        print("Median of 11 alternating atlas builds, ms raw",flat.sorted()[5],"indexed",compressed.sorted()[5])
    }
}
