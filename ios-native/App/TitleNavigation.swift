import SwiftUI
import UIKit
import ImageIO
import LieguojiCore

/// 只在离开主线程的 LGC4 封装阶段生成。地形快照按值共享底层数组；不读取 Metal 或 UI。
enum TitleMapMiniature {
    static func encode(_ map: WorldMap) -> Data? {
        let w = 144
        guard map.width.isFinite, map.height.isFinite, map.width > 0, map.height > 0,
              map.cellCount > 0, map.sites.count / 2 >= map.cellCount,
              map.biomeRGB.count / 3 >= map.cellCount else { return nil }
        let h = Int(max(1, min(144, (Float(w) * map.height / map.width).rounded())))
        var nearest = [Int](repeating: -1, count: w * h)
        var distance = [Float](repeating: .infinity, count: w * h)
        // 每个缩略像素优先采用距中心最近的真实站点。稀疏图再双向传播到空格。
        for i in 0..<map.cellCount {
            let x = map.sites[2 * i] / map.width * Float(w)
            let y = map.sites[2 * i + 1] / map.height * Float(h)
            guard x >= 0, y >= 0, x <= Float(w), y <= Float(h) else { continue }
            let col = min(w - 1, Int(x)), row = min(h - 1, Int(y))
            let p = row * w + col
            let dx = x - Float(col) - 0.5, dy = y - Float(row) - 0.5
            let d = dx * dx + dy * dy
            if d < distance[p] { nearest[p] = i; distance[p] = d }
        }
        for step in [1, -1] {
            for offset in nearest.indices {
                let p = step == 1 ? offset : nearest.count - 1 - offset
                if distance[p] <= 0.25 { continue }
                let col = p % w, row = p / w
                func relax(_ q: Int) {
                    let i = nearest[q]
                    guard i >= 0 else { return }
                    let dx = map.sites[2 * i] / map.width * Float(w) - Float(col) - 0.5
                    let dy = map.sites[2 * i + 1] / map.height * Float(h) - Float(row) - 0.5
                    let d = dx * dx + dy * dy
                    if d < distance[p] { nearest[p] = i; distance[p] = d }
                }
                if (0..<w).contains(col - step) { relax(p - step) }
                if (0..<h).contains(row - step) { relax(p - w * step) }
            }
        }
        let ocean = MapPalette.Ocean.warmPaper.deep
        let sea = [ocean.r, ocean.g, ocean.b].map { UInt8(($0 * 255).rounded()) }
        var rgba = [UInt8](repeating: 255, count: w * h * 4)
        for (p, i) in nearest.enumerated() {
            guard i >= 0 else { return nil }
            let land = map.isLand(i)
            for c in 0..<3 { rgba[p * 4 + c] = land ? map.biomeRGB[i * 3 + c] : sea[c] }
        }
        guard let provider = CGDataProvider(data: Data(rgba) as CFData),
              let cg = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32,
                               bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                               bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                               provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent),
              let jpeg = UIImage(cgImage: cg).jpegData(compressionQuality: 0.74),
              jpeg.count <= 16_384 else { return nil }
        return jpeg
    }

    static func decode(_ data: Data?) -> CGImage? {
        guard let data, data.count <= 16_384,
              let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                        kCGImageSourceThumbnailMaxPixelSize: 192,
                                        kCGImageSourceShouldCacheImmediately: true]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}

struct TitleRecentWorld: Identifiable {
    let id: String
    let title: String
    let dateText: String
    let saved: Date?
    let image: CGImage?
    let fingerprint: String
    let archive: ArchivedWorld?
}

struct TitleWorldList {
    var rows: [TitleRecentWorld] = []
    var needsRecovery = false

    // 先列出卷宗索引，再限量核验；列表消失时不继续读下一份大存档。
    static func read(primary: URL, backup: URL, index: URL, folder: URL, limit: Int = 3) -> Self {
        var list = Self()
        func entry(_ url: URL, id: String, fallback: String, archive: ArchivedWorld? = nil) -> TitleRecentWorld? {
            guard !Task.isCancelled, let bytes = try? WorldSaveStore.data(url),
                  (try? WorldSaveCodec.validate(bytes)) != nil else { return nil }
            let fingerprint = WorldSaveStore.fingerprint(bytes)
            var card = archive
            if let expected = card?.payloadID, expected != fingerprint { return nil }
            if card?.payloadID == nil { card?.visit = nil }
            card?.payloadID = fingerprint
            let current = id == "primary" ? LocalWorldArchive.readCard(at: index, matching: bytes) : nil
            let metadata = card ?? (current?.payloadID == fingerprint ? current : nil)
            let decoded = try? SaveFormatV4.readHeaderOnly(bytes)
            let header = decoded?.header
            let name = metadata?.title ?? header?.title ?? ""
            let saved = metadata?.saved ?? header.map { Date(timeIntervalSince1970: Double($0.savedAtUnixMs) / 1000) }
            return TitleRecentWorld(id: id, title: name.isEmpty ? fallback : name,
                                    dateText: metadata?.date ?? header?.dateText ?? "", saved: saved,
                                    image: TitleMapMiniature.decode(decoded?.thumbnail), fingerprint: fingerprint,
                                    archive: card)
        }
        if let current = entry(primary, id: "primary", fallback: "本机进度") {
            list.rows.append(current)
        } else if let old = entry(backup, id: "backup", fallback: "上次备份") {
            list.rows.append(old)
        } else if WorldSaveStore.regular(primary) || WorldSaveStore.regular(backup) {
            list.needsRecovery = true
        }
        guard !Task.isCancelled, list.rows.count < limit else { return list }
        for card in LocalWorldArchive.cards(folder).prefix(3) {
            guard !Task.isCancelled, list.rows.count < limit else { break }
            let url = folder.appendingPathComponent(card.id + ".lgj")
            guard card.recovered != true, let row = entry(url, id: "archive-" + card.id, fallback: "本机卷宗", archive: card) else {
                list.needsRecovery = true
                continue
            }
            if !list.rows.contains(where: { $0.fingerprint == row.fingerprint }) { list.rows.append(row) }
        }
        return list
    }
}

struct TitleWorldsSheet: View {
    let onResume: (String) -> Void
    let onOpen: (ArchivedWorld) -> Void
    let onArchive: () -> Void
    let onCreate: () -> Void
    let onMap: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var list: TitleWorldList?
    @State private var opening = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(spacing: 0) {
            GiltNavBar(title: "舆图", subtitle: "最近世界 · 地图与卷宗", trailingText: "关闭", onTrailing: { dismiss() })
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    SectionLabel("最近世界")
                    if let list {
                        if list.rows.isEmpty {
                            Group2 {
                                Text(list.needsRecovery ? "未找到可直接续玩的世界。" : "尚无本机进度，可新建世界或导入地图开启推演。")
                                    .font(Theme.body)
                                    .foregroundStyle(Theme.ink2)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(16)
                            }
                            .padding(.horizontal, Theme.Layout.pageInset)
                        } else {
                            Group2 {
                                ForEach(list.rows) { row in
                                    if row.id != list.rows.first?.id { Divider2() }
                                    recent(row)
                                }
                            }
                            .padding(.horizontal, Theme.Layout.pageInset)
                        }
                        if list.needsRecovery {
                            Group2 {
                                HStack(spacing: 10) {
                                    PhosphorIcon(glyph: .archive, size: 17, weight: .light).foregroundStyle(Theme.goldDeep)
                                    Text("有存档需要在世界卷宗中核对，已为您保留原件。")
                                        .font(Theme.label)
                                        .foregroundStyle(Theme.ink)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(14)
                            }
                            .padding(.horizontal, Theme.Layout.pageInset)
                        }
                    } else {
                        Group2 {
                            InkBusy(text: "正在核对本机进度…")
                                .padding(16)
                        }
                        .padding(.horizontal, Theme.Layout.pageInset)
                    }
                    SectionLabel("快速入口")
                    Group2 {
                        link("世界卷宗", glyph: .books, action: onArchive)
                        Divider2()
                        link("新建世界", glyph: .plus, action: onCreate)
                        Divider2()
                        link("导入地图", glyph: .globe, action: onMap)
                    }
                    .padding(.horizontal, Theme.Layout.pageInset)
                }
                .padding(.top, 12)
                .padding(.bottom, 28)
            }
            .scrollIndicators(.hidden)
        }
        .disabled(opening)
        .task {
            let primary = GameModel.saveURL, backup = GameModel.backupSaveURL
            let index = GameModel.currentCardURL, folder = GameModel.archiveFolder
            let worker = Task.detached(priority: .utility) {
                TitleWorldList.read(primary: primary, backup: backup, index: index, folder: folder)
            }
            let result = await withTaskCancellationHandler(operation: { await worker.value }, onCancel: { worker.cancel() })
            guard !Task.isCancelled else { return }
            list = result
        }
    }

    private func recent(_ row: TitleRecentWorld) -> some View {
        Button {
            guard !opening else { return }
            opening = true
            if let archive = row.archive { onOpen(archive) } else { onResume(row.fingerprint) }
        } label: {
            HStack(spacing: 12) {
                if !typeSize.isAccessibilitySize {
                    if let image = row.image {
                        Image(decorative: image, scale: 1).resizable().scaledToFit()
                            .frame(width: 76, height: 48)
                            .clipShape(RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                    } else {
                        PhosphorIcon(glyph: .archive, size: 22, weight: .light)
                            .frame(width: 38, height: 44).foregroundStyle(Theme.goldDeep)
                    }
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(row.title).font(Theme.section).foregroundStyle(Theme.ink)
                    Text([row.archive != nil ? "展卷副本" : (row.id == "backup" ? "续玩备份" : "续玩"), row.dateText]
                        .filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(Theme.label).foregroundStyle(Theme.ink2)
                    if let date = row.saved {
                        Text(date, format: .dateTime.year().month().day().hour().minute())
                            .font(Theme.caption).foregroundStyle(Theme.ink2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                PhosphorIcon(glyph: .chevronRight, size: 16, weight: .light).foregroundStyle(Theme.ink2)
            }
            .padding(12).contentShape(Rectangle())
        }
        .buttonStyle(.giltStandard)
    }

    private func link(_ title: String, glyph: PhosphorGlyph, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                PhosphorIcon(glyph: glyph, size: 19, weight: .light).foregroundStyle(Theme.goldDeep)
                Text(title).font(Theme.body)
                Spacer(minLength: 4)
                PhosphorIcon(glyph: .chevronRight, size: 15, weight: .light)
            }
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 16).frame(minHeight: 50).contentShape(Rectangle())
        }
        .buttonStyle(.giltStandard)
    }
}

struct TitleConnectionsSheet: View {
    @ObservedObject var model: GameModel
    @ObservedObject var platform: OnlinePlatform
    @Environment(\.dismiss) private var dismiss
    @AppStorage(ComputeRouteInfo.preferredRouteKey) private var preferred = ""
    @State private var measured: Date?
    @State private var ping: Int?
    @State private var refreshing = false
    @State private var refreshID = 0
    @State private var verifying: ComputeRouteInfo?
    @State private var message: String?

    private var custom: Bool {
        let pinned = NativeHost.savedDirectAddress
        return !pinned.isEmpty && !ComputeRouteInfo.directCloudAddresses.contains(pinned)
    }
    private var mode: String {
        if model.remoteReconnecting { return "远程重连中" }
        if model.remoteAddress != nil { return "已连接远程算力" }
        return model.autoRemote ? "下次开局尝试远程算力" : "本机推演"
    }
    private var apiStatus: String {
        if refreshing { return "检查中" }
        if let ping { return "在线 · \(ping) ms" }
        return measured == nil ? "尚未检查" : "未连通"
    }
    private var busy: Bool { refreshing || model.probingRoutes || verifying != nil }

    var body: some View {
        VStack(spacing: 0) {
            GiltNavBar(title: "连接与线路", subtitle: mode, trailingText: "关闭", onTrailing: { dismiss() })
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    SectionLabel("行宫与线路状态")
                    Group2 {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 8) {
                                Circle()
                                    .fill(ping != nil ? Theme.jade : (refreshing ? Theme.goldDeep : Theme.inkSoft))
                                    .frame(width: 7, height: 7)
                                    .accessibilityHidden(true)
                                Text(platform.server.map { [$0.name, $0.region].filter { !$0.isEmpty }.joined(separator: " · ") } ?? "行宫服务")
                                    .font(Theme.section)
                                Spacer(minLength: 8)
                                PaperTag(text: apiStatus, color: ping != nil ? Theme.tealInk : Theme.ink2, size: 11)
                            }
                            if let measured {
                                Text("上次检查 \(measured.formatted(date: .abbreviated, time: .standard))")
                                    .font(Theme.label).foregroundStyle(Theme.ink2)
                            }
                            Text("离线仍可使用本机存档与推演。").font(Theme.label).foregroundStyle(Theme.ink2)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                        Divider2()
                        Button { refreshID += 1 } label: {
                            HStack(spacing: 6) {
                                PhosphorIcon(glyph: .refresh, size: 17, weight: .light)
                                Text(refreshing || model.probingRoutes ? "正在检查线路…" : "重新检查线路")
                            }
                            .font(Theme.body).foregroundStyle(Theme.tealInk)
                            .frame(maxWidth: .infinity, minHeight: 48).contentShape(Rectangle())
                        }
                        .buttonStyle(.giltRow).disabled(busy || ShotTour.on)
                    }
                    .padding(.horizontal, Theme.Layout.pageInset)

                    SectionLabel("下次远程连接")
                    Text(custom ? "已配置自定服务。内置线路只供测速，保留现有地址。" :
                            "点击可用直连线路保存偏好。未连通时自动择线，不会改变当前对局或启用远程推演。")
                        .font(Theme.label).foregroundStyle(Theme.ink2)
                        .padding(.horizontal, Theme.Layout.pageInset)
                    routeRows
                        .padding(.horizontal, Theme.Layout.pageInset)
                    if let message {
                        Text(message)
                            .font(Theme.body)
                            .foregroundStyle(Theme.tealInk)
                            .padding(.horizontal, Theme.Layout.pageInset)
                    }
                    if measured != nil && !busy && !model.computeRoutes.contains(where: { $0.rttMs != nil && $0.id != "lan-udp" }) {
                        Text("暂时没有可选直连线路，可稍后重试。")
                            .font(Theme.label)
                            .foregroundStyle(Theme.ink2)
                            .padding(.horizontal, Theme.Layout.pageInset)
                    }
                }
                .foregroundStyle(Theme.ink)
                .padding(.top, 12)
                .padding(.bottom, 28)
            }
            .scrollIndicators(.hidden)
        }
        .task(id: refreshID) {
            guard !ShotTour.on else { return }
            refreshing = true
            defer { refreshing = false }
            message = nil
            async let response = platform.pingServer()
            await model.probeAllRoutes()
            let ms = await response
            guard !Task.isCancelled else { return }
            ping = ms
            measured = Date()
        }
        .task(id: verifying?.id) {
            guard let route = verifying, !ShotTour.on else { return }
            let ms = await NativeHost.probeDirectTCP(route.address, timeout: 1.4)
            guard !Task.isCancelled, verifying?.id == route.id else { return }
            verifying = nil
            guard ms != nil, !custom else {
                message = "未能确认线路，已保留原选择。"
                return
            }
            preferred = route.id
            message = "已记下偏好，下次远程连接时优先尝试。"
        }
    }

    private var routeRows: some View {
        Group2 {
            if !custom {
                Button {
                    preferred = ""
                    message = "下次远程连接时自动选择线路。"
                } label: {
                    routeLine("自动择线", detail: "按可达性和延迟选择", selected: preferred.isEmpty)
                }
                .buttonStyle(.giltStandard).disabled(busy)
                Divider2()
            }
            ForEach(model.computeRoutes) { route in
                let readOnly = route.id == "lan-udp" || custom
                let reachable = route.rttMs != nil && measured != nil
                let status = route.rttMs.map { "\($0) ms" } ?? (measured == nil ? "待检查" : "未连通")
                let detail = [verifying?.id == route.id ? "复核中" : status,
                              route.active ? "使用中" : "", readOnly ? "只读" : ""]
                    .filter { !$0.isEmpty }.joined(separator: " · ")
                if route.id != model.computeRoutes.first?.id { Divider2() }
                Button {
                    message = nil
                    verifying = route
                } label: {
                    routeLine(route.name, detail: detail, selected: !custom && preferred == route.id)
                }
                .buttonStyle(.giltStandard)
                .disabled(readOnly || busy || !reachable || ShotTour.on)
            }
        }
    }

    private func routeLine(_ title: String, detail: String, selected: Bool) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(Theme.body)
                Text(detail).font(Theme.label).foregroundStyle(Theme.ink2)
            }
            Spacer(minLength: 4)
            if selected {
                PhosphorIcon(glyph: .check, size: 18, weight: .light).foregroundStyle(Theme.tealInk)
                    .accessibilityLabel("已选")
            }
        }
        .padding(14).frame(minHeight: 48).contentShape(Rectangle())
    }
}
