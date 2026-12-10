import SwiftUI

/// 全版本更新志面板与历代更新记录（v38.7.1 起数据外置至 `Catalog/release_notes.json` 按需懒加载）。
/// 保留 `static let notes` 只读元组接口以兼容公告栏等现有调用方。
struct ReleaseNotesSheet: View {
    private struct BundledEntry: Decodable {
        let version: String
        let lines: [String]
    }

    /// 历代更新记录（最新版本在前）；首次访问时从内置 `Catalog/release_notes.json` 一次性解码缓存。
    static let notes: [(version: String, lines: [String])] = loadBundledNotes()

    private static func loadBundledNotes() -> [(version: String, lines: [String])] {
        let url = Bundle.main.url(forResource: "release_notes", withExtension: "json", subdirectory: "Catalog")
            ?? Bundle.main.url(forResource: "release_notes", withExtension: "json")
        guard let url,
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([BundledEntry].self, from: data) else {
            return []
        }
        return decoded.map { ($0.version, $0.lines) }
    }

    private struct DisplayNote: Identifiable {
        let id: String
        let version: String
        let date: String?
        let lines: [String]
        let isCloudNew: Bool
    }

    @ObservedObject private var platform = OnlinePlatform.shared
    @State private var showArchive = false
    @State private var keyword = ""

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
            if va != vb { return va - vb }
        }
        return 0
    }

    private var mergedNotes: [DisplayNote] {
        let localVersions = Set(Self.notes.map(\.version))
        let currentVer = OnlinePlatform.currentVersionString
        var out: [DisplayNote] = []
        for (idx, entry) in platform.cloudChangelog.enumerated() where !entry.lines.isEmpty && !localVersions.contains(entry.version) {
            out.append(DisplayNote(
                id: "cloud-\(idx)-\(entry.version)",
                version: entry.version,
                date: entry.date,
                lines: entry.lines,
                isCloudNew: Self.compareSemver(entry.version, currentVer) > 0
            ))
        }
        for (idx, item) in Self.notes.enumerated() {
            out.append(DisplayNote(
                id: "local-\(idx)-\(item.version)",
                version: item.version,
                date: nil,
                lines: item.lines,
                isCloudNew: false
            ))
        }
        return out.sorted { lhs, rhs in
            let cmp = Self.compareSemver(lhs.version, rhs.version)
            return cmp != 0 ? cmp > 0 : lhs.id < rhs.id
        }
    }

    var body: some View {
        let allNotes = mergedNotes
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        let isSearching = !trimmed.isEmpty
        let filtered: [DisplayNote] = isSearching
            ? allNotes.filter { note in
                note.version.localizedCaseInsensitiveContains(trimmed)
                    || note.lines.contains { $0.localizedCaseInsensitiveContains(trimmed) }
            }
            : allNotes
        let visible = (isSearching || showArchive) ? filtered : Array(filtered.prefix(5))
        let hiddenCount = isSearching ? 0 : max(0, filtered.count - visible.count)
        let currentVer = OnlinePlatform.currentVersionString
        let hasExactCurrent = allNotes.contains { $0.version == currentVer }

        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                SheetHeader(title: "本版新增与更新内容", subtitle: AppVersion.text, seal: "记")

                // 关键词检索栏（复用古籍宣纸样式，触控热区 ≥ 44pt）
                HStack(spacing: 8) {
                    PhosphorIcon(glyph: .search, size: 14, weight: .light)
                        .foregroundStyle(Theme.ink2)
                    TextField(
                        "",
                        text: $keyword,
                        prompt: Text("搜寻版本号或更新内容……").foregroundColor(Theme.ink2.opacity(0.6))
                    )
                    .font(Theme.body)
                    .foregroundStyle(Theme.ink)
                    .tint(Theme.seal)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    if isSearching {
                        Button {
                            GameFeel.shared.tap()
                            keyword = ""
                        } label: {
                            PhosphorIcon(glyph: .close, size: 12, weight: .light)
                                .foregroundStyle(Theme.ink2)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.giltRow)
                        .padding(.trailing, -12)
                    }
                }
                .padding(.horizontal, 12)
                .frame(height: 44)
                .background(Theme.paperLight, in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous).stroke(Theme.hairline, lineWidth: 0.75))
                .padding(.horizontal, 16)

                if isSearching {
                    Text(filtered.isEmpty ? "未找到包含「\(trimmed)」的版本记录" : "共检索到 \(filtered.count) 个相关版本")
                        .font(Theme.caption)
                        .foregroundStyle(Theme.ink2)
                        .padding(.horizontal, 18)
                }

                ForEach(visible) { note in
                    VStack(alignment: .leading, spacing: 7) {
                        HStack(spacing: 8) {
                            Text("v" + note.version).font(Theme.kai(19)).foregroundStyle(Theme.seal)
                            if note.isCloudNew {
                                PaperTag(text: "云端新版", color: Theme.seal, size: 10)
                            } else if note.version == currentVer || (!hasExactCurrent && note.version == Self.notes.first?.version) {
                                PaperTag(text: "当前版本", color: Theme.seal, size: 10)
                            }
                            Spacer()
                            if let d = note.date, !d.isEmpty {
                                Text(d).font(Theme.caption).foregroundStyle(Theme.ink2).monospacedDigit()
                            }
                        }
                        ForEach(Array(note.lines.enumerated()), id: \.offset) { _, line in
                            HStack(alignment: .top, spacing: 7) {
                                Text("·").font(Theme.body).foregroundStyle(Theme.seal.opacity(0.7))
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

                if !isSearching && filtered.count > 5 {
                    Button {
                        GameFeel.shared.tap()
                        withAnimation(Motion.panel) { showArchive.toggle() }
                    } label: {
                        HStack(spacing: 6) {
                            Text(showArchive ? "收起更早历史版本" : "展开更早历史版本（共 \(hiddenCount) 版）")
                                .font(Theme.body)
                            InkIcon(glyph: .chevronDown, size: 13, weight: 1.7)
                                .rotationEffect(.degrees(showArchive ? 180 : 0))
                        }
                        .foregroundStyle(Theme.seal)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(Theme.seal.opacity(0.08), in: RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous).stroke(Theme.seal.opacity(0.28), lineWidth: 0.8))
                    }
                    .buttonStyle(PressStyle())
                    .padding(.horizontal, 16)
                }
            }
            .padding(.bottom, 32)
        }
        .scrollContentBackground(.hidden)
        .ignoresSafeArea(.container, edges: .bottom)
    }
}
