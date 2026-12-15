import Foundation
import XCTest
@testable import LieguojiCore

final class HistoryCapital632Tests: XCTestCase {
    func testChuCapitalIsSelectableOnItsOwnLand() throws {
        let sc = try XCTUnwrap(HistoricalScenarios.scenario(id: "zhanguo_260bce"))
        let inputs = try NativeCreationTests.inputs()
        let atlas = NativeCreationTests.resources.appendingPathComponent("HistoricalAtlas")
        HistoricalBasemaps.loadAtlasDirectory(atlas)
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
        let m = try XCTUnwrap(built.directWorldMap)
        let picker = CellPicker(map: m)
        XCTAssertEqual(m.meta.cities.filter { $0.name == "陈郢" }.count, 1)
        for (i, nation) in m.meta.nations.enumerated() {
            let c = m.meta.cities[nation.capital]
            let cell = try XCTUnwrap(picker.cell(atX: c.x, y: c.y))
            XCTAssertTrue(m.isLand(cell), c.name)
            XCTAssertEqual(Int(m.province[cell]), c.province, c.name)
            XCTAssertEqual(m.nation(ofCell: cell), i, c.name)
            if sc.nations[i].id == "chu" { XCTAssertEqual(c.name, "陈郢") }
        }
    }
}
