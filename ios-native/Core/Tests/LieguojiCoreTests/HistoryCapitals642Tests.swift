import Foundation
import XCTest
@testable import LieguojiCore

final class HistoryCapitals642Tests: XCTestCase {
    func testFloatArchiveAtEuropeanSouthEdgeKeepsTheOriginalDoubleFrame() throws {
        let frame = try XCTUnwrap(RegionalProjection(region: .europe))
        let x = 1335.6458421786883, y = 777.9901591725647
        let original = try XCTUnwrap(frame.coordinates(x: x, y: y, width: 1600, height: 900))
        let fx = Double(Float(x)), fy = Double(Float(y))
        let archived = try XCTUnwrap(frame.coordinates(x: fx, y: fy, width: 1600, height: 900))
        XCTAssertEqual(archived.lat, 31.5)
        XCTAssertEqual(original.lat, archived.lat)
        XCTAssertEqual(original.lon, archived.lon, accuracy: 0.000005)
        XCTAssertNil(frame.coordinates(x: fx, y: fy + 0.01, width: 1600, height: 900))
        XCTAssertNil(frame.coordinates(x: fx, y: fy.nextUp, width: 1600, height: 900))
        XCTAssertNil(frame.coordinates(x: .nan, y: fy, width: 1600, height: 900))
        XCTAssertNil(frame.coordinates(x: fx, y: fy, width: 0, height: 900))
    }

    func testStockholmOldTownAndChenSeatsOnTheStandardPlayfield() throws {
        let atlas = NativeCreationTests.resources.appendingPathComponent("HistoricalAtlas")
        HistoricalBasemaps.loadAtlasDirectory(atlas)
        let sweden = try XCTUnwrap(HistoricalScenarios.scenario(id: "victorian_1836"))
        let royal = try XCTUnwrap(sweden.nations.first { $0.id == "sweden_1836" })
        let coast = try XCTUnwrap(RegionalCoastline.load(region: .world, atlas: atlas))
        XCTAssertEqual(royal.capitalLon, 18.07186)
        XCTAssertEqual(royal.capitalLat, 59.32666)
        XCTAssertEqual(coast.surface(lon: royal.capitalLon, lat: royal.capitalLat), .land)
        let inputs = try NativeCreationTests.inputs()
        _ = AdminContourAtlas.register(url: atlas.appendingPathComponent("admin_atlas_v1.lga1"))
        defer { Session.releaseWorldGlobals() }
        for (scenarioID, nationID) in [("victorian_1836", "sweden_1836"), ("zhanguo_260bce", "chu")] {
            Session.releaseWorldGlobals()
            let sc = try XCTUnwrap(HistoricalScenarios.scenario(id: scenarioID))
            let nation = try XCTUnwrap(sc.nations.firstIndex { $0.id == nationID })
            let seat = sc.nations[nation]
            let field = try XCTUnwrap(RegionalPlayfield.prepare(sc, document: inputs.document, atlas: atlas))
            var options = NativeCreation.Options(seed: "real-\(sc.id)", template: "continents", count: sc.nations.count,
                                                 cityCount: sc.provinceCount, relations: "historical")
            options.historicalScenario = sc
            options.realisticGeography = true
            options.organicBorders = true
            options.historicalRoute = "historical"
            options.eventControl = "historical"
            options.provinceGranularity = .ultraFine
            let built = try field.withMap {
                try NativeCreation.generate(options, inputs: inputs, worldId: sc.id, runId: "regional",
                    topologyProvider: EmptyScenarioTopologyProvider(), deferStaticsEncoding: true)
            }
            let map = try XCTUnwrap(built.directWorldMap)
            let city = map.meta.cities[map.meta.nations[nation].capital]
            let w = Double(map.width), h = Double(map.height)
            let anchor = try XCTUnwrap(field.projection.point(lon: seat.capitalLon, lat: seat.capitalLat, width: w, height: h))
            let picker = CellPicker(map: map)
            for (x, y) in [(city.x, city.y), (Float(anchor.x), Float(anchor.y))] {
                let pick = try XCTUnwrap(picker.cell(atX: x, y: y))
                XCTAssertEqual(map.nation(ofCell: pick), nation, nationID)
                XCTAssertEqual(Int(map.province[pick]), city.province)
                XCTAssertTrue(map.isLand(pick))
            }
            let ll = try XCTUnwrap(field.projection.coordinates(x: Double(city.x), y: Double(city.y), width: w, height: h))
            let km = 111.2 * hypot(ll.lat - seat.capitalLat, (ll.lon - seat.capitalLon) * cos(seat.capitalLat * .pi / 180))
            XCTAssertLessThan(km, nationID == "chu" ? 0.01 : 7)
            let graph = try XCTUnwrap(built.travelGraph)
            let node = try XCTUnwrap(graph.targetCell(province: city.province))
            XCTAssertFalse(graph.isSea(node))
            XCTAssertFalse(graph.isLakePoint(graph.targets[city.province]))
            let game = try built.prebuiltEngine ?? NativeEngine(created: built)
            let copy = try NativeEngine(world: game.save())
            let rebuilt = try XCTUnwrap(copy.travelGraph)
            XCTAssertEqual(rebuilt.targetCell(province: city.province), node)
            XCTAssertEqual(rebuilt.targets[city.province].x, graph.targets[city.province].x, accuracy: 0.0001)
            XCTAssertEqual(rebuilt.targets[city.province].y, graph.targets[city.province].y, accuracy: 0.0001)
        }
    }
}
