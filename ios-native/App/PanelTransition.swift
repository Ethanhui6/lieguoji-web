import Observation

/// Shared by the portrait drawer and landscape panel. Only the destination
/// defers secondary content. An outgoing page keeps its existing layout.
@Observable final class PanelTransition {
    private var destination: String?
    @ObservationIgnored private var serial: UInt64 = 0

    func begin(_ id: String) -> UInt64 {
        serial &+= 1
        destination = id
        return serial
    }

    func finish(_ ticket: UInt64) {
        guard serial == ticket else { return }
        destination = nil
    }

    func cancel() {
        serial &+= 1
        destination = nil
    }

    func settled(_ id: String) -> Bool {
        destination != id
    }
}
