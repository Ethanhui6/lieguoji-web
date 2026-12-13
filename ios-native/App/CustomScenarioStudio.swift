import SwiftUI
import UIKit
import LieguojiCore

// MARK: - 1. 生成世界高清封面烘焙器（黄金陆地构图 · 绝不全海）

enum CustomScenarioCoverRenderer {
    /// 将刚生成的完整 `WorldMap`（真实地形、列国配色、海岸线、河流与书法国名）
    /// 智能裁剪至覆盖主要陆地的黄金 16:9 画面，离线渲染为高清封面图 `UIImage`。
    static func render(world: WorldMap, owners: [Int]? = nil, size: CGSize = CGSize(width: 1120, height: 630)) -> UIImage? {
        let w = CGFloat(max(1, world.width))
        let h = CGFloat(max(1, world.height))
        let cellCount = world.cellCount
        guard cellCount > 0, world.offsets.count == cellCount + 1 else { return nil }

        // 1. 统计所有陆地单元包围盒，计算最美 16:9 黄金取景框（彻底避免全海封面）
        var minX = CGFloat.greatestFiniteMagnitude
        var maxX = -CGFloat.greatestFiniteMagnitude
        var minY = CGFloat.greatestFiniteMagnitude
        var maxY = -CGFloat.greatestFiniteMagnitude
        var landCells = 0
        for c in 0..<cellCount where world.isLand(c) {
            let sx = CGFloat(world.sites[c * 2])
            let sy = CGFloat(world.sites[c * 2 + 1])
            if sx < minX { minX = sx }
            if sx > maxX { maxX = sx }
            if sy < minY { minY = sy }
            if sy > maxY { maxY = sy }
            landCells += 1
        }
        let targetAspect = size.width / max(1, size.height)
        let cropRect: CGRect
        if landCells > 20 && maxX > minX && maxY > minY {
            let padX = max(w * 0.04, (maxX - minX) * 0.08)
            let padY = max(h * 0.04, (maxY - minY) * 0.08)
            var rx0 = max(0, minX - padX)
            var rx1 = min(w, maxX + padX)
            var ry0 = max(0, minY - padY)
            var ry1 = min(h, maxY + padY)
            var rw = max(1, rx1 - rx0)
            var rh = max(1, ry1 - ry0)
            let curAspect = rw / rh
            if curAspect < targetAspect {
                let wantW = min(w, rh * targetAspect)
                let cx = (rx0 + rx1) * 0.5
                rx0 = max(0, min(w - wantW, cx - wantW * 0.5))
                rw = wantW
            } else if curAspect > targetAspect {
                let wantH = min(h, rw / targetAspect)
                let cy = (ry0 + ry1) * 0.5
                ry0 = max(0, min(h - wantH, cy - wantH * 0.5))
                rh = wantH
            }
            cropRect = CGRect(x: rx0, y: ry0, width: rw, height: rh)
        } else {
            cropRect = CGRect(x: 0, y: 0, width: w, height: h)
        }

        let sx = size.width / max(1, cropRect.width)
        let sy = size.height / max(1, cropRect.height)

        @inline(__always)
        func pt(_ x: Float, _ y: Float) -> CGPoint {
            CGPoint(x: (CGFloat(x) - cropRect.minX) * sx, y: (CGFloat(y) - cropRect.minY) * sy)
        }

        // 预解析列国颜色表
        let nationColors: [(r: CGFloat, g: CGFloat, b: CGFloat)] = world.meta.nations.map { n in
            let rgb = RGB(css: n.color) ?? RGB(0.68, 0.54, 0.42)
            return (CGFloat(rgb.r), CGFloat(rgb.g), CGFloat(rgb.b))
        }
        let provOwners: [Int] = {
            if let owners, owners.count == world.meta.provinces.count { return owners }
            return world.meta.provinces.map(\.nation)
        }()

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: size, format: format)

        return renderer.image { ctx in
            let cg = ctx.cgContext

            // 2. 暖宣古海渐变底色
            let ocean = MapPalette.ocean("warmPaper")
            let deepCol = Theme.uiColor(ocean.deep)
            let shallowCol = Theme.uiColor(ocean.shallow)
            if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [shallowCol.cgColor, deepCol.cgColor] as CFArray, locations: [0, 1]) {
                cg.drawRadialGradient(
                    grad,
                    startCenter: CGPoint(x: size.width * 0.5, y: size.height * 0.48),
                    startRadius: 20,
                    endCenter: CGPoint(x: size.width * 0.5, y: size.height * 0.5),
                    endRadius: max(size.width, size.height) * 0.72,
                    options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
                )
            } else {
                cg.setFillColor(deepCol.cgColor)
                cg.fill(CGRect(origin: .zero, size: size))
            }

            // 3. 渲染全部陆地多边形（高程暖灰底 × 国家设色混合）
            for c in 0..<cellCount where world.isLand(c) {
                let s0 = Int(world.offsets[c])
                let s1 = Int(world.offsets[c + 1])
                guard s1 - s0 >= 3 else { continue }
                let elev = CGFloat(max(0, min(100, Int(world.elevation[c]) - Int(WorldMap.seaLevel)))) / 80.0
                let shade = 0.94 - elev * 0.24
                let pIdx = Int(world.province[c])
                let nIdx = (pIdx >= 0 && pIdx < provOwners.count) ? provOwners[pIdx] : -1

                let fillR: CGFloat
                let fillG: CGFloat
                let fillB: CGFloat
                if nIdx >= 0 && nIdx < nationColors.count {
                    let nc = nationColors[nIdx]
                    fillR = min(1, max(0, (nc.r * 0.74 + 0.94 * 0.26) * shade))
                    fillG = min(1, max(0, (nc.g * 0.74 + 0.90 * 0.26) * shade))
                    fillB = min(1, max(0, (nc.b * 0.74 + 0.82 * 0.26) * shade))
                } else {
                    fillR = 0.88 * shade
                    fillG = 0.84 * shade
                    fillB = 0.75 * shade
                }

                cg.beginPath()
                let p0 = pt(world.vertices[s0 * 2], world.vertices[s0 * 2 + 1])
                cg.move(to: p0)
                for k in (s0 + 1)..<s1 {
                    cg.addLine(to: pt(world.vertices[k * 2], world.vertices[k * 2 + 1]))
                }
                cg.closePath()
                cg.setFillColor(red: fillR, green: fillG, blue: fillB, alpha: 1.0)
                cg.fillPath()
            }

            // 4. 渲染水系河流
            if world.rivers.count >= 6 {
                cg.setFillColor(red: CGFloat(ocean.shallow.r) * 0.86, green: CGFloat(ocean.shallow.g) * 0.88, blue: CGFloat(ocean.shallow.b) * 0.92, alpha: 0.78)
                var i = 0
                let limit = world.rivers.count - 5
                while i < limit {
                    cg.beginPath()
                    cg.move(to: pt(world.rivers[i], world.rivers[i + 1]))
                    cg.addLine(to: pt(world.rivers[i + 2], world.rivers[i + 3]))
                    cg.addLine(to: pt(world.rivers[i + 4], world.rivers[i + 5]))
                    cg.closePath()
                    cg.fillPath()
                    i += 6
                }
            }

            // 5. 渲染国界墨线
            cg.setStrokeColor(red: 0.141, green: 0.114, blue: 0.090, alpha: 0.56)
            cg.setLineWidth(1.35)
            cg.setLineCap(.round)
            cg.beginPath()
            for e in world.edges {
                let a = Int(e.a), b = Int(e.b)
                guard a >= 0, b >= 0, a < cellCount, b < cellCount else { continue }
                guard world.isLand(a) && world.isLand(b) else { continue }
                let pa = Int(world.province[a]), pb = Int(world.province[b])
                let na = (pa >= 0 && pa < provOwners.count) ? provOwners[pa] : -1
                let nb = (pb >= 0 && pb < provOwners.count) ? provOwners[pb] : -1
                if na != nb {
                    cg.move(to: pt(e.x1, e.y1))
                    cg.addLine(to: pt(e.x2, e.y2))
                }
            }
            cg.strokePath()

            // 6. 渲染海岸线淡墨收边
            if world.coast.count >= 4 {
                cg.setStrokeColor(red: 0.141, green: 0.114, blue: 0.090, alpha: 0.42)
                cg.setLineWidth(1.0)
                cg.beginPath()
                var i = 0
                let limit = world.coast.count - 3
                while i < limit {
                    cg.move(to: pt(world.coast[i], world.coast[i + 1]))
                    cg.addLine(to: pt(world.coast[i + 2], world.coast[i + 3]))
                    i += 4
                }
                cg.strokePath()
            }

            // 7. 渲染主要大国书法国名（避免过密叠字，按领土规模降序取前 12 强）
            var provByNation = [Int: [(x: CGFloat, y: CGFloat)]]()
            for (idx, p) in world.meta.provinces.enumerated() {
                let owner = idx < provOwners.count ? provOwners[idx] : p.nation
                guard owner >= 0 && owner < world.meta.nations.count else { continue }
                let sp = pt(p.x, p.y)
                if sp.x >= 36 && sp.x <= size.width - 36 && sp.y >= 28 && sp.y <= size.height - 28 {
                    provByNation[owner, default: []].append((sp.x, sp.y))
                }
            }
            let topNations = provByNation.sorted { a, b in
                if a.value.count != b.value.count { return a.value.count > b.value.count }
                return a.key < b.key
            }.prefix(12)

            var placedRects = [CGRect]()
            let paperOutline = Theme.paperOutlineUIColor
            let inkFill = Theme.inkUIColor
            for (ni, pts) in topNations where !pts.isEmpty {
                let cx = pts.reduce(0) { $0 + $1.x } / CGFloat(pts.count)
                let cy = pts.reduce(0) { $0 + $1.y } / CGFloat(pts.count)
                let label = MapLayers.stateLabel(world.meta.nations[ni].name, full: false)
                guard !label.isEmpty else { continue }
                let fontSize = min(24, max(14, 13 + sqrt(CGFloat(pts.count)) * 1.9))
                let font = UIFont(name: Theme.fontName, size: fontSize) ?? UIFont.boldSystemFont(ofSize: fontSize)
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: font,
                    .foregroundColor: inkFill,
                    .strokeColor: paperOutline,
                    .strokeWidth: -3.2,
                ]
                let ns = label as NSString
                let sz = ns.size(withAttributes: attrs)
                let rect = CGRect(x: cx - sz.width * 0.5, y: cy - sz.height * 0.5, width: sz.width, height: sz.height)
                if placedRects.contains(where: { $0.insetBy(dx: -8, dy: -6).intersects(rect) }) { continue }
                placedRects.append(rect)
                ns.draw(in: rect, withAttributes: attrs)
            }
        }
    }

    /// 评估 `WorldMap` 的全局与中央视口陆地覆盖率，用于标题页黄金山河取景筛选（绝不全海）。
    static func landscapeScore(of world: WorldMap) -> (landRatio: Double, centerLandRatio: Double, focusPoint: (x: Double, y: Double)) {
        let total = max(1, world.cellCount)
        let w = Double(max(1, world.width))
        let h = Double(max(1, world.height))
        var land = 0
        var centerTotal = 0
        var centerLand = 0
        var sumX = 0.0
        var sumY = 0.0
        for c in 0..<world.cellCount {
            let sx = Double(world.sites[c * 2])
            let sy = Double(world.sites[c * 2 + 1])
            let inCenter = sx >= w * 0.16 && sx <= w * 0.84 && sy >= h * 0.16 && sy <= h * 0.84
            if inCenter { centerTotal += 1 }
            if world.isLand(c) {
                land += 1
                if inCenter { centerLand += 1 }
                sumX += sx
                sumY += sy
            }
        }
        let ratio = Double(land) / Double(total)
        let centerRatio = Double(centerLand) / Double(max(1, centerTotal))
        let fx = land > 0 ? sumX / Double(land) : w * 0.5
        let fy = land > 0 ? sumY / Double(land) : h * 0.5
        return (ratio, centerRatio, (fx, fy))
    }

    /// 从当前正在推演或刚建好的 `WorldMap` 与 `GameState` 一键生成可编辑的自定义副本 `HistoricalScenario` 并保存高清封面。
    @MainActor
    static func captureAsCustomScenario(
        world: WorldMap,
        owners: [Int]?,
        title: String,
        subtitle: String,
        year: Int = 1,
        eraName: String = "自定纪元",
        heights: [UInt8]? = nil,
        customProvinceCells: [Int]? = nil,
        existingId: String? = nil
    ) -> HistoricalScenario {
        let scenarioId = existingId ?? "custom_world_\(Int(Date().timeIntervalSince1970))"
        let cover = render(world: world, owners: owners)
        let coverFile = cover.flatMap { LocalWorkshopStore.saveCoverImage($0, for: scenarioId) }

        let provOwners: [Int] = {
            if let owners, owners.count == world.meta.provinces.count { return owners }
            return world.meta.provinces.map(\.nation)
        }()
        let mapW = max(1.0, Double(world.width))
        let mapH = max(1.0, Double(world.height))

        var nationSpecs = [HistoricalNationSpec]()
        var factionNotes = [String: String]()
        for (ni, n) in world.meta.nations.enumerated() {
            let ownedProvs = world.meta.provinces.enumerated().filter { $0.offset < provOwners.count && provOwners[$0.offset] == ni }
            guard !ownedProvs.isEmpty else { continue }
            let capCity = world.meta.cities.indices.contains(n.capital) ? world.meta.cities[n.capital] : nil
            let capProv = capCity.flatMap { world.meta.provinces.indices.contains($0.province) ? world.meta.provinces[$0.province] : nil } ?? ownedProvs[0].element
            let capLon = (Double(capProv.x) / mapW) * 360.0 - 180.0
            let capLat = 80.0 - (Double(capProv.y) / mapH) * 160.0
            let anchors: [HistoricalAnchor] = ownedProvs.prefix(12).map { _, p in
                HistoricalAnchor(
                    lon: (Double(p.x) / mapW) * 360.0 - 180.0,
                    lat: 80.0 - (Double(p.y) / mapH) * 160.0,
                    provinceName: p.name,
                    weight: 1.0
                )
            }
            let short = MapLayers.stateLabel(n.name, full: false)
            let nid = "custom_n_\(ni)"
            nationSpecs.append(HistoricalNationSpec(
                id: nid,
                name: n.name,
                shortName: short.isEmpty ? n.name : short,
                color: n.color,
                culture: n.culture.isEmpty ? "chinese" : n.culture,
                religion: n.religion.isEmpty ? "confucian" : n.religion,
                polity: n.polity.isEmpty ? "Kingdom" : n.polity,
                style: "absolute",
                capitalLon: capLon,
                capitalLat: capLat,
                capitalName: capCity?.name ?? capProv.name,
                anchors: anchors,
                rulerName: "开国之君",
                rulerTitle: "国主",
                rulerMilitary: 65,
                rulerAdmin: 65,
                rulerDiplo: 65,
                rulerCharisma: 65,
                rulerTraits: []
            ))
            factionNotes[nid] = "领有 \(ownedProvs.count) 州之地，定都\(capCity?.name ?? capProv.name)，可于副本编辑台自由撰写本国列传与战略定位。"
        }

        let cleanHeightsB64 = heights.map { HistoricalScenario.encodeHeights($0) }
        let sc = HistoricalScenario(
            id: scenarioId,
            title: title,
            subtitle: subtitle,
            region: .custom,
            year: year,
            eraName: eraName,
            description: "由玩家亲手缔造并生成山河版图的专属自定义副本（共 \(nationSpecs.count) 列国）。",
            author: OnlinePlatform.shared.user?.nickname ?? "我的自建副本",
            isOfficial: false,
            provinceCount: max(nationSpecs.count, world.meta.provinces.count),
            customHeightsBase64: cleanHeightsB64,
            customProvinceCells: customProvinceCells,
            nations: nationSpecs,
            tags: ["自建副本", "真实生成封面"],
            rebelMode: "historical",
            historicalRoute: "sandbox",
            eventControl: "decide",
            longPreface: "这是一卷由你亲手勘绘山河、生成列国版图并收录保存的专属历史副本。你可以随时进入本副本的文字编辑台，撰写详尽的天下大势、时代脉络与各国传记，再以此卷开启或重演山河兴衰。",
            strategicFocus: "\(nationSpecs.count) 国鼎立 · 自由演义 · 专属生成版图",
            customCoverFilename: coverFile,
            factionNotes: factionNotes
        )
        try? LocalWorkshopStore.save(sc)
        if let cover {
            HistoricalThumbnailCache.shared.store(cover, for: HistoricalThumbnailCache.cacheKey(for: sc), writeToDisk: true)
        }
        return sc
    }
}

// MARK: - 2. 自定义副本详情与全文字编辑台（CustomScenarioEditorSheet）

struct CustomScenarioEditorSheet: View {
    let scenario: HistoricalScenario
    let inputs: PreviewWorld.Inputs?
    let onSaved: (HistoricalScenario) -> Void
    let onPlay: (HistoricalScenario) -> Void
    var onEditTerrain: ((HistoricalScenario) -> Void)? = nil
    let onDismiss: () -> Void

    private enum EditorTab: String, CaseIterable, Hashable {
        case story = "卷首文字"
        case nations = "列国列传"
        case rules = "开局规则"
    }

    @State private var tab: EditorTab = .story
    @State private var title: String
    @State private var subtitle: String
    @State private var yearText: String
    @State private var eraName: String
    @State private var author: String
    @State private var strategicFocus: String
    @State private var descriptionText: String
    @State private var longPreface: String
    @State private var nations: [HistoricalNationSpec]
    @State private var factionNotes: [String: String]
    @State private var rebelMode: String
    @State private var historicalRoute: String
    @State private var coverImage: UIImage?
    @State private var rebuildingCover = false
    @State private var showFullCover = false
    @State private var toast: String? = nil

    init(
        scenario: HistoricalScenario,
        inputs: PreviewWorld.Inputs?,
        onSaved: @escaping (HistoricalScenario) -> Void,
        onPlay: @escaping (HistoricalScenario) -> Void,
        onEditTerrain: ((HistoricalScenario) -> Void)? = nil,
        onDismiss: @escaping () -> Void
    ) {
        self.scenario = scenario
        self.inputs = inputs
        self.onSaved = onSaved
        self.onPlay = onPlay
        self.onEditTerrain = onEditTerrain
        self.onDismiss = onDismiss
        _title = State(initialValue: scenario.title)
        _subtitle = State(initialValue: scenario.subtitle)
        _yearText = State(initialValue: String(scenario.year))
        _eraName = State(initialValue: scenario.eraName)
        _author = State(initialValue: scenario.author)
        _strategicFocus = State(initialValue: scenario.strategicFocus ?? "")
        _descriptionText = State(initialValue: scenario.description)
        _longPreface = State(initialValue: scenario.longPreface ?? scenario.description)
        _nations = State(initialValue: scenario.nations)
        _factionNotes = State(initialValue: scenario.factionNotes ?? [:])
        _rebelMode = State(initialValue: scenario.rebelMode ?? "historical")
        _historicalRoute = State(initialValue: scenario.historicalRoute ?? "sandbox")
        _coverImage = State(initialValue: LocalWorkshopStore.loadCoverImage(for: scenario) ?? HistoricalThumbnailCache.shared.image(for: HistoricalThumbnailCache.cacheKey(for: scenario)))
    }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(
                title: "自定义副本编辑台",
                subtitle: "编辑文字导读、列国列传与专属生成图封面",
                seal: "编"
            )
            .overlay(alignment: .topTrailing) {
                CardCloseButton(action: onDismiss)
                    .padding(.top, 10)
                    .padding(.trailing, 8)
            }

            AtlasSegmentBar(
                items: [
                    AtlasSegmentItem(value: EditorTab.story, title: "卷首文字", glyph: .chronicle),
                    AtlasSegmentItem(value: EditorTab.nations, title: "列国列传", glyph: .nation, badge: "\(nations.count)"),
                    AtlasSegmentItem(value: EditorTab.rules, title: "开局规则", glyph: .sliders),
                ],
                selection: $tab
            )
            .padding(.horizontal, Theme.Layout.pageInset)
            .padding(.top, 12)
            .padding(.bottom, 8)

            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Layout.stackGap) {
                    coverHeaderCard
                    Group {
                        switch tab {
                        case .story:
                            storyEditorSection
                        case .nations:
                            nationsEditorSection
                        case .rules:
                            rulesEditorSection
                        }
                    }
                    .atlasTabTransition(id: tab)
                }
                .padding(.horizontal, Theme.Layout.pageInset)
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
            .scrollIndicators(.hidden)

            // 底部行动坞
            VStack(spacing: 0) {
                EditorialDivider(inset: 0)
                HStack(spacing: 10) {
                    EditorialTactileButton(title: "保存修改", icon: .save, accent: true, fullWidth: true) {
                        guard let updated = persistChanges() else { return }
                        toast = "副本「\(updated.title)」文字与封面已保存"
                        GameFeel.shared.notify(.success)
                    }
                    EditorialTactileButton(title: "进入此副本", icon: .play, solid: true, fullWidth: true) {
                        guard let updated = persistChanges() else { return }
                        onPlay(updated)
                    }
                }
                .padding(.horizontal, Theme.Layout.pageInset)
                .padding(.vertical, 12)
                .background(Theme.paper)
            }
        }
        .paperToast($toast)
        .sheet(isPresented: $showFullCover) {
            HistoricalScenarioFullPreviewSheet(
                scenario: buildUpdatedScenario(),
                image: coverImage,
                onPlay: {
                    showFullCover = false
                    guard let updated = persistChanges() else { return }
                    onPlay(updated)
                }
            )
            .presentationDetents([.fraction(0.89)])
            .presentationCornerRadius(Theme.Control.cornerSheet)
            .presentationBackground { MemorialPaper() }
            .presentationDragIndicator(.hidden)
        }
    }

    private var coverHeaderCard: some View {
        FolioCard(accent: Theme.gold, padding: 12) {
            VStack(alignment: .leading, spacing: 10) {
                ZStack(alignment: .bottomLeading) {
                    Group {
                        if let img = coverImage {
                            Image(uiImage: img)
                                .resizable()
                                .interpolation(.high)
                                .aspectRatio(16.0 / 9.0, contentMode: .fill)
                        } else {
                            ZStack {
                                Theme.seaColor("warmPaper")
                                VStack(spacing: 6) {
                                    PhosphorIcon(glyph: .mountains, size: 22, weight: .light)
                                        .foregroundStyle(Theme.onAccent.opacity(0.85))
                                    Text("点击下方按钮生成专属山河封面")
                                        .font(Theme.caption)
                                        .foregroundStyle(Theme.onAccent)
                                }
                            }
                            .aspectRatio(16.0 / 9.0, contentMode: .fit)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous)
                            .strokeBorder(Theme.goldRim.opacity(0.55), lineWidth: 0.85)
                    )
                    .onTapGesture {
                        if coverImage != nil { showFullCover = true }
                    }

                    HStack(spacing: 6) {
                        Text(title.isEmpty ? "未命名副本" : title)
                            .font(Theme.serif(14.5))
                            .foregroundStyle(Theme.onAccent)
                            .lineLimit(1)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(GiltTokens.Palette.mapScrim.opacity(0.82), in: Capsule())
                        Spacer()
                        if rebuildingCover {
                            Text("重绘封面中…")
                                .font(Theme.caption)
                                .foregroundStyle(Theme.onSemanticFill)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(Theme.seal.opacity(0.88), in: Capsule())
                        }
                    }
                    .padding(10)
                }

                HStack(spacing: 8) {
                    EditorialTactileButton(title: "重绘地图封面", icon: .refresh, compact: true, fullWidth: true) {
                        rebuildCoverFromScenario()
                    }
                    if let onEditTerrain {
                        EditorialTactileButton(title: "改绘山河版图", icon: .brush, compact: true, fullWidth: true) {
                            guard let updated = persistChanges() else { return }
                            onEditTerrain(updated)
                        }
                    }
                }
            }
        }
    }

    private var storyEditorSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            AtlasSectionHeader(title: "卷首基本设定", glyph: .edit)
            FolioCard(padding: 14) {
                VStack(alignment: .leading, spacing: 12) {
                    fieldRow("副本标题") {
                        TextField("", text: $title, prompt: Text("例如：大胤中兴 · 南北争雄").foregroundColor(Theme.inkSoft))
                            .paperField()
                    }
                    fieldRow("副标题（一句话点题）") {
                        TextField("", text: $subtitle, prompt: Text("山河重整，群雄并起").foregroundColor(Theme.inkSoft))
                            .paperField()
                    }
                    HStack(spacing: 10) {
                        fieldRow("开局年份") {
                            TextField("", text: $yearText, prompt: Text("如 1368 或 -206").foregroundColor(Theme.inkSoft))
                                .keyboardType(.numbersAndPunctuation)
                                .paperField()
                        }
                        fieldRow("纪元 / 时代名") {
                            TextField("", text: $eraName, prompt: Text("自定纪元").foregroundColor(Theme.inkSoft))
                                .paperField()
                        }
                    }
                    fieldRow("作者署名") {
                        TextField("", text: $author, prompt: Text("撰写您的名号").foregroundColor(Theme.inkSoft))
                            .paperField()
                    }
                }
            }

            AtlasSectionHeader(title: "剧本详览与背景长卷", glyph: .chronicle)
            FolioCard(padding: 14) {
                VStack(alignment: .leading, spacing: 12) {
                    fieldRow("战略焦点 / 副本脉络") {
                        TextField("", text: $strategicFocus, prompt: Text("如：中原决战 · 海权争霸 · 联纵破局").foregroundColor(Theme.inkSoft))
                            .paperField()
                    }
                    fieldRow("列表卡片简介") {
                        TextField("", text: $descriptionText, prompt: Text("在剧本列表中呈现的简短介绍……").foregroundColor(Theme.inkSoft), axis: .vertical)
                            .lineLimit(2...5)
                            .font(Theme.body)
                            .foregroundStyle(Theme.ink)
                            .tint(Theme.tealInk)
                            .padding(12)
                            .background(Theme.paper.opacity(0.65), in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous).strokeBorder(Theme.folioBorder, lineWidth: 0.75))
                    }
                    fieldRow("入局卷首长篇史话（进入副本时展示）") {
                        TextField("", text: $longPreface, prompt: Text("在这里尽情书写本副本的世界观、历史渊源、主要矛盾与开局看点……").foregroundColor(Theme.inkSoft), axis: .vertical)
                            .lineLimit(5...12)
                            .font(Theme.body)
                            .foregroundStyle(Theme.ink)
                            .tint(Theme.tealInk)
                            .padding(12)
                            .background(Theme.paper.opacity(0.65), in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous).strokeBorder(Theme.folioBorder, lineWidth: 0.75))
                    }
                }
            }
        }
    }

    private var nationsEditorSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            AtlasSectionHeader(title: "自定义列国文字设定", glyph: .nation, trailing: "共 \(nations.count) 国")
            if nations.isEmpty {
                FolioCard {
                    Text("此副本尚未划定列国，可点击上方「改绘山河版图」先分封列国。")
                        .font(Theme.body)
                        .foregroundStyle(Theme.ink2)
                }
            } else {
                ForEach(nations.indices, id: \.self) { idx in
                    let n = nations[idx]
                    FolioCard(accent: Names.color(n.color), padding: 14) {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 8) {
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .fill(Names.color(n.color))
                                    .frame(width: 12, height: 12)
                                Text(n.name)
                                    .font(Theme.serif(16))
                                    .foregroundStyle(Theme.ink)
                                Spacer()
                                Text(Names.culture[n.culture] ?? n.culture)
                                    .font(Theme.caption)
                                    .foregroundStyle(Theme.ink2)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Theme.wash.opacity(0.72), in: Capsule())
                            }
                            HStack(spacing: 8) {
                                fieldRow("国号") {
                                    TextField("", text: Binding(
                                        get: { nations[idx].name },
                                        set: { nations[idx].name = $0; nations[idx].shortName = MapLayers.stateLabel($0, full: false) }
                                    ))
                                    .paperField()
                                }
                                fieldRow("都城") {
                                    TextField("", text: Binding(
                                        get: { nations[idx].capitalName },
                                        set: { nations[idx].capitalName = $0 }
                                    ))
                                    .paperField()
                                }
                            }
                            HStack(spacing: 8) {
                                fieldRow("开国领袖") {
                                    TextField("", text: Binding(
                                        get: { nations[idx].rulerName },
                                        set: { nations[idx].rulerName = $0 }
                                    ))
                                    .paperField()
                                }
                                fieldRow("尊号 / 职衔") {
                                    TextField("", text: Binding(
                                        get: { nations[idx].rulerTitle },
                                        set: { nations[idx].rulerTitle = $0 }
                                    ))
                                    .paperField()
                                }
                            }
                            fieldRow("势力传记与玩法提示") {
                                TextField(
                                    "",
                                    text: Binding(
                                        get: { factionNotes[n.id] ?? "" },
                                        set: { factionNotes[n.id] = $0 }
                                    ),
                                    prompt: Text("描述该国优势、外交宿敌或推荐破局路线……").foregroundColor(Theme.inkSoft),
                                    axis: .vertical
                                )
                                .lineLimit(2...4)
                                .font(Theme.caption)
                                .foregroundStyle(Theme.ink)
                                .tint(Theme.tealInk)
                                .padding(10)
                                .background(Theme.paper.opacity(0.65), in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous).strokeBorder(Theme.folioBorder, lineWidth: 0.75))
                            }
                        }
                    }
                }
            }
        }
    }

    private var rulesEditorSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            AtlasSectionHeader(title: "推演演义偏好", glyph: .sliders)
            FolioCard(padding: 14) {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("推演路线").font(Theme.label).foregroundStyle(Theme.ink2)
                        ChipPicker(
                            items: [("sandbox", "自由演义"), ("historical", "严格史实")],
                            selection: $historicalRoute,
                            style: .pill
                        )
                    }
                    EditorialDivider()
                    VStack(alignment: .leading, spacing: 6) {
                        Text("叛乱节奏").font(Theme.label).foregroundStyle(Theme.ink2)
                        ChipPicker(
                            items: [("off", "关闭叛乱"), ("historical", "拟真克制"), ("classic", "乱世群雄")],
                            selection: $rebelMode,
                            style: .pill
                        )
                    }
                }
            }
        }
    }

    private func fieldRow<C: View>(_ label: String, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label)
                .font(Theme.caption)
                .foregroundStyle(Theme.ink2)
            content()
        }
    }

    private func buildUpdatedScenario() -> HistoricalScenario {
        var next = scenario
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        next.title = cleanTitle.isEmpty ? scenario.title : cleanTitle
        next.subtitle = subtitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if let y = Int(yearText.trimmingCharacters(in: .whitespacesAndNewlines)) {
            next.year = y
        }
        next.eraName = eraName.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanAuthor = author.trimmingCharacters(in: .whitespacesAndNewlines)
        next.author = cleanAuthor.isEmpty ? "我的自建副本" : cleanAuthor
        let cleanFocus = strategicFocus.trimmingCharacters(in: .whitespacesAndNewlines)
        next.strategicFocus = cleanFocus.isEmpty ? nil : cleanFocus
        let cleanDesc = descriptionText.trimmingCharacters(in: .whitespacesAndNewlines)
        next.description = cleanDesc
        let cleanLong = longPreface.trimmingCharacters(in: .whitespacesAndNewlines)
        next.longPreface = cleanLong.isEmpty ? nil : cleanLong
        next.nations = nations
        let cleanedNotes = factionNotes.mapValues { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.value.isEmpty }
        next.factionNotes = cleanedNotes.isEmpty ? nil : cleanedNotes
        next.rebelMode = rebelMode
        next.historicalRoute = historicalRoute
        return next
    }

    @discardableResult
    private func persistChanges() -> HistoricalScenario? {
        var updated = buildUpdatedScenario()
        if let coverImage, let fname = LocalWorkshopStore.saveCoverImage(coverImage, for: updated.id) {
            updated.customCoverFilename = fname
            HistoricalThumbnailCache.shared.store(coverImage, for: HistoricalThumbnailCache.cacheKey(for: updated), writeToDisk: true)
        }
        do {
            try LocalWorkshopStore.save(updated)
        } catch {
            toast = "副本未能写入，当前编辑仍保留。请检查可用空间后重试。"
            return nil
        }
        onSaved(updated)
        return updated
    }

    private func rebuildCoverFromScenario() {
        guard !rebuildingCover, let inputs else { return }
        rebuildingCover = true
        let sc = buildUpdatedScenario()
        Task {
            let rendered = await Task.detached(priority: .userInitiated) {
                HistoricalThumbnailCache.renderScenario(sc, inputs: inputs)
            }.value
            await MainActor.run {
                rebuildingCover = false
                if let rendered {
                    coverImage = rendered
                    _ = LocalWorkshopStore.saveCoverImage(rendered, for: sc.id)
                    HistoricalThumbnailCache.shared.store(rendered, for: HistoricalThumbnailCache.cacheKey(for: sc), writeToDisk: true)
                    toast = "已按当前设定重绘高清舆图封面"
                    GameFeel.shared.notify(.success)
                } else {
                    toast = "未能生成封面，请稍后重试"
                }
            }
        }
    }
}

// MARK: - 3. 全站统一游戏设置中心（UnifiedSettingsSheet · 局外与局内 100% 秩序一致）

struct UnifiedSettingsSheet: View {
    @ObservedObject var model: GameModel
    @ObservedObject var controller: MapController
    var inGame: Bool = false
    var openEdicts: (() -> Void)? = nil
    var say: (String) -> Void = { _ in }

    enum SettingsTab: String, CaseIterable, Hashable {
        case visual = "画卷"
        case rules = "推演"
        case feel = "操作"
        case system = "系统"
    }

    @State private var tab: SettingsTab = .visual
    @State private var showStorageManagement = false
    @AppStorage("quick.radialFirst") private var radialWheelFirst: Bool = true
    @AppStorage("launch.autoEnterWhenReady") private var autoEnterWhenReady: Bool = false

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(
                title: inGame ? "推演与画卷设置" : "游戏设置",
                subtitle: "画卷表现 · 推演规则 · 操作手感 · 算力系统",
                seal: "设"
            )

            AtlasSegmentBar(
                items: [
                    AtlasSegmentItem(value: SettingsTab.visual, title: "画卷", glyph: .views),
                    AtlasSegmentItem(value: SettingsTab.rules, title: "推演", glyph: .magicWand),
                    AtlasSegmentItem(value: SettingsTab.feel, title: "操作", glyph: .command),
                    AtlasSegmentItem(value: SettingsTab.system, title: "系统", glyph: .computer),
                ],
                selection: $tab
            )
            .padding(.horizontal, Theme.Layout.pageInset)
            .padding(.top, 12)
            .padding(.bottom, 8)

            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Layout.stackGap) {
                    Group {
                        switch tab {
                        case .visual:
                            visualTab
                        case .rules:
                            rulesTab
                        case .feel:
                            feelTab
                        case .system:
                            systemTab
                        }
                    }
                    .atlasTabTransition(id: tab)
                }
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
            .scrollIndicators(.hidden)
        }
        .modifier(SheetAppearance())
    }

    private var visualTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            MapDisplaySettings(controller: controller)
            SectionLabel("性能与帧率")
            Group2 {
                FrameSettings(controller: controller)
            }
            .padding(.horizontal, Theme.Layout.pageInset)
        }
    }

    private var rulesTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            WarRuleSettings(model: inGame ? model : nil)
            if let openEdicts {
                Group2 {
                    Button { openEdicts() } label: {
                        MenuRow(symbol: "scroll.fill", title: "天下诏令、外交、同盟与战争期限")
                    }
                    .buttonStyle(.giltRow)
                }
                .padding(.horizontal, Theme.Layout.pageInset)
            }
            SectionLabel("战场演进与存档")
            Group2 {
                PaperSwitch(title: "战场刀兵与攻城动画", on: Binding(
                    get: { !(controller.display.reducedMapFX ?? false) && (controller.display.battleAnimations ?? true) },
                    set: { on in
                        controller.display.battleAnimations = on
                        if on { controller.display.reducedMapFX = false }
                    }
                ))
                Divider2()
                PaperSwitch(title: "显示行军与进攻箭头", on: $controller.play.warArrows)
                Divider2()
                PaperSwitch(title: "战况伤亡飘字", on: $controller.play.showBattleFloats)
                Divider2()
                PaperSwitch(title: "自动合编同州小军团", on: Binding(
                    get: { UserDefaults.standard.object(forKey: "world.autoConsolidate") as? Bool ?? true },
                    set: { on in
                        UserDefaults.standard.set(on, forKey: "world.autoConsolidate")
                        Task { _ = await model.setWorldRule("autoConsolidate", on ? 100 : 0) }
                    }
                ))
                Divider2()
                PaperSwitch(title: "海面动态波浪", on: $controller.play.seaWaves)
                Divider2()
                PaperSwitch(title: "观战巡弋导演镜头", on: $controller.play.directorCruise)
            }
            .padding(.horizontal, Theme.Layout.pageInset)
        }
    }

    private var feelTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionLabel("快捷操作与节律")
            Group2 {
                PaperSwitch(title: "长按地图显示六向指令", on: $radialWheelFirst)
                Divider2()
                PaperSwitch(title: "打开面板时自动暂停", on: $controller.play.pauseOnSheet)
                Divider2()
                PaperSwitch(title: "重磅大事自动暂停（宣战/起义/亡国）", on: $controller.play.pauseOnNews)
                Divider2()
                PaperSwitch(title: "入场镜头弹性缓动", on: $controller.play.introCamera)
                Divider2()
                PaperSwitch(title: "剧本加载就绪后自动入局", on: $autoEnterWhenReady)
                Divider2()
                VStack(alignment: .leading, spacing: 8) {
                    Text("自动存档间隔").font(Theme.body).foregroundStyle(Theme.ink)
                    ChipPicker(items: [(60, "1分钟"), (120, "2分钟"), (300, "5分钟"), (0, "关闭")], selection: $controller.play.autosave, style: .pill)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
            .padding(.horizontal, Theme.Layout.pageInset)

            SectionLabel("声音与触感")
            FeelSettings()
        }
    }

    private var systemTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionLabel("本机数据")
            Group2 {
                Button { showStorageManagement = true } label: {
                    MenuRow(symbol: "archivebox.fill", title: "储存管理")
                }
                .buttonStyle(.giltRow)
            }
            .padding(.horizontal, Theme.Layout.pageInset)
            .sheet(isPresented: $showStorageManagement) {
                StorageManagementView(inGame: inGame)
                    .presentationDetents([.fraction(0.89)])
                    .presentationCornerRadius(Theme.Control.cornerSheet)
                    .presentationBackground { MemorialPaper() }
                    .presentationDragIndicator(.hidden)
            }

            SectionLabel("远程计算与云端存档")
            RemoteSettings(model: model)

            SectionLabel("诊断与重置")
            Group2 {
                PaperSwitch(title: "显示实时帧率与推演耗时", on: $controller.showMetrics)
                Divider2()
                ResetSettingsRow(controller: controller, say: say)
            }
            .padding(.horizontal, Theme.Layout.pageInset)
        }
    }
}
