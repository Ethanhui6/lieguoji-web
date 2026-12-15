import Foundation

/// 新世界的原生地图（src/native-bridge/world-map.ts buildWorldMap）：原作格网上的气候与生物群系
/// （original-biomes）、群系色、平滑海岸线（coast-curve）、按海岸距离着色的海面（ocean-coast、original-style）、
/// 河流带（original-rivers）、国名框（original-labels47）与元数据，编成 world.bin 版本 2。
public enum CreationMap {
    static let f = Native.fr

    /// 原作 20k 格网的共享 Voronoi 边（Resources/World/edges20k.bin，双精度）。
    public struct GridEdges: Sendable {
        public let a: [Int], b: [Int], segments: [(Double, Double, Double, Double)]
        public init(data: Data) throws {
            var o = 0
            func u32() -> UInt32 { let v = data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: o, as: UInt32.self) }; o += 4; return UInt32(littleEndian: v) }
            func f64() -> Double { let v = data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: o, as: UInt64.self) }; o += 8; return Double(bitPattern: UInt64(littleEndian: v)) }
            guard data.count >= 12, u32() == 0x4547474c, u32() == 1 else { throw TravelGraph.LoadError.format }
            let n = Int(u32())
            guard data.count == 12 + n * 40 else { throw TravelGraph.LoadError.format }
            var a = [Int](), b = [Int](), s = [(Double, Double, Double, Double)]()
            a.reserveCapacity(n); b.reserveCapacity(n); s.reserveCapacity(n)
            for _ in 0..<n { a.append(Int(Int32(bitPattern: u32()))); b.append(Int(Int32(bitPattern: u32()))); s.append((f64(), f64(), f64(), f64())) }
            self.a = a; self.b = b; segments = s
        }
    }

    /// 地图所需的固定输入：随包格网（world.bin 的多边形、边与站点）、原作格网邻接与双精度边、绘图网格文档。
    public struct Inputs: Sendable {
        public let base: WorldMap, grid: TerrainGraph, edges: GridEdges, document: TerrainDocument
        public init(base: WorldMap, grid: TerrainGraph, edges: GridEdges, document: TerrainDocument) { self.base = base; self.grid = grid; self.edges = edges; self.document = document }
    }

    // MARK: 气候与生物群系（original-biomes）

    static let biomeColors: [[Double]] = [[60, 130, 210], [255, 204, 0], [255, 230, 140], [230, 220, 110], [170, 230, 100], [150, 230, 70], [30, 200, 80],
                                          [80, 220, 30], [50, 190, 70], [90, 140, 60], [180, 160, 100], [220, 240, 255], [20, 180, 70]].map { $0.map { Native.fr($0 / 255) } }
    static func srgbToLinear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
    static func linearToSrgb(_ c: Double) -> Double { c <= 0.0031308 ? 12.92 * c : 1.055 * pow(c, 1 / 2.4) - 0.055 }
    static func jsRound(_ x: Double) -> Double { (x + 0.5).rounded(.down) }

    /// originalClimate + originalBiomeIds：格网自身的降水、气温与河流，按原作 Biomes.define 定群系。
    /// 历史剧本模式下（`historicalRegion != nil && != .custom`）叠加真实大河流域冲积平原水源，避免尼罗河谷/长江/莱茵河流域误判荒漠。
    static func biomes(_ x: Inputs, elevations h: [Int], historicalRegion: HistoricalRegion? = nil, realisticHydrology: Climate.Hydrology? = nil, precomputedGrid: (temperature: [Int8], precipitation: [UInt8])? = nil, climateConfig: CreationClimateConfig? = nil) -> (ids: [UInt8], paths: [[Int]]) {
        let g = x.grid, d = x.document
        let climate: (temperature: [Int8], precipitation: [UInt8])
        if let precomputedGrid {
            climate = precomputedGrid
        } else {
            let heights = h.map { UInt8(min(100, max(0, $0))) }
            climate = Climate.grid(heights, g.cellsX, g.cellsY, config: climateConfig)
        }
        let useRealRivers = (historicalRegion != nil && historicalRegion != .custom)
        let useHydro = (!useRealRivers && realisticHydrology != nil)
        let rivers: Climate.Rivers? = (useRealRivers || useHydro) ? nil : Climate.rivers(points: d.points, triangles: d.triangles, neighbors: g.neighbors, h, climate.precipitation)
        let realRiverMask = useRealRivers ? HistoricalGeography.riverNearMask(region: historicalRegion!, points: g.points, width: g.width, height: g.height) : []
        var ids = [UInt8](repeating: 0, count: h.count)
        for cell in h.indices {
            let nearReal = useRealRivers && cell < realRiverMask.count && realRiverMask[cell]
            let hydroRiver = useHydro && cell < (realisticHydrology?.riverMask.count ?? 0) && (realisticHydrology?.riverMask[cell] ?? false)
            let procRiverId = rivers?.riverIds[cell] ?? 0
            let riverBoost: Double
            if nearReal {
                riverBoost = 6.5
            } else if hydroRiver {
                let q = cell < (realisticHydrology?.flux.count ?? 0) ? (realisticHydrology?.flux[cell] ?? 0) : 0
                riverBoost = min(14.0, max(3.0, pow(max(1.0, q), 0.35) * 1.4))
            } else if procRiverId != 0 {
                riverBoost = max(Double(rivers?.flux[cell] ?? 0) / 10, 2)
            } else {
                riverBoost = 0
            }
            var sum = Double(climate.precipitation[cell]) + riverBoost, n = 1.0
            for j in g.neighbors[cell] where h[j] >= 20 { sum += Double(climate.precipitation[j]); n += 1 }
            ids[cell] = UInt8(Climate.biome(moisture: jsRound(4 + sum / n), temperature: Int(climate.temperature[cell]), height: Double(h[cell]), hasRiver: nearReal || hydroRiver || procRiverId != 0))
        }
        return (ids, rivers?.paths ?? [])
    }

    /// originalBiomeLinear 后按 world-map.ts 转成 sRGB 字节。
    static func biomeRGB(_ g: TerrainGraph, _ ids: [UInt8]) -> [UInt8] {
        let linear = biomeColors.map { $0.map { f(srgbToLinear($0)) } }
        var out = [UInt8](repeating: 0, count: ids.count * 3)
        func srgb(_ v: Double) -> UInt8 {
            let s = jsRound(255 * (v <= 0.0031308 ? 12.92 * v : 1.055 * pow(v, 1 / 2.4) - 0.055))
            return UInt8(max(0, min(255, s)))
        }
        for cell in ids.indices {
            let id = Int(ids[cell]); var rgb: [Double]
            if id == 0 { rgb = biomeColors[3] } else {
                var r = f(linear[id][0] * 10), gg = f(linear[id][1] * 10), b = f(linear[id][2] * 10), n = 10.0
                for j in g.neighbors[cell] { let k = Int(ids[j]); if k == 0 { continue }; r = f(r + linear[k][0]); gg = f(gg + linear[k][1]); b = f(b + linear[k][2]); n += 1 }
                rgb = [f(r / n), f(gg / n), f(b / n)]
            }
            for k in 0..<3 { out[cell * 3 + k] = srgb(rgb[k]) }
        }
        return out
    }

    // MARK: 海岸线（original-layers originalCoast、coast-curve）

    struct PointKey: Hashable { let x: UInt64, y: UInt64
        init(_ x: Double, _ y: Double) { self.x = (x == 0 ? 0.0 : x).bitPattern; self.y = (y == 0 ? 0.0 : y).bitPattern } }
    typealias Segment = (Double, Double, Double, Double)

    static func chains(_ segments: [Segment]) -> [[(Double, Double)]] {
        var ends = [PointKey: [Int]](), used = [Bool](repeating: false, count: segments.count)
        for (i, s) in segments.enumerated() { for k in [PointKey(s.0, s.1), PointKey(s.2, s.3)] { ends[k, default: []].append(i) } }
        func next(_ x: Double, _ y: Double) -> Int { ends[PointKey(x, y)]?.first { !used[$0] } ?? -1 }
        func extend(_ line: inout [(Double, Double)]) {
            var at = line[line.count - 1], i = next(at.0, at.1)
            while i != -1 {
                used[i] = true; let s = segments[i]
                line.append(s.0 == at.0 && s.1 == at.1 ? (s.2, s.3) : (s.0, s.1))
                at = line[line.count - 1]; i = next(at.0, at.1)
            }
        }
        func degree(_ x: Double, _ y: Double) -> Int { ends[PointKey(x, y)]?.count ?? 0 }
        func tip(_ i: Int) -> Int { let s = segments[i]; return degree(s.0, s.1) != 1 && degree(s.2, s.3) != 1 ? 1 : 0 }
        let order = segments.indices.sorted { tip($0) != tip($1) ? tip($0) < tip($1) : $0 < $1 }
        var out = [[(Double, Double)]]()
        for start in order where !used[start] {
            used[start] = true
            var s = segments[start]
            if degree(s.2, s.3) == 1 { s = (s.2, s.3, s.0, s.1) }
            var line = [(s.0, s.1), (s.2, s.3)]
            extend(&line)
            if line[0].0 != line[line.count - 1].0 || line[0].1 != line[line.count - 1].1 {
                var head = [line[0]]
                extend(&head)
                if head.count > 1 { line.insert(contentsOf: head.dropFirst().reversed(), at: 0) }
            }
            out.append(line)
        }
        return out
    }
    static func basis(_ t0: Double) -> [Double] {
        let t = f(t0), t2 = f(t * t), t3 = f(t2 * t)
        return [f(f(f(f(1 - f(t * 3)) + f(t2 * 3)) - t3) / 6), f(f(f(4 - f(t2 * 6)) + f(t3 * 3)) / 6), f(f(f(f(f(t * 3) + 1) + f(t2 * 3)) - f(t3 * 3)) / 6), f(t3 / 6)]
    }
    static func mix(_ p0: (Double, Double), _ p1: (Double, Double), _ p2: (Double, Double), _ p3: (Double, Double), _ b: [Double]) -> (Double, Double) {
        (f(f(f(f(p1.0 * b[1]) + f(p0.0 * b[0])) + f(p2.0 * b[2])) + f(p3.0 * b[3])), f(f(f(f(p1.1 * b[1]) + f(p0.1 * b[0])) + f(p2.1 * b[2])) + f(p3.1 * b[3])))
    }
    static func curveBasis(_ points: [(Double, Double)], _ segments: Int) -> [(Double, Double)] {
        let n = points.count
        if n >= 2 && abs(f(points[0].0 - points[n - 1].0)) < f(0.001) && abs(f(points[0].1 - points[n - 1].1)) < f(0.001) {
            var result = [(Double, Double)]()
            for i in 0..<n {
                let p0 = points[(n - 1 + i) % n], p1 = points[i], p2 = points[(i + 1) % n], p3 = points[(i + 2) % n]
                for j in 0...segments {
                    let point = mix(p0, p1, p2, p3, basis(f(Double(j)) / f(Double(segments))))
                    if let last = result.last, last.0 == point.0 && last.1 == point.1 { continue }
                    result.append(point)
                }
            }
            if let first = result.first, let last = result.last, first.0 != last.0 || first.1 != last.1 { result.append(first) }
            return result
        }
        var result = [(Double, Double)]()
        if n < 2 { return result }
        for i in 0..<(n - 1) {
            let p0 = i > 0 ? points[i - 1] : points[i], p1 = points[i], p2 = points[i + 1], p3 = i < n - 2 ? points[i + 2] : points[i + 1]
            for j in (i != 0 ? 1 : 0)...segments { result.append(mix(p0, p1, p2, p3, basis(f(Double(j)) / f(Double(segments))))) }
        }
        return result
    }
    /// originalCoast：一侧在海平面下的格网边连成链、平滑后的线段（跳过 b < 0 地图矩形外框边，杜绝大洋四边画出假黑岸线与浅滩光晕）。
    static func coast(_ x: Inputs, elevations h: [Int]) -> [Segment] {
        var raw = [Segment]()
        for k in x.edges.a.indices {
            let a = x.edges.a[k], b = x.edges.b[k]
            guard a >= 0 && a < h.count && b >= 0 && b < h.count else { continue }
            let sa = h[a] < 20, sb = h[b] < 20
            if sa != sb { raw.append(x.edges.segments[k]) }
        }
        var out = [Segment]()
        for line in chains(raw) {
            let curve = curveBasis(line.map { (f($0.0), f($0.1)) }, 4)
            var kept = [(Double, Double)]()
            for (i, p) in curve.enumerated() {
                if i == 0 || i == curve.count - 1 { kept.append(p); continue }
                let prev = curve[i - 1]
                if abs(p.0 - prev.0) >= 0.001 || abs(p.1 - prev.1) >= 0.001 { kept.append(p) }
            }
            for i in 1..<max(1, kept.count) { out.append((kept[i - 1].0, kept[i - 1].1, kept[i].0, kept[i].1)) }
        }
        return out
    }

    // MARK: 海面（ocean-coast createFmsCoastDistance、original-style originalSeaSrgb）

    final class CoastDistance {
        struct Node { var minX = Double.infinity, minY = Double.infinity, maxX = -Double.infinity, maxY = -Double.infinity; let start: Int, end: Int; var left = -1, right = -1 }
        var ordered: [Segment], nodes = [Node]()
        let cap: Double
        init(_ segments: [Segment], cap: Double) {
            ordered = segments; self.cap = cap
            if !ordered.isEmpty { _ = build(0, ordered.count) }
        }
        func build(_ start: Int, _ end: Int) -> Int {
            var node = Node(start: start, end: end)
            for i in start..<end {
                let s = ordered[i]
                node.minX = min(node.minX, s.0, s.2); node.minY = min(node.minY, s.1, s.3); node.maxX = max(node.maxX, s.0, s.2); node.maxY = max(node.maxY, s.1, s.3)
            }
            let id = nodes.count; nodes.append(node)
            if end - start > 8 {
                let axisX = node.maxX - node.minX >= node.maxY - node.minY
                let slice = Array(ordered[start..<end]).enumerated().sorted { a, b in
                    let va = axisX ? a.element.0 + a.element.2 : a.element.1 + a.element.3, vb = axisX ? b.element.0 + b.element.2 : b.element.1 + b.element.3
                    return va != vb ? va - vb < 0 : a.offset < b.offset
                }
                for (i, s) in slice.enumerated() { ordered[start + i] = s.element }
                let middle = (start + end) >> 1
                let l = build(start, middle), r = build(middle, end)
                nodes[id].left = l; nodes[id].right = r
            }
            return id
        }
        func distance(_ x: Double, _ y: Double) -> Double {
            if ordered.isEmpty { return cap }
            var best = cap * cap, stack = [0]
            func lower(_ id: Int) -> Double {
                let n = nodes[id], dx = max(n.minX - x, 0, x - n.maxX), dy = max(n.minY - y, 0, y - n.maxY)
                return dx * dx + dy * dy
            }
            while let id = stack.popLast() {
                if lower(id) >= best { continue }
                let node = nodes[id]
                if node.left != -1 {
                    let left = lower(node.left), right = lower(node.right)
                    if left < right { if right < best { stack.append(node.right) }; if left < best { stack.append(node.left) } }
                    else { if left < best { stack.append(node.left) }; if right < best { stack.append(node.right) } }
                } else {
                    for i in node.start..<node.end {
                        let s = ordered[i], dx = s.2 - s.0, dy = s.3 - s.1, squared = dx * dx + dy * dy
                        let t = squared != 0 ? max(0, min(1, ((x - s.0) * dx + (y - s.1) * dy) / squared)) : 0
                        let ex = x - s.0 - t * dx, ey = y - s.1 - t * dy
                        best = min(best, ex * ex + ey * ey)
                    }
                }
            }
            return best.squareRoot()
        }
    }
    /// 参照纸样式（ORIGINAL_PRESETS[7]，浅海 0x8eafb1、深海 0x527c86）的海面纹理（20K 保持 800×450 逐字节一致，60K/120K 升级 1600×900 高清海面）。
    /// v12.0.0：多核并发分条带计算海岸距离场，与单线程逐字节一致，速度提升 4–5×，根治进入历史剧本前置假死！
    static func sea(_ segments: [Segment], width: Double, height: Double, seaW: Int = 800, seaH: Int = 450) -> [UInt8] {
        let cap = max(width, height) * 0.02, band = Native.fr(1.2) / 2 / (240.0 / 1600)
        let distance = CoastDistance(segments, cap: cap + band)
        func channels(_ c: Int) -> [Double] { [Double(c >> 16 & 255) / 255, Double(c >> 8 & 255) / 255, Double(c & 255) / 255] }
        let s = channels(0x8eafb1).map(srgbToLinear), dd = channels(0x527c86).map(srgbToLinear)
        let s0 = s[0], s1 = s[1], s2 = s[2]
        let d0 = dd[0] - s0, d1 = dd[1] - s1, d2 = dd[2] - s2
        let invW = width / Double(seaW), invH = height / Double(seaH)
        let noSegs = segments.isEmpty
        var out = [UInt8](repeating: 0, count: seaW * seaH * 4)
        let stripe = 16
        let blocks = (seaH + stripe - 1) / stripe
        out.withUnsafeMutableBufferPointer { buf in
            guard let base = buf.baseAddress else { return }
            DispatchQueue.concurrentPerform(iterations: blocks) { b in
                let y0 = b * stripe
                let y1 = min(seaH, y0 + stripe)
                for y in y0..<y1 {
                    let py = (Double(y) + 0.5) * invH
                    var o = y * seaW * 4
                    for x in 0..<seaW {
                        let d = max(0, distance.distance((Double(x) + 0.5) * invW, py) - band)
                        let t = noSegs ? 1 : d / cap
                        let k = min(1, max(0, t))
                        let w = k * k * (3 - 2 * k)
                        base[o]     = UInt8(jsRound(linearToSrgb(s0 + d0 * w) * 255))
                        base[o + 1] = UInt8(jsRound(linearToSrgb(s1 + d1 * w) * 255))
                        base[o + 2] = UInt8(jsRound(linearToSrgb(s2 + d2 * w) * 255))
                        base[o + 3] = 255
                        o += 4
                    }
                }
            }
        }
        return out
    }

    // MARK: 河流（original-rivers）

    static let worldPerMap = 240.0 / 1600
    static func roundHalfEven(_ v: Double) -> Double {
        let floor = v.rounded(.down), diff = v - floor
        if diff > 0.5 { return floor + 1 }; if diff < 0.5 { return floor }
        return floor.truncatingRemainder(dividingBy: 2) == 0 ? floor : floor + 1
    }
    static func riverPoints(_ g: TerrainGraph, _ h: [Int], _ cells: [Int], _ mids: [Int64: (Double, Double)]) -> [(Double, Double)] {
        func border(_ cell: Int) -> (Double, Double) {
            let (x, y) = g.points[cell], m = min(y, g.height - y, x, g.width - x)
            if m == y { return (x, 0) }; if m == g.height - y { return (x, g.height) }; if m == x { return (0, y) }
            return (g.width, y)
        }
        let points = cells.enumerated().map { i, cell -> (Double, Double) in
            if cell == -1 { return border(cells[i - 1]) }
            if h[cell] < 20 && i > 0 { let prev = cells[i - 1]; return mids[Int64(min(cell, prev)) << 32 | Int64(max(cell, prev))] ?? g.points[cell] }
            return g.points[cell]
        }
        var out = [(Double, Double)](), step = h[cells[0]] < 20 ? 1 : 10
        let last = cells.count - 1
        var i = 0
        while i <= last {
            defer { i += 1; step += 1 }
            let (x1, y1) = points[i]
            out.append((x1, y1))
            if i == last { break }
            let (x2, y2) = points[i + 1]
            if cells[i + 1] == -1 { out.append((x2, y2)); break }
            let dist2 = (x2 - x1) * (x2 - x1) + (y2 - y1) * (y2 - y1)
            if dist2 <= 25 && cells.count >= 6 { continue }
            let meander = 0.5 + 1 / Double(step) + max(0.5 - Double(step) / 100, 0), angle = atan2(y2 - y1, x2 - x1)
            let sn = sin(angle) * meander, cs = cos(angle) * meander
            if step < 10 && (dist2 > 64 || (dist2 > 36 && cells.count < 5)) {
                out.append(((x1 * 2 + x2) / 3 - sn, (y1 * 2 + y2) / 3 + cs)); out.append(((x1 + x2 * 2) / 3 + sn / 2, (y1 + y2 * 2) / 3 - cs / 2))
            } else if dist2 > 25 || cells.count < 6 {
                out.append(((x1 + x2) / 2 - sn, (y1 + y2) / 2 + cs))
            }
        }
        return out
    }
    static func riverPath(_ points: [(Double, Double)]) -> [(Double, Double)] {
        if points.count < 2 { return points }
        func distance(_ a: (Double, Double), _ b: (Double, Double)) -> Double { jsHypot(a.0 - b.0, a.1 - b.1) }
        func handle(_ at: Int, _ sign: Double, _ length: Double) -> (Double, Double) {
            let p = points[at]; if at == 0 || at == points.count - 1 { return p }
            let before = points[at - 1], after = points[at + 1], d = distance(before, after)
            return d != 0 ? (p.0 + sign * (after.0 - before.0) / d * length * 0.5, p.1 + sign * (after.1 - before.1) / d * length * 0.5) : p
        }
        var path = [points[0]]
        for i in 0..<(points.count - 1) {
            let a = points[i], b = points[i + 1], length = distance(a, b), c = handle(i, 1, length), d = handle(i + 1, -1, length)
            let count = Int(min(12, max(6, roundHalfEven(jsHypot(b.0 - a.0, b.1 - a.1) * worldPerMap + 6))))
            for k in 1...count {
                let t = Double(k) / Double(count), s = 1 - t
                if k == count { path.append(b); continue }
                func axis(_ av: Double, _ cv: Double, _ dv: Double, _ bv: Double) -> Double { s * s * s * av + 3 * s * s * t * cv + 3 * s * t * t * dv + t * t * t * bv }
                path.append((axis(a.0, c.0, d.0, b.0), axis(a.1, c.1, d.1, b.1)))
            }
        }
        return path
    }
    static func riverRibbon(_ path: [(Double, Double)], _ out: inout [Float]) {
        let n = path.count; if n < 2 { return }
        let baseWidth = Native.fr(0.125) / worldPerMap
        var left = [(Double, Double)](), right = [(Double, Double)]()
        for i in 0..<n {
            let a = path[max(0, i - 1)], b = path[min(n - 1, i + 1)], d = jsHypot(b.0 - a.0, b.1 - a.1)
            let base = f(0.7), thickness = f(f(f(Double(i) * f(base / Double(n))) + base) * 1.5)
            let r = thickness * baseWidth / 2, nx = d != 0 ? -(b.1 - a.1) / d * r : 0, ny = d != 0 ? (b.0 - a.0) / d * r : 0
            left.append((path[i].0 + nx, path[i].1 + ny)); right.append((path[i].0 - nx, path[i].1 - ny))
        }
        for i in 0..<(n - 1) {
            for p in [left[i], right[i], left[i + 1], right[i], right[i + 1], left[i + 1]] { out.append(Float(p.0)); out.append(Float(p.1)) }
        }
    }
    static func rivers(_ x: Inputs, elevations h: [Int], paths: [[Int]]) -> [Float] {
        var mids = [Int64: (Double, Double)]()
        for k in x.edges.a.indices {
            let a = x.edges.a[k], b = x.edges.b[k], s = x.edges.segments[k]
            mids[Int64(min(a, b)) << 32 | Int64(max(a, b))] = ((s.0 + s.2) / 2, (s.1 + s.3) / 2)
        }
        var out = [Float]()
        for cells in paths { riverRibbon(riverPath(riverPoints(x.grid, h, cells, mids)), &out) }
        return out
    }

    // MARK: v17.2.0 真实树状分支河流网格（幂律河宽、切线汇口、坡度曲流、三角洲与内陆湖泊）

    /// 按流域汇水量与坡度生成带主干—支流—溪流分级、入海三角洲和湖泊的真实河流三角网 `[Float]`。
    public static func buildRealisticRivers(_ x: Inputs, elevations h: [Int], hydrology: Climate.Hydrology) -> [Float] {
        let g = x.grid
        var mids = [Int64: (Double, Double)]()
        mids.reserveCapacity(x.edges.a.count)
        for k in x.edges.a.indices {
            let a = x.edges.a[k], b = x.edges.b[k], s = x.edges.segments[k]
            mids[Int64(min(a, b)) << 32 | Int64(max(a, b))] = ((s.0 + s.2) / 2, (s.1 + s.3) / 2)
        }
        let densityScale = max(0.75, Double(h.count) / 20000.0)
        let baseUnit = Native.fr(0.125) / worldPerMap
        var out = [Float]()
        out.reserveCapacity(hydrology.branches.count * 360 + hydrology.lakes.count * 180)

        func edgeMid(_ a: Int, _ b: Int) -> (Double, Double) {
            mids[Int64(min(a, b)) << 32 | Int64(max(a, b))] ?? g.points[b]
        }

        func borderPoint(_ cell: Int) -> (Double, Double) {
            let (px, py) = g.points[cell]
            let m = min(py, g.height - py, px, g.width - px)
            if m == py { return (px, 0) }
            if m == g.height - py { return (px, g.height) }
            if m == px { return (0, py) }
            return (g.width, py)
        }

        /// 将采样点序列与对应汇水量绘制成防扭转斜接河带。
        func emitPowerLawRibbon(_ pts: [(Double, Double)], widths: [Double], into out: inout [Float]) {
            let n = pts.count
            guard n >= 2, widths.count == n else { return }
            var segNormals = [(Double, Double)]()
            segNormals.reserveCapacity(n - 1)
            for i in 0..<(n - 1) {
                let dx = pts[i + 1].0 - pts[i].0
                let dy = pts[i + 1].1 - pts[i].1
                let d = max(1e-6, hypot(dx, dy))
                segNormals.append((-dy / d, dx / d))
            }
            var left = [(Double, Double)]()
            var right = [(Double, Double)]()
            left.reserveCapacity(n)
            right.reserveCapacity(n)
            for i in 0..<n {
                let nPrev = segNormals[max(0, i - 1)]
                let nNext = segNormals[min(n - 2, i)]
                let sx = nPrev.0 + nNext.0, sy = nPrev.1 + nNext.1
                let sLen = hypot(sx, sy)
                let ux: Double, uy: Double, miterMult: Double
                if sLen < 1e-4 {
                    ux = nNext.0; uy = nNext.1; miterMult = 1.0
                } else {
                    ux = sx / sLen; uy = sy / sLen
                    let dot = max(0.52, abs(ux * nNext.0 + uy * nNext.1))
                    miterMult = min(1.38, 1.0 / dot)
                }
                let r = widths[i] * 0.5 * miterMult
                left.append((pts[i].0 + ux * r, pts[i].1 + uy * r))
                right.append((pts[i].0 - ux * r, pts[i].1 - uy * r))
            }
            for i in 0..<(n - 1) {
                for p in [left[i], right[i], left[i + 1], right[i], right[i + 1], left[i + 1]] {
                    out.append(Float(p.0))
                    out.append(Float(p.1))
                }
            }
        }

        for branch in hydrology.branches {
            let cells = branch.cells
            guard cells.count >= 2 else { continue }
            var rawPts = [(Double, Double)]()
            var rawFlux = [Double]()
            var rawElev = [Int]()
            rawPts.reserveCapacity(cells.count)
            rawFlux.reserveCapacity(cells.count)
            rawElev.reserveCapacity(cells.count)

            for (idx, c) in cells.enumerated() {
                let q = idx < branch.fluxes.count ? branch.fluxes[idx] : (branch.fluxes.last ?? 45.0)
                if c == -1 {
                    rawPts.append(borderPoint(cells[max(0, idx - 1)]))
                    rawFlux.append(q)
                    rawElev.append(20)
                } else if c >= 0 && c < h.count {
                    if h[c] < 20 && idx > 0 && cells[idx - 1] >= 0 {
                        // 精确止于海岸中点（不冲入深海、不悬空断头）
                        rawPts.append(edgeMid(cells[idx - 1], c))
                        rawFlux.append(q)
                        rawElev.append(19)
                    } else {
                        rawPts.append(g.points[c])
                        rawFlux.append(q)
                        rawElev.append(h[c])
                    }
                }
            }
            guard rawPts.count >= 2 else { continue }

            // 坡度自适应曲流（平原柔和 S 弯，山地峡谷直切）+ 支流切线顺流汇入干流
            var ctrlPts = [(Double, Double)]()
            var ctrlFlux = [Double]()
            ctrlPts.reserveCapacity(rawPts.count * 2)
            ctrlFlux.reserveCapacity(rawPts.count * 2)
            let lastIdx = rawPts.count - 1
            for i in 0...lastIdx {
                ctrlPts.append(rawPts[i])
                ctrlFlux.append(rawFlux[i])
                if i == lastIdx { break }
                let p1 = rawPts[i], p2 = rawPts[i + 1]
                let q1 = rawFlux[i], q2 = rawFlux[i + 1]
                let dx = p2.0 - p1.0, dy = p2.1 - p1.1
                let dist = hypot(dx, dy)
                guard dist > 2.2 else { continue }
                let slope = abs(rawElev[i] - rawElev[i + 1])

                // 支流末段：按干流下游切向弯曲顺流汇入（30°–55° 锐角交汇）
                if branch.isTributary && i == lastIdx - 1, let cdir = branch.confluenceDir {
                    let guideDist = min(dist * 0.46, 8.0)
                    let gx = p2.0 - cdir.0 * guideDist * 0.65 - (dx / dist) * guideDist * 0.35
                    let gy = p2.1 - cdir.1 * guideDist * 0.65 - (dy / dist) * guideDist * 0.35
                    ctrlPts.append((gx, gy))
                    ctrlFlux.append((q1 + q2) * 0.5)
                    continue
                }

                // 依据地形坡度计算曲流振幅：平原（slope <= 2 && elev < 42）蜿蜒优雅；高山峡谷（slope >= 5）平直切谷
                let flatness = slope <= 1 ? 1.0 : (slope <= 3 ? 0.65 : (slope <= 5 ? 0.28 : 0.08))
                let plainBonus = rawElev[i] < 40 ? 1.25 : 0.72
                let sign: Double = ((branch.id + i) % 2 == 0) ? 1.0 : -1.0
                let meander = min(dist * 0.24, (0.95 + Double(branch.strahlerOrder) * 0.42) * flatness * plainBonus)
                let nx = -dy / dist, ny = dx / dist
                if dist > 8.5 && flatness > 0.5 {
                    // 长平原河段插入双侧 S 弯控制点
                    ctrlPts.append(((p1.0 * 2 + p2.0) / 3 + nx * meander * sign, (p1.1 * 2 + p2.1) / 3 + ny * meander * sign))
                    ctrlFlux.append((q1 * 2 + q2) / 3)
                    ctrlPts.append(((p1.0 + p2.0 * 2) / 3 - nx * meander * 0.62 * sign, (p1.1 + p2.1 * 2) / 3 - ny * meander * 0.62 * sign))
                    ctrlFlux.append((q1 + q2 * 2) / 3)
                } else if meander > 0.35 {
                    ctrlPts.append(((p1.0 + p2.0) * 0.5 + nx * meander * sign, (p1.1 + p2.1) * 0.5 + ny * meander * sign))
                    ctrlFlux.append((q1 + q2) * 0.5)
                }
            }

            // 三次贝塞尔高密插值，并同步插值每点累积汇水量以驱动幂律河宽
            var smoothPts = [ctrlPts[0]]
            var smoothFlux = [ctrlFlux[0]]
            let cn = ctrlPts.count
            func handle(_ at: Int, _ sign: Double, _ segLen: Double) -> (Double, Double) {
                let p = ctrlPts[at]
                if at == 0 || at == cn - 1 { return p }
                let before = ctrlPts[at - 1], after = ctrlPts[at + 1]
                let d = hypot(after.0 - before.0, after.1 - before.1)
                guard d > 1e-5 else { return p }
                let k = min(segLen * 0.38, d * 0.25)
                return (p.0 + sign * (after.0 - before.0) / d * k, p.1 + sign * (after.1 - before.1) / d * k)
            }
            for i in 0..<(cn - 1) {
                let a = ctrlPts[i], b = ctrlPts[i + 1]
                let qa = ctrlFlux[i], qb = ctrlFlux[i + 1]
                let segLen = hypot(b.0 - a.0, b.1 - a.1)
                let c = handle(i, 1, segLen), d = handle(i + 1, -1, segLen)
                let steps = max(4, min(10, Int((segLen * worldPerMap * 1.1 + 4.0).rounded())))
                for s in 1...steps {
                    let t = Double(s) / Double(steps)
                    if s == steps {
                        smoothPts.append(b)
                        smoothFlux.append(qb)
                    } else {
                        let u = 1.0 - t
                        let u2 = u * u, u3 = u2 * u, t2 = t * t, t3 = t2 * t
                        let px = u3 * a.0 + 3 * u2 * t * c.0 + 3 * u * t2 * d.0 + t3 * b.0
                        let py = u3 * a.1 + 3 * u2 * t * c.1 + 3 * u * t2 * d.1 + t3 * b.1
                        smoothPts.append((px, py))
                        smoothFlux.append(qa + (qb - qa) * t)
                    }
                }
            }

            // 流域面积幂律河宽：w ∝ (Q / densityScale)^0.45，源头纤细、每汇支流真实阶梯增宽、入海口微喇叭展开
            let totalPts = smoothPts.count
            let orderBoost = branch.strahlerOrder >= 3 ? 1.15 : (branch.strahlerOrder == 2 ? 0.94 : 0.72)
            var widths = [Double]()
            widths.reserveCapacity(totalPts)
            for i in 0..<totalPts {
                let normQ = max(12.0, smoothFlux[i] / densityScale)
                let prog = Double(i) / Double(max(1, totalPts - 1))
                // 源头前 15% 优雅收尖
                let headTaper = prog < 0.15 ? (0.32 + 0.68 * (prog / 0.15)) : 1.0
                // 干流入海口喇叭张开；支流末段平滑收束融入干流
                let mouthFactor: Double
                if branch.mouthIsOcean && prog > 0.85 {
                    mouthFactor = 1.0 + pow((prog - 0.85) / 0.15, 1.5) * 0.42
                } else if branch.isTributary && prog > 0.90 {
                    mouthFactor = 0.88
                } else {
                    mouthFactor = 1.0
                }
                let rawW = (0.28 + pow(normQ / 46.0, 0.45) * 0.78) * orderBoost * headTaper * mouthFactor * baseUnit
                widths.append(min(baseUnit * 3.8, max(baseUnit * 0.24, rawW)))
            }
            emitPowerLawRibbon(smoothPts, widths: widths, into: &out)

            // 大河入海口冲积三角洲分汊（Strahler >= 3 且沿海平坦）
            if branch.mouthIsOcean && !branch.isTributary && branch.strahlerOrder >= 3 && rawPts.count >= 4 {
                let preElev = rawElev[max(0, rawElev.count - 2)]
                if preElev < 38 {
                    let splitIdx = max(0, smoothPts.count - 10)
                    let mouthPt = smoothPts[smoothPts.count - 1]
                    let splitPt = smoothPts[splitIdx]
                    let dx = mouthPt.0 - splitPt.0, dy = mouthPt.1 - splitPt.1
                    let dLen = hypot(dx, dy)
                    if dLen > 3.0 {
                        let nx = -dy / dLen, ny = dx / dLen
                        let spread = min(9.5, max(3.6, dLen * 0.42))
                        let wBase = (widths.last ?? baseUnit) * 0.56
                        for side in [-1.0, 1.0] {
                            let midPt = ((splitPt.0 + mouthPt.0) * 0.5 + nx * spread * 0.65 * side,
                                         (splitPt.1 + mouthPt.1) * 0.5 + ny * spread * 0.65 * side)
                            let tipPt = (mouthPt.0 + nx * spread * side - dx / dLen * 0.4,
                                         mouthPt.1 + ny * spread * side - dy / dLen * 0.4)
                            let arm = riverPath([splitPt, midPt, tipPt])
                            let armW = arm.indices.map { k in
                                let t = Double(k) / Double(max(1, arm.count - 1))
                                return wBase * (0.72 + 0.35 * t)
                            }
                            emitPowerLawRibbon(arm, widths: armW, into: &out)
                        }
                    }
                }
            }
        }

        // v39.0.1 有机真实内陆湖岸线引擎（彻底废除 16 扇区极坐标圆饼包络！）：
        // 1) 单遍线性扫描共享 Voronoi 边，对每个湖泊格子发出精确凸多边形内三角网（[A,B,C, A,B,C] 湖心无缝哨兵），
        //    原生支持狭长裂谷湖、分叉峡湾湖、月牙湖与湖心岛屿镂空，零自交零发圆；
        // 2) 收集全部「湖-陆 / 湖-岛」外/内边界段，经 `chains()` 追踪闭合岸线环 + 1 轮 Chaikin 柔化，输出水墨羽化湖岸带。
        var lakeOfCell = [Int: Int]()
        for (li, lake) in hydrology.lakes.enumerated() where lake.cells.count >= 4 {
            for c in lake.cells where c >= 0 && c < g.points.count {
                lakeOfCell[c] = li
            }
        }
        if !lakeOfCell.isEmpty {
            var boundarySegs = [[Segment]](repeating: [], count: hydrology.lakes.count)
            for k in x.edges.a.indices {
                let a = x.edges.a[k], b = x.edges.b[k]
                let la = lakeOfCell[a]
                let lb = lakeOfCell[b]
                if la == nil && lb == nil { continue }
                let s = x.edges.segments[k]
                let p0 = (s.0, s.1), p1 = (s.2, s.3)
                if let la {
                    let ca = g.points[a]
                    let cross = (p0.0 - ca.0) * (p1.1 - ca.1) - (p0.1 - ca.1) * (p1.0 - ca.0)
                    let q0 = cross >= 0 ? p0 : p1
                    let q1 = cross >= 0 ? p1 : p0
                    for p in [ca, q0, q1, ca, q0, q1] {
                        out.append(Float(p.0)); out.append(Float(p.1))
                    }
                    if lb != la { boundarySegs[la].append(s) }
                }
                if let lb {
                    let cb = g.points[b]
                    let cross = (p0.0 - cb.0) * (p1.1 - cb.1) - (p0.1 - cb.1) * (p1.0 - cb.0)
                    let q0 = cross >= 0 ? p0 : p1
                    let q1 = cross >= 0 ? p1 : p0
                    for p in [cb, q0, q1, cb, q0, q1] {
                        out.append(Float(p.0)); out.append(Float(p.1))
                    }
                    if la != lb { boundarySegs[lb].append(s) }
                }
            }
            let sentinel: Float = -99_999.0
            for (li, segs) in boundarySegs.enumerated() where segs.count >= 3 {
                let lake = hydrology.lakes[li]
                let shoreHalfW = max(0.38, min(1.18, sqrt(max(4.0, Double(lake.cells.count))) * 0.16))
                let rawRings = Self.chains(segs)
                for raw in rawRings where raw.count >= 3 {
                    // 去掉闭合首尾重复点
                    var base = raw
                    if base.count > 3, let f = base.first, let l = base.last, hypot(f.0 - l.0, f.1 - l.1) < 1e-4 {
                        base.removeLast()
                    }
                    let m = base.count
                    guard m >= 3 else { continue }
                    // 1 轮 Chaikin 闭合柔化（保留真实湾岬与半岛折角，同时消除刚硬六边形棱角）
                    var ring = [(Double, Double)]()
                    ring.reserveCapacity(m * 2)
                    for i in 0..<m {
                        let a = base[i], b = base[(i + 1) % m]
                        ring.append((a.0 * 0.75 + b.0 * 0.25, a.1 * 0.75 + b.1 * 0.25))
                        ring.append((a.0 * 0.25 + b.0 * 0.75, a.1 * 0.25 + b.1 * 0.75))
                    }
                    let rn = ring.count
                    for _ in 0..<12 { out.append(sentinel) }
                    var left = [(Double, Double)](), right = [(Double, Double)]()
                    left.reserveCapacity(rn); right.reserveCapacity(rn)
                    for s in 0..<rn {
                        let prev = ring[(s + rn - 1) % rn]
                        let next = ring[(s + 1) % rn]
                        let dx = next.0 - prev.0, dy = next.1 - prev.1
                        let d = max(1e-5, hypot(dx, dy))
                        let nx = -dy / d * shoreHalfW, ny = dx / d * shoreHalfW
                        left.append((ring[s].0 + nx, ring[s].1 + ny))
                        right.append((ring[s].0 - nx, ring[s].1 - ny))
                    }
                    for s in 0..<rn {
                        let nxt = (s + 1) % rn
                        for p in [left[s], right[s], left[nxt], right[s], right[nxt], left[nxt]] {
                            out.append(Float(p.0)); out.append(Float(p.1))
                        }
                    }
                }
            }
        }
        return out
    }

    /// v17.2.0 文化绑定江河命名：依干流流经主要文化圈确定性生成古雅江河名（供地图注记与州郡渡河防御使用）。
    public static func nameRealisticRivers(
        hydrology: Climate.Hydrology,
        graph: TerrainGraph,
        provinces: [JS],
        cultureOfProvince: (String) -> String,
        scale: Double,
        seed: String
    ) -> [Int: String] {
        let eastPrefixes = ["青", "苍", "白", "碧", "澄", "岷", "洛", "淇", "潇", "湘", "沅", "泾", "渭", "淮", "汾", "辽", "澜", "沧", "玉", "金", "龙", "云", "凤", "赤", "玄", "灵"]
        let eastSuffixes = ["江", "河", "水", "溪", "川"]
        let euroRoots = ["莱茵", "多瑙", "易北", "塞纳", "卢瓦", "罗纳", "第聂", "奥得", "维斯", "阿诺", "泰伯", "伊萨", "莫泽", "美因", "萨瓦", "德拉", "奥卡", "卡马", "涅瓦", "艾冯"]
        let jpRoots = ["信浓", "利根", "木曾", "淀", "北上", "筑后", "石狩", "富士", "最上", "阿武", "天龙", "吉野"]
        let aridRoots = ["底格", "幼发", "尼罗", "阿姆", "锡尔", "约旦", "奥伦", "塔里", "赫尔", "印度"]

        var usedNames = Set<String>()
        var result = [Int: String]()
        let safeScale = max(1e-6, scale)

        for br in hydrology.branches where !br.isTributary || br.strahlerOrder >= 2 {
            let midCell = br.cells[br.cells.count / 2]
            guard midCell >= 0 && midCell < graph.points.count else { continue }
            let mx = graph.points[midCell].0 * safeScale
            let my = graph.points[midCell].1 * safeScale
            var bestProvId = ""
            var bestD2 = Double.infinity
            for p in provinces {
                let dx = p.center.x.asNumber - mx, dy = p.center.y.asNumber - my
                let d2 = dx * dx + dy * dy
                if d2 < bestD2 { bestD2 = d2; bestProvId = p.id.asString }
            }
            let culture = bestProvId.isEmpty ? "chinese" : cultureOfProvince(bestProvId)
            let h = Opening.hash("\(seed)/river/\(br.id)")
            var candidate = ""
            for tries in 0..<8 {
                let idx = Int((h &+ UInt32(tries) &* 37) % 997)
                switch culture {
                case "chinese", "korean", "vietnamese":
                    let p1 = eastPrefixes[idx % eastPrefixes.count]
                    let p2 = br.strahlerOrder >= 3 ? "" : eastPrefixes[(idx / 7 + 3) % eastPrefixes.count]
                    let suf = br.strahlerOrder >= 3 ? (idx % 2 == 0 ? "江" : "河") : eastSuffixes[idx % eastSuffixes.count]
                    candidate = (p2 == p1 ? p1 : (p1 + p2)) + suf
                case "japanese":
                    candidate = jpRoots[idx % jpRoots.count] + (br.strahlerOrder >= 2 ? "川" : "溪")
                case "arab", "persian", "turkic", "egyptian", "indian", "tibetan":
                    candidate = aridRoots[idx % aridRoots.count] + (br.strahlerOrder >= 3 ? "大河" : "河")
                default:
                    candidate = euroRoots[idx % euroRoots.count] + (br.strahlerOrder >= 3 ? "大河" : "河")
                }
                if usedNames.insert(candidate).inserted { break }
            }
            if !candidate.isEmpty { result[br.id] = candidate }
        }
        return result
    }

    // MARK: 国名框（original-labels47 stateLabelBoxes47）

    static func labelBoxes(_ g: TerrainGraph, _ groupOf: (Int) -> String?, hidden: (String, Int) -> Bool) -> [(key: String, x: Double, y: Double, width: Double, height: Double, fontMax: Double, fontMin: Double)] {
        var order = [String](), groups = [String: [Int]]()
        for i in g.points.indices { guard let k = groupOf(i) else { continue }; if groups[k] == nil { order.append(k) }; groups[k, default: []].append(i) }
        let unit = 1600.0 / 240
        var out = [(key: String, x: Double, y: Double, width: Double, height: Double, fontMax: Double, fontMin: Double)]()
        for key in order {
            let cells = groups[key]!
            if hidden(key, cells.count) { continue }
            var cx = 0.0, cy = 0.0; for c in cells { cx += g.points[c].0; cy += g.points[c].1 }; cx /= Double(cells.count); cy /= Double(cells.count)
            var pole = cells[0], best = Double.infinity
            for c in cells { let dx = g.points[c].0 - cx, dy = g.points[c].1 - cy, d = dx * dx + dy * dy; if d < best { best = d; pole = c } }
            var start = pole, end = pole
            while start % g.cellsX > 0 && groupOf(start - 1) == key { start -= 1 }
            while (end + 1) % g.cellsX > 0 && end + 1 < g.points.count && groupOf(end + 1) == key { end += 1 }
            let length = abs(g.points[end].0 - g.points[start].0) / unit, width = length * 0.6, height = max(width / 3, 1.5)
            let scale = (min(2400, max(500, Double(cells.count))) - 500) / 1900
            out.append((key, (g.points[start].0 + g.points[end].0) / 2, (g.points[start].1 + g.points[end].1) / 2, width, height, 25 + 15 * min(1, max(0, scale)), 15))
        }
        return out
    }

    // MARK: 整张地图

    static let oldPalette = ["#537f95", "#b86155", "#659274", "#8a7f9d", "#b3984f", "#7f9451", "#8b9aab", "#ac7294"]
    static let statePalette = ["#80b1d3", "#fb8072", "#b3de69", "#bc80bd", "#ffed6f", "#8dd3c7", "#fdb462", "#eb8de7"]
    /// politics nationColor：只把旧版生成色换成新色，自定义色保留。
    static func nationColor(_ n: JS) -> String {
        let id = n.id.asString, color = n.color.asString
        if id.count == 3, id.hasPrefix("n-"), let i = Int(id.dropFirst(2)), (0...7).contains(i), color == oldPalette[i] { return statePalette[i] }
        return color
    }

    /// buildWorldMap：`{bin, meta}`（bin 为 base64）与格子所属辖区（labelGrid 用）。
    public static func build(_ x: Inputs, run r: JS, elevations h: [Int], seed: String, template: String, historicalRegion: HistoricalRegion? = nil, wastelandCells: [Bool]? = nil, realisticHydrology: Climate.Hydrology? = nil) -> (map: JS, cells: [Int]) {
        let res = buildWithDirect(x, run: r, elevations: h, seed: seed, template: template, historicalRegion: historicalRegion, wastelandCells: wastelandCells, realisticHydrology: realisticHydrology, wantDirectWorldMap: false)
        return (res.map, res.cells)
    }

    /// v38.7.5 / v38.9.2：复用预计算 `cellProvinces` / `gridClimate` 并直接由内存二进制构造 `WorldMap`（直填 `WorldMeta`，零 JSON 往返）；
    /// `deferBase64 == true` 时跳过首帧前的 18–24MB Base64 字符串编码，由 `NativeEngine` 在存盘/重算气候时惰性编码。
    static func buildWithDirect(
        _ x: Inputs,
        run r: JS,
        elevations h: [Int],
        seed: String,
        template: String,
        historicalRegion: HistoricalRegion? = nil,
        wastelandCells: [Bool]? = nil,
        realisticHydrology: Climate.Hydrology? = nil,
        precomputedRivers: [Float]? = nil,
        precomputedCellProvinces: [Int]? = nil,
        precomputedGrid: (temperature: [Int8], precipitation: [UInt8])? = nil,
        climateConfig: CreationClimateConfig? = nil,
        wantDirectWorldMap: Bool = true,
        deferBase64: Bool = false,
        fitLabels: Bool = false
    ) -> (map: JS, cells: [Int], worldMap: WorldMap?, rawBinary: Data?, metaJS: JS) {
        let g = x.grid, w = r.world, sc = r.scale.asNumber
        let province = precomputedCellProvinces ?? CreationStatics.cellProvinces(x.document, elevations: h, provinces: w.provinces.asArray, scale: sc, wastelandCells: wastelandCells)
        let (ids, paths) = biomes(x, elevations: h, historicalRegion: historicalRegion, realisticHydrology: realisticHydrology, precomputedGrid: precomputedGrid, climateConfig: climateConfig)
        let rgb = biomeRGB(g, ids)
        let coastSegments = coast(x, elevations: h)
        let hiRes = h.count > 25_000
        let seaW = hiRes ? 1600 : 800, seaH = hiRes ? 900 : 450
        let seaRGBA = sea(coastSegments, width: g.width, height: g.height, seaW: seaW, seaH: seaH)
        let riverFloats: [Float]
        if let precomputedRivers {
            riverFloats = precomputedRivers
        } else if let reg = historicalRegion, reg != .custom {
            riverFloats = HistoricalGeography.buildRiverMesh(region: reg, elevations: h, graph: g)
        } else if let hydro = realisticHydrology {
            riverFloats = buildRealisticRivers(x, elevations: h, hydrology: hydro)
        } else {
            riverFloats = rivers(x, elevations: h, paths: paths)
        }
        // world.bin 版本 2（v39.1.4 预计算总字节直写缓冲，将 420 万次单字节 Data.append 收敛为批量内存拷贝）。
        let base = x.base, cells = h.count
        let edgeCount = x.edges.a.count
        let padIds = (4 - ((cells * 2 + ids.count) & 3)) & 3
        let padRgb = (4 - (rgb.count & 3)) & 3
        let totalBinBytes = 28
            + base.offsets.count * 4
            + base.vertices.count * 4
            + cells * 2
            + ids.count + padIds
            + cells * 4
            + rgb.count + padRgb
            + edgeCount * 24
            + g.points.count * 8
            + 8 + seaRGBA.count
            + 4 + coastSegments.count * 16
            + 4 + riverFloats.count * 4
        var out = Data(count: totalBinBytes)
        out.withUnsafeMutableBytes { rawBuf in
            guard let ptr = rawBuf.baseAddress else { return }
            var off = 0
            @inline(__always) func putU32(_ v: UInt32) {
                ptr.storeBytes(of: v.littleEndian, toByteOffset: off, as: UInt32.self); off &+= 4
            }
            @inline(__always) func putI32(_ v: Int) {
                putU32(UInt32(bitPattern: Int32(v)))
            }
            @inline(__always) func putF32(_ v: Float) {
                putU32(v.bitPattern)
            }
            @inline(__always) func copyRaw(_ src: UnsafeRawBufferPointer) {
                if let sBase = src.baseAddress, src.count > 0 {
                    ptr.advanced(by: off).copyMemory(from: sBase, byteCount: src.count)
                    off &+= src.count
                }
            }
            putU32(0x574a474c); putU32(2); putF32(Float(g.width)); putF32(Float(g.height))
            putU32(UInt32(cells)); putU32(UInt32(base.vertices.count / 2)); putU32(UInt32(edgeCount))
            base.offsets.withUnsafeBytes { copyRaw($0) }
            base.vertices.withUnsafeBytes { copyRaw($0) }
            for c in 0..<cells {
                ptr.storeBytes(of: Int16(truncatingIfNeeded: h[c]).littleEndian, toByteOffset: off, as: Int16.self)
                off &+= 2
            }
            ids.withUnsafeBytes { copyRaw($0) }
            off &+= padIds
            for c in 0..<cells {
                putI32(h[c] >= 20 ? province[c] : -1)
            }
            rgb.withUnsafeBytes { copyRaw($0) }
            off &+= padRgb
            let ea = x.edges.a, eb = x.edges.b, es = x.edges.segments
            for k in 0..<edgeCount {
                let s = es[k]
                putI32(ea[k]); putI32(eb[k])
                putF32(Float(s.0)); putF32(Float(s.1)); putF32(Float(s.2)); putF32(Float(s.3))
            }
            for p in g.points { putF32(Float(p.0)); putF32(Float(p.1)) }
            putU32(UInt32(seaW)); putU32(UInt32(seaH))
            seaRGBA.withUnsafeBytes { copyRaw($0) }
            putU32(UInt32(coastSegments.count))
            for s in coastSegments { putF32(Float(s.0)); putF32(Float(s.1)); putF32(Float(s.2)); putF32(Float(s.3)) }
            putU32(UInt32(riverFloats.count / 2))
            riverFloats.withUnsafeBytes { copyRaw($0) }
        }

        // 元数据。
        let provinces = w.provinces.asArray, nations = w.nations.asArray, cities = w.cities.asArray
        var nationIndex = [String: Int](); for (i, n) in nations.enumerated() { nationIndex[n.id.asString] = i }
        var provinceIndex = [String: Int](); for (i, p) in provinces.enumerated() { provinceIndex[p.id.asString] = i }
        let owners = provinces.map(\.controller.asString)
        let ownerIndices = owners.map { nationIndex[$0] ?? -1 }
        let useFitLabels = fitLabels || historicalRegion != nil || r.regimes.enabled.isTruthy
        let labelsJS: JS
        if useFitLabels {
            // v10.1.0 建世第 0 帧即采用连通域 + 8 邻域不可达极点 + 15 点境内框解算器，彻底根除开局国名落海、漂移邻国与小国丢失！
            var flatPoints = [Double]()
            flatPoints.reserveCapacity(g.points.count * 2)
            for p in g.points { flatPoints.append(p.0); flatPoints.append(p.1) }
            let landCells = province.indices.map { h[$0] >= 20 && province[$0] >= 0 ? province[$0] : -1 }
            let safeScale = sc.isFinite && sc > 1e-6 ? sc : 1.0
            var cityPosById = [String: (Double, Double)]()
            for c in cities {
                if let cid = c.id.optionalString, !c.position.isNull {
                    cityPosById[cid] = (c.position.x.asNumber / safeScale, c.position.y.asNumber / safeScale)
                }
            }
            var capPos = [Int: (Double, Double)]()
            for (i, n) in nations.enumerated() {
                if let cid = n.capitalId.optionalString, let pos = cityPosById[cid] { capPos[i] = pos }
            }
            labelsJS = NativeEngine.computeStateLabelBoxes(
                cellsX: g.cellsX,
                points: flatPoints,
                cells: landCells,
                owners: ownerIndices,
                fit: true,
                nameOf: { k in k >= 0 && k < nations.count ? nations[k].name.asString : "" },
                capitalPos: capPos
            )
        } else {
            var singles = [String: Int](); for o in owners { singles[o, default: 0] += 1 }
            let boxes = labelBoxes(g, { c in h[c] >= 20 && province[c] >= 0 ? owners[province[c]] : nil }, hidden: { key, count in singles[key] == 1 && count < 30 })
            labelsJS = .array(boxes.map { b in CreationForces.object([("nation", JS(nationIndex[b.key] ?? -1)), ("x", JS(b.x)), ("y", JS(b.y)), ("width", JS(b.width)), ("height", JS(b.height)),
                                                                      ("fontMax", JS(b.fontMax)), ("fontMin", JS(b.fontMin))]) })
        }
        func object(_ pairs: [(String, JS)]) -> JS { CreationForces.object(pairs) }
        var cityIndexById = [String: Int]()
        for (idx, c) in cities.enumerated() {
            let cid = c.id.asString
            if cityIndexById[cid] == nil { cityIndexById[cid] = idx }
        }
        let gridLabel = cells > 80_000 ? "120k" : (cells > 25_000 ? "60k" : "20k")
        let pw = 249.3 / worldPerMap, ph = 137.2 / worldPerMap
        let parchX = g.width / 2 - pw / 2, parchY = g.height / 2 - ph / 2
        let eventSlice = Array(r.chronicle.entries.asArray.prefix(12))
        let frameSource = RegionalPlayfield.current.map {
            ["regionalMapV1": $0.projection.region.rawValue, "openingScenarioV1": $0.scenarioID]
        } ?? [:]
        let meta = object([
            ("format", JS("lieguoji-native-world")), ("version", JS(1)), ("seed", JS(seed)), ("template", JS(template)), ("grid", JS(gridLabel)),
            ("provinces", .array(provinces.map { p in object([("id", p.id.clone()), ("name", p.name.clone()), ("x", JS(p.center.x.asNumber / sc)), ("y", JS(p.center.y.asNumber / sc)),
                                                               ("nation", JS(nationIndex[p.controller.asString] ?? -1)), ("terrain", p.terrain.clone())]) })),
            ("nations", .array(nations.map { n in
                let color = nationColor(n), id = n.id.asString, civ = r.civilization.nations[id]
                return object([("id", n.id.clone()), ("name", n.name.clone()), ("color", JS(color)), ("line", JS(NativeEngine.stateLineColor(color))),
                               ("capital", JS(cityIndexById[n.capitalId.asString] ?? -1)), ("culture", civ.cultureId.clone()), ("polity", civ.polity.clone()),
                               ("religion", civ.religionId.clone())]) })),
            ("labels", labelsJS),
            ("parchment", object([("x", JS(parchX)), ("y", JS(parchY)), ("width", JS(pw)), ("height", JS(ph))])),
            ("events", .array(eventSlice.map { e in object([("day", e.day.clone()), ("text", e.text.clone()), ("reason", e.reason.clone())]) })),
            ("cities", .array(cities.map { c in object([("id", c.id.clone()), ("name", c.name.clone()), ("x", JS(c.position.x.asNumber / sc)), ("y", JS(c.position.y.asNumber / sc)),
                                                        ("province", JS(provinceIndex[c.provinceId.asString] ?? -1))]) })),
            ("source", object(frameSource.keys.sorted().map { ($0, JS(frameSource[$0] ?? "")) })),
        ])
        let directWorld: WorldMap?
        if wantDirectWorldMap {
            let directProvinces = provinces.map { p in
                WorldMeta.Province(
                    id: p.id.asString,
                    name: p.name.asString,
                    x: Float(p.center.x.asNumber / sc),
                    y: Float(p.center.y.asNumber / sc),
                    nation: nationIndex[p.controller.asString] ?? -1,
                    terrain: p.terrain.asString
                )
            }
            let directNations = nations.map { n in
                let color = nationColor(n), id = n.id.asString, civ = r.civilization.nations[id]
                return WorldMeta.Nation(
                    id: id,
                    name: n.name.asString,
                    color: color,
                    line: NativeEngine.stateLineColor(color),
                    capital: cityIndexById[n.capitalId.asString] ?? -1,
                    culture: civ.cultureId.asString,
                    polity: civ.polity.asString,
                    religion: civ.religionId.asString
                )
            }
            let directCities = cities.map { c in
                WorldMeta.City(
                    id: c.id.asString,
                    name: c.name.asString,
                    x: Float(c.position.x.asNumber / sc),
                    y: Float(c.position.y.asNumber / sc),
                    province: provinceIndex[c.provinceId.asString] ?? -1
                )
            }
            let directLabels = labelsJS.asArray.map { b in
                WorldMeta.LabelBox(
                    nation: b.nation.asInt,
                    x: Float(b.x.asNumber),
                    y: Float(b.y.asNumber),
                    width: Float(b.width.asNumber),
                    height: Float(b.height.asNumber),
                    fontMax: Float(b.fontMax.asNumber),
                    fontMin: Float(b.fontMin.asNumber),
                    angle: b.angle.optionalNumber.map(Float.init),
                    sx0: b.sx0.optionalNumber.map(Float.init),
                    sy0: b.sy0.optionalNumber.map(Float.init),
                    sx1: b.sx1.optionalNumber.map(Float.init),
                    sy1: b.sy1.optionalNumber.map(Float.init),
                    sx2: b.sx2.optionalNumber.map(Float.init),
                    sy2: b.sy2.optionalNumber.map(Float.init)
                )
            }
            let directEvents = eventSlice.map { e in
                WorldMeta.Event(day: e.day.asInt, text: e.text.asString, reason: e.reason.asString)
            }
            let directMeta = WorldMeta(
                format: "lieguoji-native-world",
                version: 1,
                seed: seed,
                template: template,
                grid: gridLabel,
                provinces: directProvinces,
                nations: directNations,
                cities: directCities,
                labels: directLabels,
                events: directEvents,
                parchment: WorldMeta.Rect(x: Float(parchX), y: Float(parchY), width: Float(pw), height: Float(ph)),
                source: frameSource
            )
            directWorld = try? WorldMap(binary: out, meta: directMeta)
        } else {
            directWorld = nil
        }
        if deferBase64 && directWorld != nil {
            return (.null, province, directWorld, out, meta)
        }
        return (object([("bin", JS(out.base64EncodedString())), ("meta", meta)]), province, directWorld, nil, meta)
    }

    /// 紧凑原生 labelGrid 元组（零 JS 盒装，直接灌入 `NativeEngine.labelGridCache`）。
    public static func compactLabelGrid(_ g: TerrainGraph, elevations h: [Int], cells: [Int]) -> (cellsX: Int, points: [Double], cells: [Int]) {
        var pts = [Double]()
        pts.reserveCapacity(g.points.count * 2)
        for p in g.points { pts.append(p.0); pts.append(p.1) }
        var land = [Int]()
        land.reserveCapacity(cells.count)
        for i in cells.indices { land.append(h[i] >= 20 && cells[i] >= 0 ? cells[i] : -1) }
        return (g.cellsX, pts, land)
    }

    static func labelGridJS(from compact: (cellsX: Int, points: [Double], cells: [Int])) -> JS {
        let o = JS.object()
        o.cellsX = JS(compact.cellsX)
        o.points = .array(compact.points.map(JS.init))
        o.cells = .array(compact.cells.map(JS.init))
        return o
    }

    /// nativeWorld 的 labelGrid：格网列数、站点坐标与每格陆地辖区（海为 −1）。
    public static func labelGrid(_ g: TerrainGraph, elevations h: [Int], cells: [Int]) -> JS {
        let o = JS.object()
        o.cellsX = JS(g.cellsX)
        var pts = [JS](); pts.reserveCapacity(g.points.count * 2); for p in g.points { pts.append(JS(p.0)); pts.append(JS(p.1)) }
        o.points = .array(pts)
        o.cells = .array(cells.indices.map { JS(h[$0] >= 20 && cells[$0] >= 0 ? cells[$0] : -1) })
        return o
    }
}
