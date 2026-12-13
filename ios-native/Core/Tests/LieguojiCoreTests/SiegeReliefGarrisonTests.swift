import Foundation
import XCTest
@testable import LieguojiCore

final class SiegeReliefGarrisonTests: XCTestCase {

    private func makeTestRun(appEnabled: Bool = true) -> JS {
        let r = JS.object()
        r.world = JS.object()
        r.world.day = JS(100)
        r.world.nations = .array([
            { let n = JS.object(); n.id = JS("n1"); n.name = JS("楚"); return n }(),
            { let n = JS.object(); n.id = JS("n2"); n.name = JS("秦"); return n }()
        ])
        let p = JS.object()
        p.id = JS("p1"); p.name = JS("襄阳"); p.controller = JS("n1"); p.legalOwner = JS("n1")
        r.world.provinces = .array([p])
        let c = JS.object()
        c.id = JS("c1"); c.provinceId = JS("p1"); c.isCapital = JS(false)
        r.world.cities = .array([c])
        r.world.statecraft = JS.object()
        let sp = JS.object()
        sp.provinceId = JS("p1"); sp.population = JS(180_000.0); sp.grain = JS(20_000.0)
        r.world.statecraft.provinces = .array([sp])
        let rel = JS.object()
        rel.a = JS("n1"); rel.b = JS("n2"); rel.status = JS("war")
        r.world.statecraft.relations = .array([rel])
        r.world.armies = .array()

        r.upperCombat = JS.object()
        r.upperCombat.provinces = JS.object()
        let dp = JS.object()
        dp.storedDefense = JS(3.0)
        r.upperCombat.provinces["p1"] = dp

        r.occupation = JS.object()
        r.occupation.sieges = .array()
        r.alliances = JS.object(); r.alliances.records = .array()
        r.vassals = JS.object(); r.vassals.records = .array()
        r.portControl = JS.object(); r.portControl.ports = JS.object()
        r.regimes = JS.object()
        r.regimes.enabled = JS(appEnabled)
        return r
    }

    func testNonEmptyCityBlocksZeroDayTakeoverWhileEmptyCityAllowsIt() {
        let prev = UnitKinds.enabled
        UnitKinds.enabled = true
        defer { UnitKinds.enabled = prev }

        let r = makeTestRun(appEnabled: true)
        let p = r.world.provinces[0]

        // 刚开局的襄阳有满编常备守军，即使无野战军也绝不算空城
        XCTAssertFalse(SiegeGarrisonEngine.isTrulyEmptyCity(r, province: p, provinceId: "p1", defendersEmpty: true, day: 100))
        let snap = SiegeGarrisonEngine.snapshot(r, provinceId: "p1")
        XCTAssertNotNil(snap)
        XCTAssertGreaterThan(snap?.troops ?? 0, 1200)

        // 若守军清空且城防夷平，则判定为真正空城
        r.upperCombat.provinces["p1"].storedDefense = JS(1.0)
        SiegeGarrisonEngine.vacateGarrison(r, provinceId: "p1")
        XCTAssertTrue(SiegeGarrisonEngine.isTrulyEmptyCity(r, province: p, provinceId: "p1", defendersEmpty: true, day: 100))
    }

    func testActualBreachSuppliesGarrisonEvenWhenAnotherArmyLeadsSiege() throws {
        let here = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let resources = here.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources")
        func read(_ path: String) throws -> Data { try Data(contentsOf: resources.appendingPathComponent(path)) }
        try NativeEngine.loadCatalogs(traits: read("Catalog/traits.json"), nobleCultures: read("Catalog/noble-cultures.json"),
                                      cultures: read("World/cultures.json"))
        let saved = UnitKinds.enabled, temper = DeclarationEngine.temper, pact = DeclarationEngine.pact
        let stance = DeclarationEngine.stance, autonomy = ArmyAutonomy.temper
        defer {
            UnitKinds.enabled = saved
            DeclarationEngine.temper = temper
            DeclarationEngine.pact = pact
            DeclarationEngine.stance = stance
            ArmyAutonomy.temper = autonomy
        }
        for allies in [false,true] {
            defer { Session.uninstall() }
            let engine = try NativeEngine(world: Data(contentsOf: here.appendingPathComponent("Golden/bridge-world.json")))
            engine.enableAppRules()
            let r = engine.run, bridge = try XCTUnwrap(Armies.bridge)
            let sites = Set(r.world.cities.asArray.map { $0.provinceId.asString })
            let i = try XCTUnwrap(r.world.provinces.asArray.firstIndex { sites.contains($0.id.asString) })
            let p = r.world.provinces[i], pid = p.id.asString, owner = p.controller.asString
            let cell = try XCTUnwrap(bridge.graph.targetCell(province: i)), city = bridge.graph.targets[i]
            var nations: Set<String> = [owner]
            let units = Array(r.world.armies.asArray.filter { nations.insert($0.nationId.asString).inserted }.prefix(2))
            guard units.count == 2 else { return XCTFail("Need two different invading nations") }
            func war(_ a: String, _ b: String) -> JS {
                let rel = JS.object()
                rel.a = JS(a); rel.b = JS(b); rel.status = JS("war")
                return rel
            }
            func place(_ a: JS, at point: TravelPoint, status: String) {
                let t = JS.object()
                t.version = JS(1); t.armyId = a.id.clone()
                bridge.write(.stationed(at: point, cell: cell), to: t)
                r.armyPositions.records[a.id.asString] = t
                a.status = JS(status); a.troops = JS(12000)
            }
            r.world.armies = .array(allies ? Array(units.reversed()) : units)
            r.world.statecraft.relations = .array(units.map { war(owner, $0.nationId.asString) })
            r.vassals.records = .array()
            r.alliances.records = .array()
            if allies {
                let pact = JS.object()
                pact.members = .array(units.map { $0.nationId.clone() })
                r.alliances.records.push(pact)
            } else {
                r.world.statecraft.relations.push(war(units[0].nationId.asString, units[1].nationId.asString))
            }
            for a in units { place(a, at: city, status: "idle") }
            r.occupation.sieges = .array()
            // Enough guards to prevent a free takeover, below the counterattack threshold.
            let guardUnit = SiegeGarrisonEngine.ensureGarrison(r, province: p, provinceId: pid, day: r.world.day.asInt)
            guardUnit.troops = JS(130)
            RunWindow.occupy(r, now: 0, due: [])
            let siege = try XCTUnwrap(r.occupation.sieges.asArray.first { $0.provinceId.asString == pid })
            let lead = try XCTUnwrap(units.first { $0.nationId.asString == siege.attacker.asString })
            let winner = try XCTUnwrap(units.first { $0 !== lead })
            p.legalOwner = allies ? lead.nationId.clone() : JS(owner)
            let back = winner.clone(), far = winner.clone()
            back.id = JS("retreating-column"); far.id = JS("distant-column")
            place(back, at: city, status: "retreating")
            place(far, at: TravelPoint(x: city.x + 50 * r.scale.asNumber, y: city.y), status: "idle")
            r.world.armies.push(back); r.world.armies.push(far)
            siege.resistance = JS(0.00001)
            RunWindow.occupy(r, now: 1, due: [Daily.key("army", winner.id.asString)])
            let controller = allies ? lead.nationId.asString : winner.nationId.asString
            XCTAssertEqual(p.controller.asString, controller)
            XCTAssertEqual(guardUnit.controller.asString, controller)
            XCTAssertEqual(r.occupation.sieges.length, 0)
            XCTAssertEqual(lead.troops.asInt, 12000)
            XCTAssertEqual(back.troops.asInt, 12000)
            XCTAssertEqual(far.troops.asInt, 12000)
            XCTAssertGreaterThan(guardUnit.troops.asInt, 0)
            XCTAssertEqual(12000 - winner.troops.asInt, guardUnit.troops.asInt)
        }
    }

    func testReliefNeedsActualContactWithTheDefendingSideAtTheCity() throws {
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
        let r = engine.run, bridge = try XCTUnwrap(Armies.bridge), g = bridge.graph
        let cities = Set(r.world.cities.asArray.map { $0.provinceId.asString })
        let i = try XCTUnwrap(r.world.provinces.asArray.firstIndex { cities.contains($0.id.asString) })
        let p = r.world.provinces[i], pid = p.id.asString, owner = p.controller.asString
        let cell = try XCTUnwrap(g.targetCell(province: i)), city = g.targets[i]
        let home = try XCTUnwrap(r.world.armies.asArray.first { $0.nationId.asString == owner })
        var nations: Set<String> = [owner]
        let other = Array(r.world.armies.asArray.filter { nations.insert($0.nationId.asString).inserted }.prefix(2))
        guard other.count == 2 else { return XCTFail("Need two other nations") }
        let attack = other[0], third = other[1], invader = attack.nationId.asString
        let aid = attack.id.asString, outsider = third.nationId.asString
        func war(_ a: String, _ b: String) -> JS {
            let rel = JS.object()
            rel.a = JS(a); rel.b = JS(b); rel.status = JS("war")
            return rel
        }
        r.world.statecraft.relations = .array([war(owner,invader),war(outsider,invader)])
        r.navy.fleets = .array()
        r.vassals.records = .array()
        r.alliances.records = .array()
        let siege = JS.object()
        siege.provinceId = JS(pid); siege.controller = JS(owner); siege.attacker = JS(invader)
        siege.maximum = JS(1000000); siege.resistance = JS(950000)
        r.occupation.sieges = .array([siege])
        let guardUnit = SiegeGarrisonEngine.ensureGarrison(r, province: p, provinceId: pid, day: r.world.day.asInt)
        guardUnit.troops = JS(900); guardUnit.reliefLoggedDay = JS(-999)
        func check(_ support: JS, _ x: Double, _ y: Double, contact: Bool, relief: Bool,
                   allied: Bool = false, retreating: Bool = false) {
            let run = r.clone()
            let a = attack.clone(), b = support.clone()
            if allied {
                let pact = JS.object()
                pact.members = .array([JS(owner),JS(outsider)])
                run.alliances.records.push(pact)
            } else if b.nationId.asString == outsider {
                run.world.statecraft.relations.push(war(owner,outsider))
            }
            run.world.armies = .array([a,b])
            for (unit, delta) in [(a,x),(b,y)] {
                let t = JS.object()
                t.version = JS(1); t.armyId = unit.id.clone()
                let at = TravelPoint(x: city.x + delta * run.scale.asNumber, y: city.y)
                bridge.write(.stationed(at: at, cell: cell), to: t)
                run.armyPositions.records[unit.id.asString] = t
                unit.status = JS("idle"); unit.troops = JS(12000)
            }
            if retreating { b.status = JS("retreating") }
            let pairs = ContactMotion(graph: g).contacts(bridge.forces(run), [], bridge.rules(run)).contacts
            XCTAssertEqual(pairs.count, contact ? 1 : 0)
            run.forceContacts.pairs = .array(pairs.map(ForceBridge.json))
            let active = run.occupation.sieges
            run.occupation.sieges = .array()
            let plainAtk = CombatReader.inputs(run, a, i).input.politicalAttack
            let plainDef = CombatReader.inputs(run, b, i).input.politicalDefense
            run.occupation.sieges = active
            let atk = CombatReader.inputs(run, a, i).input.politicalAttack
            let def = CombatReader.inputs(run, b, i).input.politicalDefense
            if relief {
                XCTAssertLessThan(atk, plainAtk)
                XCTAssertGreaterThan(def, plainDef)
            } else {
                XCTAssertEqual(atk, plainAtk)
                XCTAssertEqual(def, plainDef)
            }
            RunWindow.occupy(run, now: 1, due: [Daily.key("army", aid)])
            let current = run.regimes.garrisons[pid]
            XCTAssertEqual(current.reliefLoggedDay.asInt, relief ? run.world.day.asInt : -999)
            if x < 18 { XCTAssertLessThan(active[0].resistance.asNumber, 950000) }
        }
        check(third, 6, 8, contact: true, relief: false) // Rivals both attacking the city.
        check(home, 6, 14, contact: false, relief: false)
        check(home, 2.5, 0, contact: false, relief: false) // Guard behind the wall.
        check(home, 45, 47, contact: true, relief: false) // Independent field battle.
        check(home, 6, 8, contact: false, relief: false, retreating: true)
        check(home, 6, 8, contact: true, relief: true)
        check(third, 6, 8, contact: true, relief: true, allied: true)
    }

    func testCaptureDetachesOccupationGarrisonAndPreventsInstantFlipBack() {
        let prev = UnitKinds.enabled
        UnitKinds.enabled = true
        defer { UnitKinds.enabled = prev }

        let r = makeTestRun(appEnabled: true)
        let p = r.world.provinces[0]
        let captorArmy = JS.object()
        captorArmy.id = JS("a_qin_1"); captorArmy.nationId = JS("n2"); captorArmy.troops = JS(12_000.0); captorArmy.status = JS("idle")

        p.controller = JS("n2")
        let res = SiegeGarrisonEngine.onProvinceCaptured(
            r, province: p, provinceId: "p1",
            oldController: "n1", newController: "n2",
            capturingArmies: [captorArmy], day: 100
        )

        // 自动分兵留守，且主力保持完整战力
        XCTAssertGreaterThanOrEqual(res.detachedTroops, 1000)
        XCTAssertLessThan(captorArmy.troops.asNumber, 12_000.0)
        XCTAssertGreaterThan(captorArmy.troops.asNumber, 9_500.0)
        XCTAssertGreaterThanOrEqual(res.consolidationDays, 14)

        // 即使秦军主力开走、只剩占领守备军，3 天后楚国援军赶到也不能 0 天瞬间翻旗！
        XCTAssertFalse(SiegeGarrisonEngine.isTrulyEmptyCity(r, province: p, provinceId: "p1", defendersEmpty: true, day: 103))

        // 楚军发起反攻时判定为 counterSiege（加速反攻围城，而非秒翻）
        let mode = SiegeGarrisonEngine.classifyEngagement(r, province: p, provinceId: "p1", attackerNation: "n1", defendersPresent: false, day: 103)
        XCTAssertEqual(mode, .counterSiege)

        let reliefArmy = JS.object()
        reliefArmy.id = JS("a_chu_1"); reliefArmy.nationId = JS("n1"); reliefArmy.troops = JS(8_000.0); reliefArmy.status = JS("idle")
        let pulse = SiegeGarrisonEngine.applySiegePulse(
            r, province: p, provinceId: "p1",
            attackerArmy: reliefArmy, attackerNation: "n1",
            rawAssault: 40.0, defendersPresent: false, day: 103
        )
        XCTAssertEqual(pulse.mode, .counterSiege)
        XCTAssertGreaterThan(pulse.siegeDamageScale, 1.15)
        XCTAssertGreaterThan(pulse.garrisonCounterCasualties, 0)
    }

    func testReliefArmyDuringActiveSiegeTriggersPincerModifierAndFreezesWallDecay() {
        let prev = UnitKinds.enabled
        UnitKinds.enabled = true
        defer { UnitKinds.enabled = prev }

        let r = makeTestRun(appEnabled: true)
        let p = r.world.provinces[0]
        _ = SiegeGarrisonEngine.ensureGarrison(r, province: p, provinceId: "p1", day: 100)

        let sg = JS.object()
        sg.provinceId = JS("p1"); sg.controller = JS("n1"); sg.attacker = JS("n2")
        sg.maximum = JS(400.0); sg.resistance = JS(220.0)
        r.occupation.sieges.push(sg)

        // 城尚未失陷，楚军援兵赶到：触发里应外合解围战
        let attMod = SiegeGarrisonEngine.reliefBattleCombatMultiplier(r, provinceId: "p1", provinceController: "n1", armyNation: "n2")
        let defMod = SiegeGarrisonEngine.reliefBattleCombatMultiplier(r, provinceId: "p1", provinceController: "n1", armyNation: "n1")
        XCTAssertLessThan(attMod.attackMult, 0.85)
        XCTAssertLessThan(attMod.defenseMult, 0.85)
        XCTAssertGreaterThan(defMod.attackMult, 1.07)
        XCTAssertGreaterThan(defMod.defenseMult, 1.07)

        let besieger = JS.object()
        besieger.id = JS("a_qin_2"); besieger.nationId = JS("n2"); besieger.troops = JS(10_000.0); besieger.status = JS("fighting")
        let pulse = SiegeGarrisonEngine.applySiegePulse(
            r, province: p, provinceId: "p1",
            attackerArmy: besieger, attackerNation: "n2",
            rawAssault: 50.0, defendersPresent: true, day: 100
        )
        XCTAssertEqual(pulse.mode, .reliefPincer)
        XCTAssertLessThanOrEqual(pulse.siegeDamageScale, 0.30)
    }

    func testAntiPingPongRaisesRequiredAssaultOddsAfterRepeatedFlips() {
        let prev = UnitKinds.enabled
        UnitKinds.enabled = true
        defer { UnitKinds.enabled = prev }

        let r = makeTestRun(appEnabled: true)
        let p = r.world.provinces[0]
        let a = JS.object(); a.id = JS("a1"); a.nationId = JS("n2"); a.troops = JS(8000.0); a.status = JS("idle")

        let baseReq = SiegeGarrisonEngine.recommendedAssaultTroops(r, provinceId: "p1", enemyFieldTroops: 2000, attackerNation: "n2", day: 100)
        XCTAssertFalse(baseReq.isRecentlyFlippedHotspot)

        // 模拟 15 天内反复易手 3 次
        _ = SiegeGarrisonEngine.onProvinceCaptured(r, province: p, provinceId: "p1", oldController: "n1", newController: "n2", capturingArmies: [a], day: 100)
        _ = SiegeGarrisonEngine.onProvinceCaptured(r, province: p, provinceId: "p1", oldController: "n2", newController: "n1", capturingArmies: [a], day: 106)
        _ = SiegeGarrisonEngine.onProvinceCaptured(r, province: p, provinceId: "p1", oldController: "n1", newController: "n2", capturingArmies: [a], day: 112)

        let hotReq = SiegeGarrisonEngine.recommendedAssaultTroops(r, provinceId: "p1", enemyFieldTroops: 2000, attackerNation: "n2", day: 115)
        XCTAssertTrue(hotReq.isRecentlyFlippedHotspot)
        XCTAssertTrue(hotReq.isConsolidatingTarget)
        XCTAssertGreaterThan(hotReq.requiredTroops, 2500)
    }

    func testGoldenModeCompletelyBypassed() {
        let prev = UnitKinds.enabled
        UnitKinds.enabled = false
        defer { UnitKinds.enabled = prev }

        let r = makeTestRun(appEnabled: false)
        let p = r.world.provinces[0]
        XCTAssertFalse(SiegeGarrisonEngine.isEnabled(r))
        XCTAssertTrue(SiegeGarrisonEngine.isTrulyEmptyCity(r, province: p, provinceId: "p1", defendersEmpty: true, day: 100))
        XCTAssertNil(SiegeGarrisonEngine.snapshot(r, provinceId: "p1"))
    }
}
