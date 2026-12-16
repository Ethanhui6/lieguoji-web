#if ATLAS_GESTURE_PROBE
import Foundation

@main
enum AtlasGestureProbe {
    static func main() {
        var drag = AtlasDragBaseline()
        precondition(drag.adjusted(.init(width: 53, height: -28)) == .init(width: 53, height: -28))
        drag.beginPinch()
        precondition(drag.adjusted(.init(width: 112, height: -52)) == .zero)
        precondition(drag.adjusted(.init(width: 116, height: -55)) == .init(width: 4, height: -3))
        drag.beginPinch()
        precondition(drag.adjusted(.init(width: -97, height: 10)) == .zero)
        precondition(drag.adjusted(.init(width: -100, height: 10)) == .init(width: -3, height: 0))
        let relay = RegionalAtlasFocusRelay()
        for token in 0..<3 {
            for i in 0..<240 {
                let point = CGPoint(x: Double(i) / 250, y: 0.4)
                let focus = RegionalAtlasCameraFocus(point: point, pixelsPerUnit: CGFloat(1000 + i),
                                                     aspect: 1.5, syncToken: UInt64(token))
                relay.record(focus)
                precondition(relay.latest == focus)
            }
        }
        let end = relay.latest
        relay.record(.init(point: .zero, pixelsPerUnit: 10, aspect: 1, syncToken: 1))
        relay.record(.init(point: .zero, pixelsPerUnit: .nan, aspect: 1, syncToken: 3))
        precondition(relay.latest == end)
        precondition(RegionalAtlasFocusRelay().latest == nil)
        print("720 camera samples, two finger handoffs, stale focus and invalid scale passed")
    }
}
#endif
