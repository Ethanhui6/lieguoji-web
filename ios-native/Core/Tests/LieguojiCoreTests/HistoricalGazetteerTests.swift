import Foundation
import XCTest
@testable import LieguojiCore

final class HistoricalGazetteerTests: XCTestCase {
    private static let atlas = NativeCreationTests.resources.appendingPathComponent("HistoricalAtlas")
    private static let index = HistoricalGazetteer.load(atlas: atlas)

    func testDistinctOfficialSourceFeaturesAndCoordinates() throws {
        let db = try XCTUnwrap(Self.index)
        XCTAssertGreaterThanOrEqual(db.places.count, 12_000)
        XCTAssertEqual(Set(db.places.map(\.id)).count, db.places.count)
        XCTAssertEqual(Set(db.places.map { SIMD2($0.lon, $0.lat) }).count, db.places.count)
        XCTAssertEqual(Set(db.places.map(\.kind)), Set(HistoricalGazetteer.Kind.allCases))
        XCTAssertTrue(db.places.allSatisfy { !$0.name.isEmpty && !$0.aliases.contains($0.name) })
        XCTAssertFalse(db.places.contains { $0.id == "ne:1159104605" }) // Null Island placeholder.
        for name in ["青藏高原", "秦岭", "阿尔卑斯山", "鄱阳湖", "贝加尔湖", "濑户内海", "台湾海峡", "马六甲海峡"] {
            let p = try XCTUnwrap(db.search(name).first)
            XCTAssertEqual(p.name, name)
            let paths = db.paths(for: p)
            XCTAssertFalse(paths.isEmpty, name)
            XCTAssertTrue(paths.allSatisfy { $0.first == $0.last })
        }
    }

    func testHistoricalAliasesDoNotTransferAcrossCountries() throws {
        let db = try XCTUnwrap(Self.index)
        let japan = try XCTUnwrap(db.search(" 江户 ").first)
        XCTAssertEqual(japan.id, db.search("东京").first?.id)
        XCTAssertEqual(japan.name(in: 1560), "江户")
        XCTAssertEqual(japan.name(in: 1931), "东京")
        XCTAssertEqual(japan.countryCode, "JP")
        let xian = try XCTUnwrap(db.search("长安").first)
        XCTAssertEqual(xian.id, db.search("XI'AN").first?.id)
        XCTAssertEqual(xian.modernRegion, "陕西省")
        XCTAssertEqual(xian.name(in: 618), "长安")
        XCTAssertEqual(db.search("北平").first?.name(in: 1931), "北平")
        XCTAssertEqual(db.search("克里斯蒂安尼亚").first?.name(in: 1939), "奥斯陆")
        XCTAssertEqual(db.search("符拉迪沃斯托克").first?.name, "海参崴")
        let london = db.search("伦敦").filter { $0.name == "伦敦" }
        XCTAssertEqual(Set(london.map(\.countryCode)), ["GB", "CA", "US"])
        XCTAssertEqual(london.filter { $0.aliases.contains("伦迪尼姆") }.map(\.countryCode), ["GB"])
        XCTAssertEqual(london.filter { $0.name(in: 100) == "伦敦" }.count, 2)
    }

    func testDistancesFollowNamedGeometryInsteadOfLabelCenters() throws {
        let db = try XCTUnwrap(Self.index)
        for (name, lon, lat) in [("长江", 114.29, 30.55), ("黄河", 113.60, 34.92),
                                 ("莱茵河", 7.59, 47.55), ("多瑙河", 16.40, 48.20)] {
            let hits = db.nearby(lon: lon, lat: lat, withinKm: 15, kinds: [.river])
            let site = try XCTUnwrap(hits.first { $0.place.name == name }, name)
            XCTAssertEqual(hits.filter { $0.place.name == name }.count, 1)
            XCTAssertGreaterThan(db.paths(for: site.place).count, 1)
        }
        for (name, lon, lat) in [("台湾海峡", 119.3, 24.2), ("马六甲海峡", 99.50, 4.80)] {
            let hit = try XCTUnwrap(db.nearby(lon: lon, lat: lat, withinKm: 0, kinds: [.strait]).first)
            XCTAssertEqual(hit.place.name, name)
            XCTAssertEqual(hit.distanceKm, 0)
        }
        XCTAssertEqual(db.nearby(lon: 139.75, lat: 35.69, withinKm: 10, kinds: [.port]).first?.place.name, "东京港")
        let pacific = db.nearby(lon: -181.56, lat: -18.13, withinKm: 2, kinds: [.city])
        XCTAssertEqual(pacific.first?.place.name, "苏瓦")
        XCTAssertEqual(pacific.map(\.place.id), db.nearby(lon: 178.44, lat: -18.13, withinKm: 2, kinds: [.city]).map(\.place.id))
    }

    func testPassChronologyIsSeparateFromTerrain() throws {
        let db = try XCTUnwrap(Self.index)
        let passes = db.places.filter { $0.kind == .pass }
        XCTAssertGreaterThanOrEqual(passes.count, 35)
        let hakone = try XCTUnwrap(db.search("箱根关所").first)
        let ridge = try XCTUnwrap(db.search("箱根峠").first)
        XCTAssertEqual(hakone.id, "wd:Q11603393")
        XCTAssertEqual(ridge.id, "wd:Q11284656")
        XCTAssertNotEqual(hakone.id, ridge.id)
        XCTAssertTrue(ridge.isRelevant(in: 1560))
        XCTAssertTrue(ridge.isRelevant(in: nil))
        XCTAssertFalse(hakone.isRelevant(in: nil))
        XCTAssertFalse(hakone.isRelevant(in: 1560))
        XCTAssertTrue(hakone.isRelevant(in: 1619))
        XCTAssertTrue(hakone.isRelevant(in: 1869))
        XCTAssertFalse(hakone.isRelevant(in: 1870))
        let around = db.nearby(lon: 139.02, lat: 35.19, withinKm: 5, kinds: [.pass])
        XCTAssertEqual(around.filter { $0.place.isRelevant(in: 1560) }.map(\.place.id), [ridge.id])
        XCTAssertEqual(Set(around.filter { $0.place.isRelevant(in: 1756) }.map(\.place.id)), [ridge.id, hakone.id])
        let ancient = try XCTUnwrap(db.search("不破关").first)
        XCTAssertTrue(ancient.isRelevant(in: 740))
        XCTAssertFalse(ancient.isRelevant(in: 1560))
        let ming = try XCTUnwrap(db.search("山海关").first)
        XCTAssertFalse(ming.isRelevant(in: 1363))
        XCTAssertTrue(ming.isRelevant(in: 1644))
        let europe = db.nearby(lon: 11.51, lat: 47.00, withinKm: 2, kinds: [.pass])
        XCTAssertEqual(europe.first?.place.name, "布伦纳山口")
        XCTAssertTrue(europe.first?.place.isRelevant(in: 1812) == true)
    }

    func testUnavailableCorruptAndOutOfRangeInputs() throws {
        let db = try XCTUnwrap(Self.index)
        XCTAssertNil(HistoricalGazetteer.load(atlas: nil))
        XCTAssertNil(HistoricalGazetteer(data: Data([76, 71, 80, 49])))
        var file = try Data(contentsOf: Self.atlas.appendingPathComponent("Gazetteer/places.lgp"))
        file[21] ^= 1
        XCTAssertNil(HistoricalGazetteer(data: file))
        XCTAssertTrue(db.search(" \n ").isEmpty)
        XCTAssertTrue(db.search("州", limit: -1).isEmpty)
        XCTAssertEqual(db.search("州", limit: 3).count, 3)
        XCTAssertTrue(db.nearby(lon: .infinity, lat: 0).isEmpty)
        XCTAssertTrue(db.nearby(lon: 0, lat: .nan).isEmpty)
        XCTAssertTrue(db.nearby(lon: 0, lat: 0, withinKm: -1).isEmpty)
        XCTAssertTrue(db.nearby(lon: 0, lat: 180).isEmpty)
    }
}
