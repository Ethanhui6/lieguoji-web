import Foundation

/// Fixture hashes are verified by verify.py. The cross-platform runner can
/// then map known byte sequences to hashes even on hosts without CryptoKit.
private struct Fingerprints: Sendable {
    let table: [Data:String]
    func get(_ data: Data) -> String { table[data] ?? "bad" }
}
@main enum SettlementArchiveProbe {
    static func main() throws {
        let repo = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
        let catalog = try Data(contentsOf:repo.appendingPathComponent("ios-native/Resources/Catalog/settlement-detail.json"))
        let editions = try SettlementEdition.read(catalog)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        defer { try? FileManager.default.removeItem(at:folder) }
        var files: [Data:String] = [:]
        func fetch(_ hash:String) throws -> Data {
            try Data(contentsOf:repo.appendingPathComponent("asset-pipeline/settlement/v1/"+hash+".bin"))
        }
        for e in editions {
            var complete = Data()
            for hash in e.pieces {
                let data = try fetch(hash)
                complete.append(data)
                files[data] = hash
            }
            files[complete] = e.sha256
        }
        let index = Fingerprints(table:files)
        func open() -> SettlementArchive { SettlementArchive(root:folder, digest:{ index.get($0) }) }
        var quads = 0
        for e in editions {
            let disk = open()
            do { try disk.prepare(e,available:0); preconditionFailure() } catch SettlementArchive.Fault.space {}
            try disk.prepare(e,available:1_000_000)
            let corrupt = Data(repeating:0,count:e.length(0))
            do { try disk.save(corrupt,for:e,at:0); preconditionFailure() } catch SettlementArchive.Fault.invalid {}
            do { try disk.commit(e); preconditionFailure() } catch SettlementArchive.Fault.invalid {}
            var expected = 0
            for i in e.pieces.indices {
                try open().save(fetch(e.pieces[i]),for:e,at:i)
                expected += e.length(i)
                precondition(open().status(e).complete == expected && open().installed(e) == nil)
                precondition(e.pieces.indices.filter { open().verified(e,$0) == nil }.count == e.pieces.count-i-1)
            }
            try disk.commit(e)
            guard let full = open().installed(e) else { preconditionFailure() }
            for p in e.parts {
                let mesh = e.geometry(full,shape:p.shape)!
                precondition(mesh.count == p.quads * 6 * 32)
                mesh.withUnsafeBytes { raw in
                    for f in raw.bindMemory(to:Float.self) { precondition(f.isFinite && abs(f) <= 8.0) }
                }
                quads += p.quads
            }
            try corrupt.write(to:disk.part(e,0))
            do { try disk.commit(e); preconditionFailure() } catch SettlementArchive.Fault.invalid {}
            precondition(open().installed(e) == full)
        }
        let sample = editions[0], disk = open()
        try disk.discard(sample, includingInstalled:true)
        try disk.save(fetch(sample.pieces[0]),for:sample,at:0)
        let time = disk.status(sample).lastWrite!
        try disk.expire(sample,now:time.addingTimeInterval(SettlementArchive.retention-1))
        precondition(disk.status(sample).complete > 0)
        try disk.expire(sample,now:time.addingTimeInterval(SettlementArchive.retention))
        precondition(disk.status(sample).complete == 0)
        precondition(editions.dropFirst().allSatisfy { open().installed($0) != nil })
        print("PASS",editions.count,"packs",quads,"quads, interrupted transfer, corrupt and incomplete pieces, fallback, space, expiry, isolated removal")
    }
}
