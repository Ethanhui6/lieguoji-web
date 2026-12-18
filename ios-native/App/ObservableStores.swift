import Foundation
import SwiftUI
import Observation
import LieguojiCore

// MARK: - v16.2.0 iOS 17 @Observable 细粒度状态分域（根治 GameModel 76 个 @Published 触发全屏 88 视图重绘风暴）

/// 1. 高频云服遥测与连接链路隔离 Store：
/// RTT 毫秒波动、单帧 KB、重连尝试次数与线路状态仅刷新极小信号胶囊/重连条，绝不触发 GameModel.objectWillChange！
@MainActor
@Observable
final class CloudLinkStore {
    var address: String? = nil
    var transport: String = ""
    var rttMs: Int? = nil
    var frameKB: Double? = nil
    var pushActive: Bool = false
    var reconnecting: Bool = false
    var reconnectAttempt: Int = 0
    var offlineManual: Bool = false
    var connectionDetail: String = ""
    var probingRoutes: Bool = false
    var computeRoutes: [ComputeRouteInfo] = ComputeRouteInfo.builtInRoutes
    var lastRouteSwitchError: String? = nil
    var routeSwitchBusy: Bool = false

    func reset() {
        address = nil
        transport = ""
        rttMs = nil
        frameKB = nil
        pushActive = false
        reconnecting = false
        reconnectAttempt = 0
        connectionDetail = ""
    }
}

/// 2. 顶栏时钟、战火计数与播放速率隔离 Store：
/// 每日跳动只精准刷新日期胶囊与倍速按钮，地图外围 80+ 静态/抽屉视图 0 重绘。
@MainActor
@Observable
final class HUDClockStore {
    var day: Int = 0
    var dateText: String = ""
    var month: Int = 1
    var warCount: Int = 0
    var worldTension: Int = 0
    var weatherZoneCount: Int = 0
    var playing: Bool = false
    var speed: Int = 1
    var activeEventControl: String = "historical"

    func sync(from state: GameState?) {
        guard let state else {
            if day != 0 { day = 0 }
            if !dateText.isEmpty { dateText = "" }
            if warCount != 0 { warCount = 0 }
            if worldTension != 0 { worldTension = 0 }
            if weatherZoneCount != 0 { weatherZoneCount = 0 }
            return
        }
        if day != state.day { day = state.day }
        let nextDate = state.pureDateText
        if dateText != nextDate { dateText = nextDate }
        let nextMonth = max(1, min(12, state.date.month))
        if month != nextMonth { month = nextMonth }
        let nextWars = state.wars.count
        if warCount != nextWars { warCount = nextWars }
        let nextWT = state.worldTension ?? 0
        if worldTension != nextWT { worldTension = nextWT }
        let nextWeather = state.weatherZones?.count ?? 0
        if weatherZoneCount != nextWeather { weatherZoneCount = nextWeather }
    }

    func reset() {
        day = 0
        dateText = ""
        month = 1
        warCount = 0
        worldTension = 0
        weatherZoneCount = 0
        playing = false
    }
}

/// 3. 开局加载状态隔离 Store：
/// 彻底将剧本开卷屏、生成进度与主游戏模型解耦，消除 30Hz TimelineView 建世期空转重绘。
@MainActor
@Observable
final class LaunchStore {
    enum Mode: Equatable {
        case idle
        case generating
        case founding
        case briefing
        case revealing
    }

    var mode: Mode = .idle
    var backdrop: GameModel.LaunchingBackdrop? = nil
    var note: String = ""
    var foundingStage: Int = 0
    /// v38.9.2 / v38.9.3：单一真相源 6 阶段进度、单调启动令牌与档位/起始时间（供取消隔离与慢加载降级提示使用）。
    var activeToken: UInt64 = 0
    var stageIndex: Int = 0
    var stageTotal: Int = CreationProgress.totalStages
    var stageCode: String = ""
    var currentTier: MapResolutionTier = .standard20K
    var startedAt: Date? = nil
    var launchInFlight: Bool = false
    /// v24.0.0 双阶段入局：地图在后台就绪后允许玩家先细览副本导览，点击「启卷展图」再展开经典生宣墨晕动画。
    var readyToEnter: Bool = false
    var ceremony = LaunchCeremony()
    var revealStarted: Bool { ceremony.started }
    var autoCountdown: Int = 0
    var briefingPinned: Bool = false

    func reset(expectedToken: UInt64? = nil) {
        if let expectedToken, activeToken != expectedToken { return }
        mode = .idle
        backdrop = nil
        note = ""
        foundingStage = 0
        stageIndex = 0
        stageTotal = CreationProgress.totalStages
        stageCode = ""
        startedAt = nil
        launchInFlight = false
        readyToEnter = false
        ceremony = LaunchCeremony()
        autoCountdown = 0
        briefingPinned = false
    }
}

/// 子页登记自己的返回动作。即使没有外层返回栏，抽屉边缘手势也应先退回当前分类。
@MainActor
@Observable
final class PanelSubPageStore: Equatable {
    nonisolated static func == (lhs: PanelSubPageStore, rhs: PanelSubPageStore) -> Bool { lhs === rhs }

    @ObservationIgnored private var owner: UUID?
    @ObservationIgnored private var returning = false
    private(set) var panelID: String?
    private(set) var parentTitle = ""
    private(set) var title = ""
    private(set) var onBack: (() -> Void)?
    /// 同名子页重开、切页签或旋转重建时，旧手势不得在新页落下。
    private(set) var gestureID = ""
    var isActive: Bool { onBack != nil }

    /// 根页没有返回手势时，只观察返回动作。登记页码和更新手势标识无需重建抽屉。
    func portraitSubpage(for page: String, hasBack: Bool) -> PanelSubPageStore? {
        guard hasBack || isActive, panelID == page else { return nil }
        return self
    }

    private func resetBackAction() {
        if onBack != nil { onBack = nil }
    }

    func attach(owner: UUID, panelID: String) {
        self.owner = owner
        self.panelID = panelID
        gestureID = ""
        parentTitle = ""
        title = ""
        resetBackAction()
    }

    func set(owner: UUID, parentTitle: String = "", title: String = "", onBack: (() -> Void)? = nil) {
        guard self.owner == owner else { return }
        let token = UUID().uuidString
        gestureID = token
        self.parentTitle = parentTitle
        self.title = title
        returning = false
        guard let onBack else { resetBackAction(); return }
        self.onBack = { [weak self] in
            guard let self, self.owner == owner, self.gestureID == token, !self.returning else { return }
            self.returning = true
            onBack()
        }
    }

    func clear(owner: UUID) {
        guard self.owner == owner else { return }
        self.owner = nil
        panelID = nil
        gestureID = ""
        parentTitle = ""
        title = ""
        resetBackAction()
    }
}

/// 4. 战区镜头书签 Store（v16.2.0 体验升级：一键记录与秒切 4 大核心战区视角）。
@MainActor
@Observable
final class TheaterBookmarkStore {
    struct Slot: Codable, Equatable, Identifiable {
        let index: Int
        var label: String
        var x: Double
        var y: Double
        var scale: Double
        var kind: QuickWheelReach.BookmarkKind = .landPlace
        var unitID: String? = nil
        var province: Int? = nil
        var id: Int { index }

        var record: QuickWheelReach.SavedBookmark {
            .init(slot: index, kind: kind, label: label, x: x, y: y, scale: scale, unitID: unitID, province: province)
        }

        init(index: Int, label: String, x: Double, y: Double, scale: Double,
             kind: QuickWheelReach.BookmarkKind = .landPlace, unitID: String? = nil, province: Int? = nil) {
            self.index = index; self.label = label; self.x = x; self.y = y; self.scale = scale
            self.kind = kind; self.unitID = unitID; self.province = province
        }

        init(from decoder: Decoder) throws {
            let saved = try QuickWheelReach.SavedBookmark(from: decoder)
            self.init(index: saved.slot, label: saved.label, x: saved.x, y: saved.y, scale: saved.scale,
                      kind: saved.kind, unitID: saved.unitID, province: saved.province)
        }
    }

    var slots: [Int: Slot] = [:]

    func save(slot index: Int, label: String, x: Double, y: Double, scale: Double) {
        save(slot: index, kind: .landPlace, label: label, x: x, y: y, scale: scale)
    }

    func save(slot index: Int, kind: QuickWheelReach.BookmarkKind, label: String, x: Double, y: Double,
              scale: Double, unitID: String? = nil, province: Int? = nil) {
        guard (0..<QuickWheelReach.maxBookmarkSlots).contains(index), x.isFinite, y.isFinite, scale.isFinite, scale > 0 else { return }
        slots[index] = Slot(index: index, label: label, x: x, y: y, scale: scale,
                            kind: kind, unitID: unitID, province: province)
    }

    func apply(_ records: [QuickWheelReach.SavedBookmark]) {
        resetAll()
        for record in QuickWheelReach.sanitizeBookmarks(records) {
            save(slot: record.slot, kind: record.kind, label: record.label, x: record.x, y: record.y,
                 scale: record.scale, unitID: record.unitID, province: record.province)
        }
    }

    func exportRecords() -> [QuickWheelReach.SavedBookmark] {
        QuickWheelReach.sanitizeBookmarks(slots.values.map(\.record))
    }

    func clear(slot index: Int) {
        slots.removeValue(forKey: index)
    }

    func resetAll() {
        slots.removeAll(keepingCapacity: true)
    }
}

/// 5. v38.1.2 选中态、RTS 编组与撤回军令隔离 Store（避免点选州郡/军团触发全屏 86 视图重绘）。
@MainActor
@Observable
final class SelectionRTSStore {
    var selectedProvince: Int? = nil
    var selectedArmy: Int? = nil
    var selectedFleet: Int? = nil
    var boxSelecting: Bool = false
    var groupArmiesCount: Int = 0
    var rtsChainMode: Bool = false
    var recentUndoLabel: String? = nil
    var recentUndoOrder: GameModel.RecentMilitaryOrder? = nil
    var rtsControlGroups: [Int: [String]] = [:]

    func reset() {
        selectedProvince = nil
        selectedArmy = nil
        selectedFleet = nil
        boxSelecting = false
        groupArmiesCount = 0
        rtsChainMode = false
        recentUndoLabel = nil
        recentUndoOrder = nil
        rtsControlGroups = [:]
    }
}

/// 6. v38.1.2 顶栏轻提示与战报横幅隔离 Store（只重绘顶栏单个横幅胶囊）。
@MainActor
@Observable
final class BannerToastStore {
    var message: String? = nil
    var isUrgent: Bool = false
    var pendingEventTitle: String? = nil
    var pendingEventCount: Int = 0
    var notice: String? = nil
    var herald: GameModel.Herald? = nil

    func reset() {
        message = nil
        isUrgent = false
        pendingEventTitle = nil
        pendingEventCount = 0
        notice = nil
        herald = nil
    }
}

/// 7. v38.1.2 地图专题视图、图例与战略流光开关隔离 Store（切换海疆/商路/补给线零广播给其他面板）。
@MainActor
@Observable
final class MapOverlayStore {
    var activeModeRaw: String = "state"
    var showStrategicFlows: Bool = false
    var maritimeEnabled: Bool = true
    var encircledArmyCount: Int = 0
    var activeTradeRouteCount: Int = 0
    var legendSpotlightColor: String? = nil
    var viewLegend: [MapViewData.Entry] = []
    var customImages: [GameModel.MapImage] = []
    var customLabels: [GameModel.MapLabel] = []
    var catalog = GameModel.Catalog()
    var previewInputsRevision: Int = 0

    func reset() {
        activeModeRaw = "state"
        encircledArmyCount = 0
        activeTradeRouteCount = 0
        legendSpotlightColor = nil
    }
}

/// 9. v41.9.2 历史大事件与剧本路线隔离 Store（彻底消除事件弹窗/快讯条/路线状态触发 GameModel 全树重绘）。
@MainActor
@Observable
final class EventHUDStore {
    var pendingHistoricalModal: HistoricalEvents.PendingModal? = nil
    var eventRetryGeneration: Int = 0
    var eventModalMinimized: Bool = false
    var expressEventToast: HistoricalEvents.PendingModal? = nil
    var activeHistoricalRoute: String = "historical"
    var activeHistoricalFreedom: String = "dynamic"
}

/// 10. v41.9.2 历史检查点与行宫云端恢复状态隔离 Store（存档抽屉与恢复横幅独立刷新，零连带地图重绘）。
@MainActor
@Observable
final class ArchiveHUDStore {
    var checkpoints: [WorldCheckpoint] = []
    var legacyCheckpoints: [WorldCheckpoint] = []
    var palaceRecovery: PalaceRecovery = PalaceRecovery.initial
}

/// 8. v38.2.6 山河回放隔离 Store（移除 GameModel 9 个 `@Published replay*`，30Hz 回放拖轴仅刷新回放叠层，0 次连带全屏重绘）。
@MainActor
@Observable
final class ReplayHUDStore {
    var active: Bool = false
    var timelineData: ReplayTimelineData? = nil
    var index: Int = 0
    var playing: Bool = false
    var reversing: Bool = false
    var speed: Int = 1
    var loop: Bool = false
    var autoFocus: Bool = false
    var comparingOpening: Bool = false

    func reset() {
        active = false
        timelineData = nil
        index = 0
        playing = false
        reversing = false
        speed = 1
        loop = false
        autoFocus = false
        comparingOpening = false
    }
}
