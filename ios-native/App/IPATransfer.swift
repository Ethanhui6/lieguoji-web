import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

enum IPATransfer {
    struct Status: Sendable {
        var file: URL?
        var total: Int64 = 0
        var committed: Int64 = 0
        var received: Int64 = 0
        var available: Int64?
        var speed: Double = 0
        var source = ""
        var message = ""
        var verifying = false
        var canResume = false
        var ready = false
        var expiry: Date?
    }
    struct Plan: Sendable {
        let channel: String
        let version: String
        let build: Int
        let size: Int64?
        let sha256: String
        let hashes: [String]?
        let destination: URL
        let cellular: Bool
        var publishedMiB: Double? = nil
        var pinned: String? = nil

        func identify(size bytes: Int64) throws -> IPAIdentity {
            let target = IPAIdentity(channel: channel, version: version, build: build, total: bytes, sha256: sha256)
            guard target.valid, size == nil || size == bytes else { throw IPATransferError.incompatible }
            if let hashes, hashes.count != target.count || !hashes.allSatisfy(IPAIdentity.validDigest) {
                throw IPATransferError.noManifest
            }
            return target
        }
    }

    typealias Notify = @Sendable (Status) async -> Void
    typealias Probe = @Sendable (IPADownloadJournal.Index?) async throws -> [MirrorProbeResult]

    static func space(_ root: URL) -> Int64? {
        #if os(iOS)
        return try? root.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage
        #else
        return ((try? FileManager.default.attributesOfFileSystem(forPath: root.path)[.systemFreeSize]) as? NSNumber)?.int64Value
        #endif
    }

    static func restore(_ known: IPAStore.Entry) -> Status {
        var status = Status(file: known.url, total: known.bytes, available: space(IPAStore.directory))
        if known.partial {
            status.expiry = known.expiry
            do {
                var journal = try IPADownloadJournal.load(known.url)
                let target = journal.index.target
                try journal.reconcile(target: target, trusted: nil, digest: OnlinePlatform.ipaDigest)
                status.total = target.total
                status.committed = journal.index.completed
                status.message = journal.index.paused ? "已暂停，点继续恢复下载。" : "上次下载中断，联网后点继续。"
                status.canResume = true
                if journal.index.singleStream, known.bytes == 0 {
                    #if os(iOS)
                    status.canResume = true
                    status.message = IPASingleStream.resumeRecord(journal.credential) != nil
                        ? "已保留系统续传记录，点继续接着下载。"
                        : "此线路不支持分片。点继续将查找已完成的下载，无法恢复时从头下载。"
                    #else
                    status.canResume = IPASingleStream.resumeRecord(journal.credential) != nil
                    #endif
                }
            } catch {
                status.message = IPATransferError.incompatible.localizedDescription
            }
        } else {
            status.ready = true
            status.message = known.receipt?.share ?? "已有安装包，重新分享前会复核完整性。"
        }
        return status
    }

    static func run(_ plan: Plan, probe: @escaping Probe, notify: @escaping Notify) async throws -> URL {
        let root = plan.destination.deletingLastPathComponent()
        let fm = FileManager.default
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        guard (try fm.attributesOfItem(atPath: root.path))[.type] as? FileAttributeType == .typeDirectory
        else { throw IPATransferError.disk }
        let part = plan.destination.appendingPathExtension("part")
        var state = Status(total: plan.size ?? 0, available: space(root))
        if fm.fileExists(atPath: plan.destination.path) {
            // Reuse a matching completed file without contacting a mirror, even after an interrupted receipt write.
            state.file = plan.destination
            state.verifying = true
            state.message = "发现本地安装包，正在核对发布摘要。"
            await notify(state)
            guard let length = IPADownloadJournal.regularSize(plan.destination),
                  (try? plan.identify(size: length)) != nil,
                  OnlinePlatform.sha256OfFile(at: plan.destination) == plan.sha256 else { throw IPATransferError.incompatible }
            try Task.checkCancellation()
            IPAStore.register(plan.destination, sha256: plan.sha256)
            return plan.destination
        }

        var journal: IPADownloadJournal?
        do {
            if fm.fileExists(atPath: part.path) {
                state.file = part
                state.message = "正在复核已保存的分片…"
                await notify(state)
                var saved = try IPADownloadJournal.load(part)
                let target = try plan.identify(size: saved.index.target.total)
                try saved.reconcile(target: target, trusted: plan.hashes, digest: OnlinePlatform.ipaDigest)
                journal = saved
                state.total = target.total
                state.committed = saved.index.completed
                state.canResume = true
            }
            try Task.checkCancellation()
            let singleComplete = journal?.index.singleStream == true && IPADownloadJournal.regularSize(part) == state.total
            if !singleComplete && (state.total <= 0 || state.committed != state.total) {
                state.message = "正在检查节点和续传能力，测速流量不计入进度。"
                await notify(state)
                let results = try await probe(journal?.index)
                try Task.checkCancellation()
                let total = try IPAIdentity.transferTotal(exact: plan.size, saved: journal?.index.target.total,
                                                          publishedMiB: plan.publishedMiB, sha256: plan.sha256,
                                                          observed: results.filter(\.ok).map(\.contentLength))
                let target = try plan.identify(size: total)
                let valid = results.filter { $0.ok && $0.contentLength == total }
                guard !valid.isEmpty else { throw IPATransferError.noSource }
                state.total = total
                state.available = space(root)
                // Without publisher chunk hashes, require the exact original node or matching strong ETag.
                let original = journal?.index.source
                let tag = journal?.index.strongETag
                let compatible = valid.filter { node in
                    guard journal?.index.singleStream != true else { return node.url == original }
                    guard plan.hashes == nil, let original else { return true }
                    if let tag { return tag == node.strongETag }
                    return node.url == original
                }
                let preferred = plan.pinned ?? original
                let ranges = compatible.filter(\.supportsRange)
                let ranged = ranges.filter { $0.url == preferred } + ranges.filter { $0.url != preferred }
                guard let chosen = ranged.first ?? compatible.first, let url = URL(string: chosen.url) else {
                    throw IPATransferError.staleSource
                }
                var required = total - state.committed
                #if os(iOS)
                var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
                request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
                request.allowsCellularAccess = plan.cellular
                let key = "ipa|\(plan.sha256)|\(chosen.url)|full"
                if journal?.index.singleStream == true,
                   BackgroundTransfer.shared.hasCompletedFile(request, id: key, bytes: total) { required = 0 }
                #endif
                guard let free = state.available, free >= required + 1_048_576 else {
                    await notify(state)
                    throw IPATransferError.disk
                }
                let continuing = journal != nil
                if !continuing {
                    try Task.checkCancellation()
                    journal = try IPADownloadJournal.create(part, target: target, source: chosen.url,
                                                             strongETag: chosen.strongETag, single: !chosen.supportsRange)
                }
                guard var active = journal else { throw IPATransferError.disk }
                state.file = part
                state.canResume = true
                state.source = chosen.name
                if active.index.singleStream {
                    state.message = continuing ? "正在接续系统下载…" : "此线路仅支持整包下载，暂停时将尝试保存进度。"
                    await notify(state)
                    let snapshot = state
                    let progress: @Sendable (Int64) -> Void = { bytes in
                        var live = snapshot
                        live.received = min(live.total, max(0, bytes))
                        live.message = "系统正在下载完整安装包，完成后核对文件。"
                        let update = live
                        Task { await notify(update) }
                    }
                    #if os(iOS)
                    let stream = active
                    let (path, http) = try await BackgroundTransfer.shared.download(
                        request, id: key, maximumBytes: target.total, resumeFile: stream.credential,
                        progress: { written, _ in progress(written) })
                    defer { try? fm.removeItem(at: path) }
                    guard http.statusCode == 200 || http.statusCode == 206,
                          IPARangeResponse.isBinary(type: http.value(forHTTPHeaderField: "Content-Type"),
                                                    encoding: http.value(forHTTPHeaderField: "Content-Encoding")),
                          IPADownloadJournal.regularSize(path) == target.total else { throw IPATransferError.singleExpired }
                    _ = try fm.replaceItemAt(stream.part, withItemAt: path)
                    #else
                    let stream = IPASingleStream(journal: active, resumed: continuing, progress: progress)
                    try await stream.run(url: url, cellular: plan.cellular)
                    #endif
                } else {
                    guard !ranged.isEmpty else { throw IPATransferError.staleSource }
                    let nodes = ranged.filter { node in
                        plan.hashes != nil || node.url == chosen.url ||
                            (chosen.strongETag != nil && chosen.strongETag == node.strongETag)
                    }
                    try await fill(plan, nodes: nodes, journal: &active, status: &state, notify: notify)
                    journal = active
                }
            }

            try Task.checkCancellation()
            guard var complete = journal else { throw IPATransferError.incomplete }
            state.received = state.total
            state.message = "已接收安装包，正在核对完整性…"
            state.verifying = true
            state.speed = 0
            await notify(state)
            guard IPADownloadJournal.regularSize(part) == complete.index.target.total,
                  OnlinePlatform.sha256OfFile(at: part) == plan.sha256 else {
                try Task.checkCancellation()
                if !complete.index.singleStream {
                    try complete.reconcile(target: complete.index.target, trusted: plan.hashes, digest: OnlinePlatform.ipaDigest)
                    if !complete.missing.isEmpty {
                        state.committed = complete.index.completed
                        await notify(state)
                        throw IPATransferError.incomplete
                    }
                }
                throw IPATransferError.corrupt
            }
            try Task.checkCancellation()
            try fm.moveItem(at: part, to: plan.destination)
            IPAStore.register(plan.destination, sha256: plan.sha256)
            complete.removeSidecars()
            return plan.destination
        } catch {
            // Reopen the last committed snapshot. A throwing child must never restore an older in-memory bitmap.
            if Task.isCancelled, journal != nil, var current = try? IPADownloadJournal.load(part),
               current.index.target == journal?.index.target {
                try? current.markPaused()
            }
            throw error
        }
    }

    private struct Block: Sendable {
        let piece: IPAPiece
        let bytes: Data
        let node: String
    }

    private actor NodePool {
        let nodes: [MirrorProbeResult]
        private var route: UpdateRoutePolicy
        init(_ nodes: [MirrorProbeResult]) {
            self.nodes = nodes
            route = UpdateRoutePolicy(ordered: nodes.map(\.url))
        }
        func next() -> MirrorProbeResult? { nodes.first { $0.url == route.current } }
        func succeeded(_ url: String) -> String {
            route.succeeded(url)
            return next()?.name ?? ""
        }
        func reject(_ url: String, invalid: Bool) { route.failed(url, invalidResponse: invalid) }
    }

    private static func fetch(_ piece: IPAPiece, target: IPAIdentity, hashes: [String]?, pool: NodePool,
                              network: IPAHTTP) async throws -> Block {
        var reason: Error = IPATransferError.noSource
        for attempt in 0..<6 {
            try Task.checkCancellation()
            guard let node = await pool.next(), let url = URL(string: node.url) else { break }
            do {
                let reply = try await network.downloadPiece(url: url, piece: piece, ifRange: node.strongETag,
                                                           digest: target.sha256)
                let http = reply.response
                guard IPARangeResponse.validate(status: http.statusCode, header: http.value(forHTTPHeaderField: "Content-Range"),
                                                type: http.value(forHTTPHeaderField: "Content-Type"),
                                                encoding: http.value(forHTTPHeaderField: "Content-Encoding"),
                                                piece: piece, total: target.total,
                                                length: http.value(forHTTPHeaderField: "Content-Length").flatMap(Int64.init)),
                      IPARangeResponse.validBody(reply.data, for: piece),
                      node.strongETag == nil || node.strongETag == reply.strongETag,
                      hashes == nil || hashes?[piece.index] == OnlinePlatform.ipaDigest(reply.data) else {
                    throw IPATransferError.incorrectRange
                }
                let current = await pool.succeeded(node.url)
                return Block(piece: piece, bytes: reply.data, node: current.isEmpty ? node.name : current)
            } catch {
                try Task.checkCancellation()
                let invalid = error as? IPATransferError == .incorrectRange
                if invalid { reason = error }
                await pool.reject(node.url, invalid: invalid)
                if attempt < 5, !invalid, await pool.next()?.url == node.url {
                    try await Task.sleep(nanoseconds: UInt64(220_000_000 << min(attempt, 3)))
                }
            }
        }
        throw reason
    }

    private static func fill(_ plan: Plan, nodes: [MirrorProbeResult], journal: inout IPADownloadJournal,
                             status: inout Status, notify: Notify) async throws {
        let network = IPAHTTP(cellular: plan.cellular)
        defer { network.finish() }
        let pool = NodePool(nodes)
        let target = journal.index.target
        let started = ProcessInfo.processInfo.systemUptime
        var samples: [(TimeInterval, Int64)] = [(started, status.committed)]
        var pending = journal.missing.makeIterator()
        status.message = "暂停会保留已核对的部分，继续时只补缺少的内容。"
        await notify(status)
        try await withThrowingTaskGroup(of: Block.self) { group in
            // iOS owns the request queue, with up to four host connections.
            // Give the system the whole ordinary IPA so it can keep downloading
            // when no Swift code is scheduled. Bound exceptional oversized packs.
            #if os(iOS)
            let window = 48
            #else
            let window = 4
            #endif
            for _ in 0..<window {
                guard let piece = pending.next() else { break }
                group.addTask { try await fetch(piece, target: target, hashes: plan.hashes, pool: pool, network: network) }
            }
            while let block = try await group.next() {
                try Task.checkCancellation()
                try journal.commit(block.bytes, piece: block.piece, trusted: plan.hashes, digest: OnlinePlatform.ipaDigest)
                status.committed = journal.index.completed
                status.source = block.node
                let now = ProcessInfo.processInfo.systemUptime
                while samples.count > 1 && samples[1].0 < now - 4 { samples.removeFirst() }
                let elapsed = now - samples[0].0
                status.speed = elapsed < 0.6 ? 0 : Double(status.committed - samples[0].1) / elapsed / 1_048_576
                samples.append((now, status.committed))
                await notify(status)
                try Task.checkCancellation()
                if let piece = pending.next() {
                    group.addTask { try await fetch(piece, target: target, hashes: plan.hashes, pool: pool, network: network) }
                }
            }
        }
    }
}
