import XCTest
@testable import LieguojiCore

final class PlaceNameEditingTests: XCTestCase {
    func testManualNamesPreserveDistinctTownsAndProvinceIdentity() throws {
        let run = JS.object()
        run.world = .object()
        run.civilization = .object()
        run.civilization.cities = .object()
        let province = JS.object()
        province.id = JS("p1")
        province.name = JS("云州")
        run.world.provinces = .array([province])
        func settlement(_ id: String, _ pid: String, _ name: String) -> JS {
            let city = JS.object()
            city.id = JS(id)
            city.provinceId = JS(pid)
            city.name = JS(name)
            let civ = JS.object()
            civ.name = .object()
            civ.name.value = JS(name)
            run.civilization.cities[id] = civ
            return city
        }
        let same = settlement("a","p1","云州")
        let other = settlement("b","p1","古镇")
        let outside = settlement("c","p2","云州")
        run.world.cities = .array([same, other, outside])
        let engine = NativeEngine(run: run)
        let initial = engine.placeNames()
        for bad in ["  ", "第一个字第二个字第三个字", "新\n城"] {
            XCTAssertFalse(engine.renameProvince(0, name: bad).ok)
        }
        XCTAssertFalse(engine.renameProvince(99, name: "新城").ok)
        XCTAssertEqual(initial, engine.placeNames())
        XCTAssertTrue(engine.renameProvince(0, name: " 长云州 ").ok)
        XCTAssertEqual(province.id.asString, "p1")
        XCTAssertEqual(run.civilization.cities.a.name.value.asString, "长云州")
        let names = try JSONDecoder().decode([String: [String]].self, from: engine.placeNames())
        XCTAssertEqual(names["cities"], ["长云州", "古镇", "云州"])
        XCTAssertEqual(names["provinces"], ["长云州"])
    }
}
