import Foundation

/// v38.0.0 Stage D1：离线 GIS 多分辨率二进制资源包（`LGG2`）加载器、编码器与纯 Swift SHA-256 校验器。
/// 与 `asset-pipeline/gis-compiler.mjs` 逐字节对齐，支持跨 iOS/macOS/Linux 零依赖校验与解析。
public enum GISPackLoader {
    public static let formatVersion: UInt32 = 2
    public static let maxCellCount: Int = 250_000
    public static let maxBasemaps: Int = 64
    public static let maxScenarios: Int = 256
    public static let maxStraits: Int = 256

    public enum ParseError: Error, Equatable, Sendable {
        case truncated
        case badMagic
        case unsupportedVersion(UInt32)
        case checksumMismatch
        case invalidHeader
        case invalidPayload
        case trailingBytes(Int)
    }

    public enum AnchorRole: UInt8, Codable, Equatable, Sendable {
        case capital = 0
        case hub = 1
        case port = 2
        case chokepoint = 3
    }

    public struct StrategicAnchor: Codable, Equatable, Sendable {
        public let name: String
        public let nationIndex: Int16
        public let role: AnchorRole
        public let lon: Double
        public let lat: Double

        public init(name: String, nationIndex: Int16, role: AnchorRole, lon: Double, lat: Double) {
            self.name = name
            self.nationIndex = nationIndex
            self.role = role
            self.lon = lon
            self.lat = lat
        }
    }

    public struct StraitCorridor: Codable, Equatable, Sendable {
        public let id: String
        public let region: String
        public let name: String
        public let lonA: Double
        public let latA: Double
        public let lonB: Double
        public let latB: Double
        public let maxWidthKm: Float
        public let navalBlockadeSensitive: Bool
        public let narrowBridgeable: Bool

        public init(
            id: String,
            region: String,
            name: String,
            lonA: Double,
            latA: Double,
            lonB: Double,
            latB: Double,
            maxWidthKm: Float,
            navalBlockadeSensitive: Bool,
            narrowBridgeable: Bool
        ) {
            self.id = id
            self.region = region
            self.name = name
            self.lonA = lonA
            self.latA = latA
            self.lonB = lonB
            self.latB = latB
            self.maxWidthKm = maxWidthKm
            self.navalBlockadeSensitive = navalBlockadeSensitive
            self.narrowBridgeable = narrowBridgeable
        }
    }

    public struct DecodedBasemap: Equatable, Sendable {
        public let name: String
        public let lonMin: Double
        public let lonMax: Double
        public let latMin: Double
        public let latMax: Double
        public let pad: Double
        public let heights: [UInt8]

        public init(name: String, lonMin: Double, lonMax: Double, latMin: Double, latMax: Double, pad: Double, heights: [UInt8]) {
            self.name = name
            self.lonMin = lonMin
            self.lonMax = lonMax
            self.latMin = latMin
            self.latMax = latMax
            self.pad = pad
            self.heights = heights
        }
    }

    public struct DecodedScenario: Equatable, Sendable {
        public let id: String
        public let region: String
        public let nationCount: Int
        public let ownerMask: [Int8]
        public let popDensity: [UInt8]
        public let anchors: [StrategicAnchor]

        public init(id: String, region: String, nationCount: Int, ownerMask: [Int8], popDensity: [UInt8], anchors: [StrategicAnchor]) {
            self.id = id
            self.region = region
            self.nationCount = nationCount
            self.ownerMask = ownerMask
            self.popDensity = popDensity
            self.anchors = anchors
        }
    }

    public struct LGG2Pack: Equatable, Sendable {
        public let version: UInt32
        public let cellCount: Int
        public let basemaps: [DecodedBasemap]
        public let scenarios: [DecodedScenario]
        public let straits: [StraitCorridor]
        public let sha256Hex: String

        public init(
            version: UInt32 = GISPackLoader.formatVersion,
            cellCount: Int,
            basemaps: [DecodedBasemap],
            scenarios: [DecodedScenario],
            straits: [StraitCorridor],
            sha256Hex: String = ""
        ) {
            self.version = version
            self.cellCount = cellCount
            self.basemaps = basemaps
            self.scenarios = scenarios
            self.straits = straits
            self.sha256Hex = sha256Hex
        }
    }

    /// 内置 18 大全球真实世界战略狭海峡与运河通道（与 `asset-pipeline/gis-compiler.mjs` 的 `CANONICAL_STRAITS` 逐项一致）。
    public static let canonicalStraits: [StraitCorridor] = [
        StraitCorridor(id: "taiwan_strait", region: "china", name: "台湾海峡", lonA: 119.30, latA: 25.40, lonB: 120.55, latB: 24.20, maxWidthKm: 180, navalBlockadeSensitive: true, narrowBridgeable: true),
        StraitCorridor(id: "taiwan_strait_ea", region: "east_asia_japan", name: "台湾海峡", lonA: 119.30, latA: 25.40, lonB: 120.55, latB: 24.20, maxWidthKm: 180, navalBlockadeSensitive: true, narrowBridgeable: true),
        StraitCorridor(id: "qiongzhou_strait", region: "china", name: "琼州海峡", lonA: 110.18, latA: 20.25, lonB: 110.22, latB: 20.02, maxWidthKm: 30, navalBlockadeSensitive: true, narrowBridgeable: true),
        StraitCorridor(id: "tsushima_strait", region: "east_asia_japan", name: "对马海峡", lonA: 129.05, latA: 35.10, lonB: 130.35, latB: 33.62, maxWidthKm: 195, navalBlockadeSensitive: true, narrowBridgeable: true),
        StraitCorridor(id: "tsugaru_strait", region: "japan_detail", name: "津轻海峡", lonA: 140.75, latA: 41.22, lonB: 140.72, latB: 41.78, maxWidthKm: 25, navalBlockadeSensitive: true, narrowBridgeable: true),
        StraitCorridor(id: "kanmon_strait", region: "japan_detail", name: "关门海峡", lonA: 130.94, latA: 33.96, lonB: 130.96, latB: 33.94, maxWidthKm: 4, navalBlockadeSensitive: false, narrowBridgeable: true),
        StraitCorridor(id: "english_channel", region: "europe", name: "英吉利海峡", lonA: 1.85, latA: 50.95, lonB: 1.32, latB: 51.13, maxWidthKm: 34, navalBlockadeSensitive: true, narrowBridgeable: true),
        StraitCorridor(id: "messina_strait", region: "mediterranean", name: "墨西拿海峡", lonA: 15.65, latA: 38.22, lonB: 15.56, latB: 38.20, maxWidthKm: 6, navalBlockadeSensitive: true, narrowBridgeable: true),
        StraitCorridor(id: "gibraltar_strait", region: "mediterranean", name: "直布罗陀海峡", lonA: -5.36, latA: 36.13, lonB: -5.32, latB: 35.89, maxWidthKm: 15, navalBlockadeSensitive: true, narrowBridgeable: true),
        StraitCorridor(id: "bosporus_strait", region: "mediterranean", name: "博斯普鲁斯海峡", lonA: 28.99, latA: 41.03, lonB: 29.05, latB: 41.02, maxWidthKm: 3, navalBlockadeSensitive: true, narrowBridgeable: true),
        StraitCorridor(id: "malacca_strait", region: "world", name: "马六甲海峡", lonA: 102.25, latA: 2.19, lonB: 101.44, latB: 1.50, maxWidthKm: 65, navalBlockadeSensitive: true, narrowBridgeable: true),
        StraitCorridor(id: "dardanelles_strait", region: "mediterranean", name: "达达尼尔海峡", lonA: 26.40, latA: 40.15, lonB: 26.44, latB: 40.12, maxWidthKm: 5, navalBlockadeSensitive: true, narrowBridgeable: true),
        StraitCorridor(id: "danish_straits", region: "europe", name: "丹麦海峡", lonA: 12.60, latA: 55.68, lonB: 12.95, latB: 55.60, maxWidthKm: 18, navalBlockadeSensitive: true, narrowBridgeable: true),
        StraitCorridor(id: "bohai_strait", region: "china", name: "渤海海峡", lonA: 120.75, latA: 37.82, lonB: 121.15, latB: 38.75, maxWidthKm: 105, navalBlockadeSensitive: true, narrowBridgeable: false),
        StraitCorridor(id: "hormuz_strait", region: "world", name: "霍尔木兹海峡", lonA: 56.25, latA: 26.95, lonB: 56.35, latB: 26.25, maxWidthKm: 54, navalBlockadeSensitive: true, narrowBridgeable: false),
        StraitCorridor(id: "bab_el_mandeb", region: "world", name: "曼德海峡", lonA: 43.45, latA: 12.68, lonB: 43.25, latB: 12.48, maxWidthKm: 29, navalBlockadeSensitive: true, narrowBridgeable: false),
        StraitCorridor(id: "suez_canal", region: "mediterranean", name: "苏伊士运河", lonA: 32.31, latA: 31.26, lonB: 32.55, latB: 29.96, maxWidthKm: 2, navalBlockadeSensitive: true, narrowBridgeable: true),
        StraitCorridor(id: "panama_canal", region: "world", name: "巴拿马运河", lonA: -79.92, latA: 9.35, lonB: -79.55, latB: 8.95, maxWidthKm: 2, navalBlockadeSensitive: true, narrowBridgeable: true),
        StraitCorridor(id: "sunda_strait", region: "east_asia_japan", name: "巽他海峡", lonA: 105.85, latA: -6.02, lonB: 105.62, latB: -5.88, maxWidthKm: 28, navalBlockadeSensitive: true, narrowBridgeable: true),
    ]

    // MARK: - Pure Swift FIPS 180-4 SHA-256

    private static let sha256K: [UInt32] = [
        0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
        0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
        0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
        0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
        0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
        0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
        0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
        0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
    ]

    public static func sha256Bytes(_ input: [UInt8], count: Int? = nil) -> [UInt8] {
        let n = count ?? input.count
        var h0: UInt32 = 0x6a09e667
        var h1: UInt32 = 0xbb67ae85
        var h2: UInt32 = 0x3c6ef372
        var h3: UInt32 = 0xa54ff53a
        var h4: UInt32 = 0x510e527f
        var h5: UInt32 = 0x9b05688c
        var h6: UInt32 = 0x1f83d9ab
        var h7: UInt32 = 0x5be0cd19

        @inline(__always)
        func ror(_ x: UInt32, _ s: UInt32) -> UInt32 { (x >> s) | (x << (32 - s)) }

        var w = [UInt32](repeating: 0, count: 64)
        func compress(_ block: [UInt8], _ base: Int) {
            for i in 0..<16 {
                let o = base + i * 4
                w[i] = (UInt32(block[o]) << 24)
                    | (UInt32(block[o + 1]) << 16)
                    | (UInt32(block[o + 2]) << 8)
                    | UInt32(block[o + 3])
            }
            for i in 16..<64 {
                let s0 = ror(w[i - 15], 7) ^ ror(w[i - 15], 18) ^ (w[i - 15] >> 3)
                let s1 = ror(w[i - 2], 17) ^ ror(w[i - 2], 19) ^ (w[i - 2] >> 10)
                w[i] = w[i - 16] &+ s0 &+ w[i - 7] &+ s1
            }
            var a = h0, b = h1, c = h2, d = h3, e = h4, f = h5, g = h6, h = h7
            for i in 0..<64 {
                let s1 = ror(e, 6) ^ ror(e, 11) ^ ror(e, 25)
                let ch = (e & f) ^ ((~e) & g)
                let t1 = h &+ s1 &+ ch &+ sha256K[i] &+ w[i]
                let s0 = ror(a, 2) ^ ror(a, 13) ^ ror(a, 22)
                let maj = (a & b) ^ (a & c) ^ (b & c)
                let t2 = s0 &+ maj
                h = g; g = f; f = e; e = d &+ t1
                d = c; c = b; b = a; a = t1 &+ t2
            }
            h0 &+= a; h1 &+= b; h2 &+= c; h3 &+= d
            h4 &+= e; h5 &+= f; h6 &+= g; h7 &+= h
        }

        let fullBlocks = (n / 64) * 64
        var off = 0
        while off < fullBlocks {
            compress(input, off)
            off += 64
        }
        let rem = n - fullBlocks
        var tail = [UInt8](repeating: 0, count: rem < 56 ? 64 : 128)
        for i in 0..<rem { tail[i] = input[fullBlocks + i] }
        tail[rem] = 0x80
        let bitLen = UInt64(n) * 8
        let lenStart = tail.count - 8
        for i in 0..<8 {
            tail[lenStart + i] = UInt8((bitLen >> UInt64((7 - i) * 8)) & 0xff)
        }
        compress(tail, 0)
        if tail.count == 128 { compress(tail, 64) }

        var digest = [UInt8](repeating: 0, count: 32)
        let hs = [h0, h1, h2, h3, h4, h5, h6, h7]
        for i in 0..<8 {
            let v = hs[i]
            digest[i * 4] = UInt8((v >> 24) & 0xff)
            digest[i * 4 + 1] = UInt8((v >> 16) & 0xff)
            digest[i * 4 + 2] = UInt8((v >> 8) & 0xff)
            digest[i * 4 + 3] = UInt8(v & 0xff)
        }
        return digest
    }

    public static func hexString(_ bytes: [UInt8]) -> String {
        let hex: [UInt8] = Array("0123456789abcdef".utf8)
        var out = [UInt8]()
        out.reserveCapacity(bytes.count * 2)
        for b in bytes {
            out.append(hex[Int(b >> 4)])
            out.append(hex[Int(b & 0x0f)])
        }
        return String(decoding: out, as: UTF8.self)
    }

    // MARK: - Parse & Encode

    public static func parse(_ data: Data) throws -> LGG2Pack {
        let bytes = [UInt8](data)
        guard bytes.count >= 24 + 32 else { throw ParseError.truncated }
        guard bytes[0] == 0x4C, bytes[1] == 0x47, bytes[2] == 0x47, bytes[3] == 0x32 else {
            throw ParseError.badMagic
        }
        let payloadLen = bytes.count - 32
        let actualDigest = sha256Bytes(bytes, count: payloadLen)
        for i in 0..<32 {
            if bytes[payloadLen + i] != actualDigest[i] {
                throw ParseError.checksumMismatch
            }
        }

        var o = 4
        func readU8() throws -> UInt8 {
            guard o + 1 <= payloadLen else { throw ParseError.truncated }
            let v = bytes[o]; o += 1; return v
        }
        func readU16() throws -> UInt16 {
            guard o + 2 <= payloadLen else { throw ParseError.truncated }
            let v = UInt16(bytes[o]) | (UInt16(bytes[o + 1]) << 8)
            o += 2; return v
        }
        func readI16() throws -> Int16 {
            Int16(bitPattern: try readU16())
        }
        func readU32() throws -> UInt32 {
            guard o + 4 <= payloadLen else { throw ParseError.truncated }
            let v = UInt32(bytes[o])
                | (UInt32(bytes[o + 1]) << 8)
                | (UInt32(bytes[o + 2]) << 16)
                | (UInt32(bytes[o + 3]) << 24)
            o += 4; return v
        }
        func readF32() throws -> Float {
            let v = Float(bitPattern: try readU32())
            guard v.isFinite else { throw ParseError.invalidPayload }
            return v
        }
        func readF64() throws -> Double {
            guard o + 8 <= payloadLen else { throw ParseError.truncated }
            var bits: UInt64 = 0
            for i in 0..<8 { bits |= UInt64(bytes[o + i]) << UInt64(i * 8) }
            o += 8
            let v = Double(bitPattern: bits)
            guard v.isFinite else { throw ParseError.invalidPayload }
            return v
        }
        func readShortString() throws -> String {
            let len = Int(try readU8())
            guard o + len <= payloadLen else { throw ParseError.truncated }
            let s = String(decoding: bytes[o..<(o + len)], as: UTF8.self)
            o += len
            return s
        }

        let version = try readU32()
        guard version == formatVersion else { throw ParseError.unsupportedVersion(version) }
        let cellCount = Int(try readU32())
        let basemapCount = Int(try readU32())
        let scenarioCount = Int(try readU32())
        let straitCount = Int(try readU32())
        guard cellCount > 0 && cellCount <= maxCellCount,
              basemapCount <= maxBasemaps,
              scenarioCount <= maxScenarios,
              straitCount <= maxStraits else {
            throw ParseError.invalidHeader
        }

        var basemaps = [DecodedBasemap]()
        basemaps.reserveCapacity(basemapCount)
        for _ in 0..<basemapCount {
            let name = try readShortString()
            let lonMin = try readF64()
            let lonMax = try readF64()
            let latMin = try readF64()
            let latMax = try readF64()
            let pad = try readF64()
            guard o + cellCount <= payloadLen else { throw ParseError.truncated }
            let heights = Array(bytes[o..<(o + cellCount)])
            o += cellCount
            basemaps.append(DecodedBasemap(name: name, lonMin: lonMin, lonMax: lonMax, latMin: latMin, latMax: latMax, pad: pad, heights: heights))
        }

        var scenarios = [DecodedScenario]()
        scenarios.reserveCapacity(scenarioCount)
        for _ in 0..<scenarioCount {
            let id = try readShortString()
            let region = try readShortString()
            let nationCount = Int(try readU16())
            let anchorCount = Int(try readU16())
            guard o + cellCount * 2 <= payloadLen else { throw ParseError.truncated }
            var ownerMask = [Int8]()
            ownerMask.reserveCapacity(cellCount)
            for idx in o..<(o + cellCount) {
                ownerMask.append(Int8(bitPattern: bytes[idx]))
            }
            o += cellCount
            let popDensity = Array(bytes[o..<(o + cellCount)])
            o += cellCount
            var anchors = [StrategicAnchor]()
            anchors.reserveCapacity(anchorCount)
            for _ in 0..<anchorCount {
                let aName = try readShortString()
                let nIdx = try readI16()
                let roleRaw = try readU8()
                let role = AnchorRole(rawValue: roleRaw) ?? .hub
                let lon = try readF64()
                let lat = try readF64()
                anchors.append(StrategicAnchor(name: aName, nationIndex: nIdx, role: role, lon: lon, lat: lat))
            }
            scenarios.append(DecodedScenario(id: id, region: region, nationCount: nationCount, ownerMask: ownerMask, popDensity: popDensity, anchors: anchors))
        }

        var straits = [StraitCorridor]()
        straits.reserveCapacity(straitCount)
        for _ in 0..<straitCount {
            let id = try readShortString()
            let region = try readShortString()
            let name = try readShortString()
            let lonA = try readF64()
            let latA = try readF64()
            let lonB = try readF64()
            let latB = try readF64()
            let maxWidthKm = try readF32()
            let flags = try readU8()
            straits.append(StraitCorridor(
                id: id,
                region: region,
                name: name,
                lonA: lonA,
                latA: latA,
                lonB: lonB,
                latB: latB,
                maxWidthKm: maxWidthKm,
                navalBlockadeSensitive: (flags & 0x01) != 0,
                narrowBridgeable: (flags & 0x02) != 0
            ))
        }

        if o != payloadLen {
            throw ParseError.trailingBytes(payloadLen - o)
        }

        return LGG2Pack(
            version: version,
            cellCount: cellCount,
            basemaps: basemaps,
            scenarios: scenarios,
            straits: straits,
            sha256Hex: hexString(actualDigest)
        )
    }

    public static func encode(_ pack: LGG2Pack) -> Data {
        var out = [UInt8]()
        func appendU16(_ v: UInt16) {
            out.append(UInt8(v & 0xff))
            out.append(UInt8((v >> 8) & 0xff))
        }
        func appendU32(_ v: UInt32) {
            out.append(UInt8(v & 0xff))
            out.append(UInt8((v >> 8) & 0xff))
            out.append(UInt8((v >> 16) & 0xff))
            out.append(UInt8((v >> 24) & 0xff))
        }
        func appendF32(_ v: Float) { appendU32(v.bitPattern) }
        func appendF64(_ v: Double) {
            let b = v.bitPattern
            for i in 0..<8 { out.append(UInt8((b >> UInt64(i * 8)) & 0xff)) }
        }
        func appendShortString(_ s: String) {
            let utf8 = Array(s.utf8.prefix(255))
            out.append(UInt8(utf8.count))
            out.append(contentsOf: utf8)
        }

        out.append(contentsOf: [0x4C, 0x47, 0x47, 0x32]) // "LGG2"
        appendU32(pack.version)
        appendU32(UInt32(max(0, pack.cellCount)))
        appendU32(UInt32(pack.basemaps.count))
        appendU32(UInt32(pack.scenarios.count))
        appendU32(UInt32(pack.straits.count))

        for bm in pack.basemaps {
            appendShortString(bm.name)
            appendF64(bm.lonMin); appendF64(bm.lonMax)
            appendF64(bm.latMin); appendF64(bm.latMax)
            appendF64(bm.pad)
            out.append(contentsOf: bm.heights.prefix(pack.cellCount))
            if bm.heights.count < pack.cellCount {
                out.append(contentsOf: repeatElement(UInt8(0), count: pack.cellCount - bm.heights.count))
            }
        }

        for sc in pack.scenarios {
            appendShortString(sc.id)
            appendShortString(sc.region)
            appendU16(UInt16(max(0, min(65535, sc.nationCount))))
            appendU16(UInt16(max(0, min(65535, sc.anchors.count))))
            for i in 0..<pack.cellCount {
                let v = i < sc.ownerMask.count ? sc.ownerMask[i] : -1
                out.append(UInt8(bitPattern: v))
            }
            for i in 0..<pack.cellCount {
                out.append(i < sc.popDensity.count ? sc.popDensity[i] : 0)
            }
            for a in sc.anchors {
                appendShortString(a.name)
                appendU16(UInt16(bitPattern: a.nationIndex))
                out.append(a.role.rawValue)
                appendF64(a.lon); appendF64(a.lat)
            }
        }

        for st in pack.straits {
            appendShortString(st.id)
            appendShortString(st.region)
            appendShortString(st.name)
            appendF64(st.lonA); appendF64(st.latA)
            appendF64(st.lonB); appendF64(st.latB)
            appendF32(st.maxWidthKm)
            var flags: UInt8 = 0
            if st.navalBlockadeSensitive { flags |= 0x01 }
            if st.narrowBridgeable { flags |= 0x02 }
            out.append(flags)
        }

        let digest = sha256Bytes(out)
        out.append(contentsOf: digest)
        return Data(out)
    }
}
