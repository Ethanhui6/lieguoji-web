import Foundation

/// 共享平坦 CSR 均匀二维空间网格桶（Wave 1 / v38.9.2）：
/// - 统一替代 `SeaGraph.harbors`、`MapLayers` 避城与 `Regions` 分州中的 `O(N×M)` 暴力扫描；
/// - 使用平坦 `offsets` + `items` 连续数组避免嵌套 `[[Int]]` 堆碎片；
/// - 距离平手严格按 `itemIndex` 升序决胜，保证与线性扫描逐位一致的确定性。
public struct UniformGrid2D: Sendable {
    public let cols: Int
    public let rows: Int
    public let minX: Double
    public let minY: Double
    public let cellW: Double
    public let cellH: Double
    private let invCellW: Double
    private let invCellH: Double
    private let offsets: [Int]
    private let items: [Int]
    public let itemCount: Int

    public init(
        points: [(Double, Double)],
        minX: Double,
        minY: Double,
        maxX: Double,
        maxY: Double,
        targetCellCount: Int? = nil
    ) {
        let n = points.count
        self.itemCount = n
        let w = max(1e-6, maxX - minX)
        let h = max(1e-6, maxY - minY)
        self.minX = minX
        self.minY = minY
        guard n > 0 else {
            self.cols = 1; self.rows = 1
            self.cellW = w; self.cellH = h
            self.invCellW = 1.0 / w; self.invCellH = 1.0 / h
            self.offsets = [0, 0]; self.items = []
            return
        }
        let target = Double(max(16, targetCellCount ?? n))
        let aspect = max(0.25, min(4.0, w / h))
        let c = max(16, min(256, Int((target * aspect).squareRoot().rounded())))
        let r = max(16, min(256, Int((target / aspect).squareRoot().rounded())))
        self.cols = c
        self.rows = r
        self.cellW = w / Double(c)
        self.cellH = h / Double(r)
        let invW = Double(c) / w
        let invH = Double(r) / h
        self.invCellW = invW
        self.invCellH = invH

        let bucketCount = c * r
        var counts = [Int](repeating: 0, count: bucketCount)
        var cellOf = [Int](repeating: 0, count: n)
        for i in 0..<n {
            let gx = max(0, min(c - 1, Int((points[i].0 - minX) * invW)))
            let gy = max(0, min(r - 1, Int((points[i].1 - minY) * invH)))
            let b = gy * c + gx
            cellOf[i] = b
            counts[b] += 1
        }
        var offs = [Int](repeating: 0, count: bucketCount + 1)
        var total = 0
        for b in 0..<bucketCount {
            offs[b] = total
            total += counts[b]
        }
        offs[bucketCount] = total
        var cursor = offs
        var packed = [Int](repeating: 0, count: total)
        for i in 0..<n {
            let b = cellOf[i]
            packed[cursor[b]] = i
            cursor[b] += 1
        }
        self.offsets = offs
        self.items = packed
    }

    public init(
        boxes: [(minX: Double, minY: Double, maxX: Double, maxY: Double)],
        minX: Double,
        minY: Double,
        maxX: Double,
        maxY: Double,
        targetCellCount: Int? = nil
    ) {
        let n = boxes.count
        self.itemCount = n
        let w = max(1e-6, maxX - minX)
        let h = max(1e-6, maxY - minY)
        self.minX = minX
        self.minY = minY
        guard n > 0 else {
            self.cols = 1; self.rows = 1
            self.cellW = w; self.cellH = h
            self.invCellW = 1.0 / w; self.invCellH = 1.0 / h
            self.offsets = [0, 0]; self.items = []
            return
        }
        let target = Double(max(16, targetCellCount ?? n))
        let aspect = max(0.25, min(4.0, w / h))
        let c = max(16, min(256, Int((target * aspect).squareRoot().rounded())))
        let r = max(16, min(256, Int((target / aspect).squareRoot().rounded())))
        self.cols = c
        self.rows = r
        self.cellW = w / Double(c)
        self.cellH = h / Double(r)
        let invW = Double(c) / w
        let invH = Double(r) / h
        self.invCellW = invW
        self.invCellH = invH

        let bucketCount = c * r
        var counts = [Int](repeating: 0, count: bucketCount)
        for i in 0..<n {
            let box = boxes[i]
            let x0 = max(0, min(c - 1, Int((box.minX - minX) * invW)))
            let x1 = max(0, min(c - 1, Int((box.maxX - minX) * invW)))
            let y0 = max(0, min(r - 1, Int((box.minY - minY) * invH)))
            let y1 = max(0, min(r - 1, Int((box.maxY - minY) * invH)))
            if x0 > x1 || y0 > y1 { continue }
            for by in y0...y1 {
                let rowOff = by * c
                for bx in x0...x1 { counts[rowOff + bx] += 1 }
            }
        }
        var offs = [Int](repeating: 0, count: bucketCount + 1)
        var total = 0
        for b in 0..<bucketCount {
            offs[b] = total
            total += counts[b]
        }
        offs[bucketCount] = total
        var cursor = offs
        var packed = [Int](repeating: 0, count: total)
        for i in 0..<n {
            let box = boxes[i]
            let x0 = max(0, min(c - 1, Int((box.minX - minX) * invW)))
            let x1 = max(0, min(c - 1, Int((box.maxX - minX) * invW)))
            let y0 = max(0, min(r - 1, Int((box.minY - minY) * invH)))
            let y1 = max(0, min(r - 1, Int((box.maxY - minY) * invH)))
            if x0 > x1 || y0 > y1 { continue }
            for by in y0...y1 {
                let rowOff = by * c
                for bx in x0...x1 {
                    let b = rowOff + bx
                    packed[cursor[b]] = i
                    cursor[b] += 1
                }
            }
        }
        self.offsets = offs
        self.items = packed
    }

    @inline(__always)
    public func forEachInCell(x: Double, y: Double, _ body: (Int) -> Void) {
        guard itemCount > 0 else { return }
        let gx = max(0, min(cols - 1, Int((x - minX) * invCellW)))
        let gy = max(0, min(rows - 1, Int((y - minY) * invCellH)))
        let b = gy * cols + gx
        let start = offsets[b], end = offsets[b + 1]
        if start >= end { return }
        for k in start..<end { body(items[k]) }
    }

    @inline(__always)
    public func forEachInBox(minX bx0: Double, minY by0: Double, maxX bx1: Double, maxY by1: Double, _ body: (Int) -> Void) {
        guard itemCount > 0 else { return }
        let x0 = max(0, min(cols - 1, Int((bx0 - minX) * invCellW)))
        let x1 = max(0, min(cols - 1, Int((bx1 - minX) * invCellW)))
        let y0 = max(0, min(rows - 1, Int((by0 - minY) * invCellH)))
        let y1 = max(0, min(rows - 1, Int((by1 - minY) * invCellH)))
        if x0 > x1 || y0 > y1 { return }
        for by in y0...y1 {
            let rowOff = by * cols
            for bx in x0...x1 {
                let b = rowOff + bx
                let start = offsets[b], end = offsets[b + 1]
                if start < end {
                    for k in start..<end { body(items[k]) }
                }
            }
        }
    }

    /// 逐圈递增半径精确最近邻查询：严格要求 `d2 < maxDistSq`，平手按 `itemIndex` 升序决胜，
    /// 与全表 `for i in 0..<n where filter(i) { if d2 < bestD2 { bestD2 = d2; best = i } }` 数学等价。
    public func nearest(
        toX x: Double,
        y: Double,
        maxDistSq: Double = .infinity,
        filter: (Int) -> Bool = { _ in true },
        distanceSq: (Int) -> Double
    ) -> Int? {
        guard itemCount > 0 else { return nil }
        let gx = max(0, min(cols - 1, Int((x - minX) * invCellW)))
        let gy = max(0, min(rows - 1, Int((y - minY) * invCellH)))
        let maxRing = max(max(gx, cols - 1 - gx), max(gy, rows - 1 - gy))

        var bestIdx = -1
        var bestD2 = maxDistSq

        @inline(__always)
        func visitBucket(_ bx: Int, _ by: Int) {
            let b = by * cols + bx
            let start = offsets[b], end = offsets[b + 1]
            if start >= end { return }
            for k in start..<end {
                let idx = items[k]
                if !filter(idx) { continue }
                let d2 = distanceSq(idx)
                if d2 < bestD2 || (bestIdx >= 0 && d2 == bestD2 && idx < bestIdx) {
                    bestD2 = d2
                    bestIdx = idx
                }
            }
        }

        for r in 0...maxRing {
            if r == 0 {
                visitBucket(gx, gy)
            } else {
                let x0 = max(0, gx - r), x1 = min(cols - 1, gx + r)
                let y0 = max(0, gy - r), y1 = min(rows - 1, gy + r)
                if gy - r >= 0 {
                    for bx in x0...x1 { visitBucket(bx, gy - r) }
                }
                if gy + r < rows {
                    for bx in x0...x1 { visitBucket(bx, gy + r) }
                }
                let innerY0 = gy - r >= 0 ? y0 + 1 : y0
                let innerY1 = gy + r < rows ? y1 - 1 : y1
                if innerY0 <= innerY1 {
                    if gx - r >= 0 {
                        for by in innerY0...innerY1 { visitBucket(gx - r, by) }
                    }
                    if gx + r < cols {
                        for by in innerY0...innerY1 { visitBucket(gx + r, by) }
                    }
                }
            }
            let dxL = (gx - r > 0) ? (x - (minX + Double(gx - r) * cellW)) : Double.infinity
            let dxR = (gx + r + 1 < cols) ? ((minX + Double(gx + r + 1) * cellW) - x) : Double.infinity
            let dyT = (gy - r > 0) ? (y - (minY + Double(gy - r) * cellH)) : Double.infinity
            let dyB = (gy + r + 1 < rows) ? ((minY + Double(gy + r + 1) * cellH) - y) : Double.infinity
            let minOut = min(min(dxL, dxR), min(dyT, dyB))
            if minOut == .infinity { break }
            if minOut > 0 {
                let minOutSq = minOut * minOut
                if bestIdx >= 0 {
                    if minOutSq > bestD2 { break }
                } else if minOutSq >= maxDistSq {
                    break
                }
            }
        }
        return bestIdx >= 0 ? bestIdx : nil
    }
}
