import Foundation

/// v39.2.1 兵法天枢 V2 · 模块 25：占领区治安清剿、反游击巡逻与敌后持久骚扰引擎（Counter-Insurgency & Guerrilla AI）。
///
/// 核心职责：
/// 1. **新占领区反游击清剿与防叛乱（Rear Area Pacification）**：
///    - 扫描本国实控但法理归属敌国的新占区，评估其动荡值、游击损耗风险与占领巩固剩余天数；
///    - 在高动荡后方粮道节点派驻 1 支轻装机动巡逻军团弹压治安，防止后院起火把前线主力补给线一刀切光！
/// 2. **劣势方敌后游击破袭网络（Stay-Behind Partisan Raiding）**：
///    - 当国家陷入兵力劣势（powerRatio < 0.88）且失地较多时，专门筛选 1–2 支高机动轻骑/游击部队渗透至敌新占领、尚在巩固期的薄弱州实施骚扰断粮；
/// 3. **叛军火苗早期扑灭（Early Insurgency Containment）**：
///    - 侦测到本土深处突发敌对叛军或空降奇兵偷家时，就近抽调预备队迅速扑灭，绝不放任一星叛火烧毁全国腹地！
public enum GuerillaPartisanCounterInsurgencyAI {

    // MARK: - 1. 治安清剿与敌后游击强类型模型

    public struct UnrestHotspot: Equatable, Sendable {
        public let provinceIdx: Int
        public let provinceId: String
        public let isOccupiedForeignLand: Bool
        public let unrestRiskScore: Double
        public let isRearSupplyCorridor: Bool
        public let hasActiveInsurgentEnemy: Bool
    }

    public struct CounterInsurgencyReport: Equatable, Sendable {
        public let nationId: String
        public let day: Int
        public let rearHotspots: [UnrestHotspot]
        public let pacificationArmyIds: [String]
        public let guerrillaRaiderArmyIds: [String]
        public let directives: [MilitaryV2.TacticalDirective]
    }

    // MARK: - 2. 治安与敌后游击总调度入口

    public static func plan(
        _ r: JS,
        ctx: MilitaryV2.NationBattleContext,
        topology: FrontlineTopologyAI.TopologyAnalysis,
        fields: BattlefieldPotentialFieldAI.PotentialFields,
        soa: WorldSoA
    ) -> CounterInsurgencyReport {
        var hotspots = [UnrestHotspot]()
        var directives = [MilitaryV2.TacticalDirective]()
        var pacificationIds = [String]()
        var guerrillaIds = [String]()
        var usedArmies = Set<String>()

        let frontSet = Set(topology.theaters.flatMap(\.friendlyFrontProvinces))

        // 1. 扫描所有我方实控的非一线后方/占领区治安风险与偷家敌军
        for p in ctx.provinces where p.controllerIdx == ctx.nationIdx {
            let isForeignOcc = (p.legalOwnerIdx >= 0 && p.legalOwnerIdx != ctx.nationIdx)
            let isRear = !frontSet.contains(p.index)
            let hasRearIntruder = isRear && p.enemyTroops > 100.0
            let rebChance = (!r.foundings.isNull && r.foundings.enabled.isTruthy)
                ? (Double(Rebellion.provinceChance(r, ctx.nationId, p.id) ?? 0) / 100.0)
                : 0.0

            var risk = rebChance * 120.0
            if isForeignOcc { risk += p.isConsolidating ? 32.0 : 18.0 }
            if hasRearIntruder { risk += 75.0 + min(40.0, p.enemyTroops / 120.0) }
            if p.disaster == "famine" || p.disaster == "plague" { risk += 15.0 }
            let isLifeline = topology.friendlyArticulationProvinces.contains(p.index) || p.isPort || p.isCapital
            if isLifeline && (isForeignOcc || hasRearIntruder) { risk += 28.0 }

            guard risk >= 36.0 || hasRearIntruder else { continue }
            hotspots.append(UnrestHotspot(
                provinceIdx: p.index,
                provinceId: p.id,
                isOccupiedForeignLand: isForeignOcc,
                unrestRiskScore: MilitaryV2.clamp(risk, 0.0, 140.0),
                isRearSupplyCorridor: isLifeline,
                hasActiveInsurgentEnemy: hasRearIntruder
            ))
        }

        hotspots.sort { a, b in
            if a.hasActiveInsurgentEnemy != b.hasActiveInsurgentEnemy { return a.hasActiveInsurgentEnemy }
            if abs(a.unrestRiskScore - b.unrestRiskScore) > 1e-4 { return a.unrestRiskScore > b.unrestRiskScore }
            return a.provinceIdx < b.provinceIdx
        }

        // 2. 扑灭后方偷家敌军 / 镇守高危占领区粮道（最多动用 2 支轻装/守备力量，绝不掏空主战场！）
        for spot in hotspots.prefix(2) {
            let sp = ctx.provinces[spot.provinceIdx]
            if !spot.hasActiveInsurgentEnemy && sp.friendlyTroops >= 800.0 { continue }

            let minReq = spot.hasActiveInsurgentEnemy ? max(800.0, sp.enemyTroops * 1.15) : 500.0
            if let responder = ctx.myArmies.filter({ a in
                !a.isManual && !a.isEmbarked && !a.isFighting && !usedArmies.contains(a.id)
                    && a.provinceIdx >= 0 && a.troops >= minReq && a.healthRatio >= 0.45
            }).min(by: { a, b in
                let da = jsHypot(a.x - sp.x, a.y - sp.y) / max(0.8, a.speed)
                let db = jsHypot(b.x - sp.x, b.y - sp.y) / max(0.8, b.speed)
                return abs(da - db) > 1e-4 ? da < db : Collate.less(a.id, b.id)
            }) {
                guard jsHypot(responder.x - sp.x, responder.y - sp.y) <= 260.0 else { continue }
                usedArmies.insert(responder.id)
                pacificationIds.append(responder.id)
                if responder.provinceIdx != spot.provinceIdx {
                    directives.append(MilitaryV2.TacticalDirective(
                        armyId: responder.id,
                        targetProvinceIdx: spot.provinceIdx,
                        role: spot.hasActiveInsurgentEnemy ? .reliefColumn : .consolidationGuard,
                        priority: spot.hasActiveInsurgentEnemy ? 91.0 : 70.0,
                        isRetreat: false,
                        formationHint: spot.hasActiveInsurgentEnemy ? "wedge" : "phalanx",
                        fieldOrderHint: spot.hasActiveInsurgentEnemy ? "forcedMarch" : "entrench",
                        sourceModule: "GuerillaPartisanCounterInsurgencyAI",
                        rationale: spot.hasActiveInsurgentEnemy
                            ? "后方剿匪平叛：急行扑灭渗透至\(sp.name)的敌后突袭部队！"
                            : "占区治安巡防：驻护新占交通节点\(sp.name)防游击切断补给"
                    ))
                }
            }
        }

        // 3. 敌后游击破袭：若本国处于劣势且有法理本土正处敌巩固期弱守状态，派 1 支轻骑游击队渗透骚扰！
        if ctx.powerRatio < 0.92 || ctx.aiProfile.traits.guerrilla >= 0.28 {
            let enemySet = Set(ctx.enemyNationIndices)
            let softOccupiedHome = ctx.provinces.filter { p in
                enemySet.contains(p.controllerIdx)
                    && p.legalOwnerIdx == ctx.nationIdx
                    && p.enemyTroops <= 250.0
                    && p.garrisonTroops <= 1_100.0
                    && p.defenseLevel <= 2.5
            }.sorted { a, b in
                let sa = (a.isEmptyCity ? 50.0 : 0.0) + (a.isConsolidating ? 25.0 : 0.0) + fields.opportunity[a.index]
                let sb = (b.isEmptyCity ? 50.0 : 0.0) + (b.isConsolidating ? 25.0 : 0.0) + fields.opportunity[b.index]
                return abs(sa - sb) > 1e-4 ? sa > sb : a.index < b.index
            }

            if let targetHome = softOccupiedHome.first,
               let raider = ctx.myArmies.filter({ a in
                   !a.isManual && !a.isEmbarked && !a.isFighting && !usedArmies.contains(a.id)
                       && a.provinceIdx >= 0 && a.tacticalClass == .fastMobile && a.healthRatio >= 0.55
               }).min(by: { jsHypot($0.x - targetHome.x, $0.y - targetHome.y) < jsHypot($1.x - targetHome.x, $1.y - targetHome.y) }),
               jsHypot(raider.x - targetHome.x, raider.y - targetHome.y) <= 230.0 {
                usedArmies.insert(raider.id)
                guerrillaIds.append(raider.id)
                if raider.provinceIdx != targetHome.index {
                    directives.append(MilitaryV2.TacticalDirective(
                        armyId: raider.id,
                        targetProvinceIdx: targetHome.index,
                        role: .logisticsRaider,
                        priority: 75.0,
                        isRetreat: false,
                        formationHint: "skirmish",
                        fieldOrderHint: "forcedMarch",
                        sourceModule: "GuerillaPartisanCounterInsurgencyAI",
                        rationale: "敌后游击光复：趁敌主力前出，袭扰尚在巩固期的故土\(targetHome.name)"
                    ))
                }
            }
        }

        return CounterInsurgencyReport(
            nationId: ctx.nationId,
            day: ctx.day,
            rearHotspots: hotspots,
            pacificationArmyIds: pacificationIds,
            guerrillaRaiderArmyIds: guerrillaIds,
            directives: directives
        )
    }
}
