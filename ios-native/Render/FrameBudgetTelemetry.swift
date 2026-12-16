import Foundation

struct FrameBudgetTelemetry: Sendable {
    private static let capacity = 240

    private struct Sample: Sendable {
        var intervalMs: Double?
        var budgetMs: Double
        var inputLatencyMs: Double?

        init(
            intervalMs: Double? = nil,
            budgetMs: Double = 0,
            inputLatencyMs: Double? = nil
        ) {
            self.intervalMs = intervalMs
            self.budgetMs = budgetMs
            self.inputLatencyMs = inputLatencyMs
        }
    }

    private var samples: ContiguousArray<Sample>
    private var writeIndex: Int = 0
    private var count: Int = 0
    private var lastPresented: Double?
    private var lastSegment: UInt64 = 0

    init() {
        self.samples = ContiguousArray(repeating: Sample(), count: Self.capacity)
    }

    mutating func record(
        presented: Double,
        input: Double?,
        budgetMs: Double,
        segment: UInt64
    ) {
        guard presented.isFinite, presented > 0,
              budgetMs.isFinite, budgetMs > 0 else {
            return
        }

        let intervalMs: Double?
        if let previousPresented = lastPresented {
            guard segment >= lastSegment, presented > previousPresented else {
                return
            }
            if segment == lastSegment {
                let computedIntervalMs = (presented - previousPresented) * 1000.0
                guard computedIntervalMs.isFinite, computedIntervalMs > 0 else {
                    return
                }
                intervalMs = computedIntervalMs
            } else {
                intervalMs = nil
            }
        } else {
            intervalMs = nil
        }

        let inputLatencyMs: Double?
        if let inputTime = input,
           inputTime.isFinite,
           inputTime > 0,
           inputTime <= presented {
            let computedLatencyMs = (presented - inputTime) * 1000.0
            inputLatencyMs = computedLatencyMs.isFinite ? computedLatencyMs : nil
        } else {
            inputLatencyMs = nil
        }

        samples[writeIndex] = Sample(
            intervalMs: intervalMs,
            budgetMs: budgetMs,
            inputLatencyMs: inputLatencyMs
        )
        writeIndex += 1
        if writeIndex == Self.capacity {
            writeIndex = 0
        }
        if count < Self.capacity {
            count += 1
        }

        lastPresented = presented
        lastSegment = segment
    }

    func summary() -> (intervals: Int, excessMsPerSecond: Double?, inputs: Int, inputP95Ms: Double?) {
        var intervalCount = 0
        var totalIntervalMs = 0.0
        var totalExcessMs = 0.0
        var latencies: [Double] = []

        let startIndex = count == Self.capacity ? writeIndex : 0
        for offset in 0..<count {
            let rawIndex = startIndex + offset
            let index = rawIndex >= Self.capacity ? rawIndex - Self.capacity : rawIndex
            let sample = samples[index]

            if let intervalMs = sample.intervalMs {
                intervalCount += 1
                totalIntervalMs += intervalMs
                let excessMs = intervalMs - sample.budgetMs
                if excessMs > 0 {
                    totalExcessMs += excessMs
                }
            }

            if let inputLatencyMs = sample.inputLatencyMs {
                if latencies.isEmpty {
                    latencies.reserveCapacity(count - offset)
                }
                latencies.append(inputLatencyMs)
            }
        }

        let excessMsPerSecond: Double?
        if intervalCount > 0, totalIntervalMs.isFinite, totalIntervalMs > 0 {
            let scaledExcess = 1000.0 * totalExcessMs
            if scaledExcess.isFinite {
                excessMsPerSecond = scaledExcess / totalIntervalMs
            } else {
                excessMsPerSecond = 1000.0 * (totalExcessMs / totalIntervalMs)
            }
        } else {
            excessMsPerSecond = nil
        }

        let inputCount = latencies.count
        let inputP95Ms: Double?
        if inputCount > 0 {
            latencies.sort()
            // Nearest-rank P95: ceil(0.95 * N) - 1 == (19 * N - 1) / 20 for all positive N.
            let p95Index = (19 * inputCount - 1) / 20
            inputP95Ms = latencies[p95Index]
        } else {
            inputP95Ms = nil
        }

        return (
            intervals: intervalCount,
            excessMsPerSecond: excessMsPerSecond,
            inputs: inputCount,
            inputP95Ms: inputP95Ms
        )
    }
}
