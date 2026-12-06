import XCTest
import Foundation
@testable import LieguojiCore

/// v38.5.3（Phase 4）吸收并超越原作 FMS v2 生态核心回归验证套件：
/// 1. 9 大战略商品全时代映射 + 硬核缺铁(×0.90)/缺马缺油(×0.88)惩罚 + 实体陆海商队往返与潜艇破交截杀；
/// 2. 完善家族/王朝与军政派系（5 大继承法、跨国联姻继承权宣称、家族迁徙轨线、军政实权与尾大不掉兵变预警）；
/// 3. 国家史册与六类半年国力走势（200 年有界环形）、RLE 疆域连环缩略图、世界政权谱系树一键高亮、自定义史志与元首尊号。
final class V385Phase4EcosystemTests: XCTestCase {

    // MARK: - 1. 9-Category Strategic Goods & Caravan Raiding

    func testStrategicGoodsShortagePenaltiesModernMappingAndCaravanRaiding() {
        XCTAssertEqual(TradeGoodsCatalog.StrategicGood.allCases.count, 9)
        XCTAssertEqual(TradeGoodsCatalog.StrategicGood.iron.displayName(for: .medieval), "铁料")
        XCTAssertEqual(TradeGoodsCatalog.StrategicGood.iron.displayName(for: .ww2), "钢铁")
        XCTAssertEqual(TradeGoodsCatalog.StrategicGood.horses.displayName(for: .medieval), "战马")
        XCTAssertEqual(TradeGoodsCatalog.StrategicGood.horses.displayName(for: .ww2), "燃油")

        // 全 24 种旧版特产均可无损映射至 9 大战略商品
        var covered = Set<TradeGoodsCatalog.StrategicGood>()
        for i in 0..<Trade.profiles.count {
            covered.insert(TradeGoodsCatalog.StrategicGood.fromLegacyTradeIndex(i))
        }
        XCTAssertEqual(covered.count, 9)

        // 缺铁 + 缺燃油 → 严格触发战斗 ×0.90、机动 ×0.88、海空机动 ×0.85
        let starved = TradeGoodsCatalog.evaluateSupply(
            produced: [.grain: 2],
            imported: [:],
            provinceCount: 10,
            polity: "Empire",
            era: .ww2
        )
        XCTAssertEqual(starved.combatMultiplier, 0.90, accuracy: 1e-6)
        XCTAssertEqual(starved.mobilityMultiplier, 0.88, accuracy: 1e-6)
        XCTAssertEqual(starved.navalAirMobility, 0.85, accuracy: 1e-6)
        XCTAssertTrue(starved.shortages.contains(.iron))
        XCTAssertTrue(starved.shortages.contains(.horses))

        // 共和政体 + 民生四项齐备 + 珍货盈余 → +18% 人口上限与高商贸岁入加成
        let richRepublic = TradeGoodsCatalog.evaluateSupply(
            produced: [.iron: 2, .horses: 2, .timber: 2, .grain: 3, .livestock: 2, .fish: 2, .salt: 2, .precious: 2, .silkSpice: 2],
            imported: [:],
            provinceCount: 8,
            polity: "Republic",
            era: .gunpowder
        )
        XCTAssertEqual(richRepublic.populationCapBonus, 0.18, accuracy: 1e-6)
        XCTAssertGreaterThan(richRepublic.tradeIncomeMultiplier, 1.45)

        // 实体海上商船遭敌潜艇破交截杀
        var caravans = [
            TradeGoodsCatalog.CaravanUnit(
                id: "convoy-1", agreementId: "ag-1", ownerNationId: "uk", partnerNationId: "us",
                isSea: true, cargo: .silkSpice, returnCargo: .horses, cargoValue: 100,
                speedPerDay: 0.25, waypoints: [0, 0, 100, 0], escorted: false
            )
        ]
        let uBoat = TradeGoodsCatalog.RaiderUnit(nationId: "de", x: 25, y: 0, radius: 12, isSubmarineOrFleet: true)
        let rep = TradeGoodsCatalog.stepCaravans(&caravans, dtDays: 1.0, raiders: [uBoat]) { a, b in
            (a == "de" && b == "uk") || (a == "uk" && b == "de")
        }
        XCTAssertEqual(rep.interceptedIds, ["convoy-1"], "无护航商船经过敌潜艇伏击区必须被真实截杀")
        XCTAssertGreaterThan(rep.prizeGoldByRaider["de"] ?? 0, 40)
        XCTAssertTrue(caravans[0].intercepted)
        XCTAssertEqual(rep.lostGoodsByNation["us"]?[.silkSpice], 1)

        // 和平期正常抵达结算关税并折返
        var peaceful = [
            TradeGoodsCatalog.CaravanUnit(
                id: "silk-1", agreementId: "ag-2", ownerNationId: "tang", partnerNationId: "persia",
                isSea: false, cargo: .silkSpice, returnCargo: .horses, cargoValue: 80,
                speedPerDay: 0.60, waypoints: [0, 0, 100, 0]
            )
        ]
        _ = TradeGoodsCatalog.stepCaravans(&peaceful, dtDays: 1.0) { _, _ in false }
        let arrive = TradeGoodsCatalog.stepCaravans(&peaceful, dtDays: 1.0) { _, _ in false }
        XCTAssertEqual(peaceful[0].direction, -1)
        XCTAssertEqual((arrive.deliveredGoldByNation["tang"] ?? 0) + (arrive.deliveredGoldByNation["persia"] ?? 0), 80, accuracy: 1e-4)
    }

    // MARK: - 2. Dynasty Lineage, Succession Laws, Claims, Migration Trail & Coup Risk

    func testDynastySuccessionLawsClaimsMigrationAndCoupRisk() {
        let members: [DynastyLineageEngine.LineageMember] = [
            .init(id: 1, familyId: 10, name: "老王", gender: 0, generation: 1, birthYear: 1860),
            .init(id: 2, familyId: 10, name: "长公主", gender: 1, generation: 2, fatherId: 1, isLegitimate: true, birthYear: 1885, military: 60, administrative: 88, diplomatic: 90, charisma: 85),
            .init(id: 3, familyId: 10, name: "嫡长子", gender: 0, generation: 2, fatherId: 1, isLegitimate: true, birthYear: 1888, military: 55, administrative: 52, diplomatic: 50, charisma: 54),
            .init(id: 4, familyId: 10, name: "王弟", gender: 0, generation: 1, birthYear: 1865, military: 70, administrative: 60, diplomatic: 58, charisma: 62),
            .init(id: 5, familyId: 20, name: "权臣甲", gender: 0, generation: 1, birthYear: 1875, military: 92, officeRole: "general"),
            .init(id: 6, familyId: 20, name: "权臣乙", gender: 0, generation: 1, birthYear: 1878, military: 85, officeRole: "admiral"),
            .init(id: 7, familyId: 20, name: "权臣丙", gender: 0, generation: 1, birthYear: 1880, administrative: 88, officeRole: "chancellor"),
        ]
        let house10 = members.filter { $0.familyId == 10 }
        XCTAssertEqual(DynastyLineageEngine.selectHeir(currentRulerId: 1, members: house10, law: .agnaticPrimogeniture)?.id, 3)
        XCTAssertEqual(DynastyLineageEngine.selectHeir(currentRulerId: 1, members: house10, law: .cognaticPrimogeniture)?.id, 2)
        XCTAssertEqual(DynastyLineageEngine.selectHeir(currentRulerId: 1, members: house10, law: .seniority)?.id, 4)
        XCTAssertEqual(DynastyLineageEngine.selectHeir(currentRulerId: 1, members: house10, law: .meritFaction)?.id, 2)

        // 跨国联姻宣称
        let weakClaim = DynastyLineageEngine.createMarriageClaim(
            fromFamilyId: 10, fromNationId: "fr", targetNationId: "es", targetNationName: "西班牙",
            currentYear: 1700, isDirectRoyalHeir: false
        )
        XCTAssertFalse(weakClaim.canPressWar(currentYear: 1701, targetInRegencyOrCrisis: false))
        XCTAssertTrue(weakClaim.canPressWar(currentYear: 1701, targetInRegencyOrCrisis: true))
        XCTAssertFalse(weakClaim.canPressWar(currentYear: 1750, targetInRegencyOrCrisis: true), "过期宣称不可发动战争")

        // 家族迁徙轨线去重与上限保护
        var trail = [DynastyLineageEngine.MigrationStop]()
        let origin = DynastyLineageEngine.MigrationStop(year: 960, provinceId: "p-kaifeng", placeName: "开封", nationName: "北宋", x: 500, y: 400, kind: .origin, note: "陈桥兵变建国")
        DynastyLineageEngine.appendMigrationStop(&trail, stop: origin)
        DynastyLineageEngine.appendMigrationStop(&trail, stop: origin) // 连续同地去重
        DynastyLineageEngine.appendMigrationStop(&trail, stop: .init(year: 1127, provinceId: "p-hangzhou", placeName: "临安", nationName: "南宋", x: 540, y: 480, kind: .relocation, note: "衣冠南渡"))
        XCTAssertEqual(trail.count, 2)

        // 权臣家族掌控 2 军职 + 1 宰辅且忠诚 < 25 → 触发兵变迫近预警
        let power = DynastyLineageEngine.evaluatePowerBalance(members: members, loyaltyByFamily: [10: 90, 20: 18], rulingFamilyId: 10)
        let fam20 = power.first(where: { $0.familyId == 20 })
        XCTAssertEqual(fam20?.coupRisk, .mutinyImminent)
    }

    // MARK: - 3. Six Semi-Annual Charts, RLE Strip, World Genealogy Tree & Custom Lore

    func testChronicleSeriesRLEStripGenealogyHighlightAndCustomLore() {
        var book = HistoricalChronicleAtlas.NationSeriesBook()
        // 超过 400 次（200 年）半年采样时自动裁剪，防止百年长局内存膨胀
        for i in 0..<420 {
            let day = i * 180
            _ = book.recordIfDue(day: day, year: 1800 + i / 2, month: (i % 2 == 0) ? 1 : 7, snapshots: [
                (nationId: "n-0", provinces: 20 + (i % 5), population: 1_000_000 + i * 1000, troops: 50_000, treasury: 12000, ic: 85, seaAir: 42)
            ])
        }
        XCTAssertEqual(book.byNation["n-0"]?.count, HistoricalChronicleAtlas.maxSamplesPerNation)
        XCTAssertEqual(HistoricalChronicleAtlas.StatDimension.allCases.count, 6)

        // RLE 疆域连环缩略图无损往返
        let owners = [0, 0, 0, 1, 1, 2, 2, 2, 2, 0]
        let strip = HistoricalChronicleAtlas.TerritoryStrip.encode(day: 360, year: 1940, caption: "法国战役后", owners: owners)
        XCTAssertEqual(strip.rlePairs.count, 8) // 4 runs * 2
        XCTAssertEqual(strip.decodeOwners(), owners)

        // 世界政权谱系树：点选中间节点，高亮全部祖先 + 全部后裔分支，不误亮无关国家
        var tree = HistoricalChronicleAtlas.WorldGenealogyTree()
        tree.register(.init(id: "han", name: "大汉", colorHex: "#A83226", foundedYear: -202))
        tree.register(.init(id: "shu", name: "蜀汉", colorHex: "#3F5549", parentId: "han", originKind: .restoration, foundedYear: 221))
        tree.register(.init(id: "wei", name: "曹魏", colorHex: "#2F5078", parentId: "han", originKind: .secession, foundedYear: 220))
        tree.register(.init(id: "jin", name: "西晋", colorHex: "#755B2E", parentId: "wei", originKind: .civilWar, foundedYear: 266))
        tree.register(.init(id: "rome", name: "罗马", colorHex: "#8C2D2D", foundedYear: -27))

        let weiBranch = tree.highlightLineage(of: "wei")
        XCTAssertEqual(weiBranch, Set(["han", "wei", "jin"]))
        XCTAssertFalse(weiBranch.contains("rome"))

        // 自定义史志与元首尊号
        var lore = HistoricalChronicleAtlas.CustomLoreStore()
        lore.setDescription(kind: .nation, id: "han", text: "  犯强汉者，虽远必诛。  ")
        XCTAssertEqual(lore.description(kind: .nation, id: "han"), "犯强汉者，虽远必诛。")
        lore.setRulerTitle(cultureId: "turkic", polityId: "Empire", title: "天可汗")
        XCTAssertEqual(lore.rulerTitle(cultureId: "turkic", polityId: "Empire", fallback: "皇帝"), "天可汗")
        XCTAssertEqual(lore.rulerTitle(cultureId: "french", polityId: "Republic", fallback: "大总统"), "大总统")
    }
}
