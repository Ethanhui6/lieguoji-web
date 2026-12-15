import Foundation
import XCTest
import LieguojiCore

final class RegionalCoastlineTests: XCTestCase {
    private var atlas: URL {
        NativeCreationTests.resources.appendingPathComponent("HistoricalAtlas")
    }

    func testRegionalFramesAndDateLine() throws {
        XCTAssertNil(RegionalProjection(region: .custom))
        for region in HistoricalRegion.allCases where region != .custom {
            let frame = try XCTUnwrap(RegionalProjection(region: region))
            for x in 0...8 {
                for y in 0...8 {
                    let lon = frame.west + (frame.east - frame.west) * Double(x) / 8
                    let lat = frame.south + (frame.north - frame.south) * Double(y) / 8
                    let pt = try XCTUnwrap(frame.project(lon: lon, lat: lat))
                    XCTAssertTrue((0...frame.aspect).contains(pt.x) && (0...1).contains(pt.y))
                    let back = try XCTUnwrap(frame.unproject(pt))
                    XCTAssertEqual(frame.longitude(back.lon), lon, accuracy: 0.00001)
                    XCTAssertEqual(back.lat, lat, accuracy: 0.00001)
                }
            }
        }
        let pacific = try XCTUnwrap(RegionalProjection(region: .eastAsiaJapan))
        let hawaii = try XCTUnwrap(pacific.project(lon: -157.86, lat: 21.31))
        XCTAssertEqual(hawaii, pacific.project(lon: 202.14, lat: 21.31))
        XCTAssertEqual(try XCTUnwrap(pacific.unproject(hawaii)).lon, -157.86, accuracy: 0.00001)
        XCTAssertNil(pacific.project(lon: -40, lat: 20))
        XCTAssertNil(pacific.project(lon: .nan, lat: 20))
    }

    func testJapaneseShorelineAndLakes() throws {
        let japan = try XCTUnwrap(RegionalCoastline.load(region: .japanDetail, atlas: atlas))
        XCTAssertEqual(japan.surface(lon: 141.35, lat: 43.06), .land) // Hokkaido
        XCTAssertEqual(japan.surface(lon: 138.37, lat: 38.04), .land) // Sado
        XCTAssertEqual(japan.surface(lon: 134.28, lat: 34.5), .land)  // Shodoshima
        XCTAssertEqual(japan.surface(lon: 136.1, lat: 35.25), .lake)   // Biwa
        XCTAssertEqual(japan.surface(lon: 138.09, lat: 36.05), .lake)  // Suwa
        XCTAssertEqual(japan.surface(lon: 138.11, lat: 36.04), .land)  // W09 southeast bank
        XCTAssertEqual(japan.surface(lon: 141, lat: 35), .sea)
        XCTAssertNil(japan.surface(lon: 180, lat: 0))
    }

    func testMalformedAndWrongRegionAreRejected() throws {
        var bytes = try Data(contentsOf: atlas.appendingPathComponent("Coasts/japan_detail.lgc"))
        XCTAssertNil(RegionalCoastline(region: .europe, data: bytes))
        XCTAssertNil(RegionalCoastline(region: .japanDetail, data: bytes.prefix(79)))
        bytes[51] ^= 1
        XCTAssertNil(RegionalCoastline(region: .japanDetail, data: bytes))
        let badLayer = Array(bytes.dropLast(32))
        let signed = Data(badLayer + GISPackLoader.sha256Bytes(badLayer))
        XCTAssertNil(RegionalCoastline(region: .japanDetail, data: signed))
    }
}
