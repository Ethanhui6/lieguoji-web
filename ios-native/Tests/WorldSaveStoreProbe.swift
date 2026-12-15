// swiftc -parse-as-library App/WorldSaveStore.swift Tests/WorldSaveStoreProbe.swift -o /tmp/world-probe && /tmp/world-probe
import Foundation
@main enum WorldSaveStoreProbe {
    static func main() throws {
        typealias Store = WorldSaveStore
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("world-probe-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let primary = root.appendingPathComponent("world.lgj")
        let backup = root.appendingPathComponent("backup.lgj")
        let card = root.appendingPathComponent("world.json")
        func load(_ url: URL) -> String { (try? String(contentsOf: url, encoding: .utf8)) ?? "" }
        func commit(_ s: String, ticket: UInt64? = nil, index: URL? = nil) throws {
            try Store.commit(Data(s.utf8), to: primary, index: (index ?? card, Data(("#" + s).utf8)),
                             backup: backup, ticket: ticket) { data in
                guard data.starts(with: Data("world".utf8)) else { throw Store.Failure.invalid }
            }
        }
        try commit("world-a")
        try commit("world-b")
        precondition(load(primary) == "world-b" && load(backup) == "world-a" && load(card) == "#world-b")
        do { try commit("bad"); fatalError("accepted damage") } catch {}
        precondition(load(primary) == "world-b" && load(backup) == "world-a")
        let obsolete = Store.nextTicket()
        let current = Store.nextTicket()
        do { try commit("world-obsolete", ticket: obsolete); fatalError("accepted obsolete") } catch {}
        precondition(load(primary) == "world-b")
        // A newer request can arrive while validating the *old* primary.
        // An outdated writer must leave the good backup and its index untouched.
        do {
            try Store.commit(Data("world-stale".utf8), to: primary, index: (card, Data("#stale".utf8)),
                             backup: backup, ticket: current) { data in
                if data == Data("world-b".utf8) { Store.nextTicket() }
            }
            fatalError("published obsolete backup")
        } catch Store.Failure.outdated {}
        precondition(load(primary) == "world-b" && load(backup) == "world-a" && load(card) == "#world-b")
        let blocked = root.appendingPathComponent("blocked")
        try FileManager.default.createDirectory(at: blocked, withIntermediateDirectories: true)
        do { try commit("world-c", ticket:Store.nextTicket(), index:blocked); fatalError("index failure not reported") } catch {}
        precondition(load(backup) == "world-b" && load(primary) == "world-c")
        try Data("corrupt".utf8).write(to: primary)
        try commit("world-d")
        precondition(load(primary) == "world-d" && load(backup) == "world-b")
        let orphanPaths = try FileManager.default.contentsOfDirectory(at: root.appendingPathComponent("卷宗"), includingPropertiesForKeys: nil)
        precondition(orphanPaths.count == 1 && load(orphanPaths[0]) == "corrupt")
        let a = Store.branchDirectory(in: root, id: UUID())
        let b = Store.branchDirectory(in: root, id: UUID())
        for i in 0..<15 {
            try Store.write(Data("a".utf8), to: a.appendingPathComponent("day-\(i).lgj"))
            try Store.write(Data("b".utf8), to: b.appendingPathComponent("day-\(i).lgj"))
        }
        precondition(a != b && load(a.appendingPathComponent("day-14.lgj")) == "a" && load(b.appendingPathComponent("day-14.lgj")) == "b")
        precondition(Store.checkpointName("day-4.lgj") && Store.checkpointName("day-14-\(UUID().uuidString).lgj"))
        precondition(!Store.checkpointName("../cover.lgj") && !Store.checkpointName("day-2/../file.lgj"))
        print("PASS readback, backup, invalid body, stale writer, failed index, orphan, same-seed branch separation")
    }
}
