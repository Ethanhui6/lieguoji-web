// Link LieguojiCore, StorageInventory, WorldSaveStore, WorldSaveCodec and TitleSavePreview.
// Only generates and reads temporary synthetic slots. An optional argument selects the scratch parent.
import Foundation
import LieguojiCore

@main enum TitleSavePreview796Probe {
    static func main() async throws {
        let fm = FileManager.default
        let parent = CommandLine.arguments.dropFirst().first.map { URL(fileURLWithPath: $0, isDirectory: true) }
            ?? fm.temporaryDirectory
        let root = parent.appendingPathComponent("preview-" + UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }
        let slot = root.appendingPathComponent("当前世界.lgj")
        let title = "郑之世", date = "公元前770年8月12日"
        let expected = TitleSavePreview(title: title, dateText: date)
        func make(_ name: String, _ calendar: String, id: String = "郑", scenario: String = "",
                  embedded: Bool = true, image: Int = 0) throws -> Data {
            let header = SaveFormatV4.SaveHeader(worldId: id, title: name, scenarioId: scenario,
                dateText: calendar, staticsHash: embedded ? "abc123" : "invalid/path",
                day: 37, nationCount: 8, provinceCount: 80, armyCount: 12, fleetCount: 0)
            return try SaveFormatV4.encode(header: header, dynamicPayload: Data("synthetic".utf8),
                staticsPayload: embedded ? Data("test terrain".utf8) : nil,
                thumbnail: image > 0 ? Data(repeating: 1, count: image) : nil)
        }
        func check(_ bytes: Data?, _ value: TitleSavePreview?, line: UInt = #line) async throws {
            if let bytes { try bytes.write(to: slot, options: .atomic) }
            let actual = await TitleSavePreview.load(primary: slot)
            precondition(actual == value, "Mismatch on line \(line)")
        }

        let ok = try make(title, date)
        try make("上局备份", "1352年1月1日").write(to: root.appendingPathComponent("current.lgj.bak"))
        try Data(#"{"title":"旧卡","date":"另一天下"}"#.utf8).write(to: slot.deletingPathExtension().appendingPathExtension("json"))
        try await check(nil, nil)
        try await check(Data(), nil)
        try await check(Data("LGC2 old".utf8), nil)
        try await check(ok, expected)
        try await check(make("  郑之世 ", date, image: 1_048_576), expected)
        let oversized = await TitleSavePreview.load(primary: slot, includeMiniature: true)
        precondition(oversized == expected)
        try await check(make(title, date, image: 16_384), expected)
        let illustrated = await TitleSavePreview.load(primary: slot, includeMiniature: true)
        precondition(illustrated?.miniature == Data(repeating: 1, count: 16_384))
        try await check(ok, expected)
        let plain = await TitleSavePreview.load(primary: slot, includeMiniature: true)
        precondition(plain == expected)
        try await check(make("Royaume de France", "le 2 mai 1519"),
                        TitleSavePreview(title: "Royaume de France", dateText: "le 2 mai 1519"))
        try await check(make(" ", date), nil)
        try await check(make(title, ""), nil)
        try await check(make(title, date, id: ""), nil)
        try await check(make("internal_id", date, scenario: "internal_id"), nil)
        try await check(make(title, date, embedded: false), nil)
        try await check(make(String(repeating: "文", count: 24_000), date), nil)
        try await check(make(String(repeating: "文", count: 200), date), nil)
        for n in [0, 5, 37, 38, ok.count - 1] {
            try await check(ok.prefix(n), nil)
        }
        for index in [0, 4, 5, 6, 10, 22, 34, 38] {
            var broken = ok
            broken[index] ^= 0xff
            try await check(broken, nil)
        }
        try await check(ok + Data([0]), nil)
        try await check(ok, expected)
        let cancelled = await Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return await TitleSavePreview.load(primary: slot)
        }.value
        precondition(cancelled == nil)
        try await check(make("隋之世", "开皇九年正月", id: "隋"),
                        TitleSavePreview(title: "隋之世", dateText: "开皇九年正月"))
        print("PASS title header, changed worlds, locale, large thumbnail, stale card, backup, cancellation and malformed slots")
    }
}
