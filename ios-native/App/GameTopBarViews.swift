import SwiftUI
import CoreText
import UniformTypeIdentifiers
import LieguojiCore

/// Re-evaluate only on placement, selection, layout changes or gesture release.
/// There is no display link, SwiftUI timer or per-frame camera publication.
struct GameMapNotice: ViewModifier {
    let controller: MapController
    let kind: MapNoticePlacement.Kind
    @State private var anchor = CGRect.zero
    @State private var shift = CGSize.zero
    @State private var placedIn: CGSize?
    @State private var serial = 0

    private static let reposition = Notification.Name("Lieguoji.mapNoticeReposition")
    static func refresh(_ controller: MapController) {
        NotificationCenter.default.post(name: reposition, object: controller)
    }

    private struct Request: Equatable {
        let frame: CGRect
        let serial: Int
        let army: Int?
        let fleet: Int?
    }

    func body(content: Content) -> some View {
        content
            .offset(shift)
            // Measure the unshifted parent slot. Measuring the translated child
            // instead would feed its new position back into the next layout.
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { anchor = $0 }
            .onReceive(NotificationCenter.default.publisher(for: Self.reposition)) { note in
                if note.object as? MapController === controller { serial &+= 1 }
            }
            .task(id: Request(frame: anchor, serial: serial, army: controller.selectedArmy, fleet: controller.selectedFleet)) {
                guard !anchor.isEmpty else { return }
                let firstPlacement = (placedIn == nil)
                // 首帧立即落位避免 32ms 后突跳；仅在后续手势拖动/重排时做微延迟等惯性减速。
                if !firstPlacement {
                    try? await Task.sleep(nanoseconds: 32_000_000)
                }
                while !Task.isCancelled && controller.isInteracting {
                    try? await Task.sleep(nanoseconds: 80_000_000)
                }
                guard !Task.isCancelled, let renderer = controller.renderer?() else { return }
                let vp = renderer.lastViewportSize
                let map = CGSize(width: CGFloat(renderer.map.width), height: CGFloat(renderer.map.height))
                let cam = renderer.camera
                let roller = ScrollMountLayout.rollerWidth(
                    chart: SIMD2(Float(map.width), Float(map.height)) * Float(cam.scale),
                    viewport: SIMD2(Float(vp.width), Float(vp.height)))
                let next = MapNoticePlacement.offset(
                    kind: kind, anchor: anchor, viewport: vp, hud: controller.labelHUD,
                    camera: cam, map: map, roller: CGFloat(roller), troops: renderer.scratchProjectedTroops,
                    selected: { index in
                        guard renderer.lastEvaluatedSprites.indices.contains(index) else { return false }
                        let unit = renderer.lastEvaluatedSprites[index].sprite
                        return unit.selected || (unit.army >= 0 && unit.army == controller.selectedArmy)
                    },
                    route: controller.route, previous: shift, positioned: placedIn == vp)
                if placedIn != vp { placedIn = vp }
                if next != shift {
                    if firstPlacement {
                        shift = next
                    } else {
                        withAnimation(GiltMotion.popover) { shift = next }
                    }
                }
                if kind == .dock && controller.labelHUD.dockLift != -next.height {
                    controller.labelHUD.dockLift = -next.height
                    Self.refresh(controller)
                }
            }
            .onDisappear {
                if kind == .dock && controller.labelHUD.dockLift != 0 {
                    controller.labelHUD.dockLift = 0
                    Self.refresh(controller)
                }
            }
    }
}

struct GameTopChrome: View {
    let totalWidth: CGFloat
    @ObservedObject var model: GameModel
    @ObservedObject var controller: MapController
    let landscape: Bool
    let barHeight: CGFloat
    let hudVisible: Bool
    let hiddenByMode: Bool
    let leadSafe: CGFloat
    let trailSafe: CGFloat
    let panel: Panel?
    @Binding var viewsOpen: Bool
    @Binding var cleanMap: Bool
    @Binding var weatherDrawerOpen: Bool
    let marchRetreat: Bool
    @Binding var rtsDefend: Bool
    let show: (Panel) -> Void
    let say: (String) -> Void

    @State private var cloudPickerOpen = false
    @State private var routeSheetOpen = false

    private var hasWeather: Bool { !(model.state?.weatherZones?.isEmpty ?? true) }
    private var hasBanner: Bool {
        controller.marchingArmy != nil || controller.marchingFleet != nil ||
        controller.paintNation != nil || controller.pickPrompt != nil ||
        !controller.groupArmies.isEmpty || (hudVisible && model.hasAnyControlGroup)
    }

    var body: some View {
        let showCloudPopover = cloudPickerOpen && hudVisible && !viewsOpen
        let showMinimizedModal = !showCloudPopover && model.pendingHistoricalModal != nil && model.eventModalMinimized
        let showReconnect = !showCloudPopover && !showMinimizedModal && model.remoteReconnecting
        let showActionBanner = !showCloudPopover && !showMinimizedModal && !showReconnect && hasBanner
        let showWeatherDrawer = !showCloudPopover && !showMinimizedModal && !showReconnect && !showActionBanner && hudVisible && hasWeather && weatherDrawerOpen
        let hasPersistentOverlay = showCloudPopover || showMinimizedModal || showReconnect || showActionBanner || showWeatherDrawer

        VStack(spacing: 6) {
            VStack(spacing: 6) {
                GameTopBar(
                    totalWidth: totalWidth,
                    model: model,
                    controller: controller,
                    landscape: landscape,
                    panel: panel,
                    barHeight: barHeight,
                    // The side panel starts below this row. Only the rows under
                    // it share their width with the panel.
                    trailInset: 12,
                    viewsOpen: $viewsOpen,
                    weatherDrawerOpen: $weatherDrawerOpen,
                    cloudPickerOpen: $cloudPickerOpen,
                    cleanMap: $cleanMap,
                    show: show,
                    say: say
                )
                .offset(y: hudVisible ? 0 : -72)
                .scaleEffect(hudVisible ? 1 : 0.96, anchor: .top)
                .opacity(hudVisible ? 1 : 0)
                .allowsHitTesting(hudVisible)
                .animation(GameView.hudSpring, value: hudVisible)

                // v38.6.3 顶栏防叠罗汉与零悬空药丸：常驻「云服待命」已收编为顶栏状态圆点（点按轻弹 3 态浮层）；
                // 天气警报已收编进日期胶囊微徽标，仅在点开时展开天气条，把 92%+ 干净海面还给玩家！
                if showCloudPopover {
                    HStack {
                        Spacer(minLength: 0)
                        GameCloudStatusPopover(
                            model: model,
                            open: $cloudPickerOpen,
                            routeSheetOpen: $routeSheetOpen,
                            say: say
                        )
                    }
                    .padding(.trailing, trailSafe)
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .scale(scale: 0.96, anchor: .topTrailing)).combined(with: .offset(y: -4)),
                        removal: .opacity.combined(with: .scale(scale: 0.96, anchor: .topTrailing)).combined(with: .offset(y: -4))
                    ))
                } else if showMinimizedModal, let minimized = model.pendingHistoricalModal {
                    MinimizedHistoricalEventBanner(
                        modal: minimized,
                        onRestore: {
                            model.restoreHistoricalEventModal()
                        },
                        onLocate: {
                            if let pIdx = minimized.focusProvince { controller.fly(to: pIdx) }
                        }
                    )
                    .padding(.leading, leadSafe)
                    .padding(.trailing, trailSafe)
                    .transition(.move(edge: .top).combined(with: .opacity))
                } else if showReconnect {
                    GameReconnectBanner(
                        model: model,
                        leadInset: leadSafe,
                        trailInset: trailSafe,
                        say: say
                    )
                    .transition(.move(edge: .top).combined(with: .opacity))
                } else if showActionBanner {
                    GameActionBanners(
                        model: model,
                        controller: controller,
                        barHeight: barHeight,
                        leadInset: 0,
                        trailInset: 0,
                        marchRetreat: marchRetreat,
                        rtsDefend: $rtsDefend,
                        say: say
                    )
                    .modifier(GameMapNotice(controller: controller, kind: .news))
                    .padding(.leading, leadSafe)
                    .padding(.trailing, trailSafe)
                } else if showWeatherDrawer {
                    GameWeatherOverflowBar(
                        model: model,
                        controller: controller,
                        weatherDrawerOpen: $weatherDrawerOpen,
                        say: say
                    )
                    .padding(.leading, leadSafe)
                    .padding(.trailing, trailSafe)
                    .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .onGeometryChange(for: CGFloat.self) { MapHUDLayout.measured($0.size.height) } action: { height in
                controller.labelHUD.top = height
            }

            // Ephemeral herald/express news toasts float beneath persistent chrome without
            // mutating labelHUD.top so northern nation names never blink during war playback.
            if !hasPersistentOverlay {
                let preview = ShotTour.on ? ShotTour.scrollCornerPreview.herald : nil
                if hudVisible, let express = model.expressEventToast, preview == nil, model.pendingHistoricalModal == nil {
                    HistoricalExpressBanner(
                        modal: express,
                        onTapOpen: {
                            GameFeel.shared.tap()
                            model.readExpressEvent(express)
                        },
                        onDismiss: {
                            GameFeel.shared.tap()
                            model.expressEventToast = nil
                        }
                    )
                    .frame(maxWidth: 358)
                    .modifier(GameMapNotice(controller: controller, kind: .news))
                    .id(express.id)
                    .padding(.leading, leadSafe)
                    .padding(.trailing, trailSafe)
                    .transition(.move(edge: .top).combined(with: .opacity))
                } else if hudVisible && model.pendingHistoricalModal == nil && (model.herald != nil || preview != nil) &&
                            panel == nil && !viewsOpen && !model.pageOpen {
                    Group {
                        if let preview, let map = model.map {
                            HeraldBanner(herald: preview, map: map, playVideo: false)
                                .allowsHitTesting(false)
                                .onAppear { ShotTour.scrollCornerPreview.mounted = preview.id }
                        } else {
                            GameHeraldHost(
                                model: model,
                                controller: controller,
                                hudVisible: hudVisible,
                                panelOpen: panel != nil,
                                viewsOpen: viewsOpen,
                                leadInset: 0,
                                trailInset: 0
                            )
                        }
                    }
                    .frame(maxWidth: 358)
                    .id(preview?.id ?? model.herald?.id)
                    .modifier(GameMapNotice(controller: controller, kind: .news))
                    .padding(.leading, leadSafe)
                    .padding(.trailing, trailSafe)
                }
            }
        }
        .animation(cloudPickerOpen ? Motion.popupOpen : Motion.popupClose, value: cloudPickerOpen)
        .animation(Motion.panel, value: weatherDrawerOpen)
        .animation(Motion.panel, value: panel?.id)
        .animation(GameView.hudSpring, value: model.remoteReconnecting)
        .animation(GameView.hudSpring, value: model.remoteOfflineManual)
        .animation(GameView.hudSpring, value: model.remoteAddress != nil)
        .animation(.easeOut(duration: 0.16), value: model.eventModalMinimized)
        .animation(.easeOut(duration: 0.16), value: model.expressEventToast?.id)
        .onChange(of: viewsOpen) { _, isOpen in
            if isOpen && cloudPickerOpen { cloudPickerOpen = false }
        }
        .onChange(of: hudVisible) { _, visible in
            if !visible && cloudPickerOpen { cloudPickerOpen = false }
        }
        .sheet(isPresented: $routeSheetOpen) {
            ComputeRouteSheet(model: model, say: say, onClose: { routeSheetOpen = false })
                .presentationDetents([.medium, .fraction(0.82)])
                .presentationCornerRadius(Theme.Control.cornerSheet)
                .presentationBackground { MemorialPaper() }
                .presentationDragIndicator(.hidden)
                .font(Theme.section)
        }
        .opacity(hiddenByMode ? 0 : 1)
        .allowsHitTesting(!hiddenByMode)
    }
}

/// 严苛零碰撞顶部状态栏：竖屏 38pt 紧凑等高，横屏 36pt 等高。
struct GameTopBar: View {
    let totalWidth: CGFloat
    @ObservedObject var model: GameModel
    @ObservedObject var controller: MapController
    let landscape: Bool
    let panel: Panel?
    let barHeight: CGFloat
    let trailInset: CGFloat
    @Binding var viewsOpen: Bool
    @Binding var weatherDrawerOpen: Bool
    @Binding var cloudPickerOpen: Bool
    @Binding var cleanMap: Bool
    let show: (Panel) -> Void
    let say: (String) -> Void

    private var compactDateText: String {
        model.state?.pureDateText ?? ""
    }

    var body: some View {
        let h = max(GiltTokens.Space.minTouch, barHeight)
        let wars = model.hudClock.warCount
        let cramped = FolioBarLayout.compactDate(width: totalWidth, wars: wars,
                                               count: compactDateText.count, landscape: landscape)
        let toolW = FolioBarLayout.toolWidth(width: totalWidth, landscape: landscape, crowded: wars > 0 || cramped)
        let rtsActive = controller.boxSelecting || !controller.groupArmies.isEmpty

        HStack(spacing: cramped ? 3 : 4) {
            GameTopDateCapsule(
                model: model,
                compactDateText: compactDateText,
                tightLandscape: landscape && cramped,
                tightPortrait: !landscape && cramped,
                landscape: landscape,
                height: h,
                weatherDrawerOpen: $weatherDrawerOpen,
                show: show
            )
            .layoutPriority(1)

            if landscape {
                GameTransportPill(model: model, landscape: true)
                    .padding(.leading, 5)
                    .padding(.trailing, 3)
                    .frame(minHeight: max(h, GiltTokens.Space.minTouch))
                    .background { FolioPaper() }
                    .layoutPriority(2)
            }

            Spacer(minLength: 0)

            HStack(spacing: 0) {
                GameTopToolButton(glyph: viewsOpen ? .close : .views, active: viewsOpen, landscape: landscape, width: toolW, height: h) {
                    let next = !viewsOpen
                    withAnimation(next ? GiltMotion.popoverOpen : GiltMotion.popoverClose) {
                        viewsOpen = next
                        weatherDrawerOpen = false
                        cloudPickerOpen = false
                    }
                }
                GameToolDivider()
                GameTopToolButton(glyph: rtsActive ? .close : .command, active: rtsActive, landscape: landscape, width: toolW, height: h) {
                    cloudPickerOpen = false
                    if rtsActive {
                        controller.boxSelecting = false
                        controller.clearGroupSelection()
                        model.refreshArmies()
                    } else {
                        controller.boxSelecting = true
                        say("即时战略：在地图上拖出方框选择军队")
                    }
                }
                GameToolDivider()
                GameTopToolButton(glyph: .eye, active: false, landscape: landscape, width: toolW, height: h) {
                    withAnimation(GameView.hudSpring) { cleanMap = true; viewsOpen = false; weatherDrawerOpen = false; cloudPickerOpen = false }
                }
                GameToolDivider()
                GameTopToolButton(glyph: .menu, active: panel == .menu, landscape: landscape, width: toolW, height: h) {
                    cloudPickerOpen = false
                    show(.menu)
                }
            }
            .padding(.horizontal, 4)
            .frame(height: h)
            .background { FolioPaper() }
            .fixedSize(horizontal: true, vertical: false)
            .layoutPriority(3)
        }
        .padding(.leading, FolioBarLayout.horizontalInset(width: totalWidth, landscape: landscape))
        .padding(.trailing, max(trailInset, FolioBarLayout.horizontalInset(width: totalWidth, landscape: landscape)))
        .padding(.top, landscape ? 3 : 4)
    }
}

struct GameTopDateCapsule: View {
    /// v16.2.0：取消对单体 GameModel 的 @ObservedObject 全树订阅，改为精准追踪 @Observable HUDClockStore 字段。
    let model: GameModel
    let compactDateText: String
    let tightLandscape: Bool
    let tightPortrait: Bool
    let landscape: Bool
    let height: CGFloat
    var weatherDrawerOpen: Binding<Bool>? = nil
    let show: (Panel) -> Void

    var body: some View {
        let clock = model.hudClock
        let dateShown = clock.dateText.isEmpty ? compactDateText : clock.dateText
        let cramped = tightLandscape || tightPortrait
        HStack(alignment: .center, spacing: cramped ? 3.5 : 6) {
            Button {
                GameFeel.shared.tap()
                show(.chronicle)
            } label: {
                HStack(alignment: .center, spacing: cramped ? 3.5 : 5) {
                    // Apple live status dot (cinnabar glowing dot when running, muted dot when paused).
                    if !cramped {
                        ZStack {
                            if clock.playing {
                                Circle()
                                    .fill(Theme.seal.opacity(0.22))
                                    .frame(width: 12, height: 12)
                            }
                            Circle()
                                .fill(clock.playing ? Theme.seal : Theme.ink2.opacity(0.42))
                                .frame(width: 6.5, height: 6.5)
                        }
                        .accessibilityHidden(true)
                    }
                    Text(dateShown)
                        .font(cramped ? Theme.kai(12) : Theme.kai(13.5))
                        .foregroundStyle(Theme.ink)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .animation(GiltMotion.stepperRoll, value: dateShown)
                        .lineLimit(1)
                        .minimumScaleFactor(0.78)
                        .layoutPriority(1)
                    if !dateShown.isEmpty {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 4) {
                                GameSeasonBadge(month: clock.month, tight: cramped)
                                PhosphorIcon(glyph: .chevronDown, size: 9.5, weight: .light)
                                    .foregroundStyle(Theme.ink2)
                            }.fixedSize()
                            GameSeasonBadge(month: clock.month, tight: true).fixedSize()
                            Color.clear.frame(width: 0, height: 1)
                        }
                    }
                }
                .frame(height: height)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel(Text(dateShown + "，" + WorldSeason.of(month: clock.month).name))
            .accessibilityHint("打开纪事")
            .layoutPriority(2)

            if clock.warCount > 0 {
                Capsule(style: .continuous).fill(Theme.hairline).frame(width: 1, height: 14)
                Button {
                    GameFeel.shared.tap()
                    MilitarySheet.openOn = "wars"
                    show(.military)
                } label: {
                    HStack(spacing: 2.5) {
                        InkIcon(glyph: .war, size: 13, weight: 1.6)
                        Text(String(clock.warCount)).monospacedDigit().font(Theme.kai(13))
                    }
                        .foregroundStyle(Theme.seal)
                        .fixedSize(horizontal: true, vertical: false)
                        .frame(minWidth: GiltTokens.Space.minTouch, minHeight: height)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel(Text("天下正在进行 \(clock.warCount) 场战争"))
                .accessibilityHint("打开战争列表")
                .layoutPriority(3)
                .transition(.scale(scale: 0.86).combined(with: .opacity))
            }
        }
        .padding(.horizontal, cramped ? 9 : 13)
        .frame(height: height)
        .background { FolioPaper() }
        .animation(GiltMotion.cardOpen, value: clock.warCount > 0)
    }
}

/// v38.6.3 顶栏极简云服/本机算力状态圆点（取代旧版悬空「• 云服待命」药丸，把海面完全留给舆图）。
struct GameCloudStatusDot: View {
    let model: GameModel
    let active: Bool
    let height: CGFloat
    let action: () -> Void

    private var dotColor: Color {
        let cloud = model.cloudLink
        if cloud.address != nil {
            if let rtt = cloud.rttMs, rtt >= 320 { return Theme.gold }
            return Theme.jade
        }
        if cloud.reconnecting { return Theme.seal }
        if cloud.offlineManual { return Theme.jade }
        return Theme.gold
    }

    var body: some View {
        Button {
            GameFeel.shared.tap()
            action()
        } label: {
            ZStack {
                Circle()
                    .fill(dotColor.opacity(active ? 0.22 : 0.12))
                    .frame(width: active ? 16 : 13, height: active ? 16 : 13)
                Circle()
                    .fill(dotColor)
                    .frame(width: 6.5, height: 6.5)
            }
            .frame(width: 23, height: height)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel("算力引擎与云服状态")
        .animation(Motion.statusBubble, value: active)
    }
}

/// v38.6.3 状态圆点轻弹三态浮层（一键切本机 0ms / 连最快云服 / 打开完整线路测速面板）。
struct GameCloudStatusPopover: View {
    @ObservedObject var model: GameModel
    @Binding var open: Bool
    @Binding var routeSheetOpen: Bool
    let say: (String) -> Void
    @Namespace private var activeNS

    private var activeId: String {
        if model.cloudLink.address != nil { return "cloud" }
        if model.cloudLink.offlineManual { return "local" }
        return "standby"
    }

    private var statusSummary: String {
        let c = model.cloudLink
        if c.address != nil {
            return c.rttMs.map { "云服在线 · \($0)ms" } ?? "云服在线"
        }
        if c.reconnecting { return "正在续连云服…" }
        if c.offlineManual { return "本机推演 · 0ms" }
        return "云服待命 · 本机 0ms"
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: GiltTokens.Radius.card + 2, style: .continuous)
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Circle()
                    .fill(activeId == "standby" ? Theme.gold : Theme.jade)
                    .frame(width: 6, height: 6)
                Text(statusSummary)
                    .font(Theme.sans(11.5))
                    .foregroundStyle(Theme.ink2)
                    .monospacedDigit()
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 1)

            Capsule(style: .continuous)
                .fill(Theme.hairline.opacity(0.62))
                .frame(height: 0.65)
                .padding(.horizontal, 4)

            optionRow(id: "local", title: "本机原生推演", badge: "0ms", tint: Theme.jade, selected: activeId == "local" || activeId == "standby") {
                model.switchToOfflineLocal()
                say("已切为本机 0ms 原生推演")
                withAnimation(Motion.popupClose) { open = false }
            }
            optionRow(id: "cloud", title: "接入最快云服", badge: model.cloudLink.rttMs.map { "\($0)ms" } ?? "自动", tint: Theme.tealInk, selected: activeId == "cloud") {
                withAnimation(Motion.popupClose) { open = false }
                Task {
                    await model.probeAllRoutes()
                    model.reconnectFastestRoute()
                }
                say("正在测速并接入最快云服专线…")
            }
            optionRow(id: "routes", title: "线路测速与详情…", badge: nil, tint: Theme.ink2, selected: false) {
                withAnimation(Motion.popupClose) { open = false }
                routeSheetOpen = true
                Task { await model.probeAllRoutes() }
            }
        }
        .padding(8)
        .frame(width: 196)
        .glass(shape)
    }

    private func optionRow(id: String, title: String, badge: String?, tint: Color, selected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            GameFeel.shared.tap()
            action()
        } label: {
            HStack(spacing: 7) {
                Circle()
                    .fill(selected ? tint : Theme.ink2.opacity(0.28))
                    .frame(width: 5.5, height: 5.5)
                Text(title)
                    .font(Theme.label)
                    .foregroundStyle(selected ? Theme.ink : Theme.ink2)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if let badge {
                    Text(badge)
                        .font(Theme.numeral(11))
                        .foregroundStyle(selected ? tint : Theme.ink2)
                }
            }
            .padding(.horizontal, 8)
            .frame(minHeight: 44)
            .background {
                if selected {
                    // Concentric inside 20pt popover with 8pt padding (20 - 8 = 12pt).
                    RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous)
                        .fill(tint.opacity(0.10))
                        .overlay(
                            RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous)
                                .strokeBorder(tint.opacity(0.32), lineWidth: 0.65)
                        )
                        .matchedGeometryEffect(id: "cloudSel", in: activeNS)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
    }
}

/// 宋版宣纸三格网游信号强度微标（纯矢量无离屏开销）。
struct OnlineSignalBars: View {
    let bars: Int
    let activeColor: Color

    var body: some View {
        HStack(alignment: .bottom, spacing: 1.8) {
            ForEach(0..<3, id: \.self) { idx in
                let lit = idx < bars
                RoundedRectangle(cornerRadius: 1, style: .continuous)
                    .fill(lit ? activeColor : Theme.ink.opacity(0.18))
                    .frame(width: 2.3, height: CGFloat(4.5 + Double(idx) * 2.8))
            }
        }
        .frame(height: 11, alignment: .bottom)
        .accessibilityHidden(true)
    }
}

/// v16.0.0 钢铁雄心级历史走向一键切换胶囊（仅历史剧本可见，局内随时秒切「亲手抉择 ↔ 史实自动 ↔ 自由演义」）。
struct GameEventControlPill: View {
    @ObservedObject var model: GameModel
    let say: (String) -> Void

    private var label: String {
        switch model.activeEventControl {
        case "decide": return "亲手抉择"
        case "random": return "自由演义"
        default: return "史实自动"
        }
    }

    private var dotColor: Color {
        switch model.activeEventControl {
        case "decide": return Theme.tealInk
        case "random": return Theme.gold
        default: return Theme.ink2
        }
    }

    var body: some View {
        Button {
            GameFeel.shared.tap()
            let next: String = {
                switch model.activeEventControl {
                case "decide": return "historical"
                case "historical": return "random"
                default: return "decide"
                }
            }()
            Task {
                await model.setEventControl(next)
                say(next == "decide" ? "历史事件：亲手抉择（御批模式）" : (next == "historical" ? "历史事件：按史实自动推进" : "历史事件：列国自由演义"))
            }
        } label: {
            HStack(spacing: 4) {
                Circle()
                    .fill(dotColor)
                    .frame(width: 5.5, height: 5.5)
                Text(label)
                    .font(Theme.sans(11))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
            }
            .padding(.horizontal, 8.5)
            .frame(height: 28)
            .background(GiltTokens.Palette.surfaceRaised.opacity(0.95), in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous).strokeBorder(dotColor.opacity(0.42), lineWidth: 0.75))
            .contentShape(Rectangle())
        }
        .buttonStyle(.giltStandard)
    }
}

/// 战局内常驻云服信号与延迟胶囊：
/// - 在线态显示实时 `云服 XXms`，点按打开「云服推流线路与延迟」面板；
/// - 重连态显示 `重连中…`，离线/未连接态显示 `本机 0ms`。
struct GameOnlineSignalPill: View {
    /// v16.2.0：仅订阅 @Observable CloudLinkStore 细粒度字段，彻底免受游戏推演广播影响。
    let model: GameModel
    let say: (String) -> Void
    @State private var routeSheetOpen = false

    private var cloud: CloudLinkStore { model.cloudLink }

    private var signalStrength: (bars: Int, color: Color) {
        guard cloud.address != nil else {
            if cloud.reconnecting { return (1, Theme.seal) }
            if !cloud.offlineManual { return (1, Theme.gold) }
            return (3, Theme.jade)
        }
        guard let rtt = cloud.rttMs else { return (3, Theme.jade) }
        if rtt < 120 { return (3, Theme.jade) }
        if rtt < 320 { return (2, Theme.jade) }
        if rtt < 650 { return (2, Theme.gold) }
        return (1, Theme.gold)
    }

    private var pillLabel: String {
        if cloud.address != nil {
            if cloud.probingRoutes { return "测速…" }
            if let rtt = cloud.rttMs { return "云服 \(rtt)ms" }
            return "云服在线"
        }
        if cloud.reconnecting {
            return "重连中…"
        }
        if !cloud.offlineManual {
            return "云服待命"
        }
        return "本机 0ms"
    }

    var body: some View {
        let connected = cloud.address != nil
        let sig = signalStrength
        Button {
            GameFeel.shared.tap()
            routeSheetOpen = true
            Task { await model.probeAllRoutes() }
        } label: {
            HStack(spacing: 4.5) {
                Circle()
                    .fill(sig.color)
                    .frame(width: 5.5, height: 5.5)
                if connected {
                    OnlineSignalBars(bars: sig.bars, activeColor: sig.color)
                }
                Text(pillLabel)
                    .font(Theme.sans(11))
                    .foregroundStyle(Theme.ink)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.76)
            }
            .padding(.horizontal, 9)
            .frame(height: 28)
            .background(GiltTokens.Palette.surfaceRaised.opacity(0.95), in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous).strokeBorder(sig.color.opacity(0.42), lineWidth: 0.75))
            .contentShape(Rectangle())
        }
        .buttonStyle(.giltStandard)
        .sheet(isPresented: $routeSheetOpen) {
            ComputeRouteSheet(model: model, say: say, onClose: { routeSheetOpen = false })
                .presentationDetents([.medium, .fraction(0.82)])
                .presentationCornerRadius(Theme.Control.cornerSheet)
                .presentationBackground { MemorialPaper() }
                .presentationDragIndicator(.hidden)
                .font(Theme.section)
        }
    }
}

/// 轻量宋韵「算力引擎与推流线路」面板：默认本机 Apple Silicon 0ms 原生演算，支持 1 键无缝切换广州云服/局域网电脑。
struct ComputeRouteSheet: View {
    @ObservedObject var model: GameModel
    let say: (String) -> Void
    let onClose: () -> Void
    @State private var switchingId: String? = nil
    @State private var customHost = NativeHost.savedDirectAddress
    @State private var customBusy = false

    private func rttStyle(_ route: ComputeRouteInfo) -> (text: String, color: Color, bars: Int) {
        guard let ms = route.rttMs else {
            if model.probingRoutes { return ("测速中", Theme.ink2, 0) }
            if route.id == "lan-udp" { return ("未发现电脑端", Theme.ink2, 0) }
            return ("超时", Theme.seal, 0)
        }
        if ms < 85 { return ("\(ms)ms", Theme.jade, 3) }
        if ms < 180 { return ("\(ms)ms", Theme.gold, 2) }
        return ("\(ms)ms", Theme.seal, 1)
    }

    private var statusSubtitle: String {
        if model.remoteAddress != nil {
            let transport = model.remoteTransport.isEmpty ? "九州云服" : model.remoteTransport
            let rttPart = model.remoteRTTMs.map { " · \($0)ms" } ?? ""
            return "当前云端推演：\(transport)\(rttPart) · 断线不丢进度"
        }
        if model.remoteReconnecting {
            return "正在自动续连云端服务器（本机进度已锁定）"
        }
        if !model.remoteOfflineManual {
            return "云端待命中（点下方一键接入最快线路）"
        }
        return "当前：本机单机演算（零延迟离线）"
    }

    var body: some View {
        let cloudRoutes = model.computeRoutes.filter { $0.id != "lan-udp" }
        let lanRoutes = model.computeRoutes.filter { $0.id == "lan-udp" }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                SheetHeader(title: "计算引擎与服务器线路", subtitle: statusSubtitle, seal: "算")

                // v12.0.0 内联清晰错误提示：切线失败时直接在面板内展示精确原因，不再被弹窗遮挡！
                if let err = model.lastRouteSwitchError, !err.isEmpty {
                    HStack(alignment: .top, spacing: 8) {
                        PhosphorIcon(glyph: .warning, size: 15, weight: .fill)
                            .foregroundStyle(Theme.seal)
                            .padding(.top, 1)
                        Text(err)
                            .font(Theme.caption)
                            .foregroundStyle(Theme.seal)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 4)
                        Button {
                            model.lastRouteSwitchError = nil
                        } label: {
                            InkIcon(glyph: .close, size: 11, weight: 1.8)
                                .foregroundStyle(Theme.ink2)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.giltSubtle)
                    }
                    .padding(.horizontal, GiltTokens.Space.cardPadding)
                    .padding(.vertical, 10)
                    .background(Theme.seal.opacity(0.08), in: RoundedRectangle(cornerRadius: GiltTokens.Radius.note, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.note, style: .continuous).strokeBorder(Theme.seal.opacity(0.32), lineWidth: 0.75))
                    .padding(.horizontal, Theme.Layout.pageInset)
                }

                // v10.0.0 本机 Apple Silicon 0ms 推荐卡（置于所有公网线路之上）
                Group2 {
                    HStack(alignment: .center, spacing: 10) {
                        OnlineSignalBars(bars: 3, activeColor: Theme.jade)
                            .frame(width: Theme.Layout.iconGutter, alignment: .center)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text("本机单机原生演算")
                                    .font(Theme.serif(14.5))
                                    .foregroundStyle(model.remoteAddress == nil ? Theme.jade : Theme.ink)
                                PaperTag(text: "0ms 推荐", color: Theme.jade, size: 10)
                            }
                            Text("纯本机零延迟 · 离线可用 · 滑屏与高倍速响应最快")
                                .font(Theme.sans(11.5))
                                .foregroundStyle(Theme.ink2)
                                .lineLimit(2)
                        }
                        Spacer(minLength: 6)
                        if model.remoteAddress == nil {
                            Text("当前引擎")
                                .font(Theme.caption)
                                .foregroundStyle(Theme.jade)
                                .frame(width: 74, height: 34)
                                .background(Theme.jade.opacity(0.10), in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous).strokeBorder(Theme.jade.opacity(0.32), lineWidth: 0.75))
                        } else {
                            Button {
                                GameFeel.shared.tap()
                                model.lastRouteSwitchError = nil
                                model.switchToOfflineLocal()
                                say("已切回本机单机零延迟演算")
                                onClose()
                            } label: {
                                Text("切回本机")
                                    .font(Theme.caption)
                                    .foregroundStyle(Theme.onSemanticFill)
                                    .frame(width: 74, height: 34)
                                    .background(Theme.jade, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                                    .frame(minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(PressStyle())
                        }
                    }
                    .padding(.horizontal, GiltTokens.Space.cardPadding)
                    .padding(.vertical, 12)
                }
                .padding(.horizontal, Theme.Layout.pageInset)

                // 顶部快捷竞速与云服切换指令
                HStack(spacing: 8) {
                    EditorialTactileButton(
                        title: model.probingRoutes ? "正在全线测速…" : "测速并连最快云服专线",
                        icon: .lightning,
                        accent: true,
                        solid: false,
                        compact: false,
                        fullWidth: true,
                        disabled: model.probingRoutes || model.routeSwitchBusy
                    ) {
                        Task {
                            model.lastRouteSwitchError = nil
                            await model.probeAllRoutes()
                            model.reconnectFastestRoute()
                        }
                    }
                }
                .padding(.horizontal, Theme.Layout.pageInset)

                HStack {
                    SectionLabel("九州一区广州云服（\(cloudRoutes.count) 条专线）", inset: false)
                        .monospacedDigit()
                    Spacer()
                    if model.probingRoutes {
                        HStack(spacing: 5) {
                            InkBusy().frame(width: 32)
                            Text("测速中").font(Theme.caption).foregroundStyle(Theme.ink2)
                        }
                    }
                }
                .padding(.horizontal, Theme.Layout.sectionInset)

                Group2 {
                    if cloudRoutes.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            InkBusy(text: "正在探测广州云服 3 条直连专线……")
                        }
                        .padding(14)
                    } else {
                        ForEach(Array(cloudRoutes.enumerated()), id: \.element.id) { idx, route in
                            routeRow(route)
                            if idx < cloudRoutes.count - 1 { Divider2() }
                        }
                    }
                }
                .padding(.horizontal, Theme.Layout.pageInset)

                if !lanRoutes.isEmpty {
                    SectionLabel("局域网电脑端直连（可选）")
                    Group2 {
                        ForEach(Array(lanRoutes.enumerated()), id: \.element.id) { idx, route in
                            routeRow(route)
                            if idx < lanRoutes.count - 1 { Divider2() }
                        }
                    }
                    .padding(.horizontal, Theme.Layout.pageInset)
                }

                SectionLabel("自定义服务器直连")
                Group2 {
                    HStack(spacing: 8) {
                        TextField("", text: $customHost, prompt: Text("IP:8765 或 域名:端口").foregroundColor(Theme.ink2.opacity(0.6)))
                            .paperField()
                            .keyboardType(.asciiCapable)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                        EditorialTactileButton(title: customBusy ? "连接中…" : "直连", solid: true, compact: true, disabled: customBusy || customHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) {
                            customBusy = true
                            model.lastRouteSwitchError = nil
                            Task {
                                let err = await model.connectDirectServer(customHost)
                                customBusy = false
                                if let err {
                                    model.lastRouteSwitchError = err
                                    GameFeel.shared.notify(.error)
                                } else {
                                    say("已接通自定义服务器 \(customHost)")
                                    GameFeel.shared.notify(.success)
                                    onClose()
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }
                .padding(.horizontal, Theme.Layout.pageInset)

                HStack(spacing: 10) {
                    if model.remoteAddress != nil {
                        EditorialTactileButton(title: "暂切离线单机", icon: .computer, compact: true, fullWidth: true) {
                            model.switchToOfflineLocal()
                            say("已暂切本机离线演算，随时可点顶栏重连")
                            onClose()
                        }
                    }
                    EditorialTactileButton(title: "关闭", icon: .close, compact: true, fullWidth: model.remoteAddress == nil) {
                        onClose()
                    }
                }
                .padding(.horizontal, Theme.Layout.pageInset)
            }
            .padding(.bottom, 26)
        }
        .task {
            if model.computeRoutes.isEmpty || model.computeRoutes.allSatisfy({ $0.rttMs == nil }) {
                await model.probeAllRoutes()
            }
        }
    }

    @ViewBuilder
    private func routeRow(_ route: ComputeRouteInfo) -> some View {
        let st = rttStyle(route)
        let isCurrent = route.active && model.remoteAddress != nil
        let isBusy = switchingId == route.id || (model.routeSwitchBusy && switchingId == route.id)
        HStack(alignment: .center, spacing: 10) {
            VStack(spacing: 3) {
                OnlineSignalBars(bars: st.bars, activeColor: st.color)
            }
            .frame(width: Theme.Layout.iconGutter, alignment: .center)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(route.name)
                        .font(Theme.serif(14.5))
                        .foregroundStyle(isCurrent ? Theme.tealInk : Theme.ink)
                        .lineLimit(1)
                    if !route.tag.isEmpty {
                        PaperTag(text: route.tag, color: isCurrent ? Theme.tealInk : Theme.ink2, size: 10)
                    }
                }
                Text(route.id == "lan-udp" && route.rttMs == nil ? "同 Wi-Fi 下运行电脑端服务器时自动发现" : route.address)
                    .font(Theme.sans(11.5))
                    .foregroundStyle(Theme.ink2)
                    .monospacedDigit()
                    .lineLimit(1)
            }

            Spacer(minLength: 6)

            Text(st.text)
                .font(Theme.caption)
                .foregroundStyle(st.color)
                .monospacedDigit()
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .frame(minWidth: 46, alignment: .trailing)

            if isCurrent {
                Text("当前线路")
                    .font(Theme.caption)
                    .foregroundStyle(Theme.jade)
                    .lineLimit(1)
                    .frame(width: 74, height: 34)
                    .background(Theme.jade.opacity(0.10), in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous).strokeBorder(Theme.jade.opacity(0.32), lineWidth: 0.75))
            } else {
                Button {
                    guard switchingId == nil && !model.routeSwitchBusy else { return }
                    GameFeel.shared.tap()
                    switchingId = route.id
                    Task {
                        let ok = await model.switchComputeRoute(route.id)
                        switchingId = nil
                        if ok {
                            say("已切换至「\(route.name)」")
                        }
                    }
                } label: {
                    Text(isBusy ? "连接中…" : "切换此线")
                        .font(Theme.caption)
                        .foregroundStyle((switchingId != nil && !isBusy) ? Theme.ink2 : Theme.onAccent)
                        .lineLimit(1)
                        .frame(width: 74, height: 34)
                        .background(
                            (switchingId != nil && !isBusy) ? Theme.wash : Theme.commandSurface,
                            in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous)
                                .strokeBorder((switchingId != nil && !isBusy) ? Theme.hairline : Color.clear, lineWidth: 0.75)
                        )
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .disabled(switchingId != nil || model.routeSwitchBusy)
            }
        }
        .padding(.horizontal, GiltTokens.Space.cardPadding)
        .padding(.vertical, 11)
    }
}

/// 真·网游非阻塞浮动自动重连横幅（4.3 宋版双线宣纸卡片 + 脉动朱砂印点 + 立即重连 / 离线单机）。
struct GameReconnectBanner: View {
    /// v16.2.0：改用 @Observable CloudLinkStore + HUDClockStore 细粒度订阅，免受全屏广播拖累。
    let model: GameModel
    let leadInset: CGFloat
    let trailInset: CGFloat
    let say: (String) -> Void
    @State private var pulse = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var attemptNumber: Int { max(1, model.cloudLink.reconnectAttempt) }

    var body: some View {
        HStack(spacing: 0) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 10) {
                    statusHeader(multiline: false)
                    Spacer(minLength: 8)
                    actionButtons
                }
                VStack(alignment: .leading, spacing: 8) {
                    statusHeader(multiline: true)
                    HStack {
                        Spacer(minLength: 0)
                        actionButtons
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .frame(maxWidth: 468, alignment: .leading)
            .background(GiltTokens.Palette.surfaceRaised, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.note, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: GiltTokens.Radius.note, style: .continuous)
                    .strokeBorder(Theme.seal.opacity(0.42), lineWidth: 0.9)
            )
            .shadow(color: Theme.shadowLift, radius: 6, y: 2)
            Spacer(minLength: 0)
        }
        .padding(.leading, leadInset)
        .padding(.trailing, trailInset)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1.15).repeatForever(autoreverses: true)) {
                pulse = true
            }
        }
        .onDisappear { pulse = false }
    }

    private func statusHeader(multiline: Bool) -> some View {
        let maxLines: Int? = multiline ? nil : 1
        return HStack(alignment: multiline ? .top : .center, spacing: 9) {
            ZStack {
                Circle()
                    .fill(Theme.seal.opacity(pulse && !reduceMotion ? 0.14 : 0.30))
                    .frame(width: 14, height: 14)
                    .scaleEffect(pulse && !reduceMotion ? 1.38 : 0.88)
                Circle()
                    .fill(Theme.seal)
                    .frame(width: 6.5, height: 6.5)
            }
            .frame(width: 16, height: 16)
            .padding(.top, multiline ? 2 : 0)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text("九州云服重连中 · 第 \(attemptNumber) 次")
                    .font(Theme.serif(13.5))
                    .foregroundStyle(Theme.ink)
                    .monospacedDigit()
                    .lineLimit(maxLines)
                    .fixedSize(horizontal: !multiline, vertical: true)
                Text("已锁定第 \(model.hudClock.day) 日进度不回退 · 可自由浏览地图")
                    .font(Theme.sans(11))
                    .foregroundStyle(Theme.ink2)
                    .monospacedDigit()
                    .lineLimit(maxLines)
                    .fixedSize(horizontal: !multiline, vertical: true)
            }
        }
    }

    private var actionButtons: some View {
        HStack(spacing: 6) {
            Button {
                GameFeel.shared.tap()
                model.reconnectCloudNow()
                say("正在立即多端口重连九州云服…")
            } label: {
                Text("立即重试")
                    .font(Theme.sans(11.5))
                    .foregroundStyle(Theme.onSemanticFill)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Theme.tealInk, in: Capsule())
                    .frame(minWidth: GiltTokens.Space.minTouch, minHeight: GiltTokens.Space.minTouch)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.giltStandard)

            Button {
                GameFeel.shared.tap()
                model.switchToOfflineLocal()
                say("已切回本机演算，恢复网络后可随时连回云服")
            } label: {
                Text("切回本机")
                    .font(Theme.sans(11.5))
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 7)
                    .background(Theme.wash, in: Capsule())
                    .overlay(Capsule().strokeBorder(Theme.hairline, lineWidth: 0.8))
                    .frame(minWidth: GiltTokens.Space.minTouch, minHeight: GiltTokens.Space.minTouch)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.giltSubtle)
        }
        .fixedSize(horizontal: true, vertical: false)
    }
}

struct GameSeasonBadge: View {
    let month: Int
    let tight: Bool
    var body: some View {
        let s = WorldSeason.of(month: month)
        Text(s.name)
            .font(Theme.kai(11.5))
            .foregroundStyle(Theme.ink)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, tight ? 5 : 7).padding(.vertical, 2)
            .background(Theme.wash, in: Capsule(style: .continuous))
            .overlay(Capsule(style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.6))
            .animation(Motion.fade, value: s.rawValue)
    }
}

struct GameToolDivider: View {
    var body: some View {
        Capsule(style: .continuous).fill(Theme.hairline.opacity(0.38)).frame(width: 0.6, height: 13)
    }
}

struct GameTopToolButton: View {
    let glyph: InkGlyph
    let active: Bool
    let landscape: Bool
    let width: CGFloat
    let height: CGFloat
    let action: () -> Void
    var body: some View {
        Button {
            GameFeel.shared.tap()
            action()
        } label: {
            ZStack {
                if active {
                    FolioSelection()
                        .padding(.vertical, 4)
                        .padding(.horizontal, 2)
                        .transition(.scale(scale: 0.72).combined(with: .opacity))
                }
                InkIcon(glyph: glyph, size: landscape ? 16.5 : 17.5, weight: active ? 2.0 : 1.55, filled: active && glyph != .close,
                        accent: active ? Theme.tealInk.opacity(0.24) : nil)
                    .foregroundStyle(active ? Theme.tealInk : Theme.ink)
                    .rotationEffect(.degrees(active && glyph == .close ? 90 : 0))
            }
            .frame(width: width, height: height)
            .animation(GiltMotion.segmentSlide, value: active)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(accessibleName)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private var accessibleName: String {
        switch glyph {
        case .views: return "地图视图"
        case .command: return "框选军队"
        case .eye: return "进入净图"
        case .menu: return "菜单"
        default: return "关闭"
        }
    }
}
