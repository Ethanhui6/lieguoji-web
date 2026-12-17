import Foundation

enum EventEvidenceFormatter {
    struct Line: Equatable {
        let title: String
        let detail: String
    }

    static func lines(
        trigger: String?,
        firstDelay: String?,
        latestBlock: String?,
        recovery: String?
    ) -> [Line] {
        var seen = Set<String>()
        if let firstDelayDetail = normalized(firstDelay) {
            seen.insert(firstDelayDetail)
        }

        let entries: [(title: String, raw: String?)] = [
            ("最近一次暂缓", latestBlock),
            ("恢复经过", recovery),
            ("触发依据", trigger),
        ]

        var result: [Line] = []
        result.reserveCapacity(entries.count)

        for entry in entries {
            guard let detail = normalized(entry.raw),
                  seen.insert(detail).inserted else {
                continue
            }
            result.append(Line(title: entry.title, detail: detail))
        }

        return result
    }

    /// 引擎只用带空格的间隔号连接证据。人名中的「·」属于原文。
    static func detailLines(for line: Line) -> [String] {
        guard line.title == "触发依据" else { return [line.detail] }
        let parts = line.detail.components(separatedBy: " · ").compactMap(normalized)
        guard let head = parts.first else { return [] }
        let hasDate = head == "开局" || (head.hasPrefix("第") && head.hasSuffix("日"))
        return parts.count > (hasDate ? 3 : 2) ? parts : [line.detail]
    }

    private static func normalized(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }
}
