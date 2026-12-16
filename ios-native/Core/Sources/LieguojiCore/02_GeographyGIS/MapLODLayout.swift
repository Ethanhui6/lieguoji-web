import Foundation
#if canImport(Glibc)
import Glibc
#elseif canImport(Darwin)
import Darwin
#endif

/// v17.7.0 舆图四级缩放 LOD 与 8 方位动态网格无重叠避让引擎（#187 / #188 / #191 / #192 / #198 / #201）：
/// - 纯 Foundation、零 UIKit/Metal 依赖，Linux `swift test` 与 iOS 120Hz 渲染共用同一套确定性算法；
/// - 4 级缩放 LOD（L1 全局远景 / L2 洲域中景 / L3 战区近景 / L4 战术特写）内置滞回带防缩放边界闪烁；
/// - 屏幕空间 O(1) 哈希网格碰撞器（无硬 96 项截断上限），为每座城池在 8 方位（正北/东北/正东/东南/正南/西南/正西/西北）
///   智能寻址，确保城名与自适应矢量城标恒定保留 4pt 呼吸间距且任意两字块零重叠；
/// - 支持「极简赏图 / 标准舆图 / 详尽战略」三档图例密度过滤。
public enum MapLODLayout {

    public enum ZoomLOD: Int, Codable, CaseIterable, Sendable, Comparable {
        case l1Global   = 1 // 全局远景 (scale < 0.95)
        case l2Regional = 2 // 洲域中景 (0.95 ..< 1.85)
        case l3Theater  = 3 // 战区近景 (1.85 ..< 3.20)
        case l4Tactical = 4 // 战术特写 (scale >= 3.20)

        public static func < (lhs: ZoomLOD, rhs: ZoomLOD) -> Bool { lhs.rawValue < rhs.rawValue }

        public var label: String {
            switch self {
            case .l1Global:   return "全局远景"
            case .l2Regional: return "洲域中景"
            case .l3Theater:  return "战区近景"
            case .l4Tactical: return "战术特写"
            }
        }

        /// 大国国名在该 LOD 下的最高柔和不透明度（L3/L4 自动隐退为宣纸底纹，绝不压盖城池与军团）
        public var nationWatermarkAlphaCap: Float {
            switch self {
            case .l1Global:   return 0.94
            case .l2Regional: return 0.88
            case .l3Theater:  return 0.34
            case .l4Tactical: return 0.22
            }
        }

        /// 带有滞回区间（±0.08 scale）的 LOD 判定，彻底杜绝双指微缩放临界点文字闪烁（#201）。
        public static func resolve(scale: Float, previous: ZoomLOD? = nil) -> ZoomLOD {
            let h: Float = 0.08
            if let prev = previous {
                switch prev {
                case .l1Global:
                    if scale < 0.95 + h { return .l1Global }
                case .l2Regional:
                    if scale >= 0.95 - h && scale < 1.85 + h { return .l2Regional }
                case .l3Theater:
                    if scale >= 1.85 - h && scale < 3.20 + h { return .l3Theater }
                case .l4Tactical:
                    if scale >= 3.20 - h { return .l4Tactical }
                }
            }
            if scale < 0.95 { return .l1Global }
            if scale < 1.85 { return .l2Regional }
            if scale < 3.20 { return .l3Theater }
            return .l4Tactical
        }
    }

    public enum LegendDensity: String, Codable, CaseIterable, Sendable {
        case minimal  = "minimal"   // 极简赏图
        case standard = "standard"  // 标准舆图
        case detailed = "detailed"  // 详尽战略

        public var label: String {
            switch self {
            case .minimal:  return "极简赏图"
            case .standard: return "标准舆图"
            case .detailed: return "详尽战略"
            }
        }

        public var budgetMultiplier: Float {
            switch self {
            case .minimal:  return 0.55
            case .standard: return 1.00
            case .detailed: return 1.55
            }
        }
    }

    /// v38.5.6（吸收 FMS v2 2026.11.18）：国名 4 种排布算法（全部直连 Metal GPU 世界空间静态烘焙，拖屏缩放 0.00ms CPU）。
    public enum NationLabelLayout: String, Codable, CaseIterable, Sendable {
        case curved     = "curved"     // 领土弯曲（默认：沿距离场深腹二次贝塞尔脊线舒展）
        case horizontal = "horizontal" // 水平腹地（经典古籍舆图端正横排）
        case dualLine   = "dual_line"  // 最长直线双行（长国号自动折为上下双行正楷，贴合主轴）
        case arch       = "arch"       // 腹地弧形（优雅上拱的古典制图弧线）

        public var label: String {
            switch self {
            case .curved:     return "领土弯曲"
            case .horizontal: return "水平腹地"
            case .dualLine:   return "直线双行"
            case .arch:       return "腹地弧形"
            }
        }
    }

    public struct NationLabelLine: Sendable, Equatable {
        public let text: String
        public let x0: Float, y0: Float
        public let x1: Float, y1: Float
        public let x2: Float, y2: Float
        public let emScale: Float
        public init(text: String, x0: Float, y0: Float, x1: Float, y1: Float, x2: Float, y2: Float, emScale: Float) {
            self.text = text
            self.x0 = x0; self.y0 = y0
            self.x1 = x1; self.y1 = y1
            self.x2 = x2; self.y2 = y2
            self.emScale = emScale
        }
    }

    /// 将较长国名智能拆分为均衡的上下双行（4 字及以上中文或含空格的多词国名），避免把二字短名硬拆散。
    public static func splitDualLine(_ text: String) -> [String] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        if trimmed.contains(" ") {
            let words = trimmed.split(separator: " ").map(String.init)
            if words.count >= 2 {
                let mid = (words.count + 1) / 2
                return [words[..<mid].joined(separator: " "), words[mid...].joined(separator: " ")]
            }
        }
        let chars = Array(trimmed)
        guard chars.count >= 4 else { return [trimmed] }
        let suffixBreaks = ["帝国", "王国", "民国", "公国", "联邦", "合众", "苏维", "幕府", "汗国", "政权", "共和", "自治", "联盟", "军阀", "王朝"]
        for suf in suffixBreaks {
            if trimmed.hasSuffix(suf) {
                let sLen = suf.count
                if chars.count - sLen >= 2 {
                    return [String(chars[..<(chars.count - sLen)]), suf]
                }
            }
        }
        let mid = (chars.count + 1) / 2
        return [String(chars[..<mid]), String(chars[mid...])]
    }

    /// 根据所选 `NationLabelLayout` 将原始国家脊线 `((x0,y0),(x1,y1),(x2,y2))` 映射为 1 条或 2 条世界空间二次贝塞尔文字脊线。
    public static func buildNationLabelLines(
        text: String,
        centerX: Float,
        centerY: Float,
        angle: Float,
        worldEm: Float,
        spineX0: Float, spineY0: Float,
        spineX1: Float, spineY1: Float,
        spineX2: Float, spineY2: Float,
        layout: NationLabelLayout
    ) -> [NationLabelLine] {
        guard !text.isEmpty else { return [] }
        let chordDX = spineX2 - spineX0
        let chordDY = spineY2 - spineY0
        let chordLen = max(worldEm * 1.4, (chordDX * chordDX + chordDY * chordDY).squareRoot())
        let halfSpan = chordLen * 0.5

        switch layout {
        case .curved:
            return [NationLabelLine(
                text: text,
                x0: spineX0, y0: spineY0,
                x1: spineX1, y1: spineY1,
                x2: spineX2, y2: spineY2,
                emScale: 1.0
            )]

        case .horizontal:
            return [NationLabelLine(
                text: text,
                x0: centerX - halfSpan, y0: centerY,
                x1: centerX, y1: centerY,
                x2: centerX + halfSpan, y2: centerY,
                emScale: 1.0
            )]

        case .dualLine:
            let parts = splitDualLine(text)
            let ux: Float
            let uy: Float
            if chordLen > 1.5 {
                let sign: Float = chordDX < 0 ? -1.0 : 1.0
                ux = (chordDX / chordLen) * sign
                uy = (chordDY / chordLen) * sign
            } else {
                let clamped = max(-0.55, min(0.55, Double(angle)))
                ux = Float(cos(clamped))
                uy = Float(sin(clamped))
            }
            if parts.count < 2 {
                return [NationLabelLine(
                    text: text,
                    x0: centerX - ux * halfSpan, y0: centerY - uy * halfSpan,
                    x1: centerX, y1: centerY,
                    x2: centerX + ux * halfSpan, y2: centerY + uy * halfSpan,
                    emScale: 1.0
                )]
            }
            // 屏幕坐标系 Y 向下：法向 (nx, ny) 指向下方以排第二行
            let rawNX = -uy, rawNY = ux
            let nSign: Float = rawNY < 0 ? -1.0 : 1.0
            let nx = rawNX * nSign, ny = rawNY * nSign
            let lineEmScale: Float = 0.84
            let lineOffset = worldEm * lineEmScale * 0.62
            let lineHalf = halfSpan * 0.92
            let topX = centerX - nx * lineOffset, topY = centerY - ny * lineOffset
            let botX = centerX + nx * lineOffset, botY = centerY + ny * lineOffset
            return [
                NationLabelLine(
                    text: parts[0],
                    x0: topX - ux * lineHalf, y0: topY - uy * lineHalf,
                    x1: topX, y1: topY,
                    x2: topX + ux * lineHalf, y2: topY + uy * lineHalf,
                    emScale: lineEmScale
                ),
                NationLabelLine(
                    text: parts[1],
                    x0: botX - ux * lineHalf, y0: botY - uy * lineHalf,
                    x1: botX, y1: botY,
                    x2: botX + ux * lineHalf, y2: botY + uy * lineHalf,
                    emScale: lineEmScale
                )
            ]

        case .arch:
            // 古典地图上拱弧线（Y 向下故拱顶向上偏移 -bow）
            let bow = min(worldEm * 1.45, chordLen * 0.19)
            return [NationLabelLine(
                text: text,
                x0: centerX - halfSpan, y0: centerY + bow * 0.36,
                x1: centerX, y1: centerY - bow * 0.82,
                x2: centerX + halfSpan, y2: centerY + bow * 0.36,
                emScale: 0.98
            )]
        }
    }

    public enum CityTier: Int, Sendable {
        case capital = 0
        case provinceSeat = 1
        case county = 2
    }

    public struct ScreenRect: Equatable, Sendable {
        public let minX: Float, maxX: Float, minY: Float, maxY: Float
        public init(minX: Float, maxX: Float, minY: Float, maxY: Float) {
            self.minX = minX; self.maxX = maxX; self.minY = minY; self.maxY = maxY
        }
        @inline(__always)
        public func intersects(_ other: ScreenRect) -> Bool {
            minX < other.maxX && maxX > other.minX && minY < other.maxY && maxY > other.minY
        }
    }

    /// Screen bounds of the dry site and its one-sided landing. The city
    /// anchor, ownership and the map's picking geometry are not moved.
    public struct SettlementFootprint: Sendable {
        public let district: ScreenRect
        public let waterfront: ScreenRect?

        public init?(center: SIMD2<Float>, half: SIMD2<Float>, turn: SIMD2<Float>,
                     grade: SIMD2<Float>, height: Float, scale: Float, basis: SIMD4<Float>,
                     landing: (offset: SIMD2<Float>, outward: SIMD2<Float>, sea: Bool,
                               factor: Float, start: SIMD2<Float>, bend: SIMD2<Float>)? = nil) {
            guard scale.isFinite, scale > 0, half.x > 0, half.y > 0, height >= 0 else { return nil }
            // Match palaceVertex: turn the building, then apply the slope
            // in world coordinates, yaw, pitch and finally the roof lift.
            func project(_ v: SIMD2<Float>, slope: SIMD2<Float> = .zero) -> SIMD2<Float> {
                let z = slope.x * v.x + slope.y * v.y
                return SIMD2(basis.x * v.x - basis.y * v.y,
                             (basis.y * v.x + basis.x * v.y) * basis.z - z * basis.w) * scale
            }
            func box(_ at: SIMD2<Float>, _ x: SIMD2<Float>, _ y: SIMD2<Float>, _ roof: Float) -> ScreenRect? {
                let w = abs(x.x) + abs(y.x), h = abs(x.y) + abs(y.y)
                let top = at.y - h - roof * scale * basis.w
                guard w > 0, h > 0, (at.x - w).isFinite, (at.x + w).isFinite,
                      top.isFinite, (at.y + h).isFinite, top <= at.y + h else { return nil }
                return ScreenRect(minX: at.x - w, maxX: at.x + w, minY: top, maxY: at.y + h)
            }
            let x = project(turn * half.x, slope: grade)
            let y = project(SIMD2(-turn.y, turn.x) * half.y, slope: grade)
            guard let block = box(center, x, y, height) else { return nil }
            district = block
            guard let bank = landing, bank.factor > 0, bank.factor.isFinite else { waterfront = nil; return }
            // The dry apron extends 1.45 units inland. Only sea/lake piers
            // continue into the water. The approach can bend outside the lot.
            let n = bank.outward, k = bank.factor
            let far: Float = bank.sea ? 1.1 : 0
            let mid = center + project(bank.offset + n * ((far - 1.45) * 0.5 * k))
            let quayHalf: Float = bank.sea ? 1.62 : 1.38
            let reach: Float = quayHalf * k
            let across = project(SIMD2<Float>(n.y * reach, -n.x * reach))
            let along = project(n * ((far + 1.45) * 0.5 * k))
            guard let quay = box(mid, across, along, 1.8 * k) else { waterfront = nil; return }
            let a = center + project(bank.start), b = center + project(bank.bend)
            let pad = 0.24 * k * scale
            waterfront = ScreenRect(minX: min(quay.minX, min(a.x, b.x) - pad),
                                    maxX: max(quay.maxX, max(a.x, b.x) + pad),
                                    minY: min(quay.minY, min(a.y, b.y) - pad),
                                    maxY: max(quay.maxY, max(a.y, b.y) + pad))
        }
    }

    public struct CityCandidate: Sendable {
        public let id: Int
        public let screenX: Float
        public let screenY: Float
        public let textWidthPx: Float
        public let textHeightPx: Float
        public let emblemRadiusPx: Float
        public let tier: CityTier
        public let priority: Float
        public let forceShow: Bool
        /// 只在同一城心有地标时供第二圈排字使用，城徽、点击坐标均保持原值。
        public let landmarkBounds: ScreenRect?
        public let settlement: SettlementFootprint?

        public init(
            id: Int,
            screenX: Float,
            screenY: Float,
            textWidthPx: Float,
            textHeightPx: Float,
            emblemRadiusPx: Float,
            tier: CityTier,
            priority: Float,
            forceShow: Bool = false,
            landmarkBounds: ScreenRect? = nil,
            settlement: SettlementFootprint? = nil
        ) {
            self.id = id
            self.screenX = screenX
            self.screenY = screenY
            self.textWidthPx = textWidthPx
            self.textHeightPx = textHeightPx
            self.emblemRadiusPx = emblemRadiusPx
            self.tier = tier
            self.priority = priority
            self.forceShow = forceShow
            self.landmarkBounds = landmarkBounds
            self.settlement = settlement
        }
    }

    public struct PlacedLabel: Sendable, Equatable {
        public let id: Int
        /// 相对于城池世界坐标投影点的屏幕偏移（px）
        public let offsetX: Float
        public let offsetY: Float
        /// 选中的方位索引（0=N, 1=S, 2=E, 3=W, 4=NE, 5=NW, 6=SE, 7=SW）
        public let anchorIndex: Int
        public let rect: ScreenRect
    }

    /// v19.0.0 屏幕空间自适应城池微章半径（pt）：整体大幅收敛不挡视角，且高倍缩放依然精致克制。
    public static func adaptiveEmblemRadiusPx(tier: CityTier, scale: Float, iconScale: Float = 1.0) -> Float {
        let clampedScale = max(0.35, min(5.0, scale))
        let t = (clampedScale - 0.35) / 4.65
        let base: Float
        switch tier {
        case .capital:      base = 3.8 + t * 2.4   // 3.8pt .. 6.2pt 半径（远景纤巧、近景清晰）
        case .provinceSeat: base = 3.0 + t * 1.4   // 3.0pt .. 4.4pt 半径
        case .county:       base = 2.5 + t * 0.9   // 2.5pt .. 3.4pt 半径
        }
        return base * max(0.7, min(1.4, iconScale))
    }

    /// v19.0.0 城标缩放显现门槛：远景/中景严格留白不遮挡疆域与军团，仅放大至战区/战术近景才逐级平滑浮现。
    public static func cityEmblemAlpha(tier: CityTier, scale: Float, selected: Bool) -> Float {
        if selected { return 1.0 }
        switch tier {
        case .capital:
            if scale < 0.72 { return 0.0 }
            return min(0.94, max(0.0, (scale - 0.72) / 0.42))
        case .provinceSeat:
            if scale < 2.05 { return 0.0 }
            return min(0.90, max(0.0, (scale - 2.05) / 0.48))
        case .county:
            if scale < 3.20 { return 0.0 }
            return min(0.84, max(0.0, (scale - 3.20) / 0.45))
        }
    }

    /// O(1) 屏幕空间哈希网格碰撞器（无硬上限，线性扩容零重叠；支持 `ownerId` 使城名不与自身微章误判冲突、仍严防压到其他城池微章）。
    public struct SpatialGrid: Sendable {
        private struct Entry: Sendable {
            let rect: ScreenRect
            let ownerId: Int
            let next: Int
        }
        private let cellSize: Float
        // 各格只记录首项，跨格的矩形分别挂入各自的链。整帧共用一份连续存储，
        // 清场时保留容量，不再为每个非空小格重建数组。
        private var heads: [Int: Int] = [:]
        private var entries: [Entry] = []

        public init(cellSize: Float = 64.0) {
            self.cellSize = max(16.0, cellSize)
        }

        public mutating func clear() {
            // 偶发的超大屏幕占位不常驻。该阈值仅限制清场后保留的容量，绝不裁剪本帧。
            let keep = entries.count <= 8192
            heads.removeAll(keepingCapacity: keep)
            entries.removeAll(keepingCapacity: keep)
        }

        private func key(_ cx: Int, _ cy: Int) -> Int {
            (cx &* 73856093) ^ (cy &* 19349663)
        }

        public func overlaps(_ r: ScreenRect, ignoringOwner: Int? = nil) -> Bool {
            let x0 = Int(floor(r.minX / cellSize)), x1 = Int(floor(r.maxX / cellSize))
            let y0 = Int(floor(r.minY / cellSize)), y1 = Int(floor(r.maxY / cellSize))
            for cy in y0...y1 {
                for cx in x0...x1 {
                    var index = heads[key(cx, cy)] ?? -1
                    while index >= 0 {
                        let other = entries[index]
                        // 只问是否相交，后插入的先检查不影响排版顺序。
                        if ignoringOwner != other.ownerId && r.intersects(other.rect) { return true }
                        index = other.next
                    }
                }
            }
            return false
        }

        public mutating func insert(_ r: ScreenRect, ownerId: Int = -1) {
            let x0 = Int(floor(r.minX / cellSize)), x1 = Int(floor(r.maxX / cellSize))
            let y0 = Int(floor(r.minY / cellSize)), y1 = Int(floor(r.maxY / cellSize))
            for cy in y0...y1 {
                for cx in x0...x1 {
                    let next = heads.updateValue(entries.count, forKey: key(cx, cy)) ?? -1
                    entries.append(Entry(rect: r, ownerId: ownerId, next: next))
                }
            }
        }
    }

    /// 军牌跟随军团，优先下方，遇到城名或其他军牌才移到上方。碰撞按文字实宽计算。
    /// 城名使用独立的只读网格，不因军团移动反复重排。
    public static func placeTroopBadge(
        x: Float, y: Float, lift: Float, width: Float, height: Float,
        viewportWidth: Float, viewportHeight: Float,
        cities: SpatialGrid, badges: inout SpatialGrid, extraTiers: Int = 0,
        preferAbove: Bool = false
    ) -> Float? {
        let halfW = width * 0.5 + 1.5
        let halfH = height * 0.5 + 1.0
        guard width > 0, height > 0, lift > 0,
              x >= halfW, x + halfW <= viewportWidth, y >= 0, y <= viewportHeight,
              viewportWidth.isFinite, viewportHeight.isFinite else { return nil }
        // Ordinary markers try two sides. Only focused units get further
        // positions, always directly above/below their unchanged map point.
        let attempts = 2 + 2 * min(2, max(0, extraTiers))
        for side in 0..<attempts {
            let distance = lift + Float(side / 2) * (height + 4)
            // 只沿用上一帧的方向，距离、碰撞和可点选区域都按本帧重算。
            let dy = side.isMultiple(of: 2) != preferAbove ? distance : -distance
            let centerY = y + dy
            guard centerY >= halfH, centerY + halfH <= viewportHeight else { continue }
            let rect = ScreenRect(minX: x - halfW, maxX: x + halfW, minY: centerY - halfH, maxY: centerY + halfH)
            guard !cities.overlaps(rect), !badges.overlaps(rect) else { continue }
            badges.insert(rect)
            return dy
        }
        return nil
    }

    /// Find the closest clear side of the district, only sliding along an
    /// edge if a pier, neighbouring site, title or control occupies its middle.
    private static func nearDistrict(_ c: CityCandidate, bounds: ScreenRect, grid: SpatialGrid,
                                     width: Float, height: Float, gap: Float, preferred: Int?) -> PlacedLabel? {
        guard bounds.maxX > 0, bounds.minX < width, bounds.maxY > 0, bounds.minY < height else { return nil }
        let w = c.textWidthPx * 0.5 + 4, h = c.textHeightPx * 0.5 + 2.5
        guard 2 * w + 4 <= width, 2 * h + 4 <= height else { return nil }
        let shiftX = (bounds.maxX - bounds.minX) * 0.36
        let shiftY = (bounds.maxY - bounds.minY) * 0.36
        // Reuse a clear side through small pans/rotations. A long offset
        // inherited from a different view must not pin the label far away.
        var best: PlacedLabel?
        var cost = Float.infinity
        for idx in 0..<12 {
            let side = idx % 4
            let shift: Float = idx < 4 ? 0 : (idx < 8 ? 1 : -1)
            let x, y: Float
            if side < 2 {
                x = max(w + 2, min(width - w - 2, c.screenX + shift * shiftX))
                y = side == 0 ? bounds.minY - h - gap : bounds.maxY + h + gap
            } else {
                x = side == 2 ? bounds.maxX + w + gap : bounds.minX - w - gap
                y = max(h + 2, min(height - h - 2, c.screenY + shift * shiftY))
            }
            guard x - w >= 2, x + w <= width - 2, y - h >= 2, y + h <= height - 2 else { continue }
            let dx = x - c.screenX, dy = y - c.screenY
            let score = (dx * dx + dy * dy).squareRoot() - (idx == preferred ? 7 : 0)
            guard score < cost else { continue }
            let box = ScreenRect(minX: x - w, maxX: x + w, minY: y - h, maxY: y + h)
            guard !grid.overlaps(box) else { continue }
            best = PlacedLabel(id: c.id, offsetX: dx, offsetY: dy, anchorIndex: idx, rect: box)
            cost = score
        }
        return best
    }

    /// Kept by one viewport. Reuse the ordering only, never the projected
    /// positions, occupancy, selected anchor or layout outcome of another frame.
    public struct CityLabelOrder: Sendable {
        private struct Key: Equatable, Sendable {
            let id: Int
            let tier: CityTier
            let priority: Float
            let force: Bool

            init(_ item: CityCandidate, sticky: Set<Int>) {
                id = item.id
                tier = item.tier
                priority = item.priority + (sticky.contains(item.id) ? 350 : 0)
                force = item.forceShow
            }

            func before(_ other: Key) -> Bool {
                if force != other.force { return force }
                if tier != other.tier { return tier.rawValue < other.tier.rawValue }
                if priority != other.priority { return priority > other.priority }
                return id < other.id
            }
        }
        private var keys = [Key]()
        private var indices = [Int]()
        fileprivate var scratch = SpatialGrid(cellSize: 64)
        public init() {}

        fileprivate mutating func order(_ items: [CityCandidate], sticky: Set<Int>) -> [Int] {
            if keys.count == items.count {
                var unchanged = true
                for i in items.indices where keys[i] != Key(items[i], sticky: sticky) {
                    unchanged = false
                    break
                }
                if unchanged { return indices }
            }
            keys.removeAll(keepingCapacity: true)
            keys.reserveCapacity(items.count)
            for item in items { keys.append(Key(item, sticky: sticky)) }
            indices = items.indices.sorted { keys[$0].before(keys[$1]) }
            return indices
        }
    }

    /// 8 方位智能防遮挡排布（v19.0.0 增强稳态锚点记忆与粘性防闪烁）：
    /// - 恒定 4pt 城标呼吸间距（`clearance = 4.0`）；
    /// - 优先复用上一帧稳定方位 `preferredAnchors` 并为已在屏城名 `stickyIds` 提供同级稳态加权，彻底消灭微拖/微缩放闪跳；
    /// - 所有通过的文字盒与预占盒（国名/城标）严格两两零重叠！
    public static func placeLabels(
        candidates: [CityCandidate],
        preoccupied: [ScreenRect],
        viewportWidth: Float,
        viewportHeight: Float,
        lod: ZoomLOD,
        density: LegendDensity = .standard,
        clearancePx: Float = 4.0,
        preferredAnchors: [Int: Int] = [:],
        stickyIds: Set<Int> = []
    ) -> [PlacedLabel] {
        var order = CityLabelOrder()
        return placeLabels(candidates: candidates, preoccupied: preoccupied,
                           viewportWidth: viewportWidth, viewportHeight: viewportHeight,
                           lod: lod, density: density, clearancePx: clearancePx,
                           preferredAnchors: preferredAnchors, stickyIds: stickyIds, order: &order)
    }

    public static func placeLabels(
        candidates: [CityCandidate],
        preoccupied: [ScreenRect],
        viewportWidth: Float,
        viewportHeight: Float,
        lod: ZoomLOD,
        density: LegendDensity = .standard,
        clearancePx: Float = 4.0,
        preferredAnchors: [Int: Int] = [:],
        stickyIds: Set<Int> = [],
        order: inout CityLabelOrder
    ) -> [PlacedLabel] {
        var grid = SpatialGrid(cellSize: 64)
        swap(&grid, &order.scratch)
        defer {
            grid.clear()
            swap(&grid, &order.scratch)
        }
        for rect in preoccupied {
            grid.insert(rect)
        }

        // 根据视口面积与 LOD + 图例密度自适应预算（高倍率不再被死板 96 截断）
        let areaFactor = max(0.75, min(2.6, (viewportWidth * viewportHeight) / (390.0 * 844.0)))
        let lodBase: Float
        switch lod {
        case .l1Global:   lodBase = 16
        case .l2Regional: lodBase = 34
        case .l3Theater:  lodBase = 68
        case .l4Tactical: lodBase = 140
        }
        let maxCount = max(10, Int((lodBase * areaFactor * density.budgetMultiplier).rounded()))

        // 先按 forceShow > tier > (priority + 同级粘性防抖加权) 排序
        let ordered = order.order(candidates, sticky: stickyIds)

        // 先把高优先级帝都城标自身占位写入网格（带 ownerId：避免其他城名压到帝都徽标，同时不误伤帝都自身城名！）
        for index in ordered {
            let c = candidates[index]
            if let model = c.settlement {
                grid.insert(model.district)
                if let quay = model.waterfront { grid.insert(quay) }
                continue
            }
            guard c.tier == .capital || c.forceShow else { continue }
            let er = c.emblemRadiusPx + 2.0
            grid.insert(ScreenRect(minX: c.screenX - er, maxX: c.screenX + er, minY: c.screenY - er, maxY: c.screenY + er), ownerId: c.id)
        }

        var placed = [PlacedLabel]()
        placed.reserveCapacity(min(ordered.count, maxCount))

        // 8 方位候选偏移方向（N, S, E, W, NE, NW, SE, SW）
        let padX: Float = 4.0
        let padY: Float = 2.5

        for index in ordered {
            let c = candidates[index]
            if !c.forceShow && placed.count >= maxCount { break }
            // LOD 层级筛选：L1 只显国都（或详尽模式少量重镇），L2 显国都+州治，L3/L4 全开
            if !c.forceShow {
                if lod == .l1Global && c.tier == .county { continue }
                if lod == .l1Global && density == .minimal && c.tier != .capital { continue }
                if lod == .l2Regional && density == .minimal && c.tier == .county { continue }
            }

            if let model = c.settlement {
                if let hit = nearDistrict(c, bounds: model.district, grid: grid, width: viewportWidth,
                                          height: viewportHeight, gap: max(1.5, clearancePx - padY),
                                          preferred: preferredAnchors[c.id]) {
                    grid.insert(hit.rect)
                    placed.append(hit)
                }
                continue
            }
            let halfW = c.textWidthPx * 0.5
            let halfH = c.textHeightPx * 0.5
            let gap = c.emblemRadiusPx + clearancePx
            let diagGap = gap * 0.78

            // 先试上帧锚点，再按固定方向补齐，不为每个候选分配偏移表和顺序数组。
            let preferred = preferredAnchors[c.id] ?? 0
            let count = c.landmarkBounds == nil ? 8 : 12
            let first = (0..<count).contains(preferred) ? preferred : 0
            var chosen: PlacedLabel?
            for attempt in 0..<count {
                let idx = attempt == 0 ? first : (attempt <= first ? attempt - 1 : attempt)
                let off: (Float, Float)
                switch idx {
                case 0: off = (0, -(gap + halfH))
                case 1: off = (0, gap + halfH)
                case 2: off = (gap + halfW, 0)
                case 3: off = (-(gap + halfW), 0)
                case 8...11:
                    // 港口或多处地标环绕同一座城时，仅向实际外沿多让出 1.5 点。
                    guard let b = c.landmarkBounds else { continue }
                    switch idx {
                    case 8: off = (0, max(gap, b.maxY - c.screenY + padY + 1.5) + halfH)
                    case 9: off = (0, -(max(gap, c.screenY - b.minY + padY + 1.5) + halfH))
                    case 10: off = (max(gap, b.maxX - c.screenX + padX + 1.5) + halfW, 0)
                    default: off = (-(max(gap, c.screenX - b.minX + padX + 1.5) + halfW), 0)
                    }
                default:
                    let dx = diagGap + halfW * 0.72
                    let dy = diagGap + halfH
                    off = (idx.isMultiple(of: 2) ? dx : -dx, idx < 6 ? -dy : dy)
                }
                let cx = c.screenX + off.0
                let cy = c.screenY + off.1
                let box = ScreenRect(
                    minX: cx - halfW - padX,
                    maxX: cx + halfW + padX,
                    minY: cy - halfH - padY,
                    maxY: cy + halfH + padY
                )
                if box.minX < 2 || box.maxX > viewportWidth - 2 || box.minY < 2 || box.maxY > viewportHeight - 2 {
                    continue
                }
                if !grid.overlaps(box, ignoringOwner: c.id) {
                    chosen = PlacedLabel(id: c.id, offsetX: off.0, offsetY: off.1, anchorIndex: idx, rect: box)
                    break
                }
            }

            if let hit = chosen {
                grid.insert(hit.rect, ownerId: -1)
                // 国都和选中城池已经按同一 owner 预留了半径更大的 2 点边距。
                if c.tier != .capital && !c.forceShow {
                    let er = c.emblemRadiusPx + 1.5
                    grid.insert(ScreenRect(minX: c.screenX - er, maxX: c.screenX + er, minY: c.screenY - er, maxY: c.screenY + er), ownerId: c.id)
                }
                placed.append(hit)
            } else if c.forceShow, c.screenX >= 0, c.screenX <= viewportWidth,
                      c.screenY >= 0, c.screenY <= viewportHeight {
                // 角落的选中城名可沿边内收；仍不可直接盖住已有文字。
                let dx = halfW + padX, dy = halfH + padY
                guard dx * 2 + 4 <= viewportWidth, dy * 2 + 4 <= viewportHeight else { continue }
                let cx = min(viewportWidth - 2 - dx, max(2 + dx, c.screenX))
                for idx in 0...1 {
                    let cy = c.screenY + (idx == 0 ? -1 : 1) * (gap + halfH)
                    guard cy >= dy + 2, cy + dy <= viewportHeight - 2 else { continue }
                    let box = ScreenRect(minX: cx - dx, maxX: cx + dx, minY: cy - dy, maxY: cy + dy)
                    guard !grid.overlaps(box, ignoringOwner: c.id) else { continue }
                    grid.insert(box)
                    placed.append(PlacedLabel(id: c.id, offsetX: cx - c.screenX, offsetY: cy - c.screenY, anchorIndex: idx, rect: box))
                    break
                }
            }
        }
        return placed
    }
}
