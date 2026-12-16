// The runner injects the actual pre-change and current playSfx functions. See SoundEffectQueueProbe.mjs.
import Foundation
import Dispatch

private typealias InkSound = InkEffect
private enum ShotTour { static let on = false }

private final class Trace: @unchecked Sendable {
    let lock = NSLock()
    let progressed = DispatchSemaphore(value: 0)
    let resume = DispatchSemaphore(value: 0)
    private var entries = [String]()
    private var pauseAt = ""
    private var lag: TimeInterval = 0
    private var onMain = 0

    func block(_ label: String) { lock.withLock { pauseAt = label } }
    func delay(_ value: TimeInterval) { lock.withLock { lag = value } }
    func record(_ label: String) {
        let (wait, delay) = lock.withLock {
            if Thread.isMainThread { onMain += 1 }
            entries.append(label)
            let blocked = pauseAt == label
            if blocked { pauseAt = "" }
            return (blocked, label.hasPrefix("read/") ? lag : 0)
        }
        progressed.signal()
        if wait { precondition(resume.wait(timeout: .now() + 5) == .success) }
        if delay > 0 { Thread.sleep(forTimeInterval: delay) }
    }
    func count(_ label: String) -> Int { lock.withLock { entries.filter { $0.hasPrefix(label) }.count } }
    func callsOnMain() -> Int { lock.withLock { onMain } }
    func wait(_ label: String, _ target: Int = 1) {
        let end = DispatchTime.now() + 5
        while count(label) < target {
            precondition(progressed.wait(timeout: end) == .success, "timed out: " + label)
        }
    }
}

/// Actual packaged PCM16/22,050 Hz mono data. A simple sample duplication to 44,100 Hz stereo
/// gives identical portable CPU work to both paths without claiming to emulate AVAudioConverter.
private final class Reader: EffectOutput {
    let trace: Trace
    var pcm: [InkEffect: [Float]] = [:]
    var era = ""
    init(_ trace: Trace) { self.trace = trace; trace.record("created") }
    func prepare(_ sound: InkEffect, settings: EffectSettings) -> Bool {
        if pcm[sound] != nil { return true }
        era = settings.era
        trace.record("read/" + sound.rawValue)
        let file = URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent(sound.rawValue + ".wav")
        guard let bytes = try? Data(contentsOf: file), bytes.count > 44,
              String(decoding: bytes[0..<4], as: UTF8.self) == "RIFF",
              String(decoding: bytes[36..<40], as: UTF8.self) == "data",
              bytes[20] == 1, bytes[22] == 1, bytes[24] == 34, bytes[25] == 86, bytes[34] == 16 else { return false }
        var samples = [Float](repeating:0, count:(bytes.count - 44) * 2)
        for p in stride(from:44, to:bytes.count, by:2) {
            let x = Float(Int16(bitPattern: UInt16(bytes[p]) | UInt16(bytes[p+1]) << 8)) / 32768
            let i = (p - 44) * 2
            samples[i] = x
            samples[i + 1] = x
            samples[i + 2] = x
            samples[i + 3] = x
        }
        pcm[sound] = samples
        trace.record("loaded/" + sound.rawValue)
        return true
    }
    func start() -> Bool { trace.record("start"); return true }
    func setVolume(_ value: Float) { trace.record("volume/\(value)") }
    func play(_ sound: InkEffect, gain: Float, volume: Float) {
        precondition(pcm[sound]?.isEmpty == false)
        trace.record("play/\(sound.rawValue)/\(era)/\(volume)/\(gain)")
    }
    func stop() { trace.record("stop") }
}

private struct Options: OptionSet {
    let rawValue: Int
    static let interrupts = Options(rawValue:1)
}

private final class AVAudioPlayerNode {
    let reader: Reader
    var isPlaying = false
    var volume: Float = 0
    init(_ reader: Reader) { self.reader = reader }
    func scheduleBuffer(_ sound: InkEffect, at: Int?, options: Options, completionHandler: (() -> Void)?) {
        reader.play(sound, gain:volume, volume:0.58)
    }
    func play() { isPlaying = true }
}

private final class Legacy {
    var sfx = true, sfxVolume = 0.58, sfxVoiceCursor = 0
    var sfxMixer = Mixer()
    struct Mixer { var outputVolume: Float = 0 }
    let reader: Reader
    var sfxVoices: [AVAudioPlayerNode]
    init(_ trace: Trace) {
        let output = Reader(trace)
        reader = output
        sfxVoices = (0..<6).map { _ in AVAudioPlayerNode(output) }
    }
    func due(_ id: String, _ gap: Double) -> Bool { true }
    func ensureSfxEngine() -> Bool { reader.start() }
    func loadSfxBuffer(_ sound: InkSound) -> InkEffect? {
        reader.prepare(sound, settings:EffectSettings()) ? sound : nil
    }
    // LEGACY_ENTRY
}

private final class Current {
    var sfx = true, sfxVolume = 0.58
    var effectSession = EffectSession(started:true)
    let effects: SoundEffectQueue<Reader>
    init(_ trace: Trace) { effects = SoundEffectQueue { Reader(trace) } }
    func configureEffects() {
        effects.configure(EffectSettings(enabled:sfx, volume:Float(sfxVolume), lowPower:true))
    }
    func due(_ id: String, _ gap: Double) -> Bool { true }
    // CURRENT_ENTRY
}

@main private enum EffectProbe {
    static func compare(cold: Bool, lag: TimeInterval, count: Int) {
        let a = Trace(), b = Trace()
        a.delay(lag); b.delay(lag)
        let before = Legacy(a), after = Current(b)
        after.configureEffects()
        var legacy = [Double](), recent = [Double]()
        func timed(_ action: () -> Void) -> Double {
            let now = DispatchTime.now().uptimeNanoseconds
            action()
            return Double(DispatchTime.now().uptimeNanoseconds - now) / 1000
        }
        if !cold {
            before.playSfx(.scroll, gain:0.55)
            after.playSfx(.scroll, gain:0.55)
            b.wait("play/sfx-scroll")
        }
        for i in 1...count {
            if cold {
                before.reader.pcm.removeAll()
                after.effects.configure(EffectSettings(enabled:true, volume:0.58, lowPower:true), reset:true)
            }
            legacy.append(timed { before.playSfx(.scroll, gain:0.55) })
            recent.append(timed { after.playSfx(.scroll, gain:0.55) })
            b.wait("play/sfx-scroll", i + (cold ? 0 : 1))
        }
        func report(_ measurements:[Double]) -> String {
            let sorted = measurements.sorted()
            return [sorted[(count-1)/2],sorted[Int(ceil(Double(count)*0.95))-1],sorted[count-1]].map { String(format:"%.2f",$0) }.joined(separator:"/")
        }
        precondition(a.count("read/") == (cold ? count : 1) && a.count("read/") == b.count("read/"))
        precondition(a.callsOnMain() > 0 && b.callsOnMain() == 0)
        print("cold=\(cold) simulatedLagMs=\(lag*1000) N=\(count) caller us P50/P95/max legacy=\(report(legacy)) updated=\(report(recent)) WAV reads=\(a.count("read/")) each")
    }

    static func main() {
        compare(cold:true, lag:0, count:80)
        compare(cold:false, lag:0, count:80)
        compare(cold:true, lag:0.025, count:20)
        var session = EffectSession()
        precondition(!session.available)
        session.started = true
        session.interrupted = true
        precondition(!session.available && !session.resumeOnGesture(.scroll))
        session.interruptionEnded(mayResume:true)
        precondition(session.available)
        session.interruptionEnded(mayResume:false)
        precondition(!session.available && !session.resumeOnGesture(.herald) && !session.resumeOnGesture(.clash))
        precondition(session.resumeOnGesture(.seal) && session.available)
        session.active = false
        session.interrupted = true
        session.becameActive()
        precondition(!session.available && session.resumeOnGesture(.scroll))
        let log = Trace(), audio = Current(log), q = audio.effects
        var settings = EffectSettings(enabled:true, volume:0.58)
        q.configure(settings)
        log.wait("loaded/sfx-seal")
        precondition(log.count("read/") == 2 && log.count("start") == 0)
        for sound in InkEffect.allCases {
            q.play(sound, gain:0.6)
            log.wait("play/" + sound.rawValue)
        }
        precondition(log.count("read/") == 7)
        log.block("start")
        q.play(.scroll, gain:0.3)
        log.wait("start", 8)
        q.cancel(.scroll)
        log.resume.signal()
        q.play(.herald, gain:1)
        log.wait("play/sfx-herald",2)
        precondition(log.count("play/sfx-scroll") == 1)

        let late = Trace(), lane = SoundEffectQueue { Reader(late) }
        settings.lowPower = true
        lane.configure(settings)
        late.block("read/sfx-scroll")
        lane.play(.scroll, gain:0.5)
        late.wait("read/sfx-scroll")
        settings.enabled = false
        lane.configure(settings)
        late.resume.signal()
        late.wait("stop")
        precondition(late.count("play/") == 0 && late.count("start") == 0 && late.count("read/") == 1)
        settings.enabled = true
        settings.volume = 0
        lane.configure(settings)
        lane.play(.herald, gain:1)
        settings.volume = 0.58
        lane.configure(settings)
        late.block("read/sfx-anchor")
        lane.play(.anchor, gain:0.5)
        late.wait("read/sfx-anchor")
        settings.studio = true
        settings.era = "medieval"
        lane.configure(settings)
        late.resume.signal()
        late.block("read/sfx-seal")
        lane.play(.seal, gain:0.5)
        late.wait("read/sfx-seal")
        settings.volume = 0.25
        lane.configure(settings)
        late.resume.signal()
        late.wait("play/sfx-seal/medieval/0.25/0.5")
        precondition(late.count("play/") == 1)
        late.block("read/sfx-march")
        lane.play(.march, gain:1)
        late.wait("read/sfx-march")
        lane.play(.march, gain:0.6)
        late.resume.signal()
        late.wait("play/sfx-march/medieval/0.25/0.6")
        precondition(late.count("play/sfx-march") == 1)
        late.block("read/sfx-cannon")
        lane.play(.cannon, gain:0.7)
        late.wait("read/sfx-cannon")
        Thread.sleep(forTimeInterval:0.21)
        late.resume.signal()
        lane.play(.seal, gain:0.5)
        late.wait("play/sfx-seal",2)
        precondition(late.count("play/sfx-cannon") == 0)
        precondition(log.callsOnMain() == 0 && late.callsOnMain() == 0)
        print("PASS 7 WAV files, prewarm, low power, mute, interruption/reset, profile, volume, supersession, expiry and cancelled scroll")
    }
}
