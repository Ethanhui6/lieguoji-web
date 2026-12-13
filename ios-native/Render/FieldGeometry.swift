/// Shared field mesh. Ranges address UInt32 indices, in elements rather than
/// bytes. Triangle order and each original vertex's paint and lamp are retained.
struct FieldGeometry {
    let vertices: [PalaceMesh.Vertex]
    let indices: [UInt32]
    let ranges: [FieldMiniatures.Key: Range<Int>]

    // Compare bit patterns so even signed zero and material flags survive.
    private struct Bits: Equatable {
        let site, paint: SIMD4<UInt32>
        init(_ vertex: PalaceMesh.Vertex) {
            site = unsafeBitCast(vertex.site, to: SIMD4<UInt32>.self)
            paint = unsafeBitCast(vertex.paint, to: SIMD4<UInt32>.self)
        }
        // Fixed buckets keep the one-off lookup table smaller than a second
        // copy of the mesh. Collisions always compare all eight original lanes.
        var bucket: Int {
            let xyz = site &* SIMD4<UInt32>(0x9e3779b1,0x85ebca77,0xc2b2ae3d,0x27d4eb2f)
            let rgba = paint &* SIMD4<UInt32>(0x165667b1,0x7feb352d,0x846ca68b,0x51ed270b)
            let mix = xyz ^ rgba
            let h = (mix.x &+ mix.y) ^ (mix.z &+ mix.w)
            let bits = (h ^ (h >> 16)) &* 0x7feb352d
            return Int(bits >> 16)
        }
    }

    init() {
        let catalog = FieldMiniatures.catalog
        var heads = [UInt32](repeating: .max, count: 1 << 16)
        var next = [UInt32]()
        next.reserveCapacity(32_768)
        var vertices = [PalaceMesh.Vertex]()
        var indices = [UInt32]()
        var ranges = [FieldMiniatures.Key: Range<Int>](minimumCapacity: catalog.count)
        vertices.reserveCapacity(32_768)
        indices.reserveCapacity(393_216)
        for key in catalog {
            let begin = indices.count
            for vertex in FieldMiniatures.mesh(key) {
                let bits = Bits(vertex)
                let bucket = bits.bucket
                var index = heads[bucket]
                while index != .max && Bits(vertices[Int(index)]) != bits {
                    index = next[Int(index)]
                }
                if index == .max {
                    index = UInt32(vertices.count)
                    next.append(heads[bucket])
                    heads[bucket] = index
                    vertices.append(vertex)
                }
                indices.append(index)
            }
            ranges[key] = begin..<indices.count
        }
        self.vertices = vertices
        self.indices = indices
        self.ranges = ranges
    }
}
