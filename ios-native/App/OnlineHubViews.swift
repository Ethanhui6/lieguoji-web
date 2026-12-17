import SwiftUI
import Combine
import UIKit
import LieguojiCore

// MARK: - 史官行宫 · 金线卷首 3.2 统一版式（续玩、云档、更新、驿报、史榜、司礼监）

struct OnlineHubSheet: View {
    @ObservedObject var platform: OnlinePlatform
    @ObservedObject var hotPack: HotPackManager
    @ObservedObject var model: GameModel
    var initialTab: String
    var onOpenArchive: (() -> Void)?
    let onResume: (TitleRecentWorld?) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var tab: String
    @State private var showAuth = false
    @State private var showBind = false
    @State private var showReleaseNotes = false
    @State private var showAppUpdate = false
    @State private var showHotUpdate = false
    @State private var toast: String?
    @State private var toastSerial = 0

    init(
        platform: OnlinePlatform,
        hotPack: HotPackManager = HotPackManager.shared,
        model: GameModel,
        initialTab: String = "profile",
        onOpenArchive: (() -> Void)? = nil,
        onResume: @escaping (TitleRecentWorld?) -> Void
    ) {
        self.platform = platform
        self.hotPack = hotPack
        self.model = model
        self.initialTab = initialTab
        self.onOpenArchive = onOpenArchive
        self.onResume = onResume
        _tab = State(initialValue: initialTab)
    }

    private var tabItems: [(String, String)] {
        var list: [(String, String)] = [
            ("profile", "行宫"),
            ("saves", "云档"),
            ("update", "更新"),
            ("notices", "驿报"),
            ("rank", "史榜")
        ]
        if platform.user?.isAdminAccount == true {
            list.append(("admin", "司礼监"))
        }
        return list
    }

    private var headerSeal: String {
        switch tab {
        case "admin": return "监"
        case "saves": return "卷"
        case "update": return "更"
        case "notices": return "报"
        case "rank": return "榜"
        default: return "宫"
        }
    }

    private var headerSubtitle: String {
        switch tab {
        case "saves": return "本机留卷 · 跨设备同步"
        case "update": return "版本下载 · 选装街区 · 资源管理"
        case "notices": return "太史院公告与兰台来信"
        case "rank": return "天下功业名录"
        case "admin": return "管理与维护"
        default: return "续阅山河 · 存档与恢复"
        }
    }

    var body: some View {
        ViewBoundary {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    SheetHeader(
                        title: tab == "admin" ? "御前司礼监" : "史官行宫",
                        subtitle: headerSubtitle,
                        seal: headerSeal
                    )

                    ChipPicker(items: tabItems, selection: $tab)
                        .disabled(model.palaceRecovery.busy)
                        .padding(.horizontal, Theme.Layout.pageInset)

                    if let toast {
                        let toastShape = RoundedRectangle(cornerRadius: GiltTokens.Radius.note, style: .continuous)
                        HStack(alignment: .center, spacing: 8) {
                            PhosphorIcon(glyph: .info, size: 15, weight: .light)
                                .foregroundStyle(Theme.seal)
                            Text(toast)
                                .font(Theme.label)
                                .foregroundStyle(Theme.ink)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(GiltTokens.Palette.surfaceRaised, in: toastShape)
                        .overlay(toastShape.strokeBorder(Theme.seal.opacity(0.32), lineWidth: 0.85))
                        .padding(.horizontal, Theme.Layout.pageInset)
                    }

                    switch tab {
                    case "saves":
                        HubSavesTabView(
                            platform: platform,
                            model: model,
                            onOpenAuth: { showAuth = true },
                            onOpenArchive: {
                                dismiss()
                                onOpenArchive?()
                            },
                            onDismiss: { onResume(nil) },
                            onToast: showToast
                        )
                        .id(platform.archiveSession)
                    case "update":
                        HubUpdateTabView(
                            platform: platform,
                            hotPack: hotPack,
                            model: model,
                            onOpenAppUpdate: { showAppUpdate = true },
                            onOpenHotUpdate: { showHotUpdate = true },
                            onShowNotes: { showReleaseNotes = true },
                            onToast: showToast
                        )
                    case "notices":
                        HubNoticesTabView(
                            platform: platform,
                            onOpenAuth: { showAuth = true },
                            onToast: showToast
                        )
                    case "rank":
                        HubLeaderboardTabView(
                            platform: platform,
                            model: model,
                            onOpenAuth: { showAuth = true },
                            onToast: showToast
                        )
                    case "admin":
                        if platform.user?.isAdminAccount == true {
                            HubAdminTabView(platform: platform, hotPack: hotPack, onToast: showToast)
                        }
                    default:
                        HubProfileTabView(
                            platform: platform,
                            hotPack: hotPack,
                            model: model,
                            onOpenAuth: { showAuth = true },
                            onOpenBind: { showBind = true },
                            onOpenSavesTab: { tab = "saves" },
                            onOpenDownloads: { tab = "update" },
                            onResume: onResume,
                            onOpenArchive: {
                                dismiss()
                                onOpenArchive?()
                            },
                            onToast: showToast
                        )
                    }
                }
                .padding(.bottom, 32)
            }
            .scrollIndicators(.hidden)
            .background(MemorialPaper().ignoresSafeArea())
            .interactiveDismissDisabled(model.palaceRecovery.busy)
            .task(id: platform.archiveSession) {
                if platform.isLoggedIn { await platform.refreshInbox() }
            }
            .task(id: toastSerial) {
                guard toastSerial > 0, toast != nil else { return }
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                guard !Task.isCancelled else { return }
                toast = nil
            }
            .sheet(isPresented: $showAuth) {
                AuthPortalSheet(platform: platform)
                    .presentationDetents([.fraction(0.89)])
                    .presentationCornerRadius(Theme.Control.cornerSheet)
                    .presentationBackground { MemorialPaper() }
                    .presentationDragIndicator(.hidden)
            }
            .sheet(isPresented: $showBind) {
                BindGuestSheet(platform: platform)
                    .presentationDetents([.fraction(0.85), .large])
                    .presentationCornerRadius(Theme.Control.cornerSheet)
                    .presentationBackground { MemorialPaper() }
                    .presentationDragIndicator(.hidden)
            }
            .sheet(isPresented: $showReleaseNotes) {
                ReleaseNotesSheet()
                    .background(MemorialPaper().ignoresSafeArea())
                    .presentationDetents([.fraction(0.89)])
                    .presentationCornerRadius(Theme.Control.cornerSheet)
                    .presentationBackground { MemorialPaper() }
                    .presentationDragIndicator(.hidden)
            }
            .sheet(isPresented: $showAppUpdate) {
                HubAppUpdateSheetContainer(platform: platform)
                    .interactiveDismissDisabled(platform.updateInfo?.forceUpdate == true)
                    .presentationDetents([.fraction(0.88)])
                    .presentationCornerRadius(Theme.Control.cornerSheet)
                    .presentationBackground { MemorialPaper() }
                    .presentationDragIndicator(.hidden)
            }
            .sheet(isPresented: $showHotUpdate) {
                HotUpdateSheet(hotPack: hotPack) {
                    await model.applyCloud()
                }
                .presentationDetents([.fraction(0.86)])
                .presentationCornerRadius(Theme.Control.cornerSheet)
                .presentationBackground { MemorialPaper() }
                .presentationDragIndicator(.hidden)
            }
        }
    }

    private func showToast(_ msg: String) {
        toastSerial &+= 1
        toast = msg
    }
}

/// 统一卡片内部分割线（与 `GiltTokens.Space.cardPadding` 对齐）。
private struct HubCardRule: View {
    var body: some View {
        Rectangle()
            .fill(Theme.hairline)
            .frame(height: 0.75)
            .padding(.horizontal, GiltTokens.Space.cardPadding)
    }
}

/// 统一轻状态微签（严格使用连续圆角，严禁裸 Capsule 混搭）。
private struct HubBadgeTag: View {
    let text: String
    let tint: Color

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: GiltTokens.Radius.chip - 4, style: .continuous)
        Text(text)
            .font(Theme.caption)
            .foregroundStyle(tint)
            .monospacedDigit()
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(tint.opacity(0.11), in: shape)
            .overlay(shape.strokeBorder(tint.opacity(0.24), lineWidth: 0.6))
    }
}

/// 三格连接信号微标（行宫链路卡专用）。
private struct HubSignalBars: View {
    let bars: Int
    let color: Color

    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(0..<3, id: \.self) { idx in
                RoundedRectangle(cornerRadius: 1, style: .continuous)
                    .fill(idx < bars ? color : Theme.ink.opacity(0.18))
                    .frame(width: 2.5, height: CGFloat(5 + idx * 3))
            }
        }
        .frame(height: 12, alignment: .bottom)
        .accessibilityHidden(true)
    }
}

// MARK: - 页内直弹客户端更新容器（确保 updateInfo 尚未就绪时亦永不白屏）

private struct HubAppUpdateSheetContainer: View {
    @ObservedObject var platform: OnlinePlatform
    @Environment(\.dismiss) private var dismiss
    @State private var fetching = false

    var body: some View {
        Group {
            if platform.updateInfo != nil {
                CloudUpdateSheet(platform: platform)
                    .onAppear { platform.didShowUpdateSheet() }
                    .onChange(of: platform.updateInfo) { _, _ in platform.didShowUpdateSheet() }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if platform.ipaStatus.file != nil || platform.downloadingIPA {
                            IPATransferCard(platform: platform).padding(.horizontal, Theme.Layout.pageInset)
                        }
                        SheetHeader(
                            title: "客户端版本更新",
                            subtitle: "当前 v\(OnlinePlatform.currentVersionString)（构建 \(OnlinePlatform.currentBuildNumber)）",
                            seal: "更"
                        )

                        Group2 {
                            HStack(spacing: 12) {
                                if fetching || platform.checkingUpdate {
                                    InkBusy().frame(width: 24, height: 24)
                                    Text("正在从云端与发布源核实最新版本…")
                                        .font(Theme.body)
                                        .foregroundStyle(Theme.ink2)
                                        .fixedSize(horizontal: false, vertical: true)
                                } else {
                                    PhosphorIcon(glyph: .info, size: 18, weight: .light)
                                        .foregroundStyle(Theme.seal)
                                    Text("暂未读取到云端版本清单，请核查网络后重新检测。")
                                        .font(Theme.body)
                                        .foregroundStyle(Theme.ink2)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, GiltTokens.Space.cardPadding)
                            .padding(.vertical, 16)
                        }
                        .padding(.horizontal, Theme.Layout.pageInset)

                        VStack(spacing: 10) {
                            EditorialTactileButton(
                                title: (fetching || platform.checkingUpdate) ? "检测中…" : "重新检测云端版本",
                                icon: .refresh,
                                solid: true,
                                fullWidth: true,
                                disabled: fetching || platform.checkingUpdate
                            ) {
                                Task {
                                    fetching = true
                                    _ = await platform.checkClientRelease()
                                    fetching = false
                                }
                            }
                            EditorialTactileButton(title: "返回史官行宫", fullWidth: true) { dismiss() }
                        }
                        .padding(.horizontal, Theme.Layout.pageInset)
                    }
                    .padding(.bottom, 28)
                }
                .background(MemorialPaper().ignoresSafeArea())
            }
        }
        .task {
            // 临时清单返回会切换内容，保持官方发布查询仍在原容器上完成。
            guard platform.updateInfo == nil else { return }
            fetching = true
            _ = await platform.checkClientRelease()
            fetching = false
        }
        .onReceive(platform.$showUpdateSheet.dropFirst()) { shown in
            if !shown { dismiss() }
        }
    }
}

// MARK: - 页签一：史官行宫（续阅与同步中枢、史官名帖、可折叠链路态势）

private struct HubProfileTabView: View {
    @ObservedObject var platform: OnlinePlatform
    @ObservedObject var hotPack: HotPackManager
    @ObservedObject var model: GameModel
    let onOpenAuth: () -> Void
    let onOpenBind: () -> Void
    let onOpenSavesTab: () -> Void
    let onOpenDownloads: () -> Void
    let onResume: (TitleRecentWorld?) -> Void
    let onOpenArchive: () -> Void
    let onToast: (String) -> Void

    @State private var editing = false
    @State private var showConnectionDetail = false
    @State private var editNick = ""
    @State private var editBio = ""
    @State private var editSealChar = "龙"
    @State private var editSealStyle = "cinnabar"
    @State private var savingProfile = false
    @State private var checkinBusy = false
    @State private var linkBusy = false
    @State private var confirmLogout = false

    private var connectionStateMeta: (title: String, detail: String, bars: Int, color: Color, connected: Bool) {
        if model.remoteAddress != nil {
            let rtt = model.remoteRTTMs
            let bars = (rtt ?? 30) < 85 ? 3 : ((rtt ?? 30) < 180 ? 2 : 1)
            let tone = bars >= 2 ? Theme.jade : Theme.goldDeep
            let kb = (model.remoteFrameKB ?? 0) > 0 ? String(format: " · %.1fKB/帧", model.remoteFrameKB ?? 0) : ""
            let custom = model.remoteConnectionDetail.trimmingCharacters(in: .whitespacesAndNewlines)
            let detail = !custom.isEmpty
                ? custom
                : ((model.remoteTransport.isEmpty ? "全双工实时推流" : model.remoteTransport) + kb)
            return ("九州云服 · 实时在线", detail, bars, tone, true)
        }
        if model.remoteReconnecting {
            let custom = model.remoteConnectionDetail.trimmingCharacters(in: .whitespacesAndNewlines)
            let detail = custom.isEmpty ? "世界进度托管云端不回退，恢复即自动续推" : custom
            return ("自动重连中 · 第 \(max(1, model.remoteReconnectAttempt)) 次", detail, 1, Theme.seal, false)
        }
        if model.remoteOfflineManual {
            return ("本机离线演算 · 0ms", "账号、云档与热更仍在线，随时可切回云服", 3, Theme.jade, false)
        }
        if model.state == nil {
            let online = platform.server?.computeOnline == true
            return (
                online ? "九州云服 · 在线就绪" : "云端行宫 · 待命",
                online ? "默认优先云服低延迟推流，断线不跳时间" : "云服暂休整，网络就绪后自动续连",
                online ? 3 : 0,
                online ? Theme.jade : Theme.ink2,
                false
            )
        }
        return ("九州云服 · 待命中", "当前进度已锁定，可手动重连最快专线", 1, Theme.goldDeep, false)
    }

    var body: some View {
        ViewBoundary {
            VStack(alignment: .leading, spacing: 16) {
                PalaceDesk(
                    model: model,
                    platform: platform,
                    hotPack: hotPack,
                    onResume: onResume,
                    onSync: onOpenSavesTab,
                    onDownloads: onOpenDownloads,
                    onArchive: onOpenArchive
                )
                .background {
                    if ShotTour.on {
                        ShotTour.HubAnchor(page: .palace, onDownloads: onOpenDownloads)
                            .allowsHitTesting(false)
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    SectionLabel("史官名帖")
                    profileCard
                }

                VStack(alignment: .leading, spacing: 10) {
                    SectionLabel("推演线路")
                    connectionCard
                }

                if platform.isLoggedIn {
                    EditorialTactileButton(title: "退出当前账号", icon: .close, compact: true, fullWidth: true) {
                        confirmLogout = true
                    }
                    .padding(.horizontal, Theme.Layout.pageInset)
                }
            }
            .gameDialog(
                isPresented: $confirmLogout,
                title: "退出当前云端账号？",
                message: "本地存档不受影响。",
                seal: "云",
                actions: {
                    [
                        .destructive("退出登临") {
                            Task { await platform.logout(); onToast("已退出账号") }
                        }
                    ]
                }
            )
        }
    }

    @ViewBuilder private var profileCard: some View {
        let inset = GiltTokens.Space.cardPadding
        if let user = platform.user, platform.isLoggedIn {
            Group2 {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .top, spacing: 12) {
                        PlayerSealBadge(char: user.sealChar, style: user.sealStyle, size: 44, filled: true)

                        VStack(alignment: .leading, spacing: 4) {
                            Text(user.nickname)
                                .font(Theme.serif(19))
                                .foregroundStyle(Theme.ink)
                                .fixedSize(horizontal: false, vertical: true)
                            Text(user.isAdminAccount ? "御前司礼" : (user.isGuest ? "游方史官" : user.id))
                                .font(Theme.caption)
                                .foregroundStyle(Theme.ink2)
                                .textSelection(.enabled)
                            let bioText = user.bio.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !bioText.isEmpty {
                                Text(bioText)
                                    .font(Theme.label)
                                    .foregroundStyle(Theme.ink2)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        Button {
                            GameFeel.shared.tap()
                            editNick = user.nickname
                            editBio = user.bio
                            editSealChar = user.sealChar
                            editSealStyle = user.sealStyle
                            withAnimation(Motion.panel) { editing.toggle() }
                        } label: {
                            let btnShape = RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous)
                            PhosphorIcon(glyph: editing ? .close : .edit, size: 16, weight: .light)
                                .foregroundStyle(editing ? Theme.seal : Theme.tealInk)
                                .frame(width: 40, height: 40)
                                .background(Theme.wash, in: btnShape)
                                .overlay(btnShape.strokeBorder(Theme.hairline, lineWidth: 0.75))
                                .frame(minWidth: GiltTokens.Space.minTouch, minHeight: GiltTokens.Space.minTouch)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.giltSubtle)
                        .accessibilityLabel(editing ? "收起编辑" : "修缮名帖与御印")
                    }
                    .padding(.horizontal, inset)
                    .padding(.top, 16)
                    .padding(.bottom, 14)

                    VStack(alignment: .leading, spacing: 7) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text("\(user.rank.grade) · \(user.rank.title)")
                                .font(Theme.body)
                                .foregroundStyle(Theme.ink)
                            Spacer(minLength: 8)
                            Text("\(user.exp) 功勋")
                                .font(Theme.label)
                                .foregroundStyle(Theme.tealInk)
                                .monospacedDigit()
                        }
                        if !user.rank.nextTitle.isEmpty {
                            InkBar(fraction: user.rank.progress, color: Theme.tealInk, track: Theme.wash, height: 3.5)
                            HStack(alignment: .firstTextBaseline) {
                                Text("距晋升「\(user.rank.nextTitle)」还需 \(max(0, user.rank.nextExp - user.exp)) 功勋")
                                    .font(Theme.caption)
                                    .foregroundStyle(Theme.ink2)
                                    .monospacedDigit()
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 8)
                                Text("\(Int((user.rank.progress * 100).rounded()))%")
                                    .font(Theme.caption)
                                    .foregroundStyle(Theme.ink2)
                                    .monospacedDigit()
                            }
                        }
                    }
                    .padding(.horizontal, inset)
                    .padding(.bottom, 14)

                    HubCardRule()

                    HStack(alignment: .center, spacing: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(user.checkedInToday ? "今日已临朝落印" : "每日临朝签到")
                                .font(Theme.serif(15.5))
                                .foregroundStyle(Theme.ink)
                            Text("连签 \(user.checkinStreak) 日 · 累计 \(user.totalCheckins) 日")
                                .font(Theme.caption)
                                .foregroundStyle(Theme.ink2)
                                .monospacedDigit()
                        }
                        Spacer(minLength: 8)
                        EditorialTactileButton(
                            title: checkinBusy ? "落印中…" : (user.checkedInToday ? "已落印" : "签到 +15"),
                            icon: user.checkedInToday ? .check : .stamp,
                            accent: user.checkedInToday,
                            solid: !user.checkedInToday,
                            compact: true,
                            disabled: checkinBusy || user.checkedInToday
                        ) {
                            Task {
                                checkinBusy = true
                                let res = await platform.dailyCheckin()
                                checkinBusy = false
                                GameFeel.shared.notify(res.ok ? .success : .warning)
                                onToast(res.message)
                            }
                        }
                    }
                    .padding(.horizontal, inset)
                    .padding(.vertical, 14)
                }
            }
            .padding(.horizontal, Theme.Layout.pageInset)

            if user.isGuest {
                Group2 {
                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("当前为游客身份")
                                .font(Theme.serif(15.5))
                                .foregroundStyle(Theme.ink)
                            Text("立籍转正后跨设备同步 20 卷云档，立赠 +20 功勋")
                                .font(Theme.caption)
                                .foregroundStyle(Theme.ink2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 6)
                        EditorialTactileButton(title: "立籍转正", solid: true, compact: true) { onOpenBind() }
                    }
                    .padding(.horizontal, inset)
                    .padding(.vertical, 14)
                }
                .padding(.horizontal, Theme.Layout.pageInset)
            }

            if editing {
                VStack(alignment: .leading, spacing: 10) {
                    SectionLabel("修缮名刺与御印")
                    Group2 {
                        VStack(spacing: 10) {
                            TextField("", text: $editNick, prompt: Text("雅号（最多16字）").foregroundColor(Theme.ink2.opacity(0.6))).paperField()
                            TextField("", text: $editBio, prompt: Text("志言（最多48字）").foregroundColor(Theme.ink2.opacity(0.6))).paperField()
                        }
                        .padding(.horizontal, inset)
                        .padding(.vertical, 14)
                    }
                    .padding(.horizontal, Theme.Layout.pageInset)

                    SealCustomizerRow(sealChar: $editSealChar, sealStyle: $editSealStyle)
                        .padding(.horizontal, Theme.Layout.pageInset)

                    HStack(spacing: 10) {
                        EditorialTactileButton(title: "收起", compact: true, fullWidth: true) { editing = false }
                        EditorialTactileButton(title: savingProfile ? "保存中…" : "落印保存", solid: true, compact: true, fullWidth: true, disabled: savingProfile) {
                            Task {
                                savingProfile = true
                                let err = await platform.updateProfile(nickname: editNick, bio: editBio, sealChar: editSealChar, sealStyle: editSealStyle)
                                savingProfile = false
                                if let err { onToast(err) } else { editing = false; onToast("名刺与御印已更新") }
                            }
                        }
                    }
                    .padding(.horizontal, Theme.Layout.pageInset)
                }
            }
        } else {
            Group2 {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .center, spacing: 12) {
                        PlayerSealBadge(char: "宫", style: "cinnabar", size: 42, filled: true)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("登录史官账号")
                                .font(Theme.serif(18))
                                .foregroundStyle(Theme.ink)
                            Text("在其他设备接续进度，同步云档并定制专属御印。")
                                .font(Theme.caption)
                                .foregroundStyle(Theme.ink2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    SealButton(title: "登录或注册") { onOpenAuth() }
                }
                .padding(.horizontal, inset)
                .padding(.vertical, 16)
            }
            .padding(.horizontal, Theme.Layout.pageInset)
        }
    }

    private var connectionCard: some View {
        let inset = GiltTokens.Space.cardPadding
        let meta = connectionStateMeta
        let isOfflineSelected = model.remoteOfflineManual || (!model.autoRemote && model.remoteAddress == nil && !model.remoteReconnecting)
        let signalShape = RoundedRectangle(cornerRadius: GiltTokens.Radius.chip - 2, style: .continuous)

        return Group2 {
            VStack(alignment: .leading, spacing: 0) {
                Button {
                    GameFeel.shared.tap()
                    withAnimation(Motion.panel) { showConnectionDetail.toggle() }
                } label: {
                    HStack(alignment: .center, spacing: 11) {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(meta.color)
                                .frame(width: 6.5, height: 6.5)
                            HubSignalBars(bars: meta.bars, color: meta.color)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(meta.color.opacity(0.10), in: signalShape)

                        VStack(alignment: .leading, spacing: 3) {
                            Text(meta.title)
                                .font(Theme.serif(15.5))
                                .foregroundStyle(Theme.ink)
                                .fixedSize(horizontal: false, vertical: true)
                            Text(meta.detail)
                                .font(Theme.caption)
                                .foregroundStyle(Theme.ink2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        if let rtt = model.remoteRTTMs ?? platform.apiRTTMs {
                            HubBadgeTag(text: "\(rtt)ms", tint: meta.color)
                        }

                        PhosphorIcon(glyph: .chevronDown, size: 15, weight: .light)
                            .foregroundStyle(Theme.ink2)
                            .rotationEffect(.degrees(showConnectionDetail ? 180 : 0))
                    }
                    .padding(.horizontal, inset)
                    .padding(.vertical, 14)
                    .frame(minHeight: 54)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.giltRow)

                if showConnectionDetail {
                    HubCardRule()

                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 10) {
                            linkModeChip(
                                title: "云服主算",
                                subtitle: "极速直连推流",
                                active: !isOfflineSelected
                            ) {
                                model.reconnectFastestRoute()
                                onToast("正在竞速连接九州云服最快专线…")
                            }
                            linkModeChip(
                                title: "本机演算",
                                subtitle: "0ms 离线单机",
                                active: isOfflineSelected
                            ) {
                                model.switchToOfflineLocal()
                                onToast("已切换至本机 0ms 离线演算（云档与更新仍可用）")
                            }
                        }

                        HStack(spacing: 0) {
                            compactLinkMetric(
                                label: "云服延迟",
                                value: model.remoteRTTMs.map { "\($0) ms" } ?? (model.remoteReconnecting ? "重连中" : "待命")
                            )
                            Rectangle().fill(Theme.hairline).frame(width: 0.75, height: 30)
                            compactLinkMetric(
                                label: "平台延迟",
                                value: platform.apiRTTMs.map { "\($0) ms" } ?? "—"
                            )
                            Rectangle().fill(Theme.hairline).frame(width: 0.75, height: 30)
                            compactLinkMetric(
                                label: "全服在线",
                                value: platform.server.map { "\($0.onlineCount) 人" } ?? "—"
                            )
                        }
                        .padding(.vertical, 10)
                        .background(Theme.wash.opacity(0.65), in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous)
                                .strokeBorder(Theme.hairline, lineWidth: 0.7)
                        )

                        EditorialTactileButton(
                            title: linkBusy
                                ? "链路检测中…"
                                : (meta.connected ? "重测链路延迟" : "立即重连九州云服"),
                            icon: meta.connected ? .speed : .refresh,
                            accent: !meta.connected,
                            solid: model.remoteReconnecting,
                            compact: true,
                            fullWidth: true,
                            disabled: linkBusy
                        ) {
                            Task {
                                linkBusy = true
                                if meta.connected {
                                    let rtt = await model.refreshRemoteRTT()
                                    let apiMs = await platform.pingServer()
                                    linkBusy = false
                                    let cloudStr = rtt.map { "云服 \($0)ms" } ?? "云服已连"
                                    let apiStr = apiMs.map { " · 平台 \($0)ms" } ?? ""
                                    GameFeel.shared.notify(.success)
                                    onToast("链路状态优良（\(cloudStr)\(apiStr)）")
                                } else {
                                    model.autoRemote = true
                                    model.reconnectCloudNow()
                                    let apiMs = await platform.pingServer()
                                    linkBusy = false
                                    let apiStr = apiMs.map { "（平台 \($0)ms）" } ?? ""
                                    onToast("已触发九州云服立即重连\(apiStr)")
                                }
                            }
                        }
                    }
                    .padding(.horizontal, inset)
                    .padding(.vertical, 14)
                }
            }
        }
        .padding(.horizontal, Theme.Layout.pageInset)
    }

    private func linkModeChip(title: String, subtitle: String, active: Bool, action: @escaping () -> Void) -> some View {
        let chipShape = RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous)
        return Button {
            GameFeel.shared.tap()
            action()
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(Theme.serif(14.5))
                        .foregroundStyle(active ? Theme.onAccent : Theme.ink)
                    Spacer(minLength: 2)
                    if active {
                        PhosphorIcon(glyph: .check, size: 12, weight: .fill)
                            .foregroundStyle(Theme.onAccent)
                    }
                }
                Text(subtitle)
                    .font(Theme.caption)
                    .foregroundStyle(active ? Theme.onAccent.opacity(0.86) : Theme.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(active ? Theme.commandSurface : Theme.wash.opacity(0.65), in: chipShape)
            .overlay(chipShape.strokeBorder(active ? Color.clear : Theme.hairline, lineWidth: 0.75))
            .contentShape(chipShape)
        }
        .buttonStyle(PressStyle())
    }

    private func compactLinkMetric(label: String, value: String) -> some View {
        VStack(spacing: 3) {
            Text(label)
                .font(Theme.caption)
                .foregroundStyle(Theme.ink2)
            Text(value)
                .font(Theme.label)
                .foregroundStyle(Theme.ink)
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - 页签二：行宫内置「云档」云端卷宗库（配额 / 一键上传 / 展卷载入 / 删除）

private struct HubSavesTabView: View {
    @ObservedObject var platform: OnlinePlatform
    @ObservedObject var model: GameModel
    let onOpenAuth: () -> Void
    let onOpenArchive: () -> Void
    let onDismiss: () -> Void
    let onToast: (String) -> Void

    @State private var saves: [CloudSaveCard] = []
    @State private var loading = false
    @State private var uploading = false
    @State private var busyCardId: String?
    @State private var errorMessage: String?
    @State private var deletingCard: CloudSaveCard?
    @State private var openingCloud: CloudSaveCard?
    @State private var loadedOnce = false

    @MainActor private static let timestampFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy.MM.dd HH:mm"
        return f
    }()

    @MainActor private static func formatTimestamp(_ date: Date) -> String {
        timestampFormatter.string(from: date)
    }

    private var quotaTotal: Int {
        platform.user?.cloudSaveQuota ?? 20
    }

    private var usedCount: Int {
        if loadedOnce { return saves.count }
        return platform.user?.cloudSaveCount ?? saves.count
    }

    var body: some View {
        let inset = GiltTokens.Space.cardPadding
        ViewBoundary {
            VStack(alignment: .leading, spacing: 14) {
                quotaHeaderCard

                if model.palaceRecovery != .idle {
                    Group2 {
                        PalaceRecoveryLine(recovery: model.palaceRecovery)
                            .padding(.horizontal, inset)
                            .padding(.vertical, 12)
                    }
                    .padding(.horizontal, Theme.Layout.pageInset)
                }

                if !platform.isLoggedIn {
                    Group2 {
                        HStack(alignment: .center, spacing: 12) {
                            PhosphorIcon(glyph: .person, size: 17, weight: .light)
                                .foregroundStyle(Theme.tealInk)
                            Text("当前使用本机或房间云库，登录后可在其他设备同步云档。")
                                .font(Theme.caption)
                                .foregroundStyle(Theme.ink2)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 4)
                            EditorialTactileButton(title: "登录", solid: true, compact: true) { onOpenAuth() }
                        }
                        .padding(.horizontal, inset)
                        .padding(.vertical, 13)
                    }
                    .padding(.horizontal, Theme.Layout.pageInset)
                }

                SealButton(
                    title: uploading ? "正在压缩上传至云端…" : ((model.state == nil && !model.hasSave) ? "进入世界后即可上传云端" : "上传当前世界至云端"),
                    busy: uploading,
                    disabled: uploading || busyCardId != nil || (model.state == nil && !model.hasSave)
                ) {
                    Task { await uploadCurrent() }
                }
                .padding(.horizontal, Theme.Layout.pageInset)

                HStack(alignment: .center) {
                    SectionLabel("云端卷宗列表（\(saves.count)）", inset: false)
                    Spacer()
                    EditorialTactileButton(
                        title: loading ? "读取中…" : "刷新列表",
                        icon: .refresh,
                        compact: true,
                        disabled: loading || uploading || busyCardId != nil
                    ) {
                        Task { await refreshList(showResultToast: true) }
                    }
                }
                .padding(.horizontal, Theme.Layout.pageInset)

                if let err = errorMessage {
                    Text(err)
                        .font(Theme.label)
                        .foregroundStyle(Theme.seal)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, Theme.Layout.pageInset)
                }

                if loading && saves.isEmpty {
                    Group2 {
                        HStack(spacing: 10) {
                            InkBusy().frame(width: 22, height: 22)
                            Text("正在读取云端卷宗…")
                                .font(Theme.label)
                                .foregroundStyle(Theme.ink2)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, inset)
                        .padding(.vertical, 16)
                    }
                    .padding(.horizontal, Theme.Layout.pageInset)
                } else if saves.isEmpty && errorMessage == nil {
                    Group2 {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("云端架上尚空")
                                .font(Theme.serif(16))
                                .foregroundStyle(Theme.ink)
                            Text("上传本机进度后，可在另一台设备登录同一账号或通过原房间找回。")
                                .font(Theme.caption)
                                .foregroundStyle(Theme.ink2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, inset)
                        .padding(.vertical, 16)
                    }
                    .padding(.horizontal, Theme.Layout.pageInset)
                } else if !saves.isEmpty {
                    PalaceDatedRows(items: saves, date: \.savedDate) { saveRow($0) }
                }

                EditorialTactileButton(title: "查看本机历史卷宗", icon: .archive, compact: true, fullWidth: true) {
                    onOpenArchive()
                }
                .disabled(busyCardId != nil || uploading)
                .padding(.horizontal, Theme.Layout.pageInset)
            }
            .palaceRestoreConfirmation(card: $openingCloud, model: model) { card in
                Task { await openCard(card) }
            }
            .task {
                if !loadedOnce {
                    await refreshList(showResultToast: false)
                }
            }
            .gameDialog(
                item: $deletingCard,
                title: { "确认从云端删除「\($0.title)」？" },
                message: { _ in "删除后无法恢复。" },
                seal: "删",
                cancelTitle: "留着",
                actions: { target in
                    [
                        .destructive("确认删除") {
                            Task { await deleteCard(target) }
                        }
                    ]
                }
            )
        }
    }

    private var quotaHeaderCard: some View {
        let ratio = min(1.0, Double(usedCount) / Double(max(1, quotaTotal)))
        let nearFull = usedCount >= quotaTotal
        return Group2 {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(platform.isLoggedIn ? "账号专属云档库" : "云端卷宗空间")
                            .font(Theme.serif(16))
                            .foregroundStyle(Theme.ink)
                        Text(platform.isLoggedIn ? "国内专线直传 · 跨设备随时同步" : "登录账号可获 20 卷独立配额")
                            .font(Theme.caption)
                            .foregroundStyle(Theme.ink2)
                    }
                    Spacer(minLength: 6)
                    EditorialValueText("已用 \(usedCount) / \(quotaTotal) 卷", size: 15, color: nearFull ? Theme.seal : Theme.ink)
                }
                InkBar(fraction: ratio, color: nearFull ? Theme.seal : Theme.jade, height: 3.5)
            }
            .padding(.horizontal, GiltTokens.Space.cardPadding)
            .padding(.vertical, 14)
        }
        .padding(.horizontal, Theme.Layout.pageInset)
    }

    private func saveRow(_ card: CloudSaveCard) -> some View {
        let isBusy = busyCardId == card.id
        return VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(card.title)
                        .font(Theme.serif(16))
                        .foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 6)
                    Text(card.sizeText)
                        .font(Theme.caption)
                        .foregroundStyle(Theme.ink2)
                        .monospacedDigit()
                }
                Text(saveMetaLine(card))
                    .font(Theme.caption)
                    .foregroundStyle(Theme.ink2)
                    .monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
                Text(saveDeviceLine(card))
                    .font(Theme.caption)
                    .foregroundStyle(Theme.ink2)
                    .monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 10) {
                EditorialTactileButton(
                    title: isBusy ? "展卷载入中…" : "展卷载入",
                    icon: .play,
                    solid: true,
                    compact: true,
                    fullWidth: true,
                    disabled: uploading || busyCardId != nil
                ) {
                    openingCloud = card
                }
                EditorialTactileButton(
                    title: "删除",
                    icon: .trash,
                    accent: true,
                    compact: true,
                    disabled: uploading || busyCardId != nil
                ) {
                    deletingCard = card
                }
            }
        }
        .padding(.vertical, 14)
    }

    private func saveMetaLine(_ c: CloudSaveCard) -> String {
        var parts: [String] = []
        if !c.date.isEmpty { parts.append(c.date) }
        if c.nations > 0 { parts.append("\(c.nations) 国") }
        if c.provinces > 0 { parts.append("\(c.provinces) 州") }
        if parts.isEmpty { parts.append("第 \(max(1, c.day)) 日") }
        return parts.joined(separator: " · ")
    }

    private func saveDeviceLine(_ c: CloudSaveCard) -> String {
        let dev = c.device.trimmingCharacters(in: .whitespacesAndNewlines)
        let timeStr = Self.formatTimestamp(c.savedDate)
        return dev.isEmpty ? "存盘于 \(timeStr)" : "\(dev) · \(timeStr)"
    }

    @MainActor
    private func refreshList(showResultToast: Bool) async {
        loading = true
        errorMessage = nil
        do {
            let source = CloudSaveClient.Source()
            let items = try await CloudSaveClient.list(using: source)
            guard !Task.isCancelled, source.current else { loading = false; return }
            saves = items
            loadedOnce = true
            if showResultToast {
                onToast("已刷新云端卷宗（共 \(saves.count) 卷）")
            }
        } catch {
            errorMessage = error.localizedDescription
        }
        loading = false
    }

    @MainActor
    private func uploadCurrent() async {
        uploading = true
        errorMessage = nil
        let res = await model.uploadCurrentToCloud()
        switch res {
        case .success(let card):
            saves.removeAll { $0.id == card.id }
            saves.insert(card, at: 0)
            loadedOnce = true
            await platform.refreshUserProfile()
            GameFeel.shared.notify(.success)
            onToast("已上传云档「\(card.title)」（\(card.sizeText)）")
        case .failure(let err):
            errorMessage = err.localizedDescription
            GameFeel.shared.notify(.error)
            onToast(err.localizedDescription)
        }
        uploading = false
    }

    @MainActor
    private func openCard(_ card: CloudSaveCard) async {
        busyCardId = card.id
        errorMessage = nil
        let err = await model.openCloudSave(card)
        busyCardId = nil
        if let err {
            errorMessage = err
            GameFeel.shared.notify(.error)
            onToast(err)
        } else {
            GameFeel.shared.notify(.success)
            onDismiss()
        }
    }

    @MainActor
    private func deleteCard(_ card: CloudSaveCard) async {
        busyCardId = card.id
        errorMessage = nil
        do {
            let source = CloudSaveClient.Source()
            try await CloudSaveClient.delete(card, using: source)
            guard source.current else { busyCardId = nil; return }
            withAnimation(Motion.fade) { saves.removeAll { $0.id == card.id } }
            await platform.refreshUserProfile()
            GameFeel.shared.notify(.success)
            onToast("已删除云端卷宗「\(card.title)」")
        } catch {
            errorMessage = error.localizedDescription
            GameFeel.shared.notify(.error)
            onToast(error.localizedDescription)
        }
        busyCardId = nil
    }
}

// MARK: - 页签三：云更新与全网多源下载中枢（版本中心 / 选装街区 / 热更 / 节点测速）

private struct HubUpdateTabView: View {
    @ObservedObject var platform: OnlinePlatform
    @ObservedObject var hotPack: HotPackManager
    @ObservedObject var model: GameModel
    @ObservedObject var cloud = CloudConfig.shared
    let onOpenAppUpdate: () -> Void
    let onOpenHotUpdate: () -> Void
    let onShowNotes: () -> Void
    let onToast: (String) -> Void

    @State private var checkingAll = false
    @State private var openingHot = false
    @State private var showSettlementPacks = false
    @State private var showMirrorsAndLore = false

    var body: some View {
        let inset = GiltTokens.Space.cardPadding
        ViewBoundary {
            VStack(alignment: .leading, spacing: 16) {
                clientVersionCard
                    .background {
                        if ShotTour.on {
                            ShotTour.HubAnchor(page: .download)
                                .allowsHitTesting(false)
                        }
                    }

                VStack(alignment: .leading, spacing: 10) {
                    SectionLabel("城市与街区")
                    EditorialTactileButton(title: "选装高清街区与管理空间", icon: .fortress, fullWidth: true) {
                        showSettlementPacks = true
                    }
                    .padding(.horizontal, Theme.Layout.pageInset)
                }

                hotPackCard

                Group2 {
                    VStack(alignment: .leading, spacing: 0) {
                        Button {
                            GameFeel.shared.tap()
                            withAnimation(Motion.panel) { showMirrorsAndLore.toggle() }
                        } label: {
                            HStack(spacing: 10) {
                                PhosphorIcon(glyph: .speed, size: 16, weight: .light)
                                    .foregroundStyle(Theme.tealInk)
                                Text("下载线路与资源详情")
                                    .font(Theme.serif(15.5))
                                    .foregroundStyle(Theme.ink)
                                Spacer()
                                PhosphorIcon(glyph: .chevronDown, size: 15, weight: .light)
                                    .foregroundStyle(Theme.ink2)
                                    .rotationEffect(.degrees(showMirrorsAndLore ? 180 : 0))
                            }
                            .padding(.horizontal, inset)
                            .padding(.vertical, 14)
                            .frame(minHeight: 48)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.giltRow)

                        if showMirrorsAndLore {
                            HubCardRule()
                            VStack(alignment: .leading, spacing: 16) {
                                mirrorProbeSection
                                loreAndTuningSection
                            }
                            .padding(.horizontal, inset)
                            .padding(.vertical, 14)
                        }
                    }
                }
                .padding(.horizontal, Theme.Layout.pageInset)
            }
            .sheet(isPresented: $showSettlementPacks) {
                SettlementPackView()
                    .presentationDetents([.large])
                    .presentationCornerRadius(Theme.Control.cornerSheet)
                    .presentationBackground { MemorialPaper() }
                    .presentationDragIndicator(.hidden)
            }
        }
    }

    // Card 1: 客户端版本中心
    private var clientVersionCard: some View {
        let rowInset: CGFloat = GiltTokens.Space.cardPadding - 4
        return VStack(alignment: .leading, spacing: 10) {
            SectionLabel("客户端版本中心")
            Group2 {
                VStack(spacing: 0) {
                    Row(
                        label: "当前已装版本",
                        value: "v\(OnlinePlatform.currentVersionString)（构建 \(OnlinePlatform.currentBuildNumber)）"
                    )
                    Divider2()
                    if let info = platform.updateInfo {
                        Row(
                            label: "云端最新版本",
                            value: "v\(info.latestVersion)（构建 \(info.latestBuild)）" + (info.hasAppUpdate ? " · 可更新" : " · 已最新")
                        )
                        Divider2()
                        Row(
                            label: "发布日期 / 体积",
                            value: String(format: "%@ · %.1f MB", info.releaseDate.isEmpty ? "正式版" : info.releaseDate, info.ipaSizeMB)
                        )
                        if !info.releaseNotes.isEmpty {
                            Divider2()
                            VStack(alignment: .leading, spacing: 6) {
                                Text("新版更新摘要")
                                    .font(Theme.caption)
                                    .foregroundStyle(Theme.seal)
                                ForEach(Array(info.releaseNotes.prefix(3).enumerated()), id: \.offset) { _, line in
                                    HStack(alignment: .top, spacing: 6) {
                                        Text("·").font(Theme.label).foregroundStyle(Theme.seal)
                                        Text(line)
                                            .font(Theme.label)
                                            .foregroundStyle(Theme.ink)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 12)
                        }
                    } else {
                        Row(
                            label: "云端最新版本",
                            value: (platform.checkingUpdate || checkingAll) ? "正在连接云端…" : "未获取（点下方检测）"
                        )
                    }

                    if platform.downloadingIPA || !platform.downloadDetail.isEmpty || platform.ipaStatus.file != nil {
                        Divider2()
                        IPATransferCard(platform: platform, onOpenDetails: onOpenAppUpdate)
                            .padding(.vertical, 4)
                    }
                }
                .padding(.horizontal, rowInset)
            }
            .padding(.horizontal, Theme.Layout.pageInset)

            VStack(spacing: 10) {
                if let info = platform.updateInfo, info.hasAppUpdate {
                    SealButton(title: "查看更新与安装包 · v\(info.latestVersion)") {
                        onOpenAppUpdate()
                    }
                } else {
                    EditorialTactileButton(
                        title: "查看新版详情 / 手动重下安装包",
                        icon: .export,
                        compact: false,
                        fullWidth: true
                    ) {
                        onOpenAppUpdate()
                    }
                }

                HStack(spacing: 10) {
                    EditorialTactileButton(
                        title: (checkingAll || platform.checkingUpdate || hotPack.checking) ? "检测中…" : "检测云端更新",
                        icon: .refresh,
                        solid: platform.updateInfo?.hasAppUpdate != true,
                        compact: true,
                        fullWidth: true,
                        disabled: checkingAll || platform.checkingUpdate || hotPack.checking
                    ) {
                        Task {
                            checkingAll = true
                            let check = await platform.checkClientRelease()
                            if check.applied { await model.applyCloud() }
                            let hasPack = await hotPack.checkManifest(autoPrompt: false)
                            checkingAll = false
                            if platform.updateInfo?.hasAppUpdate == true {
                                onOpenAppUpdate()
                            } else if hasPack {
                                onOpenHotUpdate()
                            } else if !check.checked {
                                onToast("未能核实客户端版本，请检查网络后重试")
                            } else if hotPack.errorMessage != nil {
                                onToast("客户端已是最新，资源版本暂时无法确认")
                            } else {
                                GameFeel.shared.notify(.success)
                                onToast("客户端 v\(OnlinePlatform.currentVersionString) 与热更资源均已是最新")
                            }
                        }
                    }

                    EditorialTactileButton(title: "历代更新志", icon: .chronicle, compact: true, fullWidth: true) {
                        onShowNotes()
                    }
                }
            }
            .padding(.horizontal, Theme.Layout.pageInset)
        }
    }

    // Card 2: 典藏资源热更
    private var hotPackCard: some View {
        let rowInset: CGFloat = GiltTokens.Space.cardPadding - 4
        let totalLabel = hotPack.manifest.map { HotPackManager.formatBytes($0.totalBytes) } ?? "待核实"
        return VStack(alignment: .leading, spacing: 10) {
            SectionLabel("典藏资源 · \(totalLabel)")
            Group2 {
                VStack(spacing: 0) {
                    Row(
                        label: "资源热更状态",
                        value: hotPack.hasPendingUpdate
                            ? "待更新 \(HotPackManager.formatBytes(hotPack.pendingBytes))（\(hotPack.pendingFiles.count) 项）"
                            : (hotPack.installedVersion > 0 ? "已是最新（v\(hotPack.installedVersion)）" : "尚未下载完整包")
                    )
                    Divider2()
                    Row(
                        label: "本地已装典藏包",
                        value: hotPack.installedTotalBytes > 0
                            ? "\(HotPackManager.formatBytes(hotPack.installedTotalBytes)) · +\(hotPack.extraScenarios.count) 套扩展剧本"
                            : "尚未下载（含配乐 / 长卷 / 扩展剧本）"
                    )
                    Divider2()
                    Row(
                        label: "当前加速源",
                        value: hotPack.activeCDNName.isEmpty ? "多源自动择优" : hotPack.activeCDNName
                    )
                    if hotPack.updating || !hotPack.statusMessage.isEmpty {
                        Divider2()
                        VStack(alignment: .leading, spacing: 7) {
                            HStack {
                                Text(hotPack.statusMessage)
                                    .font(Theme.caption)
                                    .foregroundStyle(Theme.ink2)
                                    .monospacedDigit()
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer()
                                if hotPack.updating {
                                    Button("暂停") { hotPack.cancelHotUpdate() }
                                        .font(Theme.caption)
                                        .foregroundStyle(Theme.seal)
                                        .buttonStyle(.giltSubtle)
                                }
                            }
                            if hotPack.updating || hotPack.progress > 0 {
                                InkBar(fraction: hotPack.progress, color: hotPack.progress >= 1 ? Theme.jade : Theme.seal, height: 3.5)
                            }
                        }
                        .padding(.horizontal, 4)
                        .padding(.vertical, 12)
                    }
                }
                .padding(.horizontal, rowInset)
            }
            .padding(.horizontal, Theme.Layout.pageInset)

            HStack(spacing: 10) {
                EditorialTactileButton(
                    title: hotPack.updating
                        ? "查看热更进度（\(Int(hotPack.progress * 100))%）"
                        : (openingHot ? "读取清单…" : (hotPack.hasPendingUpdate ? "立即热更（\(HotPackManager.formatBytes(hotPack.pendingBytes))）" : "检查 / 打开热更新面板")),
                    icon: .lightning,
                    solid: hotPack.hasPendingUpdate,
                    compact: true,
                    fullWidth: true,
                    disabled: openingHot
                ) {
                    if hotPack.manifest != nil {
                        onOpenHotUpdate()
                    } else {
                        Task {
                            openingHot = true
                            _ = await hotPack.checkManifest(autoPrompt: false)
                            openingHot = false
                            if hotPack.manifest != nil {
                                onOpenHotUpdate()
                            } else {
                                onToast(hotPack.errorMessage ?? "热更清单获取失败，请检查网络")
                            }
                        }
                    }
                }

                if hotPack.installedTotalBytes > 0 {
                    EditorialTactileButton(title: "清理缓存", icon: .trash, compact: true) {
                        if hotPack.clearCache() { onToast("已清理本地热更资源缓存") }
                        else { onToast(hotPack.errorMessage ?? "暂时不能清理") }
                    }
                }
            }
            .padding(.horizontal, Theme.Layout.pageInset)
        }
    }

    // 折叠卡内：加速线路测速矩阵（无嵌套卡片、严格同心芯片圆角）
    private var mirrorProbeSection: some View {
        let cols = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 8) {
                Text("加速线路测速")
                    .font(Theme.serif(15))
                    .foregroundStyle(Theme.ink)
                Spacer()
                if platform.downloadingIPA {
                    let speedLabel = platform.downloadSpeedMBs > 0.05
                        ? String(format: "下载 · %.1f MB/s", platform.downloadSpeedMBs)
                        : "正在准备下载"
                    HubBadgeTag(text: speedLabel, tint: Theme.jade)
                }
            }

            if platform.mirrorResults.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 8) {
                        if platform.probingMirrors {
                            InkBusy(tint: Theme.seal, track: Theme.hairline).frame(width: 28)
                        }
                        Text(platform.probingMirrors ? "正在并发测速国内镜像与边缘节点…" : "尚未测速全网加速线路")
                            .font(Theme.body)
                            .foregroundStyle(Theme.ink)
                    }
                    Text("测速数值与实际下载进度分开统计，暂停后可更换兼容节点续传。")
                        .font(Theme.caption)
                        .foregroundStyle(Theme.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.wash.opacity(0.6), in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous)
                        .strokeBorder(Theme.hairline, lineWidth: 0.7)
                )
            } else {
                LazyVGrid(columns: cols, spacing: 10) {
                    ForEach(Array(platform.mirrorResults.enumerated()), id: \.element.id) { idx, node in
                        mirrorMatrixCell(node, isBest: idx == 0 && node.ok)
                    }
                }
            }

            EditorialTactileButton(
                title: platform.probingMirrors ? "全网测速中…" : "一键测速全网加速线路",
                icon: .speed,
                solid: platform.mirrorResults.isEmpty,
                compact: true,
                fullWidth: true,
                disabled: platform.probingMirrors
            ) {
                Task {
                    await platform.probeDownloadMirrors()
                    if let best = platform.mirrorResults.first(where: { $0.ok }) {
                        let lat = best.latencyMs.map { "\($0)ms" } ?? ""
                        GameFeel.shared.notify(.success)
                        onToast("测速完成 · 最优线路：\(best.name)（\(best.speedText)" + (lat.isEmpty ? "）" : " · \(lat)）"))
                    } else {
                        onToast("全网线路测速完成，请检查网络连接")
                    }
                }
            }
        }
    }

    private func mirrorMatrixCell(_ node: MirrorProbeResult, isBest: Bool) -> some View {
        let activeNode = platform.downloadingIPA && !platform.activeDownloadNode.isEmpty && platform.activeDownloadNode == node.name
        let cellShape = RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous)
        return VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .center, spacing: 6) {
                Circle()
                    .fill(node.ok ? (isBest || activeNode ? Theme.jade : Theme.ink2.opacity(0.65)) : Theme.seal.opacity(0.6))
                    .frame(width: 6, height: 6)
                Text(node.name)
                    .font(Theme.serif(14))
                    .foregroundStyle(node.ok ? Theme.ink : Theme.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 2)
                if activeNode {
                    Text("下载中")
                        .font(Theme.caption)
                        .foregroundStyle(Theme.seal)
                } else if isBest {
                    Text("最优")
                        .font(Theme.caption)
                        .foregroundStyle(Theme.jade)
                }
            }

            if node.ok {
                HStack(spacing: 6) {
                    HubBadgeTag(text: node.speedText, tint: Theme.jade)
                    if let ms = node.latencyMs {
                        Text("\(ms)ms")
                            .font(Theme.caption)
                            .foregroundStyle(Theme.ink2)
                            .monospacedDigit()
                    }
                    Spacer(minLength: 0)
                }
            } else {
                Text(node.speedText)
                    .font(Theme.caption)
                    .foregroundStyle(Theme.seal)
            }

            if node.ok && platform.updateInfo != nil {
                Button {
                    GameFeel.shared.tap()
                    platform.startIPADownload(preferredMirrorURL: node.url)
                    onOpenAppUpdate()
                } label: {
                    Text(platform.downloadingIPA ? (activeNode ? "当前线路" : "暂停后可选") : "用此源下载 ›")
                        .font(Theme.caption)
                        .foregroundStyle(isBest ? Theme.seal : Theme.tealInk)
                }
                .buttonStyle(.giltRow)
                .disabled(platform.downloadingIPA)
            }
        }
        .padding(11)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(isBest ? Theme.jade.opacity(0.06) : Theme.wash.opacity(0.55), in: cellShape)
        .overlay(
            cellShape.strokeBorder(
                activeNode ? Theme.seal.opacity(0.45) : (isBest ? Theme.jade.opacity(0.36) : Theme.hairline),
                lineWidth: 0.75
            )
        )
        .opacity(node.ok ? 1.0 : 0.65)
    }

    // 折叠卡内：热更典籍 & 云端平衡参数
    @ViewBuilder private var loreAndTuningSection: some View {
        if !hotPack.loreEntries.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("热更典籍 · 兵法与史话")
                    .font(Theme.serif(15))
                    .foregroundStyle(Theme.ink)
                ForEach(Array(hotPack.loreEntries.enumerated()), id: \.element.id) { idx, item in
                    if idx > 0 { Rectangle().fill(Theme.hairline).frame(height: 0.75) }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("【\(item.category)】\(item.title)")
                            .font(Theme.serif(15))
                            .foregroundStyle(Theme.ink)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(item.body)
                            .font(Theme.caption)
                            .foregroundStyle(Theme.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 6)
                }
            }
        }

        if let t = cloud.tuning {
            VStack(alignment: .leading, spacing: 4) {
                Text("云端生效平衡参数")
                    .font(Theme.serif(15))
                    .foregroundStyle(Theme.ink)
                    .padding(.bottom, 4)
                Row(label: "规则热更版本", value: "v\(max(platform.hotpatchVersion, cloud.version))")
                Divider2()
                Row(label: "战损 / 围城倍率", value: String(format: "%.1f× / %.1f×", t.lethality, t.siege))
                Divider2()
                Row(label: "战意 / 军团上限", value: String(format: "%.1f / %d 支", t.warEagerness, t.armyCap))
            }
        }
    }
}

// MARK: - 页签四：太史院驿报与兰台信匣

private struct HubNoticesTabView: View {
    @ObservedObject var platform: OnlinePlatform
    let onOpenAuth: () -> Void
    let onToast: (String) -> Void
    @State private var expandedMailId: Int?
    @State private var refreshing = false

    private var mergedAnnouncements: [AnnouncementItem] {
        var list = platform.announcements
        let curVer = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "17.1.1"
        let curBuild = Int((Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? "0") ?? 0
        let upd = platform.updateInfo
        let useCloud = (upd != nil && (upd?.latestBuild ?? 0) > curBuild && !(upd?.latestVersion.isEmpty ?? true))
        let targetVer = useCloud ? (upd?.latestVersion ?? curVer) : curVer
        let alreadyListed = list.contains {
            $0.title.contains(targetVer) || $0.content.contains(targetVer)
        }
        if !alreadyListed {
            let noteLines: [String]
            if useCloud, let cloudNotes = upd?.releaseNotes, !cloudNotes.isEmpty {
                noteLines = cloudNotes
            } else if let matched = ReleaseNotesSheet.notes.first(where: { $0.version == targetVer }) ?? ReleaseNotesSheet.notes.first {
                noteLines = matched.lines
            } else {
                noteLines = []
            }
            if !noteLines.isEmpty {
                let body = noteLines.prefix(6).map { "• \($0)" }.joined(separator: "\n")
                let synthetic = AnnouncementItem(
                    id: -1711,
                    badge: "最新公报",
                    title: "《列国纪》v\(targetVer) 正式发布",
                    content: body,
                    pinned: true,
                    createdAt: Date().timeIntervalSince1970 * 1000.0
                )
                list.insert(synthetic, at: 0)
            }
        }
        return list
    }

    var body: some View {
        let inset = GiltTokens.Space.cardPadding
        ViewBoundary {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center) {
                    SectionLabel("太史院公告", inset: false)
                    Spacer()
                    EditorialTactileButton(
                        title: refreshing ? "刷新中…" : "刷新驿报",
                        icon: .refresh,
                        compact: true,
                        disabled: refreshing
                    ) {
                        Task {
                            refreshing = true
                            _ = await platform.bootstrap(manual: true, autoPrompt: false)
                            if platform.isLoggedIn { await platform.refreshInbox() }
                            refreshing = false
                            onToast("驿报与兰台信匣已刷新")
                        }
                    }
                }
                .padding(.horizontal, Theme.Layout.pageInset)

                Group2 {
                    VStack(spacing: 0) {
                        if mergedAnnouncements.isEmpty {
                            Text("暂无最新公告")
                                .font(Theme.body)
                                .foregroundStyle(Theme.ink2)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, inset)
                                .padding(.vertical, 16)
                        } else {
                            ForEach(Array(mergedAnnouncements.enumerated()), id: \.element.id) { idx, item in
                                if idx > 0 { HubCardRule() }
                                VStack(alignment: .leading, spacing: 7) {
                                    HStack(alignment: .center, spacing: 8) {
                                        HubBadgeTag(text: item.badge, tint: item.pinned ? Theme.seal : Theme.ink2)
                                        Spacer(minLength: 6)
                                        Text(item.dateText)
                                            .font(Theme.caption)
                                            .foregroundStyle(Theme.ink2)
                                            .monospacedDigit()
                                    }
                                    Text(item.title)
                                        .font(Theme.serif(16))
                                        .foregroundStyle(Theme.ink)
                                        .fixedSize(horizontal: false, vertical: true)
                                    Text(item.content)
                                        .font(Theme.label)
                                        .foregroundStyle(Theme.ink2)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, inset)
                                .padding(.vertical, 14)
                            }
                        }
                    }
                }
                .padding(.horizontal, Theme.Layout.pageInset)

                SectionLabel("兰台信匣")
                Group2 {
                    VStack(spacing: 0) {
                        if !platform.isLoggedIn {
                            HStack(alignment: .center, spacing: 12) {
                                Text("登录账号后可接收系统诏书与通知。")
                                    .font(Theme.label)
                                    .foregroundStyle(Theme.ink2)
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 6)
                                EditorialTactileButton(title: "登录", solid: true, compact: true) { onOpenAuth() }
                            }
                            .padding(.horizontal, inset)
                            .padding(.vertical, 14)
                        } else if platform.inbox.isEmpty {
                            Text("信匣尚空")
                                .font(Theme.body)
                                .foregroundStyle(Theme.ink2)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, inset)
                                .padding(.vertical, 16)
                        } else {
                            ForEach(Array(platform.inbox.enumerated()), id: \.element.id) { idx, mail in
                                if idx > 0 { HubCardRule() }
                                Button {
                                    GameFeel.shared.tap()
                                    expandedMailId = (expandedMailId == mail.id) ? nil : mail.id
                                    if !mail.read { Task { await platform.markMailRead(mail) } }
                                } label: {
                                    VStack(alignment: .leading, spacing: 5) {
                                        HStack(alignment: .center, spacing: 6) {
                                            if !mail.read {
                                                Circle().fill(Theme.seal).frame(width: 6, height: 6)
                                            }
                                            Text("落款：\(mail.sender)")
                                                .font(Theme.caption)
                                                .foregroundStyle(Theme.ink2)
                                            Spacer(minLength: 6)
                                            Text(mail.dateText)
                                                .font(Theme.caption)
                                                .foregroundStyle(Theme.ink2)
                                                .monospacedDigit()
                                        }
                                        Text(mail.title)
                                            .font(Theme.serif(15.5))
                                            .foregroundStyle(Theme.ink)
                                            .fixedSize(horizontal: false, vertical: true)
                                        if expandedMailId == mail.id {
                                            Text(mail.content)
                                                .font(Theme.body)
                                                .foregroundStyle(Theme.ink)
                                                .fixedSize(horizontal: false, vertical: true)
                                                .padding(.top, 4)
                                        }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, inset)
                                    .padding(.vertical, 13)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.giltRow)
                            }
                        }
                    }
                }
                .padding(.horizontal, Theme.Layout.pageInset)
            }
        }
    }
}

// MARK: - 页签五：天下史榜（甲乙丙名次徽章 + 铭刻青史）

private struct HubLeaderboardTabView: View {
    @ObservedObject var platform: OnlinePlatform
    @ObservedObject var model: GameModel
    let onOpenAuth: () -> Void
    let onToast: (String) -> Void

    @State private var category = "provinces"
    @State private var reporting = false
    @State private var refreshing = false

    var body: some View {
        let inset = GiltTokens.Space.cardPadding
        ViewBoundary {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center, spacing: 10) {
                    ChipPicker(
                        items: [("provinces", "疆域霸业"), ("years", "历世长存"), ("exp", "史官品秩")],
                        selection: $category
                    )
                    EditorialTactileButton(title: refreshing ? "…" : "刷新", icon: .refresh, compact: true, disabled: refreshing) {
                        Task {
                            refreshing = true
                            await platform.refreshLeaderboard(category: category)
                            refreshing = false
                            onToast("天下史榜已刷新")
                        }
                    }
                }
                .padding(.horizontal, Theme.Layout.pageInset)
                .task(id: category) {
                    await platform.refreshLeaderboard(category: category)
                }

                Group2 {
                    VStack(spacing: 0) {
                        if platform.leaderboard.isEmpty {
                            Text("史榜虚位以待，进入一局世界即可点击下方「铭刻当前世界入天下史榜」。")
                                .font(Theme.body)
                                .foregroundStyle(Theme.ink2)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, inset)
                                .padding(.vertical, 18)
                        } else {
                            ForEach(Array(platform.leaderboard.enumerated()), id: \.element.id) { idx, e in
                                if idx > 0 { HubCardRule() }
                                let isTop3 = e.rank <= 3
                                let medalShape = RoundedRectangle(cornerRadius: GiltTokens.Radius.chip - 2, style: .continuous)
                                HStack(alignment: .center, spacing: 10) {
                                    Text(e.rank == 1 ? "甲" : e.rank == 2 ? "乙" : e.rank == 3 ? "丙" : "\(e.rank)")
                                        .font(Theme.serif(isTop3 ? 15 : 13.5))
                                        .foregroundStyle(isTop3 ? Theme.tealInk : Theme.ink2)
                                        .monospacedDigit()
                                        .frame(width: 28, height: 28)
                                        .background(isTop3 ? GiltTokens.Palette.goldWash : Theme.wash.opacity(0.65), in: medalShape)
                                        .overlay(
                                            medalShape.strokeBorder(
                                                isTop3 ? Theme.tealInk.opacity(0.35) : Theme.hairline,
                                                lineWidth: 0.7
                                            )
                                        )

                                    PlayerSealBadge(char: e.sealChar, style: e.sealStyle, size: 30, filled: e.rank == 1)

                                    VStack(alignment: .leading, spacing: 3) {
                                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                                            Text(e.nickname)
                                                .font(Theme.serif(15.5))
                                                .foregroundStyle(Theme.ink)
                                                .fixedSize(horizontal: false, vertical: true)
                                            Text(e.rankTitle)
                                                .font(Theme.caption)
                                                .foregroundStyle(isTop3 ? Theme.tealInk : Theme.ink2)
                                        }
                                        if !e.worldTitle.isEmpty {
                                            Text("\(e.worldTitle) · \(e.topNation)")
                                                .font(Theme.caption)
                                                .foregroundStyle(Theme.ink2)
                                                .fixedSize(horizontal: false, vertical: true)
                                        }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)

                                    EditorialValueText(
                                        category == "years" ? "\(e.yearsElapsed) 载" : (category == "exp" ? "\(e.exp) 功勋" : "\(e.provincesHeld) 州"),
                                        size: isTop3 ? 16.5 : 15,
                                        color: isTop3 ? Theme.tealInk : Theme.ink
                                    )
                                }
                                .padding(.horizontal, inset)
                                .padding(.vertical, 12)
                            }
                        }
                    }
                }
                .padding(.horizontal, Theme.Layout.pageInset)

                VStack {
                    if platform.isLoggedIn {
                        SealButton(
                            title: reporting ? "铭刻中…" : (model.state == nil ? "进入世界后即可铭刻入榜" : "铭刻当前世界入天下史榜"),
                            busy: reporting,
                            disabled: reporting || model.state == nil
                        ) {
                            Task { await engraveCurrentWorld() }
                        }
                    } else {
                        EditorialTactileButton(title: "登临账号后铭刻青史", icon: .crown, solid: true, fullWidth: true) { onOpenAuth() }
                    }
                }
                .padding(.horizontal, Theme.Layout.pageInset)
            }
        }
    }

    @MainActor
    private func engraveCurrentWorld() async {
        guard let s = model.state, let map = model.map else { return }
        reporting = true
        var held = [Int: Int]()
        for o in s.owners where o >= 0 { held[o, default: 0] += 1 }
        let topPair = held.max { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key }
        let topIdx = topPair?.key ?? -1
        let topProvs = topPair?.value ?? 0
        let topName = (topIdx >= 0 && map.meta.nations.indices.contains(topIdx)) ? map.meta.nations[topIdx].name : "无名"
        let title = "\(topName)之世"
        let err = await platform.reportWorldStats(
            worldTitle: title, topNation: topName, provincesHeld: topProvs,
            totalDays: s.day, nationsCount: held.count, warsCount: s.wars.count,
            wondersCount: s.wonders?.count ?? 0
        )
        reporting = false
        if let err { GameFeel.shared.notify(.error); onToast(err) }
        else { GameFeel.shared.notify(.success); onToast("「\(title)」已铭刻入天下史榜") }
    }
}
