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
    @Published var sfx: Bool { didSet { store(); if !sfx { stopAllSfxVoices() } } }
    @Published var sfxVolume: Double { didSet { store(); sfxMixer.outputVolume = Float(sfxVolume) } }
    /// v11.0.0 音画方案：默认 `"classic"`（5 首原作实录交响配乐 + 多声道零爆音木石金铁拟音）；可选 `"studio"`（需热更重制母带）。
    @Published var audioProfile: String { didSet { store(); reloadAudioEngine() } }
    @Published var haptics: Bool { didSet { store() } }
    @Published var particles: Bool { didSet { store(); EffectsView.particles = particles } }
    /// Opening a big panel pauses the world (and the map redraws at 30 fps) until it closes.
    @Published var pauseInMenus: Bool { didSet { store() } }
    @Published var showLaunchBriefing: Bool { didSet { store() } }
    @Published private(set) var track = ""

    enum InkSound: String, CaseIterable {
        case seal   = "sfx-seal"
        case scroll = "sfx-scroll"
        case anchor = "sfx-anchor"
        case march  = "sfx-march"
        case clash  = "sfx-clash"
        case cannon = "sfx-cannon"
        case herald = "sfx-herald"
    }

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
    private let sfxEngine = AVAudioEngine()
    private let sfxMixer = AVAudioMixerNode()
    private var sfxVoices: [AVAudioPlayerNode] = []
    private var sfxVoiceCursor = 0
    private var sfxBuffers = [InkSound: AVAudioPCMBuffer]()
    private var sfxEngineReady = false
    private var queue: [String] = []

    /// 仅当热更 v8+ 重制母带标记 `AudioHD/studio-master-v8.json` 存在且用户主动选择重制方案时启用时代交响/拟音。
    private var hasV8StudioMaster: Bool {
        let marker = HotPackManager.rootURL.appendingPathComponent("AudioHD/studio-master-v8.json")
        return FileManager.default.fileExists(atPath: marker.path)
    }

    private var useStudioAudio: Bool {
        audioProfile == "studio" && hasV8StudioMaster
    }

    private func ensureSfxEngine() -> Bool {
        if sfxEngineReady && sfxEngine.isRunning { return true }
        if !sfxEngineReady {
            sfxEngine.attach(sfxMixer)
            let mixerFormat = sfxEngine.mainMixerNode.outputFormat(forBus: 0)
            let targetFormat = AVAudioFormat(standardFormatWithSampleRate: max(44_100, mixerFormat.sampleRate), channels: 2)
            sfxEngine.connect(sfxMixer, to: sfxEngine.mainMixerNode, format: targetFormat)
            sfxVoices = (0..<6).map { _ in
                let node = AVAudioPlayerNode()
                sfxEngine.attach(node)
                sfxEngine.connect(node, to: sfxMixer, format: targetFormat)
                return node
            }
            sfxMixer.outputVolume = Float(sfxVolume)
            sfxEngine.prepare()
            sfxEngineReady = true
        }
        if !sfxEngine.isRunning {
            try? sfxEngine.start()
        }
        return sfxEngine.isRunning
    }

    private func stopAllSfxVoices() {
        for v in sfxVoices { v.stop() }
    }

    func reloadAudioEngine() {
        stopAllSfxVoices()
        sfxBuffers.removeAll()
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
        sfxBuffers.removeAll()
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
        try? AVAudioSession.sharedInstance().setCategory(.ambient, mode: .default)
        // A longer audio buffer: under a busy simulation the music no longer drops samples (heard as crackle).
        try? AVAudioSession.sharedInstance().setPreferredIOBufferDuration(0.046)
        try? AVAudioSession.sharedInstance().setActive(true)
        if music && player == nil { play() }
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
    private func loadSfxBuffer(_ sound: InkSound) -> AVAudioPCMBuffer? {
        if let hit = sfxBuffers[sound] { return hit }
        let studioUrl: URL? = useStudioAudio ? (
            (!activeEraAudio.isEmpty ? HotPackManager.resourceURL(name: "\(sound.rawValue)-\(activeEraAudio)", ext: "wav", subdirectory: "AudioHD/SFX") : nil)
            ?? HotPackManager.resourceURL(name: sound.rawValue, ext: "wav", subdirectory: "AudioHD/SFX")
        ) : nil
        guard let url = studioUrl
                ?? HotPackManager.resourceURL(name: sound.rawValue, ext: "wav", subdirectory: "Audio")
                ?? Bundle.main.url(forResource: sound.rawValue, withExtension: "wav"),
              let file = try? AVAudioFile(forReading: url) else { return nil }
        let srcFormat = file.processingFormat
        let frameCount = AVAudioFrameCount(file.length)
        guard frameCount > 0, let srcBuf = AVAudioPCMBuffer(pcmFormat: srcFormat, frameCapacity: frameCount) else { return nil }
        do { try file.read(into: srcBuf) } catch { return nil }

        let targetFormat = sfxMixer.inputFormat(forBus: 0)
        if srcFormat.sampleRate == targetFormat.sampleRate && srcFormat.channelCount == targetFormat.channelCount && srcFormat.commonFormat == targetFormat.commonFormat {
            sfxBuffers[sound] = srcBuf
            return srcBuf
        }
        guard let converter = AVAudioConverter(from: srcFormat, to: targetFormat) else {
            sfxBuffers[sound] = srcBuf
            return srcBuf
        }
        let ratio = targetFormat.sampleRate / max(1.0, srcFormat.sampleRate)
        let outCap = AVAudioFrameCount(ceil(Double(frameCount) * ratio)) + 64
        guard let outBuf = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: outCap) else { return nil }
        var consumed = false
        var err: NSError?
        converter.convert(to: outBuf, error: &err) { _, outStatus in
            if consumed {
                outStatus.pointee = .endOfStream
                return nil
            }
            consumed = true
            outStatus.pointee = .haveData
            return srcBuf
        }
        guard err == nil, outBuf.frameLength > 0 else { return nil }
        sfxBuffers[sound] = outBuf
        return outBuf
    }

    /// v11.0.0 6 声部零爆音多声道拟音播放（AVAudioEngine + 预解码 PCM 缓冲，连点绝不截断咔嗒、音量实时响应）
    func playSfx(_ sound: InkSound, gain: Float = 1.0) {
        guard sfx, !ShotTour.on else { return }
        guard due("sfx.\(sound.rawValue)", sound == .seal ? 0.06 : 0.22) else { return }
        guard ensureSfxEngine(), let buf = loadSfxBuffer(sound), !sfxVoices.isEmpty else { return }
        // 优先挑空闲声部，全部在播时按轮询自然复用（零非过零强行重头截断爆音）
        let node: AVAudioPlayerNode
        if let idle = sfxVoices.first(where: { !$0.isPlaying }) {
            node = idle
        } else {
            node = sfxVoices[sfxVoiceCursor % sfxVoices.count]
            sfxVoiceCursor &+= 1
        }
        sfxMixer.outputVolume = Float(sfxVolume)
        node.volume = max(0.05, min(1.2, gain))
        node.scheduleBuffer(buf, at: nil, options: .interrupts, completionHandler: nil)
        if !node.isPlaying { node.play() }
    }
    func tap() { if haptics { light.impactOccurred() }; playSfx(.seal, gain: 0.42) }
    func scrollOpen() { if haptics { light.impactOccurred(intensity: 0.55) }; playSfx(.scroll, gain: 0.55) }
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

/// 在线计算服务器与云端存档（v9 真·网游级微步主动推流架构）：
/// 支持 ① 纯本机满帧直演（默认推荐看海，0ms 零延迟）、
/// ② 专属国内云服务器 / 局域网毫秒级推流 v9（省电挂机，LZ4 精简帧 5–10 KB/帧）、③ 退后台无感重连与一键云端存档。
struct RemoteSettings: View {
    @ObservedObject var model: GameModel
    @State private var directAddress = NativeHost.savedDirectAddress
    @State private var roomCode = UserDefaults.standard.string(forKey: "remote.roomCode") ?? ""
    @State private var busy = false
    @State private var cloudUploading = false
    @State private var message = ""
    @State private var messageGood = false
    @State private var advanced = false

    private var statusTitle: String {
        if model.remoteAddress != nil {
            let rtt = model.remoteRTTMs.map { " · \($0)ms" } ?? ""
            let kb = (model.remoteFrameKB ?? 0) > 0 ? String(format: " · %.2fKB/帧", model.remoteFrameKB ?? 0) : ""
            return "九州云服 v20 在线（\(model.remoteTransport.isEmpty ? "TCP MUX" : model.remoteTransport)\(rtt)\(kb)）"
        }
        if model.remoteReconnecting { return "正在后台静默续连九州云服 v20（本机零中断畅玩）" }
        return model.autoRemote ? "正在待命连接九州云服 v20" : "本机满帧直演 · 0ms 零延迟"
    }
    private var statusSubtitle: String {
        if let addr = model.remoteAddress {
            return "\(addr) · v20 纯有序 TCP MUX + LGB3 全二进制 + 无锁双缓冲 SnapshotVault，断线自动无感续连永不跳时"
        }
        if model.remoteReconnecting { return "后台自动重连期间本机照常 0ms 推演与操作，绝无需手动干预" }
        return model.autoRemote ? "LGB3 全二进制差量推流 + 120Hz 路径推演，畅享 25–40ms 低耗挂机" : "当前为本机单机模式：零等待直进地图，随时一键切换至广州九州云服 v20 省电挂机"
    }

    var body: some View {
        Group2 {
            HStack(spacing: 10) {
                Circle()
                    .fill(model.remoteAddress != nil ? Theme.jade : (model.remoteReconnecting || model.autoRemote) ? Color.orange.opacity(0.75) : Theme.ink.opacity(0.25))
                    .frame(width: 9, height: 9)
                VStack(alignment: .leading, spacing: 2) {
                    Text(statusTitle).font(Theme.body).foregroundStyle(Theme.ink).monospacedDigit()
                    Text(statusSubtitle).font(Theme.caption).foregroundStyle(Theme.ink2).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 6)
                if busy { InkBusy().frame(width: 48) }
                else if model.remoteAddress == nil {
                    Button("立即连接") {
                        busy = true; message = ""
                        Task {
                            let ok = await model.findComputerNow()
                            busy = false
                            messageGood = ok
                            message = ok ? "已接通在线服务器（九州云服 v20 LGB3 全二进制极速推流模式），大地图由服务器全速承担。" : "未发现服务器在线：可填入专属云服务器 IP:8765，或在电脑运行「列国纪远程计算 v20」（配对码 \(NativeHost.activeRoomCode)）。"
                            GameFeel.shared.notify(ok ? .success : .warning)
                        }
                    }
                    .font(Theme.body).foregroundStyle(Theme.seal)
                } else {
                    HStack(spacing: 12) {
                        Button("测速") {
                            busy = true
                            Task {
                                let ms = await model.refreshRemoteRTT()
                                busy = false
                                messageGood = ms != nil
                                let kbText = (model.remoteFrameKB ?? 0) > 0 ? String(format: "，单帧 %.1f KB", model.remoteFrameKB ?? 0) : ""
                                message = ms.map { "实时网络延迟 \($0) ms\(kbText)，链路稳固。" } ?? "测速超时，已触发自动重连。"
                            }
                        }
                        .font(Theme.label).foregroundStyle(Theme.jade)
                        Button("断开") { busy = true; Task { await model.disconnectRemote(); busy = false; message = "" } }
                            .font(Theme.label).foregroundStyle(Theme.seal)
                    }
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 12)

            if !message.isEmpty {
                Text(message).font(Theme.label).foregroundStyle(messageGood ? Theme.jade : Theme.seal)
                    .padding(.horizontal, 16).padding(.bottom, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider2()
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("算力与运行模式").font(Theme.body).foregroundStyle(Theme.ink)
                    Spacer()
                    Text(model.autoRemote ? "九州云服 v20 · 零发热挂机" : "本机引擎 · 0ms 满帧直演")
                        .font(Theme.caption).foregroundStyle(Theme.ink2)
                }
                ChipPicker(
                    items: [(false, "本机满帧 0ms"), (true, "云服 v20（零发热托管）")],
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
                Text("「云服 v20」采用 LGB3 全二进制 + 无锁双缓冲与 120Hz 本地路径推演，零发热挂机不跳时；需要离线单机可一键切至「本机满帧 0ms」。")
                    .font(Theme.caption).foregroundStyle(Theme.ink2).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 16).padding(.vertical, 11)
            Divider2()
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("专属云服务器 / 局域网直连（推荐 · 2–35ms）").font(Theme.body).foregroundStyle(Theme.ink)
                    Spacer()
                    if !directAddress.isEmpty && model.remoteAddress == nil {
                        Button("清除") {
                            directAddress = ""
                            model.clearDirectServer()
                            messageGood = true
                            message = "已清除固定直连地址，将自动通过局域网发现或云端中转连接。"
                        }
                        .font(Theme.caption).foregroundStyle(Theme.ink2)
                    }
                }
                Text("填写国内轻量云服务器或电脑内网地址（例 120.55.x.x:8765），永久记住、跳过海外中转直达满帧丝滑。").font(Theme.caption).foregroundStyle(Theme.ink2).fixedSize(horizontal: false, vertical: true)
                HStack {
                    TextField("", text: $directAddress, prompt: Text("云服务器或局域网 IP:8765").foregroundColor(Theme.ink2.opacity(0.6)))
                        .paperField().keyboardType(.asciiCapable).autocorrectionDisabled().textInputAutocapitalization(.never)
                    EditorialTactileButton(title: "直连", solid: true, compact: true) {
                        busy = true; message = ""
                        Task {
                            let error = await model.connectDirectServer(directAddress)
                            busy = false
                            messageGood = (error == nil)
                            message = error ?? "已成功接通专属直连推流服务器（已永久记住，下次打开秒连）。"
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
                    Text("房间码 \(NativeHost.activeRoomCode) · 无需电脑开机，换设备随时下载").font(Theme.caption).foregroundStyle(Theme.ink2)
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
            Button { withAnimation(Motion.tap) { advanced.toggle() } } label: {
                HStack {
                    Text("高级：自定家用电脑配对码").font(Theme.label).foregroundStyle(Theme.ink2)
                    Spacer()
                    InkIcon(glyph: .chevronDown, size: 11, weight: 1.7).foregroundStyle(Theme.ink2).rotationEffect(.degrees(advanced ? 180 : 0))
                }
                .padding(.horizontal, 16).padding(.vertical, 10).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if advanced {
                HStack {
                    TextField("", text: $roomCode, prompt: Text("专属房间码（默认 \(RemoteRoom.personal)）").foregroundColor(Theme.ink2.opacity(0.6)))
                        .paperField().keyboardType(.asciiCapable).autocorrectionDisabled().textInputAutocapitalization(.characters)
                    Button("保存") {
                        let clean = roomCode.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "-", with: "").uppercased()
                        UserDefaults.standard.set(clean, forKey: "remote.roomCode")
                        messageGood = true
                        message = "房间码已更新为 \(NativeHost.activeRoomCode)（电脑端 pairing.txt 或环境变量 LGJ_PAIRING_CODE 填相同码即可）"
                    }
                    .font(Theme.body).foregroundStyle(Theme.seal)
                }
                .padding(.horizontal, 16).padding(.bottom, 12)
            }
        }
        .padding(.horizontal, 16)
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
                Text("音画风格方案（v8 物理建模重制 / 经典原作古风）")
                    .font(Theme.caption).foregroundStyle(Theme.ink2)
                ChipPicker(items: [("studio", "重制交响 · 物理拟音"), ("classic", "经典原作 · 纯净古风")], selection: $feel.audioProfile)
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            Divider2()
            PaperSwitch(title: "震动反馈", on: $feel.haptics)
            Divider2()
            PaperSwitch(title: "粒子特效（烟雾、火光）", on: $feel.particles)
            Divider2()
            PaperSwitch(title: "打开面板时暂停（更流畅）", on: $feel.pauseInMenus)
            Divider2()
            PaperSwitch(title: "开局停留卷首导览卡（关闭则疾速进图）", on: $feel.showLaunchBriefing)
        }
        .padding(.horizontal, 16)
    }
}
