import SwiftUI
import LieguojiCore

/// 国家页顶部的五键快捷操控条：划疆、放兵、颁诏、疆土、看都城，让高频操控一触即达。
struct NationQuickBar: View {
    var decreeTitle: String = "颁诏"
    let onPaint: () -> Void
    let onPlaceArmy: () -> Void
    let onDecrees: () -> Void
    let onTerritory: () -> Void
    let onCapital: () -> Void
    var body: some View {
        HStack(spacing: 7) {
            quickButton(title: "划疆", glyph: .views, tint: Theme.ink, action: onPaint)
            quickButton(title: "放兵", glyph: .military, tint: Theme.tealInk, action: onPlaceArmy)
            quickButton(title: decreeTitle, glyph: .edict, tint: Theme.tealInk, action: onDecrees)
            quickButton(title: "疆土", glyph: .region, tint: Theme.jade, action: onTerritory)
            quickButton(title: "都城", glyph: .crown, tint: Theme.ink, action: onCapital)
        }
        .padding(.horizontal, Theme.Layout.pageInset)
    }
    private func quickButton(title: String, glyph: InkGlyph, tint: Color, action: @escaping () -> Void) -> some View {
        Button {
            GameFeel.shared.tap()
            action()
        } label: {
            VStack(spacing: 3) {
                InkIcon(glyph: glyph, size: 17, weight: 1.75, accent: tint.opacity(0.24))
                    .foregroundStyle(tint)
                Text(title).font(Theme.caption).foregroundStyle(Theme.ink).lineLimit(1)
            }
            .frame(maxWidth: .infinity).frame(height: 48)
            .background(Theme.paper2.opacity(0.86), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Theme.ink.opacity(0.16), lineWidth: 0.9))
        }
        .buttonStyle(PressStyle())
    }
}

/// 国家页「政令」标签：苹果级视觉层次重塑——顶部国策总效洞察卡 + 四大治国领域（互斥路线对照卡 + 专项国策拨钮）+ 双列御批诏令宫格。
struct NationDecreesTab: View {
    @ObservedObject var model: GameModel
    let nation: Int
    let info: NationInfo
    let onToast: (String) -> Void
    let onReload: () async -> Void
    let onEnthrone: () -> Void
    @State private var busy = false
    @State private var category: Category = .reforms
    @State private var reformDomain: ReformDomain = .all

    enum Category: String, CaseIterable {
        case reforms = "长期国策"
        case domestic = "内政基建"
        case military = "军事海运"
        case culture = "文教外交"
    }

    struct StrategyPreset: Identifiable {
        let id: String
        let title: String
        let note: String
        let glyph: InkGlyph
        let tone: Color
    }

    private var isModernEra: Bool {
        if let e = info.historicalEra {
            return e == "ww1" || e == "ww2" || e == "modern"
        }
        return (info.reforms ?? []).contains { $0.id.hasPrefix("econ_") || $0.id.hasPrefix("focus_") }
    }

    static let strategies: [StrategyPreset] = [
        StrategyPreset(id: "warMobilize",  title: "战时动员", note: "义务兵役 · 军功授爵 · 御史", glyph: .war, tone: Theme.tealInk),
        StrategyPreset(id: "prosperTrade", title: "富国兴商", note: "开海通商 · 两税 · 行会 · 币制", glyph: .economy, tone: Theme.tealInk),
        StrategyPreset(id: "stabilize",    title: "固本维稳", note: "科举均田 · 御史 · 大宪章", glyph: .polity, tone: Theme.tealInk),
        StrategyPreset(id: "expand",       title: "经略扩张", note: "募兵开海 · 军功 · 航海条例", glyph: .military, tone: Theme.tealInk),
        StrategyPreset(id: "techFocus",    title: "格物兴科", note: "科举政教分离 · 议会 · 御史", glyph: .chronicle, tone: Theme.tealInk),
    ]

    static let modernStrategies: [StrategyPreset] = [
        StrategyPreset(id: "warMobilize",  title: "战时总动员", note: "战时经济 · 广泛征兵 · 四年军备", glyph: .war, tone: Theme.tealInk),
        StrategyPreset(id: "prosperTrade", title: "工业与贸易", note: "民用经济 · 自由贸易 · 租借法案", glyph: .economy, tone: Theme.tealInk),
        StrategyPreset(id: "stabilize",    title: "纵深国防",   note: "部分动员 · 防空雷达 · 持久战", glyph: .polity, tone: Theme.tealInk),
        StrategyPreset(id: "expand",       title: "闪击扩张",   note: "战时经济 · 装甲闪击 · 航母舰队", glyph: .military, tone: Theme.tealInk),
        StrategyPreset(id: "techFocus",    title: "重工科研",   note: "计划统筹 · 五年重工 · 战略科研", glyph: .chronicle, tone: Theme.tealInk),
    ]

    enum ReformDomain: String, CaseIterable {
        case all = "全部"
        case governance = "官制宪政"
        case military = "军制兵役"
        case economy = "财税农商"
        case faith = "礼教宗法"

        func label(modern: Bool) -> String {
            guard modern else { return rawValue }
            switch self {
            case .all: return "全部"
            case .governance: return "治理体制"
            case .military: return "征兵战备"
            case .economy: return "经济贸易"
            case .faith: return "专项国策"
            }
        }
    }

    struct MutexGroup: Identifiable {
        let id: String
        let domain: ReformDomain
        let title: String
        let hint: String
        let ids: [String]
    }

    struct IndependentSpec {
        let id: String
        let domain: ReformDomain
    }

    static let mutexGroups: [MutexGroup] = [
        MutexGroup(id: "selection", domain: .governance, title: "选官取士路线", hint: "互斥 · 二选一或均不施行", ids: ["keju", "jiupin"]),
        MutexGroup(id: "local", domain: .governance, title: "地方行政体制", hint: "互斥 · 二选一或均不施行", ids: ["junxian", "fengjian"]),
        MutexGroup(id: "army", domain: .military, title: "国家兵役制度", hint: "互斥 · 择一立军", ids: ["fubing", "mubing", "conscription"]),
        MutexGroup(id: "land", domain: .economy, title: "田制与人身制度", hint: "互斥 · 决定农税与人口", ids: ["juntian", "serf", "free"]),
        MutexGroup(id: "sea", domain: .economy, title: "海疆与海外贸易", hint: "互斥 · 开海或闭关", ids: ["seaopen", "sealock"]),
        MutexGroup(id: "church", domain: .faith, title: "国教与政教关系", hint: "互斥 · 二选一或均不施行", ids: ["stateChurch", "secular"]),
    ]

    static let modernMutexGroups: [MutexGroup] = [
        MutexGroup(id: "econ", domain: .economy, title: "经济动员法案", hint: "互斥 · 决定军工与民生配比", ids: ["econ_civilian", "econ_partial", "econ_war", "econ_total"]),
        MutexGroup(id: "draft", domain: .military, title: "现代征兵法案", hint: "互斥 · 决定兵源动员深度", ids: ["draft_volunteer", "draft_limited", "draft_extensive", "draft_alladults"]),
        MutexGroup(id: "trade", domain: .economy, title: "贸易与资源法案", hint: "互斥 · 外贸或战时统制", ids: ["trade_free", "trade_export", "trade_autarky"]),
        MutexGroup(id: "gov", domain: .governance, title: "现代国家治理体制", hint: "互斥 · 议会/计划/战时统制", ids: ["gov_const_parl", "gov_planned", "gov_wartime_ctrl"]),
    ]

    static let independentSpecs: [IndependentSpec] = [
        IndependentSpec(id: "audit", domain: .governance),
        IndependentSpec(id: "parliament", domain: .governance),
        IndependentSpec(id: "charter", domain: .governance),
        IndependentSpec(id: "jungong", domain: .military),
        IndependentSpec(id: "knight", domain: .military),
        IndependentSpec(id: "minting", domain: .economy),
        IndependentSpec(id: "liangshui", domain: .economy),
        IndependentSpec(id: "tiaobian", domain: .economy),
        IndependentSpec(id: "guild", domain: .economy),
        IndependentSpec(id: "navyAct", domain: .economy),
    ]

    static let modernIndependentSpecs: [IndependentSpec] = [
        IndependentSpec(id: "focus_four_year", domain: .economy),
        IndependentSpec(id: "focus_five_year", domain: .economy),
        IndependentSpec(id: "focus_lend_lease", domain: .economy),
        IndependentSpec(id: "focus_blitz_armored", domain: .military),
        IndependentSpec(id: "focus_radar_airdef", domain: .military),
        IndependentSpec(id: "focus_carrier_fleet", domain: .military),
        IndependentSpec(id: "focus_people_war", domain: .faith),
        IndependentSpec(id: "focus_atomic_proj", domain: .faith),
    ]

    static let reformCatalog: [String: Regimes.Reform] = Dictionary(uniqueKeysWithValues: Regimes.reforms.map { ($0.id, $0) })

    struct EffectChip: Identifiable {
        let id: String
        let text: String
        let good: Bool
    }

    static func effectChips(for id: String) -> [EffectChip] {
        guard let eff = reformCatalog[id]?.effect else { return [] }
        var out = [EffectChip]()
        func push(_ key: String, _ label: String, _ val: Double, unit: String = "%", invertGood: Bool = false) {
            guard val != 0 else { return }
            let sign = val > 0 ? "+" : "−"
            let good = invertGood ? (val < 0) : (val > 0)
            out.append(EffectChip(id: "\(id)-\(key)", text: "\(label)\(sign)\(Int(abs(val)))\(unit)", good: good))
        }
        push("atk", "攻", eff.attack)
        push("def", "防", eff.defense)
        push("inc", "税", eff.income)
        push("gro", "人丁", eff.growth)
        push("stb", "安定", eff.stability, unit: "")
        push("cor", "腐化", eff.corruption, unit: "", invertGood: true)
        return out
    }

    static func netChips(for activeIds: [String]) -> [EffectChip] {
        var atk = 0.0, def = 0.0, inc = 0.0, gro = 0.0, stb = 0.0, cor = 0.0
        for id in activeIds {
            guard let e = reformCatalog[id]?.effect else { continue }
            atk += e.attack; def += e.defense; inc += e.income; gro += e.growth; stb += e.stability; cor += e.corruption
        }
        var out = [EffectChip]()
        func push(_ key: String, _ label: String, _ val: Double, unit: String = "%", invertGood: Bool = false) {
            guard val != 0 else { return }
            let sign = val > 0 ? "+" : "−"
            let good = invertGood ? (val < 0) : (val > 0)
            out.append(EffectChip(id: "net-\(key)", text: "\(label) \(sign)\(Int(abs(val)))\(unit)", good: good))
        }
        push("atk", "军攻", atk)
        push("def", "军防", def)
        push("inc", "岁入", inc)
        push("gro", "人口", gro)
        push("stb", "安定", stb, unit: "")
        push("cor", "腐化", cor, unit: "", invertGood: true)
        return out
    }

    struct DecreeItem: Identifiable {
        let id: String
        let category: Category
        let title: String
        let badge: String
        let cost: Int
        let note: String
        let glyph: InkGlyph
        let tone: Color
    }

    static let decrees: [DecreeItem] = [
        // 内政基建（10 项）
        DecreeItem(id: "prosper", category: .domestic, title: "休养生息", badge: "耗 180 金", cost: 180, note: "人丁 +3% · 存粮 +20% · 国运 +5", glyph: .goods, tone: Theme.ink),
        DecreeItem(id: "antiCorruption", category: .domestic, title: "整顿吏治", badge: "耗 180 金", cost: 180, note: "腐化 −15 · 国运 +4", glyph: .polity, tone: Theme.ink),
        DecreeItem(id: "deposeMonarch", category: .domestic, title: "废黜昏君", badge: "耗 220 金", cost: 220, note: "仅昏君/庸主时可用 · 择贤即位 · 腐化 −8", glyph: .crown, tone: Theme.seal),
        DecreeItem(id: "grandFeast", category: .domestic, title: "大酺庆典", badge: "耗 200 金", cost: 200, note: "国运 +8 · 战败震荡减半 · 腐化 −5", glyph: .peace, tone: Theme.ink),
        DecreeItem(id: "imperialInspection", category: .domestic, title: "巡狩省方", badge: "耗 180 金", cost: 180, note: "震慑豪强 · 腐化 −6 · 国运 +6", glyph: .views, tone: Theme.ink),
        DecreeItem(id: "relief", category: .domestic, title: "开仓赈灾", badge: "耗 180 金", cost: 180, note: "存粮 +30% · 国运 +4", glyph: .economy, tone: Theme.ink),
        DecreeItem(id: "landSurvey", category: .domestic, title: "清丈田亩", badge: "国运 −3", cost: 0, note: "得 1.4 月岁入 · 腐化 −8 · 代价：豪强怨怼", glyph: .region, tone: Theme.seal),
        DecreeItem(id: "roadNetwork", category: .domestic, title: "交通基建", badge: "耗 240 金", cost: 240, note: "驰道驿路 · 人丁 +2% · 存粮 +15% · 腐化 −2", glyph: .views, tone: Theme.ink),
        DecreeItem(id: "granary", category: .domestic, title: "战略粮储", badge: "耗 180 金", cost: 180, note: "常平义仓 · 存粮 +45% · 国运 +5", glyph: .goods, tone: Theme.ink),
        DecreeItem(id: "warBond", category: .domestic, title: "举债筹饷", badge: "国运 −5", cost: 0, note: "急筹 2.2 月军资 · 代价：腐化 +6", glyph: .economy, tone: Theme.seal),
        // 军事海运（8 项）
        DecreeItem(id: "mobilize", category: .military, title: "全国大征兵", badge: "耗 140 金", cost: 140, note: "重镇急征 3 支新军 · 代价：国运 −4", glyph: .military, tone: Theme.seal),
        DecreeItem(id: "promoteCommander", category: .military, title: "敕封名将", badge: "耗 200 金", cost: 200, note: "统帅武略 +10 · 赐越战越勇 · 全军士气 +15", glyph: .crown, tone: Theme.seal),
        DecreeItem(id: "eliteDrill", category: .military, title: "大阅禁军", badge: "耗 220 金", cost: 220, note: "全军历练 +14 · 士气 +25 · 补满", glyph: .command, tone: Theme.seal),
        DecreeItem(id: "rewardArmies", category: .military, title: "犒赏三军", badge: "耗 200 金", cost: 200, note: "全军士气 +35 · 军粮补满", glyph: .command, tone: Theme.ink),
        DecreeItem(id: "fortifyBorder", category: .military, title: "加固边防", badge: "耗 220 金", cost: 220, note: "边塞至多 10 处修城筑垒 · 城防 +1", glyph: .nation, tone: Theme.ink),
        DecreeItem(id: "armsUpgrade", category: .military, title: "军械改良", badge: "耗 260 金", cost: 260, note: "全军整补 +6% · 士气 +20", glyph: .war, tone: Theme.seal),
        DecreeItem(id: "navalDockyard", category: .military, title: "海运船坞", badge: "耗 240 金", cost: 240, note: "跨海运力 +2 · 舰体全修", glyph: .anchor, tone: Theme.ink),
        DecreeItem(id: "techAcademy", category: .military, title: "格物兴科", badge: "耗 260 金", cost: 260, note: "中枢军政 +4 · 全军士气 +15", glyph: .chronicle, tone: Theme.ink),
        // 文教外交（8 项）
        DecreeItem(id: "recruitTalent", category: .culture, title: "广纳奇才", badge: "耗 260 金", cost: 260, note: "礼聘高才名将或名相入朝（专精 78–92）", glyph: .crown, tone: Theme.seal),
        DecreeItem(id: "assimilateCulture", category: .culture, title: "推行文教", badge: "耗 160 金", cost: 160, note: "境内城池归入主体文化", glyph: .culture, tone: Theme.ink),
        DecreeItem(id: "convertFaith", category: .culture, title: "统一国教", badge: "耗 160 金", cost: 160, note: "全境归奉主体信仰", glyph: .religion, tone: Theme.ink),
        DecreeItem(id: "amnesty", category: .culture, title: "大赦安抚", badge: "耗 140 金", cost: 140, note: "缓和国内各派系关系 · 情谊 +20", glyph: .house, tone: Theme.ink),
        DecreeItem(id: "academy", category: .culture, title: "兴办国立院", badge: "耗 200 金", cost: 200, note: "中枢才干精进 · 腐化 −4 · 国运 +3", glyph: .chronicle, tone: Theme.ink),
        DecreeItem(id: "scholarlyEdict", category: .culture, title: "开馆修史", badge: "耗 160 金", cost: 160, note: "国际信誉 +8 · 国运 +5 · 腐化 −4", glyph: .chronicle, tone: Theme.ink),
        DecreeItem(id: "envoyGoodwill", category: .culture, title: "遣使修好", badge: "耗 200 金", cost: 200, note: "走访非交战邻国 · 好感 +18", glyph: .alliance, tone: Theme.ink),
        DecreeItem(id: "taxRelief", category: .culture, title: "减赋安民", badge: "耗 160 金", cost: 160, note: "腐化 −10 · 国运 +6 · 安定回升", glyph: .peace, tone: Theme.ink),
    ]

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 20) {
            if !info.alive {
                Text("此国已亡，无法施政。").font(Theme.body).foregroundStyle(Theme.ink2).padding(.horizontal, Theme.Layout.sectionInset)
            } else {
                // 0. 待决国家因果抉择（防重复领取 · 开启自动裁决满 2 月中枢自动决断）
                if let ch = info.activeChain {
                    pendingChainSection(ch)
                }

                // 1. 顶部极简委托栏 + 自动裁决 + 本季施政额度 + 央地集权三档直控
                globalDelegationCard
                centralizationCard

                // 2. 主分类极简下划线页签
                ChipPicker(items: Category.allCases.map { ($0, $0.rawValue) }, selection: $category)
                    .padding(.horizontal, Theme.Layout.pageInset)

                if category == .reforms {
                    ViewBoundary { reformsSection }
                } else {
                    ViewBoundary { decreesGridSection }
                }

                // 3. 禅位择君置于底部独立平铺行
                throneCard
            }
        }
    }

    @ViewBuilder
    private func pendingChainSection(_ ch: NationInfo.ActiveChain) -> some View {
        let autoDec = info.autoDecide ?? (info.autoStrategy ?? true)
        VStack(alignment: .leading, spacing: 10) {
            EditorialFocusLead(
                eyebrow: "待决国家抉择 · 仅可裁断一次" + (autoDec ? "（满 2 月自动裁决）" : "（满 6 月超时自动裁决）"),
                headline: ch.title,
                detail: ch.desc,
                urgent: true
            )
            VStack(spacing: 8) {
                ForEach(Array(ch.choices.enumerated()), id: \.element.id) { idx, opt in
                    if idx == 0 {
                        EditorialInkButton(title: opt.label, consequence: opt.tag, emphasized: true, disabled: busy) {
                            resolveChain(ch.id, choice: opt.id, label: opt.label)
                        }
                        Text(opt.detail).font(Theme.caption).foregroundStyle(Theme.ink2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        EditorialActionRow(title: opt.label, detail: opt.detail, consequence: opt.tag, icon: .scales, disabled: busy) {
                            resolveChain(ch.id, choice: opt.id, label: opt.label)
                        }
                    }
                }
            }
            EditorialDivider()
        }
        .padding(.horizontal, Theme.Layout.pageInset)
    }

    private func resolveChain(_ chainId: String, choice: String, label: String) {
        guard !busy else { return }
        busy = true
        Task {
            let err = await model.resolveEventChain(nation: nation, chainId: chainId, choice: choice)
            await onReload()
            if let err {
                onToast(err)
                GameFeel.shared.notify(.error)
            } else {
                onToast("已裁决「\(label)」")
                GameFeel.shared.notify(.success)
            }
            busy = false
        }
    }

    @ViewBuilder
    private var globalDelegationCard: some View {
        let globalOn = info.globalAutoGovern ?? true
        let nationOn = info.autoStrategy ?? globalOn
        let autoDec = info.autoDecide ?? nationOn
        let qUsed = info.edictQuotaUsed ?? 0
        let qMax = info.edictQuotaMax ?? 2
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                PhosphorIcon(glyph: .sliders, size: 15, weight: .light).foregroundStyle(Theme.ink2)
                Text("施政与自动裁决").font(Theme.serif(15.5)).tracking(1.4).foregroundStyle(Theme.ink)
                Spacer()
                Text("本季额度 \(max(0, qMax - qUsed))/\(qMax) · 存金 \(Int(info.gold).formatted())")
                    .font(Theme.sans(12))
                    .foregroundStyle(qUsed >= qMax ? Theme.seal : Theme.ink2)
                    .monospacedDigit()
            }
            HStack(spacing: 8) {
                EditorialTactileButton(
                    title: globalOn ? "全图托管中" : "全图手动",
                    accent: globalOn,
                    solid: globalOn,
                    compact: true,
                    fullWidth: true,
                    disabled: busy
                ) {
                    runDecreeKind(globalOn ? "globalAutoGovern:off" : "globalAutoGovern:on",
                                  fallback: globalOn ? "已关闭全图统一委托" : "已开启全图列国统一自动治理")
                }
                EditorialTactileButton(
                    title: nationOn ? "本国AI托管" : "本国手动",
                    accent: !nationOn,
                    solid: !nationOn,
                    compact: true,
                    fullWidth: true,
                    disabled: busy
                ) {
                    runDecreeKind(nationOn ? "strategyAuto:off" : "strategyAuto:on",
                                  fallback: nationOn ? "本国已切为手动接管" : "本国已恢复自动治理")
                }
                EditorialTactileButton(
                    title: autoDec ? "抉择自动" : "抉择亲断",
                    accent: !autoDec,
                    solid: autoDec,
                    compact: true,
                    fullWidth: true,
                    disabled: busy
                ) {
                    runDecreeKind(autoDec ? "autoDecide:off" : "autoDecide:on",
                                  fallback: autoDec ? "国家抉择已改为优先等待玩家亲断" : "国家抉择与朝议已开启自动裁决")
                }
            }
            EditorialDivider()
        }
        .padding(.horizontal, Theme.Layout.pageInset)
    }

    @ViewBuilder
    private var centralizationCard: some View {
        let cur = info.centralization ?? "balanced"
        let cd = info.centralCooldown ?? 0
        let mod = isModernEra
        let labels: [(String, String)] = mod
            ? [("central", "中央统制"), ("balanced", "联邦均衡"), ("autonomous", "地方自治")]
            : [("central", "高度集权"), ("balanced", "郡县均衡"), ("autonomous", "藩镇自治")]
        let note = cur == "central"
            ? (mod ? "中央统制 · 财政 +12% · 进攻 +8% · 代价：安定 −6 · 官僚腐化 +5" : "高度集权 · 岁入 +12% · 进攻 +8% · 代价：安定 −6 · 腐化 +5")
            : cur == "autonomous"
                ? (mod ? "地方自治 · 安定 +10 · 腐化 −6 · 人口 +3% · 代价：财政 −10%" : "藩镇自治 · 安定 +10 · 腐化 −6 · 人口 +3% · 代价：岁入 −10%")
                : (mod ? "联邦均衡 · 中央与地方权责均衡，无额外偏向" : "郡县均衡 · 央地权责中正调和，无额外偏向")
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(mod ? "国家央地体制" : "央地集权体制").font(Theme.sans(12.5, weight: .medium)).foregroundStyle(Theme.ink2)
                Spacer()
                Text(cd > 0 ? "磨合冷却 · 余 \(cd) 日" : "180 日转轨冷却")
                    .font(Theme.caption).foregroundStyle(cd > 0 ? Theme.seal : Theme.ink2).monospacedDigit()
            }
            HStack(spacing: 8) {
                ForEach(labels, id: \.0) { mode, label in
                    let on = cur == mode
                    EditorialTactileButton(
                        title: label,
                        accent: mode == "central",
                        solid: on,
                        compact: true,
                        fullWidth: true,
                        disabled: busy || (!on && cd > 0)
                    ) {
                        guard !on else { return }
                        runDecreeKind("centralization:\(mode)", fallback: "已改行「\(label)」")
                    }
                }
            }
            Text(note).font(Theme.caption).foregroundStyle(cur == "central" ? Theme.seal : Theme.ink2).lineLimit(1).minimumScaleFactor(0.8)
            EditorialDivider()
        }
        .padding(.horizontal, Theme.Layout.pageInset)
    }

    @ViewBuilder
    private var reformsSection: some View {
        let list = info.reforms ?? []
        let byId = Dictionary(uniqueKeysWithValues: list.map { ($0.id, $0) })
        let activeRows = list.filter(\.on)
        let net = Self.netChips(for: activeRows.map(\.id))
        let mod = isModernEra
        let activeStrategies = mod ? Self.modernStrategies : Self.strategies
        let activeMutex = mod ? Self.modernMutexGroups : Self.mutexGroups
        let activeIndepSpecs = mod ? Self.modernIndependentSpecs : Self.independentSpecs

        LazyVStack(alignment: .leading, spacing: 22) {
            // 1. 现行国策总效（极简古籍统计 + Cormorant Garamond 衬线数字，无彩色胶囊堆砌）
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Text(mod ? "现行法案与国家焦点" : "现行长期国策").font(Theme.serif(16)).tracking(1.4).foregroundStyle(Theme.ink)
                    if let rcd = info.reformCooldown, rcd > 0 {
                        PaperTag(text: (mod ? "法案磨合余 " : "变法磨合余 ") + "\(rcd) 日", color: Theme.seal, size: 10.5)
                    } else {
                        PaperTag(text: (mod ? "颁行 100 金 · 90 日冷却" : "变法 100 金 · 90 日冷却"), color: Theme.ink2, size: 10.5)
                    }
                    Spacer()
                    EditorialValueText("\(activeRows.count)/\(max(1, list.count))", size: 22, color: Theme.seal)
                }
                InkBar(fraction: Double(activeRows.count) / Double(max(1, list.count)), color: Theme.seal, track: Theme.hairline, height: 2.5)
                if net.isEmpty {
                    Text(mod ? "尚未颁行现代经济与军事法案，可在下方设定动员法案或激活国家焦点。" : "尚未确立长期国策，可在下方择定立国路线或开启专项制度。")
                        .font(Theme.sans(12.5)).foregroundStyle(Theme.ink2)
                } else {
                    Text(net.map(\.text).joined(separator: "  ·  "))
                        .font(Theme.sans(12.5)).foregroundStyle(Theme.ink2).monospacedDigit().lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                EditorialDivider()
            }
            .padding(.horizontal, Theme.Layout.pageInset)

            // 2. 唯一互斥国家大战略（切换时自动替换旧专项组合，不可叠加，180 日转轨冷却）
            let stratCD = info.strategyCooldown ?? 0
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Text(mod ? "国家大战略路线 · 唯一互斥" : "国家大战略 · 唯一互斥").font(Theme.sans(12, weight: .medium)).tracking(1.0).foregroundStyle(Theme.ink2)
                    Spacer()
                    Text(stratCD > 0 ? "转轨稳固中 · 余 \(stratCD) 日" : "切换将自动更替专项组合")
                        .font(Theme.sans(11.5)).foregroundStyle(stratCD > 0 ? Theme.seal : Theme.ink2).monospacedDigit()
                }
                .padding(.horizontal, Theme.Layout.pageInset)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(activeStrategies) { sp in
                            let active = info.strategy == sp.id
                            let locked = active || stratCD > 0 || busy
                            Button {
                                guard !locked else { return }
                                GameFeel.shared.tap()
                                runDecreeKind("strategy:\(sp.id)", fallback: "已切轨「\(sp.title)」方案")
                            } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 5) {
                                        Text(sp.title)
                                            .font(Theme.sans(13.5, weight: .regular))
                                            .foregroundStyle(active ? Theme.onAccent : Theme.ink)
                                        if active {
                                            Text("奉行中").font(Theme.sans(10.5)).foregroundStyle(Theme.onAccent.opacity(0.88))
                                        }
                                    }
                                    Text(sp.note)
                                        .font(Theme.sans(11.5))
                                        .foregroundStyle(active ? Theme.tealInk.opacity(0.82) : Theme.ink2)
                                        .lineLimit(1)
                                }
                                .padding(.horizontal, 13).padding(.vertical, 9)
                                .background(active ? Theme.mark : Theme.paperLight.opacity(0.88), in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous).stroke(active ? Color.clear : Theme.hairline, lineWidth: 0.7))
                                .opacity(!active && stratCD > 0 ? 0.50 : 1.0)
                            }
                            .buttonStyle(PressStyle())
                            .disabled(locked)
                        }
                    }
                    .padding(.horizontal, Theme.Layout.pageInset)
                }
            }

            // 3. 四大治国领域极简筛选
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 18) {
                    ForEach(ReformDomain.allCases, id: \.self) { dom in
                        let on = reformDomain == dom
                        Button {
                            GameFeel.shared.tap()
                            withAnimation(Motion.tap) { reformDomain = dom }
                        } label: {
                            VStack(spacing: 5) {
                                Text(dom.label(modern: mod))
                                    .font(Theme.sans(13.5, weight: on ? .semibold : .regular))
                                    .foregroundStyle(on ? Theme.tealInk : Theme.ink2)
                                Rectangle()
                                    .fill(on ? Theme.tealInk : Color.clear)
                                    .frame(height: 1.5)
                            }
                        }
                        .buttonStyle(.giltRow)
                    }
                }
                .padding(.horizontal, Theme.Layout.pageInset)
            }

            if list.isEmpty {
                Group2 { Row(label: "国策", value: "当前政体暂无可选长期国策") }
                    .padding(.horizontal, Theme.Layout.pageInset)
            } else {
                let groups = activeMutex.filter { g in
                    (reformDomain == .all || g.domain == reformDomain) && g.ids.contains { byId[$0] != nil }
                }
                if !groups.isEmpty {
                    SectionLabel(mod ? "核心国家法案 · 同组互斥" : "立国路线 · 同组互斥")
                    ForEach(groups) { g in
                        let available = g.ids.compactMap { byId[$0] }
                        mutexRouteCard(group: g, rows: available)
                    }
                }

                let groupedIds = Set(activeMutex.flatMap(\.ids))
                let specIds = Set(activeIndepSpecs.map(\.id))
                let specRows: [NationInfo.ReformRow] = activeIndepSpecs.compactMap { spec in
                    guard reformDomain == .all || spec.domain == reformDomain else { return nil }
                    return byId[spec.id]
                }
                let extraRows: [NationInfo.ReformRow] = reformDomain == .all
                    ? list.filter { !groupedIds.contains($0.id) && !specIds.contains($0.id) }
                    : []
                let independents = specRows + extraRows
                let slotsUsed = info.reformSlotsUsed ?? activeRows.filter { Regimes.independentReformIds.contains($0.id) }.count
                let slotsMax = info.reformSlotsMax ?? 3
                if !independents.isEmpty {
                    HStack(alignment: .firstTextBaseline) {
                        SectionLabel(mod ? "国家专项国策 · 焦点槽位" : "专项制度 · 朝纲槽位", inset: false)
                        Spacer()
                        Text("已行 \(slotsUsed)/\(slotsMax) 槽\(slotsUsed >= slotsMax ? "（已满）" : "")")
                            .font(Theme.sans(12)).foregroundStyle(slotsUsed >= slotsMax ? Theme.seal : Theme.ink2).monospacedDigit()
                    }
                    .padding(.horizontal, Theme.Layout.sectionInset)
                    Group2 {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(independents.enumerated()), id: \.element.id) { idx, r in
                                independentSwitchRow(r, slotsFull: slotsUsed >= slotsMax)
                                if idx < independents.count - 1 { Divider2() }
                            }
                        }
                    }
                    .padding(.horizontal, Theme.Layout.pageInset)
                }
            }
        }
    }

    private func mutexRouteCard(group: MutexGroup, rows: [NationInfo.ReformRow]) -> some View {
        let activeName = rows.first(where: \.on)?.name
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(group.title).font(Theme.sans(14, weight: .medium)).foregroundStyle(Theme.ink)
                Spacer()
                Text(activeName.map { "已行 · \($0)" } ?? group.hint)
                    .font(Theme.sans(12)).foregroundStyle(activeName != nil ? Theme.seal : Theme.ink2)
            }
            let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: rows.count <= 3 ? max(1, rows.count) : 2)
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(rows, id: \.id) { r in
                    let chips = Self.effectChips(for: r.id)
                    Button { toggleReform(r) } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 4) {
                                Text(r.name)
                                    .font(Theme.sans(14, weight: r.on ? .semibold : .medium))
                                    .foregroundStyle(r.on ? Theme.tealInk : Theme.ink)
                                    .lineLimit(1).minimumScaleFactor(0.8)
                                Spacer(minLength: 2)
                                if r.on {
                                    PhosphorIcon(glyph: .check, size: 13, weight: .fill).foregroundStyle(Theme.seal)
                                }
                            }
                            VStack(alignment: .leading, spacing: 3) {
                                ForEach(chips.prefix(3)) { chip in
                                    Text(chip.text)
                                        .font(Theme.sans(11.5))
                                        .foregroundStyle(chip.good ? Theme.ink2 : Theme.seal)
                                        .monospacedDigit()
                                        .lineLimit(1)
                                }
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, minHeight: 84, alignment: .topLeading)
                        .background(r.on ? Theme.tealInk.opacity(0.065) : Theme.paperLight.opacity(0.84), in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous)
                                .stroke(r.on ? Theme.tealInk.opacity(0.75) : Theme.hairline, lineWidth: r.on ? 1.0 : 0.65)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PressStyle())
                    .disabled(busy)
                }
            }
            EditorialDivider().padding(.top, 4)
        }
        .padding(.horizontal, Theme.Layout.pageInset)
    }

    private func independentSwitchRow(_ r: NationInfo.ReformRow, slotsFull: Bool) -> some View {
        let chips = Self.effectChips(for: r.id)
        let blocked = !r.on && slotsFull
        return Button {
            guard !blocked else {
                onToast("专项制度槽位已满，请先废止一项现行制度或提升行政科技扩容。")
                return
            }
            toggleReform(r)
        } label: {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(r.name).font(Theme.sans(14.5, weight: .regular)).foregroundStyle(r.on ? Theme.tealInk : (blocked ? Theme.ink2 : Theme.ink))
                    if !chips.isEmpty {
                        Text(chips.prefix(3).map(\.text).joined(separator: "  ·  "))
                            .font(Theme.sans(12)).foregroundStyle(Theme.ink2).monospacedDigit().lineLimit(1)
                    } else {
                        Text(r.text).font(Theme.sans(12)).foregroundStyle(Theme.ink2).lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                if blocked {
                    Text("槽满")
                        .font(Theme.sans(11.5)).foregroundStyle(Theme.ink2)
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(Theme.wash.opacity(0.7), in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                } else {
                    ZStack(alignment: r.on ? .trailing : .leading) {
                        RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous)
                            .fill(r.on ? Theme.teal : Theme.wash)
                            .overlay(
                                RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous)
                                    .strokeBorder(r.on ? Theme.teal : Theme.line, lineWidth: 0.85)
                            )
                            .frame(width: 44, height: 26)
                        RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous)
                            .fill(Theme.folioSurface)
                            .frame(width: 20, height: 20)
                            .padding(3)
                    }
                    .animation(GiltMotion.segmentSlide, value: r.on)
                }
            }
            .padding(.horizontal, 4).padding(.vertical, 13)
            .opacity(blocked ? 0.56 : 1.0)
            .contentShape(Rectangle())
        }
        .buttonStyle(.giltRow)
        .disabled(busy)
    }

    private static func modernDecreeTitle(_ id: String, fallback: String) -> String {
        switch id {
        case "prosper": return "民生休养计划"
        case "antiCorruption": return "整顿官僚行政"
        case "deposeMonarch": return "议会不信任弹劾"
        case "grandFeast": return "全国国庆盛典"
        case "imperialInspection": return "国防战区视察"
        case "relief": return "紧急救济民生"
        case "landSurvey": return "全国资产税查"
        case "roadNetwork": return "铁路公路网建设"
        case "granary": return "国家战略物资储备"
        case "warBond": return "发行战争公债"
        case "mobilize": return "战时应急总动员"
        case "promoteCommander": return "授衔前线元帅"
        case "eliteDrill": return "全军大演习"
        case "rewardArmies": return "前线军需犒劳"
        case "fortifyBorder": return "修筑边境筑垒防线"
        case "armsUpgrade": return "军工装备换装"
        case "navalDockyard": return "扩建现代海军船坞"
        case "techAcademy": return "国防科研院攻关"
        case "recruitTalent": return "延揽军政专家"
        case "assimilateCulture": return "国民教育整合"
        case "convertFaith": return "国民思想动员"
        case "amnesty": return "战时政治特赦"
        case "academy": return "兴办国立大学"
        case "scholarlyEdict": return "发布外交白皮书"
        case "envoyGoodwill": return "派遣外交特使"
        case "taxRelief": return "减税纾困稳民"
        default: return fallback
        }
    }

    @ViewBuilder
    private var decreesGridSection: some View {
        let items = Self.decrees.filter { $0.category == category }
        let lex = LocalizationEngine.lexicon(culture: info.culture, polity: info.polity, style: info.style)
        let mod = isModernEra
        let cds = info.decreeCooldowns ?? [:]
        let qUsed = info.edictQuotaUsed ?? 0
        let qMax = info.edictQuotaMax ?? 2
        let quotaFull = qUsed >= qMax
        let curGold = Int(info.gold)
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(mod ? "行政命令 · \(category.rawValue)" : "\(lex.decreePrefix)\(category.rawValue)")
            Text("每季限颁 \(qMax) 道政令（已用 \(qUsed)/\(qMax)），付费政令严格核验国库，颁行后进入 90–360 日冷却期，不可免费刷取。")
                .font(Theme.sans(12)).foregroundStyle(quotaFull ? Theme.seal : Theme.ink2)
                .padding(.horizontal, Theme.Layout.sectionInset)
                .padding(.bottom, 4)

            LazyVStack(spacing: 0) {
                EditorialDivider()
                ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                    let remDays = cds[item.id] ?? 0
                    let onCooldown = remDays > 0
                    let shortGold = item.cost > 0 && curGold < item.cost
                    let locked = busy || onCooldown || quotaFull || shortGold
                    let actionLabel = onCooldown ? "冷却中" : (quotaFull ? "本季已满" : (shortGold ? "缺 \(item.cost - curGold) 金" : (mod ? "执行" : "颁行")))
                    let isCostly = item.badge.contains("−") || item.badge.contains("耗") || item.note.contains("−")
                    let displayTitle = mod ? Self.modernDecreeTitle(item.id, fallback: item.title) : item.title
                    EditorialActionRow(
                        title: displayTitle,
                        detail: item.note,
                        consequence: onCooldown ? "休养余 \(remDays) 日" : item.badge,
                        icon: Self.phosphorFor(item.glyph),
                        actionLabel: actionLabel,
                        accentConsequence: (isCostly || shortGold) && !onCooldown,
                        disabled: locked
                    ) {
                        issue(item)
                    }
                    if idx < items.count - 1 { EditorialDivider() }
                }
                EditorialDivider()
            }
            .padding(.horizontal, Theme.Layout.pageInset)
        }
    }

    private static func phosphorFor(_ g: InkGlyph) -> PhosphorGlyph {
        switch g {
        case .goods: return .goods
        case .polity: return .polity
        case .economy: return .economy
        case .region: return .region
        case .views: return .views
        case .military: return .military
        case .command: return .command
        case .nation: return .nation
        case .war: return .war
        case .anchor: return .anchor
        case .chronicle: return .chronicle
        case .culture: return .culture
        case .religion: return .religion
        case .house: return .house
        case .alliance: return .alliance
        case .peace: return .peace
        default: return .edict
        }
    }

    private var throneCard: some View {
        let lex = LocalizationEngine.lexicon(culture: info.culture, polity: info.polity, style: info.style)
        return VStack(spacing: 0) {
            EditorialDivider()
            EditorialActionRow(
                title: lex.successionAction,
                detail: info.ruler.map { "现任 · \($0.styledName ?? ($0.title + $0.name))" } ?? "择本国在世贤能执掌国政",
                icon: .crown
            ) {
                onEnthrone()
            }
            EditorialDivider()
        }
        .padding(.horizontal, Theme.Layout.pageInset)
    }

    private func runDecreeKind(_ kind: String, fallback: String) {
        guard !busy else { return }
        busy = true
        Task {
            let err = await model.edit("nationDecree", ["n": nation, "kind": kind])
            await onReload()
            if let err {
                onToast(err)
                GameFeel.shared.notify(.error)
            } else {
                onToast(fallback)
                GameFeel.shared.notify(.success)
            }
            busy = false
        }
    }

    private func toggleReform(_ r: NationInfo.ReformRow) {
        guard !busy else { return }
        busy = true
        Task {
            let err = await model.setReform(nation, reform: r.id, on: !r.on)
            await onReload()
            if let err {
                onToast(err)
                GameFeel.shared.notify(.error)
            } else {
                onToast(r.on ? "已废止「\(r.name)」" : "已施行「\(r.name)」")
                GameFeel.shared.notify(.success)
            }
            busy = false
        }
    }

    private func issue(_ item: DecreeItem) {
        guard !busy else { return }
        busy = true
        Task {
            let err = await model.edit("nationDecree", ["n": nation, "kind": item.id])
            await onReload()
            if let err {
                onToast(err)
                GameFeel.shared.notify(.error)
            } else {
                onToast(model.state?.events.last?.text ?? "\(item.title)已颁行")
                GameFeel.shared.notify(.success)
            }
            busy = false
        }
    }
}

/// 国家页「疆土」总管标签：全境行政区搜索、排序、批量施政与逐区快捷操控（严格联动文化 × 政体区划称谓）。
struct NationTerritoryTab: View {
    @ObservedObject var model: GameModel
    let nation: Int
    let alive: Bool
    let day: Int
    var culture: String? = nil
    var polity: String? = nil
    var style: String? = nil
    let onFly: (Int) -> Void
    let onAppointGovernor: (Int) -> Void
    let onToast: (String) -> Void
    let onReload: () async -> Void
    let onPresentMenu: (PressMenu) -> Void

    enum SortMode: String, CaseIterable {
        case population = "按人口"
        case defense = "按城防"
        case name = "按地名"
    }

    private var lex: LocalizationEngine.Lexicon {
        LocalizationEngine.lexicon(culture: culture, polity: polity, style: style)
    }

    @State private var rows: [GameModel.NationProvinceRow] = []
    @State private var loaded = false
    @State private var query = ""
    @State private var sort: SortMode = .population
    @State private var revision = 0
    @State private var busy = false

    private var filtered: [GameModel.NationProvinceRow] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let list = q.isEmpty ? rows : rows.filter {
            $0.name.localizedCaseInsensitiveContains(q)
                || $0.specialty.localizedCaseInsensitiveContains(q)
                || ($0.governor ?? "").localizedCaseInsensitiveContains(q)
                || ($0.familyName ?? "").localizedCaseInsensitiveContains(q)
        }
        switch sort {
        case .population:
            return list.sorted { $0.capital != $1.capital ? $0.capital : $0.population > $1.population }
        case .defense:
            return list.sorted { $0.defense != $1.defense ? $0.defense > $1.defense : $0.population > $1.population }
        case .name:
            return list.sorted { $0.name < $1.name }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !alive {
                Text("此国已亡，已无实控疆土。").font(Theme.body).foregroundStyle(Theme.ink2).padding(.horizontal, Theme.Layout.sectionInset)
            } else {
                // 全境批量操控条
                HStack(spacing: 8) {
                    bulkChip("加固边防", glyph: .nation, tone: Theme.ink) { runBulk("nationDecree", ["n": nation, "kind": "fortifyBorder"], fallback: "边防已加固") }
                    bulkChip("补齐\(lex.governorTitle)", glyph: .polity, tone: Theme.jade) { runBulk("nationDiplomacyOrder", ["n": nation, "kind": "fillGovernors"], fallback: "已补齐\(lex.governorTitle)") }
                    bulkChip("同化文化", glyph: .culture, tone: Theme.ink) { runBulk("nationDecree", ["n": nation, "kind": "assimilateCulture"], fallback: "文化已同化") }
                    bulkChip("统一国教", glyph: .religion, tone: Theme.seal) { runBulk("nationDecree", ["n": nation, "kind": "convertFaith"], fallback: "国教已统一") }
                }
                .padding(.horizontal, Theme.Layout.pageInset)

                // 搜索与排序
                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        InkIcon(glyph: .search, size: 14, weight: 1.7).foregroundStyle(Theme.ink2)
                        TextField("", text: $query, prompt: Text("搜\(lex.adminUnit)名、特产、\(lex.governorTitle)或\(lex.houseUnitLabel)").foregroundColor(Theme.ink2.opacity(0.6)))
                        if !query.isEmpty {
                            Button { query = "" } label: { InkIcon(glyph: .close, size: 12, weight: 1.8).foregroundStyle(Theme.ink2) }
                                .buttonStyle(.giltRow)
                        }
                    }
                    .paperField()
                    ChipPicker(items: SortMode.allCases.map { ($0, $0.rawValue) }, selection: $sort)
                }
                .padding(.horizontal, Theme.Layout.pageInset)

                let shown = filtered
                SectionLabel("实控\(lex.adminPlural)（\(shown.count)/\(rows.count)）")
                if !loaded {
                    InkBusy(text: "清点疆土……").frame(maxWidth: 200).frame(maxWidth: .infinity).padding(24)
                } else if shown.isEmpty {
                    Group2 {
                        Row(label: lex.adminUnit, value: query.isEmpty ? "暂无实控\(lex.adminUnit)" : "无匹配\(lex.adminUnit)")
                    }
                    .padding(.horizontal, Theme.Layout.pageInset)
                } else {
                    Group2 {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(shown.enumerated()), id: \.element.id) { idx, row in
                                Button { openMenu(for: row) } label: {
                                    provinceRow(row)
                                }
                                .buttonStyle(.giltRow)
                                if idx < shown.count - 1 { Divider2() }
                            }
                        }
                    }
                    .padding(.horizontal, Theme.Layout.pageInset)
                }
            }
        }
        .task(id: "\(nation)-\(day / 30)-\(revision)") {
            guard alive else { return }
            rows = await model.nationProvinces(nation)
            loaded = true
        }
    }

    private func bulkChip(_ title: String, glyph: InkGlyph, tone: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                InkIcon(glyph: glyph, size: 15, weight: 1.75, accent: tone.opacity(0.24)).foregroundStyle(tone)
                Text(title).font(Theme.caption).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity).frame(height: 44)
            .background(Theme.paper2.opacity(0.88), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Theme.ink.opacity(0.16), lineWidth: 0.9))
            .opacity(busy ? 0.55 : 1)
        }
        .buttonStyle(PressStyle())
        .disabled(busy)
    }

    private func provinceRow(_ row: GameModel.NationProvinceRow) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text(row.name).font(Theme.section).foregroundStyle(Theme.ink).lineLimit(1)
                if row.capital { PaperTag(text: "都城", color: Theme.seal, size: 11) }
                if row.fortress { PaperTag(text: "要塞", color: Theme.ink, size: 11) }
                if row.port { PaperTag(text: "海港", color: Theme.jade, size: 11) }
                if row.armies > 0 { PaperTag(text: "\(row.armies)军", color: Theme.seal.opacity(0.85), size: 11) }
                Spacer(minLength: 4)
                Text(Names.wan(row.population) + "人").font(Theme.body).foregroundStyle(Theme.ink).monospacedDigit()
                InkIcon(glyph: .chevronRight, size: 12, weight: 1.7).foregroundStyle(Theme.seal.opacity(0.75))
            }
            HStack(spacing: 8) {
                Text("城防 \(row.defense) 级").font(Theme.caption).foregroundStyle(row.defense >= 3 ? Theme.jade : Theme.ink2)
                if !row.specialty.isEmpty { Text("· \(row.specialty)").font(Theme.caption).foregroundStyle(Theme.ink2) }
                if let g = row.governor {
                    Text("· \(lex.governorTitle) \(g)").font(Theme.caption).foregroundStyle((row.governorFit ?? 0) >= 0.3 ? Theme.jade : Theme.ink2).lineLimit(1)
                } else {
                    Text("· 缺\(lex.governorTitle)").font(Theme.caption).foregroundStyle(Theme.seal.opacity(0.85))
                }
                if let fam = row.familyName {
                    Spacer(minLength: 2)
                    Text(fam).font(Theme.caption).foregroundStyle(Theme.ink2).lineLimit(1)
                }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 9).contentShape(Rectangle())
    }

    private func openMenu(for row: GameModel.NationProvinceRow) {
        var items: [PressMenuItem] = [
            PressMenuItem(title: "在舆图上查看\(row.name)", symbol: "map") { onFly(row.index) },
            PressMenuItem(title: row.governor == nil ? "委任本\(lex.adminUnit)\(lex.governorTitle)" : "改任本\(lex.adminUnit)\(lex.governorTitle)（现：\(row.governor!)）", symbol: "building.columns") { onAppointGovernor(row.index) },
            PressMenuItem(title: "在本\(lex.adminUnit)征募 1 支新军", symbol: "flag.2.crossed") {
                runAction("已在\(row.name)征募新军") { await model.addArmy(nation, province: row.index, count: 1) }
            },
            PressMenuItem(title: row.fortress ? "拆除要塞" : "修筑要塞（城防加强）", symbol: "building.2") {
                runAction(row.fortress ? "\(row.name)要塞已拆" : "\(row.name)已筑要塞") {
                    await model.editProvince(row.index, population: nil, fortress: !row.fortress)
                }
            },
            PressMenuItem(title: "提升城防至 \(min(10, row.defense + 1)) 级", symbol: "shield") {
                runAction("\(row.name)城防升至 \(min(10, row.defense + 1)) 级") {
                    await model.edit("setProvinceDefense", ["province": row.index, "level": min(10, row.defense + 1)])
                }
            },
        ]
        if !row.capital {
            items.append(PressMenuItem(title: "迁都至\(row.name)", symbol: "crown") {
                runAction("已迁都\(row.name)") { await model.setCapital(nation, province: row.index) }
            })
        }
        items.append(PressMenuItem(title: "定为本国国教圣地", symbol: "sun.max") {
            runAction("\(row.name)已定为圣地") { await model.setHolyProvince(row.index) }
        })
        onPresentMenu(PressMenu(title: row.name, subtitle: "人口 \(Names.wan(row.population)) · 城防 \(row.defense) 级 · \(row.specialty)", items: items))
    }

    private func runBulk(_ call: String, _ args: [String: Any], fallback: String) {
        guard !busy else { return }
        busy = true
        Task {
            let err = await model.edit(call, args)
            revision += 1
            await onReload()
            onToast(err ?? fallback)
            GameFeel.shared.notify(err == nil ? .success : .error)
            busy = false
        }
    }

    private func runAction(_ okText: String, _ op: @escaping () async -> String?) {
        Task {
            let err = await op()
            revision += 1
            await onReload()
            onToast(err ?? okText)
            GameFeel.shared.notify(err == nil ? .success : .error)
        }
    }
}

/// 国家页「军事」顶部的全军统筹指令栏：全军补员、全军回防、全军交 AI、船坞下水新舰队、地图放兵。
struct NationMilitaryControlBar: View {
    @ObservedObject var model: GameModel
    let nation: Int
    let alive: Bool
    let onPlaceArmy: () -> Void
    let onToast: (String) -> Void
    let onReload: () async -> Void
    @State private var busy = false

    var body: some View {
        if alive {
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    orderBtn("全军补员", glyph: .military, tone: Theme.jade) { send("reinforceAll", ok: "已为缺编军队补员") }
                    orderBtn("回防都城", glyph: .command, tone: Theme.ink) { send("recall", ok: "已下令全军回防") }
                    orderBtn("全军交AI", glyph: .polity, tone: Theme.ink) { send("releaseAll", ok: "已全部交还 AI") }
                    orderBtn("下水新舰", glyph: .views, tone: Theme.seal) { send("launchFleet", ok: "新舰队已下水成军") }
                }
                Button {
                    GameFeel.shared.tap()
                    onPlaceArmy()
                } label: {
                    HStack(spacing: 6) {
                        InkIcon(glyph: .military, size: 16, weight: 1.85, accent: Theme.seal.opacity(0.28))
                        Text("在地图上点划放置新军").font(Theme.body)
                    }
                    .foregroundStyle(Theme.seal)
                    .frame(maxWidth: .infinity).frame(height: 40)
                    .background(Theme.seal.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Theme.seal.opacity(0.32), lineWidth: 1))
                }
                .buttonStyle(PressStyle())
            }
            .padding(.horizontal, Theme.Layout.pageInset)
        }
    }

    private func orderBtn(_ title: String, glyph: InkGlyph, tone: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                InkIcon(glyph: glyph, size: 15, weight: 1.75, accent: tone.opacity(0.24)).foregroundStyle(tone)
                Text(title).font(Theme.caption).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity).frame(height: 44)
            .background(Theme.paper2.opacity(0.88), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Theme.ink.opacity(0.16), lineWidth: 0.9))
            .opacity(busy ? 0.55 : 1)
        }
        .buttonStyle(PressStyle())
        .disabled(busy)
    }

    private func send(_ kind: String, ok: String) {
        guard !busy else { return }
        busy = true
        Task {
            let err = await model.edit("nationMilitaryOrder", ["n": nation, "kind": kind])
            await onReload()
            onToast(err ?? ok)
            GameFeel.shared.notify(err == nil ? .success : .error)
            busy = false
        }
    }
}

/// 换届择贤／禅位择君弹窗：严格按政体适配称谓，共和政体不出现禅位与宗室字样。
struct EnthroneSheet: View {
    @ObservedObject var model: GameModel
    let nation: Int
    let stateName: String
    var culture: String? = nil
    var polity: String? = nil
    var style: String? = nil
    let onPicked: (Int, String) -> Void
    @State private var candidates: [NationInfo.Person] = []
    @State private var loaded = false
    @State private var confirm: NationInfo.Person?

    private var lex: LocalizationEngine.Lexicon {
        LocalizationEngine.lexicon(culture: culture, polity: polity, style: style)
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                SheetHeader(title: lex.successionAction, subtitle: "\(stateName) · 择一在世成年贤能出任\(lex.leaderTitle)", seal: "政")
                Group2 {
                    if !loaded {
                        InkBusy(text: "遴选人选……").frame(maxWidth: 200).frame(maxWidth: .infinity).padding(24)
                    } else if candidates.isEmpty {
                        Row(label: "人选", value: "本国暂无其他年满十六岁的在世人选")
                    } else {
                        ForEach(Array(candidates.enumerated()), id: \.offset) { idx, p in
                            Button { confirm = p } label: {
                                HStack(spacing: 10) {
                                    Text(ChineseNumeral.of(idx + 1)).font(Theme.label).foregroundStyle(Theme.seal).frame(width: 22)
                                    VStack(alignment: .leading, spacing: 3) {
                                        HStack(spacing: 6) {
                                            Text(p.name).font(Theme.section).foregroundStyle(Theme.ink).lineLimit(1)
                                            PaperTag(text: p.role, color: idx == 0 ? Theme.seal : Theme.ink2, size: 11)
                                            Text("\(p.female ? "女" : "男") · \(Int(p.age))岁").font(Theme.caption).foregroundStyle(Theme.ink2)
                                        }
                                        if p.skills.count == 4 {
                                            Text("魅\(Int(p.skills[0])) · 军\(Int(p.skills[1])) · 外\(Int(p.skills[2])) · 政\(Int(p.skills[3]))")
                                                .font(Theme.caption).foregroundStyle(Theme.ink2).monospacedDigit()
                                        }
                                    }
                                    Spacer(minLength: 4)
                                    InkIcon(glyph: .crown, size: 14, weight: 1.75).foregroundStyle(Theme.seal)
                                }
                                .padding(.horizontal, 14).padding(.vertical, 9).contentShape(Rectangle())
                            }
                            .buttonStyle(.giltRow)
                            if idx < candidates.count - 1 { Divider2() }
                        }
                    }
                }
                .padding(.horizontal, Theme.Layout.pageInset)
            }
            .padding(.bottom, 24)
        }
        .task {
            candidates = await model.throneCandidates(nation)
            loaded = true
        }
        .confirmationDialog(confirm.map { "推举\($0.name)出任\(lex.leaderTitle)？" } ?? "", isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } }), titleVisibility: .visible) {
            if let p = confirm, let id = p.id {
                Button("即刻\(lex.successionAction)", role: .destructive) {
                    confirm = nil
                    onPicked(id, p.name)
                }
            }
            Button("取消", role: .cancel) { confirm = nil }
        } message: {
            Text(lex.isRepublican ? "现任\(lex.leaderTitle)将和平卸任，所选人选即刻宣誓就任新一任国家元首。" : "原\(lex.leaderTitle)将和平卸任，所选人物成为新任\(lex.leaderTitle)。")
        }
    }
}
