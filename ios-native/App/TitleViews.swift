import SwiftUI
import Combine
import CoreText
import UniformTypeIdentifiers
import LieguojiCore

/// Brass Fretlight 胶片显影冷启动开屏（v39.3.9 重铸：暖黑玄案 + 钨丝柔光 + 等待底图就绪后零闪屏丝滑揭幕，彻底淘汰白屏与 7 秒卡顿展卷）。
struct SplashView: View {
    var isReady: Bool = true
    let done: () -> Void
    @State private var revealed = false
    @State private var lineExpanded = false
    @State private var subtitleShown = false
    @State private var waitingForMap = false
    @State private var minBeatDone = false
    @State private var finished = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    static let title = ["列", "國", "紀"]

    private func triggerFinishIfReady() {
        guard !finished else { return }
        if isReady {
            finished = true
            done()
        } else {
            withAnimation(GiltMotion.fade) { waitingForMap = true }
        }
    }

    var body: some View {
        ZStack {
            GiltTokens.Palette.canvas
                .ignoresSafeArea()

            // 暖钨丝暗房顶光晕（呼应 Brass Fretlight 舞台光感，零离屏模糊）
            RadialGradient(
                colors: [
                    GiltTokens.Palette.amber.opacity(revealed || reduceMotion ? 0.16 : 0.0),
                    GiltTokens.Palette.gold.opacity(revealed || reduceMotion ? 0.05 : 0.0),
                    Color.clear
                ],
                center: UnitPoint(x: 0.5, y: 0.42),
                startRadius: 12,
                endRadius: 320
            )
            .ignoresSafeArea()
            .allowsHitTesting(false)

            VStack(spacing: 0) {
                Spacer()

                BrassEmblemMark(size: 78, glowing: true)
                    .scaleEffect(revealed || reduceMotion ? 1.0 : 0.78)
                    .rotationEffect(.degrees(revealed || reduceMotion ? 0 : -14))
                    .opacity(revealed || reduceMotion ? 1.0 : 0.0)

                Spacer().frame(height: 28)

                HStack(spacing: 18) {
                    ForEach(0..<3, id: \.self) { i in
                        Text(Self.title[i])
                            .font(GiltTokens.Typography.serif(40))
                            .foregroundStyle(GiltTokens.Palette.ink)
                            .giltEntrance(visible: revealed, delay: Double(i) * 0.075, offsetY: 16, scale: 0.92)
                    }
                }

                Spacer().frame(height: 18)

                HStack(spacing: 8) {
                    Rectangle()
                        .fill(LinearGradient(colors: [Color.clear, GiltTokens.Palette.goldDeep.opacity(0.85)], startPoint: .leading, endPoint: .trailing))
                        .frame(width: (lineExpanded || reduceMotion) ? 46 : 4, height: 1.0)
                    Rectangle()
                        .fill(GiltTokens.Palette.goldDeep)
                        .frame(width: 5.5, height: 5.5)
                        .rotationEffect(.degrees(45))
                        .scaleEffect(lineExpanded || reduceMotion ? 1.0 : 0.2)
                    Rectangle()
                        .fill(LinearGradient(colors: [GiltTokens.Palette.goldDeep.opacity(0.85), Color.clear], startPoint: .leading, endPoint: .trailing))
                        .frame(width: (lineExpanded || reduceMotion) ? 46 : 4, height: 1.0)
                }
                .opacity(lineExpanded || reduceMotion ? 1.0 : 0.0)

                Spacer().frame(height: 14)

                Text("山河万象 · 列国兴衰")
                    .font(GiltTokens.Typography.label)
                    .tracking(3.2)
                    .foregroundStyle(GiltTokens.Palette.secondary)
                    .opacity(subtitleShown || reduceMotion ? 1.0 : 0.0)
                    .offset(y: subtitleShown || reduceMotion ? 0 : 6)

                Spacer()

                Group {
                    if waitingForMap {
                        VStack(spacing: 8) {
                            BrassPlaybackLine(indeterminate: true)
                                .frame(width: 118)
                            Text("正在铺展山河舆图…")
                                .font(GiltTokens.Typography.meta)
                                .tracking(1.6)
                                .foregroundStyle(GiltTokens.Palette.tertiary)
                        }
                    } else {
                        Text("轻触进入")
                            .font(GiltTokens.Typography.meta)
                            .tracking(2.6)
                            .foregroundStyle(GiltTokens.Palette.gold)
                            .opacity(subtitleShown ? 0.86 : 0)
                    }
                }
                .frame(minHeight: 44)
                .padding(.bottom, 40)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            GameFeel.shared.tap()
            minBeatDone = true
            triggerFinishIfReady()
        }
        .onChange(of: isReady) { _, ready in
            if ready && minBeatDone {
                triggerFinishIfReady()
            }
        }
        .task {
            if reduceMotion || ShotTour.on {
                revealed = true
                lineExpanded = true
                subtitleShown = true
                try? await Task.sleep(nanoseconds: 280_000_000)
                guard !Task.isCancelled else { return }
                minBeatDone = true
                triggerFinishIfReady()
            } else {
                withAnimation(GiltMotion.exposureLift) {
                    revealed = true
                }
                withAnimation(.spring(response: 0.46, dampingFraction: 0.80).delay(0.14)) {
                    lineExpanded = true
                }
                withAnimation(.easeOut(duration: 0.34).delay(0.26)) {
                    subtitleShown = true
                }
                try? await Task.sleep(nanoseconds: 760_000_000)
                guard !Task.isCancelled else { return }
                minBeatDone = true
                triggerFinishIfReady()
            }
            // 硬超时保底：即便极端低端机底图尚未回包也绝不永久停留在启动页。
            if !finished {
                try? await Task.sleep(nanoseconds: 2_200_000_000)
                guard !Task.isCancelled, !finished else { return }
                finished = true
                done()
            }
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

struct TitleView: View {
    private enum ActiveSheet: Identifiable {
        case create(NewWorldSheet.LaunchMode)
        case mapChart
        case archive
        case settings
        case notes
        case auth
        case hub(String)
        case update
        case hotUpdate

        var id: String {
            switch self {
            case .create(let m): return "create-\(m.rawValue)"
            case .mapChart: return "mapChart"
            case .archive: return "archive"
            case .settings: return "settings"
            case .notes: return "notes"
            case .auth: return "auth"
            case .hub(let tab): return "hub-\(tab)"
            case .update: return "update"
            case .hotUpdate: return "hotUpdate"
            }
        }
    }

    @ObservedObject var model: GameModel
    @State private var activeSheet: ActiveSheet?
    @State private var importing = false
    @State private var shown = false
    @State private var createDetent: PresentationDetent = .fraction(0.89)
    @State private var archiveDetent: PresentationDetent = .fraction(0.89)
    @State private var settingsDetent: PresentationDetent = .fraction(0.89)
    @State private var pendingSheetTask: Task<Void, Never>?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var anySheetOpen: Bool { activeSheet != nil || importing }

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

    private func launchEditorAfterDismiss(_ options: GameModel.NewWorld, scenario: HistoricalScenario? = nil) {
        activeSheet = nil
        pendingSheetTask?.cancel()
        pendingSheetTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 230_000_000)
            guard !Task.isCancelled else { return }
            model.openEditor(options)
            if let scenario {
                model.editor?.applyHistoricalScenario(scenario)
            }
        }
    }

    var body: some View {
        ZStack {
            // 全幅实时舆图舞台上下暗场柔光过渡（顶部保清晰、中段充分亮出山河、底缘无缝融于曜金玄案 #0B0A08）
            LinearGradient(
                stops: [
                    .init(color: GiltTokens.Palette.canvas.opacity(0.76), location: 0.0),
                    .init(color: GiltTokens.Palette.canvas.opacity(0.24), location: 0.14),
                    .init(color: Color.clear, location: 0.30),
                    .init(color: GiltTokens.Palette.canvas.opacity(0.22), location: 0.44),
                    .init(color: GiltTokens.Palette.canvas.opacity(0.68), location: 0.56),
                    .init(color: GiltTokens.Palette.canvas.opacity(0.92), location: 0.67),
                    .init(color: GiltTokens.Palette.canvas, location: 0.79)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()
            .allowsHitTesting(false)

            VStack(spacing: 0) {
                // 顶栏：紧凑徽标 + 单行极简联机/状态玻璃胶囊（水平齐平，把整片山河还给主视野）
                HStack(alignment: .center, spacing: 10) {
                    HStack(spacing: 9) {
                        BrassEmblemMark(size: 32, glowing: true)
                        VStack(alignment: .leading, spacing: 0.5) {
                            Text("列 國 紀")
                                .font(GiltTokens.Typography.serif(20))
                                .tracking(2.0)
                                .foregroundStyle(GiltTokens.Palette.ink)
                                .lineLimit(1)
                            Text("大战略沙盒")
                                .font(GiltTokens.Typography.sans(10.0))
                                .tracking(1.8)
                                .foregroundStyle(GiltTokens.Palette.goldDeep)
                                .lineLimit(1)
                        }
                    }
                    .padding(.leading, 8)
                    .padding(.trailing, 13)
                    .padding(.vertical, 6)
                    .glass(Capsule())

                    Spacer(minLength: 8)

                    VStack(alignment: .trailing, spacing: 6) {
                        TitleOnlineHeader(
                            platform: platform,
                            hotPack: hotPack,
                            onOpenHub: { tab in activeSheet = .hub(tab) },
                            onOpenAuth: { activeSheet = .auth },
                            onOpenHotUpdate: { activeSheet = .hotUpdate }
                        )
                        if let upd = platform.updateInfo, upd.hasAppUpdate {
                            Button {
                                GameFeel.shared.tap()
                                activeSheet = .update
                            } label: {
                                HStack(spacing: 4) {
                                    PhosphorIcon(glyph: .lightning, size: 11, weight: .fill)
                                    Text("新版 v\(upd.latestVersion)")
                                        .font(GiltTokens.Typography.meta)
                                        .monospacedDigit()
                                        .lineLimit(1)
                                }
                                .foregroundStyle(GiltTokens.Palette.amberInk)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(GiltTokens.Palette.gold, in: Capsule())
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.giltStandard)
                        }
                    }
                }
                .padding(.horizontal, GiltTokens.Space.pageMargin)
                .padding(.top, 10)
                .giltEntrance(visible: shown, delay: 0.0, offsetY: -10, scale: 0.98)

                Spacer()

                // 底部悬浮式主舞台指令区（无生硬实黑横切块，自然融于舆图暮色暗场，按拍错峰弹簧入场）
                VStack(spacing: 13) {
                    HotpatchSyncBanner(platform: platform, hotPack: hotPack)

                    VStack(spacing: 7) {
                        HStack(spacing: 10) {
                            Rectangle()
                                .fill(LinearGradient(colors: [Color.clear, GiltTokens.Palette.gold.opacity(0.72)], startPoint: .leading, endPoint: .trailing))
                                .frame(height: 0.8)
                            Text("山河万象 · 即刻启幕")
                                .font(GiltTokens.Typography.numeral(10.8))
                                .tracking(2.8)
                                .foregroundStyle(GiltTokens.Palette.goldDeep)
                                .fixedSize()
                            Rectangle()
                                .fill(LinearGradient(colors: [GiltTokens.Palette.gold.opacity(0.72), Color.clear], startPoint: .leading, endPoint: .trailing))
                                .frame(height: 0.8)
                        }
                        Text(motto)
                            .font(GiltTokens.Typography.serif(23))
                            .tracking(1.4)
                            .foregroundStyle(GiltTokens.Palette.ink)
                            .multilineTextAlignment(.center)
                            .lineLimit(1)
                            .minimumScaleFactor(0.74)
                            .shadow(color: GiltTokens.Palette.mapScrim.opacity(0.55), radius: 8, y: 2)
                    }
                    .padding(.horizontal, 6)
                    .padding(.bottom, 2)
                    .giltEntrance(visible: shown, delay: 0.06, offsetY: 14, scale: 0.97)

                    // 每屏唯一锻打香槟古金胶囊主按钮（简洁居中，告别双行拥挤与平面香蕉黄）
                    Group {
                        if model.hasSave {
                            VStack(spacing: 9) {
                                BrassCapsuleCTA(
                                    title: "继续推演",
                                    glyph: .play,
                                    height: 52,
                                    disabled: model.launchStore.launchInFlight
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
                                    .frame(height: 46)
                                    .glass(Capsule())
                                }
                                .buttonStyle(.giltStandard)
                            }
                        } else {
                            BrassCapsuleCTA(
                                title: "开始新世界",
                                glyph: .play,
                                height: 54,
                                disabled: model.launchStore.launchInFlight
                            ) {
                                activeSheet = .create(.standard)
                            }
                        }
                    }
                    .giltEntrance(visible: shown, delay: 0.13, offsetY: 16, scale: 0.96)

                    // 三枚统一烟黑玄金玻璃快捷入口卡（告别蓝/棕/粉杂色贴纸标签）
                    HStack(spacing: 10) {
                        titleModeCard(
                            badge: "\(HistoricalScenarios.coreScenarios.count) 卷",
                            badgeColor: GiltTokens.Palette.goldDeep,
                            title: "历史剧本",
                            subtitle: "真实疆域演义",
                            glyph: .chronicle
                        ) {
                            activeSheet = .create(.historical)
                        }
                        .giltEntrance(visible: shown, delay: 0.19, offsetY: 16, scale: 0.96)

                        titleModeCard(
                            badge: "工坊",
                            badgeColor: GiltTokens.Palette.goldDeep,
                            title: "自建副本",
                            subtitle: "绘界与编辑",
                            glyph: .brush
                        ) {
                            activeSheet = .create(.workshop)
                        }
                        .giltEntrance(visible: shown, delay: 0.24, offsetY: 16, scale: 0.96)

                        titleModeCard(
                            badge: "导入",
                            badgeColor: GiltTokens.Palette.goldDeep,
                            title: "外部舆图",
                            subtitle: "PNG · SVG",
                            glyph: .fileArrowDown
                        ) {
                            activeSheet = .mapChart
                        }
                        .giltEntrance(visible: shown, delay: 0.29, offsetY: 16, scale: 0.96)
                    }

                    // 底部轻盈悬浮玻璃四联工具胶囊坞
                    HStack(spacing: 0) {
                        titleUtilityItem(title: "导入存档", glyph: .fileArrowDown) { importing = true }
                        Rectangle().fill(GiltTokens.Palette.hairline.opacity(0.8)).frame(width: 0.8).padding(.vertical, 14)
                        titleUtilityItem(title: "世界卷宗", glyph: .books) { activeSheet = .archive }
                        Rectangle().fill(GiltTokens.Palette.hairline.opacity(0.8)).frame(width: 0.8).padding(.vertical, 14)
                        titleUtilityItem(title: "游戏设置", glyph: .settings) { activeSheet = .settings }
                        Rectangle().fill(GiltTokens.Palette.hairline.opacity(0.8)).frame(width: 0.8).padding(.vertical, 14)
                        titleUtilityItem(
                            title: platform.updateInfo?.hasAppUpdate == true ? "有新版" : "云更新",
                            glyph: .lightning,
                            highlight: platform.updateInfo?.hasAppUpdate == true
                        ) {
                            activeSheet = .hub("update")
                        }
                    }
                    .frame(height: 46)
                    .glass(Capsule())
                    .giltEntrance(visible: shown, delay: 0.34, offsetY: 14, scale: 0.98)

                    Button {
                        activeSheet = .hub("update")
                    } label: {
                        let hpVer = max(CloudConfig.shared.version, platform.hotpatchVersion)
                        let hpPart = hpVer > 0 ? " · 规则 v\(hpVer)" : ""
                        let rttPart = platform.apiRTTMs.map { " · \($0)ms" } ?? ""
                        Text("\(AppVersion.text)\(hpPart)\(rttPart)")
                            .font(GiltTokens.Typography.sans(10.8))
                            .foregroundStyle(GiltTokens.Palette.tertiary)
                            .monospacedDigit()
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.giltSubtle)
                    .giltEntrance(visible: shown, delay: 0.39, offsetY: 8, scale: 1.0)
                }
                .padding(.horizontal, GiltTokens.Space.pageMargin)
                .padding(.top, 12)
                .padding(.bottom, 10)
                .frame(maxWidth: 520)
            }
        }
        .statusBarHidden()
        .onAppear {
            model.controller.sheetOpen = anySheetOpen
            model.controller.sheetBottomFraction = anySheetOpen ? 0.89 : 0
            if reduceMotion || ShotTour.on {
                shown = true
            } else {
                shown = false
                withAnimation(GiltMotion.exposureSettle) { shown = true }
            }
        }
        .onDisappear {
            model.controller.sheetOpen = false
            model.controller.sheetBottomFraction = 0
            pendingSheetTask?.cancel()
            pendingSheetTask = nil
        }
        .onChange(of: anySheetOpen) { _, open in
            model.controller.sheetOpen = open
            model.controller.sheetBottomFraction = open ? 0.89 : 0
        }
        .onChange(of: model.tourTitle) { _, name in
            switch name {
            case "settings": activeSheet = .settings
            case "new-world": activeSheet = .create(.standard)
            case "archive": activeSheet = .archive
            default: activeSheet = nil
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.data, .item]) { result in
            if case .success(let url) = result { Task { await model.importSave(from: url) } }
        }
        // v39.3.9：合并旧版 10 连链 `.sheet(isPresented:)` 为单一 `.sheet(item:)` + `ViewBoundary`，
        // 并在触发开局时先关闭弹窗等待 UIKit 退场完成再切换 `RootView.phase`，根治点击开始游戏闪退。
        .sheet(item: $activeSheet) { sheet in
            titleSheetContent(for: sheet)
                .presentationCornerRadius(Theme.Control.cornerSheet)
                .presentationBackground { MemorialPaper() }
                .presentationDragIndicator(.hidden)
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
                    startScenario: { scenario in
                        let cacheKey = HistoricalThumbnailCache.cacheKey(for: scenario)
                        let cachedPreview = HistoricalThumbnailCache.shared.image(for: cacheKey)
                        activeSheet = nil
                        model.launchHistoricalScenarioAfterSheetDismiss(scenario, preview: cachedPreview)
                    },
                    drawScenario: { scenario in
                        var opts = GameModel.NewWorld()
                        opts.historicalScenario = scenario
                        opts.nations = max(2, min(100, scenario.nations.count))
                        opts.provinces = String(max(opts.nations, scenario.provinceCount))
                        launchEditorAfterDismiss(opts, scenario: scenario)
                    },
                    inputs: model.previewInputs,
                    previewRevision: model.previewInputsRevision,
                    initialLaunchMode: mode,
                    onTierChanged: { model.refreshPreviewInputsForActiveTier() }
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
                        var opts = GameModel.NewWorld()
                        opts.historicalScenario = scenario
                        opts.nations = max(2, min(100, scenario.nations.count))
                        opts.provinces = String(max(opts.nations, scenario.provinceCount))
                        launchEditorAfterDismiss(opts, scenario: scenario)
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
                })
            }
            .presentationDetents([.fraction(0.89)])
        case .update:
            ViewBoundary {
                CloudUpdateSheet(platform: platform)
                    .onReceive(platform.$showUpdateSheet.dropFirst()) { visible in
                        if !visible { activeSheet = nil }
                    }
                    .interactiveDismissDisabled(platform.updateInfo?.forceUpdate == true)
            }
            .presentationDetents([.fraction(0.88)])
        case .hotUpdate:
            ViewBoundary {
                HotUpdateSheet(hotPack: hotPack) {
                    await model.applyCloud()
                }
            }
            .presentationDetents([.fraction(0.86)])
        }
    }

    @ViewBuilder
    private func titleModeCard(badge: String, badgeColor: Color, title: String, subtitle: String, glyph: PhosphorGlyph, action: @escaping () -> Void) -> some View {
        let shape = RoundedRectangle(cornerRadius: GiltTokens.Radius.note, style: .continuous)
        Button {
            action()
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center, spacing: 4) {
                    PhosphorIcon(glyph: glyph, size: 14.5, weight: .light)
                        .foregroundStyle(badgeColor)
                        .padding(6.5)
                        .background(GiltTokens.Palette.mark, in: Circle())
                        .overlay(Circle().strokeBorder(GiltTokens.Palette.gold.opacity(0.32), lineWidth: 0.7))
                    Spacer(minLength: 2)
                    Text(badge)
                        .font(GiltTokens.Typography.numeral(10.0))
                        .foregroundStyle(GiltTokens.Palette.goldDeep)
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 2)
                        .background(GiltTokens.Palette.wash.opacity(0.9), in: Capsule())
                        .overlay(Capsule().strokeBorder(GiltTokens.Palette.hairline, lineWidth: 0.7))
                        .lineLimit(1)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(GiltTokens.Typography.label)
                        .foregroundStyle(GiltTokens.Palette.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                    Text(subtitle)
                        .font(GiltTokens.Typography.sans(10.5))
                        .foregroundStyle(GiltTokens.Palette.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
            }
            .padding(11)
            .frame(maxWidth: .infinity, minHeight: 82, alignment: .leading)
            .background {
                ZStack {
                    shape.fill(.ultraThinMaterial)
                    shape.fill(GiltTokens.Palette.surfaceRaised.opacity(0.78))
                }
            }
            .overlay(shape.strokeBorder(GiltTokens.Palette.cardTopRim, lineWidth: 0.95).allowsHitTesting(false))
            .contentShape(shape)
        }
        .buttonStyle(.giltStandard)
    }

    @ViewBuilder
    private func titleUtilityItem(title: String, glyph: PhosphorGlyph, highlight: Bool = false, action: @escaping () -> Void) -> some View {
        Button {
            action()
        } label: {
            HStack(spacing: 4) {
                PhosphorIcon(glyph: glyph, size: 13.5, weight: highlight ? .fill : .light)
                    .foregroundStyle(highlight ? GiltTokens.Palette.amber : GiltTokens.Palette.secondary)
                Text(title)
                    .font(GiltTokens.Typography.sans(11.8))
                    .foregroundStyle(highlight ? GiltTokens.Palette.amber : GiltTokens.Palette.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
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
    showNations: Bool = true
) -> (image: UIImage, stats: PreviewWorld.ThumbnailStats)? {
    let t = PreviewWorld.exactStandardThumbnail(
        inputs,
        seed: seed,
        template: template,
        nations: previewNations,
        cities: cities,
        showNations: showNations,
        width: 480
    )
    guard let img = makePreviewUIImage(rgba: t.rgba, width: t.width, height: t.height) else { return nil }
    return (img, t.stats)
}

/// v17.3.0 两阶段预览管线 · 第一阶段（瞬出地形/树状水系 + 缓存政区命中直出或轻量预演）。
func terrainThumbnailStage1(
    _ inputs: PreviewWorld.Inputs,
    seed: String,
    template: String,
    previewNations: Int,
    cities: Int,
    mode: PreviewWorld.PreviewMode,
    width: Int = 512
) -> (image: UIImage, stats: PreviewWorld.ThumbnailStats, isExactPolitical: Bool)? {
    let t = PreviewWorld.fastPreviewStage1(
        inputs,
        seed: seed,
        template: template,
        nations: previewNations,
        cities: cities,
        mode: mode,
        width: width
    )
    guard let img = makePreviewUIImage(rgba: t.rgba, width: t.width, height: t.height) else { return nil }
    return (img, t.stats, t.isExactPolitical)
}

/// v17.3.0 两阶段预览管线 · 第二阶段（后台精确 1:1 州郡划分与列国开局合图，复用已缓存地形与水系）。
func terrainThumbnailStage2(
    _ inputs: PreviewWorld.Inputs,
    seed: String,
    template: String,
    previewNations: Int,
    cities: Int,
    width: Int = 512
) -> (image: UIImage, stats: PreviewWorld.ThumbnailStats)? {
    let t = PreviewWorld.exactPoliticalStage2(
        inputs,
        seed: seed,
        template: template,
        nations: previewNations,
        cities: cities,
        width: width
    )
    guard let img = makePreviewUIImage(rgba: t.rgba, width: t.width, height: t.height) else { return nil }
    return (img, t.stats)
}

/// 标题页主操作钮（Gilt Frontispiece 素净金线/炭墨风：零刺眼红块，主态 1pt 淡金空心重点框 + 交互青箭头）。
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
    var startScenario: ((HistoricalScenario) -> Void)? = nil
    /// 将历史剧本载入自绘地图编辑器微调。
    var drawScenario: ((HistoricalScenario) -> Void)? = nil
    /// The original grid, for the picture of the land this seed makes.
    var inputs: PreviewWorld.Inputs? = nil
    var previewRevision: Int = 0
    var initialLaunchMode: LaunchMode = .standard
    var onTierChanged: (() -> Void)? = nil

    @Environment(\.horizontalSizeClass) private var horizontalClass
    @Environment(\.verticalSizeClass) private var verticalClass
    @Namespace private var modePill
    @Namespace private var previewTabPill

    @State private var launchMode: LaunchMode = .standard
    @State private var didApplyInitialMode = false
    @State private var terrainFrameTier: Int = 0 // 0=标准, 1=展幅330pt, 2=巨幅480pt
    @State private var inlineZoomScale: CGFloat = 1.0
    @State private var inlineLastZoomScale: CGFloat = 1.0
    @State private var inlinePanOffset: CGSize = .zero
    @State private var inlineLastPanOffset: CGSize = .zero
    @State private var options = GameModel.NewWorld()
    @State private var selectedTier: MapResolutionTier = NativeHost.selectedResolutionTier
    /// The seed used while the field is left blank, so the land shown is the land founded.
    @State private var rolled = String(UInt32.random(in: 0...UInt32.max))
    @State private var terrain: UIImage?
    @State private var terrainStats: PreviewWorld.ThumbnailStats?
    /// v38.7.3：默认先呈纯净「地貌」视图，消除开窗瞬间闪现势力色块；切到「势力」时直出 1:1 精确疆界。
    @State private var previewTab: PreviewTab = .relief
    @State private var renderingTerrain = false
    @State private var refiningExact = false
    @State private var immediateRoll = true
    @State private var refreshSpin: Double = 0
    @State private var seedCopied = false
    @State private var seedCopySerial = 0
    @State private var selectedPreset: String? = nil
    @State private var seedHistory: [SeedBookEntry] = []
    @State private var showFullPreview = false
    @State private var showSeedBook = false
    @State private var showMapChartImport = false

    private var seed: String {
        let trimmed = options.seed.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? rolled : trimmed
    }

    private var chosen: GameModel.NewWorld {
        var o = options
        o.seed = seed
        let cap = selectedTier.maxProvinces
        o.provinces = String(max(o.nations, min(cap, o.provinceCount)))
        o.launchPreview = terrain
        return o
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
            let validCultures = Set(p.cultures.filter { Names.culture[$0] != nil })
            out.append(ScenarioPreset(
                id: p.id, title: p.title, note: p.note, seal: p.seal, symbol: p.symbol,
                template: p.template, nations: max(2, min(28, p.nations)), provinces: max(20, min(320, p.provinces)),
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

    private var useSplitLayout: Bool {
        launchMode == .standard && (horizontalClass == .regular || verticalClass == .compact)
    }

    var body: some View {
        VStack(spacing: 0) {
            // 顶部固定页头与三段式宋韵宣纸模式切换器
            VStack(spacing: 10) {
                SheetHeader(title: "新世界", subtitle: launchMode.subtitle, seal: launchMode.seal)
                modeSwitcher
                    .padding(.horizontal, Theme.Layout.pageInset)

                // v17.9.0 MapChart 随时接入工坊直达条（#247）：世界/局部图一键导入并分时代补全国号政体民族战略
                Button {
                    GameFeel.shared.tap()
                    showMapChartImport = true
                } label: {
                    HStack(spacing: 8) {
                        InkIcon(glyph: .mapImport, size: 15, weight: 1.75)
                            .foregroundStyle(GiltTokens.Palette.gold)
                        Text("接入 MapChart 舆图")
                            .font(Theme.serif(13.5))
                            .foregroundStyle(Theme.ink)
                            .lineLimit(1)
                        Text("· 8 套图库 · 智能矢量化")
                            .font(Theme.sans(11))
                            .foregroundStyle(Theme.ink2)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        Spacer(minLength: 2)
                        InkIcon(glyph: .chevronRight, size: 12, weight: 1.8)
                            .foregroundStyle(GiltTokens.Palette.gold)
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 36)
                    .background(Theme.folioSurface, in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous)
                            .stroke(GiltTokens.Palette.hairline, lineWidth: 1.0)
                    )
                }
                .buttonStyle(PressStyle())
                .padding(.horizontal, Theme.Layout.pageInset)
            }
            .padding(.top, 14)
            .padding(.bottom, 10)
            .background(Theme.paper.opacity(0.96))

            EditorialDivider(inset: 0)

            if useSplitLayout {
                // 横屏与 iPad 自适应「左图右控」双栏雅致布局
                HStack(alignment: .top, spacing: 0) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            if inputs != nil { terrainCard }
                            presetRail(inset: 0)
                        }
                        .padding(Theme.Layout.pageInset)
                    }
                    .scrollIndicators(.hidden)
                    .frame(maxWidth: .infinity)

                    Rectangle().fill(Theme.hairline).frame(width: 0.75)

                    ScrollView {
                        VStack(alignment: .leading, spacing: Theme.Layout.stackGap) {
                            standardControlsOnly
                        }
                        .padding(.vertical, 16)
                    }
                    .scrollIndicators(.hidden)
                    .frame(maxWidth: .infinity)
                }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: Theme.Layout.stackGap) {
                        Group {
                            switch launchMode {
                            case .standard:
                                ViewBoundary { standardBuilderContent }
                            case .historical:
                                ViewBoundary {
                                    HistoricalAtlasBrowserView(
                                        inputs: inputs,
                                        onPlayScenario: { sc in startScenario?(sc) },
                                        onEditScenario: drawScenario,
                                        onTierChanged: {
                                            selectedTier = NativeHost.selectedResolutionTier
                                            onTierChanged?()
                                        }
                                    )
                                }
                            case .workshop:
                                ViewBoundary {
                                    PlayerWorkshopBrowserView(
                                        inputs: inputs,
                                        onPlayScenario: { sc in startScenario?(sc) },
                                        onOpenEditor: { draw?(chosen) },
                                        onEditScenario: drawScenario
                                    )
                                }
                            }
                        }
                        .atlasTabTransition(id: launchMode)
                    }
                    .padding(.top, 14)
                    .padding(.bottom, launchMode == .standard ? 24 : 28)
                }
                .scrollIndicators(.hidden)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if launchMode == .standard {
                bottomActionDock
            }
        }
        .sheet(isPresented: $showFullPreview) {
            AtlasFullPreviewSheet(
                image: terrain,
                stats: terrainStats,
                templateName: Names.templates.first(where: { $0.id == options.template })?.name ?? options.template,
                seed: seed,
                previewTab: $previewTab,
                refiningExact: refiningExact,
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
        .sheet(isPresented: $showMapChartImport) {
            MapChartImportSheet(
                onStartScenario: { scenario in
                    showMapChartImport = false
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 220_000_000)
                        startScenario?(scenario)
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
                didApplyInitialMode = true
            }
            selectedTier = NativeHost.selectedResolutionTier
            onTierChanged?()
        }
        .onChange(of: options.nations) { _, newVal in
            if options.provinceCount < newVal {
                options.provinces = String(newVal)
            }
        }
        .task(id: "\(launchMode.rawValue)|\(previewRevision)|\(selectedTier.rawValue)|\(seed)|\(options.template)|\(options.provinceCount)|\(previewTab.rawValue)|\(previewTab == .nations ? options.nations : 0)") {
            guard launchMode == .standard else { return }
            await drawTerrainProgressive()
        }
        .task(id: seedCopySerial) {
            guard seedCopySerial > 0 else { return }
            try? await Task.sleep(nanoseconds: 1_400_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(Motion.fade) { seedCopied = false }
        }
    }

    // MARK: - 顶部三段式 Brass Fretlight 琥珀胶囊模式切换器
    private var modeSwitcher: some View {
        HStack(spacing: 4) {
            ForEach(LaunchMode.allCases) { m in
                let on = launchMode == m
                Button {
                    GameFeel.shared.tap()
                    withAnimation(GiltMotion.segmentSlide) { launchMode = m }
                } label: {
                    Text(m.rawValue)
                        .font(on ? GiltTokens.Typography.numeral(13.8) : GiltTokens.Typography.sans(13.5))
                        .tracking(0.6)
                        .foregroundStyle(on ? GiltTokens.Palette.goldDeep : GiltTokens.Palette.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.84)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background {
                            if on {
                                Capsule()
                                    .fill(GiltTokens.Palette.mark)
                                    .overlay(Capsule().strokeBorder(GiltTokens.Palette.selectedGlassRim, lineWidth: 0.95))
                                    .matchedGeometryEffect(id: "new-world-mode", in: modePill)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.giltStandard)
            }
        }
        .padding(4)
        .background(GiltTokens.Palette.bar, in: Capsule())
        .overlay(Capsule().strokeBorder(GiltTokens.Palette.hairline, lineWidth: 1.0))
        .animation(GiltMotion.segmentSlide, value: launchMode)
    }

    // MARK: - 标准架空完整竖屏流
    @ViewBuilder
    private var standardBuilderContent: some View {
        if inputs != nil {
            terrainCard
                .padding(.horizontal, Theme.Layout.pageInset)
        }
        presetRail(inset: Theme.Layout.pageInset)
        standardControlsOnly
    }

    @ViewBuilder
    private func presetRail(inset: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            EditorialSectionHeader(
                title: hotPack.extraScenarios.isEmpty ? "精选剧本" : "精选剧本（含 \(hotPack.extraScenarios.count) 热更）",
                icon: .chronicle,
                trailing: "一键套用"
            )
            .padding(.horizontal, inset)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(allPresets) { p in
                        let on = selectedPreset == p.id
                        Button {
                            GameFeel.shared.tap()
                            immediateRoll = true
                            withAnimation(Motion.panel) {
                                selectedPreset = p.id
                                options.template = p.template
                                options.nations = p.nations
                                options.provinces = String(p.provinces)
                                options.relations = p.relations
                                options.cultures = p.cultures
                                options.naming = "historical-names"
                            }
                        } label: {
                            HStack(spacing: 10) {
                                SealFace(text: p.seal, size: 28, color: on ? Theme.goldDeep : Theme.goldRim, filled: false)
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(p.title).font(Theme.serif(15)).foregroundStyle(on ? Theme.tealInk : Theme.ink)
                                        EditorialValueText("\(p.nations)国", size: 12.5, color: on ? Theme.tealInk : Theme.goldDeep)
                                    }
                                    Text(p.note).font(Theme.caption).foregroundStyle(Theme.ink2).lineLimit(1).fixedSize(horizontal: true, vertical: false)
                                }
                            }
                            .padding(.horizontal, 13).padding(.vertical, 10)
                            .background(on ? Theme.mark : Theme.folioSurface, in: RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous)
                                    .stroke(on ? Theme.goldRim : Theme.hairline, lineWidth: on ? 1.0 : 0.75)
                            )
                        }
                        .buttonStyle(PressStyle())
                    }
                }
                .padding(.horizontal, inset)
            }
        }
    }

    @ViewBuilder
    private var standardControlsOnly: some View {
        // 1. 山河格局（真实地质格局 2 列微缩海图卡）
        VStack(alignment: .leading, spacing: 10) {
            EditorialSectionHeader(title: "山河格局", icon: .views, trailing: "\(Names.templates.count) 套真实地貌")
                .padding(.horizontal, Theme.Layout.pageInset)

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(Names.templates, id: \.id) { t in
                    let on = options.template == t.id, art = Self.templateArt[t.id]
                    Button {
                        GameFeel.shared.tap()
                        immediateRoll = true
                        withAnimation(Motion.tap) { selectedPreset = nil; options.template = t.id }
                    } label: {
                        HStack(spacing: 9) {
                            TerrainSilhouette(template: t.id, active: on)
                                .frame(width: 48, height: 48)
                            VStack(alignment: .leading, spacing: 2.5) {
                                HStack(spacing: 4) {
                                    Text(t.name)
                                        .font(Theme.serif(14.8))
                                        .foregroundStyle(on ? Theme.tealInk : Theme.ink)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.84)
                                    Spacer(minLength: 0)
                                    if on {
                                        Circle().fill(Theme.teal).frame(width: 5.5, height: 5.5)
                                    }
                                }
                                if let tag = art?.tag {
                                    Text(tag)
                                        .font(Theme.caption)
                                        .foregroundStyle(on ? Theme.goldDeep : Theme.ink2)
                                        .lineLimit(1)
                                }
                                Text(art?.note ?? "")
                                    .font(Theme.sans(11))
                                    .foregroundStyle(Theme.ink2)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.76)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.horizontal, 10).padding(.vertical, 10)
                        .frame(minHeight: 74)
                        .background(on ? Theme.mark : Theme.folioSurface, in: RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous)
                                .stroke(on ? Theme.goldRim : Theme.hairline, lineWidth: on ? 1.0 : 0.75)
                        )
                    }
                    .buttonStyle(PressStyle())
                }
            }
            .padding(.horizontal, Theme.Layout.pageInset)
        }

        // 2. 列国规模（快捷档位 + 精图精度 + 国家/州郡步进 + 种子簿）
        VStack(alignment: .leading, spacing: 10) {
            EditorialSectionHeader(title: "列国规模", icon: .region, trailing: "\(options.nations)国 · \(options.provinceCount)州")
                .padding(.horizontal, Theme.Layout.pageInset)

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 7) {
                    ForEach(selectedTier.scalePresets) { sp in
                        let on = options.nations == sp.nations && options.provinceCount == sp.provinces
                        Button {
                            GameFeel.shared.tap()
                            immediateRoll = true
                            withAnimation(Motion.tap) {
                                selectedPreset = nil
                                options.nations = sp.nations
                                options.provinces = String(sp.provinces)
                            }
                        } label: {
                            Text(sp.title).font(Theme.sans(12.2)).lineLimit(1).minimumScaleFactor(0.74)
                                .foregroundStyle(on ? Theme.tealInk : Theme.ink)
                                .frame(maxWidth: .infinity).frame(height: 36)
                                .background(on ? Theme.mark : Theme.folioSurface, in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous).stroke(on ? Theme.goldRim : Theme.hairline, lineWidth: on ? 1.0 : 0.75))
                        }
                        .buttonStyle(PressStyle())
                    }
                }

                VStack(spacing: 12) {
                    // 地图精度 20K / 60K / 120K
                    VStack(alignment: .leading, spacing: 7) {
                        HStack(spacing: 8) {
                            InkIcon(glyph: .region, size: 15, weight: 1.7).foregroundStyle(Theme.ink2).frame(width: Theme.Layout.iconGutter)
                            Text("地图精度").font(Theme.body).foregroundStyle(Theme.ink2)
                            Spacer()
                            Text(selectedTier.subtitle).font(Theme.caption).foregroundStyle(Theme.ink2).lineLimit(1).minimumScaleFactor(0.78)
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
                                        if options.nations > tier.maxNations {
                                            options.nations = tier.maxNations
                                        }
                                        if options.provinceCount > tier.maxProvinces {
                                            options.provinces = String(tier.maxProvinces)
                                        } else if let firstPreset = tier.scalePresets.first,
                                                  let def = tier.scalePresets.dropFirst().first,
                                                  options.provinceCount < firstPreset.provinces {
                                            options.nations = def.nations
                                            options.provinces = String(def.provinces)
                                        }
                                        immediateRoll = true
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
                                            Text("热更").font(Theme.sans(10)).foregroundStyle(Theme.tealInk)
                                                .padding(.horizontal, 4).padding(.vertical, 1)
                                                .background(Theme.tealWash, in: Capsule())
                                        }
                                    }
                                    .frame(maxWidth: .infinity).frame(height: 32)
                                    .background(on ? Theme.mark : Theme.folioSurface, in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous).stroke(on ? Theme.goldRim : Theme.hairline, lineWidth: on ? 1.0 : 0.7))
                                }
                                .buttonStyle(PressStyle())
                            }
                        }
                    }

                    EditorialDivider(inset: 0)
                    PaperStepper(title: "国家数", value: $options.nations, range: 2...selectedTier.maxNations, unit: "国")
                    EditorialDivider(inset: 0)
                    PaperStepper(
                        title: "州郡数",
                        value: Binding(
                            get: { max(options.nations, min(selectedTier.maxProvinces, options.provinceCount)) },
                            set: { options.provinces = String(max(options.nations, min(selectedTier.maxProvinces, $0))) }
                        ),
                        range: options.nations...selectedTier.maxProvinces,
                        unit: "州"
                    )
                    EditorialDivider(inset: 0)

                    // 山河种子输入 + 种子簿入口
                    HStack(spacing: 8) {
                        InkIcon(glyph: .seedBook, size: 16, weight: 1.7).foregroundStyle(Theme.ink2).frame(width: Theme.Layout.iconGutter)
                        Text("山河种子").font(Theme.body).foregroundStyle(Theme.ink2)
                        Spacer()
                        TextField("", text: $options.seed, prompt: Text("随机 · \(rolled.prefix(6))").foregroundColor(Theme.ink2.opacity(0.6)))
                            .paperField(width: 126).keyboardType(.numberPad).multilineTextAlignment(.trailing)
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
                                GameFeel.shared.tap()
                                immediateRoll = true
                                options.seed = ""
                            } label: {
                                InkIcon(glyph: .close, size: 12, weight: 1.8)
                                    .foregroundStyle(Theme.ink2)
                                    .frame(width: 30, height: 30)
                                    .background(Theme.wash.opacity(0.75), in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                            }
                            .buttonStyle(.giltSubtle)
                        }
                        Button {
                            GameFeel.shared.tap()
                            showSeedBook = true
                        } label: {
                            HStack(spacing: 4) {
                                InkIcon(glyph: .seedBook, size: 13, weight: 1.7)
                                Text("簿(\(seedHistory.count))").font(Theme.caption).monospacedDigit()
                            }
                            .foregroundStyle(Theme.gold)
                            .padding(.horizontal, 9).frame(height: 32)
                            .background(Theme.gold.opacity(0.10), in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous).stroke(Theme.goldRim.opacity(0.55), lineWidth: 0.7))
                        }
                        .buttonStyle(PressStyle())
                    }
                }
                .padding(Theme.Layout.cardPadding)
                .background(Theme.paperLight, in: RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous).stroke(Theme.hairline, lineWidth: 0.75))
            }
            .padding(.horizontal, Theme.Layout.pageInset)
        }

        // 3. 外交态势与命名体系（图文并排雅致宣纸卡）
        VStack(alignment: .leading, spacing: 10) {
            EditorialSectionHeader(title: "开局态势与命名", icon: .diplomacy, trailing: nil)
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
                                .frame(maxWidth: .infinity).frame(height: 34)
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
                                .frame(maxWidth: .infinity).frame(height: 36)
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
                PaperStepper(title: "北界纬度", value: $options.climate.north, range: -80...90, unit: "")
                EditorialDivider(inset: 0)
                PaperStepper(title: "南界纬度", value: $options.climate.south, range: -90...80, unit: "")
            }
            .padding(Theme.Layout.cardPadding)
            .background(Theme.paperLight, in: RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous).stroke(Theme.hairline, lineWidth: 0.75))
            .padding(.horizontal, Theme.Layout.pageInset)
        }
    }

    // MARK: - 底部固定 Brass Fretlight 行动坞（自绘微调 + 50pt 琥珀亮金主胶囊）
    private var bottomActionDock: some View {
        VStack(spacing: 0) {
            Rectangle().fill(GiltTokens.Palette.hairline).frame(height: 1.0)
            HStack(spacing: 10) {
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
                        .frame(height: 50)
                        .padding(.horizontal, 16)
                        .background(GiltTokens.Palette.wash, in: Capsule())
                        .overlay(Capsule().strokeBorder(GiltTokens.Palette.hairline, lineWidth: 1.0))
                    }
                    .buttonStyle(PressStyle())
                }
                BrassCapsuleCTA(
                    title: "开始推演 · 生成世界",
                    glyph: .play,
                    height: 50
                ) {
                    GameFeel.shared.scrollOpen()
                    start(chosen)
                }
            }
            .padding(.horizontal, Theme.Layout.pageInset)
            .padding(.top, 10)
            .padding(.bottom, 10)
            .background(GiltTokens.Palette.bar.opacity(0.98))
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
            ZStack(alignment: .bottomTrailing) {
                ZStack {
                    // 暖宣海洋底色（对齐 MapPalette.Ocean.warmPaper，杜绝闪烁纯白或荧光蓝）
                    // v38.7.3：单层原子 Image 原地换帧（移除双层叠放与 .id 强制重建），彻底根治闪白与重影。
                    Theme.seaColor("warmPaper")
                    if let terrain {
                        Image(uiImage: terrain)
                            .resizable()
                            .interpolation(.high)
                            .scaledToFit()
                            .scaleEffect(inlineZoomScale)
                            .offset(inlinePanOffset)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    if renderingTerrain && terrain == nil {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.mini).tint(Theme.paperLight)
                            Text("铺宣勘绘山河…").font(Theme.sans(11.5)).foregroundStyle(Theme.onAccent)
                        }
                        .padding(.horizontal, 11).padding(.vertical, 5)
                        .background(GiltTokens.Palette.mapScrim.opacity(0.80), in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                    }
                }
                .modifier(OptionalFrameHeightModifier(height: frameHeight, aspect: mapAspect))
                .frame(maxWidth: .infinity)
                .clipped()
                .overlay(
                    Rectangle()
                        .stroke(Theme.goldRim.opacity(0.45), lineWidth: 0.85)
                        .padding(4)
                        .allowsHitTesting(false)
                )
                .contentShape(Rectangle())
                .onTapGesture {
                    GameFeel.shared.tap()
                    showFullPreview = true
                }
                // 左上：格局与种子复制铭牌
                .overlay(alignment: .topLeading) {
                    Button {
                        UIPasteboard.general.string = seed
                        GameFeel.shared.tap()
                        withAnimation(Motion.tap) { seedCopied = true }
                        seedCopySerial &+= 1
                    } label: {
                        HStack(spacing: 5) {
                            Text(Names.templates.first(where: { $0.id == options.template })?.name ?? options.template)
                                .font(GiltTokens.Typography.meta).foregroundStyle(Theme.onAccent)
                            Text(seedCopied ? "· 已复制" : "· #\(seed.prefix(6))")
                                .font(GiltTokens.Typography.meta).foregroundStyle(seedCopied ? GiltTokens.Palette.goldDeep : Theme.onAccent.opacity(0.72)).monospacedDigit()
                        }
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(GiltTokens.Palette.mapScrim.opacity(0.74), in: Capsule())
                        .overlay(Capsule().strokeBorder(GiltTokens.Palette.hudHighlight.opacity(0.42), lineWidth: 0.75))
                    }
                    .buttonStyle(PressStyle())
                    .padding(10)
                }
                // 右上：地貌 / 势力 / 水系 三态切换胶囊
                .overlay(alignment: .topTrailing) {
                    HStack(spacing: 2) {
                        ForEach(PreviewTab.allCases) { tab in
                            let on = previewTab == tab
                            Button {
                                GameFeel.shared.tap()
                                immediateRoll = true
                                withAnimation(Motion.tap) { previewTab = tab }
                            } label: {
                                Text(tab.rawValue)
                                    .font(GiltTokens.Typography.meta)
                                    .foregroundStyle(on ? GiltTokens.Palette.goldDeep : Theme.onAccent.opacity(0.78))
                                    .padding(.horizontal, 9).frame(height: 26)
                                    .background {
                                        if on {
                                            Capsule()
                                                .fill(GiltTokens.Palette.mark)
                                                .overlay(Capsule().strokeBorder(GiltTokens.Palette.selectedGlassRim, lineWidth: 0.8))
                                                .matchedGeometryEffect(id: "preview-tab", in: previewTabPill)
                                        }
                                    }
                            }
                            .buttonStyle(.giltStandard)
                        }
                    }
                    .padding(2.5)
                    .background(GiltTokens.Palette.mapScrim.opacity(0.76), in: Capsule())
                    .overlay(Capsule().strokeBorder(GiltTokens.Palette.hudHighlight.opacity(0.42), lineWidth: 0.75))
                    .animation(GiltMotion.segmentSlide, value: previewTab)
                    .padding(10)
                }
                // 左下：展幅/巨幅切换 + 全屏详览放大按钮 + 缩放倍率
                .overlay(alignment: .bottomLeading) {
                    HStack(spacing: 6) {
                        Button {
                            GameFeel.shared.tap()
                            withAnimation(Motion.panel) { terrainFrameTier = (terrainFrameTier + 1) % 3 }
                        } label: {
                            Text(frameLabel)
                                .font(GiltTokens.Typography.meta)
                                .foregroundStyle(Theme.onAccent)
                                .padding(.horizontal, 10).frame(height: 30)
                                .background(GiltTokens.Palette.mapScrim.opacity(0.74), in: Capsule())
                                .overlay(Capsule().strokeBorder(GiltTokens.Palette.hudHighlight.opacity(0.42), lineWidth: 0.7))
                        }
                        .buttonStyle(PressStyle())

                        Button {
                            GameFeel.shared.tap()
                            showFullPreview = true
                        } label: {
                            HStack(spacing: 4) {
                                InkIcon(glyph: .zoomIn, size: 12.5, weight: 1.75)
                                Text("详览").font(GiltTokens.Typography.meta)
                            }
                            .foregroundStyle(Theme.onAccent)
                            .padding(.horizontal, 10).frame(height: 30)
                            .background(GiltTokens.Palette.mapScrim.opacity(0.74), in: Capsule())
                            .overlay(Capsule().strokeBorder(GiltTokens.Palette.hudHighlight.opacity(0.42), lineWidth: 0.7))
                        }
                        .buttonStyle(PressStyle())

                        if inlineZoomScale > 1.04 {
                            Button {
                                GameFeel.shared.tap()
                                withAnimation(Motion.tap) {
                                    inlineZoomScale = 1.0; inlineLastZoomScale = 1.0
                                    inlinePanOffset = .zero; inlineLastPanOffset = .zero
                                }
                            } label: {
                                Text(String(format: "%.1f× 复原", inlineZoomScale))
                                    .font(Theme.caption).monospacedDigit()
                                    .foregroundStyle(Theme.tealInk)
                                    .padding(.horizontal, 8).frame(height: 28)
                                    .background(Theme.folioSurface.opacity(0.95), in: Capsule())
                                    .overlay(Capsule().stroke(Theme.goldRim, lineWidth: 0.8))
                            }
                            .buttonStyle(PressStyle())
                        } else if refiningExact {
                            HStack(spacing: 4) {
                                ProgressView().controlSize(.mini).tint(Theme.gold)
                                Text("精绘国界").font(Theme.sans(10.5)).foregroundStyle(Theme.ink2)
                            }
                            .padding(.horizontal, 8).frame(height: 26)
                            .background(Theme.paperLight.opacity(0.90), in: Capsule())
                        }
                    }
                    .padding(10)
                }

                // 右下：金线青字「换一方山河」（命中预摇队列时 0ms 瞬切）
                Button {
                    rollNextSeed()
                } label: {
                    HStack(spacing: 5) {
                        InkIcon(glyph: .refresh, size: 13.5, weight: 1.75)
                            .rotationEffect(.degrees(refreshSpin))
                        Text("换一方山河").font(Theme.label)
                    }
                    .foregroundStyle(GiltTokens.Palette.goldDeep).padding(.horizontal, 13).frame(height: 32)
                    .background(GiltTokens.Palette.mapScrim.opacity(renderingTerrain && terrain == nil ? 0.68 : 0.80), in: Capsule())
                    .overlay(Capsule().strokeBorder(GiltTokens.Palette.selectedGlassRim, lineWidth: 0.85))
                }
                .buttonStyle(PressStyle()).padding(10)
            }

            // 底部极简地理勘测条（等宽数字 + 河流脉数 + 右侧战略评语）
            HStack(spacing: 7) {
                if let st = terrainStats {
                    atlasStat(label: "陆", value: "\(st.landPercent)%")
                    Rectangle().fill(Theme.hairline).frame(width: 0.75, height: 12)
                    atlasStat(label: "山", value: "\(st.mountainPercent)%")
                    Rectangle().fill(Theme.hairline).frame(width: 0.75, height: 12)
                    atlasStat(label: "林", value: "\(st.forestPercent)%")
                    if st.riverCount > 0 {
                        Rectangle().fill(Theme.hairline).frame(width: 0.75, height: 12)
                        atlasStat(label: "河", value: "\(st.riverCount)脉")
                    }
                    Spacer(minLength: 4)
                    Text(terrainVerdict(st))
                        .font(Theme.caption)
                        .foregroundStyle(Theme.goldDeep)
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)
                } else {
                    Text("正在铺宣勘绘山河……").font(Theme.caption).foregroundStyle(Theme.ink2)
                    Spacer(minLength: 0)
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 9)
            .background(Theme.folioSurface)
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous).stroke(Theme.hairline, lineWidth: 0.8))
    }

    private func rollNextSeed() {
        GameFeel.shared.tap()
        withAnimation(.snappy(duration: 0.34, extraBounce: 0.10)) {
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

    private func terrainVerdict(_ st: PreviewWorld.ThumbnailStats) -> String {
        if st.landPercent <= 28 || options.template == "archipelago" {
            return "星罗海疆 · 舟师争雄"
        }
        if st.mountainPercent >= 26 {
            return "崇山天险 · 关隘易守"
        }
        if st.forestPercent >= 38 {
            return "林泽丰茂 · 奇兵伏击"
        }
        if st.landPercent >= 56 {
            return "广袤中土 · 铁骑逐鹿"
        }
        return "\(st.coastKind) · 陆海兼资"
    }

    private func atlasStat(label: String, value: String) -> some View {
        HStack(spacing: 2.5) {
            Text(label).font(Theme.caption).foregroundStyle(Theme.ink2).lineLimit(1).fixedSize(horizontal: true, vertical: false)
            EditorialValueText(value, size: 13, color: Theme.ink)
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    /// v38.7.3 统一 512px 单阶段无闪烁预览：
    /// - 地貌/水系直出纯净山河；
    /// - 势力视图跳过假随机 Voronoi 预演，直接绘制 1:1 精确州郡疆界（首次无图时先衬纯净地貌，绝不闪现假势力色块）。
    private func drawTerrainProgressive() async {
        guard let inputs else { return }
        let fast = immediateRoll || terrain == nil
        immediateRoll = false
        if !fast {
            try? await Task.sleep(nanoseconds: 90_000_000)
            guard !Task.isCancelled else { return }
        }
        renderingTerrain = true
        refiningExact = false
        let seed = self.seed
        let template = options.template
        let n = options.nations
        let cities = max(n, min(selectedTier.maxProvinces, options.provinceCount))
        let mode = previewTab.mode
        let previewWidth = 512

        if mode != .nations {
            let res = await Task.detached(priority: .userInitiated) {
                terrainThumbnailStage1(inputs, seed: seed, template: template, previewNations: 0, cities: cities, mode: mode, width: previewWidth)
            }.value
            guard !Task.isCancelled else { return }
            renderingTerrain = false
            if let res {
                terrain = res.image
                terrainStats = res.stats
                recordSeedHistory(seed: seed, template: template, stats: res.stats)
            }
            return
        }

        // v38.9.1：势力视图一步直出精确版图（配合 PreviewCacheStore 两级地形与地表缓存），
        // 彻底消除「先闪出纯地形/假势力再跳变成真实势力范围」的视觉闪烁！
        refiningExact = true
        let exact = await Task.detached(priority: .userInitiated) {
            terrainThumbnailStage2(inputs, seed: seed, template: template, previewNations: n, cities: cities, width: previewWidth)
        }.value
        guard !Task.isCancelled else { return }
        refiningExact = false
        renderingTerrain = false
        if let exact {
            terrain = exact.image
            terrainStats = exact.stats
            recordSeedHistory(seed: seed, template: template, stats: exact.stats)
        }
    }

    /// 金线卷首二选一书页卡（未选素白细线 / 选中淡金荧光晕底 + 1pt 淡金线框 + 交互青重点）。
    private func choice(_ id: String, _ title: String, _ glyph: InkGlyph, _ note: String, selection: Binding<String>) -> some View {
        let on = selection.wrappedValue == id
        return Button {
            GameFeel.shared.tap()
            withAnimation(Motion.tap) { selection.wrappedValue = id }
        } label: {
            HStack(spacing: 10) {
                InkIcon(glyph: glyph, size: 18, weight: 1.7, filled: on)
                    .foregroundStyle(on ? Theme.tealInk : Theme.ink2)
                    .frame(width: 32, height: 32)
                    .background(on ? Theme.tealWash : Theme.wash.opacity(0.65), in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(Theme.serif(14.8)).foregroundStyle(on ? Theme.tealInk : Theme.ink).lineLimit(1)
                    Text(note).font(Theme.caption).foregroundStyle(Theme.ink2).lineLimit(1).minimumScaleFactor(0.75)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 11).padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
            .background(on ? Theme.mark : Theme.folioSurface, in: RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous)
                    .stroke(on ? Theme.goldRim : Theme.hairline, lineWidth: on ? 1.0 : 0.75)
            )
        }
        .buttonStyle(PressStyle())
    }
}

/// v17.3.0 全屏舆图捏合详览页（1×–4× 双指缩放与拖拽查河道关隘 + 实时切换地貌/势力/水系）。
private struct AtlasFullPreviewSheet: View {
    let image: UIImage?
    let stats: PreviewWorld.ThumbnailStats?
    let templateName: String
    let seed: String
    @Binding var previewTab: NewWorldSheet.PreviewTab
    let refiningExact: Bool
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
                Color(red: 0.32, green: 0.49, blue: 0.53)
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
                    Text("尚未生成预览图").font(Theme.body).foregroundStyle(Theme.onAccent)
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
                                .padding(.horizontal, 10).frame(height: 28)
                                .background(on ? Theme.mark : Color.clear, in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous)
                                        .stroke(on ? Theme.goldRim : Color.clear, lineWidth: 0.85)
                                )
                        }
                        .buttonStyle(.giltStandard)
                    }
                }
                .padding(3)
                .background(Theme.paperLight.opacity(0.95), in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous).stroke(Theme.hairline, lineWidth: 0.75))
                .padding(14)
            }
            .overlay(alignment: .bottomLeading) {
                Text(refiningExact ? "后台精绘 1:1 州郡国界中…" : "双指捏合最高 10× 放大 · 当前 \(String(format: "%.1f×", scale)) · 双击复原")
                    .font(Theme.caption).monospacedDigit()
                    .foregroundStyle(Theme.onAccent)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(GiltTokens.Palette.mapScrim.opacity(0.80), in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                    .padding(14)
            }
            .overlay(alignment: .bottomTrailing) {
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
                .padding(14)
            }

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
                    .foregroundStyle(Theme.folioSurface)
                    .padding(.horizontal, 12).frame(height: 38)
                    .background(Theme.ink, in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous).stroke(Theme.goldRim.opacity(0.75), lineWidth: 0.85))
                }
                .buttonStyle(PressStyle())

                Button {
                    GameFeel.shared.tap()
                    dismiss()
                } label: {
                    Text("收起").font(Theme.label)
                        .foregroundStyle(Theme.ink)
                        .padding(.horizontal, 14).frame(height: 38)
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
                                                Text(tplName).font(Theme.serif(15)).foregroundStyle(isCur ? Theme.seal : Theme.ink)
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
                            .background(isCur ? Theme.seal.opacity(0.06) : Theme.paperLight, in: RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous).stroke(isCur ? Theme.seal.opacity(0.6) : Theme.hairline, lineWidth: isCur ? 1.1 : 0.75))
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
            RoundedRectangle(cornerRadius: 9, style: .continuous)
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
                        ctx.fill(sn, with: .color(active ? Theme.paper2 : Theme.paperLight.opacity(0.92)))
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
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .stroke(active ? Theme.seal.opacity(0.78) : Theme.ink.opacity(0.20), lineWidth: active ? 1.1 : 0.85)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                    .stroke(active ? Theme.goldRim.opacity(0.55) : Theme.gold.opacity(0.26), lineWidth: 0.55)
                    .padding(1.8)
            )
        }
    }
}

/// v38.9.3：统一加载顶栏操作胶囊（位于真实系统安全区之内，视觉高 36pt、触控热区 ≥44×44pt），
/// 统一用于 `LaunchingBackdropView`、`GeneratingView` 与 `FoundingView`，彻底杜绝贴顶压入灵动岛/刘海。
struct LoadingTopBar: View {
    var isSkip: Bool = false
    let action: () -> Void
    var onFrameMeasured: ((CGRect) -> Void)? = nil

    var body: some View {
        HStack {
            Spacer(minLength: 0)
            Button {
                GameFeel.shared.tap()
                action()
            } label: {
                HStack(spacing: 4) {
                    if isSkip {
                        InkIcon(glyph: .play, size: 11, weight: 1.8)
                            .foregroundStyle(Theme.onAccent)
                    } else {
                        PhosphorIcon(glyph: .chevronLeft, size: 12, weight: .light)
                            .foregroundStyle(Theme.ink2)
                    }
                    Text(isSkip ? "跳过展卷" : "返回标题")
                        .font(Theme.sans(12.5, weight: .medium))
                        .foregroundStyle(isSkip ? Theme.onAccent : Theme.ink)
                        .lineLimit(1)
                }
                .padding(.horizontal, 12)
                .frame(height: 36)
                .background(isSkip ? Theme.seal : Theme.paperLight.opacity(0.95), in: Capsule())
                .overlay(Capsule().stroke(isSkip ? Theme.goldRim.opacity(0.45) : Theme.hairline, lineWidth: 0.75))
                .shadow(color: Theme.ink.opacity(0.10), radius: 5, y: 2)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            .accessibilityIdentifier("loading.top.action")
            .accessibilityLabel(isSkip ? "跳过展卷" : "返回标题")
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
                                        .background(Theme.seal, in: Capsule())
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

/// v24.0.0 宋韵「卷首御览 · 副本导览」两段式入局页：
/// - 阶段一（加载前 / 建图就绪）：全幅宋韵宣纸呈现真实国界缩略舆图、时代印鉴、剧本史话背景、战略脉络与推荐势力导览，
///   地图在后台建成后立刻亮起朱砂「启卷展图 · 墨晕入局」印钮（并支持「细览卷首」驻留细读，不再 0.5 秒一闪而过！）；
/// - 阶段二（墨晕展开）：点击启卷后丝滑淡出至温润空白生宣，把 100% 屏幕交给经典水墨浸润展开动画！
struct LaunchingBackdropView: View {
    let launchStore: LaunchStore
    @ObservedObject var controller: MapController
    let ocean: String
    var onEnterMap: () -> Void = {}
    var onPinBriefing: () -> Void = {}
    var onCancel: () -> Void = {}
    var onDowngrade: ((MapResolutionTier) -> Void)? = nil

    private func opacityForReveal(_ reveal: Float) -> Double {
        if ShotTour.on && reveal >= 0.025 { return 0 }
        if launchStore.revealStarted { return 0.0 }
        if reveal <= 0.02 { return 1.0 }
        return Double(max(0, 1.0 - reveal / 0.08))
    }

    var body: some View {
        if let backdrop = launchStore.backdrop {
            let reveal = controller.revealNow ?? controller.reveal
            let alpha = opacityForReveal(reveal)
            let ready = launchStore.readyToEnter
            let note = launchStore.note

            ZStack {
                // 纯装饰底纸与远山独立铺满屏幕边缘，不剥夺前景交互控件的系统安全区。
                ZStack {
                    GiltTokens.Palette.canvas
                    RadialGradient(
                        colors: [
                            GiltTokens.Palette.amber.opacity(0.14),
                            GiltTokens.Palette.gold.opacity(0.04),
                            Color.clear
                        ],
                        center: UnitPoint(x: 0.5, y: 0.25),
                        startRadius: 16,
                        endRadius: 560
                    )
                    .allowsHitTesting(false)
                }
                .ignoresSafeArea()

                GeometryReader { geo in
                    let isCompactH = geo.size.height < 520
                    let cardMaxW = min(geo.size.width - Theme.Layout.pageInset * 2, 580)

                    VStack(spacing: 0) {
                        if !ShotTour.on || ShotTour.showLoadingChrome {
                            LoadingTopBar(
                                isSkip: false,
                                action: onCancel,
                                onFrameMeasured: ShotTour.showLoadingChrome ? { ShotTour.lastLoadingButtonFrame = $0 } : nil
                            )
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

                                // 2. 真实国界宋韵画框预览（v38.9.5：严格按原图比例紧贴裁角，消除左右青绿留边条且零裁切版图）
                                if let img = backdrop.image {
                                    let imgAspect = img.size.height > 1 ? (img.size.width / img.size.height) : (16.0 / 9.0)
                                    Image(uiImage: img)
                                        .resizable()
                                        .interpolation(.high)
                                        .aspectRatio(imgAspect, contentMode: .fit)
                                        .overlay {
                                            LinearGradient(
                                                colors: [.clear, GiltTokens.Palette.mapScrim.opacity(0.46)],
                                                startPoint: .center,
                                                endPoint: .bottom
                                            )
                                            .allowsHitTesting(false)
                                        }
                                        .overlay(alignment: .bottomLeading) {
                                            Text(backdrop.badge)
                                                .font(Theme.label)
                                                .foregroundStyle(Theme.onAccent)
                                                .padding(.horizontal, 10)
                                                .padding(.vertical, 4)
                                                .background(GiltTokens.Palette.mapScrim.opacity(0.84), in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous)
                                                        .strokeBorder(GiltTokens.Palette.hudBorder.opacity(0.85), lineWidth: 0.8)
                                                        .allowsHitTesting(false)
                                                )
                                                .padding(10)
                                        }
                                        .background(Theme.seaColor(ocean))
                                        .clipShape(RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous)
                                                .stroke(Theme.gold.opacity(0.55), lineWidth: 1.0)
                                                .allowsHitTesting(false)
                                        )
                                        .shadow(color: Theme.ink.opacity(0.12), radius: 8, y: 3)
                                        .frame(maxWidth: cardMaxW, maxHeight: isCompactH ? 132 : 210)
                                } else {
                                    HStack(spacing: 8) {
                                        Rectangle().fill(Theme.goldRim.opacity(0.7)).frame(width: 22, height: 0.75)
                                        Text(backdrop.badge)
                                            .font(Theme.label)
                                            .foregroundStyle(Theme.seal)
                                            .lineLimit(1)
                                        Rectangle().fill(Theme.goldRim.opacity(0.7)).frame(maxWidth: .infinity, maxHeight: 0.75)
                                    }
                                    .frame(maxWidth: cardMaxW)
                                }

                                // 3. 副本史话背景与势力导览卡
                                if !backdrop.overview.isEmpty || !backdrop.highlights.isEmpty {
                                    VStack(alignment: .leading, spacing: isCompactH ? 8 : 11) {
                                        if !backdrop.keyFocus.isEmpty {
                                            HStack(spacing: 6) {
                                                Text("副本脉络")
                                                    .font(Theme.caption)
                                                    .foregroundStyle(GiltTokens.Palette.amberInk)
                                                    .padding(.horizontal, 7)
                                                    .padding(.vertical, 2)
                                                    .background(GiltTokens.Palette.gold, in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip))
                                                Text(backdrop.keyFocus)
                                                    .font(Theme.caption)
                                                    .foregroundStyle(Theme.gold)
                                                    .lineLimit(2)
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
                                                .foregroundStyle(Theme.seal)
                                            VStack(alignment: .leading, spacing: 6) {
                                                ForEach(backdrop.highlights.indices, id: \.self) { idx in
                                                    HStack(alignment: .top, spacing: 7) {
                                                        Circle()
                                                            .fill(Theme.seal.opacity(0.85))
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
                                    .padding(isCompactH ? 13 : Theme.Layout.cardPadding)
                                    .frame(maxWidth: cardMaxW, alignment: .leading)
                                    .background(Theme.paperLight.opacity(0.95), in: RoundedRectangle(cornerRadius: Theme.Control.cornerCard))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: Theme.Control.cornerCard)
                                            .stroke(Theme.line, lineWidth: 0.75)
                                            .allowsHitTesting(false)
                                    )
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
                                        Text("筹算阶段 \(shownStep)/\(totalSteps)")
                                            .font(Theme.caption)
                                            .foregroundStyle(GiltTokens.Palette.gold)
                                            .monospacedDigit()
                                    }
                                    BrassPlaybackLine(
                                        progress: CGFloat(shownStep) / CGFloat(totalSteps),
                                        indeterminate: true
                                    )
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
            .opacity(alpha)
            .animation(.easeOut(duration: 0.32), value: alpha)
        }
    }
}

// 引擎建世铺卷过场（v38.9.8 极简宣纸静雅构型：取消无限旋转虚线杂环，统一 InkDotMatrixLoader + 细金框朱印）
struct GeneratingView: View {
    let launchStore: LaunchStore
    var onCancel: (() -> Void)? = nil
    var body: some View {
        let note = launchStore.note
        let hasBackdrop = launchStore.backdrop?.image != nil
        ZStack {
            if hasBackdrop {
                Theme.paper.opacity(0.64).ignoresSafeArea()
            } else {
                MemorialPaper(rules: false).ignoresSafeArea()
            }
            VStack(spacing: 18) {
                VStack(spacing: 16) {
                    BrassEmblemMark(size: 50, glowing: true)
                    VStack(spacing: 5) {
                        Text(note.isEmpty ? "正在展开世界，请稍候" : note)
                            .font(Theme.serif(19))
                            .foregroundStyle(GiltTokens.Palette.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        Text("山川海陆、江河州郡与列国邦交依次成形")
                            .font(Theme.caption)
                            .foregroundStyle(GiltTokens.Palette.secondary)
                            .lineLimit(1)
                    }
                    BrassPlaybackLine(indeterminate: true)
                        .frame(width: 210)
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 26)
                .background(GiltTokens.Palette.surfaceRaised, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.card, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: GiltTokens.Radius.card, style: .continuous)
                        .strokeBorder(GiltTokens.Palette.hairline, lineWidth: 1.0)
                )
            }
            .padding(.horizontal, 28)

            if let onCancel, !ShotTour.on {
                VStack {
                    LoadingTopBar(isSkip: false, action: onCancel)
                    Spacer()
                }
            }
        }
    }
}

// MARK: - game

/// v12.0.0 双阶段御卷建世浮卡（根治“前期停在 1% 卡死不动 → 突然一闪而过看不懂细节”）：
/// - 第一阶段「勘舆筹算 (0%→32%)」：实时跟随引擎地形/海陆/列国/纹理构建进度，配活墨微光条与动态阶段文案，绝不僵死在 1%；
/// - 第二阶段「丹青展卷 (32%→100%)」：以 4.8 秒柔和节奏逐笔呈现八重山河画卷，右侧提供 44pt 高对比「跳过动画 ›」按钮随时秒进！
struct FoundingView: View {
    @ObservedObject var controller: MapController
    let launchStore: LaunchStore
    let cancel: () -> Void
    var onDowngrade: ((MapResolutionTier) -> Void)? = nil
    private var liveReveal: Float { controller.revealNow ?? controller.reveal }

    struct StageMeta: Equatable {
        let until: Float
        let seal: String
        let title: String
        let poetic: String
    }

    static let prepStages: [StageMeta] = [
        StageMeta(until: 0.08, seal: "筹", title: "勘测真实地形与海陆轮廓", poetic: "正在调取高精度地理底图并并行演算海洋"),
        StageMeta(until: 0.16, seal: "勘", title: "划定州郡山川与水系航道", poetic: "正在生成山脉流域、海港与不可通行边界"),
        StageMeta(until: 0.24, seal: "封", title: "初始化各国政权与部队编制", poetic: "正在按史实落位都城、国境、将领与军备代阶"),
        StageMeta(until: 0.32, seal: "绘", title: "装配高精舆图纹理 · 即将展卷", poetic: "山河着色与国名版式就绪，丹青立现"),
    ]

    static let stages: [StageMeta] = [
        StageMeta(until: 0.15, seal: "海", title: "铺纸注海", poetic: "澄墨入宣，四海波兴"),
        StageMeta(until: 0.30, seal: "岸", title: "勾勒海岸", poetic: "岬湾初定，洲岛分明"),
        StageMeta(until: 0.44, seal: "山", title: "晕染山河", poetic: "青绿皴染，峰峦叠翠"),
        StageMeta(until: 0.50, seal: "川", title: "疏浚江河", poetic: "大河奔流，林木蔚然"),
        StageMeta(until: 0.56, seal: "州", title: "划分州郡", poetic: "经纬分疆，郡县棋布"),
        StageMeta(until: 0.75, seal: "国", title: "分封列国", poetic: "裂土封侯，诸雄并起"),
        StageMeta(until: 0.85, seal: "界", title: "勘定国界", poetic: "四境既明，雄关星列"),
        StageMeta(until: 1.00, seal: "城", title: "营建城邦", poetic: "城郭宏开，通商海港"),
    ]

    @State private var started = Date()

    var body: some View {
        // v16.2.0：10Hz 节流刷新（较旧版 30Hz 降 67% 建世期主线程占用），右上角安全区新增随时可点的干净「返回标题」按钮。
        TimelineView(.animation(minimumInterval: 1.0 / 10.0)) { context in
            let note = launchStore.note
            let reveal = liveReveal
            let elapsed = max(0, context.date.timeIntervalSince(started))
            let inPrepPhase = (controller.revealClock == nil && reveal < 0.05)
            let canSkip = !inPrepPhase && controller.revealClock != nil && reveal > 0.06 && !ShotTour.on

            // Phase 1 (0% -> 32%): 实时根据 LaunchStore 单一真相源阶段（6 段 / 4 档映射）与平滑计时推进
            let stageFloor = Double(min(3, max(0, launchStore.foundingStage))) * 0.075
            let prepCreep = (1.0 - exp(-elapsed / 1.8)) * 0.24
            let prepProgress = min(0.31, max(0.04, max(stageFloor + 0.05, prepCreep)))
            let prepIndex = min(Self.prepStages.count - 1, max(launchStore.foundingStage, Int(prepProgress / 0.08)))

            // Phase 2 (32% -> 100%): 4.8s 柔和分段展卷动画，每笔清晰可见
            let revealStageIdx = Self.stages.firstIndex { reveal < $0.until } ?? (Self.stages.count - 1)
            let progress: Double = inPrepPhase
                ? prepProgress
                : min(1.0, max(0.32, 0.32 + Double(min(1.0, max(0.0, reveal))) * 0.68))

            let headerMeta: StageMeta = {
                if inPrepPhase {
                    let base = Self.prepStages[prepIndex]
                    if !note.isEmpty && note != "正在生成地形" {
                        return StageMeta(until: base.until, seal: base.seal, title: note, poetic: base.poetic)
                    }
                    return base
                }
                return Self.stages[revealStageIdx]
            }()
            let stepIndex = inPrepPhase ? prepIndex : revealStageIdx
            let stepTotal = inPrepPhase ? Self.prepStages.count : Self.stages.count
            let prevTitle: String? = (!inPrepPhase && revealStageIdx > 0) ? Self.stages[revealStageIdx - 1].title : nil

            VStack {
                if !ShotTour.on {
                    LoadingTopBar(isSkip: canSkip) {
                        if canSkip {
                            controller.skipReveal()
                        } else {
                            cancel()
                        }
                    }
                }
                Spacer()
                if !inPrepPhase && launchStore.revealStarted && !ShotTour.on {
                    // v24.0.0 墨晕展卷期极简轻雅落款胶囊：让出 95%+ 画面全屏呈现经典生宣水墨晕开！
                    HStack(spacing: 10) {
                        SealFace(text: headerMeta.seal, size: 28)
                        VStack(alignment: .leading, spacing: 1.5) {
                            Text(headerMeta.title)
                                .font(Theme.serif(14.5))
                                .foregroundStyle(Theme.ink)
                                .lineLimit(1)
                            Text(headerMeta.poetic)
                                .font(Theme.caption)
                                .foregroundStyle(Theme.ink2)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 8)
                        EditorialValueText("\(Int((min(1.0, Double(max(0, reveal))) * 100).rounded()))%", size: 13.5, color: GiltTokens.Palette.amber)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .frame(maxWidth: 328)
                    .background(Theme.paperLight.opacity(0.86), in: Capsule())
                    .overlay(Capsule().stroke(Theme.gold.opacity(0.45), lineWidth: 0.8).allowsHitTesting(false))
                    .shadow(color: Theme.ink.opacity(0.10), radius: 6, y: 2)
                    .padding(.horizontal, 18)
                    .padding(.bottom, 26)
                } else {
                VStack(alignment: .leading, spacing: 11) {
                    HStack(alignment: .center, spacing: 10) {
                        if inPrepPhase {
                            InkDotMatrixLoader(gridSize: 7, side: 32, tint: GiltTokens.Palette.goldDeep)
                        }
                        FoundingCartoucheHeader(
                            meta: headerMeta,
                            inPrepPhase: inPrepPhase,
                            stepIndex: stepIndex,
                            stepTotal: stepTotal,
                            prevTitle: prevTitle
                        )
                        .equatable()
                    }

                    // Brass Fretlight 3pt 琥珀双阶段进度线
                    if inPrepPhase {
                        VStack(spacing: 6) {
                            BrassPlaybackLine(progress: CGFloat(progress))
                            BrassPlaybackLine(indeterminate: true)
                            LoadingSlowRecoveryBar(
                                launchStore: launchStore,
                                maxWidth: .infinity,
                                onCancel: cancel,
                                onDowngrade: onDowngrade
                            )
                        }
                    } else {
                        BrassPlaybackLine(progress: CGFloat(progress))
                    }

                    HStack(spacing: 8) {
                        EditorialValueText("\(Int((progress * 100).rounded()))%", size: 15.5, color: GiltTokens.Palette.amber)
                        Text(inPrepPhase ? "勘舆筹算 · 阶段 \(stepIndex + 1)/\(stepTotal)" : "展图入局 · 第 \(stepIndex + 1)/\(stepTotal) 步")
                            .font(Theme.caption)
                            .foregroundStyle(GiltTokens.Palette.secondary)
                            .monospacedDigit()
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        if canSkip {
                            Button {
                                GameFeel.shared.tap()
                                controller.skipReveal()
                            } label: {
                                Text("跳过动画 ›")
                                    .font(Theme.label)
                                    .foregroundStyle(GiltTokens.Palette.amberInk)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 8)
                                    .background(GiltTokens.Palette.amber, in: Capsule())
                            }
                            .buttonStyle(PressStyle())
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                    }

                    if elapsed > 20 {
                        HStack(spacing: 8) {
                            Text("高精图集数据较多，仍在推算")
                                .font(Theme.kai(13))
                                .foregroundStyle(Theme.ink2)
                            Spacer(minLength: 8)
                            Button(action: cancel) {
                                Text("放弃，回标题")
                                    .font(Theme.kai(13))
                                    .foregroundStyle(Theme.seal)
                                    .frame(minHeight: 36)
                            }
                            .buttonStyle(PressStyle())
                        }
                        .transition(.opacity)
                    }
                }
                .padding(.horizontal, 18).padding(.vertical, 16)
                .frame(maxWidth: 368, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: GiltTokens.Radius.card, style: .continuous)
                        .fill(GiltTokens.Palette.surfaceRaised.opacity(0.96))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: GiltTokens.Radius.card, style: .continuous)
                        .strokeBorder(GiltTokens.Palette.hairline, lineWidth: 1.0)
                        .allowsHitTesting(false)
                )
                .padding(.horizontal, 16)
                .padding(.bottom, 34)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .top) {
                LinearGradient(
                    colors: [GiltTokens.Palette.mapScrim.opacity(0.45), .clear],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 92)
                .ignoresSafeArea(edges: .top)
                .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                if canSkip {
                    GameFeel.shared.tap()
                    controller.skipReveal()
                }
            }
        }
        .onAppear { started = Date() }
    }
}

/// 等值隔离的开卷抬头与阶段步进：仅在阶段跃迁时重绘，60fps 进度刷新零额外排版开销。
private struct FoundingCartoucheHeader: View, Equatable {
    let meta: FoundingView.StageMeta
    let inPrepPhase: Bool
    let stepIndex: Int
    let stepTotal: Int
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
            HStack(spacing: 5) {
                ForEach(0..<max(1, stepTotal), id: \.self) { i in
                    let done = i < stepIndex
                    let active = i == stepIndex
                    Capsule()
                        .fill(done ? GiltTokens.Palette.gold : (active ? GiltTokens.Palette.amber : GiltTokens.Palette.hairline))
                        .frame(width: active ? 20 : 7, height: 3.5)
                }
                Spacer(minLength: 0)
                if inPrepPhase {
                    Text("构建地图中")
                        .font(Theme.sans(10.5))
                        .foregroundStyle(GiltTokens.Palette.gold)
                }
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
