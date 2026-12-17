import Foundation

/// 只根据地图视口的逻辑点数分档。动态分辨率和屏幕像素倍率不改变显示内容。
struct PortraitMapOverview: Equatable {
    enum Stage: Int { case overview, priority, units, coast, normal }
    static let normal = Self(stage: .normal, nameLimit: 0)
    let stage: Stage
    let nameLimit: Int
    /// 全图保留原先的交互与省电规则。收紧国名和军标各有自己的退出点。
    var active: Bool { stage == .overview }
    var limitsNames: Bool { nameLimit > 0 }
    var compactUnits: Bool { stage != .normal }
    var showsHarbours: Bool { stage == .coast || stage == .normal }
    var showsSeaRoutes: Bool { stage == .normal }
    var showsRegionalNames: Bool { stage == .coast || stage == .normal }
    var showsProvinceLines: Bool { !active && stage != .priority }

    func cityScale(_ scale: Float) -> Float {
        // 继续使用 CityLabelIndex 原有渐显门槛和选中州例外。
        active ? 0 : (stage == .priority ? min(scale, 2) : scale)
    }

    func resolved(width: Double, height: Double, mapWidth: Double, mapHeight: Double,
                  scale: Double, inspecting: Bool, minimal: Bool) -> Self {
        guard !inspecting, width.isFinite, height.isFinite, width > 1, width < 600, height > width,
              mapWidth.isFinite, mapHeight.isFinite, mapWidth > 1, mapHeight > 1,
              scale.isFinite, scale > 0 else { return .normal }
        // 全图约占一屏宽。看清局部后再展开军标，来回捏合时留一段迟滞。
        let fit = min(width / mapWidth, height / mapHeight)
        let threshold = min(max(1.1, fit * 1.45), fit * 2.65 * max(1, 390 / max(width, 320)))
        let budget = min(9, max(4, Int(width / 56)))
        let names = minimal ? max(3, budget / 2) : budget
        if scale < threshold * (active ? 1.22 : 1) {
            return Self(stage: .overview, nameLimit: names)
        }
        // 缩小和放大走不同的边界，跨多档的双击/跳转一次到位。阶段值仅在换档时改变，
        // 避免每个捏合采样都让国名、编队及命中缓存失效。
        func before(_ last: Stage, _ limit: Double) -> Bool {
            scale < limit * (stage.rawValue <= last.rawValue ? 1.09 : 1)
        }
        // 390×844 与 430×932 两种手机铺满 1600×900 世界图时也先看重要部队。
        if before(.priority, max(1.05, threshold * 1.40)) {
            return Self(stage: .priority, nameLimit: names * 2)
        }
        if before(.units, max(1.20, threshold * 1.67)) {
            return Self(stage: .units, nameLimit: 0)
        }
        if before(.coast, max(1.36, threshold * 2)) {
            return Self(stage: .coast, nameLimit: 0)
        }
        return .normal
    }

    static func keepsMarker(selected: Bool, manual: Bool, watched: Bool) -> Bool {
        selected || manual || watched
    }

    /// 陆军和舰队使用同一规则。港口及商船没有可选部队 ID，分开随岸线和航路展开。
    func showsMarker(army: Int, port: Bool, selected: Bool, manual: Bool, watched: Bool,
                     fighting: Bool, retreating: Bool, besieging: Bool, banner: Int) -> Bool {
        if stage == .normal { return true }
        if army <= -100_000 { return port && showsHarbours }
        if Self.keepsMarker(selected: selected, manual: manual, watched: watched) { return true }
        if active { return false }
        // 舰队的旗帜还表示船只数量，不能把普通大船队误当成将领。
        return stage != .priority || fighting || retreating || besieging || (army >= 0 && banner > 0)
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
