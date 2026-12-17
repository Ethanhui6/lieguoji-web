import Foundation
import XCTest
@testable import LieguojiCore

final class PeaceSummary762Tests: XCTestCase {
    private func withWar(units: Bool, regimes: Bool = true, check: (JS, JS, JS) throws -> Void) throws {
        let previous = UnitKinds.enabled
        defer { UnitKinds.enabled = previous }
        UnitKinds.enabled = units
        let directory = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let sample = try JS.parse(Data(contentsOf: directory.appendingPathComponent("Golden/settle.json"))).samples[0]
        let run = sample.input
        run.regimes = .object()
        run.regimes.enabled = JS(regimes)
        run.regimes.month = JS(0)
        run.regimes.nations = .object()
        let campaign = try XCTUnwrap(run.nativeWars.campaigns.asArray.first { $0.id.asInt == sample.war.asInt })
        let relation = try XCTUnwrap(Wars.relation(run, campaign.attacker.asString, campaign.defender.asString))
        try check(run, campaign, relation)
    }

    private func truce(_ run: JS, _ campaign: JS) throws -> JS {
        let nations = run.world.nations.asArray
        let attacker = try XCTUnwrap(nations.firstIndex { $0.id.asString == campaign.attacker.asString })
        let defender = try XCTUnwrap(nations.firstIndex { $0.id.asString == campaign.defender.asString })
        let data = try XCTUnwrap(NativeEngine(run: run).diplomacyInfo(attacker))
        return try XCTUnwrap(JS.parse(data).truces.asArray.first { $0.nation.asInt == defender })
    }

    func testPaidReparationsReachChronicleAndTruce() throws {
        try withWar(units: true) { run, campaign, relation in
            campaign.goals[0].type = JS(6)
            let treasury = run.finance.nations[campaign.attacker.asString]
            let before = treasury.gold.asNumber
            XCTAssertTrue(PeaceBridge.settle(run, campaign, reason: 0))
            let paid = Int((treasury.gold.asNumber - before).rounded())
            XCTAssertGreaterThan(paid, 0)
            let reason = try XCTUnwrap(run.chronicle.entries.asArray.last?.reason.optionalString)
            XCTAssertTrue(reason.contains("赔款 \(paid) 两"))
            XCTAssertTrue(reason.contains("停战 180 天"))
            XCTAssertFalse(reason.contains("按原作和约规则执行"))
            XCTAssertFalse(reason.contains("原作战分"))
            XCTAssertEqual(relation.lastPeaceSummary.optionalString, "赔款 \(paid) 两")
            XCTAssertEqual(try truce(run, campaign).summary.optionalString, relation.lastPeaceSummary.optionalString)
        }
    }

    func testCessionIncludesOccupiedAndTransferredProvinces() throws {
        try withWar(units: true) { run, campaign, relation in
            let goal = campaign.goals[0]
            goal.type = JS(1)
            let scope = goal.scope.provinceIds.asArray
            let places = try scope.map { number in
                let id = run.nativeWars.provinceIds[number.asInt - 1].asString
                return try XCTUnwrap(run.world.provinces.asArray.first { $0.id.asString == id })
            }
            places[0].controller = campaign.attacker.clone()
            XCTAssertTrue(PeaceBridge.settle(run, campaign, reason: 0))
            XCTAssertEqual(campaign.settlement.transfers.length, 2)
            XCTAssertEqual(campaign.settlement.confirmedOwnership.length, 1)
            XCTAssertEqual(relation.lastPeaceSummary.optionalString, "割地 3 州")
            let reason = try XCTUnwrap(run.chronicle.entries.asArray.last?.reason.optionalString)
            XCTAssertTrue(reason.hasPrefix("昭明帝国在战局中胜出，瓦迪盖迪姆王国割让\(places[1].name.asString)、\(places[2].name.asString)等 3 州"), reason)
        }
    }

    func testInterventionAndLegacySave() throws {
        try withWar(units: true) { run, campaign, relation in
            XCTAssertTrue(PeaceBridge.settle(run, campaign, reason: 11))
            XCTAssertEqual(relation.lastPeaceSummary.optionalString, "白和休兵")
            XCTAssertTrue(run.chronicle.entries.asArray.last?.reason.asString.contains("玩家干预停战") == true)
            relation.delete("lastPeaceSummary")
            let reloaded = try JS.parse(run.jsonData())
            let legacy = try truce(reloaded, campaign)
            XCTAssertEqual(legacy.days.asInt, 180)
            XCTAssertFalse(legacy.has("summary"))
        }
    }

    func testBothAppFlagsAreRequired() throws {
        for (units, regimes) in [(false, true), (true, false)] {
            try withWar(units: units, regimes: regimes) { run, campaign, relation in
                XCTAssertTrue(PeaceBridge.settle(run, campaign, reason: 0))
                XCTAssertFalse(relation.has("lastPeaceSummary"))
                XCTAssertTrue(run.chronicle.entries.asArray.last?.reason.asString.hasPrefix("按原作和约规则执行：0项转地。") == true)
            }
        }
    }
}
