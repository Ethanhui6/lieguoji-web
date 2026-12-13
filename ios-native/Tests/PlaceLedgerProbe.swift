import Foundation
@testable import LieguojiCore

@main enum PlaceLedgerProbe {
    struct Row: Decodable { let day, province: Int; let text, kind, reason: String; let nations: [Int] }
    static func main() throws {
        let args = CommandLine.arguments
        let base = URL(fileURLWithPath:args[1])
        func read(_ path:String) throws -> Data { try Data(contentsOf:base.appendingPathComponent(path)) }
        try NativeEngine.loadCatalogs(traits:read("Catalog/traits.json"),nobleCultures:read("Catalog/noble-cultures.json"),
                                      cultures:read("World/cultures.json"))
        let file = try Data(contentsOf:URL(fileURLWithPath:args[2]))
        let engine = try NativeEngine(world:file,requirePlayableMap:true)
        engine.enableAppRules()
        let r = engine.run
        func rows(_ i:Int) throws -> [Row] {
            let bytes = engine.chronicle("place:\(i)")
            precondition(bytes.count <= 32768)
            return try JSONDecoder().decode([Row].self,from:bytes)
        }
        let original = r.chronicle.entries.json
        let places = r.world.provinces.asArray
        var hits = 0
        for (i,place) in places.enumerated() {
            let entries = try rows(i)
            let live = r.chronicle.entries.asArray.filter { $0.place.id.optionalString == place.id.optionalString }
            precondition(entries.count == min(64,live.count))
            for (a,b) in zip(entries,live.reversed()) {
                precondition(a.province == i && a.day == b.day.asInt && a.text == b.text.asString)
            }
            hits += entries.count
        }
        precondition(r.chronicle.entries.json == original)
        let bad = try rows(-1), absent = try rows(places.count)
        precondition(bad.isEmpty && absent.isEmpty)
        func append(_ n: Int, _ province: Int, _ len:Int) {
            let e = JS.object(), p = JS.object()
            p.id = places[province].id
            p.name = JS("同名")
            e.place = p
            e.text = JS(String(repeating:"城",count:len))
            e.kind = JS("occupation")
            e.day = JS(n)
            e.nationIds = .array([])
            r.chronicle.entries.push(e)
        }
        for day in 1...80 { append(day,0,4) }
        for day in 81...500 { append(day,1,5) }
        let city = try rows(0)
        precondition(city.count == 64 && city.first?.day == 80 && city.last?.day == 17)
        for day in 501...531 { append(day,1,1800) }
        let large = try rows(1)
        precondition(large.count < 7 && large.first?.day == 531)
        print("PASS place archive",places.count,"provinces",hits,"real rows, same name, unrelated late battles, UTF-8, byte and count limit")
    }
}
