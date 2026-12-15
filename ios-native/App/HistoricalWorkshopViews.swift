import SwiftUI
import UIKit
import LieguojiCore

// MARK: - 历史舆图微缩图离主线程缓存（120fps 顺滑滚动）

/// 并发缩略图渲染限流器：严格限制同时最多 2 路后台光栅化，防止快速滑过 24 部剧本时 CPU 抢占卡顿。
private actor ScenarioThumbLimiter {
    static let shared = ScenarioThumbLimiter()
    private let maxConcurrent = 2
    private var active = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func acquire() async {
        if active < maxConcurrent {
            active += 1
            return
        }
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            waiters.append(cont)
        }
    }

    func release() {
        if !waiters.isEmpty {
            let next = waiters.removeFirst()
            next.resume()
        } else {
            active = max(0, active - 1)
        }
    }
}

@MainActor
final class HistoricalThumbnailCache {
    static let shared = HistoricalThumbnailCache()
    /// v38.7.3：统一 512px 缩略图宽度（较 1080px 像素量降至 22%，提速 4.4× 且显存大减，冷启走磁盘秒载）。
    nonisolated static let defaultWidth: Int = 512
    private static let maxMemoryEntries = 32
    nonisolated private static let maxDiskEntries = 48
    private var cache: [String: UIImage] = [:]
    private var accessOrder: [String] = []

    nonisolated private static let schemaPrefix: String = {
        let info = Bundle.main.infoDictionary
        let short = (info?["CFBundleShortVersionString"] as? String) ?? "38.7"
        let build = (info?["CFBundleVersion"] as? String) ?? "0"
        let safe = "v\(short)_b\(build)_w\(defaultWidth)".unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? String($0) : "_" }.joined()
        return safe
    }()

    nonisolated private static let purgeOldOnce: Void = {
        guard let dir = diskDirectoryURL else { return }
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil, options: .skipsHiddenFiles) else { return }
        let prefix = "\(schemaPrefix)_"
        for u in urls where !u.lastPathComponent.hasPrefix(prefix) {
            try? fm.removeItem(at: u)
        }
    }()

    nonisolated private static var diskDirectoryURL: URL? {
        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        let dir = caches.appendingPathComponent("ScenarioThumbs", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    nonisolated private static func diskFileURL(for key: String) -> URL? {
        _ = purgeOldOnce
        guard let dir = diskDirectoryURL else { return nil }
        var h: UInt64 = 14695981039346656037
        for b in key.utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
        return dir.appendingPathComponent("\(schemaPrefix)_\(String(h, radix: 16)).jpg")
    }

    /// 统一历史剧本缩略图缓存键（v42.1.4 与 `ScenarioSnapshotCache` 共用 `ScenarioMapInputIdentity`：
    /// 覆盖实际可用网格档位、剧本分州粒度、区域、已启用真实图集指纹、手绘高程/州界/归属栅格及列国都城锚点，
    /// 杜绝同名剧本换底图、切档位或热更后预览仍显示旧底图）。
    nonisolated static func cacheKey(
        for scenario: HistoricalScenario,
        width: Int = defaultWidth,
        tier: MapResolutionTier? = nil,
        granularity: String? = nil,
        gisFingerprint: String? = nil
    ) -> String {
        let resolvedTier = tier ?? NativeHost.selectedResolutionTier
        let resolvedFP = gisFingerprint ?? HotPackManager.activeGISFingerprint(for: resolvedTier)
        let identity = ScenarioMapInputIdentity(
            scenario: scenario,
            tier: resolvedTier,
            granularity: granularity ?? NativeHost.selectedProvinceGranularity.rawValue,
            gisFingerprint: resolvedFP
        )
        return identity.thumbnailKey(width: width)
    }

    func image(for key: String) -> UIImage? {
        guard let img = cache[key] else { return nil }
        touchLRU(key)
        return img
    }

    func store(_ image: UIImage, for key: String, writeToDisk: Bool = true) {
        cache[key] = image
        touchLRU(key)
        while accessOrder.count > Self.maxMemoryEntries {
            let evicted = accessOrder.removeFirst()
            cache.removeValue(forKey: evicted)
        }
        if writeToDisk {
            DispatchQueue.global(qos: .utility).async {
                guard let url = Self.diskFileURL(for: key),
                      let data = image.jpegData(compressionQuality: 0.88) else { return }
                try? data.write(to: url, options: .atomic)
                Self.pruneDiskLRU()
            }
        }
    }

    nonisolated static func loadFromDisk(for key: String) -> UIImage? {
        guard let url = diskFileURL(for: key),
              FileManager.default.fileExists(atPath: url.path),
              let data = try? Data(contentsOf: url, options: .mappedIfSafe),
              let img = UIImage(data: data) else { return nil }
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path)
        return img
    }

    private func touchLRU(_ key: String) {
        if let idx = accessOrder.firstIndex(of: key) {
            accessOrder.remove(at: idx)
        }
        accessOrder.append(key)
    }

    nonisolated private static func pruneDiskLRU() {
        guard let dir = diskDirectoryURL else { return }
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey], options: .skipsHiddenFiles),
              urls.count > maxDiskEntries else { return }
        let sorted = urls.sorted { a, b in
            let da = (try? a.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let db = (try? b.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return da > db
        }
        for old in sorted.dropFirst(maxDiskEntries) {
            try? fm.removeItem(at: old)
        }
    }

    nonisolated static func renderScenario(_ scenario: HistoricalScenario, inputs: PreviewWorld.Inputs, width: Int = defaultWidth) -> UIImage? {
        HistoricalBasemaps.ensureAtlasLoaded()
        if let field = RegionalPlayfield.prepare(scenario, document: inputs.document) {
            return field.withMap { renderScenario(scenario, inputs: inputs, width: width) }
        }
        let w = Double(inputs.base.width), h = Double(inputs.base.height)
        let colors = scenario.nations.map(\.color)
        let caps: [(x: Float, y: Float)] = scenario.nations.map { n in
            let pt = HistoricalBasemaps.project(lon: n.capitalLon, lat: n.capitalLat, region: scenario.region, width: w, height: h)
            return (Float(pt.x), Float(pt.y))
        }
        let custom: HistoricalScenario.CustomMap?
        do { custom = try scenario.validatedCustomMap(document: inputs.document) }
        catch { return nil }
        if let custom, let ownerMask = custom.ownerMask {
            let hU8 = custom.heights
            let regOpt: HistoricalRegion? = (scenario.customOverlayRealDEM ?? true) && scenario.region != .custom ? scenario.region : nil
            let thumb = PreviewWorld.thumbnail(inputs, heights: hU8, width: width, nations: scenario.nations.count, seed: scenario.id, ownerMask: ownerMask.map(Int.init), nationColors: colors, capitals: caps, historicalRegion: regOpt)
            return makeUIImage(rgba: thumb.rgba, width: thumb.width, height: thumb.height)
        }
        let heights: [UInt8]
        let elevInt: [Int]
        if let decoded = custom?.heights {
            heights = decoded
            elevInt = decoded.map(Int.init)
        } else {
            let raw = scenario.regionalHeights(document: inputs.document)
            var carved = raw.map(Int.init)
            if scenario.region != .custom {
                HistoricalGeography.carveRiverValleys(region: scenario.region, elevations: &carved, graph: inputs.grid)
            }
            elevInt = carved
            heights = carved.map { UInt8(max(0, min(100, $0))) }
        }
        // v38.8.9：优先精确匹配当前分辨率烘焙掩膜；若 60K/120K 缺少扩展剧本或国家数陈旧（如 coldwar_1950 12→28），自动从 20K 权威掩膜上采样对齐实玩！
        let directGIS = HistoricalBasemaps.bakedScenarioGIS(id: scenario.id, expectedCount: inputs.grid.points.count)
            .flatMap { ($0.ownerMask.count == inputs.grid.points.count && $0.nationCount == scenario.nations.count) ? $0 : nil }
        let resolvedGIS = directGIS ?? (inputs.grid.points.count != 19_928
            ? HistoricalBasemaps.upsampleScenarioGISFrom20K(
                id: scenario.id,
                region: scenario.region,
                points: inputs.document.points,
                targetElevations: elevInt,
                width: inputs.document.width,
                height: inputs.document.height
            )
            : nil)
        let regionHint: HistoricalRegion? = scenario.region != .custom ? scenario.region : nil
        if let gis = resolvedGIS,
           gis.ownerMask.count == inputs.grid.points.count,
           gis.nationCount == scenario.nations.count {
            let thumb = PreviewWorld.thumbnail(inputs, heights: heights, width: width, nations: scenario.nations.count, seed: scenario.id, ownerMask: gis.ownerMask.map(Int.init), nationColors: colors, capitals: caps, historicalRegion: regionHint)
            return makeUIImage(rgba: thumb.rgba, width: thumb.width, height: thumb.height)
        }
        // 全部资料片与工坊历史剧本同步使用测地线山川阻隔真实国界合成缩略图
        if scenario.region != .custom && !scenario.nations.isEmpty && scenario.nations.count <= 120 {
            let synthMask = AuthoredProvinceTopology.synthesizeAnchorOwnerMask(
                for: scenario,
                document: inputs.document,
                elevations: elevInt
            )
            if synthMask.count == inputs.grid.points.count {
                let thumb = PreviewWorld.thumbnail(inputs, heights: heights, width: width, nations: scenario.nations.count, seed: scenario.id, ownerMask: synthMask.map(Int.init), nationColors: colors, capitals: caps, historicalRegion: regionHint)
                return makeUIImage(rgba: thumb.rgba, width: thumb.width, height: thumb.height)
            }
        }
        let nationCount = max(2, min(100, scenario.nations.count))
        let thumb = PreviewWorld.thumbnail(inputs, heights: heights, width: width, nations: nationCount, seed: scenario.id, historicalRegion: regionHint)
        return makeUIImage(rgba: thumb.rgba, width: thumb.width, height: thumb.height)
    }

    nonisolated static func renderRegion(_ region: HistoricalRegion, inputs: PreviewWorld.Inputs) -> UIImage? {
        HistoricalBasemaps.ensureAtlasLoaded()
        let raw = HistoricalBasemaps.generateHeights(region: region, graph: inputs.grid)
        var carved = raw.map(Int.init)
        if region != .custom {
            HistoricalGeography.carveRiverValleys(region: region, elevations: &carved, graph: inputs.grid)
        }
        let heights = carved.map { UInt8(max(0, min(100, $0))) }
        let thumb = PreviewWorld.thumbnail(inputs, heights: heights, width: 320, nations: 0, seed: "region-\(region.rawValue)", historicalRegion: region != .custom ? region : nil)
        return makeUIImage(rgba: thumb.rgba, width: thumb.width, height: thumb.height)
    }

    nonisolated private static func makeUIImage(rgba: [UInt8], width: Int, height: Int) -> UIImage? {
        guard width > 0, height > 0, rgba.count >= width * height * 4,
              let provider = CGDataProvider(data: Data(rgba) as CFData),
              let cg = CGImage(
                width: width,
                height: height,
                bitsPerComponent: 8,
                bitsPerPixel: 32,
                bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                provider: provider,
                decode: nil,
                shouldInterpolate: true,
                intent: .defaultIntent
              ) else { return nil }
        return UIImage(cgImage: cg)
    }
}

/// 剧本微缩图画幅修饰：默认 `fixedHeight <= 0` 时严格按 `16:9` 铺满卡片宽（零裁切、零左右青绿留边条）；
/// 展开「展幅 / 巨幅」时采用显式高度以支持手势缩放细览。
private struct ScenarioThumbFrameModifier: ViewModifier {
    let fixedHeight: CGFloat
    func body(content: Content) -> some View {
        if fixedHeight > 0 {
            content.frame(height: fixedHeight)
        } else {
            content.aspectRatio(16.0 / 9.0, contentMode: .fit)
        }
    }
}

/// 离主线程渲染并缓存的真实地理微缩舆图（v39.2.0 彻底移除卡片列表内的拖放手势冲突，确保手指滑过图片时 100% 流畅下滑；优先展示玩家自建副本的高清生成图封面）。
private struct HistoricalScenarioThumb: View {
    let scenario: HistoricalScenario
    let inputs: PreviewWorld.Inputs?
    var tier: MapResolutionTier? = nil
    var granularity: String? = nil
    var gisFingerprint: String? = nil
    var identityRevision: UInt64 = 0
    var height: CGFloat = 176
    var interactiveZoom: Bool = false
    var onLoaded: ((UIImage?) -> Void)? = nil

    @State private var image: UIImage?
    @State private var loadedTaskId: String = ""

    private var effectiveTier: MapResolutionTier {
        if let inputs {
            return ScenarioMapInputIdentity.tier(forMeshCellCount: inputs.grid.points.count)
        }
        return tier ?? NativeHost.selectedResolutionTier
    }

    private var cacheKey: String {
        let resolvedTier = effectiveTier
        let resolvedFP: String
        if let gisFingerprint, let tier, tier == resolvedTier {
            resolvedFP = gisFingerprint
        } else {
            resolvedFP = HotPackManager.activeGISFingerprint(for: resolvedTier)
        }
        return HistoricalThumbnailCache.cacheKey(
            for: scenario,
            tier: resolvedTier,
            granularity: granularity,
            gisFingerprint: resolvedFP
        )
    }

    var body: some View {
        let currentKey = cacheKey
        let currentTaskId = "\(currentKey)|\(scenario.customCoverFilename ?? "")|\(inputs != nil ? 1 : 0)|r\(identityRevision)"
        let displayedImage: UIImage? = {
            if loadedTaskId == currentTaskId, let image { return image }
            if let cover = LocalWorkshopStore.loadCoverImage(for: scenario) { return cover }
            return HistoricalThumbnailCache.shared.image(for: currentKey)
        }()
        ZStack {
            Theme.seaColor("warmPaper")
            if let img = displayedImage {
                Color.clear
                    .overlay {
                        Image(uiImage: img)
                            .resizable()
                            .interpolation(.high)
                            .scaledToFill()
                    }
                    .clipped()
            } else {
                VStack(spacing: 6) {
                    InkIcon(glyph: .region, size: 20, weight: 1.5).foregroundStyle(Theme.onAccent.opacity(0.75))
                    Text("铺宣勘舆中……").font(Theme.caption).foregroundStyle(Theme.onAccent)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .modifier(ScenarioThumbFrameModifier(fixedHeight: height))
        .clipped()
        .task(id: currentTaskId) {
            if loadedTaskId != currentTaskId {
                image = nil
                onLoaded?(nil)
            }
            if let customCover = LocalWorkshopStore.loadCoverImage(for: scenario) {
                loadedTaskId = currentTaskId
                image = customCover
                onLoaded?(customCover)
                return
            }
            if let hit = HistoricalThumbnailCache.shared.image(for: currentKey) {
                loadedTaskId = currentTaskId
                image = hit
                onLoaded?(hit)
                return
            }
            if let diskHit = await Task.detached(priority: .utility, operation: {
                HistoricalThumbnailCache.loadFromDisk(for: currentKey)
            }).value {
                guard !Task.isCancelled else { return }
                HistoricalThumbnailCache.shared.store(diskHit, for: currentKey, writeToDisk: false)
                loadedTaskId = currentTaskId
                image = diskHit
                onLoaded?(diskHit)
                return
            }
            guard !Task.isCancelled, let inputs else { return }
            let sc = scenario
            await ScenarioThumbLimiter.shared.acquire()
            if Task.isCancelled {
                await ScenarioThumbLimiter.shared.release()
                return
            }
            let rendered = await Task.detached(priority: .utility) {
                HistoricalThumbnailCache.renderScenario(sc, inputs: inputs)
            }.value
            await ScenarioThumbLimiter.shared.release()
            guard !Task.isCancelled, let rendered else { return }
            HistoricalThumbnailCache.shared.store(rendered, for: currentKey)
            loadedTaskId = currentTaskId
            image = rendered
            onLoaded?(rendered)
        }
    }
}

/// 历史地域过滤选项（覆盖全部 7 大真实地理战区，含 v22 M3 新增地中海古典与十字军史诗剧本）。
private enum AtlasRegionFilter: String, CaseIterable, Identifiable {
    case all = "all"
    case huaxia = "huaxia"
    case china = "china"
    case europe = "europe"
    case mediterranean = "mediterranean"
    case eastAsiaJapan = "east_asia_japan"
    case japanDetail = "japan_detail"
    case world = "world"

    var id: String { rawValue }
    var title: String {
        switch self {
        case .all: return "全部"
        case .huaxia: return "华夏精图"
        case .china: return "中国"
        case .europe: return "欧洲"
        case .mediterranean: return "地中海"
        case .eastAsiaJapan: return "东亚日本"
        case .japanDetail: return "日本列岛"
        case .world: return "世界"
        }
    }

    func matches(_ region: HistoricalRegion) -> Bool {
        switch self {
        case .all: return true
        case .huaxia: return region == .huaxia
        case .china: return region == .china
        case .europe: return region == .europe
        case .mediterranean: return region == .mediterranean
        case .eastAsiaJapan: return region == .eastAsiaJapan
        case .japanDetail: return region == .japanDetail
        case .world: return region == .world
        }
    }
}

/// 政体样式中文展示名（优先匹配细分样式，回退基础政体）。
private func historicalStyleLabel(style: String, polity: String) -> String {
    if let match = Regimes.styles.first(where: { $0.id == style }) {
        return match.label
    }
    return Names.polity[polity] ?? polity
}

private func historicalYearText(_ year: Int) -> String {
    year < 0 ? "公元前\(-year)年" : "公元\(year)年"
}

private func historicalRegionTitle(_ raw: String) -> String {
    HistoricalRegion(rawValue: raw)?.title ?? (raw == "all" ? "全部" : raw)
}

private func historicalRegionSeal(_ region: HistoricalRegion) -> String {
    switch region {
    case .huaxia: return "华"
    case .china: return "夏"
    case .europe: return "欧"
    case .eastAsiaJapan: return "东"
    case .japanDetail: return "和"
    case .mediterranean: return "海"
    case .world: return "宇"
    case .custom: return "绘"
    }
}

// MARK: - 1. 官方历史舆图剧本浏览器

struct HistoricalAtlasBrowserView: View {
    let inputs: PreviewWorld.Inputs?
    let onPlayScenario: (HistoricalScenario) -> Void
    var onEditScenario: ((HistoricalScenario) -> Void)? = nil
    var onTierChanged: (() -> Void)? = nil

    @State private var filter: AtlasRegionFilter = .all
    @State private var expandedId: String? = nil
    @State private var showArchivedScenarios: Bool = false
    @State private var rebelMode: String = "historical"
    @State private var historicalRoute: String = "historical"
    @State private var eventControl: String = "historical"
    @State private var selectedTier: MapResolutionTier = NativeHost.selectedResolutionTier
    @State private var selectedGranularity: AuthoredProvinceTopology.ProvinceGranularity = NativeHost.selectedProvinceGranularity
    @ObservedObject private var hotPack = HotPackManager.shared

    private var filteredScenarios: [HistoricalScenario] {
        HistoricalScenarios.coreScenarios.filter { filter.matches($0.region) }
    }

    private var filteredArchivedScenarios: [HistoricalScenario] {
        HistoricalScenarios.archivedScenarios.filter { filter.matches($0.region) }
    }

    @Environment(\.accessibilityReduceMotion) private var reduceRouteMotion

    private var historySelection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("历史走向").font(Theme.section).foregroundStyle(Theme.ink)
            Picker("历史走向", selection: $historicalRoute) {
                Text("真实历史").tag("historical")
                Text("架空演义").tag("sandbox")
            }
            .pickerStyle(.segmented)
            .onChange(of: historicalRoute) { _, choice in
                if eventControl != "decide" { eventControl = choice == "historical" ? "historical" : "random" }
                GameFeel.shared.tap()
            }
            Text(historicalRoute == "historical"
                 ? "按史实年月核对局势。若你改写了前提，编年史会说明原定事件为何没有如期发生。"
                 : "从同一片疆域起步，按局势和选择推演。单靠日期不会强制重演史实。")
                .font(Theme.caption).foregroundStyle(Theme.ink2)
                .fixedSize(horizontal: false, vertical: true)
                .contentTransition(.opacity)
                .animation(.easeInOut(duration: reduceRouteMotion ? 0.09 : 0.18), value: historicalRoute)
            Toggle("亲手决定事件分支", isOn: Binding(
                get: { eventControl == "decide" },
                set: { eventControl = $0 ? "decide" : (historicalRoute == "historical" ? "historical" : "random") }
            ))
            .font(Theme.label).tint(Theme.jade)
        }
        .padding(.horizontal, Theme.Layout.pageInset)
    }

    private struct ScenarioEraBucket: Identifiable {
        let id: String
        let title: String
        let subtitle: String
        let items: [HistoricalScenario]
    }

    private var eraGroupedScenarios: [ScenarioEraBucket] {
        let list = filteredScenarios
        let ancient = list.filter { $0.year < 1500 }
        let earlyModern = list.filter { $0.year >= 1500 && $0.year < 1900 }
        let modern = list.filter { $0.year >= 1900 }
        var buckets: [ScenarioEraBucket] = []
        if !modern.isEmpty {
            buckets.append(ScenarioEraBucket(id: "modern", title: "近现代风云（1914–1950）", subtitle: "一战 · 九一八 · 大战前夜 · 欧亚烽火 · 冷战", items: modern))
        }
        if !earlyModern.isEmpty {
            buckets.append(ScenarioEraBucket(id: "early", title: "列强与鼎革（1560–1812）", subtitle: "日本战国 · 拿破仑远征", items: earlyModern))
        }
        if !ancient.isEmpty {
            buckets.append(ScenarioEraBucket(id: "ancient", title: "上古与中古卷（前260–1142）", subtitle: "战国长平 · 三国赤壁 · 盛唐安史 · 宋金绍兴", items: ancient))
        }
        return buckets
    }

    private var ruleSummary: String {
        let tierText = selectedTier == .standard20K ? "20K" : (selectedTier == .high60K ? "60K" : "120K")
        let granText = selectedGranularity.shortTitle
        let routeText = (historicalRoute == "sandbox" ? "架空演义" : "真实历史") + (eventControl == "decide" ? " · 亲选" : "")
        let rebelText = rebelMode == "off" ? "无叛乱" : (rebelMode == "historical" ? "拟真叛乱" : "经典乱世")
        return "\(tierText) · \(granText) · \(routeText) · \(rebelText)"
    }

    private func scenarioWithRebelMode(_ sc: HistoricalScenario) -> HistoricalScenario {
        var copy = sc
        copy.rebelMode = rebelMode
        copy.historicalRoute = historicalRoute
        copy.chronologyVersion = 1
        copy.eventControl = eventControl
        copy.provinceGranularity = selectedGranularity.rawValue
        // v11.0.0/v34.0.0 统一由 NativeCreation.swift 按网格精度、自选州郡粒度与真实陆地格数自适应划分州郡
        return copy
    }

    var body: some View {
        let effectivePreviewTier: MapResolutionTier = inputs.map {
            ScenarioMapInputIdentity.tier(forMeshCellCount: $0.grid.points.count)
        } ?? selectedTier
        let matchingInputs = effectivePreviewTier == selectedTier && !hotPack.isMountingGIS ? inputs : nil
        let activeGISFingerprint = HotPackManager.activeGISFingerprint(for: selectedTier)
        let activeGranularity = selectedGranularity.rawValue
        let activeIdentityRevision = hotPack.gisIdentityRevision

        LazyVStack(alignment: .leading, spacing: 14) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(AtlasRegionFilter.allCases) { item in
                        let on = filter == item
                        Button {
                            GameFeel.shared.tap()
                            withAnimation(Motion.tap) { filter = item }
                        } label: {
                            Text(item.title)
                                .font(Theme.label)
                                .foregroundStyle(on ? Theme.tealInk : Theme.ink)
                                .lineLimit(1)
                                .padding(.horizontal, 13)
                                .frame(height: 32)
                                .background(on ? Theme.mark : Theme.wash.opacity(0.6), in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous).stroke(on ? Color.clear : Theme.hairline, lineWidth: 0.7))
                        }
                        .buttonStyle(PressStyle())
                    }
                }
                .padding(.horizontal, Theme.Layout.pageInset)
            }

            historySelection

            FoldSection("推演规则与精图档位", expanded: false, summary: ruleSummary) {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 7) {
                        HStack(spacing: 6) {
                            InkIcon(glyph: .region, size: 13.5, weight: 1.7)
                                .foregroundStyle(Theme.seal)
                                .frame(width: Theme.Layout.iconGutter, alignment: .center)
                            Text("地图精图档位")
                                .font(Theme.label)
                                .foregroundStyle(Theme.ink)
                            Spacer(minLength: 4)
                            let activeTag: String = {
                                if selectedTier == .standard20K { return selectedTier.subtitle }
                                if HistoricalBasemaps.hasCompatibleAtlas(expectedCellCount: selectedTier.expectedCells) {
                                    return "\(selectedTier.subtitle) · 预烘焙"
                                }
                                return "\(selectedTier.subtitle) · 实时高精投影"
                            }()
                            Text(activeTag)
                                .font(Theme.caption)
                                .foregroundStyle(Theme.ink2)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                        HStack(spacing: 6) {
                            ForEach(MapResolutionTier.allCases) { tier in
                                let installed = MeshCatalog.isAvailable(tier, hotPackRoot: HotPackManager.rootURL)
                                let on = selectedTier == tier
                                Button {
                                    GameFeel.shared.tap()
                                    if installed {
                                        selectedTier = tier
                                        NativeHost.selectedResolutionTier = tier
                                        HotPackManager.invalidateGISFingerprintCache()
                                        onTierChanged?()
                                    } else {
                                        hotPack.showHotUpdateSheet = true
                                    }
                                } label: {
                                    HStack(spacing: 4) {
                                        Text(tier == .standard20K ? "20K 标准" : (tier == .high60K ? "60K 高精" : "120K 史诗"))
                                            .font(Theme.caption)
                                            .foregroundStyle(on ? Theme.tealInk : (installed ? Theme.ink : Theme.ink2))
                                        if !installed {
                                            Text("热更")
                                                .font(Theme.sans(10))
                                                .foregroundStyle(Theme.seal)
                                                .padding(.horizontal, 4)
                                                .padding(.vertical, 1)
                                                .background(Theme.seal.opacity(0.10), in: Capsule())
                                        }
                                    }
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 32)
                                    .background(on ? Theme.mark : Theme.wash.opacity(0.55), in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous).stroke(on ? Color.clear : Theme.hairline, lineWidth: 0.65))
                                }
                                .buttonStyle(PressStyle())
                            }
                        }
                    }

                    EditorialDivider(inset: 0)

                    VStack(alignment: .leading, spacing: 7) {
                        HStack(spacing: 6) {
                            InkIcon(glyph: .region, size: 13.5, weight: 1.7)
                                .foregroundStyle(Theme.seal)
                                .frame(width: Theme.Layout.iconGutter, alignment: .center)
                            Text("州郡细分粒度")
                                .font(Theme.label)
                                .foregroundStyle(Theme.ink)
                            Spacer(minLength: 4)
                            Text(selectedGranularity.subtitle)
                                .font(Theme.caption)
                                .foregroundStyle(Theme.ink2)
                                .lineLimit(1)
                                .minimumScaleFactor(0.74)
                        }
                        HStack(spacing: 6) {
                            ForEach(AuthoredProvinceTopology.ProvinceGranularity.allCases) { gran in
                                let on = selectedGranularity == gran
                                Button {
                                    GameFeel.shared.tap()
                                    withAnimation(Motion.tap) {
                                        selectedGranularity = gran
                                        NativeHost.selectedProvinceGranularity = gran
                                    }
                                } label: {
                                    Text(gran.title)
                                        .font(Theme.caption)
                                        .foregroundStyle(on ? Theme.tealInk : Theme.ink)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.78)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 32)
                                        .background(on ? Theme.mark : Theme.wash.opacity(0.55), in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                                        .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous).stroke(on ? Color.clear : Theme.hairline, lineWidth: 0.65))
                                }
                                .buttonStyle(PressStyle())
                            }
                        }
                    }

                    EditorialDivider(inset: 0)

                    VStack(alignment: .leading, spacing: 7) {
                        HStack(spacing: 6) {
                            InkIcon(glyph: .edict, size: 13.5, weight: 1.7)
                                .foregroundStyle(Theme.seal)
                                .frame(width: Theme.Layout.iconGutter, alignment: .center)
                            Text("叛乱设置")
                                .font(Theme.label)
                                .foregroundStyle(Theme.ink)
                            Spacer(minLength: 4)
                            Text(rebelMode == "off" ? "全程无民变分裂" : (rebelMode == "historical" ? "默认拟真 · 杜绝开局内爆" : "原作高发叛乱"))
                                .font(Theme.caption)
                                .foregroundStyle(Theme.ink2)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        RebelModeSelector(selection: $rebelMode, compact: true)
                    }
                }
                .padding(Theme.Layout.cardPadding)
                .background(Theme.paperLight, in: RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous).stroke(Theme.hairline, lineWidth: 0.75))
                .padding(.horizontal, Theme.Layout.pageInset)
            }

            // 按时代分卷呈现 12 部官方真实历史剧本
            ForEach(eraGroupedScenarios) { bucket in
                EditorialSectionHeader(
                    title: bucket.title,
                    icon: .chronicle,
                    trailing: "\(bucket.items.count) 卷"
                )
                .padding(.horizontal, Theme.Layout.pageInset)
                .padding(.top, 4)

                ForEach(bucket.items) { sc in
                    HistoricalScenarioCard(
                        scenario: scenarioWithRebelMode(sc),
                        inputs: matchingInputs,
                        tier: selectedTier,
                        granularity: activeGranularity,
                        gisFingerprint: activeGISFingerprint,
                        identityRevision: activeIdentityRevision,
                        expanded: expandedId == sc.id,
                        onToggleExpand: {
                            GameFeel.shared.tap()
                            withAnimation(Motion.panel) {
                                expandedId = (expandedId == sc.id) ? nil : sc.id
                            }
                        },
                        onPlay: {
                            GameFeel.shared.tap()
                            onPlayScenario(scenarioWithRebelMode(sc))
                        },
                        onEdit: onEditScenario.map { edit in
                            {
                                GameFeel.shared.tap()
                                edit(scenarioWithRebelMode(sc))
                            }
                        }
                    )
                    .padding(.horizontal, Theme.Layout.pageInset)
                }
            }

            let archived = filteredArchivedScenarios
            if !archived.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Button {
                        GameFeel.shared.tap()
                        withAnimation(Motion.panel) {
                            showArchivedScenarios.toggle()
                        }
                    } label: {
                        HStack(spacing: 10) {
                            PhosphorIcon(glyph: .chronicle, size: 16, weight: .light)
                                .foregroundStyle(Theme.ink2)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(showArchivedScenarios ? "收起历史归档剧本" : "更多历史归档剧本（\(archived.count) 卷）")
                                    .font(Theme.label)
                                    .foregroundStyle(Theme.ink)
                                Text("主馆优先专注打磨最初 12 部经典，其余扩展完整保留于此")
                                    .font(Theme.caption)
                                    .foregroundStyle(Theme.ink2)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                            }
                            Spacer(minLength: 8)
                            InkIcon(glyph: .chevronDown, size: 13, weight: 1.7)
                                .foregroundStyle(Theme.ink2)
                                .rotationEffect(.degrees(showArchivedScenarios ? 180 : 0))
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .frame(minHeight: 54)
                        .background(Theme.folioSurface, in: RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous)
                                .strokeBorder(Theme.folioBorder, lineWidth: 0.75)
                        )
                    }
                    .buttonStyle(PressStyle())
                    .padding(.horizontal, Theme.Layout.pageInset)
                    .padding(.top, 8)

                    if showArchivedScenarios {
                        ForEach(archived) { sc in
                            HistoricalScenarioCard(
                                scenario: scenarioWithRebelMode(sc),
                                inputs: matchingInputs,
                                tier: selectedTier,
                                granularity: activeGranularity,
                                gisFingerprint: activeGISFingerprint,
                                identityRevision: activeIdentityRevision,
                                expanded: expandedId == sc.id,
                                onToggleExpand: {
                                    GameFeel.shared.tap()
                                    withAnimation(Motion.panel) {
                                        expandedId = (expandedId == sc.id) ? nil : sc.id
                                    }
                                },
                                onPlay: {
                                    GameFeel.shared.tap()
                                    onPlayScenario(scenarioWithRebelMode(sc))
                                },
                                onEdit: onEditScenario.map { edit in
                                    {
                                        GameFeel.shared.tap()
                                        edit(scenarioWithRebelMode(sc))
                                    }
                                }
                            )
                            .padding(.horizontal, Theme.Layout.pageInset)
                        }
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }
            }
        }
        .onChange(of: hotPack.gisIdentityRevision) { _, _ in
            selectedTier = NativeHost.selectedResolutionTier
            onTierChanged?()
        }
    }
}

private struct HistoricalScenarioCard: View {
    let scenario: HistoricalScenario
    let inputs: PreviewWorld.Inputs?
    let tier: MapResolutionTier
    let granularity: String
    let gisFingerprint: String
    let identityRevision: UInt64
    let expanded: Bool
    let onToggleExpand: () -> Void
    let onPlay: () -> Void
    let onEdit: (() -> Void)?

    @State private var frameTier: Int = 0 // 0=176pt, 1=296pt, 2=436pt
    @State private var cachedImage: UIImage? = nil
    @State private var showFullMapPreview: Bool = false

    private var mapFrameHeight: CGFloat {
        switch frameTier {
        case 1: return 296
        case 2: return 436
        default: return expanded ? 248 : 0
        }
    }

    private var frameToggleTitle: String {
        switch frameTier {
        case 0: return "展幅"
        case 1: return "巨幅"
        default: return "收窄"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .bottomLeading) {
                HistoricalScenarioThumb(
                    scenario: scenario,
                    inputs: inputs,
                    tier: tier,
                    granularity: granularity,
                    gisFingerprint: gisFingerprint,
                    identityRevision: identityRevision,
                    height: mapFrameHeight,
                    interactiveZoom: frameTier > 0 || expanded,
                    onLoaded: { cachedImage = $0 }
                )

                LinearGradient(
                    colors: [GiltTokens.Palette.mapScrim.opacity(0.0), GiltTokens.Palette.mapScrim.opacity(0.45)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 58)
                .allowsHitTesting(false)

                HStack(spacing: 6) {
                    Text(scenario.yearDisplayText)
                        .font(Theme.caption)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .foregroundStyle(Theme.goldDeep)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Theme.folioSurface.opacity(0.95), in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous).stroke(Theme.goldRim, lineWidth: 0.85))

                    if !scenario.eraName.isEmpty {
                        Text(scenario.eraName)
                            .font(Theme.caption)
                            .lineLimit(1)
                            .minimumScaleFactor(0.78)
                            .foregroundStyle(Theme.ink)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(Theme.paperLight.opacity(0.92), in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                    }
                    Spacer(minLength: 4)
                    if !scenario.openingWars.isEmpty {
                        HStack(spacing: 4) {
                            InkIcon(glyph: .war, size: 11, weight: 1.7).foregroundStyle(Theme.onAccent)
                            Text("开局 \(scenario.openingWars.count) 战")
                                .font(Theme.caption)
                                .monospacedDigit()
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                .foregroundStyle(Theme.onAccent)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(GiltTokens.Palette.mapScrim.opacity(0.84), in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                        .fixedSize(horizontal: true, vertical: false)
                    }
                }
                .padding(10)
            }
            .overlay(alignment: .topLeading) {
                HStack(spacing: 4) {
                    Button {
                        withAnimation(GiltMotion.cardOpen) { frameTier = (frameTier + 1) % 3 }
                    } label: {
                        Text(frameToggleTitle)
                            .font(Theme.caption)
                            .foregroundStyle(Theme.ink)
                            .padding(.horizontal, 9).frame(height: 28)
                            .background(Theme.paperLight.opacity(0.94), in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous).stroke(Theme.hairline, lineWidth: 0.65))
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.giltStandard)

                    Button {
                        GameFeel.shared.tap()
                        showFullMapPreview = true
                    } label: {
                        HStack(spacing: 3) {
                            InkIcon(glyph: .zoomIn, size: 12, weight: 1.65)
                            Text("详览").font(Theme.caption)
                        }
                        .foregroundStyle(Theme.tealInk)
                        .padding(.horizontal, 9).frame(height: 28)
                        .background(Theme.folioSurface.opacity(0.95), in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous).stroke(Theme.goldRim, lineWidth: 0.8))
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityLabel("全屏详览地图")
                }
                .padding(.horizontal, 10)
                .padding(.top, 2)
            }
            .overlay(alignment: .topTrailing) {
                HStack(spacing: 4) {
                    Text(scenario.region.badge)
                        .font(Theme.caption)
                        .foregroundStyle(Theme.goldDeep)
                        .lineLimit(1)
                    Text("·")
                        .font(Theme.caption)
                        .foregroundStyle(Theme.ink2)
                    Text(scenario.region.title)
                        .font(Theme.caption)
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(Theme.paperLight.opacity(0.94), in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous).stroke(Theme.hairline, lineWidth: 0.65))
                .padding(10)
            }
            .sheet(isPresented: $showFullMapPreview) {
                let resolvedTier = inputs.map { ScenarioMapInputIdentity.tier(forMeshCellCount: $0.grid.points.count) } ?? tier
                let resolvedFP = (resolvedTier == tier) ? gisFingerprint : HotPackManager.activeGISFingerprint(for: resolvedTier)
                let hdIdentityKey = "\(HistoricalThumbnailCache.cacheKey(for: scenario, width: HistoricalScenarioFullPreviewSheet.hdPreviewWidth, tier: resolvedTier, granularity: granularity, gisFingerprint: resolvedFP))|r\(identityRevision)"
                HistoricalScenarioFullPreviewSheet(
                    scenario: scenario,
                    image: cachedImage,
                    inputs: inputs,
                    mapIdentityKey: hdIdentityKey,
                    onPlay: {
                        showFullMapPreview = false
                        onPlay()
                    }
                )
                .presentationDetents([.fraction(0.89)])
                .presentationCornerRadius(Theme.Control.cornerSheet)
                .presentationBackground { MemorialPaper() }
                .presentationDragIndicator(.hidden)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                if frameTier == 0 {
                    onToggleExpand()
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                Button(action: onToggleExpand) {
                    HStack(alignment: .top, spacing: 10) {
                        FrontispieceShieldEmblem(width: 24, height: 34, mini: true)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(scenario.title)
                                    .font(Theme.serif(17))
                                    .foregroundStyle(Theme.ink)
                                    .lineLimit(1)
                                Spacer(minLength: 4)
                                InkIcon(glyph: .chevronDown, size: 14, weight: 1.7)
                                    .foregroundStyle(Theme.ink2)
                                    .rotationEffect(.degrees(expanded ? 180 : 0))
                            }
                            Text(scenario.subtitle)
                                .font(Theme.caption)
                                .foregroundStyle(Theme.ink2)
                                .lineLimit(2)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.giltRow)

                // 核心规模与格局标签条（v10.0.0：开放式地理密度细分，不再把真实历史剧本写死为固定州数）
                HStack(spacing: 6) {
                    scenarioChip("\(scenario.nations.count) 列国", tint: Theme.ink)
                    scenarioChip("真实地理细分", tint: Theme.ink2)
                    if !scenario.openingAlliances.isEmpty {
                        scenarioChip("\(scenario.openingAlliances.count) 阵营同盟", tint: Theme.goldDeep)
                    }
                    Spacer(minLength: 0)
                    Button(action: onToggleExpand) {
                        Text(expanded ? "收起列国" : "列国名录 ›")
                            .font(Theme.caption)
                            .foregroundStyle(Theme.tealInk)
                    }
                    .buttonStyle(.giltSubtle)
                }

                if !scenario.description.isEmpty {
                    Text(scenario.description)
                        .font(Theme.caption)
                        .foregroundStyle(Theme.ink2)
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                }

                // v17.5.0 战略简报与推荐势力卡（#137 / #167，严格遵循 docs/UI_DESIGN_SPEC.md 宣纸规范）
                if let brief = HistoricalScenarios.briefing(for: scenario.id) {
                    VStack(alignment: .leading, spacing: 7) {
                        HStack(spacing: 6) {
                            InkIcon(glyph: .strategy, size: 12.5, weight: 1.7)
                                .foregroundStyle(Theme.gold)
                            Text("战略焦点")
                                .font(Theme.sans(11.5, weight: .medium))
                                .foregroundStyle(Theme.gold)
                            Text(brief.keyFocus)
                                .font(Theme.sans(11.5))
                                .foregroundStyle(Theme.ink)
                                .giltMarkHighlight()
                                .lineLimit(1)
                                .minimumScaleFactor(0.76)
                            Spacer(minLength: 4)
                            HStack(spacing: 1.5) {
                                ForEach(0..<5, id: \.self) { idx in
                                    InkIcon(glyph: .star, size: 10, weight: 1.6, filled: idx < brief.difficultyStars)
                                        .foregroundStyle(idx < brief.difficultyStars ? Theme.goldDeep : Theme.hairline)
                                }
                            }
                            .accessibilityLabel("剧本难度 \(brief.difficultyStars) 星")
                        }

                        if expanded {
                            EditorialDivider(inset: 0)
                            Text(brief.preface)
                                .font(Theme.caption)
                                .foregroundStyle(Theme.ink)
                                .lineSpacing(3.5)
                            VStack(alignment: .leading, spacing: 5) {
                                Text("推荐执政势力")
                                    .font(Theme.sans(11.5, weight: .medium))
                                    .foregroundStyle(Theme.gold)
                                ForEach(brief.recommended) { rec in
                                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                                        Text(rec.name)
                                            .font(Theme.serif(13))
                                            .foregroundStyle(Theme.ink)
                                            .lineLimit(1)
                                        Text(rec.tag)
                                            .font(Theme.sans(10.5))
                                            .foregroundStyle(Theme.tealInk)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 1.5)
                                            .background(Theme.mark, in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous))
                                        Text(rec.tip)
                                            .font(Theme.sans(11.5))
                                            .foregroundStyle(Theme.ink2)
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.8)
                                    }
                                }
                            }
                        }
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.folioSurface, in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous).stroke(Theme.hairline, lineWidth: 0.85))
                }

                if expanded {
                    Divider2()
                    VStack(alignment: .leading, spacing: 8) {
                        Text("参战列国与史实领袖（\(scenario.nations.count) 国）")
                            .font(Theme.label)
                            .foregroundStyle(Theme.ink)

                        ForEach(scenario.nations) { n in
                            HStack(spacing: 8) {
                                Circle()
                                    .fill(Names.color(n.color))
                                    .frame(width: 10, height: 10)
                                    .overlay(Circle().stroke(Theme.ink.opacity(0.24), lineWidth: 0.6))

                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(n.name)
                                            .font(Theme.serif(14.5))
                                            .foregroundStyle(Theme.ink)
                                            .lineLimit(1)
                                        Text(historicalStyleLabel(style: n.style, polity: n.polity))
                                            .font(Theme.sans(11))
                                            .foregroundStyle(Theme.seal)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 1.5)
                                            .background(Theme.seal.opacity(0.08), in: Capsule())
                                    }
                                    Text("\(n.rulerTitle) \(n.rulerName) · 都城：\(n.capitalName)")
                                        .font(Theme.caption)
                                        .foregroundStyle(Theme.ink2)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 4)
                                Text("武\(n.rulerMilitary) 政\(n.rulerAdmin)")
                                    .font(Theme.sans(11))
                                    .monospacedDigit()
                                    .foregroundStyle(Theme.ink2)
                            }
                            .padding(.vertical, 4)
                            if n.id != scenario.nations.last?.id {
                                Divider2()
                            }
                        }

                        if !scenario.openingWars.isEmpty {
                            let nameById = Dictionary(scenario.nations.map { ($0.id, $0.shortName.isEmpty ? $0.name : $0.shortName) }, uniquingKeysWith: { first, _ in first })
                            VStack(alignment: .leading, spacing: 4) {
                                Text("开局既定战火")
                                    .font(Theme.caption)
                                    .foregroundStyle(Theme.seal)
                                ForEach(Array(scenario.openingWars.enumerated()), id: \.offset) { _, w in
                                    let atk = nameById[w.attackerId] ?? w.attackerId
                                    let def = nameById[w.defenderId] ?? w.defenderId
                                    Text("• \(atk) ⚔ \(def)（\(w.casusBelli)）")
                                        .font(Theme.caption)
                                        .foregroundStyle(Theme.ink)
                                }
                            }
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Theme.seal.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }

                        if !scenario.openingAlliances.isEmpty {
                            let nameById = Dictionary(scenario.nations.map { ($0.id, $0.shortName.isEmpty ? $0.name : $0.shortName) }, uniquingKeysWith: { first, _ in first })
                            VStack(alignment: .leading, spacing: 4) {
                                Text("开局阵营同盟")
                                    .font(Theme.caption)
                                    .foregroundStyle(Theme.jade)
                                ForEach(Array(scenario.openingAlliances.enumerated()), id: \.offset) { _, al in
                                    let members = al.memberIds.map { nameById[$0] ?? $0 }.joined(separator: " · ")
                                    Text("• \(al.name)：\(members)")
                                        .font(Theme.caption)
                                        .foregroundStyle(Theme.ink)
                                }
                            }
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Theme.jade.opacity(0.07), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                    }
                    .transition(.opacity)
                }

                HStack(spacing: 8) {
                    Button(action: onPlay) {
                        HStack(spacing: 6) {
                            InkIcon(glyph: .play, size: 13, weight: 1.8).foregroundStyle(Theme.onAccent)
                            Text("开卷启世")
                                .font(Theme.serif(15))
                                .foregroundStyle(Theme.onAccent)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 42)
                        .background(Theme.commandSurface, in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                    }
                    .buttonStyle(PressStyle())

                    if let onEdit {
                        Button(action: onEdit) {
                            HStack(spacing: 5) {
                                InkIcon(glyph: .brush, size: 13, weight: 1.7).foregroundStyle(Theme.ink)
                                Text("载入编辑器微调")
                                    .font(Theme.label)
                                    .foregroundStyle(Theme.ink)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.84)
                            }
                            .padding(.horizontal, 12)
                            .frame(height: 42)
                            .background(Theme.wash.opacity(0.65), in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous).stroke(Theme.hairline, lineWidth: 0.7))
                        }
                        .buttonStyle(PressStyle())
                    }
                }
                .padding(.top, 2)
            }
            .padding(13)
            .background(Theme.paperLight)
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous).stroke(Theme.hairline, lineWidth: 0.75))
    }

    private func scenarioChip(_ text: String, tint: Color) -> some View {
        Text(text)
            .font(Theme.sans(11.5))
            .monospacedDigit()
            .foregroundStyle(tint)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(tint.opacity(0.09), in: Capsule())
    }
}

// MARK: - 2. 玩家舆图工坊浏览器（本机自绘 + 云端工坊）

struct PlayerWorkshopBrowserView: View {
    let inputs: PreviewWorld.Inputs?
    let onPlayScenario: (HistoricalScenario) -> Void
    let onOpenEditor: () -> Void
    var onEditScenario: ((HistoricalScenario) -> Void)? = nil

    @ObservedObject private var platform = OnlinePlatform.shared
    @State private var localScenarios: [WorkshopRow] = []
    @State private var searchText = ""
    @State private var selectedRegion = "all"
    @State private var downloadingId: String? = nil
    @State private var likedIds: Set<String> = []
    @State private var statusBanner: String? = nil
    @State private var refreshNonce = 0
    @State private var deletingLocal: WorkshopRow? = nil
    @State private var editingLocalScenario: HistoricalScenario? = nil

    private static let regionPills: [(id: String, title: String)] = [
        ("all", "全部"),
        (HistoricalRegion.huaxia.rawValue, "华夏精图"),
        (HistoricalRegion.china.rawValue, "中国"),
        (HistoricalRegion.europe.rawValue, "欧洲"),
        (HistoricalRegion.eastAsiaJapan.rawValue, "东亚日本"),
        (HistoricalRegion.japanDetail.rawValue, "日本列岛"),
        (HistoricalRegion.mediterranean.rawValue, "地中海"),
        (HistoricalRegion.world.rawValue, "世界"),
        (HistoricalRegion.custom.rawValue, "自绘"),
    ]

    @State private var localRevision = 0
    @State private var localRequest: UUID?
    @State private var review: WorkshopReview?
    @State private var localBusy = false

    private func readLocalRows() async {
        let archive = LocalWorkshopStore.archive
        do {
            let files = try await Task.detached(priority: .utility) { try archive.files() }.value
            let oldOrder = Dictionary(uniqueKeysWithValues: localScenarios.enumerated().map { ($0.element.id, $0.offset) })
            var rows = [WorkshopRow](), seen = Set<String>(), skipped = 0
            for start in stride(from: 0, to: files.count, by: 16) {
                try Task.checkCancellation()
                let batch = Array(files[start..<min(files.count, start + 16)])
                let partial = await Task.detached(priority: .utility) {
                    batch.compactMap { try? archive.metadata($0) }
                }.value
                try Task.checkCancellation()
                skipped += batch.count - partial.count
                for row in partial where seen.insert(row.id).inserted { rows.append(row) }
                if oldOrder.isEmpty { localScenarios = rows }
                await Task.yield()
            }
            try Task.checkCancellation()
            if !oldOrder.isEmpty {
                rows.sort { (oldOrder[$0.id] ?? Int.max) < (oldOrder[$1.id] ?? Int.max) }
            }
            localScenarios = rows
            if skipped > 0 { statusBanner = "有 \(skipped) 个文件未能安全索引，已保留原件，请检查剧本内容及储存空间。" }
        } catch is CancellationError {
            return
        } catch {
            statusBanner = "无法读取本地工坊，请检查可用空间。"
        }
    }

    private func selectLocal(_ row: WorkshopRow, action: @escaping (HistoricalScenario) -> Void) {
        let ticket = UUID()
        localRequest = ticket
        localBusy = true
        let count = inputs?.grid.points.count
        Task {
            defer { if localRequest == ticket { localBusy = false } }
            do {
                let (scenario, report) = try await Task.detached(priority: .userInitiated) {
                    let value = try LocalWorkshopStore.archive.load(row)
                    return (value, WorkshopInspection(value, meshCount: count))
                }.value
                guard localRequest == ticket else { return }
                if report.details.isEmpty { action(scenario) }
                else { review = WorkshopReview(report) { action(scenario) } }
            } catch {
                guard localRequest == ticket else { return }
                statusBanner = "「\(row.title)」已变化或无法解码，已保留原文件并刷新列表。"
                localRevision &+= 1
            }
        }
    }

    private func saveAndPlay(_ downloaded: HistoricalScenario) {
        Task {
            do {
                try await Task.detached(priority: .userInitiated) { try LocalWorkshopStore.save(downloaded) }.value
                localRevision &+= 1
                onPlayScenario(downloaded)
            } catch { statusBanner = "储存失败，未切换当前世界。请检查可用空间后重试。" }
        }
    }

    private struct LocalThumbnail: View {
        let row: WorkshopRow
        @State private var thumbnail: UIImage?
        var body: some View {
            ZStack {
                Theme.seaColor("warmPaper")
                if let thumbnail {
                    Image(uiImage: thumbnail).resizable().scaledToFill()
                } else {
                    VStack(spacing: 6) {
                        InkIcon(glyph: .region, size: 22, weight: 1.5).foregroundStyle(Theme.onAccent)
                        Text(row.region.title).font(Theme.caption).foregroundStyle(Theme.onAccent)
                    }
                }
            }
            .aspectRatio(16.0 / 9.0, contentMode: .fit).clipped()
            .task(id: "\(row.modified)|\(row.key)") {
                thumbnail = nil
                try? await Task.sleep(nanoseconds: 60_000_000)
                guard !Task.isCancelled else { return }
                let worker = Task.detached(priority: .utility) { LocalWorkshopStore.thumbnail(row) }
                let image = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
                guard !Task.isCancelled else { return }
                thumbnail = image ?? HistoricalThumbnailCache.shared.image(for: row.key)
            }
            .onDisappear { thumbnail = nil }
        }
    }


    private var filteredLocal: [WorkshopRow] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return localScenarios.filter { sc in
            if selectedRegion != "all" && sc.region.rawValue != selectedRegion { return false }
            if q.isEmpty { return true }
            return sc.title.lowercased().contains(q)
                || sc.subtitle.lowercased().contains(q)
                || sc.eraName.lowercased().contains(q)
                || sc.author.lowercased().contains(q)
        }
    }

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 14) {
            // 顶部自绘与发布引导横幅
            Button {
                GameFeel.shared.tap()
                onOpenEditor()
            } label: {
                HStack(spacing: 12) {
                    SealFace(text: "绘", size: 34, color: Theme.paperLight, filled: false)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("去自绘历史舆图并上传")
                            .font(Theme.serif(16))
                            .foregroundStyle(Theme.onAccent)
                        Text("手绘山川或套用真实底图 · 划定列国与政体 · 分享给全网玩家")
                            .font(Theme.caption)
                            .foregroundStyle(Theme.onAccent.opacity(0.84))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    PhosphorIcon(glyph: .chevronRight, size: 13, weight: .light)
                        .foregroundStyle(Theme.onAccent.opacity(0.9))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(Theme.commandSurface, in: RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous))
            }
            .buttonStyle(PressStyle())
            .padding(.horizontal, Theme.Layout.pageInset)

            // v17.3.0 预留 MapChart 真实舆图接入工坊入口卡（v17.9 全面接入 .txt/.json/PNG/GeoJSON 与时代自动补全）
            Button {
                GameFeel.shared.tap()
                onOpenEditor()
            } label: {
                HStack(spacing: 12) {
                    InkIcon(glyph: .mapImport, size: 22, weight: 1.65)
                        .foregroundStyle(Theme.gold)
                        .frame(width: 36, height: 36)
                        .background(Theme.gold.opacity(0.10), in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text("外部舆图与政区导入")
                                .font(Theme.serif(15))
                                .foregroundStyle(Theme.ink)
                            Text("工坊通道")
                                .font(Theme.sans(10.5))
                                .foregroundStyle(Theme.gold)
                                .padding(.horizontal, 6).padding(.vertical, 1.5)
                                .background(Theme.gold.opacity(0.12), in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous))
                        }
                        Text("支持导入世界或局部地图图片与政区文件，自绘精修山川河流并自动补全文化政体")
                            .font(Theme.caption)
                            .foregroundStyle(Theme.ink2)
                            .lineLimit(2)
                    }
                    Spacer(minLength: 4)
                    PhosphorIcon(glyph: .chevronRight, size: 13, weight: .light)
                        .foregroundStyle(Theme.ink2)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .background(Theme.paperLight, in: RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous).stroke(Theme.goldRim.opacity(0.55), lineWidth: 0.85))
            }
            .buttonStyle(PressStyle())
            .padding(.horizontal, Theme.Layout.pageInset)

            // 搜寻栏 + 刷新钮
            HStack(spacing: 8) {
                HStack(spacing: 8) {
                    PhosphorIcon(glyph: .search, size: 14, weight: .light).foregroundStyle(Theme.ink2)
                    TextField("", text: $searchText, prompt: Text("搜寻舆图名称、时代或作者……").foregroundColor(Theme.ink2.opacity(0.6)))
                        .font(Theme.body)
                        .foregroundStyle(Theme.ink)
                        .tint(Theme.tealInk)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    if !searchText.isEmpty {
                        Button {
                            searchText = ""
                            refreshNonce &+= 1
                        } label: {
                            PhosphorIcon(glyph: .close, size: 12, weight: .light).foregroundStyle(Theme.ink2)
                        }
                        .buttonStyle(.giltSubtle)
                    }
                }
                .padding(.horizontal, 12)
                .frame(height: 40)
                .background(Theme.paperLight, in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous).stroke(Theme.hairline, lineWidth: 0.75))

                Button {
                    GameFeel.shared.tap()
                    refreshNonce &+= 1
                } label: {
                    InkIcon(glyph: .refresh, size: 16, weight: 1.7)
                        .foregroundStyle(Theme.seal)
                        .frame(width: 40, height: 40)
                        .background(Theme.paperLight, in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous).stroke(Theme.hairline, lineWidth: 0.75))
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel("刷新工坊")
            }
            .padding(.horizontal, Theme.Layout.pageInset)

            // 地域筛选胶囊
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    ForEach(Self.regionPills, id: \.id) { pill in
                        let on = selectedRegion == pill.id
                        Button {
                            GameFeel.shared.tap()
                            withAnimation(Motion.tap) { selectedRegion = pill.id }
                        } label: {
                            Text(pill.title)
                                .font(Theme.label)
                                .foregroundStyle(on ? Theme.tealInk : Theme.ink)
                                .padding(.horizontal, 12)
                                .frame(height: 30)
                                .background(on ? Theme.mark : Theme.folioSurface, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous).stroke(on ? Theme.goldRim : Theme.hairline, lineWidth: on ? 0.95 : 0.7))
                        }
                        .buttonStyle(.giltStandard)
                    }
                }
                .padding(.horizontal, Theme.Layout.pageInset)
            }

            if let banner = statusBanner, !banner.isEmpty {
                HStack(spacing: 8) {
                    InkIcon(glyph: .edict, size: 14).foregroundStyle(Theme.seal)
                    Text(banner)
                        .font(Theme.caption)
                        .foregroundStyle(Theme.ink)
                    Spacer()
                    Button { statusBanner = nil } label: {
                        PhosphorIcon(glyph: .close, size: 11, weight: .light).foregroundStyle(Theme.ink2)
                    }
                    .buttonStyle(.giltSubtle)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(Theme.seal.opacity(0.08), in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous).stroke(Theme.seal.opacity(0.28), lineWidth: 0.7))
                .padding(.horizontal, Theme.Layout.pageInset)
            }

            // 一、本机自绘
            SectionLabel(localBusy ? "正在核对所选剧本…" : "本机自绘（\(filteredLocal.count)）")
            if filteredLocal.isEmpty {
                Group2 {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(localScenarios.isEmpty ? "本机尚无自绘历史剧本" : "当前筛选条件下无匹配本机自绘")
                            .font(Theme.body)
                            .foregroundStyle(Theme.ink)
                        Text("在「自绘地图」中完成山川与列国绘制后，点顶栏「上传工坊」即可保存至本机或发布到云端。")
                            .font(Theme.caption)
                            .foregroundStyle(Theme.ink2)
                    }
                    .padding(14)
                }
                .padding(.horizontal, Theme.Layout.pageInset)
            } else {
                ForEach(filteredLocal) { sc in
                    localScenarioCard(sc)
                        .padding(.horizontal, Theme.Layout.pageInset)
                }
            }

            // 二、云端工坊
            HStack {
                SectionLabel("云端工坊（\(platform.workshopMaps.count)）", inset: false)
                Spacer()
                if platform.workshopLoading {
                    HStack(spacing: 5) {
                        InkBusy()
                        Text("载入中").font(Theme.caption).foregroundStyle(Theme.ink2)
                    }
                }
            }
            .padding(.horizontal, Theme.Layout.sectionInset)

            if platform.workshopLoading && platform.workshopMaps.isEmpty {
                Group2 {
                    HStack(spacing: 10) {
                        InkBusy()
                        Text("正在从九州云端工坊获取玩家地图……")
                            .font(Theme.body)
                            .foregroundStyle(Theme.ink2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                }
                .padding(.horizontal, Theme.Layout.pageInset)
            } else if platform.workshopMaps.isEmpty {
                Group2 {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(platform.workshopError ?? "云端工坊暂未检索到对应地图")
                            .font(Theme.body)
                            .foregroundStyle(Theme.ink)
                        Text("离线状态仍可畅玩全部 \(HistoricalScenarios.allScenarios.count) 套官方历史剧本与本机自绘；联网后即可下载或发布全网共享地图。")
                            .font(Theme.caption)
                            .foregroundStyle(Theme.ink2)
                            .monospacedDigit()
                            .lineSpacing(3)
                        HStack(spacing: 8) {
                            Button {
                                GameFeel.shared.tap()
                                refreshNonce &+= 1
                            } label: {
                                SecondaryLabel(title: "重新刷新", symbol: "arrow.clockwise")
                            }
                            .buttonStyle(PressStyle())

                            Button {
                                GameFeel.shared.tap()
                                onOpenEditor()
                            } label: {
                                PrimaryLabel(title: "自绘并上传", symbol: "paintbrush.pointed")
                            }
                            .buttonStyle(PressStyle())
                        }
                    }
                    .padding(14)
                }
                .padding(.horizontal, Theme.Layout.pageInset)
            } else {
                ForEach(platform.workshopMaps) { item in
                    cloudMapCard(item)
                        .padding(.horizontal, Theme.Layout.pageInset)
                }
            }
        }
        .workshopReview($review)
        .task(id: "\(refreshNonce)|\(localRevision)") { await readLocalRows() }
        .onDisappear { localRequest = nil; localBusy = false }
        .task(id: "\(selectedRegion)|\(refreshNonce)") {
            let _ = await platform.fetchWorkshopMaps(region: selectedRegion, query: searchText)
        }
        .task(id: searchText) {
            try? await Task.sleep(nanoseconds: 320_000_000)
            guard !Task.isCancelled else { return }
            let _ = await platform.fetchWorkshopMaps(region: selectedRegion, query: searchText)
        }
        .gameDialog(
            item: $deletingLocal,
            title: { "确认从本机移除自绘舆图「\($0.title)」？" },
            message: { _ in "删除后无法恢复。" },
            seal: "删",
            actions: { target in
                [
                    .destructive("确认删除") {
                        Task {
                            do {
                                try await Task.detached(priority: .userInitiated) { try LocalWorkshopStore.archive.delete(target) }.value
                                statusBanner = "已从本机移除「\(target.title)」"
                            } catch { statusBanner = "作品已变化或无法删除，请重新确认。" }
                            localRevision &+= 1
                        }
                    }
                ]
            }
        )
        .sheet(item: $editingLocalScenario) { sc in
            CustomScenarioEditorSheet(
                scenario: sc,
                inputs: inputs,
                onSaved: { updated in
                    localRevision &+= 1
                    statusBanner = "已更新自定义副本「\(updated.title)」的文字与封面"
                },
                onPlay: { updated in
                    editingLocalScenario = nil
                    onPlayScenario(updated)
                },
                onEditTerrain: onEditScenario.map { editFn in
                    { updated in
                        editingLocalScenario = nil
                        editFn(updated)
                    }
                },
                onDismiss: { editingLocalScenario = nil }
            )
            .presentationDetents([.fraction(0.89)])
            .presentationCornerRadius(Theme.Control.cornerSheet)
            .presentationBackground { MemorialPaper() }
            .presentationDragIndicator(.hidden)
        }
    }

    private func localScenarioCard(_ sc: WorkshopRow) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            LocalThumbnail(row: sc)
                .contentShape(Rectangle())
                .onTapGesture {
                    GameFeel.shared.tap()
                    selectLocal(sc) { editingLocalScenario = $0 }
                }
            VStack(alignment: .leading, spacing: 9) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(sc.yearDisplayText)
                        .font(Theme.caption)
                        .monospacedDigit()
                        .foregroundStyle(Theme.onAccent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2.5)
                        .background(Theme.commandSurface, in: Capsule())
                    Text(sc.title)
                        .font(Theme.serif(16))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text(sc.region.title)
                        .font(Theme.caption)
                        .foregroundStyle(Theme.ink2)
                }
                if !sc.subtitle.isEmpty {
                    Text(sc.subtitle)
                        .font(Theme.caption)
                        .foregroundStyle(Theme.ink2)
                        .lineLimit(2)
                }
                if let focus = sc.strategicFocus, !focus.isEmpty {
                    Text(focus)
                        .font(Theme.sans(11.5))
                        .foregroundStyle(Theme.gold)
                        .lineLimit(1)
                }
                HStack(spacing: 8) {
                    Text("\(sc.nationCount) 国 · 本机作品")
                        .font(Theme.caption)
                        .monospacedDigit()
                        .foregroundStyle(Theme.ink2)
                    if !sc.author.isEmpty {
                        Text("· \(sc.author)")
                            .font(Theme.caption)
                            .foregroundStyle(Theme.ink2)
                            .lineLimit(1)
                    }
                    Spacer()
                }
                HStack(spacing: 8) {
                    EditorialTactileButton(title: "开卷启世", icon: .play, solid: true, compact: false, fullWidth: true) {
                        selectLocal(sc, action: onPlayScenario)
                    }
                    EditorialTactileButton(title: "编辑副本", icon: .edit, accent: true, compact: false) {
                        selectLocal(sc) { editingLocalScenario = $0 }
                    }
                    if let onEditScenario {
                        EditorialTactileButton(title: "改绘", icon: .brush, compact: false) {
                            selectLocal(sc, action: onEditScenario)
                        }
                    }
                    Button {
                        GameFeel.shared.tap()
                        deletingLocal = sc
                    } label: {
                        PhosphorIcon(glyph: .trash, size: 15, weight: .light)
                            .foregroundStyle(Theme.seal)
                            .frame(minWidth: 44, minHeight: 44)
                            .background(Theme.sealWash, in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous).strokeBorder(Theme.seal.opacity(0.28), lineWidth: 0.7))
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityLabel("删除本机地图")
                }
            }
            .padding(14)
            .background(Theme.folioSurface)
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous).strokeBorder(Theme.folioBorder, lineWidth: 0.8))
        .shadow(color: Theme.shadowSoft, radius: 6, y: 2.5)
    }

    private func cloudMapCard(_ item: WorkshopMapSummary) -> some View {
        let isDownloading = downloadingId == item.id
        let isLiked = likedIds.contains(item.id)
        return VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .top, spacing: 10) {
                let reg = HistoricalRegion(rawValue: item.region) ?? .custom
                SealFace(text: historicalRegionSeal(reg), size: 32, color: Theme.seal, filled: false)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(item.title)
                            .font(Theme.serif(16))
                            .foregroundStyle(Theme.ink)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Text(historicalRegionTitle(item.region))
                            .font(Theme.sans(11))
                            .foregroundStyle(Theme.seal)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Theme.seal.opacity(0.09), in: Capsule())
                    }
                    HStack(spacing: 6) {
                        Text(historicalYearText(item.eraYear))
                            .font(Theme.caption)
                            .monospacedDigit()
                            .foregroundStyle(Theme.seal)
                        if !item.eraName.isEmpty {
                            Text("· \(item.eraName)")
                                .font(Theme.caption)
                                .foregroundStyle(Theme.ink2)
                        }
                        Text("· 作者：\(item.authorName)")
                            .font(Theme.caption)
                            .foregroundStyle(Theme.ink2)
                            .lineLimit(1)
                    }
                }
            }

            if !item.subtitle.isEmpty || !item.description.isEmpty {
                Text(!item.description.isEmpty ? item.description : item.subtitle)
                    .font(Theme.caption)
                    .foregroundStyle(Theme.ink2)
                    .lineLimit(3)
                    .lineSpacing(2.5)
            }

            HStack(spacing: 10) {
                Text("\(item.nationCount) 国 · \(item.provinceCount) 州")
                    .font(Theme.caption)
                    .monospacedDigit()
                    .foregroundStyle(Theme.ink)
                Text("下载 \(item.downloads)")
                    .font(Theme.caption)
                    .monospacedDigit()
                    .foregroundStyle(Theme.ink2)
                Text("赞 \(item.likes)")
                    .font(Theme.caption)
                    .monospacedDigit()
                    .foregroundStyle(Theme.ink2)
                Spacer(minLength: 0)
            }

            if !item.tags.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(item.tags.prefix(5), id: \.self) { tag in
                            Text("#\(tag)")
                                .font(Theme.sans(11))
                                .foregroundStyle(Theme.ink2)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Theme.wash.opacity(0.55), in: Capsule())
                        }
                    }
                }
            }

            HStack(spacing: 8) {
                Button {
                    guard downloadingId == nil else { return }
                    GameFeel.shared.tap()
                    downloadingId = item.id
                    statusBanner = nil
                    Task {
                        do {
                            let downloaded = WorkshopArchive.normalized(try await platform.downloadWorkshopScenario(id: item.id))
                            let count = inputs?.grid.points.count
                            let inspection = await Task.detached(priority: .userInitiated) {
                                WorkshopInspection(downloaded, meshCount: count)
                            }.value
                            downloadingId = nil
                            if inspection.details.isEmpty { saveAndPlay(downloaded) }
                            else { review = WorkshopReview(inspection) { saveAndPlay(downloaded) } }
                        } catch {
                            downloadingId = nil
                            statusBanner = "下载失败：\(error.localizedDescription)"
                            GameFeel.shared.notify(.error)
                        }
                    }
                } label: {
                    let isOtherDownloading = !isDownloading && downloadingId != nil
                    let btnFg: Color = isDownloading ? Theme.onAccent : (isOtherDownloading ? Theme.ink2 : Theme.onSemanticFill)
                    let btnBg: Color = isDownloading ? Theme.commandSurface : (isOtherDownloading ? Theme.wash : Theme.seal)
                    let btnStroke: Color = isDownloading ? Theme.goldRim.opacity(0.65) : (isOtherDownloading ? Theme.hairline : Color.clear)
                    HStack(spacing: 7) {
                        if isDownloading {
                            InkBusy(tint: Theme.onAccent, track: Theme.onAccent.opacity(0.32)).frame(width: 44)
                        } else {
                            InkIcon(glyph: .play, size: 12.5, weight: 1.8).foregroundStyle(btnFg)
                        }
                        Text(isDownloading ? "正在下载舆图……" : "下载并启世")
                            .font(Theme.label)
                            .foregroundStyle(btnFg)
                            .lineLimit(1)
                            .minimumScaleFactor(0.84)
                    }
                    .padding(.horizontal, 10)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 44)
                    .background(btnBg, in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous).strokeBorder(btnStroke, lineWidth: 0.85))
                    .contentShape(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                }
                .buttonStyle(PressStyle())
                .disabled(downloadingId != nil)

                Button {
                    guard !likedIds.contains(item.id) else { return }
                    GameFeel.shared.tap()
                    likedIds.insert(item.id)
                    Task {
                        let _ = await platform.likeWorkshopMap(id: item.id)
                    }
                } label: {
                    HStack(spacing: 4) {
                        InkIcon(glyph: .star, size: 13.5, weight: 1.8, filled: isLiked)
                            .foregroundStyle(isLiked ? Theme.tealInk : Theme.ink2)
                        Text("\(item.likes)")
                            .font(Theme.caption)
                            .monospacedDigit()
                            .foregroundStyle(isLiked ? Theme.tealInk : Theme.ink)
                    }
                    .padding(.horizontal, 12)
                    .frame(minHeight: 44)
                    .background(isLiked ? Theme.mark : Theme.wash.opacity(0.6), in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous).stroke(isLiked ? Theme.goldRim : Theme.hairline, lineWidth: 0.7))
                }
                .buttonStyle(PressStyle())
                .disabled(isLiked)
                .accessibilityLabel("点赞此舆图")
            }
        }
        .padding(13)
        .background(Theme.paperLight, in: RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous).stroke(Theme.hairline, lineWidth: 0.75))
    }
}

// MARK: - 3. 自绘历史剧本打包与云端发布表

struct HistoricalScenarioPublishSheet: View {
    @ObservedObject var editor: MapEditor
    let onPlayScenario: (HistoricalScenario) -> Void
    let onDismiss: () -> Void

    struct NationDraft: Identifiable {
        let id: String
        var name: String
        var shortName: String
        var color: String
        var culture: String
        var religion: String
        var styleId: String
        var capitalLon: Double
        var capitalLat: Double
        var capitalName: String
        var anchors: [HistoricalAnchor]
        var rulerName: String
        var rulerTitle: String
    }

    private struct EraPreset: Identifiable {
        let id: String
        let label: String
        let year: Int
        let eraName: String
    }

    private static let eraPresets: [EraPreset] = [
        EraPreset(id: "warring", label: "战国 -260", year: -260, eraName: "战国七雄"),
        EraPreset(id: "threekingdoms", label: "三国 208", year: 208, eraName: "建安十三年"),
        EraPreset(id: "tang", label: "盛唐 755", year: 755, eraName: "天宝十四载"),
        EraPreset(id: "songjin", label: "宋金 1142", year: 1142, eraName: "绍兴十二年"),
        EraPreset(id: "sengoku", label: "日本战国 1560", year: 1560, eraName: "永禄三年"),
        EraPreset(id: "napoleon", label: "拿破仑 1812", year: 1812, eraName: "法兰西第一帝国"),
        EraPreset(id: "ww1", label: "一战 1914", year: 1914, eraName: "欧陆大战"),
        EraPreset(id: "ww2", label: "二战 1939", year: 1939, eraName: "大战爆发"),
        EraPreset(id: "coldwar", label: "冷战 1950", year: 1950, eraName: "东西对峙"),
        EraPreset(id: "modern", label: "现代 2026", year: 2026, eraName: "现代格局"),
    ]

    /// 精选常用历史政体样式（涵盖帝制/王国/共和/立宪/议会/总统/社会主义/共产主义/法西斯/纳粹/幕府/军政府/神权）。
    private static let featuredStyleIds: [String] = [
        "empire", "absolute", "constitutional", "feudal", "tsardom",
        "democratic", "parliamentary", "presidential", "federal",
        "socialist", "communist", "fascist", "nazi",
        "shogunate", "junta", "theocracy", "khanate", "caliphate",
    ]

    private static let colorPalette: [String] = [
        "#B93A32", "#2F5E8E", "#3B7A57", "#B88428", "#6B4C8A",
        "#C46334", "#2E7B7F", "#8A3F5B", "#5A6E3A", "#4F5D75",
        "#9A5833", "#3E4E88",
    ]

    @State private var title: String = ""
    @State private var subtitle: String = ""
    @State private var authorName: String = ""
    @State private var region: HistoricalRegion = .custom
    @State private var yearText: String = "1939"
    @State private var eraName: String = ""
    @State private var descriptionText: String = ""
    @State private var drafts: [NationDraft] = []
    @State private var warPairs: Set<String> = []
    @State private var expandedNationId: String? = nil
    @State private var initialized = false
    @State private var uploading = false
    @State private var feedback: String? = nil
    @State private var feedbackSuccess = false

    private var parsedYear: Int {
        Int(yearText.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 1
    }

    private var availableStyles: [Regimes.Style] {
        let featured = Self.featuredStyleIds.compactMap { sid in Regimes.styles.first(where: { $0.id == sid }) }
        let featuredSet = Set(featured.map(\.id))
        let rest = Regimes.styles.filter { !featuredSet.contains($0.id) }
        return featured + rest
    }

    private func pairKey(_ a: String, _ b: String) -> String {
        a < b ? "\(a)|\(b)" : "\(b)|\(a)"
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                SheetHeader(title: "发布历史舆图", subtitle: "打包地形、列国、政体与开局战火，保存本机或分享云端工坊", seal: "坊")

                if let feedback {
                    HStack(spacing: 8) {
                        InkIcon(glyph: feedbackSuccess ? .trophy : .edict, size: 15)
                            .foregroundStyle(feedbackSuccess ? Theme.jade : Theme.seal)
                        Text(feedback)
                            .font(Theme.caption)
                            .foregroundStyle(Theme.ink)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 13)
                    .padding(.vertical, 10)
                    .background((feedbackSuccess ? Theme.jade : Theme.seal).opacity(0.09), in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous).stroke((feedbackSuccess ? Theme.jade : Theme.seal).opacity(0.32), lineWidth: 0.7))
                    .padding(.horizontal, Theme.Layout.pageInset)
                }

                // 一、基础卷首信息
                SectionLabel("舆图卷首")
                Group2 {
                    VStack(spacing: 10) {
                        labeledField("地图名称", placeholder: "例：1939 欧陆战火 / 我的架空战国", text: $title)
                        Divider2()
                        labeledField("副题简语", placeholder: "一句话概括格局亮点", text: $subtitle)
                        Divider2()
                        labeledField("作者署名", placeholder: "列国制图师", text: $authorName)
                        Divider2()
                        HStack(spacing: 10) {
                            Text("地理分区").font(Theme.body).foregroundStyle(Theme.ink2)
                            Spacer()
                            GameMenuButton(
                                title: "选择地理分区",
                                seal: "域",
                                actions: {
                                    HistoricalRegion.allCases.map { r in
                                        .normal(r.title, selected: region == r) { region = r }
                                    }
                                }
                            ) {
                                HStack(spacing: 4) {
                                    Text(region.title).font(Theme.body).foregroundStyle(Theme.ink)
                                    InkIcon(glyph: .chevronDown, size: 12).foregroundStyle(Theme.ink2)
                                }
                                .padding(.horizontal, 10)
                                .frame(height: 32)
                                .background(Theme.wash.opacity(0.55), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                            }
                        }
                    }
                    .padding(14)
                }
                .padding(.horizontal, Theme.Layout.pageInset)

                // 二、历史年份与纪年
                SectionLabel("历史年份与纪年（公元前填负数）")
                Group2 {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 10) {
                            Text("开局年份").font(Theme.body).foregroundStyle(Theme.ink2)
                            Text(historicalYearText(parsedYear))
                                .font(Theme.caption)
                                .monospacedDigit()
                                .foregroundStyle(Theme.seal)
                            Spacer()
                            TextField("", text: $yearText, prompt: Text("-260 或 1939").foregroundColor(Theme.ink2.opacity(0.6)))
                                .paperField(width: 118)
                                .keyboardType(.numbersAndPunctuation)
                                .multilineTextAlignment(.trailing)
                        }
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(Self.eraPresets) { ep in
                                    let on = parsedYear == ep.year
                                    Button {
                                        GameFeel.shared.tap()
                                        yearText = String(ep.year)
                                        if eraName.isEmpty || Self.eraPresets.contains(where: { $0.eraName == eraName }) {
                                            eraName = ep.eraName
                                        }
                                    } label: {
                                        Text(ep.label)
                                            .font(Theme.caption)
                                            .monospacedDigit()
                                            .foregroundStyle(on ? Theme.tealInk : Theme.ink)
                                            .padding(.horizontal, 9)
                                            .frame(height: 28)
                                            .background(on ? Theme.mark : Theme.wash.opacity(0.55), in: Capsule())
                                            .overlay(Capsule().stroke(on ? Color.clear : Theme.hairline, lineWidth: 0.65))
                                    }
                                    .buttonStyle(PressStyle())
                                }
                            }
                        }
                        Divider2()
                        labeledField("纪年称号", placeholder: "例：天宝十四载 / 战国七雄", text: $eraName)
                        Divider2()
                        VStack(alignment: .leading, spacing: 6) {
                            Text("历史简介").font(Theme.body).foregroundStyle(Theme.ink2)
                            TextField("", text: $descriptionText, prompt: Text("描述本图的世界背景、强权博弈或特色玩法……").foregroundColor(Theme.ink2.opacity(0.6)), axis: .vertical)
                                .font(Theme.body)
                                .foregroundStyle(Theme.ink)
                                .tint(Theme.tealInk)
                                .lineLimit(2...5)
                                .padding(10)
                                .background(Theme.paper2.opacity(0.65), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(Theme.hairline, lineWidth: 0.7))
                        }
                    }
                    .padding(14)
                }
                .padding(.horizontal, Theme.Layout.pageInset)

                // 三、各国名号、政体与领袖配置
                HStack {
                    SectionLabel("列国设定（\(drafts.count) 国）", inset: false)
                    Spacer()
                    if drafts.count < 24 {
                        Button {
                            GameFeel.shared.tap()
                            addDraftNation()
                        } label: {
                            HStack(spacing: 4) {
                                InkIcon(glyph: .plus, size: 12).foregroundStyle(Theme.onAccent)
                                Text("增设一国").font(Theme.caption).foregroundStyle(Theme.onAccent)
                            }
                            .padding(.horizontal, 10)
                            .frame(height: 28)
                            .background(Theme.commandSurface, in: Capsule())
                        }
                        .buttonStyle(PressStyle())
                    }
                }
                .padding(.horizontal, Theme.Layout.sectionInset)

                ForEach($drafts) { $draft in
                    nationDraftCard($draft)
                        .padding(.horizontal, Theme.Layout.pageInset)
                }

                // 四、开局战事开关
                if drafts.count >= 2 {
                    SectionLabel("开局既定战火（轻点切换交战国对）")
                    Group2 {
                        VStack(alignment: .leading, spacing: 8) {
                            let pairs = allNationPairs()
                            ForEach(Array(pairs.prefix(18).enumerated()), id: \.offset) { idx, pair in
                                let key = pairKey(pair.0.id, pair.1.id)
                                let atWar = warPairs.contains(key)
                                Button {
                                    GameFeel.shared.tap()
                                    if atWar { warPairs.remove(key) } else { warPairs.insert(key) }
                                } label: {
                                    HStack(spacing: 8) {
                                        Circle().fill(Names.color(pair.0.color)).frame(width: 9, height: 9)
                                        Text(pair.0.name).font(Theme.body).foregroundStyle(Theme.ink).lineLimit(1).truncationMode(.tail)
                                        Text("⚔").font(Theme.caption).foregroundStyle(atWar ? Theme.seal : Theme.ink2).fixedSize()
                                        Circle().fill(Names.color(pair.1.color)).frame(width: 9, height: 9)
                                        Text(pair.1.name).font(Theme.body).foregroundStyle(Theme.ink).lineLimit(1).truncationMode(.tail)
                                        Spacer(minLength: 4)
                                        Text(atWar ? "开局交战" : "和平")
                                            .font(Theme.caption)
                                            .foregroundStyle(atWar ? Theme.onSemanticFill : Theme.ink2)
                                            .lineLimit(1)
                                            .fixedSize()
                                            .padding(.horizontal, 9)
                                            .padding(.vertical, 3)
                                            .background(atWar ? Theme.seal : Theme.wash, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                                            .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous).strokeBorder(atWar ? Color.clear : Theme.hairline, lineWidth: 0.75))
                                            .layoutPriority(1)
                                    }
                                    .frame(maxWidth: .infinity, minHeight: GiltTokens.Space.minTouch, alignment: .leading)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.giltRow)
                                if idx < min(pairs.count, 18) - 1 { Divider2() }
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                    }
                    .padding(.horizontal, Theme.Layout.pageInset)
                }

                // 五、保存与上传操作
                VStack(spacing: 10) {
                    Button {
                        saveLocallyAndPlay()
                    } label: {
                        PrimaryLabel(title: "保存至本机并直接开玩", symbol: "play.fill")
                    }
                    .buttonStyle(PressStyle())
                    .disabled(uploading || drafts.count < 2)

                    Button {
                        uploadToCloud()
                    } label: {
                        HStack(spacing: 8) {
                            if uploading { InkBusy() }
                            else { InkIcon(glyph: .export, size: 16, weight: 1.7).foregroundStyle(Theme.seal) }
                            Text(uploading ? "正在上传至云端工坊……" : "上传至云端工坊（所有玩家可见）")
                                .font(Theme.serif(15.5))
                                .foregroundStyle(Theme.seal)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                        .background(Theme.paperLight, in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous).stroke(Theme.seal.opacity(0.55), lineWidth: 1.0))
                    }
                    .buttonStyle(PressStyle())
                    .disabled(uploading || drafts.count < 2)
                    .opacity((uploading || drafts.count < 2) ? 0.55 : 1)

                    Button(action: onDismiss) {
                        Text("返回继续绘制")
                            .font(Theme.label)
                            .foregroundStyle(Theme.tealInk)
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                    }
                    .buttonStyle(.giltSubtle)
                }
                .padding(.horizontal, Theme.Layout.pageInset)
                .padding(.top, 4)
            }
            .padding(.bottom, 28)
        }
        .scrollIndicators(.hidden)
        .onAppear {
            guard !initialized else { return }
            initialized = true
            populateFromEditor()
        }
    }

    private func labeledField(_ label: String, placeholder: String, text: Binding<String>) -> some View {
        HStack(spacing: 10) {
            Text(label)
                .font(Theme.body)
                .foregroundStyle(Theme.ink2)
                .frame(width: 68, alignment: .leading)
            TextField("", text: text, prompt: Text(placeholder).foregroundColor(Theme.ink2.opacity(0.55)))
                .font(Theme.body)
                .foregroundStyle(Theme.ink)
                .tint(Theme.tealInk)
                .multilineTextAlignment(.trailing)
        }
    }

    private func nationDraftCard(_ draft: Binding<NationDraft>) -> some View {
        let d = draft.wrappedValue
        let isOpen = expandedNationId == d.id
        let styleLabel = Regimes.styles.first(where: { $0.id == d.styleId })?.label ?? d.styleId
        let cultureLabel = Names.culture[d.culture] ?? d.culture

        return VStack(alignment: .leading, spacing: 0) {
            Button {
                GameFeel.shared.tap()
                withAnimation(Motion.panel) {
                    expandedNationId = isOpen ? nil : d.id
                }
            } label: {
                HStack(spacing: 10) {
                    Circle()
                        .fill(Names.color(d.color))
                        .frame(width: 14, height: 14)
                        .overlay(Circle().stroke(Theme.ink.opacity(0.25), lineWidth: 0.7))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(d.name.isEmpty ? "未命名国家" : d.name)
                            .font(Theme.serif(15))
                            .foregroundStyle(Theme.ink)
                        Text("\(styleLabel) · \(cultureLabel) · \(d.rulerTitle) \(d.rulerName)")
                            .font(Theme.caption)
                            .foregroundStyle(Theme.ink2)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    InkIcon(glyph: .chevronDown, size: 13, weight: 1.7)
                        .foregroundStyle(Theme.ink2)
                        .rotationEffect(.degrees(isOpen ? 180 : 0))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .contentShape(Rectangle())
            }
            .buttonStyle(.giltRow)

            if isOpen {
                Divider2()
                VStack(alignment: .leading, spacing: 10) {
                    labeledField("国家全名", placeholder: "如：秦 / 德意志第三帝国", text: draft.name)
                    Divider2()
                    labeledField("都城名称", placeholder: "如：咸阳 / 柏林", text: draft.capitalName)
                    Divider2()
                    labeledField("执政称谓", placeholder: "皇帝 / 总统 / 首相 / 元首", text: draft.rulerTitle)
                    Divider2()
                    labeledField("领袖姓名", placeholder: "开局执政者姓名", text: draft.rulerName)
                    Divider2()

                    HStack(spacing: 10) {
                        Text("政体样式").font(Theme.body).foregroundStyle(Theme.ink2)
                        Spacer()
                        GameMenuButton(
                            title: "选择政体样式",
                            seal: "制",
                            actions: {
                                availableStyles.map { st in
                                    .normal("\(st.label)（\(Names.polity[st.base] ?? st.base)）", selected: draft.styleId.wrappedValue == st.id) {
                                        draft.styleId.wrappedValue = st.id
                                        if let t = st.title, !t.isEmpty {
                                            draft.rulerTitle.wrappedValue = t
                                        }
                                    }
                                }
                            }
                        ) {
                            HStack(spacing: 4) {
                                Text(styleLabel).font(Theme.body).foregroundStyle(Theme.seal)
                                InkIcon(glyph: .chevronDown, size: 12).foregroundStyle(Theme.ink2)
                            }
                            .padding(.horizontal, 10)
                            .frame(height: 30)
                            .background(Theme.seal.opacity(0.08), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        }
                    }

                    HStack(spacing: 10) {
                        Text("文化体系").font(Theme.body).foregroundStyle(Theme.ink2)
                        Spacer()
                        GameMenuButton(
                            title: "选择文化体系",
                            seal: "文",
                            actions: {
                                Names.cultureIds.map { cid in
                                    .normal(Names.culture[cid] ?? cid, selected: draft.culture.wrappedValue == cid) {
                                        draft.culture.wrappedValue = cid
                                    }
                                }
                            }
                        ) {
                            HStack(spacing: 4) {
                                Text(cultureLabel).font(Theme.body).foregroundStyle(Theme.ink)
                                InkIcon(glyph: .chevronDown, size: 12).foregroundStyle(Theme.ink2)
                            }
                            .padding(.horizontal, 10)
                            .frame(height: 30)
                            .background(Theme.wash.opacity(0.55), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        }
                    }

                    // 旗色快捷选色
                    HStack(spacing: 6) {
                        Text("旗色").font(Theme.caption).foregroundStyle(Theme.ink2)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(Self.colorPalette, id: \.self) { hex in
                                    let on = d.color.uppercased() == hex.uppercased()
                                    Button {
                                        draft.color.wrappedValue = hex
                                    } label: {
                                        Circle()
                                            .fill(Names.color(hex))
                                            .frame(width: 22, height: 22)
                                            .overlay(Circle().stroke(on ? Theme.ink : Color.clear, lineWidth: 2))
                                    }
                                    .buttonStyle(.giltStandard)
                                }
                            }
                        }
                    }

                    if drafts.count > 2 {
                        Button {
                            GameFeel.shared.tap()
                            drafts.removeAll { $0.id == d.id }
                            warPairs = warPairs.filter { !$0.contains(d.id) }
                        } label: {
                            HStack(spacing: 4) {
                                InkIcon(glyph: .trash, size: 12.5).foregroundStyle(Theme.seal)
                                Text("移除此国").font(Theme.caption).foregroundStyle(Theme.seal)
                            }
                        }
                        .buttonStyle(.giltSubtle)
                    }
                }
                .padding(14)
            }
        }
        .background(Theme.paperLight, in: RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous).stroke(Theme.hairline, lineWidth: 0.75))
    }

    private func allNationPairs() -> [(NationDraft, NationDraft)] {
        var out: [(NationDraft, NationDraft)] = []
        guard drafts.count >= 2 else { return out }
        for i in 0..<(drafts.count - 1) {
            for j in (i + 1)..<drafts.count {
                out.append((drafts[i], drafts[j]))
            }
        }
        return out
    }

    private func addDraftNation() {
        let idx = drafts.count
        let hex = Self.colorPalette[idx % Self.colorPalette.count]
        let midLon = (region.lonMin + region.lonMax) * 0.5 + Double((idx % 5) - 2) * (region.lonMax - region.lonMin) * 0.12
        let midLat = (region.latMin + region.latMax) * 0.5 + Double(((idx / 5) % 3) - 1) * (region.latMax - region.latMin) * 0.14
        let id = "n_\(idx + 1)"
        drafts.append(NationDraft(
            id: id,
            name: "第\(idx + 1)国",
            shortName: "第\(idx + 1)",
            color: hex,
            culture: defaultCulture(for: region),
            religion: defaultReligion(for: region),
            styleId: "empire",
            capitalLon: midLon,
            capitalLat: midLat,
            capitalName: "京畿\(idx + 1)",
            anchors: [],
            rulerName: "太祖",
            rulerTitle: "皇帝"
        ))
        expandedNationId = id
    }

    private func populateFromEditor() {
        let user = OnlinePlatform.shared.user
        let nick = user?.nickname.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let uname = user?.username.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        authorName = !nick.isEmpty ? nick : (!uname.isEmpty ? uname : "列国制图师")
        region = editor.historicalRegion

        if let base = editor.activeHistoricalScenario, editor.seeds.isEmpty {
            title = base.title + "（改编）"
            subtitle = base.subtitle
            yearText = String(base.year)
            eraName = base.eraName
            descriptionText = base.description
            drafts = base.nations.map { n in
                NationDraft(
                    id: n.id,
                    name: n.name,
                    shortName: n.shortName,
                    color: n.color,
                    culture: n.culture,
                    religion: n.religion,
                    styleId: n.style,
                    capitalLon: n.capitalLon,
                    capitalLat: n.capitalLat,
                    capitalName: n.capitalName,
                    anchors: n.anchors,
                    rulerName: n.rulerName,
                    rulerTitle: n.rulerTitle
                )
            }
            warPairs = Set(base.openingWars.map { pairKey($0.attackerId, $0.defenderId) })
            expandedNationId = drafts.first?.id
            return
        }

        title = region == .custom ? "我的自绘山河" : "\(region.title) · 自绘剧本"
        subtitle = "由 \(authorName) 亲绘山川与列国格局"
        yearText = "1939"
        eraName = "列国纪元"
        descriptionText = "基于「\(region.title)」精绘地形与自定义列国版图。"

        let provs = editor.map.meta.provinces
        let w = Double(max(1, editor.map.width))
        let h = Double(max(1, editor.map.height))
        var built: [NationDraft] = []

        if !editor.seeds.isEmpty {
            for (i, seedProv) in editor.seeds.enumerated() {
                let capGeo: (lon: Double, lat: Double)
                if provs.indices.contains(seedProv) {
                    capGeo = HistoricalBasemaps.unproject(x: Double(provs[seedProv].x), y: Double(provs[seedProv].y), region: region, width: w, height: h)
                } else {
                    capGeo = ((region.lonMin + region.lonMax) * 0.5, (region.latMin + region.latMax) * 0.5)
                }
                let ownedProvs = editor.owners.indices.filter { editor.owners[$0] == i && $0 != seedProv && provs.indices.contains($0) }
                let step = max(1, ownedProvs.count / 8)
                var anchors: [HistoricalAnchor] = []
                for idx in stride(from: 0, to: ownedProvs.count, by: step).prefix(8) {
                    let pIdx = ownedProvs[idx]
                    let pt = HistoricalBasemaps.unproject(x: Double(provs[pIdx].x), y: Double(provs[pIdx].y), region: region, width: w, height: h)
                    anchors.append(HistoricalAnchor(lon: pt.lon, lat: pt.lat, provinceName: "第\(pIdx + 1)州", weight: 1.0))
                }
                let hex = editor.nationHex(at: i)
                built.append(NationDraft(
                    id: "custom_\(i + 1)",
                    name: "第\(i + 1)势力",
                    shortName: "势\(i + 1)",
                    color: hex,
                    culture: defaultCulture(for: region),
                    religion: defaultReligion(for: region),
                    styleId: "empire",
                    capitalLon: capGeo.lon,
                    capitalLat: capGeo.lat,
                    capitalName: "王都\(i + 1)",
                    anchors: anchors,
                    rulerName: "执政\(i + 1)",
                    rulerTitle: "君主"
                ))
            }
        } else {
            let targetCount = max(2, min(12, editor.nations))
            for i in 0..<targetCount {
                let angle = Double(i) / Double(max(1, targetCount)) * Double.pi * 2.0
                let cx = w * (0.5 + cos(angle) * 0.28)
                let cy = h * (0.5 + sin(angle) * 0.26)
                let geo = HistoricalBasemaps.unproject(x: cx, y: cy, region: region, width: w, height: h)
                built.append(NationDraft(
                    id: "custom_\(i + 1)",
                    name: "第\(i + 1)势力",
                    shortName: "势\(i + 1)",
                    color: Self.colorPalette[i % Self.colorPalette.count],
                    culture: defaultCulture(for: region),
                    religion: defaultReligion(for: region),
                    styleId: "empire",
                    capitalLon: geo.lon,
                    capitalLat: geo.lat,
                    capitalName: "京城\(i + 1)",
                    anchors: [],
                    rulerName: "开国之君",
                    rulerTitle: "皇帝"
                ))
            }
        }
        drafts = built
        expandedNationId = built.first?.id
    }

    private func defaultCulture(for region: HistoricalRegion) -> String {
        switch region {
        case .huaxia, .china: return "chinese"
        case .europe: return "french"
        case .eastAsiaJapan, .japanDetail: return "japanese"
        case .mediterranean: return "roman"
        case .world, .custom: return "chinese"
        }
    }

    private func defaultReligion(for region: HistoricalRegion) -> String {
        switch region {
        case .huaxia, .china: return "confucian"
        case .europe: return "catholic"
        case .eastAsiaJapan, .japanDetail: return "shinto"
        case .mediterranean: return "grecoRoman"
        case .world, .custom: return "chineseFolk"
        }
    }

    private func buildScenario() -> HistoricalScenario {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalTitle = cleanTitle.isEmpty ? "自绘历史舆图" : String(cleanTitle.prefix(56))
        let cleanAuthor = authorName.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalAuthor = cleanAuthor.isEmpty ? "列国制图师" : String(cleanAuthor.prefix(24))
        let cleanSub = subtitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanEra = eraName.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanDesc = descriptionText.trimmingCharacters(in: .whitespacesAndNewlines)

        let nationSpecs: [HistoricalNationSpec] = drafts.enumerated().map { idx, d in
            let st = Regimes.styles.first(where: { $0.id == d.styleId })
            let nName = d.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let safeName = nName.isEmpty ? "第\(idx + 1)国" : nName
            let short = d.shortName.trimmingCharacters(in: .whitespacesAndNewlines)
            let safeShort = short.isEmpty ? String(safeName.prefix(2)) : short
            let cap = d.capitalName.trimmingCharacters(in: .whitespacesAndNewlines)
            let rName = d.rulerName.trimmingCharacters(in: .whitespacesAndNewlines)
            let rTitle = d.rulerTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            return HistoricalNationSpec(
                id: d.id,
                name: safeName,
                shortName: safeShort,
                color: d.color,
                culture: d.culture,
                religion: d.religion,
                polity: st?.base ?? "Empire",
                style: st?.id ?? "empire",
                capitalLon: d.capitalLon,
                capitalLat: d.capitalLat,
                capitalName: cap.isEmpty ? "\(safeShort)都" : cap,
                anchors: d.anchors,
                rulerName: rName.isEmpty ? "开国之君" : rName,
                rulerTitle: rTitle.isEmpty ? (st?.title ?? "皇帝") : rTitle,
                rulerMilitary: 72,
                rulerAdmin: 72,
                rulerDiplo: 68,
                rulerCharisma: 72,
                rulerTraits: ["Ambitious"]
            )
        }

        var wars: [HistoricalWarSpec] = []
        for pair in allNationPairs() {
            if warPairs.contains(pairKey(pair.0.id, pair.1.id)) {
                wars.append(HistoricalWarSpec(attackerId: pair.0.id, defenderId: pair.1.id, casusBelli: "霸业争雄"))
            }
        }

        let encodedHeights = HistoricalScenarios.encodeHeights(editor.heights)
        let scenarioId = "local_\(Int(Date().timeIntervalSince1970))_\(UInt16.random(in: 1000...9999))"
        return HistoricalScenario(
            id: scenarioId,
            title: finalTitle,
            subtitle: cleanSub.isEmpty ? "\(region.title) · \(nationSpecs.count)国争霸" : cleanSub,
            region: region,
            year: parsedYear,
            eraName: cleanEra.isEmpty ? historicalYearText(parsedYear) : cleanEra,
            description: cleanDesc.isEmpty ? "玩家「\(finalAuthor)」自绘的历史舆图剧本。" : cleanDesc,
            author: finalAuthor,
            isOfficial: false,
            provinceCount: max(nationSpecs.count, min(480, editor.provinces)),
            customHeightsBase64: encodedHeights,
            customProvinceCells: editor.customProvinceCells,
            nations: nationSpecs,
            openingWars: wars,
            openingAlliances: [],
            tags: [region.badge, cleanEra.isEmpty ? "自绘" : cleanEra]
        )
    }

    private func saveLocallyAndPlay() {
        guard drafts.count >= 2 else {
            feedbackSuccess = false
            feedback = "请至少保留 2 个国家后再开玩"
            return
        }
        let sc = buildScenario()
        do {
            try LocalWorkshopStore.save(sc)
            GameFeel.shared.notify(.success)
            onPlayScenario(sc)
        } catch {
            feedbackSuccess = false
            feedback = "保存至本机失败：\(error.localizedDescription)"
            GameFeel.shared.notify(.error)
        }
    }

    private func uploadToCloud() {
        guard drafts.count >= 2 else {
            feedbackSuccess = false
            feedback = "请至少保留 2 个国家后再上传工坊"
            return
        }
        uploading = true
        feedback = nil
        let sc = buildScenario()
        let author = authorName.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            try? LocalWorkshopStore.save(sc)
            do {
                let uploaded = try await OnlinePlatform.shared.uploadWorkshopScenario(sc, authorName: author.isEmpty ? nil : author)
                uploading = false
                feedbackSuccess = true
                feedback = "已发布至云端工坊「\(uploaded.title)」！所有玩家均可在「新世界 → 玩家工坊」中下载游玩。"
                GameFeel.shared.notify(.success)
            } catch {
                uploading = false
                feedbackSuccess = false
                feedback = "云端上传失败（已同步备份至本机自绘）：\(error.localizedDescription)"
                GameFeel.shared.notify(.error)
            }
        }
    }
}

/// v42.1.6 历史剧本全屏舆图详览页（官方真实地理剧本默认接入 `RegionalAtlasView` 细图并支持「地理 / 势力」无损保位切换，切入官方势力图时按需离主线程生成页内 1024px 高清底图；手绘、导入及非官方保留原势力缩放预览与一键开局）。
struct HistoricalScenarioFullPreviewSheet: View {
    private enum PreviewMode: Hashable {
        case geography
        case political
    }

    /// 精确 16:9（1024×576）页内按需高清宽度：与列表 512×288 缩略图长宽比逐位一致、像素量 4×，且不写入 512px 列表内存/磁盘缓存。
    static let hdPreviewWidth: Int = 1024

    let scenario: HistoricalScenario
    let image: UIImage?
    let inputs: PreviewWorld.Inputs?
    let mapIdentityKey: String?
    let onPlay: () -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var previewMode: PreviewMode
    @State private var atlasUnavailable: Bool = false
    @State private var showUnavailableNotice: Bool = false
    @State private var scale: CGFloat = 1.0
    @State private var offset: CGSize = .zero
    @State private var gestureStartScale: CGFloat? = nil
    @State private var gestureStartOffset: CGSize? = nil
    @State private var politicalPinching: Bool = false
    @State private var politicalDirty: Bool = false
    @State private var pendingPoliticalSync: Bool = false
    @State private var atlasFocus: RegionalAtlasCameraFocus? = nil
    @State private var atlasSyncToken: UInt64 = 0
    @State private var mapViewportSize: CGSize = .zero
    @State private var hdImage: UIImage? = nil
    @State private var hdCompletedKey: String? = nil
    @State private var hdRenderingKey: String? = nil

    private var canShowGeography: Bool {
        scenario.usesRegionalCoastline
    }

    init(
        scenario: HistoricalScenario,
        image: UIImage?,
        inputs: PreviewWorld.Inputs? = nil,
        mapIdentityKey: String? = nil,
        onPlay: @escaping () -> Void
    ) {
        self.scenario = scenario
        self.image = image
        self.inputs = inputs
        self.mapIdentityKey = mapIdentityKey
        self.onPlay = onPlay
        _previewMode = State(initialValue: scenario.usesRegionalCoastline ? .geography : .political)
    }

    private var showingGeography: Bool {
        canShowGeography && !atlasUnavailable && previewMode == .geography
    }

    // Source years describe the political reference only. The opening date
    // above and the terrain underneath have independent sources.
    private var politicalSourceNote: String {
        let year: Int
        switch scenario.id {
        case "china_1931": year = 1930
        case "china_1937", "ww2_eve_1936", "ww2_europe_1939", "barbarossa_1941": year = 1938
        case "ww2_asia_1941", "pacific_1941": year = 1945
        case "coldwar_1950": year = 1960
        case "modern_2025": year = 2010
        case "ww1_1914": return "现代岸线 · 部分边界缺少 1914 年资料，扩区留白不表示中立"
        case "europe_1944": return "现代岸线 · 1944 年战场按剧本示意，实际控制线随战局变化"
        default: return "现代岸线 · 疆域按剧本设定示意"
        }
        switch scenario.id {
        case "ww2_asia_1941":
            return "1941 年亚太开局 · 13 方，政区底图参考 \(year) 年，战线为推定"
        case "pacific_1941":
            return "1941 年太平洋开局 · 14 方，岛屿归属按剧本推定，政区底图参考 \(year) 年"
        default:
            return "现代岸线 · 政区参考 \(year) 年资料，开局控制范围为推定"
        }
    }

    private var expectedHDKey: String {
        if let mapIdentityKey, !mapIdentityKey.isEmpty {
            return "\(scenario.id)|\(mapIdentityKey)"
        }
        let resolvedTier = inputs.map { ScenarioMapInputIdentity.tier(forMeshCellCount: $0.grid.points.count) }
            ?? NativeHost.selectedResolutionTier
        return "\(scenario.id)|\(HistoricalThumbnailCache.cacheKey(for: scenario, width: Self.hdPreviewWidth, tier: resolvedTier))"
    }

    private var hdTaskTrigger: String {
        guard !showingGeography,
              canShowGeography,
              scenario.customCoverFilename == nil,
              inputs != nil else { return "" }
        return expectedHDKey
    }

    private var displayedPoliticalImage: UIImage? {
        if let hdImage, hdCompletedKey == expectedHDKey {
            return hdImage
        }
        return image
    }

    private var politicalImageAspect: CGFloat {
        if let current = displayedPoliticalImage, current.size.width > 0, current.size.height > 0 {
            return current.size.width / current.size.height
        }
        return 1600.0 / 900.0
    }

    private var regionProjectionAspect: CGFloat? {
        if let aspect = atlasFocus?.aspect, aspect > 0 {
            return aspect
        }
        guard canShowGeography,
              let projection = RegionalProjection(region: scenario.region),
              projection.aspect > 0 else { return nil }
        return CGFloat(projection.aspect)
    }

    private func politicalImageFitSize(in size: CGSize) -> CGSize {
        guard size.width > 0, size.height > 0 else { return .zero }
        let imgAspect = politicalImageAspect
        let fitH = min(size.width / imgAspect, size.height)
        return CGSize(width: fitH * imgAspect, height: fitH)
    }

    private func politicalBasePixelsPerUnit(in size: CGSize, regionAspect: CGFloat) -> CGFloat {
        let fit = politicalImageFitSize(in: size)
        guard fit.height > 0, regionAspect > 0 else { return 0 }
        // 与 RegionalPlayfield.point(lon:lat:width:height:) 保持一致：等比居中放入 1600×900 势力底图。
        let kNorm = min(politicalImageAspect / regionAspect, 1.0)
        return fit.height * kNorm
    }

    private func clampedPoliticalOffset(_ raw: CGSize, scale targetScale: CGFloat, in size: CGSize) -> CGSize {
        guard size.width > 0, size.height > 0 else { return .zero }
        if targetScale <= 1.01 { return .zero }
        let fit = politicalImageFitSize(in: size)
        let scaledW = fit.width * targetScale
        let scaledH = fit.height * targetScale
        let dx = max(0, (scaledW - size.width) * 0.5 + 24)
        let maxY = max(0, (scaledH - size.height) * 0.5 + 48)
        let minY = -max(0, (scaledH - size.height) * 0.5 + 72)
        return CGSize(
            width: min(dx, max(-dx, raw.width)),
            height: min(maxY, max(minY, raw.height))
        )
    }

    private func applyPoliticalZoom(
        factor: CGFloat,
        around anchor: CGPoint,
        baseScale: CGFloat,
        baseOffset: CGSize,
        in size: CGSize
    ) {
        let nextScale = min(10.0, max(1.0, baseScale * factor))
        let ratio = baseScale > 0 ? nextScale / baseScale : 1.0
        let x = (anchor.x - size.width * 0.5) * (1.0 - ratio) + baseOffset.width * ratio
        let y = (anchor.y - size.height * 0.5) * (1.0 - ratio) + baseOffset.height * ratio
        scale = nextScale
        offset = clampedPoliticalOffset(CGSize(width: x, height: y), scale: nextScale, in: size)
        politicalDirty = true
    }

    private func syncPoliticalFromAtlas(in size: CGSize) {
        guard let focus = atlasFocus,
              focus.aspect > 0,
              focus.pixelsPerUnit > 0 else {
            pendingPoliticalSync = false
            return
        }
        guard displayedPoliticalImage != nil, size.width > 1, size.height > 1 else {
            pendingPoliticalSync = true
            return
        }
        let basePol = politicalBasePixelsPerUnit(in: size, regionAspect: focus.aspect)
        guard basePol > 0 else { return }
        let nextScale = min(10.0, max(1.0, focus.pixelsPerUnit / basePol))
        let effectiveUnit = basePol * nextScale
        let rawOffset = CGSize(
            width: (focus.aspect * 0.5 - focus.point.x) * effectiveUnit,
            height: (0.5 - focus.point.y) * effectiveUnit
        )
        scale = nextScale
        offset = clampedPoliticalOffset(rawOffset, scale: nextScale, in: size)
        politicalDirty = false
        pendingPoliticalSync = false
    }

    private func syncAtlasFromPolitical(in size: CGSize) {
        guard politicalDirty,
              displayedPoliticalImage != nil,
              let regionAspect = regionProjectionAspect,
              size.width > 1, size.height > 1 else { return }
        let basePol = politicalBasePixelsPerUnit(in: size, regionAspect: regionAspect)
        guard basePol > 0 else { return }
        let effectiveUnit = basePol * scale
        guard effectiveUnit > 0 else { return }
        let centerPoint = CGPoint(
            x: regionAspect * 0.5 - offset.width / effectiveUnit,
            y: 0.5 - offset.height / effectiveUnit
        )
        atlasSyncToken &+= 1
        atlasFocus = RegionalAtlasCameraFocus(
            point: centerPoint,
            pixelsPerUnit: effectiveUnit,
            aspect: regionAspect,
            syncToken: atlasSyncToken
        )
        politicalDirty = false
    }

    private func switchPreviewMode(to mode: PreviewMode) {
        guard previewMode != mode else { return }
        gestureStartScale = nil
        gestureStartOffset = nil
        politicalPinching = false
        switch mode {
        case .political:
            syncPoliticalFromAtlas(in: mapViewportSize)
        case .geography:
            pendingPoliticalSync = false
            syncAtlasFromPolitical(in: mapViewportSize)
        }
        withAnimation(Motion.tap) {
            previewMode = mode
        }
    }

    @MainActor
    private func handleAtlasUnavailable() {
        guard !atlasUnavailable else { return }
        atlasUnavailable = true
        pendingPoliticalSync = false
        previewMode = .political
        showUnavailableNotice = true
    }

    private var previewModeSwitcher: some View {
        HStack(spacing: 2) {
            modeSegment(mode: .geography, title: "地理", disabled: atlasUnavailable)
            modeSegment(mode: .political, title: "势力", disabled: displayedPoliticalImage == nil && !atlasUnavailable)
        }
        .padding(.horizontal, 3)
        .frame(height: 44)
        .background(
            Theme.wash,
            in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous)
                .stroke(Theme.hairline, lineWidth: 0.7)
        )
        .fixedSize(horizontal: true, vertical: false)
    }

    private func modeSegment(mode: PreviewMode, title: String, disabled: Bool) -> some View {
        let selected = !disabled && previewMode == mode
        let fg: Color = disabled ? Theme.ink2 : (selected ? Theme.tealInk : Theme.ink)
        let innerRadius = max(6, Theme.Control.cornerControl - 3.5)
        return Button {
            guard !disabled, previewMode != mode else { return }
            GameFeel.shared.tap()
            switchPreviewMode(to: mode)
        } label: {
            HStack(spacing: 4) {
                InkIcon(glyph: mode == .geography ? .region : .strategy, size: 12.5, weight: 1.7)
                    .foregroundStyle(fg)
                Text(title)
                    .font(Theme.caption)
                    .foregroundStyle(fg)
                    .lineLimit(1)
            }
            .padding(.horizontal, 9)
            .frame(minWidth: 44, minHeight: 38)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: innerRadius, style: .continuous)
                        .fill(Theme.mark)
                        .overlay(
                            RoundedRectangle(cornerRadius: innerRadius, style: .continuous)
                                .stroke(Theme.goldRim.opacity(0.65), lineWidth: 0.7)
                        )
                }
            }
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .disabled(disabled)
        .accessibilityLabel(disabled ? "\(title)视图暂不可用" : "切换至\(title)视图")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder
    private func politicalPreviewLayer(viewportSize: CGSize) -> some View {
        let currentImage = displayedPoliticalImage
        let isRenderingHD = (hdRenderingKey == expectedHDKey && hdCompletedKey != expectedHDKey)
        let center = CGPoint(x: viewportSize.width * 0.5, y: viewportSize.height * 0.5)
        let compact = viewportSize.width < 390
        let zoomGesture = MagnifyGesture()
            .onChanged { value in
                guard currentImage != nil else { return }
                if !politicalPinching {
                    gestureStartScale = scale
                    gestureStartOffset = offset
                    politicalPinching = true
                }
                let baseS = gestureStartScale ?? scale
                let baseO = gestureStartOffset ?? offset
                let anchor = CGPoint(
                    x: value.startAnchor.x * viewportSize.width,
                    y: value.startAnchor.y * viewportSize.height
                )
                applyPoliticalZoom(
                    factor: value.magnification,
                    around: anchor,
                    baseScale: baseS,
                    baseOffset: baseO,
                    in: viewportSize
                )
            }
            .onEnded { _ in
                gestureStartScale = nil
                gestureStartOffset = nil
                politicalPinching = false
                if scale <= 1.03 {
                    withAnimation(Motion.tap) {
                        scale = 1.0
                        offset = .zero
                    }
                    politicalDirty = true
                }
            }
        let dragGesture = DragGesture(minimumDistance: 5)
            .onChanged { g in
                guard currentImage != nil, !politicalPinching, scale > 1.01 else { return }
                if gestureStartOffset == nil { gestureStartOffset = offset }
                let base = gestureStartOffset ?? offset
                let raw = CGSize(
                    width: base.width + g.translation.width,
                    height: base.height + g.translation.height
                )
                offset = clampedPoliticalOffset(raw, scale: scale, in: viewportSize)
                politicalDirty = true
            }
            .onEnded { _ in
                if !politicalPinching { gestureStartOffset = nil }
            }

        ZStack {
            Theme.seaColor("warmPaper")
            if let currentImage {
                Image(uiImage: currentImage)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .scaleEffect(scale)
                    .offset(offset)
            } else {
                Text("铺宣勘舆中……").font(Theme.body).foregroundStyle(Theme.onAccent)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .gesture(zoomGesture.simultaneously(with: dragGesture))
        .onTapGesture(count: 2, coordinateSpace: .local) { pt in
            guard currentImage != nil else { return }
            GameFeel.shared.tap()
            withAnimation(Motion.panel) {
                if scale > 1.1 {
                    scale = 1.0
                    offset = .zero
                    politicalDirty = true
                } else {
                    applyPoliticalZoom(
                        factor: 3.0,
                        around: pt,
                        baseScale: scale,
                        baseOffset: offset,
                        in: viewportSize
                    )
                }
            }
        }
        .clipped()
        .overlay(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 2) {
                if canShowGeography {
                    Text(
                        isRenderingHD
                            ? "\(scenario.yearDisplayText) · 势力参考版图 · 高清绘制中…"
                            : "\(scenario.yearDisplayText) · 势力参考版图"
                    )
                    .font(Theme.caption)
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                    Text(politicalSourceNote)
                        .font(Theme.caption)
                        .foregroundStyle(Theme.ink2)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("\(scenario.yearDisplayText) · \(scenario.isOfficial ? "剧本势力预览" : "自绘/导入势力预览")")
                        .font(Theme.caption)
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(Theme.paperLight.opacity(0.94), in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous).stroke(Theme.hairline, lineWidth: 0.65))
            .frame(maxWidth: max(180, viewportSize.width - 20), alignment: .leading)
            .padding(10)
            .allowsHitTesting(false)
        }
        .overlay(alignment: .bottom) {
            if currentImage != nil {
                HStack(alignment: .bottom, spacing: 8) {
                    Text(
                        compact
                            ? "最高 10× · \(String(format: "%.1f×", scale)) · 双击复原"
                            : "双指捏合最高 10× · 当前 \(String(format: "%.1f×", scale)) · 双击复原"
                    )
                    .font(Theme.caption).monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .foregroundStyle(Theme.onAccent)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(GiltTokens.Palette.mapScrim.opacity(0.78), in: Capsule())
                    .allowsHitTesting(false)

                    Spacer(minLength: 4)

                    HStack(spacing: 8) {
                        Button {
                            GameFeel.shared.tap()
                            withAnimation(Motion.tap) {
                                applyPoliticalZoom(
                                    factor: 1.0 / 1.6,
                                    around: center,
                                    baseScale: scale,
                                    baseOffset: offset,
                                    in: viewportSize
                                )
                                if scale <= 1.03 {
                                    scale = 1.0
                                    offset = .zero
                                }
                            }
                        } label: {
                            InkIcon(glyph: .minus, size: 13.5, weight: 1.8)
                                .foregroundStyle(Theme.ink)
                                .frame(width: 44, height: 44)
                                .background(Theme.paperLight.opacity(0.95), in: Circle())
                                .overlay(Circle().stroke(Theme.hairline, lineWidth: 0.7))
                                .contentShape(Circle())
                        }
                        .buttonStyle(PressStyle())
                        .accessibilityLabel("缩小势力预览")

                        Button {
                            GameFeel.shared.tap()
                            withAnimation(Motion.tap) {
                                applyPoliticalZoom(
                                    factor: 1.6,
                                    around: center,
                                    baseScale: scale,
                                    baseOffset: offset,
                                    in: viewportSize
                                )
                            }
                        } label: {
                            InkIcon(glyph: .plus, size: 13.5, weight: 1.8)
                                .foregroundStyle(Theme.ink)
                                .frame(width: 44, height: 44)
                                .background(Theme.paperLight.opacity(0.95), in: Circle())
                                .overlay(Circle().stroke(Theme.hairline, lineWidth: 0.7))
                                .contentShape(Circle())
                        }
                        .buttonStyle(PressStyle())
                        .accessibilityLabel("放大势力预览")
                    }
                }
                .padding(12)
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top) {
                SheetHeader(
                    title: scenario.title,
                    subtitle: "\(scenario.yearDisplayText) · \(scenario.region.title) · \(scenario.nations.count) 列国",
                    seal: historicalRegionSeal(scenario.region)
                )
                Spacer(minLength: 0)
                Button {
                    GameFeel.shared.tap()
                    dismiss()
                } label: {
                    InkIcon(glyph: .close, size: 14, weight: 1.8)
                        .foregroundStyle(Theme.ink2)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel("关闭全屏详览")
                .padding(.trailing, 10)
            }
            .padding(.top, 10)

            EditorialDivider(inset: 0)

            if showUnavailableNotice {
                HStack(spacing: 8) {
                    InkIcon(glyph: .region, size: 13.5, weight: 1.7)
                        .foregroundStyle(Theme.seal)
                    Text("该战区本土地理细图暂不可用，已切回势力预览")
                        .font(Theme.caption)
                        .foregroundStyle(Theme.ink)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    Button {
                        GameFeel.shared.tap()
                        withAnimation(Motion.tap) { showUnavailableNotice = false }
                    } label: {
                        InkIcon(glyph: .close, size: 12, weight: 1.8)
                            .foregroundStyle(Theme.ink2)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityLabel("关闭提示")
                }
                .padding(.leading, Theme.Layout.pageInset)
                .padding(.trailing, 4)
                .background(Theme.wash)
                EditorialDivider(inset: 0)
            }

            GeometryReader { mapProxy in
                ZStack {
                    if canShowGeography && !atlasUnavailable {
                        RegionalAtlasView(
                            scenario: scenario,
                            focus: $atlasFocus,
                            onUnavailable: { handleAtlasUnavailable() }
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .opacity(showingGeography ? 1 : 0)
                        .allowsHitTesting(showingGeography)
                        .accessibilityHidden(!showingGeography)
                    }
                    if !showingGeography {
                        politicalPreviewLayer(viewportSize: mapProxy.size)
                    }
                }
                .onAppear {
                    mapViewportSize = mapProxy.size
                }
                .onChange(of: mapProxy.size) { _, newSize in
                    mapViewportSize = newSize
                    guard !showingGeography else { return }
                    if pendingPoliticalSync, displayedPoliticalImage != nil {
                        syncPoliticalFromAtlas(in: newSize)
                    } else {
                        offset = clampedPoliticalOffset(offset, scale: scale, in: newSize)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            .task(id: hdTaskTrigger) {
                let trigger = hdTaskTrigger
                guard !trigger.isEmpty,
                      hdCompletedKey != trigger,
                      let previewInputs = inputs else { return }
                hdRenderingKey = trigger
                await ScenarioThumbLimiter.shared.acquire()
                if Task.isCancelled {
                    await ScenarioThumbLimiter.shared.release()
                    if hdRenderingKey == trigger { hdRenderingKey = nil }
                    return
                }
                let targetScenario = scenario
                let targetWidth = Self.hdPreviewWidth
                let worker = Task.detached(priority: .utility) {
                    HistoricalThumbnailCache.renderScenario(targetScenario, inputs: previewInputs, width: targetWidth)
                }
                let rendered = await withTaskCancellationHandler(
                    operation: { await worker.value },
                    onCancel: { worker.cancel() }
                )
                await ScenarioThumbLimiter.shared.release()
                if hdRenderingKey == trigger { hdRenderingKey = nil }
                guard !Task.isCancelled, expectedHDKey == trigger else { return }
                if let rendered {
                    hdImage = rendered
                    hdCompletedKey = trigger
                }
            }
            .onChange(of: displayedPoliticalImage != nil) { _, hasImage in
                if hasImage, !showingGeography, pendingPoliticalSync {
                    syncPoliticalFromAtlas(in: mapViewportSize)
                }
            }
            .onChange(of: expectedHDKey) { _, newKey in
                if hdCompletedKey != newKey {
                    hdImage = nil
                    hdCompletedKey = nil
                }
                if hdRenderingKey != newKey {
                    hdRenderingKey = nil
                }
            }
            .onChange(of: scenario.id) { _, _ in
                atlasUnavailable = false
                showUnavailableNotice = false
                previewMode = scenario.usesRegionalCoastline ? .geography : .political
                scale = 1.0
                offset = .zero
                gestureStartScale = nil
                gestureStartOffset = nil
                politicalPinching = false
                politicalDirty = false
                pendingPoliticalSync = false
                atlasFocus = nil
                atlasSyncToken = 0
                hdImage = nil
                hdCompletedKey = nil
                hdRenderingKey = nil
            }

            EditorialDivider(inset: 0)

            HStack(spacing: 8) {
                if canShowGeography {
                    previewModeSwitcher
                }
                if showingGeography {
                    Spacer(minLength: 4)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(scenario.nations.prefix(10)) { n in
                                HStack(spacing: 4) {
                                    Circle().fill(Names.color(n.color)).frame(width: 8, height: 8)
                                    Text(n.shortName.isEmpty ? n.name : n.shortName)
                                        .font(Theme.caption).foregroundStyle(Theme.ink)
                                }
                                .padding(.horizontal, 8).padding(.vertical, 4)
                                .background(Theme.paperLight, in: Capsule())
                                .overlay(Capsule().stroke(Theme.hairline, lineWidth: 0.65))
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                Button {
                    GameFeel.shared.scrollOpen()
                    onPlay()
                } label: {
                    Text("开启推演")
                        .font(Theme.serif(15))
                        .foregroundStyle(Theme.onAccent)
                        .padding(.horizontal, 16)
                        .frame(minWidth: 44, minHeight: 44)
                        .background(Theme.commandSurface, in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                }
                .buttonStyle(PressStyle())
                .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.horizontal, Theme.Layout.pageInset)
            .padding(.vertical, 8)
            .background(Theme.paper)
        }
    }
}
