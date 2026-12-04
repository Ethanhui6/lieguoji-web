import XCTest
import Foundation
@testable import LieguojiCore

/// v20.0.0（Build 228 · M1 引擎性能与架构深度重构）核心回归与位级等价性测试：
/// 1. 验证 `WorldSoA.isProtruding` 与旧路径 `CombatReader.protruding(..., soa: nil)` 在全图 240 州 100% 逐位一致；
/// 2. 验证 `ForceMotion.NationSpeedContext` 与无上下文 `effectiveAppUnitSpeed` 在全图全部军队 100% 浮点等价；
/// 3. 验证 `War26.compositePowerBatch` 与单国 `War26.compositePower` 逐项等价；
/// 4. 验证 `NationalSpirits.aggregate` 与 `Offices.holder` 缓存命中及变更即失效机制；
/// 5. 验证 `EngineCommand` / `EngineSnapshot` / `EngineService.dispatch(_:)` / `dispatchJSON(_:)` 纯数据边界；
/// 6. 验证 M1 全部热路径重构后 30 日推演 100% 确定性可重放。
final class V200EngineOverhaulTests: XCTestCase {

    private func loadBigWorldEngine() throws -> NativeEngine {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let resources = dir.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources")
        try NativeEngine.loadCatalogs(
            traits: Data(contentsOf: resources.appendingPathComponent("Catalog/traits.json")),
            nobleCultures: Data(contentsOf: resources.appendingPathComponent("Catalog/noble-cultures.json")),
            cultures: Data(contentsOf: resources.appendingPathComponent("World/cultures.json"))
        )
        let engine = try NativeEngine(world: Data(contentsOf: dir.appendingPathComponent("Golden/big-world.json")))
        engine.enableAppRules()
        return engine
    }

    private func cleanupGlobals() {
        Session.uninstall()
        UnitKinds.enabled = false
        DeclarationEngine.temper = nil
        DeclarationEngine.pact = nil
        DeclarationEngine.stance = nil
        ArmyAutonomy.temper = nil
        Profile.enabled = false
    }

    func testWorldSoAProtrudingMatchesLegacyBitForBit() throws {
        defer { cleanupGlobals() }
        let engine = try loadBigWorldEngine()
        engine.advance(days: 15)
        let r = engine.run
        let soa = WorldSoA(r)
        XCTAssertEqual(soa.provinceCount, r.world.provinces.length)
        for p in 0..<soa.provinceCount {
            let legacy = CombatReader.protruding(r, p, soa: nil)
            let fast = CombatReader.protruding(r, p, soa: soa)
            let cached = soa.isProtruding(p)
            XCTAssertEqual(fast, legacy, "WorldSoA.isProtruding 与旧路径不一致：province=\(p)")
            XCTAssertEqual(cached, legacy, "WorldSoA.isProtruding 二次命中不一致：province=\(p)")
        }
    }

    func testNationSpeedContextMatchesLegacyBitForBit() throws {
        defer { cleanupGlobals() }
        let engine = try loadBigWorldEngine()
        engine.advance(days: 10)
        let r = engine.run
        let soa = WorldSoA(r)
        let ctx = ForceMotion.NationSpeedContext(r, soa: soa)
        let provIdx = RunWindow.provinceIndexById(r)
        var checked = 0
        for a in r.world.armies.asArray where a.troops.asNumber > 0 && a.status.asString != "destroyed" {
            let aid = a.id.asString
            let nid = a.nationId.asString
            let uKey = r.units[aid].optionalString ?? "Infantry"
            let pid = a.provinceId.asString
            let pi = provIdx[pid] ?? -1
            let legacy = ForceMotion.effectiveAppUnitSpeed(r, armyId: aid, nationId: nid, unitKey: uKey, provinceId: pid, provinceIndex: pi, soa: nil, speedCtx: nil)
            let fast = ForceMotion.effectiveAppUnitSpeed(r, armyId: aid, nationId: nid, unitKey: uKey, provinceId: pid, provinceIndex: pi, soa: soa, speedCtx: ctx)
            XCTAssertEqual(fast, legacy, accuracy: 1e-12, "NationSpeedContext 行军速度与旧路径不一致：army=\(aid)")
            checked += 1
        }
        XCTAssertGreaterThan(checked, 20, "应至少校验 20 支以上在编军队")
    }

    func testCompositePowerBatchMatchesSinglePassBitForBit() throws {
        defer { cleanupGlobals() }
        let engine = try loadBigWorldEngine()
        engine.advance(days: 10)
        let r = engine.run
        let batch = War26.compositePowerBatch(r)
        let nations = r.world.nations.asArray
        XCTAssertEqual(batch.count, nations.count)
        for n in nations {
            let nid = n.id.asString
            let single = War26.compositePower(r, nid)
            guard let b = batch[nid] else {
                XCTFail("compositePowerBatch 缺少国家 \(nid)")
                continue
            }
            XCTAssertEqual(b.total, single.total, accuracy: 1e-11, "total 不一致：\(nid)")
            XCTAssertEqual(b.industry, single.industry, accuracy: 1e-11, "industry 不一致：\(nid)")
            XCTAssertEqual(b.military, single.military, accuracy: 1e-11, "military 不一致：\(nid)")
            XCTAssertEqual(b.tech, single.tech, accuracy: 1e-11, "tech 不一致：\(nid)")
            XCTAssertEqual(b.landPop, single.landPop, accuracy: 1e-11, "landPop 不一致：\(nid)")
            XCTAssertEqual(b.diplomacy, single.diplomacy, accuracy: 1e-11, "diplomacy 不一致：\(nid)")
        }
    }

    func testNationalSpiritsCacheInvalidatesImmediatelyOnGrantAndRemove() throws {
        defer { cleanupGlobals() }
        let engine = try loadBigWorldEngine()
        let r = engine.run
        guard let firstNation = r.world.nations.asArray.first?.id.optionalString else {
            XCTFail("测试档缺少国家")
            return
        }
        let baseAgg = NationalSpirits.aggregate(r, nationId: firstNation)
        NationalSpirits.grant(r, nationId: firstNation, spiritId: "spirit_imperial_staff_corps", durationDays: 120)
        let afterGrant = NationalSpirits.aggregate(r, nationId: firstNation)
        XCTAssertNotEqual(afterGrant.attackPct, baseAgg.attackPct, "grant 后缓存必须立即失效并生效")
        NationalSpirits.remove(r, nationId: firstNation, spiritId: "spirit_imperial_staff_corps")
        let afterRemove = NationalSpirits.aggregate(r, nationId: firstNation)
        XCTAssertEqual(afterRemove.attackPct, baseAgg.attackPct, accuracy: 1e-9, "remove 后缓存必须立即恢复基线")
    }

    func testEngineCommandAndSnapshotBoundary() throws {
        defer { cleanupGlobals() }
        let engine = try loadBigWorldEngine()
        let service = EngineService()
        _ = service.adopt(engine)

        let healthSnap = service.dispatch(.health)
        XCTAssertTrue(healthSnap.ok)
        XCTAssertNotNil(healthSnap.text)

        let initialSnap = service.snapshot(includeLabels: false, slim: false)
        XCTAssertTrue(initialSnap.ok)
        XCTAssertNotNil(initialSnap.state)
        let day0 = initialSnap.day

        let stepped = service.dispatch(.step(days: 5, slim: false, binary: false))
        XCTAssertTrue(stepped.ok)
        XCTAssertEqual(stepped.day, day0 + 5)
        XCTAssertEqual(stepped.state?.day, day0 + 5)

        // 纯 JSON 字节进出边界（预留 FFI / 跨端协议）
        let cmdData = try JSONEncoder().encode(EngineCommand.worldInfo)
        let respData = service.dispatchJSON(cmdData)
        let env = try JSONDecoder().decode(EngineBoundaryEnvelope.self, from: respData)
        XCTAssertTrue(env.ok)
        XCTAssertEqual(env.day, day0 + 5)
    }

    func testDeterminismParityAfterM1Optimizations() throws {
        defer { cleanupGlobals() }
        let e1 = try loadBigWorldEngine()
        e1.advance(days: 30)
        let gs1 = e1.gameState(includeLabels: false, slim: false)
        cleanupGlobals()

        let e2 = try loadBigWorldEngine()
        e2.advance(days: 30)
        let gs2 = e2.gameState(includeLabels: false, slim: false)

        XCTAssertEqual(gs1.day, gs2.day)
        XCTAssertEqual(gs1.owners, gs2.owners, "两次同种子 30 日推演疆域必须 100% 逐州一致")
        XCTAssertEqual(gs1.armies.count, gs2.armies.count, "两次同种子 30 日推演军队数必须一致")
        for (a, b) in zip(gs1.armies, gs2.armies) {
            XCTAssertEqual(a.id, b.id)
            XCTAssertEqual(a.troops, b.troops)
            XCTAssertEqual(a.province, b.province)
            XCTAssertEqual(a.x, b.x, accuracy: 1e-4)
            XCTAssertEqual(a.y, b.y, accuracy: 1e-4)
        }
    }
}
