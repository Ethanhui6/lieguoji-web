import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

enum DrawerPresentationPolicy {
    static func settled(
        sidebar: Bool,
        appeared: Bool,
        transitionComplete: Bool,
        reducedMotion: Bool
    ) -> Bool {
        reducedMotion || (transitionComplete && (sidebar || appeared))
    }

    static func padding(top: CGFloat, minY: CGFloat) -> CGFloat {
        guard top.isFinite, minY.isFinite, top >= 0 else { return 0 }
        let raw = top - minY + 6
        guard raw > 0 else { return 0 }
        return (min(raw, 72) * 2).rounded() / 2
    }

    static func feedback(
        previous: String?,
        current: String?,
        detentChanged: Bool,
        enabled: Bool
    ) -> Bool {
        guard enabled,
              detentChanged,
              let previous = previous,
              let current = current,
              !previous.isEmpty else {
            return false
        }
        return previous == current
    }
}
