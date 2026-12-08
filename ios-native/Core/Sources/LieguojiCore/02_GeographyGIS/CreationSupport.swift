import Foundation

/// 跨平台协作取消标记（Wave 1 / v38.9.2）：
/// 使用标准 `NSLock` 以同时兼容 iOS 与 Ubuntu `swift:5.10` 容器；建图主循环每 1,024 步检查一次，摊销开销可忽略。
public final class CancellationFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    public init() {}

    public func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
    }

    public var isCancelled: Bool {
        lock.lock()
        let v = cancelled
        lock.unlock()
        return v || Task.isCancelled
    }

    @inline(__always)
    public func throwIfCancelled() throws {
        if isCancelled { throw CancellationError() }
    }
}

/// 建世 6 阶段真实进度契约（Wave 1 / v38.9.2），同步驱动 UI 文案与进度条，替代全程静态 `"正在生成地形 / 1/4"`。
public struct CreationProgress: Sendable, Equatable {
    public static let totalStages = 6

    public let stageIndex: Int
    public let stageTotal: Int
    public let code: String
    public let note: String

    public init(stageIndex: Int, stageTotal: Int = CreationProgress.totalStages, code: String, note: String) {
        self.stageIndex = stageIndex
        self.stageTotal = stageTotal
        self.code = code
        self.note = note
    }

    public static let loadInputs = CreationProgress(stageIndex: 0, code: "load_inputs", note: "正在载入舆图网格")
    public static let terrain    = CreationProgress(stageIndex: 1, code: "terrain",     note: "正在生成地形与水系")
    public static let partition  = CreationProgress(stageIndex: 2, code: "partition",   note: "正在划定州郡疆域")
    public static let travel     = CreationProgress(stageIndex: 3, code: "travel",      note: "正在构建陆海路网与港口")
    public static let forces     = CreationProgress(stageIndex: 4, code: "forces",      note: "正在部署列国政权与部队")
    public static let layers     = CreationProgress(stageIndex: 5, code: "layers",      note: "正在装配舆图渲染层")
}

/// 显式气候值参数（Wave 1 / v38.9.2），防止并发/取消重开时后台建图覆写全局 `Climate.*` 静态变量。
public struct CreationClimateConfig: Sendable, Equatable {
    public var north: Double
    public var south: Double
    public var precipitationInput: Double
    public var temperatureOffset: Double

    public init(north: Double = 0.9, south: Double = -0.9, precipitationInput: Double = 80.0, temperatureOffset: Double = 0.0) {
        self.north = north
        self.south = south
        self.precipitationInput = precipitationInput
        self.temperatureOffset = temperatureOffset
    }

    public static var currentLegacy: CreationClimateConfig {
        CreationClimateConfig(
            north: Climate.north,
            south: Climate.south,
            precipitationInput: Climate.precipitationInput,
            temperatureOffset: Climate.temperatureOffset
        )
    }
}

/// Wave 2 离线固定权威省界拓扑预留模型（Wave 1 不实现具体编译/直装逻辑）。
public struct PrebakedTopology: Sendable {
    public let scenarioId: String
    public let cellCount: Int
    public let cellProvinces: [Int32]
    public let provinceOwners: [Int16]
    public let provinceNames: [String]
    public let topologyRevision: Int

    public init(
        scenarioId: String,
        cellCount: Int,
        cellProvinces: [Int32],
        provinceOwners: [Int16],
        provinceNames: [String],
        topologyRevision: Int = 1
    ) {
        self.scenarioId = scenarioId
        self.cellCount = cellCount
        self.cellProvinces = cellProvinces
        self.provinceOwners = provinceOwners
        self.provinceNames = provinceNames
        self.topologyRevision = topologyRevision
    }
}

/// Wave 2 离线固定拓扑加载协议预留；Wave 1 默认返回 `nil` 走现有运行时分州路径。
public protocol ScenarioTopologyProvider: Sendable {
    func cellAssignment(for scenarioId: String, cellCount: Int) -> PrebakedTopology?
}

public struct EmptyScenarioTopologyProvider: ScenarioTopologyProvider {
    public init() {}
    public func cellAssignment(for scenarioId: String, cellCount: Int) -> PrebakedTopology? { nil }
}
