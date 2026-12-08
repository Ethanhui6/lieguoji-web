import Foundation

/// The drawing document of the original 20k grid (doc20k.bin): points, triangles and neighbours.
public struct TerrainDocument: Sendable {
    public let width: Double, height: Double
    public let points: [(Double, Double)]
    public let triangles: [Int]
    public let neighbors: [[Int]]
    public init(data: Data) throws {
        var o = 0
        func u32() -> Int { let v = data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: o, as: UInt32.self) }; o += 4; return Int(UInt32(littleEndian: v)) }
        func f64() -> Double { let v = data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: o, as: UInt64.self) }; o += 8; return Double(bitPattern: UInt64(littleEndian: v)) }
        guard data.count > 32, u32() == 0x4344474c, u32() == 1 else { throw TravelGraph.LoadError.format }
        width = f64(); height = f64()
        let n = u32(); var pts = [(Double, Double)](); pts.reserveCapacity(n); for _ in 0..<n { pts.append((f64(), f64())) }
        let t = u32(); var tri = [Int](); tri.reserveCapacity(t); for _ in 0..<t { tri.append(u32()) }
        var starts = [Int](); for _ in 0...n { starts.append(u32()) }
        var all = [Int](); all.reserveCapacity(starts[n]); for _ in 0..<starts[n] { all.append(u32()) }
        points = pts; triangles = tri; neighbors = (0..<n).map { Array(all[starts[$0]..<starts[$0 + 1]]) }
    }
}

/// Recovered climate (terrain13-climate climate.ts), drainage rivers (settlement25-rivers.ts) and
/// biomes (settlement25-biomes.ts). Typed-array stores truncate like the web's Int8/Uint8/Uint16 arrays.
public enum Climate {
    /// 气候 (the original's latitude, rainfall and temperature settings); the defaults are its own.
    public static var north = 0.9, south = -0.9, precipitationInput = 80.0, temperatureOffset = 0.0
    static let biomeMatrix: [[Int]] = [
        [1,1,1,1,1,1,1,1,2,2,2,2,2,2,2,2,2,2,2,2,2,2,2,2,2,10],
        [3,3,3,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,9,9,9,9,10,10,10],
        [5,6,6,6,6,6,6,6,6,6,6,6,6,6,6,6,6,6,9,9,9,9,9,10,10,10],
        [5,6,6,6,6,6,6,8,8,8,8,8,8,8,8,8,8,9,9,9,9,9,9,10,10,10],
        [7,8,8,8,8,8,8,8,8,8,8,8,8,8,8,8,8,9,9,9,9,9,9,9,10,10],
    ]
    static func clamp(_ v: Double, _ a: Double, _ b: Double) -> Double { min(max(v, a), b) }
    static func u8(_ x: Double) -> UInt8 { UInt8(truncatingIfNeeded: Int64(x.rounded(.towardZero))) }
    static func u16(_ x: Double) -> UInt16 { UInt16(truncatingIfNeeded: Int64(x.rounded(.towardZero))) }
    /// JavaScript Math.round: halves round toward +infinity.
    static func jsRound(_ x: Double) -> Double { (x + 0.5).rounded(.down) }

    public static func temperature(height: Double, latitude: Double, offset: Double = Climate.temperatureOffset) -> Int {
        let equator = 27 + offset, northPole = -20 + offset, southPole = -20 + offset
        let northTropic = equator - 16 * 0.15, southTropic = equator - 20 * 0.15
        let sea = latitude <= 16 && latitude >= -20 ? equator - abs(latitude) * 0.15
            : latitude > 0 ? northTropic - (latitude - 16) * (northTropic - northPole) / 74
            : southTropic + (latitude + 20) * (southTropic - southPole) / 70
        let drop = height < 20 ? 0 : jsRound((height - 18) * (height - 18) / 1000 * 6.5)
        return Int(clamp(sea - drop, -128, 127).rounded(.towardZero))
    }
    public static func biome(moisture: Double, temperature: Int, height: Double, hasRiver: Bool) -> Int {
        if height < 20 { return 0 }
        if temperature < -5 { return 11 }
        if temperature >= 25 && !hasRiver && moisture < 8 { return 1 }
        return biomeMatrix[min(Int((moisture / 5).rounded(.down)), 4)][Int(clamp(Double(20 - temperature), 0, 25))]
    }

    /// sampleFmsClimateHeights: the document's triangles rasterized onto the climate grid.
    static func sampleHeights(_ d: TerrainDocument, _ elevations: [Int], _ columns: Int, _ rows: Int) -> [UInt8] {
        var heights = [UInt8](repeating: 0, count: columns * rows), covered = [Bool](repeating: false, count: columns * rows)
        let pts = d.points.map { (Native.fr($0.0), Native.fr($0.1)) }, stepX = d.width / Double(columns), stepY = d.height / Double(rows)
        func cross(_ ax: Double, _ ay: Double, _ bx: Double, _ by: Double) -> Double { ax * by - ay * bx }
        var t = 0
        while t < d.triangles.count {
            let ia = d.triangles[t], ib = d.triangles[t + 1], ic = d.triangles[t + 2]; t += 3
            let a = pts[ia], b = pts[ib], c = pts[ic]
            let area = cross(b.0 - a.0, b.1 - a.1, c.0 - a.0, c.1 - a.1); if area == 0 { continue }
            let x0 = max(0, Int((min(a.0, b.0, c.0) / stepX - 0.5).rounded(.up))), x1 = min(columns - 1, Int((max(a.0, b.0, c.0) / stepX - 0.5).rounded(.down)))
            let y0 = max(0, Int((min(a.1, b.1, c.1) / stepY - 0.5).rounded(.up))), y1 = min(rows - 1, Int((max(a.1, b.1, c.1) / stepY - 0.5).rounded(.down)))
            if y0 > y1 || x0 > x1 { continue }
            for y in y0...y1 { for x in x0...x1 {
                let id = y * columns + x; if covered[id] { continue }
                let px = (Double(x) + 0.5) * stepX, py = (Double(y) + 0.5) * stepY
                let u = cross(b.0 - px, b.1 - py, c.0 - px, c.1 - py) / area, v = cross(c.0 - px, c.1 - py, a.0 - px, a.1 - py) / area, w = 1 - u - v
                if u < -1e-8 || v < -1e-8 || w < -1e-8 { continue }
                heights[id] = u8(min(100, max(0, u * Double(elevations[ia]) + v * Double(elevations[ib]) + w * Double(elevations[ic])))); covered[id] = true
            } }
        }
        return heights
    }

    /// generateFmsClimateGrid with the default options (north 0.9, south −0.9, precipitation 80, seed 1337).
    static func grid(_ heights: [UInt8], _ columns: Int, _ rows: Int, config: CreationClimateConfig? = nil) -> (temperature: [Int8], precipitation: [UInt8]) {
        let cfg = config ?? .currentLegacy
        let nLat = cfg.north, sLat = cfg.south, precipIn = cfg.precipitationInput, tempOff = cfg.temperatureOffset
        var temps = [Int8](repeating: 0, count: heights.count), precipitation = [UInt8](repeating: 0, count: heights.count)
        let span = nLat - sLat
        for y in 0..<rows {
            let latitude = nLat - (Double(y) + 0.5) / Double(rows) * span
            for x in 0..<columns { let id = y * columns + x; temps[id] = Int8(Climate.temperature(height: Double(heights[id]), latitude: latitude, offset: tempOff)) }
        }
        var random = Alea("1337")
        let modifier = pow(4, 0.25) * precipIn / 100
        let latitudeModifiers: [Double] = [4, 2, 2, 2, 1, 1, 2, 2, 2, 2, 3, 3, 2, 2, 1, 1, 1, 0.5]
        let winds: [Double] = [225, 45, 225, 315, 135, 315]
        var west = [(Int, Double)](), east = [(Int, Double)](), northCount = 0, southCount = 0
        func latModifier(_ latitude: Double) -> Double { latitudeModifiers[Int(clamp(((abs(latitude) - 1) / 5).rounded(.towardZero), 0, 17))] }
        for y in 0..<rows {
            let latitude = nLat - Double(y) / Double(rows) * span, angle = winds[Int(clamp((abs(latitude - 89) / 30).rounded(.towardZero), 0, 5))]
            if angle > 40 && angle < 140 { west.append((y * columns, latModifier(latitude))) }
            if angle > 220 && angle < 320 { east.append((y * columns + columns - 1, latModifier(latitude))) }
            if angle > 100 && angle < 260 { northCount += 1 }
            if angle > 280 || angle < 80 { southCount += 1 }
        }
        func pass(_ first: Int, _ maximum: Double, _ next: Int, _ steps: Int) {
            var humidity = maximum - Double(heights[first]); if humidity <= 0 { return }
            var id = first
            for s in 0..<steps {
                defer { id += next }
                if temps[id] < -5 { continue }
                let downstream = s + 1 < steps ? id + next : -1
                if heights[id] < 20 {
                    if downstream >= 0 && heights[downstream] >= 20 {
                        precipitation[downstream] = u8(Double(precipitation[downstream]) + max(humidity / (10 + (random.next() * 11).rounded(.down)), 1))
                    } else {
                        humidity = min(humidity + 5 * modifier, maximum); precipitation[id] = u8(Double(precipitation[id]) + 5 * modifier)
                    }
                    continue
                }
                if downstream < 0 { break }
                let passable = heights[downstream] <= 85
                let ratio = Double(heights[downstream]) / 70
                let loss = passable ? clamp(max(humidity / (10 * modifier), 1) + max(Double(heights[downstream]) - Double(heights[id]), 0) * (ratio * ratio), 1, humidity) : humidity
                precipitation[id] = u8(Double(precipitation[id]) + loss)
                humidity = passable ? clamp(humidity - loss + (loss > 1.5 ? 1 : 0), 0, maximum) : 0
            }
        }
        for (id, lat) in west { pass(id, min(120 * modifier * lat, 255), 1, columns) }
        for (id, lat) in east { pass(id, min(120 * modifier * lat, 255), -1, columns) }
        let total = Double(northCount + southCount), mean = latitudeModifiers.reduce(0, +) / Double(latitudeModifiers.count)
        if northCount > 0 { let m = Double(northCount) / total * 60 * modifier * (span > 60 ? mean : latModifier(nLat)); for x in 0..<columns { pass(x, m, columns, rows) } }
        if southCount > 0 { let m = Double(southCount) / total * 60 * modifier * (span > 60 ? mean : latModifier(sLat)); for x in 0..<columns { pass((rows - 1) * columns + x, m, -columns, rows) } }
        return (temps, precipitation)
    }

    public struct Rivers: Sendable { public let flux: [UInt16]; public let riverIds: [UInt16]; public let segments: [(Int, Int)]; public let riverCount: Int
        /// 采用的河道（≥3 项，−1 为出图端）。
        public var paths: [[Int]] = [] }

    /// settlementRiverData: coast distance, FIFO fill, then the flux walk from high to low.
    static func rivers(_ d: TerrainDocument, _ elevations: [Int], _ precipitation: [UInt8]) -> Rivers {
        rivers(points: d.points, triangles: d.triangles, neighbors: d.neighbors, elevations, precipitation)
    }
    /// 同上，邻接可换成原作格网的 Voronoi 邻接（original-biomes originalClimate）。
    static func rivers(points: [(Double, Double)], triangles: [Int], neighbors: [[Int]], _ elevations: [Int], _ precipitation: [UInt8]) -> Rivers {
        let count = points.count
        let height = elevations.map { UInt8(min(100, max(0, $0))) }
        var coast = [Int16](repeating: 0, count: count), haven = [Int](repeating: -1, count: count), queue = [Int]()
        for i in 0..<count {
            if height[i] >= 20 {
                var nearest = Double.infinity
                for j in neighbors[i] where height[j] < 20 {
                    coast[i] = 1
                    let dx = points[i].0 - points[j].0, dy = points[i].1 - points[j].1, dd = dx * dx + dy * dy
                    if dd < nearest { nearest = dd; haven[i] = j }
                }
                if coast[i] != 0 { queue.append(i) }
            } else { coast[i] = -1 }
        }
        var head = 0
        while head < queue.count { let i = queue[head]; head += 1; for j in neighbors[i] where coast[j] == 0 && height[j] >= 20 { coast[j] = Int16(min(127, Int(coast[i]) + 1)); queue.append(j) } }
        var edgeCount = [Int64: Int](), border = [Bool](repeating: false, count: count)
        var t = 0
        while t < triangles.count {
            for k in 0..<3 { let a = min(triangles[t + k], triangles[t + (k + 1) % 3]), b = max(triangles[t + k], triangles[t + (k + 1) % 3]); edgeCount[Int64(a) << 32 | Int64(b), default: 0] += 1 }
            t += 3
        }
        for (key, c) in edgeCount where c == 1 { border[Int(key >> 32)] = true; border[Int(key & 0xffffffff)] = true }
        var altered = [Double](repeating: 0, count: count)
        for i in 0..<count {
            let h = Double(height[i])
            if height[i] < 20 || coast[i] < 1 { altered[i] = h; continue }
            var s = 0.0; for j in neighbors[i] { s += Double(coast[j]) }
            altered[i] = h + Double(coast[i]) / 100 + s / Double(neighbors[i].count) / 10000
        }
        var routing = [Float](repeating: 100000, count: count), visited = [Bool](repeating: false, count: count)
        queue.removeAll()
        for i in 0..<count {
            if height[i] < 20 { routing[i] = Float(altered[i]); visited[i] = true }
            else if haven[i] >= 0 { routing[i] = Float(altered[i]); visited[i] = true; queue.append(i) }
        }
        head = 0
        while head < queue.count {
            let i = queue[head]; head += 1
            for j in neighbors[i] where height[j] >= 20 && !visited[j] { routing[j] = Float(max(Double(routing[i]) + 1e-5, altered[j])); visited[j] = true; queue.append(j) }
        }
        var flux = [UInt16](repeating: 0, count: count), active = [UInt16](repeating: 0, count: count), confluence = [UInt8](repeating: 0, count: count)
        var paths: [[Int]] = [[]]
        func addFlux(_ i: Int, _ value: Double) { flux[i] = u16(Double(flux[i]) + value) }
        let land = (0..<count).filter { height[$0] >= 20 }.enumerated().sorted { x, y in
            let a = routing[x.element], b = routing[y.element]; return a != b ? a > b : x.offset < y.offset
        }.map(\.element)
        let quarter = pow(4, 0.25)
        for i in land {
            addFlux(i, Double(precipitation[i]) / quarter)
            if border[i] && active[i] != 0 { paths[Int(active[i])].append(-1); continue }
            var to = haven[i]
            if to < 0 { to = neighbors[i][0]; for j in neighbors[i] where routing[j] < routing[to] { to = j } }
            if routing[i] <= routing[to] { continue }
            if flux[i] < 30 { if height[to] >= 20 { addFlux(to, Double(flux[i])) }; continue }
            if active[i] == 0 { active[i] = UInt16(truncatingIfNeeded: paths.count); paths.append([i]) }
            let river = active[i], toFlux = Int(flux[to]) - Int(confluence[to])
            if active[to] != 0 {
                if Int(flux[i]) > toFlux { confluence[to] = u8(Double(confluence[to]) + Double(flux[to])); active[to] = river }
                else { confluence[to] = u8(Double(confluence[to]) + Double(flux[i])) }
            } else { active[to] = river }
            if height[to] >= 20 { addFlux(to, Double(flux[i])) }
            paths[Int(river)].append(to)
        }
        var riverIds = [UInt16](repeating: 0, count: count), segments = [(Int, Int)](), seen = Set<Int64>(), riverCount = 0, accepted = [[Int]]()
        for id in 1..<paths.count {
            let path = paths[id]; if path.count < 3 { continue }
            riverCount += 1; accepted.append(path)
            for cell in path where cell >= 0 && height[cell] >= 20 && riverIds[cell] == 0 { riverIds[cell] = UInt16(truncatingIfNeeded: id) }
            for n in 1..<path.count {
                let a = path[n - 1], b = path[n]
                if a < 0 || b < 0 || height[a] < 20 { continue }
                if seen.insert(Int64(a) << 32 | Int64(b)).inserted { segments.append((a, b)) }
            }
        }
        return Rivers(flux: flux, riverIds: riverIds, segments: segments, riverCount: riverCount, paths: accepted)
    }

    public struct Surface: Sendable { public let ids: [UInt8]; public let precipitation: [UInt8]; public let temperatures: [Int8]; public let rivers: Rivers }

    /// settlementBiomeData.
    public static func surface(_ d: TerrainDocument, elevations: [Int], config: CreationClimateConfig? = nil) -> Surface {
        let cfg = config ?? .currentLegacy
        let longest = max(d.width, d.height)
        let columns = max(2, Int(jsRound(d.width / longest * 192))), rows = max(2, Int(jsRound(d.height / longest * 192)))
        let heights = sampleHeights(d, elevations, columns, rows), climate = grid(heights, columns, rows, config: cfg)
        let precipitation = d.points.map { p in climate.precipitation[min(rows - 1, Int((p.1 / d.height * Double(rows)).rounded(.down))) * columns + min(columns - 1, Int((p.0 / d.width * Double(columns)).rounded(.down)))] }
        // 网页 deriveFmsBiomeSurface 逐点气温不带气温偏移（recoveredTemperature 默认 offset 0）。
        let temperatures = elevations.indices.map { i in Int8(Climate.temperature(height: Double(min(100, max(0, elevations[i]))), latitude: cfg.north - d.points[i].1 / d.height * (cfg.north - cfg.south), offset: 0)) }
        let r = rivers(d, elevations, precipitation)
        let ids = elevations.indices.map { i -> UInt8 in
            var sum = Double(precipitation[i]) + (r.riverIds[i] != 0 ? max(Double(r.flux[i]) / 10, 2) : 0), n = 1.0
            for j in d.neighbors[i] where elevations[j] >= 20 { sum += Double(precipitation[j]); n += 1 }
            let moisture = jsRound(4 + sum / n)
            return UInt8(biome(moisture: moisture, temperature: Int(temperatures[i]), height: Double(elevations[i]), hasRiver: r.riverIds[i] != 0))
        }
        return Surface(ids: ids, precipitation: precipitation, temperatures: temperatures, rivers: r)
    }

    // MARK: - v17.2.0 真实树状流域水系引擎（Priority-Flood + 融雪汇流 + Strahler 分级支流 + 湖泊与内流盆地）

    public struct RiverBranch: Sendable {
        public let id: Int
        /// 父干流编号（主干道为 0，支流为所汇入父河的 id）。
        public let parentId: Int
        /// Strahler 河道等级（1=二级溪流，2=一级支流，3+=大江干流）。
        public let strahlerOrder: Int
        /// 沿流向有序的网格单元列表（源头 → 汇口/入海口/尾闾湖）。
        public let cells: [Int]
        /// 每个单元对应的累积流域汇水量。
        public let fluxes: [Double]
        public let isTributary: Bool
        public let isEndorheic: Bool
        public let mouthIsOcean: Bool
        /// 若为支流，记录所汇入干流在交汇处的下游方向向量，供切线平滑汇合使用。
        public let confluenceDir: (Double, Double)?
    }

    public struct LakeCluster: Sendable {
        public let id: Int
        public let cells: [Int]
        public let center: (Double, Double)
        public let radius: Double
        public let isSalt: Bool
        public let outletCell: Int?
    }

    public struct Hydrology: Sendable {
        public let branches: [RiverBranch]
        public let lakes: [LakeCluster]
        public let flux: [Double]
        public let strahler: [UInt8]
        public let riverMask: [Bool]
        public let majorRiverMask: [Bool]
        public let riverIdByCell: [Int]
    }

    /// 轻量二叉最小堆（用于 Priority-Flood 洼地填充，保证 O(N log N) 确定性路由）。
    private struct FloodHeap {
        struct Entry { let key: Double; let cell: Int }
        var data: [Entry] = []
        var isEmpty: Bool { data.isEmpty }

        mutating func push(_ key: Double, _ cell: Int) {
            data.append(Entry(key: key, cell: cell))
            var i = data.count - 1
            while i > 0 {
                let p = (i - 1) >> 1
                if data[i].key < data[p].key || (data[i].key == data[p].key && data[i].cell < data[p].cell) {
                    data.swapAt(i, p)
                    i = p
                } else {
                    break
                }
            }
        }

        mutating func pop() -> Entry {
            let top = data[0]
            let last = data.removeLast()
            if !data.isEmpty {
                data[0] = last
                var i = 0
                let count = data.count
                while true {
                    let l = (i << 1) + 1
                    let r = l + 1
                    var s = i
                    if l < count && (data[l].key < data[s].key || (data[l].key == data[s].key && data[l].cell < data[s].cell)) { s = l }
                    if r < count && (data[r].key < data[s].key || (data[r].key == data[s].key && data[r].cell < data[s].cell)) { s = r }
                    if s == i { break }
                    data.swapAt(i, s)
                    i = s
                }
            }
            return top
        }
    }

    /// v17.2.0 真实树状水系计算：
    /// 1. Priority-Flood 确定性洼地填充，保证每块陆地单调顺坡排水，并识别淡水构造湖与内流盐湖；
    /// 2. 降雨 + 高海拔融雪累加真实流域汇水量；
    /// 3. 计算 Strahler 河道等级，完整保留主干道、一级支流与二级溪流树状拓扑及切线汇合方向。
    public static func realisticHydrology(
        points: [(Double, Double)],
        neighbors: [[Int]],
        elevations: [Int],
        precipitation: [UInt8],
        width: Double,
        height: Double
    ) -> Hydrology {
        let count = min(points.count, min(neighbors.count, elevations.count))
        guard count > 0 else {
            return Hydrology(branches: [], lakes: [], flux: [], strahler: [], riverMask: [], majorRiverMask: [], riverIdByCell: [])
        }
        let precipCount = precipitation.count
        var visited = [Bool](repeating: false, count: count)
        var filled = [Double](repeating: 0.0, count: count)
        var downhill = [Int](repeating: -1, count: count)
        var depressionDepth = [Double](repeating: 0.0, count: count)
        var heap = FloodHeap()
        heap.data.reserveCapacity(count / 4)

        // 1. 识别海洋边界与图幅边缘排水口
        for i in 0..<count {
            let h = elevations[i]
            if h < 20 {
                visited[i] = true
                filled[i] = Double(h)
                continue
            }
            var bestOcean = -1
            var bestD2 = Double.infinity
            for nb in neighbors[i] where nb < count && elevations[nb] < 20 {
                let dx = points[i].0 - points[nb].0, dy = points[i].1 - points[nb].1
                let d2 = dx * dx + dy * dy
                if d2 < bestD2 { bestD2 = d2; bestOcean = nb }
            }
            if bestOcean >= 0 {
                visited[i] = true
                filled[i] = Double(h)
                downhill[i] = bestOcean
                heap.push(filled[i], i)
            }
        }
        // 纯陆地图（无海岸）时以四边陆地作为外流排水口
        if heap.isEmpty {
            let edgeMargin = max(8.0, min(width, height) * 0.015)
            for i in 0..<count where elevations[i] >= 20 {
                let p = points[i]
                if p.0 <= edgeMargin || p.1 <= edgeMargin || p.0 >= width - edgeMargin || p.1 >= height - edgeMargin {
                    visited[i] = true
                    filled[i] = Double(elevations[i])
                    downhill[i] = -2 // 图幅边界外流
                    heap.push(filled[i], i)
                }
            }
        }

        // 2. Priority-Flood 确定性洼地填平与顺坡指针建立
        let eps = 1e-4
        while !heap.isEmpty {
            let cur = heap.pop()
            let u = cur.cell
            let hu = filled[u]
            for v in neighbors[u] where v < count && !visited[v] && elevations[v] >= 20 {
                visited[v] = true
                let rawH = Double(elevations[v])
                if rawH <= hu {
                    filled[v] = hu + eps
                    depressionDepth[v] = hu - rawH
                } else {
                    filled[v] = rawH
                }
                downhill[v] = u
                heap.push(filled[v], v)
            }
        }

        // 细化顺坡方向：在严格低于自身 `filled` 的邻格中选最陡坡降方向（提升山谷贴合度）
        for i in 0..<count where elevations[i] >= 20 && downhill[i] >= 0 && elevations[downhill[i]] >= 20 {
            let hi = filled[i]
            var bestNb = downhill[i]
            var bestSlope = -1.0
            for nb in neighbors[i] where nb < count {
                let drop = hi - filled[nb]
                if drop <= 0 { continue }
                let dist = max(1e-3, hypot(points[i].0 - points[nb].0, points[i].1 - points[nb].1))
                let slope = drop / dist
                if slope > bestSlope {
                    bestSlope = slope
                    bestNb = nb
                }
            }
            downhill[i] = bestNb
        }

        // 3. 降雨 + 高山融雪流域汇水累积（由高到低确定性排序）
        let landCells = (0..<count).filter { elevations[$0] >= 20 }.sorted { a, b in
            if filled[a] != filled[b] { return filled[a] > filled[b] }
            return a < b
        }
        var flux = [Double](repeating: 0.0, count: count)
        for i in landCells {
            let pVal = i < precipCount ? Double(precipitation[i]) : 12.0
            let h = elevations[i]
            let snowmelt = h >= 62 ? Double(h - 58) * 0.42 : 0.0
            let hillRunoff = h >= 44 ? 1.15 : 0.85
            flux[i] += max(0.8, (pVal * 0.58 + snowmelt + 1.4) * hillRunoff)
            let target = downhill[i]
            if target >= 0 && target < count && elevations[target] >= 20 {
                flux[target] += flux[i]
            }
        }

        // 4. v39.0.1 识别内陆淡水湖、狭长裂谷湖与尾闾咸水湖（各向异性河谷优先洪泛，打破 42 格各向同性圆团）
        let densityScale = max(0.75, Double(count) / 20000.0)
        let streamThreshold = 46.0 * densityScale
        var lakeVisited = [Bool](repeating: false, count: count)
        var lakes = [LakeCluster]()
        var endorheicSinkCells = Set<Int>()
        let minLakeCells = max(5, Int((5.0 * densityScale).rounded()))

        for i in landCells where depressionDepth[i] >= 2.8 && !lakeVisited[i] && flux[i] >= streamThreshold * 0.36 && lakes.count < 18 {
            // 按确定性哈希赋予多样湖泊尺寸档位与裂谷主轴方向：高山小湖 / 盆地中湖 / 罕见大裂谷湖（最高 125*density 格）
            let seedH = UInt32(truncatingIfNeeded: i &* 2654435761 ^ 0x9E3779B9)
            let tierRoll = seedH % 10
            let rawCap: Double = tierRoll == 0 ? 125.0 : (tierRoll <= 3 ? 68.0 : 34.0)
            let maxLakeCells = max(20, Int((rawCap * densityScale).rounded()))
            let axisAng = Double(seedH & 0xFF) / 256.0 * Double.pi
            let axisX = cos(axisAng), axisY = sin(axisAng)
            let originX = points[i].0, originY = points[i].1

            var q = [Int]()
            q.reserveCapacity(min(maxLakeCells, 160))
            var frontier: [(cell: Int, score: Double)] = [(i, 0.0)]
            lakeVisited[i] = true
            var maxDepth = depressionDepth[i]
            var outlet: Int? = nil
            var bestOutletFlux = -1.0
            while !frontier.isEmpty && q.count < maxLakeCells {
                // 优先淹没更深且顺着河谷/裂谷轴线延伸的洼地（小前沿直接线性选优，确定性零抖动）
                var bestIdx = 0
                for fi in 1..<frontier.count where frontier[fi].score < frontier[bestIdx].score {
                    bestIdx = fi
                }
                let u = frontier.remove(at: bestIdx).cell
                q.append(u)
                if depressionDepth[u] > maxDepth { maxDepth = depressionDepth[u] }
                for nb in neighbors[u] where nb < count && elevations[nb] >= 20 {
                    let nbDep = depressionDepth[nb]
                    if nbDep >= 1.35 && !lakeVisited[nb] {
                        lakeVisited[nb] = true
                        let dx = points[nb].0 - originX, dy = points[nb].1 - originY
                        let along = abs(dx * axisX + dy * axisY)
                        let cross = abs(-dx * axisY + dy * axisX)
                        // 沿主轴阻力低、横切阻力高 + 优先低洼深谷 + 保留偶发高丘作天然湖心岛
                        let jitter = Double((UInt32(truncatingIfNeeded: nb &* 2246822519) >> 16) & 0xFF) / 255.0
                        let sc = Double(elevations[nb]) * 0.55 - nbDep * 1.45 + cross * 0.24 + along * 0.06 + jitter * 1.6
                        frontier.append((nb, sc))
                    } else if nbDep < 1.35 && filled[nb] <= filled[u] + 0.02 && flux[u] > bestOutletFlux {
                        bestOutletFlux = flux[u]
                        outlet = nb
                    }
                }
            }
            if q.count >= minLakeCells {
                var sx = 0.0, sy = 0.0
                for c in q { sx += points[c].0; sy += points[c].1 }
                let cx = sx / Double(q.count), cy = sy / Double(q.count)
                var maxR = 2.0
                for c in q {
                    let d = hypot(points[c].0 - cx, points[c].1 - cy)
                    if d > maxR { maxR = d }
                }
                let avgPrecip = q.reduce(0.0) { $0 + ($1 < precipCount ? Double(precipitation[$1]) : 10.0) } / Double(q.count)
                let isSalt = (maxDepth >= 7.5 && avgPrecip < 12.0) || outlet == nil
                let lake = LakeCluster(id: lakes.count + 1, cells: q, center: (cx, cy), radius: maxR, isSalt: isSalt, outletCell: isSalt ? nil : outlet)
                lakes.append(lake)
                if isSalt {
                    for c in q { endorheicSinkCells.insert(c) }
                }
            }
        }

        // 5. 构建严格有向河网与 Strahler 河道分级
        var upstreams = [[Int]](repeating: [], count: count)
        var isRiverCell = [Bool](repeating: false, count: count)
        for i in landCells where flux[i] >= streamThreshold {
            isRiverCell[i] = true
            let to = downhill[i]
            if to >= 0 && to < count && elevations[to] >= 20 && !endorheicSinkCells.contains(i) {
                upstreams[to].append(i)
            }
        }
        var strahler = [UInt8](repeating: 0, count: count)
        for i in landCells where isRiverCell[i] {
            let ups = upstreams[i].filter { isRiverCell[$0] }
            if ups.isEmpty {
                strahler[i] = 1
            } else {
                var maxOrd: UInt8 = 0
                var maxCnt = 0
                for u in ups {
                    let o = strahler[u]
                    if o > maxOrd { maxOrd = o; maxCnt = 1 }
                    else if o == maxOrd { maxCnt += 1 }
                }
                strahler[i] = maxCnt >= 2 ? min(5, maxOrd + 1) : maxOrd
            }
        }

        // 6. 提取完整树状干流 + 一/二级支流（主干优先延续最大汇水量上游，其余上游作为独立支流顺滑接入交汇点）
        // 为每个河道细胞确定「主延续上游」与「支流入口」
        var mainUpstream = [Int](repeating: -1, count: count)
        for i in landCells where isRiverCell[i] {
            let ups = upstreams[i].filter { isRiverCell[$0] }
            guard !ups.isEmpty else { continue }
            var best = ups[0]
            for u in ups.dropFirst() {
                if flux[u] > flux[best] || (flux[u] == flux[best] && u < best) { best = u }
            }
            mainUpstream[i] = best
        }

        // 寻找所有出流口（入海口、边界面或内流咸水湖口），按总汇水量降序优先提取大江主干，再递归提取各级支流
        var mouthCells = [Int]()
        for i in landCells where isRiverCell[i] {
            let to = downhill[i]
            let isOceanMouth = (to >= 0 && to < count && elevations[to] < 20)
            let isEdgeMouth = (to == -2)
            let isEndorheicMouth = endorheicSinkCells.contains(i)
            if isOceanMouth || isEdgeMouth || isEndorheicMouth {
                mouthCells.append(i)
            }
        }
        mouthCells.sort { a, b in
            if flux[a] != flux[b] { return flux[a] > flux[b] }
            return a < b
        }

        var branches = [RiverBranch]()
        var cellBranchId = [Int](repeating: 0, count: count)
        var visitedRiver = [Bool](repeating: false, count: count)
        let maxBranches = min(135, max(45, Int((78.0 * sqrt(densityScale)).rounded())))
        let minTrunkLen = max(4, Int((4.0 * sqrt(densityScale)).rounded()))
        let minTribLen = max(3, Int((3.0 * sqrt(densityScale)).rounded()))

        func traceUp(from endCell: Int, parentId: Int, confluenceCell: Int?, depth: Int) {
            guard branches.count < maxBranches, depth <= 3 else { return }
            var revCells = [Int]()
            var cur = endCell
            var guardSteps = 0
            while cur >= 0 && cur < count && isRiverCell[cur] && !visitedRiver[cur] && guardSteps < 2000 {
                guardSteps += 1
                visitedRiver[cur] = true
                revCells.append(cur)
                let nextUp = mainUpstream[cur]
                if nextUp < 0 || visitedRiver[nextUp] { break }
                cur = nextUp
            }
            let minLen = parentId == 0 ? minTrunkLen : minTribLen
            guard revCells.count >= minLen else { return }

            var ordered = Array(revCells.reversed())
            var mouthIsOcean = false
            var isEndorheic = false
            var confDir: (Double, Double)? = nil

            if let joinCell = confluenceCell, joinCell >= 0 && joinCell < count {
                // 支流严格延伸至干流交汇格，并记录干流下游切向供平滑汇入
                ordered.append(joinCell)
                let downOfJoin = downhill[joinCell]
                if downOfJoin >= 0 && downOfJoin < count {
                    let dx = points[downOfJoin].0 - points[joinCell].0
                    let dy = points[downOfJoin].1 - points[joinCell].1
                    let len = hypot(dx, dy)
                    if len > 1e-5 { confDir = (dx / len, dy / len) }
                }
            } else {
                let to = downhill[endCell]
                if to >= 0 && to < count && elevations[to] < 20 {
                    ordered.append(to) // 携带精确入海邻格用于海岸线中点精准裁切
                    mouthIsOcean = true
                } else if to == -2 {
                    ordered.append(-1)
                } else if endorheicSinkCells.contains(endCell) {
                    isEndorheic = true
                }
            }

            let branchId = branches.count + 1
            var branchFlux = [Double]()
            branchFlux.reserveCapacity(ordered.count)
            var maxOrder = 1
            for c in ordered {
                if c >= 0 && c < count {
                    branchFlux.append(flux[c])
                    if Int(strahler[c]) > maxOrder { maxOrder = Int(strahler[c]) }
                    if cellBranchId[c] == 0 && elevations[c] >= 20 { cellBranchId[c] = branchId }
                } else {
                    branchFlux.append(branchFlux.last ?? streamThreshold)
                }
            }
            branches.append(RiverBranch(
                id: branchId,
                parentId: parentId,
                strahlerOrder: maxOrder,
                cells: ordered,
                fluxes: branchFlux,
                isTributary: parentId != 0,
                isEndorheic: isEndorheic,
                mouthIsOcean: mouthIsOcean,
                confluenceDir: confDir
            ))

            // 沿当前干流按汇水量降序递归提取所有合格支流（真正呈现树状分叉水系！）
            var tribSeeds = [(seed: Int, join: Int, q: Double)]()
            for c in ordered where c >= 0 && c < count && elevations[c] >= 20 {
                for u in upstreams[c] where isRiverCell[u] && !visitedRiver[u] {
                    tribSeeds.append((u, c, flux[u]))
                }
            }
            tribSeeds.sort { a, b in
                if a.q != b.q { return a.q > b.q }
                return a.seed < b.seed
            }
            let maxTribsForBranch = parentId == 0 ? 7 : 3
            var addedTribs = 0
            for ts in tribSeeds {
                if addedTribs >= maxTribsForBranch || branches.count >= maxBranches { break }
                if !visitedRiver[ts.seed] {
                    let beforeCount = branches.count
                    traceUp(from: ts.seed, parentId: branchId, confluenceCell: ts.join, depth: depth + 1)
                    if branches.count > beforeCount { addedTribs += 1 }
                }
            }
        }

        for m in mouthCells where !visitedRiver[m] {
            if branches.count >= maxBranches { break }
            traceUp(from: m, parentId: 0, confluenceCell: nil, depth: 0)
        }

        var riverMask = [Bool](repeating: false, count: count)
        var majorRiverMask = [Bool](repeating: false, count: count)
        for br in branches {
            let isMajor = (!br.isTributary && br.strahlerOrder >= 2) || br.strahlerOrder >= 3
            for c in br.cells where c >= 0 && c < count && elevations[c] >= 20 {
                riverMask[c] = true
                if isMajor { majorRiverMask[c] = true }
            }
        }
        return Hydrology(
            branches: branches,
            lakes: lakes,
            flux: flux,
            strahler: strahler,
            riverMask: riverMask,
            majorRiverMask: majorRiverMask,
            riverIdByCell: cellBranchId
        )
    }
}
