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
        let full = EditorReadPolicy.matches(query: "   ", count: 100_000) { _ in
            preconditionFailure("the unfiltered sheet must not enumerate choices")
        }
        precondition(full == nil)
        let rows = ["中州", "河北道", "华州", "河东道", "河北道", "ABC"]
        let search = { (q: String) in EditorReadPolicy.matches(query: q, count: rows.count) { rows[$0] } }
        precondition(search("  河北 ") == [1,4] && search("abc") == [5] && search("新城") == [])
        print("PASS 100000 untouched choices, duplicate labels, original action indices and empty results")
        print("PASS 240 out-of-order labels, concurrent artwork and catalog, world, epoch and reset")
    }
}
