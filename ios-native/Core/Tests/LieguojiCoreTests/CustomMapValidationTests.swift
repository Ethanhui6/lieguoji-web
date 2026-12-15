import Foundation
import XCTest
@testable import LieguojiCore

final class CustomMapValidationTests: XCTestCase {
    private func scenario() throws -> HistoricalScenario {
        var sc = try XCTUnwrap(HistoricalScenarios.scenario(id: "ww1_1914"))
        sc.isOfficial = false
        return sc
    }

    func testHeightRunsAreCompleteAndInRange() throws {
        let heights = [UInt8](repeating: 19, count: 270) + [20, 100]
        let encoded = HistoricalScenario.encodeHeights(heights)
        XCTAssertEqual(HistoricalScenarios.decodeHeights(encoded, expectedCount: 0), heights)
        XCTAssertEqual(HistoricalScenario.decodeHeights(encoded, expectedCount: heights.count), heights)
        XCTAssertNil(HistoricalScenario.decodeHeights(encoded, expectedCount: heights.count - 1))
        let bytes = try XCTUnwrap(Data(base64Encoded: encoded))
        for suffix in [Data([1]), Data([0, 0]), Data([1, 5])] {
            XCTAssertNil(HistoricalScenario.decodeHeights((bytes + suffix).base64EncodedString(), expectedCount: 0))
        }
        for (index, value) in [(8, 0), (9, 101), (bytes.count - 2, 2)] {
            var bad = bytes
            bad[index] = UInt8(value)
            XCTAssertNil(HistoricalScenarios.decodeHeights(bad.base64EncodedString(), expectedCount: 0))
        }
    }

    func testOwnerRunsCannotBeTruncatedOrPadded() throws {
        let grid = [Int16](repeating: 0, count: 256) + [-2, -1, 1]
        let encoded = HistoricalScenario.encodeOwnerGrid(grid)
        XCTAssertEqual(HistoricalScenario.decodeOwnerGrid(encoded, expectedCount: grid.count), grid)
        XCTAssertNil(HistoricalScenario.decodeOwnerGrid(encoded, expectedCount: Int.max))
        let bytes = try XCTUnwrap(Data(base64Encoded: encoded))
        for suffix in [Data([1]), Data([0, 0, 0]), Data([1, 0, 0])] {
            XCTAssertNil(HistoricalScenario.decodeOwnerGrid((bytes + suffix).base64EncodedString(), expectedCount: grid.count))
        }
        for badRun: UInt8 in [0, 2] {
            var bad = bytes
            bad[bytes.count - 3] = badRun
            XCTAssertNil(HistoricalScenario.decodeOwnerGrid(bad.base64EncodedString(), expectedCount: grid.count))
        }
    }

    func testRegionalTemplateAndHandDrawnMapUseDifferentSources() throws {
        let doc = try NativeCreationTests.inputs().document
        var sc = try scenario()
        XCTAssertNil(try sc.validatedCustomMap(document: doc))
        sc.region = .custom
        XCTAssertThrowsError(try sc.validatedCustomMap(document: doc))
        var heights = [UInt8](repeating: 40, count: doc.points.count)
        heights[0] = 19
        heights[1] = 20
        sc.customHeightsBase64 = HistoricalScenario.encodeHeights(heights)
        var cells = [Int](repeating: -1, count: heights.count)
        cells[1] = 812
        sc.customProvinceCells = cells
        let reopened = try JSONDecoder().decode(HistoricalScenario.self, from: JSONEncoder().encode(sc))
        let map = try XCTUnwrap(reopened.validatedCustomMap(document: doc))
        XCTAssertEqual(map.heights, heights)
        XCTAssertEqual(reopened.customProvinceCells, cells)
        XCTAssertNil(map.ownerMask)
        for bad in [-2, Int.max] {
            sc.customProvinceCells?[1] = bad
            XCTAssertThrowsError(try sc.validatedCustomMap(document: doc))
        }
        sc.customProvinceCells = Array(cells.dropLast())
        XCTAssertThrowsError(try sc.validatedCustomMap(document: doc))
    }

    func testOwnerRasterReprojectsBeforeAnyFixedHeightCopy() throws {
        let doc = try NativeCreationTests.inputs().document
        var sc = try scenario()
        sc.region = .custom
        sc.customOwnerGridW = 8
        sc.customOwnerGridH = 8
        let grid = (0..<64).map { Int16($0 / 16 - 2) }
        sc.customOwnerGridBase64 = HistoricalScenario.encodeOwnerGrid(grid)
        // A legacy fixed-height copy may have been saved for a different mesh.
        sc.customHeightsBase64 = HistoricalScenario.encodeHeights([60, 45])
        let map = try XCTUnwrap(sc.validatedCustomMap(document: doc))
        let mask = try XCTUnwrap(map.ownerMask)
        XCTAssertEqual(Set(mask), [-2, -1, 0, 1])
        XCTAssertEqual(mask.count, doc.points.count)
        XCTAssertEqual(map.heights.count, mask.count)
        XCTAssertEqual(map.popDensity?.count, mask.count)
        XCTAssertTrue(mask.indices.allSatisfy { (mask[$0] == -1) == (map.heights[$0] < 20) })
        sc.customOwnerGridW = Int.max
        XCTAssertThrowsError(try sc.validatedCustomMap(document: doc))
        sc.customOwnerGridW = nil
        XCTAssertThrowsError(try sc.validatedCustomMap(document: doc))
        sc.customOwnerGridW = 8
        sc.customOwnerGridBase64 = "not a grid"
        sc.customHeightsBase64 = HistoricalScenario.encodeHeights(map.heights)
        XCTAssertThrowsError(try sc.validatedCustomMap(document: doc))
        for bad in [Int16(-3), Int16(sc.nations.count)] {
            sc.customOwnerGridBase64 = HistoricalScenario.encodeOwnerGrid([Int16](repeating: bad, count: 64))
            XCTAssertThrowsError(try sc.validatedCustomMap(document: doc))
        }
    }

    func testCreationRejectsDamagedMapInsteadOfChangingTerrain() throws {
        let inputs = try NativeCreationTests.inputs()
        var opt = NativeCreation.Options(seed: "map-validation", template: "continents", count: 2, cityCount: 60)
        func reject(_ options: NativeCreation.Options, _ cause: String) {
            XCTAssertThrowsError(try NativeCreation.generate(options, inputs: inputs, worldId: "invalid", runId: "invalid")) {
                XCTAssertTrue($0.localizedDescription.contains(cause), $0.localizedDescription)
            }
        }
        var sc = try scenario()
        sc.customHeightsBase64 = HistoricalScenario.encodeHeights([20])
        opt.historicalScenario = sc
        reject(opt, "高程")
        opt.historicalScenario?.customOwnerGridW = Int.max
        opt.historicalScenario?.customOwnerGridH = Int.max
        opt.historicalScenario?.customOwnerGridBase64 = HistoricalScenario.encodeOwnerGrid([0])
        reject(opt, "归属栅格")
        opt.historicalScenario = try scenario()
        opt.historicalScenario?.provinceCount = Int.max
        reject(opt, "州郡数量")
        opt.historicalScenario = nil
        opt.heights = [UInt8](repeating: 101, count: inputs.document.points.count)
        reject(opt, "高程")
        opt.heights = [UInt8](repeating: 40, count: inputs.document.points.count)
        opt.customProvinces = [0, 1]
        reject(opt, "手绘州界")
    }
}
