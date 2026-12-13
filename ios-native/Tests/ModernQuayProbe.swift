import Foundation

// swiftc Render/{PalaceMesh,ModernHarbourMesh,ModernHarbours}.swift Tests/ModernQuayProbe.swift -o modern-quay
@main enum ModernQuayProbe {
    typealias Vertex = PalaceMesh.Vertex

    static func main() {
        var total = 0
        for detail in [false,true] {
            var profiles = Set<[UInt8]>()
            for kind in 0..<4 {
                let mesh = PalaceMesh.modernQuay(kind: kind, detail: detail)
                let again = PalaceMesh.modernQuay(kind: kind, detail: detail)
                precondition(mesh.elementsEqual(again) { $0.site == $1.site && $0.paint == $1.paint })
                precondition(!mesh.isEmpty && mesh.count.isMultiple(of: 3))
                precondition(mesh.count / 3 <= (detail ? 900 : 300))
                precondition(mesh.contains { $0.site.w > 0.4 })
                if detail {
                    precondition(mesh.count > PalaceMesh.modernQuay(kind: kind, detail: false).count)
                }
                checkFaces(mesh, sea: kind < 2)
                // Coarse shape, independent of material or vertex ordering.
                var profile = [UInt8](repeating: 0, count: 16)
                for v in mesh {
                    let bin = Int(v.site.x * 4 + 8)
                    profile[bin] = max(profile[bin], UInt8(v.site.z * 10))
                }
                precondition(profiles.insert(profile).inserted, "duplicate harbour silhouette")
                func has(_ x: ClosedRange<Float>, _ y: ClosedRange<Float>, _ height: Float) -> Bool {
                    mesh.contains { x.contains($0.site.x) && y.contains($0.site.y) && $0.site.z >= height }
                }
                // The same major landmarks must survive both detail levels.
                switch kind {
                case 0: // overhanging gantry, dry warehouse
                    precondition(has(0.7...1.2,0.18...0.33,0.85) && has(-1.6 ... -0.3,-1 ... -0.3,0.5))
                case 1: // lantern and both roof ridges
                    precondition(has(1...1.2,-0.5 ... -0.3,1.59))
                    precondition(has(-1.3 ... -1.2,-0.4...0,0.77) && has(-0.7 ... -0.5,-0.4...0,0.77))
                case 2: // tip of the derrick and twin silo roofs
                    precondition(has(0.25...0.4,-0.15...0,1.32))
                    precondition(has(-1.1 ... -1,-1.1 ... -1,0.98) && has(-0.6 ... -0.5,-1.1 ... -1,0.98))
                default: // canopy and two trees
                    precondition(has(-1.35 ... -1,-1 ... -0.9,0.8))
                    precondition(has(0.45...0.55,-1 ... -0.9,0.78) && has(1...1.1,-1.1 ... -1,0.97))
                }
                total += mesh.count * MemoryLayout<Vertex>.stride
                print("quay", kind, "detail", detail, "triangles", mesh.count/3)
            }
        }
        precondition(total <= 4 * 115_200)
        print("PASS modern quays", total, "bytes")
    }

    static func checkFaces(_ mesh: [Vertex], sea: Bool) {
        for v in mesh {
            let p = v.site
            for i in 0..<4 {
                precondition(p[i].isFinite && v.paint[i].isFinite && (0...1).contains(v.paint[i]))
            }
            precondition(p.z >= 0 && p.z < 2 && p.w >= 0 && hypot(hypot(p.x,p.y),p.z) < 2.1)
            precondition(abs(p.x) <= (sea ? 1.621 : 1.381) && p.y >= -1.451)
            if sea {
                precondition(p.y <= 1.101)
                if p.y < -1.121 { precondition(abs(p.x) <= 0.231) }
                if p.y > 0 && abs(p.x) >= 0.35 { precondition(p.y <= 0.33 && p.z >= 0.44) }
            } else { precondition(p.y <= 0, "river channel obstructed") }
        }
        precondition(mesh.contains { $0.site.y >= (sea ? 1.099 : -0.001) && $0.site.z <= 0.15 })
        for i in stride(from: 0, to: mesh.count, by: 3) {
            let a = mesh[i].site, b = mesh[i+1].site, c = mesh[i+2].site
            let u = b-a, v = c-a
            let x = u.y*v.z-u.z*v.y, y = u.z*v.x-u.x*v.z, z = u.x*v.y-u.y*v.x
            precondition(abs(x)+abs(y)+abs(z) > 1e-8, "degenerate triangle")
            if max(a.z,b.z,c.z) > 0.15 {
                precondition(min(a.x,b.x,c.x) > 0.18 || max(a.x,b.x,c.x) < -0.18, "lane obstructed")
            }
        }
    }
}
