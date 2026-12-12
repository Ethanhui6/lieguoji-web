import Foundation
import LieguojiCore

/// 与 App/WorldSetupState.swift 一起编译。覆盖升降档、滑杆边界、过期输入与异步回写。
@main
struct WorldSetupProbe {
    static func main() {
        var samples = 0
        for tier in MapResolutionTier.allCases {
            for preset in tier.scalePresets {
                let scale = WorldSetupScale(tier: tier, nations: preset.nations, provinces: preset.provinces)
                precondition(scale.preset?.id == preset.id)
                precondition(scale.nations == preset.nations && scale.provinces == preset.provinces)
            }
            for n in -3...100 {
                for p in [-10, 0, 2, n - 1, n, n + 1, 60, 480, 960, 1600, 3200, 5000] {
                    let adjusted = WorldSetupScale(tier: tier, nations: n, provinces: p)
                    precondition((2...tier.maxNations).contains(adjusted.nations))
                    precondition((adjusted.nations...tier.maxProvinces).contains(adjusted.provinces))
                    let second = WorldSetupScale(tier: tier, nations: adjusted.nations, provinces: adjusted.provinces)
                    precondition(adjusted == second)
                    samples += 1
                }
            }
        }
        let current = WorldSetupScale(tier: .ultra120K, nations: 8, provinces: 80)
        precondition(current.nations == 8 && current.provinces == 80 && current.preset == nil)
        let small = WorldSetupScale(tier: .standard20K, nations: 80, provinces: 2600)
        precondition(small.nations == 24 && small.provinces == 480)
        var gate = WorldSetupMeshSelection()
        let old = gate.request(.ultra120K, loaded: .standard20K)!
        precondition(gate.request(.ultra120K, loaded: .standard20K) == nil)
        precondition(gate.request(.standard20K, loaded: .standard20K) == nil)
        precondition(!gate.finish(old, current: .standard20K, actual: .ultra120K))
        let first = gate.request(.ultra120K, loaded: .standard20K)!
        let last = gate.request(.high60K, loaded: .standard20K)!
        precondition(!gate.finish(first, current: .high60K, actual: .ultra120K))
        precondition(gate.finish(last, current: .high60K, actual: .high60K))
        let fallback = gate.request(.ultra120K, loaded: .high60K)!
        precondition(!gate.finish(fallback, current: .ultra120K, actual: .standard20K))
        let cancelled = gate.request(.ultra120K, loaded: .high60K)!
        gate.cancel()
        precondition(!gate.finish(cancelled, current: .ultra120K, actual: .ultra120K))
        func request(_ mode: PreviewWorld.PreviewMode, _ nations: Int, rain: Double = 80) -> WorldSetupPreviewRequest {
            WorldSetupPreviewRequest(revision: 1, scale: WorldSetupScale(tier: .standard20K, nations: nations, provinces: 140),
                                     seed: "587420", template: "continents",
                                     climate: CreationClimateConfig(precipitationInput: rain), mode: mode)
        }
        precondition(request(.relief, 5) == request(.relief, 10))
        precondition(request(.nations, 5) != request(.nations, 10))
        precondition(request(.hydrology, 5) != request(.hydrology, 5, rain: 120))
        print("PASS scale bounds and idempotence \(samples), presets 12, stale mesh and preview revision checks")
    }
}
