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

/// Refined three-theme translucent frosted glass HUD capsule with continuous rounded corners,
/// champagne top-rim highlight, and soft elevation (replaces sharp cut-paper slips on map chrome).
struct FolioPaper: View {
    var columns: Int = 1
    var vertical = false
    var radius: CGFloat = GiltTokens.Radius.hud
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        ZStack {
            shape.fill(.ultraThinMaterial)
            shape.fill(GiltTokens.Palette.hudSurface)
            if columns > 1 {
                Canvas { context, size in
                    let w = size.width, h = size.height
                    guard w > 24, h > 24 else { return }
                    var joints = Path()
                    for col in 1..<columns {
                        let t = CGFloat(col) / CGFloat(columns)
                        let x = 6 + t * (w - 12), y = 6 + t * (h - 12)
                        joints.move(to: vertical ? CGPoint(x: 10, y: y) : CGPoint(x: x, y: 11))
                        joints.addLine(to: vertical ? CGPoint(x: w - 10, y: y) : CGPoint(x: x, y: h - 11))
                    }
                    context.stroke(joints, with: .color(GiltTokens.Palette.hairline.opacity(0.45)), lineWidth: 0.6)
                }
            }
            shape.strokeBorder(GiltTokens.Palette.cardTopRim, lineWidth: 0.9)
            shape.inset(by: 0.8).strokeBorder(GiltTokens.Palette.hudBorder.opacity(0.42), lineWidth: 0.45)
        }
        .shadow(
            color: colorScheme == .dark ? GiltTokens.Palette.shadowLift.opacity(0.55) : GiltTokens.Palette.shadowLift,
            radius: colorScheme == .dark ? 10 : 8,
            x: 0,
            y: 3
        )
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Smooth continuous-rounded active pill highlight for top/bottom HUD tabs and tool buttons.
struct FolioSelection: View {
    var vertical = false
    var body: some View {
        let pill = RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous)
        ZStack(alignment: vertical ? .leading : .bottom) {
            pill.fill(GiltTokens.Palette.mark)
                .overlay(pill.strokeBorder(GiltTokens.Palette.selectedGlassRim, lineWidth: 0.7))
            Capsule(style: .continuous)
                .fill(GiltTokens.Palette.tealInk)
                .frame(width: vertical ? 2.5 : 18, height: vertical ? 18 : 2.5)
                .padding(vertical ? .leading : .bottom, 2)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
