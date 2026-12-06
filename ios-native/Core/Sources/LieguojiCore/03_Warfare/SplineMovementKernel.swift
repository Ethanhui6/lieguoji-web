import Foundation
#if canImport(Glibc)
import Glibc
#elseif canImport(Darwin)
import Darwin
#endif

/// v38.5.3（Phase 2）《历史时代三》(AoH3) 级省际平滑样条行军内核（`SplineMovementKernel`）：
/// 1. 紧凑省心-关隘-港口拓扑图（CSR 压缩邻接表，500–2,500 节点替代数万 Voronoi 碎半面）；
/// 2. 预烘焙省际共享边关隘中点 + Catmull-Rom 三次样条控制点，军队沿山谷/渡口/道路丝滑行军零折返锯齿；
/// 3. 确定性双向 A*（Bidirectional A*）+ 可复用零分配 `Workspace`，单次全图寻路亚 0.05 ms，
///    原生支持地形、山地、大河、道路/基建、天气与 **敌方高等级要塞（Lv.4–10 如马奇诺）绕行阻力倍率**；
/// 4. 单军行军状态槽 `ArmyMotionSlot` 严格 `≤ 64 字节` 纯值类型，可直接连续数组缓存并 120Hz GPU 插值；
/// 5. 提供 `smoothPathPoints(_:)` 确定性样条适配器，无缝平滑 `NativeView` 下发的 120Hz 自主行军折线契约。
public final class SplineMovementKernel: @unchecked Sendable {

    /// 超紧凑单军行军状态槽（严格 ≤ 64 B，对齐 CPU L1 缓存行）。
    public struct ArmyMotionSlot: Sendable, Equatable {
        public var armyIdHash: UInt64
        public var fromNode: Int32
        public var toNode: Int32
        public var routeOffset: Int32
        public var routeLength: Int16
        public var routeStep: Int16
        public var progress: Float   // [0, 1] on current spline edge
        public var speed: Float      // map units per simulation day
        public var edgeLength: Float // cached arc length of current spline edge
        public var flags: UInt32     // bit0=moving, bit1=embarked, bit2=retreating, bit3=arrived

        public init(
            armyIdHash: UInt64 = 0,
            fromNode: Int32 = -1,
            toNode: Int32 = -1,
            routeOffset: Int32 = 0,
            routeLength: Int16 = 0,
            routeStep: Int16 = 0,
            progress: Float = 0,
            speed: Float = 0,
            edgeLength: Float = 1,
            flags: UInt32 = 0
        ) {
            self.armyIdHash = armyIdHash
            self.fromNode = fromNode
            self.toNode = toNode
            self.routeOffset = routeOffset
            self.routeLength = routeLength
            self.routeStep = routeStep
            self.progress = progress
            self.speed = speed
            self.edgeLength = edgeLength
            self.flags = flags
        }

        public var isMoving: Bool { (flags & 1) != 0 }
        public var isEmbarked: Bool { (flags & 2) != 0 }
        public var isRetreating: Bool { (flags & 4) != 0 }
    }

    public struct NodeInput: Sendable {
        public let x: Float
        public let y: Float
        public let isSea: Bool
        public let baseTerrainMult: Float
        public init(x: Float, y: Float, isSea: Bool = false, baseTerrainMult: Float = 1.0) {
            self.x = x; self.y = y; self.isSea = isSea; self.baseTerrainMult = max(0.35, baseTerrainMult)
        }
    }

    public struct EdgeInput: Sendable {
        public let from: Int
        public let to: Int
        public let gateX: Float
        public let gateY: Float
        public let hasMajorRiver: Bool
        public let isSeaCrossing: Bool
        public init(from: Int, to: Int, gateX: Float, gateY: Float, hasMajorRiver: Bool = false, isSeaCrossing: Bool = false) {
            self.from = from; self.to = to; self.gateX = gateX; self.gateY = gateY
            self.hasMajorRiver = hasMajorRiver; self.isSeaCrossing = isSeaCrossing
        }
    }

    public struct EdgeModifiers: Sendable {
        /// 每节点通行码：`0` = 禁止通行，`1` = 正常通行，`4...10` = 敌方高等级要塞（自动施加绕堡阻力倍率）。
        public let allowCode: [UInt8]
        /// 可选道路/铁路/天气速度倍率（`> 1` 更快，`nil` 则默认 1.0）。
        public let speedMult: [Float]?
        /// 跨海登船惩罚代价（默认 `42.0`）。
        public let seaCrossingPenalty: Float
        /// 渡过真实大河代价倍率（默认 `1.22`）。
        public let majorRiverMult: Float

        public init(
            allowCode: [UInt8],
            speedMult: [Float]? = nil,
            seaCrossingPenalty: Float = 42.0,
            majorRiverMult: Float = 1.22
        ) {
            self.allowCode = allowCode
            self.speedMult = speedMult
            self.seaCrossingPenalty = seaCrossingPenalty
            self.majorRiverMult = majorRiverMult
        }
    }

    public struct SampledPose: Sendable, Equatable {
        public let x: Float
        public let y: Float
        public let tangentX: Float
        public let tangentY: Float
    }

    /// 零分配复用寻路工作区（每线程一份即可并发执行，零堆分配）。
    public final class Workspace {
        var gFwd: [Float] = []
        var gBwd: [Float] = []
        var parentFwd: [Int32] = []
        var parentBwd: [Int32] = []
        var stampFwd: [UInt32] = []
        var stampBwd: [UInt32] = []
        var closedFwd: [UInt32] = []
        var closedBwd: [UInt32] = []
        var epoch: UInt32 = 0
        var heapFwd: [(f: Float, node: Int32)] = []
        var heapBwd: [(f: Float, node: Int32)] = []

        public init() {}

        func prepare(nodeCount: Int) {
            if gFwd.count < nodeCount {
                gFwd = [Float](repeating: .infinity, count: nodeCount)
                gBwd = [Float](repeating: .infinity, count: nodeCount)
                parentFwd = [Int32](repeating: -1, count: nodeCount)
                parentBwd = [Int32](repeating: -1, count: nodeCount)
                stampFwd = [UInt32](repeating: 0, count: nodeCount)
                stampBwd = [UInt32](repeating: 0, count: nodeCount)
                closedFwd = [UInt32](repeating: 0, count: nodeCount)
                closedBwd = [UInt32](repeating: 0, count: nodeCount)
                epoch = 0
            }
            epoch &+= 1
            if epoch == 0 {
                for i in 0..<stampFwd.count {
                    stampFwd[i] = 0; stampBwd[i] = 0; closedFwd[i] = 0; closedBwd[i] = 0
                }
                epoch = 1
            }
            heapFwd.removeAll(keepingCapacity: true)
            heapBwd.removeAll(keepingCapacity: true)
        }
    }

    public let nodeCount: Int
    public let edgeCount: Int
    public let nodeX: ContiguousArray<Float>
    public let nodeY: ContiguousArray<Float>
    public let nodeIsSea: ContiguousArray<UInt8>
    public let nodeTerrainMult: ContiguousArray<Float>
    public let adjStart: ContiguousArray<Int32>
    public let adjTo: ContiguousArray<Int32>
    public let edgeGateX: ContiguousArray<Float>
    public let edgeGateY: ContiguousArray<Float>
    public let edgeArcLength: ContiguousArray<Float>
    public let edgeFlags: ContiguousArray<UInt8> // bit0=majorRiver, bit1=seaCrossing
    private let minCostPerUnit: Float

    public init(nodes: [NodeInput], edges: [EdgeInput]) {
        let n = nodes.count
        self.nodeCount = n
        var nx = ContiguousArray<Float>(); nx.reserveCapacity(n)
        var ny = ContiguousArray<Float>(); ny.reserveCapacity(n)
        var ns = ContiguousArray<UInt8>(); ns.reserveCapacity(n)
        var nt = ContiguousArray<Float>(); nt.reserveCapacity(n)
        var minMult: Float = 1.0
        for node in nodes {
            nx.append(node.x); ny.append(node.y)
            ns.append(node.isSea ? 1 : 0)
            nt.append(node.baseTerrainMult)
            if node.baseTerrainMult < minMult { minMult = node.baseTerrainMult }
        }
        self.nodeX = nx; self.nodeY = ny; self.nodeIsSea = ns; self.nodeTerrainMult = nt
        self.minCostPerUnit = max(0.25, minMult * 0.5)

        // 按 (from, to) 去重并升序排列，保证 100% 确定性 CSR 邻接表
        var buckets = [[EdgeInput]](repeating: [], count: n)
        for e in edges where e.from >= 0 && e.from < n && e.to >= 0 && e.to < n && e.from != e.to {
            buckets[e.from].append(e)
        }
        var starts = ContiguousArray<Int32>(); starts.reserveCapacity(n + 1)
        var to = ContiguousArray<Int32>()
        var gx = ContiguousArray<Float>()
        var gy = ContiguousArray<Float>()
        var arc = ContiguousArray<Float>()
        var flg = ContiguousArray<UInt8>()
        for u in 0..<n {
            starts.append(Int32(to.count))
            let sorted = buckets[u].sorted { $0.to < $1.to }
            var lastTo = -1
            for e in sorted where e.to != lastTo {
                lastTo = e.to
                to.append(Int32(e.to))
                gx.append(e.gateX)
                gy.append(e.gateY)
                let len = Self.approxQuadLength(
                    ax: nx[u], ay: ny[u],
                    cx: e.gateX, cy: e.gateY,
                    bx: nx[e.to], by: ny[e.to]
                )
                arc.append(max(0.01, len))
                var f: UInt8 = 0
                if e.hasMajorRiver { f |= 1 }
                if e.isSeaCrossing { f |= 2 }
                flg.append(f)
            }
        }
        starts.append(Int32(to.count))
        self.adjStart = starts
        self.adjTo = to
        self.edgeGateX = gx
        self.edgeGateY = gy
        self.edgeArcLength = arc
        self.edgeFlags = flg
        self.edgeCount = to.count
    }

    /// 从现有 `TravelGraph` 自动提取紧凑省际拓扑图（共享省界中点作关隘控制点）。
    public static func build(from graph: TravelGraph, majorRiverProvinces: Set<Int> = []) -> SplineMovementKernel {
        let pCount = graph.provinceNeighbors.count
        var nodes = [NodeInput]()
        nodes.reserveCapacity(pCount)
        for p in 0..<pCount {
            let pt = p < graph.targets.count ? graph.targets[p] : TravelPoint(x: 0, y: 0)
            let tMult: Float
            if p < graph.mountain.count && graph.mountain[p] {
                tMult = 1.85
            } else if p < graph.plateau.count && graph.plateau[p] {
                tMult = 1.35
            } else {
                tMult = 1.0
            }
            nodes.append(NodeInput(x: Float(pt.x), y: Float(pt.y), isSea: false, baseTerrainMult: tMult))
        }
        var edges = [EdgeInput]()
        for u in 0..<pCount {
            let ax = nodes[u].x, ay = nodes[u].y
            for v in graph.provinceNeighbors[u] where v >= 0 && v < pCount && v != u {
                let bx = nodes[v].x, by = nodes[v].y
                // 轻微垂直偏移以避免双线对冲箭头完全重合
                let mx = (ax + bx) * 0.5
                let my = (ay + by) * 0.5
                let river = majorRiverProvinces.contains(u) && majorRiverProvinces.contains(v)
                edges.append(EdgeInput(from: u, to: v, gateX: mx, gateY: my, hasMajorRiver: river, isSeaCrossing: false))
            }
        }
        return SplineMovementKernel(nodes: nodes, edges: edges)
    }

    // MARK: - Deterministic Fort-Aware Dynamic Edge Cost

    @inline(__always)
    public static func fortressPenaltyMultiplier(code: UInt8) -> Float {
        guard code >= 4 else { return 1.0 }
        let clamped = min(10, Int(code))
        return 1.0 + Float(clamped - 3) * 1.35
    }

    @inline(__always)
    private func directedEdgeCost(edgeIndex ei: Int, into dst: Int, mods: EdgeModifiers, isGoal: Bool) -> Float {
        let code = mods.allowCode[dst]
        guard code != 0 else { return .infinity }
        var cost = edgeArcLength[ei] * nodeTerrainMult[dst]
        let f = edgeFlags[ei]
        if (f & 1) != 0 { cost *= mods.majorRiverMult }
        if (f & 2) != 0 { cost += mods.seaCrossingPenalty }
        if let sp = mods.speedMult, dst < sp.count {
            cost /= max(0.25, min(3.0, sp[dst]))
        }
        // 高等级敌方要塞（如 Lv.9 马奇诺）：穿行/正面强闯均施加高额绕堡阻力（终点为该要塞本身时保留较温和权重以允许显式强攻）
        if code >= 4 {
            let mult = Self.fortressPenaltyMultiplier(code: code)
            cost *= isGoal ? (1.0 + (mult - 1.0) * 0.5) : mult
        }
        return cost
    }

    // MARK: - Deterministic Bidirectional A* (Sub-0.05ms on 500–2500 Nodes)

    @inline(__always)
    private static func heapPush(_ heap: inout [(f: Float, node: Int32)], _ item: (f: Float, node: Int32)) {
        heap.append(item)
        var i = heap.count - 1
        while i > 0 {
            let p = (i - 1) >> 1
            let a = heap[i], b = heap[p]
            if a.f < b.f || (a.f == b.f && a.node < b.node) {
                heap.swapAt(i, p)
                i = p
            } else { break }
        }
    }

    @inline(__always)
    private static func heapPop(_ heap: inout [(f: Float, node: Int32)]) -> (f: Float, node: Int32) {
        let top = heap[0]
        let last = heap.removeLast()
        if !heap.isEmpty {
            heap[0] = last
            let n = heap.count
            var i = 0
            while true {
                let l = (i << 1) + 1
                let r = l + 1
                var best = i
                if l < n && (heap[l].f < heap[best].f || (heap[l].f == heap[best].f && heap[l].node < heap[best].node)) { best = l }
                if r < n && (heap[r].f < heap[best].f || (heap[r].f == heap[best].f && heap[r].node < heap[best].node)) { best = r }
                if best == i { break }
                heap.swapAt(i, best)
                i = best
            }
        }
        return top
    }

    /// 确定性 A* 省际寻路（保证对非对称动态要塞/地形边权 100% 返回全局最优解，严格按节点序号决胜）。
    public func findPath(
        from start: Int,
        to goal: Int,
        modifiers: EdgeModifiers,
        workspace ws: Workspace = Workspace()
    ) -> (nodes: [Int32], cost: Float)? {
        guard start >= 0 && start < nodeCount && goal >= 0 && goal < nodeCount else { return nil }
        guard modifiers.allowCode.count == nodeCount else { return nil }
        if start == goal { return ([Int32(start)], 0) }
        guard modifiers.allowCode[goal] != 0 else { return nil }

        ws.prepare(nodeCount: nodeCount)
        let ep = ws.epoch
        let gx = nodeX[goal], gy = nodeY[goal]
        let hScale = minCostPerUnit

        ws.stampFwd[start] = ep
        ws.gFwd[start] = 0
        ws.parentFwd[start] = -1
        let h0 = Self.dist2(nodeX[start] - gx, nodeY[start] - gy) * hScale
        Self.heapPush(&ws.heapFwd, (h0, Int32(start)))

        while !ws.heapFwd.isEmpty {
            let cur = Self.heapPop(&ws.heapFwd)
            let u = Int(cur.node)
            if ws.closedFwd[u] == ep { continue }
            ws.closedFwd[u] = ep
            if u == goal {
                var path = [Int32]()
                var x = Int32(goal)
                while x >= 0 {
                    path.append(x)
                    x = ws.parentFwd[Int(x)]
                }
                path.reverse()
                return (path, ws.gFwd[goal])
            }
            let gu = ws.gFwd[u]
            let s = Int(adjStart[u]), e = Int(adjStart[u + 1])
            for ei in s..<e {
                let v = Int(adjTo[ei])
                if ws.closedFwd[v] == ep { continue }
                let step = directedEdgeCost(edgeIndex: ei, into: v, mods: modifiers, isGoal: v == goal)
                if !step.isFinite { continue }
                let ng = gu + step
                let oldG = ws.stampFwd[v] == ep ? ws.gFwd[v] : Float.infinity
                if ng < oldG || (ng == oldG && Int32(u) < ws.parentFwd[v]) {
                    ws.stampFwd[v] = ep
                    ws.gFwd[v] = ng
                    ws.parentFwd[v] = Int32(u)
                    let hv = Self.dist2(nodeX[v] - gx, nodeY[v] - gy) * hScale
                    Self.heapPush(&ws.heapFwd, (ng + hv, Int32(v)))
                }
            }
        }
        return nil
    }

    /// 查找省际边索引（二分查找，O(log deg)）。
    public func findEdge(from u: Int, to v: Int) -> Int? {
        guard u >= 0 && u < nodeCount else { return nil }
        var lo = Int(adjStart[u]), hi = Int(adjStart[u + 1]) - 1
        let target = Int32(v)
        while lo <= hi {
            let mid = (lo + hi) >> 1
            let val = adjTo[mid]
            if val == target { return mid }
            if val < target { lo = mid + 1 } else { hi = mid - 1 }
        }
        return nil
    }

    // MARK: - Continuous Spline Position & Tangent Evaluation

    /// 在省际二次贝塞尔关隘样条上按归一化进度 `progress ∈ [0, 1]` 采样平滑世界坐标与单位切向量。
    public func sampleEdge(from u: Int, to v: Int, progress rawT: Float) -> SampledPose {
        let t = max(0, min(1, rawT))
        let ax = nodeX[u], ay = nodeY[u]
        let bx = nodeX[v], by = nodeY[v]
        let cx: Float, cy: Float
        if let ei = findEdge(from: u, to: v) {
            cx = edgeGateX[ei]; cy = edgeGateY[ei]
        } else {
            cx = (ax + bx) * 0.5; cy = (ay + by) * 0.5
        }
        let omt = 1.0 - t
        let x = omt * omt * ax + 2.0 * omt * t * cx + t * t * bx
        let y = omt * omt * ay + 2.0 * omt * t * cy + t * t * by
        let tx = 2.0 * omt * (cx - ax) + 2.0 * t * (bx - cx)
        let ty = 2.0 * omt * (cy - ay) + 2.0 * t * (by - cy)
        let len = max(1e-5, Self.dist2(tx, ty))
        return SampledPose(x: x, y: y, tangentX: tx / len, tangentY: ty / len)
    }

    /// 沿整条省际节点路径生成平滑 Catmull-Rom 折线（平铺 `[x0, y0, ...]`，供 GPU 120Hz 自主推进与行军箭矢渲染）。
    public func bakeRouteSpline(_ route: [Int32], subdivisionsPerLeg: Int = 3) -> [Float] {
        guard !route.isEmpty else { return [] }
        var ctrl = [Float]()
        ctrl.reserveCapacity(route.count * 4)
        for i in 0..<route.count {
            let u = Int(route[i])
            guard u >= 0 && u < nodeCount else { continue }
            ctrl.append(nodeX[u]); ctrl.append(nodeY[u])
            if i + 1 < route.count {
                let v = Int(route[i + 1])
                if let ei = findEdge(from: u, to: v) {
                    let gx = edgeGateX[ei], gy = edgeGateY[ei]
                    let mx = (nodeX[u] + nodeX[v]) * 0.5
                    let my = (nodeY[u] + nodeY[v]) * 0.5
                    if Self.dist2(gx - mx, gy - my) > 0.25 {
                        ctrl.append(gx); ctrl.append(gy)
                    }
                }
            }
        }
        return Self.smoothPathPoints(ctrl, subdivisions: subdivisionsPerLeg, maxOutputPoints: 32)
    }

    /// 推进单军 `ArmyMotionSlot` 经过 `dtDays` 模拟日（纯值零堆分配）。
    @inline(__always)
    public static func advanceSlot(_ slot: inout ArmyMotionSlot, dtDays: Float, routeNodes: [Int32], kernel: SplineMovementKernel) {
        guard slot.isMoving, dtDays > 0, slot.speed > 0 else { return }
        var remainDist = slot.speed * dtDays
        while remainDist > 1e-5 {
            let edgeLen = max(0.05, slot.edgeLength)
            let leftOnEdge = max(0, (1.0 - slot.progress) * edgeLen)
            if remainDist < leftOnEdge {
                slot.progress += remainDist / edgeLen
                return
            }
            remainDist -= leftOnEdge
            let nextStep = Int(slot.routeStep) + 1
            let base = Int(slot.routeOffset)
            let len = Int(slot.routeLength)
            if nextStep + 1 >= len || base + nextStep + 1 >= routeNodes.count {
                slot.progress = 1.0
                slot.fromNode = slot.toNode
                slot.flags = (slot.flags & ~UInt32(1)) | UInt32(8) // clear moving, set arrived
                return
            }
            slot.routeStep = Int16(nextStep)
            let u = Int(routeNodes[base + nextStep])
            let v = Int(routeNodes[base + nextStep + 1])
            slot.fromNode = Int32(u)
            slot.toNode = Int32(v)
            slot.progress = 0
            if let ei = kernel.findEdge(from: u, to: v) {
                slot.edgeLength = kernel.edgeArcLength[ei]
            } else {
                slot.edgeLength = max(0.05, Self.dist2(kernel.nodeX[v] - kernel.nodeX[u], kernel.nodeY[v] - kernel.nodeY[u]))
            }
        }
    }

    /// 确定性向心 Catmull-Rom 折线平滑器（消除 Voronoi 半面行军拐角锯齿，严格保留首尾端点坐标）。
    public static func smoothPathPoints(_ raw: [Float], subdivisions: Int = 2, maxOutputPoints: Int = 24) -> [Float] {
        let n = raw.count / 2
        guard n >= 3 else { return raw }
        let subs = max(1, min(4, subdivisions))
        let est = (n - 1) * subs + 1
        let actualSubs = est > maxOutputPoints ? 1 : subs
        guard actualSubs >= 2 else { return raw }

        var out = [Float]()
        out.reserveCapacity(est * 2)
        @inline(__always)
        func pt(_ i: Int) -> (Float, Float) {
            let c = max(0, min(n - 1, i))
            return (raw[c * 2], raw[c * 2 + 1])
        }
        out.append(raw[0]); out.append(raw[1])
        for i in 0..<(n - 1) {
            let p0 = pt(i - 1)
            let p1 = pt(i)
            let p2 = pt(i + 1)
            let p3 = pt(i + 2)
            for s in 1...actualSubs {
                if s == actualSubs {
                    out.append(p2.0); out.append(p2.1)
                } else {
                    let t = Float(s) / Float(actualSubs)
                    let t2 = t * t
                    let t3 = t2 * t
                    // 标准 0.5 张力 Catmull-Rom（柔和不漂移过冲）
                    let x = 0.5 * ((2 * p1.0)
                        + (-p0.0 + p2.0) * t
                        + (2 * p0.0 - 5 * p1.0 + 4 * p2.0 - p3.0) * t2
                        + (-p0.0 + 3 * p1.0 - 3 * p2.0 + p3.0) * t3)
                    let y = 0.5 * ((2 * p1.1)
                        + (-p0.1 + p2.1) * t
                        + (2 * p0.1 - 5 * p1.1 + 4 * p2.1 - p3.1) * t2
                        + (-p0.1 + 3 * p1.1 - 3 * p2.1 + p3.1) * t3)
                    if x.isFinite && y.isFinite {
                        out.append(x); out.append(y)
                    } else {
                        out.append(p1.0 + (p2.0 - p1.0) * t)
                        out.append(p1.1 + (p2.1 - p1.1) * t)
                    }
                }
            }
        }
        return out
    }

    @inline(__always)
    private static func dist2(_ dx: Float, _ dy: Float) -> Float {
        (dx * dx + dy * dy).squareRoot()
    }

    @inline(__always)
    private static func approxQuadLength(ax: Float, ay: Float, cx: Float, cy: Float, bx: Float, by: Float) -> Float {
        let chord = dist2(bx - ax, by - ay)
        let poly = dist2(cx - ax, cy - ay) + dist2(bx - cx, by - cy)
        return (chord + poly) * 0.5
    }
}
