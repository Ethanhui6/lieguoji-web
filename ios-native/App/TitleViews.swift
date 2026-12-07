import SwiftUI
import Combine
import CoreText
import UniformTypeIdentifiers
import LieguojiCore

/// The launch animation on the game's own rice paper (the system launch screen is the same paper
/// colour, so the hand-over from the home screen does not flash): a drop of ink soaks into the sheet,
/// far hills wash in along the bottom, 列國紀 is brushed stroke-down one character at a time, the
/// vermilion seal is pressed beside it, then the ink fades and the blank sheet becomes the world's
/// own paper, on which the title map is painted (its reveal starts from blank paper too). Shapes and
/// gradients only (no blur, no offscreen blend), so it holds the frame rate while the backdrop is built.
struct SplashView: View {
    let done: () -> Void
    @State private var soaked = false
    @State private var contours = false
    @State private var hills = false
    @State private var compassSpin = false
    @State private var brushed = 0
    @State private var stamped = false
    @State private var stampRing = false
    @State private var motto = false
    @State private var canSkipHint = false
    @State private var dried = false
    @State private var finished = false
    @State private var finishTask: Task<Void, Never>?
    static let title = ["列", "國", "紀"]
    static let night = Color(red: 0.035, green: 0.09, blue: 0.11)
    static let gold = Color(red: 0.86, green: 0.74, blue: 0.5)
    static let sea = Color(red: 0.07, green: 0.2, blue: 0.24)

    private func finishNow() {
        guard !finished else { return }
        finished = true
        withAnimation(.easeOut(duration: 0.22)) { dried = true }
        finishTask?.cancel()
        finishTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 210_000_000)
            guard !Task.isCancelled else { return }
            done()
        }
    }

    var body: some View {
        ZStack {
            MemorialPaper(rules: false).ignoresSafeArea()
            // 舆图鎏金经纬仪环：纯矢量轻旋，零离屏模糊，营造大战略舆图开卷仪式感
            ZStack {
                Circle()
                    .stroke(Self.gold.opacity(0.24), style: StrokeStyle(lineWidth: 0.9, dash: [3, 6]))
                    .frame(width: 310, height: 310)
                    .rotationEffect(.degrees(compassSpin ? 28 : 0))
                Circle()
                    .stroke(Self.gold.opacity(0.16), lineWidth: 0.7)
                    .frame(width: 244, height: 244)
                Circle()
                    .stroke(Theme.seal.opacity(0.11), style: StrokeStyle(lineWidth: 0.8, dash: [8, 8]))
                    .frame(width: 376, height: 376)
                    .rotationEffect(.degrees(compassSpin ? -20 : 0))
            }
            .offset(y: -40)
            .scaleEffect(soaked ? 1.0 : 0.76)
            .opacity(soaked && !dried ? 1 : 0)

            // 舆图金墨等高线：在宣纸上轻轻铺展，不耗离屏渲染。
            InkContours()
                .trim(from: 0, to: contours ? 1 : 0)
                .stroke(Self.gold.opacity(0.36), style: StrokeStyle(lineWidth: 1.15, lineCap: .round))
                .ignoresSafeArea()
                .opacity(dried ? 0 : 1)
            // The ink drop: two soft rings spreading behind the title.
            ZStack {
                Circle().fill(RadialGradient(colors: [Theme.ink.opacity(0.14), Theme.ink.opacity(0.05), .clear], center: .center, startRadius: 0, endRadius: 190))
                    .frame(width: 380, height: 380).scaleEffect(soaked ? 1 : 0.15)
                Circle().fill(RadialGradient(colors: [Self.gold.opacity(0.14), Theme.seal.opacity(0.07), .clear], center: .center, startRadius: 0, endRadius: 130))
                    .frame(width: 260, height: 260).offset(x: 34, y: -24).scaleEffect(soaked ? 1 : 0.3)
            }
            .opacity(soaked && !dried ? 1 : 0).offset(y: -40)
            // 远近两重水墨远山：底部采用竖向柔化墨韵渐变，彻底消除椭圆白块与横线断层。
            VStack(spacing: 0) {
                Spacer()
                ZStack(alignment: .bottom) {
                    InkHills(seed: 11)
                        .fill(LinearGradient(colors: [Theme.ink.opacity(0.085), Theme.ink.opacity(0.03), .clear], startPoint: .top, endPoint: .bottom))
                        .frame(height: 195)
                    InkHills(seed: 4)
                        .fill(LinearGradient(colors: [Theme.ink.opacity(0.13), Theme.ink.opacity(0.06), Theme.ink.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                        .frame(height: 122)
                }
                .offset(y: hills ? 0 : 38).opacity(hills && !dried ? 1 : 0)
            }
            .ignoresSafeArea()
            HStack(alignment: .top, spacing: 18) {
                VStack(spacing: 6) {
                    ForEach(0..<3, id: \.self) { i in
                        // Each character is uncovered from the top down, as a brush writes it.
                        Text(Self.title[i]).font(Theme.kai(66)).foregroundStyle(Theme.ink)
                            .mask(alignment: .top) {
                                Rectangle().scaleEffect(x: 1, y: brushed > i ? 1 : 0.001, anchor: .top)
                            }
                    }
                }
                VStack(spacing: 14) {
                    ZStack {
                        Circle()
                            .stroke(Theme.seal.opacity(stampRing ? 0 : (stamped ? 0.55 : 0)), lineWidth: 2)
                            .frame(width: 52, height: 52)
                            .scaleEffect(stampRing ? 2.1 : 0.75)
                        SealMark(size: 42).rotationEffect(.degrees(-6))
                            .scaleEffect(stamped ? 1 : 1.75).opacity(stamped ? 1 : 0)
                    }
                    VerticalText("架空世界列国兴衰", size: 14).foregroundStyle(Theme.ink2)
                        .opacity(motto ? 1 : 0).offset(y: motto ? 0 : -8)
                }
                .padding(.top, 12)
            }
            .offset(y: -40)
            .opacity(dried ? 0 : 1).scaleEffect(dried ? 1.03 : 1)

            // 轻触跳过提示（0.55s 后柔淡浮现，绝不阻塞急于入局的玩家）
            VStack {
                Spacer()
                Text("轻触屏幕直接开卷")
                    .font(Theme.sans(11.5, weight: .medium))
                    .foregroundStyle(Theme.ink2.opacity(0.68))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(Theme.paperLight.opacity(0.55), in: Capsule())
                    .opacity(canSkipHint && !dried ? 1 : 0)
                    .padding(.bottom, 34)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            GameFeel.shared.tap()
            finishNow()
        }
        .task {
            withAnimation(.easeOut(duration: 1.0)) { soaked = true }
            withAnimation(.easeOut(duration: 1.3)) { contours = true }
            withAnimation(.linear(duration: 4.5)) { compassSpin = true }
            withAnimation(.easeOut(duration: 1.15).delay(0.12)) { hills = true }
            withAnimation(.easeOut(duration: 0.4).delay(0.55)) { canSkipHint = true }
            try? await Task.sleep(nanoseconds: 220_000_000)
            guard !Task.isCancelled && !finished else { return }
            for i in 1...3 {
                withAnimation(Motion.reveal) { brushed = i }
                try? await Task.sleep(nanoseconds: 220_000_000)
                guard !Task.isCancelled && !finished else { return }
            }
            try? await Task.sleep(nanoseconds: 120_000_000)
            guard !Task.isCancelled && !finished else { return }
            withAnimation(Motion.stamp) { stamped = true }
            withAnimation(.easeOut(duration: 0.55)) { stampRing = true }
            GameFeel.shared.tap()
            withAnimation(Motion.reveal.delay(0.12)) { motto = true }
            try? await Task.sleep(nanoseconds: 780_000_000)
            guard !Task.isCancelled && !finished else { return }
            finishNow()
        }
        .onDisappear {
            finishTask?.cancel()
            finishTask = nil
        }
    }
}

/// 宣纸背后的舆图等高波线（纯矢量路径，零离屏模糊，保持开场 60 帧）。
private struct InkContours: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        for i in 0..<4 {
            let y = rect.height * (0.24 + CGFloat(i) * 0.14)
            let amp = CGFloat(14 + i * 6)
            p.move(to: CGPoint(x: -10, y: y))
            p.addCurve(to: CGPoint(x: rect.width + 10, y: y - amp * 0.4),
                       control1: CGPoint(x: rect.width * 0.32, y: y - amp),
                       control2: CGPoint(x: rect.width * 0.68, y: y + amp))
        }
        return p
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
            RoundedRectangle(cornerRadius: size * 0.14, style: .continuous)
                .fill(Theme.paperLight.opacity(0.92))
                .frame(width: size * 1.08, height: size * 1.08)
            Seal(text: "龙", size: size)
        }
    }
}

// MARK: - title

struct TitleView: View {
    @ObservedObject var model: GameModel
    @State private var importing = false
    @State private var creating = false
    @State private var archive = false
    @State private var shown = false
    @State private var settings = false
    @State private var warRulesOpen = false
    @State private var notes = false
    @State private var authOpen = false
    @State private var hubOpen = false
    @State private var hubTab = "profile"
    @State private var updateSheetOpen = false
    @State private var hotUpdateSheetOpen = false
    @State private var createDetent: PresentationDetent = .fraction(0.89)
    @State private var initialCreateMode: NewWorldSheet.LaunchMode = .standard
    @State private var directMapChartOpen = false
    @State private var pendingLaunchTask: Task<Void, Never>?
    private var anySheetOpen: Bool {
        creating || archive || settings || notes || importing || authOpen || hubOpen || updateSheetOpen || hotUpdateSheetOpen || directMapChartOpen
    }
    /// A line of the classics under the title, changing each launch (merges hot-updated mottos).
    private static let mottos = ["天下大势，分久必合，合久必分", "兴，百姓苦；亡，百姓苦", "江山如画，一时多少豪杰", "运筹帷幄之中，决胜千里之外", "苟利国家生死以"]
    @State private var motto = (TitleView.mottos + HotPackManager.shared.extraMottos).randomElement() ?? "天下大势，分久必合，合久必分"
    @ObservedObject private var platform = OnlinePlatform.shared
    @ObservedObject private var hotPack = HotPackManager.shared
    var body: some View {
        ZStack {
            // Ink at the top, paper at the bottom: the title and the actions read over any world.
            // A soft ink wash from the very top edge (no band under the status bar): it fades out over a third.
            LinearGradient(stops: [.init(color: SplashView.night.opacity(0.5), location: 0), .init(color: SplashView.night.opacity(0.22), location: 0.16), .init(color: SplashView.night.opacity(0), location: 0.4),
                                   .init(color: Theme.paper.opacity(0), location: 0.5), .init(color: Theme.paper.opacity(0.96), location: 0.74)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea().allowsHitTesting(false)
            // 左上角题名墨晕衬底：改用纯径向渐变替代全屏 .mask 离屏合成，彻底消除主页 Metal 地图上方的离屏合成掉帧。
            RadialGradient(
                colors: [SplashView.night.opacity(0.68), SplashView.night.opacity(0.28), SplashView.night.opacity(0)],
                center: .topLeading,
                startRadius: 20,
                endRadius: 340
            )
            .ignoresSafeArea().allowsHitTesting(false)
            VStack(spacing: 0) {
                // The inscription: the title brushed top to bottom, the seal, and a line of the classics.
                HStack(alignment: .top, spacing: 14) {
                    VStack(spacing: 4) {
                        ForEach(Array(SplashView.title.enumerated()), id: \.offset) { i, ch in
                            Text(ch).font(Theme.kai(56)).foregroundStyle(Theme.paper)
                                .opacity(shown ? 1 : 0).offset(y: shown ? 0 : -12)
                                .animation(Motion.panel.delay(Double(i) * 0.08), value: shown)
                        }
                    }
                    VStack(alignment: .center, spacing: 12) {
                        SealMark(size: 30).rotationEffect(.degrees(-6))
                        VerticalText(motto, size: 13).foregroundStyle(SplashView.gold)
                    }
                    .padding(.top, 8)
                    .opacity(shown ? 1 : 0).animation(Motion.reveal.delay(0.3), value: shown)
                    Spacer(minLength: 8)
                    VStack(alignment: .trailing, spacing: 6) {
                        TitleOnlineHeader(
                            platform: platform,
                            hotPack: hotPack,
                            onOpenHub: { tab in hubTab = tab; hubOpen = true },
                            onOpenAuth: { authOpen = true },
                            onOpenHotUpdate: { hotUpdateSheetOpen = true }
                        )
                        if let upd = platform.updateInfo, upd.hasAppUpdate {
                            Button {
                                GameFeel.shared.tap()
                                updateSheetOpen = true
                            } label: {
                                HStack(spacing: 4) {
                                    PhosphorIcon(glyph: .lightning, size: 11, weight: .fill)
                                    Text("新版 v\(upd.latestVersion) · 更新")
                                        .font(Theme.caption)
                                        .monospacedDigit()
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.76)
                                }
                                .foregroundStyle(Theme.paperLight)
                                .padding(.horizontal, 10)
                                .frame(height: 30)
                                .background(Theme.seal, in: Capsule())
                            }
                            .buttonStyle(PressStyle())
                        }
                    }
                    .frame(maxWidth: 218, alignment: .trailing)
                    .padding(.trailing, 16)
                    .padding(.top, 4)
                    .opacity(shown ? 1 : 0)
                    .animation(Motion.reveal.delay(0.24), value: shown)
                }
                .padding(.leading, 22).padding(.top, 14)
                Spacer()
                VStack(spacing: 12) {
                    HotpatchSyncBanner(platform: platform, hotPack: hotPack)
                    Text("架空世界 · 列国兴衰").font(Theme.body).tracking(6).foregroundStyle(Theme.ink2)
                    Button {
                        initialCreateMode = .standard
                        creating = true
                    } label: {
                        HeroAction(title: "开创新世界", detail: "生成山河 · 分封列国 · 自观兴衰", symbol: "globe.asia.australia")
                    }
                    .rise(shown, 0.05)

                    // v18.0.0 开局直达双入口：历史剧本 & 外部舆图（MapChart / PNG / GeoJSON / SVG），无需再层层翻找
                    HStack(spacing: 10) {
                        Button {
                            GameFeel.shared.tap()
                            initialCreateMode = .historical
                            creating = true
                        } label: {
                            HStack(spacing: 8) {
                                InkIcon(glyph: .chronicle, size: 16, weight: 1.75).foregroundStyle(Theme.seal)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text("真实历史剧本").font(Theme.serif(14.5)).foregroundStyle(Theme.ink)
                                    Text("\(HistoricalScenarios.allScenarios.count) 卷史诗格局").font(Theme.sans(11)).foregroundStyle(Theme.ink2)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 12).frame(height: 52)
                            .background(Theme.paperLight.opacity(0.95), in: RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous).stroke(Theme.hairline, lineWidth: 0.75))
                        }

                        Button {
                            GameFeel.shared.tap()
                            directMapChartOpen = true
                        } label: {
                            HStack(spacing: 8) {
                                InkIcon(glyph: .mapImport, size: 16, weight: 1.75).foregroundStyle(Theme.jade)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text("接入外部地图").font(Theme.serif(14.5)).foregroundStyle(Theme.ink)
                                    Text("MapChart · PNG · SVG")
                                        .font(Theme.sans(11))
                                        .foregroundStyle(Theme.ink2)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.82)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 12).frame(height: 52)
                            .background(Theme.paperLight.opacity(0.95), in: RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous).stroke(Theme.hairline, lineWidth: 0.75))
                        }
                    }
                    .rise(shown, 0.08)

                    if model.hasSave {
                        Button { Task { await model.continueGame() } } label: {
                            HeroAction(title: "继续上次的世界", detail: "从最近的存档接着推演", symbol: "book.closed", primary: false)
                        }
                        .rise(shown, 0.11)
                    }
                    HStack(spacing: 10) {
                        Button { importing = true } label: { TileAction(title: "导入存档", symbol: "tray.and.arrow.down") }
                        Button { archive = true } label: { TileAction(title: "世界卷宗", symbol: "books.vertical") }
                        Button { settings = true } label: { TileAction(title: "设置", symbol: "slider.horizontal.3") }
                        Button {
                            hubTab = "update"
                            hubOpen = true
                        } label: { TileAction(title: platform.updateInfo?.hasAppUpdate == true ? "有新版" : "云更新", symbol: "book.pages") }
                    }
                    .rise(shown, 0.16)
                    Button {
                        GameFeel.shared.tap()
                        hubTab = "update"
                        hubOpen = true
                    } label: {
                        let hpVer = max(CloudConfig.shared.version, platform.hotpatchVersion)
                        let hpPart = hpVer > 0 ? " · 云热更 v\(hpVer)" : ""
                        let rttPart = platform.apiRTTMs.map { " · \($0)ms" } ?? ""
                        Text("\(AppVersion.text)\(hpPart)\(rttPart)")
                            .font(Theme.caption).foregroundStyle(Theme.ink2.opacity(0.78)).monospacedDigit()
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 2)
                }
                .buttonStyle(PressStyle())
                .frame(maxWidth: 440)
                .padding(.horizontal, Theme.Layout.sectionInset).padding(.bottom, 26)
            }
        }
        .statusBarHidden()
        .onAppear {
            model.controller.sheetOpen = anySheetOpen
            model.controller.sheetBottomFraction = anySheetOpen ? 0.89 : 0
            shown = false
            withAnimation(Motion.drift.delay(model.controller.reveal < 1 ? 0.9 : 0.1)) { shown = true }
        }
        .onDisappear {
            model.controller.sheetOpen = false
            model.controller.sheetBottomFraction = 0
            pendingLaunchTask?.cancel()
            pendingLaunchTask = nil
        }
        .onChange(of: anySheetOpen) { _, open in
            model.controller.sheetOpen = open
            model.controller.sheetBottomFraction = open ? 0.89 : 0
        }
        .onChange(of: model.tourTitle) { _, name in
            settings = name == "settings"
            creating = name == "new-world"
            archive = name == "archive"
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.data, .item]) { result in
            if case .success(let url) = result { Task { await model.importSave(from: url) } }
        }
        .sheet(isPresented: $creating) {
            NewWorldSheet(
                start: { options in
                    // v16.2.0：由 GameModel 托管开局协程 + 防连点锁，彻底修复 TitleView.onDisappear 误杀刚触发的建世任务！
                    creating = false
                    pendingLaunchTask?.cancel()
                    pendingLaunchTask = nil
                    model.launchNewWorld(options)
                },
                draw: { options in
                    creating = false
                    pendingLaunchTask?.cancel()
                    pendingLaunchTask = Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 180_000_000)
                        guard !Task.isCancelled else { return }
                        model.openEditor(options)
                    }
                },
                startScenario: { scenario in
                    let customHash = scenario.customHeightsBase64?.count ?? 0
                    let cacheKey = "\(scenario.id)|\(scenario.region.rawValue)|\(scenario.nations.count)|\(customHash)"
                    let cachedPreview = HistoricalThumbnailCache.shared.image(for: cacheKey)
                    creating = false
                    pendingLaunchTask?.cancel()
                    pendingLaunchTask = nil
                    model.launchHistoricalScenario(scenario, preview: cachedPreview)
                },
                drawScenario: { scenario in
                    creating = false
                    pendingLaunchTask?.cancel()
                    pendingLaunchTask = Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 210_000_000)
                        guard !Task.isCancelled else { return }
                        var opts = GameModel.NewWorld()
                        opts.historicalScenario = scenario
                        opts.nations = max(2, min(100, scenario.nations.count))
                        opts.provinces = String(max(opts.nations, scenario.provinceCount))
                        model.openEditor(opts)
                        model.editor?.applyHistoricalScenario(scenario)
                    }
                },
                inputs: model.previewInputs,
                previewRevision: model.previewInputsRevision,
                initialLaunchMode: initialCreateMode,
                onTierChanged: { model.refreshPreviewInputsForActiveTier() }
            )
            .presentationDetents([.medium, .fraction(0.89)], selection: $createDetent).presentationCornerRadius(Theme.Control.cornerSheet).presentationBackground { MemorialPaper() }.presentationDragIndicator(.hidden)
        }
        .sheet(isPresented: $directMapChartOpen) {
            MapChartImportSheet(
                onStartScenario: { scenario in
                    directMapChartOpen = false
                    pendingLaunchTask?.cancel()
                    pendingLaunchTask = nil
                    model.launchHistoricalScenario(scenario, preview: nil)
                },
                onEditScenario: { scenario in
                    directMapChartOpen = false
                    pendingLaunchTask?.cancel()
                    pendingLaunchTask = Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 210_000_000)
                        guard !Task.isCancelled else { return }
                        var opts = GameModel.NewWorld()
                        opts.historicalScenario = scenario
                        opts.nations = max(2, min(100, scenario.nations.count))
                        opts.provinces = String(max(opts.nations, scenario.provinceCount))
                        model.openEditor(opts)
                        model.editor?.applyHistoricalScenario(scenario)
                    }
                },
                onDismiss: { directMapChartOpen = false }
            )
            .presentationDetents([.fraction(0.93), .large])
            .presentationCornerRadius(Theme.Control.cornerSheet)
            .presentationBackground { MemorialPaper() }
            .presentationDragIndicator(.hidden)
            .font(Theme.section)
        }
        .sheet(isPresented: $archive) {
            WorldArchiveSheet(model: model, open: { world in
                model.prepareLaunch(
                    title: world.title,
                    subtitle: "\(world.date) · \(world.nations) 国",
                    seal: "续",
                    badge: "世界卷宗",
                    preview: nil,
                    phase: .generating
                )
                archive = false
                pendingLaunchTask?.cancel()
                pendingLaunchTask = Task { @MainActor in
                    await model.openArchived(world)
                }
            }, onCloudOpened: { archive = false })
            .presentationDetents([.medium, .fraction(0.89)]).presentationCornerRadius(Theme.Control.cornerSheet).presentationBackground { MemorialPaper() }.presentationDragIndicator(.hidden)
        }
        .sheet(isPresented: $settings) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    SheetHeader(title: "设置", subtitle: AppVersion.text, seal: "设")
                    Group2 {
                        DisclosureGroup("战争规则", isExpanded: $warRulesOpen) {
                            WarRuleSettings()
                                .padding(.top, 8)
                        }
                        .font(Theme.section).tint(Theme.seal)
                        .padding(.horizontal, 16).padding(.vertical, 12)
                    }
                    .padding(.horizontal, Theme.Layout.pageInset)
                    MapDisplaySettings(controller: model.controller)
                    SectionLabel("性能与帧率")
                    Group2 {
                        FrameSettings(controller: model.controller)
                    }
                    .padding(.horizontal, Theme.Layout.pageInset)
                    SectionLabel("声音与触感")
                    FeelSettings()
                    SectionLabel("远程计算与云端存档")
                    RemoteSettings(model: model)
                }
                .padding(.bottom, 24)
            }
            .presentationDetents([.medium, .fraction(0.89)]).presentationCornerRadius(Theme.Control.cornerSheet).presentationBackground { MemorialPaper() }.presentationDragIndicator(.hidden)
        }
        .sheet(isPresented: $notes) { ReleaseNotesSheet().presentationDetents([.fraction(0.89)]).presentationCornerRadius(Theme.Control.cornerSheet).presentationBackground { MemorialPaper() }.presentationDragIndicator(.hidden) }
        .sheet(isPresented: $authOpen) {
            AuthPortalSheet(platform: platform, onAuthenticated: {
                hubTab = "profile"
                hubOpen = true
            })
            .presentationDetents([.fraction(0.92)])
            .presentationCornerRadius(Theme.Control.cornerSheet)
            .presentationBackground { MemorialPaper() }
            .presentationDragIndicator(.hidden)
        }
        .sheet(isPresented: $hubOpen) {
            OnlineHubSheet(platform: platform, model: model, initialTab: hubTab, onOpenArchive: {
                pendingLaunchTask?.cancel()
                pendingLaunchTask = Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 240_000_000)
                    guard !Task.isCancelled else { return }
                    archive = true
                }
            })
            .presentationDetents([.fraction(0.92)])
            .presentationCornerRadius(Theme.Control.cornerSheet)
            .presentationBackground { MemorialPaper() }
            .presentationDragIndicator(.hidden)
        }
        .sheet(isPresented: $updateSheetOpen) {
            CloudUpdateSheet(platform: platform)
                .onReceive(platform.$showUpdateSheet.dropFirst()) { shown in
                    if !shown { updateSheetOpen = false }
                }
                .interactiveDismissDisabled(platform.updateInfo?.forceUpdate == true)
                .presentationDetents([.fraction(0.88)])
                .presentationCornerRadius(Theme.Control.cornerSheet)
                .presentationBackground { MemorialPaper() }
                .presentationDragIndicator(.hidden)
        }
        .sheet(isPresented: $hotUpdateSheetOpen) {
            HotUpdateSheet(hotPack: hotPack) {
                await model.applyCloud()
            }
            .presentationDetents([.fraction(0.86)])
            .presentationCornerRadius(Theme.Control.cornerSheet)
            .presentationBackground { MemorialPaper() }
            .presentationDragIndicator(.hidden)
        }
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
    width: Int = 480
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
    width: Int = 520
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

/// 标题页主操作钮（与游戏内 4.3 极简宣纸风 100% 统一：纯净扁平朱砂主钮 / 亮宣细墨次钮，零厚影零杂边）。
struct HeroAction: View {
    let title: String; let detail: String; let symbol: String
    var primary = true
    var body: some View {
        HStack(spacing: 14) {
            InkIcon(glyph: GameActionLabel.glyph(for: symbol) ?? .edict, size: 21, weight: 1.7, filled: false)
                .foregroundStyle(primary ? Theme.paperLight : Theme.seal)
            .frame(width: 40, height: 40)
            .background(primary ? Theme.paperLight.opacity(0.14) : Theme.seal.opacity(0.07), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(Theme.serif(20)).tracking(1.6).foregroundStyle(primary ? Theme.paperLight : Theme.ink)
                Text(detail).font(Theme.caption).foregroundStyle(primary ? Theme.paperLight.opacity(0.84) : Theme.ink2).lineLimit(1)
            }
            Spacer(minLength: 6)
            PhosphorIcon(glyph: .chevronRight, size: 14, weight: .light)
                .foregroundStyle(primary ? Theme.paperLight.opacity(0.85) : Theme.ink2)
        }
        .padding(.horizontal, 16).frame(height: 66)
        .background(primary ? Theme.seal : Theme.paperLight.opacity(0.96), in: RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous)
                .stroke(primary ? Color.clear : Theme.hairline, lineWidth: 0.75)
        )
        .contentShape(RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous))
    }
}

/// 标题页底排四枚极简宣纸功钮（与游戏内 4.3 留白统一，零阴影零多余套边）。
struct TileAction: View {
    let title: String; let symbol: String
    var body: some View {
        VStack(spacing: 6) {
            InkIcon(glyph: GameActionLabel.glyph(for: symbol) ?? .edict, size: 19, weight: 1.6)
                .foregroundStyle(Theme.ink).frame(height: 22)
            Text(title).font(Theme.label).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity).frame(height: 60)
        .background(Theme.paperLight.opacity(0.94), in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous).stroke(Theme.hairline, lineWidth: 0.7))
        .contentShape(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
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

    struct PrefetchedSeed {
        let signature: String
        let seed: String
        let image: UIImage
        let stats: PreviewWorld.ThumbnailStats
        let isExactPolitical: Bool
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
    @State private var previousTerrain: UIImage?
    @State private var terrainSerial: Int = 0
    @State private var terrainStats: PreviewWorld.ThumbnailStats?
    @State private var previewTab: PreviewTab = .nations
    @State private var renderingTerrain = false
    @State private var refiningExact = false
    @State private var immediateRoll = true
    @State private var skipNextRender = false
    @State private var refreshSpin: Double = 0
    @State private var seedCopied = false
    @State private var seedCopySerial = 0
    @State private var selectedPreset: String? = nil
    @State private var seedHistory: [SeedBookEntry] = []
    @State private var prefetchQueue: [PrefetchedSeed] = []
    @State private var prefetchNonce: Int = 0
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

    private var prefetchSignature: String {
        "\(previewRevision)|\(selectedTier.rawValue)|\(options.template)|\(previewTab.rawValue)|\(options.nations)|\(options.provinceCount)"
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
    struct ScalePreset: Identifiable { let id: String; let title: String; let nations: Int; let provinces: Int }
    static let scalePresets: [ScalePreset] = [
        ScalePreset(id: "compact", title: "袖珍 · 6国", nations: 6, provinces: 80),
        ScalePreset(id: "standard", title: "标准 · 12国", nations: 12, provinces: 140),
        ScalePreset(id: "grand", title: "宏大 · 18国", nations: 18, provinces: 200),
        ScalePreset(id: "epic", title: "史诗 · 24国", nations: 24, provinces: 260),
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
                            .foregroundStyle(Theme.seal)
                        Text("接入 MapChart 舆图")
                            .font(Theme.serif(13.5))
                            .foregroundStyle(Theme.ink)
                        Text("· 8 套世界/局部模板 · 去水印矢量化 · 分时代补全")
                            .font(Theme.sans(11))
                            .foregroundStyle(Theme.ink2)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                        Spacer(minLength: 2)
                        InkIcon(glyph: .chevronRight, size: 12, weight: 1.8)
                            .foregroundStyle(Theme.seal)
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 34)
                    .background(Theme.paperLight, in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous)
                            .stroke(Theme.goldRim.opacity(0.65), lineWidth: 0.75)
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
                        switch launchMode {
                        case .standard:
                            standardBuilderContent
                        case .historical:
                            HistoricalAtlasBrowserView(
                                inputs: inputs,
                                onPlayScenario: { sc in startScenario?(sc) },
                                onEditScenario: drawScenario,
                                onTierChanged: {
                                    selectedTier = NativeHost.selectedResolutionTier
                                    onTierChanged?()
                                }
                            )
                        case .workshop:
                            PlayerWorkshopBrowserView(
                                inputs: inputs,
                                onPlayScenario: { sc in startScenario?(sc) },
                                onOpenEditor: { draw?(chosen) },
                                onEditScenario: drawScenario
                            )
                        }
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
                    startScenario?(scenario)
                },
                onEditScenario: drawScenario.map { handler in
                    { scenario in
                        showMapChartImport = false
                        handler(scenario)
                    }
                },
                onDismiss: { showMapChartImport = false }
            )
            .presentationDetents([.fraction(0.93), .large])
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
        .onChange(of: prefetchSignature) { _, _ in
            prefetchQueue.removeAll()
            prefetchNonce &+= 1
        }
        .task(id: "\(launchMode.rawValue)|\(previewRevision)|\(selectedTier.rawValue)|\(seed)|\(options.template)|\(options.provinceCount)|\(previewTab.rawValue)|\(previewTab == .nations ? options.nations : 0)") {
            guard launchMode == .standard else { return }
            if skipNextRender {
                skipNextRender = false
                return
            }
            await drawTerrainProgressive()
        }
        .task(id: "\(launchMode.rawValue)|\(prefetchSignature)|\(prefetchNonce)") {
            guard launchMode == .standard else { return }
            await fillPrefetchQueue()
        }
        .task(id: seedCopySerial) {
            guard seedCopySerial > 0 else { return }
            try? await Task.sleep(nanoseconds: 1_400_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(Motion.fade) { seedCopied = false }
        }
    }

    // MARK: - 顶部三段式宋韵切换器（浅绢轨道 + 亮宣滑块 + 朱砂微印）
    private var modeSwitcher: some View {
        HStack(spacing: 4) {
            ForEach(LaunchMode.allCases) { m in
                let on = launchMode == m
                Button {
                    GameFeel.shared.tap()
                    withAnimation(Motion.panel) { launchMode = m }
                } label: {
                    HStack(spacing: 6) {
                        if on {
                            Text(m.seal)
                                .font(Theme.serif(11))
                                .foregroundStyle(Theme.paperLight)
                                .frame(width: 18, height: 18)
                                .background(Theme.seal, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                        }
                        Text(m.rawValue)
                            .font(Theme.serif(14.5))
                            .tracking(0.8)
                            .foregroundStyle(on ? Theme.ink : Theme.ink2)
                            .lineLimit(1)
                            .minimumScaleFactor(0.84)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 36)
                    .background {
                        if on {
                            RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous)
                                .fill(Theme.paperLight)
                                .overlay(
                                    RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous)
                                        .stroke(Theme.goldRim.opacity(0.60), lineWidth: 0.75)
                                )
                                .matchedGeometryEffect(id: "new-world-mode", in: modePill)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3.5)
        .background(Theme.wash.opacity(0.75), in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous).stroke(Theme.hairline, lineWidth: 0.75))
    }

    // MARK: - 标准架空完整竖屏流
    @ViewBuilder
    private var standardBuilderContent: some View {
        if inputs != nil {
            terrainCard
                .padding(.horizontal, Theme.Layout.pageInset)
        }
        inlineQuickSentenceBar
            .padding(.horizontal, Theme.Layout.pageInset)
        presetRail(inset: Theme.Layout.pageInset)
        standardControlsOnly
    }

    /// v38.6.7 句内轻量速选条：轻点词块即可流畅循环切换山河格局、初始国数与州郡规模。
    private var inlineQuickSentenceBar: some View {
        let tplName = Names.templates.first(where: { $0.id == options.template })?.name ?? options.template
        let nationChoices = [6, 8, 12, 16, 24, 32].filter { $0 <= selectedTier.maxNations }
        let presetProvs = selectedTier.scalePresets.map(\.provinces)
        let provChoices = Array(Set(presetProvs.isEmpty ? [80, 120, 180, 260] : presetProvs))
            .filter { $0 >= options.nations && $0 <= selectedTier.maxProvinces }
            .sorted()

        return HStack(spacing: 5) {
            Text("在").font(Theme.caption).foregroundStyle(Theme.ink2)
            inlineMorphPill(tplName, tint: Theme.seal) {
                let ids = Names.templates.map(\.id)
                let curIdx = ids.firstIndex(of: options.template) ?? 0
                let nextId = ids[(curIdx + 1) % max(1, ids.count)]
                immediateRoll = true
                withAnimation(Motion.tap) {
                    selectedPreset = nil
                    options.template = nextId
                }
            }
            Text("置").font(Theme.caption).foregroundStyle(Theme.ink2)
            inlineMorphPill("\(options.nations)国", tint: Theme.gold, numeric: true) {
                guard !nationChoices.isEmpty else { return }
                let next = nationChoices.first(where: { $0 > options.nations }) ?? nationChoices[0]
                immediateRoll = true
                withAnimation(Motion.tap) {
                    selectedPreset = nil
                    options.nations = next
                    if options.provinceCount < next { options.provinces = String(next) }
                }
            }
            Text("·").font(Theme.caption).foregroundStyle(Theme.ink2)
            inlineMorphPill("\(options.provinceCount)州", tint: Theme.jade, numeric: true) {
                guard !provChoices.isEmpty else { return }
                let next = provChoices.first(where: { $0 > options.provinceCount }) ?? provChoices[0]
                immediateRoll = true
                withAnimation(Motion.tap) {
                    selectedPreset = nil
                    options.provinces = String(next)
                }
            }
            Text("启幕").font(Theme.caption).foregroundStyle(Theme.ink2)
            Spacer(minLength: 0)
            Text("点词切换")
                .font(Theme.sans(10))
                .foregroundStyle(Theme.ink2.opacity(0.7))
        }
        .padding(.horizontal, 11)
        .frame(height: 34)
        .background(Theme.paperLight.opacity(0.92), in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous)
                .strokeBorder(Theme.hairline, lineWidth: 0.7)
        )
    }

    private func inlineMorphPill(_ text: String, tint: Color, numeric: Bool = false, action: @escaping () -> Void) -> some View {
        Button {
            GameFeel.shared.tap()
            action()
        } label: {
            Text(text)
                .font(numeric ? Theme.numeral(11.6) : Theme.serif(12.2))
                .foregroundStyle(tint)
                .contentTransition(numeric ? .numericText() : .opacity)
                .lineLimit(1)
                .padding(.horizontal, 7.5)
                .padding(.vertical, 3)
                .background(tint.opacity(0.095), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .strokeBorder(tint.opacity(0.36), lineWidth: 0.65)
                )
        }
        .buttonStyle(PressStyle())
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
                                SealFace(text: p.seal, size: 28, color: on ? Theme.seal : Theme.gold, filled: on)
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(p.title).font(Theme.serif(15)).foregroundStyle(Theme.ink)
                                        EditorialValueText("\(p.nations)国", size: 12.5, color: on ? Theme.seal : Theme.gold)
                                    }
                                    Text(p.note).font(Theme.caption).foregroundStyle(Theme.ink2).lineLimit(1)
                                }
                            }
                            .padding(.horizontal, 13).padding(.vertical, 10)
                            .background(on ? Theme.seal.opacity(0.07) : Theme.paperLight, in: RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous)
                                    .stroke(on ? Theme.seal.opacity(0.65) : Theme.hairline, lineWidth: on ? 1.15 : 0.75)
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
        // 1. 山河格局（6 套真实地质格局 2 列微缩海图卡）
        VStack(alignment: .leading, spacing: 10) {
            EditorialSectionHeader(title: "山河格局", icon: .views, trailing: "6 套真实地貌")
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
                                        .foregroundStyle(on ? Theme.seal : Theme.ink)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.84)
                                    Spacer(minLength: 0)
                                    if on {
                                        Circle().fill(Theme.seal).frame(width: 6, height: 6)
                                    }
                                }
                                if let tag = art?.tag {
                                    Text(tag)
                                        .font(Theme.caption)
                                        .foregroundStyle(on ? Theme.gold : Theme.seal)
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
                        .background(on ? Theme.seal.opacity(0.065) : Theme.paperLight, in: RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous)
                                .stroke(on ? Theme.seal.opacity(0.68) : Theme.hairline, lineWidth: on ? 1.15 : 0.75)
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
                                .foregroundStyle(on ? Theme.paperLight : Theme.ink)
                                .frame(maxWidth: .infinity).frame(height: 36)
                                .background(on ? Theme.seal : Theme.paperLight, in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous).stroke(on ? Color.clear : Theme.hairline, lineWidth: 0.75))
                        }
                        .buttonStyle(PressStyle())
                    }
                }

                VStack(spacing: 12) {
                    // 地图精度 20K / 60K / 120K
                    VStack(alignment: .leading, spacing: 7) {
                        HStack(spacing: 8) {
                            InkIcon(glyph: .region, size: 15, weight: 1.7).foregroundStyle(Theme.seal).frame(width: Theme.Layout.iconGutter)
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
                                        } else if let def = tier.scalePresets.dropFirst().first, options.provinceCount < tier.scalePresets.first!.provinces {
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
                                            .foregroundStyle(on ? Theme.paperLight : (installed ? Theme.ink : Theme.ink2))
                                        if !installed {
                                            Text("热更").font(Theme.sans(10)).foregroundStyle(Theme.seal)
                                                .padding(.horizontal, 4).padding(.vertical, 1)
                                                .background(Theme.seal.opacity(0.10), in: Capsule())
                                        }
                                    }
                                    .frame(maxWidth: .infinity).frame(height: 32)
                                    .background(on ? Theme.seal : Theme.wash.opacity(0.65), in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous).stroke(on ? Color.clear : Theme.hairline, lineWidth: 0.7))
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
                        InkIcon(glyph: .seedBook, size: 16, weight: 1.7).foregroundStyle(Theme.seal).frame(width: Theme.Layout.iconGutter)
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
                                    .foregroundStyle(Theme.seal)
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
                                    .background(Theme.wash.opacity(0.75), in: Circle())
                            }
                            .buttonStyle(.plain)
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
                                .foregroundStyle(active ? Theme.paperLight : Theme.ink)
                                .frame(maxWidth: .infinity).frame(height: 34)
                                .background(active ? Theme.seal : Theme.wash.opacity(0.65), in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous).stroke(active ? Color.clear : Theme.hairline, lineWidth: 0.7))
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
                            Text(Names.culture[c] ?? c).font(Theme.label).foregroundStyle(on ? Theme.paperLight : Theme.ink)
                                .frame(maxWidth: .infinity).frame(height: 36)
                                .background(on ? Theme.seal : Theme.wash.opacity(0.50), in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous).stroke(on ? Color.clear : Theme.hairline, lineWidth: 0.65))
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

    // MARK: - 底部固定宣纸起势操作坞（自绘微调 + 朱砂开卷建世）
    private var bottomActionDock: some View {
        VStack(spacing: 0) {
            EditorialDivider(inset: 0)
            HStack(spacing: 10) {
                if let draw {
                    Button {
                        GameFeel.shared.tap()
                        draw(chosen)
                    } label: {
                        HStack(spacing: 6) {
                            InkIcon(glyph: .brush, size: 16, weight: 1.7)
                            Text("自绘微调").font(Theme.serif(15.5)).tracking(0.8)
                        }
                        .foregroundStyle(Theme.ink)
                        .frame(height: 48)
                        .padding(.horizontal, 16)
                        .background(Theme.paperLight, in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous).stroke(Theme.line, lineWidth: 0.85))
                    }
                    .buttonStyle(PressStyle())
                }
                Button {
                    GameFeel.shared.scrollOpen()
                    start(chosen)
                } label: {
                    HStack(spacing: 8) {
                        InkIcon(glyph: .views, size: 17, weight: 1.75)
                        Text("开卷建世 · 启幕推演")
                            .font(Theme.serif(16.5))
                            .tracking(1.4)
                    }
                    .foregroundStyle(Theme.paperLight)
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
                    .background(Theme.seal, in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                }
                .buttonStyle(PressStyle())
            }
            .padding(.horizontal, Theme.Layout.pageInset)
            .padding(.top, 10)
            .padding(.bottom, 10)
            .background(Theme.paper.opacity(0.97))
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
                    Color(red: 0.32, green: 0.49, blue: 0.53)
                    if let previousTerrain {
                        Image(uiImage: previousTerrain)
                            .resizable()
                            .interpolation(.high)
                            .scaledToFit()
                            .scaleEffect(inlineZoomScale)
                            .offset(inlinePanOffset)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    if let terrain {
                        Image(uiImage: terrain)
                            .resizable()
                            .interpolation(.high)
                            .scaledToFit()
                            .scaleEffect(inlineZoomScale)
                            .offset(inlinePanOffset)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .id(terrainSerial)
                            .transition(.opacity)
                    }
                    if renderingTerrain && terrain == nil {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.mini).tint(Theme.paperLight)
                            Text("铺宣勘绘山河…").font(Theme.sans(11.5)).foregroundStyle(Theme.paperLight)
                        }
                        .padding(.horizontal, 11).padding(.vertical, 5)
                        .background(Theme.ink.opacity(0.55), in: Capsule())
                    }
                }
                .modifier(OptionalFrameHeightModifier(height: frameHeight, aspect: mapAspect))
                .frame(maxWidth: .infinity)
                .clipped()
                .gesture(
                    MagnificationGesture()
                        .onChanged { val in
                            inlineZoomScale = max(1.0, min(6.0, inlineLastZoomScale * val))
                        }
                        .onEnded { _ in
                            inlineLastZoomScale = inlineZoomScale
                            if inlineZoomScale <= 1.03 {
                                withAnimation(Motion.tap) {
                                    inlineZoomScale = 1.0; inlineLastZoomScale = 1.0
                                    inlinePanOffset = .zero; inlineLastPanOffset = .zero
                                }
                            }
                        }
                )
                .simultaneousGesture(
                    DragGesture()
                        .onChanged { g in
                            guard inlineZoomScale > 1.05 else { return }
                            inlinePanOffset = CGSize(
                                width: inlineLastPanOffset.width + g.translation.width,
                                height: inlineLastPanOffset.height + g.translation.height
                            )
                        }
                        .onEnded { _ in inlineLastPanOffset = inlinePanOffset }
                )
                .overlay(
                    Rectangle()
                        .stroke(Theme.goldRim.opacity(0.45), lineWidth: 0.85)
                        .padding(4)
                        .allowsHitTesting(false)
                )
                .contentShape(Rectangle())
                .onTapGesture(count: 2) {
                    GameFeel.shared.tap()
                    withAnimation(Motion.panel) {
                        if inlineZoomScale > 1.1 {
                            inlineZoomScale = 1.0; inlineLastZoomScale = 1.0
                            inlinePanOffset = .zero; inlineLastPanOffset = .zero
                        } else {
                            inlineZoomScale = 2.6; inlineLastZoomScale = 2.6
                        }
                    }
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
                                .font(Theme.caption).foregroundStyle(Theme.ink)
                            Text(seedCopied ? "· 已复制种子" : "· #\(seed.prefix(6))")
                                .font(Theme.caption).foregroundStyle(seedCopied ? Theme.seal : Theme.ink2).monospacedDigit()
                        }
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Theme.paperLight.opacity(0.93), in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous).stroke(Theme.ink.opacity(0.14), lineWidth: 0.7))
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
                                    .font(Theme.caption)
                                    .foregroundStyle(on ? Theme.paperLight : Theme.ink)
                                    .padding(.horizontal, 9).frame(height: 26)
                                    .background {
                                        if on {
                                            RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous)
                                                .fill(Theme.seal)
                                                .matchedGeometryEffect(id: "preview-tab", in: previewTabPill)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(2.5)
                    .background(Theme.paperLight.opacity(0.95), in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous).stroke(Theme.hairline, lineWidth: 0.7))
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
                                .font(Theme.caption)
                                .foregroundStyle(Theme.ink)
                                .padding(.horizontal, 9).frame(height: 30)
                                .background(Theme.paperLight.opacity(0.94), in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous).stroke(Theme.hairline, lineWidth: 0.7))
                        }
                        .buttonStyle(PressStyle())

                        Button {
                            GameFeel.shared.tap()
                            showFullPreview = true
                        } label: {
                            HStack(spacing: 4) {
                                InkIcon(glyph: .zoomIn, size: 13.5, weight: 1.75)
                                Text("详览").font(Theme.caption)
                            }
                            .foregroundStyle(Theme.ink)
                            .padding(.horizontal, 9).frame(height: 30)
                            .background(Theme.paperLight.opacity(0.92), in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous).stroke(Theme.hairline, lineWidth: 0.7))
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
                                    .foregroundStyle(Theme.seal)
                                    .padding(.horizontal, 8).frame(height: 28)
                                    .background(Theme.paperLight.opacity(0.94), in: Capsule())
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

                // 右下：朱砂印钮「换一方山河」（命中预摇队列时 0ms 瞬切）
                Button {
                    rollNextSeed()
                } label: {
                    HStack(spacing: 5) {
                        InkIcon(glyph: .refresh, size: 13.5, weight: 1.75)
                            .rotationEffect(.degrees(refreshSpin))
                        Text("换一方山河").font(Theme.label)
                    }
                    .foregroundStyle(Theme.paperLight).padding(.horizontal, 13).frame(height: 34)
                    .background(Theme.seal.opacity(renderingTerrain && terrain == nil ? 0.80 : 0.96), in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous).stroke(Theme.paperLight.opacity(0.24), lineWidth: 0.7))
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
                        .foregroundStyle(Theme.seal)
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)
                } else {
                    Text("正在铺宣勘绘山河……").font(Theme.caption).foregroundStyle(Theme.ink2)
                    Spacer(minLength: 0)
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 9)
            .background(Theme.paperLight)
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous).stroke(Theme.hairline, lineWidth: 0.8))
    }

    private func rollNextSeed() {
        GameFeel.shared.tap()
        withAnimation(.snappy(duration: 0.34, extraBounce: 0.10)) {
            refreshSpin += 180
        }
        let sig = prefetchSignature
        if let idx = prefetchQueue.firstIndex(where: { $0.signature == sig }) {
            let ready = prefetchQueue.remove(at: idx)
            options.seed = ""
            skipNextRender = ready.isExactPolitical || previewTab != .nations
            immediateRoll = true
            rolled = ready.seed
            previousTerrain = terrain
            withAnimation(Motion.fade) {
                terrain = ready.image
                terrainSerial &+= 1
                terrainStats = ready.stats
                renderingTerrain = false
            }
            recordSeedHistory(seed: ready.seed, template: options.template, stats: ready.stats)
            prefetchNonce &+= 1
            // 若命中第一阶段预摇但尚未精确分州，则在后台无缝补精
            if !ready.isExactPolitical && previewTab == .nations {
                skipNextRender = false
            }
            return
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

    /// 两阶段渐进渲染：Stage 1 瞬出真实地形/水系（< 80ms 命中缓存几乎 0ms），Stage 2 后台静默补全 1:1 精确国界。
    private func drawTerrainProgressive() async {
        guard let inputs else { return }
        let fast = immediateRoll || terrain == nil
        immediateRoll = false
        if !fast {
            // 滑块/步进器 80ms 智能防抖，连续拨动零浪费算力
            try? await Task.sleep(nanoseconds: 80_000_000)
            guard !Task.isCancelled else { return }
        }
        renderingTerrain = true
        refiningExact = false
        let seed = self.seed
        let template = options.template
        let n = options.nations
        let cities = max(n, min(selectedTier.maxProvinces, options.provinceCount))
        let mode = previewTab.mode

        // Stage 1：瞬出真实地形 + 树状水系（若命中政区缓存则一步到位！）
        let s1 = await Task.detached(priority: .userInitiated) {
            terrainThumbnailStage1(inputs, seed: seed, template: template, previewNations: n, cities: cities, mode: mode, width: 480)
        }.value
        guard !Task.isCancelled else { return }
        if let res = s1 {
            previousTerrain = terrain
            withAnimation(Motion.fade) {
                terrain = res.image
                terrainSerial &+= 1
                terrainStats = res.stats
                renderingTerrain = false
            }
            recordSeedHistory(seed: seed, template: template, stats: res.stats)
            if res.isExactPolitical || mode != .nations {
                return
            }
        } else {
            renderingTerrain = false
            return
        }

        // Stage 2：仅在势力视图未命中政区缓存时，后台计算 1:1 精确州郡与国界并柔和溶入
        refiningExact = true
        let s2 = await Task.detached(priority: .utility) {
            terrainThumbnailStage2(inputs, seed: seed, template: template, previewNations: n, cities: cities, width: 520)
        }.value
        guard !Task.isCancelled else { return }
        refiningExact = false
        if let res2 = s2 {
            previousTerrain = terrain
            withAnimation(Motion.fade) {
                terrain = res2.image
                terrainSerial &+= 1
                terrainStats = res2.stats
            }
        }
    }

    /// 后台预摇下 2 张随机种子预览队列（仅在空闲时低优执行，确保点击「换一方山河」0ms 瞬切）。
    private func fillPrefetchQueue() async {
        guard let inputs else { return }
        let sig = prefetchSignature
        let template = options.template
        let n = options.nations
        let cities = max(n, min(selectedTier.maxProvinces, options.provinceCount))
        let mode = previewTab.mode

        try? await Task.sleep(nanoseconds: 280_000_000)
        guard !Task.isCancelled else { return }

        while !Task.isCancelled {
            let currentCount = prefetchQueue.filter { $0.signature == sig }.count
            guard currentCount < 2 else { break }
            let nextSeed = String(UInt32.random(in: 0...UInt32.max))
            let built = await Task.detached(priority: .background) {
                terrainThumbnailStage1(inputs, seed: nextSeed, template: template, previewNations: n, cities: cities, mode: mode, width: 480)
            }.value
            guard !Task.isCancelled, prefetchSignature == sig else { break }
            if let built {
                prefetchQueue.append(PrefetchedSeed(
                    signature: sig,
                    seed: nextSeed,
                    image: built.image,
                    stats: built.stats,
                    isExactPolitical: built.isExactPolitical
                ))
            } else {
                break
            }
        }
    }

    /// 新中式雅致二选一宣纸选择卡（未选亮宣细墨 / 选中淡朱砂晕底 + 朱砂细框 + 焦点圆印，严遵视觉规范）。
    private func choice(_ id: String, _ title: String, _ glyph: InkGlyph, _ note: String, selection: Binding<String>) -> some View {
        let on = selection.wrappedValue == id
        return Button {
            GameFeel.shared.tap()
            withAnimation(Motion.tap) { selection.wrappedValue = id }
        } label: {
            HStack(spacing: 10) {
                InkIcon(glyph: glyph, size: 18, weight: 1.7, filled: on)
                    .foregroundStyle(on ? Theme.seal : Theme.ink2)
                    .frame(width: 32, height: 32)
                    .background(on ? Theme.seal.opacity(0.11) : Theme.wash.opacity(0.65), in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(Theme.serif(14.8)).foregroundStyle(on ? Theme.seal : Theme.ink).lineLimit(1)
                    Text(note).font(Theme.caption).foregroundStyle(Theme.ink2).lineLimit(1).minimumScaleFactor(0.75)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 11).padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
            .background(on ? Theme.seal.opacity(0.065) : Theme.paperLight, in: RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous)
                    .stroke(on ? Theme.seal.opacity(0.68) : Theme.hairline, lineWidth: on ? 1.15 : 0.75)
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
                    Text("尚未生成预览图").font(Theme.body).foregroundStyle(Theme.paperLight)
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
                                .foregroundStyle(on ? Theme.paperLight : Theme.ink)
                                .padding(.horizontal, 10).frame(height: 28)
                                .background(on ? Theme.seal : Color.clear, in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous))
                        }
                        .buttonStyle(.plain)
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
                    .foregroundStyle(Theme.paperLight)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(Theme.ink.opacity(0.58), in: Capsule())
                    .padding(14)
            }
            .overlay(alignment: .bottomTrailing) {
                HStack(spacing: 6) {
                    Button {
                        GameFeel.shared.tap()
                        withAnimation(Motion.tap) {
                            scale = max(1.0, scale / 1.6); lastScale = scale
                            if scale <= 1.03 { offset = .zero; lastOffset = .zero }
                        }
                    } label: {
                        InkIcon(glyph: .minus, size: 13.5, weight: 1.8)
                            .foregroundStyle(Theme.ink)
                            .frame(width: 36, height: 36)
                            .background(Theme.paperLight.opacity(0.94), in: Circle())
                    }
                    .buttonStyle(PressStyle())

                    Button {
                        GameFeel.shared.tap()
                        withAnimation(Motion.tap) {
                            scale = min(10.0, scale * 1.6); lastScale = scale
                        }
                    } label: {
                        InkIcon(glyph: .plus, size: 13.5, weight: 1.8)
                            .foregroundStyle(Theme.ink)
                            .frame(width: 36, height: 36)
                            .background(Theme.paperLight.opacity(0.94), in: Circle())
                    }
                    .buttonStyle(PressStyle())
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
                    .foregroundStyle(Theme.paperLight)
                    .padding(.horizontal, 12).frame(height: 38)
                    .background(Theme.seal, in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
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
                                .buttonStyle(.plain)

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
        let ridgeStroke = Theme.seal.opacity(active ? 0.94 : 0.78)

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

            GeometryReader { geo in
                let isCompactH = geo.size.height < 580
                let cardMaxW = min(geo.size.width - Theme.Layout.pageInset * 2, 580)

                ZStack {
                    MemorialPaper(rules: false)
                        .ignoresSafeArea()

                    RadialGradient(
                        colors: [
                            Theme.paperLight.opacity(0.76),
                            Theme.paper.opacity(0.65),
                            Theme.ink.opacity(0.16)
                        ],
                        center: .center,
                        startRadius: 24,
                        endRadius: max(geo.size.width, geo.size.height) * 0.78
                    )
                    .ignoresSafeArea()

                    // 底部典雅静态水墨远山剪影（0% 持续 CPU 重绘）
                    VStack(spacing: 0) {
                        Spacer()
                        ZStack(alignment: .bottom) {
                            InkHills(seed: 19)
                                .fill(LinearGradient(colors: [Theme.ink.opacity(0.09), Theme.ink.opacity(0.03), .clear], startPoint: .top, endPoint: .bottom))
                                .frame(height: isCompactH ? 90 : 148)
                            InkHills(seed: 7)
                                .fill(LinearGradient(colors: [Theme.ink.opacity(0.14), Theme.ink.opacity(0.05), Theme.ink.opacity(0.01)], startPoint: .top, endPoint: .bottom))
                                .frame(height: isCompactH ? 60 : 94)
                        }
                    }
                    .ignoresSafeArea()
                    .allowsHitTesting(false)

                    VStack(spacing: 0) {
                        // 顶部返回标题栏（留足灵动岛安全区）
                        HStack {
                            Spacer()
                            if !ShotTour.on {
                                Button {
                                    GameFeel.shared.tap()
                                    onCancel()
                                } label: {
                                    HStack(spacing: 4) {
                                        InkIcon(glyph: .close, size: 11, weight: 1.8).foregroundStyle(Theme.ink2)
                                        Text("返回标题").font(Theme.caption).foregroundStyle(Theme.ink)
                                    }
                                    .padding(.horizontal, 12)
                                    .frame(minHeight: 36)
                                    .background(Theme.paperLight.opacity(0.95), in: Capsule())
                                    .overlay(Capsule().stroke(Theme.hairline, lineWidth: 0.75))
                                }
                                .buttonStyle(PressStyle())
                                .frame(minHeight: 44)
                            }
                        }
                        .padding(.horizontal, Theme.Layout.pageInset)
                        .padding(.top, max(12, geo.safeAreaInsets.top + 8))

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

                                // 2. 真实国界宋韵画框预览（不再糊成 14% 隐形底图！）
                                if let img = backdrop.image {
                                    ZStack(alignment: .bottomLeading) {
                                        Image(uiImage: img)
                                            .resizable()
                                            .interpolation(.high)
                                            .scaledToFill()
                                            .frame(maxWidth: cardMaxW)
                                            .frame(height: isCompactH ? 124 : 184)
                                            .clipped()
                                        LinearGradient(
                                            colors: [.clear, Theme.ink.opacity(0.32)],
                                            startPoint: .center,
                                            endPoint: .bottom
                                        )
                                        .allowsHitTesting(false)
                                        Text(backdrop.badge)
                                            .font(Theme.label)
                                            .foregroundStyle(Theme.paperLight)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 4)
                                            .background(Theme.ink.opacity(0.68), in: Capsule())
                                            .padding(10)
                                    }
                                    .frame(maxWidth: cardMaxW)
                                    .clipShape(RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous)
                                            .stroke(Theme.gold.opacity(0.55), lineWidth: 1.0)
                                            .allowsHitTesting(false)
                                    )
                                    .shadow(color: Theme.ink.opacity(0.12), radius: 8, y: 3)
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
                                                    .foregroundStyle(Theme.paperLight)
                                                    .padding(.horizontal, 7)
                                                    .padding(.vertical, 2)
                                                    .background(Theme.gold, in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip))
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
                                Button {
                                    GameFeel.shared.scrollOpen()
                                    onEnterMap()
                                } label: {
                                    HStack(spacing: 8) {
                                        InkIcon(glyph: .play, size: 14, weight: 2.0).foregroundStyle(Theme.paperLight)
                                        Text(launchStore.autoCountdown > 0 && !launchStore.briefingPinned
                                             ? "启卷展图 · 墨晕入局（\(launchStore.autoCountdown)s）"
                                             : "启卷展图 · 墨晕入局")
                                            .font(Theme.serif(16.5))
                                            .tracking(1.0)
                                            .foregroundStyle(Theme.paperLight)
                                            .monospacedDigit()
                                    }
                                    .frame(maxWidth: cardMaxW)
                                    .frame(height: 48)
                                    .background(Theme.seal, in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous)
                                            .stroke(Theme.goldRim.opacity(0.55), lineWidth: 0.9)
                                            .allowsHitTesting(false)
                                    )
                                    .shadow(color: Theme.seal.opacity(0.28), radius: 8, y: 3)
                                }
                                .buttonStyle(PressStyle())

                                if !launchStore.briefingPinned && launchStore.autoCountdown > 0 {
                                    Button {
                                        GameFeel.shared.tap()
                                        onPinBriefing()
                                    } label: {
                                        Text("细览卷首介绍（暂停自动展卷）")
                                            .font(Theme.caption)
                                            .foregroundStyle(Theme.ink2)
                                            .frame(minHeight: 30)
                                    }
                                    .buttonStyle(.plain)
                                }
                            } else {
                                VStack(spacing: 7) {
                                    HStack(spacing: 8) {
                                        Text(note.isEmpty ? "正在依真实地貌与山川勘舆分州…" : note)
                                            .font(Theme.label)
                                            .foregroundStyle(Theme.ink)
                                            .lineLimit(1)
                                        Spacer()
                                        Text("筹算阶段 \(min(4, max(1, controller.foundingStage + 1)))/4")
                                            .font(Theme.caption)
                                            .foregroundStyle(Theme.seal)
                                            .monospacedDigit()
                                    }
                                    InkBusy(tint: Theme.seal.opacity(0.78), track: Theme.hairline)
                                        .frame(height: 3.5)
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 12)
                                .frame(maxWidth: cardMaxW)
                                .background(Theme.paperLight.opacity(0.94), in: RoundedRectangle(cornerRadius: Theme.Control.cornerCard))
                                .overlay(
                                    RoundedRectangle(cornerRadius: Theme.Control.cornerCard)
                                        .stroke(Theme.line, lineWidth: 0.75)
                                        .allowsHitTesting(false)
                                )
                            }
                        }
                        .padding(.horizontal, Theme.Layout.pageInset)
                        .padding(.top, 6)
                        .padding(.bottom, max(18, geo.safeAreaInsets.bottom + 14))
                    }
                    .frame(width: geo.size.width, height: geo.size.height)
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .clipped()
                .opacity(alpha)
                .animation(.easeOut(duration: 0.32), value: alpha)
            }
            .ignoresSafeArea()
        }
    }
}

// 引擎建世铺卷过场：宣纸暖光水墨晕圈 + 鎏金经纬微环 + 书法朱印「开卷」，零离屏模糊。
struct GeneratingView: View {
    let launchStore: LaunchStore
    @State private var pulse = false
    @State private var spin = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        let note = launchStore.note
        let hasBackdrop = launchStore.backdrop?.image != nil
        ZStack {
            if hasBackdrop {
                Theme.paper.opacity(0.52).ignoresSafeArea()
            } else {
                MemorialPaper(rules: false).ignoresSafeArea()
            }
            VStack(spacing: 18) {
                ZStack {
                    // 宣纸微暖水墨晕环（纯渐变，零离屏开销）
                    ForEach(0..<3, id: \.self) { i in
                        Circle()
                            .stroke(
                                i == 0 ? Theme.seal.opacity(0.38) : SplashView.gold.opacity(0.45),
                                lineWidth: i == 0 ? 1.4 : 1.0
                            )
                            .frame(width: 58, height: 58)
                            .scaleEffect(pulse && !reduceMotion ? 2.35 : 0.72)
                            .opacity(pulse && !reduceMotion ? 0 : 0.82)
                            .animation(
                                reduceMotion ? nil : .easeOut(duration: 2.2).repeatForever(autoreverses: false).delay(Double(i) * 0.72),
                                value: pulse
                            )
                    }
                    // 细金经纬虚线仪环
                    Circle()
                        .stroke(SplashView.gold.opacity(0.55), style: StrokeStyle(lineWidth: 1.0, dash: [4, 5]))
                        .frame(width: 84, height: 84)
                        .rotationEffect(.degrees(spin && !reduceMotion ? 360 : 0))
                        .animation(reduceMotion ? nil : .linear(duration: 18).repeatForever(autoreverses: false), value: spin)
                    SealFace(text: "开卷", size: 48)
                        .shadow(color: Theme.seal.opacity(0.28), radius: 10, y: 4)
                }
                .frame(height: 136)
                VStack(spacing: 6) {
                    Text(note.isEmpty ? "铺宣勘舆，请稍候" : note)
                        .font(Theme.kai(20))
                        .foregroundStyle(Theme.ink)
                    Text("山川海陆、江河州郡与列国邦交依次成形")
                        .font(Theme.kai(13))
                        .foregroundStyle(Theme.ink2)
                }
            }
            .padding(.horizontal, 28)
        }
        .onAppear {
            guard !reduceMotion else { return }
            pulse = true
            spin = true
        }
        .onDisappear {
            pulse = false
            spin = false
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

            // Phase 1 (0% -> 32%): 实时根据 foundingStage (0..3) 与平滑计时推进，让玩家看得见每一步真实计算，绝不假死在 1%
            let stageFloor = Double(min(3, max(0, controller.foundingStage))) * 0.075
            let prepCreep = (1.0 - exp(-elapsed / 1.8)) * 0.24
            let prepProgress = min(0.31, max(0.04, max(stageFloor + 0.05, prepCreep)))
            let prepIndex = min(Self.prepStages.count - 1, max(controller.foundingStage, Int(prepProgress / 0.08)))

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
                    HStack {
                        Spacer()
                        Button {
                            GameFeel.shared.tap()
                            if canSkip {
                                controller.skipReveal()
                            } else {
                                cancel()
                            }
                        } label: {
                            HStack(spacing: 4) {
                                InkIcon(glyph: canSkip ? .play : .close, size: 11, weight: 1.8)
                                    .foregroundStyle(canSkip ? Theme.paperLight : Theme.ink2)
                                Text(canSkip ? "跳过展卷" : "返回标题")
                                    .font(Theme.sans(12, weight: .medium))
                                    .foregroundStyle(canSkip ? Theme.paperLight : Theme.ink)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 12)
                            .frame(height: 34)
                            .background(canSkip ? Theme.seal : Theme.paperLight.opacity(0.95), in: Capsule())
                            .overlay(Capsule().stroke(canSkip ? Theme.goldRim.opacity(0.45) : Theme.hairline, lineWidth: 0.75))
                            .shadow(color: Theme.ink.opacity(0.10), radius: 5, y: 2)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(PressStyle())
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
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
                        EditorialValueText("\(Int((min(1.0, Double(max(0, reveal))) * 100).rounded()))%", size: 13.5, color: Theme.seal)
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
                            InkDotMatrixLoader(gridSize: 7, side: 34, tint: Theme.ink)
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

                    // 双阶段进度条：准备阶段叠加流动活墨提示，展卷阶段 60fps 丝滑朱砂进度
                    if inPrepPhase {
                        VStack(spacing: 5) {
                            ZStack(alignment: .leading) {
                                Capsule().fill(Theme.hairline)
                                Capsule().fill(Theme.seal)
                                    .scaleEffect(x: progress, y: 1, anchor: .leading)
                            }
                            .frame(height: 4)
                            InkBusy(tint: Theme.seal.opacity(0.65), track: Theme.ink.opacity(0.06))
                                .frame(height: 3)
                        }
                    } else {
                        ZStack(alignment: .leading) {
                            Capsule().fill(Theme.hairline)
                            Capsule().fill(Theme.seal)
                                .scaleEffect(x: progress, y: 1, anchor: .leading)
                        }
                        .frame(height: 4)
                    }

                    HStack(spacing: 8) {
                        EditorialValueText("\(Int((progress * 100).rounded()))%", size: 15.5, color: Theme.ink)
                        Text(inPrepPhase ? "勘舆筹算 · 阶段 \(stepIndex + 1)/\(stepTotal)" : "丹青展卷 · 第 \(stepIndex + 1)/\(stepTotal) 笔")
                            .font(Theme.caption)
                            .foregroundStyle(Theme.ink2)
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
                                    .foregroundStyle(Theme.paperLight)
                                    .padding(.horizontal, 12)
                                    .frame(minHeight: 36)
                                    .background(Theme.seal, in: Capsule())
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
                .padding(.horizontal, 18).padding(.vertical, 15)
                .frame(maxWidth: 368, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .fill(Theme.paperLight.opacity(0.97))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .stroke(SplashView.gold.opacity(0.55), lineWidth: 1.1)
                        .allowsHitTesting(false)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12.5, style: .continuous)
                        .stroke(Theme.seal.opacity(0.20), lineWidth: 0.6)
                        .padding(3)
                        .allowsHitTesting(false)
                )
                .shadow(color: Theme.ink.opacity(0.16), radius: 10, y: 4)
                .padding(.horizontal, 16)
                .padding(.bottom, 34)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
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
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Theme.seal.opacity(0.11))
                        .frame(width: 44, height: 44)
                    SealFace(text: meta.seal, size: 36)
                        .id(meta.seal)
                        .transition(.scale(scale: 0.84).combined(with: .opacity))
                }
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
                        .fill(done ? Theme.ink.opacity(0.65) : (active ? Theme.seal : Theme.hairline))
                        .frame(width: active ? 18 : 7, height: 4)
                }
                Spacer(minLength: 0)
                if inPrepPhase {
                    Text("构建地图中")
                        .font(Theme.sans(10.5))
                        .foregroundStyle(Theme.seal)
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
