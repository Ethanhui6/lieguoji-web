import Foundation

/// 只根据地图视口的逻辑点数分档。动态分辨率和屏幕像素倍率不改变显示内容。
struct PortraitMapOverview: Equatable {
    static let normal = Self(nameLimit: 0)
    let nameLimit: Int
    var active: Bool { nameLimit > 0 }

    func resolved(width: Double, height: Double, mapWidth: Double, mapHeight: Double,
                  scale: Double, inspecting: Bool, minimal: Bool) -> Self {
        guard !inspecting, width.isFinite, height.isFinite, width > 1, width < 600, height > width,
              mapWidth.isFinite, mapHeight.isFinite, mapWidth > 1, mapHeight > 1,
              scale.isFinite, scale > 0 else { return .normal }
        // 全图约占一屏宽。看清局部后再展开军标，来回捏合时留一段迟滞。
        let fit = min(width / mapWidth, height / mapHeight)
        let threshold = min(max(1.1, fit * 1.45), fit * 2.65 * max(1, 390 / max(width, 320)))
        guard scale < threshold * (active ? 1.22 : 1) else { return .normal }
        let budget = min(9, max(4, Int(width / 56)))
        return Self(nameLimit: minimal ? max(3, budget / 2) : budget)
    }

    static func keepsMarker(selected: Bool, manual: Bool, watched: Bool) -> Bool {
        selected || manual || watched
    }

    /// 国名已经按领土容纳的字号降序排列。用完整字形外框判重，弧形或双行只占一个名额。
    struct Names {
        private var accepted: [(String, CGRect)] = []
        let limit: Int
        var full: Bool { accepted.count >= limit }

        init(limit: Int) { self.limit = limit }

        mutating func place(_ text: String, bounds: CGRect) -> Bool {
            guard !full, !text.isEmpty, !bounds.isEmpty, !bounds.isInfinite, !bounds.isNull,
                  bounds.minX.isFinite, bounds.maxX.isFinite, bounds.minY.isFinite, bounds.maxY.isFinite,
                  !accepted.contains(where: { $0.0 == text || $0.1.intersects(bounds) }) else { return false }
            accepted.append((text, bounds))
            return true
        }
    }
}
