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
                for angle in stride(from: 0, to: 360, by: 15) {
                    let a = Float(angle) * .pi / 180
                    let depth = 0.45 + ((p.x*sin(a)+p.y*cos(a))*0.616 + p.z*0.788)*0.055
                    precondition(depth > 0 && depth < 1)
                }
                if p.w > 0 { lamps += 1 }
                highest = max(highest,p.z)
            }
            precondition(lamps > 0 && highest > 1.5)
            print("detail",detail,"triangles",vertices.count/3,"bytes",vertices.count*32,"lamp vertices",lamps)
            last = vertices.count
        }
    }
}
