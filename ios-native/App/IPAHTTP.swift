import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// One ephemeral session per transfer, with a bounded buffer for each active request.
/// Range-ignoring mirrors are stopped after a small probe, never buffered as full IPAs.
final class IPAHTTP: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    struct Reply: Sendable {
        let response: HTTPURLResponse
        let data: Data
        let latency: TimeInterval
        let duration: TimeInterval
        var delivery: URL? = nil
        func acknowledge() async {
            #if os(iOS)
            if let delivery { await BackgroundTransfer.shared.acknowledge(delivery) }
            #endif
        }
        var strongETag: String? {
            guard let value = response.value(forHTTPHeaderField: "ETag"),
                  value.first == "\"", value.last == "\"", value.count > 2 else { return nil }
            return value
        }
    }
    private final class Request {
        let limit: Int
        let probe: Bool
        let started = ProcessInfo.processInfo.systemUptime
        var receivedAt: TimeInterval = 0
        var payload = Data()
        var response: HTTPURLResponse?
        let done: CheckedContinuation<Reply, Error>
        init(limit: Int, probe: Bool, done: CheckedContinuation<Reply, Error>) {
            self.limit = limit
            self.probe = probe
            self.done = done
        }
    }

    private let cellular: Bool
    private let lock = NSLock()
    private var pending: [Int: Request] = [:]
    private var session: URLSession!

    init(cellular: Bool) {
        self.cellular = cellular
        super.init()
        let config = URLSessionConfiguration.ephemeral
        config.allowsCellularAccess = cellular
        config.httpMaximumConnectionsPerHost = 4
        config.timeoutIntervalForRequest = 12
        config.timeoutIntervalForResource = 35
        session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
    }

    func finish() { session.invalidateAndCancel() }

    static func transferRequest(url: URL, piece: IPAPiece? = nil, ifRange: String? = nil,
                                digest: String, cellular: Bool) -> (request: URLRequest, id: String) {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData,
                                 timeoutInterval: piece == nil ? 60 : 22)
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        if let piece {
            request.setValue("bytes=\(piece.start)-\(piece.end)", forHTTPHeaderField: "Range")
            if let ifRange { request.setValue(ifRange, forHTTPHeaderField: "If-Range") }
        }
        request.allowsCellularAccess = cellular
        let id = "ipa|\(digest)|\(url.absoluteString)" + (piece == nil ? "|full" : "")
        return (request, id)
    }

    enum StatusKind: Equatable, Sendable {
        case ok
        case retryableTransient
        case rangeUnsupported
        case permanentInvalid
    }

    /// Classify HTTP status + MIME/encoding so transient congestion (408/429/5xx)
    /// retries cleanly instead of permanently blacklisting a healthy mirror as an
    /// invalid/range-broken host.
    static func classify(status: Int, probe: Bool, binary: Bool) -> StatusKind {
        if status == 408 || status == 429 || (500...599).contains(status) {
            return .retryableTransient
        }
        guard binary else { return .permanentInvalid }
        if status == 206 { return .ok }
        if status == 200 { return probe ? .ok : .rangeUnsupported }
        return .permanentInvalid
    }

    /// Reusable selection-change and route-stability rules shared across
    /// `HotPackManager` and `IPATransfer` so editing resource selections keeps
    /// every verifiable partial/staged asset and steady routes resist brief blips.
    enum ResumeRetention {
        struct SelectionDiff: Equatable, Sendable {
            let kept: Set<String>
            let retired: Set<String>
            let added: Set<String>
            let preserveRoute: Bool
        }

        static func planSelectionChange(previous: Set<String>, next: Set<String>) -> SelectionDiff {
            let kept = previous.intersection(next)
            let retired = previous.subtracting(next)
            let added = next.subtracting(previous)
            return SelectionDiff(kept: kept, retired: retired, added: added, preserveRoute: !kept.isEmpty)
        }

        /// Coalesces simultaneous failures across concurrent requests on the same
        /// route into one network incident and grants proven-steady routes one
        /// extra retry before switching hosts. Permanent/corrupt errors still
        /// switch immediately.
        struct RouteStability: Equatable, Sendable {
            static let burstCoalesceSeconds: TimeInterval = 2.0
            static let steadySuccessThreshold = 4

            private var steadyCounts: [String: Int] = [:]
            private var failureIncidents: [String: Int] = [:]
            private var lastIncidentAt: [String: TimeInterval] = [:]

            mutating func recordSuccess(route: String) {
                let key = route.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !key.isEmpty else { return }
                steadyCounts[key, default: 0] += 1
                failureIncidents[key] = 0
                lastIncidentAt[key] = nil
            }

            /// Returns `true` when the caller should actually switch away from `route`,
            /// or `false` when the route should stay pinned and retry.
            mutating func shouldSwitchRoute(
                route: String,
                permanentInvalid: Bool,
                at now: TimeInterval
            ) -> Bool {
                let key = route.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !key.isEmpty else { return true }
                if permanentInvalid {
                    steadyCounts[key] = 0
                    failureIncidents[key] = 0
                    lastIncidentAt[key] = nil
                    return true
                }
                if let prev = lastIncidentAt[key], now.isFinite, prev.isFinite,
                   now >= prev, now - prev < Self.burstCoalesceSeconds {
                    // Concurrent workers failing during the same 2s hiccup count as one incident.
                    return false
                }
                lastIncidentAt[key] = now.isFinite ? now : 0
                let incidents = (failureIncidents[key] ?? 0) + 1
                failureIncidents[key] = incidents
                let threshold = (steadyCounts[key] ?? 0) >= Self.steadySuccessThreshold ? 3 : 2
                if incidents >= threshold {
                    steadyCounts[key] = 0
                    failureIncidents[key] = 0
                    lastIncidentAt[key] = nil
                    return true
                }
                return false
            }

            mutating func reset(route: String? = nil) {
                if let route {
                    let key = route.trimmingCharacters(in: .whitespacesAndNewlines)
                    steadyCounts[key] = nil
                    failureIncidents[key] = nil
                    lastIncidentAt[key] = nil
                } else {
                    steadyCounts.removeAll()
                    failureIncidents.removeAll()
                    lastIncidentAt.removeAll()
                }
            }
        }
    }

    #if os(iOS)
    static func pieceReply(_ output: (URL, HTTPURLResponse), piece: IPAPiece,
                           started: TimeInterval) async throws -> Reply {
        try Task.checkCancellation()
        let (file, http) = output
        let binary = IPARangeResponse.isBinary(type: http.value(forHTTPHeaderField: "Content-Type"),
                                               encoding: http.value(forHTTPHeaderField: "Content-Encoding"))
        switch classify(status: http.statusCode, probe: false, binary: binary) {
        case .ok:
            guard IPADownloadJournal.regularSize(file) == piece.length else {
                await BackgroundTransfer.shared.acknowledge(file)
                throw IPATransferError.incorrectRange
            }
        case .retryableTransient:
            await BackgroundTransfer.shared.acknowledge(file)
            throw URLError(.badServerResponse)
        case .rangeUnsupported, .permanentInvalid:
            await BackgroundTransfer.shared.acknowledge(file)
            throw IPATransferError.incorrectRange
        }
        // Keep the receipt until the serial writer has persisted the new bitmap.
        return Reply(response: http, data: try Data(contentsOf: file, options: .mappedIfSafe),
                     latency: 0, duration: ProcessInfo.processInfo.systemUptime - started, delivery: file)
    }
    #endif

    func downloadPiece(url: URL, piece: IPAPiece, ifRange: String?, digest: String) async throws -> Reply {
        #if os(iOS)
        let start = ProcessInfo.processInfo.systemUptime
        let (request, id) = Self.transferRequest(url: url, piece: piece, ifRange: ifRange,
                                                  digest: digest, cellular: cellular)
        let output = try await BackgroundTransfer.shared.download(request, id: id, maximumBytes: piece.length)
        return try await Self.pieceReply(output, piece: piece, started: start)
        #else
        return try await read(url: url, piece: piece, ifRange: ifRange)
        #endif
    }

    func read(url: URL, piece: IPAPiece, probe: Bool = false, ifRange: String? = nil) async throws -> Reply {
        try Task.checkCancellation()
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: probe ? 6 : 12)
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        request.setValue("bytes=\(piece.start)-\(piece.end)", forHTTPHeaderField: "Range")
        if let ifRange { request.setValue(ifRange, forHTTPHeaderField: "If-Range") }
        let task = session.dataTask(with: request)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                lock.lock()
                if Task.isCancelled {
                    lock.unlock()
                    continuation.resume(throwing: CancellationError())
                    return
                }
                pending[task.taskIdentifier] = Request(limit: Int(piece.length), probe: probe, done: continuation)
                task.resume()
                lock.unlock()
            }
        } onCancel: {
            self.lock.lock()
            task.cancel()
            self.lock.unlock()
        }
    }

    private func current(_ task: URLSessionTask) -> Request? {
        lock.lock()
        defer { lock.unlock() }
        return pending[task.taskIdentifier]
    }

    private func end(_ task: URLSessionTask, error: Error?) {
        lock.lock()
        let entry = pending.removeValue(forKey: task.taskIdentifier)
        lock.unlock()
        guard let entry else { return }
        if let error {
            entry.done.resume(throwing: error)
        } else if let response = entry.response {
            let duration = ProcessInfo.processInfo.systemUptime - entry.receivedAt
            entry.done.resume(returning: Reply(response: response, data: entry.payload,
                                               latency: entry.receivedAt - entry.started, duration: max(0.02, duration)))
        } else {
            entry.done.resume(throwing: IPATransferError.incorrectRange)
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        guard let entry = current(dataTask), let http = response as? HTTPURLResponse else {
            end(dataTask, error: IPATransferError.incorrectRange)
            completionHandler(.cancel)
            return
        }
        let binary = IPARangeResponse.isBinary(type: http.value(forHTTPHeaderField: "Content-Type"),
                                               encoding: http.value(forHTTPHeaderField: "Content-Encoding"))
        switch Self.classify(status: http.statusCode, probe: entry.probe, binary: binary) {
        case .ok:
            entry.response = http
            entry.receivedAt = ProcessInfo.processInfo.systemUptime
            completionHandler(.allow)
        case .retryableTransient:
            end(dataTask, error: URLError(.badServerResponse))
            completionHandler(.cancel)
        case .rangeUnsupported, .permanentInvalid:
            end(dataTask, error: IPATransferError.incorrectRange)
            completionHandler(.cancel)
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard let entry = current(dataTask) else { return }
        let left = entry.limit - entry.payload.count
        if entry.probe, entry.response?.statusCode == 200, data.count >= left {
            entry.payload.append(data.prefix(left))
            end(dataTask, error: nil)
            dataTask.cancel()
        } else if data.count > left {
            end(dataTask, error: IPATransferError.incorrectRange)
            dataTask.cancel()
        } else {
            entry.payload.append(data)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        end(task, error: error)
    }
}

/// A Range-less node uses the operating system's streaming download task. Its opaque
/// resume data is optional and belongs only to the original single-stream journal.
final class IPASingleStream: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let journal: IPADownloadJournal
    private let resumed: Bool
    private let progress: @Sendable (Int64) -> Void
    private let lock = NSLock()
    private var pausePending = false
    private var continuation: CheckedContinuation<Void, Error>?
    private var completion: Result<Void, Error>?
    private var fileResult: Result<Void, Error>?
    private var invalidResume = false
    private var lastProgress: TimeInterval = 0

    init(journal: IPADownloadJournal, resumed: Bool, progress: @escaping @Sendable (Int64) -> Void) {
        self.journal = journal
        self.resumed = resumed
        self.progress = progress
    }

    static func resumeRecord(_ url: URL) -> Data? {
        guard let count = IPADownloadJournal.regularSize(url), count > 0, count <= 4_194_304,
              let data = try? Data(contentsOf: url),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil),
              let record = plist as? [String: Any], !record.isEmpty else { return nil }
        return data
    }

    func run(url: URL, cellular: Bool) async throws {
        try Task.checkCancellation()
        let config = URLSessionConfiguration.ephemeral
        config.allowsCellularAccess = cellular
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 1_800
        let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let task: URLSessionDownloadTask
        if resumed {
            guard let data = Self.resumeRecord(journal.credential) else { throw IPATransferError.singleExpired }
            task = session.downloadTask(withResumeData: data)
        } else {
            var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
            request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
            task = session.downloadTask(with: request)
        }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                lock.lock()
                if Task.isCancelled {
                    lock.unlock()
                    continuation.resume(throwing: CancellationError())
                    return
                }
                self.continuation = continuation
                task.resume()
                lock.unlock()
            }
        } onCancel: {
            self.pause(task)
        }
    }

    private func pause(_ task: URLSessionDownloadTask) {
        lock.lock()
        guard continuation != nil, !pausePending, completion == nil else { lock.unlock(); return }
        pausePending = true
        lock.unlock()
        task.cancel(byProducingResumeData: { [self] data in
            lock.lock()
            if let data, !data.isEmpty {
                try? data.write(to: journal.credential, options: .atomic)
            }
            pausePending = false
            resolveLocked()
        })
    }

    // Do not give the next attempt access to the journal until both delegate callbacks have drained.
    private func resolveLocked() {
        guard let completion, !pausePending, let continuation else { lock.unlock(); return }
        self.continuation = nil
        lock.unlock()
        continuation.resume(with: completion)
    }

    private func acceptable(_ task: URLSessionDownloadTask) -> Bool {
        guard let http = task.response as? HTTPURLResponse,
              IPARangeResponse.isBinary(type: http.value(forHTTPHeaderField: "Content-Type"),
                                        encoding: http.value(forHTTPHeaderField: "Content-Encoding")) else { return false }
        if !resumed { return http.statusCode == 200 }
        guard http.statusCode == 206, let range = http.value(forHTTPHeaderField: "Content-Range"),
              let start = Int64(range.lowercased().replacingOccurrences(of: "bytes ", with: "").prefix(while: { $0.isNumber })),
              start > 0, start < journal.index.target.total else { return false }
        let tail = IPAPiece(index: 0, start: start, end: journal.index.target.total - 1)
        return IPARangeResponse.validate(status: http.statusCode, header: range, type: nil, encoding: nil,
                                         piece: tail, total: journal.index.target.total,
                                         length: http.value(forHTTPHeaderField: "Content-Length").flatMap(Int64.init))
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard acceptable(downloadTask), totalBytesWritten <= journal.index.target.total else {
            invalidResume = true
            downloadTask.cancel()
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        if now - lastProgress >= 0.25 {
            progress(totalBytesWritten)
            lastProgress = now
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        do {
            guard !invalidResume, acceptable(downloadTask),
                  IPADownloadJournal.regularSize(location) == journal.index.target.total else {
                throw IPATransferError.singleExpired
            }
            _ = try FileManager.default.replaceItemAt(journal.part, withItemAt: location)
            fileResult = .success(())
        } catch { fileResult = .failure(error) }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock()
        if let data = (error as NSError?)?.userInfo["NSURLSessionDownloadTaskResumeData"] as? Data, !data.isEmpty {
            try? data.write(to: journal.credential, options: .atomic)
        }
        if let fileResult { completion = fileResult }
        else if invalidResume || resumed { completion = .failure(IPATransferError.singleExpired) }
        else { completion = .failure(error ?? IPATransferError.noSource) }
        resolveLocked()
    }
}
