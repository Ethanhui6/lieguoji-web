import Foundation

/// v39.2.1 兵法天枢 V2 · 模块 40：军事 AI 质量诊断遥测、防乒乓合规计分与确定性哈希指纹引擎（Military AI V2 Diagnostics）。
///
/// 核心职责：
/// 1. **逐国军事智能决策指纹（Deterministic Decision Hash）**：将全套 33 个 V2 模块输出的战役兵法、阶段、角色分配、
///    同步时辰与仲裁指令压缩为单个 64 位 FNV-1a 指纹，确保单元测试可验证 60 日重放逐位 100% 确定性；
/// 2. **反拉锯乒乓与协同合规指标（Anti-Ping-Pong & Quality Scorecard）**：
///    量化追踪零散添油拦截率、预备队保留率、多向同步合击次数、星夜解围次数与诸兵协同均分；
/// 3. **玩家可读战区参谋简报导出（`r.regimes.militaryV2Diagnostics[nationId]`）**：
///    在「AI 战术调试视图」与国家军事页直观展示该国正在运用的兵法剧本、战役阶段、将格与战略评估。
public enum MilitaryAIV2DiagnosticsTelemetry {

    public struct NationMilitaryTelemetry: Equatable, Sendable {
        public let nationId: String
        public let day: Int
        public let playbookId: String
        public let playbookTitle: String
        public let doctrine: MilitaryV2.OperationalDoctrine
        public let phase: MilitaryV2.CampaignPhase
        public let momentumState: OperationalTempoMomentumAI.MomentumState
        public let warAim: WarOutcomeAssessmentAI.StrategicWarAim
        public let seasonalPosture: WinterSeasonalCampaignAI.SeasonalPosture
        public let reserveShareActual: Double
        public let activeTheaterCount: Int
        public let activePocketCount: Int
        public let activeReliefCount: Int
        public let blockedTrickleCount: Int
        public let synchronizedOpsCount: Int
        public let triggeredGambitCount: Int
        public let directivesIssuedCount: Int
        public let directivesExecutedCount: Int
        public let averageCombinedArmsSynergy: Double
        public let spectacleScore: Double
        public let deterministicFingerprint: UInt64
    }

    /// 计算完整的确定性决策哈希并持久化轻量化遥测对象供调试 UI 与自动化测试核验。
    public static func record(
        _ r: JS,
        nationId: String,
        day: Int,
        playbook: HistoricalCampaignPlaybooksAI.ActivePlaybookSelection,
        campaign: CampaignDoctrinePlannerAI.OperationalCampaignPlan,
        topology: FrontlineTopologyAI.TopologyAnalysis,
        allocation: ArmyGroupReserveAI.ForceAllocationPlan,
        encirclement: EncirclementBreakoutAI.EncirclementReport,
        siegeReport: SiegeReliefGarrisonAI.SiegeReliefReport,
        syncReport: MultiCorpsSynchronizationAI.SynchronizationReport,
        gambitReport: CommanderTacticalDoctrineMatrix.GambitMatrixReport,
        combinedArms: CombinedArmsCompositionAI.CombinedArmsReport,
        momentum: OperationalTempoMomentumAI.MomentumAssessment,
        warOutcome: WarOutcomeAssessmentAI.WarOutcomeReport,
        seasonal: WinterSeasonalCampaignAI.SeasonalCampaignPlan,
        spectacle: BattleSpectacleExplainAI.SpectacleSummary,
        finalDirectives: [String: MilitaryV2.TacticalDirective],
        executedCount: Int
    ) -> NationMilitaryTelemetry {
        var h: UInt64 = 14695981039346656037
        func mix(_ s: String) {
            for b in s.utf8 { h ^= UInt64(b); h &*= 1099511628211 }
            h ^= 0x7C; h &*= 1099511628211
        }
        func mixInt(_ v: Int) {
            h ^= UInt64(bitPattern: Int64(v)); h &*= 1099511628211
        }

        mix(nationId)
        mixInt(day)
        mix(playbook.selectedPlaybook.id)
        mix(campaign.doctrine.rawValue)
        mix(campaign.phase.rawValue)
        mix(momentum.state.rawValue)
        mix(warOutcome.overallWarAim.rawValue)
        mix(seasonal.posture.rawValue)
        mixInt(topology.activeFrontCount)
        mixInt(siegeReport.blockedTrickleTargetProvinces.count)
        mixInt(syncReport.operations.count)

        for aid in finalDirectives.keys.sorted(by: Collate.less) {
            if let d = finalDirectives[aid] {
                mix(aid)
                mixInt(d.targetProvinceIdx)
                mix(d.role.rawValue)
                mix(d.sourceModule)
            }
        }

        let tel = NationMilitaryTelemetry(
            nationId: nationId,
            day: day,
            playbookId: playbook.selectedPlaybook.id,
            playbookTitle: playbook.selectedPlaybook.title,
            doctrine: campaign.doctrine,
            phase: campaign.phase,
            momentumState: momentum.state,
            warAim: warOutcome.overallWarAim,
            seasonalPosture: seasonal.posture,
            reserveShareActual: allocation.reserveShareActual,
            activeTheaterCount: topology.activeFrontCount,
            activePocketCount: encirclement.pocketOpportunities.count,
            activeReliefCount: siegeReport.activeReliefTargetProvinces.count,
            blockedTrickleCount: siegeReport.blockedTrickleTargetProvinces.count,
            synchronizedOpsCount: syncReport.operations.count,
            triggeredGambitCount: gambitReport.triggeredGambits.count,
            directivesIssuedCount: finalDirectives.count,
            directivesExecutedCount: executedCount,
            averageCombinedArmsSynergy: combinedArms.averageArmySynergy,
            spectacleScore: spectacle.spectacleScore,
            deterministicFingerprint: h
        )

        if r.regimes.militaryV2Diagnostics.isNull { r.regimes.militaryV2Diagnostics = .object() }
        let o = JS.object()
        o.day = JS(day)
        o.playbookTitle = JS(tel.playbookTitle)
        o.doctrine = JS(tel.doctrine.title)
        o.phase = JS(tel.phase.label)
        o.momentum = JS(tel.momentumState.label)
        o.warAim = JS(tel.warAim.label)
        o.season = JS(tel.seasonalPosture.label)
        o.reservePct = JS(Int((tel.reserveShareActual * 100.0).rounded()))
        o.theaters = JS(tel.activeTheaterCount)
        o.pockets = JS(tel.activePocketCount)
        o.reliefs = JS(tel.activeReliefCount)
        o.blockedTrickles = JS(tel.blockedTrickleCount)
        o.syncOps = JS(tel.synchronizedOpsCount)
        o.gambits = JS(tel.triggeredGambitCount)
        o.spectacleScore = JS(Int(tel.spectacleScore.rounded()))
        o.fingerprint = JS(String(tel.deterministicFingerprint, radix: 16))
        r.regimes.militaryV2Diagnostics[nationId] = o

        return tel
    }
}
