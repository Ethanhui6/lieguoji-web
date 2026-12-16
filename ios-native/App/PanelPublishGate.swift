import Foundation

struct PanelPublishGate: Sendable {
    enum Decision: Equatable, Sendable {
        case quiet
        case publish
        case schedule(ticket: UInt64, delay: Double)
    }

    private struct Scheduled: Sendable {
        var ticket: UInt64
        var deadline: Double
    }

    private var lastPublishTime: Double?
    private var lastClock: Double?
    private var activeSchedule: Scheduled?
    private var needsFlushOnSettle = false
    private var ticketCounter: UInt64 = 0

    init() {}

    mutating func update(
        now: Double,
        gap: Double,
        interacting: Bool,
        hasState: Bool
    ) -> Decision {
        guard hasState else {
            lastPublishTime = nil
            lastClock = nil
            activeSchedule = nil
            needsFlushOnSettle = false
            return .publish
        }

        let time = normalizedNow(now)

        if interacting {
            activeSchedule = nil
            needsFlushOnSettle = true
            return .quiet
        }

        guard let lastPublish = lastPublishTime else {
            return publishNow(at: time)
        }

        let interval = sanitizedGap(gap)
        let desiredDeadline = lastPublish + interval
        guard desiredDeadline.isFinite else {
            return publishNow(at: time)
        }

        let effectiveDeadline: Double
        if let existing = activeSchedule {
            effectiveDeadline = min(desiredDeadline, existing.deadline)
        } else {
            effectiveDeadline = desiredDeadline
        }

        if isDue(time, deadline: effectiveDeadline) {
            return publishNow(at: time)
        }

        if let existing = activeSchedule,
           !isStrictlyEarlier(desiredDeadline, than: existing.deadline) {
            return .quiet
        }

        return schedule(deadline: effectiveDeadline, now: time)
    }

    mutating func fire(
        ticket: UInt64,
        now: Double,
        interacting: Bool
    ) -> Decision {
        guard let existing = activeSchedule, existing.ticket == ticket else {
            return .quiet
        }

        let time = normalizedNow(now)

        if interacting {
            activeSchedule = nil
            needsFlushOnSettle = true
            return .quiet
        }

        if isDue(time, deadline: existing.deadline) {
            return publishNow(at: time)
        }

        return schedule(deadline: existing.deadline, now: time)
    }

    mutating func settled(now: Double) -> Decision {
        guard needsFlushOnSettle else {
            return .quiet
        }

        let time = normalizedNow(now)
        return publishNow(at: time)
    }

    mutating func force(now: Double) -> Decision {
        let time = normalizedNow(now)
        return publishNow(at: time)
    }

    mutating func reset() {
        lastPublishTime = nil
        lastClock = nil
        activeSchedule = nil
        needsFlushOnSettle = false
    }

    private mutating func publishNow(at time: Double) -> Decision {
        lastPublishTime = time
        activeSchedule = nil
        needsFlushOnSettle = false
        return .publish
    }

    private mutating func schedule(deadline: Double, now: Double) -> Decision {
        let delay = deadline - now
        guard delay.isFinite, delay > 0 else {
            return publishNow(at: now)
        }

        let ticket = nextTicket()
        activeSchedule = Scheduled(ticket: ticket, deadline: deadline)
        return .schedule(ticket: ticket, delay: delay)
    }

    private mutating func nextTicket() -> UInt64 {
        ticketCounter &+= 1
        if ticketCounter == 0 {
            ticketCounter = 1
        }
        return ticketCounter
    }

    private mutating func normalizedNow(_ raw: Double) -> Double {
        guard raw.isFinite else {
            let fallback = lastClock ?? 0
            if lastClock == nil {
                lastClock = fallback
            }
            return fallback
        }

        if let previous = lastClock {
            let clamped = max(raw, previous)
            lastClock = clamped
            return clamped
        }

        lastClock = raw
        return raw
    }

    private func sanitizedGap(_ gap: Double) -> Double {
        guard gap.isFinite, gap > 0 else { return 0 }
        return gap
    }

    private func isDue(_ now: Double, deadline: Double) -> Bool {
        deadline - now <= tolerance(now, deadline)
    }

    private func isStrictlyEarlier(_ candidate: Double, than current: Double) -> Bool {
        current - candidate > tolerance(candidate, current)
    }

    private func tolerance(_ lhs: Double, _ rhs: Double) -> Double {
        max(1e-12, max(lhs.ulp, rhs.ulp) * 8)
    }
}
