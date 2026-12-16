import Foundation
import LieguojiCore

@main enum MarchLineProbe {
    static func main() {
        func line(_ dest: String?, _ note: String?, retreat: Bool = false,
                  moving: Bool = true, battling: Bool = false, atSea: Bool = false, title: String = "军令") -> String? {
            MarchLine.text(moving: moving, fighting: battling, atSea: atSea, retreating: retreat,
                           destination: dest, estimate: note, headline: title)
        }
        for mask in 0..<16 {
            let retreat = mask & 1 == 1
            let summary = MarchRouteReading.Summary(days: 12, sea: mask & 2 != 0, mountain: mask & 4 != 0,
                                                    rough: mask & 8 != 0, landing: false)
            let estimate = summary.text(retreating: retreat)
            let to = (retreat ? "撤往" : "前往") + "海津城"
            precondition(line("  海津城\n", estimate, retreat: retreat) == to + " · " + estimate)
            precondition(line("海津城", estimate, retreat: !retreat) == (!retreat ? "撤往" : "前往") + "海津城")
            precondition(line(nil, estimate, retreat: retreat) == estimate)
            precondition(line("海津城", estimate, retreat: retreat, title: estimate) == to)
            precondition(line("海津城", estimate, retreat: retreat, title: to) == estimate)
            precondition(line("海津城", estimate, retreat: retreat, title: to + " · " + estimate) == nil)
        }
        for text in ["前方受阻", "陆路行军，约 0 日抵达", "陆路行军，约 -1 日抵达", "陆路行军，约 ٢ 日抵达",
                     "陆路行军，约 2 日抵达旧目标", "陆路行军，途经旧目标，约 2 日抵达", "渡海行军，约 2.0 日抵达"] {
            precondition(line("汉堡", text) == "前往汉堡", "bad note \(text)")
        }
        precondition(line(" \n", nil) == nil)
        precondition(line("汉堡", nil, moving: false) == nil)
        precondition(line("汉堡", nil, battling: true) == nil)
        precondition(line("汉堡", nil, atSea: true) == nil)
        precondition(line("海\n津城", nil)?.contains("\n") == false)
        precondition((line(String(repeating: "長", count: 1_000), nil)?.count ?? 999) < 80)
        print("PASS 16 engine march estimates, retreat direction, unknown destinations, spam and interruptions")
    }
}
