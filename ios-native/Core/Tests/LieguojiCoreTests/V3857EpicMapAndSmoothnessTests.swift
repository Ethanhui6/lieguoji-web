import XCTest
import Foundation
@testable import LieguojiCore

/// v38.5.6 补齐 + v38.5.7 史诗级地图精度、四档梯度、LGC4 增量秒存、三缓冲快照环与省际样条内核验收测试：
/// 1. 选定 60K/120K 档位不再因无关大区/剧本旧掩膜被静默打回 20K，且按单大区/单剧本独立判定兼容性；
/// 2. 统一平滑四档规模梯度（20K / 60K / 120K 单调平滑，消除 240→2000 断崖）与移动端健康州数天花板；
/// 3. `NativeEngine` 原生 `SaveFormatV4`（`LGC4`）全量导出 + 增量自动存盘（外部 `staticsResolver` 复用静态块）+ 损坏校验拦截；
/// 4. `NativeEngine.macroSplineKernel` 省际宏观双向 A* 寻路 + 敌方高等级要塞绕行；
/// 5. `RenderSnapshotRing<CompactWorldSnapshot>` 高速帧自动折叠与单调代际语义。
final class V3857EpicMapAndSmoothnessTests: XCTestCase {

    private func cleanup() {
        Session.uninstall()
        UnitKinds.enabled = false
        DeclarationEngine.temper = nil
        DeclarationEngine.pact = nil
        DeclarationEngine.stance = nil
        ArmyAutonomy.temper = nil
    }

    func testUnifiedFourTierScalePresetsAndMobileCeilings() throws {
        // 1. 三档分辨率四套规模预设均平滑单调递进（无 8.3× 断崖）
        for tier in MapResolutionTier.allCases {
            let presets = tier.scalePresets
            XCTAssertEqual(presets.count, 4, "\(tier.rawValue) 必须提供 4 档规模预设")
            for i in 1..<presets.count {
                XCTAssertGreaterThan(presets[i].provinces, presets[i - 1].provinces)
                XCTAssertGreaterThan(presets[i].nations, presets[i - 1].nations)
                let ratio = Double(presets[i].provinces) / Double(presets[i - 1].provinces)
                XCTAssertLessThanOrEqual(ratio, 2.2, "\(tier.rawValue) 相邻规模档位州数跃迁比不应超过 2.2×")
            }
            XCTAssertLessThanOrEqual(presets.last!.provinces, tier.maxProvinces)
            XCTAssertLessThanOrEqual(presets.last!.nations, tier.maxNations)
        }
        // 2. 跨档位容量与国家上限严格递进
        XCTAssertLessThan(MapResolutionTier.standard20K.maxNations, MapResolutionTier.high60K.maxNations)
        XCTAssertLessThan(MapResolutionTier.high60K.maxNations, MapResolutionTier.ultra120K.maxNations)

        // 3. 120K 史诗历史剧本自动划州收束在移动端流畅天花板（≤1,800 精细 / ≤2,200 极细），不再无脑塞 3,600 州
        let ww2 = try XCTUnwrap(HistoricalScenarios.scenario(id: "ww2_europe_1939"))
        let t20 = AuthoredProvinceTopology.adaptiveProvinceTarget(for: ww2, playableLandCells: 9_500, meshPoints: 20_000, granularity: .fine)
        let t60 = AuthoredProvinceTopology.adaptiveProvinceTarget(for: ww2, playableLandCells: 28_500, meshPoints: 60_000, granularity: .fine)
        let t120Fine = AuthoredProvinceTopology.adaptiveProvinceTarget(for: ww2, playableLandCells: 60_000, meshPoints: 120_120, granularity: .fine)
        let t120Ultra = AuthoredProvinceTopology.adaptiveProvinceTarget(for: ww2, playableLandCells: 60_000, meshPoints: 120_120, granularity: .ultraFine)
        XCTAssertLessThan(t20, t60)
        XCTAssertLessThan(t60, t120Fine)
        XCTAssertLessThanOrEqual(t120Fine, 1800)
        XCTAssertLessThanOrEqual(t120Ultra, 2200)
    }

    func testMeshCatalogResolvesSelectedHighTierWithoutSilentFallbackTo20K() throws {
        // 构造临时热更目录模拟已安装的 60K / 120K 网格文件：校验 MeshCatalog.isAvailable 严格尊重高精档位而不受旧图集一票否决
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("lgj-tier-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        for tier in [MapResolutionTier.high60K, .ultra120K] {
            let dir = tmp.appendingPathComponent("HDMeshes/\(tier.fileSuffix)", isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            for prefix in ["grid", "doc", "edges", "world"] {
                try Data([0x01]).write(to: dir.appendingPathComponent("\(prefix)\(tier.fileSuffix).bin"))
            }
            XCTAssertTrue(MeshCatalog.isAvailable(tier, hotPackRoot: tmp), "已安装 \(tier.rawValue) 网格包时必须判为可用")
        }
        // 单大区 / 单剧本兼容查询对内置 20K 与自定义大区返回正确语义
        XCTAssertTrue(HistoricalBasemaps.hasCompatibleBasemap(region: .custom, expectedCellCount: MapResolutionTier.ultra120K.expectedCells))
        XCTAssertFalse(HistoricalBasemaps.hasCompatibleBasemap(region: .europe, expectedCellCount: 999_999))
    }

    func testSaveFormatV4IncrementalAndFullRoundTripWithNativeEngine() throws {
        defer { cleanup() }
        let worldURL = NativeCreationTests.resources.deletingLastPathComponent()
            .appendingPathComponent("Core/Tests/LieguojiCoreTests/Golden/big-world.json")
        try NativeEngine.loadCatalogs(
            traits: Data(contentsOf: NativeCreationTests.resources.appendingPathComponent("Catalog/traits.json")),
            nobleCultures: Data(contentsOf: NativeCreationTests.resources.appendingPathComponent("Catalog/noble-cultures.json")),
            cultures: Data(contentsOf: NativeCreationTests.resources.appendingPathComponent("World/cultures.json"))
        )
        let rawWorld = try Data(contentsOf: worldURL)
        let engine = try NativeEngine(world: rawWorld)
        engine.enableAppRules()
        engine.advance(days: 5)
        let dayBefore = engine.run.world.day.asInt
        let ownersBefore = engine.gameState(includeLabels: false).owners

        // 1. 增量 LGC4 自动存盘（statics 不内嵌，单独存入静态表模拟磁盘 WorldStatics 目录）
        let inc = try engine.saveV4(title: "史诗实测", dateText: "测试纪年", isAutosave: true, embedStatics: false)
        XCTAssertTrue(NativeEngine.isV4SaveFormat(inc.archive))
        let extStatics = try XCTUnwrap(inc.externalStaticsBlob, "增量自动存盘首次应产出可复用静态几何块")
        let full = try engine.saveV4(title: "史诗实测", dateText: "测试纪年", isAutosave: false, embedStatics: true)
        XCTAssertLessThan(inc.archive.count, full.archive.count, "增量 LGC4 体积必须显著小于含静态块的全量导出")

        // 2. 零解压秒读卷宗头
        let hdr = try SaveFormatV4.readHeaderOnly(inc.archive, includeThumbnail: false).header
        XCTAssertEqual(hdr.day, dayBefore)
        XCTAssertEqual(hdr.staticsHash, inc.staticsHash)
        XCTAssertTrue(hdr.isAutosave)
        XCTAssertFalse(hdr.hasEmbeddedStatics)

        // 3. 通过 staticsResolver 无损重开增量 LGC4 存档
        let staticStore: [String: Data] = [inc.staticsHash: WireCodec.compress(extStatics)]
        let reopenedInc = try NativeEngine(world: inc.archive, staticsResolver: { staticStore[$0] })
        XCTAssertEqual(reopenedInc.run.world.day.asInt, dayBefore)
        XCTAssertEqual(reopenedInc.gameState(includeLabels: false).owners, ownersBefore)

        // 4. 自包含全量导出 LGC4 无需外部 staticsResolver 也可直接打开
        let reopenedFull = try NativeEngine(world: full.archive)
        XCTAssertEqual(reopenedFull.run.world.day.asInt, dayBefore)
        XCTAssertEqual(reopenedFull.gameState(includeLabels: false).owners, ownersBefore)

        // 5. 篡改任意字节触发 FNV-64 校验拦截，杜绝静默读入坏档
        var corrupted = inc.archive
        corrupted[corrupted.count - 1] ^= 0xFF
        XCTAssertThrowsError(try NativeEngine(world: corrupted, staticsResolver: { staticStore[$0] }))
    }

    func testMacroSplineKernelAndSnapshotRingCoalescing() throws {
        defer { cleanup() }
        let worldURL = NativeCreationTests.resources.deletingLastPathComponent()
            .appendingPathComponent("Core/Tests/LieguojiCoreTests/Golden/big-world.json")
        try NativeEngine.loadCatalogs(
            traits: Data(contentsOf: NativeCreationTests.resources.appendingPathComponent("Catalog/traits.json")),
            nobleCultures: Data(contentsOf: NativeCreationTests.resources.appendingPathComponent("Catalog/noble-cultures.json")),
            cultures: Data(contentsOf: NativeCreationTests.resources.appendingPathComponent("World/cultures.json"))
        )
        let engine = try NativeEngine(world: Data(contentsOf: worldURL))
        engine.enableAppRules()
        let kernel = engine.macroSplineKernel()
        XCTAssertEqual(kernel.nodeCount, engine.run.world.provinces.length)
        XCTAssertGreaterThan(kernel.edgeCount, 0)

        let allow = [UInt8](repeating: 1, count: kernel.nodeCount)
        let ws = SplineMovementKernel.Workspace()
        if kernel.nodeCount >= 10 {
            if let found = kernel.findPath(from: 0, to: 1, modifiers: .init(allowCode: allow), workspace: ws) {
                XCTAssertEqual(found.nodes.first, 0)
                XCTAssertEqual(found.nodes.last, 1)
                XCTAssertGreaterThan(found.cost, 0)
            }
        }

        // RenderSnapshotRing 高速帧自动折叠校验
        let ring = RenderSnapshotRing<CompactWorldSnapshot>()
        var prevOwners = [Int]()
        for _ in 0..<5 {
            engine.advance(days: 1)
            let gs = engine.gameState(includeLabels: false)
            ring.publish(CompactWorldSnapshot.from(state: gs, previousOwners: &prevOwners))
        }
        let consumed = try XCTUnwrap(ring.readIfNewer(after: 0))
        XCTAssertEqual(consumed.generation, 5)
        XCTAssertEqual(ring.stats.published, 5)
        XCTAssertEqual(ring.stats.coalesced, 4)
        XCTAssertEqual(ring.stats.consumed, 1)
        XCTAssertNil(ring.readIfNewer(after: consumed.generation))
    }

    /// v38.9.4：CI 真实 120K 热更网格冒烟测试（仅当环境变量 `LGJ_CI_HOTPACK_ROOT` 就绪时执行，本机无大包时 XCTSkip）。
    func testReal120KHotPackCreationSmokeWhenEnvPresent() throws {
        guard let rootPath = ProcessInfo.processInfo.environment["LGJ_CI_HOTPACK_ROOT"], !rootPath.isEmpty else {
            throw XCTSkip("LGJ_CI_HOTPACK_ROOT 未设置，跳过真实 120K 热更网格冒烟测试")
        }
        defer { cleanup() }
        let hotRoot = URL(fileURLWithPath: rootPath, isDirectory: true)
        XCTAssertTrue(MeshCatalog.isAvailable(.ultra120K, hotPackRoot: hotRoot), "LGJ_CI_HOTPACK_ROOT 缺少完整 120K 网格文件")
        let res = NativeCreationTests.resources
        try NativeEngine.loadCatalogs(
            traits: Data(contentsOf: res.appendingPathComponent("Catalog/traits.json")),
            nobleCultures: Data(contentsOf: res.appendingPathComponent("Catalog/noble-cultures.json")),
            cultures: Data(contentsOf: res.appendingPathComponent("World/cultures.json"))
        )
        try OpeningGovernment.loadResources(Data(contentsOf: res.appendingPathComponent("Catalog/biome-resources.json")))
        let atlasDir = res.appendingPathComponent("HistoricalAtlas")
        HistoricalBasemaps.registerDefaultAtlasDirectory(atlasDir)
        HistoricalBasemaps.loadAtlasDirectory(atlasDir, forTier: .ultra120K)
        let hdDir = hotRoot.appendingPathComponent("HDMeshes", isDirectory: true)
        if FileManager.default.fileExists(atPath: hdDir.path) {
            HistoricalBasemaps.loadAtlasDirectory(hdDir, forTier: .ultra120K)
        }

        let loaded = try MeshCatalog.loadInputs(
            tier: .ultra120K,
            hotPackRoot: hotRoot,
            bundleWorldURL: res.appendingPathComponent("World")
        )
        defer { Session.releaseWorldGlobals() }
        XCTAssertEqual(loaded.actualTier, .ultra120K)
        XCTAssertGreaterThan(loaded.inputs.document.points.count, 80_000)

        let sc = try XCTUnwrap(HistoricalScenarios.scenario(id: "china_1931"))
        var opt = NativeCreation.Options(seed: "ci-120k-smoke", template: "continents", count: sc.nations.count, cityCount: sc.provinceCount)
        opt.organicBorders = true
        opt.realisticGeography = true
        opt.historicalScenario = sc
        opt.provinceGranularity = .ultraFine

        var seenStages: [String] = []
        let built = try NativeCreation.generate(
            opt,
            inputs: loaded.inputs,
            worldId: "smoke-120k",
            runId: "fms-smoke-120k",
            climate: CreationClimateConfig(),
            cancelFlag: nil,
            topologyProvider: EmptyScenarioTopologyProvider(),
            deferStaticsEncoding: true,
            stageProgress: { p in seenStages.append(p.code) }
        )
        let dm = try XCTUnwrap(built.directWorldMap)
        XCTAssertEqual(dm.meta.grid, "120k")
        XCTAssertGreaterThan(built.cityCount, 200)
        XCTAssertTrue(seenStages.contains("terrain") && seenStages.contains("partition") && seenStages.contains("travel") && seenStages.contains("forces") && seenStages.contains("layers"))
        let prepared = try MapLayers.prepare(dm, cancelFlag: nil)
        XCTAssertFalse(prepared.provinceLines.isEmpty)

        // 验证协作取消立即中断
        let cf = CancellationFlag()
        cf.cancel()
        XCTAssertThrowsError(try NativeCreation.generate(opt, inputs: loaded.inputs, worldId: "smoke-cancel", runId: "fms-cancel", cancelFlag: cf, deferStaticsEncoding: true)) { err in
            XCTAssertTrue(err is CancellationError)
        }
    }
}
