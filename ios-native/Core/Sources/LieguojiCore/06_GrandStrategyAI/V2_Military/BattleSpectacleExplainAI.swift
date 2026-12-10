import Foundation

/// v39.2.1 兵法天枢 V2 · 模块 13：战场观赏性演出与态势解说导出引擎（Battle Spectacle & Explain AI）。
///
/// 核心职责：
/// 1. **结构化战局意图图层导出（`r.regimes.militaryV2Spectacle[nationId]`）**：
///    - 将八大兵法轴线、双翼钳形箭头、包围饺子圈焦点、星夜解围向量、跨海两栖路线、防线锚点与预备队枢纽
///      以极轻量 JSON 结构导出，供地图渲染层与国家军事面板直接展示「看得懂的大兵团艺术」；
/// 2. **克制节流的高光战报编年史（Major Operation Chronicle Headlines）**：
///    - 严格按每国 18 天冷却节流，仅在真正爆发经典战役节点（封口合围 ≥ 3,500 敌军、星夜解围保卫都城、
///      攻势受阻主动转轴破局、大军集结反攻围城）时写入一条简明扼要、文白雅致的中文战史简报，绝不刷屏！
/// 3. **战局观赏性指数自评（Spectacle Clarity Metrics）**：
///    - 供自动化验收测试量化评估 AI 战局的战役层次、协同度与反拉锯纪律。
public enum BattleSpectacleExplainAI {

    // MARK: - 1. 战局演出快照结构

    public struct SpectacleVector: Equatable, Sendable {
        public let fromProvinceId: String
        public let toProvinceId: String
        /// `"pincer"` / `"spearhead"` / `"relief"` / `"amphibious"` / `"raid"` / `"breakout"`
        public let kind: String
        public let label: String
    }

    public struct SpectacleSummary: Equatable, Sendable {
        public let nationId: String
        public let day: Int
        public let doctrineTitle: String
        public let phaseLabel: String
        public let generalArchetypeLabel: String
        public let headline: String
        public let vectors: [SpectacleVector]
        public let cauldronProvinceIds: [String]
        public let defenseAnchorIds: [String]
        public let reserveHubId: String?
        public let spectacleScore: Double
        public let emittedChronicle: Bool
    }

    // MARK: - 2. 战局演出导出与高光战报主入口

    public static func export(
        _ r: JS,
        ctx: MilitaryV2.NationBattleContext,
        campaign: CampaignDoctrinePlannerAI.OperationalCampaignPlan,
        allocation: ArmyGroupReserveAI.ForceAllocationPlan,
        encirclement: EncirclementBreakoutAI.EncirclementReport,
        siegeReport: SiegeReliefGarrisonAI.SiegeReliefReport,
        maritimeReport: MaritimeAmphibiousAI.MaritimeReport,
        coalition: CoalitionGeneralshipAI.CoalitionCoordinationReport
    ) -> SpectacleSummary {
        var vectors = [SpectacleVector]()

        // 1. 导出战役主攻与双翼钳形箭头
        for ax in campaign.axes.prefix(4) {
            guard ax.stagingProvinceIdx >= 0 && ax.stagingProvinceIdx < ctx.provinces.count,
                  let tgt = ax.objectiveChain.first, tgt >= 0 && tgt < ctx.provinces.count else { continue }
            let kind: String
            switch ax.role {
            case .flankingPincer:  kind = "pincer"
            case .logisticsRaider: kind = "raid"
            default:               kind = "spearhead"
            }
            vectors.append(SpectacleVector(
                fromProvinceId: ctx.provinces[ax.stagingProvinceIdx].id,
                toProvinceId: ctx.provinces[tgt].id,
                kind: kind,
                label: ax.label
            ))
        }

        // 2. 导出星夜解围会战箭头
        for rp in siegeReport.reliefPlans where rp.verdict == .dispatchImmediateRelief {
            if rp.stagingProvinceIdx >= 0 && rp.stagingProvinceIdx < ctx.provinces.count
                && rp.provinceIdx >= 0 && rp.provinceIdx < ctx.provinces.count {
                vectors.append(SpectacleVector(
                    fromProvinceId: ctx.provinces[rp.stagingProvinceIdx].id,
                    toProvinceId: ctx.provinces[rp.provinceIdx].id,
                    kind: "relief",
                    label: "星夜解围·\(ctx.provinces[rp.provinceIdx].name)"
                ))
            }
        }

        // 3. 导出濒危突围走廊箭头
        for bp in encirclement.breakoutPlans.prefix(2) {
            if bp.trappedProvinceIdx >= 0 && bp.trappedProvinceIdx < ctx.provinces.count
                && bp.breakoutStepIdx >= 0 && bp.breakoutStepIdx < ctx.provinces.count {
                vectors.append(SpectacleVector(
                    fromProvinceId: ctx.provinces[bp.trappedProvinceIdx].id,
                    toProvinceId: ctx.provinces[bp.breakoutStepIdx].id,
                    kind: "breakout",
                    label: "突出部突围"
                ))
            }
        }

        // 4. 导出两栖跳岛远征航线
        for op in maritimeReport.islandOperations.prefix(2) {
            if op.embarkProvinceIdx >= 0 && op.embarkProvinceIdx < ctx.provinces.count
                && op.targetProvinceIdx >= 0 && op.targetProvinceIdx < ctx.provinces.count {
                vectors.append(SpectacleVector(
                    fromProvinceId: ctx.provinces[op.embarkProvinceIdx].id,
                    toProvinceId: ctx.provinces[op.targetProvinceIdx].id,
                    kind: "amphibious",
                    label: "跨海\(op.stage.label)"
                ))
            }
        }

        let cauldronIds = encirclement.activeCauldronCenters
            .filter { $0 >= 0 && $0 < ctx.provinces.count }
            .map { ctx.provinces[$0].id }
        let anchorIds = campaign.anchorDefenseProvinces
            .filter { $0 >= 0 && $0 < ctx.provinces.count }
            .prefix(6)
            .map { ctx.provinces[$0].id }
        let hubId = allocation.reserveHubProvinceIdx
            .flatMap { $0 >= 0 && $0 < ctx.provinces.count ? ctx.provinces[$0].id : nil }

        // 5. 计算战局观赏性综合评分（战役轴线清晰度 + 合围/解围精彩度 + 预备队纵深 + 反拉锯纪律）
        var spectacle = 35.0
        spectacle += min(24.0, Double(vectors.count) * 6.0)
        if !cauldronIds.isEmpty { spectacle += 18.0 }
        if !siegeReport.activeReliefTargetProvinces.isEmpty { spectacle += 16.0 }
        if allocation.reserveShareActual >= 0.12 { spectacle += 10.0 }
        if !siegeReport.blockedTrickleTargetProvinces.isEmpty { spectacle += 8.0 }
        if !maritimeReport.islandOperations.isEmpty { spectacle += 10.0 }
        spectacle = MilitaryV2.clamp(spectacle, 0.0, 100.0)

        // 6. 写入结构化演出对象至 `r.regimes.militaryV2Spectacle[nationId]`
        if r.regimes.militaryV2Spectacle.isNull { r.regimes.militaryV2Spectacle = .object() }
        let o = JS.object()
        o.day = JS(ctx.day)
        o.doctrine = JS(campaign.doctrine.rawValue)
        o.doctrineTitle = JS(campaign.doctrine.title)
        o.phase = JS(campaign.phase.rawValue)
        o.phaseLabel = JS(campaign.phase.label)
        o.generalArchetype = JS(coalition.generalship.archetype.label)
        o.commander = JS(coalition.generalship.commanderName)
        o.headline = JS(campaign.headline)
        o.reserveShare = JS(allocation.reserveShareActual)
        o.reserveTrigger = JS(allocation.reserveTrigger.label)
        o.spectacleScore = JS(spectacle)
        o.cauldrons = .array(cauldronIds.map(JS.init))
        o.anchors = .array(anchorIds.map(JS.init))
        o.reserveHub = hubId.map(JS.init) ?? .null

        let vecArr = JS.array()
        for v in vectors.prefix(8) {
            let vo = JS.object()
            vo.from = JS(v.fromProvinceId)
            vo.to = JS(v.toProvinceId)
            vo.kind = JS(v.kind)
            vo.label = JS(v.label)
            vecArr.push(vo)
        }
        o.vectors = vecArr
        r.regimes.militaryV2Spectacle[ctx.nationId] = o

        // 7. 严格节流的高光战役简报（每国 ≥ 18 天至多 1 条，仅记录极具观赏性的大事件）
        let emitted = maybeEmitMajorHeadline(
            r,
            ctx: ctx,
            campaign: campaign,
            encirclement: encirclement,
            siegeReport: siegeReport,
            coalition: coalition
        )

        return SpectacleSummary(
            nationId: ctx.nationId,
            day: ctx.day,
            doctrineTitle: campaign.doctrine.title,
            phaseLabel: campaign.phase.label,
            generalArchetypeLabel: coalition.generalship.archetype.label,
            headline: campaign.headline,
            vectors: vectors,
            cauldronProvinceIds: cauldronIds,
            defenseAnchorIds: anchorIds,
            reserveHubId: hubId,
            spectacleScore: spectacle,
            emittedChronicle: emitted
        )
    }

    private static func maybeEmitMajorHeadline(
        _ r: JS,
        ctx: MilitaryV2.NationBattleContext,
        campaign: CampaignDoctrinePlannerAI.OperationalCampaignPlan,
        encirclement: EncirclementBreakoutAI.EncirclementReport,
        siegeReport: SiegeReliefGarrisonAI.SiegeReliefReport,
        coalition: CoalitionGeneralshipAI.CoalitionCoordinationReport
    ) -> Bool {
        if r.regimes.spectacleLogDay.isNull { r.regimes.spectacleLogDay = .object() }
        let lastDay = r.regimes.spectacleLogDay[ctx.nationId].safeOptionalInt ?? -999
        guard ctx.day - lastDay >= 18 else { return false }

        let nName = r.world.nations.asArray.first(where: { $0.fieldString("id") == ctx.nationId })?.fieldString("name") ?? ctx.nationId

        // 高光事件 1：成功合围大片敌军口袋（≥ 3,500 敌军被封死断供）
        if let bigPocket = encirclement.pocketOpportunities.first(where: { $0.isAlreadySealed && $0.trappedEnemyTroops >= 3_500.0 }),
           let firstPi = bigPocket.interiorProvinces.first, firstPi >= 0 && firstPi < ctx.provinces.count {
            let pName = ctx.provinces[firstPi].name
            r.regimes.spectacleLogDay[ctx.nationId] = JS(ctx.day)
            Daily.event(
                r, "battle",
                "\(nName)于\(pName)合围敌军大袋",
                "\(coalition.generalship.commanderName)指挥「\(campaign.doctrine.title)」，已将约 \(Int(bigPocket.trappedEnemyTroops)) 敌军封死在\(pName)断供口袋中，正展开向心肃清。"
            )
            return true
        }

        // 高光事件 2：主力星夜驰援拯救危急都城或重镇
        if let bigRelief = siegeReport.reliefPlans.first(where: { $0.verdict == .dispatchImmediateRelief && $0.urgencyScore >= 95.0 }) {
            let pName = ctx.provinces[bigRelief.provinceIdx].name
            r.regimes.spectacleLogDay[ctx.nationId] = JS(ctx.day)
            Daily.event(
                r, "battle",
                "\(nName)大军星夜驰援\(pName)",
                "赶在城防告破前，\(nName)集结 \(Int(bigRelief.availableReliefTroops)) 援军急行赴援，将与城内守备军里应外合痛击围城敌军。"
            )
            return true
        }

        // 高光事件 3：正面久攻不下后主动转轴换向奇袭新翼侧
        if campaign.justPivoted, let objIdx = campaign.primaryObjectiveProvinceIdx, objIdx >= 0 && objIdx < ctx.provinces.count {
            let pName = ctx.provinces[objIdx].name
            r.regimes.spectacleLogDay[ctx.nationId] = JS(ctx.day)
            Daily.event(
                r, "battle",
                "\(nName)转轴换向 · 改攻\(pName)",
                "原攻势轴线遇阻，\(coalition.generalship.commanderName)果断停止无谓消耗，切换为「\(campaign.doctrine.title)」挥师直指\(pName)。"
            )
            return true
        }

        return false
    }
}
