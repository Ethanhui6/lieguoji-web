import XCTest
@testable import LieguojiCore

/// v17.6.0（Build 220）六部古典与近代剧本全量增量 × 多民族治边 × 七阶时代 × 六大战略 × 历史名城地标单测（#142 ～ #176）。
final class V176OverhaulTests: XCTestCase {

    /// 1. 核验全 12 大官方剧本总事件库 ≥ 400 条且 6 部古典/近代剧本均衡厚实（#175）。
    func testTotalEventCatalogExceeds400AndClassicalBalanced() {
        let all = HistoricalEvents.allEvents
        XCTAssertGreaterThanOrEqual(all.count, 400, "v17.6.0 全 12 大剧本总事件库应达到 400+ 条（当前 \(all.count) 条）")
        let classicalThresholds: [String: Int] = [
            "napoleon_1812": 26,
            "sengoku_1560": 24,
            "song_jin_1142": 20,
            "tang_755": 20,
            "sanguo_208": 24,
            "zhanguo_260bce": 24,
        ]
        var counts: [String: Int] = [:]
        var seenIds = Set<String>()
        for ev in all {
            XCTAssertTrue(seenIds.insert(ev.id).inserted, "重复事件 ID: \(ev.id)")
            for sid in ev.scenarioIds { counts[sid, default: 0] += 1 }
        }
        for (sid, minCount) in classicalThresholds {
            XCTAssertGreaterThanOrEqual(counts[sid] ?? 0, minCount, "剧本 \(sid) 事件应 >= \(minCount)，实际 \(counts[sid] ?? 0)")
        }
        // 确认新增核心古典链事件已全部收录
        for id in ["maloyaroslavets_1812", "hundred_days_waterloo_1815", "sekigahara_1600", "caishi_1161", "diaoyucheng_1190", "xiangjisi_changan_757", "xiaoyaojin_215", "changping_starve_260bce", "zhengguo_canal_246bce"] {
            XCTAssertTrue(seenIds.contains(id), "缺失 v17.6.0 核心古典事件 \(id)")
        }
    }

    /// 2. 核验七阶历史时代严格分代锁、双轨古典纪年与 42 座历史名城地标（#157 / #165 / #168）。
    func testSevenEraTiersDualCalendarAndLandmarks() {
        XCTAssertEqual(HistoricalDepthV176.EraSevenTier.resolve(year: -260, baseEra: .antiquity), .preQin)
        XCTAssertEqual(HistoricalDepthV176.EraSevenTier.resolve(year: 755, baseEra: .medieval), .hanTang)
        XCTAssertEqual(HistoricalDepthV176.EraSevenTier.resolve(year: 1142, baseEra: .medieval), .songYuan)
        XCTAssertEqual(HistoricalDepthV176.EraSevenTier.resolve(year: 1560, baseEra: .gunpowder), .renaissance)
        XCTAssertEqual(HistoricalDepthV176.EraSevenTier.resolve(year: 1812, baseEra: .gunpowder), .napoleonic)
        XCTAssertEqual(HistoricalDepthV176.EraSevenTier.resolve(year: 1914, baseEra: .ww1), .industrial)
        XCTAssertEqual(HistoricalDepthV176.EraSevenTier.resolve(year: 1939, baseEra: .ww2), .modernWar)
        XCTAssertFalse(HistoricalDepthV176.EraSevenTier.hanTang.allowsModernIdeologies)
        XCTAssertTrue(HistoricalDepthV176.EraSevenTier.modernWar.allowsModernIdeologies)

        // 古典双轨纪年格式
        XCTAssertEqual(HistoricalDepthV176.dualCalendarLabel(year: 208, scenarioId: "sanguo_208"), "公元208年·汉建安13年")
        XCTAssertEqual(HistoricalDepthV176.dualCalendarLabel(year: 755, scenarioId: "tang_755"), "公元755年·唐天宝十四载")
        XCTAssertEqual(HistoricalDepthV176.dualCalendarLabel(year: 1142, scenarioId: "song_jin_1142"), "公元1142年·宋绍兴12年")
        XCTAssertEqual(HistoricalDepthV176.dualCalendarLabel(year: 1560, scenarioId: "sengoku_1560"), "公元1560年·永禄3年")
        XCTAssertEqual(HistoricalDepthV176.dualCalendarLabel(year: -260, scenarioId: "zhanguo_260bce"), "公元前260年·秦昭襄王47年")
        XCTAssertEqual(HistoricalDepthV176.dualCalendarLabel(year: 1939, scenarioId: "ww2_europe_1939"), "公元1939年")
        // v38.7.2 回归：盛唐/战国/宋金年号顺延不溢出
        XCTAssertEqual(HistoricalDepthV176.dualCalendarLabel(year: 759, scenarioId: "tang_755"), "公元759年·唐乾元2年")
        XCTAssertEqual(HistoricalDepthV176.dualCalendarLabel(year: 760, scenarioId: "tang_755"), "公元760年·唐上元1年")
        XCTAssertEqual(HistoricalDepthV176.dualCalendarLabel(year: 762, scenarioId: "tang_755"), "公元762年·唐宝应1年")
        XCTAssertEqual(HistoricalDepthV176.dualCalendarLabel(year: 785, scenarioId: "tang_755"), "公元785年")
        XCTAssertEqual(HistoricalDepthV176.dualCalendarLabel(year: -251, scenarioId: "zhanguo_260bce"), "公元前251年·秦昭襄王56年")
        XCTAssertEqual(HistoricalDepthV176.dualCalendarLabel(year: -250, scenarioId: "zhanguo_260bce"), "公元前250年·秦孝文王1年")
        XCTAssertEqual(HistoricalDepthV176.dualCalendarLabel(year: -246, scenarioId: "zhanguo_260bce"), "公元前246年·秦王政1年")
        XCTAssertEqual(HistoricalDepthV176.dualCalendarLabel(year: -221, scenarioId: "zhanguo_260bce"), "公元前221年·秦始皇26年")
        XCTAssertEqual(HistoricalDepthV176.dualCalendarLabel(year: -200, scenarioId: "zhanguo_260bce"), "公元前200年")
        XCTAssertEqual(HistoricalDepthV176.dualCalendarLabel(year: 1165, scenarioId: "song_jin_1142"), "公元1165年·宋乾道1年")

        // 历史名城地标 ≥ 40 座
        XCTAssertGreaterThanOrEqual(HistoricalDepthV176.landmarks.count, 40)
        for city in ["重庆", "列宁格勒", "斯大林格勒", "长安", "君士坦丁堡", "襄阳", "钓鱼城", "上海", "巴黎"] {
            let lm = HistoricalDepthV176.landmark(forProvinceName: city)
            XCTAssertNotNil(lm, "历史名城 \(city) 应具备专属地标特性")
            XCTAssertGreaterThan(lm?.defenseBonusPct ?? 0, 10)
        }
    }

    /// 3. 核验州郡多民族构成、三策治边、六大国家大战略与地形兵种适配（#155 / #156 / #158 / #164）。
    func testDemographicsGrandStrategyAndTerrainMatrix() throws {
        let r = try JS.parse(Data(#"""
        {
          "world": {
            "day": 100,
            "nations": [
              {"id": "n1", "name": "大唐", "color": "#c6444b"},
              {"id": "n2", "name": "吐蕃", "color": "#2d6fb2"}
            ],
            "provinces": [
              {"id": "p1", "name": "长安", "controller": "n1", "legalOwner": "n1", "cultureId": "chinese", "neighbors": ["p2"]},
              {"id": "p2", "name": "河西", "controller": "n1", "legalOwner": "n2", "cultureId": "tibetan", "neighbors": ["p1"]}
            ],
            "cities": []
          },
          "civilization": {"nations": {"n1": {"cultureId": "chinese"}, "n2": {"cultureId": "tibetan"}}},
          "chronicle": {"entries": []},
          "regimes": {"enabled": true, "historicalScenarioId": "tang_755", "historicalSpecIds": {"n1": "tang", "n2": "tibet"}},
          "upperCombat": {"provinces": {"p2": {"storedDefense": 1.0}}}
        }
        """#.utf8))

        let prevEnabled = UnitKinds.enabled
        UnitKinds.enabled = true
        defer { UnitKinds.enabled = prevEnabled }

        // 异族新占州郡应具备显著少数民族比例且影响税赋
        let untouched = r.json
        let preview = Demographics.provinceJS(r, province: r.world.provinces[1])
        let snapBefore = Demographics.snapshot(r, province: r.world.provinces[1])
        XCTAssertEqual(Demographics.provinceJS(r, province: r.world.provinces[1]).json, preview.json)
        XCTAssertEqual(r.json, untouched, "暂停时反复查看州郡不能新建人口账本")
        XCTAssertTrue(r.regimes.demographics.isNull)
        let created = Demographics.ensureRecord(r, province: r.world.provinces[1])
        XCTAssertFalse(created.shares.isNull)
        XCTAssertEqual(Demographics.provinceJS(r, province: r.world.provinces[1]).json, preview.json)
        XCTAssertLessThan(snapBefore.rulerSharePct, 50, "新占异文化州郡初始统治民族占比应低于 50%")
        XCTAssertLessThan(snapBefore.taxMultiplier, 1.0, "异民族占主导的州郡默认应有税赋效率折损")

        // 切换「怀柔自治」应立刻减轻税损与民变风险
        let autRes = Demographics.setPolicy(r, provinceIndex: 1, policy: "autonomy")
        XCTAssertTrue(autRes.ok)
        let snapAut = Demographics.snapshot(r, province: r.world.provinces[1])
        XCTAssertGreaterThan(snapAut.taxMultiplier, snapBefore.taxMultiplier)
        XCTAssertLessThan(snapAut.unrestDelta, snapBefore.unrestDelta)

        // 切换「移民实边」并推进 6 个月，主体民族占比应真实上升
        let colRes = Demographics.setPolicy(r, provinceIndex: 1, policy: "colonize")
        XCTAssertTrue(colRes.ok)
        Demographics.month(r, key: 3)
        Demographics.month(r, key: 6)
        let snapAfter = Demographics.snapshot(r, province: r.world.provinces[1])
        XCTAssertGreaterThan(snapAfter.rulerSharePct, snapBefore.rulerSharePct, "移民实边推进后统治民族占比应稳步增长")

        // 国家六大战略学说默认值与切换
        XCTAssertEqual(HistoricalDepthV176.grandStrategy(r, nationId: "n1"), .continental)
        XCTAssertEqual(HistoricalDepthV176.grandStrategy(r, nationId: "n2"), .guerrilla)
        let setGs = HistoricalDepthV176.setGrandStrategy(r, nationId: "n1", strategy: "maritime")
        XCTAssertTrue(setGs.ok)
        XCTAssertEqual(HistoricalDepthV176.grandStrategy(r, nationId: "n1"), .maritime)

        // 地形-兵种适配矩阵：骑兵/装甲平原冲锋占优、山地受挫
        XCTAssertGreaterThan(HistoricalDepthV176.terrainUnitAdaptation(unitKey: "ArmoredDivision", terrain: "plain"), 1.10)
        XCTAssertLessThan(HistoricalDepthV176.terrainUnitAdaptation(unitKey: "ArmoredDivision", terrain: "mountain"), 0.90)
        XCTAssertGreaterThan(HistoricalDepthV176.terrainUnitAdaptation(unitKey: "Infantry", terrain: "mountain"), 1.05)

        // 防撞色防重名保护（#171）
        r.world.nations.push(try JS.parse(Data(##"{"id":"n3","name":"大唐","color":"#c6444b"}"##.utf8)))
        r.world.provinces.push(try JS.parse(Data(##"{"id":"p3","name":"洛阳","controller":"n3","legalOwner":"n3","neighbors":["p1"]}"##.utf8)))
        HistoricalDepthV176.ensureDistinctIdentity(r, nationId: "n3")
        XCTAssertNotEqual(r.world.nations[2].name.asString, "大唐", "新生/复国政权不应与现存国家重名")
        XCTAssertGreaterThanOrEqual(NationColors.difference(r.world.nations[2].color.asString, "#c6444b"), 20.0, "复国政权应自动规避与邻国撞色")
    }

    /// 4. 核验 6 部古典剧本扩充后将领名录充足（#143 / #145 / #148 / #150 / #152 / #154）。
    func testClassicalScenarioRostersExpanded() {
        for (sid, minNotables) in [
            ("zhanguo_260bce", 28),
            ("sanguo_208", 38),
            ("tang_755", 22),
            ("song_jin_1142", 24),
            ("sengoku_1560", 50),
            ("napoleon_1812", 34),
        ] {
            let totalNotables = HistoricalRoster.roster(scenarioId: sid).reduce(0) { $0 + $1.notables.count }
            XCTAssertGreaterThanOrEqual(totalNotables, minNotables, "古典剧本 \(sid) 名将名臣总数应 >= \(minNotables)，实际 \(totalNotables)")
        }
    }
}
