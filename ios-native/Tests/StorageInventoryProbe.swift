import Foundation
@main enum InventoryChecks {
    static func main() throws {
        let fm=FileManager.default, base=URL(fileURLWithPath:fm.currentDirectoryPath).appendingPathComponent("inventory-"+UUID().uuidString)
        defer { try? fm.removeItem(at: base) }
        let docs=base.appendingPathComponent("Documents"), cache=base.appendingPathComponent("Caches"), hot=base.appendingPathComponent("Support/LieguojiHotPack")
        let art=base.appendingPathComponent("Support/SettlementDetail-v1")
        let roots=StorageInventory.Roots(documents:docs,caches:cache,hot:hot,settlements:art)
        @discardableResult func put(_ prefix:URL,_ suffix:String,_ data:Data) throws -> URL {
            let u=prefix.appendingPathComponent(suffix)
            try fm.createDirectory(at:u.deletingLastPathComponent(),withIntermediateDirectories:true)
            try data.write(to:u,options:.atomic)
            return u
        }
        let jpg=Data([255,216,255,0,0,0,0]+Array(repeating:UInt8(32),count:6482))
        let file=try put(cache,"ScenarioThumbs/v39_4_3_b342_w512_ffe5.jpg",jpg)
        let invalid=try put(cache,"ScenarioThumbs/v39_4_3_b342_w512_ffe4.jpg",Data("oops".utf8))
        try put(cache,"ScenarioSnapshots/v39_4_3_b342_china_1931_bf7374.lgs",Data("LGS1HELLO".utf8))
        try put(cache,"EventArtHD/wash_1.jpg",jpg)
        try put(hot,"HDMeshes/120k/edges120k.bin",Data("edge".utf8))
        try put(hot,"HDMeshes/120k/grid120k.bin",Data("grid".utf8))
        try put(hot,"HDMeshes/60k/doc60k.bin",Data("doc".utf8))
        try put(hot,"HDMeshes/120k/.grid120k.bin.part",Data("part".utf8))
        try put(hot,".rollback/HDMeshes/120k/grid120k.bin",Data("prevgrid".utf8))
        try put(cache,"Updates/lieguoji-v39.4.4-b343.ipa",Data("PKfile".utf8))
        try put(docs,"列国纪/工坊舆图/aa.json",Data(#"{"title":"江湖","id":"aa"}"#.utf8))
        try put(docs,"列国纪/工坊舆图/covers/aa_cover.jpg",jpg)
        let h=Data(#"{"title":"春秋","scenarioId":"aa","staticsHash":"feed","hasEmbeddedStatics":false}"#.utf8)
        var hdr=Data([0x4c,0x47,0x43,0x34,1,0,UInt8(h.count)])
        hdr.append(Data(repeating:0,count:31));hdr.append(h)
        let current=try put(docs,"列国纪/当前世界.lgj",hdr)
        try put(docs,"列国纪/当前世界.json",Data(#"{"title":"春秋"}"#.utf8))
        let geo=try put(docs,"WorldStatics/static_feed.lgc4",Data("map".utf8))
        try put(art,"a.mesh",Data("mesh".utf8))
        try put(art,"b.chunk",Data("chunk".utf8))
        let log=StorageInventory.scan(roots)
        print("ITEMS",log.entries.count, log.total,log.warnings)
        for item in log.entries { print(item.id, item.bytes, item.files.count, item.references, item.removable) }
        precondition(log.entries.filter { $0.section == .maps }.count == 5)
        precondition(log.entries.filter { $0.id.hasPrefix("trim:") && !$0.removable }.count == 2)
        precondition(log.entries.filter { $0.section == .cache && $0.removable }.count == 3)
        precondition(log.entries.first { $0.section == .scenarios }?.files.count == 2)
        precondition(log.entries.first { $0.section == .scenarios }?.references.count == 1)
        precondition(log.entries.first { $0.id.contains("static_feed") }?.references.count == 1)
        precondition(log.entries.first { $0.id.contains("mesh:120K") }?.files.count == 2)
        let item=log.entries.first { $0.files.first?.url == file }!
        let bad=log.entries.first { $0.files.first?.url == invalid }!
        _ = StorageInventory.removeCache(bad,roots:roots);precondition(fm.fileExists(atPath:invalid.path))
        let save=log.entries.first {$0.section == .saves}!
        _ = StorageInventory.removeCache(save,roots:roots);precondition(fm.fileExists(atPath:current.path))
        try Data([0,1]).write(to:file,options:.atomic)
        _ = StorageInventory.removeCache(item,roots:roots);precondition(fm.fileExists(atPath:file.path))
        let test=log.entries.first { $0.id.contains("wash_1") }!
        let clean=StorageInventory.removeCache(test,roots:roots)
        precondition(!fm.fileExists(atPath:test.files[0].url.path))
        precondition(fm.fileExists(atPath:geo.path))
        let at=Date(timeIntervalSince1970: 1_000_000)
        let before=log.footprint(at: at)!
        let encoded=try JSONEncoder().encode(before)
        let decoded=try JSONDecoder().decode(StorageInventory.Footprint.self,from:encoded)
        precondition(decoded.bytes.count == 7 && encoded.count < 1024 && !String(decoding: encoded, as: UTF8.self).contains("春秋"))
        precondition(log.total == log.entries.reduce(0) { $0 + $1.bytes })
        precondition(log.removable == log.entries.reduce(0) { $0 + $1.reclaimable })
        for section in StorageInventory.Section.allCases {
            precondition(log.size(section) == log.entries.filter { $0.section == section }.reduce(0) { $0 + $1.bytes })
        }
        try put(cache,"Updates/lieguoji-39.7.2-b371.ipa.part",Data(repeating:44,count:262144))
        for i in 0..<128 { try put(hot,"Audio/track\(i).dat",Data(repeating:1,count:512)) }
        let expanded = StorageInventory.scan(roots)
        precondition(expanded.entries.first { $0.id == "hot:Audio" }?.files.count == 128)
        let next=expanded.footprint(at:at.addingTimeInterval(2))!
        let changes=next.changes(since:decoded)
        precondition(changes.contains { $0.section == .updates && $0.delta > 0 })
        precondition(changes.contains { $0.section == .cache && $0.delta < 0 })
        precondition(changes.contains { $0.section == .hot && $0.delta > 0 })
        precondition(changes.reduce(0) { $0 + $1.delta } == expanded.total - log.total)
        precondition(before.changes(since: next).isEmpty && next.changes(since: next).isEmpty)
        print("PASS 7 categories, bounded footprint, 128 shared assets, growth, shrink, clock rollback")
        let missing=try put(docs,"列国纪/卷宗/aa.lgj",hdr)
        try fm.removeItem(at:geo)
        precondition(!StorageInventory.scan(roots).warnings.isEmpty)
        precondition(StorageInventory.scan(roots).footprint() == nil)
        precondition(fm.fileExists(atPath:missing.path))
        print("PASS")
    }
}
