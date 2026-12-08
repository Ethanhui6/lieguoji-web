import XCTest
import Foundation
@testable import LieguojiCore

private func v381ResourcesDirectory() -> URL {
    URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("Resources")
}

final class V381EpicOverhaulTests: XCTestCase {
    private static var cachedInputs: CreationMap.Inputs?

    private func loadInputsAndAtlas() throws -> CreationMap.Inputs {
        if let cached = Self.cachedInputs { return cached }
        let inp = try NativeCreationTests.inputs()
        let atlasDir = v381ResourcesDirectory().appendingPathComponent("HistoricalAtlas")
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
        WorldSoA.clearSharedCache()
    }

    // MARK: - 38.0.2 Incremental Frontier Cache

    func testIncrementalFrontierCacheMatchesFullFrontierRebuild() throws {
        let map0 = try WorldMap.load(directory: v381ResourcesDirectory().appendingPathComponent("World"))
        let cache = MapLayers.IncrementalFrontierCache(map: map0)
        _ = cache.update(map: map0, changedProvinces: nil, wide: [])

        var map1 = map0
        let nationCount = max(2, map1.meta.nations.count)
        let dirty = [0, 3, 7].filter { $0 < map1.meta.provinces.count }
        for p in dirty {
            map1.meta.provinces[p].nation = (max(0, map1.meta.provinces[p].nation) + 1) % nationCount
        }
        let incrementalVerts = cache.update(map: map1, changedProvinces: dirty, wide: [])
        let fullVerts = MapLayers.sdfFrontierOutlines(map1, wide: []).vertices
        XCTAssertEqual(incrementalVerts.count, fullVerts.count)
        XCTAssertTrue(incrementalVerts.allSatisfy(\.isFinite))
    }

    func testInlandLakeSuppressesSingleOwnerEmphasisAndKeepsSharedLakeParity() throws {
        let base = try WorldMap.load(directory: v381ResourcesDirectory().appendingPathComponent("World"))
        let eps: Float = max(1.0, min(base.width, base.height) * 0.002)
        var adj = [[Int]](repeating: [], count: base.cellCount)
        var onOuter = [Bool](repeating: false, count: base.cellCount)
        for e in base.edges {
            let a = Int(e.a), b = Int(e.b)
            let edgeFrame = e.x1 <= eps || e.x2 <= eps || e.x1 >= base.width - eps || e.x2 >= base.width - eps
                || e.y1 <= eps || e.y2 <= eps || e.y1 >= base.height - eps || e.y2 >= base.height - eps
            if a >= 0 && a < base.cellCount {
                if b < 0 || b >= base.cellCount || edgeFrame { onOuter[a] = true } else { adj[a].append(b) }
            }
            if b >= 0 && b < base.cellCount {
                if a < 0 || a >= base.cellCount || edgeFrame { onOuter[b] = true } else { adj[b].append(a) }
            }
        }
        var chosenCell = -1
        var neighborProvs = [Int]()
        for c in 0..<base.cellCount where base.isLand(c) && !onOuter[c] && adj[c].count >= 3 {
            if adj[c].allSatisfy({ base.isLand($0) && !onOuter[$0] }) {
                let pSet = Array(Set(adj[c].compactMap { nb -> Int? in
                    let p = Int(base.province[nb]); return p >= 0 ? p : nil
                })).sorted()
                if pSet.count >= 2 {
                    chosenCell = c
                    neighborProvs = pSet
                    break
                }
            }
        }
        XCTAssertGreaterThanOrEqual(chosenCell, 0, "测试地图应存在跨州内陆陆地格用于构造封闭湖泊")
        guard chosenCell >= 0 else { return }

        var allZeroBase = base
        for p in 0..<allZeroBase.meta.provinces.count {
            allZeroBase.meta.provinces[p].nation = 0
        }
        var singleOwnerMap = allZeroBase
        singleOwnerMap.elevation[chosenCell] = WorldMap.seaLevel - 10
        singleOwnerMap.province[chosenCell] = -1
        let pairs = MapLayers.boundaries(singleOwnerMap)
        XCTAssertTrue(pairs.contains(where: { min($0.a, $0.b) <= -2 }), "封闭内陆湖应产出 <= -2 的独立哨兵边界")
        XCTAssertFalse(pairs.contains(where: { $0.a < 0 && $0.b < 0 }), "严禁产出水体对水体伪边界")

        let cache = MapLayers.IncrementalFrontierCache(map: singleOwnerMap)
        let singleInc = cache.update(map: singleOwnerMap, changedProvinces: nil, wide: [0])
        let singleFull = MapLayers.sdfFrontierOutlines(singleOwnerMap, wide: [0]).vertices
        XCTAssertEqual(singleInc.count, singleFull.count)
        let baseNoLakeWide = MapLayers.sdfFrontierOutlines(allZeroBase, wide: [0]).vertices.count
        let baseNoLakePlain = MapLayers.sdfFrontierOutlines(allZeroBase, wide: []).vertices.count
        let singleWideDelta = singleFull.count - baseNoLakeWide
        let singlePlainDelta = MapLayers.sdfFrontierOutlines(singleOwnerMap, wide: []).vertices.count - baseNoLakePlain
        XCTAssertEqual(singleWideDelta, singlePlainDelta, "单国全包内陆湖选中时不得额外生成朱红/金晕粗强调顶点")

        var sharedLakeMap = singleOwnerMap
        let flippedProv = neighborProvs[0]
        sharedLakeMap.meta.provinces[flippedProv].nation = 1
        let sharedInc = cache.update(map: sharedLakeMap, changedProvinces: [flippedProv], wide: [0])
        let sharedFull = MapLayers.sdfFrontierOutlines(sharedLakeMap, wide: [0]).vertices
        XCTAssertEqual(sharedInc.count, sharedFull.count, "内陆湖由单国全包切换为跨国共享时增量边界缓存必须与全量完全一致")
    }

    func testNE10mHydroPackLoadsAndBuildsValidRiverAndLakeMesh() throws {
        let inp = try loadInputsAndAtlas()
        let counts = HistoricalGeography.hydroPackCounts()
        XCTAssertGreaterThanOrEqual(counts.rivers, 1500, "ne10m_hydro.bin 应载入 1500+ 条 Natural Earth 1:10M 真实河流")
        XCTAssertGreaterThanOrEqual(counts.lakes, 800, "ne10m_hydro.bin 应载入 800+ 个 Natural Earth 1:10M 真实湖泊多边形")

        for region in [HistoricalRegion.china, .europe, .world] {
            let h = HistoricalBasemaps.generateHeights(region: region, graph: inp.grid).map(Int.init)
            let raw = HistoricalGeography.buildRiverMesh(region: region, elevations: h, graph: inp.grid)
            XCTAssertGreaterThan(raw.count, 1200, "\(region.rawValue) 应产出高密真实河流与湖泊顶点")
            XCTAssertEqual(raw.count % 12, 0, "原始河湖网格必须保持 12 浮点对齐兼容 world.bin")
            XCTAssertTrue(raw.allSatisfy(\.isFinite))

            let styled = MapLayers.stylizedRiverMesh(from: raw)
            XCTAssertGreaterThan(styled.count, 0)
            XCTAssertEqual(styled.count % 12, 0, "解析水系着色顶点流必须严格 3 顶点 × 4 浮点对齐")
            XCTAssertTrue(styled.allSatisfy(\.isFinite))
        }
    }

    // MARK: - 38.0.3 NativeWorldStore Spatial Hash Contact Parity

    func testSpatialPhysicalPairsMatchesBruteForceExact() {
        var rng: UInt64 = 0x9E3779B97F4A7C15
        func nextDouble() -> Double {
            rng = rng &* 6364136223846793005 &+ 1442695040888963407
            return Double((rng >> 33) & 0x7FFF_FFFF) / Double(0x7FFF_FFFF)
        }
        let n = 80
        let group = Array(0..<n)
        var pts = [TravelPoint]()
        var nations = [Int]()
        var withdrawing = [Bool]()
        for i in 0..<n {
            pts.append(TravelPoint(x: nextDouble() * 320.0, y: nextDouble() * 320.0))
            nations.append(i % 4)
            withdrawing.append(i % 13 == 0)
        }
        let reach = 28.0
        let enemyFn: (Int, Int) -> Bool = { a, b in a != b }
        let spatial = Set(
            NativeWorldStore.spatialPhysicalPairs(
                group: group,
                pts: pts,
                nations: nations,
                withdrawing: withdrawing,
                sea: false,
                reach: reach,
                enemy: enemyFn
            ).map { $0.0 * n + $0.1 }
        )
        var brute = Set<Int>()
        for i in 0..<n {
            for j in (i + 1)..<n {
                guard enemyFn(nations[i], nations[j]) else { continue }
                guard !withdrawing[i] && !withdrawing[j] else { continue }
                let dx = pts[i].x - pts[j].x, dy = pts[i].y - pts[j].y
                if dx * dx + dy * dy <= reach * reach {
                    brute.insert(i * n + j)
                }
            }
        }
        XCTAssertEqual(spatial, brute, "空间哈希网格接触结果必须与 O(G^2) 暴力判定完全一致")
    }

    // MARK: - 38.0.4 / 38.0.5 CommandSync, AIMD Pacer & MultiSessionRegistry

    func testCommandSyncJournalPacerAndMultiSessionIsolation() {
        let journal = CommandSyncJournal(maxEntries: 64)
        journal.reset(worldId: "world-test-381")
        let e1 = journal.append(day: 12, call: "setTax", args: ["n": 0, "value": "heavy"])
        let e2 = journal.append(day: 15, call: "setIndustrialMode", args: ["n": 0, "value": "war"])
        XCTAssertEqual(e1.seq, 1)
        XCTAssertEqual(e2.seq, 2)
        XCTAssertEqual(journal.count, 2)
        XCTAssertEqual(journal.entriesSince(seq: 1).count, 1)
        XCTAssertEqual(journal.entriesSince(seq: 1).first?.call, "setIndustrialMode")
        if let batch = journal.encodeBatch(sinceSeq: 0) {
            let decoded = CommandSyncJournal.decodeBatch(batch)
            XCTAssertEqual(decoded.count, 2)
        } else {
            XCTFail("CommandSyncJournal 批量编码失败")
        }

        var pacer = AdaptiveStreamPacer(initialBytesPerSec: 300_000, minBytesPerSec: 80_000, maxBytesPerSec: 1_500_000)
        let beforeCongest = pacer.targetBytesPerSec
        pacer.onCongestion()
        pacer.onCongestion()
        XCTAssertLessThan(pacer.targetBytesPerSec, beforeCongest)
        let backedOff = pacer.targetBytesPerSec
        for _ in 0..<8 { pacer.onAck(rttMs: 28, frameBytes: 12_000) }
        XCTAssertGreaterThan(pacer.targetBytesPerSec, backedOff)
        let interval = pacer.recommendedIntervalMs(baseIntervalMs: 33, frameBytes: 24_000)
        XCTAssertGreaterThanOrEqual(interval, 33)

        let reg = MultiSessionRegistry(maxRooms: 2)
        let rA = reg.room(for: "player-A")
        let rB = reg.room(for: "player-B")
        XCTAssertFalse(rA === rB)
        XCTAssertEqual(reg.activeRoomCount(), 2)
        _ = reg.room(for: "player-C")
        XCTAssertEqual(reg.activeRoomCount(), 2, "LRU 应淘汰最久未活跃会话，防止服务器内存泄漏")
    }

    // MARK: - 38.0.6 Bundled Real Offline GIS Pack (atlas_core_v2.lgg2) & 18 Strategic Straits

    func testBundledAtlasCoreV2LGG2LoadsAndVerifiesSHA256() throws {
        let url = v381ResourcesDirectory()
            .appendingPathComponent("HistoricalAtlas")
            .appendingPathComponent("atlas_core_v2.lgg2")
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path), "缺少离线打包产物 atlas_core_v2.lgg2")
        let data = try Data(contentsOf: url)
        let pack = try GISPackLoader.parse(data)

        XCTAssertEqual(pack.version, 2)
        XCTAssertEqual(pack.cellCount, 19_928)
        XCTAssertEqual(pack.basemaps.count, 7)
        XCTAssertGreaterThanOrEqual(pack.scenarios.count, 24)
        XCTAssertGreaterThanOrEqual(pack.straits.count, 18)

        let straitIds = Set(pack.straits.map(\.id))
        for expected in ["taiwan_strait", "tsushima_strait", "english_channel", "gibraltar_strait", "malacca_strait", "hormuz_strait", "suez_canal", "panama_canal", "bosporus_strait"] {
            XCTAssertTrue(straitIds.contains(expected), "缺少关键战略海峡：\(expected)")
        }
        for sc in pack.scenarios {
            XCTAssertFalse(sc.anchors.isEmpty, "剧本 \(sc.id) 缺少战略锚点")
        }
    }

    // MARK: - 38.0.7 Real Maritime Territory, Equidistant Median Line & Mesh

    func testMaritimeTerritoryPartitionAndMeshOnRealWorldMap() throws {
        let map = try WorldMap.load(directory: v381ResourcesDirectory().appendingPathComponent("World"))
        let owners = map.meta.provinces.map(\.nation)
        let colors = map.meta.nations.map { RGB(css: $0.color) ?? RGB(0.5, 0.6, 0.7) }
        var wars = Set<UInt64>()
        if map.meta.nations.count >= 2 {
            wars.insert(MaritimeTerritory.warPairKey(0, 1))
        }

        let built = MaritimeTerritory.buildMesh(
            map: map,
            owners: owners,
            nationColors: colors,
            warPairs: wars,
            emphasized: true
        )

        XCTAssertGreaterThan(built.fillVertices.count, 6 * 100, "领海与专属经济区填色顶点不应为空")
        XCTAssertEqual(built.fillVertices.count % 6, 0)
        XCTAssertGreaterThan(built.borderVertices.count, 8 * 20, "海上等距国界与领海界线不应为空")
        XCTAssertEqual(built.borderVertices.count % 8, 0)
        XCTAssertTrue(built.fillVertices.allSatisfy(\.isFinite))
        XCTAssertTrue(built.borderVertices.allSatisfy(\.isFinite))

        let totalTerritorial = built.partition.nationMetrics.values.reduce(0) { $0 + $1.territorialCells }
        let totalEEZ = built.partition.nationMetrics.values.reduce(0) { $0 + $1.eezCells }
        XCTAssertGreaterThan(totalTerritorial, 50)
        XCTAssertGreaterThan(totalEEZ, 50)
        XCTAssertFalse(built.partition.nationMetrics.isEmpty)
    }

    // MARK: - 38.0.8 MacroEconomy (No 20k-Gold 95% Hoard Cliff) & 38.0.9 Physical TradeRoutes

    func testMacroEconomyMaritimeStraitsAndTradeRoutesOnHistoricalScenario() throws {
        defer { cleanup() }
        let inputs = try loadInputsAndAtlas()
        let sc = try XCTUnwrap(HistoricalScenarios.scenario(id: "ww2_europe_1939"))
        var opt = NativeCreation.Options(
            seed: "v381-macro",
            template: "continents",
            count: sc.nations.count,
            cityCount: sc.provinceCount,
            relations: "historical",
            naming: "historical-names",
            cultures: []
        )
        opt.historicalScenario = sc
        opt.historicalRoute = "historical"
        let built = try NativeCreation.generate(opt, inputs: inputs, worldId: "v381-eu", runId: "run-v381")
        let engine = try NativeEngine(created: built)
        engine.enableAppRules()

        let r = engine.run
        let nations = r.world.nations.asArray
        XCTAssertGreaterThanOrEqual(nations.count, 4)
        let nid = nations[0].id.asString

        // 1. 核验废除 20,000 金 95% 悬崖没收：50,000 存款下的净收入与 5,000 存款下保持同量级（不再暴跌 95%）
        let lowGold = MacroEconomy.evaluate(r, nationId: nid, baseLandTax: 600, rawArmyCost: 100, openingGold: 5_000, production: 1.0, ethnic: "Maritime", updateInflation: false)
        let highGold = MacroEconomy.evaluate(r, nationId: nid, baseLandTax: 600, rawArmyCost: 100, openingGold: 50_000, production: 1.0, ethnic: "Maritime", updateInflation: false)
        XCTAssertGreaterThan(highGold.netBeforeArmy, lowGold.netBeforeArmy * 7 / 10, "高国库存款不应触发旧版 95% 没收悬崖")
        XCTAssertGreaterThan(lowGold.agricultureIncome, 0)
        XCTAssertGreaterThan(lowGold.industryIncome, 0)

        // 2. 核验工业动员体制切换实时生效
        let sw = engine.setIndustrialMode(0, "war")
        XCTAssertTrue(sw.ok)
        XCTAssertEqual(MacroEconomy.mode(r, nationId: nid), .war)
        let warMacro = MacroEconomy.evaluate(r, nationId: nid, baseLandTax: 600, rawArmyCost: 200, openingGold: 5_000, production: 1.0, ethnic: "Agriculture", updateInflation: false)
        XCTAssertLessThan(warMacro.adjustedArmyCost, 200, "战时工业应降低军费维持压力")

        // 3. 核验主权信用评级梯度
        XCTAssertEqual(MacroEconomy.creditRating(debt: 0, monthlyIncome: 500, inflationPct: 1.5, gold: 5000), "AAA")
        XCTAssertEqual(MacroEconomy.creditRating(debt: 25_000, monthlyIncome: 500, inflationPct: 18.0, gold: -8000), "D")

        // 4. 核验欧洲历史剧本海疆、英吉利海峡/丹麦海峡映射与实体海陆商路
        let maritimeSnap = MaritimeTerritory.evaluate(r)
        XCTAssertEqual(maritimeSnap.nations.count, nations.count)
        XCTAssertFalse(maritimeSnap.straits.isEmpty, "欧洲历史剧本应映射出英吉利海峡/丹麦海峡等真实战略海峡")

        let tradeSnap = TradeRoutes.evaluate(r)
        XCTAssertEqual(tradeSnap.networks.count, nations.count)
        XCTAssertFalse(tradeSnap.routes.isEmpty, "欧洲历史剧本应生成实体海陆商路")

        // 5. 推进 31 天跨越真实月度结算，验证零崩溃且写出四维财政账本
        engine.advance(days: 31)
        let finData = try XCTUnwrap(engine.financeInfo(0))
        let finJSON = try XCTUnwrap(try JSONSerialization.jsonObject(with: finData) as? [String: Any])
        XCTAssertNotNil(finJSON["agriculture"])
        XCTAssertNotNil(finJSON["industry"])
        XCTAssertNotNil(finJSON["commerce"])
        XCTAssertNotNil(finJSON["maritime"])
        XCTAssertNotNil(finJSON["creditRating"])
        XCTAssertEqual(finJSON["industrialMode"] as? String, "war")

        let tradeData = try XCTUnwrap(engine.tradeInfo(0))
        let tradeJSON = try XCTUnwrap(try JSONSerialization.jsonObject(with: tradeData) as? [String: Any])
        XCTAssertNotNil(tradeJSON["routes"])

        let viewData = engine.view("maritime")
        let viewJSON = try XCTUnwrap(try JSONSerialization.jsonObject(with: viewData) as? [String: Any])
        XCTAssertEqual((viewJSON["fills"] as? [String])?.count, r.world.provinces.length)
    }
}
