import Foundation
import LieguojiCore

/// Only the current local slot can label Continue. Never borrow a backup,
/// stale JSON card or another archive. Opening still verifies the full body.
struct TitleSavePreview: Equatable, Sendable {
    let title: String
    let dateText: String

    static func load(primary: URL) async -> Self? {
        guard !Task.isCancelled else { return nil }
        let reader = Task.detached(priority: .utility) { read(primary) }
        let result = await withTaskCancellationHandler {
            await reader.value
        } onCancel: {
            reader.cancel()
        }
        return Task.isCancelled ? nil : result
    }

    private static func localFile(_ url: URL) -> StorageInventory.File? {
        guard url.isFileURL,
              let file = StorageInventory.inspect(url, path: url.lastPathComponent),
              file.size > 0 else { return nil }
        #if canImport(Darwin)
        if FileManager.default.isUbiquitousItem(at: url) {
            guard let state = try? url.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey]),
                  state.ubiquitousItemDownloadingStatus == .current else { return nil }
        }
        #endif
        return file
    }

    private static func read(_ primary: URL) -> Self? {
        guard !Task.isCancelled, let before = localFile(primary),
              let handle = try? FileHandle(forReadingFrom: primary) else { return nil }
        defer { try? handle.close() }
        // LGC4 v1. Only the 38-byte directory and bounded JSON are needed.
        // Skip even the thumbnail, which readHeaderOnly would require in memory.
        guard let bytes = try? handle.read(upToCount: 38), bytes.count == 38,
              SaveFormatV4.isLGC4(bytes), bytes[4] == SaveFormatV4.currentVersion else { return nil }
        func size(_ offset: Int) -> Int {
            bytes.withUnsafeBytes { Int(UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self))) }
        }
        let flags = bytes[5], length = size(6), thumbnail = size(10), dynamic = size(22), terrain = size(34)
        guard (1...65_498).contains(length), dynamic > 0, flags & 0xf0 == 0,
              38 + length + thumbnail + dynamic + terrain == before.size,
              (flags & 0x08 != 0) == (thumbnail > 0), (flags & 0x02 != 0) == (terrain > 0),
              terrain > 0 || flags & 0x04 == 0, !Task.isCancelled,
              let raw = try? handle.read(upToCount: length), raw.count == length,
              let header = try? JSONDecoder().decode(SaveFormatV4.SaveHeader.self, from: raw),
              header.hasThumbnail == (thumbnail > 0), header.hasEmbeddedStatics == (terrain > 0),
              !header.worldId.isEmpty, !header.staticsHash.isEmpty, header.day >= 0 else { return nil }
        if !header.hasEmbeddedStatics {
            guard let map = WorldSaveCodec.staticURL(header.staticsHash), localFile(map) != nil else { return nil }
        }
        let title = header.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let date = header.dateText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, !date.isEmpty, title != header.scenarioId,
              title.utf8.count <= 512, date.utf8.count <= 512,
              !Task.isCancelled, localFile(primary) == before else { return nil }
        return Self(title: title, dateText: date)
    }
}
