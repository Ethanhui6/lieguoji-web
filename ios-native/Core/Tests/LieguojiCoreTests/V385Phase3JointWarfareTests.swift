import XCTest
import Foundation
@testable import LieguojiCore

/// v38.5.2（Phase 3）立体战争核心回归验证套件：
/// 1. 战略海区制海权（0–100%）、特遣舰队状态机（受损自动返坞维修、修满复出）；
/// 2. 五阶段海战结算（航母先手空袭、无反潜屏护主力舰遭潜艇重创 vs 高驱逐屏护压制潜艇）；
/// 3. 四步两栖登陆闭环（海军集结夺制海 → 出发港登船 → 护航航渡+岸轰 → 抢滩与海上补给；无制海/无舰队必遭阻断或重创）；
/// 4. 实体空军体系（古代关闭、不列颠空战雷达链+战斗机拦截轰炸机、CAS 支援、战略轰炸、真实伞兵空降 60% 制空权与运输机硬门槛）；
/// 5. 三层通用战区 AI（正面少量步兵牵制 Lv.9 马奇诺 + 装甲主力绕道低防翼侧 Schwerpunkt + 钳形合围颈部 + 突出部口袋预警有序后撤 + 跨海联合前置判定）。
final class V385Phase3JointWarfareTests: XCTestCase {

    // MARK: - 1. Sea Zone Control & Task Force FSM

    func testSeaZoneControlAndTaskForceRepairFSM() throws {
        XCTAssertEqual(SeaZoneControl.zoneId(forLon: 123.5, lat: 31.2), "east_china_sea")
        XCTAssertEqual(SeaZoneControl.zoneId(forLon: -1.2, lat: 50.1), "english_channel")

        let jpnFleet = SeaZoneControl.TaskForceInput(
            fleetId: "f-jpn-3", nationId: "japan", zoneId: "east_china_sea",
            state: .stagingAmphibious,
            composition: .init(carriers: 2, battleships: 3, cruisersDestroyers: 8, submarines: 4),
            hullRatio: 0.95, foodRatio: 0.90, admiralBonusPct: 18, navTech: 4
        )
        let rocFleet = SeaZoneControl.TaskForceInput(
            fleetId: "f-roc-1", nationId: "roc", zoneId: "east_china_sea",
            state: .patrol,
            composition: .init(carriers: 0, battleships: 0, cruisersDestroyers: 3, submarines: 0),
            hullRatio: 0.85, foodRatio: 0.80, admiralBonusPct: 8, navTech: 2
        )
        let refittingFleet = SeaZoneControl.TaskForceInput(
            fleetId: "f-roc-repair", nationId: "roc", zoneId: "east_china_sea",
            state: .repairing,
            composition: .init(carriers: 4, battleships: 6, cruisersDestroyers: 12),
            hullRatio: 0.30, foodRatio: 0.50
        )

        let zones = SeaZoneControl.evaluateZones(taskForces: [jpnFleet, rocFleet, refittingFleet])
        let ecs = try XCTUnwrap(zones["east_china_sea"])
        XCTAssertEqual(ecs.dominantNationId, "japan", "在坞维修舰队不应贡献制海权，日军第三舰队应主导东海")
        XCTAssertGreaterThan(ecs.coalitionControl(nations: ["japan"]), 0.75)

        // 状态机：受损 < 42% 触发返坞，抵港转维修，修满 >= 88% 复出巡弋
        let s1 = SeaZoneControl.stepTaskForceState(current: .patrol, desiredActive: .patrol, hullRatio: 0.38, foodRatio: 0.80, atFriendlyPort: false)
        XCTAssertEqual(s1, .returningToDock)
        let s2 = SeaZoneControl.stepTaskForceState(current: s1, desiredActive: .patrol, hullRatio: 0.38, foodRatio: 0.80, atFriendlyPort: true)
        XCTAssertEqual(s2, .repairing)
        let s3 = SeaZoneControl.stepTaskForceState(current: s2, desiredActive: .patrol, hullRatio: 0.72, foodRatio: 0.90, atFriendlyPort: true)
        XCTAssertEqual(s3, .repairing)
        let s4 = SeaZoneControl.stepTaskForceState(current: s3, desiredActive: .patrol, hullRatio: 0.92, foodRatio: 0.90, atFriendlyPort: true)
        XCTAssertEqual(s4, .patrol)
    }

    // MARK: - 2. Phased Naval Battle (Carrier First-Strike & Submarine Screening)

    func testPhasedNavalBattleCarrierAdvantageAndASWScreen() {
        let carrierGroup = SeaZoneControl.BattleSideInput(
            nationId: "us",
            composition: .init(carriers: 4, battleships: 2, cruisersDestroyers: 12, submarines: 4),
            navTech: 4, admiralBonusPct: 15, airSuperiorityShare: 0.75, hasRadar: true, era: .ww2
        )
        let gunlineOnly = SeaZoneControl.BattleSideInput(
            nationId: "enemy",
            composition: .init(carriers: 0, battleships: 4, cruisersDestroyers: 2, submarines: 0),
            navTech: 3, admiralBonusPct: 5, airSuperiorityShare: 0.25, hasRadar: false, era: .ww2
        )
        let res = SeaZoneControl.resolvePhasedBattle(sideA: carrierGroup, sideB: gunlineOnly)
        XCTAssertEqual(res.winnerNationId, "us", "拥有雷达、制空、航母与完整反潜驱逐屏护的特混舰队应击败无屏护战列舰群")
        XCTAssertTrue(res.phases.contains(where: { $0.phase == "舰载机空袭" }))
        XCTAssertTrue(res.phases.contains(where: { $0.phase == "鱼雷与反潜" }))
        XCTAssertGreaterThan(res.lostShipsB, res.lostShipsA)
    }

    // MARK: - 3. Four-Step Amphibious Operation Loop

    func testFourStepAmphibiousLoopAndLowSeaControlBlock() {
        // A. 正常完整四步闭环（如 1937 淞沪日军第三舰队护航登陆）
        var op = SeaZoneControl.AmphibiousOperation(
            id: "op-shanghai",
            attackerNationId: "japan",
            defenderNationId: "roc",
            embarkPortProvinceId: "p-nagasaki",
            targetProvinceId: "p-shanghai",
            seaZoneId: "east_china_sea",
            armyIds: ["a-1"],
            escortFleetIds: ["f-jpn-3"],
            requiredSeaControl: 0.55
        )
        // 制海不足时留在集结阶段，不得直接登船空降
        let waitOut = SeaZoneControl.stepAmphibious(&op, attackerSeaControl: 0.40, activeEscortCapitalShips: 4, embarkPortFriendlyAndOpen: true, targetCaptured: false)
        XCTAssertEqual(waitOut.phase, .navalStaging)

        // 夺取东海 80% 制海权 → 进登船阶段
        let embarkStart = SeaZoneControl.stepAmphibious(&op, attackerSeaControl: 0.80, activeEscortCapitalShips: 4, embarkPortFriendlyAndOpen: true, targetCaptured: false)
        XCTAssertEqual(embarkStart.phase, .embarking)
        for _ in 0..<4 {
            _ = SeaZoneControl.stepAmphibious(&op, attackerSeaControl: 0.80, activeEscortCapitalShips: 4, embarkPortFriendlyAndOpen: true, targetCaptured: false)
        }
        XCTAssertEqual(op.phase, .crossingAndBombardment)

        // 航渡中途提供舰炮岸轰且无截杀损耗
        let cross = SeaZoneControl.stepAmphibious(&op, attackerSeaControl: 0.80, activeEscortCapitalShips: 4, embarkPortFriendlyAndOpen: true, targetCaptured: false)
        XCTAssertEqual(cross.seaAttritionRatio, 0, accuracy: 1e-6)
        XCTAssertGreaterThan(cross.fortSuppression, 0.15)

        // 完成抢滩进入滩头阵地
        _ = SeaZoneControl.stepAmphibious(&op, attackerSeaControl: 0.80, activeEscortCapitalShips: 4, embarkPortFriendlyAndOpen: true, targetCaptured: false)
        _ = SeaZoneControl.stepAmphibious(&op, attackerSeaControl: 0.80, activeEscortCapitalShips: 4, embarkPortFriendlyAndOpen: true, targetCaptured: false)
        XCTAssertEqual(op.phase, .beachheadAssault)

        // 若敌方中途反夺制海权，滩头海上补给线断裂且干粮倒计时下降
        let beforeDays = op.beachheadSupplyDays
        let cut = SeaZoneControl.stepAmphibious(&op, attackerSeaControl: 0.15, activeEscortCapitalShips: 0, embarkPortFriendlyAndOpen: true, targetCaptured: false)
        XCTAssertFalse(cut.seaSupplyIntact)
        XCTAssertEqual(op.beachheadSupplyDays, beforeDays - 1)

        // B. 丧失护航舰队时，两栖行动在等待期后自动中止
        var doomed = SeaZoneControl.AmphibiousOperation(
            id: "op-sealion-fail",
            attackerNationId: "germany",
            defenderNationId: "uk",
            embarkPortProvinceId: "p-calais",
            targetProvinceId: "p-dover",
            seaZoneId: "english_channel",
            armyIds: ["a-de"],
            escortFleetIds: []
        )
        for _ in 0..<12 {
            _ = SeaZoneControl.stepAmphibious(&doomed, attackerSeaControl: 0.05, activeEscortCapitalShips: 0, embarkPortFriendlyAndOpen: true, targetCaptured: false)
        }
        XCTAssertEqual(doomed.phase, .aborted, "无护航舰队与制海权时，海狮登陆必须中止而非凭空空降")
    }

    // MARK: - 4. Entity Air Force (Battle of Britain Radar Intercept & Real Airborne Gate)

    func testEntityAirForceEraGateRadarInterceptAndAirborneDrop() {
        XCTAssertFalse(AirForceKernel.isAirWarfareEnabled(era: .medieval))
        XCTAssertFalse(AirForceKernel.isAirWarfareEnabled(era: .gunpowder))
        XCTAssertTrue(AirForceKernel.isAirWarfareEnabled(era: .ww1))
        XCTAssertTrue(AirForceKernel.isAirWarfareEnabled(era: .ww2))

        // 不列颠空战场景：英国 Chain Home 3 级雷达 + 4 级高炮 + 战斗机联队拦截德军轰炸机群
        var luftwaffe = [
            AirForceKernel.AirWing(id: "lw-f1", nationId: "germany", name: "JG-26", homeProvinceId: "p-calais", type: .fighter, aircraft: 40, mission: .airSuperiority),
            AirForceKernel.AirWing(id: "lw-b1", nationId: "germany", name: "KG-1", homeProvinceId: "p-calais", type: .strategicBomber, aircraft: 60, maxAircraft: 80, mission: .strategicBombing),
            AirForceKernel.AirWing(id: "lw-c1", nationId: "germany", name: "StG-1", homeProvinceId: "p-calais", type: .cas, aircraft: 35, mission: .closeAirSupport),
        ]
        var raf = [
            AirForceKernel.AirWing(id: "raf-f1", nationId: "uk", name: "No.11 Group", homeProvinceId: "p-london", type: .fighter, aircraft: 55, maxAircraft: 60, mission: .airSuperiority),
        ]
        let londonNoRadar = AirForceKernel.AirbaseState(provinceId: "p-london", level: 4, aaLevel: 1, radarLevel: 0)
        let londonChainHome = AirForceKernel.AirbaseState(provinceId: "p-london", level: 4, aaLevel: 4, radarLevel: 3)

        var lwNoR = luftwaffe, rafNoR = raf
        let repNoRadar = AirForceKernel.resolveAirZone(
            zoneId: "south_england", era: .ww2, attackerNationId: "germany", defenderNationId: "uk",
            attackerWings: &lwNoR, defenderWings: &rafNoR, defenderBase: londonNoRadar
        )
        let repWithRadar = AirForceKernel.resolveAirZone(
            zoneId: "south_england", era: .ww2, attackerNationId: "germany", defenderNationId: "uk",
            attackerWings: &luftwaffe, defenderWings: &raf, defenderBase: londonChainHome
        )
        XCTAssertGreaterThan(repWithRadar.defenderSuperiority, repNoRadar.defenderSuperiority, "预警雷达链必须显著提升本土防空制空权")
        XCTAssertGreaterThan(repWithRadar.attackerBomberLosses, repNoRadar.attackerBomberLosses, "雷达+高炮应击落更多突防轰炸机")
        XCTAssertLessThan(repWithRadar.strategicICDamageToDefender, repNoRadar.strategicICDamageToDefender)

        // 真实伞兵空降硬门槛校验
        let transports = [
            AirForceKernel.AirWing(id: "tr-1", nationId: "allies", name: "IX TCC", homeProvinceId: "p-dover", type: .transport, aircraft: 28, mission: .airborneDrop)
        ]
        let coords = ["p-dover": (x: 200.0, y: 200.0)]
        let deniedLowAir = AirForceKernel.validateAirborneDrop(
            era: .ww2, transportWings: transports, baseCoords: coords, targetX: 280, targetY: 230,
            localAirSuperiority: 0.42, defenderAALevel: 2, techLevel: 3
        )
        XCTAssertFalse(deniedLowAir.allowed, "制空权不足 60% 时严禁发动伞兵空降")

        let deniedOutOfRange = AirForceKernel.validateAirborneDrop(
            era: .ww2, transportWings: transports, baseCoords: coords, targetX: 900, targetY: 230,
            localAirSuperiority: 0.85, defenderAALevel: 1, techLevel: 3
        )
        XCTAssertFalse(deniedOutOfRange.allowed, "超出运输机航程时严禁空降")

        let okDrop = AirForceKernel.validateAirborneDrop(
            era: .ww2, transportWings: transports, baseCoords: coords, targetX: 280, targetY: 230,
            localAirSuperiority: 0.78, defenderAALevel: 2, techLevel: 3
        )
        XCTAssertTrue(okDrop.allowed)
        XCTAssertEqual(okDrop.initialSupplyDays, 7)
    }

    // MARK: - 5. Three-Tier Theater Command AI (Pin Maginot, Schwerpunkt Flank, Pocket Retreat, Joint Gate)

    func testTheaterCommandAIPinsMaginotFocusesArmorOnFlankAndRetreatsPocket() {
        // 0(德·萨尔, 邻1马奇诺)  1(法·斯特拉斯堡 Lv.9 超级要塞)
        // 2(德·科隆, 邻3比荷卢)  3(比·阿登 Lv.1 平原突破口, 邻4)  4(法·敦刻尔克 驻敌军, 仅邻3 -> 拿下3可合围!)
        // 5(德·突出部, 仅1友邻6, 遭7/8敌重兵包夹)  6(德·安全后方, 邻0/2/5)
        let provs: [TheaterCommandAI.ProvinceSnapshot] = [
            .init(index: 0, ownerNationId: "de", x: 100, y: 80, neighbors: [1, 6]),
            .init(index: 1, ownerNationId: "fr", defenseLevel: 9.0, x: 70, y: 80, neighbors: [0, 4], enemyTroops: 30000),
            .init(index: 2, ownerNationId: "de", x: 100, y: 30, neighbors: [3, 6]),
            .init(index: 3, ownerNationId: "be", defenseLevel: 1.0, x: 70, y: 30, neighbors: [2, 4], enemyTroops: 8000),
            .init(index: 4, ownerNationId: "fr", defenseLevel: 1.5, x: 40, y: 30, neighbors: [3], enemyTroops: 22000),
            .init(index: 5, ownerNationId: "de", supplied: false, x: 55, y: 120, neighbors: [6, 7, 8], friendlyTroops: 9000),
            .init(index: 6, ownerNationId: "de", supplied: true, x: 120, y: 60, neighbors: [0, 2, 5]),
            .init(index: 7, ownerNationId: "fr", defenseLevel: 7.0, x: 35, y: 120, neighbors: [5], enemyTroops: 18000),
            .init(index: 8, ownerNationId: "fr", defenseLevel: 7.0, x: 55, y: 145, neighbors: [5], enemyTroops: 18000),
        ]
        let armies: [TheaterCommandAI.ArmySnapshot] = [
            .init(id: "inf-pin", provinceIndex: 0, troops: 18000, isFast: false),
            .init(id: "inf-2", provinceIndex: 2, troops: 20000, isFast: false),
            .init(id: "inf-3", provinceIndex: 6, troops: 20000, isFast: false),
            .init(id: "panzer-19", provinceIndex: 2, troops: 25000, isFast: true),
            .init(id: "panzer-7", provinceIndex: 0, troops: 22000, isFast: true),
            .init(id: "salient-unit", provinceIndex: 5, troops: 9000, isFast: false, supplies: 22),
        ]

        let plan = TheaterCommandAI.buildTheaterPlan(
            nationId: "de",
            enemyNations: ["fr", "be"],
            provinces: provs,
            armies: armies
        )
        XCTAssertEqual(plan.borderClasses[1], .superFortress)
        XCTAssertEqual(plan.borderClasses[3], .openBreach)
        XCTAssertEqual(plan.primaryBreachProvince, 3, "最佳突破口必须选低防阿登(3)而非 Lv.9 马奇诺(1)")
        XCTAssertTrue(plan.encirclementPinchProvinces.contains(3), "拿下阿登(3)可孤立敦刻尔克(4)敌军，应识别为钳形合围颈部")

        let byId = Dictionary(uniqueKeysWithValues: plan.orders.map { ($0.armyId, $0) })
        // 突出部濒危师必须有序后撤至 6 号安全补给州
        XCTAssertEqual(byId["salient-unit"]?.kind, .retreatToSupply)
        XCTAssertEqual(byId["salient-unit"]?.targetProvince, 6)

        // 两个装甲师绝不正面强撞马奇诺(1)，全部投入低防侧翼(3)穿插合围！
        XCTAssertEqual(byId["panzer-19"]?.targetProvince, 3)
        XCTAssertEqual(byId["panzer-7"]?.targetProvince, 3)
        XCTAssertNotEqual(byId["panzer-19"]?.targetProvince, 1)

        // 步兵在己方边境(0)牵制马奇诺而非撞墙
        XCTAssertEqual(byId["inf-pin"]?.kind, .pinFortress)
        XCTAssertEqual(byId["inf-pin"]?.targetProvince, 0)

        // 跨海联合特遣前置判定：无制海或二战缺制空均暂缓登船
        let blocked = TheaterCommandAI.evaluateJointOverseasPrerequisites(
            seaZoneId: "english_channel", targetProvince: 10,
            attackerSeaControl: 0.30, attackerAirSuperiority: 0.35, era: .ww2, hasActiveEscortFleet: true
        )
        XCTAssertFalse(blocked.readyToEmbark)
        XCTAssertEqual(blocked.needSeaControlZoneId, "english_channel")
        XCTAssertEqual(blocked.needAirSuperiorityProvince, 10)

        let ready = TheaterCommandAI.evaluateJointOverseasPrerequisites(
            seaZoneId: "east_china_sea", targetProvince: 12,
            attackerSeaControl: 0.78, attackerAirSuperiority: 0.65, era: .ww2, hasActiveEscortFleet: true
        )
        XCTAssertTrue(ready.readyToEmbark)
    }
}
