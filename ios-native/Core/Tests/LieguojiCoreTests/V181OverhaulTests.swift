import XCTest
import Foundation
@testable import LieguojiCore

final class V181OverhaulTests: XCTestCase {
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

    override func tearDown() {
        Session.uninstall()
        UnitKinds.enabled = false
        DeclarationEngine.temper = nil
        DeclarationEngine.pact = nil
        DeclarationEngine.stance = nil
        ArmyAutonomy.temper = nil
        super.tearDown()
    }

    private func launchScenario(_ id: String, seed: String) throws -> NativeEngine {
        guard let sc = HistoricalScenarios.scenario(id: id) else {
            throw NSError(domain: "V181", code: 1, userInfo: [NSLocalizedDescriptionKey: "Missing scenario \(id)"])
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
        let built = try NativeCreation.generate(opt, inputs: inputs, worldId: "v181-\(id)", runId: "run-v181-\(id)")
        let engine = try NativeEngine(world: Data(built.json.utf8))
        engine.enableAppRules()
        return engine
    }

    func testNationalSpiritsCatalogAnd12AxisAggregation() {
        XCTAssertGreaterThanOrEqual(NationalSpirits.allSpecs.count, 40, "应至少内置 40+ 条史实国家精神")
        XCTAssertNotNil(NationalSpirits.byId["spirit_non_resistance_1931"])
        XCTAssertNotNil(NationalSpirits.byId["spirit_kwantung_rail_blitz"])
        XCTAssertNotNil(NationalSpirits.byId["spirit_united_front_1937"])
        XCTAssertNotNil(NationalSpirits.byId["spirit_overextended_china_quagmire"])
        XCTAssertNotNil(NationalSpirits.byId["spirit_wehrmacht_blitzkrieg"])
        XCTAssertNotNil(NationalSpirits.byId["spirit_great_patriotic_war"])

        for sp in NationalSpirits.allSpecs {
            XCTAssertFalse(sp.name.isEmpty, "精神 \(sp.id) 缺少名称")
            XCTAssertFalse(sp.description.isEmpty, "精神 \(sp.id) 缺少史实说明")
            XCTAssertFalse(sp.modifierTags.isEmpty, "精神 \(sp.id) 应至少产生 1 条可见数值修正标签")
        }
    }

    func testChina1931OpeningSpiritsAndHistoricalPhaseProgression() throws {
        let engine = try launchScenario("china_1931", seed: "v181-china-1931")
        let r = engine.run
        guard let japanId = HistoricalEvents.nationId(r, specId: "japan"),
              let neId = HistoricalEvents.nationId(r, specId: "northeast"),
              let rocId = HistoricalEvents.nationId(r, specId: "roc") else {
            XCTFail("缺少 china_1931 核心势力")
            return
        }

        // 1. 开局史实精神与学说校准：东北军不抵抗令（不再误套持久游击），关东军南满铁道先手
        XCTAssertTrue(NationalSpirits.has(r, nationId: neId, spiritId: "spirit_non_resistance_1931"))
        XCTAssertTrue(NationalSpirits.has(r, nationId: japanId, spiritId: "spirit_kwantung_rail_blitz"))
        XCTAssertTrue(NationalSpirits.has(r, nationId: rocId, spiritId: "spirit_warlord_fragmentation_1931"))
        XCTAssertNotEqual(MilitaryDoctrines.doctrineId(r, nationId: neId), .protractedGuerrilla, "1931 东北边防军开局不应误挂持久游击学说")

        let jpAgg = NationalSpirits.aggregate(r, nationId: japanId)
        let neAgg = NationalSpirits.aggregate(r, nationId: neId)
        XCTAssertGreaterThanOrEqual(jpAgg.attackPct, 50.0, "关东军开局应拥有压倒性进攻优势")
        XCTAssertGreaterThanOrEqual(jpAgg.siegeMult, 2.0, "关东军南满铁道破城倍率应显著高于常规")
        XCTAssertLessThanOrEqual(neAgg.defensePct, -40.0, "不抵抗令下东北防务组织度应大幅受损")
        XCTAssertLessThanOrEqual(neAgg.fortResistMult, 0.50, "不抵抗令下东北城防抵抗应显著降低以便速陷")

        // 2. 检验阶段演进：七七事变摘除派系割据并挂载全民族抗日统一战线；武汉会战令日军挂上华中泥潭
        NationalSpirits.remove(r, nationId: rocId, spiritId: "spirit_warlord_fragmentation_1931")
        NationalSpirits.grant(r, nationId: rocId, spiritId: "spirit_united_front_1937", durationDays: 0)
        NationalSpirits.remove(r, nationId: japanId, spiritId: "spirit_kwantung_rail_blitz")
        NationalSpirits.grant(r, nationId: japanId, spiritId: "spirit_overextended_china_quagmire", durationDays: 0)

        let rocLate = NationalSpirits.aggregate(r, nationId: rocId)
        let jpLate = NationalSpirits.aggregate(r, nationId: japanId)
        XCTAssertGreaterThanOrEqual(rocLate.defensePct, 25.0)
        XCTAssertGreaterThanOrEqual(rocLate.manpowerMult, 1.40)
        XCTAssertGreaterThanOrEqual(jpLate.supplyDrainMult, 1.45, "全面侵华战线拉长后日军补给耗损应大幅攀升")
    }

    func testV181EventsAndEffectBadges() {
        let v181Ids = HistoricalEvents.allEvents.map(\.id).filter { $0.hasPrefix("v181_") }
        XCTAssertGreaterThanOrEqual(v181Ids.count, 24, "应至少新增 24 条 v18.1.0 深度多维国家精神事件")

        let badges = HistoricalEvents.effectModifierBadges(
            effectCode: "spirit:japan:spirit_kwantung_rail_blitz:260|remove_spirit:roc:spirit_warlord_fragmentation_1931|assault_city:japan:roc:上海:26000:Infantry:上海派遣军|ic:roc:20"
        )
        XCTAssertTrue(badges.contains(where: { $0.text.contains("南满铁道先手") }))
        XCTAssertTrue(badges.contains(where: { $0.text.contains("解除【派系割据") }))
        XCTAssertTrue(badges.contains(where: { $0.text.contains("强袭上海") }))
    }

    func testChina1931DivisionsAndCitiesPurified() throws {
        let engine = try launchScenario("china_1931", seed: "v181-divisions")
        let provs = engine.run.world.provinces.asArray
        XCTAssertGreaterThanOrEqual(provs.count, 320, "china_1931 行政区划扩容后应 >= 320 州")
        let forbiddenSuffixes = ["区", "县", "镇", "乡", "街道"]
        let cityProperNouns: Set<String> = ["景德镇"]
        for p in provs {
            let name = p.name.optionalString ?? ""
            XCTAssertFalse(name.isEmpty)
            XCTAssertFalse(name.unicodeScalars.contains(where: { $0.value >= 48 && $0.value <= 57 }), "城市名 \(name) 不得含数字编号")
            guard !cityProperNouns.contains(name) else { continue }
            for suf in forbiddenSuffixes where name.count >= 3 && name.hasSuffix(suf) {
                XCTFail("城市名 \(name) 不得带基层区划后缀 \(suf)")
            }
        }
    }

    func testExternalMapExpandedCodeDictionaryAndTolerance() {
        XCTAssertGreaterThanOrEqual(MapChartImporter.codeDictionary.count, 200, "全球/省级/州级外部地图代码词典应 >= 200")
        for code in ["CN-AH", "CN-JX", "CN-GX", "CN-HK", "CN-MO", "JP-01", "JP-27", "JP-47", "US-CA", "US-NY", "KZ", "BY", "CL", "MY"] {
            XCTAssertNotNil(MapChartImporter.lookupAnchor(codeOrName: code), "外部地图代码 \(code) 必须有精准经纬锚点")
        }

        // 测试自定义容差聚类（轻微色差在容差 48 下自动合为一个干净国家，不碎成杂色斑点）
        let w = 64, h = 40
        var rgba = [UInt8](repeating: 0, count: w * h * 4)
        for y in 0..<h {
            for x in 0..<w {
                let off = (y * w + x) * 4
                let isLand = x >= 12 && x <= 50 && y >= 8 && y <= 30
                if isLand {
                    let jitter: UInt8 = UInt8((x + y) % 12)
                    rgba[off] = 180 + jitter
                    rgba[off + 1] = 60
                    rgba[off + 2] = 55
                    rgba[off + 3] = 255
                } else {
                    rgba[off] = 240; rgba[off + 1] = 245; rgba[off + 2] = 250; rgba[off + 3] = 255
                }
            }
        }
        let res = MapChartImporter.vectorizeRGBAImage(
            rgba: rgba, width: w, height: h, region: .china, title: "抗噪测试",
            stripWatermark: false, targetGridW: 64, targetGridH: 40, colorTolerance: 48.0
        )
        switch res {
        case .success(let bp):
            XCTAssertEqual(bp.regions.count, 1, "容差 48 下轻微压缩色偏应合并为 1 个干净政区")
        case .failure(let err):
            XCTFail("vectorizeRGBAImage 失败: \(err)")
        }
    }

    func testServiceNationalSpiritsRPC() throws {
        let engine = try launchScenario("china_1931", seed: "v181-rpc")
        let svc = EngineService()
        _ = svc.adopt(engine)
        let reply = svc.handle("nationalSpirits", ["n": 0], payload: nil)
        XCTAssertTrue(reply.ok)
        let data = try XCTUnwrap(reply.data)
        let snap = try JSONDecoder().decode(NationalSpirits.NationSpiritsSnapshot.self, from: data)
        XCTAssertFalse(snap.nationId.isEmpty)
    }
}
