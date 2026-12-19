import Foundation

/// The compact state the app's views read (src/native-bridge/engine.ts state()), from the Swift run.
extension NativeEngine {
    /// A receipt can outlive both its destination and its issuer. A change in
    /// the current objective never borrows an explanation from an older trip.
    static func liveOrderReason(_ row: JS, destination: String, retreat: Bool, tick: Int) -> String? {
        guard !destination.isEmpty else { return nil }
        guard let last = row.orderReceipts.asArray.last else {
            // Earlier saves predate receipts. Only an actual dated, matching
            // assignment may explain a march. Do not invent a withdrawal.
            guard !retreat, row.targetId.optionalString == destination,
                  let issued = row.issuedTick.safeOptionalInt, issued >= 0, issued <= tick,
                  let reason = row.reason.optionalString, !reason.isEmpty else { return nil }
            switch row.decision.optionalString {
            case "garrison", "attacking", "supporting", "guarding", "staging": return reason
            default: return nil
            }
        }
        guard last.targetId.optionalString == destination,
              last.action.optionalString == (retreat ? "retreat" : "move"),
              let issued = last.tick.safeOptionalInt, issued >= 0, issued <= tick,
              issued >= (row.issuedTick.safeOptionalInt ?? 0),
              let reason = last.reason.optionalString, !reason.isEmpty else { return nil }
        let source = last.source.optionalString
        if retreat {
            guard source == "retreat", row.targetId.optionalString == destination, row.issuedTick.safeOptionalInt == issued,
                  row.decision.optionalString == "returning" else { return nil }
        } else if source == "auto" {
            guard row.targetId.optionalString == destination, row.issuedTick.safeOptionalInt == issued else { return nil }
            switch row.decision.optionalString {
            case "garrison", "attacking", "supporting", "guarding", "staging", "marching", "returning": break
            default: return nil
            }
        } else if source != "coordination" {
            return nil
        }
        return reason
    }


    /// Only explain a rejected departure at the current shore. Reading a frame
    /// must never change the itinerary or reserve a different port.
    private static func blockedPortNote(_ r: JS, army: JS, travel: ArmyTravel, bridge: ForceBridge) -> String? {
        let g = bridge.graph
        guard ArmyOrders.blockedDeparture(r, army: army, travel: travel, bridge: bridge),
              let leg = g.segment(travel), let sea = Naval.sea,
              g.provinces.indices.contains(leg.a), g.faces.indices.contains(leg.b) else { return nil }
        let index = Int(g.provinces[leg.a])
        guard index >= 0, index < r.world.provinces.length else { return nil }
        let province = r.world.provinces[index], nation = army.fieldString("nationId")
        let pid = province.fieldString("id"), control = r.portControl.ports[pid]
        if !RunWindow.access(r, nation, province.fieldString("controller")) {
            return "受阻停步 · 当前岸段已无法通行，等待可用的出海路线"
        }
        if !sea.ports.contains(where: { $0.provinceId == pid }) {
            return "受阻停步 · 本州没有出发港，需从有港口的岸边登船"
        }
        let component = sea.component(Int(g.faces[leg.b]))
        guard component >= 0, sea.ports.contains(where: { $0.provinceId == pid && sea.component($0.node) == component }) else {
            return "受阻停步 · 本州港口不通往下一片海域，等待可用航路"
        }
        if control.isNull && r.portControl.ports.objectCount > 0 {
            return "受阻停步 · 本州港口暂不可用，留在岸上等候"
        }
        if let holder = control.occupierId.optionalString, !holder.isEmpty, !RunWindow.access(r, nation, holder) {
            return "受阻停步 · 出发港已被占领，留在岸上等候换港或收复"
        }
        if r.regimes.blockadedPorts[pid].isTruthy {
            return "受阻停步 · 出发港遭到封锁，等待换港或解封"
        }
        return "受阻停步 · 当前港口无法登船，留在岸上等候"
    }

    /// state-line fmsStateLineColor: AdjustColor(AdjustColor(colour, +0.1 s, −0.05 v), +0.2 s, −0.2 v).
    /// ColorUtils.AdjustColor (RGB → HSV, saturation + ds, value − dv, back), on 0…1 components.
    public static func adjustColor(_ c: (Double, Double, Double), _ ds: Double, _ dv: Double) -> (Double, Double, Double) {
        let (r, g, b) = c, mx = max(r, g, b), mn = min(r, g, b), d = mx - mn
        var h = 0.0
        if d > 0 { h = mx == r ? ((g - b) / d) / 6 : mx == g ? (2 + (b - r) / d) / 6 : (4 + (r - g) / d) / 6; if h < 0 { h += 1 } }
        let s = min(1, max(0, (mx > 0 ? d / mx : 0) + ds)), val = min(1, max(0, mx - dv))
        let sector = h.isFinite ? h * 6 : 0
        let i = ((Int(sector.rounded(.down)) % 6) + 6) % 6, f = sector - sector.rounded(.down)
        let p = val * (1 - s), q = val * (1 - s * f), t = val * (1 - s * (1 - f))
        return [(val, t, p), (q, val, p), (p, val, t), (p, q, val), (t, p, val), (val, p, q)][i]
    }
    private static let lineColorLock = NSLock()
    private static var lineColorCache = [String: String]()
    public static func stateLineColor(_ css: String) -> String {
        lineColorLock.lock()
        if let hit = lineColorCache[css] {
            lineColorLock.unlock()
            return hit
        }
        lineColorLock.unlock()
        let v = Int(css.dropFirst(), radix: 16) ?? 0x999999
        let c = Self.adjustColor(Self.adjustColor((Double(v >> 16 & 255) / 255, Double(v >> 8 & 255) / 255, Double(v & 255) / 255), 0.1, 0.05), 0.2, 0.2)
        let out = String(format: "#%02x%02x%02x", Int((c.0 * 255).rounded()), Int((c.1 * 255).rounded()), Int((c.2 * 255).rounded()))
        lineColorLock.lock()
        if lineColorCache.count > 2048 { lineColorCache.removeAll(keepingCapacity: true) }
        lineColorCache[css] = out
        lineColorLock.unlock()
        return out
    }
    /// original-labels47 stateLabelBoxes47 over the label grid of the statics (cell → land province).
    /// `owners`：每州所属分组（国家图为国家序号；文化、家族等视图为图例序号）。`name` 给出分组名用于估算字数；
    /// 不给时按国家序号取国名（序号越界则按空名）。以前视图分组直接拿去取国家数组，分组多于国家时越界闪退。
    func labels(_ owners: [Int], name: ((Int) -> String)? = nil) -> JS {
        // v14.0.0：支持 LGST v2 二进制 labelGrid（labelGridCache 已在 decodeCompactEnvelope 预填，即使 statics.labelGrid 剥离也零开销直接可用！）
        let cache: (cellsX: Int, points: [Double], cells: [Int])
        if let existing = labelGridCache {
            cache = existing
        } else {
            let grid = statics.labelGrid
            if grid.isNull { return .array() }
            let built = (grid.cellsX.asInt, grid.points.asArray.map(\.asNumber), grid.cells.asArray.map(\.asInt))
            labelGridCache = built
            cache = built
        }
        let fit = run.regimes.enabled.isTruthy
        var capitalPos = [Int: (Double, Double)]()
        if fit && name == nil {
            let sc = run.scale.asNumber
            let safeScale = sc.isFinite && sc > 1e-6 ? sc : 1.0
            var cityPosById = [String: (Double, Double)]()
            for c in run.world.cities.asArray {
                if let cid = c.id.optionalString, !c.position.isNull {
                    cityPosById[cid] = (c.position.x.asNumber / safeScale, c.position.y.asNumber / safeScale)
                }
            }
            for (i, nation) in run.world.nations.asArray.enumerated() {
                if let cid = nation.capitalId.optionalString, let pos = cityPosById[cid] {
                    capitalPos[i] = pos
                }
            }
        }
        let nationsRef = self.run.world.nations
        let resolveName: (Int) -> String = { k in
            name?(k) ?? (k >= 0 && k < nationsRef.length ? (nationsRef[k].name.optionalString ?? "") : "")
        }
        // v15.0.0：国家层增量国名框缓存——仅重算疆域/国名/都城发生变动的 1–2 个国家（单步 s.labels 25ms → < 0.8ms！）
        if name == nil {
            if nationLabelCache == nil || nationLabelCache!.fit != fit || nationLabelCache!.cellsCount != cache.cells.count {
                nationLabelCache = (fit, cache.cells.count, [:])
            }
            let nCells = cache.cells.count
            var cellHashes = [Int: UInt64]()
            var cellCounts = [Int: UInt64]()
            var order = [Int]()
            for c in 0..<nCells {
                let p = cache.cells[c]
                guard p >= 0 && p < owners.count else { continue }
                let k = owners[p]
                guard k >= 0 else { continue }
                if cellCounts[k] == nil { order.append(k) }
                cellCounts[k, default: 0] &+= 1
                let mixed = UInt64(c &+ 1) &* 0x9e3779b97f4a7c15
                cellHashes[k, default: 0xcbf29ce484222325] ^= mixed
            }
            var sigByGroup = [Int: UInt64](minimumCapacity: order.count)
            var dirtyGroups = Set<Int>()
            for k in order {
                var sig = (cellCounts[k] ?? 0) &* 0x100000001b3 ^ (cellHashes[k] ?? 0)
                for u in resolveName(k).utf8 { sig = (sig ^ UInt64(u)) &* 1099511628211 }
                if let cap = capitalPos[k] {
                    sig ^= UInt64(Int(cap.0.rounded())) &* 2654435761
                    sig ^= UInt64(Int(cap.1.rounded())) &* 40503
                }
                sigByGroup[k] = sig
                if nationLabelCache!.byGroup[k]?.sig != sig { dirtyGroups.insert(k) }
            }
            if !dirtyGroups.isEmpty {
                let fresh = Self.computeStateLabelBoxes(
                    cellsX: cache.cellsX,
                    points: cache.points,
                    cells: cache.cells,
                    owners: owners,
                    fit: fit,
                    nameOf: resolveName,
                    capitalPos: capitalPos,
                    onlyGroups: dirtyGroups
                ).asArray
                var groupedFresh = [Int: [JS]]()
                for b in fresh { groupedFresh[b.nation.asInt, default: []].append(b) }
                for k in dirtyGroups {
                    nationLabelCache!.byGroup[k] = (sigByGroup[k] ?? 0, groupedFresh[k] ?? [])
                }
            }
            // 移除已灭亡国家旧缓存
            if nationLabelCache!.byGroup.count > order.count + 16 {
                let liveSet = Set(order)
                nationLabelCache!.byGroup = nationLabelCache!.byGroup.filter { liveSet.contains($0.key) }
            }
            var merged = [JS]()
            merged.reserveCapacity(order.count)
            for k in order {
                if let boxes = nationLabelCache!.byGroup[k]?.boxes { merged.append(contentsOf: boxes) }
            }
            return .array(merged)
        }
        return Self.computeStateLabelBoxes(
            cellsX: cache.cellsX,
            points: cache.points,
            cells: cache.cells,
            owners: owners,
            fit: fit,
            nameOf: resolveName,
            capitalPos: capitalPos
        )
    }

    /// 供建世第 0 帧（`CreationMap.build`）与推演中疆域易主（`NativeEngine.labels`）共享的连通域 + 8 邻域不可达极点 + 15 点境内框 + HOI4/AoH3 二次贝塞尔曲线脊线解算器：
    /// 彻底根除建世首帧使用旧质心导致国名落入海中、漂移至邻国或隐藏低地/战国小国的问题！
    public static func computeStateLabelBoxes(
        cellsX: Int,
        points pts: [Double],
        cells: [Int],
        owners: [Int],
        fit: Bool,
        nameOf: (Int) -> String,
        capitalPos: [Int: (Double, Double)] = [:],
        onlyGroups: Set<Int>? = nil
    ) -> JS {
        let n = cells.count, unit = 1600.0 / 240.0
        guard n > 0, cellsX > 0, pts.count >= 2 * n else { return .array() }
        func group(_ c: Int) -> Int? {
            let p = cells[c]
            return p >= 0 && p < owners.count && owners[p] >= 0 ? owners[p] : nil
        }
        var order = [Int](), groups = [Int: [Int]]()
        for c in 0..<n {
            guard let k = group(c) else { continue }
            if let filter = onlyGroups, !filter.contains(k) { continue }
            if groups[k] == nil { order.append(k) }
            groups[k, default: []].append(c)
        }
        var singles = [Int: Int](); for o in owners { singles[o, default: 0] += 1 }
        var out = [JS]()
        var parts = [(Int, [Int])]()
        for k in order {
            guard let all = groups[k] else { continue }
            var seen = Set<Int>(), pieces = [[Int]]()
            for s in all where !seen.contains(s) {
                var piece = [Int](), stack = [s]
                seen.insert(s)
                while let c = stack.popLast() {
                    piece.append(c)
                    let x = c % cellsX
                    for d in [x > 0 ? c - 1 : -1, x < cellsX - 1 ? c + 1 : -1, c - cellsX, c + cellsX] where d >= 0 && d < n && !seen.contains(d) && group(d) == k {
                        seen.insert(d); stack.append(d)
                    }
                }
                pieces.append(piece.sorted())
            }
            let largest = pieces.map(\.count).max() ?? 0
            for piece in pieces where piece.count == largest || piece.count >= max(40, largest / 4) { parts.append((k, piece)) }
        }
        let rows = n / max(1, cellsX), x0 = pts[0], y0 = pts[1]
        let dx = cellsX > 1 ? (pts[2 * (cellsX - 1)] - x0) / Double(cellsX - 1) : unit, dy = rows > 1 ? (pts[2 * (n - cellsX) + 1] - y0) / Double(rows - 1) : unit
        var depth = [Int32](repeating: -1, count: fit ? n : 0)
        func cell(_ x: Double, _ y: Double) -> Int? {
            let row = Int(((y - y0) / dy).rounded()), column = Int(((x - x0) / dx).rounded())
            return row >= 0 && row < rows && column >= 0 && column < cellsX ? row * cellsX + column : nil
        }
        func neighbour(_ c: Int, _ i: Int) -> Int {
            switch i {
            case 0: return c % cellsX > 0 ? c - 1 : -1
            case 1: return c % cellsX < cellsX - 1 ? c + 1 : -1
            case 2: return c - cellsX
            default: return c + cellsX < n ? c + cellsX : -1
            }
        }
        for (k, list) in parts {
            // 网页对照模式保留原过滤；App 规则下哪怕单州小国、海岛国也始终生成国名框，避免国名消失。
            if !fit && singles[k] == 1 && list.count < 30 { continue }
            guard !list.isEmpty else { continue }
            var cx = 0.0, cy = 0.0; for c in list { cx += pts[2 * c]; cy += pts[2 * c + 1] }; cx /= Double(list.count); cy /= Double(list.count)
            var pole = list[0], best = Double.infinity
            for c in list { let d = pow(pts[2 * c] - cx, 2) + pow(pts[2 * c + 1] - cy, 2); if d < best { best = d; pole = c } }
            var start = pole, end = pole
            while start % cellsX > 0 && group(start - 1) == k { start -= 1 }
            while (end + 1) % cellsX > 0 && end + 1 < n && group(end + 1) == k { end += 1 }
            var sxx = 0.0, syy = 0.0, sxy = 0.0
            for c in list { let dx = pts[2 * c] - cx, dy = pts[2 * c + 1] - cy; sxx += dx * dx; syy += dy * dy; sxy += dx * dy }
            var theta = 0.5 * atan2(2 * sxy, sxx - syy)
            if theta > .pi / 2 { theta -= .pi } else if theta < -.pi / 2 { theta += .pi }
            theta = max(-0.61, min(0.61, theta))
            let ux = cos(theta), uy = sin(theta)
            let along = list.map { (pts[2 * $0] - cx) * ux + (pts[2 * $0 + 1] - cy) * uy }.sorted()
            let lo = along[along.count / 10], hi = along[min(along.count - 1, along.count * 9 / 10)]
            let rowLength = abs(pts[2 * end] - pts[2 * start]) / unit
            let length = max(rowLength, (hi - lo) / unit), width = length * 0.6, height = max(width / 3, 1.5)
            let scale = (Double(min(2400, max(500, list.count))) - 500) / 1900
            let o = JS.object()
            let mid = (lo + hi) / 2
            var labelX = cx + ux * mid, labelY = cy + uy * mid, labelAngle = theta, labelWidth = width, labelHeight = height, labelMin = 15.0
            if fit {
                // 8 邻域切角欧氏距离场（正交步长 2、斜向步长 3），精准求得不规则/斜向疆域的真实腹地不可达极点（Pole of Inaccessibility）
                for c in list { depth[c] = 1_000_000 }
                var buckets = [[Int]](repeating: [], count: 64)
                var maxBucket = 0
                for c in list {
                    var edge = false
                    for i in 0..<4 { let d = neighbour(c, i); if d < 0 || d >= n || group(d) != k { edge = true; break } }
                    if edge { depth[c] = 0; buckets[0].append(c) }
                }
                let diagOffsets: [(Int, Int, Int32)] = [(-1, 0, 2), (1, 0, 2), (0, -1, 2), (0, 1, 2), (-1, -1, 3), (1, -1, 3), (-1, 1, 3), (1, 1, 3)]
                var curDist = 0
                while curDist <= maxBucket {
                    let bIdx = curDist & 63
                    let wave = buckets[bIdx]
                    if !wave.isEmpty {
                        buckets[bIdx].removeAll(keepingCapacity: true)
                        for c in wave {
                            if Int(depth[c]) != curDist { continue }
                            let gx = c % cellsX, gy = c / cellsX
                            for (ox, oy, wCost) in diagOffsets {
                                let nx = gx + ox, ny = gy + oy
                                guard nx >= 0 && nx < cellsX && ny >= 0 && ny < rows else { continue }
                                let d = ny * cellsX + nx
                                guard group(d) == k else { continue }
                                let nd = depth[c] + wCost
                                if nd < depth[d] {
                                    depth[d] = nd
                                    let ndi = Int(nd)
                                    buckets[ndi & 63].append(d)
                                    if ndi > maxBucket { maxBucket = ndi }
                                }
                            }
                        }
                    }
                    curDist += 1
                }
                var deepestDepth: Int32 = 0
                for c in list where depth[c] > deepestDepth { deepestDepth = depth[c] }
                let inner = list.filter { depth[$0] * 100 >= deepestDepth * 58 }.sorted { depth[$0] != depth[$1] ? depth[$0] > depth[$1] : $0 < $1 }
                var places = [Int]()
                var picked = Set<Int>()
                func addPlace(_ c: Int) { if picked.insert(c).inserted { places.append(c) } }
                if let first = inner.first { addPlace(first) }
                if !inner.isEmpty {
                    var nearCenter = inner[0], nearDist = Double.infinity
                    var quadBest = [Int](repeating: -1, count: 4)
                    for c in inner {
                        let px = pts[2 * c], py = pts[2 * c + 1]
                        let d2 = (px - cx) * (px - cx) + (py - cy) * (py - cy)
                        if d2 < nearDist { nearDist = d2; nearCenter = c }
                        let q = (px >= cx ? 1 : 0) + (py >= cy ? 2 : 0)
                        if quadBest[q] < 0 { quadBest[q] = c }
                    }
                    addPlace(nearCenter)
                    for q in quadBest where q >= 0 { addPlace(q) }
                    // v14.0.0：确定性均匀采点（消除 inner.count / 14 离散阶跃跳变）
                    let sampleCount = min(16, inner.count)
                    if sampleCount > 1 {
                        for kIdx in 0..<sampleCount where places.count < 22 {
                            let idx = (kIdx * (inner.count - 1)) / (sampleCount - 1)
                            addPlace(inner[idx])
                        }
                    }
                }
                // v14.0.0：连续柔化倾角策略（特征比 ≥ 2.0 且明显倾斜时平滑纳入小倾角，杜绝单州得失引发 0° ↔ ±14° 突变）
                let trace = sxx + syy
                let disc = max(0.0, (sxx - syy) * (sxx - syy) + 4 * sxy * sxy).squareRoot()
                let lambdaMax = max(1e-6, (trace + disc) * 0.5)
                let lambdaMin = max(1e-6, (trace - disc) * 0.5)
                let eigenRatio = (lambdaMax / lambdaMin).squareRoot()
                let tiltWeight = max(0.0, min(1.0, (eigenRatio - 1.85) / 0.85))
                let gentleTheta = max(-0.26, min(0.26, theta * tiltWeight))
                let candidateAngles: [Double] = abs(gentleTheta) >= 0.08 ? [0, gentleTheta] : [0]

                let letters = Double(max(1, MapLayers.stateLabel(nameOf(k), full: true).count))
                let step = min(dx, dy) * 0.55
                let capPos = capitalPos[k]
                var bestScore = -Double.infinity
                for place in places {
                    let px = pts[2 * place], py = pts[2 * place + 1]
                    func reach(_ ax: Double, _ ay: Double) -> Double {
                        var t = 0.0, end = 0.0
                        while t < 2400 {
                            t += step
                            if let c = cell(px + ax * t, py + ay * t), group(c) == k { end = t } else { break }
                        }
                        return end
                    }
                    for angle in candidateAngles {
                        let ax = cos(angle), ay = sin(angle), nx = -ay, ny = ax
                        let a = reach(ax, ay), b = reach(-ax, -ay)
                        let span = a + b
                        guard span > 0 else { continue }
                        var mid = (a - b) * 0.5
                        let maxShift = min(span * 0.25, Double(depth[place]) * min(dx, dy) * 0.45)
                        mid = max(-maxShift, min(maxShift, mid))
                        let x = px + ax * mid, y = py + ay * mid
                        guard let centerCell = cell(x, y), group(centerCell) == k else { continue }
                        let centerClear = Double(depth[centerCell]) * min(dx, dy) * 0.5
                        let rawW = span * 0.76
                        let rawH = min(max(rawW / max(2.2, letters * 0.92), unit * 1.4), max(unit * 1.15, centerClear * 1.65))
                        var chosenW = rawW, chosenH = rawH, chosenInside = 0.0
                        for shrink in [1.0, 0.85, 0.72] {
                            let halfW = rawW * shrink * 0.45
                            let halfH = rawH * shrink * 0.42
                            var hits = 0
                            for ix in -2...2 {
                                let ox = halfW * (Double(ix) * 0.5)
                                for iy in -1...1 {
                                    let oy = halfH * Double(iy)
                                    let sx = x + ax * ox + nx * oy
                                    let sy = y + ay * ox + ny * oy
                                    if let sc = cell(sx, sy), group(sc) == k { hits += 1 }
                                }
                            }
                            let frac = Double(hits) / 15.0
                            if frac > chosenInside {
                                chosenInside = frac
                                chosenW = rawW * shrink
                                chosenH = rawH * shrink
                            }
                            if frac >= 0.93 { break }
                        }
                        let width = chosenW / unit
                        let height = chosenH / unit
                        let away = ((x - cx) * (x - cx) + (y - cy) * (y - cy)).squareRoot() / unit
                        let baseSize = min(width / letters, height)
                        let orientationBonus: Double = angle == 0 ? 1.28 : 1.0
                        // v14.0.0：用连续平滑 S 曲线替代 0.86 悬崖阈值，避免一格失守导致国名整体跳飞
                        let insideFactor = pow(max(0.05, min(1.0, chosenInside)), 2.2)
                        let depthBonus = 1.0 + min(0.28, Double(depth[centerCell]) / max(4.0, Double(deepestDepth)) * 0.28)
                        var score = baseSize * orientationBonus * insideFactor * depthBonus - away * 0.008
                        if let cap = capPos {
                            let capDist = ((x - cap.0) * (x - cap.0) + (y - cap.1) * (y - cap.1)).squareRoot()
                            if capDist < 24 {
                                score -= (24 - capDist) / 24 * baseSize * 0.48
                            }
                        }
                        if score > bestScore {
                            bestScore = score
                            labelX = x; labelY = y; labelAngle = angle; labelWidth = width; labelHeight = height
                        }
                    }
                }
                labelMin = 6
            }
            o.nation = JS(k); o.x = JS(labelX); o.y = JS(labelY); o.angle = JS(labelAngle)
            o.width = JS(labelWidth); o.height = JS(labelHeight); o.fontMax = JS(25 + 15 * min(1, max(0, scale))); o.fontMin = JS(labelMin)
            // v15.0.0：HOI4 / AoH3 世界空间二次贝塞尔中轴脊线（3 点平滑曲线，100% 落在疆域腹地深处）
            if fit {
                let ax = cos(labelAngle), ay = sin(labelAngle), nx = -ay, ny = ax
                let halfSpan = max(unit * 1.4, labelWidth * unit * 0.46)
                var vL = 0.0, vM = 0.0, vR = 0.0
                if list.count >= 18 {
                    var sumL = 0.0, wL = 0.0, sumM = 0.0, wM = 0.0, sumR = 0.0, wR = 0.0
                    for c in list {
                        let rx = pts[2 * c] - labelX, ry = pts[2 * c + 1] - labelY
                        let s = rx * ax + ry * ay
                        if abs(s) > halfSpan * 1.18 { continue }
                        let v = rx * nx + ry * ny
                        let d = Double(max(1, depth[c] + 1))
                        let w = d * d
                        if s < -halfSpan * 0.34 { sumL += v * w; wL += w }
                        else if s > halfSpan * 0.34 { sumR += v * w; wR += w }
                        else { sumM += v * w; wM += w }
                    }
                    if wL > 0 && wM > 0 && wR > 0 {
                        let maxOff = min(halfSpan * 0.34, max(unit * 1.8, labelHeight * unit * 0.72))
                        vL = max(-maxOff, min(maxOff, sumL / wL))
                        vM = max(-maxOff, min(maxOff, sumM / wM))
                        vR = max(-maxOff, min(maxOff, sumR / wR))
                        let bend = vM - 0.5 * (vL + vR)
                        let maxBend = halfSpan * 0.28
                        if abs(bend) > maxBend {
                            let clamped = bend > 0 ? maxBend : -maxBend
                            vM = 0.5 * (vL + vR) + clamped
                        }
                    }
                }
                // 迭代校验曲线 5 个采样点均在疆域内，若出界则柔和回缩至已验证的境内直轴
                var curveScale = 1.0
                var p0 = (labelX - ax * halfSpan, labelY - ay * halfSpan)
                var p1 = (labelX, labelY)
                var p2 = (labelX + ax * halfSpan, labelY + ay * halfSpan)
                for _ in 0..<4 {
                    let sL = vL * curveScale, sM = vM * curveScale, sR = vR * curveScale
                    let sCtrl = 2.0 * sM - 0.5 * (sL + sR)
                    let c0 = (labelX - ax * halfSpan + nx * sL, labelY - ay * halfSpan + ny * sL)
                    let c1 = (labelX + nx * sCtrl, labelY + ny * sCtrl)
                    let c2 = (labelX + ax * halfSpan + nx * sR, labelY + ay * halfSpan + ny * sR)
                    var hits = 0
                    for t in [0.06, 0.28, 0.5, 0.72, 0.94] {
                        let u = 1.0 - t
                        let bx = u * u * c0.0 + 2 * u * t * c1.0 + t * t * c2.0
                        let by = u * u * c0.1 + 2 * u * t * c1.1 + t * t * c2.1
                        if let sc = cell(bx, by), group(sc) == k { hits += 1 }
                    }
                    p0 = c0; p1 = c1; p2 = c2
                    if hits >= 4 || curveScale < 0.15 { break }
                    curveScale *= 0.45
                }
                if p2.0 < p0.0 { swap(&p0, &p2) }
                o.sx0 = JS(p0.0); o.sy0 = JS(p0.1)
                o.sx1 = JS(p1.0); o.sy1 = JS(p1.1)
                o.sx2 = JS(p2.0); o.sy2 = JS(p2.1)
            }
            out.append(o)
        }
        return .array(out)
    }

    /// state(): day, date, owners (and labels when they changed), nations, armies, wars, sieges, events — as JSON (远程计算与测试).
    /// `slim = true`：推流精简帧模式——省略地图不使用的长篇军队/舰队文案与冗余事件（点击面板时由 detail 接口按需补齐），使单帧压缩体积极速降至 5–10 KB。
    /// `omitStatic = true`：跳过低频静态数组（港口/要塞/圣地/奇观/古迹/造船厂），留空供客户端沿用上一帧。
    public func state(includeLabels: Bool, slim: Bool = false, omitStatic: Bool = false) -> Data {
        let s = gameState(includeLabels: includeLabels, slim: slim, omitStatic: omitStatic)
        return Profile.measure("s.json") { (try? stateJSONEncoder.encode(s)) ?? Data() }
    }

    /// 界面状态，直接构造结构体（本机推演不经 JSON；字段与 JSON 版一致）。
    public func gameState(includeLabels: Bool, slim: Bool = false, omitStatic: Bool = false, refreshPorts: Bool = false, includeTransfers: Bool = true) -> GameState {
        let tSoa = Profile.mark()
        let r = run, w = r.world, sc = r.scale.asNumber
        let nations = w.nations.asArray, provinces = w.provinces.asArray
        let appTechActive = UnitKinds.enabled && !r.regimes.isNull && r.regimes.enabled.isTruthy
        // v25.0.0/v35.0.0：统一复用持久化 WorldSoA.shared(for: r)，全模式零重复构建 ni/pi/owners/enemies！
        let stateSoA: WorldSoA? = WorldSoA.shared(for: r)
        let ni: [String: Int]
        let pi: [String: Int]
        var owners: [Int]
        if let soa = stateSoA {
            ni = soa.nationIndex
            pi = soa.provIndex
            owners = [Int]()
            owners.reserveCapacity(soa.provinceCount)
            for i in 0..<soa.provinceCount { owners.append(Int(soa.provController[i])) }
        } else {
            var niMap = [String: Int](minimumCapacity: nations.count)
            for (i, n) in nations.enumerated() { niMap[n.fieldString("id")] = i }
            var piMap = [String: Int](minimumCapacity: provinces.count)
            for (i, p) in provinces.enumerated() { piMap[p.fieldString("id")] = i }
            ni = niMap; pi = piMap
            owners = provinces.map { niMap[$0.fieldString("controller")] ?? -1 }
        }
        var ownersHash: UInt64 = 1469598103934665603
        for o in owners { ownersHash = (ownersHash ^ UInt64(bitPattern: Int64(o))) &* 1099511628211 }
        let scProvs = w.statecraft.provinces.asArray
        let current = r.life.currentDate
        let date = GameState.Date(year: current.year.asInt, month: current.month.asInt, day: current.day.asInt)
        var era: String?, yearOffset: Int?
        if !r.regimes.isNull, !r.regimes.calendar.isNull { era = r.regimes.calendar.era.optionalString; yearOffset = r.regimes.calendar.offset.safeOptionalInt }
        // v11.0.0 零 JSON 往返直接构造 [WorldMeta.LabelBox]（v15.0.0 透传二次贝塞尔脊线 sx0..sy2）
        let labelBoxes: [WorldMeta.LabelBox]? = includeLabels ? Profile.measure("s.labels") {
            labels(owners).asArray.map { o in
                WorldMeta.LabelBox(
                    nation: o.nation.asInt,
                    x: Float(o.x.asNumber),
                    y: Float(o.y.asNumber),
                    width: Float(o.width.asNumber),
                    height: Float(o.height.asNumber),
                    fontMax: Float(o.fontMax.asNumber),
                    fontMin: Float(o.fontMin.asNumber),
                    angle: o.angle.optionalNumber.map(Float.init),
                    sx0: o.sx0.optionalNumber.map(Float.init),
                    sy0: o.sy0.optionalNumber.map(Float.init),
                    sx1: o.sx1.optionalNumber.map(Float.init),
                    sy1: o.sy1.optionalNumber.map(Float.init),
                    sx2: o.sx2.optionalNumber.map(Float.init),
                    sy2: o.sy2.optionalNumber.map(Float.init)
                )
            }
        } : nil
        // Per-state totals in one pass over provinces, cities, armies and relations (each state used
        // to filter all of them again, every step).
        let cities = w.cities.asArray
        var ownCount = [Int](repeating: 0, count: nations.count), cityCount = ownCount
        var population = [Double](repeating: 0, count: nations.count), grain = population, troops = population
        if let soa = stateSoA {
            let nLim = min(nations.count, soa.nationProvCount.count)
            for i in 0..<nLim { ownCount[i] = Int(soa.nationProvCount[i]) }
        } else {
            for owner in owners where owner >= 0 && owner < nations.count {
                ownCount[owner] += 1
            }
        }
        let scProvIndices: ContiguousArray<Int32>
        if let hit = viewScProvCache, hit.count == scProvs.count {
            scProvIndices = hit.scProvIdx
        } else {
            var arr = ContiguousArray<Int32>()
            arr.reserveCapacity(scProvs.count)
            for s in scProvs { arr.append(Int32(pi[s.fieldString("provinceId")] ?? -1)) }
            viewScProvCache = (scProvs.count, arr)
            scProvIndices = arr
        }
        for i in 0..<scProvs.count {
            let p = Int(scProvIndices[i])
            if p >= 0 && p < owners.count {
                let owner = owners[p]
                if owner >= 0 && owner < nations.count {
                    let s = scProvs[i]
                    population[owner] += s.optFieldNumber("population") ?? 0
                    grain[owner] += s.optFieldNumber("grain") ?? 0
                }
            }
        }
        let cityIndex: [String: Int]
        let cityProvIndices: ContiguousArray<Int32>
        if let hit = viewCityCache, hit.count == cities.count {
            cityIndex = hit.cityIndex
            cityProvIndices = hit.cityProvIdx
        } else {
            var ciMap = [String: Int](minimumCapacity: cities.count)
            var cpArr = ContiguousArray<Int32>()
            cpArr.reserveCapacity(cities.count)
            for (i, c) in cities.enumerated() {
                if let cid = c.optFieldString("id"), ciMap[cid] == nil { ciMap[cid] = i }
                cpArr.append(Int32(pi[c.fieldString("provinceId")] ?? -1))
            }
            viewCityCache = (cities.count, ciMap, cpArr)
            cityIndex = ciMap
            cityProvIndices = cpArr
        }
        // CreationStatics binds a province order to its first city. A bare
        // province centre is not a city, even if it is a valid march target.
        var firstCity = [Int](repeating: -1, count: appTechActive ? owners.count : 0)
        for (i, p32) in cityProvIndices.enumerated() {
            let p = Int(p32)
            if p >= 0 && p < owners.count {
                if appTechActive && firstCity[p] == -1 { firstCity[p] = i }
                let owner = owners[p]
                if owner >= 0 && owner < nations.count { cityCount[owner] += 1 }
            }
        }
        var largestArmyByNation = [String: (army: JS, troops: Double)](minimumCapacity: nations.count)
        for a in w.armies.asArray where a.fieldString("status") != "destroyed" {
            let tr = a.fieldNumber("troops")
            let nid = a.fieldString("nationId")
            if tr > 0, let n = ni[nid], tr.isFinite { troops[n] += max(0, tr) }
            if let b = largestArmyByNation[nid], !(b.troops < tr) { continue }
            largestArmyByNation[nid] = (a, tr)
        }
        var enemies = [[Int]](repeating: [], count: nations.count)
        var anyWarNow = false
        if let soa = stateSoA {
            if soa.warCount > 0 {
                let stride = soa.wordStride
                let limit = min(nations.count, soa.nationCount)
                let hasWarArr = soa.hasAnyWar
                let warBitsArr = soa.warBits
                for aIdx in 0..<limit where hasWarArr[aIdx] != 0 {
                    let base = aIdx * stride
                    var row = [Int]()
                    for wIdx in 0..<stride {
                        var bits = warBitsArr[base + wIdx]
                        while bits != 0 {
                            let tz = bits.trailingZeroBitCount
                            let bIdx = (wIdx << 6) + tz
                            if bIdx < limit && bIdx != aIdx {
                                row.append(bIdx)
                                anyWarNow = true
                            }
                            bits &= bits &- 1
                        }
                    }
                    enemies[aIdx] = row
                }
            }
        } else {
            for rel in w.statecraft.relations.asArray where rel.fieldString("status") == "war" {
                if let x = ni[rel.fieldString("a")], let y = ni[rel.fieldString("b")], x != y {
                    enemies[x].append(y); enemies[y].append(x); anyWarNow = true
                }
            }
        }
        Profile.since("s.soa", tSoa)
        let tNations = Profile.mark()
        let eraNow = appTechActive ? HistoricalEra.current(r) : .medieval
        typealias NationProjection = (milTech: Int, quality: Double, signature: UInt64, doctrine: String?, talent: Int?)
        let fallback: NationProjection = (3, 1.0, 0, nil, nil)
        var projections = Array(repeating: fallback, count: appTechActive ? nations.count : 0)
        // 国力和统帅在跨日时可能改变。保持同日批算和内容指纹，避免读档前后显示不同日期的数据。
        @inline(__always) func mixHashU64(_ h: inout UInt64, _ v: UInt64) {
            h = (h ^ v) &* 1099511628211
        }
        @inline(__always) func mixHashStr(_ h: inout UInt64, _ s: String?) {
            if let s {
                for b in s.utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
            }
            h = (h ^ 0x1f) &* 1099511628211
        }
        let techCacheKey: Int = {
            var warCnt = 0
            for e in enemies { warCnt &+= e.count }
            return w.day.asInt &* 131_071 &+ nations.count &* 997 &+ warCnt &* 31
        }()
        let useCachedTech = appTechActive && (nationTechCache?.key == techCacheKey)
        var nextTechRows: [String: (milTech: Int, navTech: Int, ic: Int, airPower: Int, doctrine: String, compositePower: Double, quality: Double, techSig: UInt64)]? = (appTechActive && !useCachedTech) ? [:] : nil
        nextTechRows?.reserveCapacity(nations.count)
        let batchCompositePower: [String: War26.CompositePower] = (appTechActive && !useCachedTech) ? War26.compositePowerBatch(r, soa: stateSoA) : [:]

        let civNations = r.civilization.nations
        let finNations = r.finance.nations
        let dstNations = r.destiny.nations
        let nationRows = nations.enumerated().map { i, n -> GameState.Nation in
            let id = n.fieldString("id")
            // Identity for the map legend: states founded during play are not in the opening map.
            let civ = civNations[id], color = n.optFieldString("color") ?? "#999999"
            let lineHex: String
            if let hit = engineLineColorCache[color] {
                lineHex = hit
            } else {
                let computed = Self.stateLineColor(color)
                engineLineColorCache[color] = computed
                lineHex = computed
            }
            let rawEnemies = enemies[i]
            let sortedEnemies = stateSoA != nil ? rawEnemies : (rawEnemies.count <= 1 ? rawEnemies : Array(Set(rawEnemies)).sorted())
            var x = GameState.Nation(provinces: ownCount[i], cities: cityCount[i], population: Int(population[i]), grain: grain[i], troops: Int(troops[i]),
                                     gold: finNations[id].optFieldNumber("gold") ?? 0, destiny: dstNations[id].optFieldNumber("destiny") ?? 0,
                                     enemies: sortedEnemies, alive: ownCount[i] > 0)
            x.id = id; x.name = n.optFieldString("name"); x.color = color; x.line = lineHex
            // A state with no land has no capital left to mark.
            x.capital = ownCount[i] > 0 ? n.optFieldString("capitalId").flatMap { cityIndex[$0] } ?? -1 : -1
            x.culture = civ.optFieldString("cultureId") ?? ""; x.polity = civ.optFieldString("polity") ?? ""; x.religion = civ.optFieldString("religionId") ?? ""
            if appTechActive {
                if useCachedTech, let c = nationTechCache?.rows[id] {
                    x.milTech = c.milTech
                    x.navTech = c.navTech
                    x.ic = c.ic
                    x.airPower = c.airPower
                    x.doctrine = c.doctrine
                    x.compositePower = c.compositePower
                    projections[i] = (c.milTech, c.quality, c.techSig, c.doctrine, nil)
                } else {
                    let milT = WorldDepth.techLevel(r, nation: id, branch: .military)
                    let navT = WorldDepth.techLevel(r, nation: id, branch: .naval)
                    let metrics = NuclearWarfare.displayMetrics(r, nationId: id, era: eraNow,
                                                                provinces: !id.isEmpty && ni[id] == i ? ownCount[i] : nil,
                                                                atWar: !rawEnemies.isEmpty)
                    let icV = Int(metrics.ic.rounded())
                    let indV = NuclearWarfare.industryIndex(r, nationId: id)
                    let airV = Int(metrics.air.rounded())
                    let docTag = MilitaryDoctrines.doctrine(r, nationId: id).shortTag
                    let compP = batchCompositePower[id]?.total ?? War26.compositePower(r, id).total
                    x.milTech = milT
                    x.navTech = navT
                    x.ic = icV
                    x.airPower = airV
                    x.doctrine = docTag
                    x.compositePower = compP

                    let techScale = Volley.techGapMultiplier(attackerTech: milT, defenderTech: 3, era: eraNow)
                    let airScale = eraNow.isModernAirEra ? (1.0 + Double(max(0, airV - 25)) / 240.0) : 1.0
                    let indScale = max(0.65, min(1.85, indV.squareRoot()))
                    let qVal = techScale * indScale * airScale
                    var tSig: UInt64 = 1469598103934665603
                    mixHashU64(&tSig, UInt64(bitPattern: Int64(milT)))
                    mixHashU64(&tSig, qVal.bitPattern)
                    mixHashStr(&tSig, docTag)
                    projections[i] = (milT, qVal, tSig, docTag, nil)
                    nextTechRows?[id] = (milT, navT, icV, airV, docTag, compP, qVal, tSig)
                }
            }
            return x
        }
        if let built = nextTechRows {
            nationTechCache = (techCacheKey, built)
        }
        Profile.since("s.nations", tNations)
        let tArmies = Profile.mark()
        let tArmiesSpace = Profile.mark()
        let space = Armies.space(r), bridge = Armies.bridge
        Profile.since("s.a.space", tArmiesSpace)
        // Legacy province-wide combat and ships use the encounter centre for presentation.
        // In physical land combat the contact set describes opponents, not a second position.
        var clash = [String: (x: Double, y: Double, n: Double)]()
        let halfIcon = 2.4 * sc
        func aim(_ k: String, _ x: Double, _ y: Double) { let o = clash[k] ?? (0, 0, 0); clash[k] = (o.x + x, o.y + y, o.n + 1) }
        let pairs = r.forceContacts.pairs.asArray
        for c in pairs where !c.pointA.isNull && !c.pointB.isNull {
            let ax = c.pointA.x.asNumber, ay = c.pointA.y.asNumber, bx = c.pointB.x.asNumber, by = c.pointB.y.asNumber
            let d = ((ax - bx) * (ax - bx) + (ay - by) * (ay - by)).squareRoot()
            if d / sc > 26 {
                // A far pair (most of a province apart) each advance ten units towards the other instead
                // of one icon appearing deep in the next province.
                let ux = (bx - ax) / d, uy = (by - ay) / d, step = min(6 * sc, d / 2) + halfIcon
                aim(c.a.asString, ax + ux * step, ay + uy * step); aim(c.b.asString, bx - ux * step, by - uy * step)
                continue
            }
            let mx = (ax + bx) / 2, my = (ay + by) / 2
            aim(c.a.asString, mx, my); aim(c.b.asString, mx, my)
        }
        // 帅旗 (app rules): in a state at war its largest army carries the commander's banner — the war
        // commander or the marshal, or else the ruler in person (御驾亲征), the leader its battles use.
        var banners = [String: (kind: String, mark: String, name: String)]()
        var warsByNation = [String: [(enemy: String, scopeId: Int)]]()
        if !r.regimes.isNull && anyWarNow {
            func label(_ p: JS) -> (mark: String, name: String) {
                // v14.0.0：统一调用 displayPersonName（尊重 identity.name 与 NamingCatalog.formatPerson 全部 26 文化格式），不再硬编码中/日姓前！
                let full = Self.displayPersonName(p)
                let last = NamingCatalog.cleanSurname(p.lastName.optionalString ?? "")
                let first = p.firstName.optionalString ?? ""
                let markSrc = !last.isEmpty ? last : (!first.isEmpty ? first : full)
                return (String(markSrc.prefix(1)), full)
            }
            // 各国最大的一支军队：直接复用前置单遍军队循环结果（免二次遍历全图军团）。
            let largest = largestArmyByNation
            // v44.3.2：优先复用已解算的 SoA 交战列表（O(活跃战争) 取代扫描数百条 relations JS 对象）
            if let soa = stateSoA {
                var stateIdMemo = [String: Int]()
                @inline(__always) func cachedStateId(_ nid: String) -> Int {
                    if let v = stateIdMemo[nid] { return v }
                    let v = Offices.stateId(r, nid)
                    stateIdMemo[nid] = v
                    return v
                }
                let limit = min(nations.count, soa.nationCount)
                for aIdx in 0..<limit where !enemies[aIdx].isEmpty {
                    let ra = soa.nationIds[aIdx]
                    var list = [(enemy: String, scopeId: Int)]()
                    list.reserveCapacity(enemies[aIdx].count)
                    for bIdx in enemies[aIdx] where bIdx >= 0 && bIdx < limit {
                        let rb = soa.nationIds[bIdx]
                        let sb = cachedStateId(rb)
                        if sb > 0 { list.append((rb, sb)) }
                    }
                    if !list.isEmpty { warsByNation[ra] = list }
                }
            } else if !w.statecraft.relations.isNull {
                for rel in w.statecraft.relations.asArray where rel.fieldString("status") == "war" {
                    let ra = rel.fieldString("a"), rb = rel.fieldString("b")
                    let sa = Offices.stateId(r, ra), sb = Offices.stateId(r, rb)
                    if sb > 0 { warsByNation[ra, default: []].append((rb, sb)) }
                    if sa > 0 { warsByNation[rb, default: []].append((ra, sa)) }
                }
            }
            for n in nations {
                let id = n.id.asString
                guard let wars = warsByNation[id], !wars.isEmpty, let lead = largest[id]?.army else { continue }
                var general: JS?
                if !r.offices47.isNull {
                    general = Offices.holder(r, id, "WarCommander", wars[0].scopeId) ?? Offices.holder(r, id, "Marshal", Offices.stateId(r, id))
                }
                if let g = general { let l = label(g); banners[lead.id.asString] = ("general", l.mark, l.name) }
                else if !r.people.nations[id].leaderId.isNull, let p = People.person(r, r.people.nations[id].leaderId.asInt) { let l = label(p); banners[lead.id.asString] = ("ruler", l.mark, l.name) }
            }
        }
        let manualArmies = r.voyages.manualArmies.length == 0 ? Set<String>() : Set(r.voyages.manualArmies.asArray.map(\.asString))
        var missionOf = [String: String]()
        if !r.voyages.missions.isNull { for (_, m) in r.voyages.missions.objectEntries { if let a = m.armyId.optionalString, missionOf[a] == nil { missionOf[a] = m.phase.optionalString ?? "" } } }
        var armyPoint = [(Double, Double)]()
        armyPoint.reserveCapacity(space.count)
        let safeScale = sc.isFinite && sc > 1e-6 ? sc : 1.0
        // v20.0.0/v25.0.0/v27.0.0：惰性复用同日共享缓存 NationSpeedContext.cached（静止帧 0ms，行军帧零重复构建）+ 整帧快照 armyGroupsSnapshot！
        var lazySpeedCtx: ForceMotion.NationSpeedContext? = nil
        func ensureSpeedCtx() -> ForceMotion.NationSpeedContext? {
            guard appTechActive else { return nil }
            if let s = lazySpeedCtx { return s }
            let built = ForceMotion.NationSpeedContext.cached(r, soa: stateSoA)
            lazySpeedCtx = built
            return built
        }
        let secPerTick = r.forceClock.secondsPerTick.optionalNumber ?? 0.05
        var nationStatic = [String: (culture: String?, polity: String?, styleId: String, isRepublican: Bool, warGodText: String?, activeCmd: Regimes.ActiveCommander?, dispSig: UInt64)]()
        var branchLabelCache = [String: String]()
        var dispKey = 0
        if appTechActive && !slim {
            var warCnt = 0
            for e in enemies { warCnt &+= e.count }
            dispKey = w.day.asInt &* 131_071 &+ nations.count &* 997 &+ warCnt &* 17
            if let hit = nationDisplayCache, hit.key == dispKey {
                nationStatic = hit.rows
                branchLabelCache = hit.branchLabels
            } else {
                nationStatic.reserveCapacity(nations.count)
                for n in nations {
                    let nid = n.fieldString("id")
                    let nCiv = civNations[nid]
                    let cult = nCiv.cultureId.optionalString
                    let pol = nCiv.polity.optionalString
                    let stId = Regimes.style(r, nid).id
                    let isRep = LocalizationEngine.lexicon(culture: cult, polity: pol, style: stId).isRepublican
                    let wgText: String? = Regimes.warGodAura(r, nationId: nid).map { wg in
                        "\(wg.rank) \(wg.name)〔\(wg.skill.name)〕· \(wg.buffSummary)"
                    }
                    let warsNow = warsByNation[nid] ?? []
                    let enemyHint = warsNow.count == 1 ? warsNow[0].enemy : nil
                    let cmd = Regimes.activeCommander(r, nation: nid, enemy: enemyHint)
                    var dSig: UInt64 = 1469598103934665603
                    mixHashStr(&dSig, cult)
                    mixHashStr(&dSig, pol)
                    mixHashStr(&dSig, stId)
                    mixHashU64(&dSig, isRep ? 1 : 0)
                    mixHashStr(&dSig, wgText)
                    if let cmd {
                        mixHashU64(&dSig, UInt64(bitPattern: Int64(cmd.personId)))
                        mixHashStr(&dSig, cmd.name)
                        mixHashStr(&dSig, cmd.roleTitle)
                        mixHashU64(&dSig, UInt64(bitPattern: Int64(cmd.military)))
                        mixHashU64(&dSig, UInt64(bitPattern: Int64(cmd.combatBonusPct)))
                        for tr in cmd.traits { mixHashStr(&dSig, tr) }
                    } else {
                        mixHashU64(&dSig, 0x9e3779b97f4a7c15)
                    }
                    nationStatic[nid] = (cult, pol, stId, isRep, wgText, cmd, dSig)
                }
                nationDisplayCache = (dispKey, nationStatic, [:])
            }
        }
        if appTechActive {
            for index in nations.indices {
                let nid = stateSoA?.nationIds[index] ?? nations[index].fieldString("id")
                let display = slim ? 0 : (nationStatic[nid]?.dispSig ?? 0)
                projections[index].signature = (projections[index].signature ^ (display &* 1099511628211)) &+ (slim ? 1 : 0)
                projections[index].talent = Int(AIProfile.evaluate(r, nationId: nid, soa: stateSoA).militaryTalent.rounded())
            }
        }
        let tArmiesGroups = Profile.mark()
        let armyGroupsMap: [String: Regimes.ArmyGroupInfo] = (appTechActive && !slim) ? Regimes.armyGroupsSnapshot(r, soa: stateSoA) : [:]
        Profile.since("s.a.groups", tArmiesGroups)
        let tArmiesRows = Profile.mark()
        // 提升热路径 JS 子字典对象引用与空表短路标志，消除循环内 240–500 次根级属性与空表查表
        let unitsObj = r.units
        let forceSpeedArmies = r.forceSpeed.armies
        let armyAutoArmies = r.armyAutonomy.armies
        let reorgActive = r.reorganization.active
        let tacticsForces = r.tactics.forces
        let regimesObj = r.regimes
        let landingDaysObj = regimesObj.isNull ? JS.null : regimesObj.landingDays
        let seaSupplyCutObj = regimesObj.isNull ? JS.null : regimesObj.seaSupplyCut
        let armyTacticsObj = regimesObj.isNull ? JS.null : regimesObj.armyTactics
        let armyBranchesObj = regimesObj.isNull ? JS.null : regimesObj.armyBranches
        let armyCommandersObj = regimesObj.isNull ? JS.null : regimesObj.armyCommanders
        let convergence = regimesObj.isNull ? JS.null : regimesObj.mergingInto
        let recordObj = regimesObj.isNull ? JS.null : regimesObj.record
        let hasLandingDays = !landingDaysObj.isNull && landingDaysObj.objectCount > 0
        let hasSeaSupplyCut = !seaSupplyCutObj.isNull && seaSupplyCutObj.objectCount > 0
        let hasArmyTactics = !armyTacticsObj.isNull && armyTacticsObj.objectCount > 0
        let hasArmyBranches = !armyBranchesObj.isNull && armyBranchesObj.objectCount > 0
        let hasArmyCommanders = !armyCommandersObj.isNull && armyCommandersObj.objectCount > 0
        let hasRecords = ArmyLedger.on && !recordObj.isNull && recordObj.objectCount > 0
        let hasReorg = !reorgActive.isNull && reorgActive.objectCount > 0
        let hasManualArmies = !manualArmies.isEmpty
        let hasMissions = !missionOf.isEmpty
        let hasBanners = !banners.isEmpty
        let hasGroups = !armyGroupsMap.isEmpty
        let graphProvinces = bridge?.graph.provinces
        // v15.0.0：惰性构建 SupplyContext（停驻本国领土的 85%+ 部队绝不会陷入合围，直接零开销跳过！）
        var lazySupplyCtx: ArmyTactics.SupplyContext? = nil
        func ensureSupplyCtx() -> ArmyTactics.SupplyContext {
            if let existing = lazySupplyCtx { return existing }
            let created = ArmyTactics.SupplyContext(r, soa: stateSoA, space: space)
            lazySupplyCtx = created
            return created
        }
        let hasDoctrinesOrScenario = UnitKinds.enabled && !regimesObj.isNull && (!regimesObj.historicalScenarioId.isNull || !regimesObj.doctrines.isNull)
        if armyViewCache.count > space.count * 2 + 128 {
            armyViewCache.removeAll(keepingCapacity: true)
        }
        let soaProvController: ContiguousArray<Int32>? = stateSoA?.provController
        // v38.1.7/v38.3.7：复用 AuthoritativeWorldKernel 预解的陆海连通补给孤军集合（透传已构建 `space`，O(1) 零重复解析）
        let kernelEncircled: Set<String> = appTechActive ? AuthoritativeWorldKernel.shared(for: r, soa: stateSoA, space: space).supplyReport().encircledArmyIds : []
        let requests = appTechActive ? regimesObj.passages : JS.null
        let hasRequests = requests.objectCount > 0
        let waypoints = appTechActive ? regimesObj.armyWaypoints : JS.null
        let hasWaypoints = waypoints.objectCount > 0
        let hasConvergence = convergence.objectCount > 0
        var journeys = [GameState.Passage]()
        var previousJourneys = [GameState.Passage]()
        var carrierRows = [String: Int]()
        let sieges = r.occupation.sieges.asArray.map { s in
            GameState.Siege(province: pi[s.provinceId.asString] ?? -1, nation: ni[s.controller.asString] ?? -1,
                            progress: s.maximum.asNumber > 0 ? s.resistance.asNumber / s.maximum.asNumber : 0,
                            attacker: s.attacker.optionalString.flatMap { ni[$0] })
        }
        let siegeRoster = SiegeRoster(appTechActive ? sieges : [], owners: owners, nations: nationRows)
        var armyRows = space.map { v -> GameState.Army in
            let a = v.army, id = a.fieldString("id"), nid = a.fieldString("nationId")
            let travelStatus = v.travel.fieldString("status")
            // Port access can change without moving the unit or replacing its travel record.
            let blocked = appTechActive && travelStatus == "blocked"
            let moving = travelStatus == "moving"
            let needsRoute = moving || blocked
            let prevHit: ArmyViewCacheEntry?
            let watched = a.fieldBool("watchedByPlayer")
            if !needsRoute, let cached = armyViewCache[id], (cached.row.watched == true) == watched,
               cached.travelRecord === v.travel, cached.key.travelStatus == travelStatus {
                prevHit = cached
            } else {
                prevHit = nil
            }
            let statusStr = a.fieldString("status")
            let unitKey = unitsObj.optFieldString(id) ?? "Infantry"
            let provIdx: Int
            if let gp = graphProvinces, v.cell >= 0 && v.cell < gp.count {
                let q = Int(gp[v.cell])
                provIdx = (q >= 0 && q < provinces.count) ? q : -1
            } else {
                provIdx = v.province.flatMap { pi[$0.fieldString("id")] } ?? -1
            }
            let nationIdxVal = ni[nid] ?? -1
            let projection = projections.indices.contains(nationIdxVal) ? projections[nationIdxVal] : fallback
            let displayStatus = siegeRoster.status(statusStr, nation: nationIdxVal, province: provIdx,
                                                     force: v, run: r, bridge: bridge)
            let safeTroops = max(0, Int(exactly: a.fieldNumber("troops").rounded()) ?? 0)
            let rawSupply = a.optFieldNumber("supplies") ?? 100
            let morale = a.optFieldNumber("morale") ?? 80
            let safeSupplies = rawSupply.isFinite ? Int(min(100, max(0, rawSupply.rounded()))) : 100
            let safeMorale = morale.isFinite ? Int(min(100, max(0, morale.rounded()))) : 80
            let autoRow = armyAutoArmies[id]
            // Project before any cached Army return: waiting, take-over and
            // reassignment can leave the army and its travel record untouched.
            if appTechActive {
                let p = hasRequests ? requests[id] : JS.null
                if !p.isNull {
                    if let trip = PassageProjection.current(p, army: id, nation: nid, provinces: pi) {
                        if trip.stage != "missing", let fid = p.optFieldString("carrierFleetId"), !fid.isEmpty {
                            carrierRows[fid] = journeys.count
                        }
                        journeys.append(trip)
                    }
                }
                if !autoRow.isNull, !autoRow.lastPassage.isNull,
                   let trip = PassageProjection.previous(autoRow, army: id, provinces: pi) {
                    previousJourneys.append(trip)
                }
            }
            let orderDec = autoRow.isNull ? "" : (autoRow.optFieldString("decision") ?? "")
            let isManual = hasManualArmies && manualArmies.contains(id)
            let canExplain = !isManual && statusStr != "fighting" && statusStr != "retreating"
            // The previous leg can be 'arrived' even after the town has fallen.
            // Only a current, targetless return decision can explain this halt.
            let withdrawalStopped = appTechActive && !isManual && statusStr == "retreating"
                && (travelStatus == "arrived" || travelStatus == "halted")
                && orderDec == "no-route" && autoRow.targetId.isNull && provIdx >= 0
            let autoReason: String
            if withdrawalStopped {
                let why = autoRow.optFieldString("reason") ?? ""
                autoReason = "回撤受阻 · " + (why.isEmpty ? "暂时没有可走的返程路线。" : why)
            } else if canExplain && !moving && !autoRow.isNull &&
                (travelStatus == "blocked" || orderDec == "no-route" || orderDec == "waiting" ||
                 orderDec == "guarding" || orderDec == "staging") {
                autoReason = autoRow.optFieldString("reason") ?? ""
            } else {
                autoReason = ""
            }
            let reviewDays: Int
            if !moving, canExplain || withdrawalStopped, !autoReason.isEmpty, let due = autoRow.nextTick.safeOptionalInt,
               due > r.clock.tick.asInt {
                let delta = due - max(0, r.clock.tick.asInt)
                reviewDays = delta / 120 + (delta % 120 > 0 ? 1 : 0)
            } else { reviewDays = 0 }
            let isReorg = hasReorg && !reorgActive[id].isNull
            let missionStr = hasMissions ? (missionOf[id] ?? "") : ""
            let tfRec = tacticsForces[id]
            let rawFull = tfRec.isNull ? Double(safeTroops) : (tfRec.optFieldNumber("fullStrength") ?? Double(safeTroops))
            let fullVal = max(safeTroops, Int(exactly: rawFull.rounded()) ?? safeTroops)
            let clashHit = clash.isEmpty ? nil : clash[Daily.key("army", id)]
            let physicalLand = appTechActive && v.province != nil && provIdx >= 0

            // Recheck permissions on a stationary cache hit, too. A queued
            // waypoint or passage need not replace the current travel record.
            func cityGate(_ destination: Int, _ parsed: ArmyTravel?) -> CityGate? {
                let p = moving ? destination : provIdx
                // A held defender keeps the same verified road or guard post. Contact
                // alone never authorizes an entrance or turns a march into an arrival.
                guard physicalLand, statusStr == "idle" || (statusStr == "fighting" && clashHit != nil),
                      moving || travelStatus == "arrived",
                      nationIdxVal >= 0, firstCity.indices.contains(p), owners[p] == nationIdxVal,
                      firstCity[p] >= 0, safeTroops > 0, !isReorg,
                      missionStr.isEmpty, v.travel.fieldInt("version") == 2,
                      !hasRequests || requests[id].isNull,
                      !hasConvergence || convergence[id].isNull,
                      !hasWaypoints || waypoints[id].optionalArray?.isEmpty != false,
                      !hasLandingDays || (landingDaysObj[id].safeOptionalInt ?? 0) <= 0,
                      let bridge else { return nil }
                let city = cities[firstCity[p]]
                guard city.fieldString("provinceId") == provinces[p].fieldString("id"),
                      let x = city.position.optFieldNumber("x"),
                      let y = city.position.optFieldNumber("y") else { return nil }
                let tr = parsed ?? bridge.travel(v.travel)
                guard tr.nodes.count == v.travel.nodes.length else { return nil }
                return CityApproach.gate(graph: bridge.graph, travel: tr, cell: v.cell,
                                         province: p, city: TravelPoint(x: x, y: y))
            }

            // v25.0.0–v35.0.0：全模式（App 与原版/基准）静止驻军零构造内联比对 + 数值增量原位修补快路径！
            var cacheStaticKey: ArmyViewStaticKey? = nil
            let onOwnLandNow: Bool
            if let pc = soaProvController, provIdx >= 0 && provIdx < pc.count {
                onOwnLandNow = (Int(pc[provIdx]) == nationIdxVal && nationIdxVal >= 0)
            } else {
                onOwnLandNow = (v.province?.fieldString("controller") == nid)
            }
            let armyName = a.fieldString("name")
            let isKernelEncircled = appTechActive && !kernelEncircled.isEmpty && kernelEncircled.contains(id)
            if !needsRoute && !isKernelEncircled && clashHit == nil && provIdx >= 0 && nationIdxVal >= 0 && (appTechActive ? onOwnLandNow : !hasDoctrinesOrScenario) {
                let bInfo = hasBanners ? banners[id] : nil
                let cmdRec = (UnitKinds.enabled && hasArmyCommanders) ? armyCommandersObj[id] : JS.null
                let tacRec = (appTechActive && hasArmyTactics) ? armyTacticsObj[id] : JS.null
                let grp = (appTechActive && !slim && hasGroups) ? armyGroupsMap[id] : nil
                let vetBattles: Double = (appTechActive && !slim && hasRecords) ? (recordObj[id].optFieldNumber("battles") ?? 0) : 0
                let vetRank: Int
                if appTechActive && hasRecords && !slim {
                    vetRank = vetBattles >= 12 ? 3 : (vetBattles >= 6 ? 2 : (vetBattles >= 2 ? 1 : 0))
                } else {
                    vetRank = 0
                }
                let landDaysVal: Int = (appTechActive && hasLandingDays) ? (landingDaysObj[id].safeOptionalInt ?? 0) : 0
                let seaCutVal: Bool = appTechActive && hasSeaSupplyCut && seaSupplyCutObj[id].isTruthy
                var packedStatic: UInt64 = UInt64(UInt16(truncatingIfNeeded: provIdx &+ 1))
                packedStatic |= UInt64(UInt8(truncatingIfNeeded: vetRank)) << 16
                if slim { packedStatic |= (UInt64(1) << 24) }
                if isManual { packedStatic |= (UInt64(1) << 25) }
                if isReorg { packedStatic |= (UInt64(1) << 26) }
                if seaCutVal { packedStatic |= (UInt64(1) << 27) }
                if appTechActive { packedStatic |= (UInt64(1) << 28) }
                let brStr = (appTechActive && hasArmyBranches) ? (armyBranchesObj.optFieldString(id) ?? "") : ""
                let fmStr = !tacRec.isNull ? (tacRec.optFieldString("formation") ?? "") : ""
                let foStr = !tacRec.isNull ? (tacRec.optFieldString("order") ?? "") : ""
                let bKind = bInfo?.kind ?? ""
                let bName = bInfo?.name ?? ""
                let cmdPid = !cmdRec.isNull ? cmdRec.fieldInt("personId") : 0
                let cmdMil = !cmdRec.isNull ? cmdRec.fieldInt("military") : 0
                let cmdNm = !cmdRec.isNull ? cmdRec.fieldString("name") : ""
                let gName = grp?.name ?? ""
                let gBonus = grp?.totalBonusPct ?? 0
                let gComp = grp?.composition ?? ""
                let nViewSig = projection.signature
                let nTalent = projection.talent
                @inline(__always) func syncArmyAIDebug(_ target: inout GameState.Army) -> Bool {
                    guard appTechActive else { return false }
                    var newLabel: String? = nil
                    var newTx: Float? = nil
                    var newTy: Float? = nil
                    var newKind: Int? = nil
                    if !autoRow.isNull {
                        let stTag = autoRow.optFieldString("aiStateTag")
                        if let stTag, !stTag.isEmpty { newLabel = stTag }
                        if let tx = autoRow.optFieldNumber("aiTargetX"), let ty = autoRow.optFieldNumber("aiTargetY"), tx.isFinite && ty.isFinite {
                            newTx = Float(tx / safeScale)
                            newTy = Float(ty / safeScale)
                            newKind = autoRow.aiLineKind.safeOptionalInt ?? 1
                        }
                    }
                    if target.aiStateLabel == newLabel && target.aiTargetX == newTx && target.aiTargetY == newTy && target.aiLineKind == newKind && target.aiTalent == nTalent {
                        return false
                    }
                    target.aiStateLabel = newLabel
                    target.aiTargetX = newTx
                    target.aiTargetY = newTy
                    target.aiLineKind = newKind
                    target.aiTalent = nTalent
                    return true
                }
                if var hit = prevHit {
                    let hk = hit.key
                    let intsMatch = hk.cell == v.cell && hk.packedStatic == packedStatic
                        && hk.nationViewSig == nViewSig && hk.nationIdx == nationIdxVal
                        && hk.landDays == landDaysVal && hk.cmdPersonId == cmdPid && hk.cmdMilitary == cmdMil && hk.grpBonus == gBonus
                    if intsMatch
                        && hk.name == armyName && hk.status == displayStatus && hk.travelStatus == travelStatus
                        && hk.unitKey == unitKey && hk.orderDec == orderDec && hk.autoReason == autoReason && hk.reviewDays == reviewDays
                        && hk.missionStr == missionStr && hk.branchStr == brStr && hk.formation == fmStr
                        && hk.fieldOrder == foStr && hk.bannerKind == bKind && hk.bannerName == bName
                        && hk.cmdName == cmdNm && hk.grpName == gName && hk.grpComp == gComp {
                        hit.row.cityGate = cityGate(-1, nil)
                        let rawLow = rawSupply < 22
                        if hit.row.troops == safeTroops && hit.row.full == fullVal
                            && hit.row.supplies == safeSupplies && hit.row.morale == safeMorale
                            && (!appTechActive || hit.rawSupplyLow == rawLow) {
                            if syncArmyAIDebug(&hit.row) {
                                armyViewCache[id] = hit
                            }
                            armyPoint.append(hit.point)
                            return hit.row
                        }
                        hit.row.troops = safeTroops
                        hit.row.full = fullVal
                        hit.row.supplies = safeSupplies
                        hit.row.morale = safeMorale
                        if appTechActive {
                            let morScale = max(0.55, min(1.15, Double(safeMorale) / 85.0))
                            hit.row.effectivePower = (Double(safeTroops) * hit.unitPow * hit.nationQual * morScale).rounded()
                            if !slim && hit.row.province >= 0 && hit.row.seaSupplyCut != true && nationIdxVal >= 0 {
                                hit.row.supplyState = (rawLow ? ArmyTactics.SupplyState.strained : ArmyTactics.SupplyState.full).rawValue
                            }
                            _ = syncArmyAIDebug(&hit.row)
                        }
                        hit.rawSupplyLow = rawLow
                        armyViewCache[id] = hit
                        armyPoint.append(hit.point)
                        return hit.row
                    }
                }
                cacheStaticKey = ArmyViewStaticKey(
                    cell: v.cell,
                    packedStatic: packedStatic,
                    nationViewSig: nViewSig,
                    nationIdx: nationIdxVal,
                    landDays: landDaysVal,
                    cmdPersonId: cmdPid,
                    cmdMilitary: cmdMil,
                    grpBonus: gBonus,
                    name: armyName,
                    status: displayStatus,
                    travelStatus: travelStatus,
                    unitKey: unitKey,
                    orderDec: orderDec,
                    autoReason: autoReason, reviewDays: reviewDays,
                    missionStr: missionStr,
                    branchStr: brStr,
                    formation: fmStr,
                    fieldOrder: foStr,
                    bannerKind: bKind,
                    bannerName: bName,
                    cmdName: cmdNm,
                    grpName: gName,
                    grpComp: gComp
                )
            }

            let travel: ArmyTravel?
            var dest = -1
            var verifiedGate: CityGate?
            let rx: Double
            let ry: Double
            if !needsRoute, clashHit == nil, let prev = prevHit, prev.key.cell == v.cell {
                // v28.0.0：静止且 travel 记录未变但兵员/士气/补给更新时，直接复用缓存坐标（免 NSLock 查 bridge.travel 与 displayPoint！）
                travel = nil
                rx = prev.point.0
                ry = prev.point.1
            } else {
                let parsed = bridge.map { $0.travel(v.travel) }
                travel = parsed
                var at: (Double, Double)
                // Every army is drawn at its real point. A separate resting spot made an icon jump when the
                // army set out or met an enemy and jump back after the battle; stacked icons are spread
                // apart by the map instead.
                if let bridge, let parsed {
                    let graph = bridge.graph
                    if needsRoute, let last = parsed.nodes.last, graph.provinces.indices.contains(last) {
                        let q = Int(graph.provinces[last])
                        if provinces.indices.contains(q) { dest = q }
                        if moving { verifiedGate = cityGate(dest, parsed) }
                    }
                    // ContactMotion holds the real point even when the travel record
                    // still says moving. Use that same coordinate before, during and
                    // after contact. The renderer already interpolates along the path.
                    let p = physicalLand ? graph.location(parsed).point
                                         : graph.displayPoint(parsed, window: 4 * safeScale)
                    at = (p.x, p.y)
                } else { at = (0, 0) }
                if !physicalLand, let m = clashHit {
                    let cx = m.x / m.n, cy = m.y / m.n, dx = at.0 - cx, dy = at.1 - cy, d = (dx * dx + dy * dy).squareRoot()
                    at = d > halfIcon ? (cx + dx / d * halfIcon, cy + dy / d * halfIcon) : at
                }
                let rawRx = (at.0 / safeScale).isFinite ? at.0 / safeScale : 0.0
                let rawRy = (at.1 / safeScale).isFinite ? at.1 / safeScale : 0.0
                // v14.0.0：保留原生亚像素坐标（取消 0.1 阶梯取整），配合 GPU Hermite 轨迹缓冲实现 120Hz 丝滑行军！
                rx = rawRx
                ry = rawRy
            }
            armyPoint.append((rx, ry))
            // Destination province of a march (last travel node), for the army panel, plus the remaining route at current speeds.
            var routeNote: String?
            var cachedUnitSp: Double?
            var cachedBaseSp: Double?
            if moving, let bridge, let tr = travel {
                let g = bridge.graph
                let baseSp = forceSpeedArmies[id].optFieldNumber("base") ?? 0
                let provId = (provIdx >= 0 && provIdx < provinces.count) ? (stateSoA?.provIds[provIdx] ?? a.fieldString("provinceId")) : a.fieldString("provinceId")
                let pIdx = provIdx >= 0 ? provIdx : (pi[provId] ?? -1)
                let unitSp = ForceMotion.effectiveAppUnitSpeed(
                    r, armyId: id, nationId: nid, unitKey: unitKey,
                    provinceId: provId, provinceIndex: pIdx, soa: stateSoA, speedCtx: ensureSpeedCtx()
                )
                cachedUnitSp = unitSp
                cachedBaseSp = baseSp
                if !slim {
                    let noteKey = RouteNoteKey(travel: tr, baseSpeed: baseSp, unitSpeed: unitSp,
                                               secondsPerTick: secPerTick, retreating: statusStr == "retreating")
                    let estimate = MarchEstimate.read(noteKey, graph: g, previous: routeNoteCache[id])
                    routeNote = estimate?.note
                    if routeNoteCache.count >= 2048 && routeNoteCache[id] == nil {
                        routeNoteCache.removeAll(keepingCapacity: true)
                    }
                    routeNoteCache[id] = estimate
                }
            } else if blocked, let bridge, let travel,
                      let reason = Self.blockedPortNote(r, army: a, travel: travel, bridge: bridge) {
                routeNote = reason
            } else if travelStatus == "blocked", let bridge,
                      let leg = bridge.graph.segment(bridge.travel(v.travel)),
                      !bridge.graph.remainingLegIsDry(bridge.travel(v.travel), leg) {
                routeNote = "前方湖面阻隔，请重新指定可达的岸上目标"
            } else if canExplain && travelStatus == "blocked" {
                routeNote = autoReason.isEmpty ? "前方受阻或无外交通行权，暂停待命" : "受阻停步 · \(autoReason)"
            } else if blocked && statusStr != "fighting" {
                routeNote = "前方受阻，部队暂时停在原地"
            } else if withdrawalStopped {
                routeNote = autoReason
            } else if canExplain {
                if orderDec == "staging" { routeNote = "边境集结待发，兵力齐备后出击" }
                else if orderDec == "no-route" { routeNote = autoReason.isEmpty ? "暂缺符合通行权的路线，原地待命" : autoReason }
                else if orderDec == "waiting", !autoReason.isEmpty { routeNote = autoReason }
                else if orderDec == "guarding", autoReason.contains("都城") { routeNote = "都城告急，留守护卫都城" }
            }
            var x = GameState.Army(id: id, name: armyName, nation: nationIdxVal, troops: safeTroops, unit: unitKey,
                                   status: displayStatus, travel: travelStatus, province: provIdx,
                                   supplies: safeSupplies, morale: safeMorale, x: Float(rx), y: Float(ry),
                                   manual: isManual, destination: dest, mission: missionStr)
            if watched { x.watched = true }
            x.cityGate = moving ? verifiedGate : cityGate(dest, travel)
            x.reorganizing = isReorg
            if canExplain, orderDec == "attacking" || orderDec == "supporting" || orderDec == "guarding" || orderDec == "staging" { x.duty = orderDec }
            if hasBanners, let b = banners[id] { x.banner = b.kind; x.bannerMark = b.mark; x.commander = b.name }
            if UnitKinds.enabled, hasArmyCommanders, let cmd = MilitaryDoctrines.commander(r, armyId: id) {
                if x.commander == nil || x.commander?.isEmpty == true { x.commander = cmd.name }
                if x.banner == nil { x.banner = "general"; x.bannerMark = String(cmd.name.prefix(1)) }
                x.commanderRole = cmd.title
                x.commanderMilitary = cmd.military
                x.tacticTag = cmd.tacticTag
            } else if hasDoctrinesOrScenario {
                x.tacticTag = projection.doctrine ?? MilitaryDoctrines.doctrine(r, nationId: nid).shortTag
            }
            if reviewDays > 0, orderDec == "no-route" || orderDec == "waiting" || orderDec == "staging" || orderDec == "guarding" {
                let reason = routeNote ?? autoReason
                if !reason.isEmpty && !reason.contains("复核") {
                    routeNote = reason + (reviewDays <= 1 ? " · 一日内复查" : " · \(reviewDays) 日内复查")
                }
            }
            x.routeNote = routeNote
            // ETA is not the reason for an order. Never propagate stale "no route"
            // while a live convergence or a new target is taking the unit elsewhere.
            if !isManual, statusStr != "fighting", moving, let tr = travel, !tr.nodes.isEmpty {
                if statusStr == "retreating" {
                    if provinces.indices.contains(dest),
                       let reason = Self.liveOrderReason(autoRow, destination: provinces[dest].fieldString("id"),
                                                        retreat: true, tick: r.clock.tick.asInt) {
                        x.dispatchNote = "回撤 · " + reason
                    }
                } else if !convergence.isNull, let anchor = convergence[id].optionalString, !anchor.isEmpty,
                   anchor != id, !r.armyPositions.records[anchor].isNull {
                    x.duty = "converging"
                    x.dispatchNote = "正在向友军靠拢，抵达后再检查能否合编。"
                } else if dest >= 0, dest < provinces.count {
                    let endID = provinces[dest].fieldString("id")
                    if let live = Self.liveOrderReason(autoRow, destination: endID, retreat: false, tick: r.clock.tick.asInt) {
                        if autoRow.optFieldString("targetId") != endID ||
                            (autoRow.optFieldString("reason") != live && autoRow.orderReceipts.asArray.last?.source.optionalString != "auto") {
                            x.duty = nil
                        }
                        x.dispatchNote = live
                    } else {
                        x.duty = nil
                    }
                } else {
                    x.duty = nil
                }
            }
            x.full = fullVal
            // v16.4.0 航路参数化同步合同：行军且未交锋时提取前方固定折点、真实速度（地图单位/模拟日）与稳定路线指纹，供客户端 120Hz 自主沿路丝滑推演！
            if moving, statusStr != "fighting", let bridge, let tr = travel, tr.nodes.count > 1 {
                let g = bridge.graph
                let baseSp = cachedBaseSp ?? (forceSpeedArmies[id].base.optionalNumber ?? 0)
                let unitSp: Double
                if let sp = cachedUnitSp {
                    unitSp = sp
                } else {
                    let provId = a.fieldString("provinceId")
                    let pIdx = pi[provId] ?? -1
                    unitSp = ForceMotion.effectiveAppUnitSpeed(
                        r, armyId: id, nationId: nid, unitKey: unitKey,
                        provinceId: provId, provinceIndex: pIdx, soa: stateSoA, speedCtx: ensureSpeedCtx()
                    )
                }
                let curLeg = max(0, min(tr.nodes.count - 1, tr.leg))
                let curCell = tr.nodes[curLeg]
                let tickSpd = ForceMotion.armySpeed(base: baseSp, unitSpeed: unitSp, cell: curCell, graph: g, secondsPerTick: secPerTick)
                let unitsPerDay = Float((tickSpd * 120.0) / safeScale)
                if unitsPerDay.isFinite && unitsPerDay > 0.02 {
                    let contract = pathContractCache.contract(.army(id), travel: tr, centers: g.centers,
                        safeScale: safeScale, unitsPerDay: unitsPerDay, smooth: UnitKinds.enabled,
                        land: physicalLand ? g : nil)
                    x.pathHash = contract.hash
                    x.pathSpeed = contract.speed
                    x.pathPoints = contract.points
                }
            }
            if appTechActive {
                let br: Regimes.ArmyBranch
                if hasArmyBranches, let rawBr = armyBranchesObj[id].optionalString, let parsedBr = Regimes.ArmyBranch(rawValue: rawBr) {
                    br = parsedBr
                } else {
                    let role = UnitKinds.byKey[unitKey]?.role
                    if role == .elite { br = .guardCorps }
                    else if role == .cavalry || role == .horseArcher { br = .vanguard }
                    else if role == .archer || role == .crossbow || role == .elephant { br = .siege }
                    else if role == .shield || role == .spear { br = .garrison }
                    else { br = .field }
                }
                x.branch = br.rawValue
                let nq = projection
                let unitPow = UnitKinds.byKey[unitKey]?.power ?? 1.0
                let morScale = max(0.55, min(1.15, Double(safeMorale) / 85.0))
                x.equipTier = nq.milTech
                x.effectivePower = (Double(safeTroops) * unitPow * nq.quality * morScale).rounded()
                // 跨海登船状态、两栖抢滩与海外断补标记（地图直接渲染，推流精简帧必须保留）
                x.embarked = (v.province == nil)
                if hasLandingDays, let ld = landingDaysObj[id].safeOptionalInt, ld > 0 {
                    x.landingDays = ld
                }
                if hasSeaSupplyCut, seaSupplyCutObj[id].isTruthy {
                    x.seaSupplyCut = true
                }
                // v39.2.9：复用前置 autoRow 与按国预计算 nationAITalent，零重复查表与零每军 AIProfile 重算
                if !autoRow.isNull {
                    if let stTag = autoRow.optFieldString("aiStateTag"), !stTag.isEmpty {
                        x.aiStateLabel = stTag
                    }
                    if let tx = autoRow.optFieldNumber("aiTargetX"), let ty = autoRow.optFieldNumber("aiTargetY"), tx.isFinite && ty.isFinite {
                        x.aiTargetX = Float(tx / safeScale)
                        x.aiTargetY = Float(ty / safeScale)
                        x.aiLineKind = autoRow.aiLineKind.safeOptionalInt ?? 1
                    }
                }
                x.aiTalent = projection.talent
                if hasArmyTactics {
                    let tRec = armyTacticsObj[id]
                    if !tRec.isNull {
                        if let rawF = tRec.optFieldString("formation"), let form = ArmyTactics.Formation(rawValue: rawF), form != .standard {
                            x.formation = form.rawValue
                        }
                        if let rawO = tRec.optFieldString("order"), let fld = ArmyTactics.FieldOrder(rawValue: rawO), fld != .normal {
                            x.fieldOrder = fld.rawValue
                        }
                    }
                }
                let onOwnLand = onOwnLandNow
                if !slim {
                    if onOwnLand && x.province >= 0 && x.seaSupplyCut != true && nationIdxVal >= 0 {
                        // 本国实控领土上的部队恒为 0 跳粮道，零 BFS 直算！
                        x.supplyState = (rawSupply < 22 ? ArmyTactics.SupplyState.strained : ArmyTactics.SupplyState.full).rawValue
                        x.supplyOriginProvince = x.province
                    } else {
                        // 只共享路线。相同驻地的军团余粮和断航状态不同，必须分别判定。
                        var ctx = ensureSupplyCtx()
                        let sup = ArmyTactics.supplyStatus(r, army: a, provinceIndex: x.province >= 0 ? x.province : nil, ctx: &ctx, includeReason: false)
                        lazySupplyCtx = ctx
                        x.supplyState = sup.state.rawValue
                        x.supplyOriginProvince = sup.originProvince
                    }
                }
                // 本国实控领土上的部队不会被敌军合围（除非本土飞地断绝首都/港口连通补给）
                if isKernelEncircled {
                    x.encircled = true
                } else if !onOwnLand && x.province >= 0 {
                    if let soa = stateSoA, nationIdxVal >= 0 && nationIdxVal < soa.nationCount && x.province < soa.provinceCount {
                        if soa.isProvinceEncircled(r, nationIdx: nationIdxVal, provIdx: x.province) {
                            x.encircled = true
                        }
                    } else {
                        var ctx = ensureSupplyCtx()
                        if ArmyTactics.isEncircled(r, army: a, provinceIndex: x.province, ctx: &ctx) {
                            x.encircled = true
                        }
                        lazySupplyCtx = ctx
                    }
                }
                if !slim {
                    let ns = nationStatic[nid]
                    let blKey = nid + "|" + br.rawValue
                    if let cachedBL = branchLabelCache[blKey] {
                        x.branchLabel = cachedBL
                    } else {
                        let cult = ns != nil ? ns!.culture : r.civilization.nations[nid].cultureId.optionalString
                        let pol = ns != nil ? ns!.polity : r.civilization.nations[nid].polity.optionalString
                        let stId = ns?.styleId ?? Regimes.style(r, nid).id
                        let computed = LocalizationEngine.branchLabel(branch: br.rawValue, culture: cult, polity: pol, style: stId)
                        branchLabelCache[blKey] = computed
                        x.branchLabel = computed
                    }
                    x.branchNote = br.roleNote
                    if hasGroups, let grp = armyGroupsMap[id] {
                        x.armyGroup = grp.name
                        x.groupBonus = grp.totalBonusPct
                        x.groupComposition = grp.composition
                        x.groupSynergy = grp.synergyLabel.isEmpty ? nil : grp.synergyLabel
                    }
                    if let wgText = ns?.warGodText {
                        x.warGodAura = wgText
                    }
                    if hasRecords {
                        let vet = ArmyTactics.veterancyInfo(r, armyId: id, nationId: nid, isRepublicanOverride: ns?.isRepublican)
                        x.veterancy = vet.rank
                        x.veterancyLabel = vet.label
                    } else {
                        x.veterancy = 0
                        x.veterancyLabel = "新募"
                    }
                    if let cmd = ns?.activeCmd {
                        if x.commander == nil || x.commander?.isEmpty == true { x.commander = cmd.name }
                        x.commanderRole = cmd.roleTitle
                        x.commanderMilitary = cmd.military
                        x.commanderBonusPct = cmd.combatBonusPct
                        x.commanderTraits = cmd.traits
                    }
                }
            }
            if let k = cacheStaticKey {
                let nq = projection
                let unitPow = UnitKinds.byKey[unitKey]?.power ?? 1.0
                armyViewCache[id] = ArmyViewCacheEntry(
                    travelRecord: v.travel,
                    key: k,
                    row: x,
                    point: (rx, ry),
                    unitPow: unitPow,
                    nationQual: nq.quality,
                    rawSupplyLow: rawSupply < 22
                )
            }
            return x
        }
        Profile.since("s.a.rows", tArmiesRows)
        if appTechActive && !slim, let hit = nationDisplayCache, branchLabelCache.count > hit.branchLabels.count {
            nationDisplayCache = (hit.key, hit.rows, branchLabelCache)
        }
        Profile.since("s.armies", tArmies)
        let tFleets = Profile.mark()
        // Fleets at their actual sea points and the harbour ports (open-sea worlds; empty otherwise).
        var fleetRows = [GameState.Fleet](), fleetPoint = [(Double, Double)]()
        if let bridge, !r.navy.isNull, !r.navy.fleets.isNull, r.navy.fleets.length > 0 {
            let manualFleets = r.voyages.manualFleets.length == 0 ? Set<String>() : Set(r.voyages.manualFleets.asArray.map(\.asString))
            let portById: [String: Naval.Port]
            if let seaPorts = Naval.sea?.ports, !seaPorts.isEmpty {
                let firstId = seaPorts[0].id
                if let hit = viewPortCache, hit.count == seaPorts.count && hit.firstId == firstId {
                    portById = hit.byId
                } else {
                    var built = [String: Naval.Port](minimumCapacity: seaPorts.count)
                    for p in seaPorts { built[p.id] = p }
                    viewPortCache = (seaPorts.count, firstId, built)
                    portById = built
                }
            } else {
                portById = [:]
            }
            let fleetPosRecords = r.fleetPositions.records
            let navalAutoFleets = r.navalAutonomy.isNull ? JS.null : r.navalAutonomy.fleets
            let maritimeHulls = r.maritime.hulls
            let escortingFleetsObj = regimesObj.isNull ? JS.null : regimesObj.escortingFleets
            let blockadingFleetsObj = regimesObj.isNull ? JS.null : regimesObj.blockadingFleets
            let repairingFleetsObj = regimesObj.isNull ? JS.null : regimesObj.repairingFleets
            let hasEscortingFleets = !escortingFleetsObj.isNull && escortingFleetsObj.objectCount > 0
            let hasBlockadingFleets = !blockadingFleetsObj.isNull && blockadingFleetsObj.objectCount > 0
            let hasRepairingFleets = !repairingFleetsObj.isNull && repairingFleetsObj.objectCount > 0
            for fl in r.navy.fleets.asArray where fl.fieldString("status") != "lost" {
                let id = fl.fieldString("id"), rec = fleetPosRecords[id]
                if rec.isNull { continue }
                let fTravelParsed = bridge.travel(rec)
                let p = bridge.graph.location(fTravelParsed).point, row = navalAutoFleets.isNull ? JS.null : navalAutoFleets[id]
                let port = row.isNull ? nil : row.optFieldString("assignedPortId").flatMap { portById[$0] }
                var at = (p.x, p.y)
                let fleetClash = clash.isEmpty ? nil : clash[Daily.key("fleet", id)]
                if let m = fleetClash {
                    let cx = m.x / m.n, cy = m.y / m.n, dx = at.0 - cx, dy = at.1 - cy, d = (dx * dx + dy * dy).squareRoot()
                    at = d > halfIcon ? (cx + dx / d * halfIcon, cy + dy / d * halfIcon) : at
                }
                let rawFx = (at.0 / safeScale).isFinite ? at.0 / safeScale : 0.0
                let rawFy = (at.1 / safeScale).isFinite ? at.1 / safeScale : 0.0
                // v16.4.0：取消舰队推流 0.1 阶梯粗量化（与陆军一致保留亚像素精度）+ 注入舰队航路参数化合同！
                let fx = rawFx
                let fy = rawFy
                fleetPoint.append((fx, fy))
                let rawDecision = row.isNull ? "" : row.optFieldString("decision") ?? ""
                let decision = fleetClash != nil ? "busy" : rawDecision
                let fnid = fl.fieldString("nationId")
                let fStatusStr = fl.fieldString("status")
                let recStatusStr = rec.fieldString("status")
                let fShips = fl.fieldNumber("ships")
                var flRow = GameState.Fleet(id: id, name: fl.fieldString("name"), nation: ni[fnid] ?? -1, ships: Int(fShips), crew: Int(fl.fieldNumber("crew")), food: Int(fl.fieldNumber("food")),
                                            hull: fShips > 0 ? (maritimeHulls[id].optionalNumber ?? 0) / (fShips * 100) : 0,
                                            status: fStatusStr, travel: recStatusStr, x: Float(fx), y: Float(fy),
                                            decision: decision, reason: slim ? "" : (row.isNull ? "" : row.optFieldString("reason") ?? ""),
                                            port: port.flatMap { pi[$0.provinceId] } ?? -1, manual: manualFleets.contains(id), patrol: fl.patrol.optionalBool ?? false)
                if let day = fl.lastRationDay.safeOptionalInt, day == w.day.asInt,
                   let crewDue = fl.lastRationCrewDemand.safeOptionalInt,
                   let used = fl.lastRationConsumed.optionalNumber, used.isFinite,
                   let grain = fl.lastRationReceived.optionalNumber, grain.isFinite {
                    flRow.rations = .init(day: day, portID: fl.lastRationPort.optionalString,
                                          portGrain: grain, crewUsed: used, crewDue: crewDue,
                                          passageID: fl.rationPassage.optionalString,
                                          passengerDue: fl.rationPassengersDue.safeOptionalInt ?? 0,
                                          passengerPaid: fl.rationPassengersPaid.safeOptionalInt ?? 0)
                }
                if fl.fieldBool("watchedByPlayer") { flRow.watched = true }
                if recStatusStr == "moving" && fleetClash == nil {
                    if fTravelParsed.nodes.count > 1 {
                        // v17.1.0 修复：舰队航路契约速度与 RunWindow.swift:491 真实物理速度精确对齐（2.2 × mapUnitsPerNativeUnit × secPerTick × 120 / scale），
                        // 彻底终结旧版误读不存在键回退 24.0 导致舰队以 6.55× 超速狂飙并在回拉阈值处高频闪现的恶性 Bug！
                        let fleetTickSpd = Native.fr(2.2) * ForceMotion.mapUnitsPerNativeUnit * secPerTick
                        let fleetUnitsPerDay = Float((max(0.05, fleetTickSpd) * 120.0) / safeScale)
                        if fleetUnitsPerDay.isFinite && fleetUnitsPerDay > 0.02 {
                            let contract = pathContractCache.contract(.fleet(id), travel: fTravelParsed,
                                centers: bridge.graph.centers, safeScale: safeScale, unitsPerDay: fleetUnitsPerDay,
                                smooth: UnitKinds.enabled)
                            flRow.pathHash = contract.hash
                            flRow.pathSpeed = contract.speed
                            flRow.pathPoints = contract.points
                        }
                    }
                }
                if UnitKinds.enabled && !regimesObj.isNull {
                    if hasEscortingFleets && escortingFleetsObj[id].isTruthy { flRow.escorting = true }
                    if hasBlockadingFleets && blockadingFleetsObj[id].isTruthy { flRow.blockading = true }
                    if hasRepairingFleets && repairingFleetsObj[id].isTruthy { flRow.repairActive = true }
                    if !row.isNull {
                        if let stTag = row.optFieldString("aiStateTag"), !stTag.isEmpty { flRow.aiStateLabel = stTag }
                        if let rTag = row.optFieldString("aiRoleTag"), !rTag.isEmpty { flRow.aiRoleTag = rTag }
                        if let tx = row.optFieldNumber("aiTargetX"), let ty = row.optFieldNumber("aiTargetY"), tx.isFinite && ty.isFinite {
                            flRow.aiTargetX = Float(tx / safeScale)
                            flRow.aiTargetY = Float(ty / safeScale)
                            flRow.aiLineKind = row.aiLineKind.safeOptionalInt ?? 1
                        }
                    }
                    flRow.aiTalent = ni[fnid].flatMap { projections.indices.contains($0) ? projections[$0].talent : nil } ?? Int(AIProfile.evaluate(r, nationId: fnid, soa: stateSoA).militaryTalent.rounded())
                    if !slim {
                        let meta = MaritimeWarfare.fleetMeta(r, fleet: fl)
                        flRow.mission = meta.mission.rawValue
                        flRow.heavy = meta.heavy
                        flRow.light = meta.light
                        flRow.gunboats = meta.gunboats
                        flRow.admiral = meta.admiralName
                        flRow.admiralBonus = meta.admiralBonus > 0 ? meta.admiralBonus : nil
                        flRow.admiralSkill = meta.admiralSkill?.rawValue
                        flRow.admiralSkillLabel = meta.admiralSkill?.label
                        flRow.admiralSkillNote = meta.admiralSkill?.note
                        flRow.experience = meta.rank > 0 ? meta.rank : nil
                        if let dockId = fl.dockId.optionalString, let dockPort = portById[dockId] {
                            flRow.dockLevel = SeaDominion.shipyardLevel(r, provinceId: dockPort.provinceId)
                        } else if let portObj = port {
                            flRow.dockLevel = SeaDominion.shipyardLevel(r, provinceId: portObj.provinceId)
                        }
                    }
                }
                fleetRows.append(flRow)
                if !carrierRows.isEmpty, let index = carrierRows[id],
                   fl.optFieldString("passageArmyId") == journeys[index].armyId,
                   fl.optFieldString("passageId") == journeys[index].id,
                   requests[journeys[index].armyId].optFieldString("nation") == fnid,
                   CarrierTransit.owns(r, fl) {
                    journeys[index].fleetId = id
                    journeys[index].capacity = CarrierTransit.capacity(fl)
                }
            }
        }
        Profile.since("s.fleets", tFleets)
        let tStatic = Profile.mark()
        // 造舰 / 圣地 / 要塞 / 奇观 / 古迹 / 港口（低频变化，当 omitStatic == true 时直接留空由客户端沿用上帧）。
        var yards: [GameState.Yard]?
        var holy: [GameState.Holy]?
        var forts: [Int]?
        var wonderProvs: [Int]?
        var ruinProvs: [Int]?
        var ports: [GameState.Port]?
        if !omitStatic {
            var yardList = [GameState.Yard]()
            if !r.navy.isNull, !r.navy.fleets.isNull {
                for fl in r.navy.fleets.asArray {
                    if let left = Shipyards.remaining(r, fl) {
                        yardList.append(GameState.Yard(name: fl.name.asString, nation: ni[fl.nationId.asString] ?? -1, months: left.rounded(.up)))
                    }
                }
            }
            if !r.regimes.isNull, !r.regimes.shipyard.isNull, !r.regimes.shipyard.orders.isNull {
                for ord in r.regimes.shipyard.orders.asArray {
                    let nIdx = ni[ord.nation.asString] ?? -1
                    let h = ord.heavy.asInt, l = ord.light.asInt, g = ord.gunboats.asInt
                    let label = "排产新舰（主\(h)/轻\(l)/炮\(g)）"
                    yardList.append(GameState.Yard(name: label, nation: nIdx, months: max(1, (ord.monthsLeft.optionalNumber ?? 1).rounded(.up))))
                }
            }
            if !yardList.isEmpty { yards = yardList }
            // 圣地: each faith's holy province.
            holy = Regimes.holyProvinces(r, soa: stateSoA).map { GameState.Holy(religion: $0.religion, province: $0.province) }
            // 要塞: provinces whose city defence is level three or more (a fortress mark on the map).
            var fortList = [Int]()
            if let soa = stateSoA {
                let upperRefs = soa.ensureDiplomacyProvRefs(r).upperProvs
                let lim = min(provinces.count, upperRefs.count)
                for i in 0..<lim {
                    if (upperRefs[i].optFieldNumber("storedDefense") ?? 1) >= 3 { fortList.append(i) }
                }
            } else {
                let upperProvs = r.upperCombat.provinces
                for i in 0..<provinces.count {
                    let pid = provinces[i].fieldString("id")
                    if (upperProvs[pid].storedDefense.optionalNumber ?? 1) >= 3 { fortList.append(i) }
                }
            }
            forts = fortList
            // 已建成奇观与已发掘古迹所在州索引（在舆图上绘制金顶古阁与古铜青玉星碑）
            var wList = [Int]()
            var rList = [Int]()
            if UnitKinds.enabled && !r.regimes.isNull && r.regimes.enabled.isTruthy {
                if !r.regimes.wonders.isNull {
                    for (_, row) in r.regimes.wonders.objectEntries where row.status.optionalString == "done" {
                        if let pid = row.provinceId.optionalString, let idx = pi[pid] { wList.append(idx) }
                    }
                }
                if !r.regimes.expeditions.isNull {
                    for (sid, row) in r.regimes.expeditions.objectEntries where row.status.optionalString == "done" {
                        let idx = GrandSystems.anchorProvinceIndex(r, siteId: sid)
                        if idx >= 0 && idx < provinces.count { rList.append(idx) }
                    }
                }
            }
            wList.sort(); rList.sort()
            wonderProvs = wList.isEmpty ? nil : wList
            ruinProvs = rList.isEmpty ? nil : rList
        }
        // Fleets and the harbour ledger must come from the same tick on local steps.
        // Network delta frames still omit the whole group when requested.
        if !omitStatic || refreshPorts {
            let portCtrlPorts = r.portControl.isNull ? JS.null : r.portControl.ports
            let blockadedObj = (!r.regimes.isNull && !r.regimes.blockadedPorts.isNull) ? r.regimes.blockadedPorts : JS.null
            let trafficIndex: Naval.BerthIndex? = {
                guard UnitKinds.enabled, r.regimes.enabled.isTruthy, let bridge = Armies.bridge,
                      let sea = Naval.sea, !sea.ports.isEmpty else { return nil }
                return Naval.BerthIndex(r, bridge: bridge, sea: sea)
            }()
            ports = (Naval.sea?.ports ?? []).compactMap { port -> GameState.Port? in
                guard let q = pi[port.provinceId] else { return nil }
                let c = portCtrlPorts.isNull ? JS.null : portCtrlPorts[port.provinceId]
                let blk: Bool
                if UnitKinds.enabled {
                    if c.isNull {
                        blk = false
                    } else if !blockadedObj.isNull && blockadedObj[port.provinceId].isTruthy {
                        blk = true
                    } else {
                        let ownerStr = c.landOwnerId.optionalString ?? ""
                        let occStr = c.occupierId.optionalString ?? ownerStr
                        if !ownerStr.isEmpty && occStr != ownerStr {
                            blk = stateSoA?.isAtWar(ownerStr, occStr) ?? (Wars.relation(r, ownerStr, occStr)?.status.asString == "war")
                        } else {
                            blk = false
                        }
                    }
                } else {
                    blk = false
                }
                let dLvl = UnitKinds.enabled ? SeaDominion.shipyardLevel(r, provinceId: port.provinceId) : 1
                let px = (port.center.x / safeScale).isFinite ? Float(port.center.x / safeScale) : 0
                let py = (port.center.y / safeScale).isFinite ? Float(port.center.y / safeScale) : 0
                var item = GameState.Port(province: q, x: px, y: py, owner: c.isNull ? -1 : ni[c.landOwnerId.asString] ?? -1,
                                      occupier: c.isNull ? -1 : ni[c.occupierId.asString] ?? -1, value: c.isNull ? 100 : c.value.asNumber.rounded(),
                                      blockaded: blk ? true : nil, shipyardLevel: dLvl)
                if let trafficIndex, let bridge = Armies.bridge, let sea = Naval.sea {
                    item.id = port.id
                    item.traffic = Naval.traffic(r, for: port, bridge: bridge, sea: sea, index: trafficIndex)
                }
                if item.occupier >= 0, item.occupier != item.owner, let nation = c.occupierId.optionalString {
                    if blockadedObj[port.provinceId].isTruthy {
                        item.landingStatus = "实控方港外受封锁，海上接应中断"
                    } else if c.fieldNumber("value") < 15 {
                        item.landingStatus = "港口控制尚未稳定"
                    } else if r.regimes.playerNationId.optionalString == nation {
                        item.landingStatus = "等待玩家指令"
                    } else if let plan = r.regimes.taskForces[nation].asArray.first(where: {
                        $0.capturedHarbour.isTruthy && $0.targetProvId.optionalString == port.provinceId &&
                        ($0.expiresDay.safeOptionalInt ?? -1) >= w.day.asInt
                    }) {
                        if let reason = plan.waiting.optionalString { item.landingStatus = reason }
                        else if plan.phase.optionalString == "securing_sea" { item.landingStatus = "等待航路畅通" }
                        else { item.landingStatus = "正在集结" }
                    }
                }
                return item
            }
        }
        Profile.since("s.static", tStatic)
        let tWars = Profile.mark()
        let contacts: [[Int]]
        let seaBattles: [[Double]]
        if pairs.isEmpty {
            contacts = []
            seaBattles = []
        } else {
            var forceIndex = [String: Int](minimumCapacity: space.count)
            for (i, v) in space.enumerated() { forceIndex[Daily.key("army", v.army.fieldString("id"))] = i }
            contacts = pairs.compactMap { p -> [Int]? in
                guard let a = forceIndex[p.fieldString("a")], let b = forceIndex[p.fieldString("b")] else { return nil }
                return [a, b]
            }
            // 海上会战（含交锋双方国家、舰队战力与炮击位置，供渲染层绘制双国战力条、舷炮对射与海浪冲击环）。
            let hasFleetPair = pairs.contains { $0.fieldString("a").hasPrefix("[\"fleet") || $0.fieldString("b").hasPrefix("[\"fleet") }
            if hasFleetPair {
                var forcePoint = [String: (Double, Double)](minimumCapacity: space.count + fleetRows.count)
                var forceNation = [String: Int](minimumCapacity: space.count + fleetRows.count)
                var forceStrength = [String: Int](minimumCapacity: space.count + fleetRows.count)
                for (i, v) in space.enumerated() {
                    let k = Daily.key("army", v.army.fieldString("id"))
                    forcePoint[k] = armyPoint[i]
                    forceNation[k] = armyRows[i].nation
                    forceStrength[k] = max(1, armyRows[i].troops)
                }
                for (i, f) in fleetRows.enumerated() {
                    let k = Daily.key("fleet", f.id)
                    // Fleet and army keys may share a numeric suffix. Assign separate
                    // slots for just this snapshot, after projecting land contacts.
                    forceIndex[k] = space.count + i
                    forcePoint[k] = fleetPoint[i]
                    forceNation[k] = f.nation
                    let strength = (Double(max(1, f.ships)) * 200 * max(0.15, f.hull)).rounded()
                    forceStrength[k] = max(50, Int(exactly: strength) ?? 50)
                }
                seaBattles = pairs.compactMap { p -> [Double]? in
                    let ka = p.fieldString("a"), kb = p.fieldString("b")
                    guard ka.hasPrefix("[\"fleet") || kb.hasPrefix("[\"fleet"), let a = forcePoint[ka], let b = forcePoint[kb] else { return nil }
                    guard let ia = forceIndex[ka], let ib = forceIndex[kb], ia != ib else { return nil }
                    let na = Double(forceNation[ka] ?? -1), nb = Double(forceNation[kb] ?? -1)
                    let sa = Double(forceStrength[ka] ?? 100), sb = Double(forceStrength[kb] ?? 100)
                    return [(a.0 + b.0) / 2, (a.1 + b.1) / 2, na, nb, sa, sb, a.0, a.1, b.0, b.1,
                            Double(ia), Double(ib)]
                }
            } else {
                seaBattles = []
            }
        }
        let activeCampaigns = r.nativeWars.campaigns.asArray.filter { $0.endedTick.isNull }
        let wars: [GameState.War]
        if activeCampaigns.isEmpty {
            wars = []
        } else {
            let stateNation = Dictionary(r.nativeWars.nationIds.asArray.map { ($0[0].asInt, $0[1].asString) },
                                         uniquingKeysWith: { first, _ in first })
            let activeWarIds = Set(activeCampaigns.map { $0.id.asInt })
            var declByWarId = [Int: JS](minimumCapacity: activeWarIds.count)
            for decl in r.nativeDiplomacy.declarations.asArray {
                let wid = decl.warId.asInt
                if activeWarIds.contains(wid), declByWarId[wid] == nil { declByWarId[wid] = decl }
            }
            wars = activeCampaigns.map { c -> GameState.War in
                let d = declByWarId[c.id.asInt], goal = d.flatMap { $0.goals.asArray.first }
                // War goals' claimed provinces with their claimant (WarClaimAnimationManager).
                let claims = c.goals.asArray.flatMap { g -> [GameState.Claim] in
                    guard !g.scope.isNull, !g.scope.provinceIds.isNull else { return [] }
                    let claimant = stateNation[g.beneficiary.safeOptionalInt ?? -1].flatMap { ni[$0] } ?? -1
                    return g.scope.provinceIds.asArray.compactMap { n -> GameState.Claim? in
                        let index = n.asInt - 1
                        guard provinces.indices.contains(index) else { return nil }
                        return GameState.Claim(province: index, nation: claimant)
                    }
                }
                var x = GameState.War(id: c.id.asInt, attacker: c.attacker.optionalString.flatMap { ni[$0] } ?? -1, defender: c.defender.optionalString.flatMap { ni[$0] } ?? -1,
                                      casusBelli: d.map { DeclarationText.casusBelli($0.casusBelliId.asInt) } ?? "",
                                      goal: goal.map { g in DeclarationText.goal(g.type.asInt, g.scope.isNull || g.scope.provinceIds.isNull ? 0 : g.scope.provinceIds.length) } ?? "",
                                      startDay: Int((c.openedTick.asNumber / 120).rounded(.down)),
                                      participants: c.participants.asArray.map { p in GameState.Participant(nation: stateNation[p.stateId.asInt].flatMap { ni[$0] } ?? -1, side: p.side.asInt) })
                x.claims = claims
                return x
            }
        }
        Profile.since("s.wars", tWars)
        Profile.measure("s.arrows") { battleArrows.update(r, day: w.day.asInt, soa: stateSoA) }
        let arrows = battleArrows.all.map { a in [Double(a.source), Double(a.target), Double(a.attacker), Double(a.defender), a.start.x / safeScale, a.start.y / safeScale, a.control.x / safeScale, a.control.y / safeScale, a.end.x / safeScale, a.end.y / safeScale] }
        let events = r.chronicle.entries.asArray.suffix(slim ? 8 : 30).map { e in
            GameState.Event(day: e.day.asInt, text: e.text.optionalString ?? "", kind: e.kind.optionalString ?? "", province: e.place.id.optionalString.flatMap { pi[$0] })
        }
        if appTechActive, !contacts.isEmpty {
            bridge?.battleFactors.attach(r, to: &armyRows, contacts: contacts, owners: owners)
        }
        var out = GameState(day: w.day.asInt, date: date, owners: owners, labels: labelBoxes, nations: nationRows, armies: armyRows, wars: wars, sieges: sieges, events: events)
        out.fleets = fleetRows; out.yards = yards; out.ports = ports; out.forts = forts; out.holy = holy
        if appTechActive {
            out.battleNotices = BattleNoticeJournal.snapshot(r, provinces: pi)
            let records = regimesObj.closedPassages
            if !journeys.isEmpty || !previousJourneys.isEmpty || records.optionalArray?.isEmpty == false {
                out.passages = PassageProjection.ledger(active: journeys, previous: previousJourneys,
                                                        records: records, provinces: pi)
            }
        }
        out.wonders = wonderProvs
        out.ruins = ruinProvs
        // 汇总当前持续中的天时与灾异州郡（暴雪/大旱/洪涝/瘟疫/丰年），供地图 GPU 着色与天气粒子实时呈现
        var wzs = [GameState.WeatherZone]()
        if !r.regimes.isNull, !r.regimes.disasters.isNull {
            var seenWZ = Set<Int>()
            for d in r.regimes.disasters.asArray {
                let raw = d.kind.asString
                let norm = raw == "famine" ? "drought" : raw
                for pid in d.provinces.asArray {
                    if let pIdx = pi[pid.asString], seenWZ.insert(pIdx).inserted {
                        wzs.append(GameState.WeatherZone(province: pIdx, kind: norm))
                    }
                }
            }
        }
        out.weatherZones = wzs.isEmpty ? nil : wzs
        out.contacts = contacts; out.arrows = arrows; out.seaBattles = seaBattles; out.era = era; out.yearOffset = yearOffset
        if UnitKinds.enabled && !r.regimes.isNull && r.regimes.enabled.isTruthy {
            let eraObj = EraMilitarySystem.currentEra(r)
            out.historicalEra = eraObj.rawValue
            if !r.regimes.historicalScenarioId.isNull {
                out.historicalRoute = HistoricalEvents.isHistoricalRoute(r) ? "historical" : "sandbox"
                out.pendingHistoricalEvent = HistoricalEvents.pendingModal(r)
            }
            if !r.regimes.hoi4.isNull {
                let h = r.regimes.hoi4
                let wt = h.worldTension.optionalNumber ?? 0.0
                out.worldTension = Int(max(0.0, min(100.0, wt.isFinite ? wt : 0.0)).rounded())
                if let p = h.lastNukeProvince.optionalNumber, p.isFinite, Int(p) >= 0 {
                    out.lastNukeProvince = Int(p)
                    out.lastNukeDay = h.lastNukeDay.optionalNumber.map { $0.isFinite ? Int($0) : 0 } ?? 0
                }
            }
            let airSnap = AirForceKernel.snapshotOverlays(r, provIndex: pi, nationIndex: ni, scale: safeScale)
            out.airbases = airSnap.bases.isEmpty ? nil : airSnap.bases
            out.airSorties = airSnap.sorties.isEmpty ? nil : airSnap.sorties
            func departure(_ item: JS, includeCount: Bool) -> GameState.ArmyRemoval? {
                guard let id = item.id.optionalString, !id.isEmpty, let day = item.day.safeOptionalInt,
                      day >= 0, day <= w.day.asInt else { return nil }
                return GameState.ArmyRemoval(id: id, name: item.name.optionalString ?? "",
                    nation: ni[item.nationId.optionalString ?? ""] ?? -1,
                    unit: item.unit.optionalString ?? "Infantry",
                    province: pi[item.provinceId.optionalString ?? ""] ?? -1,
                    day: day, reason: item.reason.optionalString ?? "combat",
                    targetName: item.targetName.optionalString, targetId: item.targetId.optionalString,
                    strength: includeCount ? item.strength.safeOptionalInt : nil)
            }
            if !r.regimes.armyRemovals.isNull {
                let cutoffDay = w.day.asInt - 10
                let rows = r.regimes.armyRemovals.asArray.suffix(36).compactMap { item in
                    item.day.asInt >= cutoffDay ? departure(item, includeCount: false) : nil
                }
                if !rows.isEmpty { out.removedArmies = rows }
            }
            if includeTransfers && !r.regimes.mergeHistory.isNull {
                let records = r.regimes.mergeHistory.asArray
                if !records.isEmpty {
                    out.mergeHistory = records.suffix(Daily.transferLimit).compactMap { departure($0, includeCount: true) }
                    out.mergeArchiveThroughDay = r.regimes.mergeArchiveThroughDay.safeOptionalInt
                }
            }
        }
        return out
    }

}

/// The army record stays idle between siege pulses. Only its display status
/// changes. The order, movement, gate access and contact logic use the raw state.
struct SiegeRoster {
    private var attackers = [Int: Int]()

    init(_ sieges: [GameState.Siege], owners: [Int], nations: [GameState.Nation]) {
        for siege in sieges {
            let p = siege.province
            guard attackers[p] == nil, siege.progress.isFinite,
                  owners.indices.contains(p), owners[p] == siege.nation,
                  nations.indices.contains(siege.nation), let attacker = siege.attacker,
                  nations.indices.contains(attacker), attacker != siege.nation,
                  nations[attacker].enemies.contains(siege.nation) else { continue }
            attackers[p] = attacker
        }
    }

    func status(_ raw: String, nation: Int, province: Int, force: Armies.Located,
                run: JS, bridge: ForceBridge?) -> String {
        guard raw == "idle", !attackers.isEmpty, attackers[province] == nation,
              let bridge, RunWindow.atCity(run, force, bridge: bridge) else { return raw }
        return "sieging"
    }
}

/// 一个世界内地图中心点不可变。用完整节点判定几何能否复用，进度与速度不改变路线身份。
struct RouteGeometryCache {
    enum Key: Hashable {
        case army(String)
        case fleet(String)
    }
    private struct Entry {
        let nodes: [Int]
        let destination: TravelPoint?
        let scale: Double
        let smooth: Bool
        let leg: Int
        let origin: TravelPoint
        let shore: Bool
        let crossed: Bool
        let routeHash: UInt32
        let hash: UInt32
        let points: [Float]
    }
    private var records = [Key: Entry]()
    var count: Int { records.count }

    /// A short preview may omit a headland, and a spline can bow into a lake.
    /// When either happens, send a moving window of real gates and centres.
    /// Do not append a distant destination across the remaining bends.
    static func bankTurns(_ preview: [Float], travel: ArmyTravel, graph: TravelGraph,
                          scale: Double) -> [Float]? {
        guard graph.lakes != nil, !preview.isEmpty, scale.isFinite, scale > 0,
              let first = graph.segment(travel), !graph.isSea(first.a), !graph.isSea(first.b) else { return nil }
        var from = travel.crossed ? first.gate : first.start
        for i in stride(from: 0, to: preview.count - 1, by: 2) {
            let to = TravelPoint(x: Double(preview[i]) * scale, y: Double(preview[i + 1]) * scale)
            if graph.crossesLake(from, to) ||
                (i == 0 && !travel.crossed && graph.crossesLake(first.gate, to)) {
                var segment = travel
                var real = [Float]()
                real.reserveCapacity(40)
                var current = graph.location(travel).point
                func append(_ p: TravelPoint) -> Bool {
                    guard !graph.crossesLake(current, p) else { return false }
                    let x = Float(p.x / scale), y = Float(p.y / scale)
                    guard x.isFinite && y.isFinite else { return false }
                    real.append(x); real.append(y)
                    current = p
                    return true
                }
                while real.count <= 36, let leg = graph.segment(segment),
                      !graph.isSea(leg.a), !graph.isSea(leg.b) {
                    if !segment.crossed && !append(leg.gate) { break }
                    guard append(leg.end), !leg.local else { break }
                    segment.leg += 1
                    segment.crossed = false
                }
                return real
            }
            from = to
        }
        return nil
    }

    mutating func contract(_ key: Key, travel: ArmyTravel, centers: [TravelPoint], safeScale: Double,
                           unitsPerDay: Float, smooth: Bool, land: TravelGraph? = nil) -> (hash: UInt32, speed: Float, points: [Float]) {
        let nodes = travel.nodes
        let count = nodes.count
        let speed = unitsPerDay.isFinite ? max(0.02, min(400.0, unitsPerDay)) : 1.0
        guard let lastNode = nodes.last else { return (0, speed, []) }
        let leg = min(count - 1, max(0, travel.leg))
        let shore = land?.lakes != nil
        let h: UInt32
        if let hit = records[key], hit.scale == safeScale, hit.smooth == smooth,
           hit.destination == travel.destination, hit.nodes == nodes, hit.shore == shore,
           !shore || hit.origin == travel.origin {
            if hit.leg == leg && (!shore || hit.crossed == travel.crossed) { return (hit.hash, speed, hit.points) }
            h = hit.routeHash
        } else {
            // 同一条路跨段仍使用同一标识。任意中间节点变化都参与计算，使增量同步能下发改道折点。
            var hash: UInt32 = 2166136261
            @inline(__always) func mix(_ v: UInt32) { hash = (hash ^ v) &* 16777619 }
            @inline(__always) func mixDouble(_ d: Double) {
                let bits = d == 0 ? 0 : d.bitPattern
                mix(UInt32(truncatingIfNeeded: bits))
                mix(UInt32(truncatingIfNeeded: bits >> 32))
            }
            mix(UInt32(clamping: count))
            for node in nodes { mix(UInt32(truncatingIfNeeded: node)) }
            mixDouble(safeScale)
            mix(smooth ? 1 : 0)
            if let dst = travel.destination { mixDouble(dst.x); mixDouble(dst.y) }
            h = hash == 0 ? 1 : hash
        }
        let startIdx = min(count - 1, leg + 1)
        var pts = [Float]()
        let remain = count - startIdx
        let maxWaypoints = 10
        pts.reserveCapacity(min(maxWaypoints, remain + 1) * 2)
        if remain > 0 {
            let strideStep = max(1, (remain + maxWaypoints - 2) / max(1, maxWaypoints - 1))
            var idx = startIdx
            while idx < count - 1 && (pts.count / 2) < (maxWaypoints - 1) {
                let c = nodes[idx]
                if centers.indices.contains(c) {
                    let pt = centers[c]
                    let mx = Float(pt.x / safeScale), my = Float(pt.y / safeScale)
                    if mx.isFinite && my.isFinite {
                        pts.append(mx); pts.append(my)
                    }
                }
                idx += strideStep
            }
        }
        // 始终精确落位最终目的地坐标
        let finalPt = travel.destination ?? (centers.indices.contains(lastNode) ? centers[lastNode] : nil)
        if let finalPt {
            let mx = Float(finalPt.x / safeScale), my = Float(finalPt.y / safeScale)
            if mx.isFinite && my.isFinite {
                let n = pts.count
                if n < 2 || abs(pts[n - 2] - mx) > 0.05 || abs(pts[n - 1] - my) > 0.05 {
                    pts.append(mx); pts.append(my)
                }
            }
        }
        let preview = (smooth && pts.count >= 6)
            ? SplineMovementKernel.smoothPathPoints(pts, subdivisions: 2, maxOutputPoints: 20)
            : pts
        var finalPts = preview
        var wireHash = h
        if shore, let land, let turns = Self.bankTurns(preview, travel: travel, graph: land, scale: safeScale) {
            finalPts = turns
            // The binary delta omits the points if the old key is reused.
            var hash = h ^ 0xa3b19d75
            for x in turns { hash = (hash ^ x.bitPattern) &* 16777619 }
            wireHash = turns.isEmpty ? 0 : (hash == 0 || hash == h ? (h == 1 ? 2 : 1) : hash)
        }
        // 按单条路线和总条数双重限制驻留。超长路线照常下发，但不让缓存持有整张路径。
        if count <= 512 {
            if records.count >= 2048 && records[key] == nil { records.removeAll(keepingCapacity: true) }
            records[key] = Entry(nodes: nodes, destination: travel.destination, scale: safeScale,
                                 smooth: smooth, leg: leg, origin: travel.origin, shore: shore,
                                 crossed: travel.crossed, routeHash: h, hash: wireHash, points: finalPts)
        } else {
            records[key] = nil
        }
        return (wireHash, speed, finalPts)
    }
}

/// Only actual bindings go into the port index. A planned province or route
/// cell is not evidence that a particular berth was assigned.
private enum PassageProjection {
    private static func field(_ value: JS, _ name: String) -> String? {
        guard let text = value.optFieldString(name), !text.isEmpty else { return nil }
        return text
    }

    // B09.4 航次簿。事件时间来自模拟时钟，旧记录缺字段时不补当前值。
    private static func time(_ raw: JS) -> Int? {
        guard let n = raw.optionalNumber, n.isFinite, n >= 0 else { return nil }
        return Int(exactly: n)
    }

    private static func entries(_ raw: JS, _ provinces: [String: Int]) -> [GameState.Passage.Entry] {
        let rows: [GameState.Passage.Entry] = (raw.optionalArray ?? []).suffix(8).compactMap { item in
            guard let stage = field(item, "stage") else { return nil }
            var event = GameState.Passage.Entry(stage: stage, reason: field(item, "reason"))
            event.tick = time(item.tick)
            event.fleetId = field(item, "fleetId")
            if event.fleetId != nil { event.fleetName = field(item, "fleetName") }
            event.portId = field(item, "portId")
            if event.portId != nil { event.portProvince = field(item, "portProvinceId").flatMap { provinces[$0] } }
            return event
        }
        // Equal ticks keep the order of the original notes. Partly undated old records
        // retain their source order since placing an undated event would be a guess.
        guard rows.count > 1, rows.allSatisfy({ $0.tick != nil }) else { return rows }
        return rows.sorted { ($0.tick ?? 0) < ($1.tick ?? 0) }
    }

    private static func newest(_ a: GameState.Passage, _ b: GameState.Passage) -> Bool {
        let lhs = a.lastTick ?? -1, rhs = b.lastTick ?? -1
        if lhs != rhs { return lhs > rhs }
        func serial(_ key: String?) -> Int {
            guard let key, key.hasPrefix("passage-") else { return -1 }
            return Int(key.dropFirst(8)) ?? -1
        }
        let i = serial(a.id), j = serial(b.id)
        if i != j { return i > j }
        if a.id != b.id { return (a.id ?? "") > (b.id ?? "") }
        return a.armyId < b.armyId
    }

    // The history array is immutable once published. Keep one weak-keyed projection
    // for fast local frames. A new game, save restore or append has a different array.
    private final class ArchiveMemo: @unchecked Sendable {
        let lock = NSLock()
        weak var source: JS?
        var rows = [GameState.Passage]()
    }
    private static let memo = ArchiveMemo()

    private static func closed(_ source: JS, provinces: [String: Int]) -> [GameState.Passage] {
        guard let records = source.optionalArray, !records.isEmpty else { return [] }
        memo.lock.lock()
        defer { memo.lock.unlock() }
        if memo.source === source { return memo.rows }
        var output = [GameState.Passage](), seen = Set<String>()
        for raw in records.suffix(CarrierTransit.archiveLimit).reversed() {
            guard let key = field(raw, "id"), let aid = field(raw, "armyId") else { continue }
            let history = entries(raw.history, provinces)
            guard let last = history.last, last.stage == "closed", seen.insert(key).inserted else { continue }
            var trip = GameState.Passage(id: key, armyId: aid, stage: "closed", reason: last.reason, history: history)
            trip.recordedArmyName = field(raw, "armyName")
            trip.originPortId = field(raw, "originPort")
            trip.destinationPortId = field(raw, "landedPortId")
            output.append(trip)
        }
        memo.source = source
        memo.rows = output.sorted(by: newest)
        return memo.rows
    }

    static func ledger(active: [GameState.Passage], previous: [GameState.Passage], records: JS,
                       provinces: [String: Int]) -> [GameState.Passage]? {
        let recent = closed(records, provinces: provinces)
        if active.isEmpty && previous.isEmpty { return recent.isEmpty ? nil : recent }
        var seen = Set<String>()
        var merged = active.sorted(by: newest).filter { seen.insert($0.ledgerKey).inserted }
        let history = previous.isEmpty ? recent : (recent + previous).sorted(by: newest)
        var count = 0
        for row in history where seen.insert(row.ledgerKey).inserted {
            merged.append(row)
            count += 1
            if count == CarrierTransit.archiveLimit { break }
        }
        return merged.isEmpty ? nil : merged
    }

    static func current(_ p: JS, army: String, nation: String, provinces: [String: Int]) -> GameState.Passage? {
        guard !army.isEmpty, !nation.isEmpty, field(p, "armyId") == army, field(p, "nation") == nation,
              let id = field(p, "id"), let stage = field(p, "stage"), stage != "closed" else { return nil }
        var history = entries(p.history, provinces)
        if let tick = time(p.createdTick), history.count < 8, !history.contains(where: { $0.stage == "requested" }),
           history.first?.tick.map({ tick <= $0 }) ?? true {
            history.insert(.init(stage: "requested", reason: nil, tick: tick), at: 0)
        }
        var trip = GameState.Passage(id: id, armyId: army, stage: stage, reason: field(p, "reason"), history: history)
        trip.originPortId = field(p, "originPort")
        trip.destinationPortId = field(p, "landedPortId") ?? field(p, "destinationPort")
        trip.originProvince = field(p, "embarkProvId").flatMap { provinces[$0] }
        if !p.returning.isTruthy {
            trip.plannedProvince = field(p, "targetProvId").flatMap { provinces[$0] }
        }
        trip.loaded = p.loaded.isTruthy
        return trip
    }

    static func previous(_ row: JS, army: String, provinces: [String: Int]) -> GameState.Passage? {
        let history = entries(row.lastPassage, provinces)
        guard !army.isEmpty, let last = history.last, last.stage == "closed" else { return nil }
        var trip = GameState.Passage(id: field(row, "lastPassageId"), armyId: army,
                                     stage: last.stage, reason: last.reason, history: history)
        if trip.id != nil {
            trip.originPortId = field(row, "lastPassageOrigin")
            trip.destinationPortId = field(row, "lastPassageDestination")
        }
        return trip
    }
}
