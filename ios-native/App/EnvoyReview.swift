import SwiftUI
import LieguojiCore
private struct EnvoyHeading: View {
    let source: String
    let target: String
    let sourceColor: Color
    let targetColor: Color
    let action: String

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .body) private var swatchWidth: CGFloat = 3

    private var effectiveSwatchWidth: CGFloat {
        min(max(swatchWidth, 3), 5)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                rule(1)
                Text("外交照会")
                    .font(Theme.section)
                    .foregroundStyle(Theme.ink2)
                    .lineLimit(nil)
                    .fixedSize(horizontal: false, vertical: true)
                rule(0.5)
            }
            if dynamicTypeSize.isAccessibilitySize {
                stackedParties
            } else {
                ViewThatFits(in: .horizontal) {
                    inlineParties
                    stackedParties
                }
            }
            rule(1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("外交照会，发起国\(source)，\(action)，对方\(target)")
    }

    private var inlineParties: some View {
        HStack(alignment: .center, spacing: 10) {
            party("发起国", source, sourceColor, .leading, singleLine: true)
            HStack(spacing: 6) {
                rule(0.5).frame(minWidth: 12, idealWidth: 12, maxWidth: .infinity)
                Text(action)
                    .font(Theme.label)
                    .foregroundStyle(Theme.tealInk)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: true)
                rule(0.5).frame(minWidth: 12, idealWidth: 12, maxWidth: .infinity)
            }
            .layoutPriority(-1)
            party("对方", target, targetColor, .trailing, singleLine: true)
        }
        .frame(maxWidth: .infinity)
    }

    private var stackedParties: some View {
        VStack(alignment: .leading, spacing: 8) {
            party("发起国", source, sourceColor, .leading, singleLine: false)
            HStack(alignment: .center, spacing: 6) {
                rule(0.5).frame(width: 14)
                Text(action)
                    .font(Theme.label)
                    .foregroundStyle(Theme.tealInk)
                    .lineLimit(nil)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .layoutPriority(1)
                rule(0.5).frame(maxWidth: .infinity)
            }
            party("对方", target, targetColor, .leading, singleLine: false)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func party(
        _ role: String,
        _ name: String,
        _ color: Color,
        _ align: HorizontalAlignment,
        singleLine: Bool
    ) -> some View {
        let isTrailing = align == .trailing
        return VStack(alignment: align, spacing: 2) {
            Text(role)
                .font(Theme.caption)
                .foregroundStyle(Theme.ink2)
                .lineLimit(singleLine ? 1 : nil)
                .multilineTextAlignment(isTrailing ? .trailing : .leading)
                .fixedSize(horizontal: singleLine, vertical: true)
            Text(name)
                .font(Theme.serif(17))
                .foregroundStyle(Theme.ink)
                .lineLimit(singleLine ? 1 : nil)
                .multilineTextAlignment(isTrailing ? .trailing : .leading)
                .fixedSize(horizontal: singleLine, vertical: true)
                .padding(isTrailing ? .trailing : .leading, effectiveSwatchWidth + 6)
                .overlay(alignment: isTrailing ? .trailing : .leading) {
                    swatch(color)
                        .padding(.vertical, 2)
                }
        }
        .frame(maxWidth: singleLine ? nil : .infinity, alignment: isTrailing ? .trailing : .leading)
    }

    private func swatch(_ color: Color) -> some View {
        Rectangle()
            .fill(color)
            .frame(width: effectiveSwatchWidth)
            .overlay(Rectangle().strokeBorder(Theme.hairline, lineWidth: 0.5))
    }

    private func rule(_ height: CGFloat) -> some View {
        Rectangle()
            .fill(Theme.hairline)
            .frame(height: height)
    }
}

extension EnvoyTerms {
    func matches(_ state: GameState) -> Bool {
        state.nations.indices.contains(source) && state.nations.indices.contains(target) && source != target
            && state.nations[source].id == sourceID && state.nations[target].id == targetID
            && state.nations[source].alive && state.nations[target].alive
    }

    func relations(treasury: Double, atWar: Bool, info: DiplomacyOverview?) -> Relations {
        Relations(treasury: treasury, atWar: atWar, allied: info?.allies.contains(target) == true,
                  subject: info?.overlord != nil, ownsTarget: info?.vassals.contains(target) == true,
                  remainingMonths: info?.pacts.first { $0.nation == target && $0.kind == kind }?.months ?? 0)
    }
}

struct EnvoyClauses: View {
    let terms: EnvoyTerms
    let facts: EnvoyTerms.Relations

    private func balanceLine(_ label: String, _ amount: Double) -> some View {
        let value = amount.formatted() + " 金"
        return ViewThatFits(in: .horizontal) {
            Text("\(label) · \(value)").fixedSize()
            Text("\(label)\n\(value)").fixedSize(horizontal: false, vertical: true)
        }
        .lineLimit(nil).monospacedDigit().foregroundStyle(Theme.tealInk)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label)，\(value)")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if ["gift", "marriage", "covert"].contains(terms.kind) {
                balanceLine("发起国国库", facts.treasury).font(Theme.caption)
            }
            Text(terms.conditions(facts)).font(Theme.body).foregroundStyle(Theme.ink)
                .lineLimit(nil).fixedSize(horizontal: false, vertical: true)
            if let balance = terms.projectedTreasury(facts) {
                balanceLine("预计余款", balance).font(Theme.label)
            }
            Text(terms.effect).font(Theme.label).foregroundStyle(terms.dangerous ? Theme.seal : Theme.ink2)
            if let reason = terms.unavailable(facts) {
                Text(reason).font(Theme.label).foregroundStyle(Theme.seal)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct EnvoyReview: View {
    @ObservedObject var model: GameModel
    let terms: EnvoyTerms
    @Binding var selected: EnvoyTerms?
    let say: (String) -> Void
    @State private var sending = false
    @State private var info: DiplomacyOverview?
    @State private var failed = false
    @State private var attempt = 0
    @State private var error: String?

    private var current: Bool {
        selected?.id == terms.id && model.worldID == terms.world && model.worldEpoch == terms.epoch
    }

    private func facts(in state: GameState) -> EnvoyTerms.Relations? {
        let a = terms.source, b = terms.target
        guard current, terms.matches(state) else { return nil }
        let war = state.wars.contains { WarParticipants($0, nationCount: state.nations.count).opposed(a, b) }
        return terms.relations(treasury: state.nations[a].gold, atWar: war, info: info)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let state = model.state, let map = model.map, let details = facts(in: state) {
                    EnvoyHeading(source: MilitaryOverview.resolvedNationName(terms.source, state: state, map: map) ?? "发起国",
                                 target: MilitaryOverview.resolvedNationName(terms.target, state: state, map: map) ?? "对方",
                                 sourceColor: MilitaryOverview.resolvedNationColor(terms.source, state: state, map: map),
                                 targetColor: MilitaryOverview.resolvedNationColor(terms.target, state: state, map: map),
                                 action: terms.title)
                    if let info {
                        if let opinion = info.opinions?.first(where: { $0.nation == terms.target }) {
                            Text("当前邦交 · \(opinion.stance) \(opinion.score)")
                                .font(Theme.caption).foregroundStyle(Theme.ink2)
                        }
                        EnvoyClauses(terms: terms, facts: details)
                            .onAppear { if ShotTour.on { ShotTour.visibleEnvoy = terms.id } }
                            .onDisappear {
                                if ShotTour.on && ShotTour.visibleEnvoy == terms.id { ShotTour.visibleEnvoy = nil }
                            }
                        if let error { Text(error).font(Theme.label).foregroundStyle(Theme.seal) }
                        SealButton(title: "确认" + terms.title, busy: sending,
                                   disabled: terms.unavailable(details) != nil, destructive: terms.dangerous) {
                            send()
                        }
                    } else {
                        PanelPending(failed: failed) { attempt &+= 1 }
                    }
                } else {
                    Text("所选国家已变化，请重新核对。").font(Theme.body).foregroundStyle(Theme.seal)
                }
                Button { selected = nil } label: {
                    Text("撤回草稿").font(Theme.label).foregroundStyle(Theme.ink)
                        .frame(maxWidth: .infinity, minHeight: GiltTokens.Space.minTouch).contentShape(Rectangle())
                }.buttonStyle(PressStyle()).disabled(sending)
            }
            .padding(.horizontal, Theme.Layout.pageInset).padding(.vertical, 24)
        }
        .interactiveDismissDisabled(sending)
        .task(id: attempt) {
            failed = false
            guard current else { return }
            let report = await model.diplomacyInfo(terms.source)
            guard !Task.isCancelled, current else { return }
            info = report
            failed = report == nil
        }
    }

    private func send() {
        guard !sending, current, info != nil else { return }
        sending = true
        error = nil
        Task { @MainActor in
            defer { sending = false }
            guard let state = model.state, let live = facts(in: state), terms.unavailable(live) == nil else { return }
            let a = terms.source, b = terms.target
            let reply: (ok: Bool, reason: String, state: Data?)
            switch terms.kind {
            case "peace": reply = await model.native.politics(declare: false, a, b)
            case "alliance": reply = await model.native.alliance(a, with: b)
            case "gift": reply = await model.native.gift(a, to: b, gold: terms.gold)
            case "ultimatum":
                reply = await model.native.edit("sendUltimatum", ["from": a, "to": b, "demand": terms.demand])
            case "covert":
                reply = await model.native.edit("covertAction", ["from": a, "target": b, "kind": terms.covert])
            default: reply = await model.native.treaty(a, b, years: terms.duration, kind: terms.kind)
            }
            // Apply the acknowledged state even if the player has already closed this page.
            guard model.worldID == terms.world, model.worldEpoch == terms.epoch else { return }
            let refusal = await model.finish(reply)
            guard current else { return }
            if let refusal {
                error = refusal
                GameFeel.shared.notify(.error)
            } else {
                selected = nil
                say(reply.reason.isEmpty ? terms.title + "已送达" : reply.reason)
                GameFeel.shared.notify(.success)
            }
        }
    }
}
