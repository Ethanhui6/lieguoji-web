import Foundation

@main enum Shore679Probe {
    static func main() {
        var points: [SIMD4<Float>] = []
        var legacy: [Float] = []
        for y in 0..<24 {
            for x in 0..<32 {
                let a = Float(x * 10 + 1), b = Float(y * 10 + 1)
                points += [SIMD4(a,b,4,0), SIMD4(a+2,b,1,0), SIMD4(a+1,b+2,1,0)]
            }
        }
        points += [SIMD4(0,0,0,1), SIMD4(319,239,1,2), SIMD4(319,238,0,1)]
        for p in points { legacy += [p.x,p.y,p.z,p.w,0,0] }
        let shore = OrderedDetailTiles(shore: points, width: 320, height: 240)!
        let old = OrderedDetailTiles(vertices: legacy, range: 0..<points.count, primitive: 3, width: 320, height: 240)!
        var ids: [UInt32] = [], ref: [UInt32] = []
        for i in 0..<24 {
            let r = CGRect(x: i*10+1, y: i*10+1, width: 3, height: 3)
            precondition(shore.indices(in: r, into: &ids) && old.indices(in: r, into: &ref))
            let first = UInt32((i*32+i)*3), end = UInt32(points.count)
            precondition(ids == ref && ids == [first, first+1, first+2, end-3, end-2, end-1])
        }
        precondition(!shore.indices(in: CGRect(x:0, y:0, width:320, height:240), into:&ids))
        precondition(shore.indices(in: CGRect(x:500, y:600, width:1, height:1), into:&ids) && ids.isEmpty)
        points[0].x = .nan
        precondition(OrderedDetailTiles(shore: points, width: 320, height: 240) == nil)
        print("Shore679 PASS 24 views, full-layer fallback, 4/6-float agreement, edge triangles and sort order.")
    }
}
