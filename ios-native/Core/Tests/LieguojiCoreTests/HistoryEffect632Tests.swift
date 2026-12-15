import Foundation
import XCTest
@testable import LieguojiCore

final class HistoryEffect632Tests: XCTestCase {
    private func start(_ id: String, _ control: String = "historical") throws -> NativeEngine {
        let sc = try XCTUnwrap(HistoricalScenarios.scenario(id: id))
        let inputs = try NativeCreationTests.inputs()
        HistoricalBasemaps.loadAtlasDirectory(NativeCreationTests.resources.appendingPathComponent("HistoricalAtlas"))
        var opt = NativeCreation.Options(seed: "history-\(id)", template: "continents", count: sc.nations.count,
            cityCount: sc.provinceCount, relations: "historical", naming: "historical-names", cultures: [])
        opt.historicalScenario = sc
        opt.historicalRoute = "historical"
        opt.eventControl = control
        let made = try NativeCreation.generate(opt, inputs: inputs, worldId: id, runId: "new-\(id)")
        let game = try NativeEngine(world: Data(made.json.utf8))
        game.enableAppRules()
        return game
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

    func testAllCampaignModifiersDecodeAndOldPendingChoiceAppliesOnce() throws {
        var short = 0, long = 0
        for event in HistoricalEvents.allEvents {
            for choice in event.choices {
                for clause in choice.effectCode.split(separator: "|").map(String.init) where clause.hasPrefix("buff:") {
                    let parts = HistoricalEvents.effectParts(clause)
                    XCTAssertEqual(parts.count, 8, "\(event.id) \(clause)")
                    if clause.split(separator: ":").count == 6 { short += 1 } else { long += 1 }
                }
            }
        }
        XCTAssertGreaterThanOrEqual(short, 24)
        XCTAssertGreaterThan(long, 100)
        print("Campaign effects · compact \(short) · full \(long)")
        let code = "buff:prc:120:20:14:旧档加成"
        let badges = HistoricalEvents.effectModifierBadges(effectCode: code)
        XCTAssertTrue(badges.contains { $0.text == "旧档加成(120日) 攻+20%·防+14%" })
        XCTAssertTrue(HistoricalEvents.effectModifierBadges(effectCode: "buff:prc:20:NaN:14:错误").isEmpty)
        let engine = try start("korean_1950", "decide")
        let r = engine.run
        let nid = try XCTUnwrap(HistoricalEvents.nationId(r,specId:"prc"))
        XCTAssertEqual(HistoricalEvents.pendingModal(r)?.id, "v39_kr_05_pva_cross_yalu")
        r.regimes["historyRevision"] = .null
        r.regimes.pendingEvent.choices[0].effectCode = JS(code)
        let restored = try NativeEngine(world: engine.save())
        restored.enableAppRules()
        let w = restored.run
        let id = "v39_kr_05_pva_cross_yalu"
        XCTAssertTrue(HistoricalEvents.resolveChoice(w,eventId:id,choiceIndex:0).ok)
        XCTAssertTrue(HistoricalEvents.resolveChoice(w,eventId:id,choiceIndex:0).ok)
        let buffs = w.regimes.campaignBuffs[nid].asArray.filter { $0.label.optionalString == "旧档加成" }
        XCTAssertEqual(buffs.count, 1)
        let buff = try XCTUnwrap(buffs.first)
        XCTAssertEqual(buff.attackPct.asInt,20)
        XCTAssertEqual(buff.defensePct.asInt,14)
        XCTAssertEqual(buff.speedMult.asNumber,1)
        XCTAssertEqual(buff.navalPct.asInt,0)
        XCTAssertEqual(buff.untilDay.asInt,w.world.day.asInt + 120)
        XCTAssertTrue(w.regimes["historyChoices"][id].isNull)
        w.world.day = JS(buff.untilDay.asInt + 1)
        XCTAssertFalse(MilitaryDoctrines.activeCampaignBuff(w,nationId:nid)?.label.contains("旧档加成") == true)
    }

    func testStayingNorthAcrossSaveDoesNotForceCampaign() throws {
        let engine = try start("korean_1950","decide")
        let r = engine.run
        let id = "v39_kr_05_pva_cross_yalu"
        XCTAssertEqual(HistoricalEvents.pendingModal(r)?.id, id)
        XCTAssertTrue(HistoricalEvents.resolveChoice(r,eventId:id,choiceIndex:1).ok)
        let resumed = try NativeEngine(world: engine.save())
        resumed.enableAppRules()
        let w = resumed.run
        XCTAssertEqual(w.regimes["historyChoices"][id]["index"].safeOptionalInt,1)
        XCTAssertTrue(HistoricalEvents.setEventControl(w,mode:"historical").ok)
        resumed.advance(days: 41)
        XCTAssertEqual(w.life.currentDate.month.asInt,11)
        XCTAssertEqual(w.life.currentDate.day.asInt,29)
        let china = try XCTUnwrap(HistoricalEvents.nationId(w,specId:"prc"))
        let america = try XCTUnwrap(HistoricalEvents.nationId(w,specId:"usa_un"))
        XCTAssertNotEqual(Wars.relation(w,china,america)?.status.optionalString,"war")
        for event in ["v39_kr_06_unsan_chongchon","v39_kr_07_chosin_reservoir","v39_kr_08_mig_alley_ussr"] {
            XCTAssertTrue(w.regimes.firedEvents[event].isNull,event)
            XCTAssertNotNil(HistoricalEvents.branchBlock(w,try XCTUnwrap(HistoricalEvents.eventById[event])))
        }
    }
}
