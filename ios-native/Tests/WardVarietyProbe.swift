import Foundation

/// Standalone with Render/PalaceMesh.swift and Render/CulturalTowns.swift.
@main enum WardVarietyProbe {
    typealias Vertex = PalaceMesh.Vertex
    typealias Point = SIMD4<Float>

    /// Coarse elevations ignore paint, lamps and triangle ordering. Reject a
    /// second district if it is just a turn or reflection of the first one.
    static func profile(_ mesh: [Vertex], transform: Int = 0) -> [UInt8] {
        var heights = [UInt8](repeating: 0, count: 18*18)
        for v in mesh where v.site.z > 0.2 {
            let p = v.site
            let x = (transform & 1 == 0 ? p.x : p.y) * (transform & 2 == 0 ? 1 : -1)
            let y = (transform & 1 == 0 ? p.y : p.x) * (transform & 4 == 0 ? 1 : -1)
            let i = Int(x*2+9) + 18*Int(y*2+9)
            heights[i] = max(heights[i],UInt8(p.z*10))
        }
        return heights
    }

    static func check(_ ward: [Vertex], _ style: Int) {
        var paving = [(Point, Point, Point)]()
        for v in ward {
            let p = v.site, q = v.paint
            precondition(max(abs(p.x),abs(p.y)) <= 4.161 && p.z >= 0 && p.z < 1, "extent \(style)")
            precondition(p.w.isFinite && p.w >= 0 && q.x.isFinite && q.y.isFinite && q.z.isFinite && q.w.isFinite)
        }
        for i in stride(from: 0, to: ward.count, by: 3) {
            let a = ward[i].site, b = ward[i+1].site, c = ward[i+2].site
            let u = b-a, v = c-a
            let area = abs(u.y*v.z-u.z*v.y) + abs(u.z*v.x-u.x*v.z) + abs(u.x*v.y-u.y*v.x)
            precondition(area > 1e-8, "collapsed triangle \(style)")
            if max(a.z,b.z,c.z) < 0.03 {
                if ward[i].paint.w == 1 { paving.append((a,b,c)) }
                continue
            }
            let x = max(min(a.x,b.x,c.x), -max(a.x,b.x,c.x))
            let y = max(min(a.y,b.y,c.y), -max(a.y,b.y,c.y))
            precondition(x > 0.195 && y > 0.15 && max(x,y) > 3.07, "street or centre \(style)")
            precondition(max(a.y,b.y,c.y) < 4 && (max(a.y,b.y,c.y) < 3 || x > 1.35), "quay \(style)")
        }
        func paved(_ x: Float, _ y: Float) -> Bool {
            func side(_ a: Point, _ b: Point) -> Float {
                (b.x-a.x)*(y-a.y) - (b.y-a.y)*(x-a.x)
            }
            return paving.contains { a,b,c in
                let u = side(a,b), v = side(b,c), w = side(c,a)
                return min(u,v,w) >= -0.00001 || max(u,v,w) <= 0.00001
            }
        }
        for s in [-1 as Float,1] {
            for axis in 0...1 {
                precondition(ward.contains { $0.site.z > 0.2 && $0.site[axis]*s > 3.10 })
            }
            for i in 0...24 {
                let d = s*(2.96 + Float(i)*0.05)
                for t in [-1 as Float,0,1] {
                    precondition(paved(t*0.195,d) && paved(d,t*0.15), "broken road \(style)")
                }
            }
        }
    }

    static func main() {
        var bytes = 0, coarse = [Int:Int]()
        for detail in [false,true] {
            var layouts = Set<[UInt8]>(), largest = 0
            precondition(PalaceMesh.alternateWard(variant: 3, detail: detail).isEmpty)
            for style in 0...15 where style != 3 {
                let ward = PalaceMesh.alternateWard(variant: style, detail: detail)
                let copy = PalaceMesh.alternateWard(variant: style, detail: detail)
                let original = PalaceMesh.outerWard(variant: style, detail: detail)
                let triangles = ward.count/3
                precondition(ward.count.isMultiple(of: 3) && triangles > (coarse[style] ?? 0))
                precondition(triangles <= (detail ? 1250 : 500), "budget \(style) \(triangles)")
                precondition(ward.elementsEqual(copy) { $0.site == $1.site && $0.paint == $1.paint })
                precondition(ward.contains { $0.site.w > 0.4 }, "lamps \(style)")
                check(ward,style)
                for t in 0..<8 {
                    let transformed = profile(ward, transform: t)
                    precondition(transformed != profile(original) && !layouts.contains(transformed), "repeat \(style)")
                }
                layouts.insert(profile(ward))
                bytes += ward.count * MemoryLayout<Vertex>.stride
                largest = max(largest,triangles)
                if !detail { coarse[style] = triangles }
            }
            precondition(layouts.count == 15)
            print("alternate wards", layouts.count, "detail", detail, "max triangles", largest)
        }
        precondition(bytes <= 1664*1024)
        print("30 shared buffers, bytes", bytes)
    }
}
