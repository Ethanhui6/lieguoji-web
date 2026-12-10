import Foundation

/// v39.2.1 兵法天枢 V2 · 模块 38：核时代兵力疏散防核打击与战略威慑评估引擎（Nuclear Deterrence & Dispersal AI）。
///
/// 严格仅在二战末期与现代（`era == .ww2 || era == .modern`）且场上存在拥核交战国时生效，古代/中古/火药/一战零介入！
/// 核心职责：
/// 1. **反核打击兵力疏散纪律（Anti-Nuke Force Dispersal）**：
///    - 一旦敌方拥有可用核武器，严禁我方把 ≥ 4 支主力军团扎堆在同一个州变成「一枚核弹全灭」的活靶子，
///      自动把超额堆叠军团疏散至邻近掩蔽州形成核战争疏散队形；
/// 2. **核威慑均势计算（MAD Balance Evaluation）**：
///    - 评估敌我核武库对比，向战局势能与外交模块反馈相互确保摧毁（MAD）威慑压力。
public enum NuclearDeterrenceStrikeAI {

    public struct NuclearPostureReport: Equatable, Sendable {
        public let nationId: String
        public let day: Int
        public let active: Bool
        public let myWarheads: Int
        public let maxEnemyWarheads: Int
        public let mutuallyAssuredDeterrence: Bool
        public let overstackedTargetProvinces: [Int]
        public let directives: [MilitaryV2.TacticalDirective]
    }

    public static func evaluate(
        _ r: JS,
        ctx: MilitaryV2.NationBattleContext,
        fields: BattlefieldPotentialFieldAI.PotentialFields,
        soa: WorldSoA
    ) -> NuclearPostureReport {
        guard ctx.era == .ww2 || ctx.era == .modern else {
            return NuclearPostureReport(
                nationId: ctx.nationId, day: ctx.day, active: false,
                myWarheads: 0, maxEnemyWarheads: 0, mutuallyAssuredDeterrence: false,
                overstackedTargetProvinces: [], directives: []
            )
        }

        let myNukes = readWarheads(r, nationId: ctx.nationId)
        var maxEnemyNukes = 0
        for enIdx in ctx.enemyNationIndices where enIdx >= 0 && enIdx < soa.nationCount {
            let cnt = readWarheads(r, nationId: soa.nationIds[enIdx])
            if cnt > maxEnemyNukes { maxEnemyNukes = cnt }
        }
        guard myNukes > 0 || maxEnemyNukes > 0 else {
            return NuclearPostureReport(
                nationId: ctx.nationId, day: ctx.day, active: false,
                myWarheads: 0, maxEnemyWarheads: 0, mutuallyAssuredDeterrence: false,
                overstackedTargetProvinces: [], directives: []
            )
        }

        let mad = (myNukes >= 1 && maxEnemyNukes >= 1)
        var overstacked = [Int]()
        var directives = [MilitaryV2.TacticalDirective]()

        // 敌方拥核时：扫描并疏散驻有 ≥ 3 支军团的极高密度「核打击诱饵州」
        if maxEnemyNukes > 0 {
            var byProv = [Int: [MilitaryV2.ArmySnap]]()
            for a in ctx.myArmies where !a.isManual && !a.isEmbarked && a.provinceIdx >= 0 {
                byProv[a.provinceIdx, default: []].append(a)
            }
            for pi in byProv.keys.sorted() {
                let list = byProv[pi] ?? []
                guard list.count >= 3 else { continue }
                overstacked.append(pi)
                // 仅疏散第 3 支及以后未交战军团至邻近安全友州
                let s = Int(soa.adjOffsets[pi]), e = Int(soa.adjOffsets[pi + 1])
                var safeNbs = [Int]()
                for edge in s..<e {
                    let nb = Int(soa.adjList[edge])
                    if nb >= 0 && nb < ctx.provinces.count && ctx.provinces[nb].controllerIdx == ctx.nationIdx && (byProv[nb]?.count ?? 0) <= 1 {
                        safeNbs.append(nb)
                    }
                }
                safeNbs.sort { fields.supplySecurity[$0] > fields.supplySecurity[$1] }
                guard let disperseTile = safeNbs.first else { continue }
                for extra in list.dropFirst(2) where !extra.isFighting {
                    directives.append(MilitaryV2.TacticalDirective(
                        armyId: extra.id,
                        targetProvinceIdx: disperseTile,
                        role: .strategicReserve,
                        priority: 83.0,
                        isRetreat: false,
                        formationHint: "skirmish",
                        fieldOrderHint: "entrench",
                        sourceModule: "NuclearDeterrenceStrikeAI",
                        rationale: "核威慑疏散配置：敌拥核武，避免 \(list.count) 支主力挤聚\(ctx.provinces[pi].name)遭一弹全歼"
                    ))
                }
            }
        }

        return NuclearPostureReport(
            nationId: ctx.nationId,
            day: ctx.day,
            active: true,
            myWarheads: myNukes,
            maxEnemyWarheads: maxEnemyNukes,
            mutuallyAssuredDeterrence: mad,
            overstackedTargetProvinces: overstacked,
            directives: directives
        )
    }

    private static func readWarheads(_ r: JS, nationId: String) -> Int {
        guard !r.regimes.isNull else { return 0 }
        if !r.regimes.nuclear.isNull {
            let n = r.regimes.nuclear[nationId]
            if !n.isNull {
                return max(0, n.warheads.safeOptionalInt ?? n.stockpile.safeOptionalInt ?? 0)
            }
        }
        return 0
    }
}
