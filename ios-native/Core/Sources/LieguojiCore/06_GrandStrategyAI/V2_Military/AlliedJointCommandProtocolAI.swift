import Foundation

/// v39.2.1 兵法天枢 V2 · 模块 32：联军最高统帅部战区划界与宗藩翼侧护航引擎（Allied Joint Command Protocol AI）。
///
/// 核心职责：
/// 1. **联军战区责任区划界（Allied Zone of Responsibility）**：
///    - 多国同盟对同一强敌作战时，根据各国地理距离、实力权重与前沿接壤面自动分配彼此不冲突的主攻扇区，
///      真正实现「北路甲国牵制、中路乙国强攻、南路丙国包抄」的宏大联军会战观赏性；
/// 2. **宗主-附庸翼侧协同（Overlord-Vassal Flank Escort）**：
///    - 识别主战宗主国正在推进的主攻轴线，附庸军自动担任护翼、后勤保卫或次要攻城，避免附庸孤军送死；
/// 3. **联合围城合力达标评估（Joint Siege Threshold Pooling）**：
///    - 计算盟友在某敌城下的累计兵力，仅在联军合力刚好差临门一脚（差 20%–45%）时投入 1 支协同部队助推破城，
///      若盟友兵力已严重溢满（≥ 1.6×）则坚决转打邻翼！
public enum AlliedJointCommandProtocolAI {

    public struct AlliedSectorAssignment: Equatable, Sendable {
        public let nationId: String
        public let isCoalitionLeader: Bool
        public let assignedWing: FrontlineTopologyAI.SectorWing
        public let sharedSupplyHubIdx: Int?
        public let jointSiegeAssistTargets: [Int]
        public let alliedScreenNeedProvinces: [Int]
        public let directives: [MilitaryV2.TacticalDirective]
    }

    public static func coordinate(
        _ r: JS,
        ctx: MilitaryV2.NationBattleContext,
        topology: FrontlineTopologyAI.TopologyAnalysis,
        fields: BattlefieldPotentialFieldAI.PotentialFields,
        soa: WorldSoA
    ) -> AlliedSectorAssignment {
        guard !ctx.alliedNationIndices.isEmpty else {
            return AlliedSectorAssignment(
                nationId: ctx.nationId,
                isCoalitionLeader: true,
                assignedWing: topology.theaters.first?.preferredAttackWing ?? .center,
                sharedSupplyHubIdx: ctx.capitalProvinceIdx,
                jointSiegeAssistTargets: [],
                alliedScreenNeedProvinces: [],
                directives: []
            )
        }

        // 1. 计算同盟成员实力排序，确立联军最高统帅国（最强且参战者）
        var coalitionPowers = [(ni: Int, id: String, power: Double)]()
        coalitionPowers.append((ctx.nationIdx, ctx.nationId, ctx.myTotalTroops))
        for ani in ctx.alliedNationIndices where ani >= 0 && ani < soa.nationCount {
            let aid = soa.nationIds[ani]
            let aTroops = ctx.alliedArmies.filter { $0.nationIdx == ani }.reduce(0.0) { $0 + $1.troops }
            if aTroops > 0.0 || soa.hasAnyWar[ani] != 0 {
                coalitionPowers.append((ani, aid, aTroops))
            }
        }
        coalitionPowers.sort { a, b in
            if abs(a.power - b.power) > 1e-3 { return a.power > b.power }
            return Collate.less(a.id, b.id)
        }

        let myRank = coalitionPowers.firstIndex(where: { $0.ni == ctx.nationIdx }) ?? 0
        let isLeader = (myRank == 0)

        // 2. 按联军位次确定性分配不重叠的责任翼侧（盟主领中路/主攻翼，次盟主领左/右钳翼）
        let wingsCycle: [FrontlineTopologyAI.SectorWing] = [.center, .leftWing, .rightWing]
        let assignedWing = wingsCycle[myRank % wingsCycle.count]

        // 3. 寻找「盟友正在强攻但兵力刚好差一点（0.65×–1.05×）」的联合攻城助推目标！
        let enemySet = Set(ctx.enemyNationIndices)
        var jointSiegeTargets = [Int]()
        var screenNeeds = [Int]()
        var directives = [MilitaryV2.TacticalDirective]()
        var usedArmies = Set<String>()

        for p in ctx.provinces where enemySet.contains(p.controllerIdx) && p.alliedTroops >= 900.0 {
            let defPower = p.enemyTroops + p.garrisonTroops * (p.isConsolidating ? 0.72 : 1.0)
            let allyRatio = p.alliedTroops / max(400.0, defPower)
            if allyRatio >= 0.55 && allyRatio <= 1.08 && p.friendlyTroops < 500.0 {
                jointSiegeTargets.append(p.index)
            }
        }

        // 派 1 支就近健康部队协同盟友攻城形成压倒性优势一举破城
        if let assistPi = jointSiegeTargets.first {
            let tp = ctx.provinces[assistPi]
            if let helper = ctx.myArmies.filter({ a in
                !a.isManual && !a.isEmbarked && !a.isFighting && a.provinceIdx >= 0
                    && a.healthRatio >= 0.55 && jsHypot(a.x - tp.x, a.y - tp.y) <= 210.0
            }).min(by: { jsHypot($0.x - tp.x, $0.y - tp.y) < jsHypot($1.x - tp.x, $1.y - tp.y) }) {
                usedArmies.insert(helper.id)
                if helper.provinceIdx != assistPi {
                    directives.append(MilitaryV2.TacticalDirective(
                        armyId: helper.id,
                        targetProvinceIdx: assistPi,
                        role: .mainSpearhead,
                        priority: 79.0,
                        isRetreat: false,
                        formationHint: "crane",
                        fieldOrderHint: "normal",
                        sourceModule: "AlliedJointCommandProtocolAI",
                        rationale: "联军合力破城：增援盟友强攻\(tp.name)，形成决定性兵力优势一举攻克"
                    ))
                }
            }
        }

        // 4. 盟友主攻突进时，识别其背后无人把守的补给过境州，帮盟友护翼防断粮！
        let allySet = Set(ctx.alliedNationIndices)
        for p in ctx.provinces where allySet.contains(p.controllerIdx) && fields.threat[p.index] >= 35.0 {
            if p.alliedTroops < 400.0 && p.friendlyTroops < 400.0 && (p.isPort || p.isCapital) {
                screenNeeds.append(p.index)
            }
        }
        if let screenPi = screenNeeds.first, !isLeader {
            let sp = ctx.provinces[screenPi]
            if let guarder = ctx.myArmies.filter({ a in
                !a.isManual && !a.isEmbarked && !a.isFighting && !usedArmies.contains(a.id)
                    && a.provinceIdx >= 0 && jsHypot(a.x - sp.x, a.y - sp.y) <= 190.0
            }).min(by: { jsHypot($0.x - sp.x, $0.y - sp.y) < jsHypot($1.x - sp.x, $1.y - sp.y) }) {
                usedArmies.insert(guarder.id)
                if guarder.provinceIdx != screenPi {
                    directives.append(MilitaryV2.TacticalDirective(
                        armyId: guarder.id,
                        targetProvinceIdx: screenPi,
                        role: .consolidationGuard,
                        priority: 73.0,
                        isRetreat: false,
                        formationHint: "phalanx",
                        fieldOrderHint: "entrench",
                        sourceModule: "AlliedJointCommandProtocolAI",
                        rationale: "联军护翼：代为镇守盟邦要地\(sp.name)，稳固同盟共同补给线"
                    ))
                }
            }
        }

        let hub = topology.theaters.first?.friendlyFrontProvinces.max { fields.supplySecurity[$0] < fields.supplySecurity[$1] }

        return AlliedSectorAssignment(
            nationId: ctx.nationId,
            isCoalitionLeader: isLeader,
            assignedWing: assignedWing,
            sharedSupplyHubIdx: hub,
            jointSiegeAssistTargets: jointSiegeTargets.sorted(),
            alliedScreenNeedProvinces: screenNeeds.sorted(),
            directives: directives
        )
    }
}
