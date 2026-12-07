import Foundation

/// v38.0.7：真实海上领土、国际海洋法等距中线领海/专属经济区（EEZ）、18 大战略海峡实控与海域制海权引擎。
/// - 地图渲染侧：基于 `WorldMap` Voronoi 海域格子与边表执行多源同步 BFS（国际海洋法等距中线原则），
///   1–2 跳为领海（Territorial Waters），3–4 跳为专属经济区（EEZ），同距相遇且交战则标为争议海域；
///   直接生成 Early-Z 海面透明染色网格（6-float stride `ColoredMesh`）与海上国界线（8-float stride `BorderRibbonMesh`）。
/// - 推演引擎侧：融合真实港口控制、海军舰队布防与离线 GIS 包中 18 大全球战略海峡通道，
///   输出各国领海规模、制海权百分比、被封锁率、渔业/近海资源产出、实控海峡与争议海峡清单，
///   供宏观经济（`MacroEconomy`）、实体海运商路（`TradeRoutes`）与海陆联合两栖 AI（`WarCouncil`）实时调用。
public enum MaritimeTerritory {

    // MARK: - Map-Space Voronoi Maritime Partitioning (Rendering & Spatial Analytics)

    public enum SeaZoneTier: UInt8, Sendable {
        case highSeas = 0      // 公海
        case territorial = 1   // 领海（近岸 1–2 跳，完全主权海域）
        case eez = 2           // 专属经济区（3–4 跳，渔盐与大陆架资源区）
    }

    public struct SeaTopology: Sendable {
        public let key: UInt64
        public let seaCells: [Int]
        /// 仅包含海域格子的邻接海格与对应 Voronoi 边索引。
        public let seaNeighbors: [[(cell: Int, edgeIndex: Int)]]
        /// 每个靠岸海格紧邻的陆地州索引列表（去重排序，确保确定性）。
        public let coastProvinces: [[Int]]
        public let coastalSeaCells: [Int]
        /// 每个海格的确定性资源基底（0...1：渔场肥度与近海油气/盐场潜力）。
        public let fisheryPotential: [Float]
        public let offshorePotential: [Float]
    }

    public struct NationSeaMetrics: Sendable, Equatable {
        public var territorialCells: Int = 0
        public var eezCells: Int = 0
        public var contestedCells: Int = 0
        public var fisheryScore: Double = 0
        public var offshoreScore: Double = 0
    }

    public struct MapMaritimePartition: Sendable {
        public let cellOwner: [Int]          // cell -> nationIndex (-1 for high seas / land)
        public let cellTier: [SeaZoneTier]   // cell -> .highSeas / .territorial / .eez
        public let cellDistance: [UInt8]     // cell -> hops from coast (1...4, 0 for unowned/land)
        public let cellContested: [Bool]     // cell -> true on wartime equidistant clash / overlapping coast
        public let nationMetrics: [Int: NationSeaMetrics]
    }

    private final class TopologyCacheBox: @unchecked Sendable {
        private let lock = NSLock()
        private var cached: SeaTopology?

        func topology(for map: WorldMap) -> SeaTopology {
            var h: UInt64 = 14695981039346656037
            @inline(__always) func mix(_ v: UInt64) { h = (h ^ v) &* 1099511628211 }
            mix(UInt64(map.cellCount))
            mix(UInt64(map.edges.count))
            mix(UInt64(map.width.bitPattern))
            mix(UInt64(map.height.bitPattern))
            mix(UInt64(map.meta.provinces.count))

            lock.lock()
            if let existing = cached, existing.key == h {
                lock.unlock()
                return existing
            }
            lock.unlock()

            let built = MaritimeTerritory.buildTopology(for: map, key: h)
            lock.lock()
            cached = built
            lock.unlock()
            return built
        }

        func clear() {
            lock.lock()
            cached = nil
            lock.unlock()
        }
    }

    private static let topologyCache = TopologyCacheBox()

    public static func clearCache() {
        topologyCache.clear()
        simCache.clear()
        straitAnchorCache.clear()
    }

    /// v38.3.4：诊断计数（验证内容指纹缓存在无变化日零重建、领土/战局/舰队变动时瞬间失效）。
    public static func cacheRebuildCount() -> Int {
        simCache.rebuildCount()
    }

    /// 预构世界地图 Voronoi 海域拓扑图（每张地图仅构图一次，耗时 ~1–2 ms）。
    public static func buildTopology(for map: WorldMap, key: UInt64 = 0) -> SeaTopology {
        let n = map.cellCount
        var seaNeighbors = Array(repeating: [(cell: Int, edgeIndex: Int)](), count: n)
        var coastProvinces = Array(repeating: [Int](), count: n)
        var isSea = [Bool](repeating: false, count: n)
        var seaCells = [Int]()
        seaCells.reserveCapacity(n / 2)

        var fisheryPotential = [Float](repeating: 0, count: n)
        var offshorePotential = [Float](repeating: 0, count: n)
        let w = max(Float(1), map.width)
        let ht = max(Float(1), map.height)

        for c in 0..<n where !map.isLand(c) {
            isSea[c] = true
            seaCells.append(c)
            let sx: Double = (c * 2 + 1 < map.sites.count) ? Double(map.sites[c * 2] / w) : 0.5
            let sy: Double = (c * 2 + 1 < map.sites.count) ? Double(map.sites[c * 2 + 1] / ht) : 0.5
            // 确定性空间谐波场：温带大陆架渔场更肥美，特定盆地大陆架富含油气/海盐
            let latBand: Double = 1.0 - abs(sy - 0.5) * 1.4
            let wave1: Double = sin(sx * 19.3 + sy * 11.7) * 0.5 + 0.5
            let wave2: Double = cos(sx * 29.1 - sy * 23.4) * 0.5 + 0.5
            let rawFish: Double = 0.35 + latBand * 0.35 + wave1 * 0.30
            let rawOffshore: Double = wave2 * wave2 * 0.85 + 0.10
            fisheryPotential[c] = Float(max(0.15, min(1.0, rawFish)))
            offshorePotential[c] = Float(max(0.05, min(1.0, rawOffshore)))
        }

        for (ei, edge) in map.edges.enumerated() {
            let a = Int(edge.a), b = Int(edge.b)
            guard a >= 0 && a < n && b >= 0 && b < n else { continue }
            let seaA = isSea[a], seaB = isSea[b]
            if seaA && seaB {
                seaNeighbors[a].append((b, ei))
                seaNeighbors[b].append((a, ei))
            } else if seaA && !seaB {
                let p = Int(map.province[b])
                if p >= 0 && !coastProvinces[a].contains(p) {
                    coastProvinces[a].append(p)
                }
            } else if !seaA && seaB {
                let p = Int(map.province[a])
                if p >= 0 && !coastProvinces[b].contains(p) {
                    coastProvinces[b].append(p)
                }
            }
        }

        var coastalSeaCells = [Int]()
        coastalSeaCells.reserveCapacity(seaCells.count / 4)
        for c in seaCells where !coastProvinces[c].isEmpty {
            coastProvinces[c].sort()
            coastalSeaCells.append(c)
        }

        return SeaTopology(
            key: key,
            seaCells: seaCells,
            seaNeighbors: seaNeighbors,
            coastProvinces: coastProvinces,
            coastalSeaCells: coastalSeaCells,
            fisheryPotential: fisheryPotential,
            offshorePotential: offshorePotential
        )
    }

    @inline(__always)
    public static func warPairKey(_ a: Int, _ b: Int) -> UInt64 {
        let lo = UInt64(min(a, b)), hi = UInt64(max(a, b))
        return (lo << 32) | hi
    }

    /// 国际海洋法等距中线分区（UNCLOS Equidistant Median-Line BFS）：
    /// - 跳数 1–2：领海（Territorial Waters）；跳数 3–4：专属经济区（EEZ）；超出为公海。
    /// - 两邻国海浪在等距离相遇时天然形成等距中线；若两国正处于交战状态，中线两侧海域记为争议海。
    public static func partitionMap(
        _ map: WorldMap,
        owners: [Int],
        warPairs: Set<UInt64> = [],
        territorialHops: Int = 2,
        eezHops: Int = 4
    ) -> MapMaritimePartition {
        let topo = topologyCache.topology(for: map)
        let n = map.cellCount
        let maxHops = max(territorialHops, eezHops)

        var cellOwner = [Int](repeating: -1, count: n)
        var cellDist = [UInt8](repeating: 0, count: n)
        var cellTier = [SeaZoneTier](repeating: .highSeas, count: n)
        var cellContested = [Bool](repeating: false, count: n)

        var queue = [Int]()
        queue.reserveCapacity(topo.seaCells.count)

        // 1. 海岸线播种（第 1 跳领海）
        for cell in topo.coastalSeaCells {
            var bestOwner = Int.max
            var secondOwner = -1
            for pid in topo.coastProvinces[cell] {
                guard owners.indices.contains(pid) else { continue }
                let own = owners[pid]
                guard own >= 0 else { continue }
                if own < bestOwner {
                    if bestOwner != Int.max { secondOwner = bestOwner }
                    bestOwner = own
                } else if own != bestOwner && secondOwner < 0 {
                    secondOwner = own
                }
            }
            if bestOwner != Int.max {
                cellOwner[cell] = bestOwner
                cellDist[cell] = 1
                cellTier[cell] = .territorial
                if secondOwner >= 0 && warPairs.contains(warPairKey(bestOwner, secondOwner)) {
                    cellContested[cell] = true
                }
                queue.append(cell)
            }
        }

        // 2. 多源同步 BFS 向外延伸领海（2 跳）与专属经济区（3–4 跳），天然按等距中线划分
        var head = 0
        while head < queue.count {
            let cur = queue[head]
            head += 1
            let d = Int(cellDist[cur])
            if d >= maxHops { continue }
            let own = cellOwner[cur]
            let nextDist = UInt8(d + 1)
            let nextTier: SeaZoneTier = (d + 1 <= territorialHops) ? .territorial : .eez

            for nb in topo.seaNeighbors[cur] {
                let nc = nb.cell
                let existingDist = cellDist[nc]
                if existingDist == 0 {
                    cellOwner[nc] = own
                    cellDist[nc] = nextDist
                    cellTier[nc] = nextTier
                    queue.append(nc)
                } else if existingDist == nextDist {
                    let prevOwn = cellOwner[nc]
                    if prevOwn != own && prevOwn >= 0 {
                        // 等距相遇：小索引确定性归属，若两国交战则标为争议海域
                        if warPairs.contains(warPairKey(prevOwn, own)) {
                            cellContested[nc] = true
                            cellContested[cur] = true
                        }
                        if own < prevOwn {
                            cellOwner[nc] = own
                        }
                    }
                } else if cellOwner[nc] >= 0 && cellOwner[nc] != own {
                    if warPairs.contains(warPairKey(cellOwner[nc], own)) {
                        cellContested[nc] = true
                        cellContested[cur] = true
                    }
                }
            }
        }

        // 3. 汇总各国领海/专属经济区/渔业与近海资源指标
        var metrics = [Int: NationSeaMetrics]()
        for c in topo.seaCells {
            let own = cellOwner[c]
            guard own >= 0 else { continue }
            var m = metrics[own] ?? NationSeaMetrics()
            if cellTier[c] == .territorial {
                m.territorialCells += 1
                m.fisheryScore += Double(topo.fisheryPotential[c]) * 1.15
                m.offshoreScore += Double(topo.offshorePotential[c]) * 0.70
            } else if cellTier[c] == .eez {
                m.eezCells += 1
                m.fisheryScore += Double(topo.fisheryPotential[c]) * 0.75
                m.offshoreScore += Double(topo.offshorePotential[c]) * 1.25
            }
            if cellContested[c] {
                m.contestedCells += 1
            }
            metrics[own] = m
        }

        return MapMaritimePartition(
            cellOwner: cellOwner,
            cellTier: cellTier,
            cellDistance: cellDist,
            cellContested: cellContested,
            nationMetrics: metrics
        )
    }

    /// 构建 Metal 真实海上领土渲染网格（`fillVertices` 6-float stride + `borderVertices` 8-float stride）。
    /// - 严格遵循《列国纪》宣纸古舆图三色克制原则：领海采用国家主色与海碧宣纸色柔混，争议海采用克制朱砂警色，绝不出现刺眼霓虹色块。
    public static func buildMesh(
        map: WorldMap,
        owners: [Int],
        nationColors: [RGB],
        warPairs: Set<UInt64> = [],
        emphasized: Bool
    ) -> (fillVertices: [Float], borderVertices: [Float], partition: MapMaritimePartition) {
        let topo = topologyCache.topology(for: map)
        let part = partitionMap(map, owners: owners, warPairs: warPairs)

        var fillMesh = ColoredMesh()
        var borderMesh = MapLayers.BorderRibbonMesh()

        let seaTintBase = RGB(0.62, 0.76, 0.79)      // 温润古舆图海碧底色
        let contestRed = RGB(0.76, 0.24, 0.20)       // 宣纸印泥朱砂警色
        let maritimeInk = RGB(0.16, 0.30, 0.42)      // 靛青海上国界线
        let eezInk = RGB(0.30, 0.46, 0.54)           // 浅青专属经济区外缘线

        // 1. 海域格子填色（领海较凝练、EEZ 更轻透、争议海标朱砂）
        for c in topo.seaCells {
            let own = part.cellOwner[c]
            guard own >= 0 else { continue }
            let tier = part.cellTier[c]
            if !emphasized && tier == .eez && !part.cellContested[c] {
                // 常规政区图下只柔和勾勒近岸领海与战时争议海，保持海面清透不喧宾夺主
                continue
            }
            let start = Int(map.offsets[c])
            let end = Int(map.offsets[c + 1])
            guard end - start >= 3 else { continue }
            var poly = [Float]()
            poly.reserveCapacity((end - start) * 2)
            for vi in start..<end {
                poly.append(map.vertices[vi * 2])
                poly.append(map.vertices[vi * 2 + 1])
            }
            let rawCol = nationColors.indices.contains(own) ? nationColors[own] : seaTintBase
            let blended = RGB(
                rawCol.r * 0.72 + seaTintBase.r * 0.28,
                rawCol.g * 0.72 + seaTintBase.g * 0.28,
                rawCol.b * 0.72 + seaTintBase.b * 0.28
            )
            let col: RGB
            let alpha: Float
            if part.cellContested[c] {
                col = RGB(blended.r * 0.42 + contestRed.r * 0.58, blended.g * 0.42 + contestRed.g * 0.58, blended.b * 0.42 + contestRed.b * 0.58)
                alpha = emphasized ? 0.66 : 0.44
            } else if tier == .territorial {
                col = blended
                alpha = (part.cellDistance[c] <= 1) ? (emphasized ? 0.58 : 0.34) : (emphasized ? 0.42 : 0.20)
            } else {
                col = RGB(blended.r * 0.55 + seaTintBase.r * 0.45, blended.g * 0.55 + seaTintBase.g * 0.45, blended.b * 0.55 + seaTintBase.b * 0.45)
                alpha = (part.cellDistance[c] <= 3) ? 0.25 : 0.16
            }
            fillMesh.fill(poly, col, alpha: alpha)
        }

        // 2. 海上国界线与领海/专属经济区外缘界线（直接提取 Voronoi 共享海边，曲线自然且精确）
        let intlWidth = max(Float(0.65), map.width * (emphasized ? 0.00145 : 0.00105))
        let tierWidth = max(Float(0.45), map.width * (emphasized ? 0.00090 : 0.00072))

        for edge in map.edges {
            let a = Int(edge.a), b = Int(edge.b)
            guard a >= 0 && a < map.cellCount && b >= 0 && b < map.cellCount else { continue }
            guard !map.isLand(a) && !map.isLand(b) else { continue }
            let oa = part.cellOwner[a], ob = part.cellOwner[b]
            if oa == ob && part.cellTier[a] == part.cellTier[b] { continue }

            let seg: [Float] = [edge.x1, edge.y1, edge.x2, edge.y2]
            if oa >= 0 && ob >= 0 && oa != ob {
                // 两国海上等距国界线
                let atWar = warPairs.contains(warPairKey(oa, ob))
                let lineCol = atWar ? contestRed : maritimeInk
                borderMesh.strokePolyline(seg, width: atWar ? intlWidth * 1.25 : intlWidth, lineCol, alpha: atWar ? 0.94 : (emphasized ? 0.86 : 0.66))
            } else if (oa >= 0) != (ob >= 0) {
                // 专属经济区（或常规模式下领海）外缘线
                if emphasized {
                    borderMesh.strokePolyline(seg, width: tierWidth, eezInk, alpha: 0.52)
                }
            } else if oa == ob && oa >= 0 {
                // 领海与专属经济区分界线（12 海里线）
                let ta = part.cellTier[a], tb = part.cellTier[b]
                if (ta == .territorial && tb == .eez) || (ta == .eez && tb == .territorial) {
                    let ownCol = nationColors.indices.contains(oa) ? nationColors[oa] : maritimeInk
                    let darkLine = RGB(ownCol.r * 0.45 + maritimeInk.r * 0.55, ownCol.g * 0.45 + maritimeInk.g * 0.55, ownCol.b * 0.45 + maritimeInk.b * 0.55)
                    borderMesh.strokePolyline(seg, width: tierWidth, darkLine, alpha: emphasized ? 0.68 : 0.44)
                }
            }
        }

        return (fillMesh.vertices, borderMesh.vertices, part)
    }

    // MARK: - Simulation-Side Sea Control, Named Sea Zones & 18 Strategic Straits

    public struct StraitControlStatus: Sendable, Equatable {
        public let id: String
        public let name: String
        public let x: Double
        public let y: Double
        public let controllerId: String?
        public let shoreNations: [String]
        public let contested: Bool
        public let blockaded: Bool
        public let tollRate: Double
        public let navalBlockadeSensitive: Bool
    }

    public struct NationMaritimeStatus: Sendable, Equatable {
        public let nationId: String
        public let coastalProvinces: Int
        public let totalPorts: Int
        public let unblockedPorts: Int
        public let territorialSeaShare: Double   // 0...1 占世界可通航近海比例
        public let seaControlPct: Int            // 0...100 制海权掌控度
        public let blockadedPct: Int             // 0...100 港口被封锁率
        public let fisheryYield: Double          // 月度渔盐基础产值
        public let offshoreYield: Double         // 月度近海大陆架/海贸资源产值
        public let controlledStraits: [String]   // 实控战略海峡名称
        public let contestedStraits: [String]    // 争夺中的战略海峡名称
        public let seaZones: [String]            // 濒临的主要海域名称
    }

    public struct WorldMaritimeSnapshot: Sendable {
        public let day: Int
        public let nations: [String: NationMaritimeStatus]
        public let straits: [StraitControlStatus]
    }

    private final class StraitAnchorCacheBox: @unchecked Sendable {
        struct StraitAnchor: Sendable {
            let strait: GISPackLoader.StraitCorridor
            let midX: Double
            let midY: Double
            let ax: Double
            let ay: Double
            let bx: Double
            let by: Double
            /// 距海峡 A/B 两岸最近的最多 4 个州索引（距离升序），正常局首项即命中，免除每次评估 18 × 560 次 hypot()！
            let nearA: [Int]
            let nearB: [Int]
            let valid: Bool
        }
        private let lock = NSLock()
        private var key: UInt64 = 0
        private var anchors: [StraitAnchor] = []

        func anchors(
            region: HistoricalRegion,
            worldW: Double,
            worldH: Double,
            scale: Double,
            soa: WorldSoA
        ) -> [StraitAnchor] {
            var h: UInt64 = 14695981039346656037
            @inline(__always) func mix(_ v: UInt64) { h = (h ^ v) &* 1099511628211 }
            for b in region.rawValue.utf8 { mix(UInt64(b)) }
            mix(UInt64(soa.provinceCount))
            mix(worldW.bitPattern)
            mix(worldH.bitPattern)
            mix(scale.bitPattern)
            if soa.provinceCount > 0 {
                mix(soa.provCenterX[0].bitPattern)
                mix(soa.provCenterX[soa.provinceCount - 1].bitPattern)
            }
            lock.lock()
            if key == h && !anchors.isEmpty {
                let hit = anchors
                lock.unlock()
                return hit
            }
            lock.unlock()

            let corridors = HistoricalBasemaps.straitCorridors(region: region)
            let pCount = soa.provinceCount
            let px = soa.provCenterX, py = soa.provCenterY
            var built = [StraitAnchor]()
            built.reserveCapacity(corridors.count)
            for st in corridors {
                let ptA = HistoricalBasemaps.project(lon: st.lonA, lat: st.latA, region: region, width: worldW, height: worldH)
                let ptB = HistoricalBasemaps.project(lon: st.lonB, lat: st.latB, region: region, width: worldW, height: worldH)
                let midX = (ptA.x + ptB.x) * 0.5 * scale
                let midY = (ptA.y + ptB.y) * 0.5 * scale
                let inBounds = midX >= 0 && midX <= worldW * scale && midY >= 0 && midY <= worldH * scale
                let ax = ptA.x * scale, ay = ptA.y * scale
                let bx = ptB.x * scale, by = ptB.y * scale
                if !inBounds || pCount == 0 {
                    built.append(StraitAnchor(strait: st, midX: midX, midY: midY, ax: ax, ay: ay, bx: bx, by: by, nearA: [], nearB: [], valid: false))
                    continue
                }
                var topA = [(idx: Int, d2: Double)]()
                var topB = [(idx: Int, d2: Double)]()
                topA.reserveCapacity(5); topB.reserveCapacity(5)
                @inline(__always) func insertTop4(_ list: inout [(idx: Int, d2: Double)], idx: Int, d2: Double) {
                    if list.count < 4 {
                        list.append((idx, d2))
                        var k = list.count - 1
                        while k > 0 && list[k].d2 < list[k - 1].d2 {
                            list.swapAt(k, k - 1); k -= 1
                        }
                    } else if d2 < list[3].d2 {
                        list[3] = (idx, d2)
                        var k = 3
                        while k > 0 && list[k].d2 < list[k - 1].d2 {
                            list.swapAt(k, k - 1); k -= 1
                        }
                    }
                }
                for i in 0..<pCount {
                    let dxA = px[i] - ax, dyA = py[i] - ay
                    insertTop4(&topA, idx: i, d2: dxA * dxA + dyA * dyA)
                    let dxB = px[i] - bx, dyB = py[i] - by
                    insertTop4(&topB, idx: i, d2: dxB * dxB + dyB * dyB)
                }
                built.append(StraitAnchor(
                    strait: st, midX: midX, midY: midY, ax: ax, ay: ay, bx: bx, by: by,
                    nearA: topA.map(\.idx), nearB: topB.map(\.idx), valid: true
                ))
            }
            lock.lock()
            key = h
            anchors = built
            lock.unlock()
            return built
        }

        func clear() {
            lock.lock()
            key = 0
            anchors.removeAll(keepingCapacity: false)
            lock.unlock()
        }
    }

    private final class SimCacheBox: @unchecked Sendable {
        private let lock = NSLock()
        private var world: WeakBox<JS>?
        private var sig: UInt64 = 0
        private var snapshot: WorldMaritimeSnapshot?
        private var rebuilds: Int = 0

        func get(run: JS, sig: UInt64, day: Int) -> WorldMaritimeSnapshot? {
            lock.lock(); defer { lock.unlock() }
            if world?.ref === run && self.sig == sig, let snap = snapshot {
                if snap.day == day { return snap }
                return WorldMaritimeSnapshot(day: day, nations: snap.nations, straits: snap.straits)
            }
            return nil
        }

        func set(run: JS, sig: UInt64, snapshot: WorldMaritimeSnapshot) {
            lock.lock()
            self.world = WeakBox(run)
            self.sig = sig
            self.snapshot = snapshot
            self.rebuilds += 1
            lock.unlock()
        }

        func rebuildCount() -> Int {
            lock.lock()
            defer { lock.unlock() }
            return rebuilds
        }

        func clear() {
            lock.lock()
            world = nil
            sig = 0
            snapshot = nil
            rebuilds = 0
            lock.unlock()
        }
    }

    private static let straitAnchorCache = StraitAnchorCacheBox()
    private static let simCache = SimCacheBox()

    /// 根据当前世界状态实时评估各国领海实力、港口封锁率、制海权百分比与 18 大战略海峡实控归属。
    /// v38.3.4：改用 `WeakBox<JS>` + 真实状态内容指纹（领土归属哈希 + 交战签名 + 港口控制版本 + 舰队位置与规模 + 时代/航海科技），
    /// 无变化跨日 O(1) 零重算命中，任意州郡易主、宣战/停战、舰队调动或封锁立即失效！
    public static func evaluate(_ r: JS, soa existingSoA: WorldSoA? = nil) -> WorldMaritimeSnapshot {
        let day = Int(r.world.day.optionalNumber ?? 0)
        let soa = existingSoA ?? WorldSoA.shared(for: r)
        let fleets = Naval.fleets(r)
        let portRev = r.portControl.isNull ? 0.0 : r.portControl.revision.asNumber
        let portCnt = (!r.portControl.isNull && !r.portControl.ports.isNull) ? r.portControl.ports.objectCount : 0
        let blkCnt = (!r.regimes.isNull && !r.regimes.blockadedPorts.isNull) ? r.regimes.blockadedPorts.objectCount : 0
        let fRev = r.fleetPositions.isNull ? 0.0 : r.fleetPositions.revision.asNumber
        let era = HistoricalEra.current(r)

        var sig: UInt64 = 14695981039346656037
        @inline(__always) func mix(_ v: UInt64) { sig = (sig ^ v) &* 1099511628211 }
        mix(soa.provControllerHash)
        mix(soa.warSig)
        mix(UInt64(soa.nationCount))
        mix(UInt64(soa.provinceCount))
        mix(portRev.bitPattern)
        mix(UInt64(portCnt))
        mix(UInt64(blkCnt))
        mix(fRev.bitPattern)
        mix(UInt64(fleets.count))
        for b in era.rawValue.utf8 { mix(UInt64(b)) }
        for fl in fleets where fl.status.asString != "lost" {
            let sh = fl.ships.asInt
            if sh > 0 { mix(UInt64(sh) &* 131 &+ UInt64(bitPattern: Int64(ObjectIdentifier(fl).hashValue))) }
        }
        if !r.regimes.isNull && !r.regimes.tech.isNull {
            r.regimes.tech.forEachEntry { _, row in
                mix(UInt64(row["naval"].safeOptionalInt ?? 0) &+ 1)
            }
        }
        if sig == 0 { sig = 1 }

        if let hit = simCache.get(run: r, sig: sig, day: day) {
            return hit
        }

        let provinces = r.world.provinces.asArray
        let nations = r.world.nations.asArray
        let provIndex = soa.provIndex
        let portEntries = (!r.portControl.isNull && !r.portControl.ports.isNull) ? r.portControl.ports.objectEntries : []

        // 1. 交战关系表（直接复用 WorldSoA 交战位图，零重复扫描全图关系数组）
        var warEnemies = [String: Set<String>]()
        if soa.warCount > 0 {
            let stride = soa.wordStride
            let nIds = soa.nationIds
            for aIdx in 0..<soa.nationCount where soa.hasAnyWar[aIdx] != 0 {
                var set = Set<String>()
                let base = aIdx * stride
                for w in 0..<stride {
                    var bits = soa.warBits[base + w]
                    while bits != 0 {
                        let tz = bits.trailingZeroBitCount
                        let bIdx = (w << 6) + tz
                        if bIdx < soa.nationCount && bIdx != aIdx { set.insert(nIds[bIdx]) }
                        bits &= bits &- 1
                    }
                }
                if !set.isEmpty { warEnemies[nIds[aIdx]] = set }
            }
        }

        // 2. 沿海州与港口封锁统计（直接使用 WorldSoA 连续归属数组）
        var coastalProvs = [String: Int]()
        var totalPorts = [String: Int]()
        var unblockedPorts = [String: Int]()
        let pCtrl = soa.provController
        let nIds = soa.nationIds
        let pCount = soa.provinceCount
        @inline(__always) func ownerOfProvIdx(_ idx: Int) -> String {
            guard idx >= 0 && idx < pCount else { return "" }
            let ci = Int(pCtrl[idx])
            return (ci >= 0 && ci < nIds.count) ? nIds[ci] : (idx < provinces.count ? (provinces[idx].controller.optionalString ?? "") : "")
        }

        if let sea = Naval.sea {
            var seenCoastal = Set<Int>()
            for port in sea.ports {
                guard let idx = provIndex[port.provinceId] else { continue }
                let own = ownerOfProvIdx(idx)
                guard !own.isEmpty else { continue }
                if seenCoastal.insert(idx).inserted {
                    coastalProvs[own, default: 0] += 1
                }
            }
        }
        let blockadedObj = (!r.regimes.isNull && !r.regimes.blockadedPorts.isNull) ? r.regimes.blockadedPorts : JS.null
        for (pid, pc) in portEntries {
            let landOwner = pc.landOwnerId.optionalString ?? (provIndex[pid].map { ownerOfProvIdx($0) } ?? "")
            guard !landOwner.isEmpty else { continue }
            let occ = pc.occupierId.optionalString ?? landOwner
            totalPorts[landOwner, default: 0] += 1
            if coastalProvs[landOwner, default: 0] < totalPorts[landOwner, default: 0] {
                coastalProvs[landOwner] = totalPorts[landOwner, default: 0]
            }
            let isWarBlocked = ((occ != landOwner) && soa.isAtWar(landOwner, occ)) || (!blockadedObj.isNull && blockadedObj[pid].isTruthy)
            if !isWarBlocked {
                unblockedPorts[landOwner, default: 0] += 1
            }
        }

        // 3. 各国活跃舰队实力与坐标
        struct FleetPos { let nation: String; let power: Double; let x: Double; let y: Double; let mission: MaritimeWarfare.FleetMission }
        var fleetList = [FleetPos]()
        var nationFleetPower = [String: Double]()
        let bridge = Armies.bridge
        for fl in fleets where fl.status.asString != "lost" && fl.ships.asInt > 0 {
            let nid = fl.nationId.asString
            let ships = max(1, fl.ships.asInt)
            let meta = MaritimeWarfare.fleetMeta(r, fleet: fl)
            let pwr = Double(ships) * (1.0 + meta.heavyShare * 0.6 + Double(meta.rank) * 0.15)
            nationFleetPower[nid, default: 0] += pwr
            var fx = 0.0, fy = 0.0
            if let b = bridge, !r.fleetPositions.isNull {
                let rec = r.fleetPositions.records[fl.id.asString]
                if !rec.isNull {
                    let loc = b.graph.location(b.travel(rec))
                    fx = loc.point.x; fy = loc.point.y
                }
            }
            fleetList.append(FleetPos(nation: nid, power: pwr, x: fx, y: fy, mission: meta.mission))
        }

        // 4. 映射 18 大战略海峡通道（使用预投影静态海峡-两岸州锚点表，O(1) 读取两岸实控国取代 18 × 560 次 hypot！）
        let region: HistoricalRegion
        if !r.regimes.isNull, let scId = r.regimes.historicalScenarioId.optionalString,
           let spec = HistoricalScenarios.scenario(id: scId) {
            region = spec.region
        } else {
            region = .custom
        }
        let worldW = max(1.0, r.world.width.optionalNumber ?? 1000.0)
        let worldH = max(1.0, r.world.height.optionalNumber ?? 620.0)
        let scale = max(0.001, r.scale.optionalNumber ?? (1000.0 / max(worldW, worldH)))

        var straitStatuses = [StraitControlStatus]()
        var nationControlledStraits = [String: [String]]()
        var nationContestedStraits = [String: [String]]()

        if region != .custom {
            let anchors = straitAnchorCache.anchors(region: region, worldW: worldW, worldH: worldH, scale: scale, soa: soa)
            let searchRadius = 110.0 // 归一化 1000 坐标尺下的海峡控制辐射半径
            let maxShoreDist = searchRadius * 1.4
            let px = soa.provCenterX, py = soa.provCenterY

            for anchor in anchors where anchor.valid {
                let st = anchor.strait
                let midX = anchor.midX, midY = anchor.midY

                var bestDistA = Double.greatestFiniteMagnitude
                var ownerA: String?
                for idx in anchor.nearA {
                    let own = ownerOfProvIdx(idx)
                    if !own.isEmpty {
                        bestDistA = hypot(px[idx] - anchor.ax, py[idx] - anchor.ay)
                        ownerA = own
                        break
                    }
                }
                if ownerA == nil {
                    for idx in 0..<pCount {
                        let own = ownerOfProvIdx(idx)
                        if own.isEmpty { continue }
                        let d = hypot(px[idx] - anchor.ax, py[idx] - anchor.ay)
                        if d < bestDistA { bestDistA = d; ownerA = own }
                    }
                }

                var bestDistB = Double.greatestFiniteMagnitude
                var ownerB: String?
                for idx in anchor.nearB {
                    let own = ownerOfProvIdx(idx)
                    if !own.isEmpty {
                        bestDistB = hypot(px[idx] - anchor.bx, py[idx] - anchor.by)
                        ownerB = own
                        break
                    }
                }
                if ownerB == nil {
                    for idx in 0..<pCount {
                        let own = ownerOfProvIdx(idx)
                        if own.isEmpty { continue }
                        let d = hypot(px[idx] - anchor.bx, py[idx] - anchor.by)
                        if d < bestDistB { bestDistB = d; ownerB = own }
                    }
                }
                guard bestDistA < maxShoreDist || bestDistB < maxShoreDist else { continue }

                var shoreSet = [String]()
                if let a = ownerA, !shoreSet.contains(a) { shoreSet.append(a) }
                if let b = ownerB, !shoreSet.contains(b) { shoreSet.append(b) }

                // 统计海峡附近活跃舰队力量
                var localPower = [String: Double]()
                var blockadePresent = false
                for fl in fleetList {
                    let d = hypot(fl.x - midX, fl.y - midY)
                    if d <= searchRadius {
                        localPower[fl.nation, default: 0] += fl.power
                        if fl.mission == .blockade || fl.mission == .raid { blockadePresent = true }
                    }
                }
                // 岸基炮台/海岸控制权折算力量
                if let a = ownerA { localPower[a, default: 0] += 8.0 }
                if let b = ownerB { localPower[b, default: 0] += 8.0 }

                let sortedPower = localPower.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
                let leader = sortedPower.first?.key
                var contested = false
                if shoreSet.count >= 2, soa.isAtWar(shoreSet[0], shoreSet[1]) {
                    contested = true
                }
                if let lead = leader {
                    for (other, pwr) in localPower where other != lead && pwr >= 4.0 && soa.isAtWar(lead, other) {
                        contested = true
                        break
                    }
                }
                let tollRate = st.narrowBridgeable ? 0.08 : 0.05
                let status = StraitControlStatus(
                    id: st.id,
                    name: st.name,
                    x: midX,
                    y: midY,
                    controllerId: contested ? nil : leader,
                    shoreNations: shoreSet,
                    contested: contested,
                    blockaded: contested && blockadePresent,
                    tollRate: tollRate,
                    navalBlockadeSensitive: st.navalBlockadeSensitive
                )
                straitStatuses.append(status)

                if contested {
                    for nid in Set(shoreSet + Array(localPower.keys)) {
                        nationContestedStraits[nid, default: []].append(st.name)
                    }
                } else if let ctrl = leader {
                    nationControlledStraits[ctrl, default: []].append(st.name)
                }
            }
        }

        // 5. 汇总各国海权状态
        let totalCoastalAll = max(1, coastalProvs.values.reduce(0, +))
        let eraOffshoreMult: Double
        switch era {
        case .antiquity: eraOffshoreMult = 0.65
        case .medieval: eraOffshoreMult = 0.85
        case .gunpowder: eraOffshoreMult = 1.15
        case .ww1: eraOffshoreMult = 1.45
        case .ww2: eraOffshoreMult = 1.75
        case .modern: eraOffshoreMult = 2.20
        }

        var result = [String: NationMaritimeStatus]()
        result.reserveCapacity(nations.count)
        for n in nations {
            let nid = n.id.asString
            let cProvs = coastalProvs[nid] ?? 0
            let tPorts = totalPorts[nid] ?? 0
            let uPorts = unblockedPorts[nid] ?? 0
            let myFleet = nationFleetPower[nid] ?? 0
            let foes = warEnemies[nid] ?? []
            var enemyFleet = 0.0
            for f in foes { enemyFleet += nationFleetPower[f] ?? 0 }

            let portOpenRatio = tPorts > 0 ? Double(uPorts) / Double(tPorts) : (cProvs > 0 ? 1.0 : 0.0)
            let blockadedPct = tPorts > 0 ? Int(((1.0 - portOpenRatio) * 100.0).rounded()) : 0
            let seaControlPct: Int
            if cProvs == 0 && tPorts == 0 && myFleet <= 0 {
                seaControlPct = 0
            } else if foes.isEmpty {
                let base = portOpenRatio * 68.0 + min(32.0, myFleet * 1.6)
                seaControlPct = max(0, min(100, Int(base.rounded())))
            } else {
                let fleetRatio = (myFleet + 2.0) / max(2.0, myFleet + enemyFleet + 2.0)
                let combined = fleetRatio * 72.0 + portOpenRatio * 28.0
                seaControlPct = max(0, min(100, Int(combined.rounded())))
            }

            let seaShare = Double(cProvs) / Double(totalCoastalAll)
            let techNav = Double(max(1, WorldDepth.techLevel(r, nation: nid, branch: .naval)))
            let fishery = Double(cProvs) * (1.8 + techNav * 0.45) * (0.45 + 0.55 * portOpenRatio)
            let offshore = Double(uPorts) * 2.2 * eraOffshoreMult * (0.5 + 0.5 * Double(seaControlPct) / 100.0)
            let zones = namedSeaZones(for: region, controlledStraits: nationControlledStraits[nid] ?? [], nationIndex: Int(Opening.hash(nid) % 8), hasCoast: cProvs > 0)

            result[nid] = NationMaritimeStatus(
                nationId: nid,
                coastalProvinces: cProvs,
                totalPorts: tPorts,
                unblockedPorts: uPorts,
                territorialSeaShare: seaShare,
                seaControlPct: seaControlPct,
                blockadedPct: blockadedPct,
                fisheryYield: fishery,
                offshoreYield: offshore,
                controlledStraits: nationControlledStraits[nid] ?? [],
                contestedStraits: nationContestedStraits[nid] ?? [],
                seaZones: zones
            )
        }

        let snap = WorldMaritimeSnapshot(day: day, nations: result, straits: straitStatuses)
        simCache.set(run: r, sig: sig, snapshot: snap)
        return snap
    }

    /// 供 `38.1.0` 两栖联合特遣编队 AI 查询：某点是否靠近被敌封锁或激烈争夺的战略海峡。
    public static func isContestedStraitNear(_ r: JS, nation: String, point: TravelPoint, radius: Double = 140.0) -> Bool {
        let snap = evaluate(r)
        for st in snap.straits where st.contested || (st.controllerId != nil && st.controllerId != nation && RunWindow.atWar(r, nation, st.controllerId!)) {
            if hypot(st.x - point.x, st.y - point.y) <= radius {
                return true
            }
        }
        return false
    }

    private static let fantasySeaNames = ["苍溟海", "扶摇湾", "玄波海", "青澜海", "云涛湾", "沧海东境", "碧落海", "瑶光海"]

    private static func namedSeaZones(for region: HistoricalRegion, controlledStraits: [String], nationIndex: Int, hasCoast: Bool) -> [String] {
        guard hasCoast else { return [] }
        var out = [String]()
        switch region {
        case .china, .huaxia:
            out.append("东海·南海近海")
        case .japanDetail:
            out.append("日本海·濑户内海")
        case .eastAsiaJapan:
            out.append("西太平洋·东亚海疆")
        case .europe:
            out.append("北海·大西洋近海")
        case .mediterranean:
            out.append("地中海·爱琴海")
        case .world:
            out.append("大洋近海专属区")
        case .custom:
            out.append(fantasySeaNames[abs(nationIndex) % fantasySeaNames.count])
        }
        for s in controlledStraits.prefix(2) where !out.contains(s) {
            out.append(s)
        }
        return out
    }
}
