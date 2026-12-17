"""Exercise the shipped log and time accounting with a simulated monotonic clock.

Run with python ios-native/Tests/check_performance_history_718.py and swiftc on PATH.
Only platform inputs are fixtures. This cannot establish device latency or heat.
"""
from pathlib import Path
import os
import subprocess
import tempfile


RENDER = Path(__file__).resolve().parents[1] / "Render"
PLATFORM = r"""
enum Energy { static let level = 2 }
enum ObservedHeat { case nominal, fair, serious, critical }
enum Clock { static var now = 100.0 }
func CACurrentMediaTime() -> Double { Clock.now }
"""

CHECKS = r"""
@main struct Probe {
    static func near(_ value: Double?, _ expected: Double, line: Int = #line) {
        guard let value, abs(value - expected) < 0.00001 else { fatalError("line \(line)") }
    }

    static func continuity() {
        var h = MapPerformanceHistory()
        h.record(at: .nan, heat: .critical, columns: "")
        precondition(h.isEmpty && h.summaries().isEmpty)
        for i in 0..<1800 {
            h.record(at: 30 + Double(i) / 2, heat: i == 300 ? .serious : .nominal, columns: "")
        }
        let short = h.summaries()[0]
        near(short.duration, 899.5)
        precondition(!short.coversTarget && short.peakHeat == .serious)
        h.record(at: 930, heat: .fair, columns: "")
        let full = h.summaries()[0]
        precondition(full.coversTarget && full.samples == 1801 && full.lastHeat == .fair)
        precondition(full.inputP95Ms == nil && full.excessMsPerSecond == nil)
        h.record(at: 935.5, heat: .unknown, columns: "")
        h.interrupt()
        h.record(at: 935.6, heat: .critical, columns: "")
        h.record(at: 935.5, heat: .nominal, columns: "")
        h.record(at: 937.1, heat: .fair, columns: "")
        let runs = h.summaries()
        precondition(runs.count == 3 && runs[0].coversTarget && runs[1].unknown == 1)
        near(runs[1].duration, 0)
        near(runs[2].duration, 1.5)
        let table = h.table()
        precondition(table.contains("\t2\t5.500\t5.500\n") && table.contains("\t3\t\t\n"))
        precondition(!runs[2].coversTarget && runs[2].peakHeat == .critical)
        var wrapped = MapPerformanceHistory()
        for i in 0...10000 {
            wrapped.record(at: Double(i) / 8, heat: .nominal, columns: "")
        }
        let tail = wrapped.summaries()[0]
        near(tail.start, 350)
        near(tail.end, 1250)
        precondition(tail.coversTarget && tail.samples == 3601)
    }

    static func presentations() {
        var h = MapPerformanceHistory()
        h.record(at: 100, heat: .nominal, columns: "")
        for i in 0..<19 {
            let t = 100.05 + Double(i) * 0.020
            near(h.recordPresentation(at: t, input: t - 0.010, hz: 60, segment: 1, source: 1), 10)
        }
        h.record(at: 100.5, heat: .nominal, columns: "rolling P95=900")
        near(h.recordPresentation(at: 100.85, input: 100.65, hz: 120, segment: 2, source: 1), 200)
        h.recordPresentation(at: 100.86, input: nil, hz: 120, segment: 2, source: 1)
        h.recordPresentation(at: 100.85, input: 100.84, hz: 120, segment: 2, source: 1)
        h.recordPresentation(at: 100.89, input: 100.88, hz: 120, segment: 1, source: 1)
        h.recordPresentation(at: 100.92, input: .nan, hz: 60, segment: 0, source: 2)
        h.recordPresentation(at: 100.93, input: 100.9, hz: 60, segment: 3, source: 1)
        h.recordPresentation(at: 100.95, input: 101, hz: 120, segment: 0, source: 2)
        h.record(at: 101, heat: .fair, columns: "rolling P95=900")
        let s = h.summaries()[0]
        precondition(s.inputs == 20 && s.intervals == 19)
        near(s.inputP95Ms, 10)
        near(s.gestureSeconds, 0.37)
        near(s.excessMsPerSecond, 1000.0 / 6)
        h.interrupt()
        h.record(at: 101.1, heat: .fair, columns: "")
        h.recordPresentation(at: 101.15, input: 101, hz: 120, segment: 0, source: 2)
        h.record(at: 101.6, heat: .fair, columns: "")
        let resumed = h.summaries()[1]
        precondition(resumed.inputs == 0 && resumed.intervals == 0)
    }

    @MainActor static func main() throws {
        continuity()
        presentations()
        let a = NSObject(), b = NSObject(), source = NSObject()
        var evaluated = 0
        func measure() -> Double { evaluated += 1; return 8 }
        PerfLog.stages.record(.draw, ms: measure())
        PerfLog.stages.recordGPUBackpressure()
        precondition(evaluated == 0 && PerfLog.isEmpty && PerfLog.stages.counterSummary().contains("gpuBusy=0"))
        precondition(PerfLog.setRecording(true, owner: a))
        PerfLog.stages.record(.draw, ms: measure())
        precondition(!PerfLog.setRecording(true, owner: a) && evaluated == 1)
        PerfLog.record(frameMs: 16, lowFPS: 30, sim: "day\t42\nfps", gestureColumns: nil)
        PerfLog.recordPresentation(at: 100.2, input: 100.18, hz: 60, segment: 1, source: source)
        Clock.now = 100.5
        PerfLog.record(frameMs: 16, lowFPS: 30, sim: "", gestureColumns: "60\t0\t\t1\t20")
        precondition(PerfLog.stages.summaryLine().contains("gesture_present="))
        precondition(PerfLog.setRecording(true, owner: b) && !PerfLog.setRecording(false, owner: a))
        precondition(PerfLog.stages.summaryLine().isEmpty)
        precondition(PerfLog.setRecording(false, owner: b))
        PerfLog.stages.record(.gpu, ms: measure())
        precondition(evaluated == 1 && !PerfLog.isEmpty)
        guard let exported = PerfLog.export() else { fatalError("export failed") }
        let content = try String(contentsOf: exported, encoding: .utf8)
        let rows = content.components(separatedBy: "\n")
        for row in rows.prefix(3) { precondition(row.components(separatedBy: "\t").count == 15) }
        precondition(rows[1].contains("day 42 fps") && rows[2].contains("gesture_present="))
        print("PASS 718 foreground timing, ring wrap, real samples, disabled profiling, TSV")
    }
}
"""

if __name__ == "__main__":
    source = (RENDER / "PerfLog.swift").read_text(encoding="utf-8-sig")
    source = source.replace("import UIKit", PLATFORM).replace("ProcessInfo.processInfo.thermalState", "ObservedHeat.fair")
    with tempfile.TemporaryDirectory(prefix="lgj-718-") as folder:
        probe = Path(folder) / "Probe.swift"
        probe.write_text(source + "\n" + CHECKS, encoding="utf-8")
        binary = Path(folder) / ("probe.exe" if os.name == "nt" else "probe")
        subprocess.run(["swiftc", "-swift-version", "5", "-parse-as-library",
                        RENDER / "MapPerformanceHistory.swift", probe, "-o", binary], check=True)
        subprocess.run([binary], check=True, env=dict(os.environ, TMP=folder, TEMP=folder, TMPDIR=folder))
