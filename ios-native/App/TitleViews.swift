import SwiftUI
import Combine
import CoreText
import UniformTypeIdentifiers
import LieguojiCore

/// 暖钨丝金徽先起，题字随后落在底纸上，待首帧地图就绪后平滑交接首页（零大图主线程同步解码）。
struct SplashView: View {
    let world: UUID?
    let frameIsVisible: (UUID) -> Bool
    let done: () -> Void
    @State private var revealed = false
    @State private var lineExpanded = false
    @State private var subtitleShown = false
    @State private var waitingForMap = false
    @State private var minBeatDone = false
    @State private var finished = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    static let title = ["列", "國", "紀"]

    private func finishOnce() {
        guard !finished else { return }
        withAnimation(.easeIn(duration: reduceMotion || ShotTour.on ? 0.08 : 0.18)) {
            finished = true
        }
    }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let compact = min(size.width, size.height) < 380 || size.height < 560
            let still = reduceMotion || ShotTour.on
            let shown = revealed || still
            let lineShown = lineExpanded || still
            let subShown = subtitleShown || still

            ZStack {
                GiltTokens.Palette.canvas
                    .ignoresSafeArea()

                // 暖钨丝舞台顶光晕（零大图解码、零离屏模糊）
                RadialGradient(
                    colors: [
                        GiltTokens.Palette.amber.opacity(shown ? 0.16 : 0.0),
                        GiltTokens.Palette.gold.opacity(shown ? 0.055 : 0.0),
                        Color.clear
                    ],
                    center: UnitPoint(x: 0.5, y: compact ? 0.38 : 0.42),
                    startRadius: 12,
                    endRadius: min(360, max(220, size.width * 0.72))
                )
                .ignoresSafeArea()
                .allowsHitTesting(false)

                VStack(spacing: 0) {
                    Spacer(minLength: compact ? 16 : 36)

                    BrassEmblemMark(size: compact ? 62 : 78, glowing: true)
                        .scaleEffect(shown ? 1.0 : 0.94)
                        .opacity(shown ? 1.0 : 0.0)

                    Spacer().frame(height: compact ? 18 : 26)

                    HStack(spacing: compact ? 14 : 20) {
                        ForEach(0..<Self.title.count, id: \.self) { index in
                            Text(Self.title[index])
                                .font(Theme.serif(compact ? 36 : 46))
                                .foregroundStyle(Theme.ink)
                                .giltEntrance(visible: shown, delay: still ? 0 : 0.04 + Double(index) * 0.045,
                                              offsetY: still ? 0 : 6, scale: 1)
                        }
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("列国纪")

                    Spacer().frame(height: compact ? 14 : 18)

                    HStack(spacing: 8) {
                        Rectangle()
                            .fill(LinearGradient(colors: [Color.clear, Theme.goldDeep.opacity(0.85)],
                                                 startPoint: .leading, endPoint: .trailing))
                            .frame(width: compact ? 42 : 54, height: 1.0)
                            .scaleEffect(x: lineShown ? 1 : 0.12, y: 1, anchor: .center)
                        Rectangle()
                            .fill(Theme.goldDeep)
                            .frame(width: 5.5, height: 5.5)
                            .rotationEffect(.degrees(45))
                            .scaleEffect(lineShown ? 1.0 : 0.2)
                        Rectangle()
                            .fill(LinearGradient(colors: [Theme.goldDeep.opacity(0.85), Color.clear],
                                                 startPoint: .leading, endPoint: .trailing))
                            .frame(width: compact ? 42 : 54, height: 1.0)
                            .scaleEffect(x: lineShown ? 1 : 0.12, y: 1, anchor: .center)
                    }
                    .opacity(lineShown ? 1.0 : 0.0)
                    .accessibilityHidden(true)

                    Spacer().frame(height: compact ? 10 : 14)

                    Text("山河万象 · 列国兴衰")
                        .font(Theme.label)
                        .tracking(compact ? 2.2 : 3.4)
                        .foregroundStyle(Theme.ink2)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .opacity(subShown ? 1.0 : 0.0)
                        .offset(y: subShown ? 0 : 5)

                    Spacer(minLength: compact ? 16 : 36)

                    ZStack {
                        if waitingForMap {
                            VStack(spacing: 8) {
                                if still {
                                    Text("正在铺展山河舆图…")
                                        .font(Theme.caption)
                                        .foregroundStyle(Theme.ink2)
                                } else {
                                    BrassPlaybackLine(indeterminate: true)
                                        .frame(width: 120)
                                    Text("正在铺展山河舆图…")
                                        .font(GiltTokens.Typography.meta)
                                        .tracking(1.4)
                                        .foregroundStyle(GiltTokens.Palette.tertiary)
                                }
                            }
                            .transition(.opacity)
                        }
                    }
                    .frame(height: compact ? 34 : 44)
                    .padding(.bottom, compact ? 20 : 38)
                }
                .padding(.horizontal, 20)
                .frame(width: size.width, height: size.height)
                .opacity(finished ? 0 : 1)
            }
        }
        .background(GiltTokens.Palette.canvas.ignoresSafeArea())
        .contentShape(Rectangle())
        .task(id: finished) {
            guard finished else { return }
            do {
                try await Task.sleep(nanoseconds: reduceMotion || ShotTour.on ? 80_000_000 : 180_000_000)
            } catch { return }
            if !Task.isCancelled { done() }
        }
        .onTapGesture {
            GameFeel.shared.tap()
            minBeatDone = true
        }
        // 等待开屏节拍和实际到屏的地图。地图先到或后到都只交接一次。
        .task(id: minBeatDone ? world : nil) {
            guard minBeatDone, let world else { return }
            while !finished && !Task.isCancelled {
                if UIApplication.shared.applicationState == .active, frameIsVisible(world) {
                    finishOnce()
                    return
                }
                do { try await Task.sleep(nanoseconds: 24_000_000) } catch { return }
            }
        }
        .task(id: minBeatDone) {
            guard minBeatDone else { return }
            do { try await Task.sleep(nanoseconds: 420_000_000) } catch { return }
            guard !finished, !Task.isCancelled else { return }
            withAnimation(GiltMotion.fade) { waitingForMap = true }
            // 背景资源损坏时仍保留进入首页的能力。后台挂起不计作前台超时。
            var activeTicks = 0
            while !finished && activeTicks < 50 {
                do { try await Task.sleep(nanoseconds: 100_000_000) } catch { return }
                if UIApplication.shared.applicationState == .active { activeTicks += 1 }
            }
            if !Task.isCancelled { finishOnce() }
        }
        .task {
            if reduceMotion || ShotTour.on {
                revealed = true
                lineExpanded = true
                subtitleShown = true
                do { try await Task.sleep(nanoseconds: 240_000_000) } catch { return }
            } else {
                withAnimation(.easeOut(duration: 0.46)) { revealed = true }
                withAnimation(.easeOut(duration: 0.42).delay(0.14)) { lineExpanded = true }
                withAnimation(.easeOut(duration: 0.34).delay(0.26)) { subtitleShown = true }
                do { try await Task.sleep(nanoseconds: 780_000_000) } catch { return }
            }
            if !Task.isCancelled { minBeatDone = true }
        }
    }
}

/// 120Hz 可插值软羽化水墨显影遮罩（告别刚性矩形卷帘切字，零 `.blur()` 离屏性能开销）。
private struct FeatheredInkReveal: ViewModifier, Animatable {
    var progress: CGFloat
    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let p = max(0, min(1, progress))
        let feather: CGFloat = 0.36
        let lead = p * (1.0 + feather)
        let solidEnd = max(0, min(1, lead - feather))
        let fadeEnd = max(solidEnd + 0.001, min(1, lead))
        return content
            .opacity(Double(min(1.0, p * 1.35)))
            .mask {
                LinearGradient(
                    stops: [
                        .init(color: Theme.ink, location: 0),
                        .init(color: Theme.ink, location: solidEnd),
                        .init(color: Color.clear, location: fadeEnd),
                        .init(color: Color.clear, location: 1.0),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
    }
}

/// A ridge of ink-wash mountains across the bottom of a frame (seeded peaks).
struct InkHills: Shape {
    let seed: Int
    func path(in rect: CGRect) -> Path {
        var p = Path(), x: CGFloat = 0
        let bottom = rect.maxY + 60
        p.move(to: CGPoint(x: 0, y: bottom))
        var s = UInt32(seed &* 2654435761 % 4294967291)
        func next() -> CGFloat { s = s &* 1664525 &+ 1013904223; return CGFloat(s >> 8) / CGFloat(1 << 24) }
        p.addLine(to: CGPoint(x: 0, y: rect.maxY - rect.height * 0.4))
        while x < rect.width {
            let w = rect.width * (0.12 + next() * 0.14), peak = rect.height * (0.45 + next() * 0.55)
            p.addQuadCurve(to: CGPoint(x: x + w, y: rect.maxY - rect.height * (0.25 + next() * 0.3)), control: CGPoint(x: x + w * 0.5, y: rect.maxY - peak * 1.3))
            x += w
        }
        p.addLine(to: CGPoint(x: rect.width, y: bottom)); p.closeSubpath()
        return p
    }
}

/// The app's seal: authentic carved cinnabar seal stamp (「龍」).
struct SealMark: View {
    var size: CGFloat
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.16, style: .continuous)
                .fill(Theme.folioSurface.opacity(0.92))
                .frame(width: size * 1.08, height: size * 1.08)
            Seal(text: "龍", size: size)
        }
    }
}

// MARK: - title

private enum AtlasPlate {
    case pass, hills, meridian

    var glyph: PhosphorGlyph {
        switch self {
        case .pass: return .crown
        case .hills: return .brush
        case .meridian: return .globe
        }
    }

    var accentSeal: String {
        switch self {
        case .pass: return "史"
        case .hills: return "工"
        case .meridian: return "图"
        }
    }
}

/// 首页三大入口的精致鎏金印章徽章：替代旧版简陋折线，三主题对比与圆角完全统一。
private struct AtlasModeCrest: View {
    let plate: AtlasPlate
    let compact: Bool

    var body: some View {
        let side: CGFloat = compact ? 38 : 34
        ZStack {
            RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Theme.gold.opacity(0.18), Theme.goldDeep.opacity(0.06)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous)
                .strokeBorder(Theme.goldRim.opacity(0.85), lineWidth: 0.85)
            PhosphorIcon(glyph: plate.glyph, size: compact ? 18 : 17, weight: .light)
                .foregroundStyle(Theme.goldDeep)
        }
        .frame(width: side, height: side)
        .accessibilityHidden(true)
    }
}

struct TitleView: View {
    @Environment(\.dynamicTypeSize) private var titleTypeSize
    private enum ActiveSheet: Identifiable {
        case create(NewWorldSheet.LaunchMode)
        case mapChart
        case archive
        case settings
        case notes
        case auth
        case hub(String)
        case worlds
        case region

        var id: String {
            switch self {
            case .create(let m): return "create-\(m.rawValue)"
            case .mapChart: return "mapChart"
            case .archive: return "archive"
            case .settings: return "settings"
            case .notes: return "notes"
            case .auth: return "auth"
            case .hub(let tab): return "hub-\(tab)"
            case .worlds: return "worlds"
            case .region: return "region"
            }
        }
    }

    @ObservedObject var model: GameModel
    @State private var activeSheet: ActiveSheet?
    @State private var pendingContinue: String?
    private struct ResumeKey: Equatable {
        let epoch: Int
        let revision: Int
    }
    @State private var resume: (key: ResumeKey, info: TitleSavePreview, image: CGImage?)?
    private var resumeKey: ResumeKey? {
        // 不随抽屉开关清空续玩题签，彻底杜绝点击任何入口时标题背景上下跳动。
        guard model.phase == .title, model.failure == nil, !model.titleSavePending,
              titleScenePhase == .active, model.hasSave else { return nil }
        return ResumeKey(epoch: model.worldEpoch, revision: model.titleSaveRevision)
    }
    @MainActor private func readResume(_ key: ResumeKey?) async {
        guard !Task.isCancelled else { return }
        guard let key else {
            if !model.hasSave { resume = nil }
            return
        }
        if resume?.key == key { return }
        let info = await TitleSavePreview.load(primary: GameModel.saveURL, includeMiniature: true)
        guard !Task.isCancelled, resumeKey == key else { return }
        guard let info else {
            resume = nil
            return
        }
        let image = await Task.detached(priority: .utility) { TitleMapMiniature.decode(info.miniature) }.value
        guard !Task.isCancelled, resumeKey == key else { return }
        resume = (key, info, image)
    }
    @State private var importing = false
    @State private var createDetent: PresentationDetent = .fraction(0.89)
    @State private var archiveDetent: PresentationDetent = .fraction(0.89)
    @State private var settingsDetent: PresentationDetent = .fraction(0.89)
    @State private var pendingSheetTask: Task<Void, Never>?
    @Environment(\.scenePhase) private var titleScenePhase
    private var anySheetOpen: Bool { activeSheet != nil || importing }
    private var mayCheckRelease: Bool {
        titleScenePhase == .active && model.phase == .title && model.failure == nil &&
            !ShotTour.on && !anySheetOpen && !platform.showUpdateSheet && !platform.showAuthSheet &&
            !platform.downloadingIPA && !platform.checkingUpdate && !hotPack.showHotUpdateSheet
    }

    @MainActor private func observeTitleRelease() async {
        guard mayCheckRelease else { return }
        // 等待标题或上一个抽屉稳定。任一条件改变时 SwiftUI 取消本轮检查，回到标题再接续。
        do { try await Task.sleep(nanoseconds: 750_000_000) } catch { return }
        var returned = true
        while !Task.isCancelled && mayCheckRelease {
            await platform.refreshTitleVersion(returned: returned)
            returned = false
            do { try await Task.sleep(nanoseconds: 300_000_000_000) } catch { return }
        }
    }

    private static let mottos = ["天下大势，分久必合，合久必分", "兴，百姓苦；亡，百姓苦", "江山如画，一时多少豪杰", "运筹帷幄之中，决胜千里之外", "苟利国家生死以"]
    @State private var motto = (TitleView.mottos + HotPackManager.shared.extraMottos).randomElement() ?? "天下大势，分久必合，合久必分"
    @ObservedObject private var platform = OnlinePlatform.shared
    @ObservedObject private var hotPack = HotPackManager.shared

    private func switchSheet(to next: ActiveSheet, delayMs: UInt64 = 240) {
        activeSheet = nil
        pendingSheetTask?.cancel()
        pendingSheetTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: delayMs * 1_000_000)
            guard !Task.isCancelled else { return }
            activeSheet = next
        }
    }

    private func launchEditorAfterDismiss(_ options: GameModel.NewWorld) {
        activeSheet = nil
        pendingSheetTask?.cancel()
        pendingSheetTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 230_000_000)
            guard !Task.isCancelled else { return }
            model.openEditor(options)
        }
    }

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            // 横向把操作区收到右页，左页保留地图。竖向把地图留在题签上方。
            let spread = size.width >= 640 && size.width > size.height && !titleTypeSize.isAccessibilitySize
            let width = spread ? min(480, size.width * 0.59) : size.width
            // Reserve room for the real save title and date before the
            // asynchronous preview arrives. Keep the continue button steady.
            let hasSave = model.hasSave
            let resumeSpace: CGFloat = (hasSave || model.titleSavePending) ? 44 : 0
            let mapHeight = spread ? 12 : max(28, min(248, size.height * (titleTypeSize.isAccessibilitySize ? 0.14 : 0.28)) - resumeSpace)
            ZStack {
                LinearGradient(
                    stops: [
                        .init(color: GiltTokens.Palette.canvas.opacity(spread ? 0.04 : 0.36), location: 0),
                        .init(color: Color.clear, location: spread ? 0.28 : 0.10),
                        .init(color: Color.clear, location: spread ? 0.42 : 0.46),
                        .init(color: GiltTokens.Palette.canvas.opacity(0.76), location: spread ? 0.60 : 0.74),
                        .init(color: GiltTokens.Palette.canvas.opacity(0.94), location: spread ? 0.78 : 0.92),
                        .init(color: GiltTokens.Palette.canvas.opacity(0.98), location: 1.0)
                    ],
                    startPoint: spread ? .leading : .top, endPoint: spread ? .trailing : .bottom
                )
                .ignoresSafeArea()
                .allowsHitTesting(false)

                ScrollView(.vertical, showsIndicators: false) {
                    titleContent(width: width, mapHeight: mapHeight, compact: spread || size.height < 675, hasSave: hasSave)
                        .frame(width: width)
                        .frame(maxWidth: .infinity, minHeight: size.height, alignment: spread ? .trailing : .center)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .statusBarHidden()
        .onAppear {
            model.controller.setSheetPresentation(open: anySheetOpen, bottomFraction: anySheetOpen ? 0.89 : 0, trailingFraction: 0)
        }
        .onDisappear {
            model.controller.setSheetPresentation(open: false, bottomFraction: 0, trailingFraction: 0)
            pendingSheetTask?.cancel()
            pendingSheetTask = nil
        }
        .task(id: resumeKey) { [key = resumeKey] in await readResume(key) }
        .task(id: mayCheckRelease) { await observeTitleRelease() }
        .onChange(of: anySheetOpen) { _, open in
            model.controller.setSheetPresentation(open: open, bottomFraction: open ? 0.89 : 0, trailingFraction: 0)
        }
        .onChange(of: model.tourTitle) { _, name in
            switch name {
            case "settings": activeSheet = .settings
            case "new-world": activeSheet = .create(.standard)
            case "archive": activeSheet = .archive
            case "palace": activeSheet = .hub("profile")
            case "worlds": activeSheet = .worlds
            case "region": activeSheet = .region
            default: activeSheet = nil
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.data, .item]) { result in
            if case .success(let url) = result { Task { await model.importSave(from: url) } }
        }
        // v39.3.9：合并旧版 10 连链 `.sheet(isPresented:)` 为单一 `.sheet(item:)` + `ViewBoundary`，
        // 并在触发开局时先关闭弹窗等待 UIKit 退场完成再切换 `RootView.phase`，根治点击开始游戏闪退。
        .sheet(item: $activeSheet, onDismiss: {
            if ShotTour.on { ShotTour.titleDismissals &+= 1 }
            guard let fingerprint = pendingContinue else { return }
            pendingContinue = nil
            Task { await model.continueGame(expectedFingerprint: fingerprint) }
        }) { sheet in
            titleSheetContent(for: sheet)
                .presentationCornerRadius(Theme.Control.cornerSheet)
                .presentationBackground { MemorialPaper() }
                .presentationDragIndicator(.hidden)
        }
    }

    private func titleContent(width: CGFloat, mapHeight: CGFloat, compact: Bool, hasSave: Bool) -> some View {
        let saved = hasSave ? resume?.info : nil
        let savedImage = hasSave ? resume?.image : nil
        let stackCards = width < 360 || titleTypeSize >= .xxLarge
        let cards = stackCards ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        let splitTools = width < 370 || titleTypeSize.isAccessibilitySize
        let toolColumns = Array(repeating: GridItem(.flexible(minimum: 44), spacing: 0), count: splitTools ? 2 : 4)
        return VStack(spacing: 0) {
            TitleOnlineHeader(
                platform: platform, hotPack: hotPack,
                onOpenHub: { tab in activeSheet = .hub(tab) },
                onOpenAuth: { activeSheet = .auth },
                onOpenCompass: { activeSheet = .worlds },
                onOpenRegion: { activeSheet = .region },
                compact: width < 370
            )
            .frame(maxWidth: 520)
            .padding(.horizontal, width < 370 ? 12 : GiltTokens.Space.pageMargin)
            .padding(.top, 10)

            Spacer(minLength: mapHeight)

            VStack(spacing: compact ? 8 : 10) {
                HotpatchSyncBanner(platform: platform, hotPack: hotPack)

                TitleAtlasHeading(motto: motto, saveTitle: saved?.title,
                                  saveDate: saved?.dateText, compact: compact,
                                  miniature: saved == nil ? nil : savedImage)

                Group {
                    if model.titleSavePending || hasSave {
                        VStack(spacing: 8) {
                            BrassCapsuleCTA(
                                title: model.titleSavePending ? "正在保存…" : "继续推演",
                                glyph: .play,
                                height: 50,
                                disabled: model.titleSavePending || model.launchStore.launchInFlight
                            ) {
                                Task { await model.continueGame() }
                            }
                            Button {
                                activeSheet = .create(.standard)
                            } label: {
                                HStack(spacing: 8) {
                                    PhosphorIcon(glyph: .plus, size: 14.5, weight: .light)
                                        .foregroundStyle(GiltTokens.Palette.goldDeep)
                                    Text("开创新世界")
                                        .font(GiltTokens.Typography.label)
                                        .tracking(1.0)
                                        .foregroundStyle(GiltTokens.Palette.ink)
                                }
                                .frame(maxWidth: .infinity)
                                .frame(height: 44)
                                .glass(Capsule())
                            }
                            .buttonStyle(.giltStandard)
                        }
                    } else {
                        BrassCapsuleCTA(
                            title: "开始新世界",
                            glyph: .play,
                            height: 52,
                            disabled: model.launchStore.launchInFlight
                        ) {
                            activeSheet = .create(.standard)
                        }
                    }
                }

                // 入口的线稿随外观调整墨色，标题与说明保持相同基线。
                cards {
                    titleModeCard(
                        plate: .pass,
                        title: "历史剧本",
                        subtitle: "\(HistoricalScenarios.coreScenarios.count) 部经典",
                        compactRow: stackCards
                    ) {
                        activeSheet = .create(.historical)
                    }

                    titleModeCard(
                        plate: .hills,
                        title: "剧本工坊",
                        subtitle: "绘制与编辑",
                        compactRow: stackCards
                    ) {
                        activeSheet = .create(.workshop)
                    }

                    titleModeCard(
                        plate: .meridian,
                        title: "导入舆图",
                        subtitle: "PNG · SVG",
                        compactRow: stackCards
                    ) {
                        activeSheet = .mapChart
                    }
                }
                .fixedSize(horizontal: false, vertical: true)

                // 窄屏按格换行，不用缩小楷体来硬塞四个入口；四格保持等权沉静墨色，不单独高亮某一格。
                LazyVGrid(columns: toolColumns, spacing: 0) {
                    titleUtilityItem(title: "导入存档", glyph: .fileArrowDown) { importing = true }
                    titleUtilityItem(title: "世界卷宗", glyph: .books) { activeSheet = .archive }
                    titleUtilityItem(title: "游戏设置", glyph: .settings) { activeSheet = .settings }
                    titleUtilityItem(title: "史官行宫", glyph: .house) {
                        activeSheet = .hub("profile")
                    }
                }
                .padding(.vertical, 4)
                .glass(RoundedRectangle(cornerRadius: GiltTokens.Radius.card, style: .continuous))

                Button {
                    activeSheet = .hub("update")
                } label: {
                    let hasUpdate = platform.updateInfo?.hasAppUpdate == true || hotPack.hasPendingUpdate
                    let badge = platform.updateInfo?.hasAppUpdate == true ? " · 有新版" :
                        (hotPack.hasPendingUpdate ? " · 有新内容" : "")
                    HStack(spacing: 6) {
                        if hasUpdate {
                            Circle()
                                .fill(Theme.tealInk)
                                .frame(width: 6, height: 6)
                                .accessibilityHidden(true)
                        }
                        Text("\(AppVersion.text)\(badge)")
                            .font(GiltTokens.Typography.meta)
                            .foregroundStyle(hasUpdate ? Theme.ink : Theme.ink2)
                            .monospacedDigit()
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .frame(maxWidth: .infinity, minHeight: GiltTokens.Space.minTouch)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.giltSubtle)
            }
            .padding(.horizontal, GiltTokens.Space.pageMargin)
            .padding(.top, 8)
            .padding(.bottom, 6)
            .frame(maxWidth: 520)
        }
    }

    @ViewBuilder
    private func titleSheetContent(for sheet: ActiveSheet) -> some View {
        switch sheet {
        case .create(let mode):
            ViewBoundary {
                NewWorldSheet(
                    start: { options in
                        activeSheet = nil
                        model.launchNewWorldAfterSheetDismiss(options)
                    },
                    draw: { options in
                        launchEditorAfterDismiss(options)
                    },
                    startScenario: { scenario, focusNationID in
                        activeSheet = nil
                        model.launchHistoricalScenarioAfterSheetDismiss(scenario, focusNationID: focusNationID)
                    },
                    drawScenario: { scenario in
                        launchEditorAfterDismiss(NewWorldSheet.editorOptions(for: scenario))
                    },
                    inputs: model.previewInputs,
                    previewRevision: model.previewInputsRevision,
                    initialLaunchMode: mode,
                    onTierChanged: { model.refreshPreviewInputsForActiveTier() },
                    onPacksApplied: { await model.applyCloud() }
                )
            }
            .presentationDetents([.medium, .fraction(0.89)], selection: $createDetent)
        case .mapChart:
            ViewBoundary {
                MapChartImportSheet(
                    onStartScenario: { scenario in
                        activeSheet = nil
                        model.launchHistoricalScenarioAfterSheetDismiss(scenario, preview: nil)
                    },
                    onEditScenario: { scenario in
                        launchEditorAfterDismiss(NewWorldSheet.editorOptions(for: scenario))
                    },
                    onDismiss: { activeSheet = nil }
                )
                .font(Theme.section)
            }
            .presentationDetents([.fraction(0.89)])
        case .archive:
            ViewBoundary {
                WorldArchiveSheet(
                    model: model,
                    open: { world in
                        activeSheet = nil
                        model.openArchivedAfterSheetDismiss(world)
                    },
                    onCloudOpened: { activeSheet = nil }
                )
            }
            .presentationDetents([.medium, .fraction(0.89)], selection: $archiveDetent)
        case .settings:
            ViewBoundary {
                UnifiedSettingsSheet(model: model, controller: model.controller, inGame: false)
            }
            .presentationDetents([.medium, .fraction(0.89)], selection: $settingsDetent)
        case .notes:
            ViewBoundary {
                ReleaseNotesSheet()
            }
            .presentationDetents([.fraction(0.89)])
        case .auth:
            ViewBoundary {
                AuthPortalSheet(platform: platform, onAuthenticated: {
                    switchSheet(to: .hub("profile"))
                })
            }
            .presentationDetents([.fraction(0.89)])
        case .hub(let tab):
            ViewBoundary {
                OnlineHubSheet(platform: platform, model: model, initialTab: tab, onOpenArchive: {
                    switchSheet(to: .archive)
                }, onResume: { row in
                    if let row, row.archive == nil { pendingContinue = row.fingerprint }
                    activeSheet = nil
                    if let archive = row?.archive { model.openArchivedAfterSheetDismiss(archive) }
                })
                // 按标题入口区分抽屉身份，避免快速重开时沿用上一次的 @State 页签。
                // 这里的 tab 是入口参数，行宫内部切页不重建抽屉。
                .id(tab)
            }
            .presentationDetents([.fraction(0.89)])
        case .worlds:
            ViewBoundary {
                TitleWorldsSheet(
                    onResume: { fingerprint in
                        pendingContinue = fingerprint
                        activeSheet = nil
                    },
                    onOpen: { world in
                        activeSheet = nil
                        model.openArchivedAfterSheetDismiss(world)
                    },
                    onArchive: { switchSheet(to: .archive) },
                    onCreate: { switchSheet(to: .create(.standard)) },
                    onMap: { switchSheet(to: .mapChart) }
                )
            }
            .presentationDetents([.medium, .fraction(0.89)])
        case .region:
            ViewBoundary {
                TitleConnectionsSheet(model: model, platform: platform)
            }
            .presentationDetents([.medium, .fraction(0.89)])
        }
    }

    @ViewBuilder
    private func titleModeCard(plate: AtlasPlate, title: String, subtitle: String, compactRow: Bool = false, action: @escaping () -> Void) -> some View {
        let shape = RoundedRectangle(cornerRadius: GiltTokens.Radius.card, style: .continuous)
        Button(action: action) {
            Group {
                if compactRow {
                    HStack(spacing: 12) {
                        AtlasModeCrest(plate: plate, compact: true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(title)
                                .font(Theme.sans(15))
                                .foregroundStyle(Theme.ink)
                                .fixedSize(horizontal: false, vertical: true)
                            Text(subtitle)
                                .font(GiltTokens.Typography.label)
                                .foregroundStyle(Theme.ink2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 4)
                        PhosphorIcon(glyph: .chevronRight, size: 14, weight: .light)
                            .foregroundStyle(Theme.ink2.opacity(0.75))
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, minHeight: GiltTokens.Space.minTouch, alignment: .leading)
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .center) {
                            AtlasModeCrest(plate: plate, compact: false)
                            Spacer(minLength: 0)
                            PhosphorIcon(glyph: .chevronRight, size: 12, weight: .light)
                                .foregroundStyle(Theme.ink2.opacity(0.65))
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(title)
                                .font(Theme.sans(15))
                                .foregroundStyle(Theme.ink)
                                .lineLimit(1)
                                .minimumScaleFactor(0.84)
                            Text(subtitle)
                                .font(GiltTokens.Typography.label)
                                .foregroundStyle(Theme.ink2)
                                .lineLimit(1)
                                .minimumScaleFactor(0.84)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 9)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            }
            .background(GiltTokens.Palette.surfaceRaised.opacity(0.95))
            .clipShape(shape)
            .overlay(shape.strokeBorder(GiltTokens.Palette.cardTopRim, lineWidth: 0.75))
            .shadow(color: GiltTokens.Palette.shadowSoft, radius: 4, y: 1.5)
            .contentShape(shape)
        }
        .buttonStyle(.giltStandard)
    }

    @ViewBuilder
    private func titleUtilityItem(title: String, glyph: PhosphorGlyph, action: @escaping () -> Void) -> some View {
        Button {
            action()
        } label: {
            VStack(spacing: 4) {
                PhosphorIcon(glyph: glyph, size: 18, weight: .light)
                    .foregroundStyle(Theme.ink2)
                Text(title)
                    .font(GiltTokens.Typography.label)
                    .foregroundStyle(Theme.ink)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, minHeight: GiltTokens.Space.dockHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.giltRow)
    }
}

/// 将 PreviewWorld 输出的 RGBA 字节数组转为 UIImage（零额外拷贝）。
private func makePreviewUIImage(rgba: [UInt8], width: Int, height: Int) -> UIImage? {
    guard width > 0, height > 0, rgba.count >= width * height * 4,
          let provider = CGDataProvider(data: Data(rgba) as CFData),
          let image = CGImage(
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
    return UIImage(cgImage: image)
}

/// 山河预览（兼容旧接口）：自动复用四级缓存与活跃精图网格，所见即所得。
func terrainThumbnail(
    _ inputs: PreviewWorld.Inputs,
    seed: String,
    template: String,
    previewNations: Int = 0,
    cities: Int = 140,
    showNations: Bool = true,
    climate: CreationClimateConfig = .currentLegacy
) -> (image: UIImage, stats: PreviewWorld.ThumbnailStats)? {
    let t = PreviewWorld.exactStandardThumbnail(
        inputs,
        seed: seed,
        template: template,
        nations: previewNations,
        cities: cities,
        showNations: showNations,
        width: 480,
        climate: climate
    )
    guard let img = makePreviewUIImage(rgba: t.rgba, width: t.width, height: t.height) else { return nil }
    return (img, t.stats)
}

/// 同时只绘制一张建世预览。快速连续改动时，排队中已过时的任务不再进入分区与气候计算。
private actor WorldSetupRenderer {
    static let shared = WorldSetupRenderer()

    func render(_ request: WorldSetupPreviewRequest, inputs: PreviewWorld.Inputs) -> (UIImage, PreviewWorld.ThumbnailStats)? {
        guard !Task.isCancelled else { return nil }
        let pixels: (rgba: [UInt8], width: Int, height: Int, stats: PreviewWorld.ThumbnailStats)
        if request.mode == .nations {
            guard let exact = PreviewWorld.standardPoliticalPreview(
                inputs, seed: request.seed, template: request.template, nations: request.nations,
                cities: request.provinces, width: 512, climate: request.climate
            ) else { return nil }
            pixels = exact
        } else {
            let result = PreviewWorld.fastPreviewStage1(
                inputs, seed: request.seed, template: request.template, nations: 0,
                cities: request.provinces, mode: request.mode, width: 512, climate: request.climate
            )
            pixels = (result.rgba, result.width, result.height, result.stats)
        }
        guard !Task.isCancelled,
              let image = makePreviewUIImage(rgba: pixels.rgba, width: pixels.width, height: pixels.height) else { return nil }
        return (image, pixels.stats)
    }
}

struct HeroAction: View {
    let title: String; let detail: String; let symbol: String
    var primary = true
    var body: some View {
        HStack(spacing: 14) {
            if primary {
                FrontispieceShieldEmblem(width: 26, height: 36, mini: true)
            } else {
                InkIcon(glyph: GameActionLabel.glyph(for: symbol) ?? .edict, size: 19, weight: 1.5, filled: false)
                    .foregroundStyle(Theme.ink)
                    .frame(width: 26)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(Theme.serif(18.5)).tracking(1.3).foregroundStyle(Theme.ink)
                Text(detail).font(Theme.caption).foregroundStyle(Theme.ink2).lineLimit(1)
            }
            Spacer(minLength: 6)
            PhosphorIcon(glyph: .chevronRight, size: 13, weight: .light)
                .foregroundStyle(Theme.teal)
        }
        .padding(.horizontal, 14).frame(height: 62)
        .background(primary ? Color.clear : Theme.folioSurface, in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous)
                .strokeBorder(primary ? Theme.goldRim : Theme.hairline, lineWidth: primary ? 1.0 : 0.85)
        )
        .contentShape(RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous))
    }
}

/// 标题页底排四枚无框单色工具钮（遵循 Gilt Frontispiece Tab Bar 无底盒、无彩晕法则）。
struct TileAction: View {
    let title: String; let symbol: String
    var body: some View {
        VStack(spacing: 5) {
            InkIcon(glyph: GameActionLabel.glyph(for: symbol) ?? .edict, size: 18.5, weight: 1.45)
                .foregroundStyle(Theme.ink).frame(height: 22)
            Text(title).font(Theme.sans(11.5)).foregroundStyle(Theme.ink2).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity).frame(minHeight: 48)
        .contentShape(Rectangle())
    }
}

/// 生成地图（v17.3.0 宋韵古籍建世页全面重构 × 两阶段缓存秒开预览 × 种子簿 × 全屏详览 × 竖/横屏自适应双栏）。
struct NewWorldSheet: View {
    enum LaunchMode: String, CaseIterable, Identifiable {
        case standard = "标准架空"
        case historical = "历史剧本"
        case workshop = "玩家工坊"
        var id: String { rawValue }
        var seal: String {
            switch self {
            case .standard: return "新"
            case .historical: return "史"
            case .workshop: return "坊"
            }
        }
        var subtitle: String {
            switch self {
            case .standard: return "择一方山河 · 启一卷史诗"
            case .historical: return "真实世界地理底图 · 史实名君格局"
            case .workshop: return "本机自绘典藏 · 云端玩家舆图工坊"
            }
        }
    }

    enum PreviewTab: String, CaseIterable, Identifiable {
        case relief = "地貌"
        case nations = "势力"
        case hydrology = "水系"
        var id: String { rawValue }
        var mode: PreviewWorld.PreviewMode {
            switch self {
            case .relief: return .relief
            case .nations: return .nations
            case .hydrology: return .hydrology
            }
        }
    }

    struct SeedBookEntry: Identifiable, Equatable {
        let id: String
        let seed: String
        let template: String
        let landPercent: Int
        let riverCount: Int
        var starred: Bool
    }

    let start: (GameModel.NewWorld) -> Void
    /// 自绘地图 with these options.
    var draw: ((GameModel.NewWorld) -> Void)? = nil
    /// 直接开启官方或工坊历史剧本。
    var startScenario: ((HistoricalScenario, String?) -> Void)? = nil
    static func editorOptions(for scenario: HistoricalScenario) -> GameModel.NewWorld {
        var options = GameModel.NewWorld()
        options.historicalScenario = scenario
        options.rebelMode = scenario.rebelMode ?? "historical"
        options.nations = max(2, min(100, scenario.nations.count))
        let cap = NativeHost.selectedResolutionTier.maxProvinces
        options.provinces = String(max(options.nations, min(cap, scenario.provinceCount)))
        return options
    }
    /// 将历史剧本载入自绘地图编辑器微调。
    var drawScenario: ((HistoricalScenario) -> Void)? = nil
    /// The original grid, for the picture of the land this seed makes.
    var inputs: PreviewWorld.Inputs? = nil
    var previewRevision: Int = 0
    var initialLaunchMode: LaunchMode = .standard
    var onTierChanged: (() -> Void)? = nil
    var onPacksApplied: (() async -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.dynamicTypeSize) private var typeSize
    @Namespace private var previewTabPill

    @State private var launchMode: LaunchMode = .standard
    @State private var didApplyInitialMode = false
    @State private var terrainFrameTier: Int = 0 // 0=标准, 1=展幅330pt, 2=巨幅480pt
    @State private var options = GameModel.NewWorld()
    @State private var selectedTier: MapResolutionTier = NativeHost.selectedResolutionTier
    /// The seed used while the field is left blank, so the land shown is the land founded.
    @State private var rolled = String(UInt32.random(in: 0...UInt32.max))
    @State private var rendered: (request: WorldSetupPreviewRequest, image: UIImage, stats: PreviewWorld.ThumbnailStats)?
    @State private var failedRequest: WorldSetupPreviewRequest?
    private struct PreviewJob: Equatable {
        let request: WorldSetupPreviewRequest?
        let attempt: Int
    }
    @State private var previewAttempt = 0
    @State private var expandedPresets = false
    @State private var scaleNotice: String?
    @State private var installedTiers: Set<MapResolutionTier> = [.standard20K]
    /// v38.7.3：默认先呈纯净「地貌」视图，消除开窗瞬间闪现势力色块；切到「势力」时直出 1:1 精确疆界。
    @State private var previewTab: PreviewTab = .relief
    @State private var immediateRoll = true
    @State private var refreshSpin: Double = 0
    @State private var seedCopied = false
    @State private var seedCopySerial = 0
    @State private var seedHistory: [SeedBookEntry] = []
    @State private var showFullPreview = false
    @State private var showSeedBook = false
    @State private var showMapChartImport = false
    @State private var showMeshInstall = false

    private var seed: String {
        let trimmed = options.seed.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? rolled : trimmed
    }

    private var scale: WorldSetupScale {
        WorldSetupScale(tier: selectedTier, nations: options.nations,
                        provinces: Int(options.provinces) ?? (options.nations * 10))
    }

    private var previewRequest: WorldSetupPreviewRequest? {
        guard launchMode == .standard else { return nil }
        return WorldSetupPreviewRequest(revision: previewRevision, scale: scale, seed: seed,
                                        template: options.template, climate: options.climate.previewConfiguration,
                                        mode: previewTab.mode)
    }

    private var terrain: UIImage? { rendered?.request == previewRequest ? rendered?.image : nil }
    private var terrainStats: PreviewWorld.ThumbnailStats? { rendered?.request == previewRequest ? rendered?.stats : nil }
    /// 只在同一块地形切图层时留住底图，重新抽种或开局绝不会拿它冒充另一份世界。
    private var displayedMap: UIImage? {
        guard let rendered, let request = previewRequest, !previewFailed else { return nil }
        if rendered.request == request { return rendered.image }
        let old = rendered.request
        guard old.mode != request.mode, old.revision == request.revision, old.tier == request.tier,
              old.seed == request.seed, old.template == request.template, old.provinces == request.provinces,
              old.climate == request.climate else { return nil }
        return rendered.image
    }
    private var previewFailed: Bool { previewRequest != nil && failedRequest == previewRequest }
    private var renderingTerrain: Bool { terrain == nil && !previewFailed }
    private var refiningExact: Bool { renderingTerrain && previewTab == .nations }

    private var chosen: GameModel.NewWorld {
        var o = options
        o.seed = seed
        o.nations = scale.nations
        o.provinces = String(scale.provinces)
        o.launchPreview = terrain
        return o
    }

    private func updateScale(nations: Int, provinces: Int, tier: MapResolutionTier) {
        let next = WorldSetupScale(tier: tier, nations: nations, provinces: provinces)
        selectedTier = tier
        options.nations = next.nations
        options.provinces = String(next.provinces)
        if next.nations != nations || next.provinces != provinces {
            let reason = provinces < next.nations ? "每一国至少需要一州" : "当前地图精度有数量上限"
            scaleNotice = "\(reason)，已将 \(nations) 国 \(provinces) 州调整为 \(next.nations) 国 \(next.provinces) 州。"
        } else {
            scaleNotice = nil
        }
    }

    private func syncTier() {
        installedTiers = Set(MeshCatalog.availableTiers(hotPackRoot: HotPackManager.rootURL))
        let tier = NativeHost.selectedResolutionTier
        if tier != selectedTier {
            updateScale(nations: scale.nations, provinces: scale.provinces, tier: tier)
        }
        onTierChanged?()
    }

    struct ScenarioPreset: Identifiable {
        let id: String; let title: String; let note: String; let seal: String; let symbol: String
        let template: String; let nations: Int; let provinces: Int; let relations: String; let cultures: Set<String>
    }
    @ObservedObject private var hotPack = HotPackManager.shared
    private var allPresets: [ScenarioPreset] {
        var seen = Set(Self.presets.map(\.id))
        var out = Self.presets
        for p in hotPack.extraScenarios where seen.insert(p.id).inserted {
            guard Names.templates.contains(where: { $0.id == p.template }) else { continue }
            let validCultures = Set(p.cultures.filter { Names.culture[$0] != nil })
            let target = WorldSetupScale(tier: .ultra120K, nations: p.nations, provinces: p.provinces)
            out.append(ScenarioPreset(
                id: p.id, title: p.title, note: p.note, seal: p.seal, symbol: p.symbol,
                template: p.template, nations: target.nations, provinces: target.provinces,
                relations: p.relations == "war" ? "war" : "peace",
                cultures: validCultures.isEmpty ? Set(Names.cultureIds) : validCultures
            ))
        }
        return out
    }
    static let presets: [ScenarioPreset] = [
        ScenarioPreset(id: "huaxia", title: "华夏群雄", note: "中原大陆 · 诸侯并起", seal: "夏", symbol: "crown", template: "pangea", nations: 12, provinces: 140, relations: "peace", cultures: ["chinese", "korean", "mongol", "vietnamese", "japanese"]),
        ScenarioPreset(id: "zhanguo", title: "战国七雄", note: "七强接壤 · 合纵连横", seal: "战", symbol: "flag.2.crossed", template: "pangea", nations: 7, provinces: 110, relations: "war", cultures: ["chinese"]),
        ScenarioPreset(id: "seahegemon", title: "海权争霸", note: "岛国舰队 · 跨海即战", seal: "舰", symbol: "anchor", template: "archipelago", nations: 10, provinces: 125, relations: "war", cultures: ["english", "spanish", "portuguese", "dutch", "japanese", "chinese", "norse", "italian"]),
        ScenarioPreset(id: "steppe", title: "大漠铁骑", note: "草原诸部 · 铁骑纵横", seal: "骑", symbol: "flag.2.crossed", template: "pangea", nations: 10, provinces: 135, relations: "war", cultures: ["mongol", "turkic", "chinese", "persian", "slavic", "hungarian", "tibetan"]),
        ScenarioPreset(id: "warring", title: "列国争霸", note: "多陆交锋 · 开局即战", seal: "霸", symbol: "flag.2.crossed", template: "continents", nations: 14, provinces: 160, relations: "war", cultures: Set(Names.cultureIds)),
        ScenarioPreset(id: "voyage", title: "大航海群岛", note: "星罗海岛 · 舟师竞渡", seal: "海", symbol: "water.waves", template: "archipelago", nations: 10, provinces: 120, relations: "peace", cultures: ["english", "french", "spanish", "portuguese", "dutch", "italian", "japanese", "chinese"]),
        ScenarioPreset(id: "silkroad", title: "丝路万邦", note: "高原群山 · 东西汇通", seal: "丝", symbol: "mountain.2", template: "highIsland", nations: 12, provinces: 130, relations: "peace", cultures: ["chinese", "mongol", "turkic", "persian", "arab", "indian", "greek", "italian", "slavic"]),
        ScenarioPreset(id: "myriad", title: "万国演义", note: "二十诸侯 · 乱世纷争", seal: "万", symbol: "globe.asia.australia", template: "continents", nations: 20, provinces: 210, relations: "peace", cultures: Set(Names.cultureIds)),
    ]
    struct CultureGroup: Identifiable { let id: String; let title: String; let list: Set<String> }
    static let cultureGroups: [CultureGroup] = [
        CultureGroup(id: "east", title: "东亚", list: ["chinese", "japanese", "korean", "vietnamese", "mongol"]),
        CultureGroup(id: "euro", title: "欧洲", list: ["english", "french", "german", "italian", "spanish", "portuguese", "dutch", "polish", "slavic", "norse", "greek", "roman", "hungarian"]),
        CultureGroup(id: "silk", title: "亚非", list: ["arab", "persian", "turkic", "indian", "egyptian", "tibetan"]),
        CultureGroup(id: "all", title: "全选", list: Set(Names.cultureIds)),
    ]
    /// Each terrain template's picture, playstyle badge and description.
    static let templateArt: [String: (tag: String, note: String)] = [
        "continents": ("陆海兼备", "数块大陆隔海相望"),
        "pangea": ("中原逐鹿", "一整块大陆，列国接壤"),
        "archipelago": ("舟师争霸", "星罗棋布的群岛海湾"),
        "highIsland": ("关隘天险", "群山耸立的高原大岛"),
        "inlandSea": ("地中海式", "群陆环抱宽阔内海"),
        "twinStrait": ("咽喉争锋", "东西双陆夹峙中央海峡"),
        "tectonic": ("地质造山", "板块碰撞与河谷侵蚀大陆"),
    ]

    private var cultureSummary: String {
        if let grp = Self.cultureGroups.first(where: { $0.list == options.cultures }) {
            return grp.id == "all" ? "全部 \(options.cultures.count) 文明" : "\(grp.title)圈 · \(options.cultures.count) 文明"
        }
        return "自选 \(options.cultures.count) 文明"
    }

    private var climateAndRebelSummary: String {
        let rebel = options.rebelMode == "off" ? "无叛乱" : (options.rebelMode == "historical" ? "历史拟真" : "经典乱世")
        let tempSign = options.climate.temperature >= 0 ? "+" : ""
        return "降水 \(options.climate.rain)% · \(tempSign)\(options.climate.temperature)° · \(rebel)"
    }

    var body: some View {
        GeometryReader { bounds in
            let split = launchMode == .standard && bounds.size.width >= 660 && !typeSize.isAccessibilitySize
            let short = bounds.size.height < 420
            VStack(spacing: 0) {
                setupHeader(short: short)
                if launchMode == .historical {
                    HistoricalAtlasBrowserView(inputs: inputs, importEntry: ViewBoundary { importEntry },
                                               onPlayScenario: { sc, nation in startScenario?(sc, nation) },
                                               onEditScenario: drawScenario, onTierChanged: { syncTier() })
                        .atlasTabTransition(id: launchMode)
                } else if split {
                    HStack(alignment: .top, spacing: 0) {
                        ScrollView {
                            VStack(alignment: .leading, spacing: Theme.Layout.stackGap) {
                                importEntry
                                terrainCard
                                presetRail(inset: 0)
                            }
                            .padding(Theme.Layout.pageInset)
                        }
                        .frame(maxWidth: .infinity)
                        Rectangle().fill(Theme.hairline).frame(width: GiltTokens.Space.hairline)
                        ScrollView {
                            VStack(alignment: .leading, spacing: Theme.Layout.sectionGap) {
                                standardControlsOnly
                            }
                            .padding(.vertical, 16)
                        }
                        .frame(maxWidth: .infinity)
                    }
                } else {
                    singleColumn
                }
                // 与滚动区并列分配空间。安全区只由原生抽屉保留一次。
                if launchMode == .standard { bottomActionDock }
            }
            .frame(width: bounds.size.width, height: bounds.size.height)
            .background(Theme.paper)
        }
        .presentationBackgroundInteraction(.disabled)
        .presentationContentInteraction(.scrolls)
        .sheet(isPresented: $showFullPreview) {
            AtlasFullPreviewSheet(
                image: displayedMap,
                stats: terrainStats,
                templateName: Names.templates.first(where: { $0.id == options.template })?.name ?? options.template,
                seed: seed,
                previewTab: $previewTab,
                updating: renderingTerrain,
                previewFailed: previewFailed,
                onRoll: { rollNextSeed() }
            )
            .presentationCornerRadius(Theme.Control.cornerSheet)
            .presentationBackground { MemorialPaper() }
            .presentationDragIndicator(.hidden)
        }
        .sheet(isPresented: $showSeedBook) {
            SeedHistoryBookSheet(
                entries: $seedHistory,
                currentSeed: seed,
                onSelect: { entry in
                    GameFeel.shared.tap()
                    immediateRoll = true
                    options.template = entry.template
                    options.seed = entry.seed
                    showSeedBook = false
                }
            )
            .presentationDetents([.medium, .large])
            .presentationCornerRadius(Theme.Control.cornerSheet)
            .presentationBackground { MemorialPaper() }
            .presentationDragIndicator(.hidden)
        }
        .sheet(isPresented: $showMeshInstall, onDismiss: { syncTier() }) {
            HotUpdateSheet(hotPack: hotPack, onApplied: onPacksApplied)
                .presentationDetents([.fraction(0.86)])
                .presentationCornerRadius(Theme.Control.cornerSheet)
                .presentationBackground { MemorialPaper() }
                .presentationDragIndicator(.hidden)
        }
        .sheet(isPresented: $showMapChartImport) {
            MapChartImportSheet(
                onStartScenario: { scenario in
                    showMapChartImport = false
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 220_000_000)
                        startScenario?(scenario, nil)
                    }
                },
                onEditScenario: drawScenario.map { handler in
                    { scenario in
                        showMapChartImport = false
                        handler(scenario)
                    }
                },
                onDismiss: { showMapChartImport = false }
            )
            .presentationDetents([.fraction(0.89)])
            .presentationCornerRadius(Theme.Control.cornerSheet)
            .presentationBackground { MemorialPaper() }
            .presentationDragIndicator(.hidden)
            .font(Theme.section)
        }
        .onAppear {
            if !didApplyInitialMode {
                launchMode = initialLaunchMode
                if ShotTour.on { options = ShotTour.foundingOptions() }
                didApplyInitialMode = true
            }
            syncTier()
        }
        .onChange(of: hotPack.showHotUpdateSheet) { _, showing in
            if !showing { syncTier() }
        }
        .task(id: PreviewJob(request: previewRequest, attempt: previewAttempt)) { [request = previewRequest] in
            guard let request else { return }
            await drawTerrainProgressive(request)
        }
        .task(id: seedCopySerial) {
            guard seedCopySerial > 0 else { return }
            try? await Task.sleep(nanoseconds: 1_400_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(Motion.fade) { seedCopied = false }
        }
    }

    @ViewBuilder
    private func setupHeader(short: Bool) -> some View {
        if !short {
            GiltNavBar(title: launchMode == .historical ? "历史剧本馆" : "新世界", subtitle: launchMode.subtitle, courtMark: CourtMark(rawValue: launchMode.seal),
                       trailingText: "关闭", onTrailing: { dismiss() })
        }
        HStack(spacing: 8) {
            ChipPicker(items: LaunchMode.allCases.map { ($0, $0.rawValue) }, selection: $launchMode, style: .pill)
                .accessibilityIdentifier("setup.modes")
            if short {
                Button { dismiss() } label: {
                    InkIcon(glyph: .close, size: 18, weight: 1.7)
                        .foregroundStyle(Theme.ink)
                        .frame(width: GiltTokens.Space.minTouch, height: GiltTokens.Space.minTouch)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.giltStandard).accessibilityLabel("关闭新世界")
            }
        }
        .padding(.horizontal, Theme.Layout.pageInset)
        .padding(.vertical, short ? 4 : 8)
        EditorialDivider(inset: 0)
    }

    private var singleColumn: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Layout.stackGap) {
                importEntry.padding(.horizontal, Theme.Layout.pageInset)
                Group {
                    switch launchMode {
                    case .standard:
                        ViewBoundary {
                            VStack(alignment: .leading, spacing: Theme.Layout.sectionGap) {
                                terrainCard.padding(.horizontal, Theme.Layout.pageInset)
                                presetRail(inset: Theme.Layout.pageInset)
                                standardControlsOnly
                            }
                        }
                    case .historical: EmptyView() // 剧本馆有独立的编年目录与开卷页。
                    case .workshop:
                        ViewBoundary {
                            PlayerWorkshopBrowserView(inputs: inputs, onPlayScenario: { sc in startScenario?(sc, nil) },
                                                      onOpenEditor: { draw?(chosen) }, onEditScenario: drawScenario)
                        }
                    }
                }
                .atlasTabTransition(id: launchMode)
                if ShotTour.on { Color.clear.frame(height: 1).id("setup.end") }
            }
            .padding(.top, 12)
            .padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.interactively)
        .modifier(SetupShotPosition())
    }

    private struct SetupShotPosition: ViewModifier {
        @ViewBuilder func body(content: Content) -> some View {
            if ShotTour.on {
                ScrollViewReader { reader in
                    content.onAppear {
                        ShotTour.scrollSetup = { key in
                            reader.scrollTo(key, anchor: key == "setup.scale" ? .top : .bottom)
                        }
                    }
                    .onDisappear { ShotTour.scrollSetup = nil }
                }
            } else { content }
        }
    }

    private var importEntry: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous)
        return Button { showMapChartImport = true } label: {
            HStack(spacing: 12) {
                InkIcon(glyph: .mapImport, size: 19, weight: 1.7)
                    .foregroundStyle(Theme.tealInk)
                    .frame(width: Theme.Layout.iconGutter)
                VStack(alignment: .leading, spacing: 4) {
                    Text("导入地图").font(Theme.kai(16)).foregroundStyle(Theme.ink)
                    Text("MapChart 配置、PNG、SVG 等").font(Theme.kai(13)).foregroundStyle(Theme.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                InkIcon(glyph: .chevronRight, size: 15, weight: 1.7).foregroundStyle(Theme.ink2)
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: GiltTokens.Space.minTouch)
            .background(Theme.folioSurface, in: shape)
            .overlay(shape.strokeBorder(Theme.hairline, lineWidth: 1).allowsHitTesting(false))
            .contentShape(shape)
        }
        .buttonStyle(.giltStandard)
        .accessibilityIdentifier("setup.import")
    }

    private func matches(_ p: ScenarioPreset) -> Bool {
        let resolved = WorldSetupScale(tier: selectedTier, nations: p.nations, provinces: p.provinces)
        return options.template == p.template && scale == resolved &&
            options.relations == p.relations && options.cultures == p.cultures && options.naming == "historical-names"
    }

    private func presetRail(inset: CGFloat) -> some View {
        let presets = allPresets
        let current = presets.first(where: { matches($0) })
        let visible = expandedPresets ? presets : Array(presets.prefix(2))
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                WorldSetupHeading(title: "精选剧本", icon: .chronicle)
                Button {
                    withAnimation(reduced ? nil : Motion.tap) { expandedPresets.toggle() }
                } label: {
                    Text(expandedPresets ? "收起" : "全部 \(presets.count) 部")
                        .font(Theme.kai(14)).foregroundStyle(Theme.tealInk)
                        .frame(minWidth: GiltTokens.Space.minTouch, minHeight: GiltTokens.Space.minTouch)
                        .fixedSize(horizontal: true, vertical: false).contentShape(Rectangle())
                }
                .buttonStyle(.giltSubtle)
            }
            if let current, !visible.contains(where: { $0.id == current.id }) {
                Text("已套用 · \(current.title)").font(Theme.kai(14)).foregroundStyle(Theme.tealInk)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 154), spacing: 8)], spacing: 8) {
                ForEach(visible) { preset in
                    scenarioCard(preset, selected: current?.id == preset.id)
                }
            }
        }
        .padding(.horizontal, inset)
    }

    private func scenarioCard(_ preset: ScenarioPreset, selected: Bool) -> some View {
        let target = WorldSetupScale(tier: selectedTier, nations: preset.nations, provinces: preset.provinces)
        return WorldSetupChoice(selected: selected, radius: Theme.Control.cornerCard) {
            immediateRoll = true
            withAnimation(reduced ? nil : Motion.tap) {
                options.template = preset.template
                updateScale(nations: preset.nations, provinces: preset.provinces, tier: selectedTier)
                options.relations = preset.relations
                options.cultures = preset.cultures
                options.naming = "historical-names"
            }
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    SealFace(text: preset.seal, size: 28, color: selected ? Theme.tealInk : Theme.goldDeep, filled: false)
                    Text(preset.title).font(Theme.kai(15)).fixedSize(horizontal: false, vertical: true)
                }
                Text("\(target.nations) 国 · \(target.provinces) 州")
                    .font(Theme.kai(14)).monospacedDigit()
                if target.nations != preset.nations || target.provinces != preset.provinces {
                    Text("受当前地块上限限制").font(Theme.kai(13)).foregroundStyle(Theme.tealInk)
                }
                Text(preset.note).font(Theme.kai(13)).foregroundStyle(Theme.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(12).frame(maxWidth: .infinity, minHeight: 112, alignment: .topLeading)
        }
        .accessibilityHint("套用\(preset.title)的地形、规模、开局关系与文明")
        .accessibilityIdentifier("setup.preset." + preset.id)
    }

    @ViewBuilder
    private var standardControlsOnly: some View {
        VStack(alignment: .leading, spacing: 12) {
            WorldSetupHeading(title: "山河格局", icon: .views, detail: "\(Names.templates.count) 种地形")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 154), spacing: 8)], spacing: 8) {
                ForEach(Names.templates, id: \.id) { t in
                    let selected = options.template == t.id
                    let art = Self.templateArt[t.id]
                    WorldSetupChoice(selected: selected, radius: Theme.Control.cornerCard) {
                        guard !selected else { return }
                        immediateRoll = true
                        withAnimation(reduced ? nil : Motion.tap) { options.template = t.id }
                    } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                TerrainSilhouette(template: t.id, active: selected)
                                    .frame(width: 40, height: 40).accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(t.name).font(Theme.kai(15))
                                    if let tag = art?.tag {
                                        Text(tag).font(Theme.kai(13)).foregroundStyle(Theme.ink2)
                                    }
                                }
                            }
                            if let note = art?.note {
                                Text(note).font(Theme.kai(13)).foregroundStyle(Theme.ink2)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, minHeight: 104, alignment: .topLeading)
                    }
                    .accessibilityIdentifier("setup.terrain." + t.id)
                }
            }
        }
        .padding(.horizontal, Theme.Layout.pageInset)

        setupScale
            .padding(.horizontal, Theme.Layout.pageInset)
            .accessibilityIdentifier("setup.scale")
            .id("setup.scale")

        // 3. 外交态势与命名体系（图文并排雅致宣纸卡）
        VStack(alignment: .leading, spacing: 10) {
            WorldSetupHeading(title: "开局态势与命名", icon: .diplomacy)
                .padding(.horizontal, Theme.Layout.pageInset)

            HStack(spacing: 10) {
                choice("peace", "列国和平", .peace, "各国相安，渐起争端", selection: $options.relations)
                choice("war", "群雄混战", .military, "开局即四面开战", selection: $options.relations)
            }
            .padding(.horizontal, Theme.Layout.pageInset)

            HStack(spacing: 10) {
                choice("historical-names", "历史真名", .chronicle, "取自史书的国名人名", selection: $options.naming)
                choice("culture-generated", "按文化生成", .culture, "按各文化新造名字", selection: $options.naming)
            }
            .padding(.horizontal, Theme.Layout.pageInset)
        }

        // 4. 渐进披露折叠节 1：文明文化筛选（4 大快捷组 + 折叠 26 文化芯片）
        FoldSection("文明文化筛选", expanded: false, summary: cultureSummary) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 7) {
                    ForEach(Self.cultureGroups) { g in
                        let active = options.cultures == g.list
                        Button {
                            GameFeel.shared.tap()
                            withAnimation(Motion.tap) { options.cultures = g.list }
                        } label: {
                            Text(g.title)
                                .font(Theme.label)
                                .foregroundStyle(active ? Theme.tealInk : Theme.ink)
                                .frame(maxWidth: .infinity).frame(minHeight: GiltTokens.Space.minTouch)
                                .background(active ? Theme.mark : Theme.folioSurface, in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous).stroke(active ? Theme.goldRim : Theme.hairline, lineWidth: active ? 1.0 : 0.7))
                        }
                        .buttonStyle(PressStyle())
                    }
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 70), spacing: 8)], spacing: 8) {
                    ForEach(Names.cultureIds, id: \.self) { c in
                        let on = options.cultures.contains(c)
                        Button {
                            GameFeel.shared.tap()
                            withAnimation(Motion.tap) {
                                if on { if options.cultures.count > 1 { options.cultures.remove(c) } } else { options.cultures.insert(c) }
                            }
                        } label: {
                            Text(Names.culture[c] ?? c).font(Theme.label).foregroundStyle(on ? Theme.tealInk : Theme.ink)
                                .frame(maxWidth: .infinity).frame(minHeight: GiltTokens.Space.minTouch)
                                .background(on ? Theme.mark : Theme.folioSurface, in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous).stroke(on ? Theme.goldRim : Theme.hairline, lineWidth: on ? 0.95 : 0.65))
                        }
                        .buttonStyle(PressStyle())
                    }
                }
                Text("各国将从所选文化中取用国号、宗教与政体。").font(Theme.caption).foregroundStyle(Theme.ink2)
            }
            .padding(Theme.Layout.cardPadding)
            .background(Theme.paperLight, in: RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous).stroke(Theme.hairline, lineWidth: 0.75))
            .padding(.horizontal, Theme.Layout.pageInset)
        }

        // 5. 渐进披露折叠节 2：气候、纬度与叛乱规则
        FoldSection("气候、纬度与叛乱", expanded: false, summary: climateAndRebelSummary) {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("叛乱规则").font(Theme.label).foregroundStyle(Theme.ink2)
                    RebelModeSelector(selection: $options.rebelMode, compact: false)
                }
                EditorialDivider(inset: 0)
                PaperStepper(title: "降水", value: $options.climate.rain, range: 10...200, unit: "%")
                EditorialDivider(inset: 0)
                PaperStepper(title: "气温修正", value: $options.climate.temperature, range: -30...30, unit: "°")
                EditorialDivider(inset: 0)
                PaperStepper(title: "北界纬度", value: $options.climate.north,
                             range: (options.climate.south + 10)...90, unit: "")
                EditorialDivider(inset: 0)
                PaperStepper(title: "南界纬度", value: $options.climate.south,
                             range: -90...(options.climate.north - 10), unit: "")
                Text("南北界至少相差 10 度。").font(Theme.kai(13)).foregroundStyle(Theme.ink2)
            }
            .padding(Theme.Layout.cardPadding)
            .background(Theme.paperLight, in: RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous).stroke(Theme.hairline, lineWidth: 0.75))
            .padding(.horizontal, Theme.Layout.pageInset)
        }
    }

    private var setupScale: some View {
        let current = scale
        let name = current.preset?.shortTitle ?? "自定义"
        return VStack(alignment: .leading, spacing: 12) {
            WorldSetupHeading(title: "列国规模", icon: .region,
                              detail: "\(name) · \(current.nations) 国 / \(current.provinces) 州")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: typeSize.isAccessibilitySize ? 1 : 2), spacing: 8) {
                ForEach(selectedTier.scalePresets) { preset in
                    let on = current.preset?.id == preset.id
                    WorldSetupChoice(selected: on) {
                        guard !on else { return }
                        immediateRoll = true
                        updateScale(nations: preset.nations, provinces: preset.provinces, tier: selectedTier)
                    } label: {
                        VStack(spacing: 4) {
                            Text(preset.shortTitle).font(Theme.kai(15))
                            Text("\(preset.nations) 国 · \(preset.provinces) 州")
                                .font(Theme.kai(13)).monospacedDigit()
                                .foregroundStyle(on ? Theme.tealInk : Theme.ink2)
                        }
                        .padding(.vertical, 8)
                    }
                    .accessibilityIdentifier("setup.scale." + preset.id)
                }
            }

            WorldSetupHeading(title: "地图精度", icon: .views, detail: "基础地块约 \((selectedTier.expectedCells + 5_000) / 10_000) 万")
            HStack(spacing: 8) {
                ForEach(MapResolutionTier.allCases) { tier in
                    precisionButton(tier)
                }
            }
            Text("上限 \(selectedTier.maxNations) 国、\(selectedTier.maxProvinces) 州。地块越多，生成越久、占用内存越多。")
                .font(Theme.kai(13)).foregroundStyle(Theme.ink2).fixedSize(horizontal: false, vertical: true)
            if let scaleNotice {
                Text(scaleNotice).font(Theme.kai(14)).foregroundStyle(Theme.tealInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
            EditorialDivider(inset: 0)
            WorldSetupQuantity(title: "国家数", value: Binding(
                get: { scale.nations },
                set: { updateScale(nations: $0, provinces: scale.provinces, tier: selectedTier) }
            ), range: 2...selectedTier.maxNations, unit: "国")
            EditorialDivider(inset: 0)
            WorldSetupQuantity(title: "州郡数", value: Binding(
                get: { scale.provinces },
                set: { updateScale(nations: scale.nations, provinces: $0, tier: selectedTier) }
            ), range: current.nations...selectedTier.maxProvinces, unit: "州")
            Text("每国至少一州。若岛屿分散，建世时会按实际连通情况增加州郡。")
                .font(Theme.kai(13)).foregroundStyle(Theme.ink2).fixedSize(horizontal: false, vertical: true)
            EditorialDivider(inset: 0)
            seedControls
        }
    }

    private func precisionButton(_ tier: MapResolutionTier) -> some View {
        let on = selectedTier == tier
        let installed = installedTiers.contains(tier)
        let title = tier == .standard20K ? "标准" : (tier == .high60K ? "精细" : "极高")
        return WorldSetupChoice(selected: on) {
            guard installed else { showMeshInstall = true; return }
            guard selectedTier != tier else { return }
            let previous = scale
            NativeHost.selectedResolutionTier = tier
            updateScale(nations: previous.nations, provinces: previous.provinces, tier: tier)
            immediateRoll = true
            onTierChanged?()
        } label: {
            VStack(spacing: 4) {
                Text(title).font(Theme.kai(15))
                Text(tier.rawValue.uppercased() + (installed ? "" : " · 下载"))
                    .font(Theme.kai(13)).foregroundStyle(on || !installed ? Theme.tealInk : Theme.ink2)
            }
            .padding(.vertical, 8)
        }
        .accessibilityIdentifier("setup.mesh." + tier.rawValue)
    }

    private var seedControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                WorldSetupHeading(title: "山河种子", icon: .region)
                Button { showSeedBook = true } label: {
                    HStack(spacing: 6) {
                        InkIcon(glyph: .seedBook, size: 16, weight: 1.7)
                        Text("种子簿 · \(seedHistory.count)").font(Theme.kai(14)).monospacedDigit()
                    }
                    .foregroundStyle(Theme.tealInk)
                    .frame(minHeight: GiltTokens.Space.minTouch).fixedSize(horizontal: true, vertical: false)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.giltSubtle)
            }
            HStack(spacing: 8) {
                TextField("山河种子", text: $options.seed, prompt: Text("随机 · \(rolled)").foregroundColor(Theme.ink2))
                    .font(Theme.kai(16)).foregroundStyle(Theme.ink)
                    .keyboardType(.numberPad).textFieldStyle(.plain)
                    .frame(maxWidth: .infinity, minHeight: GiltTokens.Space.minTouch, alignment: .leading)
                    .toolbar {
                        ToolbarItemGroup(placement: .keyboard) {
                            Spacer()
                            Button("完成") {
                                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                            }
                            .foregroundStyle(Theme.tealInk)
                        }
                    }
                if !options.seed.isEmpty {
                    Button {
                        immediateRoll = true
                        options.seed = ""
                    } label: {
                        InkIcon(glyph: .close, size: 14, weight: 1.8).foregroundStyle(Theme.ink2)
                            .frame(width: GiltTokens.Space.minTouch, height: GiltTokens.Space.minTouch)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.giltSubtle).accessibilityLabel("清除输入，使用随机种子")
                }
            }
            .padding(.leading, 12)
            .background(Theme.folioSurface, in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous)
                .strokeBorder(Theme.hairline, lineWidth: 1).allowsHitTesting(false))
        }
    }

    // MARK: - 与正文分区的固定操作栏
    private var bottomActionDock: some View {
        VStack(spacing: 0) {
            Rectangle().fill(GiltTokens.Palette.hairline).frame(height: 1.0)
            HStack(spacing: 8) {
                if let draw {
                    Button {
                        GameFeel.shared.tap()
                        draw(chosen)
                    } label: {
                        HStack(spacing: 6) {
                            InkIcon(glyph: .brush, size: 14.5, weight: 1.75)
                                .foregroundStyle(GiltTokens.Palette.goldDeep)
                            Text("自绘微调").font(GiltTokens.Typography.label).tracking(0.6)
                        }
                        .foregroundStyle(GiltTokens.Palette.ink)
                        .fixedSize(horizontal: true, vertical: false)
                        .frame(height: GiltTokens.Space.dockHeight)
                        .padding(.horizontal, 12)
                        .background(GiltTokens.Palette.wash, in: Capsule())
                        .overlay(Capsule().strokeBorder(GiltTokens.Palette.hairline, lineWidth: 1.0))
                    }
                    .buttonStyle(PressStyle())
                }
                BrassCapsuleCTA(
                    title: "开始推演",
                    glyph: .play,
                    height: GiltTokens.Space.dockHeight
                ) {
                    GameFeel.shared.scrollOpen()
                    start(chosen)
                }
            }
            .padding(.horizontal, Theme.Layout.pageInset)
            .padding(.vertical, 8)
            .background(GiltTokens.Palette.bar)
            .accessibilityIdentifier("setup.actions")
        }
    }

    // MARK: - 宋韵卷轴高清山河预览卡（v18.0.0 可大幅展开 + 框内 1×–6× 捏合缩放拖拽 + 鎏金细丝框 + 全屏 10× 详览）
    private var terrainCard: some View {
        let frameHeight: CGFloat? = {
            switch terrainFrameTier {
            case 1: return 340
            case 2: return 480
            default: return nil
            }
        }()
        let frameLabel: String = {
            switch terrainFrameTier {
            case 0: return "展幅"
            case 1: return "巨幅"
            default: return "收窄"
            }
        }()
        let mapAspect: CGFloat = {
            if let m = inputs?.base, m.width > 10, m.height > 10 {
                return max(1.25, min(2.05, CGFloat(m.width / m.height)))
            }
            return 1.66
        }()
        return VStack(spacing: 0) {
            atlasLegend
            InlineAtlasViewport(image: displayedMap, busy: renderingTerrain, seed: seed) {
                GameFeel.shared.tap()
                if !previewFailed { showFullPreview = true }
            }
            .overlay {
                if previewFailed {
                    VStack(spacing: 4) {
                        Text("这张预览未能绘制").font(Theme.kai(15)).foregroundStyle(Theme.ink)
                        Button {
                            immediateRoll = true
                            failedRequest = nil
                            previewAttempt &+= 1
                            syncTier()
                        } label: {
                            Text("重新预览").font(Theme.kai(15)).foregroundStyle(Theme.tealInk)
                                .frame(minWidth: 110, minHeight: GiltTokens.Space.minTouch).contentShape(Rectangle())
                        }
                        .buttonStyle(.giltStandard)
                    }
                    .padding(12).background(Theme.folioSurface, in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                }
            }
            .modifier(OptionalFrameHeightModifier(height: frameHeight, aspect: mapAspect))
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous)
                .strokeBorder(Theme.hairline, lineWidth: 0.75))
            .padding(.horizontal, 6)
            atlasActions(frameLabel)
            Rectangle().fill(Theme.hairline).frame(height: 0.5).padding(.horizontal, 14)

            VStack(alignment: .leading, spacing: 6) {
                if let st = terrainStats {
                    HStack(spacing: 8) {
                        atlasStat(label: "陆", value: "\(st.landPercent)%")
                        atlasStat(label: "高山", value: "\(st.mountainPercent)%")
                        atlasStat(label: "丘陵", value: "\(st.forestPercent)%")
                        Spacer(minLength: 0)
                        atlasStat(label: "河段", value: "\(st.riverCount)")
                    }
                    Text("陆地占全图，山丘占陆地。河段含支流。")
                        .font(Theme.kai(13)).foregroundStyle(Theme.ink2).fixedSize(horizontal: false, vertical: true)
                } else {
                    Text(previewFailed ? "可更换精度，或返回地貌查看。" : (displayedMap == nil ? "正在勘绘山河…" : "正在更新图层…"))
                        .font(Theme.kai(13)).foregroundStyle(Theme.ink2)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
            .padding(.horizontal, 12).padding(.vertical, 8)
        }
        .background(Theme.folioSurface)
        .clipShape(RoundedRectangle(cornerRadius: GiltTokens.Radius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.card, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.75))
    }

    private var atlasLegend: some View {
        HStack(spacing: 6) {
            Button {
                UIPasteboard.general.string = seed
                GameFeel.shared.tap()
                withAnimation(Motion.tap) { seedCopied = true }
                seedCopySerial &+= 1
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Names.templates.first(where: { $0.id == options.template })?.name ?? options.template)
                        .font(Theme.kai(15)).foregroundStyle(Theme.ink)
                    Text(seedCopied ? "已复制种子" : "#\(seed)")
                        .font(Theme.kai(12)).foregroundStyle(seedCopied ? Theme.tealInk : Theme.ink2)
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.giltStandard)
            .accessibilityHint("复制完整地图种子")
            if refiningExact {
                InkDotMatrixLoader(gridSize: 4, side: 14, tint: Theme.tealInk)
                    .accessibilityLabel("精绘国界")
            }
            HStack(spacing: 0) {
                ForEach(PreviewTab.allCases) { tab in
                    let on = tab == previewTab
                    Button {
                        guard !on else { return }
                        GameFeel.shared.tap()
                        immediateRoll = true
                        withAnimation(GiltMotion.segmentSlide) { previewTab = tab }
                    } label: {
                        Text(tab.rawValue).font(Theme.kai(14)).lineLimit(1)
                            .foregroundStyle(on ? Theme.tealInk : Theme.ink2)
                            .padding(.horizontal, 8).padding(.vertical, 6)
                            .background {
                                if on {
                                    RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous)
                                        .fill(GiltTokens.Palette.mark)
                                        .matchedGeometryEffect(id: "preview-tab", in: previewTabPill)
                                }
                            }
                            .frame(minWidth: GiltTokens.Space.minTouch, minHeight: GiltTokens.Space.minTouch).contentShape(Rectangle())
                    }
                    .buttonStyle(.giltStandard)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(.horizontal, 3)
            .background {
                RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous)
                    .fill(Theme.ink.opacity(0.045)).frame(height: 38)
            }
        }
        .padding(.leading, 14).padding(.trailing, 9).padding(.vertical, 5)
    }

    private func atlasActions(_ frameLabel: String) -> some View {
        HStack(spacing: 3) {
            Button {
                GameFeel.shared.tap()
                withAnimation(Motion.panel) { terrainFrameTier = (terrainFrameTier + 1) % 3 }
            } label: {
                Text(frameLabel).font(Theme.kai(14)).frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.giltStandard)
            Rectangle().fill(Theme.hairline).frame(width: 0.75, height: 14)
            Button {
                GameFeel.shared.tap()
                showFullPreview = true
            } label: {
                HStack(spacing: 6) {
                    InkIcon(glyph: .zoomIn, size: 15, weight: 1.65)
                    Text("详览").font(Theme.kai(14))
                }
                .padding(.horizontal, 6).frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.giltStandard)
            Spacer(minLength: 1)
            Button(action: rollNextSeed) {
                HStack(spacing: 7) {
                    InkIcon(glyph: .refresh, size: 15, weight: 1.65).rotationEffect(.degrees(refreshSpin))
                    Text("换一方山河").font(Theme.kai(15))
                }
                .foregroundStyle(Theme.tealInk)
                .padding(.horizontal, 11).frame(height: 36)
                .background(GiltTokens.Palette.mark, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous))
                .frame(height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.giltStandard)
        }
        .lineLimit(1).minimumScaleFactor(0.85)
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, 9).padding(.vertical, 3)
    }

    private func rollNextSeed() {
        GameFeel.shared.tap()
        withAnimation(reduced ? nil : .snappy(duration: 0.34, extraBounce: 0.10)) {
            refreshSpin += 180
        }
        immediateRoll = true
        options.seed = ""
        rolled = String(UInt32.random(in: 0...UInt32.max))
    }

    private func recordSeedHistory(seed: String, template: String, stats: PreviewWorld.ThumbnailStats) {
        if let idx = seedHistory.firstIndex(where: { $0.seed == seed && $0.template == template }) {
            var existing = seedHistory.remove(at: idx)
            existing = SeedBookEntry(
                id: existing.id, seed: seed, template: template,
                landPercent: stats.landPercent, riverCount: stats.riverCount, starred: existing.starred
            )
            seedHistory.insert(existing, at: 0)
        } else {
            let entry = SeedBookEntry(
                id: "\(seed)|\(template)",
                seed: seed,
                template: template,
                landPercent: stats.landPercent,
                riverCount: stats.riverCount,
                starred: false
            )
            seedHistory.insert(entry, at: 0)
            // 保留全部收藏种子 + 最近 8 颗普通种子
            var normalSeen = 0
            seedHistory = seedHistory.filter { item in
                if item.starred { return true }
                normalSeen += 1
                return normalSeen <= 8
            }
        }
    }

    private func atlasStat(label: String, value: String) -> some View {
        HStack(spacing: 2.5) {
            Text(label).font(Theme.caption).foregroundStyle(Theme.ink2).lineLimit(1).fixedSize(horizontal: true, vertical: false)
            EditorialValueText(value, size: 13, color: Theme.ink)
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    @MainActor
    private func drawTerrainProgressive(_ request: WorldSetupPreviewRequest) async {
        guard request != rendered?.request else { return }
        let fast = immediateRoll || rendered == nil
        immediateRoll = false
        failedRequest = nil
        // 旧网格可供其他模式继续使用，此处不可把它冠以新档位名称展示。
        guard let inputs, inputs.grid.points.count == request.tier.expectedCells else {
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            guard !Task.isCancelled, request == previewRequest else { return }
            failedRequest = request
            return
        }
        if !fast {
            try? await Task.sleep(nanoseconds: 150_000_000)
        }
        guard !Task.isCancelled, request == previewRequest else { return }
        let result = await WorldSetupRenderer.shared.render(request, inputs: inputs)
        guard !Task.isCancelled, request == previewRequest else { return }
        guard let result else {
            failedRequest = request
            return
        }
        withAnimation(reduced ? nil : Motion.fade) { rendered = (request, result.0, result.1) }
        recordSeedHistory(seed: request.seed, template: request.template, stats: result.1)
    }

    /// 金线卷首二选一书页卡（未选素白细线 / 选中淡金荧光晕底 + 1pt 淡金线框 + 交互青重点）。
    private func choice(_ id: String, _ title: String, _ glyph: InkGlyph, _ note: String, selection: Binding<String>) -> some View {
        let on = selection.wrappedValue == id
        return WorldSetupChoice(selected: on, radius: Theme.Control.cornerCard) {
            withAnimation(reduced ? nil : Motion.tap) { selection.wrappedValue = id }
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    InkIcon(glyph: glyph, size: 18, weight: 1.7, filled: on)
                        .foregroundStyle(on ? Theme.tealInk : Theme.ink2)
                    Text(title).font(Theme.kai(15)).fixedSize(horizontal: false, vertical: true)
                }
                Text(note).font(Theme.kai(13)).foregroundStyle(Theme.ink2).fixedSize(horizontal: false, vertical: true)
            }
            .padding(12).frame(maxWidth: .infinity, minHeight: 84, alignment: .topLeading)
        }
    }
}

/// 将每次缩放的刷新限制在图像所在的视图。原倍率不注册单指拖动，交还给外层滚动页。
private struct InlineAtlasViewport: View {
    let image: UIImage?
    let busy: Bool
    let seed: String
    let open: () -> Void
    @State private var scale: CGFloat = 1
    @State private var anchorScale: CGFloat = 1
    @State private var pan: CGSize = .zero
    @State private var anchorPan: CGSize = .zero

    private func bounded(_ offset: CGSize, in box: CGSize) -> CGSize {
        guard let size = image?.size, size.width > 0, size.height > 0 else { return .zero }
        let fit = min(box.width / size.width, box.height / size.height)
        let x = max(0, (size.width * fit * scale - box.width) / 2)
        let y = max(0, (size.height * fit * scale - box.height) / 2)
        return CGSize(width: min(x, max(-x, offset.width)), height: min(y, max(-y, offset.height)))
    }

    private func reset() {
        scale = 1
        anchorScale = 1
        pan = .zero
        anchorPan = .zero
    }

    var body: some View {
        GeometryReader { reader in
            let box = reader.size
            ZStack {
                Theme.seaColor("warmPaper")
                if let image {
                    Image(uiImage: image).resizable().interpolation(.high).scaledToFit()
                        .scaleEffect(scale).offset(pan)
                        .id(ObjectIdentifier(image)).transition(.opacity)
                } else if busy {
                    VStack(spacing: 8) {
                        InkDotMatrixLoader(gridSize: 6, side: 26, tint: Theme.tealInk)
                        Text("勘绘中").font(Theme.kai(13)).foregroundStyle(Theme.ink2)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(GiltTokens.Palette.hudSurface, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous).strokeBorder(GiltTokens.Palette.cardTopRim, lineWidth: 0.75))
                }
            }
            .frame(width: box.width, height: box.height)
            .clipped().contentShape(Rectangle())
            .gesture(MagnificationGesture()
                .onChanged { value in
                    scale = min(6, max(1, anchorScale * value))
                    pan = bounded(pan, in: box)
                }
                .onEnded { _ in
                    if scale < 1.04 { reset() }
                    anchorScale = scale
                    anchorPan = pan
                })
            .simultaneousGesture(scale > 1.01 ? DragGesture(minimumDistance: 5)
                .onChanged { g in
                    pan = bounded(CGSize(width: anchorPan.width + g.translation.width,
                                         height: anchorPan.height + g.translation.height), in: box)
                }
                .onEnded { _ in anchorPan = pan } : nil)
            .onTapGesture(perform: open)
            .onChange(of: box) { _, size in
                pan = bounded(pan, in: size)
                anchorPan = pan
            }
            .onChange(of: seed) { _, _ in reset() }
            .overlay(alignment: .bottomLeading) {
                if scale > 1.03 {
                    Button {
                        withAnimation(Motion.tap) { reset() }
                    } label: {
                        Text(String(format: "%.1f× 复原", scale)).font(Theme.kai(13)).foregroundStyle(Theme.tealInk)
                            .padding(.horizontal, 10).padding(.vertical, 7)
                            .background(Theme.folioSurface, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                            .frame(height: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.giltStandard).padding(.leading, 8)
                }
            }
        }
    }
}

/// v17.3.0 全屏舆图捏合详览页（1×–4× 双指缩放与拖拽查河道关隘 + 实时切换地貌/势力/水系）。
private struct AtlasFullPreviewSheet: View {
    let image: UIImage?
    let stats: PreviewWorld.ThumbnailStats?
    let templateName: String
    let seed: String
    @Binding var previewTab: NewWorldSheet.PreviewTab
    let updating: Bool
    let previewFailed: Bool
    let onRoll: () -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var scale: CGFloat = 1.0
    @State private var lastScale: CGFloat = 1.0
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "山河舆图详览", subtitle: "\(templateName) · 种子 #\(seed.prefix(8))", seal: "舆")
                .padding(.top, 14)

            EditorialDivider(inset: 0)
                .padding(.top, 8)

            ZStack {
                Theme.seaColor("warmPaper")
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .scaleEffect(scale)
                        .offset(offset)
                        .gesture(
                            MagnificationGesture()
                                .onChanged { val in
                                    scale = max(1.0, min(10.0, lastScale * val))
                                }
                                .onEnded { _ in
                                    lastScale = scale
                                    if scale <= 1.02 {
                                        withAnimation(Motion.tap) { scale = 1.0; lastScale = 1.0; offset = .zero; lastOffset = .zero }
                                    }
                                }
                        )
                        .simultaneousGesture(
                            DragGesture()
                                .onChanged { g in
                                    guard scale > 1.05 else { return }
                                    offset = CGSize(width: lastOffset.width + g.translation.width, height: lastOffset.height + g.translation.height)
                                }
                                .onEnded { _ in
                                    lastOffset = offset
                                }
                        )
                        .onTapGesture(count: 2) {
                            GameFeel.shared.tap()
                            withAnimation(Motion.panel) {
                                if scale > 1.1 {
                                    scale = 1.0; lastScale = 1.0; offset = .zero; lastOffset = .zero
                                } else {
                                    scale = 2.4; lastScale = 2.4
                                }
                            }
                        }
                } else {
                    Text(previewFailed ? "预览失败，请收起后重试" : "正在勘绘山河…")
                        .font(Theme.kai(15)).foregroundStyle(Theme.ink)
                        .padding(12).background(Theme.folioSurface, in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            .overlay(alignment: .topTrailing) {
                HStack(spacing: 2) {
                    ForEach(NewWorldSheet.PreviewTab.allCases) { tab in
                        let on = previewTab == tab
                        Button {
                            GameFeel.shared.tap()
                            withAnimation(Motion.tap) { previewTab = tab }
                        } label: {
                            Text(tab.rawValue).font(Theme.caption)
                                .foregroundStyle(on ? Theme.tealInk : Theme.ink)
                                .padding(.horizontal, 10)
                                .frame(minWidth: GiltTokens.Space.minTouch, minHeight: GiltTokens.Space.minTouch)
                                .background {
                                    if on {
                                        RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous)
                                            .fill(Theme.mark)
                                    }
                                }
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.giltStandard)
                    }
                }
                .padding(3)
                .background(Theme.paperLight.opacity(0.95), in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous).stroke(Theme.hairline, lineWidth: 0.75))
                .padding(14)
            }
            .onChange(of: seed) { _, _ in
                scale = 1
                lastScale = 1
                offset = .zero
                lastOffset = .zero
            }
            HStack(spacing: 6) {
                Text(updating ? "正在更新图层…" : "\(String(format: "%.1f×", scale))  ·  双指缩放，双击复原")
                    .font(Theme.kai(13)).foregroundStyle(Theme.ink2).lineLimit(2)
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    Button {
                        withAnimation(GiltMotion.pressSpring) {
                            scale = max(1.0, scale / 1.6); lastScale = scale
                            if scale <= 1.03 { offset = .zero; lastOffset = .zero }
                        }
                    } label: {
                        InkIcon(glyph: .minus, size: 13.5, weight: 1.8)
                            .foregroundStyle(Theme.ink)
                            .frame(width: 44, height: 44)
                            .background(Theme.paperLight.opacity(0.94), in: RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous).stroke(Theme.hairline, lineWidth: 0.8))
                    }
                    .buttonStyle(.giltStandard)

                    Button {
                        withAnimation(GiltMotion.pressSpring) {
                            scale = min(10.0, scale * 1.6); lastScale = scale
                        }
                    } label: {
                        InkIcon(glyph: .plus, size: 13.5, weight: 1.8)
                            .foregroundStyle(Theme.ink)
                            .frame(width: 44, height: 44)
                            .background(Theme.paperLight.opacity(0.94), in: RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous).stroke(Theme.hairline, lineWidth: 0.8))
                    }
                    .buttonStyle(.giltStandard)
                }
            }
            .padding(.horizontal, Theme.Layout.pageInset).padding(.vertical, 5)
            .background(Theme.folioSurface)

            EditorialDivider(inset: 0)
            HStack(spacing: 10) {
                if let st = stats {
                    EditorialValueText("陆\(st.landPercent)% · 山\(st.mountainPercent)% · 河\(st.riverCount)脉", size: 13, color: Theme.ink2)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                Spacer(minLength: 4)
                Button {
                    onRoll()
                } label: {
                    HStack(spacing: 5) {
                        InkIcon(glyph: .refresh, size: 13.5, weight: 1.75)
                        Text("换一方").font(Theme.label)
                    }
                    .foregroundStyle(Theme.tealInk)
                    .padding(.horizontal, 12).frame(height: 44)
                    .background(GiltTokens.Palette.mark, in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous).stroke(Theme.goldRim.opacity(0.75), lineWidth: 0.85))
                }
                .buttonStyle(PressStyle())

                Button {
                    GameFeel.shared.tap()
                    dismiss()
                } label: {
                    Text("收起").font(Theme.label)
                        .foregroundStyle(Theme.ink)
                        .padding(.horizontal, 14).frame(height: GiltTokens.Space.minTouch)
                        .background(Theme.paperLight, in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous).stroke(Theme.line, lineWidth: 0.75))
                }
                .buttonStyle(PressStyle())
            }
            .padding(.horizontal, Theme.Layout.pageInset)
            .padding(.vertical, 12)
            .background(Theme.paper)
        }
    }
}

/// v17.3.0 山河种子簿（记录最近 8 颗预览种子 + 收藏星标 + 1 键回退与复制分享码）。
private struct SeedHistoryBookSheet: View {
    @Binding var entries: [NewWorldSheet.SeedBookEntry]
    let currentSeed: String
    let onSelect: (NewWorldSheet.SeedBookEntry) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "山河种子簿", subtitle: "最近勘绘与星标典藏，轻点即可回溯山河", seal: "簿")
                .padding(.top, 14)
            EditorialDivider(inset: 0)
                .padding(.top, 8)

            if entries.isEmpty {
                VStack(spacing: 10) {
                    Spacer()
                    InkIcon(glyph: .seedBook, size: 32, weight: 1.4).foregroundStyle(Theme.ink2.opacity(0.55))
                    Text("尚无历史种子记录").font(Theme.section).foregroundStyle(Theme.ink2)
                    Text("在建世页点击「换一方山河」后，将自动载入此簿。").font(Theme.caption).foregroundStyle(Theme.ink2)
                    Spacer()
                }
                .padding(Theme.Layout.pageInset)
            } else {
                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(entries) { entry in
                            let isCur = entry.seed == currentSeed
                            let tplName = Names.templates.first(where: { $0.id == entry.template })?.name ?? entry.template
                            HStack(spacing: 10) {
                                Button {
                                    onSelect(entry)
                                } label: {
                                    HStack(spacing: 10) {
                                        TerrainSilhouette(template: entry.template, active: isCur)
                                            .frame(width: 42, height: 42)
                                        VStack(alignment: .leading, spacing: 3) {
                                            HStack(spacing: 6) {
                                                Text(tplName).font(Theme.serif(15)).foregroundStyle(isCur ? Theme.tealInk : Theme.ink)
                                                Text("#\(entry.seed)")
                                                    .font(Theme.numeral(12.5))
                                                    .foregroundStyle(Theme.ink2)
                                                    .monospacedDigit()
                                                    .lineLimit(1)
                                            }
                                            EditorialValueText("陆地 \(entry.landPercent)% · 河流 \(entry.riverCount)脉", size: 12, color: Theme.ink2)
                                        }
                                        Spacer(minLength: 4)
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.giltRow)

                                Button {
                                    GameFeel.shared.tap()
                                    UIPasteboard.general.string = entry.seed
                                } label: {
                                    InkIcon(glyph: .export, size: 15, weight: 1.65)
                                        .foregroundStyle(Theme.ink2)
                                        .frame(width: 36, height: 36)
                                        .background(Theme.wash.opacity(0.6), in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous))
                                }
                                .buttonStyle(PressStyle())

                                Button {
                                    GameFeel.shared.tap()
                                    if let idx = entries.firstIndex(where: { $0.id == entry.id }) {
                                        entries[idx].starred.toggle()
                                    }
                                } label: {
                                    InkIcon(glyph: .star, size: 16, weight: 1.7, filled: entry.starred)
                                        .foregroundStyle(entry.starred ? Theme.gold : Theme.ink2)
                                        .frame(width: 36, height: 36)
                                        .background(entry.starred ? Theme.gold.opacity(0.12) : Theme.wash.opacity(0.6), in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous))
                                }
                                .buttonStyle(PressStyle())
                            }
                            .padding(11)
                            .background(isCur ? Theme.tealInk.opacity(0.06) : Theme.paperLight, in: RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous).stroke(isCur ? Theme.tealInk.opacity(0.6) : Theme.hairline, lineWidth: isCur ? 1.1 : 0.75))
                        }
                    }
                    .padding(Theme.Layout.pageInset)
                }
                .scrollIndicators(.hidden)
            }

            EditorialDivider(inset: 0)
            HStack {
                Spacer()
                Button {
                    GameFeel.shared.tap()
                    dismiss()
                } label: {
                    Text("关闭种子簿").font(Theme.label)
                        .foregroundStyle(Theme.ink)
                        .padding(.horizontal, 18).frame(height: 40)
                        .background(Theme.paperLight, in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous).stroke(Theme.line, lineWidth: 0.75))
                }
                .buttonStyle(PressStyle())
            }
            .padding(.horizontal, Theme.Layout.pageInset)
            .padding(.vertical, 10)
            .background(Theme.paper)
        }
    }
}

/// 开局选图页 4 种「山河格局」的精细微型等高线舆图缩略图（多大陆 / 联合大陆 / 群岛 / 高山大岛）：
/// 采用闭合 Catmull-Rom 有机海岸曲线、浅滩晕圈、多层海拔等高线、山脊人字峰与海浪纹绘就，彻底告别粗糙多边形。
private struct TerrainSilhouette: View {
    let template: String
    let active: Bool

    /// 将控制点列表生成顺滑闭合的有机海岸曲线（Catmull-Rom 样条转三次贝塞尔）。
    private static func organicLoop(_ pts: [(CGFloat, CGFloat)], in size: CGSize) -> Path {
        let n = pts.count
        guard n >= 3 else { return Path() }
        let cg = pts.map { CGPoint(x: $0.0 * size.width, y: $0.1 * size.height) }
        var p = Path()
        p.move(to: cg[0])
        for i in 0..<n {
            let p0 = cg[(i - 1 + n) % n]
            let p1 = cg[i]
            let p2 = cg[(i + 1) % n]
            let p3 = cg[(i + 2) % n]
            let c1 = CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: p1.y + (p2.y - p0.y) / 6)
            let c2 = CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: p2.y - (p3.y - p1.y) / 6)
            p.addCurve(to: p2, control1: c1, control2: c2)
        }
        p.closeSubpath()
        return p
    }

    var body: some View {
        let seaTop = active ? Color(red: 0.66, green: 0.80, blue: 0.83).opacity(0.62) : Color(red: 0.72, green: 0.82, blue: 0.84).opacity(0.46)
        let seaBot = active ? Color(red: 0.48, green: 0.67, blue: 0.74).opacity(0.58) : Color(red: 0.56, green: 0.71, blue: 0.77).opacity(0.42)
        let shoalColor = Color(red: 0.82, green: 0.89, blue: 0.88).opacity(active ? 0.84 : 0.72)
        let landBase = Color(red: 0.86, green: 0.80, blue: 0.65).opacity(active ? 1.0 : 0.94)
        let landMid = Color(red: 0.71, green: 0.74, blue: 0.52).opacity(active ? 0.84 : 0.74)
        let landHigh = Color(red: 0.64, green: 0.54, blue: 0.37).opacity(active ? 0.76 : 0.66)
        let coastStroke = active ? Theme.ink.opacity(0.76) : Theme.ink.opacity(0.58)
        let contourStroke = active ? Theme.ink.opacity(0.32) : Theme.ink.opacity(0.24)
        let waveStroke = Color(red: 0.26, green: 0.46, blue: 0.56).opacity(active ? 0.56 : 0.42)
        let ridgeStroke = Theme.goldDeep.opacity(active ? 0.90 : 0.72)

        ZStack {
            RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous)
                .fill(LinearGradient(colors: [seaTop, seaBot], startPoint: .topLeading, endPoint: .bottomTrailing))
            Canvas { ctx, size in
                let w = size.width, h = size.height

                // 微弱航海经纬格线
                var grid = Path()
                grid.move(to: CGPoint(x: w * 0.5, y: 2)); grid.addLine(to: CGPoint(x: w * 0.5, y: h - 2))
                grid.move(to: CGPoint(x: 2, y: h * 0.5)); grid.addLine(to: CGPoint(x: w - 2, y: h * 0.5))
                ctx.stroke(grid, with: .color(waveStroke.opacity(0.35)), style: StrokeStyle(lineWidth: 0.5, dash: [2, 2.5]))

                func drawWave(_ x: CGFloat, _ y: CGFloat, _ span: CGFloat) {
                    var wp = Path()
                    let x0 = x * w, y0 = y * h, sw = span * w
                    wp.move(to: CGPoint(x: x0, y: y0))
                    wp.addQuadCurve(to: CGPoint(x: x0 + sw * 0.5, y: y0), control: CGPoint(x: x0 + sw * 0.25, y: y0 - 1.8))
                    wp.addQuadCurve(to: CGPoint(x: x0 + sw, y: y0), control: CGPoint(x: x0 + sw * 0.75, y: y0 + 1.8))
                    ctx.stroke(wp, with: .color(waveStroke), style: StrokeStyle(lineWidth: 0.85, lineCap: .round))
                }

                func drawLand(_ pts: [(CGFloat, CGFloat)], contour: [(CGFloat, CGFloat)]? = nil, high: [(CGFloat, CGFloat)]? = nil) {
                    let path = Self.organicLoop(pts, in: size)
                    // 沿海浅滩晕圈
                    ctx.stroke(path, with: .color(shoalColor), style: StrokeStyle(lineWidth: 3.4, lineJoin: .round))
                    // 陆地底色与海岸线
                    ctx.fill(path, with: .color(landBase))
                    if let c = contour {
                        let cp = Self.organicLoop(c, in: size)
                        ctx.fill(cp, with: .color(landMid))
                        ctx.stroke(cp, with: .color(contourStroke), style: StrokeStyle(lineWidth: 0.65, lineJoin: .round))
                    }
                    if let hi = high {
                        let hp = Self.organicLoop(hi, in: size)
                        ctx.fill(hp, with: .color(landHigh))
                        ctx.stroke(hp, with: .color(contourStroke), style: StrokeStyle(lineWidth: 0.65, lineJoin: .round))
                    }
                    ctx.stroke(path, with: .color(coastStroke), style: StrokeStyle(lineWidth: 1.05, lineJoin: .round))
                }

                func drawPeak(_ cx: CGFloat, _ cy: CGFloat, _ rw: CGFloat, _ rh: CGFloat, snow: Bool = false) {
                    var m = Path()
                    m.move(to: CGPoint(x: (cx - rw) * w, y: (cy + rh) * h))
                    m.addLine(to: CGPoint(x: cx * w, y: (cy - rh) * h))
                    m.addLine(to: CGPoint(x: (cx + rw) * w, y: (cy + rh) * h))
                    ctx.stroke(m, with: .color(ridgeStroke), style: StrokeStyle(lineWidth: 1.15, lineCap: .round, lineJoin: .round))
                    if snow {
                        var sn = Path()
                        sn.move(to: CGPoint(x: (cx - rw * 0.42) * w, y: (cy - rh * 0.14) * h))
                        sn.addLine(to: CGPoint(x: cx * w, y: (cy - rh) * h))
                        sn.addLine(to: CGPoint(x: (cx + rw * 0.42) * w, y: (cy - rh * 0.14) * h))
                        sn.closeSubpath()
                        ctx.fill(sn, with: .color(Theme.onAccent.opacity(active ? 0.96 : 0.86)))
                    }
                }

                switch template {
                case "pangea":
                    // 联合大陆：气势恢宏的中央主陆 + 东南海湾 + 双阶等高圈 + 纵贯山脊
                    drawLand(
                        [(0.16, 0.34), (0.28, 0.16), (0.52, 0.13), (0.76, 0.22), (0.86, 0.42),
                         (0.78, 0.62), (0.64, 0.56), (0.58, 0.78), (0.36, 0.84), (0.18, 0.70), (0.12, 0.52)],
                        contour: [(0.26, 0.38), (0.42, 0.24), (0.66, 0.28), (0.72, 0.46), (0.54, 0.66), (0.30, 0.66)],
                        high: [(0.38, 0.42), (0.52, 0.34), (0.60, 0.46), (0.46, 0.54)]
                    )
                    drawPeak(0.45, 0.42, 0.065, 0.06)
                    drawPeak(0.55, 0.44, 0.055, 0.05)
                    drawWave(0.70, 0.78, 0.18)
                    drawWave(0.10, 0.86, 0.16)

                case "archipelago":
                    // 群岛：大小错落的七座弧形列岛与环礁，海波萦绕
                    drawWave(0.38, 0.49, 0.22)
                    drawWave(0.12, 0.76, 0.18)
                    drawWave(0.66, 0.20, 0.18)
                    drawLand(
                        [(0.12, 0.28), (0.26, 0.16), (0.42, 0.22), (0.38, 0.38), (0.20, 0.40)],
                        contour: [(0.22, 0.26), (0.32, 0.24), (0.32, 0.33), (0.21, 0.33)]
                    )
                    drawLand(
                        [(0.54, 0.30), (0.70, 0.26), (0.84, 0.36), (0.78, 0.50), (0.60, 0.48)],
                        contour: [(0.64, 0.36), (0.74, 0.35), (0.74, 0.43), (0.64, 0.42)]
                    )
                    drawLand([(0.18, 0.58), (0.34, 0.54), (0.40, 0.66), (0.28, 0.72), (0.16, 0.66)])
                    drawLand(
                        [(0.52, 0.64), (0.68, 0.60), (0.80, 0.70), (0.72, 0.84), (0.54, 0.80)],
                        contour: [(0.60, 0.70), (0.70, 0.69), (0.69, 0.77), (0.60, 0.76)]
                    )
                    // 散布小礁屿
                    drawLand([(0.44, 0.16), (0.52, 0.14), (0.53, 0.22), (0.45, 0.23)])
                    drawLand([(0.41, 0.76), (0.48, 0.75), (0.49, 0.83), (0.42, 0.84)])
                    drawLand([(0.82, 0.56), (0.89, 0.55), (0.90, 0.62), (0.83, 0.63)])

                case "highIsland":
                    // 高山大岛：轮廓峻拔的大岛 + 三阶同心等高线 + 层叠山脊雪峰
                    drawWave(0.08, 0.22, 0.16)
                    drawWave(0.76, 0.82, 0.16)
                    drawLand(
                        [(0.14, 0.50), (0.24, 0.24), (0.48, 0.15), (0.74, 0.22), (0.86, 0.46),
                         (0.78, 0.74), (0.52, 0.84), (0.24, 0.76)],
                        contour: [(0.24, 0.50), (0.34, 0.30), (0.54, 0.26), (0.72, 0.36), (0.72, 0.62), (0.50, 0.72), (0.28, 0.64)],
                        high: [(0.34, 0.50), (0.44, 0.36), (0.62, 0.40), (0.62, 0.58), (0.44, 0.62)]
                    )
                    drawPeak(0.38, 0.52, 0.085, 0.085, snow: false)
                    drawPeak(0.62, 0.52, 0.085, 0.085, snow: false)
                    drawPeak(0.50, 0.44, 0.115, 0.13, snow: true)

                case "inlandSea":
                    // 内海环陆（地中海式）：环形大陆合围中央内海 + 出口海峡
                    drawLand(
                        [(0.10, 0.28), (0.28, 0.12), (0.74, 0.12), (0.90, 0.28),
                         (0.88, 0.42), (0.72, 0.34), (0.30, 0.34), (0.20, 0.50),
                         (0.32, 0.68), (0.72, 0.68), (0.88, 0.58), (0.90, 0.74),
                         (0.72, 0.88), (0.26, 0.88), (0.10, 0.70)],
                        contour: [(0.16, 0.26), (0.34, 0.18), (0.68, 0.18), (0.80, 0.26), (0.34, 0.26)]
                    )
                    drawWave(0.36, 0.48, 0.28)
                    drawWave(0.42, 0.57, 0.20)
                    drawPeak(0.48, 0.21, 0.06, 0.05)

                case "twinStrait":
                    // 双陆夹峡：东西双大陆夹一道弯曲中央海峡 + 咽喉小岛
                    drawWave(0.43, 0.22, 0.16)
                    drawWave(0.41, 0.78, 0.16)
                    drawLand(
                        [(0.06, 0.16), (0.36, 0.14), (0.44, 0.34), (0.36, 0.54), (0.42, 0.76), (0.32, 0.88), (0.06, 0.84)],
                        contour: [(0.14, 0.26), (0.28, 0.28), (0.30, 0.66), (0.14, 0.72)]
                    )
                    drawLand(
                        [(0.62, 0.14), (0.94, 0.16), (0.94, 0.84), (0.66, 0.88), (0.58, 0.68), (0.64, 0.46), (0.56, 0.30)],
                        contour: [(0.70, 0.28), (0.86, 0.26), (0.86, 0.72), (0.70, 0.66)]
                    )
                    drawLand([(0.46, 0.44), (0.54, 0.42), (0.55, 0.54), (0.45, 0.55)])
                    drawPeak(0.22, 0.46, 0.055, 0.05)
                    drawPeak(0.78, 0.48, 0.055, 0.05)

                case "tectonic":
                    // 板块造山：斜向挤压碰撞的双板块大陆 + 绵延雪顶造山带 + 弧后海沟波纹
                    drawWave(0.10, 0.22, 0.16)
                    drawWave(0.72, 0.78, 0.18)
                    drawLand(
                        [(0.12, 0.46), (0.28, 0.22), (0.56, 0.14), (0.76, 0.24), (0.64, 0.48),
                         (0.78, 0.62), (0.52, 0.82), (0.24, 0.78), (0.10, 0.62)],
                        contour: [(0.24, 0.48), (0.40, 0.28), (0.62, 0.26), (0.56, 0.56), (0.34, 0.68)],
                        high: [(0.34, 0.48), (0.48, 0.34), (0.58, 0.38), (0.44, 0.56)]
                    )
                    drawPeak(0.39, 0.48, 0.068, 0.068, snow: true)
                    drawPeak(0.49, 0.39, 0.072, 0.074, snow: true)
                    drawPeak(0.57, 0.33, 0.058, 0.058, snow: true)
                    drawLand([(0.76, 0.38), (0.88, 0.36), (0.91, 0.50), (0.80, 0.52)])

                default: // continents
                    // 多大陆：隔海相望的三大有机大陆 + 曲折海湾 + 海峡波纹 + 内陆高地等高线
                    drawWave(0.41, 0.54, 0.18)
                    drawWave(0.45, 0.22, 0.15)
                    // 西北主陆
                    drawLand(
                        [(0.10, 0.26), (0.26, 0.14), (0.43, 0.20), (0.45, 0.38), (0.34, 0.48),
                         (0.38, 0.64), (0.22, 0.72), (0.10, 0.56)],
                        contour: [(0.18, 0.30), (0.32, 0.24), (0.34, 0.40), (0.22, 0.54)]
                    )
                    drawPeak(0.26, 0.34, 0.06, 0.055)
                    // 东南主陆
                    drawLand(
                        [(0.58, 0.24), (0.78, 0.16), (0.90, 0.32), (0.86, 0.56), (0.72, 0.72),
                         (0.56, 0.62), (0.60, 0.44), (0.52, 0.36)],
                        contour: [(0.66, 0.32), (0.80, 0.28), (0.80, 0.52), (0.66, 0.54)]
                    )
                    drawPeak(0.73, 0.41, 0.06, 0.055)
                    // 南方海岛
                    drawLand([(0.34, 0.76), (0.50, 0.74), (0.54, 0.85), (0.38, 0.87)])
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous)
                    .stroke(active ? Theme.tealInk.opacity(0.78) : Theme.ink.opacity(0.20), lineWidth: active ? 1.1 : 0.85)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11.5, style: .continuous)
                    .stroke(active ? Theme.goldRim.opacity(0.55) : Theme.gold.opacity(0.26), lineWidth: 0.55)
                    .padding(1.8)
            )
        }
    }
}

/// 顶栏不随进度切换身份。返回与跳过有各自独立的 44pt 热区。
struct LoadingTopBar: View {
    let started: Bool
    let skipQueued: Bool
    let onCancel: () -> Void
    let onSkip: () -> Void
    var onFrameMeasured: ((CGRect) -> Void)? = nil

    var body: some View {
        HStack(spacing: 12) {
            Button {
                GameFeel.shared.tap()
                onCancel()
            } label: {
                HStack(spacing: 5) {
                    PhosphorIcon(glyph: .chevronLeft, size: 12, weight: .light)
                    Text("返回标题").font(Theme.label)
                }
                .foregroundStyle(Theme.ink)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.giltSubtle)
            .accessibilityIdentifier("loading.return")
            .opacity(started ? 0 : 1)
            .accessibilityHidden(started)
            .disabled(started)

            Spacer(minLength: 0)
            Button {
                GameFeel.shared.tap()
                onSkip()
            } label: {
                HStack(spacing: 6) {
                    if !skipQueued { InkIcon(glyph: .play, size: 11, weight: 1.8) }
                    Text(skipQueued ? "已跳过展卷" : "跳过展卷")
                        .font(Theme.label)
                        .lineLimit(1)
                }
                .foregroundStyle(Theme.ink)
                .padding(.horizontal, 12)
                .frame(minHeight: 34)
                .background(Theme.paperLight.opacity(0.97), in: RoundedRectangle(cornerRadius: GiltTokens.Radius.hud, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: GiltTokens.Radius.hud, style: .continuous)
                        .strokeBorder(Theme.goldRim.opacity(0.62), lineWidth: 0.8)
                )
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.giltSubtle)
            .disabled(skipQueued)
            .accessibilityIdentifier("loading.top.action")
            .accessibilityLabel(skipQueued ? "已跳过展卷，正在加载" : "跳过展卷")
            .background {
                if let onFrameMeasured {
                    GeometryReader { g in
                        Color.clear
                            .onAppear { onFrameMeasured(g.frame(in: .global)) }
                            .onChange(of: g.frame(in: .global)) { _, next in onFrameMeasured(next) }
                    }
                }
            }
        }
        .padding(.horizontal, Theme.Layout.pageInset)
        .padding(.top, 8)
    }
}

/// v38.9.3：慢加载自救条（仅 1 Hz 轻量周期刷新；加载满 8 秒后温和淡入，提供已用时、取消与一键降档）。
struct LoadingSlowRecoveryBar: View {
    let launchStore: LaunchStore
    let maxWidth: CGFloat
    let onCancel: () -> Void
    let onDowngrade: ((MapResolutionTier) -> Void)?

    var body: some View {
        if !ShotTour.on, let started = launchStore.startedAt {
            TimelineView(.periodic(from: started, by: 1.0)) { context in
                let elapsed = max(0, context.date.timeIntervalSince(started))
                let show = elapsed >= 8.0 && !launchStore.readyToEnter && !launchStore.revealStarted
                if show {
                    let tier = launchStore.currentTier
                    let can60 = onDowngrade != nil && tier == .ultra120K && MeshCatalog.isAvailable(.high60K, hotPackRoot: HotPackManager.rootURL)
                    let can20 = onDowngrade != nil && tier != .standard20K
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            Text("已用时 \(Int(elapsed)) 秒 · 超大图首次划界耗时较长")
                                .font(Theme.caption)
                                .foregroundStyle(Theme.ink2)
                                .monospacedDigit()
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                            Spacer(minLength: 4)
                        }
                        HStack(spacing: 8) {
                            if can60, let onDowngrade {
                                Button {
                                    GameFeel.shared.tap()
                                    onDowngrade(.high60K)
                                } label: {
                                    Text("改用 6 万高精")
                                        .font(Theme.caption)
                                        .foregroundStyle(Theme.onAccent)
                                        .padding(.horizontal, 11)
                                        .frame(height: 32)
                                        .background(Theme.commandSurface, in: Capsule())
                                        .frame(minHeight: 44)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(PressStyle())
                            }
                            if can20, let onDowngrade {
                                Button {
                                    GameFeel.shared.tap()
                                    onDowngrade(.standard20K)
                                } label: {
                                    Text("改用 2 万标准")
                                        .font(Theme.caption)
                                        .foregroundStyle(Theme.ink)
                                        .padding(.horizontal, 11)
                                        .frame(height: 32)
                                        .background(Theme.paperLight, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                                        .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous).stroke(Theme.line, lineWidth: 0.75))
                                        .frame(minHeight: 44)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.giltStandard)
                            }
                            Spacer(minLength: 0)
                            Button {
                                onCancel()
                            } label: {
                                Text("取消")
                                    .font(Theme.caption)
                                    .foregroundStyle(Theme.ink2)
                                    .padding(.horizontal, 10)
                                    .frame(minWidth: 44, minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.giltSubtle)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .frame(maxWidth: maxWidth, alignment: .leading)
                    .background(Theme.paperLight.opacity(0.92), in: RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous)
                            .stroke(Theme.hairline, lineWidth: 0.75)
                            .allowsHitTesting(false)
                    )
                    .transition(.opacity)
                }
            }
        }
    }
}

/// 保留剧本导览，预览只由这一层绘制。地图就绪后整层交给实时地形。
struct LaunchingBackdropView: View {
    let launchStore: LaunchStore
    let ocean: String
    var onEnterMap: () -> Void = {}
    var onPinBriefing: () -> Void = {}
    var onCancel: () -> Void = {}
    var onDowngrade: ((MapResolutionTier) -> Void)? = nil

    var body: some View {
        if let backdrop = launchStore.backdrop {
            let ready = launchStore.readyToEnter
            let note = launchStore.note

            ZStack {
                GiltTokens.Palette.canvas.ignoresSafeArea()

                GeometryReader { geo in
                    let isCompactH = geo.size.height < 520
                    let cardMaxW = min(geo.size.width - Theme.Layout.pageInset * 2, 580)

                    VStack(spacing: 0) {
                        if !ShotTour.on || ShotTour.showLoadingChrome {
                            Spacer().frame(height: 52)
                        }

                        ScrollView(.vertical, showsIndicators: false) {
                            VStack(spacing: isCompactH ? 10 : 14) {
                                // 1. 剧本印鉴与标题
                                HStack(spacing: 12) {
                                    SealFace(text: backdrop.seal, size: isCompactH ? 42 : 48)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(backdrop.title)
                                            .font(Theme.serif(isCompactH ? 22 : 26))
                                            .foregroundStyle(Theme.ink)
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.75)
                                        Text(backdrop.subtitle)
                                            .font(Theme.caption)
                                            .foregroundStyle(Theme.ink2)
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.8)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .frame(maxWidth: cardMaxW)

                                // 预览异步就绪时只在题图内显影，正文和操作区的基线保持不动。
                                LaunchMapPlate(image: backdrop.image, badge: backdrop.badge, ocean: ocean)
                                    .frame(width: cardMaxW,
                                           height: min(cardMaxW * 9 / 16, isCompactH ? 132 : min(310, geo.size.height * 0.34)))

                                // 3. 舆图下方直接排印史话与势力导览。
                                if !backdrop.overview.isEmpty || !backdrop.highlights.isEmpty {
                                    VStack(alignment: .leading, spacing: isCompactH ? 8 : 11) {
                                        if !backdrop.keyFocus.isEmpty {
                                            HStack(spacing: 9) {
                                                Rectangle().fill(Theme.gold).frame(width: 17, height: 1)
                                                Text(backdrop.keyFocus)
                                                    .font(Theme.sans(13))
                                                    .foregroundStyle(Theme.tealInk)
                                                    .lineLimit(2)
                                                    .fixedSize(horizontal: false, vertical: true)
                                            }
                                        }

                                        if !backdrop.overview.isEmpty {
                                            Text(backdrop.overview)
                                                .font(Theme.body)
                                                .foregroundStyle(Theme.ink)
                                                .lineSpacing(5)
                                                .fixedSize(horizontal: false, vertical: true)
                                        }

                                        if !backdrop.highlights.isEmpty {
                                            EditorialDivider()
                                            Text("推荐入局势力")
                                                .font(Theme.label)
                                                .foregroundStyle(Theme.tealInk)
                                            VStack(alignment: .leading, spacing: 6) {
                                                ForEach(backdrop.highlights.indices, id: \.self) { idx in
                                                    HStack(alignment: .top, spacing: 7) {
                                                        Circle()
                                                            .fill(Theme.tealInk.opacity(0.85))
                                                            .frame(width: 5, height: 5)
                                                            .padding(.top, 6)
                                                        Text(backdrop.highlights[idx])
                                                            .font(Theme.caption)
                                                            .foregroundStyle(Theme.ink2)
                                                            .fixedSize(horizontal: false, vertical: true)
                                                    }
                                                }
                                            }
                                        }
                                    }
                                    .padding(.vertical, isCompactH ? 4 : 10)
                                    .frame(maxWidth: cardMaxW, alignment: .leading)
                                    .contentShape(Rectangle())
                                    .onTapGesture {
                                        if ready && !launchStore.briefingPinned {
                                            GameFeel.shared.tap()
                                            onPinBriefing()
                                        }
                                    }
                                }
                            }
                            .padding(.horizontal, Theme.Layout.pageInset)
                            .padding(.top, 6)
                            .padding(.bottom, 16)
                        }

                        // 4. 底部就绪行动坞：建图时显示柔和墨纹进度条；就绪后亮起「启卷展图 · 墨晕入局」朱砂印钮！
                        VStack(spacing: 8) {
                            if ready {
                                BrassCapsuleCTA(
                                    title: launchStore.autoCountdown > 0 && !launchStore.briefingPinned
                                        ? "立即入局 · 展图推演（\(launchStore.autoCountdown)s）"
                                        : "立即入局 · 展图推演",
                                    glyph: .play,
                                    height: 50
                                ) {
                                    GameFeel.shared.scrollOpen()
                                    onEnterMap()
                                }
                                .frame(maxWidth: cardMaxW)

                                if !launchStore.briefingPinned && launchStore.autoCountdown > 0 {
                                    Button {
                                        onPinBriefing()
                                    } label: {
                                        Text("细览卷首介绍（暂停自动展卷）")
                                            .font(Theme.caption)
                                            .foregroundStyle(Theme.tealInk)
                                            .frame(minHeight: 44)
                                            .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.giltSubtle)
                                }
                            } else {
                                let totalSteps = max(1, launchStore.stageTotal)
                                let shownStep = min(totalSteps, max(1, launchStore.stageIndex + 1))
                                VStack(spacing: 7) {
                                    HStack(spacing: 8) {
                                        Text(note.isEmpty ? "正在依真实地貌与山川勘舆分州…" : note)
                                            .font(Theme.label)
                                            .foregroundStyle(Theme.ink)
                                            .lineLimit(1)
                                        Spacer()
                                        Text("建图 \(shownStep)/\(totalSteps)")
                                            .font(Theme.caption)
                                            .foregroundStyle(GiltTokens.Palette.gold)
                                            .monospacedDigit()
                                    }
                                    CreationStageRule(step: shownStep, total: totalSteps)
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 14)
                                .frame(maxWidth: cardMaxW)
                                .background(GiltTokens.Palette.surfaceRaised, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.card, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: GiltTokens.Radius.card, style: .continuous)
                                        .strokeBorder(GiltTokens.Palette.hairline, lineWidth: 1.0)
                                        .allowsHitTesting(false)
                                )
                                LoadingSlowRecoveryBar(
                                    launchStore: launchStore,
                                    maxWidth: cardMaxW,
                                    onCancel: onCancel,
                                    onDowngrade: onDowngrade
                                )
                            }
                        }
                        .padding(.horizontal, Theme.Layout.pageInset)
                        .padding(.top, 6)
                        .padding(.bottom, 14)
                    }
                    .frame(width: geo.size.width, height: geo.size.height)
                }
            }

        }
    }
}

private struct LaunchMapPlate: View {
    let image: UIImage?
    let badge: String
    let ocean: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .overlay {
                        LinearGradient(colors: [.clear, GiltTokens.Palette.mapScrim.opacity(0.46)],
                                       startPoint: .center, endPoint: .bottom)
                    }
                    .overlay(alignment: .bottomLeading) {
                        Text(badge)
                            .font(Theme.label)
                            .foregroundStyle(Theme.onAccent)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(GiltTokens.Palette.mapScrim.opacity(0.84),
                                        in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                            .padding(10)
                    }
                    .background(Theme.seaColor(ocean))
                    .clipShape(RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous)
                            .strokeBorder(Theme.gold.opacity(0.55), lineWidth: 1)
                    )
                    .transition(.opacity)
            } else {
                VStack(spacing: 14) {
                    InkHills(seed: 31).fill(Theme.tealInk.opacity(0.28))
                        .frame(width: 144, height: 42).clipped().accessibilityHidden(true)
                    HStack(spacing: 8) {
                        Rectangle().fill(Theme.goldRim.opacity(0.7)).frame(width: 22, height: 0.75)
                        Text(badge)
                            .font(Theme.label)
                            .foregroundStyle(Theme.tealInk)
                            .multilineTextAlignment(.center)
                        Rectangle().fill(Theme.goldRim.opacity(0.7)).frame(width: 22, height: 0.75)
                    }
                }
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: reduceMotion ? 0.12 : 0.30), value: image != nil)
        .allowsHitTesting(false)
    }
}

struct GeneratingView: View {
    let launchStore: LaunchStore
    var body: some View {
        let note = launchStore.note
        let stepTotal = max(1, launchStore.stageTotal)
        let step = min(max(0, launchStore.stageIndex) + 1, stepTotal)
        let shape = RoundedRectangle(cornerRadius: GiltTokens.Radius.card, style: .continuous)
        ZStack {
            GiltTokens.Palette.canvas.ignoresSafeArea()
            RadialGradient(
                colors: [
                    GiltTokens.Palette.amber.opacity(0.14),
                    GiltTokens.Palette.gold.opacity(0.045),
                    Color.clear
                ],
                center: UnitPoint(x: 0.5, y: 0.42),
                startRadius: 16,
                endRadius: 320
            )
            .ignoresSafeArea()
            .allowsHitTesting(false)

            VStack(spacing: 18) {
                VStack(spacing: 16) {
                    BrassEmblemMark(size: 56, glowing: true)
                    VStack(spacing: 6) {
                        Text(note.isEmpty ? "正在展开世界，请稍候" : note)
                            .font(Theme.serif(20))
                            .foregroundStyle(GiltTokens.Palette.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.76)
                        Text(launchStore.backdrop?.title ?? "山川海陆、江河州郡与列国邦交依次成形")
                            .font(Theme.caption)
                            .foregroundStyle(GiltTokens.Palette.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.84)
                    }
                    BrassPlaybackLine(indeterminate: true)
                        .frame(width: 216)
                    CreationStageRule(step: step, total: stepTotal)
                        .frame(maxWidth: 216)
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 26)
                .frame(maxWidth: 368)
                .background(GiltTokens.Palette.surfaceRaised, in: shape)
                .overlay(shape.strokeBorder(GiltTokens.Palette.cardTopRim, lineWidth: 1.0))
                .shadow(color: GiltTokens.Palette.shadowSoft, radius: 14, y: 6)
            }
            .padding(.horizontal, 24)
        }
    }
}

// MARK: - game

/// 已完成与当前阶段分开标记。生成器没有逐项百分比，不以流逝时间猜测工作量。
private struct CreationStageRule: View {
    let step: Int
    let total: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 5) {
            ForEach(1...max(1, total), id: \.self) { i in
                Capsule()
                    .fill(i == step ? Theme.goldDeep : (i < step ? GiltTokens.Palette.gold : Theme.hairline))
                    .frame(height: i == step ? 4.5 : 2.5)
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.24), value: step)
        .accessibilityHidden(true)
    }
}

struct FoundingView: View {
    let launchStore: LaunchStore
    let cancel: () -> Void
    var onDowngrade: ((MapResolutionTier) -> Void)? = nil

    struct StageMeta: Equatable {
        let until: Float
        let seal: String
        let title: String
        let poetic: String
    }

    static let prepStages: [StageMeta] = [
        StageMeta(until: 0, seal: "图", title: "载入舆图", poetic: "读取地形与海陆轮廓"),
        StageMeta(until: 0, seal: "川", title: "绘制山川", poetic: "沿山势划分河谷与流域"),
        StageMeta(until: 0, seal: "州", title: "划定州郡", poetic: "标记城池与边界"),
        StageMeta(until: 0, seal: "路", title: "连接陆海路网", poetic: "核对陆路、海港与航线"),
        StageMeta(until: 0, seal: "国", title: "部署列国", poetic: "安置都城与各地驻军"),
        StageMeta(until: 0, seal: "绘", title: "绘制舆图", poetic: "铺设地貌、疆界与地名")
    ]

    @State private var started = Date()

    var body: some View {
        // 只在自绘世界的准备阶段显示进度。揭幕完全交给 Metal 时钟。
        TimelineView(.periodic(from: started, by: 1)) { context in
            let note = launchStore.note
            let elapsed = max(0, context.date.timeIntervalSince(started))
            let prepIndex = min(Self.prepStages.count - 1, max(0, launchStore.stageIndex))
            let base = Self.prepStages[prepIndex]
            let headerMeta = note.isEmpty || note == "正在生成地形" ? base :
                StageMeta(until: base.until, seal: base.seal, title: note, poetic: base.poetic)
            let stepTotal = max(1, launchStore.stageTotal)
            let cardShape = RoundedRectangle(cornerRadius: GiltTokens.Radius.card, style: .continuous)

            GeometryReader { space in
                ZStack {
                    GiltTokens.Palette.canvas.ignoresSafeArea()
                    RadialGradient(
                        colors: [
                            GiltTokens.Palette.amber.opacity(0.14),
                            GiltTokens.Palette.gold.opacity(0.04),
                            Color.clear
                        ],
                        center: UnitPoint(x: 0.5, y: 0.34),
                        startRadius: 14,
                        endRadius: min(360, max(220, space.size.width * 0.72))
                    )
                    .ignoresSafeArea()
                    .allowsHitTesting(false)

                    VStack(spacing: 0) {
                        Spacer(minLength: 56)
                        if space.size.height > 460 {
                            VStack(spacing: 14) {
                                BrassEmblemMark(size: 62, glowing: true)
                                HStack(spacing: 8) {
                                    Rectangle()
                                        .fill(LinearGradient(colors: [Color.clear, Theme.goldDeep.opacity(0.75)],
                                                             startPoint: .leading, endPoint: .trailing))
                                        .frame(width: 40, height: 1)
                                    Text("开卷立国")
                                        .font(Theme.label)
                                        .tracking(2.8)
                                        .foregroundStyle(Theme.ink2)
                                    Rectangle()
                                        .fill(LinearGradient(colors: [Theme.goldDeep.opacity(0.75), Color.clear],
                                                             startPoint: .leading, endPoint: .trailing))
                                        .frame(width: 40, height: 1)
                                }
                            }
                            .accessibilityHidden(true)
                            Spacer(minLength: 20)
                        }

                        VStack(alignment: .leading, spacing: 12) {
                            HStack(alignment: .center, spacing: 10) {
                                InkDotMatrixLoader(gridSize: 7, side: 32, tint: GiltTokens.Palette.goldDeep)
                                FoundingCartoucheHeader(meta: headerMeta, prevTitle: nil)
                                    .equatable()
                            }
                            CreationStageRule(step: prepIndex + 1, total: stepTotal)
                            LoadingSlowRecoveryBar(
                                launchStore: launchStore,
                                maxWidth: .infinity,
                                onCancel: cancel,
                                onDowngrade: onDowngrade
                            )
                            HStack(spacing: 8) {
                                Text("建图进度 \(prepIndex + 1)/\(stepTotal)")
                                    .font(Theme.caption)
                                    .foregroundStyle(GiltTokens.Palette.secondary)
                                    .monospacedDigit()
                                    .lineLimit(1)
                                Spacer(minLength: 8)
                                if elapsed > 20 {
                                    Button(action: cancel) {
                                        Text("放弃，回标题")
                                            .font(Theme.kai(13))
                                            .foregroundStyle(Theme.seal)
                                            .frame(minHeight: 44)
                                    }
                                    .buttonStyle(.giltSubtle)
                                    .transition(.opacity)
                                }
                            }
                        }
                        .padding(.horizontal, 18)
                        .padding(.vertical, 16)
                        .frame(maxWidth: 368, alignment: .leading)
                        .background(GiltTokens.Palette.surfaceRaised.opacity(0.96), in: cardShape)
                        .overlay(cardShape.strokeBorder(GiltTokens.Palette.cardTopRim, lineWidth: 1.0).allowsHitTesting(false))
                        .shadow(color: GiltTokens.Palette.shadowSoft, radius: 12, y: 5)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 34)
                    }
                    .frame(width: space.size.width, height: space.size.height)
                }
            }
        }
        .onAppear { started = Date() }
    }
}

/// 等值隔离的开卷抬头与阶段步进：仅在阶段跃迁时重绘，60fps 进度刷新零额外排版开销。
private struct FoundingCartoucheHeader: View, Equatable {
    let meta: FoundingView.StageMeta
    let prevTitle: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                SealFace(text: meta.seal, size: 40, color: GiltTokens.Palette.goldDeep)
                    .id(meta.seal)
                    .transition(.scale(scale: 0.84).combined(with: .opacity))
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(meta.title)
                            .font(Theme.serif(17.5))
                            .foregroundStyle(Theme.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .id(meta.title)
                            .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .opacity))
                        if let prevTitle {
                            Text("· 已成\(prevTitle)")
                                .font(Theme.caption)
                                .foregroundStyle(Theme.ink2)
                                .lineLimit(1)
                        }
                    }
                    Text(meta.poetic)
                        .font(Theme.caption)
                        .foregroundStyle(Theme.ink2)
                        .lineLimit(1)
                        .minimumScaleFactor(0.84)
                        .id(meta.poetic)
                        .transition(.opacity)
                }
                Spacer(minLength: 0)
            }
        }
        .animation(Motion.panel, value: meta.title)
    }
}

private struct OptionalFrameHeightModifier: ViewModifier {
    let height: CGFloat?
    let aspect: CGFloat
    func body(content: Content) -> some View {
        if let height {
            content.frame(height: height)
        } else {
            content.aspectRatio(aspect, contentMode: .fit)
        }
    }
}
