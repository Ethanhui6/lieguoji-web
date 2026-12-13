import SwiftUI

// 40.1.7 · 应用与行宫共用下方读取的 release_notes.json。
// 【流畅与不卡顿】拉远镜头时，码头和外街会收起细小装饰，保留塔楼、屋顶和栈桥的轮廓。
// 【流畅与不卡顿】多支军团从同一座岛出发、又都在等护航时，减少重复查找跨海路线。港口、通行权和护航条件仍逐队核对。
// 【新玩法与大改动】城心新增木构市集、钟楼商馆和拱顶车站，中型城另添 15 套外街。沿河、沿海能看到廊亭、山墙货仓、穹顶市集和石塔，河边石阶止于岸线，海边木栈桥伸向水面。
// 【新玩法与大改动】近现代沙盘新增集装箱货港、灯塔客运站、内河筒仓和滨河步道。封闭湖泊采用客运栈桥。
// 【操作更顺手】从一座城移向邻城时，两城可以同时留在画面里。缩放到能看清码头时，街道仍朝向原来的岸边。
// 【问题修复】修复斜看地图时邻城突然消失，以及舰队改港返航后军团下船时可能看不到跳板的问题。
// 【问题修复】斜岸上的外街会给码头留出空间。隋唐剧本的温州、湖州等 11 座城恢复岸边建筑，行军目标保持原位。军团上岸后若在异地接战离场，新战报按实际交战地点记录。
// 【问题修复】修复军团等护航时，接手后第一次点选可行路线仍被拒绝的问题。
/// 更新志只在来源变动时整理。下载进度、键盘输入和展开收起都不触发版本排序。
enum ReleaseLedger {
    private struct BundledEntry: Decodable {
        let version: String
        let build: Int?
        let lines: [String]
    }

    /// 历代更新记录（最新版本在前）；首次访问时从内置 `Catalog/release_notes.json` 一次性解码缓存。
    private static let bundled: [BundledEntry] = loadBundledNotes()
    static let notes: [(version: String, lines: [String])] = bundled.map { ($0.version, $0.lines) }
    private static let builds = Dictionary(bundled.compactMap { item in
        item.build.map { (item.version, $0) }
    }, uniquingKeysWith: { first, _ in first })

    private static func loadBundledNotes() -> [BundledEntry] {
        let url = Bundle.main.url(forResource: "release_notes", withExtension: "json", subdirectory: "Catalog")
            ?? Bundle.main.url(forResource: "release_notes", withExtension: "json")
        guard let url,
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([BundledEntry].self, from: data) else {
            return []
        }
        return decoded
    }

    /// 语义版本号比较（a > b 返回正数，忽略前导 v）。
    static func compareSemver(_ a: String, _ b: String) -> Int {
        func parts(_ raw: String) -> [Int] {
            let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            let stripped = clean.hasPrefix("v") || clean.hasPrefix("V") ? String(clean.dropFirst()) : clean
            return stripped.split(separator: ".").map { Int($0) ?? 0 }
        }
        let pa = parts(a), pb = parts(b)
        let n = max(pa.count, pb.count)
        for i in 0..<n {
            let va = i < pa.count ? pa[i] : 0
            let vb = i < pb.count ? pb[i] : 0
            if va != vb { return va > vb ? 1 : -1 }
        }
        return 0
    }

    static func merge(local: [(version: String, lines: [String])], cloud: [CloudChangelogEntry]) -> [CloudChangelogEntry] {
        var byVersion = [String: CloudChangelogEntry]()
        for item in cloud where !item.lines.isEmpty {
            let v = item.version.trimmingCharacters(in: .whitespacesAndNewlines)
            let key = v.first == "v" || v.first == "V" ? String(v.dropFirst()) : v
            guard !key.isEmpty else { continue }
            byVersion[key] = CloudChangelogEntry(version: key, build: item.build, date: item.date, lines: item.lines)
        }
        for item in local where !item.lines.isEmpty {
            let other = byVersion[item.version]
            byVersion[item.version] = CloudChangelogEntry(version: item.version, build: builds[item.version] ?? other?.build, date: other?.date, lines: item.lines)
        }
        let ranked = byVersion.values.map { entry in
            (entry, entry.version.split(separator: ".").map { Int($0) ?? 0 })
        }
        return ranked.sorted { a, b in
            a.1 == b.1 ? a.0.version > b.0.version : b.1.lexicographicallyPrecedes(a.1)
        }.map { $0.0 }
    }

    static func visibleCount(_ items: [CloudChangelogEntry], installed: String) -> Int {
        let start = items.firstIndex(where: { $0.version == installed }) ?? 0
        return min(items.count, start + 10)
    }
}

struct ReleaseNotesSheet: View {
    static var notes: [(version: String, lines: [String])] { ReleaseLedger.notes }
    static func compareSemver(_ a: String, _ b: String) -> Int { ReleaseLedger.compareSemver(a, b) }

    @State private var showArchive = false
    @State private var keyword = ""
    @State private var allNotes = [CloudChangelogEntry]()
    @State private var remote = [CloudChangelogEntry]()
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        let isSearching = !trimmed.isEmpty
        let filtered: [CloudChangelogEntry] = isSearching
            ? allNotes.filter { note in
                note.version.localizedCaseInsensitiveContains(trimmed)
                    || note.lines.contains { $0.localizedCaseInsensitiveContains(trimmed) }
            }
            : allNotes
        let limit = ReleaseLedger.visibleCount(allNotes, installed: OnlinePlatform.currentVersionString)
        let visible = (isSearching || showArchive) ? filtered : Array(filtered.prefix(limit))
        let hiddenCount = isSearching ? 0 : max(0, filtered.count - visible.count)
        let currentVer = OnlinePlatform.currentVersionString
        let hasExactCurrent = allNotes.contains { $0.version == currentVer }

        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                SheetHeader(title: "本版新增与更新内容", subtitle: AppVersion.text, seal: "记")

                LedgerSearch(prompt: "搜版本号或更新内容", query: $keyword, count: filtered.count)
                if !isSearching, !showArchive, let first = visible.first, let last = visible.last {
                    Text("v\(last.version) 至 v\(first.version) · 共 \(visible.count) 版")
                        .font(Theme.caption).foregroundStyle(Theme.ink2).padding(.horizontal, Theme.Layout.pageInset)
                }

                if isSearching {
                    Text(filtered.isEmpty ? "未找到包含「\(trimmed)」的版本记录" : "共检索到 \(filtered.count) 个相关版本")
                        .font(Theme.caption)
                        .foregroundStyle(Theme.ink2)
                        .padding(.horizontal, 18)
                }

                ForEach(visible) { note in
                    VStack(alignment: .leading, spacing: 7) {
                        HStack(spacing: 8) {
                            Text("v" + note.version).font(Theme.kai(19)).foregroundStyle(Theme.tealInk)
                            if let build = note.build {
                                Text("构建 \(build)").font(Theme.caption).foregroundStyle(Theme.ink2)
                            }
                            if Self.compareSemver(note.version, currentVer) > 0 {
                                PaperTag(text: "云端新版", color: Theme.tealInk, size: 10)
                            } else if note.version == currentVer || (!hasExactCurrent && note.version == Self.notes.first?.version) {
                                PaperTag(text: "当前版本", color: Theme.tealInk, size: 10)
                            }
                            Spacer()
                            if let d = note.date, !d.isEmpty {
                                Text(d).font(Theme.caption).foregroundStyle(Theme.ink2).monospacedDigit()
                            }
                        }
                        ForEach(Array(note.lines.enumerated()), id: \.offset) { _, line in
                            HStack(alignment: .top, spacing: 7) {
                                Text("·").font(Theme.body).foregroundStyle(Theme.tealInk.opacity(0.7))
                                Text(line)
                                    .font(Theme.body)
                                    .foregroundStyle(Theme.ink)
                                    .lineSpacing(3)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(Theme.paper2.opacity(0.86), in: RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous).stroke(Theme.ink.opacity(0.13), lineWidth: 0.8))
                    .padding(.horizontal, 16)
                }

                if !isSearching && filtered.count > limit {
                    Button {
                        GameFeel.shared.tap()
                        withAnimation(reduced ? nil : Motion.panel) { showArchive.toggle() }
                    } label: {
                        HStack(spacing: 6) {
                            Text(showArchive ? "收起更早历史版本" : "展开更早历史版本（共 \(hiddenCount) 版）")
                                .font(Theme.body)
                            InkIcon(glyph: .chevronDown, size: 13, weight: 1.7)
                                .rotationEffect(.degrees(showArchive ? 180 : 0))
                        }
                        .foregroundStyle(Theme.tealInk)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(Theme.tealInk.opacity(0.08), in: RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous).stroke(Theme.tealInk.opacity(0.28), lineWidth: 0.8))
                    }
                    .buttonStyle(PressStyle())
                    .padding(.horizontal, 16)
                }
            }
            .padding(.bottom, 32)
        }
        .onReceive(OnlinePlatform.shared.$cloudChangelog) { snapshot in
            if remote != snapshot { remote = snapshot }
        }
        .task(id: remote) {
            let cloud = remote
            let next = await Task.detached(priority: .userInitiated) {
                ReleaseLedger.merge(local: ReleaseLedger.notes, cloud: cloud)
            }.value
            if !Task.isCancelled { allNotes = next }
        }
        .scrollDismissesKeyboard(.interactively)
        .scrollContentBackground(.hidden)
        .ignoresSafeArea(.container, edges: .bottom)
    }
}
