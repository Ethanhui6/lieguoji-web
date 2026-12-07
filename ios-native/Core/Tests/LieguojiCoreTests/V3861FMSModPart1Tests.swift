import XCTest
import Foundation
@testable import LieguojiCore

/// v38.6.1（第四战役 Part 1）FMS 热门 MOD 精华验收测试：
/// 1. 自定义 6 槽兵种模板（预设套用、数值安全夹紧、角色相克、地形/破城修正、确定性权重抽选、JSON 导入导出）；
/// 2. 可编辑行省大区 / 战区编组（互斥涂画、军团绑定、自动分区、人口/IC/兵力/主流文化/连通性统计）；
/// 3. 12 类意识形态外交亲疏对称矩阵、宣战意愿乘数、政体/时代自动推导与显式覆写；
/// 4. 每局隔离的自定义国家精神注册、挂载、12 维聚合与移除。
final class V3861FMSModPart1Tests: XCTestCase {

    private func makeMinimalRun() -> JS {
        let r = JS.object()
        let world = JS.object()
        world.day = JS(10)

        let n0 = JS.object(); n0.id = JS("n0"); n0.name = JS("罗马共和国"); n0.polity = JS("Republic")
        let n1 = JS.object(); n1.id = JS("n1"); n1.name = JS("北境汗国"); n1.polity = JS("Empire")
        world.nations = .array([n0, n1])

        let p0 = JS.object(); p0.id = JS("p0"); p0.controller = JS("n0"); p0.development = JS(4.0); p0.cultureId = JS("roman")
        p0.center = JS.object(); p0.center.x = JS(100); p0.center.y = JS(100); p0.neighbors = .array([JS("p1")])
        let p1 = JS.object(); p1.id = JS("p1"); p1.controller = JS("n0"); p1.development = JS(3.0); p1.cultureId = JS("roman")
        p1.center = JS.object(); p1.center.x = JS(160); p1.center.y = JS(110); p1.neighbors = .array([JS("p0"), JS("p2")])
        let p2 = JS.object(); p2.id = JS("p2"); p2.controller = JS("n1"); p2.development = JS(2.0); p2.cultureId = JS("mongol")
        p2.center = JS.object(); p2.center.x = JS(240); p2.center.y = JS(140); p2.neighbors = .array([JS("p1")])
        world.provinces = .array([p0, p1, p2])

        let sp0 = JS.object(); sp0.provinceId = JS("p0"); sp0.population = JS(80_000)
        let sp1 = JS.object(); sp1.provinceId = JS("p1"); sp1.population = JS(50_000)
        let sp2 = JS.object(); sp2.provinceId = JS("p2"); sp2.population = JS(40_000)
        world.statecraft = JS.object()
        world.statecraft.provinces = .array([sp0, sp1, sp2])

        let a0 = JS.object(); a0.id = JS("a0"); a0.nationId = JS("n0"); a0.provinceId = JS("p0"); a0.troops = JS(12_000); a0.status = JS("idle")
        let a1 = JS.object(); a1.id = JS("a1"); a1.nationId = JS("n1"); a1.provinceId = JS("p2"); a1.troops = JS(8_000); a1.status = JS("idle")
        world.armies = .array([a0, a1])
        r.world = world

        let civ = JS.object(); civ.nations = JS.object()
        let cn0 = JS.object(); cn0.cultureId = JS("roman")
        let cn1 = JS.object(); cn1.cultureId = JS("mongol")
        civ.nations["n0"] = cn0; civ.nations["n1"] = cn1
        r.civilization = civ

        let reg = JS.object(); reg.enabled = JS(true)
        r.regimes = reg
        r.units = JS.object()
        r.life = JS.object(); r.life.currentDate = JS.object(); r.life.currentDate.year = JS(1200)
        return r
    }

    func testCustomSixSlotUnitsPresetsCounterAndJSONRoundTrip() throws {
        let prev = UnitKinds.enabled
        defer { UnitKinds.enabled = prev }
        UnitKinds.enabled = true

        let r = makeMinimalRun()
        XCTAssertEqual(CustomUnitTemplates.builtInPresets.count, 4)

        let scope = CustomUnitTemplates.nationScope("n0")
        XCTAssertTrue(CustomUnitTemplates.applyPreset(r, scope: scope, presetId: "roman_legion"))
        let slots = CustomUnitTemplates.templates(r, scope: scope)
        XCTAssertEqual(slots.count, 6, "罗马军团预设应完整填充 6 个槽位")

        // 越界参数自动安全夹紧
        let extreme = CustomUnitTemplates.SlotTemplate(
            id: "spear_guard", slot: 99, name: "禁卫长矛",
            role: .spear, power: 99.0, speed: 0.01, weight: 999,
            colorHex: "bad", mountainBonus: 5.0, siegeBonus: 5.0
        )
        XCTAssertEqual(extreme.slot, 5)
        XCTAssertEqual(extreme.power, 3.0, accuracy: 1e-6)
        XCTAssertEqual(extreme.speed, 0.5, accuracy: 1e-6)
        XCTAssertEqual(extreme.weight, 100)
        XCTAssertEqual(extreme.colorHex, "#A6342A")

        XCTAssertTrue(CustomUnitTemplates.upsert(r, scope: scope, template: extreme))
        XCTAssertEqual(CustomUnitTemplates.templates(r, scope: scope).count, 6, "覆写第 5 槽后总数仍严格限制为 6 槽")

        // 角色相克：自定义长矛兵（spear）克制骑兵（Cavalry）
        XCTAssertEqual(UnitKinds.counter(r, attacker: "custom:spear_guard", victim: "Cavalry"), 1.4, accuracy: 1e-6)
        XCTAssertGreaterThan(extreme.terrainMultiplier(for: "mountain"), 1.4)
        XCTAssertGreaterThan(extreme.siegeMultiplier(defenseLevel: 7.0), 1.5)

        // 确定性抽选与换装
        let pA = CustomUnitTemplates.pickWeighted(r, nationId: "n0", armyId: "army-42")
        let pB = CustomUnitTemplates.pickWeighted(r, nationId: "n0", armyId: "army-42")
        XCTAssertEqual(pA, pB)
        XCTAssertTrue(CustomUnitTemplates.assignToArmy(r, armyId: "a0", templateId: "spear_guard"))
        XCTAssertEqual(r.units["a0"].optionalString, "custom:spear_guard")

        // JSON 导出/导入往返
        let data = try CustomUnitTemplates.exportJSON(r)
        let r2 = makeMinimalRun()
        let imported = try CustomUnitTemplates.importJSON(r2, data: data)
        XCTAssertEqual(imported, 6)
        XCTAssertEqual(CustomUnitTemplates.templates(r2, scope: scope), CustomUnitTemplates.templates(r, scope: scope))
    }

    func testEditableDistrictsExclusivePaintStatsAndArmyBinding() throws {
        let r = makeMinimalRun()
        let d1 = DistrictTopology.District(id: "latium", name: "拉丁姆大区", colorHex: "#A6342A", provinceIds: ["p0", "p1"], doctrine: .spearhead)
        let d2 = DistrictTopology.District(id: "north", name: "北境战区", colorHex: "#3B6E8C", provinceIds: ["p2"], doctrine: .fortress)
        XCTAssertTrue(DistrictTopology.upsert(r, district: d1))
        XCTAssertTrue(DistrictTopology.upsert(r, district: d2))

        XCTAssertTrue(DistrictTopology.bindArmy(r, armyId: "a0", to: "latium"))
        let stats1 = DistrictTopology.evaluateStats(r, district: try XCTUnwrap(DistrictTopology.get(r, id: "latium")))
        XCTAssertEqual(stats1.provinceCount, 2)
        XCTAssertEqual(stats1.totalPopulation, 130_000)
        XCTAssertEqual(stats1.stationedTroops, 12_000)
        XCTAssertEqual(stats1.assignedArmiesCount, 1)
        XCTAssertEqual(stats1.dominantNationId, "n0")
        XCTAssertEqual(stats1.dominantCulture, "roman")
        XCTAssertTrue(stats1.isContiguous)

        // 互斥涂画：把 p1 改划入 north，自动从 latium 迁出
        XCTAssertTrue(DistrictTopology.paintProvince(r, provinceId: "p1", into: "north"))
        XCTAssertEqual(DistrictTopology.get(r, id: "latium")?.provinceIds, ["p0"])
        XCTAssertEqual(DistrictTopology.get(r, id: "north")?.provinceIds, ["p1", "p2"])

        // 军团改绑自动从旧战区解绑
        XCTAssertTrue(DistrictTopology.bindArmy(r, armyId: "a0", to: "north"))
        XCTAssertEqual(DistrictTopology.get(r, id: "latium")?.assignedArmyIds, [])
        XCTAssertEqual(DistrictTopology.get(r, id: "north")?.assignedArmyIds, ["a0"])

        // 不连通检测（p0 与 p2 不直接相邻）
        let split = DistrictTopology.District(id: "split", name: "飞地大区", provinceIds: ["p0", "p2"])
        XCTAssertFalse(DistrictTopology.evaluateStats(r, district: split).isContiguous)

        // JSON 导出/导入
        let data = try DistrictTopology.exportJSON(r)
        let r2 = makeMinimalRun()
        XCTAssertEqual(try DistrictTopology.importJSON(r2, data: data), 2)
        XCTAssertEqual(DistrictTopology.all(r2), DistrictTopology.all(r))
    }

    func testTwelveIdeologiesSymmetryAndCustomNationalSpiritsIsolation() {
        let prev = UnitKinds.enabled
        defer { UnitKinds.enabled = prev }
        UnitKinds.enabled = true

        XCTAssertEqual(IdeologySystem.Ideology.allCases.count, 12)
        // 对称性校验：所有 12×12 组合 affinity(a, b) == affinity(b, a)
        for a in IdeologySystem.Ideology.allCases {
            for b in IdeologySystem.Ideology.allCases {
                XCTAssertEqual(IdeologySystem.affinity(between: a, and: b), IdeologySystem.affinity(between: b, and: a), accuracy: 1e-9)
            }
        }
        // 死敌与亲和宣战意愿
        XCTAssertGreaterThan(
            IdeologySystem.warWillingnessMultiplier(attacker: .fascism, defender: .socialism),
            IdeologySystem.warWillingnessMultiplier(attacker: .democracy, defender: .federation)
        )

        let r1 = makeMinimalRun()
        let r2 = makeMinimalRun()
        XCTAssertEqual(IdeologySystem.current(r1, nationId: "n0"), .mercantile)
        XCTAssertEqual(IdeologySystem.current(r1, nationId: "n1"), .steppeKhanate)
        IdeologySystem.set(r1, nationId: "n0", ideology: .democracy)
        XCTAssertEqual(IdeologySystem.current(r1, nationId: "n0"), .democracy)
        XCTAssertEqual(IdeologySystem.current(r2, nationId: "n0"), .mercantile, "意识形态覆写不得污染其他世界")

        // 自定义国家精神每局隔离 + 12 维聚合生效
        let customSpirit = NationalSpirits.Spec(
            id: "mod_iron_will",
            name: "钢铁意志",
            badge: "铁",
            category: .military,
            description: "玩家自定精神：强攻与工业拉满",
            attackPct: 18,
            defensePct: 12,
            icMult: 1.25,
            taxMult: 1.15
        )
        NationalSpirits.registerCustomSpec(r1, spec: customSpirit)
        NationalSpirits.grant(r1, nationId: "n0", spiritId: "mod_iron_will", durationDays: 60)

        let agg1 = NationalSpirits.aggregate(r1, nationId: "n0")
        XCTAssertGreaterThanOrEqual(agg1.attackPct, 17.9)
        XCTAssertGreaterThanOrEqual(agg1.defensePct, 11.9)
        XCTAssertGreaterThanOrEqual(agg1.icMult, 1.24)

        // r2 不存在该自定义精神，绝不泄漏
        NationalSpirits.grant(r2, nationId: "n0", spiritId: "mod_iron_will")
        XCTAssertTrue(NationalSpirits.activeEntries(r2, nationId: "n0").isEmpty)
    }
}
