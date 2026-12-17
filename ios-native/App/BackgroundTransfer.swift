import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if os(iOS)
import UIKit
#endif

/// The OS owns transfers. A caller owns only the delivered temporary file.
/// A cold launch reconnects to existing tasks by content and byte interval.
/// No downloaded bytes enter the game until the owner's original checks pass.
final class BackgroundTransfer: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    static let shared = BackgroundTransfer()
    static let identifier = "com.lieguoji.native.updates.v1"
    typealias Output = (URL, HTTPURLResponse)
    enum Batch: String, Sendable { case ipa, hotpack }
    struct HTTPFailure: Error { let status: Int }
    private var paused = Set<Batch>()

    // Only a digest and two scheduling flags are stored with the system task.
    // Version 1 used the bare digest, which remains valid for reconnection.
    private static func taskKey(_ task: URLSessionTask) -> String? {
        guard let key = task.taskDescription?.split(separator: ":").last.map(String.init),
              IPAIdentity.validDigest(key) else { return nil }
        return key
    }

    private static func belongs(_ task: URLSessionTask, to batch: Batch) -> Bool {
        task.taskDescription?.hasPrefix(batch.rawValue + ":") == true
    }

    private static func rangeLength(_ task: URLSessionTask) -> Int64? {
        // Foundation may internally use Range to resume a whole download.
        if task.taskDescription?.contains(":full:") == true { return nil }
        return rangeLength(task.originalRequest)
    }
    typealias Progress = @Sendable (Int64, Int64) -> Void

    // All mutation is serialized by queue, including delegate callbacks.
    private final class Listener: @unchecked Sendable {
        let token: UUID
        let callback: Progress
        let done: CheckedContinuation<Output, Error>
        var task: URLSessionDownloadTask?
        var request: URLRequest?
        var lastUpdate: TimeInterval = 0
        var cancelling = false
        var batch: Batch = .ipa
        var pauseWaiters: [DispatchGroup] = []
        var expectedRange: Int64?
        var ceiling: Int64?
        var resumeFile: URL?
        init(_ token: UUID, _ callback: @escaping Progress, _ done: CheckedContinuation<Output, Error>) {
            self.token = token
            self.callback = callback
            self.done = done
        }
    }

    // Bind resume data to the original URL, content and network policy. A
    // user who turns off cellular data must not replay a cellular request.
    private struct Resume: Codable {
        let key: String
        let data: Data
    }

    private struct Receipt: Codable {
        let status: Int
        let headers: [String: String]
        let bytes: Int64
    }

    private let queue = DispatchQueue(label: "com.lieguoji.updates.files", qos: .utility)
    private let delegates = OperationQueue()
    private let fm = FileManager.default
    private let root = (FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
        ?? FileManager.default.temporaryDirectory)
        .appendingPathComponent("UpdateTransfers-v1", isDirectory: true)
    private var listeners = [String: Listener]()
    private var completionHandlers = [() -> Void]()
    private var finishedBeforeRegistration = false
    private var session: URLSession!
    private override init() {
        super.init()
        delegates.maxConcurrentOperationCount = 1
        delegates.underlyingQueue = queue
        #if os(iOS)
        let config = URLSessionConfiguration.background(withIdentifier: Self.identifier)
        config.sessionSendsLaunchEvents = true
        config.isDiscretionary = false
        #else
        let config = URLSessionConfiguration.ephemeral
        #endif
        config.httpMaximumConnectionsPerHost = 4
        config.timeoutIntervalForRequest = 35
        config.timeoutIntervalForResource = 24 * 60 * 60
        config.httpShouldSetCookies = false
        config.urlCache = nil
        session = URLSession(configuration: config, delegate: self, delegateQueue: delegates)
        queue.async { self.cleanExpiredFiles() }
    }

    func reconnect(_ completion: @escaping () -> Void) {
        queue.async {
            if self.finishedBeforeRegistration {
                self.finishedBeforeRegistration = false
                DispatchQueue.main.async { completion() }
            } else {
                self.completionHandlers.append(completion)
            }
        }
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        // All orphaned responses have been stored before telling iOS that it
        // can suspend the process. Never wait for an unrelated future task.
        let handlers = completionHandlers
        finishedBeforeRegistration = handlers.isEmpty
        completionHandlers.removeAll()
        DispatchQueue.main.async { handlers.forEach { $0() } }
    }

    private func resumeData(_ key: String, url: URL?) -> Data? {
        let record = url ?? file(key, "resume")
        guard let size = IPADownloadJournal.regularSize(record), size > 0, size < 4_200_000,
              let bytes = try? Data(contentsOf: record),
              let stored = try? PropertyListDecoder().decode(Resume.self, from: bytes),
              stored.key == key, !stored.data.isEmpty, stored.data.count <= 4_194_304,
              let value = try? PropertyListSerialization.propertyList(from: stored.data, format: nil),
              let metadata = value as? [String: Any], !metadata.isEmpty else { return nil }
        return stored.data
    }

    private func saveResume(_ data: Data?, key: String, url: URL?) {
        let record = url ?? file(key, "resume")
        guard let data, !data.isEmpty, data.count <= 4_194_304,
              let bytes = try? PropertyListEncoder().encode(Resume(key: key, data: data)) else { return }
        try? bytes.write(to: record, options: .atomic)
    }

    private func cleanExpiredFiles() {
        let expiry = Date().addingTimeInterval(-7 * 24 * 3600)
        let files = (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for url in files where ["body","receipt","resume","delivery"].contains(url.pathExtension) {
            if let date = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
               date < expiry { try? fm.removeItem(at: url) }
        }
    }

    private func file(_ id: String, _ suffix: String) -> URL {
        root.appendingPathComponent(id).appendingPathExtension(suffix)
    }

    private static func rangeLength(_ request: URLRequest?) -> Int64? {
        guard let range = request?.value(forHTTPHeaderField: "Range"), range.hasPrefix("bytes=") else { return nil }
        let ends = range.dropFirst(6).split(separator: "-", omittingEmptySubsequences: false)
        guard ends.count == 2, let first = Int64(ends[0]), let last = Int64(ends[1]),
              first >= 0, last >= first, last < Int64.max else { return nil }
        return last - first + 1
    }

    private static func key(_ id: String, _ request: URLRequest) -> String {
        let range = request.value(forHTTPHeaderField: "Range") ?? "full"
        let tag = request.value(forHTTPHeaderField: "If-Range") ?? ""
        let endpoint = request.url?.absoluteString ?? ""
        return OnlinePlatform.ipaDigest(Data("\(id)|\(endpoint)|\(range)|\(tag)|\(request.allowsCellularAccess)".utf8))
    }

    func hasCompletedFile(_ request: URLRequest, id: String, bytes: Int64) -> Bool {
        let key = Self.key(id, request)
        return IPADownloadJournal.regularSize(file(key, "body")) == bytes && fm.fileExists(atPath: file(key, "receipt").path)
    }

    func completedFile(_ request: URLRequest, id: String) async throws -> Output? {
        guard let url = request.url else { throw URLError(.badURL) }
        let key = Self.key(id, request)
        return try await withCheckedThrowingContinuation { done in
            queue.async {
                guard self.listeners[key] == nil else { done.resume(returning: nil); return }
                do { done.resume(returning: try self.take(key, url: url)) }
                catch { done.resume(throwing: error) }
            }
        }
    }

    func runningBytes(_ request: URLRequest, id: String) async -> Int64? {
        let key = Self.key(id, request)
        return await withCheckedContinuation { done in
            session.getAllTasks { tasks in
                let task = tasks.first {
                    Self.taskKey($0) == key && ($0.state == .running || $0.state == .suspended)
                }
                done.resume(returning: task.map { max(0, $0.countOfBytesReceived) })
            }
        }
    }

    func acknowledge(_ body: URL) async {
        let key = body.deletingPathExtension().lastPathComponent
        guard IPAIdentity.validDigest(key), body == file(key, "body") else { return }
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            queue.async {
                try? self.fm.removeItem(at: self.file(key, "receipt"))
                try? self.fm.removeItem(at: body)
                done.resume()
            }
        }
    }

    func activate(_ batch: Batch) async {
        if Task.isCancelled { return }
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            queue.async {
                self.paused.remove(batch)
                done.resume()
            }
        }
    }

    // A relaunched app may still be checking the catalogue, with zero
    // listeners but requests in flight. Wait for both kinds of cancellation.
    // Upgrade path for an already running job with a v1 bare task digest.
    // A request belongs to a batch only if the original identity hashes back
    // to its exact key. Never guess from pathname or CDN hostname alone.
    typealias LegacyIDs = @Sendable (URLRequest) -> [String]
    private static func matches(_ task: URLSessionTask, key: String, batch: Batch, ids: LegacyIDs?) -> Bool {
        if belongs(task, to: batch) { return true }
        return task.taskDescription == key && matchesSelection(task.originalRequest, key: key, ids: ids)
    }

    private static func matchesSelection(_ request: URLRequest?, key: String, ids: LegacyIDs?) -> Bool {
        guard let request, let ids else { return false }
        return ids(request).contains { Self.key($0, request) == key }
    }

    func pause(_ batch: Batch, matchingOnly: Bool = false, legacy: LegacyIDs? = nil) async {
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            queue.async {
                if !matchingOnly { self.paused.insert(batch) }
                let stopped = DispatchGroup()
                let entries = self.listeners.filter { key, entry in
                    entry.batch == batch && (!matchingOnly || Self.matchesSelection(entry.request, key: key, ids: legacy))
                }
                for (key, entry) in entries {
                    stopped.enter()
                    entry.pauseWaiters.append(stopped)
                    self.cancel(key, token: entry.token)
                }
                self.session.getAllTasks { tasks in
                    self.queue.async {
                        for case let task as URLSessionDownloadTask in tasks {
                            guard let key = Self.taskKey(task), entries[key] == nil,
                                  task.state == .running || task.state == .suspended else { continue }
                            if matchingOnly {
                                var request = task.originalRequest
                                if task.taskDescription?.contains(":full:") == true {
                                    request?.setValue(nil, forHTTPHeaderField: "Range")
                                }
                                guard Self.matchesSelection(request, key: key, ids: legacy) else { continue }
                            } else if !Self.matches(task, key: key, batch: batch, ids: legacy) { continue }
                            if Self.rangeLength(task) != nil {
                                task.cancel()
                            } else {
                                stopped.enter()
                                task.cancel(byProducingResumeData: { data in
                                    self.queue.async {
                                        self.saveResume(data, key: key, url: nil)
                                        stopped.leave()
                                    }
                                })
                            }
                        }
                        stopped.notify(queue: self.queue) { done.resume() }
                    }
                }
            }
        }
    }

    /// Each unique request has one consumer. The caller verifies the returned
    /// HTTP status, Content-Range, length and manifest digest, then deletes it.
    func download(_ request: URLRequest, id: String, maximumBytes: Int64? = nil, resumeFile: URL? = nil,
                  progress: @escaping Progress = { _, _ in }) async throws -> Output {
        guard let url = request.url, ["https", "http"].contains(url.scheme?.lowercased() ?? ""),
              (request.httpMethod ?? "GET") == "GET", !id.isEmpty else { throw URLError(.badURL) }
        try Task.checkCancellation()
        let token = UUID(), key = Self.key(id, request)
        let batch: Batch = id.hasPrefix("hotpack|") ? .hotpack : .ipa
        return try await withTaskCancellationHandler(operation: {
            try await withCheckedThrowingContinuation { (done: CheckedContinuation<Output, Error>) in
                if Task.isCancelled { done.resume(throwing: CancellationError()); return }
                queue.async {
                    guard !self.paused.contains(batch) else { done.resume(throwing: CancellationError()); return }
                    guard self.listeners[key] == nil else { done.resume(throwing: URLError(.resourceUnavailable)); return }
                    do {
                        try self.fm.createDirectory(at: self.root, withIntermediateDirectories: true)
                        if let saved = try self.take(key, url: url) { done.resume(returning: saved); return }
                    } catch { done.resume(throwing: error); return }
                    let entry = Listener(token, progress, done)
                    entry.batch = batch
                    entry.request = request
                    entry.ceiling = maximumBytes
                    entry.resumeFile = resumeFile
                    entry.expectedRange = Self.rangeLength(request)
                    self.listeners[key] = entry
                    self.session.getAllTasks { tasks in
                        self.queue.async {
                            guard let current = self.listeners[key], current.token == token else { return }
                            if current.cancelling {
                                if let active = tasks.first(where: { Self.taskKey($0) == key &&
                                    ($0.state == .running || $0.state == .suspended) }) as? URLSessionDownloadTask {
                                    current.task = active
                                    self.stop(active, key: key, entry: current)
                                } else {
                                    self.end(key, .failure(CancellationError()))
                                }
                                return
                            }
                            // The task can finish between getAllTasks and this block.
                            do {
                                if let saved = try self.take(key, url: url) {
                                    self.end(key, .success(saved))
                                    return
                                }
                            } catch { self.end(key, .failure(error)); return }
                            let task: URLSessionDownloadTask
                            if let active = tasks.first(where: {
                                Self.taskKey($0) == key && ($0.state == .running || $0.state == .suspended)
                            }) as? URLSessionDownloadTask {
                                task = active
                            } else if request.value(forHTTPHeaderField: "Range") == nil,
                                      let data = self.resumeData(key, url: resumeFile) ?? self.resumeData(key, url: nil) {
                                task = self.session.downloadTask(withResumeData: data)
                                if let resumeFile { try? self.fm.removeItem(at: resumeFile) }
                                try? self.fm.removeItem(at: self.file(key, "resume"))
                            } else {
                                task = self.session.downloadTask(with: request)
                            }
                            task.taskDescription = batch.rawValue + (current.expectedRange == nil ? ":full:" : ":part:") + key
                            current.task = task
                            if task.state == .suspended { task.resume() }
                        }
                    }
                }
                // Covers cancellation between the first check and enqueue.
                if Task.isCancelled { self.cancel(key, token: token) }
            }
        }, onCancel: { self.cancel(key, token: token) })
    }

    private func cancel(_ key: String, token: UUID) {
        queue.async {
            guard let entry = self.listeners[key], entry.token == token, !entry.cancelling else { return }
            entry.cancelling = true
            // A task restored by iOS may still be in the getAllTasks reply.
            // Keep this slot reserved until the lookup also cancels that task.
            guard let task = entry.task else { return }
            self.stop(task, key: key, entry: entry)
        }
    }

    private func stop(_ task: URLSessionDownloadTask, key: String, entry: Listener) {
        if entry.expectedRange != nil {
            task.cancel()
            end(key, .failure(CancellationError()))
            return
        }
        task.cancel(byProducingResumeData: { data in
            self.queue.async {
                guard self.listeners[key] === entry else { return }
                self.saveResume(data, key: key, url: entry.resumeFile)
                self.end(key, .failure(CancellationError()))
            }
        })
    }

    private func end(_ key: String, _ result: Result<Output, Error>) {
        guard let entry = listeners.removeValue(forKey: key) else { return }
        entry.done.resume(with: result)
        entry.pauseWaiters.forEach { $0.leave() }
    }

    private func take(_ key: String, url: URL) throws -> Output? {
        let receipt = file(key, "receipt"), body = file(key, "body")
        guard let data = try? Data(contentsOf: receipt),
              let saved = try? JSONDecoder().decode(Receipt.self, from: data),
              IPADownloadJournal.regularSize(body) == saved.bytes,
              let response = HTTPURLResponse(url: url, statusCode: saved.status, httpVersion: nil,
                                             headerFields: saved.headers) else { return nil }
        // Keep the durable key until the owner actually moves or removes
        // the body. A suspension between callback and consumption is harmless.
        try? fm.removeItem(at: file(key, "resume"))
        return (body, response)
    }

    func urlSession(_ session: URLSession, downloadTask task: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard let key = Self.taskKey(task) else { return }
        let listener = listeners[key]
        if let active = listener?.task, active !== task { return }
        // Foundation can report the first progress callback before publishing
        // the HTTP response. Final validation below always requires a real 206.
        let status = (task.response as? HTTPURLResponse)?.statusCode
        if let length = listener?.expectedRange ?? Self.rangeLength(task),
           (status != nil && status != 206) || totalBytesWritten > length ||
            totalBytesExpectedToWrite > length {
            task.cancel()
            if listener?.task === task {
                if listener?.batch == .hotpack, let status, status != 206 {
                    end(key, .failure(HTTPFailure(status: status)))
                } else if let status, IPAHTTP.classify(status: status, probe: false, binary: true) == .retryableTransient {
                    end(key, .failure(URLError(.badServerResponse)))
                } else {
                    end(key, .failure(IPATransferError.incorrectRange))
                }
            }
            return
        }
        guard let entry = listener, entry.task === task, !entry.cancelling else { return }
        if let ceiling = entry.ceiling, totalBytesWritten > ceiling || totalBytesExpectedToWrite > ceiling {
            task.cancel()
            end(key, .failure(URLError(.dataLengthExceedsMaximum)))
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        if now - entry.lastUpdate >= 0.2 {
            entry.lastUpdate = now
            entry.callback(totalBytesWritten, totalBytesExpectedToWrite)
        }
    }

    func urlSession(_ session: URLSession, downloadTask task: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let key = Self.taskKey(task),
              let http = task.response as? HTTPURLResponse else { return }
        if let active = listeners[key]?.task, active !== task { return }
        do {
            guard let bytes = IPADownloadJournal.regularSize(location) else { throw URLError(.cannotOpenFile) }
            let range = listeners[key]?.expectedRange ?? Self.rangeLength(task)
            if listeners[key]?.batch == .hotpack,
               http.statusCode != 206 && (range != nil || http.statusCode != 200) {
                throw HTTPFailure(status: http.statusCode)
            }
            if range != nil, IPAHTTP.classify(status: http.statusCode, probe: false, binary: true) == .retryableTransient {
                throw URLError(.badServerResponse)
            }
            if let length = range,
               http.statusCode != 206 || bytes != length { throw IPATransferError.incorrectRange }
            guard http.statusCode == 200 || http.statusCode == 206,
                  bytes <= (listeners[key]?.ceiling ?? Int64.max) else { throw URLError(.badServerResponse) }
            try fm.createDirectory(at: root, withIntermediateDirectories: true)
            let body = file(key, "body"), receipt = file(key, "receipt")
            var headers = [String: String]()
            for name in ["Content-Range","Content-Length","Content-Type","Content-Encoding","ETag","Last-Modified","Accept-Ranges"] {
                headers[name] = http.value(forHTTPHeaderField: name)
            }
            try? fm.removeItem(at: receipt)
            try? fm.removeItem(at: body)
            try fm.moveItem(at: location, to: body)
            let info = Receipt(status: http.statusCode, headers: headers, bytes: bytes)
            try JSONEncoder().encode(info).write(to: receipt, options: .atomic)
        } catch {
            if listeners[key]?.task === task { end(key, .failure(error)) }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let key = Self.taskKey(task) else { return }
        if listeners[key] == nil, Self.rangeLength(task) == nil, let error,
           let data = (error as NSError).userInfo["NSURLSessionDownloadTaskResumeData"] as? Data {
            saveResume(data, key: key, url: nil)
        }
        guard let active = listeners[key], active.task === task, !active.cancelling else { return }
        if let error {
            if active.expectedRange == nil,
               let resume = (error as NSError).userInfo["NSURLSessionDownloadTaskResumeData"] as? Data,
               !resume.isEmpty, resume.count <= 4_194_304 {
                saveResume(resume, key: key, url: active.resumeFile)
            }
            end(key, .failure(error))
            return
        }
        do {
            guard let url = task.originalRequest?.url ?? task.response?.url,
                  let value = try take(key, url: url) else { throw URLError(.badServerResponse) }
            end(key, .success(value))
        } catch { end(key, .failure(error)) }
    }
}

#if os(iOS)
final class UpdateSessionDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String,
                     completionHandler: @escaping () -> Void) {
        guard identifier == BackgroundTransfer.identifier else { completionHandler(); return }
        BackgroundTransfer.shared.reconnect(completionHandler)
    }
}
#endif
