import SwiftUI
import UIKit
import simd
import LieguojiCore

extension GameModel {
    func togglePlay() { playing ? pause() : play() }
    private func owns(_ ticket: AdvanceOwnership.Ticket) -> Bool {
        phase == .playing && advanceOwnership.owns(ticket, world: worldEpoch)
    }
    private func requestStep(days: Int, ticket: AdvanceOwnership.Ticket, revision: UInt64) -> Task<NativeHost.Step?, Never> {
        Task { [weak self] in
            guard let self, self.owns(ticket), self.playing else { return nil }
            return await self.native.step(days: days, revision: revision, producer: ticket.producer)
        }
    }
    func play() {
        if let pending = pendingHistoricalModal {
            if pending.resolved == true {
                pendingHistoricalModal = nil
                eventModalMinimized = false
                controller.modalOpen = false
            } else {
                restoreHistoricalEventModal()
                notice = "请先批阅当前历史事件后再继续推演"
                return
            }
        }
        if replayActive || replayReturnPoint != nil {
            notice = "正在山河回放中，请先退出回放再继续推演"
            return
        }
        guard state != nil, phase == .playing else { return }
        if playing && loop != nil { return }
        if loop != nil {
            loop?.cancel()
            loop = nil
            loopToken = nil
        }
        if !pageOpen {
            controller.setSheetPresentation(open: false, bottomFraction: 0, trailingFraction: 0)
        }
        controller.wakeForPlay(clearModal: pendingHistoricalModal == nil)
        let epoch = worldEpoch
        let manual = singleStep?.world == worldEpoch ? singleStep?.task : nil
        let token = UUID()
        loopToken = token
        playing = true
        loop = Task { [weak self] in
            defer {
                if let self, self.loopToken == token {
                    self.loopToken = nil
                    self.loop = nil
                    self.playing = false
                    self.controller.highSpeed = false
                    self.controller.simDaysPerSecond = 0
                }
            }
            if let manual { await manual.value }
            guard let self, !Task.isCancelled, self.loopToken == token, self.playing, self.phase == .playing, self.worldEpoch == epoch else { return }
            if self.remoteAddress == nil {
                await self.native.clearStaleRemoteFlagsForLocalPlay()
            }
            let startupRevision = await self.native.currentRevision
            guard !Task.isCancelled, self.loopToken == token, self.playing, self.phase == .playing, self.worldEpoch == epoch else { return }
            self.nativeRevision = startupRevision
            if self.remoteAddress != nil, await self.native.isRemoteStreamReady {
                let pushReady = await self.native.serverSupportsPush
                guard !Task.isCancelled, self.loopToken == token, self.playing, self.phase == .playing, self.worldEpoch == epoch else { return }
                self.remotePushActive = pushReady
                await self.syncRemoteStream(resetEpoch: true)
            } else {
                self.remotePushActive = false
            }
            // v31.0.0：在任意 await 之后、认领 advanceOwnership.begin 之前再次强制验权，
            // 杜绝已取消的旧 play() 协程在恢复瞬间抢占 producer 票据，误杀随后发起的 stepOnce() 单步回包！
            guard !Task.isCancelled, self.loopToken == token, self.playing, self.phase == .playing, self.worldEpoch == epoch else { return }
            var revision = self.nativeRevision
            var ticket = self.advanceOwnership.begin(world: epoch)
            var nilRetries = 0
            var pushTimeouts = 0
            var stagnantSteps = 0
            var ahead: Task<NativeHost.Step?, Never>?
            // Drain a real accepted tail, but never let a previous loop overwrite a resumed world.
            defer {
                if let ahead {
                    let tailTicket = ticket
                    Task { if let data = await ahead.value, self.owns(tailTicket) { try? await self.apply(step: data, ticket: tailTicket) } }
                }
            }
            while !Task.isCancelled {
                guard self.loopToken == token, self.playing, self.phase == .playing, self.worldEpoch == epoch else { return }
                if let pending = self.pendingHistoricalModal, pending.resolved != true { return }
                if !self.owns(ticket) || self.nativeRevision != revision {
                    revision = self.nativeRevision
                    ticket = self.advanceOwnership.begin(world: epoch)
                    ahead = nil
                }
                let started = Date()
                var canPush = false
                if self.remoteAddress != nil {
                    let ready = await self.native.isRemoteStreamReady
                    if ready {
                        canPush = self.remotePushActive ? true : await self.native.serverSupportsPush
                    }
                }
                if canPush {
                    ahead = nil
                    if !self.remotePushActive {
                        self.remotePushActive = true
                        await self.syncRemoteStream(resetEpoch: true)
                    }
                    let p = self.streamParams()
                    self.lastDays = p.days
                    if let pushed = await self.native.streamBuffer.nextFrame(timeoutSeconds: 2.0) {
                        nilRetries = 0
                        pushTimeouts = 0
                        guard self.owns(ticket) else { continue }
                        let stats = self.native.streamBuffer.stats()
                        let telemetryNow = CACurrentMediaTime()
                        if stats.frameKB.isFinite && stats.frameKB > 0 && !self.controller.isInteracting && (telemetryNow - self.lastTelemetryPublishAt >= 1.0) {
                            self.lastTelemetryPublishAt = telemetryNow
                            if abs((self.remoteFrameKB ?? 0) - stats.frameKB) >= 0.05 { self.remoteFrameKB = stats.frameKB }
                            if let live = self.native.liveRTTMs, self.remoteRTTMs != live { self.remoteRTTMs = live }
                        }
                        do {
                            let packet = NativeHost.StepPacket(
                                result: .success(pushed),
                                lost: false,
                                isRemote: true,
                                serverSupportsLZ4: true,
                                rttMs: self.native.liveRTTMs
                            )
                            try await self.apply(step: packet, ticket: ticket)
                        } catch {
                            if self.owns(ticket) { self.failure = error.localizedDescription; self.pause() }; return
                        }
                        guard self.loopToken == token, self.playing, !Task.isCancelled else { return }
                        let spent = Date().timeIntervalSince(started)
                        let basePeriod = Double(p.intervalMs) / 1000.0
                        let scale: Double = stats.buffered >= 4 ? 0.76 : (stats.buffered == 3 ? 0.86 : (stats.buffered == 2 ? 0.96 : (stats.buffered == 1 ? 1.03 : 0.0)))
                        let targetPeriod = basePeriod * scale
                        let rest = max(0.0, targetPeriod - spent)
                        if rest > 0.003 { try? await Task.sleep(nanoseconds: UInt64(rest * 1_000_000_000)) }
                        else { await Task.yield() }
                        continue
                    } else {
                        guard self.loopToken == token, self.playing, !Task.isCancelled else { return }
                        if await self.native.lost { self.remoteLost(); return }
                        if let snapData = await self.native.state(), let snapState = await Self.decode(GameState.self, from: snapData) {
                            if let pendingEv = snapState.pendingHistoricalEvent, pendingEv.resolved == true {
                                _ = await self.native.resolveHistoricalEvent(eventId: pendingEv.id, choiceIndex: 0)
                            }
                            self.apply(snapState)
                            if self.pendingHistoricalModal != nil && self.pendingHistoricalModal?.resolved != true { return }
                        }
                        var stillPush = false
                        if self.remoteAddress != nil, await self.native.isRemoteStreamReady {
                            stillPush = await self.native.serverSupportsPush
                        }
                        if stillPush {
                            pushTimeouts += 1
                            if pushTimeouts >= 2 {
                                await self.native.detachRemoteForLocalFallback()
                                self.remotePushActive = false
                                self.remoteAddress = nil
                                self.remoteTransport = ""
                                self.remoteRTTMs = nil
                                self.remoteConnectionDetail = "已无缝转入本机 Apple Silicon 0ms 引擎"
                                self.notice = "云服响应超时，已自动无缝切回本机高速推演"
                                pushTimeouts = 0
                                continue
                            }
                            await self.syncRemoteStream(resetEpoch: true)
                            guard self.loopToken == token, self.playing, !Task.isCancelled else { return }
                            if await self.native.lost { self.remoteLost(); return }
                            try? await Task.sleep(nanoseconds: 25_000_000)
                            continue
                        }
                        self.remotePushActive = false
                    }
                } else if self.remotePushActive {
                    self.remotePushActive = false
                }

                let far = self.remoteAddress.map { $0.contains("云端") || $0.contains("配对码") } ?? false
                let wanted = [1: 1, 2: 1, 4: 2, 8: 4, 16: 8, 32: 16, 64: 32][self.speed] ?? 1
                let stepTime = [1: 0.160, 2: 0.085, 4: 0.070, 8: 0.056, 16: 0.046, 32: 0.040, 64: 0.036][self.speed] ?? 0.160
                let isRemoteNow = self.remoteAddress != nil
                let effectiveDuty = (self.speed >= 16 && !Energy.hot) ? max(Energy.duty, 0.90) : Energy.duty
                let affordable = isRemoteNow ? wanted : max(1, Int((max(0.060, stepTime) * effectiveDuty / max(0.0008, self.dayCost)).rounded(.down)))
                let pace = min(wanted, affordable)
                let days = far ? min(48, pace * 2) : pace
                var deliveredDays = days
                let dayBeforeStep = self.state?.day ?? -1
                do {
                    let activeAhead = ahead ?? self.requestStep(days: days, ticket: ticket, revision: revision)
                    ahead = activeAhead
                    guard let data = await activeAhead.value else {
                        ahead = nil
                        nilRetries += 1
                        if nilRetries <= 6, !Task.isCancelled, self.loopToken == token, self.playing, self.phase == .playing, self.worldEpoch == epoch {
                            let latestRev = await self.native.currentRevision
                            guard !Task.isCancelled, self.loopToken == token, self.playing, self.phase == .playing, self.worldEpoch == epoch else { return }
                            self.nativeRevision = latestRev
                            revision = latestRev
                            ticket = self.advanceOwnership.begin(world: epoch)
                            try? await Task.sleep(nanoseconds: 35_000_000)
                            continue
                        }
                        self.notice = "推演通道已重同步，请再次轻触开始"
                        return
                    }
                    nilRetries = 0
                    ahead = nil
                    guard self.owns(ticket) else { continue }
                    // A sustained draw overrun during a drag gives input priority.
                    // Finish applying this step before requesting another one. Never
                    // discard an accepted step or change the simulation's day rules.
                    // Applying a new day also starts visible panel reads. Let those
                    // readers register before scheduling another local batch.
                    if !Task.isCancelled, self.playing,
                       isRemoteNow || !(self.controller.sheetOpen || self.controller.modalOpen),
                       !self.controller.deferLocalPrefetch(speed: self.speed, remote: isRemoteNow) {
                        ahead = self.requestStep(days: days, ticket: ticket, revision: revision)
                    }
                    // A prefetched local batch can finish early for an event or
                    // for a foreground read. Report only days actually advanced.
                    if !data.isRemote, dayBeforeStep >= 0, case .success(let frame) = data.result {
                        deliveredDays = max(0, frame.day - dayBeforeStep)
                    }
                    self.lastDays = deliveredDays
                    try await self.apply(step: data, ticket: ticket)
                }
                catch { if self.owns(ticket) { self.failure = error.localizedDescription; self.pause() }; return }
                guard self.loopToken == token, self.playing, !Task.isCancelled else { return }
                let dayAfterStep = self.state?.day ?? -1
                if dayAfterStep == dayBeforeStep {
                    stagnantSteps += 1
                    if stagnantSteps >= 2 {
                        stagnantSteps = 0
                        ahead = nil
                        if let snapData = await self.native.state(), let snap = await Self.decode(GameState.self, from: snapData) {
                            if let hidden = snap.pendingHistoricalEvent {
                                self.recentlyResolvedEventIds.removeValue(forKey: hidden.id)
                                if hidden.resolved == true {
                                    _ = await self.native.resolveHistoricalEvent(eventId: hidden.id, choiceIndex: 0)
                                    continue
                                } else {
                                    self.apply(snap)
                                    return
                                }
                            }
                        }
                    }
                } else {
                    stagnantSteps = 0
                }
                let spent = Date().timeIntervalSince(started)
                if !far, deliveredDays > 0 { self.dayCost = self.dayCost * 0.7 + min(spent / Double(deliveredDays), self.dayCost * 2.5) * 0.3 }
                let thermalPenalty = (far || isRemoteNow) ? 0.0 : min(0.055, spent * max(0.0, 1.0 / max(0.25, Energy.duty) - 1.0))
                let rest = max(stepTime - spent, thermalPenalty)
                if rest > 0.003 { try? await Task.sleep(nanoseconds: UInt64(rest * 1_000_000_000)) } else { await Task.yield() }
            }
        }
    }
    func pause(saving: Bool = true, fetchFullState: Bool = true) {
        let was = playing
        loopToken = nil
        loop?.cancel()
        loop = nil
        playing = false
        controller.highSpeed = false
        controller.simDaysPerSecond = 0
        let wasRemote = remoteAddress != nil
        if wasRemote && !appInBackground {
            Task { [weak self] in
                guard let self else { return }
                await self.syncRemoteStream(resetEpoch: true)
                // 仅在普通手动暂停时拉回全量状态；历史事件弹窗轻量暂停跳过全量下载，彻底消除弹出卡顿！
                if fetchFullState, let data = await self.native.state(), let full = await Self.decode(GameState.self, from: data), !self.playing, !self.appInBackground {
                    self.apply(full)
                }
            }
        }
        if was, saving, let s = state { apply(s) }
        // v14.0.0：云端或断链重连期间绝不以本机旧态覆写本地磁盘存档！
        if !wasRemote && !remoteReconnecting && !reconnecting, saving, was, let day = state?.day { save(); lastSavedDay = day }
    }
    func cycleSpeed() {
        speed = speed == 1 ? 2 : speed == 2 ? 4 : speed == 4 ? 8 : speed == 8 ? 16 : speed == 16 ? 32 : speed == 32 ? 64 : 1
        controller.highSpeed = playing && speed >= 4
    }
    func stepOnce() {
        guard !replayActive, !playing, phase == .playing, state != nil else { return }
        let ticket = advanceOwnership.begin(world: worldEpoch), revision = nativeRevision
        let previous = singleStep?.world == worldEpoch ? singleStep?.task : nil
        let task = Task { [weak self] in
            if let previous { await previous.value }
            guard let self, self.phase == .playing, self.worldEpoch == ticket.world else { return }
            if let data = await self.native.step(days: 1, revision: revision, producer: ticket.producer), self.owns(ticket) {
                do { try await self.apply(step: data, ticket: ticket) }
                catch { if self.owns(ticket) { self.failure = error.localizedDescription } }
            }
        }
        singleStep = (worldEpoch, task)
    }

    /// The web engine's world goes to the Swift engine, which runs it from now on.
    func handOver(applyNewWorldRules: Bool = false, rebelMode: String? = nil) async throws {
        let epoch = worldEpoch
        let webHost = ensureLegacyEngine()
        await Task.yield()
        let text = try await webHost.call("nativeWorld()", timeout: 90)
        try checkWorld(epoch)
        let opened = try await native.open(Data(text.utf8), world: epoch, requirePlayableMap: false)
        try checkWorld(epoch)
        nativeRevision = opened.revision
        try await finishHandOver(epoch, applyNewWorldRules: applyNewWorldRules, rebelMode: rebelMode)
    }
    /// 交接的后半段（网页世界交给 Swift 之后，或 Swift 建好之后）：云端调校、本作规则与 Swift 引擎的首个状态。
    private func finishHandOver(_ epoch: Int, applyNewWorldRules: Bool, rebelMode: String? = nil) async throws {
        await applyCloud()
        try checkWorld(epoch)
        await native.enableAppRules()
        try checkWorld(epoch)
        if applyNewWorldRules { try await applyNewWorldWarRules(epoch) }
        if let rebelMode, !rebelMode.isEmpty {
            _ = await native.setRebelMode(rebelMode)
            try checkWorld(epoch)
        }
        // The Swift engine's own first state (its army points, the arms by culture) replaces the web
        // engine's at once: otherwise the first step after 开始 slid every army from the web's
        // points to the engine's, a burst of "teleport" walks before the game began.
        if let data = await native.state(), let next = await Self.decode(GameState.self, from: data) {
            try checkWorld(epoch)
            controller.snapArmies = true
            state = nil   // no heralds for the web state's wars and events read again
            apply(next)
        }
    }
    func apply(step: NativeHost.Step, ticket: AdvanceOwnership.Ticket) async throws {
        // v11.0.0 零 await 流水线：状态元信息随 StepPacket 一次性携带，不再发 3 次 `await native.*` 抢占串行 actor 锁死 `ahead` 预取！
        guard owns(ticket) else { return }
        if step.lost { remoteLost(); return }
        let isRemote = step.isRemote
        let lz4Slim = step.serverSupportsLZ4
        let next = try step.result.get()
        guard owns(ticket) else { return }
        // 严格单调日序守卫：推演运行中若收到任何迟到/乱序旧帧，立即静默丢弃，绝不拉回军队或扰动插值节拍！
        if playing, let cur = state, next.day < cur.day { return }
        if remoteAddress != nil, !isRemote, !step.syncingToRemote { remoteAddress = nil; remoteTransport = ""; remoteRTTMs = nil }
        let now = CACurrentMediaTime()
        if isRemote, !controller.isInteracting, now - lastTelemetryPublishAt >= 1.0 {
            lastTelemetryPublishAt = now
            if let live = native.liveRTTMs ?? step.rttMs, remoteRTTMs != live { remoteRTTMs = live }
        }
        if playing, let last = lastApplied {
            let dt = now - last
            if dt.isFinite && dt > 0.005 && dt < 0.85 {
                let nextStep = stepInterval * 0.78 + dt * 0.22
                if nextStep.isFinite { stepInterval = nextStep }
            }
        }
        lastApplied = playing ? now : nil
        controller.highSpeed = playing && speed >= 4
        controller.tween = playing ? min(0.45, max(0.055, stepInterval * 1.12)) : 0.22
        let dayRate = playing ? Double(max(0, lastDays)) / max(0.025, stepInterval) : 0.0
        controller.simDaysPerSecond = dayRate.isFinite ? min(180.0, max(0.0, dayRate)) : 0.0
        let applying = CACurrentMediaTime()
        apply(next, fromSlimStream: isRemote && (remotePushActive || lz4Slim))
        onAdvanceApplied?(next.day)
        let applyElapsed = CACurrentMediaTime() - applying
        applyCost = applyCost * 0.7 + applyElapsed * 0.3
        PerfLog.stages.record(.apply, ms: applyElapsed * 1000)
        if controller.showMetrics {
            let kbTag = (isRemote && (remoteFrameKB ?? 0) > 0) ? String(format: " · %.1fKB/帧", remoteFrameKB ?? 0) : ""
            let netTag = isRemote ? " · \(remoteTransport.isEmpty ? "在线" : remoteTransport) \(remoteRTTMs.map { "\($0)ms" } ?? "")\(kbTag)" : ""
            controller.simText = String(format: "  推演 %.1f ms/日 · 每步 %d 日 · 界面 %.1f ms%@  ", dayCost * 1000, lastDays, applyCost * 1000, netTag)
        }
        // 本机推演按设定间隔自动存档；远程连接时由电脑/云服务器在服务端每 60 秒静默落盘热备，
        // 彻底杜绝旧版每 30 秒把 5–15 MB 全量存档拉回手机导致的周期性卡顿与断流！
        if remoteAddress == nil {
            let interval = Double(controller.play.autosave)
            if interval > 0, next.day != lastSavedDay, Date().timeIntervalSince(lastSaveTime) >= interval { save(); lastSavedDay = next.day; lastSaveTime = Date() }
        }
    }

    /// 战况飘字: each province's battle losses this step (and fleets' hull lost at sea) float up over the
    /// map, so a fight reads at a glance. Ten at most a step, the biggest first.
    private func battleHits(_ a: GameState, _ b: GameState) {
        guard controller.onHits != nil, controller.reveal >= 1, controller.play.showArmies,
              controller.play.showBattleFloats, !controller.sheetOpen else { return }
        var before: [String: Int]?
        var byProvince = [Int: (x: Float, y: Float, n: Int, loss: Int)]()
        for (i, x) in b.armies.enumerated() where x.province >= 0 && x.x.isFinite && x.y.isFinite {
            guard x.status == "fighting" || x.status == "retreating" else { continue }
            let prior: Int?
            if i < a.armies.count && a.armies[i].id == x.id {
                prior = a.armies[i].troops
            } else {
                if before == nil {
                    var lookup = [String: Int](minimumCapacity: a.armies.count)
                    for old in a.armies { lookup[old.id] = old.troops }
                    before = lookup
                }
                prior = before?[x.id]
            }
            guard let t = prior, t > x.troops else { continue }
            var e = byProvince[x.province] ?? (0, 0, 0, 0)
            e.x += x.x; e.y += x.y; e.n += 1; e.loss += t - x.troops
            byProvince[x.province] = e
        }
        var hits = byProvince.values.filter { $0.loss >= 20 && $0.n > 0 }.sorted { $0.loss > $1.loss }.prefix(8)
            .map { (x: $0.x / Float($0.n), y: $0.y / Float($0.n), text: "−" + Names.wan($0.loss), naval: false) }
        var hull = [String: (hull: Double, crew: Int, ships: Int)]()
        for f in a.fleets ?? [] { hull[f.id] = (f.hull, f.crew, f.ships) }
        for f in (b.fleets ?? []) where f.x.isFinite && f.y.isFinite {
            guard let old = hull[f.id] else { continue }
            let rawDrop = (old.hull - f.hull) * 100
            guard rawDrop.isFinite else { continue }
            let hullDrop = Int(min(100, max(-100, rawDrop.rounded())))
            let crewDrop = old.crew - f.crew
            guard hullDrop >= 2 || crewDrop >= 15 else { continue }
            if hits.count >= 10 { break }
            let text = hullDrop >= 3 || crewDrop < 15 ? "−\(hullDrop)%舰体" : "−\(crewDrop)水兵"
            hits.append((x: f.x, y: f.y, text: text, naval: true))
        }
        if !hits.isEmpty { controller.onHits?(hits) }
    }

    func apply(_ rawNext: GameState, fromSlimStream: Bool = false) {
        if replayActive { return }
        let previous = state
        // 严格单调日序守卫：推演中绝不允许任何迟到的 ahead / state() / syncRemoteStream / handoff 旧帧把世界和军队拉回！
        // 仅在暂停态（读档/继续/回溯）或首帧（previous == nil）允许日期回退。
        if playing, let previous, rawNext.day < previous.day { return }
        // v11 精简流增量合并：服务端在未变化时将静态低频数组置 nil、重复事件置 []、疆域发 ownersDelta，客户端自动平滑还原。
        var next = rawNext
        // Local fast steps and remote deltas both omit unchanged transfer history.
        // Never carry it across a reload, world switch, explicit empty list or rewind.
        if let previous, let session = mergeHistorySession, session.world == worldID,
           session.epoch == worldEpoch, next.day >= previous.day, next.mergeHistory == nil {
            next.mergeHistory = previous.mergeHistory
            if next.mergeArchiveThroughDay == nil { next.mergeArchiveThroughDay = previous.mergeArchiveThroughDay }
        }
        if let previous, fromSlimStream || (remotePushActive && playing) {
            if next.owners.isEmpty {
                if let delta = next.ownersDelta, !previous.owners.isEmpty {
                    var rebuilt = previous.owners
                    var i = 0
                    while i + 1 < delta.count {
                        let idx = delta[i]
                        let owner = delta[i + 1]
                        if idx >= 0 && idx < rebuilt.count { rebuilt[idx] = owner }
                        i += 2
                    }
                    next.owners = rebuilt
                } else if !previous.owners.isEmpty {
                    next.owners = previous.owners
                }
            }
            if next.nations.isEmpty && !previous.nations.isEmpty { next.nations = previous.nations }
            if next.fleets == nil && next.fleetDeltaMode != true { next.fleets = previous.fleets }
            if next.ports == nil { next.ports = previous.ports }
            if next.forts == nil { next.forts = previous.forts }
            if next.holy == nil { next.holy = previous.holy }
            if next.wonders == nil { next.wonders = previous.wonders }
            if next.ruins == nil { next.ruins = previous.ruins }
            if next.yards == nil { next.yards = previous.yards }
            if next.events.isEmpty && !previous.events.isEmpty { next.events = previous.events }
            next.resolveUnitUpdates(from: previous)
        }
        // v11.0.0：本机推演完全跳过 streamBuffer 基线拷贝；远程主动推流时严禁反向覆写后台解码队列基线！
        if remoteAddress != nil && !fromSlimStream && !remotePushActive {
            if !next.owners.isEmpty { native.streamBuffer.seedBaselineOwners(next.owners) }
            native.streamBuffer.seedBaselineArmies(next.armies)
        }
        native.noteDisplayedDay(next.day)
        // v11.0.0 关键性能修复：仅值变化时写入 @Published activeHistoricalRoute，根除每步 15–30Hz 无效全屏 SwiftUI diff 击穿节流与滑屏保护！
        if let hr = next.historicalRoute, !hr.isEmpty, activeHistoricalRoute != hr {
            activeHistoricalRoute = hr
        }
        var openedModalThisFrame = false
        if let modal = next.pendingHistoricalEvent {
            // v15.0.0：若该事件刚刚被玩家点完（云端在途缓冲帧尚未冲刷完），直接忽略，绝不反复重弹！
            let justResolved = recentlyResolvedEventIds[modal.id].map { Date().timeIntervalSince($0) < 6.5 } ?? false
            if !justResolved && pendingHistoricalModal?.id != modal.id {
                // v24.0.0 根治「游戏过程中频繁自动暂停」：
                // 1) 未批阅的多分支重大抉择（resolved != true）必须弹窗停表等待玩家亲手拍板；
                // 2) 已自动结算的历史快报/演义新闻（resolved == true）默认以顶部非阻塞快报横幅呈现并后台自动确认，绝不打断推演！（仅当玩家主动开启「大事暂停」`controller.play.pauseOnNews` 时才停表）。
                let isResolvedNews = (modal.resolved == true)
                let pauseForResolvedNews = controller.play.pauseOnNews && !UserDefaults.standard.bool(forKey: "events.expressBanner")
                if isResolvedNews && !pauseForResolvedNews && (!ShotTour.on || ShotTour.capturingScenario) {
                    recentlyResolvedEventIds[modal.id] = Date()
                    expressEventToast = modal
                    expressEventTask?.cancel()
                    expressEventTask = Task { @MainActor [weak self] in
                        guard let self else { return }
                        var res = await self.native.resolveHistoricalEvent(eventId: modal.id, choiceIndex: 0)
                        if !res.ok {
                            try? await Task.sleep(nanoseconds: 240_000_000)
                            guard !Task.isCancelled else { return }
                            res = await self.native.resolveHistoricalEvent(eventId: modal.id, choiceIndex: 0)
                        }
                        guard !Task.isCancelled else { return }
                        if let data = res.state, let resolved = await Self.decode(GameState.self, from: data),
                           !Task.isCancelled, !self.playing, self.pendingHistoricalModal == nil || self.pendingHistoricalModal?.id == modal.id {
                            self.apply(resolved)
                        }
                        try? await Task.sleep(nanoseconds: 4_800_000_000)
                        guard !Task.isCancelled else { return }
                        if self.expressEventToast?.id == modal.id { self.expressEventToast = nil }
                    }
                } else {
                    openedModalThisFrame = true
                    wasPlayingBeforeModal = playing
                    if playing && !ShotTour.on { pause(saving: false, fetchFullState: false) }
                    // v38.0.1 防误触与微操保护：
                    // 1) 若玩家正在拖屏、框选或微操调兵，默认先收入顶部「待批奏折」折叠条并停表，绝不暴力砸脸打断手势；
                    // 2) 若刚批阅完上一条事件不足 0.45 秒，缓冲 0.45 秒后再展开新弹窗，配合弹窗内 0.65 秒保护窗彻底根治连点误选！
                    let playerBusyMicro = !ShotTour.on && (
                        controller.isInteracting
                        || controller.boxSelecting
                        || controller.marchingArmy != nil
                        || controller.marchingFleet != nil
                    )
                    let sinceLastResolve = CACurrentMediaTime() - lastEventResolvedAt
                    deferredEventPresentTask?.cancel()
                    deferredEventPresentTask = nil
                    if playerBusyMicro {
                        eventModalMinimized = true
                        controller.modalOpen = false
                        pendingHistoricalModal = modal
                        GameFeel.shared.newsTap()
                    } else if !ShotTour.on && lastEventResolvedAt > 0 && sinceLastResolve < 0.45 {
                        eventModalMinimized = true
                        controller.modalOpen = false
                        pendingHistoricalModal = modal
                        let waitNs = UInt64(max(0.08, 0.45 - sinceLastResolve) * 1_000_000_000)
                        deferredEventPresentTask = Task { @MainActor [weak self] in
                            try? await Task.sleep(nanoseconds: waitNs)
                            guard !Task.isCancelled, let self, self.pendingHistoricalModal?.id == modal.id else { return }
                            self.eventModalMinimized = false
                            self.controller.modalOpen = true
                            GameFeel.shared.scrollOpen()
                        }
                    } else {
                        eventModalMinimized = false
                        controller.modalOpen = true
                        pendingHistoricalModal = modal
                        if !ShotTour.on { GameFeel.shared.scrollOpen() }
                    }
                }
            }
        } else if next.pendingHistoricalEvent == nil && pendingHistoricalModal != nil {
            // 若云端或引擎已自动收起该号外事件，同步解除本地弹窗遮罩，绝不遗留死模态
            if pendingHistoricalModal?.resolved == true, !eventReader.isReading {
                pendingHistoricalModal = nil
                eventModalMinimized = false
                controller.modalOpen = false
            }
        }
        mergeHistorySession = (worldID, worldEpoch)
        state = next
        // Keep the receipt selected, but never let a pending map tap target the replacement slot.
        if let index = controller.marchingArmy, let id = controller.selectedArmyId {
            let live = resolveArmy(id: id, fallback: index)?.index
            if live != index { controller.marchingArmy = live }
        }
        if let index = controller.marchingFleet, let id = controller.selectedFleetId {
            let live = resolveFleet(id: id, fallback: index)?.index
            if live != index { controller.marchingFleet = live }
        }
        // v12.0.0 根治事件弹出卡顿：事件模态刚弹出的这一帧直接让出主线程预算给弹窗动效，跳过同帧全图 WorldMap 深拷贝与 flushSync()！
        if openedModalThisFrame {
            return
        }
        if let nukeProv = next.lastNukeProvince, nukeProv >= 0,
           let nukeDay = next.lastNukeDay,
           (nukeDay > lastHandledNukeDay || (nukeDay == lastHandledNukeDay && nukeProv != lastHandledNukeProvince)) {
            lastHandledNukeDay = nukeDay
            lastHandledNukeProvince = nukeProv
            controller.nukeFlash = (id: UUID(), province: nukeProv)
            GameFeel.shared.cannon()
        }
        let dayOfYear = max(0, min(359, ((max(1, min(12, next.date.month)) - 1) * 30 + max(1, min(30, next.date.day)) - 1) % 360))
        controller.seasonPhase = Float(dayOfYear) / 360.0
        if let eraId = next.historicalEra, !eraId.isEmpty {
            if controller.activeHistoricalEra != eraId {
                controller.activeHistoricalEra = eraId
                GameFeel.shared.setHistoricalEra(eraId)
            }
        } else if !controller.activeHistoricalEra.isEmpty {
            controller.activeHistoricalEra = ""
            GameFeel.shared.setHistoricalEra("")
        }
        var newEvents: [GameState.Event] = []
        if let previous {
            newEvents = GameState.Event.additions(previous: previous.events, current: next.events)
            announce(previous, next, newEvents: newEvents)
            if let cur = herald, !ShotTour.on, !Self.isHeraldTimely(cur, state: next) {
                herald = nil
            }
            if playing { battleHits(previous, next) }
        }
        guard let currentWorld = controller.world ?? map else { return }
        // Install territory changes immediately for the conquest animation. Throttle label-only updates.
        if let labels = next.labels { pendingLabels = labels }
        let now = CACurrentMediaTime()
        let provinces = currentWorld.meta.provinces
        if lastSubmittedOwners.count != provinces.count {
            lastSubmittedOwners = provinces.map(\.nation)
        }
        let ownerChanged = next.owners.enumerated().contains { $0.offset < lastSubmittedOwners.count && lastSubmittedOwners[$0.offset] != $0.element }
        let labelsChanged: Bool = {
            guard let labels = pendingLabels else { return false }
            return currentWorld.meta.labels != labels
        }()
        // 推演期间疆域易主重绘保持丝滑灵敏（常规地图 0.18/0.32s；≥180 州大图 0.24/0.38s），
        // 且仅在 owners / labels / nation 元数据真实变化时才写回 controller.world，彻底消除无意义 WorldMap 拷贝！
        let hugeMap = provinces.count >= 180
        let gateSec: Double = hugeMap ? (speed < 4 ? 0.22 : (speed >= 16 ? 0.28 : 0.34)) : (speed < 4 ? 0.16 : (speed >= 16 ? 0.22 : 0.28))
        let ownerGate = (!playing || now - lastMapUpdate >= gateSec)
        let shouldApplyTerritory = (ownerChanged && ownerGate) || (labelsChanged && (!playing || now - lastMapUpdate >= 0.45))

        // States founded by rebellion or civil war, and renamed states, join the legend.
        let existingNations = currentWorld.meta.nations
        var legendChanged = false
        for (i, s) in next.nations.enumerated() {
            guard s.id != nil, let name = s.name, let color = s.color else { continue }
            let capital = s.capital ?? -1
            let polity = s.polity ?? ""
            if i < existingNations.count {
                let old = existingNations[i]
                if old.name != name || old.color != color || old.polity != polity || old.capital != capital {
                    legendChanged = true
                    break
                }
            } else {
                legendChanged = true
                break
            }
        }

        if shouldApplyTerritory || legendChanged {
            // v38.0.2 零整图拷贝快路径：当仅发生 ≤48 州局部易主且国名表/国名标注无变更时，
            // 直接走增量 `TerritoryDelta` 通道并跳过主线程整张 `WorldMap` CoW 拷贝！
            var deltaChanges: [(province: Int, owner: Int)] = []
            if ownerChanged && !legendChanged && !labelsChanged {
                deltaChanges.reserveCapacity(16)
                for (i, owner) in next.owners.enumerated() where i < lastSubmittedOwners.count && lastSubmittedOwners[i] != owner {
                    deltaChanges.append((i, owner))
                    if deltaChanges.count > 48 { break }
                }
            }
            if !deltaChanges.isEmpty && deltaChanges.count <= 48 && !legendChanged && !labelsChanged {
                lastMapUpdate = now
                for ch in deltaChanges where ch.province >= 0 && ch.province < lastSubmittedOwners.count {
                    lastSubmittedOwners[ch.province] = ch.owner
                }
                controller.enqueueTerritoryDelta(deltaChanges)
            } else {
                var world = currentWorld
                var changed = false
                if shouldApplyTerritory {
                    if ownerChanged {
                        for (i, owner) in next.owners.enumerated() where i < world.meta.provinces.count && (world.meta.provinces[i].nation != owner || (i < lastSubmittedOwners.count && lastSubmittedOwners[i] != owner)) {
                            world.meta.provinces[i].nation = owner
                            if i < lastSubmittedOwners.count { lastSubmittedOwners[i] = owner }
                            changed = true
                        }
                    }
                    if let labels = pendingLabels {
                        if world.meta.labels != labels { world.meta.labels = labels; changed = true }
                        pendingLabels = nil
                    }
                    if changed { lastMapUpdate = now }
                }
                if legendChanged {
                    for (i, s) in next.nations.enumerated() {
                        guard let id = s.id, let name = s.name, let color = s.color else { continue }
                        let entry = WorldMeta.Nation(id: id, name: name, color: color, line: s.line ?? color, capital: s.capital ?? -1, culture: s.culture ?? "", polity: s.polity ?? "", religion: s.religion ?? "")
                        if i < world.meta.nations.count {
                            let old = world.meta.nations[i]
                            if old.name != name || old.color != color || old.polity != entry.polity || old.capital != entry.capital {
                                world.meta.nations[i] = entry; changed = true
                            }
                        } else {
                            world.meta.nations.append(entry); changed = true
                        }
                    }
                    map?.meta.nations = world.meta.nations
                }
                if changed {
                    // Label-only and legend-only snapshots also replace any
                    // queued deltas. Carry forward the last submitted owners,
                    // including those not yet drawn behind a full sheet.
                    if !shouldApplyTerritory || !ownerChanged {
                        for i in world.meta.provinces.indices where i < lastSubmittedOwners.count
                            && world.meta.provinces[i].nation != lastSubmittedOwners[i] {
                            world.meta.provinces[i].nation = lastSubmittedOwners[i]
                        }
                    }
                    controller.world = world
                }
            }
            refreshMaritimeOverlay(owners: next.owners, wars: next.wars, force: false)
            refreshStrategicFlows(force: false)
        } else if !labelsChanged {
            pendingLabels = nil
        }
        if previous == nil || previous?.wars.count != next.wars.count {
            refreshMaritimeOverlay(owners: next.owners, wars: next.wars, force: previous == nil)
            refreshStrategicFlows(force: previous == nil)
        }
        // v38.1.7：将实时合围断供军团坐标直传 GPU Instanced 红圈并更新隔离 Overlay Store
        var encircledPts = [SIMD2<Float>]()
        for a in next.armies where a.encircled == true && a.x.isFinite && a.y.isFinite {
            encircledPts.append(SIMD2<Float>(a.x, a.y))
            if encircledPts.count >= 32 { break }
        }
        if encircledPts != controller.encircledPoints {
            controller.encircledPoints = encircledPts
            controller.encircledRevision &+= 1
        }
        if mapOverlay.encircledArmyCount != encircledPts.count {
            mapOverlay.encircledArmyCount = encircledPts.count
        }
        // v38.5.5 / v39.2.9：仅空军机场或战机编队有变化时重建渲染条目，避免古代/和平每步主线程空转分配
        let airChanged = previous == nil || next.airbases != previous?.airbases || next.airSorties != previous?.airSorties
        if airChanged, let meta = map?.meta {
            let cityByProv = cityByProvCache
            func airPin(_ p: Int) -> SIMD2<Float>? {
                guard meta.provinces.indices.contains(p) else { return nil }
                if let c = cityByProv[p] { return SIMD2(c.x, c.y) }
                return SIMD2(meta.provinces[p].x, meta.provinces[p].y)
            }
            func airRGB(_ n: Int) -> SIMD4<Float> {
                let c = n >= 0 && n < meta.nations.count ? (RGB(css: meta.nations[n].color) ?? RGB(0.6, 0.6, 0.6)) : RGB(0.6, 0.6, 0.6)
                return SIMD4(Float(c.r), Float(c.g), Float(c.b), 1.0)
            }
            var airBaseItems = [MapRenderer.AirbaseRenderItem]()
            if let bases = next.airbases, !bases.isEmpty {
                airBaseItems.reserveCapacity(bases.count)
                for b in bases {
                    guard let pt = airPin(b.province), b.range.isFinite, b.range > 4 else { continue }
                    airBaseItems.append(MapRenderer.AirbaseRenderItem(
                        province: b.province,
                        pos: pt,
                        color: airRGB(b.nation),
                        level: b.level,
                        radar: b.radar,
                        rangeWorld: Float(b.range),
                        superiority: Float(b.superiority)
                    ))
                }
            }
            var airSortieItems = [MapRenderer.AirSortieRenderItem]()
            if let sorties = next.airSorties, !sorties.isEmpty {
                airSortieItems.reserveCapacity(sorties.count)
                for s in sorties {
                    guard let p0 = airPin(s.from), let p1 = airPin(s.to) else { continue }
                    let phase = Float((s.from &* 31 &+ s.to &* 17 &+ s.nation &* 7) & 0x3FF) / 160.0
                    airSortieItems.append(MapRenderer.AirSortieRenderItem(
                        nation: s.nation,
                        from: p0,
                        to: p1,
                        color: airRGB(s.nation),
                        kind: s.kind,
                        intensity: Float(s.intensity),
                        phase: phase
                    ))
                }
            }
            if airBaseItems != controller.airbases || airSortieItems != controller.airSorties {
                controller.airbases = airBaseItems
                controller.airSorties = airSortieItems
                controller.airRevision &+= 1
            }
        }
        // 海港、航线与地图命中统一使用当前海格锚点，避免同帧重复重建。
        let changedForts = next.forts != previous?.forts ? next.forts : nil
        let changedHoly = next.holy != previous?.holy ? next.holy : nil
        let changedWonders = next.wonders != previous?.wonders ? next.wonders : nil
        let changedRuins = next.ruins != previous?.ruins ? next.ruins : nil
        if let meta = map?.meta, changedForts != nil || changedHoly != nil || changedWonders != nil || changedRuins != nil {
            let cityByProv = cityByProvCache
            func pinPoint(_ p: Int) -> SIMD2<Float>? {
                guard meta.provinces.indices.contains(p) else { return nil }
                if let c = cityByProv[p] { return SIMD2(c.x, c.y) }
                return SIMD2(meta.provinces[p].x, meta.provinces[p].y)
            }
            if let list = changedForts {
                let forts = list.compactMap(pinPoint)
                if forts != controller.forts { controller.forts = forts }
            }
            if let list = changedHoly {
                let holy = list.compactMap { pinPoint($0.province) }
                if holy != controller.holy { controller.holy = holy }
            }
            if changedWonders != nil {
                let wonders = (next.wonders ?? []).compactMap(pinPoint)
                if wonders != controller.wonders { controller.wonders = wonders }
            }
            if changedRuins != nil {
                let ruins = (next.ruins ?? []).compactMap(pinPoint)
                if ruins != controller.ruins { controller.ruins = ruins }
            }
        }
        // v39.2.9：仅灾丰天时州郡有变化时重建天气渲染区，避免每步主线程重复扫描
        if (previous == nil || next.weatherZones != previous?.weatherZones), let meta = map?.meta {
            let baseRadius = max(22, Float(min(currentWorld.width, currentWorld.height)) * 0.058)
            var uiZones: [WeatherOverlayView.Zone] = []
            var gpuZones: [(x: Float, y: Float, radius: Float, kind: Float)] = []
            for wz in (next.weatherZones ?? []) where meta.provinces.indices.contains(wz.province) {
                let kindCode: Int
                switch wz.kind {
                case "snow": kindCode = 1
                case "drought", "famine": kindCode = 2
                case "flood": kindCode = 3
                case "plague": kindCode = 4
                case "harvest": kindCode = 5
                default: continue
                }
                let pr = meta.provinces[wz.province]
                uiZones.append(.init(province: wz.province, x: Double(pr.x), y: Double(pr.y), kind: kindCode))
                gpuZones.append((x: pr.x, y: pr.y, radius: baseRadius, kind: Float(kindCode)))
            }
            if uiZones != controller.weatherZones {
                controller.weatherZones = uiZones
                controller.weatherGPUZones = gpuZones
                controller.weatherRevision &+= 1
            }
        }
        refreshWashes(previous: previous, next: next)
        refreshArmies()
        // v10.0.0：高速推演（≥8×）时将战争特效图层重建限频至 6Hz（0.16s），避免每帧重建几十个 CoreAnimation 箭头引发闪动与主线程尖峰！
        // Read the transient outcome journal before skipping a high-speed effects frame.
        // Only changes in contact membership, not moving positions, bypass the regular throttle.
        let reports = playing ? previous.map { BattleFeedback.newRecords(from: $0, to: next) } ?? [] : []
        let contactChanged = previous?.contacts != next.contacts
            || previous?.sieges.count != next.sieges.count
            || previous?.armies.count != next.armies.count
            || previous?.fleets?.count != next.fleets?.count
        if BattleFeedback.needsRefresh(playing: playing, speed: speed, elapsed: now - lastEffectsRefreshAt,
                                       newEvent: !newEvents.isEmpty, newEvidence: !reports.isEmpty,
                                       contactsChanged: contactChanged)
            || (!controller.effects.retreats.isEmpty && BattleFeedback.changedRetreat(from: previous, to: next)) {
            lastEffectsRefreshAt = now
            refreshEffects(previous: previous, newEvents: newEvents, reports: reports)
        }
        // 单步全部地图数据（疆域/墨晕/军团/特效/海港/天时）一次性原子合批提交至渲染层，彻底消除多轮重复 sync。
        controller.flushSync()
        if mapView != .state && mapView != .terrain, !playing || CACurrentMediaTime() - lastViewRefresh > 1.5 {
            lastViewRefresh = CACurrentMediaTime()
            Task { [weak self] in await self?.refreshView() }
        }
        maybeDirectorCruise(next)
        maybeRecordCheckpoint(next)
    }

    /// 大势观海台（观战巡弋导演镜头）：推演期间自动平滑运镜至合围歼灭饺子圈、焦灼主力会战、危急围城或海战前线；玩家触碰地图后自动礼让 12 秒。
    private func maybeDirectorCruise(_ next: GameState) {
        guard playing, controller.play.directorCruise, !pageOpen, !replayActive, let map else { return }
        let now = CACurrentMediaTime()
        guard controller.allowsDirectorCruise(at: now), now - lastDirectorCruiseTime > 7.0 else { return }
        var targets = [(x: Double, y: Double)]()
        // 1. 最高戏剧性焦点：深陷合围断供的敌我军团（饺子圈绞杀）
        for a in next.armies where a.encircled == true && a.troops > 0 && a.x.isFinite && a.y.isFinite {
            targets.append((Double(a.x), Double(a.y)))
            if targets.count >= 2 { break }
        }
        // 2. 规模最大的焦灼陆战主力会战
        var clashes = [(power: Int, x: Double, y: Double)]()
        for pair in (next.contacts ?? []) where pair.count == 2 && next.armies.indices.contains(pair[0]) && next.armies.indices.contains(pair[1]) {
            let a = next.armies[pair[0]], b = next.armies[pair[1]]
            if a.troops > 0 && b.troops > 0 {
                clashes.append((a.troops + b.troops, Double(a.x + b.x) * 0.5, Double(a.y + b.y) * 0.5))
            }
        }
        for c in clashes.sorted(by: { $0.power > $1.power }).prefix(3) {
            targets.append((c.x, c.y))
        }
        // 3. 危急围城攻坚
        for s in BattleFeedback.urgentSieges(next.sieges, provinceCount: map.meta.provinces.count) {
            let p = map.meta.provinces[s.province]
            targets.append((Double(p.x), Double(p.y)))
        }
        // 4. 海战前线
        for front in GameState.NavalFront.read(in: next).prefix(2) {
            targets.append((front.x, front.y))
        }
        // 5. 兜底：当前最大交战强国都城
        if targets.isEmpty, let w = next.wars.first, map.meta.nations.indices.contains(w.defender) {
            let cap = map.meta.nations[w.defender].capital
            if map.meta.cities.indices.contains(cap) {
                let c = map.meta.cities[cap]
                targets.append((Double(c.x), Double(c.y)))
            }
        }
        guard !targets.isEmpty else { return }
        lastDirectorCruiseTime = now
        let pick = targets[directorCruiseStep % targets.count]
        directorCruiseStep &+= 1
        if pick.x.isFinite && pick.y.isFinite {
            controller.flyForDirector(x: pick.x, y: pick.y)
        }
    }

    /// 校验传报是否仍与当前推演时间、季节和战局一致：超时（>35日）或跨季（如春天事件拖到夏天）立即丢弃，绝不滞后乱弹。
    static func isHeraldTimely(_ h: Herald, state s: GameState) -> Bool {
        if ShotTour.on { return true }
        let age = s.day - h.day
        if age < -2 || age > 35 { return false }
        let curSeason = WorldSeason.of(month: s.date.month)
        let evSeason = WorldSeason.of(month: h.month)
        let isSeasonalKind = (h.kind == .blizzard || h.kind == .drought || h.kind == .flood || h.kind == .harvest || h.kind == .plague)
        let hasSeasonWord = h.text.contains("春") || h.text.contains("夏") || h.text.contains("秋") || h.text.contains("冬")
            || h.text.contains("暴雪") || h.text.contains("大雪") || h.text.contains("封山") || h.text.contains("梅雨")
        if (isSeasonalKind || hasSeasonWord) && evSeason != curSeason {
            return false
        }
        // 文案本身若与当前季节直接矛盾（例如春天文案却在盛夏触发）同样拦截
        if (h.text.contains("春耕") || h.text.contains("仲春") || h.text.contains("早春")) && curSeason != .spring { return false }
        if (h.text.contains("盛夏") || h.text.contains("梅雨") || h.text.contains("酷暑")) && curSeason != .summer { return false }
        if (h.text.contains("秋收") || h.text.contains("金秋")) && curSeason != .autumn { return false }
        if (h.text.contains("隆冬") || h.text.contains("暴雪") || h.text.contains("封山")) && curSeason != .winter { return false }
        if h.kind == .war, h.nations.count >= 2, !s.atWar(h.nations[0], h.nations[1]) {
            return false
        }
        return true
    }

    private static func formatHeraldDate(_ date: GameState.Date, displayYear: Int? = nil) -> String {
        let season = WorldSeason.of(month: date.month).name
        let y = displayYear ?? date.year
        let yearStr = y <= 0 ? "前\(y < 0 ? -y : 1)年" : "\(y)年"
        return "\(yearStr)\(date.month)月·\(season)"
    }

    /// Wars declared or ended and provinces taken since the last state, as banners.
    private func announce(_ old: GameState, _ next: GameState, newEvents: [GameState.Event]) {
        guard controller.play.showHeralds || controller.play.pauseOnNews else { return }
        guard !pageOpen || ShotTour.on else { return }
        guard let map else { return }
        let curDay = next.day
        let curMonth = next.date.month
        let curDateText = Self.formatHeraldDate(next.date, displayYear: next.displayYear)
        func makeHerald(_ kind: Herald.Kind, _ text: String, _ nations: [Int]) -> Herald {
            Herald(kind: kind, text: text, nations: nations, day: curDay, month: curMonth, dateText: curDateText)
        }
        let name = { (n: Int) in n >= 0 && n < map.meta.nations.count ? map.meta.nations[n].name : "" }
        func eventNations(_ e: GameState.Event) -> [Int] {
            if let p = e.province, next.owners.indices.contains(p), next.owners[p] >= 0 {
                return [next.owners[p]]
            }
            let matched = map.meta.nations.indices.filter { !map.meta.nations[$0].name.isEmpty && e.text.contains(map.meta.nations[$0].name) }
            if let best = matched.max(by: { map.meta.nations[$0].name.count < map.meta.nations[$1].name.count }) {
                return [best]
            }
            return []
        }
        let before = Set(old.wars.map(\.id)), after = Set(next.wars.map(\.id))
        for w in next.wars where !before.contains(w.id) {
            enqueue(makeHerald(.war, "\(name(w.attacker))以\(w.casusBelli.isEmpty ? "开战" : w.casusBelli)为由向\(name(w.defender))宣战", [w.attacker, w.defender]))
        }
        for w in old.wars where !after.contains(w.id) {
            enqueue(makeHerald(.peace, "\(name(w.attacker))与\(name(w.defender))议和", [w.attacker, w.defender]))
        }
        // Revolutions, coups, regime shifts, treaties, ultimatums, royal marriages and seasonal weather events are proclaimed with bespoke civilization-matched animations.
        var weatherAnnounced = ShotTour.on
        for e in newEvents {
            let nats = eventNations(e)
            if e.text.contains("最后通牒") {
                enqueue(makeHerald(.ultimatum, e.text, nats))
            } else if e.text.contains("政变") || e.text.contains("兵变") || e.text.contains("夺权") {
                enqueue(makeHerald(.coup, e.text, nats))
            } else if e.text.contains("篡位") || e.text.contains("削藩激变") {
                enqueue(makeHerald(.house, e.text, nats))
            } else if e.text.contains("联姻") || e.text.contains("结为秦晋之好") {
                enqueue(makeHerald(.marriage, e.text, nats))
            } else if e.text.contains("包围网") || e.text.contains("共同防御") || e.text.contains("通商协定") || e.text.contains("斡旋") || e.text.contains("统一战线") || e.text.contains("全面抗战") || e.text.contains("联军") {
                enqueue(makeHerald(.treaty, e.text, nats))
            } else if e.text.contains("革命") || e.text.contains("立宪") || e.text.contains("改称") || e.text.contains("改制") || e.text.contains("禅位") || e.text.contains("改建") || e.text.contains("改行") || e.text.contains("复辟") || e.text.contains("还政于民") {
                enqueue(makeHerald(.regime, e.text, nats))
            } else if !weatherAnnounced {
                let isEnding = e.text.contains("平息") || e.text.contains("缓解") || e.text.contains("已过") || e.text.contains("结束") || e.text.contains("消退")
                if !isEnding {
                    if e.text.contains("暴雪") || e.text.contains("大雪") || e.text.contains("雪灾") || e.text.contains("封山") {
                        enqueue(makeHerald(.blizzard, e.text, nats)); weatherAnnounced = true
                    } else if e.text.contains("大旱") || e.text.contains("旱灾") || e.text.contains("赤地") || e.text.contains("饥荒") {
                        enqueue(makeHerald(.drought, e.text, nats)); weatherAnnounced = true
                    } else if e.text.contains("洪涝") || e.text.contains("洪水") || e.text.contains("水患") || e.text.contains("梅雨") {
                        enqueue(makeHerald(.flood, e.text, nats)); weatherAnnounced = true
                    } else if e.text.contains("瘟疫") || e.text.contains("大疫") {
                        enqueue(makeHerald(.plague, e.text, nats)); weatherAnnounced = true
                    } else if e.text.contains("大稔") || e.text.contains("五谷丰登") || e.text.contains("春耕大兴") {
                        enqueue(makeHerald(.harvest, e.text, nats)); weatherAnnounced = true
                    }
                }
            }
        }
        // Rebellions, restorations, dynasties dying out, capitals moving and ruler death / succession: big news.
        var successionNations = Set<Int>()
        for e in newEvents where e.kind == "accession" {
            let nats = eventNations(e)
            for n in nats { successionNations.insert(n) }
            enqueue(makeHerald(.succession, e.text, nats))
        }
        for e in newEvents {
            let nats = eventNations(e)
            switch e.kind {
            case "uprising": enqueue(makeHerald(.uprising, e.text, nats))
            case "restoration": enqueue(makeHerald(.restoration, e.text, nats))
            case "extinction": enqueue(makeHerald(.extinction, e.text, nats))
            case "capital": enqueue(makeHerald(.capital, e.text, nats))
            case "diplomacy":
                // 君主/元首去世若当刻尚未产生继承人（未触发 accession），仍主动弹出大行崩逝/元首逝世传报
                let isDeath = e.text.contains("驾崩") || e.text.contains("崩逝") || e.text.contains("逝世") || e.text.contains("去世") || e.text.contains("圆寂") || e.text.contains("被处死")
                if isDeath && !nats.contains(where: { successionNations.contains($0) }) {
                    enqueue(makeHerald(.succession, e.text, nats))
                }
            default: break
            }
        }
        // Only a fallen capital is proclaimed (every captured province flooded the screen with banners).
        let capitals = Set(map.meta.nations.compactMap { map.meta.cities.indices.contains($0.capital) ? map.meta.cities[$0.capital].province : nil })
        var captures = 0
        for (p, owner) in next.owners.enumerated() where old.owners.indices.contains(p) && map.meta.provinces.indices.contains(p)
            && old.owners[p] != owner && owner >= 0 && capitals.contains(p) {
            captures += 1; if captures > 1 { break }
            enqueue(makeHerald(.capture, "\(name(owner))攻下\(map.meta.provinces[p].name)", [owner]))
        }
    }
    func dismissHerald() {
        herald = nil
        heraldQueue.removeAll()
        heraldTask?.cancel()
        heraldTask = nil
    }
    private func enqueue(_ h: Herald) {
        if controller.play.pauseOnNews, playing, [Herald.Kind.war, .uprising, .extinction].contains(h.kind) { pause(saving: false) }
        guard controller.play.showHeralds else { return }
        if !ShotTour.on {
            let style = controller.play.heraldStyle
            if style == "off" { return }
            if style == "major" && !h.isMajor { return }
        }
        guard !pageOpen || ShotTour.on else { return }
        if let s = state, !Self.isHeraldTimely(h, state: s) { return }
        if herald?.text == h.text || heraldQueue.contains(where: { $0.text == h.text }) { return }
        heraldQueue.append(h)
        // 严格控制队列深度至多 2 条，确保只弹当前时刻最新大事、杜绝旧事件积压跨季播放。
        while heraldQueue.count > 2 {
            if let low = heraldQueue.firstIndex(where: { $0.kind == .capture }) { heraldQueue.remove(at: low) }
            else { heraldQueue.removeFirst() }
        }
        guard heraldTask == nil else { return }
        heraldTask = Task { [weak self] in
            while let self, !Task.isCancelled, !self.heraldQueue.isEmpty {
                if self.pageOpen && !ShotTour.on {
                    self.herald = nil
                    self.heraldQueue.removeAll()
                    break
                }
                let h = self.heraldQueue.removeFirst()
                if let s = self.state, !Self.isHeraldTimely(h, state: s) { continue }
                self.herald = h
                if ShotTour.on { ShotTour.lastMapHerald = (self.worldID, h) }
                switch h.kind {
                case .war, .uprising, .house, .coup, .ultimatum, .blizzard, .drought, .flood, .plague: GameFeel.shared.news(.warning)
                case .peace, .restoration, .marriage, .treaty, .regime, .harvest: GameFeel.shared.news(.success)
                case .capture, .extinction, .capital, .succession: GameFeel.shared.newsTap()
                }
                // 留足从容阅读时间，杜绝尚未看清便一闪而过；轻点或上滑可随时立即收起。
                let isMajor = [Herald.Kind.war, .coup, .ultimatum, .uprising, .extinction, .regime, .succession, .restoration].contains(h.kind)
                let baseSeconds: Double = isMajor ? 3.6 : (h.kind == .capture ? 2.5 : 3.0)
                let seconds: Double = (self.speed >= 4 && !ShotTour.on) ? max(2.2, baseSeconds * 0.78) : baseSeconds
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                // A host under load may take longer than the banner's normal lifetime to take the shot.
                if ShotTour.on {
                    while !Task.isCancelled, ShotTour.heldHeraldText == h.text {
                        try? await Task.sleep(nanoseconds: 100_000_000)
                    }
                }
                if Task.isCancelled { break }
                self.herald = nil
                try? await Task.sleep(nanoseconds: 260_000_000)
            }
            // A dismissed task can wake after a replacement banner has started.
            if !Task.isCancelled { self?.heraldTask = nil }
        }
    }

    /// 放置军队的动效: a burst of the state's colour where they land and how many rose there.
    func playMuster(nation n: Int, province p: Int, count: Int, at point: SIMD2<Double>? = nil) {
        guard let map else { return }
        let at: SIMD2<Float>
        if let point { at = SIMD2(Float(point.x), Float(point.y)) }
        else if let city = map.meta.cities.first(where: { $0.province == p }) { at = SIMD2(city.x, city.y) }
        else { return }
        let c = n >= 0 && n < map.meta.nations.count ? (RGB(css: map.meta.nations[n].color) ?? RGB(0.6, 0.6, 0.6)) : RGB(0.6, 0.6, 0.6)
        let cul = n >= 0 && n < map.meta.nations.count ? map.meta.nations[n].culture : ""
        var e = controller.effects
        e.bursts.append(.init(id: "muster-\(p)-\(UUID().uuidString)", x: Double(at.x), y: Double(at.y), kind: .founded, r: Double(c.r), g: Double(c.g), b: Double(c.b), culture: cul))
        controller.effects = e
        controller.onHits?([(x: at.x, y: at.y, text: "+\(count) 军", naval: false)])
    }

    private func refreshEffects(previous: GameState?, newEvents: [GameState.Event], reports: [BattleNotice]) {
        guard let state, let map else { return }
        func rgb(_ n: Int) -> (Double, Double, Double) {
            let live = state.nations.indices.contains(n) ? state.nations[n].color : nil
            let current = live.flatMap { RGB(css: $0.trimmingCharacters(in: .whitespacesAndNewlines)) }
            let base = map.meta.nations.indices.contains(n) ? RGB(css: map.meta.nations[n].color) : nil
            let c = current ?? base ?? RGB(0.6, 0.6, 0.6)
            return (Double(c.r), Double(c.g), Double(c.b))
        }
        func cultureOf(_ n: Int) -> String {
            guard n >= 0, n < map.meta.nations.count else { return "" }
            return map.meta.nations[n].culture
        }
        var e = MapEffects()
        let feedbackEnabled = playing && !controller.sheetOpen && !controller.replayLocked
            && controller.reveal >= 1 && controller.play.showArmies
        if feedbackEnabled && controller.play.showBattleFloats {
            let now = CACurrentMediaTime()
            let summaries = BattleFeedback.summaries(reports)
            for row in summaries where map.meta.provinces.indices.contains(row.province) {
                let p = map.meta.provinces[row.province]
                // 普通接触不能在下一帧把刚发生的突破挤掉。
                let prefix = row.breakthrough ? "breakthrough-" : "outcome-"
                e.outcomes.append(.init(key: prefix + String(row.province), x: Double(p.x), y: Double(p.y),
                                        title: row.title, expires: now + 2.0, breakthrough: row.breakthrough))
            }
            // 在同地同类的提示中仅保留最新一条。
            let newKeys = Set(e.outcomes.map(\.key))
            for old in controller.effects.outcomes where old.expires > now && !newKeys.contains(old.key) {
                if e.outcomes.count >= 48 { break }
                e.outcomes.append(old)
            }
        }
        // The original BattleSword plays between every pair of armies in contact; pairs at one
        // spot share a single animation.
        var spots = [String: (x: Double, y: Double, n: Double)]()
        var sides = [String: (Int, Int)](), ends = [String: (Double, Double, Double, Double)]()
        var fighters = [String: [Int: Int]]()
        var navalStrengths = [String: GameState.SeaBattleStrength]()
        for pair in battleFronts.contacts {
            let a = state.armies[pair.left], b = state.armies[pair.right]
            let x = (Double(a.x) + Double(b.x)) / 2, y = (Double(a.y) + Double(b.y)) / 2
            let key = pair.key
            let old = spots[key] ?? (0, 0, 0)
            spots[key] = (old.x + x, old.y + y, old.n + 1)
            if sides[key] == nil {
                sides[key] = (a.nation, b.nation)
                ends[key] = (Double(a.x), Double(a.y), Double(b.x), Double(b.y))
            }
            fighters[key, default: [:]][pair.left] = a.nation
            fighters[key, default: [:]][pair.right] = b.nation
        }
        for front in GameState.NavalFront.read(in: state) {
            let key = front.id
            spots[key] = (front.x, front.y, 1)
            if front.first >= 0 {
                sides[key] = (front.first, front.second)
                ends[key] = front.ends ?? (front.x, front.y, front.x, front.y)
                navalStrengths[key] = front.strength
            }
        }
        func side(_ n: Int) -> MapEffects.Side? {
            guard let name = MilitaryOverview.resolvedNationName(n, state: state, map: map) else { return nil }
            let c = rgb(n)
            return .init(name: name, r: c.0, g: c.1, b: c.2)
        }
        let isModernFirepower = ["ww1", "ww2", "modern"].contains(state.historicalEra ?? controller.activeHistoricalEra)
        for (key, v) in spots.sorted(by: { $0.key < $1.key }) {
            let s = sides[key]
            var battle = MapEffects.Battle(key: key, x: v.x / v.n, y: v.y / v.n, left: s.flatMap { side($0.0) }, right: s.flatMap { side($0.1) }, culture: s.map { cultureOf($0.0) } ?? "")
            battle.modern = isModernFirepower
            if let p = ends[key] { battle.ax = p.0; battle.ay = p.1; battle.bx = p.2; battle.by = p.3 }
            if let s, let f = fighters[key] {
                var left = FrontStrength(), right = FrontStrength()
                var pressure = ContactPressure()
                var twoSides = s.0 != s.1
                for (i, n) in f {
                    let a = state.armies[i]
                    // The dictionary contains each army only once, even if
                    // it has several opponents on this front.
                    if a.troops > 0, a.status == "fighting", a.embarked != true, a.reorganizing != true {
                        pressure.add(encircled: a.encircled == true, cutSupply: a.supplyState == "cut")
                    }
                    // Match a continuing combatant only. No estimates for
                    // reinforcements, changed indices, retreats or old saves.
                    var prior: Int?
                    if feedbackEnabled, controller.play.showBattleFloats,
                       let previous, previous.day <= state.day, previous.armies.indices.contains(i),
                       !a.id.isEmpty, a.status == "fighting", a.embarked != true {
                        let old = previous.armies[i]
                        if old.id == a.id, old.nation == n, old.province == a.province,
                           old.status == "fighting", old.reorganizing != true, a.reorganizing != true {
                            prior = old.troops
                        }
                    }
                    if n == s.0 {
                        left.add(troops: a.troops, morale: a.morale, previous: prior)
                    } else if n == s.1 {
                        right.add(troops: a.troops, morale: a.morale, previous: prior)
                    } else {
                        twoSides = false
                    }
                    let effP = a.effectivePower ?? Double(a.troops)
                    if n == s.0 {
                        battle.leftTroops += a.troops
                        battle.leftPower += effP
                    } else {
                        battle.rightTroops += a.troops
                        battle.rightPower += effP
                    }
                }
                if !controller.replayLocked, controller.play.showBattleFloats { battle.pressure = pressure.title }
                if twoSides, !controller.replayLocked, controller.play.showBattleFloats,
                   let first = battle.left, let second = battle.right {
                    battle.closeTitle = FrontStrength.caption(
                        left: left, right: right, leftName: first.name, rightName: second.name,
                        showDecrease: feedbackEnabled)
                }
                if state.nations.indices.contains(s.0), state.nations.indices.contains(s.1) {
                    let nL = state.nations[s.0], nR = state.nations[s.1]
                    let tL = nL.milTech ?? 3, tR = nR.milTech ?? 3
                    let aL = nL.airPower ?? 0, aR = nR.airPower ?? 0
                    let tDiff = abs(tL - tR)
                    let aDiff = abs(aL - aR)
                    if tDiff >= 2 {
                        let ratio = max(1.3, min(3.5, 1.0 + Double(tDiff) * 0.42))
                        battle.gapSide = tL > tR ? -1 : 1
                        battle.gapTier = ratio >= 2.5 ? 3 : (ratio >= 1.8 ? 2 : 1)
                        battle.gapShort = String(format: "×%.1f", ratio)
                        battle.gapBadge = String(format: "装备×%.1f", ratio)
                    } else if isModernFirepower && aDiff >= 30 {
                        battle.gapSide = aL > aR ? -1 : 1
                        battle.gapTier = aDiff >= 70 ? 2 : 1
                        battle.gapShort = "空优"
                        battle.gapBadge = "制空压制"
                    } else if battle.leftTroops > 0 && battle.rightTroops > 0 && battle.leftPower.isFinite && battle.rightPower.isFinite && battle.leftPower > 0 && battle.rightPower > 0 {
                        let qL = battle.leftPower / Double(battle.leftTroops)
                        let qR = battle.rightPower / Double(battle.rightTroops)
                        let qRatio = max(qL, qR) / max(0.01, min(qL, qR))
                        if qRatio.isFinite && qRatio >= 1.45 {
                            let clamped = min(3.5, qRatio)
                            battle.gapSide = qL >= qR ? -1 : 1
                            battle.gapTier = clamped >= 2.5 ? 3 : (clamped >= 1.85 ? 2 : 1)
                            battle.gapShort = String(format: "×%.1f", clamped)
                            battle.gapBadge = String(format: "×%.1f", clamped)
                        }
                    }
                }
            }
            if let ns = navalStrengths[key] {
                battle.leftTroops += ns.left
                battle.rightTroops += ns.right
                battle.leftPower += Double(ns.left)
                battle.rightPower += Double(ns.right)
            }
            e.battles.append(battle)
        }
        // A new clash on the map is felt (once per step).
        if feedbackEnabled, let previous,
           ((previous.contacts ?? []).isEmpty && !(state.contacts ?? []).isEmpty)
            || ((previous.seaBattles ?? []).isEmpty && !(state.seaBattles ?? []).isEmpty)
            || reports.contains(where: { $0.kind == .contact }) {
            GameFeel.shared.clash()
        }
        // One-shot bursts: an army destroyed, a state founded, a war declared (shockwave at the defender).
        e.bursts = controller.effects.bursts
        if let previous {
            // v38.9.9 军团离场原因精确分流 + 零跨战区延迟即时阵亡动效：
            // - merged（友军合编）：播鎏金收束脉冲 + 短飘字「并入XX」，绝不误播阵亡爆炸；
            // - disbanded（和平遣散）：播极轻中性提示「整编遣散」，不占阵亡池；
            // - starved（断粮溃散）/ sunk（渡海沉没）/ annexed（随国瓦解）/ combat / rebel / nuke：立即播放对应倒旗/沉船动效（取消 0.8s 跨战区人为延迟）。
            let alive = Set(state.armies.map(\.id))
            let prior = Dictionary(previous.armies.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            // A busy step can evict a transfer from the short, mixed departure feed.
            // Consult the dedicated ledger only for units that actually disappeared.
            func departure(_ id: String, nation: Int, fleet: Bool) -> GameState.ArmyRemoval? {
                let matches: (GameState.ArmyRemoval) -> Bool = {
                    $0.id == id && $0.nation == nation && ($0.unit == "Fleet") == fleet &&
                    $0.day >= previous.day && $0.day <= state.day
                }
                return state.removedArmies?.last(where: matches) ?? state.mergeHistory?.last(where: matches)
            }
            let hasDeadOrReorg = previous.armies.contains(where: { !alive.contains($0.id) }) || state.armies.contains(where: { a in a.reorganizing == true && prior[a.id]?.reorganizing != true })
            var placed = [String: SIMD2<Float>]()
            if hasDeadOrReorg {
                for p in controller.renderer?()?.placedSprites() ?? [] where !p.sprite.key.isEmpty { placed[p.sprite.key] = SIMD2(p.x, p.y) }
            }
            var fallen = [(army: GameState.Army, id: String, at: SIMD2<Float>, reason: String)]()
            var noticeFloats = [(x: Float, y: Float, text: String, naval: Bool)]()
            func appendNotice(x: Float, y: Float, text: String, naval: Bool, cap: Int) {
                guard noticeFloats.count < cap else { return }
                let dup = noticeFloats.contains { $0.text == text && hypot($0.x - x, $0.y - y) < 24 }
                if !dup { noticeFloats.append((x: x, y: y, text: text, naval: naval)) }
            }
            for a in previous.armies where !alive.contains(a.id) {
                guard let rec = departure(a.id, nation: a.nation, fleet: false) else { continue }
                let reason = rec.reason
                if reason == "combat" && !BattleFeedback.confirmedElimination(rec, records: reports) { continue }
                var at = placed[a.id] ?? SIMD2(a.x, a.y)
                if (reason == "combat" || reason == "encircled"), rec.province != a.province,
                   map.meta.provinces.indices.contains(rec.province) {
                    let p = map.meta.provinces[rec.province]
                    at = SIMD2(Float(p.x), Float(p.y))
                }
                switch reason {
                case "merged":
                    let c = rgb(a.nation)
                    e.bursts.append(.init(id: "m\(a.id)", x: Double(at.x), y: Double(at.y), kind: .merged, r: c.0, g: c.1, b: c.2, unit: a.unit, culture: cultureOf(a.nation)))
                    let shortTarget = (rec.targetName ?? "").prefix(6)
                    let label = shortTarget.isEmpty ? "合编主力" : "并入\(shortTarget)"
                    appendNotice(x: at.x, y: at.y, text: label, naval: false, cap: 4)
                case "disbanded":
                    appendNotice(x: at.x, y: at.y, text: "整编遣散", naval: false, cap: 4)
                case "annexed":
                    let c = rgb(a.nation)
                    e.bursts.append(.init(id: "x\(a.id)", x: Double(at.x), y: Double(at.y), kind: .merged, r: c.0, g: c.1, b: c.2, unit: a.unit, culture: cultureOf(a.nation)))
                    appendNotice(x: at.x, y: at.y, text: "随国瓦解", naval: false, cap: 3)
                case "encircled":
                    let c = rgb(a.nation)
                    e.bursts.append(.init(id: "enc\(a.id)", x: Double(at.x), y: Double(at.y), kind: .encircled, r: c.0, g: c.1, b: c.2, unit: a.unit, culture: cultureOf(a.nation)))
                case "starved":
                    fallen.append((a, "d\(a.id)", at, reason))
                    appendNotice(x: at.x, y: at.y, text: "断粮溃散", naval: false, cap: 5)
                case "sunk":
                    fallen.append((a, "d\(a.id)", at, reason))
                    appendNotice(x: at.x, y: at.y, text: "渡海沉没", naval: true, cap: 5)
                case "combat", "rebel", "nuke":
                    fallen.append((a, "d\(a.id)", at, reason))
                default: break
                }
            }
            for a in state.armies {
                guard let old = prior[a.id], a.reorganizing == true, old.reorganizing != true else { continue }
                let at = placed[a.id] ?? SIMD2(old.x, old.y)
                appendNotice(x: at.x, y: at.y, text: "重整", naval: false, cap: 4)
            }
            fallen.sort { $0.army.troops != $1.army.troops ? $0.army.troops < $1.army.troops : $0.id < $1.id }
            var groups = [(key: SIMD2<Int32>, members: [Int])]()
            for (i, f) in fallen.enumerated() {
                guard let x = Int32(exactly: (f.at.x / 18).rounded(.down)),
                      let y = Int32(exactly: (f.at.y / 18).rounded(.down)) else { continue }
                let key = SIMD2(x, y)
                if let k = groups.firstIndex(where: { $0.key == key }) { groups[k].members.append(i) } else { groups.append((key, [i])) }
            }
            var delays = [String: Double]()
            for group in groups {
                let lead = fallen[group.members[0]]
                let at = group.members.reduce(SIMD2<Float>(0, 0)) { $0 + fallen[$1].at } / Float(group.members.count)
                let c = rgb(lead.army.nation)
                let unitKey = lead.reason == "sunk" ? "Fleet" : lead.army.unit
                var burst = MapEffects.Burst(id: lead.id, x: Double(at.x), y: Double(at.y), kind: .destroyed, r: c.0, g: c.1, b: c.2, unit: unitKey, culture: cultureOf(lead.army.nation))
                burst.delay = 0.0
                burst.count = group.members.count
                e.bursts.append(burst)
                for (mi, m) in group.members.enumerated() { delays[fallen[m].army.id] = min(0.06, Double(mi) * 0.02) }
            }
            controller.deathDelays = delays
            // 战舰覆没：舰队沉没时在海面绽开碎船与水柱波纹
            let aliveFleets = Set((state.fleets ?? []).filter { $0.status != "lost" }.map(\.id))
            for f in (previous.fleets ?? []) where f.status != "lost" && !aliveFleets.contains(f.id) {
                let c = rgb(f.nation)
                let record = departure(f.id, nation: f.nation, fleet: true)
                if let transfer = record, transfer.reason == "merged" {
                    let position = placed[f.id] ?? SIMD2(f.x, f.y)
                    e.bursts.append(.init(id: "fm\(f.id)-\(transfer.day)", x: Double(position.x), y: Double(position.y),
                                          kind: .merged, r: c.0, g: c.1, b: c.2, unit: "Fleet", culture: cultureOf(f.nation)))
                    let target = (transfer.targetName ?? transfer.targetId ?? "主力舰队").prefix(8)
                    appendNotice(x: position.x, y: position.y, text: "并入\(target)", naval: true, cap: 4)
                    continue
                }
                guard record?.reason == "sunk" || state.fleets?.contains(where: {
                    $0.id == f.id && $0.nation == f.nation && $0.status == "lost"
                }) == true else { continue }
                var burst = MapEffects.Burst(id: "df-\(f.id)-\(state.day)", x: Double(f.x), y: Double(f.y), kind: .destroyed, r: c.0, g: c.1, b: c.2, unit: "Fleet", culture: cultureOf(f.nation))
                burst.count = max(1, f.ships / 2)
                e.bursts.append(burst)
            }
            if feedbackEnabled && !noticeFloats.isEmpty && controller.play.showBattleFloats && !controller.highSpeed {
                controller.onHits?(noticeFloats)
            }
            for n in previous.nations.count..<max(previous.nations.count, state.nations.count) where n < map.meta.nations.count {
                let c = rgb(n), cap = map.meta.nations[n].capital
                if cap >= 0, cap < map.meta.cities.count { e.bursts.append(.init(id: "n\(n)-\(state.day)", x: Double(map.meta.cities[cap].x), y: Double(map.meta.cities[cap].y), kind: .founded, r: c.0, g: c.1, b: c.2, culture: cultureOf(n))) }
            }
            let before = Set(previous.wars.map(\.id))
            for w in state.wars where !before.contains(w.id) {
                if w.defender >= 0, w.defender < map.meta.nations.count {
                    let cap = map.meta.nations[w.defender].capital
                    if cap >= 0, cap < map.meta.cities.count { e.bursts.append(.init(id: "s\(w.id)", x: Double(map.meta.cities[cap].x), y: Double(map.meta.cities[cap].y), kind: .shock, r: 0.86, g: 0.12, b: 0.1, culture: cultureOf(w.attacker))) }
                }
            }
            // The chronicle's happenings play at the capital of the state they name.
            var ripples = [Int]()
            let kinds: [(String, MapEffects.Burst.Kind)] = [
                ("农民起义", .shock), ("军阀割据", .coup), ("藩镇独立", .coup), ("宗教起义", .regime), ("复国运动", .founded),
                ("复辟", .regime), ("改制", .regime), ("禅位", .regime), ("改建", .regime), ("推行", .talent),
                ("诗文", .talent), ("书院", .talent), ("文艺复兴", .talent), ("寺观", .talent),
                ("五谷丰登", .harvest), ("大稔", .harvest), ("春耕", .harvest), ("人丁兴旺", .harvest), ("婴戏盈门", .harvest),
                ("暴雪", .snow), ("大雪", .snow), ("雪灾", .snow), ("封山", .snow),
                ("大旱", .drought), ("旱灾", .drought), ("赤地", .drought), ("饥荒", .drought),
                ("洪水", .flood), ("洪涝", .flood), ("水患", .flood), ("梅雨", .flood),
                ("天灾", .disaster), ("蝗灾", .disaster), ("地震", .disaster), ("大火", .disaster),
                ("名臣辈出", .talent), ("开科", .talent), ("名医", .talent), ("学者", .talent),
                ("瘟疫", .plague), ("大疫", .plague),
                ("商路大开", .trade), ("互市", .trade), ("宝藏", .trade), ("矿藏", .trade), ("万国来朝", .trade),
                ("篡位", .coup), ("政变", .coup), ("夺权", .coup), ("革命", .coup),
                ("倒台", .regime), ("改称", .regime), ("改行", .regime), ("改奉", .regime), ("破产", .regime),
                ("总罢工", .shock), ("街头冲突", .shock), ("学潮", .shock)
            ]
            for ev in newEvents {
                guard let kind = kinds.first(where: { ev.text.contains($0.0) })?.1 else { continue }
                // Where it happened, when the chronicle knows the place.
                if let p = ev.province, let city = cityByProvCache[p] {
                    let owner = state.owners.indices.contains(p) ? state.owners[p] : -1
                    e.bursts.append(.init(id: "e\(ev.day)-\(ev.text.hashValue)", x: Double(city.x), y: Double(city.y), kind: kind, r: 0.86, g: 0.2, b: 0.12, culture: cultureOf(owner)))
                    if kind == .regime || kind == .coup, owner >= 0, !ripples.contains(owner) { ripples.append(owner) }
                    continue
                }
                let named = map.meta.nations.indices.filter { !map.meta.nations[$0].name.isEmpty && ev.text.hasPrefix(map.meta.nations[$0].name) }
                guard let n = named.max(by: { map.meta.nations[$0].name.count < map.meta.nations[$1].name.count }) else { continue }
                let cap = map.meta.nations[n].capital
                guard map.meta.cities.indices.contains(cap) else { continue }
                let c = rgb(n)
                e.bursts.append(.init(id: "e\(ev.day)-\(ev.text.hashValue)", x: Double(map.meta.cities[cap].x), y: Double(map.meta.cities[cap].y), kind: kind, r: c.0, g: c.1, b: c.2, culture: cultureOf(n)))
                // 改朝换代、政变、篡位：从首都扫过全国的一道墨圈（颜色因此变了的州按换色扫）。
                if kind == .regime || kind == .coup, !ripples.contains(n) { ripples.append(n) }
            }
            if !ripples.isEmpty, !controller.washDemo { controller.washes.ripples = ripples.sorted() }
            e.bursts = Array(e.bursts.suffix(56))
        }
        // Declarations, claimed provinces and peace (WarEffects47): one-shot, keyed by war.
        func pole(_ n: Int) -> (Double, Double)? {
            guard n >= 0, n < map.meta.nations.count else { return nil }
            let c = map.meta.nations[n].capital
            if c >= 0, c < map.meta.cities.count { return (Double(map.meta.cities[c].x), Double(map.meta.cities[c].y)) }
            if let p = state.owners.firstIndex(of: n), p < map.meta.provinces.count { return (Double(map.meta.provinces[p].x), Double(map.meta.provinces[p].y)) }
            return nil
        }
        e.declarations = controller.effects.declarations; e.claims = controller.effects.claims; e.peaces = controller.effects.peaces
        // Province battle arrows in the attacker's shallow → deep colour (MaterialManager.UpdateStateColor).
        // v38.5.5：按有向边去重并剔除极短重叠杂箭，让前线主攻箭线清爽锐利不遮挡军牌。
        var seenArrowEdges = Set<String>()
        for a in state.arrows ?? [] where a.count == 10 {
            guard let from = Int(exactly: a[0]), let to = Int(exactly: a[1]), let nation = Int(exactly: a[2]),
                  a[4...9].allSatisfy(\.isFinite) else { continue }
            let key = "\(from)>\(to)"
            guard seenArrowEdges.insert(key).inserted else { continue }
            let span = hypot(a[8] - a[4], a[9] - a[5])
            guard span >= 4.0 else { continue }
            let c = rgb(nation), shallow = NativeEngine.adjustColor(c, -0.05, -0.05), deep = NativeEngine.adjustColor(c, 0.1, 0.05)
            e.arrows.append(.init(key: key, sx: a[4], sy: a[5], cx: a[6], cy: a[7], ex: a[8], ey: a[9], shallow: shallow, deep: deep))
        }
        if let previous {
            let before = Set(previous.wars.map(\.id)), after = Set(state.wars.map(\.id))
            for w in state.wars where !before.contains(w.id) {
                if let a = pole(w.attacker), let b = pole(w.defender) { e.declarations.append(.init(id: "w\(w.id)", fromX: a.0, fromY: a.1, toX: b.0, toY: b.1)) }
                for (i, c) in (w.claims ?? []).prefix(30).enumerated() where c.province >= 0 && c.province < map.meta.provinces.count {
                    let p = map.meta.provinces[c.province], col = rgb(c.nation)
                    e.claims.append(.init(id: "w\(w.id)-\(c.province)", x: Double(p.x), y: Double(p.y), r: col.0, g: col.1, b: col.2, delay: Double(i) * 0.05))
                }
            }
            for w in previous.wars where !after.contains(w.id) {
                for n in Set(w.participants.map(\.nation) + [w.attacker, w.defender]) { if let p = pole(n) { e.peaces.append(.init(id: "p\(w.id)-\(n)", x: p.0, y: p.1)) } }
            }
            e.declarations = Array(e.declarations.suffix(8)); e.claims = Array(e.claims.suffix(60)); e.peaces = Array(e.peaces.suffix(24))
        }
        if !controller.replayLocked, controller.play.showArmies,
           state.armies.contains(where: { $0.status == "retreating" && $0.travel == "moving" }) {
            let picker = controller.renderer?()?.settlementPicker
            let manifest = PassageManifest(state)
            for a in state.armies where a.status == "retreating" && a.travel == "moving"
                && a.troops > 0 && !a.id.isEmpty && a.x.isFinite && a.y.isFinite
                && a.embarked != true && manifest.carrier(for: a.id) == nil && manifest.trip(for: a.id) == nil {
                let v = picker.flatMap { RetreatDirection.heading(for: a, map: map, picker: $0, manifest: manifest) }
                e.retreats.append(.init(key: "withdraw-\(a.id)", x: Double(a.x), y: Double(a.y),
                                        title: "退却", heading: v, role: .retreat))
            }
        }
        for s in state.sieges where s.province >= 0 && s.province < map.meta.provinces.count {
            let p = map.meta.provinces[s.province], c = rgb(s.nation)
            e.sieges.append(.init(key: "s\(s.province)", x: Double(p.x), y: Double(p.y), progress: s.progress, r: c.0, g: c.1, b: c.2))
        }
        // v39.0.0 清晰四态海港视觉：不再给已封锁/已占领海港误叠「烧城烈焰」；仅在港口正在被夺取途中显示进度，封锁/敌占分别使用拦港链与占领旗标。
        for port in state.ports ?? [] where port.blockaded == true || port.value < 99.5 || (port.occupier >= 0 && port.owner >= 0 && port.occupier != port.owner) {
            let isOccupied = (port.occupier >= 0 && port.owner >= 0 && port.occupier != port.owner)
            let isBlockaded = (port.blockaded == true)
            let attacker = isOccupied ? port.occupier : (state.fleets?.first(where: { ($0.blockading == true || $0.decision == "attacking") && hypot($0.x - port.x, $0.y - port.y) < 72 })?.nation ?? port.occupier)
            let c = rgb(attacker)
            if !isOccupied && !isBlockaded && port.value < 99.5 {
                let prog = max(0.08, 1.0 - port.value / 100.0)
                e.sieges.append(.init(key: "port-\(port.province)", x: Double(port.x), y: Double(port.y), progress: prog, r: c.0, g: c.1, b: c.2))
            }
            if isOccupied || isBlockaded {
                let stateKey = isOccupied ? "occ-\(port.province)-\(attacker)" : "blk-\(port.province)-\(attacker)"
                e.blockades.append(.init(key: stateKey, x: Double(port.x), y: Double(port.y), r: c.0, g: c.1, b: c.2, occupied: isOccupied, value: port.value))
            }
        }
        // 两栖抢滩登陆滩头阵地与近海舰炮岸轰弹道弧
        for a in state.armies where (a.landingDays ?? 0) > 0 && a.troops > 0 && a.status != "destroyed" {
            let c = rgb(a.nation)
            let supportFleet = (state.fleets ?? []).first { $0.status != "lost" && $0.nation == a.nation && hypot($0.x - a.x, $0.y - a.y) <= 120 }
            e.landings.append(.init(
                key: "lnd-\(a.id)",
                x: Double(a.x),
                y: Double(a.y),
                fx: Double(supportFleet?.x ?? a.x),
                fy: Double(supportFleet?.y ?? a.y),
                hasFire: supportFleet != nil,
                r: c.0, g: c.1, b: c.2
            ))
        }
        if playing && (!(state.seaBattles ?? []).isEmpty || e.landings.contains(where: \.hasFire)) {
            GameFeel.shared.cannon()
        }
        // 快速推演合批时保留尚在显示期内的易主反馈，不续期，也不带回回放涟漪。
        let flashTime = CACurrentMediaTime()
        let pendingFlashes = previous == nil ? [] : controller.effects.flashes.suffix(6).filter {
            !$0.atlasStyle && $0.remaining(at: flashTime) > 0
        }
        var flashes = pendingFlashes
        if let previous {
            for (p, owner) in state.owners.enumerated() where p < previous.owners.count && previous.owners[p] != owner && p < map.meta.provinces.count {
                let flashID = "\(state.day)-\(p)"
                guard !pendingFlashes.contains(where: { $0.id == flashID }) else { continue }
                let c = rgb(owner), pr = map.meta.provinces[p]
                flashes.append(.init(id: flashID, x: Double(pr.x), y: Double(pr.y), r: c.0, g: c.1, b: c.2,
                                     culture: cultureOf(owner), receivedAt: flashTime))
            }
        }
        e.flashes = flashes
        // 外交地缘视线弧线：打开某国详情或外交关系高亮时，从该国都城向敌国（朱红）、盟友（青玉）、附庸/宗主（鎏金）绘出丝绒弧线
        if let rn = controller.relationsNation, state.nations.indices.contains(rn), let src = pole(rn) {
            let sn = state.nations[rn]
            for enemy in sn.enemies.prefix(6) {
                if let dst = pole(enemy) {
                    e.geoArcs.append(.init(key: "gw-\(rn)-\(enemy)", fromX: src.0, fromY: src.1, toX: dst.0, toY: dst.1, kind: .war))
                }
            }
            for (other, hex) in controller.relations where other != rn {
                if hex == 0x0000ff, let dst = pole(other) {
                    e.geoArcs.append(.init(key: "ga-\(rn)-\(other)", fromX: src.0, fromY: src.1, toX: dst.0, toY: dst.1, kind: .ally))
                } else if (hex == 0x00ff00 || hex == 0xff00ff), let dst = pole(other) {
                    e.geoArcs.append(.init(key: "gv-\(rn)-\(other)", fromX: src.0, fromY: src.1, toX: dst.0, toY: dst.1, kind: .vassal))
                }
            }
        }
        // 海陆后勤补给脉络：选中某支军团时，连出其与最近本国实控州城/海港的后勤脉络（若孤悬敌境或粮草告急则呈朱砂断线警示）
        let pickedArmy: GameState.Army? = {
            if let sid = controller.selectedArmyId, !sid.isEmpty { return state.armies.first { $0.id == sid } }
            if let aid = controller.selectedArmy, state.armies.indices.contains(aid) { return state.armies[aid] }
            return nil
        }()
        if let a = pickedArmy {
            if a.troops > 0 {
                var bestPt: (Double, Double)? = nil
                var bestDist = Double.infinity
                if let oi = a.supplyOriginProvince, map.meta.provinces.indices.contains(oi) {
                    let pr = map.meta.provinces[oi]
                    bestPt = (Double(pr.x), Double(pr.y))
                    bestDist = hypot(Double(pr.x - a.x), Double(pr.y - a.y))
                } else {
                    for (pi, owner) in state.owners.enumerated() where owner == a.nation && map.meta.provinces.indices.contains(pi) {
                        let pr = map.meta.provinces[pi]
                        let d = hypot(Double(pr.x - a.x), Double(pr.y - a.y))
                        if d < bestDist { bestDist = d; bestPt = (Double(pr.x), Double(pr.y)) }
                    }
                }
                if let src = bestPt, bestDist > 4 {
                    let inOwn = a.province >= 0 && state.owners.indices.contains(a.province) && state.owners[a.province] == a.nation
                    let severed = (a.encircled == true) || (a.supplyState == "cut") || (!inOwn && (a.supplies < 25 || bestDist > 160))
                    e.geoArcs.append(.init(key: "gs-\(a.id)", fromX: src.0, fromY: src.1, toX: Double(a.x), toY: Double(a.y), kind: .supply, severed: severed))
                }
            }
        }
        // 友军水师护航连线：正在执行护航任务的舰队与其掩护的跨海运兵船队之间连出青蓝护航虚线
        if let fleets = state.fleets {
            let embarked = state.armies.filter { $0.troops > 0 && ($0.embarked == true || $0.province < 0) }
            for fl in fleets where fl.status != "lost" && fl.ships > 0 && fl.escorting == true {
                if let nearest = embarked.filter({ $0.nation == fl.nation }).min(by: {
                    hypot(Double($0.x - fl.x), Double($0.y - fl.y)) < hypot(Double($1.x - fl.x), Double($1.y - fl.y))
                }) {
                    let dist = hypot(Double(nearest.x - fl.x), Double(nearest.y - fl.y))
                    if dist > 4 && dist < 240 {
                        e.geoArcs.append(.init(key: "ge-\(fl.id)-\(nearest.id)", fromX: Double(fl.x), fromY: Double(fl.y), toX: Double(nearest.x), toY: Double(nearest.y), kind: .escort))
                    }
                }
            }
        }
        controller.effects = e
    }
}
