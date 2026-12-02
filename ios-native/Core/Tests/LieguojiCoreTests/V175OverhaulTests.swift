import XCTest
import Foundation
@testable import LieguojiCore

/// v17.5.0 六部近现代剧本全量增量回归测试（#133 / #134 / #139 / #140）：
/// 1. 6 部近现代剧本事件库总量 ≥340 条、各剧本厚实均衡且无重复 ID；
/// 2. 6 部近现代剧本开局现代名将谱达到目标规模（`china_1931` ≥40、`ww2_europe_1939` ≥50、`ww1_1914` ≥35）；
/// 3. 6 部近现代剧本战略简报与推荐势力卡齐全（`HistoricalScenarios.briefing`）；
/// 4. 现代剧本城名净化（绝不出现古代州郡残留名如姑苏/会稽/涿郡/渔阳/邺城/临淄）；
/// 5. 冷战核威慑 MAD 相互确保摧毁平衡（`hasMutualNuclearDeterrence`）与太空竞赛积分（`spaceRaceScore`）；
/// 6. 敌后游击补给破袭与海上封锁厌战月度机制实效。
final class V175OverhaulTests: XCTestCase {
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
        Session.uninstall()
        UnitKinds.enabled = false
        DeclarationEngine.temper = nil
        DeclarationEngine.pact = nil
        DeclarationEngine.stance = nil
        ArmyAutonomy.temper = nil
    }

    private func launchScenario(_ id: String, seed: String) throws -> NativeEngine {
        guard let sc = HistoricalScenarios.scenario(id: id) else {
            throw NSError(domain: "V175OverhaulTests", code: 1, userInfo: [NSLocalizedDescriptionKey: "Missing scenario \(id)"])
        }
        let inputs = try loadInputsAndAtlas()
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
        let built = try NativeCreation.generate(opt, inputs: inputs, worldId: "v175-\(id)", runId: "run-v175-\(id)")
        let engine = try NativeEngine(world: Data(built.json.utf8))
        engine.enableAppRules()
        return engine
    }

    // MARK: - 1. 6 部近现代剧本事件规模、唯一性与战略简报校验

    func testModernSixScenariosEventVolumeBriefingsAndRosterDepth() {
        let all = HistoricalEvents.allEvents
        XCTAssertGreaterThanOrEqual(all.count, 340, "v17.5.0 全历史事件库应 ≥340 条，实际：\(all.count)")

        var seen = Set<String>()
        var counts = [String: Int]()
        for ev in all {
            XCTAssertTrue(seen.insert(ev.id).inserted, "存在重复事件 id: \(ev.id)")
            for sid in ev.scenarioIds { counts[sid, default: 0] += 1 }
        }

        let minExpected: [String: Int] = [
            "china_1931": 48,
            "ww2_eve_1936": 88,
            "ww2_europe_1939": 60,
            "ww2_asia_1941": 40,
            "ww1_1914": 36,
            "coldwar_1950": 34,
        ]
        for (sid, floor) in minExpected {
            XCTAssertGreaterThanOrEqual(counts[sid] ?? 0, floor, "现代剧本 \(sid) 事件数应 ≥\(floor)，实际 \(counts[sid] ?? 0)")
            let brief = HistoricalScenarios.briefing(for: sid)
            XCTAssertNotNil(brief, "剧本 \(sid) 缺少战略简报与推荐势力卡")
            XCTAssertGreaterThanOrEqual(brief?.recommended.count ?? 0, 3, "剧本 \(sid) 至少推荐 3 个执政势力")
        }

        // 名将谱规模核验（含领袖 + 继任者 + 名将重臣）
        func rosterPersonCount(_ sid: String) -> Int {
            HistoricalRoster.roster(scenarioId: sid).reduce(0) { sum, n in
                sum + 1 + n.successors.count + n.notables.count
            }
        }
        XCTAssertGreaterThanOrEqual(rosterPersonCount("china_1931"), 65, "1931 剧本名将与领袖应充实")
        XCTAssertGreaterThanOrEqual(rosterPersonCount("ww2_europe_1939"), 90, "1939 剧本名将与领袖应充实")
        XCTAssertGreaterThanOrEqual(rosterPersonCount("ww1_1914"), 55, "1914 剧本名将与领袖应充实")
    }

    // MARK: - 2. 现代剧本城名净化核验（#134）

    func testModernChinaScenarioCityNamesHaveNoAncientLeakage() throws {
        defer { cleanup() }
        let engine = try launchScenario("china_1931", seed: "v175-modern-cities")
        let r = engine.run
        let forbidden = ["姑苏", "会稽", "涿郡", "渔阳", "邺城", "临淄", "番禺", "交趾", "建业"]
        for c in r.world.cities.asArray {
            let nm = c.name.optionalString ?? ""
            for bad in forbidden {
                XCTAssertFalse(nm.contains(bad), "1931 现代剧本城池名不得出现古代州郡残留「\(bad)」，实际：\(nm)")
            }
        }
    }

    // MARK: - 3. 冷战核威慑 MAD 平衡 & 太空竞赛赛道（#131 / #132）

    func testColdWarMADDeterrenceAndSpaceRaceProgression() throws {
        defer { cleanup() }
        let engine = try launchScenario("coldwar_1950", seed: "v175-coldwar-mad")
        let r = engine.run

        guard let usa = HistoricalEvents.nationId(r, specId: "usa"),
              let ussr = HistoricalEvents.nationId(r, specId: "ussr") else {
            XCTFail("冷战剧本缺少 usa 或 ussr")
            return
        }

        NuclearWarfare.ensureInitialized(r)
        r.regimes.hoi4.nations[usa].nukes = JS(5)
        r.regimes.hoi4.nations[ussr].nukes = JS(3)
        r.regimes.hoi4.worldTension = JS(55.0)
        XCTAssertTrue(
            NuclearWarfare.hasMutualNuclearDeterrence(r, a: usa, b: ussr),
            "美苏双双拥核且紧张度低于 92 时必须处于 MAD 相互确保摧毁威慑状态"
        )

        r.regimes.hoi4.worldTension = JS(96.0)
        XCTAssertFalse(
            NuclearWarfare.hasMutualNuclearDeterrence(r, a: usa, b: ussr),
            "全球紧张度突破 92 临界点后核平衡破裂"
        )

        let beforeSpace = NuclearWarfare.spaceRaceScore(r, nationId: ussr)
        NuclearWarfare.addSpaceRaceScore(r, nationId: ussr, delta: 35.0)
        NuclearWarfare.month(r, key: 1)
        let afterSpace = NuclearWarfare.spaceRaceScore(r, nationId: ussr)
        XCTAssertGreaterThan(afterSpace, beforeSpace + 35.0, "冷战太空竞赛月度推进与里程碑事件应真实累计太空积分")
    }

    // MARK: - 4. 敌后游击补给破袭机制（#109）

    func testGuerrillaOccupiedProvinceDrainsEnemySuppliesMonthly() throws {
        defer { cleanup() }
        let engine = try launchScenario("china_1931", seed: "v175-guerrilla")
        let r = engine.run

        guard let jpn = HistoricalEvents.nationId(r, specId: "japan"),
              let roc = HistoricalEvents.nationId(r, specId: "roc") else {
            XCTFail("缺少 japan 或 roc")
            return
        }
        let jpnIdx = r.world.nations.asArray.firstIndex { $0.id.asString == jpn }!
        let rocIdx = r.world.nations.asArray.firstIndex { $0.id.asString == roc }!
        _ = engine.politics(declare: true, jpnIdx, rocIdx)

        guard let rocProv = r.world.provinces.asArray.first(where: { $0.legalOwner.optionalString == roc }),
              let jpnArmy = r.world.armies.asArray.first(where: { $0.nationId.optionalString == jpn && $0.status.asString != "destroyed" }) else {
            XCTFail("缺少测试州郡或日军")
            return
        }
        rocProv.controller = JS(jpn)
        jpnArmy.provinceId = rocProv.id.clone()
        jpnArmy.supplies = JS(80.0)

        NuclearWarfare.month(r, key: 2)
        XCTAssertLessThan(jpnArmy.supplies.asNumber, 78.0, "滞留持久游击防区的占领军每月应遭受游击破袭补给损耗")
    }
}
