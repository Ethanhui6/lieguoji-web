import Foundation

/// One UI selection can change army, fleet and group bindings together.
/// Publishing a fresh simulation snapshot retires any earlier queued read.
struct SelectionRefreshGate {
    struct Ticket: Equatable {
        let world: UUID
        let epoch: Int
        fileprivate let serial: UInt64
    }

    private var serial: UInt64 = 0
    private var pending: Ticket?

    mutating func request(world: UUID, epoch: Int) -> Ticket? {
        guard pending?.world != world || pending?.epoch != epoch else { return nil }
        serial &+= 1
        let ticket = Ticket(world: world, epoch: epoch, serial: serial)
        pending = ticket
        return ticket
    }

    mutating func consume(_ ticket: Ticket, world: UUID, epoch: Int) -> Bool {
        guard pending == ticket else { return false }
        pending = nil
        return world == ticket.world && epoch == ticket.epoch
    }

    mutating func invalidate() { pending = nil }
}
