import SwiftUI
import UIKit
import LieguojiCore

/// 世界卷宗: the card kept beside a saved world, so a list of them needs no reading of the saves.
struct ArchivedWorld: Codable, Identifiable, Equatable {
    var id: String
    var title: String
    var date: String
    var nations: Int
    var day: Int
    var saved: Date
    var branchID: UUID? = nil
    var payloadID: String? = nil
    var recovered: Bool? = nil
    var sourceDay: Int? = nil
    var sourceBranch: UUID? = nil
}

enum LocalWorldArchive {
    static func readCard(at url: URL, matching bytes: Data) -> ArchivedWorld? {
        guard let raw = try? WorldSaveStore.data(url), var card = try? JSONDecoder().decode(ArchivedWorld.self, from: raw)
        else { return nil }
        if let expected = card.payloadID {
            guard WorldSaveStore.fingerprint(bytes) == expected else { return nil }
        } else { card.branchID = nil }
        return card
    }

    static func recoveredCard(at url: URL) -> ArchivedWorld {
        let id = url.deletingPathExtension().lastPathComponent
        let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date()
        var card = ArchivedWorld(id: id, title: "待恢复 · \(id.prefix(8))", date: "", nations: 0, day: 0, saved: modified)
        if let raw = try? WorldSaveStore.data(url), let h = try? SaveFormatV4.readHeaderOnly(raw, includeThumbnail: false).header {
            card.title = "待恢复 · " + h.title
            card.date = h.dateText
            card.day = h.day
            card.nations = h.nationCount
        }
        card.recovered = true
        return card
    }

    @discardableResult static func write(_ data: Data, to url: URL, card: ArchivedWorld, backup: URL? = nil, ticket: UInt64? = nil) throws -> String {
        var metadata = card
        let fingerprint = WorldSaveStore.fingerprint(data)
        metadata.payloadID = fingerprint
        metadata.recovered = nil
        let sidecar = url.deletingPathExtension().appendingPathExtension("json")
        try WorldSaveStore.commit(data, to: url, index: (sidecar, try JSONEncoder().encode(metadata)),
                                  backup: backup, ticket: ticket, validate: WorldSaveCodec.validate)
        return fingerprint
    }

    static func cards(_ folder: URL) -> [ArchivedWorld] {
        WorldSaveStore.serialized {
            let urls = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
            return urls.filter { $0.pathExtension == "lgj" && WorldSaveStore.regular($0) }.map { url in
                let cardURL = url.deletingPathExtension().appendingPathExtension("json")
                if let raw = try? WorldSaveStore.data(cardURL), let card = try? JSONDecoder().decode(ArchivedWorld.self, from: raw),
                   card.id == url.deletingPathExtension().lastPathComponent { return card }
                return recoveredCard(at: url)
            }.sorted { $0.saved > $1.saved }
        }
    }
}

/// 云端存档卡片（存于 Cloudflare Durable Object SQLite，跨设备随时上传/下载，无需电脑开机）。
struct CloudSaveCard: Codable, Identifiable, Equatable {
    let id: String
    let title: String
    let date: String
    let nations: Int
    let provinces: Int
    let day: Int
    let sizeBytes: Int
    let updatedAt: Double
    let device: String
    let encoding: String

    var savedDate: Date { Date(timeIntervalSince1970: updatedAt / 1000.0) }
    var sizeText: String {
        if sizeBytes >= 1_048_576 { return String(format: "%.1f MB", Double(sizeBytes) / 1_048_576) }
        return "\(max(1, sizeBytes / 1024)) KB"
    }
}

/// 云端存档服务：已登录账号时直连列国纪专属腾讯云服务器（按账号安全隔离，国内 0.3s 极速同步）；
/// 未登录时平滑兼容房间码 Cloudflare 云库。
enum CloudSaveClient {
    private static let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 45
        cfg.timeoutIntervalForResource = 180
        return URLSession(configuration: cfg)
    }()

    private static func encodedSaveID(_ id: String) -> String {
        id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
    }

    private static func platformURL(_ path: String) -> URL? {
        URL(string: OnlinePlatform.apiBase + "/api/v1/" + path)
    }

    /// 匿名未登录玩家的本机随机隔离云库码（彻底禁用旧版所有人共享 `ECZV5UL3UV` 公共房间导致的跨玩家串档泄露）。
    private static var anonymousRoomCode: String {
        let custom = (UserDefaults.standard.string(forKey: "remote.roomCode") ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "-", with: "")
            .uppercased()
        if custom.count >= 6 { return custom }
        let key = "archive.deviceRoomCode.v1"
        if let existing = UserDefaults.standard.string(forKey: key), existing.count >= 8 { return existing }
        let chars = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        let generated = String((0..<10).map { _ in chars.randomElement()! })
        UserDefaults.standard.set(generated, forKey: key)
        return generated
    }

    private static func roomURL(_ base: String, path: String) -> URL? {
        let safeRoom = anonymousRoomCode.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? anonymousRoomCode
        return URL(string: base + "/room/\(safeRoom)/\(path)")
    }

    static func list() async throws -> [CloudSaveCard] {
        struct ListResp: Decodable { let ok: Bool; let saves: [CloudSaveCard]? }
        if let token = OnlinePlatform.currentToken, let url = platformURL("saves") {
            var req = URLRequest(url: url); req.timeoutInterval = 10
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            let (data, resp) = try await session.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard code == 200, let decoded = try? JSONDecoder().decode(ListResp.self, from: data), decoded.ok else {
                throw EngineError.message(code == 401 ? "登录会话已过期，请重新登录后同步云端存档" : "暂无法读取专属云档服务器（\(code)）")
            }
            return decoded.saves ?? []
        }
        var lastError: Error = EngineError.message("连不上云端存档服务器")
        for base in RelayLink.bases {
            guard let url = roomURL(base, path: "saves") else { continue }
            var req = URLRequest(url: url); req.timeoutInterval = 12
            do {
                let (data, resp) = try await session.data(for: req)
                guard (resp as? HTTPURLResponse)?.statusCode == 200 else { continue }
                let decoded = try JSONDecoder().decode(ListResp.self, from: data)
                return decoded.saves ?? []
            } catch { lastError = error }
        }
        throw lastError
    }

    static func upload(id: String, rawSave: Data, title: String, date: String, nations: Int, provinces: Int, day: Int) async throws -> CloudSaveCard {
        struct PutResp: Decodable { let ok: Bool; let save: CloudSaveCard?; let reason: String? }
        let compressed = (try? (rawSave as NSData).compressed(using: .zlib) as Data)
        let payload = compressed ?? rawSave
        let encoding = compressed != nil ? "zlib" : "raw"
        let deviceName = await MainActor.run { UIDevice.current.name }
        let enc: (String) -> String = { $0.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? $0 }

        func applySaveHeaders(_ req: inout URLRequest) {
            req.httpMethod = "PUT"
            req.timeoutInterval = 120
            req.setValue("application/octet-stream", forHTTPHeaderField: "content-type")
            req.setValue(encoding, forHTTPHeaderField: "x-save-encoding")
            req.setValue(enc(title), forHTTPHeaderField: "x-save-title")
            req.setValue(enc(date), forHTTPHeaderField: "x-save-date")
            req.setValue(String(nations), forHTTPHeaderField: "x-save-nations")
            req.setValue(String(provinces), forHTTPHeaderField: "x-save-provinces")
            req.setValue(String(day), forHTTPHeaderField: "x-save-day")
            req.setValue(enc(deviceName), forHTTPHeaderField: "x-save-device")
        }

        let safeId = encodedSaveID(id)
        if let token = OnlinePlatform.currentToken, let url = platformURL("saves/\(safeId)") {
            var req = URLRequest(url: url)
            applySaveHeaders(&req)
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            let (data, resp) = try await session.upload(for: req, from: payload)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if code == 200, let parsed = try? JSONDecoder().decode(PutResp.self, from: data), parsed.ok, let card = parsed.save {
                Task { @MainActor in await OnlinePlatform.shared.refreshUserProfile() }
                return card
            }
            if let parsed = try? JSONDecoder().decode(PutResp.self, from: data), let reason = parsed.reason, !reason.isEmpty {
                throw EngineError.message(reason)
            }
            throw EngineError.message(code == 401 ? "登录会话已过期，请重新登录后再上传云档" : "专属云档上传失败（HTTP \(code)），未写入公共存储")
        }

        var lastError: Error = EngineError.message("上传云端存档失败，请检查网络")
        for base in RelayLink.bases {
            guard let url = roomURL(base, path: "saves/\(safeId)") else { continue }
            var req = URLRequest(url: url)
            applySaveHeaders(&req)
            do {
                let (data, resp) = try await session.upload(for: req, from: payload)
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                if code == 200, let parsed = try? JSONDecoder().decode(PutResp.self, from: data), parsed.ok, let card = parsed.save {
                    return card
                }
                if let parsed = try? JSONDecoder().decode(PutResp.self, from: data), let reason = parsed.reason, !reason.isEmpty {
                    lastError = EngineError.message(reason)
                } else {
                    lastError = EngineError.message("云端响应异常（\(code)）")
                }
            } catch { lastError = error }
        }
        throw lastError
    }

    static func download(id: String) async throws -> Data {
        let safeId = encodedSaveID(id)
        if let token = OnlinePlatform.currentToken, let url = platformURL("saves/\(safeId)") {
            var req = URLRequest(url: url); req.timeoutInterval = 120
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200,
                  http.value(forHTTPHeaderField: "content-type")?.lowercased().contains("text/html") != true else {
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                throw EngineError.message(code == 401 ? "登录会话已过期，请重新登录后下载云档" : "下载专属云档失败（HTTP \(code)）")
            }
            let enc = (http.value(forHTTPHeaderField: "x-save-encoding") ?? "raw").lowercased()
            if enc == "zlib" { return try (data as NSData).decompressed(using: .zlib) as Data }
            return data
        }
        var lastError: Error = EngineError.message("下载云端存档失败")
        for base in RelayLink.bases {
            guard let url = roomURL(base, path: "saves/\(safeId)") else { continue }
            var req = URLRequest(url: url); req.timeoutInterval = 90
            do {
                let (data, resp) = try await session.data(for: req)
                guard let http = resp as? HTTPURLResponse, http.statusCode == 200,
                      http.value(forHTTPHeaderField: "content-type")?.lowercased().contains("text/html") != true else { continue }
                let enc = (http.value(forHTTPHeaderField: "x-save-encoding") ?? "raw").lowercased()
                if enc == "zlib" {
                    return try (data as NSData).decompressed(using: .zlib) as Data
                }
                return data
            } catch { lastError = error }
        }
        throw lastError
    }

    static func delete(id: String) async throws {
        let safeId = encodedSaveID(id)
        if let token = OnlinePlatform.currentToken, let url = platformURL("saves/\(safeId)") {
            var req = URLRequest(url: url); req.httpMethod = "DELETE"; req.timeoutInterval = 15
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            let (_, resp) = try await session.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard code == 200 else {
                throw EngineError.message("删除专属云档失败（HTTP \(code)）")
            }
            Task { @MainActor in await OnlinePlatform.shared.refreshUserProfile() }
            return
        }
        var lastError: Error = EngineError.message("删除云端存档失败")
        for base in RelayLink.bases {
            guard let url = roomURL(base, path: "saves/\(safeId)") else { continue }
            var req = URLRequest(url: url); req.httpMethod = "DELETE"; req.timeoutInterval = 15
            do {
                let (_, resp) = try await session.data(for: req)
                if (resp as? HTTPURLResponse)?.statusCode == 200 { return }
            } catch { lastError = error }
        }
        throw lastError
    }
}

extension GameModel {
    static var currentCardURL: URL { saveURL.deletingPathExtension().appendingPathExtension("json") }
    static var archiveFolder: URL {
        let dir = saveURL.deletingLastPathComponent().appendingPathComponent("卷宗", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// The running world as a card: named for whoever holds the most land.
    func currentCard() -> ArchivedWorld? {
        guard let s = state, let meta = map?.meta else { return nil }
        var held = [Int: Int]()
        for o in s.owners where o >= 0 { held[o, default: 0] += 1 }
        let top = held.max { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key }?.key
        let name = top.flatMap { meta.nations.indices.contains($0) ? meta.nations[$0].name : nil } ?? ""
        return ArchivedWorld(id: UUID().uuidString, title: name.isEmpty ? "无名之世" : "\(name)之世", date: s.dateText, nations: held.count, day: s.day, saved: Date(), branchID: checkpointBranch, sourceDay: branchSourceDay, sourceBranch: branchParent)
    }

    /// 上传当前世界（或磁盘最新主存档）至云端卷宗。
    func uploadCurrentToCloud() async -> Result<CloudSaveCard, Error> {
        let saveData: Data?
        let title: String, date: String, nations: Int, provinces: Int, day: Int
        if let card = currentCard(), let live = await native.save() {
            saveData = live
            title = card.title; date = card.date; nations = card.nations
            provinces = map?.meta.provinces.count ?? state?.owners.count ?? 0; day = card.day
        } else if hasSave, let disk = try? Data(contentsOf: Self.saveURL) {
            guard let full = await Task.detached(priority: .utility, operation: { try? WorldSaveCodec.portable(disk) }).value
            else { return .failure(EngineError.message("该存档的地形不完整，无法上传。")) }
            saveData = full
            let known = (try? Data(contentsOf: Self.currentCardURL)).flatMap { try? JSONDecoder().decode(ArchivedWorld.self, from: $0) }
            title = known?.title ?? "当前世界"; date = known?.date ?? ""
            nations = known?.nations ?? 0; provinces = 0; day = known?.day ?? 0
        } else {
            return .failure(EngineError.message("当前尚无可上传的世界存档"))
        }
        guard let raw = saveData, !raw.isEmpty else {
            return .failure(EngineError.message("读取世界存档失败"))
        }
        let slotId = "world-\(Int(Date().timeIntervalSince1970))"
        do {
            let card = try await CloudSaveClient.upload(id: slotId, rawSave: raw, title: title, date: date, nations: nations, provinces: provinces, day: day)
            return .success(card)
        } catch {
            return .failure(error)
        }
    }

    /// 下载云端存档并立即展卷载入（先下载校验成功后再归档覆盖本地世界，避免断网污染本地卷宗）。
    func openCloudSave(_ card: CloudSaveCard) async -> String? {
        let data: Data
        do {
            data = try await CloudSaveClient.download(id: card.id)
        } catch {
            return error.localizedDescription
        }
        let info = ArchivedWorld(id: UUID().uuidString, title: card.title, date: card.date, nations: card.nations,
                                 day: card.day, saved: card.savedDate, branchID: UUID())
        return await activateLocalCopy(data, card: info)
    }

    /// 先把原世界和索引完整归档。归档失败时禁止继续覆盖当前槽位。
    @discardableResult func archiveCurrent() async -> Bool {
        let save = Self.saveURL, card = Self.currentCardURL, folder = Self.archiveFolder
        do {
            try await Task.detached(priority: .utility) {
                try WorldSaveStore.serialized {
                    guard FileManager.default.fileExists(atPath: save.path) else { return }
                    let bytes = try WorldSaveStore.data(save)
                    let fingerprint = WorldSaveStore.fingerprint(bytes)
                    if let prior = LocalWorldArchive.cards(folder).first(where: { $0.payloadID == fingerprint }),
                       let duplicate = try? WorldSaveStore.data(folder.appendingPathComponent(prior.id + ".lgj")),
                       duplicate == bytes { return }
                    var info = LocalWorldArchive.readCard(at: card, matching: bytes) ?? LocalWorldArchive.recoveredCard(at: save)
                    info.id = UUID().uuidString
                    if info.recovered == true { info.title = "旧日世界 · " + info.date }
                    _ = try LocalWorldArchive.write(bytes, to: folder.appendingPathComponent(info.id + ".lgj"), card: info)
                }
            }.value
            return true
        } catch {
            failure = "旧世界未能归档，已停止替换。\(error.localizedDescription)"
            return false
        }
    }

    func archivedWorlds() async -> [ArchivedWorld] {
        let folder = Self.archiveFolder
        return await Task.detached(priority: .userInitiated) { LocalWorldArchive.cards(folder) }.value
    }

    func activateLocalCopy(_ data: Data, card: ArchivedWorld) async -> String? {
        let epoch = worldEpoch
        do {
            try await Task.detached(priority: .utility) { try WorldSaveCodec.validate(data) }.value
            try Task.checkCancellation()
            try checkWorld(epoch)
            if replayActive { exitReplay() }
            pause(saving: false, fetchFullState: false)
            if state != nil && phase == .playing {
                guard await saveNow() else { return "保存当前进度失败，已取消切换。" }
            }
            try Task.checkCancellation()
            try checkWorld(epoch)
            guard await archiveCurrent() else { return failure ?? "当前世界无法归档。" }
            try Task.checkCancellation()
            try checkWorld(epoch)
            let save = Self.saveURL, backup = Self.backupSaveURL, ticket = WorldSaveStore.nextTicket()
            let selected = try await Task.detached(priority: .utility) {
                return try LocalWorldArchive.write(data, to: save, card: card, backup: backup, ticket: ticket)
            }.value
            try Task.checkCancellation()
            try checkWorld(epoch)
            await continueGame(expectedFingerprint: selected)
            return failure
        } catch { return error.localizedDescription }
    }

    /// 始终以副本展卷，原卷宗与待恢复的孤档都保留。
    func openArchived(_ world: ArchivedWorld) async {
        let epoch = worldEpoch
        guard !Task.isCancelled else { return }
        let url = Self.archiveFolder.appendingPathComponent(world.id + ".lgj")
        guard url.deletingLastPathComponent().standardizedFileURL.path == Self.archiveFolder.standardizedFileURL.path,
              let data = try? WorldSaveStore.data(url) else { failure = "该卷宗主体已丢失。"; return }
        if let expected = world.payloadID {
            let fingerprint = await Task.detached(priority: .utility) { WorldSaveStore.fingerprint(data) }.value
            guard !Task.isCancelled, worldEpoch == epoch else { return }
            guard fingerprint == expected else { failure = "卷宗主体与索引不一致，已保留原件。"; return }
        }
        var copy = world
        copy.id = UUID().uuidString
        copy.sourceBranch = world.branchID
        copy.sourceDay = world.day
        copy.branchID = UUID()
        if let error = await activateLocalCopy(data, card: copy), !Task.isCancelled, worldEpoch == epoch {
            failure = "卷宗无法读取：\(error)"
        }
    }

    func deleteArchived(_ world: ArchivedWorld) -> Bool {
        guard world.recovered != true, UUID(uuidString: world.id) != nil else {
            notice = "这份卷宗缺少可靠索引，请先展卷检查或导出。"
            return false
        }
        let base = Self.archiveFolder.appendingPathComponent(world.id)
        return WorldSaveStore.serialized {
            let body = base.appendingPathExtension("lgj"), index = base.appendingPathExtension("json")
            guard let raw = try? WorldSaveStore.data(index), let saved = try? JSONDecoder().decode(ArchivedWorld.self, from: raw),
                  saved == world, WorldSaveStore.regular(body) else { return false }
            // 删卷绝不回收共享静态块或导入前备份，其他世界仍可能引用。
            do {
                try FileManager.default.removeItem(at: body)
                try? FileManager.default.removeItem(at: index)
                return true
            } catch { notice = "删除卷宗失败，请重新扫描。"; return false }
        }
    }
}

/// 世界卷宗：本地卷宗 + 云端存档双栏管理（4.3 极简宣纸风格，支持跨设备上传、下载、删除与同步）。
struct WorldArchiveSheet: View {
    @ObservedObject var model: GameModel
    @ObservedObject private var platform = OnlinePlatform.shared
    let open: (ArchivedWorld) -> Void
    var onCloudOpened: (() -> Void)? = nil
    private enum ArchiveLayoutMode: String, CaseIterable, Identifiable {
        case list = "列表"
        case grid = "卡片"
        case folio = "卷宗"
        var id: String { rawValue }
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var archiveNS
    @State private var layoutMode: ArchiveLayoutMode = .list
    @State private var tab = "local"
    @State private var authOpen = false
    @State private var worlds: [ArchivedWorld] = []
    @State private var loaded = false
    @State private var burning: ArchivedWorld?

    @State private var cloudSaves: [CloudSaveCard] = []
    @State private var cloudLoading = false
    @State private var cloudBusy = false
    @State private var cloudError: String?
    @State private var cloudBanner: String?
    @State private var deletingCloud: CloudSaveCard?

    private static let stamp: DateFormatter = { let f = DateFormatter(); f.dateFormat = "yyyy.MM.dd HH:mm"; return f }()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                SheetHeader(
                    title: "世界卷宗",
                    subtitle: platform.isLoggedIn
                        ? "账号专属云库 · \(platform.user?.nickname ?? "")（国内高速直传）"
                        : "本地卷宗与云端存档同步管理（房间 \(NativeHost.activeRoomCode)）",
                    seal: "卷"
                )
                ChipPicker(items: [("local", "本地卷宗"), ("cloud", "云端存档")], selection: $tab)
                    .padding(.horizontal, Theme.Layout.pageInset)

                if tab == "local" {
                    localContent
                } else {
                    cloudContent
                }
            }
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .task {
            worlds = await model.archivedWorlds()
            loaded = true
        }
        .onChange(of: tab) { _, next in
            if next == "cloud", cloudSaves.isEmpty, !cloudLoading {
                Task { await refreshCloud() }
            }
        }
        .confirmationDialog("焚毁「\(burning?.title ?? "")」？存档将永久删除，无法恢复。", isPresented: Binding(get: { burning != nil }, set: { if !$0 { burning = nil } }), titleVisibility: .visible) {
            Button("焚毁这卷", role: .destructive) {
                guard let w = burning else { return }
                if model.deleteArchived(w) {
                    withAnimation(Motion.fade) { worlds.removeAll { $0.id == w.id } }
                }
                burning = nil
            }
            Button("留着", role: .cancel) { burning = nil }
        }
        .confirmationDialog("删除云端存档「\(deletingCloud?.title ?? "")」？", isPresented: Binding(get: { deletingCloud != nil }, set: { if !$0 { deletingCloud = nil } }), titleVisibility: .visible) {
            Button("确认删除", role: .destructive) {
                guard let c = deletingCloud else { return }
                deletingCloud = nil
                Task {
                    cloudBusy = true
                    do {
                        try await CloudSaveClient.delete(id: c.id)
                        withAnimation(Motion.fade) { cloudSaves.removeAll { $0.id == c.id } }
                        cloudBanner = "已从云端删除「\(c.title)」"
                    } catch {
                        cloudError = error.localizedDescription
                    }
                    cloudBusy = false
                }
            }
            Button("留着", role: .cancel) { deletingCloud = nil }
        }
        .sheet(isPresented: $authOpen) {
            AuthPortalSheet(platform: platform, onAuthenticated: {
                Task { await refreshCloud() }
            })
            .presentationDetents([.fraction(0.89)])
            .presentationCornerRadius(Theme.Control.cornerSheet)
            .presentationBackground { MemorialPaper() }
            .presentationDragIndicator(.hidden)
        }
    }

    @ViewBuilder private var localContent: some View {
        if !loaded {
            HStack(spacing: 8) {
                InkBusy().frame(width: 24, height: 24)
                Text("正在读取本地卷宗…").font(Theme.label).foregroundStyle(Theme.ink2)
            }
            .padding(.horizontal, Theme.Layout.pageInset).padding(.vertical, 12)
        } else if worlds.isEmpty {
            Text("架上尚空。开创新世界时，会将当前存档保存在这里；也可切换到「云端存档」拉取或上传备份。")
                .font(Theme.body).foregroundStyle(Theme.ink2).padding(.horizontal, 22).padding(.top, 8)
        } else {
            ForEach(worlds.filter { $0.recovered == true }) { world in
                let url = GameModel.archiveFolder.appendingPathComponent(world.id + ".lgj")
                ShareLink(item: url) {
                    Text("导出原件 · " + world.title).font(Theme.label).foregroundStyle(Theme.jade)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
            }
            archiveModeBar(count: worlds.count)
                .padding(.horizontal, Theme.Layout.pageInset)

            switch layoutMode {
            case .list:
                Group2 {
                    ForEach(Array(worlds.enumerated()), id: \.element.id) { i, w in
                        if i > 0 { Divider2() }
                        localRow(w)
                    }
                }
                .padding(.horizontal, Theme.Layout.pageInset)
            case .grid:
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ForEach(worlds) { w in
                        localGridCard(w)
                    }
                }
                .padding(.horizontal, Theme.Layout.pageInset)
            case .folio:
                VStack(spacing: -10) {
                    ForEach(Array(worlds.enumerated()), id: \.element.id) { i, w in
                        localFolioCard(w, index: i)
                            .zIndex(Double(worlds.count - i))
                    }
                }
                .padding(.horizontal, Theme.Layout.pageInset)
                .padding(.bottom, 12)
            }
        }
    }

    @ViewBuilder private var cloudContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !platform.isLoggedIn {
                HStack(spacing: 10) {
                    PhosphorIcon(glyph: .person, size: 16, weight: .light).foregroundStyle(Theme.seal)
                    Text("登录云端账号即可开启腾讯云专属极速存档库（支持 20 卷，国内直传 < 1 秒）")
                        .font(Theme.caption).foregroundStyle(Theme.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    EditorialTactileButton(title: "登录", solid: true, compact: true) { authOpen = true }
                }
                .padding(12)
                .background(Theme.seal.opacity(0.055), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Theme.seal.opacity(0.24), lineWidth: 0.7))
                .padding(.horizontal, Theme.Layout.pageInset)
            }
            HStack(spacing: 10) {
                EditorialTactileButton(title: cloudBusy ? "同步中…" : "上传当前世界", icon: .chronicle, solid: true, compact: true, fullWidth: true) {
                    guard !cloudBusy else { return }
                    Task {
                        cloudBusy = true; cloudError = nil; cloudBanner = nil
                        let res = await model.uploadCurrentToCloud()
                        switch res {
                        case .success(let card):
                            cloudSaves.removeAll { $0.id == card.id }
                            cloudSaves.insert(card, at: 0)
                            cloudBanner = "已上传「\(card.title)」（\(card.sizeText)），随时跨设备下载"
                            GameFeel.shared.notify(.success)
                        case .failure(let err):
                            cloudError = err.localizedDescription
                            GameFeel.shared.notify(.error)
                        }
                        cloudBusy = false
                    }
                }
                .disabled(cloudBusy || (model.state == nil && !model.hasSave))

                EditorialTactileButton(title: "刷新云库", icon: .refresh, compact: true) {
                    Task { await refreshCloud() }
                }
                .disabled(cloudLoading || cloudBusy)
            }
            .padding(.horizontal, Theme.Layout.pageInset)

            if let banner = cloudBanner {
                Text(banner).font(Theme.label).foregroundStyle(Theme.jade)
                    .padding(.horizontal, Theme.Layout.pageInset)
            }
            if let err = cloudError {
                Text(err).font(Theme.label).foregroundStyle(Theme.seal)
                    .padding(.horizontal, Theme.Layout.pageInset)
            }

            if cloudLoading {
                HStack(spacing: 8) {
                    InkBusy().frame(width: 24, height: 24)
                    Text("正在读取云端存档卷宗…").font(Theme.label).foregroundStyle(Theme.ink2)
                }
                .padding(.horizontal, Theme.Layout.pageInset).padding(.vertical, 8)
            } else if cloudSaves.isEmpty {
                Text("云端尚无存档。轻点上方「上传当前世界」即可将进度 zlib 压缩存入云端（无需电脑开机，最多保留 20 卷）。")
                    .font(Theme.body).foregroundStyle(Theme.ink2)
                    .padding(.horizontal, Theme.Layout.pageInset).padding(.top, 4)
            } else {
                archiveModeBar(count: cloudSaves.count)
                    .padding(.horizontal, Theme.Layout.pageInset)

                switch layoutMode {
                case .grid:
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                        ForEach(cloudSaves) { c in
                            cloudGridCard(c)
                        }
                    }
                    .padding(.horizontal, Theme.Layout.pageInset)
                case .folio:
                    VStack(spacing: -10) {
                        ForEach(Array(cloudSaves.enumerated()), id: \.element.id) { i, c in
                            cloudFolioCard(c, index: i)
                                .zIndex(Double(cloudSaves.count - i))
                        }
                    }
                    .padding(.horizontal, Theme.Layout.pageInset)
                    .padding(.bottom, 12)
                case .list:
                    Group2 {
                        ForEach(Array(cloudSaves.enumerated()), id: \.element.id) { i, c in
                            if i > 0 { Divider2() }
                            cloudRow(c)
                        }
                    }
                    .padding(.horizontal, Theme.Layout.pageInset)
                }
            }
        }
    }

    private func refreshCloud() async {
        cloudLoading = true; cloudError = nil
        do {
            cloudSaves = try await CloudSaveClient.list()
        } catch {
            cloudError = error.localizedDescription
        }
        cloudLoading = false
    }

    private func archiveModeBar(count: Int) -> some View {
        HStack(spacing: 8) {
            EditorialValueText("共 \(count) 卷", size: 12, color: Theme.ink2)
            Spacer(minLength: 4)
            HStack(spacing: 2) {
                ForEach(ArchiveLayoutMode.allCases) { m in
                    let on = (layoutMode == m)
                    Button {
                        guard !on else { return }
                        withAnimation(reduceMotion ? nil : GiltMotion.segmentSlide) {
                            layoutMode = m
                        }
                    } label: {
                        Text(m.rawValue)
                            .font(Theme.sans(11))
                            .foregroundStyle(on ? Theme.tealInk : Theme.ink2)
                            .padding(.horizontal, 9)
                            .frame(height: 26)
                            .background {
                                if on {
                                    RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous)
                                        .fill(Theme.mark)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous)
                                                .strokeBorder(Theme.goldRim, lineWidth: 0.85)
                                        )
                                        .matchedGeometryEffect(id: "archive-layout-pill", in: archiveNS)
                                }
                            }
                    }
                    .buttonStyle(.giltStandard)
                }
            }
            .padding(2.5)
            .background(Theme.wash.opacity(0.65), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.6))
        }
    }

    private func localGridCard(_ w: ArchivedWorld) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text("卷")
                    .font(Theme.serif(11))
                    .foregroundStyle(Theme.goldDeep)
                    .frame(width: 20, height: 20)
                    .background(Theme.mark, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous).strokeBorder(Theme.goldRim, lineWidth: 0.85))
                Text(w.title)
                    .font(Theme.serif(14.5))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            VStack(alignment: .leading, spacing: 2) {
                if !w.date.isEmpty {
                    Text(w.date).font(Theme.caption).foregroundStyle(Theme.ink2).lineLimit(1)
                }
                Text("\(w.nations > 0 ? "\(w.nations) 国 · " : "")第 \(w.day) 天")
                    .font(Theme.numeral(10.8))
                    .foregroundStyle(Theme.ink2)
                    .lineLimit(1)
                Text(Self.stamp.string(from: w.saved))
                    .font(Theme.numeral(10))
                    .foregroundStyle(Theme.ink2.opacity(0.78))
                    .lineLimit(1)
            }
            HStack(spacing: 6) {
                Button { burning = w } label: {
                    PhosphorIcon(glyph: .trash, size: 13.5, weight: .light)
                        .foregroundStyle(Theme.ink2)
                        .frame(width: 30, height: 30)
                        .background(Theme.wash.opacity(0.55), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(PressStyle())
                EditorialTactileButton(title: "展卷", solid: true, compact: true, fullWidth: true) { open(w) }
            }
        }
        .padding(11)
        .paperCard()
        .matchedGeometryEffect(id: "local-arch-\(w.id)", in: archiveNS)
    }

    private func localFolioCard(_ w: ArchivedWorld, index: Int) -> some View {
        let tilt: Double = reduceMotion ? 0 : ((index % 2 == 0 ? -0.6 : 0.6))
        return HStack(spacing: 12) {
            VStack(spacing: 3) {
                Rectangle().fill(Theme.seal).frame(width: 2.5, height: 14)
                Text("卷\(index + 1)").font(Theme.numeral(9.5)).foregroundStyle(Theme.seal)
                Rectangle().fill(Theme.seal.opacity(0.45)).frame(width: 2.5, height: 14)
            }
            .frame(width: 22)
            VStack(alignment: .leading, spacing: 3) {
                Text(w.title).font(Theme.serif(16.5)).foregroundStyle(Theme.ink).lineLimit(1)
                Text(subtitle(w)).font(Theme.caption).foregroundStyle(Theme.ink2).lineLimit(1).monospacedDigit()
            }
            Spacer(minLength: 6)
            EditorialTactileButton(title: "启封", solid: index == 0, compact: true) { open(w) }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 14)
        .background(Theme.paperLight, in: RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous)
                .strokeBorder(index == 0 ? Theme.seal.opacity(0.42) : Theme.line, lineWidth: 0.85)
        )
        .shadow(color: Theme.ink.opacity(0.06), radius: 4, y: 2)
        .rotationEffect(.degrees(tilt))
        .matchedGeometryEffect(id: "local-arch-\(w.id)", in: archiveNS)
    }

    private func cloudGridCard(_ c: CloudSaveCard) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text("云")
                    .font(Theme.serif(11))
                    .foregroundStyle(Theme.tealInk)
                    .frame(width: 20, height: 20)
                    .background(Theme.mark, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous).strokeBorder(Theme.goldRim, lineWidth: 0.85))
                Text(c.title)
                    .font(Theme.serif(14))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("\(c.nations > 0 ? "\(c.nations) 国 · " : "")\(c.sizeText)")
                    .font(Theme.numeral(10.8))
                    .foregroundStyle(Theme.ink2)
                    .lineLimit(1)
                Text(Self.stamp.string(from: c.savedDate))
                    .font(Theme.numeral(10))
                    .foregroundStyle(Theme.ink2.opacity(0.78))
                    .lineLimit(1)
            }
            HStack(spacing: 6) {
                Button { deletingCloud = c } label: {
                    PhosphorIcon(glyph: .trash, size: 13.5, weight: .light)
                        .foregroundStyle(Theme.ink2)
                        .frame(width: 30, height: 30)
                        .background(Theme.wash.opacity(0.55), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(PressStyle())
                .disabled(cloudBusy)
                EditorialTactileButton(title: "下载", solid: true, compact: true, fullWidth: true) {
                    guard !cloudBusy else { return }
                    Task {
                        cloudBusy = true; cloudError = nil
                        if let err = await model.openCloudSave(c) {
                            cloudError = err
                            GameFeel.shared.notify(.error)
                        } else {
                            GameFeel.shared.notify(.success)
                            onCloudOpened?()
                        }
                        cloudBusy = false
                    }
                }
                .disabled(cloudBusy)
            }
        }
        .padding(11)
        .paperCard()
        .matchedGeometryEffect(id: "cloud-arch-\(c.id)", in: archiveNS)
    }

    private func cloudFolioCard(_ c: CloudSaveCard, index: Int) -> some View {
        let tilt: Double = reduceMotion ? 0 : (index % 2 == 0 ? -0.6 : 0.6)
        return HStack(spacing: 12) {
            VStack(spacing: 3) {
                Rectangle().fill(Theme.jade).frame(width: 2.5, height: 14)
                Text("云\(index + 1)").font(Theme.numeral(9.5)).foregroundStyle(Theme.jade)
                Rectangle().fill(Theme.jade.opacity(0.45)).frame(width: 2.5, height: 14)
            }
            .frame(width: 22)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(c.title).font(Theme.serif(16)).foregroundStyle(Theme.ink).lineLimit(1)
                    Text(c.sizeText).font(Theme.numeral(10.5)).foregroundStyle(Theme.ink2)
                }
                Text(cloudSubtitle(c)).font(Theme.caption).foregroundStyle(Theme.ink2).lineLimit(1).monospacedDigit()
            }
            Spacer(minLength: 6)
            EditorialTactileButton(title: "下载", solid: index == 0, compact: true) {
                guard !cloudBusy else { return }
                Task {
                    cloudBusy = true; cloudError = nil
                    if let err = await model.openCloudSave(c) {
                        cloudError = err
                        GameFeel.shared.notify(.error)
                    } else {
                        GameFeel.shared.notify(.success)
                        onCloudOpened?()
                    }
                    cloudBusy = false
                }
            }
            .disabled(cloudBusy)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 14)
        .background(Theme.paperLight, in: RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous)
                .strokeBorder(index == 0 ? Theme.jade.opacity(0.42) : Theme.line, lineWidth: 0.85)
        )
        .shadow(color: Theme.ink.opacity(0.06), radius: 4, y: 2)
        .rotationEffect(.degrees(tilt))
        .matchedGeometryEffect(id: "cloud-arch-\(c.id)", in: archiveNS)
    }

    private func localRow(_ w: ArchivedWorld) -> some View {
        GiltSwipeRow(
            actionTitle: "焚毁",
            actionGlyph: .trash,
            destructive: true,
            onAction: { burning = w }
        ) {
            HStack(spacing: 12) {
                Rectangle().fill(Theme.goldRim).frame(width: 2.5, height: 36)
                VStack(alignment: .leading, spacing: 3) {
                    Text(w.title).font(Theme.serif(16)).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.74)
                    Text(subtitle(w)).font(Theme.caption).foregroundStyle(Theme.ink2).lineLimit(1).minimumScaleFactor(0.74).monospacedDigit()
                }
                Spacer(minLength: 8)
                Button { burning = w } label: {
                    PhosphorIcon(glyph: .trash, size: 15, weight: .light)
                        .foregroundStyle(Theme.ink2)
                        .frame(width: 34, height: 34)
                        .background(Theme.wash.opacity(0.55), in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                }
                .buttonStyle(.giltSubtle)
                EditorialTactileButton(title: "展卷", solid: true, compact: true) { open(w) }
            }
            .padding(.horizontal, 4).padding(.vertical, 12)
        }
    }

    private func cloudRow(_ c: CloudSaveCard) -> some View {
        GiltSwipeRow(
            actionTitle: "删除",
            actionGlyph: .trash,
            destructive: true,
            onAction: { if !cloudBusy { deletingCloud = c } }
        ) {
            HStack(spacing: 10) {
                Rectangle().fill(Theme.teal).frame(width: 2.5, height: 38)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(c.title).font(Theme.serif(15.5)).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.74)
                        Text(c.sizeText).font(Theme.caption).foregroundStyle(Theme.ink2).monospacedDigit()
                    }
                    Text(cloudSubtitle(c)).font(Theme.caption).foregroundStyle(Theme.ink2).lineLimit(1).minimumScaleFactor(0.72).monospacedDigit()
                }
                Spacer(minLength: 6)
                Button { deletingCloud = c } label: {
                    PhosphorIcon(glyph: .trash, size: 15, weight: .light)
                        .foregroundStyle(Theme.ink2)
                        .frame(width: 32, height: 32)
                        .background(Theme.wash.opacity(0.55), in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                }
                .buttonStyle(.giltSubtle)
                .disabled(cloudBusy)

                EditorialTactileButton(title: "下载展卷", solid: true, compact: true) {
                    guard !cloudBusy else { return }
                    Task {
                        cloudBusy = true; cloudError = nil
                        if let err = await model.openCloudSave(c) {
                            cloudError = err
                            GameFeel.shared.notify(.error)
                        } else {
                            GameFeel.shared.notify(.success)
                            onCloudOpened?()
                        }
                        cloudBusy = false
                    }
                }
                .disabled(cloudBusy)
            }
            .padding(.horizontal, 4).padding(.vertical, 12)
        }
    }

    private func subtitle(_ w: ArchivedWorld) -> String {
        var parts = [String]()
        if !w.date.isEmpty { parts.append(w.date) }
        if w.nations > 0 { parts.append("\(w.nations) 国") }
        parts.append(Self.stamp.string(from: w.saved))
        return parts.joined(separator: " · ")
    }

    private func cloudSubtitle(_ c: CloudSaveCard) -> String {
        var parts = [String]()
        if !c.date.isEmpty { parts.append(c.date) }
        if c.nations > 0 { parts.append("\(c.nations) 国") }
        if c.provinces > 0 { parts.append("\(c.provinces) 州") }
        parts.append(Self.stamp.string(from: c.savedDate))
        return parts.joined(separator: " · ")
    }
}
