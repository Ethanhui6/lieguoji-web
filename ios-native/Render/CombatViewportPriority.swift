import Foundation

enum CombatViewportPriority {
    private struct Candidate {
        let index: Int
        let isInside: Bool
        let distanceSquared: CGFloat
    }

    static func select(
        count: Int,
        limit: Int,
        viewport: CGSize,
        margin: CGFloat,
        project: (Int) -> CGPoint
    ) -> [Int] {
        guard count > 0,
              limit > 0,
              viewport.width.isFinite,
              viewport.height.isFinite,
              viewport.width > 0,
              viewport.height > 0,
              margin.isFinite,
              margin >= 0 else {
            return []
        }

        let width = viewport.width
        let height = viewport.height
        let minX = -margin
        let minY = -margin
        let maxX = width + margin
        let maxY = height + margin
        let centerX = width * 0.5
        let centerY = height * 0.5
        let capacity = min(count, limit)

        var heap: [Candidate] = []
        heap.reserveCapacity(min(capacity, 64))

        for index in 0..<count {
            let point = project(index)
            guard point.x.isFinite,
                  point.y.isFinite,
                  point.x >= minX,
                  point.x <= maxX,
                  point.y >= minY,
                  point.y <= maxY else {
                continue
            }

            let isInside = point.x >= 0 && point.x <= width && point.y >= 0 && point.y <= height
            if !isInside && heap.count == capacity && heap[0].isInside {
                continue
            }

            let dx = point.x - centerX
            let dy = point.y - centerY
            let candidate = Candidate(
                index: index,
                isInside: isInside,
                distanceSquared: dx * dx + dy * dy
            )

            if heap.count < capacity {
                heap.append(candidate)
                siftUp(&heap, from: heap.count - 1)
            } else if isWorse(heap[0], than: candidate) {
                heap[0] = candidate
                siftDown(&heap, from: 0, count: capacity)
            }
        }

        guard !heap.isEmpty else { return [] }

        var result = [Int](repeating: 0, count: heap.count)
        var remaining = heap.count
        while remaining > 0 {
            remaining -= 1
            result[remaining] = heap[0].index
            if remaining > 0 {
                heap[0] = heap[remaining]
                siftDown(&heap, from: 0, count: remaining)
            }
        }
        return result
    }

    private static func isWorse(_ lhs: Candidate, than rhs: Candidate) -> Bool {
        if lhs.isInside != rhs.isInside {
            return !lhs.isInside
        }
        if lhs.distanceSquared != rhs.distanceSquared {
            return lhs.distanceSquared > rhs.distanceSquared
        }
        return lhs.index > rhs.index
    }

    private static func siftUp(_ heap: inout [Candidate], from startIndex: Int) {
        var child = startIndex
        let candidate = heap[child]
        while child > 0 {
            let parent = (child - 1) >> 1
            if isWorse(candidate, than: heap[parent]) {
                heap[child] = heap[parent]
                child = parent
            } else {
                break
            }
        }
        heap[child] = candidate
    }

    private static func siftDown(_ heap: inout [Candidate], from startIndex: Int, count: Int) {
        var parent = startIndex
        let candidate = heap[parent]
        while true {
            let left = (parent << 1) + 1
            if left >= count {
                break
            }
            let right = left + 1
            var worstChild = left
            if right < count && isWorse(heap[right], than: heap[left]) {
                worstChild = right
            }
            if isWorse(heap[worstChild], than: candidate) {
                heap[parent] = heap[worstChild]
                parent = worstChild
            } else {
                break
            }
        }
        heap[parent] = candidate
    }
}
