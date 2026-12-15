import Foundation
import XCTest
@testable import LieguojiCore

final class RealWorldGeographyAccuracyV4212Tests: XCTestCase {
    private let directory = NativeCreationTests.resources.appendingPathComponent("HistoricalAtlas")

    override func setUpWithError() throws {
        HistoricalBasemaps.registerDefaultAtlasDirectory(directory)
        HistoricalBasemaps.loadAtlasDirectory(directory)
        XCTAssertTrue(AdminContourAtlas.register(url: directory.appendingPathComponent("admin_atlas_v1.lga1")))
    }

    override func tearDown() {
        HistoricalEvents.resetExternalEvents()
        Session.uninstall()
        UnitKinds.enabled = false
        DeclarationEngine.temper = nil
        DeclarationEngine.pact = nil
        DeclarationEngine.stance = nil
        ArmyAutonomy.temper = nil
    }

    private typealias Pin = (name: String, lon: Double, lat: Double)

    private func nearest(_ grid: TerrainGraph, _ region: HistoricalRegion, _ lon: Double, _ lat: Double) -> Int {
        let point = HistoricalBasemaps.project(lon: lon, lat: lat, region: region, width: grid.width, height: grid.height)
        func distance(_ index: Int) -> Double { hypot(grid.points[index].0 - point.x, grid.points[index].1 - point.y) }
        return grid.points.indices.min { distance($0) < distance($1) }!
    }

    func testTerrainDistributionAndSurveyPoints() throws {
        let grid = try NativeCreationTests.inputs().grid
        XCTAssertEqual(grid.points.count, 19_928)
        let limits: [HistoricalRegion: ClosedRange<Double>] = [.world: 0.16...0.28, .china: 0.24...0.36,
            .huaxia: 0.18...0.32, .europe: 0.14...0.26, .eastAsiaJapan: 0.20...0.34,
            .japanDetail: 0.25...0.42, .mediterranean: 0.22...0.36]
        let islands: [(String, Double, Double)] = [
            ("台湾",121.55,23.98), ("海南",110.3,19.2), ("本州",135.7,34.99), ("九州",130.7,32.8),
            ("四国",133.48,33.83), ("北海道",142,43), ("大不列颠",-1.3,52), ("爱尔兰",-8,53),
            ("西西里",14.1,37.55), ("科西嘉",9.1,42.18), ("撒丁",9,40), ("克里特",24.88,35.22),
            ("苏门答腊",100.5,-0.8), ("爪哇",110.34,-7.5), ("婆罗洲",114,1), ("吕宋",121.1,15.3),
            ("苏拉威西",120.4,-1.4), ("新几内亚",143,-5), ("古巴",-78.2,21.9), ("马达加斯加",47.4,-18.8),
        ]
        for region in HistoricalRegion.allCases where region != .custom {
            let heights = try XCTUnwrap(HistoricalBasemaps.bakedHeights(region: region, expectedCount: grid.points.count))
            let land = heights.filter { $0 >= 20 }
            XCTAssertFalse(land.isEmpty)
            let fraction = Double(land.filter { $0 >= 65 }.count) / Double(land.count)
            XCTAssertTrue(try XCTUnwrap(limits[region]).contains(fraction), "\(region) \(fraction)")
            XCTAssertTrue(land.allSatisfy { (22...95).contains($0) })
            XCTAssertTrue(heights.contains { (1...12).contains($0) }, region.rawValue)
            XCTAssertTrue(heights.contains { (16...19).contains($0) }, region.rawValue)
            for (name, lon, lat) in islands where (region.lonMin...region.lonMax).contains(lon)
                && (region.latMin...region.latMax).contains(lat) {
                XCTAssertGreaterThanOrEqual(heights[nearest(grid, region, lon, lat)], 20, "\(region): \(name)")
            }
        }
        let plains: [(HistoricalRegion, Double, Double)] = [(.china,116.4,39.9),(.china,117.2,39.13),(.china,121.47,31.23),
            (.china,104.07,30.67),(.china,113.27,23.13),(.huaxia,114,36),(.huaxia,121.47,31.23),(.europe,-0.13,51.51),
            (.europe,2.35,48.86),(.europe,13.405,52.52),(.europe,37.62,55.76),(.world,116.4,39.9),(.world,-90,34),
            (.world,-60,-3),(.world,25,0),(.world,77,27),(.world,90,58)]
        for (region, lon, lat) in plains {
            let heights = try XCTUnwrap(HistoricalBasemaps.bakedHeights(region: region, expectedCount: grid.points.count))
            let value = heights[nearest(grid, region, lon, lat)]
            XCTAssertTrue((20..<45).contains(value), "\(region) \(lon),\(lat) height=\(value)")
        }
        let peaks: [(HistoricalRegion, Double, Double)] = [(.china,87,28),(.china,90,33),(.europe,7.66,45.98),(.world,-70,-32)]
        for (region, lon, lat) in peaks {
            let heights = try XCTUnwrap(HistoricalBasemaps.bakedHeights(region: region, expectedCount: grid.points.count))
            XCTAssertGreaterThanOrEqual(heights[nearest(grid, region, lon, lat)], 68, region.rawValue)
        }
    }

    func testRegionalAdministrativeIsolation() throws {
        let blocked = ["赫拉特", "喀布尔", "巴米扬", "坎大哈", "巴尔赫", "朱兹詹", "布哈拉", "撒马尔罕", "塔什干", "费尔干纳"]
        for region in [HistoricalRegion.europe, .mediterranean, .japanDetail] {
            let excluded = region == .japanDetail ? ["通辽","沈阳","大连","鞍山","抚顺","本溪","丹东","锦州","辽宁","釜山"] : blocked
            let outside = HistoricalBasemaps.project(lon: region.lonMin - 0.01, lat: (region.latMin + region.latMax) / 2,
                                                     region: region, width: 1600, height: 900)
            let sample = try XCTUnwrap(AdminContourAtlas.sampleAdminUnitIds(region: region, points: [(outside.x, outside.y)], width: 1600, height: 900))
            XCTAssertEqual(sample.unitIds, [0])
            XCTAssertFalse(sample.names.isEmpty)
            for unit in sample.names { XCTAssertFalse(excluded.contains(where: unit.hasPrefix), "\(region): \(unit)") }
        }
    }

    func testAdministrativePluralityAndStrategicPriority() throws {
        let scenario = try XCTUnwrap(HistoricalScenarios.scenario(id: "china_1931"))
        let projected = HistoricalBasemaps.project(lon: 117.2, lat: 31.83, region: .china, width: 1600, height: 900)
        let region = Regions.Region(ring: [], area: 1, center: (projected.x, projected.y), height: 25, members: [], neighbors: [])
        let names = HistoricalScenarios.assignProvinceNames(scenario: scenario, regions: [region, region], owners: [0,0],
            seeds: [], width: 1600, height: 900, anchoredNames: [nil,"庐江"], adminUnitIds: [1,2,0,2,2],
            adminNames: ["六安市", "合肥市"], cellProvinces: [0,0,0,0,1])
        XCTAssertEqual(names, ["合肥", "庐江"])
    }

    func testAllOfficialMasksAndHistoricalControl() throws {
        let grid = try NativeCreationTests.inputs().grid
        let scenarios = HistoricalScenarios.allScenarios.filter { $0.region != .custom }
        XCTAssertEqual(Set(scenarios.map(\.id)).count, 38)
        let checks: [String: [(Double, Double, String)]] = [
            "china_1931": [(116.4,39.9,"northeast"),(121.6,38.9,"japan"),(121.56,25.03,"japan"),(116.03,25.88,"cpc"),(121.47,31.23,"roc")],
            "china_1937": [(116.4,39.9,"roc"),(118.18,39.63,"japan"),(109.48,36.6,"cpc"),(125.3,43.9,"manchukuo"),(114.16,22.3,"uk_hk"),(113.55,22.2,"portugal_macau")],
            "ww2_eve_1936": [(16.4,48.2,"austria"),(14.44,50.1,"czechoslovakia"),(19.77,60.11,"finland"),(22.94,36.48,"greece")],
            "ww2_europe_1939": [(16.4,48.2,"germany"),(14.44,50.1,"germany"),(20.5,54.71,"germany"),(18.64,54.35,"poland"),(21.01,52.23,"poland")],
            "barbarossa_1941": [(2.35,48.86,"germany"),(3.4,46.13,"vichy_france"),(21.01,52.23,"germany"),(30.5,50.4,"ussr")],
            "ww2_asia_1941": [(121.47,31.23,"japan"),(106.5,29.5,"roc"),(125.3,43.9,"manchukuo"),(103.82,1.35,"uk_malaya"),(121,14.6,"philippines")],
            "pacific_1941": [(114.3,30.59,"japan"),(121,14.6,"usa"),(106.85,-6.2,"dutch_ei"),(103.82,1.35,"malaya_uk"),(120.91,6.14,"usa")],
            "coldwar_1950": [(13.405,52.52,"east_germany"),(116.4,39.9,"prc"),(37.62,55.76,"ussr")],
            "modern_2025": [(116.4,39.9,"china"),(37.62,55.76,"russia"),(-60,-3,"brazil"),(105.97,3.04,"indonesia")],
        ]
        for scenario in scenarios {
            let mask = try XCTUnwrap(HistoricalBasemaps.bakedScenarioGIS(id: scenario.id, expectedCount: grid.points.count))
            let heights = try XCTUnwrap(HistoricalBasemaps.bakedHeights(region: scenario.region, expectedCount: grid.points.count))
            XCTAssertEqual(mask.region, scenario.region.rawValue)
            XCTAssertEqual(mask.nationCount, scenario.nations.count)
            var seen = Set<Int>()
            for (cell, owner) in mask.ownerMask.enumerated() {
                if (heights[cell] < 20) != (owner == -1) || owner < -2 || Int(owner) >= mask.nationCount || (heights[cell] < 20) != (mask.popDensity[cell] == 0) {
                    XCTFail("\(scenario.id) invalid cell \(cell): \(heights[cell]) / \(owner)")
                    break
                }
                if owner >= 0 { seen.insert(Int(owner)) }
            }
            XCTAssertEqual(seen.count, mask.nationCount, scenario.id)
            for (lon, lat, nation) in checks[scenario.id] ?? [] {
                let owner = Int(mask.ownerMask[nearest(grid, scenario.region, lon, lat)])
                XCTAssertEqual(owner, scenario.nations.firstIndex { $0.id == nation }, "\(scenario.id) \(lon),\(lat) \(nation)")
            }
        }
    }

    private func verify(_ scenarioID: String, _ pins: [Pin], tolerance: Double) throws {
        let inputs = try NativeCreationTests.inputs()
        let scenario = try XCTUnwrap(HistoricalScenarios.scenario(id: scenarioID))
        var options = NativeCreation.Options(seed: "gis-4212-" + scenarioID, template: "continents",
                                             count: scenario.nations.count, cityCount: scenario.provinceCount,
                                             relations: "historical")
        options.historicalScenario = scenario
        options.historicalRoute = "historical"
        let built = try NativeCreation.generate(options, inputs: inputs, worldId: scenarioID, runId: "audit-4212")
        let map = try XCTUnwrap(built.directWorldMap)
        let picker = CellPicker(map: map)
        let scale = built.run.scale.asNumber
        let cities = built.run.world.cities.asArray
        let lakes = LakeBarrier(map, rivers: map.rivers)
        XCTAssertEqual(Set(cities.map { $0.name.asString }).count, cities.count, scenarioID)
        for (index, city) in cities.enumerated() {
            let point = TravelPoint(x: city.position.x.asNumber / scale, y: city.position.y.asNumber / scale)
            let label = scenarioID + ": " + city.name.asString
            let cell = try XCTUnwrap(picker.cell(atX: Float(point.x), y: Float(point.y)), label)
            XCTAssertTrue(map.isLand(cell), label)
            XCTAssertFalse(lakes.contains(point), label)
            XCTAssertEqual(Int(map.province[cell]), index, label)
        }
        var totalDegrees = 0.0, totalKm = 0.0, measured = 0
        for pin in pins {
            guard let index = cities.firstIndex(where: { $0.name.asString == pin.name }) else {
                XCTFail("\(scenarioID) missing \(pin.name)")
                continue
            }
            let city = cities[index]
            let point = TravelPoint(x: city.position.x.asNumber / scale, y: city.position.y.asNumber / scale)
            let geo = HistoricalBasemaps.unproject(x: point.x, y: point.y, region: scenario.region,
                                                   width: inputs.document.width, height: inputs.document.height)
            let degrees = hypot(geo.lon - pin.lon, geo.lat - pin.lat)
            let radians = Double.pi / 180
            let hav = pow(sin((geo.lat - pin.lat) * radians / 2), 2) + cos(geo.lat * radians) * cos(pin.lat * radians)
                * pow(sin((geo.lon - pin.lon) * radians / 2), 2)
            let km = 12_742 * asin(sqrt(min(1, hav)))
            let area = map.province.filter { $0 == Int32(index) }.count
            print("GIS_PIN \(scenarioID) \(pin.name) \(geo.lon) \(geo.lat) deg=\(degrees) km=\(km) area=\(area)")
            totalDegrees += degrees
            totalKm += km
            measured += 1
            XCTAssertEqual(city.provinceId.asString, "p-\(index)")
            XCTAssertEqual(city.label.x.asNumber, city.position.x.asNumber)
            XCTAssertEqual(city.label.y.asNumber, city.position.y.asNumber)
            XCTAssertLessThanOrEqual(degrees, tolerance, pin.name)
            if scenarioID == "china_1931", pin.name == "上海" {
                XCTAssertGreaterThanOrEqual(area, 4)
                XCTAssertLessThan(degrees, 0.15)
            }
        }
        XCTAssertEqual(measured, pins.count)
        print("GIS_MEAN \(scenarioID) n=\(measured) deg=\(totalDegrees / Double(measured)) km=\(totalKm / Double(measured))")
    }

    func testChina1931Cities() throws {
        try verify("china_1931", [("北平",116.407,39.904), ("天津",117.20,39.13), ("沈阳",123.43,41.80),
            ("上海",121.474,31.230), ("南京",118.797,32.060), ("武汉",114.31,30.59), ("重庆",106.55,29.56),
            ("广州",113.264,23.129), ("成都",104.066,30.572), ("哈尔滨",126.64,45.76), ("台北",121.565,25.034)], tolerance: 0.25)
    }

    func testEurope1939Cities() throws {
        try verify("ww2_europe_1939", [("伦敦",-0.128,51.507), ("巴黎",2.352,48.857), ("柏林",13.405,52.52),
            ("华沙",21.012,52.23), ("柯尼斯堡",20.51,54.71), ("罗马",12.496,41.903), ("莫斯科",37.617,55.755)], tolerance: 0.12)
    }

    func testAsia1941Cities() throws {
        try verify("ww2_asia_1941", [("东京",139.692,35.69), ("大阪",135.502,34.694), ("上海",121.474,31.230),
            ("重庆",106.55,29.56), ("新加坡",103.82,1.35), ("马尼拉",120.984,14.60)], tolerance: 0.12)
    }

    func testColdWar1950Cities() throws {
        try verify("coldwar_1950", [("莫斯科",37.617,55.755), ("伦敦",-0.128,51.507), ("巴黎",2.352,48.857),
            ("华盛顿",-77.037,38.898), ("北京",116.407,39.904), ("东京",139.692,35.69)], tolerance: 0.12)
    }
}
