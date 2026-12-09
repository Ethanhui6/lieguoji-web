import XCTest
import Foundation
@testable import LieguojiCore

/// v39.1.4 终极全面进化集成验收套件（覆盖内容扩容 +50%、高拟真气候地形、零分配几何合并与确定性多核并行）。
final class V39NextGenEvolutionTests: XCTestCase {

    override func tearDown() {
        Session.uninstall()
        UnitKinds.enabled = false
        NationalSpirits.clearCache()
        ParallelEngine.enabled = true
        super.tearDown()
    }

    // MARK: - Wave 5: 奇观(20) · 地标(72) · 军事学说(14) · 国家精神(92)

    func testWave5WorldSystemsExpansionCountsAndUniqueness() {
        XCTAssertEqual(GrandSystems.wonders.count, 20, "世界奇观应完整扩充至 20 座")
        XCTAssertEqual(Set(GrandSystems.wonders.map(\.id)).count, 20, "世界奇观 ID 必须唯一")

        XCTAssertEqual(HistoricalDepthV176.landmarks.count, 72, "世界地理与历史地标应完整扩充至 72 座")
        XCTAssertEqual(Set(HistoricalDepthV176.landmarks.map(\.keyword)).count, 72, "历史地标关键词必须唯一")

        XCTAssertEqual(MilitaryDoctrines.catalog.count, 14, "军事学说目录应完整扩充至 14 套")

        XCTAssertEqual(NationalSpirits.allSpecs.count, 92, "国家精神图鉴应完整扩充至 92 条")
        XCTAssertEqual(Set(NationalSpirits.allSpecs.map(\.id)).count, 92, "国家精神 ID 必须唯一")
    }

    // MARK: - Wave 6 & 7: 38 剧本 · 537 国名录 · 890 历史事件 DAG 零错零警告

    func testWave6And7ScenariosRosterAndEventsIntegrity() {
        XCTAssertEqual(HistoricalScenarios.allScenarios.count, 38, "官方与扩展剧本总数应为 38 部")
        XCTAssertEqual(HistoricalScenarios.expansionScenariosV39.count, 13, "v39 旗舰资料片应新增 13 部史诗剧本")
        XCTAssertEqual(HistoricalScenarios.expansionBriefingsV39.count, 13, "v39 新增 13 部剧本均应配置简报")

        let newIds = Set(HistoricalScenarios.expansionScenariosV39.map(\.id))
        let briefingIds = Set(HistoricalScenarios.expansionBriefingsV39.map(\.scenarioId))
        XCTAssertEqual(newIds, briefingIds, "v39 新增剧本与简报 ID 必须一一对应")

        for sc in HistoricalScenarios.expansionScenariosV39 {
            XCTAssertGreaterThanOrEqual(sc.nations.count, 6, "新剧本 \(sc.id) 至少包含 6 个史实势力")
            XCTAssertNotNil(HistoricalRoster.scenarios[sc.id], "新剧本 \(sc.id) 必须存在于 historical_roster_v1.lgcp")
            XCTAssertEqual(
                HistoricalRoster.scenarios[sc.id]?.count, sc.nations.count,
                "新剧本 \(sc.id) 名录国家数必须与剧本定义严格一致"
            )
            let scEvents = HistoricalEvents.allEvents.filter { $0.scenarioIds.contains(sc.id) }
            XCTAssertGreaterThanOrEqual(scEvents.count, 20, "新剧本 \(sc.id) 应至少配置 20 条史实事件链")
        }

        let rosterTotalNations = HistoricalRoster.scenarios.values.reduce(0) { $0 + $1.count }
        XCTAssertEqual(HistoricalRoster.scenarios.count, 38)
        XCTAssertEqual(rosterTotalNations, 537)

        let report = HistoricalEvents.validateCatalog()
        XCTAssertEqual(report.totalEvents, 890)
        XCTAssertTrue(report.errors.isEmpty, "事件 DAG 必须零错误: \(report.errors)")
        XCTAssertTrue(report.warnings.isEmpty, "事件 DAG 必须零警告: \(report.warnings)")
    }

    // MARK: - Wave 3: 寒冬高纬与春泥季风行军惩罚

    func testWave3SeasonalWinterAndMudMarchMultipliers() {
        let summerPlain = WorldSeason.mudAndSnowMarchMultiplier(
            month: 7, biome: 4, mountain: false, plateau: false, latitudeRatio: 0.55
        )
        let winterHighLat = WorldSeason.mudAndSnowMarchMultiplier(
            month: 1, biome: 8, mountain: false, plateau: false, latitudeRatio: 0.12
        )
        let winterPlateau = WorldSeason.mudAndSnowMarchMultiplier(
            month: 12, biome: 4, mountain: true, plateau: true, latitudeRatio: 0.45
        )
        let springRasputitsa = WorldSeason.mudAndSnowMarchMultiplier(
            month: 4, biome: 4, mountain: false, plateau: false, latitudeRatio: 0.20
        )

        XCTAssertGreaterThanOrEqual(summerPlain, 0.95)
        XCTAssertLessThan(winterHighLat, summerPlain * 0.85, "高纬严冬必须显著拖慢陆军机动")
        XCTAssertLessThan(winterPlateau, summerPlain * 0.85, "高原严寒山地冬季行军应受显著惩罚")
        XCTAssertLessThan(springRasputitsa, summerPlain, "高纬春融翻浆期应带来泥泞迟滞")
    }

    // MARK: - Wave 8: Regions.mergeRing 零字典连续边快路径与原字典路径逐位等价

    func testWave8MergeRingFastPathMatchesDictionaryPathBitForBit() {
        func v(_ id: Int, _ x: Double, _ y: Double) -> Regions.Vertex {
            Regions.Vertex(id: UInt64(id), x: x, y: y)
        }
        var scratchFast = Regions.MergeRingScratch()
        var scratchDict = Regions.MergeRingScratch()

        // 1. 两个三角形，覆盖 startA = 0, 1, 2 全部三种公共边位置
        let triCases: [([Regions.Vertex], [Regions.Vertex])] = [
            ([v(0, 0, 0), v(1, 1, 0), v(2, 0, 1)], [v(1, 1, 0), v(0, 0, 0), v(3, 1, -1)]),
            ([v(0, 0, 0), v(1, 1, 0), v(2, 0, 1)], [v(2, 0, 1), v(1, 1, 0), v(3, 1, 1)]),
            ([v(0, 0, 0), v(1, 1, 0), v(2, 0, 1)], [v(0, 0, 0), v(2, 0, 1), v(3, -1, 0)]),
        ]
        for (idx, (a, b)) in triCases.enumerated() {
            let fast = Regions.mergeRing(a, b, maxVertices: 200, expectedShared: 1, scratch: &scratchFast)
            let dict = Regions.mergeRing(a, b, maxVertices: 200, expectedShared: 0, scratch: &scratchDict)
            XCTAssertNotNil(fast, "三角形快路径 case \(idx) 应成功合并")
            XCTAssertEqual(fast?.map(\.id), dict?.map(\.id), "三角形快路径 case \(idx) 顶点序必须与字典路径逐位一致")
        }

        // 2. 连续 2 条公共边（包含中部与回绕 startA = 3 两种情形）
        let quadMidA = [v(0, 0, 0), v(1, 1, 0), v(2, 2, 0), v(3, 1, 1)]
        let quadMidB = [v(3, 1, 1), v(2, 2, 0), v(1, 1, 0), v(4, 2, 1)]
        let fastMid = Regions.mergeRing(quadMidA, quadMidB, maxVertices: 200, expectedShared: 2, scratch: &scratchFast)
        let dictMid = Regions.mergeRing(quadMidA, quadMidB, maxVertices: 200, expectedShared: 0, scratch: &scratchDict)
        XCTAssertNotNil(fastMid)
        XCTAssertEqual(fastMid?.map(\.id), dictMid?.map(\.id), "2-边中部合并必须逐位等价")

        let quadWrapA = [v(0, 0, 0), v(1, 1, 0), v(2, 1, 1), v(3, 0, 1)]
        let quadWrapB = [v(1, 1, 0), v(0, 0, 0), v(3, 0, 1), v(4, -1, 0.5)]
        let fastWrap = Regions.mergeRing(quadWrapA, quadWrapB, maxVertices: 200, expectedShared: 2, scratch: &scratchFast)
        let dictWrap = Regions.mergeRing(quadWrapA, quadWrapB, maxVertices: 200, expectedShared: 0, scratch: &scratchDict)
        XCTAssertNotNil(fastWrap)
        XCTAssertEqual(fastWrap?.map(\.id), dictWrap?.map(\.id), "2-边首尾回绕合并必须逐位等价")

        // 3. 尖点接触（非公共边处出现重复顶点 5）必须返回 nil，与字典路径一致
        let pinchA = [v(0, 0, 0), v(1, 1, 0), v(2, 1, 1), v(5, 0, 2), v(7, -1, 1)]
        let pinchB = [v(1, 1, 0), v(0, 0, 0), v(6, -1, -1), v(5, 0, 2), v(8, 2, -1)]
        let fastPinch = Regions.mergeRing(pinchA, pinchB, maxVertices: 200, expectedShared: 1, scratch: &scratchFast)
        let dictPinch = Regions.mergeRing(pinchA, pinchB, maxVertices: 200, expectedShared: 0, scratch: &scratchDict)
        XCTAssertNil(fastPinch)
        XCTAssertNil(dictPinch)
    }

    // MARK: - Wave 8: ParallelEngine.deterministicMapPerItem 异构确定性并发验证

    func testWave8DeterministicMapPerItemOrderParity() {
        let items = (0..<64).map { $0 }
        func work(_ idx: Int, _ val: Int) -> UInt64 {
            var acc: UInt64 = UInt64(val &+ 1) &* 0x9e3779b97f4a7c15
            let rounds = (val % 7 == 0) ? 400 : 25
            for r in 0..<rounds {
                acc = (acc ^ UInt64(r &+ idx)) &* 1099511628211
            }
            return acc
        }

        ParallelEngine.enabled = false
        let serial = ParallelEngine.deterministicMapPerItem(items, minItems: 2, transform: work)
        ParallelEngine.enabled = true
        let parallel = ParallelEngine.deterministicMapPerItem(items, minItems: 2, transform: work)

        XCTAssertEqual(parallel, serial, "异构逐项并行映射结果必须与单线程严格逐位一致")
    }
}
