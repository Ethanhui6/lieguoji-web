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

    /// v16.0.0：将 `world.bin` / `HistoricalGeography` 的标准 6 顶点双三角河带 `[x, y]` 升级为 4 浮点每顶点
    /// `(x, y, across ∈ [-1, 1], along)` 解析河道网格（100% 向下兼容旧存档）：
    /// - 沿横截面扩展 1.42× 供 GPU 河岸柔影、fwidth 抗锯齿与水深明暗过渡；
    /// - 自动检测河源起笔处并对前 3 段作平滑收尖，彻底告别钝头贴片感！
    public static func stylizedRiverMesh(from raw: [Float]) -> [Float] {
        let quadCount = raw.count / 12 // 6 vertices × 2 floats per quad
        guard quadCount > 0 else { return [] }
        var out = [Float]()
        out.reserveCapacity(quadCount * 24) // 6 vertices × 4 floats

        var along: Float = 0
        var prevL1 = SIMD2<Float>(.nan, .nan)
        var prevR1 = SIMD2<Float>(.nan, .nan)
        var segInRun = 0
        let bankExpand: Float = 1.42
        var noTaperNextRun = false
        var noTaperActiveRun = false

        for q in 0..<quadCount {
            let base = q * 12
            let l0 = SIMD2<Float>(raw[base + 0], raw[base + 1])
            let r0 = SIMD2<Float>(raw[base + 2], raw[base + 3])
            let l1 = SIMD2<Float>(raw[base + 4], raw[base + 5])
            let v3 = SIMD2<Float>(raw[base + 6], raw[base + 7])
            let r1 = SIMD2<Float>(raw[base + 8], raw[base + 9])
            let v5 = SIMD2<Float>(raw[base + 10], raw[base + 11])

            // v38.9.0：闭合湖岸免收尖控制哨兵 [-99999, ...] → 跳过前 3 段河源收尖，消除湖岸起点缺口
            if l0.x < -90_000 && l0 == r0 && l0 == l1 && l0 == v3 && l0 == r1 && l0 == v5 {
                noTaperNextRun = true
                noTaperActiveRun = false
                prevL1 = SIMD2<Float>(.nan, .nan)
                prevR1 = SIMD2<Float>(.nan, .nan)
                along = 0
                segInRun = 0
                continue
            }

            // v38.8.8：耳切真实湖泊内部三角哨兵 [A, B, C, A, B, C] → 零接缝深水中心 (across = 0.0)
            if l0 == v3 && r0 == r1 && l1 == v5 && l0 != r0 && r0 != l1 && l0 != l1 {
                out.append(l0.x); out.append(l0.y); out.append(0.0); out.append(0.0)
                out.append(r0.x); out.append(r0.y); out.append(0.0); out.append(0.0)
                out.append(l1.x); out.append(l1.y); out.append(0.0); out.append(0.0)
                noTaperNextRun = false
                noTaperActiveRun = false
                prevL1 = SIMD2<Float>(.nan, .nan)
                prevR1 = SIMD2<Float>(.nan, .nan)
                along = 0
                segInRun = 0
                continue
            }

            let connected: Bool
            if prevL1.x.isFinite {
                let dL = hypot(l0.x - prevL1.x, l0.y - prevL1.y)
                let dR = hypot(r0.x - prevR1.x, r0.y - prevR1.y)
                connected = dL < 0.15 && dR < 0.15
            } else {
                connected = false
            }
            if !connected {
                along = 0
                segInRun = 0
                noTaperActiveRun = noTaperNextRun
                noTaperNextRun = false
            }
            let c0 = (l0 + r0) * 0.5
            let c1 = (l1 + r1) * 0.5
            let segLen = hypot(c1.x - c0.x, c1.y - c0.y)
            let along0 = along
            let along1 = along + segLen

            // 河源自然收尖（前 3 节从 0.36 平滑过渡至 1.0）；闭合湖岸带保持 1.0 均匀羽化
            let t0: Float = (!noTaperActiveRun && segInRun < 3) ? (0.36 + 0.64 * Float(segInRun) / 3.0) : 1.0
            let t1: Float = (!noTaperActiveRun && (segInRun + 1) < 3) ? (0.36 + 0.64 * Float(segInRun + 1) / 3.0) : 1.0

            var el0 = c0 + (l0 - c0) * (bankExpand * t0)
            var er0 = c0 + (r0 - c0) * (bankExpand * t0)
            var el1 = c1 + (l1 - c1) * (bankExpand * t1)
            var er1 = c1 + (r1 - c1) * (bankExpand * t1)
            if segLen > 1e-4 {
                let dir = (c1 - c0) / segLen
                let crossL = (el1.x - el0.x) * dir.x + (el1.y - el0.y) * dir.y
                let crossR = (er1.x - er0.x) * dir.x + (er1.y - er0.y) * dir.y
                if crossL < 0 {
                    let midL = (el0 + el1) * 0.5
                    el0 = midL; el1 = midL
                }
                if crossR < 0 {
                    let midR = (er0 + er1) * 0.5
                    er0 = midR; er1 = midR
                }
            }

            // Emit 6 vertices: (el0, -1, along0), (er0, +1, along0), (el1, -1, along1),
            //                  (er0, +1, along0), (er1, +1, along1), (el1, -1, along1)
            out.append(el0.x); out.append(el0.y); out.append(-1.0); out.append(along0)
            out.append(er0.x); out.append(er0.y); out.append(1.0);  out.append(along0)
            out.append(el1.x); out.append(el1.y); out.append(-1.0); out.append(along1)
            out.append(er0.x); out.append(er0.y); out.append(1.0);  out.append(along0)
            out.append(er1.x); out.append(er1.y); out.append(1.0);  out.append(along1)
            out.append(el1.x); out.append(el1.y); out.append(-1.0); out.append(along1)

            prevL1 = l1
            prevR1 = r1
            along = along1
            segInRun += 1
        }
        return out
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

    /// 轻盈淡墨 / 极简水彩融纸地貌层（与当前宣纸底图完全同精度，彻底去除厚重贴图感与生硬 T 字伞树）：
    /// 全部采用半透明矿物淡彩晕色 + 温润细墨勾线，自然融入各国国色与宣纸肌理，绝不遮挡国界、城池与军队。
    public static func relief(_ map: WorldMap) -> ColoredMesh {
        var touchesSea = [Bool](repeating: false, count: map.cellCount)
        for e in map.edges where e.a >= 0 && e.b >= 0 {
            let a = Int(e.a), b = Int(e.b)
            if map.elevation[b] < WorldMap.seaLevel { touchesSea[a] = true }
            if map.elevation[a] < WorldMap.seaLevel { touchesSea[b] = true }
        }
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

        // 宣纸矿物淡彩色板（低饱和、半透明、与国色和谐融纸）
        let ink = RGB(hex: 0x4A3F32)
        let mtnSun = RGB(hex: 0xF3EBDA)
        let mtnShade = RGB(hex: 0x6A5E4E)
        let snowSun = RGB(hex: 0xFDFBF6)
        let snowShade = RGB(hex: 0xCBD9E3)
        let hillWash = RGB(hex: 0xA89678)
        let hillLine = RGB(hex: 0x6A5C49)
        let forestWash = RGB(hex: 0x4E7454)
        let forestLit = RGB(hex: 0x739669)
        let forestInk = RGB(hex: 0x3A5840)
        let pineWash = RGB(hex: 0x3D6252)
        let pineInk = RGB(hex: 0x2F4C40)
        let duneWash = RGB(hex: 0xDFC796)
        let duneLine = RGB(hex: 0x9C7F52)
        let oasisWater = RGB(hex: 0x68A7B3)
        let meadowWash = RGB(hex: 0x8BA36B)
        let grassInk = RGB(hex: 0x5E784B)
        let marshWater = RGB(hex: 0x6A999D)
        let marshReed = RGB(hex: 0x557554)
        let frostWash = RGB(hex: 0xD4E3EC)
        let frostLine = RGB(hex: 0x89A5B8)

        var mtnGrid = Set<Int64>()
        var woodGrid = Set<Int64>()
        var hillGrid = Set<Int64>()
        var fineGrid = Set<Int64>()
        var m = ColoredMesh()

        let order = (0..<map.cellCount).sorted { map.sites[$0 * 2 + 1] < map.sites[$1 * 2 + 1] }
        for i in order {
            guard !touchesSea[i] else { continue }
            let h = Float(map.elevation[i]), biome = map.biome[i]
            let sx = map.sites[i * 2], sy = map.sites[i * 2 + 1]
            let pick = UInt32(truncatingIfNeeded: i &* 2654435761) >> 16 % 100
            let v1 = Float(i * 37 % 101) / 100
            let v2 = Float(i * 73 % 97) / 97
            let jx = (Float(i * 7919 % 11) - 5) * 0.48
            let jy = (Float(i * 104_729 % 9) - 4) * 0.42
            let x = sx + jx, y = sy + jy

            if h >= 61 {
                // 1. 宋元轻墨层峦山脉（摒弃尖锐几何金字塔，改用多曲点青黛柔峰 + 淡宣向阳坡 + 轻岚山麓，高倍放大亦温润如画）
                if h < 69 && pick < 40 { continue }
                if h >= 69 && pick < 16 { continue }
                guard mtnGrid.insert(gridKey(sx, sy, 34)).inserted else { continue }
                if nearCity(x, y, 165) { continue }
                let scale = (0.78 + v1 * 0.28) * (1.0 + min(0.36, (h - 61) * 0.018))
                let w = 11.8 * scale, ph = 6.8 * scale
                let ridgeOff = (v2 - 0.5) * 2.4 * scale
                let px = x + ridgeOff, py = y - ph
                // 柔润山麓淡岚底晕
                m.disc(x + 0.4, y + 1.0, radius: w * 0.62, ink, alpha: 0.045, sides: 10)
                // 9 点流线型柔和弧坡轮廓（山肩圆润自然，绝无尖锐直边棱锥）
                let lx0 = x - w, ly0 = y + 1.1
                let lx1 = x - w * 0.72, ly1 = y - ph * 0.16
                let lx2 = x - w * 0.44 + ridgeOff * 0.25, ly2 = y - ph * 0.54
                let lx3 = x - w * 0.18 + ridgeOff * 0.65, ly3 = y - ph * 0.88
                let rx1 = x + w * 0.20 + ridgeOff * 0.60, ry1 = y - ph * 0.86
                let rx2 = x + w * 0.46 + ridgeOff * 0.25, ry2 = y - ph * 0.50
                let rx3 = x + w * 0.74, ry3 = y - ph * 0.14
                let rx0 = x + w, ry0 = y + 1.1
                let midBaseX = x + ridgeOff * 0.22
                // 左向阳淡宣坡 + 右背阴轻黛坡（克制低透明，自然融于各国国色与山体光影）
                m.fill([lx0, ly0, lx1, ly1, lx2, ly2, lx3, ly3, px, py, midBaseX, y + 1.2], mtnSun, alpha: 0.28)
                m.fill([px, py, rx1, ry1, rx2, ry2, rx3, ry3, rx0, ry0, midBaseX, y + 1.2], mtnShade, alpha: 0.22)
                // 伴生次峰成脉（连绵起伏感）
                if pick % 2 == 0 {
                    let dir: Float = v1 > 0.5 ? -1 : 1
                    let sx2 = x + dir * w * 0.66, sy2 = y + 1.4
                    let w2 = w * 0.62, ph2 = ph * 0.58
                    m.fill([sx2 - w2, sy2, sx2 - w2 * 0.54, sy2 - ph2 * 0.36, sx2 - w2 * 0.18, sy2 - ph2 * 0.86, sx2, sy2 - ph2, sx2, sy2 + 0.3], mtnSun, alpha: 0.20)
                    m.fill([sx2, sy2 - ph2, sx2 + w2 * 0.20, sy2 - ph2 * 0.84, sx2 + w2 * 0.56, sy2 - ph2 * 0.34, sx2 + w2, sy2, sx2, sy2 + 0.3], mtnShade, alpha: 0.17)
                    m.smoothPolyline([sx2 - w2 * 0.92, sy2 - 0.1, sx2 - w2 * 0.52, sy2 - ph2 * 0.38, sx2 - w2 * 0.18, sy2 - ph2 * 0.86, sx2, sy2 - ph2, sx2 + w2 * 0.20, sy2 - ph2 * 0.84, sx2 + w2 * 0.56, sy2 - ph2 * 0.34, sx2 + w2 * 0.92, sy2 - 0.1], width: 0.42, ink, alpha: 0.28)
                }
                // 高山雪峰轻敷润白雪冠
                if h >= 72 {
                    let sY = y - ph * 0.52
                    m.fill([px - w * 0.32, sY, lx3, ly3, px, py, px, sY + 0.8], snowSun, alpha: 0.54)
                    m.fill([px, py, rx1, ry1, px + w * 0.32, sY, px, sY + 0.8], snowShade, alpha: 0.40)
                }
                // 纤细圆润山脊游丝勾线 + 一笔淡墨山骨皴纹
                m.smoothPolyline([lx0 + 0.4, ly0 - 0.1, lx1, ly1, lx2, ly2, lx3, ly3, px, py, rx1, ry1, rx2, ry2, rx3, ry3, rx0 - 0.4, ry0 - 0.1], width: 0.54, ink, alpha: 0.36)
                m.smoothPolyline([px, py + 0.3, midBaseX + ridgeOff * 0.14, y - ph * 0.42, midBaseX - 0.4, y + 0.4], width: 0.34, ink, alpha: 0.20)
            } else if h >= 22 && biome >= 5 && biome <= 9 {
                // 2. 柔润水彩林海云团（纯半透明叠色林冠，彻底移除生硬尖三角松与生硬折线帽）
                if grove(sx, sy) < -0.26 || pick < 24 { continue }
                guard woodGrid.insert(gridKey(sx, sy, 26)).inserted else { continue }
                if nearCity(x, y, 130) { continue }
                let isPine = (biome == 9) || (sy < map.height * 0.26 && pick < 55)
                if isPine {
                    // 北方苍松：错落柔墨松团叠影（温润有层，毫无机械等腰三角形）
                    for k in 0..<3 {
                        let ox = Float(k - 1) * 3.8 + (v1 - 0.5) * 1.4
                        let oy = Float(k % 2) * 1.2 - 0.5
                        let rBase: Float = (k == 1 ? 3.2 : 2.5) * (0.88 + v2 * 0.22)
                        m.disc(x + ox + 0.4, y + oy + 0.9, radius: rBase * 1.04, pineInk, alpha: 0.12, sides: 9)
                        m.disc(x + ox, y + oy + 0.3, radius: rBase, pineWash, alpha: 0.30, sides: 10)
                        m.disc(x + ox - 0.3, y + oy - rBase * 0.55, radius: rBase * 0.68, pineWash, alpha: 0.28, sides: 9)
                        m.disc(x + ox - 0.5, y + oy - rBase * 0.98, radius: rBase * 0.38, forestLit, alpha: 0.24, sides: 8)
                    }
                } else {
                    // 温带/江南阔叶林：柔润双色水彩云冠（西北受光嫩青 + 东南林荫苍翠，零僵硬黑框）
                    let r0: Float = 3.6 + v1 * 1.6
                    let shift: Float = (v2 - 0.5) * 1.5
                    m.disc(x + 0.6, y + 1.2, radius: r0 * 1.15, forestInk, alpha: 0.08, sides: 10)
                    m.disc(x - r0 * 0.72 + shift * 0.4, y + 0.6, radius: r0 * 0.78, forestWash, alpha: 0.25, sides: 10)
                    m.disc(x + r0 * 0.74 - shift * 0.3, y + 0.7, radius: r0 * 0.74, forestWash, alpha: 0.23, sides: 10)
                    m.disc(x + shift * 0.2 - 0.3, y - r0 * 0.32, radius: r0 * 0.88, forestLit, alpha: 0.28, sides: 11)
                    if pick % 3 == 0 {
                        m.disc(x + (v1 > 0.5 ? r0 * 1.18 : -r0 * 1.18), y + 1.0, radius: r0 * 0.52, forestWash, alpha: 0.21, sides: 8)
                    }
                }
            } else if h >= 46 {
                // 3. 温润柔和丘陵起伏（低饱和淡晕 + 柔滑单弧轮廓）
                if pick < 52 { continue }
                if mtnGrid.contains(gridKey(sx, sy, 34)) || !hillGrid.insert(gridKey(sx, sy, 31)).inserted { continue }
                if nearCity(x, y, 145) { continue }
                let w: Float = 7.8 + v1 * 2.6, hh: Float = 2.6 + v2 * 1.1
                let pts: [Float] = [x - w, y + 1.0, x - w * 0.68, y - hh * 0.46, x - w * 0.34, y - hh * 0.88, x, y - hh, x + w * 0.34, y - hh * 0.88, x + w * 0.68, y - hh * 0.46, x + w, y + 1.0]
                m.fill(pts, hillWash, alpha: 0.16)
                m.smoothPolyline(pts, width: 0.44, hillLine, alpha: 0.24)
            } else if h >= Float(WorldMap.seaLevel) + 2 && (biome == 1 || biome == 2) {
                // 4. 大漠流沙：柔金月牙沙丘波纹 + 极稀碧水微绿洲
                if pick < 52 { continue }
                guard fineGrid.insert(gridKey(sx, sy, 34)).inserted else { continue }
                if nearCity(x, y, 140) { continue }
                if pick > 92 {
                    m.disc(x, y + 0.6, radius: 3.2, oasisWater, alpha: 0.40, sides: 9)
                    m.disc(x - 2.4, y - 1.6, radius: 1.9, forestLit, alpha: 0.38, sides: 7)
                    m.disc(x + 2.2, y - 1.4, radius: 1.7, forestWash, alpha: 0.34, sides: 7)
                } else {
                    m.fill([x - 7.8, y + 1.2, x - 2.8, y - 2.0, x + 1.5, y - 0.5, x + 5.2, y - 1.9, x + 8.0, y + 1.2], duneWash, alpha: 0.24)
                    m.smoothPolyline([x - 7.6, y + 0.7, x - 2.8, y - 1.8, x + 1.4, y - 0.4, x + 5.2, y - 1.7, x + 7.8, y + 0.2], width: 0.48, duneLine, alpha: 0.34)
                }
            } else if h >= Float(WorldMap.seaLevel) + 2 && biome == 3 {
                // 5. 稀树草原：清透暖橄榄水彩草坡微晕与柔弧草岚（彻底清除旧版生硬 VVV 折线字符感）
                if pick < 58 { continue }
                guard fineGrid.insert(gridKey(sx, sy, 34)).inserted else { continue }
                if nearCity(x, y, 130) { continue }
                m.disc(x, y + 0.5, radius: 5.2, meadowWash, alpha: 0.13, sides: 10)
                m.smoothPolyline([x - 4.4, y + 0.8, x - 1.4, y - 0.6, x + 1.8, y + 0.3, x + 4.4, y - 0.5], width: 0.38, grassInk, alpha: 0.20)
            } else if h >= Float(WorldMap.seaLevel) + 2 && biome == 12 {
                // 6. 江南水乡泽国：半透明青绿水泊 + 纤细水纹
                if pick < 48 { continue }
                guard fineGrid.insert(gridKey(sx, sy, 32)).inserted else { continue }
                if nearCity(x, y, 135) { continue }
                m.disc(x, y + 1.0, radius: 4.6, marshWater, alpha: 0.21, sides: 10)
                m.smoothPolyline([x - 5.0, y + 1.2, x, y + 0.6, x + 5.0, y + 1.2], width: 0.42, marshWater, alpha: 0.36)
                m.disc(x - 2.6, y - 0.8, radius: 1.5, marshReed, alpha: 0.28, sides: 7)
                m.disc(x + 2.4, y - 0.5, radius: 1.3, marshReed, alpha: 0.26, sides: 7)
            } else if h >= Float(WorldMap.seaLevel) + 2 && (biome == 10 || biome == 11) {
                // 7. 极北苔原 / 冰原：轻透冰蓝霜晕 + 柔滑冰脊线
                if pick < 52 { continue }
                guard fineGrid.insert(gridKey(sx, sy, 34)).inserted else { continue }
                if nearCity(x, y, 140) { continue }
                m.fill([x - 6.0, y + 0.9, x - 1.8, y - 2.0, x + 2.2, y - 1.0, x + 6.0, y + 0.9], frostWash, alpha: 0.26)
                m.smoothPolyline([x - 5.8, y + 0.2, x - 1.8, y - 1.8, x + 2.0, y - 0.9, x + 5.8, y + 0.4], width: 0.44, frostLine, alpha: 0.36)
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
        let provs = map.meta.provinces
        let frontierInk = RGB(hex: 0x241B13)
        let frontierIvory = RGB(hex: 0xF7EFE0)
        let isletInk = RGB(hex: 0x6D5F4C)
        var m = ColoredMesh()

        // 1. 流畅连续斜接古舆图海岸线（v11.0.0 按地形拓扑缓存，领土易手/选国时零重复 BFS 与曲线平滑开销！）
        let coastShadow = RGB(hex: 0x3A5E68)
        let mainlandInk = RGB(hex: 0x3B2F22)
        let coasts = cachedCoasts(map)
        for loop in coasts.main {
            m.smoothPolyline(loop, width: lineWidth * 1.12, coastShadow, alpha: 0.22)
        }
        for loop in coasts.main {
            m.smoothPolyline(loop, width: lineWidth * 0.64, mainlandInk, alpha: 0.74)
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
        /// 判定该段折线的左法线 (-dy, dx) 是否指向参考州中心：用于把每个国家的内晕边严密偏移到各自疆域内侧。
        func sideSign(_ line: [Float], toward provIndex: Int) -> Float {
            guard provs.indices.contains(provIndex), line.count >= 4 else { return 0 }
            let px = provs[provIndex].x, py = provs[provIndex].y
            let mid = (line.count / 4) * 2
            let i0 = max(0, min(line.count - 4, mid))
            let x1 = line[i0], y1 = line[i0 + 1], x2 = line[i0 + 2], y2 = line[i0 + 3]
            let dx = x2 - x1, dy = y2 - y1
            let mx = (x1 + x2) * 0.5, my = (y1 + y2) * 0.5
            let dot = (-dy) * (px - mx) + dx * (py - my)
            return dot >= 0 ? 1 : -1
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
                let wRim = isLandBorder ? lineWidth * 2.05 : (isInternalLake ? lineWidth * 0.55 : lineWidth * 1.15)
                let alphaRim: Float = isLandBorder ? 0.46 : (isInternalLake ? 0.10 : 0.24)
                for line in pair.lines {
                    let sgn = sideSign(line, toward: pair.a)
                    if sgn != 0 { m.innerGradientRibbon(line, width: wRim, side: sgn, rc, edgeAlpha: alphaRim, innerAlpha: 0.0) }
                }
            }
            if let nb = ob, nb < lineColors.count {
                if wide.contains(nb) && !isInternalLake { emphasisLines.append((pair.lines, lineColors[nb])) }
                let rc = ribbonColor(nb)
                let wRim = isLandBorder ? lineWidth * 2.05 : (isInternalLake ? lineWidth * 0.55 : lineWidth * 1.15)
                let alphaRim: Float = isLandBorder ? 0.46 : (isInternalLake ? 0.10 : 0.24)
                for line in pair.lines {
                    let sgn = sideSign(line, toward: pair.b)
                    if sgn != 0 { m.innerGradientRibbon(line, width: wRim, side: sgn, rc, edgeAlpha: alphaRim, innerAlpha: 0.0) }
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
            let seal = RGB(0.76, 0.17, 0.12)
            for item in emphasisLines {
                for line in item.lines { m.smoothPolyline(line, width: lineWidth * 4.5, halo, alpha: 0.80) }
            }
            for item in emphasisLines {
                let c = RGB(item.color.r * 0.35 + seal.r * 0.65, item.color.g * 0.35 + seal.g * 0.65, item.color.b * 0.35 + seal.b * 0.65)
                for line in item.lines { m.smoothPolyline(line, width: lineWidth * 2.35, c, alpha: 1) }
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

        /// 连续斜接解析描边带（`mode = 0`，`across ∈ [-1, +1]`）。
        public mutating func strokePolyline(_ points: [Float], width: Float, _ color: RGB, alpha: Float) {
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
            let half = width * 0.52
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
            vertices.reserveCapacity(vertices.count + segCount * 48)
            for i in 0..<segCount {
                let p0 = pts[i], p1 = pts[i + 1]
                let m0 = miters[i], m1 = miters[i + 1]
                let l0 = p0 + m0, r0 = p0 - m0
                let l1 = p1 + m1, r1 = p1 - m1
                vertex(l0.x, l0.y, -1, 0, color, alpha)
                vertex(r0.x, r0.y,  1, 0, color, alpha)
                vertex(l1.x, l1.y, -1, 0, color, alpha)
                vertex(l1.x, l1.y, -1, 0, color, alpha)
                vertex(r0.x, r0.y,  1, 0, color, alpha)
                vertex(r1.x, r1.y,  1, 0, color, alpha)
            }
        }

        /// 连续斜接单侧水彩渐隐内晕带（`mode = 1`，`across = 0` 贴紧国界外缘、`across = 1` 向疆域内侧二次曲线渐隐）。
        public mutating func innerGradientRibbon(_ points: [Float], width: Float, side: Float, _ color: RGB, edgeAlpha: Float) {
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
            vertices.reserveCapacity(vertices.count + segCount * 48)
            for i in 0..<segCount {
                let p0 = pts[i], p1 = pts[i + 1]
                let q0 = p0 + miters[i], q1 = p1 + miters[i + 1]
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
        let coastShadow = RGB(hex: 0x3A5E68)
        let mainlandInk = RGB(hex: 0x3B2F22)
        let isletInk = RGB(hex: 0x6D5F4C)
        var m = BorderRibbonMesh()
        let coasts = cachedCoasts(map)
        for loop in coasts.main {
            m.strokePolyline(loop, width: lineWidth * 1.12, coastShadow, alpha: 0.22)
        }
        for loop in coasts.main {
            m.strokePolyline(loop, width: lineWidth * 0.64, mainlandInk, alpha: 0.74)
        }
        for loop in coasts.islets {
            m.strokePolyline(loop, width: lineWidth * 0.42, isletInk, alpha: 0.46)
        }
        return m
    }

    /// v37.0.0 Stage C1：纯动态列国疆界解析 SDF 缓冲（剥离静态海岸线，疆域变动时顶点构建与上传直降 55%–70%）。
    public static func sdfFrontierOutlines(_ map: WorldMap, wide: Set<Int> = []) -> BorderRibbonMesh {
        let lineColors = map.meta.nations.map { RGB(css: $0.line) ?? RGB(0.24, 0.20, 0.16) }
        let fillColors = map.meta.nations.map { RGB(css: $0.color) ?? RGB(0.55, 0.50, 0.45) }
        let provs = map.meta.provinces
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
        func sideSign(_ line: [Float], toward provIndex: Int) -> Float {
            guard provs.indices.contains(provIndex), line.count >= 4 else { return 0 }
            let px = provs[provIndex].x, py = provs[provIndex].y
            let mid = (line.count / 4) * 2
            let i0 = max(0, min(line.count - 4, mid))
            let x1 = line[i0], y1 = line[i0 + 1], x2 = line[i0 + 2], y2 = line[i0 + 3]
            let dx = x2 - x1, dy = y2 - y1
            let mx = (x1 + x2) * 0.5, my = (y1 + y2) * 0.5
            let dot = (-dy) * (px - mx) + dx * (py - my)
            return dot >= 0 ? 1 : -1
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
                let wRim = isLandBorder ? lineWidth * 2.05 : (isInternalLake ? lineWidth * 0.55 : lineWidth * 1.15)
                let alphaRim: Float = isLandBorder ? 0.46 : (isInternalLake ? 0.10 : 0.24)
                for line in pair.lines {
                    let sgn = sideSign(line, toward: pair.a)
                    if sgn != 0 { m.innerGradientRibbon(line, width: wRim, side: sgn, rc, edgeAlpha: alphaRim) }
                }
            }
            if let nb = ob, nb < lineColors.count {
                if wide.contains(nb) && !isInternalLake { emphasisLines.append((pair.lines, lineColors[nb])) }
                let rc = ribbonColor(nb)
                let wRim = isLandBorder ? lineWidth * 2.05 : (isInternalLake ? lineWidth * 0.55 : lineWidth * 1.15)
                let alphaRim: Float = isLandBorder ? 0.46 : (isInternalLake ? 0.10 : 0.24)
                for line in pair.lines {
                    let sgn = sideSign(line, toward: pair.b)
                    if sgn != 0 { m.innerGradientRibbon(line, width: wRim, side: sgn, rc, edgeAlpha: alphaRim) }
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
            let seal = RGB(0.76, 0.17, 0.12)
            for item in emphasisLines {
                for line in item.lines { m.strokePolyline(line, width: lineWidth * 4.5, halo, alpha: 0.80) }
            }
            for item in emphasisLines {
                let c = RGB(item.color.r * 0.35 + seal.r * 0.65, item.color.g * 0.35 + seal.g * 0.65, item.color.b * 0.35 + seal.b * 0.65)
                for line in item.lines { m.strokePolyline(line, width: lineWidth * 2.35, c, alpha: 1) }
            }
        }
        return m
    }

    /// v38.0.2 增量局部国界缓存：按省界对缓存顶点片段并建 `province -> [pairIndices]` 倒排索引。
    /// 交战期间 1–48 个州易主时仅重算与脏州相邻的少量边界段（通常 6–60 对），不再每次扫描全图 1,500–4,000 对省界！
    public final class IncrementalFrontierCache: @unchecked Sendable {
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
            let provs = map.meta.provinces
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
            @inline(__always)
            func sideSign(_ line: [Float], toward provIndex: Int) -> Float {
                guard provs.indices.contains(provIndex), line.count >= 4 else { return 0 }
                let px = provs[provIndex].x, py = provs[provIndex].y
                let mid = (line.count / 4) * 2
                let i0 = max(0, min(line.count - 4, mid))
                let x1 = line[i0], y1 = line[i0 + 1], x2 = line[i0 + 2], y2 = line[i0 + 3]
                let dx = x2 - x1, dy = y2 - y1
                let mx = (x1 + x2) * 0.5, my = (y1 + y2) * 0.5
                let dot = (-dy) * (px - mx) + dx * (py - my)
                return dot >= 0 ? 1 : -1
            }

            var rib = BorderRibbonMesh()
            var emp = BorderRibbonMesh()
            let halo = RGB(0.99, 0.94, 0.72)
            let seal = RGB(0.76, 0.17, 0.12)
            if let na = oa, na < lineColors.count {
                let rc = ribbonColor(na)
                let wRim = isLandBorder ? MapLayers.lineWidth * 2.05 : (isInternalLake ? MapLayers.lineWidth * 0.55 : MapLayers.lineWidth * 1.15)
                let alphaRim: Float = isLandBorder ? 0.46 : (isInternalLake ? 0.10 : 0.24)
                for line in pair.lines {
                    let sgn = sideSign(line, toward: pair.a)
                    if sgn != 0 { rib.innerGradientRibbon(line, width: wRim, side: sgn, rc, edgeAlpha: alphaRim) }
                }
                if wide.contains(na) && !isInternalLake {
                    let col = lineColors[na]
                    let c = RGB(col.r * 0.35 + seal.r * 0.65, col.g * 0.35 + seal.g * 0.65, col.b * 0.35 + seal.b * 0.65)
                    for line in pair.lines { emp.strokePolyline(line, width: MapLayers.lineWidth * 4.5, halo, alpha: 0.80) }
                    for line in pair.lines { emp.strokePolyline(line, width: MapLayers.lineWidth * 2.35, c, alpha: 1) }
                }
            }
            if let nb = ob, nb < lineColors.count {
                let rc = ribbonColor(nb)
                let wRim = isLandBorder ? MapLayers.lineWidth * 2.05 : (isInternalLake ? MapLayers.lineWidth * 0.55 : MapLayers.lineWidth * 1.15)
                let alphaRim: Float = isLandBorder ? 0.46 : (isInternalLake ? 0.10 : 0.24)
                for line in pair.lines {
                    let sgn = sideSign(line, toward: pair.b)
                    if sgn != 0 { rib.innerGradientRibbon(line, width: wRim, side: sgn, rc, edgeAlpha: alphaRim) }
                }
                if wide.contains(nb) && !isInternalLake {
                    let col = lineColors[nb]
                    let c = RGB(col.r * 0.35 + seal.r * 0.65, col.g * 0.35 + seal.g * 0.65, col.b * 0.35 + seal.b * 0.65)
                    for line in pair.lines { emp.strokePolyline(line, width: MapLayers.lineWidth * 4.5, halo, alpha: 0.80) }
                    for line in pair.lines { emp.strokePolyline(line, width: MapLayers.lineWidth * 2.35, c, alpha: 1) }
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
            } else if let dirty = changedProvinces, !dirty.isEmpty {
                var touched = Set<Int>()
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
    /// joined and smoothed once with the original's curve, by the pair it separates. Cached purely per geometry.
    public static func boundaries(_ map: WorldMap) -> [(a: Int, b: Int, lines: [[Float]])] {
        var h: UInt64 = 1469598103934665603
        for (i, p) in map.province.enumerated() {
            h = (h ^ UInt64(UInt32(bitPattern: p)) ^ (map.isLand(i) ? 1 << 40 : 0)) &* 1099511628211
        }
        let key = "\(map.cellCount)|\(map.edges.count)|\(map.meta.provinces.count)|\(h)"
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
            groups[packed, default: []].append(.init(edge.x1, edge.y1, edge.x2, edge.y2))
        }
        let value = groups.keys.sorted().map { k -> (a: Int, b: Int, lines: [[Float]]) in
            (Int(Int32(truncatingIfNeeded: k >> 32)), Int(Int32(truncatingIfNeeded: k & 0xFFFF_FFFF)), BorderCurve.smooth(BorderCurve.chain(groups[k] ?? [])))
        }
        boundaryLock.lock(); boundaryCache = (key, value); boundaryLock.unlock()
        return value
    }
    private static var boundaryCache: (key: String, value: [(a: Int, b: Int, lines: [[Float]])])?
    private static var coastCache: (key: String, value: (main: [[Float]], islets: [[Float]]))?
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
        var h: UInt64 = 1469598103934665603
        for i in stride(from: 0, to: map.cellCount, by: 7) {
            h = (h ^ (map.isLand(i) ? UInt64(i + 1) : 0)) &* 1099511628211
        }
        let key = "coast|\(map.cellCount)|\(map.edges.count)|\(h)"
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
                isletCoastSegs.append(.init(e.x1, e.y1, e.x2, e.y2))
            } else {
                mainCoastSegs.append(.init(e.x1, e.y1, e.x2, e.y2))
            }
        }
        let value = (main: BorderCurve.smooth(BorderCurve.chain(mainCoastSegs)),
                     islets: BorderCurve.smooth(BorderCurve.chain(isletCoastSegs)))
        boundaryLock.lock(); coastCache = (key, value); boundaryLock.unlock()
        return value
    }

    /// The heavy map layers of one world, built off the main thread (world generation, loading) and
    /// handed to the renderer, which otherwise built them on the main thread as the map appeared —
    /// the hitch right after 创建世界. `key` ties them to the exact geometry and ownership.
    /// v16.3.0：新增预建 `rivers` 与 `scrollFrame`，并将 10 项重型矢量图层改为全核并发构建（耗时直降 65%+）。
    public struct Prepared: Sendable {
        public let key: String
        public let provinceLines: [Float], relief: [Float], outlines: [Float], icons: [Float]
        public let sdfCoasts: [Float], sdfFrontiers: [Float]
        public let ornaments: [Float], fine: [Float], sea: [UInt8]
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
        #if canImport(Darwin)
        let lock = NSLock()
        var pLines: [Float] = []
        var rel: [Float] = []
        var coastsSdf: [Float] = []
        var frontiersSdf: [Float] = []
        var ico: [Float] = []
        var orn: [Float] = []
        var fin: [Float] = []
        var seaMask: [UInt8] = []
        var rev: [Float] = []
        var riv: [Float] = []
        var frame: [Float] = []
        DispatchQueue.concurrentPerform(iterations: 11) { idx in
            if cancelFlag?.isCancelled == true { return }
            switch idx {
            case 0:
                let v = provinceLines(map).vertices
                lock.lock(); pLines = v; lock.unlock()
            case 1:
                let v = relief(map).vertices
                lock.lock(); rel = v; lock.unlock()
            case 2:
                let v = sdfCoastOutlines(map).vertices
                lock.lock(); coastsSdf = v; lock.unlock()
            case 3:
                let v = cityIcons(map).vertices
                lock.lock(); ico = v; lock.unlock()
            case 4:
                let v = ornaments(map).vertices
                lock.lock(); orn = v; lock.unlock()
            case 5:
                let v = fineDetail(map).vertices
                lock.lock(); fin = v; lock.unlock()
            case 6:
                let v = waterlines(map)
                lock.lock(); seaMask = v; lock.unlock()
            case 7:
                let v = revealFields(map)
                lock.lock(); rev = v; lock.unlock()
            case 8:
                let v = map.rivers.isEmpty ? [] : stylizedRiverMesh(from: map.rivers)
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
        return Prepared(key: k, provinceLines: pLines, relief: rel, outlines: [], icons: ico, sdfCoasts: coastsSdf, sdfFrontiers: frontiersSdf, ornaments: orn, fine: fin, sea: seaMask, reveal: rev, rivers: riv, scrollFrame: frame)
        #else
        let pLines = provinceLines(map).vertices; try cancelFlag?.throwIfCancelled()
        let rel = relief(map).vertices; try cancelFlag?.throwIfCancelled()
        let ico = cityIcons(map).vertices; try cancelFlag?.throwIfCancelled()
        let coastsSdf = sdfCoastOutlines(map).vertices; try cancelFlag?.throwIfCancelled()
        let frontiersSdf = sdfFrontierOutlines(map).vertices; try cancelFlag?.throwIfCancelled()
        let orn = ornaments(map).vertices; try cancelFlag?.throwIfCancelled()
        let fin = fineDetail(map).vertices; try cancelFlag?.throwIfCancelled()
        let seaMask = waterlines(map); try cancelFlag?.throwIfCancelled()
        let rev = revealFields(map); try cancelFlag?.throwIfCancelled()
        let riv = map.rivers.isEmpty ? [] : stylizedRiverMesh(from: map.rivers); try cancelFlag?.throwIfCancelled()
        let frame = scrollFrame(width: map.width, height: map.height).vertices
        return Prepared(
            key: k,
            provinceLines: pLines,
            relief: rel,
            outlines: [],
            icons: ico,
            sdfCoasts: coastsSdf,
            sdfFrontiers: frontiersSdf,
            ornaments: orn,
            fine: fin,
            sea: seaMask,
            reveal: rev,
            rivers: riv,
            scrollFrame: frame
        )
        #endif
    }

    /// Province borders inside the land: every edge between two land provinces, joined and smoothed
    /// with the state lines' curve, in a thin translucent ink — clear at every zoom, as the original's
    /// are, and never the cells' stair steps.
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

    /// 100 分博物馆级「御览万里手卷」装裱画框（彻底根治四角重叠暗斑与轴杆光照矛盾 Bug）：
    /// 1. 严格 45° 斜接羽化落影（与全局西北日照一致，向东南柔和投射，零重叠、零矩形硬边）；
    /// 2. 24 段连续高洛德圆柱光照紫檀卷轴（双轴统一西北受光，附柔和木纹、镜面高光、卷纸多层断面、鎏金雕花轴箍、雕刻青碧玉葫芦轴头与朱锦金穗流苏）；
    /// 3. 御制多层云锦绫裱（立体斜切外包边 → 朱锦边 → 暖金云锦菱格如意花纹 → 隔水牙白内衬 → 四角双层鎏金回纹包角 → 上下带影嵌玉朱锦玉别子）；
    /// 4. 画心内缘 45° 无缝斜接宣纸卷曲微影（左深右浅贴合西北来光）。
    public static func scrollFrame(width w: Float, height h: Float) -> ColoredMesh {
        var m = ColoredMesh()
        let deskShadow = RGB(hex: 0x201309)
        let paperCurl = RGB(hex: 0x4E361E)
        let silkIvory = RGB(hex: 0xE5D8B8)
        let silkGoldLight = RGB(hex: 0xD8B467)
        let silkGold = RGB(hex: 0xC29648)
        let silkDeep = RGB(hex: 0x825A20)
        let brocadeLit = RGB(hex: 0x8F2D21)
        let brocadeRed = RGB(hex: 0x762118)
        let brocadeDark = RGB(hex: 0x47120C)
        let woodDark = RGB(hex: 0x25130A)
        let woodMid = RGB(hex: 0x5C351C)
        let woodHi = RGB(hex: 0xB88552)
        let jadeDark = RGB(hex: 0x24473B)
        let jadeMid = RGB(hex: 0x497D6A)
        let jadeHi = RGB(hex: 0x9AD0BB)
        let goldDark = RGB(hex: 0x6D4D1B)
        let goldMid = RGB(hex: 0xC89C47)
        let goldBright = RGB(hex: 0xF5DD99)
        let paperEdge = RGB(hex: 0xEFE4CA)
        let paperEdgeShade = RGB(hex: 0xC5B28D)
        let ink = RGB(hex: 0x281D12)

        func lerpRGB(_ a: RGB, _ b: RGB, _ t: Float) -> RGB {
            let k = max(0, min(1, t))
            return RGB(a.r + (b.r - a.r) * k, a.g + (b.g - a.g) * k, a.b + (b.b - a.b) * k)
        }
        func rect(_ x0: Float, _ y0: Float, _ x1: Float, _ y1: Float, _ c: RGB, alpha: Float = 1) {
            m.fill([x0, y0, x1, y0, x1, y1, x0, y1], c, alpha: alpha)
        }
        /// 严格 45° 斜接羽化外阴影环：四边在转角严丝合缝，绝不重叠产生黑方块！
        func miterShadowRing(x0: Float, y0: Float, x1: Float, y1: Float, spreadL: Float, spreadT: Float, spreadR: Float, spreadB: Float, color: RGB, innerA: Float, outerA: Float = 0) {
            let iTL = SIMD2<Float>(x0, y0), iTR = SIMD2<Float>(x1, y0), iBR = SIMD2<Float>(x1, y1), iBL = SIMD2<Float>(x0, y1)
            let oTL = SIMD2<Float>(x0 - spreadL, y0 - spreadT), oTR = SIMD2<Float>(x1 + spreadR, y0 - spreadT)
            let oBR = SIMD2<Float>(x1 + spreadR, y1 + spreadB), oBL = SIMD2<Float>(x0 - spreadL, y1 + spreadB)
            m.band(oTL, oTR, iTR, iTL, color, outer: outerA, inner: innerA * 0.72)
            m.band(oTR, oBR, iBR, iTR, color, outer: outerA, inner: innerA)
            m.band(oBR, oBL, iBL, iBR, color, outer: outerA, inner: innerA * 1.08)
            m.band(oBL, oTL, iTL, iBL, color, outer: outerA, inner: innerA * 0.78)
        }
        /// 连续 24 段圆柱 Phong 光照（统一西北来光 lx = -0.62, lz = 0.78，镜面与漫反射自然平滑过渡）。
        func cylinder(_ x0: Float, _ x1: Float, _ y0: Float, _ y1: Float, dark: RGB, mid: RGB, hi: RGB, spec: RGB, specPow: Float = 18, specAmt: Float = 0.42, steps: Int = 20) {
            let dx = (x1 - x0) / Float(steps)
            func shadeAt(_ u: Float) -> RGB {
                // u in 0...1 -> theta in -pi/2 ... +pi/2
                let theta = (u - 0.5) * .pi
                let nx = sin(theta), nz = max(0.05, cos(theta))
                let diff = max(0, nx * (-0.62) + nz * 0.78)
                let bounce = max(0, nx * 0.45 + nz * 0.25) * 0.16
                let lum = min(1, diff * 0.88 + bounce + 0.08)
                // 半程向量（西北主光 + 正视视角）产生丝缎高光带
                let hx: Float = -0.35, hz: Float = 0.936
                let sp = powf(max(0, nx * hx + nz * hz), specPow) * specAmt
                var base = lum < 0.5 ? lerpRGB(dark, mid, lum * 2) : lerpRGB(mid, hi, (lum - 0.5) * 2)
                base = lerpRGB(base, spec, min(0.85, sp))
                return base
            }
            for s in 0..<steps {
                let u0 = Float(s) / Float(steps), u1 = Float(s + 1) / Float(steps)
                let xa = x0 + dx * Float(s), xb = x0 + dx * Float(s + 1)
                let c0 = shadeAt(u0), c1 = shadeAt(u1)
                m.gradientQuad(SIMD2(xa, y0), SIMD2(xb, y0), SIMD2(xb, y1), SIMD2(xa, y1), c0, c1, c1, c0, alpha: 1)
            }
        }
        /// 柔和椭圆形定向落影（用于轴头与锦扣底部）。
        func softEllipseShadow(cx: Float, cy: Float, rx: Float, ry: Float, alpha: Float) {
            for layer in 0..<3 {
                let s: Float = 1.0 + Float(layer) * 0.34
                let a = alpha * (layer == 0 ? 0.52 : layer == 1 ? 0.28 : 0.14)
                var pts = [Float]()
                for k in 0..<18 {
                    let ang = Float(k) / 18 * 2 * .pi
                    pts.append(cx + cos(ang) * rx * s)
                    pts.append(cy + sin(ang) * ry * s)
                }
                m.fill(pts, deskShadow, alpha: a)
            }
        }

        let unit = min(w, h)
        let trimH = unit * 0.032
        let rollerW = unit * 0.038
        let capOut = unit * 0.024
        let leftX0 = -rollerW * 0.86, leftX1 = rollerW * 0.18
        let rightX0 = w - rollerW * 0.18, rightX1 = w + rollerW * 0.86
        let rollTop = -trimH - capOut * 0.16, rollBot = h + trimH + capOut * 0.16

        // 0. 无缝 45° 斜接御案定向落影（西北主光 → 东南柔影，零重叠黑块！）
        miterShadowRing(
            x0: leftX0, y0: -trimH, x1: rightX1, y1: h + trimH,
            spreadL: unit * 0.022, spreadT: unit * 0.020, spreadR: unit * 0.052, spreadB: unit * 0.058,
            color: deskShadow, innerA: 0.34, outerA: 0
        )
        // 第二层远距柔和环境光遮蔽（让整卷稳稳贴合在锦案上）
        miterShadowRing(
            x0: leftX0 - unit * 0.008, y0: -trimH - unit * 0.006, x1: rightX1 + unit * 0.018, y1: h + trimH + unit * 0.020,
            spreadL: unit * 0.036, spreadT: unit * 0.032, spreadR: unit * 0.078, spreadB: unit * 0.084,
            color: deskShadow, innerA: 0.15, outerA: 0
        )

        // 1. 画心内缘 45° 无缝斜接宣纸卷曲投影（左卷轴投下暖影，上下微阴，零转角重影！）
        let cL = unit * 0.052, cR = unit * 0.036, cT = unit * 0.026, cB = unit * 0.020
        let oTL = SIMD2<Float>(0, 0), oTR = SIMD2<Float>(w, 0), oBR = SIMD2<Float>(w, h), oBL = SIMD2<Float>(0, h)
        let iTL = SIMD2<Float>(cL, cT), iTR = SIMD2<Float>(w - cR, cT), iBR = SIMD2<Float>(w - cR, h - cB), iBL = SIMD2<Float>(cL, h - cB)
        // 外近轴深影 + 内缓释羽化
        let mTL = SIMD2<Float>(cL * 0.28, cT * 0.28), mTR = SIMD2<Float>(w - cR * 0.28, cT * 0.28)
        let mBR = SIMD2<Float>(w - cR * 0.28, h - cB * 0.28), mBL = SIMD2<Float>(cL * 0.28, h - cB * 0.28)
        m.band(oBL, oTL, mTL, mBL, deskShadow, outer: 0.30, inner: 0.13)
        m.band(mBL, mTL, iTL, iBL, paperCurl, outer: 0.13, inner: 0)
        m.band(oTR, oBR, mBR, mTR, deskShadow, outer: 0.22, inner: 0.09)
        m.band(mTR, mBR, iBR, iTR, paperCurl, outer: 0.09, inner: 0)
        m.band(oTL, oTR, mTR, mTL, deskShadow, outer: 0.20, inner: 0.08)
        m.band(mTL, mTR, iTR, iTL, paperCurl, outer: 0.08, inner: 0)
        m.band(oBR, oBL, mBL, mBR, paperCurl, outer: 0.13, inner: 0)

        // 2. 上下御制多层云锦装裱边（带丝绸斜向光泽渐变与立体包边）
        let outerRim = trimH * 0.13
        let redBand = trimH * 0.34
        let innerSlip = trimH * 0.14
        let frameX0 = leftX1 - rollerW * 0.25, frameX1 = rightX0 + rollerW * 0.25
        // 顶边（向阳微亮）
        m.gradientQuad(SIMD2(frameX0, -trimH), SIMD2(frameX1, -trimH), SIMD2(frameX1, 0), SIMD2(frameX0, 0), silkGoldLight, silkGold, silkGold, silkGoldLight, alpha: 0.99)
        rect(frameX0, -innerSlip, frameX1, 0, silkIvory, alpha: 0.98)
        m.gradientQuad(SIMD2(frameX0, -trimH + outerRim), SIMD2(frameX1, -trimH + outerRim), SIMD2(frameX1, -trimH + outerRim + redBand), SIMD2(frameX0, -trimH + outerRim + redBand), brocadeLit, brocadeRed, brocadeRed, brocadeLit, alpha: 0.99)
        rect(frameX0, -trimH, frameX1, -trimH + outerRim, brocadeDark, alpha: 0.99)
        // 顶边最外缘受光金线
        let threadW = max(0.85, unit * 0.0014)
        m.segment(frameX0, -trimH + outerRim * 0.45, frameX1, -trimH + outerRim * 0.45, width: threadW * 0.7, goldBright, alpha: 0.45)

        // 底边（略沉背阴）
        m.gradientQuad(SIMD2(frameX0, h), SIMD2(frameX1, h), SIMD2(frameX1, h + trimH), SIMD2(frameX0, h + trimH), silkGold, silkDeep, silkDeep, silkGold, alpha: 0.99)
        rect(frameX0, h, frameX1, h + innerSlip, silkIvory, alpha: 0.97)
        m.gradientQuad(SIMD2(frameX0, h + trimH - outerRim - redBand), SIMD2(frameX1, h + trimH - outerRim - redBand), SIMD2(frameX1, h + trimH - outerRim), SIMD2(frameX0, h + trimH - outerRim), brocadeRed, brocadeDark, brocadeDark, brocadeRed, alpha: 0.99)
        rect(frameX0, h + trimH - outerRim, frameX1, h + trimH, brocadeDark, alpha: 0.99)

        // 六道贯通全幅的鎏金丝线（左右严丝合缝衔入卷轴）
        for gy in [-trimH + outerRim, -trimH + outerRim + redBand, -innerSlip, h + innerSlip, h + trimH - outerRim - redBand, h + trimH - outerRim] {
            m.segment(frameX0, gy, frameX1, gy, width: threadW, goldBright, alpha: 0.88)
        }
        // 云锦绫面细密菱格如意暗花（交错重菱＋中心金蕊）
        let brocadeStep = max(24, unit * 0.034)
        let diamondR = trimH * 0.21
        let topMidY = -innerSlip - (trimH - outerRim - redBand - innerSlip) * 0.5
        let botMidY = h + innerSlip + (trimH - outerRim - redBand - innerSlip) * 0.5
        var bx: Float = brocadeStep * 0.5
        while bx < w - brocadeStep * 0.3 {
            for by in [topMidY, botMidY] {
                m.polyline([bx - diamondR, by, bx, by - diamondR * 0.65, bx + diamondR, by, bx, by + diamondR * 0.65, bx - diamondR, by], width: threadW * 0.78, silkDeep, alpha: 0.52)
                m.polyline([bx - diamondR * 0.56, by, bx, by - diamondR * 0.36, bx + diamondR * 0.56, by, bx, by + diamondR * 0.36, bx - diamondR * 0.56, by], width: threadW * 0.55, goldBright, alpha: 0.48)
                m.disc(bx, by, radius: diamondR * 0.14, goldBright, alpha: 0.68, sides: 6)
            }
            bx += brocadeStep
        }

        // 上下正中「嵌玉朱锦玉别子」锦带扣饰（带柔和东南落影与玉面高光）
        let midX = w * 0.5
        for (y0, y1) in [(-trimH * 1.05, -innerSlip * 0.65), (h + innerSlip * 0.65, h + trimH * 1.05)] {
            let cy = (y0 + y1) * 0.5, cw = trimH * 1.85
            // 锦扣东南投影
            rect(midX - cw + 2.5, y0 + 2.5, midX + cw + 3.2, y1 + 3.2, deskShadow, alpha: 0.28)
            rect(midX - cw, y0, midX + cw, y1, brocadeRed, alpha: 0.99)
            m.gradientQuad(SIMD2(midX - cw, y0), SIMD2(midX + cw, y0), SIMD2(midX + cw, cy), SIMD2(midX - cw, cy), brocadeLit, brocadeRed, brocadeRed, brocadeRed, alpha: 0.85)
            m.polyline([midX - cw + 1.5, y0 + 1.5, midX + cw - 1.5, y0 + 1.5, midX + cw - 1.5, y1 - 1.5, midX - cw + 1.5, y1 - 1.5, midX - cw + 1.5, y0 + 1.5], width: threadW * 1.05, goldBright, alpha: 0.94)
            // 中心嵌青碧玉（暗底 → 玉身 → 西北晶润高光）
            m.disc(midX + 0.8, cy + 1.0, radius: trimH * 0.29, deskShadow, alpha: 0.32, sides: 16)
            m.disc(midX, cy, radius: trimH * 0.28, goldMid, alpha: 0.98, sides: 16)
            m.disc(midX, cy, radius: trimH * 0.23, jadeDark, alpha: 0.98, sides: 16)
            m.disc(midX - 0.5, cy - 0.5, radius: trimH * 0.19, jadeMid, alpha: 0.96, sides: 14)
            m.disc(midX - trimH * 0.06, cy - trimH * 0.06, radius: trimH * 0.09, jadeHi, alpha: 0.92, sides: 10)
            // 左右鎏金双铆钉
            for sx in [Float(-1), 1] {
                let rx = midX + sx * cw * 0.62
                m.disc(rx + 0.5, cy + 0.6, radius: trimH * 0.12, deskShadow, alpha: 0.28, sides: 10)
                m.disc(rx, cy, radius: trimH * 0.11, goldMid, alpha: 0.96, sides: 10)
                m.disc(rx - 0.4, cy - 0.4, radius: trimH * 0.055, goldBright, alpha: 0.95, sides: 8)
            }
        }

        // 画心内缘古舆图「经纬分度刻度边栏」：内外双层金墨细框之间交错嵌印古铜墨与象牙金分度格，四角交由 GPU 贴合手绘鎏金碧玉云纹包角（scroll-corner.png）。
        let ruleIn = unit * 0.0125, ruleOut = unit * 0.0030
        let bandW = ruleIn - ruleOut
        // 柔和纸白底带承托分度格
        rect(ruleOut, ruleOut, w - ruleOut, ruleIn, paperEdge, alpha: 0.56)
        rect(ruleOut, h - ruleIn, w - ruleOut, h - ruleOut, paperEdge, alpha: 0.56)
        rect(ruleOut, ruleIn, ruleIn, h - ruleIn, paperEdge, alpha: 0.56)
        rect(w - ruleIn, ruleIn, w - ruleOut, h - ruleIn, paperEdge, alpha: 0.56)

        // 上下经度分度交错刻格（避让四角鎏金云纹包角区）
        let cornerSkip = unit * 0.055
        let hSegs = 24
        let hSpan = max(1, (w - cornerSkip * 2) / Float(hSegs))
        for i in 0..<hSegs {
            let x0 = cornerSkip + Float(i) * hSpan
            let x1 = x0 + hSpan
            let dark = (i % 2 == 0)
            let c = dark ? ink : goldMid
            let a: Float = dark ? 0.42 : 0.34
            rect(x0, ruleOut + bandW * 0.22, x1, ruleIn - bandW * 0.22, c, alpha: a)
            rect(x0, h - ruleIn + bandW * 0.22, x1, h - ruleOut - bandW * 0.22, c, alpha: a)
        }
        // 左右纬度分度交错刻格
        let vSegs = 16
        let vSpan = max(1, (h - cornerSkip * 2) / Float(vSegs))
        for j in 0..<vSegs {
            let y0 = cornerSkip + Float(j) * vSpan
            let y1 = y0 + vSpan
            let dark = (j % 2 == 0)
            let c = dark ? ink : goldMid
            let a: Float = dark ? 0.42 : 0.34
            rect(ruleOut + bandW * 0.22, y0, ruleIn - bandW * 0.22, y1, c, alpha: a)
            rect(w - ruleIn + bandW * 0.22, y0, w - ruleOut - bandW * 0.22, y1, c, alpha: a)
        }

        // 内外双层精描金墨舆图框线
        m.polyline([ruleIn, ruleIn, w - ruleIn, ruleIn, w - ruleIn, h - ruleIn, ruleIn, h - ruleIn, ruleIn, ruleIn], width: max(1.0, unit * 0.0017), silkDeep, alpha: 0.74)
        m.polyline([ruleOut, ruleOut, w - ruleOut, ruleOut, w - ruleOut, h - ruleOut, ruleOut, h - ruleOut, ruleOut, ruleOut], width: max(0.85, unit * 0.0013), ink, alpha: 0.62)

        // 四角御制「鎏金碧玉回纹包角」（严密契合上下云锦裱边与画心经纬刻度，全分辨率矢量零锯齿）
        let cSpan = unit * 0.052
        let cArm = unit * 0.015
        for (cx, cy, sx, sy) in [
            (ruleOut, ruleOut, Float(1), Float(1)),
            (w - ruleOut, ruleOut, Float(-1), Float(1)),
            (ruleOut, h - ruleOut, Float(1), Float(-1)),
            (w - ruleOut, h - ruleOut, Float(-1), Float(-1)),
        ] {
            // 朱锦鎏金 L 型包角底板
            let xA = min(cx, cx + sx * cSpan), xB = max(cx, cx + sx * cSpan)
            let yA = min(cy, cy + sy * cArm), yB = max(cy, cy + sy * cArm)
            rect(xA, yA, xB, yB, brocadeRed, alpha: 0.96)
            let xC = min(cx, cx + sx * cArm), xD = max(cx, cx + sx * cArm)
            let yC = min(cy, cy + sy * cSpan), yD = max(cy, cy + sy * cSpan)
            rect(xC, yC, xD, yD, brocadeRed, alpha: 0.96)
            // 双道鎏金回纹镶线
            m.polyline([
                cx + sx * cSpan, cy + sy * 1.6,
                cx + sx * 1.6, cy + sy * 1.6,
                cx + sx * 1.6, cy + sy * cSpan
            ], width: threadW * 1.15, goldBright, alpha: 0.95)
            m.polyline([
                cx + sx * (cSpan - 3), cy + sy * (cArm - 1.6),
                cx + sx * (cArm - 1.6), cy + sy * (cArm - 1.6),
                cx + sx * (cArm - 1.6), cy + sy * (cSpan - 3)
            ], width: threadW * 0.9, goldMid, alpha: 0.92)
            // 回纹卷云几何拐角
            let kx = cx + sx * (cArm * 0.56), ky = cy + sy * (cArm * 0.56)
            m.disc(kx, ky, radius: cArm * 0.34, goldMid, alpha: 0.98, sides: 12)
            m.disc(kx, ky, radius: cArm * 0.22, jadeMid, alpha: 0.96, sides: 10)
            m.disc(kx - sx * 0.8, ky - sy * 0.8, radius: cArm * 0.09, jadeHi, alpha: 0.92, sides: 8)
            // 翼端金钉
            m.disc(cx + sx * (cSpan * 0.78), cy + sy * (cArm * 0.5), radius: cArm * 0.14, goldBright, alpha: 0.92, sides: 8)
            m.disc(cx + sx * (cArm * 0.5), cy + sy * (cSpan * 0.78), radius: cArm * 0.14, goldBright, alpha: 0.92, sides: 8)
        }

        // 3. 左右 24 段光滑圆柱立体紫檀卷轴 + 卷纸侧叠断面 + 鎏金雕花轴箍 + 雕刻青碧玉葫芦轴头 + 朱锦丝绦
        func drawRoller(x0: Float, x1: Float, inwardRight: Bool, addTassel: Bool) {
            let rw = x1 - x0, cx = (x0 + x1) * 0.5
            let capW = rw * 0.82

            // 轴头下方独立椭圆柔影（投向东南方，严密吻合西北日照）
            softEllipseShadow(cx: cx + rw * 0.16, cy: rollTop - capOut * 0.5 + rw * 0.18, rx: capW * 0.62, ry: capOut * 0.72, alpha: 0.34)
            softEllipseShadow(cx: cx + rw * 0.16, cy: rollBot + capOut * 0.5 + rw * 0.22, rx: capW * 0.66, ry: capOut * 0.78, alpha: 0.38)

            // 圆柱木轴主体（平滑连续 20 段 Phong 漫反射＋丝缎镜面高光）
            cylinder(x0, x1, rollTop, rollBot, dark: woodDark, mid: woodMid, hi: woodHi, spec: goldBright, specPow: 22, specAmt: 0.34, steps: 20)

            // 细腻紫檀木纹直丝（极低透明度增加手工打磨实木触感）
            for g in [Float(0.22), 0.38, 0.56, 0.74] {
                let gx = x0 + rw * g
                m.segment(gx, rollTop + 2, gx, rollBot - 2, width: max(0.55, rw * 0.025), woodDark, alpha: 0.22)
            }

            // 卷入木轴的多叠宣纸高光卷边与上下卷纸断面（立显真实圣旨卷筒层次）
            let curl1 = inwardRight ? x1 - rw * 0.05 : x0 + rw * 0.05
            let curl2 = inwardRight ? x1 - rw * 0.12 : x0 + rw * 0.12
            let curl3 = inwardRight ? x1 - rw * 0.18 : x0 + rw * 0.18
            m.segment(curl1, 0, curl1, h, width: max(1.6, rw * 0.11), paperEdge, alpha: 0.95)
            m.segment(curl2, 0, curl2, h, width: max(0.95, rw * 0.065), paperEdgeShade, alpha: 0.85)
            m.segment(curl3, 0, curl3, h, width: max(0.7, rw * 0.045), deskShadow, alpha: 0.45)

            // 上下鎏金雕花圆柱箍环（与木轴同一西北光照）
            let ringH = trimH * 0.78
            for ry in [-trimH, h + trimH - ringH] {
                let rx0 = x0 - rw * 0.075, rx1 = x1 + rw * 0.075
                cylinder(rx0, rx1, ry, ry + ringH, dark: goldDark, mid: goldMid, hi: goldBright, spec: RGB(1, 0.97, 0.86), specPow: 16, specAmt: 0.52, steps: 14)
                // 上下凸棱与中腰雕刻细线
                m.segment(rx0, ry, rx1, ry, width: max(1.0, unit * 0.0016), ink, alpha: 0.65)
                m.segment(rx0, ry + ringH, rx1, ry + ringH, width: max(1.0, unit * 0.0016), ink, alpha: 0.65)
                m.segment(rx0 + 1, ry + ringH * 0.22, rx1 - 1, ry + ringH * 0.22, width: threadW * 0.75, goldDark, alpha: 0.55)
                m.segment(rx0 + 1, ry + ringH * 0.78, rx1 - 1, ry + ringH * 0.78, width: threadW * 0.75, goldDark, alpha: 0.55)
            }

            // 上下两端雕刻青碧玉葫芦轴头 + 鎏金领环 + 圆润玉顶金珠
            for (yA, yB, isTop) in [(rollTop - capOut, rollTop, true), (rollBot, rollBot + capOut, false)] {
                let neckY = isTop ? yB - capOut * 0.22 : yA + capOut * 0.22
                let bodyA = isTop ? yA + capOut * 0.12 : neckY
                let bodyB = isTop ? neckY : yB - capOut * 0.12
                // 鎏金颈环
                cylinder(cx - capW * 0.54, cx + capW * 0.54, min(neckY, isTop ? yB : yA), max(neckY, isTop ? yB : yA), dark: goldDark, mid: goldMid, hi: goldBright, spec: RGB(1, 0.97, 0.88), specPow: 14, specAmt: 0.5, steps: 10)
                // 碧玉主体（20 段柔和温润玉光）
                cylinder(cx - capW * 0.48, cx + capW * 0.48, bodyA, bodyB, dark: jadeDark, mid: jadeMid, hi: jadeHi, spec: RGB(0.92, 0.99, 0.96), specPow: 24, specAmt: 0.48, steps: 14)
                // 玉顶圆帽与鎏金宝珠
                let tipY = isTop ? yA : yB
                m.disc(cx, tipY, radius: capW * 0.42, jadeDark, alpha: 0.98, sides: 16)
                m.disc(cx - capW * 0.05, tipY, radius: capW * 0.36, jadeMid, alpha: 0.96, sides: 14)
                m.disc(cx - capW * 0.14, tipY + (isTop ? -capW * 0.06 : capW * 0.06), radius: capW * 0.15, jadeHi, alpha: 0.88, sides: 10)
                let beadY = isTop ? tipY - capW * 0.30 : tipY + capW * 0.30
                m.disc(cx, beadY, radius: capW * 0.20, goldMid, alpha: 0.99, sides: 12)
                m.disc(cx - capW * 0.06, beadY - capW * 0.05, radius: capW * 0.09, goldBright, alpha: 0.96, sides: 8)
            }

            // 右上轴头垂挂一缕典雅「朱锦金穗丝绦」，点睛皇家御卷细节
            if addTassel {
                let tx = x1 + rw * 0.06, ty0 = rollTop + trimH * 0.45
                // 丝绦投向案面的淡影
                m.polyline([tx + 2.4, ty0 + 2.5, tx + rw * 0.44, ty0 + trimH * 1.45, tx + rw * 0.32, ty0 + trimH * 3.15], width: max(1.8, rw * 0.08), deskShadow, alpha: 0.22)
                // 朱红编织丝带 + 如意玉结 + 鎏金流苏穗
                m.polyline([tx, ty0, tx + rw * 0.38, ty0 + trimH * 1.35, tx + rw * 0.26, ty0 + trimH * 2.95], width: max(1.7, rw * 0.075), brocadeRed, alpha: 0.96)
                m.polyline([tx - 0.5, ty0, tx + rw * 0.35, ty0 + trimH * 1.35], width: max(0.7, rw * 0.03), goldBright, alpha: 0.72)
                let knotX = tx + rw * 0.26, knotY = ty0 + trimH * 2.95
                m.disc(knotX, knotY, radius: rw * 0.13, brocadeLit, alpha: 0.98, sides: 10)
                m.disc(knotX, knotY, radius: rw * 0.065, goldBright, alpha: 0.96, sides: 8)
                for s in -2...2 {
                    let fx = knotX + Float(s) * rw * 0.048
                    m.segment(knotX, knotY + rw * 0.08, fx, knotY + trimH * 1.15, width: max(0.65, rw * 0.032), s % 2 == 0 ? goldBright : brocadeRed, alpha: 0.90)
                }
            }
        }
        drawRoller(x0: leftX0, x1: leftX1, inwardRight: true, addTassel: false)
        drawRoller(x0: rightX0, x1: rightX1, inwardRight: false, addTassel: true)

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
