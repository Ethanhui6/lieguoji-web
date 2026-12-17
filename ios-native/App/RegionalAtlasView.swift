import SwiftUI
import LieguojiCore

/// A region shares one untinted mask across scenarios, themes, pans and zooms.
/// Build after publishing the coast paths so a cold DEM never delays first paint.
private final class AtlasRelief: @unchecked Sendable {
    private final class Store: @unchecked Sendable {
        let images = NSCache<NSString, AtlasRelief>()
        init() {
            images.countLimit = 3
            images.totalCostLimit = 3 * 1024 * 1024
        }
    }
    private static let store = Store()
    let region: HistoricalRegion
    let image: CGImage

    private init(region: HistoricalRegion, image: CGImage) {
        self.region = region
        self.image = image
    }

    static func prepare(_ region: HistoricalRegion) -> AtlasRelief? {
        let key = region.rawValue as NSString
        if let cached = store.images.object(forKey: key) { return cached }
        guard !Task.isCancelled,
              let raster = RegionalAtlasRelief.build(region: region, isCancelled: { Task.isCancelled }),
              let provider = CGDataProvider(data: raster.grayAlpha as CFData),
              let image = CGImage(width: raster.width, height: raster.height, bitsPerComponent: 8,
                                  bitsPerPixel: 16, bytesPerRow: raster.width * 2,
                                  space: CGColorSpaceCreateDeviceGray(),
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent),
              !Task.isCancelled else { return nil }
        let result = AtlasRelief(region: region, image: image)
        store.images.setObject(result, forKey: key, cost: raster.grayAlpha.count)
        return result
    }
}

/// Paths are built once on a worker. All CGMutablePaths stay local to build().
private struct AtlasDrawing: @unchecked Sendable {
    struct Level {
        let land, lakes, rivers: Path
    }
    struct Site {
        let name, nation: String
        let lon, lat: Double
        let position: CGPoint
        let surface: RegionalCoastline.Surface
        let isCapital: Bool
        let weight: Double
        var onLand: Bool { surface == .land }
    }
    let source: AtlasOpeningSites
    let levels: [Level]
    let frame: Path
    let aspect: CGFloat
    let capitals: [Site]
    let capitalOrder: [Int]
    let anchors: [Site]
    let places: [Place]

    struct Place {
        let name: String
        let position: CGPoint
        let zoom: CGFloat
    }

    /// Camera targets only. These never change simulation sites or borders.
    private static func landmarks(in region: HistoricalRegion) -> [(String, Double, Double, CGFloat)] {
        switch region {
        case .japanDetail:
            return [("近畿", 135.70, 34.88, 13), ("濑户内海", 133.45, 34.28, 7), ("琵琶湖", 136.06, 35.26, 14),
                    ("诹访湖", 138.093, 36.049, 48), ("北海道", 142.87, 43.15, 3), ("九州", 130.9, 32.8, 4)]
        case .europe:
            return [("英吉利海峡", 0.21, 50.5, 7), ("丹麦诸海峡", 11.2, 55.5, 9),
                    ("挪威峡湾", 6.1, 61, 8), ("爱琴海", 25, 37.8, 5)]
        case .world:
            return [("夏威夷", -157.9, 21, 18), ("东南亚", 119, 3, 5), ("西欧", 6, 48, 6), ("南美洲", -59, -17, 2.6)]
        case .eastAsiaJapan:
            return [("珍珠港", -157.96, 21.36, 28), ("东海", 125, 30, 5), ("菲律宾", 122, 12, 4), ("马六甲海峡", 102, 2.4, 8)]
        case .china:
            return [("渤海湾", 119, 39, 6), ("珠江口", 113.65, 22.38, 14), ("台湾海峡", 119.56, 24, 8), ("海南", 109.8, 19, 7)]
        case .huaxia:
            return [("长江口", 121.55, 31.4, 7), ("关中", 108.9, 34.38, 5), ("洞庭湖", 112.76, 29.1, 9), ("鄱阳湖", 116.23, 29, 9)]
        case .mediterranean:
            return [("迦太基", 10.32, 36.85, 9), ("西西里", 14.2, 37.6, 8),
                    ("博斯普鲁斯海峡", 29, 41.1, 15), ("尼罗河口", 31, 31, 7)]
        case .custom: return []
        }
    }

    static func build(_ scenario: HistoricalScenario) -> Self? {
        guard let map = RegionalCoastline.map(for: scenario) else { return nil }
        let source = AtlasOpeningSites(scenario)
        let belligerents = source.belligerents
        let p = map.projection
        func point(_ lon: Double, _ lat: Double) -> CGPoint? {
            guard let xy = p.project(lon: lon, lat: lat) else { return nil }
            return CGPoint(x: xy.x, y: xy.y)
        }
        let outline = CGMutablePath()
        let corners = [(p.west, p.north), (p.east, p.north), (p.east, p.south), (p.west, p.south)]
        for i in corners.indices {
            let a = corners[i], b = corners[(i + 1) % 4]
            for step in 0..<256 {
                let t = Double(step) / 256
                if let dot = point(a.0 + t * (b.0 - a.0), a.1 + t * (b.1 - a.1)) {
                    if outline.isEmpty { outline.move(to: dot) } else { outline.addLine(to: dot) }
                }
            }
        }
        outline.closeSubpath()
        let tiers: [CGFloat] = [1 / 2000, 1 / 10000, 0]
        let paths = tiers.map { _ in (0...2).map { _ in CGMutablePath() } }
        let rank = p.region == .world ? [4, 7, 10] : [6, 8, 10]
        for contour in map.contours {
            if Task.isCancelled { return nil }
            let dots = contour.vertices.compactMap { v in
                point(Double(v.x) / RegionalCoastline.scale, Double(v.y) / RegionalCoastline.scale)
            }
            let closed = contour.layer < 2
            for i in tiers.indices where contour.layer <= rank[i] + 2 {
                guard let first = dots.first else { continue }
                var previous = first
                var line = [first]
                let tolerance = tiers[i]
                for j in dots.indices.dropFirst() {
                    let dot = dots[j]
                    if abs(previous.x - dot.x) + abs(previous.y - dot.y) >= tolerance ||
                        (!closed && j == dots.count - 1) {
                        line.append(dot)
                        previous = dot
                    }
                }
                guard line.count >= (closed ? 3 : 2) else { continue }
                let path = paths[i][min(contour.layer, 2)]
                path.addLines(between: line)
                if closed { path.closeSubpath() }
            }
        }
        let levels = paths.map { Level(land: Path($0[0]), lakes: Path($0[1]), rivers: Path($0[2])) }
        let pins = scenario.nations.compactMap { nation -> Site? in
            let lon = nation.capitalLon, lat = nation.capitalLat
            guard !Task.isCancelled, let dot = point(lon, lat) else { return nil }
            let surface = map.surface(lon: lon, lat: lat) ?? .sea
            return Site(
                name: source.name(nation.capitalName, lon: lon, lat: lat),
                nation: nation.name,
                lon: lon,
                lat: lat,
                position: dot,
                surface: surface,
                isCapital: true,
                weight: belligerents.contains(nation.id) ? 1 : 0
            )
        }
        // 绘制优先级独立于地点下标，保留寻地菜单和点击操作的原有顺序。
        let capitalOrder = pins.indices.sorted {
            pins[$0].weight == pins[$1].weight ? $0 < $1 : pins[$0].weight > pins[$1].weight
        }
        var rawAnchors: [(order: Int, site: Site)] = []
        var anchorSeq = 0
        for nation in scenario.nations {
            for anchor in nation.anchors {
                if Task.isCancelled { return nil }
                let trimmed = anchor.provinceName.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { continue }
                if abs(anchor.lon - nation.capitalLon) < 0.02 && abs(anchor.lat - nation.capitalLat) < 0.02 {
                    continue
                }
                guard let dot = point(anchor.lon, anchor.lat) else { continue }
                let surface = map.surface(lon: anchor.lon, lat: anchor.lat) ?? .sea
                rawAnchors.append((
                    order: anchorSeq,
                    site: Site(
                        name: source.name(trimmed, lon: anchor.lon, lat: anchor.lat),
                        nation: nation.name,
                        lon: anchor.lon,
                        lat: anchor.lat,
                        position: dot,
                        surface: surface,
                        isCapital: false,
                        weight: anchor.weight
                    )
                ))
                anchorSeq += 1
            }
        }
        rawAnchors.sort { a, b in
            if a.site.weight != b.site.weight { return a.site.weight > b.site.weight }
            return a.order < b.order
        }
        let anchors = rawAnchors.map(\.site)
        let places = landmarks(in: scenario.region).compactMap { item -> Place? in
            guard let dot = point(item.1, item.2) else { return nil }
            return Place(name: item.0, position: dot, zoom: item.3)
        }
        return Self(source: source, levels: levels, frame: Path(outline), aspect: CGFloat(p.aspect),
                    capitals: pins, capitalOrder: capitalOrder, anchors: anchors, places: places)
    }
}

struct RegionalAtlasView: View {
    private enum Overlay: Hashable { case banner, find, zoom }
    private struct OverlayFrames: PreferenceKey {
        static var defaultValue: [Overlay: CGRect] { [:] }
        static func reduce(value: inout [Overlay: CGRect], nextValue: () -> [Overlay: CGRect]) {
            value.merge(nextValue(), uniquingKeysWith: { _, next in next })
        }
    }

    private enum SelectedSite: Equatable {
        case capital(Int)
        case anchor(Int)
    }

    let scenario: HistoricalScenario
    let onUnavailable: @MainActor () -> Void
    private let focusRelay: RegionalAtlasFocusRelay?
    private let focusRequest: RegionalAtlasCameraFocus?
    @GestureState private var navigating = false
    @State private var dragBaseline = AtlasDragBaseline()
    @State private var drawing: AtlasDrawing?
    @State private var relief: AtlasRelief?
    @State private var features: RegionalFeatureLabels.PreparedSet?
    @State private var reliefReadyFor: AtlasOpeningSites?
    @State private var overlayFrames: [Overlay: CGRect] = [:]
    @Namespace private var atlasSpace
    @State private var camera = Camera()
    @State private var start: Camera?
    @State private var selected: SelectedSite?
    @State private var pinching = false
    @State private var viewportSize: CGSize = .zero
    @State private var lastAppliedSyncToken: UInt64 = 0

    init(
        scenario: HistoricalScenario,
        focus: RegionalAtlasCameraFocus? = nil,
        relay: RegionalAtlasFocusRelay? = nil,
        onUnavailable: @escaping @MainActor () -> Void
    ) {
        self.scenario = scenario
        self.focusRequest = focus
        self.focusRelay = relay
        self.onUnavailable = onUnavailable
    }

    private struct Camera {
        var zoom: CGFloat = 1
        var offset: CGSize = .zero

        static func baseScale(_ size: CGSize, _ aspect: CGFloat) -> CGFloat {
            guard size.width > 0, size.height > 0, aspect > 0 else { return 1 }
            return max(1, min(size.width / aspect, size.height))
        }

        func scale(_ size: CGSize, _ aspect: CGFloat) -> CGFloat {
            Self.baseScale(size, aspect) * zoom
        }

        func origin(_ size: CGSize, _ aspect: CGFloat) -> CGPoint {
            let h = scale(size, aspect)
            return CGPoint(x: (size.width - h * aspect) / 2 + offset.width,
                           y: (size.height - h) / 2 + offset.height)
        }

        func confined(_ size: CGSize, _ aspect: CGFloat) -> Camera {
            guard size.width > 0, size.height > 0, aspect > 0 else { return self }
            let h = scale(size, aspect)
            if zoom <= 1.01 { return Camera() }
            let dx = max(0, (h * aspect - size.width) / 2 + 24)
            let maxY = max(0, (h - size.height) / 2 + 48)
            let minY = -max(0, (h - size.height) / 2 + 72)
            return Camera(
                zoom: zoom,
                offset: CGSize(
                    width: min(dx, max(-dx, offset.width)),
                    height: min(maxY, max(minY, offset.height))
                )
            )
        }

        func zoomed(_ factor: CGFloat, at pt: CGPoint, size: CGSize, aspect: CGFloat) -> Camera {
            let next = min(48, max(1, zoom * factor)), ratio = next / zoom
            let x = (pt.x - size.width / 2) * (1 - ratio) + offset.width * ratio
            let y = (pt.y - size.height / 2) * (1 - ratio) + offset.height * ratio
            return Camera(zoom: next, offset: CGSize(width: x, height: y)).confined(size, aspect)
        }

        func locate(_ dot: CGPoint, _ size: CGSize, _ aspect: CGFloat) -> CGPoint {
            let pos = origin(size, aspect), h = scale(size, aspect)
            return CGPoint(x: pos.x + dot.x * h, y: pos.y + dot.y * h)
        }

        func centerPoint(_ size: CGSize, _ aspect: CGFloat) -> CGPoint {
            let h = scale(size, aspect)
            guard h > 0 else { return CGPoint(x: aspect * 0.5, y: 0.5) }
            return CGPoint(
                x: aspect * 0.5 - offset.width / h,
                y: 0.5 - offset.height / h
            )
        }

        static func focused(at point: CGPoint, pixelsPerUnit: CGFloat, size: CGSize, aspect: CGFloat) -> Camera {
            let base = baseScale(size, aspect)
            let targetZoom = min(48, max(1, pixelsPerUnit / max(1, base)))
            var target = Camera(zoom: targetZoom)
            let h = target.scale(size, aspect)
            target.offset = CGSize(
                width: (aspect * 0.5 - point.x) * h,
                height: (0.5 - point.y) * h
            )
            return target.confined(size, aspect)
        }
    }

    var body: some View {
        let source = AtlasOpeningSites(scenario)
        ZStack {
            Theme.wash
            if let drawing, drawing.source == source {
                GeometryReader { proxy in
                    map(drawing, size: proxy.size)
                        .onAppear {
                            handleViewportReady(proxy.size, art: drawing)
                        }
                        .onChange(of: proxy.size) { _, size in
                            handleViewportResize(size, art: drawing)
                        }
                }
            } else {
                ProgressView("展开舆图").font(Theme.caption).tint(Theme.tealInk)
            }
        }
        .onChange(of: focusRequest?.syncToken) { _, _ in
            applyPendingExternalFocusIfNeeded()
        }
        .task(id: source) {
            drawing = nil
            relief = nil
            features = nil
            reliefReadyFor = nil
            overlayFrames = [:]
            camera = Camera()
            start = nil
            pinching = false
            dragBaseline = AtlasDragBaseline()
            selected = nil
            lastAppliedSyncToken = 0
            let input = scenario
            let task = Task.detached(priority: .userInitiated) { AtlasDrawing.build(input) }
            let result = await withTaskCancellationHandler(operation: { await task.value },
                                                           onCancel: { task.cancel() })
            guard !Task.isCancelled else { return }
            if let result {
                drawing = result
                if viewportSize.width > 1, viewportSize.height > 1 {
                    handleViewportReady(viewportSize, art: result)
                }
                // 海岸和剧本城点已可操作。山川地名沿用局内标准画幅和年代分界，与地形并行准备。
                let work = Task.detached(priority: .utility) { AtlasRelief.prepare(input.region) }
                let key = RegionalFeatureLabels.RequestKey(region: input.region, width: 1600, height: 900,
                                                           year: RegionalFeatureLabels.labelYear(input.year))
                let flag = CancellationFlag()
                let prepared = await withTaskCancellationHandler(operation: {
                    let names: RegionalFeatureLabels.PreparedSet? = await withCheckedContinuation { continuation in
                        RegionalFeatureLabels.prepareAsync(key: key, cancellation: flag) {
                            continuation.resume(returning: $0)
                        }
                    }
                    return (await work.value, names)
                }, onCancel: {
                    flag.cancel()
                    work.cancel()
                })
                guard !Task.isCancelled, drawing?.source == source else { return }
                relief = prepared.0
                features = prepared.1
                reliefReadyFor = source
            } else {
                onUnavailable()
            }
        }
    }

    private func handleViewportReady(_ size: CGSize, art: AtlasDrawing) {
        guard size.width > 1, size.height > 1 else { return }
        viewportSize = size
        if let ext = focusRequest,
           ext.syncToken > 0,
           ext.syncToken != lastAppliedSyncToken {
            applyExternalFocus(ext, art: art, size: size)
        } else {
            camera = camera.confined(size, art.aspect)
            publishFocus(art: art, size: size)
        }
    }

    private func handleViewportResize(_ size: CGSize, art: AtlasDrawing) {
        guard size.width > 1, size.height > 1 else { return }
        viewportSize = size
        camera = camera.confined(size, art.aspect)
        if let ext = focusRequest,
           ext.syncToken > 0,
           ext.syncToken != lastAppliedSyncToken {
            applyExternalFocus(ext, art: art, size: size)
        } else {
            publishFocus(art: art, size: size)
        }
    }

    private func applyPendingExternalFocusIfNeeded() {
        guard let ext = focusRequest,
              ext.syncToken > 0,
              ext.syncToken != lastAppliedSyncToken,
              let art = drawing,
              viewportSize.width > 1, viewportSize.height > 1 else { return }
        applyExternalFocus(ext, art: art, size: viewportSize)
    }

    private func selectedSite(in art: AtlasDrawing) -> AtlasDrawing.Site? {
        switch selected {
        case .capital(let i) where art.capitals.indices.contains(i):
            return art.capitals[i]
        case .anchor(let i) where art.anchors.indices.contains(i):
            return art.anchors[i]
        default:
            return nil
        }
    }

    private func showsAnchors(for zoom: CGFloat) -> Bool {
        zoom >= (scenario.region == .world ? 2.8 : 2.0)
    }

    private static func formattedCoordinates(lon: Double, lat: Double) -> String {
        let ew = lon >= 0 ? "东经" : "西经"
        let ns = lat >= 0 ? "北纬" : "南纬"
        return String(format: "%@%.2f° · %@%.2f°", ew, abs(lon), ns, abs(lat))
    }

    private static func originSurfaceNote(_ surface: RegionalCoastline.Surface) -> String? {
        switch surface {
        case .land:
            return nil
        case .lake:
            return "现代岸线判为湖面 · 近岸原点待复核"
        case .sea:
            return "现代岸线判为海面 · 近岸原点待复核"
        }
    }

    private func applyExternalFocus(_ ext: RegionalAtlasCameraFocus, art: AtlasDrawing, size: CGSize) {
        lastAppliedSyncToken = ext.syncToken
        camera = Camera.focused(
            at: ext.point,
            pixelsPerUnit: ext.pixelsPerUnit,
            size: size,
            aspect: art.aspect
        )
        if let site = selectedSite(in: art) {
            let dot = camera.locate(site.position, size, art.aspect)
            if !CGRect(origin: .zero, size: size).contains(dot) {
                selected = nil
            }
        }
        publishFocus(art: art, size: size, token: ext.syncToken)
    }

    private func publishFocus(art: AtlasDrawing, size: CGSize, token: UInt64? = nil) {
        guard let focusRelay, size.width > 1, size.height > 1 else { return }
        let preservedToken = token ?? lastAppliedSyncToken
        let next = RegionalAtlasCameraFocus(
            point: camera.centerPoint(size, art.aspect),
            pixelsPerUnit: camera.scale(size, art.aspect),
            aspect: art.aspect,
            syncToken: preservedToken
        )
        focusRelay.record(next)
    }

    private func measureOverlay(_ part: Overlay) -> some View {
        GeometryReader { proxy in
            Color.clear.preference(key: OverlayFrames.self, value: [part: proxy.frame(in: .named(atlasSpace))])
        }
    }

    private func map(_ art: AtlasDrawing, size: CGSize) -> some View {
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let compact = size.width < 390
        let zoom = MagnifyGesture()
            .onChanged { value in
                if !pinching {
                    start = camera
                    pinching = true
                    dragBaseline.beginPinch()
                }
                let a = value.startAnchor
                let pt = CGPoint(x: a.x * size.width, y: a.y * size.height)
                camera = (start ?? camera).zoomed(value.magnification, at: pt, size: size, aspect: art.aspect)
                publishFocus(art: art, size: size)
            }
            .onEnded { _ in
                start = nil
                pinching = false
                publishFocus(art: art, size: size)
            }
        let drag = DragGesture(minimumDistance: 5)
            .onChanged { value in
                guard !pinching else { return }
                let delta = dragBaseline.adjusted(value.translation)
                if start == nil { start = camera }
                var next = start ?? camera
                next.offset.width += delta.width
                next.offset.height += delta.height
                camera = next.confined(size, art.aspect)
                publishFocus(art: art, size: size)
            }
            .onEnded { _ in
                if !pinching { start = nil }
                dragBaseline = AtlasDragBaseline()
                publishFocus(art: art, size: size)
            }
        let atlasID = scenario.id
        return Canvas(rendersAsynchronously: !ShotTour.on) { context, viewport in
            draw(&context, art, size: viewport)
            if ShotTour.on, reliefReadyFor == art.source, viewport.width > 200, viewport.height > 140, !art.capitals.isEmpty {
                Task { @MainActor in ShotTour.drawnAtlasID = atlasID }
            }
        }
        .contentShape(Rectangle())
        .gesture(zoom.simultaneously(with: drag).updating($navigating) { _, active, _ in
            active = true
        })
        .onChange(of: navigating) { _, active in
            guard !active else { return }
            // The system can cancel without calling either onEnded.
            start = nil
            pinching = false
            dragBaseline = AtlasDragBaseline()
        }
        .onTapGesture(count: 2, coordinateSpace: .local) { pt in
            camera = camera.zoom > 1.1 ? Camera() : camera.zoomed(3, at: pt, size: size, aspect: art.aspect)
            publishFocus(art: art, size: size)
        }
        .onTapGesture(count: 1, coordinateSpace: .local) { pt in
            let viewport = CGRect(origin: .zero, size: size).insetBy(dx: -24, dy: -24)
            var bestCapital: CGFloat = 24
            var hit: SelectedSite? = nil
            for (i, pin) in art.capitals.enumerated() {
                let dot = camera.locate(pin.position, size, art.aspect)
                guard viewport.contains(dot) else { continue }
                let distance = hypot(dot.x - pt.x, dot.y - pt.y)
                if distance < bestCapital {
                    bestCapital = distance
                    hit = .capital(i)
                }
            }
            if showsAnchors(for: camera.zoom) {
                // A nearby capital must not swallow a direct tap on a separate
                // stronghold. Capitals still win a tie or an overlapping dot.
                var bestAnchor: CGFloat = min(20, bestCapital - 2)
                for (i, anchor) in art.anchors.enumerated() {
                    let dot = camera.locate(anchor.position, size, art.aspect)
                    guard viewport.contains(dot) else { continue }
                    let distance = hypot(dot.x - pt.x, dot.y - pt.y)
                    if distance < bestAnchor {
                        bestAnchor = distance
                        hit = .anchor(i)
                    }
                }
            }
            selected = hit
        }
        .overlay(alignment: .topLeading) {
            let showAnchorsNow = showsAnchors(for: camera.zoom)
            VStack(alignment: .leading, spacing: 3) {
                if let site = selectedSite(in: art) {
                    HStack(spacing: 5) {
                        Text(site.isCapital ? "都城" : "据点")
                            .font(Theme.caption)
                            .foregroundStyle(site.isCapital ? Theme.seal : Theme.tealInk)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Theme.wash, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                        Text(site.name + " · " + site.nation)
                            .font(Theme.serif(15))
                            .foregroundStyle(Theme.ink)
                            .lineLimit(1)
                    }
                    Text(Self.formattedCoordinates(lon: site.lon, lat: site.lat) + " · 现代岸线")
                        .font(Theme.caption)
                        .monospacedDigit()
                        .foregroundStyle(Theme.ink2)
                        .lineLimit(1)
                    if let note = Self.originSurfaceNote(site.surface) {
                        Text(note)
                            .font(Theme.caption)
                            .foregroundStyle(Theme.seal)
                            .lineLimit(1)
                    }
                } else {
                    Text(scenario.region.title + " · 现代岸线")
                        .font(Theme.caption)
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                    HStack(spacing: 6) {
                        HStack(spacing: 3) {
                            Circle().fill(Theme.seal).frame(width: 6, height: 6)
                            Text("都城")
                        }
                        if !art.anchors.isEmpty {
                            HStack(spacing: 3) {
                                Rectangle()
                                    .fill(Theme.tealInk)
                                    .frame(width: 5.5, height: 5.5)
                                    .rotationEffect(.degrees(45))
                                Text(showAnchorsNow ? "据点" : (compact ? "放大显据点" : "放大显示据点"))
                            }
                        }
                        HStack(spacing: 3) {
                            Circle()
                                .fill(Theme.paperLight)
                                .overlay(Circle().stroke(Theme.seal, lineWidth: 1.2))
                                .frame(width: 6, height: 6)
                            Text(compact ? "空心待复核" : "空心近岸原点待复核")
                        }
                    }
                    .font(Theme.caption)
                    .foregroundStyle(Theme.ink2)
                    .lineLimit(1)
                    .minimumScaleFactor(0.84)
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(Theme.paperLight.opacity(0.94), in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous).stroke(Theme.hairline, lineWidth: 0.65))
            .background { measureOverlay(.banner) }
            .frame(maxWidth: max(180, size.width - 20), alignment: .leading)
            .padding(10)
            .allowsHitTesting(false)
        }
        .overlay(alignment: .bottom) { overviewPlaces(art, size: size) }
        .overlay(alignment: .bottom) {
            HStack(alignment: .bottom, spacing: 8) {
                GameMenuButton(
                    title: "寻地",
                    message: "选择地标或剧本都城，移至地图中央。",
                    seal: "舆",
                    actions: {
                        let landmarks: [GameDialogAction] = art.places.map { place in
                            .normal(place.name) {
                                selected = nil
                                focus(place.position, zoom: place.zoom, art: art, size: size)
                            }
                        }
                        let cities: [GameDialogAction] = art.capitals.indices.map { i in
                            let pin = art.capitals[i]
                            return .normal(pin.name + " · " + pin.nation, selected: selected == .capital(i)) {
                                selected = .capital(i)
                                focus(pin.position, zoom: scenario.region == .world ? 22 : 10, art: art, size: size)
                            }
                        }
                        return landmarks + cities
                    }
                ) {
                    HStack(spacing: compact ? 4 : 5) {
                        InkIcon(glyph: .locate, size: 15, weight: 1.7)
                        Text("寻地").font(Theme.caption).lineLimit(1)
                    }
                    .foregroundStyle(Theme.ink)
                    .padding(.horizontal, compact ? 10 : 12)
                    .frame(minWidth: 44, minHeight: 44)
                    .background(Theme.paperLight.opacity(0.95), in: Capsule())
                    .overlay(Capsule().stroke(Theme.hairline, lineWidth: 0.7))
                }
                .accessibilityLabel("选择地标或都城")
                .background { measureOverlay(.find) }

                Spacer(minLength: 4)

                HStack(spacing: compact ? 0 : 2) {
                    Text(String(format: "%.1f×", camera.zoom))
                        .font(Theme.caption)
                        .monospacedDigit()
                        .lineLimit(1)
                        .padding(.leading, compact ? 8 : 10)
                        .padding(.trailing, compact ? 2 : 0)
                    control(.minus, "缩小") {
                        camera = camera.zoomed(0.625, at: center, size: size, aspect: art.aspect)
                        publishFocus(art: art, size: size)
                    }
                    control(.plus, "放大") {
                        camera = camera.zoomed(1.6, at: center, size: size, aspect: art.aspect)
                        publishFocus(art: art, size: size)
                    }
                    control(.refresh, "恢复全图") {
                        camera = Camera()
                        selected = nil
                        publishFocus(art: art, size: size)
                    }
                }
                .foregroundStyle(Theme.ink)
                .background(Theme.paperLight.opacity(0.95), in: Capsule())
                .background { measureOverlay(.zoom) }
                .overlay(Capsule().stroke(Theme.hairline, lineWidth: 0.7))
            }
            .padding(10)
        }
        .coordinateSpace(name: atlasSpace)
        .onPreferenceChange(OverlayFrames.self) { frames in
            if frames != overlayFrames { overlayFrames = frames }
        }
        .clipped()
    }

    private func focus(_ position: CGPoint, zoom: CGFloat, art: AtlasDrawing, size: CGSize) {
        GameFeel.shared.tap()
        var target = Camera(zoom: zoom)
        let height = target.scale(size, art.aspect)
        target.offset = CGSize(width: (art.aspect * 0.5 - position.x) * height,
                               height: (0.5 - position.y) * height)
        camera = target.confined(size, art.aspect)
        publishFocus(art: art, size: size)
    }

    // Show detail in the unused margin of a portrait overview, without cropping
    // the original frame. Reuse the atlas paths and the same focus as 寻地.
    private func overviewLayout(_ art: AtlasDrawing, size: CGSize) -> (preview: CGFloat, bottom: CGFloat)? {
        var spare = (size.height - Camera.baseScale(size, art.aspect)) * 0.5 - 66
        // The Japanese projection includes open water below Kyushu. Reuse
        // the empty strip only when no capital can be covered, even on a small screen.
        if scenario.region == .japanDetail, camera.zoom <= 1.01, spare < 76 {
            let southernmost = art.capitals.reduce(CGFloat.zero) {
                max($0, camera.locate($1.position, size, art.aspect).y)
            }
            let room = size.height - southernmost - 60 - 14
            spare = max(spare, min(82, room))
        }
        guard camera.zoom <= 1.01, selected == nil, !pinching, start == nil,
              size.width >= 300, size.height > size.width, spare >= 44, !art.places.isEmpty else { return nil }
        let preview: CGFloat = spare >= 76 ? min(78, spare - 30) : 0
        let bottom = 60 + max(0, (spare - (preview > 0 ? preview + 30 : 44)) * 0.5)
        return (preview, bottom)
    }

    @ViewBuilder
    private func overviewPlaces(_ art: AtlasDrawing, size: CGSize) -> some View {
        if let layout = overviewLayout(art, size: size) {
            let extent = Camera.baseScale(size, art.aspect)
            let count = min(art.places.count, size.width < 345 ? 2 : 3)
            let insetHeight = layout.preview
            HStack(spacing: 8) {
                ForEach(0..<count, id: \.self) { i in
                    let place = art.places[i]
                    Button {
                        focus(place.position, zoom: place.zoom, art: art, size: size)
                    } label: {
                        VStack(spacing: 0) {
                            if insetHeight > 0 {
                                detailWindow(place: place, art: art, extent: extent)
                                    .frame(height: insetHeight)
                                    .clipped()
                            }
                            HStack(spacing: 4) {
                                InkIcon(glyph: .locate, size: 12, weight: 1.5)
                                    .foregroundStyle(Theme.tealInk)
                                Text(place.name)
                                    .font(Theme.caption)
                                    .foregroundStyle(Theme.ink)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.82)
                            }
                            .frame(height: insetHeight > 0 ? 30 : 44)
                        }
                        .frame(maxWidth: .infinity)
                        .background(Theme.paperLight)
                        .clipShape(RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous)
                            .stroke(Theme.hairline, lineWidth: 0.7))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityLabel(Text("放大查看" + place.name))
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, layout.bottom)
        }
    }

    private func detailWindow(place: AtlasDrawing.Place, art: AtlasDrawing, extent: CGFloat) -> some View {
        Canvas(rendersAsynchronously: !ShotTour.on) { ctx, size in
            // Same projected coordinates as the main overview, no independent
            // stretch or synthetic coastal geometry in the smaller view.
            let scale = max(1, extent * place.zoom * 0.45)
            let level = art.levels[scale < 1450 ? 0 : (scale < 6500 ? 1 : 2)]
            ctx.translateBy(x: size.width / 2 - place.position.x * scale,
                            y: size.height / 2 - place.position.y * scale)
            ctx.scaleBy(x: scale, y: scale)
            let sea = Theme.seaColor("warmPaper")
            let water = GiltTokens.Palette.chipTeal
            let fill = FillStyle(eoFill: true)
            ctx.fill(art.frame, with: .color(sea))
            ctx.fill(level.land, with: .color(Theme.paperLight), style: fill)
            ctx.stroke(level.land, with: .color(water), lineWidth: 0.55 / scale)
            ctx.fill(level.lakes, with: .color(sea), style: fill)
            ctx.stroke(level.rivers, with: .color(water), lineWidth: 0.65 / scale)
        }
        .accessibilityHidden(true)
    }

    private func control(_ glyph: InkGlyph, _ label: String, action: @escaping () -> Void) -> some View {
        Button {
            GameFeel.shared.tap()
            action()
        } label: {
            InkIcon(glyph: glyph, size: 15, weight: 1.7)
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(Text(label))
    }

    private func draw(_ context: inout GraphicsContext, _ art: AtlasDrawing, size: CGSize) {
        let scale = camera.scale(size, art.aspect)
        let origin = camera.origin(size, art.aspect)
        let level = art.levels[scale < 1450 ? 0 : (scale < 6500 ? 1 : 2)]
        var land = context
        land.translateBy(x: origin.x, y: origin.y)
        land.scaleBy(x: scale, y: scale)
        let sea = Theme.seaColor("warmPaper")
        let river = GiltTokens.Palette.chipTeal
        let rule = FillStyle(eoFill: true)
        land.fill(art.frame, with: .color(sea))
        land.fill(level.land, with: .color(Theme.paperLight), style: rule)
        if let relief, relief.region == scenario.region, reliefReadyFor == art.source {
            var terrain = land
            terrain.clip(to: level.land, style: rule)
            var mask = terrain.resolve(Image(decorative: relief.image, scale: 1).renderingMode(.template))
            mask.shading = .color(Theme.ink)
            terrain.opacity = 0.22
            terrain.draw(mask, in: CGRect(x: 0, y: 0, width: art.aspect, height: 1))
        }
        land.stroke(level.land, with: .color(river.opacity(0.68)), lineWidth: 0.65 / scale)
        land.fill(level.lakes, with: .color(sea), style: rule)
        land.stroke(level.lakes, with: .color(river.opacity(0.75)), lineWidth: 0.7 / scale)
        land.stroke(level.rivers, with: .color(river.opacity(0.86)), lineWidth: 0.85 / scale)
        land.stroke(art.frame, with: .color(Theme.hairline), lineWidth: 0.8 / scale)

        let viewport = CGRect(origin: .zero, size: size)
        let compact = size.width < 390
        let isCompactCanvas = size.width < 365 || min(size.width, size.height) < 280
        let lowLandscape = size.width > size.height && size.height < 280
        let activeSite = selectedSite(in: art)
        let topBannerHeight: CGFloat = {
            if let site = activeSite {
                return site.onLand ? 58 : 76
            }
            return 54
        }()
        let bannerWidth: CGFloat = activeSite != nil ? 296 : (compact ? 208 : (lowLandscape ? 264 : 296))
        let bottomTrailingWidth: CGFloat = compact ? 188 : 198
        let paper = CGRect(origin: origin, size: CGSize(width: scale * art.aspect, height: scale))
        let visible = paper.intersection(viewport)
        let spacing = AtlasSiteLabels.Spacing(visibleMap: visible, zoom: camera.zoom,
                                              islandChain: scenario.region == .japanDetail)
        var labels = AtlasSiteLabels.Layout(in: viewport, spacing: spacing)
        func reserveControl(_ part: Overlay, fallback: CGRect) {
            let frame = overlayFrames[part].flatMap { !$0.isEmpty && viewport.contains($0) ? $0 : nil } ?? fallback
            labels.reserve(frame.insetBy(dx: -3, dy: -3))
        }
        reserveControl(.banner, fallback: CGRect(x: 10, y: 10, width: min(bannerWidth, size.width - 20), height: topBannerHeight - 10))
        reserveControl(.find, fallback: CGRect(x: 10, y: size.height - 54, width: compact ? 68 : 74, height: 44))
        reserveControl(.zoom, fallback: CGRect(x: size.width - 10 - bottomTrailingWidth, y: size.height - 54,
                                               width: bottomTrailingWidth, height: 44))

        func screenPoint(_ position: CGPoint) -> CGPoint {
            CGPoint(x: origin.x + position.x * scale, y: origin.y + position.y * scale)
        }

        func diamondPath(at center: CGPoint, radius r: CGFloat) -> Path {
            var path = Path()
            path.move(to: CGPoint(x: center.x, y: center.y - r))
            path.addLine(to: CGPoint(x: center.x + r, y: center.y))
            path.addLine(to: CGPoint(x: center.x, y: center.y + r))
            path.addLine(to: CGPoint(x: center.x - r, y: center.y))
            path.closeSubpath()
            return path
        }

        let showAnchorsNow = showsAnchors(for: camera.zoom)
        var visibleAnchors: [(index: Int, dot: CGPoint)] = []
        if showAnchorsNow {
            visibleAnchors.reserveCapacity(min(art.anchors.count, 96))
            for (i, anchor) in art.anchors.enumerated() {
                let dot = screenPoint(anchor.position)
                guard viewport.contains(dot) else { continue }
                visibleAnchors.append((i, dot))
            }
        } else if case .anchor(let selAnchor) = selected, art.anchors.indices.contains(selAnchor) {
            let dot = screenPoint(art.anchors[selAnchor].position)
            if viewport.contains(dot) {
                visibleAnchors.append((selAnchor, dot))
            }
        }

        if let layout = overviewLayout(art, size: size) {
            let height = layout.preview > 0 ? layout.preview + 30 : 44
            labels.reserve(CGRect(x: 12, y: size.height - layout.bottom - height, width: size.width - 24, height: height))
        }
        for (i, dot) in visibleAnchors {
            // Reserve all visible dots before placing even the first capital.
            let radius: CGFloat = selected == .anchor(i) ? 7.75 : 3.7
            labels.reserve(CGRect(x: dot.x - radius, y: dot.y - radius, width: 2 * radius, height: 2 * radius))
            let anchor = art.anchors[i]
            let isSelectedAnchor = (selected == .anchor(i))
            let outer = diamondPath(at: dot, radius: isSelectedAnchor ? 3.8 : 3.1)
            context.fill(outer, with: .color(Theme.paperLight))
            context.stroke(outer, with: .color(Theme.tealInk), lineWidth: 1.2)
            if anchor.onLand {
                context.fill(diamondPath(at: dot, radius: isSelectedAnchor ? 2.1 : 1.7), with: .color(Theme.tealInk))
            }
            if isSelectedAnchor {
                let ring = CGRect(x: dot.x - 7, y: dot.y - 7, width: 14, height: 14)
                context.stroke(Path(ellipseIn: ring), with: .color(Theme.tealInk), lineWidth: 1.5)
            }
        }

        let pins = art.capitals.map { screenPoint($0.position) }
        for (i, dot) in pins.enumerated() where viewport.contains(dot) {
            let box = CGRect(x: dot.x - 3.5, y: dot.y - 3.5, width: 7, height: 7)
            let margin: CGFloat = selected == .capital(i) ? 4.8 : 0.65
            labels.reserve(box.insetBy(dx: -margin, dy: -margin))
            let pin = Path(ellipseIn: box)
            context.fill(pin, with: .color(Theme.paperLight))
            context.stroke(pin, with: .color(Theme.seal), lineWidth: 1.3)
            if art.capitals[i].onLand {
                context.fill(Path(ellipseIn: box.insetBy(dx: 1.4, dy: 1.4)), with: .color(Theme.seal))
            }
            if selected == .capital(i) {
                context.stroke(Path(ellipseIn: box.insetBy(dx: -4, dy: -4)), with: .color(Theme.seal), lineWidth: 1.6)
            }
        }

        typealias Stock = GiltTokens.Folio
        func paperSlip(_ rect: CGRect, active: Bool, secondary: Bool) {
            let pad = rect.insetBy(dx: -2, dy: -1)
            let slip = FolioSlip(cut: active ? 2 : 1.3).path(in: pad)
            context.fill(slip, with: .color(Stock.sheet.opacity(active ? 1 : (secondary ? 0.84 : 0.92))))
            if active { context.stroke(slip, with: .color(Stock.vermilion), lineWidth: 0.9) }
        }
        func placeLabel(_ site: AtlasDrawing.Site, at dot: CGPoint, active: Bool = false) {
            let important = site.isCapital && site.weight > 0
            let smallStateCapital = site.isCapital && !important
            guard active || labels.canName(dot, smallStateCapital: smallStateCapital) else { return }
            let names = AtlasSiteLabels.labelCandidates(name: site.name, isCompactCanvas: isCompactCanvas)
            guard let fullName = names.first else { return }
            let ink = active ? Stock.vermilion : Stock.ink.opacity(site.isCapital ? 1 : 0.90)
            var variants: [(text: String, extent: CGSize)] = []
            var resolved: [GraphicsContext.ResolvedText] = []
            func measure(_ name: String, compactAttempt: Bool) {
                let points = AtlasSiteLabels.fontSize(viewport: size, active: active, important: important,
                                                     isCapital: site.isCapital, compactAttempt: compactAttempt)
                let text = context.resolve(Text(name).font(Theme.kai(points)).foregroundColor(ink))
                variants.append((name, text.measure(in: CGSize(width: CGFloat.greatestFiniteMagnitude, height: 128))))
                resolved.append(text)
            }
            measure(fullName, compactAttempt: false)
            for name in names { measure(name, compactAttempt: true) }
            guard let (chosenText, rect) = labels.placeWithFallback(at: dot, variants: variants, selected: active,
                                                                   smallStateCapital: smallStateCapital),
                  let index = variants.firstIndex(where: { $0.text == chosenText && $0.extent == rect.size }) else { return }
            paperSlip(rect, active: active, secondary: !site.isCapital)
            context.draw(resolved[index], in: rect)
        }

        // 1. 优先绘制当前点中的都城或据点铭牌
        if case .capital(let selCap) = selected, pins.indices.contains(selCap), viewport.contains(pins[selCap]) {
            placeLabel(art.capitals[selCap], at: pins[selCap], active: true)
        } else if case .anchor(let selAnc) = selected, art.anchors.indices.contains(selAnc) {
            let dot = screenPoint(art.anchors[selAnc].position)
            if viewport.contains(dot) {
                placeLabel(art.anchors[selAnc], at: dot, active: true)
            }
        }

        // 2. 其余都城铭牌优先占位，确保不被据点挤占
        for i in art.capitalOrder {
            if selected == .capital(i) { continue }
            let dot = pins[i]
            guard viewport.contains(dot) else { continue }
            placeLabel(art.capitals[i], at: dot)
        }

        // 3. 放大后按权重与避让绘制可见剧本据点铭牌
        if showAnchorsNow {
            for (i, dot) in visibleAnchors {
                if selected == .anchor(i) { continue }
                placeLabel(art.anchors[i], at: dot)
            }
        }

        // 留给山川海域的余白在所有城点及铭牌之后确定。拉近时优先局部河湖、山口和海峡。
        guard let features, reliefReadyFor == art.source else { return }
        let frame = AtlasSiteLabels.FeatureFrame(width: features.key.width, height: features.key.height, aspect: art.aspect)
        guard !visible.isNull else { return }
        var remaining = spacing.featureLimit
        func placeFeatures(_ entries: [RegionalFeatureLabels.Entry]) {
            for entry in entries {
                guard remaining > 0 else { break }
                guard camera.zoom >= CGFloat(entry.minScale) else { continue }
                let center = screenPoint(frame.point(x: CGFloat(entry.x), y: CGFloat(entry.y)))
                guard visible.contains(center) else { continue }
                let landform = entry.kind == .landform || entry.kind == .pass
                let points: CGFloat = (entry.isMacro ? 12 : 11) - (isCompactCanvas ? 1.5 : 0)
                let text = context.resolve(Text(entry.text).font(Theme.kai(points))
                    .foregroundColor(landform ? Stock.ink.opacity(0.88) : Stock.ink))
                let extent = text.measure(in: CGSize(width: max(512, size.width), height: 128))
                let rect = CGRect(x: center.x - extent.width / 2, y: center.y - extent.height / 2,
                                  width: extent.width, height: extent.height)
                guard visible.contains(rect), labels.reserveFeature(rect) else { continue }
                paperSlip(rect, active: false, secondary: true)
                context.draw(text, in: rect)
                remaining -= 1
            }
        }
        if camera.zoom >= 2 {
            placeFeatures(features.detail)
            placeFeatures(features.macro)
        } else {
            placeFeatures(features.macro)
            placeFeatures(features.detail)
        }
    }
}
