import SwiftUI

/// Legacy cut-paper shape retained for miniature cartographic accents (e.g. atlas preview chips).
struct FolioSlip: InsettableShape {
    var cut: CGFloat = 4
    private var inset: CGFloat = 0

    init(cut: CGFloat = 4) { self.cut = cut }

    func inset(by amount: CGFloat) -> FolioSlip {
        var copy = self
        copy.inset += amount
        return copy
    }

    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: inset, dy: inset)
        guard r.width > 0, r.height > 0 else { return Path() }
        let radius = max(0, min(cut * 2.2, min(r.width, r.height) * 0.5))
        return Path(roundedRect: r, cornerRadius: radius, style: .continuous)
    }
}

/// Refined Apple-grade floating Liquid-Glass HUD capsule with true continuous pill geometry,
/// overhead specular sheen, dual hairline bevel, and two-tier contact + ambient elevation.
struct FolioPaper: View {
    var columns: Int = 1
    var vertical = false
    var radius: CGFloat? = nil
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Group {
            if let radius {
                glassSurface(RoundedRectangle(cornerRadius: radius, style: .continuous))
            } else {
                // Full continuous capsule achieves exact concentric curvature on 44pt top bars,
                // 52pt portrait bottom docks, 36pt clean-map chips, and 52pt vertical rails.
                glassSurface(Capsule(style: .continuous))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func glassSurface<S: InsettableShape>(_ shape: S) -> some View {
        let topSheen = LinearGradient(
            colors: [
                GiltTokens.Palette.hudHighlight.opacity(colorScheme == .dark ? 0.14 : 0.36),
                GiltTokens.Palette.hudHighlight.opacity(colorScheme == .dark ? 0.03 : 0.08),
                Color.clear
            ],
            startPoint: .top,
            endPoint: UnitPoint(x: 0.5, y: 0.52)
        )
        return ZStack {
            shape.fill(.ultraThinMaterial)
            shape.fill(GiltTokens.Palette.hudSurface)
            shape.fill(topSheen)
            shape.strokeBorder(GiltTokens.Palette.cardTopRim, lineWidth: colorScheme == .dark ? 0.9 : 0.8)
            shape.inset(by: 0.75).strokeBorder(GiltTokens.Palette.hudBorder.opacity(colorScheme == .dark ? 0.34 : 0.28), lineWidth: 0.45)
        }
        .shadow(
            color: colorScheme == .dark ? GiltTokens.Palette.mapScrim.opacity(0.32) : GiltTokens.Palette.shadowLift.opacity(0.65),
            radius: 2.5,
            x: 0,
            y: 1
        )
        .shadow(
            color: colorScheme == .dark ? GiltTokens.Palette.mapScrim.opacity(0.46) : GiltTokens.Palette.shadowLift.opacity(0.95),
            radius: colorScheme == .dark ? 14 : 11,
            x: 0,
            y: colorScheme == .dark ? 6 : 4
        )
    }
}

/// Exact Apple-concentric active glass lens inside floating capsules:
/// `Capsule(style: .continuous)` naturally satisfies `R_inner = R_outer - inset` on both
/// horizontal pill bars (`26 - 4 = 22`) and 44×44 square vertical rail buttons (perfect circle `22`).
struct FolioSelection: View {
    var vertical = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let lens = Capsule(style: .continuous)
        let lensSheen = LinearGradient(
            colors: [
                GiltTokens.Palette.hudHighlight.opacity(colorScheme == .dark ? 0.16 : 0.42),
                Color.clear
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        ZStack {
            lens.fill(GiltTokens.Palette.mark)
            lens.fill(lensSheen)
            lens.strokeBorder(GiltTokens.Palette.selectedGlassRim, lineWidth: 0.75)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
