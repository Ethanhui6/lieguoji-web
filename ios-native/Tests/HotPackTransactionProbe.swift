// 从 ios-native/ 下运行。Apple 平台直接使用原子交换，Windows 测试命令另加 -D HOTPACK_FIXTURE。
// swiftc -parse-as-library App/HotPackTransaction.swift App/StorageInventory.swift Tests/HotPackTransactionProbe.swift -o /tmp/hotpack-probe && /tmp/hotpack-probe
import Foundation
@main struct Test {
    typealias TX = HotPackTransaction
    static func main() throws {
        let fm = FileManager.default
        let scratch = fm.temporaryDirectory.appendingPathComponent("lgj-test-\(UUID().uuidString)", isDirectory: true)
        let root = scratch.appendingPathComponent("Hot", isDirectory: true)
        func write(_ path: String, _ data: String) throws {
            let url = root.appendingPathComponent(path)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(data.utf8).write(to: url, options: .atomic)
        }
        func read(_ path: String) -> String? { try? String(contentsOf: root.appendingPathComponent(path), encoding: .utf8) }
        func verify(_ u: URL, _ hash: String) -> Bool { (try? String(contentsOf: u, encoding: .utf8)) == hash }
        let previous = TX.Mount(version: 1, tag:"prev", total:1, schema:1, modules:["hd":1])
        let next = TX.Mount(version: 2, tag:"new", total:2, schema:2, modules:["hd":2])
        let old = ["a/file":"a"]
        let changes = ["a/file":"b", "b/added":"new"]
        func install() throws {
            try TX.install(root: root, changes:changes, oldIndex:old, previous:previous, mount:next, verify:verify)
        }
        defer { try? fm.removeItem(at: scratch) }
        precondition(!TX.valid("../escape") && !TX.valid(".rollback/manifest") && !TX.valid("a//b") && !TX.valid("/x") && !TX.valid("installed-index.json"))
        try write("a/file","a")
        try write("keep/a","unchanged")
        try write(".staging/a/file","b")
        try write("other/.file.part","partial")
        do { try install(); fatalError("missing file") } catch {}
        precondition(read("a/file") == "a" && read(".staging/a/file") == "b" && !TX.hasBackup(root))
        try write(".staging/b/added","bad")
        do { try install(); fatalError("digest") } catch {}
        precondition(read("a/file") == "a" && !TX.hasBackup(root))
        try write(".staging/b/added","new")
        try install()
        precondition(read("a/file") == "b" && read("b/added") == "new" && read("keep/a") == "unchanged")
        precondition(read(".staging/a/file") == nil && read("other/.file.part") == "partial" && TX.hasBackup(root))
        precondition(TX.mounted(root) == next)
        let incoming = try TX.fillIfAbsent(Data("obsolete".utf8), root: root, path: "a/file")
        precondition(incoming == root.appendingPathComponent("a/file") && read("a/file") == "b")
        _ = try TX.fillIfAbsent(Data("cover".utf8), root: root, path: "Art/a.jpg")
        _ = try TX.fillIfAbsent(Data("stale".utf8), root: root, path: "Art/a.jpg")
        precondition(read("Art/a.jpg") == "cover")
        print("PASS late on-demand reply preserves installed and concurrent files")
        try write(".rollback/a/file","!")
        do { try TX.restore(root:root, verify:verify); fatalError("broken backup") } catch {}
        precondition(read("a/file") == "b" && TX.hasBackup(root))
        try write(".rollback/a/file","a")
        try TX.restore(root:root, verify:verify)
        precondition(read("a/file") == "a" && read("b/added") == nil && read("keep/a") == "unchanged")
        precondition(TX.mounted(root) == previous && !TX.hasBackup(root))
        let tiers = TX.tierPaths("60k").union(TX.tierPaths("120k"))
        var hashes = [String: String]()
        for path in tiers { try write(path, path); hashes[path] = path }
        let expected = hashes.mapValues { (size: Int64($0.utf8.count), hash: $0) }
        let missing = "HDMeshes/60k/doc60k.bin"
        let damaged = "HDMeshes/60k/grid60k.bin"
        let unindexed = "HDMeshes/60k/edges60k.bin"
        try fm.removeItem(at: root.appendingPathComponent(missing))
        try write(damaged, String(repeating: "x", count: damaged.utf8.count))
        let brokenIndex = hashes.filter { $0.key != unindexed }
        let needs = try TX.repairPaths(root: root, tier: "60K", index: brokenIndex, expected: expected, verify: verify)
        let other = try TX.repairPaths(root: root, tier: "120K", index: brokenIndex, expected: expected, verify: verify)
        precondition(needs == [missing, damaged, unindexed] && other.isEmpty)
        do {
            _ = try TX.repairPaths(root: root, tier: "60K", index: hashes,
                                   expected: expected.filter { $0.key != damaged }, verify: verify)
            fatalError("accepted incomplete tier manifest")
        } catch {}
        for path in needs { try write(".staging/" + path, path) }
        try TX.install(root: root, changes: hashes.filter { needs.contains($0.key) }, oldIndex: brokenIndex,
                       previous: previous, mount: next, verify: verify)
        let after = try TX.repairPaths(root: root, tier: "60k", index: hashes, expected: expected, verify: verify)
        precondition(after.isEmpty && read("Art/a.jpg") == "cover")
        print("PASS missing, equal-size corruption, lost index, sibling tier and selective recovery")
        var passes = 0
        do { try TX.removeTier(root:root, tier:"60k", hashes:hashes, mount:previous) { passes += 1; return passes < 2 }
            fatalError("live change") } catch {}
        precondition(tiers.allSatisfy { read($0) != nil })
        try TX.removeTier(root:root, tier:"60k", hashes:hashes, mount:previous) { true }
        precondition(TX.tierPaths("60k").allSatisfy { read($0) == nil } && TX.tierPaths("120k").allSatisfy { read($0) == $0 })
        precondition(read("keep/a") == "unchanged" && !fm.fileExists(atPath:TX.candidate(for: root).path))
        let folder = root.appendingPathComponent("ScenarioSnapshots")
        let schema = "v39_4_6_b345"
        func snapshot(_ key: String, _ age: Int, build: String = "v39_4_6_b345") throws -> URL {
            let file = "\(build)_test_\(key).lgs"
            try write("ScenarioSnapshots/" + file,"LGS1" + String(repeating: key, count: 400))
            let url = folder.appendingPathComponent(file)
            try fm.setAttributes([.modificationDate:Date(timeIntervalSinceNow: -Double(age))], ofItemAtPath: url.path)
            return url
        }
        let first = try snapshot("a", 1)
        let second = try snapshot("b", 2)
        let third = try snapshot("c", 3)
        let expired = try snapshot("d", 4, build:"v39_4_5_b344")
        try write("ScenarioSnapshots/manual.lgj","save")
        try write("ScenarioSnapshots/\(schema)_test_e.lgs","unrecognized")
        SnapshotDiskBudget.trim(folder, schema:schema, bytes:1_000_000, count:2)
        precondition(!fm.fileExists(atPath:expired.path) && !fm.fileExists(atPath:third.path))
        precondition(fm.fileExists(atPath:first.path) && fm.fileExists(atPath:second.path))
        guard let keep = StorageInventory.inspect(first, path:"a") else { fatalError("stat") }
        SnapshotDiskBudget.trim(folder, schema:schema, bytes:keep.allocated, count:12)
        precondition(fm.fileExists(atPath:first.path) && !fm.fileExists(atPath:second.path))
        precondition(read("ScenarioSnapshots/manual.lgj") == "save" && read("ScenarioSnapshots/\(schema)_test_e.lgs") == "unrecognized")
        print("PASS snapshot count, bytes, LRU, schema, unrelated and unknown file protection")
        print("PASS missing/corrupt, candidate install, rollback, stale reference, exact tier, paths, staging")
    }
}
