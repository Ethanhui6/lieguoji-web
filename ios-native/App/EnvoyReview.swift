import SwiftUI
import LieguojiCore
private struct EnvoyHeading: View {
    let source: String
    let target: String
    let sourceColor: Color
    let targetColor: Color
    let action: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                rule(1)
                Text("外交照会")
                    .font(Theme.section)
                    .foregroundStyle(Theme.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                rule(0.5)
            }
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 10) {
                    party("发起国", source, sourceColor, .leading, singleLine: true)
                    HStack(spacing: 6) {
                        rule(0.5).frame(minWidth: 12, maxWidth: .infinity)
                        Text(action).font(Theme.label).foregroundStyle(Theme.tealInk)
                            .fixedSize(horizontal: true, vertical: false)
                        rule(0.5).frame(minWidth: 12, maxWidth: .infinity)
                    }
                    party("对方", target, targetColor, .trailing, singleLine: true)
                }
                VStack(alignment: .leading, spacing: 8) {
                    party("发起国", source, sourceColor, .leading, singleLine: false)
                    HStack(spacing: 6) {
                        rule(0.5).frame(width: 14)
                        Text(action).font(Theme.label).foregroundStyle(Theme.tealInk)
                            .fixedSize(horizontal: false, vertical: true).layoutPriority(1)
                        rule(0.5).frame(maxWidth: .infinity)
                    }
                    party("对方", target, targetColor, .leading, singleLine: false)
                }
            }
            rule(1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("外交照会，发起国\(source)，\(action)，对方\(target)")
    }

    private func party(_ role: String, _ name: String, _ color: Color, _ align: HorizontalAlignment, singleLine: Bool) -> some View {
        VStack(alignment: align, spacing: 2) {
            Text(role).font(Theme.caption).foregroundStyle(Theme.ink2)
                .fixedSize(horizontal: singleLine, vertical: true)
            HStack(alignment: .center, spacing: 6) {
                if align == .leading { swatch(color) }
                Text(name).font(Theme.serif(17)).foregroundStyle(Theme.ink)
                    .multilineTextAlignment(align == .trailing ? .trailing : .leading)
                    .fixedSize(horizontal: singleLine, vertical: true)
                if align == .trailing { swatch(color) }
            }
        }
    }

    private func swatch(_ color: Color) -> some View {
        Rectangle().fill(color).frame(width: 3, height: 14)
            .overlay(Rectangle().strokeBorder(Theme.hairline, lineWidth: 0.5))
            .accessibilityHidden(true)
    }

    private func rule(_ height: CGFloat) -> some View {
        Rectangle().fill(Theme.hairline).frame(height: height).accessibilityHidden(true)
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

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if ["gift", "marriage", "covert"].contains(terms.kind) {
                Text("发起国国库 · \(facts.treasury.formatted()) 金")
                    .font(Theme.caption).foregroundStyle(Theme.tealInk).monospacedDigit()
            }
            Text(terms.conditions(facts)).font(Theme.body).foregroundStyle(Theme.ink)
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
