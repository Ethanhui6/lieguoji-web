// swiftc App/IPADownloadJournal.swift Tests/IPADownloadJournalProbe.swift -o /tmp/ipa-journal && /tmp/ipa-journal
import Foundation
#if canImport(CryptoKit)
import CryptoKit
#endif

@main enum IPADownloadJournalProbe {
    static func digest(_ data: Data) -> String {
        #if canImport(CryptoKit)
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        #else
        // A deterministic test double for Windows Foundation. App code always uses CryptoKit.
        return String(repeating: String(format: "%02x", data.reduce(UInt8(0), &+)), count: 32)
        #endif
    }

    static func rejects(_ body: () throws -> Void) {
        do { try body(); fatalError("Expected a refusal") } catch {}
    }

    static func main() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let part = root.appendingPathComponent("lieguoji-39.4.5-b344.ipa.part")
        let first = Data([80, 75, 3, 4]) + Data(repeating: 0x42, count: Int(IPAIdentity.pieceSize) - 4)
        let tail = Data([0x07, 0x08, 0x09])
        let target = IPAIdentity(channel: "test", version: "39.4.5", build: 344,
                                 total: Int64(first.count + tail.count), sha256: digest(first + tail))
        // A pinned origin serving the previous build must never seed a new journal.
        let old: Int64 = 53_009_429, release: Int64 = 59_508_666
        func choose(_ lengths: [Int64], _ mb: Double? = 56.75, saved: Int64? = nil, exact: Int64? = nil) throws -> Int64 {
            try IPAIdentity.transferTotal(exact: exact, saved: saved, publishedMiB: mb, sha256: target.sha256, observed: lengths)
        }
        let selected = try choose([old, release])
        let resumedSize = try choose([old, release], saved: release)
        let exact = try choose([release, old], exact: old)
        let noEstimate = try choose([old, release], nil)
        let noEstimateOnResume = try choose([old, release], 0, saved: release)
        precondition(selected == release && resumedSize == release && exact == old)
        precondition(noEstimate == old && noEstimateOnResume == release)
        for pair: (Double, Int64) in [(56.75, 59_501_446), (56.75, 59_511_930), (56.8, 59_508_666), (57, 59_508_666)] {
            let length = try choose([old, pair.1], pair.0)
            precondition(length == pair.1)
        }
        rejects { _ = try choose([old]) }
        rejects { _ = try choose([old, release], saved: old) }
        rejects { _ = try choose([]) }
        print("IPA legacy size PASS: stale source first/only, stale journal, resume, exact size, no estimate and rounded MiB")
        let hashes = [digest(first), digest(tail)]
        let p0 = target.piece(0)!, p1 = target.piece(1)!
        precondition(p1.length == 3 && target.piece(2) == nil && target.piece(-1) == nil)
        func valid(_ code: Int = 206, header: String = "bytes 2097152-2097154/2097155",
                   mime: String? = nil, encoding: String? = nil, length: Int64 = 3) -> Bool {
            IPARangeResponse.validate(status: code, header: header, type: mime, encoding: encoding,
                                      piece: p1, total: target.total, length: length)
        }
        precondition(valid() && !valid(200) && !valid(416) && !valid(header: "bytes 2097151-2097153/2097155"))
        precondition(!valid(header: "bytes 2097152-2097154/2097156") && !valid(mime: "text/html") && !valid(encoding: "gzip"))
        precondition(!valid(length: 2) && !IPARangeResponse.validBody(Data([1, 2]), for: p1))
        var journal = try IPADownloadJournal.create(part, target: target, source: "A", strongETag: nil, single: false)
        precondition(journal.index.completed == 0 && journal.missing == [p0, p1])
        rejects { try journal.commit(Data([7, 9, 9]), piece: p1, trusted: hashes, digest: digest) }
        try journal.commit(tail, piece: p1, trusted: hashes, digest: digest)
        try journal.commit(tail, piece: p1, trusted: hashes, digest: digest)
        precondition(journal.index.completed == 3 && journal.missing == [p0])
        try journal.markPaused()
        rejects { _ = try IPADownloadJournal.create(part, target: target, source: "B", strongETag: nil, single: false) }

        // Simulate an exit after writing bytes but before committing a new index.
        let handle = try FileHandle(forWritingTo: part)
        try handle.write(contentsOf: first)
        try handle.synchronize()
        try handle.close()
        var resumed = try IPADownloadJournal.load(part)
        try resumed.reconcile(target: target, trusted: hashes, digest: digest)
        precondition(resumed.index.paused && resumed.index.completed == 3 && resumed.missing == [p0])
        let changed = IPAIdentity(channel: "test", version: target.version, build: target.build,
                                  total: target.total, sha256: String(repeating: "f", count: 64))
        rejects { try resumed.reconcile(target: changed, trusted: nil, digest: digest) }
        try resumed.commit(first, piece: p0, trusted: hashes, digest: digest)
        let complete = try Data(contentsOf: part)
        precondition(complete == first + tail && resumed.index.completed == target.total && !resumed.index.paused)
        let damage = try FileHandle(forWritingTo: part)
        try damage.seek(toOffset: UInt64(first.count))
        try damage.write(contentsOf: Data([0x01]))
        try damage.close()
        var repaired = try IPADownloadJournal.load(part)
        try repaired.reconcile(target: target, trusted: nil, digest: digest)
        precondition(repaired.missing == [p1] && repaired.index.completed == p0.length)
        try repaired.commit(tail, piece: p1, trusted: hashes, digest: digest)
        let restored = try Data(contentsOf: part)
        precondition(restored == complete)
        let truncate = try FileHandle(forWritingTo: part)
        try truncate.truncate(atOffset: 1)
        try truncate.close()
        rejects { _ = try IPADownloadJournal.load(part) }
        try Data("broken metadata".utf8).write(to: part.appendingPathExtension("json"))
        rejects { _ = try IPADownloadJournal.load(part) }
        print("IPA resume PASS: 200/206/416, shifted/short/HTML/encoded responses, short tail, atomic checkpoint, pause, identity, tamper, repair")
    }
}
