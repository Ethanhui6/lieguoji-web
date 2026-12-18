import Foundation

/// GPU-ready arrays built once per world (and per colour change): the renderer only uploads them.
public struct CellMesh: Sendable {
    /// x, y per vertex (the world vertices, unchanged order).
    public let positions: [Float]
    /// Triangle fan indices of every land cell (Voronoi cells are convex).
    public let indices: [UInt32]

    public init(map: WorldMap) {
        positions = map.vertices
        var list: [UInt32] = []
        list.reserveCapacity((map.vertices.count / 2) * 3)
        // Only land: the sea is the coastal-distance texture drawn underneath.
        for c in 0..<map.cellCount where map.isLand(c) {
            let start = map.offsets[c], end = map.offsets[c + 1]
            guard end >= start + 3 else { continue }
            for j in (start + 1)..<(end - 1) { list.append(start); list.append(j); list.append(j + 1) }
        }
        indices = list
    }

    /// r, g, b, a per vertex: every vertex of a cell carries the cell colour.
    /// `tint`: nation → colour blended over its land (the selected state's relations).
    public static func colors(map: WorldMap, mode: MapMode, nationColors: [RGB], highlightProvince: Int? = nil, tint: [Int: RGB] = [:], provinceColors: [RGB]? = nil) -> [Float] {
        var out = [Float](repeating: 1, count: map.vertices.count * 2)
        for c in 0..<map.cellCount {
            var color = MapPalette.cellColor(map: map, cell: c, mode: mode, nationColors: nationColors, provinceColors: provinceColors)
            if !tint.isEmpty, map.isLand(c), let n = map.nation(ofCell: c), let t = tint[n] {
                color = RGB(color.r + (t.r - color.r) * 0.55, color.g + (t.g - color.g) * 0.55, color.b + (t.b - color.b) * 0.55)
            }
            if let h = highlightProvince, Int(map.province[c]) == h {
                color = RGB(color.r + (1 - color.r) * 0.35, color.g + (1 - color.g) * 0.35, color.b + (1 - color.b) * 0.35)
            }
            for v in Int(map.offsets[c])..<Int(map.offsets[c + 1]) {
                out[v * 4] = color.r; out[v * 4 + 1] = color.g; out[v * 4 + 2] = color.b; out[v * 4 + 3] = 1
            }
        }
        // Soft biome transitions in the natural map only. Ownership colours and picking stay exact.
        if mode == .terrain && highlightProvince == nil && tint.isEmpty {
            var sums: [UInt64: (Float, Float, Float, Int)] = [:]
            func key(_ v: Int) -> UInt64 { UInt64(map.vertices[v * 2].bitPattern) << 32 | UInt64(map.vertices[v * 2 + 1].bitPattern) }
            for c in 0..<map.cellCount where map.isLand(c) {
                for v in Int(map.offsets[c])..<Int(map.offsets[c + 1]) {
                    let k = key(v), old = sums[k] ?? (0, 0, 0, 0)
                    sums[k] = (old.0 + out[v * 4], old.1 + out[v * 4 + 1], old.2 + out[v * 4 + 2], old.3 + 1)
                }
            }
            for c in 0..<map.cellCount where map.isLand(c) {
                for v in Int(map.offsets[c])..<Int(map.offsets[c + 1]) {
                    if let q = sums[key(v)] {
                        let n = Float(q.3)
                        out[v * 4] = q.0 / n; out[v * 4 + 1] = q.1 / n; out[v * 4 + 2] = q.2 / n
                    }
                }
            }
        }
        return out
    }

    /// v37.0.0 Stage C1：按州号预建陆地格索引（单局地形拓扑恒定，建一次复用整局），
    /// 供领土易主增量局部染色（O(变更州格数) < 0.08ms，替代 20K–120K 整图全量重算）。
    public static func provinceCellsIndex(map: WorldMap) -> [[Int]] {
        let pCount = map.meta.provinces.count
        guard pCount > 0 else { return [] }
        var out = [[Int]](repeating: [], count: pCount)
        for c in 0..<map.cellCount where map.isLand(c) {
            let p = Int(map.province[c])
            if p >= 0 && p < pCount {
                out[p].append(c)
            }
        }
        return out
    }

    /// v37.0.0 Stage C1：O(脏州格数) 增量局部政区重绘（与 `MapRenderer.baseColors` 全量计算逐项零偏差，零整图扫描）。
    public static func patchPoliticalColors(
        land: inout [Float],
        terrainBase: [Float],
        shade: [Float],
        map: WorldMap,
        provinceCells: [[Int]],
        changedProvinces: [Int],
        nationColors: [RGB],
        density: Float
    ) {
        let vCount = map.vertices.count / 2
        guard land.count == vCount * 4,
              terrainBase.count == land.count,
              shade.count == vCount else { return }
        let blend = density < 1
        let k = blend ? max(Float(0), density) : Float(1)
        for p in changedProvinces {
            guard p >= 0 && p < provinceCells.count else { continue }
            for c in provinceCells[p] {
                let color = MapPalette.cellColor(map: map, cell: c, mode: .political, nationColors: nationColors, provinceColors: nil)
                let start = Int(map.offsets[c])
                let end = Int(map.offsets[c + 1])
                for v in start..<end where v >= 0 && v < vCount {
                    let o = v * 4
                    var r = color.r
                    var g = color.g
                    var b = color.b
                    if blend {
                        r = terrainBase[o] + (r - terrainBase[o]) * k
                        g = terrainBase[o + 1] + (g - terrainBase[o + 1]) * k
                        b = terrainBase[o + 2] + (b - terrainBase[o + 2]) * k
                    }
                    let s = shade[v]
                    land[o] = min(1, r * s)
                    land[o + 1] = min(1, g * s)
                    land[o + 2] = min(1, b * s)
                    land[o + 3] = 1
                }
            }
        }
    }
}

/// Borders drawn along the shared Voronoi edges — the same edges the cells are filled with, so lines
/// never drift from the colour boundaries. Each segment is a quad of six vertices: x, y, nx, ny,
/// where (nx, ny) is the unit normal times ±1; the vertex shader widens it by a constant screen width.
public struct BorderMesh: Sendable {
    public enum Kind: Int, CaseIterable, Sendable { case province, nation, coast }
    public let vertices: [Kind: [Float]]

    public static func kind(map: WorldMap, edge: WorldMap.Edge) -> Kind? {
        let a = Int(edge.a), b = Int(edge.b)
        let landA = a >= 0 && map.isLand(a), landB = b >= 0 && map.isLand(b)
        if landA != landB { return .coast }
        guard landA && landB else { return nil }
        if map.nation(ofCell: a) != map.nation(ofCell: b) { return .nation }
        if map.province[a] != map.province[b] { return .province }
        return nil
    }

    public init(map: WorldMap) {
        var out: [Kind: [Float]] = [:]
        for k in Kind.allCases { out[k] = [] }
        for e in map.edges {
            guard let k = BorderMesh.kind(map: map, edge: e) else { continue }
            let dx = e.x2 - e.x1, dy = e.y2 - e.y1, length = (dx * dx + dy * dy).squareRoot()
            guard length > 0 else { continue }
            let nx = -dy / length, ny = dx / length
            // Two triangles: (p1,+) (p1,−) (p2,+) and (p2,+) (p1,−) (p2,−).
            let quad: [Float] = [e.x1, e.y1, nx, ny, e.x1, e.y1, -nx, -ny, e.x2, e.y2, nx, ny,
                                 e.x2, e.y2, nx, ny, e.x1, e.y1, -nx, -ny, e.x2, e.y2, -nx, -ny]
            out[k]!.append(contentsOf: quad)
        }
        vertices = out
    }
}

/// Finds the cell under a map point with a bucket grid and an exact point-in-polygon test.
public struct CellPicker: Sendable {
    private let map: WorldMap
    private let size: Float = 16
    private let columns: Int
    private let rows: Int
    private let buckets: [[Int32]]

    public init(map: WorldMap) {
        self.map = map
        columns = Int((map.width / size).rounded(.up)) + 1
        rows = Int((map.height / size).rounded(.up)) + 1
        var b = [[Int32]](repeating: [], count: columns * rows)
        for c in 0..<map.cellCount {
            var minX = Float.greatestFiniteMagnitude, minY = minX, maxX = -minX, maxY = -minX
            for v in Int(map.offsets[c])..<Int(map.offsets[c + 1]) {
                let x = map.vertices[v * 2], y = map.vertices[v * 2 + 1]
                minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
            }
            guard minX <= maxX else { continue }
            for gy in Int(minY / size)...Int(maxY / size) {
                for gx in Int(minX / size)...Int(maxX / size) where gx >= 0 && gy >= 0 && gx < columns && gy < rows {
                    b[gy * columns + gx].append(Int32(c))
                }
            }
        }
        buckets = b
    }

    public func cell(atX x: Float, y: Float) -> Int? {
        guard x >= 0, y >= 0, x <= map.width, y <= map.height else { return nil }
        let gx = min(columns - 1, Int(x / size)), gy = min(rows - 1, Int(y / size))
        for c in buckets[gy * columns + gx] where contains(cell: Int(c), x: x, y: y) { return Int(c) }
        return nil
    }

    /// Both shoulders and the centre must be on land. A narrow road
    /// usually puts all three queries in a single bucket. Walk its edges
    /// once, retaining the first containing polygon for each point just
    /// as three independent picks would, even on a shared boundary.
    public func isDryCrossSection(at p: SIMD2<Float>, normal n: SIMD2<Float>) -> Bool {
        let a = p-n, b = p+n
        guard a.x >= 0, a.y >= 0, a.x <= map.width, a.y <= map.height,
              b.x >= 0, b.y >= 0, b.x <= map.width, b.y <= map.height else { return false }
        let x = Int(a.x/size), y = Int(a.y/size)
        guard Int(b.x/size) == x, Int(b.y/size) == y else {
            func land(_ q: SIMD2<Float>) -> Bool {
                guard let i = cell(atX:q.x,y:q.y) else { return false }
                return map.isLand(i)
            }
            return land(a) && land(p) && land(b)
        }
        var found: UInt8 = 0
        for id in buckets[y*columns+x] {
            let c = Int(id), end = Int(map.offsets[c+1])
            var j = end-1, hits: UInt8 = 0
            for i in Int(map.offsets[c])..<end {
                let xi = map.vertices[2*i], yi = map.vertices[2*i+1]
                let dx = map.vertices[2*j]-xi, yj = map.vertices[2*j+1]
                if (yi > a.y) != (yj > a.y), a.x < dx*(a.y-yi)/(yj-yi)+xi { hits ^= 1 }
                if (yi > p.y) != (yj > p.y), p.x < dx*(p.y-yi)/(yj-yi)+xi { hits ^= 2 }
                if (yi > b.y) != (yj > b.y), b.x < dx*(b.y-yi)/(yj-yi)+xi { hits ^= 4 }
                j = i
            }
            guard hits & ~found != 0 else { continue }
            guard map.isLand(c) else { return false }
            found |= hits
            if found == 7 { return true }
        }
        return false
    }

    private func contains(cell: Int, x: Float, y: Float) -> Bool {
        let start = Int(map.offsets[cell]), end = Int(map.offsets[cell + 1])
        var inside = false
        var j = end - 1
        for i in start..<end {
            let xi = map.vertices[i * 2], yi = map.vertices[i * 2 + 1], xj = map.vertices[j * 2], yj = map.vertices[j * 2 + 1]
            if (yi > y) != (yj > y), x < (xj - xi) * (y - yi) / (yj - yi) + xi { inside.toggle() }
            j = i
        }
        return inside
    }
}
