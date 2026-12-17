import Foundation
import XCTest
@testable import LieguojiCore

final class HistoryBoundaries642Tests: XCTestCase {
    private var atlas: URL { NativeCreationTests.resources.appendingPathComponent("HistoricalAtlas") }

    override func tearDown() {
        Session.uninstall()
        UnitKinds.enabled = false
        DeclarationEngine.temper = nil
        DeclarationEngine.pact = nil
        DeclarationEngine.stance = nil
        ArmyAutonomy.temper = nil
        super.tearDown()
    }

    func testPoliticalReferencesAreNotOpeningYears() throws {
        HistoricalBasemaps.loadAtlasDirectory(atlas)
        let epochs: [String: Int] = [
            "china_1931": 1930, "china_1937": 1938, "ww2_eve_1936": 1938,
            "ww2_europe_1939": 1938, "barbarossa_1941": 1938,
            "ww2_asia_1941": 1945, "pacific_1941": 1945, "coldwar_1950": 1960, "modern_2025": 2010
        ]
        for id in epochs.keys.sorted() {
            var sc = try XCTUnwrap(HistoricalScenarios.scenario(id: id))
            let year = try XCTUnwrap(epochs[id])
            let note = try XCTUnwrap(HistoricalBoundarySources.note(for: sc))
            XCTAssertNotEqual(sc.year, year)
            XCTAssertTrue(note.contains(String(sc.year)), id)
            XCTAssertTrue(note.contains(String(year)), id)
            let source = try XCTUnwrap(HistoricalBasemaps.bakedScenarioGIS(id: id, expectedCount: 19_928))
            XCTAssertEqual(source.nationCount, sc.nations.count, id)
            XCTAssertEqual(source.region, sc.region.rawValue, id)
            XCTAssertEqual(source.ownerMask.count, 19_928, id)
            sc.year += 1
            XCTAssertNil(HistoricalBoundarySources.note(for: sc))
            sc.year -= 1
            sc.isOfficial = false
            XCTAssertNil(HistoricalBoundarySources.note(for: sc))
        }
        let war = try XCTUnwrap(HistoricalScenarios.scenario(id: "ww1_1914"))
        let note = try XCTUnwrap(HistoricalBoundarySources.note(for: war))
        XCTAssertTrue(note.contains("自治冰岛"))
        XCTAssertTrue(note.contains("留白不代表中立"))
    }

    func test721CoastalSitesSurvivePartitionAndReloadNearTheirActualPositions() throws {
        let inputs = try NativeCreationTests.inputs()
        HistoricalBasemaps.loadAtlasDirectory(atlas)
        let cases = [("china_1931", "japan", ["大连", "京城"]),
                     ("ww2_eve_1936", "france", ["拉巴特", "突尼斯", "阿尔及尔"]),
                     ("ww2_europe_1939", "france", ["拉巴特", "突尼斯", "阿尔及尔"])]
        for (id, nation, towns) in cases {
            var sc = try XCTUnwrap(HistoricalScenarios.scenario(id: id))
            let index = try XCTUnwrap(sc.nations.firstIndex { $0.id == nation })
            let field = try XCTUnwrap(RegionalPlayfield.prepare(sc, document: inputs.document, atlas: atlas))
            let map = try reload(sc, field, inputs)
            let picker = CellPicker(map: map)
            let pitch = sqrt(Double(map.width) * Double(map.height) / Double(map.cellCount))
            for town in towns {
                let pin = try XCTUnwrap(sc.nations[index].anchors.first { $0.provinceName == town })
                let p = try XCTUnwrap(field.projection.point(lon: pin.lon, lat: pin.lat,
                                                             width: Double(map.width), height: Double(map.height)))
                let sites = map.meta.cities.filter { $0.name == town }
                XCTAssertEqual(sites.count, 1, town)
                let city = try XCTUnwrap(sites.first, town)
                let cell = try XCTUnwrap(picker.cell(atX: city.x, y: city.y), town)
                XCTAssertEqual(map.meta.provinces[city.province].nation, index, town)
                XCTAssertEqual(map.nation(ofCell: cell), index, town)
                XCTAssertLessThan(hypot(Double(city.x)-p.x, Double(city.y)-p.y), 1.5 * pitch, town)
            }
            sc.startDay = (sc.startDay ?? 1) + 1
            let changed = try XCTUnwrap(RegionalPlayfield.prepare(sc, document: inputs.document, atlas: atlas))
            XCTAssertTrue(changed.coastalCells.isEmpty, id)
        }
    }

    func testAdditionalExtentNeedsItsSourceAndOldAtlasStillLoads() throws {
        let sc = try XCTUnwrap(HistoricalScenarios.scenario(id: "ww1_1914"))
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let target = base.appendingPathComponent("History")
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }
        try FileManager.default.copyItem(at: atlas.appendingPathComponent("History/1914.json"),
                                         to: target.appendingPathComponent("1914.json"))
        let legacy = try XCTUnwrap(RegionalHistoricalExtent(sc, atlas: base))
        XCTAssertNil(legacy.owner(lon: -19, lat: 64.8))
        XCTAssertNotNil(legacy.owner(lon: 51, lat: 58))
        try Data("{}".utf8).write(to: target.appendingPathComponent("1914_additions.json"))
        let invalid = try XCTUnwrap(RegionalHistoricalExtent(sc, atlas: base))
        XCTAssertNil(invalid.owner(lon: 2.88, lat: 33.8))
        XCTAssertEqual(invalid.owner(lon: 51, lat: 58), legacy.owner(lon: 51, lat: 58))
    }

    private func reload(_ sc: HistoricalScenario, _ field: RegionalPlayfield, _ inputs: CreationMap.Inputs) throws -> WorldMap {
        var opt = NativeCreation.Options(seed: "real-\(sc.id)", template: "continents", count: sc.nations.count,
                                         cityCount: sc.provinceCount, relations: "historical")
        opt.historicalScenario = sc
        opt.realisticGeography = true
        opt.organicBorders = true
        opt.historicalRoute = "historical"
        opt.eventControl = "historical"
        opt.provinceGranularity = .ultraFine
        let built = try field.withMap {
            try NativeCreation.generate(opt, inputs: inputs, worldId: sc.id, runId: "regional",
                topologyProvider: EmptyScenarioTopologyProvider(), deferStaticsEncoding: true)
        }
        let bytes = try XCTUnwrap(built.rawMapBinary)
        let meta = try XCTUnwrap(built.rawMapMeta)
        return try WorldMap(binary: bytes, meta: JSONDecoder().decode(WorldMeta.self, from: Data(meta.json.utf8)))
    }

    func testTaipeiIsDryOnBoth1941MapsWithoutMovingTokyo() throws {
        let inputs = try NativeCreationTests.inputs()
        HistoricalBasemaps.loadAtlasDirectory(atlas)
        for id in ["ww2_asia_1941", "pacific_1941"] {
            let sc = try XCTUnwrap(HistoricalScenarios.scenario(id: id))
            let field = try XCTUnwrap(RegionalPlayfield.prepare(sc, document: inputs.document, atlas: atlas))
            let jp = try XCTUnwrap(sc.nations.firstIndex { $0.id == "japan" })
            let town = try XCTUnwrap(sc.nations[jp].anchors.first { $0.provinceName == "台北" })
            let doc = inputs.document
            let q = try XCTUnwrap(field.projection.point(lon: town.lon, lat: town.lat, width: doc.width, height: doc.height))
            func distance(_ i: Int) -> Double {
                let p = doc.points[i]
                return hypot(p.0 - q.x, p.1 - q.y)
            }
            let i = try XCTUnwrap(doc.points.indices.min { distance($0) < distance($1) })
            XCTAssertEqual(field.coast.surface(lon: town.lon, lat: town.lat), .land)
            XCTAssertGreaterThanOrEqual(field.heights[i], 20)
            XCTAssertEqual(field.geography?.ownerMask[i], Int8(jp))
            XCTAssertNotEqual(try XCTUnwrap(field.capitalCells[jp]), i)
        }
    }

    func testNonparticipatingNorthIsNotAwardedToSeoul() throws {
        let sc = try XCTUnwrap(HistoricalScenarios.scenario(id: "modern_2025"))
        let inputs = try NativeCreationTests.inputs()
        HistoricalBasemaps.loadAtlasDirectory(atlas)
        let field = try XCTUnwrap(RegionalPlayfield.prepare(sc, document: inputs.document, atlas: atlas))
        let south = try XCTUnwrap(sc.nations.firstIndex { $0.id == "south_korea" })
        XCTAssertFalse(sc.nations[south].anchors.contains { $0.provinceName == "半岛北疆" })
        XCTAssertTrue(HistoricalBoundarySources.note(for: sc)?.contains("朝鲜未参演") == true)
        let m = try reload(sc, field, inputs)
        let picker = CellPicker(map: m)
        func sample(_ lon: Double, _ lat: Double) throws -> Int {
            let p = try XCTUnwrap(field.projection.point(lon: lon, lat: lat, width: Double(m.width), height: Double(m.height)))
            return try XCTUnwrap(picker.cell(atX: Float(p.x), y: Float(p.y)))
        }
        let pyongyang = try sample(125.76, 39.02)
        let seoul = try sample(126.98, 37.57)
        XCTAssertTrue(m.isLand(pyongyang))
        XCTAssertEqual(field.geography?.ownerMask[pyongyang], -2)
        XCTAssertNil(m.nation(ofCell: pyongyang))
        XCTAssertEqual(m.nation(ofCell: seoul), south)
    }

    func testVisBaseIsSelectableAndOccupiedCitiesSurvivePartitionAndReload() throws {
        let sc = try XCTUnwrap(HistoricalScenarios.scenario(id: "europe_1944"))
        let inputs = try NativeCreationTests.inputs()
        HistoricalBasemaps.loadAtlasDirectory(atlas)
        let field = try XCTUnwrap(RegionalPlayfield.prepare(sc, document: inputs.document, atlas: atlas))
        let partisan = try XCTUnwrap(sc.nations.firstIndex { $0.id == "yugoslav_part" })
        let seat = sc.nations[partisan]
        XCTAssertEqual(seat.capitalName, "维斯岛据点")
        XCTAssertEqual(field.coast.surface(lon: seat.capitalLon, lat: seat.capitalLat), .land)
        XCTAssertFalse(seat.anchors.contains { $0.lon == 19.26 || $0.lon == 20.45 })
        XCTAssertTrue(HistoricalBoundarySources.note(for: sc)?.contains("维斯岛") == true)
        let m = try reload(sc, field, inputs)
        let picker = CellPicker(map: m)
        func site(_ lon: Double, _ lat: Double, _ expected: String) throws -> Int {
            let q = try XCTUnwrap(field.projection.point(lon: lon, lat: lat, width: Double(m.width), height: Double(m.height)))
            let i = try XCTUnwrap(picker.cell(atX: Float(q.x), y: Float(q.y)))
            XCTAssertTrue(m.isLand(i), expected)
            let owner = try XCTUnwrap(m.nation(ofCell: i))
            XCTAssertEqual(sc.nations[owner].id, expected)
            XCTAssertEqual(field.geography?.ownerMask[i], Int8(owner))
            return i
        }
        let island = try site(seat.capitalLon, seat.capitalLat, "yugoslav_part")
        let c = m.meta.cities[m.meta.nations[partisan].capital]
        XCTAssertEqual(Int(m.province[island]), c.province)
        XCTAssertEqual(c.name, "维斯岛据点")
        XCTAssertEqual(picker.cell(atX: c.x, y: c.y).map { Int(m.province[$0]) }, c.province)
        for (lon, lat) in [(18.41, 43.86), (20.45, 44.79), (19.26, 42.44)] {
            _ = try site(lon, lat, "germany")
        }
    }
}
