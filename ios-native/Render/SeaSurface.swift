import Foundation

/// Only the renderer's private RGBA copy uses the fourth byte. The sea
/// fragment always outputs opaque colour. No extra texture or render pass.
struct SeaSurface {
    // Matches waterShore in MapShaders. Deep sea is 0, deep lake is 255.
    // The filtered gap between 104 and 151 always decodes to a still bank.
    private static let foldedShoreRange = 104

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
    static func pack(_ mask: [UInt8], into rgba: inout [UInt8], lakes: [UInt8] = []) -> Bool {
        guard !rgba.isEmpty, rgba.count.isMultiple(of: 4), mask.count == rgba.count / 2,
              lakes.isEmpty || lakes.count == rgba.count / 4 else { return false }
        // Fold shore proximity around the middle, leaving room for linear
        // filtering across a lake edge. All 77 shore levels stay distinct.
        let range = lakes.isEmpty ? 255 : foldedShoreRange
        for p in 0..<(mask.count / 2) {
            let shore = (min(76, Int(mask[p*2+1])) * range + 38) / 76
            rgba[p*4+3] = UInt8(!lakes.isEmpty && lakes[p] != 0 ? 255 - shore : shore)
        }
        return true
    }
}
