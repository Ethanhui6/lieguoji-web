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

    // Portrait previews: a crowded island chain, central Europe and a world
    // map with long names. Approximate screen dots exercise layout, not geography.
    private static func overviewSpacing() {
        let view = CGRect(x: 0, y: 0, width: 390, height: 610)
        let scenarios: [(String, CGFloat, [(Int,Int)])] = [
            ("Japan", 390, [(190,375),(201,367),(205,380),(221,364),(178,368),(246,337),(255,304),
                            (263,252),(253,346),(154,383),(131,385),(119,403),(108,383),(74,397),
                            (61,418),(52,454),(70,376),(218,328),(207,402),(187,410)]),
            ("Europe", 250, [(200,308),(229,297),(153,327),(133,310),(179,326),(198,339),(222,342),
                             (196,364),(180,284),(197,260),(225,262),(241,277),(266,274),(278,326),
                             (291,316),(259,347),(253,395),(317,372),(164,375),(108,386),(78,344)]),
            ("World", 190, [(118,252),(206,249),(180,273),(199,270),(224,269),(248,241),(268,280),
                            (293,260),(325,259),(343,276),(302,300),(328,326),(353,354),(225,341),
                            (204,300),(146,329),(140,357),(102,287),(77,275),(71,245)])
        ]
        for (name, height, points) in scenarios {
            let paper = CGRect(x:0, y:view.midY-height/2, width:view.width, height:height)
            let spacing = AtlasSiteLabels.Spacing(visibleMap:paper, zoom:1, islandChain:name == "Japan")
            let close = AtlasSiteLabels.Spacing(visibleMap:view, zoom:4, islandChain:name == "Japan")
            let dots = points.map { CGPoint(x:$0.0,y:$0.1) }
            func place(_ budget: AtlasSiteLabels.Spacing?) -> [Int] {
                var layout = AtlasSiteLabels.Layout(in:view, spacing:budget)
                for (i,dot) in dots.enumerated() {
                    let r: CGFloat = i == 0 ? 8.3 : 4.15
                    layout.reserve(CGRect(x: dot.x-r, y:dot.y-r, width:r*2, height:r*2))
                }
                var placed = [Int](), boxes = [CGRect]()
                for (i,dot) in dots.enumerated() {
                    let width: CGFloat = name == "Japan" ? 26 : (i % 3 == 0 ? 60 : 36)
                    guard let rect = layout.place(at:dot, extent:CGSize(width:width,height:15), selected:i == 0) else { continue }
                    if let budget {
                        precondition(placed.allSatisfy { budget.separates(dot,dots[$0]) })
                        let padded = rect.insetBy(dx:-2, dy:-1)
                        precondition(view.contains(padded) && !boxes.contains { touches($0,padded) })
                        boxes.append(padded.insetBy(dx:-budget.gap.width,dy:-budget.gap.height))
                    }
                    placed.append(i)
                }
                return placed
            }
            let original = place(nil), distant = place(spacing), detail = place(close)
            precondition(distant.first == 0 && distant == place(spacing))
            precondition(distant.count >= 3 && distant.count <= spacing.siteLimit && distant.count < original.count)
            precondition(close.featureLimit > spacing.featureLimit && detail.count > distant.count)
            print(name, "labels without spacing / overview / detail", original.count, distant.count, detail.count)
        }
    }

    static func main() {
        overviewSpacing()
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
