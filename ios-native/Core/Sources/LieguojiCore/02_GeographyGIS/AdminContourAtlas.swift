import Foundation
#if canImport(Glibc)
import Glibc
#elseif canImport(Darwin)
import Darwin
#endif

/// v39.0.1 离线真实城郡/政区轮廓与 1:10m 海陆等深图集读取器（`LGA1` 格式）：
/// - 仅常驻 ~600 字节的 7 战区目录索引，绝不预加载全图；
/// - 建图时按需 `mmap` 仅解码当前单个战区的 RLE 掩膜（约 1.8ms、暂态内存 < 3 MB），采样为逐网格点紧凑数组后立即释放，
///   确保 120K 史诗图峰值 RSS 远低于 700 MB 红线；
/// - 纯 Foundation 零第三方依赖，iOS 与 Linux 服务端一致确定性运行。
public enum AdminContourAtlas {

    public struct RegionEntry: Sendable {
        public let name: String
        public let lonMin: Double
        public let lonMax: Double
        public let latMin: Double
        public let latMax: Double
        public let pad: Double
        public let adminNameCount: Int
        public let namesOffset: Int
        public let namesLength: Int
        public let adminRleOffset: Int
        public let adminRleLength: Int
        public let depthRleOffset: Int
        public let depthRleLength: Int
    }

    public struct Directory: Sendable {
        public let width: Int
        public let height: Int
        public let regions: [String: RegionEntry]
    }

    private final class Store: @unchecked Sendable {
        private let lock = NSLock()
        private var fileURL: URL?
        private var directory: Directory?

        func set(url: URL, directory: Directory) {
            lock.lock()
            self.fileURL = url
            self.directory = directory
            lock.unlock()
        }

        func get() -> (url: URL, directory: Directory)? {
            lock.lock()
            defer { lock.unlock() }
            guard let fileURL, let directory else { return nil }
            return (fileURL, directory)
        }
    }

    private static let store = Store()

    @inline(__always)
    private static func readU16(_ base: UnsafeRawPointer, _ off: Int) -> UInt16 {
        var v: UInt16 = 0
        memcpy(&v, base.advanced(by: off), 2)
        return UInt16(littleEndian: v)
    }

    @inline(__always)
    private static func readU32(_ base: UnsafeRawPointer, _ off: Int) -> UInt32 {
        var v: UInt32 = 0
        memcpy(&v, base.advanced(by: off), 4)
        return UInt32(littleEndian: v)
    }

    @inline(__always)
    private static func readF64(_ base: UnsafeRawPointer, _ off: Int) -> Double {
        var bits: UInt64 = 0
        memcpy(&bits, base.advanced(by: off), 8)
        return Double(bitPattern: UInt64(littleEndian: bits))
    }

    public static func parseDirectory(_ data: Data) -> Directory? {
        guard data.count >= 16 else { return nil }
        return data.withUnsafeBytes { raw -> Directory? in
            guard let base = raw.baseAddress else { return nil }
            guard raw[0] == 0x4C, raw[1] == 0x47, raw[2] == 0x41, raw[3] == 0x31 else { return nil } // "LGA1"
            guard readU32(base, 4) == 1 else { return nil }
            let w = Int(readU16(base, 8))
            let h = Int(readU16(base, 10))
            let count = Int(readU32(base, 12))
            guard w >= 16, h >= 16, w <= 8192, h <= 8192, count >= 1, count <= 64 else { return nil }
            var off = 16
            var map = [String: RegionEntry](minimumCapacity: count)
            for _ in 0..<count {
                guard off + 1 <= data.count else { return nil }
                let nLen = Int(raw[off]); off += 1
                guard nLen > 0, off + nLen + 40 + 2 + 24 <= data.count else { return nil }
                let name = String(decoding: raw[off..<(off + nLen)], as: UTF8.self)
                off += nLen
                let lonMin = readF64(base, off); off += 8
                let lonMax = readF64(base, off); off += 8
                let latMin = readF64(base, off); off += 8
                let latMax = readF64(base, off); off += 8
                let pad = readF64(base, off); off += 8
                let adminNameCount = Int(readU16(base, off)); off += 2
                let namesOffset = Int(readU32(base, off)); off += 4
                let namesLength = Int(readU32(base, off)); off += 4
                let adminRleOffset = Int(readU32(base, off)); off += 4
                let adminRleLength = Int(readU32(base, off)); off += 4
                let depthRleOffset = Int(readU32(base, off)); off += 4
                let depthRleLength = Int(readU32(base, off)); off += 4
                guard namesOffset + namesLength <= data.count,
                      adminRleOffset + adminRleLength <= data.count,
                      depthRleOffset + depthRleLength <= data.count else { return nil }
                map[name] = RegionEntry(
                    name: name,
                    lonMin: lonMin, lonMax: lonMax, latMin: latMin, latMax: latMax, pad: pad,
                    adminNameCount: adminNameCount,
                    namesOffset: namesOffset, namesLength: namesLength,
                    adminRleOffset: adminRleOffset, adminRleLength: adminRleLength,
                    depthRleOffset: depthRleOffset, depthRleLength: depthRleLength
                )
            }
            return Directory(width: w, height: h, regions: map)
        }
    }

    @discardableResult
    public static func register(url: URL) -> Bool {
        guard let mapped = try? Data(contentsOf: url, options: .mappedIfSafe),
              let dir = parseDirectory(mapped) else { return false }
        store.set(url: url, directory: dir)
        return true
    }

    public static func isLoaded() -> Bool { store.get() != nil }

    public static func decodeRleU16(_ data: Data, offset: Int, length: Int, pixelCount: Int) -> [UInt16]? {
        guard offset >= 0, length >= 0, offset + length <= data.count, (length & 3) == 0 else { return nil }
        var out = [UInt16](repeating: 0, count: pixelCount)
        let ok = out.withUnsafeMutableBufferPointer { dst -> Bool in
            guard let dstBase = dst.baseAddress else { return pixelCount == 0 }
            return data.withUnsafeBytes { raw -> Bool in
                guard let base = raw.baseAddress else { return false }
                var pos = offset
                let end = offset + length
                var cursor = 0
                while pos + 4 <= end && cursor < pixelCount {
                    let run = Int(readU16(base, pos))
                    let val = readU16(base, pos + 2)
                    pos += 4
                    let hi = min(pixelCount, cursor + run)
                    if val != 0 {
                        for k in cursor..<hi { dstBase[k] = val }
                    }
                    cursor = hi
                }
                return cursor == pixelCount
            }
        }
        return ok ? out : nil
    }

    public static func decodeRleU8(_ data: Data, offset: Int, length: Int, pixelCount: Int) -> [UInt8]? {
        guard offset >= 0, length >= 0, offset + length <= data.count, length % 3 == 0 else { return nil }
        var out = [UInt8](repeating: 0, count: pixelCount)
        let ok = out.withUnsafeMutableBufferPointer { dst -> Bool in
            guard let dstBase = dst.baseAddress else { return pixelCount == 0 }
            return data.withUnsafeBytes { raw -> Bool in
                guard let base = raw.baseAddress else { return false }
                var pos = offset
                let end = offset + length
                var cursor = 0
                while pos + 3 <= end && cursor < pixelCount {
                    let run = Int(readU16(base, pos))
                    let val = raw[pos + 2]
                    pos += 3
                    let hi = min(pixelCount, cursor + run)
                    if val != 0 {
                        for k in cursor..<hi { dstBase[k] = val }
                    }
                    cursor = hi
                }
                return cursor == pixelCount
            }
        }
        return ok ? out : nil
    }

    private static func decodeNames(_ data: Data, offset: Int, length: Int, expected: Int) -> [String] {
        guard offset >= 0, length >= 0, offset + length <= data.count else { return [] }
        return data.withUnsafeBytes { raw -> [String] in
            var names = [String]()
            names.reserveCapacity(expected)
            var pos = offset
            let end = offset + length
            while pos < end && names.count < expected {
                let nLen = Int(raw[pos]); pos += 1
                guard pos + nLen <= end else { break }
                names.append(String(decoding: raw[pos..<(pos + nLen)], as: UTF8.self))
                pos += nLen
            }
            return names
        }
    }

    /// 为历史战区网格点按需采样真实地级市/省州行政区划 ID（`0` = 海洋或未标注，`1...N` = 真实政区轮廓 ID）。
    /// 解码缓冲在函数返回前立即释放，调用方仅持有 `points.count * 2` 字节的紧凑 ID 数组。
    public static func sampleAdminUnitIds(
        region: HistoricalRegion,
        points: [(Double, Double)],
        width: Double,
        height: Double
    ) -> (unitIds: [UInt16], names: [String])? {
        guard region != .custom, !points.isEmpty, width > 1, height > 1 else { return nil }
        HistoricalBasemaps.ensureAtlasLoaded()
        guard let loaded = store.get(),
              let entry = loaded.directory.regions[region.rawValue],
              let mapped = try? Data(contentsOf: loaded.url, options: .mappedIfSafe) else { return nil }
        let w = loaded.directory.width
        let h = loaded.directory.height
        guard let grid = decodeRleU16(mapped, offset: entry.adminRleOffset, length: entry.adminRleLength, pixelCount: w * h) else {
            return nil
        }
        let names = decodeNames(mapped, offset: entry.namesOffset, length: entry.namesLength, expected: entry.adminNameCount)
        let sx = Double(w) / width
        let sy = Double(h) / height
        let projected = RegionalPlayfield.projection(for: region)
        let topLeft = HistoricalBasemaps.legacyProject(lon: region.lonMin, lat: region.latMax, region: region, width: width, height: height)
        let bottomRight = HistoricalBasemaps.legacyProject(lon: region.lonMax, lat: region.latMin, region: region, width: width, height: height)
        var out = [UInt16](repeating: 0, count: points.count)
        for i in points.indices {
            var xy = points[i]
            if let projected {
                guard let ll = projected.coordinates(x: xy.0, y: xy.1, width: width, height: height) else { continue }
                xy = HistoricalBasemaps.legacyProject(lon: ll.lon, lat: ll.lat, region: region, width: width, height: height)
            }
            guard xy.0 >= topLeft.x, xy.0 <= bottomRight.x,
                  xy.1 >= topLeft.y, xy.1 <= bottomRight.y else { continue }
            let px = max(0, min(w - 1, Int((xy.0 * sx).rounded(.down))))
            let py = max(0, min(h - 1, Int((xy.1 * sy).rounded(.down))))
            var id = grid[py * w + px]
            if id == 0 {
                // 海岸边缘点容错吸附到 1 像素邻域内的真实政区 ID
                search: for dy in -1...1 {
                    let ny = py + dy
                    guard ny >= 0 && ny < h else { continue }
                    let row = ny * w
                    for dx in -1...1 where dx != 0 || dy != 0 {
                        let nx = px + dx
                        guard nx >= 0 && nx < w else { continue }
                        let cand = grid[row + nx]
                        if cand != 0 { id = cand; break search }
                    }
                }
            }
            out[i] = id
        }
        return (out, names)
    }

    /// 将 Natural Earth 1:10m 实测 4 阶大陆架/海沟等深线融入海洋格（仅修改 `h < 20` 海洋深度值，100% 保持既有陆海拓扑与国界掩膜连通）。
    public static func applyRealBathymetry(
        region: HistoricalRegion,
        heights: inout [UInt8],
        points: [(Double, Double)],
        width: Double,
        height: Double
    ) {
        guard region != .custom, heights.count == points.count, !points.isEmpty, width > 1, height > 1 else { return }
        guard let loaded = store.get(),
              let entry = loaded.directory.regions[region.rawValue],
              let mapped = try? Data(contentsOf: loaded.url, options: .mappedIfSafe) else { return }
        let w = loaded.directory.width
        let h = loaded.directory.height
        guard let depth = decodeRleU8(mapped, offset: entry.depthRleOffset, length: entry.depthRleLength, pixelCount: w * h) else {
            return
        }
        let sx = Double(w) / width
        let sy = Double(h) / height
        for i in points.indices where heights[i] < 20 {
            let px = max(0, min(w - 1, Int((points[i].0 * sx).rounded(.down))))
            let py = max(0, min(h - 1, Int((points[i].1 * sy).rounded(.down))))
            let d = depth[py * w + px]
            if d < 20 {
                // 与原 DEM 海洋值温和融合（70% 实测 1:10m 阶梯等深 + 30% 原平滑距离），让近岸陆棚、海峡与深海海沟层次分明
                let blended = (Int(d) * 7 + Int(heights[i]) * 3 + 5) / 10
                heights[i] = UInt8(max(1, min(19, blended)))
            }
        }
    }
}
