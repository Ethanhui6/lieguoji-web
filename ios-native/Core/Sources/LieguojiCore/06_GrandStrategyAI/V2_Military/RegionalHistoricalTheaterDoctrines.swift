import Foundation

/// v39.2.1 兵法天枢 V2 · 模块 36：十二大地缘战场地理学说与地形专项战术引擎（Regional Historical Theater Doctrines）。
///
/// 核心职责：
/// 不硬编码于任何单一静态地图，而是从真实州郡拓扑、水系、山脉、海港、生态群系与多向接触面几何中，
/// 自动将每个现役战区归类为**十二大历史地缘战区原型**（涵盖随机地图、玩家自制地图与全部历史剧本），
/// 并据此下发完全贴合该地理风貌的战法修正参数与特种军令：
/// 1. **中原四战平畴（Central Plains Crucible）**：高纵深机动、中央位置内线穿梭、大兵团双翼合围；
/// 2. **大江天堑南北（Great River Barrier）**：抢夺渡口桥头堡、半渡而击截杀、下游侧翼两栖绕渡；
/// 3. **秦岭阿尔卑斯险隘（Alpine Pass Labyrinth）**：锁死咽喉隘口、拒绝重装强撞高防山城、寻找河谷侧翼迂回；
/// 4. **大漠草原游牧走廊（Steppe Nomad Expanse）**：宽正面轻骑包抄、伪装后撤诱敌、深入粮道破袭；
/// 5. **列岛群岛海权链（Archipelago Island Chain）**：海权先导、夺港跳岛、打造永不沉没的岸防堡垒港；
/// 6. **半岛蜂腰咽喉（Peninsula Chokepoint）**：蜂腰封口死守、或海路跨过蜂腰直插敌后腹地；
/// 7. **大漠绿洲补给链（Desert Oasis Corridor）**：逐绿洲/高粮州跳跃推进、优先掐断敌唯一绿洲补给枢纽；
/// 8. **北国寒带针叶冰原（Boreal Taiga Winter Front）**：冬季筑猬防御、严禁深冬大兵团盲目深入耗尽补给；
/// 9. **水网泽国泥泞带（Marshland Swamp Belt）**：规避重装陷泥、控制干地高通达度堤道要冲；
/// 10. **沿海都会商港带（Coastal Metropolis Belt）**：陆海协同围城、重炮与舰队岸轰并用、防敌两栖突袭；
/// 11. **雨林季风游击前沿（Jungle Guerrilla Frontier）**：轻步兵前锋开路、小股多路防伏击、严禁超编堆叠；
/// 12. **四面受敌中枢十字路（Multi-Front Heartland Crossroads）**：内线集中兵力速战速决最弱一翼，其余方向依险固守。
public enum RegionalHistoricalTheaterDoctrines {

    // MARK: - 1. 十二大地缘战区原型与战法配置表

    public enum GeographicTheaterArchetype: String, Codable, CaseIterable, Sendable {
        case centralPlainsCrucible = "central_plains_crucible"
        case greatRiverBarrier = "great_river_barrier"
        case alpinePassLabyrinth = "alpine_pass_labyrinth"
        case steppeNomadExpanse = "steppe_nomad_expanse"
        case archipelagoIslandChain = "archipelago_island_chain"
        case peninsulaChokepoint = "peninsula_chokepoint"
        case desertOasisCorridor = "desert_oasis_corridor"
        case borealTaigaWinterFront = "boreal_taiga_winter_front"
        case marshlandSwampBelt = "marshland_swamp_belt"
        case coastalMetropolisBelt = "coastal_metropolis_belt"
        case jungleGuerrillaFrontier = "jungle_guerrilla_frontier"
        case multiFrontCrossroads = "multi_front_crossroads"

        public var title: String {
            switch self {
            case .centralPlainsCrucible:   return "中原平畴四战地"
            case .greatRiverBarrier:       return "大江天堑渡口线"
            case .alpinePassLabyrinth:     return "重山关隘险阻区"
            case .steppeNomadExpanse:      return "万里草原机动带"
            case .archipelagoIslandChain:  return "列岛海权跳板链"
            case .peninsulaChokepoint:     return "半岛蜂腰锁喉地"
            case .desertOasisCorridor:     return "大漠绿洲补给廊"
            case .borealTaigaWinterFront:  return "极北寒林冻土线"
            case .marshlandSwampBelt:      return "水网泽国堤道带"
            case .coastalMetropolisBelt:   return "沿海都会重镇群"
            case .jungleGuerrillaFrontier: return "密林季风伏击区"
            case .multiFrontCrossroads:    return "中枢多面十字路"
            }
        }
    }

    public struct ArchetypeDoctrineRules: Equatable, Sendable {
        public let archetype: GeographicTheaterArchetype
        /// 推荐本战区进攻锋矢宽度（同轴军团上限）。
        public let idealAttackWidth: Int
        /// 推荐本战区预备队占比修正（叠加在时代基准之上）。
        public let reserveRatioDelta: Double
        /// 对高速骑兵/机械化穿插的增益偏好。
        public let mobileWingWeight: Double
        /// 对重炮攻坚破城的增益偏好。
        public let siegeArtilleryWeight: Double
        /// 对大河/险隘防御守城的固守偏好。
        public let terrainHoldBias: Double
        /// 对切断敌补给咽喉的破袭偏好。
        public let logisticsRaidBias: Double
        /// 战区优先默认进攻阵型。
        public let preferredAttackFormation: String
        /// 战区优先默认防守阵型。
        public let preferredDefenseFormation: String
        /// 战区战略准则摘要（供战报解释）。
        public let tacticalMaxim: String
    }

    /// 获取全部 12 种地缘战区原型的精准战术规则矩阵。
    public static func rules(for archetype: GeographicTheaterArchetype) -> ArchetypeDoctrineRules {
        switch archetype {
        case .centralPlainsCrucible:
            return ArchetypeDoctrineRules(
                archetype: archetype,
                idealAttackWidth: 4,
                reserveRatioDelta: 0.02,
                mobileWingWeight: 1.32,
                siegeArtilleryWeight: 1.05,
                terrainHoldBias: 0.85,
                logisticsRaidBias: 1.18,
                preferredAttackFormation: "wedge",
                preferredDefenseFormation: "standard",
                tacticalMaxim: "平畴无险可凭，贵在主力机动会战与双翼钳形兜抄"
            )
        case .greatRiverBarrier:
            return ArchetypeDoctrineRules(
                archetype: archetype,
                idealAttackWidth: 3,
                reserveRatioDelta: 0.03,
                mobileWingWeight: 0.96,
                siegeArtilleryWeight: 1.24,
                terrainHoldBias: 1.38,
                logisticsRaidBias: 0.92,
                preferredAttackFormation: "phalanx",
                preferredDefenseFormation: "phalanx",
                tacticalMaxim: "依江列阵半渡而击，进攻须先夺稳固桥头堡再展大军"
            )
        case .alpinePassLabyrinth:
            return ArchetypeDoctrineRules(
                archetype: archetype,
                idealAttackWidth: 2,
                reserveRatioDelta: -0.02,
                mobileWingWeight: 0.72,
                siegeArtilleryWeight: 1.35,
                terrainHoldBias: 1.52,
                logisticsRaidBias: 1.05,
                preferredAttackFormation: "phalanx",
                preferredDefenseFormation: "phalanx",
                tacticalMaxim: "一夫当关万夫莫开，严忌轻兵仰攻坚隘，宜重炮轰关或绕谷迂回"
            )
        case .steppeNomadExpanse:
            return ArchetypeDoctrineRules(
                archetype: archetype,
                idealAttackWidth: 5,
                reserveRatioDelta: -0.02,
                mobileWingWeight: 1.55,
                siegeArtilleryWeight: 0.78,
                terrainHoldBias: 0.72,
                logisticsRaidBias: 1.48,
                preferredAttackFormation: "crane",
                preferredDefenseFormation: "skirmish",
                tacticalMaxim: "草原纵横千里，以高速翼侧大迂回与断粮袭扰拖垮笨重主力"
            )
        case .archipelagoIslandChain:
            return ArchetypeDoctrineRules(
                archetype: archetype,
                idealAttackWidth: 2,
                reserveRatioDelta: 0.04,
                mobileWingWeight: 0.88,
                siegeArtilleryWeight: 1.18,
                terrainHoldBias: 1.28,
                logisticsRaidBias: 1.10,
                preferredAttackFormation: "wedge",
                preferredDefenseFormation: "phalanx",
                tacticalMaxim: "先海权后登岸，死守良港跳板，严防海外孤军断供"
            )
        case .peninsulaChokepoint:
            return ArchetypeDoctrineRules(
                archetype: archetype,
                idealAttackWidth: 2,
                reserveRatioDelta: 0.03,
                mobileWingWeight: 0.92,
                siegeArtilleryWeight: 1.30,
                terrainHoldBias: 1.46,
                logisticsRaidBias: 1.20,
                preferredAttackFormation: "wedge",
                preferredDefenseFormation: "phalanx",
                tacticalMaxim: "扼守蜂腰颈口可拒十倍强敌，破局贵在集中重兵破喉或跨海越颈"
            )
        case .desertOasisCorridor:
            return ArchetypeDoctrineRules(
                archetype: archetype,
                idealAttackWidth: 2,
                reserveRatioDelta: -0.03,
                mobileWingWeight: 1.26,
                siegeArtilleryWeight: 0.90,
                terrainHoldBias: 1.14,
                logisticsRaidBias: 1.52,
                preferredAttackFormation: "skirmish",
                preferredDefenseFormation: "phalanx",
                tacticalMaxim: "大漠行军唯粮水为命，逐绿洲跳跃推进，先断敌水粮枢纽"
            )
        case .borealTaigaWinterFront:
            return ArchetypeDoctrineRules(
                archetype: archetype,
                idealAttackWidth: 3,
                reserveRatioDelta: 0.04,
                mobileWingWeight: 0.82,
                siegeArtilleryWeight: 1.08,
                terrainHoldBias: 1.34,
                logisticsRaidBias: 1.18,
                preferredAttackFormation: "standard",
                preferredDefenseFormation: "phalanx",
                tacticalMaxim: "寒林冻土宜筑据点猬防，深冬以逸待劳反击冒进冻馁之师"
            )
        case .marshlandSwampBelt:
            return ArchetypeDoctrineRules(
                archetype: archetype,
                idealAttackWidth: 2,
                reserveRatioDelta: 0.01,
                mobileWingWeight: 0.66,
                siegeArtilleryWeight: 1.12,
                terrainHoldBias: 1.44,
                logisticsRaidBias: 1.02,
                preferredAttackFormation: "skirmish",
                preferredDefenseFormation: "phalanx",
                tacticalMaxim: "泽国泥泞难展铁骑，必控高地干道堤岸并引敌入沼消耗"
            )
        case .coastalMetropolisBelt:
            return ArchetypeDoctrineRules(
                archetype: archetype,
                idealAttackWidth: 4,
                reserveRatioDelta: 0.02,
                mobileWingWeight: 1.05,
                siegeArtilleryWeight: 1.36,
                terrainHoldBias: 1.20,
                logisticsRaidBias: 1.12,
                preferredAttackFormation: "wedge",
                preferredDefenseFormation: "phalanx",
                tacticalMaxim: "商港都会财赋所系，陆军合围配合舰炮封港，严防背后抢滩"
            )
        case .jungleGuerrillaFrontier:
            return ArchetypeDoctrineRules(
                archetype: archetype,
                idealAttackWidth: 2,
                reserveRatioDelta: 0.01,
                mobileWingWeight: 0.74,
                siegeArtilleryWeight: 0.88,
                terrainHoldBias: 1.38,
                logisticsRaidBias: 1.32,
                preferredAttackFormation: "skirmish",
                preferredDefenseFormation: "skirmish",
                tacticalMaxim: "密林多伏忌大军拥挤，轻装分进清道并依托林区节节伏击"
            )
        case .multiFrontCrossroads:
            return ArchetypeDoctrineRules(
                archetype: archetype,
                idealAttackWidth: 3,
                reserveRatioDelta: 0.06,
                mobileWingWeight: 1.24,
                siegeArtilleryWeight: 1.10,
                terrainHoldBias: 1.22,
                logisticsRaidBias: 1.15,
                preferredAttackFormation: "wedge",
                preferredDefenseFormation: "phalanx",
                tacticalMaxim: "四战中枢贵在内线速决：重兵快刀先斩一翼，余面依险死守"
            )
        }
    }

    public struct TheaterGeographicProfile: Equatable, Sendable {
        public let theaterId: Int
        public let primaryArchetype: GeographicTheaterArchetype
        public let secondaryArchetype: GeographicTheaterArchetype?
        public let rules: ArchetypeDoctrineRules
        public let riverFraction: Double
        public let mountainFraction: Double
        public let portFraction: Double
        public let steppeFraction: Double
        public let desertFraction: Double
        public let forestJungleFraction: Double
        public let swampFraction: Double
        public let coldFraction: Double
        public let keyFeatureProvinces: [Int]
    }

    public struct RegionalDoctrineReport: Equatable, Sendable {
        public let nationId: String
        public let day: Int
        public let theaterProfiles: [TheaterGeographicProfile]
        public let directives: [MilitaryV2.TacticalDirective]
    }

    // MARK: - 2. 自动地理原型识别与战区定制军令总入口

    public static func analyzeAndApply(
        ctx: MilitaryV2.NationBattleContext,
        intel: MilitaryIntelligenceAI.TheaterIntelReport,
        topology: FrontlineTopologyAI.TopologyAnalysis,
        fields: BattlefieldPotentialFieldAI.PotentialFields,
        soa: WorldSoA
    ) -> RegionalDoctrineReport {
        guard !topology.theaters.isEmpty else {
            return RegionalDoctrineReport(nationId: ctx.nationId, day: ctx.day, theaterProfiles: [], directives: [])
        }

        var profiles = [TheaterGeographicProfile]()
        profiles.reserveCapacity(topology.theaters.count)
        var directives = [MilitaryV2.TacticalDirective]()
        var assignedArmies = Set<String>()

        for th in topology.theaters {
            let prof = classifyTheater(th, ctx: ctx, topology: topology, soa: soa)
            profiles.append(prof)

            let thDirectives = emitRegionalSpecialDirectives(
                profile: prof,
                theater: th,
                ctx: ctx,
                intel: intel,
                topology: topology,
                fields: fields,
                usedArmies: &assignedArmies,
                soa: soa
            )
            directives.append(contentsOf: thDirectives)
        }

        return RegionalDoctrineReport(
            nationId: ctx.nationId,
            day: ctx.day,
            theaterProfiles: profiles,
            directives: directives
        )
    }

    // MARK: - 3. 战区地形谱特征提取与原型分类器

    private static func classifyTheater(
        _ theater: FrontlineTopologyAI.TheaterRegion,
        ctx: MilitaryV2.NationBattleContext,
        topology: FrontlineTopologyAI.TopologyAnalysis,
        soa: WorldSoA
    ) -> TheaterGeographicProfile {
        let allProvs = Array(Set(theater.friendlyFrontProvinces).union(theater.enemyFrontProvinces)).sorted()
        let n = max(1.0, Double(allProvs.count))

        var riverCnt = 0.0
        var mtnCnt = 0.0
        var portCnt = 0.0
        var steppeCnt = 0.0
        var desertCnt = 0.0
        var jungleCnt = 0.0
        var swampCnt = 0.0
        var coldCnt = 0.0
        var highPopPortCnt = 0.0
        var chokeCnt = 0.0

        for pi in allProvs {
            let p = ctx.provinces[pi]
            if p.terrain.hasMajorRiver { riverCnt += 1.0 }
            if p.terrain.isMountain { mtnCnt += 1.0 }
            if p.isPort {
                portCnt += 1.0
                if p.population >= 45_000.0 { highPopPortCnt += 1.0 }
            }
            switch p.terrain.biomeId {
            case 1, 2: desertCnt += 1.0
            case 3, 4: steppeCnt += 1.0
            case 5, 6, 7, 8: jungleCnt += 1.0
            case 9, 10, 11: coldCnt += 1.0
            case 12: swampCnt += 1.0
            default: break
            }
            if topology.friendlyArticulationProvinces.contains(pi) || topology.enemyArticulationProvinces.contains(pi) {
                chokeCnt += 1.0
            }
        }

        let riverF = riverCnt / n
        let mtnF = mtnCnt / n
        let portF = portCnt / n
        let steppeF = steppeCnt / n
        let desertF = desertCnt / n
        let jungleF = jungleCnt / n
        let swampF = swampCnt / n
        let coldF = coldCnt / n
        let chokeF = chokeCnt / n

        // 为 12 种原型打分，选取主原型与次原型
        var scores: [(GeographicTheaterArchetype, Double)] = [
            (.archipelagoIslandChain, (theater.isOverseasTheater ? 65.0 : 0.0) + portF * 58.0),
            (.alpinePassLabyrinth, mtnF * 88.0 + chokeF * 24.0),
            (.greatRiverBarrier, riverF * 82.0 + (riverF >= 0.30 ? 15.0 : 0.0)),
            (.peninsulaChokepoint, chokeF * 66.0 + portF * 28.0 + (allProvs.count <= 8 ? 14.0 : 0.0)),
            (.steppeNomadExpanse, steppeF * 80.0 - mtnF * 25.0 - swampF * 20.0),
            (.desertOasisCorridor, desertF * 90.0),
            (.borealTaigaWinterFront, coldF * 84.0 + (WorldSeason.of(month: ctx.month) == .winter ? 18.0 : 0.0)),
            (.marshlandSwampBelt, swampF * 95.0),
            (.jungleGuerrillaFrontier, jungleF * 76.0),
            (.coastalMetropolisBelt, (highPopPortCnt / n) * 70.0 + portF * 34.0),
            (.multiFrontCrossroads, topology.activeFrontCount >= 2 && topology.hasInteriorLinesAdvantage ? (32.0 + Double(topology.activeFrontCount) * 14.0) : 0.0),
            (.centralPlainsCrucible, 28.0 + steppeF * 22.0 + (1.0 - mtnF - swampF - desertF) * 24.0)
        ]

        scores.sort { a, b in
            if abs(a.1 - b.1) > 1e-4 { return a.1 > b.1 }
            return a.0.rawValue < b.0.rawValue
        }

        let primary = scores[0].0
        let secondary: GeographicTheaterArchetype? = (scores.count >= 2 && scores[1].1 >= scores[0].1 * 0.72 && scores[1].1 >= 26.0)
            ? scores[1].0
            : nil

        // 提取该地理原型下的核心地形关键州（关隘/渡口/绿洲/海港/干道）
        let keyFeatures = extractKeyFeatureProvinces(
            archetype: primary,
            provinces: allProvs,
            ctx: ctx,
            topology: topology,
            soa: soa
        )

        return TheaterGeographicProfile(
            theaterId: theater.theaterId,
            primaryArchetype: primary,
            secondaryArchetype: secondary,
            rules: rules(for: primary),
            riverFraction: riverF,
            mountainFraction: mtnF,
            portFraction: portF,
            steppeFraction: steppeF,
            desertFraction: desertF,
            forestJungleFraction: jungleF,
            swampFraction: swampF,
            coldFraction: coldF,
            keyFeatureProvinces: keyFeatures
        )
    }

    private static func extractKeyFeatureProvinces(
        archetype: GeographicTheaterArchetype,
        provinces: [Int],
        ctx: MilitaryV2.NationBattleContext,
        topology: FrontlineTopologyAI.TopologyAnalysis,
        soa: WorldSoA
    ) -> [Int] {
        var scored = [(pi: Int, sc: Double)]()
        for pi in provinces {
            let p = ctx.provinces[pi]
            let deg = Int(soa.adjOffsets[pi + 1] - soa.adjOffsets[pi])
            var sc = 0.0
            switch archetype {
            case .greatRiverBarrier:
                if p.terrain.hasMajorRiver { sc += 45.0 + Double(deg) * 5.0 }
            case .alpinePassLabyrinth:
                if p.terrain.isMountain { sc += 38.0 + p.defenseLevel * 7.0 }
                if topology.friendlyArticulationProvinces.contains(pi) || topology.enemyArticulationProvinces.contains(pi) { sc += 42.0 }
            case .desertOasisCorridor:
                sc += (p.grain / 150.0) + (p.isPort ? 30.0 : 0.0) + p.terrain.supplyThroughput * 28.0
            case .peninsulaChokepoint:
                if topology.friendlyArticulationProvinces.contains(pi) || topology.enemyArticulationProvinces.contains(pi) { sc += 65.0 }
                if p.isPort { sc += 25.0 }
            case .archipelagoIslandChain, .coastalMetropolisBelt:
                if p.isPort { sc += 48.0 + min(30.0, p.population / 3000.0) }
            case .marshlandSwampBelt:
                if p.terrain.biomeId != 12 { sc += 42.0 + p.terrain.mobileSpeedFactor * 20.0 } // 高地干道最为珍贵
            case .steppeNomadExpanse:
                if p.grain >= 3500.0 || deg >= 5 { sc += 34.0 + Double(deg) * 4.0 }
            case .borealTaigaWinterFront:
                sc += p.defenseLevel * 10.0 + p.grain / 200.0
            case .jungleGuerrillaFrontier:
                sc += p.terrain.ambushBonus * 90.0 + (p.isPort ? 22.0 : 0.0)
            case .centralPlainsCrucible, .multiFrontCrossroads:
                sc += Double(deg) * 8.0 + (p.isCapital ? 60.0 : 0.0) + p.population / 4500.0
            }
            if sc > 18.0 { scored.append((pi, sc)) }
        }
        scored.sort { a, b in
            if abs(a.sc - b.sc) > 1e-4 { return a.sc > b.sc }
            return a.pi < b.pi
        }
        return Array(scored.prefix(5).map(\.pi))
    }

    // MARK: - 4. 地缘专项战术军令生成器

    private static func emitRegionalSpecialDirectives(
        profile: TheaterGeographicProfile,
        theater: FrontlineTopologyAI.TheaterRegion,
        ctx: MilitaryV2.NationBattleContext,
        intel: MilitaryIntelligenceAI.TheaterIntelReport,
        topology: FrontlineTopologyAI.TopologyAnalysis,
        fields: BattlefieldPotentialFieldAI.PotentialFields,
        usedArmies: inout Set<String>,
        soa: WorldSoA
    ) -> [MilitaryV2.TacticalDirective] {
        var out = [MilitaryV2.TacticalDirective]()
        let enemySet = Set(ctx.enemyNationIndices)
        let theaterFriendly = Set(theater.friendlyFrontProvinces)
        let theaterEnemy = Set(theater.enemyFrontProvinces)

        // 找出隶属或贴近本战区的己方机动军团
        let localArmies = ctx.myArmies.filter { a in
            !usedArmies.contains(a.id) && !a.isManual && !a.isEmbarked && !a.isRetreating && a.troops >= 600.0
                && (theaterFriendly.contains(a.provinceIdx) || hypot(a.x - theater.centerX, a.y - theater.centerY) <= 180.0)
        }
        guard !localArmies.isEmpty else { return [] }

        switch profile.primaryArchetype {
        case .desertOasisCorridor:
            // 大漠绿洲战法：优先夺控敌方高粮补给绿洲，并派轻兵护住己方关键绿洲
            if let enemyOasis = profile.keyFeatureProvinces.first(where: { pi in
                enemySet.contains(ctx.provinces[pi].controllerIdx) && theaterEnemy.contains(pi)
            }) {
                let ep = ctx.provinces[enemyOasis]
                let estDef = ep.enemyTroops + ep.garrisonTroops
                if let raider = localArmies.first(where: { $0.tacticalClass == .fastMobile && $0.troops >= estDef * 1.15 && $0.supplies >= 55.0 }) {
                    usedArmies.insert(raider.id)
                    out.append(MilitaryV2.TacticalDirective(
                        armyId: raider.id,
                        targetProvinceIdx: enemyOasis,
                        role: .logisticsRaider,
                        priority: 69.5,
                        isRetreat: false,
                        formationHint: "skirmish",
                        fieldOrderHint: "forcedMarch",
                        sourceModule: "RegionalHistoricalTheaterDoctrines",
                        rationale: "大漠绿洲战法：奔袭夺取敌水粮绿洲枢纽\(ep.name)，令敌荒漠主力断水渴溃"
                    ))
                }
            }

        case .peninsulaChokepoint, .alpinePassLabyrinth:
            // 半岛蜂腰 / 险隘迷宫战法：牢牢钉死己方割点隘口，并用重炮压制敌低防谷口
            if let friendlyChoke = profile.keyFeatureProvinces.first(where: { pi in
                ctx.provinces[pi].controllerIdx == ctx.nationIdx
                    && ctx.provinces[pi].friendlyTroops < max(1800.0, fields.threat[pi] * 4500.0)
            }) {
                if let guardArmy = localArmies.first(where: { $0.tacticalClass == .lineInfantry || $0.tacticalClass == .militiaGarrison || $0.tacticalClass == .heavyShock }) {
                    usedArmies.insert(guardArmy.id)
                    out.append(MilitaryV2.TacticalDirective(
                        armyId: guardArmy.id,
                        targetProvinceIdx: friendlyChoke,
                        role: .pinningFixer,
                        priority: 73.0,
                        isRetreat: false,
                        formationHint: "phalanx",
                        fieldOrderHint: "entrench",
                        sourceModule: "RegionalHistoricalTheaterDoctrines",
                        rationale: "\(profile.primaryArchetype.title)：死锁战略咽喉\(ctx.provinces[friendlyChoke].name)，以一当十拒敌于关外"
                    ))
                }
            }

        case .marshlandSwampBelt, .jungleGuerrillaFrontier:
            // 沼泽/密林战法：将深陷泥沼或丛林高危区的重装/骑兵转调至干地堤道或林缘伏击点
            for a in localArmies where a.tacticalClass == .fastMobile || a.tacticalClass == .heavyShock {
                guard a.provinceIdx >= 0 && a.provinceIdx < ctx.provinces.count else { continue }
                let curP = ctx.provinces[a.provinceIdx]
                if curP.terrain.biomeId == 12 || curP.terrain.biomeId == 7 || curP.terrain.biomeId == 8 {
                    let s = Int(soa.adjOffsets[a.provinceIdx]), e = Int(soa.adjOffsets[a.provinceIdx + 1])
                    var dryTarget = -1
                    var bestMob = curP.terrain.mobileSpeedFactor + 0.12
                    for edge in s..<e {
                        let nb = Int(soa.adjList[edge])
                        let np = ctx.provinces[nb]
                        guard np.controllerIdx == ctx.nationIdx && !np.isUnderSiege else { continue }
                        if np.terrain.mobileSpeedFactor > bestMob {
                            bestMob = np.terrain.mobileSpeedFactor
                            dryTarget = nb
                        }
                    }
                    if dryTarget >= 0 {
                        usedArmies.insert(a.id)
                        out.append(MilitaryV2.TacticalDirective(
                            armyId: a.id,
                            targetProvinceIdx: dryTarget,
                            role: .strategicReserve,
                            priority: 61.5,
                            isRetreat: false,
                            formationHint: "skirmish",
                            fieldOrderHint: "normal",
                            sourceModule: "RegionalHistoricalTheaterDoctrines",
                            rationale: "\(profile.primaryArchetype.title)：铁骑重装避开泥沼密林，抢占干道枢纽\(ctx.provinces[dryTarget].name)"
                        ))
                        break
                    }
                }
            }

        case .steppeNomadExpanse:
            // 草原机动战法：挑选轻骑集群绕过敌正中重兵，直扑敌薄弱侧翼大城/粮仓
            if let softFlank = theater.enemyFrontProvinces.filter({ pi in
                let p = ctx.provinces[pi]
                let cell = intel.cellsByProvince[pi]
                let est = max(p.enemyTroops, cell?.estimatedEnemyTroops ?? 0.0) + p.garrisonTroops
                return enemySet.contains(p.controllerIdx) && p.terrain.mobileSpeedFactor >= 1.0 && est < 2600.0 && p.defenseLevel <= 2.5
            }).max(by: { a, b in
                let sa = ctx.provinces[a].grain * 0.01 + fields.encirclement[a] * 35.0
                let sb = ctx.provinces[b].grain * 0.01 + fields.encirclement[b] * 35.0
                if abs(sa - sb) > 1e-4 { return sa < sb }
                return a > b
            }) {
                if let cav = localArmies.first(where: { $0.tacticalClass == .fastMobile && $0.troops >= 1400.0 && $0.supplies >= 50.0 }) {
                    usedArmies.insert(cav.id)
                    out.append(MilitaryV2.TacticalDirective(
                        armyId: cav.id,
                        targetProvinceIdx: softFlank,
                        role: .flankingPincer,
                        priority: 68.5,
                        isRetreat: false,
                        formationHint: "crane",
                        fieldOrderHint: "forcedMarch",
                        sourceModule: "RegionalHistoricalTheaterDoctrines",
                        rationale: "草原游牧战法：铁骑大迂回直扑敌薄弱侧翼粮区\(ctx.provinces[softFlank].name)"
                    ))
                }
            }

        case .borealTaigaWinterFront:
            // 寒林冻土深冬战法：冬季于坚固高粮据点筑猬待机，严防孤军深入极寒失给
            if WorldSeason.of(month: ctx.month) == .winter {
                if let hedge = profile.keyFeatureProvinces.first(where: { ctx.provinces[$0].controllerIdx == ctx.nationIdx && fields.threat[$0] > 0.25 }) {
                    if let defArmy = localArmies.first(where: { $0.troops >= 1200.0 }) {
                        usedArmies.insert(defArmy.id)
                        out.append(MilitaryV2.TacticalDirective(
                            armyId: defArmy.id,
                            targetProvinceIdx: hedge,
                            role: .pinningFixer,
                            priority: 67.0,
                            isRetreat: false,
                            formationHint: "phalanx",
                            fieldOrderHint: "entrench",
                            sourceModule: "RegionalHistoricalTheaterDoctrines",
                            rationale: "极北寒冬猬防：依托粮城\(ctx.provinces[hedge].name)构筑防寒据点以逸待劳"
                        ))
                    }
                }
            }

        case .coastalMetropolisBelt, .archipelagoIslandChain:
            // 沿海都会/列岛战法：确保高人口港口不被抽空，防敌跨海奇袭
            if let keyPort = profile.keyFeatureProvinces.first(where: { pi in
                let p = ctx.provinces[pi]
                return p.controllerIdx == ctx.nationIdx && p.isPort && p.friendlyTroops < 1200.0 && (intel.amphibiousAlertActive || fields.threat[pi] > 0.28)
            }) {
                if let portGuard = localArmies.first(where: { $0.tacticalClass == .militiaGarrison || $0.tacticalClass == .lineInfantry }) {
                    usedArmies.insert(portGuard.id)
                    out.append(MilitaryV2.TacticalDirective(
                        armyId: portGuard.id,
                        targetProvinceIdx: keyPort,
                        role: .coastalDefense,
                        priority: 69.0,
                        isRetreat: false,
                        formationHint: "phalanx",
                        fieldOrderHint: "entrench",
                        sourceModule: "RegionalHistoricalTheaterDoctrines",
                        rationale: "\(profile.primaryArchetype.title)：重兵卫戍关键都会商港\(ctx.provinces[keyPort].name)防敌抢滩"
                    ))
                }
            }

        case .greatRiverBarrier, .centralPlainsCrucible, .multiFrontCrossroads:
            // 大江/中原/多面中枢：识别敌方防线最突出的渡口或枢纽，集中精锐实施重点打击
            if let hub = profile.keyFeatureProvinces.first(where: { pi in
                enemySet.contains(ctx.provinces[pi].controllerIdx) && theaterEnemy.contains(pi) && ctx.provinces[pi].defenseLevel <= 3.5
            }) {
                let hp = ctx.provinces[hub]
                let estDef = hp.enemyTroops + hp.garrisonTroops
                if let spear = localArmies.first(where: { ($0.tacticalClass == .eliteGuard || $0.tacticalClass == .heavyShock) && $0.troops >= estDef * 1.28 }) {
                    usedArmies.insert(spear.id)
                    out.append(MilitaryV2.TacticalDirective(
                        armyId: spear.id,
                        targetProvinceIdx: hub,
                        role: .mainSpearhead,
                        priority: 66.5,
                        isRetreat: false,
                        formationHint: profile.rules.preferredAttackFormation,
                        fieldOrderHint: "normal",
                        sourceModule: "RegionalHistoricalTheaterDoctrines",
                        rationale: "\(profile.primaryArchetype.title)：精锐锋矢直插交通要冲\(hp.name)掌握战役主动"
                    ))
                }
            }
        }

        return out
    }
}
