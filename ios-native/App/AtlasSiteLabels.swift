import Foundation

/// 区域舆图都城与据点铭牌的纯几何避让排版器。
///
/// 保持原四向（右、左、上、下）优先，四向均不可用时再依次尝试四个紧贴点位的斜向候选
/// （右上、左上、右下、左下）。返回不含外扩边距的文字原始矩形；判定越界与遮挡时统一使用
/// 水平 2pt、垂直 1pt 的外扩矩形。
enum AtlasSiteLabels {
    /// 局内画幅为地图等比居中后的矩形。先去掉留白再交给预览相机，
    /// 不能分别按宽高拉伸，否则日本和世界图的地物会偏离海岸。
    struct FeatureFrame {
        let aspect: CGFloat
        let width: CGFloat
        let height: CGFloat
        private let fit: CGFloat

        init(width: Int, height: Int, aspect: CGFloat) {
            self.aspect = aspect
            self.width = CGFloat(width)
            self.height = CGFloat(height)
            fit = min(CGFloat(width) / aspect, CGFloat(height))
        }

        func point(x: CGFloat, y: CGFloat) -> CGPoint {
            CGPoint(x: (x - width * 0.5) / fit + aspect * 0.5, y: (y - height * 0.5) / fit + 0.5)
        }
    }

    // Return the text frame. The extra 2 × 1 inset belongs to its paper background.
    static func placement(at dot: CGPoint, extent: CGSize, in viewport: CGRect, occupied: [CGRect], selected: Bool = false) -> CGRect? {
        placement(at: dot, extent: extent, in: viewport, selected: selected, sliding: false) { pad in
            occupied.contains { intersects($0, pad) }
        }
    }

    private static func intersects(_ box: CGRect, _ pad: CGRect) -> Bool {
        guard box.size.width > 0, box.size.height > 0, !box.isNull else { return false }
        return box.minX <= pad.maxX && box.maxX >= pad.minX
            && box.minY <= pad.maxY && box.maxY >= pad.minY
    }

    /// A label needs both space for ink and a distinct point of reference.
    /// Two names on opposite sides of a crowded bay may clear each other
    /// geometrically and still be impossible to associate with the right dots.
    struct Spacing {
        let siteLimit: Int
        let featureLimit: Int
        let gap: CGSize
        private let reach: CGSize

        init(visibleMap: CGRect, zoom: CGFloat, islandChain: Bool) {
            let area = visibleMap.isNull || visibleMap.isInfinite ? 0 : visibleMap.width * visibleMap.height
            let areaInPoints = area.isFinite ? max(0, min(2_000_000, area)) : 0
            let detail = min(1, max(0, (zoom - 1) / 2.5))
            let overviewCost: CGFloat = islandChain ? 22_000 : 16_500
            let cellArea = overviewCost + (7_200 - overviewCost) * detail
            siteLimit = min(32, max(4, Int((areaInPoints / cellArea).rounded())))
            featureLimit = min(10, max(1, Int(areaInPoints / (58_000 - 34_000 * detail))))
            let wide: CGFloat = islandChain ? 72 : 64
            let tall: CGFloat = islandChain ? 50 : 43
            reach = CGSize(width: wide + (29 - wide) * detail, height: tall + (22 - tall) * detail)
            gap = CGSize(width: 10 - 6 * detail, height: 6 - 3 * detail)
        }

        func separates(_ a: CGPoint, _ b: CGPoint) -> Bool {
            let dx = (a.x - b.x) / reach.width, dy = (a.y - b.y) / reach.height
            return dx * dx + dy * dy >= 1
        }
    }

    /// 每个画面只登记一次控件、点位、选中圆环与已落笔的铭牌。
    /// 屏幕格只做候选查询，最终仍逐矩形核对，格边相触也算遮挡。
    struct Layout {
        private let viewport: CGRect
        private let step: CGFloat
        private var boxes: [Int: [CGRect]] = [:]

        private let spacing: Spacing?
        private var namedSites: [CGPoint] = []

        init(in viewport: CGRect, spacing: Spacing? = nil) {
            self.viewport = viewport
            self.spacing = spacing
            step = max(44, max(viewport.width, viewport.height) / 128)
        }

        private func cells(_ box: CGRect) -> (x: ClosedRange<Int>, y: ClosedRange<Int>)? {
            guard box.size.width > 0, box.size.height > 0, !box.isNull,
                  viewport.size.width > 0, viewport.size.height > 0,
                  !viewport.isInfinite, !viewport.isNull, step.isFinite else { return nil }
            let clip = box.intersection(viewport)
            guard !clip.isNull else { return nil }
            let x0 = (clip.minX - viewport.minX) / step, x1 = (clip.maxX - viewport.minX) / step
            let y0 = (clip.minY - viewport.minY) / step, y1 = (clip.maxY - viewport.minY) / step
            guard x0 >= 0, y0 >= 0, x1 >= x0, y1 >= y0, x1 < 256, y1 < 256 else { return nil }
            return (Int(x0)...Int(x1), Int(y0)...Int(y1))
        }

        mutating func reserve(_ box: CGRect) {
            guard let region = cells(box) else { return }
            for y in region.y {
                for x in region.x { boxes[y * 256 + x, default: []].append(box) }
            }
        }

        private func blocked(_ pad: CGRect) -> Bool {
            guard let region = cells(pad) else { return true }
            for y in region.y {
                for x in region.x {
                    guard let candidates = boxes[y * 256 + x] else { continue }
                    if candidates.contains(where: { AtlasSiteLabels.intersects($0, pad) }) { return true }
                }
            }
            return false
        }

        /// Called before resolving and measuring a font. Only names that
        /// actually fit consume space, in selection / scenario priority order.
        func canName(_ dot: CGPoint) -> Bool {
            guard viewport.contains(dot) else { return false }
            guard let spacing else { return true }
            return namedSites.count < spacing.siteLimit && namedSites.allSatisfy { spacing.separates(dot, $0) }
        }

        mutating func place(at dot: CGPoint, extent: CGSize, selected: Bool = false) -> CGRect? {
            guard selected ? viewport.contains(dot) : canName(dot),
                  let rect = AtlasSiteLabels.placement(at: dot, extent: extent, in: viewport,
                                                       selected: selected, sliding: true,
                                                       blocked: blocked) else { return nil }
            if spacing != nil { namedSites.append(dot) }
            let gap = spacing?.gap ?? .zero
            reserve(rect.insetBy(dx: -2 - gap.width, dy: -1 - gap.height))
            return rect
        }

        /// 山川水域只能标在地名志选定的代表点或可见河段上，不能像都城牌一样移去邻处。
        mutating func reserveFeature(_ rect: CGRect) -> Bool {
            let pad = rect.insetBy(dx: -4, dy: -2)
            guard rect.size.width > 0, rect.size.height > 0, viewport.contains(pad), !blocked(pad) else { return false }
            let gap = spacing?.gap ?? .zero
            reserve(pad.insetBy(dx: -gap.width, dy: -gap.height))
            return true
        }
    }

    private static func placement(at dot: CGPoint, extent: CGSize, in viewport: CGRect, selected: Bool,
                                  sliding: Bool, blocked: (CGRect) -> Bool) -> CGRect? {
        let w = extent.width, h = extent.height
        guard dot.x.isFinite, dot.y.isFinite, w.isFinite, h.isFinite, w > 0, h > 0,
              viewport.size.width >= w + 4, viewport.size.height >= h + 2,
              !viewport.isInfinite, !viewport.isNull,
              viewport.minX.isFinite, viewport.maxX.isFinite,
              viewport.minY.isFinite, viewport.maxY.isFinite else { return nil }

        func clear(_ x: CGFloat, _ y: CGFloat) -> CGRect? {
            let text = CGRect(x: x, y: y, width: w, height: h)
            let pad = text.insetBy(dx: -2, dy: -1)
            guard pad.minX.isFinite, pad.maxX.isFinite, pad.minY.isFinite, pad.maxY.isFinite,
                  viewport.contains(pad), !blocked(pad) else { return nil }
            return text
        }
        // 真图还要让开都城的 1.3pt 描边和选中环。
        let dxGap: CGFloat = (selected ? 11 : 6) + (sliding ? 0.5 : 0)
        let dyGap: CGFloat = selected ? 11 : 6
        for i in 0..<8 {
            let dx: CGFloat, dy: CGFloat
            switch i {
            case 0: (dx, dy) = (dxGap, -h / 2)
            case 1: (dx, dy) = (-w - dxGap, -h / 2)
            case 2: (dx, dy) = (-w / 2, -h - dyGap)
            case 3: (dx, dy) = (-w / 2, dyGap)
            case 4: (dx, dy) = (dxGap, -h - dyGap + 1)
            case 5: (dx, dy) = (-w - dxGap, -h - dyGap + 1)
            case 6: (dx, dy) = (dxGap, dyGap - 1)
            default: (dx, dy) = (-w - dxGap, dyGap - 1)
            }
            if let rect = clear(dot.x + dx, dot.y + dy) { return rect }
        }
        guard sliding else { return nil }
        // 八个固定方向都被挡住时，沿牌边微调。点在对应边的投影始终落于牌内，
        // 既可塞进邻城之间的空隙，也不会把长地名挪到另一个城点旁。
        for fraction: CGFloat in [0.25, 0.75, 0, 1] {
            let x = min(viewport.maxX - w - 2, max(viewport.minX + 2, dot.x - w * fraction))
            let y = min(viewport.maxY - h - 1, max(viewport.minY + 1, dot.y - h * fraction))
            if x <= dot.x, dot.x <= x + w {
                if let rect = clear(x, dot.y - h - dyGap) ?? clear(x, dot.y + dyGap) { return rect }
            }
            if y <= dot.y, dot.y <= y + h {
                if let rect = clear(dot.x + dxGap, y) ?? clear(dot.x - w - dxGap, y) { return rect }
            }
        }
        return nil
    }
}
