import SwiftUI

/// 入口同时服务于标题页和局内系统设置。所有文件读取、核验和回收都在低优先级任务中执行。
@MainActor
struct StorageManagementView: View {
    let inGame: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var section: StorageInventory.Section = .saves
    @State private var snapshot = StorageInventory.Snapshot()
    @AppStorage("storage.lastCompleteScan.v1") private var lastScan = Data()
    @State private var comparisonDate: Date?
    @State private var changes = [StorageInventory.Change]()
    @State private var showAllChanges = false
    @State private var selected: StorageInventory.Entry?
    @State private var managingTrim = false
    @State private var confirming = false
    @State private var busy = true
    @State private var removing = false
    @State private var generation = 0
    @State private var notice = ""
    @State private var query = ""
    @ObservedObject private var hotPack = HotPackManager.shared

    private static func roots() -> StorageInventory.Roots? {
        let fm = FileManager.default
        guard let documents = fm.urls(for: .documentDirectory, in: .userDomainMask).first,
              let caches = fm.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        return StorageInventory.Roots(documents: documents, caches: caches, hot: HotPackManager.rootURL, settlements: SettlementArchive.live.root)
    }

    var body: some View {
        VStack(spacing: 0) {
            GiltNavBar(title: "储存管理", subtitle: "仅统计本机游戏管理的文件", trailingText: "完成",
                       onTrailing: { if !removing { dismiss() } })
            if let selected {
                detail(selected)
                    .transition(GiltTransitions.pageSlide(backward: false, reduceMotion: reduceMotion))
            } else {
                catalogue
                    .transition(GiltTransitions.pageSlide(backward: true, reduceMotion: reduceMotion))
            }
        }
        .foregroundStyle(Theme.ink)
        .interactiveDismissDisabled(removing)
        .sheet(isPresented:$managingTrim, onDismiss:{ refresh() }) { SettlementPackView() }
        .onReceive(NotificationCenter.default.publisher(for:.settlementDetailChanged)) { _ in
            if !removing { refresh() }
        }
        .task(id: generation) { await reload() }
        .onChange(of: hotPack.updating) { wasUpdating, isUpdating in
            if wasUpdating && !isUpdating && !removing {
                select(nil)
                refresh()
            }
        }
    }

    private var catalogue: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                overview
                if !busy { growth }
                categories
                if !notice.isEmpty {
                    Text(notice).font(Theme.label).foregroundStyle(Theme.jade)
                        .accessibilityLabel("储存管理结果，\(notice)")
                }
                if !snapshot.warnings.isEmpty {
                    DisclosureGroup("有 \(snapshot.warnings.count) 项需复核") {
                        ForEach(snapshot.warnings.indices, id: \.self) { i in
                            Text(snapshot.warnings[i]).font(Theme.caption)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }.font(Theme.label).foregroundStyle(Theme.seal)
                }
                Text(section.explanation).font(Theme.caption).foregroundStyle(Theme.ink2)
                if section == .updates {
                    IPAStorageControls(onChanged: { refresh() })
                }
                if section == .maps {
                    Button("管理街区精绘与暂停分片") { managingTrim = true }
                        .buttonStyle(.giltStandard).frame(minHeight:44)
                }
                if section == .hot || section == .maps {
                    resourceControls
                }
                if !busy || !snapshot.entries.isEmpty {
                    catalogueRows
                }
            }
            .padding(.horizontal, Theme.Layout.pageInset)
            .padding(.top, 6)
            .padding(.bottom, 28)
        }
        .scrollDismissesKeyboard(.immediately)
    }

    @ViewBuilder private var resourceControls: some View {
        if let problem = hotPack.errorMessage {
            Text(problem).font(Theme.label).foregroundStyle(Theme.seal)
        } else if !hotPack.statusMessage.isEmpty {
            Text(hotPack.statusMessage).font(Theme.caption).foregroundStyle(Theme.ink2)
        }
        if hotPack.updating && !removing {
            BrassPlaybackLine(progress: CGFloat(hotPack.progress))
            Button("暂停资源下载") { hotPack.cancelHotUpdate() }
                .font(Theme.label).frame(minHeight: 44).buttonStyle(.giltSubtle)
        } else if section == .maps && !busy && !inGame {
            ForEach(["60K", "120K"], id: \.self) { tier in
                let present = snapshot.entries.contains(where: { $0.id == "mesh:" + tier })
                let label = present ? "检查并补齐 \(tier) 地图" : "下载 \(tier) 高清地图"
                Button {
                    Task {
                        guard await hotPack.checkManifest(verifyingTier: tier),
                              !Task.isCancelled, hotPack.errorMessage == nil else { return }
                        hotPack.startHotUpdate(modules: ["hd-meshes"], tier: tier)
                    }
                } label: {
                    Text(hotPack.checking ? "正在检查资源…" : label)
                        .font(Theme.label).frame(maxWidth: .infinity, minHeight: 44)
                }.buttonStyle(.giltSubtle).disabled(hotPack.checking || removing)
            }
        } else if section == .hot && hotPack.canRollbackHotUpdate && !inGame {
            Text("回退将恢复上一批资源和安装记录，撤回该批新增项。不会改动存档与工坊作品。")
                .font(Theme.caption).foregroundStyle(Theme.ink2)
            GiltHoldConfirmButton(title: "长按恢复上一批资源", disabled: removing || busy || hotPack.checking) {
                guard !removing else { return }
                removing = true
                Task {
                    _ = await hotPack.rollbackLastHotUpdate(inGame: inGame)
                    removing = false
                    refresh()
                }
            }
        }
    }

    private var overview: some View {
        FolioCard {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("游戏文稿与数据").font(Theme.label).foregroundStyle(Theme.ink2)
                        Text(busy ? "正在核算…" : StorageInventory.format(snapshot.total))
                            .font(Theme.title).monospacedDigit()
                    }
                    Spacer()
                    Button { refresh() } label: {
                        Text("重新扫描").font(Theme.label).foregroundStyle(GiltTokens.Palette.tealInk)
                            .frame(minWidth: 64, minHeight: 44)
                    }.buttonStyle(.giltSubtle).disabled(busy)
                }
                if let available = snapshot.available {
                    line("系统可用空间", StorageInventory.format(available))
                }
                if !busy { line("可移除的缓存", StorageInventory.format(snapshot.removable)) }
                Text("按已分配空间统计，硬链接只计一次。未计应用本体、其他容器和系统临时文件。")
                    .font(Theme.caption).foregroundStyle(Theme.ink2)
            }
        }
    }

    @ViewBuilder private var growth: some View {
        if !snapshot.warnings.isEmpty {
            Text("本次有项目需复核，未覆盖上次完整记录。").font(Theme.caption).foregroundStyle(Theme.ink2)
        } else if let comparisonDate {
            VStack(alignment: .leading, spacing: 6) {
                Text("对比 \(comparisonDate.formatted(date: .abbreviated, time: .shortened))")
                    .font(Theme.caption).foregroundStyle(Theme.ink2)
                if changes.isEmpty {
                    Text("各类占用没有变化").font(Theme.label).foregroundStyle(Theme.ink2)
                }
                let peak = Double(abs(changes.first?.delta ?? 1))
                ForEach(changes.prefix(showAllChanges ? changes.count : 2)) { change in
                    let added = change.delta > 0
                    let tint = added ? Theme.goldDeep : Theme.tealInk
                    let delta = StorageInventory.format(abs(change.delta))
                    Button {
                        section = change.section
                        query = ""
                    } label: {
                        HStack(spacing: 12) {
                            Text(change.section.rawValue).font(Theme.body).foregroundStyle(Theme.ink)
                            InkBar(fraction: Double(abs(change.delta)) / peak, color: tint, height: 4)
                            Text((added ? "+" : "−") + delta).font(Theme.label).foregroundStyle(tint)
                                .lineLimit(1).fixedSize()
                            PhosphorIcon(glyph: .chevronRight, size: 12, weight: .light).foregroundStyle(Theme.ink2)
                        }
                        .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.giltRow)
                    .accessibilityLabel("\(change.section.rawValue)占用\(added ? "增加" : "减少")\(delta)，查看文件")
                }
                if changes.count > 2 {
                    Button {
                        withAnimation(reduceMotion ? nil : GiltMotion.segmentSlide) { showAllChanges.toggle() }
                    } label: {
                        Text(showAllChanges ? "收起" : "查看全部 \(changes.count) 项变化")
                            .font(Theme.label).foregroundStyle(Theme.tealInk).frame(minHeight: 44)
                    }.buttonStyle(.giltSubtle)
                }
            }
        } else {
            Text("本次已记录各类占用，下次完整扫描时可查看增减。")
                .font(Theme.caption).foregroundStyle(Theme.ink2)
        }
    }

    private var categories: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(StorageInventory.Section.allCases) { option in
                        Button {
                            section = option
                            query = ""
                        } label: {
                            VStack(spacing: 3) {
                                Text(option.rawValue).font(Theme.label)
                                Text(busy ? "…" : StorageInventory.format(snapshot.size(option)))
                                    .font(Theme.caption).monospacedDigit()
                            }
                            .foregroundStyle(option == section ? GiltTokens.Palette.tealInk : Theme.ink2)
                            .frame(minWidth: 66, minHeight: 48)
                            .padding(.horizontal, 5)
                            .background(option == section ? GiltTokens.Palette.tealWash : Theme.paperLight,
                                        in: RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous))
                        }
                        .buttonStyle(.giltStandard)
                        .accessibilityAddTraits(option == section ? .isSelected : [])
                        .id(option)
                    }
                }
            }
            .onChange(of: section) { _, next in
                withAnimation(reduceMotion ? nil : GiltMotion.segmentSlide) { proxy.scrollTo(next, anchor: .center) }
            }
        }
    }

    @ViewBuilder private var catalogueRows: some View {
        let all = snapshot.entries.filter { $0.section == section }
        let rows = query.isEmpty ? all : all.filter {
            $0.name.localizedCaseInsensitiveContains(query) || $0.id.localizedCaseInsensitiveContains(query)
        }
        if all.count > 4 || !query.isEmpty {
            TextField("按名称或文件名查找", text: $query)
                .font(Theme.body).padding(.horizontal, 12).frame(minHeight: 44)
                .background(Theme.wash, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous))
        }
        if rows.isEmpty {
            Text(query.isEmpty ? "此类别暂无本机文件" : "没有符合条件的文件")
                .font(Theme.label).foregroundStyle(Theme.ink2).frame(maxWidth: .infinity, minHeight: 80)
        }
        ForEach(rows) { item in
            Button { select(item) } label: {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(item.name).font(Theme.body).lineLimit(2)
                        Text(item.note).font(Theme.caption).foregroundStyle(Theme.ink2).lineLimit(2)
                    }
                    Spacer(minLength: 0)
                    Text(StorageInventory.format(item.bytes)).font(Theme.label).monospacedDigit()
                        .fixedSize(horizontal: true, vertical: false)
                    PhosphorIcon(glyph: .chevronRight, size: 13, weight: .light).foregroundStyle(Theme.ink2)
                }
                .frame(minHeight: 48)
                .contentShape(Rectangle())
            }
            .buttonStyle(.giltRow)
            .disabled(busy)
            Divider2()
        }
    }

    private func detail(_ item: StorageInventory.Entry) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                Button { select(nil) } label: {
                    Text("返回\(section.rawValue)列表").font(Theme.label)
                        .foregroundStyle(GiltTokens.Palette.tealInk).frame(minHeight: 44)
                }.buttonStyle(.giltSubtle).disabled(removing)
                Text(item.name).font(Theme.section)
                Text(item.note).font(Theme.label).foregroundStyle(Theme.ink2)
                FolioCard {
                    VStack(spacing: 9) {
                        line("计入总量", StorageInventory.format(item.bytes))
                        line("独占文件", StorageInventory.format(item.exclusive))
                        line("共享硬链接", StorageInventory.format(item.shared))
                        line("可单独回收", StorageInventory.format(item.reclaimable))
                    }
                }
                if item.shared > 0 {
                    Text("同一份共享文件只在首次统计时计入总量。保留所有引用，不把共享空间当作可回收空间。")
                        .font(Theme.caption).foregroundStyle(Theme.ink2)
                }
                ForEach(item.references.indices, id: \.self) { i in
                    Text(item.references[i]).font(Theme.label).foregroundStyle(Theme.ink2)
                }
                if item.removable { removalButtons(item) }
                if item.id.hasPrefix("mesh:") { tierControls(item) }
                Text("文件明细（\(item.files.count)）").font(Theme.section)
                ForEach(item.files, id: \.path) { file in
                    VStack(alignment: .leading, spacing: 5) {
                        Text(file.path).font(Theme.label).textSelection(.enabled)
                        line("已分配", "\(file.allocated.formatted()) 字节")
                        line("文件长度", "\(file.size.formatted()) 字节")
                        if file.links > 1 { line("硬链接数", file.links.formatted()) }
                        line("最近修改", file.modified.formatted(date: .abbreviated, time: .shortened))
                    }
                    Divider2()
                }
            }
            .padding(.horizontal, Theme.Layout.pageInset)
            .padding(.bottom, 28)
        }
    }

    @ViewBuilder private func tierControls(_ item: StorageInventory.Entry) -> some View {
        Text("此精度的地形、边界和剧本投影共用一组文件。20K 基础地图、存档地形和工坊作品均保留。")
            .font(Theme.caption).foregroundStyle(Theme.ink2)
        if let reason = hotPack.tierProtection(item, inGame: inGame) {
            Text(reason).font(Theme.label).foregroundStyle(Theme.seal)
        } else if confirming {
            Text("将移除 \(StorageInventory.format(item.exclusive))。卸载后可重新下载，本次操作也会清除上一次资源回退副本。")
                .font(Theme.label).foregroundStyle(Theme.ink2)
            GiltHoldConfirmButton(title: "长按确认卸载此精度", disabled: removing) {
                guard !removing else { return }
                removing = true
                Task {
                    let removed = await hotPack.removeTier(item, inGame: inGame)
                    let before = snapshot.total
                    await reload()
                    if removed {
                        notice = "重扫后已用空间减少 \(StorageInventory.format(max(0, before - snapshot.total)))。"
                    }
                    removing = false
                    select(nil)
                }
            }
            Button("取消") { confirming = false }
                .font(Theme.body).frame(minHeight: 44).buttonStyle(.giltRow).disabled(removing)
        } else {
            Button { confirming = true } label: {
                Text("卸载此精度 · \(StorageInventory.format(item.exclusive))")
                    .font(Theme.label).foregroundStyle(Theme.seal).frame(maxWidth: .infinity, minHeight: 44)
            }.buttonStyle(.giltStandard)
        }
    }

    @ViewBuilder private func removalButtons(_ item: StorageInventory.Entry) -> some View {
        if confirming {
            Text("仅移除这一项，最多释放 \(StorageInventory.format(item.reclaimable))。需要时会重新生成或下载。")
                .font(Theme.label).foregroundStyle(Theme.ink2)
            GiltHoldConfirmButton(title: removing ? "正在复核…" : "长按确认移除", disabled: removing) {
                remove(item)
            }
            Button { confirming = false } label: {
                Text("取消").font(Theme.body).frame(maxWidth: .infinity, minHeight: 44)
            }.buttonStyle(.giltRow).disabled(removing)
        } else {
            Button { confirming = true } label: {
                Text("移除此缓存").font(Theme.body).foregroundStyle(Theme.seal)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }.buttonStyle(.giltStandard)
        }
    }

    private func line(_ name: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(name).font(Theme.label).foregroundStyle(Theme.ink2)
            Spacer(minLength: 0)
            Text(value).font(Theme.label).monospacedDigit().multilineTextAlignment(.trailing)
        }
    }

    private func select(_ entry: StorageInventory.Entry?) {
        confirming = false
        withAnimation(reduceMotion ? nil : GiltMotion.pagePush) { selected = entry }
    }

    private func refresh() {
        busy = true
        notice = ""
        generation &+= 1
    }

    private func reload() async {
        guard let roots = Self.roots() else {
            notice = "未找到本机文稿目录，未执行任何清理。"
            busy = false
            return
        }
        let job = Task.detached(priority: .utility) { StorageInventory.scan(roots) }
        let next = await withTaskCancellationHandler(operation: { await job.value }, onCancel: { job.cancel() })
        guard !Task.isCancelled else { return }
        apply(next)
        busy = false
    }

    private func apply(_ next: StorageInventory.Snapshot) {
        snapshot = next
        changes = []
        comparisonDate = nil
        showAllChanges = false
        guard let current = next.footprint() else { return }
        if let previous = try? JSONDecoder().decode(StorageInventory.Footprint.self, from: lastScan),
           previous.date <= current.date, StorageInventory.Section.allCases.allSatisfy({ (previous.bytes[$0.rawValue] ?? -1) >= 0 }) {
            comparisonDate = previous.date
            changes = current.changes(since: previous)
        }
        if let encoded = try? JSONEncoder().encode(current) { lastScan = encoded }
    }

    private func remove(_ item: StorageInventory.Entry) {
        guard !removing, let roots = Self.roots() else { return }
        removing = true
        Task {
            let result = await Task.detached(priority: .utility) { StorageInventory.removeCache(item, roots: roots) }.value
            apply(result.snapshot)
            notice = result.message
            removing = false
            select(nil)
        }
    }
}
