import Foundation

@main
enum EditorRead717Probe {
    static func main() async {
        var reads = EditorReadPolicy()
        let a = UUID(), b = UUID()
        let art = reads.begin(.artwork, world: a, epoch: 4)
        let catalog = reads.begin(.catalog, world: a, epoch: 4)
        var label = reads.begin(.labels, world: a, epoch: 4)
        for _ in 0..<240 {
            let old = label
            label = reads.begin(.labels, world: a, epoch: 4)
            precondition(!reads.accepts(old, world: a, epoch: 4))
            precondition(reads.accepts(label, world: a, epoch: 4))
            precondition(reads.accepts(art, world: a, epoch: 4))
            precondition(reads.accepts(catalog, world: a, epoch: 4))
        }
        for ticket in [art, label, catalog] {
            precondition(!reads.accepts(ticket, world: a, epoch: 5))
            precondition(!reads.accepts(ticket, world: b, epoch: 4))
        }
        reads.reset()
        for ticket in [art, label, catalog] {
            let fresh = reads.begin(ticket.part, world: a, epoch: 4)
            precondition(!reads.accepts(ticket, world: a, epoch: 4))
            precondition(reads.accepts(fresh, world: a, epoch: 4))
        }
        print("PASS 240 out-of-order labels, concurrent artwork and catalog, world, epoch and reset")
    }
}
