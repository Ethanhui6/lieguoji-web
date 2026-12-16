import Foundation

// 失效边界：每份不可变静态地形对应一个实例，由主线程独占且无全局状态；
// 地形网格或索引重建时须新建实例。视口离开外扩 25% 窗口或面积缩至 <=25% 时重筛候选集。
final class ViewportBackingCachePlanner {
    private let tiles: [(bounds: CGRect, range: Range<Int>)]
    private var candidateWindow: CGRect?, lastViewport: CGRect?
    private var candidateBaseArea: CGFloat = 0
    private var candidates: [Int] = [], lastResult: [Range<Int>] = []
    private(set) var candidateRebuilds = 0

    init(tiles: [(bounds: CGRect, range: Range<Int>)]) {
        self.tiles = tiles.filter { !$0.range.isEmpty }
    }

    private func encloses(_ inner: CGRect) -> Bool {
        guard let outer = candidateWindow else { return false }
        return outer.minX <= inner.minX && outer.maxX >= inner.maxX &&
               outer.minY <= inner.minY && outer.maxY >= inner.maxY
    }

    func visibleRanges(in view: CGRect) -> [Range<Int>] {
        guard !tiles.isEmpty, !view.isNull, !view.isInfinite, !view.isEmpty,
              view.minX.isFinite, view.minY.isFinite, view.maxX.isFinite, view.maxY.isFinite else { return [] }
        if view == lastViewport { return lastResult }
        if !encloses(view) || view.width * view.height <= candidateBaseArea * 0.25 {
            rebuildCandidates(for: view)
        }
        // Use the very same intersection predicate as the original full scan,
        // including the platform's treatment of tiles touching a viewport edge.
        lastResult.removeAll(keepingCapacity: true)
        for idx in candidates {
            let tile = tiles[idx]
            guard tile.bounds.intersects(view) else { continue }
            if let prev = lastResult.last, prev.upperBound == tile.range.lowerBound {
                lastResult[lastResult.count - 1] = prev.lowerBound..<tile.range.upperBound
            } else {
                lastResult.append(tile.range)
            }
        }
        lastViewport = view
        return lastResult
    }

    private func rebuildCandidates(for view: CGRect) {
        let next = view.insetBy(dx: -view.width * 0.25, dy: -view.height * 0.25)
        if encloses(next) {
            candidates.removeAll { !tiles[$0].bounds.intersects(next) }
        } else {
            candidates.removeAll(keepingCapacity: true)
            for idx in tiles.indices where tiles[idx].bounds.intersects(next) { candidates.append(idx) }
        }
        candidateWindow = next
        candidateBaseArea = view.width * view.height
        candidateRebuilds += 1
    }
}
