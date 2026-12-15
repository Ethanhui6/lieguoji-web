import Foundation
#if canImport(Glibc)
import Glibc
#elseif canImport(Darwin)
import Darwin
#endif

/// v8.0.0 真实地理水系与山川地形引擎（零随机假河）：
/// - 内置中国/华夏、日本列岛、欧洲、东亚/东南亚、地中海/中东及全球 65+ 条真实 WGS-84 大江大河精确经纬度折线；
/// - 按当前历史剧本底图投影生成平滑渐变河道三角网，真实切入山谷与平原，入海口自然止于真实海岸线；
/// - 自动标识大河沿线州郡（长江、黄河、莱茵河、多瑙河、第聂伯河、维斯瓦河、伏尔加河等），赋予真实渡河防线加成与冲积平原肥力。
public enum HistoricalGeography {
    public struct RiverSpec: Sendable {
        public let name: String
        /// 3 = 特大干流（长江/黄河/伏尔加/多瑙/尼罗/密西西比/亚马孙），2 = 一级干流/战略天堑（莱茵/第聂伯/维斯瓦/珠江/松花江/汉水/淮河等），1 = 重要支流/区域大河
        public let tier: Int
        public let points: [(lon: Double, lat: Double)]

        public init(_ name: String, tier: Int, _ points: [(Double, Double)]) {
            self.name = name
            self.tier = tier
            self.points = points.map { (lon: $0.0, lat: $0.1) }
        }
    }

    // MARK: - v38.8.8 Natural Earth 1:10M 实测水系与湖泊多边形二进制库 (`LGH1`)

    public struct NE10mRiver: Sendable {
        public let scaleRank: UInt8
        public let flags: UInt8 // bit0 = intermittent, bit1 = delta
        public let minLon: Double
        public let maxLon: Double
        public let minLat: Double
        public let maxLat: Double
        public let points: [(lon: Double, lat: Double)]
    }

    public struct NE10mLake: Sendable {
        public let scaleRank: UInt8
        public let flags: UInt8 // bit0 = reservoir
        public let minLon: Double
        public let maxLon: Double
        public let minLat: Double
        public let maxLat: Double
        public let ring: [(lon: Double, lat: Double)]
    }

    private final class HydroPackStore: @unchecked Sendable {
        private let lock = NSLock()
        private var rivers: [NE10mRiver] = []
        private var lakes: [NE10mLake] = []
        func set(rivers: [NE10mRiver], lakes: [NE10mLake]) {
            lock.lock()
            self.rivers = rivers
            self.lakes = lakes
            lock.unlock()
        }
        func snapshot() -> (rivers: [NE10mRiver], lakes: [NE10mLake]) {
            lock.lock()
            let r = rivers, l = lakes
            lock.unlock()
            return (r, l)
        }
    }

    private static let hydroStore = HydroPackStore()
    private static let hydroQuant: Double = 150.0

    @discardableResult
    public static func loadHydroPack(from url: URL) -> Bool {
        guard let data = try? Data(contentsOf: url),
              let parsed = parseHydroPack(data) else { return false }
        hydroStore.set(rivers: parsed.rivers, lakes: parsed.lakes)
        return true
    }

    public static func hydroPackCounts() -> (rivers: Int, lakes: Int) {
        let s = hydroStore.snapshot()
        return (s.rivers.count, s.lakes.count)
    }

    public static func parseHydroPack(_ data: Data) -> (rivers: [NE10mRiver], lakes: [NE10mLake])? {
        guard data.count >= 16 else { return nil }
        return data.withUnsafeBytes { raw -> (rivers: [NE10mRiver], lakes: [NE10mLake])? in
            guard let base = raw.baseAddress else { return nil }
            let m0 = raw[0], m1 = raw[1], m2 = raw[2], m3 = raw[3]
            guard m0 == 0x4C, m1 == 0x47, m2 == 0x48, m3 == 0x31 else { return nil } // "LGH1"
            func u32(_ off: Int) -> UInt32 {
                var v: UInt32 = 0
                memcpy(&v, base.advanced(by: off), 4)
                return UInt32(littleEndian: v)
            }
            func u16(_ off: Int) -> UInt16 {
                var v: UInt16 = 0
                memcpy(&v, base.advanced(by: off), 2)
                return UInt16(littleEndian: v)
            }
            func i16(_ off: Int) -> Int16 {
                var v: Int16 = 0
                memcpy(&v, base.advanced(by: off), 2)
                return Int16(littleEndian: v)
            }
            guard u32(4) == 1 else { return nil }
            let rCount = Int(u32(8))
            let lCount = Int(u32(12))
            guard rCount <= 20_000, lCount <= 20_000 else { return nil }
            var off = 16
            let invQ = 1.0 / hydroQuant

            var rivers = [NE10mRiver]()
            rivers.reserveCapacity(rCount)
            for _ in 0..<rCount {
                guard off + 12 <= data.count else { return nil }
                let sr = raw[off]
                let flags = raw[off + 1]
                let pCnt = Int(u16(off + 2))
                let minLon = Double(i16(off + 4)) * invQ
                let maxLon = Double(i16(off + 6)) * invQ
                let minLat = Double(i16(off + 8)) * invQ
                let maxLat = Double(i16(off + 10)) * invQ
                off += 12
                guard pCnt >= 2, off + pCnt * 4 <= data.count else { return nil }
                var pts = [(lon: Double, lat: Double)]()
                pts.reserveCapacity(pCnt)
                for _ in 0..<pCnt {
                    pts.append((lon: Double(i16(off)) * invQ, lat: Double(i16(off + 2)) * invQ))
                    off += 4
                }
                rivers.append(NE10mRiver(scaleRank: sr, flags: flags, minLon: minLon, maxLon: maxLon, minLat: minLat, maxLat: maxLat, points: pts))
            }

            var lakes = [NE10mLake]()
            lakes.reserveCapacity(lCount)
            for _ in 0..<lCount {
                guard off + 12 <= data.count else { return nil }
                let sr = raw[off]
                let flags = raw[off + 1]
                let pCnt = Int(u16(off + 2))
                let minLon = Double(i16(off + 4)) * invQ
                let maxLon = Double(i16(off + 6)) * invQ
                let minLat = Double(i16(off + 8)) * invQ
                let maxLat = Double(i16(off + 10)) * invQ
                off += 12
                guard pCnt >= 3, off + pCnt * 4 <= data.count else { return nil }
                var ring = [(lon: Double, lat: Double)]()
                ring.reserveCapacity(pCnt)
                for _ in 0..<pCnt {
                    ring.append((lon: Double(i16(off)) * invQ, lat: Double(i16(off + 2)) * invQ))
                    off += 4
                }
                lakes.append(NE10mLake(scaleRank: sr, flags: flags, minLon: minLon, maxLon: maxLon, minLat: minLat, maxLat: maxLat, ring: ring))
            }
            return (rivers, lakes)
        }
    }

    /// 按历史战区比例尺返回 Natural Earth 1:10M 真实河流与湖泊子集（供实时地图与缩略图共享同一数据源）。
    public static func ne10mFeatures(for region: HistoricalRegion, forThumbnail: Bool = false) -> (rivers: [NE10mRiver], lakes: [NE10mLake]) {
        guard region != .custom else { return ([], []) }
        HistoricalBasemaps.ensureAtlasLoaded()
        let snap = hydroStore.snapshot()
        guard !snap.rivers.isEmpty else { return ([], []) }
        let (maxRiverSR, maxLakeSR): (UInt8, UInt8)
        switch region {
        case .japanDetail:
            (maxRiverSR, maxLakeSR) = forThumbnail ? (9, 8) : (10, 9)
        case .huaxia:
            (maxRiverSR, maxLakeSR) = forThumbnail ? (8, 8) : (10, 9)
        case .china, .europe, .mediterranean, .eastAsiaJapan:
            (maxRiverSR, maxLakeSR) = forThumbnail ? (7, 7) : (9, 8)
        case .world:
            (maxRiverSR, maxLakeSR) = forThumbnail ? (5, 4) : (6, 6)
        case .custom:
            return ([], [])
        }
        let padLon = region == .world ? 0.5 : 2.0
        let padLat = region == .world ? 0.5 : 2.0
        let rMinLon = region.playWest - padLon, rMaxLon = region.playEast + padLon
        let rMinLat = region.playSouth - padLat, rMaxLat = region.playNorth + padLat
        let filteredRivers = snap.rivers.filter { r in
            guard r.scaleRank <= maxRiverSR else { return false }
            if (region == .world || forThumbnail) && (r.flags & 1) != 0 { return false }
            return r.maxLon >= rMinLon && r.minLon <= rMaxLon && r.maxLat >= rMinLat && r.minLat <= rMaxLat
        }
        let hasRegionalMap = RegionalPlayfield.projection(for: region) != nil
        let filteredLakes = snap.lakes.filter { l in
            if hasRegionalMap && (l.flags & 1) != 0 { return false }
            guard l.scaleRank <= maxLakeSR else { return false }
            return l.maxLon >= rMinLon && l.minLon <= rMaxLon && l.maxLat >= rMinLat && l.minLat <= rMaxLat
        }
        return (filteredRivers, filteredLakes)
    }

    /// 确定性凹多边形耳切三角化（用于 Natural Earth 1:10M 真实湖泊卫星岸线填充）。
    private static func earClipPolygon(_ inputRing: [(Double, Double)]) -> [(Int, Int, Int)] {
        let m = inputRing.count
        guard m >= 3 else { return [] }
        if m == 3 { return [(0, 1, 2)] }
        var area2 = 0.0
        for i in 0..<m {
            let a = inputRing[i], b = inputRing[(i + 1) % m]
            area2 += a.0 * b.1 - b.0 * a.1
        }
        guard abs(area2) > 1e-4 else { return [] }
        let ccw = area2 > 0
        var idxs = ccw ? Array(0..<m) : Array((0..<m).reversed())

        @inline(__always)
        func cross(_ a: (Double, Double), _ b: (Double, Double), _ c: (Double, Double)) -> Double {
            (b.0 - a.0) * (c.1 - a.1) - (b.1 - a.1) * (c.0 - a.0)
        }
        @inline(__always)
        func pointInTri(_ p: (Double, Double), _ a: (Double, Double), _ b: (Double, Double), _ c: (Double, Double)) -> Bool {
            let c1 = cross(a, b, p), c2 = cross(b, c, p), c3 = cross(c, a, p)
            return c1 >= -1e-6 && c2 >= -1e-6 && c3 >= -1e-6
        }

        var tris = [(Int, Int, Int)]()
        tris.reserveCapacity(m - 2)
        var guardBudget = m * m
        var i = 0
        while idxs.count > 3 && guardBudget > 0 {
            guardBudget -= 1
            let cnt = idxs.count
            let prev = idxs[(i + cnt - 1) % cnt]
            let cur = idxs[i % cnt]
            let next = idxs[(i + 1) % cnt]
            let pa = inputRing[prev], pb = inputRing[cur], pc = inputRing[next]
            if cross(pa, pb, pc) > 1e-6 {
                var containsOther = false
                for j in 0..<cnt {
                    let v = idxs[j]
                    if v == prev || v == cur || v == next { continue }
                    if pointInTri(inputRing[v], pa, pb, pc) {
                        containsOther = true
                        break
                    }
                }
                if !containsOther {
                    tris.append((prev, cur, next))
                    idxs.remove(at: i % cnt)
                    i = max(0, i - 1)
                    continue
                }
            }
            i = (i + 1) % cnt
        }
        if idxs.count == 3 {
            tris.append((idxs[0], idxs[1], idxs[2]))
        }
        return tris
    }

    private static func appendNE10mHydroMesh(
        region: HistoricalRegion,
        rivers: [NE10mRiver],
        lakes: [NE10mLake],
        elevations h: [Int],
        width w: Double,
        height hh: Double,
        cols: Int,
        rows: Int,
        minX: Double,
        maxX: Double,
        minY: Double,
        maxY: Double,
        regionWidthScale: Double,
        isLandAt: (Double, Double) -> Bool,
        elevAt: (Double, Double) -> Int,
        into out: inout [Float]
    ) {
        // 1. 渲染 Natural Earth 1:10M 真实湖泊卫星多边形（跳过已由海陆网格直接挖成海洋的大海盆）
        let shoreBase = (Native.fr(0.11) / CreationMap.worldPerMap) * regionWidthScale * 0.55
        for lake in lakes {
            var ring = [(Double, Double)]()
            let src = lake.ring
            let strideStep = src.count > 220 ? max(2, src.count / 180) : 1
            ring.reserveCapacity(src.count / strideStep + 1)
            var minLX = Double.infinity, maxLX = -Double.infinity
            var minLY = Double.infinity, maxLY = -Double.infinity
            var landHits = 0
            for idx in stride(from: 0, to: src.count, by: strideStep) {
                let p = HistoricalBasemaps.project(lon: src[idx].lon, lat: src[idx].lat, region: region, width: w, height: hh)
                if let last = ring.last, hypot(p.x - last.0, p.y - last.1) < 0.45 { continue }
                ring.append((p.x, p.y))
                if p.x < minLX { minLX = p.x }; if p.x > maxLX { maxLX = p.x }
                if p.y < minLY { minLY = p.y }; if p.y > maxLY { maxLY = p.y }
                if p.x >= minX && p.x <= maxX && p.y >= minY && p.y <= maxY && isLandAt(p.x, p.y) {
                    landHits += 1
                }
            }
            guard ring.count >= 3 else { continue }
            guard maxLX >= minX && minLX <= maxX && maxLY >= minY && minLY <= maxY else { continue }
            guard (maxLX - minLX) >= 1.4 || (maxLY - minLY) >= 1.4 else { continue }
            // 若该湖中心与绝大多数岸点均在陆地网格之上（未在 basemaps 挖出独立水体），绘制完整无缝湖面 + 柔羽湖岸
            let cx = (minLX + maxLX) * 0.5, cy = (minLY + maxLY) * 0.5
            let landFrac = Double(landHits) / Double(ring.count)
            guard landFrac >= 0.45 || isLandAt(cx, cy) else { continue }
            // v38.9.0：先对未裁剪原始环做凹多边形耳切（彻底杜绝外框 clamp 制造的共线重叠边与自交破洞），
            // 再剔除完全越界三角并温和收束外露顶点至卷轴边栏内。
            let tris = earClipPolygon(ring)
            // The legacy hydro pack stores only the outer ring. Filling it
            // again over a resolved lake drowns real islands (e.g. Onega).
            // Keep the shoreline ribbon and the grid's own inland-water mesh.
            // Lakes smaller than a cell still need their detailed surface.
            let resolved = RegionalPlayfield.projection(for: region) != nil && tris.contains { tri in
                let a = ring[tri.0], b = ring[tri.1], c = ring[tri.2]
                let x = (a.0 + b.0 + c.0) / 3, y = (a.1 + b.1 + c.1) / 3
                return x >= minX && x <= maxX && y >= minY && y <= maxY && elevAt(x, y) == 16
            }
            for (ia, ib, ic) in tris where !resolved {
                let ra = ring[ia], rb = ring[ib], rc = ring[ic]
                let anyIn = (ra.0 >= minX && ra.0 <= maxX && ra.1 >= minY && ra.1 <= maxY)
                    || (rb.0 >= minX && rb.0 <= maxX && rb.1 >= minY && rb.1 <= maxY)
                    || (rc.0 >= minX && rc.0 <= maxX && rc.1 >= minY && rc.1 <= maxY)
                guard anyIn else { continue }
                let a = (max(minX, min(maxX, ra.0)), max(minY, min(maxY, ra.1)))
                let b = (max(minX, min(maxX, rb.0)), max(minY, min(maxY, rb.1)))
                let c = (max(minX, min(maxX, rc.0)), max(minY, min(maxY, rc.1)))
                if abs((b.0 - a.0) * (c.1 - a.1) - (b.1 - a.1) * (c.0 - a.0)) < 1e-4 { continue }
                // 哨兵编码 [A, B, C, A, B, C] → stylizedRiverMesh 识别为无缝湖心深水三角
                out.append(Float(a.0)); out.append(Float(a.1))
                out.append(Float(b.0)); out.append(Float(b.1))
                out.append(Float(c.0)); out.append(Float(c.1))
                out.append(Float(a.0)); out.append(Float(a.1))
                out.append(Float(b.0)); out.append(Float(b.1))
                out.append(Float(c.0)); out.append(Float(c.1))
            }
            // 柔和羽化湖岸细带（先发 noTaper 哨兵避免闭合环前 3 段被河源收尖 pinch 出缺口）
            var shoreClosed = ring.map { (max(minX, min(maxX, $0.0)), max(minY, min(maxY, $0.1))) }
            shoreClosed.append(shoreClosed[0])
            let sentinel: Float = -99_999.0
            for _ in 0..<12 { out.append(sentinel) }
            let shoreW = max(0.32, min(1.35, shoreBase))
            appendUniformRibbon(shoreClosed, halfWidth: shoreW, into: &out)
        }

        // 2. 渲染 Natural Earth 1:10M 真实河流折线（保留每一道真实卫星河曲，零人工正弦假波！）
        for river in rivers {
            let src = river.points
            guard src.count >= 2 else { continue }
            // v38.9.0：首尾各 20% 区间多点采样均值 + 临海检测，避免单格堤岸或出框硬编码导致整条河流倒流
            let span = max(1, src.count / 5)
            func sampleEnd(range: Range<Int>) -> (avg: Double, landCount: Int, touchesSea: Bool) {
                let len = max(1, range.count)
                let step = max(1, len / 4)
                var sum = 0.0, lCnt = 0, sea = false
                var idx = range.lowerBound
                while idx < range.upperBound {
                    let pt = HistoricalBasemaps.project(lon: src[idx].lon, lat: src[idx].lat, region: region, width: w, height: hh)
                    if pt.x >= 0 && pt.x <= w && pt.y >= 0 && pt.y <= hh {
                        let e = elevAt(pt.x, pt.y)
                        if e < 20 { sea = true }
                        else { sum += Double(e); lCnt += 1 }
                    }
                    idx += step
                }
                return (lCnt > 0 ? sum / Double(lCnt) : 0.0, lCnt, sea)
            }
            let headS = sampleEnd(range: 0..<min(src.count, span + 1))
            let tailS = sampleEnd(range: max(0, src.count - span - 1)..<src.count)
            let reverseDir: Bool
            if headS.touchesSea && !tailS.touchesSea {
                reverseDir = true
            } else if tailS.touchesSea && !headS.touchesSea {
                reverseDir = false
            } else if headS.landCount > 0 && tailS.landCount > 0 {
                reverseDir = headS.avg < tailS.avg - 2.5
            } else {
                reverseDir = false
            }
            let count = src.count

            var segments = [[(x: Double, y: Double, t: Double)]]()
            var current = [(x: Double, y: Double, t: Double)]()
            var endedInSea = false
            let minStep = region == .world ? 0.55 : 0.75

            for k in 0..<count {
                let idx = reverseDir ? (count - 1 - k) : k
                let t = Double(k) / Double(max(1, count - 1))
                let xy = HistoricalBasemaps.project(lon: src[idx].lon, lat: src[idx].lat, region: region, width: w, height: hh)
                let inFrame = xy.x >= minX && xy.x <= maxX && xy.y >= minY && xy.y <= maxY
                let strictLand: Bool
                if inFrame {
                    let gx = max(0, min(cols - 1, Int((xy.x / max(1.0, w)) * Double(cols))))
                    let gy = max(0, min(rows - 1, Int((xy.y / max(1.0, hh)) * Double(rows))))
                    let gi = gy * cols + gx
                    strictLand = (gi >= 0 && gi < h.count) ? (h[gi] >= 20) : false
                } else {
                    strictLand = false
                }
                if strictLand {
                    if let prev = current.last {
                        if hypot(xy.x - prev.x, xy.y - prev.y) >= minStep || k == count - 1 {
                            current.append((xy.x, xy.y, t))
                        }
                    } else {
                        current.append((xy.x, xy.y, t))
                    }
                } else {
                    if inFrame && !current.isEmpty {
                        // 自然延伸至海岸线水陆交界处，既不悬空断头也不飘入外海
                        let prev = current[current.count - 1]
                        let ex = prev.x + (xy.x - prev.x) * 0.48
                        let ey = prev.y + (xy.y - prev.y) * 0.48
                        current.append((ex, ey, t))
                        if t > 0.72 { endedInSea = true }
                    }
                    if current.count >= 2 { segments.append(current) }
                    current.removeAll(keepingCapacity: true)
                }
            }
            if current.count >= 2 { segments.append(current) }
            guard !segments.isEmpty else { continue }

            let isIntermittent = (river.flags & 1) != 0
            let sr = Int(river.scaleRank)
            let rankScale: Double
            switch sr {
            case 0...1: rankScale = 1.24
            case 2...3: rankScale = 0.96
            case 4...5: rankScale = 0.74
            case 6...7: rankScale = 0.54
            default:    rankScale = 0.38
            }
            let widthScale = rankScale * regionWidthScale * (isIntermittent ? 0.55 : 1.0)

            for (segIdx, seg) in segments.enumerated() {
                var pts = seg.map { ($0.x, $0.y) }
                // 仅作一次轻微 Chaikin 切角平滑，消除高倍放大下的折线棱角，同时 100% 忠于真实河曲
                if pts.count >= 3 {
                    var smooth = [pts[0]]
                    smooth.reserveCapacity(pts.count * 2)
                    for i in 0..<(pts.count - 1) {
                        let a = pts[i], b = pts[i + 1]
                        if hypot(b.0 - a.0, b.1 - a.1) > 1.8 {
                            smooth.append((a.0 * 0.75 + b.0 * 0.25, a.1 * 0.75 + b.1 * 0.25))
                            smooth.append((a.0 * 0.25 + b.0 * 0.75, a.1 * 0.25 + b.1 * 0.75))
                        } else {
                            smooth.append(b)
                        }
                    }
                    if let last = pts.last, let sLast = smooth.last, hypot(last.0 - sLast.0, last.1 - sLast.1) > 0.2 {
                        smooth.append(last)
                    }
                    pts = smooth
                }
                let tStart = seg.first?.t ?? 0.0
                let tEnd = (endedInSea && segIdx == segments.count - 1) ? max(seg.last?.t ?? 1.0, 0.96) : (seg.last?.t ?? 1.0)
                appendScaledRiverRibbon(pts, tStart: tStart, tEnd: tEnd, widthScale: widthScale, into: &out)
            }
        }
    }

    private static func appendUniformRibbon(_ path: [(Double, Double)], halfWidth r: Double, into out: inout [Float]) {
        let n = path.count
        guard n >= 2 else { return }
        var left = [(Double, Double)](), right = [(Double, Double)]()
        left.reserveCapacity(n); right.reserveCapacity(n)
        let isClosed = n >= 3 && hypot(path[n - 1].0 - path[0].0, path[n - 1].1 - path[0].1) < 1e-3
        for i in 0..<n {
            let a: (Double, Double)
            let b: (Double, Double)
            if isClosed && (i == 0 || i == n - 1) {
                a = path[n - 2]
                b = path[1]
            } else {
                a = path[max(0, i - 1)]
                b = path[min(n - 1, i + 1)]
            }
            let dx = b.0 - a.0, dy = b.1 - a.1
            let d = max(1e-5, hypot(dx, dy))
            let nx = -dy / d * r, ny = dx / d * r
            left.append((path[i].0 + nx, path[i].1 + ny))
            right.append((path[i].0 - nx, path[i].1 - ny))
        }
        for i in 0..<(n - 1) {
            for p in [left[i], right[i], left[i + 1], right[i], right[i + 1], left[i + 1]] {
                out.append(Float(p.0)); out.append(Float(p.1))
            }
        }
    }

    // MARK: - 真实地理大江大河 WGS-84 折线库（68 条）

    public static let realRivers: [RiverSpec] = [
        // ================= 中国 · 华夏 · 东亚 =================
        RiverSpec("长江", tier: 3, [
            (92.0, 33.4), (94.8, 33.1), (97.1, 32.8), (98.9, 30.8), (99.4, 28.4),
            (100.2, 26.8), (101.8, 26.6), (103.5, 27.6), (104.6, 28.8), (106.55, 29.56),
            (108.4, 30.8), (110.2, 31.0), (111.3, 30.7), (112.2, 30.3), (113.1, 29.4),
            (114.3, 30.58), (115.98, 29.72), (117.05, 30.52), (118.4, 31.35), (118.79, 32.06),
            (119.45, 32.22), (120.85, 31.95), (121.65, 31.38)
        ]),
        RiverSpec("黄河", tier: 3, [
            (96.0, 34.8), (99.0, 34.5), (101.8, 34.2), (102.5, 35.8), (103.83, 36.06),
            (105.2, 37.5), (106.3, 38.5), (106.8, 39.8), (107.4, 40.8), (109.8, 40.5),
            (111.2, 40.2), (111.0, 38.5), (110.5, 36.8), (110.25, 34.62), (111.5, 34.82),
            (113.65, 34.92), (115.0, 35.25), (116.2, 36.15), (117.0, 36.78), (118.1, 37.45),
            (119.1, 37.75)
        ]),
        RiverSpec("汉水", tier: 2, [
            (106.2, 33.2), (107.03, 33.07), (109.0, 32.7), (110.8, 32.8),
            (111.7, 32.4), (112.15, 32.04), (112.6, 31.2), (113.5, 30.5), (114.28, 30.56)
        ]),
        RiverSpec("淮河", tier: 2, [
            (113.4, 32.4), (114.6, 32.2), (115.8, 32.4), (116.8, 32.6),
            (117.35, 32.95), (118.4, 33.1), (118.9, 33.3), (119.5, 33.9), (120.2, 34.25)
        ]),
        RiverSpec("渭河", tier: 2, [
            (104.2, 35.1), (105.7, 34.58), (107.15, 34.36), (108.94, 34.38), (110.25, 34.60)
        ]),
        RiverSpec("嘉陵江", tier: 1, [
            (106.0, 33.6), (105.8, 32.4), (106.0, 31.5), (106.1, 30.7), (106.55, 29.56)
        ]),
        RiverSpec("岷江", tier: 1, [
            (103.6, 32.6), (103.6, 31.0), (103.85, 30.1), (103.77, 29.56), (104.6, 28.8)
        ]),
        RiverSpec("湘江", tier: 1, [
            (110.8, 25.4), (111.6, 26.4), (112.6, 26.9), (112.95, 28.23), (113.1, 29.37)
        ]),
        RiverSpec("赣江", tier: 1, [
            (114.9, 25.85), (114.98, 27.11), (115.5, 28.0), (115.86, 28.68), (116.1, 29.65)
        ]),
        RiverSpec("珠江", tier: 2, [
            (104.5, 25.0), (106.6, 24.7), (108.3, 23.8), (109.4, 23.6),
            (110.1, 23.4), (111.28, 23.48), (112.46, 23.05), (113.26, 23.12), (113.65, 22.75)
        ]),
        RiverSpec("京杭大运河", tier: 1, [
            (116.65, 39.9), (117.2, 39.12), (116.35, 37.45), (116.0, 36.45),
            (116.58, 35.42), (117.55, 34.55), (118.3, 33.95), (119.1, 33.55),
            (119.42, 32.39), (119.97, 31.81), (120.62, 31.30), (120.16, 30.28)
        ]),
        RiverSpec("海河", tier: 1, [
            (114.9, 40.4), (116.1, 39.8), (117.2, 39.12), (117.75, 39.0)
        ]),
        RiverSpec("汾河", tier: 1, [
            (112.1, 38.8), (112.55, 37.87), (111.8, 37.0), (111.5, 36.08), (110.6, 35.5)
        ]),
        RiverSpec("钱塘江", tier: 1, [
            (118.4, 29.6), (119.5, 29.5), (120.16, 30.26), (120.8, 30.35)
        ]),
        RiverSpec("闽江", tier: 1, [
            (117.6, 26.8), (118.2, 26.6), (119.3, 26.07), (119.65, 26.1)
        ]),
        RiverSpec("辽河", tier: 2, [
            (119.0, 43.2), (122.2, 43.6), (123.7, 42.9), (123.2, 41.8), (122.2, 40.7)
        ]),
        RiverSpec("松花江", tier: 2, [
            (128.0, 42.1), (126.55, 43.85), (125.0, 45.2), (126.6, 45.78),
            (128.8, 46.0), (130.35, 46.82), (132.5, 47.7)
        ]),
        RiverSpec("嫩江", tier: 1, [
            (124.2, 50.5), (125.2, 49.1), (123.95, 47.35), (124.6, 45.5)
        ]),
        RiverSpec("黑龙江", tier: 3, [
            (117.5, 49.8), (121.4, 53.3), (124.7, 53.1), (126.9, 51.3), (127.5, 50.25),
            (129.8, 49.0), (131.5, 47.8), (133.5, 48.2), (135.08, 48.48), (137.0, 50.5),
            (140.4, 52.8), (141.0, 53.1)
        ]),
        RiverSpec("乌苏里江", tier: 1, [
            (133.6, 45.0), (133.9, 46.5), (134.5, 47.6), (135.05, 48.46)
        ]),
        RiverSpec("鸭绿江", tier: 1, [
            (128.1, 41.8), (126.9, 41.4), (125.5, 40.7), (124.38, 40.0)
        ]),
        RiverSpec("汉江朝鲜", tier: 1, [
            (128.8, 37.3), (127.9, 37.5), (126.98, 37.56), (126.5, 37.75)
        ]),
        RiverSpec("塔里木河", tier: 2, [
            (76.2, 39.2), (79.5, 40.5), (82.8, 41.2), (86.0, 41.3), (88.4, 40.2)
        ]),
        RiverSpec("雅鲁藏布江", tier: 2, [
            (82.5, 30.2), (85.5, 29.4), (88.88, 29.3), (91.1, 29.35), (94.3, 29.5),
            (95.4, 29.8), (95.0, 28.0), (93.8, 26.8), (90.0, 25.8), (90.5, 23.0)
        ]),
        RiverSpec("湄公河", tier: 3, [
            (95.0, 32.8), (98.8, 29.5), (99.2, 26.2), (100.3, 23.2), (100.8, 21.2),
            (102.1, 19.9), (102.6, 17.95), (104.8, 16.5), (105.8, 15.1), (105.9, 13.5),
            (104.92, 11.56), (106.4, 9.95)
        ]),
        RiverSpec("伊洛瓦底江", tier: 2, [
            (97.5, 27.2), (97.4, 25.4), (96.2, 23.8), (96.08, 21.95),
            (94.9, 20.8), (95.2, 18.8), (95.6, 16.8), (95.2, 15.9)
        ]),
        RiverSpec("红河", tier: 1, [
            (100.8, 24.8), (102.8, 23.2), (104.0, 22.5), (105.84, 21.03), (106.6, 20.3)
        ]),
        RiverSpec("昭披耶河", tier: 1, [
            (100.1, 17.2), (100.1, 15.7), (100.56, 14.35), (100.5, 13.75), (100.58, 13.52)
        ]),

        // ================= 日本列岛 =================
        RiverSpec("信浓川", tier: 2, [
            (138.4, 35.95), (138.0, 36.25), (138.22, 36.62), (138.85, 37.45), (139.05, 37.95)
        ]),
        RiverSpec("利根川", tier: 2, [
            (139.0, 36.85), (139.08, 36.38), (139.55, 36.18), (140.15, 35.88), (140.85, 35.75)
        ]),
        RiverSpec("淀川", tier: 1, [
            (136.05, 35.25), (135.87, 35.0), (135.72, 34.9), (135.52, 34.7), (135.42, 34.67)
        ]),
        RiverSpec("木曾川", tier: 1, [
            (137.75, 35.9), (137.35, 35.5), (136.92, 35.38), (136.7, 35.12)
        ]),
        RiverSpec("北上川", tier: 1, [
            (141.2, 40.0), (141.15, 39.7), (141.12, 39.25), (141.2, 38.8), (141.32, 38.42)
        ]),
        RiverSpec("石狩川", tier: 2, [
            (142.9, 43.7), (142.37, 43.77), (141.85, 43.55), (141.55, 43.25), (141.35, 43.25)
        ]),
        RiverSpec("阿武隈川", tier: 1, [
            (140.15, 37.15), (140.42, 37.55), (140.48, 37.76), (140.92, 38.06)
        ]),
        RiverSpec("筑后川", tier: 1, [
            (131.05, 33.15), (130.72, 33.32), (130.51, 33.32), (130.35, 33.15)
        ]),

        // ================= 欧洲 · 俄罗斯 =================
        RiverSpec("莱茵河", tier: 3, [
            (8.8, 46.65), (9.5, 47.45), (7.59, 47.56), (7.78, 48.58), (8.45, 49.48),
            (7.6, 50.35), (6.96, 50.94), (6.77, 51.23), (5.9, 51.85), (4.48, 51.92), (4.1, 51.98)
        ]),
        RiverSpec("多瑙河", tier: 3, [
            (8.5, 48.0), (10.0, 48.4), (12.1, 49.0), (13.45, 48.57), (16.37, 48.21),
            (17.11, 48.15), (18.8, 47.8), (19.04, 47.50), (19.0, 45.8), (20.46, 44.82),
            (22.6, 44.4), (24.5, 43.7), (26.0, 43.85), (27.9, 44.3), (28.0, 45.4), (29.55, 45.2)
        ]),
        RiverSpec("伏尔加河", tier: 3, [
            (32.5, 57.2), (35.9, 56.86), (38.3, 57.6), (40.9, 57.75), (44.0, 56.32),
            (47.2, 56.15), (49.1, 55.78), (48.4, 54.3), (50.1, 53.2), (46.0, 51.53),
            (44.52, 48.70), (46.2, 47.8), (48.04, 46.35), (48.3, 45.7)
        ]),
        RiverSpec("第聂伯河", tier: 3, [
            (33.7, 55.8), (32.04, 54.78), (30.35, 53.9), (30.55, 52.0), (30.52, 50.45),
            (32.05, 49.45), (35.04, 48.46), (35.15, 47.82), (33.5, 47.0), (32.6, 46.63), (32.25, 46.55)
        ]),
        RiverSpec("顿河", tier: 2, [
            (38.3, 54.0), (39.2, 51.67), (40.5, 50.2), (42.8, 49.5),
            (43.4, 48.6), (42.1, 47.6), (39.71, 47.22), (39.25, 47.1)
        ]),
        RiverSpec("维斯瓦河", tier: 2, [
            (18.9, 49.65), (19.94, 50.06), (21.75, 50.7), (21.85, 51.5),
            (21.01, 52.23), (19.7, 52.55), (18.6, 53.02), (18.9, 54.15), (18.95, 54.36)
        ]),
        RiverSpec("奥得河", tier: 2, [
            (17.6, 49.6), (18.2, 50.1), (17.03, 51.11), (15.6, 52.05),
            (14.55, 52.35), (14.2, 53.0), (14.55, 53.43), (14.5, 53.85)
        ]),
        RiverSpec("易北河", tier: 2, [
            (15.5, 50.7), (14.4, 50.3), (13.74, 51.05), (12.6, 51.85),
            (11.63, 52.13), (11.5, 53.0), (10.0, 53.55), (8.9, 53.88)
        ]),
        RiverSpec("塞纳河", tier: 2, [
            (4.7, 47.5), (4.07, 48.3), (2.7, 48.55), (2.35, 48.86),
            (1.1, 49.44), (0.12, 49.48)
        ]),
        RiverSpec("卢瓦尔河", tier: 2, [
            (4.2, 44.85), (4.05, 46.05), (3.15, 46.98), (1.9, 47.90),
            (0.68, 47.39), (-0.55, 47.46), (-1.55, 47.22), (-2.18, 47.27)
        ]),
        RiverSpec("罗纳河", tier: 2, [
            (8.3, 46.55), (6.9, 46.2), (6.14, 46.20), (4.83, 45.76),
            (4.88, 44.93), (4.80, 43.95), (4.82, 43.35)
        ]),
        RiverSpec("加龙河", tier: 1, [
            (0.9, 42.7), (1.44, 43.60), (0.62, 44.2), (-0.58, 44.84), (-1.05, 45.55)
        ]),
        RiverSpec("泰晤士河", tier: 2, [
            (-2.0, 51.68), (-1.26, 51.75), (-0.97, 51.46), (-0.12, 51.50), (0.65, 51.50)
        ]),
        RiverSpec("波河", tier: 2, [
            (7.1, 44.7), (7.68, 45.07), (8.8, 45.12), (9.7, 45.06),
            (10.8, 45.04), (11.6, 44.9), (12.48, 44.95)
        ]),
        RiverSpec("台伯河", tier: 1, [
            (12.1, 43.75), (12.4, 43.1), (12.48, 42.3), (12.48, 41.90), (12.24, 41.73)
        ]),
        RiverSpec("埃布罗河", tier: 1, [
            (-4.2, 43.0), (-2.45, 42.47), (-0.88, 41.65), (0.52, 40.82), (0.88, 40.72)
        ]),
        RiverSpec("塔霍河", tier: 2, [
            (-1.7, 40.3), (-3.1, 40.1), (-4.02, 39.86), (-6.1, 39.75),
            (-7.8, 39.55), (-8.9, 38.85), (-9.25, 38.68)
        ]),
        RiverSpec("杜罗河", tier: 1, [
            (-2.8, 41.9), (-4.72, 41.65), (-6.2, 41.5), (-7.6, 41.15), (-8.66, 41.14)
        ]),
        RiverSpec("瓜达尔基维尔河", tier: 1, [
            (-2.9, 37.9), (-4.78, 37.88), (-5.99, 37.39), (-6.35, 36.8)
        ]),
        RiverSpec("德涅斯特河", tier: 1, [
            (23.0, 49.2), (24.7, 49.1), (26.5, 48.55), (28.3, 48.2), (29.4, 46.85), (30.2, 46.3)
        ]),
        RiverSpec("涅曼河", tier: 1, [
            (27.0, 53.4), (24.8, 53.55), (23.83, 53.68), (23.90, 54.90), (21.9, 55.1), (21.3, 55.3)
        ]),
        RiverSpec("西德维纳河", tier: 1, [
            (32.5, 56.8), (30.2, 55.2), (28.8, 55.5), (26.5, 55.88), (24.11, 56.95), (24.05, 57.06)
        ]),
        RiverSpec("北德维纳河", tier: 2, [
            (46.3, 60.75), (44.5, 61.5), (42.8, 62.9), (41.8, 63.9), (40.54, 64.54)
        ]),

        // ================= 地中海 · 中东 · 南亚 · 世界 =================
        RiverSpec("尼罗河", tier: 3, [
            (31.6, 5.0), (31.6, 9.5), (32.53, 15.60), (33.9, 17.7), (31.8, 18.6),
            (32.9, 24.09), (32.64, 25.7), (31.18, 27.18), (31.23, 30.04), (31.1, 31.45)
        ]),
        RiverSpec("幼发拉底河", tier: 2, [
            (39.5, 39.6), (38.8, 38.4), (38.0, 36.8), (40.1, 35.3),
            (42.5, 34.2), (44.4, 32.5), (46.3, 31.0), (47.8, 30.5), (48.55, 29.95)
        ]),
        RiverSpec("底格里斯河", tier: 2, [
            (40.2, 38.0), (42.4, 37.2), (43.13, 36.34), (44.36, 33.31),
            (45.8, 32.5), (47.2, 31.2), (47.8, 30.5)
        ]),
        RiverSpec("恒河", tier: 3, [
            (78.2, 30.1), (78.0, 28.5), (80.35, 26.45), (82.97, 25.32),
            (85.14, 25.61), (87.8, 25.0), (88.36, 22.57), (88.5, 21.65)
        ]),
        RiverSpec("印度河", tier: 3, [
            (81.0, 31.5), (77.5, 34.1), (74.6, 35.8), (72.2, 33.9),
            (71.2, 31.5), (70.5, 28.9), (68.9, 27.7), (68.3, 25.4), (67.5, 24.0)
        ]),
        RiverSpec("密西西比河", tier: 3, [
            (-95.2, 47.2), (-93.26, 44.98), (-90.6, 42.5), (-90.2, 38.63),
            (-89.15, 37.0), (-90.05, 35.15), (-91.18, 30.45), (-90.07, 29.95), (-89.2, 29.0)
        ]),
        RiverSpec("密苏里河", tier: 2, [
            (-111.5, 45.9), (-106.5, 48.0), (-100.8, 46.8), (-96.4, 42.5), (-94.58, 39.1), (-90.15, 38.8)
        ]),
        RiverSpec("俄亥俄河", tier: 2, [
            (-80.0, 40.44), (-82.5, 38.4), (-84.51, 39.1), (-85.75, 38.25), (-89.15, 37.0)
        ]),
        RiverSpec("圣劳伦斯河", tier: 2, [
            (-76.5, 44.2), (-73.57, 45.5), (-71.2, 46.8), (-67.5, 49.0)
        ]),
        RiverSpec("亚马孙河", tier: 3, [
            (-73.2, -3.75), (-69.9, -4.2), (-65.0, -3.4), (-60.02, -3.12),
            (-55.0, -2.3), (-51.1, 0.0), (-49.2, 0.4)
        ]),
        RiverSpec("巴拉那河", tier: 2, [
            (-51.0, -20.1), (-54.6, -25.5), (-58.8, -27.45), (-60.65, -32.95), (-58.4, -34.55)
        ]),
        RiverSpec("刚果河", tier: 3, [
            (25.2, -7.0), (25.2, 0.5), (21.5, 2.2), (18.3, 0.05), (15.3, -4.3), (12.4, -6.05)
        ]),
        RiverSpec("尼日尔河", tier: 2, [
            (-9.5, 10.5), (-8.0, 12.65), (-4.2, 14.5), (-3.0, 16.75),
            (0.0, 16.2), (2.1, 13.5), (5.5, 9.2), (6.7, 7.8), (6.2, 4.4)
        ]),
        RiverSpec("墨累河", tier: 2, [
            (148.2, -36.5), (146.9, -36.08), (144.7, -36.12), (142.15, -34.18),
            (139.65, -34.2), (138.9, -35.55)
        ]),

        // ================= v17.2.0 增补高精度干支流树状水系（精准汇入干流） =================
        // 中国长江/黄河/珠江/东北重要支流
        RiverSpec("乌江", tier: 1, [
            (104.8, 26.75), (105.9, 27.15), (107.1, 27.38), (108.2, 28.12), (108.15, 29.18), (107.38, 29.71)
        ]),
        RiverSpec("沅江", tier: 1, [
            (107.5, 26.25), (108.9, 27.05), (109.95, 27.55), (110.5, 28.45), (111.7, 29.02), (112.45, 28.95)
        ]),
        RiverSpec("雅砻江", tier: 1, [
            (97.8, 33.4), (99.4, 31.8), (100.6, 30.2), (101.2, 28.4), (101.8, 26.6)
        ]),
        RiverSpec("洛河", tier: 1, [
            (109.95, 34.08), (110.95, 34.18), (111.8, 34.50), (112.45, 34.62), (113.1, 34.82)
        ]),
        RiverSpec("泾河", tier: 1, [
            (106.35, 35.55), (107.35, 35.25), (108.15, 34.85), (108.94, 34.42)
        ]),
        RiverSpec("北江", tier: 1, [
            (113.6, 25.1), (113.58, 24.8), (113.05, 23.72), (112.82, 23.15)
        ]),
        RiverSpec("东江", tier: 1, [
            (115.65, 24.9), (114.7, 23.75), (114.42, 23.11), (113.75, 23.02), (113.55, 22.92)
        ]),
        RiverSpec("牡丹江", tier: 1, [
            (128.4, 43.35), (129.0, 44.1), (129.6, 44.58), (129.55, 45.65), (129.55, 46.32)
        ]),
        RiverSpec("西拉木伦河", tier: 1, [
            (117.1, 43.0), (118.4, 43.4), (119.8, 43.5), (121.2, 43.45), (122.2, 43.6)
        ]),
        // 欧洲莱茵/多瑙/伏尔加/第聂伯/顿河/维斯瓦核心战略支流
        RiverSpec("摩泽尔河", tier: 1, [
            (6.85, 47.88), (6.18, 49.12), (6.64, 49.75), (7.15, 50.10), (7.60, 50.35)
        ]),
        RiverSpec("美因河", tier: 1, [
            (11.65, 50.05), (10.90, 49.90), (9.93, 49.79), (9.15, 49.98), (8.68, 50.11), (8.28, 49.99)
        ]),
        RiverSpec("因河", tier: 1, [
            (9.85, 46.50), (11.39, 47.27), (12.12, 47.85), (12.85, 48.25), (13.45, 48.57)
        ]),
        RiverSpec("萨瓦河", tier: 2, [
            (14.50, 46.05), (15.98, 45.80), (17.25, 45.15), (18.70, 44.95), (20.46, 44.82)
        ]),
        RiverSpec("蒂萨河", tier: 2, [
            (24.20, 48.10), (22.20, 48.35), (21.15, 47.95), (20.20, 47.18), (20.15, 46.25), (20.30, 45.15)
        ]),
        RiverSpec("德拉瓦河", tier: 1, [
            (12.25, 46.72), (14.30, 46.58), (15.65, 46.55), (17.30, 45.95), (18.95, 45.55)
        ]),
        RiverSpec("奥卡河", tier: 2, [
            (36.05, 52.95), (36.25, 54.50), (37.45, 54.88), (39.75, 54.63), (41.35, 54.95), (42.05, 55.58), (44.00, 56.32)
        ]),
        RiverSpec("卡马河", tier: 2, [
            (53.50, 58.15), (56.25, 58.01), (54.15, 56.45), (52.35, 55.72), (49.30, 55.35)
        ]),
        RiverSpec("普里皮亚季河", tier: 2, [
            (24.20, 51.45), (26.10, 52.10), (27.95, 52.15), (29.25, 52.05), (30.50, 51.20)
        ]),
        RiverSpec("德斯纳河", tier: 1, [
            (33.25, 54.55), (34.35, 53.25), (33.30, 52.00), (31.30, 51.48), (30.55, 50.55)
        ]),
        RiverSpec("北顿涅茨河", tier: 1, [
            (36.85, 50.90), (36.85, 49.85), (37.65, 49.00), (39.30, 48.68), (40.88, 47.60)
        ]),
        RiverSpec("西布格河", tier: 1, [
            (24.85, 49.82), (23.70, 51.55), (23.68, 52.09), (22.30, 52.45), (20.92, 52.50)
        ]),
        // 美洲/南亚/非洲重要支流
        RiverSpec("亚穆纳河", tier: 2, [
            (78.45, 31.00), (77.22, 28.65), (78.02, 27.18), (79.95, 26.05), (81.88, 25.43)
        ]),
        RiverSpec("青尼罗河", tier: 2, [
            (37.40, 11.60), (36.20, 10.30), (34.80, 11.30), (33.55, 13.55), (32.53, 15.60)
        ]),
        RiverSpec("阿肯色河", tier: 1, [
            (-106.3, 39.25), (-103.5, 38.05), (-99.9, 37.75), (-97.33, 37.68), (-95.98, 36.15), (-92.28, 34.74), (-91.07, 33.77)
        ]),
        RiverSpec("马德拉河", tier: 2, [
            (-65.35, -10.38), (-63.90, -8.76), (-61.75, -6.50), (-60.35, -4.40), (-58.80, -3.38)
        ]),
        RiverSpec("内格罗河", tier: 2, [
            (-67.10, 1.90), (-65.02, -0.42), (-62.90, -1.00), (-61.00, -2.50), (-60.02, -3.12)
        ]),
        // ================= v38.7.6 增补战略干支流（华夏/东亚/日本/欧洲/中亚/世界） =================
        RiverSpec("大渡河", tier: 1, [
            (101.85, 31.70), (102.05, 30.85), (102.23, 29.92), (102.35, 29.22), (103.25, 29.32), (103.77, 29.56)
        ]),
        RiverSpec("资水", tier: 1, [
            (110.65, 26.28), (111.12, 26.85), (111.47, 27.25), (111.30, 27.78), (111.95, 28.32), (112.36, 28.60)
        ]),
        RiverSpec("漓江", tier: 1, [
            (110.42, 25.88), (110.29, 25.27), (110.49, 24.78), (110.82, 24.20), (111.28, 23.48)
        ]),
        RiverSpec("韩江", tier: 1, [
            (116.45, 25.30), (116.65, 24.65), (116.62, 23.66), (116.72, 23.38)
        ]),
        RiverSpec("浑河", tier: 1, [
            (124.85, 42.08), (123.95, 41.88), (123.43, 41.76), (122.75, 41.35), (122.42, 41.02)
        ]),
        RiverSpec("滦河", tier: 1, [
            (116.15, 41.55), (117.15, 41.92), (117.95, 40.95), (118.45, 40.15), (118.80, 39.68), (119.18, 39.25)
        ]),
        RiverSpec("漳河", tier: 1, [
            (113.10, 36.85), (113.55, 36.45), (114.15, 36.28), (114.78, 36.26), (115.22, 36.50)
        ]),
        RiverSpec("泗水", tier: 1, [
            (117.48, 35.72), (117.02, 35.62), (116.62, 35.42), (116.68, 35.02), (117.18, 34.48)
        ]),
        RiverSpec("弱水", tier: 1, [
            (99.55, 38.42), (100.45, 38.94), (99.85, 39.42), (99.45, 40.25), (100.12, 41.05), (100.98, 41.95)
        ]),
        RiverSpec("怒江", tier: 2, [
            (93.80, 31.85), (96.55, 30.80), (98.55, 28.95), (98.85, 26.85), (98.95, 24.75), (98.45, 22.10), (97.62, 16.52)
        ]),
        RiverSpec("大同江", tier: 1, [
            (126.85, 40.22), (126.32, 39.62), (125.76, 39.02), (125.38, 38.72)
        ]),
        RiverSpec("洛东江", tier: 1, [
            (128.98, 37.05), (128.72, 36.55), (128.35, 36.12), (128.50, 35.75), (128.62, 35.38), (128.95, 35.08)
        ]),
        RiverSpec("天龙川", tier: 1, [
            (138.08, 36.04), (137.95, 35.62), (137.85, 35.22), (137.82, 34.78), (137.80, 34.65)
        ]),
        RiverSpec("最上川", tier: 1, [
            (140.12, 37.85), (140.15, 38.35), (140.32, 38.72), (139.98, 38.80), (139.82, 38.92)
        ]),
        RiverSpec("吉野川", tier: 1, [
            (133.42, 33.76), (133.78, 33.86), (133.95, 34.02), (134.35, 34.08), (134.60, 34.08)
        ]),
        RiverSpec("马恩河", tier: 1, [
            (5.35, 47.82), (4.95, 48.62), (4.36, 48.95), (3.42, 49.04), (2.42, 48.82)
        ]),
        RiverSpec("索姆河", tier: 1, [
            (3.38, 49.90), (2.94, 49.92), (2.30, 49.89), (1.83, 50.10), (1.62, 50.19)
        ]),
        RiverSpec("默兹河", tier: 2, [
            (5.65, 48.02), (5.38, 49.16), (4.72, 49.77), (4.87, 50.46), (5.58, 50.64), (5.70, 50.86), (5.92, 51.37), (4.78, 51.72)
        ]),
        RiverSpec("威悉河", tier: 1, [
            (9.65, 51.42), (9.38, 51.85), (8.92, 52.30), (9.18, 52.72), (8.80, 53.08), (8.55, 53.55)
        ]),
        RiverSpec("内卡河", tier: 1, [
            (8.52, 48.05), (9.05, 48.52), (9.22, 48.80), (9.21, 49.15), (8.70, 49.41), (8.45, 49.50)
        ]),
        RiverSpec("阿迪杰河", tier: 1, [
            (10.55, 46.80), (11.15, 46.66), (11.34, 46.48), (11.12, 46.07), (10.99, 45.44), (11.78, 45.10), (12.32, 45.16)
        ]),
        RiverSpec("塞文河", tier: 1, [
            (-3.72, 52.49), (-3.15, 52.66), (-2.75, 52.71), (-2.22, 52.19), (-2.25, 51.86), (-2.68, 51.55)
        ]),
        RiverSpec("普鲁特河", tier: 1, [
            (24.55, 48.16), (25.95, 48.30), (26.92, 48.20), (27.62, 47.20), (28.15, 46.20), (28.21, 45.46)
        ]),
        RiverSpec("瓦尔塔河", tier: 1, [
            (19.45, 50.52), (19.12, 50.82), (18.75, 51.55), (17.85, 52.20), (16.94, 52.41), (15.22, 52.73), (14.62, 52.59)
        ]),
        RiverSpec("约旦河", tier: 1, [
            (35.65, 33.24), (35.60, 32.80), (35.56, 32.35), (35.54, 31.95), (35.55, 31.76)
        ]),
        RiverSpec("阿姆河", tier: 2, [
            (72.60, 37.02), (68.90, 37.15), (67.25, 37.22), (65.20, 38.30), (63.60, 39.10), (61.50, 41.20), (59.55, 42.55), (59.10, 43.75)
        ]),
        RiverSpec("锡尔河", tier: 2, [
            (72.10, 40.90), (69.62, 40.28), (68.45, 40.95), (67.65, 42.90), (65.48, 44.84), (62.10, 45.80), (60.98, 46.08)
        ]),
        RiverSpec("乌拉尔河", tier: 2, [
            (59.45, 54.68), (58.95, 53.35), (58.55, 51.20), (55.10, 51.76), (51.38, 51.22), (51.88, 48.65), (51.85, 47.08)
        ]),
        RiverSpec("鄂毕河", tier: 3, [
            (84.95, 52.45), (83.75, 53.35), (82.92, 55.02), (83.45, 57.60), (76.55, 60.92), (69.02, 61.02), (65.50, 64.20), (66.62, 66.52)
        ]),
        RiverSpec("叶尼塞河", tier: 3, [
            (94.45, 51.72), (91.45, 53.72), (92.85, 56.01), (92.15, 58.45), (89.10, 61.60), (87.95, 65.78), (86.18, 69.40)
        ]),
        RiverSpec("哥伦比亚河", tier: 2, [
            (-115.85, 50.25), (-118.20, 51.00), (-117.70, 49.02), (-119.52, 47.42), (-119.22, 46.22), (-121.18, 45.62), (-122.68, 45.64), (-123.95, 46.24)
        ]),
        RiverSpec("科罗拉多河", tier: 2, [
            (-105.82, 40.42), (-108.55, 39.06), (-110.22, 37.82), (-111.55, 36.85), (-114.72, 36.02), (-114.62, 32.72), (-114.82, 31.82)
        ]),
        RiverSpec("赞比西河", tier: 2, [
            (24.30, -11.36), (23.22, -14.85), (24.25, -17.48), (25.85, -17.92), (28.82, -16.52), (32.70, -15.60), (33.58, -16.15), (36.25, -18.82)
        ]),
    ]

    // MARK: - 真实历史内陆湖泊库（24 座，多瓣有机湖盆三角网，非直线）

    public struct LakeSpec: Sendable {
        public let name: String
        public let lon: Double
        public let lat: Double
        public let radiusLon: Double
        public let radiusLat: Double
        public let angleDeg: Double
        public init(_ name: String, lon: Double, lat: Double, radiusLon: Double, radiusLat: Double, angleDeg: Double = 0) {
            self.name = name; self.lon = lon; self.lat = lat
            self.radiusLon = radiusLon; self.radiusLat = radiusLat; self.angleDeg = angleDeg
        }
    }

    public static let realLakes: [LakeSpec] = [
        // 中国 · 东亚 · 日本
        LakeSpec("洞庭湖", lon: 112.88, lat: 29.18, radiusLon: 0.42, radiusLat: 0.28, angleDeg: 18),
        LakeSpec("鄱阳湖", lon: 116.28, lat: 29.08, radiusLon: 0.30, radiusLat: 0.46, angleDeg: -12),
        LakeSpec("太湖", lon: 120.22, lat: 31.22, radiusLon: 0.28, radiusLat: 0.26, angleDeg: 8),
        LakeSpec("洪泽湖", lon: 118.68, lat: 33.30, radiusLon: 0.28, radiusLat: 0.22, angleDeg: -22),
        LakeSpec("青海湖", lon: 100.18, lat: 36.88, radiusLon: 0.56, radiusLat: 0.34, angleDeg: -20),
        LakeSpec("呼伦湖", lon: 117.42, lat: 48.95, radiusLon: 0.26, radiusLat: 0.42, angleDeg: 24),
        LakeSpec("兴凯湖", lon: 132.42, lat: 45.00, radiusLon: 0.36, radiusLat: 0.44, angleDeg: 10),
        LakeSpec("琵琶湖", lon: 136.08, lat: 35.28, radiusLon: 0.14, radiusLat: 0.28, angleDeg: 20),
        // 欧亚 · 俄罗斯 · 中亚
        LakeSpec("贝加尔湖", lon: 107.80, lat: 53.45, radiusLon: 0.58, radiusLat: 2.35, angleDeg: 32),
        LakeSpec("巴尔喀什湖", lon: 75.50, lat: 46.20, radiusLon: 1.95, radiusLat: 0.36, angleDeg: 14),
        LakeSpec("咸海", lon: 59.80, lat: 45.00, radiusLon: 0.95, radiusLat: 1.18, angleDeg: 12),
        LakeSpec("拉多加湖", lon: 31.50, lat: 60.85, radiusLon: 0.78, radiusLat: 0.88, angleDeg: -18),
        LakeSpec("奥涅加湖", lon: 35.40, lat: 61.70, radiusLon: 0.62, radiusLat: 0.92, angleDeg: -28),
        LakeSpec("楚德湖", lon: 27.55, lat: 58.65, radiusLon: 0.28, radiusLat: 0.48, angleDeg: 6),
        // 欧洲 · 地中海 · 中东
        LakeSpec("维纳恩湖", lon: 13.30, lat: 58.92, radiusLon: 0.62, radiusLat: 0.44, angleDeg: 32),
        LakeSpec("韦特恩湖", lon: 14.58, lat: 58.38, radiusLon: 0.18, radiusLat: 0.54, angleDeg: 14),
        LakeSpec("日内瓦湖", lon: 6.55, lat: 46.44, radiusLon: 0.36, radiusLat: 0.10, angleDeg: 15),
        LakeSpec("博登湖", lon: 9.38, lat: 47.62, radiusLon: 0.28, radiusLat: 0.10, angleDeg: -26),
        LakeSpec("巴拉顿湖", lon: 17.75, lat: 46.84, radiusLon: 0.38, radiusLat: 0.10, angleDeg: 28),
        LakeSpec("凡湖", lon: 42.90, lat: 38.62, radiusLon: 0.52, radiusLat: 0.28, angleDeg: 22),
        LakeSpec("乌尔米耶湖", lon: 45.35, lat: 37.68, radiusLon: 0.28, radiusLat: 0.56, angleDeg: -12),
        LakeSpec("死海", lon: 35.48, lat: 31.50, radiusLon: 0.11, radiusLat: 0.32, angleDeg: 4),
        // 非洲 · 北美
        LakeSpec("维多利亚湖", lon: 32.90, lat: -1.10, radiusLon: 1.15, radiusLat: 1.25, angleDeg: 6),
        LakeSpec("苏必利尔湖", lon: -87.40, lat: 47.72, radiusLon: 2.45, radiusLat: 0.92, angleDeg: 8),
        LakeSpec("密歇根湖", lon: -87.00, lat: 43.90, radiusLon: 0.65, radiusLat: 1.95, angleDeg: 8),
        LakeSpec("休伦湖", lon: -82.45, lat: 44.82, radiusLon: 1.18, radiusLat: 1.15, angleDeg: -18),
    ]

    // MARK: - DEM 河谷下切雕刻（严格锁死海岸线 >= 20，赋予山影浮雕真实谷地立体感）

    /// 参考水文侵蚀原理：沿当前战区内所有真实干支流与内陆湖盆温和下切高程，
    /// 使 Metal 山影晕渲呈现出三峡、莱茵河谷、铁门峡谷、尼罗河谷等真实河谷起伏；
    /// 严格保护海陆边界（原陆格永不跌破 20，原海格保持不变），零破坏海岸与海峡通行拓扑。
    public static func carveRiverValleys(
        region: HistoricalRegion,
        elevations h: inout [Int],
        graph g: TerrainGraph
    ) {
        guard region != .custom, !h.isEmpty, g.points.count == h.count else { return }
        let w = max(1.0, g.width), hh = max(1.0, g.height)
        let cols = max(1, g.cellsX), rows = max(1, g.cellsY)
        let n = h.count
        let lonMin = region.playWest - 2.0, lonMax = region.playEast + 2.0
        let latMin = region.playSouth - 2.0, latMax = region.playNorth + 2.0

        var carveDepth = [Float](repeating: 0, count: n)
        @inline(__always)
        func cellAt(_ x: Double, _ y: Double) -> Int? {
            guard x >= 0 && x <= w && y >= 0 && y <= hh else { return nil }
            let cx = max(0, min(cols - 1, Int((x / w) * Double(cols))))
            let cy = max(0, min(rows - 1, Int((y / hh) * Double(rows))))
            let idx = cy * cols + cx
            return idx < n ? idx : nil
        }

        // 1. 沿真实 WGS-84 河道标记中心下切深度（优先使用 1:10M 实测水系与渲染河曲 1:1 对齐，缺库时回退 legacy realRivers）
        let maxCarveSR: UInt8 = region == .world ? 3 : 5
        let neRivers = ne10mFeatures(for: region, forThumbnail: true).rivers.filter { $0.scaleRank <= maxCarveSR }
        if !neRivers.isEmpty {
            for river in neRivers {
                guard river.points.count >= 2 else { continue }
                let baseCut: Float = river.scaleRank <= 2 ? 7.2 : (river.scaleRank <= 4 ? 4.8 : 3.0)
                let totalSegs = Double(max(1, river.points.count - 1))
                for i in 0..<(river.points.count - 1) {
                    let a = river.points[i], b = river.points[i + 1]
                    let segDeg = hypot(b.lon - a.lon, b.lat - a.lat)
                    if segDeg > 25.0 { continue }
                    let steps = max(1, Int((segDeg / 0.16).rounded(.up)))
                    for s in 0...steps {
                        let u = Double(s) / Double(steps)
                        let tGlobal = (Double(i) + u) / totalSegs
                        let xy = HistoricalBasemaps.project(lon: a.lon + (b.lon - a.lon) * u, lat: a.lat + (b.lat - a.lat) * u, region: region, width: w, height: hh)
                        if let c = cellAt(xy.x, xy.y), h[c] >= 22 {
                            let canyonFactor: Float = h[c] >= 48 ? 1.15 : Float(0.65 + 0.35 * sin(tGlobal * Double.pi))
                            let cut = baseCut * canyonFactor
                            if cut > carveDepth[c] { carveDepth[c] = cut }
                        }
                    }
                }
            }
        } else {
            for river in realRivers {
                guard river.points.count >= 2 else { continue }
                let touches = river.points.contains { $0.lon >= lonMin && $0.lon <= lonMax && $0.lat >= latMin && $0.lat <= latMax }
                guard touches else { continue }
                let baseCut: Float = river.tier >= 3 ? 7.5 : (river.tier == 2 ? 5.0 : 3.2)
                for i in 0..<(river.points.count - 1) {
                    let a = river.points[i], b = river.points[i + 1]
                    let segDeg = hypot(b.lon - a.lon, b.lat - a.lat)
                    let steps = max(2, Int((segDeg / 0.14).rounded(.up)))
                    for s in 0...steps {
                        let u = Double(s) / Double(steps)
                        let tGlobal = (Double(i) + u) / Double(max(1, river.points.count - 1))
                        let xy = HistoricalBasemaps.project(lon: a.lon + (b.lon - a.lon) * u, lat: a.lat + (b.lat - a.lat) * u, region: region, width: w, height: hh)
                        if let c = cellAt(xy.x, xy.y), h[c] >= 22 {
                            // 中上游山谷峡切更深，入海三角洲渐平缓
                            let canyonFactor: Float = h[c] >= 48 ? 1.15 : Float(0.65 + 0.35 * sin(tGlobal * Double.pi))
                            let cut = baseCut * canyonFactor
                            if cut > carveDepth[c] { carveDepth[c] = cut }
                        }
                    }
                }
            }
        }

        // 2. 向一环邻格柔和展宽河谷坡肩（形成自然 V/U 型谷而非单像素锯齿）
        var shoulder = carveDepth
        for c in 0..<n where carveDepth[c] > 0.5 && c < g.neighbors.count {
            let sCut = carveDepth[c] * 0.46
            for nb in g.neighbors[c] where nb >= 0 && nb < n && h[nb] >= 22 {
                if sCut > shoulder[nb] { shoulder[nb] = sCut }
            }
        }

        // 3. 应用河谷下切（紧邻海格保守下限 21，所有原陆格永不低于 20）
        for c in 0..<n where shoulder[c] > 0.25 && h[c] >= 22 {
            var nearSea = false
            if c < g.neighbors.count {
                for nb in g.neighbors[c] where nb >= 0 && nb < n && h[nb] < 20 {
                    nearSea = true; break
                }
            }
            let floorH = nearSea ? 21 : 20
            let maxAllowedCut = Float(h[c] - floorH) * 0.48
            let cut = min(shoulder[c], maxAllowedCut)
            if cut >= 0.5 {
                h[c] = max(floorH, h[c] - Int(cut.rounded()))
            }
        }

        // 4. 温和整平真实内陆湖泊盆地
        for lake in realLakes where lake.lon >= lonMin && lake.lon <= lonMax && lake.lat >= latMin && lake.lat <= latMax {
            let center = HistoricalBasemaps.project(lon: lake.lon, lat: lake.lat, region: region, width: w, height: hh)
            if let cc = cellAt(center.x, center.y), h[cc] >= 24 {
                let target = max(21, h[cc] - 4)
                h[cc] = target
                if cc < g.neighbors.count {
                    for nb in g.neighbors[cc] where nb >= 0 && nb < n && h[nb] > target + 2 {
                        h[nb] = max(21, (h[nb] * 2 + target) / 3)
                    }
                }
            }
        }
    }

    // MARK: - 实时水系网格投影（替换历史底图的伪随机河流）

    /// 将真实 WGS-84 大江大河投影到历史底图并生成与原作视觉完全一致的渐变河道三角网 `[Float]`。
    public static func buildRiverMesh(
        region: HistoricalRegion,
        elevations h: [Int],
        graph g: TerrainGraph
    ) -> [Float] {
        guard region != .custom else { return [] }
        let w = g.width
        let hh = g.height
        let lonMin = region.playWest - 3.0
        let lonMax = region.playEast + 3.0
        let latMin = region.playSouth - 3.0
        let latMax = region.playNorth + 3.0

        // 可绘制安全边界（避开区域外缘禁航边）
        let padX = w * 0.024
        let padY = hh * 0.024
        let minX = padX, maxX = w - padX
        let minY = padY, maxY = hh - padY

        // 快速近似定位离某画布坐标最近的网格单元，用于检测入海口截断
        let cols = max(1, g.cellsX)
        let rows = max(1, g.cellsY)
        func isLandAt(_ x: Double, _ y: Double) -> Bool {
            let cx = max(0, min(cols - 1, Int((x / max(1.0, w)) * Double(cols))))
            let cy = max(0, min(rows - 1, Int((y / max(1.0, hh)) * Double(rows))))
            let idx = cy * cols + cx
            guard idx >= 0 && idx < h.count else { return false }
            if h[idx] >= 20 { return true }
            // 仅检查紧邻四邻格（缩小 3×3 溢出范围防止河道伸入海面）
            for (dx, dy) in [(-1, 0), (1, 0), (0, -1), (0, 1)] {
                let nx = cx + dx, ny = cy + dy
                if nx >= 0 && nx < cols && ny >= 0 && ny < rows {
                    let ni = ny * cols + nx
                    if ni >= 0 && ni < h.count && h[ni] >= 20 { return true }
                }
            }
            return false
        }

        // 按区域缩放河道基准宽度：局部精图河道清晰俊朗，全球图略微收敛避免粘连
        let regionWidthScale: Double
        switch region {
        case .huaxia, .japanDetail: regionWidthScale = 1.18
        case .china, .europe, .eastAsiaJapan, .mediterranean: regionWidthScale = 1.02
        case .world: regionWidthScale = 0.72
        case .custom: regionWidthScale = 1.0
        }

        var out = [Float]()
        out.reserveCapacity(28_000)

        @inline(__always)
        func elevAt(_ x: Double, _ y: Double) -> Int {
            let cx = max(0, min(cols - 1, Int((x / max(1.0, w)) * Double(cols))))
            let cy = max(0, min(rows - 1, Int((y / max(1.0, hh)) * Double(rows))))
            let idx = cy * cols + cx
            return (idx >= 0 && idx < h.count) ? h[idx] : 10
        }

        @inline(__always)
        func localSlopeAt(_ x: Double, _ y: Double) -> Double {
            let cx = max(0, min(cols - 1, Int((x / max(1.0, w)) * Double(cols))))
            let cy = max(0, min(rows - 1, Int((y / max(1.0, hh)) * Double(rows))))
            let eL = h[max(0, min(h.count - 1, cy * cols + max(0, cx - 1)))]
            let eR = h[max(0, min(h.count - 1, cy * cols + min(cols - 1, cx + 1)))]
            let eU = h[max(0, min(h.count - 1, max(0, cy - 1) * cols + cx))]
            let eD = h[max(0, min(h.count - 1, min(rows - 1, cy + 1) * cols + cx))]
            return hypot(Double(eR - eL), Double(eD - eU)) * 0.5
        }

        @inline(__always)
        func hashNoise(_ s: Double, seed: UInt64) -> Double {
            let k = Int64(floor(s))
            let f = s - Double(k)
            let u = f * f * (3.0 - 2.0 * f)
            func rnd(_ n: Int64) -> Double {
                var x = UInt64(bitPattern: n) ^ seed
                x = (x ^ (x >> 30)) &* 0xbf58476d1ce4e5b9
                x = (x ^ (x >> 27)) &* 0x94d049bb133111eb
                x ^= (x >> 31)
                return Double(x & 0xFFFF) / 32767.5 - 1.0
            }
            return rnd(k) * (1.0 - u) + rnd(k + 1) * u
        }

        // v38.8.8：优先使用 Natural Earth 1:10M 实测全球水系与湖泊多边形（1,860 河 + 1,021 湖），彻底告别稀疏手绘折线与假椭圆湖！
        let ne10m = ne10mFeatures(for: region, forThumbnail: false)
        if !ne10m.rivers.isEmpty {
            appendNE10mHydroMesh(
                region: region,
                rivers: ne10m.rivers,
                lakes: ne10m.lakes,
                elevations: h,
                width: w,
                height: hh,
                cols: cols,
                rows: rows,
                minX: minX,
                maxX: maxX,
                minY: minY,
                maxY: maxY,
                regionWidthScale: regionWidthScale,
                isLandAt: isLandAt,
                elevAt: elevAt,
                into: &out
            )
            return out
        }

        // 仅在缺失 1:10M 实测水系包回退手绘河道时才分配，避免 60K/120K 历史建图冗余内存开销
        var mainRiverCells = [Bool](repeating: false, count: h.count)

        // 兜底（无离线水系包时）：使用内置 WGS-84 折线与有机湖泊
        if region != .world {
            appendRealLakes(region: region, width: w, height: hh, minX: minX, maxX: maxX, minY: minY, maxY: maxY, isLandAt: isLandAt, into: &out)
        } else {
            appendRealLakes(region: region, width: w, height: hh, minX: minX, maxX: maxX, minY: minY, maxY: maxY, isLandAt: isLandAt, minRadiusDeg: 0.45, into: &out)
        }

        for river in realRivers {
            var touchesRegion = false
            for pt in river.points {
                if pt.lon >= lonMin && pt.lon <= lonMax && pt.lat >= latMin && pt.lat <= latMax {
                    touchesRegion = true
                    break
                }
            }
            guard touchesRegion, river.points.count >= 2 else { continue }

            // v38.7.6：向心 Catmull-Rom + 坡度自适应 3 频段 fBm 自然曲流（平原蜿蜒、峡谷劲直，告别机械正弦波！）
            var densePts = [(lon: Double, lat: Double, t: Double)]()
            let totalVerts = river.points.count
            var seedHash: UInt64 = 1469598103934665603
            for b in river.name.utf8 { seedHash = (seedHash ^ UInt64(b)) &* 1099511628211 }

            for i in 0..<(totalVerts - 1) {
                let p0 = river.points[max(0, i - 1)]
                let p1 = river.points[i]
                let p2 = river.points[i + 1]
                let p3 = river.points[min(totalVerts - 1, i + 2)]
                let segDeg = hypot(p2.lon - p1.lon, p2.lat - p1.lat)
                let steps = max(4, Int((segDeg / 0.12).rounded(.up)))
                let dx = p2.lon - p1.lon, dy = p2.lat - p1.lat
                let dLen = max(1e-6, segDeg)
                let nx = -dy / dLen, ny = dx / dLen
                let baseAmp = min(0.14, segDeg * 0.068)
                for s in 0..<steps {
                    let u = Double(s) / Double(steps)
                    let u2 = u * u, u3 = u2 * u
                    let lonCR = 0.5 * ((2.0 * p1.lon) + (-p0.lon + p2.lon) * u
                        + (2.0 * p0.lon - 5.0 * p1.lon + 4.0 * p2.lon - p3.lon) * u2
                        + (-p0.lon + 3.0 * p1.lon - 3.0 * p2.lon + p3.lon) * u3)
                    let latCR = 0.5 * ((2.0 * p1.lat) + (-p0.lat + p2.lat) * u
                        + (2.0 * p0.lat - 5.0 * p1.lat + 4.0 * p2.lat - p3.lat) * u2
                        + (-p0.lat + 3.0 * p1.lat - 3.0 * p2.lat + p3.lat) * u3)
                    let tGlobal = (Double(i) + u) / Double(max(1, totalVerts - 1))
                    let env = sin(tGlobal * Double.pi)
                    // 依据该处真实 DEM 坡度动态调制曲流：冲积平原（slope<3）自然蛇曲，高山峡谷（slope>8）紧贴深涧
                    let proj = HistoricalBasemaps.project(lon: lonCR, lat: latCR, region: region, width: w, height: hh)
                    let slope = (proj.x >= 0 && proj.x <= w && proj.y >= 0 && proj.y <= hh) ? localSlopeAt(proj.x, proj.y) : 3.0
                    let flatness = max(0.28, min(1.35, 1.32 - slope * 0.10))
                    let elevBonus = (proj.x >= 0 && proj.x <= w && proj.y >= 0 && proj.y <= hh && elevAt(proj.x, proj.y) <= 32) ? 1.18 : 0.85
                    let coord = tGlobal * Double(totalVerts)
                    let fbm = hashNoise(coord * 1.45, seed: seedHash) * 0.62
                        + hashNoise(coord * 3.35, seed: seedHash ^ 0x9e3779b9) * 0.28
                        + hashNoise(coord * 7.10, seed: seedHash ^ 0x517cc1b7) * 0.10
                    let offset = fbm * baseAmp * env * flatness * elevBonus
                    densePts.append((lonCR + nx * offset, latCR + ny * offset, tGlobal))
                }
            }
            let lastPt = river.points[totalVerts - 1]
            densePts.append((lastPt.lon, lastPt.lat, 1.0))

            // v38.7.6 全海拔双环谷底贴合：丘陵/高原/山地均柔和吸附至真实 DEM 最低谷道（不再只管 >=52 的极高山）
            func valleySnap(_ x: Double, _ y: Double, t: Double) -> (Double, Double) {
                guard t > 0.03 && t < 0.97 else { return (x, y) }
                let cx = max(0, min(cols - 1, Int((x / max(1.0, w)) * Double(cols))))
                let cy = max(0, min(rows - 1, Int((y / max(1.0, hh)) * Double(rows))))
                let idx = cy * cols + cx
                guard idx >= 0 && idx < h.count && h[idx] >= 24 else { return (x, y) }
                let radius = h[idx] >= 46 ? 2 : 1
                var bestH = h[idx]
                var bestIdx = idx
                for dy in -radius...radius {
                    let ny = cy + dy
                    guard ny >= 0 && ny < rows else { continue }
                    for dx in -radius...radius where dx != 0 || dy != 0 {
                        let nx = cx + dx
                        guard nx >= 0 && nx < cols else { continue }
                        let ni = ny * cols + nx
                        if ni >= 0 && ni < h.count && h[ni] >= 20 && h[ni] < bestH {
                            bestH = h[ni]
                            bestIdx = ni
                        }
                    }
                }
                if bestIdx != idx && bestIdx < g.points.count {
                    let drop = Double(h[idx] - bestH)
                    let pull = min(0.48, 0.14 + drop * 0.025)
                    let bx = g.points[bestIdx].0, by = g.points[bestIdx].1
                    return (x * (1.0 - pull) + bx * pull, y * (1.0 - pull) + by * pull)
                }
                return (x, y)
            }

            var segments = [[(x: Double, y: Double, t: Double)]]()
            var current = [(x: Double, y: Double, t: Double)]()
            var endedInSea = false
            for pt in densePts {
                let rawXY = HistoricalBasemaps.project(lon: pt.lon, lat: pt.lat, region: region, width: w, height: hh)
                let inFrame = rawXY.x >= minX && rawXY.x <= maxX && rawXY.y >= minY && rawXY.y <= maxY
                if inFrame && isLandAt(rawXY.x, rawXY.y) {
                    let xy = valleySnap(rawXY.x, rawXY.y, t: pt.t)
                    let mcx = max(0, min(cols - 1, Int((xy.0 / max(1.0, w)) * Double(cols))))
                    let mcy = max(0, min(rows - 1, Int((xy.1 / max(1.0, hh)) * Double(rows))))
                    let midx = mcy * cols + mcx
                    if midx >= 0 && midx < mainRiverCells.count { mainRiverCells[midx] = true }
                    if let prev = current.last {
                        if hypot(xy.0 - prev.x, xy.1 - prev.y) > 1.3 { current.append((xy.0, xy.1, pt.t)) }
                    } else {
                        current.append((xy.0, xy.1, pt.t))
                    }
                } else {
                    if inFrame && !current.isEmpty {
                        let prev = current[current.count - 1]
                        let ex = prev.x + (rawXY.x - prev.x) * 0.42
                        let ey = prev.y + (rawXY.y - prev.y) * 0.42
                        current.append((ex, ey, pt.t))
                        if pt.t > 0.85 { endedInSea = true }
                    }
                    if current.count >= 2 { segments.append(current) }
                    current.removeAll(keepingCapacity: true)
                }
            }
            if current.count >= 2 { segments.append(current) }

            let tierScale: Double = river.tier >= 3 ? 1.24 : (river.tier == 2 ? 0.90 : 0.60)
            for (segIdx, seg) in segments.enumerated() {
                var rawXY = seg.map { ($0.x, $0.y) }
                // 两轮温和拉普拉斯松弛，保留河谷蜿蜒并消除吸附折角
                if rawXY.count >= 4 {
                    for _ in 0..<2 {
                        var relaxed = rawXY
                        for k in 1..<(rawXY.count - 1) {
                            relaxed[k] = (
                                rawXY[k - 1].0 * 0.22 + rawXY[k].0 * 0.56 + rawXY[k + 1].0 * 0.22,
                                rawXY[k - 1].1 * 0.22 + rawXY[k].1 * 0.56 + rawXY[k + 1].1 * 0.22
                            )
                        }
                        rawXY = relaxed
                    }
                }
                let smooth = CreationMap.riverPath(rawXY)
                let tStart = seg.first?.t ?? 0.0
                let tEnd = seg.last?.t ?? 1.0
                appendScaledRiverRibbon(smooth, tStart: tStart, tEnd: tEnd, widthScale: tierScale * regionWidthScale, into: &out)

                // Tier-3 大江入海口三角洲分汊
                if river.tier >= 3 && endedInSea && segIdx == segments.count - 1 && smooth.count >= 10 && region != .world {
                    let split = smooth[smooth.count - 8]
                    let mouth = smooth[smooth.count - 1]
                    let dx = mouth.0 - split.0, dy = mouth.1 - split.1
                    let dLen = hypot(dx, dy)
                    if dLen > 3.0 {
                        let nx = -dy / dLen, ny = dx / dLen
                        let spread = min(8.5, max(3.2, dLen * 0.36))
                        for side in [-1.0, 1.0] {
                            let mid = ((split.0 + mouth.0) * 0.5 + nx * spread * 0.62 * side,
                                       (split.1 + mouth.1) * 0.5 + ny * spread * 0.62 * side)
                            let tip = (mouth.0 + nx * spread * side, mouth.1 + ny * spread * side)
                            let arm = CreationMap.riverPath([split, mid, tip])
                            appendScaledRiverRibbon(arm, tStart: 0.55, tEnd: 0.95, widthScale: 0.52 * regionWidthScale, into: &out)
                        }
                    }
                }
            }
        }

        // v38.7.6：从真实高山分水岭沿 DEM 最陡下坡自动生长树状天然支流，精准汇入真实大江干流（彻底告别孤零零手绘线条！）
        if region != .world {
            appendHydrologicalTributaries(
                elevations: h, graph: g, cols: cols, rows: rows,
                mainRiverCells: mainRiverCells,
                minX: minX, maxX: maxX, minY: minY, maxY: maxY,
                widthScale: regionWidthScale * 0.44,
                into: &out
            )
        }
        return out
    }

    /// 将真实内陆湖泊栅格化为多瓣有机水体环带（严格按 6 顶点 × 2 坐标 = 12 浮点对齐）。
    private static func appendRealLakes(
        region: HistoricalRegion,
        width w: Double,
        height hh: Double,
        minX: Double,
        maxX: Double,
        minY: Double,
        maxY: Double,
        isLandAt: (Double, Double) -> Bool,
        minRadiusDeg: Double = 0.0,
        into out: inout [Float]
    ) {
        let segs = 18
        for lake in realLakes {
            guard max(lake.radiusLon, lake.radiusLat) >= minRadiusDeg else { continue }
            guard lake.lon >= region.playWest && lake.lon <= region.playEast && lake.lat >= region.playSouth && lake.lat <= region.playNorth else { continue }
            let c = HistoricalBasemaps.project(lon: lake.lon, lat: lake.lat, region: region, width: w, height: hh)
            guard c.x >= minX && c.x <= maxX && c.y >= minY && c.y <= maxY && isLandAt(c.x, c.y) else { continue }
            let ex = HistoricalBasemaps.project(lon: lake.lon + lake.radiusLon, lat: lake.lat, region: region, width: w, height: hh)
            let ey = HistoricalBasemaps.project(lon: lake.lon, lat: lake.lat + lake.radiusLat, region: region, width: w, height: hh)
            let rx = max(1.8, min(w * 0.045, abs(ex.x - c.x)))
            let ry = max(1.5, min(hh * 0.045, abs(ey.y - c.y)))
            guard rx >= 2.0 || ry >= 2.0 else { continue }
            let swapped = ry > rx
            let major = swapped ? ry : rx
            let minor = swapped ? rx : ry
            let rad = (swapped ? lake.angleDeg + 90.0 : lake.angleDeg) * Double.pi / 180.0
            let cs = cos(rad), sn = sin(rad)
            var hSeed: UInt64 = 1469598103934665603
            for b in lake.name.utf8 { hSeed = (hSeed ^ UInt64(b)) &* 1099511628211 }
            let p1 = Double(hSeed & 0xFF) / 255.0 * Double.pi * 2.0
            let p2 = Double((hSeed >> 8) & 0xFF) / 255.0 * Double.pi * 2.0
            let p3 = Double((hSeed >> 16) & 0xFF) / 255.0 * Double.pi * 2.0

            var leftPts = [(Double, Double)]()
            var rightPts = [(Double, Double)]()
            leftPts.reserveCapacity(segs + 1)
            rightPts.reserveCapacity(segs + 1)
            // 沿湖泊长轴由一端扫向另一端生成左岸/右岸河带 quad：
            // 保证 stylizedRiverMesh 的 across=0 落在深水湖心、across=±1 落在柔和羽化湖岸，且两端自然收尖无甜甜圈空心！
            for k in 0...segs {
                let frac = Double(k) / Double(segs) // 0...1
                let theta = frac * Double.pi        // 0...pi
                let axial = -cos(theta) * major     // -major...+major
                let env = sin(theta)                // 0 at tips, 1 at belly
                let lobeL = 1.0 + 0.22 * sin(theta * 2.0 + p1) + 0.13 * cos(theta * 3.0 + p2) + 0.06 * sin(theta * 5.0 + p3)
                let lobeR = 1.0 + 0.22 * cos(theta * 2.0 + p2) + 0.13 * sin(theta * 3.0 + p3) + 0.06 * cos(theta * 5.0 + p1)
                let halfL = max(0.08, minor * env * max(0.45, lobeL) * 0.78)
                let halfR = max(0.08, minor * env * max(0.45, lobeR) * 0.78)
                let camber = sin(theta * 1.5 + p1) * minor * 0.14 * env
                let lx = axial, ly = camber + halfL
                let rxp = axial, ryp = camber - halfR
                leftPts.append((c.x + lx * cs - ly * sn, c.y + lx * sn + ly * cs))
                rightPts.append((c.x + rxp * cs - ryp * sn, c.y + rxp * sn + ryp * cs))
            }
            for k in 0..<segs {
                for p in [leftPts[k], rightPts[k], leftPts[k + 1], rightPts[k], rightPts[k + 1], leftPts[k + 1]] {
                    out.append(Float(p.0))
                    out.append(Float(p.1))
                }
            }
        }
    }

    /// 基于真实 DEM 最陡下坡汇流自动提取次级树状山溪支流（仅保留汇入真实干流或海岸的高流量清晰支流，上限 42 条）。
    private static func appendHydrologicalTributaries(
        elevations h: [Int],
        graph g: TerrainGraph,
        cols: Int,
        rows: Int,
        mainRiverCells: [Bool],
        minX: Double,
        maxX: Double,
        minY: Double,
        maxY: Double,
        widthScale: Double,
        into out: inout [Float]
    ) {
        let n = min(h.count, g.points.count)
        guard n > 100 else { return }
        // 1. D8 / Voronoi 邻接最陡下坡流向
        var flowTo = [Int](repeating: -1, count: n)
        for c in 0..<n where h[c] >= 22 && !mainRiverCells[c] && c < g.neighbors.count {
            let hc = h[c]
            var bestNb = -1
            var bestDrop = 0
            for nb in g.neighbors[c] where nb >= 0 && nb < n {
                if mainRiverCells[nb] && h[nb] <= hc + 1 {
                    bestNb = nb
                    bestDrop = max(bestDrop, 1000)
                    break
                }
                let drop = hc - h[nb]
                if drop > bestDrop {
                    bestDrop = drop
                    bestNb = nb
                }
            }
            flowTo[c] = bestNb
        }

        // 2. 按高程降序累计汇水面积
        var buckets = [[Int]](repeating: [], count: 101)
        for c in 0..<n where h[c] >= 22 {
            buckets[min(100, max(0, h[c]))].append(c)
        }
        var acc = [Int](repeating: 1, count: n)
        for elev in stride(from: 100, through: 22, by: -1) {
            for c in buckets[elev] {
                let dst = flowTo[c]
                if dst >= 0 && dst < n {
                    acc[dst] = min(10_000, acc[dst] + acc[c])
                }
            }
        }

        // 3. 选取汇入真实干流的高流量支流出口，逆流追溯主溪脊线
        let minAcc = max(8, n / 1900)
        var candidates = [(mouth: Int, target: Int, flow: Int)]()
        for c in 0..<n where !mainRiverCells[c] && h[c] >= 22 && acc[c] >= minAcc {
            let dst = flowTo[c]
            if dst >= 0 && dst < n && mainRiverCells[dst] {
                let pt = g.points[c]
                if pt.0 >= minX && pt.0 <= maxX && pt.1 >= minY && pt.1 <= maxY {
                    candidates.append((c, dst, acc[c]))
                }
            }
        }
        candidates.sort { a, b in a.flow == b.flow ? a.mouth < b.mouth : a.flow > b.flow }

        var usedCell = [Bool](repeating: false, count: n)
        var emitted = 0
        let maxTributaries = min(44, max(20, (cols + rows) / 7))
        for cand in candidates {
            if emitted >= maxTributaries { break }
            if usedCell[cand.mouth] { continue }
            // 确保相邻支流汇口保持疏朗间距，避免糊成一团
            var tooClose = false
            if cand.mouth < g.neighbors.count {
                for nb in g.neighbors[cand.mouth] where nb >= 0 && nb < n && usedCell[nb] {
                    tooClose = true; break
                }
            }
            if tooClose { continue }

            var revChain = [cand.target, cand.mouth]
            var cur = cand.mouth
            var guardSteps = 0
            while guardSteps < 20 {
                guardSteps += 1
                var bestUp = -1
                var bestFlow = 2
                if cur < g.neighbors.count {
                    for nb in g.neighbors[cur] where nb >= 0 && nb < n && !usedCell[nb] && !mainRiverCells[nb] {
                        if flowTo[nb] == cur && acc[nb] > bestFlow {
                            bestFlow = acc[nb]
                            bestUp = nb
                        }
                    }
                }
                if bestUp < 0 { break }
                revChain.append(bestUp)
                cur = bestUp
            }
            guard revChain.count >= 5 else { continue }
            revChain.reverse()
            var pts = [(Double, Double)]()
            pts.reserveCapacity(revChain.count)
            var ok = true
            for cid in revChain {
                let p = g.points[cid]
                if p.0 < minX || p.0 > maxX || p.1 < minY || p.1 > maxY { ok = false; break }
                pts.append(p)
            }
            guard ok else { continue }
            for cid in revChain { usedCell[cid] = true }
            let smooth = CreationMap.riverPath(pts)
            let flowBoost = min(1.22, 0.72 + log2(Double(max(2, cand.flow))) * 0.08)
            appendScaledRiverRibbon(smooth, tStart: 0.0, tEnd: 0.68, widthScale: widthScale * flowBoost, into: &out)
            emitted += 1
        }
    }

    private static func appendScaledRiverRibbon(_ path: [(Double, Double)], tStart: Double, tEnd: Double, widthScale: Double, into out: inout [Float]) {
        let n = path.count
        guard n >= 2 else { return }
        let baseWidth = (Native.fr(0.125) / CreationMap.worldPerMap) * widthScale
        var segNormals = [(Double, Double)]()
        segNormals.reserveCapacity(n - 1)
        for i in 0..<(n - 1) {
            let dx = path[i + 1].0 - path[i].0
            let dy = path[i + 1].1 - path[i].1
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
                let dot = max(0.48, abs(ux * nNext.0 + uy * nNext.1))
                miterMult = min(1.45, 1.0 / dot)
            }
            let localFrac = Double(i) / Double(max(1, n - 1))
            let progress = max(0.0, min(1.0, tStart + (tEnd - tStart) * localFrac))
            // v16.0.0 真实水文渐宽曲线：0.16 纤细发源溪流 → 顺滑幂律汇聚 → 入海口优雅喇叭微张
            let estuaryFlare = progress > 0.86 ? pow((progress - 0.86) / 0.14, 1.6) * 0.34 : 0.0
            let thickness = (0.16 + pow(progress, 0.72) * 1.18 + estuaryFlare) * 1.32
            let r = thickness * baseWidth * 0.5 * miterMult
            left.append((path[i].0 + ux * r, path[i].1 + uy * r))
            right.append((path[i].0 - ux * r, path[i].1 - uy * r))
        }
        for i in 0..<(n - 1) {
            for p in [left[i], right[i], left[i + 1], right[i], right[i + 1], left[i + 1]] {
                out.append(Float(p.0))
                out.append(Float(p.1))
            }
        }
    }

    /// 识别每个被真实大河（tier >= 2）流经或作为防线的历史州郡，用于赋能大河渡口防御（如长江/莱茵/第聂伯/维斯瓦天堑）。
    public static func riverProvinces(
        region: HistoricalRegion,
        provinces: [JS],
        scale: Double,
        width: Double,
        height: Double
    ) -> [String: String] {
        guard region != .custom, !provinces.isEmpty else { return [:] }
        // 抽取穿过本战区的重要河流（tier >= 2）的画布折线
        var projectedRivers = [(name: String, pts: [(Double, Double)])]()
        for river in realRivers where river.tier >= 2 {
            var pts = [(Double, Double)]()
            for pt in river.points {
                if pt.lon >= region.playWest - 2 && pt.lon <= region.playEast + 2 &&
                   pt.lat >= region.playSouth - 2 && pt.lat <= region.playNorth + 2 {
                    let xy = HistoricalBasemaps.project(lon: pt.lon, lat: pt.lat, region: region, width: width, height: height)
                    pts.append((xy.x * scale, xy.y * scale))
                }
            }
            if pts.count >= 2 {
                projectedRivers.append((river.name, pts))
            }
        }
        guard !projectedRivers.isEmpty else { return [:] }

        // 州郡中心到大河折线的距离阈值（游戏坐标 0...1000，局部精图约 24，全球约 14）
        let threshold = (region == .world) ? 14.0 : 25.0
        let thrSq = threshold * threshold
        var out = [String: String]()
        for p in provinces {
            let pid = p.id.asString
            let cx = p.center.x.asNumber
            let cy = p.center.y.asNumber
            var bestName: String? = nil
            var bestD2 = thrSq
            for r in projectedRivers {
                for i in 0..<(r.pts.count - 1) {
                    let a = r.pts[i], b = r.pts[i + 1]
                    let dx = b.0 - a.0, dy = b.1 - a.1
                    let len2 = dx * dx + dy * dy
                    let t = len2 > 1e-6 ? max(0.0, min(1.0, ((cx - a.0) * dx + (cy - a.1) * dy) / len2)) : 0.0
                    let px = a.0 + dx * t, py = a.1 + dy * t
                    let d2 = (cx - px) * (cx - px) + (cy - py) * (cy - py)
                    if d2 < bestD2 {
                        bestD2 = d2
                        bestName = r.name
                    }
                }
            }
            if let name = bestName {
                out[pid] = name
            }
        }
        return out
    }

    /// 校验某网格点是否毗邻真实大河（供 `CreationMap.biomes` 为冲积平原增加真实水源湿度，如尼罗河谷、两河、长江中下游）。
    public static func riverNearMask(
        region: HistoricalRegion,
        points: [(Double, Double)],
        width: Double,
        height: Double
    ) -> [Bool] {
        var mask = [Bool](repeating: false, count: points.count)
        guard region != .custom, !points.isEmpty else { return mask }
        var segs = [(Double, Double, Double, Double)]()
        for river in realRivers where river.tier >= 2 {
            var prev: (Double, Double)? = nil
            for pt in river.points {
                if pt.lon >= region.playWest - 2 && pt.lon <= region.playEast + 2 &&
                   pt.lat >= region.playSouth - 2 && pt.lat <= region.playNorth + 2 {
                    let xy = HistoricalBasemaps.project(lon: pt.lon, lat: pt.lat, region: region, width: width, height: height)
                    if let p = prev { segs.append((p.0, p.1, xy.x, xy.y)) }
                    prev = xy
                } else {
                    prev = nil
                }
            }
        }
        guard !segs.isEmpty else { return mask }
        let radius = max(width, height) * (region == .world ? 0.008 : 0.015)
        let r2 = radius * radius
        for i in points.indices {
            let px = points[i].0, py = points[i].1
            for s in segs {
                let minX = min(s.0, s.2) - radius, maxX = max(s.0, s.2) + radius
                let minY = min(s.1, s.3) - radius, maxY = max(s.1, s.3) + radius
                if px < minX || px > maxX || py < minY || py > maxY { continue }
                let dx = s.2 - s.0, dy = s.3 - s.1
                let len2 = dx * dx + dy * dy
                let t = len2 > 1e-6 ? max(0.0, min(1.0, ((px - s.0) * dx + (py - s.1) * dy) / len2)) : 0.0
                let ex = px - (s.0 + dx * t), ey = py - (s.1 + dy * t)
                if ex * ex + ey * ey <= r2 {
                    mask[i] = true
                    break
                }
            }
        }
        return mask
    }
}
