import SwiftUI
import LieguojiCore

/// 行军栏随当前军令更新。宽屏沿横轴读，长地名或大字改为上下对照。
struct ArmyRouteLine: View {
    let origin: String
    let destination: String?
    let timing: String

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 10) {
                place("所在", origin, color: Theme.ink).fixedSize()
                if let destination {
                    direction
                    place("本段目标", destination, color: Theme.tealInk).fixedSize()
                }
                Spacer(minLength: 4)
                duration.fixedSize()
            }
            VStack(alignment: .leading, spacing: 7) {
                place("所在", origin, color: Theme.ink)
                if let destination { place("本段目标", destination, color: Theme.tealInk) }
                duration
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var direction: some View {
        HStack(spacing: 0) {
            Rectangle().fill(Theme.tealInk).frame(width: 5, height: 5)
            Rectangle().fill(Theme.hairline).frame(minWidth: 18, maxWidth: 58).frame(height: 1)
            PhosphorIcon(glyph: .chevronRight, size: 12, weight: .light).foregroundStyle(Theme.tealInk)
        }
        .accessibilityHidden(true)
    }

    private func place(_ title: String, _ name: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(Theme.caption).foregroundStyle(Theme.ink2)
            Text(name).font(Theme.serif(18)).foregroundStyle(color)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var duration: some View {
        Text(timing).font(Theme.label).foregroundStyle(Theme.ink)
            .monospacedDigit().fixedSize(horizontal: false, vertical: true)
    }
}

struct ArmyDispatchHeader: View {
    let model: GameModel
    let army: GameState.Army
    let report: ArmyDispatch
    let day: Int
    let settled: Bool
    let paused: Bool
    let stateRevision: UInt64

    private struct Request: Equatable {
        let scope: ArmyRecordScope
        let revision: UInt64
        let frame: UInt64
        let day: Int
    }
    @State private var received: (request: Request, note: String)?

    var body: some View {
        let scope = ArmyRecordScope(model, army.id)
        let canRead = settled && scope.active && army.travel == "moving" && army.routeNote == nil
            && army.status != "fighting" && !report.atSea && !report.blocked && army.province >= 0
            && (report.destination != nil || report.localMove)
        let request = canRead ? Request(scope: scope, revision: model.nativeRevision, frame: stateRevision, day: day) : nil
        let itinerary = estimate(for: request)
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(report.task).font(Theme.serif(16))
                    .foregroundStyle(report.blocked || army.status == "fighting" ? Theme.seal : Theme.tealInk)
                Text(report.command).font(Theme.caption).foregroundStyle(Theme.ink2)
                Spacer(minLength: 0)
                if let route = itinerary.route {
                    Text(route).font(Theme.caption).foregroundStyle(Theme.ink2)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            ArmyRouteLine(origin: report.origin, destination: report.destination, timing: itinerary.text)
                .accessibilityIdentifier("army.marchRoute")
            if report.blocked {
                Text(report.reading.note ?? "当前路线受阻，可另选目标或先止步。")
                    .font(Theme.caption).foregroundStyle(Theme.seal)
                    .accessibilityIdentifier("army.blockedReason")
            }
            if report.atSea {
                Text(seaDetail).font(Theme.caption)
                    .foregroundStyle(army.seaSupplyCut == true ? Theme.seal : Theme.ink2)
                    .accessibilityIdentifier("army.seaStatus")
            }
        }
        .padding(.vertical, 10)
        .overlay(alignment: .top) { Divider2() }
        .overlay(alignment: .bottom) { Divider2() }
        .task(id: request) {
            guard let request, received?.request != request else { return }
            guard let note = await model.native.selectedMarchNote(for: army, day: request.day,
                                                                   revision: request.revision),
                  !Task.isCancelled, request.scope == ArmyRecordScope(model, army.id),
                  model.stateRevision == request.frame, model.nativeRevision == request.revision else { return }
            received = (request, note)
        }
    }

    private func estimate(for request: Request?) -> ArmyItinerary {
        var row = army
        if let request, let received, received.request == request { row.routeNote = received.note }
        return report.itinerary(row, paused: paused)
    }

    private var seaDetail: String {
        var parts: [String] = []
        if let name = report.carrier?.name, !name.isEmpty { parts.append("承运舰队  \(name)") }
        if report.needsLanding { parts.append("靠岸后可调兵") }
        if army.seaSupplyCut == true { parts.append("海上补给受阻") }
        return parts.isEmpty ? "随军航行，抵岸后更新位置" : parts.joined(separator: " · ")
    }
}

/// 实员和满编并列。旧存档没有编制上限时只报实员。
struct ArmyStrengthLine: View {
    let army: GameState.Army
    let modern: Bool

    var body: some View {
        let total = army.full.flatMap { $0 >= army.troops && $0 > 0 ? $0 : nil }
        let strength = total.map { "\(army.troops) / \($0)" } ?? "\(army.troops)"
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(strength).font(Theme.serif(20)).foregroundStyle(Theme.ink).fixedSize()
                Text(total == nil ? "人" : "实员 / 满编").font(Theme.caption).foregroundStyle(Theme.ink2).fixedSize()
                Spacer(minLength: 0)
                conditions.fixedSize()
            }
            VStack(alignment: .leading, spacing: 6) {
                Text((total == nil ? "实员  " : "实员 / 满编  ") + strength)
                    .font(Theme.serif(18)).foregroundStyle(Theme.ink)
                conditions
            }
        }
        .monospacedDigit()
        .accessibilityIdentifier("army.strength")
    }

    private var conditions: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            level("士气", army.morale, warning: army.morale < 30)
            level(modern ? "补给" : "粮草", army.supplies, warning: army.supplies <= 10)
        }
    }

    private func level(_ label: String, _ value: Int, warning: Bool) -> some View {
        Text("\(label) \(min(100, max(0, value)))")
            .font(Theme.label).foregroundStyle(warning ? Theme.seal : Theme.ink2)
    }
}

struct ArmyOrderButton: View {
    let title: String
    let glyph: InkGlyph
    let primary: Bool
    let disabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                InkIcon(glyph: glyph, size: 16, weight: 1.75).accessibilityHidden(true)
                Text(title).font(Theme.section)
            }
            .foregroundStyle(disabled ? Theme.ink2 : primary ? Theme.amberInk : Theme.ink)
            .padding(.horizontal, 12)
            .frame(minWidth: 86, maxWidth: .infinity, minHeight: GiltTokens.Space.minTouch)
            .background(disabled ? Theme.wash : primary ? Theme.amber : Theme.paperLight,
                        in: Capsule(style: .continuous))
            .overlay {
                if !primary || disabled {
                    Capsule(style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1)
                }
            }
            .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(.giltStandard)
        .disabled(disabled)
    }
}
