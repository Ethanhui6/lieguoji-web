import Foundation

/// v39.2.1 兵法天枢 V2 · 模块 33：重炮火力群集、反炮兵压制与时代炮战学说引擎（Artillery Fire Support Doctrine AI）。
///
/// 核心职责：
/// 1. **六时代火力支援学说（Era Fire Support Doctrine）**：
///    - 古代弓弩/投石机掩护 → 火药拿破仑大炮集群（Grand Battery）→ 一战徐进弹幕（Creeping Barrage）→
///      二战突击炮与火箭炮破防 → 现代远程精确火力压制；
/// 2. **大炮集群焦点汇聚（Grand Battery Concentration）**：
///    - 严防把远程/炮兵分散到 5 个次要战区导致零破城效率，优先集火全战区最核心的 1–2 个强防要塞或敌密集重兵集群；
/// 3. **步炮绝对护卫铁律（Mandatory Infantry Screen）**：
///    - 每一支炮兵/远程军团在出击前必须核验目标州或出发州是否有足够步阵掩护，否则自动停在步兵后方一格等待合流！
public enum ArtilleryFireSupportDoctrineAI {

    public enum FireDoctrineStyle: String, Codable, CaseIterable, Sendable {
        case missileVolleySupport = "missile_volley"   // 古代/中古弓弩投石齐射掩护
        case grandBattery = "grand_battery"            // 火药时代拿破仑大炮群轰开缺口
        case creepingBarrage = "creeping_barrage"      // 一战徐进弹幕掩护步兵破壕
        case assaultFireGroup = "assault_fire_group"   // 二战喀秋莎与重榴弹炮集群破垒
        case precisionDeepFire = "precision_deep_fire" // 现代远程精确火箭炮与反炮兵压制

        public var label: String {
            switch self {
            case .missileVolleySupport: return "弓弩抛石压制"
            case .grandBattery:         return "大炮集群破阵"
            case .creepingBarrage:      return "徐进弹幕破壕"
            case .assaultFireGroup:     return "重炮火箭强突"
            case .precisionDeepFire:    return "远程精确压制"
            }
        }
    }

    public struct FireTargetAssignment: Equatable, Sendable {
        public let targetProvinceIdx: Int
        public let targetProvinceId: String
        public let batteryArmyIds: [String]
        public let escortInfantryPresent: Bool
        public let fireMissionReason: String
        public let expectedFortReductionPerDay: Double
    }

    public struct FireSupportReport: Equatable, Sendable {
        public let nationId: String
        public let day: Int
        public let doctrineStyle: FireDoctrineStyle
        public let totalFireSupportTroops: Double
        public let assignments: [FireTargetAssignment]
        public let directives: [MilitaryV2.TacticalDirective]
    }

    public static func plan(
        ctx: MilitaryV2.NationBattleContext,
        intel: MilitaryIntelligenceAI.TheaterIntelReport,
        topology: FrontlineTopologyAI.TopologyAnalysis,
        fields: BattlefieldPotentialFieldAI.PotentialFields,
        soa: WorldSoA
    ) -> FireSupportReport {
        let style = doctrineStyle(for: ctx.era)
        let batteries = ctx.myArmies.filter { a in
            !a.isManual && !a.isEmbarked && !a.isFighting && a.provinceIdx >= 0
                && a.tacticalClass == .fireSupport && a.healthRatio >= 0.45
        }
        let totalFire = batteries.reduce(0.0) { $0 + $1.troops }
        guard !batteries.isEmpty else {
            return FireSupportReport(
                nationId: ctx.nationId, day: ctx.day, doctrineStyle: style,
                totalFireSupportTroops: 0, assignments: [], directives: []
            )
        }

        let enemySet = Set(ctx.enemyNationIndices)
        // 按「高防要塞 + 敌密集重兵 + 我方已有步兵接敌掩护」打分，锁定最需要重炮轰击的 1–2 个关键焦点
        var targetScores = [(pi: Int, score: Double, hasEscort: Bool, reason: String)]()
        for pi in Set(topology.theaters.flatMap(\.enemyFrontProvinces)).sorted() {
            let p = ctx.provinces[pi]
            guard enemySet.contains(p.controllerIdx) else { continue }
            let estEnemy = intel.cellsByProvince[pi]?.estimatedEnemyTroops ?? p.enemyTroops
            let escortNearby = p.friendlyTroops >= 1_200.0 || adjacentFriendlyInfantryTroops(around: pi, ctx: ctx, soa: soa) >= 1_800.0
            var sc = p.defenseLevel * 18.0 + min(45.0, (estEnemy + p.garrisonTroops) / 140.0) + fields.opportunity[pi] * 0.40
            var reason = "高防城垣破垒轰击"
            if p.isUnderSiege {
                sc += 35.0
                reason = "加速围城破防与压制城内守军"
            } else if estEnemy >= 3_500.0 {
                sc += 28.0
                reason = "密集敌主力集群火力覆盖"
            }
            if p.isCapital { sc += 36.0 }
            if !escortNearby { sc -= 42.0 }
            targetScores.append((pi, sc, escortNearby, reason))
        }

        targetScores.sort { a, b in abs(a.score - b.score) > 1e-4 ? a.score > b.score : a.pi < b.pi }

        var assignments = [FireTargetAssignment]()
        var directives = [MilitaryV2.TacticalDirective]()
        var used = Set<String>()

        for tgt in targetScores.prefix(2) where tgt.hasEscort {
            let tp = ctx.provinces[tgt.pi]
            let eligible = batteries.filter { !used.contains($0.id) && jsHypot($0.x - tp.x, $0.y - tp.y) <= 260.0 }
                .sorted { jsHypot($0.x - tp.x, $0.y - tp.y) < jsHypot($1.x - tp.x, $1.y - tp.y) }
            guard !eligible.isEmpty else { continue }

            var batIds = [String]()
            var batTroops = 0.0
            for b in eligible.prefix(2) {
                used.insert(b.id)
                batIds.append(b.id)
                batTroops += b.troops
                if b.provinceIdx != tgt.pi {
                    directives.append(MilitaryV2.TacticalDirective(
                        armyId: b.id,
                        targetProvinceIdx: tgt.pi,
                        role: .siegeTrain,
                        priority: 80.0,
                        isRetreat: false,
                        formationHint: "crane",
                        fieldOrderHint: "normal",
                        sourceModule: "ArtilleryFireSupportDoctrineAI",
                        rationale: "\(style.label)：重火力集群汇聚支援\(tp.name)（\(tgt.reason)）"
                    ))
                }
            }
            let estRed = MilitaryV2.clamp((batTroops / 1_200.0) * (1.0 + Double(ctx.militaryTech) * 0.12), 0.15, 2.5)
            assignments.append(FireTargetAssignment(
                targetProvinceIdx: tgt.pi,
                targetProvinceId: tp.id,
                batteryArmyIds: batIds,
                escortInfantryPresent: tgt.hasEscort,
                fireMissionReason: tgt.reason,
                expectedFortReductionPerDay: estRed
            ))
        }

        return FireSupportReport(
            nationId: ctx.nationId,
            day: ctx.day,
            doctrineStyle: style,
            totalFireSupportTroops: totalFire,
            assignments: assignments,
            directives: directives
        )
    }

    private static func doctrineStyle(for era: HistoricalEra) -> FireDoctrineStyle {
        switch era {
        case .antiquity, .medieval: return .missileVolleySupport
        case .gunpowder:            return .grandBattery
        case .ww1:                  return .creepingBarrage
        case .ww2:                  return .assaultFireGroup
        case .modern:               return .precisionDeepFire
        }
    }

    private static func adjacentFriendlyInfantryTroops(around pi: Int, ctx: MilitaryV2.NationBattleContext, soa: WorldSoA) -> Double {
        let s = Int(soa.adjOffsets[pi]), e = Int(soa.adjOffsets[pi + 1])
        var sum = 0.0
        for edge in s..<e {
            let nb = Int(soa.adjList[edge])
            if nb >= 0 && nb < ctx.provinces.count && ctx.provinces[nb].controllerIdx == ctx.nationIdx {
                sum += ctx.provinces[nb].friendlyTroops
            }
        }
        return sum
    }
}
