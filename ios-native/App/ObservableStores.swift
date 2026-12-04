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
    var activeEventControl: String = "decide"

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
    var backdrop: GameModel.LaunchingBackdrop? = nil
    var note: String = ""
    var foundingStage: Int = 0
    var launchInFlight: Bool = false
    /// v24.0.0 双阶段入局：地图在后台就绪后允许玩家先细览副本导览，点击「启卷展图」再展开经典生宣墨晕动画。
    var readyToEnter: Bool = false
    var revealStarted: Bool = false
    var autoCountdown: Int = 0
    var briefingPinned: Bool = false

    func reset() {
        backdrop = nil
        note = ""
        foundingStage = 0
        launchInFlight = false
        readyToEnter = false
        revealStarted = false
        autoCountdown = 0
        briefingPinned = false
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
        var id: Int { index }
    }

    var slots: [Int: Slot] = [:]

    func save(slot index: Int, label: String, x: Double, y: Double, scale: Double) {
        guard (0..<4).contains(index), x.isFinite, y.isFinite, scale.isFinite, scale > 0 else { return }
        slots[index] = Slot(index: index, label: label, x: x, y: y, scale: scale)
    }

    func clear(slot index: Int) {
        slots.removeValue(forKey: index)
    }

    func resetAll() {
        slots.removeAll(keepingCapacity: true)
    }
}
