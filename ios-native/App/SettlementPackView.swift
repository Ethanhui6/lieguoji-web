import SwiftUI

actor SettlementLibrary {
    static let shared = SettlementLibrary()
    private let archive = SettlementArchive.live
    private var active: String?

    func inspect(expire: Bool = false) -> [String:SettlementArchive.Status] {
        var records: [String:SettlementArchive.Status] = [:]
        for edition in SettlementEdition.catalog {
            if expire && active != edition.id { try? archive.expire(edition, now:Date()) }
            records[edition.id] = archive.status(edition)
        }
        return records
    }
    func remove(_ edition: SettlementEdition) throws {
        guard active != edition.id else { throw SettlementArchive.Fault.changed }
        try archive.discard(edition,includingInstalled:true)
    }
    func transfer(_ edition: SettlementEdition, update: @Sendable (Int) async -> Void) async throws {
        guard active == nil else { throw SettlementArchive.Fault.changed }
        active = edition.id
        defer { active = nil }
        if archive.installed(edition) != nil { return }
        let parent = archive.root.deletingLastPathComponent()
        let free = try? parent.resourceValues(forKeys:[.volumeAvailableCapacityForImportantUsageKey])
        try archive.prepare(edition, available:free?.volumeAvailableCapacityForImportantUsage)
        var saved = archive.status(edition).complete
        for i in edition.pieces.indices where archive.verified(edition,i) == nil {
            try Task.checkCancellation()
            let key = edition.pieces[i]
            let endpoint = "https://raw.githubusercontent.com/Ethanhui6/lieguoji-web/main/asset-pipeline/settlement/v1/"
            guard let url = URL(string:endpoint + key + ".bin") else { throw SettlementArchive.Fault.changed }
            var request = URLRequest(url:url, cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:25)
            request.setValue("identity", forHTTPHeaderField:"Accept-Encoding")
            let (data,response) = try await URLSession.shared.data(for:request)
            try Task.checkCancellation()
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw SettlementArchive.Fault.changed }
            try archive.save(data,for:edition,at:i)
            saved += data.count
            await update(saved)
        }
        try Task.checkCancellation()
        try archive.commit(edition)
    }
}

@MainActor private final class SettlementDownloads: ObservableObject {
    static let shared = SettlementDownloads()
    @Published var records: [String:SettlementArchive.Status] = [:]
    @Published var active: String?
    @Published var bytes = 0
    @Published var notice = ""
    private var job: Task<Void,Never>?
    func refresh() async {
        records = await SettlementLibrary.shared.inspect(expire:true)
    }
    func pause() { job?.cancel() }
    func apply(_ edition: SettlementEdition, remove: Bool = false) {
        guard active == nil else { return }
        active = edition.id
        bytes = records[edition.id]?.complete ?? 0
        notice = ""
        job = Task {
            do {
                if remove {
                    try await SettlementLibrary.shared.remove(edition)
                    notice = "已移除\(edition.name)的选装数据，保留基础城景。"
                } else {
                    try await SettlementLibrary.shared.transfer(edition) { value in
                        await MainActor.run { self.bytes = value }
                    }
                    notice = "\(edition.name)已安装，放大到街巷可见细部。"
                }
                NotificationCenter.default.post(name:.settlementDetailChanged,object:nil)
            } catch {
                notice = Task.isCancelled ? "已暂停，保留已校验的分片。" : error.localizedDescription
            }
            await refresh()
            active = nil
            job = nil
        }
    }
}

struct SettlementPackView: View {
    @ObservedObject private var downloads = SettlementDownloads.shared
    @Environment(\.dismiss) private var dismiss
    @State private var candidate: SettlementEdition?
    private func size(_ bytes: Int) -> String { ByteCountFormatter.string(fromByteCount:Int64(bytes),countStyle:.file) }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                SheetHeader(title: "城镇精绘", subtitle: "内置街巷与港口可离线游玩 · 按需选装", seal: "绘")
                VStack(alignment: .leading, spacing: 12) {
                    Text("选装后，近看能见到屋瓦接缝、檐边与窗楣。同一款建筑只需下载一次，所有剧本共用。")
                        .font(Theme.body).foregroundStyle(Theme.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                    if !downloads.notice.isEmpty {
                        Text(downloads.notice).font(Theme.body).foregroundStyle(Theme.tealInk)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if SettlementEdition.catalog.isEmpty {
                        Text("暂时无法读取精绘目录。基础城景不受影响。").font(Theme.body).foregroundStyle(Theme.ink2)
                    }
                    ForEach(SettlementEdition.catalog) { edition in
                        Group2 { row(edition).padding(14) }
                    }
                    Text("暂停的分片保留 7 天。只从行宫手动继续，跨版本校验不符时会重新获取对应分片。清理仅影响所选精绘，不动存档与地图。")
                        .font(Theme.caption).foregroundStyle(Theme.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                    Button { dismiss() } label: { SecondaryLabel(title: "完成", symbol: "checkmark") }
                        .buttonStyle(.giltStandard)
                }
                .padding(.horizontal, Theme.Layout.pageInset)
            }
            .padding(.bottom, 24)
        }
        .presentationDetents([.medium, .fraction(0.89)])
        .presentationCornerRadius(Theme.Control.cornerSheet)
        .presentationBackground { MemorialPaper() }
        .presentationDragIndicator(.hidden)
        .task { await downloads.refresh() }
        .gameDialog(
            item: $candidate,
            title: { _ in "移除精绘数据？" },
            message: { item in
                let occupied = Int(downloads.records[item.id]?.allocated ?? 0)
                return "\(item.name)占用 \(size(occupied))，使用它的剧本将显示内置建筑。"
            },
            seal: "删",
            actions: { item in
                [.destructive("移除") { downloads.apply(item, remove: true) }]
            }
        )
    }

    private func row(_ e: SettlementEdition) -> some View {
        let current = downloads.active == e.id
        let status = downloads.records[e.id]
        let saved = current ? downloads.bytes : (status?.complete ?? 0)
        let occupied = Int(status?.allocated ?? 0)
        let ready = status?.installed == true
        return VStack(alignment:.leading,spacing:8) {
            Text(e.name).font(Theme.serif(18)).foregroundStyle(Theme.ink)
            Text(e.subtitle).font(Theme.body).foregroundStyle(Theme.ink2)
            if !ready {
                BrassPlaybackLine(progress: CGFloat(e.size > 0 ? Double(saved) / Double(e.size) : 0))
                Text("\(size(saved)) / \(size(e.size)) · 还需下载 \(size(e.size-saved))")
                    .font(Theme.caption).monospacedDigit()
                if let date = status?.lastWrite, !current {
                    Text("已暂停 · 保留至 \(date.addingTimeInterval(SettlementArchive.retention).formatted(date:.abbreviated,time:.shortened))")
                        .font(Theme.caption).foregroundStyle(Theme.ink2)
                }
            }
            if !current && occupied > 0 {
                Text("\(ready ? "已安装" : "本地分片") · 占用 \(size(occupied))").font(Theme.caption).foregroundStyle(Theme.tealInk)
            }
            HStack {
                if current {
                    Button("暂停") { downloads.pause() }.buttonStyle(.giltStandard)
                } else {
                    if !ready {
                        Button(saved > 0 ? "继续" : "选装") { downloads.apply(e) }
                            .buttonStyle(.giltStandard).disabled(downloads.active != nil || status == nil)
                    }
                    if occupied > 0 || saved > 0 {
                        Spacer()
                        Button("移除") { candidate = e }.buttonStyle(.giltSubtle).disabled(downloads.active != nil)
                    }
                }
            }.frame(minHeight:44)
        }.foregroundStyle(Theme.ink)
    }
}
