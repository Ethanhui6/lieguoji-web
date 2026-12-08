import XCTest
import Foundation
@testable import LieguojiCore

/// v16.0.0 史诗级全面重构回归测试：
/// 1. 全部 52 幅内置真实高清历史照片/博物馆名画（EventArt/*.jpg）存在性、有效 JPEG 头与体积校验；
/// 2. 全部 161 条历史事件 100% 升级为钢铁雄心级「史实路线 + 架空分支」双抉择，及 `eventControl`（亲手抉择 / 史实自动 / 自由演义）实机切换；
/// 3. 自然弯曲水系（Catmull-Rom 河谷曲线 + 源头细线渐变 + 斜接法线）与 `MapLayers.stylizedRiverMesh` 渲染网格不变量；
/// 4. 核心模拟零分配 `Daily.frame` 值类型指纹缓存、`ArmyOrders.engaged` O(1) 缓存与 `Service` 新 RPC 回归校验。
final class V16OverhaulTests: XCTestCase {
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

    private func launchScenario(
        _ id: String,
        seed: String,
        route: String = "historical",
        eventControl: String? = nil
    ) throws -> NativeEngine {
        guard let sc = HistoricalScenarios.scenario(id: id) else {
            throw NSError(domain: "V16OverhaulTests", code: 1, userInfo: [NSLocalizedDescriptionKey: "Missing scenario \(id)"])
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
        opt.eventControl = eventControl
        let built = try NativeCreation.generate(opt, inputs: inputs, worldId: "v16-\(id)", runId: "run-v16-\(id)")
        let engine = try NativeEngine(world: Data(built.json.utf8))
        engine.enableAppRules()
        return engine
    }

    // MARK: - 1. 52 幅内置真实高清历史图片完整性校验

    func testBundledEventArtAssetsExistAndValidJPEG() throws {
        let artDir = NativeCreationTests.resources.appendingPathComponent("EventArt")
        let keys = Set(HistoricalEvents.allEvents.map(\.illustration))
        XCTAssertGreaterThanOrEqual(keys.count, 50, "历史事件目录应映射 50+ 幅独立高清历史图片")

        for key in keys.sorted() {
            let fileURL = artDir.appendingPathComponent("\(key).jpg")
            XCTAssertTrue(FileManager.default.fileExists(atPath: fileURL.path), "缺少内置高清历史事件配图：EventArt/\(key).jpg")
            let data = try Data(contentsOf: fileURL)
            XCTAssertGreaterThanOrEqual(data.count, 10_000, "EventArt/\(key).jpg 体积过小（\(data.count)B），疑似损坏或占位图")
            XCTAssertEqual(data[0], 0xFF, "EventArt/\(key).jpg 必须为有效 JPEG SOI 头")
            XCTAssertEqual(data[1], 0xD8, "EventArt/\(key).jpg 必须为有效 JPEG SOI 头")
        }
    }

    // MARK: - 2. 100% 钢铁雄心双分支事件与亲手抉择/史实自动实时切换

    func testHOI4EventControlAndAll161EventsMultiChoice() throws {
        defer { cleanup() }
        let all = HistoricalEvents.allEvents
        XCTAssertGreaterThanOrEqual(all.count, 160)
        for ev in all {
            XCTAssertGreaterThanOrEqual(ev.choices.count, 2, "事件 \(ev.id) 应至少包含 2 项（史实路线 + 架空分支）抉择")
            XCTAssertTrue(ev.choices.contains { $0.isHistorical }, "事件 \(ev.id) 缺少史实路线选项")
            XCTAssertTrue(ev.choices.contains { !$0.isHistorical }, "事件 \(ev.id) 缺少架空分支选项")
        }

        // 在「史实路线 + 亲手抉择 (decide)」下，1936 莱茵兰事件必须以未决交互弹窗呈递全部选项，允许玩家亲手拍板走向！
        let eng = try launchScenario("ww2_eve_1936", seed: "v16-hoi4-decide", route: "historical", eventControl: "decide")
        let r = eng.run
        XCTAssertEqual(HistoricalEvents.eventControlMode(r), "decide")

        // v38.7.9 起 ww2_eve_1936 从真实历史 1936 年 1 月 1 日启程，莱茵兰进军按史实于 1936 年 3 月（约第 60 日）触发
        var modal: HistoricalEvents.PendingModal? = nil
        for _ in 0..<75 {
            eng.advance(days: 1)
            if let m = HistoricalEvents.pendingModal(r) {
                modal = m
                break
            }
        }
        XCTAssertNotNil(modal, "亲手抉择模式下推进至 1936 年 3 月（75 日内）应弹出首个可交互历史事件（莱茵兰进军）")
        XCTAssertEqual(modal?.resolved, false, "亲手抉择模式下事件绝不能静默自动生效，必须交由玩家选择史实或架空分支")
        XCTAssertGreaterThanOrEqual(modal?.choices.count ?? 0, 2, "交互事件弹窗应完整提供史实与架空选项")

        // 玩家选择架空分支（索引 1：法军强硬出兵驱逐德军），验证真实宣战生效！
        if let m = modal {
            let res = HistoricalEvents.resolveChoice(r, eventId: m.id, choiceIndex: 1)
            XCTAssertTrue(res.ok)
            XCTAssertNil(HistoricalEvents.pendingModal(r))
            if let fr = HistoricalEvents.nationId(r, specId: "france"),
               let de = HistoricalEvents.nationId(r, specId: "germany") {
                XCTAssertTrue(RunWindow.atWar(r, fr, de), "选择架空强硬分支后法德应立即在引擎层真实开战")
            }
        }

        // 测试 Service RPC 实时切换 eventControl 与 historicalRoute
        let svc = EngineService()
        _ = svc.adopt(eng)
        let rCtrl = svc.handle("setEventControl", ["mode": "historical"], payload: nil)
        XCTAssertTrue(rCtrl.ok)
        XCTAssertEqual(HistoricalEvents.eventControlMode(r), "historical")

        let rRoute = svc.handle("setHistoricalRoute", ["route": "sandbox"], payload: nil)
        XCTAssertTrue(rRoute.ok)
        XCTAssertFalse(HistoricalEvents.isHistoricalRoute(r), "局内切至架空路线后应立即解除历史锁盟")
    }

    // MARK: - 3. 自然弯曲河道与 StylizedRiverMesh 渲染网格不变量

    func testNaturalCartographicRiversAndStylizedMesh() throws {
        defer { cleanup() }
        let inputs = try loadInputsAndAtlas()
        for reg in [HistoricalRegion.europe, .china] {
            let h = HistoricalBasemaps.generateHeights(region: reg, document: inputs.document).map(Int.init)
            let rawMesh = HistoricalGeography.buildRiverMesh(region: reg, elevations: h, graph: inputs.grid)
            XCTAssertGreaterThan(rawMesh.count, 1200, "\(reg.title) Catmull-Rom 加密河道网格应显著平滑且顶点数充沛（实际 \(rawMesh.count)）")
            XCTAssertEqual(rawMesh.count % 12, 0, "原始河流网格应严格按每段 6 顶点 × 2 坐标对齐")

            let stylized = MapLayers.stylizedRiverMesh(from: rawMesh)
            // v38.9.0：精确核算河道四边形 (24 float)、耳切湖心三角哨兵 (12 float) 与闭合湖岸免收尖控制哨兵 (0 float)
            var expectedFloats = 0
            let slotCount = rawMesh.count / 12
            for q in 0..<slotCount {
                let b = q * 12
                let l0x = rawMesh[b], l0y = rawMesh[b + 1]
                let r0x = rawMesh[b + 2], r0y = rawMesh[b + 3]
                let l1x = rawMesh[b + 4], l1y = rawMesh[b + 5]
                let v3x = rawMesh[b + 6], v3y = rawMesh[b + 7]
                let r1x = rawMesh[b + 8], r1y = rawMesh[b + 9]
                let v5x = rawMesh[b + 10], v5y = rawMesh[b + 11]
                if l0x < -90_000 && l0x == r0x && l0y == r0y && l0x == l1x && l0y == l1y
                    && l0x == v3x && l0y == v3y && l0x == r1x && l0y == r1y && l0x == v5x && l0y == v5y {
                    continue
                }
                if l0x == v3x && l0y == v3y && r0x == r1x && r0y == r1y && l1x == v5x && l1y == v5y
                    && (l0x != r0x || l0y != r0y) && (r0x != l1x || r0y != l1y) && (l0x != l1x || l0y != l1y) {
                    expectedFloats += 12
                } else {
                    expectedFloats += 24
                }
            }
            XCTAssertEqual(stylized.count % 12, 0, "stylizedRiverMesh 必须严格按 3 顶点 × 4 浮点三角面对齐")
            XCTAssertEqual(stylized.count, expectedFloats, "stylizedRiverMesh 应按河道 quad=24 / 湖心三角=12 精确产出每顶点 4 浮点")
            var minAcross: Float = 99, maxAcross: Float = -99
            var minAlong: Float = 99, maxAlong: Float = -99
            var i = 0
            while i + 3 < stylized.count {
                let x = stylized[i], y = stylized[i + 1], across = stylized[i + 2], along = stylized[i + 3]
                XCTAssertTrue(x.isFinite && y.isFinite && across.isFinite && along.isFinite)
                minAcross = min(minAcross, across); maxAcross = max(maxAcross, across)
                minAlong = min(minAlong, along); maxAlong = max(maxAlong, along)
                i += 4
            }
            XCTAssertEqual(minAcross, -1.0, accuracy: 0.001)
            XCTAssertEqual(maxAcross, 1.0, accuracy: 0.001)
            XCTAssertGreaterThanOrEqual(minAlong, 0.0)
            XCTAssertGreaterThan(maxAlong, 10.0, "stylizedRiverMesh 沿程坐标应按世界河长累积递增，供下游波纹流光着色器驱动")
        }
    }

    // MARK: - 4. 核心性能缓存与防崩健壮性校验

    func testCorePerfCachesAndDefensiveSafety() throws {
        defer { cleanup() }
        let eng = try launchScenario("ww2_europe_1939", seed: "v16-perf", route: "historical", eventControl: "historical")
        let r = eng.run

        // 连续推演 12 日含战时行军、交锋与经济结算，验证零崩与缓存一致性
        eng.advance(days: 12)
        let f1 = Daily.frame(r)
        let f2 = Daily.frame(r)
        XCTAssertEqual(f1.eligible, f2.eligible, "零分配 WholeFrameSig 缓存命中必须返回完全等价的 eligible 集合")
        XCTAssertEqual(f1.held, f2.held, "零分配 WholeFrameSig 缓存命中必须返回完全等价的 held 集合")

        // 验证 ArmyOrders.engaged O(1) 缓存与真实 fighting 状态一致
        for a in r.world.armies.asArray where a.status.asString == "fighting" {
            XCTAssertTrue(ArmyOrders.engaged(r, a), "交战中军团必须被 O(1) engaged 缓存精准识别")
        }
    }

    // MARK: - 5. v16.1.0 时代科技命名纯净度与科研节奏回归校验

    func testEraAuthenticTechTierNamesAndPacing() throws {
        // 1. 先秦/中古时代 1–6 阶军备与水师名称绝不得出现「机械化」「航母」「核动力」等现代穿越词
        let forbidden = ["机械化", "航母", "核动力", "坦克", "喷气", "导弹"]
        for era in [HistoricalEra.antiquity, .medieval] {
            for branch in WorldDepth.TechBranch.allCases {
                for lvl in 1...6 {
                    let title = branch.tierName(lvl, era: era)
                    XCTAssertFalse(title.isEmpty)
                    for bad in forbidden {
                        XCTAssertFalse(title.contains(bad), "\(era.rawValue) \(branch.rawValue) T\(lvl) 出现时代穿越词「\(title)」")
                    }
                }
            }
        }
        // 2. 二战与现代专属科技名保持完整
        XCTAssertEqual(WorldDepth.TechBranch.military.tierName(6, era: .ww2), "喷气空地协同")
        XCTAssertEqual(WorldDepth.TechBranch.naval.tierName(6, era: .modern), "核动力特混编队")

        // 3. 中古/先秦剧本内 NationInfo 导出的 tech.tierName 严格遵循当前时代且不出现穿越词
        defer { cleanup() }
        let eng = try launchScenario("sanguo_208", seed: "v161-era", route: "historical", eventControl: "historical")
        let data = try XCTUnwrap(eng.nationInfo(0))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let techRows = try XCTUnwrap(json["tech"] as? [[String: Any]])
        XCTAssertEqual(techRows.count, 4)
        for row in techRows {
            let tn = (row["tierName"] as? String) ?? ""
            XCTAssertFalse(tn.isEmpty)
            for bad in forbidden {
                XCTAssertFalse(tn.contains(bad), "三国剧本 NationInfo 科技名出现现代穿越词：\(tn)")
            }
        }
    }
}
