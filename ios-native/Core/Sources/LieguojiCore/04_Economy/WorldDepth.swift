import Foundation

/// 第二大包核心深度玩法引擎（App 规则专用，网页黄金对照零影响）：
/// 1. 州郡五类基建槽（农田水利 / 商市驿站 / 关隘要塞 / 船坞港湾 / 学院工坊，各 0–3 级）与特产实体联动；
/// 2. 四线时代科技演进（军备 / 航海 / 农商 / 治政，1–5 阶，自然研发＋拨款突破）；
/// 3. 外交国际信誉度（0…100，履约加分、背盟暴跌，影响好感与缔约成功率）；
/// 4. 16 组多阶段因果事件链（含二阶段延迟因果回响，100% 写入账本影响真实推演）；
/// 5. 全核心数值透明拆解（Unciv / P 社风格）与宣战前敌我双边实力对比卡。
public enum WorldDepth {
    // MARK: - 1. 州郡五类基建槽

    public enum InfraSlot: String, CaseIterable, Sendable {
        case irrigation = "irrigation" // 农田水利
        case market     = "market"     // 商市驿站
        case fortress   = "fortress"   // 关隘要塞
        case shipyard   = "shipyard"   // 船坞港湾
        case academy    = "academy"    // 学院工坊

        public var label: String {
            switch self {
            case .irrigation: return "农田水利"
            case .market:     return "商市驿站"
            case .fortress:   return "关隘要塞"
            case .shipyard:   return "船坞港湾"
            case .academy:    return "学院工坊"
            }
        }
        public var short: String {
            switch self {
            case .irrigation: return "水利"
            case .market:     return "商市"
            case .fortress:   return "要塞"
            case .shipyard:   return "船坞"
            case .academy:    return "学院"
            }
        }
        public var effectNote: String {
            switch self {
            case .irrigation: return "每级：州粮产 +14% · 人口上限 +10% · 补给恢复加速"
            case .market:     return "每级：州商税 +16% · 贸易繁荣度提升"
            case .fortress:   return "每级：州城防 +1 级 · 守军抗围与防御增强"
            case .shipyard:   return "每级（沿海）：舰队泊位上限提升 · 造舰修船提速 · 海运运力 +1"
            case .academy:    return "每级：每月四线科技点 +4 · 州治理增效"
            }
        }
        public func cost(nextLevel: Int) -> Double {
            let base: Double = (self == .shipyard || self == .fortress) ? 180 : 140
            return (base * Double(nextLevel)).rounded()
        }
    }

    public static func infraLevel(_ r: JS, provinceId: String, slot: InfraSlot) -> Int {
        guard !r.regimes.isNull, !r.regimes.infra.isNull, !r.regimes.infra[provinceId].isNull else { return 0 }
        return max(0, min(3, r.regimes.infra[provinceId][slot.rawValue].safeOptionalInt ?? 0))
    }

    /// v16.10.0 工业/现代铁路战略机动加速：一战/二战/现代或农商科技 ≥ 4 阶时，在己方控制且后勤通畅的本土州郡行军享 +14%～+32% 铁路网机动加成。
    public static func eraRailSpeedMultiplier(_ r: JS, nation: String, provinceIndex: Int, soa: WorldSoA) -> Double {
        guard UnitKinds.enabled, !r.regimes.isNull, r.regimes.enabled.isTruthy else { return 1.0 }
        let era = HistoricalEra.current(r)
        let ecoLvl = techLevel(r, nation: nation, branch: .economy)
        guard era == .ww1 || era == .ww2 || era == .modern || ecoLvl >= 4 else { return 1.0 }
        guard provinceIndex >= 0, provinceIndex < soa.provinceCount,
              let nIdx = soa.nationIndex[nation], Int(soa.provController[provinceIndex]) == nIdx else { return 1.0 }
        let pid = r.world.provinces[provinceIndex].id.asString
        let mktLvl = infraLevel(r, provinceId: pid, slot: .market)
        let eraBase: Double = {
            switch era {
            case .modern: return 1.24
            case .ww2:    return 1.20
            case .ww1:    return 1.15
            default:      return 1.12
            }
        }()
        let techBonus = Double(max(0, ecoLvl - 3)) * 0.025
        let hubBonus = Double(mktLvl) * 0.025
        return min(1.34, eraBase + techBonus + hubBonus)
    }

    /// v16.10.0 时代重炮与机械化攻坚破防倍率：火器/一战/二战/现代（或军备科技 ≥ 3 阶）攻打高防要塞（城防 ≥ 2）享真实重炮破垒加成（+10%～+35%）。
    public static func eraArtilleryFortBreach(_ r: JS, attacker: String, provinceDefense: Double) -> Double {
        guard UnitKinds.enabled, !r.regimes.isNull, r.regimes.enabled.isTruthy, provinceDefense >= 2.0 else { return 1.0 }
        let era = HistoricalEra.current(r)
        let milLvl = techLevel(r, nation: attacker, branch: .military)
        let eraBase: Double = {
            switch era {
            case .modern:    return 1.24
            case .ww2:       return 1.20
            case .ww1:       return 1.15
            case .gunpowder: return 1.10
            default:         return milLvl >= 3 ? 1.06 : 1.0
            }
        }()
        guard eraBase > 1.0 else { return 1.0 }
        let techExtra = Double(max(0, milLvl - 2)) * 0.03
        return min(1.35, eraBase + techExtra)
    }

    /// v26.0.0/v39.0.8：支持传入预定位 `province`、预缓存 `grandStrategyMult`、`cityByProv` 与 `stateCultureOverride`，彻底消除月结 560×560 扫描与 `[Share]` 临时分配！
    public static func provinceTaxMultiplier(_ r: JS, provinceId: String, province preProv: JS? = nil, grandStrategyMult: Double? = nil, cityByProv: [String: [JS]]? = nil, stateCultureOverride: String? = nil) -> Double {
        let mkt = infraLevel(r, provinceId: provinceId, slot: .market)
        let acad = infraLevel(r, provinceId: provinceId, slot: .academy)
        var mult = 1.0 + Double(mkt) * 0.16 + Double(acad) * 0.04
        // 战略特产「海盐(5) / 丝绸(6) / 香料(8)」带来产区商税 +18%
        let sp = Trade.of(r, provinceId)
        if sp == 5 || sp == 6 || sp == 8 { mult *= 1.18 }
        if UnitKinds.enabled, !r.regimes.isNull, r.regimes.enabled.isTruthy {
            let resolvedProv: JS?
            if let preProv {
                resolvedProv = preProv
            } else if let idx = RunWindow.provinceIndexById(r)[provinceId], idx < r.world.provinces.length {
                resolvedProv = r.world.provinces[idx]
            } else {
                resolvedProv = nil
            }
            if let prov = resolvedProv {
                mult *= Demographics.taxMultiplierFast(r, province: prov, cityByProv: cityByProv, stateCultureOverride: stateCultureOverride)
                if let lm = HistoricalDepthV176.landmark(in: r, province: prov) {
                    mult *= (1.0 + lm.taxBonusPct / 100.0)
                }
                if let gs = grandStrategyMult {
                    mult *= gs
                } else if let ctrl = prov.controller.optionalString, !ctrl.isEmpty {
                    mult *= HistoricalDepthV176.grandStrategy(r, nationId: ctrl).taxMultiplier
                }
            }
        }
        return mult
    }

    public static func provinceGrainMultiplier(_ r: JS, provinceId: String) -> Double {
        let irr = infraLevel(r, provinceId: provinceId, slot: .irrigation)
        var mult = 1.0 + Double(irr) * 0.14
        if Trade.of(r, provinceId) == 0 { mult *= 1.15 } // 特产「粮食」
        return mult
    }

    public static func nationAcademyPoints(_ r: JS, nation: String) -> Int {
        guard !r.regimes.isNull, !r.regimes.infra.isNull else { return 0 }
        var total = 0
        for p in Regimes.monthLand(r, nation) {
            total += infraLevel(r, provinceId: p.id.asString, slot: .academy) * 4
        }
        return total
    }

    // MARK: - 2. 四线时代科技演进

    public enum TechBranch: String, CaseIterable, Sendable {
        case military   = "military"   // 军备
        case naval      = "naval"      // 航海
        case economy    = "economy"    // 农商
        case statecraft = "statecraft" // 治政

        public var label: String {
            switch self {
            case .military:   return "军备兵学"
            case .naval:      return "航海造船"
            case .economy:    return "农商工坊"
            case .statecraft: return "治政典章"
            }
        }
        public var short: String {
            switch self {
            case .military:   return "军备"
            case .naval:      return "航海"
            case .economy:    return "农商"
            case .statecraft: return "治政"
            }
        }
        public func tierName(_ lvl: Int, era: HistoricalEra? = nil) -> String {
            let names: [String]
            switch (self, era) {
            case (.military, .antiquity):
                names = ["青铜戈戟", "车阵方旅", "强弩锐士", "百炼铁兵", "虎贲精骑", "天子六军"]
            case (.military, .medieval):
                names = ["府兵长枪", "陌刀劲卒", "具装铁骑", "神臂劲弩", "震天火器", "禁军神机"]
            case (.military, .ww2):
                names = ["拉栓步兵师", "反坦野炮师", "中型坦克群", "重坦合成军", "机械化闪击", "喷气空地协同"]
            case (.military, .modern):
                names = ["常规摩步师", "重装坦克旅", "合成机械化", "精确制导炮", "隐身空地一体", "信息化合成军"]
            case (.military, .ww1):
                names = ["老式步枪师", "重机枪堑壕", "重炮弹幕群", "突击风暴队", "早期装甲坦", "空地联合攻势"]
            case (.military, .gunpowder):
                names = ["火绳步兵团", "燧发线列阵", "滑膛野战炮", "胸甲突击骑", "拿破仑炮兵群", "近卫军团体系"]
            case (.naval, .antiquity):
                names = ["艨艟快舟", "戈船水卒", "楼船斗舰", "撞角战舰", "连舫大舰", "沧海王师"]
            case (.naval, .medieval):
                names = ["近岸桨帆", "拍竿斗舰", "车轮战船", "沙船福船", "广船宝舰", "沧溟水师"]
            case (.naval, .ww2), (.naval, .modern):
                names = ["近海炮艇队", "驱逐护航队", "重巡洋舰队", "无畏战列舰", "舰队航母群", "核动力特混编队"]
            case (.naval, .ww1):
                names = ["鱼雷快艇队", "防护巡洋舰", "前无畏舰队", "无畏战列舰", "超无畏主力", "潜艇航空协同"]
            case (.economy, .antiquity), (.economy, .medieval):
                names = ["井田农耕", "水利垦荒", "盐铁官营", "商帮市舶", "工坊行会", "盛世府库"]
            case (.economy, .ww2), (.economy, .modern):
                names = ["手工作坊", "轻工纺织", "基础铁路网", "重工兵工厂", "全国战时总产", "超级军工复合体"]
            case (.statecraft, .antiquity), (.statecraft, .medieval):
                names = ["宗法旧制", "郡县考课", "三省六部", "度支预算", "文官常任", "大一统典章"]
            case (.military, _):
                names = ["冷兵方阵", "精钢甲胄", "火绳燧发", "线列野炮", "近代总参", "机械化合成军"]
            case (.naval, _):
                names = ["近岸桨帆", "远洋风帆", "舷侧战列", "铁甲蒸汽", "远洋巨舰", "航母特混舰队"]
            case (.economy, _):
                names = ["传统农耕", "水利垦荒", "商帮市舶", "工坊行会", "近代实业", "重工战时体系"]
            case (.statecraft, _):
                names = ["宗法旧制", "考课察举", "度支预算", "文官常任", "现代法典", "总参统帅体制"]
            }
            return names[max(0, min(names.count - 1, lvl - 1))]
        }
        public var perLevelEffect: String {
            switch self {
            case .military:   return "每阶：全军攻防 +5% · 攻城破防 +6% · 显著放大代差碾压"
            case .naval:      return "每阶：水师火力 +7% · 造舰耗时 −8% · 跨海运力 +1"
            case .economy:    return "每阶：月度岁入 +6% · 工业战力提升 · 6 阶解锁战略核研"
            case .statecraft: return "每阶：腐化压力 −4 · 国运稳健 +0.4/年 · 治理增效"
            }
        }
    }

    public static func techBook(_ r: JS, nation: String) -> JS {
        if r.regimes.tech.isNull { r.regimes.tech = .object() }
        if r.regimes.tech[nation].isNull {
            let t = JS.object()
            for b in TechBranch.allCases {
                let row = JS.object()
                row.level = JS(1)
                row.progress = JS(0)
                t[b.rawValue] = row
            }
            r.regimes.tech[nation] = t
        }
        return r.regimes.tech[nation]
    }

    public static func techLevel(_ r: JS, nation: String, branch: TechBranch) -> Int {
        guard !r.regimes.isNull, !r.regimes.tech.isNull, !r.regimes.tech[nation].isNull else { return 1 }
        return max(1, min(6, r.regimes.tech[nation][branch.rawValue].level.safeOptionalInt ?? 1))
    }

    public static func techProgress(_ r: JS, nation: String, branch: TechBranch) -> Int {
        guard !r.regimes.isNull, !r.regimes.tech.isNull, !r.regimes.tech[nation].isNull else { return 0 }
        return max(0, min(100, r.regimes.tech[nation][branch.rawValue].progress.safeOptionalInt ?? 0))
    }

    // MARK: - 3. 外交国际信誉度（0…100）

    public static func reputation(_ r: JS, nation: String) -> Int {
        guard !r.regimes.isNull, !r.regimes.reputation.isNull,
              let v = r.regimes.reputation[nation].optionalNumber, v.isFinite else { return 70 }
        return max(0, min(100, Int(v.rounded())))
    }

    public static func reputationLabel(_ score: Int) -> String {
        if score >= 85 { return "信义昭著" }
        if score >= 68 { return "恪守盟约" }
        if score >= 48 { return "毁誉参半" }
        if score >= 28 { return "背信寡恩" }
        return "天下共弃"
    }

    public static func adjustReputation(_ r: JS, nation: String, delta: Int, reason: String? = nil) {
        guard !r.regimes.isNull else { return }
        if r.regimes.reputation.isNull { r.regimes.reputation = .object() }
        let cur = reputation(r, nation: nation)
        let next = max(0, min(100, cur + delta))
        r.regimes.reputation[nation] = JS(next)
        if let reason, !reason.isEmpty, abs(delta) >= 8 {
            let name = Vassals.name(r, nation)
            _ = People.recordHistory(r, kind: "diplomacy",
                                     text: "\(name)国际信誉\(delta > 0 ? "上升" : "受挫")（\(delta > 0 ? "+" : "")\(delta) → \(next)）",
                                     reason: reason, nations: [nation], province: nil)
        }
    }

    /// 国际信誉对双边好感度的修正（-16…+12）。
    public static func reputationOpinionModifier(_ r: JS, of target: String) -> Int {
        let rep = reputation(r, nation: target)
        if rep >= 85 { return 12 }
        if rep >= 75 { return 6 }
        if rep <= 25 { return -16 }
        if rep <= 45 { return -8 }
        return 0
    }

    // MARK: - 4. 16 组多阶段因果事件链

    public struct ChainChoice: Sendable {
        public let id: String
        public let label: String
        public let tag: String
        public let detail: String
    }

    public struct ChainTemplate: Sendable {
        public let id: String
        public let title: String
        public let category: String // "relief" / "reform" / "voyage" / "politics" / "war"
        public let desc: String
        public let choices: [ChainChoice]
    }

    public static let eventChainTemplates: [ChainTemplate] = [
        ChainTemplate(id: "famineRelief", title: "大旱饥荒与开仓赈济", category: "relief",
                      desc: "连月少雨致使田禾枯槁，灾民涌向城郭乞粮。开仓赈济需耗国库，坐视不管恐酿民变。",
                      choices: [
                        ChainChoice(id: "a", label: "拨款开仓赈灾", tag: "耗220金", detail: "存粮大增 · 国运 +5 · 国际信誉 +4 · 半年后触发「流民屯田复产」"),
                        ChainChoice(id: "b", label: "强征余粮保军需", tag: "保国库", detail: "国库 +140 金 · 国运 −5 · 半年后恐爆「饥民起义风潮」"),
                      ]),
        ChainTemplate(id: "plagueContainment", title: "商路疫病蔓延危机", category: "relief",
                      desc: "南来商旅带入时疫，沿驿道迅速扩散。封关检疫将短暂冲击商税，放任通商恐折损丁口。",
                      choices: [
                        ChainChoice(id: "a", label: "封路检疫施药", tag: "耗180金", detail: "守住人口 · 安定提升 · 半年后触发「医道革新与人口回暖」"),
                        ChainChoice(id: "b", label: "维持商路不停市", tag: "保商税", detail: "国库 +180 金 · 人口微损 · 半年后或酿「跨州时疫回潮」"),
                      ]),
        ChainTemplate(id: "maritimeBoom", title: "海贸勃兴与海盗剿抚", category: "voyage",
                      desc: "远洋商船云集海岸，却引来悍匪劫掠商道。水师提议出舰清剿，商团则劝以招安设市舶。",
                      choices: [
                        ChainChoice(id: "a", label: "遣水师铁腕剿匪", tag: "强海权", detail: "航海科技 +28 · 水师士气高涨 · 半年后触发「商道肃清与巨舰下水」"),
                        ChainChoice(id: "b", label: "招安海商设市舶", tag: "兴关税", detail: "国库 +260 金 · 半年后触发「远洋特许商团」或海盗反水"),
                      ]),
        ChainTemplate(id: "mightyGeneral", title: "名将功高与兵权制衡", category: "politics",
                      desc: "宿将屡立战功、军中威望日隆，朝野议论兵权过重。加恩礼遇可振三军，收权节制则安中枢。",
                      choices: [
                        ChainChoice(id: "a", label: "加恩重赏委以重任", tag: "振三军", detail: "全军士气满额 · 军备科技 +25 · 半年后触发「百战精锐成军」"),
                        ChainChoice(id: "b", label: "温和轮调收拢兵权", tag: "稳中枢", detail: "腐化 −8 · 国运 +4 · 半年后触发「军政分治定型」"),
                      ]),
        ChainTemplate(id: "enlightenmentReform", title: "启蒙思潮与维新变法", category: "reform",
                      desc: "学宫与坊间新学蜂起，士人呼吁革新法度、兴办实学。守旧势力忧其动摇根基，力主严禁。",
                      choices: [
                        ChainChoice(id: "a", label: "顺势推行维新变法", tag: "科技跃迁", detail: "耗 200 金 · 四线科技齐涨 +22 · 半年后触发「百业维新盛世」"),
                        ChainChoice(id: "b", label: "恪守旧章稳步改良", tag: "保稳健", detail: "国运 +4 · 腐化 −5 · 治政科技 +16"),
                      ]),
        ChainTemplate(id: "antiHegemonLeague", title: "强邻压境与合纵抗霸", category: "politics",
                      desc: "域内强权不断扩张，诸邻邦密使来访，提议缔结合纵协定共御霸权。",
                      choices: [
                        ChainChoice(id: "a", label: "响应合纵广结盟好", tag: "信誉+10", detail: "国际信誉 +10 · 诸邻好感显著提升 · 半年后触发「联防互助红利」"),
                        ChainChoice(id: "b", label: "独善其身暗蓄军备", tag: "强己身", detail: "军备科技 +28 · 国库 +120 金 · 国际信誉 −4"),
                      ]),
        ChainTemplate(id: "frontierTrade", title: "边镇茶马互市", category: "reform",
                      desc: "边关部族遣使求开互市，愿以良马皮毛易我茶盐布帛。",
                      choices: [
                        ChainChoice(id: "a", label: "开设边镇官办互市", tag: "商税+马政", detail: "国库 +210 金 · 国际信誉 +5 · 半年后触发「良马充盈骑兵精锐」"),
                        ChainChoice(id: "b", label: "严守关隘加固边墙", tag: "固边防", detail: "边疆要塞巩固 · 军备科技 +20 · 国运 +3"),
                      ]),
        ChainTemplate(id: "saltIronMonopoly", title: "盐铁官营与工商之争", category: "reform",
                      desc: "度支提议将盐铁收归官营以充国库，商民行会则联名请愿放宽专卖、鼓励民间冶铸。",
                      choices: [
                        ChainChoice(id: "a", label: "实行盐铁官营专卖", tag: "充国库", detail: "国库 +340 金 · 农商科技 +12 · 腐化 +4"),
                        ChainChoice(id: "b", label: "藏富于民放宽工商", tag: "兴农商", detail: "农商科技 +32 · 腐化 −6 · 国运 +4"),
                      ]),
        ChainTemplate(id: "artisanGuild", title: "工匠行会器械革新", category: "reform",
                      desc: "京畿工坊巧匠改良水力鼓风与车床，呈请拨款建示范工场推广全国。",
                      choices: [
                        ChainChoice(id: "a", label: "重赏百工设官营工坊", tag: "耗180金", detail: "军备 +24 · 农商 +24 · 半年后触发「精械量产红利」"),
                        ChainChoice(id: "b", label: "颁布专利令民间自兴", tag: "轻投入", detail: "农商 +20 · 国库 +110 金"),
                      ]),
        ChainTemplate(id: "academyDebate", title: "学宫经世大辩论", category: "reform",
                      desc: "国中名儒与经世学者就「礼法教化」与「格物致用」展开激辩，举国瞩目。",
                      choices: [
                        ChainChoice(id: "a", label: "倡导格物实学与考课", tag: "强研发", detail: "治政 +25 · 农商 +20 · 腐化 −5"),
                        ChainChoice(id: "b", label: "尊崇文教凝聚民心", tag: "稳国运", detail: "国运 +6 · 国际信誉 +5"),
                      ]),
        ChainTemplate(id: "fiscalCrisis", title: "中枢度支亏空风波", category: "politics",
                      desc: "连年军政开支浩繁，度支报称岁出吃紧。开源节流刻不容缓。",
                      choices: [
                        ChainChoice(id: "a", label: "清查冗费裁撤浮员", tag: "肃贪腐", detail: "腐化 −12 · 治政 +22 · 国库 +160 金"),
                        ChainChoice(id: "b", label: "募集公债以济急需", tag: "筹巨资", detail: "国库 +360 金 · 国际信誉 +3 · 国运 −2"),
                      ]),
        ChainTemplate(id: "grandVoyage", title: "远洋大航海开拓计划", category: "voyage",
                      desc: "资深航海家进献海图，请命率船队探索远海新航路、广开海外贸易。",
                      choices: [
                        ChainChoice(id: "a", label: "资助远洋开拓船队", tag: "耗240金", detail: "航海科技 +40 · 国际信誉 +6 · 半年后触发「远洋奇珍满载归航」"),
                        ChainChoice(id: "b", label: "专意近海守成务实", tag: "省国库", detail: "国库 +120 金 · 治政 +12"),
                      ]),
        ChainTemplate(id: "arsenalTrial", title: "兵工厂新式火炮试射", category: "war",
                      desc: "军器监铸成新式攻城重炮与连发弩机，请拨专项经费列装野战主力。",
                      choices: [
                        ChainChoice(id: "a", label: "全军换装新式军械", tag: "耗220金", detail: "军备科技 +38 · 全军士气 +18 · 半年后触发「火器破城威震四方」"),
                        ChainChoice(id: "b", label: "小批试装严控军费", tag: "稳健", detail: "军备科技 +18 · 节约国库"),
                      ]),
        ChainTemplate(id: "bumperAmnesty", title: "五谷丰登与普免秋粮", category: "relief",
                      desc: "风调雨顺喜迎丰年，各地仓廪充实。借机藏粮于民或充实官仓皆为良策。",
                      choices: [
                        ChainChoice(id: "a", label: "普免田赋与民休息", tag: "兴丁口", detail: "全国人口增长 · 国运 +6 · 半年后触发「丁口繁盛商税自增」"),
                        ChainChoice(id: "b", label: "购储义仓以备荒年", tag: "充粮储", detail: "全国存粮 +25% · 国库 +140 金"),
                      ]),
        ChainTemplate(id: "polityCrossroad", title: "国体制度深化博弈", category: "politics",
                      desc: "随着疆土与时局演进，中枢各派就宪章权责、选举监督与地方自治展开新一轮制度博弈。",
                      choices: [
                        ChainChoice(id: "a", label: "扩大代表制与法度公开", tag: "治政+信誉", detail: "治政科技 +30 · 腐化 −10 · 国际信誉 +6"),
                        ChainChoice(id: "b", label: "强化行政集权与战备", tag: "军备+财政", detail: "军备科技 +24 · 国库 +200 金 · 国运 +3"),
                      ]),
        ChainTemplate(id: "harborBoom", title: "深水巨港与船坞扩建", category: "voyage",
                      desc: "沿海良港商船络绎不绝，港务提议疏浚航道并扩建大型干船坞。",
                      choices: [
                        ChainChoice(id: "a", label: "官督修建深水船坞", tag: "耗200金", detail: "航海科技 +30 · 港口海运强化 · 半年后触发「港口吞吐翻番」"),
                        ChainChoice(id: "b", label: "商民合股共兴港口", tag: "兴商税", detail: "国库 +220 金 · 农商科技 +22"),
                      ]),
    ]

    /// 每月演进：推进四线科技点、触发并推进 16 组多阶段因果事件链的二阶段回响、同步制海权商税红利与 AI 自动基建。
    public static func month(_ r: JS, key: Int) {
        guard UnitKinds.enabled, !r.regimes.isNull, r.regimes.enabled.isTruthy else { return }
        if r.regimes.eventChains.isNull { r.regimes.eventChains = .object() }
        if r.regimes.pendingEchoes.isNull { r.regimes.pendingEchoes = .array() }

        // 1. 触发已到期的二阶段因果回响事件
        var keptEchoes = [JS]()
        for echo in r.regimes.pendingEchoes.asArray {
            let dueMonth = echo.dueMonth.asInt
            if key < dueMonth { keptEchoes.append(echo); continue }
            let nid = echo.nation.asString
            guard Vassals.alive(r, nid) else { continue }
            let fin = r.finance.nations[nid]
            let dest = r.destiny.nations[nid]
            let nName = Vassals.name(r, nid)
            let rawGoldDelta = echo.gold.optionalNumber ?? 0
            let goldDelta = rawGoldDelta.isFinite ? rawGoldDelta : 0
            let rawDestDelta = echo.destiny.optionalNumber ?? 0
            let destDelta = rawDestDelta.isFinite ? rawDestDelta : 0
            let repDelta = echo.rep.safeOptionalInt ?? 0
            let techBranch = echo.techBranch.optionalString
            let techPts = echo.techPts.safeOptionalInt ?? 0
            if !fin.isNull && goldDelta != 0 {
                let curG = fin.gold.optionalNumber.flatMap { $0.isFinite ? $0 : nil } ?? 0
                fin.gold = JS(max(0, curG + goldDelta))
            }
            if !dest.isNull && destDelta != 0 {
                let curD = dest.destiny.optionalNumber.flatMap { $0.isFinite ? $0 : nil } ?? 50
                dest.destiny = JS(max(5, min(100, curD + destDelta)))
            }
            if repDelta != 0 { adjustReputation(r, nation: nid, delta: repDelta) }
            if let tb = techBranch, let b = TechBranch(rawValue: tb), techPts > 0 {
                addTechProgress(r, nation: nid, branch: b, points: techPts)
            }
            let title = echo.title.asString
            let reason = echo.reason.asString
            _ = People.announce(r, kind: echo.kind.optionalString ?? "event",
                                text: "\(nName)\(title)", reason: reason, nations: [nid], province: Rebellion.capitalProvince(r, nid))
        }
        r.regimes.pendingEchoes = .array(keptEchoes)

        // 2. 逐国推进：四线科技自然成长 + 制海权海贸红利 + 国际信誉自然回归 + 事件链刷新
        for n in r.world.nations.asArray {
            let id = n.id.asString
            guard Regimes.monthLandCount(r, id) > 0, !Regimes.isBlank(r, id) else { continue }

            // 科技自然成长（v16.1.0 合理化阶梯节奏：基础 1–3 点 + 学院点数 + 治政效率，高阶递减；v16.10.0 修复 hashValue 非确定性改用 FNV-1a 确定性哈希）
            let acadPts = nationAcademyPoints(r, nation: id)
            let rawGov = Offices.governance(r, id)
            let gov = rawGov.isFinite ? rawGov : 0.5
            let basePts = max(1, Int((1.1 + Double(acadPts) * 0.22 + gov * 1.1).rounded()))
            let focusIdx = Int(Regimes.draw("\(id)|\(key)|techFocus") % UInt32(TechBranch.allCases.count))
            let focusBranch = TechBranch.allCases[focusIdx]
            for b in TechBranch.allCases {
                let curL = techLevel(r, nation: id, branch: b)
                let rawGain = b == focusBranch ? basePts + 1 : max(1, basePts / 2)
                let scaledGain = curL >= 4 ? max(1, rawGain / 2) : rawGain
                addTechProgress(r, nation: id, branch: b, points: scaledGain)
            }

            // 治政科技降低腐化压力，农商科技与制海权带来月度海贸额外岁入
            let stLvl = techLevel(r, nation: id, branch: .statecraft)
            if stLvl > 1 && key % 3 == 0 {
                let c = Finance.corruption(r, id)
                if c.isFinite && c > 6 { Finance.setCorruption(r, id, max(0, c - Double(stLvl - 1) * 0.8)) }
            }
            let ecLvl = techLevel(r, nation: id, branch: .economy)
            let seaCtrl = SeaDominion.seaControl(r, nation: id)
            let bonusPct = Double(ecLvl - 1) * 0.06 + Double(seaCtrl.tradeBonusPct) * 0.004
            let fin = r.finance.nations[id]
            if !fin.isNull && bonusPct > 0.01 {
                let gpm = fin.goldPerMonth.optionalNumber.flatMap { $0.isFinite ? $0 : nil } ?? 0
                let extra = (gpm * bonusPct).rounded()
                if extra.isFinite && extra >= 4 {
                    let curG = fin.gold.optionalNumber.flatMap { $0.isFinite ? $0 : nil } ?? 0
                    fin.gold = JS(max(0, curG + extra))
                }
            }

            // 履约同盟每年缓慢提升国际信誉
            if key % 12 == 0 {
                if Vassals.allianceOf(r, id) != nil {
                    let curRep = reputation(r, nation: id)
                    if curRep < 88 { adjustReputation(r, nation: id, delta: 2) }
                }
            }

            // 自动裁决机制：交由 SovereignAI 按最高执政者四维属性、性格特质、政体与实时局势为全候选项打分并记录朝政奏录。
            if !r.regimes.eventChains[id].isNull {
                SovereignAI.resolveEventChainIfDue(r, nationId: id, key: key)
            }

            // 每 6 个月为尚无待处理事件链的国家刷新一条贴合当前局势的因果事件链
            if key > 0 && key % 6 == 0 {
                let existing = r.regimes.eventChains[id]
                if existing.isNull {
                    let pick = pickChainTemplate(r, nationId: id, key: key)
                    let item = JS.object()
                    item.id = JS(pick.id)
                    item.month = JS(key)
                    r.regimes.eventChains[id] = item
                }
            }

            // 州郡五类基建（水利/商埠/要塞/船坞/学院）统一交由 SovereignAI 自主评估兴修（月内去重，取代旧版每年1州随机占位）
            SovereignAI.developProvincesIfNeeded(r, nationId: id, key: key)
        }
    }

    public static func addTechProgress(_ r: JS, nation: String, branch: TechBranch, points: Int) {
        let tb = techBook(r, nation: nation)
        let row = tb[branch.rawValue]
        let lvl = max(1, min(6, row.level.safeOptionalInt ?? 1))
        guard lvl < 6 else { row.progress = JS(100); return }
        // v38.6.9 合理化高阶科技爬坡阻力（lvl 1 保持 100%，2/3/4+ 逐阶递减，杜绝开局 3 年全员飙至 T5·震天火器）
        let damp: Double = lvl >= 4 ? 0.42 : (lvl == 3 ? 0.58 : (lvl == 2 ? 0.76 : 1.0))
        let effPoints = points > 0 ? max(1, Int((Double(points) * damp).rounded())) : points
        let nextP = (row.progress.safeOptionalInt ?? 0) + effPoints
        if nextP >= 100 {
            let nextLvl = lvl + 1
            row.level = JS(nextLvl)
            row.progress = JS(nextLvl >= 6 ? 100 : (nextP - 100))
            if branch == .economy { ForceMotion.invalidateSpeedContextCache() }
            // Daily decisions can run before month-end research on this same game day.
            if branch == .military || branch == .naval { AIProfile.clearCache() }
            let nName = Vassals.name(r, nation)
            let era = HistoricalEra.current(r)
            _ = People.announce(r, kind: "reform",
                                text: "\(nName)\(branch.label)突破至「\(branch.tierName(nextLvl, era: era))」（\(nextLvl)阶）",
                                reason: "\(branch.perLevelEffect)。",
                                nations: [nation], province: Rebellion.capitalProvince(r, nation))
        } else {
            row.progress = JS(max(0, nextP))
        }
    }

    private static func pickChainTemplate(_ r: JS, nationId: String, key: Int) -> ChainTemplate {
        let hasPorts = !MaritimeWarfare.unblockedFriendlyPortIndices(r, nation: nationId).isEmpty
        let atWar = Wars.activeCampaignCount(r, for: nationId) > 0
        let gold = r.finance.nations[nationId].gold.optionalNumber ?? 200
        let isModern = HistoricalEra.current(r).isModernEra
        let ancientOnlyIds: Set<String> = ["maritimeBoom", "frontierTrade", "saltIronMonopoly", "academyDebate", "grandVoyage", "bumperAmnesty"]
        var pool = isModern ? eventChainTemplates.filter { !ancientOnlyIds.contains($0.id) } : eventChainTemplates
        if pool.isEmpty { pool = eventChainTemplates }
        if !hasPorts { pool = pool.filter { $0.id != "maritimeBoom" && $0.id != "grandVoyage" && $0.id != "harborBoom" } }
        if atWar && (key % 12 == 0) {
            if let t = pool.first(where: { $0.id == "arsenalTrial" || $0.id == "mightyGeneral" }) { return t }
        }
        if gold < 160, let t = pool.first(where: { $0.id == "fiscalCrisis" }) { return t }
        let h = Opening.hash("\(r.world.custom.seed.asString)|chain|\(nationId)|\(key)")
        return pool[Int(h % UInt32(max(1, pool.count)))]
    }

    public static func activeChain(_ r: JS, nationId: String) -> ChainTemplate? {
        guard !r.regimes.isNull, !r.regimes.eventChains.isNull,
              let cid = r.regimes.eventChains[nationId].id.optionalString else { return nil }
        return eventChainTemplates.first { $0.id == cid }
    }

    public static func chainOptACost(_ chainId: String) -> Double {
        switch chainId {
        case "famineRelief": return 220
        case "plagueContainment": return 180
        case "enlightenmentReform": return 200
        case "artisanGuild": return 180
        case "grandVoyage": return 240
        case "arsenalTrial": return 220
        case "harborBoom": return 200
        case "maritimeBoom", "mightyGeneral", "antiHegemonLeague", "frontierTrade",
             "saltIronMonopoly", "academyDebate", "fiscalCrisis", "bumperAmnesty", "polityCrossroad":
            return 0
        default: return 140
        }
    }

    /// 统一执行并核销国家待决因果事件链（严格校验当前活跃 ID，彻底杜绝重复点击刷奖，支持玩家手决与中枢自动裁决）。
    @discardableResult
    public static func applyEventChain(_ r: JS, nationId id: String, chainId: String, choice: String, autoResolved: Bool) -> (ok: Bool, reason: String) {
        guard !r.regimes.isNull, !r.regimes.eventChains.isNull,
              r.regimes.eventChains[id].id.optionalString == chainId else {
            return (false, "该项国家抉择已裁决或已过期，不可重复施行。")
        }
        guard let tmpl = eventChainTemplates.first(where: { $0.id == chainId }) else { return (false, "未找到该事件链。") }
        let stateName = Vassals.name(r, id)
        let fin = r.finance.nations[id]
        let dest = r.destiny.nations[id]
        let nowM = max(1, r.regimes.month.asInt)
        let optA = (choice == "a")
        let reqCost = optA ? chainOptACost(tmpl.id) : 0
        let curGold = fin.isNull ? 0 : (fin.gold.optionalNumber.flatMap { $0.isFinite ? $0 : nil } ?? 0)
        if reqCost > 0 && curGold < reqCost {
            return (false, "国库不足 \(Int(reqCost)) 金，难以施行甲案，可改选乙案。")
        }

        // 先行核销事件链槽位，确保任何重入或连点均无法重复领奖！
        r.regimes.eventChains.delete(id)
        if r.regimes.pendingEchoes.isNull { r.regimes.pendingEchoes = .array() }

        func addGold(_ d: Double) {
            guard d.isFinite, !fin.isNull else { return }
            let cur = fin.gold.optionalNumber.flatMap { $0.isFinite ? $0 : nil } ?? 0
            fin.gold = JS(max(0, cur + d))
        }
        func addDest(_ d: Double) {
            guard d.isFinite, !dest.isNull else { return }
            let cur = dest.destiny.optionalNumber.flatMap { $0.isFinite ? $0 : nil } ?? 50
            dest.destiny = JS(max(5, min(100, cur + d)))
        }
        func scheduleEcho(title: String, reason: String, kind: String = "event", gold: Double = 0, destiny: Double = 0, rep: Int = 0, branch: TechBranch? = nil, pts: Int = 0) {
            let e = JS.object()
            e.nation = JS(id); e.dueMonth = JS(nowM + 6)
            e.title = JS(title); e.reason = JS(reason); e.kind = JS(kind)
            e.gold = JS(gold); e.destiny = JS(destiny); e.rep = JS(rep)
            if let branch { e.techBranch = JS(branch.rawValue); e.techPts = JS(pts) }
            r.regimes.pendingEchoes.push(e)
        }

        let summary: String
        switch tmpl.id {
        case "famineRelief":
            if optA {
                addGold(-220); addDest(5); adjustReputation(r, nation: id, delta: 4)
                scheduleEcho(title: "流民屯田复产、岁收大增", reason: "前期开仓赈济保住丁口，今岁灾后复垦丰收（国库 +320 金、国运 +3）。", kind: "relief", gold: 320, destiny: 3)
                summary = "已拨款开仓赈灾：国运 +5、信誉 +4，半年后迎来屯田复产红利。"
            } else {
                addGold(140); addDest(-5); adjustReputation(r, nation: id, delta: -4)
                scheduleEcho(title: "灾后民怨反噬、地方骚动", reason: "前期强征军粮令饥民流散，各地赋税减收且安定受损（国运 −4）。", kind: "politics", gold: -120, destiny: -4)
                summary = "已强征余粮保军需：国库 +140 金，国运 −5，需防半年后灾民动荡。"
            }
        case "plagueContainment":
            if optA {
                addGold(-180); addDest(4)
                scheduleEcho(title: "疫病彻底扑灭、医道革新", reason: "严格封控检疫立下奇功，各地丁口回暖、治政进益（治政 +25、国运 +3）。", kind: "relief", destiny: 3, branch: .statecraft, pts: 25)
                summary = "已封路检疫施药：守住人口与安定，半年后收获医道革新红利。"
            } else {
                addGold(180); addDest(-3)
                scheduleEcho(title: "商路时疫二次回潮", reason: "前期未及时封控导致邻州复燃，损耗时财与国运（国库 −150 金、国运 −4）。", kind: "relief", gold: -150, destiny: -4)
                summary = "已维持商路不停市：国库 +180 金，半年后存在时疫回潮风险。"
            }
        case "maritimeBoom":
            if optA {
                addTechProgress(r, nation: id, branch: .naval, points: 28)
                scheduleEcho(title: "海上商道肃清、海贸关税大涨", reason: "水师清剿海盗威震四海，商船蜂拥入港（国库 +360 金、航海 +20）。", kind: "voyage", gold: 360, branch: .naval, pts: 20)
                summary = "已遣水师剿匪：航海科技 +28，半年后海贸关税大涨。"
            } else {
                addGold(260)
                scheduleEcho(title: "远洋特许商团成立", reason: "招安海商设市舶司，岁入倍增且航海技艺交流活跃（国库 +240 金、农商 +20）。", kind: "voyage", gold: 240, branch: .economy, pts: 20)
                summary = "已招安设市舶：国库 +260 金，半年后远洋商团成形。"
            }
        case "enlightenmentReform":
            if optA {
                addGold(-200)
                for b in TechBranch.allCases { addTechProgress(r, nation: id, branch: b, points: 22) }
                scheduleEcho(title: "维新变法成效彰显", reason: "新政新学落地生根，财税兴旺、天下瞩目（国库 +340 金、国运 +5、信誉 +5）。", kind: "reform", gold: 340, destiny: 5, rep: 5)
                summary = "已推行维新变法：四线科技齐涨 +22，半年后触发维新盛世红利。"
            } else {
                addDest(4); Finance.setCorruption(r, id, max(0, Finance.corruption(r, id) - 5))
                addTechProgress(r, nation: id, branch: .statecraft, points: 16)
                summary = "已恪守旧章稳步改良：国运 +4、腐化 −5、治政科技 +16。"
            }
        case "grandVoyage":
            if optA {
                addGold(-240); addTechProgress(r, nation: id, branch: .naval, points: 40); adjustReputation(r, nation: id, delta: 6)
                scheduleEcho(title: "远洋船队满载奇珍凯旋", reason: "大航海开拓新航线，带回海外珍宝与海图（国库 +480 金、航海 +25、国运 +5）。", kind: "voyage", gold: 480, destiny: 5, branch: .naval, pts: 25)
                summary = "已资助大航海船队：航海科技 +40、信誉 +6，半年后凯旋献宝。"
            } else {
                addGold(120); addTechProgress(r, nation: id, branch: .statecraft, points: 12)
                summary = "已专意近海守成：国库 +120 金、治政科技 +12。"
            }
        case "arsenalTrial":
            if optA {
                addGold(-220); addTechProgress(r, nation: id, branch: .military, points: 38)
                for a in Regimes.monthArmies(r, id) {
                    a.morale = JS(min(100, (a.morale.optionalNumber ?? 70) + 18))
                }
                scheduleEcho(title: "新式火炮列装成军", reason: "兵工厂量产火器，前线破城与野战火力更胜往昔（军备 +24、国运 +4）。", kind: "war", destiny: 4, branch: .military, pts: 24)
                summary = "已全军换装新械：军备科技 +38、全军士气 +18，半年后量产成军。"
            } else {
                addTechProgress(r, nation: id, branch: .military, points: 18)
                summary = "已小批试装稳健控费：军备科技 +18。"
            }
        case "mightyGeneral":
            if optA {
                for a in Regimes.monthArmies(r, id) { a.morale = JS(100) }
                addTechProgress(r, nation: id, branch: .military, points: 25)
                scheduleEcho(title: "百战精锐成军", reason: "名将感念知遇之恩、严加操练，三军锐不可当（军备 +20、国运 +4）。", kind: "war", destiny: 4, branch: .military, pts: 20)
                summary = "已加恩重赏委以重任：全军士气满额、军备科技 +25，半年后触发「百战精锐成军」。"
            } else {
                Finance.setCorruption(r, id, max(0, Finance.corruption(r, id) - 8))
                addDest(4)
                scheduleEcho(title: "军政分治定型", reason: "兵权收归中枢节制、纲纪肃然（治政 +20、国运 +3）。", kind: "politics", destiny: 3, branch: .statecraft, pts: 20)
                summary = "已温和轮调收拢兵权：腐化 −8、国运 +4，半年后触发「军政分治定型」。"
            }
        case "antiHegemonLeague":
            if optA {
                adjustReputation(r, nation: id, delta: 10)
                for other in r.world.nations.asArray where other.id.asString != id && Vassals.alive(r, other.id.asString) && !Regimes.atWar(r, id, other.id.asString) {
                    DiplomacyDeep.adjustOpinionMod(r, id, other.id.asString, delta: 10)
                }
                scheduleEcho(title: "合纵联防互助红利", reason: "诸邻感佩信义，商旅互通、协防互助（国库 +240 金、信誉 +5、国运 +3）。", kind: "diplomacy", gold: 240, destiny: 3, rep: 5)
                summary = "已响应合纵广结盟好：国际信誉 +10、诸邻好感 +10，半年后收获联防红利。"
            } else {
                addTechProgress(r, nation: id, branch: .military, points: 28)
                addGold(120); adjustReputation(r, nation: id, delta: -4)
                summary = "已独善其身暗蓄军备：军备科技 +28、国库 +120 金、国际信誉 −4。"
            }
        case "frontierTrade":
            if optA {
                addGold(210); adjustReputation(r, nation: id, delta: 5)
                scheduleEcho(title: "良马充盈骑兵精锐", reason: "边镇茶马互市源源不断输入良驹与税银（国库 +220 金、军备 +20）。", kind: "reform", gold: 220, branch: .military, pts: 20)
                summary = "已开设边镇官办互市：国库 +210 金、国际信誉 +5，半年后良马充盈。"
            } else {
                addTechProgress(r, nation: id, branch: .military, points: 20); addDest(3)
                summary = "已严守关隘加固边墙：军备科技 +20、国运 +3。"
            }
        case "saltIronMonopoly":
            if optA {
                addGold(340); addTechProgress(r, nation: id, branch: .economy, points: 12)
                Finance.setCorruption(r, id, min(100, Finance.corruption(r, id) + 4))
                summary = "已实行盐铁官营专卖：国库 +340 金、农商科技 +12、腐化 +4。"
            } else {
                addTechProgress(r, nation: id, branch: .economy, points: 32)
                Finance.setCorruption(r, id, max(0, Finance.corruption(r, id) - 6))
                addDest(4)
                summary = "已藏富于民放宽工商：农商科技 +32、腐化 −6、国运 +4。"
            }
        case "artisanGuild":
            if optA {
                addGold(-180)
                addTechProgress(r, nation: id, branch: .military, points: 24)
                addTechProgress(r, nation: id, branch: .economy, points: 24)
                scheduleEcho(title: "精械量产红利", reason: "官营示范工坊推广全国，军农工械齐升（国库 +280 金、农商 +20）。", kind: "reform", gold: 280, branch: .economy, pts: 20)
                summary = "已重赏百工设官营工坊：耗 180 金，军备 +24、农商 +24，半年后迎来精械量产红利。"
            } else {
                addTechProgress(r, nation: id, branch: .economy, points: 20); addGold(110)
                summary = "已颁布专利令民间自兴：农商 +20、国库 +110 金。"
            }
        case "academyDebate":
            if optA {
                addTechProgress(r, nation: id, branch: .statecraft, points: 25)
                addTechProgress(r, nation: id, branch: .economy, points: 20)
                Finance.setCorruption(r, id, max(0, Finance.corruption(r, id) - 5))
                summary = "已倡导格物实学与考课：治政 +25、农商 +20、腐化 −5。"
            } else {
                addDest(6); adjustReputation(r, nation: id, delta: 5)
                summary = "已尊崇文教凝聚民心：国运 +6、国际信誉 +5。"
            }
        case "fiscalCrisis":
            if optA {
                Finance.setCorruption(r, id, max(0, Finance.corruption(r, id) - 12))
                addTechProgress(r, nation: id, branch: .statecraft, points: 22)
                addGold(160)
                summary = "已清查冗费裁撤浮员：腐化 −12、治政 +22、国库 +160 金。"
            } else {
                addGold(360); adjustReputation(r, nation: id, delta: 3); addDest(-2)
                summary = "已募集公债以济急需：国库 +360 金、信誉 +3、国运 −2。"
            }
        case "bumperAmnesty":
            if optA {
                for p in Regimes.monthLand(r, id) {
                    if let s = Regimes.monthStock(r, p.id.asString) {
                        s.population = JS(((s.population.optionalNumber ?? 0) * 1.025).rounded())
                    }
                }
                addDest(6)
                scheduleEcho(title: "丁口繁盛商税自增", reason: "普免秋粮令百姓休养生息、丁口兴旺（国库 +260 金、国运 +3）。", kind: "relief", gold: 260, destiny: 3)
                summary = "已普免田赋与民休息：全国人口增长、国运 +6，半年后商税自增。"
            } else {
                for p in Regimes.monthLand(r, id) {
                    if let s = Regimes.monthStock(r, p.id.asString) {
                        s.grain = JS(min(50_000_000, ((s.grain.optionalNumber ?? 0) * 1.25).rounded()))
                    }
                }
                addGold(140)
                summary = "已购储义仓以备荒年：全国存粮 +25%、国库 +140 金。"
            }
        case "polityCrossroad":
            if optA {
                addTechProgress(r, nation: id, branch: .statecraft, points: 30)
                Finance.setCorruption(r, id, max(0, Finance.corruption(r, id) - 10))
                adjustReputation(r, nation: id, delta: 6)
                summary = "已扩大代表制与法度公开：治政 +30、腐化 −10、国际信誉 +6。"
            } else {
                addTechProgress(r, nation: id, branch: .military, points: 24)
                addGold(200); addDest(3)
                summary = "已强化行政集权与战备：军备 +24、国库 +200 金、国运 +3。"
            }
        case "harborBoom":
            if optA {
                addGold(-200); addTechProgress(r, nation: id, branch: .naval, points: 30)
                let nb = Regimes.book(r, id)
                nb.seaTransportBonus = JS(min(14, (nb.seaTransportBonus.safeOptionalInt ?? 0) + 1))
                scheduleEcho(title: "深水巨港吞吐翻番", reason: "官督扩建深水船坞落成，远洋商舶蜂拥而至（国库 +340 金、航海 +20）。", kind: "voyage", gold: 340, branch: .naval, pts: 20)
                summary = "已官督修建深水船坞：耗 200 金，航海 +30、海运 +1，半年后港口吞吐翻番。"
            } else {
                addGold(220); addTechProgress(r, nation: id, branch: .economy, points: 22)
                summary = "已商民合股共兴港口：国库 +220 金、农商科技 +22。"
            }
        default:
            if optA {
                addGold(-140); addDest(4); adjustReputation(r, nation: id, delta: 5)
                addTechProgress(r, nation: id, branch: .economy, points: 24)
                scheduleEcho(title: "\(tmpl.title)后续成效落地", reason: "前期果断施策见效，国库与政局同步受益（国库 +260 金、国运 +3）。", kind: tmpl.category, gold: 260, destiny: 3)
                summary = "已裁决「\(tmpl.choices.first?.label ?? "甲案")」：国运 +4、农商 +24，半年后将触发后续因果回响。"
            } else {
                addGold(160); addDest(2)
                addTechProgress(r, nation: id, branch: .statecraft, points: 20)
                summary = "已裁决「\(tmpl.choices.last?.label ?? "乙案")」：国库 +160 金、治政 +20。"
            }
        }

        let verb = autoResolved ? "中枢自动裁决" : "裁决"
        _ = People.announce(r, kind: tmpl.category, text: "\(stateName)\(verb)「\(tmpl.title)」", reason: summary, nations: [id], province: Rebellion.capitalProvince(r, id))
        return (true, summary)
    }
}

// MARK: - NativeEngine 深度基建 / 科技 / 事件链 / 全数值透明拆解 / 战前实力对比接口

extension NativeEngine {
    /// 建造或升级州郡五类基建槽之一（irrigation / market / fortress / shipyard / academy，最高 3 级）。
    public func buildProvinceInfra(_ provinceIndex: Int, slot raw: String) -> (ok: Bool, reason: String) {
        let r = run, provinces = r.world.provinces.asArray
        guard provinces.indices.contains(provinceIndex) else { return (false, "州郡不存在。") }
        guard let slot = WorldDepth.InfraSlot(rawValue: raw) else { return (false, "未知基建类别。") }
        let p = provinces[provinceIndex], pid = p.id.asString, nid = p.controller.asString
        guard Vassals.alive(r, nid) else { return (false, "该州所属国家已亡。") }
        if slot == .shipyard {
            return upgradeShipyard(provinceIndex: provinceIndex)
        }
        Regimes.enable(r)
        let cur = WorldDepth.infraLevel(r, provinceId: pid, slot: slot)
        guard cur < 3 else { return (false, "\(p.name.asString)「\(slot.label)」已达最高 3 级。") }
        let baseCost = slot.cost(nextLevel: cur + 1)
        let buildMult = (UnitKinds.enabled && !r.regimes.isNull && r.regimes.enabled.isTruthy)
            ? NationalSpirits.aggregate(r, nationId: nid).buildCostMult
            : 1.0
        let cost = max(20.0, (baseCost * buildMult).rounded())
        let fin = r.finance.nations[nid]
        let gold = fin.isNull ? 0 : (fin.gold.optionalNumber ?? 0)
        guard gold >= cost else { return (false, "国库不足（修筑 \(cur + 1) 级\(slot.label)需 \(Int(cost)) 金）。") }
        fin.gold = JS(gold - cost)
        if r.regimes.infra.isNull { r.regimes.infra = .object() }
        if r.regimes.infra[pid].isNull { r.regimes.infra[pid] = .object() }
        let next = cur + 1
        r.regimes.infra[pid][slot.rawValue] = JS(next)

        // 立即产生真实实体增益
        switch slot {
        case .fortress:
            let d = r.upperCombat.provinces[pid]
            if !d.isNull {
                let rawSD = d.storedDefense.optionalNumber ?? 1
                let sd = rawSD.isFinite ? Int(rawSD.rounded()) : 1
                d.storedDefense = JS(min(10, max(1, sd + 1)))
                if sd + 1 >= 3 { d.manualSet = JS(true); d.manualFortress = JS(true) }
            }
        case .irrigation:
            let fp = r.finance.provinces[pid]
            if !fp.isNull {
                let rawCap = fp.maxPopulation.optionalNumber ?? 10_000
                let cap = rawCap.isFinite ? max(100, rawCap) : 10_000
                fp.maxPopulation = JS((cap * 1.10).rounded())
            }
        case .academy:
            WorldDepth.addTechProgress(r, nation: nid, branch: .statecraft, points: 10)
        default:
            break
        }
        _ = People.recordHistory(r, kind: "event",
                                 text: "\(p.name.asString)建成 \(next) 级\(slot.label)",
                                 reason: "耗金 \(Int(cost))；\(slot.effectNote)。",
                                 nations: [nid], province: pid)
        return (true, "\(p.name.asString)建成 \(next) 级\(slot.label)（耗金 \(Int(cost))）。")
    }

    /// 拨款加速四线科技之一（军备 / 航海 / 农商 / 治政）。
    public func investTech(_ nationIndex: Int, branch raw: String) -> (ok: Bool, reason: String) {
        let r = run, nations = r.world.nations.asArray
        guard nations.indices.contains(nationIndex) else { return (false, "国家不存在。") }
        guard let b = WorldDepth.TechBranch(rawValue: raw) else { return (false, "未知科技路线。") }
        let id = nations[nationIndex].id.asString
        guard Vassals.alive(r, id) else { return (false, "该国已亡。") }
        Regimes.enable(r)
        let curLvl = WorldDepth.techLevel(r, nation: id, branch: b)
        let era = HistoricalEra.current(r)
        guard curLvl < 6 else { return (false, "\(b.label)已达最高 6 阶（\(b.tierName(6, era: era))）。") }
        let cost = Double(150 + curLvl * 75)
        let fin = r.finance.nations[id]
        let gold = fin.isNull ? 0 : (fin.gold.optionalNumber ?? 0)
        guard gold >= cost else { return (false, "国库不足（拨款资助\(b.label)需 \(Int(cost)) 金）。") }
        fin.gold = JS(gold - cost)
        WorldDepth.addTechProgress(r, nation: id, branch: b, points: 36)
        let afterLvl = WorldDepth.techLevel(r, nation: id, branch: b)
        let afterP = WorldDepth.techProgress(r, nation: id, branch: b)
        if afterLvl > curLvl {
            return (true, "拨款 \(Int(cost)) 金突破成功！\(b.label)晋升 \(afterLvl) 阶「\(b.tierName(afterLvl, era: era))」。")
        }
        return (true, "拨款 \(Int(cost)) 金资助\(b.label)，当前研发进度 \(afterP)%。")
    }

    /// 裁决国家当前活跃的多阶段因果事件链，并排入 6 个月后的二阶段因果回响（严禁重复领取）。
    public func resolveEventChain(_ nationIndex: Int, chainId: String, choice: String) -> (ok: Bool, reason: String) {
        let r = run, nations = r.world.nations.asArray
        guard nations.indices.contains(nationIndex) else { return (false, "国家不存在。") }
        let id = nations[nationIndex].id.asString
        guard Vassals.alive(r, id) else { return (false, "该国已亡。") }
        Regimes.enable(r)
        return WorldDepth.applyEventChain(r, nationId: id, chainId: chainId, choice: choice, autoResolved: false)
    }

    // MARK: - 5. 全核心数值透明拆解（国家 / 州郡 / 军团 / 舰队）+ 战前实力双边对比

    private func makeLine(_ label: String, _ value: String, _ tone: String = "neutral") -> JS {
        let o = JS.object(); o.label = JS(label); o.value = JS(value); o.tone = JS(tone); return o
    }

    /// 国家全数值透明修正拆解（月税、陆军战力、海军制海、安定度、外交信誉）。
    public func nationBreakdown(_ index: Int) -> Data? {
        let r = run, nations = r.world.nations.asArray
        guard nations.indices.contains(index) else { return nil }
        let id = nations[index].id.asString
        let fin = r.finance.nations[id]
        let out = JS.object()

        // 1. 月税收入拆解
        var taxRows = [JS]()
        let baseInc = Int((fin.ledger.baseIncome.optionalNumber ?? fin.goldPerMonth.optionalNumber ?? 0).rounded())
        taxRows.append(makeLine("各州基础产值与税基", "\(baseInc) 金/月"))
        let taxMul = Daily.taxMultiplier(r, id)
        if abs(taxMul - 1) > 0.005 {
            let pct = Int(((taxMul - 1) * 100).rounded())
            taxRows.append(makeLine("主政者税政特质", "\(pct >= 0 ? "+" : "")\(pct)%", pct >= 0 ? "good" : "bad"))
        }
        let central = r.offices47.isNull ? 1.0 : Offices.centralIncome(r, id)
        if abs(central - 1) > 0.005 {
            let pct = Int(((central - 1) * 100).rounded())
            taxRows.append(makeLine("中枢度支与百官称职度", "\(pct >= 0 ? "+" : "")\(pct)%", pct >= 0 ? "good" : "bad"))
        }
        let corrupt = Int(Finance.corruption(r, id).rounded())
        if corrupt > 0 { taxRows.append(makeLine("吏治腐化折损", "−\(min(45, corrupt / 2))%", "bad")) }
        let tr = Trade.share(r, id)
        if tr.rate > 0.005 { taxRows.append(makeLine("特产与通商网加成", "+\(Int((tr.rate * 100).rounded()))%", "good")) }
        if let doc = CultureDoctrines.forNation(r, id), doc.income != 0 {
            taxRows.append(makeLine("文化学说「\(doc.title)」", "\(doc.income > 0 ? "+" : "")\(Int(doc.income))%", doc.income > 0 ? "good" : "bad"))
        }
        if let creed = Regimes.stateCreed(r, id), creed.income != 0 {
            taxRows.append(makeLine("国教「\(creed.name)」税政加持", "\(creed.income > 0 ? "+" : "")\(Int(creed.income))%", creed.income > 0 ? "good" : "bad"))
        }
        if Regimes.holdsHolySite(r, id) {
            taxRows.append(makeLine("掌控本教圣地正统红利", "+15%", "good"))
        }
        let ecLvl = WorldDepth.techLevel(r, nation: id, branch: .economy)
        if ecLvl > 1 { taxRows.append(makeLine("农商科技（\(ecLvl)阶）", "+\((ecLvl - 1) * 6)%", "good")) }
        let sea = SeaDominion.seaControl(r, nation: id)
        if sea.tradeBonusPct > 0 { taxRows.append(makeLine("制海权「\(sea.label)」海贸红利", "+\(sea.tradeBonusPct)%", "good")) }
        let blk = Naval.blockade(r, id)
        if blk.held > 0 { taxRows.append(makeLine("敌舰封锁本国海港（\(blk.held)/\(blk.ports)）", "海贸受损", "bad")) }
        let armyFee = Int((fin.armyCostGold.optionalNumber ?? 0).rounded())
        if armyFee > 0 { taxRows.append(makeLine("野战军费开支", "−\(armyFee) 金/月", "bad")) }
        out.tax = .array(taxRows)

        // 2. 陆军综合战力拆解（v12.0.0 完整透明化：装备科技代差 / 工业产值 IC / 制空权 / 军事学说 / 动员法案）
        var milRows = [JS]()
        let eraNow = HistoricalEra.current(r)
        let dest = Int((r.destiny.nations[id].destiny.optionalNumber ?? 50).rounded())
        milRows.append(makeLine("国运底蕴（\(dest)）", dest >= 60 ? "高昂" : dest <= 30 ? "低迷" : "平稳", dest >= 60 ? "good" : dest <= 30 ? "bad" : "neutral"))
        let milLvl = WorldDepth.techLevel(r, nation: id, branch: .military)
        let milTierTitle = WorldDepth.TechBranch.military.tierName(milLvl, era: eraNow)
        let techGapNote = eraNow.isModernAirEra ? "现代代差系数 ×\(String(format: "%.2f", Volley.techGapMultiplier(attackerTech: milLvl, defenderTech: 3, era: eraNow)))（对 3 阶）" : "攻防 +\((milLvl - 1) * 5)%"
        milRows.append(makeLine("陆军装备科技 · \(milLvl)阶「\(milTierTitle)」", techGapNote, milLvl >= 5 ? "good" : (milLvl <= 2 ? "bad" : "neutral")))
        let icVal = Int(NuclearWarfare.ic(r, nationId: id).rounded())
        let indIdx = NuclearWarfare.industryIndex(r, nationId: id)
        milRows.append(makeLine("军工产能（\(icVal) IC · 工业系数 \(String(format: "%.2f", indIdx))）", indIdx >= 1.5 ? "重工精锐优势" : (indIdx < 0.75 ? "重武器匮乏" : "常规补给"), indIdx >= 1.5 ? "good" : (indIdx < 0.75 ? "bad" : "neutral")))
        if eraNow.isModernAirEra {
            let air = Int(NuclearWarfare.airPower(r, nationId: id).rounded())
            milRows.append(makeLine("航空与制空实力（\(air)/100）", air >= 70 ? "绝对制空（空地协同 +25%+）" : (air >= 40 ? "局部制空掩护" : "防空薄弱易遭轰炸"), air >= 70 ? "good" : (air < 30 ? "bad" : "neutral")))
        }
        let docNow = MilitaryDoctrines.doctrine(r, nationId: id)
        milRows.append(makeLine("现役军事学说「\(docNow.name)」", docNow.shortTag, "good"))
        let mobNow = NuclearWarfare.mobilization(r, nationId: id)
        if mobNow.attackBonusPct != 0 || mobNow.defenseBonusPct != 0 {
            milRows.append(makeLine("动员体制「\(mobNow.label)」", "攻 \(mobNow.attackBonusPct >= 0 ? "+" : "")\(Int(mobNow.attackBonusPct))% · 守 \(mobNow.defenseBonusPct >= 0 ? "+" : "")\(Int(mobNow.defenseBonusPct))%", (mobNow.attackBonusPct + mobNow.defenseBonusPct) >= 0 ? "good" : "bad"))
        }
        if let doc = CultureDoctrines.forNation(r, id), (doc.attack != 0 || doc.defense != 0) {
            milRows.append(makeLine("文化学说「\(doc.title)」", "攻 \(doc.attack >= 0 ? "+" : "")\(Int(doc.attack))% · 守 \(doc.defense >= 0 ? "+" : "")\(Int(doc.defense))%", (doc.attack + doc.defense) >= 0 ? "good" : "bad"))
        }
        if let creed = Regimes.stateCreed(r, id), (creed.attack != 0 || creed.defense != 0) {
            milRows.append(makeLine("国教「\(creed.name)」战意", "攻 +\(Int(creed.attack))% · 守 +\(Int(creed.defense))%", "good"))
        }
        if Regimes.holdsHolySite(r, id) {
            milRows.append(makeLine("圣地庇佑军心士气", "攻 +12% · 守 +12%", "good"))
        }
        let activeRuler = Regimes.governor(r, id) ?? Regimes.ruler(r, id)
        if let activeRuler, !activeRuler.base.isNull {
            let sk = People.skills(activeRuler)
            let milBonus = Int(((sk.military - 50) * 1.15).rounded())
            if abs(milBonus) >= 3 {
                milRows.append(makeLine("主政者军事才略（\(Int(sk.military))）", "攻 \(milBonus >= 0 ? "+" : "")\(milBonus)%", milBonus >= 0 ? "good" : "bad"))
            }
            let te = MonarchLore.traitEffects(of: activeRuler)
            if te.attack != 0 || te.defense != 0 {
                milRows.append(makeLine("主政者人物特质", "攻 \(te.attack >= 0 ? "+" : "")\(Int(te.attack))% · 守 \(te.defense >= 0 ? "+" : "")\(Int(te.defense))%", (te.attack + te.defense) >= 0 ? "good" : "bad"))
            }
        }
        let tb = Trade.nationalBonuses(r, id)
        if tb.attack > 0.4 || tb.defense > 0.4 {
            milRows.append(makeLine("战略特产（战马/铁矿/硝石/石料）", "攻 +\(Int(tb.attack.rounded()))% · 防 +\(Int(tb.defense.rounded()))%", "good"))
        }
        if let wg = Regimes.warGodAura(r, nationId: id) {
            milRows.append(makeLine("战神谱在世光环（\(wg.name)）", wg.buffSummary, "good"))
        }
        let gbm = fin.goldBattleModifier.optionalNumber ?? 1
        if abs(gbm - 1) > 0.01 {
            let pct = Int(((gbm - 1) * 100).rounded())
            milRows.append(makeLine("国库军饷保障", "\(pct >= 0 ? "+" : "")\(pct)%", pct >= 0 ? "good" : "bad"))
        }
        let season = WorldSeason.of(month: r.life.currentDate.month.asInt)
        milRows.append(makeLine("当前节气（\(season.fullName)）", season.summary))
        out.military = .array(milRows)

        // 3. 海军与制海权拆解
        var navRows = [JS]()
        navRows.append(makeLine("海域制海权评分", "\(sea.score)%（\(sea.label)）", sea.score >= 65 ? "good" : sea.score < 40 ? "bad" : "neutral"))
        navRows.append(makeLine("己方海上有效火力", "\(sea.myPower)"))
        let navLvl = WorldDepth.techLevel(r, nation: id, branch: .naval)
        if navLvl > 1 { navRows.append(makeLine("航海科技（\(navLvl)阶）", "火力 +\((navLvl - 1) * 7)% · 造舰 −\((navLvl - 1) * 8)%", "good")) }
        let cap = MaritimeWarfare.seaTransportCapacity(r, nation: id)
        let used = MaritimeWarfare.activeSeaTransports(r, nation: id)
        navRows.append(makeLine("跨海运兵船队运力", "\(used) / \(cap) 支"))
        if Trade.holdings(r, id)[1, default: 0] > 0 { navRows.append(makeLine("良木特产供应", "造舰耗时 −20% · 造价 −15%", "good")) }
        out.naval = .array(navRows)

        // 4. 安定度与外交信誉拆解
        var stabRows = [JS]()
        let outlook = Regimes.coupOutlook(r, id)
        stabRows.append(makeLine("当前政局安定度", "\(outlook.stability) / 100", outlook.stability >= 65 ? "good" : outlook.stability < 45 ? "bad" : "neutral"))
        let shock = Int((Regimes.defeatPenalty(r, id) * 100).rounded())
        if shock > 0 { stabRows.append(makeLine("近期战败割地震荡", "−\(shock)%", "bad")) }
        if corrupt >= 30 { stabRows.append(makeLine("贪腐激化民怨", "腐化 \(corrupt)", "bad")) }
        let rep = WorldDepth.reputation(r, nation: id)
        stabRows.append(makeLine("国际信誉度（\(WorldDepth.reputationLabel(rep))）", "\(rep) / 100", rep >= 70 ? "good" : rep < 45 ? "bad" : "neutral"))
        let repOp = WorldDepth.reputationOpinionModifier(r, of: id)
        if repOp != 0 { stabRows.append(makeLine("信誉对诸国邦交影响", "\(repOp > 0 ? "+" : "")\(repOp) 好感", repOp > 0 ? "good" : "bad")) }
        out.stability = .array(stabRows)
        return Data(out.json.utf8)
    }

    /// 州郡全数值透明拆解（税收、城防、粮产、补给、基建与特产加成）。
    public func provinceBreakdown(_ index: Int) -> Data? {
        let r = run, provinces = r.world.provinces.asArray
        guard provinces.indices.contains(index) else { return nil }
        let p = provinces[index], pid = p.id.asString
        let land = r.terrainContext.provinces[pid]
        let ratios: [Double] = land.isNull || land.biomes.isNull ? [] : land.biomes.asArray.map { let v = $0.asNumber; return v.isFinite ? v : -1.0 }
        let main = ratios.indices.max { ratios[$0] < ratios[$1] } ?? 4
        let prof = ForceMotion.terrainProfile(biome: main, mountain: land.mountain.isTruthy)
        let spIdx = Trade.of(r, pid)
        let spProf = Trade.profiles[min(Trade.profiles.count - 1, max(0, spIdx))]

        var rows = [JS]()
        let terrainName = prof.summary.components(separatedBy: "：").first ?? "平原"
        rows.append(makeLine("地形底质（\(terrainName)）", "商税 ×\(String(format: "%.2f", prof.tax)) · 天然防御 ×\(String(format: "%.2f", prof.defenseBonus))"))
        rows.append(makeLine("本地特产：\(spProf.name)（\(spProf.tier)）", spProf.effectText, "good"))
        for slot in WorldDepth.InfraSlot.allCases {
            let lvl = WorldDepth.infraLevel(r, provinceId: pid, slot: slot)
            if lvl > 0 { rows.append(makeLine("基建·\(slot.label)（\(lvl)级）", slot.effectNote, "good")) }
        }
        let dockLvl = SeaDominion.shipyardLevel(r, provinceId: pid)
        if Naval.sea?.ports.contains(where: { $0.provinceId == pid }) == true {
            rows.append(makeLine("海港船坞（\(dockLvl)级）", "泊位上限 \(SeaDominion.maxShipsForPort(r, provinceId: pid)) 艘", "good"))
        }
        if MaritimeWarfare.isPortBlockaded(r, provinceId: pid) {
            rows.append(makeLine("港口正遭敌舰封锁", "海贸断绝 · 登船禁行", "bad"))
        }
        if let dis = Regimes.disasterAt(r, pid) {
            rows.append(makeLine("当前天灾（\(dis)）", "人口/粮产受损", "bad"))
        }
        let o = JS.object(); o.items = .array(rows)
        return Data(o.json.utf8)
    }

    /// 宣战前「敌我双边实力对比卡」数据（陆海军规模、盟友参战预估、国库、科技、制海权与信誉影响）。
    public func warCompare(attacker aIdx: Int, defender dIdx: Int) -> Data? {
        let r = run, nations = r.world.nations.asArray
        guard nations.indices.contains(aIdx), nations.indices.contains(dIdx), aIdx != dIdx else { return nil }
        let aid = nations[aIdx].id.asString, did = nations[dIdx].id.asString

        func sideInfo(_ nid: String) -> JS {
            let o = JS.object()
            let armies = r.world.armies.asArray.filter { $0.nationId.optionalString == nid && $0.troops.asNumber > 0 && $0.status.asString != "destroyed" }
            let troops = armies.reduce(0) { $0 + $1.troops.asInt }
            let fleets = Naval.fleets(r).filter { $0.nationId.optionalString == nid && $0.status.asString != "lost" }
            let ships = fleets.reduce(0) { $0 + max(0, $1.ships.asInt) }
            let provs = r.world.provinces.asArray.reduce(0) { $1.controller.optionalString == nid ? $0 + 1 : $0 }
            let gold = Int((r.finance.nations[nid].gold.optionalNumber ?? 0).rounded())
            let milTech = WorldDepth.techLevel(r, nation: nid, branch: .military)
            let navTech = WorldDepth.techLevel(r, nation: nid, branch: .naval)
            let era = HistoricalEra.current(r)
            let ic = Int(NuclearWarfare.ic(r, nationId: nid).rounded())
            let indIdx = NuclearWarfare.industryIndex(r, nationId: nid)
            let air = Int(NuclearWarfare.airPower(r, nationId: nid).rounded())
            let doc = MilitaryDoctrines.doctrine(r, nationId: nid)
            let compPower = Int(War26.compositePower(r, nid).total.rounded())
            let sea = SeaDominion.seaControl(r, nation: nid)
            let shock = Int((Regimes.defeatPenalty(r, nid) * 100).rounded())
            let rep = WorldDepth.reputation(r, nation: nid)
            // 预估参战盟友（同盟 + 共同防御条约 + 附庸/宗主）
            var allies = Set<String>()
            if let al = Vassals.allianceOf(r, nid) {
                for m in al.members.asArray where m.asString != nid && Vassals.alive(r, m.asString) { allies.insert(m.asString) }
            }
            for dp in DiplomacyDeep.defensePartners(r, of: nid) { allies.insert(dp) }
            if let ov = Vassals.overlord(r, nid), Vassals.alive(r, ov) { allies.insert(ov) }
            allies.remove(aid); allies.remove(did)
            let allyTroops = r.world.armies.asArray.filter { allies.contains($0.nationId.optionalString ?? "") && $0.troops.asNumber > 0 && $0.status.asString != "destroyed" }.reduce(0) { $0 + $1.troops.asInt }
            o.name = JS(Vassals.name(r, nid))
            o.provinces = JS(provs)
            o.armies = JS(armies.count)
            o.troops = JS(troops)
            o.ships = JS(ships)
            o.gold = JS(gold)
            o.milTech = JS(milTech)
            o.navTech = JS(navTech)
            o.milTierName = JS(WorldDepth.TechBranch.military.tierName(milTech, era: era))
            o.ic = JS(ic)
            o.industryIndex = JS((indIdx * 100).rounded() / 100)
            o.airPower = JS(air)
            o.doctrine = JS(doc.name)
            o.compositePower = JS(compPower)
            o.equipSummary = JS(UnitKinds.nationEquipmentSummary(era: era, milTech: milTech, navTech: navTech, ic: ic, airPower: air))
            o.seaControl = JS(sea.score)
            o.seaLabel = JS(sea.label)
            o.defeatShock = JS(shock)
            o.reputation = JS(rep)
            o.allyCount = JS(allies.count)
            o.allyNames = .array(allies.sorted().prefix(4).map { JS(Vassals.name(r, $0)) })
            o.allyTroops = JS(allyTroops)
            return o
        }

        let out = JS.object()
        out.attacker = sideInfo(aid)
        out.defender = sideInfo(did)
        let era = HistoricalEra.current(r)
        let milA = WorldDepth.techLevel(r, nation: aid, branch: .military)
        let milD = WorldDepth.techLevel(r, nation: did, branch: .military)
        let techRatio = Volley.techGapMultiplier(attackerTech: milA, defenderTech: milD, era: era)
        let indRatio = NuclearWarfare.industrialCombatRatio(r, attacker: aid, victim: did)
        let airRatio = NuclearWarfare.airSuperiorityBonus(r, attacker: aid, victim: did)
        let exchangeRatio = ((techRatio * indRatio * airRatio) * 100).rounded() / 100
        out.techMultiplier = JS((techRatio * 100).rounded() / 100)
        out.industryMultiplier = JS((indRatio * 100).rounded() / 100)
        out.airMultiplier = JS((airRatio * 100).rounded() / 100)
        out.exchangeRatio = JS(exchangeRatio)
        let activeTreaties = DiplomacyDeep.activeTreaties(r, aid, did)
        let breaksTreaty = !activeTreaties.isEmpty
        out.breaksTreaty = JS(breaksTreaty)
        out.reputationImpact = JS(breaksTreaty ? -18 : -4)
        out.warning = JS(breaksTreaty ? "警告：双方签有有效条约，强行宣战将撕毁条约并重创国际信誉（−18）！" : "宣战将触发双方现有同盟与共同防御条约响应。")
        return Data(out.json.utf8)
    }
}
