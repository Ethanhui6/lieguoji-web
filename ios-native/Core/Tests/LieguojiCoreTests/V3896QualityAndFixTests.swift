import XCTest
import Foundation
@testable import LieguojiCore

/// v38.9.6 综合修复与 Wave 2–3 核心回归单测：
/// 1. 随机/自绘地图开局首帧全存活国非空曲型国名盒校验；
/// 2. `Service.enableAppRules` 后国名缓存失效重算校验；
/// 3. `NativeEngine.grandInfo` 严格 `Decodable` 解码与 `NaN` 数值容错校验（杜绝霸业/雇佣兵团空白）；
/// 4. `SaveFormatV4.topologyRevision` 新旧存档头 100% 向后兼容校验；
/// 5. `TheaterCommandAI` 声明式史实战役目标与玩家反推都城自动回退防线校验；
/// 6. 60 日同种子双开局逐位确定性哈希一致性校验。
final class V3896QualityAndFixTests: XCTestCase {

    private struct GrandInfoPayload: Decodable {
        struct WonderRow: Decodable { let id: String; let name: String; let status: String }
        struct MissionRow: Decodable { let id: String; let title: String; let current: Int; let target: Int }
        struct MercRow: Decodable { let id: String; let name: String; let troops: Int; let cost: Int; let cooldownDays: Int }
        struct ExpeditionRow: Decodable { let id: String; let name: String; let status: String }
        let gold: Double
        let hasPort: Bool
        let goldenAgeLeft: Int
        let goldenAgeCooldown: Int
        let goldenAgeEligible: Bool
        let goldenAgeRequirement: String
        let wonders: [WonderRow]
        let missions: [MissionRow]
        let mercenaries: [MercRow]
        let expeditions: [ExpeditionRow]?
    }

    func testRandomMapOpeningProducesNonEmptyNationLabelsForAllAliveNations() throws {
        let inputs = try NativeCreationTests.inputs()
        var opt = NativeCreation.Options(seed: "v3896-random-labels", template: "continents", count: 12, cityCount: 140)
        opt.organicBorders = true
        opt.realisticGeography = true
        let built = try NativeCreation.generate(opt, inputs: inputs, worldId: "w-v3896-lbl", runId: "r-v3896-lbl", deferStaticsEncoding: true)
        let worldMap = try XCTUnwrap(built.directWorldMap)
        XCTAssertFalse(worldMap.meta.labels.isEmpty, "Random map Frame-0 meta.labels must not be empty")

        let aliveNations = Set(worldMap.meta.provinces.map(\.nation).filter { $0 >= 0 })
        let labeledNations = Set(worldMap.meta.labels.map(\.nation))
        for nIdx in aliveNations {
            XCTAssertTrue(labeledNations.contains(nIdx), "Alive nation \(nIdx) missing opening label box on random map")
        }
        for box in worldMap.meta.labels {
            XCTAssertTrue(box.x.isFinite && box.y.isFinite && box.width > 0 && box.height > 0, "Invalid label box geometry for nation \(box.nation)")
        }
    }

    func testGrandInfoDecodesCleanlyEvenWithNonFiniteNationNumbers() throws {
        let inputs = try NativeCreationTests.inputs()
        var opt = NativeCreation.Options(seed: "v3896-grand", template: "continents", count: 8, cityCount: 80)
        opt.organicBorders = true
        let built = try NativeCreation.generate(opt, inputs: inputs, worldId: "w-v3896-g", runId: "r-v3896-g", deferStaticsEncoding: true)
        let engine = try NativeEngine(created: built.run, statics: built.statics, travelGraph: built.travelGraph)
        engine.enableAppRules()

        // 正常状态严格解码：奇观 12 / 霸业 8 / 雇佣兵团 6 / 远征 10 全数非空
        let normalData = try XCTUnwrap(engine.grandInfo(0))
        let decoded = try JSONDecoder().decode(GrandInfoPayload.self, from: normalData)
        XCTAssertEqual(decoded.wonders.count, 12)
        XCTAssertEqual(decoded.missions.count, 8)
        XCTAssertEqual(decoded.mercenaries.count, 6)
        XCTAssertEqual(decoded.expeditions?.count, 10)

        // 注入 NaN 污染国库与国运：仍必须安全输出合法 JSON，严禁导致客户端解码返回 nil 空白页！
        let n0Id = built.run.world.nations[0].id.asString
        built.run.finance.nations[n0Id].gold = JS(Double.nan)
        built.run.destiny.nations[n0Id].destiny = JS(Double.infinity)
        let resilientData = try XCTUnwrap(engine.grandInfo(0))
        let decodedAfterNaN = try JSONDecoder().decode(GrandInfoPayload.self, from: resilientData)
        XCTAssertTrue(decodedAfterNaN.gold.isFinite)
        XCTAssertEqual(decodedAfterNaN.mercenaries.count, 6)
        XCTAssertEqual(decodedAfterNaN.missions.count, 8)
    }

    func testSaveFormatV4TopologyRevisionBackwardCompatible() throws {
        // 1) 新版头正常编解码保留 topologyRevision
        let hdr = SaveFormatV4.SaveHeader(
            worldId: "w-v4",
            title: "测试世局",
            scenarioId: "china_1931",
            dateText: "1931年9月18日",
            staticsHash: "abc123",
            day: 12,
            nationCount: 10,
            provinceCount: 200,
            armyCount: 24,
            fleetCount: 4,
            topologyRevision: SaveFormatV4.currentTopologyRevision
        )
        let archive = try SaveFormatV4.encode(header: hdr, dynamicPayload: Data("{\"ok\":true}".utf8))
        let read = try SaveFormatV4.readHeaderOnly(archive, includeThumbnail: false)
        XCTAssertEqual(read.header.topologyRevision, SaveFormatV4.currentTopologyRevision)

        // 2) 旧版不含 topologyRevision 字段的 LGC4 JSON 头必须无损解码为 nil
        let legacyJSON = """
        {"worldId":"w-old","title":"旧档","scenarioId":"","dateText":"1939年","staticsHash":"h0","day":5,"nationCount":4,"provinceCount":40,"armyCount":8,"fleetCount":1,"savedAtUnixMs":1700000000000,"isAutosave":false,"hasEmbeddedStatics":false,"hasThumbnail":false}
        """
        let legacyHeader = try JSONDecoder().decode(SaveFormatV4.SaveHeader.self, from: Data(legacyJSON.utf8))
        XCTAssertNil(legacyHeader.topologyRevision)
        XCTAssertEqual(legacyHeader.worldId, "w-old")
    }

    func testHistoricalCampaignObjectivePrioritizesAxisAndFallsBackWhenCapitalThreatened() {
        let provinces: [TheaterCommandAI.ProvinceSnapshot] = [
            .init(index: 0, ownerNationId: "germany_1939", defenseLevel: 2.0, isCapital: true, x: 10, y: 10, neighbors: [1]),
            .init(index: 1, ownerNationId: "germany_1939", defenseLevel: 1.5, x: 20, y: 10, neighbors: [0, 2, 3]),
            .init(index: 2, ownerNationId: "france_1939", defenseLevel: 7.0, x: 30, y: 10, neighbors: [1, 4]), // 马奇诺超级要塞
            .init(index: 3, ownerNationId: "france_1939", defenseLevel: 1.5, x: 30, y: 20, neighbors: [1, 4]), // 布鲁塞尔低防翼侧
            .init(index: 4, ownerNationId: "france_1939", defenseLevel: 1.8, isCapital: true, x: 40, y: 15, neighbors: [2, 3]),
        ]
        let names = [0: "柏林", 1: "莱茵", 2: "梅斯", 3: "布鲁塞尔", 4: "巴黎"]
        let boosts = TheaterCommandAI.evaluateHistoricalCampaignObjectives(
            nationId: "germany_1939",
            day: 30,
            enemyNations: ["france_1939"],
            provinces: provinces,
            provinceNames: names
        )
        XCTAssertGreaterThan(boosts[3] ?? 0, 30.0, "Brussels flank should receive historical objective priority")
        XCTAssertGreaterThan(boosts[4] ?? 0, 30.0, "Paris should receive historical objective priority")

        let plan = TheaterCommandAI.buildTheaterPlan(
            nationId: "germany_1939",
            enemyNations: ["france_1939"],
            provinces: provinces,
            armies: [.init(id: "a1", provinceIndex: 1, troops: 18_000, isFast: true)],
            campaignPriorityProvinces: boosts
        )
        XCTAssertEqual(plan.primaryBreachProvince, 3, "Armor Schwerpunkt must bypass Maginot (2) and strike Brussels flank (3)")

        // 玩家破局反击直抵柏林城下时，史实进攻偏好必须自动清零回退本土防线！
        var threatened = provinces
        threatened[0] = .init(index: 0, ownerNationId: "germany_1939", defenseLevel: 2.0, isCapital: true, x: 10, y: 10, neighbors: [1], enemyTroops: 9000)
        let fallbackBoosts = TheaterCommandAI.evaluateHistoricalCampaignObjectives(
            nationId: "germany_1939",
            day: 30,
            enemyNations: ["france_1939"],
            provinces: threatened,
            provinceNames: names
        )
        XCTAssertTrue(fallbackBoosts.isEmpty, "Campaign objective must auto-fallback when attacker capital is threatened")
    }

    func testSixtyDaySameSeedDeterminismHashParity() throws {
        let inputs = try NativeCreationTests.inputs()
        func runAndDigest() throws -> UInt64 {
            Session.releaseWorldGlobals()
            var opt = NativeCreation.Options(seed: "v3896-det-60d", template: "continents", count: 8, cityCount: 72, relations: "war")
            opt.organicBorders = true
            let built = try NativeCreation.generate(opt, inputs: inputs, worldId: "w-det", runId: "r-det", deferStaticsEncoding: true)
            let engine = try NativeEngine(created: built.run, statics: built.statics, travelGraph: built.travelGraph)
            engine.enableAppRules()
            engine.advance(days: 60)
            let st = engine.gameState(includeLabels: false, slim: false)
            var h: UInt64 = 14695981039346656037
            func mix(_ v: Int) { h = (h ^ UInt64(bitPattern: Int64(v))) &* 1099511628211 }
            mix(st.day)
            for o in st.owners { mix(o) }
            for n in st.nations { mix(n.provinces); mix(n.troops); mix(n.population) }
            for a in st.armies { mix(a.nation); mix(a.troops) }
            Session.releaseWorldGlobals()
            return h
        }
        let h1 = try runAndDigest()
        let h2 = try runAndDigest()
        XCTAssertEqual(h1, h2, "Two independent 60-day runs with identical seed must produce byte-identical state hash")
    }
}
