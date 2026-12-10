import Foundation

/// v39.2.1 兵法天枢 V2 · 模块 37：亡国绝境京畿保卫战与背水反击引擎（Crisis Homeland Defense AI）。
///
/// 核心职责：
/// 当国家陷入生死存亡绝境（都城遭围攻、敌抵京畿 1 跳门户或 `existentialCrisisLevel >= 0.65`）时，
/// 立即接管最高指挥权，打出如莫斯科保卫战 / 崖山与北京保卫战般荡气回肠的绝境守土反击：
/// 1. **勤王紧急回援（Emergency Capital Recall）**：召回外线无意义恋战部队星夜回援京畿防线与都城外环；
/// 2. **都城同心环防御（Concentric Capital Ring）**：确保都城本身与外围 1 跳最危门户均有铁壁方阵扎营死守；
/// 3. **截杀攻城敌重炮与孤立前锋**：若围攻京畿的敌军前锋补给断绝或单军突前，集中京畿全部机动兵力背水反冲，一战解围翻盘！
public enum CrisisHomelandDefenseAI {

    public struct HomelandDefensePlan: Equatable, Sendable {
        public let nationId: String
        public let day: Int
        public let crisisActive: Bool
        public let capitalProvinceIdx: Int?
        public let ringProvinces: [Int]
        public let recalledArmyIds: [String]
        public let desperateCounterTargetIdx: Int?
        public let directives: [MilitaryV2.TacticalDirective]
    }

    public static func evaluate(
        ctx: MilitaryV2.NationBattleContext,
        warOutcome: WarOutcomeAssessmentAI.WarOutcomeReport,
        fields: BattlefieldPotentialFieldAI.PotentialFields,
        soa: WorldSoA
    ) -> HomelandDefensePlan {
        guard let capIdx = ctx.capitalProvinceIdx, capIdx >= 0 && capIdx < ctx.provinces.count else {
            return HomelandDefensePlan(
                nationId: ctx.nationId, day: ctx.day, crisisActive: false,
                capitalProvinceIdx: nil, ringProvinces: [], recalledArmyIds: [],
                desperateCounterTargetIdx: nil, directives: []
            )
        }

        let cap = ctx.provinces[capIdx]
        let s = Int(soa.adjOffsets[capIdx]), e = Int(soa.adjOffsets[capIdx + 1])
        var ringFriendly = [Int]()
        var ringEnemyThreat = [Int]()
        let enemySet = Set(ctx.enemyNationIndices)

        for edge in s..<e {
            let nb = Int(soa.adjList[edge])
            guard nb >= 0 && nb < ctx.provinces.count else { continue }
            let p = ctx.provinces[nb]
            if p.controllerIdx == ctx.nationIdx {
                ringFriendly.append(nb)
            } else if enemySet.contains(p.controllerIdx) {
                ringEnemyThreat.append(nb)
            }
        }

        let capDirectlyThreatened = cap.isUnderSiege || cap.enemyTroops > 150.0 || !ringEnemyThreat.isEmpty
        let crisisActive = capDirectlyThreatened || warOutcome.existentialCrisisLevel >= 0.65
        guard crisisActive else {
            return HomelandDefensePlan(
                nationId: ctx.nationId, day: ctx.day, crisisActive: false,
                capitalProvinceIdx: capIdx, ringProvinces: ringFriendly.sorted(),
                recalledArmyIds: [], desperateCounterTargetIdx: nil, directives: []
            )
        }

        var directives = [MilitaryV2.TacticalDirective]()
        var recalled = [String]()
        var used = Set<String>()

        // 1. 都城本身正遭围城或敌军压境：立即调集最近 2–3 支主力勤王保卫京师，触发里应外合解围！
        if cap.isUnderSiege || cap.enemyTroops > 150.0 {
            let saviors = ctx.myArmies.filter { !$0.isManual && !$0.isEmbarked && $0.provinceIdx >= 0 && $0.healthRatio >= 0.30 }
                .sorted { a, b in
                    let da = jsHypot(a.x - cap.x, a.y - cap.y)
                    let db = jsHypot(b.x - cap.x, b.y - cap.y)
                    return abs(da - db) > 1e-4 ? da < db : a.troops > b.troops
                }
            for sv in saviors.prefix(3) {
                used.insert(sv.id)
                recalled.append(sv.id)
                if sv.provinceIdx != capIdx {
                    directives.append(MilitaryV2.TacticalDirective(
                        armyId: sv.id,
                        targetProvinceIdx: capIdx,
                        role: .reliefColumn,
                        priority: 100.0,
                        isRetreat: false,
                        formationHint: "wedge",
                        fieldOrderHint: "forcedMarch",
                        sourceModule: "CrisisHomelandDefenseAI",
                        rationale: "京师告急勤王：全速回援都城\(cap.name)，死守国脉并里应外合击溃围城敌军！"
                    ))
                }
            }
        } else {
            // 2. 都城外围门户告急：在京师周边形成铁桶同心防御环
            let urgentRing = ringFriendly.sorted { fields.threat[$0] > fields.threat[$1] }
            for rpi in urgentRing.prefix(2) {
                let rp = ctx.provinces[rpi]
                guard fields.threat[rpi] >= 35.0 && rp.friendlyTroops < 2_200.0 else { continue }
                if let defender = ctx.myArmies.filter({ !$0.isManual && !$0.isEmbarked && !$0.isFighting && !used.contains($0.id) && $0.provinceIdx >= 0 })
                    .min(by: { jsHypot($0.x - rp.x, $0.y - rp.y) < jsHypot($1.x - rp.x, $1.y - rp.y) }) {
                    used.insert(defender.id)
                    recalled.append(defender.id)
                    if defender.provinceIdx != rpi {
                        directives.append(MilitaryV2.TacticalDirective(
                            armyId: defender.id,
                            targetProvinceIdx: rpi,
                            role: .pinningFixer,
                            priority: 95.0,
                            isRetreat: false,
                            formationHint: "phalanx",
                            fieldOrderHint: "entrench",
                            sourceModule: "CrisisHomelandDefenseAI",
                            rationale: "保卫京畿门户：重兵进驻\(rp.name)构筑京师外环防线"
                        ))
                    }
                }
            }
        }

        // 3. 背水反击：若紧邻都城的敌军前锋本身处于薄弱/巩固期，立即发起近距离反冲把敌军推出京畿射程！
        var counterIdx: Int? = nil
        if let softThreat = ringEnemyThreat.first(where: { pi in
            let p = ctx.provinces[pi]
            return p.isEmptyCity || (p.isConsolidating && p.enemyTroops < 1_500.0)
        }) {
            counterIdx = softThreat
            let tp = ctx.provinces[softThreat]
            if let puncher = ctx.myArmies.filter({ !$0.isManual && !$0.isEmbarked && !$0.isFighting && !used.contains($0.id) && $0.healthRatio >= 0.55 && $0.troops >= max(1_400.0, tp.enemyTroops * 1.25) })
                .min(by: { jsHypot($0.x - tp.x, $0.y - tp.y) < jsHypot($1.x - tp.x, $1.y - tp.y) }) {
                used.insert(puncher.id)
                if puncher.provinceIdx != softThreat {
                    directives.append(MilitaryV2.TacticalDirective(
                        armyId: puncher.id,
                        targetProvinceIdx: softThreat,
                        role: .mainSpearhead,
                        priority: 92.0,
                        isRetreat: false,
                        formationHint: "wedge",
                        fieldOrderHint: "forcedMarch",
                        sourceModule: "CrisisHomelandDefenseAI",
                        rationale: "京畿背水反攻：趁敌前锋于\(tp.name)立足未稳，集中锐师反推解京师之危！"
                    ))
                }
            }
        }

        return HomelandDefensePlan(
            nationId: ctx.nationId,
            day: ctx.day,
            crisisActive: true,
            capitalProvinceIdx: capIdx,
            ringProvinces: ringFriendly.sorted(),
            recalledArmyIds: recalled,
            desperateCounterTargetIdx: counterIdx,
            directives: directives
        )
    }
}
