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
                let r = Point(0, 0.014 + falloff * (pass == 0 ? 0.18 : 0.13))
                let l = p - r, h = p + r
                if j > 0 {
                    mesh.band(prevL, l, h, prevR, pass == 0 ? dark : light, outer: pass == 0 ? 0.22 : 0.36, inner: 0.035)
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

extension MapEngraving {
    private static let ring: [Point] = (0..<10).map { k in
        let angle = Float(k) * Float.pi / 5
        return Point(cos(angle), sin(angle))
    }

    /// 地点决定疏密与轮廓。边缘低透明，亮部随同一西北光向错开。
    static func crown(_ mesh: inout ColoredMesh, at p: Point, radius r: Float, key: Int, pine: Bool) {
        let shade = RGB(hex: pine ? 0x1F493F : 0x2D5134)
        let light = RGB(hex: pine ? 0x799C7E : 0xA2B075)
        let anchor = p + Point(-0.15, -0.19) * r
        let ratio: Float = pine ? 1.13 : 0.79
        func tip(_ i: Int) -> Point {
            let raw = UInt32(truncatingIfNeeded: (key &* 193 &+ i &* 37) &* 2654435761)
            let radius = r * (0.74 + Float(raw >> 24) * 0.0015)
            return p + ring[i] * Point(radius, radius * ratio)
        }
        var last = tip(9)
        for i in 0..<10 {
            let next = tip(i)
            mesh.washTriangle(anchor, last, next, shade, shade, strength: pine ? 0.54 : 0.46, rim: 0.086)
            last = next
        }
        let top = anchor - Point(0.19, 0.22) * r
        let extent = Point(0.59, 0.51 * ratio) * r
        last = top + ring[8] * extent
        for i in stride(from: 0, to: 10, by: 2) {
            let next = top + ring[i] * extent
            mesh.washTriangle(top, last, next, light, light, strength: 0.57, rim: 0.11)
            last = next
        }
        let ink = p + Point(0.16, 0.045) * r
        let d = ring[(key & 7)] * (r * 0.19)
        mesh.washTriangle(ink, ink + Point(0.54, 0.19) * r + d, ink + Point(-0.12, 0.78) * r, shade, shade, strength: 0.44, rim: 0)
        mesh.washTriangle(ink, ink + Point(-0.12, 0.78) * r, ink - Point(0.56, -0.14) * r + d, shade, shade, strength: 0.34, rim: 0)
    }

    static func grove(_ mesh: inout ColoredMesh, at p: Point, radius: Float, key: Int, pine: Bool) {
        let h = UInt32(truncatingIfNeeded: key &* 2654435761) >> 14
        let count = 3 + Int(h % 3)
        let angle = Int(h / 9) % 10
        for j in 0..<count {
            let off = ring[(angle + j * 3) % 10] * (j == 0 ? 0 : radius * 0.93)
            let size = 0.52 + Float((h >> (j * 3)) & 7) * 0.052
            crown(&mesh, at: p + off, radius: size * radius, key: key &* 19 &+ j, pine: pine)
        }
    }

    struct ReliefField {
        let high: [Int32]
        let low: [Int32]
        let coastal: [Bool]
        let steep: [Bool]
        let step: Float

        init(_ map: WorldMap) {
            let n = map.cellCount
            step = (map.width * map.height / Float(max(1,n))).squareRoot()
            var upper = [Int32](repeating: -1, count: n), lower = upper
            var coast = [Bool](repeating: false, count: n), cliffs = coast
            func consider(_ i: Int, _ j: Int) {
                let a = Int(map.elevation[i]), b = Int(map.elevation[j])
                guard b >= Int(WorldMap.seaLevel) else { coast[i] = true; return }
                if abs(a-b) >= 14 { cliffs[i] = true }
                guard a >= 48 else { return }
                let up = Int(upper[i]), down = Int(lower[i])
                if b > a || (b == a && j > i) {
                    if up < 0 || b > map.elevation[up] || (b == map.elevation[up] && j < up) {
                        upper[i] = Int32(j)
                    }
                } else if b < a && (down < 0 || b < map.elevation[down] || (b == map.elevation[down] && j < down)) {
                    lower[i] = Int32(j)
                }
            }
            for e in map.edges where e.a >= 0 && e.b >= 0 {
                let a = Int(e.a), b = Int(e.b)
                if map.isLand(a) { consider(a,b) }
                if map.isLand(b) { consider(b,a) }
            }
            high = upper
            low = lower
            coastal = coast
            steep = cliffs
        }

        func draw(_ m: inout ColoredMesh, map: WorldMap, cell i: Int, variant: Float) {
            let j = Int(high[i]), k = Int(low[i])
            guard j >= 0, !coastal[j] else { return }
            func site(_ k: Int) -> Point { Point(map.sites[k*2], map.sites[k*2+1]) }
            let a = site(i), delta = site(j) - a
            let distance = (delta.x*delta.x + delta.y*delta.y).squareRoot()
            guard distance > 0.05 && distance < step * 3.2 else { return }
            let h = Float(map.elevation[i])
            let drop = k < 0 ? 0 : h - Float(map.elevation[k])
            let gain = Float(map.elevation[j]) - h
            let depth = min(1, 0.14 + (h - 48) * 0.016 + min(drop+gain,22) * 0.012)
            // A long, shallow saddle needs less separation than a short
            // descent into a gorge. Equal-height plateaus keep the old wash.
            let cut = min(1,(drop+gain)/max(8,0.76*distance+0.24*step))
            let bright = RGB(hex: h >= 75 ? 0xF8F1DE : 0xECDCBB)
            let dark = RGB(hex: 0x38433E)
            // Both shoulders start at one stone colour. Warm and cool
            // pigment build away from it, then fade into the local soil.
            let stone = h >= 75 ? RGB(hex:0xB8B8A4) : RGB(hex:0xA49E80)
            // 脊线从高处引向坡脚，沿切向弯入支谷。交会处笔锋渐止，不以格心为公共端点。
            func crest(_ start: Point, _ end: Point, bend: Float, width: Float, opacity: Float, steps: Int) {
                let v = end - start
                let length = (v.x*v.x + v.y*v.y).squareRoot()
                guard length > 0.05 else { return }
                let side = Point(-v.y, v.x) / length
                let sun = side.x + side.y > 0 ? -side : side
                let aspect = min(1,abs(side.x+side.y)*0.70710678)
                let strength = (0.54 + abs(side.x + side.y) * 0.32) * opacity
                // Colour and coverage interpolate separately. Their product
                // peaks halfway down each shoulder. Recover that peak with
                // the measured relief, keeping the crest and foot continuous.
                let separation = cut*(0.66+0.34*aspect)
                let light = RGB(bright.r+(1-bright.r)*separation,
                                bright.g+(1-bright.g)*separation*0.82,
                                bright.b+(1-bright.b)*separation*0.62)
                let shade = RGB(dark.r*(1-0.58*separation),dark.g*(1-0.45*separation),
                                dark.b*(1-0.26*separation))
                var last = start, day = start, night = start
                var prev: Float = 0
                for t in 1...steps {
                    let f = Float(t) / Float(steps)
                    let profile = 4 * f * (1 - f)
                    let center = start + v * f + side * (bend * profile * (1.35 - f))
                    let extent = width * (0.17 + profile * (1.27 - f * 0.49))
                    let lit = center + sun * (extent * 0.84)
                    let lee = center - sun * extent
                    let alpha = profile * strength * (0.43 + 0.27*separation)
                    m.slope(last, center, lit, day, light, prev, alpha, crest:stone)
                    m.slope(last, center, lee, night, shade, prev, alpha, crest:stone)
                    last = center
                    day = lit
                    night = lee
                    prev = alpha
                }
            }
            let v = delta / distance
            let scale = min(step, distance * 1.33)
            let n = Point(-v.y,v.x)
            let source = a + delta * (0.78 + 0.29 * variant) + n * ((variant - 0.44) * scale * 0.37)
            let downhill = k >= 0 && !coastal[k] ? site(k) - a : -v * scale
            let toe = a - v * (scale * 0.25) + downhill * (0.37 + variant * 0.18)
            let w = scale * (0.32 + 0.20 * variant)
            crest(source, toe, bend: (variant - 0.46) * scale * 0.54, width: w, opacity: depth, steps: 5)
            if k >= 0 && drop > 2 && h > 54 && !coastal[k] && abs(n.x * downhill.x + n.y * downhill.y) > scale * 0.38 {
                let end = a + downhill * (0.75 + variant * 0.26)
                let fork = a + delta * (0.27 + 0.16 * variant)
                crest(fork, end, bend: (0.45 - variant) * scale * 0.36, width: w * 0.47, opacity: depth * 0.57, steps: 3)
            }
        }
    }
}
