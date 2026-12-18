import Foundation
import LieguojiCore

/// Build alongside App/ProvinceExchangeReport.swift with LieguojiCore.
@main enum ProvinceExchange800Probe {
    static func main() throws {
        let fixture = """
        {"day":40,"date":{"year":1,"month":2,"day":10},"owners":[0,1],
         "nations":[
             {"id":"D","provinces":1,"cities":1,"population":8,"grain":6,"troops":1,"gold":1,"destiny":1,"enemies":[1,2],"alive":true},
             {"id":"A","provinces":1,"cities":1,"population":8,"grain":6,"troops":1,"gold":1,"destiny":1,"enemies":[0],"alive":true},
             {"id":"T","provinces":1,"cities":1,"population":8,"grain":6,"troops":1,"gold":1,"destiny":1,"enemies":[0],"alive":true}],
         "wars":[],"sieges":[{"province":0,"nation":0,"progress":0.68,"attacker":1}],"events":[],
         "contacts":[[0,1],[1,0],[0,3],[0,4]],
         "armies":[
            {"id":"d","name":"守军","commander":"韩信","banner":"ruler","nation":0,"troops":700,"full":5000,"unit":"army","status":"fighting","travel":"arrived","province":0,"supplies":100,"morale":90,"x":3,"y":4,"manual":false},
            {"id":"a","name":"先锋","commander":"  ","nation":1,"troops":900,"unit":"army","status":"fighting","travel":"arrived","province":0,"supplies":100,"morale":90,"x":3,"y":4,"manual":false},
            {"id":"b","name":"后队","nation":1,"troops":100,"unit":"army","status":"retreating","travel":"moving","province":0,"supplies":100,"morale":90,"x":3,"y":4,"manual":false},
            {"id":"e","name":"前队","nation":1,"troops":200,"unit":"army","status":"fighting","travel":"moving","province":1,"destination":0,"supplies":100,"morale":90,"x":3,"y":4,"manual":false},
            {"id":"t","name":"第三国","nation":2,"troops":400,"unit":"army","status":"fighting","travel":"arrived","province":0,"supplies":100,"morale":90,"x":3,"y":4,"manual":false}]}
        """
        var state = try JSONDecoder().decode(GameState.self, from: Data(fixture.utf8))
        func read() -> ProvinceBattleSnapshot { ProvinceBattleSnapshot(state: state, province: 0) }
        let snapshot = read()
        precondition(snapshot.borderContacts.count == 1 && snapshot.fronts.count == 2)
        let line = snapshot.fronts.first(where: \.isSiege)!
        precondition(line.contactCount == 1 && line.left.troops == 700 && line.right.troops == 900)
        precondition(line.right.incoming.count == 1 && line.right.withdrawing.count == 1)
        precondition(ProvinceExchangeReport.command(of: state.armies[0]) == "亲征主帅 韩信")
        precondition(ProvinceExchangeReport.command(of: state.armies[1]) == nil)
        func pair(_ a: String, _ nation: String, _ own: Int, _ other: Int) -> ProvinceExchangeReport.Pair {
            .init(first: a, second: "d", firstNation: nation, secondNation: "D", firstLoss: own, secondLoss: other)
        }
        let contact = pair("a", "A", 31, 18)
        let pairs = [contact, contact, pair("b", "A", 3, 7), pair("e", "A", 6, 2), pair("t", "T", 11, 12)]
        let report = ProvinceExchangeReport(start: 32, day: 40, pairs: pairs)
        let losses = report.losses(for: line, in: state)!
        precondition(losses.left == 18 && losses.right == 31 && losses.contacts == 1)
        precondition(losses.byArmy == ["d": 18, "a": 31])
        precondition(report.losses(for: snapshot.fronts.first { !$0.isSiege }!, in: state)?.left == 12)
        for day in [37, 41] {
            precondition(ProvinceExchangeReport(start: 32, day: day, pairs: pairs).losses(for: line, in: state) == nil)
        }
        precondition(ProvinceExchangeReport(start: 32, day: 40, pairs: [pair("a", "T", 3, 1)]).losses(for: line, in: state) == nil)
        state.owners[0] = 1
        state.armies.swapAt(0,1)
        let reversed = read().fronts.first { $0.left.nations.contains(1) && $0.right.nations.contains(0) }!
        precondition(report.losses(for: reversed, in: state)?.left == 31)
        state.armies = []
        precondition(read().fronts.isEmpty && read().borderContacts.isEmpty)
        print("PASS siege, commanders, two fronts, gate, withdrawals, duplicate, changed allegiance, reversed roles, stale and empty")
        if let path = CommandLine.arguments.dropFirst().first {
            try exerciseLedger(root: URL(fileURLWithPath: path, isDirectory: true))
        }
    }

    struct Reading: Decodable {
        let activeBattle: ProvinceExchangeReport?
    }

    private static func exerciseLedger(root: URL) throws {
        func read(_ file: String) throws -> Data { try Data(contentsOf: root.appendingPathComponent(file)) }
        try NativeEngine.loadCatalogs(traits: read("Resources/Catalog/traits.json"),
                                      nobleCultures: read("Resources/Catalog/noble-cultures.json"),
                                      cultures: read("Resources/World/cultures.json"))
        let engine = try NativeEngine(world: read("Core/Tests/LieguojiCoreTests/Golden/bridge-world.json"))
        engine.enableAppRules()
        for _ in 0..<90 {
            engine.advance(days: 1)
            let state = engine.gameState(includeLabels: false)
            let places = Set((state.contacts ?? []).flatMap { $0 }.compactMap {
                state.armies.indices.contains($0) ? state.armies[$0].province : nil
            })
            for province in places.sorted() {
                guard let data = engine.province(province),
                      let report = try JSONDecoder().decode(Reading.self, from: data).activeBattle else { continue }
                let snapshot = ProvinceBattleSnapshot(state: state, province: province)
                for front in snapshot.fronts {
                    guard let losses = report.losses(for: front, in: state), losses.left + losses.right > 0 else { continue }
                    precondition(losses.byArmy.values.reduce(0,+) == losses.left + losses.right)
                    precondition(report.day == state.day && report.start <= report.day)
                    let id = engine.run.world.provinces[province].id.asString
                    let book = engine.run.regimes.campaigns
                    let active = book.list[book.active[id].asInt]
                    precondition(active.province.asString == id && active.end.isNull)
                    for pair in report.pairs {
                        let entry = active.participants[pair.first].duels[pair.second]
                        precondition(entry.losses.asInt == pair.firstLoss && entry.inflicted.asInt == pair.secondLoss)
                    }
                    print("PASS live Golden day \(state.day), province \(province), troops \(front.left.troops)/\(front.right.troops), losses \(losses.left)/\(losses.right), pairs \(losses.contacts)")
                    active.pairedReports = JS(false)
                    let old = try JSONDecoder().decode(Reading.self, from: engine.province(province)!)
                    precondition(old.activeBattle == nil)
                    active.pairedReports = JS(true)
                    active.gateArea = JS("gate/test")
                    let border = try JSONDecoder().decode(Reading.self, from: engine.province(province)!)
                    precondition(border.activeBattle == nil)
                    active.delete("gateArea")
                    active.end = JS(state.day)
                    let closed = try JSONDecoder().decode(Reading.self, from: engine.province(province)!)
                    precondition(closed.activeBattle == nil)
                    print("PASS old, border and closed ledgers are excluded")
                    return
                }
            }
        }
        preconditionFailure("No verified exchange in 90 days")
    }
}
