/// A summit is an actual high site in the current travel grid. Elevations are
/// game units, so never convert them to metres or infer a historical place name.
struct MetalLabelTerrain {
    struct Peak {
        let x, y: Float
        let elevation: Int16
    }

    private var peaks: [Peak] = []
    var isEmpty: Bool { peaks.isEmpty }

    init() {}

    // Build off the render thread once for this terrain. A plateau without
    // three descending flanks does not qualify. Ties use the lower site ID.
    init?<Edges: Sequence>(elevation: [Int16], sites: [Float], edges: Edges,
                           cells: (Edges.Element) -> (Int, Int), cancelled: () -> Bool) {
        guard sites.count == elevation.count * 2, !cancelled() else { return nil }
        var slopes = [Int8](repeating: 0, count: elevation.count)
        for (index, edge) in edges.enumerated() {
            if index.isMultiple(of: 1024), cancelled() { return nil }
            let (a, b) = cells(edge)
            guard a != b, elevation.indices.contains(a), elevation.indices.contains(b),
                  max(elevation[a], elevation[b]) >= 44 else { continue }
            let first = elevation[a] > elevation[b] || (elevation[a] == elevation[b] && a < b)
            let high = first ? a : b, low = first ? b : a
            slopes[low] = -1
            if slopes[high] >= 0, slopes[high] < 3, elevation[low] >= 20,
               Int(elevation[high]) - Int(elevation[low]) >= 2 {
                slopes[high] += 1
            }
        }
        guard !cancelled() else { return nil }
        for i in slopes.indices where slopes[i] == 3 {
            let x = sites[2 * i], y = sites[2 * i + 1]
            if x.isFinite && y.isFinite { peaks.append(.init(x: x, y: y, elevation: elevation[i])) }
        }
        peaks.sort { $0.x == $1.x ? $0.y < $1.y : $0.x < $1.x }
    }

    func visible(x: Float, y: Float, halfWidth: Float, halfHeight: Float,
                 visit: (Peak) -> Bool) {
        var low = 0, high = peaks.count
        while low < high {
            let m = (low + high) / 2
            if peaks[m].x < x - halfWidth { low = m + 1 } else { high = m }
        }
        for peak in peaks[low...] {
            if peak.x > x + halfWidth { break }
            if abs(peak.y - y) <= halfHeight, !visit(peak) { break }
        }
    }

    static func fade(_ scale: Float, from start: Float, to end: Float) -> Float {
        let t = min(1, max(0, (scale - start) / (end - start)))
        return t * t * (3 - 2 * t)
    }

    static func summitAlpha(at scale: Float, elevation: Int16) -> Float {
        let start = 6 + 4 * min(1, max(0, (80 - Float(elevation)) / 36))
        return fade(scale, from: start, to: start + 2.4)
    }
}
