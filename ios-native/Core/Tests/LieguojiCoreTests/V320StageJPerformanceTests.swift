import XCTest
import Foundation
@testable import LieguojiCore

/// v32.0.0（Build 242）Stage J 性能深化回归门禁测试：
/// 1. `People.charismaOnly` 与完整 `People.skills(p).charisma` 在全体存活人物（含全部历史与附加特质）100% 逐位一致；
/// 2. `Nobility` 单遍双性别婚配池 + O(1) 整型族谱索引 + `maintainCollateral` 增量追加旁系（免同日反复全扫 3,000+ 人物）100% 保持确定性；
/// 3. `TravelGraph` 直读 `allowTable` 无闭包寻路与扩容 `FlowFieldStore`（2048 路线 / 256 流场）在 31 日双局（不经中间 `cleanup()`）保持 100% 确定性重放一致。
final class V320StageJPerformanceTests: XCTestCase {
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
        let built = try NativeCreation.generate(opt, inputs: inputs, worldId: "v32-\(seed)", runId: "run-\(seed)")
        let engine = try NativeEngine(created: built)
        engine.enableAppRules()
        return engine
    }

    func testPeopleCharismaOnlyBitExactWithFullSkills() throws {
        defer { cleanup() }
        let engine = try makeTestEngine(seed: "v32-charisma")
        engine.advance(days: 15)
        let r = engine.run
        var checked = 0
        r.kin.persons.forEachValue { p in
            guard p.fieldBool("isAlive") else { return }
            XCTAssertEqual(
                People.charismaOnly(p),
                People.skills(p).charisma,
                "People.charismaOnly 必须与 People.skills.charisma 逐位相等"
            )
            checked += 1
        }
        XCTAssertGreaterThan(checked, 20, "应至少校验 20 名存活人物")
    }

    func testStageJFullMonthCrossWorldDeterminism() throws {
        defer { cleanup() }

        func runMonth() throws -> GameState {
            let engine = try makeTestEngine(seed: "v32-det-month")
            for _ in 0..<31 {
                engine.advance(days: 1)
                _ = engine.gameState(includeLabels: false, slim: false)
            }
            return engine.gameState(includeLabels: false, slim: false)
        }

        // 不调用中间 cleanup()，强制核验跨世界缓存零污染与 31 日全链路确定性重放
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
