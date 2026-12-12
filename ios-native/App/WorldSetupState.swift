import Foundation
import LieguojiCore

/// 新世界的档位只限制合法范围，切换网格不代表玩家同意套用另一份规模预设。
struct WorldSetupScale: Equatable, Sendable {
    let tier: MapResolutionTier
    let nations: Int
    let provinces: Int

    init(tier: MapResolutionTier, nations: Int, provinces: Int) {
        self.tier = tier
        let count = min(tier.maxNations, max(2, nations))
        self.nations = count
        self.provinces = min(tier.maxProvinces, max(count, provinces))
    }

    var preset: MapResolutionTier.ScalePreset? {
        tier.scalePresets.first { $0.nations == nations && $0.provinces == provinces }
    }
}

/// 仅把真正影响当前图层的值放入任务标识。切换图层不改变世界或种子。
struct WorldSetupPreviewRequest: Equatable, Sendable {
    let revision: Int
    let tier: MapResolutionTier
    let seed: String
    let template: String
    let provinces: Int
    let nations: Int
    let climate: CreationClimateConfig
    let mode: PreviewWorld.PreviewMode

    init(revision: Int, scale: WorldSetupScale, seed: String, template: String,
         climate: CreationClimateConfig, mode: PreviewWorld.PreviewMode) {
        self.revision = revision
        self.tier = scale.tier
        self.seed = seed
        self.template = template
        self.provinces = scale.provinces
        self.nations = mode == .nations ? scale.nations : 0
        self.climate = climate
        self.mode = mode
    }
}

/// 关闭旧档位请求时推进代次，即使回到已在内存的 A 档也要让 A → B 中的 B 失效。
struct WorldSetupMeshSelection {
    private(set) var revision = 0
    private(set) var pending: MapResolutionTier?

    mutating func request(_ next: MapResolutionTier, loaded: MapResolutionTier?) -> Int? {
        if next == loaded {
            cancel()
            return nil
        }
        if pending == next { return nil }
        revision &+= 1
        pending = next
        return revision
    }

    mutating func cancel() {
        revision &+= 1
        pending = nil
    }

    mutating func finish(_ request: Int, current: MapResolutionTier, actual: MapResolutionTier?) -> Bool {
        guard revision == request, let pending else { return false }
        self.pending = nil
        return current == pending && actual == pending
    }
}
