import Foundation

// swiftc -O Render/{PalaceMesh,WaterfrontMesh,ModernHarbourMesh}.swift Tests/ModernHarbourProbe.swift -o harbour-probe
@main enum ModernHarbourProbe {
    typealias V = PalaceMesh.Vertex

    static func main() {
        precondition(MemoryLayout<V>.stride == 32)
        var previousCount = 0, total = 0
        for detail in [false,true] {
            let art = ModernHarbourMesh.make(detail: detail)
            let old = PalaceMesh.waterfront(sea: true,detail: detail)
            let again = ModernHarbourMesh.make(detail: detail)
            if detail {
                for model in [art,old] {
                    for side: Float in [-1,1] {
                        let stairs = model.filter { abs($0.site.x - side*0.84) < 0.001 && $0.site.y > -0.21 }
                        let levels = Set(stairs.map { Int(($0.site.z * 1000).rounded()) })
                        precondition(levels.isSuperset(of: [21,49,77,105]))
                    }
                }
            }
            precondition(art.count > previousCount && art.count.isMultiple(of: 3))
            precondition(art.count / 3 <= (detail ? 900 : 300))
            precondition(art.elementsEqual(again) { $0.site == $1.site && $0.paint == $1.paint })
            precondition(!art.elementsEqual(old) { $0.site == $1.site && $0.paint == $1.paint })
            var maximum: Float = 0
            for vertex in art {
                let p = vertex.site, rgb = vertex.paint
                for i in 0..<4 {
                    precondition(p[i].isFinite && rgb[i].isFinite && (0...1).contains(rgb[i]))
                }
                precondition(p.z >= 0 && p.z < 2 && p.w >= 0 && rgb.w == 0)
                maximum = max(maximum,hypot(hypot(p.x,p.y),p.z))
                precondition(abs(p.x) <= 1.621 && p.y >= -1.451 && p.y <= 1.101)
                if p.y < -1.121 { precondition(abs(p.x) <= 0.231, "Outside inland approach") }
                if p.y > 0 && abs(p.x) > 0.35 {
                    precondition(p.z >= 0.44 && p.y <= 0.33, "Overhang beyond hoist envelope")
                }
            }
            precondition(maximum < 2.1)
            for i in stride(from: 0, to: art.count, by: 3) {
                let a = art[i].site, b = art[i+1].site, c = art[i+2].site
                let u = b-a, v = c-a
                let x = u.y*v.z-u.z*v.y, y = u.z*v.x-u.x*v.z, z = u.x*v.y-u.y*v.x
                precondition(abs(x)+abs(y)+abs(z) > 1e-8, "Degenerate triangle")
                // Test the whole face, including a crossbar whose endpoints
                // might both be clear of the public passage down the middle.
                if max(a.z,b.z,c.z) > 0.12 {
                    precondition(min(a.x,b.x,c.x) > 0.18 || max(a.x,b.x,c.x) < -0.18, "Blocked gangway")
                }
            }
            for sign in [-1 as Float,1] {
                precondition(art.contains { $0.site.x*sign > 0.22 && $0.site.y > 0.9 && $0.site.w > 0.8 })
            }
            // Both LODs retain the same dry approach, landing, warehouse
            // ridge and high gantry at the same end of the quay.
            precondition(art.contains { $0.site.y <= -1.44 && abs($0.site.x) <= 0.231 })
            precondition(art.contains { $0.site.y >= 1.1 && $0.site.z <= 0.15 })
            precondition(art.contains { $0.site.x < -1 && $0.site.y < -0.4 && $0.site.z > 0.50 })
            precondition(art.contains { $0.site.x > 0.7 && $0.site.y < 0 && $0.site.z > 1.35 })
            precondition(art.contains { $0.site.x > 0.7 && $0.site.y > 0.18 && $0.site.z > 0.5 })
            previousCount = art.count
            total += art.count * MemoryLayout<V>.stride
            print("detail",detail,"triangles",art.count/3,"radius",maximum,"lamp vertices",art.filter { $0.site.w > 0 }.count)
        }
        precondition(total <= 115_200)
        print("PASS modern harbour",total,"bytes")
    }
}
