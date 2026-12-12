/// Recent on-demand draw intervals. Recording never shifts the preceding 239 samples.
public struct FrameStatistics: Sendable {
    private var buffer: [Double] = []
    private var oldest = 0
    public var samples: [Double] {
        guard oldest != 0 else { return buffer }
        return Array(buffer[oldest...]) + buffer[..<oldest]
    }
    public init() { buffer.reserveCapacity(240) }
    public mutating func record(seconds: Double) {
        guard seconds.isFinite, seconds > 0 else { return }
        if buffer.count < 240 { buffer.append(seconds) }
        else {
            buffer[oldest] = seconds
            oldest = (oldest + 1) % 240
        }
    }
    public var averageMilliseconds: Double {
        buffer.isEmpty ? 0 : buffer.reduce(0, +) / Double(buffer.count) * 1000
    }
    public var onePercentLow: Double { summary().lowFPS }

    public struct Summary: Sendable {
        public let meanMS, lowFPS, p95MS, p99MS, peakMS: Double
        public let over50: Int
    }

    /// Sort only when the diagnostics panel requests a report, never on every frame.
    public func summary() -> Summary {
        let sorted = buffer.sorted()
        let count = sorted.count
        guard let peak = sorted.last else {
            return Summary(meanMS: 0, lowFPS: 0, p95MS: 0, p99MS: 0, peakMS: 0, over50: 0)
        }
        let slow = sorted.suffix((count + 99) / 100)
        return Summary(meanMS: averageMilliseconds, lowFPS: Double(slow.count) / slow.reduce(0, +),
                       p95MS: sorted[(count * 95 - 1) / 100] * 1000,
                       p99MS: sorted[(count * 99 - 1) / 100] * 1000, peakMS: peak * 1000,
                       over50: sorted.partitioningCountAbove50)
    }
}

private extension Array where Element == Double {
    var partitioningCountAbove50: Int {
        var n = 0
        for v in reversed() {
            if v <= 0.05 { break }
            n += 1
        }
        return n
    }
}
