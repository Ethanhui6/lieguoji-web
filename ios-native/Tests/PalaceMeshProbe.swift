import Foundation

@main enum PalaceMeshProbe {
    static func main() {
        var last = 0
        for detail in [false, true] {
            let vertices = PalaceMesh.make(detail: detail)
            let copy = PalaceMesh.make(detail: detail)
            precondition(MemoryLayout<PalaceMesh.Vertex>.stride == 32)
            precondition(vertices.count % 3 == 0 && vertices.count > last && vertices.count == copy.count)
            var lamps = 0, highest: Float = 0
            for (v, other) in zip(vertices, copy) {
                precondition(v.site == other.site && v.paint == other.paint)
                let p = v.site
                precondition(abs(p.x) <= PalaceMesh.extent && abs(p.y) <= PalaceMesh.extent && p.z >= 0 && p.z < 2)
                precondition(p.x*p.x + p.y*p.y + p.z*p.z < 5.83 * 5.83)
                for angle in stride(from: 0, to: 360, by: 15) {
                    let a = Float(angle) * .pi / 180
                    let depth = 0.45 + ((p.x*sin(a)+p.y*cos(a))*0.616 + p.z*0.788)*0.055
                    precondition(depth > 1.0 / 32.0 && depth < 1)
                }
                if p.w > 0 { lamps += 1 }
                highest = max(highest,p.z)
            }
            precondition(lamps > 0 && highest > 1.5)
            print("detail",detail,"triangles",vertices.count/3,"bytes",vertices.count*32,"lamp vertices",lamps)
            last = vertices.count
        }
        // Both detail levels must fit the same coastal plot and leave a path through the gate.
        var nearCounts = Set<Int>()
        for kind in 0...2 {
            var previous = 0
            for detailed in [false, true] {
                let town = PalaceMesh.town(variant: kind, detail: detailed)
                let other = PalaceMesh.town(variant: kind, detail: detailed)
                precondition(town.count > previous && town.count.isMultiple(of: 3))
                precondition(town.count <= 3 * (detailed ? 2500 : 500))
                precondition(town.contains { $0.site.w > 0.4 })
                precondition(town.elementsEqual(other) { $0.site == $1.site && $0.paint == $1.paint })
                for vertex in town {
                    let p = vertex.site
                    precondition(abs(p.x) <= 2.961 && abs(p.y) <= 2.961 && p.z >= 0 && p.z < 2)
                    let r = sqrt(p.x*p.x + p.y*p.y + p.z*p.z)
                    precondition(r < 4.22 && 0.45 - r*0.055 > 1.0 / 32.0 && 0.45 + r*0.055 < 1)
                }
                for i in stride(from: 0, to: town.count, by: 3) {
                    let points = town[i..<(i+3)].map(\.site)
                    let blocksGate = points.contains { $0.z > 0.03 } && points.contains { $0.z < 0.48 }
                        && points.contains { $0.y > 1.98 } && points.contains { $0.y < 2.50 }
                        && points.contains { $0.x > -0.27999 } && points.contains { $0.x < 0.27999 }
                    precondition(!blocksGate)
                }
                previous = town.count
                if detailed { nearCounts.insert(previous) }
                print("town", kind, "detail", detailed, "triangles", town.count / 3)
            }
        }
        precondition(nearCounts.count == 3)
    }
}
