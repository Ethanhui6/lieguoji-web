import SwiftUI
import UIKit
import MetalKit
import LieguojiCore

final class MapContainerView: UIView {
    var onLayout: (() -> Void)?
    var onWindowChange: ((Bool) -> Void)?
    override func layoutSubviews() { super.layoutSubviews(); onLayout?() }
    override func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow: newWindow)
        if newWindow == nil { onWindowChange?(false) }
    }
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { onWindowChange?(true) }
    }
}

/// Map labels as the web draws them (map.ts / original-labels47.ts), in the original's TW-Kai:
/// - state names: one per LabelUtility box, TextMeshPro auto-size between fontMin and fontMax, black with
///   an outline in the state colour at 0.8; they zoom with the map;
/// - city names: size 64 × BurgLabelScale 0.13 (capital × 1.5) placed 0.7 × scale above the city, skipped
///   below 9 pt on screen.
/// Text is re-rendered at the on-screen size whenever the zoom moves it by more than 25 %, so it stays sharp.
final class MapLabelsView: UIView {
    static let fontName = "TW-Kai-98_1"
    private final class Label {
        let view = UIImageView()
        let text: String
        var x: Double, y: Double, mapEm: Double
        let fill: UIColor, stroke: UIColor, strokeWidth: Double, minPoints: Double, province: Int?
        var rendered: Double = 0
        /// Tilt in radians (a state name along its land).
        var angle: Double = 0
        /// The smallest size on screen (a capital's name), and the city's own place the enlarged name stands above.
        var floorPoints: Double = 0
        var anchorY: Double?
        /// 上次完整避让排版相对世界坐标投影点的偏移量（用于高速拖动时按世界坐标精确零漂移跟地定位）。
        var screenOffsetX: Double = 0
        var screenOffsetY: Double = 0
        /// v42.1.8 真实地理山川水系标注分级参数（仅 `!metalBackendActive` 回退层使用）
        var isGeoFeature: Bool = false
        var minScale: Double = 0
        var maxPoints: Double = 900
        var targetAlpha: CGFloat = 1
        init(text: String, x: Double, y: Double, mapEm: Double, fill: UIColor, stroke: UIColor, strokeWidth: Double, minPoints: Double, province: Int?) {
            self.text = text; self.x = x; self.y = y; self.mapEm = mapEm; self.fill = fill; self.stroke = stroke; self.strokeWidth = strokeWidth; self.minPoints = minPoints; self.province = province
        }
    }
    private var nations: [Label] = []
    private var custom: [Label] = []
    private struct Picture { let view: UIImageView; let x: Double; let y: Double; let width: Double; let angle: Double }
    private var pictures: [Picture] = []
    private var picturesShown: [GameModel.MapImage] = []
    /// 工笔手绘舆图装饰与微缩地标（海洋古罗盘玫瑰、王都城楼、雄关烽燧、古港灯塔），位于全部地名之下、纯 GPU 平移缩放零额外着色开销。
    private struct MapStamp {
        let view: UIImageView
        let x: Double
        let y: Double
        let worldWidth: Double
        let minScale: Double
        let maxAlpha: CGFloat
        let screenMin: CGFloat
        let screenMax: CGFloat
    }
    private var stamps: [MapStamp] = []
    /// 地图图片: under the names, or over them when the player asks.
    func setImages(_ list: [GameModel.MapImage]) -> Bool {
        guard list != picturesShown else { return false }
        picturesShown = list
        for p in pictures { p.view.removeFromSuperview() }
        pictures = list.filter(\.visible).compactMap { m in
            guard let data = Data(base64Encoded: m.data), let image = UIImage(data: data) else { return nil }
            let v = UIImageView(image: image); v.alpha = m.alpha; v.isHidden = true
            if m.front { addSubview(v) } else { insertSubview(v, at: 0) }
            return Picture(view: v, x: m.x, y: m.y, width: m.width, angle: m.angle)
        }
        visibleCacheValid = false
        return true
    }
    private var customShown: [GameModel.MapLabel] = []
    /// The player's own words on the map; they come before every other name.
    func setCustom(_ list: [GameModel.MapLabel]) -> Bool {
        guard list != customShown else { return false }
        customShown = list
        for l in custom { l.view.removeFromSuperview() }
        custom = list.map { m in
            let l = Label(text: m.text, x: m.x, y: m.y, mapEm: m.size, fill: Self.color(m.color), stroke: UIColor(red: 0xF3 / 255.0, green: 0xE7 / 255.0, blue: 0xCA / 255.0, alpha: 0.75), strokeWidth: 6.0 / 64, minPoints: 3, province: nil)
            l.angle = m.angle
            return l
        }
        for l in custom { l.view.isHidden = true; addSubview(l.view) }
        visibleCacheValid = false
        return true
    }
    private var cities: [Label] = []
    private var capitalCityLabels: [Label] = []
    private var otherCityLabels: [Label] = []
    /// v42.1.8 UIKit 回退层山川水系分级标注（Metal 接管时恒空且不派发后台任务）
    private var geoLabels: [Label] = []
    private var geoGeneration: UInt64 = 0
    private var geoCancellation: CancellationFlag?
    private var geoRegion: HistoricalRegion?
    private var geoMapWidth: Int = 0
    private var geoMapHeight: Int = 0
    private var geoYear: Int?
    private var geoRequestedKey: RegionalFeatureLabels.RequestKey?

    static func font(_ size: CGFloat) -> UIFont { UIFont(name: fontName, size: size) ?? .systemFont(ofSize: size, weight: .semibold) }

    init(map: WorldMap) {
        super.init(frame: .zero)
        geoRegion = map.meta.regionalMapRegion
        geoMapWidth = Int(map.width.rounded())
        geoMapHeight = Int(map.height.rounded())
        let unit = Double(MapLayers.fontUnit)
        nations = Self.nationLabels(map, unit: unit, full: true)
        cities = Self.cityLabels(map)
        capitalCityLabels = cities.filter { $0.fill === Self.capitalInk }
        otherCityLabels = cities.filter { $0.fill !== Self.capitalInk }
        for l in cities + nations { l.view.isHidden = true; addSubview(l.view) }
        setSeals(map)
        rebuildStamps(map)
    }

    /// v42.1.8 按推演纪年更新回退层历史山川水系名（Metal 模式下自动跳过）
    func setHistoricalYear(_ year: Int?) {
        guard geoYear != year else { return }
        geoYear = year
        if !metalBackendActive {
            prepareGeoLabelsIfNeeded()
        }
    }

    private func clearGeoLabels() {
        geoGeneration &+= 1
        geoCancellation?.cancel()
        geoCancellation = nil
        geoRequestedKey = nil
        if !geoLabels.isEmpty {
            for l in geoLabels { l.view.removeFromSuperview() }
            geoLabels.removeAll(keepingCapacity: false)
            visibleCacheValid = false
        }
    }

    private func prepareGeoLabelsIfNeeded() {
        guard !metalBackendActive else {
            clearGeoLabels()
            return
        }
        guard let region = geoRegion, region != .custom, geoMapWidth > 10, geoMapHeight > 10 else {
            clearGeoLabels()
            return
        }
        let key = RegionalFeatureLabels.RequestKey(
            region: region,
            width: geoMapWidth,
            height: geoMapHeight,
            year: geoYear
        )
        guard key != geoRequestedKey else { return }
        clearGeoLabels()
        let generation = geoGeneration
        geoRequestedKey = key

        if let cached = RegionalFeatureLabels.cached(for: key) {
            applyPreparedGeoLabels(cached)
            return
        }

        let flag = CancellationFlag()
        geoCancellation = flag
        RegionalFeatureLabels.prepareAsync(key: key, cancellation: flag) { [weak self] prepared in
            guard let self,
                  !self.metalBackendActive,
                  self.geoGeneration == generation,
                  self.geoRequestedKey == key else { return }
            self.applyPreparedGeoLabels(prepared)
            self.refreshSoon()
        }
    }

    private func applyPreparedGeoLabels(_ prepared: RegionalFeatureLabels.PreparedSet?) {
        for l in geoLabels { l.view.removeFromSuperview() }
        geoLabels.removeAll(keepingCapacity: false)
        guard !metalBackendActive, let prepared, !prepared.isEmpty else {
            visibleCacheValid = false
            return
        }
        let halo = UIColor(red: 0xF8 / 255.0, green: 0xF0 / 255.0, blue: 0xDF / 255.0, alpha: 0.78)
        let landformInk = UIColor(red: 0.28, green: 0.20, blue: 0.12, alpha: 1)
        let waterInk = UIColor(red: 0.16, green: 0.34, blue: 0.45, alpha: 1)

        func makeGeoLabel(_ entry: RegionalFeatureLabels.Entry) -> Label {
            let isWater = entry.kind != .landform && entry.kind != .pass
            let l = Label(
                text: entry.text,
                x: Double(entry.x),
                y: Double(entry.y),
                mapEm: Double(entry.worldEm),
                fill: isWater ? waterInk : landformInk,
                stroke: halo,
                strokeWidth: 5.5 / 64,
                minPoints: Double(entry.minPx),
                province: nil
            )
            l.isGeoFeature = true
            l.minScale = Double(entry.minScale)
            l.maxPoints = entry.isMacro ? 20.0 : 12.5
            l.targetAlpha = entry.isMacro ? 0.54 : 0.72
            if entry.hasPath {
                var ang = Double(entry.spine.angle)
                if ang > .pi / 2 { ang -= .pi }
                if ang < -.pi / 2 { ang += .pi }
                l.angle = max(-0.62, min(0.62, ang))
            }
            l.view.isHidden = true
            insertSubview(l.view, at: 0)
            return l
        }

        var built: [Label] = []
        built.reserveCapacity(prepared.macro.count + prepared.detail.count)
        for entry in prepared.macro { built.append(makeGeoLabel(entry)) }
        for entry in prepared.detail { built.append(makeGeoLabel(entry)) }
        geoLabels = built
        visibleCacheValid = false
    }
    private func rebuildStamps(_ map: WorldMap) {
        // 保持王都双圈城徽（Metal cityIcons）与朱红都城名清晰纯粹，不再叠加与城圈撞位发糊的额外小印记。
        for s in stamps { s.view.removeFromSuperview() }
        stamps.removeAll(keepingCapacity: false)
        _ = map
    }
    private static func cityLabels(_ map: WorldMap) -> [Label] {
        return zip(map.meta.cities, MapLayers.cityMarks(map)).filter { !$0.0.name.isEmpty }.map { c, mark in
            let s: Double = mark == .capital ? 1.5 : mark == .provinceSeat ? 1.28 : 1
            let em = 64 * 0.13 * s / 10 * (1600.0 / 240.0), offset = 0.7 * s * (1600.0 / 240.0)
            // A capital's name in vermilion: it stays centred over its mark and is found at a glance.
            let l = Label(text: c.name, x: Double(c.x), y: Double(c.y) - offset, mapEm: em, fill: mark == .capital ? Self.capitalInk : UIColor(white: 0x11 / 255.0, alpha: 1),
                         stroke: UIColor(red: 0xF3 / 255.0, green: 0xE7 / 255.0, blue: 0xCA / 255.0, alpha: 0.7), strokeWidth: 6.0 / 64, minPoints: 10.5, province: c.province)
            // v10.1.0 首都名克制分级：远景优先清晰展示列国版图与国号，放大至中景即清晰显露都城与州城名，杜绝远观地名堆叠错乱
            if mark == .capital { l.floorPoints = 9.5; l.anchorY = Double(c.y) }
            return l
        }.sorted { $0.mapEm > $1.mapEm }
    }
    /// The cities changed (a preview replaced by the founded world, whose cities have names): rebuild them.
    /// 4.2.6 零字符串分配快速签名比对：普通疆域易主跳过全城字符串拼接与 MapLayers.cityMarks 扫描。
    private var citySignature: (count: Int, nameHash: Int, capitals: [Int])?
    func setCities(map: WorldMap) {
        if metalBackendActive {
            if !cities.isEmpty {
                for l in cities { l.view.removeFromSuperview() }
                cities = []; capitalCityLabels = []; otherCityLabels = []
            }
            return
        }
        var hasher = Hasher()
        for c in map.meta.cities { hasher.combine(c.name) }
        let sig = (count: map.meta.cities.count, nameHash: hasher.finalize(), capitals: map.meta.nations.map(\.capital))
        if let old = citySignature, old.count == sig.count && old.nameHash == sig.nameHash && old.capitals == sig.capitals { return }
        citySignature = sig
        for l in cities { l.view.removeFromSuperview() }
        cities = Self.cityLabels(map)
        capitalCityLabels = cities.filter { $0.fill === Self.capitalInk }
        otherCityLabels = cities.filter { $0.fill !== Self.capitalInk }
        for l in cities { l.view.isHidden = true; insertSubview(l.view, at: 0) }
        visibleCacheValid = false
        setSeals(map)
        rebuildStamps(map)
    }

    /// Where the capitals stand: their marks (the original's rings, MapLayers.cityIcons) are kept clear
    /// of every name, and their own names are placed before the state names, so a state's name never
    /// covers its capital.
    private var capitals: [(x: Double, y: Double)] = []
    /// The capital names' vermilion (one instance, so the layout can tell those names apart).
    static let capitalInk = UIColor(red: 0.62, green: 0.1, blue: 0.07, alpha: 1)
    private func setSeals(_ map: WorldMap) {
        capitals = zip(map.meta.cities, MapLayers.cityMarks(map)).filter { $0.1 == .capital }.map { c, _ in (Double(c.x), Double(c.y)) }
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// 缓存 1pt 单位字宽测量结果，疆域易主重算国名盒时免去重复主线程 CoreText 排版开销。
    private static var emSizeCache: [String: CGSize] = [:]
    private static func measureEm(_ text: String) -> CGSize {
        if let hit = emSizeCache[text] { return hit }
        let measured = (text as NSString).size(withAttributes: [.font: font(1)])
        if emSizeCache.count > 512 { emSizeCache.removeAll(keepingCapacity: true) }
        emSizeCache[text] = measured
        return measured
    }

    private static func nationLabels(_ map: WorldMap, unit: Double, full: Bool) -> [Label] {
        map.meta.labels.filter { $0.nation >= 0 && map.meta.nations.indices.contains($0.nation) }.map { box in
            let n = map.meta.nations[box.nation]
            let shown = MapLayers.stateLabel(n.name, full: full)
            let measured = measureEm(shown)
            let size = MapLayers.labelFontSize(box: box, emWidth: Float(measured.width), emHeight: Float(measured.height))
            let l = Label(text: shown, x: Double(box.x), y: Double(box.y), mapEm: Double(size) * unit, fill: .black, stroke: UIColor(red: 0xF3 / 255.0, green: 0xE7 / 255.0, blue: 0xCA / 255.0, alpha: 0.75), strokeWidth: 4.0 / 64, minPoints: 5.8, province: nil)
            l.angle = Double(box.angle ?? 0)
            return l
        }.sorted { $0.mapEm != $1.mapEm ? $0.mapEm > $1.mapEm : $0.text < $1.text }
    }
    /// Ownership changed: replace the state names, keep every city label and its rendered image.
    /// A colour view names its groups (culture, family, religion) where the state names were.
    func setGroups(_ groups: [GroupLabel], animated: Bool = true) {
        if metalBackendActive {
            if !nations.isEmpty { for l in nations { l.view.removeFromSuperview() }; nations = [] }
            return
        }
        let unit = Double(MapLayers.fontUnit)
        let fresh = groups.map { g -> Label in
            let measured = Self.measureEm(g.name)
            let size = MapLayers.labelFontSize(box: g.box, emWidth: Float(measured.width), emHeight: Float(measured.height))
            return Label(text: g.name, x: Double(g.box.x), y: Double(g.box.y), mapEm: Double(size) * unit, fill: .black, stroke: UIColor(red: 0xF3 / 255.0, green: 0xE7 / 255.0, blue: 0xCA / 255.0, alpha: 0.75), strokeWidth: 6.0 / 64, minPoints: 4, province: nil)
        }.sorted { $0.mapEm > $1.mapEm }
        guard animated else { continueNames(fresh); return }
        fadeOut(nations, animated)
        nations = fresh
        visibleCacheValid = false
        fadeIn(nations, animated)
    }
    func setNations(map: WorldMap, animated: Bool = true) {
        if metalBackendActive {
            if !nations.isEmpty { for l in nations { l.view.removeFromSuperview() }; nations = [] }
            return
        }
        let fresh = Self.nationLabels(map, unit: Double(MapLayers.fontUnit), full: fullNames)
        guard animated else { continueNames(fresh); return }
        fadeOut(nations, animated)
        nations = fresh
        visibleCacheValid = false
        fadeIn(nations, animated)
    }
    /// 国名不闪: borders changed while the same names stay on the map. A name that is still there keeps
    /// its view (rebuilding them all made every name vanish and fade in again with each province that
    /// changed hands), and keeps its place when its box barely moved (NameStability).
    private func continueNames(_ fresh: [Label]) {
        func placement(_ l: Label) -> NameStability.Placement { .init(text: l.text, x: l.x, y: l.y, em: l.mapEm, angle: l.angle) }
        let old = nations, matches = NameStability.match(old: old.map(placement), fresh: fresh.map(placement))
        var kept = Set<Int>(), next = [Label]()
        for (f, m) in zip(fresh, matches) {
            guard let i = m.reuse, old.indices.contains(i) else {
                f.view.isHidden = true; addSubview(f.view); next.append(f); Self.namesCreated += 1; continue
            }
            let o = old[i]; kept.insert(i)
            // 若旧标签恰好在淡入/淡出动画中途被复用，强制恢复不透明，防止国名隐身。
            if !o.view.isHidden && o.view.alpha < 0.99 { o.view.layer.removeAllAnimations(); o.view.alpha = 1 }
            if !m.keep { o.x = f.x; o.y = f.y; o.mapEm = f.mapEm; o.angle = f.angle; Self.namesMoved += 1 }
            next.append(o)
        }
        for (i, o) in old.enumerated() where !kept.contains(i) { o.view.removeFromSuperview() }
        nations = next.sorted { $0.mapEm != $1.mapEm ? $0.mapEm > $1.mapEm : $0.text < $1.text }
        visibleCacheValid = false
    }
    /// The state names showing now and the opacity each is drawn with this frame (the presentation
    /// layer: a name that is fading in reads below 1).
    func nameFrame() -> [String: Float] {
        var out = [String: Float]()
        for l in nations where !l.view.isHidden { out["\(l.text)#\(ObjectIdentifier(l.view).hashValue)"] = (l.view.layer.presentation() ?? l.view.layer).opacity }
        return out
    }
    /// CI's 国名稳定 check: names created and moved by border changes, and names that faded in.
    static var namesCreated = 0, namesMoved = 0, namesFadedIn = 0
    /// Name sets cross-fade when a view switches or borders change, instead of popping.
    private func fadeOut(_ old: [Label], _ animated: Bool) {
        let views = old.map(\.view)
        guard animated else { for v in views { v.removeFromSuperview() }; return }
        UIView.animate(withDuration: 0.25, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction], animations: { for v in views { v.alpha = 0 } },
                       completion: { _ in for v in views { v.removeFromSuperview() } })
    }
    private func fadeIn(_ new: [Label], _ animated: Bool) {
        for l in new { l.view.isHidden = true; l.view.alpha = animated ? 0 : 1; addSubview(l.view) }
        guard animated else { return }
        UIView.animate(withDuration: 0.3, delay: 0.08, options: [.allowUserInteraction], animations: { for l in new { l.view.alpha = 1 } })
    }
    /// Rendered label images by text, size and colours: zooming back and forth reuses them.
    /// 字图缓存：严控上限 16MB 并在系统内存吃紧时自动清空，避免与建世/推演争抢真机内存。
    private static let images: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 1200
        c.totalCostLimit = 16 << 20
        NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main) { _ in
            c.removeAllObjects()
        }
        return c
    }()
    private static func store(_ image: UIImage, _ key: NSString) { images.setObject(image, forKey: key, cost: Int(image.size.width * image.size.height * image.scale * image.scale * 4)) }
    /// CI：清空字图缓存（缩放对照前各自从空缓存开始）。
    static func clearImages() { images.removeAllObjects() }

    static func color(_ css: String) -> UIColor {
        let c = RGB(css: css) ?? RGB(0.5, 0.5, 0.5)
        return UIColor(red: CGFloat(c.r), green: CGFloat(c.g), blue: CGFloat(c.b), alpha: 1)
    }

    var showCities = true
    var labelHUD = MapHUDLayout() {
        didSet { if oldValue != labelHUD { visibleCacheValid = false } }
    }
    var portraitOverview = PortraitMapOverview.normal {
        didSet { if oldValue != portraitOverview { visibleCacheValid = false } }
    }
    /// v14.0.0：纯 Metal 世界空间国名/城名接管标志；开启时 UIKit 隐藏国名与城名视图，仅保留自定义贴图/贴纸，彻底消灭双绘与滑屏跳动！
    var metalBackendActive = false {
        didSet {
            if metalBackendActive {
                for l in nations { l.view.removeFromSuperview() }
                for l in cities { l.view.removeFromSuperview() }
                nations = []; cities = []; capitalCityLabels = []; otherCityLabels = []
                clearGeoLabels()
            } else {
                prepareGeoLabelsIfNeeded()
            }
        }
    }
    /// Multiplies state-name size. 1 leaves the label boxes as they are.
    var nameScale = 1.0
    var fullNames = true
    private var selected: Int?
    func setSelected(_ province: Int?) { selected = province }

    /// The web's Pixi text: the outline (a round-joined stroke, its width a fraction of the em) is
    /// drawn first and the fill on top, with the browser's synthetic bold (a thin fill-coloured stroke).
    static func render(_ text: String, size: CGFloat, fill: UIColor, stroke: UIColor, strokeEm: CGFloat) -> UIImage {
        let safeSize = (size.isFinite && size > 0.5) ? min(128, size) : 12
        let font = font(safeSize), width = safeSize * max(0, strokeEm), pad = ceil(width / 2 + 2)
        let measured = (text as NSString).size(withAttributes: [.font: font])
        let cw = max(1, min(2048, ceil(measured.width + pad * 2)))
        let ch = max(1, min(2048, ceil(measured.height + pad * 2)))
        let canvas = CGSize(width: cw, height: ch)
        return UIGraphicsImageRenderer(size: canvas).image { ctx in
            let c = ctx.cgContext
            c.setLineJoin(.round); c.setLineCap(.round)
            let origin = CGPoint(x: pad, y: pad)
            // NSAttributedString stroke width is a percentage of the point size, centred on the outline.
            (text as NSString).draw(at: origin, withAttributes: [.font: font, .strokeColor: stroke, .strokeWidth: strokeEm * 100])
            (text as NSString).draw(at: origin, withAttributes: [.font: font, .foregroundColor: fill, .strokeColor: fill, .strokeWidth: -3.5])
        }
    }

    /// A name on the screen: its centre, half size and tilt.
    private struct Box {
        let x, y, halfW, halfH, cosine, sine: CGFloat; let nation: Bool; let text: String
        var reach: CGFloat { (halfW * halfW + halfH * halfH).squareRoot() }
    }
    /// Separating-axis test for two tilted names; the same state's name is also kept well apart from itself.
    private static func clash(_ a: Box, _ b: Box, margin: CGFloat) -> Bool {
        let dx = b.x - a.x, dy = b.y - a.y, far = a.reach + b.reach + margin, gap = dx * dx + dy * dy
        if a.nation && b.nation && a.text == b.text {
            let apart = (a.halfW + b.halfW) * 1.6
            if gap < apart * apart { return true }
        }
        if gap > far * far { return false }
        for (ux, uy) in [(a.cosine, a.sine), (-a.sine, a.cosine), (b.cosine, b.sine), (-b.sine, b.cosine)] {
            func radius(_ q: Box) -> CGFloat { q.halfW * abs(q.cosine * ux + q.sine * uy) + q.halfH * abs(-q.sine * ux + q.cosine * uy) }
            if abs(dx * ux + dy * uy) > radius(a) + radius(b) + margin { return false }
        }
        return true
    }

    /// CI 对照：true 时走旧路径（缩放跨档时在主线程同步重绘全部字图、避让两两相比、每个重现的名字各起一段淡入），
    /// 巡览用它在同一世界测出缩放卡顿的改前改后。
    static var legacy = false
    private static let renderQueue = DispatchQueue(label: "lieguoji.map-labels", qos: .userInitiated)
    private var rendering = Set<NSString>()
    private var lastCamera: MapCamera?
    private var lastViewport: CGSize = .zero
    private var lastMapRect: CGRect = .zero
    private var refreshQueued = false
    private var visibleLabels: [Label] = []
    private var visibleStamps: [MapStamp] = []
    private var visiblePictures: [Picture] = []
    private var visibleCacheValid = false
    private var isPanning = false
    private var pendingRefreshAfterPan = false
    private var panAccumulatedDistance: Double = 0
    private var panLastCamera: MapCamera?

    /// 显式锁定交互态：拖拽/缩放/惯性期间严禁后台 CoreText 回调原地改写已附加 overlayCanvas.transform 的文字位置或播放淡入动画！
    func setInteracting(_ active: Bool) {
        isPanning = active
        if !active && pendingRefreshAfterPan {
            pendingRefreshAfterPan = false
            refreshSoon()
        }
    }
    /// 字图换档：缓存里有就直接换；首帧最多同步绘制有限配额的主要国名，其余全部转后台串行光栅化后一次性补排，
    /// 彻底消除进入主页、点击读档或切图瞬间主线程同步绘制上百张毛笔描边字图引起的明显卡顿。
    private func resize(_ l: Label, to size: Double, syncBudget: inout Int) {
        let key = "\(l.text)|\(size)|\(l.fill.hashValue)|\(l.stroke.hashValue)" as NSString
        func apply(_ image: UIImage) { l.rendered = size; l.view.transform = .identity; l.view.image = image; l.view.bounds = CGRect(origin: .zero, size: image.size) }
        if let cached = Self.images.object(forKey: key) { apply(cached); return }
        // v11.0.0：无论国名还是城名均受主线程 syncBudget 限额保护，超额全部转后台队列异步光栅化，消除 28 国/日本战国缩放 150ms 卡顿！
        if Self.legacy || ((l.rendered == 0 || l.view.image == nil) && syncBudget > 0) {
            syncBudget -= 1
            let image = Self.render(l.text, size: CGFloat(size), fill: l.fill, stroke: l.stroke, strokeEm: CGFloat(l.strokeWidth))
            Self.store(image, key); apply(image); return
        }
        guard !rendering.contains(key) else { return }
        rendering.insert(key)
        let text = l.text, fill = l.fill, stroke = l.stroke, em = CGFloat(l.strokeWidth)
        Self.renderQueue.async { [weak self] in
            guard self != nil else { return }
            let image = Self.render(text, size: CGFloat(size), fill: fill, stroke: stroke, strokeEm: em)
            DispatchQueue.main.async { [weak self] in
                Self.store(image, key)
                guard let self else { return }
                self.rendering.remove(key)
                self.refreshSoon()
            }
        }
    }
    /// 后台字图画好后补排一次（同一轮里画好的合并成一次）；若正在平移则延迟至平移结束后自然补齐，绝不打断 60/120fps 跟手。
    private func refreshSoon() {
        guard !refreshQueued else { return }
        refreshQueued = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.refreshQueued = false
            guard !self.isPanning else {
                self.pendingRefreshAfterPan = true
                return
            }
            if let c = self.lastCamera { self.update(camera: c, viewport: self.lastViewport, mapRect: self.lastMapRect.isEmpty ? nil : self.lastMapRect) }
        }
    }

    /// 轻量纯平移快路径：仅遍历已缓存的当前可见标签（O(visible) ~0.04ms），直接在无动画 CATransaction 内写 `CALayer.position`（连续浮点零取整、零 UIKit 布局失效），
    /// 绝不在拖屏中途触发布局重排，松手静稳时由 `settleLabels` 一次性补排新入镜区域。
    func repositionVisible(camera: MapCamera, viewport: CGSize, mapRect: CGRect? = nil) {
        guard viewport.width.isFinite, viewport.height.isFinite, viewport.width > 0, viewport.height > 0, camera.isValid else { return }
        isPanning = true
        lastCamera = camera; lastViewport = viewport
        if let mr = mapRect, !mr.isEmpty { lastMapRect = mr }
        panLastCamera = camera
        let vp = (width: Double(viewport.width), height: Double(viewport.height))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        if visibleCacheValid {
            for s in visibleStamps {
                let p = camera.toScreen(x: s.x, y: s.y, viewport: vp)
                if p.x.isFinite && p.y.isFinite { s.view.layer.position = CGPoint(x: p.x, y: p.y) }
            }
            for p in visiblePictures {
                let at = camera.toScreen(x: p.x, y: p.y, viewport: vp)
                if at.x.isFinite && at.y.isFinite { p.view.layer.position = CGPoint(x: at.x, y: at.y) }
            }
            for l in visibleLabels {
                let at = camera.toScreen(x: l.x, y: l.anchorY ?? l.y, viewport: vp)
                let cx = at.x + l.screenOffsetX, cy = at.y + l.screenOffsetY
                if cx.isFinite && cy.isFinite { l.view.layer.position = CGPoint(x: cx, y: cy) }
            }
        } else {
            for s in stamps where !s.view.isHidden {
                let p = camera.toScreen(x: s.x, y: s.y, viewport: vp)
                if p.x.isFinite && p.y.isFinite { s.view.layer.position = CGPoint(x: p.x, y: p.y) }
            }
            for p in pictures where !p.view.isHidden {
                let at = camera.toScreen(x: p.x, y: p.y, viewport: vp)
                if at.x.isFinite && at.y.isFinite { p.view.layer.position = CGPoint(x: at.x, y: at.y) }
            }
            for l in custom where !l.view.isHidden {
                let at = camera.toScreen(x: l.x, y: l.y, viewport: vp)
                let cx = at.x + l.screenOffsetX, cy = at.y + l.screenOffsetY
                if cx.isFinite && cy.isFinite { l.view.layer.position = CGPoint(x: cx, y: cy) }
            }
            for l in nations where !l.view.isHidden {
                let at = camera.toScreen(x: l.x, y: l.y, viewport: vp)
                let cx = at.x + l.screenOffsetX, cy = at.y + l.screenOffsetY
                if cx.isFinite && cy.isFinite { l.view.layer.position = CGPoint(x: cx, y: cy) }
            }
            for l in cities where !l.view.isHidden {
                let at = camera.toScreen(x: l.x, y: l.anchorY ?? l.y, viewport: vp)
                let cx = at.x + l.screenOffsetX, cy = at.y + l.screenOffsetY
                if cx.isFinite && cy.isFinite { l.view.layer.position = CGPoint(x: cx, y: cy) }
            }
            for l in geoLabels where !l.view.isHidden {
                let at = camera.toScreen(x: l.x, y: l.y, viewport: vp)
                let cx = at.x + l.screenOffsetX, cy = at.y + l.screenOffsetY
                if cx.isFinite && cy.isFinite { l.view.layer.position = CGPoint(x: cx, y: cy) }
            }
        }
    }

    /// 轻量纯平移快路径：主页背景 60fps 缓游期间直接平移可见标签与舆图罗盘／地标坐标，零网格分配、零碰撞重算。
    func panVisible(dx: CGFloat, dy: CGFloat) {
        guard dx.isFinite && dy.isFinite else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        if visibleCacheValid {
            for s in visibleStamps {
                let pos = s.view.layer.position
                s.view.layer.position = CGPoint(x: pos.x + dx, y: pos.y + dy)
            }
            for p in visiblePictures {
                let pos = p.view.layer.position
                p.view.layer.position = CGPoint(x: pos.x + dx, y: pos.y + dy)
            }
            for l in visibleLabels {
                let pos = l.view.layer.position
                l.view.layer.position = CGPoint(x: pos.x + dx, y: pos.y + dy)
            }
        } else {
            for s in stamps where !s.view.isHidden {
                let pos = s.view.layer.position
                s.view.layer.position = CGPoint(x: pos.x + dx, y: pos.y + dy)
            }
            for p in pictures where !p.view.isHidden {
                let pos = p.view.layer.position
                p.view.layer.position = CGPoint(x: pos.x + dx, y: pos.y + dy)
            }
            for l in custom where !l.view.isHidden {
                let pos = l.view.layer.position
                l.view.layer.position = CGPoint(x: pos.x + dx, y: pos.y + dy)
            }
            for l in nations where !l.view.isHidden {
                let pos = l.view.layer.position
                l.view.layer.position = CGPoint(x: pos.x + dx, y: pos.y + dy)
            }
            for l in cities where !l.view.isHidden {
                let pos = l.view.layer.position
                l.view.layer.position = CGPoint(x: pos.x + dx, y: pos.y + dy)
            }
            for l in geoLabels where !l.view.isHidden {
                let pos = l.view.layer.position
                l.view.layer.position = CGPoint(x: pos.x + dx, y: pos.y + dy)
            }
        }
    }

    func update(camera: MapCamera, viewport: CGSize, mapRect: CGRect? = nil) {
        guard viewport.width.isFinite, viewport.height.isFinite, viewport.width > 0, viewport.height > 0, camera.isValid else { return }
        isPanning = false
        panAccumulatedDistance = 0
        panLastCamera = camera
        lastCamera = camera; lastViewport = viewport
        let innerMap = mapRect.flatMap { $0.isEmpty ? nil : $0 } ?? CGRect(origin: .zero, size: viewport)
        lastMapRect = innerMap
        let safeFallbackRect = innerMap.width > 12 && innerMap.height > 12 ? innerMap.insetBy(dx: 4, dy: 4) : innerMap
        let vp = (width: Double(viewport.width), height: Double(viewport.height))
        visibleLabels.removeAll(keepingCapacity: true)
        visibleStamps.removeAll(keepingCapacity: true)
        visiblePictures.removeAll(keepingCapacity: true)
        // 避让: the biggest names first; a name that would land on one already placed waits until the
        // player zooms in. One already showing gets a little slack, so names do not flicker at the limit.
        // 已占的框按屏幕网格分桶，只和附近的框比（以前每个名字与全部已排名字两两相比，几百个城名时每帧上万次）。
        // v11.0.0：整轮 update 提升为单次 CATransaction（消灭 100-300 次嵌套 begin/commit）并零数组分配内联网格查询！
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        var taken = [Box](); taken.reserveCapacity(nations.count + 64)
        var grid = [Int: [Int]]()
        let cell: CGFloat = 96
        @inline(__always)
        func cellBounds(_ b: Box, _ pad: CGFloat) -> (Int, Int, Int, Int)? {
            let r = b.reach * 1.6 + pad
            guard b.x.isFinite, b.y.isFinite, r.isFinite, r >= 0 else { return nil }
            let loX = max(-64.0, min(64.0, Double((b.x - r) / cell)))
            let hiX = max(loX, min(64.0, Double((b.x + r) / cell)))
            let loY = max(-64.0, min(64.0, Double((b.y - r) / cell)))
            let hiY = max(loY, min(64.0, Double((b.y + r) / cell)))
            return (Int(loX), Int(hiX), Int(loY), Int(hiY))
        }
        func blocked(_ b: Box, margin: CGFloat) -> Bool {
            if Self.legacy { return taken.contains { Self.clash($0, b, margin: margin) } }
            guard let (x0, x1, y0, y1) = cellBounds(b, margin) else { return false }
            for x in x0...x1 {
                let hx = x &* 73_856_093
                for y in y0...y1 {
                    if let bucket = grid[hx ^ (y &* 19_349_663)] {
                        for i in bucket where Self.clash(taken[i], b, margin: margin) { return true }
                    }
                }
            }
            return false
        }
        func place(_ b: Box) {
            let idx = taken.count
            taken.append(b)
            if !Self.legacy, let (x0, x1, y0, y1) = cellBounds(b, 0) {
                for x in x0...x1 {
                    let hx = x &* 73_856_093
                    for y in y0...y1 {
                        grid[hx ^ (y &* 19_349_663), default: []].append(idx)
                    }
                }
            }
        }
        var appeared = 0
        for s in stamps {
            if s.minScale > 0 && (!showCities || camera.scale < s.minScale) {
                if !s.view.isHidden { s.view.isHidden = true }
                continue
            }
            let at = camera.toScreen(x: s.x, y: s.y, viewport: vp)
            let targetW = min(s.screenMax, max(s.screenMin, CGFloat(s.worldWidth * camera.scale)))
            guard targetW > 4, at.x.isFinite, at.y.isFinite, at.x > -Double(targetW), at.y > -Double(targetW), at.x < vp.width + Double(targetW), at.y < vp.height + Double(targetW) else {
                if !s.view.isHidden { s.view.isHidden = true }
                continue
            }
            let fade: CGFloat = s.minScale > 0 ? min(1, max(0, CGFloat((camera.scale - s.minScale) / 0.35))) : 1
            let baseW = max(1, s.view.bounds.width)
            let k = targetW / baseW
            s.view.layer.setAffineTransform(CGAffineTransform(scaleX: k, y: k))
            s.view.layer.position = CGPoint(x: at.x, y: at.y)
            s.view.alpha = s.maxAlpha * fade
            s.view.isHidden = false
            visibleStamps.append(s)
        }
        for p in pictures {
            let at = camera.toScreen(x: p.x, y: p.y, viewport: vp), w = p.width * camera.scale, size = p.view.bounds.width
            guard size > 0, w.isFinite, w > 2, at.x.isFinite, at.y.isFinite, at.x > -w, at.y > -w, at.x < vp.width + w, at.y < vp.height + w else { p.view.isHidden = true; continue }
            p.view.layer.setAffineTransform(CGAffineTransform(rotationAngle: CGFloat(p.angle)).scaledBy(x: CGFloat(w / Double(size)), y: CGFloat(w / Double(size))))
            p.view.layer.position = CGPoint(x: at.x, y: at.y)
            p.view.isHidden = false
            visiblePictures.append(p)
        }
        if !metalBackendActive {
            if portraitOverview.showsRegionalNames { prepareGeoLabelsIfNeeded() }
            if !showCities { for l in cities { l.view.isHidden = true } }
            // The capitals' rings are kept clear first (with a little margin), and the capitals' names are
            // placed before the state names: a state's name gives way instead of covering its capital.
            let ring = Double(MapLayers.cityUnit) * 1.5 * MapLayers.capitalOuter * camera.scale
            if showCities && !portraitOverview.active {
                for c in capitals {
                    let p = camera.toScreen(x: c.x, y: c.y, viewport: vp)
                    guard p.x > -40, p.y > -40, p.x < vp.width + 40, p.y < vp.height + 40 else { continue }
                    let half = CGFloat(max(ring, 3) + 3)
                    place(Box(x: CGFloat(p.x), y: CGFloat(p.y), halfW: half, halfH: half, cosine: 1, sine: 0, nation: false, text: ""))
                }
            }
        } else if custom.isEmpty {
            visibleCacheValid = true
            return
        }
        let ring = Double(MapLayers.cityUnit) * 1.5 * MapLayers.capitalOuter * camera.scale
        let capitalNames = showCities ? capitalCityLabels : []
        let otherCities = showCities ? otherCityLabels : []
        // 大图性能优化：预计算世界坐标可视视锥，屏外标签零投影直接 O(1) 隐藏；且免除每帧合并 4 个大数组的内存分配。
        // Expand in screen space before projecting. A rotated or pitched
        // corner can lie outside the unrotated half-height even while visible.
        let visibleHalf = camera.halfExtents(width: vp.width * 1.44 + 640, height: vp.height * 1.44 + 280)
        let halfW = visibleHalf.x, halfH = visibleHalf.y
        let visMinX = camera.centerX - halfW, visMaxX = camera.centerX + halfW
        let visMinY = camera.centerY - halfH, visMaxY = camera.centerY + halfH
        var placedNationTexts = Set<String>()
        var syncBudget = 8
        func blockedByTextOnly(_ b: Box, margin: CGFloat) -> Bool {
            if Self.legacy { return taken.contains { !$0.text.isEmpty && Self.clash($0, b, margin: margin) } }
            guard let (x0, x1, y0, y1) = cellBounds(b, margin) else { return false }
            for x in x0...x1 {
                let hx = x &* 73_856_093
                for y in y0...y1 {
                    if let bucket = grid[hx ^ (y &* 19_349_663)] {
                        for i in bucket where !taken[i].text.isEmpty && Self.clash(taken[i], b, margin: margin) { return true }
                    }
                }
            }
            return false
        }
        var labelArea = MapAnnotationLayout()
        _ = labelArea.finish(viewport: viewport, chrome: labelHUD)
        var overviewNames = 0
        var overviewTexts = Set<String>()
        func layoutGroup(_ group: [Label], national: Bool = false) {
        for l in group {
            let hideCity = l.province != nil && l.province != selected &&
                (portraitOverview.active || (portraitOverview.stage == .priority && l.fill !== Self.capitalInk))
            if hideCity || (l.isGeoFeature && !portraitOverview.showsRegionalNames) ||
                (national && portraitOverview.limitsNames &&
                 (overviewNames >= portraitOverview.nameLimit || overviewTexts.contains(l.text))) {
                if !l.view.isHidden { l.view.isHidden = true }
                continue
            }
            let isNationLike = (l.province == nil && !l.isGeoFeature)
            if l.isGeoFeature {
                if !showCities && l.minScale >= 1.1 {
                    if !l.view.isHidden { l.view.isHidden = true }
                    continue
                }
                if (l.minScale > 0 && camera.scale < l.minScale) || camera.scale > 18.0 {
                    if !l.view.isHidden { l.view.isHidden = true }
                    continue
                }
            }
            // 视锥预剔除（多州大图 200+ 城池直接 O(1) 跳过屏外与远景极小城名）
            if l.x < visMinX || l.x > visMaxX || l.y < visMinY || l.y > visMaxY {
                if !l.view.isHidden { l.view.isHidden = true }
                continue
            }
            var points = l.mapEm * camera.scale * (isNationLike ? nameScale : 1)
            if l.isGeoFeature {
                points = min(l.maxPoints, points)
            }
            let threshold = national && portraitOverview.limitsNames ? max(4.5, l.minPoints) : l.minPoints
            let minimum = l.view.isHidden ? threshold : threshold * 0.88
            if points < l.floorPoints, points >= 5.5, l.anchorY != nil { points = l.floorPoints }
            if !points.isFinite || points < minimum || points >= 900 {
                if !l.view.isHidden { l.view.isHidden = true }
                continue
            }
            var p = camera.toScreen(x: l.x, y: l.y, viewport: vp)
            if let anchor = l.anchorY, points >= 5.5 {
                let at = camera.toScreen(x: l.x, y: anchor, viewport: vp)
                // Clear of its own rings as the layout sees them (their box, the slack a hidden name is asked
                // for, and half the name's height): 1.14 put the name a point too low and it hid itself.
                // 近看时（字号不必放大）名字原位也可能压在自身首都圈的占位框上而被隐藏：同样抬到圈外。
                let lift = max(ring, 3) + 3 + 7 + points * 0.78
                let aboveY = min(p.y, at.y - lift)
                p = (x: at.x, y: aboveY < Double(innerMap.minY) + points * 0.55 ? at.y + lift : aboveY)
            }
            guard p.x.isFinite, p.y.isFinite, p.x > -300, p.y > -120, p.x < vp.width + 300, p.y < vp.height + 120 else {
                if !l.view.isHidden { l.view.isHidden = true }
                continue
            }
            // Rendered at most 96 pt and scaled beyond: a label image never grows to thousands of pixels
            // (that ran memory out and closed the app when a big group label was zoomed in).
            let wanted = max(0.5, min(96, points))
            if l.rendered == 0 || wanted / l.rendered > 1.25 || wanted / l.rendered < 0.8 {
                // Sizes on a ×1.25 ladder, so the cached images are reused while zooming.
                resize(l, to: max(1, min(96, pow(1.25, (log(wanted) / log(1.25)).rounded()))), syncBudget: &syncBudget)
            }
            guard l.rendered > 0 else { l.view.isHidden = true; continue }
            var k = CGFloat(points / l.rendered)
            let image = l.view.image?.size ?? .zero
            var box = Box(x: CGFloat(p.x), y: CGFloat(p.y), halfW: image.width * k / 2, halfH: image.height * k / 2, cosine: CGFloat(cos(l.angle)), sine: CGFloat(sin(l.angle)), nation: isNationLike, text: l.text)
            let margin: CGFloat = l.view.isHidden ? 6 : 0
            if blocked(box, margin: margin) {
                if let anchor = l.anchorY {
                    // 都城名：上方被占时改写在首都圈下方。
                    let at = camera.toScreen(x: l.x, y: anchor, viewport: vp)
                    let below = at.y + (max(ring, 3) + 3 + 7 + points * 0.78)
                    box = Box(x: CGFloat(p.x), y: CGFloat(below), halfW: box.halfW, halfH: box.halfH, cosine: box.cosine, sine: box.sine, nation: box.nation, text: box.text)
                    if blocked(box, margin: margin) { l.view.isHidden = true; continue }
                    p = (x: p.x, y: below)
                } else if isNationLike {
                    // v10.1.0 国名锚定不动：仅允许原位轻缩或极小垂直避让都城圈，彻底禁用左右平移（杜绝松手 settle 后国名左右跳动！）
                    var placedFallback = false
                    let stepY = min(18.0, max(8.0, Double(box.halfH) * 0.85 + max(ring, 3) + 2))
                    let tightShifts: [(Double, Double)] = [(0, -stepY), (0, stepY)]
                    // 1) 原位轻缩 86% 最先尝试，确保锚点留在领土最深腹地
                    let mildK = k * 0.86
                    let mildBox = Box(x: CGFloat(p.x), y: CGFloat(p.y), halfW: image.width * mildK / 2, halfH: image.height * mildK / 2, cosine: box.cosine, sine: box.sine, nation: true, text: l.text)
                    if !blocked(mildBox, margin: 1) {
                        k = mildK; box = mildBox; placedFallback = true
                    }
                    // 2) 若原位仍被都城圈等遮挡，仅做单步紧邻微移
                    if !placedFallback {
                        for (dx, dy) in tightShifts {
                            let nx = p.x + dx, ny = p.y + dy
                            guard safeFallbackRect.contains(CGPoint(x: nx, y: ny)) else { continue }
                            let cand = Box(x: CGFloat(nx), y: CGFloat(ny), halfW: box.halfW, halfH: box.halfH, cosine: box.cosine, sine: box.sine, nation: true, text: l.text)
                            if !blocked(cand, margin: 1) {
                                box = cand; p = (x: nx, y: ny); placedFallback = true; break
                            }
                        }
                    }
                    // 3) 兜底确保主国名不会彻底消失：仅与文字防撞，缩至 78% 并紧贴原锚点
                    if !placedFallback && !placedNationTexts.contains(l.text) {
                        let shrunkK = k * 0.78
                        let sw = image.width * shrunkK / 2, sh = image.height * shrunkK / 2
                        let rescues: [(Double, Double)] = [(0, 0), (0, -stepY * 0.85), (0, stepY * 0.85)]
                        for (dx, dy) in rescues {
                            let nx = p.x + dx, ny = p.y + dy
                            guard safeFallbackRect.contains(CGPoint(x: nx, y: ny)) else { continue }
                            let cand = Box(x: CGFloat(nx), y: CGFloat(ny), halfW: sw, halfH: sh, cosine: box.cosine, sine: box.sine, nation: true, text: l.text)
                            if !blockedByTextOnly(cand, margin: 0) {
                                k = shrunkK; box = cand; p = (x: nx, y: ny); placedFallback = true; break
                            }
                        }
                    }
                    if !placedFallback { l.view.isHidden = true; continue }
                } else {
                    l.view.isHidden = true; continue
                }
            }
            if national || l.province != nil || l.isGeoFeature {
                let w = abs(box.cosine)*box.halfW + abs(box.sine)*box.halfH
                let h = abs(box.sine)*box.halfW + abs(box.cosine)*box.halfH
                let bounds = MapLODLayout.ScreenRect(minX: Float(box.x-w), maxX: Float(box.x+w),
                                                     minY: Float(box.y-h), maxY: Float(box.y+h))
                guard labelArea.allows(bounds, padding: l.view.isHidden ? 4 : 1) else {
                    l.view.isHidden = true
                    continue
                }
            }
            if isNationLike { placedNationTexts.insert(l.text) }
            if national && portraitOverview.limitsNames {
                overviewTexts.insert(l.text)
                overviewNames += 1
            }
            place(box)
            let baseScreen = camera.toScreen(x: l.x, y: l.anchorY ?? l.y, viewport: vp)
            l.screenOffsetX = p.x - baseScreen.x
            l.screenOffsetY = p.y - baseScreen.y
            // 已处在外层单次无动画 CATransaction 内，直接写 CALayer transform 与连续浮点 position（零嵌套事务开销）
            l.view.layer.setAffineTransform(CGAffineTransform(rotationAngle: CGFloat(l.angle)).scaledBy(x: k, y: k))
            l.view.layer.position = CGPoint(x: p.x, y: p.y)
            let goalAlpha = l.targetAlpha
            if l.view.isHidden {
                // A name that gave way comes back softly. 缩放时一帧里冒出很多名字：只给前十二个起淡入动画，其余直接显示。
                l.view.isHidden = false
                if isNationLike { Self.namesFadedIn += 1 }
                appeared += 1
                if appeared <= 12 || Self.legacy {
                    l.view.alpha = 0
                    UIView.animate(withDuration: 0.22, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState]) { l.view.alpha = goalAlpha }
                } else { l.view.alpha = goalAlpha }
            } else if abs(l.view.alpha - goalAlpha) > 0.01 && (l.view.layer.animationKeys()?.isEmpty ?? true) {
                l.view.alpha = goalAlpha
            }
            visibleLabels.append(l)
        }
        }
        layoutGroup(custom)
        if !metalBackendActive {
            layoutGroup(nations, national: true)
            layoutGroup(capitalNames)
            layoutGroup(otherCities)
            layoutGroup(geoLabels)
        } else {
            for l in nations + cities + geoLabels where !l.view.isHidden { l.view.isHidden = true }
        }
        visibleCacheValid = true
    }
}

/// Troop/hull strength bars and zoomed-in counts under army & fleet icons; they follow the icons while they glide.
final class TroopLabelsView: UIView {
    var texts: [String: String] = [:]
    var ratios: [String: Float] = [:]
    var colors: [String: RGB] = [:]
    private var layers = [String: (layer: CATextLayer, stamp: UInt64)]()
    private var bars = [String: (track: CALayer, fill: CALayer, colorKey: UInt32, stamp: UInt64)]()
    private var frameStamp: UInt64 = 0
    private static var cgColorCache: [UInt32: CGColor] = [:]
    private static let font = UIFont(name: "TW-Kai-98_1", size: 10.5) ?? .systemFont(ofSize: 10.5, weight: .semibold)
    private static let textAttrs: [NSAttributedString.Key: Any] = [.font: font]
    private static let lowFillColor = UIColor(red: 0.78, green: 0.18, blue: 0.14, alpha: 1).cgColor
    private static let midFillColor = UIColor(red: 0.85, green: 0.56, blue: 0.14, alpha: 1).cgColor
    private static let defaultFillColor = UIColor(red: 0.22, green: 0.58, blue: 0.36, alpha: 1).cgColor
    override init(frame: CGRect) { super.init(frame: frame); isUserInteractionEnabled = false }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    private static func cachedColor(_ c: RGB) -> (key: UInt32, cg: CGColor) {
        let r = UInt32(max(0, min(255, Int((c.r * 255).rounded()))))
        let g = UInt32(max(0, min(255, Int((c.g * 255).rounded()))))
        let b = UInt32(max(0, min(255, Int((c.b * 255).rounded()))))
        let key: UInt32 = 0x0100_0000 | (r << 16) | (g << 8) | b
        if let hit = cgColorCache[key] { return (key, hit) }
        if cgColorCache.count > 256 { cgColorCache.removeAll(keepingCapacity: true) }
        let cg = UIColor(red: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 1).cgColor
        cgColorCache[key] = cg
        return (key, cg)
    }

    /// The army icons' size setting (推演与画面).
    var iconScale = 1.0
    var isEmpty: Bool { layers.isEmpty && bars.isEmpty }
    func clear() {
        guard !bars.isEmpty || !layers.isEmpty else { return }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        for (_, entry) in bars { entry.track.removeFromSuperlayer() }
        for (_, entry) in layers { entry.layer.removeFromSuperlayer() }
        bars.removeAll(keepingCapacity: true); layers.removeAll(keepingCapacity: true)
        CATransaction.commit()
    }
    /// 仅在大幅度放大近观时才显露纤细兵力条（不遮挡中远景舆图与军团棋子），并支持在设置中一键彻底关闭。
    func shows(_ camera: MapCamera) -> Bool { MapRenderer.iconPoints(camera.scale, iconScale: iconScale) >= 19.5 }
    func update(_ placed: [(sprite: MapRenderer.ArmySprite, x: Float, y: Float)], camera: MapCamera, viewport: CGSize, spread: [String: SIMD2<Float>] = [:]) {
        guard viewport.width.isFinite, viewport.height.isFinite, viewport.width > 0, viewport.height > 0, camera.isValid else { return }
        let vp = (width: Double(viewport.width), height: Double(viewport.height))
        let icon = MapRenderer.iconPoints(camera.scale, iconScale: iconScale)
        guard icon >= 19.5 else {
            if !isEmpty { clear() }
            return
        }
        frameStamp &+= 1
        let stamp = frameStamp
        CATransaction.begin(); CATransaction.setDisableActions(true)
        let barW = min(22.0, max(14.0, icon * 0.78))
        let barH: Double = 2.6
        let pxScale = Double(max(1, DisplayScreenMetrics.scale))
        var aliveBars = 0
        var aliveLayers = 0
        for p in placed where p.sprite.army > -100_000 {
            let key = p.sprite.key
            guard let ratio = ratios[key], ratio.isFinite, ratio > 0 else { continue }
            let s = camera.toScreen(x: Double(p.x), y: Double(p.y), viewport: vp)
            guard s.x.isFinite, s.y.isFinite, s.x > -40, s.y > -40, s.x < vp.width + 40, s.y < vp.height + 40 else { continue }
            let o = spread[key] ?? SIMD2<Float>(0, 0)
            let bx = s.x + Double(o.x) * icon
            let by = s.y + (Double(o.y) + 0.66) * icon
            guard bx.isFinite && by.isFinite else { continue }
            var entry = bars[key] ?? makeBar(key)
            let clamped = Double(min(1, max(0.04, ratio)))
            let h = p.sprite.fighting ? 3.2 : barH
            let targetBounds = CGRect(x: 0, y: 0, width: barW, height: h)
            if entry.track.bounds != targetBounds { entry.track.bounds = targetBounds }
            let nextPos = CGPoint(x: (bx * pxScale).rounded() / pxScale, y: (by * pxScale).rounded() / pxScale)
            if entry.track.position != nextPos {
                entry.track.position = nextPos
            }
            let targetFill = CGRect(x: 0, y: 0, width: barW * clamped, height: h)
            if entry.fill.frame != targetFill { entry.fill.frame = targetFill }
            let colorKey: UInt32
            let cg: CGColor
            if clamped < 0.25 {
                colorKey = 1; cg = Self.lowFillColor
            } else if clamped < 0.48 {
                colorKey = 2; cg = Self.midFillColor
            } else if let c = colors[key] {
                let cached = Self.cachedColor(c)
                colorKey = cached.key; cg = cached.cg
            } else {
                colorKey = 3; cg = Self.defaultFillColor
            }
            if entry.colorKey != colorKey {
                entry.fill.backgroundColor = cg
                entry.colorKey = colorKey
            }
            if entry.stamp != stamp { aliveBars &+= 1 }
            entry.stamp = stamp
            bars[key] = entry

            // 超高倍近观且非交战时才浮现小号兵力数字，保持画面清透。
            if icon >= 22.5, !p.sprite.fighting, let text = texts[key] {
                var te = layers[key] ?? make(key)
                if (te.layer.string as? String) != text {
                    te.layer.string = text
                    let w = ceil((text as NSString).size(withAttributes: Self.textAttrs).width) + 10
                    te.layer.bounds = CGRect(x: 0, y: 0, width: w, height: 14)
                }
                let textPos = CGPoint(x: (bx * pxScale).rounded() / pxScale, y: ((by + 8.5) * pxScale).rounded() / pxScale)
                if te.layer.position != textPos {
                    te.layer.position = textPos
                }
                if te.stamp != stamp { aliveLayers &+= 1 }
                te.stamp = stamp
                layers[key] = te
            }
        }
        if aliveBars < bars.count {
            for (k, entry) in bars where entry.stamp != stamp { entry.track.removeFromSuperlayer(); bars[k] = nil }
        }
        if aliveLayers < layers.count {
            for (k, entry) in layers where entry.stamp != stamp { entry.layer.removeFromSuperlayer(); layers[k] = nil }
        }
        CATransaction.commit()
    }
    private func makeBar(_ key: String) -> (track: CALayer, fill: CALayer, colorKey: UInt32, stamp: UInt64) {
        let track = CALayer()
        track.backgroundColor = UIColor(red: 0.12, green: 0.09, blue: 0.07, alpha: 0.62).cgColor
        track.cornerRadius = 1.3; track.masksToBounds = true
        track.cornerCurve = .continuous
        track.borderWidth = 0.45; track.borderColor = UIColor(red: 0.96, green: 0.93, blue: 0.86, alpha: 0.68).cgColor
        let fill = CALayer()
        fill.cornerRadius = 1.3; fill.cornerCurve = .continuous
        track.addSublayer(fill)
        layer.addSublayer(track)
        let entry = (track, fill, UInt32(0), UInt64(0))
        bars[key] = entry
        return entry
    }
    private func make(_ key: String) -> (layer: CATextLayer, stamp: UInt64) {
        let l = CATextLayer()
        l.font = Self.font; l.fontSize = 10.5; l.alignmentMode = .center; l.contentsScale = DisplayScreenMetrics.scale
        // 纯色描底标签：去阴影离屏栅格化，零 CoreAnimation 离屏重绘开销
        l.foregroundColor = UIColor(red: 0.99, green: 0.97, blue: 0.92, alpha: 1).cgColor
        l.backgroundColor = UIColor(red: 0.11, green: 0.08, blue: 0.06, alpha: 0.52).cgColor
        l.cornerRadius = 7
        l.cornerCurve = .continuous
        l.masksToBounds = true
        layer.addSublayer(l)
        let entry = (l, UInt64(0))
        layers[key] = entry
        return entry
    }
}
