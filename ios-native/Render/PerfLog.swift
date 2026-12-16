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
            let slice = Array(samples.prefix(count)).sorted()
            func at(_ q: Double) -> Double {
                let idx = min(slice.count - 1, max(0, Int((Double(slice.count - 1) * q).rounded())))
                return slice[idx]
            }
            return (at(0.50), at(0.95), at(0.99))
        }
    }

    private let lock = NSLock()
    private var dynamicBufferAllocs: Int = 0
    private var mapUpdateUIViewCount: Int = 0
    private var gpuBackpressure: Int = 0
    func recordGPUBackpressure() {
        lock.lock()
        gpuBackpressure &+= 1
        lock.unlock()
    }
    private var rings: [Stage: Ring] = {
        var m = [Stage: Ring]()
        for s in Stage.allCases { m[s] = Ring() }
        return m
    }()

    func record(_ stage: Stage, ms: Double) {
        lock.lock()
        rings[stage]?.push(ms)
        lock.unlock()
    }

    func recordDynamicBufferAlloc() {
        lock.lock()
        dynamicBufferAllocs &+= 1
        lock.unlock()
    }

    func recordMapUpdateUIView() {
        lock.lock()
        mapUpdateUIViewCount &+= 1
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
        var rows = ["# 分段耗时统计(ms)\tP50\tP95\tP99"]
        for s in Stage.allCases {
            if let p = snap[s]?.percentiles() {
                rows.append(String(format: "%@\t%.2f\t%.2f\t%.2f", s.rawValue, p.p50, p.p95, p.p99))
            }
        }
        rows.append("# 关键零分配计数器\tdynamicBufferAllocs=\(b)\tmapUpdateUIViewCount=\(u)\tgpuBusy=\(skips)")
        return rows.joined(separator: "\n")
    }
}

/// 性能日志：打开「显示帧率与推演耗时」后，每半秒记一行（时刻、绘制间隔、1% 低帧、推演耗时、发热等级），
/// 最多保留最近两千行，可在菜单里导出成文本，方便在真机上量化改前改后的差别。
enum PerfLog {
    static let stages = FrameStageProfiler()
    private static var lines = [String]()
    private static let start = Date()
    static func record(frameMs: Double, lowFPS: Double, sim: String, gestureColumns: String?) {
        let thermal: String
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: thermal = "正常"
        case .fair: thermal = "微热"
        case .serious: thermal = "发热"
        case .critical: thermal = "过热"
        @unknown default: thermal = "未知"
        }
        let t = Date().timeIntervalSince(start)
        let stageInfo = stages.summaryLine()
        lines.append(String(format: "%.1f\t%.2f\t%.0f\t%@\t%@\t%d\t%@", t, frameMs, lowFPS, thermal, sim.trimmingCharacters(in: .whitespaces), Energy.level, stageInfo)
                     + "\t" + (gestureColumns ?? "\t\t\t\t"))
        if lines.count > 2000 { lines.removeFirst(lines.count - 2000) }
    }
    static var isEmpty: Bool { lines.isEmpty }
    /// 写成临时文本文件，供分享导出。
    static func export() -> URL? {
        let head = "秒\t绘制间隔ms\t1%低帧fps\t发热\t推演\t节能等级\t分段P50/P95\t屏幕上限Hz\t手势上屏间隔数\t超预算ms每秒\t手势输入帧数\t首个手势回调到上屏P95ms\n"
        let tail = "\n\n" + stages.reportTable() + "\n"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("列国纪性能日志-\(Int(Date().timeIntervalSince1970)).tsv")
        do { try (head + lines.joined(separator: "\n") + tail).write(to: url, atomically: true, encoding: .utf8); return url } catch { return nil }
    }
}
