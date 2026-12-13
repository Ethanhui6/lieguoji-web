import SwiftUI
import LieguojiCore

/// Group by local calendar day. Preserve the existing order within a day.
struct PalaceDatedRows<Item: Identifiable, RowContent: View>: View {
    let items: [Item]
    let date: KeyPath<Item, Date>
    let row: (Item) -> RowContent

    var body: some View {
        let calendar = Calendar.current
        let groups = Dictionary(grouping: items) { calendar.startOfDay(for: $0[keyPath: date]) }
        LazyVStack(alignment: .leading, spacing: 10) {
            ForEach(groups.keys.sorted(by: >), id: \.self) { day in
                Text(day, format: .dateTime.year().month().day())
                    .font(Theme.label).foregroundStyle(Theme.ink2)
                Group2 {
                    let entries = groups[day] ?? []
                    ForEach(entries) { element in
                        if element.id != entries.first?.id { Divider2() }
                        row(element)
                    }
                    .padding(.horizontal, 12)
                }
            }
        }
        .padding(.horizontal, Theme.Layout.pageInset)
    }
}

/// A single reading order. The first row borrows the same validated archive
/// reader as the compass, but stops at the first playable entry.
struct PalaceDesk: View {
    @ObservedObject var model: GameModel
    @ObservedObject var platform: OnlinePlatform
    @ObservedObject var hotPack: HotPackManager
    let onResume: (TitleRecentWorld?) -> Void
    let onSync: () -> Void
    let onDownloads: () -> Void
    let onArchive: () -> Void
    @State private var recent: TitleWorldList?
    @Environment(\.dynamicTypeSize) private var typeSize

    private var playing: Bool { model.phase == .playing && model.state != nil }
    private var first: TitleRecentWorld? { recent?.rows.first }

    private var syncText: String {
        if !platform.isLoggedIn { return "本机云库 · 可登录" }
        if platform.server == nil { return "连接待核实" }
        guard let account = platform.user else { return "查看云档" }
        return "云端 \(account.cloudSaveCount) / \(account.cloudSaveQuota) 卷"
    }

    private var downloadText: String {
        let status = platform.ipaStatus
        if status.verifying { return "正在核验安装包" }
        if status.ready { return "可交给签名工具" }
        if platform.downloadingIPA || status.canResume {
            let label = platform.downloadingIPA ? "下载中" : "已暂停"
            guard status.total > 0 else { return label }
            return label + " · " + (Double(status.committed) / Double(status.total)).formatted(.percent.precision(.fractionLength(0)))
        }
        if let next = platform.updateInfo, next.hasAppUpdate { return "新版 \(next.latestVersion)" }
        if hotPack.hasPendingUpdate { return "资源可更新" }
        return "当前 \(OnlinePlatform.currentVersionString)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Group2 {
                latest.padding(.horizontal, 12)
                Divider2()
                let tiles = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                    : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
                tiles {
                    tile("跨设备同步", detail: syncText, glyph: .swap, action: onSync)
                    tile("版本下载", detail: downloadText, glyph: .export, action: onDownloads)
                }
                .padding(.horizontal, 12)
                Divider2()
                Button {
                    switch model.palaceRecovery {
                    case .failed, .interrupted: onSync()
                    default: onArchive()
                    }
                } label: {
                    HStack(spacing: 12) {
                        PalaceRecoveryLine(recovery: model.palaceRecovery)
                        PhosphorIcon(glyph: .chevronRight, size: 16, weight: .light)
                            .foregroundStyle(Theme.ink2)
                    }
                    .frame(minHeight: 48)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.giltRow)
                .disabled(model.palaceRecovery.busy)
            }
            .padding(.horizontal, Theme.Layout.pageInset)
        }
        .task {
            guard !playing else { return }
            let main = GameModel.saveURL, backup = GameModel.backupSaveURL
            let index = GameModel.currentCardURL, archive = GameModel.archiveFolder
            let reader = Task.detached(priority: .utility) {
                TitleWorldList.read(primary: main, backup: backup, index: index, folder: archive, limit: 1)
            }
            let result = await withTaskCancellationHandler(operation: { await reader.value }, onCancel: { reader.cancel() })
            guard !Task.isCancelled else { return }
            recent = result
        }
    }

    @ViewBuilder private var latest: some View {
        if playing || first != nil {
            Button {
                onResume(playing ? nil : first)
            } label: {
                HStack(spacing: 12) {
                    if !typeSize.isAccessibilitySize {
                        if !playing, let image = first?.image {
                            Image(decorative: image, scale: 1).resizable().scaledToFit()
                                .frame(width: 72, height: 52)
                                .clipShape(RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                        } else {
                            PhosphorIcon(glyph: .globe, size: 28, weight: .light)
                                .foregroundStyle(Theme.goldDeep)
                                .frame(width: 44, height: 52)
                        }
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(playing ? "当前世界" : (first?.id == "backup" ? "上次备份" : "最近存档"))
                            .font(Theme.caption).foregroundStyle(Theme.ink2)
                        Text(playing ? "返回舆图" : (first?.title ?? "继续游戏"))
                            .font(Theme.serif(19)).foregroundStyle(Theme.ink)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(playing ? (model.state?.dateText ?? "") : (first?.dateText ?? ""))
                            .font(Theme.label).foregroundStyle(Theme.ink2)
                        if !playing, let date = first?.saved {
                            Text(date, format: .dateTime.month().day().hour().minute())
                                .font(Theme.caption).foregroundStyle(Theme.ink2)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    PhosphorIcon(glyph: .play, size: 22, weight: .fill).foregroundStyle(Theme.tealInk)
                }
                .padding(.vertical, 14)
                .contentShape(Rectangle())
            }
            .buttonStyle(.giltRow)
            .accessibilityHint(playing ? "回到当前地图" : "继续这份进度")
        } else if let recent {
            Text(recent.needsRecovery ? "有存档需要核对，请在下方恢复进度。" : "尚无本机存档。可先同步云档，或新建世界。")
                .font(Theme.body).foregroundStyle(Theme.ink)
                .frame(maxWidth: .infinity, minHeight: 72, alignment: .leading)
        } else {
            ProgressView("核对本机进度").frame(minHeight: 72)
        }
    }

    private func tile(_ title: String, detail: String, glyph: PhosphorGlyph, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    PhosphorIcon(glyph: glyph, size: 17, weight: .light).foregroundStyle(Theme.tealInk)
                    Text(title).font(Theme.section).foregroundStyle(Theme.ink)
                }
                Text(detail).font(Theme.caption).foregroundStyle(Theme.ink2)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.giltRow)
    }
}

struct PalaceRecoveryLine: View {
    let recovery: PalaceRecovery
    var body: some View {
        HStack(spacing: 10) {
            if recovery.busy { ProgressView() }
            else { PhosphorIcon(glyph: .archive, size: 18, weight: .light).foregroundStyle(Theme.tealInk) }
            VStack(alignment: .leading, spacing: 3) {
                Text("恢复进度").font(Theme.section).foregroundStyle(Theme.ink)
                Text(recovery.rawValue).font(Theme.caption).foregroundStyle(Theme.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A cloud version is opened as a new branch, never silently merged. All
/// archive layouts and the palace require the same explicit decision.
@MainActor private struct PalaceRestoreConfirmation: ViewModifier {
    @Binding var card: CloudSaveCard?
    @ObservedObject var model: GameModel
    let open: (CloudSaveCard) -> Void
    @State private var local: ArchivedWorld?

    private func text(for remote: CloudSaveCard) -> String {
        let current: String
        if model.phase == .playing, let state = model.state {
            current = "本机正在游玩 · \(state.dateText) · 第 \(state.day) 日"
        } else if let local {
            current = "本机「\(local.title)」· 第 \(local.day) 日\n\(local.saved.formatted(date: .numeric, time: .shortened))"
        } else {
            current = model.hasSave ? "本机存档待核实" : "本机尚无当前存档"
        }
        let device = remote.device.isEmpty ? "来源设备未记录" : remote.device
        return current + "\n\n云端「\(remote.title)」· 第 \(remote.day) 日\n\(device) · \(remote.savedDate.formatted(date: .numeric, time: .shortened))\n\n本机原进度会先保留在卷宗中。若无法保存，恢复将停止。"
    }

    func body(content: Content) -> some View {
        content
            .task {
                guard model.phase != .playing else { return }
                let primary = GameModel.saveURL, index = GameModel.currentCardURL
                local = await Task.detached(priority: .utility) {
                    guard let bytes = try? WorldSaveStore.data(primary) else { return nil as ArchivedWorld? }
                    return LocalWorldArchive.readCard(at: index, matching: bytes)
                }.value
            }
            .confirmationDialog("选择要继续的进度",
                isPresented: Binding(get: { card != nil }, set: { if !$0 { card = nil } }),
                titleVisibility: .visible, presenting: card) { saved in
                    Button("保留本机副本，打开云档") { open(saved) }
                    Button("继续保留当前进度", role: .cancel) {}
                } message: { saved in
                    Text(text(for: saved))
                }
    }
}

extension View {
    @MainActor func palaceRestoreConfirmation(card: Binding<CloudSaveCard?>, model: GameModel,
                                   open: @escaping (CloudSaveCard) -> Void) -> some View {
        modifier(PalaceRestoreConfirmation(card: card, model: model, open: open))
    }
}
