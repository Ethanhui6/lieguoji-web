@main enum InkCell677Probe {
    static func main() {
        // 48 four-corner provinces with two ring cells at the edge.
        var data = [Float](repeating: -1, count: 480 * 16)
        func read(_ limit: Int = 720) -> InkCellTriangles? {
            InkCellTriangles.make(vertices: data, cellCount: 480, limit: limit) { ($0 * 4)..<($0 * 4 + 4) }
        }
        precondition(read()?.indices.isEmpty == true)
        let active = Array(10..<58) + [9, 60]
        for c in active { for corner in 0..<4 { data[c * 16 + corner * 4] = 0 } }
        let mesh = read()!
        precondition(mesh.indices.count == 300 && read(299) == nil)
        var expected = [UInt32]()
        for c in active.sorted() {
            let i = UInt32(c * 4)
            expected += [i, i+1, i+2, i, i+2, i+3]
        }
        precondition(expected == mesh.indices)
        precondition(mesh.indices.allSatisfy { i in mesh.ranges.contains { $0.contains(Int(i)) } })
        for c in 10..<58 { data[c * 16] = -1 }
        precondition(read()?.indices.count == 12)
        data[9 * 16] = -1
        data[60 * 16] = -1
        precondition(read()?.indices.isEmpty == true)
        precondition(InkCellTriangles.make(vertices: data, cellCount: 1, limit: 6) { _ in 0..<2000 } == nil)
        print("48 + 2 fringe: 300 of 2880 indices. Dense fallback, upload coverage, fade and clear passed.")
    }
}
