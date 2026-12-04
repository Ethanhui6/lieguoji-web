import XCTest
import Foundation
@testable import LieguojiCore

/// v29.0.0（Build 238）Stage G 性能深化回归门禁测试：
/// 1. `NativeView` 零构造内联 `ArmyViewStaticKey` 比对 + 静止本国驻军数值增量修补（`troops`/`full`/`morale`/`supplies`/`effectivePower`/`supplyState`，含跨 `rawSupply < 22` 阈值与 `seaSupplyCut` 断补），冷热全字段 100% 逐一相等；
/// 2. `Wars.reconcileCore` 按世界与国别增量缓存（领土易主与迁都时精准局部重算，其余国家跳过 BFS），热缓存与清空缓存冷算结果 100% 一致；
/// 3. `Nobility.advance` 真惰性按性别分桶婚配池、`Combat.ContactMotion` `enteredHostileArea` 过滤、`ForceBridge.travelLocked` 指针快路径与 `Armies.muster` 预计算 `create` 路径在 31 日双局（不经中间 `cleanup()`）保持 100% 确定性重放一致。
final class V290StageGPerformanceTests: XCTestCase {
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

    private func makeTestEngine(seed: String, scenarioId: String = "jiawu_1894") throws -> NativeEngine {
        let inputs = try loadInputsAndAtlas()
        let sc = try XCTUnwrap(HistoricalScenarios.scenario(id: scenarioId))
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
        let built = try NativeCreation.generate(opt, inputs: inputs, worldId: "v29-\(seed)", runId: "run-\(seed)")
        let engine = try NativeEngine(created: built)
        engine.enableAppRules()
        return engine
    }

    func testArmyViewNumericDeltaPatchParity() throws {
        defer { cleanup() }
        let engine = try makeTestEngine(seed: "v29-delta-patch")
        for _ in 0..<5 {
            engine.advance(days: 1)
            _ = engine.gameState(includeLabels: false, slim: false)
        }
        let baseline = engine.gameState(includeLabels: false, slim: false)
        let targetId = try XCTUnwrap(
            baseline.armies.first(where: { engine.armyViewCache[$0.id] != nil })?.id,
            "应至少存在一支命中的静止本国驻军缓存项"
        )
        let r = engine.run
        let armyJS = try XCTUnwrap(r.world.armies.asArray.first(where: { $0.fieldString("id") == targetId }))

        // 阶段 1：仅改兵员、满编、士气与补给（跨 < 22 警戒阈值触发 strained）→ 验证数值增量快路径与冷重建 100% 相等
        let origTroops = max(1200, armyJS.fieldInt("troops"))
        let newTroops = max(600, origTroops - 450)
        armyJS.troops = JS.int(newTroops)
        if !r.tactics.forces[targetId].isNull {
            r.tactics.forces[targetId].fullStrength = JS.int(newTroops + 900)
        }
        armyJS.morale = JS.int(61)
        armyJS.supplies = JS.int(15)

        let warmLow = engine.gameState(includeLabels: false, slim: false)
        engine.armyViewCache.removeAll()
        let coldLow = engine.gameState(includeLabels: false, slim: false)
        XCTAssertEqual(warmLow.armies, coldLow.armies, "低补给增量修补必须与冷重建逐字段完全一致")
        let rowLow = try XCTUnwrap(warmLow.armies.first(where: { $0.id == targetId }))
        XCTAssertEqual(rowLow.troops, newTroops)
        XCTAssertEqual(rowLow.morale, 61)
        XCTAssertEqual(rowLow.supplies, 15)
        XCTAssertEqual(rowLow.supplyState, ArmyTactics.SupplyState.strained.rawValue)

        // 阶段 2：再次热态恢复高补给（>= 22 回到 full）+ 提升士气兵力
        armyJS.troops = JS.int(newTroops + 300)
        armyJS.morale = JS.int(92)
        armyJS.supplies = JS.int(88)
        let warmHigh = engine.gameState(includeLabels: false, slim: false)
        engine.armyViewCache.removeAll()
        let coldHigh = engine.gameState(includeLabels: false, slim: false)
        XCTAssertEqual(warmHigh.armies, coldHigh.armies, "高补给增量修补必须与冷重建逐字段完全一致")
        let rowHigh = try XCTUnwrap(warmHigh.armies.first(where: { $0.id == targetId }))
        XCTAssertEqual(rowHigh.supplyState, ArmyTactics.SupplyState.full.rawValue)

        // 阶段 3：海外断补 seaSupplyCut == true 时改动 supplies，supplyState 必须保持 cut 不被覆写
        if r.regimes.seaSupplyCut.isNull { r.regimes.seaSupplyCut = .object() }
        r.regimes.seaSupplyCut[targetId] = JS.bool(true)
        _ = engine.gameState(includeLabels: false, slim: false) // 刷新静态键（带 seaSupplyCut=true）
        armyJS.supplies = JS.int(95)
        let warmCut = engine.gameState(includeLabels: false, slim: false)
        engine.armyViewCache.removeAll()
        let coldCut = engine.gameState(includeLabels: false, slim: false)
        XCTAssertEqual(warmCut.armies, coldCut.armies, "海运断补下的数值增量修补必须与冷重建逐字段完全一致")
        let rowCut = try XCTUnwrap(warmCut.armies.first(where: { $0.id == targetId }))
        XCTAssertEqual(rowCut.supplyState, ArmyTactics.SupplyState.cut.rawValue)
    }

    func testWarsReconcileCoreIncrementalCacheParity() throws {
        defer { cleanup() }
        let engine = try makeTestEngine(seed: "v29-core-cache")
        engine.advance(days: 3)
        let r = engine.run

        // 预热缓存后制造一次跨国领土易主与一次迁都
        Wars.reconcileCore(r)
        let provs = r.world.provinces.asArray
        let nations = r.world.nations.asArray
        XCTAssertGreaterThanOrEqual(nations.count, 2)
        let n0 = nations[0].fieldString("id")
        let n1 = nations[1].fieldString("id")
        if let flipProv = provs.first(where: { $0.fieldString("controller") == n1 }) {
            flipProv.controller = JS.str(n0)
        }
        // 为第一国尝试改换都城至其另一座实控城池
        let n0Owned = Set(provs.filter { $0.fieldString("controller") == n0 }.map { $0.fieldString("id") })
        let curCap = nations[0].capitalId.optionalString ?? ""
        if let altCity = r.world.cities.asArray.first(where: {
            $0.fieldString("id") != curCap && n0Owned.contains($0.fieldString("provinceId"))
        }) {
            nations[0].capitalId = JS.str(altCity.fieldString("id"))
        }

        // 热缓存增量重算
        Wars.reconcileCore(r)
        let u = r.upperCombat
        var warmDist = [String: Int]()
        var warmConn = [String: Bool]()
        for p in provs {
            let pid = p.fieldString("id")
            warmDist[pid] = u.provinces[pid].distance.asInt
            warmConn[pid] = u.provinces[pid].connected.asBool
        }
        var warmOrder = [String: [String]]()
        for n in nations {
            let nid = n.fieldString("id")
            warmOrder[nid] = u.nations[nid].provinceOrder.asArray.map(\.asString)
        }

        // 清空缓存后冷重算，逐州逐国严格比对
        Wars.clearCoreCache()
        Wars.reconcileCore(r)
        for p in provs {
            let pid = p.fieldString("id")
            XCTAssertEqual(warmDist[pid], u.provinces[pid].distance.asInt, "州 \(pid) 核心距离冷热缓存不一致")
            XCTAssertEqual(warmConn[pid], u.provinces[pid].connected.asBool, "州 \(pid) 核心连通性冷热缓存不一致")
        }
        for n in nations {
            let nid = n.fieldString("id")
            XCTAssertEqual(warmOrder[nid], u.nations[nid].provinceOrder.asArray.map(\.asString), "国 \(nid) 州序冷热缓存不一致")
        }
    }

    func testStageGFullMonthCrossWorldDeterminism() throws {
        defer { cleanup() }

        func runMonth() throws -> GameState {
            let engine = try makeTestEngine(seed: "v29-det-month")
            for _ in 0..<31 {
                engine.advance(days: 1)
                _ = engine.gameState(includeLabels: false, slim: false)
            }
            return engine.gameState(includeLabels: false, slim: false)
        }

        // 不调用中间 cleanup()，强制核验跨世界 WeakBox 缓存零污染与 31 日全链路确定性重放
        let stA = try runMonth()
        let stB = try runMonth()

        XCTAssertEqual(stA.day, 31)
        XCTAssertEqual(stA.day, stB.day)
        XCTAssertEqual(stA.owners, stB.owners)
        XCTAssertEqual(stA.nations, stB.nations)
        XCTAssertEqual(stA.armies, stB.armies)
        XCTAssertEqual(stA.wars, stB.wars)
    }
}
