import Foundation

/// Display-only classification of the water cells drawn under the land mesh.
/// Rivers and vector lake fills are separate geometry. Neither these flags nor
/// the sea texture are evidence that a ship can enter or leave a body of water.
public enum InlandWater {
    /// A byte per texel, one inside an enclosed basin and zero elsewhere.
    /// Empty means there is no usable lake overlay. Cache with the coast mask.
    public static func mask(_ map: WorldMap) -> [UInt8] {
        mask(map, cells: lakeCells(map))
    }

    static func mask(_ map: WorldMap, cells: [Int]) -> [UInt8] {
        let w = map.seaWidth, h = map.seaHeight
        guard w > 0, h > 0, map.seaRGBA.count / 4 / h == w, map.seaRGBA.count == w * h * 4 else { return [] }
        guard !cells.isEmpty else { return [] }

        // Only scan the lake polygons. Connectivity was determined before
        // rasterization, so even a strait narrower than a texel stays open.
        let dx = map.width / Float(w), dy = map.height / Float(h)
        guard dx > 0, dy > 0 else { return [] }
        var output = [UInt8](repeating: 0, count: w * h)
        var cuts = [Float]()
        func firstPixel(_ value: Float, step: Float, limit: Int) -> Int {
            Int(max(0, min(Float(limit), ceil(value / step - 0.5))))
        }
        for cell in cells {
            let start = Int(map.offsets[cell]), end = Int(map.offsets[cell + 1])
            var low = map.height, high: Float = 0
            for i in start..<end {
                let y = map.vertices[2 * i + 1]
                low = min(low, y)
                high = max(high, y)
            }
            let first = firstPixel(low, step: dy, limit: h)
            let past = firstPixel(high, step: dy, limit: h)
            for row in first..<past {
                let y = (Float(row) + 0.5) * dy
                cuts.removeAll(keepingCapacity: true)
                var j = end - 1
                for i in start..<end {
                    let yi = map.vertices[i * 2 + 1], yj = map.vertices[j * 2 + 1]
                    // Same half-open edge convention as CellPicker, including vertices.
                    if (yi > y) != (yj > y) {
                        let xi = map.vertices[i * 2], xj = map.vertices[j * 2]
                        cuts.append((xj - xi) * (y - yi) / (yj - yi) + xi)
                    }
                    j = i
                }
                guard cuts.count.isMultiple(of: 2) else { continue }
                cuts.sort()
                for i in stride(from: 0, to: cuts.count, by: 2) {
                    let left = firstPixel(cuts[i], step: dx, limit: w)
                    let right = firstPixel(cuts[i + 1], step: dx, limit: w)
                    for x in left..<right { output[row * w + x] = 1 }
                }
            }
        }
        return output
    }

    /// Edge-sharing water cells belong to one basin. Vertex contact alone is
    /// not a channel. Incomplete coast data must not manufacture a closed lake.
    public static func lakeCells(_ map: WorldMap) -> [Int] {
        let n = map.cellCount
        guard n > 0, map.width.isFinite, map.width > 0, map.height.isFinite, map.height > 0,
              map.offsets.count == n + 1, !map.edges.isEmpty else { return [] }
        var parent = [Int](repeating: -1, count: n)
        var degree = [Int](repeating: 0, count: n)
        func root(_ cell: Int) -> Int {
            var p = cell
            while parent[p] >= 0 { p = parent[p] }
            return p
        }
        for e in map.edges {
            let a = Int(e.a), b = Int(e.b)
            guard a >= 0, b >= 0, a < n, b < n, a != b,
                  e.x1.isFinite, e.y1.isFinite, e.x2.isFinite, e.y2.isFinite,
                  e.x1 != e.x2 || e.y1 != e.y2 else { continue }
            degree[a] += 1
            degree[b] += 1
            guard !map.isLand(a), !map.isLand(b) else { continue }
            var p = root(a), q = root(b)
            guard p != q else { continue }
            if parent[p] > parent[q] { swap(&p, &q) }
            parent[p] += parent[q]
            parent[q] = p
        }

        var exterior = [Bool](repeating: false, count: n)
        for c in 0..<n where !map.isLand(c) {
            let p = root(c)
            if exterior[p] { continue }
            let start = Int(map.offsets[c]), end = Int(map.offsets[c + 1])
            guard end <= map.vertices.count / 2, end - start >= 3, degree[c] == end - start else {
                exterior[p] = true
                continue
            }
            for i in start..<end {
                let x = map.vertices[2 * i], y = map.vertices[2 * i + 1]
                if !(x > 0 && y > 0 && x < map.width && y < map.height) {
                    exterior[p] = true
                    break
                }
            }
        }
        return (0..<n).filter { !map.isLand($0) && !exterior[root($0)] }
    }
}
