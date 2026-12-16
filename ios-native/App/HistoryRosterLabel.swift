import Foundation

public enum HistoryRosterLabel {
    public static let maxReasonableAge: Double = 130

    private enum Evidence {
        case recorded, year, estimated, unknown, collective, simulation
        init(_ raw: String?) {
            guard let key = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
                  !key.isEmpty else { self = .recorded; return }
            switch key {
            case "recorded": self = .recorded
            case "simulation": self = .simulation
            case "year": self = .year
            case "estimated": self = .estimated
            case "unknown": self = .unknown
            case "collective": self = .collective
            default: self = .unknown
            }
        }
    }

    public static func age(_ value: Double, evidence: String?) -> String {
        let kind = Evidence(evidence)
        if kind == .collective { return "集体执政" }
        guard kind != .unknown, value.isFinite, value >= 0, value <= maxReasonableAge else {
            return "生年待考"
        }
        let years = Int(value.rounded(.down))
        if kind == .simulation { return "局内\(years)岁" }
        return kind == .recorded ? "\(years)岁" : "约\(years)岁"
    }

    public static func caption(_ evidence: String?) -> String? {
        switch Evidence(evidence) {
        case .recorded: return nil
        case .simulation: return "名册只提供推演年龄，生年尚未核实。"
        case .year: return "仅载生年未详月日，局内年龄仅作推演参数。"
        case .estimated: return "生年为史料估算，局内年龄仅作推演参数。"
        case .unknown: return "生年尚未核实。下方年龄只用于本局推演。"
        case .collective: return "本局用一个席位代表多位执政者，年龄仅用于推演。"
        }
    }
}
