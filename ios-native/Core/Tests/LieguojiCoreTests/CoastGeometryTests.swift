import Foundation
import XCTest
@testable import LieguojiCore

final class CoastGeometryTests: XCTestCase {
    private func world() throws -> WorldMap {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        return try WorldMap.load(directory: root.appendingPathComponent("Resources/World"))
    }

    /// Opposite winding within a pair is the telltale fold of a ribbon quad.
    /// Never accept a fix which simply drops the layer.
    private func check(_ values: [Float], file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertFalse(values.isEmpty, file: file, line: line)
        XCTAssertEqual(values.count % 48, 0, file: file, line: line)
        guard values.count.isMultiple(of: 48) else { return }
        XCTAssertTrue(values.allSatisfy(\.isFinite), file: file, line: line)
        func area(_ i: Int) -> Double {
            let ax = Double(values[i + 8]) - Double(values[i])
            let ay = Double(values[i + 9]) - Double(values[i + 1])
            let bx = Double(values[i + 16]) - Double(values[i])
            let by = Double(values[i + 17]) - Double(values[i + 1])
            return ax * by - ay * bx
        }
        for i in stride(from: 0, to: values.count, by: 48) {
            if area(i) * area(i + 24) < 0 {
                XCTFail("Folded strip at \(values[i]),\(values[i + 1])", file: file, line: line)
                return
            }
            // Metal reconstructs A and B using this exact six-vertex order.
            for j in 0..<2 {
                if values[i + 16 + j] != values[i + 24 + j] || values[i + 8 + j] != values[i + 32 + j] {
                    XCTFail("Broken shared diagonal in quad \(i / 48)", file: file, line: line)
                    return
                }
            }
        }
    }

    func testShortInsideTurnsAndBadInput() {
        let path: [Float] = [0,0, 4,0, 4,0, 4,0.00001, 4,0.2, 0,0.2, -1,0.5, 0,0, 0.01,0.2, -0.1,0.2, 0,0]
        let ink = RGB(hex: 0x3B2F22)
        for width: Float in [0.2, 1.8, 8.8, 180] {
            var m = MapLayers.BorderRibbonMesh()
            m.strokePolyline(path, width: width, ink, alpha: 0.75)
            XCTAssertEqual(m.vertices.count, 8 * 48)
            check(m.vertices)
            for side: Float in [-1, 1] {
                var rim = MapLayers.BorderRibbonMesh()
                rim.innerGradientRibbon(path, width: width, side: side, ink, edgeAlpha: 0.3)
                check(rim.vertices)
            }
        }
        for invalid: [Float] in [[1,1,1,1], [1,1,.nan,2,3,4], [0,0,1,1,.infinity], [0,0,1,-.infinity]] {
            var m = MapLayers.BorderRibbonMesh()
            m.strokePolyline(invalid, width: 2, ink, alpha: 0.7)
            m.innerGradientRibbon(invalid, width: 3, side: 1, ink, edgeAlpha: 0.7)
            XCTAssertTrue(m.vertices.isEmpty)
        }
    }

    func testChannelIslandHoleAndBranchStaySeparate() {
        typealias S = BorderCurve.Segment
        func ring(_ lo: Float, _ hi: Float) -> [S] {
            [S(lo, lo, hi, lo), S(hi, hi, lo, hi), S(lo, hi, lo, lo), S(hi, lo, hi, hi)]
        }
        let channel: [S] = [S(7, 1, 7, 8), S(7.01, 8, 7.01, 1)]
        let branch: [S] = [S(10, 1, 11, 1), S(11, 1, 11, 2), S(11, 1, 12, 1)]
        let land = ring(0, 6) + ring(1, 5) + ring(2, 3)
        let lines = BorderCurve.anchored(land + channel + branch + [S(3,3,3,3)])
        XCTAssertEqual(lines.filter { $0.count == 10 }.count, 3)
        XCTAssertEqual(lines.filter { $0.count == 4 }.count, 5)
        XCTAssertEqual(lines.reduce(0) { $0 + $1.count / 2 - 1 }, 17)
    }

    func testActualGridBoundariesAndWaterlineChannels() throws {
        let map = try world()
        let land = CellMesh(map: map).indices
        let coasts = MapLayers.sdfCoastOutlines(map).vertices
        let frontier = MapLayers.sdfFrontierOutlines(map, wide: [0]).vertices
        let provinces = MapLayers.sdfProvinceLines(map).vertices
        let mask = MapLayers.waterlines(map)
        check(coasts)
        // Match lake metadata to real directed shores, never to a cell
        // centroid or the nearest sea. Every quad retains both raw anchors.
        let lakes = Set(InlandWater.lakeCells(map))
        typealias Point = SIMD2<Float>
        var rawLakeEdges = [Int:[(id:Int,a:Point,b:Point)]]()
        for (id,e) in map.edges.enumerated() where e.a >= 0 && e.b >= 0 {
            let a = Int(e.a), b = Int(e.b)
            guard map.isLand(a) != map.isLand(b), lakes.contains(map.isLand(a) ? b : a),
                  abs(e.x1-e.x2) >= 0.0001 || abs(e.y1-e.y2) >= 0.0001 else { continue }
            let side = BorderCurve.facing(e,firstIsA:map.isLand(a),map:map)
            let start = Point(side.x1,side.y1), end = Point(side.x2,side.y2)
            rawLakeEdges[Int(start.x),default:[]].append((id,start,end))
        }
        var marked = Set<Int>()
        for i in stride(from:0,to:coasts.count,by:48) where coasts[i+3] == 2 {
            func point(_ index: Int) -> Point { Point(coasts[i+8*index],coasts[i+8*index+1]) }
            let a = (point(0)+point(1))*0.5, b = (point(2)+point(5))*0.5
            let bin = Int(a.x)
            let nearby = ((bin-1)...(bin+1)).flatMap { rawLakeEdges[$0] ?? [] }
            let edge = try XCTUnwrap(nearby.first {
                hypot($0.a.x-a.x,$0.a.y-a.y) < 0.001 && hypot($0.b.x-b.x,$0.b.y-b.y) < 0.001
            })
            marked.insert(edge.id)
            XCTAssertTrue((0..<6).allSatisfy { coasts[i+$0*8+3] == 2 })
        }
        XCTAssertEqual(marked.count, rawLakeEdges.values.reduce(0) { $0+$1.count })
        check(frontier)
        check(provinces)
        XCTAssertEqual(mask.count, 2 * map.seaWidth * map.seaHeight)
        XCTAssertTrue(mask.contains { $0 > 0 })
        var sea = map.seaRGBA
        MapLayers.applyWaterlines(mask, to: &sea)
        XCTAssertNotEqual(sea, map.seaRGBA)
        XCTAssertEqual(land, CellMesh(map: map).indices)
        // Every point of an administrative contour must still be an actual cell vertex.
        let raw = Set(map.edges.flatMap { [SIMD2($0.x1, $0.y1), SIMD2($0.x2, $0.y2)] })
        let lines = MapLayers.boundaries(map).flatMap(\.lines)
        XCTAssertTrue(lines.allSatisfy { line in
            stride(from: 0, to: line.count, by: 2).allSatisfy { raw.contains(SIMD2(line[$0], line[$0 + 1])) }
        })
        var draft = map
        draft.coast = []
        XCTAssertTrue(mask == MapLayers.waterlines(draft))
        let prepared = MapLayers.prepare(map)
        XCTAssertTrue(prepared.matches(map))
        let cell = try XCTUnwrap(map.edges.first { e in
            e.a >= 0 && e.b >= 0 && map.isLand(Int(e.a)) != map.isLand(Int(e.b))
        }).a
        draft.elevation[Int(cell)] = map.isLand(Int(cell)) ? WorldMap.seaLevel - 1 : WorldMap.seaLevel
        XCTAssertFalse(prepared.matches(draft))
        XCTAssertFalse(mask == MapLayers.waterlines(draft))
    }

    func testHighPlateausKeepTheirBiomeBrushes() throws {
        var map = try world()
        let kinds: [UInt8] = [1,2,3,4,10,11]
        for i in 0..<map.cellCount where map.isLand(i) {
            map.elevation[i] = 68
            map.biome[i] = kinds[i % kinds.count]
        }
        // The original high-ground branch rendered only the ridge mesh here.
        let mixed = MapLayers.relief(map).vertices
        for i in 0..<map.cellCount where map.isLand(i) { map.biome[i] = 0 }
        let bare = MapLayers.relief(map).vertices
        XCTAssertGreaterThan(mixed.count,bare.count)
        XCTAssertTrue(mixed.allSatisfy(\.isFinite))
    }

    func testRidgeShouldersShareTheirSpine() throws {
        var map = try world()
        // Isolate exactly the two slope strips emitted by each ridge span.
        map.biome = [UInt8](repeating:0,count:map.cellCount)
        let v = MapLayers.relief(map).vertices
        XCTAssertFalse(v.isEmpty)
        XCTAssertTrue(v.count.isMultiple(of:72))
        guard v.count.isMultiple(of:72) else { return }
        var lit = 0
        for i in stride(from:0,to:v.count,by:72) {
            // Start and end of the spine must agree in XY, RGB and alpha.
            guard v[i..<(i+12)].elementsEqual(v[(i+36)..<(i+48)]),
                  v[i+17] == 0, v[i+53] == 0 else {
                return XCTFail("Discontinuous ridge at float \(i)")
            }
            if v[i+11] > 0.01 && v[i+14] > v[i+50] { lit += 1 }
        }
        XCTAssertGreaterThan(lit,0)
    }

    func testGorgeShouldersRespondToTheActualDrop() throws {
        var map = try world()
        map.biome = [UInt8](repeating:0,count:map.cellCount)
        // Keep the same high spine on each run. Only alter its dry neighbours.
        func strongest(_ map: WorldMap) -> Float {
            let v = MapLayers.relief(map).vertices
            var peak: Float = 0
            for i in stride(from:0,to:v.count,by:72) {
                let difference = (v[i+14]-v[i+50])*v[i+11]*0.25
                peak = max(peak,difference)
            }
            return peak
        }
        for i in 0..<map.cellCount where map.isLand(i) { map.elevation[i] = 76 }
        let shelf = strongest(map)
        for i in 0..<map.cellCount where map.isLand(i) && i.isMultiple(of:3) { map.elevation[i] = 46 }
        XCTAssertGreaterThan(shelf,0)
        XCTAssertGreaterThan(strongest(map),shelf*1.5)
    }

    func testEngravingIsDeterministicAndRoadsRespectWater() throws {
        let map = try world()
        let coast = MapEngraving.CoastIndex(map)
        var checked = 0
        for e in map.edges where e.a >= 0 && e.b >= 0 && map.isLand(Int(e.a)) != map.isLand(Int(e.b)) {
            let a = SIMD2(e.x1, e.y1), b = SIMD2(e.x2, e.y2)
            let mid = (a + b) * 0.5
            let normal = SIMD2(e.y1 - e.y2, e.x2 - e.x1)
            if abs(normal.x) + abs(normal.y) < 0.25 { continue }
            XCTAssertTrue(coast.crosses(mid - normal, mid + normal))
            checked += 1
            if checked == 32 { break }
        }
        XCTAssertGreaterThan(checked, 0)
        XCTAssertFalse(coast.crosses(.init(-5, -7), .init(-2, -2)))
        for build in [MapLayers.relief, MapLayers.ornaments, MapLayers.fineDetail] {
            let first = build(map).vertices
            XCTAssertFalse(first.isEmpty)
            XCTAssertTrue(first.allSatisfy(\.isFinite))
            XCTAssertEqual(first.count % 18, 0)
            XCTAssertTrue(first == build(map).vertices)
        }
        var wave = ColoredMesh()
        MapEngraving.ripple(&wave, center: .zero, key: 0x72ac, size: 4)
        let w = wave.vertices
        // Both triangles in a crest must wind the same way, even as the wave thins.
        func area(_ i: Int) -> Float {
            let a = w[i+6] - w[i], b = w[i+7] - w[i+1]
            let c = w[i+12] - w[i], d = w[i+13] - w[i+1]
            return a*d - b*c
        }
        XCTAssertFalse(w.isEmpty)
        for i in stride(from: 0, to: w.count, by: 36) {
            XCTAssertGreaterThan(area(i) * area(i+18), 0)
        }
    }
}
