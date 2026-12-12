import Foundation

/// 只为静态舆图生成笔触。不得向行军图、河网或存档写入装饰。
enum MapEngraving {
    typealias Point = SIMD2<Float>

    /// 缓变宽度的海纹。波峰与短反光共用风向，不把湖泊当成外洋。
    static func ripple(_ mesh: inout ColoredMesh, center: Point, key: UInt32, size: Float) {
        let lean = (Float(key & 63) / 63 - 0.5) * 0.24
        let crest = 0.31 + Float((key >> 6) & 31) * 0.008
        let phase = Float((key >> 11) & 31) * 0.11
        let dark = RGB(hex: 0x234C59), light = RGB(hex: 0xE0F0E6)
        for pass in 0...1 {
            let span: Float = size * (pass == 0 ? 1 : 0.57)
            let shift: Float = pass == 0 ? 0 : size * 0.17
            let n = pass == 0 ? 14 : 8
            var prevL = Point.zero, prevR = Point.zero
            for j in 0...n {
                let t = Float(j) * 2 / Float(n) - 1
                let falloff = max(0, 1 - t * t)
                let x = t * span + shift
                let dy = sin(x / size * 5.0 + phase) * crest * falloff
                let y = x * lean + dy + (pass == 0 ? 0 : 0.64)
                let p = center + Point(x, y)
                let r = Point(0, 0.014 + falloff * (pass == 0 ? 0.155 : 0.105))
                let l = p - r, h = p + r
                if j > 0 {
                    mesh.band(prevL, l, prevR, h, pass == 0 ? dark : light, outer: pass == 0 ? 0.22 : 0.36, inner: 0.035)
                }
                prevL = l
                prevR = h
            }
        }
    }

    /// 官道只是一条城际示意线。用原格网海陆边拦截越过海湾或湖心的装饰线。
    struct CoastIndex {
        private let lines: [WorldMap.Edge]
        private let grid: UniformGrid2D

        init(_ map: WorldMap) {
            let segments = map.edges.filter { e in
                e.a >= 0 && e.b >= 0 && map.isLand(Int(e.a)) != map.isLand(Int(e.b))
            }
            lines = segments
            let boxes = segments.map { e in
                (Double(min(e.x1, e.x2)), Double(min(e.y1, e.y2)),
                 Double(max(e.x1, e.x2)), Double(max(e.y1, e.y2)))
            }
            grid = UniformGrid2D(boxes: boxes, minX: 0, minY: 0,
                                 maxX: Double(map.width), maxY: Double(map.height))
        }

        func crosses(_ a: Point, _ b: Point) -> Bool {
            var hit = false
            grid.forEachInBox(minX: Double(min(a.x,b.x)), minY: Double(min(a.y,b.y)),
                              maxX: Double(max(a.x,b.x)), maxY: Double(max(a.y,b.y))) { i in
                if hit { return }
                let e = lines[i]
                let c = Point(e.x1, e.y1), d = Point(e.x2, e.y2)
                if max(c.x,d.x) < min(a.x,b.x) || min(c.x,d.x) > max(a.x,b.x) ||
                   max(c.y,d.y) < min(a.y,b.y) || min(c.y,d.y) > max(a.y,b.y) { return }
                func side(_ v: Point, _ w: Point) -> Float { v.x * w.y - v.y * w.x }
                hit = side(b-a,c-a) * side(b-a,d-a) <= 0 && side(d-c,a-c) * side(d-c,b-c) <= 0
            }
            return hit
        }
    }
}
