import XCTest
import Foundation
@testable import LieguojiCore

/// v33.0.0（Build 243）Stage A3 读写分离只读缓存与离 Actor 异步存档压包回归门禁测试：
/// 1. `captureCompactSaveSnapshot` + 后台 `finalizeCompactSave` 产出的 `LGC2` 压缩存档与同步 `saveCompressed()` 逐字节完全一致（冷/热静态块双路径验证）；
/// 2. 经异步快照压包并回装静态块缓存后重开世界，推演 10 日与原引擎 100% 确定性等价；
/// 3. `installCachedFullStaticsCompressed` 校验静态指纹，拒绝错误指纹回填；
/// 4. `EngineReadCache` 验证 epoch 线性一致（拒绝陈旧回填）、容量 FIFO 淘汰、远端停用旁路与高并发多线程读写零崩溃。
final class V330StageA3SaveAndReadCacheTests: XCTestCase {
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
        let built = try NativeCreation.generate(opt, inputs: inputs, worldId: "v33-\(seed)", runId: "run-\(seed)")
        let engine = try NativeEngine(created: built)
        engine.enableAppRules()
        return engine
    }

    func testAsyncCompactSaveByteExactAndReloadDeterministic() throws {
        defer { cleanup() }
        let engineA = try makeTestEngine(seed: "v33-save")
        engineA.advance(days: 5)

        // 1. 冷静态块路径：离 Actor 快照 + finalizeCompactSave
        let snapCold = try XCTUnwrap(engineA.captureCompactSaveSnapshot())
        XCTAssertNil(snapCold.cachedStatics, "首次冷快照尚未命中已压静态缓存")
        XCTAssertNotNil(snapCold.rawStatics, "首次冷快照应携带原始静态块")
        let packedCold = NativeEngine.finalizeCompactSave(snapCold)
        let fresh = try XCTUnwrap(packedCold.freshStatics)

        // 错误指纹必须被拒绝，不污染缓存
        engineA.installCachedFullStaticsCompressed(data: Data([0xDE, 0xAD]), isCompressed: false, forHash: Array("bad-hash".utf8))
        let stillCold = try XCTUnwrap(engineA.captureCompactSaveSnapshot())
        XCTAssertNil(stillCold.cachedStatics, "指纹不匹配时不得写入静态缓存")

        // 正确指纹写入缓存后，二次快照应零静态序列化命中热路径
        engineA.installCachedFullStaticsCompressed(data: fresh.data, isCompressed: fresh.isCompressed, forHash: snapCold.hashBytes)
        let snapWarm = try XCTUnwrap(engineA.captureCompactSaveSnapshot())
        XCTAssertNotNil(snapWarm.cachedStatics, "回填后热快照应直接复用已压静态块")
        XCTAssertNil(snapWarm.rawStatics, "热快照不得重复序列化静态块")
        let packedWarm = NativeEngine.finalizeCompactSave(snapWarm)
        XCTAssertNil(packedWarm.freshStatics)

        // 2. 与同步 saveCompressed() 逐字节严格一致
        let syncArchive = engineA.saveCompressed()
        XCTAssertEqual(packedCold.archive, syncArchive, "冷路径离 Actor 压包必须与 saveCompressed 逐字节一致")
        XCTAssertEqual(packedWarm.archive, syncArchive, "热路径离 Actor 压包必须与 saveCompressed 逐字节一致")

        // 3. 读回离 Actor 压缩存档并继续推演 10 日，与原引擎 100% 确定性一致
        // 先跑完 engineA 并落盘结果，再清理全局 App 规则钩子并载入 reloaded，避免两实例共享静态钩子互相污染！
        var traceA: [[String]] = []
        for _ in 0..<10 {
            engineA.advance(days: 1)
            let s = engineA.gameState(includeLabels: false, slim: true)
            traceA.append(s.armies.map { "\($0.id):\($0.province):\($0.troops):\($0.status):\($0.travel):\($0.unit)" })
        }
        let stA = engineA.gameState(includeLabels: false, slim: true)

        cleanup()
        let reloaded = try NativeEngine(world: packedWarm.archive)
        reloaded.enableAppRules()
        var firstDiffNote = ""
        for stepIdx in 0..<10 {
            reloaded.advance(days: 1)
            if firstDiffNote.isEmpty {
                let s = reloaded.gameState(includeLabels: false, slim: true)
                let rowB = s.armies.map { "\($0.id):\($0.province):\($0.troops):\($0.status):\($0.travel):\($0.unit)" }
                if rowB != traceA[stepIdx] {
                    let diffs = zip(traceA[stepIdx], rowB).filter { $0 != $1 }.prefix(6).map { "A=\($0.0) vs B=\($0.1)" }.joined(separator: "; ")
                    firstDiffNote = "firstDiffDay=\(s.day) countA=\(traceA[stepIdx].count) countB=\(rowB.count) [\(diffs)]"
                }
            }
        }
        let stB = reloaded.gameState(includeLabels: false, slim: true)
        XCTAssertEqual(stA.day, stB.day)
        XCTAssertEqual(stA.owners, stB.owners, firstDiffNote)
        XCTAssertEqual(stA.armies.map { "\($0.id):\($0.province):\($0.troops)" },
                       stB.armies.map { "\($0.id):\($0.province):\($0.troops)" }, firstDiffNote)
    }

    func testEngineReadCacheEpochAndConcurrencySafety() {
        let cache = EngineReadCache(capacity: 8)
        let e1 = cache.currentEpoch
        XCTAssertNil(cache.lookup("province:1"))

        let d1 = Data("p1-v1".utf8)
        XCTAssertTrue(cache.store("province:1", data: d1, expectedEpoch: e1))
        XCTAssertEqual(cache.lookup("province:1"), d1)

        // 模拟步进/写指令失效：旧 epoch 回填必须被拒绝
        cache.invalidate()
        let e2 = cache.currentEpoch
        XCTAssertNotEqual(e1, e2)
        XCTAssertNil(cache.lookup("province:1"))
        XCTAssertFalse(cache.store("province:1", data: Data("stale".utf8), expectedEpoch: e1))
        XCTAssertNil(cache.lookup("province:1"))

        // 容量淘汰（capacity = 8）
        for i in 0..<12 {
            XCTAssertTrue(cache.store("k:\(i)", data: Data("v:\(i)".utf8), expectedEpoch: e2))
        }
        XCTAssertEqual(cache.count, 8)
        XCTAssertNil(cache.lookup("k:0"))
        XCTAssertEqual(cache.lookup("k:11"), Data("v:11".utf8))

        // 切至远端权威：立即清空并拒绝读写
        cache.invalidate(enabled: false)
        XCTAssertFalse(cache.isEnabled)
        XCTAssertEqual(cache.count, 0)
        XCTAssertFalse(cache.store("k:remote", data: Data("x".utf8), expectedEpoch: cache.currentEpoch))
        XCTAssertNil(cache.lookup("k:remote"))

        // 切回本机权威并并发读写压力测试
        cache.setEnabled(true)
        XCTAssertTrue(cache.isEnabled)
        let group = DispatchGroup()
        let queue = DispatchQueue(label: "v33.readcache.stress", attributes: .concurrent)
        for worker in 0..<6 {
            group.enter()
            queue.async {
                for step in 0..<250 {
                    let ep = cache.currentEpoch
                    let key = "w:\(worker):\(step % 10)"
                    _ = cache.store(key, data: Data("d-\(step)".utf8), expectedEpoch: ep)
                    _ = cache.lookup(key)
                    if worker == 0 && step % 25 == 0 {
                        cache.invalidate()
                    }
                }
                group.leave()
            }
        }
        XCTAssertEqual(group.wait(timeout: .now() + 10), .success)
        XCTAssertLessThanOrEqual(cache.count, 8)
    }
}
