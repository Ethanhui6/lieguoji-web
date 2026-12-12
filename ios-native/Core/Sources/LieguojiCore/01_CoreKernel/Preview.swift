import Foundation

/// A drawable world built on the device from the ported generators, in a second or two: the same
/// heights, climate, provinces and capitals the web engine will create for this seed, laid onto the
/// original 20k grid geometry of a bundled map. It is shown while the engine builds the full world
/// (people, armies, history) and then replaced by that world.
public enum PreviewWorld {
    public struct Inputs: Sendable {
        public let base: WorldMap, grid: TerrainGraph, document: TerrainDocument
        public init(base: WorldMap, grid: TerrainGraph, document: TerrainDocument) { self.base = base; self.grid = grid; self.document = document }
    }
    /// settlement25-palette (the recovered c12 colours, then the web's additional shades).
    public static let palette = ["#80b1d3", "#fb8072", "#b3de69", "#bc80bd", "#ffed6f", "#8dd3c7", "#fdb462", "#eb8de7", "#a4c5ed", "#cfaf76", "#a8df9f", "#f0adc4",
                                 "#8ba7a1", "#df9875", "#c4bef0", "#d6d28e", "#a1ccd8", "#d98bb0", "#83c89d", "#bb935e", "#abc079", "#c99282", "#95a3dc", "#b2d1b7"]
    /// terrain13 FMS_BIOMES colours.
    static let biomeColors: [UInt32] = [0x466eab, 0xfbe79f, 0xb5b887, 0xd2d082, 0xc8d68f, 0xb6d95d, 0x29bc56, 0x7dcb35, 0x409c43, 0x4b6b32, 0x96784b, 0xd5e7eb, 0x0b9131]

    public static func build(_ input: Inputs, seed: String, template: String, nations: Int, cities: Int) -> WorldMap {
        build(input, heights: TerrainGenerator.generate(graph: input.grid, seed: seed, template: template), nations: nations, cities: cities)
    }

    /// Terrain only (自绘地图 while drawing): heights, the climate's biomes and the depth-shaded sea; no
    /// provinces or states.
    public static func terrain(_ input: Inputs, heights: [UInt8], sea withSea: Bool = true) -> (map: WorldMap, surface: Climate.Surface) {
        var m = input.base
        let elevations = heights.map(Int.init)
        let surface = Climate.surface(input.document, elevations: elevations)
        let n = min(m.cellCount, heights.count)
        m.elevation = (0..<m.cellCount).map { $0 < n ? Int16(heights[$0]) : 0 }
        m.biome = (0..<m.cellCount).map { $0 < n ? surface.ids[$0] : 0 }
        var rgb = [UInt8](repeating: 0, count: m.cellCount * 3)
        for c in 0..<n { let v = biomeColors[Int(min(12, surface.ids[c]))]; rgb[c * 3] = UInt8(v >> 16 & 255); rgb[c * 3 + 1] = UInt8(v >> 8 & 255); rgb[c * 3 + 2] = UInt8(v & 255) }
        m.biomeRGB = rgb
        m.coast = []
        // v17.2.0 自绘地图实时呈现真实树状分支水系与湖泊（便于使用「河流笔」「山脊笔」即时检验流域走势）
        let hydro = Climate.realisticHydrology(
            points: input.grid.points,
            neighbors: input.grid.neighbors,
            elevations: elevations,
            precipitation: surface.precipitation,
            width: input.grid.width,
            height: input.grid.height
        )
        m.rivers = Self.previewRiverMesh(map: m, grid: input.grid, elevations: elevations, hydrology: hydro)
        // The bundled map's armies belong to its own land: on this one they would stand in the open sea.
        m.meta.economy = nil
        m.province = [Int32](repeating: -1, count: m.cellCount)
        m.meta.provinces = []; m.meta.nations = []; m.meta.cities = []; m.meta.labels = []
        if withSea { m.seaRGBA = sea(m) }
        return (m, surface)
    }

    /// The colour of a height before the climate is known (live feedback while a stroke is drawn).
    public static func quickColor(_ h: Int) -> (UInt8, UInt8, UInt8) {
        switch h {
        case ..<20: return (0x46, 0x6e, 0xab)
        case ..<30: return (0xc8, 0xd6, 0x8f)
        case ..<42: return (0x29, 0xbc, 0x56)
        case ..<55: return (0x40, 0x9c, 0x43)
        case ..<70: return (0x96, 0x78, 0x4b)
        default: return (0xd5, 0xe7, 0xeb)
        }
    }

    /// The opening on given heights: terrain, provinces (the settlement partition) and the states'
    /// starting land and capitals, as the engine will found them.
    public static func build(_ input: Inputs, heights: [UInt8], nations: Int, cities: Int) -> WorldMap {
        let rawElev = heights.map(Int.init)
        let cleaned = Regions.cleanTinyIslets(input.document, elevations: rawElev, cities: cities)
        let effHeights = cleaned.map { UInt8(max(0, min(100, $0))) }
        let t = terrain(input, heights: effHeights, sea: false)
        var m = t.map
        let surface = t.surface, elevations = cleaned, n = min(m.cellCount, effHeights.count)
        // Provinces: each land cell joins the province of a clipped face it belongs to.
        var province = [Int32](repeating: -1, count: m.cellCount)
        var provinces = [WorldMeta.Province](), owners = [Int](), seeds = [Int]()
        // Too few provinces for this land: the same steps up as the engine, so the two still agree.
        let provCap = input.document.points.count > 80_000 ? 3200 : (input.document.points.count > 25_000 ? 1600 : 480)
        var target = cities
        var found = Regions.partition(input.document, elevations: elevations, cities: target, surface: surface, balanceAreas: true)
        while found == nil && target < provCap {
            target = raisedCities(target, cap: provCap)
            found = Regions.partition(input.document, elevations: elevations, cities: target, surface: surface, balanceAreas: true)
        }
        if let part = found {
            for (r, region) in part.regions.enumerated() { for f in region.members { for s in part.faces[f].source where s < n && effHeights[s] >= 20 && province[s] < 0 { province[s] = Int32(r) } } }
            let count = min(nations, part.regions.count)
            let layout = Opening.layout(part.regions, count: count)
            owners = layout.owners; seeds = layout.seeds
            provinces = part.regions.enumerated().map { i, r in
                WorldMeta.Province(id: "p-\(i)", name: "", x: Float(r.center.0), y: Float(r.center.1), nation: owners[i], terrain: r.height > 65 ? "mountain" : r.height > 45 ? "forest" : "plain")
            }
        }
        for c in 0..<n where effHeights[c] >= 20 && province[c] < 0 { province[c] = provinces.isEmpty ? -1 : 0 }
        m.province = province
        m.meta.provinces = provinces
        // 国色分明: the colours the finished world takes (NationColors.apply), so nothing changes at the hand-over.
        let colors = NationColors.assign(capitals: seeds.map { (x: Double(provinces[$0].x), y: Double(provinces[$0].y)) })
        m.meta.nations = seeds.indices.map { i in
            WorldMeta.Nation(id: "n-\(i)", name: "", color: colors[i], line: NativeEngine.stateLineColor(colors[i]), capital: i, culture: "", polity: "", religion: "")
        }
        m.meta.cities = seeds.enumerated().map { i, s in WorldMeta.City(id: "c-\(s)", name: "", x: provinces[s].x, y: provinces[s].y, province: s) }
        m.meta.labels = []
        m.seaRGBA = sea(m)
        return m
    }

    public enum AutoSculptMode: Sendable { case full, mountains, lakes }

    /// 依陆生景（v5.0 手绘工坊核心地形生成器）：
    /// 严格保留玩家手绘的海陆轮廓，在陆地内部自动雕刻自然造山带、起伏丘陵、高原雪峰与内陆淡水湖泊，同时平滑海架水深。
    public static func autoSculptTerrain(
        graph: TerrainGraph,
        heights: [UInt8],
        seed: String,
        mode: AutoSculptMode = .full
    ) -> [UInt8] {
        let n = min(heights.count, graph.points.count)
        guard n > 0 else { return heights }
        let isLand = (0..<n).map { heights[$0] >= 20 }
        // 1. 双向 BFS 计算每格到海岸线的步距（陆地深入腹地距离 & 海洋远离海岸距离）
        var landDist = [Int](repeating: -1, count: n)
        var seaDist = [Int](repeating: -1, count: n)
        var lq = [Int](), sq = [Int]()
        for c in 0..<n {
            let nbs = graph.neighbors[c]
            let touchesOther = nbs.contains { $0 < n && isLand[$0] != isLand[c] }
            if touchesOther {
                if isLand[c] { landDist[c] = 1; lq.append(c) }
                else { seaDist[c] = 1; sq.append(c) }
            }
        }
        // 纯陆图（无海岸）时用图边作边缘距离起点
        if lq.isEmpty && isLand.contains(true) {
            for c in 0..<n where isLand[c] {
                let pt = graph.points[c]
                if pt.0 < 36 || pt.1 < 36 || pt.0 > graph.width - 36 || pt.1 > graph.height - 36 {
                    landDist[c] = 1; lq.append(c)
                }
            }
        }
        var lh = 0
        while lh < lq.count {
            let cur = lq[lh]; lh += 1
            let d = landDist[cur]
            for nb in graph.neighbors[cur] where nb < n && isLand[nb] && landDist[nb] < 0 {
                landDist[nb] = d + 1; lq.append(nb)
            }
        }
        var sh = 0
        while sh < sq.count {
            let cur = sq[sh]; sh += 1
            let d = seaDist[cur]
            for nb in graph.neighbors[cur] where nb < n && !isLand[nb] && seaDist[nb] < 0 {
                seaDist[nb] = d + 1; sq.append(nb)
            }
        }

        // 2. 确定性多频构造场（山脉主脊 + 丘陵起伏 + 盆地洼地）
        var hSeed: UInt64 = 14695981039346656037
        for b in seed.utf8 { hSeed = (hSeed ^ UInt64(b)) &* 1099511628211 }
        let p1 = Double(hSeed & 0xFFFF) / 65535.0 * 6.28318
        let p2 = Double((hSeed >> 16) & 0xFFFF) / 65535.0 * 6.28318
        let p3 = Double((hSeed >> 32) & 0xFFFF) / 65535.0 * 6.28318
        let p4 = Double((hSeed >> 48) & 0xFFFF) / 65535.0 * 6.28318
        let invW = 1.0 / max(1.0, graph.width), invH = 1.0 / max(1.0, graph.height)
        func ridgeField(_ x: Double, _ y: Double) -> Double {
            let u = x * invW * 6.28318, v = y * invH * 6.28318
            let w1 = sin(u * 1.45 + v * 0.95 + p1) * 0.52 + cos(u * 0.85 - v * 1.75 + p2) * 0.48
            let w2 = sin(u * 3.1 - v * 2.4 + p3) * 0.55 + cos(u * 2.7 + v * 3.2 + p4) * 0.45
            let w3 = sin(u * 6.2 + v * 5.4 + p1 * 1.7) * 0.5 + cos(u * 5.8 - v * 6.5 + p2 * 1.3) * 0.5
            let ridge = 1.0 - abs(w1 * 0.72 + w2 * 0.28)
            return max(0, min(1, ridge * 0.72 + (w2 * 0.5 + 0.5) * 0.18 + (w3 * 0.5 + 0.5) * 0.10))
        }
        func basinField(_ x: Double, _ y: Double) -> Double {
            let u = x * invW * 6.28318, v = y * invH * 6.28318
            let b1 = sin(u * 2.35 - v * 1.85 + p2 * 1.9) * cos(u * 1.95 + v * 2.55 + p3 * 1.4)
            let b2 = sin(u * 4.7 + v * 4.1 + p4) * 0.35
            return b1 + b2
        }

        var out = heights
        for c in 0..<n {
            let pt = graph.points[c]
            if !isLand[c] {
                if mode == .full {
                    let sd = seaDist[c] > 0 ? seaDist[c] : 16
                    let shelf = max(3, min(18, Int((18.5 - Double(min(sd, 14)) * 1.05).rounded())))
                    out[c] = UInt8(shelf)
                }
                continue
            }
            let d = max(1, landDist[c] > 0 ? landDist[c] : 8)
            let interior = min(1.0, Double(d - 1) / 9.5)
            let r = ridgeField(pt.0, pt.1)
            let b = basinField(pt.0, pt.1)

            switch mode {
            case .lakes:
                // 仅在内陆腹地（离海岸 ≥ 5 格，绝不破开海岸）雕出清澈淡水内湖
                if d >= 5 && b < -0.58 && heights[c] < 54 {
                    out[c] = UInt8(max(12, min(16, Int((15.5 + (b + 0.58) * 6.0).rounded()))))
                }
            case .mountains:
                // 在既有陆地腹地叠加自然造山脉脊与雪峰，保留原本海岸与湖泊
                if d >= 2 && r > 0.60 {
                    let lift = (r - 0.60) / 0.40 * (38.0 + 26.0 * interior)
                    let target = max(Int(heights[c]), min(94, 34 + Int(lift.rounded())))
                    out[c] = UInt8(target)
                }
            case .full:
                // 依陆生景全套地形：近岸平原 → 起伏丘陵 → 腹地造山脊与雪峰 → 腹地天然内湖
                if d >= 5 && b < -0.62 {
                    out[c] = UInt8(max(12, min(16, Int((15.5 + (b + 0.62) * 6.0).rounded()))))
                } else {
                    let basePlain = 22.0 + interior * 11.0
                    let hillWave = max(0, r - 0.36) * 26.0 * (0.45 + 0.55 * interior)
                    let mountainSpine = r > 0.66 ? pow((r - 0.66) / 0.34, 1.35) * (34.0 + 22.0 * interior) : 0.0
                    let elev = basePlain + hillWave + mountainSpine
                    out[c] = UInt8(max(21, min(95, Int(elev.rounded()))))
                }
            }
        }
        // 保护内湖与海岸边界：若新雕内湖意外触碰外海邻格则还原为低地沼泽平原（绝不破坏玩家手绘海岸线）
        if mode == .full || mode == .lakes {
            for c in 0..<n where isLand[c] && out[c] < 20 {
                let touchesOriginalSea = graph.neighbors[c].contains { $0 < n && !isLand[$0] }
                if touchesOriginalSea { out[c] = 22 }
            }
        }
        return out
    }

    /// 根据玩家手绘的州郡格网 `cellProvinces` 构建可交互的州郡/列国预览图（Step 2 手绘州郡 → Step 3 划定列国）。
    public static func buildCustomProvinces(_ input: Inputs, heights: [UInt8], cellProvinces: [Int], nations: Int) -> WorldMap? {
        let elevations = heights.map(Int.init)
        let t = terrain(input, heights: heights, sea: false)
        var m = t.map
        guard let part = Regions.fromCellAssignment(input.document, elevations: elevations, cellProvinces: cellProvinces, surface: t.surface) else { return nil }
        let n = min(m.cellCount, heights.count)
        var province = [Int32](repeating: -1, count: m.cellCount)
        for (r, region) in part.regions.enumerated() {
            for f in region.members {
                for s in part.faces[f].source where s < n && heights[s] >= 20 && province[s] < 0 { province[s] = Int32(r) }
            }
        }
        for c in 0..<n where heights[c] >= 20 && province[c] < 0 { province[c] = part.regions.isEmpty ? -1 : 0 }
        let count = max(2, min(nations, part.regions.count))
        let layout = Opening.layout(part.regions, count: count)
        let provinces = part.regions.enumerated().map { i, r in
            WorldMeta.Province(id: "p-\(i)", name: "", x: Float(r.center.0), y: Float(r.center.1), nation: layout.owners[i], terrain: r.height > 65 ? "mountain" : r.height > 45 ? "forest" : "plain")
        }
        m.province = province
        m.meta.provinces = provinces
        let colors = NationColors.assign(capitals: layout.seeds.map { (x: Double(provinces[$0].x), y: Double(provinces[$0].y)) })
        m.meta.nations = layout.seeds.indices.map { i in
            WorldMeta.Nation(id: "n-\(i)", name: "", color: colors[i], line: NativeEngine.stateLineColor(colors[i]), capital: i, culture: "", polity: "", religion: "")
        }
        m.meta.cities = layout.seeds.enumerated().map { _, s in WorldMeta.City(id: "c-\(s)", name: "", x: provinces[s].x, y: provinces[s].y, province: s) }
        m.meta.labels = []
        m.seaRGBA = sea(m)
        return m
    }

    /// engine.ts raisedCities.
    static func raisedCities(_ n: Int, cap: Int = 480) -> Int { min(cap, max(n + 1, Int((Double(n) * 1.15).rounded(.up)))) }

    /// 新世界地形预览统计（用于开局选图页实时展示陆地占比、山地比例、林泽比例、水系支流与海岸形态）。
    public struct ThumbnailStats: Sendable {
        public let landPercent: Int
        public let mountainPercent: Int
        public let forestPercent: Int
        public let coastKind: String
        public let riverCount: Int

        public init(landPercent: Int, mountainPercent: Int, forestPercent: Int, coastKind: String, riverCount: Int = 0) {
            self.landPercent = landPercent
            self.mountainPercent = mountainPercent
            self.forestPercent = forestPercent
            self.coastKind = coastKind
            self.riverCount = riverCount
        }
    }

    /// 预览图三态视图模式（地貌 / 势力 / 水系）。
    public enum PreviewMode: String, CaseIterable, Sendable, Hashable {
        case relief
        case nations
        case hydrology
    }

    // MARK: - v17.3.0 预览加速缓存（PixelIndex + Terrain/Hydrology LRU + Political LRU）

    private struct CachedTerrain {
        let rawHeights: [UInt8]
        let effHeights: [UInt8]
        let cleanedInt: [Int]
        let hydrology: Climate.Hydrology
        let climate: CreationClimateConfig
        let cacheKey: String
    }

    struct CachedPolitical {
        let ownerMask: [Int]
        let nationColors: [String]
        let capitals: [(x: Float, y: Float)]
    }

    private final class PreviewCacheStore: @unchecked Sendable {
        static let shared = PreviewCacheStore()
        private let lock = NSLock()
        private var pixelMaps: [String: [Int32]] = [:]
        private var pixelOrder: [String] = []
        private var baseTerrains: [String: CachedTerrain] = [:]
        private var baseOrder: [String] = []
        private var terrains: [String: CachedTerrain] = [:]
        private var terrainOrder: [String] = []
        private var surfaces: [String: Climate.Surface] = [:]
        private var surfaceOrder: [String] = []
        private var politicals: [String: CachedPolitical] = [:]
        private var politicalOrder: [String] = []

        func pixelMap(key: String, build: () -> [Int32]) -> [Int32] {
            lock.lock()
            if let hit = pixelMaps[key] {
                lock.unlock()
                return hit
            }
            lock.unlock()
            let built = build()
            lock.lock()
            if pixelMaps[key] == nil {
                pixelMaps[key] = built
                pixelOrder.append(key)
                if pixelOrder.count > 8 {
                    let drop = pixelOrder.removeFirst()
                    pixelMaps.removeValue(forKey: drop)
                }
            }
            let res = pixelMaps[key] ?? built
            lock.unlock()
            return res
        }

        func terrain(key: String) -> CachedTerrain? {
            lock.lock()
            defer { lock.unlock() }
            if let hit = terrains[key] {
                if let idx = terrainOrder.firstIndex(of: key) {
                    terrainOrder.remove(at: idx)
                    terrainOrder.append(key)
                }
                return hit
            }
            return nil
        }

        func storeTerrain(_ entry: CachedTerrain, key: String) {
            lock.lock()
            defer { lock.unlock() }
            terrains[key] = entry
            if let idx = terrainOrder.firstIndex(of: key) { terrainOrder.remove(at: idx) }
            terrainOrder.append(key)
            if terrainOrder.count > 16 {
                let drop = terrainOrder.removeFirst()
                terrains.removeValue(forKey: drop)
            }
        }

        func political(key: String) -> CachedPolitical? {
            lock.lock()
            defer { lock.unlock() }
            if let hit = politicals[key] {
                if let idx = politicalOrder.firstIndex(of: key) {
                    politicalOrder.remove(at: idx)
                    politicalOrder.append(key)
                }
                return hit
            }
            return nil
        }

        func storePolitical(_ entry: CachedPolitical, key: String) {
            lock.lock()
            defer { lock.unlock() }
            politicals[key] = entry
            if let idx = politicalOrder.firstIndex(of: key) { politicalOrder.remove(at: idx) }
            politicalOrder.append(key)
            if politicalOrder.count > 16 {
                let drop = politicalOrder.removeFirst()
                politicals.removeValue(forKey: drop)
            }
        }

        func baseTerrain(key: String) -> CachedTerrain? {
            lock.lock()
            defer { lock.unlock() }
            return baseTerrains[key]
        }

        func storeBaseTerrain(_ entry: CachedTerrain, key: String) {
            lock.lock()
            defer { lock.unlock() }
            baseTerrains[key] = entry
            if let idx = baseOrder.firstIndex(of: key) { baseOrder.remove(at: idx) }
            baseOrder.append(key)
            if baseOrder.count > 8 {
                let drop = baseOrder.removeFirst()
                baseTerrains.removeValue(forKey: drop)
            }
        }

        func surface(key: String, build: () -> Climate.Surface) -> Climate.Surface {
            lock.lock()
            if let hit = surfaces[key] {
                if let idx = surfaceOrder.firstIndex(of: key) {
                    surfaceOrder.remove(at: idx)
                    surfaceOrder.append(key)
                }
                lock.unlock()
                return hit
            }
            lock.unlock()
            let built = build()
            lock.lock()
            surfaces[key] = built
            if let idx = surfaceOrder.firstIndex(of: key) { surfaceOrder.remove(at: idx) }
            surfaceOrder.append(key)
            if surfaceOrder.count > 8 {
                let drop = surfaceOrder.removeFirst()
                surfaces.removeValue(forKey: drop)
            }
            lock.unlock()
            return built
        }

        func clear() {
            lock.lock()
            defer { lock.unlock() }
            pixelMaps.removeAll(); pixelOrder.removeAll()
            baseTerrains.removeAll(); baseOrder.removeAll()
            terrains.removeAll(); terrainOrder.removeAll()
            surfaces.removeAll(); surfaceOrder.removeAll()
            politicals.removeAll(); politicalOrder.removeAll()
        }

        var terrainCacheCount: Int {
            lock.lock(); defer { lock.unlock() }; return terrains.count
        }
        var politicalCacheCount: Int {
            lock.lock(); defer { lock.unlock() }; return politicals.count
        }
    }

    public static func clearPreviewCaches() {
        PreviewCacheStore.shared.clear()
    }

    /// 供单元测试和性能诊断读取当前地形/政区 LRU 缓存条目数。
    public static func previewCacheCounts() -> (terrain: Int, political: Int) {
        (PreviewCacheStore.shared.terrainCacheCount, PreviewCacheStore.shared.politicalCacheCount)
    }

    /// 获取或生成指定种子与模板的真实地形高程（带 LRU 缓存），供「自绘微调」秒进画布直接复用，零重算等待！
    public static func cachedHeights(_ input: Inputs, seed: String, template: String, citiesHint: Int = 140) -> [UInt8] {
        cachedTerrainEntry(input, seed: seed, template: template, citiesHint: citiesHint).rawHeights
    }

    private static func cachedTerrainEntry(_ input: Inputs, seed: String, template: String, citiesHint: Int,
                                           climate: CreationClimateConfig = .currentLegacy) -> CachedTerrain {
        let targetCities = max(2, citiesHint)
        let baseKey = "\(input.grid.points.count)|\(seed.utf8.count):\(seed)|\(template)"
        let settings = [climate.precipitationInput, climate.temperatureOffset, climate.north, climate.south]
            .map { String($0.bitPattern, radix: 16) }.joined(separator: "-")
        let key = "\(baseKey)|\(targetCities)|\(settings)"
        if let hit = PreviewCacheStore.shared.terrain(key: key) {
            return hit
        }
        // v38.9.0：两级复用 rawHeights 与未变水系，拖动州数步进器零重复造山/填洼，且与开局 cleanTinyIslets 1:1 严格一致
        let prevBase = PreviewCacheStore.shared.baseTerrain(key: baseKey)
        let rawHeights = prevBase?.rawHeights ?? TerrainGenerator.generateRealistic(graph: input.grid, seed: seed, template: template)
        let cleaned = Regions.cleanTinyIslets(input.document, elevations: rawHeights.map(Int.init), cities: targetCities)
        let entry: CachedTerrain
        if let prev = prevBase, prev.climate == climate, prev.cleanedInt == cleaned {
            entry = CachedTerrain(rawHeights: rawHeights, effHeights: prev.effHeights, cleanedInt: prev.cleanedInt,
                                  hydrology: prev.hydrology, climate: climate, cacheKey: key)
        } else {
            let effHeights = cleaned.map { UInt8(max(0, min(100, $0))) }
            let gridClim = Climate.grid(effHeights, input.grid.cellsX, input.grid.cellsY, config: climate)
            let hydro = Climate.realisticHydrology(
                points: input.grid.points,
                neighbors: input.grid.neighbors,
                elevations: cleaned,
                precipitation: gridClim.precipitation,
                width: input.grid.width,
                height: input.grid.height
            )
            entry = CachedTerrain(
                rawHeights: rawHeights,
                effHeights: effHeights,
                cleanedInt: cleaned,
                hydrology: hydro,
                climate: climate, cacheKey: key
            )
            PreviewCacheStore.shared.storeBaseTerrain(entry, key: baseKey)
        }
        PreviewCacheStore.shared.storeTerrain(entry, key: key)
        return entry
    }

    private static func cachedPixelMap(map: WorldMap, width w: Int, height h: Int) -> [Int32] {
        let key = "\(map.cellCount)|\(Int(map.width.rounded()))|\(Int(map.height.rounded()))|\(w)x\(h)"
        return PreviewCacheStore.shared.pixelMap(key: key) {
            let picker = CellPicker(map: map)
            var out = [Int32](repeating: -1, count: w * h)
            let invW = map.width / Float(w)
            let invH = map.height / Float(h)
            for y in 0..<h {
                let py = (Float(y) + 0.5) * invH
                let row = y * w
                for x in 0..<w {
                    let px = (Float(x) + 0.5) * invW
                    if let c = picker.cell(atX: px, y: py) {
                        out[row + x] = Int32(c)
                    }
                }
            }
            return out
        }
    }

    /// A richly shaded antique-atlas preview chart of the land these heights make, for the new-world sheet.
    /// Supports pure relief, projected/exact nation-influence preview, and dedicated hydrology emphasis mode.
    public static func thumbnail(
        _ input: Inputs,
        heights: [UInt8],
        width: Int,
        nations previewNations: Int = 0,
        seed: String = "",
        ownerMask: [Int]? = nil,
        nationColors: [String]? = nil,
        capitals: [(x: Float, y: Float)]? = nil,
        precomputedHydrology: Climate.Hydrology? = nil,
        hydrologyEmphasis: Bool = false,
        historicalRegion: HistoricalRegion? = nil
    ) -> (rgba: [UInt8], width: Int, height: Int, stats: ThumbnailStats) {
        let map = input.base
        let w = max(2, width), h = max(2, Int(Float(w) * map.height / map.width))
        let pixMap = cachedPixelMap(map: map, width: w, height: h)
        var field = [Float](repeating: 0, count: w * h)
        let useBakedOwners = !hydrologyEmphasis && ownerMask != nil && !(nationColors?.isEmpty ?? true)
        var bakedOwnerGrid = [Int](repeating: -1, count: useBakedOwners ? w * h : 0)
        var landPixels = 0, mountainPixels = 0, forestPixels = 0, coastPixels = 0
        for idx in 0..<(w * h) {
            let c = Int(pixMap[idx])
            if c >= 0 && c < heights.count {
                let v = Float(heights[c])
                field[idx] = v
                if useBakedOwners, let mask = ownerMask, c < mask.count {
                    bakedOwnerGrid[idx] = mask[c]
                }
                if v >= 20 {
                    landPixels += 1
                    if v >= 62 { mountainPixels += 1 }
                    else if v >= 34 && v < 52 { forestPixels += 1 }
                }
            }
        }
        // 可选势力分布预演：若有烘焙历史版图掩码则严格按史实各国色与首都绘制，否则基于种子随机 Voronoi 示意
        var anchors: [(x: Float, y: Float, color: RGB)] = []
        if useBakedOwners, let nColors = nationColors {
            let sx = Float(w) / max(1, map.width), sy = Float(h) / max(1, map.height)
            for (i, hex) in nColors.enumerated() {
                let col = RGB(css: hex) ?? RGB(css: palette[i % palette.count]) ?? RGB(0.65, 0.58, 0.48)
                if let caps = capitals, i < caps.count {
                    anchors.append((caps[i].x * sx, caps[i].y * sy, col))
                } else {
                    anchors.append((-100, -100, col))
                }
            }
        } else if previewNations > 0 && landPixels > 0 {
            var rng: UInt64 = 14695981039346656037
            for b in seed.utf8 { rng = (rng ^ UInt64(b)) &* 1099511628211 }
            rng ^= UInt64(previewNations) &* 0x9E3779B97F4A7C15
            func nextRand() -> Float {
                rng ^= rng >> 12; rng ^= rng << 25; rng ^= rng >> 27
                let v = (rng &* 2685821657736338717) >> 40
                return Float(v) / Float(1 << 24)
            }
            var landCoords: [(Float, Float)] = []
            let step = max(2, min(w, h) / 40)
            for y in stride(from: step, to: h - step, by: step) {
                for x in stride(from: step, to: w - step, by: step) where field[y * w + x] >= 22 {
                    landCoords.append((Float(x), Float(y)))
                }
            }
            if !landCoords.isEmpty {
                let target = min(previewNations, min(palette.count, landCoords.count))
                let firstIdx = Int(nextRand() * Float(landCoords.count)) % landCoords.count
                var chosen = [landCoords[firstIdx]]
                while chosen.count < target {
                    var best = landCoords[0], bestDist: Float = -1
                    for _ in 0..<min(48, landCoords.count) {
                        let cand = landCoords[Int(nextRand() * Float(landCoords.count)) % landCoords.count]
                        var dMin: Float = 1e9
                        for s in chosen {
                            let dx = cand.0 - s.0, dy = cand.1 - s.1
                            dMin = min(dMin, dx * dx + dy * dy)
                        }
                        if dMin > bestDist { bestDist = dMin; best = cand }
                    }
                    chosen.append(best)
                }
                for (i, pt) in chosen.enumerated() {
                    let col = RGB(css: palette[i % palette.count]) ?? RGB(0.65, 0.58, 0.48)
                    anchors.append((pt.0, pt.1, col))
                }
            }
        }
        let deep = RGB(hex: 0x3D6472), midSea = RGB(hex: 0x5B8691), shallow = RGB(hex: 0x9AC0BE), ink = RGB(hex: 0x3B2E20), sand = RGB(hex: 0xEADAB2)
        let ramp: [(at: Float, color: RGB)] = [
            (20, RGB(hex: 0xDDD69E)),
            (32, RGB(hex: 0xB3C37D)),
            (46, RGB(hex: 0x99AD6A)),
            (60, RGB(hex: 0xBD9F6A)),
            (73, RGB(hex: 0x957B56)),
            (84, RGB(hex: 0xB5A48B)),
            (94, RGB(hex: 0xDAD2C3)),
        ]
        func mix3(_ a: RGB, _ b: RGB, _ t: Float) -> (Float, Float, Float) {
            (a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t)
        }
        func land(_ v: Float) -> (Float, Float, Float) {
            for k in 1..<ramp.count where v < ramp[k].at {
                return mix3(ramp[k - 1].color, ramp[k].color, (v - ramp[k - 1].at) / (ramp[k].at - ramp[k - 1].at))
            }
            let top = ramp[ramp.count - 1].color
            return (top.r, top.g, top.b)
        }
        var ownerGrid = useBakedOwners ? bakedOwnerGrid : [Int](repeating: -1, count: anchors.isEmpty ? 0 : w * h)
        if !useBakedOwners && !anchors.isEmpty {
            // 有机自然疆域划分：通过三频域扭曲噪声（Domain Warping）+ 山脊地形阻隔，
            // 令势力边界顺着山脉、河谷与自然地势蜿蜒舒展，彻底消除直来直去的正方几何切割。
            let seedPhase = Float(seed.utf8.reduce(UInt32(17)) { ($0 &* 31) &+ UInt32($1) } % 1000) * 0.013
            let scaleSpan = Float(min(w, h))
            let warpAmp = scaleSpan * 0.085
            let f1: Float = 6.28318 / max(28, scaleSpan * 0.28)
            let f2: Float = 6.28318 / max(14, scaleSpan * 0.13)
            let f3: Float = 6.28318 / max(8, scaleSpan * 0.065)
            // 各国轻微的自然扩张权重差异（模拟大国/小邦并存，而非完全均等方块）
            let weights: [Float] = anchors.indices.map { a in
                0.86 + Float((a * 37 + Int(seedPhase * 100)) % 29) / 100.0
            }
            for y in 0..<h {
                for x in 0..<w {
                    let i = y * w + x
                    let elev = field[i]
                    guard elev >= 20 else { continue }
                    let fx = Float(x), fy = Float(y)
                    let wx = fx + (sin(fy * f1 + seedPhase) * 0.55 + sin((fx + fy) * f2 + seedPhase * 1.7) * 0.30 + cos(fx * f3 - fy * f3) * 0.15) * warpAmp
                    let wy = fy + (cos(fx * f1 + seedPhase * 1.3) * 0.55 + cos((fx - fy) * f2 + seedPhase * 0.8) * 0.30 + sin(fx * f3 + fy * f3) * 0.15) * warpAmp
                    // 高山地带增强边疆阻隔，使国界天然倾向沿着山脉分水岭弯折
                    let ridgeBias: Float = elev >= 58 ? (elev - 58) * 0.35 : 0
                    var best = 0, bestD: Float = 1e12
                    for a in anchors.indices {
                        let dx = wx - anchors[a].x, dy = wy - anchors[a].y
                        let d = (dx * dx + dy * dy).squareRoot() * weights[a] + ridgeBias * (a % 2 == 0 ? 1 : -0.6)
                        if d < bestD { bestD = d; best = a }
                    }
                    ownerGrid[i] = best
                }
            }
        }
        var out = [UInt8](repeating: 255, count: w * h * 4)
        for y in 0..<h {
            for x in 0..<w {
                let i = y * w + x, v = field[i]
                let north = field[max(0, y - 1) * w + x]
                let south = field[min(h - 1, y + 1) * w + x]
                let west = field[y * w + max(0, x - 1)]
                let east = field[y * w + min(w - 1, x + 1)]
                let nw = field[max(0, y - 1) * w + max(0, x - 1)]
                // 细腻古纸纹理噪点（零开销纯整数哈希）
                let hBits = UInt32(truncatingIfNeeded: (x &* 374761393) ^ (y &* 668265263) ^ ((x + y) &* 1442695041))
                let grain = (Float((hBits ^ (hBits >> 13)) & 0xFF) / 255.0 - 0.5) * 0.042
                var c: (Float, Float, Float)
                if v < 20 {
                    let t = max(0, min(1, v / 20))
                    c = t < 0.65 ? mix3(deep, midSea, t / 0.65) : mix3(midSea, shallow, (t - 0.65) / 0.35)
                    // 浅海浪纹高光
                    if north >= 20 || west >= 20 || south >= 20 || east >= 20 {
                        c = (c.0 + (shallow.r - c.0) * 0.55, c.1 + (shallow.g - c.1) * 0.55, c.2 + (shallow.b - c.2) * 0.55)
                    }
                } else {
                    c = land(v)
                    if hydrologyEmphasis {
                        // 水系模式：将陆地褪为素宣淡赭纸底，使干支流与内陆湖脉络一目了然
                        let luma = c.0 * 0.30 + c.1 * 0.59 + c.2 * 0.11
                        c = (0.88 * 0.55 + luma * 0.45, 0.84 * 0.55 + luma * 0.45, 0.75 * 0.55 + luma * 0.45)
                    } else if !anchors.isEmpty {
                        let o = ownerGrid[i]
                        if o >= 0 && o < anchors.count {
                            let ac = anchors[o].color
                            c = (c.0 * 0.40 + ac.r * 0.60, c.1 * 0.40 + ac.g * 0.60, c.2 * 0.40 + ac.b * 0.60)
                        } else if o == -2 {
                            // 无人之地呈素宣淡墨灰调
                            c = (c.0 * 0.50 + 0.36, c.1 * 0.50 + 0.34, c.2 * 0.50 + 0.30)
                        }
                    }
                    let slope = (v - nw) * 0.026 + (v - north) * 0.01 + (v - west) * 0.01
                    let light = max(0.76, min(1.22, 1 + slope))
                    // 暖阳高光 + 墨青暗部立体坡面
                    c = (c.0 * light + (light > 1 ? (light - 1) * 0.08 : 0),
                         c.1 * light + (light > 1 ? (light - 1) * 0.05 : 0),
                         c.2 * light + (light < 1 ? (1 - light) * 0.06 : 0))
                    let isCoast = north < 20 || west < 20 || south < 20 || east < 20
                    if isCoast {
                        coastPixels += 1
                        if north < 20 || west < 20 {
                            c = (c.0 + (ink.r - c.0) * 0.65, c.1 + (ink.g - c.1) * 0.65, c.2 + (ink.b - c.2) * 0.65)
                        } else {
                            c = (c.0 + (sand.r - c.0) * 0.38, c.1 + (sand.g - c.1) * 0.38, c.2 + (sand.b - c.2) * 0.38)
                        }
                    } else if !hydrologyEmphasis && !anchors.isEmpty {
                        let o = ownerGrid[i]
                        let oN = ownerGrid[max(0, y - 1) * w + x], oW = ownerGrid[y * w + max(0, x - 1)]
                        if (oN >= 0 && oN != o) || (oW >= 0 && oW != o) {
                            c = (c.0 * 0.58 + ink.r * 0.42, c.1 * 0.58 + ink.g * 0.42, c.2 * 0.58 + ink.b * 0.42)
                        }
                    }
                }
                // 柔和四角暗角烘托古图装裱质感
                let ux = Float(x) / Float(max(1, w - 1)) * 2 - 1, uy = Float(y) / Float(max(1, h - 1)) * 2 - 1
                let vig = 1 - min(0.14, (ux * ux + uy * uy) * 0.075)
                out[i * 4] = UInt8(max(0, min(1, (c.0 + grain) * vig)) * 255)
                out[i * 4 + 1] = UInt8(max(0, min(1, (c.1 + grain) * vig)) * 255)
                out[i * 4 + 2] = UInt8(max(0, min(1, (c.2 + grain) * vig)) * 255)
            }
        }
        // v38.8.9：历史战区缩略图直接光栅化 Natural Earth 1:10M 真实河流与凹多边形湖泊（免跑随机 D8 假河且更快）；
        // 随机/自绘地图继续复用已缓存树状水系。
        var riverCount = precomputedHydrology?.branches.count ?? 0
        if landPixels > 0, let reg = historicalRegion, reg != .custom {
            let ne = HistoricalGeography.ne10mFeatures(for: reg, forThumbnail: true)
            if !ne.rivers.isEmpty || !ne.lakes.isEmpty {
                riverCount = ne.rivers.count
                Self.rasterizeNE10mHydro(
                    rivers: ne.rivers,
                    lakes: ne.lakes,
                    region: reg,
                    mapWidth: Double(map.width),
                    mapHeight: Double(map.height),
                    field: field,
                    width: w,
                    height: h,
                    emphasized: hydrologyEmphasis,
                    into: &out
                )
            } else if heights.count == input.grid.cellsX * input.grid.cellsY {
                let elevInt = heights.map(Int.init)
                let gridClim = Climate.grid(heights, input.grid.cellsX, input.grid.cellsY)
                let hydro = precomputedHydrology ?? Climate.realisticHydrology(
                    points: input.grid.points,
                    neighbors: input.grid.neighbors,
                    elevations: elevInt,
                    precipitation: gridClim.precipitation,
                    width: input.grid.width,
                    height: input.grid.height
                )
                riverCount = hydro.branches.count
                Self.rasterizeHydrology(hydro, grid: input.grid, field: field, width: w, height: h, emphasized: hydrologyEmphasis, into: &out)
            }
        } else if landPixels > 0 && heights.count == input.grid.cellsX * input.grid.cellsY {
            let hydro: Climate.Hydrology
            if let pre = precomputedHydrology {
                hydro = pre
            } else {
                let elevInt = heights.map(Int.init)
                let gridClim = Climate.grid(heights, input.grid.cellsX, input.grid.cellsY)
                hydro = Climate.realisticHydrology(
                    points: input.grid.points,
                    neighbors: input.grid.neighbors,
                    elevations: elevInt,
                    precipitation: gridClim.precipitation,
                    width: input.grid.width,
                    height: input.grid.height
                )
            }
            riverCount = hydro.branches.count
            Self.rasterizeHydrology(hydro, grid: input.grid, field: field, width: w, height: h, emphasized: hydrologyEmphasis, into: &out)
        }
        // 在势力预览模式下点亮各拟建都城朱金星点
        if !hydrologyEmphasis {
            for a in anchors {
                let cx = Int(a.x), cy = Int(a.y)
                for dy in -3...3 {
                    for dx in -3...3 {
                        let px = cx + dx, py = cy + dy
                        guard px >= 0, px < w, py >= 0, py < h else { continue }
                        let d2 = dx * dx + dy * dy
                        guard d2 <= 9 else { continue }
                        let i = (py * w + px) * 4
                        if d2 <= 2 {
                            out[i] = 250; out[i + 1] = 238; out[i + 2] = 200
                        } else if d2 <= 5 {
                            out[i] = 186; out[i + 1] = 56; out[i + 2] = 40
                        } else {
                            out[i] = 52; out[i + 1] = 38; out[i + 2] = 26
                        }
                    }
                }
            }
        }
        let total = max(1, w * h)
        let landPct = Int((Float(landPixels) / Float(total) * 100).rounded())
        let mtnPct = landPixels > 0 ? Int((Float(mountainPixels) / Float(landPixels) * 100).rounded()) : 0
        let forPct = landPixels > 0 ? Int((Float(forestPixels) / Float(landPixels) * 100).rounded()) : 0
        let coastDensity = landPixels > 0 ? Float(coastPixels) / Float(landPixels) : 0
        let coastKind = coastDensity > 0.14 ? "岛屿曲折" : coastDensity > 0.085 ? "海湾错落" : "大陆广袤"
        return (out, w, h, ThumbnailStats(landPercent: landPct, mountainPercent: mtnPct, forestPercent: forPct, coastKind: coastKind, riverCount: riverCount))
    }

    private static func cachedPoliticalEntry(
        _ input: Inputs,
        terrain: CachedTerrain,
        seed: String,
        template: String,
        nations: Int,
        cities: Int
    ) -> CachedPolitical? {
        guard nations > 0 else { return nil }
        let key = "\(terrain.cacheKey)|\(nations)"
        if let hit = PreviewCacheStore.shared.political(key: key) {
            return hit
        }
        let surface = PreviewCacheStore.shared.surface(key: terrain.cacheKey) {
            Climate.surface(input.document, elevations: terrain.cleanedInt, config: terrain.climate)
        }
        let provCap = NativeCreation.maxProvinces(for: input.document.points.count)
        var target = max(nations, min(provCap, cities))
        var found = Regions.partition(input.document, elevations: terrain.cleanedInt, cities: target, surface: surface, balanceAreas: true)
        while found == nil && target < provCap {
            target = NativeCreation.raised(target, cap: provCap)
            found = Regions.partition(input.document, elevations: terrain.cleanedInt, cities: target, surface: surface, balanceAreas: true)
        }
        guard let part = found, part.regions.count >= 2 else { return nil }
        let count = max(2, min(nations, part.regions.count))
        // 与标准架空开局一致。共享边按相邻三角重心投票，不以最先走访的州或第一个国家补色。
        let layout = Opening.organicLayout(part.regions, count: count, seed: seed)
        let province = CreationStatics.cellProvinces(input.document, elevations: terrain.cleanedInt, regions: part.regions)
        let ownerMask = province.map { layout.owners.indices.contains($0) ? layout.owners[$0] : -1 }
        var adjacency = [Set<Int>](repeating: [], count: count)
        for (rIdx, region) in part.regions.enumerated() {
            let owner = rIdx < layout.owners.count ? layout.owners[rIdx] : 0
            if owner >= 0 && owner < count {
                for nb in region.neighbors where nb >= 0 && nb < layout.owners.count {
                    let other = layout.owners[nb]
                    if other >= 0 && other < count && other != owner {
                        adjacency[owner].insert(other)
                        adjacency[other].insert(owner)
                    }
                }
            }
        }
        let capsDouble = layout.seeds.map { (x: part.regions[$0].center.0, y: part.regions[$0].center.1) }
        let colors = NationColors.assignGraph(adjacency: adjacency, capitals: capsDouble)
        let capsFloat = capsDouble.map { (x: Float($0.x), y: Float($0.y)) }
        let entry = CachedPolitical(ownerMask: ownerMask, nationColors: colors, capitals: capsFloat)
        PreviewCacheStore.shared.storePolitical(entry, key: key)
        return entry
    }

    /// v17.3.0 两阶段预览管线 · 第一阶段（瞬出地形/水系 + 缓存政区命中直出或轻量势力预演）：
    /// 彻底解决点击选图、切换视图、调整国家数时的卡顿等待！
    public static func fastPreviewStage1(
        _ input: Inputs,
        seed: String,
        template: String,
        nations: Int,
        cities: Int,
        mode: PreviewMode,
        width: Int = 480,
        climate: CreationClimateConfig = .currentLegacy
    ) -> (rgba: [UInt8], width: Int, height: Int, stats: ThumbnailStats, isExactPolitical: Bool) {
        let terrain = cachedTerrainEntry(input, seed: seed, template: template, citiesHint: cities, climate: climate)
        switch mode {
        case .relief:
            let res = thumbnail(
                input,
                heights: terrain.effHeights,
                width: width,
                nations: 0,
                seed: seed,
                precomputedHydrology: terrain.hydrology,
                hydrologyEmphasis: false
            )
            return (res.rgba, res.width, res.height, res.stats, true)

        case .hydrology:
            let res = thumbnail(
                input,
                heights: terrain.effHeights,
                width: width,
                nations: 0,
                seed: seed,
                precomputedHydrology: terrain.hydrology,
                hydrologyEmphasis: true
            )
            return (res.rgba, res.width, res.height, res.stats, true)

        case .nations:
            let polKey = "\(terrain.cacheKey)|\(nations)"
            if let hit = PreviewCacheStore.shared.political(key: polKey) {
                let res = thumbnail(
                    input,
                    heights: terrain.effHeights,
                    width: width,
                    nations: 0,
                    seed: seed,
                    ownerMask: hit.ownerMask,
                    nationColors: hit.nationColors,
                    capitals: hit.capitals,
                    precomputedHydrology: terrain.hydrology,
                    hydrologyEmphasis: false
                )
                return (res.rgba, res.width, res.height, res.stats, true)
            }
            // 未命中精确政区缓存时，立即基于真实海岸/山河绘制有机疆域预演，随后由 Stage 2 后台平滑替换为 1:1 精确州郡疆界
            let res = thumbnail(
                input,
                heights: terrain.effHeights,
                width: width,
                nations: nations,
                seed: seed,
                precomputedHydrology: terrain.hydrology,
                hydrologyEmphasis: false
            )
            return (res.rgba, res.width, res.height, res.stats, false)
        }
    }

    /// 仅向标准架空返回真实分区。若当前参数无法分区，由界面解释和重试。
    static func standardPoliticalLayout(_ input: Inputs, seed: String, template: String, nations: Int,
                                        cities: Int, climate: CreationClimateConfig) -> CachedPolitical? {
        let terrain = cachedTerrainEntry(input, seed: seed, template: template, citiesHint: cities, climate: climate)
        return cachedPoliticalEntry(input, terrain: terrain, seed: seed, template: template, nations: nations, cities: cities)
    }

    public static func standardPoliticalPreview(
        _ input: Inputs, seed: String, template: String, nations: Int, cities: Int,
        width: Int = 480, climate: CreationClimateConfig
    ) -> (rgba: [UInt8], width: Int, height: Int, stats: ThumbnailStats)? {
        let terrain = cachedTerrainEntry(input, seed: seed, template: template, citiesHint: cities, climate: climate)
        guard let pol = cachedPoliticalEntry(input, terrain: terrain, seed: seed, template: template,
                                             nations: nations, cities: cities) else { return nil }
        return thumbnail(
            input, heights: terrain.effHeights, width: width, nations: 0, seed: seed,
            ownerMask: pol.ownerMask, nationColors: pol.nationColors, capitals: pol.capitals,
            precomputedHydrology: terrain.hydrology, hydrologyEmphasis: false
        )
    }

    /// 兼容只接收非空图像的旧调用方。分区失败时保留地貌，不臆造一份随机国界。
    public static func exactPoliticalStage2(
        _ input: Inputs, seed: String, template: String, nations: Int, cities: Int,
        width: Int = 480, climate: CreationClimateConfig = .currentLegacy
    ) -> (rgba: [UInt8], width: Int, height: Int, stats: ThumbnailStats) {
        if let exact = standardPoliticalPreview(input, seed: seed, template: template, nations: nations,
                                                cities: cities, width: width, climate: climate) { return exact }
        let relief = fastPreviewStage1(input, seed: seed, template: template, nations: 0, cities: cities,
                                       mode: .relief, width: width, climate: climate)
        return (relief.rgba, relief.width, relief.height, relief.stats)
    }

    /// v17.3.0 标准架空 1:1 真实开局预览图（自动复用地形/水系/政区/像素索引四级缓存）。
    public static func exactStandardThumbnail(
        _ input: Inputs,
        seed: String,
        template: String,
        nations: Int,
        cities: Int,
        showNations: Bool,
        width: Int = 480,
        climate: CreationClimateConfig = .currentLegacy
    ) -> (rgba: [UInt8], width: Int, height: Int, stats: ThumbnailStats) {
        if showNations && nations > 0 {
            return exactPoliticalStage2(input, seed: seed, template: template, nations: nations, cities: cities, width: width, climate: climate)
        }
        let s1 = fastPreviewStage1(input, seed: seed, template: template, nations: 0, cities: cities, mode: .relief, width: width, climate: climate)
        return (s1.rgba, s1.width, s1.height, s1.stats)
    }

    /// A sea texture shaded by depth, authored in the warm-paper pair (deep 0x527c86 → shallow 0x8eafb1).
    /// The renderer recolours this onto the selected preset, so the coastal gradient stays put.
    static func sea(_ m: WorldMap) -> [UInt8] {
        let picker = CellPicker(map: m), w = m.seaWidth, h = m.seaHeight
        var out = [UInt8](repeating: 255, count: w * h * 4)
        let deep = MapPalette.Ocean.warmPaper.deep, shallow = MapPalette.Ocean.warmPaper.shallow
        for y in 0..<h { for x in 0..<w {
            let px = (Float(x) + 0.5) * m.width / Float(w), py = (Float(y) + 0.5) * m.height / Float(h)
            let e = picker.cell(atX: px, y: py).map { Float(min(20, max(0, Int(m.elevation[$0])))) / 20 } ?? 0
            let t = e * e, o = (y * w + x) * 4
            out[o] = UInt8((deep.r + (shallow.r - deep.r) * t) * 255); out[o + 1] = UInt8((deep.g + (shallow.g - deep.g) * t) * 255); out[o + 2] = UInt8((deep.b + (shallow.b - deep.b) * t) * 255)
        } }
        return out
    }

    /// v38.8.9：将 Natural Earth 1:10M 真实河流与凹多边形湖泊直接光栅化至历史剧本缩略图（零假河、零 GPU 依赖）。
    private static func rasterizeNE10mHydro(
        rivers: [HistoricalGeography.NE10mRiver],
        lakes: [HistoricalGeography.NE10mLake],
        region: HistoricalRegion,
        mapWidth: Double,
        mapHeight: Double,
        field: [Float],
        width w: Int,
        height h: Int,
        emphasized: Bool,
        into out: inout [UInt8]
    ) {
        let sx = Double(w) / max(1.0, mapWidth)
        let sy = Double(h) / max(1.0, mapHeight)
        let rCol: (Float, Float, Float) = emphasized ? (0.16, 0.44, 0.60) : (0.25, 0.46, 0.55)
        let lCol: (Float, Float, Float) = emphasized ? (0.14, 0.41, 0.58) : (0.23, 0.44, 0.53)
        let widthBoost: Float = emphasized ? 1.32 : 1.0
        let alphaBoost: Float = emphasized ? 1.18 : 1.0
        let wrapLimit = Double(w) * 0.45

        @inline(__always)
        func blend(_ px: Int, _ py: Int, col: (Float, Float, Float), alpha: Float, minElev: Float) {
            guard px >= 0 && px < w && py >= 0 && py < h else { return }
            let idx = py * w + px
            guard field[idx] >= minElev else { return }
            let o = idx * 4
            let a = max(0, min(1, alpha))
            out[o]     = UInt8(max(0, min(255, Float(out[o]) * (1 - a) + col.0 * 255 * a)))
            out[o + 1] = UInt8(max(0, min(255, Float(out[o + 1]) * (1 - a) + col.1 * 255 * a)))
            out[o + 2] = UInt8(max(0, min(255, Float(out[o + 2]) * (1 - a) + col.2 * 255 * a)))
        }

        // 1. 扫描线偶奇填充真实凹多边形湖泊
        var xs = [Double]()
        xs.reserveCapacity(32)
        for lake in lakes {
            guard lake.ring.count >= 3 else { continue }
            var pts = [(Double, Double)]()
            pts.reserveCapacity(lake.ring.count)
            var minY = Double.infinity, maxY = -Double.infinity
            var minX = Double.infinity, maxX = -Double.infinity
            var hasWrap = false
            for p in lake.ring {
                let xy = HistoricalBasemaps.project(lon: p.lon, lat: p.lat, region: region, width: mapWidth, height: mapHeight)
                let gx = xy.x * sx, gy = xy.y * sy
                if let prev = pts.last, abs(gx - prev.0) > wrapLimit { hasWrap = true; break }
                pts.append((gx, gy))
                if gx < minX { minX = gx }; if gx > maxX { maxX = gx }
                if gy < minY { minY = gy }; if gy > maxY { maxY = gy }
            }
            if hasWrap || pts.count < 3 || maxX < 0 || minX >= Double(w) || maxY < 0 || minY >= Double(h) { continue }
            if maxX - minX < 0.7 && maxY - minY < 0.7 {
                blend(Int(((minX + maxX) * 0.5).rounded()), Int(((minY + maxY) * 0.5).rounded()), col: lCol, alpha: 0.55 * alphaBoost, minElev: 18.0)
                continue
            }
            let y0 = max(0, Int(minY.rounded(.down)))
            let y1 = min(h - 1, Int(maxY.rounded(.up)))
            guard y0 <= y1 else { continue }
            let fillA = min(0.92, 0.80 * alphaBoost)
            for py in y0...y1 {
                let syLine = Double(py) + 0.5
                xs.removeAll(keepingCapacity: true)
                var prev = pts[pts.count - 1]
                for cur in pts {
                    if (cur.1 > syLine) != (prev.1 > syLine) {
                        let t = (syLine - prev.1) / (cur.1 - prev.1)
                        xs.append(prev.0 + t * (cur.0 - prev.0))
                    }
                    prev = cur
                }
                if xs.count >= 2 {
                    xs.sort()
                    var k = 0
                    while k + 1 < xs.count {
                        let ix0 = max(0, Int(xs[k].rounded(.down)))
                        let ix1 = min(w - 1, Int(xs[k + 1].rounded(.up)))
                        if ix0 <= ix1 {
                            for px in ix0...ix1 {
                                blend(px, py, col: lCol, alpha: fillA, minElev: 18.0)
                            }
                        }
                        k += 2
                    }
                }
            }
        }

        // 2. 按 scaleRank 分级绘制真实实测河道折线
        for river in rivers {
            guard river.points.count >= 2 else { continue }
            let sr = river.scaleRank
            let baseRad: Float = (sr <= 2 ? 1.05 : (sr <= 4 ? 0.72 : (sr <= 6 ? 0.48 : 0.34))) * widthBoost
            let baseAlpha: Float = (sr <= 2 ? 0.84 : (sr <= 4 ? 0.72 : (sr <= 6 ? 0.56 : 0.42))) * alphaBoost
            var prev = HistoricalBasemaps.project(lon: river.points[0].lon, lat: river.points[0].lat, region: region, width: mapWidth, height: mapHeight)
            var px0 = prev.x * sx, py0 = prev.y * sy
            let iRad = Int(baseRad.rounded(.up))
            for i in 1..<river.points.count {
                let cur = HistoricalBasemaps.project(lon: river.points[i].lon, lat: river.points[i].lat, region: region, width: mapWidth, height: mapHeight)
                let px1 = cur.x * sx, py1 = cur.y * sy
                defer { prev = cur; px0 = px1; py0 = py1 }
                if abs(px1 - px0) > wrapLimit { continue }
                if max(px0, px1) < -2 || min(px0, px1) > Double(w) + 2 || max(py0, py1) < -2 || min(py0, py1) > Double(h) + 2 { continue }
                let dist = hypot(px1 - px0, py1 - py0)
                let steps = max(1, Int(ceil(dist * 1.4)))
                for s in 0...steps {
                    let t = Double(s) / Double(steps)
                    let fx = Float(px0 + (px1 - px0) * t), fy = Float(py0 + (py1 - py0) * t)
                    let cx = Int(fx.rounded()), cy = Int(fy.rounded())
                    for dy in -iRad...iRad {
                        for dx in -iRad...iRad {
                            let ddx = Float(cx + dx) - fx, ddy = Float(cy + dy) - fy
                            let d = (ddx * ddx + ddy * ddy).squareRoot()
                            if d <= baseRad + 0.42 {
                                let aa = max(0, min(1, (baseRad + 0.42 - d) / 0.82)) * baseAlpha
                                blend(cx + dx, cy + dy, col: rCol, alpha: aa, minElev: 19.0)
                            }
                        }
                    }
                }
            }
        }
    }

    /// 将真实树状流域水系与湖泊光栅化至预览缩略图 RGBA 缓冲（零 GPU 依赖，支流细而干流宽；水系模式下放大脉络对比）。
    private static func rasterizeHydrology(
        _ hydro: Climate.Hydrology,
        grid: TerrainGraph,
        field: [Float],
        width w: Int,
        height h: Int,
        emphasized: Bool = false,
        into out: inout [UInt8]
    ) {
        let sx = Double(w) / max(1.0, grid.width)
        let sy = Double(h) / max(1.0, grid.height)
        let riverR: Float = emphasized ? 0.16 : 0.26
        let riverG: Float = emphasized ? 0.44 : 0.46
        let riverB: Float = emphasized ? 0.62 : 0.54
        let widthBoost: Float = emphasized ? 1.38 : 1.0
        let alphaBoost: Float = emphasized ? 1.18 : 1.0

        func blendPixel(_ px: Int, _ py: Int, alpha: Float) {
            guard px >= 0 && px < w && py >= 0 && py < h else { return }
            let idx = py * w + px
            guard field[idx] >= 18.0 else { return }
            let o = idx * 4
            let a = max(0, min(1, alpha))
            out[o]     = UInt8(max(0, min(255, (Float(out[o]) * (1 - a) + riverR * 255 * a))))
            out[o + 1] = UInt8(max(0, min(255, (Float(out[o + 1]) * (1 - a) + riverG * 255 * a))))
            out[o + 2] = UInt8(max(0, min(255, (Float(out[o + 2]) * (1 - a) + riverB * 255 * a))))
        }

        for br in hydro.branches {
            let cells = br.cells
            guard cells.count >= 2 else { continue }
            var pts = [(Double, Double)]()
            pts.reserveCapacity(cells.count)
            for c in cells where c >= 0 && c < grid.points.count {
                pts.append((grid.points[c].0 * sx, grid.points[c].1 * sy))
            }
            guard pts.count >= 2 else { continue }
            let smooth = CreationMap.riverPath(pts)
            let baseRad: Float = (br.strahlerOrder >= 3 ? 1.05 : (br.strahlerOrder == 2 ? 0.68 : 0.40)) * widthBoost
            let orderAlpha: Float = br.strahlerOrder >= 3 ? 0.78 : (br.strahlerOrder == 2 ? 0.62 : 0.46)
            for i in 0..<(smooth.count - 1) {
                let a = smooth[i], b = smooth[i + 1]
                let dist = hypot(b.0 - a.0, b.1 - a.1)
                let steps = max(1, Int(ceil(dist * 1.4)))
                let prog = Float(i) / Float(max(1, smooth.count - 1))
                let rad = baseRad * (0.22 + 0.78 * prog)
                let iRad = Int(rad.rounded(.up))
                for s in 0...steps {
                    let t = Double(s) / Double(steps)
                    let fx = Float(a.0 + (b.0 - a.0) * t), fy = Float(a.1 + (b.1 - a.1) * t)
                    let cx = Int(fx.rounded()), cy = Int(fy.rounded())
                    for dy in -iRad...iRad {
                        for dx in -iRad...iRad {
                            let ddx = Float(cx + dx) - fx, ddy = Float(cy + dy) - fy
                            let d = (ddx * ddx + ddy * ddy).squareRoot()
                            if d <= rad + 0.42 {
                                let aa = max(0, min(1, (rad + 0.42 - d) / 0.85)) * orderAlpha * alphaBoost
                                blendPixel(cx + dx, cy + dy, alpha: aa)
                            }
                        }
                    }
                }
            }
        }
        // 内陆湖泊有机轮廓点染（v39.0.5：按真实洼地格簇逐格柔化绘制，告别缩略图圆形色点）
        let cellStep = max(1.0, min(3.2, Float(sqrt(Double(w * h) / Double(max(1, grid.points.count)))) * 0.72)) * widthBoost
        for lake in hydro.lakes where !lake.cells.isEmpty {
            let rad = max(1.1, cellStep)
            let iRad = Int(rad.rounded(.up))
            for c in lake.cells where c >= 0 && c < grid.points.count {
                let pt = grid.points[c]
                let cx = Float(pt.0 * sx), cy = Float(pt.1 * sy)
                let icx = Int(cx.rounded()), icy = Int(cy.rounded())
                for dy in -iRad...iRad {
                    for dx in -iRad...iRad {
                        let ddx = Float(icx + dx) - cx, ddy = Float(icy + dy) - cy
                        let d = (ddx * ddx + ddy * ddy).squareRoot()
                        if d <= rad + 0.35 {
                            let aa = max(0.30, 0.80 * (1 - d / (rad + 0.55))) * alphaBoost
                            blendPixel(icx + dx, icy + dy, alpha: aa)
                        }
                    }
                }
            }
        }
    }

    /// 为自绘地图实时预览与标题背景舆图构建轻量树状水系与真实有机湖泊三角网。
    private static func previewRiverMesh(map: WorldMap, grid: TerrainGraph, elevations h: [Int], hydrology: Climate.Hydrology) -> [Float] {
        let densityScale = max(0.75, Double(h.count) / 20000.0)
        let baseUnit = Native.fr(0.125) / CreationMap.worldPerMap
        var out = [Float]()
        out.reserveCapacity(hydrology.branches.count * 240)
        for br in hydrology.branches {
            var pts = [(Double, Double)]()
            pts.reserveCapacity(br.cells.count)
            for (idx, c) in br.cells.enumerated() where c >= 0 && c < grid.points.count {
                if h[c] < 20 && idx > 0 && br.cells[idx - 1] >= 0 && br.cells[idx - 1] < grid.points.count {
                    let prev = grid.points[br.cells[idx - 1]], cur = grid.points[c]
                    pts.append(((prev.0 + cur.0) * 0.5, (prev.1 + cur.1) * 0.5))
                } else {
                    pts.append(grid.points[c])
                }
            }
            guard pts.count >= 2 else { continue }
            let smooth = CreationMap.riverPath(pts)
            let n = smooth.count
            guard n >= 2 else { continue }
            let orderBoost = br.strahlerOrder >= 3 ? 1.12 : (br.strahlerOrder == 2 ? 0.90 : 0.68)
            var left = [(Double, Double)](), right = [(Double, Double)]()
            left.reserveCapacity(n); right.reserveCapacity(n)
            for i in 0..<n {
                let a = smooth[max(0, i - 1)], b = smooth[min(n - 1, i + 1)]
                let d = max(1e-5, hypot(b.0 - a.0, b.1 - a.1))
                let prog = Double(i) / Double(max(1, n - 1))
                let q = br.fluxes.isEmpty ? 60.0 : br.fluxes[min(br.fluxes.count - 1, Int(prog * Double(br.fluxes.count - 1)))]
                let w = min(baseUnit * 3.4, (0.28 + pow(max(12.0, q / densityScale) / 46.0, 0.45) * 0.72) * orderBoost * baseUnit)
                let r = w * 0.5
                let nx = -(b.1 - a.1) / d * r, ny = (b.0 - a.0) / d * r
                left.append((smooth[i].0 + nx, smooth[i].1 + ny))
                right.append((smooth[i].0 - nx, smooth[i].1 - ny))
            }
            for i in 0..<(n - 1) {
                for p in [left[i], right[i], left[i + 1], right[i], right[i + 1], left[i + 1]] {
                    out.append(Float(p.0)); out.append(Float(p.1))
                }
            }
        }
        // v39.0.5：标题背景舆图与自绘预览同步启用有机真实 Voronoi 湖岸线（彻底废除 14 扇区圆饼假湖）
        var lakeOfCell = [Int: Int]()
        for (li, lake) in hydrology.lakes.enumerated() where lake.cells.count >= 4 {
            for c in lake.cells where c >= 0 && c < map.cellCount {
                lakeOfCell[c] = li
            }
        }
        if !lakeOfCell.isEmpty {
            for lake in hydrology.lakes where lake.cells.count >= 4 {
                for c in lake.cells where c >= 0 && c < map.cellCount {
                    let s0 = Int(map.offsets[c]), s1 = Int(map.offsets[c + 1])
                    guard s1 - s0 >= 3 else { continue }
                    let cx = map.sites[c * 2], cy = map.sites[c * 2 + 1]
                    for v in s0..<s1 {
                        let nxt = (v + 1 < s1) ? (v + 1) : s0
                        let x0 = map.vertices[v * 2], y0 = map.vertices[v * 2 + 1]
                        let x1 = map.vertices[nxt * 2], y1 = map.vertices[nxt * 2 + 1]
                        let cross = (x0 - cx) * (y1 - cy) - (y0 - cy) * (x1 - cx)
                        let ax = cross >= 0 ? x0 : x1, ay = cross >= 0 ? y0 : y1
                        let bx = cross >= 0 ? x1 : x0, by = cross >= 0 ? y1 : y0
                        out.append(cx); out.append(cy); out.append(ax); out.append(ay); out.append(bx); out.append(by)
                        out.append(cx); out.append(cy); out.append(ax); out.append(ay); out.append(bx); out.append(by)
                    }
                }
            }
            var boundarySegs = [[CreationMap.Segment]](repeating: [], count: hydrology.lakes.count)
            for e in map.edges where e.a >= 0 && e.b >= 0 {
                let la = lakeOfCell[Int(e.a)]
                let lb = lakeOfCell[Int(e.b)]
                if la == lb { continue }
                let seg: CreationMap.Segment = (Double(e.x1), Double(e.y1), Double(e.x2), Double(e.y2))
                if let la { boundarySegs[la].append(seg) }
                if let lb { boundarySegs[lb].append(seg) }
            }
            let sentinel: Float = -99_999.0
            for (li, segs) in boundarySegs.enumerated() where segs.count >= 3 {
                let lake = hydrology.lakes[li]
                let shoreHalfW = max(0.36, min(1.08, sqrt(max(4.0, Double(lake.cells.count))) * 0.15))
                for raw in CreationMap.chains(segs) where raw.count >= 3 {
                    var base = raw
                    if base.count > 3, let f = base.first, let l = base.last, hypot(f.0 - l.0, f.1 - l.1) < 1e-4 {
                        base.removeLast()
                    }
                    let m = base.count
                    guard m >= 3 else { continue }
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
                        let prev = ring[(s + rn - 1) % rn], next = ring[(s + 1) % rn]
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
}
