// Compile this probe with Render/CombatMarkerLayout.swift.
import Foundation

@main
enum CombatMarkerLayoutProbe {
    static func main() {
        typealias Layout = CombatMarkerLayout
        var layout = Layout()
        for value in [Double.nan, .infinity, -0.01, 1.01] {
            precondition(Layout.siegeTitle(remaining: value) == "围城")
        }
        for (value, text) in [(0.0, "0%"), (0.003, "<1%"), (0.63, "63%"), (0.999, "99%"), (1.0, "100%")] {
            precondition(Layout.siegeTitle(remaining: value).hasSuffix(text))
        }
        let size = CGSize(width: 390, height: 844)
        let safe = CGRect(origin: .zero, size: size).insetBy(dx: 6, dy: 6)
        let anchor = CGPoint(x: 110, y: 220)
        layout.begin(viewport: size, highLoad: false)
        let first = layout.place(anchor: anchor, title: "突破")!
        precondition(first.minY == 176 && first.midX == 110 && safe.contains(first))
        precondition(layout.place(anchor: anchor, title: "突破") == nil)
        let next = layout.place(anchor: anchor, title: "城防余 32%")!
        precondition(!next.intersects(first) && safe.contains(next) && !next.contains(anchor))
        precondition(layout.place(anchor: CGPoint(x: 110, y: 602), title: "突破") != nil)
        precondition(layout.place(anchor: CGPoint(x: CGFloat.nan, y: 200), title: "退却") == nil)
        precondition(layout.place(anchor: CGPoint(x: -90, y: 200), title: "退却") == nil)
        precondition(layout.place(anchor: anchor, title: "") == nil)
        for load in [false, true] {
            for _ in 0..<2 {
                layout.begin(viewport: size, highLoad: load)
                var frames: [CGRect] = []
                for i in 0..<24 {
                    let p = CGPoint(x: 50 + (i % 3)*130, y: 72 + (i / 3)*100)
                    if let rect = layout.place(anchor: p, title: "交锋") {
                        precondition(safe.contains(rect) && !rect.contains(p))
                        precondition(!frames.contains { rect.intersects($0) })
                        frames.append(rect)
                    }
                }
                precondition(frames.count == (load ? 8 : 14) && layout.isFull)
            }
        }
        layout.begin(viewport: .zero, highLoad: false)
        precondition(layout.place(anchor: anchor, title: "突破") == nil)
        print("PASS remaining defence, bounded layout, rejected stale coordinates, duplicate marks and 8/14 caps")
    }
}
