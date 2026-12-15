import SwiftUI
import UIKit

struct IPAActivitySheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        IPAStore.sharedURL = url
        let controller = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        controller.completionWithItemsHandler = { _, completed, _, error in
            Task { @MainActor in
                IPAStore.recordShare(url, completed: completed && error == nil)
                if IPAStore.sharedURL == url { IPAStore.sharedURL = nil }
                NotificationCenter.default.post(name: .ipaStorageChanged, object: nil)
            }
        }
        return controller
    }
    static func dismantleUIViewController(_ controller: UIActivityViewController, coordinator: ()) {
        IPAStore.sharedURL = nil
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

struct IPAStorageControls: View {
    let onChanged: () -> Void
    @ObservedObject private var platform = OnlinePlatform.shared
    @AppStorage("updates.lastCleanup") private var lastCleanup = ""
    @State private var entries: [IPAStore.Entry] = []
    @State private var selection: IPAStore.Entry?
    @State private var sharing: IPAStore.Entry?
    @State private var notice = ""
    @State private var checking = false
    @State private var revision = 0

    private var inUse: Bool {
        checking || platform.downloadingIPA || sharing != nil || platform.downloadedIPAURL != nil
    }
    private func size(_ e: IPAStore.Entry) -> String {
        ByteCountFormatter.string(fromByteCount: e.allocated, countStyle: .file)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("游戏内安装包").font(Theme.body).foregroundStyle(Theme.ink)
            Text("新版首次正常打开后清理已安装的包。分片保留 7 天，系统也可能提前回收。签名工具和其他安装目录的副本在这里不可见。")
                .font(Theme.caption).foregroundStyle(GiltTokens.Palette.secondary)
            if !lastCleanup.isEmpty { Text(lastCleanup).font(Theme.caption) }
            if entries.isEmpty { Text("没有可管理的安装包").font(Theme.caption) }
            ForEach(entries) { e in
                VStack(alignment: .leading, spacing: 6) {
                    Text("\(e.version) · \(e.partial ? "下载分片" : "安装包") · \(size(e))").font(Theme.body)
                    if e.partial {
                        Text("保留到 \(e.expiry.formatted(date: .abbreviated, time: .shortened))").font(Theme.caption)
                    } else if let info = e.receipt?.share { Text(info).font(Theme.caption) }
                    HStack {
                        if !e.partial {
                            Button("重新分享") { checkAndShare(e) }.buttonStyle(.giltStandard)
                        }
                        Spacer()
                        Button(e.partial ? "删除分片" : "删除安装包") { selection = e }
                            .buttonStyle(.giltSubtle).foregroundStyle(Theme.seal)
                    }.disabled(inUse)
                }
            }
            if !notice.isEmpty { Text(notice).font(Theme.caption) }
        }
        .task(id: revision) {
            let rows = await Task.detached(priority: .utility) { IPAStore.list() }.value
            if !Task.isCancelled { entries = rows }
        }
        .onReceive(NotificationCenter.default.publisher(for: .ipaStorageChanged)) { _ in revision &+= 1 }
        .onChange(of: platform.downloadingIPA) { _, active in
            revision &+= 1
            if !active { onChanged() }
        }
        .sheet(item: $sharing) { item in IPAActivitySheet(url: item.url) }
        .gameDialog(
            item: $selection,
            title: { _ in "删除这份下载？" },
            message: { item in "\(item.version) · \(size(item))。删除后需要重新下载，不会删除存档。" },
            seal: "删",
            cancelTitle: "保留",
            actions: { item in
                [
                    .destructive("确认删除") {
                        do {
                            guard !inUse, let current = IPAStore.entry(at: item.url),
                                  current.modified == item.modified, current.bytes == item.bytes else { throw CocoaError(.fileWriteNoPermission) }
                            try IPAStore.discard(item.url)
                            notice = "已删除 \(size(item))，存档和作品均保留。"
                            onChanged()
                        } catch {
                            notice = "文件已变更或仍在使用，请刷新后重试。"
                            revision &+= 1
                        }
                    }
                ]
            }
        )
    }
    private func checkAndShare(_ e: IPAStore.Entry) {
        guard !inUse else { return }
        let remote = platform.updateInfo
        let matches = remote?.latestBuild == e.build && remote?.latestVersion == e.version
        let digest = matches ? (remote?.ipaSha256 ?? e.receipt?.sha256) : e.receipt?.sha256
        guard let expected = digest?.lowercased(), expected.count == 64 else {
            notice = "缺少可核对的摘要，请先到更新中心检查版本。"
            return
        }
        checking = true
        notice = "正在核对安装包…"
        Task {
            let actual = await Task.detached(priority: .userInitiated) { OnlinePlatform.sha256OfFile(at: e.url) }.value
            checking = false
            guard !inUse, actual == expected, let current = IPAStore.entry(at: e.url),
                  current.bytes == e.bytes, current.modified == e.modified else {
                notice = "安装包已变动、正在使用或校验不通过，请回更新中心复核。"
                return
            }
            notice = "分享后请在签名工具内完成安装。"
            sharing = e
        }
    }
}
