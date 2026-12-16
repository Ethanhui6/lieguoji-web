/// InkCells assigns the same pigment ID to all corners of one cell, including
/// the one-ring fringe on clean neighbours. Rebuild only after ink changes,
/// on the ink queue. A dense field uses the existing spatial land mesh.
struct InkCellTriangles {
    var indices = [UInt32]()
    var ranges = [Range<Int>]()

    static func make(vertices: [Float], cellCount: Int, limit: Int,
                     range: (Int) -> Range<Int>) -> Self? {
        guard limit >= 3, vertices.count.isMultiple(of: 4) else { return nil }
        var mesh = Self()
        for cell in 0..<cellCount {
            let r = range(cell)
            guard r.lowerBound >= 0, r.upperBound <= vertices.count / 4 else { return nil }
            guard r.count >= 3, vertices[r.lowerBound * 4] >= -0.5 else { continue }
            guard mesh.indices.count + (r.count - 2) * 3 <= limit else { return nil }
            let start = UInt32(r.lowerBound)
            for j in (start + 1)..<UInt32(r.upperBound - 1) {
                mesh.indices.append(start)
                mesh.indices.append(j)
                mesh.indices.append(j + 1)
            }
            // Merge adjacent copies, including a small gap of up to one cache line.
            if let last = mesh.ranges.last, r.lowerBound - last.upperBound <= 4 {
                mesh.ranges[mesh.ranges.count - 1] = last.lowerBound..<r.upperBound
            } else {
                mesh.ranges.append(r)
            }
        }
        return mesh
    }
}
