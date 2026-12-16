// Compile alongside Render/{PassageManifest,RetreatDirection}.swift with a testable LieguojiCore.
import Foundation
@testable import LieguojiCore

@main private enum RetreatDirectionProbe {
    static func main() throws {
        let map = try strips([0, 4, 8, 12], provinces: [0, 1, 2])
        let picker = CellPicker(map: map)
        func unit(_ points: [Float]? = [5, 4, 10, 8], x: Float = 2, y: Float = 4,
                  status: String = "retreating", travel: String = "moving",
                  destination: Int? = 2, province: Int = 0, troops: Int = 50) -> GameState.Army {
            var a = GameState.Army(id: "a", name: "前军", nation: 0, troops: troops, unit: "Infantry",
                                   status: status, travel: travel, province: province, supplies: 50, morale: 50,
                                   x: x, y: y, manual: false, destination: destination, mission: nil)
            a.pathHash = 123
            a.pathSpeed = 2
            a.pathPoints = points
            return a
        }
        var frame = GameState(day: 16, date: .init(year: 1560, month: 6, day: 1), owners: [0, 0, 0],
                              labels: nil, nations: [], armies: [unit()], wars: [], sieges: [], events: [])
        func heading(_ a: GameState.Army) -> SIMD2<Float>? {
            RetreatDirection.heading(for: a, map: map, picker: picker, manifest: PassageManifest(frame))
        }
        // Follow the first leg even when the goal lies in another direction.
        precondition(heading(unit()) == SIMD2(1, 0))
        precondition(heading(unit([2, 6, 10, 8])) == SIMD2(0, 1))
        precondition(heading(unit([1, 4, 10, 8], x: 3.5)) == SIMD2(-1, 0))
        precondition(heading(unit([1, 4, 10, 8])) == nil)
        precondition(heading(unit(province: 1)) == SIMD2(1, 0))
        precondition(heading(unit([1, 4], destination: 0)) == SIMD2(-1, 0))
        guard let diagonal = heading(unit([5, 8, 10, 8])) else { fatalError("lost turn") }
        precondition(abs(diagonal.x - 0.6) < 0.0001 && abs(diagonal.y - 0.8) < 0.0001)
        for status in ["idle", "fighting", "sieging", "destroyed"] {
            precondition(heading(unit(status: status)) == nil)
        }
        for travel in ["arrived", "blocked", "halted", ""] {
            precondition(heading(unit(travel: travel)) == nil)
        }
        for bad in [unit(nil), unit([]), unit([5, 4, 10]), unit([5, 4, .nan, 1, 10, 8]),
                    unit([.infinity, 4]), unit(x: .nan), unit([2, 4, 10, 8]), unit([2.1875, 4, 10, 8]),
                    unit([5, 4, 2, 4], destination: 0), unit([5, 4, 13, 4]), unit([5, 4, 7, 4]),
                    unit(destination: nil), unit(destination: -1), unit(destination: 3),
                    unit(province: -1), unit(province: 2), unit(troops: 0)] {
            precondition(heading(bad) == nil)
        }
        var a = unit()
        a.pathHash = nil
        precondition(heading(a) == nil)
        a.pathHash = 0
        precondition(heading(a) == nil)
        for speed: Float? in [nil, 0, -1, .infinity, .nan] {
            a = unit()
            a.pathSpeed = speed
            precondition(heading(a) == nil)
        }
        a = unit()
        a.reorganizing = true
        precondition(heading(a) == nil)
        a = unit()
        a.embarked = true
        precondition(heading(a) == nil)
        a = unit()
        a.landingDays = 1
        precondition(heading(a) == nil)
        frame.passages = [.init(id: "trip", armyId: "a", stage: "boarding", reason: nil, history: [])]
        precondition(heading(unit()) == nil)
        frame.passages = nil
        let inlet = try strips([0, 4, 4.0005, 8, 12], provinces: [0, -1, 1, 2])
        let coast = CellPicker(map: inlet), dry = PassageManifest(frame)
        for bad in [unit(), unit([4.0002, 4, 10, 8]), unit(x: 4.0002), unit([3, 4, 4.0002, 4])] {
            precondition(RetreatDirection.heading(for: bad, map: inlet, picker: coast, manifest: dry) == nil)
        }
        print("RetreatDirection OK: first leg, endpoint, invalid snapshots, halt, passage, narrow inlet")
    }

    // A minimal WorldMap v2 mesh. No rendering backend or game save is needed.
    private static func strips(_ x: [Float], provinces: [Int32]) throws -> WorldMap {
        let count = provinces.count
        let meta = WorldMeta(format: "test", version: 2, seed: "retreat", template: "custom", grid: "test",
                             provinces: (0...2).map {
                                 .init(id: "p-\($0)", name: "测试", x: 2, y: 4, nation: 0, terrain: "plain")
                             }, nations: [], cities: [], labels: [], events: [],
                             parchment: .init(x: 0, y: 0, width: 12, height: 10))
        var data = Data()
        func word(_ n: UInt32) { withUnsafeBytes(of: n.littleEndian) { data.append(contentsOf: $0) } }
        func point(_ x: Float, _ y: Float) { word(x.bitPattern); word(y.bitPattern) }
        func align() { while !data.count.isMultiple(of: 4) { data.append(0) } }
        word(0x574A474C); word(2); point(12, 10)
        word(UInt32(count)); word(UInt32(count * 4)); word(0)
        for i in 0...count { word(UInt32(i * 4)) }
        for i in 0..<count {
            point(x[i], 0); point(x[i+1], 0); point(x[i+1], 10); point(x[i], 10)
        }
        for p in provinces { data.append(p < 0 ? 0 : 41); data.append(0) }
        data.append(Data(count: count)); align()
        for p in provinces { word(UInt32(bitPattern: p)) }
        data.append(Data(count: count * 3)); align()
        for i in 0..<count { point((x[i] + x[i+1]) / 2, 5) }
        word(0); word(0); word(0); word(0)
        return try WorldMap(binary: data, meta: meta)
    }
}
