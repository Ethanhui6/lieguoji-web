import Foundation

/// v39.2.1 兵法天枢 V2 · 模块 36：前卫侦察幕与翼侧警戒屏引擎（Vanguard Recon Screen AI）。
///
/// 核心职责：
/// 还原拿破仑轻骑幕（Cavalry Screen）与现代装甲侦察营（Recon Squadron）的真实前沿职能：
/// 1. **主力行军前卫探路**：在主力步炮集团推进方向两侧的高迷雾敌州前沿，派出轻快偏师卡住视野盲区，大幅提升 `MilitaryIntelligenceAI` 对敌预备队的早期侦察精度；
/// 2. **遮蔽我方集结枢纽（Counter-Recon Denial）**：当主力正在二线枢纽秘密集结准备 H-Hour 总攻或声东击西时，在枢纽与敌军之间部署 1 支警戒前哨防止敌侦察渗透；
/// 3. **战区空白缝隙填补**：扫描前沿连续带中长度 ≥ 2 州的无人空当（敌骑兵最易钻空偷家的走廊），派轻骑巡逻补缝！
public enum VanguardReconScreenAI {

    public struct ScreenPost: Equatable, Sendable {
        public let provinceIdx: Int
        public let provinceId: String
        public let screenPurpose: String
        public let assignedArmyId: String?
        public let priority: Double
    }

    public struct ReconScreenReport: Equatable, Sendable {
        public let nationId: String
        public let day: Int
        public let screenPosts: [ScreenPost]
        public let uncoveredFrontGapCount: Int
        public let directives: [MilitaryV2.TacticalDirective]
    }

    public static func plan(
        ctx: MilitaryV2.NationBattleContext,
        intel: MilitaryIntelligenceAI.TheaterIntelReport,
        topology: FrontlineTopologyAI.TopologyAnalysis,
        fields: BattlefieldPotentialFieldAI.PotentialFields,
        soa: WorldSoA
    ) -> ReconScreenReport {
        var posts = [ScreenPost]()
        var directives = [MilitaryV2.TacticalDirective]()
        var used = Set<String>()
        var gapCount = 0

        // 1. 扫描我方前沿战线中「无野战军驻守且对面 1–2 跳存在低置信度战争迷雾或敌轻骑威胁」的空当州
        let myFront = Array(Set(topology.theaters.flatMap(\.friendlyFrontProvinces))).sorted()
        var gapCandidates = [(pi: Int, score: Double, reason: String)]()

        for pi in myFront where pi >= 0 && pi < ctx.provinces.count {
            let p = ctx.provinces[pi]
            guard p.controllerIdx == ctx.nationIdx && p.friendlyTroops < 350.0 && !p.isUnderSiege else { continue }
            gapCount += 1

            let s = Int(soa.adjOffsets[pi]), e = Int(soa.adjOffsets[pi + 1])
            var adjFogScore = 0.0
            var adjFastEnemy = false
            for edge in s..<e {
                let nb = Int(soa.adjList[edge])
                if let cell = intel.cellsByProvince[nb] {
                    adjFogScore += (1.0 - cell.confidence) * 40.0
                    if cell.hasFastFlankForce { adjFastEnemy = true }
                }
            }
            var sc = fields.threat[pi] * 0.65 + adjFogScore + (adjFastEnemy ? 26.0 : 0.0)
            let reason: String
            if adjFastEnemy {
                reason = "封堵敌高速骑兵/机步翼侧穿插缝隙"
            } else if topology.friendlyArticulationProvinces.contains(pi) {
                sc += 32.0
                reason = "前哨守护国土割点咽喉盲区"
            } else {
                reason = "前卫轻骑幕填补前沿侦察空当"
            }
            if sc >= 28.0 {
                gapCandidates.append((pi, sc, reason))
            }
        }

        gapCandidates.sort { a, b in abs(a.score - b.score) > 1e-4 ? a.score > b.score : a.pi < b.pi }

        // 仅当国家拥有 ≥ 5 支军团时抽调 1–2 支中小型机动偏师担任侦察警戒幕，不干扰小国主力集中
        guard ctx.myArmies.count >= 5 else {
            return ReconScreenReport(
                nationId: ctx.nationId, day: ctx.day,
                screenPosts: gapCandidates.prefix(3).map { ScreenPost(provinceIdx: $0.pi, provinceId: ctx.provinces[$0.pi].id, screenPurpose: $0.reason, assignedArmyId: nil, priority: $0.score) },
                uncoveredFrontGapCount: gapCount, directives: []
            )
        }

        for cand in gapCandidates.prefix(2) {
            let cp = ctx.provinces[cand.pi]
            if let scout = ctx.myArmies.filter({ a in
                !a.isManual && !a.isEmbarked && !a.isFighting && !used.contains(a.id)
                    && a.provinceIdx >= 0 && a.healthRatio >= 0.50
                    && (a.tacticalClass == .fastMobile || a.troops <= ctx.myTotalTroops * 0.18)
                    && jsHypot(a.x - cp.x, a.y - cp.y) <= 210.0
            }).min(by: { jsHypot($0.x - cp.x, $0.y - cp.y) < jsHypot($1.x - cp.x, $1.y - cp.y) }) {
                used.insert(scout.id)
                posts.append(ScreenPost(
                    provinceIdx: cand.pi, provinceId: cp.id,
                    screenPurpose: cand.reason, assignedArmyId: scout.id, priority: cand.score
                ))
                if scout.provinceIdx != cand.pi {
                    directives.append(MilitaryV2.TacticalDirective(
                        armyId: scout.id,
                        targetProvinceIdx: cand.pi,
                        role: .pinningFixer,
                        priority: 69.0,
                        isRetreat: false,
                        formationHint: "skirmish",
                        fieldOrderHint: "normal",
                        sourceModule: "VanguardReconScreenAI",
                        rationale: "前沿侦察幕：\(cand.reason)（\(cp.name)）"
                    ))
                }
            }
        }

        return ReconScreenReport(
            nationId: ctx.nationId,
            day: ctx.day,
            screenPosts: posts,
            uncoveredFrontGapCount: gapCount,
            directives: directives
        )
    }
}
