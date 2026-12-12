import SwiftUI
import UIKit

/// Bridge the palette independently of light/dark so two light appearances can differ.
private struct GameAppearanceKey: EnvironmentKey, UITraitBridgedEnvironmentKey {
    static let defaultValue = AppAppearanceMode.system
    static func read(from traitCollection: UITraitCollection) -> AppAppearanceMode {
        traitCollection[GameAppearanceTrait.self]
    }
    static func write(to mutableTraits: inout UIMutableTraits, value: AppAppearanceMode) {
        mutableTraits[GameAppearanceTrait.self] = value
    }
}

extension EnvironmentValues {
    var gameAppearance: AppAppearanceMode {
        get { self[GameAppearanceKey.self] }
        set { self[GameAppearanceKey.self] = newValue }
    }
}

/// Reassert the preference at the presentation boundary without resetting the drawer.
struct SheetAppearance: ViewModifier {
    @AppStorage(AppAppearanceMode.storageKey) private var value = AppAppearanceMode.obsidian.rawValue
    func body(content: Content) -> some View {
        let mode = AppAppearanceMode(rawValue: value) ?? .obsidian
        return content
            .environment(\.gameAppearance, mode)
            .preferredColorScheme(mode.colorScheme)
    }
}

struct AppearanceWindowBridge: UIViewRepresentable {
    let mode: AppAppearanceMode

    final class WindowTrackingView: UIView {
        var appearance = AppAppearanceMode.system
        override func didMoveToWindow() {
            super.didMoveToWindow()
            window?.traitOverrides[GameAppearanceTrait.self] = appearance
            // SwiftUI 宿主切入与旋转期间也让窗口底色接住完整安全区。
            window?.backgroundColor = UIColor(GiltTokens.Palette.canvas)
        }
    }
    func makeUIView(context: Context) -> WindowTrackingView {
        let view = WindowTrackingView()
        view.isUserInteractionEnabled = false
        return view
    }
    func updateUIView(_ view: WindowTrackingView, context: Context) {
        view.appearance = mode
        view.window?.traitOverrides[GameAppearanceTrait.self] = view.appearance
    }
}

/// 窗口只旁听触点。拒绝手势识别本身，按钮、列表和抽屉仍然收到原始事件。
@MainActor final class AppearanceTouchView: UIView, UIGestureRecognizerDelegate {
    private let observer = UITapGestureRecognizer(target: nil, action: nil)
    private var point: CGPoint?
    private var sampledAt: CFTimeInterval = 0

    override func didMoveToWindow() {
        super.didMoveToWindow()
        observer.view?.removeGestureRecognizer(observer)
        point = nil
        guard let window else { return }
        observer.cancelsTouchesInView = false
        observer.delaysTouchesBegan = false
        observer.delaysTouchesEnded = false
        observer.delegate = self
        window.addGestureRecognizer(observer)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        point = nil
        if let window, bounds.contains(touch.location(in: self)) {
            point = touch.location(in: window)
            sampledAt = CACurrentMediaTime()
        }
        return false
    }

    func origin(in window: UIWindow) -> CGPoint? {
        defer { point = nil }
        let frame = convert(bounds, to: window).intersection(window.bounds)
        guard frame.width > 0, frame.height > 0 else { return nil }
        if let point, frame.insetBy(dx: -2, dy: -2).contains(point),
           CACurrentMediaTime() - sampledAt < 1.2 { return point }
        // 外接键盘、辅助功能及没有可用触点的激活使用按键可见部分的中心。
        return CGPoint(x: frame.midX, y: frame.midY)
    }
}

struct AppearanceButtonBridge: UIViewRepresentable {
    let anchor: AppearanceAnchor
    let key: String
    func makeUIView(context: Context) -> AppearanceTouchView {
        let view = AppearanceTouchView()
        view.isUserInteractionEnabled = false
        anchor.attach(view, for: key)
        return view
    }
    func updateUIView(_ view: AppearanceTouchView, context: Context) { anchor.attach(view, for: key) }
}

@MainActor final class AppearanceAnchor {
    private final class WeakView {
        weak var view: AppearanceTouchView?
        init(_ view: AppearanceTouchView) { self.view = view }
    }
    private var buttons = [String: WeakView]()
    func attach(_ view: AppearanceTouchView, for key: String) { buttons[key] = WeakView(view) }

    func reveal(_ next: AppAppearanceMode, trigger: AppAppearanceMode? = nil, reduced: Bool, apply: () -> Void) {
        let button = buttons[(trigger ?? next).rawValue]?.view
        guard let window = button?.window ?? buttons.values.compactMap({ $0.view?.window }).first else {
            apply()
            return
        }
        let origin = button?.origin(in: window) ?? CGPoint(x: window.bounds.midX, y: window.bounds.midY)
        // 只允许一张旧画面。旧动画的清理只作用于自身，不能写回先前的主题。
        window.subviews.compactMap { $0 as? AppearanceReveal }.forEach { $0.finish() }
        let capture = AppearanceReveal.capture(in: window)
        window.traitOverrides[GameAppearanceTrait.self] = next
        apply()
        window.backgroundColor = UIColor(GiltTokens.Palette.canvas)
        capture?.start(at: origin, reduced: reduced || UIAccessibility.isReduceMotionEnabled)
    }
}

/// 同一组方向贯穿每一关键帧，半径单调增大。细小高频笔触只在墨缘上，不逐帧制造随机粒子。
enum AppearanceInkWave {
    static let duration: TimeInterval = 1.0
    static let times: [Double] = [0, 0.075, 0.21, 0.41, 0.68, 0.88, 1]
    static let scales: [CGFloat] = [0, 0.026, 0.106, 0.37, 0.79, 1.02, 1.14]

    static func extent(in bounds: CGRect, at origin: CGPoint) -> CGFloat {
        let dx = max(origin.x - bounds.minX, bounds.maxX - origin.x)
        let dy = max(origin.y - bounds.minY, bounds.maxY - origin.y)
        return hypot(dx, dy) + 6
    }

    static func directions(count: Int) -> [CGPoint] {
        (0..<count).map { i in
            let angle = CGFloat(i) * (2 * CGFloat.pi / CGFloat(count))
            let swell = 0.036 * sin(angle * 3 + 0.7) + 0.019 * cos(angle * 7)
            let fiber = 0.010 * cos(angle * 17 + 0.3) + 0.007 * sin(angle * 31)
            let r = 1 + swell + fiber
            return CGPoint(x: r * cos(angle), y: r * sin(angle))
        }
    }

    static let normal = directions(count: 144)
    static let economical = directions(count: 72)
}

@MainActor private final class AppearanceReveal: UIView {
    private var capturedSize: CGSize = .zero
    private var capturedInsets: UIEdgeInsets?
    private var ended = false

    static func capture(in window: UIWindow) -> AppearanceReveal? {
        guard window.windowScene?.activationState == .foregroundActive, !window.bounds.isEmpty,
              let snapshot = window.snapshotView(afterScreenUpdates: false) else { return nil }
        let cover = AppearanceReveal(frame: window.bounds)
        cover.capturedSize = window.bounds.size
        cover.isUserInteractionEnabled = false
        cover.accessibilityElementsHidden = true
        cover.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        snapshot.frame = cover.bounds
        snapshot.isUserInteractionEnabled = false
        cover.addSubview(snapshot)
        window.addSubview(cover)
        cover.capturedInsets = cover.safeAreaInsets
        let center = NotificationCenter.default
        center.addObserver(cover, selector: #selector(finish), name: UIApplication.willResignActiveNotification, object: nil)
        center.addObserver(cover, selector: #selector(finish), name: UIApplication.didReceiveMemoryWarningNotification, object: nil)
        center.addObserver(cover, selector: #selector(finish), name: UIScene.willDeactivateNotification, object: window.windowScene)
        return cover
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if capturedSize != bounds.size { finish() }
    }
    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        if let capturedInsets, capturedInsets != safeAreaInsets { finish() }
    }

    @objc func finish() {
        guard !ended else { return }
        ended = true
        NotificationCenter.default.removeObserver(self)
        layer.mask?.sublayers?.forEach { $0.removeAllAnimations() }
        layer.mask = nil
        layer.removeAllAnimations()
        removeFromSuperview()
    }

    func start(at origin: CGPoint, reduced: Bool) {
        guard !ended else { return }
        let extent = AppearanceInkWave.extent(in: bounds, at: origin)
        guard !reduced, bounds.contains(origin), extent.isFinite else {
            UIView.animate(withDuration: 0.14, animations: { self.alpha = 0 }) { [weak self] _ in self?.finish() }
            return
        }
        let economical = ProcessInfo.processInfo.isLowPowerModeEnabled || ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue
        let vectors = economical ? AppearanceInkWave.economical : AppearanceInkWave.normal
        let mask = CALayer()
        mask.frame = bounds
        // 不叠加全屏渐变和发光。共用轮廓，错开几像素形成干湿过渡。
        let bands: [(inset: CGFloat, opacity: Float)] = economical ? [(0, 1), (4, 0.30)] : [(0, 1), (4, 0.40), (9, 0.18)]
        let curves = [
            CAMediaTimingFunction(controlPoints: 0.24, 0.50, 0.48, 0.75),
            CAMediaTimingFunction(controlPoints: 0.38, 0.20, 0.64, 0.53),
            CAMediaTimingFunction(controlPoints: 0.32, 0.21, 0.64, 0.61),
            CAMediaTimingFunction(controlPoints: 0.30, 0.38, 0.60, 0.67),
            CAMediaTimingFunction(controlPoints: 0.32, 0.38, 0.66, 0.72),
            CAMediaTimingFunction(controlPoints: 0.27, 0.32, 0.60, 1)
        ]
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { [weak self] in self?.finish() }
        for band in bands {
            let edge = CAShapeLayer()
            edge.frame = bounds
            edge.fillRule = .evenOdd
            edge.opacity = band.opacity
            let paths: [CGPath] = AppearanceInkWave.scales.map { scale in
                let radius = max(0.1, extent * scale - band.inset)
                let path = CGMutablePath()
                path.addRect(bounds)
                for (index, vector) in vectors.enumerated() {
                    let p = CGPoint(x: origin.x + radius * vector.x, y: origin.y + radius * vector.y)
                    if index == 0 { path.move(to: p) } else { path.addLine(to: p) }
                }
                path.closeSubpath()
                return path
            }
            edge.path = paths.last
            mask.addSublayer(edge)
            let wave = CAKeyframeAnimation(keyPath: "path")
            wave.values = paths
            wave.keyTimes = AppearanceInkWave.times.map { NSNumber(value: $0) }
            wave.timingFunctions = curves
            wave.duration = AppearanceInkWave.duration
            edge.add(wave, forKey: "appearance.ink")
        }
        layer.mask = mask
        CATransaction.commit()
    }
}
