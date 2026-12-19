import SwiftUI
import LieguojiCore

/// Each country resolves its own brief only on first expansion. Closing the
/// atlas cancels delivery, and a changed scenario or catalogue gets a new row.
struct ScenarioNationEntry: View {
    let scenarioID: String
    let index: Int
    let nation: HistoricalNationSpec
    let rosters: [HistoricalNationRoster]
    let detail: ScenarioNationPreviewDirectory.Row
    let focused: Bool
    let toggleFocus: (() -> Void)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var expanded = false
    @State private var preview: ScenarioNationPreview?

    private func capitalLine(_ label: String, _ name: String) -> some View {
        ViewThatFits(in: .horizontal) {
            Text("\(label) \(name)").fixedSize()
            Text("\(label)\n\(name)").fixedSize(horizontal: false, vertical: true)
        }
        .lineLimit(nil)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                GameFeel.shared.tap()
                let opening = !expanded
                withAnimation(reduceMotion ? nil : (opening ? Motion.categoryOpen : Motion.categoryClose)) {
                    expanded = opening
                }
            } label: {
                HStack(alignment: .top, spacing: 8) {
                    Circle()
                        .fill(Names.color(nation.color))
                        .frame(width: 10, height: 10)
                        .overlay(Circle().stroke(Theme.ink.opacity(0.24), lineWidth: 0.6))
                        .padding(.top, 5).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(detail.sharesNationName ? "\(nation.name) · 第 \(index + 1) 国" : nation.name)
                                .font(Theme.serif(14.5)).foregroundStyle(Theme.ink)
                                .lineLimit(nil).fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            InkIcon(glyph: .chevronDown, size: 14, weight: 1.65)
                                .foregroundStyle(Theme.tealInk)
                                .rotationEffect(.degrees(expanded ? 180 : 0))
                                .accessibilityHidden(true)
                        }
                        if focused {
                            Text("开局聚焦").font(Theme.caption).foregroundStyle(Theme.tealInk)
                        }
                        capitalLine("剧本都城", nation.capitalName)
                            .font(Theme.label).foregroundStyle(Theme.tealInk)
                        if let printed = detail.atlasCapital {
                            capitalLine("图集标注", printed).font(Theme.caption).foregroundStyle(Theme.ink2)
                        }
                        if detail.sharesCapitalName {
                            Text("本剧本有同名都城，按所属国家聚焦。")
                                .font(Theme.caption).foregroundStyle(Theme.ink2)
                        }
                        if let leader = ScenarioOpeningLeader(nation: nation, index: index, rosters: rosters) {
                            Text("\(leader.title) \(leader.name) · 武\(leader.military) 政\(leader.administrative)")
                                .font(Theme.caption).foregroundStyle(Theme.ink2)
                                .monospacedDigit()
                            if let secondary = leader.secondary {
                                Text(secondary).font(Theme.caption).foregroundStyle(Theme.ink2)
                            }
                        } else {
                            Text("名册有重复条目")
                                .font(Theme.caption).foregroundStyle(Theme.ink2)
                        }
                        Text(detail.polity).font(Theme.caption).foregroundStyle(Theme.ink2)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.leading)
                }
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, minHeight: GiltTokens.Space.minTouch, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.giltRow)
            .accessibilityValue(expanded ? "已展开" : "已收起")
            .accessibilityHint("查看此国的名臣、继任人选和相关事件")
            .accessibilityIdentifier("scenario.nation.\(scenarioID).\(nation.id)")

            if expanded {
                VStack(alignment: .leading, spacing: 9) {
                    if !detail.territory.isEmpty {
                        section("剧本要地", [detail.territory.joined(separator: " · ")])
                    }
                    if let toggleFocus {
                        Button(action: toggleFocus) {
                            Text(focused ? "恢复全局视野" : "开局聚焦\(nation.name)")
                                .font(Theme.label).foregroundStyle(Theme.tealInk)
                                .multilineTextAlignment(.leading).lineLimit(nil).fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, minHeight: GiltTokens.Space.minTouch, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.giltRow)
                        .accessibilityIdentifier("scenario.focus.\(scenarioID).\(nation.id)")
                    }
                    if let preview {
                        if preview.isEmpty {
                            Text("剧本暂无更多人物或直接相关的事件。")
                                .font(Theme.caption).foregroundStyle(Theme.ink2)
                        } else {
                            section("名臣", preview.people)
                            section("继任人选", preview.successors)
                            section("相关事件", preview.events)
                            Text("以上为剧本资料。人物登场、继任和事件走向会随局势改变。")
                                .font(Theme.caption).foregroundStyle(Theme.ink2)
                        }
                    } else {
                        Text("正在读取人物与史事…")
                            .font(Theme.caption).foregroundStyle(Theme.ink2)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.wash, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous))
                .task {
                    guard preview == nil else { return }
                    let id = scenarioID, slot = index, spec = nation.id, rows = rosters
                    let task = Task.detached(priority: .userInitiated) {
                        ScenarioNationPreview(scenarioID: id, nationIndex: slot, nationID: spec,
                                              rosters: rows,
                                              catalog: HistoricalEvents.allEvents)
                    }
                    let value = await task.value
                    if !Task.isCancelled { preview = value }
                }
            }
        }
    }

    @ViewBuilder
    private func section(_ title: String, _ rows: [String]) -> some View {
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(Theme.label).foregroundStyle(Theme.tealInk)
                    .accessibilityAddTraits(.isHeader)
                ForEach(Array(rows.enumerated()), id: \.offset) { _, line in
                    Text(line).font(Theme.caption).foregroundStyle(Theme.ink)
                }
            }
        }
    }
}
