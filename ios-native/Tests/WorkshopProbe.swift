// Compile with WorkshopArchive.swift, WorkshopInspection.swift, EditorJournal.swift and LieguojiCore.
import Foundation
#if canImport(LieguojiCore)
import LieguojiCore
#endif

private final class Meter: @unchecked Sendable {
    private let lock = NSLock()
    private(set) var builds = 0
    func renderKey(_ id: String) -> String {
        lock.lock(); defer { lock.unlock() }
        builds += 1
        return id
    }
}

@main enum WorkshopProbe {
    static func main() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let meter = Meter()
        let archive = WorkshopArchive(root: root, key: { id in
            id.utf8.map { String(format: "%02x", $0) }.joined()
        }, thumbnailKey: { meter.renderKey($0.id) })
        let nation = HistoricalNationSpec(id: "n1", name: "甲", shortName: "甲", color: "#808080", culture: "", religion: "",
                                          polity: "", style: "", capitalLon: 0, capitalLat: 0, capitalName: "都城",
                                          rulerName: "君主", rulerTitle: "王")
        func scenario(_ id: String) -> HistoricalScenario {
            HistoricalScenario(id: id, title: "样本", subtitle: "", region: .world, year: 1000,
                               eraName: "样本", description: "", nations: [nation])
        }
        let first = scenario("A甲")
        let legacy = root.appendingPathComponent("A.json")
        let cover = root.appendingPathComponent("covers/A_cover.jpg")
        try fm.createDirectory(at: cover.deletingLastPathComponent(), withIntermediateDirectories: true)
        let contents = try JSONEncoder().encode(first)
        try contents.write(to: legacy)
        try Data([1, 2, 3]).write(to: cover)
        let migrated = try archive.metadata(legacy)
        let migratedContent = try archive.load(migrated)
        precondition(migratedContent == first && !fm.fileExists(atPath: legacy.path))
        let bytes = try Data(contentsOf: archive.cover(first.id))
        let files = try fm.contentsOfDirectory(atPath: root.appendingPathComponent("legacy-backup").path)
        precondition(bytes == Data([1, 2, 3]) && files.count == 2)
        let prefix = String(repeating: "x", count: 64)
        for id in ["A乙", prefix + "甲", prefix + "乙"] + (0..<96).map({ "作品-\($0)" }) { try archive.save(scenario(id)) }
        _ = try archive.storeCover(Data([4, 5, 6]), id: "A乙")
        let baseline = meter.builds
        for _ in 0..<3 {
            let rows = try archive.files().map { try archive.metadata($0) }
            precondition(rows.count == 100 && Set(rows.map(\.id)).count == 100)
        }
        precondition(meter.builds == baseline)
        let old = try archive.metadata(archive.document("A乙"))
        var renamed = try archive.load(old)
        renamed.title = "改名后的真实标题"
        try archive.save(renamed)
        do { try archive.delete(old); fatalError("stale deletion") } catch {}
        try archive.delete(migrated)
        let after = try archive.load(archive.metadata(archive.document("A乙")))
        precondition(after == renamed && fm.fileExists(atPath: archive.cover(after.id).path))
        var invalid = after
        invalid.nations.append(nation)
        invalid.openingWars = [HistoricalWarSpec(attackerId: "n1", defenderId: "missing", casusBelli: "")]
        invalid.customHeightsBase64 = "invalid"
        let failed = WorkshopInspection(invalid)
        precondition(failed.errors.count >= 3 && !failed.warnings.isEmpty)
        var custom = after
        custom.region = .custom
        custom.nations[0].capitalLat = 98
        precondition(WorkshopInspection(custom).errors.isEmpty)
        custom.nations[0].capitalLat = -42
        let oldHeights = [UInt8](repeating: 44, count: 20_000)
        custom.customHeightsBase64 = Data(oldHeights).base64EncodedString()
        let normalized = WorkshopArchive.normalized(custom)
        precondition(WorkshopInspection(normalized).errors.isEmpty)
        precondition(HistoricalScenario.decodeHeights(normalized.customHeightsBase64 ?? "", expectedCount: oldHeights.count) == oldHeights)
        var chart = after
        chart.customOwnerGridW = 8
        chart.customOwnerGridH = 8
        var grid = [Int16](repeating: 0, count: 64)
        for i in 0..<8 { grid[i * 8 + 1] = -1 }
        chart.nations[0].anchors = [HistoricalAnchor(lon: 100, lat: 0, provinceName: "内陆港")]
        chart.customOwnerGridBase64 = HistoricalScenario.encodeOwnerGrid(grid)
        let checked = WorkshopInspection(chart)
        precondition(checked.errors.isEmpty && checked.warnings.count >= 2)
        let encoded = try JSONEncoder().encode(chart)
        let decoded = try JSONDecoder().decode(HistoricalScenario.self, from: encoded)
        precondition(decoded == chart)
        var owners = [Int](repeating: 0, count: 256), seeds = [0], selected = 0
        var history = [EditorNationPatch](), redo = [EditorNationPatch]()
        for i in 1...20 {
            let previous = owners, oldCities = seeds
            owners[i] = i
            seeds.append(i)
            history.append(EditorNationPatch(owners: .init(from: previous, to: owners), seeds: .init(from: oldCities, to: seeds), selected: selected))
            selected = i
        }
        let expected = owners, cities = seeds
        while let item = history.popLast() { redo.append(item.restore(owners: &owners, seeds: &seeds, selected: &selected)) }
        precondition(owners.allSatisfy { $0 == 0 } && seeds == [0])
        while let item = redo.popLast() { _ = item.restore(owners: &owners, seeds: &seeds, selected: &selected) }
        precondition(owners == expected && seeds == cities && selected == 20)
        let store = EditorDraftStore(root: root)
        let draft = EditorDraft(schema: 1, date: Date(), mesh: "256-321", seed: "x", template: "land",
                                heights: Data(repeating: 24, count: 256), provinces: 256, nations: 21,
                                provinceCells: nil, owners: owners, capitals: seeds, selected: selected, stage: 2,
                                region: .custom, scenario: nil)
        store.enqueue(draft) { fatalError("draft write") }
        let saved = await store.read(mesh: draft.mesh, count: 256)
        let wrongGrid = await store.read(mesh: draft.mesh, count: 257)
        precondition(saved?.owners == owners && saved?.capitals == seeds && wrongGrid == nil)
        let malformed = EditorDraft(schema: 1, date: Date(), mesh: draft.mesh, seed: "bad", template: "land",
                                    heights: draft.heights, provinces: 256, nations: 21, provinceCells: [0, 1],
                                    owners: [], capitals: [], selected: 0, stage: 0, region: .custom, scenario: nil)
        let rejected = CancellationFlag()
        store.enqueue(malformed) { rejected.cancel() }
        let intact = await store.read(mesh: draft.mesh, count: 256)
        precondition(rejected.isCancelled && intact?.owners == owners && intact?.seed == draft.seed)
        print("Workshop PASS: old JSON + cover backup, 100 unique IDs x 3 catalog scans, stable rename and isolated deletion")
        print("Editor PASS: 20 ownership/capital undo + redo, cold draft recovery and mesh refusal")
        print("Inspection PASS: invalid references, duplicate ruler, corrupt terrain, inland port, disconnected territory and portable scenario")
    }
}
