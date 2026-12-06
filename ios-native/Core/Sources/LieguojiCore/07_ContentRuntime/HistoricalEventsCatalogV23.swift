import Foundation

/// v23.0.0 / v38.2.3 8 部旗舰历史剧本专属 40 条深度战局/因果链事件（已编译迁出至离线包 `historical_events_v1.lgcp` 按需懒加载）。
extension HistoricalScenarios {

    public static var expansionScenarioEventsV23: [HistoricalEvents.EventSpec] {
        ContentPackRuntime.loadOfficialEventsPack().v23
    }
}
