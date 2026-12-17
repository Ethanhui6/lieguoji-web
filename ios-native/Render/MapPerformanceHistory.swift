import Foundation

/// Only real, foreground observations contribute time. No timer wakes an idle map.
/// The existing per-frame overlay has overlapping windows. Keep its columns for
/// inspection, but compute each long-run statistic from device callbacks once.
struct MapPerformanceHistory {
    static let targetSeconds = 900.0
    static let maximumSpacing = 1.5
    // At most four rows/second, so even after wrapping we have room for 15 min.
    private static let capacity = 4096
    private static let minimumSpacing = 0.25

    enum Heat: Int {
        case unknown = -1, nominal, fair, serious, critical

        var label: String {
            switch self {
            case .unknown: return "未知"
            case .nominal: return "正常"
            case .fair: return "微热"
            case .serious: return "发热"
            case .critical: return "过热"
            }
        }
    }

    private struct Gestures {
        var intervals = 0
        var durationMs = 0.0
        var excessMs = 0.0
        var latencies = [Double]()
    }

    private struct Observation {
        let time: Double
        let run: UInt64
        let spacing: Double?
        let heat: Heat
        let columns: String
        let gestures: Gestures
    }

    private struct Presentation {
        let time: Double
        let hz: Int
        let source: UInt64
        let segment: UInt64
    }

    private var observations = [Observation]()
    private var oldest = 0
    private var origin: Double?
    private var run: UInt64 = 0
    private var runStart: Double?
    private var lastObservation: Double?
    private var previous: Presentation?
    private var pending = Gestures()

    var isEmpty: Bool { observations.isEmpty }

    /// Scene changes and display toggles are explicit breaks, even for a quick return.
    /// They are not unobserved in-game stalls.
    mutating func interrupt() {
        runStart = nil
        previous = nil
        pending = Gestures()
    }

    mutating func record(at time: Double, heat: Heat, columns: @autoclosure () -> String) {
        guard time.isFinite, time >= 0 else { return }
        if let lastObservation, time <= lastObservation { return }
        let spacing: Double? = runStart == nil ? nil : lastObservation.map { time - $0 }
        if let spacing, spacing < Self.minimumSpacing { return }
        if runStart == nil || (spacing ?? 0) > Self.maximumSpacing {
            interrupt()
            run &+= 1
            runStart = time
        }
        if origin == nil { origin = time }
        let row = Observation(time: time, run: run, spacing: spacing, heat: heat,
                              columns: columns(), gestures: pending)
        if observations.count < Self.capacity {
            observations.append(row)
        } else {
            observations[oldest] = row
            oldest = (oldest + 1) % Self.capacity
        }
        lastObservation = time
        pending = Gestures()
    }

    /// Timestamps are in the Metal / Core Animation timebase. A stale callback
    /// cannot extend a gesture across a new readout, foreground session or gesture.
    @discardableResult
    mutating func recordPresentation(at time: Double, input: Double?, hz: Int,
                                     segment: UInt64, source: UInt64) -> Double? {
        guard let runStart, let lastObservation, time.isFinite, time > 0, hz > 0,
              time >= runStart, time - lastObservation <= Self.maximumSpacing else { return nil }
        if let previous {
            guard time > previous.time, source >= previous.source else { return nil }
            if source == previous.source {
                guard segment >= previous.segment else { return nil }
                if segment == previous.segment, hz == previous.hz {
                    let ms = (time - previous.time) * 1000
                    guard ms.isFinite, ms > 0 else { return nil }
                    pending.intervals += 1
                    pending.durationMs += ms
                    pending.excessMs += max(0, ms - 1000 / Double(hz))
                }
            }
        }
        previous = Presentation(time: time, hz: hz, source: source, segment: segment)
        guard let input, input.isFinite, input > 0, input >= runStart, input <= time else { return nil }
        let latency = (time - input) * 1000
        guard latency.isFinite else { return nil }
        pending.latencies.append(latency)
        return latency
    }

    struct Summary {
        let run: UInt64
        let start: Double
        let end: Double
        let samples: Int
        let firstHeat: Heat
        let lastHeat: Heat
        let peakHeat: Heat
        let unknown: Int
        let intervals: Int
        let gestureSeconds: Double
        let excessMsPerSecond: Double?
        let inputs: Int
        let inputP95Ms: Double?

        var duration: Double { end - start }
        var coversTarget: Bool { duration >= MapPerformanceHistory.targetSeconds }
    }

    private func row(_ index: Int) -> Observation {
        observations[(oldest + index) % observations.count]
    }

    /// Use the shortest real suffix spanning at least 900 s, or the entire
    /// available run if shorter. Never interpolate or add disjoint runs.
    func summaries() -> [Summary] {
        guard let origin else { return [] }
        var results = [Summary]()
        var start = 0
        while start < observations.count {
            var end = start
            while end + 1 < observations.count, row(end + 1).run == row(start).run { end += 1 }
            let last = row(end)
            while start < end, last.time - row(start + 1).time >= Self.targetSeconds { start += 1 }
            let first = row(start)
            var peak = first.heat
            var unknown = 0
            var gestures = Gestures()
            for i in start...end {
                let observation = row(i)
                if observation.heat.rawValue > peak.rawValue { peak = observation.heat }
                if observation.heat == .unknown { unknown += 1 }
                // A row owns callbacks since the preceding observation. Omit
                // the first bucket when the preceding row is outside the range.
                guard i > start else { continue }
                let batch = observation.gestures
                gestures.intervals += batch.intervals
                gestures.durationMs += batch.durationMs
                gestures.excessMs += batch.excessMs
                gestures.latencies.append(contentsOf: batch.latencies)
            }
            gestures.latencies.sort()
            let n = gestures.latencies.count
            let seconds = gestures.durationMs / 1000
            results.append(Summary(run: first.run, start: first.time - origin, end: last.time - origin,
                                   samples: end - start + 1, firstHeat: first.heat, lastHeat: last.heat,
                                   peakHeat: peak, unknown: unknown, intervals: gestures.intervals,
                                   gestureSeconds: seconds,
                                   excessMsPerSecond: seconds > 0 ? gestures.excessMs / seconds : nil,
                                   inputs: n, inputP95Ms: n > 0 ? gestures.latencies[(19 * n - 1) / 20] : nil))
            start = end + 1
        }
        return results
    }

    func table() -> String {
        guard let origin else { return "" }
        func number(_ x: Double?) -> String { x.map { String(format: "%.3f", $0) } ?? "" }
        var lines = ["秒\t绘制间隔ms\t1%低帧fps\t发热\t推演\t节能等级\t分段P50/P95\t屏幕上限Hz\t手势上屏间隔数\t超预算ms每秒\t手势输入帧数\t首个手势回调到上屏P95ms\t连续段\t相邻采样间隔秒\t缺测间隔秒"]
        for i in observations.indices {
            let r = row(i)
            let gap: Double? = r.spacing.flatMap { $0 > Self.maximumSpacing ? $0 : nil }
            lines.append([number(r.time - origin), r.columns, String(r.run), number(r.spacing), number(gap)].joined(separator: "\t"))
        }
        lines.append("\n# 仅保留最近 4096 次采样。超过 1.5 秒无记录分段，缺测列为两次采样的完整间隔。暂停记录、离开前台或换地图另起段。")
        lines.append("# 每段取覆盖最近 900 秒的最短完整采样范围，未满则列出实测范围。上方手势列为最近 240 帧滚动值，下方独立汇总范围内收到的真实上屏回调。")
        lines.append("# 手势时长只累计同次操作的相邻上屏间隔，按屏幕上限计超预算。缺少有效间隔或输入时对应指标留空。")
        lines.append("# 连续段\t起始秒\t结束秒\t连续秒\t覆盖15分钟\t样本数\t起始热态\t末次热态\t最高已知热态\t热态未知次数\t手势上屏间隔数\t手势时长秒\t超预算ms每秒\t手势输入帧数\t首个手势回调到上屏P95ms")
        for s in summaries() {
            let fields = [String(s.run), number(s.start), number(s.end), number(s.duration), s.coversTarget ? "是" : "未满",
                          String(s.samples), s.firstHeat.label, s.lastHeat.label, s.peakHeat.label, String(s.unknown),
                          String(s.intervals), number(s.gestureSeconds), number(s.excessMsPerSecond),
                          String(s.inputs), number(s.inputP95Ms)]
            lines.append(fields.joined(separator: "\t"))
        }
        return lines.joined(separator: "\n")
    }
}
