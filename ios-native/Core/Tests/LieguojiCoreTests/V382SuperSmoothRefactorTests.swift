import XCTest
import Foundation
@testable import LieguojiCore

final class V382SuperSmoothRefactorTests: XCTestCase {

    private func cleanup() {
        Session.uninstall()
        UnitKinds.enabled = false
        Naval.sea = nil
        Naval.cellsCache = nil
        WorldSoA.clearSharedCache()
        AuthoritativeWorldKernel.clearSharedCache()
        TradeRoutes.clearCache()
        MaritimeTerritory.clearCache()
    }

    /// 构造一个 4 州线链世界：`p0(国A都城) — p1(国B) — p2(国B都城) — p3(国A孤悬飞地)`，
    /// 用于精准验证纯值内核 BFS 补给连通、敌后合围识别、每日断粮衰减以及商路/断链导出。
    private func makeLinearSupplyRun(atWar: Bool, alliedAccess: Bool = false) -> JS {
        let r = JS.object()
        r.scale = JS(1.0)
        r.regimes = JS.object()
        r.regimes.enabled = JS(true)

        let world = JS.object()
        world.day = JS(42)

        func makeProv(_ id: String, _ name: String, owner: String, x: Double, y: Double, neighbors: [String]) -> JS {
            let p = JS.object()
            p.id = JS(id)
            p.name = JS(name)
            p.controller = JS(owner)
            p.owner = JS(owner)
            let c = JS.object()
            c.x = JS(x); c.y = JS(y)
            p.center = c
            p.neighbors = .array(neighbors.map { JS($0) })
            return p
        }

        world.provinces = .array([
            makeProv("p0", "西京", owner: "nA", x: 100, y: 200, neighbors: ["p1"]),
            makeProv("p1", "中关", owner: "nB", x: 240, y: 200, neighbors: ["p0", "p2"]),
            makeProv("p2", "东都", owner: "nB", x: 380, y: 200, neighbors: ["p1", "p3"]),
            makeProv("p3", "孤城", owner: "nA", x: 520, y: 200, neighbors: ["p2"]),
        ])

        let c0 = JS.object(); c0.id = JS("c0"); c0.provinceId = JS("p0"); c0.name = JS("西京城")
        let c2 = JS.object(); c2.id = JS("c2"); c2.provinceId = JS("p2"); c2.name = JS("东都城")
        world.cities = .array([c0, c2])

        let nA = JS.object(); nA.id = JS("nA"); nA.name = JS("秦国"); nA.capitalId = JS("c0"); nA.color = JS("#a83226")
        let nB = JS.object(); nB.id = JS("nB"); nB.name = JS("晋国"); nB.capitalId = JS("c2"); nB.color = JS("#365d8a")
        world.nations = .array([nA, nB])

        let sc = JS.object()
        sc.provinces = .array(["p0", "p1", "p2", "p3"].map { pid -> JS in
            let row = JS.object()
            row.provinceId = JS(pid)
            row.population = JS(120_000)
            return row
        })
        if atWar {
            let rel = JS.object()
            rel.a = JS("nA"); rel.b = JS("nB"); rel.status = JS("war")
            sc.relations = .array([rel])
        } else {
            let rel = JS.object()
            rel.a = JS("nA"); rel.b = JS("nB"); rel.status = JS(alliedAccess ? "allied" : "neutral")
            sc.relations = .array([rel])
        }
        if alliedAccess {
            let rec = JS.object()
            rec.id = JS("ally_0")
            rec.members = .array([JS("nA"), JS("nB")])
            rec.endedTick = .null
            r.alliances = JS.object()
            r.alliances.records = .array([rec])
        }
        world.statecraft = sc

        let aHome = JS.object()
        aHome.id = JS("army_home"); aHome.name = JS("京畿卫队"); aHome.nationId = JS("nA")
        aHome.provinceId = JS("p0"); aHome.troops = JS(15_000); aHome.supplies = JS(80.0); aHome.morale = JS(85.0); aHome.status = JS("idle")

        let aCut = JS.object()
        aCut.id = JS("army_cut"); aCut.name = JS("孤悬偏师"); aCut.nationId = JS("nA")
        aCut.provinceId = JS("p3"); aCut.troops = JS(8_000); aCut.supplies = JS(60.0); aCut.morale = JS(70.0); aCut.status = JS("idle")

        world.armies = .array([aHome, aCut])
        r.world = world
        r.armyPositions = JS.object()
        r.armyPositions.records = JS.object()
        return r
    }

    // MARK: - 38.1.7 AuthoritativeWorldKernel Supply Connectivity & Encirclement Attrition

    func testAuthoritativeWorldKernelEncirclementAndAttrition() {
        defer { cleanup() }
        UnitKinds.enabled = true

        let r = makeLinearSupplyRun(atWar: true, alliedAccess: false)
        let kernel = AuthoritativeWorldKernel.shared(for: r)
        let report = kernel.supplyReport()

        XCTAssertEqual(report.day, 42)
        XCTAssertEqual(report.suppliedProvinceMask.count, 4)
        XCTAssertTrue(report.suppliedProvinceMask[0], "国A首都西京应具备补给连通")
        XCTAssertTrue(report.suppliedProvinceMask[1], "国B中关经东都应具备补给连通")
        XCTAssertTrue(report.suppliedProvinceMask[2], "国B首都东都应具备补给连通")
        XCTAssertFalse(report.suppliedProvinceMask[3], "国A孤城被敌境彻底切断，不得具备陆海补给连通")
        XCTAssertFalse(report.encircledArmyIds.contains("army_home"), "首都驻军不得误判合围")
        XCTAssertTrue(report.encircledArmyIds.contains("army_cut"), "孤城断供军团必须被精准标记为合围断供")

        // 每日合围断粮/士气衰减（App 模式生效）
        AuthoritativeWorldKernel.applyDailyEncirclementAttrition(r)
        XCTAssertEqual(r.world.armies[0].fieldNumber("supplies"), 80.0, accuracy: 1e-6)
        XCTAssertEqual(r.world.armies[0].fieldNumber("morale"), 85.0, accuracy: 1e-6)
        XCTAssertEqual(r.world.armies[1].fieldNumber("supplies"), 56.5, accuracy: 1e-6)
        XCTAssertEqual(r.world.armies[1].fieldNumber("morale"), 67.8, accuracy: 1e-6)

        // 若国B为同盟并具备军事通行权，孤城军团借道盟国补给网，应自动解除合围
        let rAlly = makeLinearSupplyRun(atWar: false, alliedAccess: true)
        let allyReport = AuthoritativeWorldKernel.shared(for: rAlly).supplyReport()
        XCTAssertFalse(allyReport.encircledArmyIds.contains("army_cut"), "盟友通行走廊应保障补给，不误判合围")
    }

    // MARK: - 38.1.6 / 38.1.9 Strategic Flows Export & Codable Round-Trip

    func testStrategicFlowsExportAndJSONRoundTrip() throws {
        defer { cleanup() }
        UnitKinds.enabled = true

        let r = makeLinearSupplyRun(atWar: true)
        let exported = AuthoritativeWorldKernel.exportStrategicFlows(r)
        XCTAssertEqual(exported.day, 42)
        XCTAssertTrue(exported.encircledArmyIds.contains("army_cut"))
        XCTAssertEqual(exported.supplyCuts.count, 1, "孤悬偏师应导出 1 条指向本国首都的朱砂补给断链")
        if let cut = exported.supplyCuts.first {
            XCTAssertTrue(cut.ax.isFinite && cut.ay.isFinite && cut.bx.isFinite && cut.by.isFinite)
            XCTAssertEqual(cut.ax, 520, accuracy: 0.1)
            XCTAssertEqual(cut.bx, 100, accuracy: 0.1)
        }

        let data = try JSONEncoder().encode(exported)
        let decoded = try JSONDecoder().decode(AuthoritativeWorldKernel.StrategicFlowExport.self, from: data)
        XCTAssertEqual(decoded, exported)
    }

    // MARK: - 38.1.8 Deterministic Multi-Core Parallel Map

    func testDeterministicParallelMapPreservesExactOrder() {
        let input = Array(0..<128)
        let parallel = AuthoritativeWorldKernel.deterministicParallelMap(input, parallelThreshold: 16) { x in
            (x &* 2654435761) ^ (x << 5)
        }
        let serial = input.map { x in
            (x &* 2654435761) ^ (x << 5)
        }
        XCTAssertEqual(parallel, serial)
    }

    // MARK: - 38.1.9 LGB4 Frame-to-Frame Delta Wire & Bandwidth Reduction

    func testLGB4DeltaRoundTripAndBandwidthSavings() throws {
        let provCount = 200
        let nationCount = 20
        let owners0 = (0..<provCount).map { $0 % nationCount }
        var owners1 = owners0
        owners1[12] = 3
        owners1[87] = 5

        let nations0: [GameState.Nation] = (0..<nationCount).map { i in
            var n = GameState.Nation(
                provinces: 10, cities: 4, population: 500_000 + i * 10_000,
                grain: 2500, troops: 40_000, gold: 12_000 + Double(i) * 500,
                destiny: 60, enemies: [], alive: true
            )
            n.id = "n\(i)"; n.name = "列国\(i)"; n.color = "#a83226"; n.line = "#6e1c14"
            return n
        }
        var nations1 = nations0
        nations1[3] = GameState.Nation(
            id: "n3", name: "列国3", color: "#a83226", line: "#6e1c14",
            provinces: 11, cities: 4, population: 530_000,
            grain: 2500, troops: 41_500, gold: 14_250,
            destiny: 61, enemies: [5], alive: true
        )

        let armies0: [GameState.Army] = (0..<60).map { i in
            GameState.Army(
                id: "a\(i)", name: "第\(i)军", nation: i % nationCount, troops: 10_000,
                unit: "Infantry", status: "idle", travel: "arrived",
                province: i, supplies: 90, morale: 85,
                x: Float(100 + i * 10), y: Float(200 + (i % 7) * 20),
                manual: false, destination: nil, mission: nil
            )
        }
        var armies1 = armies0
        armies1.remove(at: 5) // 移除 a5
        armies1[10] = GameState.Army(
            id: armies1[10].id, name: armies1[10].name, nation: armies1[10].nation, troops: 9_650,
            unit: "Infantry", status: "fighting", travel: "moving",
            province: 12, supplies: 82, morale: 79,
            x: 245.5, y: 268.25, manual: true, destination: 13, mission: nil,
            encircled: true
        )
        armies1.append(GameState.Army(
            id: "a_new_99", name: "新募精锐", nation: 3, troops: 12_000,
            unit: "Cavalry", status: "idle", travel: "arrived",
            province: 12, supplies: 100, morale: 92,
            x: 310.0, y: 215.0, manual: false, destination: nil, mission: nil
        ))

        let prev = GameState(
            day: 100,
            date: .init(year: 1936, month: 4, day: 10),
            owners: owners0,
            labels: nil,
            nations: nations0,
            armies: armies0,
            fleets: [],
            wars: [],
            sieges: [],
            events: [],
            worldTension: 22
        )
        let curr = GameState(
            day: 101,
            date: .init(year: 1936, month: 4, day: 11),
            owners: owners1,
            labels: nil,
            nations: nations1,
            armies: armies1,
            fleets: [],
            wars: [],
            sieges: [],
            events: [.init(day: 101, text: "列国3 攻克要隘", kind: "capture", province: 12)],
            worldTension: 25
        )

        guard let delta = BinaryStateWire.encodeLGB4Delta(previous: prev, current: curr) else {
            return XCTFail("LGB4 差分编码失败")
        }
        XCTAssertTrue(BinaryStateWire.isLGB4Delta(delta), "差分帧必须携带 LGB4 魔数头")

        guard let restored = BinaryStateWire.decodeLGB4Delta(base: prev, delta: delta) else {
            return XCTFail("LGB4 差分还原失败")
        }
        XCTAssertEqual(restored.day, curr.day)
        XCTAssertEqual(restored.date, curr.date)
        XCTAssertEqual(restored.owners, curr.owners)
        XCTAssertEqual(restored.nations, curr.nations)
        XCTAssertEqual(restored.armies, curr.armies)
        XCTAssertEqual(restored.events, curr.events)
        XCTAssertEqual(restored.worldTension, curr.worldTension)

        let fullJSON = try JSONEncoder().encode(curr)
        let fullLGB3 = BinaryStateWire.encode(curr)
        XCTAssertLessThan(delta.count, fullJSON.count / 4, "LGB4 差分帧体积应远小于完整 JSON 帧（节省 ≥75% 带宽）")
        XCTAssertLessThan(delta.count, fullLGB3.count, "小幅变动帧 LGB4 差分包体积应小于完整 LGB3 帧")
    }

    // MARK: - 38.2.0 Protocol Alignment

    func testEngineProtocolVersionV382() {
        XCTAssertGreaterThanOrEqual(EngineProtocolVersion.protocolRevision, 39)
        XCTAssertGreaterThanOrEqual(EngineProtocolVersion.serverEngineBuild, 254)
        XCTAssertTrue(EngineProtocolVersion.serverVersionTag.hasPrefix("lieguoji-server/v38."))
    }
}
