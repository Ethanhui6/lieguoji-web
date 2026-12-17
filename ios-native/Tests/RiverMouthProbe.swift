import Foundation
import LieguojiCore

/// Link against LieguojiCore. Pass the bundled Resources/World directory.
@main enum RiverMouthProbe {
    typealias Point = SIMD2<Float>
    static func main() throws {
        precondition(CommandLine.arguments.count == 2)
        let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let map = try WorldMap.load(directory: directory)
        let lakes = Set(InlandWater.lakeCells(map))
        let picker = CellPicker(map: map)
        var times = [Double](), reference = [Float]()
        for _ in 0..<11 {
            var mesh = ColoredMesh()
            let start = DispatchTime.now().uptimeNanoseconds
            RiverMouth.append(map, to: &mesh)
            times.append(Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6)
            if reference.isEmpty { reference = mesh.vertices }
            precondition(mesh.vertices == reference)
        }
        times.sort()
        let sample = try fixture(map.meta)
        let river = strip(Point(1.6, 2.5), Point(1, 2.5))
        let fan = draw(sample, river)
        precondition(!fan.isEmpty && fan.count <= 180 * 6 && reference.count.isMultiple(of: fan.count))
        // Match the entering ribbon instead of pinching to a needle at
        // the contact. Test the first transparent shoulder against its core.
        let opening = hypot(fan[0]-fan[30],fan[1]-fan[31])
        precondition(opening > 0.08 && opening < 0.18 && fan[5] > 0.30)
        let strengths = Set(stride(from: 5, to: fan.count, by: 6).map { fan[$0] })
        precondition(strengths.count >= 6 && strengths.min() == 0 && strengths.max()! < 0.5)
        let outlets = reference.count / fan.count
        let mouths = RiverMouth.find(map, lakes: lakes)
        var cached = ColoredMesh()
        mouths.append(to: &cached)
        precondition(cached.vertices == reference, "Cached and direct plume geometry must match")
        precondition(mouths.tips.count == outlets, "Unique tips \(mouths.tips.count), plumes \(outlets)")
        // The bundled world has 194 terminal contacts and two delta arms
        // that cross the coast before the final section.
        precondition(outlets == 196, "Expected 196 river mouths, found \(outlets)")
        precondition(mouths.focus != nil)
        let old = MapLayers.stylizedRiverMesh(from: map.rivers)
        let updated = MapLayers.stylizedRiverMesh(from: map.rivers, outlets: mouths.tips)
        precondition(old.count == updated.count)
        var ends = 0
        for i in stride(from: 0, to: old.count, by: 4) {
            precondition(old[i] == updated[i] && old[i+1] == updated[i+1] && old[i+2] == updated[i+2])
            let phase = updated[i+3]
            precondition(phase == old[i+3] || phase <= -1)
            if i % 24 == 8 && phase == -1 { ends += 1 }
        }
        precondition(ends == outlets, "Faded runs \(ends), plumes \(outlets)")
        var receivers = Set<Int>()
        for i in stride(from: 0, to: reference.count, by: 18) {
            func p(_ j: Int) -> Point { Point(reference[i+j], reference[i+j+1]) }
            let a = p(0), b = p(6), c = p(12)
            let center = (a + b + c) / Float(3)
            let ab = (a + b) * Float(0.5), bc = (b + c) * Float(0.5), ca = (c + a) * Float(0.5)
            for point in [a, b, c, center, ab, bc, ca] {
                guard let cell = picker.cell(atX: point.x, y: point.y) else { preconditionFailure("Unmapped point \(point)") }
                precondition(!map.isLand(cell) && !lakes.contains(cell), "Offshore geometry leaked at \(point)")
                receivers.insert(cell)
            }
        }
        precondition(receivers.count == 161, "Expected 161 receiving cells, found \(receivers.count)")
        print("Outlets", outlets, "fixture half-width",opening, "receiving sea cells", receivers.count, "vertices", reference.count/6,
              "samples", reference.count/18*7, "median ms including classification", times[5])

        // Only a strip entering an exterior cell counts.
        precondition(draw(sample, river + river) == fan)
        precondition(draw(sample, river + strip(Point(1,2.5), Point(1,2.5))) == fan)
        // A delta arm can cross the coast several sections before its cap.
        // The plume stays at the contact, the taper follows the actual tip.
        let entry = strip(Point(1.6,2.5), Point(0.89,2.5))
        let middle = strip(Point(0.89,2.5), Point(0.74,2.5))
        let end = strip(Point(0.74,2.5), Point(0.63,2.5))
        var arm = sample
        arm.rivers = entry + middle + end
        let delta = RiverMouth.find(arm, lakes: Set(InlandWater.lakeCells(arm)))
        precondition(delta.tips == [Point(0.63,2.5)] && delta.focus == Point(1,2.5))
        let ribbon = MapLayers.stylizedRiverMesh(from: arm.rivers, outlets: delta.tips)
        let plain = MapLayers.stylizedRiverMesh(from: arm.rivers)
        precondition(ribbon.count == plain.count && ribbon.last == -1)
        for i in ribbon.indices where i % 4 != 3 { precondition(ribbon[i] == plain[i]) }
        precondition(draw(sample, entry + strip(Point(0.89,2.5), Point(1.3,2.5))).isEmpty)
        precondition(draw(sample, entry + strip(Point(0.89,2.5), Point(0.7,3.4))).isEmpty)
        precondition(draw(sample, [Float](repeating: -99_999, count: 12) + arm.rivers).isEmpty)
        let lake = strip(Point(1.6,2.5), Point(2.1,2.5)) + strip(Point(2.1,2.5), Point(2.4,2.5))
        precondition(draw(sample, lake).isEmpty)
        let oblique = draw(sample, strip(Point(1.7,2.1), Point(0.81,2.65)))
        precondition(oblique.count == fan.count && oblique != fan)
        precondition(draw(sample, strip(Point(1.6,2.5), Point(1.01,2.5))).isEmpty)
        precondition(draw(sample, strip(Point(1.6,2.5), Point(1.00005,2.5))).isEmpty)
        precondition(draw(sample, strip(Point(1.6,2.5), Point(2,2.5))).isEmpty)
        precondition(draw(sample, strip(Point(0.8,2.5), Point(1.2,2.5))).isEmpty)
        precondition(draw(sample, [Float](repeating: -99_999, count: 12) + river).isEmpty)
        let tri: [Float] = [1.2,2, 0.8,2.3, 1.2,2.6]
        precondition(draw(sample, tri + tri).isEmpty)
        precondition(draw(sample, Array(river.prefix(11))).isEmpty)
        precondition(draw(sample, [Float](repeating: .nan, count: 12)).isEmpty)
        precondition(draw(sample, [1.6,2.5, 1.4,2.5, 1,2.5, 1.4,2.5, 1,2.5, 1,2.5]).isEmpty)
        let narrow = try fixture(map.meta, coast: 0.32)
        let plume = draw(narrow, strip(Point(0.9,2.5), Point(0.32,2.5)))
        precondition(plume.count == fan.count)
        for i in stride(from: 0, to: plume.count, by: 6) {
            precondition(plume[i] > 0.05 && plume[i] < 0.32 && plume[i+1] > 2 && plume[i+1] < 3)
        }
        print("Actual contact, duplicate strips, oblique entry, missing contact, inland lake, outflow reversal, lake geometry, malformed data and narrow shore passed")
    }

    static func draw(_ original: WorldMap, _ rivers: [Float]) -> [Float] {
        var map = original, mesh = ColoredMesh()
        map.rivers = rivers
        let mouths = RiverMouth.find(map, lakes: Set(InlandWater.lakeCells(map)))
        mouths.append(to: &mesh)
        precondition(mesh.vertices.isEmpty == mouths.tips.isEmpty)
        precondition(mesh.vertices.isEmpty == (mouths.focus == nil))
        return mesh.vertices
    }

    static func strip(_ a: Point, _ b: Point) -> [Float] {
        [a.x,a.y-0.12, a.x,a.y+0.12, b.x,b.y-0.12, a.x,a.y+0.12, b.x,b.y+0.12, b.x,b.y-0.12]
    }

    /// A 5×5 grid with a western sea and a single enclosed lake in the centre.
    static func fixture(_ meta: WorldMeta, coast: Float = 1) throws -> WorldMap {
        var data = Data()
        func word(_ value: UInt32) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        func point(_ x: Float, _ y: Float) { word(x.bitPattern); word(y.bitPattern) }
        func align() { while !data.count.isMultiple(of: 4) { data.append(0) } }
        let xs: [Float] = [0, coast, 2, 3, 4, 5]
        word(0x574A_474C); word(2); point(5,5); word(25); word(100); word(40)
        for i in 0...25 { word(UInt32(i * 4)) }
        for i in 0..<25 {
            let x = i % 5, y = Float(i / 5)
            point(xs[x],y); point(xs[x+1],y); point(xs[x+1],y+1); point(xs[x],y+1)
        }
        for i in 0..<25 { data.append(i % 5 == 0 || i == 12 ? 8 : 44); data.append(0) }
        data.append(Data(count: 25)); align()
        for _ in 0..<25 { word(UInt32.max) }
        data.append(Data(count: 75)); align()
        for i in 0..<25 {
            let x = i % 5, y = Float(i / 5)
            if x < 4 {
                word(UInt32(i)); word(UInt32(i + 1)); point(xs[x+1], y); point(xs[x+1], y+1)
            }
            if y < 4 {
                word(UInt32(i)); word(UInt32(i + 5)); point(xs[x], y+1); point(xs[x+1], y+1)
            }
        }
        for i in 0..<25 { point((xs[i % 5] + xs[i % 5 + 1]) * 0.5, Float(i / 5) + 0.5) }
        word(0); word(0); word(0); word(0)
        return try WorldMap(binary: data, meta: meta)
    }
}
