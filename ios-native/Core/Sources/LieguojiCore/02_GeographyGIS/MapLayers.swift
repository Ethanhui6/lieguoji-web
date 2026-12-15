import Foundation
#if canImport(Dispatch)
import Dispatch
#endif

/// Coloured triangles in map units: x, y, r, g, b, a per vertex (sRGB, straight alpha).
/// Strokes are widened in map units, so they zoom with the map exactly as the web's Pixi
/// Graphics strokes inside the world container.
public struct ColoredMesh: Sendable {
    public private(set) var vertices: [Float] = []
    public init() {}
    public var vertexCount: Int { vertices.count / 6 }

    @inline(__always)
    private mutating func vertex(_ x: Float, _ y: Float, _ c: RGB, _ a: Float) {
        guard x.isFinite && y.isFinite && a.isFinite else { return }
        vertices.append(x)
        vertices.append(y)
        vertices.append(c.r)
        vertices.append(c.g)
        vertices.append(c.b)
        vertices.append(max(0, min(1, a)))
    }
    /// 三点颜色与透明度由 GPU 插值，起伏、叶缘无需为柔边另叠实心多边形。
    mutating func slope(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ c: SIMD2<Float>, _ d: SIMD2<Float>,
                        _ color: RGB, _ first: Float, _ last: Float) {
        slope(a,b,c,d,color,first,last,crest:color)
    }

    mutating func slope(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ c: SIMD2<Float>, _ d: SIMD2<Float>,
                        _ color: RGB, _ first: Float, _ last: Float, crest spine: RGB) {
        // Straight alpha interpolates the shoulder pigment separately from
        // the fade. Neighbouring slopes meet at the same colour and opacity.
        vertex(a.x, a.y, spine, first)
        vertex(b.x, b.y, spine, last)
        vertex(c.x, c.y, color, 0)
        vertex(a.x, a.y, spine, first)
        vertex(c.x, c.y, color, 0)
        vertex(d.x, d.y, color, 0)
    }

    mutating func washTriangle(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ c: SIMD2<Float>,
                               _ core: RGB, _ edge: RGB, strength: Float, rim: Float) {
        vertex(a.x, a.y, core, strength)
        vertex(b.x, b.y, edge, rim)
        vertex(c.x, c.y, edge, rim)
    }
    /// A filled simple polygon (flat x, y pairs), triangulated by ear clipping.
    public mutating func fill(_ points: [Float], _ color: RGB, alpha: Float) {
        let count = points.count / 2
        guard count >= 3 else { return }
        for i in Triangulation.earClip(points) where i >= 0 && i < count { vertex(points[i * 2], points[i * 2 + 1], color, alpha) }
    }
    /// One stroke segment with square caps (half a width past each end) so joints close.
    public mutating func segment(_ x1: Float, _ y1: Float, _ x2: Float, _ y2: Float, width: Float, _ color: RGB, alpha: Float) {
        guard x1.isFinite && y1.isFinite && x2.isFinite && y2.isFinite && width.isFinite && width > 0 else { return }
        let dx = x2 - x1, dy = y2 - y1, length = (dx * dx + dy * dy).squareRoot()
        guard length.isFinite && length > 1e-6 else { return }
        let ux = dx / length * width / 2, uy = dy / length * width / 2
        let ax = x1 - ux, ay = y1 - uy, bx = x2 + ux, by = y2 + uy, nx = -uy, ny = ux
        vertex(ax + nx, ay + ny, color, alpha); vertex(ax - nx, ay - ny, color, alpha); vertex(bx + nx, by + ny, color, alpha)
        vertex(bx + nx, by + ny, color, alpha); vertex(ax - nx, ay - ny, color, alpha); vertex(bx - nx, by - ny, color, alpha)
    }
    /// An open polyline (moveTo / lineTo …, then stroke).
    public mutating func polyline(_ points: [Float], width: Float, _ color: RGB, alpha: Float) {
        guard points.count >= 4 else { return }
        for i in stride(from: 0, to: points.count - 2, by: 2) { segment(points[i], points[i + 1], points[i + 2], points[i + 3], width: width, color, alpha: alpha) }
    }
    /// A quad a→b→c→d whose alpha runs from `outer` (a, b) to `inner` (d, c): a soft band.
    public mutating func band(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ c: SIMD2<Float>, _ d: SIMD2<Float>, _ color: RGB, outer: Float, inner: Float) {
        vertex(a.x, a.y, color, outer); vertex(b.x, b.y, color, outer); vertex(c.x, c.y, color, inner)
        vertex(a.x, a.y, color, outer); vertex(c.x, c.y, color, inner); vertex(d.x, d.y, color, inner)
    }
    /// 四顶点平滑色阶四边形（用于圆柱木轴、鎏金箍环、碧玉轴头与绫锦丝光的连续 GPU 高洛德光照）。
    public mutating func gradientQuad(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ c: SIMD2<Float>, _ d: SIMD2<Float>, _ ca: RGB, _ cb: RGB, _ cc: RGB, _ cd: RGB, alpha: Float = 1) {
        vertex(a.x, a.y, ca, alpha); vertex(b.x, b.y, cb, alpha); vertex(c.x, c.y, cc, alpha)
        vertex(a.x, a.y, ca, alpha); vertex(c.x, c.y, cc, alpha); vertex(d.x, d.y, cd, alpha)
    }
    /// 连续斜接（Miter-Joined）平滑折线带：相邻线段严格共享角平分线顶点，彻底消除旧版逐段方头重叠造成的「竹节黑点」与折角毛刺。
    public mutating func smoothPolyline(_ points: [Float], width: Float, _ color: RGB, alpha: Float) {
        let count = points.count / 2
        guard count >= 2, width > 0 else { return }
        var pts = [SIMD2<Float>]()
        pts.reserveCapacity(count)
        for i in 0..<count {
            let p = SIMD2(points[i * 2], points[i * 2 + 1])
            if let last = pts.last, hypot(p.x - last.x, p.y - last.y) < 1e-4 { continue }
            pts.append(p)
        }
        let m = pts.count
        guard m >= 2 else { return }
        let closed = m >= 3 && hypot(pts[0].x - pts[m - 1].x, pts[0].y - pts[m - 1].y) < 1e-3
        let segCount = m - 1
        var normals = [SIMD2<Float>](repeating: .zero, count: segCount)
        for i in 0..<segCount {
            let d = pts[i + 1] - pts[i]
            let len = max(1e-5, (d.x * d.x + d.y * d.y).squareRoot())
            normals[i] = SIMD2(-d.y / len, d.x / len)
        }
        let half = width * 0.5
        var miters = [SIMD2<Float>](repeating: .zero, count: m)
        for i in 0..<m {
            let nPrev: SIMD2<Float>
            let nNext: SIMD2<Float>
            if i == 0 {
                nPrev = closed ? normals[segCount - 1] : normals[0]
                nNext = normals[0]
            } else if i == m - 1 {
                nPrev = normals[segCount - 1]
                nNext = closed ? normals[0] : normals[segCount - 1]
            } else {
                nPrev = normals[i - 1]
                nNext = normals[i]
            }
            let sum = nPrev + nNext
            let sLen = (sum.x * sum.x + sum.y * sum.y).squareRoot()
            if sLen < 1e-4 {
                miters[i] = nNext * half
            } else {
                let u = sum / sLen
                let dot = max(0.42, abs(u.x * nNext.x + u.y * nNext.y))
                let scale = min(1.55, 1.0 / dot) * half
                miters[i] = u * scale
            }
        }
        for i in 0..<segCount {
            let p0 = pts[i], p1 = pts[i + 1]
            let m0 = miters[i], m1 = miters[i + 1]
            let l0 = p0 + m0, r0 = p0 - m0
            let l1 = p1 + m1, r1 = p1 - m1
            vertex(l0.x, l0.y, color, alpha); vertex(r0.x, r0.y, color, alpha); vertex(l1.x, l1.y, color, alpha)
            vertex(l1.x, l1.y, color, alpha); vertex(r0.x, r0.y, color, alpha); vertex(r1.x, r1.y, color, alpha)
        }
    }

    /// 连续斜接（Miter-Joined）单侧水彩渐隐内晕带：外缘紧贴国界主线（`edgeAlpha`），向本国领土内侧平滑过渡至完全透明（`innerAlpha = 0`），
    /// 彻底消除旧版偏移折线的双硬边、拐角断裂与重叠黑斑，呈现古典手绘舆图般柔润通透的国界内晕。
    public mutating func innerGradientRibbon(_ points: [Float], width: Float, side: Float, _ color: RGB, edgeAlpha: Float, innerAlpha: Float = 0) {
        let count = points.count / 2
        guard count >= 2, width > 0, side != 0 else { return }
        var pts = [SIMD2<Float>]()
        pts.reserveCapacity(count)
        for i in 0..<count {
            let p = SIMD2(points[i * 2], points[i * 2 + 1])
            if let last = pts.last, hypot(p.x - last.x, p.y - last.y) < 1e-4 { continue }
            pts.append(p)
        }
        let m = pts.count
        guard m >= 2 else { return }
        let closed = m >= 3 && hypot(pts[0].x - pts[m - 1].x, pts[0].y - pts[m - 1].y) < 1e-3
        let segCount = m - 1
        let sgn: Float = side >= 0 ? 1 : -1
        var normals = [SIMD2<Float>](repeating: .zero, count: segCount)
        for i in 0..<segCount {
            let d = pts[i + 1] - pts[i]
            let len = max(1e-5, (d.x * d.x + d.y * d.y).squareRoot())
            normals[i] = SIMD2(-d.y / len * sgn, d.x / len * sgn)
        }
        var miters = [SIMD2<Float>](repeating: .zero, count: m)
        for i in 0..<m {
            let nPrev: SIMD2<Float>
            let nNext: SIMD2<Float>
            if i == 0 {
                nPrev = closed ? normals[segCount - 1] : normals[0]
                nNext = normals[0]
            } else if i == m - 1 {
                nPrev = normals[segCount - 1]
                nNext = closed ? normals[0] : normals[segCount - 1]
            } else {
                nPrev = normals[i - 1]
                nNext = normals[i]
            }
            let sum = nPrev + nNext
            let sLen = (sum.x * sum.x + sum.y * sum.y).squareRoot()
            if sLen < 1e-4 {
                miters[i] = nNext * width
            } else {
                let u = sum / sLen
                let dot = max(0.45, abs(u.x * nNext.x + u.y * nNext.y))
                let scale = min(1.45, 1.0 / dot) * width
                miters[i] = u * scale
            }
        }
        for i in 0..<segCount {
            let p0 = pts[i], p1 = pts[i + 1]
            let q0 = p0 + miters[i], q1 = p1 + miters[i + 1]
            vertex(p0.x, p0.y, color, edgeAlpha); vertex(q0.x, q0.y, color, innerAlpha); vertex(p1.x, p1.y, color, edgeAlpha)
            vertex(p1.x, p1.y, color, edgeAlpha); vertex(q0.x, q0.y, color, innerAlpha); vertex(q1.x, q1.y, color, innerAlpha)
        }
    }
    public mutating func disc(_ x: Float, _ y: Float, radius: Float, _ color: RGB, alpha: Float = 1, sides: Int = 20) {
        for k in 0..<sides {
            let a0 = Float(k) / Float(sides) * 2 * .pi, a1 = Float(k + 1) / Float(sides) * 2 * .pi
            vertex(x, y, color, alpha); vertex(x + cos(a0) * radius, y + sin(a0) * radius, color, alpha); vertex(x + cos(a1) * radius, y + sin(a1) * radius, color, alpha)
        }
    }
}

public enum Triangulation {
    /// Ear clipping for small simple polygons in either winding; returns vertex indices, three per triangle.
    public static func earClip(_ points: [Float]) -> [Int] {
        let n = points.count / 2
        guard n >= 3 else { return [] }
        func x(_ i: Int) -> Float { points[i * 2] }
        func y(_ i: Int) -> Float { points[i * 2 + 1] }
        var area: Float = 0
        for i in 0..<n { let j = (i + 1) % n; area += x(i) * y(j) - x(j) * y(i) }
        var ring = Array(0..<n)
        if area < 0 { ring.reverse() }
        func cross(_ a: Int, _ b: Int, _ c: Int) -> Float { (x(b) - x(a)) * (y(c) - y(a)) - (y(b) - y(a)) * (x(c) - x(a)) }
        func inside(_ p: Int, _ a: Int, _ b: Int, _ c: Int) -> Bool { cross(a, b, p) >= 0 && cross(b, c, p) >= 0 && cross(c, a, p) >= 0 }
        var out: [Int] = []
        var guardCount = 0
        while ring.count > 3 && guardCount < n * n {
            guardCount += 1
            var clipped = false
            for k in 0..<ring.count {
                let a = ring[(k + ring.count - 1) % ring.count], b = ring[k], c = ring[(k + 1) % ring.count]
                guard cross(a, b, c) > 0 else { continue }
                if ring.contains(where: { $0 != a && $0 != b && $0 != c && inside($0, a, b, c) }) { continue }
                out.append(contentsOf: [a, b, c]); ring.remove(at: k); clipped = true; break
            }
            if !clipped { break }
        }
        if ring.count == 3 { out.append(contentsOf: ring) }
        return out
    }
}

/// Map ornaments of the web renderer, built once per world.
public enum MapLayers {
    /// Reference-paper river colour (original-play-renderer: ORIGINAL_PRESETS[7] rivers [.38, .69, .74]).
    public static let river = RGB(0.38, 0.69, 0.74)

    /// 每个相邻河段共用同一个断面。单独裁短某片的内岸，会把它和前后两片撕开。
    private struct RiverSection {
        let center: SIMD2<Float>
        var bank: SIMD2<Float>
        let along: Float
        var repeats = 0
    }

    /// world.bin 只提供有序的双三角河带，宽度沿用原图。沿程仅供水纹取样，不推断流量或通航关系。
    public static func stylizedRiverMesh(from raw: [Float], outlets: Set<SIMD2<Float>> = []) -> [Float] {
        typealias Point = SIMD2<Float>
        var out = [Float]()
        out.reserveCapacity(raw.count / 12 * 24)
        var run = [RiverSection]()
        var bends = [RiverCorner]()
        var shore = false
        var lastLeft = Point.zero, lastRight = Point.zero

        func vertex(_ p: Point, _ across: Float, _ along: Float) {
            out.append(p.x); out.append(p.y); out.append(across); out.append(along)
        }

        func flush() {
            guard !run.isEmpty else { return }
            let last = run.count - 1
            let closed = shore && last > 1 && run[0].center == run[last].center
            // For actual river mouths, move the phase origin to the end.
            // This changes only the along-stream coordinate, never the banks.
            let outlet = !shore && last > 0 && outlets.contains(run[last].center)
            // 有些历史河流原始断面已明显渐宽，避免再把泉头压成一根针。
            // 先比较未缩窄的原断面。常宽源头沿用原渐宽，湖岸全宽。
            let width2 = RiverCorner.square(run[0].bank)
            let spring = !shore && last >= 3 && width2 > 0
                && RiverCorner.square(run[1].bank) > 1.60 * width2
                && RiverCorner.square(run[2].bank) > 2.00 * width2
            if !shore && last > 0 {
                let head = min(3, last)
                let length = max(0.0001, run[head].along)
                for index in 0..<head {
                    let progress = 0.35 * Float(index) / Float(head) + 0.65 * run[index].along / length
                    let taper = 0.36 + 0.64 * progress * progress * (3 - 2 * progress)
                    run[index].bank *= spring ? (1 + taper) * 0.5 : taper
                }
                var previous = sqrt(RiverCorner.square(run[0].bank))
                for index in 1..<last {
                    let section = run[index], next = run[index + 1]
                    let width = sqrt(RiverCorner.square(section.bank))
                    let following = sqrt(RiverCorner.square(next.bank))
                    if width > max(previous, following), min(previous, following) > 0 {
                        let start = run[index - 1].along
                        let fraction = (section.along - start) / max(0.0001, next.along - start)
                        let target = previous + (following - previous) * fraction
                        run[index].bank *= max(0.82, 0.56 + 0.44 * target / width)
                    }
                    previous = width
                }
            }
            Self.limitRiverBends(&run, closed: closed)
            let end = run[last].along
            let fadeLength = outlet ? max(3.2, 2 * (end - run[last - 1].along)) : 1
            let spread = outlet ? min(0.38, 0.52 * sqrt(RiverCorner.square(run[last].bank))) : 0
            func phase(_ along: Float) -> Float {
                guard outlet else { return along }
                let remaining = end - along
                let weight = max(0, 1 - remaining / fadeLength)
                return -1 - remaining * (1 - spread * weight * weight * (3 - 2 * weight))
            }
            let strip = out.count
            for i in run.indices {
                let a = run[i]
                let left = a.center + a.bank, right = a.center - a.bank
                let u = phase(a.along)
                if !shore, i > 0, i < last, a.repeats == 0,
                   let bend = RiverCorner(run, i, strip: strip, offset: out.count, source: spring && i <= 2) {
                    bends.append(bend)
                }
                // 重合点保留原顶点数，但不推进沿程、不占用收尖段，也不重复着色。
                for _ in 0..<a.repeats {
                    vertex(left, -1, u); vertex(right, 1, u); vertex(left, -1, u)
                    vertex(right, 1, u); vertex(right, 1, u); vertex(left, -1, u)
                }
                guard i < last else { break }
                let b = run[i + 1]
                let nextLeft = b.center + b.bank, nextRight = b.center - b.bank
                let v = phase(b.along)
                vertex(left, -1, u); vertex(right, 1, u); vertex(nextLeft, -1, v)
                vertex(right, 1, u); vertex(nextRight, 1, v); vertex(nextLeft, -1, v)
            }
            run.removeAll(keepingCapacity: true)
            shore = false
        }

        func section(_ left: Point, _ right: Point) {
            let center = (left + right) * 0.5
            var along: Float = 0
            if let prior = run.last {
                let d = center - prior.center
                if d == .zero {
                    run[run.count - 1].repeats += 1
                    return
                }
                if !shore { along = prior.along + hypot(d.x, d.y) }
            }
            let bank = (left - right) * 0.71
            run.append(RiverSection(center: center, bank: bank, along: along))
        }

        for q in 0..<(raw.count / 12) {
            let i = q * 12
            let l0 = Point(raw[i], raw[i + 1]), r0 = Point(raw[i + 2], raw[i + 3])
            let l1 = Point(raw[i + 4], raw[i + 5]), v3 = Point(raw[i + 6], raw[i + 7])
            let r1 = Point(raw[i + 8], raw[i + 9]), v5 = Point(raw[i + 10], raw[i + 11])
            guard l0.x.isFinite, l0.y.isFinite, r0.x.isFinite, r0.y.isFinite,
                  l1.x.isFinite, l1.y.isFinite, r1.x.isFinite, r1.y.isFinite else {
                flush()
                shore = false
                continue
            }
            // 闭合湖岸标记与湖心三角 [A,B,C,A,B,C] 均终止上一条河带。
            if l0.x < -90_000 && l0 == r0 && l0 == l1 && l0 == v3 && l0 == r1 && l0 == v5 {
                flush()
                shore = true
                continue
            }
            if l0 == v3 && r0 == r1 && l1 == v5 && l0 != r0 && r0 != l1 && l0 != l1 {
                flush()
                shore = false
                vertex(l0, 0, 0); vertex(r0, 0, 0); vertex(l1, 0, 0)
                continue
            }
            // 历史、随机和旧版地图在相邻片上重复写入同一对岸点。仅靠距离会串接相邻支流。
            if !run.isEmpty && (l0 != lastLeft || r0 != lastRight) { flush() }
            if run.isEmpty { section(l0, r0) }
            section(l1, r1)
            lastLeft = l1
            lastRight = r1
        }
        flush()
        RiverCorner.separate(bends, in: &out)
        return out
    }

    /// A narrow spring can graze a wider bend even though the two surveyed
    /// centerlines never meet. Only bevel opposing outer banks that can be
    /// strictly separated by a line. Never join rivers or move a saved point.
    private struct RiverCorner {
        typealias P = SIMD2<Float>
        let p, outer, before, after: P
        let strip, offset: Int
        let left, source: Bool
        static func dot(_ a: P, _ b: P) -> Float { a.x * b.x + a.y * b.y }
        static func square(_ v: P) -> Float { dot(v, v) }
        init?(_ run: [RiverSection], _ i: Int, strip: Int, offset: Int, source: Bool) {
            let r = run[i], size = Self.square(r.bank)
            guard size > 0, size <= 1, source == (size < 0.04) else { return nil }
            p = r.center
            before = run[i - 1].center - p
            after = run[i + 1].center - p
            // Ignore dense curves, hairpins and nearly straight stretches.
            let a = Self.square(before), b = Self.square(after)
            let turn = before.x * after.y - before.y * after.x
            guard min(a, b) > 16 * size, Self.dot(before, after) < 0,
                  turn * turn > 0.02 * a * b else { return nil }
            left = turn > 0
            outer = left ? r.bank : -r.bank
            self.strip = strip
            self.offset = offset
            self.source = source
        }

        static func separate(_ bends: [Self], in mesh: inout [Float]) {
            var heads = [P: [Self]]()
            func bin(_ p: P) -> P { P(floor(p.x / 2), floor(p.y / 2)) }
            for b in bends where b.source {
                // Each candidate can touch at most four bins. Bound work
                // even for an imported map with many coincident streams.
                for dx in [-1, 1] as [Float] {
                    for dy in [-1, 1] as [Float] {
                        let key = bin(b.p + P(dx, dy))
                        if (heads[key]?.count ?? 0) < 16 { heads[key, default: []].append(b) }
                    }
                }
            }
            guard !heads.isEmpty else { return }
            func bevel(_ bend: Self, _ amount: Float) {
                let p = bend.p + bend.outer * (1 - amount)
                // The shared edge appears three times across adjacent quads.
                // Previous: L R L′ R R′ L′. Current: L′ R′ L″ R′ R″ L″.
                for j in bend.left ? [-16, -4, 0] : [-8, 4, 12] {
                    mesh[bend.offset + j] = p.x
                    mesh[bend.offset + j + 1] = p.y
                }
            }
            for b in bends where !b.source {
                guard let nearby = heads[bin(b.p)] else { continue }
                for h in nearby where h.strip != b.strip {
                    let d = h.p - b.p
                    let w = square(b.outer), v = square(h.outer)
                    guard square(d) < 1, w > 4 * v, dot(b.outer, h.outer) < 0,
                          dot(b.before, b.outer) < 0, dot(b.after, b.outer) < 0,
                          dot(h.before, b.outer) > 0, dot(h.after, b.outer) > 0 else { continue }
                    let gap = dot(d, b.outer) / (w + sqrt(w * v))
                    guard gap > 0.42, gap < 0.72, square(d) < w else { continue }
                    // The wet core ends at |u| ≈ 0.68, the bank near 0.95.
                    // Retain at least half of the outer radius so the
                    // original centerline stays inside the water.
                    let inset = min(0.48, 0.95 - gap)
                    bevel(b, inset)
                    bevel(h, inset)
                }
            }
        }
    }

    /// 保留正常河段的原始断面和河宽。急弯若一岸翻到河心对面，先转回弯角的法向，
    /// 再将左右岸交点限制在两侧河段以外。修正写回共享断面，湖岸首尾也只算一次。
    private static func limitRiverBends(_ run: inout [RiverSection], closed: Bool) {
        typealias Point = SIMD2<Float>
        func cross(_ a: Point, _ b: Point) -> Float { a.x * b.y - a.y * b.x }
        func transverse(_ span: Point, _ bank: Point) -> Bool {
            if span == .zero { return true }
            let area = cross(span, bank)
            // 近乎平行的断面在地图远端量化成 Float 可能翻面，与反向断面一起处理。
            return area > 0 && area * area > 0.01 * (span.x * span.x + span.y * span.y)
                * (bank.x * bank.x + bank.y * bank.y)
        }
        func limited(_ section: RiverSection, _ factor: Float) -> Point {
            let v = section.bank * max(0, 0.95 * factor)
            // 夹角过小时，两个岸点在地图坐标下仅剩数个浮点间隔。收为一点，防止取整后反转。
            let precision = max(section.center.x.ulp, section.center.y.ulp)
            return max(abs(v.x), abs(v.y)) < 8 * precision ? .zero : v
        }
        let last = run.count - 1
        guard last > 0 else { return }
        for i in 0..<(closed ? last : run.count) {
            let p = run[i].center
            let incoming = p - run[i == 0 ? (closed ? last - 1 : 0) : i - 1].center
            let outgoing = run[i == last ? last : i + 1].center - p
            let bank = run[i].bank
            if transverse(incoming, bank) && transverse(outgoing, bank) { continue }
            let a = incoming == .zero ? outgoing : incoming
            let b = outgoing == .zero ? incoming : outgoing
            let tangent = a / hypot(a.x, a.y) + b / hypot(b.x, b.y)
            let len = hypot(tangent.x, tangent.y)
            run[i].bank = len < 1e-4 ? .zero : Point(-tangent.y, tangent.x) * (hypot(bank.x, bank.y) / len)
        }
        for i in 0..<last {
            let j = closed && i + 1 == last ? 0 : i + 1
            let span = run[j].center - run[i].center
            let a = run[i].bank, b = run[j].bank
            let turn = abs(cross(a, b))
            guard turn > 0 else { continue }
            // 若两断面的交点落在任一岸内，限制对应的半宽，留 5% 余量防止浮点误差翻面。
            let boundA = cross(span, b), boundB = cross(span, a)
            if boundA <= turn { run[i].bank = limited(run[i], boundA / turn) }
            if boundB <= turn { run[j].bank = limited(run[j], boundB / turn) }
        }
        if closed { run[last].bank = run[0].bank }
    }

    /// FMS_STATE_LINE_WIDTH and FMS_COAST_LINE_WIDTH: 0.25 world units of the original → map units.
    public static let lineWidth: Float = 0.25 / (240.0 / 1600.0)
    public static let coastColor = RGB(hex: 0x5F5F5F)
    /// ORIGINAL_CITY_UNIT (Shapes CityMain, 0.23 world units) and the capital's 1.5×.
    public static let cityUnit: Float = 0.23 / (240.0 / 1600.0)

    /// 舆图山川地貌层（清爽工笔重构）：
    /// 1. 疏朗山脊（h >= 61，36 格间距，仅沿真实高脊落笔，绝不铺满屏幕遮挡国界、城池与军队）；
    /// 青绿山水厚涂手绘地形精灵实例（全 9 类纯 AI 透明地貌，彻底零代码线条山丘与扁平 T 字伞树，随四季流转与局部旱雪实时变色）。
    public struct TerrainStamp: Sendable {
        public enum Kind: Int, Sendable, CaseIterable {
            case mountain = 0
            case mountainSnow = 1
            case forest = 2
            case pine = 3
            case desert = 4
            case hill = 5
            case savanna = 6
            case marsh = 7
            case tundra = 8
        }
        public let x: Float
        public let y: Float
        public let width: Float
        public let height: Float
        public let kind: Kind
        public let flipX: Bool
        public let shade: Float
    }

    /// 依地形海拔与生态群落生成疏密有致、自北向南叠压的全套纯 AI 手绘山峰、丘陵、林海、草原树丛、水乡泽国与大漠沙丘分布。
    public static func terrainStamps(_ map: WorldMap) -> [TerrainStamp] {
        var touchesSea = [Bool](repeating: false, count: map.cellCount)
        for e in map.edges where e.a >= 0 && e.b >= 0 {
            let a = Int(e.a), b = Int(e.b)
            if map.elevation[b] < WorldMap.seaLevel { touchesSea[a] = true }
            if map.elevation[a] < WorldMap.seaLevel { touchesSea[b] = true }
        }
        // 避开主要城池中心，免得高山或密林遮挡王都城圈与城名
        let cityPts: [(Float, Float)] = map.meta.cities.map { ($0.x, $0.y) }
        let cityGrid = UniformGrid2D(
            points: cityPts.map { (Double($0.0), Double($0.1)) },
            minX: 0, minY: 0,
            maxX: Double(max(1, map.width)), maxY: Double(max(1, map.height)),
            targetCellCount: max(64, cityPts.count)
        )
        func nearCity(_ x: Float, _ y: Float, _ r2: Float) -> Bool {
            if cityPts.isEmpty { return false }
            let r = Double(r2.squareRoot())
            let xd = Double(x), yd = Double(y)
            var hit = false
            cityGrid.forEachInBox(minX: xd - r, minY: yd - r, maxX: xd + r, maxY: yd + r) { idx in
                if hit { return }
                let c = cityPts[idx]
                let dx = x - c.0, dy = y - c.1
                if dx * dx + dy * dy < r2 { hit = true }
            }
            return hit
        }
        func gridKey(_ x: Float, _ y: Float, _ step: Float) -> Int64 {
            Int64(floor(x / step)) << 32 | Int64(Int32(floor(y / step))) & 0xFFFF_FFFF
        }
        func grove(_ x: Float, _ y: Float) -> Float {
            sin(x * 0.011 + 1.1) * sin(y * 0.013 + 0.6) + 0.55 * sin((x + y) * 0.0065 + 2.3)
        }
        var mtnGrid = Set<Int64>()
        var woodGrid = Set<Int64>()
        var duneGrid = Set<Int64>()
        var hillGrid = Set<Int64>()
        var stamps = [TerrainStamp]()
        stamps.reserveCapacity(1600)
        // 自北向南排序，使南麓自然遮掩北坡，呈现真实手卷纵深
        let order = (0..<map.cellCount).sorted { map.sites[$0 * 2 + 1] < map.sites[$1 * 2 + 1] }
        for i in order {
            guard !touchesSea[i] else { continue }
            let h = Float(map.elevation[i]), biome = map.biome[i]
            let sx = map.sites[i * 2], sy = map.sites[i * 2 + 1]
            let pick = UInt32(truncatingIfNeeded: i &* 2654435761) >> 16 % 100
            let v1 = Float(i * 37 % 101) / 100
            let v2 = Float(i * 73 % 97) / 97
            let jx = (Float(i * 7919 % 11) - 5) * 0.48
            let jy = (Float(i * 104_729 % 9) - 4) * 0.44
            let x = sx + jx, y = sy + jy
            if h >= 61 {
                if h < 68 && pick < 45 { continue }
                if h >= 68 && pick < 18 { continue }
                if !mtnGrid.insert(gridKey(sx, sy, 36)).inserted { continue }
                if nearCity(x, y, 165) { continue }
                let snow = h >= 72
                let baseW = (17.2 + (h - 60) * 0.36) * (0.86 + v1 * 0.30)
                let baseH = baseW * (0.86 + v2 * 0.14)
                stamps.append(TerrainStamp(x: x, y: y - baseH * 0.16, width: baseW, height: baseH, kind: snow ? .mountainSnow : .mountain, flipX: (i & 1) == 1, shade: 0.90 + v1 * 0.14))
            } else if h >= 22 && biome >= 5 && biome <= 9 {
                if grove(sx, sy) < -0.26 || pick < 24 { continue }
                if !woodGrid.insert(gridKey(sx, sy, 28)).inserted { continue }
                if nearCity(x, y, 135) { continue }
                let isPine = (biome == 9) || (sy < map.height * 0.28 && pick < 55)
                let baseW = (14.8 + v1 * 6.4) * (biome == 7 || biome == 8 ? 1.08 : 1.0)
                let baseH = baseW * 0.90
                stamps.append(TerrainStamp(x: x, y: y - baseH * 0.10, width: baseW, height: baseH, kind: isPine ? .pine : .forest, flipX: (i & 2) == 2, shade: 0.88 + v2 * 0.16))
            } else if h >= 46 {
                // 极简手绘水墨丘陵线稿（彻底替代旧版代码弧线山丘）
                if pick < 54 { continue }
                if mtnGrid.contains(gridKey(sx, sy, 36)) || !hillGrid.insert(gridKey(sx, sy, 32)).inserted { continue }
                if nearCity(x, y, 145) { continue }
                let baseW = 15.8 + v1 * 5.8
                stamps.append(TerrainStamp(x: x, y: y - baseW * 0.06, width: baseW, height: baseW * 0.64, kind: .hill, flipX: (i & 1) == 1, shade: 0.90 + v2 * 0.14))
            } else if h >= Float(WorldMap.seaLevel) + 2 && (biome == 1 || biome == 2) {
                if pick < 52 { continue }
                if !duneGrid.insert(gridKey(sx, sy, 35)).inserted { continue }
                if nearCity(x, y, 140) { continue }
                let baseW = 16.2 + v1 * 6.2
                stamps.append(TerrainStamp(x: x, y: y, width: baseW, height: baseW * 0.68, kind: .desert, flipX: (i & 1) == 1, shade: 0.92 + v2 * 0.12))
            } else if h >= Float(WorldMap.seaLevel) + 2 && biome == 3 {
                // 疏朗手绘水墨林冠（彻底替代旧版扁平 T 字伞树）
                if pick < 58 { continue }
                if !woodGrid.insert(gridKey(sx, sy, 32)).inserted { continue }
                if nearCity(x, y, 135) { continue }
                let baseW = 14.2 + v1 * 5.2
                stamps.append(TerrainStamp(x: x, y: y - baseW * 0.06, width: baseW, height: baseW * 0.78, kind: .savanna, flipX: (i & 2) == 2, shade: 0.90 + v2 * 0.14))
            } else if h >= Float(WorldMap.seaLevel) + 2 && biome == 12 {
                // 江南水乡泽国水纹芦苇线稿
                if pick < 48 { continue }
                if !duneGrid.insert(gridKey(sx, sy, 32)).inserted { continue }
                if nearCity(x, y, 138) { continue }
                let baseW = 15.2 + v1 * 5.4
                stamps.append(TerrainStamp(x: x, y: y, width: baseW, height: baseW * 0.68, kind: .marsh, flipX: (i & 1) == 1, shade: 0.92 + v2 * 0.12))
            } else if h >= Float(WorldMap.seaLevel) + 2 && (biome == 10 || biome == 11) {
                // 极北冰原苔原水墨峰脊
                if pick < 52 { continue }
                if !duneGrid.insert(gridKey(sx, sy, 34)).inserted { continue }
                if nearCity(x, y, 140) { continue }
                let baseW = 15.6 + v1 * 5.8
                stamps.append(TerrainStamp(x: x, y: y, width: baseW, height: baseW * 0.70, kind: .tundra, flipX: (i & 1) == 1, shade: 0.92 + v2 * 0.12))
            }
        }
        return stamps
    }

    /// A pair of soft faces meet at each stroke. Fit the whole mark inside
    /// the original land cell so neither a narrow inlet nor a border leaks ink.
    private static func terrainWash(_ mesh: inout ColoredMesh, map: WorldMap, cell: Int,
                                    gradient: SIMD2<Float>, wind: Float, key: UInt32) -> Bool {
        typealias P = SIMD2<Float>
        let center = P(map.sites[cell*2],map.sites[cell*2+1])
        let start = Int(map.offsets[cell]), end = Int(map.offsets[cell+1])
        guard end-start >= 3, end <= map.vertices.count/2 else { return false }
        var reach2: Float = 64
        var a = P(map.vertices[2*end-2],map.vertices[2*end-1])
        for i in start..<end {
            let b = P(map.vertices[2*i],map.vertices[2*i+1])
            let d = b-a, v = center-a
            let t = max(0,min(1,(v.x*d.x+v.y*d.y)/max(1e-8,d.x*d.x+d.y*d.y)))
            let r = v-d*t
            reach2 = min(reach2,r.x*r.x+r.y*r.y)
            a = b
        }
        guard reach2 >= 1.44 else { return false }
        let biome = map.biome[cell]
        let broad = Float((key>>8)&255)/255
        let skew = Float((key>>16)&255)/255 - 0.5
        let tint = Float((key>>24)&255)/255
        let size = reach2.squareRoot() * (0.70 + broad*0.21)
        var axis = P(cos(wind),sin(wind))
        let rise = hypot(gradient.x,gradient.y)
        if rise > 0.02 {
            var contour = P(-gradient.y,gradient.x)/rise
            if contour.x*axis.x + contour.y*axis.y < 0 { contour = -contour }
            let weight = min(0.87,rise*0.62)
            axis += (contour-axis)*weight
            axis /= max(0.01,hypot(axis.x,axis.y))
        }
        let normal = P(-axis.y,axis.x)
        let anchor = center + normal*(skew*0.16*size)
        func stroke(_ x: Float, _ y: Float, _ span: Float, _ bend: Float, _ breadth: Float,
                    _ lit: RGB, _ dark: RGB, strength: Float, steps: Int = 3) {
            var prev = P.zero, sun = P.zero, shade = P.zero, opacity: Float = 0
            for j in 0...steps {
                let t = 2*Float(j)/Float(steps)-1
                let arch = max(0,1-t*t)
                let line = x + t*span
                let fold = y + bend*arch*(1+skew*t) + t*skew*0.15
                let p = anchor + axis*(line*size) + normal*(fold*size)
                let width = breadth*size*(0.10+arch)
                let light = p - normal*width
                let lee = p + normal*(width*0.58)
                let alpha = arch*strength
                if j > 0 {
                    mesh.slope(prev,p,light,sun,lit,opacity,alpha)
                    mesh.slope(prev,p,lee,shade,dark,opacity*0.91,alpha*0.91)
                }
                prev = p; sun = light; shade = lee; opacity = alpha
            }
        }
        switch biome {
        case 1:
            // Paired crescent ridges vary in span and leeward curvature.
            if key % 13 == 0 && map.elevation[cell] < 48 {
                // Keep the occasional small oasis from the lowland wash.
                mesh.disc(anchor.x,anchor.y,radius:size*0.37,RGB(hex:0x68A7B3),alpha:0.36,sides:9)
                stroke(0,0.29,0.59,-0.09,0.19,RGB(hex:0x739669),RGB(hex:0x4E7454),strength:0.41)
                break
            }
            let sand = RGB(hex:0xDFC796), lee = RGB(hex:0x9C7F52)
            stroke(0,0.13,0.92,-0.23-tint*0.12,0.31,sand,lee,strength:0.43,steps:4)
            if key & 4 == 0 { stroke(skew*0.44,0.42,0.43,-0.13,0.16,sand,lee,strength:0.28,steps:2) }
        case 2:
            // Fractured ochre shelves on cold stony ground.
            let dust = RGB(hex:0xBDAA8C), rock = RGB(hex:0x796D5A)
            stroke(-0.15,0.11,0.68,skew*0.19,0.22,dust,rock,strength:0.43)
            stroke(0.30,-0.26,0.32+tint*0.15,0.04,0.14,dust,rock,strength:0.35,steps:2)
        case 3, 4:
            let meadow = RGB(hex:biome == 3 ? 0xB3AC68 : 0x8BA36B)
            let grass = RGB(hex:biome == 3 ? 0x807946 : 0x5E784B)
            stroke(0,0,0.87,skew*0.32,0.24+broad*0.11,meadow,grass,strength:0.32)
            stroke(0.19,0.30,0.35+tint*0.23,-0.09,0.12,meadow,grass,strength:0.28,steps:2)
            if biome == 4 && key & 8 == 0 {
                stroke(-0.22,-0.35,0.41,0.08,0.13,meadow,grass,strength:0.23,steps:2)
            }
        case 10, 11:
            let snow = RGB(hex:biome == 11 ? 0xDFEEF5 : 0xC4D6D6)
            let slate = RGB(hex:biome == 11 ? 0x89A5B8 : 0x788885)
            stroke(0,0.1,0.89,-0.12+skew*0.18,biome == 11 ? 0.41 : 0.22,snow,slate,strength:0.46)
            stroke(-0.18,0.34,0.37+tint*0.19,skew*0.12,0.13,snow,slate,strength:0.34,steps:2)
        default: return false
        }
        return true
    }

    /// 依照实际高程、邻接和生态绘制固定在地表的笔触。坡面与 GPU 连续晕渲叠加。
    public static func relief(_ map: WorldMap) -> ColoredMesh {
        // 收集真实相邻高点及朝向低地的支脉，只算一次，不随镜头重排。
        let field = MapEngraving.ReliefField(map)
        let cityPts: [(Float, Float)] = map.meta.cities.map { ($0.x, $0.y) }
        let cityGrid = UniformGrid2D(
            points: cityPts.map { (Double($0.0), Double($0.1)) },
            minX: 0, minY: 0,
            maxX: Double(max(1, map.width)), maxY: Double(max(1, map.height)),
            targetCellCount: max(64, cityPts.count)
        )
        func nearCity(_ x: Float, _ y: Float, _ r2: Float) -> Bool {
            if cityPts.isEmpty { return false }
            let r = Double(r2.squareRoot())
            let xd = Double(x), yd = Double(y)
            var hit = false
            cityGrid.forEachInBox(minX: xd - r, minY: yd - r, maxX: xd + r, maxY: yd + r) { idx in
                if hit { return }
                let c = cityPts[idx]
                let dx = x - c.0, dy = y - c.1
                if dx * dx + dy * dy < r2 { hit = true }
            }
            return hit
        }
        func gridKey(_ x: Float, _ y: Float, _ step: Float) -> Int64 {
            Int64(floor(x / step)) << 32 | Int64(Int32(floor(y / step))) & 0xFFFF_FFFF
        }
        func grove(_ x: Float, _ y: Float) -> Float {
            sin(x * 0.011 + 1.2) * sin(y * 0.013 + 0.65) + 0.55 * sin((x + y) * 0.0068 + 2.2)
        }

        // A single world-space field sets the broad wind. Where relief is
        // measurable the local contour takes over. No frame clock or live RNG.
        let seed = map.meta.seed.utf8.reduce(UInt32(2_166_136_261)) { ($0 ^ UInt32($1)) &* 16_777_619 }
        let phase = Float(seed & 1023) * (2*Float.pi/1024)
        let spacing = max(26,(map.width*map.height/1_536).squareRoot())
        var grade = [SIMD2<Float>](repeating:.zero,count:map.cellCount)
        for e in map.edges where e.a >= 0 && e.b >= 0 {
            let a = Int(e.a), b = Int(e.b)
            guard map.isLand(a), map.isLand(b), map.elevation[a] != map.elevation[b] else { continue }
            let d = SIMD2(map.sites[2*b]-map.sites[2*a],map.sites[2*b+1]-map.sites[2*a+1])
            let rise = Float(map.elevation[b])-Float(map.elevation[a])
            let slope = d*(rise/max(1,d.x*d.x+d.y*d.y))
            grade[a] += slope; grade[b] += slope
        }
        let marshWater = RGB(hex: 0x6A999D)
        let marshReed = RGB(hex: 0x557554)

        var woodGrid = Set<Int64>()
        var fineGrid = Set<Int64>()
        var washGrid = Set<Int64>()
        var m = ColoredMesh()

        // 只排序会参加绘制的陆格。以格号打破同纬度的平手。
        let order = (0..<map.cellCount).filter { map.isLand($0) && !field.coastal[$0] }.sorted {
            let y0 = map.sites[$0 * 2 + 1], y1 = map.sites[$1 * 2 + 1]
            return y0 != y1 ? y0 < y1 : $0 < $1
        }
        for i in order {
            let h = Float(map.elevation[i]), biome = map.biome[i]
            let sx = map.sites[i * 2], sy = map.sites[i * 2 + 1]
            let pick = UInt32(truncatingIfNeeded: i &* 2654435761) >> 16 % 100
            let v1 = Float(i * 37 % 101) / 100
            let jx = (Float(i * 7919 % 11) - 5) * 0.48
            let jy = (Float(i * 104_729 % 9) - 4) * 0.42
            let x = sx + jx, y = sy + jy

            // High grasslands, cold deserts and tundra keep both their
            // original hill shading and their own marks on gentler shelves.
            if h >= 48, field.high[i] >= 0, !nearCity(sx,sy,54) {
                field.draw(&m,map:map,cell:i,variant:v1)
            }
            if h >= 22 && ((1...4).contains(biome) || biome == 10 || biome == 11) {
                guard !field.steep[i] else { continue }
                var key = seed ^ (UInt32(truncatingIfNeeded:i) &* 2_654_435_761)
                key = (key ^ (key >> 16)) &* 2_246_822_519
                key ^= key >> 13
                let wave = sin(sy*0.027 + sx*0.011 + phase)
                let drift = cos(sx*0.019 - sy*0.008 + phase)
                let chance = Float(key & 255) / 255
                guard chance < 0.50 + 0.17*wave*drift else { continue }
                let tile = gridKey(sx+spacing*0.31*wave,sy+spacing*0.29*drift,spacing)
                guard !washGrid.contains(tile), !nearCity(sx,sy,144) else { continue }
                let wind = phase + 0.54*wave + 0.32*drift + Float((key>>12)&63)*0.008
                if terrainWash(&m,map:map,cell:i,gradient:grade[i],wind:wind,key:key) { washGrid.insert(tile) }
            } else if h >= 22 && h < 48 && biome >= 5 && biome <= 9 {
                guard grove(sx, sy) > -0.48, pick >= 18, !field.steep[i],
                      !nearCity(sx, sy, 110), woodGrid.insert(gridKey(sx,sy,19)).inserted else { continue }
                MapEngraving.grove(&m, at: .init(sx,sy), radius: min(4.5, field.step * 0.64),
                                   key: i, pine: biome == 9 || (sy < map.height * 0.26 && pick < 55))
            } else if h >= 22 && h < 48 && biome == 12 {
                // 6. 江南水乡泽国：半透明青绿水泊 + 纤细水纹
                if pick < 48 { continue }
                guard fineGrid.insert(gridKey(sx, sy, 32)).inserted else { continue }
                if nearCity(x, y, 135) { continue }
                m.disc(x, y + 1.0, radius: 4.6, marshWater, alpha: 0.21, sides: 10)
                m.smoothPolyline([x - 5.0, y + 1.2, x, y + 0.6, x + 5.0, y + 1.2], width: 0.42, marshWater, alpha: 0.36)
                m.disc(x - 2.6, y - 0.8, radius: 1.5, marshReed, alpha: 0.28, sides: 7)
                m.disc(x + 2.4, y - 0.5, radius: 1.3, marshReed, alpha: 0.26, sides: 7)
            }
        }
        return m
    }

    /// Hill shading: each land cell lit from the north-west by its slope (neighbour elevations), a
    /// factor 0.82…1.14 for its colour. Presentation only.
    public static func hillshade(_ map: WorldMap) -> [Float] {
        var gx = [Float](repeating: 0, count: map.cellCount), gy = gx
        for e in map.edges where e.a >= 0 && e.b >= 0 {
            let a = Int(e.a), b = Int(e.b)
            let dx = map.sites[b * 2] - map.sites[a * 2], dy = map.sites[b * 2 + 1] - map.sites[a * 2 + 1]
            let len = max(0.001, (dx * dx + dy * dy).squareRoot())
            let ha = max(Float(WorldMap.seaLevel), Float(map.elevation[a])), hb = max(Float(WorldMap.seaLevel), Float(map.elevation[b]))
            let s = (hb - ha) / len
            gx[a] += dx / len * s; gy[a] += dy / len * s
            gx[b] += dx / len * s; gy[b] += dy / len * s
        }
        // Light from the upper left: a slope rising towards it is lit, facing away is shaded.
        // 强化西北斜照地形立体起伏明暗（向阳山脊微暖提亮、东南背坡与盆谷微沉蓄影，零额外 GPU 像素开销）。
        let lx: Float = -0.707, ly: Float = -0.707
        return (0..<map.cellCount).map { c in
            guard map.isLand(c) else { return 1 }
            let lit = gx[c] * lx + gy[c] * ly
            return 1 + max(-0.18, min(0.14, lit * 0.165))
        }
    }

    /// Smooth the lighting at shared geometric vertices without blending political ownership.
    /// Built only when the terrain changes; the GPU interpolates the cached vertex colours.
    public static func vertexHillshade(_ map: WorldMap) -> [Float] {
        let cells = hillshade(map)
        var sums: [UInt64: (Float, Int)] = [:]
        func key(_ v: Int) -> UInt64 {
            UInt64(map.vertices[v * 2].bitPattern) << 32 | UInt64(map.vertices[v * 2 + 1].bitPattern)
        }
        for c in 0..<map.cellCount where map.isLand(c) {
            for v in Int(map.offsets[c])..<Int(map.offsets[c + 1]) {
                let k = key(v), old = sums[k] ?? (0, 0)
                sums[k] = (old.0 + cells[c], old.1 + 1)
            }
        }
        return (0..<(map.vertices.count / 2)).map { v in
            guard let sum = sums[key(v)] else { return 1 }
            return sum.0 / Float(sum.1)
        }
    }

    /// 三层清晰国界体系（参考经典大战略地图与宋元古舆图）：
    /// 1. 两侧本国加深色内晕边（沿着各自疆域内侧铺展，彻底区分相邻两国的归属范围）；
    /// 2. 极轻暖宣纸分隔微亮边（防止深色大国相接时颜色互咬）；
    /// 3. 锐利深墨脊国界主线（让国界与省界形成清晰视觉层级，全局整洁分明毫不缭乱）；
    /// `wide` 选中国家则在最顶层叠加鎏金亮晕与醒目朱墨国界。
    public static func outlines(_ map: WorldMap, wide: Set<Int> = []) -> ColoredMesh {
        let lineColors = map.meta.nations.map { RGB(css: $0.line) ?? RGB(0.24, 0.20, 0.16) }
        let fillColors = map.meta.nations.map { RGB(css: $0.color) ?? RGB(0.55, 0.50, 0.45) }
        let frontierInk = RGB(hex: 0x241B13)
        let frontierIvory = RGB(hex: 0xF7EFE0)
        let isletInk = RGB(hex: 0x6D5F4C)
        var m = ColoredMesh()

        // 1. 流畅连续斜接古舆图海岸线（v11.0.0 按地形拓扑缓存，领土易手/选国时零重复 BFS 与曲线平滑开销！）
        let coastShadow = RGB(hex: 0x3A5E68)
        let mainlandInk = RGB(hex: 0x3B2F22)
        let coasts = cachedCoasts(map)
        for loop in coasts.main {
            m.smoothPolyline(loop, width: lineWidth * 1.03, coastShadow, alpha: 0.16)
        }
        for loop in coasts.main {
            m.smoothPolyline(loop, width: lineWidth * 0.59, mainlandInk, alpha: 0.68)
        }
        for loop in coasts.islets {
            m.smoothPolyline(loop, width: lineWidth * 0.42, isletInk, alpha: 0.46)
        }

        let allPairs = boundaries(map)
        let internalLakes = singleOwnerLakes(in: allPairs, map: map)
        var landFrontierLines: [[Float]] = []
        var wastelandFrontierLines: [[Float]] = []
        var emphasisLines: [(lines: [[Float]], color: RGB)] = []

        func ribbonColor(_ n: Int) -> RGB {
            let f = fillColors[n], l = lineColors[n]
            // 结合饱和国色与加深界色，令本国内晕边明艳醒目而不发脏
            return RGB(max(0, min(1, f.r * 0.48 + l.r * 0.52)),
                       max(0, min(1, f.g * 0.48 + l.g * 0.52)),
                       max(0, min(1, f.b * 0.48 + l.b * 0.52)))
        }
        // 2. 各国疆域内侧水彩渐隐晕边（外缘紧贴国界主线、向内平滑渐隐至 0 透明度，零双硬边、零拐角断裂）
        for pair in allPairs {
            let oa = owner(map, pair.a), ob = owner(map, pair.b)
            guard oa != ob else { continue }
            let isLandBorder = oa != nil && ob != nil
            let isWastelandBorder = !isLandBorder && pair.a >= 0 && pair.b >= 0
            let isInternalLake = (pair.a <= -2 && internalLakes.contains(pair.a)) || (pair.b <= -2 && internalLakes.contains(pair.b))
            if isLandBorder {
                landFrontierLines.append(contentsOf: pair.lines)
            } else if isWastelandBorder {
                wastelandFrontierLines.append(contentsOf: pair.lines)
            }
            if let na = oa, na < lineColors.count {
                if wide.contains(na) && !isInternalLake { emphasisLines.append((pair.lines, lineColors[na])) }
                let rc = ribbonColor(na)
                let wRim = isLandBorder ? lineWidth * 1.45 : (isInternalLake ? lineWidth * 0.55 : lineWidth * 1.15)
                let alphaRim: Float = isLandBorder ? 0.32 : (isInternalLake ? 0.10 : 0.24)
                for line in pair.lines {
                    m.innerGradientRibbon(line, width: wRim, side: 1, rc, edgeAlpha: alphaRim, innerAlpha: 0.0)
                }
            }
            if let nb = ob, nb < lineColors.count {
                if wide.contains(nb) && !isInternalLake { emphasisLines.append((pair.lines, lineColors[nb])) }
                let rc = ribbonColor(nb)
                let wRim = isLandBorder ? lineWidth * 1.45 : (isInternalLake ? lineWidth * 0.55 : lineWidth * 1.15)
                let alphaRim: Float = isLandBorder ? 0.32 : (isInternalLake ? 0.10 : 0.24)
                for line in pair.lines {
                    m.innerGradientRibbon(line, width: wRim, side: -1, rc, edgeAlpha: alphaRim, innerAlpha: 0.0)
                }
            }
        }

        // 3. 陆地国界与无人之地边界：无人区外缘古籍柔和羽化 + 陆地双层国界（外衬微光 + 纤细松烟墨线，#180 / #203）
        for line in wastelandFrontierLines {
            m.smoothPolyline(line, width: lineWidth * 1.15, RGB(hex: 0x7A6D5B), alpha: 0.22)
            m.smoothPolyline(line, width: lineWidth * 0.56, RGB(hex: 0x5B4E3F), alpha: 0.52)
        }
        for line in landFrontierLines {
            m.smoothPolyline(line, width: lineWidth * 1.18, frontierIvory, alpha: 0.24)
        }
        for line in landFrontierLines {
            m.smoothPolyline(line, width: lineWidth * 0.78, frontierInk, alpha: 0.92)
        }

        // 4. 选中国家国界置于最顶层：宣金亮边 + 深朱红实线，轮廓清晰聚焦
        if !emphasisLines.isEmpty {
            let halo = RGB(0.99, 0.94, 0.72)
            let focusInk = RGB(hex: 0x175451)
            for item in emphasisLines {
                for line in item.lines { m.smoothPolyline(line, width: lineWidth * 2.75, halo, alpha: 0.54) }
            }
            for item in emphasisLines {
                let c = RGB(item.color.r * 0.35 + focusInk.r * 0.65, item.color.g * 0.35 + focusInk.g * 0.65, item.color.b * 0.35 + focusInk.b * 0.65)
                for line in item.lines { m.smoothPolyline(line, width: lineWidth * 1.35, c, alpha: 1) }
            }
        }
        return m
    }

    /// v37.0.0 Stage C1：解析 SDF 国界/海岸线斜接顶点流（每顶点 8 Float：`x, y, across, mode, r, g, b, a`），
    /// 供 Metal `borderSdfVertex`/`borderSdfFragment` 做全焦段 `fwidth` 解析抗锯齿与水彩柔边渐隐。
    public struct BorderRibbonMesh: Sendable {
        public var vertices: [Float] = []
        public init() {}

        @inline(__always)
        private mutating func vertex(_ x: Float, _ y: Float, _ across: Float, _ mode: Float, _ color: RGB, _ alpha: Float) {
            vertices.append(x); vertices.append(y)
            vertices.append(across); vertices.append(mode)
            vertices.append(color.r); vertices.append(color.g); vertices.append(color.b); vertices.append(alpha)
        }

        /// 每个结点共用一次外扩。只限制斜接的长度仍会在短边内侧折返，
        /// 因此还需让两条端点法线的交点落在整条色带以外。
        private static func strip(_ points: [Float], radius: Float) -> (pts: [SIMD2<Float>], offsets: [SIMD2<Float>])? {
            guard points.count >= 4, points.count.isMultiple(of: 2), radius.isFinite, radius > 0 else { return nil }
            var pts = [SIMD2<Float>]()
            pts.reserveCapacity(points.count / 2)
            for i in stride(from: 0, to: points.count, by: 2) {
                let p = SIMD2(points[i], points[i + 1])
                guard p.x.isFinite, p.y.isFinite else { return nil }
                if let last = pts.last, abs(p.x - last.x) < 0.0001, abs(p.y - last.y) < 0.0001 { continue }
                pts.append(p)
            }
            let last = pts.count - 1
            guard last >= 1 else { return nil }
            let closed = last >= 2 && pts[0] == pts[last]
            var normals = [SIMD2<Float>]()
            normals.reserveCapacity(last)
            for i in 0..<last {
                let d = pts[i + 1] - pts[i]
                let length = (d.x * d.x + d.y * d.y).squareRoot()
                guard length.isFinite, length > 0 else { return nil }
                normals.append(SIMD2(-d.y, d.x) / length)
            }
            var offsets = [SIMD2<Float>]()
            offsets.reserveCapacity(pts.count)
            for i in 0...last {
                let prev = normals[i > 0 ? i - 1 : (closed ? last - 1 : 0)]
                let next = normals[i < last ? i : (closed ? 0 : last - 1)]
                let sum = prev + next
                let length = (sum.x * sum.x + sum.y * sum.y).squareRoot()
                // 回头线收束到原锚点，避免选择任一侧法线造成反向突刺。
                if length < 0.001 { offsets.append(.zero); continue }
                let unit = sum / length
                offsets.append(unit * (radius * min(1.45, 2 / length)))
            }
            @inline(__always)
            func cross(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Float { a.x * b.y - a.y * b.x }
            for i in 0..<last {
                let d = pts[i + 1] - pts[i], a = offsets[i], b = offsets[i + 1]
                let turn = abs(cross(a, b))
                let room = max(0, min(cross(d, a), cross(d, b))) * 0.90
                if turn > room {
                    // 端点共用。后续相邻段只会进一步缩短它，不能重新引入翻面。
                    let factor = room / turn
                    offsets[i] *= factor
                    offsets[i + 1] *= factor
                    if closed {
                        if i == 0 { offsets[last] = offsets[0] }
                        if i + 1 == last { offsets[0] = offsets[last] }
                    }
                }
            }
            return (pts, offsets)
        }

        /// 两个方法均按 A左、A右、B左、B左、A右、B右写入。Metal 依此恢复锚点，限宽时不偏移中心线。
        public mutating func strokePolyline(_ points: [Float], width: Float, _ color: RGB, alpha: Float) {
            strokePolyline(points, width:width, color, alpha:alpha, lakeEdges:[])
        }

        /// Mode 2 adds lake-specific ink within the same six-vertex strip.
        /// Keep the raw centre and both shared endpoints, including at islands.
        fileprivate mutating func strokePolyline(_ points: [Float], width: Float, _ color: RGB, alpha: Float,
                                                 lakeEdges: Set<SIMD4<Float>>) {
            guard alpha.isFinite, let (pts, offsets) = Self.strip(points, radius: width * 0.92) else { return }
            if vertices.isEmpty { vertices.reserveCapacity((pts.count - 1) * 48) }
            for i in 0..<(pts.count - 1) {
                let a = pts[i], b = pts[i+1]
                let mode: Float = !lakeEdges.isEmpty && lakeEdges.contains(SIMD4(a.x,a.y,b.x,b.y)) ? 2 : 0
                let l0 = a + offsets[i], r0 = a - offsets[i]
                let l1 = pts[i + 1] + offsets[i + 1], r1 = pts[i + 1] - offsets[i + 1]
                vertex(l0.x, l0.y, -1, mode, color, alpha)
                vertex(r0.x, r0.y,  1, mode, color, alpha)
                vertex(l1.x, l1.y, -1, mode, color, alpha)
                vertex(l1.x, l1.y, -1, mode, color, alpha)
                vertex(r0.x, r0.y,  1, mode, color, alpha)
                vertex(r1.x, r1.y,  1, mode, color, alpha)
            }
        }

        public mutating func innerGradientRibbon(_ points: [Float], width: Float, side: Float, _ color: RGB, edgeAlpha: Float) {
            guard side.isFinite, side != 0, edgeAlpha.isFinite, let (pts, offsets) = Self.strip(points, radius: width) else { return }
            if vertices.isEmpty { vertices.reserveCapacity((pts.count - 1) * 48) }
            let sign: Float = side > 0 ? 1 : -1
            for i in 0..<(pts.count - 1) {
                let p0 = pts[i], p1 = pts[i + 1]
                let q0 = p0 + offsets[i] * sign, q1 = p1 + offsets[i + 1] * sign
                vertex(p0.x, p0.y, 0, 1, color, edgeAlpha)
                vertex(q0.x, q0.y, 1, 1, color, edgeAlpha)
                vertex(p1.x, p1.y, 0, 1, color, edgeAlpha)
                vertex(p1.x, p1.y, 0, 1, color, edgeAlpha)
                vertex(q0.x, q0.y, 1, 1, color, edgeAlpha)
                vertex(q1.x, q1.y, 1, 1, color, edgeAlpha)
            }
        }

    }

    /// v37.0.0 Stage C1：纯地形静态海岸线解析 SDF 缓冲（全对局仅建一次，领土易手/选中列国 0 成本永不重建）。
    public static func sdfCoastOutlines(_ map: WorldMap) -> BorderRibbonMesh {
        sdfCoastOutlines(map, lakeCells:InlandWater.displayLakeCells(map))
    }

    private static func sdfCoastOutlines(_ map: WorldMap, lakeCells: [Int]) -> BorderRibbonMesh {
        // Reuse the basin classification from the water fill. Exact directed
        // segments avoid identifying an adjacent sea or a fork as inland water.
        let lakes = Set(lakeCells)
        var lakeEdges = Set<SIMD4<Float>>()
        if !lakes.isEmpty {
            for edge in map.edges {
                let a = Int(edge.a), b = Int(edge.b)
                guard a >= 0, b >= 0, a < map.cellCount, b < map.cellCount,
                      map.isLand(a) != map.isLand(b), lakes.contains(map.isLand(a) ? b : a) else { continue }
                let side = BorderCurve.facing(edge,firstIsA:map.isLand(a),map:map)
                lakeEdges.insert(SIMD4(side.x1,side.y1,side.x2,side.y2))
            }
        }
        let coastShadow = RGB(hex: 0x3A5E68)
        let mainlandInk = RGB(hex: 0x3B2F22)
        let isletInk = RGB(hex: 0x6D5F4C)
        var m = BorderRibbonMesh()
        let coasts = cachedCoasts(map)
        for loop in coasts.main {
            m.strokePolyline(loop, width: lineWidth * 1.03, coastShadow, alpha: 0.16, lakeEdges:lakeEdges)
        }
        for loop in coasts.main {
            m.strokePolyline(loop, width: lineWidth * 0.59, mainlandInk, alpha: 0.68, lakeEdges:lakeEdges)
        }
        for loop in coasts.islets {
            m.strokePolyline(loop, width: lineWidth * 0.42, isletInk, alpha: 0.46, lakeEdges:lakeEdges)
        }
        return m
    }

    /// v37.0.0 Stage C1：纯动态列国疆界解析 SDF 缓冲（剥离静态海岸线，疆域变动时顶点构建与上传直降 55%–70%）。
    public static func sdfFrontierOutlines(_ map: WorldMap, wide: Set<Int> = []) -> BorderRibbonMesh {
        let lineColors = map.meta.nations.map { RGB(css: $0.line) ?? RGB(0.24, 0.20, 0.16) }
        let fillColors = map.meta.nations.map { RGB(css: $0.color) ?? RGB(0.55, 0.50, 0.45) }
        let frontierInk = RGB(hex: 0x241B13)
        let frontierIvory = RGB(hex: 0xF7EFE0)
        var m = BorderRibbonMesh()

        let allPairs = boundaries(map)
        let internalLakes = singleOwnerLakes(in: allPairs, map: map)
        var landFrontierLines: [[Float]] = []
        var wastelandFrontierLines: [[Float]] = []
        var emphasisLines: [(lines: [[Float]], color: RGB)] = []

        func ribbonColor(_ n: Int) -> RGB {
            let f = fillColors[n], l = lineColors[n]
            return RGB(max(0, min(1, f.r * 0.48 + l.r * 0.52)),
                       max(0, min(1, f.g * 0.48 + l.g * 0.52)),
                       max(0, min(1, f.b * 0.48 + l.b * 0.52)))
        }
        for pair in allPairs {
            let oa = owner(map, pair.a), ob = owner(map, pair.b)
            guard oa != ob else { continue }
            let isLandBorder = oa != nil && ob != nil
            let isWastelandBorder = !isLandBorder && pair.a >= 0 && pair.b >= 0
            let isInternalLake = (pair.a <= -2 && internalLakes.contains(pair.a)) || (pair.b <= -2 && internalLakes.contains(pair.b))
            if isLandBorder {
                landFrontierLines.append(contentsOf: pair.lines)
            } else if isWastelandBorder {
                wastelandFrontierLines.append(contentsOf: pair.lines)
            }
            if let na = oa, na < lineColors.count {
                if wide.contains(na) && !isInternalLake { emphasisLines.append((pair.lines, lineColors[na])) }
                let rc = ribbonColor(na)
                let wRim = isLandBorder ? lineWidth * 1.45 : (isInternalLake ? lineWidth * 0.55 : lineWidth * 1.15)
                let alphaRim: Float = isLandBorder ? 0.32 : (isInternalLake ? 0.10 : 0.24)
                for line in pair.lines {
                    m.innerGradientRibbon(line, width: wRim, side: 1, rc, edgeAlpha: alphaRim)
                }
            }
            if let nb = ob, nb < lineColors.count {
                if wide.contains(nb) && !isInternalLake { emphasisLines.append((pair.lines, lineColors[nb])) }
                let rc = ribbonColor(nb)
                let wRim = isLandBorder ? lineWidth * 1.45 : (isInternalLake ? lineWidth * 0.55 : lineWidth * 1.15)
                let alphaRim: Float = isLandBorder ? 0.32 : (isInternalLake ? 0.10 : 0.24)
                for line in pair.lines {
                    m.innerGradientRibbon(line, width: wRim, side: -1, rc, edgeAlpha: alphaRim)
                }
            }
        }

        for line in wastelandFrontierLines {
            m.strokePolyline(line, width: lineWidth * 1.15, RGB(hex: 0x7A6D5B), alpha: 0.22)
            m.strokePolyline(line, width: lineWidth * 0.56, RGB(hex: 0x5B4E3F), alpha: 0.52)
        }
        for line in landFrontierLines {
            m.strokePolyline(line, width: lineWidth * 1.18, frontierIvory, alpha: 0.24)
        }
        for line in landFrontierLines {
            m.strokePolyline(line, width: lineWidth * 0.78, frontierInk, alpha: 0.92)
        }

        if !emphasisLines.isEmpty {
            let halo = RGB(0.99, 0.94, 0.72)
            let focusInk = RGB(hex: 0x175451)
            for item in emphasisLines {
                for line in item.lines { m.strokePolyline(line, width: lineWidth * 2.75, halo, alpha: 0.54) }
            }
            for item in emphasisLines {
                let c = RGB(item.color.r * 0.35 + focusInk.r * 0.65, item.color.g * 0.35 + focusInk.g * 0.65, item.color.b * 0.35 + focusInk.b * 0.65)
                for line in item.lines { m.strokePolyline(line, width: lineWidth * 1.35, c, alpha: 1) }
            }
        }
        return m
    }

    /// v38.0.2 增量局部国界缓存：按省界对缓存顶点片段并建 `province -> [pairIndices]` 倒排索引。
    /// 交战期间 1–48 个州易主时仅重算与脏州相邻的少量边界段（通常 6–60 对），不再每次扫描全图 1,500–4,000 对省界！
    public final class IncrementalFrontierCache: @unchecked Sendable {
        // 领土易主和手选边界可同时在不同后台队列提交，同一份增量缓存串行写入。
        private let updateLock = NSLock()
        private let pairs: [(a: Int, b: Int, lines: [[Float]])]
        private let pairsByProvince: [[Int]]
        private let pairsByLake: [Int: [Int]]
        private let lakePairIndices: [Int]
        private var landSegments: [[Float]]
        private var wasteSegments: [[Float]]
        private var ribbonSegments: [[Float]]
        private var emphSegments: [[Float]]
        private var owners: [Int]
        private var lineKey: [String]
        private var wide: Set<Int>
        private var internalLakes: Set<Int> = []
        private var initialized = false

        public init(map: WorldMap) {
            let all = MapLayers.boundaries(map)
            self.pairs = all
            let pCount = map.meta.provinces.count
            var byProv = [[Int]](repeating: [], count: pCount)
            var byLake = [Int: [Int]]()
            var lakeIdxs = [Int]()
            for (idx, pair) in all.enumerated() {
                if pair.a >= 0 && pair.a < pCount { byProv[pair.a].append(idx) }
                if pair.b >= 0 && pair.b < pCount { byProv[pair.b].append(idx) }
                if pair.a <= -2 && pair.b >= 0 {
                    byLake[pair.a, default: []].append(idx)
                    lakeIdxs.append(idx)
                } else if pair.b <= -2 && pair.a >= 0 {
                    byLake[pair.b, default: []].append(idx)
                    lakeIdxs.append(idx)
                }
            }
            self.pairsByProvince = byProv
            self.pairsByLake = byLake
            self.lakePairIndices = lakeIdxs
            self.landSegments = [[Float]](repeating: [], count: all.count)
            self.wasteSegments = [[Float]](repeating: [], count: all.count)
            self.ribbonSegments = [[Float]](repeating: [], count: all.count)
            self.emphSegments = [[Float]](repeating: [], count: all.count)
            self.owners = []
            self.lineKey = []
            self.wide = []
        }

        private func buildPair(_ idx: Int, map: WorldMap, lineColors: [RGB], fillColors: [RGB], wide: Set<Int>, internalLakes: Set<Int>) {
            let pair = pairs[idx]
            let oa = MapLayers.owner(map, pair.a), ob = MapLayers.owner(map, pair.b)
            guard oa != ob else {
                landSegments[idx] = []
                wasteSegments[idx] = []
                ribbonSegments[idx] = []
                emphSegments[idx] = []
                return
            }
            let frontierInk = RGB(hex: 0x241B13)
            let frontierIvory = RGB(hex: 0xF7EFE0)
            let isLandBorder = oa != nil && ob != nil
            let isWastelandBorder = !isLandBorder && pair.a >= 0 && pair.b >= 0
            let isInternalLake = (pair.a <= -2 && internalLakes.contains(pair.a)) || (pair.b <= -2 && internalLakes.contains(pair.b))

            @inline(__always)
            func ribbonColor(_ n: Int) -> RGB {
                let f = fillColors[n], l = lineColors[n]
                return RGB(max(0, min(1, f.r * 0.48 + l.r * 0.52)),
                           max(0, min(1, f.g * 0.48 + l.g * 0.52)),
                           max(0, min(1, f.b * 0.48 + l.b * 0.52)))
            }
            var rib = BorderRibbonMesh()
            var emp = BorderRibbonMesh()
            let halo = RGB(0.99, 0.94, 0.72)
            let focusInk = RGB(hex: 0x175451)
            if let na = oa, na < lineColors.count {
                let rc = ribbonColor(na)
                let wRim = isLandBorder ? MapLayers.lineWidth * 1.45 : (isInternalLake ? MapLayers.lineWidth * 0.55 : MapLayers.lineWidth * 1.15)
                let alphaRim: Float = isLandBorder ? 0.32 : (isInternalLake ? 0.10 : 0.24)
                for line in pair.lines {
                    rib.innerGradientRibbon(line, width: wRim, side: 1, rc, edgeAlpha: alphaRim)
                }
                if wide.contains(na) && !isInternalLake {
                    let col = lineColors[na]
                    let c = RGB(col.r * 0.35 + focusInk.r * 0.65, col.g * 0.35 + focusInk.g * 0.65, col.b * 0.35 + focusInk.b * 0.65)
                    for line in pair.lines { emp.strokePolyline(line, width: MapLayers.lineWidth * 2.75, halo, alpha: 0.54) }
                    for line in pair.lines { emp.strokePolyline(line, width: MapLayers.lineWidth * 1.35, c, alpha: 1) }
                }
            }
            if let nb = ob, nb < lineColors.count {
                let rc = ribbonColor(nb)
                let wRim = isLandBorder ? MapLayers.lineWidth * 1.45 : (isInternalLake ? MapLayers.lineWidth * 0.55 : MapLayers.lineWidth * 1.15)
                let alphaRim: Float = isLandBorder ? 0.32 : (isInternalLake ? 0.10 : 0.24)
                for line in pair.lines {
                    rib.innerGradientRibbon(line, width: wRim, side: -1, rc, edgeAlpha: alphaRim)
                }
                if wide.contains(nb) && !isInternalLake {
                    let col = lineColors[nb]
                    let c = RGB(col.r * 0.35 + focusInk.r * 0.65, col.g * 0.35 + focusInk.g * 0.65, col.b * 0.35 + focusInk.b * 0.65)
                    for line in pair.lines { emp.strokePolyline(line, width: MapLayers.lineWidth * 2.75, halo, alpha: 0.54) }
                    for line in pair.lines { emp.strokePolyline(line, width: MapLayers.lineWidth * 1.35, c, alpha: 1) }
                }
            }
            var land = BorderRibbonMesh()
            var waste = BorderRibbonMesh()
            if isLandBorder {
                for line in pair.lines { land.strokePolyline(line, width: MapLayers.lineWidth * 1.18, frontierIvory, alpha: 0.24) }
                for line in pair.lines { land.strokePolyline(line, width: MapLayers.lineWidth * 0.78, frontierInk, alpha: 0.92) }
            } else if isWastelandBorder {
                for line in pair.lines {
                    waste.strokePolyline(line, width: MapLayers.lineWidth * 1.15, RGB(hex: 0x7A6D5B), alpha: 0.22)
                    waste.strokePolyline(line, width: MapLayers.lineWidth * 0.56, RGB(hex: 0x5B4E3F), alpha: 0.52)
                }
            }
            ribbonSegments[idx] = rib.vertices
            wasteSegments[idx] = waste.vertices
            landSegments[idx] = land.vertices
            emphSegments[idx] = emp.vertices
        }

        /// 按变更州增量修补受影响边界段并拼出紧凑顶点流（变更州为空且色板未变时直接复用）。
        public func update(map: WorldMap, changedProvinces: [Int]?, wide nextWide: Set<Int>) -> [Float] {
            updateLock.lock()
            defer { updateLock.unlock() }
            let lineColors = map.meta.nations.map { RGB(css: $0.line) ?? RGB(0.24, 0.20, 0.16) }
            let fillColors = map.meta.nations.map { RGB(css: $0.color) ?? RGB(0.55, 0.50, 0.45) }
            let nextLineKey = map.meta.nations.map { "\($0.line)|\($0.color)" }
            let nextOwners = map.meta.provinces.map(\.nation)
            let nextInternalLakes = lakePairIndices.isEmpty
                ? Set<Int>()
                : MapLayers.singleOwnerLakes(in: pairs, indices: lakePairIndices, map: map)
            let fullRebuild = !initialized
                || changedProvinces == nil
                || nextLineKey != lineKey
                || nextWide != wide
                || nextOwners.count != owners.count
                || (changedProvinces?.count ?? 0) > 64

            if fullRebuild {
                for idx in pairs.indices {
                    buildPair(idx, map: map, lineColors: lineColors, fillColors: fillColors, wide: nextWide, internalLakes: nextInternalLakes)
                }
                initialized = true
            } else if let dirty = changedProvinces, !dirty.isEmpty || owners != nextOwners {
                var touched = Set<Int>()
                // 可见画面已丢弃的较早计算仍可能写过此缓存，核对实际持有者再做增量。
                for p in owners.indices where owners[p] != nextOwners[p] {
                    for pidx in pairsByProvince[p] { touched.insert(pidx) }
                }
                touched.reserveCapacity(dirty.count * 6)
                for p in dirty where p >= 0 && p < pairsByProvince.count {
                    for pidx in pairsByProvince[p] { touched.insert(pidx) }
                }
                if nextInternalLakes != internalLakes {
                    for lake in internalLakes.symmetricDifference(nextInternalLakes) {
                        for pidx in pairsByLake[lake] ?? [] { touched.insert(pidx) }
                    }
                }
                for pidx in touched {
                    buildPair(pidx, map: map, lineColors: lineColors, fillColors: fillColors, wide: nextWide, internalLakes: nextInternalLakes)
                }
            }
            owners = nextOwners
            lineKey = nextLineKey
            wide = nextWide
            internalLakes = nextInternalLakes

            var totalFloats = 0
            for i in pairs.indices {
                totalFloats += ribbonSegments[i].count + wasteSegments[i].count + landSegments[i].count + emphSegments[i].count
            }
            var out = [Float]()
            out.reserveCapacity(totalFloats)
            for seg in ribbonSegments where !seg.isEmpty { out.append(contentsOf: seg) }
            for seg in wasteSegments where !seg.isEmpty { out.append(contentsOf: seg) }
            for seg in landSegments where !seg.isEmpty { out.append(contentsOf: seg) }
            for seg in emphSegments where !seg.isEmpty { out.append(contentsOf: seg) }
            return out
        }
    }
    static func owner(_ map: WorldMap, _ province: Int) -> Int? {
        guard province >= 0, province < map.meta.provinces.count else { return nil }
        let n = map.meta.provinces[province].nation
        return n >= 0 && n < map.meta.nations.count ? n : nil
    }
    /// v38.8.3：统计仅由单一国家（或无主地）包围的封闭内陆湖哨兵值（`<= -2`）。
    /// 单国全包内陆湖（太湖/鄱阳湖/洞庭湖/青海湖等）选中时不画粗朱红国界强调圈，跨国共享湖（里海/五大湖等）仍保留高亮。
    private static func singleOwnerLakes(in pairs: [(a: Int, b: Int, lines: [[Float]])], map: WorldMap) -> Set<Int> {
        singleOwnerLakes(in: pairs, indices: pairs.indices, map: map)
    }

    private static func singleOwnerLakes<C: Collection>(
        in pairs: [(a: Int, b: Int, lines: [[Float]])],
        indices: C,
        map: WorldMap
    ) -> Set<Int> where C.Element == Int {
        var lakeState = [Int: Int]()
        for idx in indices {
            let pair = pairs[idx]
            let lake: Int
            let landProv: Int
            if pair.a <= -2 && pair.b >= 0 {
                lake = pair.a; landProv = pair.b
            } else if pair.b <= -2 && pair.a >= 0 {
                lake = pair.b; landProv = pair.a
            } else {
                continue
            }
            guard let o = owner(map, landProv) else {
                if lakeState[lake] == nil { lakeState[lake] = -1 }
                continue
            }
            if let prev = lakeState[lake] {
                if prev == -1 { lakeState[lake] = o }
                else if prev != o { lakeState[lake] = -2 }
            } else {
                lakeState[lake] = o
            }
        }
        var out = Set<Int>()
        for (lake, state) in lakeState where state != -2 {
            out.insert(lake)
        }
        return out
    }

    /// Every boundary between two provinces (or a province and open sea `−1`, or an enclosed inland lake `<= −2`),
    /// Each path runs with side a at its positive normal. Cell fill, selection and the line share the same edges.
    public static func boundaries(_ map: WorldMap) -> [(a: Int, b: Int, lines: [[Float]])] {
        let key = GeometryKey(map, includeProvinces: true)
        boundaryLock.lock()
        if let c = boundaryCache, c.key == key { boundaryLock.unlock(); return c.value }
        boundaryLock.unlock()

        // 识别完全被陆地包围、未触碰地图外框且格数 <= 64 的封闭内陆湖（哨兵值 `-(2 + lakeIdx)`，外海仍为 `-1`）
        let edgeEps: Float = max(1.0, min(map.width, map.height) * 0.002)
        var waterAdj = [[Int]](repeating: [], count: map.cellCount)
        var touchesOuter = [Bool](repeating: false, count: map.cellCount)
        for e in map.edges {
            let a = Int(e.a), b = Int(e.b)
            let aValid = a >= 0 && a < map.cellCount
            let bValid = b >= 0 && b < map.cellCount
            let onFrame = e.x1 <= edgeEps || e.x2 <= edgeEps || e.x1 >= map.width - edgeEps || e.x2 >= map.width - edgeEps
                || e.y1 <= edgeEps || e.y2 <= edgeEps || e.y1 >= map.height - edgeEps || e.y2 >= map.height - edgeEps
            if aValid && !map.isLand(a) {
                if !bValid || onFrame { touchesOuter[a] = true }
                else if !map.isLand(b) { waterAdj[a].append(b) }
            }
            if bValid && !map.isLand(b) {
                if !aValid || onFrame { touchesOuter[b] = true }
                else if !map.isLand(a) { waterAdj[b].append(a) }
            }
        }
        var compOf = [Int](repeating: -1, count: map.cellCount)
        var compSize = [Int]()
        var compOuter = [Bool]()
        var maxWaterSize = 0
        for c in 0..<map.cellCount where !map.isLand(c) && compOf[c] < 0 {
            let cid = compSize.count
            var q = [c], head = 0
            var outer = touchesOuter[c]
            compOf[c] = cid
            while head < q.count {
                let cur = q[head]; head += 1
                if touchesOuter[cur] { outer = true }
                for nb in waterAdj[cur] where compOf[nb] < 0 {
                    compOf[nb] = cid
                    q.append(nb)
                }
            }
            compSize.append(q.count)
            compOuter.append(outer)
            if q.count > maxWaterSize { maxWaterSize = q.count }
        }
        var compToLake = [Int](repeating: -1, count: compSize.count)
        var nextLakeId = 0
        for cid in 0..<compSize.count where !compOuter[cid] && compSize[cid] < maxWaterSize && compSize[cid] <= 64 {
            compToLake[cid] = nextLakeId
            nextLakeId += 1
        }

        func side(_ cell: Int32) -> Int {
            let c = Int(cell)
            guard c >= 0, c < map.cellCount else { return -1 }
            if map.isLand(c) { return Int(map.province[c]) }
            let cid = compOf[c]
            if cid >= 0, compToLake[cid] >= 0 { return -(2 + compToLake[cid]) }
            return -1
        }
        var groups = [Int64: [BorderCurve.Segment]]()
        for edge in map.edges {
            let a = side(edge.a), b = side(edge.b)
            guard a != b, a >= 0 || b >= 0 else { continue }
            let lo = min(a, b), hi = max(a, b)
            let packed = (Int64(Int32(lo)) << 32) | Int64(UInt32(bitPattern: Int32(hi)))
            groups[packed, default: []].append(BorderCurve.facing(edge, firstIsA: a == lo, map: map))
        }
        let value = groups.keys.sorted().map { k -> (a: Int, b: Int, lines: [[Float]]) in
            (Int(Int32(truncatingIfNeeded: k >> 32)), Int(Int32(truncatingIfNeeded: k & 0xFFFF_FFFF)), BorderCurve.anchored(groups[k] ?? []))
        }
        boundaryLock.lock(); boundaryCache = (key, value); boundaryLock.unlock()
        return value
    }
    /// 保留一份写时复制快照。同一世界可直接复用数组存储，重载或编辑后逐值核对。
    /// 省份易主不改变几何。换图即使格数相同，边的坐标或任意一格海拔不同也会失效。
    fileprivate struct GeometryKey: Equatable, Sendable {
        let width: Float, height: Float
        let edges: [WorldMap.Edge]
        let sites: [Float]
        let elevation: [Int16]
        let province: [Int32]
        let provinceCount: Int
        init(_ map: WorldMap, includeProvinces: Bool) {
            width = map.width
            height = map.height
            edges = map.edges
            sites = map.sites
            elevation = map.elevation
            province = includeProvinces ? map.province : []
            provinceCount = includeProvinces ? map.meta.provinces.count : 0
        }
    }
    private static var boundaryCache: (key: GeometryKey, value: [(a: Int, b: Int, lines: [[Float]])])?
    private static var coastCache: (key: GeometryKey, value: (main: [[Float]], islets: [[Float]]))?
    private static let boundaryLock = NSLock()

    /// 显式清空静态边界与海岸线几何缓存（切世界/取消建图/进入 120K 冷建图前调用，压低峰值内存）。
    public static func clearStaticCaches() {
        boundaryLock.lock()
        boundaryCache = nil
        coastCache = nil
        boundaryLock.unlock()
    }

    /// 按地形拓扑缓存大陆与海岛海岸线曲线（仅在海陆网格变化时重建，领土变动/选中列国时 O(1) 命中）。
    private static func cachedCoasts(_ map: WorldMap) -> (main: [[Float]], islets: [[Float]]) {
        let key = GeometryKey(map, includeProvinces: false)
        boundaryLock.lock()
        if let c = coastCache, c.key == key { boundaryLock.unlock(); return c.value }
        boundaryLock.unlock()

        var landComp = [Int](repeating: -1, count: map.cellCount)
        var compSizes = [Int]()
        var landAdj = [[Int]](repeating: [], count: map.cellCount)
        for e in map.edges where e.a >= 0 && e.b >= 0 {
            let a = Int(e.a), b = Int(e.b)
            if map.isLand(a) && map.isLand(b) { landAdj[a].append(b); landAdj[b].append(a) }
        }
        for c in 0..<map.cellCount where map.isLand(c) && landComp[c] < 0 {
            let cid = compSizes.count
            var q = [c], head = 0
            landComp[c] = cid
            while head < q.count {
                let cur = q[head]; head += 1
                for nb in landAdj[cur] where landComp[nb] < 0 { landComp[nb] = cid; q.append(nb) }
            }
            compSizes.append(q.count)
        }
        var mainCoastSegs = [BorderCurve.Segment]()
        var isletCoastSegs = [BorderCurve.Segment]()
        for e in map.edges where e.a >= 0 && e.b >= 0 {
            let a = Int(e.a), b = Int(e.b)
            let la = map.isLand(a), lb = map.isLand(b)
            guard la != lb else { continue }
            let landCell = la ? a : b
            let isIslet = landComp[landCell] >= 0 && compSizes[landComp[landCell]] <= 14
            if isIslet {
                isletCoastSegs.append(BorderCurve.facing(e, firstIsA: la, map: map))
            } else {
                mainCoastSegs.append(BorderCurve.facing(e, firstIsA: la, map: map))
            }
        }
        let value = (main: BorderCurve.anchored(mainCoastSegs),
                     islets: BorderCurve.anchored(isletCoastSegs))
        boundaryLock.lock(); coastCache = (key, value); boundaryLock.unlock()
        return value
    }

    /// The heavy map layers of one world, built off the main thread (world generation, loading) and
    /// handed to the renderer, which otherwise built them on the main thread as the map appeared —
    /// the hitch right after 创建世界. `key` ties them to the exact geometry and ownership.
    /// v16.3.0：新增预建 `rivers` 与 `scrollFrame`，并将 10 项重型矢量图层改为全核并发构建（耗时直降 65%+）。
    public struct Prepared: Sendable {
        public let key: String
        fileprivate let geometry: GeometryKey
        public func matches(_ map: WorldMap) -> Bool {
            key == MapLayers.key(map) && geometry == GeometryKey(map, includeProvinces: true)
        }
        public let provinceLines: [Float], relief: [Float], outlines: [Float], icons: [Float]
        public let sdfCoasts: [Float], sdfFrontiers: [Float]
        public let ornaments: [Float], fine: [Float], sea: [UInt8]
        public let postRoadStart: Int
        public let lakes: [UInt8]
        /// RevealFields.swift.
        public let reveal: [Float]
        public let rivers: [Float]
        public let scrollFrame: [Float]
    }
    public static func key(_ map: WorldMap) -> String {
        "\(map.cellCount)|\(map.meta.provinces.count)|\(map.width)x\(map.height)|\(map.rivers.count)|\(map.meta.cities.count)|"
            + map.meta.provinces.map { String($0.nation) }.joined(separator: ",") + "|" + map.meta.nations.map(\.line).joined(separator: ",")
    }
    public static func prepare(_ map: WorldMap) -> Prepared {
        // swiftlint:disable:next force_try
        return try! prepare(map, cancelFlag: nil)
    }

    public static func prepare(_ map: WorldMap, cancelFlag: CancellationFlag?) throws -> Prepared {
        try cancelFlag?.throwIfCancelled()
        let k = key(map)
        // 先单次预热共享边界与海岸拓扑缓存，避免多线程竞态重复构建
        _ = boundaries(map)
        try cancelFlag?.throwIfCancelled()
        _ = cachedCoasts(map)
        try cancelFlag?.throwIfCancelled()
        let cells = InlandWater.displayLakeCells(map)
        let mouths = RiverMouth.find(map, lakes: Set(cells))
        try cancelFlag?.throwIfCancelled()
        #if canImport(Darwin)
        let lock = NSLock()
        var pLines: [Float] = []
        var rel: [Float] = []
        var coastsSdf: [Float] = []
        var frontiersSdf: [Float] = []
        var ico: [Float] = []
        var orn: [Float] = []
        var fin: [Float] = []
        var roadStart = 0
        var seaMask: [UInt8] = []
        var lakeMask: [UInt8] = []
        var rev: [Float] = []
        var riv: [Float] = []
        var frame: [Float] = []
        DispatchQueue.concurrentPerform(iterations: 11) { idx in
            if cancelFlag?.isCancelled == true { return }
            switch idx {
            case 0:
                let v = sdfProvinceLines(map).vertices
                lock.lock(); pLines = v; lock.unlock()
            case 1:
                let v = relief(map).vertices
                lock.lock(); rel = v; lock.unlock()
            case 2:
                let v = sdfCoastOutlines(map, lakeCells:cells).vertices
                lock.lock(); coastsSdf = v; lock.unlock()
            case 3:
                let v = cityIcons(map).vertices
                lock.lock(); ico = v; lock.unlock()
            case 4:
                let v = ornaments(map, lakeCells: cells).vertices
                let l = InlandWater.mask(map, cells: cells)
                lock.lock(); orn = v; lakeMask = l; lock.unlock()
            case 5:
                let v = surveyDetail(map, mouths: mouths)
                lock.lock(); fin = v.mesh.vertices; roadStart = v.roadStart; lock.unlock()
            case 6:
                let v = waterlines(map)
                lock.lock(); seaMask = v; lock.unlock()
            case 7:
                let v = revealFields(map)
                lock.lock(); rev = v; lock.unlock()
            case 8:
                let v = map.rivers.isEmpty ? [] : stylizedRiverMesh(from: map.rivers, outlets: mouths.tips)
                lock.lock(); riv = v; lock.unlock()
            case 9:
                let v = scrollFrame(width: map.width, height: map.height).vertices
                lock.lock(); frame = v; lock.unlock()
            default:
                let v = sdfFrontierOutlines(map).vertices
                lock.lock(); frontiersSdf = v; lock.unlock()
            }
        }
        try cancelFlag?.throwIfCancelled()
        return Prepared(key: k, geometry: GeometryKey(map, includeProvinces: true), provinceLines: pLines, relief: rel, outlines: [], icons: ico, sdfCoasts: coastsSdf, sdfFrontiers: frontiersSdf, ornaments: orn, fine: fin, sea: seaMask, postRoadStart: roadStart, lakes: lakeMask, reveal: rev, rivers: riv, scrollFrame: frame)
        #else
        let pLines = sdfProvinceLines(map).vertices; try cancelFlag?.throwIfCancelled()
        let rel = relief(map).vertices; try cancelFlag?.throwIfCancelled()
        let ico = cityIcons(map).vertices; try cancelFlag?.throwIfCancelled()
        let coastsSdf = sdfCoastOutlines(map, lakeCells:cells).vertices; try cancelFlag?.throwIfCancelled()
        let frontiersSdf = sdfFrontierOutlines(map).vertices; try cancelFlag?.throwIfCancelled()
        let orn = ornaments(map, lakeCells: cells).vertices; try cancelFlag?.throwIfCancelled()
        let fin = surveyDetail(map, mouths: mouths); try cancelFlag?.throwIfCancelled()
        let seaMask = waterlines(map); try cancelFlag?.throwIfCancelled()
        let lakeMask = InlandWater.mask(map, cells: cells); try cancelFlag?.throwIfCancelled()
        let rev = revealFields(map); try cancelFlag?.throwIfCancelled()
        let riv = map.rivers.isEmpty ? [] : stylizedRiverMesh(from: map.rivers, outlets: mouths.tips); try cancelFlag?.throwIfCancelled()
        let frame = scrollFrame(width: map.width, height: map.height).vertices
        return Prepared(
            key: k, geometry: GeometryKey(map, includeProvinces: true),
            provinceLines: pLines,
            relief: rel,
            outlines: [],
            icons: ico,
            sdfCoasts: coastsSdf,
            sdfFrontiers: frontiersSdf,
            ornaments: orn,
            fine: fin.mesh.vertices,
            sea: seaMask,
            postRoadStart: fin.roadStart,
            lakes: lakeMask,
            reveal: rev,
            rivers: riv,
            scrollFrame: frame
        )
        #endif
    }

    /// 省界按固定行政区划铺设，国界在其上独立变动，避免易主后留下空缺。
    public static func sdfProvinceLines(_ map: WorldMap) -> BorderRibbonMesh {
        var mesh = BorderRibbonMesh()
        for pair in boundaries(map) where pair.a >= 0 && pair.b >= 0 {
            for line in pair.lines {
                mesh.strokePolyline(line, width: lineWidth * 0.22, provinceInk, alpha: 0.18)
            }
        }
        return mesh
    }

    public static let provinceInk = RGB(hex: 0x4A4036)
    public static func provinceLines(_ map: WorldMap) -> ColoredMesh {
        var m = ColoredMesh()
        // 州郡内界采用无重叠斜接细丝，拉近匀净无竹节黑点、远观绝不与国界主脊线抢戏。
        for pair in boundaries(map) where pair.a >= 0 && pair.b >= 0 && owner(map, pair.a) == owner(map, pair.b) {
            for line in pair.lines { m.smoothPolyline(line, width: lineWidth * 0.22, provinceInk, alpha: 0.18) }
        }
        return m
    }

    /// Full political perimeter, including islands, lake holes and the edge of the world.
    /// Water never inherits an owner from a stale province assignment after terrain editing.
    static func stateEdges(_ map: WorldMap) -> [Int: [BorderCurve.Segment]] {
        func owner(_ cell: Int32) -> Int? {
            guard cell >= 0, Int(cell) < map.cellCount, map.isLand(Int(cell)),
                  let n = map.nation(ofCell: Int(cell)), n < map.meta.nations.count else { return nil }
            return n
        }
        var result = [Int: [BorderCurve.Segment]]()
        for edge in map.edges {
            let a = owner(edge.a), b = owner(edge.b)
            guard a != b else { continue }
            for n in [a, b].compactMap({ $0 }) {
                result[n, default: []].append(.init(edge.x1, edge.y1, edge.x2, edge.y2))
            }
        }
        return result
    }

    /// 专配合 AI 手绘织锦画框与紫檀卷轴（scroll-border-h / scroll-roller-v / scroll-corner）的纯阴影与纸卷微影层：
    /// 仅绘制 45° 斜接御案定向落影、画心内缘宣纸卷曲微影与精致细金双框线，把整幅织锦纹样与紫檀卷轴全权交给 AI 手绘高精纹理呈现。
    public static func scrollFrameShadow(width w: Float, height h: Float) -> ColoredMesh {
        var m = ColoredMesh()
        let deskShadow = RGB(hex: 0x1E1208)
        let paperCurl = RGB(hex: 0x4E361E)
        let goldLine = RGB(hex: 0xC69A4A)
        let ink = RGB(hex: 0x2B1E12)
        let unit = min(w, h)
        let trimH = unit * 0.036
        let rollerW = unit * 0.044

        func miterShadowRing(x0: Float, y0: Float, x1: Float, y1: Float, spreadL: Float, spreadT: Float, spreadR: Float, spreadB: Float, color: RGB, innerA: Float, outerA: Float = 0) {
            let iTL = SIMD2<Float>(x0, y0), iTR = SIMD2<Float>(x1, y0), iBR = SIMD2<Float>(x1, y1), iBL = SIMD2<Float>(x0, y1)
            let oTL = SIMD2<Float>(x0 - spreadL, y0 - spreadT), oTR = SIMD2<Float>(x1 + spreadR, y0 - spreadT)
            let oBR = SIMD2<Float>(x1 + spreadR, y1 + spreadB), oBL = SIMD2<Float>(x0 - spreadL, y1 + spreadB)
            m.band(oTL, oTR, iTR, iTL, color, outer: outerA, inner: innerA * 0.72)
            m.band(oTR, oBR, iBR, iTR, color, outer: outerA, inner: innerA)
            m.band(oBR, oBL, iBL, iBR, color, outer: outerA, inner: innerA * 1.08)
            m.band(oBL, oTL, iTL, iBL, color, outer: outerA, inner: innerA * 0.78)
        }

        // 1. 书案定向柔和落影（西北来光 → 东南渐隐投影）
        miterShadowRing(
            x0: -rollerW, y0: -trimH, x1: w + rollerW, y1: h + trimH,
            spreadL: unit * 0.022, spreadT: unit * 0.020, spreadR: unit * 0.056, spreadB: unit * 0.062,
            color: deskShadow, innerA: 0.34, outerA: 0
        )
        miterShadowRing(
            x0: -rollerW - unit * 0.006, y0: -trimH - unit * 0.006, x1: w + rollerW + unit * 0.016, y1: h + trimH + unit * 0.018,
            spreadL: unit * 0.036, spreadT: unit * 0.032, spreadR: unit * 0.082, spreadB: unit * 0.088,
            color: deskShadow, innerA: 0.14, outerA: 0
        )
        // 2. 画心内缘 45° 斜接宣纸卷曲投影（柔润贴纸，绝无硬块）
        let cL = unit * 0.044, cR = unit * 0.030, cT = unit * 0.022, cB = unit * 0.018
        let oTL = SIMD2<Float>(0, 0), oTR = SIMD2<Float>(w, 0), oBR = SIMD2<Float>(w, h), oBL = SIMD2<Float>(0, h)
        let iTL = SIMD2<Float>(cL, cT), iTR = SIMD2<Float>(w - cR, cT), iBR = SIMD2<Float>(w - cR, h - cB), iBL = SIMD2<Float>(cL, h - cB)
        m.band(oBL, oTL, iTL, iBL, deskShadow, outer: 0.24, inner: 0)
        m.band(oTR, oBR, iBR, iTR, paperCurl, outer: 0.18, inner: 0)
        m.band(oTL, oTR, iTR, iTL, paperCurl, outer: 0.16, inner: 0)
        m.band(oBR, oBL, iBL, iBR, paperCurl, outer: 0.12, inner: 0)

        // 3. 画心极细金墨内缘收口线（与织锦边严丝合缝）
        let rOut = unit * 0.0022
        m.polyline([rOut, rOut, w - rOut, rOut, w - rOut, h - rOut, rOut, h - rOut, rOut, rOut], width: max(0.85, unit * 0.0014), ink, alpha: 0.55)
        let rIn = unit * 0.0055
        m.polyline([rIn, rIn, w - rIn, rIn, w - rIn, h - rIn, rIn, h - rIn, rIn, rIn], width: max(0.65, unit * 0.0011), goldLine, alpha: 0.58)
        return m
    }

    /// 画心外的墨线、浅纸、细金边和柔影。各边在斜角处相接，四角不叠色。
    public static func scrollFrame(width w: Float, height h: Float) -> ColoredMesh {
        var m = ColoredMesh()
        guard w.isFinite, h.isFinite, w > 0, h > 0 else { return m }
        let scale = min(1.5, max(0.45, min(w, h) / 960))
        func corners(_ offset: Float) -> [SIMD2<Float>] {
            let d = offset * scale
            return [SIMD2(-d, -d), SIMD2(w + d, -d), SIMD2(w + d, h + d), SIMD2(-d, h + d)]
        }
        func ring(_ lo: Float, _ hi: Float, _ c: RGB, _ inside: Float, _ outside: Float) {
            let a = corners(hi), b = corners(lo)
            for i in 0..<4 {
                let j = (i + 1) % 4
                m.band(a[i], a[j], b[j], b[i], c, outer: outside, inner: inside)
            }
        }
        ring(0, 1.6, RGB(hex: 0x243B38), 0.96, 0.86)
        ring(1.6, 6.8, RGB(hex: 0xE8DFC7), 0.98, 0.89)
        ring(6.8, 7.9, RGB(hex: 0xB49B62), 0.94, 0.90)
        ring(7.9, 9.4, RGB(hex: 0x203533), 0.98, 0.94)
        ring(9.4, 14, RGB(hex: 0x081514), 0.54, 0.23)
        ring(14, 25, RGB(hex: 0x081514), 0.23, 0)
        return m
    }

    /// The original's World.InitMapFrame on a map of up to 60000 cells: a paper band #DED1C5 of 6.96 world
    /// units along the map's edge and, outside it, black rules at 24 (0.15 thick), 25 and 30 (0.3 thick).
    /// One world unit is 1600/240 map units.
    public static func mapMount(width w: Float, height h: Float) -> ColoredMesh {
        var m = ColoredMesh()
        let unit: Float = 1600.0 / 240.0, paper = RGB(hex: 0xDED1C5), ink = RGB(hex: 0x4A3A28)
        func ring(_ offset: Float, _ thickness: Float, _ color: RGB) {
            let out = offset + thickness / 2, inn = offset - thickness / 2
            let a0 = SIMD2<Float>(-out, -out), a1 = SIMD2<Float>(w + out, -out), a2 = SIMD2<Float>(w + out, h + out), a3 = SIMD2<Float>(-out, h + out)
            let b0 = SIMD2<Float>(-inn, -inn), b1 = SIMD2<Float>(w + inn, -inn), b2 = SIMD2<Float>(w + inn, h + inn), b3 = SIMD2<Float>(-inn, h + inn)
            m.band(a0, a1, b1, b0, color, outer: 1, inner: 1)
            m.band(a1, a2, b2, b1, color, outer: 1, inner: 1)
            m.band(a2, a3, b3, b2, color, outer: 1, inner: 1)
            m.band(a3, a0, b0, b3, color, outer: 1, inner: 1)
        }
        ring(0, 6.96 * unit, paper)
        ring(25, 0.3 * unit, ink)
        ring(30, 0.3 * unit, ink)
        ring(24, 0.15 * unit, ink)
        return m
    }

    public enum CityMark: Equatable, Sendable { case capital, provinceSeat, city }
    /// The capital's outer ring in capital units (1.5 × cityUnit); the labels keep clear of it.
    public static let capitalOuter: Double = 2.2

    /// Nation capitals keep the triple ring. The city nearest each province centre is that province's
    /// seat. Any other city in the province keeps the ordinary double ring. Port, fortress and holy
    /// icons need a city type this metadata does not carry, so they are not guessed.
    public static func cityMarks(_ map: WorldMap) -> [CityMark] {
        let capitals = Set(map.meta.nations.compactMap { $0.capital >= 0 && map.meta.cities.indices.contains($0.capital) ? $0.capital : nil })
        var best = [Int: (index: Int, distance: Float)]()
        for (i, city) in map.meta.cities.enumerated() {
            guard map.meta.provinces.indices.contains(city.province) else { continue }
            let p = map.meta.provinces[city.province]
            let dx = city.x - p.x, dy = city.y - p.y, d = dx * dx + dy * dy
            if let old = best[city.province], old.distance < d || (old.distance == d && old.index < i) { continue }
            best[city.province] = (i, d)
        }
        let seats = Set(best.values.map(\.index))
        return map.meta.cities.indices.map { capitals.contains($0) ? .capital : seats.contains($0) ? .provinceSeat : .city }
    }

    /// 精绘城池徽记（附统一东南柔影）：
    /// - 国都：落影 + 墨环 + 鎏金城廓 + 象牙护城河 + 朱砂内城 + 鎏金四芒星辉；
    /// - 府城：落影 + 墨石城垣 + 宣白内坊 + 鎏金方印内城 + 墨心；
    /// - 城邑：落影 + 墨圈 + 温润象牙城心。
    public static func cityIcons(_ map: WorldMap) -> ColoredMesh {
        var m = ColoredMesh()
        let shadow = RGB(hex: 0x1E140A)
        let ink = RGB(hex: 0x261B12)
        let ivory = RGB(hex: 0xFAF3E3)
        let gold = RGB(hex: 0xD9AD4B)
        let goldHi = RGB(hex: 0xF8E4A6)
        let seal = RGB(hex: 0xA8261B)
        let bronze = RGB(hex: 0x8F6B36)
        let u = cityUnit, c = cityUnit * 1.5
        for (mark, city) in zip(cityMarks(map), map.meta.cities) {
            let x = city.x, y = city.y
            switch mark {
            case .capital:
                let k = Float(capitalOuter / 1.75)
                let r = 1.75 * k * c
                m.disc(x + r * 0.20, y + r * 0.24, radius: r * 1.08, shadow, alpha: 0.30, sides: 20)
                // 王都四向城阙角楼（微微探出圆廓，拉近更显帝都威仪）
                for ang in [Float(0), .pi * 0.5, .pi, .pi * 1.5] {
                    let bx = x + cos(ang) * r * 1.02, by = y + sin(ang) * r * 1.02
                    m.disc(bx, by, radius: r * 0.22, ink, sides: 8)
                    m.disc(bx, by, radius: r * 0.13, gold, sides: 6)
                }
                m.disc(x, y, radius: r, ink, sides: 20)
                m.disc(x, y, radius: r * 0.84, gold, sides: 20)
                m.disc(x, y, radius: r * 0.66, ink, sides: 18)
                m.disc(x, y, radius: r * 0.55, ivory, sides: 18)
                m.disc(x, y, radius: r * 0.42, seal, sides: 16)
                // 中心鎏金四芒皇星
                let sr = r * 0.34, sw = r * 0.11
                m.fill([x, y - sr, x + sw, y - sw, x + sr, y, x + sw, y + sw, x, y + sr, x - sw, y + sw, x - sr, y, x - sw, y - sw], goldHi, alpha: 0.98)
            case .provinceSeat:
                let s = u * 1.72
                m.disc(x + s * 0.22, y + s * 0.26, radius: s * 1.06, shadow, alpha: 0.26, sides: 16)
                m.disc(x, y, radius: s, ink, sides: 16)
                m.disc(x, y, radius: 0.74 * s, ivory, sides: 16)
                // 府城方形青铜内城墙与城心
                let q = 0.42 * s
                m.fill([x - q, y - q, x + q, y - q, x + q, y + q, x - q, y + q], bronze, alpha: 0.95)
                m.disc(x, y, radius: 0.22 * s, ink, sides: 10)
            case .city:
                m.disc(x + u * 0.24, y + u * 0.28, radius: u * 1.06, shadow, alpha: 0.24, sides: 12)
                m.disc(x, y, radius: u, ink, sides: 14)
                m.disc(x, y, radius: 0.60 * u, ivory, sides: 14)
                m.disc(x, y, radius: 0.22 * u, ink, sides: 8)
            }
        }
        return m
    }

    /// Full nation name, or the same name with a known polity suffix removed. Names that do not end
    /// in one of those suffixes are left as written (a custom title is not trimmed).
    public static func stateLabel(_ name: String, full: Bool) -> String {
        guard !full else { return name }
        return NamingCatalog.stripStateTitle(name)
    }

    /// Lanes between harbour points, walking sea cells so the line stays on water. Colour is the
    /// measured sea-route grey. The stroke width is a presentation choice: the original's serialized
    /// width and dash are not in this client, so the line is solid.
    public static let seaLaneWidth: Float = 0.55
    public static func seaLanes(_ map: WorldMap, ports: [(x: Float, y: Float)]) -> ColoredMesh {
        var mesh = ColoredMesh()
        for lane in seaLanePaths(map, ports: ports) {
            mesh.polyline(lane.points.flatMap { [$0.x, $0.y] }, width: seaLaneWidth, MapPalette.seaLane, alpha: 0.95)
        }
        return mesh
    }
    /// The lanes themselves: for each harbour, the sea path to its nearest other harbour, with the
    /// two harbours' indices (the merchant ships sail them).
    public static func seaLanePaths(_ map: WorldMap, ports: [(x: Float, y: Float)]) -> [(from: Int, to: Int, points: [SIMD2<Float>])] {
        var out = [(from: Int, to: Int, points: [SIMD2<Float>])]()
        let points = ports.filter { $0.x.isFinite && $0.y.isFinite }
        guard points.count >= 2, points.count == ports.count, map.cellCount > 0, map.sites.count >= map.cellCount * 2 else { return out }
        var neighbors = [[Int]](repeating: [], count: map.cellCount)
        for edge in map.edges {
            let a = Int(edge.a), b = Int(edge.b)
            guard a >= 0, b >= 0, a < map.cellCount, b < map.cellCount, !map.isLand(a), !map.isLand(b) else { continue }
            neighbors[a].append(b); neighbors[b].append(a)
        }
        func site(_ cell: Int) -> SIMD2<Float> { SIMD2(map.sites[cell * 2], map.sites[cell * 2 + 1]) }
        var docks = [Int](), seenDock = Set<Int>(), portOf = [Int: Int]()
        for (pi, point) in points.enumerated() {
            var best = -1, bestD = Float.greatestFiniteMagnitude
            for cell in 0..<map.cellCount where !map.isLand(cell) {
                let s = site(cell), d = (s.x - point.x) * (s.x - point.x) + (s.y - point.y) * (s.y - point.y)
                if d < bestD { bestD = d; best = cell }
            }
            if best >= 0, seenDock.insert(best).inserted { docks.append(best); portOf[best] = pi }
        }
        guard docks.count >= 2 else { return out }
        let goals = Set(docks)
        var linked = Set<UInt64>()
        func pair(_ a: Int, _ b: Int) -> UInt64 { let x = UInt64(min(a, b)), y = UInt64(max(a, b)); return x << 32 | y }
        for start in docks {
            var queue = [start], from = [Int: Int](), seen: Set<Int> = [start], found: Int?, index = 0
            while index < queue.count {
                let cell = queue[index]; index += 1
                if cell != start, goals.contains(cell) { found = cell; break }
                for next in neighbors[cell] where seen.insert(next).inserted { from[next] = cell; queue.append(next) }
            }
            guard let end = found, linked.insert(pair(start, end)).inserted else { continue }
            var chain = [end], cursor = end
            while let previous = from[cursor] { chain.append(previous); cursor = previous; if cursor == start { break } }
            chain.reverse()
            out.append((portOf[start] ?? 0, portOf[end] ?? 0, chain.map(site)))
        }
        return out
    }

    /// TextMeshPro auto-size inside a LabelUtility box (original-labels47 autoFontSize47): `em` is
    /// the text size at font size 10 in box units (width, height per character run).
    public static func labelFontSize(box: WorldMeta.LabelBox, emWidth: Float, emHeight: Float) -> Float {
        let fit = min(box.width * 10 / max(1e-6, emWidth), box.height * 10 / max(1e-6, emHeight))
        return max(box.fontMin, min(box.fontMax, fit))
    }
    /// Map units per font-size point (MAP_UNIT47 / 10).
    public static let fontUnit: Float = (1600.0 / 240.0) / 10
}

/// The original's border smoothing (MathUtility.Basis / CurveBasis / CurveBasisClosed and
/// BorderCalculationHelper.SmoothBorderLines, as recovered in the web's coast-curve.ts).
public enum BorderCurve {
    public struct Segment: Sendable { let x1, y1, x2, y2: Float; init(_ a: Float, _ b: Float, _ c: Float, _ d: Float) { x1 = a; y1 = b; x2 = c; y2 = d } }
    /// 沿格网原边定向。正法线朝向第一侧，不能用整州的中心猜测凹岸或湖心岛在哪一侧。
    static func facing(_ edge: WorldMap.Edge, firstIsA: Bool, map: WorldMap) -> Segment {
        let first = Int(firstIsA ? edge.a : edge.b)
        let second = Int(firstIsA ? edge.b : edge.a)
        let mid = SIMD2((edge.x1 + edge.x2) * 0.5, (edge.y1 + edge.y2) * 0.5)
        func site(_ i: Int) -> SIMD2<Float> {
            guard i >= 0, i < map.cellCount else { return mid }
            return SIMD2(map.sites[2 * i], map.sites[2 * i + 1])
        }
        let toward = site(first) - site(second)
        let sign = (edge.x2 - edge.x1) * toward.y - (edge.y2 - edge.y1) * toward.x
        return sign >= 0 ? .init(edge.x1, edge.y1, edge.x2, edge.y2) : .init(edge.x2, edge.y2, edge.x1, edge.y1)
    }

    /// 原生填色和点击使用格网原边。这里只连接同向且唯一相邻的段，三岔点停笔，闭环不跨洞。
    static func anchored(_ segments: [Segment]) -> [[Float]] {
        typealias Point = SIMD2<Float>
        var starts = [Point: Int]()
        var ends = [Point: Int]()
        var used = [Bool](repeating: false, count: segments.count)
        for (i, s) in segments.enumerated() {
            let a = Point(s.x1, s.y1), b = Point(s.x2, s.y2)
            guard a.x.isFinite, a.y.isFinite, b.x.isFinite, b.y.isFinite, a != b else { used[i] = true; continue }
            starts[a] = starts[a] == nil ? i : -1
            ends[b] = ends[b] == nil ? i : -1
        }
        func next(_ p: Point) -> Int? {
            guard let i = starts[p], i >= 0, let j = ends[p], j >= 0 else { return nil }
            return i
        }
        var lines = [[Float]]()
        func walk(_ start: Int) {
            var line = [segments[start].x1, segments[start].y1]
            var i = start
            while !used[i] {
                used[i] = true
                let s = segments[i]
                line.append(s.x2); line.append(s.y2)
                guard let j = next(Point(s.x2, s.y2)) else { break }
                i = j
            }
            lines.append(line)
        }
        for (i, s) in segments.enumerated() where !used[i] && next(Point(s.x1, s.y1)) == nil { walk(i) }
        for i in segments.indices where !used[i] { walk(i) }
        return lines
    }

    static func basis(_ t: Float) -> (Float, Float, Float, Float) {
        let t2 = t * t, t3 = t2 * t
        return ((1 - t * 3 + t2 * 3 - t3) / 6, (4 - t2 * 6 + t3 * 3) / 6, (t * 3 + 1 + t2 * 3 - t3 * 3) / 6, t3 / 6)
    }
    private static func mix(_ p: [SIMD2<Float>], _ b: (Float, Float, Float, Float)) -> SIMD2<Float> { p[0] * b.0 + p[1] * b.1 + p[2] * b.2 + p[3] * b.3 }
    /// Segments sharing exact endpoints joined into maximal lines; a loop repeats its first point.
    public static func chain(_ segments: [Segment]) -> [[SIMD2<Float>]] {
        func key(_ x: Float, _ y: Float) -> UInt64 { UInt64(x.bitPattern) << 32 | UInt64(y.bitPattern) }
        var ends = [UInt64: [Int]]()
        for (i, s) in segments.enumerated() { ends[key(s.x1, s.y1), default: []].append(i); ends[key(s.x2, s.y2), default: []].append(i) }
        var used = [Bool](repeating: false, count: segments.count)
        func next(_ p: SIMD2<Float>) -> Int? { ends[key(p.x, p.y)]?.first { !used[$0] } }
        func extend(_ line: inout [SIMD2<Float>]) {
            while let i = next(line[line.count - 1]) {
                used[i] = true
                let s = segments[i], at = line[line.count - 1]
                line.append(s.x1 == at.x && s.y1 == at.y ? SIMD2(s.x2, s.y2) : SIMD2(s.x1, s.y1))
            }
        }
        func tip(_ i: Int) -> Bool { ends[key(segments[i].x1, segments[i].y1)]?.count == 1 || ends[key(segments[i].x2, segments[i].y2)]?.count == 1 }
        let order = segments.indices.sorted { (tip($0) ? 0 : 1, $0) < (tip($1) ? 0 : 1, $1) }
        var out = [[SIMD2<Float>]]()
        for start in order where !used[start] {
            used[start] = true
            var s = segments[start]
            if ends[key(s.x2, s.y2)]?.count == 1 { s = Segment(s.x2, s.y2, s.x1, s.y1) }
            var line = [SIMD2(s.x1, s.y1), SIMD2(s.x2, s.y2)]
            extend(&line)
            if line[0] != line[line.count - 1] {
                var head = [line[0]]
                extend(&head)
                if head.count > 1 { line.insert(contentsOf: head.dropFirst().reversed(), at: 0) }
            }
            out.append(line)
        }
        return out
    }
    /// CurveBasis(points, 4) per line as flat x, y pairs (closed lines wrap around).
    public static func smooth(_ lines: [[SIMD2<Float>]], segments: Int = 4) -> [[Float]] {
        lines.map { pts in
            let n = pts.count
            guard n >= 2 else { return [] }
            var curve = [SIMD2<Float>]()
            let closed = n >= 3 && abs(pts[0].x - pts[n - 1].x) < 0.001 && abs(pts[0].y - pts[n - 1].y) < 0.001
            if closed {
                let ring = Array(pts.dropLast()), m = ring.count
                for i in 0..<m {
                    let p = [ring[(m - 1 + i) % m], ring[i], ring[(i + 1) % m], ring[(i + 2) % m]]
                    for j in 0...segments { curve.append(mix(p, basis(Float(j) / Float(segments)))) }
                }
                if let f = curve.first { curve.append(f) }
            } else {
                for i in 0..<(n - 1) {
                    // Mirrored end points make an open line start and end exactly where it meets the
                    // coast (a repeated end point, as for the original's closed state outlines, stops short).
                    let p = [i > 0 ? pts[i - 1] : pts[i] * 2 - pts[i + 1], pts[i], pts[i + 1], i < n - 2 ? pts[i + 2] : pts[i + 1] * 2 - pts[i]]
                    for j in (i != 0 ? 1 : 0)...segments { curve.append(mix(p, basis(Float(j) / Float(segments)))) }
                }
            }
            var flat = [Float](); var last: SIMD2<Float>?
            for (k, q) in curve.enumerated() {
                if let l = last, k != curve.count - 1, abs(q.x - l.x) < 0.001, abs(q.y - l.y) < 0.001 { continue }
                flat.append(q.x); flat.append(q.y); last = q
            }
            return flat
        }
    }
}
