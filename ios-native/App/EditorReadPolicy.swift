import Foundation

struct EditorReadPolicy: Sendable {
    /// No search means the view can use the original range without visiting the list.
    /// A filtered row still invokes the action at its original index, including duplicates.
    static func matches(query: String, count: Int, label: (Int) -> String) -> [Int]? {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        return (0..<count).filter { label($0).localizedCaseInsensitiveContains(text) }
    }

    enum Part: Hashable, Sendable {
        case labels
        case artwork
        case catalog
    }

    struct Ticket: Equatable, Sendable {
        let world: UUID
        let epoch: Int
        let part: Part
        let serial: UInt64
    }

    private var nextSerial: UInt64 = 0
    private var latestTickets: [Part: Ticket] = [:]

    init() {}

    mutating func begin(_ part: Part, world: UUID, epoch: Int) -> Ticket {
        nextSerial += 1
        let ticket = Ticket(
            world: world,
            epoch: epoch,
            part: part,
            serial: nextSerial
        )
        latestTickets[part] = ticket
        return ticket
    }

    func accepts(_ ticket: Ticket, world: UUID, epoch: Int) -> Bool {
        guard ticket.world == world, ticket.epoch == epoch else {
            return false
        }
        return latestTickets[ticket.part] == ticket
    }

    mutating func reset() {
        latestTickets.removeAll()
    }
}
