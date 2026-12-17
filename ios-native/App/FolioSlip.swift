import SwiftUI

/// Continuous cut-paper outline. The inset ruling follows the same mitres at every size.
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
        let a = max(0, min(cut - 0.586 * inset, min(r.width, r.height) * 0.5))
        var p = Path()
        p.move(to: CGPoint(x: r.minX + a, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - a, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY + a))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - a))
        p.addLine(to: CGPoint(x: r.maxX - a, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + a, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY - a))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + a))
        p.closeSubpath()
        return p
    }
}

/// A separate, static backing. No backdrop filters, timers or animated paper noise.
struct FolioPaper: View {
    typealias Stock = GiltTokens.Folio
    var columns: Int = 1
    var vertical = false
    var body: some View {
        let outline = FolioSlip()
        ZStack {
            outline.fill(Stock.ruling.opacity(0.55)).offset(y: 1.5)
            outline.fill(LinearGradient(stops: [
                .init(color: Stock.sheet, location: 0),
                .init(color: Stock.edge, location: 0.52),
                .init(color: Stock.sheet, location: 1)
            ], startPoint: .topLeading, endPoint: .bottomTrailing))
            outline.fill(Stock.sheet.opacity(0.82))
            Canvas { context, size in
                let w = size.width, h = size.height
                guard w > 12, h > 12 else { return }
                var silk = Path()
                // Short broken fibres in the stock, never across the map.
                for i in 0..<Int(min(96, w * h / 180)) {
                    let row = CGFloat((i * 43 + 17) % 113) / 113
                    let column = CGFloat((i * (73 + i * 3)) % 257) / 257
                    let x = 5 + (w - 10) * column
                    let y = 4 + (h - 8) * row
                    silk.move(to: CGPoint(x: x, y: y))
                    silk.addLine(to: CGPoint(x: min(w - 4, x + CGFloat(i % 8 + 2)), y: y + CGFloat(i % 3 - 1) * 0.3))
                }
                context.stroke(silk, with: .color(Stock.ruling.opacity(0.13)), lineWidth: 0.38)
                guard columns > 1 else { return }
                var joints = Path()
                for col in 1..<columns {
                    let t = CGFloat(col) / CGFloat(columns)
                    let x = 5 + t * (w - 10), y = 5 + t * (h - 10)
                    joints.move(to: vertical ? CGPoint(x: 8, y: y) : CGPoint(x: x, y: 8))
                    joints.addLine(to: vertical ? CGPoint(x: w - 8, y: y) : CGPoint(x: x, y: h - 8))
                }
                context.stroke(joints, with: .color(Stock.ruling.opacity(0.34)), lineWidth: 0.55)
            }
            outline.strokeBorder(Stock.ruling.opacity(0.69), lineWidth: 0.65)
            outline.inset(by: 2.4).strokeBorder(Stock.ruling.opacity(0.42), lineWidth: 0.45)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Small cinnabar mark on a selected leaf. Its baseline stays clear of text.
struct FolioSelection: View {
    var vertical = false
    var body: some View {
        ZStack(alignment: vertical ? .leading : .bottom) {
            FolioSlip(cut: 2).fill(GiltTokens.Folio.vermilion.opacity(0.075))
            FolioSlip(cut: 1)
                .fill(GiltTokens.Folio.vermilion)
                .frame(width: vertical ? 2 : 19, height: vertical ? 19 : 2)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
