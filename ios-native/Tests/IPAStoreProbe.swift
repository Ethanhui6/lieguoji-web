import Foundation
@main struct IPATests {
    static func main() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let names = ["lieguoji-39.4.4-b343.ipa","lieguoji-39.5.3-b352.ipa","lieguoji-39.5.3-b352.ipa.part","player.ipa","save.lgj","lieguoji-39.4.4-b0343.ipa","lieguoji-39.4.4-b301.ipa.part.json"]
        for n in names { try Data([1,2,3]).write(to:root.appendingPathComponent(n)) }
        let entries = IPAStore.list(in: root)
        precondition(entries.count == 3, "unexpected entries \(entries)")
        let old = entries.first(where: { $0.build == 343 })!
        let next = entries.first(where: { $0.build == 352 && !$0.partial })!
        let part = entries.first(where: { $0.partial })!
        func can(_ item: IPAStore.Entry, _ build: Int = 343, _ h: Int = 0, _ busy: Bool = false, _ share: URL? = nil) -> Bool {
            IPAStore.eligible(item, build: build, now: item.modified.addingTimeInterval(TimeInterval(h*3600)), busy: busy, sharing: share)
        }
        precondition(!can(old,342) && can(old) && !can(next))
        precondition(!can(old,343,0,true) && !can(old,343,0,false,old.url))
        precondition(!can(part,352,167) && can(part,343,168) && !can(part,343,169,true))
        precondition(!can(part,343,-1))
        precondition(!IPAStore.validName("../lieguoji-1.2.3-b343.ipa"))
        precondition(IPAStore.entry(at: old.url, in: root)?.id == old.id)
        precondition(IPAStore.entry(at: old.url, in: root.deletingLastPathComponent()) == nil)
        precondition(IPAStore.entry(at: root.appendingPathComponent("player.ipa"), in: root) == nil)
        try IPAStore.remove(old,in:root)
        precondition(IPAStore.entry(at: old.url, in: root) == nil)
        precondition(!fm.fileExists(atPath:old.url.path))
        precondition(fm.fileExists(atPath:next.url.path) && fm.fileExists(atPath:part.url.path))
        precondition((try? IPAStore.remove(old,in:root)) == nil)
        try Data([1,2,3,4,5]).write(to:part.url)
        precondition((try? IPAStore.remove(part,in:root)) == nil)
        try Data([0]).write(to:part.url.appendingPathExtension("json"))
        let latest = IPAStore.list(in:root).first(where: { $0.partial })!
        try IPAStore.remove(latest,in:root)
        precondition(!fm.fileExists(atPath:part.url.appendingPathExtension("json").path))
        for name in names.dropFirst(3) { precondition(fm.fileExists(atPath:root.appendingPathComponent(name).path)) }
        print("PASS old/current/future build, sharing, active writer, 167h/168h, clock rollback, malformed paths, repeat cleanup, changed file, sidecar and unrelated files")
    }
}
