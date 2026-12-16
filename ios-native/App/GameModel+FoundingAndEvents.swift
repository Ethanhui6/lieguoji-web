import SwiftUI
import Foundation
import LieguojiCore

extension GameModel {
    /// 建世界进度（people、armies、map）→ 开创画面的阶段说明（统一写入 `LaunchStore`）。
    func noteFoundingStage(_ stage: String) {
        guard let index = ["people": 0, "armies": 1, "map": 2][stage] else { return }
        launchStore.foundingStage = index
    }
    /// v38.9.2 / v38.9.3：6 阶段真实细粒度建世进度 → 同步更新提示文案、阶段序号与持久化诊断面包屑。
    func noteCreationProgress(_ progress: CreationProgress, epoch: Int) {
        guard epoch == worldEpoch else { return }
        launchStore.stageIndex = progress.stageIndex
        launchStore.stageTotal = progress.stageTotal
        launchStore.stageCode = progress.code
        launchStore.note = progress.note
        let mapped: Int
        switch progress.stageIndex {
        case 0, 1, 2: mapped = 0
        case 3, 4: mapped = 1
        default: mapped = 2
        }
        launchStore.foundingStage = mapped
        CrashBreadcrumb.mark("gen.\(progress.code)")
    }
    /// 建好的世界：本机 Swift 建成，或（Swift 失败时）网页引擎建成后交接。
    enum Founded { case native(NativeHost.Made), web(String) }
    /// 先用 Swift 建世界；仅 20K 标准架空模式且未取消时才允许回退网页引擎，60K/120K 高精网格禁止回退 WKWebView 防止爆内存。
    func found(
        _ options: NativeCreation.Options,
        webOptions: String,
        epoch: Int,
        tier: MapResolutionTier? = nil,
        cancelFlag: CancellationFlag? = nil
    ) async throws -> Founded {
        let activeTier = tier ?? NativeHost.selectedResolutionTier
        let started = Date()
        do {
            let made = try await native.create(
                options,
                world: epoch,
                tier: activeTier,
                cancelFlag: cancelFlag,
                progress: { stage in
                    Task { @MainActor [weak self] in
                        guard let self, self.worldEpoch == epoch else { return }
                        self.noteFoundingStage(stage)
                    }
                },
                stageProgress: { p in
                    Task { @MainActor [weak self] in
                        self?.noteCreationProgress(p, epoch: epoch)
                    }
                }
            )
            noteFounding("swift", Date().timeIntervalSince(started), cityCount: made.cityCount, error: nil)
            return .native(made)
        } catch {
            if error is CancellationError || cancelFlag?.isCancelled == true { throw CancellationError() }
            guard epoch == worldEpoch else { throw error }
            if options.historicalScenario != nil || activeTier != .standard20K { throw error }
            let reason = error.localizedDescription
            let webHost = ensureLegacyEngine()
            await Task.yield()
            let text = try await webHost.call("generate(options)", ["options": webOptions], timeout: Self.foundingLimit)
            noteFounding("web", Date().timeIntervalSince(started), cityCount: nil, error: reason)
            return .web(text)
        }
    }
    /// 建世界耗时（CI 巡游写到 Documents/founding-time.json，含同一世界用网页引擎建的对照耗时）。
    func noteFounding(_ path: String, _ seconds: Double, cityCount: Int?, error: String?) {
        lastFounding = (path, seconds)
        guard ShotTour.on, !ShotTour.capturingScenario else { return }
        let docDir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory
        let url = docDir.appendingPathComponent("founding-time.json")
        var o = (try? JSONSerialization.jsonObject(with: Data(contentsOf: url))) as? [String: Any] ?? [:]
        o[path] = ["seconds": (seconds * 1000).rounded() / 1000, "cityCount": cityCount.map { $0 as Any } ?? NSNull(), "error": error.map { $0 as Any } ?? NSNull()]
        if let data = try? JSONSerialization.data(withJSONObject: o, options: [.sortedKeys, .prettyPrinted]) { try? data.write(to: url) }
    }
    /// NewWorld / 自绘地图 / 历史剧本选项 → NativeCreation.Options（与给网页引擎的 JSON 同义）。
    static func nativeOptions(seed: String, template: String, nations: Int, provinces: Int, relations: String, naming: String, cultures: Set<String>, climate: ClimateSettings, historicalScenario: HistoricalScenario? = nil) -> NativeCreation.Options {
        var o = NativeCreation.Options(seed: seed, template: template, count: nations, cityCount: provinces, relations: relations == "war" ? "war" : "peace",
                                       naming: naming == "culture-generated" ? "culture-generated" : "historical-names", cultures: Names.cultureIds.filter { cultures.contains($0) })
        o.precipitation = Double(climate.rain); o.temperatureOffset = Double(climate.temperature)
        o.north = Double(climate.north) / 100; o.south = Double(min(climate.south, climate.north - 10)) / 100
        o.organicBorders = true
        o.realisticGeography = true
        o.historicalScenario = historicalScenario
        o.historicalRoute = historicalScenario?.historicalRoute ?? "historical"
        o.eventControl = historicalScenario?.eventControl ?? (historicalScenario != nil ? "historical" : nil)
        o.provinceGranularity = historicalScenario?.provinceGranularity.flatMap(AuthoredProvinceTopology.ProvinceGranularity.init(rawValue:)) ?? NativeHost.selectedProvinceGranularity
        return o
    }

    /// v16.0.0 / v38.5.4 局内实时切换历史事件掌控模式（亲手抉择 ↔ 史实自动不暂停 ↔ 自由演义）
    func setEventControl(_ mode: String) async {
        let clean = (mode == "historical" || mode == "random") ? mode : "decide"
        activeEventControl = clean
        let res = await native.setEventControl(clean)
        if clean != "decide" {
            if pendingHistoricalModal != nil {
                pendingHistoricalModal = nil
                eventModalMinimized = false
                controller.modalOpen = false
                if wasPlayingBeforeModal && !playing {
                    wasPlayingBeforeModal = false
                    play()
                }
            }
            if let data = res.state, let next = await Self.decode(GameState.self, from: data) {
                apply(next)
            }
        }
        if !res.reason.isEmpty { notice = res.reason }
    }

    /// v16.0.0 局内实时切换历史推演路线（史实锁盟 ↔ 架空自由）
    func setHistoricalRoute(_ route: String) async {
        let clean = (route == "sandbox") ? "sandbox" : "historical"
        activeHistoricalRoute = clean
        let res = await native.setHistoricalRoute(clean)
        if !res.reason.isEmpty { notice = res.reason }
    }

    /// v17.4.0 局内实时切换「史实自由度」三档（严格史实 / 动态推演 / 彻底沙盒）
    func setHistoricalFreedom(_ mode: String) async {
        let clean: String
        switch mode {
        case "strict", "sandbox": clean = mode
        default: clean = "dynamic"
        }
        let epoch = worldEpoch, world = worldID
        let res = await native.setHistoricalFreedom(clean)
        guard epoch == worldEpoch, world == worldID else { return }
        if res.ok {
            activeHistoricalFreedom = clean
            activeHistoricalRoute = (clean == "sandbox") ? "sandbox" : "historical"
        }
        if let data = res.state, let next = await Self.decode(GameState.self, from: data) {
            guard epoch == worldEpoch, world == worldID else { return }
            apply(next)
        }
        if !res.reason.isEmpty { notice = res.reason }
        forcePublishForAction()
    }

    /// v17.6.0 切换州郡治边民族政策（怀柔自治 / 文化融合 / 移民实边）。
    func setEthnicPolicy(province: Int, policy: String) async -> String? {
        let epoch = worldEpoch
        let res = await native.setEthnicPolicy(province: province, policy: policy)
        guard epoch == worldEpoch else { return "已切换对局。" }
        if let data = res.state, let next = await Self.decode(GameState.self, from: data) {
            guard epoch == worldEpoch else { return "已切换对局。" }
            apply(next)
        }
        forcePublishForAction()
        return res.ok ? nil : (res.reason.isEmpty ? "调整治边政策失败。" : res.reason)
    }

    /// v17.6.0 切换国家六大战略学说（大陆霸权 / 海权封锁 / 纵深游击 / 闪击机动 / 商业殖民 / 外交均势）。
    func setGrandStrategy(nation: Int, strategy: String) async -> (ok: Bool, reason: String) {
        let res = await native.setGrandStrategy(nation: nation, strategy: strategy)
        if let data = res.state, let next = await Self.decode(GameState.self, from: data) {
            apply(next)
        }
        forcePublishForAction()
        return (res.ok, res.reason)
    }

    /// v17.6.0 宗主附庸深度交互（征召仆从军 / 调整贡率 / 和平兼并）。
    func levyVassalArmy(overlord: Int, vassal: Int) async -> (ok: Bool, reason: String) {
        let res = await native.levyVassalArmy(overlord: overlord, vassal: vassal)
        if let data = res.state, let next = await Self.decode(GameState.self, from: data) { apply(next) }
        forcePublishForAction()
        return (res.ok, res.reason)
    }

    func setVassalTribute(overlord: Int, vassal: Int, rate: Double) async -> (ok: Bool, reason: String) {
        let res = await native.setVassalTribute(overlord: overlord, vassal: vassal, rate: rate)
        if let data = res.state, let next = await Self.decode(GameState.self, from: data) { apply(next) }
        forcePublishForAction()
        return (res.ok, res.reason)
    }

    func annexVassal(overlord: Int, vassal: Int) async -> (ok: Bool, reason: String) {
        let res = await native.annexVassal(overlord: overlord, vassal: vassal)
        if let data = res.state, let next = await Self.decode(GameState.self, from: data) { apply(next) }
        forcePublishForAction()
        return (res.ok, res.reason)
    }

    /// v18.1.0/v26.0.0 读取并缓存指定国家的活跃国家精神与十二维综合属性修正快照（首帧零二次高度跳变）。
    func nationalSpirits(_ nation: Int) async -> NationalSpirits.NationSpiritsSnapshot? {
        guard let requestedDay = state?.day, state?.nations.indices.contains(nation) == true else { return nil }
        let owner = nationReportOwner(nation)
        let fetched = await query(NationalSpirits.NationSpiritsSnapshot.self) { await native.nationalSpirits(nation) }
        guard !Task.isCancelled, state?.nations.indices.contains(nation) == true,
              owner == nationReportOwner(nation) else { return nil }
        if let fetched, state?.day == requestedDay {
            if nationalSpiritsCache.count > 24 { nationalSpiritsCache.removeAll(keepingCapacity: true) }
            nationalSpiritsCache[owner.cacheKey] = (day: requestedDay, snap: fetched)
        }
        return fetched
    }

    /// v17.4.0 读取当前剧本全部重大历史事件的形势条件进度快照（供史记·风云推演台展示）。
    func historicalEventStatuses() async -> (freedom: String, items: [HistoricalEvents.EventStatusSnapshot]) {
        struct TrackerPayload: Decodable {
            let freedom: String
            let items: [HistoricalEvents.EventStatusSnapshot]
        }
        let epoch = worldEpoch, world = worldID
        guard let raw = await native.historicalEventStatuses(),
              let decoded = try? JSONDecoder().decode(TrackerPayload.self, from: raw) else {
            return (activeHistoricalFreedom, [])
        }
        guard !Task.isCancelled, epoch == worldEpoch, world == worldID else { return (activeHistoricalFreedom, []) }
        if activeHistoricalFreedom != decoded.freedom {
            activeHistoricalFreedom = decoded.freedom
        }
        return (decoded.freedom, decoded.items)
    }

    /// A previously acknowledged report is a document, not a pending choice.
    func readExpressEvent(_ report: HistoricalEvents.PendingModal) {
        guard pendingHistoricalModal == nil, expressEventToast?.id == report.id else { return }
        expressEventToast = nil
        eventModalMinimized = false
        wasPlayingBeforeModal = false
        pendingHistoricalModal = report
        eventReader.beginReading()
        controller.modalOpen = true
    }

    func resolveHistoricalEvent(choiceIndex: Int) async {
        guard let modal = pendingHistoricalModal else { return }
        deferredEventPresentTask?.cancel()
        deferredEventPresentTask = nil
        if eventReader.isReading {
            pendingHistoricalModal = nil
            eventModalMinimized = false
            controller.modalOpen = false
            return
        }
        guard let ticket = eventReader.beginSubmission() else { return }
        let shouldResume = wasPlayingBeforeModal
        var res = await native.resolveHistoricalEvent(eventId: modal.id, choiceIndex: choiceIndex)
        if !res.ok && eventReader.accepts(ticket) {
            try? await Task.sleep(nanoseconds: 260_000_000)
            guard eventReader.accepts(ticket) else { return }
            res = await native.resolveHistoricalEvent(eventId: modal.id, choiceIndex: choiceIndex)
        }
        guard eventReader.accepts(ticket) else { return }
        guard res.ok else {
            eventReader.allowRetry()
            eventRetryGeneration &+= 1
            notice = res.reason.isEmpty ? "暂未收到结果，请重试" : res.reason
            return
        }
        let next: GameState?
        if let data = res.state { next = await Self.decode(GameState.self, from: data) }
        else { next = nil }
        guard eventReader.accepts(ticket) else { return }
        lastEventResolvedAt = CACurrentMediaTime()
        recentlyResolvedEventIds[modal.id] = Date()
        if recentlyResolvedEventIds.count > 32 {
            let cutoff = Date().addingTimeInterval(-30)
            recentlyResolvedEventIds = recentlyResolvedEventIds.filter { $0.value > cutoff }
        }
        wasPlayingBeforeModal = false
        pendingHistoricalModal = nil
        eventModalMinimized = false
        controller.modalOpen = false
        if let next { apply(next) }
        if !res.reason.isEmpty && !res.reason.contains("过期") && !res.reason.contains("超时") {
            notice = res.reason
        }
        if pendingHistoricalModal != nil && shouldResume { wasPlayingBeforeModal = true }
        controller.wakeForPlay(clearModal: pendingHistoricalModal == nil)
        forcePublishForAction()
        if shouldResume && !playing && phase == .playing && pendingHistoricalModal == nil { play() }
    }

    /// 暂隐历史事件弹窗并立即解冻地图镜头，可选飞往事发战区供玩家亲自勘察形势后再返回抉择。
    func minimizeHistoricalEventModal(focusProvince: Int? = nil) {
        guard pendingHistoricalModal != nil else { return }
        deferredEventPresentTask?.cancel()
        deferredEventPresentTask = nil
        eventModalMinimized = true
        controller.modalOpen = false
        if let p = focusProvince, p >= 0 {
            controller.fly(to: p)
        }
    }

    /// 从顶部续阅条重新展开已暂隐的历史事件弹窗。
    func restoreHistoricalEventModal() {
        guard pendingHistoricalModal != nil else { return }
        deferredEventPresentTask?.cancel()
        deferredEventPresentTask = nil
        eventModalMinimized = false
        controller.modalOpen = true
    }

    func dismissExpressEventToast() {
        expressEventTask?.cancel()
        expressEventTask = nil
        expressEventToast = nil
    }

    /// v8.0.0 为指定国家切换军事学说（闪电战 / 大纵深 / 持久游击 / 航母特混 / 狼群等）。
    func setMilitaryDoctrine(nation: Int, doctrineId: String) async -> String? {
        let epoch = worldEpoch
        let res = await native.setDoctrine(nation: nation, doctrineId: doctrineId)
        guard epoch == worldEpoch else { return "已切换对局。" }
        if let data = res.state, let next = await Self.decode(GameState.self, from: data) {
            guard epoch == worldEpoch else { return "已切换对局。" }
            apply(next)
        }
        forcePublishForAction()
        return res.ok ? nil : res.reason
    }
}


/// Only a new event or explicit close may invalidate the open report or a pending response.
struct EventReadingState {
    private(set) var isReading = false
    private var activeID: String?
    private var ticket: UUID?
    mutating func replace(with id: String?) {
        activeID = id
        ticket = nil
        isReading = false
    }
    mutating func beginReading() { isReading = activeID != nil }
    mutating func beginSubmission() -> UUID? {
        guard activeID != nil, !isReading, ticket == nil else { return nil }
        let id = UUID()
        ticket = id
        return id
    }
    func accepts(_ id: UUID) -> Bool { ticket == id }
    mutating func allowRetry() { ticket = nil }
}
