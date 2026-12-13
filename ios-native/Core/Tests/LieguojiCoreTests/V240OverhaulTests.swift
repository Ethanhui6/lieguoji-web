import XCTest
import Foundation
@testable import LieguojiCore

/// v24.0.0（Build 232）全维度大修回归门禁测试：
/// 1. 全量 24 部内置历史剧本 Schema 完整净化（政体/文化/信仰零非法英文键漏出）；
/// 2. HoI4/AoH 动态精细州郡密度 `adaptiveProvinceTarget` + 地形阻隔多源测地线真国界 `synthesizeAnchorOwnerMask`（含山脉/大河/跨海阻力与战区外无人区 `-2`）；
/// 3. 智能海军破封锁与孤岛驻军解围（含 `.patrol` 战时不再静默、优先驰援孤岛被封锁港口、`fleetBreakBlockade` 一键破封锁及 `ArmyOrders` 孤岛被封锁港口不永久锁死登船）；
/// 4. v24.0.0 核心推演与状态缓存 100% 确定性可重放校验。
final class V240OverhaulTests: XCTestCase {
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
        HistoricalEvents.resetExternalEvents()
        HistoricalScenarios.resetExternalScenarios()
        Session.uninstall()
        UnitKinds.enabled = false
        DeclarationEngine.temper = nil
        DeclarationEngine.pact = nil
        DeclarationEngine.stance = nil
        ArmyAutonomy.temper = nil
        Naval.sea = nil
        Naval.cellsCache = nil
    }

    func testAll24ScenariosSchemaKeysAreClean() {
        defer { cleanup() }
        HistoricalScenarios.resetExternalScenarios()

        let validPolities: Set<String> = ["Kingdom", "Empire", "Federation", "Republic", "Tribal", "Theocracy"]
        let validCultures: Set<String> = Set(NativeCreation.cultureIds)
        let validReligions: Set<String> = [
            "none", "confucian", "quanzhen", "zhengyi", "chan", "pureLand", "tiantai", "tantric",
            "whiteLotus", "manichean", "nestorian", "chineseFolk", "daoism", "buddhism", "shinto",
            "islam", "catholic", "orthodox", "protestant", "judaism", "hinduism", "zoroastrian",
            "grecoRoman", "norse", "tengri", "kemetic", "aztecFaith", "incaFaith", "sunni", "shia", "indigenous"
        ]

        XCTAssertEqual(HistoricalScenarios.allScenarios.count, 38)
        for sc in HistoricalScenarios.allScenarios {
            for n in sc.nations {
                XCTAssertTrue(validPolities.contains(n.polity), "剧本 \(sc.id) 国家 \(n.name) 使用了非法政体键：\(n.polity)")
                XCTAssertTrue(validCultures.contains(n.culture), "剧本 \(sc.id) 国家 \(n.name) 使用了非法文化键：\(n.culture)")
                XCTAssertTrue(validReligions.contains(n.religion), "剧本 \(sc.id) 国家 \(n.name) 使用了非法宗教键：\(n.religion)")
                XCTAssertFalse(n.name.isEmpty)
                XCTAssertFalse(n.capitalName.isEmpty)
            }
        }
    }

    func testAdaptiveProvinceDensityAndGeodesicRealBorders() throws {
        defer { cleanup() }
        let inputs = try loadInputsAndAtlas()
        let doc = inputs.document

        // 1. 验证自适应州郡数不再被写死在低天花板，且随底图可玩陆地与网格档位自然缩放
        let ww2 = try XCTUnwrap(HistoricalScenarios.scenario(id: "ww2_europe_1939"))
        let jiawu = try XCTUnwrap(HistoricalScenarios.scenario(id: "jiawu_1894"))
        let chunqiu = try XCTUnwrap(HistoricalScenarios.scenario(id: "chunqiu_632bce"))
        let rome = try XCTUnwrap(HistoricalScenarios.scenario(id: "rome_218bce"))

        let target20K = AuthoredProvinceTopology.adaptiveProvinceTarget(for: ww2, playableLandCells: 9_500, meshPoints: 20_000)
        let target60K = AuthoredProvinceTopology.adaptiveProvinceTarget(for: ww2, playableLandCells: 28_500, meshPoints: 60_000)
        let target120K = AuthoredProvinceTopology.adaptiveProvinceTarget(for: ww2, playableLandCells: 57_000, meshPoints: 120_000)
        XCTAssertGreaterThanOrEqual(target20K, 240, "20K 稠密战区不应被压死在低州数")
        XCTAssertGreaterThan(target60K, target20K, "60K 网格应自然切分出比 20K 更精细的州郡")
        XCTAssertGreaterThan(target120K, target60K, "120K 网格应进一步放开州郡精细度")
        XCTAssertGreaterThan(target60K, 400, "60K 欧洲剧本应突破旧版 320 州硬限制")

        // 2. 验证真实测地线多源 Dijkstra 国界：战区外出现 `-2` 无人区，且全政权零蒸发
        for sc in [chunqiu, rome, jiawu] {
            let elev = HistoricalBasemaps.generateHeights(
                region: sc.region,
                points: doc.points,
                width: doc.width,
                height: doc.height
            )
            let mask = AuthoredProvinceTopology.synthesizeAnchorOwnerMask(
                for: sc,
                document: doc,
                elevations: elev.map(Int.init)
            )
            XCTAssertEqual(mask.count, doc.points.count)

            var cellCountByNation = [Int: Int]()
            var wastelandCount = 0
            for (idx, owner) in mask.enumerated() where elev[idx] >= 20 {
                if owner == -2 {
                    wastelandCount += 1
                } else if owner >= 0 {
                    cellCountByNation[Int(owner), default: 0] += 1
                }
            }
            for ni in sc.nations.indices {
                XCTAssertGreaterThan(cellCountByNation[ni] ?? 0, 0, "剧本 \(sc.id) 国家 \(sc.nations[ni].name) 在测地线划界后不得丢失全部领土")
            }
            if sc.id == "chunqiu_632bce" || sc.id == "rome_218bce" {
                XCTAssertGreaterThan(wastelandCount, 100, "古典区域剧本 \(sc.id) 应在远离战区外圈正确留白为无人区 (-2)")
            }
        }
    }

    func testLocalStepKeepsPortsBetweenStaticFrames() throws {
        defer { cleanup() }
        let inputs = try loadInputsAndAtlas()
        let sc = try XCTUnwrap(HistoricalScenarios.scenario(id: "jiawu_1894"))
        var opt = NativeCreation.Options(seed: "audit372-jiawu_1894", template: "continents", count: sc.nations.count,
            cityCount: sc.provinceCount, relations: "historical", naming: "historical-names", cultures: [])
        opt.historicalScenario = sc
        let engine = try NativeEngine(created: NativeCreation.generate(opt, inputs: inputs, worldId: "ports", runId: "ports"))
        engine.enableAppRules()
        let service = EngineService()
        _ = service.adopt(engine)
        for i in 1...17 {
            if i == 12 { service.resetSlimStaticCache() }
            let frame = try XCTUnwrap(service.stepState(days: 1))
            let full = engine.gameState(includeLabels: false)
            XCTAssertFalse(full.ports?.isEmpty ?? true)
            XCTAssertEqual(frame.ports?.map(\.province), full.ports?.map(\.province), "local day \(i)")
            XCTAssertEqual(frame.ports?.map(\.occupier), full.ports?.map(\.occupier), "port holder on day \(i)")
            XCTAssertEqual(frame.ports?.map(\.traffic), full.ports?.map(\.traffic), "harbour ledger on day \(i)")
            XCTAssertEqual(frame.ports?.first?.traffic?.day, frame.day)
            if full.forts?.isEmpty == false { XCTAssertNotNil(frame.forts) }
            if i == 1 || i == 9 || i == 12 { XCTAssertEqual(frame.forts, full.forts) }
        }
        service.releaseEngine()
        XCTAssertNil(service.stepState(days: 1))
    }

    func testPortRequiresFreeWaterAndPreservesWaitingOrder() throws {
        defer { cleanup() }
        let inputs = try loadInputsAndAtlas()
        let sc = try XCTUnwrap(HistoricalScenarios.scenario(id: "jiawu_1894"))
        var options = NativeCreation.Options(seed: "audit372-jiawu_1894", template: "continents",
            count: sc.nations.count, cityCount: sc.provinceCount, relations: "historical",
            naming: "historical-names", cultures: [])
        options.historicalScenario = sc
        options.historicalRoute = "historical"
        let engine = try NativeEngine(created: NativeCreation.generate(options, inputs: inputs,
            worldId: "audit-jiawu_1894", runId: "run-jiawu_1894"))
        engine.enableAppRules()
        let bridge = try XCTUnwrap(Armies.bridge), sea = try XCTUnwrap(Naval.sea)
        let port = try XCTUnwrap(sea.ports.first { $0.provinceId == "p-1" })
        let slots = PortSlotSystem.slots(for: port.id, bridge: bridge, sea: sea)
        var occupied = Set(slots.map(\.cell))
        let first = try XCTUnwrap(occupied.min())
        let count = occupied.count
        func request() -> Int {
            PortSlotSystem.allocateSlot(forFleet: "new", port: port, preferOuter: false,
                occupiedCells: &occupied, bridge: bridge, sea: sea).cell
        }
        XCTAssertEqual(request(), -1)
        XCTAssertEqual(occupied.count, count)
        occupied.remove(first)
        XCTAssertEqual(request(), first)
        XCTAssertEqual(request(), -1)
        let land = try XCTUnwrap(bridge.graph.targetCell(province: 1))
        XCTAssertFalse(PortSlotSystem.isWithinBerthTolerance(point: port.center, cell: land,
            port: port, scale: 1, harborCells: nil, bridge: bridge, sea: sea))
        let rows = JS.object()
        let fleets = ["new", "late", "early", "later"].map { key -> JS in
            let fl = JS.object()
            fl.id = JS(key)
            rows[key] = .object()
            if key != "new" {
                rows[key].queuePortId = JS(port.id)
                rows[key].queueSinceTick = JS(key == "early" ? 5 : 10)
            }
            return fl
        }
        XCTAssertEqual(Naval.orderedForBerths(fleets.reversed().map { $0 }, rows: rows).map(\.id.asString),
                       ["early", "late", "later", "new"])
        let legacy = try JSONDecoder().decode(GameState.Port.self, from:
            Data(#"{"province":1,"x":0,"y":1,"owner":1,"occupier":1,"value":38}"#.utf8))
        XCTAssertNil(legacy.traffic)
        XCTAssertNil(legacy.id)
    }

    func testForwardPortRetreatChecksRealPiersControlAndBlockade() throws {
        defer { cleanup() }
        let (engine, aid) = try passageWorld()
        let r = engine.run, soa = WorldSoA.shared(for: engine.run)
        let nation = try XCTUnwrap(soa.nationIndex["n-1"])
        let province = try XCTUnwrap(soa.provIndex["p-1"])
        let army = try XCTUnwrap(r.world.armies.asArray.first { $0.id.optionalString == aid })
        let port = r.portControl.ports["p-1"]
        let land = port.landOwnerId.optionalString
        let reserve = army.supplies.asNumber
        r.regimes.blockadedPorts = .object()
        port.value = JS(15)
        let hub = try XCTUnwrap(soa.retreatHub(r, nationIdx: nation, province: province))
        XCTAssertNotEqual(hub, province)
        XCTAssertFalse(soa.isProvinceEncircled(r, nationIdx: nation, provIdx: province))
        XCTAssertEqual(soa.supplyField(r, nationIdx: nation).viaSea[province], 1)
        XCTAssertEqual(port.landOwnerId.optionalString, land)
        XCTAssertNotEqual(land, port.occupierId.optionalString)
        XCTAssertEqual(army.supplies.asNumber, reserve)
        army.supplies = JS(12)
        XCTAssertTrue(ArmyTactics.supplyStatus(r, army: army, provinceIndex: province).state == .cut)
        r.regimes.blockadedPorts["p-1"] = JS(true)
        XCTAssertNil(soa.retreatHub(r, nationIdx: nation, province: province))
        r.regimes.blockadedPorts.delete("p-1")
        port.value = JS(14)
        XCTAssertNil(soa.retreatHub(r, nationIdx: nation, province: province))
        port.value = JS(100)
        port.occupierId = port.landOwnerId.clone()
        XCTAssertNil(soa.retreatHub(r, nationIdx: nation, province: province))
    }

    func testActualCrewAndPassengersDrawOncePerDayAcrossReload() throws {
        defer { cleanup() }
        let (e, aid) = try passageWorld()
        let r = e.run, p = r.regimes.passages[aid]
        let ship = try XCTUnwrap(Naval.fleets(r).first { $0.nationId.optionalString == "n-1" })
        let fid = ship.id.asString
        let b = try XCTUnwrap(Armies.bridge)
        let fleetRecord = r.fleetPositions.records[fid]
        let loc = b.graph.location(b.travel(fleetRecord))
        XCTAssertTrue(b.graph.isSea(loc.cell))
        let rec = JS.object()
        rec.armyId = JS(aid)
        rec.version = JS(1)
        b.write(.stationed(at: loc.point, cell: loc.cell), to: rec)
        r.armyPositions.records[aid] = rec
        Vassals.bump(r.armyPositions)
        RunWindow.noteTravelRecordMutation()
        Armies.spaceCache.removeValue(forKey: aid)
        b.invalidateForcesCache()
        p.loaded = JS(true)
        p.stage = JS("sailing")
        p.carrierFleetId = JS(fid)
        ship.passageArmyId = JS(aid)
        ship.passageId = p.id.clone()
        ship.ships = JS(4)
        ship.crew = JS(800)
        ship.food = JS(147)
        ship.delete("lastRationDay")
        for stock in r.world.statecraft.provinces.asArray { stock.grain = JS(0) }
        Naval.settleFleetFood(r)
        XCTAssertEqual(ship.lastRationConsumed.asInt, 27)
        XCTAssertEqual(p.provisionPaid.asInt, 120)
        XCTAssertEqual(ship.food.asInt, 0)
        let saved = try e.saveV4(title: "海上日结", embedStatics: true)
        let back = try NativeEngine(world: saved.archive)
        back.enableAppRules()
        Naval.settleFleetFood(back.run)
        let restored = try XCTUnwrap(Naval.fleets(back.run).first { $0.id.optionalString == fid })
        XCTAssertEqual(restored.crew.asInt, 800)
        XCTAssertEqual(restored.food.asInt, 0)
        XCTAssertEqual(back.run.regimes.passages[aid].provisionPaid.asInt, 120)
    }

    func testDockRecruitsUseOnlySurplusAndKeepFractionalCrew() {
        let ship = JS.object(), stock = JS.object()
        ship.ships = JS(4)
        ship.crew = JS(780)
        ship.food = JS(1000)
        stock.population = JS(1000)
        stock.grain = JS(10005)
        let paid = MaritimeWarfare.dockStores(ship, stock: stock, crewLimit: 10, load: true)
        XCTAssertEqual(paid.crew, 5)
        XCTAssertEqual(paid.food, 0)
        XCTAssertEqual(stock.grain.asInt, 10000)
        XCTAssertEqual(ship.crew.asInt + stock.population.asInt * 10 + stock.spareSailors.asInt, 10780)
    }


    func testCarrierProjectionRejectsUnrelatedManifest() throws {
        defer { cleanup() }
        let (engine, aid) = try passageWorld()
        let r = engine.run
        let b = try XCTUnwrap(Armies.bridge)
        let vessel = try XCTUnwrap(Naval.fleets(r).first { $0.nationId.optionalString == "n-1" })
        let fid = vessel.fieldString("id")
        let archived = r.armyPositions.records[aid]
        let initial = b.graph.location(b.travel(archived))
        let ship = b.graph.location(b.travel(r.fleetPositions.records[fid]))
        XCTAssertNotEqual(initial.cell, ship.cell)
        XCTAssertTrue(b.graph.isSea(ship.cell))
        let ticket = r.regimes.passages[aid]
        ticket.loaded = JS(true)
        ticket.stage = JS("sailing")
        ticket.carrierFleetId = JS(fid)
        vessel.passageId = JS("another-trip")
        vessel.passageArmyId = JS("another-column")
        CarrierTransit.project(r,b)
        XCTAssertTrue(r.armyPositions.records[aid] === archived)
        CarrierTransit.review(r)
        XCTAssertEqual(ticket.stage.optionalString,"missing")
        XCTAssertEqual(vessel.passageId.optionalString,"another-trip")
        XCTAssertTrue(r.armyPositions.records[aid] === archived)
    }

    func testPassengerPositionRestoredOnlyFromMatchingShip() throws {
        defer { cleanup() }
        let (engine, aid) = try passageWorld()
        let r = engine.run
        let b = try XCTUnwrap(Armies.bridge)
        let vessel = try XCTUnwrap(Naval.fleets(r).first { $0.nationId.optionalString == "n-1" })
        let fid = vessel.fieldString("id")
        let ship = b.graph.location(b.travel(r.fleetPositions.records[fid]))
        let ticket = r.regimes.passages[aid]
        ticket.loaded = JS(true)
        ticket.stage = JS("sailing")
        ticket.carrierFleetId = JS(fid)
        vessel.passageId = ticket.id.clone()
        vessel.passageArmyId = JS(aid)
        vessel.crew = JS(800)
        vessel.ships = JS(4)
        r.maritime.hulls[fid] = JS(1000)
        r.voyages.manualFleets = .array([JS(fid)])
        r.armyPositions.records.delete(aid)
        CarrierTransit.review(r)
        let column = b.graph.location(b.travel(r.armyPositions.records[aid]))
        XCTAssertEqual(ticket.stage.optionalString,"paused")
        XCTAssertEqual(column.cell,ship.cell)
        XCTAssertEqual(column.point,ship.point)
        XCTAssertTrue(CarrierTransit.owns(r,vessel))
    }


    func testFailedWorldSwapPreservesLocalSessionAndAppRules() throws {
        defer { cleanup() }
        let (source, _) = try passageWorld()
        let archive = try source.saveV4(title: "回退前存档", embedStatics: true).archive
        let service = EngineService()
        let args = ["withoutState": true, "withoutMap": true]
        XCTAssertTrue(service.handle("open", args, payload: archive).ok)
        let e = try XCTUnwrap(service.engine)
        e.enableAppRules()
        let run = e.run, bridge = Armies.bridge
        let bad = Data(#"{"run":{"world":{"day":1,"provinces":[],"nations":[],"armies":[]}},"statics":{"travel":"!"}}"#.utf8)
        let reply = service.handle("open", args, payload: bad)
        XCTAssertFalse(reply.ok)
        XCTAssertTrue(service.engine === e)
        XCTAssertTrue(Armies.bridge === bridge)
        XCTAssertTrue(UnitKinds.enabled)
        let noMap = service.handle("open", ["requirePlayableMap": true], payload: e.saveForCompute())
        XCTAssertFalse(noMap.ok)
        XCTAssertTrue(service.engine === e && Armies.bridge === bridge && UnitKinds.enabled)
        XCTAssertThrowsError(try e.replaceRun(fromRemoteSave: Data(#"{"run":{}}"#.utf8)))
        XCTAssertTrue(e.run === run)
        let day = e.run.world.day.asInt
        e.advance(days: 1)
        XCTAssertEqual(e.run.world.day.asInt, day + 1)
    }
    func testCarrierHasOnePassengerFormationAndAThousandSeatsPerShip() throws {
        defer { cleanup() }
        let (e,aid)=try passageWorld()
        let r=e.run
        let order=r.regimes.campaignOrders[aid]
        let id=try XCTUnwrap(order.passage.id.optionalString)
        let p=r.regimes.passages[aid]
        XCTAssertEqual(p.id.optionalString,id)
        XCTAssertEqual(p.armyId.optionalString,aid)
        XCTAssertFalse(p.loaded.isTruthy)
        let boat=JS.object()
        boat.status=JS("anchored")
        boat.ships=JS(4)
        boat.crew=JS(100)
        XCTAssertEqual(CarrierTransit.capacity(boat),4000)
        boat.ships=JS(3)
        XCTAssertLessThan(CarrierTransit.capacity(boat),3600)
        boat.status=JS("lost")
        XCTAssertEqual(CarrierTransit.capacity(boat),0)
        let data=e.save()
        let reloaded=try NativeEngine(world:data)
        reloaded.enableAppRules()
        let restored=reloaded.run
        XCTAssertEqual(restored.regimes.passages[aid].id.optionalString,id)
        let before=restored.world.armies.asArray.first { $0.id.optionalString == aid }?.troops.asInt
        XCTAssertTrue(reloaded.holdArmy(aid).ok)
        XCTAssertTrue(restored.regimes.passages[aid].isNull)
        XCTAssertTrue(restored.regimes.campaignOrders[aid].isNull)
        XCTAssertFalse(Naval.activeEscortRequests(restored,nation:"n-1").contains { $0.passageId.optionalString == id })
        XCTAssertEqual(before,restored.world.armies.asArray.first { $0.id.optionalString == aid }?.troops.asInt)
    }

    func testPortReservationDoesNotCancelOrdinaryCoastalWaypoint() throws {
        defer { cleanup() }
        let (e,_)=try passageWorld()
        let r=e.run
        let bridge=try XCTUnwrap(Armies.bridge)
        let sea=try XCTUnwrap(Naval.sea)
        let g=bridge.graph
        let port=try XCTUnwrap(sea.ports.first {
            $0.provinceId == "p-80" && PortSlotSystem.slots(for:$0.id,bridge:bridge,sea:sea).count>1
        })
        let slots=PortSlotSystem.slots(for:port.id,bridge:bridge,sea:sea)
        let ship=try XCTUnwrap(Naval.fleets(r).first { $0.nationId.optionalString=="n-1" })
        let other=try XCTUnwrap(Naval.fleets(r).first { $0.id.optionalString != ship.id.optionalString })
        let id=ship.fieldString("id")
        let start=slots[0],end=slots[1]
        let edge=try XCTUnwrap(g.path(from:start.cell,to:end.cell,allowSea:true,canEnterProvince:{ _ in false }))
        let travel=JS.object()
        travel.armyId=JS(id)
        travel.version=JS(1)
        bridge.write(ArmyTravel(origin:start.point,nodes:edge.nodes),to:travel)
        r.fleetPositions.records[id]=travel
        let row=JS.object()
        row.assignedCell=JS(end.cell)
        row.activeGoalKind=JS("coastal_strike")
        r.navalAutonomy.fleets[id]=row
        ship.patrol=JS(true)
        let here=Naval.Present(fleet:ship,point:start.point,cell:start.cell,face:Int(g.faces[start.cell]))
        let passing=Naval.Present(fleet:other,point:end.point,cell:end.cell,face:Int(g.faces[end.cell]))
        let view=Naval.Presence(fleets:[here,passing],held:[],cells:[:])
        func locks()->Set<String> {
            Naval.prepareBerths(r,view:view,bridge:bridge,sea:sea,byID:[port.id:port],manual:[],
                                 soa:WorldSoA.shared(for:r),now:r.clock.tick.asNumber).invalid
        }
        XCTAssertFalse(locks().contains(id))
        XCTAssertEqual(row.assignedCell.safeOptionalInt,end.cell)
        row.assignedPortId=JS(port.id)
        XCTAssertTrue(locks().contains(id))
        XCTAssertTrue(row.assignedCell.isNull)
    }

    private func passageWorld() throws -> (NativeEngine,String) {
        let inputs=try loadInputsAndAtlas()
        let sc=try XCTUnwrap(HistoricalScenarios.scenario(id:"jiawu_1894"))
        var options=NativeCreation.Options(seed:"audit372-jiawu_1894",template:"continents",count:sc.nations.count,
                                          cityCount:sc.provinceCount,relations:"historical",naming:"historical-names",cultures:[])
        options.historicalScenario=sc
        options.historicalRoute="historical"
        let e=try NativeEngine(created:NativeCreation.generate(options,inputs:inputs,worldId:"audit-jiawu_1894",runId:"run-jiawu_1894"))
        e.enableAppRules()
        let r=e.run,n="n-1",pid="p-1"
        let pc=r.portControl.ports[pid]
        let owner=try XCTUnwrap(pc.landOwnerId.optionalString)
        XCTAssertTrue(Naval.portAttack(pc,n,1,6,{ $0==owner }))
        Naval.revise(r)
        let plan=JS.object()
        plan.posture=JS("focused_breakthrough")
        plan.primaryTargets=JS.array()
        if r.regimes.strategicPlans.isNull { r.regimes.strategicPlans=JS.object() }
        r.regimes.strategicPlans[n]=plan
        if r.regimes.taskForces.isNull { r.regimes.taskForces=JS.object() }
        let old=JS.object()
        old.createdDay=JS(r.world.day.asInt-7)
        old.targetProvId=JS(pid)
        r.regimes.taskForces[n] = .array([old])
        OperationalAI.dailyTick(r,soa:WorldSoA.shared(for:r),space:Armies.space(r),forceNation:n)
        let order=try XCTUnwrap(r.regimes.campaignOrders.objectEntries.first { $0.1.capturedHarbour.isTruthy && $0.1.targetId.optionalString==pid })
        return (e,order.0)
    }

    func testCapturedHarbourSchedulesOnceAndDropsLostTarget() throws {
        defer { cleanup() }
        let inputs = try loadInputsAndAtlas()
        let sc = try XCTUnwrap(HistoricalScenarios.scenario(id: "jiawu_1894"))
        var options = NativeCreation.Options(seed: "audit372-jiawu_1894", template: "continents", count: sc.nations.count,
            cityCount: sc.provinceCount, relations: "historical", naming: "historical-names", cultures: [])
        options.historicalScenario = sc
        options.historicalRoute = "historical"
        let engine = try NativeEngine(created: NativeCreation.generate(options, inputs: inputs,
            worldId: "audit-jiawu_1894", runId: "run-jiawu_1894"))
        engine.enableAppRules()
        let r = engine.run
        let soa = WorldSoA.shared(for: r)
        let nation = "n-1", pid = "p-1"
        let port = r.portControl.ports[pid]
        let owner = try XCTUnwrap(port.landOwnerId.optionalString)
        XCTAssertNotEqual(owner, nation)
        // 使用同一港口易主规则。即使旧战略表没有这个目标，也应安排后续行动。
        XCTAssertTrue(Naval.portAttack(port, nation, 1, 6, { $0 == owner }))
        Naval.revise(r)
        XCTAssertTrue(OperationalAI.heldHarbour(r, pid, by: nation, soa: soa))
        if r.regimes.strategicPlans.isNull { r.regimes.strategicPlans = .object() }
        let plan = JS.object()
        plan.posture = JS("focused_breakthrough")
        plan.primaryTargets = .array()
        r.regimes.strategicPlans[nation] = plan
        if r.regimes.taskForces.isNull { r.regimes.taskForces = .object() }
        let old = JS.object()
        old.createdDay = JS(r.world.day.asInt - 7)
        old.targetProvId = JS(pid)
        r.regimes.taskForces[nation] = .array([old])
        func tick() {
            OperationalAI.dailyTick(r, soa: soa, space: Armies.space(r), forceNation: nation)
        }
        func assignments() -> [String] {
            r.regimes.campaignOrders.objectEntries.filter {
                $0.1.capturedHarbour.isTruthy && $0.1.targetId.optionalString == pid
            }.map { $0.0 }
        }
        let player = r.regimes.playerNationId
        r.regimes.playerNationId = JS(nation)
        tick()
        XCTAssertTrue(assignments().isEmpty)
        XCTAssertFalse(r.regimes.taskForces[nation].asArray.contains { $0.capturedHarbour.isTruthy })
        r.regimes.playerNationId = player
        let manual = r.voyages.manualArmies
        r.voyages.manualArmies = .array(Armies.space(r).map { $0.army.id })
        tick()
        XCTAssertTrue(assignments().isEmpty)
        XCTAssertEqual(r.regimes.taskForces[nation].asArray.first { $0.targetProvId.optionalString == pid }?.waiting.optionalString, "等待可派军团")
        XCTAssertFalse(Naval.activeEscortRequests(r, nation: nation).contains { $0.targetProvId.optionalString == pid })
        r.voyages.manualArmies = manual
        tick()
        XCTAssertEqual(assignments().count, 1)
        let aid = try XCTUnwrap(assignments().first)
        tick()
        XCTAssertEqual(assignments(), [aid])
        XCTAssertEqual(Naval.activeEscortRequests(r, nation: nation).filter { $0.targetProvId.optionalString == pid }.count, 1)
        let data = engine.save()
        let from = try XCTUnwrap(Naval.activeEscortRequests(r, nation: nation).first {
            $0.targetProvId.optionalString == pid
        }?.embarkProvId.optionalString)
        r.portControl.ports[from].occupierId = JS(owner)
        Naval.revise(r)
        XCTAssertFalse(Naval.activeEscortRequests(r, nation: nation).contains { $0.targetProvId.optionalString == pid })
        let restored = try NativeEngine(world: data)
        let rr = restored.run
        XCTAssertEqual(rr.regimes.campaignOrders[aid].targetId.optionalString, pid)
        rr.portControl.ports[pid].occupierId = JS(owner)
        Naval.revise(rr)
        OperationalAI.releaseInvalidPortOrders(rr, soa: WorldSoA.shared(for: rr), space: Armies.space(rr))
        XCTAssertTrue(rr.regimes.campaignOrders[aid].isNull)
        XCTAssertFalse(OperationalAI.activeTaskForces(rr, nationId: nation).contains { $0.targetProvinceId == pid })
        XCTAssertFalse(Naval.activeEscortRequests(rr, nation: nation).contains { $0.targetProvId.optionalString == pid })
    }

    func testNavalBlockadeBreakingAndIslandStrandedArmyRescue() throws {
        defer { cleanup() }
        let inputs = try loadInputsAndAtlas()
        let sc = try XCTUnwrap(HistoricalScenarios.scenario(id: "jiawu_1894"))

        var opt = NativeCreation.Options(
            seed: "v24-naval-rescue",
            template: "continents",
            count: sc.nations.count,
            cityCount: sc.provinceCount,
            relations: "historical",
            naming: "historical-names",
            cultures: []
        )
        opt.historicalScenario = sc
        opt.historicalRoute = "historical"
        let built = try NativeCreation.generate(opt, inputs: inputs, worldId: "v24-naval", runId: "run-v24-naval")
        let engine = try NativeEngine(created: built)
        engine.enableAppRules()
        let r = engine.run

        let sea = try XCTUnwrap(Naval.sea, "甲午风云应具备完整海洋与港口网络")
        let provs = r.world.provinces.asArray
        var provById = [String: JS]()
        for p in provs { provById[p.id.asString] = p }

        // 找出拥有至少 2 座同海域连通港口且已拥有舰队的国家（优先大日本帝国或清朝）
        var chosenNationId: String?
        var blockadedPort: Naval.Port?
        var friendlyFleet: JS?
        var enemyNationId: String?

        let nations = r.world.nations.asArray
        for nation in nations {
            let nid = nation.id.asString
            let myPorts = sea.ports.filter { provById[$0.provinceId]?.controller.asString == nid }
            let myFleets = Naval.fleets(r).filter { $0.nationId.asString == nid && $0.status.asString != "lost" }
            guard myPorts.count >= 2, let fl = myFleets.first else { continue }

            // 找一个与舰队当前海域同连通分量、且不在舰队脚下的己方港口作为被封锁孤岛/前线港
            let flRec = r.fleetPositions.records[fl.id.asString]
            let flFace = Armies.bridge.map { b in
                let loc = b.graph.location(b.travel(flRec))
                return b.graph.faces.indices.contains(loc.cell) ? Int(b.graph.faces[loc.cell]) : -1
            } ?? -1
            let comp = sea.component(flFace)
            let sameCompPorts = myPorts.filter { sea.component($0.node) == comp }
            guard let target = sameCompPorts.first(where: { $0.node != flFace }) ?? sameCompPorts.last,
                  sameCompPorts.count >= 2 else { continue }

            // 找一个已开战或可宣战的敌国
            let enemy = nations.first { other in
                let oid = other.id.asString
                return oid != nid && RunWindow.atWar(r, nid, oid)
            } ?? nations.first { $0.id.asString != nid }
            guard let enemy else { continue }

            chosenNationId = nid
            enemyNationId = enemy.id.asString
            blockadedPort = target
            friendlyFleet = fl
            break
        }

        let nid = try XCTUnwrap(chosenNationId, "应找到拥有多港与舰队的国家")
        let eid = try XCTUnwrap(enemyNationId)
        let targetPort = try XCTUnwrap(blockadedPort)
        let fl = try XCTUnwrap(friendlyFleet)
        let flId = fl.id.asString

        // 确保交战状态
        if !RunWindow.atWar(r, nid, eid) {
            if let ni = nations.firstIndex(where: { $0.id.asString == nid }),
               let ei = nations.firstIndex(where: { $0.id.asString == eid }) {
                _ = engine.politics(declare: true, ni, ei)
            }
        }
        XCTAssertTrue(RunWindow.atWar(r, nid, eid), "交战双方应处于战争状态")

        // 在被封锁港口所在州放置一支己方驻军，模拟大军受困港口
        if let myArmy = r.world.armies.asArray.first(where: { $0.nationId.asString == nid && $0.troops.asNumber > 0 }) {
            myArmy.provinceId = JS(targetPort.provinceId)
        }

        // 将目标己方港口设为正遭敌军封锁占领
        if r.portControl.isNull { r.portControl = .object() }
        if r.portControl.ports.isNull { r.portControl.ports = .object() }
        let portRec = JS.object()
        portRec.landOwnerId = JS(nid)
        portRec.occupierId = JS(eid)
        portRec.value = JS(40)
        r.portControl.ports[targetPort.provinceId] = portRec

        // 强化己方舰队至足以破封锁的满编满粮状态，并故意设为旧版战时静默的 `.patrol` 任务 + 非手动
        fl.ships = JS(18)
        fl.patrol = JS(true)
        fl.food = JS(max(fl.crew.asNumber * 80.0, 40_000.0))
        r.maritime.hulls[flId] = JS(1800.0)
        if !r.voyages.isNull && !r.voyages.manualFleets.isNull {
            r.voyages.manualFleets = .array(r.voyages.manualFleets.asArray.filter { $0.asString != flId })
        }
        if r.regimes.fleetMeta.isNull { r.regimes.fleetMeta = .object() }
        if r.regimes.fleetMeta[flId].isNull { r.regimes.fleetMeta[flId] = .object() }
        r.regimes.fleetMeta[flId].mission = JS("patrol")
        Naval.issue(r, flId, .halt)

        // 将主钟推进一个完整海军调度窗口，并将单舰调度钟推后，验证智能海军 AI 主动破除休眠立刻出击破封锁
        let nextWindowTick = max(r.clock.tick.asNumber, r.navalAutonomy.lastTick.asNumber) + 120
        r.clock.tick = JS(nextWindowTick)
        if !r.navalAutonomy.isNull && !r.navalAutonomy.fleets[flId].isNull {
            r.navalAutonomy.fleets[flId].nextTick = JS(nextWindowTick + 120)
            r.navalAutonomy.fleets[flId].assignedPortId = .null
        }

        Naval.issueAutonomous(r)

        let aiRec = r.fleetPositions.records[flId]
        XCTAssertEqual(aiRec.status.asString, "moving", "具备优势兵力的己方巡弋舰队在友军港口被封锁时应主动出击破封锁，不得袖手旁观")

        // 同时验证玩家端一键破封锁指令 `fleetBreakBlockade` 可用且下达成功
        Naval.issue(r, flId, .halt)
        let cmdRes = engine.fleetBreakBlockade(flId)
        XCTAssertTrue(cmdRes.ok, "fleetBreakBlockade 应成功派遣舰队破除封锁，实际反馈：\(cmdRes.reason)")
        XCTAssertEqual(r.fleetPositions.records[flId].status.asString, "moving")
    }

    func testEngineCacheDeterminismAndReplayParity() throws {
        defer { cleanup() }
        let inputs = try loadInputsAndAtlas()
        let sc = try XCTUnwrap(HistoricalScenarios.scenario(id: "jiawu_1894"))

        func runOnce() throws -> (GameState, GameState) {
            var opt = NativeCreation.Options(
                seed: "v24-det-seed",
                template: "continents",
                count: sc.nations.count,
                cityCount: sc.provinceCount,
                relations: "historical",
                naming: "historical-names",
                cultures: []
            )
            opt.historicalScenario = sc
            opt.historicalRoute = "historical"
            let built = try NativeCreation.generate(opt, inputs: inputs, worldId: "v24-det", runId: "run-v24-det")
            let engine = try NativeEngine(created: built)
            engine.enableAppRules()
            engine.advance(days: 10)
            let full = engine.gameState(includeLabels: false, slim: false)
            let slim = engine.gameState(includeLabels: false, slim: true)
            return (full, slim)
        }

        let (fullA, slimA) = try runOnce()
        let (fullB, slimB) = try runOnce()

        XCTAssertEqual(fullA.day, fullB.day)
        XCTAssertEqual(fullA.owners, fullB.owners, "两次同种子推演后疆域归属必须 100% 确定性一致")
        XCTAssertEqual(fullA.armies.count, fullB.armies.count)
        XCTAssertEqual(fullA.wars.count, fullB.wars.count)
        XCTAssertEqual(slimA.owners, slimB.owners)
    }
}
