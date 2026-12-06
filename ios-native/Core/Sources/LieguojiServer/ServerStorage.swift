import Foundation
#if canImport(Dispatch)
import Dispatch
#endif
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import LieguojiCore
#if os(Windows)
import WinSDK
#elseif canImport(Glibc)
import Glibc
#else
import Darwin
#endif

/// v20 无锁双缓冲快照仓库（SnapshotVault）：
/// 1. 推演写线程完成每步后原子翻转双缓冲槽位发布最新 `LGB3` 帧并递增 `simRevision`；
/// 2. 只读详情页/状态查询先经独立轻锁命中同 `simRevision` 缓存（< 0.02ms，完全不争抢 `engineLock`），
///    任意写指令提交后立即失效缓存，既保强一致又令连点面板/查国情 0ms 瞬出不卡推演！
final class SnapshotVault: @unchecked Sendable {
    struct PublishedFrame {
        let revision: UInt64
        let day: Int
        let rawData: Data
        let compressed: Data
    }

    private let lock = NSLock()
    private var slots: [PublishedFrame?] = [nil, nil]
    private var activeSlot: Int = 0
    private var simRevision: UInt64 = 1
    private var queryCache: [String: EngineService.Reply] = [:]
    private let maxCachedQueries = 256

    static let cacheableCalls: Set<String> = [
        "state", "province", "nationInfo", "diplomacyInfo", "tradeInfo",
        "financeInfo", "regionInfo", "chronicle", "generals", "familyTree",
        "worldSettings", "worldRules", "nationHistory", "nationReigns",
        "nationBreakdown", "provinceBreakdown", "warCompare", "grandInfo",
        "statistics", "regime", "posts", "allianceList", "districtList",
        "familyList", "placeNames", "mapLabels", "throneCandidates",
        "nationProvinces", "nuclearInfo", "eraMilitaryInfo", "doctrineInfo"
    ]

    func currentRevision() -> UInt64 {
        lock.lock()
        let rev = simRevision
        lock.unlock()
        return rev
    }

    func publishTick(rawData: Data, compressed: Data, day: Int) {
        lock.lock()
        simRevision &+= 1
        let nextSlot = 1 - activeSlot
        slots[nextSlot] = PublishedFrame(revision: simRevision, day: day, rawData: rawData, compressed: compressed)
        activeSlot = nextSlot
        queryCache.removeAll(keepingCapacity: true)
        lock.unlock()
    }

    func latestFrame() -> PublishedFrame? {
        lock.lock()
        let frame = slots[activeSlot]
        lock.unlock()
        return frame
    }

    func invalidate() {
        lock.lock()
        simRevision &+= 1
        slots[0] = nil
        slots[1] = nil
        queryCache.removeAll(keepingCapacity: true)
        lock.unlock()
    }

    static func cacheKey(call: String, args: [String: Any]) -> String? {
        guard cacheableCalls.contains(call) else { return nil }
        if args.isEmpty { return call }
        var parts = [String]()
        parts.reserveCapacity(args.count)
        for k in args.keys.sorted() {
            let v = args[k]
            if let s = v as? String { parts.append("\(k)=\(s)") }
            else if let n = v as? NSNumber { parts.append("\(k)=\(n)") }
            else if let b = v as? Bool { parts.append("\(k)=\(b ? 1 : 0)") }
            else if v is NSNull { parts.append("\(k)=null") }
            else { return nil }
        }
        return "\(call)|\(parts.joined(separator: "&"))"
    }

    func lookup(key: String) -> (revision: UInt64, reply: EngineService.Reply?) {
        lock.lock()
        let rev = simRevision
        let hit = queryCache[key]
        lock.unlock()
        return (rev, hit)
    }

    func store(key: String, reply: EngineService.Reply, expectedRevision: UInt64) {
        guard reply.ok else { return }
        lock.lock()
        if simRevision == expectedRevision {
            if queryCache.count >= maxCachedQueries { queryCache.removeAll(keepingCapacity: true) }
            queryCache[key] = reply
        }
        lock.unlock()
    }
}

/// v13.0.0 静态几何内容寻址缓存（RAM LRU 4 份 + SSD `/data/saves/statics-cache/<hash>.lgst` 24 份）：
/// 玩家重连或重启同地图剧本时，`hasStatics` 0 锁秒命中，客户端仅上传 ~1.8 MB 运行态，彻底免除 65 MB 重传！
final class StaticsCache: @unchecked Sendable {
    private let lock = NSLock()
    private let dirURL: URL
    private var ram: [String: Data] = [:]
    private var ramOrder: [String] = []
    /// v14.0.0：已解码 (TravelGraph, JS, labelGrid) RAM LRU，热开局直接跳过全部静态解析（1,998 ms → < 250 ms）！
    private var decodedRam: [String: NativeEngine.DecodedStatics] = [:]
    private var decodedOrder: [String] = []
    private let maxRam = 4
    private let maxDisk = 24

    init(baseDir: URL) {
        self.dirURL = baseDir.appendingPathComponent("statics-cache", isDirectory: true)
    }

    private func cleanHash(_ raw: String) -> String {
        let filtered = raw.lowercased().unicodeScalars.filter {
            ($0.value >= 48 && $0.value <= 57) || ($0.value >= 97 && $0.value <= 102)
        }
        return String(String(String.UnicodeScalarView(filtered)).prefix(64))
    }

    private func fileURL(for clean: String) -> URL {
        dirURL.appendingPathComponent("\(clean).lgst")
    }

    func has(hash raw: String) -> Bool {
        let key = cleanHash(raw)
        guard key.count >= 16 else { return false }
        lock.lock()
        if decodedRam[key] != nil || ram[key] != nil { lock.unlock(); return true }
        lock.unlock()
        return FileManager.default.fileExists(atPath: fileURL(for: key).path)
    }

    func getDecoded(hash raw: String) -> NativeEngine.DecodedStatics? {
        let key = cleanHash(raw)
        guard key.count >= 16 else { return nil }
        lock.lock()
        defer { lock.unlock() }
        guard let hit = decodedRam[key] else { return nil }
        if let idx = decodedOrder.firstIndex(of: key) { decodedOrder.remove(at: idx) }
        decodedOrder.append(key)
        return hit
    }

    func putDecoded(hash raw: String, decoded: NativeEngine.DecodedStatics) {
        let key = cleanHash(raw)
        guard key.count >= 16 else { return }
        lock.lock()
        decodedRam[key] = decoded
        if let idx = decodedOrder.firstIndex(of: key) { decodedOrder.remove(at: idx) }
        decodedOrder.append(key)
        while decodedOrder.count > maxRam {
            let evict = decodedOrder.removeFirst()
            decodedRam.removeValue(forKey: evict)
        }
        lock.unlock()
    }

    func get(hash raw: String) -> Data? {
        let key = cleanHash(raw)
        guard key.count >= 16 else { return nil }
        lock.lock()
        if let hit = ram[key] {
            if let idx = ramOrder.firstIndex(of: key) { ramOrder.remove(at: idx) }
            ramOrder.append(key)
            lock.unlock()
            return hit
        }
        lock.unlock()
        guard let disk = try? Data(contentsOf: fileURL(for: key)), !disk.isEmpty else { return nil }
        lock.lock()
        ram[key] = disk
        if let idx = ramOrder.firstIndex(of: key) { ramOrder.remove(at: idx) }
        ramOrder.append(key)
        while ramOrder.count > maxRam {
            let evict = ramOrder.removeFirst()
            ram.removeValue(forKey: evict)
        }
        lock.unlock()
        return disk
    }

    func put(hash raw: String, data: Data) {
        let key = cleanHash(raw)
        guard key.count >= 16, !data.isEmpty else { return }
        lock.lock()
        ram[key] = data
        if let idx = ramOrder.firstIndex(of: key) { ramOrder.remove(at: idx) }
        ramOrder.append(key)
        while ramOrder.count > maxRam {
            let evict = ramOrder.removeFirst()
            ram.removeValue(forKey: evict)
        }
        lock.unlock()
        let url = fileURL(for: key)
        let dir = dirURL
        let cap = maxDisk
        diskSaveQueue.async {
            let fm = FileManager.default
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            try? data.write(to: url, options: .atomic)
            guard let items = try? fm.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.contentModificationDateKey],
                options: [.skipsHiddenFiles]
            ) else { return }
            let lgst = items.filter { $0.pathExtension == "lgst" }
            guard lgst.count > cap else { return }
            let sorted = lgst.sorted { a, b in
                let da = (try? a.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let db = (try? b.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return da > db
            }
            for old in sorted.dropFirst(cap) { try? fm.removeItem(at: old) }
        }
    }
}
