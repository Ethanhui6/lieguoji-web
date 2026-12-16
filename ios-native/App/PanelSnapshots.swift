import Foundation

/// For immutable panel responses only. The engine still decides freshness on
/// every request, including remote play. Equal bytes and the same concrete
/// type can share the decoded value. No dates or approximate keys are used.
actor PanelSnapshots {
    private struct Entry {
        let type: ObjectIdentifier
        let data: Data
        let value: Any
    }

    private var recent: [Entry] = []
    private var bytes = 0
    private let byteLimit = 768 * 1024
    private let itemLimit = 12

    /// Decode on this actor. Simultaneous reads of the same engine reply
    /// become one decode, and a cancelled waiter cannot cancel another panel.
    func read<Value: Decodable>(_ type: Value.Type, data: Data) -> Value? {
        guard !Task.isCancelled else { return nil }
        let key = ObjectIdentifier(type)
        if let index = recent.lastIndex(where: { $0.type == key && $0.data == data }) {
            let entry = recent.remove(at: index)
            recent.append(entry)
            return entry.value as? Value
        }
        guard let result = try? JSONDecoder().decode(type, from: data), !Task.isCancelled else { return nil }
        guard data.count <= byteLimit / 3 else { return result }
        while recent.count >= itemLimit || bytes + data.count > byteLimit {
            bytes -= recent.removeFirst().data.count
        }
        recent.append(Entry(type: key, data: data, value: result))
        bytes += data.count
        return result
    }
}
