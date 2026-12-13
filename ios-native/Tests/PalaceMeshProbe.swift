import Foundation

// Standalone: swiftc -O Render/{PalaceMesh,CulturalTowns,WaterfrontMesh}.swift Tests/PalaceMeshProbe.swift -o mesh-probe
@main enum PalaceMeshProbe {
    typealias Vertex = PalaceMesh.Vertex
    typealias Point = SIMD4<Float>

    // Exercise the same static buffers as MapRenderer. Medium towns share the
    // inner mesh with small towns, so only their outer wards cost extra bytes.
    static func main() {
        let bytesPerVertex = MemoryLayout<Vertex>.stride
        precondition(bytesPerVertex == 32)
        var buffers = 0, vertices = 0
        var previous: [String: Int] = [:]
        for detail in [false, true] {
            let before = vertices
            func check(_ name: String, _ mesh: [Vertex], _ copy: [Vertex], limit: Int,
                       extent: Float, radius: Float, rise: Float = 1, requireLight: Bool = true) {
                precondition(mesh.count.isMultiple(of: 3) && mesh.count > (previous[name] ?? 0), name)
                precondition(mesh.count / 3 <= limit, name)
                precondition(mesh.elementsEqual(copy) { $0.site == $1.site && $0.paint == $1.paint }, name)
                if requireLight { precondition(mesh.contains { $0.site.w > 0.4 }, name) }
                for v in mesh {
                    let p = v.site, c = v.paint
                    precondition(abs(p.x) <= extent && abs(p.y) <= extent && p.z >= 0 && p.z < 2, name)
                    precondition(p.w.isFinite && p.w >= 0 && c.x.isFinite && c.y.isFinite && c.z.isFinite && c.w.isFinite, name)
                    // A bound on projected depth for every view rotation, mirror
                    // and camera pitch, including the tallest town variation.
                    let r = hypot(hypot(p.x,p.y),p.z*rise)
                    precondition(r < radius && 0.45 - r*0.055 > 1.0 / 32.0 && 0.45 + r*0.055 < 1, name)
                }
                var collapsed = 0
                for i in stride(from: 0, to: mesh.count, by: 3) {
                    let a = mesh[i].site, u = mesh[i+1].site-a, v = mesh[i+2].site-a
                    let x = u.y*v.z-u.z*v.y, y = u.z*v.x-u.x*v.z, z = u.x*v.y-u.y*v.x
                    if abs(x)+abs(y)+abs(z) < 1e-8 { collapsed += 1 }
                }
                // The original palace roof ends use quads that taper to a point.
                precondition(collapsed <= (name == "palace" ? 244 : 0), name)
                if collapsed > 0 { print(name, "collapsed triangles", collapsed) }
                previous[name] = mesh.count
                buffers += 1
                vertices += mesh.count
            }

            let palace = PalaceMesh.make(detail: detail)
            check("palace", palace, PalaceMesh.make(detail: detail), limit: detail ? 16000 : 8000,
                  extent: PalaceMesh.extent, radius: 5.83)
            precondition(palace.contains { $0.site.z > 1.5 })
            var smallLayouts = Set<[UInt8]>(), mediumLayouts = Set<[UInt8]>()
            var maxSmall = 0, maxMedium = 0, maxWard = 0
            for style in 0...15 where style != 3 {
                func town() -> [Vertex] {
                    style < 3 ? PalaceMesh.town(variant: style, detail: detail)
                              : PalaceMesh.culturalTown(variant: style, detail: detail)
                }
                let inner = town()
                check("town \(style)", inner, town(), limit: detail ? 2500 : (style < 3 ? 500 : 600),
                      extent: 2.961, radius: 4.22, rise: 1.06)
                if style >= 4 {
                    precondition(!inner.contains { $0.site.y >= 2.52 && $0.site.z > 0.03 }, "blocked waterfront \(style)")
                }
                let ward = PalaceMesh.outerWard(variant: style, detail: detail)
                check("ward \(style)", ward, PalaceMesh.outerWard(variant: style, detail: detail),
                      limit: detail ? 1500 : 500, extent: 4.161, radius: 5.92, rise: 1.06, requireLight: false)
                for axis in 0...1 {
                    for sign in [-1 as Float,1] {
                        precondition(ward.contains { sign * $0.site[axis] > 2.96 && $0.site.z > 0.2 },
                                     "missing outer buildings \(style)")
                    }
                }
                let medium = PalaceMesh.mediumTown(variant: style, detail: detail)
                precondition(medium.elementsEqual(inner + ward) { $0.site == $1.site && $0.paint == $1.paint })
                precondition(medium.count / 3 <= (detail ? 4000 : 1100))
                precondition(smallLayouts.insert(layout(inner)).inserted, "duplicate town \(style)")
                precondition(mediumLayouts.insert(layout(medium)).inserted, "duplicate medium town \(style)")
                streets(inner, edge: 2.96)
                streets(medium, edge: 4.16)
                maxSmall = max(maxSmall, inner.count/3)
                maxWard = max(maxWard, ward.count/3)
                maxMedium = max(maxMedium, medium.count/3)
            }
            precondition(smallLayouts.count == 15 && mediumLayouts.count == 15)
            print("detail", detail, "distinct small/medium", smallLayouts.count, mediumLayouts.count,
                  "max triangles small/ward/medium", maxSmall, maxWard, maxMedium)

            for sea in [false, true] {
                let shore = PalaceMesh.waterfront(sea: sea, detail: detail)
                let name = sea ? "coast" : "river"
                check(name, shore, PalaceMesh.waterfront(sea: sea, detail: detail),
                      limit: detail ? 900 : 300, extent: sea ? 1.621 : 1.421, radius: 2.1)
                for v in shore {
                    let p = v.site
                    if sea {
                        precondition(p.y >= -1.501 && p.y <= 1.121)
                        // Only the piled pier and raised hoist may overhang water.
                        if p.y > 0 && abs(p.x) > 0.35 { precondition(p.z >= 0.44 && p.y <= 0.33) }
                    } else {
                        precondition(abs(p.x) <= 1.381 && p.y <= 0)
                    }
                }
                precondition(shore.contains { $0.site.y >= (sea ? 1.1 : -0.01) && $0.site.z <= 0.15 })
                print(name, "detail", detail, "triangles", shore.count/3)
            }
            print("detail", detail, "triangles", (vertices-before)/3, "bytes", (vertices-before)*bytesPerVertex)
        }
        let bytes = vertices * bytesPerVertex
        precondition(buffers == 66 && bytes <= 8 * 1024 * 1024)
        print("shared buffers", buffers, "triangles", vertices/3, "bytes", bytes)
    }

    // A coarse height map distinguishes actual structures independently of
    // colour, lamp settings, triangle ordering and duplicated vertices.
    static func layout(_ mesh: [Vertex]) -> [UInt8] {
        var heights = [UInt8](repeating: 0, count: 18*18)
        for v in mesh where v.site.z > 0.2 {
            let p = v.site
            let cell = Int(p.x*2+9) + 18*Int(p.y*2+9)
            heights[cell] = max(heights[cell], UInt8(p.z*10))
        }
        return heights
    }

    static func streets(_ mesh: [Vertex], edge: Float) {
        var pavement = [(Point,Point,Point)]()
        for i in stride(from: 0, to: mesh.count, by: 3) {
            let a = mesh[i].site, b = mesh[i+1].site, c = mesh[i+2].site
            if max(a.z,b.z,c.z) <= 0.03 {
                if mesh[i].paint.w == 1 { pavement.append((a,b,c)) }
                continue
            }
            if min(a.z,b.z,c.z) >= 0.48 { continue }
            let x = max(min(a.x,b.x,c.x), -max(a.x,b.x,c.x))
            let y = max(min(a.y,b.y,c.y), -max(a.y,b.y,c.y))
            precondition(x >= 0.195 && y >= 0.15, "blocked street")
            if max(a.y,b.y,c.y) > 1.98 && min(a.y,b.y,c.y) < 2.50 {
                precondition(x >= 0.27999, "blocked gate")
            }
        }
        // Check paving at the centre and both curbs, through the inner/outer
        // seam and all the way to each of the four edges.
        func paved(_ x: Float, _ y: Float) -> Bool {
            func side(_ a: Point, _ b: Point) -> Float {
                (b.x-a.x)*(y-a.y) - (b.y-a.y)*(x-a.x)
            }
            return pavement.contains { a,b,c in
                let u = side(a,b), v = side(b,c), w = side(c,a)
                return min(u,v,w) >= -0.00001 || max(u,v,w) <= 0.00001
            }
        }
        let samples = (-128...128).map { Float($0)*edge/128 } + [-2.96,2.96]
        for p in samples {
            for s in [-1 as Float,0,1] {
                precondition(paved(p,s*0.15) && paved(s*0.195,p), "missing paving on street")
            }
        }
    }
}
