import Foundation
import LieguojiCore

/// Link against LieguojiCore. Pass the bundled Resources/World directory.
@main enum InlandWaterProbe {
    static func main() throws {
        precondition(CommandLine.arguments.count == 2)
        let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let map = try WorldMap.load(directory: directory)
        let lakeCells = Set(InlandWater.lakeCells(map))
        let water = map.elevation.indices.filter { !map.isLand($0) }
        // Independent queue traversal from each wet cell. No reliance on the
        // renderer's union-find or on water visible in the low-res texture.
        var adjacency = [[Int]](repeating: [], count: map.cellCount)
        for edge in map.edges where edge.a >= 0 && edge.b >= 0 {
            let a = Int(edge.a), b = Int(edge.b)
            guard !map.isLand(a), !map.isLand(b), edge.x1 != edge.x2 || edge.y1 != edge.y2 else { continue }
            adjacency[a].append(b)
            adjacency[b].append(a)
        }
        var seen = Set<Int>(), closed = Set<Int>(), sizes = [Int]()
        for cell in water where seen.insert(cell).inserted {
            var queue = [cell], head = 0, open = false
            while head < queue.count {
                let c = queue[head]
                head += 1
                for i in Int(map.offsets[c])..<Int(map.offsets[c + 1]) {
                    let x = map.vertices[i * 2], y = map.vertices[i * 2 + 1]
                    if x == 0 || y == 0 || x == map.width || y == map.height { open = true }
                }
                for next in adjacency[c] where seen.insert(next).inserted { queue.append(next) }
            }
            if !open { closed.formUnion(queue); sizes.append(queue.count) }
        }
        precondition(closed == lakeCells && lakeCells.count == 25 && sizes.count == 18)
        let mask = InlandWater.mask(map)
        let coast = MapLayers.waterlines(map)
        precondition(!mask.isEmpty && coast.count == mask.count * 2)
        let checked = verifyPixels(map, mask: mask, expected: closed)
        let prepared = try MapLayers.prepare(map, cancelFlag: nil)
        precondition(prepared.sea == coast && prepared.lakes == mask)
        precondition(prepared.ornaments == MapLayers.ornaments(map).vertices)
        precondition(prepared.fine == MapLayers.fineDetail(map).vertices)
        let mouths = RiverMouth.find(map, lakes: lakeCells)
        let ribbons = MapLayers.stylizedRiverMesh(from: map.rivers, outlets: mouths.tips)
        precondition(!mouths.tips.isEmpty && prepared.rivers == ribbons)
        precondition(stride(from: 3, to: ribbons.count, by: 4).allSatisfy { ribbons[$0] >= 0 || ribbons[$0] <= -1 })
        print("Prepared lake, coastline, mouth and river layers agree with direct generation")
        var elapsed = [Double]()
        for _ in 0..<31 {
            let start = DispatchTime.now().uptimeNanoseconds
            let next = InlandWater.mask(map)
            elapsed.append(Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000)
            precondition(next == mask)
        }
        elapsed.sort()
        let shore = mask.indices.filter { coast[2 * $0 + 1] != 0 }
        print("Cells", map.cellCount, "water", water.count, "exterior", water.count - closed.count,
              "lake cells", closed.count, "basins", sizes.count, "largest", sizes.max()!)
        print("Texels", mask.count, "checked", checked, "lake", mask.filter { $0 == 1 }.count,
              "shore", shore.count, "lake shore", shore.filter { mask[$0] == 1 }.count)
        print("31 rebuilds, ms p50", elapsed[15], "p95", elapsed[29], "mask bytes", mask.count)
        try synthetic(map.meta)
    }

    @discardableResult
    static func verifyPixels(_ map: WorldMap, mask: [UInt8], expected: Set<Int>) -> Int {
        let picker = CellPicker(map: map)
        let dx = map.width / Float(map.seaWidth), dy = map.height / Float(map.seaHeight)
        precondition(mask.count == map.seaWidth * map.seaHeight)
        for i in mask.indices {
            let x = (Float(i % map.seaWidth) + 0.5) * dx
            let y = (Float(i / map.seaWidth) + 0.5) * dy
            let cell = picker.cell(atX: x, y: y)
            let isLake = cell.map(expected.contains) ?? false
            precondition(mask[i] == (isLake ? 1 : 0), "Mismatch at \(x), \(y) cell \(String(describing: cell))")
        }
        return mask.count
    }

    static func synthetic(_ meta: WorldMeta) throws {
        for narrow in [false, true] {
            var map = try fixture(meta, narrow: narrow)
            // The center island and its ring of land are unowned, not open water.
            let basin = Set((0..<81).filter { (2...6).contains($0 % 9) && (2...6).contains($0 / 9) && $0 != 40 })
            precondition(Set(InlandWater.lakeCells(map)) == basin)
            let closed = InlandWater.mask(map)
            verifyPixels(map, mask: closed, expected: basin)
            map.elevation[10] = 8 // Ocean touching the basin only at a corner.
            precondition(InlandWater.mask(map) == closed)
            map.elevation[13] = 8 // A one-cell strait, optionally narrower than one texel.
            precondition(InlandWater.lakeCells(map).isEmpty && InlandWater.mask(map).isEmpty)
            map.elevation[13] = 44
            precondition(InlandWater.mask(map) == closed)
            map.elevation = [Int16](repeating: 44, count: 81)
            precondition(InlandWater.mask(map).isEmpty)
            map.elevation[40] = 8
            precondition(InlandWater.lakeCells(map) == [40])
            verifyPixels(map, mask: InlandWater.mask(map), expected: [40])
            map.seaRGBA = []
            precondition(InlandWater.mask(map).isEmpty)
        }
        let broken = try fixture(meta, narrow: false, missingEdge: true)
        precondition(InlandWater.mask(broken).isEmpty)
        print("Island, diagonal contact, ordinary and sub-texel straits, reclosure, single cell, missing edge and texture passed")
    }

    /// WorldMap v2. The middle column narrows from 1 to 0.02 map units
    /// while the texture step remains 0.25. Every cell has four vertices.
    static func fixture(_ meta: WorldMeta, narrow: Bool, missingEdge: Bool = false) throws -> WorldMap {
        var data = Data()
        func word(_ value: UInt32) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        func point(_ x: Float, _ y: Float) { word(x.bitPattern); word(y.bitPattern) }
        func align() { while !data.count.isMultiple(of: 4) { data.append(0) } }
        let xs: [Float] = narrow ? [0,1,2,3,4.49,4.51,6,7,8,9] : (0...9).map(Float.init)
        word(0x574A_474C); word(2); point(9,9); word(81); word(324); word(missingEdge ? 143 : 144)
        for i in 0...81 { word(UInt32(i * 4)) }
        for i in 0..<81 {
            let x = i % 9, y = Float(i / 9)
            point(xs[x],y); point(xs[x+1],y); point(xs[x+1],y+1); point(xs[x],y+1)
        }
        for i in 0..<81 {
            let x = i % 9, y = i / 9
            let ring = x == 0 || y == 0 || x == 8 || y == 8
            let basin = (2...6).contains(x) && (2...6).contains(y) && i != 40
            data.append(ring || basin ? 8 : 44); data.append(0)
        }
        data.append(Data(count: 81)); align()
        for _ in 0..<81 { word(UInt32.max) }
        data.append(Data(count: 81 * 3)); align()
        for i in 0..<81 {
            let x = i % 9, y = Float(i / 9)
            if x < 8 {
                word(UInt32(i)); word(UInt32(i + 1)); point(xs[x+1], y); point(xs[x+1], y+1)
            }
            if y < 8 && !(missingEdge && i == 13) {
                word(UInt32(i)); word(UInt32(i + 9)); point(xs[x], y+1); point(xs[x+1], y+1)
            }
        }
        for i in 0..<81 { point((xs[i % 9] + xs[i % 9 + 1]) * 0.5, Float(i / 9) + 0.5) }
        word(36); word(36); data.append(Data(count: 36 * 36 * 4))
        word(0); word(0)
        return try WorldMap(binary: data, meta: meta)
    }
}
