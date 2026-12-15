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

    func testPlayfieldCoversNewLandAndLeavesOriginalFrameIntact() throws {
        let doc = try NativeCreationTests.inputs().document
        let sites: [(String, Double, Double)] = [
            ("sengoku_1560", 142.35, 43.77), ("ww2_europe_1939", -19.0, 64.8),
            ("pacific_1941", -155.5, 19.6), ("modern_2025", 0, -80)
        ]
        for (id, lon, lat) in sites {
            let sc = try XCTUnwrap(HistoricalScenarios.scenario(id: id))
            let frame = try XCTUnwrap(RegionalPlayfield.prepare(sc, document: doc, atlas: atlas))
            func point() -> (x: Double, y: Double) {
                HistoricalBasemaps.project(lon: lon, lat: lat, region: sc.region, width: doc.width, height: doc.height)
            }
            let old = point()
            try frame.withMap {
                XCTAssertTrue(HistoricalBasemaps.isBlockedTheaterSea(region: sc.region, x: 0, y: 0,
                                                                    width: doc.width, height: doc.height))
                let p = point()
                let preview = try XCTUnwrap(frame.projection.point(lon: lon, lat: lat, width: doc.width, height: doc.height))
                XCTAssertEqual(p.x, preview.x, accuracy: 1e-7)
                XCTAssertEqual(p.y, preview.y, accuracy: 1e-7)
                let recovered = HistoricalBasemaps.unproject(x: p.x, y: p.y, region: sc.region, width: doc.width, height: doc.height)
                XCTAssertEqual(recovered.lon, lon, accuracy: 1e-5)
                XCTAssertEqual(recovered.lat, lat, accuracy: 1e-5)
                let pitch = sqrt(doc.width * doc.height / Double(doc.points.count))
                let nearby = doc.points.indices.filter { i in
                    let q = doc.points[i]
                    return frame.heights[i] >= 20 && hypot(q.0 - p.x, q.1 - p.y) < pitch * 1.7
                }
                XCTAssertFalse(nearby.isEmpty, id)
                XCTAssertEqual(sc.regionalHeights(document: doc), frame.heights)
            }
            XCTAssertEqual(old.x, point().x)
            XCTAssertEqual(old.y, point().y)
        }
    }

    func testProjectedHillshadePreservesSeaAndOwnership() throws {
        // A mountain and a lowland in each of the three source rasters.
        let sites: [(HistoricalRegion, Double, Double, Double, Double)] = [
            (.japanDetail, 138.73, 35.36, 139.75, 35.70),
            (.europe, 6.87, 45.83, 2.34, 48.86),
            (.world, 86.92, 27.98, 77.21, 28.63)
        ]
        for (region, x, y, lowX, lowY) in sites {
            let projection = try XCTUnwrap(RegionalProjection(region: region))
            var image = PixelMapAtlas(width: 1536, height: 864)
            func index(_ lon: Double, _ lat: Double) throws -> Int {
                let p = try XCTUnwrap(projection.point(lon: lon, lat: lat, width: 1536, height: 864))
                return Int(p.y) * image.width + Int(p.x)
            }
            let mountain = try index(x, y), plain = try index(lowX, lowY)
            for i in [mountain, plain] {
                image.elevations[i] = 25
                image.provinceIds[i] = 12
            }
            let original = image
            image.refineRegionalRelief(region: region, atlas: nil)
            XCTAssertEqual(original.elevations, image.elevations)
            image.refineRegionalRelief(region: region, atlas: atlas)
            XCTAssertGreaterThan(Int(image.elevations[mountain]), Int(image.elevations[plain]) + 12, region.rawValue)
            XCTAssertEqual(image.elevations[mountain + 1], original.elevations[mountain + 1])
            XCTAssertEqual(image.provinceIds, original.provinceIds)
            XCTAssertEqual(image.biomes, original.biomes)
            XCTAssertEqual(image.riverFlow, original.riverFlow)
        }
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
