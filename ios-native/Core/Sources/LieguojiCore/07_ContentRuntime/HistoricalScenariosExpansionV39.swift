import Foundation

/// v39.1.2 / v39.1.5 旗舰大资料片（25 → 38 部官方历史剧本，+13 部史诗剧本、+204 国真实地理轮廓与全史实将相名录）
/// 数据由 `asset-pipeline/build-v3912-expansion.mjs` 校验并编译为离线 `ContentPacks/historical_scenarios_v39.json`，
/// 彻底消除超大嵌套 Swift 字面量引发的编译器指数耗时与二进制膨胀。
extension HistoricalScenarios {

    private struct ExpansionPackV39: Codable, Sendable {
        let version: Int
        let scenarios: [HistoricalScenario]
        let briefings: [ScenarioBriefing]
    }

    private static let loadedPackV39: ExpansionPackV39 = {
        guard let url = ContentPackRuntime.resolvePackURL(named: "historical_scenarios_v39.json"),
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(ExpansionPackV39.self, from: data) else {
            return ExpansionPackV39(version: 1, scenarios: [], briefings: [])
        }
        return decoded
    }()

    public static var expansionScenariosV39: [HistoricalScenario] {
        loadedPackV39.scenarios
    }

    public static var expansionBriefingsV39: [ScenarioBriefing] {
        loadedPackV39.briefings
    }
}
