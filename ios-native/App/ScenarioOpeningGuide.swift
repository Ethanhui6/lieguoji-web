import SwiftUI
import LieguojiCore

/// 与舆图并列阅读的开局情报。只显示剧本已写明的关系，事件候选留在各国名录。
struct ScenarioOpeningGuide: View {
    let scenario: HistoricalScenario
    let countries: ScenarioChronicle.Nations
    let focus: String?
    let choose: (String) -> Void

    var body: some View {
        let brief = HistoricalScenarios.briefing(for: scenario.id)
        VStack(alignment: .leading, spacing: 14) {
            if let brief {
                Text(brief.keyFocus)
                    .font(Theme.serif(17)).foregroundStyle(Theme.ink)
                    .accessibilityAddTraits(.isHeader)
                Text(brief.preface).font(Theme.body).foregroundStyle(Theme.ink2)
            }
            if !scenario.description.isEmpty, scenario.description != brief?.preface {
                if brief == nil {
                    Text(scenario.description).font(Theme.body).foregroundStyle(Theme.ink)
                } else {
                    FoldSection("史事背景", expanded: false, summary: "") {
                        Text(scenario.description).font(Theme.body).foregroundStyle(Theme.ink2)
                    }
                }
            }
            if !scenario.openingWars.isEmpty {
                heading("战事", count: scenario.openingWars.count, color: Theme.seal)
                ForEach(scenario.openingWars.indices, id: \.self) { index in
                    let war = scenario.openingWars[index]
                    entry("\(countries.name(war.attackerId))  对  \(countries.name(war.defenderId))",
                          detail: war.casusBelli, color: Theme.seal)
                }
            }
            if !scenario.openingAlliances.isEmpty {
                heading("同盟", count: scenario.openingAlliances.count, color: Theme.jade)
                ForEach(scenario.openingAlliances.indices, id: \.self) { index in
                    let alliance = scenario.openingAlliances[index]
                    entry(alliance.name, detail: alliance.memberIds.map(countries.name).joined(separator: " · "),
                          color: Theme.jade)
                }
            }
            if let ties = scenario.openingVassals, !ties.isEmpty {
                heading("宗主与附属", count: ties.count, color: Theme.tealInk)
                ForEach(ties.indices, id: \.self) { index in
                    let tie = ties[index]
                    entry(countries.name(tie.vassalId), detail: "宗主国  \(countries.name(tie.overlordId))",
                          color: Theme.tealInk)
                }
            }
            if scenario.isOfficial, let brief, !brief.recommended.isEmpty {
                Divider2()
                Text("推荐观察的国家").font(Theme.section).foregroundStyle(Theme.ink)
                    .accessibilityAddTraits(.isHeader)
                Text("选定后，开局镜头会落到这个国家，各国仍按原有规则推演。")
                    .font(Theme.caption).foregroundStyle(Theme.ink2)
                ForEach(brief.recommended) { recommendation in
                    let country = countries.nation(recommendation.id)
                    let selected = country != nil && recommendation.id == focus
                    Button {
                        if let country { choose(country.id) }
                    } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                Text(country?.name ?? recommendation.name)
                                    .font(Theme.serif(16)).foregroundStyle(Theme.ink)
                                Spacer(minLength: 2)
                                if country != nil {
                                    Text(selected ? "已聚焦" : "聚焦").font(Theme.label)
                                        .foregroundStyle(Theme.tealInk)
                                }
                            }
                            Text("\(recommendation.tag) · 难度 \(recommendation.difficulty)/5")
                                .font(Theme.label).foregroundStyle(Theme.tealInk)
                            Text(recommendation.tip).font(Theme.caption).foregroundStyle(Theme.ink2)
                        }
                        .multilineTextAlignment(.leading)
                        .padding(.vertical, 6).padding(.horizontal, 10)
                        .frame(maxWidth: .infinity, minHeight: GiltTokens.Space.minTouch, alignment: .leading)
                        .background { if selected { Theme.mark } }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.giltRow)
                    .disabled(country == nil)
                    .accessibilityValue(selected ? "已选为开局视角" : "")
                    .accessibilityHint(selected ? "恢复全局视野" : "选为开局视角")
                    .accessibilityIdentifier("scenario.recommended.\(scenario.id).\(recommendation.id)")
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func heading(_ title: String, count: Int, color: Color) -> some View {
        HStack {
            Text(title).font(Theme.section).foregroundStyle(color).accessibilityAddTraits(.isHeader)
            Text("\(count)").font(Theme.label).foregroundStyle(Theme.ink2).monospacedDigit()
            Rectangle().fill(Theme.hairline).frame(height: 1).accessibilityHidden(true)
        }
    }

    private func entry(_ title: String, detail: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(Theme.label).foregroundStyle(Theme.ink)
            if !detail.isEmpty { Text(detail).font(Theme.caption).foregroundStyle(Theme.ink2) }
        }
        .padding(.leading, 12)
        .overlay(alignment: .leading) { Rectangle().fill(color).frame(width: 2).accessibilityHidden(true) }
    }
}
