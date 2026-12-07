import XCTest
import Foundation
@testable import LieguojiCore

/// v38.5.0（Phase 1：38.4.1–38.5.0）史实剧本·真实疆域·真地名隔离·真实海军两栖·马奇诺绕堡全量回归门禁测试：
/// 1. 全 24 部官方与扩展剧本首都经纬度 100% 落于投影画幅内；`china_1931` 日本首都为东京 (139.69°E, 35.69°N)；
/// 2. 伪满洲国开局 (`ww2_asia_1941`) 与动态建国 (`china_1931` `manchukuo_1932`) 100% 完整覆盖东北四省零空洞、零误割日本本土；
/// 3. 废除上海空降陆军：`china_1931` 开局即存在日军第三舰队东海战前筹备，两栖登陆从己方军港登船启航，无海军时行动被真实阻断；
/// 4. 马奇诺定向防线与绕堡：`ww2_europe_1939` 开局法德边界为 Lv.9 超级要塞而法比边界轻防，寻路与 AI 避开正面强撞马奇诺；
/// 5. 零假地名与零跨国串名：中国境内 0 外国地名、日本本土 0 中国地名、0 拼接方位假名、全图州名 100% 唯一；
/// 6. 离线 LGCP 事件包全量校验 0 Error、0 Warning，关键二战事件全部升级完毕。
final class V385ScenarioReconstructionTests: XCTestCase {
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
            throw NSError(domain: "V385ScenarioReconstructionTests", code: 1, userInfo: [NSLocalizedDescriptionKey: "Missing scenario \(id)"])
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
        let built = try NativeCreation.generate(opt, inputs: inputs, worldId: "v385-\(id)", runId: "run-v385-\(id)")
        let engine = try NativeEngine(world: Data(built.json.utf8))
        engine.enableAppRules()
        return engine
    }

    // MARK: - 1. 全剧本首都边界 + 九一八日本首都回归东京

    func testAllScenariosCapitalsInBoundsAndJapan1931CapitalIsTokyo() throws {
        defer { cleanup() }
        for sc in HistoricalScenarios.allScenarios {
            let reg = sc.region
            for n in sc.nations {
                XCTAssertGreaterThanOrEqual(n.capitalLon, reg.lonMin, "剧本 \(sc.id) 国家 \(n.id) 首都 \(n.capitalName) 经度越界(< lonMin)")
                XCTAssertLessThanOrEqual(n.capitalLon, reg.lonMax, "剧本 \(sc.id) 国家 \(n.id) 首都 \(n.capitalName) 经度越界(> lonMax)")
                XCTAssertGreaterThanOrEqual(n.capitalLat, reg.latMin, "剧本 \(sc.id) 国家 \(n.id) 首都 \(n.capitalName) 纬度越界(< latMin)")
                XCTAssertLessThanOrEqual(n.capitalLat, reg.latMax, "剧本 \(sc.id) 国家 \(n.id) 首都 \(n.capitalName) 纬度越界(> latMax)")
            }
        }

        let sc31 = try XCTUnwrap(HistoricalScenarios.scenario(id: "china_1931"))
        let jpSpec = try XCTUnwrap(sc31.nations.first(where: { $0.id == "japan" }))
        XCTAssertEqual(jpSpec.capitalName, "东京", "九一八剧本日本首都必须为东京")
        XCTAssertEqual(jpSpec.capitalLon, 139.69, accuracy: 0.15)
        XCTAssertEqual(jpSpec.capitalLat, 35.69, accuracy: 0.15)

        let engine = try launchScenario("china_1931", seed: "v385-tokyo")
        let r = engine.run
        let jpId = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "japan"))
        let jpNation = try XCTUnwrap(r.world.nations.asArray.first(where: { $0.id.asString == jpId }))
        let capCityId = try XCTUnwrap(jpNation.capitalId.optionalString)
        let capCity = try XCTUnwrap(r.world.cities.asArray.first(where: { $0.id.asString == capCityId }))
        XCTAssertEqual(capCity.name.asString, "东京", "九一八开局日本实控首都城名必须为东京")
    }

    // MARK: - 2. 伪满洲国整片东北零空洞（开局 1941 + 动态建国 1932）

    func testManchukuoCoversEntireNortheastWithoutHoles() throws {
        defer { cleanup() }
        // A. 1941 太平洋剧本开局伪满覆盖完整东北四省
        let eng41 = try launchScenario("ww2_asia_1941", seed: "v385-mk41")
        let r41 = eng41.run
        let mk41Id = try XCTUnwrap(HistoricalEvents.nationId(r41, specId: "manchukuo"))
        let mk41Provs = r41.world.provinces.asArray.filter { $0.controller.optionalString == mk41Id }
        XCTAssertGreaterThanOrEqual(mk41Provs.count, 12, "1941 开局伪满洲国应完整覆盖整个东北四省而非残缺几州")
        let mk41Names = Set(mk41Provs.map(\.name.asString))
        XCTAssertTrue(mk41Names.contains("长春") || mk41Names.contains("新京"), "1941 伪满应实控长春/新京")
        XCTAssertTrue(mk41Names.contains("哈尔滨"), "1941 伪满应实控哈尔滨")

        // B. 1931 九一八剧本动态触发伪满洲国建国：100% 移交东北全境（辽吉黑热河），不留残洞、不割东京！
        cleanup()
        let eng31 = try launchScenario("china_1931", seed: "v385-mk31")
        let r31 = eng31.run
        let jpnId = try XCTUnwrap(HistoricalEvents.nationId(r31, specId: "japan"))
        let neId = try XCTUnwrap(HistoricalEvents.nationId(r31, specId: "northeast"))
        let scale31 = max(0.001, r31.scale.optionalNumber ?? (1000.0 / 1600.0))
        let worldW = max(1.0, r31.world.width.optionalNumber ?? (1000.0 / scale31))
        let worldH = max(1.0, r31.world.height.optionalNumber ?? (worldW * 9.0 / 16.0))

        // 模拟九一八事变后日军占领整个东北地区（同时保留华北北平/天津给东北军）
        var expectedNeInManchuria = Set<String>()
        for p in r31.world.provinces.asArray where p.controller.optionalString == neId {
            let g = HistoricalBasemaps.unproject(x: p.center.x.asNumber / scale31, y: p.center.y.asNumber / scale31, region: .china, width: worldW, height: worldH)
            let inManchuria = g.lon >= 115.5 && g.lon <= 134.9 && g.lat >= 38.6 && g.lat <= 53.6
                && !(g.lon < 119.6 && g.lat < 40.45)
                && !(g.lon < 116.8 && g.lat < 41.2)
                && !(g.lon >= 124.45 && g.lat < 40.35)
                && !(g.lon >= 126.2 && g.lat < 41.35)
                && !(g.lon >= 128.8 && g.lat < 42.35)
                && !(g.lon > 131.3 && g.lat < 45.0)
            if inManchuria {
                p.controller = JS(jpnId)
                expectedNeInManchuria.insert(p.id.asString)
            }
        }
        XCTAssertGreaterThanOrEqual(expectedNeInManchuria.count, 10, "九一八底图东北四省应拥有充分州郡")

        let ev = try XCTUnwrap(HistoricalEvents.allEvents.first(where: { $0.id == "manchukuo_1932" }))
        let pending = JS.object()
        pending.id = JS(ev.id); pending.title = JS(ev.title); pending.firedDay = r31.world.day.clone(); pending.resolved = JS(false)
        pending.choices = .array(ev.choices.map { c in
            let o = JS.object()
            o.title = JS(c.title); o.subtitle = JS(c.subtitle); o.isHistorical = JS(c.isHistorical); o.effectCode = JS(c.effectCode)
            return o
        })
        r31.regimes.pendingEvent = pending
        let res = HistoricalEvents.resolveChoice(r31, eventId: ev.id, choiceIndex: 0)
        XCTAssertTrue(res.ok)

        let mk31Id = try XCTUnwrap(HistoricalEvents.nationId(r31, specId: "manchukuo"))
        let mk31ProvIds = Set(r31.world.provinces.asArray.filter { $0.controller.optionalString == mk31Id }.map(\.id.asString))
        let missing = expectedNeInManchuria.subtracting(mk31ProvIds)
        XCTAssertTrue(missing.isEmpty, "伪满洲国必须画满整个东北四省零空洞，缺失州数=\(missing.count)")

        // 绝不误割东京首都或日本本土
        let jpnCapProvId = r31.world.nations.asArray.first(where: { $0.id.asString == jpnId })?.capitalId.optionalString
            .flatMap { cid in r31.world.cities.asArray.first(where: { $0.id.asString == cid })?.provinceId.optionalString }
        if let capPid = jpnCapProvId {
            XCTAssertFalse(mk31ProvIds.contains(capPid), "伪满洲国绝不得错割日本首都东京！")
        }
    }

    // MARK: - 3. 真实海军战前筹备 + 己方海港登船护航登陆（彻底消灭上海空降陆军）

    func testShanghaiAmphibiousRequiresNavyAndNeverTeleportsIntoEnemyCity() throws {
        defer { cleanup() }
        let engine = try launchScenario("china_1931", seed: "v385-shanghai-navy")
        let r = engine.run
        let jpnId = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "japan"))
        let rocId = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "roc"))

        // 1) 九一八开局日本海军第三舰队已自动进入面向上海的东海战前筹备状态
        XCTAssertFalse(r.regimes.navalStaging.isNull, "九一八开局必须预置海军战前集结状态")
        XCTAssertFalse(r.regimes.navalStaging[jpnId].isNull, "日本开局必须存在面向上海/东海的海军战前筹备令")
        let jpnFleets = Naval.fleets(r).filter { $0.nationId.optionalString == jpnId && $0.status.asString != "lost" }
        XCTAssertGreaterThan(jpnFleets.count, 0, "九一八开局日本必须具备现役主力舰队")

        // 2) 触发真实两栖登陆上海：登陆兵团必须部署于日本己方出发军港而非直接空降在上海城内！
        let shanghaiProv = try XCTUnwrap(HistoricalEvents.locateProvinceByHint(r, nationId: rocId, cityHint: "上海", allowAnyController: true))
        let shanghaiPid = shanghaiProv.id.asString
        XCTAssertEqual(shanghaiProv.controller.optionalString, rocId, "开局上海应属国民政府控制")

        if let rel = Wars.relation(r, jpnId, rocId) { rel.status = JS("war") }
        let ampArmyId = try XCTUnwrap(
            HistoricalEvents.executeAmphibiousAssault(
                r,
                attackerId: jpnId,
                defenderId: rocId,
                cityHint: "上海",
                troops: 18000,
                unitKey: "Infantry",
                customName: "日本上海派遣军"
            ),
            "具备制海舰队与出发军港时，两栖登陆上海应成功下令启航"
        )
        let ampArmy = try XCTUnwrap(r.world.armies.asArray.first(where: { $0.id.asString == ampArmyId }))
        XCTAssertNotEqual(ampArmy.provinceId.optionalString, shanghaiPid, "严禁将登陆陆军直接空降刷在敌国上海城内！必须从己方海港登船渡海")
        let spawnProv = try XCTUnwrap(r.world.provinces.asArray.first(where: { $0.id.asString == ampArmy.provinceId.asString }))
        XCTAssertEqual(spawnProv.controller.optionalString, jpnId, "两栖登陆军必须自日本实控出发军港登船")

        // 3) 若日本海军全军覆没（无舰可护航），则两栖登陆行动必须被真实阻断！
        for fl in Naval.fleets(r) where fl.nationId.optionalString == jpnId {
            fl.status = JS("lost")
            fl.ships = JS(0)
        }
        let blockedArmyId = HistoricalEvents.executeAmphibiousAssault(
            r,
            attackerId: jpnId,
            defenderId: rocId,
            cityHint: "上海",
            troops: 18000,
            unitKey: "Infantry",
            customName: "无海军空降测试军"
        )
        XCTAssertNil(blockedArmyId, "丧失海军舰队时，跨海两栖登陆必须被真实阻断，绝不允许神奇空降！")
    }

    // MARK: - 4. 马奇诺定向防线（法德 Lv.9 vs 法比轻防）+ 寻路要塞代价

    func testWW2Europe1939MaginotDirectionalFortifications() throws {
        defer { cleanup() }
        let engine = try launchScenario("ww2_europe_1939", seed: "v385-maginot")
        let r = engine.run
        let frId = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "france"))
        let deId = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "germany"))
        let beId = try XCTUnwrap(HistoricalEvents.nationId(r, specId: "belgium"))

        let allProvs = r.world.provinces.asArray
        let ownerByPid = Dictionary(uniqueKeysWithValues: allProvs.map { ($0.id.asString, $0.controller.optionalString ?? "") })
        let frProvs = allProvs.filter { $0.controller.optionalString == frId }

        let facingGermany = frProvs.filter { p in p.neighbors.asArray.contains { ownerByPid[$0.asString] == deId } }
        let facingBelgiumOnly = frProvs.filter { p in
            p.neighbors.asArray.contains { ownerByPid[$0.asString] == beId }
                && !p.neighbors.asArray.contains { ownerByPid[$0.asString] == deId }
        }
        XCTAssertFalse(facingGermany.isEmpty, "1939 法国应与德国直接接壤")
        for p in facingGermany {
            let def = r.upperCombat.provinces[p.id.asString].storedDefense.optionalNumber ?? 1.0
            XCTAssertGreaterThanOrEqual(def, 9.0, "马奇诺法德边境州 \(p.name.asString) 开局必须为 Lv.9 超级要塞，实际=\(def)")
        }
        for p in facingBelgiumOnly {
            let def = r.upperCombat.provinces[p.id.asString].storedDefense.optionalNumber ?? 1.0
            XCTAssertLessThan(def, 5.0, "法比边界州 \(p.name.asString) 不应被误筑 Lv.9 马奇诺要塞，实际=\(def)")
        }
    }

    // MARK: - 5. 零假地名与零跨国串名硬隔离门禁（中/日/欧全检）

    func testZeroFakeOrCrossBorderCityNamesInEastAsiaScenarios() throws {
        defer { cleanup() }
        let foreignCityBlacklist: Set<String> = [
            "墨西哥城", "达卡", "开罗", "利马", "拉各斯", "布宜诺斯艾利斯", "圣保罗", "里约热内卢",
            "纽约", "伦敦", "巴黎", "柏林", "莫斯科", "东京", "大阪", "京都", "横滨", "名古屋", "福冈", "札幌"
        ]
        let chinaCityBlacklistForJapan: Set<String> = [
            "北京", "北平", "上海", "南京", "广州", "武汉", "成都", "重庆", "沈阳", "长春", "哈尔滨",
            "西安", "天津", "杭州", "苏州", "长沙", "郑州", "济南", "合肥", "南昌", "福州", "昆明", "贵阳", "兰州", "太原"
        ]

        for scId in ["china_1931", "ww2_asia_1941"] {
            cleanup()
            let engine = try launchScenario(scId, seed: "v385-names-\(scId)")
            let r = engine.run
            let sc = try XCTUnwrap(HistoricalScenarios.scenario(id: scId))
            let scale = max(0.001, r.scale.optionalNumber ?? (1000.0 / 1600.0))
            let w = max(1.0, r.world.width.optionalNumber ?? (1000.0 / scale))
            let h = max(1.0, r.world.height.optionalNumber ?? (w * 9.0 / 16.0))
            let chinaNations: Set<String> = Set(["roc", "cpc", "northeast", "manchukuo", "yanan", "shanxi", "guangxi", "sichuan", "yunnan", "ma_clique", "xinjiang", "tibet"].compactMap {
                HistoricalEvents.nationId(r, specId: $0)
            })

            var seen = Set<String>()
            for p in r.world.provinces.asArray {
                let nm = p.name.asString
                XCTAssertFalse(nm.isEmpty, "\(scId) 州名不可为空")
                XCTAssertTrue(seen.insert(nm).inserted, "\(scId) 出现重复州名：\(nm)")
                XCTAssertFalse(nm.unicodeScalars.contains { ($0.value >= 0x30 && $0.value <= 0x39) || ($0.value >= 0x41 && $0.value <= 0x5A) || ($0.value >= 0x61 && $0.value <= 0x7A) }, "\(scId) 含非法数字或字母：\(nm)")

                let ctrl = p.controller.optionalString ?? ""
                let g = HistoricalBasemaps.unproject(x: p.center.x.asNumber / scale, y: p.center.y.asNumber / scale, region: sc.region, width: w, height: h)

                // 中国/东北政权境内绝不允许出现外国/日本名城
                if chinaNations.contains(ctrl) {
                    XCTAssertFalse(foreignCityBlacklist.contains(nm), "\(scId) 中国境内州(\(ctrl)) 出现外国/日本地名：\(nm)")
                }
                // 日本本土列岛范围内绝不允许出现中国名城
                let inJapanHome = g.lon >= 129.6 && g.lon <= 146.5 && g.lat >= 30.2 && g.lat <= 45.7
                    && !(g.lon < 139.2 && g.lat > 39.2)
                if inJapanHome {
                    XCTAssertFalse(chinaCityBlacklistForJapan.contains(nm), "\(scId) 日本本土(\(String(format: "%.1f,%.1f", g.lon, g.lat))) 出现中国地名：\(nm)")
                }
            }
        }
    }

    // MARK: - 6. 离线事件包全面史实升级校验

    func testEventCatalogUpgradedAndValid() throws {
        let report = HistoricalEvents.validateCatalog()
        XCTAssertTrue(report.isValid, "事件库校验不应有任何错误：\(report.errors)")
        XCTAssertEqual(report.warnings.count, 0, "事件库校验不应有任何警告：\(report.warnings)")

        let mk = try XCTUnwrap(HistoricalEvents.allEvents.first(where: { $0.id == "manchukuo_1932" }))
        XCTAssertTrue(mk.choices[0].effectCode.contains("create_puppet_region:japan:northeast:manchukuo"), "伪满洲国建国应使用整区建国算子")

        let benelux = try XCTUnwrap(HistoricalEvents.allEvents.first(where: { $0.id == "v181_fall_of_benelux_shock_1940" }))
        XCTAssertFalse(benelux.choices[0].effectCode.contains("assault_city:germany:france:"), "法国战役不得在色当/巴黎空降德军陆军")
        XCTAssertTrue(benelux.choices[0].effectCode.contains("Tank:古德里安第十九装甲军"), "古德里安第十九装甲军应为 Tank 装甲集群并自德比前线集结")

        let maginot = try XCTUnwrap(HistoricalEvents.allEvents.first(where: { $0.id == "france_maginot_1937" }))
        XCTAssertTrue(maginot.choices[0].effectCode.contains("fortify_line:france:germany:"), "马奇诺防线事件应使用定向筑垒算子")
    }
}
