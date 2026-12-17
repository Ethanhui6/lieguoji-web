import SwiftUI
import LieguojiCore

enum NewWorldWarRules {
    private static let key = "lieguoji.newWorldWarRules"

    static var values: [String: Int] {
        UserDefaults.standard.dictionary(forKey: key) as? [String: Int] ?? [:]
    }

    static func set(_ rule: String, to value: Int) {
        var next = values
        next[rule] = value == 100 ? nil : value
        UserDefaults.standard.set(next, forKey: key)
    }

    static func reset() { UserDefaults.standard.removeObject(forKey: key) }
}

struct WarRuleSettings: View {
    @Environment(\.drawerSettled) private var drawerSettled
    @State private var readGeneration = 0
    var model: GameModel? = nil
    @State private var rates: [String: Int]?
    @State private var writing = false
    @State private var issue: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(model == nil ? "新世界默认规则" : "本局全局规则")
            Text(model == nil ? "应用于之后新建的世界。" : "应用于本局所有国家，随存档保存。")
                .font(Theme.caption).foregroundStyle(Theme.ink2)
                .padding(.horizontal, Theme.Layout.pageInset)
            if let rates {
                // v17.8.0 一键战争规则预设（拟真硬核 / 爽快霸权 / 轻松观海 / 严格史实，#226）
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                    ForEach(MotionSmoothingV178.WarRulePreset.allCases) { preset in
                        Button {
                            GameFeel.shared.tap()
                            applyPreset(preset)
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(preset.title).font(Theme.serif(14.5)).foregroundStyle(Theme.ink)
                                Text(preset.summary).font(Theme.sans(11.2)).foregroundStyle(Theme.ink2).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 12).padding(.vertical, 9)
                            .background(Theme.paperLight, in: RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous).stroke(Theme.line, lineWidth: 0.75))
                        }
                        .buttonStyle(PressStyle())
                    }
                }
                .disabled(writing)
                .padding(.horizontal, Theme.Layout.pageInset)
                Group2 {
                    WarRateRows(values: rates, change: change)
                    if model == nil {
                        Divider2()
                        Button {
                            NewWorldWarRules.reset()
                            self.rates = [:]
                        } label: { MenuRow(symbol: "arrow.counterclockwise", title: "恢复新世界默认规则") }
                            .buttonStyle(.giltStandard)
                    }
                }
                .disabled(writing)
                .padding(.horizontal, Theme.Layout.pageInset)
                Text("100% 为常态。战争频率设为 0 后停止自动宣战，进行中的战争仍会继续。")
                    .font(Theme.caption).foregroundStyle(Theme.ink2)
                    .padding(.horizontal, Theme.Layout.pageInset)
            } else if issue == nil {
                InkBusy(text: "读取战争规则……").frame(maxWidth: .infinity)
            } else {
                Button("重新读取") { Task { await load() } }
                    .buttonStyle(.giltStandard)
                    .padding(.horizontal, Theme.Layout.pageInset)
            }
            if let issue {
                Text(issue).font(Theme.caption).foregroundStyle(Theme.seal)
                    .padding(.horizontal, Theme.Layout.pageInset)
            }
        }
        .task(id: model == nil || drawerSettled) {
            if model == nil || drawerSettled { await load() }
        }
    }

    private func load() async {
        guard !writing, !Task.isCancelled else { return }
        readGeneration &+= 1
        let request = readGeneration
        issue = nil
        if let model {
            let world = model.worldID, epoch = model.worldEpoch
            let current = await model.worldRules()
            guard !Task.isCancelled, request == readGeneration,
                  world == model.worldID, epoch == model.worldEpoch else { return }
            guard !current.isEmpty else { issue = "暂时无法读取当前世界的战争规则。"; return }
            rates = current
        } else {
            rates = NewWorldWarRules.values
        }
    }

    private func applyPreset(_ preset: MotionSmoothingV178.WarRulePreset) {
        guard !writing else { return }
        let warPct = Int((preset.warRate * 100.0).rounded())
        let dmgPct = Int((preset.damageRate * 100.0).rounded())
        if let model {
            writing = true
            readGeneration &+= 1
            issue = nil
            let world = model.worldID, epoch = model.worldEpoch
            Task {
                defer { writing = false }
                guard world == model.worldID, epoch == model.worldEpoch else { return }
                let warIssue = await model.setWorldRule("war", Double(warPct))
                guard world == model.worldID, epoch == model.worldEpoch else { return }
                if let warIssue { issue = warIssue; return }
                rates?["war"] = warPct
                let damageIssue = await model.setWorldRule("damage", Double(dmgPct))
                guard world == model.worldID, epoch == model.worldEpoch else { return }
                if let damageIssue { issue = damageIssue; return }
                rates?["damage"] = dmgPct
                await model.setHistoricalFreedom(preset.historicalFreedom)
            }
        } else {
            NewWorldWarRules.set("war", to: warPct)
            NewWorldWarRules.set("damage", to: dmgPct)
            rates?["war"] = warPct
            rates?["damage"] = dmgPct
        }
    }

    private func change(_ key: String, _ value: Int) {
        guard !writing else { return }
        if let model {
            writing = true
            readGeneration &+= 1
            let world = model.worldID, epoch = model.worldEpoch
            Task {
                defer { writing = false }
                guard world == model.worldID, epoch == model.worldEpoch else { return }
                let result = await model.setWorldRule(key, Double(value))
                guard world == model.worldID, epoch == model.worldEpoch else { return }
                issue = result
                if issue == nil { rates?[key] = value }
            }
        } else {
            NewWorldWarRules.set(key, to: value)
            rates?[key] = value
        }
    }
}

struct WarRateRows: View {
    let values: [String: Int]
    let change: (String, Int) -> Void

    private struct Rate: Identifiable {
        let id: String
        let title: String
    }
    private static let rates = [
        Rate(id: "war", title: "战争频率"), Rate(id: "damage", title: "战斗烈度"),
        Rate(id: "march", title: "行军速度"), Rate(id: "levy", title: "征兵规模"),
        Rate(id: "ships", title: "造舰速度"), Rate(id: "navyScale", title: "水师规模"),
        Rate(id: "seaTransport", title: "跨海运力"), Rate(id: "rebel", title: "叛乱频率"),
        Rate(id: "event", title: "事件频率"),
        Rate(id: "aiDifficulty", title: "AI 智谋难度"), Rate(id: "aiAggression", title: "AI 好战倾向")
    ]

    var body: some View {
        ForEach(Self.rates) { rate in
            let range = Regimes.ruleRanges[rate.id] ?? 0...400
            let lo = Int(range.lowerBound), hi = Int(range.upperBound)
            let value = values[rate.id] ?? 100
            HStack(spacing: 10) {
                Glyph.icon(rate.title, size: 15, fallback: .settings)
                Text(rate.title).font(Theme.body).foregroundStyle(Theme.ink)
                Spacer(minLength: 6)
                HStack(spacing: 0) {
                    Button { change(rate.id, max(lo, value - 25)) } label: {
                        InkIcon(glyph: .minus, size: 14, weight: 1.6)
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.giltSubtle).disabled(value <= lo)
                    .accessibilityLabel("降低" + rate.title)
                    EditorialValueText(value == 0 ? "关闭" : "\(value)%", size: 16,
                                       color: value == 100 ? Theme.ink : Theme.tealInk)
                        .frame(width: 50)
                        .contentTransition(.numericText(value: Double(value)))
                        .animation(GiltMotion.stepperRoll, value: value)
                    Button { change(rate.id, min(hi, value + 25)) } label: {
                        InkIcon(glyph: .plus, size: 14, weight: 1.6)
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.giltSubtle).disabled(value >= hi)
                    .accessibilityLabel("提高" + rate.title)
                }
                .foregroundStyle(Theme.tealInk)
                .background {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Theme.wash)
                        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.65))
                        .frame(height: 34)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 3)
            if rate.id != Self.rates.last?.id { Divider2() }
        }
    }
}
