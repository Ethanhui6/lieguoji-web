import Foundation

struct UpdateRoutePolicy: Sendable {
    private static let networkFailureThreshold = 2

    private let routes: [String]
    private var invalidRoutes: Set<String> = []
    private var exhaustedRoutes: Set<String> = []
    private var networkHistory: [String] = []
    private var fallbackUsed = false
    private var consecutiveNetworkFailures = 0

    private(set) var current: String?

    init(ordered: [String]) {
        var seen = Set<String>()
        var unique: [String] = []
        unique.reserveCapacity(ordered.count)
        for raw in ordered {
            let key = Self.normalize(raw)
            guard !key.isEmpty, seen.insert(key).inserted else { continue }
            unique.append(key)
        }
        routes = unique
        current = unique.first
    }

    mutating func succeeded(_ key: String) {
        guard Self.normalize(key) == current else { return }
        consecutiveNetworkFailures = 0
    }

    mutating func failed(_ key: String, invalidResponse: Bool) {
        let normalized = Self.normalize(key)
        if invalidResponse, routes.contains(normalized) {
            invalidRoutes.insert(normalized)
        }
        guard normalized == current else { return }
        if invalidResponse {
            switchRoute(after: normalized, wasInvalid: true)
            return
        }
        consecutiveNetworkFailures += 1
        guard consecutiveNetworkFailures >= Self.networkFailureThreshold else { return }
        switchRoute(after: normalized, wasInvalid: false)
    }

    private mutating func switchRoute(after key: String, wasInvalid: Bool) {
        consecutiveNetworkFailures = 0
        if !wasInvalid {
            exhaustedRoutes.insert(key)
            networkHistory.append(key)
        }
        if let next = routes.first(where: {
            $0 != key && !invalidRoutes.contains($0) && !exhaustedRoutes.contains($0)
        }) {
            current = next
            return
        }
        if !fallbackUsed,
           let previous = networkHistory.last(where: { $0 != key && !invalidRoutes.contains($0) }) {
            fallbackUsed = true
            consecutiveNetworkFailures = Self.networkFailureThreshold - 1
            current = previous
            return
        }
        current = nil
    }

    private static func normalize(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
