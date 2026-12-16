import Foundation

// 为海饰、细节与驿道的透明图元建立一次性 32×24 空间网格，近景按原叠画顺序返回相对顶点索引。
struct OrderedDetailTiles: Sendable {
    private typealias Box = (minX: Double, maxX: Double, minY: Double, maxY: Double)
    private typealias CellRect = (minX: Int, maxX: Int, minY: Int, maxY: Int)

    private struct LargePrimitive: Sendable {
        let id: UInt32
        let minCX: UInt8, maxCX: UInt8, minCY: UInt8, maxCY: UInt8
    }

    private static let cols = 32, rows = 24, cellCount = 32 * 24
    private static let maxCellsPerPrimitive = 32
    private static let maxPrimitiveCount = 2_000_000, maxCellEntries = 4_000_000
    private static let maxLargePrimitives = 4_096, maxQueryCells = cellCount / 2
    private static let minPrimitivesForCutoff = 1_024

    private let primitive: Int, primitiveCount: Int
    private let worldWidth: Double, worldHeight: Double, scaleX: Double, scaleY: Double
    private let bounds: Box
    private let cellOffsets: [Int]
    private let cellPrimitives: [UInt32]
    private let largePrimitives: [LargePrimitive]

    init?(vertices: [Float], range: Range<Int>, primitive: Int, width: Float, height: Float) {
        guard let built = vertices.withUnsafeBufferPointer({ buffer in
            Self(buffer: buffer, vertexStride: 6, range: range, primitive: primitive, width: width, height: height)
        }) else { return nil }
        self = built
    }

    /// Read the packed shoreline vertices directly on the worker, without a second float array.
    init?(shore: [SIMD4<Float>], width: Float, height: Float) {
        guard let built = shore.withUnsafeBytes({ raw in
            Self(buffer: raw.bindMemory(to: Float.self), vertexStride: 4, range: 0..<shore.count,
                 primitive: 3, width: width, height: height)
        }) else { return nil }
        self = built
    }

    private init?(buffer buf: UnsafeBufferPointer<Float>, vertexStride: Int, range: Range<Int>,
                  primitive: Int, width: Float, height: Float) {
        guard primitive == 3 || primitive == 6,
              width.isFinite, height.isFinite, width > 0, height > 0,
              range.lowerBound >= 0, !range.isEmpty, range.count % primitive == 0,
              range.upperBound <= buf.count / vertexStride else { return nil }

        let count = range.count / primitive
        let w = Double(width), h = Double(height)
        let sx = Double(Self.cols) / w, sy = Double(Self.rows) / h
        guard count <= Self.maxPrimitiveCount, sx.isFinite, sy.isFinite, sx > 0, sy > 0 else { return nil }

        var cellCounts = [Int](repeating: 0, count: Self.cellCount)
        var large: [LargePrimitive] = []
        var totalEntries = 0
        var gBounds: Box = (.infinity, -.infinity, .infinity, -.infinity)
        let startVertex = range.lowerBound

        // 第一遍：校验坐标有限性、统计全局包围盒与各格图元数，大跨度图元单列存放以控内存。
        let firstPassOK: Bool = {
            for p in 0..<count {
                guard let box = Self.primitiveBox(buf, vertexStride: vertexStride, startVertex: startVertex + p * primitive, primitive: primitive) else {
                    return false
                }
                if box.minX < gBounds.minX { gBounds.minX = box.minX }
                if box.maxX > gBounds.maxX { gBounds.maxX = box.maxX }
                if box.minY < gBounds.minY { gBounds.minY = box.minY }
                if box.maxY > gBounds.maxY { gBounds.maxY = box.maxY }

                let c = Self.cellRect(box, w: w, h: h, sx: sx, sy: sy)
                let span = (c.maxX - c.minX + 1) * (c.maxY - c.minY + 1)
                if span > Self.maxCellsPerPrimitive {
                    guard large.count < Self.maxLargePrimitives else { return false }
                    large.append(LargePrimitive(
                        id: UInt32(p), minCX: UInt8(c.minX), maxCX: UInt8(c.maxX),
                        minCY: UInt8(c.minY), maxCY: UInt8(c.maxY)
                    ))
                } else {
                    totalEntries += span
                    guard totalEntries <= Self.maxCellEntries else { return false }
                    for cy in c.minY...c.maxY {
                        let rowBase = cy * Self.cols
                        for cx in c.minX...c.maxX { cellCounts[rowBase + cx] += 1 }
                    }
                }
            }
            return true
        }()
        guard firstPassOK, count < Self.minPrimitivesForCutoff || large.count * 2 < count else { return nil }

        // 压缩连续存储各格图元序号，不保留原 vertices，避免分散二维数组及冗余扩容。
        var offsets = [Int](repeating: 0, count: Self.cellCount + 1)
        for i in 0..<Self.cellCount { offsets[i + 1] = offsets[i] + cellCounts[i] }
        var flat = [UInt32](repeating: 0, count: totalEntries)
        if totalEntries > 0 {
            var cursors = offsets
            do {
                for p in 0..<count {
                    guard let box = Self.primitiveBox(buf, vertexStride: vertexStride, startVertex: startVertex + p * primitive, primitive: primitive) else {
                        continue
                    }
                    let c = Self.cellRect(box, w: w, h: h, sx: sx, sy: sy)
                    if (c.maxX - c.minX + 1) * (c.maxY - c.minY + 1) > Self.maxCellsPerPrimitive { continue }
                    let id = UInt32(p)
                    for cy in c.minY...c.maxY {
                        let rowBase = cy * Self.cols
                        for cx in c.minX...c.maxX {
                            let idx = rowBase + cx
                            flat[cursors[idx]] = id
                            cursors[idx] += 1
                        }
                    }
                }
            }
        }

        self.primitive = primitive
        self.primitiveCount = count
        self.worldWidth = w
        self.worldHeight = h
        self.scaleX = sx
        self.scaleY = sy
        self.bounds = gBounds
        self.cellOffsets = offsets
        self.cellPrimitives = flat
        self.largePrimitives = large
    }

    func indices(in rect: CGRect, into result: inout [UInt32]) -> Bool {
        result.removeAll(keepingCapacity: true)

        let rx0 = Double(rect.origin.x), ry0 = Double(rect.origin.y)
        let rw = Double(rect.size.width), rh = Double(rect.size.height)
        guard rx0.isFinite, ry0.isFinite, rw.isFinite, rh.isFinite, rw > 0, rh > 0 else { return false }
        let rx1 = rx0 + rw, ry1 = ry0 + rh
        guard rx1.isFinite, ry1.isFinite else { return false }
        if rx1 < bounds.minX || rx0 > bounds.maxX || ry1 < bounds.minY || ry0 > bounds.maxY { return true }

        // 视区映射到钳位格子；覆盖过半网格时退回整层绘制，避免无收益全量扫描。
        let q = Self.cellRect((minX: rx0, maxX: rx1, minY: ry0, maxY: ry1), w: worldWidth, h: worldHeight, sx: scaleX, sy: scaleY)
        if (q.maxX - q.minX + 1) * (q.maxY - q.minY + 1) > Self.maxQueryCells { return false }

        let wordCount = (primitiveCount + 63) &>> 6
        return withUnsafeTemporaryAllocation(of: UInt64.self, capacity: wordCount) { bits in
            bits.initialize(repeating: 0)
            var minWord = wordCount, maxWord = -1
            func mark(_ id: UInt32) {
                let p = Int(id), w = p &>> 6
                bits[w] |= UInt64(1) &<< (p & 63)
                if w < minWord { minWord = w }
                if w > maxWord { maxWord = w }
            }

            // 行内连续格段在 cellPrimitives 中自然相邻，按行扫描并叠加命中的大跨度图元。
            cellPrimitives.withUnsafeBufferPointer { flat in
                for cy in q.minY...q.maxY {
                    let rowBase = cy * Self.cols
                    let start = cellOffsets[rowBase + q.minX], end = cellOffsets[rowBase + q.maxX + 1]
                    if start < end { for i in start..<end { mark(flat[i]) } }
                }
            }
            for lp in largePrimitives where Int(lp.maxCX) >= q.minX && Int(lp.minCX) <= q.maxX &&
                Int(lp.maxCY) >= q.minY && Int(lp.minCY) <= q.maxY {
                mark(lp.id)
            }
            guard minWord <= maxWord else { return true }

            var hitCount = 0
            for w in minWord...maxWord { hitCount += bits[w].nonzeroBitCount }
            if primitiveCount >= Self.minPrimitivesForCutoff && hitCount * 5 >= primitiveCount * 4 { return false }

            // 仅扫描置位图元，按原序号升序输出完整 3 或 6 个相对顶点，严守透明叠画且不截断驿道。
            result.reserveCapacity(hitCount * primitive)
            for w in minWord...maxWord {
                var word = bits[w]
                if word == 0 { continue }
                let wordBase = w &<< 6
                while word != 0 {
                    let p = wordBase | word.trailingZeroBitCount
                    word &= word - 1
                    let v = UInt32(p * primitive)
                    result.append(v)
                    result.append(v &+ 1)
                    result.append(v &+ 2)
                    if primitive == 6 {
                        result.append(v &+ 3)
                        result.append(v &+ 4)
                        result.append(v &+ 5)
                    }
                }
            }
            return true
        }
    }

    @inline(__always)
    private static func primitiveBox(_ buf: UnsafeBufferPointer<Float>, vertexStride: Int, startVertex: Int, primitive: Int) -> Box? {
        let base = startVertex * vertexStride
        var minX = buf[base], minY = buf[base + 1]
        guard minX.isFinite, minY.isFinite else { return nil }
        var maxX = minX, maxY = minY, offset = base + vertexStride
        for _ in 1..<primitive {
            let x = buf[offset], y = buf[offset + 1]
            guard x.isFinite, y.isFinite else { return nil }
            if x < minX { minX = x } else if x > maxX { maxX = x }
            if y < minY { minY = y } else if y > maxY { maxY = y }
            offset += vertexStride
        }
        return (Double(minX), Double(maxX), Double(minY), Double(maxY))
    }

    @inline(__always)
    private static func cellRect(_ b: Box, w: Double, h: Double, sx: Double, sy: Double) -> CellRect {
        (cellIndex(b.minX, limit: w, scale: sx, count: cols),
         cellIndex(b.maxX, limit: w, scale: sx, count: cols),
         cellIndex(b.minY, limit: h, scale: sy, count: rows),
         cellIndex(b.maxY, limit: h, scale: sy, count: rows))
    }

    @inline(__always)
    private static func cellIndex(_ value: Double, limit: Double, scale: Double, count: Int) -> Int {
        if value <= 0 { return 0 }
        if value >= limit { return count - 1 }
        let idx = Int(value * scale)
        return idx < count ? idx : count - 1
    }
}
