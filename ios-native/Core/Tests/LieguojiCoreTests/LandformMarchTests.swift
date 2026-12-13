import Foundation
import XCTest
@testable import LieguojiCore

/// The two land paths share their endpoints. A short pass and a low valley
/// compete; the fifth cell is a sea half-face sharing the ridge's face index.
final class LandformMarchTests: XCTestCase {
    private func diamond() throws -> TravelGraph {
        let xy: [(Double, Double)] = [(0,0), (10,0), (20,0), (10,5), (10,-6)]
        let edges = [[1,3,4], [0,2], [1,3,4], [0,2], [0,2]]
        var d = Data()
        func write<T: FixedWidthInteger>(_ x: T) {
            withUnsafeBytes(of: x.littleEndian) { d.append(contentsOf: $0) }
        }
        func real(_ x: Double) { write(x.bitPattern) }
        for v: Int32 in [0x5654474c, 3, 5, Int32(edges.reduce(0) { $0 + $1.count }), 4, 4] { write(v) }
        var start: Int32 = 0
        for i in xy.indices {
            write(Int32(i)); write(Int32(i == 4 ? 1 : i)); write(Int32(i == 4 ? -1 : i))
            real(xy[i].0); real(xy[i].1); write(start)
            start += Int32(edges[i].count)
        }
        write(start)
        for i in xy.indices {
            let (x,y) = xy[i]
            for j in edges[i] {
                let (u,v) = xy[j], distance = hypot(x-u, y-v)
                write(Int32(j)); real((x+u)/2); real((y+v)/2); real(distance); real(distance)
            }
        }
        for (x,y) in xy.prefix(4) { d.append(0); d.append(0); real(x); real(y) }
        d.append(contentsOf: [4,4,4,4])
        return try TravelGraph(data: d)
    }

    private func lakeAcrossUpperPass() -> LakeBarrier {
        var map = WorldMapTests.map
        map.elevation = [Int16](repeating: 50, count: map.cellCount)
        // The upper pass crosses this lake at (5, 2.5), with both
        // centres on dry ground. The lower valley is completely clear.
        let tri: [Float] = [4, 1, 6, 1, 5, 4]
        return LakeBarrier(map, rivers: tri + tri)
    }

    func testLakeDetourUsesDryGatesAndDoesNotLeakIntoCachedGraph() throws {
        let original = try diamond()
        let table: [UInt8] = [1,1,1,1]
        func route(_ graph: TravelGraph) -> [Int]? {
            graph.corridorPathCached(from: 0, to: 3, allowTable: table, allowHash: 1)?.nodes
        }
        XCTAssertEqual(route(original), [0,3])
        var wet = original
        let water = lakeAcrossUpperPass()
        wet.installLakes(water, scale: 1, source: water.encoded)
        XCTAssertEqual(route(wet), [0,1,2,3])
        XCTAssertEqual(route(wet), [0,1,2,3])
        XCTAssertEqual(route(original), [0,3])
        XCTAssertNil(wet.path(from: 0, to: 3, allowSea: false, canEnterProvince: { $0 != 1 }))
        XCTAssertEqual(wet.path(from: 0, to: 3, allowSea: false, canEnterProvince: { _ in true },
                                aStar: true)?.nodes, [0,1,2,3])
        XCTAssertTrue(wet.landRouteIsDry([0,1,2,3], origin: wet.centers[0], destination: wet.targets[3]))
        XCTAssertFalse(wet.landRouteIsDry([0,3], origin: wet.centers[0], destination: wet.targets[3]))
    }

    func testSavedRouteOnlyChecksRemainingDistanceAndLocalOrdersStopAtDestination() throws {
        var g = try diamond()
        let water = lakeAcrossUpperPass()
        g.installLakes(water, scale: 1, source: water.encoded)
        let rules = ForceMotion.Rules(canEnter: { _,_ in true }, speed: { _,_ in 1 })
        var inbound = ArmyTravel(origin: g.centers[0], nodes: [0,3])
        let leg = try XCTUnwrap(g.segment(inbound))
        var marches = [inbound]
        _ = ForceMotion.phase(&marches, graph: g, seconds: 100, rules: rules, stopAtEvent: false)
        XCTAssertEqual(marches[0].status, .blocked)
        XCTAssertEqual(g.location(marches[0]).point, inbound.origin)
        inbound.crossed = true
        inbound.offset = leg.distance * 0.9
        XCTAssertTrue(g.remainingLegIsDry(inbound, leg))
        var local = ArmyTravel(origin: TravelPoint(x: 3, y: 2), nodes: [0])
        local.status = .moving
        local.destination = TravelPoint(x: 7, y: 2)
        XCTAssertFalse(g.landRouteIsDry(local.nodes, origin: local.origin, destination: local.destination))
        var dry = local
        dry.destination = TravelPoint(x: 3.5, y: 2)
        marches = [local,dry,inbound]
        _ = ForceMotion.phase(&marches, graph: g, seconds: 100, rules: rules, stopAtEvent: false)
        XCTAssertEqual(marches[0].status, .blocked)
        XCTAssertEqual(marches[1].status, .arrived)
        XCTAssertEqual(marches[1].leg, 0)
        XCTAssertEqual(g.location(marches[1]).point, dry.destination)
        XCTAssertEqual(marches[2].status, .arrived)
    }

    private func seconds(_ g: TravelGraph, route: [Int]) -> Double {
        var motions = [ArmyTravel(origin: g.centers[0], nodes: route)]
        let rules = ForceMotion.Rules(canEnter: { _,_ in true }, speed: { _, cell in
            ForceMotion.armySpeed(base: 1, unitSpeed: 1, cell: cell, graph: g, secondsPerTick: 1)
        })
        var duration = 0.0
        for _ in 0..<(route.count * 2) where motions[0].status == .moving {
            duration += ForceMotion.phase(&motions, graph: g, seconds: 100, rules: rules, stopAtEvent: true).elapsed
        }
        XCTAssertEqual(motions[0].status, .arrived)
        return duration
    }

    func testPackingAndGradeAreStableAtWaterAndSaddles() throws {
        let h = [19, 70, 89, 28, 34, 78, 55, 62, 66, 63, 74, 80, 52, 54, 56]
        let packed = CreationStatics.landformBands(triangles: Array(h.indices), elevations: h)
        XCTAssertEqual(try XCTUnwrap(Data(base64Encoded: packed)), Data([0b11100100, 0]))
        for (a,b,c,grade): (Int,Int,Int,UInt8) in [(19,70,89,0), (24,25,25,0), (52,54,56,0),
                                                  (28,34,78,1), (58,61,64,2), (66,72,75,3)] {
            for (x,y,z) in [(a,b,c),(a,c,b),(b,a,c),(b,c,a),(c,a,b),(c,b,a)] {
                XCTAssertEqual(Landform.grade(x,y,z), grade)
            }
        }
    }

    func testCostMotionAndRouteCacheChangeTogetherWithoutOpeningBlockedLand() throws {
        let enabled = UnitKinds.enabled
        defer { UnitKinds.enabled = enabled }
        UnitKinds.enabled = true
        let base = try diamond()
        let pass = [0,1,2], valley = [0,3,2]
        func route(_ g: TravelGraph) -> [Int]? {
            g.corridorPathCached(from: 0, to: 2, allowTable: [1,1,1,1], allowHash: 1)?.nodes
        }
        XCTAssertEqual(route(base), pass)
        var g = base
        let ridge = Data([3 << 2]).base64EncodedString()
        XCTAssertTrue(try g.installLandforms(ridge))
        XCTAssertEqual(g.flowCacheStats().routes, 0)
        XCTAssertEqual(route(g), valley)
        XCTAssertEqual(route(base), pass)
        XCTAssertFalse(try g.installLandforms(ridge))
        XCTAssertEqual(g.flowCacheStats().routes, 1)
        XCTAssertEqual(g.path(from: 0, to: 2, allowSea: false, canEnterProvince: { _ in true })?.nodes, pass)
        let onlyPass = try XCTUnwrap(g.path(from: 0, to: 2, allowSea: false, canEnterProvince: { $0 != 3 }, terrainCost: true))
        XCTAssertEqual(onlyPass.nodes, pass)
        XCTAssertEqual(onlyPass.cost, 10 / 0.70 + 10, accuracy: 0.00001)
        XCTAssertNil(g.path(from: 0, to: 2, allowSea: false, canEnterProvince: { $0 == 2 }, terrainCost: true))
        XCTAssertEqual(g.areSeaCellsUnchanged(comparedWith: base), true)
        let plain = seconds(base, route: pass), uphill = seconds(g, route: pass), bypass = seconds(g, route: valley)
        XCTAssertGreaterThan(uphill, bypass)
        XCTAssertGreaterThan(bypass, plain)
        XCTAssertEqual(uphill / plain, (1 + 1 / 0.70) / 2, accuracy: 1e-9)
        UnitKinds.enabled = false
        XCTAssertEqual(route(g), pass)
        XCTAssertEqual(seconds(g, route: pass), seconds(base, route: pass))
        UnitKinds.enabled = true
        XCTAssertEqual(route(g), valley)
        XCTAssertThrowsError(try g.installLandforms("!"))
        XCTAssertThrowsError(try g.installLandforms(Data([0,0]).base64EncodedString()))
        XCTAssertEqual(route(g), valley)
        XCTAssertTrue(try g.installLandforms(Data([1 << 2]).base64EncodedString()))
        XCTAssertEqual(route(g), pass)
        XCTAssertTrue(try g.installLandforms(nil))
        XCTAssertEqual(g.appCellTerrainMult, base.appCellTerrainMult)
        print("Landform 0→1→2 plain \(plain)s, ridge \(uphill)s. 0→3→2 valley \(bypass)s. Blocked land stays blocked.")
    }

    func testNativeBuildReinstallComputeAndLocalSave() throws {
        let enabled = UnitKinds.enabled
        defer { Session.uninstall(); UnitKinds.enabled = enabled }
        let input = try NativeCreationTests.inputs()
        let options = NativeCreation.Options(seed: "landform-433", template: "continents", count: 8, cityCount: 80)
        let world = try NativeCreation.generate(options, inputs: input, worldId: "landform-433",
                                                runId: "landform-run-433", deferStaticsEncoding: true)
        let engine = try NativeEngine(created: world)
        engine.enableAppRules()
        let original = try XCTUnwrap(engine.travelGraph)
        let payload = try XCTUnwrap(world.statics.landformBandsV1.optionalString)
        let data = try XCTUnwrap(Data(base64Encoded: payload))
        XCTAssertEqual(data.count, (original.faceBiomes.count + 3) / 4)
        let hash = engine.computeStaticsHash
        let old = try XCTUnwrap(world.travelGraph)
        let changed = original.provinces.indices.filter { old.appCellTerrainMult[$0] != original.appCellTerrainMult[$0] }
        XCTAssertFalse(changed.isEmpty)
        XCTAssertTrue(changed.allSatisfy { !original.isSea($0) })
        try engine.reinstallGlobals()
        XCTAssertEqual(engine.travelGraph?.appCellTerrainMult, original.appCellTerrainMult)
        XCTAssertEqual(hash, engine.computeStaticsHash)
        let archive = try engine.saveV4()
        let reread = try NativeEngine(world: archive.archive, requirePlayableMap: true)
        XCTAssertEqual(reread.travelGraph?.appCellTerrainMult, original.appCellTerrainMult)
        XCTAssertEqual(reread.computeStaticsHash, hash)
        var decoded: NativeEngine.DecodedStatics?
        let cloud = try NativeEngine(world: engine.saveForCompute(), onStaticsParsed: { _,x in decoded = x })
        XCTAssertEqual(cloud.travelGraph?.appCellTerrainMult, original.appCellTerrainMult)
        XCTAssertEqual(cloud.computeStaticsHash, hash)
        let warm = try NativeEngine(world: engine.saveRunOnlyForCompute(), decodedStaticsResolver: { _ in decoded })
        XCTAssertEqual(warm.travelGraph?.appCellTerrainMult, original.appCellTerrainMult)
        var altered = data
        let face = Int(original.faces[try XCTUnwrap(changed.first)])
        altered[face / 4] ^= UInt8(1 << ((face & 3) * 2))
        engine.statics.landformBandsV1 = JS(altered.base64EncodedString())
        try engine.reinstallGlobals()
        XCTAssertNotEqual(engine.computeStaticsHash, hash)
        let modified = try NativeEngine(world: engine.saveV4().archive, requirePlayableMap: true)
        XCTAssertEqual(modified.travelGraph?.appCellTerrainMult, engine.travelGraph?.appCellTerrainMult)
        XCTAssertNotEqual(modified.travelGraph?.appCellTerrainMult, original.appCellTerrainMult)
        engine.statics.landformBandsV1 = JS(123)
        XCTAssertThrowsError(try engine.reinstallGlobals())
        XCTAssertEqual(modified.travelGraph?.appCellTerrainMult, engine.travelGraph?.appCellTerrainMult)
        engine.statics.landformBandsV1 = .null
        try engine.reinstallGlobals()
        XCTAssertEqual(engine.travelGraph?.appCellTerrainMult, old.appCellTerrainMult)
        print("Landform native \(original.faceBiomes.count) faces, \(data.count) bytes, \(changed.count) changed cells. Hash \(hash), compact, RAM and local reload checked.")
    }
}

private extension TravelGraph {
    func areSeaCellsUnchanged(comparedWith base: TravelGraph) -> Bool {
        func speed(_ graph: TravelGraph) -> Double {
            ForceMotion.armySpeed(base: 1, unitSpeed: 1, cell: 4, graph: graph, secondsPerTick: 1)
        }
        return isSea(4) && base.isSea(4) && appCellTerrainMult[4] == 1 && speed(self) == speed(base)
    }
}
