import SwiftUI
import UIKit
import MetalKit
import LieguojiCore

extension MapHUDLayout {
    func portraitMetrics(in size: CGSize) -> PortraitFramePolicy.ChromeMetrics {
        PortraitFramePolicy.chromeMetrics(width: size.width, height: size.height, wars: 0, dateChars: 0,
            measuredTop: top, measuredBottom: bottom, hudVisible: visible)
    }
}

extension MapCamera {
    func portraitFrameWeight(viewport: CGSize, mapWidth: Double, fitScale: Double) -> Double {
        guard viewport.height > viewport.width, heading == 0, pitch == 0,
              scale * mapWidth < Double(viewport.width), fitScale > 0 else { return 0 }
        return min(1, max(0, (1.11 - scale / fitScale) / 0.11))
    }
}

/// Breaks `CADisplayLink` strong-target retain cycles: if `owner` is deallocated without `stop()`,
/// the next VSync tick automatically invalidates the link and releases the proxy.
@MainActor private final class WeakDisplayLinkProxy: NSObject {
    private weak var owner: AnyObject?
    private let action: @MainActor (CADisplayLink) -> Void
    init(owner: AnyObject, action: @escaping @MainActor (CADisplayLink) -> Void) {
        self.owner = owner
        self.action = action
    }
    @objc func tick(_ link: CADisplayLink) {
        guard owner != nil else {
            link.invalidate()
            return
        }
        action(link)
    }
}

/// v38.1.3 零重绘地图隔离容器：按 `worldID` 实现 `Equatable`，彻底切断 `GameModel` 48 个 `@Published` 广播向 `MapView.updateUIView` 扩散，
/// 让高倍速推演与 120Hz 手势拖屏期间地图层 `updateUIView` 触发次数严格归零！
struct IsolatedMapHostView: View, Equatable {
    let map: WorldMap
    let controller: MapController
    let worldID: UUID

    static func == (lhs: IsolatedMapHostView, rhs: IsolatedMapHostView) -> Bool {
        lhs.worldID == rhs.worldID
    }

    var body: some View {
        MapView(map: map, controller: controller, worldID: worldID)
    }
}

/// 保存按下时的屏幕坐标和世界坐标。手势识别的等待时间、菜单避边和抬手都不能改变落点。
struct MapPressAnchor {
    let screen: CGPoint
    let world: SIMD2<Double>
    init?(screen: CGPoint, camera: MapCamera, viewport: (width: Double, height: Double)) {
        guard camera.isValid, screen.x.isFinite, screen.y.isFinite,
              viewport.width.isFinite, viewport.height.isFinite, viewport.width > 0, viewport.height > 0 else { return nil }
        let target = camera.toWorld(x: Double(screen.x), y: Double(screen.y), viewport: viewport)
        guard target.x.isFinite, target.y.isFinite else { return nil }
        self.screen = screen
        world = SIMD2(target.x, target.y)
    }
}

struct MapView: UIViewRepresentable {
    let map: WorldMap
    let controller: MapController
    let worldID: UUID

    func makeCoordinator() -> Coordinator { Coordinator(map: map, controller: controller, worldID: worldID) }
    func makeUIView(context: Context) -> MapContainerView { context.coordinator.build() }
    func updateUIView(_ view: MapContainerView, context: Context) {
        PerfLog.stages.recordMapUpdateUIView()
        let c = context.coordinator
        guard c.worldID == controller.activeWorldID else { return }
        if !controller.isSyncOwner(c, worldID: c.worldID) {
            c.bindController()
        }
        // A newly mounted unit pack lives outside the model's change stream.
        if c.unitPackChanged { controller.flushSync() }
        else { controller.flushScheduledSync() }
    }
    static func dismantleUIView(_ view: MapContainerView, coordinator: Coordinator) { coordinator.stop() }

    @MainActor final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var map: WorldMap
        let controller: MapController
        let worldID: UUID
        private let picker: CellPicker
        private let seats: SeatLocatorIndex
        private var container: MapContainerView?
        private var mtk: MTKView?
        private var renderer: MapRenderer?
        private let overlayHost = UIView()
        /// v10.0.0：无变换原点补偿容器（固定位于 overlayHost 内 `-clipRect.origin`），让 `overlayCanvas` 的 bounds 与 center 永不随裁剪框漂移，彻底根除 GPU 仿射变换支点偏移引发的文字抖动。
        private let overlayOriginView = UIView()
        private let overlayCanvas = UIView()
        private let overlayClipMask: CAShapeLayer = {
            let m = CAShapeLayer()
            m.fillColor = UIColor.black.cgColor
            m.actions = ["path": NSNull(), "bounds": NSNull(), "position": NSNull(), "frame": NSNull()]
            return m
        }()
        private var labels: MapLabelsView?
        private let effects = EffectsView()
        private let floats = UIView()
        private let troops = TroopLabelsView()
        private var shownEffects = MapEffects()
        private var battleViewport: (camera: MapCamera, size: CGSize)?
        private var combatLens = CombatLens()
        private var battleArrows = BattleArrowSelection()
        private var shownRevision = -1
        private var shownTerritoryDeltaRevision: UInt64 = 0
        private var shownMaritimeOverlayKey: String = ""
        private var shownStrategicFlowKey: String = ""
        private var shownEncircledRevision: UInt64 = 0
        private var shownAirRevision: UInt64 = 0
        private var shownAIDebugRevision: UInt64 = 0
        private var shownAIDebugEnabled = false
        private var shownAirSelected: Int? = nil
        private var shownAirViewKey: String = ""
        private var shownWarArrows: Bool = true
        private var shownBattleFX: Bool = true
        private var armyFrame = ArmyFrameGate()
        private var shownEditorRevision = 0
        private var shownViewLabels: [GroupLabel]?
        private var appliedTroopsRevision: UInt64 = .max
        private var lastOverlayFullBounds: CGRect = .null
        // The overlay can be resized before UIKit finishes a rotation. It is
        // not evidence that Metal has submitted a frame at the new size.
        private var pendingViewport: CGSize?
        private var lastClipMaskRect: CGRect = .null
        private var lastClipCanvasBounds: CGRect = .null
        private var overlayMaskAttached = false
        private var needsFullLabelUpdate = false
        /// v10.0.0：O(1) GPU 手势平移/缩放锚点与全量覆盖层延迟提交标记（滑屏期间绝对零 CPU 重排、零双变换闪动）。
        private var lastOverlayCamera: MapCamera?
        private var overlayAnchorCamera: MapCamera?
        private var deferredWorldUpdate = false
        private var deferredEffectsUpdate = false
        private var deferredViewLabelsUpdate = false
        private var deferredTroopsUpdate = false
        private var lastCitiesSignature: (Int, Int) = (-1, -1)
        private var overlayTransformActive: Bool {
            overlayCanvas.transform != .identity || panning || pinching || rotating || isFlinging
        }
        private var lastAppearanceKey: (mode: MapMode, highlight: Int?, relations: [Int: UInt32], fills: [RGB]?, view: String)?
        private var lastBorderWide: Set<Int> = []
        private func pageMargin(at scale: Double) -> Double {
            ScrollMountLayout.margin(width: map.width, height: map.height, scale: scale, viewport: viewport,
                                     decorated: controller.display.scrollMount ?? controller.display.darkEdges)
        }
        private var scrollEdgeMargin: Double { pageMargin(at: gestureCamera.scale) }
        private var panning = false
        private weak var mapPan: UIPanGestureRecognizer?
        private var gestureHandoff = GestureHandoff()
        private var firstGestureSample: CFTimeInterval?
        private var sheetThrottled = false
        private var restoringSheetFrame = false
        private var mapFrozenForSheet = false
        private var lastUnitRoot: URL?
        var unitPackChanged: Bool { !mapFrozenForSheet && lastUnitRoot != UnitArt.hotPackEraUnitsRoot }
        private var sheetCoveredWorldDirty = false
        private var sheetCoveredCameraDirty = false
        private var sheetSurfaceInvalidated = false
        private var coveredSyncRequested = false
        private var redrawOutstanding = false
        private var sheetGeneration: UInt64 = 0
        private var sheetMapRefresh = SheetMapRefresh()
        private var sheetSettleWork: DispatchWorkItem?
        private weak var panelReturn: PanelReturnWork?
        private var isDrawingInline = false
        /// VSync 手势合帧缓冲：120Hz 触控事件先累积到 pendingCamera，统一在 CADisplayLink 每帧提交 1 次原子同事务渲染。
        private var pendingCamera: MapCamera? {
            didSet { if pendingCamera == nil { gestureDrawRequested = false } }
        }
        private var gestureDrawRequested = false
        private var preparingDrawable = false
        private var pendingPurePan = false
        private var gestureCamera: MapCamera { pendingCamera ?? camera }
        private var fingerDragging: Bool { pinching || panning || rotating }
        private var isFlinging: Bool { panMotion.isMoving }
        private var interactiveGestureActive: Bool { rotating || pinching || panning || pendingCamera != nil || isFlinging }
        private var cameraInteractive: Bool { interactiveGestureActive || animation != nil }
        private var cameraMoving: Bool { rotating || pinching || panning || pendingCamera != nil || isFlinging || animation != nil || controller.drifting }
        /// 地图画心 [0, map.width] × [0, map.height] 在屏幕坐标系里的精确裁剪框，确保国名、箭头与特效严守卷轴画框内缘。
        private func mapScreenRect(camera: MapCamera, viewport: CGSize) -> CGRect {
            guard viewport.width.isFinite, viewport.height.isFinite, viewport.width > 0, viewport.height > 0 else { return .zero }
            let vp = (width: Double(viewport.width), height: Double(viewport.height))
            let box = camera.screenBounds(map: (Double(map.width), Double(map.height)), viewport: vp)
            let tl = (x: box.minX, y: box.minY), br = (x: box.maxX, y: box.maxY)
            guard tl.x.isFinite, tl.y.isFinite, br.x.isFinite, br.y.isFinite else { return CGRect(origin: .zero, size: viewport) }
            let raw = CGRect(x: tl.x, y: tl.y, width: max(0, br.x - tl.x), height: max(0, br.y - tl.y))
            let clipped = raw.intersection(CGRect(origin: .zero, size: viewport))
            return clipped.isNull ? .zero : clipped
        }
        private func syncWaves(restoring: Bool = false) {
            guard restoring || (!restoringSheetFrame && sheetSettleWork == nil) else { return }
            let ambientOn = !(controller.display.reducedMapFX ?? false) && (controller.display.ambientMapFX ?? true)
            let want = Energy.animateWaves(
                playing: controller.simDaysPerSecond > 0.001 && !controller.highSpeed,
                enabled: ambientOn && controller.play.seaWaves && EffectsView.particles && !effects.seaSpots.isEmpty,
                visible: canPresent && !controller.drifting && !controller.sheetOpen && !controller.modalOpen && controller.reveal >= 1,
                reducedMotion: UIAccessibility.isReduceMotionEnabled)
            if want { effects.startWaves() } else { effects.stopWaves() }
        }
        private let metrics = UILabel()
        private let weather = WeatherOverlayView()
        private var shownWeatherRevision = -1
        // Plague and harvest retain their small local CA accents. Weather
        // precipitation and wind are drawn exactly once, in the Metal pass.
        private var weatherMarkers: [WeatherOverlayView.Zone] = []
        private var weatherInReplay = false
        private var shownWeatherSeasonBucket = -999
        private var thermalObservers: [NSObjectProtocol] = []
        private var thermalScalePolicy = ThermalScalePolicy()
        private var scaleRecheck: DispatchWorkItem?
        private var scheduledScaleDeadline: Double?

        @discardableResult
        private func syncRenderScale(now: CFTimeInterval = CACurrentMediaTime()) -> Bool {
            guard let mtk else { return false }
            let preferred = controller.play.renderScale
            let deviceScale = Double(DisplayScreenMetrics.scale)
            let level = Energy.level
            let scale = thermalScalePolicy.evaluate(preferred: preferred, deviceScale: deviceScale,
                thermalLevel: level, interactive: cameraInteractive, autoCool: Energy.autoCool, at: now)
            let pending = cameraInteractive ? nil : thermalScalePolicy.recheckAt
            if scheduledScaleDeadline != pending {
                scaleRecheck?.cancel()
                scaleRecheck = nil
                scheduledScaleDeadline = pending
                if let pending {
                    let delay = max(0, pending - now)
                    let work = DispatchWorkItem { [weak self] in
                        guard let self, self.scheduledScaleDeadline == pending else { return }
                        self.scheduledScaleDeadline = nil
                        self.scaleRecheck = nil
                        self.controller.scheduleSync()
                    }
                    scaleRecheck = work
                    DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
                }
            }
            guard abs(Double(mtk.contentScaleFactor) - scale) >= 0.01 else { return false }
            renderer?.invalidateSurface()
            mtk.contentScaleFactor = CGFloat(scale)
            renderer?.surface.resizeIfIdle(mtk)
            return true
        }
        private var lastSimPaused = false
        private func installThermalObservers() {
            guard thermalObservers.isEmpty else { return }
            let handleThermal: @Sendable (Notification) -> Void = { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, !self.presentationSuspended else { return }
                    self.appliedFrameRange = nil
                    self.syncRenderScale()
                    self.syncWaves()
                    self.syncWeather()
                    // Refresh combat layers and Metal while paused, including a change to Reduce Motion.
                    self.controller.scheduleSync()
                    if let l = self.link {
                        self.pace(l, to: self.linkPace)
                    }
                    self.requestAsyncMetalRedraw()
                }
            }
            thermalObservers.append(NotificationCenter.default.addObserver(
                forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: .main, using: handleThermal
            ))
            thermalObservers.append(NotificationCenter.default.addObserver(
                forName: UIAccessibility.reduceMotionStatusDidChangeNotification, object: nil, queue: .main, using: handleThermal
            ))
            thermalObservers.append(NotificationCenter.default.addObserver(
                forName: Notification.Name.NSProcessInfoPowerStateDidChange, object: nil, queue: .main, using: handleThermal
            ))
        }
        private func syncWeather(purePan: Bool = false, restoring: Bool = false) {
            guard restoring || (!restoringSheetFrame && sheetSettleWork == nil) else { return }
            let simPaused = controller.simDaysPerSecond <= 0.001
            if panning || pinching || controller.highSpeed || controller.modalOpen {
                weather.setPaused(true)
                renderer?.setGPUWeather(seasonPhase: controller.seasonPhase, zones: controller.weatherZones, active: false, reduceMotion: UIAccessibility.isReduceMotionEnabled, simPaused: simPaused)
                return
            }
            guard let renderer, let mtk else { return }
            let active = !controller.drifting && !controller.sheetOpen && !mapFrozenForSheet && controller.reveal >= 1
            renderer.setGPUWeather(seasonPhase: controller.seasonPhase, zones: controller.weatherZones, active: active, reduceMotion: UIAccessibility.isReduceMotionEnabled, simPaused: simPaused)
            if active && !simPaused && renderer.hasActiveGPUFx { startLink() }
            let display = controller.display
            let markers = WeatherOverlayView.useMetalWeather ? weatherMarkers : controller.weatherZones
            let showMarkers = active && !simPaused && display.ambientMapFX != false &&
                display.reducedMapFX != true && !UIAccessibility.isReduceMotionEnabled &&
                !Energy.hot && !markers.isEmpty
            weather.setPaused(!showMarkers)
            guard showMarkers else { return }
            weather.update(seasonPhase: controller.seasonPhase, zones: markers, camera: renderer.camera,
                           viewport: mtk.bounds.size, active: true, purePan: purePan)
        }
        private var stats = FrameStatistics()
        private var submissionClock = MapSubmissionClock()
        private var presentationSuspended = false
        private var needsMotionTail = false
        private var lastReport: CFTimeInterval = 0
        private var link: CADisplayLink?
        private var panMotion = MapPanMotion()
        private var animation: MapCameraFlight?
        private var lastPinch = CGPoint.zero
        private var pinching = false, pinchTouches = 2
        private var placed = false
        private var focusID: UUID?
        private var focusNationID: UUID?
        private var panAboveSheetID: UUID?
        private var focusPointID: UUID?
        private var resetID: UUID?
        private var zoomID: UUID?
        private var orientationID: UUID?
        private var rotating = false
        private var usesTabletop: Bool { controller.display.tabletop != false && !specialDragMode }
        private var unrollID: UUID?
        private var spotlightID: UUID?
        private var nukeFlashID: UUID?
        /// The seal ring over a spotlit place; it follows the map while it shows.
        private var pendingOutlineControls = false
        private var spot: (x: Double, y: Double, layer: CALayer, pendingSeat: Int?)?
        /// 落指点选水晕同样锚定世界坐标，随地图平移缩放同步跟随。
        private var tapRipples: [(id: UUID, layer: CALayer, x: Double, y: Double)] = []
        /// 战略核打击冲击波层（锚定受击州世界坐标，1.1s 后自动移除，零持续帧开销）。
        private var activeNukeWaves: [(id: UUID, layer: CALayer, x: Double, y: Double)] = []
        private func placeSpot() {
            guard spot != nil || !tapRipples.isEmpty || !activeNukeWaves.isEmpty, let renderer else { return }
            let vp = viewport
            guard vp.width > 0, vp.height > 0 else { return }
            CATransaction.begin(); CATransaction.setDisableActions(true)
            // If the dry plots arrived after the tap, move only the existing ring.
            // A new camera animation here would take control away from a drag.
            if let pending = spot?.pendingSeat, renderer.settlementLayout != nil,
               let actual = focusAnchor(pending, explicitSeat: true) {
                spot?.x = Double(actual.x)
                spot?.y = Double(actual.y)
                spot?.pendingSeat = nil
            }
            if let spot {
                let p = renderer.camera.toScreen(x: spot.x, y: spot.y, viewport: vp)
                if p.x.isFinite && p.y.isFinite { spot.layer.position = CGPoint(x: p.x, y: p.y) }
            }
            for r in tapRipples {
                let p = renderer.camera.toScreen(x: r.x, y: r.y, viewport: vp)
                if p.x.isFinite && p.y.isFinite { r.layer.position = CGPoint(x: p.x, y: p.y) }
            }
            for w in activeNukeWaves {
                let p = renderer.camera.toScreen(x: w.x, y: w.y, viewport: vp)
                if p.x.isFinite && p.y.isFinite { w.layer.position = CGPoint(x: p.x, y: p.y) }
            }
            CATransaction.commit()
        }
        /// 朱印高亮: two vermilion rings close in on the place like a seal pressed on paper, a soft wash
        /// of cinnabar under them, and they pulse three times before fading.
        private func showSpot(x: Double, y: Double, seat: Int? = nil) {
            guard x.isFinite && y.isFinite else { return }
            spot?.layer.removeFromSuperlayer()
            let seal = UIColor(red: 0.706, green: 0.255, blue: 0.18, alpha: 1)
            let root = CALayer()
            func ring(_ radius: CGFloat, width: CGFloat, fill: CGFloat, dash: [NSNumber]?) -> CAShapeLayer {
                let l = CAShapeLayer()
                l.path = UIBezierPath(ovalIn: CGRect(x: -radius, y: -radius, width: radius * 2, height: radius * 2)).cgPath
                l.strokeColor = seal.cgColor; l.lineWidth = width; l.fillColor = seal.withAlphaComponent(fill).cgColor; l.lineDashPattern = dash
                return l
            }
            let inner = ring(30, width: 3, fill: 0.10, dash: nil), outer = ring(40, width: 1.2, fill: 0, dash: [7, 5])
            root.addSublayer(outer); root.addSublayer(inner)
            (labels?.layer ?? floats.layer).addSublayer(root)
            let duration = 3.2
            let press = CAKeyframeAnimation(keyPath: "transform.scale")
            press.values = [3.2, 1, 1.18, 1, 1.18, 1, 1.18, 1]; press.keyTimes = [0, 0.2, 0.33, 0.46, 0.59, 0.72, 0.85, 1]
            let fade = CAKeyframeAnimation(keyPath: "opacity")
            fade.values = [0, 1, 1, 0]; fade.keyTimes = [0, 0.16, 0.82, 1]
            let turn = CABasicAnimation(keyPath: "transform.rotation.z"); turn.fromValue = 0; turn.toValue = Double.pi / 2; turn.duration = duration
            outer.add(turn, forKey: "turn")
            for a in [press, fade] as [CAKeyframeAnimation] { a.duration = duration; a.timingFunctions = nil; a.calculationMode = .cubic; a.isRemovedOnCompletion = false; a.fillMode = .forwards; root.add(a, forKey: a.keyPath) }
            spot = (x, y, root, renderer?.settlementLayout == nil ? seat : nil); placeSpot()
            DispatchQueue.main.asyncAfter(deadline: .now() + duration + 0.05) { [weak self, weak root] in
                root?.removeFromSuperlayer()
                if let self, self.spot?.layer === root { self.spot = nil }
            }
        }
        /// 战略核打击朱砂鎏金冲击波动画（100% GPU CoreAnimation 合成，1.1 秒后自动销毁，零持续帧开销）。
        private func showNukeShockwave(x: Double, y: Double) {
            guard x.isFinite && y.isFinite, let renderer else { return }
            let vp = viewport
            guard vp.width > 0, vp.height > 0 else { return }
            let pt = renderer.camera.toScreen(x: x, y: y, viewport: vp)
            guard pt.x.isFinite && pt.y.isFinite else { return }

            let root = CALayer()
            root.position = CGPoint(x: pt.x, y: pt.y)

            let whiteGold = UIColor(red: 1.0, green: 0.96, blue: 0.80, alpha: 1.0)
            let brightGold = UIColor(red: 0.95, green: 0.76, blue: 0.28, alpha: 1.0)
            let cinnabar = UIColor(red: 0.82, green: 0.22, blue: 0.14, alpha: 1.0)

            // 1. 瞬态白金核爆核心闪光层
            let core = CAShapeLayer()
            let coreR: CGFloat = 30
            core.path = UIBezierPath(ovalIn: CGRect(x: -coreR, y: -coreR, width: coreR * 2, height: coreR * 2)).cgPath
            core.fillColor = whiteGold.withAlphaComponent(0.92).cgColor
            core.strokeColor = brightGold.withAlphaComponent(0.95).cgColor
            core.lineWidth = 2.4

            let coreScale = CABasicAnimation(keyPath: "transform.scale")
            coreScale.fromValue = 0.22
            coreScale.toValue = 2.15
            coreScale.duration = 0.52
            coreScale.timingFunction = CAMediaTimingFunction(name: .easeOut)
            coreScale.isRemovedOnCompletion = false
            coreScale.fillMode = .forwards

            let coreFade = CABasicAnimation(keyPath: "opacity")
            coreFade.fromValue = 0.98
            coreFade.toValue = 0.0
            coreFade.duration = 0.56
            coreFade.timingFunction = CAMediaTimingFunction(name: .easeOut)
            coreFade.isRemovedOnCompletion = false
            coreFade.fillMode = .forwards
            core.add(coreScale, forKey: "coreScale")
            core.add(coreFade, forKey: "coreFade")

            // 2. 主朱砂金冲击波扩散环
            let shock = CAShapeLayer()
            let shockR: CGFloat = 40
            shock.path = UIBezierPath(ovalIn: CGRect(x: -shockR, y: -shockR, width: shockR * 2, height: shockR * 2)).cgPath
            shock.fillColor = cinnabar.withAlphaComponent(0.18).cgColor
            shock.strokeColor = cinnabar.withAlphaComponent(0.95).cgColor
            shock.lineWidth = 3.8

            let shockScale = CABasicAnimation(keyPath: "transform.scale")
            shockScale.fromValue = 0.18
            shockScale.toValue = 3.6
            shockScale.duration = 1.04
            shockScale.timingFunction = CAMediaTimingFunction(name: .easeOut)
            shockScale.isRemovedOnCompletion = false
            shockScale.fillMode = .forwards

            let shockWidth = CABasicAnimation(keyPath: "lineWidth")
            shockWidth.fromValue = 4.2
            shockWidth.toValue = 0.6
            shockWidth.duration = 1.04
            shockWidth.timingFunction = CAMediaTimingFunction(name: .easeOut)
            shockWidth.isRemovedOnCompletion = false
            shockWidth.fillMode = .forwards

            let shockFade = CABasicAnimation(keyPath: "opacity")
            shockFade.fromValue = 0.96
            shockFade.toValue = 0.0
            shockFade.duration = 1.06
            shockFade.timingFunction = CAMediaTimingFunction(name: .easeOut)
            shockFade.isRemovedOnCompletion = false
            shockFade.fillMode = .forwards
            shock.add(shockScale, forKey: "shockScale")
            shock.add(shockWidth, forKey: "shockWidth")
            shock.add(shockFade, forKey: "shockFade")

            // 3. 外层鎏金热浪虚线环
            let outer = CAShapeLayer()
            let outerR: CGFloat = 34
            outer.path = UIBezierPath(ovalIn: CGRect(x: -outerR, y: -outerR, width: outerR * 2, height: outerR * 2)).cgPath
            outer.fillColor = UIColor.clear.cgColor
            outer.strokeColor = brightGold.withAlphaComponent(0.90).cgColor
            outer.lineWidth = 2.0
            outer.lineDashPattern = [7, 4]

            let outerScale = CABasicAnimation(keyPath: "transform.scale")
            outerScale.fromValue = 0.28
            outerScale.toValue = 4.4
            outerScale.duration = 1.08
            outerScale.timingFunction = CAMediaTimingFunction(name: .easeOut)
            outerScale.isRemovedOnCompletion = false
            outerScale.fillMode = .forwards

            let outerFade = CABasicAnimation(keyPath: "opacity")
            outerFade.fromValue = 0.88
            outerFade.toValue = 0.0
            outerFade.duration = 1.08
            outerFade.timingFunction = CAMediaTimingFunction(name: .easeOut)
            outerFade.isRemovedOnCompletion = false
            outerFade.fillMode = .forwards
            outer.add(outerScale, forKey: "outerScale")
            outer.add(outerFade, forKey: "outerFade")

            root.addSublayer(outer)
            root.addSublayer(shock)
            root.addSublayer(core)
            floats.layer.addSublayer(root)

            let waveId = UUID()
            activeNukeWaves.append((id: waveId, layer: root, x: x, y: y))
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.12) { [weak self, weak root] in
                root?.removeFromSuperlayer()
                self?.activeNukeWaves.removeAll { $0.id == waveId }
            }
        }
        private let selection = UISelectionFeedbackGenerator()
        private let impact = UIImpactFeedbackGenerator(style: .light)
        private var lensControlSize = CGSize(width: 56, height: 96)
        private var mountNotified = false
        private var appliedRevealSerial = -1
        private var openingFlight: OpeningCameraFlight?

        init(map: WorldMap, controller: MapController, worldID: UUID) {
            self.map = map; self.controller = controller; self.worldID = worldID
            let picker = CellPicker(map: map)
            self.picker = picker
            seats = SeatLocatorIndex(map: map, picker: picker)
            super.init()
            resetID = controller.resetRequest
            unrollID = controller.unrollRequest
        }

        var mapSize: (width: Double, height: Double) { (Double(map.width), Double(map.height)) }
        var viewport: (width: Double, height: Double) {
            guard let mtk else { return (0, 0) }
            return (Double(mtk.bounds.width), Double(mtk.bounds.height))
        }
        /// From the whole map on screen (地图展开: the chart lies unrolled on its paper) to the closest zoom.
        /// The game opens covering the screen (MapCamera.cover); 1.12 made that the furthest zoom too, and
        /// the map could no longer be unrolled.
        var bounds: ClosedRange<Double> { MapCamera.scaleBounds(map: mapSize, viewport: viewport) }

        func build() -> MapContainerView {
            let containerView = MapContainerView()
            containerView.clipsToBounds = true
            self.container = containerView
            let mtkView = MTKView(frame: .zero, device: MTLCreateSystemDefaultDevice())
            mtkView.clipsToBounds = true
            // Beyond the map: warm antique parchment desk tone (0 GPU cost hardware clear).
            mtkView.clearColor = MTLClearColor(red: 0.875, green: 0.824, blue: 0.735, alpha: 1)
            mtkView.isPaused = true
            mtkView.enableSetNeedsDisplay = true
            // 静止与推演走异步上屏；拖拽/双指缩放/惯性滑行/飞行期间由 syncPresentCameraFrame 切为同事务同步提交，零文字晃动。
            mtkView.presentsWithTransaction = false
            mtkView.preferredFramesPerSecond = Energy.mapFPS(preferred: controller.play.mapFPS, interactive: false)
            mtkView.autoResizeDrawable = true
            mtkView.depthStencilPixelFormat = .depth16Unorm
            mtkView.clearDepth = 1.0
            mtkView.framebufferOnly = true
            // 地图清晰度 (default 2×): on a 3× screen the map (drawn with 4× multisampling) cost more than twice
            // the GPU work for no visible gain; the names and labels above it stay at full resolution.
            mtkView.isUserInteractionEnabled = controller.interactive
            self.mtk = mtkView
            Energy.autoCool = controller.play.autoCool
            syncRenderScale()
            renderer = MapRenderer(view: mtkView, map: map, picker: picker, parchmentURL: Bundle.main.url(forResource: "parchment", withExtension: "jpg", subdirectory: "World"),
                                   unitURL: { Bundle.main.url(forResource: "unit-\($0)", withExtension: "png", subdirectory: "World") })
            let initialReveal = controller.revealNow ?? controller.reveal
            renderer?.setReveal(initialReveal)
            mtkView.delegate = renderer
            renderer?.captureView = mtkView
            effects.badgeSource = renderer?.metalLabels
            if let renderer, renderer.metalLabels != nil {
                renderer.surface.configure(mtkView, beforeEncoding: { [weak self] in
                    self?.consumeGestureForDrawable()
                }) { [weak self] in
                    guard let self else { return false }
                    return self.canPresent && !self.presentationSuspended &&
                        self.controller.isSyncOwner(self, worldID: self.worldID)
                }
            }
            renderer?.onDraw = { [weak self] t, drawSeconds in self?.frameDrawn(t, drawSeconds: drawSeconds) }
            renderer?.onOpeningFrame = { [weak self] timestamp, presented in
                guard let self, self.controller.activeWorldID == self.worldID,
                      self.controller.openingFrame == nil else { return }
                self.controller.openingFrame = (self.worldID, timestamp, presented)
            }
            renderer?.metalLabels?.onGeoLabelsReady = { [weak self] in
                guard let self, self.worldID == self.controller.activeWorldID else { return }
                if self.mapFrozenForSheet {
                    self.sheetCoveredWorldDirty = true
                } else {
                    self.requestAsyncMetalRedraw()
                }
            }
            renderer?.onOutlines = { [weak self] in
                guard let self, self.worldID == self.controller.activeWorldID else { return }
                // Several terrain layers can finish before one draw. Resolve
                // controls against the settlement list of the frame we submit.
                self.pendingOutlineControls = true
                if self.mapFrozenForSheet {
                    self.sheetCoveredWorldDirty = true
                    return
                }
                self.requestAsyncMetalRedraw(force: true)
            }
            let labelsView = MapLabelsView(map: map)
            // v14.0.0：若 MetalLabelRenderer 就绪，国名与城名全部交由纯 GPU 世界空间管线绘制（0.00px 漂移），UIKit 仅保留自定义贴图/贴纸
            labelsView.metalBackendActive = (renderer?.metalLabels != nil)
            self.labels = labelsView
            labelsView.alpha = CGFloat(max(0, min(1, (initialReveal - 0.85) / 0.15)))
            effects.alpha = CGFloat(max(0, min(1, (initialReveal - 0.9) / 0.1)))
            syncTroopVisibility(reveal: initialReveal)
            mtkView.frame = containerView.bounds
            // layoutChanged owns both the view and its drawable. Autoresizing
            // the view first could bypass surface invalidation while paused.
            mtkView.autoresizingMask = []
            mtkView.layer.contentsGravity = .resizeAspectFill
            containerView.addSubview(mtkView)
            // v10.0.0：统一覆盖层三层架构 `overlayHost(硬裁剪) -> overlayOriginView(无变换原点抵消) -> overlayCanvas(固定全屏中心支点 + GPU 仿射矩阵)`
            overlayHost.frame = containerView.bounds
            overlayHost.isUserInteractionEnabled = false; overlayHost.clipsToBounds = true
            overlayOriginView.frame = containerView.bounds
            overlayOriginView.isUserInteractionEnabled = false
            overlayCanvas.bounds = containerView.bounds
            overlayCanvas.center = CGPoint(x: containerView.bounds.midX, y: containerView.bounds.midY)
            overlayCanvas.isUserInteractionEnabled = false
            overlayOriginView.addSubview(overlayCanvas)
            overlayHost.addSubview(overlayOriginView)
            containerView.addSubview(overlayHost)
            // 战争特效在地名之下（地图之上）：交战、围城、攻占、事件印都不盖住国名与城名；
            // 战况飘字与兵力条另放在地名之上；不设 autoresizingMask 以免平移画框时级联触发子视图 layoutSubviews。
            let overlayViews: [UIView] = [effects, labelsView, floats, troops, weather]
            for v in overlayViews {
                v.frame = overlayCanvas.bounds
                v.isUserInteractionEnabled = false; v.clipsToBounds = true
                overlayCanvas.addSubview(v)
            }
            effects.floatHost = floats.layer
            // Sea points for the waves: open-sea cell centres, thinned to a few thousand.
            var spots = [CGPoint]()
            let cells = map.cellCount, stride = max(1, cells / 3000)
            for c in Swift.stride(from: 0, to: cells, by: stride) where !map.isLand(c) && 2 * c + 1 < map.sites.count {
                spots.append(CGPoint(x: CGFloat(map.sites[2 * c]), y: CGFloat(map.sites[2 * c + 1])))
            }
            effects.seaSpots = spots
            syncWaves()
            bindController()
            metrics.font = UIFont(name: "TW-Kai-98_1", size: 13) ?? .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
            metrics.textColor = .white; metrics.backgroundColor = UIColor.black.withAlphaComponent(0.6)
            metrics.numberOfLines = 0; metrics.layer.cornerRadius = InkContrastPolicy.metricsHudCornerRadius; metrics.layer.cornerCurve = .continuous; metrics.layer.masksToBounds = true
            metrics.isHidden = true; metrics.translatesAutoresizingMaskIntoConstraints = false
            containerView.addSubview(metrics)
            NSLayoutConstraint.activate([metrics.trailingAnchor.constraint(lessThanOrEqualTo: containerView.safeAreaLayoutGuide.trailingAnchor, constant: -12),
                                         metrics.leadingAnchor.constraint(equalTo: containerView.safeAreaLayoutGuide.leadingAnchor, constant: 16),
                                         metrics.topAnchor.constraint(equalTo: containerView.safeAreaLayoutGuide.topAnchor, constant: 64)])
            containerView.onLayout = { [weak self] in self?.layoutChanged() }
            containerView.onWindowChange = { [weak self] attached in self?.windowAttachmentChanged(attached) }
            installGestures()
            installThermalObservers()
            for name in [UIScene.willDeactivateNotification, UIScene.didActivateNotification] {
                NotificationCenter.default.addObserver(self, selector: #selector(sceneChanged(_:)), name: name, object: nil)
            }
            return containerView
        }

        /// 将本世界的所有控制回调原子注册到 `MapController`（仅当前活跃 `activeWorldID` 允许接管，绝不被旧视图抢占）。
        func bindController() {
            guard worldID == controller.activeWorldID else { return }
            controller.registerSync(owner: self, worldID: worldID, onRelease: { [weak self] in
                self?.quiesceForWorldSwitch()
            }) { [weak self] in
                self?.sync()
            }
            // A new owner must consume current state even if no value changed.
            controller.scheduleSync()
            controller.registerSeats(seats, owner: self, worldID: worldID)
            controller.onRevealClock = { [weak self] in
                guard let self, self.worldID == self.controller.activeWorldID else { return }
                self.revealStarted()
            }
            controller.onSkipReveal = { [weak self] in
                guard let self, self.worldID == self.controller.activeWorldID, let renderer = self.renderer else { return }
                let target = self.openingFlight?.target ?? self.animation?.to ?? renderer.camera
                self.openingFlight = nil
                self.animation = nil
                renderer.setReveal(1)
                self.labels?.alpha = 1
                self.effects.alpha = 1
                self.syncTroopVisibility(reveal: 1)
                if self.controller.drifting { self.startDrift() }
                if self.viewport.width > 0 && self.viewport.height > 0 {
                    self.set(target, sync: false)
                }
            }
            controller.onHits = { [weak self] hits in
                guard let self, self.worldID == self.controller.activeWorldID, self.controller.play.showBattleFloats,
                      !self.controller.sheetOpen, self.renderer?.portraitOverview.active != true else { return }
                for h in hits {
                    self.effects.float(h.text, worldX: Double(h.x), worldY: Double(h.y), naval: h.naval)
                }
            }
            controller.onSheet = { [weak self] in
                guard let self, self.worldID == self.controller.activeWorldID else { return }
                // A detent may move without changing the map's presentation.
                // An explicit wake with no sheet must always get through.
                if self.sheetThrottled, self.controller.sheetOpen || self.controller.modalOpen,
                   self.mapFrozenForSheet == self.controller.sheetCoversMap { return }
                self.applySheetState()
            }
            controller.cameraInFlight = { [weak self] in self?.animation != nil }
            controller.cameraScale = { [weak self] in
                guard let self, let renderer = self.renderer else { return (0, 0) }
                return (renderer.camera.scale, self.bounds.lowerBound)
            }
            controller.presentSeaWheelProbe = { [weak self] in
                guard let self, self.worldID == self.controller.activeWorldID else { return false }
                let vp = self.viewport
                // Prefer open water by a side edge. Project through the live camera and
                // perform real hit testing, including the phone overview exceptions.
                for inset in [0.08, 0.14, 0.22, 0.32, 0.42] {
                    for fraction in [inset, 1 - inset] {
                        for row in [0, 1, -1, 2, -2, 3, -3, 4, -4] {
                            let point = CGPoint(x: vp.width * fraction, y: vp.height * (0.5 + Double(row) * 0.05))
                            guard let press = self.capturePress(at: point), press.land == nil,
                                  press.harbour == nil, press.nearby == nil,
                                  self.pressProvince(press) == nil else { continue }
                            return self.openWheel(press, province: nil)
                        }
                    }
                }
                return false
            }
            controller.presentWheelProbe = { [weak self] in
                guard let self, self.worldID == self.controller.activeWorldID else { return false }
                let vp = self.viewport
                // 由屏幕中央向外找一个有归属的陆地，避免用海面或地图边缘代替有效手势。
                for ring in 0...9 {
                    for row in -ring...ring {
                        for col in -ring...ring where max(abs(row), abs(col)) == ring {
                            let p = CGPoint(x: vp.width * (0.5 + Double(col) * 0.04),
                                            y: vp.height * (0.5 + Double(row) * 0.04))
                            guard let press = self.capturePress(at:p), press.land != nil,
                                  press.harbour == nil, press.nearby == nil,
                                  let province = self.pressProvince(press),
                                  self.map.meta.provinces.indices.contains(province),
                                  self.map.meta.provinces[province].nation >= 0 else { continue }
                            return self.openWheel(press, province: province)
                        }
                    }
                }
                return false
            }
            controller.onFramingRequest = { [weak self] in
                guard let self, self.worldID == self.controller.activeWorldID else { return }
                self.applyFramingRequests()
            }
            controller.nameFrame = { [weak self] in
                if let ml = self?.renderer?.metalLabels { return ml.nameFrame() }
                return self?.labels?.nameFrame() ?? [:]
            }
            controller.renderer = { [weak self] in self?.renderer }
            controller.onLensFrame = { [weak self] frame in
                guard let self, self.worldID == self.controller.activeWorldID,
                      let view = self.mtk, let labels = self.renderer?.metalLabels else { return }
                let rect = frame.map { view.convert($0, from: nil as UIView?).insetBy(dx: -5, dy: -5) }
                if let frame, frame.size != self.lensControlSize, let renderer = self.renderer {
                    self.lensControlSize = frame.size
                    self.updateLens(for: renderer, viewport: self.viewport)
                }
                guard labels.lensBounds != rect else { return }
                labels.lensBounds = rect
                self.requestAsyncMetalRedraw()
            }
            controller.placed = { [weak self] key in
                // A covered map still holds the previous animation. Let the caller
                // locate the current army or carrier from the live model instead.
                guard let self, !self.armyFrame.deferred,
                      !(self.mapFrozenForSheet || self.controller.sheetCoversMap),
                      let p = self.renderer?.placedSprites().first(where: { $0.sprite.key == key }) else { return nil }
                return (Double(p.x), Double(p.y))
            }
            MapTileStreamer.shared.onTileReady = { [weak self] in
                Task { @MainActor [weak self] in
                    self?.requestAsyncMetalRedraw()
                }
            }
        }

        /// 二级菜单 / 抽屉覆盖状态即时切换：
        /// - `sheetCoversMap`（底部弹窗 ≥62% 或全屏模态）：0ms 立即停止 `CADisplayLink`、`drift`、天气粒子与战争特效，彻底冻结 Metal（0fps 零发热）；
        /// - 半屏抽屉（`sheetOpen && !sheetCoversMap`）：立即停天气粒子与浪花，把后台 Metal 与显示链路限至 12–15fps，为列表保留满帧；
        /// - 抽屉收起（`!sheetOpen`）：立即解冻并一次性刷新期间积压的覆盖层与画布。
        private func applySheetState() {
            guard !presentationSuspended else { sheetSurfaceInvalidated = true; return }
            if sheetSettleWork != nil && !controller.sheetOpen && !controller.modalOpen && !mapFrozenForSheet { return }
            sheetGeneration &+= 1
            sheetSettleWork?.cancel()
            sheetSettleWork = nil
            panelReturn = nil
            appliedFrameRange = nil

            let sheetOrModal = controller.sheetOpen || controller.modalOpen
            if sheetOrModal {
                weather.setPaused(true)
                renderer?.setGPUWeather(seasonPhase: controller.seasonPhase, zones: controller.weatherZones, active: false)
                effects.stopWaves()
                stopDrift()
                sheetThrottled = true

                if controller.sheetCoversMap {
                    interruptGestureTiming()
                    sheetMapRefresh.cancel()
                    if renderer?.surface.isAwaitingFrame == true {
                        renderer?.invalidateSurface()
                        sheetSurfaceInvalidated = true
                    }
                    if redrawOutstanding || needsMotionTail || controller.submittedWorldID != worldID {
                        sheetSurfaceInvalidated = true
                    }
                    if pendingCamera != nil || isFlinging || animation != nil || needsFullLabelUpdate {
                        sheetCoveredCameraDirty = true
                    }
                    mapFrozenForSheet = true
                    effects.setPaused(true)
                    stopFrameLink()
                    if isFlinging {
                        panMotion.stop()
                        settleLabels()
                    }
                    mtk?.isPaused = true
                    mtk?.enableSetNeedsDisplay = false
                    mtk?.presentsWithTransaction = false
                } else {
                    let wasFrozen = mapFrozenForSheet
                    mapFrozenForSheet = false
                    effects.setPaused(false)
                    mtk?.isPaused = true
                    mtk?.enableSetNeedsDisplay = true
                    mtk?.preferredFramesPerSecond = 30
                    if let l = link {
                        pace(l, to: cameraInteractive ? .full : .sheetHalf)
                    }
                    if wasFrozen {
                        recordSheetChanges()
                        let plan = consumeSheetChanges(wasFrozen: wasFrozen)
                        coveredSyncRequested = false
                        if plan.needsImmediateDraw {
                            restoreSheetFrame(skipLabels: plan.skipLabelRelayout)
                        } else {
                            sync()
                        }
                        if contentDemand() != .idle || animation != nil || (controller.revealClock != nil && !controller.revealDone) {
                            startLink()
                            if let l = link { pace(l, to: cameraInteractive ? .full : .sheetHalf) }
                        }
                    }
                }
            } else {
                let wasFrozen = mapFrozenForSheet
                if wasFrozen { recordSheetChanges() }
                let canWait = PanelOpenPolicy.shouldDeferReturnWork(
                    wasCovered: wasFrozen, worldDirty: sheetCoveredWorldDirty,
                    cameraDirty: sheetCoveredCameraDirty, reducedMotion: UIAccessibility.isReduceMotionEnabled)
                let plan = consumeSheetChanges(wasFrozen: wasFrozen)
                mapFrozenForSheet = false
                sheetThrottled = false
                mtk?.isPaused = true
                mtk?.enableSetNeedsDisplay = true
                let restoredFPS = min(DisplayScreenMetrics.maximumFramesPerSecond, Energy.mapFPS(preferred: controller.play.mapFPS, interactive: cameraInteractive))
                mtk?.preferredFramesPerSecond = restoredFPS
                effects.setPaused(false)
                if plan.deferAmbientEffects {
                    deferSheetEffects(checkSync: !plan.needsImmediateDraw && coveredSyncRequested, canWait: canWait)
                }
                coveredSyncRequested = false
                if plan.needsImmediateDraw {
                    restoreSheetFrame(skipLabels: plan.skipLabelRelayout)
                }
                if !plan.deferAmbientEffects {
                    syncWaves(restoring: true)
                    syncWeather(restoring: true)
                }
                if controller.drifting { startDrift() }
                if contentDemand() != .idle || animation != nil || (controller.revealClock != nil && !controller.revealDone) {
                    startLink()
                }
                if let l = link {
                    pace(l, to: cameraInteractive ? .full : .glide)
                }
            }
        }

        private func recordSheetChanges() {
            if controller.worldRevision != shownRevision || controller.editorRevision != shownEditorRevision ||
                controller.weatherRevision != shownWeatherRevision || controller.washEpoch != shownWashEpoch ||
                controller.airRevision != shownAirRevision || controller.encircledRevision != shownEncircledRevision ||
                controller.aiDebugRevision != shownAIDebugRevision || !controller.pendingTerritoryDelta.isEmpty {
                sheetCoveredWorldDirty = true
            }
            if controller.play != appliedPlay || controller.display != renderer?.display ||
                controller.selectedProvince != lastAppearanceKey?.highlight || controller.viewKey != lastAppearanceKey?.view ||
                controller.mode != lastAppearanceKey?.mode || controller.viewLabels != shownViewLabels {
                sheetCoveredWorldDirty = true
            }
            if controller.armies != nil, armyFrame.update(revision: controller.armiesRevision, covered: true,
                                                           snap: controller.snapArmies) == .deferred {
                sheetCoveredWorldDirty = true
            }
            if pendingSheetCameraChange { sheetCoveredCameraDirty = true }
        }

        private var pendingSheetCameraChange: Bool {
            if controller.unrollRequest != unrollID || controller.resetRequest != resetID ||
                controller.replayCameraReturn != nil || animation != nil { return true }
            if let focus = controller.focus, focus.id != focusID { return true }
            if let focus = controller.focusNation, focus.id != focusNationID { return true }
            if let focus = controller.focusPoint, focus.id != focusPointID { return true }
            if let pan = controller.panAboveSheet, pan.id != panAboveSheetID { return true }
            if let spot = controller.spotlight, spot.id != spotlightID { return true }
            if let zoom = controller.zoomRequest, zoom.id != zoomID { return true }
            if let orientation = controller.orientationRequest, orientation.id != orientationID { return true }
            return false
        }

        private func consumeSheetChanges(wasFrozen: Bool) -> StatisticsRead.OpeningBudget.MapResumePlan {
            let plan = StatisticsRead.OpeningBudget.mapResume(
                wasCovered: wasFrozen, worldDirty: sheetCoveredWorldDirty,
                cameraDirty: sheetCoveredCameraDirty, surfaceInvalidated: sheetSurfaceInvalidated)
            sheetCoveredWorldDirty = false
            sheetCoveredCameraDirty = false
            sheetSurfaceInvalidated = false
            return plan
        }

        private func deferSheetEffects(checkSync: Bool, canWait: Bool) {
            let generation = sheetGeneration
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.sheetGeneration == generation, !self.mapFrozenForSheet,
                      !self.presentationSuspended, !self.controller.sheetOpen, !self.controller.modalOpen,
                      self.controller.isSyncOwner(self, worldID: self.worldID) else { return }
                self.panelReturn = nil
                if checkSync { self.sync() }
                guard self.sheetGeneration == generation, !self.mapFrozenForSheet, !self.presentationSuspended else { return }
                self.sheetSettleWork = nil
                self.syncWaves(restoring: true)
                self.syncWeather(restoring: true)
            }
            sheetSettleWork = work
            if canWait, let pending = PanelReturnWork.capture(work, for: controller) {
                panelReturn = pending
                return
            }
            DispatchQueue.main.async(execute: work)
        }

        private func restoreSheetFrame(skipLabels: Bool) {
            guard !restoringSheetFrame, let renderer, let mtk else { return }
            restoringSheetFrame = true
            defer { restoringSheetFrame = false }
            sync()
            guard !mapFrozenForSheet, !presentationSuspended, worldID == controller.activeWorldID else { return }
            if let a = animation, CACurrentMediaTime() - a.start >= a.duration {
                animation = nil
                renderer.camera = a.to
            }
            if mtk.window != nil {
                renderer.pinnedFrameTime = CACurrentMediaTime()
            }
            syncPresentCameraFrame(skipLabels: skipLabels, purePan: false, forceSync: false, fromLayout: false, forceAsyncRedraw: true)
        }

        /// 世界切换前静默本旧视图：立即停掉显示链路、漂移与浪花并释放重型瞬态墨场/拓扑内存，避免与新世界叠加触发真机 Jetsam。
        private func quiesceForWorldSwitch() {
            sheetMapRefresh.cancel()
            controller.isInteracting = false
            sheetSettleWork?.cancel(); sheetSettleWork = nil
            stopFrameLink()
            stopDrift()
            mtk?.presentsWithTransaction = false
            weather.setPaused(true)
            effects.setPaused(true)
            renderer?.releaseHeavyTransientResources()
        }

        @objc private func sceneChanged(_ notification: Notification) {
            guard let scene = notification.object as? UIScene, scene === mtk?.window?.windowScene else { return }
            setPresentationSuspended(notification.name == UIScene.willDeactivateNotification)
        }

        private func windowAttachmentChanged(_ attached: Bool) {
            let state = mtk?.window?.windowScene?.activationState
            setPresentationSuspended(!attached || (state != nil && state != .foregroundActive))
        }

        private func syncMetrics() {
            let active = controller.showMetrics && !presentationSuspended
            if metrics.isHidden == active { metrics.isHidden = !active }
            if PerfLog.setRecording(active, owner: self) {
                stats = FrameStatistics()
                submissionClock.reset()
                lastReport = 0
                renderer?.gestureReadout = nil
                renderer?.sampledGesture = nil
                firstGestureSample = nil
            }
        }

        private func setPresentationSuspended(_ suspended: Bool) {
            guard worldID == controller.activeWorldID, controller.isSyncOwner(self, worldID: worldID) else {
                stopFrameLink()
                stopDrift()
                return
            }
            if suspended && !presentationSuspended { MapRenderer.frameProbe?.segment &+= 1 }
            presentationSuspended = suspended
            syncMetrics()
            if suspended {
                sheetGeneration &+= 1
                sheetSettleWork?.cancel(); sheetSettleWork = nil
                interruptGestureTiming()
                sheetMapRefresh.cancel()
                renderer?.invalidateSurface(release: true)
                mapFrozenForSheet = true
                sheetSurfaceInvalidated = true
                stopFrameLink()
                stopDrift()
                mtk?.presentsWithTransaction = false
                mtk?.enableSetNeedsDisplay = false
                weather.setPaused(true)
                effects.setPaused(true)
                effects.stopWaves()
                if fingerDragging || pendingCamera != nil || isFlinging {
                    let final = pendingCamera
                    panning = false; pinching = false; rotating = false
                    gestureHandoff = GestureHandoff()
                    panMotion.stop()
                    pendingCamera = nil
                    pendingPurePan = false
                    firstGestureSample = nil
                    controller.onMapBrowsing?(false)
                    settleLabels(cameraOverride: final)
                }
            } else {
                applySheetState()
            }
        }

        private func installGestures() {
            guard let mtk else { return }
            let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
            // 保持同一识别器，双指结束后剩余的一指可以接着拖。绘图、框选仍严格单指。
            mapPan = pan
            pan.maximumNumberOfTouches = specialDragMode ? 1 : 2
            let turn = UIRotationGestureRecognizer(target: self, action: #selector(handleTurn(_:)))
            let pinch = UIPinchGestureRecognizer(target: self, action: #selector(handlePinch(_:)))
            let double = UITapGestureRecognizer(target: self, action: #selector(handleDoubleTap(_:)))
            double.numberOfTapsRequired = 2
            let twoFinger = UITapGestureRecognizer(target: self, action: #selector(handleTwoFingerTap(_:)))
            twoFinger.numberOfTouchesRequired = 2
            let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
            tap.require(toFail: double)
            let press = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
            press.minimumPressDuration = 0.24
            press.allowableMovement = 20
            twoFinger.require(toFail: turn)
            for g in [pan, pinch, turn, double, twoFinger, tap, press] as [UIGestureRecognizer] { g.delegate = self; mtk.addGestureRecognizer(g) }
        }

        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            func cameraGesture(_ r: UIGestureRecognizer) -> Bool {
                r is UIPinchGestureRecognizer || r is UIPanGestureRecognizer || r is UIRotationGestureRecognizer
            }
            return cameraGesture(g) && cameraGesture(other)
        }
        private func yieldDirectorToTouch() {
            controller.lastUserTouchTime = CACurrentMediaTime()
            // A covered or suspended view may not consume its queue for more
            // than 12 seconds. Retire exactly the outstanding automatic request.
            if let id = controller.directorFocusID, controller.focusPoint?.id == id { focusPointID = id }
        }
        // The margin belongs to the sheet, never to a province or a sea cell.
        // Use the displayed pose, including pitch and rotation, before any
        // proximity hit (even if a badge would extend beyond the chart).
        private func chartPoint(at p: CGPoint) -> (x: Double, y: Double)? {
            guard let origin = MapPressAnchor(screen: p, camera: camera, viewport: viewport),
                  ScrollMountLayout.contains(x: origin.world.x, y: origin.world.y,
                                             width: map.width, height: map.height) else { return nil }
            return (origin.world.x, origin.world.y)
        }
        private func zoomAnchor(at point: CGPoint) -> CGPoint? {
            guard let press = MapPressAnchor(screen: point, camera: camera, viewport: viewport),
                  let anchor = ScrollMountLayout.zoomAnchor(x: press.world.x, y: press.world.y,
                      width: map.width, height: map.height, scale: camera.scale,
                      viewport: SIMD2(Float(viewport.width), Float(viewport.height)), decorated: controller.display.scrollMount ?? controller.display.darkEdges) else { return nil }
            let p = camera.toScreen(x: anchor.x, y: anchor.y, viewport: viewport)
            return CGPoint(x: p.x, y: p.y)
        }
        // Only a live reveal of this already-presented world accepts browsing.
        // The cover, generation, archive checks and the screenshot tour stay locked.
        private var canBrowseOpening: Bool {
            controller.revealClock != nil && controller.openingFrame?.id == worldID
                && worldID == controller.activeWorldID && !ShotTour.on && !controller.drifting
                && !specialDragMode && !controller.replayLocked && canPresent
        }

        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            if controller.interactive { return true }
            guard canBrowseOpening, g is UIPanGestureRecognizer || g is UIPinchGestureRecognizer else { return false }
            // A recognised drag keeps the visible pose. Only the top Skip button
            // goes to the planned landing. Drop the route before the skip callback.
            openingFlight = nil
            stopMotion()
            controller.skipReveal()
            controller.interactive = true
            return true
        }

        func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            if !controller.interactive {
                return canBrowseOpening && (g is UIPanGestureRecognizer || g is UIPinchGestureRecognizer)
            }
            // Continuous camera gestures can span the two blank leaves on a
            // portrait phone. Editing and picking must start on the actual map.
            let editing = g is UIPanGestureRecognizer &&
                (controller.terrainBrush || controller.paintNation != nil || controller.boxSelecting)
            if let tap = g as? UITapGestureRecognizer, tap.numberOfTapsRequired == 2 {
                guard let mtk, zoomAnchor(at: touch.location(in: mtk)) != nil else { return false }
            } else if editing || g is UITapGestureRecognizer || g is UIRotationGestureRecognizer {
                guard let mtk, chartPoint(at: touch.location(in: mtk)) != nil else { return false }
            }
            if g is UILongPressGestureRecognizer, g.state == .possible, let mtk {
                pressStart = capturePress(at:touch.location(in:mtk))
                guard pressStart != nil else { return false }
            }
            // Any new touch stops a fling or a camera animation, as in Maps, and defers director cruise.
            yieldDirectorToTouch()
            let wasMovingOverlay = isFlinging || animation != nil || overlayCanvas.transform != .identity
            stopMotion()
            if wasMovingOverlay && !fingerDragging {
                settleLabels()
            }
            return true
        }

        // MARK: camera

        private func layoutChanged() {
            guard worldID == controller.activeWorldID, let container, let mtk else { return }
            let b = container.bounds
            guard let renderer, b.width.isFinite, b.height.isFinite, b.width > 0, b.height > 0 else { return }
            let sizeChanged = mtk.frame != b || lastOverlayFullBounds != b
            let needsCameraLayout = sizeChanged || !placed || !cameraInteractive
            if sizeChanged {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                if mtk.frame != b {
                    renderer.invalidateSurface()
                    if mapFrozenForSheet { sheetSurfaceInvalidated = true }
                    mtk.frame = b
                    pendingViewport = b.size
                    // A draw requested during layout can be consumed by the
                    // outgoing transaction. Wake once after layout, even when
                    // the paused map has no display link or moving units.
                    DispatchQueue.main.async { [weak self] in
                        guard let self, self.pendingViewport == b.size, self.canPresent,
                              self.mtk?.bounds.size == b.size,
                              self.controller.isSyncOwner(self, worldID: self.worldID) else { return }
                        self.requestAsyncMetalRedraw(force: true)
                    }
                }
                renderer.surface.resizeIfIdle(mtk)
                lastOverlayFullBounds = b
                overlayCanvas.transform = .identity
                overlayAnchorCamera = nil
                overlayHost.layer.mask = nil
                overlayMaskAttached = false
                if overlayHost.frame != b { overlayHost.frame = b }
                if overlayOriginView.frame != b { overlayOriginView.frame = b }
                overlayCanvas.bounds = b
                overlayCanvas.center = CGPoint(x: b.midX, y: b.midY)
                lastClipMaskRect = .null
                if effects.frame != b { effects.frame = b }
                if let labels, labels.frame != b { labels.frame = b }
                if floats.frame != b { floats.frame = b }
                if troops.frame != b { troops.frame = b }
                if weather.frame != b { weather.frame = b }
                CATransaction.commit()
            }
            if !placed {
                // 开卷前直接摆好落点，若开局飞行时钟已在运行则首帧直接从全景起飞，杜绝先闪放大再回跳全景。
                if let site = controller.takeOpeningSite(for: worldID) {
                    renderer.camera = ScenarioOpeningFocus.camera(at: site, map: mapSize, viewport: viewport)
                } else {
                    renderer.camera = MapCamera.opening(for: map, viewport: viewport)
                }
                placed = true
                if let c = controller.revealClock, c.push, !controller.revealDone {
                    prepareOpeningFlight()
                    if let flight = openingFlight {
                        let startStage = controller.revealNow ?? c.from
                        renderer.camera = flight.sample(startStage)
                    }
                }
            }
            // UIKit can lay out a metrics label or another sibling mid-flight.
            // Only a new viewport should interrupt the moving canvas with a full layout.
            if mapFrozenForSheet {
                if sizeChanged { sheetCoveredCameraDirty = true }
            } else if needsCameraLayout {
                set(renderer.camera, fromLayout: true)
            }
            applyFramingRequests()
            if !mountNotified {
                mountNotified = true
                bindController()
                controller.mapMountToken &+= 1
                controller.onMapMounted?()
                controller.scheduleSync()
            }
            if controller.revealClock != nil && !controller.revealDone && appliedRevealSerial != controller.revealClockSerial {
                // 严禁在 UIView.layoutSubviews() 内同步重入修改子视图 frame 与起动动画，延至下个 RunLoop 安全起动开卷。
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.worldID == self.controller.activeWorldID,
                          self.controller.revealClock != nil, !self.controller.revealDone,
                          self.appliedRevealSerial != self.controller.revealClockSerial else { return }
                    self.revealStarted()
                }
            }
        }
        private func syncTroopVisibility(reveal: Float) {
            let allow = reveal >= 0.99 && (controller.play.showArmies || controller.replayLocked) && controller.play.showTroopBars
            troops.alpha = allow ? 1 : 0
            troops.isHidden = !allow
            if !allow && !troops.isEmpty {
                troops.clear()
            }
        }
        private func requestAsyncMetalRedraw(force: Bool = false) {
            guard let mtk, !mapFrozenForSheet else {
                if mapFrozenForSheet { sheetSurfaceInvalidated = true }
                return
            }
            redrawOutstanding = true
            if controller.sheetOpen {
                switch sheetMapRefresh.request(now: CACurrentMediaTime(),
                                               force: force || cameraInteractive, hot: Energy.hot) {
                case .draw: break
                case .scheduled: return
                case let .schedule(ticket, delay):
                    DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                        guard let self, self.sheetMapRefresh.consume(ticket), self.canPresent,
                              self.controller.isSyncOwner(self, worldID: self.worldID) else { return }
                        self.requestAsyncMetalRedraw(force: true)
                    }
                    return
                }
            } else {
                sheetMapRefresh.cancel()
            }
            // The pending drawable will sample the latest pose, troop data and
            // effects together. Skip a second UIKit draw for that same frame.
            if !isDrawingInline, let renderer, renderer.metalLabels != nil,
               renderer.surface.joinCurrentFrame(in: mtk) { return }
            if !mtk.enableSetNeedsDisplay && !isDrawingInline { mtk.enableSetNeedsDisplay = true }
            mtk.setNeedsDisplay()
        }
        private func scheduleClearPresentsWithTransactionIfIdle() {
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.cameraMoving else { return }
                if let mtk = self.mtk {
                    if mtk.presentsWithTransaction { mtk.presentsWithTransaction = false }
                    if !mtk.enableSetNeedsDisplay { mtk.enableSetNeedsDisplay = true }
                }
            }
        }
        /// v10.0.0：纯硬件矩形裁剪 + 无变换原点抵消容器 `overlayOriginView`，让 `overlayCanvas` 的 bounds/center 恒定不变，
        /// 拖拽缩放施加 `overlayCanvas.transform` 时支点零偏移，彻底消除边缘露出或缩放时的文字整体晃动！
        private func updateOverlayClipMask(clipRect: CGRect, fullBounds: CGRect) {
            // The map usually fills the same rectangle for the entire flight.
            // Avoid even querying three UIView geometries unless a clip edge moves.
            guard overlayMaskAttached || clipRect != lastClipMaskRect || fullBounds != lastClipCanvasBounds else { return }
            lastClipCanvasBounds = fullBounds
            if overlayMaskAttached || overlayHost.layer.mask != nil {
                overlayHost.layer.mask = nil
                overlayMaskAttached = false
            }
            if overlayHost.frame != clipRect {
                overlayHost.frame = clipRect
            }
            let originFrame = CGRect(x: -clipRect.minX, y: -clipRect.minY, width: fullBounds.width, height: fullBounds.height)
            if overlayOriginView.frame != originFrame {
                overlayOriginView.frame = originFrame
            }
            let canvasCenter = CGPoint(x: fullBounds.midX, y: fullBounds.midY)
            if overlayCanvas.bounds != fullBounds {
                overlayCanvas.bounds = fullBounds
            }
            if overlayCanvas.center != canvasCenter {
                overlayCanvas.center = canvasCenter
            }
            lastClipMaskRect = clipRect
        }
        /// The canvas only contains labels near its last layout. A valid affine
        /// transform alone cannot reveal a distant label that was never laid out.
        private func canReuseOverlay(_ t: MapOverlayProjection.Transform, viewport: CGSize) -> Bool {
            let limit = min(120, Double(min(viewport.width, viewport.height)) * 0.25)
            // Zooming out also exposes content outside the previous canvas.
            let gapX = max(0, 1 - t.a) * Double(viewport.width) * 0.5
            let gapY = max(0, 1 - t.d) * Double(viewport.height) * 0.5
            return abs(t.tx) + gapX <= limit && abs(t.ty) + gapY <= limit
        }
        private func needsBattleSelection(camera: MapCamera, viewport: CGSize) -> Bool {
            guard let old = battleViewport else { return true }
            if camera == old.camera && viewport == old.size { return false }
            guard old.camera.isValid, old.size.width > 0, old.size.height > 0 else { return true }
            // A short pan can move a previously unselected contact into the centre.
            // Re-rank crowded layers once at rest, not on each pinch sample.
            if !controller.isInteracting && !controller.drifting && !panning && !pinching &&
                !rotating && !isFlinging && animation == nil &&
                (shownEffects.battles.count > 8 || shownEffects.sieges.count > 8 ||
                 shownEffects.blockades.count > 6 || shownEffects.landings.count > 4) {
                return true
            }
            let now = (width: Double(viewport.width), height: Double(viewport.height))
            let then = (width: Double(old.size.width), height: Double(old.size.height))
            // EffectsView.set keeps a 120-point margin. Project the four new
            // corners back into that selection, including heading and pitch.
            for corner in 0..<4 {
                let world = camera.toWorld(x: corner & 1 == 0 ? 0 : now.width,
                                           y: corner & 2 == 0 ? 0 : now.height, viewport: now)
                let p = old.camera.toScreen(x: world.x, y: world.y, viewport: then)
                if p.x <= -120 || p.x >= then.width + 120 || p.y <= -120 || p.y >= then.height + 120 {
                    return true
                }
            }
            return false
        }
        // 只在换档时清理旧命中和动画。专题、编辑、框选或指定目标时仍须看见完整布局。
        private func syncOverview(_ renderer: MapRenderer, size: CGSize) -> Bool {
            let inspecting = controller.editorMap != nil || controller.replayLocked ||
                (controller.mode != .political && controller.mode != .terrain) ||
                !controller.viewKey.isEmpty || controller.viewFills != nil || controller.viewLabels != nil ||
                controller.display.legendDensity == "detailed" || controller.display.aiDebugOverlay == true ||
                controller.boxSelecting || controller.marchingFleet != nil || controller.marchingArmy != nil ||
                controller.pickPrompt != nil || controller.placingArmy
            let hud = controller.labelHUD
            let hudChanged = (labels?.labelHUD ?? hud) != hud || (renderer.metalLabels?.labelHUD ?? hud) != hud
            if hudChanged {
                labels?.labelHUD = hud
                renderer.metalLabels?.labelHUD = hud
                renderer.metalLabels?.refreshAnnotationHUD(viewport: size)
                effects.reconcileFloatsForHUD()
            }
            renderer.groupsOrdinaryUnits = !inspecting
            let next = renderer.portraitOverview.resolved(width: Double(size.width), height: Double(size.height),
                mapWidth: mapSize.width, mapHeight: mapSize.height, scale: renderer.camera.scale,
                inspecting: inspecting, minimal: controller.display.legendDensity == "minimal")
            guard next != renderer.portraitOverview || hudChanged else { return false }
            let combatChanged = next.active != renderer.portraitOverview.active
            renderer.portraitOverview = next
            labels?.portraitOverview = next
            if combatChanged {
                floats.isHidden = next.active
                effects.showCombatStatus = !next.active && (controller.replayLocked ? controller.replayShowFX : controller.play.showArmies)
                effects.showArrows = !next.active && shownWarArrows
                installGPUCombat(renderer)
                layoutBattleEffects(camera: renderer.camera, viewport: size, changed: true)
            }
            overlayAnchorCamera = nil
            lastOverlayCamera = nil
            needsFullLabelUpdate = true
            return true
        }
        private func installGPUCombat(_ renderer: MapRenderer) {
            var source = shownEffects
            if !effects.showWarSmoke { source.battles = [] }
            if !effects.showSiegeBurn { source.sieges = [] }
            if !effects.showPortBlockadeFX { source.blockades = [] }
            let frame = combatLens.install(source, encircled: controller.encircledPoints,
                camera: renderer.camera, viewport: mtk?.bounds.size ?? .zero,
                enabled: shownBattleFX && effects.showCombatStatus)
            let arrows = battleArrows.update(shownWarArrows && !renderer.portraitOverview.active ? shownEffects.arrows : [],
                camera: renderer.camera, viewport: mtk?.bounds.size ?? .zero,
                military: controller.viewKey == "military", changed: true, settled: true, protecting: controller.route)
            renderer.setGPUWarFrame(frame, arrows: arrows ?? [])
        }
        private func layoutBattleEffects(camera: MapCamera, viewport: CGSize, changed: Bool = false) {
            // Reposition before selection so a deferred update uses the camera
            // at the destination. Only persistent layers need a new selection
            // after a long flight. Events retain their original IDs and expiry.
            effects.update(camera: camera, viewport: viewport)
            let localized = !shownEffects.battles.isEmpty || !shownEffects.sieges.isEmpty ||
                !shownEffects.blockades.isEmpty || !shownEffects.landings.isEmpty ||
                (shownWarArrows && !EffectsView.useMetalCoreFX && !shownEffects.arrows.isEmpty)
            if changed || (effects.showCombatStatus && localized && needsBattleSelection(camera: camera, viewport: viewport)) {
                effects.set(shownEffects)
                battleViewport = (camera, viewport)
            }
        }
        private func applyOverlays(skipLabels: Bool, purePan: Bool, fastGesture: Bool, camera clamped: MapCamera, viewport vpSize: CGSize, clipRect: CGRect, fullBounds: CGRect) {
            guard let renderer else { return }
            let resized = lastOverlayFullBounds != fullBounds
            if resized {
                lastOverlayFullBounds = fullBounds
                overlayCanvas.transform = .identity
                overlayAnchorCamera = nil
                if effects.frame != fullBounds { effects.frame = fullBounds }
                if let labels, labels.frame != fullBounds { labels.frame = fullBounds }
                if floats.frame != fullBounds { floats.frame = fullBounds }
                if troops.frame != fullBounds { troops.frame = fullBounds }
                if weather.frame != fullBounds { weather.frame = fullBounds }
            }
            updateOverlayClipMask(clipRect: clipRect, fullBounds: fullBounds)

            // 以最后一次实际排布为基准，连续俯仰时也保持世界点与画布同位。
            // 旋转、尺寸变化及松手精排仍走下面的完整布局。
            if fastGesture && !skipLabels, !resized,
               let anchor = overlayAnchorCamera ?? lastOverlayCamera,
               let t = MapOverlayProjection.transform(from: anchor, to: clamped),
               canReuseOverlay(t, viewport: vpSize) {
                overlayAnchorCamera = anchor
                overlayCanvas.transform = CGAffineTransform(a: CGFloat(t.a), b: CGFloat(t.b),
                                                            c: CGFloat(t.c), d: CGFloat(t.d),
                                                            tx: CGFloat(t.tx), ty: CGFloat(t.ty))
                needsFullLabelUpdate = true
                return
            }

            if overlayCanvas.transform != .identity {
                overlayCanvas.transform = .identity
            }
            overlayAnchorCamera = fastGesture ? clamped : nil
            lastOverlayCamera = clamped

            if !skipLabels { needsFullLabelUpdate = fastGesture }
            if !skipLabels, let labels, labels.alpha > 0.01 {
                if purePan && !fastGesture && !resized {
                    labels.repositionVisible(camera: clamped, viewport: vpSize, mapRect: clipRect)
                    needsFullLabelUpdate = true
                } else {
                    labels.update(camera: clamped, viewport: vpSize, mapRect: clipRect)
                }
            }
            if !skipLabels && effects.alpha > 0.01 {
                layoutBattleEffects(camera: clamped, viewport: vpSize)
            }
            if !skipLabels && renderer.reveal >= 0.99 {
                updateTroops(fastPan: purePan)
                syncWeather(purePan: purePan)
            } else if renderer.reveal < 0.99 {
                syncTroopVisibility(reveal: renderer.reveal)
            }
            placeSpot()
        }
        /// Metal 文字与地图在同一帧绘制，移动中限制在途帧数。
        /// UIKit 文字仍需同事务提交，避免屏幕上的地名与地点分离。
        private func syncPresentCameraFrame(skipLabels: Bool, purePan: Bool = false, forceSync: Bool = false, fromLayout: Bool = false, forceAsyncRedraw: Bool = false) {
            guard let renderer, let mtk else { return }
            let vpSize = mtk.bounds.size
            guard vpSize.width.isFinite, vpSize.height.isFinite, vpSize.width > 0, vpSize.height > 0 else { return }
            let clamped = renderer.camera
            let isRevealing = renderer.reveal < 0.99
            let revealingMotion = openingFlight != nil && renderer.reveal < OpeningCameraFlight.settled
            let changedOverview = !mapFrozenForSheet && !isRevealing && syncOverview(renderer, size: vpSize)
            // The overlay canvas may be moving as a single layer. Metal still follows this frame's camera.
            if !mapFrozenForSheet && !isRevealing, let next = combatLens.move(camera: clamped, viewport: vpSize) {
                renderer.setGPUEffects(next.effects, encircledPoints: next.encircled)
            }
            let clipRect = mapScreenRect(camera: clamped, viewport: vpSize)
            let fullBounds = CGRect(origin: .zero, size: vpSize)
            let activelyMoving = panning || pinching || rotating || isFlinging || animation != nil || revealingMotion
            let fastGesture = activelyMoving && !fromLayout && !forceSync
            if !mapFrozenForSheet && !isRevealing, shownWarArrows, !renderer.portraitOverview.active,
               !shownEffects.arrows.isEmpty,
               let selected = battleArrows.update(shownEffects.arrows, camera: clamped, viewport: vpSize,
                   military: controller.viewKey == "military", changed: false, settled: !activelyMoving, protecting: controller.route) {
                renderer.setGPUArrows(selected)
            }
            let pureMetalLabels = (renderer.metalLabels != nil)
            let wantsAtomicDraw = !pureMetalLabels && !mapFrozenForSheet && (activelyMoving || forceSync) && !fromLayout && mtk.window != nil && !isDrawingInline

            renderer.metalLabels?.isInteracting = fastGesture
            labels?.setInteracting(fastGesture)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            applyOverlays(skipLabels: skipLabels && !changedOverview, purePan: purePan && !changedOverview,
                          fastGesture: fastGesture && !changedOverview, camera: clamped, viewport: vpSize,
                          clipRect: clipRect, fullBounds: fullBounds)
            if wantsAtomicDraw {
                if mtk.enableSetNeedsDisplay { mtk.enableSetNeedsDisplay = false }
                if !mtk.presentsWithTransaction { mtk.presentsWithTransaction = true }
                isDrawingInline = true
                mtk.draw()
                isDrawingInline = false
            } else {
                if !mtk.enableSetNeedsDisplay { mtk.enableSetNeedsDisplay = true }
                if mtk.presentsWithTransaction { mtk.presentsWithTransaction = false }
            }
            CATransaction.commit()

            if !mapFrozenForSheet && !wantsAtomicDraw && !preparingDrawable {
                requestAsyncMetalRedraw(force: pureMetalLabels || cameraMoving || forceSync || forceAsyncRedraw)
            }
            if !cameraMoving && mtk.presentsWithTransaction {
                scheduleClearPresentsWithTransactionIfIdle()
            }
        }
        /// 手势、惯性滑行或飞行动画收尾：单次原子 CATransaction 归零 GPU 变换矩阵并补齐全部延迟刷新（零双算、零回跳）。
        private func refreshOutlineControls() {
            guard pendingOutlineControls, canPresent, let renderer else { return }
            pendingOutlineControls = false
            if renderer.camera.scale > 8 {
                updateLens(for: renderer, viewport: viewport)
            }
            if spot?.pendingSeat != nil, renderer.settlementLayout != nil { placeSpot() }
        }

        private func updateLens(for renderer: MapRenderer, viewport vp: (width: Double, height: Double)) {
            // A gesture may have already consumed this placement before draw.
            if spot?.pendingSeat == nil { pendingOutlineControls = false }
            let lens = renderer.camera
            let sites = renderer.lensSettlements(camera: lens, viewport: vp)
            let current = controller.lens.offset
            // Keep the controls under the finger until the camera settles.
            let offset = controller.isInteracting ? current : MapLensPlacement.offset(
                camera: lens, viewport: vp, sites: sites, controls: lensControlSize, previous: current)
            controller.lens.update(visible: lens.pitch > 0.005 || abs(lens.heading) > 0.001,
                                   palace: !sites.isEmpty, offset: offset)
        }

        private func settleLabels(cameraOverride: MapCamera? = nil) {
            // A stopped finger can already have put the link to sleep. Commit the sharp frame here.
            let endedGesture = controller.isInteracting
            if endedGesture { yieldDirectorToTouch() }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            defer { CATransaction.commit() }
            // sync() checks the actual canvas transform. Reset it before consuming
            // the deferred state, even when a paused world will never tick again.
            let wasTransformed = overlayCanvas.transform != .identity
            if wasTransformed { overlayCanvas.transform = .identity }
            controller.isInteracting = false
            renderer?.metalLabels?.isInteracting = false
            labels?.setInteracting(false)
            overlayAnchorCamera = nil
            let hadDeferred = deferredWorldUpdate || deferredEffectsUpdate || deferredViewLabelsUpdate || deferredTroopsUpdate
            if hadDeferred {
                deferredWorldUpdate = false
                deferredEffectsUpdate = false
                deferredViewLabelsUpdate = false
                deferredTroopsUpdate = false
            }
            if let override = cameraOverride, override != camera {
                if let renderer, let mtk {
                    let vpSize = mtk.bounds.size
                    if vpSize.width > 0 && vpSize.height > 0 {
                        let vp = (width: Double(vpSize.width), height: Double(vpSize.height))
                        let b = MapCamera.scaleBounds(map: mapSize, viewport: vp)
                        var c = override.isValid ? override : camera
                        c.scale = min(b.upperBound, max(b.lowerBound, c.scale))
                        renderer.camera = framedCamera(c, viewport: vpSize, fitScale: b.lowerBound)
                    }
                }
            }
            // A paused map can go straight to sleep on lift-off. Apply a
            // matured thermal change here or arm only its remaining delay.
            let scaleChanged = !mapFrozenForSheet && thermalScalePolicy.recheckAt != nil && syncRenderScale()
            if hadDeferred { sync() }
            if let renderer, !mapFrozenForSheet {
                updateLens(for: renderer, viewport: viewport)
            }
            if !mapFrozenForSheet && (scaleChanged || endedGesture || wasTransformed || needsFullLabelUpdate || hadDeferred || lastOverlayCamera != camera) {
                syncPresentCameraFrame(skipLabels: false, purePan: false, forceSync: true)
            }
            if !mapFrozenForSheet && !controller.highSpeed {
                syncWeather()
            }
            scheduleClearPresentsWithTransactionIfIdle()
            controller.onInteractionEnded?()
            if controller.drifting { startDrift() }
        }
        private func framedCamera(_ camera: MapCamera, viewport size: CGSize, fitScale: Double) -> MapCamera {
            let width = Double(size.width), height = Double(size.height)
            var result = camera.clamped(map: mapSize, viewport: (width, height), margin: pageMargin(at: camera.scale))
            let weight = result.portraitFrameWeight(viewport: size, mapWidth: mapSize.width, fitScale: fitScale)
            guard weight > 0 else { return result }
            // 使用按屏幕尺寸确定的基准顶底留白，避免点选部队微操条、天气条或顶部提示开关时背景地图上下跳动。
            let metrics = PortraitFramePolicy.chromeMetrics(width: size.width, height: size.height, wars: 0, dateChars: 10)
            let shift = PortraitFramePolicy.portraitOpticalCenterShift(viewportHeight: Float(height),
                topClearance: Float(metrics.topClearance), bottomClearance: Float(metrics.bottomClearance),
                scale: Float(result.scale), overviewActive: true)
            let room = (height - mapSize.height * result.scale) * 0.5 - 4
            let topRoom = max(0, room - Double(metrics.topClearance)) / result.scale
            let bottomRoom = max(0, room - Double(metrics.bottomClearance)) / result.scale
            result.centerY = mapSize.height * 0.5 + min(topRoom, max(-bottomRoom, Double(shift))) * weight
            return result
        }

        private func set(_ camera: MapCamera, sync: Bool = false, skipLabels: Bool = false, fastPan: Bool = false, fromLayout: Bool = false) {
            guard let renderer, let mtk else { return }
            let vpSize = mtk.bounds.size
            guard vpSize.width.isFinite, vpSize.height.isFinite, vpSize.width > 0, vpSize.height > 0 else { return }
            let vp = (width: Double(vpSize.width), height: Double(vpSize.height))
            let b = MapCamera.scaleBounds(map: mapSize, viewport: vp)
            let prevCam = renderer.camera
            var c = camera.isValid ? camera : MapCamera.cover(map: mapSize, viewport: vp)
            c.scale = min(b.upperBound, max(b.lowerBound, c.scale))
            let clamped = framedCamera(c, viewport: vpSize, fitScale: b.lowerBound)
            renderer.camera = clamped
            if panelReturn != nil, prevCam != clamped { panelReturn?.finish() }
            if renderer.reveal >= 0.99 {
                updateLens(for: renderer, viewport: vp)
            }
            if mapFrozenForSheet {
                if prevCam != clamped { sheetCoveredCameraDirty = true }
                return
            }
            if mtk.window != nil {
                renderer.pinnedFrameTime = CACurrentMediaTime()
            }
            let purePan = (fastPan || panning) && prevCam.basis == clamped.basis && abs(prevCam.scale - clamped.scale) < 1e-6
            syncPresentCameraFrame(skipLabels: skipLabels, purePan: purePan, forceSync: sync, fromLayout: fromLayout)
        }
        private func updateTroops(fastPan: Bool = false) {
            guard let renderer, let mtk else { return }
            let allow = renderer.reveal >= 0.99 && (controller.play.showArmies || controller.replayLocked) && controller.play.showTroopBars
            if appliedTroopsRevision != controller.troopsRevision {
                appliedTroopsRevision = controller.troopsRevision
                troops.texts = controller.troopTexts
                troops.ratios = controller.troopRatios
                troops.colors = controller.troopBarColors
                // v14.0.0：同步给 MetalLabelRenderer，由 GPU 同帧零延迟绘制兵力牌
                renderer.troopBadgeTexts = controller.troopTexts
                renderer.troopBadgeRatios = controller.troopRatios
                renderer.troopBadgeColors = controller.troopBarColors
                renderer.garrisons = controller.garrisons
            }
            renderer.showTroopBadges = allow
            if renderer.metalLabels != nil {
                // GPU 军牌已完全接管，关闭 UIKit CALayer 兵力条消除主线程每帧 churn 与滑屏滞后
                troops.alpha = 0
                troops.isHidden = true
                if !troops.isEmpty { troops.clear() }
                return
            }
            guard allow else {
                troops.alpha = 0
                troops.isHidden = true
                if !troops.isEmpty { troops.clear() }
                return
            }
            if !troops.shows(renderer.camera) {
                if !troops.isEmpty { troops.clear() }
                return
            }
            if troops.alpha != 1 { troops.alpha = 1 }
            if troops.isHidden { troops.isHidden = false }
            _ = fastPan
            let placed = renderer.placedSprites()
            let visible = placed.filter {
                renderer.showsMarker($0.sprite) && (controller.viewKey == "military" || $0.sprite.selected || $0.sprite.fighting)
            }
            troops.update(visible, camera: renderer.camera, viewport: mtk.bounds.size, spread: renderer.spread)
        }
        private var camera: MapCamera { renderer?.camera ?? MapCamera(centerX: 0, centerY: 0, scale: 1) }

        private var boxStart: CGPoint?
        private lazy var boxLayer: CAShapeLayer = {
            let l = CAShapeLayer()
            l.fillColor = UIColor(red: 0.706, green: 0.255, blue: 0.18, alpha: 0.10).cgColor
            l.strokeColor = UIColor(red: 0.706, green: 0.255, blue: 0.18, alpha: 0.9).cgColor
            l.lineWidth = 1.5; l.lineDashPattern = [6, 4]
            mtk?.superview?.layer.addSublayer(l)
            return l
        }()
        /// RTS box selection: the armies inside the box, of the state that has the most of them.
        private func boxSelect(_ g: UIPanGestureRecognizer) {
            guard let mtk else { return }
            let p = g.location(in: mtk)
            guard chartPoint(at: p) != nil, g.state != .cancelled, g.state != .failed else {
                boxLayer.path = nil
                if g.state != .changed { boxStart = nil }
                return
            }
            switch g.state {
            case .began: boxStart = p
            case .changed:
                if let s = boxStart, s.x.isFinite, s.y.isFinite {
                    boxLayer.path = UIBezierPath(rect: CGRect(x: min(s.x, p.x), y: min(s.y, p.y), width: abs(p.x - s.x), height: abs(p.y - s.y))).cgPath
                }
            default:
                boxLayer.path = nil
                guard let s = boxStart, let armies = controller.armies else { boxStart = nil; return }
                let rect = CGRect(x: min(s.x, p.x), y: min(s.y, p.y), width: abs(p.x - s.x), height: abs(p.y - s.y)).insetBy(dx: -10, dy: -10)
                let rendered = renderer?.renderedArmies(in: rect) ?? []
                let inside = armies.filter { $0.army >= 0 && rendered.contains($0.key) }
                var count = [Int: Int](); for a in inside { count[a.nation, default: 0] += 1 }
                let nation = count.max { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key }?.key
                let picked = inside.filter { $0.nation == nation }
                controller.groupArmyIds = picked.map(\.key)
                controller.groupArmies = picked.map(\.army)
                controller.boxSelecting = false
                boxStart = nil
                if !controller.groupArmies.isEmpty { selection.selectionChanged() }
            }
        }
        private var lastPainted: Int?
        private lazy var brushRing: CAShapeLayer = {
            let l = CAShapeLayer(); l.fillColor = UIColor(white: 1, alpha: 0.12).cgColor
            l.strokeColor = UIColor(red: 0.706, green: 0.255, blue: 0.18, alpha: 0.9).cgColor; l.lineWidth = 1.5; l.lineDashPattern = [4, 3]
            mtk?.layer.addSublayer(l); return l
        }()
        private func showBrush(at p: CGPoint?) {
            guard let p, p.x.isFinite, p.y.isFinite else { brushRing.isHidden = true; return }
            let r = CGFloat(max(1, controller.brushRadius * camera.scale))
            guard r.isFinite else { brushRing.isHidden = true; return }
            CATransaction.begin(); CATransaction.setDisableActions(true)
            brushRing.isHidden = false; brushRing.path = UIBezierPath(ovalIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)).cgPath
            CATransaction.commit()
        }
        private var specialDragMode: Bool {
            controller.terrainBrush || controller.paintNation != nil || controller.boxSelecting
        }
        private func interruptGestureTiming() {
            firstGestureSample = nil
            renderer?.surface.clearGestureWait()
            renderer?.sampledGesture = nil
            renderer?.gestureReadout?.interrupt()
        }
        private func sampleGesture() {
            guard renderer?.gestureReadout != nil || MapRenderer.frameProbe != nil else { return }
            if firstGestureSample == nil { firstGestureSample = CACurrentMediaTime() }
        }
        private func commitGestureSample() {
            if let sample = firstGestureSample { renderer?.recordGesture(sample) }
            firstGestureSample = nil
        }
        private func beginCameraGesture() {
            guard !fingerDragging else { return }
            interruptGestureTiming()
            stopMotion()
            gestureHandoff = GestureHandoff()
            controller.isInteracting = true
            controller.onMapBrowsing?(true)
        }

        /// Keep the last pending pose and the same label transaction through
        /// pinch → single-finger pan → glide. Only the final recognizer can land.
        private func finishCameraGesture(cancelled: Bool, nativeVelocity: CGPoint = .zero) {
            if cancelled { gestureHandoff.cancel() }
            guard !fingerDragging else { return }
            controller.onMapBrowsing?(false)
            let final = pendingCamera
            pendingCamera = nil
            pendingPurePan = false
            commitGestureSample()
            let now = CACurrentMediaTime()
            let pose = final ?? camera
            let release = gestureHandoff.finish(nativeVelocity: nativeVelocity, at: now,
                heading: pose.heading, tabletop: usesTabletop && pose.scale >= 6,
                reduceMotion: UIAccessibility.isReduceMotionEnabled || !canPresent)
            // A focus command can arrive between the last sample and lift-off.
            // Leave that flight in charge of the final label layout.
            guard animation == nil else { return }
            switch release {
            case .settle:
                panMotion.stop()
                settleLabels(cameraOverride: final)
                return
            case .glide(let velocity):
                panMotion.release(velocity, at: now, allowAfter: 0)
                guard isFlinging else { settleLabels(cameraOverride: final); return }
            case .north(let duration):
                panMotion.stop()
                let north = pose.oriented(heading: 0, pitch: pose.pitch)
                    .clamped(map: mapSize, viewport: viewport, margin: scrollEdgeMargin)
                animation = MapCameraFlight(from: pose, to: north, start: now, duration: duration,
                    zoomAnchor: nil, tabletop: true, viewport: viewport, bounds: bounds)
            }
            if let final { set(final, fastPan: true) }
            startLink()
            if let link { pace(link, to: .full) }
        }

        private func trackPan(_ g: UIPanGestureRecognizer, in view: UIView) {
            let delta = gestureHandoff.pan(g.translation(in: view), touches: g.numberOfTouches,
                began: g.state == .began, at: CACurrentMediaTime(), motion: &panMotion)
            guard delta != .zero else { return }
            sampleGesture()
            pendingCamera = gestureCamera.panned(dx: Double(delta.x), dy: Double(delta.y))
                .clamped(map: mapSize, viewport: viewport, margin: scrollEdgeMargin)
            pendingPurePan = true
        }
        @objc private func handlePan(_ g: UIPanGestureRecognizer) {
            guard controller.interactive, let mtk else {
                panning = false
                controller.isInteracting = false
                return
            }
            if pressing {
                panning = false
                controller.isInteracting = false
                return
            }
            if controller.boxSelecting || boxStart != nil { boxSelect(g); return }
            // 自绘地图: one finger draws (two fingers still move and zoom the map).
            if controller.terrainBrush && !pinching && g.numberOfTouches <= 1 {
                let p = g.location(in: mtk)
                if g.state == .ended || g.state == .cancelled || g.state == .failed { showBrush(at: nil); controller.onTerrainStrokeEnd?(); return }
                guard let w = chartPoint(at: p) else { showBrush(at: nil); return }
                showBrush(at: p)
                controller.onTerrainStroke?(w.x, w.y)
                return
            }
            // Painting: one finger drags the brush over provinces (two fingers still move the map).
            if controller.paintNation != nil && !pinching && g.numberOfTouches <= 1 {
                if g.state == .ended || g.state == .cancelled || g.state == .failed {
                    lastPainted = nil
                    if controller.editorMap != nil { controller.onTerrainStrokeEnd?() }
                    return
                }
                guard let w = chartPoint(at: g.location(in: mtk)) else { return }
                if let cell = picker.cell(atX: Float(w.x), y: Float(w.y)), map.province.indices.contains(cell), map.province[cell] >= 0 {
                    let province = Int(map.province[cell])
                    if province != lastPainted { lastPainted = province; selection.selectionChanged(); controller.onPaint?(province, SIMD2(w.x, w.y)) }
                }
                return
            }
            // Pinch owns centroid travel. Keep the pan recognizer's cumulative
            // value intact so its remaining finger can take over immediately.
            guard !pinching else { return }
            switch g.state {
            case .began, .changed:
                beginCameraGesture()
                panning = true
                trackPan(g, in: mtk)
                wakeForGesture()
            case .ended:
                guard panning else { return }
                trackPan(g, in: mtk)
                panning = false
                finishCameraGesture(cancelled: false, nativeVelocity: g.velocity(in: mtk))
            default:
                guard panning else { return }
                panning = false
                finishCameraGesture(cancelled: true)
            }
        }
        private var atUnrollFloor = false
        @objc private func handleTurn(_ g: UIRotationGestureRecognizer) {
            guard let mtk else { return }
            if g.state == .ended || g.state == .cancelled || g.state == .failed {
                guard rotating else { return }
                rotating = false
                finishCameraGesture(cancelled: g.state != .ended)
                return
            }
            guard controller.interactive, usesTabletop, !pressing, gestureCamera.scale >= 6, g.numberOfTouches == 2 else { return }
            let p = g.location(in: mtk)
            guard p.x.isFinite, p.y.isFinite else { return }
            let starting = !rotating
            beginCameraGesture()
            rotating = true
            guard let delta = gestureHandoff.turn(Double(g.rotation), began: starting) else { return }
            g.rotation = 0
            sampleGesture()
            pendingCamera = gestureCamera.zoomed(by: 1, anchorX: Double(p.x), anchorY: Double(p.y),
                viewport: viewport, bounds: bounds, tabletop: true, turn: delta)
                .clamped(map: mapSize, viewport: viewport, margin: scrollEdgeMargin)
            pendingPurePan = false
            wakeForGesture()
        }
        @objc private func handlePinch(_ g: UIPinchGestureRecognizer) {
            guard controller.interactive, let mtk else {
                pinching = false
                controller.isInteracting = false
                return
            }
            let p = g.location(in: mtk)
            if (g.state == .began || g.state == .changed) && (!p.x.isFinite || !p.y.isFinite) { return }
            switch g.state {
            case .began:
                beginCameraGesture()
                gestureHandoff.beginPinch()
                lastPinch = p; pinching = true; panning = false
                pinchTouches = g.numberOfTouches
                g.scale = 1
                atUnrollFloor = gestureCamera.scale <= bounds.lowerBound * 1.015
                if let l = link { pace(l, to: .full) }
            case .changed:
                guard pinching, g.numberOfTouches >= 2 else { return }
                // A finger lifted or added moves the touch centre: re-anchor instead of jumping.
                if g.numberOfTouches != pinchTouches { pinchTouches = g.numberOfTouches; lastPinch = p; g.scale = 1; return }
                let scaleFactor = Double(g.scale)
                guard scaleFactor.isFinite, scaleFactor > 0, viewport.width > 0, viewport.height > 0 else { g.scale = 1; lastPinch = p; return }
                // The fingers both zoom and drag the map — coalesce into VSync display link (max 1 GPU draw per frame).
                let moved = gestureCamera.panned(dx: Double(p.x - lastPinch.x), dy: Double(p.y - lastPinch.y))
                let nextCam = moved.zoomed(by: scaleFactor, anchorX: Double(p.x), anchorY: Double(p.y), viewport: viewport, bounds: bounds, tabletop: usesTabletop)
                let hitFloor = nextCam.scale <= bounds.lowerBound * 1.012
                if hitFloor && !atUnrollFloor && g.scale < 1 {
                    selection.selectionChanged()
                }
                atUnrollFloor = hitFloor
                sampleGesture()
                pendingCamera = nextCam.clamped(map: mapSize, viewport: viewport, margin: pageMargin(at: nextCam.scale))
                pendingPurePan = false
                g.scale = 1; lastPinch = p
                wakeForGesture()
            default:
                guard pinching else { return }
                pinching = false; pinchTouches = 2
                if g.state == .ended, !specialDragMode, let pan = mapPan, pan.numberOfTouches == 1,
                   pan.state == .began || pan.state == .changed {
                    gestureHandoff.resumePan(pan.translation(in: mtk), at: CACurrentMediaTime(), motion: &panMotion)
                    panning = true
                }
                finishCameraGesture(cancelled: g.state != .ended)
            }
        }
        @objc private func handleDoubleTap(_ g: UITapGestureRecognizer) {
            guard controller.interactive, let mtk else { return }
            guard let p = zoomAnchor(at: g.location(in: mtk)) else { return }
            impact.impactOccurred()
            zoom(by: 2, around: p)
        }
        @objc private func handleTwoFingerTap(_ g: UITapGestureRecognizer) {
            guard controller.interactive, let mtk else { return }
            let p = g.location(in: mtk)
            guard chartPoint(at: p) != nil else { return }
            zoom(by: 0.5, around: p)
        }
        /// A long press ends as a tap too: that tap is not a selection.
        private var pressing = false
        private var canInspectMap: Bool {
            controller.pickPrompt == nil && controller.marchingArmy == nil &&
                controller.groupArmies.isEmpty && !controller.placingArmy && !specialDragMode
        }
        private func focusAnchor(_ province: Int, explicitSeat: Bool) -> SIMD2<Float>? {
            guard map.meta.provinces.indices.contains(province) else { return nil }
            if explicitSeat || seats.needsMarker(province) {
                return SettlementLayout.seatPoint(in: province, map: map, drawn: renderer?.drawnSettlements ?? [],
                                                  lakeCenters: renderer?.settlementLayout?.lakeCenters ?? [:])
            }
            let p = map.meta.provinces[province]
            return p.x.isFinite && p.y.isFinite ? SIMD2(p.x, p.y) : nil
        }

        private var settlementInspection: SettlementLayout.Inspection {
            let inspect = canInspectMap && controller.marchingFleet == nil
            var snapshot = SettlementLayout.Inspection(camera:camera,sites:inspect ? (renderer?.drawnSettlements ?? []) : [])
            if inspect, controller.display.cityIcons, let labels = renderer?.metalLabels, labels.showIcons,
               labels.drawnEmblems.matches(camera,viewport:viewport) {
                snapshot.emblems = labels.drawnEmblems
            }
            return snapshot
        }
        private struct Press {
            let origin: MapPressAnchor
            let inspection: SettlementLayout.Inspection
            let land: Int?
            let nearby: NearbyUnits?
            let harbour: HarbourAnchor?
        }
        private var pressStart: Press?
        private func capturePress(at point: CGPoint) -> Press? {
            guard worldID == controller.activeWorldID, controller.interactive, !controller.replayLocked,
                  canInspectMap, controller.marchingFleet == nil, controller.onLongPress != nil else { return nil }
            let inspection = settlementInspection
            guard let origin = MapPressAnchor(screen:point,camera:inspection.camera,viewport:viewport) else { return nil }
            let w = origin.world
            guard ScrollMountLayout.contains(x: w.x, y: w.y, width: map.width, height: map.height) else { return nil }
            // 图框内没有命中地块的水面也能标注、移近和查港。
            let land = picker.cell(atX: Float(w.x), y: Float(w.y)).flatMap { cell -> Int? in
                guard map.province.indices.contains(cell), map.isLand(cell) else { return nil }
                return Int(map.province[cell])
            }
            // 只在触下时命中一次，等待长按成立期间驶过此处的另一支部队不能替换原目标。
            let harbour = renderer?.renderedHarbour(at: point, overLand: land != nil)
            var nearby: NearbyUnits?
            if controller.armies != nil, let renderer {
                let hits = renderer.renderedTroopGroup(at: point) ?? renderer.inspectedMarkers(at: point)
                if !hits.isEmpty { nearby = NearbyUnits(world: worldID, sprites: hits, harbour: harbour) }
            }
            return Press(origin: origin, inspection: inspection, land: land, nearby: nearby, harbour: harbour)
        }
        private func pressProvince(_ press: Press) -> Int? {
            guard worldID == controller.activeWorldID else { return nil }
            // 即使按下与长按识别之间切入远景，也不让上一帧的城标抢走水面落点。
            if press.land == nil && (!controller.display.cityIcons || renderer?.portraitOverview.active == true) { return nil }
            return press.inspection.pressProvince(at: SIMD2<Float>(press.origin.world), map: map, picker: picker)
        }
        private func openWheel(_ press: Press, province: Int?) -> Bool {
            guard worldID == controller.activeWorldID, controller.interactive, !controller.replayLocked,
                  canInspectMap, controller.marchingFleet == nil, let open = controller.onLongPress else { return false }
            let target = press.harbour?.province ?? province
            open(MapQuickPress(worldID: worldID, province: target, point: press.origin.screen, world: press.origin.world,
                               water: press.land == nil, canDeploy: target != nil && target == press.land,
                               nearby: press.nearby, harbour: press.harbour))
            controller.wheelGesture(.began, press.origin.screen)
            return true
        }
        @objc private func handleLongPress(_ g: UILongPressGestureRecognizer) {
            guard let mtk else { return }
            let p = g.location(in: mtk)
            switch g.state {
            case .began:
                defer { pressStart = nil }
                guard let press = pressStart, openWheel(press, province: pressProvince(press)) else { return }
                pressing = true
                if p.x.isFinite && p.y.isFinite && hypot(p.x - press.origin.screen.x, p.y - press.origin.screen.y) > 2 {
                    controller.wheelGesture(.changed, p)
                }
                if GameFeel.shared.haptics { impact.impactOccurred(intensity: 0.85) }
            case .changed:
                guard pressing, p.x.isFinite && p.y.isFinite else { return }
                controller.wheelGesture(.changed, p)
            case .ended:
                if pressing {
                    controller.wheelGesture(.ended, p)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { [weak self] in self?.pressing = false }
                }
            case .cancelled, .failed:
                if pressing {
                    controller.wheelGesture(.cancelled, p)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { [weak self] in self?.pressing = false }
                }
            default:
                break
            }
        }
        @objc private func handleTap(_ g: UITapGestureRecognizer) {
            guard worldID == controller.activeWorldID, controller.interactive, let mtk else { return }
            if pressing || controller.replayLocked { return }
            let p = g.location(in: mtk)
            guard let w = chartPoint(at: p) else { return }
            if controller.terrainBrush { controller.onTerrainStroke?(w.x, w.y); controller.onTerrainStrokeEnd?(); return }
            var province: Int?
            var tappedWasteland = false
            var landProvince: Int?
            if let cell = picker.cell(atX: Float(w.x), y: Float(w.y)), map.province.indices.contains(cell) {
                if map.isLand(cell) { landProvince = Int(map.province[cell]) }
                if map.province[cell] >= 0 { province = Int(map.province[cell]) }
                else if map.isLand(cell) { tappedWasteland = true }
            }
            let canInspect = canInspectMap
            let harbour = canInspect ? renderer?.renderedHarbour(at: p, overLand: province != nil || tappedWasteland) : nil
            // 先检查实际绘出的独立军标。选目标、涂绘与框选保留原优先级。
            if canInspect, controller.armies != nil, controller.marchingFleet == nil, let renderer {
                let hits = renderer.renderedTroopGroup(at: p) ?? renderer.inspectedMarkers(at: p)
                if let hit = hits.first {
                    selection.selectionChanged()
                    showTapFeedback(worldX: w.x, worldY: w.y, isUnit: true)
                    if hits.count > 1 || harbour != nil {
                        controller.nearbyUnits = NearbyUnits(world: controller.activeWorldID, sprites: hits, harbour: harbour)
                    } else if hit.army < 0 {
                        controller.selectedFleetId = hit.key.isEmpty ? nil : hit.key
                        controller.selectedFleet = -hit.army - 1
                    } else {
                        controller.selectedArmyId = hit.key.isEmpty ? nil : hit.key
                        controller.selectedArmy = hit.army
                    }
                    return
                }
            }
            if let harbour, map.meta.provinces.indices.contains(harbour.province) {
                if controller.marchingFleet != nil {
                    impact.impactOccurred()
                    controller.onFleetTarget?(harbour.province)
                } else {
                    selection.selectionChanged()
                    // The visible pin slides toward its pier at high zoom. Keep
                    // feedback under the finger, without moving the sailing node.
                    showTapFeedback(worldX: w.x, worldY: w.y, isUnit: false)
                    controller.onMapTap?(false)
                    controller.selectedProvince = harbour.province
                }
                return
            }
            // Tap the visible city to inspect it. Commands and terrain editing always keep
            // their original ground coordinate, even under the eaves of the gatehouse.
            let cityHit = canInspect && controller.marchingFleet == nil
                ? settlementInspection.cityProvince(at: SIMD2(Float(w.x), Float(w.y)), map: map, landProvince: landProvince) : nil
            if let hit = cityHit {
                province = hit
                tappedWasteland = false
            }
            // Wave 2（v38.9.6）：小飞地（香港、澳门、新加坡、直布罗陀、马耳他等）与微小海岛触屏点选兜底：
            // 1) 若点击落入近岸水域（province == nil 且非无人之地），在 20pt 屏幕半径内吸附至最近实控州郡；
            // 2) 若在缩远视图点中大型邻国，但距袖珍飞地（全国 ≤ 2 州）州心不足 11pt，则优先命中该袖珍飞地。
            // 新图的指令落在原坐标。仅在查看远景时为近岸小岛扩大点选范围。
            let regional = map.meta.regionalMapRegion != nil
            let permitSnap = renderer?.portraitOverview.active != true && (!regional || (canInspect && controller.marchingFleet == nil))
            if permitSnap && cityHit == nil && !controller.placingArmy && !tappedWasteland && !map.meta.provinces.isEmpty {
                let shoreRadius = regional ? camera.regionalShorePickRadius : 20.0
                if province == nil && shoreRadius > 0 {
                    var bestP: Int? = nil
                    var bestDist = shoreRadius
                    for (idx, pr) in map.meta.provinces.enumerated() where pr.nation >= 0 && pr.x.isFinite && pr.y.isFinite {
                        let sp = camera.toScreen(x: Double(pr.x), y: Double(pr.y), viewport: viewport)
                        guard sp.x.isFinite && sp.y.isFinite else { continue }
                        let d = hypot(sp.x - Double(p.x), sp.y - Double(p.y))
                        if d < bestDist { bestDist = d; bestP = idx }
                    }
                    if let bestP { province = bestP }
                } else if let hitIdx = province, camera.scale < 2.4, map.meta.provinces.indices.contains(hitIdx) {
                    let hitNation = map.meta.provinces[hitIdx].nation
                    var counts = [Int: Int]()
                    for pr in map.meta.provinces where pr.nation >= 0 { counts[pr.nation, default: 0] += 1 }
                    if hitNation < 0 || (counts[hitNation] ?? 0) > 4 {
                        var bestEnclave: Int? = nil
                        var bestDist = 11.0
                        for (idx, pr) in map.meta.provinces.enumerated() where pr.nation >= 0 && pr.nation != hitNation && (counts[pr.nation] ?? 99) <= 2 {
                            guard pr.x.isFinite && pr.y.isFinite else { continue }
                            let sp = camera.toScreen(x: Double(pr.x), y: Double(pr.y), viewport: viewport)
                            guard sp.x.isFinite && sp.y.isFinite else { continue }
                            let d = hypot(sp.x - Double(p.x), sp.y - Double(p.y))
                            if d < bestDist { bestDist = d; bestEnclave = idx }
                        }
                        if let bestEnclave { province = bestEnclave }
                    }
                }
            }
            if controller.pickPrompt != nil {
                if let province { impact.impactOccurred(); controller.onPick?(province) }
                return
            }
            if controller.marchingArmy != nil {
                if let province { impact.impactOccurred(); controller.onMarchTarget?(province) }
                return
            }
            if controller.paintNation != nil {
                if let province {
                    impact.impactOccurred()
                    controller.onPaint?(province, SIMD2(w.x, w.y))
                    if controller.editorMap != nil { controller.onTerrainStrokeEnd?() }
                }
                return
            }
            if controller.marchingFleet != nil {
                if let province { impact.impactOccurred(); controller.onFleetTarget?(province) }
                return
            }
            if !controller.groupArmies.isEmpty {
                if let province { impact.impactOccurred(); controller.onGroupTarget?(province) }
                return
            }
            if province != nil { showTapFeedback(worldX: w.x, worldY: w.y, isUnit: false) }
            else if tappedWasteland { selection.selectionChanged(); controller.onWastelandTap?() }
            if province != controller.selectedProvince { selection.selectionChanged() }
            controller.onMapTap?(province == nil)
            controller.selectedProvince = province
        }

        /// 随主题取色的落指水晕：锚定世界坐标，点选军团、战船或州郡即刻绽开并严密贴地随动。
        private func showTapFeedback(worldX: Double, worldY: Double, isUnit: Bool) {
            guard mtk != nil, let renderer, worldX.isFinite, worldY.isFinite else { return }
            let accent = UIColor(isUnit ? Theme.tealInk : Theme.gold).withAlphaComponent(isUnit ? 0.83 : 0.72)
            let radius: CGFloat = isUnit ? 22 : 18
            let s = renderer.camera.toScreen(x: worldX, y: worldY, viewport: viewport)
            guard s.x.isFinite && s.y.isFinite else { return }
            let ring = CAShapeLayer()
            ring.bounds = CGRect(x: -radius, y: -radius, width: radius * 2, height: radius * 2)
            ring.position = CGPoint(x: s.x, y: s.y)
            ring.path = UIBezierPath(ovalIn: ring.bounds).cgPath
            ring.fillColor = accent.withAlphaComponent(isUnit ? 0.14 : 0.08).cgColor
            ring.strokeColor = accent.cgColor
            ring.lineWidth = isUnit ? 2.0 : 1.5
            floats.layer.addSublayer(ring)
            let id = UUID()
            tapRipples.append((id: id, layer: ring, x: worldX, y: worldY))

            let scale = CABasicAnimation(keyPath: "transform.scale")
            scale.fromValue = 0.42
            scale.toValue = isUnit ? 1.52 : 1.38
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 1.0
            fade.toValue = 0.0
            let group = CAAnimationGroup()
            group.animations = [scale, fade]
            group.duration = 0.32
            group.timingFunction = CAMediaTimingFunction(name: .easeOut)
            group.isRemovedOnCompletion = false
            group.fillMode = .forwards
            ring.add(group, forKey: "tapRipple")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self, weak ring] in
                ring?.removeFromSuperlayer()
                self?.tapRipples.removeAll { $0.id == id }
            }
        }

        private func zoom(by factor: Double, around point: CGPoint, duration: Double = 0.38) {
            let target = gestureCamera.zoomed(by: factor, anchorX: Double(point.x), anchorY: Double(point.y),
                                              viewport: viewport, bounds: bounds, tabletop: usesTabletop)
            animate(to: target, duration: duration, zoomAnchor: point)
        }
        private func animate(to target: MapCamera, duration: Double = 0.38, zoomAnchor: CGPoint? = nil) {
            guard target.isValid else { return }
            var t = target
            t.scale = min(bounds.upperBound, max(bounds.lowerBound, t.scale))
            let source = zoomAnchor == nil ? camera : gestureCamera
            let start = source.isValid ? source : MapCamera.cover(map: mapSize, viewport: viewport)
            let end = t.clamped(map: mapSize, viewport: viewport, margin: pageMargin(at: t.scale))
            if UIAccessibility.isReduceMotionEnabled {
                stopMotion()
                pendingCamera = nil
                interruptGestureTiming()
                set(end, sync: true)
                return
            }
            animation = MapCameraFlight(from: start, to: end, start: CACurrentMediaTime(),
                                        duration: max(0.05, duration), zoomAnchor: zoomAnchor,
                                        tabletop: usesTabletop, viewport: viewport, bounds: bounds)
            panMotion.stop()
            startLink()
        }
        private func stopMotion() { panMotion.stop(); animation = nil }
        private var canPresent: Bool {
            !mapFrozenForSheet && mtk?.window != nil && worldID == controller.activeWorldID
        }
        private func stopFrameLink() {
            renderer?.gestureReadout?.interrupt()
            link?.invalidate(); link = nil; appliedFrameRange = nil
            needsMotionTail = false
            if drift == nil { submissionClock.reset() }
        }
        private func stopDrift() {
            drift?.invalidate(); drift = nil
            if link == nil { submissionClock.reset() }
        }
        private func consumeGesture(_ pending: MapCamera) {
            // Ask for the first drawable immediately. Keep accumulating deltas
            // until the worker returns it, then lay out exactly the sampled pose.
            // A tick with no acquisition in progress is our retry boundary: if
            // the request failed or UIKit never drew, commit the pose directly.
            if !preparingDrawable, !gestureDrawRequested, !isDrawingInline,
               let renderer, renderer.surface.samplesBeforeEncoding,
               let labels = renderer.metalLabels, mtk?.presentsWithTransaction == false {
                gestureDrawRequested = true
                labels.isInteracting = true
                requestAsyncMetalRedraw(force: true)
                return
            }
            let pan = pendingPurePan
            pendingCamera = nil
            pendingPurePan = false
            commitGestureSample()
            set(pending, fastPan: pan)
        }
        private func consumeGestureForDrawable() {
            guard canPresent, let pending = pendingCamera else { return }
            // This frame is about to encode. Update overlays and the camera
            // together without waking another draw for the exact same pose.
            preparingDrawable = true
            defer { preparingDrawable = false }
            consumeGesture(pending)
        }
        private func wakeForGesture() {
            guard canPresent, let pending = pendingCamera else { return }
            if animation != nil { stopMotion() }
            if pending == camera {
                pendingCamera = nil
                pendingPurePan = false
                firstGestureSample = nil
                renderer?.surface.clearGestureWait()
                return
            }
            // A pre-existing drawable will consume this gesture. It won't
            // get a new request, so start the wait at the first changed pose.
            renderer?.surface.notePendingGesture()
            // Submit the first change now. The active link coalesces further samples for VSync.
            let waking = link == nil || linkPace != .full
            startLink()
            if let link { pace(link, to: .full) }
            if waking && !isDrawingInline && renderer?.surface.isAwaitingFrame != true {
                consumeGesture(pending)
            }
        }
        private func startLink() {
            guard link == nil, canPresent else { return }
            let proxy = WeakDisplayLinkProxy(owner: self) { [weak self] l in
                self?.step(l)
            }
            let l = CADisplayLink(target: proxy, selector: #selector(WeakDisplayLinkProxy.tick(_:)))
            let initial = frameRange
            l.preferredFrameRateRange = initial
            appliedFrameRange = initial
            l.add(to: .main, forMode: .common); link = l; linkPace = controller.sheetOpen && !cameraInteractive ? .sheetHalf : .full
        }
        private static func rangesEqual(_ a: CAFrameRateRange?, _ b: CAFrameRateRange) -> Bool {
            guard let a else { return false }
            return a.minimum == b.minimum && a.maximum == b.maximum && a.preferred == b.preferred
        }
        private static let halfSheetRange = CAFrameRateRange(minimum: 24, maximum: 60, preferred: 30)
        private static func range(_ fps: Int, interactive: Bool = false) -> CAFrameRateRange {
            let f = Float(max(15, min(120, fps)))
            if interactive {
                if f >= 80 {
                    return CAFrameRateRange(minimum: 80, maximum: f, preferred: f)
                }
                if f >= 60 {
                    return CAFrameRateRange(minimum: 60, maximum: f, preferred: f)
                }
                let lo = min(f, max(30, f - 5))
                return CAFrameRateRange(minimum: lo, maximum: f, preferred: f)
            }
            // v39.2.4：对齐 ProMotion 原生档位（120/80/60/48/40/30），观战行军稳定顺滑零变频撕裂。
            let floor: Float = f >= 120 ? 80 : (f >= 60 ? 60 : max(15, f))
            return CAFrameRateRange(minimum: min(f, floor), maximum: f, preferred: f)
        }
        private var frameRange: CAFrameRateRange {
            if controller.sheetOpen && animation == nil && controller.revealClock == nil && !interactiveGestureActive {
                return Self.halfSheetRange
            }
            let active = cameraInteractive || openingFlight != nil
            let fps = Energy.mapFPS(preferred: controller.play.mapFPS, interactive: active)
            let maximum = mtk?.window?.windowScene?.screen.maximumFramesPerSecond ?? 60
            return Self.range(controller.pacedMapFPS(fps, interactive: active, maximum: maximum), interactive: active)
        }
        private var glideRange: CAFrameRateRange {
            if controller.sheetOpen && animation == nil && controller.revealClock == nil {
                return Self.halfSheetRange
            }
            let active = cameraInteractive || controller.revealClock != nil
            let pref = active ? controller.play.mapFPS : controller.play.marchFPS
            let fps = Energy.adaptiveGlideFPS(
                preferred: pref,
                highSpeed: controller.highSpeed,
                interactive: active
            )
            let maximum = mtk?.window?.windowScene?.screen.maximumFramesPerSecond ?? 60
            return Self.range(controller.pacedMapFPS(fps, interactive: active, maximum: maximum), interactive: active)
        }
        private var effectRange: CAFrameRateRange {
            if controller.sheetOpen && animation == nil && controller.revealClock == nil {
                return Self.halfSheetRange
            }
            let fps = Energy.mapEffectFPS(preferred: controller.play.effectFPS,
                                          combat: renderer?.hasActiveCombatFX == true)
            return Self.range(fps, interactive: false)
        }
        private enum LinkPace: Equatable { case full, glide, effect, sheetHalf }
        private var linkPace: LinkPace = .full
        private var appliedFrameRange: CAFrameRateRange?
        private var shownWashes = WashFrame.empty
        private var shownWashEpoch = -1
        private var appliedPlay: PlaySettings?
        private var appliedHighSpeed = false
        private func pace(_ l: CADisplayLink, to next: LinkPace) {
            linkPace = next
            let target: CAFrameRateRange
            switch next {
            case .full: target = frameRange
            case .glide: target = glideRange
            case .effect: target = effectRange
            case .sheetHalf: target = Self.halfSheetRange
            }
            if !Self.rangesEqual(appliedFrameRange, target) {
                appliedFrameRange = target
                l.preferredFrameRateRange = target
                if !controller.sheetOpen {
                    mtk?.preferredFramesPerSecond = min(DisplayScreenMetrics.maximumFramesPerSecond, Int((target.preferred ?? target.maximum).rounded()))
                } else if !mapFrozenForSheet {
                    mtk?.preferredFramesPerSecond = 30
                }
            }
        }
        private func prepareOpeningFlight() {
            guard placed, !controller.interactive, !interactiveGestureActive, animation == nil,
                  controller.play.introCamera, !UIAccessibility.isReduceMotionEnabled,
                  viewport.width > 1, viewport.height > 1 else { return }
            let capitals = map.meta.nations.compactMap { nation -> SIMD2<Double>? in
                guard map.meta.cities.indices.contains(nation.capital) else { return nil }
                let city = map.meta.cities[nation.capital]
                return SIMD2(Double(city.x), Double(city.y))
            }
            openingFlight = OpeningCameraFlight(target: openingFlight?.target ?? camera,
                map: mapSize, viewport: viewport, capitals: capitals)
        }

        /// Use the actual map pose, including a restored visit, as the landing.
        /// A gesture or a new camera command owns the map immediately.
        @discardableResult private func presentOpeningCamera(at stage: Float) -> Bool {
            guard let flight = openingFlight else { return false }
            if interactiveGestureActive || animation != nil {
                openingFlight = nil
                return false
            }
            let finish = stage >= OpeningCameraFlight.settled || UIAccessibility.isReduceMotionEnabled
                || !controller.play.introCamera
            let next = finish ? flight.target : flight.sample(stage)
            if finish {
                openingFlight = nil
                renderer?.metalLabels?.isInteracting = false
                labels?.setInteracting(false)
            }
            guard next != camera || finish else { return false }
            set(next, skipLabels: !finish && stage < 0.72)
            return true
        }

        /// Drive the camera and the terrain on the same display-link clock.
        private func revealStarted() {
            guard placed else { return }
            appliedRevealSerial = controller.revealClockSerial
            mtk?.isUserInteractionEnabled = controller.interactive || canBrowseOpening
            if let c = controller.revealClock, let renderer {
                let startReveal = controller.revealNow ?? c.from
                renderer.setReveal(startReveal)
                syncTroopVisibility(reveal: startReveal)
                if c.push {
                    prepareOpeningFlight()
                    presentOpeningCamera(at: startReveal)
                }
            }
            startLink()
        }
        /// One frame of the reveal clock; false when none runs.
        private func advanceReveal() -> Bool {
            guard let t = controller.revealNow, let renderer else { return false }
            renderer.setReveal(t)
            let labelRaw = max(0, min(1, (t - 0.72) / 0.26))
            let labelEase = 1 - pow(1 - labelRaw, 3)
            let effectRaw = max(0, min(1, (t - 0.84) / 0.16))
            let effectEase = 1 - pow(1 - effectRaw, 3)
            labels?.alpha = CGFloat(labelEase)
            effects.alpha = CGFloat(effectEase)
            syncTroopVisibility(reveal: t)
            if !presentOpeningCamera(at: t) { requestAsyncMetalRedraw(force: true) }
            // The owner (GameModel) clears the clock once the published value has caught up.
            if controller.revealDone {
                let finalT = controller.revealClock?.to ?? t
                renderer.setReveal(finalT)
                labels?.alpha = 1
                effects.alpha = 1
                syncTroopVisibility(reveal: finalT)
                if let mtk, finalT >= 0.99 {
                    _ = syncOverview(renderer, size: mtk.bounds.size)
                    updateLens(for: renderer, viewport: viewport)
                }
                if controller.drifting { startDrift() }
                return false
            }
            return true
        }
        private func contentDemand(revealing: Bool = false) -> MapFrameDemand {
            MapFrameDemand.next(motion: renderer?.isMotionAnimating == true, effects: renderer?.hasActiveGPUFx == true,
                                playing: controller.simDaysPerSecond > 0.001, holding: fingerDragging, revealing: revealing)
        }
        private func step(_ l: CADisplayLink) {
            guard l === link else { l.invalidate(); return }
            guard canPresent else {
                stopFrameLink()
                return
            }
            let waiting = renderer?.surface.isAwaitingFrame == true
            if controller.revealClock != nil && waiting && !controller.revealDone {
                pace(l, to: .full)
                return
            }
            let revealing = advanceReveal()
            if let pending = pendingCamera {
                pace(l, to: .full)
                // Gesture recognizers accumulate against pendingCamera.
                // Sample it at the next usable drawable, even between ticks.
                if !waiting { consumeGesture(pending) }
                return
            }
            if var a = animation {
                pace(l, to: .full)
                guard let x = a.progress(at: CACurrentMediaTime(), waiting: waiting) else { return }
                let done = x >= 1
                animation = done ? nil : a
                let targetCam = a.sample(x, viewport: viewport, bounds: bounds)
                if done {
                    settleLabels(cameraOverride: targetCam)
                } else {
                    set(targetCam, sync: false, fastPan: true)
                }
                return
            } else if isFlinging {
                pace(l, to: .full)
                guard !waiting else { return }
                guard let next = panMotion.advance(camera, at: CACurrentMediaTime(), map: mapSize,
                                                   viewport: viewport, margin: scrollEdgeMargin) else { return }
                if isFlinging { set(next, fastPan: true) }
                else { settleLabels(cameraOverride: next) }
                return
            }
            // Metal labels and effects sample the live state when encoding starts.
            // A new gesture, reveal or an idle tail must still reach the renderer.
            let demand = contentDemand(revealing: revealing)
            if waiting && demand.canWaitForDrawable(revealing: revealing) { return }
            switch demand {
            case .heldMotion:
                needsMotionTail = true
                pace(l, to: .full)
                if let mtk, !isDrawingInline {
                    renderer?.pinnedFrameTime = CACurrentMediaTime()
                    if renderer?.metalLabels != nil {
                        if !mtk.enableSetNeedsDisplay { mtk.enableSetNeedsDisplay = true }
                        if mtk.presentsWithTransaction { mtk.presentsWithTransaction = false }
                        requestAsyncMetalRedraw(force: true)
                    } else {
                        CATransaction.begin()
                        CATransaction.setDisableActions(true)
                        if overlayTransformActive {
                            deferredTroopsUpdate = true
                        } else if (renderer?.reveal ?? 0) >= 0.99 {
                            updateTroops(fastPan: true)
                        }
                        if mtk.enableSetNeedsDisplay { mtk.enableSetNeedsDisplay = false }
                        if !mtk.presentsWithTransaction { mtk.presentsWithTransaction = true }
                        isDrawingInline = true
                        mtk.draw()
                        isDrawingInline = false
                        CATransaction.commit()
                    }
                }
            case .motion:
                needsMotionTail = true
                pace(l, to: controller.sheetOpen ? .sheetHalf : .glide)
                panMotion.stop()
                if let mtk {
                    if !mtk.enableSetNeedsDisplay { mtk.enableSetNeedsDisplay = true }
                    if mtk.presentsWithTransaction { mtk.presentsWithTransaction = false }
                }
                if !controller.sheetOpen && (renderer?.reveal ?? 0) >= 0.99 {
                    if mtk?.window != nil { renderer?.pinnedFrameTime = CACurrentMediaTime() }
                    updateTroops(fastPan: false)
                }
                requestAsyncMetalRedraw()
            case .effect:
                needsMotionTail = true
                pace(l, to: controller.sheetOpen ? .sheetHalf : .effect)
                panMotion.stop()
                if let mtk {
                    if !mtk.enableSetNeedsDisplay { mtk.enableSetNeedsDisplay = true }
                    if mtk.presentsWithTransaction { mtk.presentsWithTransaction = false }
                }
                requestAsyncMetalRedraw()
            case .reveal:
                pace(l, to: .full)
            case .idle:
                let tail = needsMotionTail
                stopFrameLink()
                panMotion.stop()
                if syncRenderScale() { requestAsyncMetalRedraw(force: true) }
                if !fingerDragging && needsFullLabelUpdate {
                    settleLabels()
                } else {
                    if let mtk, mtk.presentsWithTransaction { mtk.presentsWithTransaction = false }
                    if tail { requestAsyncMetalRedraw(force: true) }
                }
            }
        }

        // MARK: SwiftUI → map

        private static func worldChanged(_ a: WorldMap, _ b: WorldMap) -> Bool {
            if a.meta.provinces.count != b.meta.provinces.count || a.meta.labels.count != b.meta.labels.count || a.meta.nations.count != b.meta.nations.count { return true }
            for i in a.meta.provinces.indices where a.meta.provinces[i].nation != b.meta.provinces[i].nation { return true }
            for i in a.meta.labels.indices {
                let l = a.meta.labels[i], r = b.meta.labels[i]
                if l.nation != r.nation || l.x != r.x || l.y != r.y { return true }
            }
            for i in a.meta.nations.indices {
                let l = a.meta.nations[i], r = b.meta.nations[i]
                if l.name != r.name || l.color != r.color { return true }
            }
            return false
        }

        func sync() {
            // 严格代次隔离：已过期旧世界视图绝不消费新世界的任何状态、军队、墨晕或地图更新。
            guard worldID == controller.activeWorldID, renderer != nil else { return }
            if let panelReturn, controller.worldRevision != shownRevision || controller.editorRevision != shownEditorRevision || pendingSheetCameraChange {
                panelReturn.finish()
            }
            syncMetrics()
            guard !presentationSuspended else { sheetSurfaceInvalidated = true; return }
            if mapFrozenForSheet != controller.sheetCoversMap || (controller.sheetOpen || controller.modalOpen) != sheetThrottled {
                let consumesOnThaw = mapFrozenForSheet && !controller.sheetCoversMap
                if consumesOnThaw { coveredSyncRequested = true }
                applySheetState()
                if consumesOnThaw { return }
            }
            mtk?.isUserInteractionEnabled = controller.interactive || canBrowseOpening
            let maxPanTouches = specialDragMode ? 1 : 2
            if mapPan?.maximumNumberOfTouches != maxPanTouches { mapPan?.maximumNumberOfTouches = maxPanTouches }
            if !controller.interactive {
                panning = false
                pinching = false
                rotating = false
                gestureHandoff = GestureHandoff()
                panMotion.stop()
                pendingCamera = nil
                pendingPurePan = false
                interruptGestureTiming()
                controller.isInteracting = false
            }
            guard !mapFrozenForSheet else {
                coveredSyncRequested = true
                recordSheetChanges()
                return
            }
            lastUnitRoot = UnitArt.hotPackEraUnitsRoot
            var dirty = false
            if let renderer, let mtk, syncOverview(renderer, size: mtk.bounds.size) {
                syncPresentCameraFrame(skipLabels: false)
                dirty = true
            }
            renderer?.metalLabels?.setHistoricalYear(controller.regionalLabelYear)
            labels?.setHistoricalYear(controller.regionalLabelYear)
            if let renderer, renderer.seasonPhase != controller.seasonPhase {
                renderer.seasonPhase = controller.seasonPhase
                let sBucket = controller.seasonPhase < 0 ? -1 : Int((controller.seasonPhase * 24).rounded())
                if sBucket != shownWeatherSeasonBucket {
                    shownWeatherSeasonBucket = sBucket
                    if !mapFrozenForSheet { syncWeather() }
                }
                dirty = true
            }
            if let renderer, renderer.activeHistoricalRegion != controller.activeHistoricalRegion {
                renderer.activeHistoricalRegion = controller.activeHistoricalRegion
                dirty = true
            }
            if let renderer {
                let resolvedEra = controller.activeHistoricalEra.isEmpty ? "medieval" : controller.activeHistoricalEra
                if UnitArt.activeEra != resolvedEra {
                    UnitArt.activeEra = resolvedEra
                }
                if renderer.activeEra != controller.activeHistoricalEra {
                    renderer.activeEra = controller.activeHistoricalEra
                    dirty = true
                }
                if renderer.reloadUnitTexturesIfNeeded() {
                    dirty = true
                }
            }
            // WashFrame carries the committed simulation day and load epoch,
            // including a manual day step while the animation clock is paused.
            if shownWashEpoch != controller.washEpoch || weatherInReplay != controller.replayLocked {
                effects.clearCaptureLayers()
            }
            let resetWeather = renderer?.syncSnowTimeline(day:controller.washes.day,
                epoch:controller.washEpoch,replay:controller.replayLocked) ?? false
            if let renderer, resetWeather || shownWeatherRevision != controller.weatherRevision || weatherInReplay != controller.replayLocked {
                shownWeatherRevision = controller.weatherRevision
                // Replay stores a seasonal clock but no historical disaster
                // roster. Never paint today's flood over yesterday's battle.
                weatherInReplay = controller.replayLocked
                weatherMarkers = weatherInReplay ? [] : controller.weatherZones.filter { $0.kind == 4 || $0.kind == 5 }
                renderer.setWeatherZones(weatherInReplay ? [] : controller.weatherGPUZones)
                if !mapFrozenForSheet { syncWeather() }
                dirty = true
            }
            if controller.worldRevision != shownRevision, let next = controller.world,
               next.vertices.count == map.vertices.count, next.cellCount == map.cellCount {
                if overlayTransformActive {
                    // Revisions may arrive repeatedly during a gesture. Compare
                    // the latest snapshot once when the canvas is ready to land.
                    deferredWorldUpdate = true
                } else if Self.worldChanged(next, map) {
                    shownRevision = controller.worldRevision
                    map = next
                    renderer?.setMap(next, skipStatic: controller.replayLocked, skipOutlines: controller.replayScrubbing, animateColors: !controller.replayLocked || controller.replayAnimate)
                    // v10.0.0/v14.0.0：城池与国家数未变时跳过全城重建，同步刷新纯 Metal 世界空间国名与城名
                    let citySig = (next.meta.cities.count, next.meta.nations.count)
                    if !controller.replayLocked && citySig != lastCitiesSignature {
                        lastCitiesSignature = citySig
                        labels?.setCities(map: next)
                        renderer?.metalLabels?.setCities(map: next)
                    }
                    if !controller.replayScrubbing {
                        if let groups = controller.viewLabels {
                            labels?.setGroups(groups, animated: false)
                            renderer?.metalLabels?.setGroups(groups, animated: false)
                        } else {
                            labels?.setNations(map: next, animated: false)
                            renderer?.metalLabels?.setNations(map: next, animated: true)
                        }
                        if !mapFrozenForSheet, let renderer, let mtk {
                            labels?.update(camera: renderer.camera, viewport: mtk.bounds.size, mapRect: mapScreenRect(camera: renderer.camera, viewport: mtk.bounds.size))
                        }
                    }
                    dirty = true
                }
            }
            // New deltas can follow a full snapshot while the sheet is open.
            // Apply both in order before submitting the first visible frame.
            if controller.territoryDeltaRevision != shownTerritoryDeltaRevision, !controller.pendingTerritoryDelta.isEmpty {
                if overlayTransformActive {
                    deferredWorldUpdate = true
                } else {
                    shownTerritoryDeltaRevision = controller.territoryDeltaRevision
                    let changes = controller.pendingTerritoryDelta.take()
                    var next = map
                    var anyDiff = false
                    for ch in changes where next.meta.provinces.indices.contains(ch.province) {
                        if next.meta.provinces[ch.province].nation != ch.owner {
                            next.meta.provinces[ch.province].nation = ch.owner
                            anyDiff = true
                        }
                    }
                    if anyDiff {
                        map = next
                        renderer?.applyTerritoryDelta(changes, animateColors: !controller.replayLocked || controller.replayAnimate)
                        dirty = true
                    }
                }
            }
            if let renderer, controller.maritimeOverlayKey != shownMaritimeOverlayKey {
                shownMaritimeOverlayKey = controller.maritimeOverlayKey
                renderer.setMaritimeTerritory(
                    fillVertices: controller.maritimeFillVertices,
                    borderVertices: controller.maritimeBorderVertices,
                    key: shownMaritimeOverlayKey
                )
                dirty = true
            }
            if let renderer, controller.strategicFlowKey != shownStrategicFlowKey {
                shownStrategicFlowKey = controller.strategicFlowKey
                renderer.setStrategicFlows(
                    vertices: controller.strategicFlowVertices,
                    key: shownStrategicFlowKey
                )
                dirty = true
            }
            // While a reveal clock runs the display link draws it; the published value is only coarse.
            if !mapFrozenForSheet && controller.revealClock != nil && !controller.revealDone && link == nil { startLink() }
            if controller.revealClock == nil {
                if let renderer, renderer.reveal != controller.reveal { renderer.setReveal(controller.reveal); dirty = true }
                // Names ink in last, with the cities; troop bars stay completely hidden & cleared until reveal completes.
                labels?.alpha = CGFloat(max(0, min(1, (controller.reveal - 0.85) / 0.15)))
                effects.alpha = CGFloat(max(0, min(1, (controller.reveal - 0.9) / 0.1)))
                if !mapFrozenForSheet { syncTroopVisibility(reveal: controller.reveal) }
                // The simulator tour pins each stage without starting a clock.
                // A normal entry can also finish before its last display callback.
                if ShotTour.on && !ShotTour.capturingScenario && controller.reveal > 0
                    && controller.reveal < OpeningCameraFlight.settled && openingFlight == nil {
                    prepareOpeningFlight()
                }
                if openingFlight != nil { presentOpeningCamera(at: controller.reveal) }
            }
            effects.gapBadgeStyle = controller.display.gapBadgeStyle ?? "zoom"
            effects.showWarSmoke = controller.display.showWarSmoke ?? true
            effects.showSiegeBurn = controller.display.showSiegeBurn ?? true
            effects.showPortBlockadeFX = controller.display.showPortBlockadeFX ?? true
            effects.showDeathFX = controller.display.showDeathFX ?? true
            if controller.drifting && !controller.sheetOpen && !mapFrozenForSheet { startDrift() }
            if !mapFrozenForSheet { syncWaves() }
            let nextApp = (mode: controller.mode, highlight: controller.selectedProvince, relations: controller.relations, fills: controller.viewFills, view: controller.viewKey)
            let appChanged: Bool = {
                guard let prev = lastAppearanceKey else { return true }
                return prev.mode != nextApp.mode || prev.highlight != nextApp.highlight || prev.relations != nextApp.relations || prev.fills != nextApp.fills || prev.view != nextApp.view
            }()
            if appChanged {
                lastAppearanceKey = nextApp
                renderer?.setAppearance(mode: nextApp.mode, highlight: nextApp.highlight, tint: nextApp.relations.mapValues { RGB(hex: $0) }, fills: nextApp.fills, view: nextApp.view)
                dirty = true
            }
            if controller.worldRevision != shownRevision && !deferredWorldUpdate { shownRevision = controller.worldRevision }
            if controller.editorRevision != shownEditorRevision, let next = controller.editorMap,
               next.vertices.count == map.vertices.count, next.cellCount == map.cellCount {
                shownEditorRevision = controller.editorRevision
                map = next
                renderer?.setTerrain(next, refreshSea: controller.editorSeaDirty)
                controller.editorSeaDirty = false
                labels?.setNations(map: next, animated: false)
                labels?.setCities(map: next)
                renderer?.metalLabels?.setWorld(map: next, fullNames: controller.display.fullNationNames, animated: false)
                if !mapFrozenForSheet, let renderer, let mtk {
                    labels?.update(camera: renderer.camera, viewport: mtk.bounds.size, mapRect: mapScreenRect(camera: renderer.camera, viewport: mtk.bounds.size))
                }
                dirty = true
            }
            if let renderer, renderer.simDaysPerSecond != controller.simDaysPerSecond {
                renderer.simDaysPerSecond = controller.simDaysPerSecond
                if controller.simDaysPerSecond > 0 && !mapFrozenForSheet && !controller.sheetOpen && renderer.hasActivePathMotions {
                    startLink()
                }
            }
            if let armies = controller.armies, let renderer {
                switch armyFrame.update(revision: controller.armiesRevision, covered: mapFrozenForSheet,
                                        snap: controller.snapArmies) {
                case .unchanged:
                    break
                case .deferred:
                    sheetCoveredWorldDirty = true
                case .display(let snapped):
                    renderer.simDaysPerSecond = controller.simDaysPerSecond
                    renderer.tweenDuration = controller.tween
                    renderer.tweenEase = false
                    renderer.deathDelays = controller.deathDelays
                    renderer.setArmies(armies, route: controller.route, snap: snapped)
                    if shownWarArrows, !renderer.portraitOverview.active, !shownEffects.arrows.isEmpty,
                       let selected = battleArrows.update(shownEffects.arrows, camera: renderer.camera,
                           viewport: mtk?.bounds.size ?? .zero, military: controller.viewKey == "military",
                           changed: false, settled: false, protecting: controller.route) {
                        renderer.setGPUArrows(selected)
                    }
                    controller.snapArmies = false
                    dirty = true
                    if renderer.reveal >= 0.99 {
                        if overlayTransformActive {
                            deferredTroopsUpdate = true
                        } else if !controller.sheetOpen {
                            updateTroops()
                        }
                    } else {
                        syncTroopVisibility(reveal: renderer.reveal)
                    }
                }
            }
            if controller.washes != shownWashes || controller.washEpoch != shownWashEpoch {
                shownWashes = controller.washes; shownWashEpoch = controller.washEpoch
                renderer?.setWashes(shownWashes, epoch: shownWashEpoch)
                dirty = true
            }
            if controller.viewLabels != shownViewLabels {
                if overlayTransformActive {
                    deferredViewLabelsUpdate = true
                } else {
                    let animated = !mapFrozenForSheet && (controller.viewLabels?.map(\.name) != shownViewLabels?.map(\.name))
                    shownViewLabels = controller.viewLabels
                    if let groups = shownViewLabels {
                        labels?.setGroups(groups, animated: animated)
                        renderer?.metalLabels?.setGroups(groups, animated: animated)
                    } else {
                        labels?.setNations(map: map, animated: animated)
                        renderer?.metalLabels?.setNations(map: map, animated: animated)
                    }
                    if !mapFrozenForSheet, let renderer, let mtk {
                        labels?.update(camera: renderer.camera, viewport: mtk.bounds.size, mapRect: mapScreenRect(camera: renderer.camera, viewport: mtk.bounds.size))
                    }
                    dirty = true
                }
            }
            let reducedFX = controller.display.reducedMapFX ?? false
            let reduceMotion = UIAccessibility.isReduceMotionEnabled
            let wantCombatStatus = renderer?.portraitOverview.active != true &&
                (controller.replayLocked ? controller.replayShowFX : controller.play.showArmies)
            let wantBattleFX = !reduceMotion && !reducedFX && (controller.display.battleAnimations ?? true) && (!controller.replayLocked || controller.replayShowFX)
            let wantAmbientFX = !reducedFX && (controller.display.ambientMapFX ?? true)
            let wantWarArrows = !reduceMotion && !reducedFX && (controller.replayLocked ? controller.replayShowFX : controller.play.warArrows)
            EffectsView.battleAnimations = wantBattleFX
            EffectsView.ambientFX = wantAmbientFX
            if !mapFrozenForSheet && (controller.effects != shownEffects || controller.encircledRevision != shownEncircledRevision || wantWarArrows != shownWarArrows || wantBattleFX != shownBattleFX || effects.showCombatStatus != wantCombatStatus) {
                if overlayTransformActive {
                    // v10.0.0：滑屏 GPU 变换期间严禁向已变换的 overlayCanvas 写入新屏幕坐标的特效箭头，松手后一次性原子提交！
                    deferredEffectsUpdate = true
                } else {
                    shownEffects = controller.effects
                    shownEncircledRevision = controller.encircledRevision
                    shownWarArrows = wantWarArrows
                    shownBattleFX = wantBattleFX
                    effects.showCombatStatus = wantCombatStatus
                    effects.showArrows = renderer?.portraitOverview.active != true && wantWarArrows
                    effects.highLoadCombat = controller.highSpeed || shownEffects.battles.count > 6 || shownEffects.sieges.count > 6
                    // A display change below installs the same frame after applying its visibility switches.
                    if let renderer, renderer.display == controller.display {
                        installGPUCombat(renderer)
                        layoutBattleEffects(camera: camera, viewport: mtk?.bounds.size ?? .zero, changed: true)
                    }
                    effects.alpha = controller.reveal >= 1 ? 1 : 0
                    dirty = true
                }
            }
            if !mapFrozenForSheet && (controller.airRevision != shownAirRevision || controller.selectedProvince != shownAirSelected || controller.viewKey != shownAirViewKey) {
                shownAirRevision = controller.airRevision
                shownAirSelected = controller.selectedProvince
                shownAirViewKey = controller.viewKey
                let airMode = controller.display.airRouteMode ?? "contrail"
                let emphasizeAir = (controller.viewKey == "military" || controller.viewKey == "air") || airMode == "full"
                renderer?.setAirOverlay(
                    bases: controller.airbases,
                    sorties: controller.airSorties,
                    selectedProvince: controller.selectedProvince,
                    emphasizeAir: emphasizeAir,
                    mode: airMode
                )
                if !controller.sheetOpen && !mapFrozenForSheet && renderer?.hasActiveGPUAir == true && controller.simDaysPerSecond > 0.001 {
                    startLink()
                }
                dirty = true
            }
            let debugOn = controller.display.aiDebugOverlay == true
            if !mapFrozenForSheet && (controller.aiDebugRevision != shownAIDebugRevision || debugOn != shownAIDebugEnabled) {
                shownAIDebugRevision = controller.aiDebugRevision
                shownAIDebugEnabled = debugOn
                renderer?.setAIDebugSegments(controller.aiDebugSegments, enabled: debugOn)
                dirty = true
            }
            labels?.setSelected(controller.selectedProvince)
            renderer?.metalLabels?.selectedProvince = controller.selectedProvince
            if let renderer {
                var wide = Set<Int>()
                if let n = controller.relationsNation { wide.insert(n) }
                if let p = controller.selectedProvince, map.meta.provinces.indices.contains(p) {
                    let owner = map.meta.provinces[p].nation
                    if owner >= 0 { wide.insert(owner) }
                }
                if wide != lastBorderWide {
                    lastBorderWide = wide
                    renderer.setBorderEmphasis(wide)
                    dirty = true
                }
            }
            if let renderer {
                let wantArmies = controller.play.showArmies || controller.replayLocked
                if renderer.showArmies != wantArmies || renderer.iconScale != Float(controller.play.iconScale) { dirty = true }
                renderer.showArmies = wantArmies
                renderer.iconScale = Float(controller.play.iconScale)
                effects.showArrows = !renderer.portraitOverview.active && (controller.play.warArrows || controller.replayLocked)
                troops.iconScale = controller.play.iconScale
                if !controller.sheetOpen && !mapFrozenForSheet && link == nil {
                    mtk?.preferredFramesPerSecond = min(DisplayScreenMetrics.maximumFramesPerSecond, Energy.mapFPS(preferred: controller.play.mapFPS, interactive: cameraInteractive))
                }
                if controller.highSpeed != appliedHighSpeed {
                    appliedHighSpeed = controller.highSpeed
                    if !mapFrozenForSheet { syncWeather() }
                    appliedFrameRange = nil
                    if let l = link, !mapFrozenForSheet {
                        pace(l, to: controller.sheetOpen ? .sheetHalf : linkPace)
                    }
                }
                // 画面 settings: the simulation's share, cooling, the effects' frames and the map's pixels.
                Energy.autoCool = controller.play.autoCool
                Energy.load = Double(controller.play.simLoad) / 100
                EffectsView.fps = controller.play.effectFPS
                if syncRenderScale() { dirty = true }
                if controller.play != appliedPlay {
                    appliedPlay = controller.play
                    if !mapFrozenForSheet {
                        syncWaves()
                        updateTroops()
                        appliedFrameRange = nil
                        if let l = link { pace(l, to: controller.sheetOpen ? .sheetHalf : linkPace) }
                    }
                    dirty = true
                }
            }
            if let renderer, renderer.display != controller.display {
                renderer.setDisplay(controller.display)
                updateLens(for: renderer, viewport: viewport)
                renderer.metalLabels?.showIcons = controller.display.cityIcons
                renderer.metalLabels?.legendDensity = MapLODLayout.LegendDensity(rawValue: controller.display.legendDensity ?? "standard") ?? .standard
                if !mapFrozenForSheet {
                    effects.showCombatStatus = wantCombatStatus
                    effects.showWarSmoke = controller.display.showWarSmoke ?? true
                    effects.showSiegeBurn = controller.display.showSiegeBurn ?? true
                    effects.showPortBlockadeFX = controller.display.showPortBlockadeFX ?? true
                    effects.showDeathFX = controller.display.showDeathFX ?? true
                    installGPUCombat(renderer)
                    let airMode = controller.display.airRouteMode ?? "contrail"
                    let emphasizeAir = (controller.viewKey == "military" || controller.viewKey == "air") || airMode == "full"
                    renderer.setAirOverlay(bases: controller.airbases, sorties: controller.airSorties, selectedProvince: controller.selectedProvince, emphasizeAir: emphasizeAir, mode: airMode)
                    layoutBattleEffects(camera: camera, viewport: mtk?.bounds.size ?? .zero, changed: true)
                    syncWaves()
                    syncWeather()
                }
                dirty = true
            }
            if let ml = renderer?.metalLabels {
                let modernEra = (controller.activeHistoricalEra == "ww1" || controller.activeHistoricalEra == "ww2" || controller.activeHistoricalEra == "modern" || controller.activeHistoricalEra == "coldwar")
                if ml.isModernEra != modernEra {
                    ml.isModernEra = modernEra
                    if let renderer { updateLens(for: renderer, viewport: viewport) }
                    dirty = true
                }
                let isc = Float(controller.play.iconScale)
                if abs(ml.iconScale - isc) > 0.01 { ml.iconScale = isc; dirty = true }
                if ml.showIcons != controller.display.cityIcons { ml.showIcons = controller.display.cityIcons; dirty = true }
                let dens = MapLODLayout.LegendDensity(rawValue: controller.display.legendDensity ?? "standard") ?? .standard
                if ml.legendDensity != dens { ml.legendDensity = dens; dirty = true }
                let nLayout = MapLODLayout.NationLabelLayout(rawValue: controller.display.nationLabelLayout ?? "curved") ?? .curved
                if ml.labelLayout != nLayout { ml.labelLayout = nLayout; dirty = true }
            }
            if renderer?.setSeaPorts(controller.seaPorts, laneVertices: controller.seaLaneVertices,
                                     revision: controller.seaLaneRevision) == true { dirty = true }
            if renderer?.setForts(controller.forts, holy: controller.holy, wonders: controller.wonders, ruins: controller.ruins) == true { dirty = true }
            if labels?.setCustom(controller.customLabels) == true { dirty = true }
            if labels?.setImages(controller.customImages) == true { dirty = true }
            if renderer?.setExtraRivers(controller.customRivers) == true { dirty = true }
            if let labels, labels.nameScale != controller.display.nationNameScale || labels.fullNames != controller.display.fullNationNames {
                labels.nameScale = controller.display.nationNameScale
                let namesChanged = labels.fullNames != controller.display.fullNationNames
                labels.fullNames = controller.display.fullNationNames
                renderer?.metalLabels?.nameScale = Float(controller.display.nationNameScale)
                renderer?.metalLabels?.fullNames = controller.display.fullNationNames
                if namesChanged, controller.viewLabels == nil {
                    labels.setNations(map: map, animated: false)
                    renderer?.metalLabels?.setNations(map: map, animated: false)
                }
                if !mapFrozenForSheet, let renderer, let mtk {
                    labels.update(camera: renderer.camera, viewport: mtk.bounds.size, mapRect: mapScreenRect(camera: renderer.camera, viewport: mtk.bounds.size))
                }
                dirty = true
            }
            if let labels, labels.showCities != controller.display.cityNames {
                labels.showCities = controller.display.cityNames
                renderer?.metalLabels?.showCities = controller.display.cityNames
                if !mapFrozenForSheet, let renderer, let mtk {
                    labels.update(camera: renderer.camera, viewport: mtk.bounds.size, mapRect: mapScreenRect(camera: renderer.camera, viewport: mtk.bounds.size))
                }
                dirty = true
            }
            #if !targetEnvironment(simulator)
            if !metrics.isHidden && !presentationSuspended {
                let hz = mtk?.window?.windowScene?.screen.maximumFramesPerSecond ?? DisplayScreenMetrics.maximumFramesPerSecond
                if renderer?.gestureReadout?.hz != hz {
                    renderer?.gestureReadout = MapRenderer.GestureReadout(hz: hz, active: { [weak self] in
                        self?.interactiveGestureActive == true
                    }, refresh: { [weak self] readout in
                        guard let self, self.renderer?.gestureReadout === readout, self.canPresent,
                              !self.presentationSuspended, self.controller.isSyncOwner(self, worldID: self.worldID),
                              self.controller.showMetrics else { return }
                        self.updateMetrics(at: CACurrentMediaTime())
                    })
                }
            } else {
                renderer?.gestureReadout = nil
            }
            #endif

            let effTrailing = controller.sheetTrailingFraction
            let effBottom = effTrailing > 0.05 ? 0.0 : (controller.sheetBottomFraction > 0.05 ? controller.sheetBottomFraction : (controller.sheetOpen ? 0.50 : 0.0))
            if let f = controller.focus, f.id != focusID {
                focusID = f.id
                let spotlight = f.id == controller.seatSpotID
                if let point = focusAnchor(f.province, explicitSeat: spotlight) {
                    let base = seats.focusScale(f.province, current: camera.scale, bounds: bounds)
                    let scale = spotlight ? min(bounds.upperBound, max(base, bounds.lowerBound * 10)) : base
                    let bottom = spotlight && effTrailing <= 0.05 && controller.sheetOpen ? max(effBottom, 0.38) : effBottom
                    animate(to: MapCamera.focused(worldX: Double(point.x), worldY: Double(point.y),
                        scale: scale, viewport: viewport, bottomFraction: bottom, trailingFraction: effTrailing,
                        heading: usesTabletop && scale > 3 ? camera.heading : 0,
                        pitch: usesTabletop ? MapCamera.tabletopPitch(at: scale) : 0), duration: spotlight ? 0.72 : 0.48)
                    if spotlight { showSpot(x: Double(point.x), y: Double(point.y), seat: f.province) }
                }
            }
            if let fn = controller.focusNation, fn.id != focusNationID {
                focusNationID = fn.id
                if map.meta.nations.indices.contains(fn.nation) {
                    let label = map.meta.labels.first(where: { $0.nation == fn.nation })
                    let capIdx = map.meta.nations[fn.nation].capital
                    let capCity = map.meta.cities.indices.contains(capIdx) ? map.meta.cities[capIdx] : nil
                    let tx: Double
                    let ty: Double
                    if let label, label.x.isFinite, label.y.isFinite {
                        // 优先对准国名与疆域重心（若与都城邻近则取加权居中），确保国名大字与核心领土完整落于抽屉上方可视安全区正中央
                        if let capCity, capCity.x.isFinite, capCity.y.isFinite {
                            tx = Double(label.x) * 0.72 + Double(capCity.x) * 0.28
                            ty = Double(label.y) * 0.72 + Double(capCity.y) * 0.28
                        } else {
                            tx = Double(label.x); ty = Double(label.y)
                        }
                    } else if let capCity, capCity.x.isFinite, capCity.y.isFinite {
                        tx = Double(capCity.x); ty = Double(capCity.y)
                    } else {
                        tx = .nan; ty = .nan
                    }
                    if tx.isFinite && ty.isFinite && viewport.width > 0 && viewport.height > 0 {
                        let minScale = bounds.lowerBound * 2.4
                        let maxScale = bounds.lowerBound * 5.2
                        let targetScale = min(maxScale, max(minScale, camera.scale))
                        let targetCam = MapCamera.focused(worldX: tx, worldY: ty, scale: targetScale, viewport: viewport, bottomFraction: max(effBottom, effTrailing > 0.05 ? 0 : 0.50), trailingFraction: effTrailing, heading: usesTabletop && targetScale > 3 ? camera.heading : 0, pitch: usesTabletop ? MapCamera.tabletopPitch(at: targetScale) : 0)
                        let clampedTarget = targetCam.clamped(map: mapSize, viewport: viewport, margin: scrollEdgeMargin)
                        let deltaPos = hypot(clampedTarget.centerX - camera.centerX, clampedTarget.centerY - camera.centerY)
                        let deltaScale = abs(clampedTarget.scale - camera.scale) / max(1e-4, camera.scale)
                        // v26.0.0：镜头已稳定对准本国中心时直接跳过空转 0.50s CADisplayLink 飞镜动画（消除重复点开同国时的 30 帧无谓重绘！）
                        if deltaPos > 3.0 || deltaScale > 0.025 {
                            animate(to: targetCam, duration: 0.50)
                        }
                    }
                }
            }
            if let pa = controller.panAboveSheet, pa.id != panAboveSheetID {
                panAboveSheetID = pa.id
                if !interactiveGestureActive, map.meta.provinces.indices.contains(pa.province), viewport.width > 0, viewport.height > 0 {
                    if let p = focusAnchor(pa.province, explicitSeat: false) {
                        let bottomFrac = min(0.90, max(0, effBottom))
                        let sc = camera.toScreen(x: Double(p.x), y: Double(p.y), viewport: viewport)
                        let coveredPortrait = bottomFrac > 0.05 && (sc.y > viewport.height * (1.0 - bottomFrac) - 52 || sc.y < 86)
                        let coveredLandscape = effTrailing > 0.05 && (sc.x > viewport.width * (1.0 - effTrailing) - 48 || sc.x < 68)
                        if coveredPortrait || coveredLandscape {
                            animate(to: MapCamera.focused(worldX: Double(p.x), worldY: Double(p.y), scale: camera.scale, viewport: viewport, bottomFraction: bottomFrac, trailingFraction: effTrailing, heading: usesTabletop && camera.scale > 3 ? camera.heading : 0, pitch: usesTabletop ? MapCamera.tabletopPitch(at: camera.scale) : 0), duration: 0.36)
                        }
                    }
                }
            }
            if let f = controller.focusPoint, f.id != focusPointID {
                focusPointID = f.id
                let allowed = f.id != controller.directorFocusID || controller.allowsDirectorCruise(at: CACurrentMediaTime())
                if allowed, f.x.isFinite && f.y.isFinite && viewport.width > 0 && viewport.height > 0 {
                    let scale = max(0.05, max(camera.scale, bounds.lowerBound * 7))
                    animate(to: MapCamera.focused(worldX: f.x, worldY: f.y, scale: scale, viewport: viewport, bottomFraction: effBottom, trailingFraction: effTrailing, heading: usesTabletop && scale > 3 ? camera.heading : 0, pitch: usesTabletop ? MapCamera.tabletopPitch(at: scale) : 0), duration: 0.52)
                }
            }
            if let s = controller.spotlight, s.id != spotlightID {
                spotlightID = s.id
                if s.x.isFinite && s.y.isFinite && viewport.width > 0 && viewport.height > 0 {
                    let b = MapCamera.scaleBounds(map: mapSize, viewport: viewport)
                    let desired = s.scale.map { max($0, b.lowerBound) } ?? max(camera.scale, b.lowerBound * 10)
                    let scale = max(1e-4, min(b.upperBound, desired))
                    let spotBottom = effTrailing > 0.05 ? 0.0 : max(effBottom, controller.sheetOpen ? 0.38 : 0.0)
                    animate(to: MapCamera.focused(worldX: s.x, worldY: s.y, scale: scale, viewport: viewport, bottomFraction: spotBottom, trailingFraction: effTrailing, heading: usesTabletop && scale > 3 ? camera.heading : 0, pitch: usesTabletop ? MapCamera.tabletopPitch(at: scale) : 0), duration: 0.72)
                    showSpot(x: s.x, y: s.y)
                }
            }
            if let nf = controller.nukeFlash, nf.id != nukeFlashID {
                nukeFlashID = nf.id
                if map.meta.provinces.indices.contains(nf.province) {
                    let p = map.meta.provinces[nf.province]
                    if p.x.isFinite && p.y.isFinite {
                        showNukeShockwave(x: Double(p.x), y: Double(p.y))
                    }
                }
            }
            if let orientation = controller.orientationRequest, orientation.id != orientationID {
                orientationID = orientation.id
                let target = camera.oriented(heading: usesTabletop ? orientation.angle : 0,
                    pitch: usesTabletop ? MapCamera.tabletopPitch(at: camera.scale) : 0)
                if UIAccessibility.isReduceMotionEnabled { stopMotion(); set(target) }
                else { animate(to: target, duration: 0.32) }
            }
            if let z = controller.zoomRequest, z.id != zoomID {
                zoomID = z.id
                zoom(by: z.factor, around: CGPoint(x: viewport.width / 2, y: viewport.height / 2), duration: 0.3)
            }
            applyFramingRequests()
            // Consume after focus/zoom so a final replay flight cannot win over the return pose.
            if let request = controller.replayCameraReturn, request.world == worldID,
               worldID == controller.activeWorldID, renderer != nil, viewport.width > 0, viewport.height > 0 {
                controller.replayCameraReturn = nil
                pendingCamera = nil
                interruptGestureTiming()
                stopMotion()
                set(request.camera, sync: true)
            }
            let nowPaused = controller.simDaysPerSecond <= 0.001
            if nowPaused != lastSimPaused {
                lastSimPaused = nowPaused
                syncWeather()
            }
            if link == nil, (renderer?.reveal ?? 0) >= 0.99, contentDemand() != .idle {
                startLink()
            }
            if dirty && !restoringSheetFrame {
                let ticking = link != nil && (linkPace == .glide || linkPace == .effect)
                if MapFrameDemand.coalesceUpdate(hasTick: ticking, playing: !nowPaused,
                                                 covered: controller.sheetOpen || mapFrozenForSheet,
                                                 cameraActive: cameraMoving || fingerDragging || controller.revealClock != nil,
                                                 metalLabels: renderer?.metalLabels != nil) {
                    // Layout, ownership and troop changes are already installed.
                    // A single draw on the link sees all of them, including the
                    // last one if the link becomes idle before the next tick.
                    needsMotionTail = true
                } else {
                    requestAsyncMetalRedraw()
                }
            }
        }

        /// 展开和复位独立于推演刷新，命令可在地图静止时直接启动镜头。
        private func applyFramingRequests() {
            guard renderer != nil, viewport.width > 0, viewport.height > 0 else { return }
            if mapFrozenForSheet {
                if controller.unrollRequest != unrollID || controller.resetRequest != resetID {
                    sheetCoveredCameraDirty = true
                }
                return
            }
            if controller.unrollRequest != unrollID {
                unrollID = controller.unrollRequest
                animate(to: MapCamera.fit(map: mapSize, viewport: viewport), duration: 0.6)
            }
            if controller.resetRequest != resetID {
                resetID = controller.resetRequest
                animate(to: MapCamera.opening(for: map, viewport: viewport), duration: 0.45)
            }
        }

        private func frameDrawn(_ t: CFTimeInterval, drawSeconds: CFTimeInterval) {
            // onDraw 在提交 Metal 命令后回调。旧地图延迟回调不得解锁新地图。
            guard worldID == controller.activeWorldID else { return }
            if openingFlight != nil {
                controller.submittedOverview(at: t, serial: appliedRevealSerial)
            }
            redrawOutstanding = false
            if let pendingViewport, renderer?.lastViewportSize == pendingViewport,
               mtk?.bounds.size == pendingViewport {
                self.pendingViewport = nil
                GameMapNotice.refresh(controller)
            }
            refreshOutlineControls()
            effects.reconcileCombatLabels()
            let gpu = renderer?.submissions.takeGPUCost(at: t) ?? 0
            renderer?.grainBudget.record(gpuSeconds: gpu, at: t)
            controller.recordMapFrame(at: t, drawSeconds: drawSeconds, gpuSeconds: gpu,
                                      interactive: link != nil && linkPace == .full && cameraInteractive && !mapFrozenForSheet,
                                      cruising: link != nil && linkPace == .glide && !cameraInteractive && !mapFrozenForSheet)
            if controller.submittedWorldID != worldID {
                controller.submittedWorldID = worldID
                controller.firstSubmitAt = t
            }
            // A single async draw can start a label fade or material transition.
            if link == nil, canPresent, contentDemand() != .idle { startLink() }
            guard !metrics.isHidden, !presentationSuspended else { return }
            if let interval = submissionClock.interval(at: t, continuous: (link != nil || drift != nil) && canPresent) {
                stats.record(seconds: interval)
            }
            if t - lastReport > 0.5 {
                updateMetrics(at: t)
            }
        }

        private func updateMetrics(at t: CFTimeInterval) {
            lastReport = t
            let report = stats.summary()
            let gesture = renderer?.gestureReadout?.read()
            metrics.text = String(format: "  均值 %.1f · P95 %.1f · P99 %.1f ms  \n  峰值 %.1f ms · 超 50 ms 共 %d 次  \n  1%% low %.0f fps · 连续绘制间隔  ",
                                  report.meanMS, report.p95MS, report.p99MS, report.peakMS, report.over50, report.lowFPS)
                + (gesture?.text ?? "")
                + (controller.simText.isEmpty ? "" : "\n" + controller.simText)
            PerfLog.record(frameMs: report.meanMS, lowFPS: report.lowFPS, sim: controller.simText,
                           gestureColumns: gesture?.columns)
        }

        func stop() {
            PerfLog.setRecording(false, owner: self)
            renderer?.gestureReadout = nil
            sheetMapRefresh.cancel()
            for obs in thermalObservers { NotificationCenter.default.removeObserver(obs) }
            thermalObservers.removeAll()
            scaleRecheck?.cancel()
            scaleRecheck = nil
            scheduledScaleDeadline = nil
            for name in [UIScene.willDeactivateNotification, UIScene.didActivateNotification] {
                NotificationCenter.default.removeObserver(self, name: name, object: nil)
            }
            sheetSettleWork?.cancel(); sheetSettleWork = nil
            stopFrameLink()
            stopDrift()
            mtk?.presentsWithTransaction = false
            weather.setPaused(true)
            effects.setPaused(true)
            container?.onLayout = nil
            container?.onWindowChange = nil
            mtk?.delegate = nil
            renderer?.releaseResources()
            renderer = nil
            controller.unregisterSync(owner: self)
        }

        private var drift: CADisplayLink?
        private var driftFrame = 0
        private func startDrift() {
            guard drift == nil, canPresent, controller.drifting, !controller.sheetOpen,
                  controller.revealClock == nil || controller.revealDone, driftTarget(1 / 30) != camera else { return }
            let proxy = WeakDisplayLinkProxy(owner: self) { [weak self] l in
                self?.driftStep(l)
            }
            let l = CADisplayLink(target: proxy, selector: #selector(WeakDisplayLinkProxy.tick(_:)))
            l.preferredFrameRateRange = CAFrameRateRange(minimum: 24, maximum: 36, preferred: 30)
            l.add(to: .main, forMode: .common); drift = l
        }
        private func driftTarget(_ dt: Double) -> MapCamera {
            camera.panned(dx: -3 * dt, dy: 0).clamped(map: mapSize, viewport: viewport, margin: scrollEdgeMargin)
        }
        private func driftStep(_ l: CADisplayLink) {
            guard l === drift else { l.invalidate(); return }
            guard controller.drifting, canPresent, !controller.sheetOpen,
                  controller.revealClock == nil || controller.revealDone else {
                stopDrift()
                scheduleClearPresentsWithTransactionIfIdle()
                return
            }
            let rawDt = l.targetTimestamp - l.timestamp
            let dt = rawDt.isFinite && rawDt > 0 ? min(0.05, rawDt) : (1.0 / 30.0)
            let next = driftTarget(dt)
            guard next != camera else {
                stopDrift()
                if needsFullLabelUpdate { settleLabels() }
                return
            }
            driftFrame &+= 1
            // 绝大多数漂移帧走 O(visible) 纯平移快路径并与 Metal 同事务原子上屏；每 16 帧重排一次新入镜国名。
            set(next, skipLabels: false, fastPan: driftFrame % 16 != 0)
        }
    }
}
