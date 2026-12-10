import XCTest
import Foundation
@testable import LieguojiCore

/// v39.3.8 军队推演性能优化与逐位确定性回归套件：
/// 1. 验证 `TheaterCommandAI` 稠密连续索引零字典快路径（`0..<P`）与稀疏索引路径产出 100% 同构一致的战区方案与史实战役权重；
/// 2. 验证 `evaluateHistoricalCampaignObjectivesFast` 预匹配索引与全量扫描 100% 一致；
/// 3. 验证多国交战 20 日全链路（`ContactMotion` 零分配子步、`ArmyOrders` 海区战力缓存、`OperationalAI` 单日共享快照、`Armies.consolidateCorps` 整编）双开局 100% 逐位确定性。
final class V3938ArmyPerfAndDeterminismTests: XCTestCase {

    private func cleanup() {
        Session.uninstall()
        UnitKinds.enabled = false
        DeclarationEngine.temper = nil
        DeclarationEngine.pact = nil
        DeclarationEngine.stance = nil
        ArmyAutonomy.temper = nil
        ArmyOrders.clearWarPlanCache()
    }

    func testTheaterCommandDenseVsSparseAndPrematchedIdentical() {
        // 稠密索引 0..<6：含超级要塞(2)、低防翼侧布鲁塞尔(3)、合围口袋敌军(4)、敌都巴黎(5)与己方突出部濒危军团(1)
        let denseProvs: [TheaterCommandAI.ProvinceSnapshot] = [
            .init(index: 0, ownerNationId: "germany_1939", defenseLevel: 2.0, isCapital: true, supplied: true, x: 0, y: 10, neighbors: [1]),
            .init(index: 1, ownerNationId: "germany_1939", defenseLevel: 1.5, supplied: false, x: 10, y: 10, neighbors: [0, 2, 3], friendlyTroops: 6_000),
            .init(index: 2, ownerNationId: "france_1939", defenseLevel: 7.5, supplied: true, x: 20, y: 5, neighbors: [1, 4, 5], enemyTroops: 12_000),
            .init(index: 3, ownerNationId: "france_1939", defenseLevel: 1.2, supplied: true, x: 20, y: 18, neighbors: [1, 4, 5], enemyTroops: 4_000),
            .init(index: 4, ownerNationId: "france_1939", defenseLevel: 1.5, supplied: true, x: 30, y: 10, neighbors: [2, 3], enemyTroops: 8_000),
            .init(index: 5, ownerNationId: "france_1939", defenseLevel: 2.0, isCapital: true, supplied: true, x: 35, y: 18, neighbors: [2, 3], enemyTroops: 5_000),
        ]
        let denseNames = [0: "柏林", 1: "莱茵", 2: "梅斯", 3: "布鲁塞尔", 4: "色当", 5: "巴黎"]
        let denseArmies: [TheaterCommandAI.ArmySnapshot] = [
            .init(id: "a-retreat", provinceIndex: 1, troops: 5_000, isFast: false, morale: 70, supplies: 20),
            .init(id: "a-inf", provinceIndex: 0, troops: 14_000, isFast: false, morale: 85, supplies: 90),
            .init(id: "a-panzer", provinceIndex: 0, troops: 18_000, isFast: true, morale: 90, supplies: 95),
        ]

        // 等价稀疏映射：idx -> (idx + 1) * 10
        let mapIdx: (Int) -> Int = { ($0 + 1) * 10 }
        let sparseProvs: [TheaterCommandAI.ProvinceSnapshot] = denseProvs.map { p in
            .init(
                index: mapIdx(p.index),
                ownerNationId: p.ownerNationId,
                defenseLevel: p.defenseLevel,
                isMountain: p.isMountain,
                hasMajorRiver: p.hasMajorRiver,
                isCapital: p.isCapital,
                isPort: p.isPort,
                supplied: p.supplied,
                x: p.x,
                y: p.y,
                neighbors: p.neighbors.map(mapIdx),
                enemyTroops: p.enemyTroops,
                friendlyTroops: p.friendlyTroops
            )
        }
        var sparseNames = [Int: String]()
        for (k, v) in denseNames { sparseNames[mapIdx(k)] = v }
        let sparseArmies: [TheaterCommandAI.ArmySnapshot] = denseArmies.map { a in
            .init(id: a.id, provinceIndex: mapIdx(a.provinceIndex), troops: a.troops, isFast: a.isFast, isArtillery: a.isArtillery, morale: a.morale, supplies: a.supplies)
        }

        let denseBoosts = TheaterCommandAI.evaluateHistoricalCampaignObjectives(
            nationId: "germany_1939",
            day: 45,
            enemyNations: ["france_1939"],
            provinces: denseProvs,
            provinceNames: denseNames
        )
        let sparseBoosts = TheaterCommandAI.evaluateHistoricalCampaignObjectives(
            nationId: "germany_1939",
            day: 45,
            enemyNations: ["france_1939"],
            provinces: sparseProvs,
            provinceNames: sparseNames
        )
        XCTAssertEqual(denseBoosts.count, sparseBoosts.count)
        for (k, v) in denseBoosts {
            XCTAssertEqual(sparseBoosts[mapIdx(k)] ?? -1, v, accuracy: 1e-9)
        }

        // 预匹配快路径与全量扫描必须逐项一致
        var prematched = [String: [Int]]()
        for p in denseProvs {
            guard let name = denseNames[p.index] else { continue }
            for obj in TheaterCommandAI.historicalCampaignCatalog where obj.targetKeywords.contains(where: { name.contains($0) }) {
                prematched[obj.id, default: []].append(p.index)
            }
        }
        let fastBoosts = TheaterCommandAI.evaluateHistoricalCampaignObjectivesFast(
            nationId: "germany_1939",
            day: 45,
            enemyNations: ["france_1939"],
            provinces: denseProvs,
            provinceNames: denseNames,
            prematchedProvs: prematched
        )
        XCTAssertEqual(fastBoosts, denseBoosts)

        let densePlan = TheaterCommandAI.buildTheaterPlan(
            nationId: "germany_1939",
            enemyNations: ["france_1939"],
            provinces: denseProvs,
            armies: denseArmies,
            campaignPriorityProvinces: denseBoosts
        )
        let sparsePlan = TheaterCommandAI.buildTheaterPlan(
            nationId: "germany_1939",
            enemyNations: ["france_1939"],
            provinces: sparseProvs,
            armies: sparseArmies,
            campaignPriorityProvinces: sparseBoosts
        )

        XCTAssertEqual(densePlan.primaryBreachProvince.map(mapIdx), sparsePlan.primaryBreachProvince)
        XCTAssertEqual(densePlan.encirclementPinchProvinces.map(mapIdx), sparsePlan.encirclementPinchProvinces)
        XCTAssertEqual(densePlan.orders.count, sparsePlan.orders.count)
        for (dOrd, sOrd) in zip(densePlan.orders, sparsePlan.orders) {
            XCTAssertEqual(dOrd.armyId, sOrd.armyId)
            XCTAssertEqual(dOrd.kind, sOrd.kind)
            XCTAssertEqual(mapIdx(dOrd.targetProvince), sOrd.targetProvince)
        }
        XCTAssertEqual(densePlan.orders.first(where: { $0.armyId == "a-retreat" })?.kind, .retreatToSupply)
        XCTAssertEqual(densePlan.orders.first(where: { $0.armyId == "a-panzer" })?.targetProvince, 3)
    }

    func testMultiNationWarSimulationDeterminism() throws {
        defer { cleanup() }
        let inputs = try NativeCreationTests.inputs()
        func runOnce() throws -> (day: Int, owners: [String], totalTroops: Int, armyCount: Int, theaterJSON: Data) {
            var opt = NativeCreation.Options(seed: "v3938-army-perf-det", template: "continents", count: 10, cityCount: 110)
            opt.organicBorders = true
            opt.realisticGeography = true
            let built = try NativeCreation.generate(opt, inputs: inputs, worldId: "w-v3938", runId: "r-v3938", deferStaticsEncoding: true)
            let engine = try NativeEngine(created: built)
            engine.enableAppRules()
            // 令相邻大国立即进入战时，充分驱动 ContactMotion / ArmyOrders / OperationalAI / TheaterCommandAI / consolidateCorps
            let r = engine.run
            if r.world.nations.length >= 4 {
                _ = engine.politics(declare: true, 0, 1)
                _ = engine.politics(declare: true, 2, 3)
            }
            engine.advance(days: 20)
            let owners = r.world.provinces.asArray.map { $0.fieldString("controller") }
            var troops = 0
            var live = 0
            for a in r.world.armies.asArray where a.fieldNumber("troops") > 0 && a.fieldString("status") != "destroyed" {
                troops += Int(a.fieldNumber("troops").rounded())
                live += 1
            }
            let theaterJSON = r.regimes.theaterPlans.jsonData()
            return (r.world.day.asInt, owners, troops, live, theaterJSON)
        }

        let first = try runOnce()
        cleanup()
        let second = try runOnce()

        XCTAssertEqual(first.day, second.day)
        XCTAssertEqual(first.owners, second.owners)
        XCTAssertEqual(first.totalTroops, second.totalTroops)
        XCTAssertEqual(first.armyCount, second.armyCount)
        XCTAssertEqual(first.theaterJSON, second.theaterJSON)
        XCTAssertGreaterThan(first.armyCount, 0)
    }
}
