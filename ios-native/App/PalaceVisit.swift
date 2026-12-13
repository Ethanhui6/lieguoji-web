import Foundation
import LieguojiCore
#if canImport(CryptoKit)
import CryptoKit
#endif

/// One read-only view, bound to the save which owns it. No array offsets, active
/// tools, movement orders, account or device identifiers enter this record.
struct PalaceVisit: Codable, Equatable, Sendable {
    enum Subject: String, Codable, Sendable { case province, army, fleet }
    let x: Double
    let y: Double
    let scale: Double
    let heading: Double
    let pitch: Double
    let subject: Subject?
    let target: String?

    init(camera: MapCamera, subject: Subject? = nil, target: String? = nil) {
        x = camera.centerX
        y = camera.centerY
        scale = camera.scale
        heading = camera.heading
        pitch = camera.pitch
        if let subject, let target, !target.isEmpty, target.utf8.count <= 192 {
            self.subject = subject
            self.target = target
        } else {
            self.subject = nil
            self.target = nil
        }
    }

    func camera(width: Double, height: Double) -> MapCamera? {
        guard width.isFinite, height.isFinite, width > 0, height > 0,
              x.isFinite, y.isFinite, x >= -width, y >= -height, x <= 2 * width, y <= 2 * height,
              (0.000001...10000).contains(scale),
              (-Double.pi...Double.pi).contains(heading), (0...Double.pi / 4).contains(pitch),
              (target?.utf8.count ?? 0) <= 192 else { return nil }
        return MapCamera(centerX: x, centerY: y, scale: scale).oriented(heading: heading, pitch: pitch)
    }

    /// Look up by identity in this exact loaded map. Never allow a duplicate ID
    /// to silently point to the first of two places or the wrong live unit.
    static func uniqueIndex<T>(_ id: String, in items: [T], key: (T) -> String) -> Int? {
        guard !id.isEmpty else { return nil }
        var index: Int?
        for i in items.indices where key(items[i]) == id {
            guard index == nil else { return nil }
            index = i
        }
        return index
    }

    // A portable LGC4 includes the small visit in its extensible JSON header.
    // The engine reads the same header fields as before. Keep both compressed
    // blocks and their existing checksums byte-identical. LGC2 stays untouched.
    private static let visitKey = "lieguojiMapVisitV1"
    private struct Header {
        let end: Int
        let body: Int
        var fields: [String: Any]
    }

    private static func header(_ data: Data) -> Header? {
        guard data.startIndex == 0, data.count >= 38, SaveFormatV4.isLGC4(data),
              data[4] == SaveFormatV4.currentVersion else { return nil }
        func u32(_ offset: Int) -> Int {
            Int(data[offset]) | Int(data[offset + 1]) << 8 | Int(data[offset + 2]) << 16 | Int(data[offset + 3]) << 24
        }
        let end = 38 + u32(6)
        let body = end + u32(10)
        guard end <= 65_536, body <= data.count,
              body + u32(22) + u32(34) == data.count,
              let fields = (try? JSONSerialization.jsonObject(with: data[38..<end])) as? [String: Any] else { return nil }
        return Header(end: end, body: body, fields: fields)
    }

    static func attached(_ visit: Self?, to data: Data) -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let visit, var h = header(data),
              let bytes = try? encoder.encode(visit), bytes.count <= 1024,
              let old = try? SaveFormatV4.readHeaderOnly(data, includeThumbnail: false).header else { return data }
        h.fields[visitKey] = bytes.base64EncodedString()
        guard let json = try? JSONSerialization.data(withJSONObject: h.fields, options: [.sortedKeys]),
              json.count + 38 <= 65_536 else { return data }
        var updated = Data(data.prefix(38))
        var length = UInt32(json.count).littleEndian
        withUnsafeBytes(of: &length) { updated.replaceSubrange(6..<10, with: $0) }
        updated.append(json)
        updated.append(data[h.end...])
        guard let check = try? SaveFormatV4.readHeaderOnly(updated, includeThumbnail: false).header,
              check == old else { return data }
        return updated
    }

    static func embedded(in data: Data) -> Self? {
        guard let h = header(data), let text = h.fields[visitKey] as? String, text.utf8.count <= 1400,
              let bytes = Data(base64Encoded: text), bytes.count <= 1024 else { return nil }
        return try? JSONDecoder().decode(Self.self, from: bytes)
    }

    /// Count the world and view, not the instant a player tapped Upload or the
    /// JPEG made by the current device. A different save must get its own slot.
    static func identityPieces(_ data: Data) -> (Data, Int) {
        guard var h = header(data) else { return (Data(), 0) }
        for field in ["savedAtUnixMs", "hasThumbnail", "isAutosave"] { h.fields.removeValue(forKey: field) }
        guard let stable = try? JSONSerialization.data(withJSONObject: h.fields, options: [.sortedKeys]) else {
            return (Data(), 0)
        }
        return (stable, h.body)
    }

    #if canImport(CryptoKit)
    static func slotID(for data: Data) -> String {
        let (prefix, offset) = identityPieces(data)
        var hash = SHA256()
        hash.update(data: prefix)
        hash.update(data: data[offset...])
        return "visit-" + hash.finalize().prefix(20).map { String(format: "%02x", $0) }.joined()
    }
    #endif
}

enum PalaceRecovery: String, Equatable {
    case idle = "本机卷宗与备份"
    case interrupted = "上次恢复中断，请重新选择云档"
    case checking = "正在核对云端版本"
    case downloading = "正在下载云档"
    case validating = "正在核验存档与地图"
    case preserving = "正在保留本机副本"
    case opening = "正在展卷并核实世界"
    case opened = "已打开上次选择的世界"
    case failed = "恢复未完成，点此重试"

    var busy: Bool {
        switch self {
        case .checking, .downloading, .validating, .preserving, .opening: return true
        default: return false
        }
    }

    static let key = "archive.cloudRestoreInProgress"
    static var initial: Self { UserDefaults.standard.bool(forKey: key) ? .interrupted : .idle }
}
