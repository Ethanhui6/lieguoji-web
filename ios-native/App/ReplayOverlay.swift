import SwiftUI
import LieguojiCore

// MARK: - 山河回放数据模型

struct ReplayTimelineData: Decodable {
    struct NationStub: Decodable {
        let name: String
        let color: String
    }
    struct NationUpdate: Decodable {
        let i: Int
        let name: String
        let color: String
    }
    struct PowerSlice: Decodable, Identifiable {
        let i: Int
        let p: Int
        var id: Int { i }
    }
    struct Frame: Decodable, Identifiable {
        let day: Int
        let year: Int
        let dateText: String
        let rle: [Int]
        let headline: String
        let kind: String
        let major: Bool
        let province: Int
        let aliveCount: Int
        let topNation: Int
        let topName: String
        let topProvinces: Int
        var topPowers: [PowerSlice]? = nil
        var updates: [NationUpdate]? = nil
        var id: Int { day }
    }
    let provinceCount: Int
    let nations: [NationStub]
    let frames: [Frame]
}

/// 可恢复推演的历史存档节点（每逢重要年份自动留存，支持在山河回放中一键回到该节点继续推演）。
struct WorldCheckpoint: Codable, Identifiable, Equatable {
    let day: Int
    let dateText: String
    let aliveCount: Int
    let fileName: String
    let savedAt: Date
    var branch: UUID? = nil
    var bytes: Int64? = nil
    var legacy: Bool? = nil
    var id: Int { day }

    static func list(in directory: URL, branch: UUID?) -> [WorldCheckpoint] {
        guard let raw = try? WorldSaveStore.data(directory.appendingPathComponent("index.json")),
              let rows = try? JSONDecoder().decode([WorldCheckpoint].self, from: raw) else { return [] }
        var days = Set<Int>()
        return rows.compactMap { row -> WorldCheckpoint? in
            guard (0...100_000_000).contains(row.day), WorldSaveStore.checkpointName(row.fileName),
                  row.branch == branch, days.insert(row.day).inserted else { return nil }
            let url = directory.appendingPathComponent(row.fileName)
            guard let file = StorageInventory.inspect(url, path: row.fileName) else { return nil }
            var checked = row
            checked.bytes = file.allocated
            checked.legacy = branch == nil
            return checked
        }.sorted { $0.day < $1.day }
    }
}

/// Captured before dismissing the source sheet. The request ID also separates
/// two attempts in one world when a slow callback outlives a cancelled query.
@MainActor struct ReplayReturnPoint {
    let id = UUID()
    let world: UUID
    let epoch: Int
    let day: Int?
    let resume: Bool
    let camera: MapCamera?
    let interactive: Bool
    let tween: Double
    let province: Int?
    let armyID: String?
    let fleetID: String?
    let groupIDs: [String]
    let mode: MapMode
    let viewKey: String
    let fills: [RGB]?
    let labels: [GroupLabel]?
    let relations: [Int: UInt32]
    let relationsNation: Int?
    let spotlight: String?

    init(_ model: GameModel, day: Int?, resume: Bool) {
        let c = model.controller
        world = model.worldID
        epoch = model.worldEpoch
        self.day = day
        self.resume = resume
        // A retry can precede the display link that consumes the last return request.
        if let pending = c.replayCameraReturn, pending.world == model.worldID, pending.camera.isValid {
            camera = pending.camera
        } else {
            camera = c.renderer?()?.camera
        }
        interactive = c.interactive
        tween = c.tween
        province = c.selectedProvince
        armyID = c.selectedArmy == nil ? nil : (c.selectedArmyId ?? model.army(c.selectedArmy)?.id)
        fleetID = c.selectedFleet == nil ? nil : (c.selectedFleetId ?? model.fleet(c.selectedFleet)?.id)
        groupIDs = c.groupArmyIds
        mode = c.mode
        viewKey = c.viewKey
        fills = c.viewFills
        labels = c.viewLabels
        relations = c.relations
        relationsNation = c.relationsNation
        spotlight = model.legendSpotlightColor
    }

    func belongs(to model: GameModel) -> Bool {
        world == model.worldID && epoch == model.worldEpoch && model.phase == .playing
    }

    func restore(on model: GameModel) {
        guard belongs(to: model) else { return }
        let c = model.controller
        c.interactive = interactive
        c.tween = tween
        c.mode = mode
        c.viewKey = viewKey
        c.viewFills = fills
        c.viewLabels = labels
        c.relations = relations
        c.relationsNation = relationsNation
        model.legendSpotlightColor = spotlight
        // Resolve by ID only. A restored inspection never re-arms a pending order.
        c.marchingArmy = nil
        c.marchingFleet = nil
        c.groupArmyIds = groupIDs
        if let armyID, let live = model.resolveArmy(id: armyID, fallback: nil) {
            c.selectedArmyId = armyID
            c.selectedArmy = live.index
        } else if let fleetID, let live = model.resolveFleet(id: fleetID, fallback: nil) {
            c.selectedFleetId = fleetID
            c.selectedFleet = live.index
        } else if let province, model.map?.meta.provinces.indices.contains(province) == true,
                  c.selectedProvince != province {
            model.replayRestoredProvince = province
            c.selectedProvince = province
        }
        if let camera, camera.isValid { c.replayCameraReturn = (world, camera) }
        model.refreshArmies()
    }
}

// MARK: - GameModel 扩展：史册查询、山河回放与历史节点回溯

extension GameModel {
    func nationReigns(_ index: Int) async -> NationReignsReport? {
        await query(NationReignsReport.self) { await native.nationReigns(index) }
    }

    func replayTimeline() async -> ReplayTimelineData? {
        await query(ReplayTimelineData.self) { await native.replayTimeline() }
    }

    func beginCheckpointBranch(card: ArchivedWorld? = nil) {
        WorldSaveStore.nextTicket()
        discardReplaySession()
        native.replayGate.locked = false
        checkpointBranch = card?.branchID ?? UUID()
        branchParent = card?.sourceBranch
        branchSourceDay = card?.sourceDay
        checkpointBusy = false
        checkpoints = []
        legacyCheckpoints = []
        lastCheckpointDay = -9999
        loadCheckpoints()
    }

    private var checkpointDirectory: URL? {
        guard let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return nil }
        return WorldSaveStore.branchDirectory(in: documents, id: checkpointBranch)
    }

    /// 旧版用种子和州数分目录，无法判断是否为同一局。只允许明确确认后以独立副本打开。
    private var legacyCheckpointDirectory: URL? {
        guard let map, let directory = checkpointDirectory else { return nil }
        let seed = map.meta.seed.filter { $0.isLetter || $0.isNumber || $0 == "-" }
        let folder = seed.isEmpty ? "world-\(map.meta.provinces.count)" : "world-\(seed)-\(map.meta.provinces.count)"
        return directory.deletingLastPathComponent().appendingPathComponent(folder, isDirectory: true)
    }

    func loadCheckpoints() {
        guard let dir = checkpointDirectory else { return }
        checkpoints = WorldCheckpoint.list(in: dir, branch: checkpointBranch)
        lastCheckpointDay = checkpoints.last?.day ?? -9999
        legacyCheckpoints = legacyCheckpointDirectory.map { WorldCheckpoint.list(in: $0, branch: nil) } ?? []
    }

    /// 本分支保留开局与最近 13 个节点。只有新主体与索引都写完，才可淘汰该分支的旧节点。
    func maybeRecordCheckpoint(_ next: GameState) {
        guard !replayActive, !checkpointBusy, let dir = checkpointDirectory,
              next.day - lastCheckpointDay >= 730 else { return }
        checkpointBusy = true
        let branch = checkpointBranch, epoch = worldEpoch
        let day = next.day, dateText = next.dateText, alive = next.nations.filter(\.alive).count
        let fileName = "day-\(day)-\(UUID().uuidString).lgj"
        Task { [weak self] in
            guard let self else { return }
            defer { if self.checkpointBranch == branch { self.checkpointBusy = false } }
            guard let data = await self.native.save(embedStatics: false, dateText: dateText),
                  self.worldEpoch == epoch, self.checkpointBranch == branch else { return }
            let cp = WorldCheckpoint(day: day, dateText: dateText, aliveCount: alive, fileName: fileName,
                                     savedAt: Date(), branch: branch)
            let updated = await Task.detached(priority: .utility) { () -> [WorldCheckpoint]? in
                try? WorldSaveStore.serialized {
                    var current = WorldCheckpoint.list(in: dir, branch: branch)
                    let index = dir.appendingPathComponent("index.json")
                    if current.isEmpty && FileManager.default.fileExists(atPath: index.path) {
                        throw WorldSaveStore.Failure.invalid
                    }
                    if current.contains(where: { $0.day == day }) { return current }
                    current.append(cp)
                    current.sort { $0.day < $1.day }
                    var expired = [WorldCheckpoint]()
                    while current.count > 14 { expired.append(current.remove(at: 1)) }
                    let raw = try JSONEncoder().encode(current)
                    try WorldSaveStore.commit(data, to: dir.appendingPathComponent(fileName), index: (index, raw),
                                              validate: WorldSaveCodec.validate)
                    for row in expired where row.branch == branch && WorldSaveStore.checkpointName(row.fileName) {
                        let old = dir.appendingPathComponent(row.fileName)
                        if WorldSaveStore.regular(old) { try? FileManager.default.removeItem(at: old) }
                    }
                    return WorldCheckpoint.list(in: dir, branch: branch)
                }
            }.value
            guard self.worldEpoch == epoch, self.checkpointBranch == branch else { return }
            if let updated {
                self.checkpoints = updated
                self.lastCheckpointDay = updated.last?.day ?? day
            } else {
                self.lastCheckpointDay = day - 700
                self.notice = "本次回溯节点未能保存，早前节点已保留。"
            }
        }
    }

    func rollbackToCheckpoint(_ cp: WorldCheckpoint) async {
        let legacy = cp.legacy == true
        guard let dir = legacy ? legacyCheckpointDirectory : checkpointDirectory,
              legacy ? legacyCheckpoints.contains(cp) : (cp.branch == checkpointBranch && checkpoints.contains(cp)),
              WorldSaveStore.checkpointName(cp.fileName) else { notice = "节点来源发生变化，请重新选择。"; return }
        let url = dir.appendingPathComponent(cp.fileName)
        guard let data = try? WorldSaveStore.data(url) else { notice = "找不到该回溯节点。"; return }
        let info = ArchivedWorld(id: UUID().uuidString, title: "分支 · " + cp.dateText, date: cp.dateText,
                                 nations: cp.aliveCount, day: cp.day, saved: Date(), branchID: UUID(),
                                 sourceDay: cp.day, sourceBranch: cp.branch)
        if let problem = await activateLocalCopy(data, card: info) {
            notice = "分支未能打开。\(problem)"
            GameFeel.shared.notify(.error)
        } else {
            notice = "已从 \(cp.dateText) 另开分支，原进度保存在卷宗中。"
            GameFeel.shared.notify(.success)
        }
    }

    /// 预计算整条回放时间轴每帧的列国名号与配色表（一次 O(F) 扫描，后续任意切帧 O(1) 取用，彻底消除拖拽与播放时的重复循环）。
    private func buildReplayCaches(for timeline: ReplayTimelineData, baseWorld: WorldMap) {
        var majors = [Int]()
        var snapshots = [[WorldMeta.Nation]]()
        snapshots.reserveCapacity(timeline.frames.count)
        var current = baseWorld.meta.nations
        for (idx, stub) in timeline.nations.enumerated() {
            let line = NativeEngine.stateLineColor(stub.color)
            if idx < current.count {
                let old = current[idx]
                if old.name != stub.name || old.color != stub.color {
                    current[idx] = WorldMeta.Nation(id: old.id, name: stub.name, color: stub.color, line: line, capital: old.capital, culture: old.culture, polity: old.polity, religion: old.religion)
                }
            } else {
                current.append(WorldMeta.Nation(id: "r-\(idx)", name: stub.name, color: stub.color, line: line, capital: -1, culture: "", polity: "", religion: ""))
            }
        }
        for (fi, frame) in timeline.frames.enumerated() {
            if frame.major { majors.append(fi) }
            if let updates = frame.updates {
                for u in updates where u.i >= 0 {
                    while current.count <= u.i {
                        let k = current.count
                        current.append(WorldMeta.Nation(id: "r-\(k)", name: "", color: "#888888", line: "#666666", capital: -1, culture: "", polity: "", religion: ""))
                    }
                    let old = current[u.i]
                    if old.name != u.name || old.color != u.color {
                        current[u.i] = WorldMeta.Nation(id: old.id, name: u.name, color: u.color, line: NativeEngine.stateLineColor(u.color), capital: old.capital, culture: old.culture, polity: old.polity, religion: old.religion)
                    }
                }
            }
            snapshots.append(current)
        }
        cachedReplayMajorIndices = majors
        cachedReplayNations = snapshots
        cachedReplayLabelBoxes = [:]
        var startCounts = [Int: Int]()
        if let first = timeline.frames.first {
            let firstOwners = ReplayEngine.decodeRLE(first.rle, count: baseWorld.meta.provinces.count)
            for o in firstOwners where o >= 0 { startCounts[o, default: 0] += 1 }
            cachedReplayStartAlive = first.aliveCount
        } else {
            cachedReplayStartAlive = 0
        }
        cachedReplayStartCounts = startCounts
        cachedReplayCurrentCounts = startCounts
        cachedReplayTopPowers = startCounts
            .filter { $0.value > 0 }
            .sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
            .prefix(8)
            .map { ($0.key, $0.value) }
        cachedReplayCurrentCentroids = [:]
        cachedReplayChangedProvinces = 0
        lastReplayScrubTime = 0
        replayFlipTimes = [:]
        replayFrameTick = 0
    }

    func discardReplaySession() {
        if replayReturnPoint != nil || replayActive { exitReplay(restoreLive: false) }
        replayRestoredProvince = nil
        controller.replayCameraReturn = nil
    }

    func prepareReplay(atDay day: Int?, resume: Bool) -> UUID? {
        guard phase == .playing, map != nil, state != nil, !replayActive, replayReturnPoint == nil else { return nil }
        let point = ReplayReturnPoint(self, day: day, resume: resume)
        replayReturnPoint = point
        controller.replayCameraReturn = nil
        replayRestoredProvince = nil
        savedLiveMapView = mapView
        pause(saving: false, fetchFullState: false)
        controller.replayLocked = true
        native.replayGate.locked = true
        controller.marchingArmy = nil
        controller.marchingFleet = nil
        return point.id
    }

    func cancelPreparedReplay(_ id: UUID) {
        guard !replayActive, replayReturnPoint?.id == id else { return }
        exitReplay(resumeIfPlaying: true)
    }

    /// Also supports non-sheet callers such as a direct link to a historical day.
    func enterReplay(atDay targetDay: Int? = nil) async {
        guard let id = prepareReplay(atDay: targetDay, resume: playing) else { return }
        await presentPreparedReplay(id)
    }

    func presentPreparedReplay(_ id: UUID) async {
        guard let request = replayReturnPoint, request.id == id, !replayActive else { return }
        guard request.belongs(to: self), controller.replayLocked else {
            discardReplaySession()
            return
        }
        guard !Task.isCancelled else { cancelPreparedReplay(id); return }
        controller.interactive = true
        controller.setSheetPresentation(open: false, bottomFraction: 0, trailingFraction: 0)
        controller.replayScrubbing = false
        loadCheckpoints()
        let playback = await replayTimeline()
        // A stale response must not unlock a newer request, even after a same-world retry.
        guard replayReturnPoint?.id == id, !replayActive else { return }
        guard request.belongs(to: self), controller.replayLocked else {
            discardReplaySession()
            return
        }
        guard !Task.isCancelled else { cancelPreparedReplay(id); return }
        guard let timeline = playback, !timeline.frames.isEmpty,
              timeline.provinceCount == map?.meta.provinces.count else {
            cancelPreparedReplay(id)
            notice = "未取得本局回放，已返回当下。"
            return
        }
        let targetDay = request.day
        savedLiveWorld = controller.world ?? map
        savedLiveArmies = controller.armies
        savedLiveEffects = controller.effects
        if let base = savedLiveWorld ?? controller.world ?? map {
            buildReplayCaches(for: timeline, baseWorld: base)
        }
        replayTimelineData = timeline
        replayPlaying = false
        replayReversing = false
        replaySpeed = 1
        lastReplayOwners = []
        controller.replayAnimate = false
        controller.washEpoch &+= 1
        controller.washes = .empty
        controller.armies = []
        controller.route = []
        controller.effects = MapEffects()
        controller.viewKey = ""
        controller.viewFills = nil
        controller.viewLabels = nil
        controller.relations = [:]
        controller.relationsNation = nil
        controller.selectedProvince = nil
        controller.selectedArmy = nil
        controller.selectedArmyId = nil
        controller.selectedFleet = nil
        controller.selectedFleetId = nil
        controller.clearGroupSelection()
        controller.mode = .political
        replayActive = true

        let initialIdx: Int
        if let targetDay {
            initialIdx = timeline.frames.indices.min(by: { abs(timeline.frames[$0].day - targetDay) < abs(timeline.frames[$1].day - targetDay) }) ?? (timeline.frames.count - 1)
        } else {
            initialIdx = max(0, timeline.frames.count - 1)
        }
        seekReplay(to: initialIdx, focusEvent: targetDay != nil, animated: false, scrubbing: false)
    }

    func exitReplay(restoreLive: Bool = true, resumeIfPlaying: Bool = false) {
        let point = replayReturnPoint
        replayReturnPoint = nil
        native.replayGate.locked = false
        replayPreviewTask?.cancel()
        replayPreviewTask = nil
        pendingPreviewIndex = nil
        replayTimer?.cancel()
        replayTimer = nil
        replayPlaying = false
        replayReversing = false
        replayComparingOpening = false
        controller.replayLocked = false
        controller.regionalLabelYear = RegionalFeatureLabels.labelYear(state?.displayYear)
        controller.replayAnimate = false
        controller.replayScrubbing = false
        lastReplayOwners = []
        cachedReplayNations = []
        cachedReplayMajorIndices = []
        cachedReplayLabelBoxes = [:]
        cachedReplayStartCounts = [:]
        cachedReplayCurrentCounts = [:]
        cachedReplayTopPowers = []
        cachedReplayCurrentCentroids = [:]
        cachedReplayChangedProvinces = 0
        replayFlipTimes = [:]
        replayFrameTick = 0
        let wasActive = replayActive
        replayActive = false
        replayTimelineData = nil
        defer {
            savedLiveWorld = nil
            savedLiveArmies = nil
            savedLiveEffects = nil
        }
        guard restoreLive, let point, point.belongs(to: self) else { return }
        if wasActive {
            controller.washEpoch &+= 1
            controller.washes = .empty
            if let live = savedLiveWorld { controller.world = live }
            if let armies = savedLiveArmies { controller.snapArmies = true; controller.armies = armies }
            if let fx = savedLiveEffects { controller.effects = fx }
        }
        mapView = savedLiveMapView
        point.restore(on: self)
        if resumeIfPlaying && point.resume { resumeAfterReplay() }
    }

    func pauseReplay() {
        stopReplayTimer()
    }

    func seekReplay(to index: Int, focusEvent: Bool = false, animated: Bool = true, scrubbing: Bool = false) {
        guard let timeline = replayTimelineData, !timeline.frames.isEmpty else { return }
        let clamped = max(0, min(timeline.frames.count - 1, index))
        replayIndex = clamped
        let now = CACurrentMediaTime()
        if scrubbing {
            // 拖拽滑轨期间以 35Hz 节流舆图填色并跳过重型国界/国名重算，滑珠本身保持 120Hz 零延迟跟手；松手时完整提交。
            pendingPreviewIndex = clamped
            if now - lastReplayScrubTime < 0.026 {
                if replayPreviewTask == nil {
                    let delay = max(0, 0.026 - (now - lastReplayScrubTime))
                    replayPreviewTask = Task { @MainActor [weak self] in
                        try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                        guard let self, !Task.isCancelled else { return }
                        self.replayPreviewTask = nil
                        guard self.replayActive, let last = self.pendingPreviewIndex,
                              let current = self.replayTimelineData, current.frames.indices.contains(last) else { return }
                        self.pendingPreviewIndex = nil
                        self.lastReplayScrubTime = CACurrentMediaTime()
                        self.controller.replayScrubbing = true
                        self.applyReplayFrame(at: last, in: current, animated: false, scrubbing: true)
                    }
                }
                return
            }
            replayPreviewTask?.cancel()
            replayPreviewTask = nil
            pendingPreviewIndex = nil
            lastReplayScrubTime = now
            controller.replayScrubbing = true
            applyReplayFrame(at: clamped, in: timeline, animated: false, scrubbing: true)
            return
        }
        replayPreviewTask?.cancel()
        replayPreviewTask = nil
        pendingPreviewIndex = nil
        lastReplayScrubTime = now
        controller.replayScrubbing = false
        applyReplayFrame(at: clamped, in: timeline, animated: animated, scrubbing: false)
        if focusEvent {
            let p = timeline.frames[clamped].province
            if p >= 0, let m = map, m.meta.provinces.indices.contains(p) {
                let pr = m.meta.provinces[p]
                controller.showPlace(x: Double(pr.x), y: Double(pr.y))
            }
        }
    }

    func stepReplay(_ delta: Int) {
        guard let timeline = replayTimelineData, timeline.frames.count > 1 else {
            notice = "当前仅录制 1 帧，返回推演满 30 天即可逐帧回放"
            GameFeel.shared.notify(.warning)
            return
        }
        stopReplayTimer()
        let next = max(0, min(timeline.frames.count - 1, replayIndex + delta))
        if next == replayIndex {
            notice = delta < 0 ? "已到达时间轴起点" : "已到达最新历史帧"
            return
        }
        seekReplay(to: next, focusEvent: true, animated: true, scrubbing: false)
        GameFeel.shared.tap()
    }

    /// 一键跳转至上一处或下一处重大历史节点（灭国、统一、建国、改朝换代、大叛乱）。
    func jumpReplayMajor(forward: Bool) {
        guard let timeline = replayTimelineData, timeline.frames.count > 1 else { return }
        stopReplayTimer()
        let majors = cachedReplayMajorIndices
        let target: Int?
        if forward {
            target = majors.first { $0 > replayIndex }
        } else {
            target = majors.last { $0 < replayIndex }
        }
        guard let idx = target else {
            notice = forward ? "之后已无更晚的重大史变节点" : "之前已无更早的重大史变节点"
            GameFeel.shared.notify(.warning)
            return
        }
        seekReplay(to: idx, focusEvent: true, animated: true, scrubbing: false)
        GameFeel.shared.tap()
    }

    func toggleReplayPlay(reverse: Bool) {
        guard let timeline = replayTimelineData, timeline.frames.count > 1 else {
            notice = "当前仅录制 1 帧，返回推演满 30 天即可播放"
            GameFeel.shared.notify(.warning)
            return
        }
        if replayPlaying && replayReversing == reverse {
            stopReplayTimer()
            return
        }
        if !reverse && replayIndex >= timeline.frames.count - 1 {
            seekReplay(to: 0, animated: false, scrubbing: false)
        } else if reverse && replayIndex <= 0 {
            seekReplay(to: timeline.frames.count - 1, animated: false, scrubbing: false)
        }
        replayReversing = reverse
        replayPlaying = true
        startReplayTimer()
    }

    var replaySpeedText: String {
        replaySpeed == 0 ? "0.5×" : "\(replaySpeed)×"
    }

    func cycleReplaySpeed() {
        switch replaySpeed {
        case 1: replaySpeed = 2
        case 2: replaySpeed = 4
        case 4: replaySpeed = 8
        case 8: replaySpeed = 16
        case 16: replaySpeed = 32
        case 32: replaySpeed = 0
        default: replaySpeed = 1
        }
        GameFeel.shared.tap()
    }

    /// 按住对比开局版图：按住时临时渲染第 0 帧疆域，松手即刻切回当前回放帧。
    func previewReplayOpening(_ holding: Bool) {
        guard let timeline = replayTimelineData, !timeline.frames.isEmpty else { return }
        if holding {
            guard !replayComparingOpening else { return }
            pauseReplay()
            replayComparingOpening = true
            applyReplayFrame(at: 0, in: timeline, animated: false, scrubbing: false)
            GameFeel.shared.tap()
        } else if replayComparingOpening {
            replayComparingOpening = false
            applyReplayFrame(at: replayIndex, in: timeline, animated: false, scrubbing: false)
            GameFeel.shared.tap()
        }
    }

    /// 飞往指定国家在当前回放帧的疆域重心。
    func focusReplayNation(_ nation: Int) {
        if let c = cachedReplayCurrentCentroids[nation] {
            controller.showPlace(x: Double(c.x), y: Double(c.y))
        } else if let m = controller.world ?? map, m.meta.nations.indices.contains(nation) {
            let cap = m.meta.nations[nation].capital
            if m.meta.cities.indices.contains(cap) {
                let city = m.meta.cities[cap]
                controller.showPlace(x: Double(city.x), y: Double(city.y))
            }
        }
    }

    private func stopReplayTimer() {
        replayTimer?.cancel()
        replayTimer = nil
        let wasPlaying = replayPlaying
        replayPlaying = false
        // 高速回放暂停时若当前处于国界/国名节流帧，立刻完整提交一次清晰国界与国名。
        if wasPlaying && controller.replayScrubbing, let timeline = replayTimelineData, timeline.frames.indices.contains(replayIndex) {
            controller.replayScrubbing = false
            applyReplayFrame(at: replayIndex, in: timeline, animated: false, scrubbing: false)
        }
    }

    private func startReplayTimer() {
        replayTimer?.cancel()
        replayTimer = Task { [weak self] in
            while let self, !Task.isCancelled, self.replayPlaying, let timeline = self.replayTimelineData {
                let baseMs: Double
                let strideCount: Int
                switch self.replaySpeed {
                case 32: baseMs = 46; strideCount = 2
                case 16: baseMs = 52; strideCount = 1
                case 8:  baseMs = 92; strideCount = 1
                case 4:  baseMs = 170; strideCount = 1
                case 2:  baseMs = 320; strideCount = 1
                case 0:  baseMs = 960; strideCount = 1
                default: baseMs = 600; strideCount = 1
                }
                try? await Task.sleep(nanoseconds: UInt64(baseMs * 1_000_000))
                guard !Task.isCancelled, self.replayPlaying else { break }
                let dir = self.replayReversing ? -1 : 1
                var next = self.replayIndex + dir * strideCount
                // 32× 跨步时若途经重大历史节点，优先停在节点帧上不错过大事。
                if strideCount > 1 {
                    let mid = self.replayIndex + dir
                    if timeline.frames.indices.contains(mid) && timeline.frames[mid].major {
                        next = mid
                    }
                }
                if next < 0 || next >= timeline.frames.count {
                    let edge = self.replayReversing ? 0 : (timeline.frames.count - 1)
                    if self.replayIndex != edge {
                        self.seekReplay(to: edge, focusEvent: false, animated: true, scrubbing: false)
                    }
                    if self.replayLoop && timeline.frames.count > 1 {
                        let wrap = self.replayReversing ? (timeline.frames.count - 1) : 0
                        self.seekReplay(to: wrap, focusEvent: false, animated: false, scrubbing: false)
                        continue
                    } else {
                        self.stopReplayTimer()
                        break
                    }
                }
                let shouldFocus = self.replayAutoFocus && self.replaySpeed <= 16 && timeline.frames[next].major && timeline.frames[next].province >= 0
                self.seekReplay(to: next, focusEvent: shouldFocus, animated: true, scrubbing: false)
            }
        }
    }

    /// 找出距离当前回放帧最近的可恢复推演节点（容差 1.5 游戏年）。
    func nearestCheckpoint(forDay day: Int) -> WorldCheckpoint? {
        checkpoints.min(by: { abs($0.day - day) < abs($1.day - day) }).flatMap { abs($0.day - day) <= 600 ? $0 : nil }
    }

    /// 将第 `index` 帧的 RLE 版图归属、历史国号与配色重建到 Metal 地图。
    private func applyReplayFrame(at index: Int, in timeline: ReplayTimelineData, animated: Bool, scrubbing: Bool) {
        guard var world = savedLiveWorld ?? controller.world ?? map else { return }
        let frame = timeline.frames[index]
        controller.regionalLabelYear = RegionalFeatureLabels.labelYear(frame.year)
        controller.seasonPhase = Float(max(0, frame.day % 360)) / 360.0
        let owners = ReplayEngine.decodeRLE(frame.rle, count: world.meta.provinces.count)
        let prevOwners = lastReplayOwners
        lastReplayOwners = owners

        // O(1) 读取预计算的当帧列国表
        if cachedReplayNations.indices.contains(index) {
            world.meta.nations = cachedReplayNations[index]
        }

        // 快速拖拽滑轨模式：仅更新各州归属色并立即返回，零国名框重算、零军团特效合成
        if scrubbing {
            for i in 0..<min(owners.count, world.meta.provinces.count) {
                world.meta.provinces[i].nation = owners[i]
            }
            controller.replayAnimate = false
            controller.world = world
            return
        }

        // v38.9.6：统计各国该帧州郡中心与包围盒，将国名锚定至最接近质心的实控州郡（彻底杜绝弧形/群岛国名落海）
        // 并正确换算至 MapLayers.fontUnit 字体单位（修复此前未除以 6.67 导致回放国名过载放大失真的缺陷）。
        var sumX = [Int: Float](), sumY = [Int: Float](), minX = [Int: Float](), maxX = [Int: Float](), minY = [Int: Float](), maxY = [Int: Float](), cnt = [Int: Int]()
        var provsByNation = [Int: [WorldMeta.Province]]()
        for i in 0..<min(owners.count, world.meta.provinces.count) {
            let o = owners[i]
            world.meta.provinces[i].nation = o
            guard o >= 0 else { continue }
            let p = world.meta.provinces[i]
            guard p.x.isFinite && p.y.isFinite else { continue }
            sumX[o, default: 0] += p.x; sumY[o, default: 0] += p.y; cnt[o, default: 0] += 1
            minX[o] = min(minX[o] ?? p.x, p.x); maxX[o] = max(maxX[o] ?? p.x, p.x)
            minY[o] = min(minY[o] ?? p.y, p.y); maxY[o] = max(maxY[o] ?? p.y, p.y)
            provsByNation[o, default: []].append(p)
        }
        let fontUnit = Float(MapLayers.fontUnit)
        var boxes = [WorldMeta.LabelBox]()
        boxes.reserveCapacity(cnt.count)
        var centroids = [Int: (x: Float, y: Float)]()
        for (n, c) in cnt where c > 0 && world.meta.nations.indices.contains(n) {
            let cx = sumX[n, default: 0] / Float(c)
            let cy = sumY[n, default: 0] / Float(c)
            var ax = cx, ay = cy
            if let owned = provsByNation[n], !owned.isEmpty {
                var bestD = Float.greatestFiniteMagnitude
                for p in owned {
                    let dx = p.x - cx, dy = p.y - cy, d = dx * dx + dy * dy
                    if d < bestD { bestD = d; ax = p.x; ay = p.y }
                }
            }
            centroids[n] = (ax, ay)
            if let hit = cachedReplayLabelBoxes[n], hit.count == c, abs(hit.cx - ax) < 0.05, abs(hit.cy - ay) < 0.05 {
                boxes.append(hit.box)
                continue
            }
            let bw = max(14.0, (maxX[n, default: ax] - minX[n, default: ax]) * 0.78 + 18.0) / fontUnit
            let bh = max(8.0, (maxY[n, default: ay] - minY[n, default: ay]) * 0.52 + 12.0) / fontUnit
            let fMax = min(38.0, max(12.0, sqrt(Float(c)) * 6.8))
            let fMin = min(fMax, max(9.0, fMax * 0.48))
            let box = WorldMeta.LabelBox(nation: n, x: ax, y: ay, width: bw, height: bh, fontMax: fMax, fontMin: fMin, angle: 0)
            cachedReplayLabelBoxes[n] = (c, ax, ay, box)
            boxes.append(box)
        }
        world.meta.labels = boxes
        cachedReplayCurrentCounts = cnt
        cachedReplayCurrentCentroids = centroids
        let sortedPowers = cnt
            .filter { $0.value > 0 }
            .sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
            .prefix(8)
            .map { (nation: $0.key, count: $0.value) }
        cachedReplayTopPowers = sortedPowers
        if prevOwners.count == owners.count {
            var changed = 0
            for i in 0..<owners.count where owners[i] != prevOwners[i] { changed += 1 }
            cachedReplayChangedProvinces = changed
        } else if index > 0 {
            let prevStepOwners = ReplayEngine.decodeRLE(timeline.frames[index - 1].rle, count: world.meta.provinces.count)
            var changed = 0
            for i in 0..<min(owners.count, prevStepOwners.count) where owners[i] != prevStepOwners[i] { changed += 1 }
            cachedReplayChangedProvinces = changed
        } else {
            cachedReplayChangedProvinces = 0
        }

        replayFrameTick &+= 1
        let now = CACurrentMediaTime()
        let isFastPlay = animated && replayPlaying && replaySpeed >= 8
        let isUltraPlay = animated && replayPlaying && replaySpeed >= 16
        let fastThrottleOutlines = isFastPlay && !frame.major && (replayFrameTick % (isUltraPlay ? 4 : 3) != 0)
        controller.replayScrubbing = fastThrottleOutlines
        controller.replayAnimate = animated
        let stepTween: Double = {
            switch replaySpeed {
            case 32: return 0.06
            case 16: return 0.08
            case 8:  return 0.11
            case 4:  return 0.17
            case 2:  return 0.30
            case 0:  return 0.88
            default: return 0.56
            }
        }()
        var fx = MapEffects()
        var washInputs = [WashInput]()
        var enemiesMap = [Int: Set<Int>]()
        var ripples = Set<Int>()
        var sprites = [MapRenderer.ArmySprite]()

        // 前 8 大强国在国都／疆域重心处常驻王旗（超高速回放 16×/32× 时隐藏细碎军牌以保丝滑流畅）
        if !isUltraPlay {
            for (rank, item) in sortedPowers.enumerated() where world.meta.nations.indices.contains(item.nation) {
                let n = item.nation
                let capIdx = world.meta.nations[n].capital
                let pt: (Float, Float)
                if world.meta.cities.indices.contains(capIdx) {
                    let c = world.meta.cities[capIdx]; pt = (c.x, c.y)
                } else if let c = cnt[n], c > 0 {
                    pt = (sumX[n, default: 0] / Float(c), sumY[n, default: 0] / Float(c))
                } else { continue }
                let guardUnit = rank < 3 ? "Elite" : (rank % 2 == 0 ? "HeavyCavalry" : "Infantry")
                sprites.append(MapRenderer.ArmySprite(army: 1000 + n, x: pt.0, y: pt.1, unit: guardUnit, nation: n, selected: false, key: "rg-\(n)", tier: rank < 3 ? 3 : 2, banner: 2))
            }
        }

        if animated && prevOwners.count == owners.count && controller.replayShowFX {
            var prevByNation = [Int: [Int]]()
            if !isUltraPlay {
                for p in prevOwners.indices where prevOwners[p] >= 0 {
                    prevByNation[prevOwners[p], default: []].append(p)
                }
            }
            struct Conquest { let attacker: Int; let defender: Int; let from: Int; let to: Int; let dist: Float; let hotFlip: Bool }
            var conquests = [Conquest]()
            var gainedByNation = [Int: Int]()
            for p in owners.indices {
                let oldN = prevOwners[p], newN = owners[p]
                guard oldN != newN, newN >= 0, world.meta.provinces.indices.contains(p) else { continue }
                let tp = world.meta.provinces[p]
                guard tp.x.isFinite && tp.y.isFinite else { continue }
                // 拉锯战防闪烁判定：若同一州郡在 0.85 秒内反复易主，视为前线拉锯，跳过叠加扫色与特效，交由 GPU 顶点柔和渐变。
                let lastFlip = replayFlipTimes[p] ?? -10
                let hotFlip = (now - lastFlip) < 0.85
                replayFlipTimes[p] = now
                gainedByNation[newN, default: 0] += 1
                if oldN >= 0 { enemiesMap[newN, default: []].insert(oldN) }
                guard !isUltraPlay else { continue }
                var bestFrom = p, bestD: Float = 1e12
                if let ownedPrev = prevByNation[newN] {
                    for cand in ownedPrev where world.meta.provinces.indices.contains(cand) {
                        let cp = world.meta.provinces[cand]
                        let dx = cp.x - tp.x, dy = cp.y - tp.y
                        let d = dx * dx + dy * dy
                        if d < bestD { bestD = d; bestFrom = cand }
                    }
                }
                let srcPt: SIMD2<Float> = world.meta.provinces.indices.contains(bestFrom)
                    ? SIMD2(world.meta.provinces[bestFrom].x, world.meta.provinces[bestFrom].y)
                    : SIMD2(tp.x, tp.y)
                let dstPt = SIMD2(tp.x, tp.y)
                // 仅在非高速且非反复拉锯的州郡上叠加水墨扫色，彻底杜绝同一地块的反复闪烁与重算掉帧。
                if !hotFlip && !isFastPlay {
                    washInputs.append(WashInput(province: p, attacker: newN, kind: .capture, progress: 1, day: frame.day, armies: [srcPt]))
                    if bestFrom != p && washInputs.count < 24 {
                        washInputs.append(WashInput(province: p, attacker: newN, kind: .march, progress: 0.85, day: frame.day, armies: [srcPt, dstPt], troops: 12000, key: "rm-\(newN)-\(p)"))
                    }
                }
                conquests.append(Conquest(attacker: newN, defender: oldN, from: bestFrom, to: p, dist: bestD.squareRoot(), hotFlip: hotFlip))
            }
            if !isFastPlay {
                for (n, g) in gainedByNation where g >= 3 { ripples.insert(n) }
                if ["politics", "restoration", "uprising", "capital"].contains(frame.kind), frame.topNation >= 0 {
                    ripples.insert(frame.topNation)
                }
            }

            // 重大历史事件落下一枚古朴朱墨事件印（替代杂乱插旗，16× 高速下仍清晰留印）
            if frame.major && replaySpeed <= 16 && frame.province >= 0 && world.meta.provinces.indices.contains(frame.province) {
                let mp = world.meta.provinces[frame.province]
                let mn = frame.topNation >= 0 && world.meta.nations.indices.contains(frame.topNation) ? world.meta.nations[frame.topNation] : nil
                let rgb = mn.flatMap { RGB(css: $0.color) } ?? RGB(0.72, 0.22, 0.16)
                let bKind: MapEffects.Burst.Kind = frame.kind == "uprising" ? .shock : frame.kind == "restoration" ? .founded : frame.kind == "politics" ? .regime : .coup
                fx.bursts.append(MapEffects.Burst(id: "rmaj-\(index)-\(frame.province)", x: Double(mp.x), y: Double(mp.y), kind: bKind, r: Double(rgb.r), g: Double(rgb.g), b: Double(rgb.b)))
            }

            var usedTargets = Set<Int>()
            var perAttacker = [Int: Int]()
            let unitPool = ["Cavalry", "HeavyCavalry", "Infantry", "Spear", "HorseArcher", "Elite"]
            let maxArrows = isFastPlay ? 6 : 12
            let maxRipples = isFastPlay ? 6 : 14
            for (ci, cq) in conquests.prefix(28).enumerated() {
                guard !cq.hotFlip, !usedTargets.contains(cq.to), perAttacker[cq.attacker, default: 0] < (isFastPlay ? 2 : 3) else { continue }
                usedTargets.insert(cq.to)
                let fp = world.meta.provinces[cq.from], tp = world.meta.provinces[cq.to]
                let rgb = world.meta.nations.indices.contains(cq.attacker) ? (RGB(css: world.meta.nations[cq.attacker].color) ?? RGB(0.7, 0.25, 0.18)) : RGB(0.7, 0.25, 0.18)
                // 图志水墨鎏金扩散晕环（atlasStyle: true），彻底替代回放中的插旗动画
                if fx.flashes.count < maxRipples {
                    fx.flashes.append(MapEffects.Flash(id: "rf-\(index)-\(cq.to)", x: Double(tp.x), y: Double(tp.y), r: Double(rgb.r), g: Double(rgb.g), b: Double(rgb.b), atlasStyle: true))
                }

                if cq.from != cq.to && cq.dist > 2 && fx.arrows.count < maxArrows {
                    perAttacker[cq.attacker, default: 0] += 1
                    let sx = Double(fp.x), sy = Double(fp.y), ex = Double(tp.x), ey = Double(tp.y)
                    let dx = ex - sx, dy = ey - sy
                    let len = max(1.0, hypot(dx, dy))
                    let curveSign: Double = (ci % 2 == 0) ? 1 : -1
                    let bend = min(30.0, len * 0.20) * curveSign
                    let cx = (sx + ex) * 0.5 - (dy / len) * bend
                    let cy = (sy + ey) * 0.5 + (dx / len) * bend
                    let shallow = (min(1, Double(rgb.r) * 0.65 + 0.35), min(1, Double(rgb.g) * 0.65 + 0.35), min(1, Double(rgb.b) * 0.65 + 0.35))
                    let deep = (Double(rgb.r) * 0.85, Double(rgb.g) * 0.85, Double(rgb.b) * 0.85)
                    fx.arrows.append(MapEffects.Arrow(key: "ra-\(index)-\(cq.attacker)-\(cq.to)", sx: sx, sy: sy, cx: cx, cy: cy, ex: ex, ey: ey, shallow: shallow, deep: deep))

                    if !isFastPlay {
                        let unitKind = unitPool[(cq.attacker + ci) % unitPool.count]
                        sprites.append(MapRenderer.ArmySprite(
                            army: 10000 + ci,
                            x: tp.x, y: tp.y,
                            unit: unitKind,
                            nation: cq.attacker,
                            selected: false,
                            key: "rv-\(index)-\(cq.attacker)-\(cq.to)",
                            tier: 3,
                            banner: 1,
                            fighting: cq.defender >= 0,
                            startX: fp.x,
                            startY: fp.y
                        ))
                        if cq.defender >= 0 && fx.battles.count < 5 {
                            fx.battles.append(MapEffects.Battle(key: "rb-\(index)-\(cq.to)", x: Double(tp.x), y: Double(tp.y)))
                        }
                    }
                }
            }
        }

        controller.tween = stepTween
        controller.snapArmies = !animated
        controller.armies = sprites
        controller.effects = fx
        if animated && (!washInputs.isEmpty || !ripples.isEmpty) {
            let enemies = enemiesMap.mapValues { Array($0).sorted() }
            controller.washes = WashFrame(day: frame.day, inputs: washInputs, enemies: enemies, ripples: Array(ripples).sorted())
        } else if !animated {
            controller.washEpoch &+= 1
            controller.washes = .empty
        }
        controller.world = world
    }
}

// MARK: - 山河回放（重做版：与主界面 GameView 顶栏/底栏/原生奏折面板 1:1 统一，120Hz 零掉帧）

struct ReplayOverlay: View {
    @ObservedObject var model: GameModel
    @Environment(\.verticalSizeClass) private var verticalClass
    private var landscape: Bool { verticalClass == .compact }
    @State private var showNodes = false
    @State private var showDetails = false
    @State private var cinematicMode = false
    @State private var replayFXOn = true
    @State private var scrubIndex: Int? = nil
    @State private var confirmRollback: WorldCheckpoint? = nil
    @State private var localToast: String? = nil
    @State private var toastSerial = 0

    var body: some View {
        if let timeline = model.replayTimelineData, !timeline.frames.isEmpty {
            let shownIdx = max(0, min(timeline.frames.count - 1, scrubIndex ?? model.replayIndex))
            let frame = timeline.frames[shownIdx]
            let nearCP = model.nearestCheckpoint(forDay: frame.day)
            let multiFrame = timeline.frames.count > 1

            // 与 GameView 1:1 对齐的顶栏 + 底栏架构（含纯净观影模式与重大史事横幅）：中间整片舆图 100% 直通 Metal MapView
            Color.clear
                .allowsHitTesting(false)
                .overlay(alignment: .top) {
                    if cinematicMode {
                        ViewBoundary { cinematicWatermarkBar(frame: frame) }
                            .transition(.opacity)
                    } else {
                        ViewBoundary { topBar(timeline: timeline, idx: shownIdx, frame: frame) }
                            .transition(.opacity)
                    }
                }
                .overlay(alignment: .top) {
                    if !cinematicMode && frame.major && model.replayPlaying && !showNodes && scrubIndex == nil {
                        HStack(spacing: 8) {
                            KindSeal(kind: .of(frame.kind), size: 20)
                            Text(frame.dateText)
                                .font(Theme.caption)
                                .foregroundStyle(Theme.seal)
                                .monospacedDigit()
                            Text(frame.headline)
                                .font(Theme.serif(14))
                                .foregroundStyle(Theme.ink)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .glass(RoundedRectangle(cornerRadius: GiltTokens.Radius.note, style: .continuous))
                        .padding(.top, max(Theme.Control.topHeight, 44) + 10)
                        .padding(.horizontal, 24)
                        .allowsHitTesting(false)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                        .zIndex(15)
                    }
                }
                .overlay(alignment: .topLeading) {
                    if !cinematicMode && showDetails {
                        ViewBoundary { frameDetailCard(timeline: timeline, idx: shownIdx, frame: frame) }
                            .padding(.top, max(Theme.Control.topHeight, 44) + 10)
                            .padding(.leading, Theme.Control.screenInset)
                            .transition(.opacity.combined(with: .move(edge: .top)).combined(with: .scale(scale: 0.96, anchor: .topLeading)))
                            .zIndex(18)
                    }
                }
                .overlay(alignment: .bottom) {
                    if !cinematicMode {
                        ViewBoundary { bottomBar(timeline: timeline, idx: shownIdx, frame: frame, nearCP: nearCP, multiFrame: multiFrame) }
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .overlay {
                    if landscape && showNodes {
                        ViewBoundary { landscapeNodesPage(timeline: timeline) }
                            .zIndex(20)
                    }
                }
                .overlay {
                    if let cp = confirmRollback {
                        ViewBoundary { rollbackConfirmCard(cp) }
                            .transition(GiltTransitions.modalScale())
                            .zIndex(30)
                    }
                }
                .overlay(alignment: .bottom) {
                    if let localToast {
                        HStack(spacing: 10) {
                            ArtEmblem(image: BundleArt.heraldEdict, size: 22, fallback: .chronicle)
                            Text(localToast).font(Theme.body).foregroundStyle(Theme.ink)
                                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.leading, 10).padding(.trailing, 16).padding(.vertical, 10)
                        .glass(RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous))
                        .padding(.horizontal, 24)
                        .padding(.bottom, 112)
                        .onTapGesture { self.localToast = nil }
                        .transition(.asymmetric(
                            insertion: .move(edge: .bottom).combined(with: .opacity).combined(with: .scale(scale: 0.94, anchor: .bottom)),
                            removal: .opacity.combined(with: .offset(y: -10))
                        ))
                        .zIndex(40)
                    }
                }
                .sheet(isPresented: Binding(
                    get: { !landscape && showNodes },
                    set: { if !$0 { showNodes = false } }
                )) {
                    ReplayNodesSheet(model: model, timeline: timeline, onPickFrame: { i in
                        showNodes = false
                        model.seekReplay(to: i, focusEvent: true, animated: true, scrubbing: false)
                    }, onRollback: { cp in
                        showNodes = false
                        Task { @MainActor in
                            try? await Task.sleep(nanoseconds: 250_000_000)
                            guard model.replayActive else { return }
                            withAnimation(Motion.panel) { confirmRollback = cp }
                        }
                    })
                    .presentationDetents([.medium, .fraction(0.89)])
                    .presentationCornerRadius(Theme.Control.cornerSheet)
                    .background(MemorialPaper().ignoresSafeArea()).presentationBackground { MemorialPaper() }
                    .presentationDragIndicator(.hidden)
                    .font(Theme.section)
                }
                .statusBarHidden()
                .onAppear {
                    showDetails = model.controller.play.showReplayPlacard
                    replayFXOn = model.controller.replayShowFX
                }
                .animation(Motion.panel, value: showNodes)
                .animation(Motion.panel, value: showDetails)
                .animation(Motion.panel, value: cinematicMode)
                .animation(Motion.panel, value: confirmRollback)
                .animation(Motion.tap, value: scrubIndex != nil)
                .onChange(of: model.notice) { _, text in
                    guard let text else { return }
                    model.notice = nil
                    toastSerial += 1
                    let serial = toastSerial
                    localToast = text
                    Task { try? await Task.sleep(nanoseconds: 2_200_000_000); if toastSerial == serial { localToast = nil } }
                }
        }
    }

    // MARK: - 纯净观影水印顶栏（隐藏操作栏，全屏沉浸欣赏列国兴亡）

    private func cinematicWatermarkBar(frame: ReplayTimelineData.Frame) -> some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                Circle()
                    .fill(model.replayPlaying ? (model.replayReversing ? Theme.jade : Theme.tealInk) : Theme.ink2.opacity(0.42))
                    .frame(width: 6, height: 6)
                Text(frame.dateText)
                    .font(Theme.serif(15))
                    .foregroundStyle(Theme.ink)
                    .monospacedDigit()
                Text("· \(frame.aliveCount)国")
                    .font(Theme.caption)
                    .foregroundStyle(Theme.ink2)
                    .monospacedDigit()
                if frame.major, !frame.headline.isEmpty {
                    Rectangle().fill(Theme.ink.opacity(0.15)).frame(width: 0.8, height: 12)
                    Text(frame.headline)
                        .font(Theme.caption)
                        .foregroundStyle(Theme.seal)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 44)
            .glass(RoundedRectangle(cornerRadius: GiltTokens.Radius.hud, style: .continuous))

            Spacer(minLength: 6)

            Button {
                withAnimation(GiltMotion.sheetSnap) { cinematicMode = false }
            } label: {
                HStack(spacing: 5) {
                    PhosphorIcon(glyph: .filmSlate, size: 15, weight: .fill)
                    Text("显示控件").font(Theme.caption)
                }
                .foregroundStyle(Theme.ink)
                .padding(.horizontal, 12)
                .frame(minWidth: 44, minHeight: 44)
                .glass(RoundedRectangle(cornerRadius: GiltTokens.Radius.hud, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(.giltStandard)
            .accessibilityLabel("退出纯净观影")
        }
        .padding(.horizontal, 12).padding(.top, landscape ? 3 : 4)
    }

    // MARK: - 顶栏（与 GameView.topBar 1:1 对齐 + ≥44pt 触控热区 + 纯净观影钮）

    private func topBar(timeline: ReplayTimelineData, idx: Int, frame: ReplayTimelineData.Frame) -> some View {
        let barH: CGFloat = 44
        let btnW: CGFloat = 44
        return HStack(spacing: 8) {
            Button {
                GameFeel.shared.tap()
                model.pauseReplay()
                showNodes.toggle()
            } label: {
                HStack(spacing: landscape ? 7 : 5) {
                    Circle()
                        .fill(model.replayPlaying ? (model.replayReversing ? Theme.jade : Theme.tealInk) : Theme.ink2.opacity(0.42))
                        .frame(width: 6, height: 6)
                        .animation(Motion.panel, value: model.replayPlaying)
                    Text(frame.dateText)
                        .font(landscape ? Theme.body : Theme.kai(13.5))
                        .foregroundStyle(Theme.ink)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .layoutPriority(1)
                    Rectangle().fill(Theme.ink.opacity(0.15)).frame(width: 0.8, height: 13)
                    Text("\(frame.aliveCount)国")
                        .font(Theme.kai(12))
                        .foregroundStyle(Theme.ink2)
                        .monospacedDigit()
                        .lineLimit(1)
                        .fixedSize()
                    if landscape, !frame.topName.isEmpty {
                        let topColor: Color = {
                            let nations = model.controller.world?.meta.nations ?? model.map?.meta.nations ?? []
                            if nations.indices.contains(frame.topNation) { return Names.color(nations[frame.topNation].color) }
                            if timeline.nations.indices.contains(frame.topNation) { return Names.color(timeline.nations[frame.topNation].color) }
                            return Theme.seal
                        }()
                        Rectangle().fill(Theme.ink.opacity(0.15)).frame(width: 0.8, height: 13)
                        HStack(spacing: 4) {
                            Circle().fill(topColor).frame(width: 6.5, height: 6.5)
                            Text("\(MapLayers.stateLabel(frame.topName, full: false)) \(frame.topProvinces)州")
                                .font(Theme.caption)
                                .foregroundStyle(Theme.ink2)
                                .monospacedDigit()
                                .lineLimit(1)
                        }
                    }
                }
                .padding(.horizontal, landscape ? 12 : 10)
                .frame(height: barH)
                .glass(RoundedRectangle(cornerRadius: GiltTokens.Radius.hud, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(.giltStandard)

            Spacer(minLength: 6)

            // 右侧统一纸面单胶囊三键工具条：当帧大势 / 历史节点 / 返回当下（零挤压零越界）
            HStack(spacing: 0) {
                Button {
                    GameFeel.shared.tap()
                    showDetails.toggle()
                    model.controller.play.showReplayPlacard = showDetails
                } label: {
                    InkIcon(glyph: .ranking, size: 16, weight: showDetails ? 1.95 : 1.65, filled: showDetails)
                        .foregroundStyle(showDetails ? Theme.tealInk : Theme.ink)
                        .frame(width: btnW, height: barH).contentShape(Rectangle())
                }
                .buttonStyle(PressStyle()).accessibilityLabel("当帧天下大势")

                Rectangle().fill(Theme.ink.opacity(0.12)).frame(width: 0.7, height: 15)

                Button {
                    GameFeel.shared.tap()
                    withAnimation(Motion.panel) { cinematicMode = true }
                } label: {
                    PhosphorIcon(glyph: .filmSlate, size: 16, weight: .light)
                        .foregroundStyle(Theme.ink)
                        .frame(width: btnW, height: barH).contentShape(Rectangle())
                }
                .buttonStyle(PressStyle()).accessibilityLabel("纯净观影模式")

                Rectangle().fill(Theme.ink.opacity(0.12)).frame(width: 0.7, height: 15)

                Button {
                    GameFeel.shared.tap()
                    model.pauseReplay()
                    showNodes.toggle()
                } label: {
                    InkIcon(glyph: .chronicle, size: 16, weight: showNodes ? 1.95 : 1.65, filled: showNodes)
                        .foregroundStyle(showNodes ? Theme.tealInk : Theme.ink)
                        .frame(width: btnW, height: barH).contentShape(Rectangle())
                }
                .buttonStyle(PressStyle()).accessibilityLabel("历史节点")

                Rectangle().fill(Theme.ink.opacity(0.12)).frame(width: 0.7, height: 15)

                Button {
                    GameFeel.shared.tap()
                    showNodes = false
                    showDetails = false
                    confirmRollback = nil
                    model.exitReplay(resumeIfPlaying: true)
                } label: {
                    InkIcon(glyph: .retreat, size: 16, weight: 1.85, accent: Theme.tealInk.opacity(0.28))
                        .foregroundStyle(Theme.tealInk)
                        .frame(width: btnW, height: barH).contentShape(Rectangle())
                }
                .buttonStyle(PressStyle()).accessibilityLabel("返回当下")
            }
            .padding(.horizontal, 4)
            .frame(height: barH)
            .glass(RoundedRectangle(cornerRadius: GiltTokens.Radius.hud, style: .continuous))
        }
        .padding(.horizontal, 12).padding(.top, landscape ? 3 : 4)
    }

    // MARK: - 底栏（与 GameView.bottomBar 1:1 统一：拖动时浮出纪年预览 + 34pt 大事横幅 + 双 54pt 胶囊坞）

    private func bottomBar(timeline: ReplayTimelineData, idx: Int, frame: ReplayTimelineData.Frame, nearCP: WorldCheckpoint?, multiFrame: Bool) -> some View {
        VStack(spacing: Theme.Control.gap) {
            // 拖动时间轴时的即时纪年预览浮签
            if scrubIndex != nil {
                HStack(spacing: 7) {
                    KindSeal(kind: .of(frame.kind), size: 18)
                    Text(frame.dateText).font(Theme.label).foregroundStyle(Theme.tealInk).monospacedDigit()
                    Text("· \(frame.headline)").font(Theme.caption).foregroundStyle(Theme.ink).lineLimit(1)
                }
                .padding(.horizontal, 12).frame(height: 30)
                .glass(RoundedRectangle(cornerRadius: GiltTokens.Radius.note, style: .continuous))
                .transition(GiltTransitions.toastBanner())
            }

            // 快捷史变与回溯浮条（独立于大事横幅，确保竖屏大事文字始终完整清晰不挤压错乱）
            if scrubIndex == nil, (model.cachedReplayMajorIndices.count > 1 || nearCP != nil) {
                let hasPrevMajor = model.cachedReplayMajorIndices.contains { $0 < idx }
                let hasNextMajor = model.cachedReplayMajorIndices.contains { $0 > idx }
                HStack(spacing: Theme.Control.gap) {
                    if model.cachedReplayMajorIndices.count > 1 {
                        HStack(spacing: 4) {
                            Button { model.jumpReplayMajor(forward: false) } label: {
                                HStack(spacing: 3) {
                                    InkIcon(glyph: .stepBack, size: 11, weight: 1.8)
                                    Text("上一史变").font(Theme.caption)
                                }
                                .foregroundStyle(hasPrevMajor ? Theme.ink : Theme.ink2.opacity(0.36))
                                .padding(.horizontal, 10).frame(minHeight: 44)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.giltStandard).disabled(!hasPrevMajor)

                            Rectangle().fill(Theme.ink.opacity(0.14)).frame(width: 0.8, height: 13)

                            Button { model.jumpReplayMajor(forward: true) } label: {
                                HStack(spacing: 3) {
                                    Text("下一史变").font(Theme.caption)
                                    InkIcon(glyph: .stepForward, size: 11, weight: 1.8)
                                }
                                .foregroundStyle(hasNextMajor ? Theme.ink : Theme.ink2.opacity(0.36))
                                .padding(.horizontal, 10).frame(minHeight: 44)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.giltStandard).disabled(!hasNextMajor)
                        }
                        .glass(RoundedRectangle(cornerRadius: GiltTokens.Radius.hud, style: .continuous))
                    }

                    Spacer(minLength: 4)

                    if let nearCP {
                        Button {
                            model.pauseReplay()
                            confirmRollback = nearCP
                        } label: {
                            HStack(spacing: 5) {
                                InkIcon(glyph: .replay, size: 12, weight: 1.8)
                                Text("回溯此年").font(Theme.caption)
                            }
                            .foregroundStyle(Theme.jade)
                            .padding(.horizontal, 12).frame(minHeight: 44)
                            .glass(RoundedRectangle(cornerRadius: GiltTokens.Radius.hud, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.hud, style: .continuous).strokeBorder(Theme.jade.opacity(0.38), lineWidth: 0.85))
                        }
                        .buttonStyle(.giltStandard)
                    }
                }
                .frame(maxWidth: landscape ? 560 : .infinity)
            }

            // 第一层：与主界面 EventTicker 1:1 等高（34pt）的纯净大事横幅胶囊（仅保留印章、完整标题、帧序与定位，绝不挤坏文字）
            HStack(spacing: 8) {
                Button {
                    GameFeel.shared.tap()
                    if frame.province >= 0, let m = model.map, m.meta.provinces.indices.contains(frame.province) {
                        let pr = m.meta.provinces[frame.province]
                        model.controller.showPlace(x: Double(pr.x), y: Double(pr.y))
                    } else {
                        model.pauseReplay()
                        showNodes = true
                    }
                } label: {
                    HStack(spacing: 8) {
                        KindSeal(kind: .of(frame.kind), size: 20)
                        Text(frame.headline)
                            .font(Theme.label)
                            .foregroundStyle(Theme.ink)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .layoutPriority(1)
                        Spacer(minLength: 4)
                        Text("\(idx + 1)/\(timeline.frames.count)")
                            .font(Theme.caption)
                            .foregroundStyle(Theme.ink2)
                            .monospacedDigit()
                            .fixedSize()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())

                Button {
                    GameFeel.shared.tap()
                    if frame.province >= 0, let m = model.map, m.meta.provinces.indices.contains(frame.province) {
                        let pr = m.meta.provinces[frame.province]
                        model.controller.showPlace(x: Double(pr.x), y: Double(pr.y))
                    } else {
                        model.controller.unrollRequest = UUID()
                    }
                } label: {
                    InkIcon(glyph: .locate, size: 14, weight: 1.8)
                        .foregroundStyle(Theme.ink2)
                        .frame(width: 28, height: 28)
                        .background(Theme.ink.opacity(0.06), in: Circle())
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel("定位大事发生地")
            }
            .padding(.leading, 8).padding(.trailing, 7).frame(height: 34)
            .frame(maxWidth: landscape ? 560 : .infinity)
            .glass(RoundedRectangle(cornerRadius: GiltTokens.Radius.hud, style: .continuous))

            // 第二层：与 GameView.bottomBar 完全同构的左右双 54pt 胶囊坞
            HStack(spacing: Theme.Control.gap) {
                // 左侧 54pt 进度与步进胶囊坞（对应主界面左侧五页签坞）
                HStack(spacing: 6) {
                    dockButton(active: false, enabled: multiFrame && idx > 0) {
                        model.stepReplay(-1)
                    } content: {
                        InkIcon(glyph: .stepBack, size: 15, weight: 1.8)
                    }
                    .accessibilityLabel("上一帧")

                    if multiFrame {
                        ReplayTimelineTrack(
                            frameCount: timeline.frames.count,
                            majorIndices: model.cachedReplayMajorIndices,
                            index: idx,
                            tint: model.replayReversing ? Theme.jade : Theme.commandSurface,
                            onPause: { model.pauseReplay() },
                            onScrub: { target in
                                scrubIndex = target
                                model.seekReplay(to: target, animated: false, scrubbing: true)
                            },
                            onCommit: { target in
                                scrubIndex = nil
                                model.seekReplay(to: target, animated: false, scrubbing: false)
                            }
                        )
                    } else {
                        Button {
                            GameFeel.shared.tap()
                            model.exitReplay()
                            model.play()
                            model.notice = "已恢复推演，每 30 天及大事自动留存山河回放帧"
                        } label: {
                            HStack(spacing: 5) {
                                InkIcon(glyph: .play, size: 13, weight: 1.85)
                                Text("返回推演并自动录制历史帧").font(Theme.label).lineLimit(1)
                            }
                            .foregroundStyle(Theme.tealInk)
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .background(Theme.mark, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous).stroke(Theme.goldRim, lineWidth: 0.8))
                        }
                        .buttonStyle(.giltStandard)
                    }

                    dockButton(active: false, enabled: multiFrame && idx < timeline.frames.count - 1) {
                        model.stepReplay(1)
                    } content: {
                        InkIcon(glyph: .stepForward, size: 15, weight: 1.8)
                    }
                    .accessibilityLabel("下一帧")

                    let revActive = model.replayPlaying && model.replayReversing
                    dockButton(active: revActive, tint: Theme.jade, activeForeground: Theme.onSemanticFill, enabled: multiFrame) {
                        model.toggleReplayPlay(reverse: true)
                    } content: {
                        InkIcon(glyph: revActive ? .pause : .rewind, size: 14, weight: 1.8)
                    }
                    .accessibilityLabel("倒放")
                }
                .padding(.horizontal, 10)
                .frame(maxWidth: landscape ? 440 : .infinity)
                .frame(height: Theme.Control.dockHeight)
                .glass(RoundedRectangle(cornerRadius: GiltTokens.Radius.hud, style: .continuous))

                // 右侧 54pt 倍速与朱印播放坞（与 GameView.transport 100% 同构同尺寸）
                replayTransport(multiFrame: multiFrame)
                    .padding(.horizontal, 5)
                    .frame(height: Theme.Control.dockHeight)
                    .glass(RoundedRectangle(cornerRadius: GiltTokens.Radius.hud, style: .continuous))
            }
        }
        .padding(.horizontal, Theme.Control.screenInset).padding(.bottom, 6)
    }

    private func replayTransport(multiFrame: Bool) -> some View {
        let sealSize: CGFloat = Theme.Control.sealButtonSize
        return HStack(spacing: 4) {
            Button {
                model.cycleReplaySpeed()
            } label: {
                Text(model.replaySpeedText)
                    .font(Theme.body)
                    .foregroundStyle(model.replaySpeed != 1 ? Theme.tealInk : Theme.ink)
                    .monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.8)
                    .frame(minWidth: 44, maxWidth: 48, minHeight: sealSize, maxHeight: sealSize)
                    .background(model.replaySpeed != 1 ? Theme.mark : Color.clear, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                    .contentShape(Rectangle())
                    .contentTransition(.numericText())
                    .animation(GiltMotion.stepperRoll, value: model.replaySpeed)
            }
            .buttonStyle(.giltStandard)

            PlaySealButton(playing: model.replayPlaying && !model.replayReversing, size: sealSize) {
                GameFeel.shared.tap()
                model.toggleReplayPlay(reverse: false)
            }
            .opacity(multiFrame ? 1 : 0.55)
            .sensoryFeedback(.impact(weight: .light), trigger: model.replayPlaying)
        }
    }

    /// 当帧天下大势与列强兴衰对比悬浮小笺（点击任意列强飞往其当帧疆域重心，支持按住比对开局、大事追焦与循环回放）
    @ViewBuilder
    private func frameDetailCard(timeline: ReplayTimelineData, idx: Int, frame: ReplayTimelineData.Frame) -> some View {
        let nations = model.controller.world?.meta.nations ?? model.map?.meta.nations ?? []
        let totalProvinces = max(1, timeline.provinceCount)
        let powers: [(nation: Int, count: Int)] = {
            if !model.cachedReplayTopPowers.isEmpty {
                return Array(model.cachedReplayTopPowers.prefix(6))
            }
            if let slices = frame.topPowers, !slices.isEmpty {
                return slices.prefix(6).map { ($0.i, $0.p) }
            }
            return frame.topNation >= 0 ? [(frame.topNation, frame.topProvinces)] : []
        }()
        let maxCount = max(1, powers.first?.count ?? 1)
        let aliveDelta = frame.aliveCount - max(1, model.cachedReplayStartAlive)
        let aliveDeltaText = aliveDelta == 0 ? "与开局同" : (aliveDelta > 0 ? "较开局 +\(aliveDelta)国" : "较开局 \(aliveDelta)国")

        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                ArtEmblem(image: BundleArt.compassRose, size: 24, fallback: .views)
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.replayComparingOpening ? "开局初年疆域对照" : "当帧天下大势")
                        .font(Theme.body).foregroundStyle(Theme.ink).lineLimit(1)
                    Text("存世 \(frame.aliveCount) 国（\(aliveDeltaText)）· 易主 \(model.cachedReplayChangedProvinces) 州")
                        .font(Theme.caption).foregroundStyle(Theme.ink2).monospacedDigit().lineLimit(1).minimumScaleFactor(0.84)
                }
                Spacer(minLength: 4)
                CardCloseButton {
                    showDetails = false
                    model.controller.play.showReplayPlacard = false
                }
            }

            // 统一同心圆角三等分工具槽（与全站 ChipPicker 同款外槽与 10pt 内圆角，严格齐平）
            let barOuter = RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous)
            let barInner = RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous)
            HStack(spacing: 4) {
                Text(model.replayComparingOpening ? "还原当帧" : "按住比初年")
                    .font(Theme.caption)
                    .foregroundStyle(model.replayComparingOpening ? Theme.onSemanticFill : Theme.jade)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(model.replayComparingOpening ? Theme.jade : Theme.folioSurface, in: barInner)
                    .contentShape(barInner)
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { _ in model.previewReplayOpening(true) }
                            .onEnded { _ in model.previewReplayOpening(false) }
                    )

                Button {
                    model.replayAutoFocus.toggle()
                } label: {
                    HStack(spacing: 3) {
                        InkIcon(glyph: .locate, size: 11, weight: 1.8)
                        Text("追焦").font(Theme.caption).lineLimit(1)
                    }
                    .foregroundStyle(model.replayAutoFocus ? Theme.tealInk : Theme.ink)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(model.replayAutoFocus ? Theme.mark : Theme.folioSurface, in: barInner)
                    .overlay(barInner.stroke(model.replayAutoFocus ? Theme.goldRim : Color.clear, lineWidth: 0.8))
                    .contentShape(barInner)
                }
                .buttonStyle(.giltStandard)

                Button {
                    model.replayLoop.toggle()
                } label: {
                    HStack(spacing: 3) {
                        InkIcon(glyph: .refresh, size: 11, weight: 1.8)
                        Text("循环").font(Theme.caption).lineLimit(1)
                    }
                    .foregroundStyle(model.replayLoop ? Theme.tealInk : Theme.ink)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(model.replayLoop ? Theme.mark : Theme.folioSurface, in: barInner)
                    .overlay(barInner.stroke(model.replayLoop ? Theme.goldRim : Color.clear, lineWidth: 0.8))
                    .contentShape(barInner)
                }
                .buttonStyle(.giltStandard)

                Button {
                    replayFXOn.toggle()
                    model.controller.replayShowFX = replayFXOn
                } label: {
                    HStack(spacing: 3) {
                        PhosphorIcon(glyph: .war, size: 11, weight: replayFXOn ? .fill : .light)
                        Text("战火").font(Theme.caption).lineLimit(1)
                    }
                    .foregroundStyle(replayFXOn ? Theme.tealInk : Theme.ink)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(replayFXOn ? Theme.mark : Theme.folioSurface, in: barInner)
                    .overlay(barInner.stroke(replayFXOn ? Theme.goldRim : Color.clear, lineWidth: 0.8))
                    .contentShape(barInner)
                }
                .buttonStyle(.giltStandard)
            }
            .padding(3)
            .background(Theme.wash.opacity(0.72), in: barOuter)
            .overlay(barOuter.stroke(Theme.hairline, lineWidth: 0.8))

            // 8pt 方头刊印列强州郡柱图（DESIGN.md §6 + GiltBarChart 弹性生长）
            if !powers.isEmpty {
                let chartItems: [GiltBarChartItem] = powers.prefix(6).enumerated().map { rank, item in
                    let n = item.nation
                    let rawName: String = {
                        if nations.indices.contains(n), !nations[n].name.isEmpty { return nations[n].name }
                        if timeline.nations.indices.contains(n), !timeline.nations[n].name.isEmpty { return timeline.nations[n].name }
                        return "国\(n + 1)"
                    }()
                    return GiltBarChartItem(
                        id: "\(n)",
                        label: String(MapLayers.stateLabel(rawName, full: false).prefix(3)),
                        value: Double(item.count),
                        displayValue: "\(item.count)",
                        highlighted: rank == 0
                    )
                }
                GiltBarChart(items: chartItems, chartHeight: 72) { picked in
                    if let nationIdx = Int(picked.id) {
                        model.focusReplayNation(nationIdx)
                    }
                }
            }

            Divider2()

            VStack(spacing: 6) {
                ForEach(Array(powers.enumerated()), id: \.element.nation) { rank, item in
                    let n = item.nation
                    let count = item.count
                    let name: String = {
                        if nations.indices.contains(n), !nations[n].name.isEmpty { return nations[n].name }
                        if timeline.nations.indices.contains(n), !timeline.nations[n].name.isEmpty { return timeline.nations[n].name }
                        return "列国\(n + 1)"
                    }()
                    let color: Color = {
                        if nations.indices.contains(n) { return Names.color(nations[n].color) }
                        if timeline.nations.indices.contains(n) { return Names.color(timeline.nations[n].color) }
                        return Theme.seal
                    }()
                    let startCount = model.cachedReplayStartCounts[n] ?? 0
                    let delta = count - startCount
                    let safeTotalProvs = max(1, totalProvinces)
                    let share = Int((Double(count) / Double(safeTotalProvs) * 100).rounded())

                    Button {
                        GameFeel.shared.tap()
                        model.focusReplayNation(n)
                    } label: {
                        VStack(spacing: 3) {
                            HStack(spacing: 6) {
                                Text("\(rank + 1)")
                                    .font(Theme.caption).foregroundStyle(rank < 3 ? Theme.tealInk : Theme.ink2)
                                    .monospacedDigit()
                                    .frame(width: 14, alignment: .trailing)
                                Circle().fill(color).frame(width: 7.5, height: 7.5)
                                Text(MapLayers.stateLabel(name, full: false))
                                    .font(Theme.label).foregroundStyle(Theme.ink)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                    .layoutPriority(1)
                                Spacer(minLength: 6)
                                if startCount == 0 && idx > 0 {
                                    Text("新+\(count)")
                                        .font(Theme.caption).foregroundStyle(Theme.jade).monospacedDigit().fixedSize()
                                } else if delta != 0 {
                                    Text(delta > 0 ? "+\(delta)" : "\(delta)")
                                        .font(Theme.caption).foregroundStyle(delta > 0 ? Theme.jade : Theme.seal).monospacedDigit().fixedSize()
                                }
                                Text("\(count)州 · \(share)%")
                                    .font(Theme.caption).foregroundStyle(Theme.ink2).monospacedDigit().fixedSize()
                            }
                            InkBar(fraction: Double(count) / Double(max(1, maxCount)), color: color.opacity(0.84), height: 3.5)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.giltRow)
                }
            }
            .animation(.easeOut(duration: 0.26), value: idx)
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .frame(width: min(324, max(240, DisplayScreenMetrics.bounds.width - Theme.Control.screenInset * 2)))
        .glass(RoundedRectangle(cornerRadius: GiltTokens.Radius.hud, style: .continuous))
    }

    private func dockButton(active: Bool, tint: Color = Theme.commandSurface, activeForeground: Color = Theme.onAccent, enabled: Bool = true, action: @escaping () -> Void, @ViewBuilder content: () -> some View) -> some View {
        Button {
            action()
        } label: {
            content()
                .foregroundStyle(active ? activeForeground : Theme.ink)
                .frame(width: 36, height: 36)
                .background(active ? tint : Theme.folioSurface.opacity(0.92), in: RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous).strokeBorder(active ? Color.clear : Theme.hairline, lineWidth: 0.8))
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.giltStandard)
        .opacity(enabled ? 1 : 0.42)
    }

    /// 横屏右侧悬浮奏折面板（内嵌顶部关闭栏，彻底告别悬空挂在边框外的丑陋圆钮）
    @ViewBuilder
    private func landscapeNodesPage(timeline: ReplayTimelineData) -> some View {
        GeometryReader { geo in
            let panelW = min(430, max(320, geo.size.width * 0.44))
            let shape = RoundedRectangle(cornerRadius: GiltTokens.Radius.sheet, style: .continuous)
            HStack(spacing: 0) {
                Spacer(minLength: 0)
                ReplayNodesSheet(model: model, timeline: timeline, onPickFrame: { i in
                    showNodes = false
                    model.seekReplay(to: i, focusEvent: true, animated: true, scrubbing: false)
                }, onRollback: { cp in
                    showNodes = false
                    withAnimation(Motion.panel) { confirmRollback = cp }
                })
                .environment(\.inSidePanel, true)
                .environment(\.hasBackBar, true)
                .safeAreaInset(edge: .top, spacing: 0) {
                    VStack(spacing: 0) {
                        HStack {
                            Text("历史节点").font(Theme.body).foregroundStyle(Theme.ink2)
                            Spacer()
                            CardCloseButton { withAnimation(Motion.panel) { showNodes = false } }
                        }
                        .padding(.horizontal, 14).frame(height: 44)
                        .background(Theme.paper.opacity(0.96))
                        Rectangle().fill(Theme.ink.opacity(0.10)).frame(height: 0.7)
                    }
                }
                .font(Theme.section)
                .frame(width: panelW)
                .frame(maxHeight: .infinity)
                .background(MemorialPaper(rules: true, fullBleed: false))
                .clipShape(shape)
                .overlay(shape.stroke(Theme.ink.opacity(0.18), lineWidth: 0.85).allowsHitTesting(false))
                .shadow(color: Theme.shadowLift, radius: 16, x: -3, y: 3)
                .padding(.trailing, 8).padding(.vertical, 8)
            }
        }
        .transition(.move(edge: .trailing).combined(with: .opacity))
    }

    @ViewBuilder
    private func rollbackConfirmCard(_ cp: WorldCheckpoint) -> some View {
        ZStack {
            GiltTokens.Palette.mapScrim.opacity(0.48)
                .ignoresSafeArea()
                .onTapGesture {
                    withAnimation(Motion.panel) { confirmRollback = nil }
                }

            VStack(alignment: .leading, spacing: 14) {
                SheetHeader(
                    title: "回到 \(cp.dateText)",
                    subtitle: "存世 \(cp.aliveCount) 国 · 重新演绎此后天下大势",
                    seal: "溯",
                    showGrabber: false
                )
                Text((cp.legacy == true ? "旧版节点仅能核对种子与州数，请确认来源。 " : "") +
                     "从第 \(cp.day) 日另存分支。节点占用 \(StorageInventory.format(cp.bytes ?? 0))，另需保存当前进度。原世界收入卷宗，节点保留。")
                    .font(Theme.body).foregroundStyle(Theme.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, Theme.Layout.sectionInset)
                VStack(spacing: 10) {
                    GiltHoldConfirmButton(
                        title: "长按另存分支",
                        detail: "从 \(cp.dateText) 开始推演，原进度保留",
                        destructive: false
                    ) {
                        confirmRollback = nil
                        Task { await model.rollbackToCheckpoint(cp) }
                    }
                    Button {
                        withAnimation(GiltMotion.modalDismiss) { confirmRollback = nil }
                    } label: {
                        SecondaryLabel(title: "取消", symbol: "xmark")
                    }
                    .buttonStyle(.giltStandard)
                }
                .padding(.horizontal, Theme.Layout.sectionInset)
                .padding(.bottom, 18)
            }
            .frame(maxWidth: 380)
            .background(GiltTokens.Palette.surfaceRaised, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.card, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: GiltTokens.Radius.card, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: GiltTokens.Radius.card, style: .continuous)
                    .strokeBorder(GiltTokens.Palette.cardTopRim, lineWidth: 1)
            )
            .shadow(color: Theme.shadowLift, radius: 20, y: 8)
            .padding(.horizontal, 28)
        }
    }
}

/// 单通 `Canvas` 高性能宣纸墨轨时间轴：零 `ForEach` 视图节点开销，120Hz 丝滑拖拽。
private struct ReplayTimelineTrack: View {
    let frameCount: Int
    let majorIndices: [Int]
    let index: Int
    let tint: Color
    let onPause: () -> Void
    let onScrub: (Int) -> Void
    let onCommit: (Int) -> Void
    @State private var dragging = false
    @State private var lastTarget = -1

    private var fraction: Double {
        let span = max(1, frameCount - 1)
        return min(1, max(0, Double(index) / Double(span)))
    }

    var body: some View {
        GeometryReader { g in
            let width = max(g.size.width, 1)
            let thumb: CGFloat = 16
            let trackH: CGFloat = dragging ? 6 : 4.5
            let span = CGFloat(max(1, frameCount - 1))
            let x = (width - thumb) * CGFloat(fraction)

            Canvas { ctx, size in
                let midY = size.height / 2
                let bgRect = CGRect(x: 0, y: midY - trackH / 2, width: size.width, height: trackH)
                ctx.fill(Path(roundedRect: bgRect, cornerRadius: trackH / 2), with: .color(Theme.ink.opacity(0.13)))

                let fillW = min(size.width, max(trackH, x + thumb / 2))
                let fgRect = CGRect(x: 0, y: midY - trackH / 2, width: fillW, height: trackH)
                ctx.fill(Path(roundedRect: fgRect, cornerRadius: trackH / 2), with: .color(tint))

                // 重大转折节点珠（单次 Canvas 批量绘制，零子视图开销）
                let maxDots = 36
                let step = max(1, majorIndices.count / maxDots)
                for k in stride(from: 0, to: majorIndices.count, by: step) {
                    let mi = majorIndices[k]
                    let dotX = (size.width - thumb) * (CGFloat(mi) / span) + thumb / 2
                    let dotRect = CGRect(x: dotX - 2.3, y: midY - 2.3, width: 4.6, height: 4.6)
                    let dotPath = Path(ellipseIn: dotRect)
                    ctx.fill(dotPath, with: .color(mi <= index ? Theme.paper2 : Theme.ink.opacity(0.36)))
                }

                // 滑珠光晕与本体
                let cx = x + thumb / 2
                if dragging {
                    let halo = CGRect(x: cx - 13, y: midY - 13, width: 26, height: 26)
                    ctx.fill(Path(ellipseIn: halo), with: .color(tint.opacity(0.22)))
                }
                let r: CGFloat = dragging ? 9.2 : 8.0
                let thumbRect = CGRect(x: cx - r, y: midY - r, width: r * 2, height: r * 2)
                let thumbPath = Path(ellipseIn: thumbRect)
                ctx.fill(thumbPath, with: .color(tint))
                ctx.stroke(thumbPath, with: .color(Theme.paper2), lineWidth: 2.0)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        if !dragging {
                            dragging = true
                            lastTarget = index
                            onPause()
                        }
                        let target = targetIndex(at: drag.location.x, width: width)
                        if target != lastTarget {
                            lastTarget = target
                            onScrub(target)
                        }
                    }
                    .onEnded { drag in
                        let target = targetIndex(at: drag.location.x, width: width)
                        dragging = false
                        lastTarget = -1
                        GameFeel.shared.tap()
                        onCommit(target)
                    }
            )
        }
        .frame(height: 44)
    }

    private func targetIndex(at locationX: CGFloat, width: CGFloat) -> Int {
        let maxIdx = max(0, frameCount - 1)
        guard width > 0, maxIdx > 0 else { return 0 }
        let t = min(1, max(0, Double(locationX / width)))
        return Int((t * Double(maxIdx)).rounded())
    }
}

/// 历史回放节点目录与可回溯存档列表（原生奏折面板）
private struct ReplayNodesSheet: View {
    @ObservedObject var model: GameModel
    let timeline: ReplayTimelineData
    let onPickFrame: (Int) -> Void
    let onRollback: (WorldCheckpoint) -> Void
    @State private var tab = "nodes"

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                SheetHeader(title: "历史节点", subtitle: "共 \(timeline.frames.count) 帧版图记录 · \(model.checkpoints.count) 个可回溯节点", seal: "溯")
                ChipPicker(items: [
                    ("nodes", "全部"),
                    ("major", "转折"),
                    ("war", "兵戈"),
                    ("politics", "兴替"),
                    ("checkpoints", "续推")
                ], selection: $tab)
                    .padding(.horizontal, Theme.Layout.pageInset)

                if tab == "checkpoints" {
                    Group2 {
                        Row(label: "分支 \(model.checkpointBranch.uuidString.prefix(6))",
                            value: StorageInventory.format(model.checkpoints.reduce(Int64(0)) { $0 + ($1.bytes ?? 0) }))
                        Text("约每两年保留一次，最多 14 个节点，始终保留开局。")
                            .font(Theme.caption).foregroundStyle(Theme.ink2).padding(.horizontal, 16)
                        if !model.legacyCheckpoints.isEmpty {
                            DisclosureGroup("旧版同种子节点 · 需核对来源") {
                                ForEach(model.legacyCheckpoints) { old in
                                    Button { onRollback(old) } label: {
                                        Text("旧版 · " + old.dateText + " · " + StorageInventory.format(old.bytes ?? 0))
                                            .font(Theme.label).frame(maxWidth: .infinity, minHeight: 44)
                                    }.buttonStyle(.giltSubtle)
                                }
                            }.font(Theme.label).padding(.horizontal, 16)
                        }
                        if model.checkpoints.isEmpty {
                            Row(label: "回溯节点", value: "推演满两年或开局后自动留存可续推节点")
                        }
                        ForEach(Array(model.checkpoints.reversed().enumerated()), id: \.element.id) { i, cp in
                            Button { onRollback(cp) } label: {
                                HStack(spacing: 10) {
                                    ArtEmblem(image: BundleArt.sealReplay, size: 28, fallback: .replay)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(cp.dateText).font(Theme.section).foregroundStyle(Theme.ink)
                                        Text("存世 \(cp.aliveCount) 国 · 点击从此节点重新推演").font(Theme.caption).foregroundStyle(Theme.ink2)
                                    }
                                    Spacer()
                                    Text("回到此处").font(Theme.label).foregroundStyle(Theme.jade)
                                }
                                .padding(.horizontal, 16).padding(.vertical, 11).contentShape(Rectangle())
                            }
                            .buttonStyle(.giltRow)
                            if i < model.checkpoints.count - 1 { Divider2() }
                        }
                    }
                    .padding(.horizontal, 16)
                } else {
                    let list = Array(timeline.frames.indices.filter { idx in
                        let f = timeline.frames[idx]
                        switch tab {
                        case "major": return f.major
                        case "war": return ["war", "peace", "capture"].contains(f.kind)
                        case "politics": return ["politics", "uprising", "restoration", "extinction", "capital", "house", "marriage"].contains(f.kind)
                        default: return true
                        }
                    }.reversed())
                    Group2 {
                        if list.isEmpty {
                            Row(label: "筛选结果", value: "该类别下暂无历史节点")
                        }
                        ForEach(Array(list.enumerated()), id: \.element) { pos, i in
                            let f = timeline.frames[i]
                            let active = i == model.replayIndex
                            Button { onPickFrame(i) } label: {
                                HStack(alignment: .top, spacing: 10) {
                                    KindSeal(kind: .of(f.kind), size: 20).padding(.top, 2)
                                    VStack(alignment: .leading, spacing: 3) {
                                        HStack(spacing: 6) {
                                            Text(f.dateText).font(Theme.label).foregroundStyle(active ? Theme.tealInk : Theme.ink2).monospacedDigit()
                                            Text("· \(f.aliveCount) 国").font(Theme.caption).foregroundStyle(Theme.ink2)
                                            if !f.topName.isEmpty {
                                                Text("· 首强 \(MapLayers.stateLabel(f.topName, full: false)) \(f.topProvinces)州")
                                                    .font(Theme.caption).foregroundStyle(Theme.ink2).lineLimit(1)
                                            }
                                            if active { PaperTag(text: "当前", color: Theme.tealInk) }
                                        }
                                        Text(f.headline).font(Theme.body).foregroundStyle(Theme.ink).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                                    }
                                    Spacer(minLength: 4)
                                    InkIcon(glyph: .chevronRight, size: 13, weight: 1.65).foregroundStyle(Theme.ink2)
                                }
                                .padding(.horizontal, 14).padding(.vertical, 10)
                                .background(active ? Theme.mark : Color.clear)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.giltRow)
                            if pos < list.count - 1 { Divider2() }
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
            .padding(.bottom, 24)
        }
    }
}
