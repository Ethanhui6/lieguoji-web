import Foundation
@testable import LieguojiCore

/// Exercise the real packet reader. Pending choices do not carry AI weights.
@main enum DecisionContext661Probe {
    static func main() {
        for id in ["v39_vc_01_queen_victoria", "v642_vc_alexander", "cb1962_sino_indian_border"] {
            guard let spec = HistoricalEvents.eventById[id] else { fatalError("missing \(id)") }
            let run = JS.object(), packet = JS.object()
            run.regimes = JS.object()
            run.regimes.pendingEvent = packet
            packet.id = JS(id)
            packet.title = JS(spec.title)
            packet.body = JS(spec.body)
            packet.choices = .array(spec.choices.map { choice in
                let row = JS.object()
                row.title = JS(choice.title)
                row.subtitle = JS(choice.subtitle)
                row.effectCode = JS(choice.effectCode)
                row.isHistorical = JS(choice.isHistorical)
                return row
            })
            func read() -> DecisionContext? { HistoricalEvents.pendingModal(run).flatMap(DecisionContext.preview) }
            guard let result = read() else { fatalError("valid \(id)") }
            precondition(!result.first.isEmpty && !result.second.isEmpty)
            for choice in spec.choices { precondition(result.consequence(effect: choice.effectCode) != nil) }
            precondition(result.consequence(effect: "") == nil)
            packet.resolved = JS(true)
            precondition(read() == nil)
            packet.resolved = JS(false)
            packet.title = JS("另编")
            precondition(read() == nil)
            packet.title = JS(spec.title)
            packet.choices[1].effectCode = JS("ack")
            precondition(read() == nil)
        }
        print("PASS 3 real events, 6 matching choices, resolved notices, changed event and changed effect")
    }
}
