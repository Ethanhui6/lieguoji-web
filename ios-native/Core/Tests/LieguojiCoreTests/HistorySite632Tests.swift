import Foundation
import XCTest
@testable import LieguojiCore

final class HistorySite632Tests: XCTestCase {
    func testLondonPlayPointRetainsTheOpeningReference() throws {
        let sc = try XCTUnwrap(HistoricalScenarios.scenario(id: "ww2_europe_1939"))
        let inputs = try NativeCreationTests.inputs()
        HistoricalBasemaps.loadAtlasDirectory(NativeCreationTests.resources.appendingPathComponent("HistoricalAtlas"))
        var options = NativeCreation.Options(seed: "site-verify", template: "continents", count: sc.nations.count,
            cityCount: sc.provinceCount, relations: "historical", naming: "historical-names", cultures: [])
        options.historicalScenario = sc
        let field = try XCTUnwrap(RegionalPlayfield.prepare(sc, document: inputs.document,
            atlas: NativeCreationTests.resources.appendingPathComponent("HistoricalAtlas")))
        let built = try field.withMap {
            try NativeCreation.generate(options, inputs: inputs, worldId: sc.id, runId: "site", deferStaticsEncoding: true)
        }
        let map = try XCTUnwrap(built.directWorldMap)
        XCTAssertEqual(map.meta.source?["openingScenarioV1"], sc.id)
        let city = try XCTUnwrap(map.meta.cities.first { $0.name == "伦敦" })
        let projection = try XCTUnwrap(RegionalProjection(region: sc.region))
        let ll = try XCTUnwrap(projection.coordinates(x: Double(city.x), y: Double(city.y),
            width: Double(map.width), height: Double(map.height)))
        let province = map.meta.provinces[city.province]
        let site = try XCTUnwrap(map.meta.openingReference(province: province, longitude: ll.lon, latitude: ll.lat))
        let capital = try XCTUnwrap(sc.nations.first { $0.capitalName == "伦敦" })
        XCTAssertEqual(site.longitude, capital.capitalLon)
        XCTAssertEqual(site.latitude, capital.capitalLat)
        XCTAssertNil(map.meta.openingReference(province: province, longitude: 0, latitude: 0))
        let data = try JSONEncoder().encode(map.meta)
        let meta = try JSONDecoder().decode(WorldMeta.self, from: data)
        XCTAssertEqual(meta.openingReference(province: province, longitude: ll.lon, latitude: ll.lat), site)
        var old = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        old["source"] = ["regionalMapV1": sc.region.rawValue]
        let earlier = try JSONDecoder().decode(WorldMeta.self, from: JSONSerialization.data(withJSONObject: old))
        XCTAssertNil(earlier.openingReference(province: province, longitude: ll.lon, latitude: ll.lat))
    }
}
