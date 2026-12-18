import Foundation

/// A sparse display list. Keep source indices in roster order, including
/// protected offscreen units. A full-world view uses the range directly.
struct FormationCandidates: RandomAccessCollection {
    private var clipped = false
    private var indicesInView = [Int]()
    var startIndex: Int { 0 }
    private(set) var endIndex: Int = 0
    subscript(index: Int) -> Int { clipped ? indicesInView[index] : index }

    mutating func prepare(_ positions: [SIMD2<Float>], rect: CGRect, keep: (Int) -> Bool) {
        clipped = !rect.isNull && !rect.isInfinite
        guard clipped else { endIndex = positions.count; return }
        indicesInView.removeAll(keepingCapacity: true)
        let left = Float(rect.minX), right = Float(rect.maxX)
        let top = Float(rect.minY), bottom = Float(rect.maxY)
        for i in positions.indices {
            let p = positions[i]
            if (p.x >= left && p.x <= right && p.y >= top && p.y <= bottom) || keep(i) {
                indicesInView.append(i)
            }
        }
        endIndex = indicesInView.count
    }
}
