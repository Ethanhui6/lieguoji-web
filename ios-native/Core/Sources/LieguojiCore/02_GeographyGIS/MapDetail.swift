import Foundation

/// 舆图细节: what an old chart carries beyond the land and sea: waterlines along the coast, a sand edge, wave
/// marks, a compass rose and scale bar; and, close up, grass, dunes, hills, ploughed fields and the roads between cities.
extension MapLayers {
    private static func hash(_ i: Int) -> UInt32 { UInt32(truncatingIfNeeded: i &* 2654435761) >> 16 }

    /// The coast as segments. A preview map has no smoothed coast yet: its cell edges stand in.
    private static func coastLines(_ map: WorldMap) -> [Float] {
        if !map.coast.isEmpty { return map.coast }
        var out = [Float]()
        for e in map.edges where e.a >= 0 && e.b >= 0 && map.isLand(Int(e.a)) != map.isLand(Int(e.b)) { out += [e.x1, e.y1, e.x2, e.y2] }
        return out
    }
    /// 勾勒海岸: the shore as one ink line, drawn while the land is still blank paper (开卷).
    public static func coastInk(_ map: WorldMap) -> ColoredMesh {
        var m = ColoredMesh()
        let ink = RGB(hex: 0x2E2518), coast = coastLines(map)
        for i in stride(from: 0, to: coast.count - 3, by: 4) {
            m.segment(coast[i], coast[i + 1], coast[i + 2], coast[i + 3], width: 1.5, ink, alpha: 0.6)
        }
        return m
    }

    /// Cells that touch the other element (land next to sea, sea next to land).
    private static func shoreCells(_ map: WorldMap) -> [Bool] {
        var shore = [Bool](repeating: false, count: map.cellCount)
        for e in map.edges where e.a >= 0 && e.b >= 0 {
            let a = Int(e.a), b = Int(e.b)
            if map.isLand(a) != map.isLand(b) { shore[a] = true; shore[b] = true }
        }
        return shore
    }

    /// 海面纹理每个像素只着色一次。以落在真实海陆分界上的最近点为准，
    /// 两岸靠近的海峡不会把两条不同的描边叠出亮楔。两通道分别存白沫、浅水。
    public static func waterlines(_ map: WorldMap) -> [UInt8] {
        let w = map.seaWidth, h = map.seaHeight
        guard w > 1, h > 1, map.width > 0, map.height > 0, map.width.isFinite, map.height.isFinite,
              map.seaRGBA.count == w * h * 4 else { return [] }
        let unitX = map.width / Float(w), unitY = map.height / Float(h)
        let reach: Float = 7.6
        let reach2 = reach * reach
        var nearest = [Float](repeating: reach2, count: w * h)
        var found = false
        for e in map.edges where e.a >= 0 && e.b >= 0 && e.a < map.cellCount && e.b < map.cellCount {
            guard map.isLand(Int(e.a)) != map.isLand(Int(e.b)) else { continue }
            let dx = e.x2 - e.x1, dy = e.y2 - e.y1
            let length2 = dx * dx + dy * dy
            guard length2.isFinite, length2 > 0, abs(e.x1) < map.width + reach, abs(e.y1) < map.height + reach else { continue }
            let x0 = Int(max(0, (min(e.x1, e.x2) - reach) / unitX))
            let y0 = Int(max(0, (min(e.y1, e.y2) - reach) / unitY))
            let x1 = Int(min(Float(w - 1), (max(e.x1, e.x2) + reach) / unitX))
            let y1 = Int(min(Float(h - 1), (max(e.y1, e.y2) + reach) / unitY))
            guard x0 <= x1, y0 <= y1 else { continue }
            found = true
            let inv = 1 / length2
            for y in y0...y1 {
                let vy = (Float(y) + 0.5) * unitY - e.y1
                for x in x0...x1 {
                    let vx = (Float(x) + 0.5) * unitX - e.x1
                    let f = max(0, min(1, (vx * dx + vy * dy) * inv))
                    let ux = vx - f * dx, uy = vy - f * dy
                    let index = y * w + x
                    nearest[index] = min(nearest[index], ux * ux + uy * uy)
                }
            }
        }
        guard found else { return [] }
        var mask = [UInt8](repeating: 0, count: w * h * 2)
        for p in nearest.indices where nearest[p] < reach2 {
            let distance = nearest[p].squareRoot()
            let surf = max(0, 1 - distance / 3.4)
            let shoal = 1 - distance / reach
            mask[p * 2] = UInt8(96 * surf * surf)
            mask[p * 2 + 1] = UInt8(76 * shoal * shoal * (3 - 2 * shoal))
        }
        return mask
    }
    /// Lays the waterlines on the sea once it has its colours (a preset's recolouring keeps only depth).
    public static func applyWaterlines(_ mask: [UInt8], to rgba: inout [UInt8]) {
        guard mask.count * 2 == rgba.count else { return }
        for p in 0..<(mask.count / 2) where mask[p * 2] != 0 || mask[p * 2 + 1] != 0 {
            let light = Float(mask[p * 2]) / 255 * 0.56, shallow = Float(mask[p * 2 + 1]) / 255, i = p * 4
            func blend(_ v: UInt8, _ shelf: Float, _ line: Float) -> UInt8 {
                var c = Float(v)
                c += (shelf - c) * shallow
                c += (line - c) * light
                return UInt8(max(0, min(255, c)))
            }
            rgba[i] = blend(rgba[i], 146, 214)
            rgba[i + 1] = blend(rgba[i + 1], 198, 232)
            rgba[i + 2] = blend(rgba[i + 2], 204, 229)
        }
    }

    /// 水墨晕染: the sea is not one flat wash. Three octaves of smooth noise make it a little lighter and
    /// darker in slow patches, as a brush leaves it, whatever the sea's colours (cold or warm preset).
    /// At most ±`depth` of each channel; the same for the same size, so a recoloured sea keeps its wash.
    public static func applySeaWash(width w: Int, height h: Int, to rgba: inout [UInt8], depth: Float = 0.068) {
        guard w > 1, h > 1, rgba.count == w * h * 4 else { return }
        func lattice(_ x: Int, _ y: Int, _ salt: Int) -> Float { Float(hash(x &* 73856093 ^ y &* 19349663 ^ salt &* 83492791) & 0xFFF) / Float(0xFFF) }
        func noise(_ x: Float, _ y: Float, _ salt: Int) -> Float {
            let x0 = Int(floor(x)), y0 = Int(floor(y)), fx = x - Float(x0), fy = y - Float(y0)
            let u = fx * fx * (3 - 2 * fx), v = fy * fy * (3 - 2 * fy)
            let a = lattice(x0, y0, salt), b = lattice(x0 + 1, y0, salt), c = lattice(x0, y0 + 1, salt), d = lattice(x0 + 1, y0 + 1, salt)
            return a + (b - a) * u + (c - a) * v + (a - b - c + d) * u * v
        }
        // The patches are sized against the texture's short side, so a map of any size is washed alike.
        // 四频水墨海晕 + 细密宣纸海图颗粒，拉近海面更富古图质感。
        let unit = Float(min(w, h))
        for y in 0..<h {
            for x in 0..<w {
                let px = Float(x) / unit, py = Float(y) / unit
                let n = noise(px * 4.5, py * 4.5, 1) * 0.46
                    + noise(px * 12, py * 12, 2) * 0.28
                    + noise(px * 30, py * 30, 3) * 0.16
                    + noise(px * 72, py * 72, 4) * 0.10
                let k = 1 + (n - 0.5) * 2 * depth, i = (y * w + x) * 4
                rgba[i] = UInt8(max(0, min(255, Float(rgba[i]) * k)))
                rgba[i + 1] = UInt8(max(0, min(255, Float(rgba[i + 1]) * k)))
                rgba[i + 2] = UInt8(max(0, min(255, Float(rgba[i + 2]) * (k + 0.008))))
            }
        }
    }

    /// 识别封闭内陆湖泊：从地图四边水格 BFS 泛洪标记外海，其余被陆地环抱的水格即真实内陆湖泊。
    private static func inlandLakeCells(_ map: WorldMap) -> [Bool] {
        let n = map.cellCount
        guard n > 0 else { return [] }
        var adj = [[Int]](repeating: [], count: n)
        for e in map.edges where e.a >= 0 && e.b >= 0 {
            let a = Int(e.a), b = Int(e.b)
            if a < n && b < n && !map.isLand(a) && !map.isLand(b) {
                adj[a].append(b); adj[b].append(a)
            }
        }
        var ocean = [Bool](repeating: false, count: n)
        var q = [Int](), head = 0
        let pad: Float = 18
        for c in 0..<n where !map.isLand(c) {
            let x = map.sites[c * 2], y = map.sites[c * 2 + 1]
            if x <= pad || y <= pad || x >= map.width - pad || y >= map.height - pad {
                ocean[c] = true; q.append(c)
            }
        }
        while head < q.count {
            let cur = q[head]; head += 1
            for nb in adj[cur] where !ocean[nb] { ocean[nb] = true; q.append(nb) }
        }
        var lakes = [Bool](repeating: false, count: n)
        for c in 0..<n where !map.isLand(c) && !ocean[c] { lakes[c] = true }
        return lakes
    }

    /// 浅水和浪沫已写入海面纹理，岸线用同一格网边单独勾墨。
    /// 此层只保留内陆湖水色和图面细节，不再二次平滑海岸或叠多条透明带。
    public static func ornaments(_ map: WorldMap) -> ColoredMesh {
        var m = ColoredMesh()
        let lakeShallow = RGB(hex: 0x7EB9B6)
        // 湖岸由同一套轮廓处理，湖区另外保留淡水色。
        let lakes = inlandLakeCells(map)
        for c in 0..<map.cellCount where lakes[c] {
            let s0 = Int(map.offsets[c]), s1 = Int(map.offsets[c + 1])
            if s1 - s0 >= 3 {
                var poly = [Float]()
                poly.reserveCapacity((s1 - s0) * 2)
                for v in s0..<s1 { poly.append(map.vertices[v * 2]); poly.append(map.vertices[v * 2 + 1]) }
                m.fill(poly, lakeShallow, alpha: 0.42)
            }
        }
        // 远洋古典手绘海图细浪簇（稀疏点缀于开阔深海，赋予宋画海图清雅手工气息）
        let shore = shoreCells(map)
        let waveInk = RGB(hex: 0x1E4554)
        let waveHighlight = RGB(hex: 0xCBE2E6)
        for c in 0..<map.cellCount where !map.isLand(c) && !lakes[c] && !shore[c] && (hash(c &* 73 &+ 19) % 29 == 0) {
            let x = map.sites[c * 2], y = map.sites[c * 2 + 1]
            guard x > 45 && x < map.width - 45 && y > 45 && y < map.height - 45 else { continue }
            let wSpan: Float = 5.4
            let hLift: Float = 1.65
            let crest: [Float] = [
                x - wSpan, y + 0.6,
                x - wSpan * 0.5, y - hLift * 0.55,
                x, y + 0.45,
                x + wSpan * 0.5, y - hLift * 0.65,
                x + wSpan, y + 0.55
            ]
            m.smoothPolyline(crest, width: 0.72, waveInk, alpha: 0.24)
            let echo: [Float] = [
                x - wSpan * 0.65, y + 2.4,
                x, y + 1.55,
                x + wSpan * 0.65, y + 2.4
            ]
            m.smoothPolyline(echo, width: 0.55, waveHighlight, alpha: 0.20)
        }

        // 古舆图十六方位鎏金航海罗盘与淡墨方位射线（自动择取最开阔海域内缩置放，绝不被卷轴边框裁切）
        let padX = max(115, map.width * 0.085), padY = max(105, map.height * 0.125)
        let candidates: [(Float, Float)] = [
            (padX, map.height - padY),
            (map.width - padX, map.height - padY),
            (padX, padY),
            (map.width - padX, padY),
        ]
        var bestCorner = candidates[0], bestWater = -1
        for pt in candidates {
            var waterScore = 0
            for c in 0..<map.cellCount where !map.isLand(c) && !lakes[c] {
                let dx = map.sites[c * 2] - pt.0, dy = map.sites[c * 2 + 1] - pt.1
                if dx * dx + dy * dy < 95 * 95 { waterScore += 1 }
            }
            if waterScore > bestWater { bestWater = waterScore; bestCorner = pt }
        }
        if bestWater >= 8 {
            let cx = bestCorner.0, cy = bestCorner.1
            let rOuter: Float = min(map.width, map.height) * 0.036
            let rInner: Float = rOuter * 0.78
            let roseInk = RGB(hex: 0x2B2117)
            let roseGold = RGB(hex: 0xC69A4A)
            let roseCrimson = RGB(hex: 0xA83226)
            let rhumb = RGB(hex: 0x243F4D)

            // 八向远洋极细航海方位线
            for k in 0..<8 {
                let ang = Float(k) * .pi / 4
                let rLen = min(map.width, map.height) * 0.18
                let ex = max(24, min(map.width - 24, cx + cos(ang) * rLen))
                let ey = max(24, min(map.height - 24, cy + sin(ang) * rLen))
                m.segment(cx + cos(ang) * rOuter * 1.15, cy + sin(ang) * rOuter * 1.15, ex, ey, width: 0.52, rhumb, alpha: 0.16)
            }
            // 双重铜版罗盘外环
            func circleRing(_ rad: Float, _ w: Float, _ col: RGB, _ a: Float) {
                var ring = [Float]()
                for i in 0...32 {
                    let ang = Float(i) / 32 * 2 * .pi
                    ring.append(cx + cos(ang) * rad); ring.append(cy + sin(ang) * rad)
                }
                m.polyline(ring, width: w, col, alpha: a)
            }
            circleRing(rOuter, 1.05, roseInk, 0.42)
            circleRing(rInner, 0.72, roseGold, 0.56)
            // 十六向副星芒 + 四向主星芒（正北朱砂指针）
            for k in 0..<8 {
                let ang = Float(k) * .pi / 4 + .pi / 8
                let tipX = cx + cos(ang) * rInner * 0.92, tipY = cy + sin(ang) * rInner * 0.92
                let sideA = ang - 0.16, sideB = ang + 0.16
                let baseR = rOuter * 0.18
                m.fill([cx, cy, cx + cos(sideA) * baseR, cy + sin(sideA) * baseR, tipX, tipY], roseGold, alpha: 0.45)
                m.fill([cx, cy, tipX, tipY, cx + cos(sideB) * baseR, cy + sin(sideB) * baseR], roseInk, alpha: 0.36)
            }
            for k in 0..<4 {
                let ang = Float(k) * .pi / 2 - .pi / 2 // 0 = 正北
                let tipX = cx + cos(ang) * rOuter * 1.24, tipY = cy + sin(ang) * rOuter * 1.24
                let sideA = ang - 0.24, sideB = ang + 0.24
                let baseR = rOuter * 0.26
                let primaryCol = (k == 0) ? roseCrimson : roseInk
                m.fill([cx, cy, cx + cos(sideA) * baseR, cy + sin(sideA) * baseR, tipX, tipY], primaryCol, alpha: k == 0 ? 0.82 : 0.58)
                m.fill([cx, cy, tipX, tipY, cx + cos(sideB) * baseR, cy + sin(sideB) * baseR], roseGold, alpha: 0.74)
            }
            m.disc(cx, cy, radius: rOuter * 0.13, roseInk, alpha: 0.65, sides: 12)
            m.disc(cx, cy, radius: rOuter * 0.07, roseGold, alpha: 0.90, sides: 10)
        }
        return m
    }

    /// Close up & standard play: delicate curved imperial post-roads (`驿道`), river-mouth deltas (`河口沙洲`),
    /// highland contour hachures (`山脊刻纹`), woodland ink clusters (`林野点苔`), dunes (`大漠沙丘`) & steppe tufts (`草原微纹`).
    /// 全手绘舆图精细铜版笔触，远观清雅、近看丰富，绝不杂乱遮挡国界与城池。
    public static func fineDetail(_ map: WorldMap) -> ColoredMesh {
        var m = ColoredMesh()
        let road = RGB(hex: 0x5A4223)
        let milestone = RGB(hex: 0xA83226)
        let ridgeInk = RGB(hex: 0x4E3E2E)
        let ridgeSun = RGB(hex: 0xDFD0B2)
        let forestInk = RGB(hex: 0x35543B)
        let forestLit = RGB(hex: 0x52734E)
        let duneInk = RGB(hex: 0x9E7A4A)
        let grassInk = RGB(hex: 0x5A6F42)
        let deltaWater = RGB(hex: 0x5E9FAE)

        // 1. 山脊铜版双笔刻纹、林野点苔、大漠新月沙丘与草原微纹
        for c in 0..<map.cellCount where map.isLand(c) {
            let h = map.elevation[c]
            let x = map.sites[c * 2], y = map.sites[c * 2 + 1]
            let bio = c < map.biome.count ? Int(map.biome[c]) : 0
            let hsh = hash(c &* 17 &+ 3)

            if h >= 52 && (hsh % 2 == 0) {
                let tilt = Float(hash(c &* 29) % 100) / 100 * 0.55 - 0.27
                let span: Float = h >= 72 ? 4.8 : h >= 62 ? 3.8 : 2.9
                let lift: Float = h >= 72 ? 1.95 : h >= 62 ? 1.45 : 1.05
                let ridge: [Float] = [
                    x - span, y + lift * 0.55 + tilt,
                    x - span * 0.34, y - lift * 0.52,
                    x + span * 0.28, y - lift * 0.58,
                    x + span, y + lift * 0.62 - tilt
                ]
                m.smoothPolyline(ridge, width: h >= 72 ? 0.66 : 0.54, ridgeInk, alpha: h >= 72 ? 0.34 : 0.24)
                // 西北受光面淡金雪脊细笔
                if h >= 66 {
                    let sunArc: [Float] = [x - span * 0.72, y + lift * 0.15, x - span * 0.18, y - lift * 0.45, x + span * 0.22, y - lift * 0.32]
                    m.smoothPolyline(sunArc, width: 0.44, ridgeSun, alpha: 0.28)
                }
            } else if h >= 22 && h <= 50 && (bio == 5 || bio == 6 || bio == 7 || bio == 8 || bio == 9) && (hsh % 4 == 0) {
                // 林野点苔（双色水墨聚落树冠，清透不抢国界）
                m.disc(x, y, radius: 1.25, forestInk, alpha: 0.22, sides: 7)
                m.disc(x + 2.1, y + 0.75, radius: 1.02, forestLit, alpha: 0.20, sides: 7)
                m.disc(x - 1.5, y + 1.15, radius: 0.88, forestInk, alpha: 0.17, sides: 6)
            } else if h >= 21 && h <= 46 && (bio == 1 || bio == 2) && (hsh % 5 == 0) {
                // 大漠流沙新月纹
                let dSpan: Float = 3.6
                m.smoothPolyline([x - dSpan, y + 0.7, x, y - 0.65, x + dSpan, y + 0.55], width: 0.52, duneInk, alpha: 0.26)
            } else if h >= 22 && h <= 40 && (bio == 3 || bio == 4) && (hsh % 11 == 0) {
                // v39.1.0：沃野草原改用单笔柔弧淡墨点苔（彻底根除与官道虚线叠成“十十”错觉的僵硬短竖线）
                let gSpan: Float = 2.4
                m.smoothPolyline([x - gSpan, y + 0.35, x, y - 0.32, x + gSpan, y + 0.28], width: 0.36, grassInk, alpha: 0.13)
            }
        }

        // 2. 近岸低洼河口浅滩点纹（沿平缓入海口自然点缀清碧浅沙纹理）
        let shore = shoreCells(map)
        for c in 0..<map.cellCount where shore[c] && map.isLand(c) && map.elevation[c] <= 24 && (hash(c &* 53 &+ 11) % 4 == 0) {
            let x = map.sites[c * 2], y = map.sites[c * 2 + 1]
            m.disc(x, y, radius: 1.55, deltaWater, alpha: 0.22, sides: 8)
            m.disc(x + 2.2, y - 0.9, radius: 1.05, deltaWater, alpha: 0.18, sides: 6)
        }

        // 3. 官道驿路与中途驿站
        var firstCity = [Int: (Float, Float)]()
        for c in map.meta.cities where firstCity[c.province] == nil { firstCity[c.province] = (c.x, c.y) }
        var near = [Int: Set<Int>]()
        for e in map.edges where e.a >= 0 && e.b >= 0 && map.isLand(Int(e.a)) && map.isLand(Int(e.b)) {
            let a = Int(map.province[Int(e.a)]), b = Int(map.province[Int(e.b)])
            if a >= 0 && b >= 0 && a != b { near[a, default: []].insert(b); near[b, default: []].insert(a) }
        }
        var drawn = Set<Int64>()
        for (a, list) in near.sorted(by: { $0.key < $1.key }) {
            guard let pa = firstCity[a] else { continue }
            let candidates: [(Int, (Float, Float))] = list.compactMap { other -> (Int, (Float, Float))? in
                guard let p = firstCity[other] else { return nil }
                return (other, p)
            }
            func gap(_ p: (Float, Float)) -> Float { let x: Float = p.0 - pa.0, y: Float = p.1 - pa.1; return x * x + y * y }
            let nearest = candidates.sorted { (l: (Int, (Float, Float)), r: (Int, (Float, Float))) -> Bool in
                let dl: Float = gap(l.1), dr: Float = gap(r.1)
                return dl != dr ? dl < dr : l.0 < r.0
            }.prefix(2)
            for (b, pb) in nearest {
                let id = Int64(min(a, b)) << 32 | Int64(max(a, b))
                if !drawn.insert(id).inserted { continue }
                let dx: Float = pb.0 - pa.0, dy: Float = pb.1 - pa.1
                let len: Float = max(1, (dx * dx + dy * dy).squareRoot())
                let wobble: Float = Float(hash(a &* 31 &+ b) % 100) / 100 - 0.5
                let bend: Float = wobble * len * 0.22
                let mx: Float = (pa.0 + pb.0) / 2 - dy / len * bend
                let my: Float = (pa.1 + pb.1) / 2 + dx / len * bend
                let steps = max(6, Int(len / 5))
                func at(_ t: Float) -> (Float, Float) {
                    let u: Float = 1 - t, p0: Float = u * u, p1: Float = 2 * u * t, p2: Float = t * t
                    let x: Float = p0 * pa.0 + p1 * mx + p2 * pb.0
                    let y: Float = p0 * pa.1 + p1 * my + p2 * pb.1
                    return (x, y)
                }
                for k in stride(from: 1, to: steps - 1, by: 2) {
                    let p = at(Float(k) / Float(steps)), q = at(Float(k + 1) / Float(steps))
                    m.segment(p.0, p.1, q.0, q.1, width: 0.80, road, alpha: 0.62)
                }
                // 驿道中途朱点驿站标记（长驿道设驿）
                if steps >= 10 {
                    let mid = at(0.5)
                    m.disc(mid.0, mid.1, radius: 0.95, milestone, alpha: 0.72, sides: 8)
                }
            }
        }
        return m
    }
}
