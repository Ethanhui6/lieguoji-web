import Foundation
import Dispatch

enum InkEffect: String, CaseIterable, Sendable {
    case seal = "sfx-seal"
    case scroll = "sfx-scroll"
    case anchor = "sfx-anchor"
    case march = "sfx-march"
    case clash = "sfx-clash"
    case cannon = "sfx-cannon"
    case herald = "sfx-herald"
}

/// UI state only. After a service reset or a denied automatic resume, simulation news
/// must not wake audio before the player interacts with the app.
struct EffectSession {
    var started = false
    var active = true
    var interrupted = false
    var awaitingGesture = false

    var available: Bool { started && active && !interrupted && !awaitingGesture }

    mutating func becameActive() {
        if !active && interrupted {
            // iOS may omit the end notification while an app is suspended.
            interrupted = false
            awaitingGesture = true
        }
        active = true
    }

    mutating func interruptionEnded(mayResume: Bool) {
        interrupted = false
        if !mayResume { awaitingGesture = true }
    }

    mutating func resumeOnGesture(_ sound: InkEffect) -> Bool {
        guard started, active, !interrupted, awaitingGesture,
              sound == .scroll || sound == .seal || sound == .anchor || sound == .march else { return false }
        awaitingGesture = false
        return true
    }
}

struct EffectSettings: Equatable, Sendable {
    var enabled = false
    var volume: Float = 0
    var studio = false
    var era = ""
    var lowPower = false

    var audible: Bool { enabled && volume > 0 }
}

/// Created and used exclusively by the serial queue. No PCM, player or engine crosses queues.
protocol EffectOutput: AnyObject {
    func prepare(_ sound: InkEffect, settings: EffectSettings) -> Bool
    func start() -> Bool
    func play(_ sound: InkEffect, gain: Float, volume: Float)
    func setVolume(_ value: Float)
    func stop()
}

/// The lock protects only small request metadata. Never hold it across file or audio operations.
/// Generation changes also invalidate work that was already decoding when the user muted audio.
final class SoundEffectQueue<Output: EffectOutput>: @unchecked Sendable {
    private let queue = DispatchQueue(label: "lieguoji.sfx", qos: .userInitiated)
    private let create: @Sendable () -> Output
    private let lock = NSLock()
    private var settings = EffectSettings()
    private var generation: UInt64 = 0
    private var serial: [InkEffect: UInt64] = [:]
    // Worker-only, including its initialization and shutdown.
    private var output: Output?
    private var activeGeneration: UInt64?

    init(create: @escaping @Sendable () -> Output) {
        self.create = create
    }

    /// Single producer (GameFeel on MainActor). The worker checks a snapshot on every slow boundary.
    func configure(_ value: EffectSettings, reset: Bool = false) {
        let update: (UInt64, Bool)? = lock.withLock {
            let old = settings
            guard reset || old != value else { return nil }
            let replace = reset || old.audible != value.audible || old.studio != value.studio
                || old.era != value.era
            settings = value
            if replace { generation &+= 1 }
            return (generation, replace || (old.lowPower && !value.lowPower))
        }
        guard let (epoch, warm) = update else { return }
        queue.async { [self] in
            guard let current = validSettings(epoch) else { return }
            activate(epoch)
            guard current.audible else { return }
            output?.setVolume(current.volume)
            // Never start the device during warm-up. Under Low Power Mode prepare on demand.
            guard warm, !current.lowPower else { return }
            for sound in [InkEffect.scroll, .seal] {
                guard let config = validSettings(epoch), config.audible, !config.lowPower else { break }
                _ = backend().prepare(sound, settings: config)
            }
        }
    }

    func cancel(_ sound: InkEffect) {
        lock.withLock { serial[sound, default: 0] &+= 1 }
    }

    func play(_ sound: InkEffect, gain: Float) {
        let requested = DispatchTime.now().uptimeNanoseconds
        let ticket: (UInt64, UInt64)? = lock.withLock {
            guard settings.audible else { return nil }
            serial[sound, default: 0] &+= 1
            return (generation, serial[sound, default: 0])
        }
        guard let (epoch, number) = ticket else { return }
        queue.async { [self] in
            // Drop stale taps instead of replaying the backlog after a slow cold start.
            func current() -> EffectSettings? {
                guard DispatchTime.now().uptimeNanoseconds &- requested <= 180_000_000 else { return nil }
                return lock.withLock {
                    guard generation == epoch, serial[sound] == number, settings.audible else { return nil }
                    return settings
                }
            }
            guard let config = current() else { return }
            activate(epoch)
            let audio = backend()
            guard audio.prepare(sound, settings: config), current() != nil,
                  audio.start(), let latest = current() else { return }
            audio.play(sound, gain: gain, volume: latest.volume)
        }
    }

    private func validSettings(_ epoch: UInt64) -> EffectSettings? {
        lock.withLock { generation == epoch ? settings : nil }
    }

    private func activate(_ epoch: UInt64) {
        dispatchPrecondition(condition: .onQueue(queue))
        if activeGeneration != epoch {
            output?.stop()
            output = nil
            activeGeneration = epoch
        }
    }

    private func backend() -> Output {
        dispatchPrecondition(condition: .onQueue(queue))
        if let output { return output }
        let new = create()
        output = new
        return new
    }
}
