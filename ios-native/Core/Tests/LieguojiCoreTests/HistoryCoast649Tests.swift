import Foundation
import XCTest
@testable import LieguojiCore

final class HistoryCoast649Tests: XCTestCase {
    func testVerifiedCoastalSeatsAreSelectableReachableAndStableAfterReload() throws {
        let atlas = NativeCreationTests.resources.appendingPathComponent("HistoricalAtlas")
        HistoricalBasemaps.loadAtlasDirectory(atlas)
        _ = AdminContourAtlas.register(url: atlas.appendingPathComponent("admin_atlas_v1.lga1"))
        let inputs = try NativeCreationTests.inputs()
        defer { Session.releaseWorldGlobals() }
        // Mixed heights obscured Havana. A majority vote for the adjoining
        // province displaced Iimoriyama despite a correctly owned map cell.
        for (id, exact) in [("cuban_1962", ["哈瓦那"]), ("sengoku_1560", ["饭盛山", "清洲"]),
                            ("napoleon_1812", ["哥本哈根"]), ("ming_qing_1644", [])] {
            Session.releaseWorldGlobals()
            let sc = try XCTUnwrap(HistoricalScenarios.scenario(id: id))
            let field = try XCTUnwrap(RegionalPlayfield.prepare(sc, document: inputs.document, atlas: atlas))
            var opt = NativeCreation.Options(seed: "real-\(id)", template: "continents", count: sc.nations.count,
                                             cityCount: sc.provinceCount, relations: "historical")
            opt.historicalScenario = sc
            opt.realisticGeography = true
            opt.organicBorders = true
            opt.historicalRoute = "historical"
            opt.eventControl = "historical"
            opt.provinceGranularity = .ultraFine
            let built = try field.withMap {
                try NativeCreation.generate(opt, inputs: inputs, worldId: id, runId: "regional",
                    topologyProvider: EmptyScenarioTopologyProvider(), deferStaticsEncoding: true)
            }
            let map = try XCTUnwrap(built.directWorldMap)
            let picker = CellPicker(map: map)
            let graph = try XCTUnwrap(built.travelGraph)
            let w = Double(map.width), h = Double(map.height)
            let engine = try built.prebuiltEngine ?? NativeEngine(created: built)
            let copy = try NativeEngine(world: engine.save())
            let restored = try XCTUnwrap(copy.travelGraph)
            XCTAssertEqual(graph.provinceNeighbors, restored.provinceNeighbors)
            if id == "sengoku_1560" {
                let lake = try XCTUnwrap(field.projection.point(lon: 136.1, lat: 35.25, width: w, height: h))
                XCTAssertTrue(graph.isLakePoint(TravelPoint(x: lake.x * graph.lakeScale, y: lake.y * graph.lakeScale)))
                XCTAssertEqual(field.coast.surface(lon: 134.28, lat: 34.5), .land) // Shodoshima
                XCTAssertEqual(field.coast.surface(lon: 134.6, lat: 34.55), .sea)
            }
            XCTAssertEqual(sc.nations.filter { exact.contains($0.capitalName) }.count, exact.count)
            for (nation, spec) in sc.nations.enumerated() {
                let city = map.meta.cities[map.meta.nations[nation].capital]
                let point = try XCTUnwrap(field.projection.coordinates(x: Double(city.x), y: Double(city.y), width: w, height: h))
                XCTAssertEqual(field.coast.surface(lon: point.lon, lat: point.lat), .land, spec.capitalName)
                let cell = try XCTUnwrap(picker.cell(atX: city.x, y: city.y))
                XCTAssertEqual(map.nation(ofCell: cell), nation)
                XCTAssertEqual(Int(map.province[cell]), city.province)
                XCTAssertTrue(map.isLand(cell))
                if id == "ming_qing_1644", spec.capitalName == "厦门" {
                    // This coarse source point falls in the bay on the detailed chart.
                    // The nearest reachable bank is within a kilometre at this tier.
                    XCTAssertEqual(field.coast.surface(lon: spec.capitalLon, lat: spec.capitalLat), .sea)
                    let km = 111.2 * hypot(point.lat - spec.capitalLat,
                                           (point.lon - spec.capitalLon) * cos(spec.capitalLat * .pi / 180))
                    XCTAssertLessThan(km, 1)
                }
                guard exact.contains(spec.capitalName) else { continue }
                let anchor = try XCTUnwrap(field.projection.point(lon: spec.capitalLon, lat: spec.capitalLat, width: w, height: h))
                XCTAssertEqual(city.x, Float(anchor.x), spec.capitalName)
                XCTAssertEqual(city.y, Float(anchor.y), spec.capitalName)
                let node = try XCTUnwrap(graph.targetCell(province: city.province))
                XCTAssertEqual(restored.targetCell(province: city.province), node)
                XCTAssertEqual(restored.targets[city.province], graph.targets[city.province])
                XCTAssertFalse(graph.isSea(node))
                XCTAssertTrue((graph.linkStart[node]..<graph.linkStart[node + 1]).contains { edge in
                    let next = graph.linkTo[edge]
                    guard !graph.isSea(next), let path = graph.path(from: next, to: node, allowSea: false,
                                                                  canEnterProvince: { _ in true }) else { return false }
                    return path.cost.isFinite && path.nodes.count > 1 &&
                        graph.landRouteIsDry(path.nodes, origin: graph.centers[next], destination: graph.targets[city.province])
                }, spec.capitalName)
            }
        }
    }
}
