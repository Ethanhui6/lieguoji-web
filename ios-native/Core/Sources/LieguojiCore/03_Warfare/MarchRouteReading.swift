import Foundation

public enum MarchRouteReading: Sendable {
    public struct Summary: Equatable, Sendable {
        public let days: Int
        public let sea: Bool
        public let mountain: Bool
        public let rough: Bool
        public let landing: Bool

        public init(days: Int, sea: Bool, mountain: Bool, rough: Bool, landing: Bool) {
            self.days = days
            self.sea = sea
            self.mountain = mountain
            self.rough = rough
            self.landing = landing
        }

        public func text(retreating: Bool) -> String {
            var terrain = [String]()
            if mountain { terrain.append("山地") }
            if rough { terrain.append("高原或崎岖地带") }
            let direction: String
            if sea { direction = retreating ? "渡海撤回" : "渡海行军" }
            else { direction = retreating ? "陆路撤退" : "陆路行军" }
            let via = terrain.isEmpty ? "" : "，途经" + terrain.joined(separator: "、")
            return "\(direction)\(via)，约 \(days) 日抵达"
        }
    }

    public struct Accumulator: Sendable {
        private var tickSum: Double = 0
        private var tickComp: Double = 0
        private var hasSegment = false
        private var invalid = false
        private var hasSea = false
        private var hasMountain = false
        private var hasRough = false
        private var lastWasSea = false

        public init() {}

        @discardableResult
        public mutating func add(
            distance: Double, speedPerTick: Double,
            sea: Bool, mountain: Bool, rough: Bool
        ) -> Bool {
            guard !invalid, distance.isFinite, speedPerTick.isFinite,
                  distance >= 0, speedPerTick >= 0 else {
                invalid = true; return false
            }
            if distance == 0 { return true }
            guard speedPerTick > 0 else { invalid = true; return false }
            let seg = distance / speedPerTick
            let sum = tickSum + seg
            guard seg.isFinite, sum.isFinite else { invalid = true; return false }
            let delta = tickSum >= seg ? (tickSum - sum) + seg : (seg - sum) + tickSum
            let comp = tickComp + delta
            guard comp.isFinite, (sum + comp).isFinite else { invalid = true; return false }
            tickSum = sum; tickComp = comp; hasSegment = true
            hasSea = hasSea || sea
            hasMountain = hasMountain || mountain
            hasRough = hasRough || rough
            lastWasSea = sea
            return true
        }

        // Append a precomputed tail, preserving the terrain of its final segment.
        mutating func append(_ tail: Self) -> Bool {
            guard !tail.invalid else { invalid = true; return false }
            guard tail.hasSegment else { return true }
            guard add(distance: tail.tickSum + tail.tickComp, speedPerTick: 1,
                      sea: tail.hasSea, mountain: tail.hasMountain, rough: tail.hasRough) else { return false }
            lastWasSea = tail.lastWasSea
            return true
        }

        public func finish(ticksPerDay: Int) -> Summary? {
            guard !invalid, hasSegment, ticksPerDay > 0 else { return nil }
            let totalTicks = tickSum + tickComp
            guard totalTicks.isFinite, totalTicks >= 0 else { return nil }
            let rawDays = totalTicks / Double(ticksPerDay)
            guard rawDays.isFinite, let exact = Int(exactly: rawDays.rounded(.up)) else { return nil }
            return Summary(
                days: max(1, exact), sea: hasSea, mountain: hasMountain,
                rough: hasRough, landing: hasSea && !lastWasSea
            )
        }
    }
}
