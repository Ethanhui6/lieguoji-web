import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

enum IPATransfer {
    struct Status: Sendable {
        var file: URL?
        var total: Int64 = 0
        var committed: Int64 = 0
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
    typealias Probe = @Sendable () async throws -> [MirrorProbeResult]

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
                    status.canResume = IPASingleStream.resumeRecord(journal.credential) != nil
                    status.message = status.canResume
                        ? "单流已暂停，继续时尝试系统续传。"
                        : "此节点未留下可用的续传记录。可保留文件，或点放弃下载后换节点重下。"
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
                let results = try await probe()
                try Task.checkCancellation()
                let total = try IPAIdentity.transferTotal(exact: plan.size, saved: journal?.index.target.total,
                                                          publishedMiB: plan.publishedMiB, sha256: plan.sha256,
                                                          observed: results.filter(\.ok).map(\.contentLength))
                let target = try plan.identify(size: total)
                let valid = results.filter { $0.ok && $0.contentLength == total }
                guard !valid.isEmpty else { throw IPATransferError.noSource }
                state.total = total
                state.available = space(root)
                guard let free = state.available, free >= (total - state.committed) + 1_048_576 else {
                    await notify(state)
                    throw IPATransferError.disk
                }
                // Without publisher chunk hashes, require the exact original node or matching strong ETag.
                let original = journal?.index.source
                let tag = journal?.index.strongETag
                let compatible = valid.filter { node in
                    guard journal?.index.singleStream != true else { return node.url == original }
                    guard plan.hashes == nil, let original else { return true }
                    if let tag { return tag == node.strongETag }
                    return node.url == original
                }
                let ranged = compatible.filter(\.supportsRange)
                guard let chosen = ranged.first ?? compatible.first, let url = URL(string: chosen.url) else {
                    throw IPATransferError.staleSource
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
                    state.message = continuing ? "正在尝试系统单流续传…" : "节点只支持单流，暂停时将尝试保存系统续传凭据。"
                    await notify(state)
                    let snapshot = state
                    let stream = IPASingleStream(journal: active, resumed: continuing) { bytes in
                        var live = snapshot
                        live.message = String(format: "单流已接收 %.1f MB，待整包校验。", Double(bytes) / 1_048_576)
                        let update = live
                        Task { await notify(update) }
                    }
                    try await stream.run(url: url, cellular: plan.cellular)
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
            state.message = "数据已接收，正在校验整包 SHA-256…"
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
        var banned = Set<String>()
        var cursor = 0
        init(_ nodes: [MirrorProbeResult]) { self.nodes = nodes }
        func next() -> MirrorProbeResult? {
            for _ in nodes {
                let node = nodes[cursor]
                cursor = (cursor + 1) % nodes.count
                if !banned.contains(node.url) { return node }
            }
            return nil
        }
        func reject(_ url: String) { banned.insert(url) }
    }

    private static func fetch(_ piece: IPAPiece, target: IPAIdentity, hashes: [String]?, pool: NodePool,
                              network: IPAHTTP) async throws -> Block {
        var reason: Error = IPATransferError.noSource
        for attempt in 0..<4 {
            try Task.checkCancellation()
            guard let node = await pool.next(), let url = URL(string: node.url) else { break }
            do {
                let reply = try await network.read(url: url, piece: piece, ifRange: node.strongETag)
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
                return Block(piece: piece, bytes: reply.data, node: node.name)
            } catch {
                try Task.checkCancellation()
                if error as? IPATransferError == .incorrectRange {
                    await pool.reject(node.url)
                    reason = error
                }
                if attempt < 3 { try await Task.sleep(nanoseconds: UInt64(200_000_000 << attempt)) }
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
        status.message = "只下载缺失分片，关闭窗口不影响下载。"
        await notify(status)
        try await withThrowingTaskGroup(of: Block.self) { group in
            for _ in 0..<4 {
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
