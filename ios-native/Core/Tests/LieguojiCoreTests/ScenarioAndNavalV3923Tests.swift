import XCTest
@testable import LieguojiCore

final class ScenarioAndNavalV3923Tests: XCTestCase {

    func testCoreAndArchivedScenarioPartitionPreservesAll38() {
        let core = HistoricalScenarios.coreScenarios
        let archived = HistoricalScenarios.archivedScenarios
        let all = HistoricalScenarios.allScenarios
        XCTAssertEqual(core.count, 12, "主入口应聚焦最初 12 部基础核心剧本")
        XCTAssertEqual(archived.count, all.count - 12)
        XCTAssertGreaterThanOrEqual(all.count, 38)
        let coreIds = Set(core.map(\.id))
        let archivedIds = Set(archived.map(\.id))
        XCTAssertTrue(coreIds.isDisjoint(with: archivedIds), "核心剧本与归档剧本 ID 不得重叠")
        XCTAssertEqual(coreIds.union(archivedIds), Set(all.map(\.id)))
    }

    func testFiveStageAmphibiousPhaseRawValuesAndLegacyCompatibility() {
        XCTAssertEqual(OperationalAI.AmphibiousPhase(rawValue: "staging"), .staging)
        XCTAssertEqual(OperationalAI.AmphibiousPhase(rawValue: "securing_sea"), .securingSea)
        XCTAssertEqual(OperationalAI.AmphibiousPhase(rawValue: "embarking"), .embarking)
        XCTAssertEqual(OperationalAI.AmphibiousPhase(rawValue: "crossing"), .crossing)
        XCTAssertEqual(OperationalAI.AmphibiousPhase(rawValue: "landing"), .landing)
        XCTAssertEqual(OperationalAI.AmphibiousPhase(rawValue: "launching"), .launching)
        XCTAssertEqual(OperationalAI.AmphibiousPhase(rawValue: "reinforcing"), .reinforcing)
    }
}
