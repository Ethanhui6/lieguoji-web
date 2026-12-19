import SwiftUI
import Observation
import CoreText
import UniformTypeIdentifiers
import LieguojiCore

enum Panel: Identifiable, Equatable {
    /// These management pages share the same native bottom drawer in both orientations.
    var usesDrawer: Bool {
        switch self {
        case .army, .fleet, .military, .nation, .people, .nationWars, .nationTalks, .nations, .diplomacy: return true
        default: return false
        }
    }
    case editor, quick(Int, SIMD2<Double>, canDeploy: Bool), province(Int, focus: ProvinceBattleFocus? = nil), army(Int), fleet(Int), nation(Int), people(Int), nationWars(Int), nationTalks(Int), nations, military, diplomacy, chronicle, menu, statistics, edicts
    var id: String {
        switch self {
        case .editor: return "editor"
        case .quick(let p, _, _): return "q\(p)"
        case .province(let p, let focus): return focus == nil ? "p\(p)" : "battle\(p)"
        case .army(let a): return "a\(a)"
        case .fleet(let f): return "f\(f)"
        case .nation(let n): return "n\(n)"
        case .people(let n): return "people\(n)"
        case .nationWars(let n): return "wars\(n)"
        case .nationTalks(let n): return "talks\(n)"
        case .statistics: return "statistics"
        case .edicts: return "edicts"
        case .nations: return "nations"
        case .military: return "military"
        case .diplomacy: return "diplomacy"
        case .chronicle: return "chronicle"
        case .menu: return "menu"
        }
    }
    /// The name on the back row (返回 …) of the page this panel was opened from.
    var title: String {
        switch self {
        case .editor: return "世界编辑"
        case .quick: return "快捷"
        case .province: return "州郡"
        case .army: return "军团"
        case .fleet: return "舰队"
        case .nation: return "国家"
        case .people: return "人物"
        case .nationWars: return "战争"
        case .nationTalks: return "外交"
        case .statistics: return "排行"
        case .edicts: return "诏令"
        case .nations: return "列国"
        case .military: return "军事"
        case .diplomacy: return "外交"
        case .chronicle: return "纪事"
        case .menu: return "菜单"
        }
    }
    /// The bottom tab this panel belongs to (highlighted while it is open).
    var tab: String? {
        switch self {
        case .nations, .nation, .people, .nationWars, .nationTalks: return "nations"
        case .military, .army, .fleet: return "military"
        case .diplomacy: return "diplomacy"
        case .chronicle: return "chronicle"
        case .statistics: return "statistics"
        default: return nil
        }
    }
}

fileprivate struct GameShotFile: Identifiable {
    let url: URL
    var id: URL { url }
}

struct GamePanelActions {
    let transition: PanelTransition
    let nationEntry: NationEntry
    let open: (Panel) -> Void
    let isCurrent: (Panel) -> Bool
    let back: () -> Void
    let closePage: () -> Void
    let say: (String) -> Void
    let revealArmy: (Int) -> Void
    let locateArmy: (Int) -> Void
    let orderMarch: (Int, Bool) -> Void
    let orderFleet: (Int) -> Void
    let paintNation: (Int) -> Void
    let placeArmy: (Int) -> Void
    let pickProvince: (Int, String, @escaping (Int) -> Void) -> Void
    let lowerSheet: () -> Void
    let provinceDetent: (Int, PresentationDetent?) -> PresentationDetent?
    let requestReplay: (Int?) -> Void
    let enterWallpaper: () -> Void
    let mapShot: () -> Void
}

extension GameModel {
    /// The drawn ship may be part-way through a turn when a sheet opens.
    /// Keep passenger and fleet lookups on the same displayed position.
    func visibleFleetPoint(id: String) -> (Double, Double)? {
        guard let fleet = resolveFleet(id: id, fallback: nil)?.fleet else { return nil }
        if let point = controller.placed?(id), point.0.isFinite, point.1.isFinite { return point }
        guard fleet.x.isFinite, fleet.y.isFinite else { return nil }
        return (Double(fleet.x), Double(fleet.y))
    }

    func locateFleet(id: String) {
        guard let point = visibleFleetPoint(id: id) else { return }
        controller.fly(x: point.0, y: point.1)
    }
}

@MainActor final class PanelReturnWork {
    @TaskLocal private static var closing: PanelReturnWork?
    private weak var controller: MapController?
    private var ambient: DispatchWorkItem?
    private var resume: (() -> Void)?
    private var task: Task<Void, Never>?

    static func capture(_ work: DispatchWorkItem, for controller: MapController) -> PanelReturnWork? {
        guard let closing, closing.controller === controller else { return nil }
        closing.ambient = work
        return closing
    }

    func close(controller: MapController, panelID: String, reducedMotion: Bool,
               clear: () -> Void, resume: @escaping () -> Void) {
        guard task == nil else { return }
        let covered = controller.sheetCoversMap
        self.controller = controller
        Self.$closing.withValue(self) { clear() }
        self.controller = nil
        guard ambient != nil else { resume(); return }
        let delay = PanelOpenPolicy.dismissResumeDelayMs(panelID: panelID, wasCovered: covered,
            cameraDirty: false, reducedMotion: reducedMotion)
        self.resume = resume
        guard delay > 0 else { finish(); return }
        task = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(delay))
            guard !Task.isCancelled else { return }
            self?.finish()
        }
    }

    func finish() {
        guard let completion = resume else { return }
        cancel()
        completion()
    }

    func cancel() {
        task?.cancel()
        task = nil
        if let ambient { DispatchQueue.main.async(execute: ambient) }
        ambient = nil
        resume = nil
    }
}

struct GameView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceBattleMotion
    @ObservedObject var model: GameModel
    @ObservedObject private var controller: MapController
    @State private var panel: Panel?
    @State private var customSideWidth: CGFloat?
    @State private var mapViewportWidth: CGFloat = 0
    /// 同盟图例点开的成员表。
    @State private var legendMenu: PressMenu?
    /// Pages the open sheet came from: one sheet stays up and its pages slide in place (返回 goes back).
    private struct TrailPage {
        let panel: Panel
        let height: PresentationDetent
        let world: UUID
        let epoch: Int
        let unitID: String?
    }
    @State private var trail: [TrailPage] = []
    /// The last page shown, kept while the sheet slides away so it does not go blank.
    @State private var lastPanel: Panel?
    @State private var departingSheet: PanelDeparture?
    /// Going back slides the page in from the leading edge.
    @State private var backward = false
    @State private var pageTransition = PanelTransition()
    @State private var nationEntry = NationEntry()
    @State private var toast: String?
    @State private var toastSerial = 0
    @State private var viewsOpen = false
    /// 壁纸模式: the controls hide and the map drifts; a tap anywhere returns.
    @State private var wallpaper = false
    /// The pending map pick is a retreat (原作防御模式) rather than a march.
    @State private var marchRetreat = false
    @State private var rtsDefend = false
    /// 统一竖屏底部抽屉三档高度（低档 38% 观图 / 半屏 50% / 展开 89% 留足顶栏与灵动岛安全区，绝不贴顶遮挡状态栏）。
    static let lowDetent = PresentationDetent.fraction(0.38)
    static let midDetent = PresentationDetent.fraction(0.52)
    static let highDetent = PresentationDetent.fraction(0.89)
    @State private var sheetDetent: PresentationDetent = GameView.midDetent
    /// The world was paused by a big panel and resumes when it closes.
    @State private var resumePolicy = DrawerResumePolicy()
    @State private var returnWork = PanelReturnWork()
    // A requested presentation may be cancelled before it mounts. Only
    // wait for onDismiss if the native drawer actually entered the tree.
    @State private var nativeSheetMounted = false
    /// 等待竖屏原生 `.sheet` 完全收起后再进入山河回放，彻底消除 UIKit 转场竞态与残余遮罩。
    @State private var pendingReplayID: UUID?
    @Namespace private var tabMarker
    @Environment(\.verticalSizeClass) private var verticalClass
    /// 横屏 on a phone: its own layout (a rail down the left, pages beside the map).
    private var landscape: Bool { verticalClass == .compact }
    @State private var radialWheel: MapQuickPress?
    @AppStorage("quick.radialFirst") private var radialWheelFirst: Bool = true
    /// 入场: the controls settle in a moment after the map is whole.
    @State private var entered = false
    /// 手动「净图」模式：默认 false（HUD 稳定常驻）；仅点击顶栏眼睛钮手动切换净图。
    @State private var cleanMap = false
    /// 模块三双模 HUD 开关（设置 › 界面与净图）：默认 false（常驻 + 右上角净图钮）；开启后静置 6 秒自动淡隐，轻点地图或展开钮丝滑唤出。
    @AppStorage("hud.autoHide") private var hudAutoHide = false
    @State private var idleHidden = false
    @State private var idleSerial = 0
    /// 天时灾丰折叠清单展开态（绝不与日期栏抢占横向宽度）
    @State private var weatherDrawerOpen = false
    static let hudSpring = GiltMotion.sheetSnap
    @State private var shot: GameShotFile?
    @State private var shotTask: Task<Void, Never>?
    @State private var shotID: UUID?

    init(model: GameModel) {
        self.model = model
        _controller = ObservedObject(wrappedValue: model.controller)
    }

    private var chromeIn: Bool { controller.reveal >= 1 && entered }
    private var hudVisible: Bool { chromeIn && !cleanMap && !(hudAutoHide && idleHidden) }
    private var barHeight: CGFloat { landscape ? 38 : Theme.Control.topHeight }
    private var usesBottomSheet: Bool { !landscape || panel?.usesDrawer == true }
    private var sideKey: String? { usesBottomSheet ? nil : panel?.id }
    private var pageShown: Binding<Bool> {
        Binding(get: { panel != nil && usesBottomSheet }, set: { shown in
            guard !shown, usesBottomSheet, panel != nil else { return }
            departingSheet = currentDeparture
            panel = nil
        })
    }

    static func sidePanelWidth(for totalWidth: CGFloat, landscape: Bool, hasPanel: Bool) -> CGFloat {
        guard landscape, hasPanel else { return 0 }
        return PanelGestureIntent.sidebarWidth(viewport: totalWidth, custom: nil)
    }

    private var panelActions: GamePanelActions {
        GamePanelActions(
            transition: pageTransition,
            nationEntry: nationEntry,
            open: { open($0) },
            isCurrent: { panel == $0 },
            back: { back() },
            closePage: { closePage() },
            say: { say($0) },
            revealArmy: revealArmy,
            locateArmy: { locate(army: $0) },
            orderMarch: { army, retreat in
                guard let current = model.resolveArmy(id: controller.selectedArmyId, fallback: army) else {
                    say("军团已变动，请核对去向。")
                    return
                }
                controller.selectedArmyId = current.army.id
                marchRetreat = retreat
                controller.marchingArmy = current.index
                panel = nil
                say(retreat ? "点选撤退的目的地（途中不主动接战）" : "点选地图上的目的地")
            },
            orderFleet: { fleet in
                guard let current = model.resolveFleet(id: controller.selectedFleetId, fallback: fleet) else {
                    say("舰队已变动，请核对去向。")
                    return
                }
                controller.selectedFleetId = current.fleet.id
                controller.marchingFleet = current.index
                panel = nil
                say("点选地图上的目标港口")
            },
            paintNation: { n in
                controller.placingArmy = false
                controller.paintNation = n
                panel = nil
                let name = model.map.flatMap { $0.meta.nations.indices.contains(n) ? $0.meta.nations[n].name : nil } ?? ""
                say("绘制疆域：点选或用一指拖过州郡，划入\(name)；两指移动地图")
            },
            placeArmy: { n in
                controller.marchingArmy = nil
                controller.marchingFleet = nil
                controller.clearGroupSelection()
                controller.placingArmy = true
                controller.paintNation = n
                panel = nil
                controller.placeCount = 3
                say("拖动滑条选数量，点按或一指划过州郡放下军队；两指移动地图")
            },
            pickProvince: { n, prompt, done in
                // 地图点选: the page steps aside, the player taps the map, and the page comes back with the choice.
                controller.pickPrompt = prompt
                controller.onPick = { p in
                    controller.pickPrompt = nil
                    controller.onPick = nil
                    done(p)
                    open(.nation(n))
                }
                panel = nil
            },
            lowerSheet: {
                guard let panel, panel.usesDrawer || !landscape else { return }
                withAnimation(reduceBattleMotion ? nil : Motion.sheetSwap) { sheetDetent = Self.lowDetent }
                syncSheetFocusInsets(for: panel)
            },
            provinceDetent: { province, requested in
                guard case let .province(open, _)? = panel, open == province else { return nil }
                if let requested, !landscape, requested != sheetDetent {
                    withAnimation(reduceBattleMotion ? nil : Motion.sheetSwap) { sheetDetent = requested }
                    // Thaw the map before starting a flight. Restore the camera before growing the drawer.
                    syncSheetFocusInsets(for: panel)
                }
                return sheetDetent
            },
            requestReplay: { requestReplay(atDay: $0) },
            enterWallpaper: {
                panel = nil
                withAnimation(Motion.reveal) { wallpaper = true }
                controller.drifting = true
            },
            mapShot: { mapShot() }
        )
    }

    var body: some View {
        GeometryReader { geo in
            GameRootStage(
                model: model,
                controller: controller,
                size: geo.size,
                safeInsets: geo.safeAreaInsets,
                landscape: landscape,
                barHeight: barHeight,
                chromeIn: chromeIn,
                hudVisible: hudVisible,
                sideKey: sideKey,
                panel: $panel,
                lastTrail: trail.last?.panel,
                backward: backward,
                viewsOpen: $viewsOpen,
                wallpaper: $wallpaper,
                cleanMap: $cleanMap,
                weatherDrawerOpen: $weatherDrawerOpen,
                marchRetreat: $marchRetreat,
                rtsDefend: $rtsDefend,
                legendMenu: $legendMenu,
                radialWheel: $radialWheel,
                toast: $toast,
                toastSerial: toastSerial,
                tabMarker: tabMarker,
                actions: panelActions,
                show: show,
                openAlliance: allianceMenu,
                onExpandCleanMap: exitCleanMap,
                onEntered: { entered = true },
                onTourShow: { p in
                    if case .people = p { sheetDetent = Self.highDetent }
                    if let p { show(p) } else { closePage() }
                },
                customSideWidth: $customSideWidth
            )
            // MapView is a sibling. Hide all chrome, including toasts and the
            // wallpaper exit chip, without removing the live game hierarchy.
            .opacity(shotID == nil ? 1 : 0)
            .allowsHitTesting(shotID == nil)
            .accessibilityHidden(shotID != nil)
            .overlay {
                if let id = shotID {
                    Color.clear.contentShape(Rectangle()).ignoresSafeArea()
                        .onTapGesture { if shotID == id { shotTask?.cancel() } }
                }
            }
            .onChange(of: geo.size.width, initial: true) { _, newWidth in
                mapViewportWidth = newWidth
                if sideKey != nil { syncSheetFocusInsets(for: panel) }
            }
            .onChange(of: customSideWidth) { old, new in
                guard sideKey != nil else { return }
                syncSheetFocusInsets(for: panel)
                let oldWidth = PanelGestureIntent.sidebarWidth(viewport: geo.size.width, custom: old)
                let newWidth = PanelGestureIntent.sidebarWidth(viewport: geo.size.width, custom: new)
                guard newWidth > oldWidth, let panel else { return }
                // Ask MapView once, after release. Its camera test keeps a
                // visible selection stationary and ignores active map drags.
                switch panel {
                case .province(let p, _), .quick(let p, _, _):
                    controller.panAboveSheetIfNeeded(province: p)
                default: break
                }
            }
        }
        .sheet(item: $shot) { ShareSheet(items: [$0.url]) }
        .sheet(isPresented: pageShown, onDismiss: handlePortraitSheetDismiss) {
            if let active = panel ?? lastPanel {
                GamePortraitSheetHost(
                    model: model,
                    controller: controller,
                    active: active,
                    lastTrail: trail.last?.panel,
                    backward: backward,
                    sheetDetent: $sheetDetent,
                    actions: panelActions
                )
                .onAppear { nativeSheetMounted = true }
            }
        }
        .modifier(GameLifecycleModifier(
            model: model,
            controller: controller,
            landscape: landscape,
            panel: $panel,
            viewsOpen: $viewsOpen,
            weatherDrawerOpen: $weatherDrawerOpen,
            sheetDetent: $sheetDetent,
            radialWheel: $radialWheel,
            radialWheelFirst: radialWheelFirst,
            marchRetreat: $marchRetreat,
            rtsDefend: $rtsDefend,
            show: show,
            say: say,
            handlePanelChange: handlePanelChange,
            syncSheetFocusInsets: syncSheetFocusInsets
        ))
        .onChange(of: reduceBattleMotion) { _, reduced in if reduced { returnWork.finish() } }
        .onChange(of: model.worldEpoch) { _, _ in returnWork.finish() }
        .onChange(of: model.playing) { _, playing in if playing { returnWork.finish() } }
        .onDisappear { returnWork.cancel() }
        .task(id: toastSerial) {
            let currentSerial = toastSerial
            guard currentSerial > 0, toast != nil else { return }
            try? await Task.sleep(nanoseconds: 2_400_000_000)
            guard !Task.isCancelled, toastSerial == currentSerial else { return }
            toast = nil
        }
        .onDisappear {
            shotTask?.cancel()
            shotID = nil
            shotTask = nil
            GameFeel.shared.cancelScrollSound()
        }
        .task(id: "\(hudAutoHide)-\(idleSerial)-\(panel != nil)-\(viewsOpen)-\(cleanMap)-\(wallpaper)") {
            guard hudAutoHide, !ShotTour.on, panel == nil, !viewsOpen, !cleanMap, !wallpaper else {
                if idleHidden { withAnimation(reduceBattleMotion ? GiltMotion.fade : Self.hudSpring) { idleHidden = false } }
                return
            }
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            guard !Task.isCancelled, hudAutoHide, panel == nil, !viewsOpen, !cleanMap, !wallpaper else { return }
            withAnimation(reduceBattleMotion ? GiltMotion.fade : Self.hudSpring) { idleHidden = true }
        }
        .modifier(GameSelectionModifier(
            model: model,
            controller: controller,
            panel: $panel,
            viewsOpen: $viewsOpen,
            marchRetreat: $marchRetreat,
            show: show,
            say: say
        ))
    }

    private func handlePanelChange(_ next: Panel?) {
        guard let next else {
            GameFeel.shared.cancelScrollSound()
            if !nativeSheetMounted { finishPanelClose() }
            return
        }
        returnWork.cancel()
        exitCleanMap()
        lastPanel = next
        if !model.pageOpen { model.pageOpen = true }
        syncSheetFocusInsets(for: next)
        if controller.play.pauseOnSheet && model.playing {
            resumePolicy.hold(world: model.worldID, epoch: model.worldEpoch)
            model.pause(saving: false)
        }
    }

    /// Keep the live map and the simulation in the same state throughout
    /// dismissal. Sidebars and cancelled presentations have no native exit.
    private func finishPanelClose() {
        guard panel == nil else { return }
        if model.pageOpen { model.pageOpen = false }
        let panelID: String
        if case .nation? = lastPanel { panelID = "nation" } else { panelID = lastPanel?.id ?? "" }
        let replaying = pendingReplayID != nil || model.replayActive
        returnWork.close(controller: controller, panelID: panelID, reducedMotion: reduceBattleMotion || replaying,
                         clear: clearSheetPresentation) {
            guard panel == nil, !controller.sheetOpen else { return }
            if resumePolicy.consume(world: model.worldID, epoch: model.worldEpoch,
                                    pauseOnSheet: controller.play.pauseOnSheet,
                                    replaying: replaying || model.replayActive || pendingReplayID != nil,
                                    playing: model.playing) { model.play() }
        }
    }

    private func handlePortraitSheetDismiss() {
        nativeSheetMounted = false
        // A rotation or drill-down may already have opened the next page.
        let departure = departingSheet
        departingSheet = nil
        guard panel == nil else {
            if let id = pendingReplayID {
                pendingReplayID = nil
                model.cancelPreparedReplay(id)
            }
            return
        }
        if !trail.isEmpty { trail = [] }
        if sheetDetent != Self.midDetent { sheetDetent = Self.midDetent }
        retireSelection(departure ?? currentDeparture)
        finishPanelClose()
        lastPanel = nil
        if let id = pendingReplayID {
            pendingReplayID = nil
            Task { await model.presentPreparedReplay(id) }
        }
    }

    private func exitCleanMap() {
        idleSerial &+= 1
        if cleanMap || idleHidden {
            withAnimation(reduceBattleMotion ? GiltMotion.fade : Self.hudSpring) { cleanMap = false; idleHidden = false }
        }
    }

    /// 底部主标签模态页（打开时占满高抽屉并立即置 `sheetBottomFraction = 0.89`，触发 Metal 0fps 零发热冻结）。
    private static func isModalFullTab(_ p: Panel) -> Bool {
        switch p {
        case .nations, .military, .diplomacy:
            return false
        case .editor, .edicts, .statistics, .chronicle, .menu:
            return true
        case .quick, .province, .nation, .army, .fleet, .people, .nationWars, .nationTalks:
            return false
        }
    }

    private func clearSheetPresentation() {
        guard controller.sheetOpen || controller.sheetBottomFraction != 0 || controller.sheetTrailingFraction != 0 else { return }
        controller.setSheetPresentation(open: false, bottomFraction: 0, trailingFraction: 0)
    }

    private func syncSheetFocusInsets(for p: Panel?) {
        guard let p else {
            // Rotation and detent notifications can arrive during a drag down.
            guard !nativeSheetMounted, !model.pageOpen else { return }
            clearSheetPresentation()
            return
        }
        if landscape && !p.usesDrawer {
            let fraction = PanelGestureIntent.trailingFraction(viewport: mapViewportWidth, custom: customSideWidth)
            controller.setSheetPresentation(open: true, bottomFraction: 0, trailingFraction: fraction)
        } else {
            let bottom: Double
            if sheetDetent == Self.highDetent {
                bottom = 0.89
            } else if sheetDetent == Self.lowDetent {
                bottom = 0.38
            } else {
                bottom = 0.52
            }
            controller.setSheetPresentation(open: true, bottomFraction: bottom, trailingFraction: 0)
        }
    }

    /// Use the same transaction as the page slide. Interruptions and back-to-back
    /// navigation cannot settle a later page, even if it has the same identifier.
    private func switchPage(to next: Panel, changes: () -> Void) {
        guard panel != nil, !reduceBattleMotion else {
            pageTransition.cancel()
            withAnimation(reduceBattleMotion ? nil : Motion.sheetSwap, changes)
            return
        }
        let ticket = pageTransition.begin(next.id)
        withAnimation(Motion.sheetSwap, completionCriteria: .logicallyComplete) {
            changes()
        } completion: {
            pageTransition.finish(ticket)
        }
    }

    /// Opens a page from inside the sheet: the current page goes on the trail.
    private func open(_ next: Panel) {
        // 部队重排后，下一支部队可能正好占用旧页的下标。保存旧 ID 后才能切换地图选择。
        switch (panel, next) {
        case (.army(let old)?, .army(let i)):
            let current = PanelDeparture.Unit(index: old, id: controller.selectedArmyId)
            guard !current.owns(.init(index: i, id: model.army(i)?.id)) else { return }
        case (.fleet(let old)?, .fleet(let i)):
            let current = PanelDeparture.Unit(index: old, id: controller.selectedFleetId)
            guard !current.owns(.init(index: i, id: model.fleet(i)?.id)) else { return }
        default:
            guard next != panel else { return }
        }
        defer { GameFeel.shared.scrollOpen() }
        backward = false
        switchPage(to: next) {
            if let panel {
                let unitID: String?
                switch panel {
                case .army(let index): unitID = controller.selectedArmyId ?? model.army(index)?.id
                case .fleet(let index): unitID = controller.selectedFleetId ?? model.fleet(index)?.id
                default: unitID = nil
                }
                trail.append(TrailPage(panel: panel, height: sheetDetent, world: model.worldID,
                                       epoch: model.worldEpoch, unitID: unitID))
                if trail.count > 8 { trail.removeFirst() }
            }
            if Self.isModalFullTab(next) { sheetDetent = Self.highDetent }
            panel = next
        }
    }

    /// 同盟图例：列出同盟成员，点成员看其国家页，末项看外交总览。
    private func allianceMenu(_ e: MapViewData.Entry) {
        guard let members = e.members, let map = model.map else { return }
        var items = members.filter { map.meta.nations.indices.contains($0) }.map { n in
            PressMenuItem(title: map.meta.nations[n].name, symbol: "flag") { show(.nation(n)) }
        }
        items.append(PressMenuItem(title: "外交总览", symbol: "globe.asia.australia") { show(.diplomacy) })
        legendMenu = PressMenu(title: e.name, subtitle: "\(members.count) 国 · \(e.count) 州", items: items)
    }

    /// A map pick or a bottom tab starts a fresh docket (no trail); an open sheet slides to it.
    private func show(_ next: Panel) {
        guard next != panel else { return }
        returnWork.cancel()
        if model.pendingHistoricalModal != nil && !model.eventModalMinimized {
            model.minimizeHistoricalEventModal(focusProvince: nil)
        }
        defer { GameFeel.shared.scrollOpen() }
        backward = false
        let wantHigh: Bool = {
            if Self.isModalFullTab(next) { return true }
            if case .nation = next, NationSheet.tourTab != nil { return true }
            if case .province = next, ShotTour.on, ProvinceSheet.tourBattle != nil { return true }
            if case .menu = next, MenuSheet.tourWarRules { return true }
            if case .people = next, ShotTour.on { return true }
            return false
        }()
        if panel == nil {
            trail = []
            let initial = wantHigh ? Self.highDetent : Self.midDetent
            sheetDetent = initial
            let sidebar = landscape && !next.usesDrawer
            // Before SwiftUI creates the first page, yield the map's frame
            // budget. The normal onChange call is idempotent for these insets.
            if sidebar {
                syncSheetFocusInsets(for: next)
            } else {
                controller.setSheetPresentation(open: true, bottomFraction: wantHigh ? 0.89 : 0.52, trailingFraction: 0)
            }
            if sidebar && !reduceBattleMotion {
                let ticket = pageTransition.begin(next.id)
                withAnimation(Motion.panel, completionCriteria: .logicallyComplete) {
                    panel = next
                } completion: {
                    pageTransition.finish(ticket)
                }
            } else {
                pageTransition.cancel()
                panel = next
            }
            return
        }
        switchPage(to: next) {
            trail = []
            if wantHigh { sheetDetent = Self.highDetent }
            else if next.usesDrawer || sheetDetent == Self.lowDetent { sheetDetent = Self.midDetent }
            panel = next
        }
    }

    private func back() {
        guard let last = trail.last else { return }
        guard last.world == model.worldID, last.epoch == model.worldEpoch else {
            trail = []
            say("世界已切换，请重新选择。")
            return
        }
        // Switching between a ship and its passenger clears the other selection.
        // A later Back must resolve the old ID again, even after a roster shuffle.
        let destination: Panel
        switch last.panel {
        case .army:
            guard let id = last.unitID, let live = model.resolveArmy(id: id, fallback: nil) else {
                trail.removeLast()
                say("原军团已不在编。")
                return
            }
            controller.selectedArmyId = id
            controller.selectedArmy = live.index
            destination = .army(live.index)
        case .fleet:
            guard let id = last.unitID, let live = model.resolveFleet(id: id, fallback: nil) else {
                trail.removeLast()
                say("原舰队已不在编。")
                return
            }
            controller.selectedFleetId = id
            controller.selectedFleet = live.index
            destination = .fleet(live.index)
        default: destination = last.panel
        }
        backward = true
        switchPage(to: destination) {
            trail.removeLast()
            sheetDetent = last.height
            panel = destination
        }
        switch destination {
        case .army(let index): locate(army: index)
        case .fleet: if let id = last.unitID { model.locateFleet(id: id) }
        default: break
        }
    }

    /// 共用军务总览和各详情页的选军入口。先把旧页和旧军团 ID 入栈。
    private func revealArmy(_ index: Int) {
        guard let live = model.resolveArmy(id: nil, fallback: index) else {
            say("这支军团已不在编。")
            return
        }
        open(.army(live.index))
        controller.selectedArmyId = live.army.id
        controller.selectedArmy = live.index
        locate(army: live.index)
    }

    /// The camera to where the army is drawn now.
    private func locate(army: Int) {
        guard let map = model.map, let a = model.resolveArmy(id: controller.selectedArmyId, fallback: army)?.army else { return }
        let carrier = model.state.flatMap { PassageManifest($0).carrier(for: a.id) }
        let drawn = carrier.flatMap { model.visibleFleetPoint(id: $0) } ?? controller.placed?(a.id)
        let x = drawn?.0 ?? Double(a.x)
        let y = drawn?.1 ?? Double(a.y)
        guard x.isFinite && y.isFinite else { return }
        let cx = min(Double(max(1, map.width)), max(0, x))
        let cy = min(Double(max(1, map.height)), max(0, y))
        controller.fly(x: cx, y: cy)
    }

    private func say(_ text: String) {
        toastSerial &+= 1
        toast = text
    }

    /// 统一进入山河回放：竖屏有原生 sheet 时挂起待 onDismiss 彻底完成后再开回放；横屏或无 sheet 时直接进入。
    private func requestReplay(atDay targetDay: Int?) {
        // closePage clears selection. Save the live view and pre-sheet pause intent first.
        let shouldResume = model.playing || resumePolicy.owns(world: model.worldID, epoch: model.worldEpoch)
        guard let id = model.prepareReplay(atDay: targetDay, resume: shouldResume) else { return }
        resumePolicy.clear()
        marchRetreat = false
        if usesBottomSheet && panel != nil {
            pendingReplayID = id
            closePage()
        } else {
            closePage()
            Task { await model.presentPreparedReplay(id) }
        }
    }

    /// 导出地图截图: the controls step aside for a moment, the screen is drawn to an image and shared.
    private func mapShot() {
        closePage()
        let id = UUID(), world = model.worldID, epoch = model.worldEpoch
        shotTask?.cancel()
        withAnimation(Motion.fade) { shotID = id }
        shotTask = Task { @MainActor in
            defer {
                if shotID == id {
                    withAnimation(Motion.fade) { shotID = nil }
                }
            }
            // Leave the existing control fade intact. The subsequent frame
            // confirmation prevents exporting an old surface after a busy zoom.
            try? await Task.sleep(nanoseconds: 600_000_000)
            guard !Task.isCancelled, shotID == id, panel == nil, !model.replayActive,
                  world == model.worldID, epoch == model.worldEpoch else { return }
            guard let renderer = controller.renderer?(),
                  let window = await renderer.currentCaptureWindow(id: id) else {
                if !Task.isCancelled, shotID == id, world == model.worldID, epoch == model.worldEpoch {
                    say("地图仍在刷新，请稍后再试。")
                }
                return
            }
            guard !Task.isCancelled, shotID == id, world == model.worldID, epoch == model.worldEpoch,
                  controller.renderer?() === renderer, panel == nil, !model.replayActive,
                  window.rootViewController?.presentedViewController == nil else { return }
            var drawn = false
            let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
                drawn = window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
            }
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("列国纪地图.png")
            guard drawn, let data = image.pngData(), (try? data.write(to: file, options: .atomic)) != nil else {
                say("未能保存这张地图，请重试。")
                return
            }
            shot = GameShotFile(url: file)
        }
    }

    private var currentDeparture: PanelDeparture {
        PanelDeparture(world: model.worldID, epoch: model.worldEpoch,
                       province: controller.selectedProvince,
                       army: .init(index: controller.selectedArmy, id: controller.selectedArmyId),
                       fleet: .init(index: controller.selectedFleet, id: controller.selectedFleetId))
    }

    private func retireSelection(_ departure: PanelDeparture) {
        let clear = departure.cleanup(current: currentDeparture,
                                      marching: controller.marchingArmy != nil,
                                      sailing: controller.marchingFleet != nil)
        if clear.province { controller.selectedProvince = nil }
        if clear.fleet {
            if controller.selectedFleet != nil { controller.selectedFleet = nil }
            if controller.selectedFleetId != nil { controller.selectedFleetId = nil }
        }
        if clear.army {
            if controller.selectedArmy != nil { controller.selectedArmy = nil }
            if controller.selectedArmyId != nil { controller.selectedArmyId = nil }
        }
    }

    private func closePage() {
        GameFeel.shared.cancelScrollSound()
        guard panel != nil || departingSheet == nil else { return }
        let waitsForDismissal = panel != nil && usesBottomSheet
        let departure = currentDeparture
        if waitsForDismissal { departingSheet = departure }
        withAnimation(reduceBattleMotion ? nil : Motion.panel) { panel = nil }
        // A native sheet keeps lastPanel alive during the slide. Clearing
        // its unit ID or back trail here would reconstruct the outgoing page.
        guard !waitsForDismissal else { return }
        if !trail.isEmpty { trail = [] }
        retireSelection(departure)
    }
}

// MARK: - Modular HUD Stage (each concrete struct keeps SwiftUI AttributeGraph stack frames shallow)

private struct GameRootStage: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject var model: GameModel
    @ObservedObject var controller: MapController
    let size: CGSize
    let safeInsets: EdgeInsets
    let landscape: Bool
    let barHeight: CGFloat
    let chromeIn: Bool
    let hudVisible: Bool
    let sideKey: String?
    @Binding var panel: Panel?
    let lastTrail: Panel?
    let backward: Bool
    @Binding var viewsOpen: Bool
    @Binding var wallpaper: Bool
    @Binding var cleanMap: Bool
    @Binding var weatherDrawerOpen: Bool
    @Binding var marchRetreat: Bool
    @Binding var rtsDefend: Bool
    @Binding var legendMenu: PressMenu?
    @Binding var radialWheel: MapQuickPress?
    @Binding var toast: String?
    let toastSerial: Int
    let tabMarker: Namespace.ID
    let actions: GamePanelActions
    let show: (Panel) -> Void
    let openAlliance: (MapViewData.Entry) -> Void
    let onExpandCleanMap: () -> Void
    let onEntered: () -> Void
    let onTourShow: (Panel?) -> Void

    @Binding var customSideWidth: CGFloat?

    private var panelW: CGFloat {
        guard landscape, panel?.usesDrawer == false else { return 0 }
        return PanelGestureIntent.sidebarWidth(viewport: size.width, custom: customSideWidth)
    }
    private var trailSafe: CGFloat { panelW > 0 ? (panelW + 20) : 12 }
    private var leadSafe: CGFloat { landscape ? 62 : 12 }
    private var hiddenByMode: Bool { wallpaper || model.replayActive }
    private var mapInsets: MapHUDLayout.Insets {
        .init(top: safeInsets.top, bottom: safeInsets.bottom, leading: safeInsets.leading,
              trailing: safeInsets.trailing, sidebar: panelW > 0 ? trailSafe : 0, rail: landscape)
    }

    var body: some View {
        GameHudCanvas(
            model: model,
            controller: controller,
            size: size,
            landscape: landscape,
            barHeight: barHeight,
            chromeIn: chromeIn,
            hudVisible: hudVisible,
            leadSafe: leadSafe,
            trailSafe: trailSafe,
            hiddenByMode: hiddenByMode,
            panel: panel,
            viewsOpen: $viewsOpen,
            wallpaper: $wallpaper,
            cleanMap: $cleanMap,
            weatherDrawerOpen: $weatherDrawerOpen,
            marchRetreat: $marchRetreat,
            rtsDefend: $rtsDefend,
            legendMenu: $legendMenu,
            tabMarker: tabMarker,
            show: show,
            say: actions.say,
            openAlliance: openAlliance,
            onExpandCleanMap: onExpandCleanMap,
            onEntered: onEntered,
            onTourShow: onTourShow
        )
        .onChange(of: mapInsets, initial: true) { _, insets in
            controller.labelHUD.insets = insets
            GameMapNotice.refresh(controller)
        }
        .overlay(alignment: .trailing) {
            GameSidePanelOverlay(
                model: model,
                controller: controller,
                landscape: landscape,
                barHeight: barHeight,
                totalWidth: size.width,
                panel: panel,
                panelWidth: panelW,
                customWidth: $customSideWidth,
                lastTrail: lastTrail,
                backward: backward,
                actions: actions
            )
            .animation(reduceMotion ? GiltMotion.fade : Motion.panel, value: sideKey != nil)
        }
        .overlay {
            if let rw = radialWheel, rw.worldID == model.worldID, !model.replayActive {
                MapRadialQuickOverlay(
                    model: model,
                    controller: controller,
                    press: rw,
                    canvasSize: size,
                    actions: actions,
                    show: show,
                    onDismiss: { if radialWheel?.id == rw.id { radialWheel = nil } }
                )
                .id(rw.id)
            }
        }
        .onChange(of: model.worldID) { _, _ in radialWheel = nil }
        .onChange(of: model.replayActive) { _, active in if active { radialWheel = nil } }
        .overlay(alignment: .bottom) {
            GameToastOverlay(
                controller: controller,
                toast: radialWheel == nil ? toast : nil,
                toastSerial: toastSerial,
                landscape: landscape,
                hasPanel: panel != nil,
                hasMicroDock: panel == nil && !model.replayActive && (controller.selectedArmy != nil || controller.selectedFleet != nil),
                panelWidth: panelW,
                onDismiss: { toast = nil }
            )
            .animation(reduceMotion ? GiltMotion.fade : GiltMotion.toastExpand, value: toastSerial)
            .animation(reduceMotion ? GiltMotion.fade : GiltMotion.toastCollapse, value: toast == nil)
        }
    }
}

private struct GameHudCanvas: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject var model: GameModel
    @ObservedObject var controller: MapController
    let size: CGSize
    let landscape: Bool
    let barHeight: CGFloat
    let chromeIn: Bool
    let hudVisible: Bool
    let leadSafe: CGFloat
    let trailSafe: CGFloat
    let hiddenByMode: Bool
    let panel: Panel?
    @Binding var viewsOpen: Bool
    @Binding var wallpaper: Bool
    @Binding var cleanMap: Bool
    @Binding var weatherDrawerOpen: Bool
    @Binding var marchRetreat: Bool
    @Binding var rtsDefend: Bool
    @Binding var legendMenu: PressMenu?
    let tabMarker: Namespace.ID
    let show: (Panel) -> Void
    let say: (String) -> Void
    let openAlliance: (MapViewData.Entry) -> Void
    let onExpandCleanMap: () -> Void
    let onEntered: () -> Void
    let onTourShow: (Panel?) -> Void

    private var labelMode: MapHUDLayout.Mode {
        if hiddenByMode || !chromeIn { return .hidden }
        return hudVisible ? .visible : .expandOnly
    }

    var body: some View {
        Color.clear
            .statusBarHidden()
            .onChange(of: labelMode, initial: true) { _, mode in
                controller.labelHUD.mode = mode
            }
            .task {
                guard ShotTour.on else { return }
                await ShotTour.play(model, show: onTourShow, views: { viewsOpen = $0 })
            }
            .overlay(alignment: .top) {
                GameTopChrome(
                    totalWidth: size.width,
                    model: model,
                    controller: controller,
                    landscape: landscape,
                    barHeight: barHeight,
                    hudVisible: hudVisible,
                    hiddenByMode: hiddenByMode,
                    leadSafe: leadSafe,
                    trailSafe: trailSafe,
                    panel: panel,
                    viewsOpen: $viewsOpen,
                    cleanMap: $cleanMap,
                    weatherDrawerOpen: $weatherDrawerOpen,
                    marchRetreat: marchRetreat,
                    rtsDefend: $rtsDefend,
                    show: show,
                    say: say
                )
            }
            .overlay {
                // v14.0.0：钢铁雄心级历史重大抉择弹窗（支持「暂隐看战区」真正收起遮罩并解冻地图镜头自由勘察）
                if let modal = model.pendingHistoricalModal, !model.eventModalMinimized {
                    HistoricalEventModalOverlay(
                        modal: modal,
                        route: model.activeHistoricalRoute,
                        eventControl: model.activeEventControl,
                        retryGeneration: model.eventRetryGeneration,
                        onChoose: { idx in
                            Task { await model.resolveHistoricalEvent(choiceIndex: idx) }
                        },
                        onLocate: { pIdx in
                            model.minimizeHistoricalEventModal(focusProvince: pIdx)
                        },
                        onMinimize: { pIdx in
                            model.minimizeHistoricalEventModal(focusProvince: pIdx)
                        },
                        onSwitchEventControl: { nextMode in
                            Task { await model.setEventControl(nextMode) }
                        }
                    )
                    .transition(.asymmetric(insertion: .identity, removal: .opacity.animation(.easeOut(duration: 0.14))))
                    .zIndex(130)
                }
            }
            .overlay(alignment: .trailing) {
                if chromeIn && hudVisible && !hiddenByMode && panel == nil && !viewsOpen && !wallpaper {
                    MapLensTools(lens: controller.lens, controller: controller)
                        .padding(.trailing, trailSafe + 10)
                }
            }
            .overlay(alignment: .topTrailing) {
                GameCleanMapChip(
                    visible: chromeIn && !hudVisible && !hiddenByMode,
                    landscape: landscape,
                    onExpand: onExpandCleanMap
                )
            }
            .overlay(alignment: .bottom) {
                GameBottomChrome(
                    model: model,
                    controller: controller,
                    landscape: landscape,
                    panel: panel,
                    hudVisible: hudVisible,
                    hiddenByMode: hiddenByMode,
                    totalWidth: size.width,
                    leadSafe: leadSafe,
                    trailSafe: trailSafe,
                    marchRetreat: $marchRetreat,
                    tabMarker: tabMarker,
                    show: show,
                    say: say,
                    onEntered: onEntered
                )
                .onGeometryChange(for: CGFloat.self) { MapHUDLayout.measured($0.size.height) } action: { height in
                    controller.labelHUD.bottom = height
                    GameMapNotice.refresh(controller)
                }
            }
            .overlay(alignment: .leading) {
                if landscape {
                    GameLandscapeRail(
                        activeTab: panel?.tab,
                        hudVisible: hudVisible,
                        hiddenByMode: hiddenByMode,
                        leadSafe: leadSafe,
                        show: show
                    )
                }
            }
            .overlay {
                if wallpaper {
                    GameWallpaperOverlay {
                        withAnimation(Motion.reveal) { wallpaper = false }
                        controller.drifting = false
                    }
                }
            }
            .overlay(alignment: .topLeading) {
                if hudVisible && !hiddenByMode {
                    DossierDockWorkspace(store: model.dossierDock) { tab in
                        if tab.kind == .nation, let idx = Int(tab.entityId) {
                            show(.nation(idx))
                        } else if tab.kind == .province, let idx = Int(tab.entityId) {
                            show(.province(idx))
                        }
                    }
                    .padding(.leading, landscape ? 62 : 10)
                    .padding(.top, barHeight + 18)
                }
            }
            .overlay(alignment: .bottomLeading) {
                GameLegendOverlay(
                    model: model,
                    landscape: landscape,
                    leadSafe: leadSafe,
                    hudVisible: hudVisible,
                    hiddenByMode: hiddenByMode,
                    openAlliance: openAlliance
                )
            }
            .pressMenuHost($legendMenu)
            .overlay {
                GameViewSwitcherOverlay(
                    model: model,
                    controller: controller,
                    viewsOpen: $viewsOpen,
                    landscape: landscape,
                    barHeight: barHeight,
                    trailSafe: trailSafe,
                    hideSwitcher: hiddenByMode || !hudVisible
                )
            }
            .opacity(controller.reveal >= 1 ? 1 : 0)
            .animation(reduceMotion ? GiltMotion.fade : Motion.panel, value: controller.reveal >= 1)
    }
}

private struct GameWallpaperOverlay: View {
    let onDismiss: () -> Void
    var body: some View {
        Color.clear.contentShape(Rectangle()).ignoresSafeArea()
            .onTapGesture { onDismiss() }
            .overlay(alignment: .bottom) {
                Text("轻点返回")
                    .font(Theme.label)
                    .foregroundStyle(Theme.onAccent.opacity(0.92))
                    .padding(.horizontal, 14).padding(.vertical, 6)
                    .background(GiltTokens.Palette.mapScrim.opacity(0.68), in: Capsule())
                    .overlay(Capsule().strokeBorder(Theme.goldRim.opacity(0.35), lineWidth: 0.7))
                    .padding(.bottom, 30)
            }
    }
}

private struct GameLegendOverlay: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject var model: GameModel
    let landscape: Bool
    let leadSafe: CGFloat
    let hudVisible: Bool
    let hiddenByMode: Bool
    let openAlliance: (MapViewData.Entry) -> Void

    var body: some View {
        Group {
            if !model.viewLegend.isEmpty && !hiddenByMode {
                MapViewLegend(
                    mode: model.mapView,
                    legend: model.viewLegend,
                    spotlightColor: model.legendSpotlightColor,
                    onSpotlight: { model.toggleLegendSpotlight($0) },
                    open: openAlliance
                )
                .padding(.leading, leadSafe)
                .padding(.bottom, landscape ? 40 : 68)
                .offset(x: hudVisible || reduceMotion ? 0 : -140)
                .opacity(hudVisible ? 1 : 0)
                .allowsHitTesting(hudVisible)
                .animation(reduceMotion ? GiltMotion.fade : GameView.hudSpring, value: hudVisible)
                .transition(reduceMotion ? .opacity : .asymmetric(insertion: .scale(scale: 0.72, anchor: .bottomLeading).combined(with: .opacity), removal: .opacity))
            }
        }
        .animation(reduceMotion ? GiltMotion.fade : Motion.panel, value: model.mapView)
    }
}

private struct GameViewSwitcherOverlay: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject var model: GameModel
    @ObservedObject var controller: MapController
    @Binding var viewsOpen: Bool
    let landscape: Bool
    let barHeight: CGFloat
    let trailSafe: CGFloat
    let hideSwitcher: Bool

    var body: some View {
        ZStack(alignment: .topTrailing) {
            if viewsOpen && !hideSwitcher {
                Theme.ink.opacity(0.001)
                    .ignoresSafeArea()
                    .onTapGesture { withAnimation(reduceMotion ? GiltMotion.fade : Motion.popupClose) { viewsOpen = false } }
            }
            let switcher = MapViewSwitcher(mode: $model.mapView, open: $viewsOpen, controller: controller, model: model)
            // A six-icon row can exceed the remaining map width beside a wide
            // drawer. Keep its regular tap targets and scroll only when needed.
            ViewThatFits(in: .horizontal) {
                switcher
                ScrollView(.horizontal) { switcher }
                    .fixedSize(horizontal: false, vertical: true)
                    .scrollBounceBehavior(.basedOnSize)
            }
            .opacity(hideSwitcher ? 0 : 1)
            .allowsHitTesting(viewsOpen && !hideSwitcher)
            .accessibilityHidden(!viewsOpen || hideSwitcher)
            .padding(.top, barHeight + (landscape ? 10 : 12))
            .padding(.leading, landscape ? 62 : 12)
            .padding(.trailing, trailSafe)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
    }
}

private struct GameToastOverlay: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let controller: MapController
    let toast: String?
    let toastSerial: Int
    let landscape: Bool
    let hasPanel: Bool
    var hasMicroDock: Bool = false
    let panelWidth: CGFloat
    let onDismiss: () -> Void

    var body: some View {
        if let toast {
            BrassDynamicPillToast(message: toast, accent: GiltTokens.Palette.amber, onDismiss: onDismiss)
                .frame(maxWidth: 360)
                .modifier(GameMapNotice(controller: controller, kind: .toast))
                .padding(.leading, landscape ? 64 : 20)
                .padding(.trailing, landscape && hasPanel ? (panelWidth + 18) : 20)
                .padding(.bottom, landscape ? (hasMicroDock ? 116 : 48) : (hasMicroDock ? 174 : 76))
                .id(toastSerial)
                .transition(GiltTransitions.toastBanner(reduceMotion: reduceMotion))
                .zIndex(120)
        }
    }
}

// MARK: - Modular Panel Hosting & Routing

private struct GamePanelBackRow: View {
    @ScaledMetric(relativeTo: .subheadline) private var backPointSize: CGFloat = 13.5
    @Environment(\.dynamicTypeSize) private var typeSize
    let last: Panel?
    let current: Panel
    let isSidePanel: Bool
    var subPage: PanelSubPageStore? = nil
    let onBack: () -> Void
    let onClose: () -> Void

    var body: some View {
        let capturedSubBack = subPage?.onBack
        let subActive = capturedSubBack != nil
        let backLabel: String? = subActive ? ("返回" + (subPage?.parentTitle ?? "")) : last.map { "返回" + $0.title }
        let displayTitle = subActive ? (subPage?.title ?? current.title) : current.title
        VStack(spacing: 0) {
            if !isSidePanel {
                BrassGrabberShape(bend: 0)
                    .stroke(GiltTokens.Palette.border, style: StrokeStyle(lineWidth: 4.0, lineCap: .round, lineJoin: .round))
                    .frame(width: 36, height: 6)
                    .padding(.top, 9).padding(.bottom, 2)
                    .accessibilityHidden(true)
            }
            HStack(spacing: 8) {
                if let backLabel {
                    Button {
                        if let subBack = capturedSubBack {
                            subBack()
                        } else {
                            onBack()
                        }
                    } label: {
                        HStack(spacing: 4) {
                            PhosphorIcon(glyph: .chevronLeft, size: 12, weight: .light)
                            Text(backLabel).font(Theme.sans(backPointSize))
                                .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .foregroundStyle(GiltTokens.Palette.amber)
                        .padding(.horizontal, 12).padding(.vertical, 4).frame(minHeight: 32)
                        .background(GiltTokens.Palette.wash, in: Capsule())
                        .overlay(Capsule().strokeBorder(GiltTokens.Palette.hairline, lineWidth: 1.0))
                        .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.giltStandard)
                    .accessibilityLabel(backLabel)
                    .layoutPriority(1)
                } else if isSidePanel {
                    Text(displayTitle).font(Theme.kai(backPointSize)).foregroundStyle(Theme.ink2).lineLimit(2)
                }
                Spacer(minLength: 6)
                if !isSidePanel, backLabel != nil {
                    Text(displayTitle).font(Theme.caption).foregroundStyle(Theme.ink2).lineLimit(1)
                }
                if isSidePanel {
                    CardCloseButton { onClose() }.layoutPriority(2)
                }
            }
            .padding(.horizontal, Theme.Layout.pageInset)
            .frame(minHeight: 44)
            Rectangle()
                .fill(Theme.hairline)
                .frame(height: 0.75)
                .padding(.horizontal, Theme.Layout.pageInset)
        }
    }
}

/// v38.6.3 横屏右侧弹性侧栏：顶部严格位于顶栏之下 `barHeight + 10pt`（彻底根治压盖右上角 `≡` 按钮），
/// 左缘配隐形弹性拉伸把手（拖动同向弯曲、超宽阻尼拉伸回弹、右甩快速收折还海）。
private struct GameSidePanelOverlay: View {
    let model: GameModel
    let controller: MapController
    let landscape: Bool
    let barHeight: CGFloat
    let totalWidth: CGFloat
    let panel: Panel?
    let panelWidth: CGFloat
    @Binding var customWidth: CGFloat?
    let lastTrail: Panel?
    let backward: Bool
    let actions: GamePanelActions

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState private var handleDrag: HandleDrag?
    private struct HandleDrag {
        let page: String
        let initialWidth: CGFloat
        let accepted: Bool
        var dx: CGFloat = 0
    }
    private var dragging: Bool {
        handleDrag?.accepted == true && handleDrag?.page == panel?.id && handleDrag?.initialWidth == panelWidth
    }
    private var dragDelta: CGFloat { dragging ? (handleDrag?.dx ?? 0) : 0 }
    @State private var subPageStore = PanelSubPageStore()

    private var minW: CGFloat { 308 }
    private var maxW: CGFloat { max(320, min(460, totalWidth * 0.54)) }

    private var effectiveWidth: CGFloat {
        let raw = panelWidth - dragDelta
        if reduceMotion { return min(maxW, max(minW, raw)) }
        if raw < minW {
            return max(264, minW - (minW - raw) * 0.28)
        }
        if raw > maxW {
            return maxW + (raw - maxW) * 0.22
        }
        return raw
    }

    private var handleBend: CGFloat {
        guard dragging, !reduceMotion else { return 0 }
        return max(-6, min(6, dragDelta * 0.08))
    }

    var body: some View {
        if landscape, let panel, !panel.usesDrawer {
            let subpage = subPageStore.panelID == panel.id ? subPageStore : nil
            let subBack = subpage?.onBack
            let shape = RoundedRectangle(cornerRadius: GiltTokens.Radius.sheet, style: .continuous)
            HStack(spacing: 0) {
                Spacer(minLength: 0)
                ZStack(alignment: .leading) {
                    VStack(spacing: 0) {
                        // v38.9.3：横屏侧栏顶部常驻锚点栏，关闭键位置在顶层/二级/子页间全程固定不跳动。
                        GamePanelBackRow(last: lastTrail, current: panel, isSidePanel: true, subPage: subpage, onBack: actions.back, onClose: actions.closePage)
                        ZStack(alignment: .top) {
                            GamePanelRouter(model: model, controller: controller, panel: panel, actions: actions)
                                .id(panel.id)
                                .modifier(DrawerDetailGate(page: panel.id, transition: actions.transition, arrival: nil))
                                .environment(\.inSidePanel, true)
                                .environment(\.hasBackBar, true)
                                .environment(\.sidePanelClose, nil)
                                .environment(\.panelSubPage, subPageStore)
                                .transition(GiltTransitions.pageSlide(backward: backward, reduceMotion: reduceMotion))
                        }
                        .animation(reduceMotion ? nil : GiltMotion.pagePush, value: panel.id)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                        .overlay(alignment: .bottom) {
                            LinearGradient(
                                colors: [Theme.paper.opacity(0), Theme.paper.opacity(0.92)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                            .frame(height: 18)
                            .allowsHitTesting(false)
                        }
                        .clipped()
                    }
                    .modifier(PanelBackDrag(page: panel.id, subpage: subpage?.gestureID ?? "",
                                            enabled: !dragging && (lastTrail != nil || subpage?.isActive == true),
                                            reservedEdge: 19) {
                        if let pop = subBack { pop() } else if lastTrail != nil { actions.back() }
                    })
                    .font(Theme.section)
                    .frame(width: effectiveWidth)
                    .frame(maxHeight: .infinity)
                    .background(MemorialPaper(rules: true, fullBleed: false))
                    .clipShape(shape)
                    .overlay(shape.stroke(Theme.goldRim.opacity(dragging ? 0.95 : 0.78), lineWidth: dragging ? 1.2 : 0.95).allowsHitTesting(false))
                    .shadow(color: Theme.shadowLift, radius: 14, x: -2, y: 4)

                    // 左缘弹性拉伸把手（平时极淡隐匿，触碰显现并随拖拽同向微弯）
                    ElasticSideHandle(bend: handleBend, active: dragging)
                        .frame(width: 18, height: 84)
                        .contentShape(Rectangle())
                        .offset(x: -5)
                        .gesture(
                            DragGesture(minimumDistance: 3, coordinateSpace: .global)
                                .updating($handleDrag) { value, drag, transaction in
                                    transaction.animation = nil
                                    let dx = value.translation.width
                                    if drag == nil {
                                        drag = HandleDrag(page: panel.id, initialWidth: panelWidth,
                                            accepted: PanelGestureIntent.canResize(dx: dx, dy: value.translation.height))
                                    }
                                    if drag?.accepted == true { drag?.dx = dx }
                                }
                                .onEnded { value in
                                    guard dragging else { return }
                                    let result = PanelGestureIntent.sidebarResult(dx: value.translation.width,
                                        dy: value.translation.height, predictedX: value.predictedEndTranslation.width,
                                        width: panelWidth)
                                    withAnimation(reduceMotion ? nil : Motion.categoryOpen) {
                                        switch result {
                                        case .cancel: break
                                        case .close:
                                            GameFeel.shared.tap()
                                            actions.closePage()
                                        case .resize(let width):
                                            customWidth = min(maxW, max(minW, width))
                                        }
                                    }
                                }
                        )
                        .accessibilityAdjustableAction { direction in
                            switch direction {
                            case .increment: customWidth = min(maxW, panelWidth + 24)
                            case .decrement: customWidth = max(minW, panelWidth - 24)
                            @unknown default: break
                            }
                        }
                        .accessibilityValue("\(Int(panelWidth.rounded())) 点")
                        .accessibilityLabel("拖动调整侧栏宽度或向右滑关闭")
                }
                .animation(dragging || reduceMotion ? nil : GiltMotion.rowSpring, value: dragging)
                .padding(.top, barHeight + 10)
                .padding(.bottom, 8)
                .padding(.trailing, 8)
            }
            .transition(reduceMotion ? .opacity : .move(edge: .trailing).combined(with: .opacity))
        }
    }
}

private struct ElasticSideHandle: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let bend: CGFloat
    let active: Bool

    var body: some View {
        ElasticHandleCurve(bend: bend)
            .stroke(
                active ? Theme.teal.opacity(0.85) : Theme.goldRim.opacity(0.75),
                style: StrokeStyle(lineWidth: active ? 3.2 : 2.5, lineCap: .round)
            )
            .frame(width: 14, height: active && !reduceMotion ? 46 : 34)
            .animation(reduceMotion ? nil : Motion.tap, value: active)
    }
}

private struct ElasticHandleCurve: Shape {
    var bend: CGFloat
    var animatableData: CGFloat {
        get { bend }
        set { bend = newValue }
    }
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let midX = rect.midX
        p.move(to: CGPoint(x: midX, y: rect.minY))
        p.addQuadCurve(
            to: CGPoint(x: midX, y: rect.maxY),
            control: CGPoint(x: midX + bend, y: rect.midY)
        )
        return p
    }
}

/// Transform the existing page without laying out another copy of its list.
/// Keeping the gesture outside the offset also fixes the gesture's local origin.
private struct PanelBackDrag: ViewModifier {
    let page: String
    let subpage: String
    let enabled: Bool
    var reservedEdge: CGFloat = 0
    let back: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var width: CGFloat = 0
    @GestureState private var session: PanelBackSession?

    func body(content: Content) -> some View {
        let x = reduceMotion ? 0 : (session?.offset(page: page, subpage: subpage, width: width, enabled: enabled) ?? 0)
        content
            .offset(x: x)
            .animation(session == nil && !reduceMotion ? GiltMotion.rowSpring : nil, value: x)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .clipped()
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .simultaneousGesture(
                DragGesture(minimumDistance: 10)
                    .updating($session) { v, state, transaction in
                        if state == nil {
                            // 正常滚动与侧栏把手的拖拽无须触发整张抽屉重绘。
                            guard v.startLocation.x >= reservedEdge, v.startLocation.x <= 44 else { return }
                            state = PanelBackSession(page: page, subpage: subpage, width: width,
                                                     startX: v.startLocation.x, enabled: enabled, reservedEdge: reservedEdge)
                        }
                        transaction.animation = nil
                        state?.update(page: page, subpage: subpage, width: width, enabled: enabled,
                                      dx: v.translation.width, dy: v.translation.height)
                    }
                    .onEnded { v in
                        guard session?.commit(page: page, subpage: subpage, width: width, enabled: enabled,
                                              dx: v.translation.width, dy: v.translation.height,
                                              predictedX: v.predictedEndTranslation.width) == true else { return }
                        GameFeel.shared.scrollOpen()
                        back()
                    }
            )
    }
}

private struct DrawerSettledKey: EnvironmentKey {
    // Side panels and standalone screens have no native sheet presentation.
    static let defaultValue = true
}

extension EnvironmentValues {
    var drawerSettled: Bool {
        get { self[DrawerSettledKey.self] }
        set { self[DrawerSettledKey.self] = newValue }
    }
}

// The sheet can navigate before UIKit finishes presenting it. Keep the
// arrival signal on the sheet, not on a particular destination or page ID.
@Observable private final class DrawerArrival {
    var appeared = false
}

private struct DrawerArrivalObserver: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let arrival: DrawerArrival

    var body: some View {
        if !arrival.appeared && !reduceMotion {
            DrawerInstantSnapshotCoordinator { arrival.appeared = true }
                .allowsHitTesting(false).accessibilityHidden(true)
        }
    }
}

// Observe completion inside the destination. The navigation bar, gesture
// hosts and panel router no longer need to be built again just to pass it on.
private struct DrawerDetailGate: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let page: String
    let transition: PanelTransition
    let arrival: DrawerArrival?

    func body(content: Content) -> some View {
        content.environment(\.drawerSettled, DrawerPresentationPolicy.settled(
            sidebar: arrival == nil, appeared: arrival?.appeared ?? false,
            transitionComplete: transition.settled(page), reducedMotion: reduceMotion))
    }
}

private struct GamePortraitSheetHost: View {
    let model: GameModel
    let controller: MapController
    let active: Panel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let lastTrail: Panel?
    let backward: Bool
    @Binding var sheetDetent: PresentationDetent
    let actions: GamePanelActions
    @State private var subPageStore = PanelSubPageStore()
    @State private var arrival = DrawerArrival()

    var body: some View {
        let hasBack = lastTrail != nil
        let subpage = subPageStore.portraitSubpage(for: active.id, hasBack: hasBack)
        let subBack = subpage?.onBack
        VStack(spacing: 0) {
            SheetTopSafeClearance()
            if let lastTrail {
                GamePanelBackRow(last: lastTrail, current: active, isSidePanel: false, subPage: subpage, onBack: actions.back, onClose: actions.closePage)
            }
            ZStack(alignment: .top) {
                GamePanelRouter(model: model, controller: controller, panel: active, actions: actions)
                    .id(active.id)
                    .modifier(DrawerDetailGate(page: active.id, transition: actions.transition, arrival: arrival))
                    .environment(\.inSidePanel, false)
                    .environment(\.hasBackBar, hasBack)
                    .environment(\.panelSubPage, subPageStore)
                    .transition(GiltTransitions.pageSlide(backward: backward, reduceMotion: reduceMotion))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .clipped()
            // 仅对内部路由页切换做平滑过渡，绝不连带动画化顶部安全区留白导致整页跳动。
            .animation(reduceMotion ? .easeOut(duration: 0.1) : GiltMotion.pagePush, value: active.id)
        }
        .background { DrawerArrivalObserver(arrival: arrival) }
        .modifier(PanelBackDrag(page: active.id, subpage: subpage?.gestureID ?? "",
                                enabled: hasBack || subpage?.isActive == true) {
            if let pop = subBack { pop() } else if hasBack { actions.back() }
        })
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .accessibilityAction(.escape) {
            if let pop = subBack { pop() }
            else if hasBack { actions.back() }
            else { actions.closePage() }
        }
        .presentationDetents([GameView.lowDetent, GameView.midDetent, GameView.highDetent], selection: $sheetDetent)
        .presentationCompactAdaptation(.none)
        .presentationContentInteraction(.resizes)
        .presentationBackgroundInteraction(.enabled(upThrough: GameView.midDetent))
        .presentationBackground { MemorialPaper() }
        .presentationDragIndicator(.hidden)
        .presentationCornerRadius(Theme.Control.cornerSheet)
        .font(Theme.section)
    }
}

// The hosts and routing layers forward references. Only the destination views
// and the entity router (live selection and world identity) observe changes.
private struct GamePanelRouter: View {
    let model: GameModel
    let controller: MapController
    let panel: Panel
    let actions: GamePanelActions

    var body: some View {
        switch panel {
        case .quick, .province, .army, .fleet, .nation, .people, .nationWars, .nationTalks:
            GameEntityPanelRouter(model: model, controller: controller, panel: panel, actions: actions)
                .id(model.entityPanelIdentity.worldRevision)
        case .editor, .edicts, .statistics, .nations, .military, .diplomacy, .chronicle, .menu:
            GameWorldPanelRouter(model: model, controller: controller, panel: panel, actions: actions)
        }
    }
}

private struct GameEntityPanelRouter: View {
    // Destinations observe live game data. This layer only tracks a replacement
    // world or a change to the selected unit within the same drawer.
    let model: GameModel
    let controller: MapController
    let panel: Panel
    let actions: GamePanelActions

    private func openNearbySeat(_ alt: Int) {
        // A second tap on the outgoing page must not push another entry.
        guard actions.isCurrent(panel) else { return }
        actions.open(.province(alt))
        // Save the original height in the trail before revealing the map.
        if actions.provinceDetent(alt, nil) == GameView.highDetent {
            _ = actions.provinceDetent(alt, GameView.midDetent)
        }
        controller.showSeat(alt)
    }

    private func revealFleet(_ id: String) {
        guard let live = model.resolveFleet(id: id, fallback: nil) else {
            actions.say("这支舰队已不在编。")
            return
        }
        actions.open(.fleet(live.index))
        controller.selectedFleetId = id
        controller.selectedFleet = live.index
        model.locateFleet(id: id)
    }

    var body: some View {
        switch panel {
        case .quick(let p, let world, let canDeploy):
            ProvinceQuickSheet(
                model: model,
                province: p,
                world: world,
                canDeploy: canDeploy,
                openProvince: { actions.open(.province(p)) },
                openNearbySeat: openNearbySeat,
                openNation: { n in actions.open(.nation(n)) },
                openArmy: actions.revealArmy,
                close: actions.closePage
            )
        case .province(let p, let focus):
            ProvinceSheet(
                model: model,
                province: p,
                openNearbySeat: openNearbySeat,
                openNation: { n in actions.open(.nation(n)) },
                openArmy: actions.revealArmy,
                openFleet: revealFleet,
                lower: actions.lowerSheet,
                battleDetent: actions.provinceDetent,
                battleFocus: focus
            )
            .id("\(model.worldID)/\(model.worldEpoch)/\(panel.id)")
        case .army(let a):
            let selected = controller.entityPanelIdentity.armyID
            let revision = model.entityPanelIdentity.worldRevision
            let currentIndex: () -> Int? = {
                guard actions.isCurrent(panel), revision == model.entityPanelIdentity.worldRevision,
                      selected == controller.selectedArmyId else { return nil }
                return model.resolveArmy(id: selected, fallback: a)?.index
            }
            ArmySheet(
                model: model,
                army: a,
                armyId: selected,
                openCarrier: revealFleet,
                openBattleArmy: actions.revealArmy,
                say: actions.say,
                locate: {
                    guard let index = currentIndex() else { return }
                    actions.lowerSheet()
                    actions.locateArmy(index)
                },
                onMarch: { if let index = currentIndex() { actions.orderMarch(index, false) } },
                onHalt: {
                    guard let index = currentIndex() else { return "军团已变动，请核对去向。" }
                    return await model.order(army: index, to: nil)
                },
                onRetreat: { if let index = currentIndex() { actions.orderMarch(index, true) } },
                onClose: actions.closePage
            )
            .id(selected)
        case .fleet(let f):
            let selected = controller.entityPanelIdentity.fleetID
            let revision = model.entityPanelIdentity.worldRevision
            FleetSheet(
                model: model,
                fleet: f,
                fleetId: selected,
                openPassenger: actions.revealArmy,
                pickOnMap: {
                    guard actions.isCurrent(panel), revision == model.entityPanelIdentity.worldRevision,
                          selected == controller.selectedFleetId,
                          let current = model.resolveFleet(id: selected, fallback: f) else { return }
                    actions.orderFleet(current.index)
                },
                onClose: actions.closePage
            )
            .id(selected)
        case .nation(let n):
            NationSheet(
                model: model,
                nation: n,
                say: actions.say,
                fly: { controller.fly(to: $0) },
                flyNation: { controller.fly(toNation: $0) },
                lower: actions.lowerSheet,
                paint: actions.paintNation,
                placeArmy: actions.placeArmy,
                pickProvince: { prompt, done in actions.pickProvince(n, prompt, done) },
                openArmy: actions.revealArmy,
                openFleet: revealFleet,
                openPeople: { actions.open(.people(n)) },
                openWars: { actions.open(.nationWars(n)) },
                openTalks: { actions.open(.nationTalks(n)) },
                openReplay: { actions.requestReplay(nil) },
                mapEntry: actions.nationEntry, isCurrent: { actions.isCurrent(panel) }
            )
        case .people(let n):
            NationSheet(model: model, nation: n, say: actions.say, fly: { controller.fly(to: $0) }, focus: .people,
                        mapEntry: actions.nationEntry, isCurrent: { actions.isCurrent(panel) })
        case .nationWars(let n):
            NationSheet(model: model, nation: n, say: actions.say, fly: { controller.fly(to: $0) }, focus: .wars,
                        mapEntry: actions.nationEntry, isCurrent: { actions.isCurrent(panel) })
        case .nationTalks(let n):
            NationSheet(model: model, nation: n, say: actions.say, fly: { controller.fly(to: $0) }, focus: .talks,
                        mapEntry: actions.nationEntry, isCurrent: { actions.isCurrent(panel) })
        default:
            EmptyView()
        }
    }
}

private struct GameWorldPanelRouter: View {
    let model: GameModel
    let controller: MapController
    let panel: Panel
    let actions: GamePanelActions

    var body: some View {
        switch panel {
        case .editor:
            WorldEditorSheet(model: model, close: actions.closePage, takeShot: actions.mapShot)
                .id(model.worldID)
        case .edicts:
            EdictSheet(model: model, say: actions.say)
        case .statistics:
            StatisticsSheet(model: model) { n in actions.open(.nation(n)) }
        case .nations:
            NationsSheet(model: model) { n in actions.open(.nation(n)) }
        case .military:
            MilitarySheet(
                model: model,
                select: actions.revealArmy,
                selectFleet: { fleet in
                    guard let live = model.resolveFleet(id: nil, fallback: fleet) else { return }
                    actions.open(.fleet(live.index))
                    controller.selectedFleetId = live.fleet.id
                    controller.selectedFleet = live.index
                    model.locateFleet(id: live.fleet.id)
                },
                flyTo: { x, y in if x.isFinite && y.isFinite { controller.fly(x: x, y: y) } },
                openNation: { n in actions.open(.nation(n)) },
                openBattle: { province, focus in
                    actions.open(.province(province, focus: focus))
                },
                lowerForNavalWatch: actions.lowerSheet
            )
        case .diplomacy:
            DiplomacySheet(
                model: model,
                say: actions.say,
                fly: { n in
                    if let map = model.map, map.meta.nations.indices.contains(n),
                       map.meta.cities.indices.contains(map.meta.nations[n].capital) {
                        let c = map.meta.cities[map.meta.nations[n].capital]
                        controller.showPlace(x: Double(c.x), y: Double(c.y))
                    }
                },
                openNation: { n in actions.open(.nation(n)) },
                openWars: { MilitarySheet.openOn = "wars"; actions.open(.military) },
                openChronicle: { n in ChronicleSheet.openNation = n; actions.open(.chronicle) }
            )
        case .chronicle:
            ChronicleSheet(model: model, fly: { controller.fly(to: $0) }, openReplay: { targetDay in
                actions.requestReplay(targetDay)
            })
        case .menu:
            MenuSheet(
                model: model,
                controller: controller,
                openEdicts: { actions.open(.edicts) },
                openEditor: { actions.open(.editor) },
                wallpaper: actions.enterWallpaper,
                say: actions.say,
                close: actions.closePage
            )
            .id(model.worldID)
        default:
            EmptyView()
        }
    }
}

// MARK: - Split Lifecycle & Selection Modifiers (keeps GameView.Body shallow)

private struct DrawerPosition: Equatable {
    let page: String?
    let detent: PresentationDetent
}

private struct GameLifecycleModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject var model: GameModel
    @ObservedObject var controller: MapController
    let landscape: Bool
    @Binding var panel: Panel?
    @Binding var viewsOpen: Bool
    @Binding var weatherDrawerOpen: Bool
    @Binding var sheetDetent: PresentationDetent
    @Binding var radialWheel: MapQuickPress?
    let radialWheelFirst: Bool
    @Binding var marchRetreat: Bool
    @Binding var rtsDefend: Bool
    let show: (Panel) -> Void
    let say: (String) -> Void
    let handlePanelChange: (Panel?) -> Void
    let syncSheetFocusInsets: (Panel?) -> Void

    @State private var pendingMarch: UUID?
    @State private var pendingSailing: UUID?

    func body(content: Content) -> some View {
        content
            .onAppear { installMapHandlers() }
            .onDisappear { teardownMapHandlers() }
            .onChange(of: controller.marchingArmy == nil) { _, ended in if ended { pendingMarch = nil } }
            .onChange(of: controller.marchingFleet == nil) { _, ended in if ended { pendingSailing = nil } }
            .onChange(of: model.worldEpoch) { _, _ in pendingMarch = nil; pendingSailing = nil }
            .onChange(of: panel) { _, p in handlePanelChange(p) }
            .onChange(of: DrawerPosition(page: panel?.id, detent: sheetDetent)) { old, new in
                // Opening a new page already has its own sound, haptic and inset update.
                if DrawerPresentationPolicy.feedback(previous: old.page, current: new.page,
                    detentChanged: old.detent != new.detent, enabled: GameFeel.shared.haptics) {
                    GiltHaptics.shared.detent()
                }
                if old.detent != new.detent, old.page == new.page, panel != nil {
                    syncSheetFocusInsets(panel)
                }
            }
            .onChange(of: landscape) { _, _ in syncSheetFocusInsets(panel) }
            .onChange(of: viewsOpen) { _, open in if open { model.dismissHerald() } }
            .onChange(of: weatherDrawerOpen) { _, open in if open { model.dismissHerald() } }
            .onChange(of: model.replayActive) { _, active in if active { model.dismissHerald() } }
    }

    private func teardownMapHandlers() {
        radialWheel = nil
        controller.onMapBrowsing = nil
        controller.setSheetPresentation(open: false, bottomFraction: 0, trailingFraction: 0)
        controller.onMapTap = nil
        controller.onGroupTarget = nil
        controller.onLongPress = nil
        controller.onLongPressDrag = nil
        controller.onPaint = nil
        controller.onFleetTarget = nil
        controller.onMarchTarget = nil
        pendingMarch = nil
        pendingSailing = nil
    }

    private func installMapHandlers() {
        CrashBreadcrumb.mark("play.hudReady")
        controller.drifting = false
        controller.onMapBrowsing = { [weak controller] moving in
            guard !moving, let controller else { return }
            GameMapNotice.refresh(controller)
        }
        controller.onMapTap = { isSea in
            if weatherDrawerOpen { withAnimation(reduceMotion ? GiltMotion.fade : Motion.tap) { weatherDrawerOpen = false } }
            if viewsOpen { withAnimation(reduceMotion ? GiltMotion.fade : Motion.popupClose) { viewsOpen = false } }
            if isSea && panel == nil {
                var cleared = false
                if controller.boxSelecting || !controller.groupArmies.isEmpty {
                    controller.boxSelecting = false
                    controller.clearGroupSelection()
                    cleared = true
                }
                if controller.selectedArmy != nil || controller.selectedArmyId != nil || controller.marchingArmy != nil
                    || controller.selectedFleet != nil || controller.selectedFleetId != nil || controller.marchingFleet != nil {
                    controller.selectedArmy = nil
                    controller.selectedArmyId = nil
                    controller.marchingArmy = nil
                    controller.selectedFleet = nil
                    controller.selectedFleetId = nil
                    controller.marchingFleet = nil
                    marchRetreat = false
                    cleared = true
                }
                if cleared { model.refreshArmies() }
            }
        }
        controller.onWastelandTap = {
            say("无人之地 · 剧本疆域外不可通行与占领")
        }
        controller.onGroupTarget = { province in
            let armies = controller.groupArmies, defend = rtsDefend, chain = controller.rtsChainMode
            Task {
                let out = await model.rtsWaypoint(armies: armies, to: province, defend: defend, append: chain)
                say(out.reason)
                if out.ok && !chain { controller.clearGroupSelection() }
                model.refreshArmies()
            }
        }
        controller.onLongPress = { press in
            guard press.worldID == model.worldID, !model.replayActive else { return }
            let useRadial = (UserDefaults.standard.object(forKey: "quick.radialFirst") as? Bool) ?? radialWheelFirst
            if !useRadial, let province = press.province, press.nearby == nil, press.harbour == nil {
                show(.quick(province, press.world, canDeploy: press.canDeploy))
            } else {
                // 原生抽屉在地图浮层上方。先收起旧页，让下缘扇区和新选择器都可操作。
                if panel != nil { panel = nil }
                if viewsOpen { viewsOpen = false }
                if weatherDrawerOpen { weatherDrawerOpen = false }
                var context = press
                context.listOnly = !useRadial
                radialWheel = context
            }
        }
        controller.onPaint = { province, world in
            if let brush = controller.brushAction { brush(province); return }
            guard let n = controller.paintNation, model.state?.owners.indices.contains(province) == true else { return }
            if controller.placingArmy {
                let count = controller.placeCount
                Task {
                    if let error = await model.addArmy(n, province: province, count: count, at: world) { say(error); GameFeel.shared.notify(.error) }
                    else { GameFeel.shared.tap(); model.playMuster(nation: n, province: province, count: count, at: world) }
                }
                return
            }
            guard model.state?.owners[province] != n else { return }
            Task { if let error = await model.grant(province: province, to: n) { say(error) } }
        }
        controller.onFleetTarget = { province in
            guard let index = controller.marchingFleet, pendingSailing == nil else { return }
            let request = UUID()
            pendingSailing = request
            Task { @MainActor [id = controller.selectedFleetId, epoch = model.worldEpoch] in
                defer { if pendingSailing == request { pendingSailing = nil } }
                guard request == pendingSailing, epoch == model.worldEpoch,
                      id == controller.selectedFleetId, controller.marchingFleet != nil else { return }
                guard let fleet = model.resolveFleet(id: id, fallback: index)?.fleet else {
                    controller.marchingFleet = nil
                    say("舰队已变动，请核对去向。")
                    return
                }
                let name = model.map.flatMap { $0.meta.provinces.indices.contains(province) ? $0.meta.provinces[province].name : nil } ?? ""
                let error = await model.fleetOrder(id: fleet.id, province: province)
                guard pendingSailing == request, epoch == model.worldEpoch, id == controller.selectedFleetId,
                      let liveIndex = controller.marchingFleet,
                      let live = model.resolveFleet(id: id, fallback: liveIndex)?.fleet,
                      live.id == fleet.id, live.nation == fleet.nation else { return }
                if let error { say(error) }
                else { say("\(fleet.name)起航，前往\(name)港"); controller.marchingFleet = nil }
                model.refreshArmies()
            }
        }
        controller.onMarchTarget = { province in
            guard let index = controller.marchingArmy, pendingMarch == nil else { return }
            let request = UUID()
            pendingMarch = request
            Task { @MainActor [id = controller.selectedArmyId, epoch = model.worldEpoch] in
                defer { if pendingMarch == request { pendingMarch = nil } }
                guard request == pendingMarch, epoch == model.worldEpoch,
                      id == controller.selectedArmyId, controller.marchingArmy != nil else { return }
                guard let current = model.resolveArmy(id: id, fallback: index) else {
                    controller.marchingArmy = nil
                    marchRetreat = false
                    say("军团已变动，请核对去向。")
                    return
                }
                let army = current.index
                let retreat = marchRetreat
                let error: String?
                if retreat { error = await model.retreat(army: army, to: province) } else { error = await model.order(army: army, to: province) }
                guard pendingMarch == request, epoch == model.worldEpoch, id == controller.selectedArmyId,
                      marchRetreat == retreat, let liveIndex = controller.marchingArmy,
                      let live = model.resolveArmy(id: id, fallback: liveIndex)?.army,
                      live.id == current.army.id, live.nation == current.army.nation else { return }
                if let error { say(error) }
                else {
                    let pname = model.map.flatMap { $0.meta.provinces.indices.contains(province) ? $0.meta.provinces[province].name : nil } ?? ""
                    say("\(current.army.name)\(retreat ? "撤往" : "前往")\(pname)")
                    controller.marchingArmy = nil
                    marchRetreat = false
                }
                model.refreshArmies()
            }
        }
    }
}

private struct GameSelectionModifier: ViewModifier {
    @ObservedObject var model: GameModel
    @ObservedObject var controller: MapController
    @Binding var panel: Panel?
    @Binding var viewsOpen: Bool
    @Binding var marchRetreat: Bool
    let show: (Panel) -> Void
    let say: (String) -> Void

    @State private var closeViewsTask: Task<Void, Never>?
    @State private var panProvinceTask: Task<Void, Never>?
    @State private var pendingHarbour: (world: UUID, anchor: HarbourAnchor)?

    private func finishPicker() {
        guard let pending = pendingHarbour else { return }
        pendingHarbour = nil
        guard pending.world == model.worldID, !model.replayActive else { return }
        let anchor = pending.anchor
        guard controller.seaPorts.contains(where: { $0.key == anchor.key && $0.province == anchor.province }) else {
            say("港口已经变更，请重新点选")
            return
        }
        controller.onMapTap?(false)
        controller.selectedProvince = anchor.province
    }

    func body(content: Content) -> some View {
        content
            .onDisappear {
                closeViewsTask?.cancel()
                closeViewsTask = nil
                panProvinceTask?.cancel()
                panProvinceTask = nil
            }
            .sheet(item: $controller.nearbyUnits, onDismiss: finishPicker) { group in
                MapUnitPicker(model: model, controller: controller, group: group) { anchor in
                    pendingHarbour = (group.world, anchor)
                }
                .presentationDetents([.medium, .fraction(0.89)])
                .presentationCornerRadius(Theme.Control.cornerSheet)
                .presentationBackground { MemorialPaper() }
                .presentationDragIndicator(.hidden)
            }
            .onChange(of: model.worldID) { _, _ in pendingHarbour = nil; controller.nearbyUnits = nil }
            .onChange(of: controller.groupArmies) { _, _ in model.requestSelectionRefresh() }
            .onChange(of: model.notice) { _, n in if let n { say(n); model.notice = nil } }
            .onChange(of: controller.marchingFleet) { _, _ in model.requestSelectionRefresh() }
            .onChange(of: model.mapView) { _, _ in
                closeViewsTask?.cancel()
                closeViewsTask = Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 280_000_000)
                    guard !Task.isCancelled else { return }
                    withAnimation { viewsOpen = false }
                }
            }
            .sensoryFeedback(.selection, trigger: model.mapView)
            .sensoryFeedback(.selection, trigger: controller.selectedProvince)
            .onChange(of: controller.selectedArmy) { _, army in
                guard !model.replayActive else { return }
                if let army {
                    if viewsOpen { viewsOpen = false }
                    controller.selectedFleet = nil
                    controller.selectedFleetId = nil
                    controller.marchingFleet = nil
                    if panel == nil {
                        // v38.0.1 防误触微操：点选军团展开底部指挥条供检视，不再默认立刻激活地图下一点即发兵，
                        // 防止玩家点军团查看兵力后误触邻省导致主力调头乱跑（需在指挥条轻点「行军」或「撤退」）。
                        controller.selectedProvince = nil
                        if controller.marchingArmy != army {
                            marchRetreat = false
                            controller.marchingArmy = nil
                        }
                    } else if case .army = panel {
                        // 已在军团详情页内切换
                    } else {
                        show(.army(army))
                    }
                    model.requestSelectionRefresh()
                } else if case .army = panel {
                    panel = nil
                    model.requestSelectionRefresh()
                } else {
                    controller.marchingArmy = nil
                    marchRetreat = false
                    model.requestSelectionRefresh()
                }
            }
            .onChange(of: controller.selectedFleet) { _, fleet in
                guard !model.replayActive else { return }
                if let fleet {
                    if viewsOpen { viewsOpen = false }
                    controller.selectedArmy = nil
                    controller.selectedArmyId = nil
                    controller.marchingArmy = nil
                    marchRetreat = false
                    if panel == nil {
                        // v38.0.1 防误触微操：点选舰队先展开水师指挥条供检视与破封锁，不再默认把下一次点图当作出航目标。
                        controller.selectedProvince = nil
                        if controller.marchingFleet != fleet { controller.marchingFleet = nil }
                    } else if case .fleet = panel {
                        // 已在舰队详情页内切换
                    } else {
                        show(.fleet(fleet))
                    }
                    model.requestSelectionRefresh()
                } else if case .fleet = panel {
                    panel = nil
                    model.requestSelectionRefresh()
                } else {
                    controller.marchingFleet = nil
                    model.requestSelectionRefresh()
                }
            }
            .onChange(of: controller.selectedProvince) { _, province in
                guard !model.replayActive else { return }
                // Restoring a highlight is not a tap. Do not reopen the sheet or move the camera.
                if let restored = model.replayRestoredProvince {
                    model.replayRestoredProvince = nil
                    if restored == province { return }
                }
                if province != nil && viewsOpen { viewsOpen = false }
                panProvinceTask?.cancel()
                panProvinceTask = nil
                if let province {
                    controller.selectedArmy = nil
                    controller.selectedArmyId = nil
                    controller.marchingArmy = nil
                    controller.selectedFleet = nil
                    controller.selectedFleetId = nil
                    controller.marchingFleet = nil
                    marchRetreat = false
                    show(.province(province))
                    let world = model.worldID, epoch = model.worldEpoch
                    panProvinceTask = Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 80_000_000)
                        guard !Task.isCancelled, !controller.replayLocked,
                              model.worldID == world, model.worldEpoch == epoch,
                              panel == .province(province),
                              controller.selectedProvince == province else { return }
                        controller.panAboveSheetIfNeeded(province: province)
                    }
                } else if case .province = panel {
                    panel = nil
                }
            }
    }
}

/// Brass Fretlight 推演启停琥珀圆钮（内置 Stringers `PlayPauseMorphShape` 60/120fps 三角 ↔ 双竖平滑矢量形变）。
struct PlaySealButton: View {
    let playing: Bool
    var size: CGFloat = Theme.Control.sealButtonSize
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        Button(action: action) {
            ZStack {
                // Sculpted circular cinnabar seal button: concentric with the 52pt glass dock capsule (26 - 7 = 19pt).
                Circle()
                    .fill(Theme.seal)
                    .overlay(
                        Circle().fill(
                            LinearGradient(
                                colors: [GiltTokens.Palette.hudHighlight.opacity(0.24), Color.clear],
                                startPoint: .top,
                                endPoint: UnitPoint(x: 0.5, y: 0.62)
                            )
                        )
                    )
                    .overlay(Circle().inset(by: 1.8).strokeBorder(Theme.onSemanticFill.opacity(0.32), lineWidth: 0.85))
                    .overlay(Circle().strokeBorder(GiltTokens.Palette.cardTopRim, lineWidth: 0.7))
                    .shadow(color: Theme.seal.opacity(0.28), radius: 5, x: 0, y: 2)
                    .frame(width: size, height: size)
                PlayPauseMorphShape(t: playing ? 1 : 0)
                    .fill(Theme.onSemanticFill)
                    .overlay(
                        PlayPauseMorphShape(t: playing ? 1 : 0)
                            .stroke(Theme.onSemanticFill, style: StrokeStyle(lineWidth: 1.6, lineJoin: .round))
                    )
                    .frame(width: size * 0.34, height: size * 0.36)
                    .offset(x: playing ? 0 : 1.3)
            }
            .frame(minWidth: max(size, 44), minHeight: max(size, 44))
            .contentShape(Rectangle())
            .animation(reduceMotion ? GiltMotion.fade : GiltMotion.transportCrisp, value: playing)
        }
        .buttonStyle(.giltPrimary)
        .accessibilityLabel(playing ? "暂停推演" : "开始推演")
    }
}
