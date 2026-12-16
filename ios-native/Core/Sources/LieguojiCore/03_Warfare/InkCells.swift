import Foundation

/// 战争墨迹：沿地图的格子洇开的占领痕迹（1.23.0 起取代按圆形墨团落墨的 GPU 墨场）。
///
/// 1.19–1.22 的墨是以军队为圆心的高斯墨团：驻扎处是一个圆，行军处是一条等宽的管子，看上去像笔刷涂的，不像墨在纸上渗开。
/// 现在墨落在地图本身的格子（每州约几十个 Voronoi 格）上：
/// - 军队在敌境走过（上一步位置 → 这一步位置）、驻扎的地方，从路线上的格子出发按“渗开距离”向四周扩散：
///   相邻格之间的距离乘以两格的阻力（地势越高越难渗，每格另有一点固定的随机起伏），在预算之内的敌国格子落墨。
///   所以墨的边缘沿格子与山地参差，平原渗得远、山地渗得近，不是圆。
/// - 几支同国军队挨在一起（相距约一个格距内）按合计兵力算预算，墨更宽，相邻的墨连成一片；在敌境原地停得越久渗得越开，二十天封顶。
/// - 围城：从进攻军所在处在被围州内按同样的渗开距离铺开，进度满时铺满全州。
/// - 守军在本土与敌相持：身边的敌墨淡去。
/// - 墨一直留着，直到：这片地被落墨方攻下（整州换成新主人的颜色，墨全部收起，不留斑驳）、议和或不再交战（淡去），
///   或一年没有军队再经过（淡去）。
/// 渲染端每个顶点取四个数（落墨国、到达时刻、淡去时刻、覆盖比例），显卡每帧按时间显出与淡去；推演每步才更新一次。
public final class InkCells: @unchecked Sendable {
    public let topology: WashTopology
    /// 每格：落墨国（−1 无）、显出时刻、开始淡去的时刻（未淡去为 never）、最后一次有军队经过的推演日。
    public private(set) var nation: [Int32]
    public private(set) var arrive: [Float]
    public private(set) var leave: [Float]
    private var touched: [Int32]
    /// 每格的渗开阻力（地势与固定起伏）。
    private let edgeCost: [Float]
    /// 每格预算的固定起伏（0.8…1.2）：同样远的格子有的够得着、有的够不着，边缘参差。
    private let reach: [Float]
    /// 每个顶点 4 个数：落墨国、显出时刻、淡去时刻、覆盖比例（这一点周围的陆地格里有几成是这一国的墨）。
    public private(set) var vertexData: [Float]
    public private(set) var revision = 0
    /// 正在显出或淡去的最晚时刻（渲染端据此决定是否连续重绘）。
    public private(set) var busyUntil: Float = 0
    private var dwelt: [String: (at: SIMD2<Float>, days: Float)] = [:]
    private var lastDay: Int?
    /// 格心的网格索引（点 → 所在格）。
    private let bucket: Float
    private let bucketWidth: Int, bucketHeight: Int
    private struct Site {
        let x: Float, y: Float, cell: Int
    }
    private struct Bucket {
        let start: Int, end: Int
        let minX: Float, minY: Float, maxX: Float, maxY: Float
    }
    private let sites: [Site]
    private let buckets: [Bucket]
    private let origin: SIMD2<Float>
    /// 在一次独占访问内更新整次搜索的缓冲，避免每次进堆、出堆都写回不同的类属性。
    private var search: InkSearch
    private var siegeVisited: [(c: Int, d: Float)] = []
    /// 本步改动的格子（列表 + 标记，免得每步建集合）。
    private var dirty: [Int32] = []
    private var dirtyMark: [UInt32]
    private var refreshMark: [UInt32]
    private var stamp: UInt32 = 1
    /// 复用缓冲：记录本步落墨前的旧显示状态与守军防护格，避免每步 CoW 整表拷贝（240 KB）和哈希集合分配。
    private var prevNation: [Int32]
    private var prevArrive: [Float]
    private var prevLeave: [Float]
    private var prevMark: [UInt32]
    private var defendedMark: [UInt32]
    private var stepStamp: UInt32 = 1

    public static let never: Float = 1e9
    /// 显出与淡去（回染）的时长（秒）：灵动温润的生宣水墨漫渗与回洗节律，丝滑不拖沓。
    public static let revealSeconds: Float = 0.88
    public static let fadeSeconds: Float = 1.18
    /// 墨向外渗与我方回染的速度（每秒几个格距）：近处先显/先复原、远处顺势漫开。
    public static let spreadPerSecond: Float = 1.65
    public static let reclaimSpreadPerSecond: Float = 2.65
    /// 一年没有军队经过的墨淡去。
    public static let staleDays = 365
    /// 各州当前存留敌墨的格子计数（用于 .reclaim 快速跳过干净省份，零无谓 Dijkstra 开销）。
    private var provinceInkCount: [Int32] = []
    private var totalInkCells: Int = 0

    /// 后台格子更新完成后发布的只读画面。同一份数据用于上传和易主颜色交接。
    public struct RenderSnapshot: Sendable {
        public let nation: [Int32]
        public let leave: [Float]
        public let vertices: [Float]
        public let busyUntil: Float
        public let visibleUntil: Float

        public func level(_ v: Int, at now: Float) -> Float {
            InkCells.level(vertices, vertex: v, at: now)
        }
    }

    public func renderSnapshot() -> RenderSnapshot {
        var visibleUntil: Float = 0
        for c in nation.indices where nation[c] >= 0 {
            if leave[c] >= Self.never {
                visibleUntil = Self.never
                break
            }
            visibleUntil = max(visibleUntil, leave[c] + Self.fadeSeconds)
        }
        return RenderSnapshot(nation: nation, leave: leave, vertices: vertexData,
                              busyUntil: busyUntil, visibleUntil: visibleUntil)
    }

    /// `elevation`：每格高度（0–100，海为低值），没有时视为平地。
    public init(topology: WashTopology, elevation: [Int16]? = nil) {
        self.topology = topology
        let n = topology.cellCount
        nation = Array(repeating: -1, count: n)
        arrive = Array(repeating: 0, count: n)
        leave = Array(repeating: Self.never, count: n)
        touched = Array(repeating: 0, count: n)
        search = InkSearch(count: n)
        dirtyMark = Array(repeating: 0, count: n)
        refreshMark = Array(repeating: 0, count: n)
        prevNation = Array(repeating: -1, count: n)
        prevArrive = Array(repeating: 0, count: n)
        prevLeave = Array(repeating: Self.never, count: n)
        prevMark = Array(repeating: 0, count: n)
        defendedMark = Array(repeating: 0, count: n)
        provinceInkCount = Array(repeating: 0, count: topology.provinceCells.count)
        totalInkCells = 0
        vertexData = Array(repeating: 0, count: topology.vertexCount * 4)
        for v in 0..<topology.vertexCount { vertexData[v * 4] = -1 }
        var r = [Float](repeating: 1, count: n), reachOf = [Float](repeating: 1, count: n)
        for c in 0..<n {
            var h = UInt32(truncatingIfNeeded: c) &* 2_654_435_761
            h ^= h >> 15; h = h &* 2_246_822_519; h ^= h >> 13
            let jitter = Float(h & 0xFFFF) / 65535                       // 0…1，每格固定
            var e: Float = 0
            if let elevation, elevation.indices.contains(c) { e = max(0, Float(elevation[c]) - 20) / 80 }   // 海平面 20 以上
            r[c] = (0.8 + 0.4 * jitter) * (1 + 1.6 * e * e)
            var g = UInt32(truncatingIfNeeded: c) &* 2_246_822_519 &+ 374_761_393
            g ^= g >> 13; g = g &* 3_266_489_917; g ^= g >> 16
            reachOf[c] = 0.8 + 0.4 * Float(g & 0xFFFF) / 65535
        }
        reach = reachOf
        // 拓扑只连接共享边的陆地格。地势在本对象存续期内固定，预先按 CSR 顺序计算通行阻力。
        var costs = [Float]()
        costs.reserveCapacity(topology.nbList.count)
        for c in 0..<n {
            for i in Int(topology.nbStart[c])..<Int(topology.nbStart[c + 1]) {
                let other = Int(topology.nbList[i])
                costs.append(washDistance(topology.site[c], topology.site[other]) * (r[c] + r[other]) / 2)
            }
        }
        edgeCost = costs
        // 格心分桶：桶边约半个格距。
        var lo = SIMD2<Float>(.infinity, .infinity), hi = SIMD2<Float>(-.infinity, -.infinity)
        for s in topology.site { lo = SIMD2(min(lo.x, s.x), min(lo.y, s.y)); hi = SIMD2(max(hi.x, s.x), max(hi.y, s.y)) }
        if n == 0 { lo = .zero; hi = .zero }
        let size = max(0.05, topology.scale * 0.4)
        let w = max(1, Int((hi.x - lo.x) / size) + 1), h = max(1, Int((hi.y - lo.y) / size) + 1)
        var b = [[Int32]](repeating: [], count: w * h)
        for c in 0..<n where topology.land[c] {
            let s = topology.site[c]
            b[min(h - 1, Int((s.y - lo.y) / size)) * w + min(w - 1, Int((s.x - lo.x) / size))].append(Int32(c))
        }
        bucket = size; bucketWidth = w; bucketHeight = h; origin = lo
        var points = [Site](), ranges = [Bucket]()
        points.reserveCapacity(b.reduce(0) { $0 + $1.count })
        ranges.reserveCapacity(b.count)
        for group in b {
            let start = points.count
            var x0 = Float.infinity, y0 = Float.infinity, x1 = -Float.infinity, y1 = -Float.infinity
            for c in group {
                let p = topology.site[Int(c)]
                x0 = min(x0, p.x); y0 = min(y0, p.y); x1 = max(x1, p.x); y1 = max(y1, p.y)
                points.append(Site(x: p.x, y: p.y, cell: Int(c)))
            }
            ranges.append(Bucket(start: start, end: points.count, minX: x0, minY: y0, maxX: x1, maxY: y1))
        }
        sites = points; buckets = ranges
    }

    /// 读档、换世界：全部收起。
    public func clear() {
        for c in nation.indices { nation[c] = -1; leave[c] = Self.never }
        for p in provinceInkCount.indices { provinceInkCount[p] = 0 }
        totalInkCells = 0
        for v in 0..<topology.vertexCount { vertexData[v * 4] = -1; vertexData[v * 4 + 3] = 0 }
        dwelt = [:]; lastDay = nil; busyUntil = 0
        revision &+= 1
    }

    /// 点所在的陆地格（最近的格心）。
    public func cell(at p: SIMD2<Float>) -> Int? {
        guard p.x.isFinite, p.y.isFinite, bucket > 0 else { return nil }
        let fx = (p.x - origin.x) / bucket, fy = (p.y - origin.y) / bucket
        guard fx > -4, fy > -4, fx < Float(bucketWidth + 3), fy < Float(bucketHeight + 3) else { return nil }
        let bx = Int(fx), by = Int(fy)
        var best = -1, bestD = Float.infinity
        // 保持原有顺序：本桶、第一圈、必要时再逐圈搜索。桶内真实格心的包围盒只用于排除不可能更近的桶。
        var ring = 0
        while ring <= 3 {
            var y = max(0, by - ring)
            let lastY = min(bucketHeight - 1, by + ring)
            let firstX = max(0, bx - ring), lastX = min(bucketWidth - 1, bx + ring)
            while y <= lastY {
                var x = firstX
                while x <= lastX {
                    let index = y * bucketWidth + x
                    let skip = ring > 0 && abs(x - bx) < ring && abs(y - by) < ring
                    x += 1
                    if skip { continue }
                    let bounds = buckets[index]
                    if bounds.start == bounds.end { continue }
                    let dx = p.x < bounds.minX ? bounds.minX - p.x : (p.x > bounds.maxX ? p.x - bounds.maxX : 0)
                    let dy = p.y < bounds.minY ? bounds.minY - p.y : (p.y > bounds.maxY ? p.y - bounds.maxY : 0)
                    if dx * dx + dy * dy >= bestD { continue }
                    var i = bounds.start
                    while i < bounds.end {
                        let s = sites[i]
                        let a = s.x - p.x, b = s.y - p.y
                        let d = a * a + b * b
                        if d < bestD { bestD = d; best = s.cell }
                        i += 1
                    }
                }
                y += 1
            }
            if best >= 0 && (ring >= 1 || bestD == 0) { break }
            ring += 1
        }
        return best >= 0 ? best : nil
    }

    /// 兵力系数：四千兵为 1，开方温和增长并收紧上限（v38.9.9：由 1.80 收束至 1.35，杜绝多军扎堆把未踏足的城周整圈染成假围城）。
    public static func width(troops: Float) -> Float { min(1.35, max(0.75, (max(100, troops) / 4000).squareRoot())) }

    /// 一步推演：按这一步的输入落墨、清墨，更新顶点数据。`owners`：各州此刻的主人；`now`：渲染时钟；`tween`：这一步动画时长。
    public func apply(_ frame: WashFrame, owners: [Int], now: Float, tween: Float) {
        let t = topology
        let days = Float(max(0, frame.day - (lastDay ?? frame.day)))
        lastDay = frame.day
        var war = Set<Int64>()
        for (a, list) in frame.enemies { for b in list where a != b { war.insert(Self.pair(a, b)) } }
        func owner(_ c: Int) -> Int { let p = Int(t.province[c]); return p >= 0 && p < owners.count ? owners[p] : -1 }
        func atWar(_ a: Int, _ b: Int) -> Bool { a >= 0 && b >= 0 && a != b && war.contains(Self.pair(a, b)) }
        stepStamp &+= 1
        if stepStamp == 0 {
            stepStamp = 1
            for i in prevMark.indices { prevMark[i] = 0; defendedMark[i] = 0 }
        }
        let curStep = stepStamp
        var capturePrevious = false
        func setCell(_ c: Int, nation n: Int32, arrive a: Float, leave l: Float) {
            if nation[c] == n && arrive[c] == a && leave[c] == l { return }
            let wasInked = nation[c] >= 0
            let willInk = n >= 0
            if wasInked != willInk {
                let p = Int(t.province[c])
                if willInk {
                    totalInkCells += 1
                    if provinceInkCount.indices.contains(p) { provinceInkCount[p] += 1 }
                } else {
                    totalInkCells = max(0, totalInkCells - 1)
                    if provinceInkCount.indices.contains(p) { provinceInkCount[p] = max(0, provinceInkCount[p] - 1) }
                }
            }
            if capturePrevious && prevMark[c] != curStep {
                prevMark[c] = curStep
                prevNation[c] = nation[c]; prevArrive[c] = arrive[c]; prevLeave[c] = leave[c]
            }
            nation[c] = n; arrive[c] = a; leave[c] = l
            markDirty(c)
            busyUntil = max(busyUntil, l < Self.never ? l + Self.fadeSeconds : a + Self.revealSeconds)
        }
        // 一、清墨：被落墨方攻下的格子立即收起（整州换成新主人的颜色）；不再交战的、一年没人经过的淡去。
        for c in 0..<t.cellCount where nation[c] >= 0 {
            let n = Int(nation[c]), o = owner(c)
            if leave[c] < Self.never {
                if now > leave[c] + Self.fadeSeconds { setCell(c, nation: -1, arrive: 0, leave: Self.never) }
                continue
            }
            if o == n { setCell(c, nation: -1, arrive: 0, leave: Self.never) }
            else if !atWar(n, o) || frame.day - Int(touched[c]) > Self.staleDays { setCell(c, nation: Int32(n), arrive: arrive[c], leave: now) }
        }
        // 先结算本步守军与回染部队能复原的范围：
        // - `.hold`（本土交战相持）：同时维护守军防护区与敌墨推回；
        // - `.reclaim`（敌军已撤走，我方军队行经或驻扎本土）：沿完整行军路径（from → to）与两侧更宽幅面将残留敌墨方向性地顺滑染回我方国色。
        func provinceOrNeighborHasInk(_ p: Int) -> Bool {
            guard totalInkCells > 0 else { return false }
            if provinceInkCount.indices.contains(p) && provinceInkCount[p] > 0 { return true }
            if t.provinceNeighbors.indices.contains(p) {
                for nb in t.provinceNeighbors[p] {
                    let ni = Int(nb)
                    if provinceInkCount.indices.contains(ni) && provinceInkCount[ni] > 0 { return true }
                }
            }
            return false
        }
        func buildFriendlySeeds(armies: [SIMD2<Float>], expectedOwner: Int) -> [(cell: Int, delay: Float)] {
            var seeds = [(cell: Int, delay: Float)]()
            if armies.count == 2 && washDistance2(armies[0], armies[1]) > 1e-4 {
                let from = armies[0], to = armies[1]
                let length = washDistance(from, to)
                let steps = max(1, min(32, Int(ceil(length / (t.scale * 0.22)))))
                for s in 0...steps {
                    let f = Float(s) / Float(steps)
                    if let c = cell(at: from + (to - from) * f), owner(c) == expectedOwner, !seeds.contains(where: { $0.cell == c }) {
                        seeds.append((c, f * tween))
                    }
                }
            } else {
                for pos in armies {
                    if let c = cell(at: pos), owner(c) == expectedOwner, !seeds.contains(where: { $0.cell == c }) {
                        seeds.append((c, 0))
                    }
                }
            }
            return seeds
        }
        var holdsByProvince = [Int: (positions: [SIMD2<Float>], troops: Float)]()
        for h in frame.inputs where (h.kind == .hold || h.kind == .reclaim) && !h.armies.isEmpty {
            if h.kind == .hold {
                if owners.indices.contains(h.province), owners[h.province] == h.attacker {
                    if let lastPos = h.armies.last {
                        holdsByProvince[h.province, default: ([], 0)].positions.append(lastPos)
                        holdsByProvince[h.province, default: ([], 0)].troops += h.troops
                    }
                }
            } else if !provinceOrNeighborHasInk(h.province) {
                // 该州及全部邻州均无敌墨时 O(1) 跳过，零额外 CPU 开销。
                continue
            }
            let seeds = buildFriendlySeeds(armies: h.armies, expectedOwner: h.attacker)
            guard !seeds.isEmpty else { continue }
            let radiusFactor: Float = h.kind == .reclaim ? 0.86 : 0.45
            let budget = t.scale * radiusFactor * Self.width(troops: max(4000, h.troops))
            spread(from: seeds, budget: budget, within: nil) { c, d, delay in
                guard owner(c) == h.attacker else { return }
                self.defendedMark[c] = curStep
                if self.nation[c] >= 0 && self.nation[c] != Int32(h.attacker) && self.leave[c] >= Self.never {
                    let washAt = now + delay + (d > 0 ? d / (t.scale * Self.reclaimSpreadPerSecond) : 0)
                    setCell(c, nation: self.nation[c], arrive: self.arrive[c], leave: washAt)
                }
            }
        }
        // 同一格若被多国前沿覆盖，以更新前的显示状态接续最后选中的颜色（按需写时留存，零整表拷贝）。
        capturePrevious = true
        func layInk(_ c: Int, attacker: Int, arrival: Float) {
            guard defendedMark[c] != curStep, atWar(attacker, owner(c)) else { return }
            let n = Int32(attacker)
            touched[c] = Int32(frame.day)
            var start = arrival
            if nation[c] == n && leave[c] >= Self.never { return }
            let pNation = prevMark[c] == curStep ? prevNation[c] : nation[c]
            if pNation == n {
                let pArrive = prevMark[c] == curStep ? prevArrive[c] : arrive[c]
                let pLeave = prevMark[c] == curStep ? prevLeave[c] : leave[c]
                if pLeave >= Self.never {
                    setCell(c, nation: n, arrive: pArrive, leave: Self.never)
                    return
                }
                let visible = Self.amount(arrival: pArrive, departure: pLeave, at: now)
                if visible > 0 { start = now - visible * Self.revealSeconds }
            }
            setCell(c, nation: n, arrive: start, leave: Self.never)
        }
        // 二、行军与驻扎（v38.9.9 精确足迹修复）：
        // 仅聚合相距 <= 0.42 * scale 的贴身并肩友军，收紧单军染墨半径（0.58 -> 0.34）与驻留上限（+50% -> +30%），
        // 确保“军队真正走过哪里，哪里才洇墨”，彻底消除大军压境时远隔半州却把城池围出一圈假围城墨晕的倒退。
        let marches = frame.inputs.filter { $0.kind == .march && $0.armies.count == 2 }
        let combined = Self.marchStrengths(marches, radius: t.scale * 0.42)
        var keys = Set<String>(minimumCapacity: marches.count)
        for (i, m) in marches.enumerated() {
            let key = m.key.isEmpty ? "\(m.attacker)-\(i)" : m.key
            keys.insert(key)
            let from = m.armies[0], to = m.armies[1]
            let troops = combined[i]
            let prevStay = dwelt[key]
            var stay = prevStay ?? (to, 0)
            let movedDistance2 = washDistance2(stay.at, to)
            stay = movedDistance2 < (t.scale * 0.15) * (t.scale * 0.15) ? (stay.at, stay.days + days) : (to, 0)
            dwelt[key] = stay
            // 若部队原地驻留已满 20 天（扩散半径已达上限）且落脚格已染本国墨，无需每步重复跑 Dijkstra
            if let prev = prevStay, prev.days >= 20, movedDistance2 < 1e-4, washDistance2(from, to) < 1e-4,
               let sc = cell(at: to), nation[sc] == Int32(m.attacker), leave[sc] >= Self.never,
               frame.day - Int(touched[sc]) < 20 {
                touched[sc] = Int32(frame.day)
                continue
            }
            let budget = t.scale * 0.34 * Self.width(troops: troops) * (1 + 0.30 * min(1, stay.days / 20))
            // 路线上的起点格：每隔约 0.2 格距取一点，显出时刻随军队图标在这一步里走到那里。
            let length = washDistance(from, to)
            let steps = max(1, min(32, Int(ceil(length / (t.scale * 0.22)))))
            var seeds = [(cell: Int, delay: Float)]()
            for s in 0...steps {
                let f = Float(s) / Float(steps)
                if let c = cell(at: from + (to - from) * f), !seeds.contains(where: { $0.cell == c }) { seeds.append((c, f * tween)) }
            }
            spread(from: seeds, budget: budget, within: nil) { c, d, delay in
                layInk(c, attacker: m.attacker, arrival: now + delay + d / (t.scale * Self.spreadPerSecond))
            }
        }
        dwelt = dwelt.filter { keys.contains($0.key) }
        // 三、围城（v38.9.9）：严格仅从进攻军当前真实站位落种扩散（废除 1.45*scale 整段公共省界自动铺种），
        // 让未到部队一侧的城郊保持原国色，不再凭空围城一圈。
        for s in frame.inputs where s.kind == .siege {
            guard t.provinceCells.indices.contains(s.province), !t.provinceCells[s.province].isEmpty else { continue }
            var seeds = [(cell: Int, delay: Float)]()
            var seeded = Set<Int>()
            for pos in s.armies {
                if let c = cell(at: pos), Int(t.province[c]) == s.province {
                    if seeded.insert(c).inserted { seeds.append((c, 0)) }
                } else {
                    // 军队刚抵省界外沿时，吸附到该州内距其最近的单个入口格
                    var bestC = -1, bestD = Float.infinity
                    for c32 in t.provinceCells[s.province] {
                        let c = Int(c32)
                        let d2 = washDistance2(t.site[c], pos)
                        if d2 < bestD { bestD = d2; bestC = c }
                    }
                    if bestC >= 0, seeded.insert(bestC).inserted { seeds.append((bestC, 0)) }
                }
            }
            if seeds.isEmpty {
                let fallback = s.armies.first ?? t.centroid(s.province)
                if let c = cell(at: fallback) ?? t.provinceCells[s.province].first.map(Int.init) {
                    seeds.append((c, 0))
                }
            }
            guard !seeds.isEmpty else { continue }
            var far: Float = 0
            siegeVisited.removeAll(keepingCapacity: true)
            spread(from: seeds, budget: .infinity, within: s.province) { c, d, _ in
                far = max(far, d)
                siegeVisited.append((c, d))
            }
            let hold = holdsByProvince[s.province]
            let defenders = hold?.positions ?? []
            let defScale = Self.width(troops: max(4000, hold?.troops ?? 0))
            let defZone = t.scale * 2.6 * defScale, defCore2 = (t.scale * 0.9 * defScale) * (t.scale * 0.9 * defScale)
            let contestDamp: Float = (s.progress < 0.98 && !defenders.isEmpty) ? 0.72 : 1.0
            let budget = s.progress >= 0.98 ? Float.infinity : max(t.scale * 0.3, far * s.progress * 1.1 * contestDamp)
            for item in siegeVisited {
                let c = item.c
                var effDist = item.d
                if s.progress < 0.98 && !defenders.isEmpty && effDist > 0 {
                    var minDef2 = Float.infinity
                    for defPos in defenders { minDef2 = min(minDef2, washDistance2(t.site[c], defPos)) }
                    if s.progress < 0.85 && minDef2 < defCore2 { continue }
                    let minDef = minDef2.squareRoot()
                    if minDef < defZone { effDist *= 1.0 + 1.15 * (1.0 - minDef / defZone) }
                }
                guard effDist <= budget * reach[c] || item.d == 0 else { continue }
                layInk(c, attacker: s.attacker, arrival: now + effDist / (t.scale * Self.spreadPerSecond))
            }
        }
        refresh()
    }

    /// 相邻友军从原输入顺序逐个贡献兵力。不能按桶累加小计，浮点加法换序会改变临界格的墨色。
    static func marchStrengths(_ marches: [WashInput], radius: Float) -> [Float] {
        var totals = marches.map(\.troops)
        guard marches.count > 1, radius > 0 else { return totals }
        let r2 = radius * radius
        let points = marches.map { $0.armies[1] }
        let limit = Double(Int.max / 2) * Double(radius)
        if marches.count < 32 || !points.allSatisfy({ abs(Double($0.x)) < limit && abs(Double($0.y)) < limit }) {
            for i in marches.indices {
                for j in marches.indices where j != i && marches[i].attacker == marches[j].attacker {
                    if washDistance2(points[i], points[j]) < r2 { totals[i] += marches[j].troops }
                }
            }
            return totals
        }
        struct Bin: Hashable {
            let nation: Int, x: Int, y: Int
        }
        let width = Double(radius)
        var bins = [Bin: [Int]](minimumCapacity: marches.count)
        var locations = [Bin]()
        locations.reserveCapacity(marches.count)
        for i in marches.indices {
            let x = Int(floor(Double(points[i].x) / width)), y = Int(floor(Double(points[i].y) / width))
            let bin = Bin(nation: marches[i].attacker, x: x, y: y)
            bins[bin, default: []].append(i)
            locations.append(bin)
        }
        for j in marches.indices {
            let bin = locations[j]
            for dy in -1...1 {
                for dx in -1...1 {
                    guard let nearby = bins[Bin(nation: bin.nation, x: bin.x + dx, y: bin.y + dy)] else { continue }
                    for i in nearby where i != j && washDistance2(points[i], points[j]) < r2 {
                        totals[i] += marches[j].troops
                    }
                }
            }
        }
        return totals
    }

    @inline(__always) private func markDirty(_ c: Int) { if dirtyMark[c] != stamp { dirtyMark[c] = stamp; dirty.append(Int32(c)) } }

    /// 某国的领土上清掉所有不再与主人交战的墨（换视图、读档后主人整批变了时调用）。
    public func owners(_ owners: [Int], now: Float) {
        for c in 0..<topology.cellCount where nation[c] >= 0 {
            let p = Int(topology.province[c]), o = p >= 0 && p < owners.count ? owners[p] : -1
            if o == Int(nation[c]) {
                nation[c] = -1; leave[c] = Self.never; markDirty(c)
                totalInkCells = max(0, totalInkCells - 1)
                if provinceInkCount.indices.contains(p) { provinceInkCount[p] = max(0, provinceInkCount[p] - 1) }
            }
        }
        refresh()
    }

    /// 多源 Dijkstra：相邻格的距离乘两格阻力的平均；`within` 限定在某州内。
    private func spread(from seeds: [(cell: Int, delay: Float)], budget: Float, within province: Int?, _ visit: (Int, Float, Float) -> Void) {
        search.spread(topology, reach: reach, edgeCost: edgeCost, seeds: seeds,
                      budget: budget, within: province, visit)
    }

    private struct InkSearch {
        var distance: [Float]
        var delayOf: [Float]
        var seen: [Int32] = []
        var heap: [(d: Float, c: Int32)] = []

        init(count: Int) {
            distance = Array(repeating: .infinity, count: count)
            delayOf = Array(repeating: 0, count: count)
        }

        mutating func spread(_ t: WashTopology, reach: [Float], edgeCost: [Float],
                             seeds: [(cell: Int, delay: Float)], budget: Float, within province: Int?,
                             _ visit: (Int, Float, Float) -> Void) {
            for c in seen { distance[Int(c)] = .infinity }
            seen.removeAll(keepingCapacity: true)
            // 以逻辑长度复用前一次的堆，沿路径搬移父/子结点。等距时仍按原次序优先左子结点。
            var count = 0
            func push(_ d: Float, _ c: Int32) {
                var i = count
                if count == heap.count { heap.append((d, c)) }
                count += 1
                while i > 0 {
                    let p = (i - 1) / 2, parent = heap[p]
                    if parent.d <= d { break }
                    heap[i] = parent
                    i = p
                }
                heap[i] = (d, c)
            }
            func pop() -> (d: Float, c: Int32) {
                let top = heap[0]
                count -= 1
                if count > 0 {
                    let last = heap[count]
                    var i = 0
                    while i * 2 + 1 < count {
                        var child = i * 2 + 1
                        if child + 1 < count && heap[child + 1].d < heap[child].d { child += 1 }
                        let next = heap[child]
                        if next.d >= last.d { break }
                        heap[i] = next
                        i = child
                    }
                    heap[i] = last
                }
                return top
            }
            let cutoff = budget * 1.2
            for s in seeds where t.land[s.cell] && (province == nil || Int(t.province[s.cell]) == province!) {
                if distance[s.cell] > 0 { if distance[s.cell] == .infinity { seen.append(Int32(s.cell)) }; distance[s.cell] = 0; delayOf[s.cell] = s.delay; push(0, Int32(s.cell)) }
            }
            while count > 0 {
                let (d, c) = pop()
                let ci = Int(c)
                guard d <= distance[ci] else { continue }
                // 每格的预算另带一点固定起伏：同样远的格子有的够得着、有的够不着，边缘参差。
                guard d <= budget * reach[ci] || d == 0 else { continue }
                visit(ci, d, delayOf[ci])
                var i = Int(t.nbStart[ci])
                let end = Int(t.nbStart[ci + 1])
                while i < end {
                    let nd = d + edgeCost[i], nb = t.nbList[i]
                    i += 1
                    // 没有格子的可达比例会超过 1.2。更远的候选从不进堆，也无须记入清理表。
                    guard nd <= cutoff else { continue }
                    let ni = Int(nb)
                    if let province, Int(t.province[ni]) != province { continue }
                    if nd < distance[ni] {
                        if distance[ni] == .infinity { seen.append(nb) }
                        distance[ni] = nd; delayOf[ni] = delayOf[ci]
                        push(nd, nb)
                    }
                }
            }
        }
    }

    /// 重算这些格子及与之相接的格子的顶点数据。每格的顶点用同一个落墨国（本格的，或周围最多的），
    /// 覆盖比例 = 顶点所在位置的陆地格里有几成是这一国的墨：墨的边缘落在格子交界附近，经纸纹扰动后参差。
    private func refresh() {
        defer { dirty.removeAll(keepingCapacity: true); stamp &+= 1; if stamp == 0 { stamp = 1; for i in dirtyMark.indices { dirtyMark[i] = 0; refreshMark[i] = 0 } } }
        guard !dirty.isEmpty else { return }
        let t = topology, land = t.land, touching = t.touching
        let nations = nation, arrivals = arrive, departures = leave
        let offsets = t.offsets, groups = t.vertexGroup, members = t.groupCells
        let current = stamp
        var cells = [Int]()
        cells.reserveCapacity(min(t.cellCount, dirty.count * 6))
        refreshMark.withUnsafeMutableBufferPointer { marks in
            for raw in dirty {
                let c = Int(raw)
                if marks[c] != current && land[c] { marks[c] = current; cells.append(c) }
                for neighbor in touching[c] {
                    let i = Int(neighbor)
                    if marks[i] != current && land[i] { marks[i] = current; cells.append(i) }
                }
            }
        }
        vertexData.withUnsafeMutableBufferPointer { output in
            for c in cells {
                var n = nations[c]
                // 一环的陆地格数包含本格双倍权重。空格由邻格投票，同票取国号较小者。
                let neighbors = touching[c]
                var ringLand = 2, ringHit = n >= 0 ? 2 : 0
                if n >= 0 {
                    for raw in neighbors {
                        let i = Int(raw)
                        if !land[i] { continue }
                        ringLand += 1
                        if nations[i] == n { ringHit += 1 }
                    }
                } else {
                    var contested = false
                    for raw in neighbors {
                        let i = Int(raw)
                        if !land[i] { continue }
                        ringLand += 1
                        let k = nations[i]
                        if k < 0 { continue }
                        if n < 0 { n = k }
                        if k == n { ringHit += 1 } else { contested = true }
                    }
                    // 单色边缘只遍历一次。多方争夺时才对其余颜色计票，平票仍取较小的国号。
                    if contested {
                        let firstNation = n
                        for raw in neighbors {
                            let i = Int(raw), k = nations[i]
                            guard k >= 0 && k != firstNation && k != n && land[i] else { continue }
                            var count = 0
                            for other in neighbors where nations[Int(other)] == k && land[Int(other)] { count += 1 }
                            if count > ringHit || (count == ringHit && k < n) { ringHit = count; n = k }
                        }
                    }
                }
                let ringFrac = Float(ringHit) / Float(ringLand)
                let end = Int(offsets[c + 1])
                var v = Int(offsets[c])
                while v < end {
                    let o = v * 4
                    output[o] = Float(n)
                    var count = 0, hit = 0, first = Float.infinity, last: Float = 0, fading = true
                    if n >= 0 {
                        let adjacent = members[Int(groups[v])]
                        var j = 0
                        while j < adjacent.count {
                            let i = Int(adjacent[j])
                            j += 1
                            if !land[i] { continue }
                            count += 1
                            if nations[i] != n { continue }
                            hit += 1
                            first = min(first, arrivals[i])
                            let leaveAt = departures[i]
                            if leaveAt >= Self.never { fading = false } else { last = max(last, leaveAt) }
                        }
                    }
                    if hit == 0 {
                        output[o + 1] = 0
                        output[o + 2] = Self.never
                        output[o + 3] = 0
                    } else {
                        output[o + 1] = first
                        output[o + 2] = fading ? last : Self.never
                        let directFrac = Float(hit) / Float(count)
                        output[o + 3] = hit == count && ringFrac > 0.85 ? 1 : directFrac * 0.48 + ringFrac * 0.52
                    }
                    v += 1
                }
            }
        }
        revision &+= 1
    }

    /// 顶点 v 在时刻 now 的墨量（0…1，与着色器同一算法，不含纸纹）。
    public func level(_ v: Int, at now: Float) -> Float {
        Self.level(vertexData, vertex: v, at: now)
    }

    private static func level(_ vertices: [Float], vertex: Int, at now: Float) -> Float {
        let o = vertex * 4
        guard vertices[o] >= 0 else { return 0 }
        return vertices[o + 3] * amount(arrival: vertices[o + 1], departure: vertices[o + 2], at: now)
    }

    private static func amount(arrival: Float, departure: Float, at now: Float) -> Float {
        let show = min(1, max(0, (min(now, departure) - arrival) / Self.revealSeconds))
        let fade = 1 - min(1, max(0, (now - departure) / Self.fadeSeconds))
        return show * fade
    }

    @inline(__always) static func pair(_ a: Int, _ b: Int) -> Int64 { Int64(min(a, b)) << 32 | Int64(max(a, b)) }
}
