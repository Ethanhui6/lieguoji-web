import Foundation

/// v39.1.9 港口/滩头双环停泊槽位系统 + 海陆合法坐标映射器（仅 App 模式启用，100% 确定性）：
/// 1. `MaritimeCoordResolver`：将任意港口、无港沿海敌岛（如岛屿 39）、敌舰或滩头坐标强制投影到同海域连通分量内的合法可通行水域格，
///    彻底杜绝「海军往陆地撞」与「无港岛屿无法寻路」；
/// 2. `PortSlotSystem`：围绕每个港口/滩头按内圈（停泊/装载）与外圈（警戒/巡逻）生成分散的可通行水域槽位，
///    严禁多支舰队把同一个 `(portX, portY)` 当作唯一终点挤成死锁。
public enum PortSlotSystem {
    public struct WaterSlot: Sendable, Equatable {
        public let cell: Int
        public let point: TravelPoint
        public let ring: Int // 0 = 内环泊位, 1 = 外环警戒位
        public let index: Int

        public init(cell: Int, point: TravelPoint, ring: Int, index: Int) {
            self.cell = cell
            self.point = point
            self.ring = ring
            self.index = index
        }
    }

    private final class WeakBridgeBox {
        weak var ref: ForceBridge?
        init(_ bridge: ForceBridge) { self.ref = bridge }
    }

    /// v39.2.3 港口水域拓扑体检报告（用于校验核心剧本港口连通性与泊位完整性）。
    public struct PortAuditReport: Sendable, Equatable {
        public let totalPorts: Int
        public let healthyPorts: Int
        public let projectedPorts: [String]
        public let isolatedPorts: [String]
        public let emptySlotPorts: [String]
    }

    private struct TopologyCache {
        let weakBridge: WeakBridgeBox
        let portRings: [String: [WaterSlot]]
        let provinceCoastalSea: [Int: [(cell: Int, comp: Int, point: TravelPoint)]]
        let projectedPortIds: [String]
        let isolatedPortIds: [String]
    }

    private static var cache: TopologyCache?

    public static func clearCache() {
        cache = nil
    }

    private static func ensureCache(_ bridge: ForceBridge, sea: Naval.Sea) -> TopologyCache {
        if let c = cache, c.weakBridge.ref === bridge {
            return c
        }
        let g = bridge.graph
        let cfg = AIConfig.current.portSlots

        // 1. 一次 O(Cells + Edges) 扫描建立每个沿海州（包含无港岛屿！）的合法近海邻接水域格表
        var coastalByProv = [Int: [(cell: Int, comp: Int, point: TravelPoint)]]()
        var seenProvCell = Set<UInt64>()
        let n = g.count
        for c in 0..<n {
            let pIdx = Int(g.provinces[c])
            guard pIdx >= 0 else { continue }
            let start = g.linkStart[c], end = g.linkStart[c + 1]
            for e in start..<end {
                let nb = g.linkTo[e]
                guard g.isSea(nb) else { continue }
                let face = g.faces.indices.contains(nb) ? Int(g.faces[nb]) : -1
                let comp = sea.component(face)
                guard comp >= 0 else { continue }
                let pairKey = (UInt64(UInt32(bitPattern: Int32(pIdx))) << 32) | UInt64(UInt32(bitPattern: Int32(nb)))
                if seenProvCell.insert(pairKey).inserted {
                    coastalByProv[pIdx, default: []].append((nb, comp, g.centers[nb]))
                }
            }
        }
        for pIdx in coastalByProv.keys {
            coastalByProv[pIdx]?.sort { a, b in
                if a.comp != b.comp { return a.comp < b.comp }
                return a.cell < b.cell
            }
        }

        // 2. 为每个港口预生成内环 + 外环分散可通行水域槽位（BFS 严格限定同海域连通分量内的 sea cells）
        var portRings = [String: [WaterSlot]]()
        portRings.reserveCapacity(sea.ports.count)
        var projectedPortIds = [String]()
        var isolatedPortIds = [String]()
        let innerTarget = cfg.innerRingSlots
        let outerTarget = cfg.outerRingSlots
        let r1 = cfg.innerRingRadius
        let r2 = cfg.outerRingRadius

        for port in sea.ports {
            let baseCellId = port.node * 2 + 1
            var comp = sea.component(port.node)
            let rootCell: Int
            if let direct = g.cell(id: baseCellId), g.isSea(direct), comp >= 0 {
                rootCell = direct
            } else {
                // v39.2.3：港口锚点意外落在陆格或无效水域分量时，自动投影到最近可通行外海水格，杜绝整港零泊位死锁。
                var fallback: (cell: Int, comp: Int, d2: Double)?
                for c in 0..<n where g.isSea(c) {
                    let face = g.faces.indices.contains(c) ? Int(g.faces[c]) : -1
                    let cComp = sea.component(face)
                    guard cComp >= 0, (comp < 0 || cComp == comp) else { continue }
                    let pt = g.centers[c]
                    let dx = pt.x - port.center.x, dy = pt.y - port.center.y
                    let d2 = dx * dx + dy * dy
                    if fallback == nil || d2 < fallback!.d2 || (d2 == fallback!.d2 && c < fallback!.cell) {
                        fallback = (c, cComp, d2)
                    }
                }
                guard let hit = fallback else {
                    isolatedPortIds.append(port.id)
                    continue
                }
                rootCell = hit.cell
                comp = hit.comp
                projectedPortIds.append(port.id)
            }

            // BFS 收集港口周边 4 跳内的合法同海域水域格
            var visited = Set<Int>([rootCell])
            var queue: [(cell: Int, depth: Int)] = [(rootCell, 0)]
            var qHead = 0
            var ringCands = [(cell: Int, dist: Double, angle: Double, pt: TravelPoint)]()
            while qHead < queue.count {
                let cur = queue[qHead]; qHead += 1
                let pt = g.centers[cur.cell]
                let dx = pt.x - port.center.x, dy = pt.y - port.center.y
                let dist = jsHypot(dx, dy)
                let ang = atan2(dy, dx)
                if cur.cell != rootCell {
                    ringCands.append((cur.cell, dist, ang, pt))
                }
                if cur.depth >= 4 || visited.count >= 48 { continue }
                let s = g.linkStart[cur.cell], e = g.linkStart[cur.cell + 1]
                for edge in s..<e {
                    let nb = g.linkTo[edge]
                    guard g.isSea(nb), !visited.contains(nb) else { continue }
                    let nFace = g.faces.indices.contains(nb) ? Int(g.faces[nb]) : -1
                    guard sea.component(nFace) == comp else { continue }
                    visited.insert(nb)
                    queue.append((nb, cur.depth + 1))
                }
            }

            var slots = [WaterSlot]()
            var usedCells = Set<Int>()
            // 槽位 0 保留港口锚位中心（或最近水域），后续按方位角均分挑选不重叠水域格
            slots.append(WaterSlot(cell: rootCell, point: port.center, ring: 0, index: 0))
            usedCells.insert(rootCell)

            func pickRing(count: Int, desiredR: Double, ringId: Int) {
                guard count > 0, !ringCands.isEmpty else { return }
                for k in 0..<count {
                    let targetAngle = (Double(k) / Double(count)) * 2.0 * Double.pi - Double.pi
                    var best: (cell: Int, pt: TravelPoint, score: Double)?
                    for cand in ringCands where !usedCells.contains(cand.cell) {
                        var dAng = abs(cand.angle - targetAngle)
                        if dAng > Double.pi { dAng = 2.0 * Double.pi - dAng }
                        let distErr = abs(cand.dist - desiredR)
                        let sc = distErr + dAng * max(8.0, desiredR * 0.55)
                        if best == nil || sc < best!.score || (sc == best!.score && cand.cell < best!.cell) {
                            best = (cand.cell, cand.pt, sc)
                        }
                    }
                    if let hit = best {
                        usedCells.insert(hit.cell)
                        slots.append(WaterSlot(cell: hit.cell, point: hit.pt, ring: ringId, index: slots.count))
                    }
                }
            }

            pickRing(count: max(1, innerTarget - 1), desiredR: r1, ringId: 0)
            pickRing(count: outerTarget, desiredR: r2, ringId: 1)
            if visited.count <= 1 {
                isolatedPortIds.append(port.id)
            }
            portRings[port.id] = slots
        }

        let built = TopologyCache(
            weakBridge: WeakBridgeBox(bridge),
            portRings: portRings,
            provinceCoastalSea: coastalByProv,
            projectedPortIds: projectedPortIds.sorted(),
            isolatedPortIds: isolatedPortIds.sorted()
        )
        cache = built
        return built
    }

    /// 审计当前世界全部港口的合法海格投影与双环泊位覆盖率。
    public static func auditPorts(bridge: ForceBridge, sea: Naval.Sea) -> PortAuditReport {
        let topo = ensureCache(bridge, sea: sea)
        var emptySlots = [String]()
        for port in sea.ports {
            if (topo.portRings[port.id] ?? []).isEmpty {
                emptySlots.append(port.id)
            }
        }
        emptySlots.sort()
        let broken = Set(topo.isolatedPortIds).union(emptySlots)
        return PortAuditReport(
            totalPorts: sea.ports.count,
            healthyPorts: max(0, sea.ports.count - broken.count),
            projectedPorts: topo.projectedPortIds,
            isolatedPorts: topo.isolatedPortIds,
            emptySlotPorts: emptySlots
        )
    }

    /// 获取指定港口的全部预计算双环水域槽位（按确定性序号排列）。
    public static func slots(for portId: String, bridge: ForceBridge, sea: Naval.Sea) -> [WaterSlot] {
        ensureCache(bridge, sea: sea).portRings[portId] ?? []
    }

    /// 为一支舰队确定性地分配一个未冲突的港口停泊/警戒水域槽位：
    /// - `preferOuter == true`（守卫舰/巡逻/封锁警戒）优先落位外环槽位，彻底避免与靠港补给/装船编队抢夺港心；
    /// - 若所有槽位均被占用，则按舰队 ID 确定性散列落到外圈，绝不退回单点死锁。
    public static func allocateSlot(
        forFleet fleetId: String,
        port: Naval.Port,
        preferOuter: Bool,
        occupiedCells: inout Set<Int>,
        bridge: ForceBridge,
        sea: Naval.Sea
    ) -> WaterSlot {
        let all = slots(for: port.id, bridge: bridge, sea: sea)
        guard !all.isEmpty else {
            let comp = sea.component(port.node)
            if let direct = bridge.graph.cell(id: port.node * 2 + 1), bridge.graph.isSea(direct) {
                occupiedCells.insert(direct)
                return WaterSlot(cell: direct, point: bridge.graph.centers[direct], ring: 0, index: 0)
            }
            if comp >= 0, let proj = projectToNearestSeaCell(point: port.center, seaComponent: comp, bridge: bridge, sea: sea) {
                occupiedCells.insert(proj.cell)
                return WaterSlot(cell: proj.cell, point: proj.point, ring: 0, index: 0)
            }
            return WaterSlot(cell: -1, point: port.center, ring: 0, index: 0)
        }
        let primary = preferOuter ? all.filter { $0.ring == 1 } : all.filter { $0.ring == 0 }
        let secondary = preferOuter ? all.filter { $0.ring == 0 } : all.filter { $0.ring == 1 }
        let ordered = primary + secondary

        let hash = stableIndex(fleetId, mod: max(1, ordered.count))
        for offset in 0..<ordered.count {
            let slot = ordered[(hash + offset) % ordered.count]
            if !occupiedCells.contains(slot.cell) {
                occupiedCells.insert(slot.cell)
                return slot
            }
        }
        let fallback = ordered[hash % ordered.count]
        occupiedCells.insert(fallback.cell)
        return fallback
    }

    /// 判定舰队当前坐标是否位于目标港口的合法停泊/补给容差范围内（取代 `1e-8` 零容差，彻底修复靠港抽动与无法补粮）。
    public static func isWithinBerthTolerance(
        point: TravelPoint,
        cell: Int,
        port: Naval.Port,
        scale: Double,
        harborCells: Set<Int>?,
        bridge: ForceBridge,
        sea: Naval.Sea
    ) -> Bool {
        let g = bridge.graph
        let face = g.faces.indices.contains(cell) ? Int(g.faces[cell]) : -1
        if face == port.node { return true }
        if let hc = harborCells, face >= 0, hc.contains(face) { return true }
        let ringSlots = slots(for: port.id, bridge: bridge, sea: sea)
        if ringSlots.contains(where: { $0.cell == cell }) { return true }
        let safeScale = (scale.isFinite && scale > 0.1) ? scale : 1.0
        let tol = AIConfig.current.portSlots.berthArrivalTolerance * safeScale
        return jsHypot(point.x - port.center.x, point.y - port.center.y) <= tol
    }

    /// 海陆合法坐标映射器（`MaritimeCoordResolver`）：
    /// 给定目标州索引（即便该岛屿没有任何港口，例如岛屿 39！）与当前舰队所在海域分量，
    /// 返回距离参照点最近、100% 合法可通行的沿海接敌水域格（供主力战舰抵近炮击/封锁/护航抢滩）。
    public static func resolveCoastalWaterCell(
        provinceIndex: Int,
        seaComponent: Int,
        near referencePoint: TravelPoint,
        occupiedCells: Set<Int> = [],
        bridge: ForceBridge,
        sea: Naval.Sea
    ) -> (cell: Int, point: TravelPoint)? {
        let topo = ensureCache(bridge, sea: sea)
        guard let list = topo.provinceCoastalSea[provinceIndex], !list.isEmpty else { return nil }
        let matching = list.filter { $0.comp == seaComponent }
        guard !matching.isEmpty else { return nil }
        var bestUnoccupied: (cell: Int, point: TravelPoint, dist: Double)?
        var bestAny: (cell: Int, point: TravelPoint, dist: Double)?
        for item in matching {
            let d = jsHypot(item.point.x - referencePoint.x, item.point.y - referencePoint.y)
            if bestAny == nil || d < bestAny!.dist || (d == bestAny!.dist && item.cell < bestAny!.cell) {
                bestAny = (item.cell, item.point, d)
            }
            if !occupiedCells.contains(item.cell) {
                if bestUnoccupied == nil || d < bestUnoccupied!.dist || (d == bestUnoccupied!.dist && item.cell < bestUnoccupied!.cell) {
                    bestUnoccupied = (item.cell, item.point, d)
                }
            }
        }
        if let hit = bestUnoccupied { return (hit.cell, hit.point) }
        return bestAny.map { ($0.cell, $0.point) }
    }

    /// 判断某州是否至少有一侧与指定海域连通分量直接临海（无论是否建有港口）。
    public static func isProvinceCoastal(
        provinceIndex: Int,
        seaComponent: Int,
        bridge: ForceBridge,
        sea: Naval.Sea
    ) -> Bool {
        let topo = ensureCache(bridge, sea: sea)
        guard let list = topo.provinceCoastalSea[provinceIndex] else { return false }
        return list.contains { $0.comp == seaComponent }
    }

    /// 将任意世界坐标强制投影到指定海域分量内最近的可通行水域格（用于敌舰拦截点/海上集结点合法化）。
    public static func projectToNearestSeaCell(
        point: TravelPoint,
        seaComponent: Int,
        bridge: ForceBridge,
        sea: Naval.Sea
    ) -> (cell: Int, point: TravelPoint)? {
        let g = bridge.graph
        var best: (cell: Int, point: TravelPoint, d2: Double)?
        for c in 0..<g.count where g.isSea(c) {
            let face = g.faces.indices.contains(c) ? Int(g.faces[c]) : -1
            guard sea.component(face) == seaComponent else { continue }
            let pt = g.centers[c]
            let dx = pt.x - point.x, dy = pt.y - point.y
            let d2 = dx * dx + dy * dy
            if best == nil || d2 < best!.d2 || (d2 == best!.d2 && c < best!.cell) {
                best = (c, pt, d2)
            }
        }
        return best.map { ($0.cell, $0.point) }
    }

    private static func stableIndex(_ key: String, mod: Int) -> Int {
        var h: UInt64 = 14695981039346656037
        for b in key.utf8 {
            h ^= UInt64(b)
            h &*= 1099511628211
        }
        return Int(h % UInt64(max(1, mod)))
    }
}
