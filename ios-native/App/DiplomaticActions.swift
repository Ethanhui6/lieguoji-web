import SwiftUI

/// 全功能深度外交遣使台：覆盖通商、共防、互不侵犯、联姻宣称、军事通行、岁币、同盟、赠金、最后通牒与谍报资敌。
struct DiplomaticActions: View {
    @ObservedObject var model: GameModel
    let source: Int
    let target: Int
    let info: DiplomacyOverview?
    let atWar: Bool
    let busy: Bool
    let review: (EnvoyTerms) -> Void
    @State private var action = "trade"
    @State private var years = 10
    @State private var gold = "200"
    @State private var demand = "tribute"
    @State private var covertKind = "fundRebels"
    private static let friendlyActions: [(id: String, title: String, glyph: InkGlyph)] = [
        ("trade", "通商", .goods),
        ("defense", "共防", .fortress),
        ("pact", "互不侵犯", .peace),
        ("marriage", "联姻", .marriage),
        ("access", "通行", .march),
        ("alliance", "同盟", .alliance),
        ("gift", "赠金", .economy),
    ]
    private static let hostileActions: [(id: String, title: String, glyph: InkGlyph)] = [
        ("ultimatum", "最后通牒", .fire),
        ("covert", "谍报资敌", .eye),
    ]

    private func actionChip(_ item: (id: String, title: String, glyph: InkGlyph), hostile: Bool = false) -> some View {
        let on = action == item.id
        let tint = hostile ? Theme.seal : Theme.jade
        return Button {
            GameFeel.shared.tap()
            withAnimation(Motion.tap) { action = item.id }
        } label: {
            HStack(spacing: 4) {
                InkIcon(glyph: item.glyph, size: 13, weight: on ? 1.9 : 1.65, accent: (on ? Theme.onSemanticFill : tint).opacity(0.26))
                Text(item.title).font(Theme.label).lineLimit(1).minimumScaleFactor(0.75)
            }
            .foregroundStyle(on ? Theme.onSemanticFill : (hostile ? Theme.seal : Theme.ink))
            .frame(maxWidth: .infinity).frame(minHeight: GiltTokens.Space.minTouch)
            .background(on ? (hostile ? Theme.seal : Theme.jade) : Theme.paper.opacity(0.72), in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous).strokeBorder(on ? Color.clear : (hostile ? Theme.seal.opacity(0.28) : Theme.ink.opacity(0.14)), lineWidth: 0.85))
        }
        .buttonStyle(PressStyle())
    }

    var body: some View {
        Group2 {
            VStack(alignment: .leading, spacing: 12) {
                Text("邦交盟好").font(Theme.caption).foregroundStyle(Theme.ink2)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 7)], spacing: 7) {
                    ForEach(Self.friendlyActions, id: \.id) { item in actionChip(item) }
                }
                Text("强硬博弈").font(Theme.caption).foregroundStyle(Theme.seal)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 7), GridItem(.flexible(), spacing: 7)], spacing: 7) {
                    ForEach(Self.hostileActions, id: \.id) { item in actionChip(item, hostile: true) }
                }
                Divider2()
                if ["pact", "trade", "defense", "access"].contains(action) {
                    ChipPicker(items: [(5, "五年"), (10, "十年"), (20, "二十年")], selection: $years)
                } else if action == "gift" {
                    HStack(spacing: 10) {
                        Text("赠金").font(Theme.body).foregroundStyle(Theme.ink2)
                        TextField("", text: $gold, prompt: Text("200").foregroundColor(Theme.ink2.opacity(0.6)))
                            .keyboardType(.decimalPad).multilineTextAlignment(.trailing).paperField()
                        Text("金").font(Theme.body).foregroundStyle(Theme.ink2)
                    }
                } else if action == "ultimatum" {
                    ChipPicker(items: [("tribute", "索要十年岁币"), ("province", "割让边境一州"), ("vassal", "迫其称臣附庸")], selection: $demand)
                } else if action == "covert" {
                    ChipPicker(items: [("fundRebels", "资助敌国叛军"), ("sowDiscord", "离间朝堂世家")], selection: $covertKind)
                }
                if let state = model.state, state.nations.indices.contains(source), state.nations.indices.contains(target) {
                    let terms = EnvoyTerms(world: model.worldID, epoch: model.worldEpoch, source: source, target: target,
                                       kind: action, sourceID: state.nations[source].id, targetID: state.nations[target].id,
                                       years: years, gold: Double(gold) ?? 0, demand: demand, covert: covertKind)
                    let facts = terms.relations(treasury: state.nations[source].gold, atWar: atWar, info: info)
                    EnvoyClauses(terms: terms, facts: facts)
                    SealButton(title: "核对国书", disabled: busy || terms.unavailable(facts) != nil) {
                        review(terms)
                    }
                }
            }
            .padding(14)
        }
    }
}
