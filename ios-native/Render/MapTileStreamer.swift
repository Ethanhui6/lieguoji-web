import Foundation
import MetalKit
import ImageIO
import UIKit
import LieguojiCore

/// Satellite relief for matching LGTR projections. Retain the archive index in memory
/// and decode only the latest visible tiles on a single background worker.
final class MapTileStreamer: @unchecked Sendable {
    static let shared = MapTileStreamer()

    private struct TileRecord {
        let z: Int
        let x: Int
        let y: Int
        let offset: UInt64
        let length: UInt32
        let url: URL
    }

    private struct TileArchive {
        let region: String
        let version: UInt32
        var maxZoom: Int
        let tileSize: Int
        var records: [UInt64: TileRecord] // key: (z << 32) | (x << 16) | y
    }

    struct VisibleTile {
        let texture: MTLTexture
        let x: Float
        let y: Float
        let w: Float
        let h: Float
        let uvRect: SIMD4<Float>
    }

    private let lock = NSLock()
    private let decodeQueue = DispatchQueue(label: "lieguoji.tile.streamer", qos: .userInitiated)
    private var archives: [String: TileArchive] = [:]
    private var regionIds: [String: UInt64] = [:]
    private var textures: [UInt64: MTLTexture] = [:]
    private var lruStamps: [UInt64: UInt64] = [:]
    private var lruClock: UInt64 = 0
    private var demand = ReliefTileDemand()
    private var requiredKeys = Set<UInt64>()
    private var activeRegion: String?
    private var textureDevice: MTLDevice?
    private var readyHandler: (@Sendable () -> Void)?
    private var redrawScheduled: UInt64?
    private static let tileMask: UInt64 = (1 << 40) - 1
    private let maxCachedTextures: Int = {
        let memGB = ProcessInfo.processInfo.physicalMemory / (1024 * 1024 * 1024)
        if memGB <= 4 { return 20 }
        if memGB <= 6 { return 32 }
        return 48
    }()
    private var totalArchiveBytes: Int64 = 0
    private var totalTileCount: Int = 0
    var onTileReady: (@Sendable () -> Void)? {
        get { lock.lock(); defer { lock.unlock() }; return readyHandler }
        set {
            lock.lock()
            cancelLocked()
            readyHandler = newValue
            lock.unlock()
        }
    }

    private init() {
        NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: nil) { [weak self] _ in
            self?.clearGPUCache()
        }
        NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: nil) { [weak self] _ in
            self?.evictHalfCache()
        }
    }

    func evictHalfCache() {
        lock.lock()
        cancelLocked()
        let dropCount = textures.count / 2
        if dropCount > 0 {
            let victims = lruStamps.sorted { $0.value < $1.value }.prefix(dropCount).map(\.key)
            for k in victims {
                textures.removeValue(forKey: k)
                lruStamps.removeValue(forKey: k)
            }
        }
        lock.unlock()
    }

    @inline(__always)
    private static func tileKey(z: Int, x: Int, y: Int) -> UInt64 {
        (UInt64(z & 0xFF) << 32) | (UInt64(x & 0xFFFF) << 16) | UInt64(y & 0xFFFF)
    }

    private func cancelLocked() {
        guard activeRegion != nil else { return }
        activeRegion = nil
        demand.invalidate()
        requiredKeys.removeAll(keepingCapacity: true)
        redrawScheduled = nil
    }

    func cancelVisibleRequests() {
        lock.lock()
        cancelLocked()
        lock.unlock()
    }

    private func clearLocked() {
        cancelLocked()
        textures.removeAll()
        lruStamps.removeAll()
        lruClock = 0
        textureDevice = nil
    }

    /// 扫描并挂载 `HotPackManager.rootURL/ReliefTiles/` 下全部 `.lgtr` 真实卫星地貌瓦片包（只读头部索引，耗时 < 2ms）。
    /// - `excludedRegions`：无条件屏蔽的地理分区。
    /// - `excludedV1Regions`：仅屏蔽缺少内嵌经纬度头部的旧版 `LGTR v1` 瓦片（如 `v38.5.0` 扩界前烘焙的 `china` / `east_asia_japan`）；
    ///   重烘为携带经纬度画幅的 `LGTR v2` 并通过 `HistoricalRegion` 边界校验后自动放行，杜绝重影漂移。
    func mountDirectory(
        _ dirURL: URL,
        excludedRegions: Set<String> = [],
        excludedV1Regions: Set<String> = []
    ) {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: dirURL, includingPropertiesForKeys: [.fileSizeKey], options: [.skipsHiddenFiles]) else {
            return
        }
        var parsed: [String: TileArchive] = [:]
        var bytesSum: Int64 = 0
        var tilesSum = 0
        for url in files where url.pathExtension.lowercased() == "lgtr" {
            if let arch = Self.parseHeader(url: url) {
                if excludedRegions.contains(arch.region) { continue }
                if arch.version == 1 && excludedV1Regions.contains(arch.region) { continue }
                if var existing = parsed[arch.region] {
                    if arch.version > existing.version {
                        // 高版本带边界校验的 v2 瓦片直接取代同区旧 v1，避免混拼错位
                        tilesSum -= existing.records.count
                        parsed[arch.region] = arch
                        tilesSum += arch.records.count
                    } else if arch.version == existing.version {
                        existing.maxZoom = max(existing.maxZoom, arch.maxZoom)
                        for (k, v) in arch.records { existing.records[k] = v }
                        parsed[arch.region] = existing
                        tilesSum += arch.records.count
                    } else {
                        continue
                    }
                } else {
                    parsed[arch.region] = arch
                    tilesSum += arch.records.count
                }
                if let sz = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize {
                    bytesSum += Int64(sz)
                }
            }
        }
        var nextIds: [String: UInt64] = [:]
        for (idx, reg) in parsed.keys.sorted().enumerated() {
            nextIds[reg] = UInt64(idx + 1) & 0xFF_FFFF
        }
        lock.lock()
        archives = parsed
        regionIds = nextIds
        totalArchiveBytes = bytesSum
        totalTileCount = tilesSum
        clearLocked()
        lock.unlock()
    }

    var mountedSummary: (regions: Int, tiles: Int, bytes: Int64) {
        lock.lock()
        defer { lock.unlock() }
        return (archives.count, totalTileCount, totalArchiveBytes)
    }

    func hasTiles(for region: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return archives[region] != nil
    }

    func unmountAll() {
        lock.lock()
        archives.removeAll()
        regionIds.removeAll()
        totalArchiveBytes = 0
        totalTileCount = 0
        clearLocked()
        lock.unlock()
    }

    func clearGPUCache() {
        lock.lock()
        clearLocked()
        lock.unlock()
    }

    /// A partially covered viewport keeps the built-in relief until the root or all
    /// requested cells are ready. Once there is coverage, swap each child independently.
    func visibleTiles(
        region: String,
        device: MTLDevice,
        camera: MapCamera,
        viewport: CGSize,
        mapWidth: Float,
        mapHeight: Float
    ) -> [VisibleTile] {
        guard !region.isEmpty, viewport.width.isFinite, viewport.height.isFinite,
              viewport.width > 1, viewport.height > 1, camera.scale.isFinite, camera.scale > 1e-4 else {
            cancelVisibleRequests()
            return []
        }
        let ext = camera.halfExtents(width: Double(viewport.width), height: Double(viewport.height))
        lock.lock()
        guard let archive = archives[region], let regId = regionIds[region],
              let window = ReliefTileWindow(mapWidth: Double(mapWidth), mapHeight: Double(mapHeight),
                                            centerX: camera.centerX, centerY: camera.centerY,
                                            halfWidth: ext.x, halfHeight: ext.y, scale: camera.scale,
                                            tileSize: archive.tileSize, maxZoom: archive.maxZoom) else {
            cancelLocked()
            lock.unlock()
            return []
        }
        if let old = textureDevice, ObjectIdentifier(old) != ObjectIdentifier(device) { clearLocked() }
        if activeRegion != region { cancelLocked() }
        activeRegion = region
        textureDevice = device

        let prefix = regId << 40
        let hasRoot = archive.records[0] != nil
        // Reserve a slot for the overview on very wide screens. Avoid decoding tiles
        // that would evict another visible tile in a permanent redraw loop.
        let overflow = window.cells.count > maxCachedTextures
        let budget = overflow && hasRoot ? maxCachedTextures - 1 : maxCachedTextures
        var out = [VisibleTile]()
        out.reserveCapacity(window.cells.count)
        var missing = [UInt64]()
        var covered = true
        var needsRoot = overflow && hasRoot
        requiredKeys.removeAll(keepingCapacity: true)

        for cell in window.cells {
            var target = cell
            while archive.records[target.key] == nil, let parent = target.parent { target = parent }
            var key = prefix | target.key
            if requiredKeys.count < budget || requiredKeys.contains(key) {
                if archive.records[target.key] != nil, requiredKeys.insert(key).inserted, textures[key] == nil {
                    missing.append(key)
                }
            } else if hasRoot {
                target = .root
                key = prefix
            }
            var source = target
            while textures[key] == nil, let parent = source.parent {
                source = parent
                key = prefix | source.key
            }
            guard let texture = textures[key] else {
                covered = false
                needsRoot = hasRoot
                continue
            }
            lruClock &+= 1
            lruStamps[key] = lruClock
            out.append(VisibleTile(texture: texture,
                                   x: Float(Double(cell.x) * window.width), y: Float(Double(cell.y) * window.height),
                                   w: Float(window.width), h: Float(window.height), uvRect: cell.uvRect(in: source)))
        }
        if overflow && hasRoot { requiredKeys.insert(prefix) }
        if needsRoot, textures[prefix] == nil, !missing.contains(prefix) {
            missing.insert(prefix, at: 0)
        }
        let start = demand.replace(with: missing)
        lock.unlock()
        if start { decodeQueue.async { [weak self] in self?.drain() } }
        return covered ? out : []
    }

    private struct Job {
        let ticket: ReliefTileDemand.Ticket
        let record: TileRecord
        let device: MTLDevice
    }

    private func nextJob() -> Job? {
        lock.lock()
        defer { lock.unlock() }
        while let ticket = demand.next() {
            if let region = activeRegion, let device = textureDevice,
               let record = archives[region]?.records[ticket.key & Self.tileMask] {
                return Job(ticket: ticket, record: record, device: device)
            }
            _ = demand.finish(ticket)
        }
        return nil
    }

    // Keep handles and the Metal loader confined to the decoder. A pack can be replaced
    // at the same URL, so even the open handle is scoped to the mount generation.
    private func drain() {
        var generation: UInt64?
        var loader: MTKTextureLoader?
        var file: (url: URL, handle: FileHandle)?
        var changed: UInt64?
        defer { try? file?.handle.close() }
        while let job = nextJob() {
            let ticket = job.ticket, record = job.record
            if generation != ticket.generation {
                try? file?.handle.close()
                file = nil
                generation = ticket.generation
                loader = MTKTextureLoader(device: job.device)
            }
            let texture: MTLTexture? = autoreleasepool {
                guard record.length > 0, record.length <= 16 * 1024 * 1024, let loader else { return nil }
                if file?.url != record.url {
                    try? file?.handle.close()
                    file = nil
                    guard let opened = try? FileHandle(forReadingFrom: record.url) else { return nil }
                    file = (record.url, opened)
                }
                guard let handle = file?.handle else { return nil }
                do {
                    try handle.seek(toOffset: record.offset)
                    guard let data = try handle.read(upToCount: Int(record.length)),
                          data.count == Int(record.length) else { return nil }
                    lock.lock()
                    let needed = demand.needs(ticket)
                    lock.unlock()
                    guard needed else { return nil }
                    return try loader.newTexture(data: data, options: [.SRGB: false, .generateMipmaps: false])
                } catch {
                    return nil
                }
            }
            guard finish(ticket, texture: texture) else { continue }
            if record.z == 0 { redraw(generation: ticket.generation) }
            else { changed = ticket.generation }
        }
        if let changed { redraw(generation: changed) }
    }

    private func finish(_ ticket: ReliefTileDemand.Ticket, texture: MTLTexture?) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard demand.finish(ticket), let texture else { return false }
        textures[ticket.key] = texture
        lruClock &+= 1
        lruStamps[ticket.key] = lruClock
        if textures.count > maxCachedTextures {
            var victim: UInt64?
            for (key, stamp) in lruStamps where !requiredKeys.contains(key) {
                if let previous = victim, let prior = lruStamps[previous], prior <= stamp { continue }
                victim = key
            }
            if let victim {
                lruStamps.removeValue(forKey: victim)
                textures.removeValue(forKey: victim)
            }
        }
        return true
    }

    /// Notify once for newly available base coverage and once for the final fine tiles.
    /// Merge both if the main thread hasn't consumed the first notification yet.
    private func redraw(generation: UInt64) {
        lock.lock()
        guard demand.generation == generation, redrawScheduled == nil else { lock.unlock(); return }
        redrawScheduled = generation
        lock.unlock()
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.lock.lock()
            guard self.redrawScheduled == generation else { self.lock.unlock(); return }
            self.redrawScheduled = nil
            let handler = self.readyHandler
            self.lock.unlock()
            handler?()
        }
    }

    @inline(__always)
    private static func readDoubleLE(_ bytes: [UInt8], at offset: Int) -> Double {
        var bits: UInt64 = 0
        for k in 0..<8 { bits |= UInt64(bytes[offset + k]) << UInt64(k * 8) }
        return Double(bitPattern: bits)
    }

    /// 解析 `.lgtr` 索引瓦片包头部：
    /// - v1：`"LGTR"` + version(u32=1) + maxZoom(u16) + tileSize(u16) + regionLen(u8) + regionUTF8 + count(u32) + records
    /// - v2：`"LGTR"` + version(u32=2) + maxZoom(u16) + tileSize(u16) + lonMin/lonMax/latMin/latMax/pad(5×f64) + regionLen(u8) + regionUTF8 + count(u32) + records
    ///   v2 会与 `HistoricalRegion` 当前权威画幅严格核对（经纬度误差 ≤ 0.05°、边距 ≤ 0.005），不符即拒载，杜绝底图重影。
    private static func parseHeader(url: URL) -> TileArchive? {
        guard let fh = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? fh.close() }
        guard let head = try? fh.read(upToCount: 112), head.count >= 18 else { return nil }
        let hb = [UInt8](head)
        guard hb[0] == 0x4C, hb[1] == 0x47, hb[2] == 0x54, hb[3] == 0x52 else { return nil } // "LGTR"
        let version = UInt32(hb[4]) | (UInt32(hb[5]) << 8) | (UInt32(hb[6]) << 16) | (UInt32(hb[7]) << 24)
        guard version == 1 || version == 2 else { return nil }
        let maxZoom = max(0, min(10, Int(UInt16(hb[8]) | (UInt16(hb[9]) << 8))))
        let tileSize = max(64, min(4096, Int(UInt16(hb[10]) | (UInt16(hb[11]) << 8))))
        let regionLenOffset: Int
        let embeddedBounds: (lonMin: Double, lonMax: Double, latMin: Double, latMax: Double, pad: Double)?
        if version == 2 {
            guard hb.count >= 58 else { return nil }
            embeddedBounds = (
                lonMin: readDoubleLE(hb, at: 12),
                lonMax: readDoubleLE(hb, at: 20),
                latMin: readDoubleLE(hb, at: 28),
                latMax: readDoubleLE(hb, at: 36),
                pad: readDoubleLE(hb, at: 44)
            )
            regionLenOffset = 52
        } else {
            embeddedBounds = nil
            regionLenOffset = 12
        }
        let rLen = Int(hb[regionLenOffset])
        let regionStart = regionLenOffset + 1
        guard rLen > 0, rLen <= 40, regionStart + rLen + 4 <= hb.count else { return nil }
        let region = String(decoding: hb[regionStart..<(regionStart + rLen)], as: UTF8.self)
        if let b = embeddedBounds, let reg = HistoricalRegion(rawValue: region), reg != .custom {
            guard b.lonMin.isFinite, b.lonMax.isFinite, b.latMin.isFinite, b.latMax.isFinite, b.pad.isFinite,
                  abs(b.lonMin - reg.lonMin) <= 0.05,
                  abs(b.lonMax - reg.lonMax) <= 0.05,
                  abs(b.latMin - reg.latMin) <= 0.05,
                  abs(b.latMax - reg.latMax) <= 0.05,
                  abs(b.pad - reg.pad) <= 0.005 else {
                return nil
            }
        }
        let cntOff = regionStart + rLen
        let count = Int(UInt32(hb[cntOff]) | (UInt32(hb[cntOff + 1]) << 8) | (UInt32(hb[cntOff + 2]) << 16) | (UInt32(hb[cntOff + 3]) << 24))
        guard count > 0, count <= 100_000 else { return nil }
        let tableOffset = UInt64(cntOff + 4)
        let entrySize = 17 // 1 + 2 + 2 + 8 + 4
        do {
            try fh.seek(toOffset: tableOffset)
            guard let tableData = try fh.read(upToCount: count * entrySize), tableData.count == count * entrySize else { return nil }
            let tb = [UInt8](tableData)
            var records = [UInt64: TileRecord]()
            records.reserveCapacity(count)
            for i in 0..<count {
                let p = i * entrySize
                let z = Int(tb[p])
                let x = Int(UInt16(tb[p + 1]) | (UInt16(tb[p + 2]) << 8))
                let y = Int(UInt16(tb[p + 3]) | (UInt16(tb[p + 4]) << 8))
                var off: UInt64 = 0
                for k in 0..<8 { off |= UInt64(tb[p + 5 + k]) << UInt64(k * 8) }
                let len = UInt32(tb[p + 13]) | (UInt32(tb[p + 14]) << 8) | (UInt32(tb[p + 15]) << 16) | (UInt32(tb[p + 16]) << 24)
                records[tileKey(z: z, x: x, y: y)] = TileRecord(z: z, x: x, y: y, offset: off, length: len, url: url)
            }
            return TileArchive(region: region, version: version, maxZoom: maxZoom, tileSize: tileSize, records: records)
        } catch {
            return nil
        }
    }
}
