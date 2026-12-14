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
        LazyVStack(alignment: .leading, spacing: 12) {
            ForEach(groups.keys.sorted(by: >), id: \.self) { day in
                Text(day, format: .dateTime.year().month().day())
                    .font(Theme.label)
                    .foregroundStyle(Theme.ink2)
                    .monospacedDigit()
                    .padding(.horizontal, 2)
                Group2 {
                    let entries = groups[day] ?? []
                    VStack(spacing: 0) {
                        ForEach(entries) { element in
                            if element.id != entries.first?.id {
                                Rectangle()
                                    .fill(Theme.hairline)
                                    .frame(height: 0.75)
                                    .padding(.horizontal, GiltTokens.Space.cardPadding)
                            }
                            row(element)
                                .padding(.horizontal, GiltTokens.Space.cardPadding)
                        }
                    }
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
        if let next = platform.updateInfo, next.hasAppUpdate { return "新版 v\(next.latestVersion)" }
        if hotPack.hasPendingUpdate { return "资源可更新" }
        return "当前 v\(OnlinePlatform.currentVersionString)"
    }

    var body: some View {
        let inset = GiltTokens.Space.cardPadding
        let stackTiles = typeSize.isAccessibilitySize
        Group2 {
            VStack(spacing: 0) {
                latest
                    .padding(.horizontal, inset)

                Rectangle()
                    .fill(Theme.hairline)
                    .frame(height: 0.75)
                    .padding(.horizontal, inset)

                if stackTiles {
                    VStack(spacing: 0) {
                        deskTile("跨设备同步", detail: syncText, glyph: .swap, action: onSync)
                            .padding(.horizontal, inset)
                        Rectangle()
                            .fill(Theme.hairline)
                            .frame(height: 0.75)
                            .padding(.horizontal, inset)
                        deskTile("版本下载", detail: downloadText, glyph: .export, action: onDownloads)
                            .padding(.horizontal, inset)
                    }
                } else {
                    HStack(alignment: .top, spacing: 0) {
                        deskTile("跨设备同步", detail: syncText, glyph: .swap, action: onSync)
                            .padding(.leading, inset)
                            .padding(.trailing, 12)
                        Rectangle()
                            .fill(Theme.hairline)
                            .frame(width: 0.75)
                            .padding(.vertical, 12)
                        deskTile("版本下载", detail: downloadText, glyph: .export, action: onDownloads)
                            .padding(.leading, 12)
                            .padding(.trailing, inset)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }

                Rectangle()
                    .fill(Theme.hairline)
                    .frame(height: 0.75)
                    .padding(.horizontal, inset)

                Button {
                    switch model.palaceRecovery {
                    case .failed, .interrupted: onSync()
                    default: onArchive()
                    }
                } label: {
                    HStack(alignment: .center, spacing: 12) {
                        PalaceRecoveryLine(recovery: model.palaceRecovery)
                        PhosphorIcon(glyph: .chevronRight, size: 15, weight: .light)
                            .foregroundStyle(Theme.ink2)
                    }
                    .frame(minHeight: 48)
                    .padding(.horizontal, inset)
                    .padding(.vertical, 12)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.giltRow)
                .disabled(model.palaceRecovery.busy)
            }
        }
        .padding(.horizontal, Theme.Layout.pageInset)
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
        let thumbRadius = GiltTokens.Radius.chip
        if playing || first != nil {
            Button {
                onResume(playing ? nil : first)
            } label: {
                HStack(alignment: .center, spacing: 14) {
                    if !typeSize.isAccessibilitySize {
                        let thumbShape = RoundedRectangle(cornerRadius: thumbRadius, style: .continuous)
                        if !playing, let image = first?.image {
                            Image(decorative: image, scale: 1)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 76, height: 54)
                                .clipShape(thumbShape)
                                .overlay(thumbShape.strokeBorder(Theme.hairline, lineWidth: 0.75))
                        } else {
                            ZStack {
                                thumbShape.fill(Theme.wash)
                                PhosphorIcon(glyph: .globe, size: 24, weight: .light)
                                    .foregroundStyle(Theme.goldDeep)
                            }
                            .frame(width: 54, height: 54)
                            .overlay(thumbShape.strokeBorder(Theme.hairline, lineWidth: 0.75))
                        }
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(playing ? "当前世界" : (first?.id == "backup" ? "上次备份" : "最近存档"))
                            .font(Theme.caption)
                            .foregroundStyle(Theme.ink2)
                        Text(playing ? "返回舆图" : (first?.title ?? "继续游戏"))
                            .font(Theme.serif(18))
                            .foregroundStyle(Theme.ink)
                            .fixedSize(horizontal: false, vertical: true)
                        if playing {
                            if let dateText = model.state?.dateText, !dateText.isEmpty {
                                Text(dateText)
                                    .font(Theme.label)
                                    .foregroundStyle(Theme.ink2)
                                    .monospacedDigit()
                            }
                        } else {
                            let dateText = first?.dateText ?? ""
                            if !dateText.isEmpty {
                                Text(dateText)
                                    .font(Theme.label)
                                    .foregroundStyle(Theme.ink2)
                                    .monospacedDigit()
                            }
                            if let date = first?.saved {
                                Text(date, format: .dateTime.month().day().hour().minute())
                                    .font(Theme.caption)
                                    .foregroundStyle(Theme.ink2)
                                    .monospacedDigit()
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    ZStack {
                        RoundedRectangle(cornerRadius: thumbRadius, style: .continuous)
                            .fill(Theme.wash)
                        PhosphorIcon(glyph: .play, size: 16, weight: .fill)
                            .foregroundStyle(Theme.tealInk)
                    }
                    .frame(width: 36, height: 36)
                    .overlay(
                        RoundedRectangle(cornerRadius: thumbRadius, style: .continuous)
                            .strokeBorder(Theme.hairline, lineWidth: 0.75)
                    )
                }
                .padding(.vertical, 14)
                .contentShape(Rectangle())
            }
            .buttonStyle(.giltRow)
            .accessibilityHint(playing ? "回到当前地图" : "继续这份进度")
        } else if let recent {
            VStack(alignment: .leading, spacing: 4) {
                Text("最近存档")
                    .font(Theme.caption)
                    .foregroundStyle(Theme.ink2)
                Text(recent.needsRecovery ? "有存档需要核对，请在下方恢复进度。" : "尚无本机存档，可先同步云档或新建世界。")
                    .font(Theme.body)
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, minHeight: 68, alignment: .leading)
            .padding(.vertical, 10)
        } else {
            HStack(spacing: 10) {
                InkBusy().frame(width: 22, height: 22)
                Text("正在核对本机进度…")
                    .font(Theme.label)
                    .foregroundStyle(Theme.ink2)
            }
            .frame(maxWidth: .infinity, minHeight: 68, alignment: .leading)
            .padding(.vertical, 10)
        }
    }

    private func deskTile(_ title: String, detail: String, glyph: PhosphorGlyph, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .center, spacing: 7) {
                    PhosphorIcon(glyph: glyph, size: 16, weight: .light)
                        .foregroundStyle(Theme.tealInk)
                    Text(title)
                        .font(Theme.serif(15.5))
                        .foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(detail)
                    .font(Theme.caption)
                    .foregroundStyle(Theme.ink2)
                    .monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(.vertical, 13)
            .contentShape(Rectangle())
        }
        .buttonStyle(.giltRow)
    }
}

struct PalaceRecoveryLine: View {
    let recovery: PalaceRecovery
    var body: some View {
        HStack(alignment: .center, spacing: 11) {
            if recovery.busy {
                ProgressView()
                    .frame(width: 20, height: 20)
            } else {
                PhosphorIcon(glyph: .archive, size: 17, weight: .light)
                    .foregroundStyle(Theme.tealInk)
                    .frame(width: 20, height: 20)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text("恢复进度")
                    .font(Theme.serif(15.5))
                    .foregroundStyle(Theme.ink)
                Text(recovery.rawValue)
                    .font(Theme.caption)
                    .foregroundStyle(Theme.ink2)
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
                titleVisibility: .visible) {
                if let remote = card {
                    Button("保留本机并打开云端") { card = nil; open(remote) }
                }
                Button("留在本机", role: .cancel) { card = nil }
            } message: {
                if let remote = card { Text(text(for: remote)) }
            }
    }
}

extension View {
    func palaceRestoreConfirmation(card: Binding<CloudSaveCard?>, model: GameModel,
                                   open: @escaping (CloudSaveCard) -> Void) -> some View {
        modifier(PalaceRestoreConfirmation(card: card, model: model, open: open))
    }
}
