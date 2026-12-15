import SwiftUI
import LieguojiCore

/// Paths are built once on a worker. All CGMutablePaths stay local to build().
private struct AtlasDrawing: @unchecked Sendable {
    struct Level {
        let land, lakes, rivers: Path
    }
    struct Capital {
        let name, nation: String
        let position: CGPoint
        let onLand: Bool
    }
    let levels: [Level]
    let frame: Path
    let aspect: CGFloat
    let capitals: [Capital]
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
            return [("濑户内海", 133.45, 34.28, 7), ("琵琶湖", 136.06, 35.26, 14),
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
        let pins = scenario.nations.compactMap { nation -> Capital? in
            let lon = nation.capitalLon, lat = nation.capitalLat
            guard let dot = point(lon, lat) else { return nil }
            return Capital(name: nation.capitalName, nation: nation.name, position: dot,
                           onLand: map.surface(lon: lon, lat: lat) == .land)
        }
        let places = landmarks(in: scenario.region).compactMap { item -> Place? in
            guard let dot = point(item.1, item.2) else { return nil }
            return Place(name: item.0, position: dot, zoom: item.3)
        }
        return Self(levels: levels, frame: Path(outline), aspect: CGFloat(p.aspect), capitals: pins, places: places)
    }
}

/// 地理细图与势力缩略图共用的投影空间视角快照（坐标位于 `RegionalProjection` 归一化平面：`x ∈ [0, aspect]`、`y ∈ [0, 1]`）。
struct RegionalAtlasCameraFocus: Equatable, Sendable {
    /// 当前视口正中央对应的投影坐标 `(qx, qy)`。
    var point: CGPoint
    /// 投影纵轴 `1.0` 单位当前占用的屏幕点数（`scale`）。
    var pixelsPerUnit: CGFloat
    /// 区域投影长宽比（`width / height`）。
    var aspect: CGFloat
    /// 外部视图主动回写焦点时递增的令牌，避免被动上报形成循环更新。
    var syncToken: UInt64 = 0
}

struct RegionalAtlasView: View {
    let scenario: HistoricalScenario
    let onUnavailable: @MainActor () -> Void
    private var externalFocus: Binding<RegionalAtlasCameraFocus?>?
    @State private var drawing: AtlasDrawing?
    @State private var camera = Camera()
    @State private var start: Camera?
    @State private var selected: Int?
    @State private var pinching = false
    @State private var viewportSize: CGSize = .zero
    @State private var lastAppliedSyncToken: UInt64 = 0

    init(
        scenario: HistoricalScenario,
        focus: Binding<RegionalAtlasCameraFocus?>? = nil,
        onUnavailable: @escaping @MainActor () -> Void
    ) {
        self.scenario = scenario
        self.externalFocus = focus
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
        ZStack {
            Theme.wash
            if let drawing {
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
        .onChange(of: externalFocus?.wrappedValue?.syncToken) { _, _ in
            applyPendingExternalFocusIfNeeded()
        }
        .task(id: scenario.id) {
            drawing = nil
            camera = Camera()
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
            } else {
                onUnavailable()
            }
        }
    }

    private func handleViewportReady(_ size: CGSize, art: AtlasDrawing) {
        guard size.width > 1, size.height > 1 else { return }
        viewportSize = size
        if let ext = externalFocus?.wrappedValue,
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
        if let ext = externalFocus?.wrappedValue,
           ext.syncToken > 0,
           ext.syncToken != lastAppliedSyncToken {
            applyExternalFocus(ext, art: art, size: size)
        } else {
            publishFocus(art: art, size: size)
        }
    }

    private func applyPendingExternalFocusIfNeeded() {
        guard let ext = externalFocus?.wrappedValue,
              ext.syncToken > 0,
              ext.syncToken != lastAppliedSyncToken,
              let art = drawing,
              viewportSize.width > 1, viewportSize.height > 1 else { return }
        applyExternalFocus(ext, art: art, size: viewportSize)
    }

    private func applyExternalFocus(_ ext: RegionalAtlasCameraFocus, art: AtlasDrawing, size: CGSize) {
        lastAppliedSyncToken = ext.syncToken
        camera = Camera.focused(
            at: ext.point,
            pixelsPerUnit: ext.pixelsPerUnit,
            size: size,
            aspect: art.aspect
        )
        if let i = selected, art.capitals.indices.contains(i) {
            let dot = camera.locate(art.capitals[i].position, size, art.aspect)
            if !CGRect(origin: .zero, size: size).contains(dot) {
                selected = nil
            }
        }
        publishFocus(art: art, size: size, token: ext.syncToken)
    }

    private func publishFocus(art: AtlasDrawing, size: CGSize, token: UInt64? = nil) {
        guard let externalFocus, size.width > 1, size.height > 1 else { return }
        let preservedToken = token ?? externalFocus.wrappedValue?.syncToken ?? lastAppliedSyncToken
        let next = RegionalAtlasCameraFocus(
            point: camera.centerPoint(size, art.aspect),
            pixelsPerUnit: camera.scale(size, art.aspect),
            aspect: art.aspect,
            syncToken: preservedToken
        )
        if externalFocus.wrappedValue != next {
            externalFocus.wrappedValue = next
        }
    }

    private func map(_ art: AtlasDrawing, size: CGSize) -> some View {
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let compact = size.width < 390
        let zoom = MagnifyGesture()
            .onChanged { value in
                if !pinching { start = camera; pinching = true }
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
                if start == nil { start = camera }
                var next = start ?? camera
                next.offset.width += value.translation.width
                next.offset.height += value.translation.height
                camera = next.confined(size, art.aspect)
                publishFocus(art: art, size: size)
            }
            .onEnded { _ in
                if !pinching { start = nil }
                publishFocus(art: art, size: size)
            }
        let atlasID = scenario.id
        return Canvas(rendersAsynchronously: !ShotTour.on) { context, viewport in
            draw(&context, art, size: viewport)
            if ShotTour.on, viewport.width > 200, viewport.height > 140, !art.capitals.isEmpty {
                Task { @MainActor in ShotTour.drawnAtlasID = atlasID }
            }
        }
        .contentShape(Rectangle())
        .gesture(zoom.simultaneously(with: drag))
        .onTapGesture(count: 2, coordinateSpace: .local) { pt in
            camera = camera.zoom > 1.1 ? Camera() : camera.zoomed(3, at: pt, size: size, aspect: art.aspect)
            publishFocus(art: art, size: size)
        }
        .onTapGesture(count: 1, coordinateSpace: .local) { pt in
            var best: CGFloat = 22
            selected = nil
            for (i, pin) in art.capitals.enumerated() {
                let dot = camera.locate(pin.position, size, art.aspect)
                let distance = hypot(dot.x - pt.x, dot.y - pt.y)
                if distance < best { best = distance; selected = i }
            }
        }
        .overlay(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 2) {
                if let i = selected, art.capitals.indices.contains(i) {
                    let pin = art.capitals[i]
                    Text(pin.name + " · " + pin.nation).font(Theme.serif(15)).lineLimit(1)
                    if !pin.onLand { Text("近岸城址待考").font(Theme.caption).foregroundStyle(Theme.seal) }
                } else {
                    Text(scenario.region.title + " · 现代岸线").font(Theme.caption).lineLimit(1)
                }
            }
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(Theme.paperLight.opacity(0.94), in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous))
            .padding(10)
            .allowsHitTesting(false)
        }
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
                            return .normal(pin.name + " · " + pin.nation, selected: i == selected) {
                                selected = i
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
                .overlay(Capsule().stroke(Theme.hairline, lineWidth: 0.7))
            }
            .padding(10)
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
        land.stroke(level.land, with: .color(river.opacity(0.68)), lineWidth: 0.65 / scale)
        land.fill(level.lakes, with: .color(sea), style: rule)
        land.stroke(level.lakes, with: .color(river.opacity(0.75)), lineWidth: 0.7 / scale)
        land.stroke(level.rivers, with: .color(river.opacity(0.86)), lineWidth: 0.85 / scale)
        land.stroke(art.frame, with: .color(Theme.hairline), lineWidth: 0.8 / scale)

        let viewport = CGRect(origin: .zero, size: size)
        let compact = size.width < 390
        let topBannerHeight: CGFloat = {
            if let i = selected, art.capitals.indices.contains(i), !art.capitals[i].onLand {
                return 62
            }
            return 48
        }()
        let bottomTrailingWidth: CGFloat = compact ? 204 : 216
        var occupied = [CGRect(x: 0, y: 0, width: min(230, size.width), height: topBannerHeight),
                        CGRect(x: 0, y: size.height - 64, width: compact ? 92 : 98, height: 64),
                        CGRect(x: max(0, size.width - bottomTrailingWidth), y: size.height - 64, width: bottomTrailingWidth, height: 64)]
        let pins = art.capitals.map { camera.locate($0.position, size, art.aspect) }
        for (i, dot) in pins.enumerated() where viewport.contains(dot) {
            let box = CGRect(x: dot.x - 3.5, y: dot.y - 3.5, width: 7, height: 7)
            occupied.append(box)
            let pin = Path(ellipseIn: box)
            context.fill(pin, with: .color(Theme.paperLight))
            context.stroke(pin, with: .color(Theme.seal), lineWidth: 1.3)
            if art.capitals[i].onLand {
                context.fill(Path(ellipseIn: box.insetBy(dx: 1.4, dy: 1.4)), with: .color(Theme.seal))
            }
            if i == selected {
                context.stroke(Path(ellipseIn: box.insetBy(dx: -4, dy: -4)), with: .color(Theme.seal), lineWidth: 1.6)
            }
        }
        var labelOrder = Array(pins.indices)
        if let sel = selected, labelOrder.indices.contains(sel) {
            labelOrder.remove(at: sel)
            labelOrder.insert(sel, at: 0)
        }
        for i in labelOrder {
            let dot = pins[i]
            guard viewport.contains(dot) else { continue }
            let text = context.resolve(Text(art.capitals[i].name).font(Theme.caption).foregroundColor(Theme.ink))
            let extent = text.measure(in: CGSize(width: 180, height: 26))
            let candidates: [CGRect] = [
                CGRect(x: dot.x + 6, y: dot.y - extent.height / 2, width: extent.width, height: extent.height),
                CGRect(x: dot.x - extent.width - 6, y: dot.y - extent.height / 2, width: extent.width, height: extent.height),
                CGRect(x: dot.x - extent.width / 2, y: dot.y - extent.height - 6, width: extent.width, height: extent.height),
                CGRect(x: dot.x - extent.width / 2, y: dot.y + 6, width: extent.width, height: extent.height)
            ]
            for rect in candidates {
                let pad = rect.insetBy(dx: -2, dy: -1)
                guard viewport.contains(pad), !occupied.contains(where: { $0.intersects(pad) }) else { continue }
                context.fill(Path(roundedRect: pad, cornerRadius: 3), with: .color(Theme.paperLight.opacity(0.88)))
                context.draw(text, in: rect)
                occupied.append(pad)
                break
            }
        }
    }
}
