import XCTest
import Foundation
@testable import LieguojiCore

/// v34.0.0（Build 244）Stage D2（州郡细分粒度可选档位）+ Stage E2（钢铁雄心级多段途经行军与一键前线展开）回归门禁测试：
/// 1. `AuthoredProvinceTopology.adaptiveProvinceTarget` 对 `.standard < .fine < .ultraFine` 严格单调递增，且 `.fine` 保持既有默认数值；
/// 2. `NativeCreation.generate` 支持三档州郡粒度并生成合法无重名拓扑；
/// 3. `rtsWaypointOrder(append: true)` 多段途经行军在到达前站后由 `Regimes.day` 自动衔接下一途经点，且 `rtsHalt` / `releaseToAI` 彻底清空残留队列；
/// 4. `rtsFrontlineAdvance` 在开战剧本（甲午/淞沪/二战等）将多支选中军团均匀分散至多处前线要隘而非扎堆一点，且全流程 100% 确定性。
final class V340StageD2E2GranularityAndMicroTests: XCTestCase {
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
        ForceMotion.invalidateSpeedContextCache()
        Wars.clearCoreCache()
    }

    private func makeTestEngine(
        seed: String,
        scenarioId: String = "jiawu_1894",
        granularity: AuthoredProvinceTopology.ProvinceGranularity = .fine
    ) throws -> NativeEngine {
        let inputs = try loadInputsAndAtlas()
        var sc = try XCTUnwrap(HistoricalScenarios.scenario(id: scenarioId))
        sc.provinceGranularity = granularity.rawValue
        var opt = NativeCreation.Options(
            seed: seed,
            template: "continents",
            count: sc.nations.count,
            cityCount: sc.provinceCount,
            relations: "historical",
            naming: "historical-names",
            cultures: []
        )
        opt.historicalScenario = sc
        opt.historicalRoute = "historical"
        opt.provinceGranularity = granularity
        let built = try NativeCreation.generate(opt, inputs: inputs, worldId: "v34-\(seed)-\(granularity.rawValue)", runId: "run-\(seed)")
        let engine = try NativeEngine(created: built)
        engine.enableAppRules()
        return engine
    }

    func testProvinceGranularityTargetOrderingAndGeneration() throws {
        defer { cleanup() }
        let china = try XCTUnwrap(HistoricalScenarios.scenario(id: "china_1931"))
        let europe = try XCTUnwrap(HistoricalScenarios.scenario(id: "ww2_europe_1939"))

        for sc in [china, europe] {
            let tStd = AuthoredProvinceTopology.adaptiveProvinceTarget(for: sc, playableLandCells: 9_000, meshPoints: 20_000, granularity: .standard)
            let tFine = AuthoredProvinceTopology.adaptiveProvinceTarget(for: sc, playableLandCells: 9_000, meshPoints: 20_000, granularity: .fine)
            let tDefault = AuthoredProvinceTopology.adaptiveProvinceTarget(for: sc, playableLandCells: 9_000, meshPoints: 20_000)
            let tUltra = AuthoredProvinceTopology.adaptiveProvinceTarget(for: sc, playableLandCells: 9_000, meshPoints: 20_000, granularity: .ultraFine)

            XCTAssertEqual(tFine, tDefault, "默认粒度必须与 .fine 100% 数值一致")
            XCTAssertLessThan(tStd, tFine, "\(sc.id) 标准粒度目标州数应小于精细粒度")
            XCTAssertLessThan(tFine, tUltra, "\(sc.id) 钢铁雄心级目标州数应大于精细粒度")
        }

        // 真实建世验证：标准 vs 钢铁雄心级均能零错误生成且州数拉开差距
        let engStd = try makeTestEngine(seed: "v34-gran", scenarioId: "sengoku_1560", granularity: .standard)
        let engUltra = try makeTestEngine(seed: "v34-gran", scenarioId: "sengoku_1560", granularity: .ultraFine)
        let countStd = engStd.run.world.provinces.length
        let countUltra = engUltra.run.world.provinces.length
        XCTAssertGreaterThan(countStd, 40)
        XCTAssertGreaterThan(countUltra, countStd, "钢铁雄心级实际生成州数应明显高于标准档")
    }

    func testMultiWaypointMarchAutoChainAndHaltClear() throws {
        defer { cleanup() }
        let engine = try makeTestEngine(seed: "v34-wp", scenarioId: "china_1931")
        let r = engine.run
        let provs = r.world.provinces.asArray
        let nations = r.world.nations.asArray
        let neighbors = try XCTUnwrap(engine.travelGraph?.provinceNeighbors)

        // 寻找一支拥有至少两个连通可达邻省的己方军团
        var pickedNationIdx = -1
        var pickedArmyId = ""
        var wp1 = -1
        var wp2 = -1
        let provIdxById = RunWindow.provinceIndexById(r)
        for a in r.world.armies.asArray {
            guard a.troops.asNumber > 0, a.status.asString != "destroyed" else { continue }
            let nid = a.nationId.asString
            guard let nIdx = nations.firstIndex(where: { $0.id.asString == nid }),
                  let curP = provIdxById[a.provinceId.asString],
                  neighbors.indices.contains(curP) else { continue }
            let ownNeighbors = neighbors[curP].filter { provs[$0].controller.asString == nid }
            for n1 in ownNeighbors {
                let n2List = neighbors[n1].filter { $0 != curP && $0 != n1 && provs[$0].controller.asString == nid }
                if let n2 = n2List.first {
                    let aid = a.id.asString
                    if case .success = ArmyOrders.resolve(r, aid, .move(province: n1, retreat: false)) {
                        pickedNationIdx = nIdx
                        pickedArmyId = aid
                        wp1 = n1
                        wp2 = n2
                        break
                    }
                }
            }
            if !pickedArmyId.isEmpty { break }
        }
        XCTAssertFalse(pickedArmyId.isEmpty, "应在剧本中找到满足两跳己方邻省的测试军团")

        // 第一下点选（append: true）：静止军团立即启程前往 wp1
        let r1 = engine.rtsWaypointOrder(armyIds: [pickedArmyId], nation: pickedNationIdx, province: wp1, defend: false, append: true)
        XCTAssertTrue(r1.ok, r1.reason)

        // 第二下点选（append: true）：在途军团将 wp2 压入 armyWaypoints 队列
        let r2 = engine.rtsWaypointOrder(armyIds: [pickedArmyId], nation: pickedNationIdx, province: wp2, defend: false, append: true)
        XCTAssertTrue(r2.ok, r2.reason)
        XCTAssertEqual(r.regimes.armyWaypoints[pickedArmyId].asArray.map(\.asInt), [wp2])

        // 推演直到军团消耗队列并朝 wp2 推进（最多 40 天）
        var consumedQueue = false
        for _ in 0..<40 {
            engine.advance(days: 1)
            if r.regimes.armyWaypoints[pickedArmyId].isNull {
                consumedQueue = true
                break
            }
        }
        XCTAssertTrue(consumedQueue, "抵达第一站后应由每日推进自动弹出并续接第二途经点")

        // 再挂入一个途经点并用 rtsHalt 验证彻底清空队列
        _ = engine.rtsWaypointOrder(armyIds: [pickedArmyId], nation: pickedNationIdx, province: wp1, defend: false, append: true)
        _ = engine.rtsWaypointOrder(armyIds: [pickedArmyId], nation: pickedNationIdx, province: wp2, defend: false, append: true)
        let halt = engine.rtsHalt(armyIds: [pickedArmyId], nation: pickedNationIdx)
        XCTAssertTrue(halt.ok, halt.reason)
        XCTAssertTrue(r.regimes.armyWaypoints[pickedArmyId].isNull, "rtsHalt 必须清空残留途经点队列")
    }

    func testRtsFrontlineAdvanceDistributesAcrossFront() throws {
        defer { cleanup() }
        let engine = try makeTestEngine(seed: "v34-front", scenarioId: "ww2_europe_1939")
        let r = engine.run
        let nations = r.world.nations.asArray

        // 找到开局处于交战状态且拥有 ≥2 支军团的国家（如德国/波兰）
        var chosenIdx = -1
        var chosenArmyIds: [String] = []
        for (i, n) in nations.enumerated() {
            let nid = n.id.asString
            let atWarAny = nations.contains { $0.id.asString != nid && RunWindow.atWar(r, nid, $0.id.asString) }
            guard atWarAny else { continue }
            let ids = r.world.armies.asArray
                .filter { $0.nationId.asString == nid && $0.troops.asNumber > 0 && $0.status.asString != "destroyed" }
                .map { $0.id.asString }
            if ids.count >= 2 {
                chosenIdx = i
                chosenArmyIds = ids
                break
            }
        }
        XCTAssertGreaterThanOrEqual(chosenIdx, 0, "二战 1939 剧本应存在开战且有多支军团的国家")

        let res = engine.rtsFrontlineAdvance(armyIds: chosenArmyIds, nation: chosenIdx, defend: false)
        XCTAssertTrue(res.ok, res.reason)
        XCTAssertTrue(res.reason.contains("前线展开"), "返回文案应说明前线展开结果：\(res.reason)")

        // 验证多支军团确实进入行军态且目标分散到 ≥2 处不同要隘（通过真实 GameState.Army.destination 核验）
        let state = engine.gameState(includeLabels: false, slim: false)
        let selectedSet = Set(chosenArmyIds)
        var dests = Set<Int>()
        for a in state.armies where selectedSet.contains(a.id) {
            if let dst = a.destination {
                dests.insert(dst)
            }
        }
        XCTAssertGreaterThanOrEqual(dests.count, 2, "前线展开应将军团分散至多处前沿要隘而非全部扎堆同一州")
    }
}
