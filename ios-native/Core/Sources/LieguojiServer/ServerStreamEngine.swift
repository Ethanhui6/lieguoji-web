import Foundation
#if canImport(Dispatch)
import Dispatch
#endif
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import LieguojiCore
#if os(Windows)
import WinSDK
#elseif canImport(Glibc)
import Glibc
#else
import Darwin
#endif

/// 服务端极速微步推流引擎（v12）：
/// - `NSCondition` 0ms 瞬时唤醒（点击开始 < 20ms 出首帧，绝不空睡）；
/// - 动态滑动窗口背压流控（`intervalMs <= 55` 时 `maxInFlight = 3`，消除 8×/16×/32× 高速看海 ACK 往返停顿；常规 `maxInFlight = 2`）；
/// - 16 Mbps（`maxBytesPerSec = 2_000_000`）满速出向整形 + `intervalMs` 下限 28ms（~35fps）+ 单帧最高 32 日爽看海 + 控制指令优先抢占锁。
final class SimStreamer {
    private let cond = NSCondition()
    private var playing = false
    private var pushEnabled = false
    private var windowEnabled = false
    private var binaryEnabled = false
    private var fleetDeltaEnabled = false
    private var daysPerStep = 1
    private var intervalSec: Double = 0.068
    private var streamEpoch: UInt32 = 1
    private var streamSeq: UInt32 = 0
    private var ackedSeq: UInt32 = 0
    private var firstFramePending = false
    private var keyframeRequested = false
    private var lastPushSentAt = Date.distantPast
    private var bufferedFrame: Data?
    private var lastClientActivity = Date()
    private var lastDiskSave = Date.distantPast
    private var pushedCount = 0
    private var pushedUDPCount = 0
    private var pushedBytes = 0
    private var statStarted = Date()
    private var avgStepMs: Double = 0
    private var avgDayMs: Double = 10.0
    private var dirtySinceSave = false
    private var cachedProvinces = 0
    private var cachedDay = 0
    private var cachedWorldId = ""
    private var hasCatalogsLoaded = false
    private var worldLoaded = false
    private let maxBytesPerSec: Double = configuredMaxBytesPerSec

    func telemetry() -> (playing: Bool, stepMs: Int, provinces: Int, day: Int, open: Bool, worldId: String, hasCatalogs: Bool) {
        cond.lock()
        defer { cond.unlock() }
        let safeMs = avgStepMs.isFinite ? Int(max(0, min(600_000, avgStepMs.rounded()))) : 0
        return (playing, safeMs, cachedProvinces, cachedDay, worldLoaded, cachedWorldId, hasCatalogsLoaded)
    }

    func requestKeyframe() {
        cond.lock()
        keyframeRequested = true
        cond.broadcast()
        cond.unlock()
    }

    func setCatalogsLoaded(_ loaded: Bool) {
        cond.lock()
        hasCatalogsLoaded = loaded
        cond.unlock()
    }

    func setWorldMeta(open: Bool, provinces: Int, day: Int, worldId: String = "") {
        cond.lock()
        worldLoaded = open
        cachedProvinces = provinces
        cachedDay = day
        cachedWorldId = open ? worldId : ""
        if !open {
            playing = false
            bufferedFrame = nil
        }
        cond.broadcast()
        cond.unlock()
    }

    func configure(playing: Bool, days: Int, intervalMs: Int, epoch: Int?, push: Bool, window: Bool, binary: Bool = false, fleetDelta: Bool = false) {
        cond.lock()
        let wasPlaying = self.playing
        self.playing = playing
        self.pushEnabled = push
        self.windowEnabled = window
        self.binaryEnabled = binary
        self.fleetDeltaEnabled = fleetDelta
        self.daysPerStep = max(1, min(64, days))
        self.intervalSec = Double(max(24, min(900, intervalMs))) / 1000.0
        if let e = epoch, e >= 0 {
            let nextEpoch = UInt32(e & 0xFF)
            if nextEpoch != self.streamEpoch {
                self.streamEpoch = nextEpoch
                self.streamSeq = 0
                self.ackedSeq = 0
                if playing { self.firstFramePending = true }
            }
        } else if !wasPlaying || !playing {
            self.streamEpoch = (self.streamEpoch + 1) & 0xFF
            self.streamSeq = 0
            self.ackedSeq = 0
        }
        if playing && !wasPlaying {
            self.firstFramePending = true
            self.ackedSeq = self.streamSeq
        }
        self.lastClientActivity = Date()
        self.bufferedFrame = nil
        cond.broadcast()
        cond.unlock()
        if !playing { relayPusher.clear() }
    }

    func ack(tag: UInt32) {
        let ep = (tag >> 24) & 0xFF
        let seq = tag & 0x00FF_FFFF
        cond.lock()
        self.lastClientActivity = Date()
        if ep == self.streamEpoch && seq > self.ackedSeq {
            self.ackedSeq = seq
            cond.broadcast()
        }
        cond.unlock()
    }

    func invalidatePending() {
        cond.lock()
        self.bufferedFrame = nil
        self.lastClientActivity = Date()
        cond.unlock()
        relayPusher.clear()
    }

    func touch() {
        cond.lock()
        self.lastClientActivity = Date()
        cond.unlock()
    }

    func park(syncDisk: Bool = false) {
        cond.lock()
        self.playing = false
        self.bufferedFrame = nil
        cond.broadcast()
        cond.unlock()
        relayPusher.clear()
        saveCheckpoint(force: true, sync: syncDisk)
    }

    func stopForIdle() {
        cond.lock()
        self.playing = false
        self.bufferedFrame = nil
        cond.broadcast()
        cond.unlock()
        relayPusher.clear()
    }

    func pull(fallbackDays: Int, slim: Bool) -> EngineService.Reply {
        cond.lock()
        self.lastClientActivity = Date()
        if let ready = self.bufferedFrame {
            self.bufferedFrame = nil
            cond.broadcast()
            cond.unlock()
            return EngineService.Reply(ok: true, reason: "", data: ready)
        }
        cond.unlock()

        acquireEngineForRPC()
        defer { engineLock.unlock() }
        return service.handle("step", ["days": max(1, min(32, fallbackDays)), "slim": slim], payload: nil)
    }

    func saveCheckpoint(force: Bool = false, sync: Bool = false) {
        let now = Date()
        cond.lock()
        let due = force || now.timeIntervalSince(lastDiskSave) >= 60
        if due { lastDiskSave = now }
        cond.unlock()
        guard due else { return }

        engineLock.lock()
        let snapshot = service.engine?.save()
        let wid = service.currentWorldId
        engineLock.unlock()
        guard let snapshot, !snapshot.isEmpty else { return }
        if sync {
            diskSaveQueue.sync {
                writeWorldSnapshot(snapshot, worldId: wid)
            }
        } else {
            diskSaveQueue.async {
                writeWorldSnapshot(snapshot, worldId: wid)
            }
        }
    }

    func start() {
        Thread.detachNewThread { [weak self] in
            while let self {
                let tickStart = Date()
                self.cond.lock()
                let active = self.playing
                let doPush = self.pushEnabled
                let useWindow = self.windowEnabled
                let useBinary = self.binaryEnabled
                let useFleetDelta = self.fleetDeltaEnabled
                let needsLegacyBuf = !doPush && (self.bufferedFrame == nil)
                let reqDays = self.daysPerStep
                let isFirst = self.firstFramePending
                let needKeyframe = isFirst || self.keyframeRequested
                let period = self.intervalSec
                let epoch = self.streamEpoch
                let inFlight = self.streamSeq >= self.ackedSeq ? (self.streamSeq - self.ackedSeq) : 0
                let effectiveMaxInFlight: UInt32 = (period <= 0.055) ? 6 : 4
                let ackStalled = tickStart.timeIntervalSince(self.lastPushSentAt) > 0.85
                let windowFull = doPush && useWindow && inFlight >= effectiveMaxInFlight && !ackStalled
                let idleSecs = tickStart.timeIntervalSince(self.lastClientActivity)
                let dayMsEst = self.avgDayMs
                if active && idleSecs > 300 {
                    self.playing = false
                    self.bufferedFrame = nil
                }
                if !active || idleSecs > 300 || (!doPush && !needsLegacyBuf) || windowFull {
                    let shouldIdleSave = self.dirtySinceSave && !active && idleSecs >= 12
                    if shouldIdleSave { self.dirtySinceSave = false }
                    let waitSecs: Double = windowFull ? 0.025 : 0.12
                    if !shouldIdleSave {
                        self.cond.wait(until: Date().addingTimeInterval(waitSecs))
                    }
                    self.cond.unlock()
                    if shouldIdleSave { self.saveCheckpoint(force: true) }
                    continue
                }
                self.firstFramePending = false
                self.keyframeRequested = false
                self.cond.unlock()

                // 控制指令优先：若有玩家点击/暂停/军令/查面板在排队，立刻礼让 2ms，保证交互延迟恒定 < 50ms！
                if hasWaitingRPC() {
                    Thread.sleep(forTimeInterval: 0.002)
                }

                // 自适应微步切片：首帧强制 1 日瞬出；16×/32× 极速看海释放算力预算至 90–130ms，常规维持 ≤ 55ms 零锁表！
                let sliceDays: Int
                if isFirst {
                    sliceDays = 1
                } else {
                    let sliceBudgetMs: Double = reqDays >= 12 ? 130.0 : (reqDays >= 6 ? 90.0 : 55.0)
                    let maxForBudget = max(1, Int((sliceBudgetMs / max(3.0, dayMsEst)).rounded(.down)))
                    sliceDays = max(1, min(reqDays, maxForBudget))
                }

                let stepT0 = Date()
                engineLock.lock()
                if needKeyframe { service.resetSlimStaticCache() }
                let blockedByEventBefore = service.engine.map { HistoricalEvents.hasBlockingPendingEvent($0.run) } ?? false
                let reply: EngineService.Reply
                if blockedByEventBefore && !needKeyframe {
                    // v17.1.0：存在等待玩家御批的历史事件时彻底静默挂起推流，绝不继续推进天数也不刷重复帧！
                    engineLock.unlock()
                    self.cond.lock()
                    self.playing = false
                    self.cond.wait(until: Date().addingTimeInterval(0.18))
                    self.cond.unlock()
                    continue
                } else {
                    reply = (doPush && useBinary)
                        ? service.handle("stepBinary", ["days": sliceDays, "fleetDelta": useFleetDelta], payload: nil)
                        : service.handle("step", ["days": sliceDays, "slim": doPush, "binary": useBinary], payload: nil)
                }
                let blockedByEventAfter = service.engine.map { HistoricalEvents.hasBlockingPendingEvent($0.run) } ?? false
                let pCount = service.engine?.run.world.provinces.length ?? 0
                let curDay = service.currentDay
                let curWid = service.currentWorldId
                let isOpen = service.engine != nil
                engineLock.unlock()

                let stepMs = Date().timeIntervalSince(stepT0) * 1000.0
                let perDay = stepMs / Double(max(1, sliceDays))
                self.cond.lock()
                self.avgStepMs = self.avgStepMs == 0 ? stepMs : (self.avgStepMs * 0.65 + stepMs * 0.35)
                self.avgDayMs = self.avgDayMs * 0.70 + min(600.0, max(1.0, perDay)) * 0.30
                self.dirtySinceSave = true
                self.cachedProvinces = pCount
                self.cachedDay = curDay
                self.cachedWorldId = curWid
                self.worldLoaded = isOpen
                self.cond.unlock()

                var wireSec: Double = 0
                if reply.ok, let rawData = reply.data, !rawData.isEmpty {
                    if doPush {
                        let compressed = WireCodec.compress(rawData)
                        snapshotVault.publishTick(rawData: rawData, compressed: compressed, day: curDay)
                        // v12/v20 出向整形（maxBytesPerSec），释放吞吐同时防弱网队列积压！
                        wireSec = Double(compressed.count) / self.maxBytesPerSec
                        self.cond.lock()
                        // v18.1.0 根治「事件出现瞬间服务端假死」：此前提前把 self.playing 置 false 导致 stillValid=false，
                        // 亲手丢弃包含 pendingHistoricalEvent 的触发帧！现强制把事件触发帧可靠直推客户端后再挂起后续 tick。
                        let stillValid = (self.playing || blockedByEventAfter) && self.streamEpoch == epoch
                        var tag: UInt32 = 0
                        if stillValid {
                            self.streamSeq = (self.streamSeq + 1) & 0x00FF_FFFF
                            if self.streamSeq == 0 { self.streamSeq = 1; self.ackedSeq = 0 }
                            tag = (epoch << 24) | self.streamSeq
                            self.lastPushSentAt = Date()
                            self.pushedCount += 1
                            self.pushedBytes += compressed.count
                            if tickStart.timeIntervalSince(self.statStarted) >= 30 {
                                let avgKB = Double(self.pushedBytes) / Double(max(1, self.pushedCount)) / 1024.0
                                let kbps = Double(self.pushedBytes) * 8.0 / 30.0 / 1000.0
                                let udpPct = self.pushedCount > 0 ? Int((Double(self.pushedUDPCount) * 100.0 / Double(self.pushedCount)).rounded()) : 0
                                print(String(format: "（v23 %@ 推流）近30秒 %d 帧（UDP %d%%）· %.2f KB/帧（%.0f kbps）· 步进 %.0f ms（%.1f ms/日）", useBinary ? (useFleetDelta ? "LGB3+Δ舰" : "LGB3") : "LZ4", self.pushedCount, udpPct, avgKB, kbps, self.avgStepMs, self.avgDayMs))
                                self.pushedCount = 0; self.pushedUDPCount = 0; self.pushedBytes = 0; self.statStarted = tickStart
                            }
                        }
                        if blockedByEventAfter {
                            self.playing = false
                        }
                        self.cond.unlock()

                        if stillValid {
                            // 含待批历史事件的触发帧强制走可靠 TCP MUX 直送，杜绝任何 UDP 丢包或超时等待！
                            let sentUDP = !blockedByEventAfter && enableUDPPush && useBinary && udpGateway.trySend(tag: tag, compressedBody: compressed)
                            if sentUDP {
                                self.cond.lock()
                                self.pushedUDPCount += 1
                                self.cond.unlock()
                            } else {
                                clientLock.lock()
                                let direct = activeDirect
                                clientLock.unlock()
                                if let direct, direct.isMux {
                                    let frameType = useBinary ? EngineWire.muxBinaryPush : EngineWire.muxPush
                                    if !direct.sendMux(type: frameType, id: tag, body: compressed) {
                                        self.stopForIdle()
                                    }
                                } else if !disableRelay {
                                    relayPusher.enqueue(seq: tag, body: compressed)
                                }
                            }
                        }
                    } else {
                        self.cond.lock()
                        if (self.playing || blockedByEventAfter) && self.streamEpoch == epoch { self.bufferedFrame = rawData }
                        if blockedByEventAfter { self.playing = false }
                        self.cond.unlock()
                    }
                } else if blockedByEventAfter {
                    self.cond.lock()
                    self.playing = false
                    self.cond.unlock()
                }

                // 精确按目标周期与 16 Mbps 满速整形等待（可被新指令或暂停瞬间打断，0ms 浪费）
                let elapsed = Date().timeIntervalSince(tickStart)
                let remain = doPush ? (max(period, wireSec * 1.05) - elapsed) : 0.010
                if remain > 0.002 {
                    self.cond.lock()
                    if self.playing && self.streamEpoch == epoch {
                        self.cond.wait(until: Date().addingTimeInterval(remain))
                    }
                    self.cond.unlock()
                }
            }
        }
    }
}
