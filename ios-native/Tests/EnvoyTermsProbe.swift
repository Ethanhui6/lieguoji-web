import Foundation

// swiftc -parse-as-library App/EnvoyTerms.swift Tests/EnvoyTermsProbe.swift -o /tmp/envoy
@main
struct EnvoyTermsProbe {
    static func main() {
        let world = UUID()
        func terms(_ kind: String, _ gold: Double = 200) -> EnvoyTerms {
            EnvoyTerms(world: world, epoch: 4, source: 0, target: 1, kind: kind, years: 5, gold: gold)
        }
        func facts(_ balance: Double = 200, war: Bool = false, ally: Bool = false,
                   subject: Bool = false, owns: Bool = false) -> EnvoyTerms.Relations {
            .init(treasury: balance, atWar: war, allied: ally, subject: subject,
                  ownsTarget: owns, remainingMonths: 103)
        }
        let peace = facts(), war = facts(war: true)
        for kind in ["trade", "defense", "pact", "access", "marriage"] {
            let t = terms(kind)
            precondition(t.unavailable(war) != nil && t.unavailable(peace) == nil)
            precondition(t.conditions(peace).contains("103") && t.duration == (kind == "marriage" ? 10 : 5))
        }
        precondition(terms("marriage").conditions(facts(149)).contains("免收"))
        precondition(terms("marriage").conditions(facts(150)).contains("拨礼金"))
        precondition(terms("marriage").projectedTreasury(facts(149)) == 149)
        precondition(terms("marriage").projectedTreasury(facts(150)) == 0)
        precondition(terms("marriage").projectedTreasury(war) == nil)
        precondition(terms("covert").projectedTreasury(facts(200)) == 80)
        precondition(terms("gift").projectedTreasury(facts(48505.88)) == 48305.88)
        precondition(terms("gift").projectedTreasury(facts(199)) == nil)
        precondition(terms("gift").projectedTreasury(facts(.infinity)) == nil)
        precondition(terms("peace").projectedTreasury(war) == nil)
        for invalid in [Double.nan, .infinity, -1, 0, 200.01] {
            precondition(terms("gift", invalid).unavailable(peace) != nil)
        }
        precondition(terms("gift").unavailable(peace) == nil)
        precondition(terms("gift", 500).dangerous)
        var covert = terms("covert")
        precondition(covert.unavailable(facts(119)) != nil && covert.unavailable(facts(120)) == nil)
        covert.covert = "sowDiscord"
        precondition(covert.unavailable(facts(79)) != nil && covert.unavailable(facts(80)) == nil)
        let threat = terms("ultimatum")
        for relation in [war, facts(subject: true), facts(owns: true)] {
            precondition(threat.unavailable(relation) != nil)
        }
        precondition(threat.unavailable(peace) == nil && threat.dangerous)
        precondition(terms("peace").unavailable(war) == nil && terms("peace").unavailable(peace) != nil)
        precondition(terms("peace").effect.contains("不割地、不赔款"))
        precondition(terms("alliance").unavailable(facts(ally: true)) != nil)
        precondition(terms("unknown").unavailable(peace) != nil)
        print("Envoy terms passed: 5 treaties, renewal, 2 covert costs, marriage, gifts, ultimatum, alliance and peace")
    }
}
