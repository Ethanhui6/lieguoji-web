import Foundation

/// CPU-only display-link and draw-request counters. UIKit callbacks, presentation and GPU
/// work are not measured. The companion script extracts old and new MapView.step verbatim.
final class CADisplayLink {
    let timestamp = 0.0
    var targetTimestamp = 1.0 / 120
    var valid = true
    func invalidate() { valid = false }
}
enum CATransaction {
    static func begin() {}
    static func setDisableActions(_ inactive: Bool) {}
    static func commit() {}
}
func CACurrentMediaTime() -> Double { 1 }
final class FrameFixture {
    final class Surface {
        var surface: Surface { self }
        var isAcquiring = false
        var isAwaitingFrame: Bool { isAcquiring }
        final class Labels { var isInteracting = false }
        var window: Int? = 1, metalLabels: Labels? = Labels(), pinnedFrameTime: Double?
        var samplesBeforeEncoding = false
        var gestureReadout: Surface? { nil }
        func interrupt() {}
        var enableSetNeedsDisplay = true, presentsWithTransaction = false
        var isMotionAnimating = false, hasActiveGPUFx = false
        var isAnimating: Bool { isMotionAnimating || hasActiveGPUFx }
        var reveal = 1.0
        func draw() { preconditionFailure("Only the asynchronous Metal label path is exercised here.") }
    }
    struct Controller {
        var sheetOpen = false, simDaysPerSecond = 0.0, drifting = true
        var revealClock: Int?, revealDone = false
    }
    enum Pace { case full, sheetHalf, glide, effect, ambient }
    var mtk: Surface? = Surface(), renderer: Surface? = Surface()
    var controller = Controller(), camera = MapCamera(centerX: 800, centerY: 450, scale: 12)
    let bounds = 0.1...40.0, mapSize = (1600.0, 900.0), viewport = (390.0, 844.0), scrollEdgeMargin = 26.0
    var animation: MapCameraFlight?
    var panMotion = MapPanMotion()
    var pendingCamera: MapCamera? {
        didSet { if pendingCamera == nil { gestureDrawRequested = false } }
    }
    var gestureDrawRequested = false, pendingPurePan = false, firstGestureSample: Double?
    var preparingDrawable = false, layouts = 0
    var link: CADisplayLink?, drift: CADisplayLink?, appliedFrameRange: Int?
    var linkPace = Pace.full, driftFrame = 0, velocity = CGPoint.zero
    var mapFrozenForSheet = false, isFlinging = false, fingerDragging = false, isDrawingInline = false
    var overlayTransformActive = false, deferredTroopsUpdate = false, ambientActive = false
    var canPresent: Bool { !mapFrozenForSheet && mtk?.window != nil }
    var needsMotionTail = false, needsFullLabelUpdate = false
    var submissionClock = MapSubmissionClock()
    var callbacks = 0, draws = 0, settled = 0, revealing = false

    func requestAsyncMetalRedraw(force: Bool = false) { draws += 1 }
    func pace(_ l: CADisplayLink, to next: Pace) { linkPace = next }
    func updateTroops(fastPan: Bool) {}
    func commitGestureSample() { firstGestureSample = nil }
    func scheduleClearPresentsWithTransactionIfIdle() {}
    func startLink() { if link == nil && canPresent { link = CADisplayLink() } }
    func advanceReveal() -> Bool { if revealing { draws += 1 }; return revealing }
    func settleLabels(cameraOverride: MapCamera? = nil) {
        settled += 1
        needsFullLabelUpdate = false
        if let cameraOverride { camera = cameraOverride }
    }
    func set(_ value: MapCamera, sync: Bool = false, skipLabels: Bool = false, fastPan: Bool = false) {
        camera = value.clamped(map: mapSize, viewport: viewport, margin: scrollEdgeMargin)
        layouts += 1
        if !preparingDrawable { draws += 1 }
    }
    func run(_ ticks: Int, legacy: Bool, drifting: Bool = false) {
        for _ in 0..<ticks {
            guard let l = drifting ? drift : link, l.valid else { break }
            callbacks += 1
            if drifting { legacy ? oldDriftStep(l) : driftStep(l) }
            else { legacy ? oldStep(l) : step(l) }
        }
    }
}

@main enum MapFrameDemandProbe {
    static func check(_ name: String, holding: Bool, playing: Bool, motion: Bool, effects: Bool,
                      before: (Int,Int), after: (Int,Int)) {
        for legacy in [true,false] {
            let f = FrameFixture()
            f.fingerDragging = holding
            f.controller.simDaysPerSecond = playing ? 1 : 0
            f.renderer?.isMotionAnimating = motion
            f.renderer?.hasActiveGPUFx = effects
            f.startLink()
            f.run(240, legacy: legacy)
            let expected = legacy ? before : after
            precondition((f.callbacks, f.draws) == expected, "\(name) legacy=\(legacy) \(f.callbacks) \(f.draws)")
            if !legacy && motion {
                f.renderer?.isMotionAnimating = false
                f.run(240, legacy: false)
                precondition(f.callbacks == 241 && f.draws == 241 && f.link == nil)
            }
        }
        print("\(name) ticks=\(before.0)->\(after.0) redraws=\(before.1)->\(after.1)")
    }
    static func main() {
        check("stationary", holding: true, playing: false, motion: false, effects: false,
              before: (240,0), after: (1,0))
        check("pausedFX", holding: true, playing: false, motion: false, effects: true,
              before: (240,240), after: (1,0))
        check("staticWake", holding: false, playing: false, motion: false, effects: false,
              before: (1,1), after: (1,0))
        check("manualMotion", holding: true, playing: false, motion: true, effects: false,
              before: (240,240), after: (240,240))
        check("march", holding: false, playing: true, motion: true, effects: false,
              before: (240,240), after: (240,240))
        check("battle", holding: false, playing: true, motion: false, effects: true,
              before: (240,240), after: (240,240))

        for legacy in [true,false] {
            let d = FrameFixture()
            d.drift = CADisplayLink()
            d.drift?.targetTimestamp = 1.0 / 30
            d.camera.centerX = 2000
            d.camera = d.camera.clamped(map: d.mapSize, viewport: d.viewport, margin: d.scrollEdgeMargin)
            d.run(240, legacy: legacy, drifting: true)
            precondition((d.callbacks, d.draws) == (legacy ? (240,240) : (1,0)))
        }
        let moving = FrameFixture()
        moving.drift = CADisplayLink()
        moving.run(240, legacy: false, drifting: true)
        precondition(moving.draws == 240 && moving.camera.centerX > 800)
        print("edgeDrift ticks=240->1 redraws=240->0 liveDrift=240")

        for async in [false, true] {
            let batch = FrameFixture()
            batch.fingerDragging = true
            batch.renderer?.samplesBeforeEncoding = async
            let origin = batch.camera
            for frame in 1...120 {
                var sample = origin.panned(dx: Double(frame), dy: -4)
                sample.scale += Double(frame) * 0.02
                batch.pendingCamera = sample
                let prior = batch.draws
                if frame == 1 { batch.wakeForGesture() } else { batch.run(1, legacy: false) }
                precondition(batch.draws == prior + 1) // first request without a display-link delay
                if async { precondition(batch.layouts == frame - 1 && batch.renderer?.metalLabels?.isInteracting == true) }
                batch.renderer?.isAcquiring = true
                for i in 1...4 {
                    batch.pendingCamera = sample.panned(dx: Double(i), dy: 1)
                    batch.wakeForGesture()
                }
                batch.renderer?.isAcquiring = false
                let latest = batch.pendingCamera
                batch.consumeGestureForDrawable()
                precondition(batch.camera == latest && batch.pendingCamera == nil && !batch.gestureDrawRequested)
                precondition(batch.draws == frame)
            }
            precondition(batch.layouts == (async ? 120 : 240))
        }
        let retry = FrameFixture()
        retry.renderer?.samplesBeforeEncoding = true
        retry.fingerDragging = true
        retry.pendingCamera = retry.camera.panned(dx: 30,dy: 1)
        retry.wakeForGesture()
        precondition(retry.layouts == 0 && retry.draws == 1)
        retry.run(1,legacy:false) // No drawable was acquired and there was no callback.
        precondition(retry.layouts == 1 && retry.draws == 2 && retry.pendingCamera == nil)
        retry.consumeGestureForDrawable()
        precondition(retry.layouts == 1)
        retry.mtk?.presentsWithTransaction = true
        retry.pendingCamera = retry.camera.panned(dx: 4, dy: 1)
        retry.run(1,legacy:false)
        precondition(retry.layouts == 2 && retry.pendingCamera == nil)
        print("PASS 120 pan + zoom frames, 600 samples, layouts 240 -> 120, immediate wake, fallback and retry")

        let blocked = FrameFixture()
        blocked.fingerDragging = true
        let initial = blocked.camera
        blocked.renderer?.isAcquiring = true
        for step in 1...30 {
            blocked.pendingCamera = initial.panned(dx: Double(step), dy: 3)
            blocked.wakeForGesture()
            blocked.run(1, legacy: false)
        }
        precondition(blocked.layouts == 0 && blocked.draws == 0 && blocked.camera == initial)
        blocked.mapFrozenForSheet = true
        blocked.consumeGestureForDrawable()
        precondition(blocked.pendingCamera != nil && blocked.layouts == 0)
        blocked.mapFrozenForSheet = false
        blocked.renderer?.isAcquiring = false
        blocked.pendingCamera = initial.panned(dx: 31, dy: 4)
        blocked.consumeGestureForDrawable()
        blocked.consumeGestureForDrawable()
        precondition(blocked.layouts == 1 && blocked.draws == 0 && !blocked.preparingDrawable)
        precondition(blocked.camera == initial.panned(dx: 31, dy: 4) && blocked.pendingCamera == nil)
        blocked.renderer?.isAcquiring = true
        blocked.pendingCamera = initial.panned(dx: 32, dy: 5)
        blocked.run(1, legacy: false)
        blocked.renderer?.isAcquiring = false
        blocked.run(1, legacy: false)
        precondition(blocked.draws == 1 && blocked.layouts == 2 && blocked.pendingCamera == nil)
        print("PASS 31 gesture updates, 1 layout, no redundant draw, hidden surface and retry")
        let f = FrameFixture()
        f.fingerDragging = true
        let start = f.camera
        for step in 1...12 {
            f.pendingCamera = start.panned(dx: Double(step), dy: 0)
            f.wakeForGesture()
            precondition(f.draws == 1 && f.camera == start.panned(dx: 1, dy: 0))
        }
        f.run(1, legacy: false)
        precondition(f.draws == 2 && f.pendingCamera == nil && f.camera == start.panned(dx: 12, dy: 0))
        f.needsFullLabelUpdate = true
        f.run(240, legacy: false)
        precondition(f.link == nil && f.settled == 0 && f.needsFullLabelUpdate)
        f.pendingCamera = start.panned(dx: 13, dy: 1)
        f.wakeForGesture()
        precondition(f.draws == 3 && f.camera == start.panned(dx: 13, dy: 1))
        f.fingerDragging = false
        f.run(240, legacy: false)
        precondition(f.link == nil && f.settled == 1)
        f.startLink()
        f.mapFrozenForSheet = true
        f.run(240, legacy: false)
        precondition(f.link == nil)
        f.mapFrozenForSheet = false
        f.revealing = true
        f.startLink()
        f.run(240, legacy: false)
        precondition(f.draws == 243)
        print("firstSample=immediate coalesced=11 wakeAfterHold=true settle=1 frozenTicks=1 revealDraws=240")

        var clock = MapSubmissionClock(), stats = FrameStatistics()
        for (time, running) in [(0.0,true),(0.01,true),(0.36,true),(300.0,false),(900.0,true),(900.02,true)] {
            if let delta = clock.interval(at: time, continuous: running) { stats.record(seconds: delta) }
        }
        clock.reset()
        precondition(clock.interval(at: 1000, continuous: true) == nil)
        let report = stats.summary()
        precondition(stats.samples.count == 3 && abs(report.peakMS - 350) < 0.0001 && report.over50 == 1)
        for (level, value) in [120,120,60,48].enumerated() {
            precondition(Energy.adaptiveGlideFPS(preferred: 120, highSpeed: false, interactive: true, thermalLevel: level) == value)
            precondition(Energy.adaptiveGlideFPS(preferred: 30, highSpeed: false, interactive: true, thermalLevel: level) == 30)
        }
        print("samples=\(stats.samples.count) peakMs=\(report.peakMS) over50=\(report.over50) idleGapExcluded=true thermalChecks=8")
    }
}
