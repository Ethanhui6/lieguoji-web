import SwiftUI
import UIKit

/// 向下兼容别名：允许以 `AppUpdateSheet` 或 `CloudUpdateSheet` 唤起客户端版本更新卷轴。
typealias AppUpdateSheet = CloudUpdateSheet

// MARK: - 宋版朱砂丝带进度条与共享测速格式化器

private struct SongProgressRibbon: View {
    let progress: Double
    var completed: Bool { progress >= 0.999 }

    var body: some View {
        let clamped = min(1.0, max(0.0, progress.isFinite ? progress : 0))
        ZStack(alignment: .leading) {
            Capsule()
                .fill(Theme.wash)
            if clamped > 0.002 {
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: completed
                                ? [Theme.jade.opacity(0.85), Theme.jade]
                                : [Theme.tealInk.opacity(0.82), Theme.tealInk],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .scaleEffect(x: max(0.02, clamped), y: 1, anchor: .leading)
                    .animation(Motion.panel, value: clamped)
            }
        }
        .frame(height: 5.5)
        .clipShape(Capsule())
        .overlay(Capsule().strokeBorder(Theme.hairline, lineWidth: 0.5))
    }
}

private enum UpdateSpeedFormat {
    static func liveBytesPerSec(_ bps: Double) -> String {
        guard bps.isFinite, bps > 1024 else { return "" }
        let mb = bps / 1_048_576.0
        if mb >= 1.0 { return String(format: "%.1f MB/s", mb) }
        return "\(max(1, Int((bps / 1024.0).rounded()))) KB/s"
    }
}

// MARK: - 标题页极简热更进度条（纯 4.3 宣纸细墨风格）

struct HotpatchSyncBanner: View {
    @ObservedObject var platform: OnlinePlatform
    @ObservedObject var hotPack: HotPackManager

    var body: some View {
        if hotPack.updating {
            let speedStr = UpdateSpeedFormat.liveBytesPerSec(hotPack.speedBytesPerSec)
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    Text(hotPack.statusMessage.isEmpty ? "正在更新游戏资源…" : hotPack.statusMessage)
                        .font(Theme.caption)
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                        .monospacedDigit()
                    Spacer(minLength: 4)
                    if !speedStr.isEmpty {
                        Text(speedStr)
                            .font(Theme.caption)
                            .foregroundStyle(Theme.jade)
                            .monospacedDigit()
                    }
                    let pct = Int(min(1.0, max(0.0, hotPack.progress)) * 100)
                    Text("\(pct)%")
                        .font(Theme.caption)
                        .foregroundStyle(Theme.tealInk)
                        .monospacedDigit()
                }
                SongProgressRibbon(progress: min(1.0, max(0.0, hotPack.progress)))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Theme.paperLight.opacity(0.96), in: RoundedRectangle(cornerRadius: GiltTokens.Radius.note, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.note, style: .continuous).strokeBorder(Theme.line, lineWidth: 0.75))
        }
    }
}

// MARK: - 游戏内免换包资源热更新

struct HotUpdateSheet: View {
    @ObservedObject var hotPack: HotPackManager
    var onApplied: (() async -> Void)? = nil
    @Environment(\.dismiss) private var dismiss

    private var speedText: String {
        UpdateSpeedFormat.liveBytesPerSec(hotPack.speedBytesPerSec)
    }

    private var progressBytesText: String {
        let total = hotPack.transferBytes
        guard total > 0 else { return "" }
        return "\(HotPackManager.formatBytes(hotPack.downloadedBytes)) / \(HotPackManager.formatBytes(total))"
    }

    private var updateTitle: String {
        if hotPack.isInstalling { return "正在校验并安装…" }
        if hotPack.isPausing { return "正在保存进度…" }
        if hotPack.updating { return "资源下载中 · \(Int(hotPack.progress * 100))%" }
        if hotPack.checking { return "正在核对清单…" }
        if hotPack.canResume {
            let tier = hotPack.resumeTier.map { "\($0) 地图" } ?? "资源"
            let remaining = max(0, hotPack.transferBytes - hotPack.savedBytes)
            if remaining == 0 { return "继续校验并安装" }
            return "继续下载\(tier) · 剩余 \(HotPackManager.formatBytes(remaining))"
        }
        let bytes = hotPack.selectedPendingBytes
        if hotPack.selectedPendingFiles.isEmpty { return "请选择待更新模块" }
        return "下载所选资源 · \(HotPackManager.formatBytes(bytes))"
    }

    var body: some View {
        ViewBoundary {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    SheetHeader(
                        title: "游戏内资源热更新",
                        subtitle: hotPack.manifest?.releaseTag ?? "免换包 · 下载完成即刻生效",
                        seal: "更"
                    )

                    if let m = hotPack.manifest {
                        // 总览浮卡（Brass Fretlight Group2 单层发丝边）
                        Group2 {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack(alignment: .center, spacing: 10) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(hotPack.hasPendingUpdate ? "待同步典藏资源包" : "本地典藏包已是最新")
                                            .font(Theme.serif(16.5))
                                            .foregroundStyle(Theme.ink)
                                        Text(hotPack.hasPendingUpdate ? hotPack.pendingSummaryText : "完整体积 \(HotPackManager.formatBytes(m.totalBytes))（\(m.files.count) 项）")
                                            .font(Theme.caption)
                                            .foregroundStyle(Theme.ink2)
                                            .monospacedDigit()
                                    }
                                    Spacer(minLength: 6)
                                    PaperTag(
                                        text: hotPack.hasPendingUpdate ? "免换包热更" : "已同步",
                                        color: hotPack.hasPendingUpdate ? Theme.seal : Theme.jade,
                                        size: 11
                                    )
                                }

                                Rectangle().fill(Theme.hairline).frame(height: 0.75)

                                HStack(spacing: 12) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("加速线路")
                                            .font(Theme.caption)
                                            .foregroundStyle(Theme.ink2)
                                        Text(hotPack.activeCDNName.isEmpty ? "按实测速度选择" : hotPack.activeCDNName)
                                            .font(Theme.label)
                                            .foregroundStyle(Theme.jade)
                                            .lineLimit(1)
                                    }
                                    Spacer(minLength: 8)
                                    VStack(alignment: .trailing, spacing: 2) {
                                        Text("校验方式")
                                            .font(Theme.caption)
                                            .foregroundStyle(Theme.ink2)
                                        Text("断点续传 · SHA256")
                                            .font(Theme.label)
                                            .foregroundStyle(Theme.ink)
                                            .lineLimit(1)
                                    }
                                }

                                if !m.summary.isEmpty {
                                    Rectangle().fill(Theme.hairline).frame(height: 0.75)
                                    Text(m.summary)
                                        .font(Theme.label)
                                        .foregroundStyle(Theme.ink2)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .padding(GiltTokens.Space.cardPadding)
                        }
                        .padding(.horizontal, Theme.Layout.pageInset)

                        // 实际传输量和已落盘的进度分开显示。
                        if hotPack.updating || hotPack.progress > 0 || !hotPack.statusMessage.isEmpty {
                            hotDownloadTelemetryCard
                                .padding(.horizontal, Theme.Layout.pageInset)
                        }

                        // 已生效资产实时自检面板（让每次 1GB+ 热更的 Metal GPU / 核心引擎 / 音画挂载状态清晰可见）
                        if !hotPack.activeAssetReport.isEmpty {
                            activeAssetSelfCheckSection
                                .padding(.horizontal, Theme.Layout.pageInset)
                        }

                        HStack {
                            SectionLabel("本次包含典藏模块（\(m.modules.count)）", inset: false)
                                .monospacedDigit()
                            Spacer()
                            if !hotPack.updating && m.modules.count > 1 && hotPack.selectedModuleIds.count < m.modules.count {
                                Button("全选模块") {
                                    GameFeel.shared.tap()
                                    hotPack.selectAllModules()
                                }
                                .font(Theme.caption)
                                .foregroundStyle(Theme.seal)
                                .buttonStyle(.giltSubtle)
                            }
                        }
                        .padding(.horizontal, Theme.Layout.sectionInset)
                        Group2 {
                            ForEach(Array(m.modules.enumerated()), id: \.element.id) { idx, mod in
                                if idx > 0 {
                                    Rectangle()
                                        .fill(Theme.hairline)
                                        .frame(height: 0.75)
                                        .padding(.horizontal, GiltTokens.Space.cardPadding)
                                }
                                let checked = hotPack.isModuleSelected(mod.id)
                                Button {
                                    guard !hotPack.updating else { return }
                                    GameFeel.shared.tap()
                                    hotPack.toggleModule(mod.id)
                                } label: {
                                    HStack(alignment: .center, spacing: 12) {
                                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                                            .fill(checked ? Theme.commandSurface : Color.clear)
                                            .frame(width: 20, height: 20)
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                                    .strokeBorder(checked ? Theme.commandSurface : Theme.ink2.opacity(0.45), lineWidth: 1.2)
                                            )
                                            .overlay {
                                                if checked {
                                                    PhosphorIcon(glyph: .check, size: 11, weight: .fill)
                                                        .foregroundStyle(Theme.onAccent)
                                                }
                                            }
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(mod.name)
                                                .font(Theme.serif(15))
                                                .foregroundStyle(checked ? Theme.ink : Theme.ink2)
                                                .lineLimit(2)
                                                .fixedSize(horizontal: false, vertical: true)
                                            Text(mod.detail)
                                                .font(Theme.caption)
                                                .foregroundStyle(Theme.ink2)
                                                .lineLimit(2)
                                                .fixedSize(horizontal: false, vertical: true)
                                        }
                                        Spacer(minLength: 8)
                                        EditorialValueText(mod.sizeText, size: 14.5, color: checked ? Theme.ink : Theme.ink2)
                                            .fixedSize(horizontal: true, vertical: false)
                                    }
                                    .padding(.horizontal, GiltTokens.Space.cardPadding)
                                    .padding(.vertical, 12)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.giltRow)
                                .disabled(hotPack.updating)
                            }
                        }
                        .padding(.horizontal, Theme.Layout.pageInset)
                    } else if hotPack.updating || !hotPack.statusMessage.isEmpty {
                        hotDownloadTelemetryCard
                            .padding(.horizontal, Theme.Layout.pageInset)
                    }

                    if let err = hotPack.errorMessage {
                        HStack(spacing: 7) {
                            PhosphorIcon(glyph: .warning, size: 14, weight: .fill).foregroundStyle(Theme.seal)
                            Text(err).font(Theme.label).foregroundStyle(Theme.seal)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.horizontal, 12).padding(.vertical, 9)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.seal.opacity(0.06), in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous).strokeBorder(Theme.seal.opacity(0.28), lineWidth: 0.7))
                        .padding(.horizontal, Theme.Layout.pageInset)
                    }

                    VStack(spacing: 10) {
                        if hotPack.hasPendingUpdate {
                            if !hotPack.canResume {
                                SealButton(
                                    title: updateTitle,
                                    busy: hotPack.updating,
                                    disabled: hotPack.updating || hotPack.checking || hotPack.selectedPendingFiles.isEmpty
                                ) {
                                    hotPack.startHotUpdate(onApplied: onApplied)
                                }
                            }
                        } else if hotPack.manifest != nil {
                            SealButton(title: "已全部生效 · 返回游戏") {
                                dismiss()
                            }
                        }

                        if hotPack.updating {
                            EditorialTactileButton(title: "收起面板，继续游戏", icon: .play, compact: false, fullWidth: true) {
                                dismiss()
                            }
                        } else if hotPack.hasPendingUpdate {
                            Button {
                                hotPack.dismissPrompt()
                                dismiss()
                            } label: {
                                Text("稍后再更新")
                                    .font(Theme.label)
                                    .foregroundStyle(Theme.ink2)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 8)
                            }
                            .buttonStyle(.giltRow)
                        }
                    }
                    .padding(.horizontal, Theme.Layout.pageInset)
                }
                .padding(.bottom, 26)
            }
            .scrollIndicators(.hidden)
            .background(MemorialPaper().ignoresSafeArea())
        }
    }

    private var hotDownloadTelemetryCard: some View {
        Group2 {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if hotPack.updating && !speedText.isEmpty {
                        Text(speedText)
                            .font(Theme.serif(19))
                            .foregroundStyle(Theme.tealInk)
                            .monospacedDigit()
                    } else {
                        let hpPct = Int(min(1.0, max(0.0, hotPack.progress)) * 100)
                        Text(hotPack.isInstalling ? "校验中" : hotPack.progress >= 1 ? "同步完成" : "\(hpPct)%")
                            .font(Theme.serif(17))
                            .foregroundStyle(hotPack.progress >= 1 ? Theme.jade : Theme.ink)
                            .monospacedDigit()
                    }
                    if !progressBytesText.isEmpty {
                        Text(progressBytesText)
                            .font(Theme.caption)
                            .foregroundStyle(Theme.ink2)
                            .monospacedDigit()
                    }
                    Spacer(minLength: 6)
                    if hotPack.canPause {
                        Button {
                            GameFeel.shared.tap()
                            hotPack.cancelHotUpdate()
                        } label: {
                            Text("暂停")
                                .font(Theme.caption)
                                .foregroundStyle(Theme.tealInk)
                                .padding(.horizontal, 10)
                                .frame(minHeight: 44)
                                .background(Theme.tealInk.opacity(0.09), in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous)
                                        .strokeBorder(Theme.tealInk.opacity(0.28), lineWidth: 0.75)
                                )
                        }
                        .buttonStyle(.giltRow)
                    }
                }

                SongProgressRibbon(progress: hotPack.progress)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("资源下载进度")
                    .accessibilityValue("\(Int(hotPack.progress * 100))%，\(progressBytesText)")

                VStack(alignment: .leading, spacing: 5) {
                    if hotPack.canResume {
                        SealButton(title: updateTitle, disabled: hotPack.checking) {
                            hotPack.startHotUpdate(onApplied: onApplied)
                        }
                    } else if hotPack.canPause {
                        Text(hotPack.hasBackgroundTransfer
                             ? "大文件可由系统在后台下载。请勿从多任务界面划掉游戏。"
                             : "收起面板后可继续游戏。若离开应用，未完成的内容会在返回时接续。")
                            .font(Theme.caption)
                            .foregroundStyle(Theme.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                        if hotPack.savedBytes > 0 {
                            Text("已保存 \(HotPackManager.formatBytes(hotPack.savedBytes))")
                                .font(Theme.caption)
                                .foregroundStyle(Theme.ink2)
                                .monospacedDigit()
                        }
                    }
                    if !hotPack.activeCDNName.isEmpty {
                        HStack(spacing: 6) {
                            Text(hotPack.activeCDNName)
                                .font(Theme.caption)
                                .foregroundStyle(Theme.jade)
                                .lineLimit(1)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Theme.jade.opacity(0.10), in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                            Spacer(minLength: 4)
                            if hotPack.updating {
                                Text("\(Int(hotPack.progress * 100))%")
                                    .font(Theme.caption)
                                    .foregroundStyle(Theme.tealInk)
                                    .monospacedDigit()
                                    .fixedSize()
                            }
                        }
                    }
                    if !hotPack.statusMessage.isEmpty {
                        Text(hotPack.statusMessage)
                            .font(Theme.caption)
                            .foregroundStyle(Theme.ink2)
                            .monospacedDigit()
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(GiltTokens.Space.cardPadding)
        }
    }

    private var activeAssetSelfCheckSection: some View {
        let activeCount = hotPack.activeAssetReport.filter(\.active).count
        let totalCount = hotPack.activeAssetReport.count
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                SectionLabel("已生效资产实时自检（\(activeCount)/\(totalCount)）", inset: false)
                    .monospacedDigit()
                Spacer()
                if hotPack.mountedActiveBytes > 0 {
                    Text("已挂载 \(HotPackManager.formatBytes(hotPack.mountedActiveBytes))")
                        .font(Theme.caption)
                        .foregroundStyle(Theme.jade)
                        .monospacedDigit()
                }
            }
            Group2 {
                ForEach(Array(hotPack.activeAssetReport.enumerated()), id: \.element.id) { idx, item in
                    if idx > 0 {
                        Rectangle()
                            .fill(Theme.hairline)
                            .frame(height: 0.75)
                            .padding(.horizontal, GiltTokens.Space.cardPadding)
                    }
                    HStack(alignment: .top, spacing: 10) {
                        Circle()
                            .fill(item.active ? Theme.jade : Theme.ink2.opacity(0.30))
                            .frame(width: 8, height: 8)
                            .padding(.top, 5)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(item.title)
                                    .font(Theme.serif(14.5))
                                    .foregroundStyle(item.active ? Theme.ink : Theme.ink2)
                                Spacer(minLength: 4)
                                PaperTag(
                                    text: item.active ? (item.sizeBytes > 0 ? "已生效 · \(HotPackManager.formatBytes(item.sizeBytes))" : "已生效") : "待同步",
                                    color: item.active ? Theme.jade : Theme.ink2,
                                    size: 10
                                )
                                if !hotPack.updating && item.sizeBytes > 1_048_576 && item.id != "hot-rules" && item.id != "m3-content" {
                                    Button {
                                        GameFeel.shared.tap()
                                        hotPack.removeModule(item.id)
                                    } label: {
                                        Text("释放")
                                            .font(Theme.caption)
                                            .foregroundStyle(Theme.seal)
                                            .padding(.horizontal, 8)
                                            .frame(minHeight: 44)
                                            .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.giltRow)
                                }
                            }
                            Text(item.detail)
                                .font(Theme.caption)
                                .foregroundStyle(Theme.ink2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.horizontal, GiltTokens.Space.cardPadding)
                    .padding(.vertical, 10)
                }
            }
        }
        .onAppear { hotPack.refreshActiveAssetReport() }
    }
}

// MARK: - 客户端更新、线路选择与版本记录

struct CloudUpdateSheet: View {
    @ObservedObject var platform: OnlinePlatform
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss
    @State private var copiedLink = false
    @State private var copySerial = 0
    @State private var selectedMirrorURL: String? = nil
    @State private var expandedHistory = false
    @State private var extraVersions = [CloudChangelogEntry]()
    @Environment(\.accessibilityReduceMotion) private var reduceHistoryMotion

    private struct HistorySource: Equatable, Sendable {
        let cloud: [CloudChangelogEntry]
        let version: String
    }

    private let mirrorColumns = [
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8)
    ]

    var body: some View {
        ViewBoundary {
            if let info = platform.updateInfo {
                let source = HistorySource(cloud: platform.cloudChangelog, version: info.latestVersion)
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        SheetHeader(
                            title: info.hasAppUpdate ? "发现新版客户端" : "客户端已是最新",
                            subtitle: "v\(info.currentVersion) → v\(info.latestVersion)（构建 \(info.latestBuild)）",
                            seal: info.hasAppUpdate ? "新" : "阅"
                        )

                        versionHeroCard(info)
                            .padding(.horizontal, Theme.Layout.pageInset)

                        IPATransferCard(platform: platform, preferredMirrorURL: selectedMirrorURL,
                                        onMinimize: info.forceUpdate ? nil : { dismiss() })
                            .padding(.horizontal, Theme.Layout.pageInset)

                        // 多节点实时测速与一键切换矩阵
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(alignment: .center) {
                                SectionLabel("加速下载线路", inset: false)
                                Spacer()
                                EditorialTactileButton(
                                    title: platform.probingMirrors ? "测速中…" : "重新测速",
                                    icon: .speed,
                                    accent: true,
                                    compact: true,
                                    disabled: platform.probingMirrors || platform.downloadingIPA
                                ) {
                                    Task { await platform.probeDownloadMirrors() }
                                }
                            }

                            if platform.probingMirrors && platform.mirrorResults.isEmpty {
                                HStack(spacing: 10) {
                                    InkBusy(tint: Theme.tealInk, track: Theme.hairline).frame(width: 44)
                                    Text("正在并发测试国内镜像、边缘节点与源站吞吐…")
                                        .font(Theme.caption)
                                        .foregroundStyle(Theme.ink2)
                                }
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Theme.paperLight, in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.7))
                            } else if !platform.mirrorResults.isEmpty {
                                LazyVGrid(columns: mirrorColumns, spacing: 8) {
                                    ForEach(Array(platform.mirrorResults.enumerated()), id: \.element.id) { idx, mirror in
                                        mirrorPill(mirror, isBest: idx == 0 && mirror.ok)
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, Theme.Layout.pageInset)

                        // 多版本更新志卡片
                        if !info.releaseNotes.isEmpty || !extraVersions.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                SectionLabel("版本更新志", inset: false)

                                if !info.releaseNotes.isEmpty {
                                    changelogCard(
                                        version: info.latestVersion,
                                        date: info.releaseDate,
                                        tag: info.hasAppUpdate ? "新版" : "当前",
                                        lines: info.releaseNotes,
                                        accent: true
                                    )
                                }

                                if !extraVersions.isEmpty {
                                    let shownExtra = extraVersions.prefix(expandedHistory ? 9 : 1)
                                    ForEach(Array(shownExtra.enumerated()), id: \.element.id) { idx, entry in
                                        let entryTag: String? = (entry.version == info.currentVersion)
                                            ? "已装"
                                            : (idx == 0 ? "上一版" : nil)
                                        changelogCard(
                                            version: entry.version,
                                            date: entry.date ?? "",
                                            tag: entryTag,
                                            lines: entry.lines,
                                            accent: false
                                        )
                                    }
                                    if extraVersions.count > 1 {
                                        Button {
                                            GameFeel.shared.tap()
                                            withAnimation(reduceHistoryMotion ? nil : GiltMotion.segmentSlide) { expandedHistory.toggle() }
                                        } label: {
                                            HStack(spacing: 5) {
                                                Text(expandedHistory ? "收起往期记录" : "再看 \(min(8, extraVersions.count - 1)) 版更新")
                                                    .font(Theme.caption)
                                                PhosphorIcon(glyph: .chevronDown, size: 11, weight: .light)
                                                    .rotationEffect(.degrees(expandedHistory ? 180 : 0))
                                            }
                                            .foregroundStyle(Theme.ink2)
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 8)
                                            .background(Theme.paperLight.opacity(0.75), in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                                            .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.7))
                                        }
                                        .buttonStyle(.giltRow)
                                    }
                                }
                            }
                            .padding(.horizontal, Theme.Layout.pageInset)
                        }

                        VStack(spacing: 10) {
                            HStack(spacing: 10) {
                                if let web = info.preferredExternalURL {
                                    EditorialTactileButton(title: "浏览器下载", icon: .globe, compact: true, fullWidth: true) { openURL(web) }
                                }
                                EditorialTactileButton(
                                    title: copiedLink ? "已复制直链" : "复制直链",
                                    icon: copiedLink ? .check : .export,
                                    accent: copiedLink,
                                    compact: true,
                                    fullWidth: true
                                ) {
                                    let bestLink = bestCopyLink(for: info)
                                    UIPasteboard.general.string = bestLink
                                    copiedLink = true
                                    copySerial &+= 1
                                    GameFeel.shared.notify(.success)
                                }
                            }

                            if !info.forceUpdate {
                                Button {
                                    platform.dismissCurrentUpdatePrompt()
                                    dismiss()
                                } label: {
                                    Text("稍后再说")
                                        .font(Theme.label)
                                        .foregroundStyle(Theme.ink2)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 8)
                                }
                                .buttonStyle(.giltRow)
                            }
                        }
                        .padding(.horizontal, Theme.Layout.pageInset)
                    }
                    .padding(.bottom, 26)
                }
                .scrollIndicators(.hidden)
                .background(MemorialPaper().ignoresSafeArea())
                .onAppear {
                    platform.ipaSheetVisible = true
                    syncDefaultSelectedMirror()
                }
                .onDisappear { platform.ipaSheetVisible = false }
                .task(id: source) {
                    let next = await Task.detached(priority: .utility) {
                        ReleaseLedger.merge(local: ReleaseLedger.notes, cloud: source.cloud)
                            .filter { ReleaseLedger.compareSemver($0.version, source.version) < 0 }
                    }.value
                    if !Task.isCancelled { extraVersions = next }
                }
                .task(id: copySerial) {
                    guard copySerial > 0 else { return }
                    try? await Task.sleep(nanoseconds: 2_400_000_000)
                    guard !Task.isCancelled else { return }
                    copiedLink = false
                }
                .onChange(of: platform.mirrorResults) { _, _ in
                    syncDefaultSelectedMirror()
                }
                .sheet(item: Binding(
                    get: { platform.downloadedIPAURL.map(DownloadedIPAItem.init) },
                    set: { if $0 == nil { platform.downloadedIPAURL = nil } }
                )) { item in
                    IPAActivitySheet(url: item.url)
                }
            } else {
                VStack(spacing: 16) {
                    SheetHeader(
                        title: "检测云端版本",
                        subtitle: "v\(OnlinePlatform.currentVersionString)（构建 \(OnlinePlatform.currentBuildNumber)）",
                        seal: "更"
                    )
                    if platform.ipaStatus.file != nil || platform.downloadingIPA {
                        IPATransferCard(platform: platform).padding(.horizontal, Theme.Layout.pageInset)
                    }
                    Text(platform.checkingUpdate ? "正在核对版本…" : "暂未取得版本信息，可重试或打开正式发布页。")
                        .font(Theme.body)
                        .foregroundStyle(Theme.ink2)
                        .padding(.horizontal, Theme.Layout.pageInset)
                    SealButton(
                        title: platform.checkingUpdate ? "检测中…" : "立即检测并获取新版",
                        busy: platform.checkingUpdate,
                        disabled: platform.checkingUpdate
                    ) {
                        Task {
                            _ = await platform.checkClientRelease()
                            await platform.probeDownloadMirrors()
                        }
                    }
                    .padding(.horizontal, Theme.Layout.pageInset)
                    if let releases = URL(string: "https://github.com/Ethanhui6/lieguoji-web/releases/latest") {
                        Link("打开正式发布页", destination: releases)
                            .font(Theme.label).foregroundStyle(Theme.tealInk).frame(minHeight: 44)
                    }
                    EditorialTactileButton(title: "关闭", compact: false, fullWidth: true) {
                        dismiss()
                    }
                    .padding(.horizontal, Theme.Layout.pageInset)
                    Spacer()
                }
                .background(MemorialPaper().ignoresSafeArea())
                .task {
                    _ = await platform.bootstrap(manual: true, autoPrompt: false)
                }
            }
        }
    }

    private func versionHeroCard(_ info: AppUpdateInfo) -> some View {
        Group2 {
            VStack(alignment: .leading, spacing: 11) {
                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("当前版本").font(Theme.caption).foregroundStyle(Theme.ink2)
                        Text("v\(info.currentVersion)")
                            .font(Theme.serif(17))
                            .foregroundStyle(Theme.ink2)
                            .monospacedDigit()
                            .lineLimit(1)
                    }
                    PhosphorIcon(glyph: .chevronRight, size: 13, weight: .light)
                        .foregroundStyle(Theme.tealInk)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("云端新版").font(Theme.caption).foregroundStyle(Theme.tealInk)
                        Text("v\(info.latestVersion)")
                            .font(Theme.serif(19))
                            .foregroundStyle(Theme.tealInk)
                            .monospacedDigit()
                            .lineLimit(1)
                    }
                    Spacer(minLength: 6)
                    VStack(alignment: .trailing, spacing: 3) {
                        PaperTag(text: "后台可下载", color: Theme.jade, size: 10.5)
                        Text(String(format: "%.1f MB · Build %d", info.ipaSizeMB, info.latestBuild))
                            .font(Theme.caption)
                            .foregroundStyle(Theme.ink2)
                            .monospacedDigit()
                            .lineLimit(1)
                    }
                }

                Rectangle().fill(Theme.hairline).frame(height: 0.75)

                HStack(spacing: 12) {
                    HStack(spacing: 5) {
                        PhosphorIcon(glyph: .calendar, size: 12.5, weight: .light).foregroundStyle(Theme.ink2)
                        Text(info.releaseDate.isEmpty ? "正式版" : info.releaseDate)
                            .font(Theme.caption)
                            .foregroundStyle(Theme.ink2)
                            .monospacedDigit()
                    }
                    Spacer(minLength: 6)
                    if !platform.activeDownloadNode.isEmpty {
                        HStack(spacing: 4) {
                            Circle().fill(Theme.jade).frame(width: 5.5, height: 5.5)
                            Text(platform.activeDownloadNode)
                                .font(Theme.caption)
                                .foregroundStyle(Theme.jade)
                                .lineLimit(1)
                        }
                    } else if let best = platform.mirrorResults.first(where: { $0.ok }) {
                        HStack(spacing: 4) {
                            Circle().fill(Theme.jade).frame(width: 5.5, height: 5.5)
                            Text("优选：\(best.name)")
                                .font(Theme.caption)
                                .foregroundStyle(Theme.jade)
                                .lineLimit(1)
                        }
                    }
                }
            }
            .padding(GiltTokens.Space.cardPadding)
        }
    }

    private func changelogCard(version: String, date: String, tag: String?, lines: [String], accent: Bool) -> some View {
        Group2 {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 7) {
                    Text("v\(version)")
                        .font(Theme.serif(16.5))
                        .foregroundStyle(accent ? Theme.tealInk : Theme.ink)
                        .monospacedDigit()
                    if let tag, !tag.isEmpty {
                        PaperTag(text: tag, color: accent ? Theme.tealInk : Theme.ink2, size: 10)
                    }
                    Spacer(minLength: 4)
                    if !date.isEmpty {
                        Text(date)
                            .font(Theme.caption)
                            .foregroundStyle(Theme.ink2)
                            .monospacedDigit()
                    }
                }

                Rectangle().fill(Theme.hairline).frame(height: 0.75)

                VStack(alignment: .leading, spacing: 7) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { idx, line in
                        HStack(alignment: .top, spacing: 7) {
                            Text("\(idx + 1).")
                                .font(Theme.caption)
                                .foregroundStyle(accent ? Theme.tealInk : Theme.ink2)
                                .monospacedDigit()
                                .frame(width: 18, alignment: .trailing)
                            Text(line)
                                .font(Theme.label)
                                .foregroundStyle(Theme.ink)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            .padding(GiltTokens.Space.cardPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private func mirrorPill(_ mirror: MirrorProbeResult, isBest: Bool) -> some View {
        let isSelected = (selectedMirrorURL == mirror.url) || (selectedMirrorURL == nil && mirror.ok && platform.mirrorResults.first(where: { $0.ok })?.id == mirror.id)
        Button {
            guard mirror.ok, !platform.downloadingIPA else { return }
            GameFeel.shared.tap()
            selectedMirrorURL = mirror.url
            copiedLink = false
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 5) {
                    Circle()
                        .fill(mirror.ok ? (isBest ? Theme.jade : Theme.ink2.opacity(0.65)) : Theme.seal.opacity(0.45))
                        .frame(width: 5.5, height: 5.5)
                    Text(mirror.name)
                        .font(Theme.caption)
                        .foregroundStyle(mirror.ok ? (isSelected ? Theme.tealInk : Theme.ink) : Theme.ink2)
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    if isSelected && mirror.ok {
                        PhosphorIcon(glyph: .check, size: 11, weight: .fill)
                            .foregroundStyle(Theme.tealInk)
                    } else if isBest {
                        Text("优")
                            .font(Theme.sans(10))
                            .foregroundStyle(Theme.jade)
                    }
                }
                if mirror.ok {
                    HStack(spacing: 5) {
                        Text(mirror.speedText)
                            .font(Theme.sans(11.5))
                            .foregroundStyle(Theme.jade)
                            .monospacedDigit()
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Theme.jade.opacity(0.10), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        if let ms = mirror.latencyMs {
                            Text("\(ms)ms")
                                .font(Theme.caption)
                                .foregroundStyle(Theme.ink2)
                                .monospacedDigit()
                                .lineLimit(1)
                        }
                    }
                } else {
                    Text(mirror.speedText)
                        .font(Theme.caption)
                        .foregroundStyle(Theme.ink2.opacity(0.65))
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(
                isSelected && mirror.ok ? Theme.mark : GiltTokens.Palette.surfaceRaised,
                in: RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous)
                    .strokeBorder(isSelected && mirror.ok ? Theme.goldRim : Theme.hairline, lineWidth: isSelected && mirror.ok ? 1.0 : 0.75)
            )
            .opacity(mirror.ok ? 1.0 : 0.55)
        }
        .buttonStyle(.giltRow)
        .disabled(!mirror.ok || platform.downloadingIPA)
    }

    private func syncDefaultSelectedMirror() {
        if let cur = selectedMirrorURL,
           platform.mirrorResults.contains(where: { $0.url == cur && $0.ok }) {
            return
        }
        selectedMirrorURL = nil
    }

    private func bestCopyLink(for info: AppUpdateInfo) -> String {
        if let chosen = selectedMirrorURL, !chosen.isEmpty { return chosen }
        if let fastest = platform.mirrorResults.first(where: { $0.ok })?.url, !fastest.isEmpty { return fastest }
        if let firstMirror = info.ipaMirrors?.first(where: { !$0.isEmpty }) { return firstMirror }
        if !info.directIpaUrl.isEmpty { return info.directIpaUrl }
        if !info.webDownloadUrl.isEmpty { return info.webDownloadUrl }
        return info.downloadUrl
    }

    private struct DownloadedIPAItem: Identifiable {
        let url: URL
        var id: URL { url }
    }
}

/// Both entry points observe one download, including when the other sheet is closed.
struct IPATransferCard: View {
    @ObservedObject var platform: OnlinePlatform
    var preferredMirrorURL: String? = nil
    var onOpenDetails: (() -> Void)? = nil
    var onMinimize: (() -> Void)? = nil
    @AppStorage("updates.ipa.cellular") private var cellular = true
    @State private var deleting: IPAStore.Entry?
    @State private var storage = false

    private var status: IPATransfer.Status { platform.ipaStatus }
    private var local: (String, Int, Bool)? {
        status.file.flatMap { IPAStore.identity($0.lastPathComponent) }
    }
    private var sameBuild: Bool {
        guard let local, let update = platform.updateInfo else { return false }
        return local.1 == update.latestBuild && (local.0 == update.latestVersion || "v\(local.0)" == update.latestVersion)
    }
    private var label: String {
        if platform.updateInfo == nil { return "联网检查更新" }
        if !sameBuild { return local == nil ? "下载安装包" : "获取新版，保留旧包" }
        if status.ready { return "校验并重新分享" }
        if local?.2 == true && !status.canResume { return "查看无法续传的文件" }
        return status.canResume ? "继续下载" : "重新核对安装包"
    }
    private func size(_ n: Int64) -> String { ByteCountFormatter.string(fromByteCount: n, countStyle: .file) }
    private var counter: String {
        let received = min(status.total, max(status.received, status.committed))
        let remaining = max(0, status.total - received)
        let label = received > status.committed ? "已接收" : "已核对"
        var summary = "\(label) \(size(received)) / \(size(status.total))"
        if platform.downloadingIPA && platform.downloadSpeedMBs >= 0.05 {
            summary += String(format: " · %.1f MB/s", platform.downloadSpeedMBs)
            let seconds = Int(Double(remaining) / 1_048_576 / platform.downloadSpeedMBs)
            if seconds > 0 { summary += seconds < 60 ? " · 约 \(seconds) 秒" : " · 约 \((seconds + 59) / 60) 分钟" }
        } else if remaining > 0 { summary += " · 剩余 \(size(remaining))" }
        return summary
    }

    var body: some View {
        Group2 {
            VStack(alignment: .leading, spacing: 10) {
                if let local {
                    Text("v\(local.0) · 构建 \(local.1) · \(local.2 ? "下载分片" : "安装包")")
                        .font(Theme.body).foregroundStyle(Theme.ink)
                }
                if status.total > 0 {
                    if !status.ready {
                        SongProgressRibbon(progress: platform.downloadProgress)
                        Text(counter).font(Theme.caption).monospacedDigit()
                    } else {
                        Text("本地安装包 · \(size(status.total))").font(Theme.caption)
                    }
                }
                if let free = status.available {
                    Text("可用空间 \(size(free))").font(Theme.caption).foregroundStyle(Theme.ink2)
                }
                if !platform.downloadDetail.isEmpty {
                    Text(platform.downloadDetail)
                        .font(Theme.caption).foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !platform.downloadingIPA, let expiry = status.expiry {
                    Text("保留至 \(expiry.formatted(date: .abbreviated, time: .shortened))，系统可能提前回收。")
                        .font(Theme.caption).foregroundStyle(Theme.ink2)
                }
                if platform.downloadingIPA {
                    if !status.verifying {
                        HStack(spacing: 10) {
                            Button(platform.pausingIPA ? "正在暂停…" : "暂停下载") { platform.pauseIPADownload() }
                                .buttonStyle(.giltStandard).disabled(platform.pausingIPA)
                            if let onMinimize, !platform.pausingIPA {
                                Button("收起并继续", action: onMinimize).buttonStyle(.giltSubtle)
                            }
                        }
                        if !platform.pausingIPA {
                            Text("切到后台后由系统安排下载。请勿从多任务界面划掉游戏。")
                                .font(Theme.caption).foregroundStyle(Theme.ink2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    if !platform.activeDownloadNode.isEmpty {
                        Text(platform.activeDownloadNode).font(Theme.caption).foregroundStyle(Theme.ink2)
                    }
                } else {
                    Toggle("允许用蜂窝网络下载", isOn: $cellular)
                        .font(Theme.caption).tint(Theme.jade).disabled(platform.probingMirrors)
                    SealButton(title: label, disabled: platform.probingMirrors) {
                        if platform.updateInfo == nil {
                            Task { _ = await platform.bootstrap(manual: true, autoPrompt: false) }
                        } else if sameBuild, local?.2 == true, !status.canResume {
                            storage = true
                        } else {
                            platform.startIPADownload(preferredMirrorURL: preferredMirrorURL)
                            onOpenDetails?()
                        }
                    }
                    if let info = platform.updateInfo,
                       !IPAIdentity.validDigest(info.ipaSha256?.lowercased() ?? "") {
                        Text("缺少可校验的摘要。可重新检查版本或用浏览器下载。")
                            .font(Theme.caption).foregroundStyle(Theme.seal)
                        Button("重新检查版本") {
                            Task { _ = await platform.bootstrap(manual: true, autoPrompt: false) }
                        }.buttonStyle(.giltSubtle).disabled(platform.checkingUpdate)
                    }
                }
                HStack {
                    Button("安装包管理") { storage = true }.buttonStyle(.giltSubtle)
                    Spacer()
                    if let file = status.file, !platform.downloadingIPA {
                        Button(local?.2 == true ? "放弃下载" : "删除安装包") {
                            deleting = IPAStore.list().first { $0.url == file }
                            if deleting == nil { platform.refreshIPAStorage() }
                        }.buttonStyle(.giltSubtle).foregroundStyle(Theme.seal)
                    }
                }
            }
            .padding(GiltTokens.Space.cardPadding)
        }
        .sheet(isPresented: $storage) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    SheetHeader(title: "安装包管理", subtitle: "管理已下载的分片与安装包", seal: "储")
                    Group2 {
                        IPAStorageControls { platform.refreshIPAStorage() }
                            .padding(GiltTokens.Space.cardPadding)
                    }
                    .padding(.horizontal, Theme.Layout.pageInset)
                    EditorialTactileButton(title: "返回更新", compact: false, fullWidth: true) {
                        storage = false
                    }
                    .padding(.horizontal, Theme.Layout.pageInset)
                }
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
            .background(MemorialPaper().ignoresSafeArea())
            .presentationCornerRadius(Theme.Control.cornerSheet)
            .presentationBackground { MemorialPaper() }
            .presentationDragIndicator(.hidden)
        }
        .gameDialog(
            item: $deleting,
            title: { _ in "确认删除这份下载？" },
            message: { entry in
                "v\(entry.version) · 构建 \(entry.build) · \(entry.partial ? "下载分片" : "安装包") · 可释放 \(size(entry.allocated))。删除后需重新下载，存档和作品会保留。"
            },
            seal: "删",
            cancelTitle: "保留",
            actions: { entry in
                [.destructive("确认删除") { platform.discardIPA(entry) }]
            }
        )
    }
}
