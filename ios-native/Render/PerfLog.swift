import Foundation
import UIKit

/// v38.0.2 零分配分段耗时环形采样器：量化主线程与渲染热路径的 P50 / P95 / P99（毫秒），
/// 彻底告别“拍脑袋猜卡顿”，在开发与真机调试中直接定位每一毫秒耗时去向。
final class FrameStageProfiler: @unchecked Sendable {
    enum Stage: String, CaseIterable {
        case apply = "apply"
        case renderPrep = "render_prep"
        case recolor = "recolor"
        case outlines = "outlines"
        case armies = "armies"
        case caCommit = "ca_commit"
        case gpuWait = "gpu_wait"
        case gpu = "gpu"
        case gestureToSubmit = "gesture_submit"
        case gestureToPresent = "gesture_present"
        case landscapeBake = "landscape_bake"
        case draw = "draw"
        case simStep = "sim_step"
    }

    private struct Ring {
        var samples = [Double](repeating: 0, count: 120)
        var count = 0
        var cursor = 0

        mutating func push(_ ms: Double) {
            guard ms.isFinite, ms >= 0 else { return }
            samples[cursor] = ms
            cursor = (cursor + 1) % samples.count
            if count < samples.count { count += 1 }
        }

        func percentiles() -> (p50: Double, p95: Double, p99: Double)? {
            guard count > 0 else { return nil }
            let slice = samples.prefix(count).sorted()
            func at(_ q: Double) -> Double {
                let idx = min(slice.count - 1, max(0, Int((Double(slice.count - 1) * q).rounded())))
                return slice[idx]
            }
            return (at(0.50), at(0.95), at(0.99))
        }
    }

    private let lock = NSLock()
    private var recording: Bool
    private var dynamicBufferAllocs: Int = 0
    private var mapUpdateUIViewCount: Int = 0
    private var gpuBackpressure: Int = 0
    private var rings = [Stage: Ring]()

    init(recording: Bool = true) {
        self.recording = recording
        if recording { for stage in Stage.allCases { rings[stage] = Ring() } }
    }

    /// Render preparation and GPU completions also enter from background queues.
    /// Keep the last report on stop. A new owner must not inherit its samples.
    func setRecording(_ enabled: Bool) {
        lock.lock()
        recording = enabled
        if enabled {
            for stage in Stage.allCases { rings[stage] = Ring() }
            dynamicBufferAllocs = 0
            mapUpdateUIViewCount = 0
            gpuBackpressure = 0
        }
        lock.unlock()
    }

    func recordGPUBackpressure() {
        lock.lock()
        if recording { gpuBackpressure &+= 1 }
        lock.unlock()
    }

    func record(_ stage: Stage, ms: @autoclosure () -> Double) {
        lock.lock()
        if recording { rings[stage]?.push(ms()) }
        lock.unlock()
    }

    func recordDynamicBufferAlloc() {
        lock.lock()
        if recording { dynamicBufferAllocs &+= 1 }
        lock.unlock()
    }

    func recordMapUpdateUIView() {
        lock.lock()
        if recording { mapUpdateUIViewCount &+= 1 }
        lock.unlock()
    }

    func resetCounters() {
        lock.lock()
        dynamicBufferAllocs = 0
        mapUpdateUIViewCount = 0
        gpuBackpressure = 0
        lock.unlock()
    }

    func counterSummary() -> String {
        lock.lock()
        let b = dynamicBufferAllocs
        let u = mapUpdateUIViewCount
        let skips = gpuBackpressure
        lock.unlock()
        return "bufAlloc=\(b) mapUIView=\(u) gpuBusy=\(skips)"
    }

    func summaryLine() -> String {
        lock.lock()
        let snap = rings
        lock.unlock()
        var parts = [String]()
        for s in Stage.allCases {
            if let p = snap[s]?.percentiles() {
                parts.append(String(format: "%@=%.1f/%.1f", s.rawValue, p.p50, p.p95))
            }
        }
        return parts.joined(separator: " ")
    }

    func reportTable() -> String {
        lock.lock()
        let snap = rings
        let b = dynamicBufferAllocs
        let u = mapUpdateUIViewCount
        let skips = gpuBackpressure
        lock.unlock()
        var rows = ["# 最近一次开启记录后各环节末 120 次耗时(ms)\tP50\tP95\tP99"]
        for s in Stage.allCases {
            if let p = snap[s]?.percentiles() {
                rows.append(String(format: "%@\t%.2f\t%.2f\t%.2f", s.rawValue, p.p50, p.p95, p.p99))
            }
        }
        rows.append("# 关键零分配计数器\tdynamicBufferAllocs=\(b)\tmapUpdateUIViewCount=\(u)\tgpuBusy=\(skips)")
        return rows.joined(separator: "\n")
    }
}

/// The map owns diagnostics only while visible and opted in. ShotTour has its
/// own frame probe and can still collect without enabling this history.
@MainActor enum PerfLog {
    nonisolated static let stages = FrameStageProfiler(recording: false)
    private static weak var owner: AnyObject?
    private static weak var presentationSource: AnyObject?
    private static var sourceRevision: UInt64 = 0
    private static var history = MapPerformanceHistory()
    static var isRecording: Bool { owner != nil }

    @discardableResult
    static func setRecording(_ enabled: Bool, owner candidate: AnyObject) -> Bool {
        if enabled {
            guard owner !== candidate else { return false }
            owner = candidate
        } else {
            guard owner === candidate else { return false }
            owner = nil
        }
        presentationSource = nil
        history.interrupt()
        stages.setRecording(enabled)
        return true
    }

    static func recordPresentation(at time: Double, input: Double?, hz: Int, segment: UInt64, source: AnyObject) {
        guard owner != nil else { return }
        if presentationSource !== source {
            presentationSource = source
            sourceRevision &+= 1
        }
        if let ms = history.recordPresentation(at: time, input: input, hz: hz,
                                                segment: segment, source: sourceRevision) {
            stages.record(.gestureToPresent, ms: ms)
        }
    }

    static func record(frameMs: Double, lowFPS: Double, sim: String, gestureColumns: String?) {
        guard owner != nil else { return }
        let heat: MapPerformanceHistory.Heat
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: heat = .nominal
        case .fair: heat = .fair
        case .serious: heat = .serious
        case .critical: heat = .critical
        @unknown default: heat = .unknown
        }
        history.record(at: CACurrentMediaTime(), heat: heat,
                       columns: columns(frameMs: frameMs, lowFPS: lowFPS, heat: heat, sim: sim, gesture: gestureColumns))
    }

    private static func columns(frameMs: Double, lowFPS: Double, heat: MapPerformanceHistory.Heat,
                                sim: String, gesture: String?) -> String {
        let timing = frameMs > 0 && lowFPS > 0 ? String(format: "%.2f\t%.0f", frameMs, lowFPS) : "\t"
        let simulation = sim.trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: CharacterSet(charactersIn: "\t\r\n")).joined(separator: " ")
        return [timing, heat.label, simulation, String(Energy.level), stages.summaryLine(),
                gesture ?? "\t\t\t\t"].joined(separator: "\t")
    }
    static var isEmpty: Bool { history.isEmpty }
    /// 写成临时文本文件，供分享导出。
    static func export() -> URL? {
        guard !isEmpty else { return nil }
        #if targetEnvironment(simulator)
        let environment = "# 模拟器记录。设备发热和真实手势上屏耗时仍需在手机或平板上测量。"
        #elseif os(iOS)
        let environment = "# 设备记录。热态是系统报告的等级，不能换算为温度或电量。"
        #else
        let environment = "# 离线记录，无法据此判断设备表现。"
        #endif
        let tail = "\n" + environment + "\n\n" + stages.reportTable() + "\n"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("列国纪性能日志-\(Int(Date().timeIntervalSince1970)).tsv")
        do { try (history.table() + tail).write(to: url, atomically: true, encoding: .utf8); return url } catch { return nil }
    }
}
