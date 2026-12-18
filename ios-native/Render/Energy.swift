import Foundation
#if canImport(UIKit)
import UIKit

/// v16.2.0 现代化窗口屏幕参数读取器（取代全仓 11 处已废弃的 `UIScreen.main`）：
/// 从当前活跃 `UIWindowScene` 实时获取像素密度、方向自适应边界、硬件最高刷新率与顶部安全区，
/// 彻底解决横竖屏旋转、iPad 分屏与外接显示下的宽度滞后与帧率上限误判。
enum DisplayScreenMetrics {
    @MainActor
    static var activeWindow: UIWindow? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let active = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
        return active?.windows.first(where: \.isKeyWindow) ?? active?.windows.first
    }

    @MainActor
    static var activeScreen: UIScreen? {
        activeWindow?.windowScene?.screen
            ?? UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.screen }.first
    }

    @MainActor
    static var scale: CGFloat {
        max(1, activeScreen?.scale ?? 2)
    }

    @MainActor
    static var bounds: CGRect {
        if let w = activeWindow, w.bounds.width > 0, w.bounds.height > 0 { return w.bounds }
        if let s = activeScreen, s.bounds.width > 0, s.bounds.height > 0 { return s.bounds }
        return CGRect(x: 0, y: 0, width: 393, height: 852)
    }

    @MainActor
    static var maximumFramesPerSecond: Int {
        max(15, activeScreen?.maximumFramesPerSecond ?? 60)
    }

    @MainActor
    static var safeAreaTop: CGFloat {
        let raw = activeWindow?.safeAreaInsets.top ?? 0
        if raw >= 20 { return raw }
        let sz = bounds.size
        return max(sz.width, sz.height) >= 812 ? 54 : 20
    }
}
#endif

/// One map's draw-start to command-submission time, including waits on the CPU.
/// Never use the gap between submissions as render cost: the display link can
/// intentionally be asleep, throttled by a sheet, or running at a lower cadence.
struct MapFramePacing {
    private var ceiling = 0
    private var interactive = false
    private var fps = 0
    private var lastSample: Double?
    private var changedAt = -Double.infinity
    private var expensiveFrames = 0
    private var lateInteractionFrames = 0
    private var yieldUntil = -Double.infinity
    private var lightSince: Double?
    private var lightFrames = 0

    private func stale(at now: Double) -> Bool {
        guard let lastSample else { return false }
        return now < lastSample || now - lastSample > 0.20
    }

    /// The caller's request already includes the player's and thermal limits.
    /// Starting a drag must never inherit a previous cruise's reduced cadence.
    mutating func target(requested: Int, maximum: Int, interactive: Bool, at now: Double) -> Int {
        let limit = max(15, min(120, requested, maximum))
        if ceiling != limit || self.interactive != interactive || stale(at: now) {
            self = MapFramePacing()
            ceiling = limit
            self.interactive = interactive
            fps = limit
        }
        return fps
    }

    private var lower: Int {
        if fps > 80 { return 80 }
        if fps > 60 { return 60 }
        if interactive || fps <= 30 { return fps }
        if fps > 48 { return 48 }
        return fps > 40 ? 40 : 30
    }

    private var higher: Int {
        if fps < 40 { return min(ceiling, 40) }
        if fps < 48 { return min(ceiling, 48) }
        if fps < 60 { return min(ceiling, 60) }
        if fps < 80 { return min(ceiling, 80) }
        return ceiling
    }

    mutating func record(at now: Double, drawSeconds: Double, gpuSeconds: Double = 0, interactive: Bool, cruising: Bool) {
        guard interactive != cruising, self.interactive == interactive, fps > 0,
              now.isFinite, drawSeconds.isFinite, drawSeconds > 0, drawSeconds < 0.20,
              !stale(at: now) else {
            self = MapFramePacing()
            return
        }
        lastSample = now
        // During a drag, shed speculative simulation work before asking for
        // fewer frames. Ignore isolated stalls and the normal cadence of a
        // 30 Hz setting. GPU and drawable waits overlap with CPU work.
        if interactive {
            let cost = gpuSeconds.isFinite && gpuSeconds > 0 && gpuSeconds < 1
                ? max(drawSeconds, gpuSeconds) : drawSeconds
            let overdue = cost >= max(0.025, 1.5 / Double(fps))
            lateInteractionFrames = overdue ? min(3, lateInteractionFrames + 1) : 0
            if lateInteractionFrames == 3 { yieldUntil = now + 0.15 }
        }
        // The GPU and CPU overlap. Never add the two intervals or transfer
        // pressure from a previous cruise to an active gesture.
        let gpu = cruising && gpuSeconds.isFinite && gpuSeconds > 0 && gpuSeconds < 1 ? gpuSeconds : 0
        let frameCost = max(drawSeconds, gpu)
        let expensive = frameCost * Double(fps) >= 0.90
        expensiveFrames = expensive ? min(8, expensiveFrames + 1) : max(0, expensiveFrames - 2)
        if expensiveFrames == 8, lower < fps, now - changedAt >= 0.25 {
            fps = lower
        } else if fps < ceiling, frameCost * Double(higher) <= 0.70 {
            // Compare with the *next* budget. A 9 ms draw fits 80 Hz but
            // cannot sustain 120 Hz, however long the current cadence lasts.
            if lightSince == nil { lightSince = now }
            lightFrames += 1
            guard lightFrames >= 24, now - (lightSince ?? now) >= 1 else { return }
            fps = higher
        } else {
            lightSince = nil
            lightFrames = 0
            return
        }
        expensiveFrames = 0
        lightSince = nil
        lightFrames = 0
        changedAt = now
    }

    /// Only defer speculative local work during a currently overloaded gesture.
    func deferPrefetch(at now: Double, dragging: Bool, speed: Int, remote: Bool) -> Bool {
        guard !remote, speed > 0, dragging, interactive, lastSample != nil,
              now.isFinite, !stale(at: now) else { return false }
        return now < yieldUntil || (speed >= 16 && (fps < ceiling || expensiveFrames == 8))
    }
}

/// How hard the phone may work: the thermal state and Low Power Mode. When the phone runs warm the
/// map draws at fewer frames, the simulation leaves the processor idle for longer between steps and
/// the decorative effects (waves, battle smoke) rest, so it cools instead of heating further.
enum Energy {
    /// 发热时自动降档 (推演与画面); off, the phone's warmth is ignored.
    static var autoCool = true
    /// 推演占用: the share of real time the simulation may keep a core busy when the phone is cool.
    static var load = 0.8
    /// 0 cool, 1 warm (fair), 2 hot (serious or Low Power Mode), 3 critical.
    static var level: Int {
        #if canImport(UIKit)
        guard autoCool else { return 0 }
        let p = ProcessInfo.processInfo
        let t: Int
        switch p.thermalState {
        case .nominal: t = 0
        case .fair: t = 1
        case .serious: t = 2
        case .critical: t = 3
        @unknown default: t = 1
        }
        return p.isLowPowerModeEnabled ? max(t, 2) : t
        #else
        return 0
        #endif
    }
    static var hot: Bool { level >= 2 }
    /// v16.10.0 纯 GPU 天气/氛围特效强度温控缩放（nominal=1.0，fair=0.65，serious/critical/低电量=0.0 彻底省电）。
    static var weatherIntensityScale: Float {
        switch level {
        case 0: return 1.0
        case 1: return 0.65
        default: return 0.0
        }
    }
    /// 当前温控中文状态标签（用于帧率/功耗诊断悬浮条）。
    static var thermalLabel: String {
        switch level {
        case 0: return "清凉"
        case 1: return "温和"
        case 2: return "发热降频"
        default: return "过热保护"
        }
    }
    /// The share of real time the simulation may keep a core busy (the rest it sleeps).
    static var duty: Double {
        let safeLoad = load.isFinite ? load : 0.8
        let idx = max(0, min(3, level))
        let scales = [1.0, 0.8, 0.55, 0.4]
        return max(0.2, min(1.0, safeLoad) * scales[idx])
    }
    /// Interactive map pan/pinch/fling frame-rate floor by thermal state (v39.2.4 ProMotion 120Hz 优先):
    /// - `.nominal` (0): 满血 120fps（遵循玩家设置上限）
    /// - `.fair` (1): 交互保持 120fps，静置观战保持 80fps（不再刚温热就腰斩至 60fps）
    /// - `.serious` (2): 交互 60fps，静置 48fps
    /// - `.critical` (3): 交互 48fps，静置 30fps
    static func mapFPS(preferred: Int, interactive: Bool) -> Int {
        let base = max(30, min(120, preferred))
        switch level {
        case 0: return base
        case 1: return min(base, interactive ? 120 : 80)
        case 2: return min(base, interactive ? 60 : 48)
        default: return min(base, interactive ? 48 : 30)
        }
    }
    /// Marching / background animation display-link cadence by thermal state.
    static func glideFPS(preferred: Int) -> Int {
        let base = max(15, min(120, preferred))
        switch level {
        case 0: return base
        case 1: return min(base, 80)
        case 2: return min(base, 60)
        default: return min(base, 30)
        }
    }
    /// v39.2.4 ProMotion 120Hz 全链路丝滑自适应节拍（对齐 120Hz/80Hz/60Hz/48Hz/40Hz/30Hz 原生刷新档）：
    /// - 手指拖拽/缩放/飞镜中（`interactive == true`）：清凉/温和直上满血 `120Hz`，消除松手前后顿差；
    /// - 常规观战行军（`highSpeed == false`）：正式解锁 `120Hz`（清凉 120、温和 80、发热 60、过热 30）；
    /// - 高倍速快进（`highSpeed == true`）：巡航上限 60Hz，过热时继续降至 40/30Hz。
    static func adaptiveGlideFPS(preferred: Int, highSpeed: Bool, interactive: Bool, thermalLevel: Int? = nil) -> Int {
        let lv = max(0, min(3, thermalLevel ?? level))
        if interactive {
            let base = max(30, min(120, preferred))
            switch lv {
            case 0: return base
            case 1: return min(base, 120)
            case 2: return min(base, 60)
            default: return min(base, 48)
            }
        }
        let base = max(15, min(120, preferred))
        if highSpeed {
            switch lv {
            case 0, 1: return min(base, 60)
            case 2: return min(base, 40)
            default: return min(base, 30)
            }
        }
        switch lv {
        case 0: return base
        case 1: return min(base, 80)
        case 2: return min(base, 60)
        default: return min(base, 30)
        }
    }
    /// A still camera with only sky particles need not repaint every city and
    /// border at the combat cadence. Touch, army movement and combat bypass this.
    static func mapEffectFPS(preferred: Int, combat: Bool, thermalLevel: Int? = nil) -> Int {
        let heat = max(0, min(3, thermalLevel ?? level))
        let cap = combat ? (heat >= 3 ? 24 : (heat == 2 ? 40 : 60)) : (heat == 0 ? 30 : 24)
        return min(cap, max(15, preferred))
    }

    static func animateWaves(playing: Bool, enabled: Bool, visible: Bool, reducedMotion: Bool,
                             thermalLevel: Int? = nil) -> Bool {
        playing && enabled && visible && !reducedMotion && (thermalLevel ?? level) < 2
    }

    /// Decorative CoreAnimation effect cadence by thermal state.
    static func effectFPS(preferred: Int) -> Int {
        let base = max(15, min(120, preferred))
        switch level {
        case 0: return base
        case 1: return min(base, 60)
        case 2: return min(base, 40)
        default: return min(base, 24)
        }
    }
}

/// Hysteretic render-scale controller that prevents distracting sharpness
/// oscillation when thermal state hovers near a boundary. Never changes
/// drawable scale mid-gesture; requires sustained heat to step down and a
/// longer cool dwell before stepping back up.
struct ThermalScalePolicy: Equatable, Sendable {
    static let seriousDownDwell: Double = 4.0
    static let criticalDownDwell: Double = 1.5
    static let recoverUpDwell: Double = 12.0
    static let minDelta: Double = 0.04

    private(set) var currentScale: Double = 0
    private var lastBase: Double = 0
    private var lastAutoCool: Bool = true
    private var pendingTarget: Double?
    private var pendingSince: Double?
    private(set) var recheckAt: Double?

    static func targetScale(preferred: Double, deviceScale: Double, thermalLevel: Int, autoCool: Bool) -> Double {
        let safeDevice = deviceScale.isFinite && deviceScale >= 1 ? min(4.0, deviceScale) : 2.0
        let safePref = preferred.isFinite && preferred >= 1 ? preferred : safeDevice
        let full = max(1.0, min(safeDevice, safePref))
        guard autoCool else { return full }
        let heat = max(0, min(3, thermalLevel))
        switch heat {
        case 0, 1:
            return full
        case 2:
            return min(full, max(1.25, (full * 0.84 * 20).rounded() / 20))
        default:
            return min(full, max(1.10, (full * 0.72 * 20).rounded() / 20))
        }
    }

    mutating func evaluate(
        preferred: Double,
        deviceScale: Double,
        thermalLevel: Int,
        interactive: Bool,
        autoCool: Bool,
        at now: Double
    ) -> Double {
        let base = Self.targetScale(preferred: preferred, deviceScale: deviceScale, thermalLevel: 0, autoCool: false)
        let desired = Self.targetScale(preferred: preferred, deviceScale: deviceScale, thermalLevel: thermalLevel, autoCool: autoCool)

        // First sample or explicit player quality / display-scale / autoCool change applies immediately.
        if currentScale <= 0 || abs(base - lastBase) >= 0.01 || autoCool != lastAutoCool {
            lastBase = base
            lastAutoCool = autoCool
            currentScale = desired
            pendingTarget = nil
            pendingSince = nil
            recheckAt = nil
            return currentScale
        }

        // Keep measuring heat through a drag. A cool interval during the
        // gesture must invalidate the old deadline even if no frame was drawn.
        guard now.isFinite else { return currentScale }

        if abs(desired - currentScale) < Self.minDelta {
            pendingTarget = nil
            pendingSince = nil
            recheckAt = nil
            return currentScale
        }

        let steppingDown = desired < currentScale
        let requiredDwell: Double
        if steppingDown {
            requiredDwell = thermalLevel >= 3 ? Self.criticalDownDwell : Self.seriousDownDwell
        } else {
            requiredDwell = Self.recoverUpDwell
        }

        if pendingTarget != desired || pendingSince == nil || now < (pendingSince ?? now) {
            pendingTarget = desired
            pendingSince = now
        }
        let deadline = (pendingSince ?? now) + requiredDwell
        recheckAt = deadline
        // Never reallocate a drawable under a finger or while coasting.
        if !interactive && now >= deadline {
            currentScale = desired
            pendingTarget = nil
            pendingSince = nil
            recheckAt = nil
        }
        return currentScale
    }
}
