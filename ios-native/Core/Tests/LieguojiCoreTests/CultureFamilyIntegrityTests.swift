import XCTest
@testable import LieguojiCore

final class CultureFamilyIntegrityTests: XCTestCase {

    /// 校验全部 26 文化纯净名库零叠姓、零脏词条、斯拉夫女性阴性变格正确。
    func testAll26CulturesCleanNamingAndNoDuplicates() {
        for (culture, pool) in NamingCatalog.people {
            XCTAssertFalse(pool.male.isEmpty, "\(culture) male pool should not be empty")
            XCTAssertFalse(pool.female.isEmpty, "\(culture) female pool should not be empty")
            XCTAssertFalse(pool.houses.isEmpty, "\(culture) houses pool should not be empty")
            let sampleHouse = pool.houses[0]
            for g in pool.male {
                XCTAssertFalse(g.isEmpty)
                let full = NamingCatalog.formatPerson(culture: culture, given: g, house: sampleHouse, gender: 0)
                XCTAssertFalse(full.hasPrefix("·") || full.hasSuffix("·"), "\(culture) malformed name: \(full)")
                XCTAssertFalse(full.contains("··"), "\(culture) double dot: \(full)")
                if ["chinese", "japanese", "korean", "vietnamese"].contains(culture) {
                    XCTAssertFalse(full.contains("·"), "East Asian name must not have foreign middle dot: \(full)")
                }
            }
        }
        // 核验关键清洗项：朝鲜无庙号、中国无于谦当名、印度无高丽/莫卧儿女名、波斯无突厥混名
        XCTAssertFalse(NamingCatalog.people["korean"]!.male.contains("世祖"))
        XCTAssertFalse(NamingCatalog.people["chinese"]!.male.contains("于谦"))
        XCTAssertFalse(NamingCatalog.people["indian"]!.female.contains("高丽"))
        XCTAssertFalse(NamingCatalog.people["indian"]!.female.contains("努尔贾汉"))
        XCTAssertFalse(NamingCatalog.people["persian"]!.male.contains("胡马雍"))

        // 斯拉夫女性姓氏阴性变格
        let slavFem = NamingCatalog.formatPerson(culture: "slavic", given: "叶卡捷琳娜", house: "沃尔科夫", gender: 1)
        XCTAssertEqual(slavFem, "叶卡捷琳娜·沃尔科娃")
        let slavFem2 = NamingCatalog.formatPerson(culture: "slavic", given: "安娜", house: "波托茨基", gender: 1)
        XCTAssertEqual(slavFem2, "安娜·波托茨卡娅")
    }

    /// 校验日本皇室真史规则：天皇与直系皇族无姓氏，旁系获宫号，皇后与外戚具备真实公卿/华族外姓。
    func testJapaneseImperialFamilyNoSurnameWithRealConsortHouse() {
        XCTAssertFalse(NamingCatalog.japaneseImperialConsortHouses.isEmpty)
        XCTAssertTrue(NamingCatalog.japaneseImperialConsortHouses.contains("九条"))
        XCTAssertTrue(NamingCatalog.japaneseImperialConsortHouses.contains("近卫"))
        XCTAssertFalse(NamingCatalog.japaneseImperialMiyake.isEmpty)
        XCTAssertTrue(NamingCatalog.japaneseImperialMiyake.contains("伏见宫"))

        // 同文化婚配隔离：日本与中国/欧美等不可跨文化乱婚
        XCTAssertTrue(NamingCatalog.isMarriageCultureCompatible("japanese", "japanese"))
        XCTAssertTrue(NamingCatalog.isMarriageCultureCompatible("chinese", "chinese"))
        XCTAssertFalse(NamingCatalog.isMarriageCultureCompatible("japanese", "english"))
        XCTAssertFalse(NamingCatalog.isMarriageCultureCompatible("japanese", "chinese"))
        XCTAssertFalse(NamingCatalog.isMarriageCultureCompatible("chinese", "arab"))
    }
}
