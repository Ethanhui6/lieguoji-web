import Foundation

extension HistoricalEvents {
    /// Optional on an event status so an older packaged response can still be read.
    public struct DecisionSnapshot: Codable, Equatable, Sendable {
        public let title: String?
        public let historical: Bool?
        public let manual: Bool?
        public let day: Int?
        public let awaiting: Bool
        public let changes: [String]
        public let reason: String?
        public let delayedDay: Int?
        /// Frozen at the time the event was offered, before any of its effects.
        public let triggerReason: String?
        /// A later disruption need not be the same as the original delay.
        public let lastBlockReason: String?
        public let recoveryReason: String?
    }

    static func decisionSnapshot(_ r: JS, _ event: EventSpec) -> DecisionSnapshot? {
        let chosen = r.regimes["historyChoices"][event.id]
        let delayed = r.regimes["historyDivergence"][event.id]
        func open(_ entry: JS) -> Bool {
            entry.id.optionalString == event.id && !entry.resolved.isTruthy
        }
        let awaiting = chosen.isNull && (open(r.regimes.pendingEvent) || r.regimes.eventQueue.asArray.contains(where: open))
        guard awaiting || !chosen.isNull || !delayed.isNull else { return nil }
        let historical = chosen["historical"].isNull ? nil : chosen["historical"].isTruthy
        var title = chosen["title"].optionalString
        // A pre-639 save only recorded the slot. Never infer who chose, or
        // attribute a replacement option to the player after the pack changed.
        if title == nil, let i = chosen["index"].safeOptionalInt,
           event.choices.indices.contains(i), event.choices[i].isHistorical == historical {
            title = event.choices[i].title
        }
        return DecisionSnapshot(
            title: title, historical: historical,
            manual: chosen["manual"].isNull ? nil : chosen["manual"].isTruthy,
            day: chosen.day.safeOptionalInt, awaiting: awaiting,
            changes: chosen["changes"].asArray.compactMap { $0.optionalString },
            reason: delayed.reason.optionalString, delayedDay: delayed.day.safeOptionalInt,
            triggerReason: r.regimes["historyTriggers"][event.id].optionalString,
            lastBlockReason: delayed["lastBlockReason"].optionalString,
            recoveryReason: delayed["recoveryReason"].optionalString
        )
    }

    /// Record outcomes once, alongside the decision. Reading the log never
    /// replays the transition or derives former officeholders from today's map.
    static func recordDecision(_ r: JS, id: String, index: Int, historical: Bool, title: String, manual: Bool) {
        guard (r.regimes["historyRevision"].safeOptionalInt ?? 0) >= 624 else { return }
        if r.regimes["historyChoices"].isNull { r.regimes["historyChoices"] = JS.object() }
        let outcome = JS.object()
        outcome["index"] = JS(index)
        outcome["historical"] = JS(historical)
        outcome["title"] = JS(title)
        outcome["manual"] = JS(manual)
        outcome.day = r.world.day.clone()
        let firstDecision = r.regimes["historyChoices"][id].isNull
        r.regimes["historyChoices"][id] = outcome
        if firstDecision, let event = eventById[id] {
            HistoricalParticipants.record(r, event: event, choice: title, manual: manual, historical: historical)
        }
        guard historical else { return }

        var seats = [(nation: String, name: String, person: JS)]()
        for nation in r.regimes.historicalSpecIds.objectKeys.sorted() {
            if let person = HistoricalTransitions.leader(r, nation), let name = person.identity.name.optionalString {
                seats.append((nation, name, person))
            }
        }
        let otherNames = ["honnoji_1582": "织田信忠", "mawei_mutiny_756": "杨国忠", "v652_cq_song_relief": "成得臣"]
        let others = otherNames[id].map { expected in
            r.kin.persons.objectValues.filter { $0.isAlive.isTruthy && $0.identity.name.optionalString == expected }
        } ?? []
        HistoricalTransitions.onDecision(r, event: id, historical: true)
        var changes = [String]()
        for seat in seats {
            let next = HistoricalTransitions.leader(r, seat.nation)
            guard next?.id.safeOptionalInt != seat.person.id.safeOptionalInt else { continue }
            let leaving = seat.person.isAlive.isTruthy ? "离任" : "身故"
            let incoming = next?.identity.name.optionalString.map { "，\($0)接任" } ?? ""
            changes.append("\(Vassals.name(r, seat.nation)) · \(seat.name)\(leaving)\(incoming)")
        }
        for p in others where !p.isAlive.isTruthy {
            if let name = p.identity.name.optionalString { changes.append(name + "身故") }
        }
        if !changes.isEmpty { outcome["changes"] = .array(changes.map { JS($0) }) }
    }
}
