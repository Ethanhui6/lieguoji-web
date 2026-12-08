import SwiftUI
import LieguojiCore

// MARK: - v5.1.0 大战略扩展数据模型（天下奇观 / 霸业使命 / 黄金盛世 / 雇佣兵团）

struct GrandInfoData: Decodable {
    struct WonderRow: Decodable, Identifiable {
        let id: String
        let name: String
        let category: String
        let cost: Int
        let months: Int
        let coastalOnly: Bool
        let effectLine: String
        let flavor: String
        let status: String // "available" | "building" | "done"
        let mine: Bool
        let holderName: String
        let provinceName: String
        let provinceIndex: Int
        let progress: Int
    }
    struct MissionRow: Decodable, Identifiable {
        let id: String
        var tier: Int? = nil
        var minDays: Int? = nil
        let title: String
        let category: String
        let goalText: String
        let rewardText: String
        let current: Int
        let target: Int
        let done: Bool
        let claimed: Bool
        let statusLine: String
    }
    struct HegemonySeatRow: Decodable, Identifiable {
        let id: String
        let title: String
        let buffText: String
        let holderId: String
        let holderName: String
        let mine: Bool
        let contenderName: String
        let contendingMine: Bool
        let claimMonths: Int
        let requiredMonths: Int
        let graceMonths: Int
        let leadPercent: Int
    }
    struct MercRow: Decodable, Identifiable {
        let id: String
        let name: String
        let unit: String
        let troops: Int
        let xp: Int
        let cost: Int
        let note: String
        let cooldownDays: Int
    }
    struct ExpeditionRow: Decodable, Identifiable {
        let id: String
        let name: String
        let regionKind: String
        let cost: Int
        let months: Int
        let rewardLine: String
        let flavor: String
        let provinceIndex: Int
        let provinceName: String
        let status: String // "available" | "exploring" | "done"
        let mine: Bool
        let holderName: String
        let progress: Int
    }

    let gold: Double
    let hasPort: Bool
    let goldenAgeLeft: Int
    let goldenAgeCooldown: Int
    let goldenAgeEligible: Bool
    let goldenAgeRequirement: String
    let wonders: [WonderRow]
    let missions: [MissionRow]
    var hegemonies: [HegemonySeatRow]? = nil
    let mercenaries: [MercRow]
    var expeditions: [ExpeditionRow]? = nil
}

extension GameModel {
    func grandInfo(_ nation: Int) async -> GrandInfoData? {
        await query(GrandInfoData.self) { await self.native.grandInfo(nation) }
    }

    func startWonder(_ nation: Int, wonder: String, province: Int? = nil) async -> String? {
        var args: [String: Any] = ["n": nation, "wonder": wonder]
        if let province { args["province"] = province }
        let err = await edit("startWonder", args)
        if err == nil { GameFeel.shared.scrollOpen() }
        return err
    }

    func claimMission(_ nation: Int, mission: String) async -> String? {
        let err = await edit("claimMission", ["n": nation, "mission": mission])
        if err == nil { GameFeel.shared.notify(.success) }
        return err
    }

    func startGoldenAge(_ nation: Int) async -> String? {
        let err = await edit("startGoldenAge", ["n": nation])
        if err == nil { GameFeel.shared.scrollOpen() }
        return err
    }

    func hireMercenary(_ nation: Int, merc: String) async -> String? {
        let err = await edit("hireMercenary", ["n": nation, "merc": merc])
        if err == nil { GameFeel.shared.orderMarch() }
        return err
    }

    func dispatchExpedition(_ nation: Int, site: String) async -> String? {
        let err = await edit("dispatchExpedition", ["n": nation, "site": site])
        if err == nil { GameFeel.shared.scrollOpen() }
        return err
    }
}

// MARK: - 二级子页 1：天下奇观与国家大工程（4.3 极简宣纸风，按需加载零卡顿）

struct NationWondersSubPage: View {
    @ObservedObject var model: GameModel
    let nation: Int
    let alive: Bool
    let onLocateProvince: (Int) -> Void
    let onMessage: (String) -> Void
    let onRefreshParent: () async -> Void

    @State private var data: GrandInfoData?
    @State private var filter = "all"
    @State private var busy = false
    @State private var failed = false

    private func reload() async {
        failed = false
        let fetched = await model.grandInfo(nation)
        data = fetched
        failed = (fetched == nil)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if let data {
                let owned = data.wonders.filter { $0.status == "done" && $0.mine }
                let building = data.wonders.first { $0.status == "building" && $0.mine }

                VStack(alignment: .leading, spacing: 10) {
                    EditorialFocusLead(
                        eyebrow: "天下奇观 · 举世唯一（攻占所在州即易主）",
                        headline: building.map { "兴建中：\($0.name)（\($0.progress)/\($0.months)月）" }
                            ?? (owned.isEmpty ? "尚未建成传世奇观" : "本国实控 \(owned.count) 座传世奇观"),
                        detail: building.map { "动工于\($0.provinceName) · \($0.effectLine)" }
                            ?? (owned.isEmpty ? "择一传世大工程斥资动工，竣工即享永久全局加成，亦须防强敌夺州。" : owned.map(\.name).joined(separator: " · ")),
                        urgent: building != nil
                    )
                    if let b = building {
                        InkBar(fraction: Double(b.progress) / Double(max(1, b.months)), color: Theme.seal, track: Theme.hairline, height: 3)
                    }
                    EditorialDivider()
                }
                .padding(.horizontal, Theme.Layout.pageInset)

                ChipPicker(items: [("all", "全部 12 座"), ("available", "可动工"), ("built", "已落成/在建")], selection: $filter)
                    .padding(.horizontal, Theme.Layout.pageInset)

                let shown = data.wonders.filter { w in
                    switch filter {
                    case "available": return w.status == "available"
                    case "built": return w.status != "available"
                    default: return true
                    }
                }

                if shown.isEmpty {
                    Text("当前分类下暂无奇观工程。").font(Theme.body).foregroundStyle(Theme.ink2)
                        .padding(.horizontal, Theme.Layout.pageInset)
                } else {
                    Group2 {
                        VStack(spacing: 0) {
                            ForEach(Array(shown.enumerated()), id: \.element.id) { idx, w in
                                wonderRow(w, hasBuilding: building != nil, gold: data.gold, hasPort: data.hasPort)
                                if idx < shown.count - 1 { Divider2() }
                            }
                        }
                    }
                    .padding(.horizontal, Theme.Layout.pageInset)
                }
            } else {
                PanelPending(failed: failed, busy: !failed) { Task { await reload() } }
            }
        }
        .task(id: nation) { await reload() }
    }

    private func wonderRow(_ w: GrandInfoData.WonderRow, hasBuilding: Bool, gold: Double, hasPort: Bool) -> some View {
        let canBuild = alive && w.status == "available" && !hasBuilding && gold >= Double(w.cost) && (!w.coastalOnly || hasPort)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                PhosphorIcon(
                    glyph: w.coastalOnly ? .anchor : (w.status == "done" ? .sparkle : .fortress),
                    size: 16,
                    weight: w.mine ? .fill : .light
                )
                .foregroundStyle(w.mine ? Theme.seal : Theme.ink2)
                Text(w.name)
                    .font(Theme.serif(16))
                    .foregroundStyle(w.mine ? Theme.seal : Theme.ink)
                PaperTag(text: w.category, color: Theme.ink2, size: 10.5)
                if w.coastalOnly {
                    PaperTag(text: "须海港", color: Theme.ink2, size: 10)
                }
                Spacer(minLength: 4)
                if w.status == "done" {
                    PaperTag(text: w.mine ? "本国实控" : "\(w.holderName)持有", color: w.mine ? Theme.seal : Theme.ink2, size: 10.5)
                } else if w.status == "building" {
                    PaperTag(text: "\(w.holderName)在建 \(w.progress)/\(w.months)月", color: Theme.seal, size: 10.5)
                } else {
                    Text("\(w.cost) 金 · \(w.months) 月")
                        .font(Theme.sans(12.5))
                        .foregroundStyle(gold >= Double(w.cost) ? Theme.ink : Theme.seal)
                        .monospacedDigit()
                }
            }

            Text(w.effectLine)
                .font(Theme.sans(13))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text(w.flavor + (w.provinceName.isEmpty ? "" : " · 坐落于\(w.provinceName)"))
                .font(Theme.sans(12))
                .foregroundStyle(Theme.ink2)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                if w.status == "available" {
                    EditorialTactileButton(
                        title: hasBuilding ? "已有在建工程" : (w.coastalOnly && !hasPort ? "缺少沿海海港" : (gold < Double(w.cost) ? "国库不足（需 \(w.cost) 金）" : "动工兴建 · \(w.cost) 金")),
                        icon: .edict,
                        accent: canBuild,
                        solid: canBuild,
                        compact: true,
                        disabled: busy || !canBuild
                    ) {
                        guard !busy else { return }
                        busy = true
                        Task {
                            let err = await model.startWonder(nation, wonder: w.id)
                            await reload()
                            await onRefreshParent()
                            onMessage(err ?? "奇观「\(w.name)」已正式奠基动工！")
                            busy = false
                        }
                    }
                } else if w.provinceIndex >= 0 {
                    EditorialTactileButton(title: "前往\(w.provinceName)", icon: .locate, compact: true) {
                        onLocateProvince(w.provinceIndex)
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 14)
    }
}

// MARK: - 二级子页 2：国家霸业使命与黄金盛世

struct NationAmbitionsSubPage: View {
    @ObservedObject var model: GameModel
    let nation: Int
    let alive: Bool
    let onMessage: (String) -> Void
    let onRefreshParent: () async -> Void

    @State private var data: GrandInfoData?
    @State private var tierFilter = "all"
    @State private var busy = false
    @State private var failed = false

    private func reload() async {
        failed = false
        let fetched = await model.grandInfo(nation)
        data = fetched
        failed = (fetched == nil)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if let data {
                // 1. 黄金盛世核心区块
                VStack(alignment: .leading, spacing: 10) {
                    EditorialFocusLead(
                        eyebrow: data.goldenAgeLeft > 0 ? "黄金盛世进行中 · 尚余 \(data.goldenAgeLeft) 个月" : "国家黄金盛世 · 60 个月全方位爆发",
                        headline: data.goldenAgeLeft > 0 ? "四海升平 · 盛世加成生效中" : "开启五年黄金盛世",
                        detail: data.goldenAgeLeft > 0
                            ? "全军攻 +16% 守 +14% · 全国岁入 +25% · 人口年增 +3% · 安定 +15 · 腐化 −10"
                            : (data.goldenAgeCooldown > 0
                                ? "蓄势冷却中（余 \(data.goldenAgeCooldown) 月）· 攻 +16% 守 +14% · 岁入 +25% · 安定 +15"
                                : "\(data.goldenAgeRequirement)"),
                        urgent: data.goldenAgeLeft > 0 || data.goldenAgeEligible
                    )
                    if alive && data.goldenAgeLeft == 0 {
                        EditorialInkButton(
                            title: data.goldenAgeCooldown > 0 ? "蓄势冷却中（余 \(data.goldenAgeCooldown) 月）" : "颁诏开启黄金盛世",
                            consequence: "60 月 · 岁入+25% 攻+16%",
                            icon: data.goldenAgeCooldown > 0 ? .hourglass : .star,
                            disabled: busy || !data.goldenAgeEligible
                        ) {
                            guard !busy else { return }
                            busy = true
                            Task {
                                let err = await model.startGoldenAge(nation)
                                await reload()
                                await onRefreshParent()
                                onMessage(err ?? "五年黄金盛世已启！")
                                busy = false
                            }
                        }
                    }
                    EditorialDivider()
                }
                .padding(.horizontal, Theme.Layout.pageInset)

                // 2. 天下四大动态争夺霸主席位（领先次席 ≥25% 持续 18 月登顶，失势 6 月易主）
                if let seats = data.hegemonies, !seats.isEmpty {
                    let mySeats = seats.filter(\.mine).count
                    SectionLabel(mySeats > 0 ? "世界四大霸主席位（本国持 \(mySeats) 席）" : "世界四大霸主席位（动态争夺）")
                    Group2 {
                        VStack(spacing: 0) {
                            ForEach(Array(seats.enumerated()), id: \.element.id) { idx, seat in
                                hegemonySeatRow(seat)
                                if idx < seats.count - 1 { Divider2() }
                            }
                        }
                    }
                    .padding(.horizontal, Theme.Layout.pageInset)
                }

                // 3. 三阶霸业使命树（按开局基线相对增长 + 最低耗时，杜绝首日白嫖）
                let claimedCount = data.missions.filter(\.claimed).count
                SectionLabel("国家霸业使命（已完成 \(claimedCount)/\(data.missions.count)）")
                ChipPicker(items: [("all", "全部"), ("1", "Ⅰ·立基"), ("2", "Ⅱ·兴盛"), ("3", "Ⅲ·霸业")], selection: $tierFilter)
                    .padding(.horizontal, Theme.Layout.pageInset)

                let shownMissions = data.missions.filter { m in
                    switch tierFilter {
                    case "1": return (m.tier ?? 1) == 1
                    case "2": return (m.tier ?? 1) == 2
                    case "3": return (m.tier ?? 1) == 3
                    default: return true
                    }
                }
                if shownMissions.isEmpty {
                    Text("当前阶段暂无可追踪的霸业使命。").font(Theme.body).foregroundStyle(Theme.ink2)
                        .padding(.horizontal, Theme.Layout.pageInset)
                } else {
                    Group2 {
                        VStack(spacing: 0) {
                            ForEach(Array(shownMissions.enumerated()), id: \.element.id) { idx, m in
                                missionRow(m)
                                if idx < shownMissions.count - 1 { Divider2() }
                            }
                        }
                    }
                    .padding(.horizontal, Theme.Layout.pageInset)
                }
            } else {
                PanelPending(failed: failed, busy: !failed) { Task { await reload() } }
            }
        }
        .task(id: nation) { await reload() }
    }

    private func hegemonySeatRow(_ s: GrandInfoData.HegemonySeatRow) -> some View {
        let occupied = !s.holderName.isEmpty
        let frac = occupied
            ? Double(max(0, 6 - s.graceMonths)) / 6.0
            : Double(min(s.requiredMonths, max(0, s.claimMonths))) / Double(max(1, s.requiredMonths))
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 8) {
                PhosphorIcon(
                    glyph: occupied ? .crown : .trophy,
                    size: 15,
                    weight: s.mine ? .fill : .light
                )
                .foregroundStyle(s.mine ? Theme.seal : (occupied ? Theme.gold : Theme.ink2))
                Text(s.title)
                    .font(Theme.serif(15))
                    .foregroundStyle(s.mine ? Theme.seal : Theme.ink)
                PaperTag(text: s.buffText, color: Theme.ink2, size: 10)
                Spacer(minLength: 4)
                if occupied {
                    PaperTag(
                        text: s.graceMonths > 0 ? "\(s.holderName) · 动摇 \(s.graceMonths)/6月" : "\(s.holderName)在位",
                        color: s.mine ? Theme.seal : (s.graceMonths > 0 ? Theme.gold : Theme.jade),
                        size: 10.5
                    )
                } else if !s.contenderName.isEmpty {
                    Text("\(s.contenderName) +\(s.leadPercent)% · \(s.claimMonths)/\(s.requiredMonths)月")
                        .font(Theme.sans(11.5))
                        .foregroundStyle(s.contendingMine ? Theme.seal : Theme.ink2)
                        .monospacedDigit()
                } else {
                    PaperTag(text: "虚席以待", color: Theme.ink2, size: 10)
                }
            }
            if !occupied && s.claimMonths > 0 {
                InkBar(fraction: frac, color: s.contendingMine ? Theme.seal : Theme.gold, track: Theme.hairline, height: 2.5)
            } else if occupied && s.graceMonths > 0 {
                InkBar(fraction: frac, color: Theme.seal.opacity(0.75), track: Theme.hairline, height: 2.5)
            }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 11)
    }

    private func missionRow(_ m: GrandInfoData.MissionRow) -> some View {
        let frac = Double(min(m.target, max(0, m.current))) / Double(max(1, m.target))
        let canClaim = alive && m.done && !m.claimed
        return VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .center, spacing: 8) {
                PhosphorIcon(
                    glyph: m.claimed ? .trophy : (canClaim ? .crown : .medal),
                    size: 16,
                    weight: (canClaim || m.claimed) ? .fill : .light
                )
                .foregroundStyle(canClaim ? Theme.seal : (m.claimed ? Theme.jade : Theme.ink2))
                Text(m.title)
                    .font(Theme.serif(15.5))
                    .foregroundStyle(canClaim ? Theme.seal : Theme.ink)
                PaperTag(text: m.category, color: Theme.ink2, size: 10.5)
                Spacer(minLength: 4)
                if m.claimed {
                    PaperTag(text: "已领赏", color: Theme.ink2, size: 10.5)
                } else if m.done {
                    PaperTag(text: "已达成", color: Theme.seal, size: 10.5)
                } else {
                    Text(m.statusLine)
                        .font(Theme.sans(12))
                        .foregroundStyle(Theme.ink2)
                        .monospacedDigit()
                }
            }
            Text("目标：\(m.goalText)")
                .font(Theme.sans(12.5))
                .foregroundStyle(Theme.ink2)
            Text("赏赐：\(m.rewardText)")
                .font(Theme.sans(12.5))
                .foregroundStyle(m.claimed ? Theme.ink2 : Theme.ink)
            if !m.claimed {
                InkBar(fraction: frac, color: m.done ? Theme.seal : Theme.ink.opacity(0.45), track: Theme.hairline, height: 2.5)
            }
            if canClaim {
                EditorialTactileButton(title: "受命领赏", icon: .crown, accent: true, solid: true, compact: true, disabled: busy) {
                    guard !busy else { return }
                    busy = true
                    Task {
                        let err = await model.claimMission(nation, mission: m.id)
                        await reload()
                        await onRefreshParent()
                        onMessage(err ?? "已领取「\(m.title)」赏赐！")
                        busy = false
                    }
                }
                .padding(.top, 2)
            }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 13)
    }
}

// MARK: - 二级子页 3：天下雇佣兵团（6 支百战精锐直赴战局）

struct NationMercenariesSubPage: View {
    @ObservedObject var model: GameModel
    let nation: Int
    let alive: Bool
    let tint: Color
    let onMessage: (String) -> Void
    let onRefreshParent: () async -> Void

    @State private var data: GrandInfoData?
    @State private var busy = false
    @State private var failed = false

    private func reload() async {
        failed = false
        let fetched = await model.grandInfo(nation)
        data = fetched
        failed = (fetched == nil)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if let data {
                VStack(alignment: .leading, spacing: 8) {
                    EditorialFocusLead(
                        eyebrow: "天下游侠与百战佣兵 · 现存国库 \(Int(data.gold).formatted()) 金",
                        headline: "重金延揽海外与江湖精锐成军",
                        detail: "雇佣兵团自带 4,200–5,500 满编精兵、高士气（95）与精锐历练（45–60），即刻集结于本国都城投入实战（每团 180 日休整期）。",
                        urgent: false
                    )
                    EditorialDivider()
                }
                .padding(.horizontal, Theme.Layout.pageInset)

                if data.mercenaries.isEmpty {
                    Text("当前天下暂无可招募的雇佣兵团。").font(Theme.body).foregroundStyle(Theme.ink2)
                        .padding(.horizontal, Theme.Layout.pageInset)
                } else {
                    Group2 {
                        VStack(spacing: 0) {
                            ForEach(Array(data.mercenaries.enumerated()), id: \.element.id) { idx, m in
                                mercRow(m, gold: data.gold)
                                if idx < data.mercenaries.count - 1 { Divider2() }
                            }
                        }
                    }
                    .padding(.horizontal, Theme.Layout.pageInset)
                }
            } else {
                PanelPending(failed: failed, busy: !failed) { Task { await reload() } }
            }
        }
        .task(id: nation) { await reload() }
    }

    private func mercRow(_ m: GrandInfoData.MercRow, gold: Double) -> some View {
        let onCD = m.cooldownDays > 0
        let canHire = alive && !onCD && gold >= Double(m.cost)
        return HStack(alignment: .center, spacing: 12) {
            UnitMark(unit: m.unit, color: tint)
                .frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    PhosphorIcon(glyph: .shieldStar, size: 15, weight: canHire ? .fill : .light)
                        .foregroundStyle(canHire ? Theme.seal : Theme.ink2)
                    Text(m.name)
                        .font(Theme.serif(15.5))
                        .foregroundStyle(Theme.ink)
                    PaperTag(text: "\(m.troops)人 · 历练\(m.xp)", color: Theme.ink2, size: 10.5)
                }
                Text(m.note)
                    .font(Theme.sans(12.2))
                    .foregroundStyle(Theme.ink2)
                    .lineLimit(2)
            }
            Spacer(minLength: 6)
            EditorialTactileButton(
                title: onCD ? "余 \(m.cooldownDays) 日" : "\(m.cost) 金招募",
                icon: onCD ? .hourglass : .shieldStar,
                accent: canHire,
                solid: canHire,
                compact: true,
                disabled: busy || !canHire
            ) {
                guard !busy else { return }
                busy = true
                Task {
                    let err = await model.hireMercenary(nation, merc: m.id)
                    await reload()
                    await onRefreshParent()
                    onMessage(err ?? "已招募「\(m.name)」成军！")
                    busy = false
                }
            }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 13)
    }
}

// MARK: - 二级子页 4：四海探索与古迹远征（10 处秘境古迹，发掘即享宝藏、科技与永久加成）

struct NationExplorationSubPage: View {
    @ObservedObject var model: GameModel
    let nation: Int
    let alive: Bool
    let onLocateProvince: (Int) -> Void
    let onMessage: (String) -> Void
    let onRefreshParent: () async -> Void

    @State private var data: GrandInfoData?
    @State private var filter = "all"
    @State private var busy = false
    @State private var failed = false

    private func reload() async {
        failed = false
        let fetched = await model.grandInfo(nation)
        data = fetched
        failed = (fetched == nil)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if let data {
                let sites = data.expeditions ?? []
                let myDone = sites.filter { $0.status == "done" && $0.mine }
                let myActive = sites.first { $0.status == "exploring" && $0.mine }

                VStack(alignment: .leading, spacing: 10) {
                    EditorialFocusLead(
                        eyebrow: "四海探索与古迹远征 · 现存国库 \(Int(data.gold).formatted()) 金",
                        headline: myActive.map { "远征勘探中：\($0.name)（\($0.progress)/\($0.months)月）" }
                            ?? (myDone.isEmpty ? "十处天下古迹待远征发掘" : "本国已发掘 \(myDone.count) 处传世秘境古迹"),
                        detail: myActive.map { "位于\($0.provinceName)一带 · \($0.rewardLine)" }
                            ?? (myDone.isEmpty ? "派遣远征队耗 160 金、历时 4 月勘探秘境，凯旋即获古藏金帛、科技突破与永久全国加成。" : myDone.map(\.name).joined(separator: " · ")),
                        urgent: myActive != nil
                    )
                    if let act = myActive {
                        InkBar(fraction: Double(act.progress) / Double(max(1, act.months)), color: Theme.seal, track: Theme.hairline, height: 3)
                    }
                    EditorialDivider()
                }
                .padding(.horizontal, Theme.Layout.pageInset)

                ChipPicker(items: [("all", "全部 \(sites.count) 处"), ("available", "待探索"), ("done", "已发掘/勘探")], selection: $filter)
                    .padding(.horizontal, Theme.Layout.pageInset)

                let shown = sites.filter { s in
                    switch filter {
                    case "available": return s.status == "available"
                    case "done": return s.status != "available"
                    default: return true
                    }
                }

                if shown.isEmpty {
                    Text("当前分类下暂无秘境古迹。").font(Theme.body).foregroundStyle(Theme.ink2)
                        .padding(.horizontal, Theme.Layout.pageInset)
                } else {
                    Group2 {
                        VStack(spacing: 0) {
                            ForEach(Array(shown.enumerated()), id: \.element.id) { idx, site in
                                expeditionRow(site, hasActive: myActive != nil, gold: data.gold)
                                if idx < shown.count - 1 { Divider2() }
                            }
                        }
                    }
                    .padding(.horizontal, Theme.Layout.pageInset)
                }
            } else {
                PanelPending(failed: failed, busy: !failed) { Task { await reload() } }
            }
        }
        .task(id: nation) { await reload() }
    }

    private func expeditionRow(_ s: GrandInfoData.ExpeditionRow, hasActive: Bool, gold: Double) -> some View {
        let canSend = alive && s.status == "available" && !hasActive && gold >= Double(s.cost)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                PhosphorIcon(
                    glyph: s.status == "done" ? .sparkle : .compass,
                    size: 16,
                    weight: s.mine ? .fill : .light
                )
                .foregroundStyle(s.mine ? Theme.seal : Theme.ink2)
                Text(s.name)
                    .font(Theme.serif(16))
                    .foregroundStyle(s.mine ? Theme.seal : Theme.ink)
                PaperTag(text: s.regionKind, color: Theme.ink2, size: 10.5)
                Spacer(minLength: 4)
                if s.status == "done" {
                    PaperTag(text: s.mine ? "本国已发掘" : "\(s.holderName)发掘", color: s.mine ? Theme.seal : Theme.ink2, size: 10.5)
                } else if s.status == "exploring" {
                    PaperTag(text: "\(s.holderName)勘探 \(s.progress)/\(s.months)月", color: Theme.seal, size: 10.5)
                } else {
                    Text("\(s.cost) 金 · \(s.months) 月")
                        .font(Theme.sans(12.5))
                        .foregroundStyle(gold >= Double(s.cost) ? Theme.ink : Theme.seal)
                        .monospacedDigit()
                }
            }

            Text(s.rewardLine)
                .font(Theme.sans(13))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text("\(s.flavor) · 坐标：\(s.provinceName)一带")
                .font(Theme.sans(12))
                .foregroundStyle(Theme.ink2)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                if s.status == "available" {
                    EditorialTactileButton(
                        title: hasActive ? "已有远征队在外" : (gold < Double(s.cost) ? "国库不足（需 \(s.cost) 金）" : "派遣远征 · \(s.cost) 金"),
                        icon: .compass,
                        accent: canSend,
                        solid: canSend,
                        compact: true,
                        disabled: busy || !canSend
                    ) {
                        guard !busy else { return }
                        busy = true
                        Task {
                            let err = await model.dispatchExpedition(nation, site: s.id)
                            await reload()
                            await onRefreshParent()
                            onMessage(err ?? "远征队已启程前往探访「\(s.name)」！")
                            busy = false
                        }
                    }
                }
                if s.provinceIndex >= 0 {
                    EditorialTactileButton(title: "前往\(s.provinceName)", icon: .locate, compact: true) {
                        onLocateProvince(s.provinceIndex)
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 14)
    }
}
