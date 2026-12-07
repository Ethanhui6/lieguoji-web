import XCTest
import Foundation
@testable import LieguojiCore

/// v38.6.2（第四战役 Part 2）FMS 热门 MOD 精华与工坊闭环验收测试：
/// 1. 上帝天命工具箱（一键宣战/和谈/结盟/割地/吞并/扶傀儡/赐兵赐资/天灾大冰期/海平面升降/陨石坑地形雕刻）；
/// 2. `.lgjmod`（`LGCP` v1）文化与命名规则包 SHA-256 防篡改往返 + 「百家姓氏大乱斗」一键套用；
/// 3. 《列国编年史》Markdown & 纯文本长卷导出完整性；
/// 4. 「史官导演镜」单国跟随、首都围城高优评分与滞回防抖；
/// 5. 手绘/PNG 转标准舆图孤立噪点清理与海岸平滑滤波。
final class V3862FMSModPart2Tests: XCTestCase {

    private func makeSandboxRun() -> JS {
        let r = JS.object()
        r.clock = JS.object(); r.clock.tick = JS(1200)
        r.life = JS.object(); r.life.gameTime = JS(100)
        r.life.currentDate = JS.object(); r.life.currentDate.year = JS(1936); r.life.currentDate.month = JS(5); r.life.currentDate.day = JS(12)

        let world = JS.object()
        world.day = JS(30)
        world.nextEventId = JS(1)
        world.events = .array()

        let n0 = JS.object(); n0.id = JS("n0"); n0.name = JS("甲国"); n0.polity = JS("Republic")
        let n1 = JS.object(); n1.id = JS("n1"); n1.name = JS("乙国"); n1.polity = JS("Empire")
        let n2 = JS.object(); n2.id = JS("n2"); n2.name = JS("丙国"); n2.polity = JS("Monarchy")
        world.nations = .array([n0, n1, n2])

        let p0 = JS.object(); p0.id = JS("p0"); p0.name = JS("西京"); p0.controller = JS("n0"); p0.legalOwner = JS("n0")
        p0.center = JS.object(); p0.center.x = JS(100); p0.center.y = JS(80); p0.neighbors = .array([JS("p1")])
        let p1 = JS.object(); p1.id = JS("p1"); p1.name = JS("中关"); p1.controller = JS("n1"); p1.legalOwner = JS("n1")
        p1.center = JS.object(); p1.center.x = JS(200); p1.center.y = JS(120); p1.neighbors = .array([JS("p0"), JS("p2")])
        let p2 = JS.object(); p2.id = JS("p2"); p2.name = JS("南港"); p2.controller = JS("n2"); p2.legalOwner = JS("n2")
        p2.center = JS.object(); p2.center.x = JS(320); p2.center.y = JS(300); p2.neighbors = .array([JS("p1")])
        world.provinces = .array([p0, p1, p2])

        let c0 = JS.object(); c0.id = JS("c0"); c0.name = JS("西京城"); c0.nationId = JS("n0"); c0.provinceId = JS("p0"); c0.isCapital = JS(true)
        let c1 = JS.object(); c1.id = JS("c1"); c1.name = JS("中关城"); c1.nationId = JS("n1"); c1.provinceId = JS("p1"); c1.isCapital = JS(true)
        world.cities = .array([c0, c1])

        let sc = JS.object()
        sc.relations = .array()
        let sp0 = JS.object(); sp0.provinceId = JS("p0"); sp0.population = JS(120_000); sp0.grain = JS(200_000)
        let sp1 = JS.object(); sp1.provinceId = JS("p1"); sp1.population = JS(90_000); sp1.grain = JS(150_000)
        let sp2 = JS.object(); sp2.provinceId = JS("p2"); sp2.population = JS(70_000); sp2.grain = JS(100_000)
        sc.provinces = .array([sp0, sp1, sp2])
        world.statecraft = sc

        let a0 = JS.object(); a0.id = JS("a0"); a0.name = JS("甲第一军"); a0.nationId = JS("n0"); a0.provinceId = JS("p0"); a0.troops = JS(15_000); a0.morale = JS(80); a0.supplies = JS(80); a0.status = JS("idle")
        let a1 = JS.object(); a1.id = JS("a1"); a1.name = JS("乙第一军"); a1.nationId = JS("n1"); a1.provinceId = JS("p1"); a1.troops = JS(10_000); a1.morale = JS(75); a1.supplies = JS(75); a1.status = JS("idle")
        world.armies = .array([a0, a1])
        r.world = world

        let fin = JS.object(); fin.nations = JS.object()
        for nid in ["n0", "n1", "n2"] {
            let fn = JS.object(); fn.gold = JS(500.0); fin.nations[nid] = fn
        }
        r.finance = fin
        let dest = JS.object(); dest.nations = JS.object()
        for nid in ["n0", "n1", "n2"] {
            let dn = JS.object(); dn.destiny = JS(70.0); dest.nations[nid] = dn
        }
        r.destiny = dest
        r.upperCombat = JS.object(); r.upperCombat.nations = JS.object()
        r.regimes = JS.object(); r.regimes.enabled = JS(true)
        r.portControl = JS.object(); r.portControl.revision = JS(0); r.portControl.ports = JS.object()
        r.alliances = JS.object(); r.alliances.version = JS(1); r.alliances.revision = JS(0); r.alliances.records = .array()
        r.vassals = JS.object(); r.vassals.version = JS(1); r.vassals.revision = JS(0); r.vassals.enabled = JS(true); r.vassals.records = .array()
        return r
    }

    func testGodPowersToolboxAndSeaLevelCraterTransforms() {
        let r = makeSandboxRun()

        // 1. 宣战 -> 占领 -> 停火割地
        XCTAssertTrue(GodPowersEngine.forceDeclareWar(r, attacker: "n0", defender: "n1").ok)
        XCTAssertEqual(r.world.statecraft.relations.asArray.first?.status.optionalString, "war")
        r.world.provinces[1].controller = JS("n0")
        let peace = GodPowersEngine.forcePeace(r, nationA: "n0", nationB: "n1", keepOccupied: true)
        XCTAssertTrue(peace.ok)
        XCTAssertEqual(peace.affectedProvinces, 1)
        XCTAssertEqual(r.world.provinces[1].legalOwner.optionalString, "n0")

        // 2. 会盟与册封傀儡
        XCTAssertTrue(GodPowersEngine.forceAlliance(r, nationA: "n0", nationB: "n2").ok)
        XCTAssertNotNil(Vassals.allianceOf(r, "n0"))
        XCTAssertTrue(GodPowersEngine.installPuppet(r, overlord: "n0", vassal: "n2", tributeRate: 0.2).ok)
        XCTAssertEqual(Vassals.overlord(r, "n2"), "n0")

        // 3. 赐资与赐兵
        XCTAssertTrue(GodPowersEngine.grantResources(r, nationId: "n0", gold: 1000, grainPerProvince: 5000, destinyDelta: 15).ok)
        XCTAssertEqual(r.finance.nations["n0"].gold.asNumber, 1500.0, accuracy: 1e-6)
        XCTAssertEqual(r.destiny.nations["n0"].destiny.asNumber, 85.0, accuracy: 1e-6)
        XCTAssertTrue(GodPowersEngine.grantTroops(r, nationId: "n0", amount: 5000, targetProvinceId: "p0").ok)
        XCTAssertEqual(r.world.armies[0].troops.asNumber, 20_000.0, accuracy: 1e-6)

        // 4. 陨石天灾与末日冰期
        let meteor = GodPowersEngine.triggerDisaster(r, kind: .meteor, centerProvinceId: "p0", radius: 0, months: 4)
        XCTAssertTrue(meteor.ok)
        XCTAssertEqual(meteor.affectedProvinces, 1)
        XCTAssertLessThan(r.world.statecraft.provinces[0].population.asNumber, 100_000.0)
        let ice = GodPowersEngine.triggerDisaster(r, kind: .iceAge, centerProvinceId: nil, months: 8)
        XCTAssertTrue(ice.ok)
        XCTAssertGreaterThanOrEqual(ice.affectedProvinces, 1)

        // 5. 整国吞并
        let annex = GodPowersEngine.annexNation(r, annexer: "n0", victim: "n2")
        XCTAssertTrue(annex.ok)
        XCTAssertEqual(r.world.provinces[2].controller.optionalString, "n0")

        // 6. 海平面升降与陨石坑地形雕刻
        let heights: [UInt8] = [10, 18, 22, 35, 60]
        let risen = GodPowersEngine.shiftSeaLevel(heights: heights, seaLevelDelta: 5)
        XCTAssertEqual(risen.previousLandCells, 3)
        XCTAssertEqual(risen.nextLandCells, 2)
        XCTAssertEqual(risen.submergedCells, 1)
        let lowered = GodPowersEngine.shiftSeaLevel(heights: heights, seaLevelDelta: -5)
        XCTAssertEqual(lowered.emergedCells, 1)
        XCTAssertEqual(lowered.nextLandCells, 4)

        let crater = GodPowersEngine.carveMeteorCrater(
            heights: [40, 40, 40],
            xs: [100, 145, 300],
            ys: [100, 100, 100],
            centerX: 100,
            centerY: 100,
            radius: 40
        )
        XCTAssertLessThan(crater[0], 30, "陨石撞击中心海拔应显著塌陷")
        XCTAssertGreaterThan(crater[1], 40, "撞击外缘应形成隆起山脊")
        XCTAssertEqual(crater[2], 40, "远离撞击点不受影响")
    }

    func testCultureModPackLGJModRoundTripTamperRejectionAndSurnameBrawl() throws {
        defer { ContentPackRuntime.resetModPacks() }
        let prev = UnitKinds.enabled
        defer { UnitKinds.enabled = prev }
        UnitKinds.enabled = true

        XCTAssertEqual(CultureModPack.builtInPresets.count, 3)
        let surnamePack = try XCTUnwrap(CultureModPack.builtInPresets.first { $0.packId == "builtin_surname_brawl" })
        XCTAssertEqual(surnamePack.surnames.count, 60)

        let encoded = try surnamePack.encodeLGJMod(compress: true)
        let decoded = try CultureModPack.decodeLGJMod(encoded)
        XCTAssertEqual(decoded, surnamePack)

        // 任意 1 bit 篡改必须被 SHA-256 校验拦截
        var tampered = encoded
        tampered[tampered.count / 2] ^= 0x01
        XCTAssertThrowsError(try CultureModPack.decodeLGJMod(tampered))

        // 统一 ContentPackRuntime 安装器支持 culture_pack
        let install = ContentPackRuntime.installModPack(encoded)
        XCTAssertTrue(install.ok)
        XCTAssertEqual(ContentPackRuntime.installedCulturePacks().count, 1)

        // 套用至世界并验证确定性
        let rA = makeSandboxRun()
        let rB = makeSandboxRun()
        let resA = CultureModPack.applyToWorld(rA, pack: surnamePack, seed: "brawl-2026")
        let resB = CultureModPack.applyToWorld(rB, pack: surnamePack, seed: "brawl-2026")
        XCTAssertEqual(resA.renamedNations, 3)
        XCTAssertEqual(resA.installedSpirits, 1)
        XCTAssertEqual(rA.world.nations[0].name.optionalString, rB.world.nations[0].name.optionalString)
        XCTAssertTrue(rA.world.nations[0].name.optionalString?.hasSuffix("氏") == true)
    }

    func testChronicleMarkdownExportDirectorCameraAndPNGDenoiser() {
        let r = makeSandboxRun()
        _ = GodPowersEngine.forceDeclareWar(r, attacker: "n0", defender: "n1")
        _ = DistrictTopology.upsert(r, district: DistrictTopology.District(id: "d0", name: "关中核心区", provinceIds: ["p0"]))

        let md = HistoricalChronicleAtlas.exportMarkdownChronicle(r, worldTitle: "测试山河")
        XCTAssertTrue(md.contains("# 测试山河 · 列国编年史"))
        XCTAssertTrue(md.contains("## 一、列国版图与国力榜"))
        XCTAssertTrue(md.contains("## 二、行省大区与战区编组"))
        XCTAssertTrue(md.contains("关中核心区"))
        XCTAssertTrue(md.contains("## 五、历代大事记"))
        let plain = HistoricalChronicleAtlas.exportPlainTextChronicle(r, worldTitle: "测试山河")
        XCTAssertFalse(plain.contains("**"))

        // 史官导演镜：首都围城优先聚焦 + 冷却期滞回防抖
        r.world.armies[0].status = JS("fighting")
        let sg = JS.object()
        sg.provinceId = JS("p1"); sg.controller = JS("n1"); sg.resistance = JS(20); sg.maximum = JS(100)
        r.occupation = JS.object(); r.occupation.sieges = .array([sg])

        let spot = DirectorCameraEngine.evaluateSpotlight(r, mode: .warSpotlight)
        XCTAssertNotNil(spot)
        XCTAssertEqual(spot?.provinceId, "p1", "高进度首都围城应优先被导演镜选中")

        // 冷却期内略微波动不乱跳
        let keep = DirectorCameraEngine.evaluateSpotlight(r, mode: .warSpotlight, previous: spot, minDwellDays: 14)
        XCTAssertEqual(keep?.provinceId, "p1")

        // 单国跟随模式锁定 n0 激战州
        let follow = DirectorCameraEngine.evaluateSpotlight(r, mode: .followNation, followedNationId: "n0")
        XCTAssertEqual(follow?.nationId, "n0")
        XCTAssertEqual(follow?.provinceId, "p0")

        // PNG 栅格孤立噪点清理（5×5 全为 1，中心 2 个像素为杂点 9 -> 清理为 1）
        var grid = [Int16](repeating: 1, count: 25)
        grid[12] = 9; grid[13] = 9
        let cleaned = MapChartImporter.denoiseSmallComponents(grid, width: 5, height: 5, minComponentPixels: 4)
        XCTAssertEqual(cleaned[12], 1)
        XCTAssertEqual(cleaned[13], 1)

        // 海岸平滑：孤立 1 像素陆点被 8 格海洋包围 -> 归海 (-1)
        var coast = [Int16](repeating: -1, count: 25)
        coast[12] = 3
        let smoothed = MapChartImporter.smoothCoastalMask(coast, width: 5, height: 5, passes: 1)
        XCTAssertEqual(smoothed[12], -1)
    }
}
