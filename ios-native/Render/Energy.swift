import Foundation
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
        max(60, activeScreen?.maximumFramesPerSecond ?? 60)
    }

    @MainActor
    static var safeAreaTop: CGFloat {
        let raw = activeWindow?.safeAreaInsets.top ?? 0
        if raw >= 20 { return raw }
        let sz = bounds.size
        return max(sz.width, sz.height) >= 812 ? 54 : 20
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
    /// Interactive map pan/pinch/fling frame-rate floor by thermal state:
    /// - `.nominal` (0): 60–120fps (honours user setting)
    /// - `.fair` (1): 60fps (never drops to 30fps on `.fair`)
    /// - `.serious` (2): 60fps during active user gesture, 45fps idle
    /// - `.critical` (3): 45fps during active user gesture, 30fps idle
    static func mapFPS(preferred: Int, interactive: Bool) -> Int {
        let base = max(30, min(120, preferred))
        switch level {
        case 0: return base
        case 1: return min(base, 60)
        case 2: return min(base, interactive ? 60 : 45)
        default: return min(base, interactive ? 45 : 30)
        }
    }
    /// Marching / background animation display-link cadence by thermal state (never drops to 30fps on `.fair`).
    static func glideFPS(preferred: Int) -> Int {
        let base = max(15, min(120, preferred))
        switch level {
        case 0: return base
        case 1: return min(base, 60)
        case 2: return min(base, 40)
        default: return min(base, 30)
        }
    }
    /// v33.0.0 阶段 C3：ProMotion 120Hz ↔ 60/40/30/24Hz 智能自适应行军与极速推演帧率节拍（严格对齐 120Hz 整除因子）：
    /// - 手指拖拽/缩放/飞镜中（`interactive == true`）：直上满血 `mapFPS`（清凉 120Hz / 温和 60Hz）；
    /// - 常规观战行军（`highSpeed == false`）：封顶 60Hz（清凉/温和 60、发热 40、过热 30），丝滑且省电；
    /// - 高倍速快进（`highSpeed == true`）：非触控时锁定 40Hz/30Hz/24Hz 整除档，释放 GPU 功耗预算与散热余量给推演核。
    static func adaptiveGlideFPS(preferred: Int, highSpeed: Bool, interactive: Bool, thermalLevel: Int? = nil) -> Int {
        let lv = max(0, min(3, thermalLevel ?? level))
        if interactive {
            let base = max(30, min(120, preferred))
            switch lv {
            case 0: return base
            case 1: return min(base, 60)
            case 2: return min(base, 60)
            default: return min(base, 40)
            }
        }
        let base = max(15, min(120, preferred))
        if highSpeed {
            switch lv {
            case 0: return min(base, 40)
            case 1: return min(base, 30)
            case 2: return min(base, 30)
            default: return min(base, 24)
            }
        }
        switch lv {
        case 0: return min(base, 60)
        case 1: return min(base, 60)
        case 2: return min(base, 40)
        default: return min(base, 30)
        }
    }
    /// Decorative CoreAnimation effect cadence by thermal state.
    static func effectFPS(preferred: Int) -> Int {
        let base = max(15, min(60, preferred))
        switch level {
        case 0: return base
        case 1: return min(base, 45)
        case 2: return min(base, 30)
        default: return min(base, 15)
        }
    }
}
