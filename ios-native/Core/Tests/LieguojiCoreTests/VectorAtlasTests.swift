import Foundation
import XCTest
import LieguojiCore

final class VectorAtlasTests: XCTestCase {
    // A rectangular mesh split by a diagonal. Re-sign mutations so that
    // geometry tests reach the parser even when the checksum is valid.
    private func fixture(_ edits: [Int: UInt32] = [:]) -> Data {
        var bytes = Array("LGVT".utf8)
        func word(_ value: UInt32) {
            withUnsafeBytes(of: value.littleEndian) { bytes.append(contentsOf: $0) }
        }
        word(1)
        bytes += Array("china".utf8) + [UInt8](repeating: 0, count: 11)
        let x0: UInt32 = 7_300_000, y0: UInt32 = 1_750_000
        let x1: UInt32 = 14_650_000, y1: UInt32 = 5_400_000
        let words: [UInt32] = [
            x0, y0, x1, y1, 4, 2,
            x0, y0, x0, y1, x1, y0, x1, y1,
            0, 2, 3, 310000, 0, 3, 1, 1
        ]
        for (i, value) in words.enumerated() { word(edits[i] ?? value) }
        return Data(bytes + GISPackLoader.sha256Bytes(bytes))
    }

    func testPickingAndReverseEdges() throws {
        let atlas = try VectorAtlas(data: fixture(), region: .china)
        XCTAssertEqual(atlas.faces[0].neighbors.z, 1)
        XCTAssertEqual(atlas.faces[1].neighbors.x, 0)
        XCTAssertEqual(atlas.faces[0].administrativeCode, 310000)
        XCTAssertTrue(atlas.faces[1].isLake)
        XCTAssertEqual(atlas.faceIndex(lon: 146.5, lat: 17.5), 0)
        XCTAssertEqual(atlas.faceIndex(lon: 73, lat: 54), 1)
        XCTAssertEqual(atlas.faceIndex(lon: 109.75, lat: 35.75), 0)
        XCTAssertNil(atlas.faceIndex(lon: 72.99999, lat: 54))
        XCTAssertNil(atlas.faceIndex(lon: .infinity, lat: 20))
        XCTAssertNil(VectorAtlas.Projection(atlas: atlas, width: 0, height: 100))
        let view = try XCTUnwrap(VectorAtlas.Projection(atlas: atlas, width: 512, height: 288))
        XCTAssertEqual(view.faceIndex(x: view.points[1].x, y: view.points[1].y), 1)
        XCTAssertNil(view.faceIndex(x: 0, y: 0))
    }

    func testMalformedPackages() {
        func check(_ bytes: Data, _ expected: GISPackLoader.ParseError, region: HistoricalRegion = .china) {
            XCTAssertThrowsError(try VectorAtlas(data: bytes, region: region)) {
                XCTAssertEqual($0 as? GISPackLoader.ParseError, expected)
            }
        }
        var damaged = fixture()
        damaged[49] ^= 1
        check(damaged, .checksumMismatch)
        check(Data(damaged.prefix(42)), .truncated)
        check(fixture(), .invalidHeader, region: .huaxia)
        check(fixture([4: .max]), .invalidHeader)
        check(fixture([9: 1_750_000]), .invalidPayload) // duplicated vertex
        check(fixture([15: 3, 16: 2]), .invalidPayload) // clockwise
        check(fixture([16: 4]), .invalidPayload) // invalid vertex
        check(fixture([17: 3]), .invalidPayload) // invalid land code
        check(fixture([19: 2, 20: 1]), .invalidPayload) // repeated directed edge
        check(fixture([13: 5_399_999]), .invalidPayload) // missing area
    }

    func testDisplaySiteHonorsDistanceAndAssignment() throws {
        let atlas = try VectorAtlas(data: fixture(), region: .china)
        let site = try XCTUnwrap(atlas.landSite(lon: 109.75, lat: 35.753) { _, face in
            face.administrativeCode == 310000
        })
        XCTAssertEqual(site.face, 0)
        XCTAssertTrue(site.offsetKM > 0 && site.offsetKM <= 1)
        XCTAssertEqual(atlas.faceIndex(lon: site.lon, lat: site.lat), site.face)
        XCTAssertNil(atlas.landSite(lon: 109.75, lat: 35.753) { _, _ in false })
        XCTAssertNil(atlas.landSite(lon: 109.75, lat: 35.753, maximumKM: 0.01) { _, _ in true })
        XCTAssertNil(atlas.landSite(lon: 109.75, lat: 36, maximumKM: 4) { _, _ in true })
        XCTAssertEqual(atlas.landSite(lon: 110, lat: 35) { _, _ in true }?.offsetKM, 0)
    }
}
