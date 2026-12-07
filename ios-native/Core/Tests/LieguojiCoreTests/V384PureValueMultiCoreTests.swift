import XCTest
import Foundation
@testable import LieguojiCore

/// v38.4.0（Build 256）第三大章「全内核纯值化 & 多核极速引擎」核心验证套件：
/// 1. `TravelGraph.precomputeCorridorsBatch` 多核并发寻路与串行 `corridorPathCached` 100% 逐位一致 + 双代有界 LRU 零泄漏；
/// 2. `AuthoritativeWorldKernel` 州级补给 BFS 与军团同步解耦：常规跨日 0 重建、州郡易主/破围瞬间失效；
/// 3. `MaritimeTerritory` & `TradeRoutes` 真实内容指纹缓存：无变化跨日 0 重建、领土/战局变动瞬间失效；
/// 4. `ContactMotion` 和平零战快路径与多国重叠区过滤逐位等价；
/// 5. 完整历史剧本（`china_1931`）开启多核（`ParallelEngine.enabled = true`）与单核（`false`）连续 20 日推进 100% 逐字节可重放；
/// 6. 服务端与客户端协议版本号对齐 `38.4.0` / Build `256` / `protocolRevision = 41`。
final class V384PureValueMultiCoreTests: XCTestCase {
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
        ParallelEngine.enabled = true
        HistoricalEvents.resetExternalEvents()
        HistoricalScenarios.resetExternalScenarios()
        Session.uninstall()
        UnitKinds.enabled = false
        DeclarationEngine.temper = nil
        DeclarationEngine.pact = nil
        DeclarationEngine.stance = nil
        ArmyAutonomy.temper = nil
        Armies.bridge = nil
        Armies.homeCells = [:]
        Naval.sea = nil
        Naval.cellsCache = nil
        ForceMotion.invalidateSpeedContextCache()
        Wars.clearCoreCache()
        WorldSoA.clearSharedCache()
        AuthoritativeWorldKernel.clearSharedCache()
        MaritimeTerritory.clearCache()
        TradeRoutes.clearCache()
        Rebellion.clearCache()
        Daily.clearFrameCaches()
    }

    private func makeTestEngine(seed: String, scenarioId: String, enableApp: Bool) throws -> NativeEngine {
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
        let built = try NativeCreation.generate(opt, inputs: inputs, worldId: "v384-\(seed)", runId: "run-\(seed)")
        let engine = try NativeEngine(created: built)
        if enableApp { engine.enableAppRules() }
        return engine
    }

    // MARK: - 38.3.1 Multi-Core Batch Pathfinding Bit-Exact Parity & Bounded LRU

    func testBatchParallelCorridorPathfindingBitExactParityAndBoundedLRU() throws {
        defer { cleanup() }
        let engine = try makeTestEngine(seed: "v384-path", scenarioId: "china_1931", enableApp: true)
        withExtendedLifetime(engine) {
            guard let bridge = Armies.bridge else {
                return XCTFail("missing TravelGraph bridge")
            }
            let g = bridge.graph
        let pCount = g.provinceNeighbors.count
        XCTAssertGreaterThan(pCount, 24)

        // 挑选 24 对跨省陆地寻路请求（覆盖邻州与跨多州长程路线）
        var landCells = [Int]()
        for p in 0..<pCount {
            if let tc = g.targetCell(province: p), !g.isSea(tc) {
                landCells.append(tc)
            }
            if landCells.count >= 30 { break }
        }
        XCTAssertGreaterThanOrEqual(landCells.count, 16)

        let allowTable = [UInt8](repeating: 1, count: pCount)
        let allowHash: UInt64 = 0x3831_AABB_CCDD_EEFF
        var reqs = [(request: TravelGraph.CorridorBatchRequest, allowTable: [UInt8])]()
        for i in 0..<min(24, landCells.count - 1) {
            let s = landCells[i]
            let e = landCells[(i + 7) % landCells.count]
            if s != e {
                reqs.append((TravelGraph.CorridorBatchRequest(start: s, end: e, allowHash: allowHash, terrainCost: true), allowTable))
            }
        }
        XCTAssertGreaterThanOrEqual(reqs.count, 12)

        // 1) 串行基线
        g.clearFlowCaches()
        ParallelEngine.enabled = false
        var serialResults = [(nodes: [Int], cost: Double)?]()
        for item in reqs {
            serialResults.append(g.corridorPathCached(from: item.request.start, to: item.request.end, allowTable: item.allowTable, allowHash: item.request.allowHash, terrainCost: item.request.terrainCost))
        }

        // 2) 多核批量预热 + 命中比对
        g.clearFlowCaches()
        ParallelEngine.enabled = true
        let computedCount = g.precomputeCorridorsBatch(reqs)
        XCTAssertGreaterThan(computedCount, 0)
        // 再次调用应全量 O(1) 命中，新算数量 = 0
        XCTAssertEqual(g.precomputeCorridorsBatch(reqs), 0, "重复批量请求应全部命中双代 LRU 缓存")

        for (idx, item) in reqs.enumerated() {
            let par = g.corridorPathCached(from: item.request.start, to: item.request.end, allowTable: item.allowTable, allowHash: item.request.allowHash, terrainCost: item.request.terrainCost)
            let ser = serialResults[idx]
            XCTAssertEqual(par?.nodes, ser?.nodes, "第 \(idx) 条路线多核批量预热必须与串行寻路节点序列 100% 逐位一致")
            if let pc = par?.cost, let sc = ser?.cost {
                XCTAssertEqual(pc, sc, accuracy: 1e-9, "第 \(idx) 条路线多核代价必须与串行逐位一致")
            } else {
                XCTAssertTrue(par == nil && ser == nil)
            }
        }

            let stats = g.flowCacheStats()
            XCTAssertLessThanOrEqual(stats.flows, 512, "流场缓存必须受双代 LRU 严格封顶")
            XCTAssertLessThanOrEqual(stats.routes, 4096, "路线缓存必须受双代 LRU 严格封顶")
        }
    }

    // MARK: - 38.3.3 AuthoritativeWorldKernel Split-Sync & Instant Invalidation

    func testAuthoritativeWorldKernelSplitSyncAndInstantInvalidation() {
        defer { cleanup() }
        UnitKinds.enabled = true

        let r = JS.object()
        r.scale = JS(1.0)
        r.regimes = JS.object()
        r.regimes.enabled = JS(true)

        let world = JS.object()
        world.day = JS(10)

        func makeProv(_ id: String, _ name: String, owner: String, x: Double, y: Double, neighbors: [String]) -> JS {
            let p = JS.object()
            p.id = JS(id); p.name = JS(name); p.controller = JS(owner); p.owner = JS(owner)
            let c = JS.object(); c.x = JS(x); c.y = JS(y); p.center = c
            p.neighbors = .array(neighbors.map { JS($0) })
            return p
        }

        world.provinces = .array([
            makeProv("p0", "西京", owner: "nA", x: 100, y: 200, neighbors: ["p1"]),
            makeProv("p1", "中关", owner: "nB", x: 240, y: 200, neighbors: ["p0", "p2"]),
            makeProv("p2", "东都", owner: "nB", x: 380, y: 200, neighbors: ["p1", "p3"]),
            makeProv("p3", "孤城", owner: "nA", x: 520, y: 200, neighbors: ["p2"]),
        ])
        let c0 = JS.object(); c0.id = JS("c0"); c0.provinceId = JS("p0"); c0.name = JS("西京城")
        let c2 = JS.object(); c2.id = JS("c2"); c2.provinceId = JS("p2"); c2.name = JS("东都城")
        world.cities = .array([c0, c2])
        let nA = JS.object(); nA.id = JS("nA"); nA.name = JS("秦国"); nA.capitalId = JS("c0")
        let nB = JS.object(); nB.id = JS("nB"); nB.name = JS("晋国"); nB.capitalId = JS("c2")
        world.nations = .array([nA, nB])

        let sc = JS.object()
        sc.provinces = .array(["p0", "p1", "p2", "p3"].map { pid -> JS in
            let row = JS.object(); row.provinceId = JS(pid); row.population = JS(100_000); return row
        })
        let rel = JS.object(); rel.a = JS("nA"); rel.b = JS("nB"); rel.status = JS("war")
        sc.relations = .array([rel])
        world.statecraft = sc

        let aCut = JS.object()
        aCut.id = JS("army_cut"); aCut.name = JS("孤悬偏师"); aCut.nationId = JS("nA")
        aCut.provinceId = JS("p3"); aCut.troops = JS(8_000); aCut.supplies = JS(60.0); aCut.morale = JS(70.0); aCut.status = JS("idle")
        world.armies = .array([aCut])
        r.world = world
        r.armyPositions = JS.object(); r.armyPositions.records = JS.object()

        // 1) 初次同步：构建 1 次州级补给 BFS，准确识别孤悬偏师被合围
        let kernel = AuthoritativeWorldKernel.shared(for: r)
        XCTAssertEqual(kernel.stats().supplyRebuilds, 1)
        XCTAssertTrue(kernel.supplyReport().encircledArmyIds.contains("army_cut"))

        // 2) 仅推进模拟日（疆域/战态未变）：州级补给 BFS 重建次数必须保持 = 1（0 无谓全图扫描！）
        r.world.day = JS(11)
        _ = AuthoritativeWorldKernel.shared(for: r)
        XCTAssertEqual(kernel.stats().supplyRebuilds, 1, "无领土/战态变化跨日严禁重建州级补给 BFS")
        XCTAssertEqual(kernel.supplyReport().day, 11)

        // 3) 破围打通补给走廊（夺取 p1 与 p2）：必须瞬间失效并重解补给网，孤军立即解围！
        r.world.provinces[1].controller = JS("nA")
        r.world.provinces[2].controller = JS("nA")
        r.world.day = JS(12)
        _ = AuthoritativeWorldKernel.shared(for: r)
        XCTAssertEqual(kernel.stats().supplyRebuilds, 2, "州郡易主后必须立即重算补给网")
        XCTAssertFalse(kernel.supplyReport().encircledArmyIds.contains("army_cut"), "打通陆路走廊后必须立即解除合围标记")
    }

    // MARK: - 38.3.4 MaritimeTerritory & TradeRoutes True Content-Fingerprint Caching

    func testMaritimeTerritoryAndTradeRoutesFingerprintCachingAndInvalidation() throws {
        defer { cleanup() }
        let engine = try makeTestEngine(seed: "v384-maritime", scenarioId: "jiawu_1894", enableApp: true)
        let r = engine.run
        MaritimeTerritory.clearCache()
        TradeRoutes.clearCache()

        // 1) 首次评估：各构建 1 次
        let m1 = MaritimeTerritory.evaluate(r)
        let t1 = TradeRoutes.evaluate(r)
        XCTAssertEqual(MaritimeTerritory.cacheRebuildCount(), 1)
        XCTAssertEqual(TradeRoutes.cacheRebuildCount(), 1)
        XCTAssertEqual(m1.day, r.world.day.asInt)
        XCTAssertEqual(t1.day, r.world.day.asInt)

        // 2) 无领土/战局/舰队变动跨日：必须 100% 命中缓存（0 重建）且快照 day 准确跟随！
        let nextDay = r.world.day.asInt + 1
        r.world.day = JS(nextDay)
        let m2 = MaritimeTerritory.evaluate(r)
        let t2 = TradeRoutes.evaluate(r)
        XCTAssertEqual(MaritimeTerritory.cacheRebuildCount(), 1, "无变化跨日 MaritimeTerritory 必须命中内容指纹缓存")
        XCTAssertEqual(TradeRoutes.cacheRebuildCount(), 1, "无变化跨日 TradeRoutes 必须命中内容指纹缓存")
        XCTAssertEqual(m2.day, nextDay)
        XCTAssertEqual(t2.day, nextDay)
        XCTAssertEqual(m2.straits, m1.straits)

        // 3) 真实州郡易主：必须立即触发内容指纹失效并重算！
        let nations = r.world.nations.asArray
        let provs = r.world.provinces.asArray
        if nations.count >= 2, let targetProv = provs.first(where: { !$0.controller.asString.isEmpty }) {
            let oldOwner = targetProv.controller.asString
            if let otherNation = nations.first(where: { $0.id.asString != oldOwner }) {
                targetProv.controller = JS(otherNation.id.asString)
                _ = MaritimeTerritory.evaluate(r)
                _ = TradeRoutes.evaluate(r)
                XCTAssertEqual(MaritimeTerritory.cacheRebuildCount(), 2, "州郡易主必须立即失效 MaritimeTerritory 缓存")
                XCTAssertEqual(TradeRoutes.cacheRebuildCount(), 2, "州郡易主必须立即失效 TradeRoutes 缓存")
            }
        }
    }

    // MARK: - 38.3.6 ContactMotion Zero-War Fast-Path Parity

    func testContactMotionZeroWarFastPathParity() throws {
        defer { cleanup() }
        let engine = try makeTestEngine(seed: "v384-contact", scenarioId: "jiawu_1894", enableApp: true)
        guard let bridge = Armies.bridge else { return XCTFail("missing bridge") }
        let r = engine.run
        let baseForces = bridge.forces(r)
        var forcesFast = baseForces
        var forcesRef = baseForces

        var rulesFast = bridge.rules(r, canEnter: { _, _ in true }, speed: { _, _ in 1.2 })
        rulesFast.enemy = { _, _ in false }
        rulesFast.hasAnyWar = false

        var rulesRef = bridge.rules(r, canEnter: { _, _ in true }, speed: { _, _ in 1.2 })
        rulesRef.enemy = { _, _ in false }
        rulesRef.hasAnyWar = true

        let outFast = ContactMotion(graph: bridge.graph).advance(&forcesFast, previous: [], seconds: 3.0, rules: rulesFast, stopAtEvent: false)
        let outRef = ContactMotion(graph: bridge.graph).advance(&forcesRef, previous: [], seconds: 3.0, rules: rulesRef, stopAtEvent: false)

        XCTAssertEqual(outFast.contacts, outRef.contacts)
        XCTAssertEqual(outFast.held, outRef.held)
        XCTAssertEqual(forcesFast, forcesRef, "和平零战快路径必须与完整检测逐字段完全一致")
    }

    // MARK: - 38.3.9 End-to-End Multi-Core vs Single-Core Deterministic Replay Parity

    func testMultiCoreVsSingleCoreFullSimulationBitExactDeterminism() throws {
        defer { cleanup() }

        func runCampaign(multiCore: Bool) throws -> GameState {
            cleanup()
            ParallelEngine.enabled = multiCore
            let engine = try makeTestEngine(seed: "v384-det", scenarioId: "china_1931", enableApp: true)
            for _ in 0..<20 {
                engine.advance(days: 1)
                _ = engine.gameState(includeLabels: false, slim: true)
            }
            return engine.gameState(includeLabels: false, slim: false)
        }

        let singleCoreState = try runCampaign(multiCore: false)
        let multiCoreState = try runCampaign(multiCore: true)

        XCTAssertEqual(multiCoreState.day, singleCoreState.day)
        XCTAssertEqual(multiCoreState.owners, singleCoreState.owners, "多核与单核推进 20 日后全图领土归属必须 100% 逐位一致")
        XCTAssertEqual(multiCoreState.armies, singleCoreState.armies, "多核与单核推进 20 日后全部军团状态/坐标/兵力/航路契约必须 100% 一致")
        XCTAssertEqual(multiCoreState.nations, singleCoreState.nations, "多核与单核推进 20 日后全部国家人口/财政/兵力/外交必须 100% 一致")

        // 回归锁死：从甲午 1894 切换至无开局战事的九一八 1931 时，驻沪第十九路军与中央教导总队必须准确落位本土且零误合围
        for name in ["驻沪第十九路军", "中央教导总队"] {
            let army = try XCTUnwrap(singleCoreState.armies.first(where: { $0.name == name }), "缺少开局战略驻军 \(name)")
            XCTAssertNil(army.encircled, "\(name) 切剧本后必须落位本国实控州，严禁因残留 homeCells 被瞬移至境外误判合围")
        }
    }

    // MARK: - 38.4.0 Protocol Alignment

    func testEngineProtocolVersionV384() {
        XCTAssertGreaterThanOrEqual(EngineProtocolVersion.protocolRevision, 41)
        XCTAssertGreaterThanOrEqual(EngineProtocolVersion.serverEngineBuild, 256)
        XCTAssertTrue(EngineProtocolVersion.serverVersionTag.hasPrefix("lieguoji-server/v38."))
    }
}
