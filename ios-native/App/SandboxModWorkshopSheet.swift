import SwiftUI
import LieguojiCore

/// v38.6.4 沙盘整活与 MOD 工坊总台（将 v38.6.1–v38.6.2 第四战役全部底层能力以克制宣纸古籍美学呈现）：
/// 1. 御笔天命（宣战 / 停火割地 / 会盟 / 吞并 / 册封傀儡 / 天灾降临）；
/// 2. 自定兵种与思潮（4 套 6 槽兵种预设 + 12 类意识形态一键覆写）；
/// 3. 行省大区（战区自动分区 + 实时人口/兵力/连通性统计）；
/// 4. 文化 MOD 包（齿孔邮票典藏卡：「百家姓氏大乱斗」「诸侯春秋争霸」「星辉奇幻纪元」+ 导演镜聚光 + 编年史导出）。
struct SandboxModWorkshopSheet: View {
    @ObservedObject var model: GameModel
    @ObservedObject var controller: MapController
    let say: (String) -> Void
    let close: () -> Void

    @State private var tab: String = "god"
    @State private var nationAIdx: Int = 0
    @State private var nationBIdx: Int = 1
    @State private var disaster: GodPowersEngine.DisasterKind = .drought
    @State private var selectedIdeology: IdeologySystem.Ideology = .absolutism
    @State private var districts: [DistrictTopology.DistrictStats] = []
    @State private var busy = false
    @State private var confirmAnnex = false
    @State private var exported: ExportFile? = nil
    @State private var directorSpot: DirectorCameraEngine.SpotlightTarget? = nil
    @State private var activeTerrainRecipeId: String? = ContentPackRuntime.activeTerrainRecipe()?.packId

    // v38.6.8 单槽兵种内联编辑器状态
    @State private var unitSlot: Int = 0
    @State private var unitName: String = "玄甲铁骑"
    @State private var unitRole: UnitKinds.Role = .heavy
    @State private var unitPower: Double = 1.45
    @State private var unitSpeed: Double = 1.20
    @State private var unitWeight: Double = 25
    @State private var unitSiege: Double = 0.10

    // v38.6.8 自定义国家精神创建器状态
    @State private var spiritName: String = "天命维新"
    @State private var spiritBadge: String = "新"
    @State private var spiritCategory: NationalSpirits.Category = .military
    @State private var spiritAttack: Double = 10
    @State private var spiritDefense: Double = 5
    @State private var spiritICPct: Double = 10
    @State private var spiritTaxPct: Double = 5
    @State private var spiritDays: Int = 0

    private static let unitRoleChoices: [(role: UnitKinds.Role, label: String)] = [
        (.infantry, "步兵"), (.spear, "枪兵"), (.shield, "盾兵"), (.archer, "弓兵"), (.crossbow, "弩炮"),
        (.cavalry, "轻骑"), (.heavy, "重骑"), (.horseArcher, "骑射"), (.elite, "精锐"), (.elephant, "战象"),
    ]

    private static let spiritCategoryChoices: [(cat: NationalSpirits.Category, label: String)] = [
        (.military, "军事"), (.political, "国政"), (.economy, "经济"), (.logistics, "后勤"), (.crisis, "危局"),
    ]

    private static let spiritDurationChoices: [(days: Int, label: String)] = [
        (0, "永久"), (365, "1年"), (1095, "3年"), (1825, "5年"),
    ]

    private var aliveIndices: [Int] {
        guard let map = model.map, let state = model.state else { return [] }
        return state.nations.indices
            .filter { $0 < map.meta.nations.count && state.nations[$0].alive }
            .sorted { state.nations[$0].provinces > state.nations[$1].provinces }
    }

    private func nationName(_ idx: Int) -> String {
        guard let map = model.map, map.meta.nations.indices.contains(idx) else { return "未知" }
        return MapLayers.stateLabel(map.meta.nations[idx].name, full: false)
    }

    private func nationId(_ idx: Int) -> String? {
        guard let map = model.map, map.meta.nations.indices.contains(idx) else { return nil }
        return map.meta.nations[idx].id
    }

    private func nationColor(_ idx: Int) -> Color {
        guard let map = model.map, map.meta.nations.indices.contains(idx) else { return Theme.ink2 }
        return Names.color(map.meta.nations[idx].color)
    }

    private func syncDefaultNations() {
        let alive = aliveIndices
        guard !alive.isEmpty else { return }
        if !alive.contains(nationAIdx) { nationAIdx = alive[0] }
        if !alive.contains(nationBIdx) || nationBIdx == nationAIdx {
            nationBIdx = alive.first(where: { $0 != nationAIdx }) ?? alive[0]
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                SheetHeader(title: "天命工坊", subtitle: "御笔天命 · 兵制思潮 · 战区划分 · 典藏名录", seal: "御")
                ChipPicker(
                    items: [("god", "天命"), ("units", "编制"), ("districts", "战区"), ("mods", "典藏")],
                    selection: $tab
                )
                .padding(.horizontal, Theme.Layout.pageInset)

                switch tab {
                case "units":
                    unitsAndIdeologySection
                case "districts":
                    districtsSection
                case "mods":
                    modsAndExportSection
                default:
                    godPowersSection
                }
            }
            .padding(.bottom, 32)
            .animation(Motion.fade, value: tab)
        }
        .onAppear {
            syncDefaultNations()
            Task { districts = await model.native.districtStats() }
        }
        .sheet(item: $exported) { file in
            ShareSheet(items: [file.url])
        }
        .gameDialog(
            isPresented: $confirmAnnex,
            title: "确认将「\(nationName(nationBIdx))」全部疆土并入「\(nationName(nationAIdx))」？",
            seal: "命",
            actions: {
                [
                    .destructive("确认整国吞并") {
                        guard let a = nationId(nationAIdx), let b = nationId(nationBIdx) else { return }
                        Task { await runGodAction { await model.native.godAnnexNation(annexer: a, victim: b) } }
                    }
                ]
            }
        )
    }

    // MARK: - 1. 御笔天命

    @ViewBuilder
    private var godPowersSection: some View {
        let alive = aliveIndices
        if alive.isEmpty {
            Text("当前暂无存续国家可调度。").font(Theme.body).foregroundStyle(Theme.ink2).padding(.horizontal, Theme.Layout.pageInset)
        } else {
            SectionLabel("选择当事两国")
            Group2 {
                VStack(alignment: .leading, spacing: 10) {
                    nationStrip(label: "主方（甲）", alive: alive, selection: $nationAIdx)
                    EditorialDivider()
                    nationStrip(label: "对方（乙）", alive: alive, selection: $nationBIdx)
                }
                .padding(GiltTokens.Space.cardPadding)
            }
            .padding(.horizontal, Theme.Layout.pageInset)

            SectionLabel("外交与疆域敕令")
            let same = (nationAIdx == nationBIdx)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                godActionTile(title: "敕令宣战", note: "\(nationName(nationAIdx)) 伐 \(nationName(nationBIdx))", icon: .war, accent: true, disabled: busy || same) {
                    guard let a = nationId(nationAIdx), let b = nationId(nationBIdx) else { return }
                    await runGodAction { await model.native.godForceWar(attacker: a, defender: b) }
                }
                godActionTile(title: "停火割地", note: "按实控线即刻议和", icon: .peace, accent: false, disabled: busy || same) {
                    guard let a = nationId(nationAIdx), let b = nationId(nationBIdx) else { return }
                    await runGodAction { await model.native.godForcePeace(nationA: a, nationB: b, keepOccupied: true) }
                }
                godActionTile(title: "敕封会盟", note: "两国缔结同盟协防", icon: .alliance, accent: false, disabled: busy || same) {
                    guard let a = nationId(nationAIdx), let b = nationId(nationBIdx) else { return }
                    await runGodAction { await model.native.godForceAlliance(nationA: a, nationB: b) }
                }
                godActionTile(title: "册封傀儡", note: "\(nationName(nationBIdx)) 称臣纳贡", icon: .userCheck, accent: false, disabled: busy || same) {
                    guard let a = nationId(nationAIdx), let b = nationId(nationBIdx) else { return }
                    await runGodAction { await model.native.godInstallPuppet(overlord: a, vassal: b, tributeRate: 0.18) }
                }
            }
            .padding(.horizontal, Theme.Layout.pageInset)

            godActionTile(title: "整国吞并", note: "将 \(nationName(nationBIdx)) 全部疆土并入 \(nationName(nationAIdx))（二次确认）", icon: .crown, accent: true, disabled: busy || same) {
                confirmAnnex = true
            }
            .padding(.horizontal, Theme.Layout.pageInset)

            SectionLabel("天象与灾异降临")
            Group2 {
                VStack(alignment: .leading, spacing: 10) {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                        ForEach(GodPowersEngine.DisasterKind.allCases) { kind in
                            let on = (disaster == kind)
                            Button {
                                GameFeel.shared.tap()
                                withAnimation(Motion.tap) { disaster = kind }
                            } label: {
                                Text(kind.label)
                                    .font(Theme.caption)
                                    .foregroundStyle(on ? Theme.tealInk : Theme.ink2)
                                    .frame(maxWidth: .infinity, minHeight: 36)
                                    .background(
                                        on ? Theme.mark : Theme.wash.opacity(0.55),
                                        in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous)
                                            .strokeBorder(on ? Theme.goldRim : Theme.hairline, lineWidth: 0.75)
                                    )
                                    .frame(minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(PressStyle())
                        }
                    }
                    EditorialInkButton(
                        title: "在\(nationName(nationAIdx))境降下「\(disaster.label)」",
                        consequence: disaster == .iceAge ? "波及全域" : "持续 6 月",
                        icon: .cloudRain,
                        disabled: busy
                    ) {
                        Task {
                            let centerProvId: String? = {
                                guard disaster != .iceAge, let map = model.map,
                                      map.meta.nations.indices.contains(nationAIdx) else { return nil }
                                let capIdx = map.meta.nations[nationAIdx].capital
                                if map.meta.cities.indices.contains(capIdx) {
                                    let pIdx = map.meta.cities[capIdx].province
                                    if map.meta.provinces.indices.contains(pIdx) { return map.meta.provinces[pIdx].id }
                                }
                                return map.meta.provinces.first?.id
                            }()
                            await runGodAction {
                                await model.native.godTriggerDisaster(disaster, centerProvinceId: centerProvId, radius: 1, months: 6)
                            }
                        }
                    }
                }
                .padding(GiltTokens.Space.cardPadding)
            }
            .padding(.horizontal, Theme.Layout.pageInset)
        }
    }

    // MARK: - 2. 自定义 6 槽兵种与 12 类意识形态

    @ViewBuilder
    private var unitsAndIdeologySection: some View {
        let alive = aliveIndices
        if !alive.isEmpty {
            Group2 {
                VStack(alignment: .leading, spacing: 8) {
                    nationStrip(label: "目标国家", alive: alive, selection: $nationAIdx)
                }
                .padding(GiltTokens.Space.cardPadding)
            }
            .padding(.horizontal, Theme.Layout.pageInset)
        }

        SectionLabel("六槽兵种编制预设（一键套用）")
        VStack(spacing: 10) {
            ForEach(CustomUnitTemplates.builtInPresets) { preset in
                StampNotchCard {
                    HStack(alignment: .center, spacing: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(preset.title).font(Theme.serif(15.5)).foregroundStyle(Theme.ink)
                                PaperTag(text: "\(preset.slots.count) 槽", color: Theme.gold, size: 10)
                            }
                            Text(preset.subtitle).font(Theme.caption).foregroundStyle(Theme.ink2).lineLimit(1)
                            HStack(spacing: 4) {
                                ForEach(preset.slots.prefix(4)) { slot in
                                    Text(slot.name)
                                        .font(Theme.sans(10))
                                        .foregroundStyle(Theme.ink)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Theme.wash.opacity(0.7), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                                }
                            }
                        }
                        Spacer(minLength: 4)
                        EditorialTactileButton(title: "套用", icon: .shieldStar, accent: true, compact: true, disabled: busy || alive.isEmpty) {
                            guard let nid = nationId(nationAIdx) else { return }
                            Task {
                                busy = true
                                let scope = CustomUnitTemplates.nationScope(nid)
                                let ok = await model.native.applyCustomUnitPreset(scope: scope, presetId: preset.id)
                                if ok { await model.refreshLiveStateAfterSandboxEdit() }
                                busy = false
                                GameFeel.shared.notify(ok ? .success : .error)
                                say(ok ? "已为「\(nationName(nationAIdx))」换装「\(preset.title)」" : "套用失败")
                            }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, Theme.Layout.pageInset)

        SectionLabel("单槽兵种精调（自定军团）")
        Group2 {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 5) {
                    ForEach(0..<CustomUnitTemplates.maxSlotsPerScope, id: \.self) { s in
                        let on = (unitSlot == s)
                        Button {
                            GameFeel.shared.tap()
                            withAnimation(Motion.tap) { unitSlot = s }
                        } label: {
                            Text("槽\(s + 1)")
                                .font(Theme.numeral(11.2))
                                .foregroundStyle(on ? Theme.tealInk : Theme.ink2)
                                .frame(maxWidth: .infinity, minHeight: 36)
                                .background(on ? Theme.mark : Theme.wash.opacity(0.55), in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous).strokeBorder(on ? Theme.goldRim : Theme.hairline, lineWidth: 0.75))
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(PressStyle())
                    }
                }

                HStack(spacing: 8) {
                    Text("番号").font(Theme.caption).foregroundStyle(Theme.ink2).frame(width: 32, alignment: .leading)
                    TextField("如：玄甲铁骑", text: $unitName)
                        .font(Theme.body)
                        .foregroundStyle(Theme.ink)
                        .padding(.horizontal, 12)
                        .frame(height: 38)
                        .background(Theme.wash.opacity(0.5), in: RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.75))
                }

                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 5), spacing: 6) {
                    ForEach(Self.unitRoleChoices, id: \.role.rawValue) { item in
                        let on = (unitRole == item.role)
                        Button {
                            GameFeel.shared.tap()
                            withAnimation(Motion.tap) { unitRole = item.role }
                        } label: {
                            Text(item.label)
                                .font(Theme.sans(10.8))
                                .foregroundStyle(on ? Theme.tealInk : Theme.ink2)
                                .frame(maxWidth: .infinity, minHeight: 36)
                                .background(on ? Theme.mark : Theme.wash.opacity(0.50), in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous).strokeBorder(on ? Theme.goldRim : Theme.hairline, lineWidth: 0.75))
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(PressStyle())
                    }
                }

                sliderRow(label: "战力倍率", valueText: String(format: "×%.2f", unitPower), value: $unitPower, range: 0.50...3.00, step: 0.05)
                sliderRow(label: "行军移速", valueText: String(format: "×%.2f", unitSpeed), value: $unitSpeed, range: 0.50...2.20, step: 0.05)
                sliderRow(label: "征募权重", valueText: "\(Int(unitWeight.rounded()))%", value: $unitWeight, range: 0...100, step: 5)
                sliderRow(label: "破城加成", valueText: "\(unitSiege >= 0 ? "+" : "")\(Int((unitSiege * 100).rounded()))%", value: $unitSiege, range: -0.25...0.55, step: 0.05)

                EditorialTactileButton(title: "写入「\(nationName(nationAIdx))」第 \(unitSlot + 1) 槽兵种", icon: .edit, accent: true, fullWidth: true, disabled: busy || alive.isEmpty) {
                    guard let nid = nationId(nationAIdx) else { return }
                    let trimmed = unitName.trimmingCharacters(in: .whitespacesAndNewlines)
                    let finalName = trimmed.isEmpty ? "自定军团\(unitSlot + 1)" : String(trimmed.prefix(18))
                    let tpl = CustomUnitTemplates.SlotTemplate(
                        id: "u-\(nid)-s\(unitSlot)",
                        slot: unitSlot,
                        name: finalName,
                        role: unitRole,
                        power: unitPower,
                        speed: unitSpeed,
                        weight: Int(unitWeight.rounded()),
                        colorHex: "#A83226",
                        plainBonus: 0,
                        mountainBonus: 0,
                        forestBonus: 0,
                        siegeBonus: unitSiege,
                        note: "工坊自定编制"
                    )
                    Task {
                        busy = true
                        let ok = await model.native.upsertCustomUnitTemplate(scope: CustomUnitTemplates.nationScope(nid), template: tpl)
                        if ok { await model.refreshLiveStateAfterSandboxEdit() }
                        busy = false
                        GameFeel.shared.notify(ok ? .success : .error)
                        say(ok ? "已写入「\(finalName)」至 \(nationName(nationAIdx)) 第 \(unitSlot + 1) 槽" : "写入兵种失败")
                    }
                }
            }
            .padding(GiltTokens.Space.cardPadding)
        }
        .padding(.horizontal, Theme.Layout.pageInset)

        SectionLabel("自创国家精神（即刻敕封）")
        Group2 {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    TextField("精神名称", text: $spiritName)
                        .font(Theme.body)
                        .foregroundStyle(Theme.ink)
                        .padding(.horizontal, 12)
                        .frame(height: 38)
                        .background(Theme.wash.opacity(0.5), in: RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.75))
                    TextField("印", text: $spiritBadge)
                        .font(Theme.serif(14))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(Theme.seal)
                        .frame(width: 46, height: 38)
                        .background(Theme.seal.opacity(0.08), in: RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous).strokeBorder(Theme.seal.opacity(0.4), lineWidth: 0.75))
                }

                HStack(spacing: 6) {
                    ForEach(Self.spiritCategoryChoices, id: \.cat.rawValue) { item in
                        let on = (spiritCategory == item.cat)
                        Button {
                            GameFeel.shared.tap()
                            withAnimation(Motion.tap) { spiritCategory = item.cat }
                        } label: {
                            Text(item.label)
                                .font(Theme.sans(10.8))
                                .foregroundStyle(on ? Theme.tealInk : Theme.ink2)
                                .frame(maxWidth: .infinity, minHeight: 36)
                                .background(on ? Theme.mark : Theme.wash.opacity(0.50), in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous).strokeBorder(on ? Theme.goldRim : Theme.hairline, lineWidth: 0.75))
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(PressStyle())
                    }
                }

                sliderRow(label: "陆军进攻", valueText: "\(spiritAttack >= 0 ? "+" : "")\(Int(spiritAttack.rounded()))%", value: $spiritAttack, range: -25...35, step: 5)
                sliderRow(label: "陆军防御", valueText: "\(spiritDefense >= 0 ? "+" : "")\(Int(spiritDefense.rounded()))%", value: $spiritDefense, range: -25...35, step: 5)
                sliderRow(label: "工业产能", valueText: "\(spiritICPct >= 0 ? "+" : "")\(Int(spiritICPct.rounded()))%", value: $spiritICPct, range: -20...40, step: 5)
                sliderRow(label: "财政岁入", valueText: "\(spiritTaxPct >= 0 ? "+" : "")\(Int(spiritTaxPct.rounded()))%", value: $spiritTaxPct, range: -20...40, step: 5)

                HStack(spacing: 6) {
                    Text("期限").font(Theme.caption).foregroundStyle(Theme.ink2).frame(width: 32, alignment: .leading)
                    ForEach(Self.spiritDurationChoices, id: \.days) { item in
                        let on = (spiritDays == item.days)
                        Button {
                            GameFeel.shared.tap()
                            withAnimation(Motion.tap) { spiritDays = item.days }
                        } label: {
                            Text(item.label)
                                .font(Theme.sans(10.8))
                                .foregroundStyle(on ? Theme.onSemanticFill : Theme.ink2)
                                .frame(maxWidth: .infinity, minHeight: 36)
                                .background(on ? Theme.jade : Theme.wash.opacity(0.5), in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous).strokeBorder(on ? Color.clear : Theme.hairline, lineWidth: 0.75))
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(PressStyle())
                    }
                }

                EditorialTactileButton(title: "敕封予「\(nationName(nationAIdx))」", icon: .sparkle, solid: true, fullWidth: true, disabled: busy || alive.isEmpty) {
                    guard let nid = nationId(nationAIdx) else { return }
                    let trimmed = spiritName.trimmingCharacters(in: .whitespacesAndNewlines)
                    let finalTitle = trimmed.isEmpty ? "御赐国策" : String(trimmed.prefix(16))
                    let rawBadge = spiritBadge.trimmingCharacters(in: .whitespacesAndNewlines)
                    let finalBadge = rawBadge.isEmpty ? String(finalTitle.prefix(1)) : String(rawBadge.prefix(1))
                    let totalScore = spiritAttack + spiritDefense + spiritICPct + spiritTaxPct
                    let spec = NationalSpirits.Spec(
                        id: "custom-\(nid)-\(Int(Date().timeIntervalSince1970))",
                        name: finalTitle,
                        badge: finalBadge,
                        category: spiritCategory,
                        isNegative: spiritCategory == .crisis || totalScore < 0,
                        description: "工坊自创国家精神，随当前世界存档持久保存。",
                        attackPct: spiritAttack,
                        defensePct: spiritDefense,
                        icMult: 1.0 + spiritICPct / 100.0,
                        taxMult: 1.0 + spiritTaxPct / 100.0
                    )
                    Task {
                        busy = true
                        let ok = await model.native.registerAndGrantCustomSpirit(nationId: nid, spec: spec, durationDays: spiritDays)
                        if ok { await model.refreshLiveStateAfterSandboxEdit() }
                        busy = false
                        GameFeel.shared.notify(ok ? .success : .error)
                        say(ok ? "已为「\(nationName(nationAIdx))」敕封「\(finalTitle)」" : "敕封失败")
                    }
                }
            }
            .padding(GiltTokens.Space.cardPadding)
        }
        .padding(.horizontal, Theme.Layout.pageInset)

        SectionLabel("十二类意识形态覆写")
        Group2 {
            VStack(alignment: .leading, spacing: 10) {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                    ForEach(IdeologySystem.Ideology.allCases, id: \.rawValue) { ideo in
                        let on = (selectedIdeology == ideo)
                        Button {
                            GameFeel.shared.tap()
                            withAnimation(Motion.tap) { selectedIdeology = ideo }
                        } label: {
                            HStack(spacing: 4) {
                                Circle()
                                    .fill(Names.color(ideo.colorHex))
                                    .frame(width: 6, height: 6)
                                Text(ideo.label)
                                    .font(Theme.sans(11))
                                    .foregroundStyle(on ? Theme.tealInk : Theme.ink)
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity, minHeight: 36)
                            .padding(.horizontal, 6)
                            .background(
                                on ? Theme.mark : Theme.wash.opacity(0.48),
                                in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous)
                                    .strokeBorder(on ? Theme.goldRim : Theme.hairline, lineWidth: 0.75)
                            )
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(PressStyle())
                    }
                }
                Text(selectedIdeology.summary).font(Theme.caption).foregroundStyle(Theme.ink2)
                EditorialTactileButton(title: "设为「\(nationName(nationAIdx))」现行思潮", icon: .sealCheck, solid: true, fullWidth: true, disabled: busy || alive.isEmpty) {
                    guard let nid = nationId(nationAIdx) else { return }
                    Task {
                        busy = true
                        let ok = await model.native.setNationIdeology(nationId: nid, ideology: selectedIdeology)
                        if ok { await model.refreshLiveStateAfterSandboxEdit() }
                        busy = false
                        GameFeel.shared.notify(ok ? .success : .error)
                        say(ok ? "「\(nationName(nationAIdx))」思潮已改为「\(selectedIdeology.label)」" : "设置失败")
                    }
                }
            }
            .padding(GiltTokens.Space.cardPadding)
        }
        .padding(.horizontal, Theme.Layout.pageInset)
    }

    // MARK: - 3. 行省大区与战区编组

    @ViewBuilder
    private var districtsSection: some View {
        let alive = aliveIndices
        if !alive.isEmpty {
            Group2 {
                VStack(alignment: .leading, spacing: 10) {
                    nationStrip(label: "划分目标", alive: alive, selection: $nationAIdx)
                    EditorialInkButton(title: "一键自动划分「\(nationName(nationAIdx))」战区大区", consequence: "最多 4 区", icon: .region, disabled: busy) {
                        guard let nid = nationId(nationAIdx) else { return }
                        Task {
                            busy = true
                            let created = await model.native.autoPartitionDistricts(nationId: nid, maxDistricts: 4)
                            districts = await model.native.districtStats()
                            busy = false
                            GameFeel.shared.notify(created.isEmpty ? .warning : .success)
                            say(created.isEmpty ? "该国疆域过小，无需分区" : "已为「\(nationName(nationAIdx))」划定 \(created.count) 个战区大区")
                        }
                    }
                }
                .padding(GiltTokens.Space.cardPadding)
            }
            .padding(.horizontal, Theme.Layout.pageInset)
        }

        SectionLabel("现存行省大区（\(districts.count)）")
        if districts.isEmpty {
            Text("尚未划定行省大区。点击上方按钮即可按地理聚类自动编组战区。")
                .font(Theme.caption)
                .foregroundStyle(Theme.ink2)
                .padding(.horizontal, Theme.Layout.pageInset)
        } else {
            Group2 {
                VStack(spacing: 0) {
                    ForEach(Array(districts.enumerated()), id: \.element.districtId) { idx, d in
                        if idx > 0 {
                            Rectangle()
                                .fill(Theme.hairline)
                                .frame(height: 0.75)
                                .padding(.horizontal, GiltTokens.Space.cardPadding)
                        }
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    PhosphorIcon(glyph: .flagPennant, size: 15, weight: .light).foregroundStyle(Theme.ink2)
                                    Text(d.name).font(Theme.serif(15)).foregroundStyle(Theme.ink)
                                    PaperTag(text: d.isContiguous ? "连通" : "飞地", color: d.isContiguous ? Theme.jade : Theme.gold, size: 9.5)
                                }
                                HStack(spacing: 8) {
                                    EditorialValueText("\(d.provinceCount)州", size: 12.2, color: Theme.ink2)
                                    Text("·").font(Theme.caption).foregroundStyle(Theme.ink2)
                                    EditorialValueText("人口 \(Names.wan(d.totalPopulation))", size: 12.2, color: Theme.ink2)
                                    Text("·").font(Theme.caption).foregroundStyle(Theme.ink2)
                                    EditorialValueText("驻军 \(Names.wan(d.stationedTroops))", size: 12.2, color: Theme.ink2)
                                }
                            }
                            Spacer(minLength: 4)
                        }
                        .padding(.horizontal, GiltTokens.Space.cardPadding)
                        .padding(.vertical, 12)
                    }
                }
            }
            .padding(.horizontal, Theme.Layout.pageInset)
        }
    }

    // MARK: - 4. 文化命名 MOD 包、导演镜与年表导出

    @ViewBuilder
    private var modsAndExportSection: some View {
        SectionLabel("风土名录")
        VStack(spacing: 10) {
            ForEach(CultureModPack.builtInPresets, id: \.packId) { pack in
                StampNotchCard {
                    VStack(alignment: .leading, spacing: 7) {
                        HStack(spacing: 6) {
                            Text(pack.title).font(Theme.serif(15.5)).foregroundStyle(Theme.ink)
                            PaperTag(text: "v\(pack.version)", color: Theme.jade, size: 9.5)
                            Spacer()
                            EditorialTactileButton(title: "启用名录", icon: .books, accent: true, compact: true, disabled: busy) {
                                Task {
                                    busy = true
                                    let res = await model.native.applyCultureModPack(pack, seed: "world-\(model.state?.day ?? 1)")
                                    if res != nil { await model.refreshLiveStateAfterSandboxEdit() }
                                    busy = false
                                    if let r = res {
                                        GameFeel.shared.notify(.success)
                                        say("已套用「\(pack.title)」：重命名 \(r.renamedNations) 国，载入 \(r.installedSpirits) 项精神")
                                    } else {
                                        GameFeel.shared.notify(.error)
                                        say("套用失败")
                                    }
                                }
                            }
                        }
                        Text(pack.description)
                            .font(Theme.caption)
                            .foregroundStyle(Theme.ink2)
                            .lineLimit(2)
                    }
                }
            }
        }
        .padding(.horizontal, Theme.Layout.pageInset)

        SectionLabel("山河配方")
        VStack(spacing: 10) {
            ForEach(TerrainRecipePack.builtInPresets) { recipe in
                let isActive = (activeTerrainRecipeId == recipe.packId)
                StampNotchCard {
                    VStack(alignment: .leading, spacing: 7) {
                        HStack(spacing: 6) {
                            Text(recipe.title).font(Theme.serif(15.2)).foregroundStyle(Theme.ink)
                            PaperTag(text: "\(recipe.erosionIterations)轮冲刷", color: isActive ? Theme.tealInk : Theme.jade, size: 9.5)
                            Spacer()
                            EditorialTactileButton(title: isActive ? "已启用" : "启用配方", icon: isActive ? .check : .mountains, accent: !isActive, compact: true, disabled: busy) {
                                if isActive {
                                    ContentPackRuntime.setActiveTerrainRecipe(nil)
                                    activeTerrainRecipeId = nil
                                    GameFeel.shared.tap()
                                    say("已恢复默认水文雕谷参数")
                                } else if let encoded = try? recipe.encodeLGCP(compress: true) {
                                    let res = ContentPackRuntime.installModPack(encoded)
                                    if res.ok {
                                        ContentPackRuntime.setActiveTerrainRecipe(recipe)
                                        activeTerrainRecipeId = recipe.packId
                                        GameFeel.shared.notify(.success)
                                        say("已启用「\(recipe.title)」，在地图编辑器点击「水文雕谷」即刻生效")
                                    } else {
                                        GameFeel.shared.notify(.error)
                                        say(res.reason)
                                    }
                                }
                            }
                        }
                        Text(recipe.description)
                            .font(Theme.caption)
                            .foregroundStyle(Theme.ink2)
                            .lineLimit(2)
                    }
                }
            }
        }
        .padding(.horizontal, Theme.Layout.pageInset)

        SectionLabel("国运律令")
        VStack(spacing: 10) {
            let alive = aliveIndices
            if !alive.isEmpty {
                Group2 {
                    VStack(alignment: .leading, spacing: 6) {
                        nationStrip(label: "敕封目标", alive: alive, selection: $nationAIdx)
                    }
                    .padding(GiltTokens.Space.cardPadding)
                }
            }
            ForEach(ModifierModPack.builtInPresets) { pack in
                StampNotchCard {
                    VStack(alignment: .leading, spacing: 7) {
                        HStack(spacing: 6) {
                            Text(pack.title).font(Theme.serif(15.2)).foregroundStyle(Theme.ink)
                            PaperTag(text: pack.durationDays > 0 ? "\(pack.durationDays / 365)年" : "常驻", color: Theme.jade, size: 9.5)
                            Spacer()
                            EditorialTactileButton(title: "颁行律令", icon: .sealCheck, accent: true, compact: true, disabled: busy || alive.isEmpty) {
                                guard let nid = nationId(nationAIdx),
                                      let encoded = try? pack.encodeLGCP(compress: true) else { return }
                                Task {
                                    busy = true
                                    let res = ContentPackRuntime.installModPack(encoded)
                                    var granted = 0
                                    if res.ok {
                                        for sp in pack.spirits {
                                            if await model.native.registerAndGrantCustomSpirit(nationId: nid, spec: sp, durationDays: pack.durationDays) {
                                                granted += 1
                                            }
                                        }
                                        if granted > 0 { await model.refreshLiveStateAfterSandboxEdit() }
                                    }
                                    busy = false
                                    if res.ok && granted > 0 {
                                        GameFeel.shared.notify(.success)
                                        say("已为「\(nationName(nationAIdx))」载入「\(pack.title)」（\(granted) 项生效）")
                                    } else {
                                        GameFeel.shared.notify(.error)
                                        say(res.ok ? "敕封失败" : res.reason)
                                    }
                                }
                            }
                        }
                        Text(pack.description)
                            .font(Theme.caption)
                            .foregroundStyle(Theme.ink2)
                            .lineLimit(2)
                    }
                }
            }
        }
        .padding(.horizontal, Theme.Layout.pageInset)

        SectionLabel("史官导演镜")
        Group2 {
            VStack(alignment: .leading, spacing: 10) {
                PaperSwitch(title: "观战自动巡弋镜头", on: $controller.play.directorCruise)
                EditorialTactileButton(title: "立刻聚焦当前最热战区", icon: .filmSlate, accent: false, fullWidth: true, disabled: busy) {
                    Task {
                        let spot = await model.native.evaluateDirectorSpotlight(mode: .warSpotlight, followedNationId: nil, previous: directorSpot)
                        directorSpot = spot
                        if let s = spot {
                            if let pid = s.provinceId, let map = model.map,
                               let pIdx = map.meta.provinces.firstIndex(where: { $0.id == pid }) {
                                controller.fly(to: pIdx)
                            } else {
                                controller.showPlace(x: s.x, y: s.y)
                            }
                            say("导演镜：\(s.headline)")
                            close()
                        } else {
                            say("当前天下承平，暂无激战热点")
                        }
                    }
                }
            }
            .padding(GiltTokens.Space.cardPadding)
        }
        .padding(.horizontal, Theme.Layout.pageInset)

        SectionLabel("《列国编年史》长卷导出")
        HStack(spacing: 8) {
            EditorialTactileButton(title: "导出图文卷", icon: .chronicle, accent: true, fullWidth: true) {
                Task {
                    if let md = await model.native.exportChronicleMarkdown(worldTitle: "列国纪", maxEvents: 240) {
                        exportText(md, ext: "md")
                    } else {
                        say("暂无可导出的编年史记录")
                    }
                }
            }
            EditorialTactileButton(title: "导出纯文本", icon: .export, accent: false, fullWidth: true) {
                Task {
                    if let txt = await model.native.exportChroniclePlainText(worldTitle: "列国纪", maxEvents: 240) {
                        exportText(txt, ext: "txt")
                    } else {
                        say("暂无可导出的编年史记录")
                    }
                }
            }
        }
        .padding(.horizontal, Theme.Layout.pageInset)
    }

    // MARK: - Helpers

    private func sliderRow(label: String, valueText: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(Theme.caption)
                .foregroundStyle(Theme.ink2)
                .frame(width: 52, alignment: .leading)
            Slider(value: value, in: range, step: step)
                .tint(Theme.seal)
            Text(valueText)
                .font(Theme.numeral(11.2))
                .foregroundStyle(Theme.ink)
                .frame(width: 44, alignment: .trailing)
        }
    }

    private func nationStrip(label: String, alive: [Int], selection: Binding<Int>) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label).font(Theme.caption).foregroundStyle(Theme.ink2)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(alive.prefix(16), id: \.self) { idx in
                        let on = (selection.wrappedValue == idx)
                        Button {
                            GameFeel.shared.tap()
                            withAnimation(Motion.tap) { selection.wrappedValue = idx }
                        } label: {
                            HStack(spacing: 4.5) {
                                Circle()
                                    .fill(nationColor(idx))
                                    .frame(width: 7, height: 7)
                                    .overlay(Circle().stroke(on ? Theme.paperLight.opacity(0.92) : Color.clear, lineWidth: 1.1))
                                Text(nationName(idx))
                                    .font(Theme.caption)
                                    .foregroundStyle(on ? Theme.tealInk : Theme.ink)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 10)
                            .frame(height: 32)
                            .background(on ? Theme.mark : Theme.wash.opacity(0.6), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(PressStyle())
                    }
                }
            }
        }
    }

    private func godActionTile(title: String, note: String, icon: PhosphorGlyph, accent: Bool, disabled: Bool, action: @escaping () async -> Void) -> some View {
        Button {
            GameFeel.shared.tap()
            Task { await action() }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    PhosphorIcon(glyph: icon, size: 15, weight: accent ? .fill : .light)
                        .foregroundStyle(accent ? Theme.seal : Theme.ink)
                    Text(title)
                        .font(Theme.serif(14.5))
                        .foregroundStyle(accent ? Theme.seal : Theme.ink)
                }
                Text(note)
                    .font(Theme.sans(11))
                    .foregroundStyle(Theme.ink2)
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(
                accent ? Theme.seal.opacity(0.065) : Theme.paperLight,
                in: RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous)
                    .strokeBorder(accent ? Theme.seal.opacity(0.36) : Theme.line, lineWidth: 0.75)
            )
            .opacity(disabled ? 0.45 : 1)
        }
        .buttonStyle(PressStyle())
        .disabled(disabled)
    }

    private func runGodAction(_ work: () async -> GodPowersEngine.ActionResult?) async {
        busy = true
        let res = await work()
        if res?.ok == true {
            await model.refreshLiveStateAfterSandboxEdit()
            GameFeel.shared.notify(.success)
        } else {
            GameFeel.shared.notify(.error)
        }
        busy = false
        say(res?.message ?? "当前无法执行该敕令")
    }

    private func exportText(_ content: String, ext: String) {
        let day = model.state?.day ?? 0
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("lieguoji-chronicle-d\(day).\(ext)")
        do {
            try content.write(to: url, atomically: true, encoding: .utf8)
            exported = ExportFile(url: url)
        } catch {
            say("导出失败：\(error.localizedDescription)")
        }
    }
}

/// v38.6.4 / v38.6.9 古籍邮票齿孔典藏卡（纯矢量虚线内框 + 左右半圆纸槽，稳重不晃动、不干扰列表滚动）。
struct StampNotchCard<Content: View>: View {
    let content: () -> Content
    init(@ViewBuilder content: @escaping () -> Content) { self.content = content }

    var body: some View {
        content()
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.paperLight, in: StampTicketShape())
            .overlay(StampTicketShape().stroke(Theme.line, lineWidth: 0.8))
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .stroke(Theme.goldRim.opacity(0.55), style: StrokeStyle(lineWidth: 0.7, dash: [3, 3]))
                    .padding(4)
                    .allowsHitTesting(false)
            )
    }
}

private struct StampTicketShape: Shape {
    func path(in rect: CGRect) -> Path {
        let r: CGFloat = 8
        let notchR: CGFloat = 4.5
        let midY = rect.midY
        var p = Path()
        p.move(to: CGPoint(x: rect.minX + r, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX - r, y: rect.minY))
        p.addArc(center: CGPoint(x: rect.maxX - r, y: rect.minY + r), radius: r, startAngle: .degrees(-90), endAngle: .degrees(0), clockwise: false)
        p.addLine(to: CGPoint(x: rect.maxX, y: midY - notchR))
        p.addArc(center: CGPoint(x: rect.maxX, y: midY), radius: notchR, startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: true)
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - r))
        p.addArc(center: CGPoint(x: rect.maxX - r, y: rect.maxY - r), radius: r, startAngle: .degrees(0), endAngle: .degrees(90), clockwise: false)
        p.addLine(to: CGPoint(x: rect.minX + r, y: rect.maxY))
        p.addArc(center: CGPoint(x: rect.minX + r, y: rect.maxY - r), radius: r, startAngle: .degrees(90), endAngle: .degrees(180), clockwise: false)
        p.addLine(to: CGPoint(x: rect.minX, y: midY + notchR))
        p.addArc(center: CGPoint(x: rect.minX, y: midY), radius: notchR, startAngle: .degrees(90), endAngle: .degrees(-90), clockwise: true)
        p.addLine(to: CGPoint(x: rect.minX, y: rect.minY + r))
        p.addArc(center: CGPoint(x: rect.minX + r, y: rect.minY + r), radius: r, startAngle: .degrees(180), endAngle: .degrees(-90), clockwise: false)
        p.closeSubpath()
        return p
    }
}
