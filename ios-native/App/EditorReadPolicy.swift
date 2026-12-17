import Foundation

struct EditorReadPolicy: Sendable {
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
