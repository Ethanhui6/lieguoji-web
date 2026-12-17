// swiftc App/AtlasSiteLabels.swift Tests/AtlasLabelLayout721Probe.swift -o atlas-layout
import Foundation

@main enum AtlasLabelLayout721Probe {
    private static func touches(_ a: CGRect, _ b: CGRect) -> Bool {
        a.minX <= b.maxX && b.minX <= a.maxX && a.minY <= b.maxY && b.minY <= a.maxY
    }

    // A 65pt gap between two other labels. None of the fixed orientations
    // fits. The left quarter of the new paper edge can still point to its dot.
    private static func narrowGap(selected: Bool) {
        let view = CGRect(x: 0, y: 0, width: 200, height: 160)
        let dot = CGPoint(x: 100, y: 90)
        let size = CGSize(width: 52, height: 14)
        let radius: CGFloat = selected ? 8.3 : 4.15
        let occupied = [
            CGRect(x: 0, y: 0, width: 80, height: 160),
            CGRect(x: 145, y: 0, width: 55, height: 160),
            CGRect(x: 0, y: 100, width: 200, height: 60),
            CGRect(x: dot.x - radius, y: dot.y - radius, width: radius * 2, height: radius * 2)
        ]
        precondition(AtlasSiteLabels.placement(at: dot, extent: size, in: view, occupied: occupied, selected: selected) == nil)
        var layout = AtlasSiteLabels.Layout(in: view)
        for box in occupied { layout.reserve(box) }
        let text = layout.place(at: dot, extent: size, selected: selected)!
        let pad = text.insetBy(dx: -2, dy: -1)
        precondition(view.contains(pad) && !occupied.contains { touches($0, pad) })
        precondition(text.minX <= dot.x && dot.x <= text.maxX && text.maxY < dot.y)
        precondition(!layout.reserveFeature(text))
        precondition(!layout.reserveFeature(CGRect(x: 97, y: 87, width: 6, height: 6)))
        precondition(layout.reserveFeature(CGRect(x: 96, y: 20, width: 29, height: 15)))
        precondition(!layout.reserveFeature(CGRect(x: 100, y: 30, width: 29, height: 15)))
        precondition(layout.place(at: dot, extent: size, selected: selected) == nil)
    }

    // Cross-cell queries are checked against an independent full list, including
    // overlays, negative origins and the ring around a selected city.
    private static func run(_ view: CGRect) -> [CGRect] {
        let width = Int(view.width), height = Int(view.height)
        var dots = [CGPoint]()
        for i in 0..<74 {
            let x = CGFloat((i * 97) % width)
            let y = CGFloat((i * 53) % height)
            dots.append(CGPoint(x: view.minX + x, y: view.minY + y))
        }
        var occupied = [
            CGRect(x: view.minX, y: view.minY, width: 235, height: 56),
            CGRect(x: view.maxX - 192, y: view.maxY - 60, width: 192, height: 60)
        ]
        for (i, dot) in dots.enumerated() {
            let r: CGFloat = i == 1 ? 8.3 : 4.15
            occupied.append(CGRect(x: dot.x - r, y: dot.y - r, width: r * 2, height: r * 2))
        }
        var layout = AtlasSiteLabels.Layout(in: view)
        for box in occupied { layout.reserve(box) }
        var placed = [CGRect]()
        for (i, dot) in dots.enumerated() {
            let extent = CGSize(width: CGFloat(24 + i % 5 * 12), height: 15)
            guard let frame = layout.place(at: dot, extent: extent, selected: i == 1) else { continue }
            let pad = frame.insetBy(dx: -2, dy: -1)
            precondition(frame.size == extent && view.contains(pad) && !occupied.contains { touches($0, pad) })
            occupied.append(pad)
            placed.append(frame)
        }
        precondition(!placed.isEmpty)
        return placed
    }

    static func main() {
        narrowGap(selected: false)
        narrowGap(selected: true)
        for size in [CGSize(width: 320, height: 520), CGSize(width: 390, height: 710),
                     CGSize(width: 844, height: 320), CGSize(width: 1024, height: 960)] {
            let view = CGRect(origin: .init(x: -48.5, y: 12.75), size: size)
            let labels = run(view)
            precondition(run(view) == labels)
            var blocked = AtlasSiteLabels.Layout(in: view)
            blocked.reserve(view)
            let center = CGPoint(x: view.midX, y: view.midY)
            precondition(blocked.place(at: center, extent: CGSize(width: 20, height: 18)) == nil)
            precondition(blocked.place(at: center, extent: CGSize(width: CGFloat.nan, height: 18)) == nil)
            print("geometry", size, "labels", labels.count, "of 74")
        }
        print("PASS two formerly blocked labels, paper bounds, rings, overlays, deterministic placement")
    }
}
