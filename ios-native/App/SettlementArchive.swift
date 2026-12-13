import Foundation
#if canImport(CryptoKit)
import CryptoKit
#endif

/// Only decorative geometry. No rules, text, material scripts, or map data.
struct SettlementEdition: Decodable, Identifiable, Sendable {
    struct Part: Decodable, Sendable {
        let shape: Int
        let quads: Int
    }
    let id, name, subtitle, sha256: String
    let parts: [Part]
    let pieces: [String]
    static let block = 32_768
    var size: Int { parts.reduce(0) { $0 + $1.quads * 27 } }
    var revision: String { id + "-" + sha256 }
    var valid: Bool {
        func hex(_ x: String) -> Bool {
            x.utf8.count == 64 && x.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
        }
        return ["east","west","courts","modern"].contains(id) && hex(sha256)
            && (1...19).contains(parts.count) && parts.allSatisfy {
                ((0...15).contains($0.shape) || (60...62).contains($0.shape)) && (1...25000).contains($0.quads)
            } && Set(parts.map(\.shape)).count == parts.count
            && pieces.count == (size + Self.block - 1) / Self.block && pieces.allSatisfy(hex)
    }
    static func read(_ data: Data) throws -> [Self] {
        let list = try JSONDecoder().decode([Self].self, from: data)
        let shapes = list.flatMap { $0.parts.map(\.shape) }
        guard !list.isEmpty, list.allSatisfy(\.valid), Set(list.map(\.id)).count == list.count,
              Set(shapes).count == shapes.count else { throw SettlementArchive.Fault.invalid }
        return list
    }
    static let catalog: [Self] = {
        guard let u = Bundle.main.url(forResource:"settlement-detail",withExtension:"json",subdirectory:"Catalog"),
              let data = try? Data(contentsOf:u) else { return [] }
        return (try? read(data)) ?? []
    }()
    func length(_ index: Int) -> Int { min(Self.block, size - index * Self.block) }
    func geometry(_ bytes: Data, shape: Int) -> Data? {
        guard size == bytes.count, let pos = parts.firstIndex(where: { $0.shape == shape }) else { return nil }
        let offset = parts.prefix(pos).reduce(0) { $0 + $1.quads * 27 }
        var result = [SIMD4<Float>]()
        result.reserveCapacity(parts[pos].quads * 12)
        bytes.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            for index in 0..<parts[pos].quads {
                let start = offset + index * 27
                let tint = SIMD4(Float(raw[start+24])/255,Float(raw[start+25])/255,Float(raw[start+26])/255,0)
                for v in [0,1,2,0,2,3] {
                    let i = start + v * 6
                    func value(_ j: Int) -> Float {
                        Float(Int16(littleEndian:raw.loadUnaligned(fromByteOffset:j,as:Int16.self))) / 4096
                    }
                    result.append(SIMD4(value(i),value(i+2),value(i+4),0))
                    result.append(tint)
                }
            }
        }
        return result.withUnsafeBytes { Data($0) }
    }
}

/// One actor owns disk writes. Each URL is a complete content-addressed object.
/// A mirror that ignores Range cannot cause two revisions to be spliced.
struct SettlementArchive: Sendable {
    enum Fault: LocalizedError {
        case invalid, space, changed
        var errorDescription: String? {
            switch self {
            case .invalid: return "建筑资源校验失败，保留已核对的部分。请重试。"
            case .space: return "空间不足，清理后可以继续。基础城镇仍可使用。"
            case .changed: return "资源暂不可用，请检查连接后继续。"
            }
        }
    }
    struct Status: Sendable {
        let installed: Bool
        let complete: Int
        let allocated: Int64
        let lastWrite: Date?
    }
    static let retention: TimeInterval = 7 * 24 * 3600
    let root: URL
    let digest: @Sendable (Data) -> String
    #if canImport(CryptoKit)
    static let live = SettlementArchive(root: FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
        .appendingPathComponent("SettlementDetail-v1",isDirectory:true)) { data in
        SHA256.hash(data:data).map { String(format:"%02x",$0) }.joined()
    }
    #endif
    func target(_ e: SettlementEdition) -> URL { root.appendingPathComponent(e.revision+".mesh") }
    func part(_ e: SettlementEdition, _ i: Int) -> URL {
        root.appendingPathComponent(e.revision+"-\(i).chunk")
    }
    private func read(_ url: URL, _ size: Int, _ sha: String) -> Data? {
        guard let a = try? FileManager.default.attributesOfItem(atPath:url.path),
              a[.type] as? FileAttributeType == .typeRegular, (a[.size] as? NSNumber)?.intValue == size,
              let data = try? Data(contentsOf:url), data.count == size, digest(data) == sha else { return nil }
        return data
    }
    func installed(_ e: SettlementEdition) -> Data? { read(target(e),e.size,e.sha256) }
    func verified(_ e: SettlementEdition, _ i: Int) -> Data? { read(part(e,i),e.length(i),e.pieces[i]) }
    func status(_ e: SettlementEdition) -> Status {
        var bytes: Int64 = 0, saved = 0
        var last: Date?
        let full = installed(e) != nil
        for i in -1..<e.pieces.count {
            let url = i < 0 ? target(e) : part(e,i)
            guard let v = try? url.resourceValues(forKeys:[.isRegularFileKey,.totalFileAllocatedSizeKey,.fileSizeKey,.contentModificationDateKey]),
                  v.isRegularFile == true else { continue }
            bytes += Int64(v.totalFileAllocatedSize ?? v.fileSize ?? 0)
            if i >= 0 {
                if let t = v.contentModificationDate { last = max(last ?? t,t) }
                if verified(e,i) != nil { saved += e.length(i) }
            }
        }
        return Status(installed:full,complete:full ? e.size : saved,allocated:bytes,lastWrite:last)
    }
    func prepare(_ e: SettlementEdition, available: Int64?) throws {
        guard e.valid else { throw Fault.invalid }
        let missing = e.size - status(e).complete
        if let available, available < Int64(missing + e.size + 131072) { throw Fault.space }
        var folder = root
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        #if os(iOS)
        var policy = URLResourceValues()
        policy.isExcludedFromBackup = true
        try folder.setResourceValues(policy)
        #endif
    }
    func save(_ data: Data, for e: SettlementEdition, at index: Int) throws {
        guard e.pieces.indices.contains(index), data.count == e.length(index),
              digest(data) == e.pieces[index] else { throw Fault.invalid }
        try data.write(to:part(e,index),options:.atomic)
    }
    func commit(_ e: SettlementEdition) throws {
        var result = Data()
        for i in e.pieces.indices {
            guard let block = verified(e,i) else { throw Fault.invalid }
            result.append(block)
        }
        guard result.count == e.size, digest(result) == e.sha256 else { throw Fault.invalid }
        try result.write(to:target(e),options:.atomic)
        try? discard(e,includingInstalled:false)
    }
    func discard(_ e: SettlementEdition, includingInstalled: Bool) throws {
        let files = e.pieces.indices.map { part(e,$0) } + (includingInstalled ? [target(e)] : [])
        for url in files where FileManager.default.fileExists(atPath:url.path) {
            try FileManager.default.removeItem(at:url)
        }
    }
    func expire(_ e: SettlementEdition, now: Date) throws {
        let record = status(e)
        if record.installed || (record.lastWrite.map { now.timeIntervalSince($0) >= Self.retention } ?? false) {
            try discard(e,includingInstalled:false)
        }
    }
}
