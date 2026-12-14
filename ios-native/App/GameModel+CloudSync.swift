import SwiftUI
import UIKit
import simd
import LieguojiCore

extension GameModel {

    private func connectionDetailForTransport(_ transport: String) -> String {
        if transport.contains("局域网") { return "局域网高速直连" }
        if transport.contains("专属云服") { return "九州云服直连" }
        if transport.contains("云端") { return "云端推流中继" }
        return "九州云服直连"
    }

    func syncActiveRouteState(activeId: String?, rttMs: Int? = nil) {
        let cleanActive: String? = (activeId?.isEmpty == false) ? activeId : nil
        var next = computeRoutes
        for i in next.indices {
            let isMatch = (cleanActive != nil && next[i].id == cleanActive)
            next[i].active = isMatch
            if isMatch, let rttMs {
                next[i].rttMs = rttMs
            }
        }
        computeRoutes = next
    }

    /// App 启动时即刻并行预热 5 路推流线路测速，玩家进入任意世界前最优线路即已就绪。
    func prewarmCloudRoutes() {
        guard !probingRoutes else { return }
        routeProbeTask?.cancel()
        routeProbeTask = Task { @MainActor [weak self] in
            await self?.probeAllRoutes()
        }
    }

    /// 并行竞速测速全部 5 条推流专线（1.4s 超时），回填每条线路实时 `rttMs` 并将最快直连与局域网节点注入 `NativeHost`。
    func probeAllRoutes() async {
        guard !probingRoutes else { return }
        probingRoutes = true
        defer { probingRoutes = false }

        let roomCode = NativeHost.activeRoomCode
        let currentActiveId = await native.activeRouteId
        let currentConnected = (remoteAddress != nil)

        struct ProbeResult: Sendable {
            let id: String
            let rttMs: Int?
            let addressOverride: String?
        }

        let results: [ProbeResult] = await withTaskGroup(of: ProbeResult.self) { group in
            for route in ComputeRouteInfo.builtInRoutes {
                group.addTask {
                    switch route.id {
                    case "tencent-443", "tencent-8765", "tencent-8443":
                        let rtt = await NativeHost.probeDirectTCP(route.address, timeout: 1.4)
                        return ProbeResult(id: route.id, rttMs: rtt, addressOverride: nil)
                    case "lan-udp":
                        if let lanAddr = await LANDiscovery.discover(roomCode: roomCode, timeoutSeconds: 0.95) {
                            let rtt = await NativeHost.probeDirectTCP(lanAddr, timeout: 0.9)
                            return ProbeResult(id: route.id, rttMs: rtt, addressOverride: lanAddr)
                        }
                        return ProbeResult(id: route.id, rttMs: nil, addressOverride: nil)
                    default:
                        return ProbeResult(id: route.id, rttMs: nil, addressOverride: nil)
                    }
                }
            }
            var out: [ProbeResult] = []
            for await item in group { out.append(item) }
            return out
        }

        var byId: [String: ProbeResult] = [:]
        for r in results { byId[r.id] = r }

        var updated: [ComputeRouteInfo] = []
        updated.reserveCapacity(ComputeRouteInfo.builtInRoutes.count)
        for base in ComputeRouteInfo.builtInRoutes {
            let probed = byId[base.id]
            let addr = probed?.addressOverride ?? base.address
            let isActive = currentConnected && !currentActiveId.isEmpty && base.id == currentActiveId
            let rtt = probed?.rttMs ?? (isActive ? remoteRTTMs : nil)
            updated.append(ComputeRouteInfo(
                id: base.id,
                name: base.name,
                address: addr,
                tag: base.tag,
                rttMs: rtt,
                active: isActive
            ))
        }
        computeRoutes = updated

        let directCandidates = updated.filter { ["tencent-443", "tencent-8765", "tencent-8443"].contains($0.id) && $0.rttMs != nil }
        let fastestDirect = directCandidates.min(by: { ($0.rttMs ?? Int.max) < ($1.rttMs ?? Int.max) })?.address
        let lanFound = byId["lan-udp"]?.addressOverride
        await native.setRouteProbeHints(fastestDirect: fastestDirect, lanAddress: lanFound)

        if currentConnected, let activeRow = updated.first(where: { $0.active }), let ms = activeRow.rttMs {
            remoteRTTMs = ms
        }
    }
    /// 手动或自动切换至指定 ID 的推流专线（`tencent-8765` / `tencent-8443` / `tencent-443` / `lan-udp`）。返回是否切换成功。
    @discardableResult
    func switchComputeRoute(_ routeId: String) async -> Bool {
        guard !routeSwitchBusy else {
            lastRouteSwitchError = "正在切换算力线路，请稍候…"
            return false
        }
        routeSwitchBusy = true
        lastRouteSwitchError = nil
        defer { routeSwitchBusy = false }

        remoteOfflineManual = false
        UserDefaults.standard.set(false, forKey: "remote.offlineManual")

        let target = computeRoutes.first(where: { $0.id == routeId })
            ?? ComputeRouteInfo.builtInRoutes.first(where: { $0.id == routeId })
        guard let target else { return false }

        // v12.0.0：若处于本机推演中，切线上传期间先暂挂本地步进，彻底杜绝边传边跑触发二次上传与 10s step 超时自杀！
        let wasPlayingLocal = playing && remoteAddress == nil
        if wasPlayingLocal {
            pause(saving: false, fetchFullState: false)
        }
        defer {
            if wasPlayingLocal && !playing && phase == .playing && !appInBackground {
                play()
            }
        }

        switch routeId {
        case "tencent-443", "tencent-8765", "tencent-8443":
            UserDefaults.standard.set(false, forKey: "remote.directAddressCleared")
            UserDefaults.standard.set(target.address, forKey: "remote.directAddress")
            let err = await connectRemote(target.address)
            if let err {
                lastRouteSwitchError = "连接「\(target.name)」失败：\(err)"
                notice = lastRouteSwitchError
                return false
            } else {
                lastRouteSwitchError = nil
                syncActiveRouteState(activeId: routeId, rttMs: remoteRTTMs)
                let msText = remoteRTTMs.map { " · \($0)ms" } ?? ""
                notice = "已切换至「\(target.name)」\(msText)"
                return true
            }
        case "lan-udp":
            var lanAddr = await native.cachedLANAddress()
            if lanAddr == nil, target.address.contains(":") {
                lanAddr = target.address
            }
            if lanAddr == nil {
                lanAddr = await LANDiscovery.discover(roomCode: NativeHost.activeRoomCode, timeoutSeconds: 1.2)
            }
            guard let lanAddr, !lanAddr.isEmpty else {
                lastRouteSwitchError = "同 Wi-Fi 下未检测到电脑端列国纪服务器"
                notice = lastRouteSwitchError
                return false
            }
            await native.setRouteProbeHints(fastestDirect: nil, lanAddress: lanAddr)
            let err = await connectRemote(lanAddr)
            if let err {
                lastRouteSwitchError = "局域网直连失败：\(err)"
                notice = lastRouteSwitchError
                return false
            } else {
                lastRouteSwitchError = nil
                syncActiveRouteState(activeId: "lan-udp", rttMs: remoteRTTMs)
                let msText = remoteRTTMs.map { " · \($0)ms" } ?? ""
                notice = "已切换至局域网毫秒直连\(msText)"
                return true
            }
        default:
            return false
        }
    }

    /// 玩家点击顶栏延迟胶囊或「一键重连」时触发：立即清除离线态、并发竞速选出最快可用线路并秒连！
    func reconnectFastestRoute() {
        remoteOfflineManual = false
        UserDefaults.standard.set(false, forKey: "remote.offlineManual")
        UserDefaults.standard.set(true, forKey: "remote.auto")
        UserDefaults.standard.set(true, forKey: "remote.autoAll")

        guard phase == .playing else {
            prewarmCloudRoutes()
            return
        }
        guard !appInBackground else { return }

        Task { @MainActor [weak self] in
            guard let self else { return }
            if self.computeRoutes.allSatisfy({ $0.rttMs == nil }) {
                await self.probeAllRoutes()
            }
            let ranked = self.computeRoutes
                .filter { $0.rttMs != nil }
                .sorted { a, b in
                    // 同局域网低延迟优先，其余按真实 RTT 从低到高择优直连
                    (a.rttMs ?? Int.max) < (b.rttMs ?? Int.max)
                }
            if let best = ranked.first {
                let curId = await self.native.activeRouteId
                if self.remoteAddress != nil && curId == best.id {
                    let ms = await self.refreshRemoteRTT()
                    if ms != nil {
                        self.syncActiveRouteState(activeId: best.id, rttMs: ms)
                        return
                    }
                }
                await self.switchComputeRoute(best.id)
                if self.remoteAddress != nil { return }
            }
            self.reconnectCloudNow(detail: "正在竞速重连最优专线")
        }
    }

    func connectRemote(_ address: String) async -> String? {
        reconnectTask?.cancel()
        reconnectTask = nil
        reconnecting = false
        remoteOfflineManual = false
        UserDefaults.standard.set(false, forKey: "remote.offlineManual")
        remoteConnectionDetail = "正在连接九州云服"
        do {
            let a = try await native.connect(address)
            let transport = await native.remoteTransport
            let routeId = await native.activeRouteId
            let liveRtt = native.liveRTTMs
            let lastRtt = await native.lastRTTMs
            let pushCapable = await native.serverSupportsPush
            let resumedData = await native.consumeResumedState()

            remoteAddress = a
            remoteTransport = transport
            remoteRTTMs = liveRtt ?? lastRtt
            remotePushActive = pushCapable
            remoteReconnecting = false
            remoteReconnectAttempt = 0
            wasRemoteBeforeBackground = false
            pendingResumePlayAfterReconnect = false
            remoteConnectionDetail = connectionDetailForTransport(transport)
            syncActiveRouteState(activeId: routeId.isEmpty ? NativeHost.routeId(forAddress: address, transport: transport) : routeId, rttMs: remoteRTTMs)
            if let resumedData, let fresh = await Self.decode(GameState.self, from: resumedData) {
                apply(fresh)
            }
            UserDefaults.standard.set(address, forKey: "remote.address")
            if playing { restartPlayForRemoteHandoff() }
            return nil
        } catch {
            remoteConnectionDetail = remoteAddress == nil ? "连接失败，待命重试" : connectionDetailForTransport(remoteTransport)
            return error.localizedDescription
        }
    }
    /// 绑定并连接专属云服务器或固定局域网地址（永久记住，打开游戏优先毫秒直连，跳过海外中转）。
    func connectDirectServer(_ address: String) async -> String? {
        let clean = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return "请输入服务器地址（例如 192.168.1.5:8765 或 云服务器IP:443）" }
        UserDefaults.standard.set(false, forKey: "remote.directAddressCleared")
        UserDefaults.standard.set(clean, forKey: "remote.directAddress")
        UserDefaults.standard.set(true, forKey: "remote.auto")
        UserDefaults.standard.set(true, forKey: "remote.autoAll")
        UserDefaults.standard.set(false, forKey: "remote.offlineManual")
        remoteOfflineManual = false
        return await connectRemote(clean)
    }
    func clearDirectServer() {
        UserDefaults.standard.set(true, forKey: "remote.directAddressCleared")
        UserDefaults.standard.removeObject(forKey: "remote.directAddress")
    }
    func disconnectRemote() async {
        reconnectTask?.cancel()
        reconnectTask = nil
        reconnecting = false
        remoteReconnecting = false
        remoteReconnectAttempt = 0
        remoteOfflineManual = true
        pendingResumePlayAfterReconnect = false
        await native.disconnect()
        remoteAddress = nil
        remoteTransport = ""
        remoteRTTMs = nil
        remoteFrameKB = nil
        remotePushActive = false
        wasRemoteBeforeBackground = false
        remoteConnectionDetail = "已手动切至离线"
        syncActiveRouteState(activeId: nil)
        UserDefaults.standard.set(false, forKey: "remote.auto")
        UserDefaults.standard.set(true, forKey: "remote.offlineManual")
        if playing { restartPlayForRemoteHandoff() }
    }
    /// v14.0.0 零时间回退弹性重连：绝不静默切回本机旧档导致日期倒跳，保持当前显示日并多端口竞速续连！
    func reconnectCloudNow() {
        reconnectCloudNow(detail: "正在立即重连九州云服")
    }
    private func reconnectCloudNow(detail: String) {
        remoteOfflineManual = false
        UserDefaults.standard.set(false, forKey: "remote.offlineManual")
        UserDefaults.standard.set(true, forKey: "remote.auto")
        UserDefaults.standard.set(true, forKey: "remote.autoAll")
        guard phase == .playing, !appInBackground else { return }
        let shouldResume = playing || pendingResumePlayAfterReconnect
        if remoteAddress != nil {
            Task { @MainActor [weak self] in
                guard let self else { return }
                let ms = await self.refreshRemoteRTT()
                if ms == nil && self.remoteAddress != nil && !self.appInBackground && !self.remoteOfflineManual {
                    self.remoteConnectionDetail = detail
                    await self.native.dropRemoteForReconnect()
                    self.remoteAddress = nil
                    self.remoteTransport = ""
                    self.remoteRTTMs = nil
                    self.remoteFrameKB = nil
                    self.remotePushActive = false
                    self.syncActiveRouteState(activeId: nil)
                    self.startResilientCloudReconnect(detail: detail, resumePlay: shouldResume)
                }
            }
            return
        }
        startResilientCloudReconnect(detail: detail, resumePlay: shouldResume)
    }
    private func startResilientCloudReconnect(detail: String, resumePlay: Bool) {
        if resumePlay { pendingResumePlayAfterReconnect = true }
        if playing {
            loopToken = nil
            loop?.cancel()
            loop = nil
            playing = false
            controller.highSpeed = false
        }
        reconnectTask?.cancel()
        reconnecting = true
        remoteReconnecting = true
        remoteReconnectAttempt = 1
        remoteConnectionDetail = detail
        reconnectTask = Task { @MainActor [weak self] in
            defer {
                if let self {
                    self.reconnecting = false
                    self.remoteReconnecting = false
                }
            }
            // 指数退避（0s → 0.6s → 1.2s → 2.0s → 3.2s → 4.5s → 6.0s → 8.0s），期间网络恢复事件可瞬时唤醒重试
            let delaysNs: [UInt64] = [
                0, 600_000_000, 1_200_000_000, 2_000_000_000,
                3_200_000_000, 4_500_000_000, 6_000_000_000, 8_000_000_000
            ]
            let total = delaysNs.count
            for (idx, waitNs) in delaysNs.enumerated() {
                guard let self, !Task.isCancelled, self.phase == .playing, !self.appInBackground, !self.remoteOfflineManual else { return }
                if waitNs > 0 { try? await Task.sleep(nanoseconds: waitNs) }
                guard !Task.isCancelled, self.phase == .playing, !self.appInBackground, !self.remoteOfflineManual else { return }
                if self.remoteAddress != nil { return }
                self.remoteReconnectAttempt = idx + 1
                self.remoteConnectionDetail = "\(detail)（第 \(idx + 1)/\(total) 次）"
                if await self.findComputerNow() {
                    return
                }
            }
            guard let self, !Task.isCancelled, self.remoteAddress == nil else { return }
            self.remoteReconnectAttempt = 0
            self.remoteConnectionDetail = "云服暂失联 · 已锁定当前进度"
            let lockedDay = self.state?.day ?? 0
            self.notice = "暂未连上九州云服（已保留第 \(lockedDay) 日进度不回退），网络恢复将自动续连，也可点顶栏切回本机"
        }
    }
    /// 仅由玩家主动触发的离线本地模式切换：取消自动重连，若当前仍在线先无损拉回云端最新进度，再回落本机引擎并按需恢复推演。
    func switchToOfflineLocal() {
        let wasConnected = (remoteAddress != nil)
        let shouldResume = playing || pendingResumePlayAfterReconnect
        let prevDisplayedDay = state?.day ?? 0
        if playing { loopToken = nil; loop?.cancel(); loop = nil; playing = false }
        reconnectTask?.cancel()
        reconnectTask = nil
        reconnecting = false
        remoteReconnecting = false
        remoteReconnectAttempt = 0
        remoteOfflineManual = true
        UserDefaults.standard.set(true, forKey: "remote.offlineManual")
        UserDefaults.standard.set(false, forKey: "remote.auto")
        UserDefaults.standard.set(false, forKey: "remote.autoAll")
        remoteAddress = nil
        remoteTransport = ""
        remoteRTTMs = nil
        remoteFrameKB = nil
        remotePushActive = false
        wasRemoteBeforeBackground = false
        remoteConnectionDetail = "已手动切至本机"
        pendingResumePlayAfterReconnect = false
        syncActiveRouteState(activeId: nil)
        Task { @MainActor [weak self] in
            guard let self else { return }
            if wasConnected {
                await self.native.disconnect()
            } else {
                await self.native.fallbackLocal()
            }
            if let data = await self.native.state(), let next = await Self.decode(GameState.self, from: data) {
                self.state = nil
                self.controller.snapArmies = true
                self.apply(next)
                if !wasConnected && prevDisplayedDay > next.day + 2 {
                    self.notice = "已手动切至本机第 \(next.day) 日；恢复网络后重连云服可续推云端第 \(prevDisplayedDay) 日进度"
                } else {
                    self.notice = "已切至本机 0ms 演算，随时可点顶栏重连云服"
                }
            } else {
                self.notice = "已切至本机 0ms 演算，随时可点顶栏重连云服"
            }
            if shouldResume && !self.playing && self.phase == .playing {
                self.play()
            }
        }
    }
    func handleNetworkPathRecovered(interfaceSig: String) {
        guard phase == .playing, !appInBackground, !remoteOfflineManual else { return }
        if remoteReconnecting || (remoteAddress == nil && autoRemote) {
            reconnectCloudNow(detail: "网络已恢复，自动重连中")
        } else if remoteAddress != nil {
            // Wi-Fi ↔ 5G 切换瞬间立即轻探活，若旧 TCP 已半开僵死则 0ms 触发零回退重连。
            Task { @MainActor [weak self] in
                guard let self, self.remoteAddress != nil, !self.appInBackground, !self.remoteOfflineManual else { return }
                let ms = await self.native.measureRTT()
                if ms == nil && self.remoteAddress != nil && !self.appInBackground && !self.remoteOfflineManual {
                    self.remoteConnectionDetail = "网络切换重连中"
                    await self.native.dropRemoteForReconnect()
                    self.remoteLost(resumePlay: self.playing)
                } else if let ms {
                    self.remoteRTTMs = ms
                    let curId = await self.native.activeRouteId
                    self.syncActiveRouteState(activeId: curId, rttMs: ms)
                }
            }
        }
    }
    func refreshRemoteRTT() async -> Int? {
        let ms = await native.measureRTT()
        remoteRTTMs = ms
        if let ms {
            let curId = await native.activeRouteId
            syncActiveRouteState(activeId: curId, rttMs: ms)
        }
        return ms
    }
    func streamParams() -> (days: Int, intervalMs: Int) {
        let farRelay = remoteAddress.map { $0.contains("云端") || $0.contains("配对码") } ?? false
        let base: (days: Int, intervalMs: Int)
        if farRelay {
            let wanted = [1: 2, 2: 4, 4: 8, 8: 14, 16: 22, 32: 32, 64: 48][speed] ?? 2
            let intervalMs = [1: 110, 2: 115, 4: 120, 8: 130, 16: 145, 32: 160, 64: 175][speed] ?? 110
            base = (wanted, intervalMs)
        } else {
            // v18.0.0 清晰可读 + 丝滑渐进速度档（1×=6.25日/秒 清晰观摩每场会战，64×=888日/秒 极速看海）：
            switch speed {
            case 1: base = (1, 160)
            case 2: base = (1, 85)
            case 4: base = (2, 70)
            case 8: base = (4, 56)
            case 16: base = (8, 46)
            case 32: base = (16, 40)
            default: base = (32, 36)
            }
        }
        if let rtt = remoteRTTMs, rtt > 220 {
            let factor = rtt > 700 ? 1.75 : (rtt > 450 ? 1.45 : 1.22)
            let adapted = min(850, Int((Double(base.intervalMs) * factor).rounded()))
            return (base.days, adapted)
        }
        return base
    }
    func syncRemoteStream(resetEpoch: Bool = true) async {
        guard remoteAddress != nil else { return }
        streamConfigGen &+= 1
        let myGen = streamConfigGen
        let isPlayingNow = playing && phase == .playing && !replayActive
        let p = streamParams()
        guard myGen == streamConfigGen else { return }
        await native.configureRemoteStream(playing: isPlayingNow, days: p.days, intervalMs: p.intervalMs, resetEpoch: resetEpoch)
    }
    /// 即将失活（锁屏/切换器/下拉控制中心）：先记录在线与推演态，防 iOS 直接挂起漏掉 `.background` 通知。
    func handleAppWillResignActive() async {
        guard phase == .playing else { return }
        resignedActive = true
        if !appInBackground {
            if playing || pendingResumePlayAfterReconnect {
                wasPlayingBeforeBackground = true
            }
            if !remoteOfflineManual && (remoteAddress != nil || reconnecting || remoteReconnecting) {
                wasRemoteBeforeBackground = true
            }
        }
    }
    /// 退入后台（幂等）：仅发送 ~30 字节轻量 park 通知云端热备（30ms 完成），并暂停自动重连任务，返回前台即刻秒连。
    func handleAppBackground() async {
        if appInBackground { return }
        appInBackground = true
        resignedActive = true
        wasPlayingBeforeBackground = wasPlayingBeforeBackground || playing || pendingResumePlayAfterReconnect
        let nativeActive = await native.isRemoteActiveOrParked
        wasRemoteBeforeBackground = !remoteOfflineManual && (wasRemoteBeforeBackground || remoteAddress != nil || reconnecting || remoteReconnecting || nativeActive)
        reconnectTask?.cancel()
        reconnectTask = nil
        reconnecting = false
        if playing { pause(saving: false) }
        if wasRemoteBeforeBackground {
            _ = await native.parkForBackground()
            remotePushActive = false
            remoteReconnecting = false
            remoteConnectionDetail = "后台热挂起，返回即续连"
        } else if state != nil {
            save()
        }
    }
    /// 回到前台（幂等）：只要处于战局且未手动切离线，且已启用云服或曾在线，一律立刻 1.2s 极速探活并在僵尸断链时秒切 `resumeWorld` 重连！
    func handleAppForeground() async {
        let now = CACurrentMediaTime()
        if foregroundRecovering { return }
        let cameFromBackground = appInBackground
        let hadResigned = resignedActive
        if !cameFromBackground && !hadResigned && (now - lastForegroundHandledAt) < 1.2 {
            return
        }
        guard phase == .playing, state != nil else {
            appInBackground = false
            resignedActive = false
            return
        }
        foregroundRecovering = true
        lastForegroundHandledAt = now
        defer {
            foregroundRecovering = false
            lastForegroundHandledAt = CACurrentMediaTime()
        }

        let shouldResumePlay = wasPlayingBeforeBackground
        let nativeActive = await native.isRemoteActiveOrParked
        // v10.1.0 仅当退入后台前确实连接了云服（或底层远程通道仍挂起）时才触发续连；纯本机游玩切后台回来绝不弹红条重连！
        let shouldReconnect = phase == .playing && !remoteOfflineManual && (
            wasRemoteBeforeBackground || remoteAddress != nil || nativeActive
        )
        appInBackground = false
        resignedActive = false
        wasPlayingBeforeBackground = false

        if shouldReconnect {
            let showReconnectBanner = cameFromBackground || remoteAddress == nil
            if showReconnectBanner {
                remoteReconnecting = true
                remoteReconnectAttempt = 1
                remoteConnectionDetail = "返回前台秒速续连"
                notice = "正在无缝续连云服…"
            }
            let res = await native.resumeFromForeground()
            if res.connected, let label = res.label {
                let pushCapable = await native.serverSupportsPush
                let activeId = await native.activeRouteId
                remoteAddress = label
                remoteTransport = res.transport
                remoteRTTMs = res.rttMs
                remotePushActive = pushCapable
                remoteReconnecting = false
                reconnecting = false
                remoteReconnectAttempt = 0
                wasRemoteBeforeBackground = false
                pendingResumePlayAfterReconnect = false
                remoteConnectionDetail = connectionDetailForTransport(res.transport)
                syncActiveRouteState(activeId: activeId.isEmpty ? NativeHost.routeId(forAddress: label, transport: res.transport) : activeId, rttMs: res.rttMs)
                if let data = res.state, let fresh = await Self.decode(GameState.self, from: data) {
                    apply(fresh)
                }
                if showReconnectBanner {
                    let msText = res.rttMs.map { " \($0)ms" } ?? ""
                    notice = "已无缝续连云服（\(res.transport.isEmpty ? "在线" : res.transport)\(msText)）"
                }
                if shouldResumePlay && !playing { play() }
                return
            }
            // 首次探活未命中（如解锁瞬间蜂窝/Wi-Fi 仍在唤醒）：直接转入持久化抖动退避重连，绝不自动切本地！
            remoteReconnecting = false
            remoteLost(resumePlay: shouldResumePlay || playing)
            return
        }

        if autoRemote && !remoteOfflineManual && remoteAddress == nil {
            Task { [weak self] in _ = await self?.findComputerNow() }
        }
        if shouldResumePlay && !playing { play() }
    }
    /// 云端/本机算力切换时若正在推演，先吊销旧循环与在途本地 `ahead` 任务再以新令牌重启 `play()`，
    /// 彻底杜绝本地 `ahead` 回包与云端 `MUX_PUSH` 竞态乱序导致军队拉回。
    func restartPlayForRemoteHandoff() {
        guard playing else { return }
        _ = advanceOwnership.begin(world: worldEpoch)
        loopToken = nil
        loop?.cancel()
        loop = nil
        playing = false
        lastApplied = nil
        play()
    }
    func remoteLost(resumePlay: Bool? = nil) {
        let wasPlaying = resumePlay ?? (playing || pendingResumePlayAfterReconnect)
        if playing {
            loopToken = nil
            loop?.cancel()
            loop = nil
            playing = false
            controller.highSpeed = false
        }
        remoteAddress = nil
        remoteTransport = ""
        remoteRTTMs = nil
        remoteFrameKB = nil
        remotePushActive = false
        syncActiveRouteState(activeId: nil)

        if appInBackground {
            wasPlayingBeforeBackground = wasPlayingBeforeBackground || wasPlaying
            wasRemoteBeforeBackground = !remoteOfflineManual
            remoteConnectionDetail = "后台热挂起，返回即续连"
            return
        }

        if remoteOfflineManual || phase != .playing {
            reconnectTask?.cancel()
            reconnectTask = nil
            reconnecting = false
            remoteReconnecting = false
            remoteReconnectAttempt = 0
            pendingResumePlayAfterReconnect = false
            remoteConnectionDetail = "本机 Apple Silicon 0ms"
            return
        }

        pendingResumePlayAfterReconnect = wasPlaying
        startResilientCloudReconnect(detail: "云服链路波动，正在自动重连", resumePlay: wasPlaying)
    }
    func findComputerNow() async -> Bool {
        guard !ShotTour.on else { return false }
        guard remoteAddress == nil, !cloudConnectInFlight else { return remoteAddress != nil }
        cloudConnectInFlight = true
        defer { cloudConnectInFlight = false }
        remoteOfflineManual = false
        UserDefaults.standard.set(false, forKey: "remote.offlineManual")
        remoteConnectionDetail = "正在并发竞速连接九州云服 v20"
        guard let found = await native.connectAuto() else {
            if !reconnecting {
                remoteConnectionDetail = "云服待命 · 可随时重连"
            }
            return false
        }
        let pushCapable = await native.serverSupportsPush
        let routeId = await native.activeRouteId
        let resumedData = await native.consumeResumedState()
        let shouldResume = playing || pendingResumePlayAfterReconnect
        reconnectTask?.cancel()
        reconnectTask = nil
        reconnecting = false
        pendingResumePlayAfterReconnect = false
        remoteAddress = found.label
        remoteTransport = found.transport
        remoteRTTMs = found.rttMs
        remotePushActive = pushCapable
        remoteReconnecting = false
        remoteReconnectAttempt = 0
        remoteConnectionDetail = connectionDetailForTransport(found.transport)
        syncActiveRouteState(activeId: routeId.isEmpty ? NativeHost.routeId(forAddress: found.label, transport: found.transport) : routeId, rttMs: found.rttMs)
        if let resumedData, let fresh = await Self.decode(GameState.self, from: resumedData) {
            let curDay = state?.day ?? 0
            if curDay == 0 || fresh.day >= curDay - 60 {
                apply(fresh)
            }
        }
        let msText = found.rttMs.map { " · \($0)ms" } ?? ""
        notice = "已接入九州云服 v20（\(found.transport)\(msText)）"
        if playing {
            restartPlayForRemoteHandoff()
        } else if shouldResume && phase == .playing && !appInBackground && pendingHistoricalModal == nil {
            play()
        }
        return true
    }
    /// v10.0.0：仅当玩家主动开启云端托管（`autoRemote == true`）时发起单次并发竞速连接，
    /// 彻底根除旧版同时启动 `autoConnect()` 与 `findComputerNow()` 引发的双连接竞态！
    func ensureCloudConnectedNow() {
        // CI 离线实机巡览（ShotTour.on）严格保持本机封闭环境，避免连入线上正式云服干扰本地冻结校验。
        guard !ShotTour.on, autoRemote, !remoteOfflineManual, !appInBackground, !reconnecting, !cloudConnectInFlight, remoteAddress == nil else { return }
        Task { @MainActor [weak self] in
            guard let self, !ShotTour.on, self.phase == .playing, self.autoRemote, !self.remoteOfflineManual, self.remoteAddress == nil else { return }
            _ = await self.findComputerNow()
        }
    }

    func autoConnect() {
        ensureCloudConnectedNow()
    }
}
