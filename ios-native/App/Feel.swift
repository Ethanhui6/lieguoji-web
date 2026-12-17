import SwiftUI
import AVFoundation
import UIKit
import LieguojiCore

/// Sound and touch: the original's background music (RandomMusicPlayer: its five tracks in random
/// order, one after another), haptic feedback, and the switches for both and for particle effects.
@MainActor final class GameFeel: NSObject, ObservableObject, AVAudioPlayerDelegate {
    static let shared = GameFeel()

    @Published var music: Bool { didSet { store(); music ? play() : fadeOut() } }
    @Published var volume: Double { didSet { store(); player?.volume = Float(volume) } }
    @Published var sfx: Bool { didSet { store(); configureEffects() } }
    @Published var sfxVolume: Double { didSet { store(); configureEffects() } }
    /// v11.0.0 音画方案：默认 `"classic"`（5 首原作实录交响配乐 + 多声道零爆音木石金铁拟音）；可选 `"studio"`（需热更重制母带）。
    @Published var audioProfile: String { didSet { store(); reloadAudioEngine() } }
    @Published var haptics: Bool { didSet { store() } }
    @Published var particles: Bool { didSet { store(); EffectsView.particles = particles } }
    /// Opening a big panel pauses the world (and the map redraws at 30 fps) until it closes.
    @Published var pauseInMenus: Bool { didSet { store() } }
    @Published var showLaunchBriefing: Bool { didSet { store() } }
    @Published private(set) var track = ""

    typealias InkSound = InkEffect

    static let tracks = ["deplasa-pe", "final-stance", "guild-of-adventurers", "land-of-heroes", "wonders-and-mysteries-alt"]
    static let trackNames = ["deplasa-pe": "Deplasa Pe", "final-stance": "Final Stance", "guild-of-adventurers": "Guild of Adventurers",
                             "land-of-heroes": "Land of Heroes", "wonders-and-mysteries-alt": "Wonders and Mysteries",
                             "era-antiquity-1": "编钟古韵 · 青铜纪元交响", "era-antiquity-2": "战车金戈 · 远古征伐乐章", "era-antiquity-3": "礼乐大同 · 青铜终章", "era-antiquity-4": "山河赋 · 华夏远古变奏",
                             "era-medieval-1": "丝路胡笳 · 中古礼乐", "era-medieval-2": "铁骑长歌 · 封建史诗", "era-medieval-3": "盛世朝议 · 中古变奏", "era-medieval-4": "长安月 · 丝路夜曲",
                             "era-gunpowder-1": "远洋战鼓 · 线列交响", "era-gunpowder-2": "炮火海权 · 帝国远征", "era-gunpowder-3": "启蒙长风 · 航海终章", "era-gunpowder-4": "维也纳华章 · 帝国进行曲",
                             "era-ww1-1": "铁血战壕 · 工业号角", "era-ww1-2": "无畏海疆 · 大战序曲", "era-ww1-3": "凡尔赛余晖 · 工业挽歌", "era-ww1-4": "马恩河晨雾 · 弦乐挽歌",
                             "era-ww2-1": "钢铁风暴 · 二战史诗", "era-ww2-2": "决战风云 · 太平洋与东线", "era-ww2-3": "破晓凯歌 · 大战终章", "era-ww2-4": "山河不屈 · 抗战交响诗",
                             "era-modern-1": "铁幕电波 · 冷战深空", "era-modern-2": "多极穹顶 · 现代风云", "era-modern-3": "星河远望 · 世纪新章", "era-modern-4": "和平曙光 · 宏大终章"]
    @Published private(set) var activeEraAudio: String = ""
    private var player: AVAudioPlayer?
    private let effects = SoundEffectQueue { InkEffectOutput() }
    private var effectSession = EffectSession()
    private var queue: [String] = []

    /// 仅当热更 v8+ 重制母带标记 `AudioHD/studio-master-v8.json` 存在且用户主动选择重制方案时启用时代交响/拟音。
    private var hasV8StudioMaster: Bool {
        let marker = HotPackManager.rootURL.appendingPathComponent("AudioHD/studio-master-v8.json")
        return FileManager.default.fileExists(atPath: marker.path)
    }

    private var useStudioAudio: Bool {
        audioProfile == "studio" && hasV8StudioMaster
    }

    private func configureEffects(reset: Bool = false) {
        let settings = EffectSettings(
            enabled: effectSession.available && sfx && !ShotTour.on,
            volume: Float(sfxVolume), studio: audioProfile == "studio", era: activeEraAudio,
            lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled
        )
        effects.configure(settings, reset: reset)
    }

    private func observeAudio() {
        let center = NotificationCenter.default
        for name in [UIApplication.willResignActiveNotification, UIApplication.didBecomeActiveNotification,
                     AVAudioSession.interruptionNotification, AVAudioSession.routeChangeNotification,
                     AVAudioSession.mediaServicesWereResetNotification, .NSProcessInfoPowerStateDidChange] {
            center.addObserver(self, selector: #selector(audioChanged(_:)), name: name, object: nil)
        }
    }

    /// Notifications can originate on an audio thread. Copy just the scalar reason to the UI actor.
    @objc nonisolated private func audioChanged(_ note: Notification) {
        let name = note.name
        let type = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
        let options = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
        let reason = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            switch name {
            case UIApplication.willResignActiveNotification:
                self.effectSession.active = false
            case UIApplication.didBecomeActiveNotification:
                self.effectSession.becameActive()
            case AVAudioSession.interruptionNotification:
                guard let type, let event = AVAudioSession.InterruptionType(rawValue: type) else { return }
                if event == .began {
                    self.effectSession.interrupted = true
                } else if event == .ended {
                    self.effectSession.interruptionEnded(
                        mayResume: AVAudioSession.InterruptionOptions(rawValue: options).contains(.shouldResume)
                    )
                }
            case AVAudioSession.routeChangeNotification:
                guard let reason, let route = AVAudioSession.RouteChangeReason(rawValue: reason),
                      route == .oldDeviceUnavailable || route == .newDeviceAvailable || route == .routeConfigurationChange else { return }
                self.configureEffects(reset: true)
                return
            case AVAudioSession.mediaServicesWereResetNotification:
                self.effectSession.interruptionEnded(mayResume: false)
                self.configureEffects(reset: true)
                self.configureAudioSession(activate: false)
                return
            default: break // Re-evaluate the current Low Power Mode.
            }
            self.configureEffects()
        }
    }

    func cancelScrollSound() {
        effects.cancel(.scroll)
    }

    func reloadAudioEngine() {
        configureEffects(reset: true)
        queue.removeAll()
        if music {
            player?.stop()
            player = nil
            play()
        }
    }

    /// 切换历史时代时按当前音画方案切曲（经典原作 5 首交响原声 / 重制时代交响），离场传空串清理时代状态。
    func setHistoricalEra(_ eraId: String) {
        let clean = eraId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean != activeEraAudio else { return }
        activeEraAudio = clean
        configureEffects(reset: true)
        guard useStudioAudio, !clean.isEmpty else { return }
        let eraTrack1 = "era-\(clean)-1"
        let eraTrack2 = "era-\(clean)-2"
        let eraTrack3 = "era-\(clean)-3"
        let eraTrack4 = "era-\(clean)-4"
        for t in [eraTrack4, eraTrack3, eraTrack2] where hotPackEraTrackURL(t) != nil {
            queue.removeAll { $0 == t }
            queue.insert(t, at: 0)
        }
        if music, let url = hotPackEraTrackURL(eraTrack1) {
            player?.stop()
            player = nil
            startTrack(name: eraTrack1, url: url)
        }
    }

    private func hotPackEraTrackURL(_ name: String) -> URL? {
        guard useStudioAudio else { return nil }
        for ext in ["m4a", "wav", "caf"] {
            if let u = HotPackManager.resourceURL(name: name, ext: ext, subdirectory: "AudioHD/Music") {
                return u
            }
        }
        return nil
    }

    private override init() {
        let d = UserDefaults.standard
        music = d.object(forKey: "feel.music") as? Bool ?? true
        volume = d.object(forKey: "feel.volume") as? Double ?? 0.55
        sfx = d.object(forKey: "feel.sfx") as? Bool ?? true
        sfxVolume = d.object(forKey: "feel.sfxVolume") as? Double ?? 0.58
        // v11.0.0：默认回归经典实录交响配乐 + 零爆音拟音引擎（一次性把 v10 旧默认值 "studio" 迁回 "classic"）
        if !d.bool(forKey: "feel.audioProfile.v11Migrated") {
            d.set(true, forKey: "feel.audioProfile.v11Migrated")
            d.set("classic", forKey: "feel.audioProfile")
            audioProfile = "classic"
        } else {
            audioProfile = d.string(forKey: "feel.audioProfile") ?? "classic"
        }
        haptics = d.object(forKey: "feel.haptics") as? Bool ?? true
        particles = d.object(forKey: "feel.particles") as? Bool ?? true
        pauseInMenus = d.object(forKey: "feel.pauseInMenus") as? Bool ?? true
        showLaunchBriefing = d.object(forKey: "feel.showLaunchBriefing") as? Bool ?? false
        super.init()
        EffectsView.particles = particles
    }
    private func store() {
        let d = UserDefaults.standard
        d.set(music, forKey: "feel.music"); d.set(volume, forKey: "feel.volume")
        d.set(sfx, forKey: "feel.sfx"); d.set(sfxVolume, forKey: "feel.sfxVolume")
        d.set(audioProfile, forKey: "feel.audioProfile")
        d.set(haptics, forKey: "feel.haptics"); d.set(particles, forKey: "feel.particles"); d.set(pauseInMenus, forKey: "feel.pauseInMenus")
        d.set(showLaunchBriefing, forKey: "feel.showLaunchBriefing")
    }

    // MARK: music

    /// Starts the music if it is on (ambient: it mixes with other audio and follows the silent switch).
    func start() {
        if !effectSession.started {
            observeAudio()
            effectSession.started = true
        }
        configureAudioSession()
        configureEffects()
        if music && player == nil { play() }
    }

    private func configureAudioSession(activate: Bool = true) {
        try? AVAudioSession.sharedInstance().setCategory(.ambient, mode: .default)
        // A longer audio buffer: under a busy simulation the music no longer drops samples (heard as crackle).
        try? AVAudioSession.sharedInstance().setPreferredIOBufferDuration(0.046)
        if activate { try? AVAudioSession.sharedInstance().setActive(true) }
    }
    private var musicFetchTask: Task<Void, Never>?
    func next() { musicFetchTask?.cancel(); player?.stop(); player = nil; play() }
    private func play() {
        guard music else { return }
        if let player, !player.isPlaying { player.play(); fade(to: Float(volume)); return }
        if player != nil { return }
        if queue.isEmpty {
            var pool = Self.tracks.shuffled()
            if !activeEraAudio.isEmpty {
                for idx in [4, 3, 2, 1] {
                    let tk = "era-\(activeEraAudio)-\(idx)"
                    if hotPackEraTrackURL(tk) != nil { pool.insert(tk, at: 0) }
                }
            }
            queue = pool
        }
        let name = queue.removeFirst()
        if let url = hotPackEraTrackURL(name) ?? HotPackManager.resourceURL(name: name, ext: "m4a", subdirectory: "Music") {
            startTrack(name: name, url: url)
            return
        }
        // 配乐已瘦身移至腾讯云：按需后台拉取当前曲目并永久缓存在本地，下载完成自动渐入播放
        musicFetchTask?.cancel()
        track = (Self.trackNames[name] ?? name) + "（云端缓冲中…）"
        musicFetchTask = Task { @MainActor [weak self] in
            guard let url = await HotPackManager.fetchOnDemand(path: "Music/\(name).m4a") else {
                self?.track = ""
                return
            }
            guard let self, self.music, self.player == nil, !Task.isCancelled else { return }
            self.startTrack(name: name, url: url)
        }
    }
    private func startTrack(name: String, url: URL) {
        guard let p = try? AVAudioPlayer(contentsOf: url) else { return }
        p.delegate = self; p.volume = 0; p.prepareToPlay(); p.play()
        player = p; track = Self.trackNames[name] ?? name
        fade(to: Float(volume))
    }
    private func fade(to v: Float) { player?.setVolume(v, fadeDuration: 1.5) }
    private func fadeOut() {
        guard let p = player else { return }
        p.setVolume(0, fadeDuration: 0.8)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.85) { [weak self] in if self?.music == false { p.pause() } }
    }
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in self.player = nil; self.play() }
    }

    // MARK: haptics & antique SFX

    private let light = UIImpactFeedbackGenerator(style: .light), heavy = UIImpactFeedbackGenerator(style: .heavy), rigid = UIImpactFeedbackGenerator(style: .rigid)
    private let notice = UINotificationFeedbackGenerator()
    func playSfx(_ sound: InkSound, gain: Float = 1.0) {
        guard sfx, sfxVolume > 0, !ShotTour.on else { return }
        if effectSession.resumeOnGesture(sound) { configureEffects() }
        guard effectSession.available else { return }
        guard due("sfx.\(sound.rawValue)", sound == .seal ? 0.06 : 0.22) else { return }
        effects.play(sound, gain: gain)
    }
    func tap() { if haptics { light.impactOccurred() }; playSfx(.seal, gain: 0.42) }
    func scrollOpen() {
        if haptics { GiltHaptics.shared.pageOpen() }
        playSfx(.scroll, gain: 0.55)
    }
    func orderMarch() { if haptics { rigid.impactOccurred(intensity: 0.7) }; playSfx(.march, gain: 0.75) }
    func orderAnchor() { if haptics { rigid.impactOccurred(intensity: 0.65) }; playSfx(.anchor, gain: 0.72) }
    /// A new battle: at most once every eight seconds (with many armies a new fight began every step,
    /// and the phone buzzed without pause).
    func clash() {
        if due("clash", 8) {
            if haptics { rigid.impactOccurred(intensity: 0.6) }
            playSfx(.clash, gain: 0.58)
        }
    }
    func cannon() {
        if due("cannon", 6) {
            if haptics { heavy.impactOccurred(intensity: 0.55) }
            playSfx(.cannon, gain: 0.65)
        }
    }
    /// News of the world (a war, a peace, a fall): at most once every five seconds, each kind.
    func news(_ kind: UINotificationFeedbackGenerator.FeedbackType) {
        if due("news", 5) {
            if haptics { notice.notificationOccurred(kind) }
            playSfx(kind == .warning ? .clash : .herald, gain: 0.62)
        }
    }
    func newsTap() {
        if due("news", 5) {
            if haptics { light.impactOccurred(intensity: 0.6) }
            playSfx(.herald, gain: 0.48)
        }
    }
    private var last = [String: CFTimeInterval]()
    private func due(_ key: String, _ gap: CFTimeInterval) -> Bool {
        let now = CACurrentMediaTime()
        if let t = last[key], now - t < gap { return false }
        last[key] = now; return true
    }
    func notify(_ kind: UINotificationFeedbackGenerator.FeedbackType) { if haptics { notice.notificationOccurred(kind) } }
}

/// The effect queue constructs this graph lazily. All audio nodes, format conversion and
/// buffer ownership stay on that queue, including stop and disposal during a bank change.
private final class InkEffectOutput: EffectOutput {
    private let engine = AVAudioEngine()
    private let mixer = AVAudioMixerNode()
    private var voices = [AVAudioPlayerNode]()
    private var cursor = 0
    private var buffers = [InkEffect: AVAudioPCMBuffer]()
    private var format: AVAudioFormat?

    private func prepareGraph() -> AVAudioFormat? {
        if let format { return format }
        let hardware = engine.mainMixerNode.outputFormat(forBus: 0)
        guard let target = AVAudioFormat(standardFormatWithSampleRate: max(44_100, hardware.sampleRate),
                                         channels: 2) else { return nil }
        engine.attach(mixer)
        engine.connect(mixer, to: engine.mainMixerNode, format: target)
        voices = (0..<6).map { _ in
            let node = AVAudioPlayerNode()
            engine.attach(node)
            engine.connect(node, to: mixer, format: target)
            return node
        }
        engine.prepare()
        format = target
        return target
    }

    private func url(_ sound: InkEffect, settings: EffectSettings) -> URL? {
        if settings.studio && FileManager.default.fileExists(
            atPath: HotPackManager.rootURL.appendingPathComponent("AudioHD/studio-master-v8.json").path) {
            if !settings.era.isEmpty,
               let era = HotPackManager.resourceURL(name: "\(sound.rawValue)-\(settings.era)", ext: "wav", subdirectory: "AudioHD/SFX") {
                return era
            }
            if let master = HotPackManager.resourceURL(name: sound.rawValue, ext: "wav", subdirectory: "AudioHD/SFX") {
                return master
            }
        }
        return HotPackManager.resourceURL(name: sound.rawValue, ext: "wav", subdirectory: "Audio")
            ?? Bundle.main.url(forResource: sound.rawValue, withExtension: "wav")
    }

    func prepare(_ sound: InkEffect, settings: EffectSettings) -> Bool {
        if buffers[sound] != nil { return true }
        guard let target = prepareGraph(), let url = url(sound, settings: settings),
              let file = try? AVAudioFile(forReading: url),
              let frames = AVAudioFrameCount(exactly: file.length), frames > 0,
              let input = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: frames) else { return false }
        do { try file.read(into: input) } catch { return false }
        guard input.frameLength > 0 else { return false }
        let source = input.format
        if source.isEqual(target) {
            buffers[sound] = input
            return true
        }
        let capacity = ceil(Double(input.frameLength) * target.sampleRate / max(1, source.sampleRate)) + 64
        guard let count = AVAudioFrameCount(exactly: capacity),
              let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: count),
              let converter = AVAudioConverter(from: source, to: target) else { return false }
        var consumed = false
        var error: NSError?
        let result = converter.convert(to: output, error: &error) { _, status in
            if consumed {
                status.pointee = .endOfStream
                return nil
            }
            consumed = true
            status.pointee = .haveData
            return input
        }
        guard result != .error, error == nil, output.frameLength > 0 else { return false }
        buffers[sound] = output
        return true
    }

    func start() -> Bool {
        if !engine.isRunning {
            do {
                try AVAudioSession.sharedInstance().setActive(true)
                try engine.start()
            } catch { return false }
        }
        return engine.isRunning
    }

    func setVolume(_ value: Float) {
        mixer.outputVolume = value
    }

    func play(_ sound: InkEffect, gain: Float, volume: Float) {
        guard engine.isRunning, let buffer = buffers[sound], !voices.isEmpty else { return }
        let node: AVAudioPlayerNode
        if let idle = voices.first(where: { !$0.isPlaying }) {
            node = idle
        } else {
            node = voices[cursor % voices.count]
            cursor &+= 1
        }
        setVolume(volume)
        node.volume = max(0.05, min(1.2, gain))
        node.scheduleBuffer(buffer, at: nil, options: .interrupts, completionHandler: nil)
        if !node.isPlaying { node.play() }
    }

    func stop() {
        for voice in voices { voice.stop() }
        engine.stop()
    }
}

/// 在线计算服务器与云端存档（v9 真·网游级微步主动推流架构）：
/// 统一服务器与云端设置面板（v38.7.4：去除内部协议术语，整合本机离线/云端托管、多线路测速、自定义计算服、自定义平台地址与连通诊断）。
struct RemoteSettings: View {
    @ObservedObject var model: GameModel
    @State private var directAddress = NativeHost.savedDirectAddress
    @State private var platformURL = UserDefaults.standard.string(forKey: "platform.baseURL") ?? ""
    @State private var roomCode = UserDefaults.standard.string(forKey: "remote.roomCode") ?? ""
    @State private var busy = false
    @State private var diagnosing = false
    @State private var cloudUploading = false
    @State private var message = ""
    @State private var messageGood = false
    @State private var advanced = false
    @State private var showRoutesSheet = false

    private var statusTitle: String {
        if model.remoteAddress != nil {
            let rtt = model.remoteRTTMs.map { " · \($0)ms" } ?? ""
            return "云端推演已连接\(rtt)"
        }
        if model.remoteReconnecting { return "正在后台重连云端（本机正常游玩）" }
        return model.autoRemote ? "云端推演待命中" : "本机单机模式 · 零延迟"
    }
    private var statusSubtitle: String {
        if let addr = model.remoteAddress {
            return "当前节点：\(addr) · 断线自动无感续连，进度不丢失"
        }
        if model.remoteReconnecting { return "重连期间自动由手机本地顺畅推演，无需手动等待" }
        return model.autoRemote ? "大地图可交由服务器分担运算，省电低发热挂机" : "当前完全在本机离线运算，操作即时响应，可随时切至云端托管"
    }

    var body: some View {
        Group2 {
            HStack(spacing: 10) {
                Circle()
                    .fill(model.remoteAddress != nil ? Theme.jade : (model.remoteReconnecting || model.autoRemote) ? Theme.gold.opacity(0.85) : Theme.ink.opacity(0.25))
                    .frame(width: 9, height: 9)
                VStack(alignment: .leading, spacing: 2) {
                    Text(statusTitle).font(Theme.body).foregroundStyle(Theme.ink).monospacedDigit()
                    Text(statusSubtitle).font(Theme.caption).foregroundStyle(Theme.ink2).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 6)
                if busy { InkBusy().frame(width: 48) }
                else if model.remoteAddress == nil {
                    Button {
                        GameFeel.shared.tap()
                        busy = true; message = ""
                        Task {
                            let ok = await model.findComputerNow()
                            busy = false
                            messageGood = ok
                            message = ok ? "已接通在线计算服务器，大地图将由服务器分担运算。" : "暂未连上服务器：可在下方展开「自定义服务器」填写地址，或保持本机单机运行。"
                            GameFeel.shared.notify(ok ? .success : .warning)
                        }
                    } label: {
                        Text("立即连接")
                            .font(Theme.body).foregroundStyle(Theme.seal)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.giltStandard)
                } else {
                    HStack(spacing: 8) {
                        Button {
                            GameFeel.shared.tap()
                            busy = true
                            Task {
                                let ms = await model.refreshRemoteRTT()
                                busy = false
                                messageGood = ms != nil
                                message = ms.map { "实时网络延迟 \($0) ms，连接稳定。" } ?? "测速超时，已尝试自动重连。"
                            }
                        } label: {
                            Text("测速")
                                .font(Theme.label).foregroundStyle(Theme.jade)
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.giltStandard)
                        Button {
                            GameFeel.shared.tap()
                            busy = true
                            Task { await model.disconnectRemote(); busy = false; message = "" }
                        } label: {
                            Text("断开")
                                .font(Theme.label).foregroundStyle(Theme.seal)
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.giltStandard)
                    }
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 8)

            if !message.isEmpty {
                Text(message).font(Theme.label).foregroundStyle(messageGood ? Theme.jade : Theme.seal)
                    .padding(.horizontal, 16).padding(.bottom, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Divider2()
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("运行模式").font(Theme.body).foregroundStyle(Theme.ink)
                    Spacer()
                    Text(model.autoRemote ? "云端托管 · 省电挂机" : "本机单机 · 零延迟")
                        .font(Theme.caption).foregroundStyle(Theme.ink2)
                }
                ChipPicker(
                    items: [(false, "本机单机（推荐）"), (true, "云端托管（省电）")],
                    selection: Binding(
                        get: { model.autoRemote },
                        set: { on in
                            model.objectWillChange.send()
                            model.autoRemote = on
                            if !on {
                                if model.remoteAddress != nil {
                                    Task { await model.disconnectRemote() }
                                } else {
                                    model.switchToOfflineLocal()
                                }
                            } else if model.remoteAddress == nil && model.state != nil {
                                Task { _ = await model.findComputerNow() }
                            }
                        }
                    )
                )
                HStack(spacing: 8) {
                    EditorialTactileButton(title: "多线路测速与切换", icon: .lightning, compact: true, fullWidth: true) {
                        showRoutesSheet = true
                    }
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 11)
            Divider2()
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("自定义计算服务器（可选）").font(Theme.body).foregroundStyle(Theme.ink)
                    Spacer()
                    if !directAddress.isEmpty && model.remoteAddress == nil {
                        Button {
                            GameFeel.shared.tap()
                            directAddress = ""
                            model.clearDirectServer()
                            messageGood = true
                            message = "已恢复默认服务器线路。"
                        } label: {
                            Text("恢复默认")
                                .font(Theme.caption).foregroundStyle(Theme.ink2)
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.giltStandard)
                    }
                }
                Text("填写自建服务器或同局域网电脑地址（例 120.55.x.x:8765），留空则使用官方默认节点。").font(Theme.caption).foregroundStyle(Theme.ink2).fixedSize(horizontal: false, vertical: true)
                HStack {
                    TextField("", text: $directAddress, prompt: Text("IP:8765 或 域名:端口").foregroundColor(Theme.ink2.opacity(0.6)))
                        .paperField().keyboardType(.asciiCapable).autocorrectionDisabled().textInputAutocapitalization(.never)
                    EditorialTactileButton(title: "直连", solid: true, compact: true) {
                        busy = true; message = ""
                        Task {
                            let error = await model.connectDirectServer(directAddress)
                            busy = false
                            messageGood = (error == nil)
                            message = error ?? "已成功接通自定义计算服务器并记住该地址。"
                            GameFeel.shared.notify(error == nil ? .success : .error)
                        }
                    }
                    .disabled(busy || directAddress.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 11)
            Divider2()
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("云端存档即时同步").font(Theme.body).foregroundStyle(Theme.ink)
                    Text("配对码 \(NativeHost.activeRoomCode) · 换设备随时拉取存档").font(Theme.caption).foregroundStyle(Theme.ink2)
                }
                Spacer(minLength: 6)
                EditorialTactileButton(title: cloudUploading ? "上传中…" : "上传云端", solid: false, compact: true) {
                    guard !cloudUploading else { return }
                    cloudUploading = true; message = ""
                    Task {
                        let res = await model.uploadCurrentToCloud()
                        switch res {
                        case .success(let card):
                            messageGood = true
                            message = "云端存档已同步：「\(card.title)」（\(card.sizeText)）"
                            GameFeel.shared.notify(.success)
                        case .failure(let err):
                            messageGood = false
                            message = err.localizedDescription
                            GameFeel.shared.notify(.error)
                        }
                        cloudUploading = false
                    }
                }
                .disabled(cloudUploading || (model.state == nil && !model.hasSave))
            }
            .padding(.horizontal, 16).padding(.vertical, 11)
            Divider2()
            Button {
                GameFeel.shared.tap()
                withAnimation(Motion.tap) { advanced.toggle() }
            } label: {
                HStack {
                    Text("高级：平台接口地址、配对码与连通诊断").font(Theme.label).foregroundStyle(Theme.ink2)
                    Spacer()
                    InkIcon(glyph: .chevronDown, size: 11, weight: 1.7).foregroundStyle(Theme.ink2).rotationEffect(.degrees(advanced ? 180 : 0))
                }
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.giltStandard)
            if advanced {
                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text("平台服务地址（账号 / 工坊 / 云更新）").font(Theme.caption).foregroundStyle(Theme.ink2)
                            Spacer()
                            if !platformURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                Button {
                                    GameFeel.shared.tap()
                                    platformURL = ""
                                    UserDefaults.standard.removeObject(forKey: "platform.baseURL")
                                    messageGood = true
                                    message = "已恢复默认平台服务地址（\(EndpointDirectory.defaultPlatformBase)）。"
                                } label: {
                                    Text("恢复默认").font(Theme.caption).foregroundStyle(Theme.ink2)
                                        .frame(minWidth: 44, minHeight: 36).contentShape(Rectangle())
                                }
                                .buttonStyle(.giltStandard)
                            }
                        }
                        HStack {
                            TextField("", text: $platformURL, prompt: Text(EndpointDirectory.defaultPlatformBase).foregroundColor(Theme.ink2.opacity(0.6)))
                                .paperField().keyboardType(.URL).autocorrectionDisabled().textInputAutocapitalization(.never)
                            EditorialTactileButton(title: "保存", compact: true) {
                                savePlatformBaseURL()
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 5) {
                        Text("局域网电脑端配对码").font(Theme.caption).foregroundStyle(Theme.ink2)
                        HStack {
                            TextField("", text: $roomCode, prompt: Text("默认 \(RemoteRoom.personal)").foregroundColor(Theme.ink2.opacity(0.6)))
                                .paperField().keyboardType(.asciiCapable).autocorrectionDisabled().textInputAutocapitalization(.characters)
                            EditorialTactileButton(title: "保存", compact: true) {
                                let clean = roomCode.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "-", with: "").uppercased()
                                UserDefaults.standard.set(clean, forKey: "remote.roomCode")
                                messageGood = true
                                message = "配对码已更新为 \(NativeHost.activeRoomCode)，电脑端填写相同配对码即可自动发现。"
                                GameFeel.shared.notify(.success)
                            }
                        }
                    }

                    EditorialTactileButton(title: diagnosing ? "正在检测连通性…" : "一键连通诊断（计算服 + 平台服）", compact: true, fullWidth: true, disabled: diagnosing) {
                        Task { await runConnectivityDiagnosis() }
                    }
                }
                .padding(.horizontal, 16).padding(.bottom, 14)
            }
        }
        .padding(.horizontal, 16)
        .sheet(isPresented: $showRoutesSheet) {
            ComputeRouteSheet(
                model: model,
                say: { text in
                    messageGood = true
                    message = text
                },
                onClose: { showRoutesSheet = false }
            )
            .presentationDetents([.medium, .fraction(0.84)])
            .presentationCornerRadius(Theme.Control.cornerSheet)
            .background(MemorialPaper().ignoresSafeArea())
            .presentationBackground { MemorialPaper() }
            .presentationDragIndicator(.hidden)
        }
    }

    private func savePlatformBaseURL() {
        let trimmed = platformURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if trimmed.isEmpty {
            UserDefaults.standard.removeObject(forKey: "platform.baseURL")
            messageGood = true
            message = "已恢复默认平台服务地址（\(EndpointDirectory.defaultPlatformBase)）。"
            return
        }
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              (scheme == "http" || scheme == "https"),
              let host = url.host, !host.isEmpty else {
            messageGood = false
            message = "平台地址格式无效，请以 http:// 或 https:// 开头（例 http://127.0.0.1:8080）。"
            GameFeel.shared.notify(.warning)
            return
        }
        UserDefaults.standard.set(trimmed, forKey: "platform.baseURL")
        platformURL = trimmed
        messageGood = true
        message = "已保存自定义平台地址：\(trimmed)"
        GameFeel.shared.notify(.success)
    }

    private func runConnectivityDiagnosis() async {
        diagnosing = true
        defer { diagnosing = false }
        let targetCompute = directAddress.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? EndpointDirectory.defaultComputeHost
            : directAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        let computeRTT = await NativeHost.probeDirectTCP(targetCompute, timeout: 2.2)

        let baseStr = OnlinePlatform.apiBase
        var apiText = "未配置"
        var apiOK = false
        if let url = URL(string: "\(baseStr)/api/v1/health") ?? URL(string: baseStr) {
            var req = URLRequest(url: url)
            req.httpMethod = "GET"
            req.timeoutInterval = 3.0
            let t0 = Date().timeIntervalSinceReferenceDate
            if let (_, resp) = try? await URLSession.shared.data(for: req),
               let http = resp as? HTTPURLResponse {
                let ms = max(1, Int(((Date().timeIntervalSinceReferenceDate - t0) * 1000.0).rounded()))
                apiOK = (200..<500).contains(http.statusCode)
                apiText = apiOK ? "可达（\(ms)ms）" : "异常（状态 \(http.statusCode)）"
            } else {
                apiText = "超时或不可达"
            }
        }
        let computeText = computeRTT.map { "可达（\($0)ms）" } ?? "超时或不可达"
        messageGood = (computeRTT != nil) || apiOK
        message = "诊断结果 · 计算服(\(targetCompute))：\(computeText)；平台服(\(baseStr))：\(apiText)。"
        GameFeel.shared.notify(messageGood ? .success : .warning)
    }
}

/// 声音与触感 settings (menu and title screen).
struct FeelSettings: View {
    @ObservedObject var feel = GameFeel.shared
    var body: some View {
        Group2 {
            PaperSwitch(title: "背景音乐（原作曲目）", on: $feel.music)
            Divider2()
            VStack(alignment: .leading, spacing: 8) {
                if feel.music && !feel.track.isEmpty {
                    Button { feel.next() } label: {
                        HStack(spacing: 6) {
                            InkIcon(glyph: .play, size: 12, weight: 1.8)
                            Text("切曲 · \(feel.track)").font(Theme.label).lineLimit(1)
                        }
                        .foregroundStyle(Theme.seal)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                PaperSlider(title: "音乐音量", value: $feel.volume, range: 0...1, step: 0.05) { "\(Int($0 * 100))%" }
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            Divider2()
            PaperSwitch(title: "古风交互音效（落印/翻卷/兵戈/海炮）", on: $feel.sfx)
            if feel.sfx {
                PaperSlider(title: "音效音量", value: $feel.sfxVolume, range: 0...1, step: 0.05) { "\(Int($0 * 100))%" }
                    .padding(.horizontal, 16).padding(.bottom, 8)
            }
            Divider2()
            VStack(alignment: .leading, spacing: 6) {
                Text("音画风格方案（重制交响 / 经典古风）")
                    .font(Theme.caption).foregroundStyle(Theme.ink2)
                ChipPicker(items: [("studio", "重制交响 · 拟真音效"), ("classic", "经典古风 · 纯净原声")], selection: $feel.audioProfile)
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            Divider2()
            PaperSwitch(title: "震动反馈", on: $feel.haptics)
            Divider2()
            PaperSwitch(title: "粒子特效（烟雾、火光）", on: $feel.particles)
            Divider2()
            PaperSwitch(title: "打开面板时暂停（更流畅）", on: $feel.pauseInMenus)
            Divider2()
            PaperSwitch(title: "展卷前停留，细览剧本导览", on: $feel.showLaunchBriefing)
        }
        .padding(.horizontal, 16)
    }
}
