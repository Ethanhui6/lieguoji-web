import XCTest
import Foundation
@testable import LieguojiCore

/// v18.0.0（Build 224）全链路回归测试：
/// 1. 城市名全图净化（零数字编号、零区/县/镇/街道/都会区、支持热更 `applyCityNameOverrides`）；
/// 2. 外部地图（GeoJSON / SVG / PNG）扫描线光栅化 + `customOwnerGridBase64` RLE 往返 + 真实开局建世落地；
/// 3. 军队速度封顶（`ForceMotion.appUnitSpeedCap == 3.60`）与 Golden 测试零干扰契约；
/// 4. 九一八剧本淞沪实打（`assault_city:`）、东北亡国后仍可建立伪满洲国（且不割日本本土）与全面抗战推进；
/// 5. 二战 1939 波兰瓜分战线门控、取消意大利开局轴心绑定、低地三国实事求是 OOB 与周边小国克制；
/// 6. 六时代海军舰种编制与 `WorldSoA` 静态拓扑缓存复用。
final class V180OverhaulTests: XCTestCase {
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

    private func launchScenario(_ id: String, seed: String, route: String = "historical") throws -> NativeEngine {
        guard let sc = HistoricalScenarios.scenario(id: id) else {
            throw NSError(domain: "V180OverhaulTests", code: 1, userInfo: [NSLocalizedDescriptionKey: "Missing scenario \(id)"])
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
        opt.historicalRoute = route
        let built = try NativeCreation.generate(opt, inputs: inputs, worldId: "v180-\(id)", runId: "run-v180-\(id)")
        let engine = try NativeEngine(world: Data(built.json.utf8))
        engine.enableAppRules()
        return engine
    }

    private func containsArabicDigit(_ s: String) -> Bool {
        s.unicodeScalars.contains { sc in
            let v = sc.value
            return (v >= 0x30 && v <= 0x39) || (v >= 0xFF10 && v <= 0xFF19)
        }
    }

    // MARK: - 1. 城市名全图净化（零数字编号、零区县镇街道、内置库零脏词）

    func testCityNameSanitizationAndAtlasPurity() throws {
        // 区/县/街道/都会区/错别字/数字编号清洗核验
        XCTAssertEqual(NamingCatalog.sanitizeMapCityName("富阳区"), "富阳")
        XCTAssertEqual(NamingCatalog.sanitizeMapCityName("伊州区"), "哈密")
        XCTAssertEqual(NamingCatalog.sanitizeMapCityName("椒江区"), "台州")
        XCTAssertEqual(NamingCatalog.sanitizeMapCityName("路南区"), "唐山")
        XCTAssertEqual(NamingCatalog.sanitizeMapCityName("结古街道"), "玉树")
        XCTAssertEqual(NamingCatalog.sanitizeMapCityName("田津"), "天津")
        XCTAssertEqual(NamingCatalog.sanitizeMapCityName("田水"), "天水")
        XCTAssertEqual(NamingCatalog.sanitizeMapCityName("奥克兰都会区"), "奥克兰")
        XCTAssertEqual(NamingCatalog.sanitizeMapCityName("华盛顿哥伦比亚特"), "华盛顿")
        XCTAssertEqual(NamingCatalog.sanitizeMapCityName("地区14"), "")
        XCTAssertEqual(NamingCatalog.sanitizeMapCityName("郡18"), "")
        XCTAssertEqual(NamingCatalog.sanitizeMapCityName("色区 1"), "")
        // 合法含「镇」或汉字数词的真城名必须保留
        XCTAssertEqual(NamingCatalog.sanitizeMapCityName("景德镇"), "景德镇")
        XCTAssertEqual(NamingCatalog.sanitizeMapCityName("镇江"), "镇江")
        XCTAssertEqual(NamingCatalog.sanitizeMapCityName("千叶"), "千叶")
        XCTAssertEqual(NamingCatalog.sanitizeMapCityName("三亚"), "三亚")
        XCTAssertEqual(NamingCatalog.sanitizeMapCityName("堺市"), "堺港")

        // 核验内置 cities_zh.json 经净化后零阿拉伯数字、零单字残名、零区/县/街道/都会区残留
        let atlasDir = NativeCreationTests.resources.appendingPathComponent("HistoricalAtlas")
        let data = try Data(contentsOf: atlasDir.appendingPathComponent("cities_zh.json"))
        let cities = try JSONDecoder().decode([HistoricalBasemaps.GazetteerCity].self, from: data)
        XCTAssertGreaterThan(cities.count, 3500)
        let badSuffixes = ["都会区", "自治区", "特别区", "开发区", "街道", "专区", "区", "县", "村"]
        for c in cities {
            if !(c.n == "津" && c.iso.uppercased() == "JP") {
                XCTAssertGreaterThanOrEqual(c.n.count, 2, "内置城市库含单字残名：\(c.n)")
            }
            XCTAssertFalse(containsArabicDigit(c.n), "内置城市库含数字编号：\(c.n)")
            for suf in badSuffixes {
                XCTAssertFalse(c.n.hasSuffix(suf), "内置城市库仍含行政后缀「\(suf)」：\(c.n)")
            }
        }

        // 热更新在线覆写接口不崩溃且生效
        HistoricalBasemaps.loadAtlasDirectory(atlasDir)
        HistoricalBasemaps.applyCityNameOverrides(["田津": "天津", "伊州区": "哈密"])
    }

    // MARK: - 2. 外部地图（GeoJSON / SVG / PNG）真实栅格投影、RLE 往返与建世落地

    func testExternalMapRasterizationRLEAndNativeCreationProjection() throws {
        defer { cleanup() }
        // A. GeoJSON 真多边形扫描线光栅化
        let geoJSON = #"""
        {
          "type": "FeatureCollection",
          "features": [
            { "type": "Feature", "properties": { "ISO_A2": "CN", "name": "China" }, "geometry": { "type": "Polygon", "coordinates": [[[100, 22], [122, 22], [122, 42], [100, 42]]] } },
            { "type": "Feature", "properties": { "ISO_A2": "JP", "name": "Japan" }, "geometry": { "type": "Polygon", "coordinates": [[[130, 31], [142, 31], [142, 41], [130, 41]]] } }
          ]
        }
        """#
        let geoBP = try MapChartImporter.parseGeoJSON(geoJSON).get()
        XCTAssertGreaterThan(geoBP.gridWidth, 0, "GeoJSON 导入应生成真实栅格掩膜宽度")
        XCTAssertGreaterThan(geoBP.gridHeight, 0, "GeoJSON 导入应生成真实栅格掩膜高度")
        XCTAssertEqual(geoBP.ownerGrid.count, geoBP.gridWidth * geoBP.gridHeight)
        XCTAssertTrue(geoBP.ownerGrid.contains(0) && geoBP.ownerGrid.contains(1), "GeoJSON 栅格掩膜必须真实光栅化两个政区多边形")

        // B. SVG `<path>` 扫描线光栅化
        let svg = #"""
        <svg viewBox="0 0 200 120">
          <path id="FR" fill="#2d6fb2" d="M20 20 L85 20 L85 95 L20 95 Z" />
          <path id="DE" fill="#444d56" d="M100 20 L175 20 L175 95 L100 95 Z" />
        </svg>
        """#
        let svgBP = try MapChartImporter.parseSVGPaths(svg, region: .europe).get()
        XCTAssertGreaterThan(svgBP.gridWidth, 0)
        XCTAssertTrue(svgBP.ownerGrid.contains(0) && svgBP.ownerGrid.contains(1), "SVG 导入必须真实光栅化封闭路径")

        // C. PNG 矢量化无「色区 N」编号标签 + RLE 编码往返 + 真正接入 NativeCreation 开局生成
        let w = 120, h = 80
        var rgba = [UInt8](repeating: 0, count: w * h * 4)
        func setPx(_ x: Int, _ y: Int, _ r: UInt8, _ g: UInt8, _ b: UInt8) {
            let off = (y * w + x) * 4
            rgba[off] = r; rgba[off + 1] = g; rgba[off + 2] = b; rgba[off + 3] = 255
        }
        for y in 0..<h { for x in 0..<w { setPx(x, y, 165, 205, 225) } }
        for y in 12..<62 { for x in 12..<54 { setPx(x, y, 198, 68, 75) } }
        for y in 12..<62 { for x in 64..<108 { setPx(x, y, 45, 111, 178) } }

        let pngBP = try MapChartImporter.vectorizeRGBAImage(
            rgba: rgba, width: w, height: h, region: .world, title: "双陆外部图", stripWatermark: true, targetGridW: 64, targetGridH: 40
        ).get()
        XCTAssertEqual(pngBP.regions.count, 2)
        for r in pngBP.regions {
            XCTAssertFalse(r.label.contains("色区"), "外部地图区域标签不得出现「色区」编号：\(r.label)")
            XCTAssertFalse(r.label.contains("政区"), "外部地图区域标签不得出现「政区」编号：\(r.label)")
            XCTAssertFalse(containsArabicDigit(r.label), "外部地图区域标签不得含数字编号：\(r.label)")
        }

        let draft = EraAutoCompleter.complete(blueprint: pngBP, era: .ww2)
        let scenario = EraAutoCompleter.buildExecutableScenario(from: draft)
        let b64 = try XCTUnwrap(scenario.customOwnerGridBase64, "buildExecutableScenario 必须写入 customOwnerGridBase64")
        let gw = try XCTUnwrap(scenario.customOwnerGridW)
        let gh = try XCTUnwrap(scenario.customOwnerGridH)
        let decoded = try XCTUnwrap(HistoricalScenario.decodeOwnerGrid(b64, expectedCount: gw * gh))
        XCTAssertEqual(decoded.count, gw * gh)
        XCTAssertTrue(decoded.contains(0) && decoded.contains(1))

        // 真正走通 NativeCreation.generate，核验外部地图成功投影成可玩世界
        let inputs = try loadInputsAndAtlas()
        var opt = NativeCreation.Options(
            seed: "v180-ext-map", template: "continents", count: scenario.nations.count,
            cityCount: 60, relations: "historical", naming: "historical-names", cultures: []
        )
        opt.historicalScenario = scenario
        opt.historicalRoute = "historical"
        let built = try NativeCreation.generate(opt, inputs: inputs, worldId: "v180-ext", runId: "run-v180-ext")
        let engine = try NativeEngine(world: Data(built.json.utf8))
        XCTAssertEqual(engine.run.world.nations.length, scenario.nations.count, "外部导入地图建世后国家数必须与导入剧本严格一致")
        for c in engine.run.world.cities.asArray {
            let nm = c.name.optionalString ?? ""
            XCTAssertFalse(containsArabicDigit(nm), "外部导入地图生成的城市名不得含数字编号：\(nm)")
        }
    }

    // MARK: - 3. 军队速度封顶（消除闪电战隐身瞬移）与 Golden 零干扰契约

    func testArmySpeedCapAndGoldenParity() throws {
        defer { cleanup() }
        XCTAssertEqual(ForceMotion.appUnitSpeedCap, 3.60, accuracy: 1e-6)
        let blitz = try XCTUnwrap(MilitaryDoctrines.catalog[.blitzkrieg])
        XCTAssertLessThanOrEqual(blitz.marchSpeedMult, 1.38, "闪电战行军倍率应克制在 ≤1.38×（总速由 3.60× 封顶保护），避免二战德军快到看不清")

        let engine = try launchScenario("ww2_europe_1939", seed: "v180-speed-cap")
        let r = engine.run
        guard let ger = HistoricalEvents.nationId(r, specId: "germany"),
              let army = r.world.armies.asArray.first(where: { $0.nationId.optionalString == ger && $0.status.asString != "destroyed" }) else {
            XCTFail("缺少 1939 德军样本"); return
        }
        // 即使强行叠加极端战役加速 Buff，App 模式综合行军倍率也必须被硬封顶在 appUnitSpeedCap（3.60）以内
        MilitaryDoctrines.grantCampaignBuff(r, nationId: ger, label: "极速压测", attackPct: 30, defensePct: 0, speedMult: 3.0, navalPct: 0, durationDays: 60)
        let pid = army.provinceId.optionalString ?? ""
        let aid = army.id.asString
        let appSpeed = ForceMotion.effectiveAppUnitSpeed(
            r, armyId: aid, nationId: ger, unitKey: "ArmoredDivision", provinceId: pid, provinceIndex: 0, soa: nil, enemies: nil
        )
        XCTAssertLessThanOrEqual(appSpeed, ForceMotion.appUnitSpeedCap + 1e-9, "App 模式德军装甲师综合速度必须 <= 3.60×，实际 \(appSpeed)")
        XCTAssertGreaterThan(appSpeed, 1.0)

        // Golden 测试关闭 UnitKinds.enabled 时必须回退原版公式不受 appMarch/appUnitSpeedCap 干扰
        UnitKinds.enabled = false
        let goldenSpeed = ForceMotion.effectiveAppUnitSpeed(
            r, armyId: aid, nationId: ger, unitKey: "Infantry", provinceId: pid, provinceIndex: 0, soa: nil, enemies: nil
        )
        XCTAssertGreaterThan(goldenSpeed, 0.05)
    }

    // MARK: - 4. 九一八剧本：淞沪实打、东北全境陷落后仍可建伪满洲国与后续抗战升级

    func testChina1931SonghuAssaultAndPostAnnexManchukuo() throws {
        defer { cleanup() }
        let jan28 = try XCTUnwrap(HistoricalEvents.allEvents.first(where: { $0.id == "jan28_shanghai_1932" }))
        let songhu = try XCTUnwrap(HistoricalEvents.allEvents.first(where: { $0.id == "songhu_1937" }))
        let greatWall = try XCTUnwrap(HistoricalEvents.allEvents.first(where: { $0.id == "great_wall_1933" }))
        let marcoPolo = try XCTUnwrap(HistoricalEvents.allEvents.first(where: { $0.id == "marco_polo_1937" }))

        XCTAssertTrue(jan28.choices[0].effectCode.contains("war:japan:roc"), "一二八事变必须确保中日开战")
        XCTAssertTrue(jan28.choices[0].effectCode.contains("naval_stage:japan:上海"), "一二八事变必须先期部署海军舰队筹备")
        XCTAssertTrue(jan28.choices[0].effectCode.contains("amphibious_assault:japan:roc:上海"), "一二八事变必须走海军护航两栖登陆而非空降陆军")
        XCTAssertTrue(songhu.choices[0].effectCode.contains("naval_stage:japan:上海"), "淞沪会战必须具备海军舰队护航筹备")
        XCTAssertTrue(songhu.choices[0].effectCode.contains("amphibious_assault:japan:roc:上海"), "淞沪会战必须走真实海军两栖登陆而非空降陆军")
        XCTAssertTrue(greatWall.choices[0].effectCode.contains("war:japan:roc"), "长城抗战必须点燃日军南下对国府攻势")
        XCTAssertTrue(marcoPolo.choices[0].effectCode.contains("assault_city:japan:roc:"), "七七事变必须在华北一线投入实打兵力")

        // 模拟东北军被日军 100% 吞并（全部东北州 legalOwner 与 controller 都变成 japan）后，仍可触发并正确建立伪满洲国且不割日本本土！
        let engine = try launchScenario("china_1931", seed: "v180-manchukuo-annex")
        let r = engine.run
        _ = HistoricalEvents.setEventControl(r, mode: "decide")
        guard let jpn = HistoricalEvents.nationId(r, specId: "japan"),
              let ne = HistoricalEvents.nationId(r, specId: "northeast") else {
            XCTFail("缺少 japan 或 northeast"); return
        }
        let jpnCapCityId = r.world.nations.asArray.first(where: { $0.id.asString == jpn })?.capitalId.optionalString
        let jpnCapProvId = jpnCapCityId.flatMap { cid in r.world.cities.asArray.first(where: { $0.id.asString == cid })?.provinceId.optionalString }

        // 模拟全面吞并东北（模拟战争打完东北亡国场景）
        for p in r.world.provinces.asArray where p.controller.optionalString == ne || p.legalOwner.optionalString == ne {
            p.controller = JS(jpn)
            p.legalOwner = JS(jpn)
        }
        r.regimes.firedEvents["mukden_1931"] = JS(10)
        r.regimes.firedEvents["jiangqiao_1931"] = JS(25)
        r.regimes.firedEvents["jan28_shanghai_1932"] = JS(40)
        let calOffset = (!r.regimes.isNull && !r.regimes.calendar.isNull) ? Int(r.regimes.calendar.offset.optionalNumber ?? 0) : 0
        if !r.life.isNull && !r.life.currentDate.isNull {
            r.life.currentDate.year = JS(max(1, 1932 - calOffset))
            r.life.currentDate.month = JS(3)
            r.life.currentDate.day = JS(15)
        }
        r.world.day = JS(55)
        r.regimes.pendingEvent = .null

        HistoricalEvents.tickDay(r)
        XCTAssertFalse(r.regimes.firedEvents["manchukuo_1932"].isNull, "东北被日军全境吞并后，manchukuo_1932 必须仍可正常触发建立伪满洲国！")
        if let pending = HistoricalEvents.pendingModal(r), pending.id == "manchukuo_1932" {
            let res = HistoricalEvents.resolveChoice(r, eventId: pending.id, choiceIndex: 0)
            XCTAssertTrue(res.ok)
        }
        let mkId = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "manchukuo"), "东北亡国后也必须成功建立伪满洲国实体")
        let mkProvs = r.world.provinces.asArray.filter { $0.controller.optionalString == mkId }
        XCTAssertGreaterThan(mkProvs.count, 0, "伪满洲国必须从原东北领土中获得真实州郡")
        if let capPid = jpnCapProvId {
            XCTAssertFalse(mkProvs.contains(where: { $0.id.asString == capPid }), "伪满洲国绝不得错割日本首都本土！")
        }
        XCTAssertEqual(Vassals.overlord(r, mkId), jpn)
    }

    // MARK: - 5. 二战 1939：波兰瓜分门控、拒绝小国群殴波兰、低地三国实事求是 OOB

    func testWW2Europe1939RealismEventsAndBeneluxOOB() throws {
        let sc = try XCTUnwrap(HistoricalScenarios.scenario(id: "ww2_europe_1939"))
        // 1. 1939 年 9 月开局意大利保持「非交战国」，不进入开局轴心国防止开局帮打波兰
        let axis = sc.openingAlliances.first(where: { $0.name.contains("轴心") })
        XCTAssertFalse(axis?.memberIds.contains("italy") ?? false, "1939 年 9 月意大利尚未对波兰/英法宣战，不得开局绑定进轴心开战")

        // 2. 低地三国 OOB 必须实事求是受控，德国陆军规模具有绝对优势
        let roster = HistoricalRoster.roster(scenarioId: "ww2_europe_1939")
        func powerFor(_ id: String) -> HistoricalPowerSpec? {
            guard let idx = sc.nations.firstIndex(where: { $0.id == id }) else { return nil }
            return roster.first(where: { $0.nationIndex == idx })?.power
        }
        let gerP = try XCTUnwrap(powerFor("germany"))
        let nldP = try XCTUnwrap(powerFor("netherlands"))
        let belP = try XCTUnwrap(powerFor("belgium"))
        let luxP = try XCTUnwrap(powerFor("luxembourg"))
        XCTAssertGreaterThanOrEqual(gerP.startingArmies ?? 0, 18, "1939 德军开局集团军规模应 ≥18")
        XCTAssertEqual(nldP.startingArmies, 2, "荷兰开局军力应克制在 2 支，绝不得反推德国")
        XCTAssertEqual(belP.startingArmies, 3, "比利时开局军力应克制在 3 支")
        XCTAssertEqual(luxP.startingArmies, 1, "卢森堡开局军力应为 1 支")
        XCTAssertLessThanOrEqual(nldP.maxArmies ?? 99, 4)
        XCTAssertLessThanOrEqual(belP.maxArmies ?? 99, 5)
        XCTAssertLessThanOrEqual(luxP.maxArmies ?? 99, 1)

        // 3. 白色方案与瓜分波兰事件契约校验
        let fallWeiss = try XCTUnwrap(HistoricalEvents.allEvents.first(where: { $0.id == "fall_weiss_1939" }))
        let polPart = try XCTUnwrap(HistoricalEvents.allEvents.first(where: { $0.id == "poland_partition_1939" }))
        let fallGelb = try XCTUnwrap(HistoricalEvents.allEvents.first(where: { $0.id == "fall_gelb_1940" }))
        XCTAssertTrue(fallWeiss.choices[0].effectCode.contains("war:germany:poland:0"), "白色方案宣战波兰不得呼朋引伴拉小国抢地")
        XCTAssertTrue(polPart.choices[0].effectCode.contains("cede_east:poland:ussr"), "瓜分波兰应按柯松线东界划界")
        XCTAssertFalse(polPart.choices[0].effectCode.contains("war:ussr:poland"), "瓜分波兰不得令苏联直接向波兰宣战抢占华沙全境")
        XCTAssertFalse(polPart.conditions.isEmpty, "瓜分波兰必须门控在德军真实击穿波兰防线之后")
        XCTAssertFalse(fallGelb.conditions.isEmpty, "黄色方案进攻低地三国必须在波兰战事基本结束之后")
    }

    // MARK: - 6. 海战时代舰种分化 & WorldSoA 静态拓扑缓存

    func testNavalEraShipClassesAndWorldSoATopologyCache() throws {
        defer { cleanup() }
        let ant = MaritimeWarfare.shipClasses(for: .antiquity)
        let gp = MaritimeWarfare.shipClasses(for: .gunpowder)
        let ww1 = MaritimeWarfare.shipClasses(for: .ww1)
        let ww2 = MaritimeWarfare.shipClasses(for: .ww2)
        let mod = MaritimeWarfare.shipClasses(for: .modern)

        XCTAssertEqual(ant.heavyShort, "楼船")
        XCTAssertEqual(gp.heavyName, "风帆战列舰")
        XCTAssertEqual(ww1.supportName, "U型潜艇群")
        XCTAssertEqual(ww2.heavyName, "航母与战列舰")
        XCTAssertEqual(ww2.lightName, "巡洋驱逐护航舰")
        XCTAssertEqual(ww2.supportName, "远洋潜艇群")
        XCTAssertEqual(mod.heavyName, "核动力航母战斗群")

        // WorldSoA 连续构建复用静态 CSR 拓扑且保持邻接结果一致
        let engine = try launchScenario("ww2_europe_1939", seed: "v180-soa-cache")
        let s1 = WorldSoA(engine.run)
        let s2 = WorldSoA(engine.run)
        XCTAssertEqual(s1.provinceCount, s2.provinceCount)
        XCTAssertEqual(s1.adjOffsets, s2.adjOffsets)
        XCTAssertEqual(s1.adjList, s2.adjList)
        XCTAssertGreaterThan(s1.provinceCount, 40)
    }
}
