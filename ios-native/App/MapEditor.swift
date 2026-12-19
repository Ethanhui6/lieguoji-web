import SwiftUI
import UIKit
import UniformTypeIdentifiers
import LieguojiCore

/// 自绘地图 2.0 — 全功能手绘山川、手绘州郡与划定列国工坊：
/// 1. 「山川」：13 种手绘笔刷（含区域 BFS「填充笔」+ 深海/浅海/内湖/平原/丘陵/高原/山脉/雪峰/群岛/抬高/压低/平滑），
///    支持「纯白海洋」「纯陆平原」「单岛起步」与全部随机模板，一键「依陆生景」（保留手绘海岸自动生成山脉/丘陵/雪峰/内陆湖/河流）、
///    「生山脉」「生内湖」「清空成海」与镜像对称绘图；
/// 2. 「州郡」：支持「自动划州」（四档预设与滑条）与「手绘州郡」（涂画州界、填充州域、吸管取州、新建州、整理边界、完整撤销重做），
///    玩家手绘的州界直接进入实机推演；
/// 3. 「列国」：支持「涂疆土」「区域填国（BFS 一键填满整片领土）」「移都城」「点地建国」「单州/连片」「山河重分」「删国」与完整撤销重做。
@MainActor final class MapEditor: ObservableObject {
    enum MirrorMode: String, CaseIterable, Identifiable {
        case none = "自由"
        case horizontal = "左右对称"
        case quad = "四象对称"
        var id: String { rawValue }
    }
    enum BaseCanvas: String, CaseIterable, Identifiable {
        case blankOcean = "纯白海洋（100% 空白手绘）"
        case blankPlain = "纯陆平原（从零雕海生山）"
        case singleIsland = "空白海洋（中心一座小岛）"
        var id: String { rawValue }
    }
    enum Tool: String, CaseIterable, Identifiable {
        case plain, hill, mountain, peak, lake, sea, trench, plateau, island, river, ridge, coast, fill, raise, lower, smooth
        var id: String { rawValue }
        var title: String {
            switch self {
            case .trench: return "深海"
            case .sea: return "浅海"
            case .lake: return "内湖"
            case .plain: return "平原"
            case .hill: return "丘陵"
            case .plateau: return "高原"
            case .mountain: return "山脉"
            case .peak: return "雪峰"
            case .island: return "群岛"
            case .river: return "河流笔"
            case .ridge: return "山脊笔"
            case .coast: return "雕岸笔"
            case .fill: return "填充笔"
            case .raise: return "抬高"
            case .lower: return "压低"
            case .smooth: return "平滑"
            }
        }
        /// 塑形笔刷的目标海拔（nil 表示相对增减／滤镜／填充／专业制图笔刷）。
        var target: Double? {
            switch self {
            case .trench: return 3.0
            case .sea: return 11.0
            case .lake: return 14.0
            case .plain: return 27.0
            case .hill: return 43.0
            case .plateau: return 55.0
            case .mountain: return 69.0
            case .peak: return 90.0
            case .island, .river, .ridge, .coast, .fill, .raise, .lower, .smooth: return nil
            }
        }
        var glyph: InkGlyph {
            switch self {
            case .trench: return .trench
            case .sea: return .sea
            case .lake: return .lake
            case .plain: return .plain
            case .hill: return .hill
            case .plateau: return .plateau
            case .mountain: return .mountain
            case .peak: return .peak
            case .island: return .island
            case .river: return .river
            case .ridge: return .ridge
            case .coast: return .coast
            case .fill: return .views
            case .raise: return .raise
            case .lower: return .lower
            case .smooth: return .smooth
            }
        }
        var swatch: Color {
            switch self {
            case .trench: return Color(red: 0.16, green: 0.29, blue: 0.52)
            case .sea: return Color(red: 0.27, green: 0.48, blue: 0.69)
            case .lake: return Color(red: 0.34, green: 0.65, blue: 0.72)
            case .plain: return Color(red: 0.76, green: 0.83, blue: 0.54)
            case .hill: return Color(red: 0.42, green: 0.64, blue: 0.34)
            case .plateau: return Color(red: 0.74, green: 0.62, blue: 0.38)
            case .mountain: return Color(red: 0.56, green: 0.44, blue: 0.28)
            case .peak: return Color(red: 0.86, green: 0.90, blue: 0.92)
            case .island: return Color(red: 0.52, green: 0.72, blue: 0.54)
            case .river: return Color(red: 0.25, green: 0.55, blue: 0.66)
            case .ridge: return Color(red: 0.48, green: 0.36, blue: 0.24)
            case .coast: return Color(red: 0.38, green: 0.58, blue: 0.60)
            case .fill: return Theme.seal
            case .raise, .lower, .smooth: return Theme.ink2
            }
        }
    }
    enum FillTarget: String, CaseIterable, Identifiable {
        case plain, hill, plateau, mountain, lake, sea, trench
        var id: String { rawValue }
        var title: String {
            switch self {
            case .plain: return "填平原"
            case .hill: return "填丘陵"
            case .plateau: return "填高原"
            case .mountain: return "填山脉"
            case .lake: return "填内湖"
            case .sea: return "填浅海"
            case .trench: return "填深海"
            }
        }
        var height: UInt8 {
            switch self {
            case .plain: return 27
            case .hill: return 43
            case .plateau: return 55
            case .mountain: return 70
            case .lake: return 14
            case .sea: return 11
            case .trench: return 4
            }
        }
    }
    enum Step { case terrain, provinces, nations }
    enum ProvinceMode: String, CaseIterable, Identifiable {
        case auto = "自动划州"
        case manual = "手绘州郡"
        var id: String { rawValue }
    }
    enum ProvinceTool: String, CaseIterable, Identifiable {
        case brush = "涂画州界"
        case fill = "填充州域"
        case pick = "吸管取州"
        var id: String { rawValue }
        var glyph: InkGlyph {
            switch self {
            case .brush: return .brush
            case .fill: return .views
            case .pick: return .locate
            }
        }
    }

    @Published var tool: Tool = .plain
    @Published var fillTarget: FillTarget = .plain
    @Published var mirror: MirrorMode = .none
    @Published var radius: Double = 34 { didSet { controller.brushRadius = radius } }
    @Published var strength = 1.0
    @Published var softness = 1.0
    @Published var protectCoast = false
    @Published var targetHeight = 27.0
    @Published var step: Step = .terrain
    @Published var provinces = 100
    @Published var nations = 8
    @Published var provinceMode: ProvinceMode = .auto
    @Published var provinceTool: ProvinceTool = .brush
    @Published var activeProvinceId: Int = 0
    @Published private(set) var provincePaletteIds: [Int] = []
    @Published private(set) var busy = false
    /// v38.7.3：首帧地形水系与空间桶索引改为离主线程异步构建，`ready == false` 时显示轻量勘绘提示且拦截画笔误触。
    @Published private(set) var ready = false
    @Published private(set) var canUndo = false
    @Published private(set) var canRedo = false
    @Published private(set) var canUndoProvince = false
    @Published private(set) var canRedoProvince = false
    @Published private(set) var canUndoNation = false
    @Published private(set) var canRedoNation = false
    @Published private(set) var landShare = 0.0
    @Published private(set) var plainShare = 0.0
    @Published private(set) var hillShare = 0.0
    @Published private(set) var mountainShare = 0.0
    @Published var message = ""
    /// 当前画布关联的真实历史底图分区与官方/工坊剧本（默认 `.custom`）。
    @Published var historicalRegion: HistoricalRegion = .custom
    @Published var activeHistoricalScenario: HistoricalScenario? = nil
    /// v17.9.0 参考临摹底图半透明叠层（#249：支持载入 MapChart 截图或手绘线稿半透明临摹）
    @Published var referenceImage: UIImage? = nil
    @Published var referenceOpacity: Double = 0.42
    @Published var referenceVisible: Bool = true

    let inputs: PreviewWorld.Inputs
    private(set) var seed: String
    private(set) var template: String
    /// 根据当前加载的 Voronoi 网格分辨率动态决定州郡上限（20K→480、60K→1600、120K→3200）与国家上限（80 国）。
    var maxProvinces: Int {
        let cells = inputs.grid.points.count
        if cells >= 90_000 { return 3200 }
        if cells >= 45_000 { return 1600 }
        return 480
    }
    let maxNations: Int = 80
    var meshTierLabel: String {
        let cells = inputs.grid.points.count
        if cells >= 90_000 { return "120K 史诗网格" }
        if cells >= 45_000 { return "60K 高精网格" }
        return "20K 标准网格"
    }
    private(set) var heights: [UInt8]
    private(set) var map: WorldMap
    /// 玩家在 Step 2 手绘模式下定制的逐格州郡编号（-1 表示海洋/未涂）；自动划州模式时为 nil。
    private(set) var customProvinceCells: [Int]?
    private let controller: MapController
    private var undo: [TerrainEdit] = [], redo: [TerrainEdit] = []
    private var strokeStart: [UInt8]?
    private var provinceUndo: [EditorPatch<Int>] = [], provinceRedo: [EditorPatch<Int>] = []
    private var provinceDirty = Set<Int>()
    private var previewPaletteValid = false
    private var provinceStrokeStart: [Int]?
    private var lastFlush = Date.distantPast
    private var dirty = Set<Int>()
    private let neighbors: [[Int]]
    private var buckets: [Int64: [Int]] = [:]
    private let bucket: Float = 24
    private var sculptSerial = 0

    init(inputs: PreviewWorld.Inputs, heights: [UInt8], seed: String, template: String, controller: MapController, deferInitialRecompute: Bool = false) {
        self.inputs = inputs; self.heights = heights; self.seed = seed; self.template = template; self.controller = controller
        self.neighbors = inputs.grid.neighbors
        // 轻量首帧占位底图（仅填充 quickColor，零气候/水系/海面主线程阻塞，毫秒级开窗）
        var placeholder = inputs.base
        let n = min(placeholder.cellCount, heights.count)
        placeholder.elevation = (0..<placeholder.cellCount).map { $0 < n ? Int16(heights[$0]) : 0 }
        var rgb = [UInt8](repeating: 0, count: placeholder.cellCount * 3)
        for c in 0..<n {
            let col = PreviewWorld.quickColor(Int(heights[c]))
            rgb[c * 3] = col.0; rgb[c * 3 + 1] = col.1; rgb[c * 3 + 2] = col.2
        }
        placeholder.biomeRGB = rgb
        placeholder.coast = []
        placeholder.rivers = []
        placeholder.meta.economy = nil
        placeholder.province = [Int32](repeating: -1, count: placeholder.cellCount)
        placeholder.meta.provinces = []; placeholder.meta.nations = []; placeholder.meta.cities = []; placeholder.meta.labels = []
        self.map = placeholder
        self.busy = true
        self.ready = false
        controller.brushRadius = radius
        measureLand()

        // 后台异步构建 20K–120K 空间桶索引，避免 @MainActor init 卡顿
        let sites = placeholder.sites
        let siteCount = n
        Task.detached(priority: .userInitiated) { [weak self] in
            var b = [Int64: [Int]]()
            b.reserveCapacity(max(64, siteCount / 12))
            for c in 0..<siteCount {
                let x = sites[c * 2], y = sites[c * 2 + 1]
                b[Int64(floor(x / 24)) << 32 | (Int64(floor(y / 24)) & 0xFFFF_FFFF), default: []].append(c)
            }
            let builtBuckets = b
            await MainActor.run {
                self?.buckets = builtBuckets
            }
        }
        if !deferInitialRecompute {
            recompute()
        }
    }

    /// 离主线程载入默认随机种子高程并刷新气候水系（避免 `openEditor` 在主线程同步算 60K/120K 地形）。
    func loadSeedHeightsAsync(citiesHint: Int) {
        computing += 1
        let ticket = computing
        let input = inputs, seedStr = seed, tmpl = template
        busy = true
        ready = false
        Task.detached(priority: .userInitiated) { [weak self] in
            let generated = PreviewWorld.cachedHeights(input, seed: seedStr, template: tmpl, citiesHint: citiesHint)
            let built = PreviewWorld.terrain(input, heights: generated).map
            await MainActor.run {
                guard let self, ticket == self.computing else { return }
                self.heights = generated
                self.map = built
                self.busy = false
                self.ready = true
                self.measureLand()
                self.show(built, sea: true)
            }
        }
    }

    private func measureLand() {
        var land = 0, plain = 0, hill = 0, mtn = 0
        for h in heights where h >= 20 {
            land += 1
            if h < 38 { plain += 1 }
            else if h < 60 { hill += 1 }
            else { mtn += 1 }
        }
        let total = Double(max(1, heights.count))
        landShare = Double(land) / total
        plainShare = Double(plain) / total
        hillShare = Double(hill) / total
        mountainShare = Double(mtn) / total
    }

    /// 查找距离世界坐标最近的 Voronoi 格编号（供填充笔与手绘州郡使用）。
    private func nearestCell(x px: Float, y py: Float) -> Int? {
        let bx0 = Int64(floor(px / bucket)), by0 = Int64(floor(py / bucket))
        var best = -1, bestD2: Float = .greatestFiniteMagnitude
        for dx in -2...2 {
            for dy in -2...2 {
                let key = (bx0 + Int64(dx)) << 32 | ((by0 + Int64(dy)) & 0xFFFF_FFFF)
                for c in buckets[key] ?? [] {
                    let rx = map.sites[c * 2] - px, ry = map.sites[c * 2 + 1] - py
                    let d2 = rx * rx + ry * ry
                    if d2 < bestD2 { bestD2 = d2; best = c }
                }
            }
        }
        return best >= 0 ? best : nil
    }

    // MARK: Step 1 山川绘制 & 区域填充笔

    private var strokeSerial = 0
    func stamp(x: Double, y: Double) {
        guard ready && !buckets.isEmpty else { return }
        if step == .provinces && provinceMode == .manual {
            stampProvince(x: x, y: y)
            return
        }
        guard step == .terrain else { return }
        if tool == .fill {
            // 填充笔仅在落笔瞬间触发一次 BFS 区域填充（避免拖拽重复触发）
            guard strokeStart == nil else { return }
            strokeStart = heights
            floodFillTerrain(x: Float(x), y: Float(y))
            return
        }
        if tool == .river {
            // 分支河流笔：落笔点作为河源，自动寻最陡谷道流向海洋或顺势汇入已有河道！
            guard strokeStart == nil else { return }
            strokeStart = heights
            strokeSerial &+= 1
            carveBranchingRiver(x: Float(x), y: Float(y))
            return
        }
        if strokeStart == nil { strokeStart = heights; strokeSerial &+= 1; lastBrushPt = nil }
        var centers: [(Float, Float)] = [(Float(x), Float(y))]
        let mw = map.width, mh = map.height
        if mirror == .horizontal || mirror == .quad { centers.append((mw - Float(x), Float(y))) }
        if mirror == .quad { centers.append((Float(x), mh - Float(y))); centers.append((mw - Float(x), mh - Float(y))) }
        let r = Float(radius)
        let dir: (Float, Float)
        if let prev = lastBrushPt {
            let dx = Float(x) - prev.0, dy = Float(y) - prev.1
            let len = hypot(dx, dy)
            dir = len > 0.5 ? (dx / len, dy / len) : (1, 0)
        } else {
            dir = (1, 0)
        }
        lastBrushPt = (Float(x), Float(y))
        for (px, py) in centers { stampOne(px: px, py: py, r: r, dir: dir) }
        if Date().timeIntervalSince(lastFlush) > 0.045 { flushQuick() }
    }

    private var lastBrushPt: (Float, Float)? = nil

    /// v17.2.0 分支河流笔：从落笔源头起自动向海/湖/低谷寻找顺坡谷道，沿途轻柔下切河谷使真实水系引擎必生分支干流。
    private func carveBranchingRiver(x px: Float, y py: Float) {
        guard let startCell = nearestCell(x: px, y: py), startCell < heights.count, heights[startCell] >= 20 else {
            message = "请在陆地或山坡上落笔以起笔河源"
            GameFeel.shared.notify(.warning)
            return
        }
        let n = heights.count
        // 先用 BFS 找到每个陆格到海洋的最短步距，引导河谷自然入海（杜绝陷入死洼）
        var seaDist = [Int](repeating: Int.max, count: n)
        var q = [Int]()
        q.reserveCapacity(n / 4)
        for i in 0..<n where heights[i] < 20 {
            seaDist[i] = 0
            q.append(i)
        }
        var head = 0
        while head < q.count {
            let u = q[head]; head += 1
            let nd = seaDist[u] + 1
            guard u < neighbors.count else { continue }
            for nb in neighbors[u] where nb < n && seaDist[nb] > nd {
                seaDist[nb] = nd
                q.append(nb)
            }
        }
        var cur = startCell
        var visited = Set<Int>([startCell])
        var path = [startCell]
        for step in 0..<260 {
            if heights[cur] < 20 { break }
            guard cur < neighbors.count else { break }
            var bestNb = -1
            var bestScore = Double.infinity
            let phase = sin(Double(step) * 0.55 + Double(strokeSerial)) * 1.4
            for nb in neighbors[cur] where nb < n && !visited.contains(nb) {
                let dSea = seaDist[nb] == Int.max ? 9999.0 : Double(seaDist[nb])
                let hScore = Double(heights[nb]) * 0.65 + dSea * 1.55 + phase * (nb % 2 == 0 ? 1.0 : -1.0)
                if hScore < bestScore {
                    bestScore = hScore
                    bestNb = nb
                }
            }
            if bestNb < 0 { break }
            cur = bestNb
            visited.insert(cur)
            path.append(cur)
        }
        guard path.count >= 3 else { return }
        // 沿河谷从源头到河口单调轻柔下切河床（保留陆地属性 h >= 21，河口处顺接海平）
        let startH = max(28, Int(heights[path[0]]))
        let total = max(1, path.count - 1)
        for (idx, c) in path.enumerated() where heights[c] >= 20 {
            let frac = Double(idx) / Double(total)
            let targetBed = max(21, Int((Double(startH) * (1.0 - frac * 0.72) + 21.0 * frac * 0.72).rounded()))
            let carved = UInt8(min(Int(heights[c]), max(21, targetBed - 2)))
            if carved != heights[c] {
                heights[c] = carved
                dirty.insert(c)
            }
            // 河谷两侧 1 环轻柔缓坡汇水，保证 Priority-Flood 自动锁定此道并汇集周边支流
            if c < neighbors.count {
                for nb in neighbors[c] where nb < n && heights[nb] >= 20 && !visited.contains(nb) {
                    let bankH = UInt8(min(Int(heights[nb]), max(Int(carved) + 2, Int(heights[nb]) - 4)))
                    if bankH != heights[nb] {
                        heights[nb] = bankH
                        dirty.insert(nb)
                    }
                }
            }
        }
        message = "已雕凿自然河谷（共 \(path.count) 节），松手即现真实分支河道"
        GameFeel.shared.notify(.success)
        flushQuick()
    }

    /// BFS 区域填充笔：点击任意海湾/大陆/内湖/地形区块，一键填满相连同域。
    private func floodFillTerrain(x px: Float, y py: Float) {
        guard let startCell = nearestCell(x: px, y: py), startCell < heights.count else { return }
        let startH = heights[startCell]
        let targetH = fillTarget.height
        func band(_ h: UInt8) -> Int {
            if h < 20 { return 0 } // 水域
            if h < 38 { return 1 } // 平原
            if h < 58 { return 2 } // 丘陵高原
            return 3               // 山脉雪峰
        }
        let startIsLand = startH >= 20
        let targetIsLand = targetH >= 20
        let startBand = band(startH)
        // 水→陆 或 陆→水 时按海陆整片连通域填充；陆→陆 时按同海拔地貌带填充
        let matchByLandOnly = (startIsLand != targetIsLand)
        var visited = [Bool](repeating: false, count: heights.count)
        var queue = [startCell]
        visited[startCell] = true
        var head = 0
        while head < queue.count {
            let cur = queue[head]; head += 1
            if heights[cur] != targetH {
                heights[cur] = targetH
                dirty.insert(cur)
            }
            guard cur < neighbors.count else { continue }
            for nb in neighbors[cur] where nb < heights.count && !visited[nb] {
                let nh = heights[nb]
                let matches = matchByLandOnly ? ((nh >= 20) == startIsLand) : ((nh >= 20) == startIsLand && band(nh) == startBand)
                if matches {
                    visited[nb] = true
                    queue.append(nb)
                }
            }
        }
        GameFeel.shared.notify(.success)
        flushQuick()
    }

    private func stampOne(px: Float, py: Float, r: Float, dir: (Float, Float) = (1, 0)) {
        let x0 = Int64(floor((px - r) / bucket)), x1 = Int64(floor((px + r) / bucket))
        let y0 = Int64(floor((py - r) / bucket)), y1 = Int64(floor((py + r) / bucket))
        var touched = [(Int, Float, Float, Float)]()
        for bx in x0...x1 { for by in y0...y1 {
            for c in buckets[bx << 32 | (by & 0xFFFF_FFFF)] ?? [] {
                let dx = map.sites[c * 2] - px, dy = map.sites[c * 2 + 1] - py, d2 = dx * dx + dy * dy
                if d2 <= r * r { touched.append((c, 1 - d2.squareRoot() / r, dx, dy)) }
            }
        } }
        for (c, falloff, dx, dy) in touched {
            let h = Double(heights[c])
            var target: Double? = tool.target == nil ? nil : targetHeight
            var delta = tool == .lower ? -3.5 : 3.5
            if tool == .island {
                target = nil
                var hash = UInt32(truncatingIfNeeded: c) &* 2654435761 ^ UInt32(truncatingIfNeeded: strokeSerial) &* 40503
                hash ^= hash >> 13; hash = hash &* 0x5bd1e995; hash ^= hash >> 15
                let cellNoise = Double(hash & 0xFF) / 255.0
                let cluster = sin(Double(map.sites[c * 2]) * 0.14 + Double(strokeSerial)) * cos(Double(map.sites[c * 2 + 1]) * 0.14 - Double(strokeSerial) * 0.7)
                delta = (cluster + (cellNoise - 0.5) * 0.55 > 0.12) ? (5.5 + cellNoise * 6.5) : -1.5
            } else if tool == .ridge {
                // v17.2.0 地质山脊笔：沿拖拽方向塑起尖锐主脊与两侧鱼骨状余脉坡面（仅抬升陆地不生硬造海岛）
                target = nil
                guard h >= 20 else { continue }
                let perp = abs(-dx * dir.1 + dy * dir.0) / max(1.0, r)
                let along = (dx * dir.0 + dy * dir.1) / max(1.0, r)
                let spine = max(0.0, 1.0 - Double(perp) * 2.15)
                let spur = max(0.0, sin(Double(along) * 7.5 + Double(strokeSerial)) * (1.0 - Double(perp)))
                let lift = (spine * spine * 9.5 + spur * 3.8)
                delta = h < 92 ? lift : 0.4
            } else if tool == .coast {
                // v17.2.0 自然海岸雕琢笔：仅对海岸过渡带施加有机峡湾与海岬微雕，不破坏内陆山峰
                target = nil
                guard h >= 10 && h <= 38 else { continue }
                let sx = Double(map.sites[c * 2]), sy = Double(map.sites[c * 2 + 1])
                let fjord = sin(sx * 0.18 + Double(strokeSerial) * 1.1) * cos(sy * 0.17 - Double(strokeSerial) * 0.8)
                    + sin((sx + sy) * 0.31) * 0.45
                delta = fjord * 5.2
            } else if tool == .smooth {
                let ns = neighbors.indices.contains(c) ? neighbors[c] : []
                target = nil
                delta = ns.isEmpty ? 0 : (ns.reduce(0.0) { $0 + Double(heights[$1]) } / Double(ns.count) - h) * 0.5
            }
            let protect = (tool == .lake || tool == .trench || tool == .coast) ? false : protectCoast
            let v = TerrainBrush.height(current: h, target: target, delta: delta, falloff: Double(falloff),
                                        strength: strength, softness: softness, protectCoast: protect)
            if v != heights[c] { heights[c] = v; dirty.insert(c) }
        }
    }

    /// 依陆生景：保留手绘海岸轮廓，一键在已绘陆地上自动生成山脉、丘陵、雪峰、内陆淡水湖与河流气候！
    func autoSculpt(mode: PreviewWorld.AutoSculptMode) {
        guard landShare >= 0.01 else {
            message = "请先在海面上画出陆地轮廓，再使用「依陆生景」"
            GameFeel.shared.notify(.warning)
            return
        }
        pushTerrainUndo(heights)
        sculptSerial &+= 1
        let sculptSeed = "\(seed)|sculpt|\(sculptSerial)"
        heights = PreviewWorld.autoSculptTerrain(graph: inputs.grid, heights: heights, seed: sculptSeed, mode: mode)
        customProvinceCells = nil
        message = mode == .full ? "已依手绘海岸自动生成山脉、丘陵、雪峰与内陆湖" : (mode == .mountains ? "已在陆地腹地生成自然山脉脊线" : "已在内陆盆地雕琢淡水湖泊")
        GameFeel.shared.notify(.success)
        measureLand(); recompute()
    }

    /// 快捷雕琢：纵贯中央海峡或中央环陆内海。
    func carveStrait(inlandSea: Bool) {
        pushTerrainUndo(heights)
        let w = map.width, h = map.height
        for c in 0..<min(heights.count, map.cellCount) {
            let x = map.sites[c * 2], y = map.sites[c * 2 + 1]
            if inlandSea {
                let nx = (x - w * 0.5) / (w * 0.25), ny = (y - h * 0.5) / (h * 0.23)
                let d = (nx * nx + ny * ny).squareRoot()
                if d < 0.92 { heights[c] = UInt8(max(4, min(16, Int(4 + d * 12)))) }
                else if d < 1.38 { heights[c] = max(heights[c], UInt8(min(54, Int(28 + (1.38 - d) * 36)))) }
            } else {
                let bend = sin(y / max(1, h) * .pi * 2.2) * w * 0.055
                let dist = abs(x - (w * 0.5 + bend))
                if dist < w * 0.055 { heights[c] = UInt8(max(4, Int(5 + dist / (w * 0.055) * 11))) }
            }
        }
        customProvinceCells = nil
        GameFeel.shared.tap()
        measureLand(); recompute()
    }

    private func flushQuick() {
        lastFlush = Date()
        guard !dirty.isEmpty else { return }
        for c in dirty where c < map.cellCount {
            map.elevation[c] = Int16(heights[c])
            let q = PreviewWorld.quickColor(Int(heights[c]))
            map.biomeRGB[c * 3] = q.0; map.biomeRGB[c * 3 + 1] = q.1; map.biomeRGB[c * 3 + 2] = q.2
        }
        dirty.removeAll()
        show(map, sea: false)
    }

    func endStroke() {
        if step == .nations { finishNationStroke(); return }
        if step == .provinces && provinceMode == .manual {
            endProvinceStroke()
            return
        }
        guard let start = strokeStart else { return }
        strokeStart = nil
        flushQuick()
        if start != heights {
            pushTerrainUndo(start, stroke: true)
            customProvinceCells = nil
            writeDraft()
        }
        measureLand()
        recompute()
    }

    private var draftMesh = ""
    private var editRevision = 0
    private var pendingLayout: EditorDraft?
    @Published var previousDraft: EditorDraft?

    func checkForDraft() async {
        guard ready, draftMesh.isEmpty else { return }
        let sites = inputs.base.sites, count = heights.count
        let revision = editRevision
        let mesh = await Task.detached(priority: .utility) { EditorDraft.meshID(sites, count: count) }.value
        draftMesh = mesh
        if revision != 0 { writeDraft(); return }
        let saved = await EditorDraftStore.shared.read(mesh: mesh, count: count)
        guard !Task.isCancelled, revision == editRevision,
              saved?.scenario?.id == activeHistoricalScenario?.id || activeHistoricalScenario == nil else { return }
        previousDraft = saved
    }

    private func writeDraft() {
        guard ready, pendingLayout == nil else { return }
        editRevision &+= 1
        guard !draftMesh.isEmpty else { return }
        let draft = EditorDraft(schema: 1, date: Date(), mesh: draftMesh, seed: seed, template: template,
                                heights: Data(heights), provinces: provinces, nations: nations, provinceCells: customProvinceCells,
                                owners: step == .nations ? owners : [], capitals: step == .nations ? seeds : [],
                                selected: selected, stage: step == .terrain ? 0 : (step == .provinces ? 1 : 2),
                                region: historicalRegion, scenario: activeHistoricalScenario)
        EditorDraftStore.shared.enqueue(draft) { [weak self] in
            Task { @MainActor [weak self] in self?.message = "草稿未能写入，请检查可用空间。" }
        }
    }

    func restoreDraft(_ draft: EditorDraft) {
        guard draft.valid(id: draftMesh, count: heights.count) else { message = "草稿网格已变化，保留当前画布。"; return }
        releasePaint()
        computing &+= 1
        seed = draft.seed; template = draft.template
        heights = Array(draft.heights)
        nations = draft.nations; provinces = min(maxProvinces, draft.provinces)
        customProvinceCells = draft.provinceCells
        historicalRegion = draft.region
        activeHistoricalScenario = draft.scenario
        controller.activeHistoricalRegion = draft.region == .custom ? "" : draft.region.rawValue
        strokeStart = nil; provinceStrokeStart = nil; nationStart = nil
        dirty.removeAll(); provinceDirty.removeAll()
        undo.removeAll(); redo.removeAll()
        provinceUndo.removeAll(); provinceRedo.removeAll()
        nationUndo.removeAll(); nationRedo.removeAll()
        canUndo = false; canRedo = false; canUndoProvince = false; canRedoProvince = false
        canUndoNation = false; canRedoNation = false
        step = draft.stage == 0 ? .terrain : .provinces
        provinceMode = customProvinceCells == nil ? .auto : .manual
        controller.mode = step == .terrain ? .terrain : .political
        controller.terrainBrush = step == .terrain || provinceMode == .manual
        if provinceMode == .manual { refreshProvincePalette() }
        pendingLayout = draft.stage == 2 ? draft : nil
        measureLand()
        recompute()
    }

    private func finishDraftLayout() {
        guard let draft = pendingLayout else { return }
        pendingLayout = nil
        guard draft.owners.count == map.meta.provinces.count else {
            message = "已恢复山川与州界。州郡数量已变化，请重新校对都城和归属。"
            return
        }
        toNations()
        guard step == .nations else { return }
        owners = draft.owners; seeds = draft.capitals; selected = draft.selected
        controller.paintNation = selected
        applyLayout()
        message = "已恢复上次编辑的地形、州界、列国与都城。"
    }

    private struct TerrainEdit {
        let patch: EditorPatch<UInt8>
        let provinceCells: [Int]?
        let region: HistoricalRegion
        let scenario: HistoricalScenario?
        let activeRegion: String
        let mode: ProvinceMode
        let nations: Int
        let provinces: Int
    }

    private func terrainEdit(_ patch: EditorPatch<UInt8>) -> TerrainEdit {
        TerrainEdit(patch: patch, provinceCells: customProvinceCells, region: historicalRegion, scenario: activeHistoricalScenario,
                    activeRegion: controller.activeHistoricalRegion, mode: provinceMode, nations: nations, provinces: provinces)
    }

    private func restoreTerrain(_ edit: TerrainEdit) -> TerrainEdit {
        let inverse = terrainEdit(edit.patch.restore(&heights))
        customProvinceCells = edit.provinceCells
        historicalRegion = edit.region; activeHistoricalScenario = edit.scenario
        controller.activeHistoricalRegion = edit.activeRegion
        provinceMode = edit.mode
        refreshProvincePalette()
        controller.terrainBrush = step == .terrain || (step == .provinces && provinceMode == .manual)
        nations = edit.nations; provinces = edit.provinces
        resetProvinceHistory()
        GameFeel.shared.tap()
        measureLand()
        recompute()
        writeDraft()
        return inverse
    }

    private func resetProvinceHistory() {
        provinceUndo.removeAll(); provinceRedo.removeAll()
        provinceStrokeStart = nil; provinceDirty.removeAll()
        canUndoProvince = false; canRedoProvince = false
    }

    private func pushTerrainUndo(_ snapshot: [UInt8], stroke: Bool = false) {
        guard ready else { return }
        let patch: EditorPatch<UInt8> = stroke ? .init(from: snapshot, to: heights) : .replace(snapshot)
        undo.append(terrainEdit(patch))
        if undo.count > 40 { undo.removeFirst() }
        redo.removeAll()
        canUndo = true; canRedo = false
        controller.activeHistoricalRegion = ""
        resetProvinceHistory()
        if !stroke { Task { @MainActor [weak self] in self?.writeDraft() } }
    }

    func undoStroke() {
        guard let edit = undo.popLast() else { return }
        redo.append(restoreTerrain(edit))
        canUndo = !undo.isEmpty; canRedo = true
    }

    func redoStroke() {
        guard let edit = redo.popLast() else { return }
        undo.append(restoreTerrain(edit))
        canUndo = true; canRedo = !redo.isEmpty
    }


    // MARK: 一键地形与空白底图

    func shiftElevation(_ delta: Int) {
        pushTerrainUndo(heights)
        heights = heights.map { UInt8(max(2, min(98, Int($0) + delta))) }
        customProvinceCells = nil
        GameFeel.shared.tap()
        measureLand(); recompute()
    }

    /// v38.6.2（M3）：海平面升降整活（`delta > 0` 上升淹没低地，`delta < 0` 下降露出海峡陆桥），自动入撤销栈并播报淹没/露出格数。
    func applySeaLevelShift(_ delta: Int) {
        pushTerrainUndo(heights)
        let rep = GodPowersEngine.shiftSeaLevel(heights: heights, seaLevelDelta: delta)
        heights = rep.heights
        customProvinceCells = nil
        if rep.delta > 0 {
            message = "海平面上升 +\(rep.delta)：淹没 \(rep.submergedCells) 格低地（剩余陆地 \(rep.nextLandCells) 格）"
        } else if rep.delta < 0 {
            message = "海平面下降 \(rep.delta)：露出 \(rep.emergedCells) 格浅海陆桥（当前陆地 \(rep.nextLandCells) 格）"
        }
        GameFeel.shared.tap()
        measureLand(); recompute()
    }

    /// v38.6.2（M3）：一键重算生态、气候与水系河网（保留当前陆海地形轮廓与撤销栈）。
    func regenerateEcology() {
        pushTerrainUndo(heights)
        customProvinceCells = nil
        measureLand()
        recompute()
        message = "已按当前地形重新生成生物群系、气候与水系河网"
        GameFeel.shared.notify(.success)
    }

    /// v38.6.2（M3）：在地图中心或指定坐标炸出环形陨石坑与外缘山脊（支持撤销）。
    func applyMeteorCrater(centerX: Float? = nil, centerY: Float? = nil, radius: Float = 85) {
        let pts = inputs.grid.points
        guard pts.count == heights.count, !pts.isEmpty else { return }
        pushTerrainUndo(heights)
        let xs = pts.map { Float($0.0) }
        let ys = pts.map { Float($0.1) }
        let cx = centerX ?? (map.width * 0.5)
        let cy = centerY ?? (map.height * 0.5)
        heights = GodPowersEngine.carveMeteorCrater(heights: heights, xs: xs, ys: ys, centerX: cx, centerY: cy, radius: radius)
        customProvinceCells = nil
        message = "天降陨石：已在目标区域凿出环形陨石湖与隆起山脊"
        GameFeel.shared.notify(.warning)
        measureLand(); recompute()
    }

    func smoothWholeMap() {
        pushTerrainUndo(heights)
        var next = heights
        for c in 0..<min(heights.count, neighbors.count) {
            let ns = neighbors[c]; guard !ns.isEmpty else { continue }
            var sum = Int(heights[c]) * 2
            for nb in ns where nb < heights.count { sum += Int(heights[nb]) }
            next[c] = UInt8(max(0, min(100, sum / (ns.count + 2))))
        }
        heights = next; customProvinceCells = nil
        GameFeel.shared.tap()
        measureLand(); recompute()
    }

    /// v38.7.6：调用 `PixelHydrology` 内陆流功率水文侵蚀，自动雕刻真实河谷并锐化分水岭山脊（锁死海岸线，支持撤销）。
    func applyHydrologicErosion() {
        guard ready && !busy else { return }
        let snap = heights
        let cols = inputs.grid.cellsX, rows = inputs.grid.cellsY
        busy = true
        computing += 1
        let ticket = computing
        let input = inputs
        let activeRecipe = ContentPackRuntime.activeTerrainRecipe()
        let iters = max(1, min(6, activeRecipe?.erosionIterations ?? 2))
        let carve = Float(max(0.05, min(0.85, activeRecipe?.carveStrength ?? 0.34)))
        let ridge = Float(max(0.0, min(0.60, activeRecipe?.ridgeLift ?? 0.18)))
        let recipeTitle = activeRecipe?.title
        Task.detached(priority: .userInitiated) { [weak self] in
            let eroded = PixelHydrology.erodeGridHeights(snap, cols: cols, rows: rows, iterations: iters, carveStrength: carve, ridgeLift: ridge)
            let built = PreviewWorld.terrain(input, heights: eroded).map
            await MainActor.run {
                guard let self, ticket == self.computing else { return }
                self.pushTerrainUndo(snap)
                self.heights = eroded
                self.customProvinceCells = nil
                self.map = built
                self.busy = false
                self.ready = true
                self.measureLand()
                self.show(built, sea: true)
                self.message = recipeTitle.map { "已按「\($0)」完成水文雕谷：沿流域下切河谷并锐化山脊" }
                    ?? "已完成水文侵蚀雕谷：沿流域下切河谷并锐化山脊"
                GameFeel.shared.notify(.success)
            }
        }
    }

    func roughenCoasts() {
        pushTerrainUndo(heights)
        strokeSerial &+= 1
        var next = heights
        for c in 0..<heights.count {
            let h = Int(heights[c]); guard h >= 12 && h <= 82 else { continue }
            var hash = UInt32(truncatingIfNeeded: c) &* 2654435761 ^ UInt32(truncatingIfNeeded: strokeSerial) &* 40503
            hash ^= hash >> 13; hash = hash &* 0x5bd1e995; hash ^= hash >> 15
            next[c] = UInt8(max(2, min(98, h + Int(hash % 9) - 4)))
        }
        heights = next; customProvinceCells = nil
        GameFeel.shared.tap()
        measureLand(); recompute()
    }

    /// 切换空白底图（纯白海洋 / 纯陆平原 / 单岛起步）。
    func resetToBlank(_ canvas: BaseCanvas) {
        pushTerrainUndo(heights)
        historicalRegion = .custom
        activeHistoricalScenario = nil
        let n = inputs.grid.points.count
        switch canvas {
        case .blankOcean:
            heights = [UInt8](repeating: 6, count: n)
            tool = .plain; targetHeight = 27
            message = "已铺开纯白海洋底图，可直接用「平原」或「群岛」绘制大陆"
        case .blankPlain:
            heights = [UInt8](repeating: 28, count: n)
            tool = .sea; targetHeight = 11
            message = "已铺开纯陆平原底图，可雕凿海域与内湖，或点「依陆生景」造山"
        case .singleIsland:
            heights = Self.island(inputs: inputs, map: map)
            tool = .plain; targetHeight = 27
            message = "已重置为中心单岛底图"
        }
        customProvinceCells = nil
        GameFeel.shared.tap()
        measureLand(); recompute()
    }

    func reset(template: String?, seed: String) {
        pushTerrainUndo(heights)
        historicalRegion = .custom
        activeHistoricalScenario = nil
        if let template { heights = TerrainGenerator.generateRealistic(graph: inputs.grid, seed: seed, template: template) }
        else { heights = Self.island(inputs: inputs, map: map) }
        customProvinceCells = nil; message = ""
        GameFeel.shared.tap()
        measureLand(); recompute()
    }

    /// 套用真实历史地理底图（中国 / 欧洲 / 东亚日本 / 世界）。
    func applyHistoricalBasemap(_ region: HistoricalRegion) {
        pushTerrainUndo(heights)
        historicalRegion = region
        activeHistoricalScenario = nil
        heights = HistoricalBasemaps.generateHeights(region: region, graph: inputs.grid)
        customProvinceCells = nil
        controller.activeHistoricalRegion = (region != .custom) ? region.rawValue : ""
        message = "已铺展真实历史底图：\(region.title)（\(meshTierLabel)）"
        GameFeel.shared.notify(.success)
        measureLand(); recompute()
    }

    struct PreparedHistoricalScenario: Sendable {
        let scenario: HistoricalScenario
        let heights: [UInt8]
        let usesRegionalPlayfield: Bool
    }

    struct HistoricalScenarioLoadError: LocalizedError, Sendable {
        let message: String
        var errorDescription: String? { message + " 已保留原画布。" }
    }

    nonisolated static func prepareHistoricalScenario(
        _ scenario: HistoricalScenario, inputs: PreviewWorld.Inputs, cancelFlag: CancellationFlag? = nil
    ) -> Result<PreparedHistoricalScenario, HistoricalScenarioLoadError> {
        let count = inputs.grid.points.count
        guard count > 0, count == inputs.document.points.count, count == inputs.base.cellCount else {
            return .failure(.init(message: "当前地图的格数不一致。"))
        }
        let heights: [UInt8]
        let regional: Bool
        do {
            if let custom = try scenario.validatedCustomMap(document: inputs.document) {
                heights = custom.heights
                regional = false
            } else if scenario.usesRegionalCoastline {
                guard let field = RegionalPlayfield.prepare(scenario, document: inputs.document, cancelFlag: cancelFlag) else {
                    return .failure(.init(message: "「\(scenario.title)」的\(scenario.region.title)底图暂不可用。"))
                }
                heights = field.heights
                regional = true
            } else {
                heights = scenario.regionalHeights(document: inputs.document)
                regional = false
            }
        } catch {
            return .failure(.init(message: error.localizedDescription))
        }
        guard heights.count == count else { return .failure(.init(message: "地形与当前地图大小不符。")) }
        return .success(.init(scenario: scenario, heights: heights, usesRegionalPlayfield: regional))
    }

    private var pendingImport: CancellationFlag?

    func applyHistoricalScenario(_ scenario: HistoricalScenario) {
        pendingImport?.cancel()
        let flag = CancellationFlag(), revision = editRevision, input = inputs
        let oldWorld = controller.activeWorldID, generation = computing
        pendingImport = flag
        Task { @MainActor [weak self] in
            let result = await Task.detached(priority: .userInitiated) {
                MapEditor.prepareHistoricalScenario(scenario, inputs: input, cancelFlag: flag)
            }.value
            guard let self, self.pendingImport === flag, !flag.isCancelled else { return }
            self.pendingImport = nil
            guard self.controller.activeWorldID == oldWorld, generation == self.computing,
                  revision == self.editRevision, self.strokeStart == nil, self.provinceStrokeStart == nil else { return }
            switch result {
            case .success(let ready):
                self.installHistoricalScenario(ready, initial: false)
            case .failure(let problem):
                self.message = problem.localizedDescription
                GameFeel.shared.notify(.warning)
            }
        }
    }

    func installHistoricalScenario(_ resolved: PreparedHistoricalScenario, initial: Bool) {
        let scenario = resolved.scenario
        if !initial { pushTerrainUndo(heights) }
        historicalRegion = scenario.region
        activeHistoricalScenario = scenario
        heights = resolved.heights
        nations = max(2, min(maxNations, scenario.nations.count))
        provinces = max(nations, min(maxProvinces, scenario.provinceCount))
        customProvinceCells = scenario.customProvinceCells
        if customProvinceCells != nil {
            provinceMode = .manual
            refreshProvincePalette()
            controller.terrainBrush = step == .terrain || step == .provinces
        } else if customProvinceCells == nil, provinceMode == .manual {
            provinceMode = .auto
            controller.terrainBrush = (step == .terrain)
        }
        controller.activeHistoricalRegion = resolved.usesRegionalPlayfield
            ? scenario.region.rawValue
            : ""
        message = "已载入剧本「\(scenario.title)」（\(scenario.region.title) · \(scenario.yearDisplayText) · \(meshTierLabel)）"
        GameFeel.shared.notify(.success)
        measureLand(); recompute()
    }

    func randomizeCurrentTemplate() {
        reset(template: template, seed: String(UInt32.random(in: 0...UInt32.max)))
    }

    static func island(inputs: PreviewWorld.Inputs, map: WorldMap) -> [UInt8] {
        let n = inputs.grid.points.count, w = map.width, h = map.height
        return (0..<n).map { c in
            guard c < map.cellCount else { return 6 }
            let dx = (map.sites[c * 2] - w / 2) / (w * 0.16), dy = (map.sites[c * 2 + 1] - h / 2) / (h * 0.16), d = dx * dx + dy * dy
            return d < 1 ? UInt8(26 + 14 * (1 - d)) : 6
        }
    }

    // MARK: Step 2 手绘州郡（自由涂画州界 + 区域填充 + 吸管 + 新建州 + 撤销重做）

    func setProvinceMode(_ mode: ProvinceMode) {
        guard provinceMode != mode else { return }
        provinceMode = mode
        message = ""
        if mode == .manual {
            // 将当前预览图的州郡归属快照进可手绘格网
            if customProvinceCells == nil || customProvinceCells?.count != heights.count {
                var cells = [Int](repeating: -1, count: heights.count)
                let limit = min(heights.count, map.province.count)
                for c in 0..<limit where heights[c] >= 20 {
                    cells[c] = max(0, Int(map.province[c]))
                }
                customProvinceCells = cells
            }
            refreshProvincePalette()
            previewPaletteValid = false
            controller.terrainBrush = true
            controller.mode = .political
            applyManualProvinceColors()
        } else {
            controller.terrainBrush = false
            customProvinceCells = nil
            provinceUndo.removeAll(); provinceRedo.removeAll()
            canUndoProvince = false; canRedoProvince = false
            recompute()
        }
        GameFeel.shared.tap()
    }

    private func refreshProvincePalette() {
        guard let cells = customProvinceCells else { provincePaletteIds = []; return }
        var seen = Set<Int>()
        for v in cells where v >= 0 { seen.insert(v) }
        seen.insert(activeProvinceId)
        provincePaletteIds = seen.sorted()
        if !provincePaletteIds.contains(activeProvinceId), let first = provincePaletteIds.first { activeProvinceId = first }
    }

    func addNewManualProvince() {
        guard step == .provinces, provinceMode == .manual else { return }
        let nextId = (provincePaletteIds.max() ?? -1) + 1
        activeProvinceId = nextId
        provinceTool = .brush
        refreshProvincePalette()
        message = "已新建第 \(nextId + 1) 号州郡，可在陆地上直接涂画州界"
        GameFeel.shared.tap()
    }

    private func pushProvinceUndo(_ snap: [Int]) {
        guard let current = customProvinceCells else { return }
        provinceUndo.append(.init(from: snap, to: current))
        writeDraft()
        if provinceUndo.count > 40 { provinceUndo.removeFirst() }
        provinceRedo.removeAll()
        canUndoProvince = !provinceUndo.isEmpty; canRedoProvince = false
    }

    func undoProvince() {
        guard let prev = provinceUndo.popLast(), let cur = customProvinceCells else { return }
        var cells = cur
        provinceRedo.append(prev.restore(&cells))
        customProvinceCells = cells
        writeDraft()
        canUndoProvince = !provinceUndo.isEmpty; canRedoProvince = true
        refreshProvincePalette()
        rebuildManualProvinces()
        GameFeel.shared.tap()
    }

    func redoProvince() {
        guard let next = provinceRedo.popLast(), let cur = customProvinceCells else { return }
        var cells = cur
        provinceUndo.append(next.restore(&cells))
        customProvinceCells = cells
        writeDraft()
        canUndoProvince = true; canRedoProvince = !provinceRedo.isEmpty
        refreshProvincePalette()
        rebuildManualProvinces()
        GameFeel.shared.tap()
    }

    private func stampProvince(x: Double, y: Double) {
        guard var cells = customProvinceCells else { return }
        let px = Float(x), py = Float(y)
        switch provinceTool {
        case .pick:
            guard let c = nearestCell(x: px, y: py), c < cells.count, heights[c] >= 20, cells[c] >= 0 else { return }
            if activeProvinceId != cells[c] {
                activeProvinceId = cells[c]
                message = "已取样第 \(activeProvinceId + 1) 号州郡"
                GameFeel.shared.tap()
            }
            provinceTool = .brush
            return
        case .fill:
            guard provinceStrokeStart == nil else { return }
            guard let start = nearestCell(x: px, y: py), start < cells.count, heights[start] >= 20 else { return }
            let orig = cells[start]
            guard orig != activeProvinceId else { return }
            provinceStrokeStart = cells
            var visited = [Bool](repeating: false, count: cells.count)
            var q = [start]; visited[start] = true; var head = 0
            while head < q.count {
                let cur = q[head]; head += 1
                cells[cur] = activeProvinceId
                provinceDirty.insert(cur)
                guard cur < neighbors.count else { continue }
                for nb in neighbors[cur] where nb < cells.count && !visited[nb] && heights[nb] >= 20 && cells[nb] == orig {
                    visited[nb] = true; q.append(nb)
                }
            }
            customProvinceCells = cells
            GameFeel.shared.notify(.success)
            applyManualProvinceColors()
            return
        case .brush:
            if provinceStrokeStart == nil { provinceStrokeStart = cells }
            let r = Float(max(4, min(65, radius * 0.72)))
            let x0 = Int64(floor((px - r) / bucket)), x1 = Int64(floor((px + r) / bucket))
            let y0 = Int64(floor((py - r) / bucket)), y1 = Int64(floor((py + r) / bucket))
            var changed = false
            for bx in x0...x1 { for by in y0...y1 {
                for c in buckets[bx << 32 | (by & 0xFFFF_FFFF)] ?? [] where c < cells.count && heights[c] >= 20 {
                    let dx = map.sites[c * 2] - px, dy = map.sites[c * 2 + 1] - py
                    if dx * dx + dy * dy <= r * r && cells[c] != activeProvinceId {
                        cells[c] = activeProvinceId; changed = true
                        provinceDirty.insert(c)
                    }
                }
            } }
            if changed {
                customProvinceCells = cells
                if Date().timeIntervalSince(lastFlush) > 0.05 { applyManualProvinceColors() }
            }
        }
    }

    private func endProvinceStroke() {
        guard let start = provinceStrokeStart, let cur = customProvinceCells else { return }
        provinceStrokeStart = nil
        if start != cur { pushProvinceUndo(start) }
        refreshProvincePalette()
        rebuildManualProvinces()
    }

    /// 实时刷新手绘州郡的屏幕配色（零卡顿即时反馈，每个州拥有清晰独立色块与州界线）。
    private func applyManualProvinceColors() {
        lastFlush = Date()
        guard let cells = customProvinceCells else { return }
        let limit = min(map.cellCount, cells.count)
        let palette = PreviewWorld.palette
        // During a drag only repaint affected cells; rebuild adjacency and polygons once on lift.
        if previewPaletteValid, !provinceDirty.isEmpty, map.meta.provinces.indices.contains(activeProvinceId) {
            for c in provinceDirty where c < limit {
                map.province[c] = heights[c] >= 20 ? Int32(max(0, cells[c])) : -1
            }
            provinceDirty.removeAll(keepingCapacity: true)
            show(map, sea: false)
            return
        }
        previewPaletteValid = true
        provinceDirty.removeAll(keepingCapacity: true)
        var maxPid = 0
        for c in 0..<limit {
            let pid = heights[c] >= 20 ? max(0, cells[c]) : -1
            map.province[c] = Int32(pid)
            if pid > maxPid { maxPid = pid }
        }
        let pCount = max(1, maxPid + 1)
        map.meta.provinces = (0..<pCount).map { i in
            WorldMeta.Province(id: "p-\(i)", name: "", x: 0, y: 0, nation: i % palette.count, terrain: "plain")
        }
        map.meta.nations = palette.indices.map { i in
            let hex = palette[i]
            return WorldMeta.Nation(id: "n-\(i)", name: "", color: hex, line: NativeEngine.stateLineColor(hex), capital: 0, culture: "", polity: "", religion: "")
        }
        show(map, sea: false)
    }

    /// 将手绘州郡格网后台规整为合法闭合多边形州郡，确保可无缝进入 Step 3「列国」与实机开局。
    func rebuildManualProvinces() {
        previewPaletteValid = false
        guard let cells = customProvinceCells else { return }
        computing += 1
        let ticket = computing, input = inputs, h = heights, n = nations
        busy = true
        Task.detached(priority: .userInitiated) {
            let built = PreviewWorld.buildCustomProvinces(input, heights: h, cellProvinces: cells, nations: n)
            await MainActor.run {
                guard ticket == self.computing else { return }
                self.busy = false
                if let built {
                    self.map = built
                    self.provinces = built.meta.provinces.count
                    self.message = ""
                    self.show(built, sea: false)
                    self.finishDraftLayout()
                } else {
                    self.pendingLayout = nil
                    self.message = "至少需手绘 2 个互异州郡区域"
                }
            }
        }
    }

    private var computing = 0
    /// 后台重算气候与州郡分区；在州郡步骤中同步应用自然山河分疆，呈现非方正的有机列国版图。
    func recompute() {
        if step == .provinces && provinceMode == .manual && customProvinceCells != nil {
            rebuildManualProvinces()
            return
        }
        computing += 1
        let ticket = computing, input = inputs, h = heights, step = step, n = nations, p = provinces, seedStr = seed
        busy = true
        Task.detached(priority: .userInitiated) {
            var built: WorldMap = step == .provinces ? PreviewWorld.build(input, heights: h, nations: n, cities: p) : PreviewWorld.terrain(input, heights: h).map
            if step == .provinces && !built.meta.provinces.isEmpty && !built.meta.cities.isEmpty {
                let provCount = built.meta.provinces.count
                var touching = [Set<Int>](repeating: [], count: provCount)
                let cellCount = min(built.cellCount, input.grid.neighbors.count)
                for c in 0..<cellCount {
                    let a = Int(built.province[c]); guard a >= 0, a < provCount else { continue }
                    for d in input.grid.neighbors[c] where d < built.cellCount {
                        let b = Int(built.province[d])
                        if b >= 0 && b != a && b < provCount { touching[a].insert(b) }
                    }
                }
                let provNeighbors = touching.map { $0.sorted() }
                let centers = built.meta.provinces.map { ($0.x, $0.y) }
                let provHeights = built.meta.provinces.map { p -> Float in p.terrain == "mountain" ? 72 : (p.terrain == "forest" ? 48 : 28) }
                let seeds = built.meta.cities.map(\.province)
                let salt = max(1, abs(seedStr.hashValue) & 0x7FFF)
                let organic = Opening.organicAssign(centers: centers, heights: provHeights, neighbors: provNeighbors, seeds: seeds, salt: salt)
                for i in built.meta.provinces.indices where organic.indices.contains(i) {
                    built.meta.provinces[i].nation = organic[i]
                }
            }
            let finalBuilt = built
            await MainActor.run {
                guard ticket == self.computing else { return }
                self.map = finalBuilt; self.busy = false; self.ready = true
                if step == .provinces && finalBuilt.meta.provinces.isEmpty { self.message = "陆地太少，无法划分州郡" } else if self.message == "陆地太少，无法划分州郡" { self.message = "" }
                self.show(finalBuilt, sea: true)
                self.finishDraftLayout()
            }
        }
    }

    private func show(_ m: WorldMap, sea: Bool) {
        controller.editorMap = m
        if sea { controller.editorSeaDirty = true }
        controller.editorRevision &+= 1
    }

    // MARK: steps

    func toProvinces() {
        releasePaint()
        step = .provinces
        controller.terrainBrush = (provinceMode == .manual)
        controller.mode = .political
        recompute()
    }
    func toTerrain() {
        releasePaint()
        step = .terrain
        provinceMode = .auto
        controller.terrainBrush = true
        controller.mode = .terrain
        recompute()
    }

    // MARK: Step 3 划定列国（逐州涂抹 / 连片画笔 / 区域填国 BFS / 移都 / 建国 / 自然重分 / 撤销重做）

    @Published private(set) var owners: [Int] = []
    @Published private(set) var seeds: [Int] = []
    @Published private(set) var nationHexes: [String] = []
    @Published var selected = 0
    @Published var paintCluster = false
    enum NationTool: String { case paint, fill, capital, found }
    @Published var nationTool: NationTool = .paint
    private var regionNeighbors: [[Int]] = []
    private var regionHeights: [Float] = []
    private var rebalanceSalt = 1
    private var nationUndo: [EditorNationPatch] = []
    private var nationRedo: [EditorNationPatch] = []
    private var nationStart: (owners: [Int], seeds: [Int], selected: Int)?
    private var savedPaint: ((Int, SIMD2<Double>) -> Void)?

    func releasePaint() {
        pendingImport?.cancel()
        pendingImport = nil
        finishNationStroke()
        controller.paintNation = nil
        if let s = savedPaint { controller.onPaint = s; savedPaint = nil }
    }

    func toNations() {
        guard !busy, !map.meta.provinces.isEmpty else { return }
        step = .nations
        controller.terrainBrush = false
        controller.mode = .political
        owners = map.meta.provinces.map(\.nation)
        seeds = map.meta.cities.map(\.province)
        nationUndo.removeAll(); nationRedo.removeAll()
        canUndoNation = false; canRedoNation = false
        var touching = [Set<Int>](repeating: [], count: owners.count)
        let n = min(map.cellCount, neighbors.count)
        for c in 0..<n {
            let a = Int(map.province[c]); guard a >= 0, a < owners.count else { continue }
            for d in neighbors[c] where d < map.cellCount {
                let b = Int(map.province[d])
                if b >= 0 && b != a && b < owners.count { touching[a].insert(b) }
            }
        }
        regionNeighbors = touching.map { $0.sorted() }
        regionHeights = map.meta.provinces.map { $0.terrain == "mountain" ? 72 : ($0.terrain == "forest" ? 48 : 28) }
        selected = 0; nationTool = .paint; message = ""
        controller.paintNation = 0
        if savedPaint == nil { savedPaint = controller.onPaint }
        controller.onPaint = { [weak self] p, _ in self?.tap(p) }
        applyLayout()
    }

    func backToProvinces() {
        releasePaint()
        step = .provinces
        controller.terrainBrush = (provinceMode == .manual)
        recompute()
    }

    private func beginNationStroke() {
        if nationStart == nil { nationStart = (owners, seeds, selected) }
    }

    private func finishNationStroke() {
        guard let old = nationStart else { return }
        nationStart = nil
        guard old.owners != owners || old.seeds != seeds else { return }
        nationUndo.append(.init(owners: .init(from: old.owners, to: owners),
                                seeds: .init(from: old.seeds, to: seeds), selected: old.selected))
        if nationUndo.count > 40 { nationUndo.removeFirst() }
        nationRedo.removeAll()
        canUndoNation = true; canRedoNation = false
        writeDraft()
    }

    private func restoreNation(_ patch: EditorNationPatch) -> EditorNationPatch {
        var current = owners, cities = seeds, choice = selected
        let inverse = patch.restore(owners: &current, seeds: &cities, selected: &choice)
        owners = current; seeds = cities; selected = choice
        controller.paintNation = choice
        GameFeel.shared.tap()
        applyLayout()
        writeDraft()
        return inverse
    }

    func undoNation() {
        finishNationStroke()
        guard let edit = nationUndo.popLast() else { return }
        nationRedo.append(restoreNation(edit))
        canUndoNation = !nationUndo.isEmpty; canRedoNation = true
    }

    func redoNation() {
        finishNationStroke()
        guard let edit = nationRedo.popLast() else { return }
        nationUndo.append(restoreNation(edit))
        canUndoNation = true; canRedoNation = !nationRedo.isEmpty
    }


    func tap(_ p: Int) {
        guard step == .nations, owners.indices.contains(p) else { return }
        message = ""
        let capitalOf = seeds.firstIndex(of: p)
        switch nationTool {
        case .paint:
            if let cap = capitalOf {
                if cap != selected { select(cap); GameFeel.shared.tap() }
                return
            }
            guard seeds.indices.contains(selected) else { return }
            var targets = [p]
            if paintCluster && regionNeighbors.indices.contains(p) {
                for nb in regionNeighbors[p] where owners.indices.contains(nb) && !seeds.contains(nb) { targets.append(nb) }
            }
            let changing = targets.filter { owners[$0] != selected }
            guard !changing.isEmpty else { return }
            beginNationStroke()
            for t in changing { owners[t] = selected }
        case .fill:
            // 区域填国 BFS：点击某国一片连续领土，一键将相连同属非都城州全部划归所选国！
            guard seeds.indices.contains(selected) else { return }
            let origOwner = owners[p]
            guard origOwner != selected else { return }
            var visited = [Bool](repeating: false, count: owners.count)
            var q = [p]; visited[p] = true; var head = 0
            var targets = [Int]()
            while head < q.count {
                let cur = q[head]; head += 1
                if !seeds.contains(cur) { targets.append(cur) }
                guard regionNeighbors.indices.contains(cur) else { continue }
                for nb in regionNeighbors[cur] where owners.indices.contains(nb) && !visited[nb] && owners[nb] == origOwner {
                    visited[nb] = true; q.append(nb)
                }
            }
            guard !targets.isEmpty else { message = "此处仅为敌国都城，请改用「移都」或「删国」"; return }
            beginNationStroke()
            for t in targets { owners[t] = selected }
            GameFeel.shared.notify(.success)
            applyLayout()
            return
        case .capital:
            guard seeds.indices.contains(selected) else { return }
            if let c = capitalOf { select(c); GameFeel.shared.tap(); return }
            beginNationStroke()
            owners[p] = selected; seeds[selected] = p
            nationTool = .paint
        case .found:
            guard capitalOf == nil else { message = "此处已是都城，请改点其他州郡"; return }
            guard seeds.count < maxNations else { message = "最多设立 \(maxNations) 个国家"; return }
            beginNationStroke()
            seeds.append(p)
            let newIdx = seeds.count - 1
            owners[p] = newIdx
            if regionNeighbors.indices.contains(p) {
                for nb in regionNeighbors[p].prefix(2) where owners.indices.contains(nb) && !seeds.contains(nb) { owners[nb] = newIdx }
            }
            selected = newIdx; controller.paintNation = selected; nationTool = .paint
        }
        GameFeel.shared.tap()
        applyLayout()
    }

    func quickAddNation() {
        guard step == .nations, !owners.isEmpty else { return }
        guard seeds.count < maxNations else { message = "最多设立 \(maxNations) 个国家"; GameFeel.shared.notify(.warning); return }
        let used = Set(seeds), provs = map.meta.provinces
        var best = -1, bestDist: Float = -1
        for i in provs.indices where !used.contains(i) {
            let d = seeds.map { s -> Float in let dx = provs[i].x - provs[s].x, dy = provs[i].y - provs[s].y; return dx * dx + dy * dy }.min() ?? 0
            if d > bestDist { bestDist = d; best = i }
        }
        guard best >= 0 else { message = "已无空闲州郡可供建国"; return }
        beginNationStroke()
        defer { finishNationStroke() }
        seeds.append(best)
        let newIdx = seeds.count - 1
        owners[best] = newIdx
        if regionNeighbors.indices.contains(best) {
            for nb in regionNeighbors[best].prefix(3) where owners.indices.contains(nb) && !seeds.contains(nb) { owners[nb] = newIdx }
        }
        selected = newIdx; controller.paintNation = selected; nationTool = .paint; message = ""
        GameFeel.shared.tap()
        applyLayout()
    }

    func rebalanceOrganically() {
        guard step == .nations, !seeds.isEmpty, !owners.isEmpty else { return }
        beginNationStroke()
        defer { finishNationStroke() }
        rebalanceSalt &+= 1
        let centers = map.meta.provinces.map { ($0.x, $0.y) }
        owners = Opening.organicAssign(centers: centers, heights: regionHeights, neighbors: regionNeighbors, seeds: seeds, salt: rebalanceSalt)
        message = ""
        GameFeel.shared.notify(.success)
        applyLayout()
    }

    func removeSelected() {
        guard seeds.count > 2, seeds.indices.contains(selected) else { message = "至少保留两国"; return }
        beginNationStroke()
        defer { finishNationStroke() }
        let gone = selected
        seeds.remove(at: gone)
        var next = owners.map { $0 == gone ? -1 : $0 > gone ? $0 - 1 : $0 }
        for (i, s) in seeds.enumerated() { next[s] = i }
        var queue = next.indices.filter { next[$0] >= 0 }, head = 0
        while head < queue.count {
            let a = queue[head]; head += 1
            for b in regionNeighbors[a] where next[b] < 0 { next[b] = next[a]; queue.append(b) }
        }
        let centers = map.meta.provinces.map { ($0.x, $0.y) }
        for i in next.indices where next[i] < 0 {
            func d(_ s: Int) -> Float { let dx = centers[i].0 - centers[s].0, dy = centers[i].1 - centers[s].1; return dx * dx + dy * dy }
            next[i] = seeds.indices.min { d(seeds[$0]) < d(seeds[$1]) } ?? 0
        }
        owners = next
        select(min(gone, seeds.count - 1))
        GameFeel.shared.tap()
        applyLayout()
    }

    func select(_ n: Int) { selected = n; controller.paintNation = n; if nationTool != .fill { nationTool = .paint } }

    func nationHex(at index: Int) -> String {
        if nationHexes.indices.contains(index) { return nationHexes[index] }
        return PreviewWorld.palette[index % PreviewWorld.palette.count]
    }

    private func applyLayout() {
        for i in map.meta.provinces.indices where owners.indices.contains(i) { map.meta.provinces[i].nation = owners[i] }
        let caps = seeds.map { s -> (x: Double, y: Double) in
            guard map.meta.provinces.indices.contains(s) else { return (0, 0) }
            return (Double(map.meta.provinces[s].x), Double(map.meta.provinces[s].y))
        }
        let colors = NationColors.assign(capitals: caps)
        nationHexes = colors
        map.meta.nations = seeds.indices.map { i in
            let hex = colors.indices.contains(i) ? colors[i] : PreviewWorld.palette[i % PreviewWorld.palette.count]
            return WorldMeta.Nation(id: "n-\(i)", name: "", color: hex, line: NativeEngine.stateLineColor(hex), capital: i, culture: "", polity: "", religion: "")
        }
        map.meta.cities = seeds.enumerated().map { _, s in
            WorldMeta.City(id: "c-\(s)", name: "", x: map.meta.provinces[s].x, y: map.meta.provinces[s].y, province: s)
        }
        nations = seeds.count
        show(map, sea: false)
    }

    var layout: [String: [Int]]? { step == .nations && !seeds.isEmpty ? ["seeds": seeds, "owners": owners] : nil }
}

// MARK: - 自绘地图 2.0 界面（零重叠疏朗古籍排版，拆分独立子视图保持低栈深）

struct EditorView: View {
    @ObservedObject var model: GameModel
    @ObservedObject var editor: MapEditor
    @Environment(\.verticalSizeClass) private var verticalClass
    private var landscape: Bool { verticalClass == .compact }
    @State private var leaving = false
    @State private var pickingBase = false
    @State private var pickingHistorical = false
    @State private var publishingWorkshop = false
    @State private var importingMapChart = false
    @State private var pickingReferenceImage = false
    enum DeckDetent: Int, CaseIterable { case collapsed = 0, compact = 1, standard = 2, expanded = 3 }
    @State private var deckDetent: DeckDetent = .standard
    @State private var showBrushDetail = false
    @GestureState private var deckDragY: CGFloat = 0
    private var collapsed: Bool { deckDetent == .collapsed }

    private var rubberBandDragY: CGFloat {
        let d = deckDragY
        if abs(d) <= 44 { return d * 0.58 }
        return (d >= 0 ? 1 : -1) * (44 * 0.58 + (abs(d) - 44) * 0.22)
    }

    private var deckDragGesture: some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .global)
            .updating($deckDragY) { val, state, _ in state = val.translation.height }
            .onEnded { val in
                let score = val.translation.height * 0.65 + val.predictedEndTranslation.height * 0.35
                guard abs(score) > 34 else { return }
                GameFeel.shared.tap()
                withAnimation(Motion.sheetSwap) {
                    if score > 0 {
                        switch deckDetent {
                        case .expanded: deckDetent = .standard; showBrushDetail = false
                        case .standard: deckDetent = .compact
                        case .compact, .collapsed: deckDetent = .collapsed
                        }
                    } else {
                        switch deckDetent {
                        case .collapsed: deckDetent = .compact
                        case .compact: deckDetent = .standard
                        case .standard, .expanded:
                            deckDetent = .expanded
                            if editor.step == .terrain { showBrushDetail = true }
                        }
                    }
                }
            }
    }

    var body: some View {
        ZStack {
            if !editor.ready {
                HStack(spacing: 8) {
                    InkDotMatrixLoader(gridSize: 4, side: 16, tint: Theme.tealInk)
                    Text("正在勘绘山河画布…").font(Theme.label).foregroundStyle(Theme.ink)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Theme.paperLight.opacity(0.95), in: Capsule())
                .overlay(Capsule().stroke(Theme.line, lineWidth: 0.75))
                .zIndex(20)
                .allowsHitTesting(false)
            }
            // v17.9.0 半透明临摹底图叠层（#249：不拦截画笔触控，方便对照 MapChart 或历史古图临摹海岸与疆界）
            if editor.referenceVisible, let refImg = editor.referenceImage {
                Image(uiImage: refImg)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .opacity(editor.referenceOpacity)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
            }

            VStack(spacing: 0) {
                EditorTopBar(
                    editor: editor,
                    collapsed: collapsed,
                    onLeave: { leaving = true },
                    onPickHistorical: { pickingHistorical = true },
                    onImportMapChart: { importingMapChart = true },
                    onPickReference: { pickingReferenceImage = true },
                    onPublishWorkshop: { publishingWorkshop = true },
                    onToggleCollapse: {
                        GameFeel.shared.tap()
                        withAnimation(Motion.sheetSwap) { deckDetent = collapsed ? .standard : .collapsed }
                    }
                )
                .padding(.horizontal, landscape ? 18 : 14)
                .padding(.top, landscape ? 2 : 4)

                // 若已加载临摹底图，在顶栏下方提供轻盈透明度调节条与显隐/清除钮
                if editor.referenceImage != nil {
                    HStack(spacing: 8) {
                        InkIcon(glyph: .wallpaper, size: 13, weight: 1.7).foregroundStyle(Theme.jade)
                        Text("临摹").font(Theme.caption).foregroundStyle(Theme.ink)
                        Slider(value: $editor.referenceOpacity, in: 0.12...0.82)
                            .tint(Theme.tealInk)
                            .frame(maxWidth: 132)
                        Text("\(Int((editor.referenceOpacity * 100).rounded()))%")
                            .font(Theme.numeral(11))
                            .foregroundStyle(Theme.ink2)
                            .frame(width: 34, alignment: .trailing)
                        Button {
                            GameFeel.shared.tap()
                            editor.referenceVisible.toggle()
                        } label: {
                            Text(editor.referenceVisible ? "隐藏" : "显示")
                                .font(Theme.caption)
                                .foregroundStyle(Theme.seal)
                        }
                        .buttonStyle(.giltStandard)
                        Button {
                            GameFeel.shared.tap()
                            editor.referenceImage = nil
                        } label: {
                            InkIcon(glyph: .close, size: 11, weight: 1.8).foregroundStyle(Theme.ink2)
                        }
                        .buttonStyle(.giltStandard)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .glass(Capsule())
                    .padding(.top, 6)
                    .padding(.horizontal, 16)
                }

            if !editor.message.isEmpty {
                HStack(spacing: 6) {
                    InkIcon(glyph: .edict, size: 13).foregroundStyle(Theme.seal)
                    Text(editor.message).font(Theme.caption).foregroundStyle(Theme.ink).lineLimit(2)
                }
                .padding(.horizontal, 14).padding(.vertical, 6)
                .glass(Capsule())
                .padding(.top, 8)
                .padding(.horizontal, 16)
                .transition(.move(edge: .top).combined(with: .opacity))
            }

            Spacer(minLength: 8)

            if collapsed {
                Button {
                    GameFeel.shared.tap()
                    withAnimation(Motion.sheetSwap) { deckDetent = .standard }
                } label: {
                    HStack(spacing: 8) {
                        InkIcon(glyph: editor.step == .terrain ? editor.tool.glyph : (editor.step == .provinces ? .region : .nation), size: 15, crisp: editor.step == .terrain)
                            .foregroundStyle(Theme.seal)
                        Text(collapsedTitle)
                            .font(Theme.label).foregroundStyle(Theme.ink).lineLimit(1)
                    }
                    .padding(.horizontal, 18).padding(.vertical, 9)
                    .glass(Capsule())
                }
                .buttonStyle(PressStyle())
                .offset(y: max(-24, min(14, rubberBandDragY)))
                .gesture(deckDragGesture)
                .padding(.bottom, landscape ? 6 : 8)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            } else {
                VStack(spacing: 0) {
                    deckGrabber
                    Group {
                        switch editor.step {
                        case .terrain:
                            EditorTerrainDeck(
                                editor: editor,
                                landscape: landscape,
                                isCompact: deckDetent == .compact,
                                showBrushDetail: $showBrushDetail,
                                onToggleDetail: {
                                    GameFeel.shared.tap()
                                    withAnimation(Motion.sheetSwap) {
                                        showBrushDetail.toggle()
                                        deckDetent = showBrushDetail ? .expanded : .standard
                                    }
                                },
                                onPickBase: { pickingBase = true }
                            )
                        case .provinces:
                            EditorProvinceDeck(
                                editor: editor,
                                onFound: { Task { await model.foundCustomWorld(editor) } }
                            )
                        case .nations:
                            EditorNationDeck(
                                editor: editor,
                                onFound: { Task { await model.foundCustomWorld(editor) } }
                            )
                        }
                    }
                    .padding(.horizontal, landscape ? 12 : 14)
                    .padding(.bottom, landscape ? 10 : 12)
                    .padding(.top, 2)
                }
                .frame(maxWidth: landscape ? 680 : .infinity)
                .glass(RoundedRectangle(cornerRadius: Theme.Control.cornerSheet, style: .continuous))
                .offset(y: max(-18, min(36, rubberBandDragY)))
                .padding(.horizontal, landscape ? 24 : 12)
                .padding(.bottom, landscape ? 4 : 6)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        }
        .task(id: editor.ready) { await editor.checkForDraft() }
        .gameDialog(
            item: $editor.previousDraft,
            title: { _ in "恢复上次的地图草稿？" },
            message: { draft in
                "\(draft.date.formatted(date: .abbreviated, time: .shortened)) · \(draft.provinces) 州 · \(draft.nations) 国。恢复会替换当前画布。选择当前画布后，下一次编辑会更新草稿。"
            },
            seal: "绘",
            cancelTitle: "使用当前画布",
            actions: { draft in
                [
                    .primary("恢复草稿") { editor.restoreDraft(draft) }
                ]
            }
        )
        .animation(Motion.sheetSwap, value: editor.step)
        .animation(Motion.sheetSwap, value: deckDetent)
        .animation(Motion.sheetSwap, value: showBrushDetail)
        .onChange(of: leaving || pickingBase || pickingHistorical || publishingWorkshop || importingMapChart) { _, open in
            model.controller.sheetOpen = open
            model.controller.sheetBottomFraction = open ? 0.89 : 0
        }
        .fileImporter(
            isPresented: $pickingReferenceImage,
            allowedContentTypes: [.png, .jpeg, .image],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                if let data = try? Data(contentsOf: url), let img = UIImage(data: data) {
                    editor.referenceImage = img
                    editor.referenceVisible = true
                    editor.message = "已载入临摹底图，可用顶部滑条调节透明度对照勾勒"
                }
            }
        }
        .sheet(isPresented: $importingMapChart) {
            MapChartImportSheet(
                onStartScenario: { scenario in
                    importingMapChart = false
                    model.closeEditor()
                    Task { await model.generateHistorical(scenario) }
                },
                onEditScenario: { scenario in
                    importingMapChart = false
                    editor.applyHistoricalScenario(scenario)
                },
                onDismiss: { importingMapChart = false }
            )
            .presentationDetents([.fraction(0.89)])
            .presentationCornerRadius(Theme.Control.cornerSheet)
            .presentationBackground { MemorialPaper() }
            .presentationDragIndicator(.hidden)
            .font(Theme.section)
        }
        .sheet(isPresented: $leaving) {
            VStack(alignment: .leading, spacing: 14) {
                SheetHeader(title: "放弃这幅地图？", subtitle: "尚未开辟的画稿不会保存", seal: "弃")
                SealButton(title: "放弃并返回标题") { leaving = false; model.closeEditor() }.padding(.horizontal, 22)
                Button { leaving = false } label: { SecondaryLabel(title: "继续绘制", symbol: "paintbrush.pointed") }.buttonStyle(PressStyle()).padding(.horizontal, 22)
            }
            .padding(.bottom, 24)
            .presentationDetents([.height(300)])
            .presentationCornerRadius(Theme.Control.cornerSheet)
            .presentationBackground { MemorialPaper() }
            .presentationDragIndicator(.hidden)
            .font(Theme.section)
        }
        .sheet(isPresented: $pickingBase) {
            EditorBasePickerSheet(editor: editor, isPresented: $pickingBase)
        }
        .sheet(isPresented: $pickingHistorical) {
            EditorHistoricalPickerSheet(editor: editor, isPresented: $pickingHistorical)
        }
        .sheet(isPresented: $publishingWorkshop) {
            HistoricalScenarioPublishSheet(
                editor: editor,
                onPlayScenario: { scenario in
                    publishingWorkshop = false
                    model.closeEditor()
                    Task { await model.generateHistorical(scenario) }
                },
                onDismiss: { publishingWorkshop = false }
            )
            .presentationDetents([.fraction(0.89)])
            .presentationCornerRadius(Theme.Control.cornerSheet)
            .presentationBackground { MemorialPaper() }
            .presentationDragIndicator(.hidden)
            .font(Theme.section)
        }
    }

    private var collapsedTitle: String {
        switch editor.step {
        case .terrain: return "绘制中：\(editor.tool.title)（点此展开画板）"
        case .provinces: return editor.provinceMode == .manual ? "手绘州郡：第 \(editor.activeProvinceId + 1) 州（展开）" : "州郡划分（点此展开画板）"
        case .nations: return "划定列国：\(editor.selected + 1) 号国（展开）"
        }
    }

    private var deckGrabber: some View {
        VStack(spacing: 0) {
            Capsule().fill(Theme.ink.opacity(0.24)).frame(width: 38, height: 4)
        }
        .frame(maxWidth: .infinity).frame(height: 22)
        .contentShape(Rectangle())
        .onTapGesture {
            GameFeel.shared.tap()
            withAnimation(Motion.sheetSwap) {
                if deckDetent == .compact { deckDetent = .standard }
                else { deckDetent = .compact; showBrushDetail = false }
            }
        }
        .gesture(deckDragGesture)
        .accessibilityLabel("调节画板高度")
    }
}

/// 精简无重叠顶栏：仅保留关闭、三步导航胶囊（单行绝不挤压副标题）、撤销/重做与全屏画图切换。
private struct EditorTopBar: View {
    @ObservedObject var editor: MapEditor
    let collapsed: Bool
    let onLeave: () -> Void
    let onPickHistorical: () -> Void
    let onImportMapChart: () -> Void
    let onPickReference: () -> Void
    let onPublishWorkshop: () -> Void
    let onToggleCollapse: () -> Void

    private var showUndoRedo: Bool {
        editor.step == .terrain || editor.step == .nations || (editor.step == .provinces && editor.provinceMode == .manual)
    }
    private var canUndoNow: Bool {
        switch editor.step {
        case .terrain: return editor.canUndo
        case .provinces: return editor.canUndoProvince
        case .nations: return editor.canUndoNation
        }
    }
    private var canRedoNow: Bool {
        switch editor.step {
        case .terrain: return editor.canRedo
        case .provinces: return editor.canRedoProvince
        case .nations: return editor.canRedoNation
        }
    }

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                Button(action: onLeave) { CircleIcon(glyph: .close) }.buttonStyle(PressStyle())

                HStack(spacing: 6) {
                    stepPill("1 山川", active: editor.step == .terrain) {
                        if editor.step != .terrain { editor.toTerrain() }
                    }
                    Text("›").font(Theme.caption).foregroundStyle(Theme.ink2.opacity(0.45))
                    stepPill("2 州郡", active: editor.step == .provinces) {
                        if editor.step != .provinces && editor.landShare >= 0.03 {
                            if editor.step == .nations { editor.backToProvinces() } else { editor.toProvinces() }
                        }
                    }
                    Text("›").font(Theme.caption).foregroundStyle(Theme.ink2.opacity(0.45))
                    stepPill("3 列国", active: editor.step == .nations) {
                        if editor.step == .provinces && !editor.busy && !editor.map.meta.provinces.isEmpty { editor.toNations() }
                    }
                }
                .padding(.horizontal, 12).frame(height: Theme.Control.topHeight).glass(Capsule())
                .fixedSize(horizontal: true, vertical: false)

                Spacer(minLength: 2)

                if editor.busy { InkBusy().frame(width: 34) }

                if showUndoRedo {
                    Button {
                        switch editor.step {
                        case .terrain: editor.undoStroke()
                        case .provinces: editor.undoProvince()
                        case .nations: editor.undoNation()
                        }
                    } label: { CircleIcon(glyph: .retreat) }
                    .buttonStyle(PressStyle())
                    .disabled(!canUndoNow).opacity(canUndoNow ? 1 : 0.36)
                    .accessibilityLabel("撤销")

                    Button {
                        switch editor.step {
                        case .terrain: editor.redoStroke()
                        case .provinces: editor.redoProvince()
                        case .nations: editor.redoNation()
                        }
                    } label: { CircleIcon(glyph: .stepForward) }
                    .buttonStyle(PressStyle())
                    .disabled(!canRedoNow).opacity(canRedoNow ? 1 : 0.36)
                    .accessibilityLabel("重做")
                }

                Button(action: onToggleCollapse) { CircleIcon(glyph: collapsed ? .brush : .eye, active: collapsed) }
                    .buttonStyle(PressStyle())
                    .accessibilityLabel(collapsed ? "展开画板" : "全屏画图")
            }

            // 第二排轻盈浮条：历史底图、MapChart 接入、临摹底图与上传工坊
            HStack(spacing: 6) {
                Button(action: onPickHistorical) {
                    HStack(spacing: 4) {
                        InkIcon(glyph: .region, size: 13, weight: 1.7).foregroundStyle(Theme.seal)
                        Text(editor.historicalRegion == .custom ? "历史底图" : editor.historicalRegion.badge)
                            .font(Theme.caption)
                            .foregroundStyle(Theme.ink)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 30)
                    .glass(Capsule())
                }
                .buttonStyle(PressStyle())

                Button(action: onImportMapChart) {
                    HStack(spacing: 4) {
                        InkIcon(glyph: .mapImport, size: 13, weight: 1.7).foregroundStyle(Theme.jade)
                        Text("MapChart")
                            .font(Theme.caption)
                            .foregroundStyle(Theme.ink)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 9)
                    .frame(height: 30)
                    .glass(Capsule())
                }
                .buttonStyle(PressStyle())

                Button(action: onPickReference) {
                    HStack(spacing: 4) {
                        InkIcon(glyph: .wallpaper, size: 13, weight: 1.7).foregroundStyle(editor.referenceImage == nil ? Theme.ink2 : Theme.seal)
                        Text("临摹")
                            .font(Theme.caption)
                            .foregroundStyle(Theme.ink)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 9)
                    .frame(height: 30)
                    .glass(Capsule())
                }
                .buttonStyle(PressStyle())

                Spacer(minLength: 2)

                Button(action: onPublishWorkshop) {
                    HStack(spacing: 5) {
                        InkIcon(glyph: .export, size: 13, weight: 1.7).foregroundStyle(Theme.onAccent)
                        Text("上传工坊")
                            .font(Theme.caption)
                            .foregroundStyle(Theme.onAccent)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 11)
                    .frame(height: 30)
                    .background(Theme.commandSurface, in: Capsule())
                }
                .buttonStyle(PressStyle())
            }
        }
    }

    private func stepPill(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(Theme.label)
                .foregroundStyle(active ? Theme.tealInk : Theme.ink2)
                .lineLimit(1)
        }
        .buttonStyle(.giltStandard)
    }
}

/// 更换底图弹窗：置顶「纯白海洋」「纯陆平原」「单岛起步」三种空白手绘起手式，下方接全部自然地貌模板。
private struct EditorBasePickerSheet: View {
    @ObservedObject var editor: MapEditor
    @Binding var isPresented: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                SheetHeader(title: "挑选底图", subtitle: "可选 100% 空白底图从零手绘，或以经典地貌起稿", seal: "底")
                SectionLabel("空白手绘底图")
                Group2 {
                    ForEach(Array(MapEditor.BaseCanvas.allCases.enumerated()), id: \.element.id) { idx, c in
                        Button {
                            isPresented = false
                            editor.resetToBlank(c)
                        } label: {
                            MenuRow(symbol: c == .blankOcean ? "water.waves" : (c == .blankPlain ? "square.grid.3x3" : "paintbrush.pointed"), title: c.rawValue)
                        }.buttonStyle(.giltStandard)
                        if idx < MapEditor.BaseCanvas.allCases.count - 1 { Divider2() }
                    }
                }
                .padding(.horizontal, 16)

                SectionLabel("自然地貌随机模板")
                Group2 {
                    ForEach(Names.templates.indices, id: \.self) { i in
                        Button {
                            isPresented = false
                            editor.reset(template: Names.templates[i].id, seed: String(UInt32.random(in: 0...UInt32.max)))
                        } label: { MenuRow(symbol: "square.stack.3d.up", title: "随机" + Names.templates[i].name) }.buttonStyle(.giltStandard)
                        if i < Names.templates.count - 1 { Divider2() }
                    }
                }
                .padding(.horizontal, 16)
            }
            .padding(.bottom, 24)
        }
        .presentationDetents([.medium, .large])
        .presentationCornerRadius(Theme.Control.cornerSheet)
        .presentationBackground { MemorialPaper() }
        .presentationDragIndicator(.hidden)
        .font(Theme.section)
    }
}

/// 历史底图与官方剧本地形套用弹窗（七大真实世界底图 + 十大官方剧本起稿）。
private struct EditorHistoricalPickerSheet: View {
    @ObservedObject var editor: MapEditor
    @Binding var isPresented: Bool

    private static let realRegions: [HistoricalRegion] = [.huaxia, .china, .europe, .eastAsiaJapan, .japanDetail, .mediterranean, .world]

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                SheetHeader(title: "历史底图", subtitle: "一键铺展真实世界地理轮廓，或载入 \(HistoricalScenarios.allScenarios.count) 套官方剧本起稿", seal: "舆")

                SectionLabel("七大真实地理底图")
                Group2 {
                    ForEach(Array(Self.realRegions.enumerated()), id: \.element.id) { idx, reg in
                        AlignedMetaRow(
                            label: reg.title,
                            value: reg.badge,
                            icon: .region,
                            valueColor: editor.historicalRegion == reg ? Theme.seal : Theme.ink,
                            trailingGlyph: .chevronRight
                        ) {
                            isPresented = false
                            editor.applyHistoricalBasemap(reg)
                        }
                        if idx < Self.realRegions.count - 1 { Divider2() }
                    }
                }
                .padding(.horizontal, Theme.Layout.pageInset)

                SectionLabel("官方历史剧本起稿（\(HistoricalScenarios.allScenarios.count) 套）")
                Group2 {
                    ForEach(Array(HistoricalScenarios.allScenarios.enumerated()), id: \.element.id) { idx, sc in
                        AlignedMetaRow(
                            label: sc.title,
                            value: "\(sc.yearDisplayText) · \(sc.nations.count)国",
                            icon: .chronicle,
                            valueColor: editor.activeHistoricalScenario?.id == sc.id ? Theme.seal : Theme.ink2,
                            trailingGlyph: .chevronRight
                        ) {
                            isPresented = false
                            editor.applyHistoricalScenario(sc)
                        }
                        if idx < HistoricalScenarios.allScenarios.count - 1 { Divider2() }
                    }
                }
                .padding(.horizontal, Theme.Layout.pageInset)
            }
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .presentationDetents([.medium, .fraction(0.89)])
        .presentationCornerRadius(Theme.Control.cornerSheet)
        .presentationBackground { MemorialPaper() }
        .presentationDragIndicator(.hidden)
        .font(Theme.section)
    }
}

/// Step 1 山川绘景画板：含填充笔、依陆生景、生山脉、生内湖、清空成海与全部 13 种笔刷。
private struct EditorTerrainDeck: View {
    @ObservedObject var editor: MapEditor
    let landscape: Bool
    let isCompact: Bool
    @Binding var showBrushDetail: Bool
    let onToggleDetail: () -> Void
    let onPickBase: () -> Void

    private struct BrushPreset: Identifiable { let id: String; let radius: Double; let label: String }
    private static let brushPresets: [BrushPreset] = [
        BrushPreset(id: "xs", radius: 5, label: "微"),
        BrushPreset(id: "s", radius: 14, label: "细"),
        BrushPreset(id: "m", radius: 32, label: "中"),
        BrushPreset(id: "l", radius: 62, label: "阔"),
    ]

    var body: some View {
        VStack(spacing: landscape ? 7 : (isCompact ? 8 : 9)) {
            // 实时四色地貌占比仪表 + 当前模式状态（宽幅独行，绝不重叠）
            VStack(spacing: 4) {
                GeometryReader { g in
                    let w = max(1, g.size.width)
                    let sea = max(0, 1 - editor.landShare)
                    HStack(spacing: 0) {
                        Rectangle().fill(Color(red: 0.27, green: 0.48, blue: 0.69)).frame(width: w * sea)
                        Rectangle().fill(Color(red: 0.64, green: 0.74, blue: 0.44)).frame(width: w * editor.plainShare)
                        Rectangle().fill(Color(red: 0.66, green: 0.56, blue: 0.34)).frame(width: w * editor.hillShare)
                        Rectangle().fill(Color(red: 0.46, green: 0.36, blue: 0.24)).frame(width: w * editor.mountainShare)
                    }
                    .clipShape(Capsule())
                }
                .frame(height: 5)
                HStack(spacing: 9) {
                    Text("海 \(Int((1 - editor.landShare) * 100))%").foregroundStyle(Color(red: 0.22, green: 0.40, blue: 0.58))
                    Text("平 \(Int(editor.plainShare * 100))%").foregroundStyle(Theme.jade)
                    Text("丘 \(Int(editor.hillShare * 100))%").foregroundStyle(Theme.gold)
                    Text("山 \(Int(editor.mountainShare * 100))%").foregroundStyle(Theme.ink2)
                    Spacer(minLength: 4)
                    Text(editor.tool == .fill ? "点击填满整片域" : "单指画 · 双指缩放")
                        .foregroundStyle(editor.tool == .fill ? Theme.seal : Theme.ink2)
                        .lineLimit(1)
                }
                .font(Theme.caption).monospacedDigit()
            }

            if isCompact {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        ForEach(MapEditor.Tool.allCases) { t in brushTile(t, width: 52, height: 42) }
                    }
                }
                HStack(spacing: 0) {
                    ForEach(Self.brushPresets) { preset in sizePresetButton(preset) }
                    Spacer(minLength: 4)
                    Button { editor.toProvinces() } label: {
                        HStack(spacing: 5) {
                            InkIcon(glyph: .region, size: 13.5).foregroundStyle(Theme.onAccent)
                            Text("分州郡").font(Theme.label).foregroundStyle(Theme.onAccent)
                        }
                        .padding(.horizontal, 9).padding(.vertical, 7)
                        .background(Theme.commandSurface, in: Capsule())
                        .frame(minHeight: GiltTokens.Space.minTouch).contentShape(Rectangle())
                    }
                    .buttonStyle(PressStyle())
                    .disabled(editor.landShare < 0.03).opacity(editor.landShare < 0.03 ? 0.5 : 1)
                }
            } else {
                // 横向双排 / 网格：13 种笔刷全展示（含「填充笔」）
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        ForEach(MapEditor.Tool.allCases) { t in brushTile(t, width: landscape ? 50 : 54, height: landscape ? 42 : 46) }
                    }
                }

                // 填充笔目标地貌选择条（仅选中「填充笔」时展开）
                if editor.tool == .fill {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(MapEditor.FillTarget.allCases) { ft in
                                let on = editor.fillTarget == ft
                                Button {
                                    GameFeel.shared.tap()
                                    editor.fillTarget = ft
                                } label: {
                                    Text(ft.title)
                                        .font(Theme.caption)
                                        .foregroundStyle(on ? Theme.tealInk : Theme.ink)
                                        .padding(.horizontal, 10).padding(.vertical, 6)
                                        .background(on ? Theme.mark : Theme.wash.opacity(0.6), in: Capsule())
                                        .overlay(Capsule().stroke(on ? Color.clear : Theme.hairline, lineWidth: 0.65))
                                        .frame(minHeight: GiltTokens.Space.minTouch)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(PressStyle())
                            }
                        }
                    }
                } else {
                    let slider = PaperSlider(title: "笔刷", value: $editor.radius, range: 4...110, minimumTrackWidth: 155) { "\(Int($0))" }
                    let presets = HStack(spacing: 0) {
                        ForEach(Self.brushPresets) { preset in sizePresetButton(preset) }
                    }
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 6) { slider.frame(minWidth: 155); presets }
                        VStack(spacing: 0) { slider; presets }
                    }
                }

                // 智能造景与地形快捷条（置顶「依陆生景」「生山脉」「生内湖」「清空成海」）
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        quickChip("依陆生景", glyph: .mountain, highlight: true) { editor.autoSculpt(mode: .full) }
                        quickChip("生山脉", glyph: .peak) { editor.autoSculpt(mode: .mountains) }
                        quickChip("生内湖", glyph: .lake) { editor.autoSculpt(mode: .lakes) }
                        quickChip("清空成海", glyph: .sea) { editor.resetToBlank(.blankOcean) }
                        quickChip("对称：\(editor.mirror.rawValue)", glyph: .swap, active: editor.mirror != .none) {
                            GameFeel.shared.tap()
                            let all = MapEditor.MirrorMode.allCases
                            editor.mirror = all[((all.firstIndex(of: editor.mirror) ?? 0) + 1) % all.count]
                        }
                        quickChip("中央海峡", glyph: .trench) { editor.carveStrait(inlandSea: false) }
                        quickChip("环陆内海", glyph: .island) { editor.carveStrait(inlandSea: true) }
                        quickChip("抬海陆", glyph: .raise) { editor.shiftElevation(4) }
                        quickChip("降海面", glyph: .lower) { editor.shiftElevation(-4) }
                        quickChip("涨海+5", glyph: .sea) { editor.applySeaLevelShift(5) }
                        quickChip("退海-5", glyph: .island) { editor.applySeaLevelShift(-5) }
                        quickChip("陨石坑", glyph: .trench) { editor.applyMeteorCrater() }
                        quickChip("重算生态", glyph: .refresh) { editor.regenerateEcology() }
                        quickChip("水文雕谷", glyph: .river) { editor.applyHydrologicErosion() }
                        quickChip("整图平滑", glyph: .smooth) { editor.smoothWholeMap() }
                        quickChip("海岸崎岖", glyph: .hill) { editor.roughenCoasts() }
                        quickChip("随机新图", glyph: .refresh) { editor.randomizeCurrentTemplate() }
                    }
                }

                if !landscape && editor.tool != .fill {
                    VStack(spacing: 6) {
                        Button(action: onToggleDetail) {
                            HStack(spacing: 8) {
                                SectionLabel("笔触细节与保护海岸", inset: false)
                                Spacer()
                                InkIcon(glyph: .chevronDown, size: 14, weight: 1.7)
                                    .foregroundStyle(Theme.ink2)
                                    .rotationEffect(.degrees(showBrushDetail ? 180 : 0))
                            }
                            .frame(minHeight: GiltTokens.Space.minTouch).contentShape(Rectangle())
                        }
                        .buttonStyle(.giltStandard)

                        if showBrushDetail {
                            VStack(spacing: 8) {
                                PaperSlider(title: "强度", value: $editor.strength, range: 0.2...2) { String(format: "%.1f×", $0) }
                                PaperSlider(title: "柔和", value: $editor.softness, range: 0.3...2) { String(format: "%.1f×", $0) }
                                if editor.tool.target != nil {
                                    PaperSlider(title: "目标高", value: $editor.targetHeight, range: (editor.tool == .trench || editor.tool == .sea || editor.tool == .lake) ? 0...19 : 20...100, step: 1) { "\(Int($0))" }
                                }
                                PaperSwitch(title: "保护现有海岸", on: $editor.protectCoast).padding(.horizontal, -16)
                            }
                            .transition(.opacity.combined(with: .move(edge: .top)))
                        }
                    }
                }

                HStack(spacing: 10) {
                    Button(action: onPickBase) { SecondaryLabel(title: "底图 / 空白", symbol: "square.stack.3d.up") }
                    Button { editor.toProvinces() } label: { PrimaryLabel(title: "下一步：分州郡", symbol: "square.grid.3x3") }
                        .disabled(editor.landShare < 0.03).opacity(editor.landShare < 0.03 ? 0.5 : 1)
                }
                .buttonStyle(PressStyle())
            }
        }
    }

    private func sizePresetButton(_ preset: BrushPreset) -> some View {
        let near = abs(editor.radius - preset.radius) <= 6
        return Button {
            GameFeel.shared.tap()
            withAnimation(Motion.tap) { editor.radius = preset.radius }
        } label: {
            Text(preset.label).font(Theme.caption)
                .foregroundStyle(near ? Theme.tealInk : Theme.ink)
                .padding(.horizontal, 9).padding(.vertical, 6)
                .background(near ? Theme.mark : Theme.paperLight, in: Circle())
                .overlay(Circle().stroke(near ? Theme.goldRim : Theme.line))
                .frame(minWidth: GiltTokens.Space.minTouch, minHeight: GiltTokens.Space.minTouch)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
    }

    private func brushTile(_ t: MapEditor.Tool, width: CGFloat, height: CGFloat) -> some View {
        let on = editor.tool == t
        return Button {
            withAnimation(Motion.tap) {
                editor.tool = t
                if let h = t.target { editor.targetHeight = h }
            }
            GameFeel.shared.tap()
        } label: {
            VStack(spacing: 3) {
                InkIcon(glyph: t.glyph, size: 17, weight: 1.55, crisp: t != .fill)
                    .foregroundStyle(on ? Theme.onAccent : (t == .fill ? Theme.seal : Theme.ink))
                    .frame(height: 18)
                Text(t.title)
                    .font(Theme.caption)
                    .foregroundStyle(on ? Theme.tealInk : Theme.ink)
                    .lineLimit(1).minimumScaleFactor(0.82)
            }
            .frame(width: width, height: height)
            .background(on ? Theme.mark : Theme.wash.opacity(0.55), in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
            .overlay(alignment: .topTrailing) {
                if t.target != nil || t == .island || t == .river || t == .ridge || t == .coast {
                    Circle().fill(on ? Theme.paperLight.opacity(0.85) : t.swatch)
                        .frame(width: 4.5, height: 4.5)
                        .padding(4)
                }
            }
            .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous).stroke(on ? Color.clear : Theme.hairline, lineWidth: 0.65))
            .frame(minHeight: GiltTokens.Space.minTouch).contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
    }

    private func quickChip(_ title: String, glyph: InkGlyph, active: Bool = false, highlight: Bool = false, action: @escaping () -> Void) -> some View {
        let solid = active || highlight
        return Button(action: action) {
            HStack(spacing: 4) {
                InkIcon(glyph: glyph, size: 13).foregroundStyle(solid ? Theme.tealInk : Theme.ink2)
                Text(title).font(Theme.caption).foregroundStyle(solid ? Theme.tealInk : Theme.ink).lineLimit(1)
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(solid ? Theme.mark : Theme.wash.opacity(0.55), in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous).stroke(solid ? Theme.gold.opacity(0.45) : Theme.hairline, lineWidth: solid ? 0.9 : 0.65))
            .frame(minHeight: GiltTokens.Space.minTouch)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
    }
}

/// Step 2 州郡划分画板：支持「自动划州」与「手绘州郡」（涂画州界、填充州域、吸管、新建州）无缝切换，绝不挤压底部按钮。
private struct EditorProvinceDeck: View {
    @ObservedObject var editor: MapEditor
    let onFound: () -> Void

    private var scalePresets: [MapResolutionTier.ScalePreset] {
        if editor.maxProvinces >= 2400 { return MapResolutionTier.ultra120K.scalePresets }
        if editor.maxProvinces >= 1200 { return MapResolutionTier.high60K.scalePresets }
        return MapResolutionTier.standard20K.scalePresets
    }

    var body: some View {
        VStack(spacing: 10) {
            // 顶部模式切换 + 快捷开局（零拥挤、绝不与底部操作重叠）
            HStack(spacing: 4) {
                HStack(spacing: 0) {
                    ForEach(MapEditor.ProvinceMode.allCases) { m in
                        let on = editor.provinceMode == m
                        Button { editor.setProvinceMode(m) } label: {
                            Text(m.rawValue).lineLimit(1).minimumScaleFactor(0.85)
                                .font(Theme.label)
                                .foregroundStyle(on ? Theme.tealInk : Theme.ink)
                                .padding(.horizontal, 6).padding(.vertical, 6)
                                .background(on ? Theme.mark : Color.clear, in: Capsule())
                                .frame(minHeight: GiltTokens.Space.minTouch)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.giltStandard)
                    }
                }
                .background { Capsule().fill(Theme.wash.opacity(0.6)).frame(height: 34) }

                Spacer(minLength: 0)

                Text("\(editor.map.meta.provinces.count) 州")
                    .font(Theme.caption).foregroundStyle(Theme.ink2).monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)

                Button(action: onFound) {
                    Text("直接开局")
                        .font(Theme.caption).foregroundStyle(Theme.seal)
                        .padding(.horizontal, 6).padding(.vertical, 6)
                        .background(Theme.seal.opacity(0.10), in: Capsule())
                        .overlay(Capsule().stroke(Theme.seal.opacity(0.35), lineWidth: 0.7))
                        .frame(minHeight: GiltTokens.Space.minTouch)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .disabled(editor.busy || editor.map.meta.provinces.isEmpty)
                .opacity(editor.busy || editor.map.meta.provinces.isEmpty ? 0.45 : 1)
            }

            if editor.provinceMode == .auto {
                HStack(spacing: 6) {
                    ForEach(scalePresets) { p in
                        let active = editor.provinces == p.provinces && editor.nations == p.nations
                        Button {
                            GameFeel.shared.tap()
                            editor.provinces = p.provinces; editor.nations = p.nations
                            editor.recompute()
                        } label: {
                            VStack(spacing: 1) {
                                Text(p.shortTitle).font(Theme.label).foregroundStyle(active ? Theme.onAccent : Theme.ink)
                                Text("\(p.provinces)州·\(p.nations)国").font(Theme.caption).foregroundStyle(active ? Theme.tealInk.opacity(0.88) : Theme.ink2).lineLimit(1)
                            }
                            .frame(maxWidth: .infinity).frame(height: 42)
                            .background(active ? Theme.mark : Theme.wash.opacity(0.55), in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous).stroke(active ? Color.clear : Theme.hairline, lineWidth: 0.65))
                        }
                        .buttonStyle(PressStyle())
                    }
                }
                VStack(spacing: 8) {
                    PaperSlider(title: "州郡", value: Binding(get: { Double(editor.provinces) }, set: { editor.provinces = max(editor.nations, Int($0)) }), range: 10...Double(editor.maxProvinces), step: editor.maxProvinces >= 1200 ? 10 : 5, onEditingChanged: { if !$0 { editor.recompute() } }) { "\(Int($0))" }
                    PaperSlider(title: "国家", value: Binding(get: { Double(editor.nations) }, set: { editor.nations = Int($0); if editor.provinces < editor.nations { editor.provinces = editor.nations } }), range: 2...Double(editor.maxNations), step: 1, onEditingChanged: { if !$0 { editor.recompute() } }) { "\(Int($0))" }
                }
            } else {
                // 手绘州郡工具条：新建州 + 州色板 + 涂画/填充/吸管 + 笔径
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        Button { editor.addNewManualProvince() } label: {
                            HStack(spacing: 4) {
                                InkIcon(glyph: .plus, size: 13).foregroundStyle(Theme.onAccent)
                                Text("新建州").font(Theme.label).foregroundStyle(Theme.onAccent)
                            }
                            .padding(.horizontal, 10).frame(height: 32)
                            .background(Theme.commandSurface, in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous))
                        }
                        .buttonStyle(PressStyle())

                        ForEach(editor.provincePaletteIds.prefix(40), id: \.self) { pid in
                            let on = editor.activeProvinceId == pid
                            let hex = PreviewWorld.palette[pid % PreviewWorld.palette.count]
                            Button {
                                editor.activeProvinceId = pid
                                if editor.provinceTool == .pick { editor.provinceTool = .brush }
                                GameFeel.shared.tap()
                            } label: {
                                HStack(spacing: 5) {
                                    Circle().fill(Names.color(hex)).frame(width: 10, height: 10)
                                        .overlay(Circle().stroke(Theme.ink.opacity(0.22), lineWidth: 0.5))
                                    Text("州\(pid + 1)").font(Theme.caption).foregroundStyle(on ? Theme.tealInk : Theme.ink)
                                }
                                .padding(.horizontal, 9).frame(height: 32)
                                .background(on ? Theme.tealInk.opacity(0.10) : Theme.wash.opacity(0.55), in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous).stroke(on ? Theme.tealInk.opacity(0.65) : Theme.hairline, lineWidth: on ? 1.1 : 0.65))
                            }
                            .buttonStyle(PressStyle())
                        }
                    }
                }

                HStack(spacing: 6) {
                    ForEach(MapEditor.ProvinceTool.allCases) { pt in
                        let on = editor.provinceTool == pt
                        Button {
                            editor.provinceTool = pt; GameFeel.shared.tap()
                        } label: {
                            HStack(spacing: 4) {
                                InkIcon(glyph: pt.glyph, size: 14).foregroundStyle(on ? Theme.onAccent : Theme.ink)
                                Text(pt.rawValue).font(Theme.caption).foregroundStyle(on ? Theme.tealInk : Theme.ink).lineLimit(1)
                            }
                            .frame(maxWidth: .infinity).frame(height: 34)
                            .background(on ? Theme.mark : Theme.wash.opacity(0.55), in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous).stroke(on ? Color.clear : Theme.hairline, lineWidth: 0.65))
                        }
                        .buttonStyle(PressStyle())
                    }
                }

                if editor.provinceTool == .brush {
                    PaperSlider(title: "州界笔", value: $editor.radius, range: 4...80) { "\(Int($0))" }
                }
            }

            HStack(spacing: 10) {
                Button { editor.toTerrain() } label: { SecondaryLabel(title: "返回山川", symbol: "paintbrush.pointed") }
                Button { editor.toNations() } label: { PrimaryLabel(title: "下一步：划列国", symbol: "flag.2.crossed") }
                    .disabled(editor.busy || editor.map.meta.provinces.isEmpty).opacity(editor.busy || editor.map.meta.provinces.isEmpty ? 0.5 : 1)
            }
            .buttonStyle(PressStyle())
        }
    }
}

/// Step 3 划定列国画板：两排清晰疏朗工具栏（含「区域填国」BFS 填充），彻底告别 6 键挤成一团与文字折行重叠。
private struct EditorNationDeck: View {
    @ObservedObject var editor: MapEditor
    let onFound: () -> Void

    var body: some View {
        VStack(spacing: 9) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    Button { editor.quickAddNation() } label: {
                        HStack(spacing: 4) {
                            InkIcon(glyph: .plus, size: 13).foregroundStyle(Theme.onAccent)
                            Text("新建国").font(Theme.label).foregroundStyle(Theme.onAccent)
                        }
                        .padding(.horizontal, 11).frame(height: 34)
                        .background(Theme.commandSurface, in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous))
                    }
                    .buttonStyle(PressStyle())
                    .disabled(editor.seeds.count >= editor.maxNations).opacity(editor.seeds.count >= editor.maxNations ? 0.45 : 1)

                    ForEach(editor.seeds.indices, id: \.self) { i in
                        let count = editor.owners.filter { $0 == i }.count
                        let active = editor.selected == i
                        Button { editor.select(i); GameFeel.shared.tap() } label: {
                            HStack(spacing: 6) {
                                Circle().fill(Names.color(editor.nationHex(at: i))).frame(width: 11, height: 11)
                                    .overlay(Circle().stroke(Theme.ink.opacity(0.22), lineWidth: 0.6))
                                Text("\(i + 1)号 · \(count)州").font(Theme.label).foregroundStyle(active ? Theme.tealInk : Theme.ink)
                            }
                            .padding(.horizontal, 10).frame(height: 34)
                            .background(active ? Theme.tealInk.opacity(0.10) : Theme.wash.opacity(0.55), in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous).stroke(active ? Theme.tealInk.opacity(0.65) : Theme.hairline, lineWidth: active ? 1.1 : 0.65))
                        }
                        .buttonStyle(PressStyle())
                    }
                }
            }

            // 第一行：四大清晰模式按钮（涂疆土 / 区域填国 / 移都城 / 点地建国）
            HStack(spacing: 6) {
                nationToolButton(.paint, title: "涂疆土", glyph: .brush)
                nationToolButton(.fill, title: "区域填国", glyph: .views)
                nationToolButton(.capital, title: "移都城", glyph: .nation)
                nationToolButton(.found, title: "点地建国", glyph: .plus)
            }

            // 第二行：辅助操控（单州/连片 + 山河重分 + 删此国）
            HStack(spacing: 6) {
                Button {
                    GameFeel.shared.tap()
                    withAnimation(Motion.tap) { editor.paintCluster.toggle() }
                } label: {
                    HStack(spacing: 4) {
                        InkIcon(glyph: .region, size: 14).foregroundStyle(editor.paintCluster ? Theme.tealInk : Theme.ink)
                        Text(editor.paintCluster ? "连片涂抹" : "单州涂抹").font(Theme.caption).foregroundStyle(editor.paintCluster ? Theme.tealInk : Theme.ink)
                    }
                    .frame(maxWidth: .infinity).frame(height: 32)
                    .background(editor.paintCluster ? Theme.mark : Theme.wash.opacity(0.55), in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous).stroke(editor.paintCluster ? Theme.goldRim : Theme.hairline, lineWidth: 0.65))
                }
                .buttonStyle(PressStyle())

                Button { editor.rebalanceOrganically() } label: {
                    HStack(spacing: 4) {
                        InkIcon(glyph: .swap, size: 14).foregroundStyle(Theme.ink)
                        Text("山河重分").font(Theme.caption).foregroundStyle(Theme.ink)
                    }
                    .frame(maxWidth: .infinity).frame(height: 32)
                    .background(Theme.wash.opacity(0.55), in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous).stroke(Theme.hairline, lineWidth: 0.65))
                }
                .buttonStyle(PressStyle())

                Button { editor.removeSelected() } label: {
                    HStack(spacing: 4) {
                        InkIcon(glyph: .trash, size: 14).foregroundStyle(Theme.seal)
                        Text("删此国").font(Theme.caption).foregroundStyle(Theme.seal)
                    }
                    .frame(maxWidth: .infinity).frame(height: 32)
                    .background(Theme.wash.opacity(0.55), in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous).stroke(Theme.hairline, lineWidth: 0.65))
                }
                .buttonStyle(PressStyle())
                .disabled(editor.seeds.count <= 2).opacity(editor.seeds.count <= 2 ? 0.38 : 1)
            }

            Text(nationHint)
                .font(Theme.caption).foregroundStyle(Theme.ink2).frame(maxWidth: .infinity, alignment: .leading).lineLimit(2)

            HStack(spacing: 10) {
                Button { editor.backToProvinces() } label: { SecondaryLabel(title: "返回分州郡", symbol: "square.grid.3x3") }
                Button(action: onFound) { PrimaryLabel(title: "开辟天下", symbol: "flag.fill") }
            }
            .buttonStyle(PressStyle())
        }
    }

    private func nationToolButton(_ tool: MapEditor.NationTool, title: String, glyph: InkGlyph) -> some View {
        let on = editor.nationTool == tool
        return Button {
            withAnimation(Motion.tap) { editor.nationTool = tool }
            GameFeel.shared.tap()
        } label: {
            HStack(spacing: 4) {
                InkIcon(glyph: glyph, size: 14).foregroundStyle(on ? Theme.onAccent : Theme.ink)
                Text(title).font(Theme.caption).foregroundStyle(on ? Theme.tealInk : Theme.ink).lineLimit(1).minimumScaleFactor(0.85)
            }
            .padding(.horizontal, 6).frame(maxWidth: .infinity).frame(height: 34)
            .background(on ? Theme.mark : Theme.wash.opacity(0.55), in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous).stroke(on ? Color.clear : Theme.hairline, lineWidth: 0.65))
        }
        .buttonStyle(PressStyle())
    }

    private var nationHint: String {
        switch editor.nationTool {
        case .paint: return editor.paintCluster ? "连片画笔：点涂将一并划入周边邻州；点别国都城可直接切国。" : "逐州画笔：轻点或划过州郡划入所选国；支持顶部撤销与重做。"
        case .fill: return "区域填国：轻点某国一片连续领土，一键将相连非都城州全部划归所选国。"
        case .capital: return "移都模式：轻点任意州郡设为所选国家的新都城。"
        case .found: return "建国模式：轻点任意非都城州郡在此立国，或直接点「+ 新建国」。"
        }
    }
}
