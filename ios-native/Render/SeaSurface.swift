import Foundation

/// Only the renderer's private RGBA copy uses the fourth byte. The sea
/// fragment always outputs opaque colour. No extra texture or render pass.
struct SeaSurface {
    private var last: Double?
    private(set) var time: Double = 0

    mutating func tick(_ now: Double, animate: Bool) {
        guard now.isFinite else { return }
        defer { last = now }
        guard animate, let last else { return }
        time += min(0.1, max(0, now - last))
    }

    /// MapLayers.waterlines gives a smooth shore proximity in 0...76,
    /// computed from the actual land edges, independently of the sea palette.
    @discardableResult
    static func pack(_ mask: [UInt8], into rgba: inout [UInt8]) -> Bool {
        guard !rgba.isEmpty, rgba.count.isMultiple(of: 4), mask.count == rgba.count / 2 else { return false }
        for p in 0..<(mask.count / 2) {
            rgba[p*4+3] = UInt8(clamping: (Int(mask[p*2+1])*255 + 38) / 76)
        }
        return true
    }
}
