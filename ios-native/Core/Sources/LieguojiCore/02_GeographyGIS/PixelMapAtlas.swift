import Foundation
#if canImport(Glibc)
import Glibc
#elseif canImport(Darwin)
import Darwin
#endif

/// v38.5.1（Phase 2）像素级混合舆图底图数据结构（`PixelMapAtlas`）：
/// 吸收原作《架空世界模拟器》v2「地图改以像素为准」的核心理念，摆脱固定 20K Voronoi 碎格限制：
/// 1. 紧凑连续内存 SoA 像素网格（每像素仅 5 字节：`UInt16 provinceId` + `UInt8 elevation` + `UInt8 riverFlow` + `UInt8 biome`），
///    `2048×1024` 仅占 `~10.5 MB`、`1600×900` 仅占 `~7.2 MB`、`4096×2048` 仅占 `~42 MB`；
/// 2. 64×64 瓦片级脏位图（`dirtyTiles`），易主、涂刷或修海岸时 O(1) 标记并仅重绘变动瓦片；
/// 3. 内置 `WorldMap` 精确扫描线光栅化（小岛与窄海峡零断裂）、自定义画布宽高比（16:9 / 21:9 / 4:3 等）；
/// 4. 内置 FMS v2 级像素编辑原语：高度笔刷（抬升/降低/平滑/夷平）、行省笔刷、无主陆地一键「划为行省」、
///    「删省并入邻省」、连通块/孤岛识别，以及 **50 步瓦片差量无损撤销/重做栈**（`PixelMapHistory`）；
/// 5. 紧凑二进制序列化 `LGPX` v1（联动 `WireCodec` LZ4 跨平台压缩）。
public struct PixelMapAtlas: Sendable {
    public static let seaProvince: UInt16 = 0xFFFF
    public static let unownedLandProvince: UInt16 = 0xFFFE
    public static let seaLevel: UInt8 = 20
    public static let defaultTileSize: Int = 64
    public static let binaryMagic: [UInt8] = [0x4C, 0x47, 0x50, 0x58] // "LGPX"

    public enum AspectPreset: String, Codable, CaseIterable, Sendable {
        case standard16x9 = "16:9"
        case ultrawide21x9 = "21:9"
        case classic4x3 = "4:3"
        case world2x1 = "2:1"

        public var label: String {
            switch self {
            case .standard16x9: return "标准宽幅 16:9"
            case .ultrawide21x9: return "长卷全景 21:9"
            case .classic4x3: return "古籍方幅 4:3"
            case .world2x1: return "寰宇全图 2:1"
            }
        }

        public func dimensions(baseWidth: Int = 1024) -> (width: Int, height: Int) {
            let w = max(64, (baseWidth / 8) * 8)
            let h: Int
            switch self {
            case .standard16x9: h = Int((Double(w) * 9.0 / 16.0).rounded())
            case .ultrawide21x9: h = Int((Double(w) * 9.0 / 21.0).rounded())
            case .classic4x3: h = Int((Double(w) * 3.0 / 4.0).rounded())
            case .world2x1: h = w / 2
            }
            return (w, max(64, (h / 8) * 8))
        }
    }

    public enum HeightBrushMode: String, Codable, CaseIterable, Sendable {
        case raise
        case lower
        case smooth
        case flatten
    }

    public struct TileCoord: Hashable, Sendable, Equatable {
        public let tx: Int
        public let ty: Int
        public init(tx: Int, ty: Int) { self.tx = tx; self.ty = ty }
    }

    public struct PixelChange: Sendable, Equatable {
        public let index: Int32
        public let oldProvince: UInt16
        public let newProvince: UInt16
        public let oldElevation: UInt8
        public let newElevation: UInt8
        public let oldBiome: UInt8
        public let newBiome: UInt8
    }

    public struct EditPatch: Sendable, Equatable {
        public let label: String
        public let changes: [PixelChange]
        public var isEmpty: Bool { changes.isEmpty }
        public init(label: String, changes: [PixelChange]) {
            self.label = label
            self.changes = changes
        }
    }

    public struct ProvincePixelStats: Sendable, Equatable {
        public let provinceId: UInt16
        public let pixelCount: Int
        public let centroidX: Float
        public let centroidY: Float
        public let minX: Int
        public let minY: Int
        public let maxX: Int
        public let maxY: Int
        public let coastalPixels: Int
        public let meanElevation: Float
    }

    public enum CodecError: Error, Equatable {
        case badMagic
        case unsupportedVersion(UInt8)
        case truncated
        case invalidDimensions
        case checksumMismatch
    }

    public let width: Int
    public let height: Int
    public let tileSize: Int
    public let tilesX: Int
    public let tilesY: Int
    public let worldWidth: Float
    public let worldHeight: Float

    /// 紧凑连续内存 SoA 像素层（总长度 = `width * height`）。
    public var provinceIds: ContiguousArray<UInt16>
    public var elevations: ContiguousArray<UInt8>
    public var riverFlow: ContiguousArray<UInt8>
    public var biomes: ContiguousArray<UInt8>

    /// 64-bit 压缩脏瓦片位图（每 bit 对应一块 `tileSize×tileSize` 瓦片）。
    private var dirtyWords: ContiguousArray<UInt64>
    public private(set) var revision: UInt64 = 1

    public var pixelCount: Int { width * height }
    public var tileCount: Int { tilesX * tilesY }
    /// 像素层常驻内存字节估算（不含撤销栈）。
    public var estimatedMemoryBytes: Int {
        pixelCount * (MemoryLayout<UInt16>.stride + 3 * MemoryLayout<UInt8>.stride)
            + dirtyWords.count * MemoryLayout<UInt64>.stride
    }

    public init(
        width: Int,
        height: Int,
        worldWidth: Float? = nil,
        worldHeight: Float? = nil,
        tileSize: Int = PixelMapAtlas.defaultTileSize,
        defaultElevation: UInt8 = 10
    ) {
        let safeW = max(1, min(8192, width))
        let safeH = max(1, min(8192, height))
        let safeTile = max(16, min(256, tileSize))
        self.width = safeW
        self.height = safeH
        self.tileSize = safeTile
        self.tilesX = (safeW + safeTile - 1) / safeTile
        self.tilesY = (safeH + safeTile - 1) / safeTile
        self.worldWidth = max(1, worldWidth ?? Float(safeW))
        self.worldHeight = max(1, worldHeight ?? Float(safeH))

        let count = safeW * safeH
        let defaultProv: UInt16 = defaultElevation >= Self.seaLevel ? Self.unownedLandProvince : Self.seaProvince
        self.provinceIds = ContiguousArray<UInt16>(repeating: defaultProv, count: count)
        self.elevations = ContiguousArray<UInt8>(repeating: min(100, defaultElevation), count: count)
        self.riverFlow = ContiguousArray<UInt8>(repeating: 0, count: count)
        self.biomes = ContiguousArray<UInt8>(repeating: 0, count: count)

        let words = (self.tilesX * self.tilesY + 63) / 64
        self.dirtyWords = ContiguousArray<UInt64>(repeating: UInt64.max, count: max(1, words))
    }

    // MARK: - Dirty Tile Management

    @inline(__always)
    public func pixelIndex(x: Int, y: Int) -> Int {
        y * width + x
    }

    @inline(__always)
    public func inBounds(x: Int, y: Int) -> Bool {
        x >= 0 && x < width && y >= 0 && y < height
    }

    @inline(__always)
    public mutating func markDirtyPixel(x: Int, y: Int) {
        guard inBounds(x: x, y: y) else { return }
        let tid = (y / tileSize) * tilesX + (x / tileSize)
        dirtyWords[tid >> 6] |= (UInt64(1) << UInt64(tid & 63))
    }

    public mutating func markDirtyRect(minX: Int, minY: Int, maxX: Int, maxY: Int) {
        let x0 = max(0, min(width - 1, minX))
        let x1 = max(0, min(width - 1, maxX))
        let y0 = max(0, min(height - 1, minY))
        let y1 = max(0, min(height - 1, maxY))
        guard x0 <= x1 && y0 <= y1 else { return }
        let tx0 = x0 / tileSize, tx1 = x1 / tileSize
        let ty0 = y0 / tileSize, ty1 = y1 / tileSize
        for ty in ty0...ty1 {
            let row = ty * tilesX
            for tx in tx0...tx1 {
                let tid = row + tx
                dirtyWords[tid >> 6] |= (UInt64(1) << UInt64(tid & 63))
            }
        }
    }

    public mutating func markAllDirty() {
        for i in 0..<dirtyWords.count { dirtyWords[i] = UInt64.max }
    }

    public mutating func clearAllDirty() {
        for i in 0..<dirtyWords.count { dirtyWords[i] = 0 }
    }

    public var hasDirtyTiles: Bool {
        let total = tileCount
        for w in 0..<dirtyWords.count {
            var bits = dirtyWords[w]
            if w == dirtyWords.count - 1 {
                let rem = total & 63
                if rem > 0 { bits &= (UInt64(1) << UInt64(rem)) - 1 }
            }
            if bits != 0 { return true }
        }
        return false
    }

    /// 原子消费并返回当前所有脏瓦片坐标（供 Metal 增量纹理上传）。
    public mutating func consumeDirtyTiles() -> [TileCoord] {
        var out = [TileCoord]()
        let total = tileCount
        for w in 0..<dirtyWords.count {
            var bits = dirtyWords[w]
            if bits == 0 { continue }
            dirtyWords[w] = 0
            while bits != 0 {
                let tz = bits.trailingZeroBitCount
                let tid = (w << 6) + tz
                if tid < total {
                    out.append(TileCoord(tx: tid % tilesX, ty: tid / tilesX))
                }
                bits &= bits - 1
            }
        }
        return out
    }

    /// 给定发生易主的州集合，精准标记这些州（含 1px 描边邻域）覆盖的所有脏瓦片。
    @discardableResult
    public mutating func markProvincesDirty(_ changedProvinces: Set<UInt16>) -> Int {
        guard !changedProvinces.isEmpty else { return 0 }
        var marked = 0
        for ty in 0..<tilesY {
            let py0 = max(0, ty * tileSize - 1)
            let py1 = min(height - 1, (ty + 1) * tileSize)
            for tx in 0..<tilesX {
                let px0 = max(0, tx * tileSize - 1)
                let px1 = min(width - 1, (tx + 1) * tileSize)
                var hit = false
                for y in py0...py1 {
                    let row = y * width
                    for x in px0...px1 {
                        if changedProvinces.contains(provinceIds[row + x]) {
                            hit = true
                            break
                        }
                    }
                    if hit { break }
                }
                if hit {
                    let tid = ty * tilesX + tx
                    dirtyWords[tid >> 6] |= (UInt64(1) << UInt64(tid & 63))
                    marked += 1
                }
            }
        }
        if marked > 0 { revision &+= 1 }
        return marked
    }

    // MARK: - Rasterization from WorldMap

    /// 将现有 `WorldMap`（Voronoi 多边形单元）精确扫描线光栅化为像素级 `PixelMapAtlas`，
    /// 对极小岛屿/窄海峡强制保底写入质心像素，彻底杜绝亚像素微岛蒸发。
    public static func rasterize(from map: WorldMap, width: Int = 1024, height: Int? = nil, tileSize: Int = defaultTileSize) -> PixelMapAtlas {
        let safeW = max(64, min(4096, width))
        let aspect = map.width > 1e-3 ? (map.height / map.width) : (9.0 / 16.0)
        let safeH = max(64, min(4096, height ?? Int((Float(safeW) * aspect).rounded())))
        var atlas = PixelMapAtlas(
            width: safeW,
            height: safeH,
            worldWidth: map.width,
            worldHeight: map.height,
            tileSize: tileSize,
            defaultElevation: 8
        )
        let sx = Float(safeW) / max(1e-3, map.width)
        let sy = Float(safeH) / max(1e-3, map.height)
        guard sx.isFinite && sy.isFinite && sx > 0 && sy > 0 else { return atlas }
        let cellCount = min(map.cellCount, min(map.elevation.count, max(0, map.offsets.count - 1)))
        let vertexPairCount = map.vertices.count / 2
        var intersections = [Float]()
        intersections.reserveCapacity(16)

        for c in 0..<cellCount {
            let start = Int(map.offsets[c])
            let end = Int(map.offsets[c + 1])
            let vCount = end - start
            guard start >= 0, vCount >= 3, end <= vertexPairCount else { continue }

            let rawElev = map.elevation[c]
            let elev = UInt8(max(0, min(100, Int(rawElev))))
            let bio = c < map.biome.count ? map.biome[c] : 0
            let rawProv = c < map.province.count ? Int(map.province[c]) : -1
            let pid: UInt16
            if rawElev < WorldMap.seaLevel {
                pid = seaProvince
            } else if rawProv >= 0 && rawProv < Int(unownedLandProvince) {
                pid = UInt16(rawProv)
            } else {
                pid = unownedLandProvince
            }

            var minY = Float.greatestFiniteMagnitude
            var maxY = -Float.greatestFiniteMagnitude
            for i in start..<end {
                let vy = map.vertices[i * 2 + 1] * sy
                guard vy.isFinite else { continue }
                if vy < minY { minY = vy }
                if vy > maxY { maxY = vy }
            }
            guard minY.isFinite, maxY.isFinite, minY <= maxY else { continue }
            let clampedMinY = max(-1.0, min(Float(safeH), minY))
            let clampedMaxY = max(-1.0, min(Float(safeH), maxY))
            let y0 = max(0, Int(clampedMinY.rounded(.down)))
            let y1 = min(safeH - 1, Int(clampedMaxY.rounded(.up)))
            var wroteAny = false
            if y0 <= y1 {
                for py in y0...y1 {
                    let scanY = Float(py) + 0.5
                    intersections.removeAll(keepingCapacity: true)
                    var j = end - 1
                    for i in start..<end {
                        let ax = map.vertices[j * 2] * sx
                        let ay = map.vertices[j * 2 + 1] * sy
                        let bx = map.vertices[i * 2] * sx
                        let by = map.vertices[i * 2 + 1] * sy
                        if ax.isFinite && ay.isFinite && bx.isFinite && by.isFinite,
                           (ay <= scanY && by > scanY) || (by <= scanY && ay > scanY) {
                            let denom = by - ay
                            if abs(denom) > 1e-6 {
                                let t = (scanY - ay) / denom
                                let ix = ax + t * (bx - ax)
                                if ix.isFinite { intersections.append(ix) }
                            }
                        }
                        j = i
                    }
                    guard intersections.count >= 2 else { continue }
                    if intersections.count == 2 {
                        if intersections[0] > intersections[1] { intersections.swapAt(0, 1) }
                    } else {
                        intersections.sort()
                    }
                    let row = py * safeW
                    var k = 0
                    while k + 1 < intersections.count {
                        let leftF = max(-1.0, min(Float(safeW), intersections[k] - 0.5))
                        let rightF = max(-1.0, min(Float(safeW), intersections[k + 1] - 0.5))
                        let x0 = max(0, Int(leftF.rounded(.up)))
                        let x1 = min(safeW - 1, Int(rightF.rounded(.down)))
                        if x0 <= x1 {
                            for px in x0...x1 {
                                let idx = row + px
                                atlas.provinceIds[idx] = pid
                                atlas.elevations[idx] = elev
                                atlas.biomes[idx] = bio
                            }
                            wroteAny = true
                        }
                        k += 2
                    }
                }
            }
            // 微岛保底：陆地单元若窄于 1 像素，仍在站点坐标保留 1 像素避免海峡礁岛丢失
            if !wroteAny && rawElev >= WorldMap.seaLevel && c * 2 + 1 < map.sites.count {
                let sxf = map.sites[c * 2] * sx
                let syf = map.sites[c * 2 + 1] * sy
                if sxf.isFinite && syf.isFinite {
                    let px = max(0, min(safeW - 1, Int(max(-1.0, min(Float(safeW), sxf)).rounded(.down))))
                    let py = max(0, min(safeH - 1, Int(max(-1.0, min(Float(safeH), syf)).rounded(.down))))
                    let idx = py * safeW + px
                    atlas.provinceIds[idx] = pid
                    atlas.elevations[idx] = elev
                    atlas.biomes[idx] = bio
                }
            }
        }
        atlas.markAllDirty()
        atlas.revision = 1
        return atlas
    }

    // MARK: - Coordinate Sampling

    @inline(__always)
    public func sampleProvince(worldX: Float, worldY: Float) -> UInt16 {
        guard worldX.isFinite && worldY.isFinite else { return Self.seaProvince }
        let nx = worldX / max(1e-3, worldWidth) * Float(width)
        let ny = worldY / max(1e-3, worldHeight) * Float(height)
        guard nx.isFinite && ny.isFinite else { return Self.seaProvince }
        let px = Int(max(-1.0, min(Float(width), nx)).rounded(.down))
        let py = Int(max(-1.0, min(Float(height), ny)).rounded(.down))
        guard inBounds(x: px, y: py) else { return Self.seaProvince }
        return provinceIds[py * width + px]
    }

    @inline(__always)
    public func sampleElevation(worldX: Float, worldY: Float) -> UInt8 {
        let px = Int((worldX / max(1e-3, worldWidth) * Float(width)).rounded(.down))
        let py = Int((worldY / max(1e-3, worldHeight) * Float(height)).rounded(.down))
        guard inBounds(x: px, y: py) else { return 0 }
        return elevations[py * width + px]
    }

    // MARK: - Pixel Editing Brushes (FMS v2 Parity + Undo Patches)

    /// 逐像素地形高度笔刷（抬升/降低/平滑/夷平），自动同步海陆状态并输出紧凑可撤销 `EditPatch`。
    @discardableResult
    public mutating func paintHeight(
        centerX: Int,
        centerY: Int,
        radius: Float,
        strength: Float,
        mode: HeightBrushMode,
        targetElevation: UInt8 = 35
    ) -> EditPatch {
        let r = max(1.0, min(256.0, radius))
        let rCeil = Int(r.rounded(.up))
        let x0 = max(0, centerX - rCeil)
        let x1 = min(width - 1, centerX + rCeil)
        let y0 = max(0, centerY - rCeil)
        let y1 = min(height - 1, centerY + rCeil)
        guard x0 <= x1 && y0 <= y1 else { return EditPatch(label: "地形笔刷", changes: []) }

        let r2 = r * r
        var snapshotElev: [UInt8]? = nil
        if mode == .smooth {
            let sw = x1 - x0 + 3
            let sh = y1 - y0 + 3
            var snap = [UInt8](repeating: 0, count: sw * sh)
            for sy in 0..<sh {
                let py = max(0, min(height - 1, y0 - 1 + sy))
                for sx in 0..<sw {
                    let px = max(0, min(width - 1, x0 - 1 + sx))
                    snap[sy * sw + sx] = elevations[py * width + px]
                }
            }
            snapshotElev = snap
        }

        var changes = [PixelChange]()
        let clampedStr = max(0.05, min(100.0, strength))
        let sw = x1 - x0 + 3
        for py in y0...y1 {
            let dy = Float(py - centerY)
            for px in x0...x1 {
                let dx = Float(px - centerX)
                let d2 = dx * dx + dy * dy
                if d2 > r2 { continue }
                let norm = d2.squareRoot() / r
                let falloff = (1.0 - norm * norm)
                let w = falloff * falloff
                let idx = py * width + px
                let oldE = elevations[idx]
                let oldP = provinceIds[idx]
                let oldB = biomes[idx]
                let newEFloat: Float
                switch mode {
                case .raise:
                    newEFloat = Float(oldE) + clampedStr * w
                case .lower:
                    newEFloat = Float(oldE) - clampedStr * w
                case .flatten:
                    let t = min(1.0, clampedStr * 0.12 * w)
                    newEFloat = Float(oldE) + (Float(min(100, targetElevation)) - Float(oldE)) * t
                case .smooth:
                    if let snap = snapshotElev {
                        let lx = (px - x0) + 1
                        let ly = (py - y0) + 1
                        var sum = 0
                        for oy in -1...1 {
                            for ox in -1...1 {
                                sum += Int(snap[(ly + oy) * sw + (lx + ox)])
                            }
                        }
                        let avg = Float(sum) / 9.0
                        let t = min(1.0, clampedStr * 0.15 * w)
                        newEFloat = Float(oldE) + (avg - Float(oldE)) * t
                    } else {
                        newEFloat = Float(oldE)
                    }
                }
                let newE = UInt8(max(0, min(100, Int(newEFloat.rounded()))))
                var newP = oldP
                if newE < Self.seaLevel {
                    newP = Self.seaProvince
                } else if oldP == Self.seaProvince {
                    newP = Self.unownedLandProvince
                }
                if newE != oldE || newP != oldP {
                    elevations[idx] = newE
                    provinceIds[idx] = newP
                    changes.append(PixelChange(
                        index: Int32(idx),
                        oldProvince: oldP,
                        newProvince: newP,
                        oldElevation: oldE,
                        newElevation: newE,
                        oldBiome: oldB,
                        newBiome: oldB
                    ))
                }
            }
        }
        if !changes.isEmpty {
            markDirtyRect(minX: x0 - 1, minY: y0 - 1, maxX: x1 + 1, maxY: y1 + 1)
            revision &+= 1
        }
        return EditPatch(label: "地形笔刷(\(mode.rawValue))", changes: changes)
    }

    /// 逐像素行省归属笔刷（仅作用于陆地像素，防止把海洋涂成行省）。
    @discardableResult
    public mutating func paintProvince(
        centerX: Int,
        centerY: Int,
        radius: Float,
        provinceId: UInt16,
        onlyUnowned: Bool = false
    ) -> EditPatch {
        let r = max(0.5, min(256.0, radius))
        let rCeil = Int(r.rounded(.up))
        let x0 = max(0, centerX - rCeil)
        let x1 = min(width - 1, centerX + rCeil)
        let y0 = max(0, centerY - rCeil)
        let y1 = min(height - 1, centerY + rCeil)
        guard x0 <= x1 && y0 <= y1 else { return EditPatch(label: "行省笔刷", changes: []) }
        let r2 = r * r
        var changes = [PixelChange]()
        for py in y0...y1 {
            let dy = Float(py - centerY)
            for px in x0...x1 {
                let dx = Float(px - centerX)
                if dx * dx + dy * dy > r2 { continue }
                let idx = py * width + px
                guard elevations[idx] >= Self.seaLevel else { continue }
                let oldP = provinceIds[idx]
                if onlyUnowned && oldP != Self.unownedLandProvince { continue }
                if oldP != provinceId {
                    provinceIds[idx] = provinceId
                    let e = elevations[idx], b = biomes[idx]
                    changes.append(PixelChange(index: Int32(idx), oldProvince: oldP, newProvince: provinceId, oldElevation: e, newElevation: e, oldBiome: b, newBiome: b))
                }
            }
        }
        if !changes.isEmpty {
            markDirtyRect(minX: x0 - 1, minY: y0 - 1, maxX: x1 + 1, maxY: y1 + 1)
            revision &+= 1
        }
        return EditPatch(label: "行省笔刷", changes: changes)
    }

    /// FMS v2「划为行省」：从 `(seedX, seedY)` 对连通的无主陆地执行 4 邻域泛洪填充，一键划定新行省。
    @discardableResult
    public mutating func claimUnownedRegion(seedX: Int, seedY: Int, as newProvinceId: UInt16, maxPixels: Int = 500_000) -> EditPatch {
        guard inBounds(x: seedX, y: seedY) else { return EditPatch(label: "划为行省", changes: []) }
        let start = seedY * width + seedX
        guard elevations[start] >= Self.seaLevel, provinceIds[start] == Self.unownedLandProvince else {
            return EditPatch(label: "划为行省", changes: [])
        }
        var queue = [Int]()
        queue.reserveCapacity(1024)
        queue.append(start)
        provinceIds[start] = newProvinceId
        var changes = [PixelChange]()
        var minX = seedX, maxX = seedX, minY = seedY, maxY = seedY
        var head = 0
        while head < queue.count && changes.count < maxPixels {
            let cur = queue[head]; head += 1
            let cx = cur % width
            let cy = cur / width
            if cx < minX { minX = cx }
            if cx > maxX { maxX = cx }
            if cy < minY { minY = cy }
            if cy > maxY { maxY = cy }
            let e = elevations[cur], b = biomes[cur]
            changes.append(PixelChange(index: Int32(cur), oldProvince: Self.unownedLandProvince, newProvince: newProvinceId, oldElevation: e, newElevation: e, oldBiome: b, newBiome: b))

            let nbs: [(Int, Int)] = [(cx - 1, cy), (cx + 1, cy), (cx, cy - 1), (cx, cy + 1)]
            for (nx, ny) in nbs where nx >= 0 && nx < width && ny >= 0 && ny < height {
                let nIdx = ny * width + nx
                if elevations[nIdx] >= Self.seaLevel && provinceIds[nIdx] == Self.unownedLandProvince {
                    provinceIds[nIdx] = newProvinceId
                    queue.append(nIdx)
                }
            }
        }
        if !changes.isEmpty {
            markDirtyRect(minX: minX - 1, minY: minY - 1, maxX: maxX + 1, maxY: maxY + 1)
            revision &+= 1
        }
        return EditPatch(label: "划为行省", changes: changes)
    }

    /// FMS v2「删省并入邻省」：删除 `targetProvinceId`，通过多源 BFS 按最近邻陆地省界自动并入紧邻行省（孤岛则退为无主陆地或指定 `fallbackProvince`）。
    @discardableResult
    public mutating func deleteAndMergeProvince(_ targetProvinceId: UInt16, fallbackProvince: UInt16 = PixelMapAtlas.unownedLandProvince) -> EditPatch {
        guard targetProvinceId != Self.seaProvince && targetProvinceId != Self.unownedLandProvince else {
            return EditPatch(label: "删除行省", changes: [])
        }
        var targetPixels = [Int]()
        var seedQueue = [(idx: Int, owner: UInt16)]()
        var assigned = [Int: UInt16]()
        var minX = width, maxX = -1, minY = height, maxY = -1

        for y in 0..<height {
            let row = y * width
            for x in 0..<width {
                let idx = row + x
                if provinceIds[idx] != targetProvinceId { continue }
                targetPixels.append(idx)
                if x < minX { minX = x }
                if x > maxX { maxX = x }
                if y < minY { minY = y }
                if y > maxY { maxY = y }
                // 查找 4 邻域中编号最小的合法陆地邻省（确定性归并）
                var bestNb: UInt16 = Self.seaProvince
                if x > 0 {
                    let nb = provinceIds[idx - 1]
                    if nb != targetProvinceId && nb < Self.unownedLandProvince && nb < bestNb { bestNb = nb }
                }
                if x + 1 < width {
                    let nb = provinceIds[idx + 1]
                    if nb != targetProvinceId && nb < Self.unownedLandProvince && nb < bestNb { bestNb = nb }
                }
                if y > 0 {
                    let nb = provinceIds[idx - width]
                    if nb != targetProvinceId && nb < Self.unownedLandProvince && nb < bestNb { bestNb = nb }
                }
                if y + 1 < height {
                    let nb = provinceIds[idx + width]
                    if nb != targetProvinceId && nb < Self.unownedLandProvince && nb < bestNb { bestNb = nb }
                }
                if bestNb < Self.unownedLandProvince {
                    assigned[idx] = bestNb
                    seedQueue.append((idx, bestNb))
                }
            }
        }
        guard !targetPixels.isEmpty else { return EditPatch(label: "删除行省", changes: []) }

        var head = 0
        while head < seedQueue.count {
            let (cur, own) = seedQueue[head]; head += 1
            let cx = cur % width
            let cy = cur / width
            if cx > 0 {
                let n = cur - 1
                if provinceIds[n] == targetProvinceId && assigned[n] == nil { assigned[n] = own; seedQueue.append((n, own)) }
            }
            if cx + 1 < width {
                let n = cur + 1
                if provinceIds[n] == targetProvinceId && assigned[n] == nil { assigned[n] = own; seedQueue.append((n, own)) }
            }
            if cy > 0 {
                let n = cur - width
                if provinceIds[n] == targetProvinceId && assigned[n] == nil { assigned[n] = own; seedQueue.append((n, own)) }
            }
            if cy + 1 < height {
                let n = cur + width
                if provinceIds[n] == targetProvinceId && assigned[n] == nil { assigned[n] = own; seedQueue.append((n, own)) }
            }
        }

        var changes = [PixelChange]()
        changes.reserveCapacity(targetPixels.count)
        for idx in targetPixels {
            let nextP = assigned[idx] ?? fallbackProvince
            provinceIds[idx] = nextP
            let e = elevations[idx], b = biomes[idx]
            changes.append(PixelChange(index: Int32(idx), oldProvince: targetProvinceId, newProvince: nextP, oldElevation: e, newElevation: e, oldBiome: b, newBiome: b))
        }
        markDirtyRect(minX: minX - 1, minY: minY - 1, maxX: maxX + 1, maxY: maxY + 1)
        revision &+= 1
        return EditPatch(label: "删省并入邻省", changes: changes)
    }

    /// 应用或逆转一个差量补丁（用于撤销/重做）。
    public mutating func apply(_ patch: EditPatch, reverse: Bool) {
        guard !patch.changes.isEmpty else { return }
        var minX = width, maxX = -1, minY = height, maxY = -1
        for ch in patch.changes {
            let idx = Int(ch.index)
            guard idx >= 0 && idx < pixelCount else { continue }
            provinceIds[idx] = reverse ? ch.oldProvince : ch.newProvince
            elevations[idx] = reverse ? ch.oldElevation : ch.newElevation
            biomes[idx] = reverse ? ch.oldBiome : ch.newBiome
            let x = idx % width, y = idx / width
            if x < minX { minX = x }
            if x > maxX { maxX = x }
            if y < minY { minY = y }
            if y > maxY { maxY = y }
        }
        if maxX >= minX {
            markDirtyRect(minX: minX - 1, minY: minY - 1, maxX: maxX + 1, maxY: maxY + 1)
            revision &+= 1
        }
    }

    // MARK: - Topology & Province Statistics

    /// 单遍统计全部行省像素面积、质心、包围盒、海岸像素与平均海拔，并提取确定性邻省集合。
    public func extractStatsAndAdjacency() -> (stats: [UInt16: ProvincePixelStats], adjacency: [UInt16: Set<UInt16>]) {
        struct Accum {
            var count = 0
            var sumX: Double = 0
            var sumY: Double = 0
            var minX = Int.max
            var minY = Int.max
            var maxX = -1
            var maxY = -1
            var coastal = 0
            var sumElev = 0
        }
        var acc = [UInt16: Accum]()
        var adj = [UInt16: Set<UInt16>]()
        for y in 0..<height {
            let row = y * width
            for x in 0..<width {
                let idx = row + x
                let p = provinceIds[idx]
                guard p < Self.unownedLandProvince else { continue }
                var a = acc[p] ?? Accum()
                a.count += 1
                a.sumX += Double(x) + 0.5
                a.sumY += Double(y) + 0.5
                if x < a.minX { a.minX = x }
                if x > a.maxX { a.maxX = x }
                if y < a.minY { a.minY = y }
                if y > a.maxY { a.maxY = y }
                a.sumElev += Int(elevations[idx])

                var touchesSea = false
                if x + 1 < width {
                    let nb = provinceIds[idx + 1]
                    if nb == Self.seaProvince { touchesSea = true }
                    else if nb != p && nb < Self.unownedLandProvince {
                        adj[p, default: []].insert(nb)
                        adj[nb, default: []].insert(p)
                    }
                }
                if x > 0 && provinceIds[idx - 1] == Self.seaProvince { touchesSea = true }
                if y + 1 < height {
                    let nb = provinceIds[idx + width]
                    if nb == Self.seaProvince { touchesSea = true }
                    else if nb != p && nb < Self.unownedLandProvince {
                        adj[p, default: []].insert(nb)
                        adj[nb, default: []].insert(p)
                    }
                }
                if y > 0 && provinceIds[idx - width] == Self.seaProvince { touchesSea = true }
                if touchesSea { a.coastal += 1 }
                acc[p] = a
            }
        }
        var out = [UInt16: ProvincePixelStats](minimumCapacity: acc.count)
        let wx = worldWidth / Float(width), wy = worldHeight / Float(height)
        for (pid, a) in acc where a.count > 0 {
            out[pid] = ProvincePixelStats(
                provinceId: pid,
                pixelCount: a.count,
                centroidX: Float(a.sumX / Double(a.count)) * wx,
                centroidY: Float(a.sumY / Double(a.count)) * wy,
                minX: a.minX,
                minY: a.minY,
                maxX: a.maxX,
                maxY: a.maxY,
                coastalPixels: a.coastal,
                meanElevation: Float(a.sumElev) / Float(a.count)
            )
        }
        return (out, adj)
    }

    /// 查找指定行省的独立陆地连通块数量（检测飞地与群岛）。
    public func countLandComponents(minSize: Int = 1) -> Int {
        var visited = ContiguousArray<UInt8>(repeating: 0, count: pixelCount)
        var queue = [Int]()
        var count = 0
        for i in 0..<pixelCount where visited[i] == 0 && elevations[i] >= Self.seaLevel {
            visited[i] = 1
            queue.removeAll(keepingCapacity: true)
            queue.append(i)
            var head = 0
            while head < queue.count {
                let cur = queue[head]; head += 1
                let x = cur % width, y = cur / width
                if x > 0 && visited[cur - 1] == 0 && elevations[cur - 1] >= Self.seaLevel { visited[cur - 1] = 1; queue.append(cur - 1) }
                if x + 1 < width && visited[cur + 1] == 0 && elevations[cur + 1] >= Self.seaLevel { visited[cur + 1] = 1; queue.append(cur + 1) }
                if y > 0 && visited[cur - width] == 0 && elevations[cur - width] >= Self.seaLevel { visited[cur - width] = 1; queue.append(cur - width) }
                if y + 1 < height && visited[cur + width] == 0 && elevations[cur + width] >= Self.seaLevel { visited[cur + width] = 1; queue.append(cur + width) }
            }
            if queue.count >= minSize { count += 1 }
        }
        return count
    }

    // MARK: - Compact Binary Codec ("LGPX" v1 + WireCodec LZ4)

    private static func fnv64(_ data: Data) -> UInt64 {
        var h: UInt64 = 14695981039346656037
        data.withUnsafeBytes { raw in
            for b in raw { h = (h ^ UInt64(b)) &* 1099511628211 }
        }
        return h
    }

    public func encodeBinary() -> Data {
        let count = pixelCount
        var payload = Data(capacity: count * 5)
        for i in 0..<count {
            var p = provinceIds[i].littleEndian
            withUnsafeBytes(of: &p) { payload.append(contentsOf: $0) }
        }
        elevations.withUnsafeBytes { payload.append(contentsOf: $0) }
        riverFlow.withUnsafeBytes { payload.append(contentsOf: $0) }
        biomes.withUnsafeBytes { payload.append(contentsOf: $0) }

        let checksum = Self.fnv64(payload)
        let compressed = WireCodec.compress(payload)
        let isComp: UInt8 = WireCodec.isCompressed(compressed) ? 1 : 0

        var out = Data(capacity: 36 + compressed.count)
        out.append(contentsOf: Self.binaryMagic) // 0..4
        out.append(1) // version = 1
        out.append(isComp) // flags
        var tileLE = UInt16(tileSize).littleEndian
        withUnsafeBytes(of: &tileLE) { out.append(contentsOf: $0) }
        var wLE = UInt32(width).littleEndian
        var hLE = UInt32(height).littleEndian
        var wwLE = worldWidth.bitPattern.littleEndian
        var whLE = worldHeight.bitPattern.littleEndian
        var csumLE = checksum.littleEndian
        var lenLE = UInt32(compressed.count).littleEndian
        withUnsafeBytes(of: &wLE) { out.append(contentsOf: $0) }
        withUnsafeBytes(of: &hLE) { out.append(contentsOf: $0) }
        withUnsafeBytes(of: &wwLE) { out.append(contentsOf: $0) }
        withUnsafeBytes(of: &whLE) { out.append(contentsOf: $0) }
        withUnsafeBytes(of: &csumLE) { out.append(contentsOf: $0) }
        withUnsafeBytes(of: &lenLE) { out.append(contentsOf: $0) }
        out.append(compressed)
        return out
    }

    public static func decodeBinary(_ data: Data) throws -> PixelMapAtlas {
        guard data.count >= 36 else { throw CodecError.truncated }
        let s = data.startIndex
        guard data[s] == binaryMagic[0], data[s + 1] == binaryMagic[1],
              data[s + 2] == binaryMagic[2], data[s + 3] == binaryMagic[3] else {
            throw CodecError.badMagic
        }
        let version = data[s + 4]
        guard version == 1 else { throw CodecError.unsupportedVersion(version) }
        let flags = data[s + 5]
        let tile = Int(UInt16(littleEndian: data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 6, as: UInt16.self) }))
        let w = Int(UInt32(littleEndian: data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 8, as: UInt32.self) }))
        let h = Int(UInt32(littleEndian: data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 12, as: UInt32.self) }))
        let ww = Float(bitPattern: UInt32(littleEndian: data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 16, as: UInt32.self) }))
        let wh = Float(bitPattern: UInt32(littleEndian: data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 20, as: UInt32.self) }))
        let expectedSum = UInt64(littleEndian: data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 24, as: UInt64.self) })
        let payLen = Int(UInt32(littleEndian: data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 32, as: UInt32.self) }))
        guard w >= 1, w <= 8192, h >= 1, h <= 8192, tile >= 16, tile <= 256 else { throw CodecError.invalidDimensions }
        guard 36 + payLen <= data.count else { throw CodecError.truncated }

        let slice = Data(data[(s + 36)..<(s + 36 + payLen)])
        let raw = (flags & 1) != 0 ? WireCodec.decompressIfNeeded(slice) : slice
        let count = w * h
        guard raw.count == count * 5 else { throw CodecError.truncated }
        guard fnv64(raw) == expectedSum else { throw CodecError.checksumMismatch }

        var atlas = PixelMapAtlas(width: w, height: h, worldWidth: ww, worldHeight: wh, tileSize: tile)
        raw.withUnsafeBytes { buf in
            for i in 0..<count {
                atlas.provinceIds[i] = UInt16(littleEndian: buf.loadUnaligned(fromByteOffset: i * 2, as: UInt16.self))
            }
            let eOff = count * 2
            let rOff = count * 3
            let bOff = count * 4
            for i in 0..<count {
                atlas.elevations[i] = buf[eOff + i]
                atlas.riverFlow[i] = buf[rOff + i]
                atlas.biomes[i] = buf[bOff + i]
            }
        }
        atlas.markAllDirty()
        return atlas
    }
}

/// 50 步紧凑差量撤销/重做栈（支持触屏双指撤销 / 三指重做，仅保存变动像素差量，内存极低）。
public struct PixelMapHistory: Sendable {
    public let maxSteps: Int
    private var undoStack: [PixelMapAtlas.EditPatch] = []
    private var redoStack: [PixelMapAtlas.EditPatch] = []

    public init(maxSteps: Int = 50) {
        self.maxSteps = max(1, min(200, maxSteps))
    }

    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }
    public var undoCount: Int { undoStack.count }
    public var redoCount: Int { redoStack.count }

    public mutating func record(_ patch: PixelMapAtlas.EditPatch) {
        guard !patch.isEmpty else { return }
        undoStack.append(patch)
        if undoStack.count > maxSteps {
            undoStack.removeFirst(undoStack.count - maxSteps)
        }
        redoStack.removeAll(keepingCapacity: true)
    }

    @discardableResult
    public mutating func undo(on atlas: inout PixelMapAtlas) -> String? {
        guard let last = undoStack.popLast() else { return nil }
        atlas.apply(last, reverse: true)
        redoStack.append(last)
        return last.label
    }

    @discardableResult
    public mutating func redo(on atlas: inout PixelMapAtlas) -> String? {
        guard let next = redoStack.popLast() else { return nil }
        atlas.apply(next, reverse: false)
        undoStack.append(next)
        return next.label
    }

    public mutating func clear() {
        undoStack.removeAll(keepingCapacity: false)
        redoStack.removeAll(keepingCapacity: false)
    }
}
