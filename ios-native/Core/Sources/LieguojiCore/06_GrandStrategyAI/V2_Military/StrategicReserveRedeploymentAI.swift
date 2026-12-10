import Foundation

/// v39.2.1 兵法天枢 V2 · 模块 28：跨战区战略兵力调拨与多线均衡再平衡引擎（Strategic Reserve Redeployment AI）。
///
/// 核心职责：
/// 解决多线大战中「西线 8 万大军闲逛压碾 1 万残敌，东线 5 千残兵苦苦支撑都城快沦陷」的经典宏观调兵笨拙症：
/// 1. **逐战区兵力盈亏审计（Theater Surplus / Deficit Ledger）**：
///    - 将每个战区当前实际兵力占比与 `FrontlineTopologyAI` 算出的理论推荐占比进行精准比对；
///    - 识别「严重盈余战区（实际 ≥ 1.45× 需求）」与「严重告急战区（实际 ≤ 0.68× 需求）」；
/// 2. **内线安全通道战略转场（Interior-Line Strategic Transfer）**：
///    - 从盈余战区或无战事腹地筛选机动速度最快、未交战的整编师团，沿己方高补给内线枢纽州向告急战区调拨；
///    - 单次调拨严守「不抽空原战区底线」原则（调走后原战区仍保有 ≥ 1.05× 敌前沿兵力），防止拆东墙补西墙！
/// 3. **战后闲置远方军团自动召回**：识别停留在和平边境或已灭亡敌国旧土发呆的军团，立即召回现役活跃战区！
public enum StrategicReserveRedeploymentAI {

    public struct TheaterBalanceEntry: Equatable, Sendable {
        public let theaterId: Int
        public let actualTroops: Double
        public let recommendedTroops: Double
        /// 盈亏比（> 1.35 为严重盈余，< 0.72 为严重缺兵）。
        public let adequacyRatio: Double
        public let surplusTroops: Double
        public let deficitTroops: Double
    }

    public struct CrossTheaterTransfer: Equatable, Sendable {
        public let armyId: String
        public let fromTheaterId: Int?
        public let toTheaterId: Int
        public let destinationProvinceIdx: Int
        public let troops: Double
        public let rationale: String
    }

    public struct RedeploymentReport: Equatable, Sendable {
        public let nationId: String
        public let day: Int
        public let theaterBalances: [TheaterBalanceEntry]
        public let transfers: [CrossTheaterTransfer]
        public let idleHinterlandRecalledCount: Int
        public let directives: [MilitaryV2.TacticalDirective]
    }

    public static func rebalance(
        ctx: MilitaryV2.NationBattleContext,
        topology: FrontlineTopologyAI.TopologyAnalysis,
        fields: BattlefieldPotentialFieldAI.PotentialFields
    ) -> RedeploymentReport {
        let landTheaters = topology.theaters.filter { !$0.isOverseasTheater && !$0.friendlyFrontProvinces.isEmpty }
        guard !landTheaters.isEmpty else {
            return RedeploymentReport(
                nationId: ctx.nationId, day: ctx.day,
                theaterBalances: [], transfers: [],
                idleHinterlandRecalledCount: 0, directives: []
            )
        }

        // 1. 将每支己方陆军归属到最近的陆路战区（或标记为「远离全部战区的后方闲置军团」）
        var troopsByTheater = [Int: Double]()
        var armiesByTheater = [Int: [MilitaryV2.ArmySnap]]()
        var hinterlandIdle = [MilitaryV2.ArmySnap]()

        for a in ctx.myArmies where !a.isManual && !a.isEmbarked && a.provinceIdx >= 0 {
            var nearestId = -1
            var nearestDist = Double.greatestFiniteMagnitude
            for th in landTheaters {
                let d = jsHypot(a.x - th.centerX, a.y - th.centerY)
                if d < nearestDist {
                    nearestDist = d
                    nearestId = th.theaterId
                }
            }
            if nearestId >= 0 && nearestDist <= 280.0 {
                troopsByTheater[nearestId, default: 0] += a.troops
                armiesByTheater[nearestId, default: []].append(a)
            } else {
                hinterlandIdle.append(a)
            }
        }

        // 2. 计算各战区兵力盈亏表
        let deployableTotal = max(1.0, ctx.myTotalTroops * (1.0 - ctx.eraProfile.recommendedReserveShare * 0.5))
        var balances = [TheaterBalanceEntry]()
        var deficitTheaters = [(th: FrontlineTopologyAI.TheaterRegion, deficit: Double)]()
        var surplusTheaters = [(th: FrontlineTopologyAI.TheaterRegion, surplus: Double)]()

        for th in landTheaters {
            let actual = troopsByTheater[th.theaterId] ?? 0.0
            let target = max(1_200.0, deployableTotal * th.recommendedNationalShare)
            let ratio = actual / target
            let surplus = max(0.0, actual - max(target * 1.15, th.enemyTroopsNearFront * 1.15))
            let deficit = max(0.0, target * 0.88 - actual)

            balances.append(TheaterBalanceEntry(
                theaterId: th.theaterId,
                actualTroops: actual,
                recommendedTroops: target,
                adequacyRatio: ratio,
                surplusTroops: surplus,
                deficitTroops: deficit
            ))
            if deficit >= 1_000.0 && ratio < 0.78 {
                deficitTheaters.append((th, deficit))
            } else if surplus >= 1_400.0 && ratio >= 1.32 {
                surplusTheaters.append((th, surplus))
            }
        }

        deficitTheaters.sort { a, b in abs(a.deficit - b.deficit) > 1e-4 ? a.deficit > b.deficit : a.th.theaterId < b.th.theaterId }
        surplusTheaters.sort { a, b in abs(a.surplus - b.surplus) > 1e-4 ? a.surplus > b.surplus : a.th.theaterId < b.th.theaterId }

        var transfers = [CrossTheaterTransfer]()
        var directives = [MilitaryV2.TacticalDirective]()
        var usedArmies = Set<String>()
        var recalledCount = 0

        // 3. 首先将远离战区的后方闲置整编军团召回最缺兵的活跃战区！
        let priorityDestTheater = deficitTheaters.first?.th ?? landTheaters[0]
        if let rallyProv = pickTheaterReceptionHub(theater: priorityDestTheater, fields: fields, ctx: ctx) {
            for idle in hinterlandIdle where !idle.isFighting && idle.healthRatio >= 0.50 {
                // 留 1 支守都城防偷家，其余远方发呆部队全部前调参战！
                if idle.provinceIdx == ctx.capitalProvinceIdx && ctx.provinces[idle.provinceIdx].friendlyArmyCount <= 1 {
                    continue
                }
                usedArmies.insert(idle.id)
                recalledCount += 1
                let msg = "后方大军前调：将远离战线的闲置部队调赴\(ctx.provinces[rallyProv].name)增援主力战区"
                transfers.append(CrossTheaterTransfer(
                    armyId: idle.id, fromTheaterId: nil, toTheaterId: priorityDestTheater.theaterId,
                    destinationProvinceIdx: rallyProv, troops: idle.troops, rationale: msg
                ))
                if idle.provinceIdx != rallyProv {
                    directives.append(MilitaryV2.TacticalDirective(
                        armyId: idle.id, targetProvinceIdx: rallyProv, role: .strategicReserve,
                        priority: 74.0, isRetreat: false, formationHint: "standard", fieldOrderHint: "normal",
                        sourceModule: "StrategicReserveRedeploymentAI", rationale: msg
                    ))
                }
            }
        }

        // 4. 在多线作战下，从严重盈余战区向严重告急战区实施跨战区战略增援！
        if !deficitTheaters.isEmpty && !surplusTheaters.isEmpty {
            for defItem in deficitTheaters.prefix(2) {
                var remainingNeed = defItem.deficit
                guard let destHub = pickTheaterReceptionHub(theater: defItem.th, fields: fields, ctx: ctx) else { continue }
                for surItem in surplusTheaters where remainingNeed >= 900.0 {
                    var availSurplus = surItem.surplus
                    let donors = (armiesByTheater[surItem.th.theaterId] ?? [])
                        .filter { !$0.isFighting && !usedArmies.contains($0.id) && $0.healthRatio >= 0.55 }
                        .sorted { a, b in
                            let sa = a.speed * 25.0 - jsHypot(a.x - defItem.th.centerX, a.y - defItem.th.centerY) * 0.12
                            let sb = b.speed * 25.0 - jsHypot(b.x - defItem.th.centerX, b.y - defItem.th.centerY) * 0.12
                            return abs(sa - sb) > 1e-4 ? sa > sb : Collate.less(a.id, b.id)
                        }
                    for donor in donors where availSurplus >= donor.troops * 0.75 && remainingNeed >= 900.0 {
                        usedArmies.insert(donor.id)
                        availSurplus -= donor.troops
                        remainingNeed -= donor.troops
                        let msg = "跨战区战略调兵：自盈余战区抽调精锐星夜驰援告急战区枢纽\(ctx.provinces[destHub].name)"
                        transfers.append(CrossTheaterTransfer(
                            armyId: donor.id, fromTheaterId: surItem.th.theaterId, toTheaterId: defItem.th.theaterId,
                            destinationProvinceIdx: destHub, troops: donor.troops, rationale: msg
                        ))
                        if donor.provinceIdx != destHub {
                            directives.append(MilitaryV2.TacticalDirective(
                                armyId: donor.id, targetProvinceIdx: destHub, role: .reliefColumn,
                                priority: 81.0, isRetreat: false, formationHint: "wedge", fieldOrderHint: "forcedMarch",
                                sourceModule: "StrategicReserveRedeploymentAI", rationale: msg
                            ))
                        }
                    }
                }
            }
        }

        return RedeploymentReport(
            nationId: ctx.nationId,
            day: ctx.day,
            theaterBalances: balances,
            transfers: transfers,
            idleHinterlandRecalledCount: recalledCount,
            directives: directives
        )
    }

    private static func pickTheaterReceptionHub(
        theater: FrontlineTopologyAI.TheaterRegion,
        fields: BattlefieldPotentialFieldAI.PotentialFields,
        ctx: MilitaryV2.NationBattleContext
    ) -> Int? {
        theater.friendlyFrontProvinces.max { a, b in
            let sa = fields.stagingRallyScore[a] + fields.supplySecurity[a] * 0.65 - (ctx.provinces[a].isUnderSiege ? 30.0 : 0.0)
            let sb = fields.stagingRallyScore[b] + fields.supplySecurity[b] * 0.65 - (ctx.provinces[b].isUnderSiege ? 30.0 : 0.0)
            return abs(sa - sb) > 1e-4 ? sa < sb : a > b
        }
    }
}
