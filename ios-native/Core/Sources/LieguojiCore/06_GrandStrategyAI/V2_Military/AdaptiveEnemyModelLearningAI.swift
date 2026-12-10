import Foundation

/// v39.2.1 兵法天枢 V2 · 模块 30：多回合对手习惯建模与见招拆招反适应引擎（Adaptive Enemy Model Learning AI）。
///
/// 核心职责：
/// 让高才能 AI 在持久战争中真正「越打越懂对手」，记住每个敌国的惯用打法并生成针对性反制方案：
/// 1. **逐敌国战术画像在线更新（EMA Online Learning，存于 `r.regimes.enemyModelV2[observerId][enemyId]`）**：
///    - 追踪对手是否偏好侧翼包抄（`flankTendency`）、是否重兵正面死磕要塞（`frontalSiegeTendency`）、
///      是否频繁跨海袭扰（`amphibiousTendency`）、是否大量使用高速机动骑兵/装甲（`mobileHeavyIndex`）；
/// 2. **生成具象化反适应战术修正（Counter-Adaptation Plan）**：
///    - 对手惯打侧翼穿插 → 自动强化左右两翼主防带驻军并把机动预备队前置到翼后；
///    - 对手惯用重兵硬啃要塞 → 自动启动「围魏救赵 + 侧翼断粮」反击其后方空虚点；
///    - 对手惯用骑兵/装甲闪击 → 自动优先筑修反骑防阵并提高 `phalanx + entrench` 覆盖率；
///    - 对手惯于跨海偷家 → 永久把核心商港纳入海防警戒圈！
public enum AdaptiveEnemyModelLearningAI {

    public struct LearnedEnemyFingerprint: Equatable, Sendable {
        public let enemyNationId: String
        public let sampleCount: Int
        /// 敌军攻击翼侧偏好（0.0 = 专打中路，1.0 = 极度偏好两翼包抄）。
        public let flankTendency: Double
        /// 敌军正面强攻坚城偏好（0.0–1.0）。
        public let frontalSiegeTendency: Double
        /// 敌军跨海偷袭活跃度（0.0–1.0）。
        public let amphibiousTendency: Double
        /// 敌军高速机动/装甲依赖度（0.0–1.0）。
        public let mobileHeavyIndex: Double
        /// 推导出的针对性反制标签。
        public let recommendedCounterMeasure: String
    }

    public struct CounterAdaptationReport: Equatable, Sendable {
        public let nationId: String
        public let day: Int
        public let learnedEnemies: [String: LearnedEnemyFingerprint]
        /// 需加强翼侧防卫的权重加成（0.0–0.45）。
        public let extraFlankDefenseWeight: Double
        /// 需加强海港警戒的权重加成（0.0–0.45）。
        public let extraCoastalWatchWeight: Double
        /// 建议对敌发起后勤断粮反制的权重加成（0.0–0.40）。
        public let extraLogisticsRaidWeight: Double
        public let summaryLabel: String
    }

    public static func updateAndAdapt(
        _ r: JS,
        ctx: MilitaryV2.NationBattleContext,
        intel: MilitaryIntelligenceAI.TheaterIntelReport,
        topology: FrontlineTopologyAI.TopologyAnalysis,
        soa: WorldSoA
    ) -> CounterAdaptationReport {
        if r.regimes.enemyModelV2.isNull { r.regimes.enemyModelV2 = .object() }
        if r.regimes.enemyModelV2[ctx.nationId].isNull { r.regimes.enemyModelV2[ctx.nationId] = .object() }
        let store = r.regimes.enemyModelV2[ctx.nationId]

        var learned = [String: LearnedEnemyFingerprint]()
        var maxFlank = 0.0
        var maxAmphib = 0.0
        var maxFrontal = 0.0

        // 汇总本轮观测到的敌军在翼侧 vs 中路的兵力分布
        var wingEnemyTroopsByNation = [Int: (wing: Double, center: Double)]()
        for (pi, fNode) in topology.frontNodes where !fNode.isFriendly {
            let p = ctx.provinces[pi]
            let enIdx = p.controllerIdx
            let tr = intel.cellsByProvince[pi]?.estimatedEnemyTroops ?? p.enemyTroops
            guard tr > 0.0 else { continue }
            var cur = wingEnemyTroopsByNation[enIdx] ?? (0, 0)
            if fNode.wing == .leftWing || fNode.wing == .rightWing || fNode.wing == .deepSalient {
                cur.wing += tr
            } else {
                cur.center += tr
            }
            wingEnemyTroopsByNation[enIdx] = cur
        }

        // 统计各敌国当前正在对我高防要塞发动围攻的次数
        var fortSiegeByEnemy = [Int: Int]()
        for p in ctx.provinces where p.controllerIdx == ctx.nationIdx && p.isUnderSiege && p.defenseLevel >= 3.0 {
            for ea in ctx.enemyArmies where ea.provinceIdx == p.index {
                fortSiegeByEnemy[ea.nationIdx, default: 0] += 1
                break
            }
        }

        for enIdx in ctx.enemyNationIndices.sorted() {
            guard enIdx >= 0 && enIdx < soa.nationCount else { continue }
            let enId = soa.nationIds[enIdx]
            let dos = intel.dossiers[enIdx]

            let prev = store[enId]
            let prevSamples = prev.isNull ? 0 : (prev.samples.safeOptionalInt ?? 0)
            let pFlank = prev.isNull ? 0.45 : (prev.flank.optionalNumber ?? 0.45)
            let pSiege = prev.isNull ? 0.35 : (prev.siege.optionalNumber ?? 0.35)
            let pAmphib = prev.isNull ? 0.15 : (prev.amphib.optionalNumber ?? 0.15)
            let pMobile = prev.isNull ? 0.25 : (prev.mobile.optionalNumber ?? 0.25)

            // 提取当日观测信号（EMA 学习率 0.22，稳定平滑抗抖动）
            let wc = wingEnemyTroopsByNation[enIdx] ?? (1.0, 1.0)
            let obsFlank = MilitaryV2.clamp(wc.wing / max(1.0, wc.wing + wc.center), 0.0, 1.0)
            let obsSiege = MilitaryV2.clamp(Double(fortSiegeByEnemy[enIdx] ?? 0) * 0.45 + (dos?.artilleryShare ?? 0.15), 0.0, 1.0)
            let obsAmphib = dos?.amphibiousStagingIndex ?? 0.0
            let obsMobile = dos?.mobileForceShare ?? 0.20

            let alpha = prevSamples < 3 ? 0.35 : 0.20
            let nFlank = MilitaryV2.lerp(pFlank, obsFlank, alpha)
            let nSiege = MilitaryV2.lerp(pSiege, obsSiege, alpha)
            let nAmphib = MilitaryV2.lerp(pAmphib, obsAmphib, alpha)
            let nMobile = MilitaryV2.lerp(pMobile, obsMobile, alpha)
            let nSamples = prevSamples + 1

            let rec = prev.isNull ? JS.object() : prev
            rec.samples = JS(nSamples)
            rec.flank = JS(nFlank)
            rec.siege = JS(nSiege)
            rec.amphib = JS(nAmphib)
            rec.mobile = JS(nMobile)
            rec.day = JS(ctx.day)
            store[enId] = rec

            let counterLabel: String
            if nAmphib >= 0.45 {
                counterLabel = "强化要港海防与近海拦截"
            } else if nFlank >= 0.62 || nMobile >= 0.36 {
                counterLabel = "加固两翼反骑方阵与翼后预备队"
            } else if nSiege >= 0.55 {
                counterLabel = "固守坚城消耗并遣奇兵断敌后勤"
            } else {
                counterLabel = "常规多线均衡反制"
            }

            learned[enId] = LearnedEnemyFingerprint(
                enemyNationId: enId,
                sampleCount: nSamples,
                flankTendency: nFlank,
                frontalSiegeTendency: nSiege,
                amphibiousTendency: nAmphib,
                mobileHeavyIndex: nMobile,
                recommendedCounterMeasure: counterLabel
            )

            if nFlank > maxFlank { maxFlank = nFlank }
            if nAmphib > maxAmphib { maxAmphib = nAmphib }
            if nSiege > maxFrontal { maxFrontal = nSiege }
        }

        let extraFlank = maxFlank >= 0.58 ? MilitaryV2.clamp((maxFlank - 0.50) * 0.90, 0.0, 0.42) : 0.0
        let extraCoast = maxAmphib >= 0.38 ? MilitaryV2.clamp((maxAmphib - 0.30) * 0.85, 0.0, 0.45) : 0.0
        let extraRaid = maxFrontal >= 0.48 ? MilitaryV2.clamp((maxFrontal - 0.40) * 0.75, 0.0, 0.38) : 0.0
        let topSummary = learned.values.sorted { $0.sampleCount > $1.sampleCount }.first?.recommendedCounterMeasure ?? "常规均衡反制"

        return CounterAdaptationReport(
            nationId: ctx.nationId,
            day: ctx.day,
            learnedEnemies: learned,
            extraFlankDefenseWeight: extraFlank,
            extraCoastalWatchWeight: extraCoast,
            extraLogisticsRaidWeight: extraRaid,
            summaryLabel: topSummary
        )
    }
}
