import Foundation

@main enum PanelBackSessionProbe {
    static func main() {
        typealias Drag = PanelBackSession
        func start(x: CGFloat = 10, side: CGFloat = 0, enabled: Bool = true) -> Drag {
            Drag(page: "n1", subpage: "profile", width: 390, startX: x, enabled: enabled, reservedEdge: side)
        }
        func move(_ drag: inout Drag, x: CGFloat, y: CGFloat = 0, page: String = "n1",
                  child: String = "profile", w: CGFloat = 390, enabled: Bool = true) {
            drag.update(page: page, subpage: child, width: w, enabled: enabled, dx: x, dy: y)
        }
        func end(_ drag: Drag, x: CGFloat = 140, prediction: CGFloat = 170) -> Bool {
            drag.commit(page: "n1", subpage: "profile", width: 390, enabled: true, dx: x, dy: 5, predictedX: prediction)
        }
        func offset(_ drag: Drag) -> CGFloat {
            drag.offset(page: "n1", subpage: "profile", width: 390, enabled: true)
        }
        precondition(!end(start()))
        for x: CGFloat in [-1, 0, 10, 18, 19, 28, 44, 45, 100, .nan, .infinity] {
            for margin: CGFloat in [0,19] {
                var drag = start(x: x, side: margin)
                move(&drag, x: 22, y: 1)
                move(&drag, x: 140, y: 3)
                let valid = x >= margin && x <= 44
                precondition(end(drag) == valid && offset(drag) == (valid ? 140 : 0))
            }
        }
        for interruption in 0..<10 {
            var drag = start(enabled: interruption != 9)
            switch interruption {
            case 0: move(&drag, x: 4, y: 13)
            case 1: move(&drag, x: -30)
            default:
                move(&drag, x: 40)
                switch interruption {
                case 2: move(&drag, x: 48, page: "n2")
                case 3: move(&drag, x: 48, child: "wonders")
                case 4: move(&drag, x: 48, w: 820)
                case 5: move(&drag, x: 48, enabled: false)
                case 6: move(&drag, x: .nan)
                case 7: move(&drag, x: 15, y: 90)
                case 8: move(&drag, x: 40, y: .infinity)
                default: break
                }
            }
            move(&drag, x: 130)
            precondition(!end(drag) && offset(drag) == 0, "interruption \(interruption)")
        }
        var drag = start()
        move(&drag, x: 15)
        precondition(!end(drag, x: 15, prediction: 600))
        move(&drag, x: 240)
        move(&drag, x: 80)
        precondition(!end(drag, x: 80, prediction: 600))
        move(&drag, x: 0)
        precondition(offset(drag) == 0 && !end(drag, x: 0))
        print("PASS portrait and sidebar edge ownership, non-edge scroll, route change, drag cancellation and reversal")
    }
}
