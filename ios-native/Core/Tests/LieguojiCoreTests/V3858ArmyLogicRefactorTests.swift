import XCTest
import Foundation
@testable import LieguojiCore

/// v38.5.8 军队逻辑全面重构验收测试：
/// 1. 战场宽度（Combat Width）窄正面预备队轮换机制；
/// 2. 炮兵破城加成与骑兵强冲高级要塞惩罚；
/// 3. 四阶段真实断供合围战力衰退与补给阶段演进；
/// 4. 现代真伞兵 60% 制空权与运输机航程门槛校验。
final class V3858ArmyLogicRefactorTests: XCTestCase {
    private static var cachedInputs: CreationMap.Inputs?

    private func loadInputsAndAtlas() throws -> CreationMap.Inputs {
        if let cached = Self.cachedInputs { return cached }
        let inp = try NativeCreationTests.inputs()
        let atlasDir = NativeCreationTests.resources.appendingPathComponent("HistoricalAtlas")
        HistoricalBasemaps.registerDefaultAtlasDirectory(atlasDir)
        HistoricalBasemaps.loadAtlasDirectory(atlasDir)
        Self.cachedInputs = inp
        return inp
    }

    private func cleanup() {
        Session.uninstall()
        UnitKinds.enabled = false
        DeclarationEngine.temper = nil
        DeclarationEngine.pact = nil
        DeclarationEngine.stance = nil
        ArmyAutonomy.temper = nil
    }

    func testCombatWidthStackingAndSiegeBreakerMechanics() {
        let plainW = CombatWidth.maxDeployedTroops(terrain: "plain", defenseLevel: 1.0, riverCrossing: false)
        let mountainW = CombatWidth.maxDeployedTroops(terrain: "mountain", defenseLevel: 1.0, riverCrossing: false)
        let maginotW = CombatWidth.maxDeployedTroops(terrain: "plain", defenseLevel: 9.0, riverCrossing: true)

        XCTAssertGreaterThan(plainW, mountainW, "山地战场宽度应严格窄于平原")
        XCTAssertLessThan(maginotW, plainW * 0.55, "渡河进攻 Lv.9 超级要塞的战场宽度必须显著收缩")

        // 宽度内 100% 效率，超宽 3 倍堆叠按预备队递减
        XCTAssertEqual(CombatWidth.stackingEfficiency(totalSideTroops: 30_000, maxWidth: 38_000), 1.0, accuracy: 1e-6)
        let overcrowded = CombatWidth.stackingEfficiency(totalSideTroops: 150_000, maxWidth: 38_000)
        XCTAssertLessThan(overcrowded, 0.58)
        XCTAssertGreaterThanOrEqual(overcrowded, 0.42)

        // 破城与克制
        XCTAssertGreaterThan(CombatWidth.siegeBreakerBonus(unitKey: "HeavyArtillery", defenseLevel: 7.0), 1.25)
        XCTAssertGreaterThan(CombatWidth.siegeBreakerBonus(unitKey: "RocketArtillery", defenseLevel: 8.0), 1.28)
        XCTAssertLessThan(CombatWidth.siegeBreakerBonus(unitKey: "Cavalry", defenseLevel: 7.0), 0.90)

        // 四阶段合围衰退单调递减
        let p0 = CombatWidth.encirclementCombatPenalty(days: 0)
        let p1 = CombatWidth.encirclementCombatPenalty(days: 2)
        let p2 = CombatWidth.encirclementCombatPenalty(days: 6)
        let p3 = CombatWidth.encirclementCombatPenalty(days: 10)
        let p4 = CombatWidth.encirclementCombatPenalty(days: 15)
        XCTAssertEqual(p0, 1.0)
        XCTAssertGreaterThan(p0, p1)
        XCTAssertGreaterThan(p1, p2)
        XCTAssertGreaterThan(p2, p3)
        XCTAssertGreaterThan(p3, p4)
    }

    func testOnlyColumnsFightingTheSameOpponentShareWidth() throws {
        let here = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let resources = here.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources")
        func read(_ path: String) throws -> Data { try Data(contentsOf: resources.appendingPathComponent(path)) }
        try NativeEngine.loadCatalogs(traits: read("Catalog/traits.json"), nobleCultures: read("Catalog/noble-cultures.json"),
                                      cultures: read("World/cultures.json"))
        let saved = UnitKinds.enabled, temper = DeclarationEngine.temper, pact = DeclarationEngine.pact
        let stance = DeclarationEngine.stance, autonomy = ArmyAutonomy.temper
        defer {
            Session.uninstall()
            UnitKinds.enabled = saved
            DeclarationEngine.temper = temper
            DeclarationEngine.pact = pact
            DeclarationEngine.stance = stance
            ArmyAutonomy.temper = autonomy
        }
        let engine = try NativeEngine(world: Data(contentsOf: here.appendingPathComponent("Golden/bridge-world.json")))
        engine.enableAppRules()
        let r = engine.run
        var g = try XCTUnwrap(Armies.bridge?.graph)
        var map = WorldMapTests.map
        map.elevation = [Int16](repeating: 50, count: map.cellCount)
        let tri: [Float] = [99.5,99, 100.5,99, 100,101]
        let water = LakeBarrier(map, rivers: tri + tri)
        g.installLakes(water, scale: 1, source: water.encoded)
        let b = ForceBridge(graph: g)
        Armies.bridge = b
        let p = r.world.provinces[0], cell = try XCTUnwrap(g.targetCell(province: 0))
        let lead = try XCTUnwrap(r.world.armies.asArray.first { $0.nationId.asString == p.controller.asString })
        let enemy = try XCTUnwrap(r.world.armies.asArray.first { $0.nationId.asString != lead.nationId.asString })
        let reserve = lead.clone(), second = enemy.clone()
        reserve.id = JS("reserve"); second.id = JS("other-battle")
        let war = JS.object()
        war.a = lead.nationId.clone(); war.b = enemy.nationId.clone(); war.status = JS("war")
        r.world.statecraft.relations = .array([war])
        r.scale = JS(1)
        r.navy.fleets = .array()
        r.occupation.sieges = .array()
        r.terrainContext.provinces[p.id.asString].mountain = JS(true)
        r.upperCombat.provinces[p.id.asString].storedDefense = JS(1)
        p.hasRiver = JS(false); p.riverBonus = JS(0)
        let attacker = Daily.key("army", lead.id.asString), victim = Daily.key("army", enemy.id.asString)
        func place(_ a: JS, _ x: Double, _ troops: Int) {
            let rec = JS.object()
            rec.version = JS(1); rec.armyId = a.id.clone()
            b.write(.stationed(at: TravelPoint(x: x, y: 100), cell: cell), to: rec)
            r.armyPositions.records[a.id.asString] = rec
            a.status = JS("idle"); a.troops = JS(troops); a.morale = JS(100)
        }
        place(lead, 97, 20000); place(enemy, 99, 100000); place(second, 121, 100000)
        func shot(at x: Double? = nil, withdrawing: Bool = false, repeatPair: Bool = false) -> Double {
            var units = [lead,enemy,second]
            if let x {
                place(reserve, x, 80000)
                if withdrawing { reserve.status = JS("retreating") }
                units.append(reserve)
            }
            r.world.armies = .array(units)
            let run = r.clone()
            let actual = ContactMotion(graph: g).contacts(b.forces(run), [], b.rules(run)).contacts
            XCTAssertEqual(actual.count, x == 120 || (x == 98 && !withdrawing) ? 2 : 1)
            let reversed = actual.reversed().map {
                ForceContact(a: $0.b, b: $0.a, cellA: $0.cellB, cellB: $0.cellA,
                             pointA: $0.pointB, pointB: $0.pointA, area: $0.area)
            }
            run.forceContacts.pairs = .array((repeatPair ? reversed + actual : actual).map(ForceBridge.json))
            run.forceDamage.carry[victim] = JS(0)
            let out = RunWindow.volley(run, due: [attacker])
            XCTAssertEqual(out.hits, 1)
            return Double(out.losses) + run.forceDamage.carry[victim].asNumber
        }
        let base = shot()
        XCTAssertGreaterThan(base, 0)
        XCTAssertEqual(shot(at: 115), base) // Same province, no contact.
        XCTAssertEqual(shot(at: 101), base) // Within reach, but across the lake.
        XCTAssertEqual(shot(at: 98, withdrawing: true), base)
        XCTAssertEqual(shot(at: 120), base) // A separate fight in the same province.
        let deployed = shot(at: 98)
        XCTAssertEqual(deployed / base, CombatWidth.stackingEfficiency(totalSideTroops: 100000, maxWidth: 38000), accuracy: 1e-8)
        XCTAssertEqual(shot(at: 98, repeatPair: true), deployed)
    }

    func testLiveAirborneDropRequires60PercentAirSuperiority() throws {
        defer { cleanup() }
        let sc = try XCTUnwrap(HistoricalScenarios.scenario(id: "ww2_europe_1939"))
        let inputs = try loadInputsAndAtlas()
        var opt = NativeCreation.Options(
            seed: "v3858-airborne-gate",
            template: "continents",
            count: sc.nations.count,
            cityCount: sc.provinceCount,
            relations: "historical",
            naming: "historical-names",
            cultures: []
        )
        opt.historicalScenario = sc
        opt.historicalRoute = "historical"
        opt.eventControl = "historical"
        let built = try NativeCreation.generate(opt, inputs: inputs, worldId: "v3858-ww2", runId: "run-v3858-ww2")
        let engine = try NativeEngine(world: Data(built.json.utf8))
        engine.enableAppRules()
        engine.advance(days: 4)

        let r = engine.run
        let gerId = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "germany"))
        let polId = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "poland"))
        let targetPid = try XCTUnwrap(r.world.provinces.asArray.first(where: { $0.fieldString("controller") == polId })?.fieldString("id"))

        // 1. 清空己方机场时必拒（缺少运输机/制空权）
        r.regimes.airBases = .object()
        let deniedNoAir = AirForceKernel.validateLiveAirborneDrop(r, nationId: gerId, targetProvinceId: targetPid)
        XCTAssertFalse(deniedNoAir.allowed)

        // 2. 放置 1 座己方高制空机场（>= 12 架）覆盖目标州，无敌方拦截 -> 允许空降
        let base = JS.object()
        base.nationId = JS(gerId)
        base.aircraft = JS(48)
        base.range = JS(9999.0)
        base.radar = JS(2)
        base.superiority = JS(0.85)
        r.regimes.airBases[targetPid] = base
        let allowed = AirForceKernel.validateLiveAirborneDrop(r, nationId: gerId, targetProvinceId: targetPid)
        XCTAssertTrue(allowed.allowed, "制空权 ≥60% 且航程内飞机 ≥12 架时应放行真伞兵空降")

        // 3. 在同空域放置绝对优势敌方拦截机群（制空权跌破 60%） -> 拦截拒飞
        if let enemyPid = r.world.provinces.asArray.last(where: { $0.fieldString("controller") == polId })?.fieldString("id"), enemyPid != targetPid {
            let eBase = JS.object()
            eBase.nationId = JS(polId)
            eBase.aircraft = JS(120)
            eBase.range = JS(9999.0)
            eBase.radar = JS(2)
            r.regimes.airBases[enemyPid] = eBase
            let deniedContested = AirForceKernel.validateLiveAirborneDrop(r, nationId: gerId, targetProvinceId: targetPid)
            XCTAssertFalse(deniedContested.allowed, "制空权跌破 60% 时必须阻断伞兵空降")
        }
    }
}
