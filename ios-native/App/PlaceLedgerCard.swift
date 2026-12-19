import SwiftUI
import LieguojiCore

/// On-demand read of the existing chronicle. It does not add another history to the save.
@MainActor struct PlaceLedgerCard: View {
    @ObservedObject var model: GameModel
    let world: UUID
    let province: Int
    let name: String
    let owner: String?
    let landmark: String?
    let religion: String?
    let visiting: Bool
    let locate: () -> Void

    @State private var expanded = ShotTour.on && ShotTour.inspectingPlace
    @State private var rows: [ChronicleEntry] = []
    @State private var pending = false
    @State private var failed = false
    @State private var refresh = 0
    @State private var page = 1
    @State private var military = false
    @State private var through: Int?

    private var sites: [String] {
        var items: [String] = []
        if let landmark { items.append(landmark) }
        if let religion { items.append((Names.religion[religion] ?? religion) + "圣地") }
        if model.state?.wonders?.contains(province) == true { items.append("本局奇观") }
        if model.state?.ruins?.contains(province) == true { items.append("遗址") }
        return items
    }

    private var shown: [ChronicleEntry] {
        military ? rows.filter { ["war","battle","occupation","siege","rebellion","civilWar"].contains($0.kind) } : rows
    }

    var body: some View {
        Group2 {
            VStack(alignment:.leading,spacing:8) {
                Button {
                    expanded.toggle()
                } label: {
                    HStack(spacing:10) {
                        InkIcon(glyph:.nation,size:18).foregroundStyle(Theme.goldDeep)
                        VStack(alignment:.leading,spacing:3) {
                            Text("城邑沿革").font(Theme.serif(17)).foregroundStyle(Theme.ink)
                            Text(sites.isEmpty ? "本地纪事与战况" : sites.joined(separator:" · "))
                                .font(Theme.caption).foregroundStyle(Theme.ink2)
                                .fixedSize(horizontal:false,vertical:true)
                        }
                        Spacer(minLength:4)
                        Text(expanded ? "收起" : "查阅").font(Theme.body).foregroundStyle(Theme.tealInk)
                    }.frame(minHeight:44).contentShape(Rectangle())
                }.buttonStyle(.giltRow)
                if expanded { timeline }
            }.padding(12)
        }
        .task(id:"\(world)-\(province)-\(expanded)-\(refresh)") {
            guard expanded, model.worldID == world else { return }
            let epoch = model.worldEpoch
            pending = true
            let fetched = await model.query([ChronicleEntry].self) { await model.native.chronicle("place:\(province)") }
            guard !Task.isCancelled, model.worldID == world, model.worldEpoch == epoch else { return }
            // Older servers can return their general digest for an unknown category.
            let matches = (fetched ?? []).filter { $0.province == province }
            rows = ChronicleEntry.identified(Array(matches.prefix(64)))
            through = model.state?.day
            page = 1
            failed = fetched == nil
            pending = false
        }
    }

    @ViewBuilder private var timeline: some View {
        let entries = shown
        Divider()
        Text("\(name) · 当前归属 \(owner ?? "未定")").font(Theme.body)
        if landmark != nil {
            Text("地标出自名城图录，以下仅列本局在此地发生的事。").font(Theme.caption).foregroundStyle(Theme.ink2)
        }
        HStack {
            Button(military ? "全部纪事" : "只看战况") { military.toggle(); page = 1 }.buttonStyle(.giltSubtle)
            Spacer()
            Button("定位此地",action:locate).buttonStyle(.giltSubtle).disabled(visiting)
        }.frame(minHeight:44)
        if pending {
            InkBusy(text: "正在翻阅本地纪事…")
                .padding(.vertical, 8)
        } else if failed {
            Text("暂时无法读取本局纪事。").font(Theme.body)
        } else if entries.isEmpty {
            Text(military ? "当前卷册中没有此地的战况。" : "本局暂无明确记在此地的事件。").font(Theme.body)
        } else {
            ForEach(Array(entries.prefix(page*6))) { entry in
                record(entry)
            }
            if page*6 < entries.count {
                Button("再看六则") { page += 1 }.buttonStyle(.giltStandard)
            }
        }
        if model.state?.ruins?.contains(province) == true {
            Text("现有遗址记录未注明修复进度。").font(Theme.caption).foregroundStyle(Theme.ink2)
        }
        if !pending {
            Text("取自本局现存编年史，最近至多 64 则、32 KB。定位沿用当前地图。")
                .font(Theme.caption).foregroundStyle(Theme.ink2).fixedSize(horizontal:false,vertical:true)
            HStack {
                if let through, !failed { Text("查阅于第 \(through) 日").font(Theme.caption).foregroundStyle(Theme.ink2) }
                Spacer()
                Button(failed ? "重试" : "刷新") { refresh &+= 1 }.buttonStyle(.giltSubtle)
            }.frame(minHeight:44)
        }
    }
    private func record(_ e: ChronicleEntry) -> some View {
        let kind = ChronicleKind.of(e.kind)
        return VStack(alignment:.leading,spacing:5) {
            Divider()
            HStack {
                Text("第 \(e.day) 日").font(Theme.caption).monospacedDigit().foregroundStyle(Theme.ink2)
                Text(kind.label).font(Theme.caption).foregroundStyle(kind.color)
            }
            Text(e.text).font(Theme.body).foregroundStyle(Theme.ink).fixedSize(horizontal:false,vertical:true)
            if !e.reason.isEmpty && e.reason != e.text {
                Text(e.reason).font(Theme.caption).foregroundStyle(Theme.ink2).fixedSize(horizontal:false,vertical:true)
            }
        }
    }
}
