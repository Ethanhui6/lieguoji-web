import XCTest
@testable import LieguojiCore

final class AdminContourAtlasTests: XCTestCase {
    func testRleU16AndU8RoundTrip() {
        var u16 = Data()
        func put16(_ v: UInt16) {
            var le = v.littleEndian
            withUnsafeBytes(of: &le) { u16.append(contentsOf: $0) }
        }
        put16(3); put16(0)
        put16(2); put16(42)
        put16(4); put16(1024)
        let dec16 = AdminContourAtlas.decodeRleU16(u16, offset: 0, length: u16.count, pixelCount: 9)
        XCTAssertEqual(dec16, [0, 0, 0, 42, 42, 1024, 1024, 1024, 1024])

        var u8 = Data()
        func put8Run(_ count: UInt16, _ val: UInt8) {
            var le = count.littleEndian
            withUnsafeBytes(of: &le) { u8.append(contentsOf: $0) }
            u8.append(val)
        }
        put8Run(2, 3)
        put8Run(3, 16)
        put8Run(1, 20)
        let dec8 = AdminContourAtlas.decodeRleU8(u8, offset: 0, length: u8.count, pixelCount: 6)
        XCTAssertEqual(dec8, [3, 3, 16, 16, 16, 20])
    }

    func testBundledLGA1AtlasParsesIfPresent() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let url = root.appendingPathComponent("Resources/HistoricalAtlas/admin_atlas_v1.lga1")
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw XCTSkip("admin_atlas_v1.lga1 not present at \(url.path)")
        }
        XCTAssertTrue(AdminContourAtlas.register(url: url))
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        let dir = try XCTUnwrap(AdminContourAtlas.parseDirectory(data))
        XCTAssertEqual(dir.width, 1600)
        XCTAssertEqual(dir.height, 900)
        for reg in ["huaxia", "china", "europe", "east_asia_japan", "japan_detail", "mediterranean", "world"] {
            let entry = try XCTUnwrap(dir.regions[reg], "missing region \(reg)")
            XCTAssertGreaterThan(entry.adminNameCount, 50)
        }
    }
}
