import XCTest
import Foundation
@testable import LieguojiCore

/// v25.0.0（Build 233）Stage A + Stage B 极致性能与零卡顿门禁测试：
/// 1. `LGST v3` 静态块缓存压缩存档（`saveCompressed()`）：验证二次存盘复用静态块、体积远小于 JSON、读档保留完整 `mapJSON` 且支持连续二轮存读，以及 `reclimate()` 正确使缓存失效；
/// 2. 本机零 JSON 进程内直传通道（`EngineService.boxDirectState` / `takeDirectState` / `directState: true`）：验证指令与 `state` 请求零编解码直传与标准 JSON 路径 100% 等价且单次消费无泄漏；
/// 3. 跨月结（31 日）全链路确定性 + `armyViewCache` 冷热逐字段零偏差门禁：覆盖 `DiplomacyBridge` 惰性调度缓存、`Nobility` 分性别适婚池与 O(1) 特质表、`Armies.muster` 快速上限、`Daily.fiscalMonth` 静态元数据缓存、`RunWindow.occupy` 逐位等价快路径、`ForceBridge` 批量锁与 `NativeView` 静止驻军视图缓存。
final class V250PerformanceAndSmoothnessTests: XCTestCase {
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

    private func makeTestEngine(seed: String, scenarioId: String = "jiawu_1894") throws -> (NativeEngine, CreationMap.Inputs) {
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
        let built = try NativeCreation.generate(opt, inputs: inputs, worldId: "v25-\(seed)", runId: "run-\(seed)")
        let engine = try NativeEngine(created: built)
        engine.enableAppRules()
        return (engine, inputs)
    }

    func testCachedStaticLGSTv3SaveAndReloadRoundTrip() throws {
        defer { cleanup() }
        let (engine, inputs) = try makeTestEngine(seed: "lgst-v3")
        engine.advance(days: 5)
        let originalMap = try XCTUnwrap(engine.mapJSON, "新建世界必须包含 mapJSON")
        let rawJSONSave = engine.save()
        let compSave1 = engine.saveCompressed()
        let compSave2 = engine.saveCompressed()

        XCTAssertTrue(NativeEngine.isCompactComputeFormat(compSave1), "saveCompressed() 应产出紧凑 LGC2+LGST v3 封包")
        XCTAssertTrue(NativeEngine.isCompactComputeFormat(compSave2))
        XCTAssertLessThan(compSave1.count, rawJSONSave.count / 2, "LGST v3 压缩存档体积应低于未压缩 JSON 存档的一半")
        XCTAssertEqual(compSave1, compSave2, "同日二次 saveCompressed() 命中静态块缓存后输出应逐字节一致")

        // 继续推演 3 日后再次存盘并重新载入，验证状态与 mapJSON 完整还原
        engine.advance(days: 3)
        let beforeReload = engine.gameState(includeLabels: false, slim: false)
        let compSave3 = engine.saveCompressed()
        let reloaded = try NativeEngine(world: compSave3)
        reloaded.enableAppRules()

        let reloadedMap = try XCTUnwrap(reloaded.mapJSON, "LGST v3 读档后必须完整还原 statics.map 供 Metal 渲染")
        XCTAssertEqual(reloadedMap.count, originalMap.count, "读档还原的 mapJSON 字节长度应与原图一致")
        let afterReload = reloaded.gameState(includeLabels: false, slim: false)
        XCTAssertEqual(afterReload.day, beforeReload.day)
        XCTAssertEqual(afterReload.owners, beforeReload.owners)
        XCTAssertEqual(afterReload.armies.count, beforeReload.armies.count)

        // 二轮存读验证：读档后的 LGC2 实例再次调用 saveCompressed() 与 save() 仍必须保留 mapJSON
        let compSave4 = reloaded.saveCompressed()
        let reloadedTwice = try NativeEngine(world: compSave4)
        XCTAssertNotNil(reloadedTwice.mapJSON, "二轮存读后不得丢失 mapJSON")

        // 重算气候必须使静态块缓存失效，重新保存后新地图生效
        let originalHash = reloaded.computeStaticsHash
        let originalLakes = reloaded.statics.lakeBarrierV1.optionalString
        let beforeEdit = try XCTUnwrap(reloaded.captureCompactSaveSnapshot())
        let originalBlock = try XCTUnwrap(beforeEdit.cachedStatics)
        let reclimatedMap = try reloaded.reclimate(inputs, precipitation: 1.35, temperatureOffset: -4.0, north: 72, south: -58)
        XCTAssertNotEqual(reclimatedMap, originalMap, "气候参数变动应产生新的地图数据")
        XCTAssertNotEqual(reloaded.computeStaticsHash, originalHash)
        // A previous autosave can finish while the new map is being drawn.
        reloaded.installCachedFullStaticsCompressed(data: originalBlock, isCompressed: beforeEdit.cachedStaticsCompressed,
                                                   forHash: beforeEdit.hashBytes)
        let postReclimateSave = reloaded.saveCompressed()
        let reloadedPostReclimate = try NativeEngine(world: postReclimateSave)
        let restoredReclimatedMap = try XCTUnwrap(reloadedPostReclimate.mapJSON)
        XCTAssertEqual(restoredReclimatedMap.count, reclimatedMap.count, "reclimate() 失效静态缓存后重新存读必须保留新气候地图")
        XCTAssertEqual(restoredReclimatedMap, reclimatedMap)
        XCTAssertEqual(reloadedPostReclimate.statics.lakeBarrierV1.optionalString, originalLakes)
        XCTAssertEqual(reloadedPostReclimate.computeStaticsHash, reloaded.computeStaticsHash)
    }

    func testDirectStateHandoffZeroJSONParity() throws {
        defer { cleanup() }
        let (engine, _) = try makeTestEngine(seed: "direct-state")
        engine.advance(days: 4)

        let service = EngineService()
        _ = service.adopt(engine)

        // 1. 验证 state 请求的 directState 与标准 JSON 路径逐字段一致
        let directReply = service.handle("state", ["directState": true])
        XCTAssertTrue(directReply.ok)
        let tokenData = try XCTUnwrap(directReply.data)
        XCTAssertEqual(tokenData.count, 12, "LGDS 进程内直传令牌应固定为 12 字节")
        let directFromProp = try XCTUnwrap(directReply.gameState)
        let directFromToken = try XCTUnwrap(EngineService.takeDirectState(tokenData))
        XCTAssertNil(EngineService.takeDirectState(tokenData), "直传令牌消费后应自动回收避免内存泄漏")
        XCTAssertEqual(directFromProp, directFromToken)

        let jsonReply = service.handle("state", [:])
        XCTAssertTrue(jsonReply.ok)
        let jsonData = try XCTUnwrap(jsonReply.data)
        let decodedJSON = try JSONDecoder().decode(GameState.self, from: jsonData)
        XCTAssertEqual(directFromToken.day, decodedJSON.day)
        XCTAssertEqual(directFromToken.owners, decodedJSON.owners)
        XCTAssertEqual(directFromToken.nations, decodedJSON.nations)
        XCTAssertEqual(directFromToken.armies, decodedJSON.armies)
        XCTAssertEqual(directFromToken.wars, decodedJSON.wars)

        // 2. 验证玩家指令（如 setWorldRule / setCalendar）在 directState: true 下直接返回 GameState 且零 JSON 编解码
        let cmdDirect = service.handle("setCalendar", ["era": "光绪", "year": 1894, "directState": true])
        XCTAssertTrue(cmdDirect.ok, "setCalendar 指令应成功：\(cmdDirect.reason)")
        let cmdToken = try XCTUnwrap(cmdDirect.data)
        XCTAssertEqual(cmdToken.count, 12)
        let cmdState = try XCTUnwrap(EngineService.takeDirectState(cmdToken))
        XCTAssertEqual(cmdState.era, "光绪")
        XCTAssertEqual(cmdState.day, directFromToken.day)
    }

    func testMonthEndFiscalMusterAndArmyViewCacheDeterminism() throws {
        defer { cleanup() }

        func runFullMonth() throws -> (GameState, GameState) {
            let (engine, _) = try makeTestEngine(seed: "v25-month-det")
            // 连续每日调用 gameState(slim: false) 以充分命中并检验 armyViewCache 跨日与跨月结更新
            for _ in 0..<31 {
                engine.advance(days: 1)
                _ = engine.gameState(includeLabels: false, slim: false)
            }
            let warmState = engine.gameState(includeLabels: false, slim: false)
            // 清空 armyViewCache 后重新计算全量状态，强制验证热缓存与冷全算 100% 逐字段零偏差！
            engine.armyViewCache.removeAll(keepingCapacity: false)
            let coldState = engine.gameState(includeLabels: false, slim: false)
            XCTAssertEqual(warmState.armies, coldState.armies, "armyViewCache 热命中结果必须与冷全算 100% 逐字段一致")
            XCTAssertEqual(warmState.nations, coldState.nations)
            XCTAssertEqual(warmState.owners, coldState.owners)
            return (warmState, coldState)
        }

        // 不调用中间 cleanup()，直接连续跑两局以同时验证跨局全局缓存（UnitKinds.enabled / RunWindow.occupyStamp 等）零串味！
        let (runA, _) = try runFullMonth()
        let (runB, _) = try runFullMonth()

        XCTAssertEqual(runA.day, 31)
        XCTAssertEqual(runA.day, runB.day)
        XCTAssertEqual(runA.owners, runB.owners, "跨月结 31 日两次同种子推演疆域归属必须 100% 一致")
        XCTAssertEqual(runA.nations, runB.nations, "跨月结财政/征兵后国家数据必须 100% 确定性一致")
        XCTAssertEqual(runA.armies, runB.armies, "跨月结后全军坐标、兵力、编组与补给必须 100% 一致")
        XCTAssertEqual(runA.wars, runB.wars)
    }
}
