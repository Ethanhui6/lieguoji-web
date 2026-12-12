import SwiftUI
import CoreText
import UniformTypeIdentifiers
import LieguojiCore

@main struct LieguojiApp: App {
    init() {
        CrashBreadcrumb.install()
        AppAppearanceMode.migrateDefaultIfNeeded()
        Theme.registerBundledFonts()
        let barFont = UIFont(name: Theme.fontName, size: 17) ?? .systemFont(ofSize: 17, weight: .semibold)
        let segFont = UIFont(name: GiltTokens.uiMediumFont, size: 13.5) ?? .systemFont(ofSize: 13.5, weight: .medium)
        UISegmentedControl.appearance().setTitleTextAttributes([.font: segFont], for: .normal)
        UINavigationBar.appearance().titleTextAttributes = [.font: barFont]
        // 后台异步预热宣纸 256px 纹理、核心 Phosphor 矢量路径与 1:10m 真实历史地理图集（优先热更新包，回退内置包）。
        // v12.0.0：同步先登记图集目录，保证玩家启动 0.2 秒内点进剧本时 ensureAtlasLoaded() 100% 命中真实 GIS 底图！
        let initialAtlasURL = HotPackManager.bestAtlasDirectoryURL()
            ?? Bundle.main.url(forResource: "HistoricalAtlas", withExtension: nil)
        HistoricalBasemaps.setBoundsDiscardLogger { msg in
            CrashBreadcrumb.mark("gis.discard.\(msg)")
        }
        if let initialAtlasURL {
            HistoricalBasemaps.registerDefaultAtlasDirectory(initialAtlasURL)
        }
        Task { @MainActor in
            _ = HotPackManager.shared
        }
        DispatchQueue.global(qos: .utility).async {
            MemorialPaper.prewarm()
            PhosphorPathCache.prewarmCore()
            let activeTier = NativeHost.selectedResolutionTier
            if let atlasURL = initialAtlasURL {
                HistoricalBasemaps.loadAtlasDirectory(atlasURL, forTier: activeTier)
            }
            // v16.3.0 / v38.9.2 启动后台静默预热建世拓扑网格与目录（与玩家点击共享单飞加载，绝不重复占内存）。
            _ = try? NativeHost.loadCreationInputs(tier: activeTier)
        }
    }
    @AppStorage(AppAppearanceMode.storageKey) private var appearanceRaw: String = AppAppearanceMode.obsidian.rawValue
    var body: some Scene {
        let mode = AppAppearanceMode(rawValue: appearanceRaw) ?? .obsidian
        WindowGroup {
            RootView()
                .font(Theme.body)
                .preferredColorScheme(mode.colorScheme)
                .overlay {
                    AppearanceInkRippleOverlay(triggerKey: appearanceRaw)
                }
        }
    }
}

/// 轻量化 120Hz 墨滴破屏昼夜切换涟漪（激活 `InkSpreadShape` + `ink-drop-circular-theme-flip` 平滑扩张，零离屏模糊）。
private struct AppearanceInkRippleOverlay: View {
    let triggerKey: String
    @State private var active = false
    @State private var progress: CGFloat = 0
    @State private var rippleGen = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if active {
                GeometryReader { geo in
                    let maxDiameter = hypot(geo.size.width, geo.size.height) * 1.38
                    let p = min(1.0, max(0.0, progress))
                    let smooth = p * p * (3.0 - 2.0 * p)
                    let grow = min(1.0, p * (0.55 + 0.45 * smooth))
                    let d = max(28, maxDiameter * grow)
                    let fade = max(0, 1.0 - p)
                    ZStack {
                        GiltTokens.Palette.bar
                            .opacity(fade * 0.28)
                            .clipShape(InkSpreadShape(progress: grow))
                            .ignoresSafeArea()
                        InkSpreadShape(progress: grow)
                            .stroke(GiltTokens.Palette.gold.opacity(fade * 0.85), lineWidth: 1.4)
                            .frame(width: d, height: d)
                        Circle()
                            .strokeBorder(GiltTokens.Palette.teal.opacity(fade * 0.46), lineWidth: 0.9)
                            .frame(width: d * 0.84, height: d * 0.84)
                    }
                    .frame(width: geo.size.width, height: geo.size.height)
                }
                .ignoresSafeArea()
                .allowsHitTesting(false)
            }
        }
        .onChange(of: triggerKey) { _, _ in
            GiltHaptics.shared.detent()
            guard !reduceMotion else { return }
            rippleGen &+= 1
            let gen = rippleGen
            progress = 0
            active = true
            withAnimation(.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.50)) {
                progress = 1.0
            }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 520_000_000)
                if rippleGen == gen { active = false }
            }
        }
    }
}

// MARK: - root

struct RootView: View {
    @StateObject private var model = GameModel()
    @State private var checkedUpdateStorage = false
    @ObservedObject private var platform = OnlinePlatform.shared
    @ObservedObject private var hotPack = HotPackManager.shared
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.verticalSizeClass) private var sysVerticalClass
    var body: some View {
        ZStack {
            GiltTokens.Palette.canvas.ignoresSafeArea()
            if let legacy = model.legacyEngine {
                EngineView(host: legacy).frame(width: 1, height: 1).opacity(0.01).allowsHitTesting(false)
            }
            if let map = model.map {
                IsolatedMapHostView(map: map, controller: model.controller, worldID: model.worldID)
                    .equatable()
                    .id(model.worldID)
                    .allowsHitTesting(model.phase == .playing || model.phase == .editing)
                    .ignoresSafeArea()
            }
            // v39.3.9：将所有 UI 覆盖层独立于 Metal MTKView 之外做 GPU 显影转场，并插入 ViewBoundary 切断深层泛型栈防真机 1MB 栈溢出。
            ZStack {
                if model.phase == .founding || model.phase == .generating {
                    ViewBoundary {
                        LaunchOverlayHost(model: model)
                    }
                    .transition(GiltTransitions.exposureOverlay())
                }
                switch model.phase {
                case .splash:
                    EmptyView()
                case .title:
                    ViewBoundary {
                        TitleView(model: model)
                    }
                    .transition(GiltTransitions.exposureOverlay())
                case .generating, .founding:
                    EmptyView()
                case .playing:
                    ViewBoundary {
                        GameView(model: model)
                            .environment(\.verticalSizeClass, model.tourLandscape ? .compact : sysVerticalClass)
                            .opacity(model.replayActive ? 0 : 1)
                            .allowsHitTesting(!model.replayActive)
                    }
                    .transition(GiltTransitions.exposureOverlay())
                case .editing:
                    if let ed = model.editor {
                        ViewBoundary {
                            EditorView(model: model, editor: ed)
                        }
                        .transition(.asymmetric(
                            insertion: .move(edge: .bottom).combined(with: .opacity),
                            removal: .opacity
                        ))
                    }
                }
                if model.phase == .playing && model.replayActive {
                    ViewBoundary {
                        ReplayOverlay(model: model)
                    }
                    .transition(.opacity)
                    .zIndex(50)
                }
                if model.phase == .splash {
                    SplashView(isReady: model.map != nil) {
                        finishSplash()
                    }
                    .transition(GiltTransitions.exposureOverlay())
                    .zIndex(10)
                }
            }
            .animation(GiltMotion.exposureLift, value: model.phase)
        }
        // 退入后台时优雅暂驻服务器并落盘本地；切回前台自动秒级无感续连并恢复推演（同时监听 scenePhase 与 UIApplication 全套生命周期通知，防 iOS 挂起漏触发）。
        .onChange(of: scenePhase) { _, phase in
            if phase == .background, model.phase == .playing { Task { await model.handleAppBackground() } }
            if phase == .active, model.phase == .playing { Task { await model.handleAppForeground() } }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
            if model.phase == .playing { Task { await model.handleAppWillResignActive() } }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
            if model.phase == .playing { Task { await model.handleAppBackground() } }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            if model.phase == .playing { Task { await model.handleAppForeground() } }
        }
        .task { GameFeel.shared.start() }
        // A successful share is not an installation. Wait for a usable foreground screen
        // and a loaded local map, even when the splash animation finishes early.
        .task(id: scenePhase == .active && model.map != nil && (model.phase == .title || model.phase == .playing)) {
            guard !checkedUpdateStorage, scenePhase == .active, model.map != nil,
                  model.phase == .title || model.phase == .playing else { return }
            do { try await Task.sleep(nanoseconds: 900_000_000) } catch { return }
            guard !Task.isCancelled, !platform.downloadingIPA, platform.downloadedIPAURL == nil,
                  IPAStore.sharedURL == nil else { return }
            await IPAStore.cleanAfterLaunch()
            if !Task.isCancelled { checkedUpdateStorage = true }
        }
        // v10.1.0 移除冷启动局域网 UDP 广播与多路空连探测，杜绝开机弹窗与后台抢占带宽；玩家打开算力线路面板时再按需测速。
        // 启动自动检测云端版本、免换包 228MB+ 真实 GIS 典藏热更清单、续签账号会话与腾讯云专属服。
        .task {
            let applied = await platform.bootstrap(manual: false)
            if applied {
                await model.applyCloud()
            } else if platform.server == nil, await CloudConfig.shared.refresh() {
                await model.applyCloud()
            }
            _ = await hotPack.checkManifest(autoPrompt: !platform.showUpdateSheet)
        }
        // 新世界由 Swift 在本机建成，网页引擎只在 Swift 建世界失败、读旧版存档时才按需启动（不再开机预热）。
        .task { await model.loadBackdrop() }
        .sheet(isPresented: $hotPack.showHotUpdateSheet) {
            HotUpdateSheet(hotPack: hotPack) {
                await model.applyCloud()
            }
            .presentationDetents([.fraction(0.86)])
            .presentationCornerRadius(Theme.Control.cornerSheet)
            .presentationBackground { MemorialPaper() }
            .presentationDragIndicator(.hidden)
        }
        .sheet(isPresented: $platform.showUpdateSheet) {
            CloudUpdateSheet(platform: platform)
                .interactiveDismissDisabled(platform.updateInfo?.forceUpdate == true)
                .presentationDetents([.fraction(0.86)])
                .presentationCornerRadius(Theme.Control.cornerSheet)
                .presentationBackground { MemorialPaper() }
                .presentationDragIndicator(.hidden)
        }
        .sheet(isPresented: Binding(get: { model.failure != nil }, set: { if !$0 { model.failure = nil; model.lastLaunchFailure = nil } })) {
            let launchFail = model.lastLaunchFailure
            let canUse60K = launchFail?.tier == .ultra120K && MeshCatalog.isAvailable(.high60K, hotPackRoot: HotPackManager.rootURL)
            let canUse20K = launchFail != nil && launchFail?.tier != .standard20K
            VStack(alignment: .leading, spacing: 14) {
                SheetHeader(title: "出了点问题", subtitle: model.failure, seal: "误")
                if let lf = launchFail, canUse20K {
                    let tierLabel = lf.tier == .ultra120K ? "12 万史诗" : "6 万高精"
                    Text("当前所选为「\(tierLabel)」地图，可改用较低精度立即重试本次开局。")
                        .font(Theme.caption)
                        .foregroundStyle(Theme.ink2)
                        .padding(.horizontal, Theme.Layout.pageInset)
                }
                VStack(spacing: 10) {
                    if canUse60K {
                        SealButton(title: "改用 6 万高精重试") {
                            model.retryLaunchWithDowngradedTier(.high60K)
                        }
                    }
                    if canUse20K {
                        if canUse60K {
                            Button {
                                GameFeel.shared.tap()
                                model.retryLaunchWithDowngradedTier(.standard20K)
                            } label: {
                                Text("改用 2 万标准重试")
                                    .font(Theme.serif(15))
                                    .foregroundStyle(Theme.ink)
                                    .frame(maxWidth: .infinity)
                                    .frame(minHeight: 44)
                                    .background(Theme.paperLight, in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous).stroke(Theme.line, lineWidth: 0.8))
                            }
                            .buttonStyle(PressStyle())
                        } else {
                            SealButton(title: "改用 2 万标准重试") {
                                model.retryLaunchWithDowngradedTier(.standard20K)
                            }
                        }
                    }
                    if canUse20K {
                        Button {
                            GameFeel.shared.tap()
                            model.failure = nil
                            model.lastLaunchFailure = nil
                        } label: {
                            Text("知道了")
                                .font(Theme.label)
                                .foregroundStyle(Theme.ink2)
                                .frame(maxWidth: .infinity)
                                .frame(minHeight: 44)
                        }
                        .buttonStyle(.giltStandard)
                    } else {
                        SealButton(title: "知道了") {
                            model.failure = nil
                            model.lastLaunchFailure = nil
                        }
                    }
                }
                .padding(.horizontal, Theme.Layout.pageInset)
            }
            .padding(.bottom, 24)
            .background(MemorialPaper().ignoresSafeArea())
            .presentationDetents([.medium]).presentationCornerRadius(Theme.Control.cornerSheet).presentationBackground { MemorialPaper() }.presentationDragIndicator(.hidden).font(Theme.section)
        }
    }

    private func finishSplash() {
        guard model.phase == .splash else { return }
        model.controller.interactive = false
        model.controller.drifting = false
        // v39.3.9：开屏背景地图直接就绪显影（reveal = 1），彻底淘汰 7 秒白纸噪声展卷卡顿与过渡黑/白闪屏。
        model.controller.reveal = 1
        model.controller.endReveal()
        CrashBreadcrumb.mark("title")
        withAnimation(GiltMotion.exposureLift) {
            model.phase = .title
        }
        if ShotTour.on {
            Task { @MainActor in
                while model.map == nil {
                    try? await Task.sleep(nanoseconds: 40_000_000)
                }
                await ShotTour.start(model)
            }
        }
    }
}

// MARK: - launch

extension View {
    /// Rises into place after `delay` once `on` turns true.
    func rise(_ on: Bool, _ delay: Double) -> some View {
        opacity(on ? 1 : 0).offset(y: on ? 0 : 24)
            .animation(Motion.panel.delay(delay), value: on)
    }
}

/// Characters set top to bottom (a scroll's inscription).
struct VerticalText: View {
    let text: String; let size: CGFloat
    init(_ text: String, size: CGFloat) { self.text = text; self.size = size }
    var body: some View {
        VStack(spacing: size * 0.08) {
            ForEach(Array(text.enumerated()), id: \.offset) { _, ch in
                if "，；。".contains(ch) { Color.clear.frame(width: size, height: size * 0.45) } else { Text(String(ch)).font(Theme.kai(size)) }
            }
        }
    }
}

struct PrimaryLabel: View {
    let title: String; let symbol: String
    var body: some View {
        GameActionLabel(title: title, symbol: symbol)
            .font(GiltTokens.Typography.numeral(15.5))
            .tracking(1.4)
            .frame(maxWidth: .infinity).frame(minHeight: 48).padding(.horizontal, 18)
            .foregroundStyle(GiltTokens.Palette.amberInk)
            .background(GiltTokens.Palette.goldMetallicGradient, in: Capsule())
            .overlay(Capsule().strokeBorder(GiltTokens.Palette.onAccent.opacity(0.38), lineWidth: 0.85))
    }
}
struct SecondaryLabel: View {
    let title: String; let symbol: String
    var body: some View {
        GameActionLabel(title: title, symbol: symbol)
            .font(Theme.sans(14.5, weight: .regular))
            .tracking(0.6)
            .frame(maxWidth: .infinity).frame(minHeight: 44).padding(.horizontal, 16)
            .foregroundStyle(GiltTokens.Palette.ink)
            .background(GiltTokens.Palette.surfaceRaised, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous).stroke(GiltTokens.Palette.hairline, lineWidth: 1.0))
    }
}

private struct ObsidianMistGlassModifier<S: InsettableShape>: ViewModifier {
    let shape: S
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let rim = LinearGradient(
            colors: colorScheme == .dark
                ? [Theme.glassHighlight, Theme.cloudGlassStroke.opacity(0.45), Theme.cloudGlassStroke.opacity(0.8)]
                : [Theme.glassHighlight, Theme.cloudGlassStroke],
            startPoint: .top,
            endPoint: .bottom
        )
        content
            .background {
                ZStack {
                    shape.fill(.ultraThinMaterial)
                    shape.fill(Theme.cloudGlass)
                }
                .shadow(color: colorScheme == .dark ? GiltTokens.Palette.mapScrim.opacity(0.45) : Theme.shadowLift, radius: colorScheme == .dark ? 14 : 10, y: colorScheme == .dark ? 5 : 3)
            }
            .overlay(shape.strokeBorder(rim, lineWidth: colorScheme == .dark ? 0.9 : 0.75).allowsHitTesting(false))
    }
}

extension View {
    /// UI 3.1 悬浮光学玻璃舱（浅色 Gilt Frontispiece 素霜微影 / 深色 Obsidian Mist 零脏影 1pt 高光描边）。
    func glass<S: InsettableShape>(_ shape: S) -> some View {
        modifier(ObsidianMistGlassModifier(shape: shape))
    }
}

/// 顶栏的圆钮：严守 44×44pt（与左上角日期胶囊绝对等高对齐），毛笔图标居中，选中态温和转朱不刺眼。
struct CircleIcon: View {
    var symbol: String = ""
    var glyph: InkGlyph? = nil
    var active = false
    var tint: Color? = nil
    var size: CGFloat = Theme.Control.topHeight
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        let accentColor = tint ?? Theme.seal
        let iconSize: CGFloat = size < 40 ? 16.5 : 19
        ZStack {
            if let glyph {
                InkIcon(glyph: glyph, size: iconSize, weight: active ? 1.95 : 1.7, filled: active,
                        accent: (active || tint != nil) ? accentColor.opacity(0.24) : nil)
                    .id(glyph)
                    .transition(.asymmetric(
                        insertion: .scale(scale: 0.72).combined(with: .opacity),
                        removal: .scale(scale: 0.82).combined(with: .opacity)
                    ))
            } else {
                InkIcon(glyph: GameActionLabel.glyph(for: symbol) ?? .edict, size: iconSize, weight: 1.7, filled: active)
            }
        }
        .foregroundStyle((active || tint != nil) ? accentColor : Theme.ink)
        .frame(width: size, height: size)
        .glass(Circle())
        .overlay(Circle().inset(by: 2.5).strokeBorder(active ? accentColor.opacity(0.58) : Color.clear, lineWidth: 1.1))
        .contentShape(Circle())
        .animation(Motion.tap, value: glyph)
        .animation(Motion.tap, value: active)
    }
}

/// 卡片内统一的典籍方润关闭按钮（4pt 细金框、触控区严格满足 Apple HIG 44×44pt，带弹簧回弹与轻触觉）。
struct CardCloseButton: View {
    let action: () -> Void
    var body: some View {
        Button {
            action()
        } label: {
            PhosphorIcon(glyph: .close, size: 12.5, weight: .light)
                .foregroundStyle(GiltTokens.Palette.ink)
                .frame(width: 32, height: 32)
                .background(GiltTokens.Palette.wash, in: Circle())
                .overlay(
                    Circle()
                        .strokeBorder(GiltTokens.Palette.hairline, lineWidth: 1.0)
                )
                .frame(width: GiltTokens.Space.minTouch, height: GiltTokens.Space.minTouch)
                .contentShape(Rectangle())
        }
        .buttonStyle(.giltSubtle)
        .accessibilityLabel("关闭")
    }
}

/// 顶栏微钮按压反馈（代理至 `GiltSpringButtonStyle(.subtle)`，统一弹簧与触觉手感）。
struct InkPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        GiltSpringButtonStyle(variant: .subtle).makeBody(configuration: configuration)
    }
}

/// 顶栏的战事：交叉的戈与战争数。新开一场战争时戈一跳、朱圈一荡（v11.0.0 移除常驻 `.repeatForever` 动画，地图静止时彻底休眠 0fps）。
struct WarCount: View {
    let count: Int
    var compact: Bool = false
    @State private var bump = false
    @State private var ring = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        HStack(spacing: 3) {
            InkIcon(glyph: .war, size: 14, weight: 2.0, accent: Theme.seal.opacity(0.55))
                .scaleEffect(bump ? 1.32 : 1).rotationEffect(.degrees(bump ? -10 : 0))
                .background {
                    Circle().stroke(Theme.seal.opacity(ring ? 0 : 0.6), lineWidth: 1.2).scaleEffect(ring ? 2.2 : 0.6)
                }
            Text(compact ? "\(count)战" : "\(count)场战争").font(Theme.kai(13)).monospacedDigit().lineLimit(1).fixedSize()
                .contentTransition(.numericText()).animation(Motion.tap, value: count)
        }
        .foregroundStyle(Theme.seal)
        .onChange(of: count) { old, new in
            guard new > old, !reduceMotion else { return }
            ring = false
            withAnimation(Motion.stamp) { bump = true }
            withAnimation(Motion.reveal) { ring = true }
            Task { try? await Task.sleep(nanoseconds: 220_000_000); withAnimation(Motion.tap) { bump = false } }
        }
    }
}

struct TabButton: View {
    let symbol: String; let title: String
    var icon: UIImage? = nil
    var glyph: InkGlyph? = nil
    var active = false
    var marker: Namespace.ID? = nil
    var flexible = true
    var compact = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(spacing: compact ? 1.5 : 2) {
                if let glyph {
                    InkIcon(glyph: glyph, size: compact ? 16 : 17.5, weight: active ? 2.0 : 1.55, filled: active,
                            accent: active ? GiltTokens.Palette.goldDeep.opacity(0.28) : GiltTokens.Palette.secondary.opacity(0.14))
                        .scaleEffect(active ? 1.09 : 1.0)
                        .offset(y: active ? -1.0 : 0)
                        .animation(GiltMotion.primarySpring, value: active)
                }
                else if let icon { Image(uiImage: icon).resizable().interpolation(.high).scaledToFit().frame(width: compact ? 16 : 17.5, height: compact ? 16 : 17.5) }
                else { InkIcon(glyph: GameActionLabel.glyph(for: symbol) ?? .edict, size: compact ? 16 : 17.5, weight: active ? 2.0 : 1.55, filled: active) }
                Text(title).font(Theme.kai(compact ? 9.8 : 10.2)).lineLimit(1)
            }
            .foregroundStyle(active ? GiltTokens.Palette.goldDeep : GiltTokens.Palette.secondary)
            .frame(maxWidth: flexible ? .infinity : (compact ? 44 : 50)).frame(height: compact ? 38 : 42)
            .background {
                // Liquid Glass Floating Tab Bar 选中香槟镜片
                if active, let marker {
                    Capsule()
                        .fill(GiltTokens.Palette.mark)
                        .overlay(
                            Capsule()
                                .strokeBorder(GiltTokens.Palette.selectedGlassRim, lineWidth: 0.9)
                        )
                        .padding(.horizontal, compact ? 1 : 2)
                        .padding(.vertical, 1.5)
                        .matchedGeometryEffect(id: "tab", in: marker)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(PressStyle())
    }
}

// MARK: - panels

private struct InSidePanelKey: EnvironmentKey { static let defaultValue = false }
private struct HasBackBarKey: EnvironmentKey { static let defaultValue = false }
private struct SidePanelCloseKey: EnvironmentKey { static let defaultValue: (() -> Void)? = nil }
private struct PanelSubPageKey: EnvironmentKey { static let defaultValue: PanelSubPageStore? = nil }
extension EnvironmentValues {
    /// 横屏右侧悬浮奏折内：隐藏底部弹窗拖拽手柄，由面板顶栏统一提供返回与关闭按钮。
    var inSidePanel: Bool {
        get { self[InSidePanelKey.self] }
        set { self[InSidePanelKey.self] = newValue }
    }
    /// 当前页面上方已由 `GameView` 提供固定返回导航栏时，隐藏页内重复拖拽条。
    var hasBackBar: Bool {
        get { self[HasBackBarKey.self] }
        set { self[HasBackBarKey.self] = newValue }
    }
    /// 横屏侧栏顶层页面内嵌关闭回调（v38.9.3 起由 `GameSidePanelOverlay` 顶部常驻锚点栏统一承载）。
    var sidePanelClose: (() -> Void)? {
        get { self[SidePanelCloseKey.self] }
        set { self[SidePanelCloseKey.self] = newValue }
    }
    /// 二级子页顶栏代理（当 `hasBackBar == true` 时由子页复用外部返回栏，杜绝双层返回栏）。
    var panelSubPage: PanelSubPageStore? {
        get { self[PanelSubPageKey.self] }
        set { self[PanelSubPageKey.self] = newValue }
    }
}

/// v38.9.3：统一加载叠层宿主——严禁外层 `.ignoresSafeArea()` 吃掉系统顶部安全区，
/// 由内部各视图仅对纯装饰背景层全屏铺满，确保右上角「返回标题 / 跳过展卷」稳居灵动岛与刘海之下。
private struct LaunchOverlayHost: View {
    @ObservedObject var model: GameModel

    var body: some View {
        ZStack {
            if model.launchStore.backdrop != nil {
                LaunchingBackdropView(
                    launchStore: model.launchStore,
                    controller: model.controller,
                    ocean: model.controller.display.ocean,
                    onEnterMap: { model.beginInkReveal() },
                    onPinBriefing: { model.pinLaunchBriefing() },
                    onCancel: { model.cancelGeneration() },
                    onDowngrade: { tier in model.retryLaunchWithDowngradedTier(tier) }
                )
                .allowsHitTesting(model.phase == .founding && !model.launchStore.revealStarted)
                .transition(.opacity)
            }
            if model.phase == .generating {
                GeneratingView(
                    launchStore: model.launchStore,
                    onCancel: { model.cancelGeneration() }
                )
                .transition(.opacity)
            } else if model.phase == .founding,
                      !(ShotTour.showLoadingChrome && model.launchStore.backdrop != nil),
                      model.launchStore.revealStarted || model.launchStore.backdrop == nil || ShotTour.on {
                FoundingView(
                    controller: model.controller,
                    launchStore: model.launchStore,
                    cancel: { model.cancelGeneration() },
                    onDowngrade: { tier in model.retryLaunchWithDowngradedTier(tier) }
                )
                .transition(.opacity)
            }
        }
    }
}

/// 宣纸面板顶部拖拽手柄（隐藏系统指示条后的统一物理暗示，居中暖墨细条；在横屏侧栏或二级返回栏下方自动隐去，杜绝双层抬头错乱）。
struct SheetGrabber: View {
    @Environment(\.inSidePanel) private var inSidePanel
    @Environment(\.hasBackBar) private var hasBackBar
    var bend: CGFloat = 0
    var body: some View {
        if !inSidePanel && !hasBackBar {
            BrassGrabberShape(bend: bend)
                .stroke(GiltTokens.Palette.border, style: StrokeStyle(lineWidth: 4.2, lineCap: .round, lineJoin: .round))
                .frame(width: 38, height: 7)
                .frame(maxWidth: .infinity)
                .padding(.top, 10).padding(.bottom, 3)
                .accessibilityHidden(true)
        }
    }
}

/// Gilt Frontispiece 统一典籍页头（委托 `GiltNavBar`，彻底消除旧版左盾右印双标叠压割裂）。
struct SheetHeader: View {
    let title: String
    var subtitle: String?
    var color: Color?
    var seal: String = "阅"
    var showGrabber = true
    var body: some View {
        GiltNavBar(
            title: title,
            subtitle: subtitle,
            accentBar: color,
            showEmblem: color == nil,
            showGrabber: showGrabber
        )
    }
}

/// 非泛型 SwiftUI 视图边界：切断巨型嵌套 `some View` 泛型类型树与动态 `___chkstk_darwin` 栈分配，
/// 让 SwiftUI AttributeGraph 在独立浅栈帧中求值子视图，彻底规避 iOS 真机 1 MB 主线程栈溢出。
struct ViewBoundary: View {
    private let build: () -> AnyView
    init<V: View>(@ViewBuilder _ content: @escaping () -> V) {
        self.build = { AnyView(content()) }
    }
    var body: some View { build() }
}

/// Gilt Frontispiece 精装书页分组容器（4pt 典籍方润圆角 + 1pt 发丝边，零嵌套阴影）。
/// 非泛型设计：同时切断内页向父视图传播的巨型 `ModifiedContent` 泛型类型膨胀。
struct Group2: View {
    private let showTopRule: Bool
    private let showBottomRule: Bool
    private let content: AnyView
    init<Content: View>(showTopRule: Bool = true, showBottomRule: Bool = true, @ViewBuilder content: () -> Content) {
        self.showTopRule = showTopRule
        self.showBottomRule = showBottomRule
        self.content = AnyView(content())
    }
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: GiltTokens.Radius.card, style: .continuous)
        VStack(spacing: 0) {
            content
        }
        .background(GiltTokens.Palette.surfaceRaised, in: shape)
        .clipShape(shape)
        .overlay(
            shape.strokeBorder(GiltTokens.Palette.cardTopRim, lineWidth: 0.95)
                .allowsHitTesting(false)
        )
        .giltCardAppear(delay: 0.02, offsetY: 8)
    }
}

/// A docket line: clean editorial row with Phosphor light icon, muted ink label, and crisp right-aligned value.
struct Row: View {
    let label: String; let value: String
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 16) {
                HStack(spacing: 9) { Glyph.icon(label, fallback: .edict); Text(label).font(Theme.sans(14)).foregroundStyle(Theme.ink2) }.fixedSize()
                Spacer(minLength: 14)
                EditorialValueText(value, size: 15, color: Theme.ink)
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 9) { Glyph.icon(label, fallback: .edict); Text(label).font(Theme.sans(14)).foregroundStyle(Theme.ink2) }
                Text(value).font(Theme.sans(14.5)).foregroundStyle(Theme.ink).monospacedDigit().fixedSize(horizontal: false, vertical: true)
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minHeight: 24).padding(.horizontal, 4).padding(.vertical, 13)
        .accessibilityElement(children: .combine)
    }
}

struct Divider2: View { var body: some View { Rectangle().fill(Theme.hairline).frame(height: 0.75).padding(.horizontal, 4) } }

struct NationChip: View {
    let map: WorldMap; let nation: Int
    var body: some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 3.5, style: .continuous).fill(nation >= 0 && nation < map.meta.nations.count ? Names.color(map.meta.nations[nation].color) : Theme.ink2.opacity(0.45)).frame(width: 12, height: 12)
            Text(nation >= 0 && nation < map.meta.nations.count ? map.meta.nations[nation].name : "无主").font(Theme.section).foregroundStyle(Theme.ink)
        }
    }
}

/// Installed version and build (CFBundleShortVersionString / CFBundleVersion), so a sideloaded build can be identified.
enum AppVersion {
    static var text: String {
        let info = Bundle.main.infoDictionary
        return "版本 \(info?["CFBundleShortVersionString"] as? String ?? "?")（构建 \(info?["CFBundleVersion"] as? String ?? "?")）"
    }
}

