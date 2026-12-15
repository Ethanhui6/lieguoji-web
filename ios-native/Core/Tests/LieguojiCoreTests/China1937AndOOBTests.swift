import XCTest
@testable import LieguojiCore

final class China1937AndOOBTests: XCTestCase {

    private func cleanup() {
        HistoricalEvents.resetExternalEvents()
        HistoricalScenarios.resetExternalScenarios()
        Session.uninstall()
        UnitKinds.enabled = false
        DeclarationEngine.temper = nil
        DeclarationEngine.pact = nil
        DeclarationEngine.stance = nil
        ArmyAutonomy.temper = nil
    }

    private func loadInputsAndAtlas() throws -> CreationMap.Inputs {
        let inputs = try NativeCreationTests.inputs()
        let atlasDir = NativeCreationTests.resources.appendingPathComponent("HistoricalAtlas")
        HistoricalBasemaps.registerDefaultAtlasDirectory(atlasDir)
        HistoricalBasemaps.loadAtlasDirectory(atlasDir)
        let lga1 = atlasDir.appendingPathComponent("admin_atlas_v1.lga1")
        if FileManager.default.fileExists(atPath: lga1.path) {
            _ = AdminContourAtlas.register(url: lga1)
        }
        return inputs
    }

    func testAll25ScenariosHaveFullRosterAndStartingArmiesOOB() {
        XCTAssertEqual(HistoricalScenarios.allScenarios.count, 38)
        for sc in HistoricalScenarios.allScenarios {
            let roster = HistoricalRoster.roster(scenarioId: sc.id)
            XCTAssertEqual(roster.count, sc.nations.count, "剧本 \(sc.id) 名录国家数应与剧本一致")
            for entry in roster {
                XCTAssertNotNil(entry.power.startingArmies, "剧本 \(sc.id) 国家 \(entry.nationIndex) 必须配置显式 startingArmies")
                XCTAssertGreaterThanOrEqual(entry.power.startingArmies ?? 0, 1)
            }
        }
        // 验证核心扩充名将谱与海军强权加成
        let c37 = HistoricalRoster.roster(scenarioId: "china_1937")
        XCTAssertEqual(c37.count, 19)
        let c37People = c37.reduce(0) { $0 + 1 + $1.notables.count + $1.successors.count }
        XCTAssertGreaterThanOrEqual(c37People, 100, "china_1937 应含 100+ 史实人物")
        XCTAssertGreaterThanOrEqual(c37[2].power.navalPowerBonus, 1.25, "1937 日本联合舰队应具备真实海权碾压加成")
        XCTAssertGreaterThanOrEqual(c37[2].power.fleetCount, 5)

        let jw = HistoricalRoster.roster(scenarioId: "jiawu_1894")
        let jwPeople = jw.reduce(0) { $0 + 1 + $1.notables.count }
        XCTAssertGreaterThanOrEqual(jwPeople, 24, "甲午剧本应补齐北洋与联合舰队名将谱")

        let lib = HistoricalRoster.roster(scenarioId: "liberation_1946")
        let libPeople = lib.reduce(0) { $0 + 1 + $1.notables.count }
        XCTAssertGreaterThanOrEqual(libPeople, 24, "解放战争剧本应补齐国共名将谱")
    }

    func testChina1937LaunchesWithUnitedFrontVassalClaimsAndObserverRun() throws {
        defer { cleanup() }
        let inputs = try loadInputsAndAtlas()
        let sc = try XCTUnwrap(HistoricalScenarios.scenario(id: "china_1937"))
        XCTAssertNotNil(HistoricalScenarios.briefing(for: "china_1937"))

        var opt = NativeCreation.Options(
            seed: "v3904-china1937",
            template: "continents",
            count: sc.nations.count,
            cityCount: sc.provinceCount,
            relations: "historical",
            naming: "historical-names",
            cultures: []
        )
        opt.historicalScenario = sc
        opt.historicalRoute = "historical"
        let built = try NativeCreation.generate(opt, inputs: inputs, worldId: "w-c37", runId: "r-c37", deferStaticsEncoding: true)
        let engine = try NativeEngine(created: built)
        engine.enableAppRules()
        let r = engine.run

        // 1. 核心名城与袖珍飞地全部存在（1937 年代长春按史实可写作「新京」或「长春」）
        let names = Set(r.world.provinces.asArray.map { $0.name.asString })
        for hub in ["南京", "北平", "上海", "延安", "广州", "武汉", "太原", "东京"] {
            XCTAssertTrue(names.contains(hub), "china_1937 应保留核心名城 \(hub)")
        }
        XCTAssertTrue(names.contains("长春") || names.contains("新京"), "china_1937 应保留长春/新京枢纽")

        // 2. 开局合作成员共享军通，不能代替后来公布的合作宣言
        XCTAssertFalse(UnitedFront.activeFronts(r).isEmpty, "china_1937 开局应提供军通协作")
        let rocId = r.world.nations[0].id.asString
        let cpcId = r.world.nations[1].id.asString
        let jpId = r.world.nations[2].id.asString
        let mkId = r.world.nations[3].id.asString
        let scId = r.world.nations[8].id.asString
        XCTAssertTrue(UnitedFront.shareFront(r, rocId, cpcId))
        XCTAssertTrue(UnitedFront.shareFront(r, rocId, scId))
        XCTAssertTrue(RunWindow.access(r, rocId, cpcId), "统一战线成员应共享军通与港口")
        XCTAssertTrue(RunWindow.atWar(r, rocId, jpId), "中日开局处于全面抗战状态")
        XCTAssertFalse(RunWindow.atWar(r, cpcId, jpId), "七月协作保留军通，改编前不提前参战")
        XCTAssertEqual(Vassals.overlord(r, mkId), jpId, "伪满洲国应为日本傀儡附庸")
        XCTAssertGreaterThan(r.regimes.vassalClaims[mkId].length, 0, "伪满洲国应锁定东北热河宣称区防飞地")

        // 3. 专属事件链可追踪且 30 日推演平稳运行
        let upcoming = HistoricalEvents.upcomingEventStatuses(r)
        XCTAssertGreaterThanOrEqual(upcoming.count, 8, "china_1937 应配置完整抗战专属事件链")

        for _ in 0..<30 {
            engine.advance(days: 1)
        }
        XCTAssertGreaterThanOrEqual(r.world.day.asInt, 30)
        // 验证开局 30 日无任何国家白嫖霸业
        XCTAssertEqual(GrandSystems.evaluateMissions(r, nationId: rocId).filter(\.done).count, 0)
        XCTAssertEqual(GrandSystems.evaluateMissions(r, nationId: jpId).filter(\.done).count, 0)
    }
}
