"""Run the real gesture, landing, viewport and queued focus branches with UI sinks."""
import os
from pathlib import Path
import subprocess
import sys
import tempfile

sys.dont_write_bytecode = True
from check_map_render import symbol

root = Path(__file__).resolve().parents[1]


def read(name):
    return (root / (name + ".swift")).read_text(encoding="utf-8-sig")


def section(source, start, end):
    i = source.index(start)
    return source[i:source.index(end, i)]


view = read("Render/MapView")
controller = read("Render/MapController")
simulation = read("App/GameModel+SimulationAndEffects")
source = [
    read("Core/Sources/LieguojiCore/02_GeographyGIS/MapCamera"),
    read("Render/MapOverlayProjection").replace("import LieguojiCore", ""),
    read("Render/PortraitFramePolicy"),
    symbol(read("Render/Energy"), "struct ThermalScalePolicy:"),
    symbol(read("Render/MapAnnotationLayout"), "struct MapHUDLayout:"),
    symbol(read("Render/MapRenderer"), "struct ScrollMountLayout {"),
    symbol(view, "extension MapHUDLayout {"),
    symbol(view, "extension MapCamera {"),
    """
    typealias CFTimeInterval = Double
    var clock = 100.0
    func CACurrentMediaTime() -> Double { clock }
    enum CATransaction {
        static var depth = 0
        static func begin() { depth += 1 }
        static func setDisableActions(_ value: Bool) { precondition(value && depth > 0) }
        static func commit() { depth -= 1 }
    }
    struct CGAffineTransform: Equatable {
        var a: CGFloat = 1, b: CGFloat = 0, c: CGFloat = 0, d: CGFloat = 1, tx: CGFloat = 0, ty: CGFloat = 0
        static let identity = CGAffineTransform()
    }
    let screen = CGRect(x:0, y:0, width:390, height:844)
    let initial = MapCamera(centerX:200, centerY:450, scale:13)
    class Sink {
        final class Layer {
            var checks = 0
            var mask: Int? { get { checks += 1; return nil } set {} }
        }
        let layer = Layer()
        var center = CGPoint(x:screen.midX,y:screen.midY)
        var bounds = screen, frame = screen, transform = CGAffineTransform.identity
        var alpha = 1.0, isInteracting = false, full = 0, moved = 0
        func setInteracting(_ value: Bool) { isInteracting = value }
        func update(camera: MapCamera, viewport: CGSize, mapRect: CGRect) { full += 1 }
        func repositionVisible(camera: MapCamera, viewport: CGSize, mapRect: CGRect) { moved += 1 }
    }
    struct Frame {
        var battles = [1], sieges = [2], landings = [Int](), blockades = [Int](), arrows = [Int]()
    }
    final class EffectsView: Sink {
        static let useMetalCoreFX = true
        var showCombatStatus = true
        var selection = [MapCamera](), latest = initial
        func update(camera: MapCamera, viewport: CGSize) { latest = camera }
        func set(_ frame: Frame) { selection.append(latest) }
    }
    final class Controller {
        var isInteracting = false, highSpeed = false, drifting = false, lastUserTouchTime = 0.0
        var display = (scrollMount: Bool?.none, darkEdges: true)
        var labelHUD = MapHUDLayout()
        var onInteractionEnded: (() -> Void)?
        func scheduleSync() {}
    """,
    section(controller, "var focusPoint: (x:", "    func zoom(_ factor:"),
    """
    }
    final class Renderer {
        var surface: Renderer { self }
        var gestureWaiting = false
        func notePendingGesture() { gestureWaiting = isAwaitingFrame }
        func clearGestureWait() { gestureWaiting = false }
        var isAwaitingFrame = false, settlementLayout: Int?
        var camera = initial, metalLabels: Sink? = Sink(), reveal = 1.0
    }
    struct Pan { func stop() {} }
    enum Pace { case full, other }
    final class Fixture {
        let controller = Controller(), effects = EffectsView(), overlayCanvas = Sink()
        let floats = Sink(), troops = Sink(), weather = Sink(), labels: Sink? = Sink(), mtk: Sink? = Sink()
        let renderer: Renderer? = Renderer()
        var camera: MapCamera { renderer!.camera }
        var shownEffects = Frame(), shownWarArrows = false
        var battleViewport: (camera: MapCamera, size: CGSize)?
        var lastOverlayFullBounds = screen, lastOverlayCamera: MapCamera? = initial, overlayAnchorCamera: MapCamera?
        var needsFullLabelUpdate = false, mapFrozenForSheet = false
        var panning = false, pinching = false, rotating = false, isFlinging = false
        var panMotion = Pan(), animation: Int?, canPresent = true
        var pendingCamera: MapCamera?, pendingPurePan = false, firstGestureSample: Double?
        var link: Int?, linkPace = Pace.other, isDrawingInline = false
        let mapSize = (width:1600.0, height:900.0), viewport = (width:390.0,height:844.0)
        var map: (width:Float, height:Float) { (Float(mapSize.width), Float(mapSize.height)) }
        let effBottom = 0.0, effTrailing = 0.0, usesTabletop = false, bounds = 0.18...40.0
        var focusPointID: UUID?, flights = 0, syncs = 0, sharp = 0
        var deferredWorldUpdate = false, deferredEffectsUpdate = false
        var deferredViewLabelsUpdate = false, deferredTroopsUpdate = false
        let overlayHost = Sink(), overlayOriginView = Sink()
        var overlayMaskAttached = false
        var lastClipMaskRect = CGRect.null, lastClipCanvasBounds = CGRect.null
        func syncWeather(purePan: Bool = false) {}
        func updateTroops(fastPan: Bool) {}
        func syncTroopVisibility(reveal: Double) {}
        struct Spot { var pendingSeat: Int? }
        var pendingOutlineControls = false, lensUpdates = 0, spotUpdates = 0
        var spot: Spot?
        var thermalScalePolicy = ThermalScalePolicy()
        var scaleChecks = 0
        func syncRenderScale() -> Bool {
            scaleChecks += 1
            let before = thermalScalePolicy.currentScale
            return before != thermalScalePolicy.evaluate(preferred: 2, deviceScale: 3, thermalLevel: 3,
                interactive: false, autoCool: true, at: 10)
        }
        func placeSpot() { if spot?.pendingSeat != nil { spotUpdates += 1 } }
        func updateLens(for renderer: Renderer, viewport: (width:Double,height:Double)) { lensUpdates += 1 }
        func scheduleClearPresentsWithTransactionIfIdle() {}
        func startDrift() {}
        func animate(to: MapCamera, duration: Double) { flights += 1; animation = 1 }
        func startLink() { link = 1 }
        func pace(_ link: Int, to p: Pace) { linkPace = p }
        func consumeGesture(_ pending: MapCamera) { renderer!.camera = pending; pendingCamera = nil }
        func syncPresentCameraFrame(skipLabels: Bool, purePan: Bool, forceSync: Bool) {
            precondition(!skipLabels && !purePan && forceSync && CATransaction.depth > 0)
            sharp += 1
            draw(camera, moving:false)
        }
        func draw(_ value: MapCamera, moving: Bool = true) {
            renderer!.camera = value
            applyOverlays(skipLabels:false, purePan:moving, fastGesture:moving, camera:value,
                          viewport:screen.size, clipRect:screen, fullBounds:screen)
        }
        func cruise() {
            let lastDirectorCruiseTime = 0.0
    """,
    section(simulation[simulation.index("private func maybeDirectorCruise"):], "let now = CACurrentMediaTime()", "var targets ="),
    """     controller.flyForDirector(x: 300, y: 450)
        }
        func consumeFocus() {
    """,
    section(view, "if let f = controller.focusPoint,", "if let s = controller.spotlight,"),
    """ }
        // Simulate a paused world where sync has only this chance to take the live updates.
        func sync() {
            precondition(CATransaction.depth > 0)
            if overlayTransformActive {
                deferredWorldUpdate = true
                deferredEffectsUpdate = true
                deferredViewLabelsUpdate = true
                deferredTroopsUpdate = true
                return
            }
            syncs += 1
            layoutBattleEffects(camera: camera, viewport: screen.size, changed: true)
        }
    """,
    symbol(view, "private var overlayTransformActive:"),
    symbol(view, "private func yieldDirectorToTouch("),
    symbol(view, "private func updateOverlayClipMask("),
    symbol(view, "private func canReuseOverlay("),
    symbol(view, "private func needsBattleSelection("),
    symbol(view, "private func layoutBattleEffects("),
    symbol(view, "private func applyOverlays("),
    symbol(view, "private func pageMargin("),
    symbol(view, "private func framedCamera("),
    symbol(view, "private func settleLabels("),
    symbol(view, "private func refreshOutlineControls("),
    section(view, "private func stopMotion()", "private var canPresent:"),
    symbol(view, "private func wakeForGesture("),
    """
        func testThermalLanding() {
            _ = thermalScalePolicy.evaluate(preferred: 2, deviceScale: 3, thermalLevel: 0,
                interactive: false, autoCool: true, at: 0)
            _ = thermalScalePolicy.evaluate(preferred: 2, deviceScale: 3, thermalLevel: 3,
                interactive: true, autoCool: true, at: 1)
            settleLabels()
            precondition(scaleChecks == 1 && thermalScalePolicy.currentScale < 1.5 && sharp == 1)
            settleLabels()
            precondition(scaleChecks == 1)
            print("PASS thermal downgrade at lift-off, one scale check when no further clock is needed")
        }
        func testFraming() {
            controller.labelHUD = MapHUDLayout(top:64, bottom:130)
            let overview = MapCamera.fit(map:mapSize, viewport:viewport)
            settleLabels(cameraOverride: overview)
            let middle = camera.toScreen(x:800, y:450, viewport:viewport)
            precondition(abs(middle.y - 389) < 1e-4 && camera.scale == overview.scale)
            let outside = MapCamera(centerX:-999, centerY:-999, scale:13)
            settleLabels(cameraOverride: outside)
            let corner = camera.toScreen(x:0, y:0, viewport:viewport)
            precondition(abs(corner.x - 156) < 1e-7 && abs(corner.y - 312) < 1e-7)
            // Even with an 84pt roller cap, its upper edge clears the live treaty message.
            precondition(corner.y - 84 > 222)
            precondition(sharp == 2 && CATransaction.depth == 0)
            print("PASS portrait landing centers between measured bars, corner at (156, 312) clears the banner")
        }
        func test() {
            for _ in 1...120 { updateOverlayClipMask(clipRect:screen,fullBounds:screen) }
            precondition(overlayHost.layer.checks == 1)
            let clip = screen.insetBy(dx:14,dy:28)
            updateOverlayClipMask(clipRect:clip,fullBounds:screen)
            precondition(overlayHost.frame == clip && overlayOriginView.frame.minY == -28)
            let resized = CGRect(x:0,y:0,width:768,height:1024)
            updateOverlayClipMask(clipRect:clip,fullBounds:resized)
            precondition(overlayCanvas.bounds == resized && overlayOriginView.frame.width == 768)
            lastClipMaskRect = .null
            updateOverlayClipMask(clipRect:clip,fullBounds:resized)
            precondition(overlayHost.layer.checks == 4)
            print("PASS 120 equal flight clips -> 1 UIKit geometry pass, moving edge, resize and invalidation")
            let goal = MapCamera(centerX:1400,centerY:450,scale:13)
            draw(initial.panned(dx: 70, dy: 0))
            precondition(overlayCanvas.transform != .identity && labels!.full == 0)
            controller.isInteracting = true
            deferredWorldUpdate = true; deferredEffectsUpdate = true
            deferredViewLabelsUpdate = true; deferredTroopsUpdate = true
            settleLabels(cameraOverride: goal)
            precondition(CATransaction.depth == 0 && syncs == 1 && sharp == 1 && camera == goal)
            precondition(lensUpdates == 1)
            for _ in 0..<30 { pendingOutlineControls = true }
            spot = Spot(pendingSeat: 7)
            refreshOutlineControls()
            refreshOutlineControls()
            precondition(lensUpdates == 2 && spotUpdates == 0)
            pendingOutlineControls = true
            renderer?.settlementLayout = 1
            refreshOutlineControls()
            precondition(lensUpdates == 3 && spotUpdates == 1)
            spot = nil
            print("PASS single final lens, 30 callbacks to 1 placement, seat waits for layout")
            precondition(!deferredWorldUpdate && !deferredEffectsUpdate && !deferredViewLabelsUpdate && !deferredTroopsUpdate)
            precondition(!needsFullLabelUpdate && overlayCanvas.transform == .identity && !controller.isInteracting)
            precondition(effects.selection == [goal] && labels!.full == 1)
            let local = goal.panned(dx: -30, dy: 0)
            draw(local)
            precondition(labels!.full == 1 && effects.selection.count == 1)
            draw(goal.panned(dx: -111, dy: 0))
            precondition(labels!.full == 2 && effects.selection.count == 1)
            draw(initial)
            precondition(effects.selection == [goal,initial] && labels!.full == 3 && labels!.moved == 0)
            let wide = MapCamera(centerX:200,centerY:450,scale:7)
            draw(wide)
            precondition(effects.selection.last == wide && labels!.full == 4)
            let rotated = wide.oriented(heading: 1.2, pitch: 0.3)
            draw(rotated)
            precondition(effects.selection.last == rotated && needsFullLabelUpdate)
            overlayCanvas.transform = CGAffineTransform(tx: 20)
            mapFrozenForSheet = true
            settleLabels()
            precondition(overlayCanvas.transform == .identity && sharp == 1 && syncs == 1)
            mapFrozenForSheet = false
            controller.isInteracting = true
            clock += 20
            cruise()
            precondition(controller.focusPoint == nil)
            settleLabels()
            clock += 12
            cruise()
            precondition(controller.focusPoint == nil)
            clock += 0.01
            cruise()
            precondition(controller.focusPoint != nil)
            controller.lastUserTouchTime = clock
            consumeFocus()
            precondition(flights == 0)
            clock += 20
            consumeFocus()
            precondition(flights == 0)
            cruise()
            yieldDirectorToTouch()
            clock += 15
            consumeFocus()
            precondition(flights == 0)
            cruise()
            consumeFocus()
            precondition(flights == 1)
            pendingCamera = initial
            wakeForGesture()
            precondition(animation == nil && camera == initial)
            renderer!.isAwaitingFrame = true
            pendingCamera = MapCamera(centerX: initial.centerX + 3, centerY: initial.centerY, scale: initial.scale)
            wakeForGesture()
            precondition(renderer!.gestureWaiting && pendingCamera != nil)
            pendingCamera = initial
            wakeForGesture()
            precondition(!renderer!.gestureWaiting && pendingCamera == nil)
            renderer!.isAwaitingFrame = false
            controller.fly(x: 340, y: 450)
            yieldDirectorToTouch()
            consumeFocus()
            precondition(flights == 2)
            print("PASS paused landing, four deferred flags, translated/rotated/zoomed overlays, freeze, long drag, queued director, interruption and explicit focus")
        }
    }
    Fixture().testThermalLanding()
    Fixture().testFraming()
    Fixture().test()
    """
]

with tempfile.TemporaryDirectory(prefix="lgj-settle-") as tmp:
    src = Path(tmp) / "main.swift"
    exe = Path(tmp) / ("probe.exe" if os.name == "nt" else "probe")
    src.write_text("\n".join(source), encoding="utf8")
    subprocess.run([os.environ.get("SWIFTC", "swiftc"), "-swift-version", "5", str(src), "-o", str(exe)], check=True)
    subprocess.run([str(exe)], check=True)
