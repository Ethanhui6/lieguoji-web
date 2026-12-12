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

struct AppearanceButtonBridge: UIViewRepresentable {
    let anchor: AppearanceAnchor
    let key: String
    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        anchor.attach(view, for: key)
        return view
    }
    func updateUIView(_ view: UIView, context: Context) { anchor.attach(view, for: key) }
}

@MainActor final class AppearanceAnchor {
    private final class WeakView {
        weak var view: UIView?
        init(_ view: UIView) { self.view = view }
    }
    private var buttons = [String: WeakView]()
    private weak var previous: UIView?
    func attach(_ view: UIView, for key: String) { buttons[key] = WeakView(view) }

    // Capture only the current settings drawer. Underlying Metal content stays live.
    func reveal(_ next: AppAppearanceMode, reduced: Bool, apply: () -> Void) {
        guard let button = buttons[next.rawValue]?.view ?? buttons.values.compactMap({ $0.view }).first,
              let window = button.window else { apply(); return }
        var parent = window.rootViewController
        while let top = parent?.presentedViewController { parent = top }
        let source = parent?.viewIfLoaded ?? button.superview ?? button
        let origin = button.convert(CGPoint(x: button.bounds.midX, y: button.bounds.midY), to: source)
        let frame = source.bounds
        let snapshot = source.snapshotView(afterScreenUpdates: false)
        previous?.removeFromSuperview()
        if let snapshot {
            snapshot.isUserInteractionEnabled = false
            snapshot.accessibilityElementsHidden = true
            snapshot.frame = frame
            snapshot.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            source.addSubview(snapshot)
            previous = snapshot
        }
        window.traitOverrides[GameAppearanceTrait.self] = next
        apply()
        guard let snapshot else { return }
        let radius = hypot(max(origin.x, frame.width - origin.x), max(origin.y, frame.height - origin.y)) + 4
        guard radius.isFinite, !reduced, !UIAccessibility.isReduceMotionEnabled, frame.contains(origin) else {
            UIView.animate(withDuration: 0.10, animations: { snapshot.alpha = 0 }) { _ in snapshot.removeFromSuperview() }
            return
        }
        func path(_ r: CGFloat) -> CGPath {
            let p = UIBezierPath(rect: snapshot.bounds)
            p.append(UIBezierPath(ovalIn: CGRect(x: origin.x - r, y: origin.y - r, width: 2 * r, height: 2 * r)))
            return p.cgPath
        }
        let mask = CAShapeLayer()
        mask.frame = snapshot.bounds
        mask.fillRule = .evenOdd
        let start = path(0.5), end = path(radius)
        mask.path = end
        snapshot.layer.mask = mask
        let animation = CABasicAnimation(keyPath: "path")
        animation.fromValue = start
        animation.toValue = end
        animation.timingFunction = CAMediaTimingFunction(controlPoints: 0.24, 0.74, 0.28, 1)
        animation.duration = 0.42
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak snapshot] in snapshot?.removeFromSuperview() }
        mask.add(animation, forKey: "appearance.reveal")
        CATransaction.commit()
    }
}
