import Foundation

/// v38.5.3（Phase 4.2）完善家族、王朝与近现代军政派系生态引擎（`DynastyLineageEngine`）：
/// 1. 多代血缘族谱树与五大继承法（嫡长男嗣 / 嫡长不论男女 / 兄终弟及 / 宗亲公推 / 派系贤能）；
/// 2. 跨国联姻与王位/领地继承权宣称（强宣称 / 弱宣称，可触发联统或继承战争）；
/// 3. **家族迁徙轨线**（记录发迹、分封、南渡、流亡、复国的地图坐标与年份，供舆图连线绘制）；
/// 4. **家族与军政实权深度绑定**（将领/舰队提督/空军司令/内阁重臣归属统计、立功受封/败仗失势、尾大不掉兵变预警）；
/// 5. **传家家风**（多代传承特质，自动适配古代门阀与近现代军政派系双模式）。
public enum DynastyLineageEngine {

    public enum SuccessionLaw: String, Codable, CaseIterable, Sendable {
        case agnaticPrimogeniture  = "agnatic_primogeniture"  // 嫡长男嗣
        case cognaticPrimogeniture = "cognatic_primogeniture" // 嫡长不论男女
        case seniority             = "seniority"              // 兄终弟及
        case electiveCourt         = "elective_court"         // 宗亲公推
        case meritFaction          = "merit_faction"          // 派系贤能（近现代/共和）

        public var label: String {
            switch self {
            case .agnaticPrimogeniture:  return "嫡长男嗣"
            case .cognaticPrimogeniture: return "嫡长均继"
            case .seniority:             return "兄终弟及"
            case .electiveCourt:         return "宗亲公推"
            case .meritFaction:          return "派系贤能"
            }
        }
    }

    public enum HouseEthos: String, Codable, CaseIterable, Sendable {
        case martialHouse     = "martial"      // 将门虎子 / 铁血陆军派
        case statecraftHouse  = "statecraft"   // 累世公卿 / 官僚文官派
        case mercantileHouse  = "mercantile"   // 商贾巨族 / 财阀实业派
        case scholarlyHouse   = "scholarly"    // 儒林清流 / 科教改革派
        case maritimeHouse    = "maritime"     // 航海世家 / 远洋海军派
        case aviationFaction  = "aviation"     // 航空新锐 / 战略空军派

        public func title(modern: Bool) -> String {
            switch self {
            case .martialHouse:    return modern ? "陆军强硬派" : "将门虎子"
            case .statecraftHouse: return modern ? "内阁文官派" : "累世公卿"
            case .mercantileHouse: return modern ? "工商实业派" : "商贾巨族"
            case .scholarlyHouse:  return modern ? "改革学界派" : "儒林清流"
            case .maritimeHouse:   return modern ? "远洋海军派" : "航海世家"
            case .aviationFaction: return modern ? "战略空军派" : "御风奇谋"
            }
        }
    }

    public struct LineageMember: Codable, Sendable, Equatable, Identifiable {
        public let id: Int
        public let familyId: Int
        public let name: String
        public let gender: Int          // 0 = male, 1 = female
        public let generation: Int
        public let fatherId: Int?
        public let motherId: Int?
        public let isLegitimate: Bool
        public let birthYear: Int
        public var deathYear: Int?
        public var alive: Bool
        public var military: Int
        public var administrative: Int
        public var diplomatic: Int
        public var charisma: Int
        public var officeRole: String?  // general / admiral / air_marshal / chancellor / governor

        public init(
            id: Int, familyId: Int, name: String, gender: Int, generation: Int,
            fatherId: Int? = nil, motherId: Int? = nil, isLegitimate: Bool = true,
            birthYear: Int, deathYear: Int? = nil, alive: Bool = true,
            military: Int = 50, administrative: Int = 50, diplomatic: Int = 50, charisma: Int = 50,
            officeRole: String? = nil
        ) {
            self.id = id; self.familyId = familyId; self.name = name; self.gender = gender
            self.generation = generation; self.fatherId = fatherId; self.motherId = motherId
            self.isLegitimate = isLegitimate; self.birthYear = birthYear; self.deathYear = deathYear
            self.alive = alive; self.military = military; self.administrative = administrative
            self.diplomatic = diplomatic; self.charisma = charisma; self.officeRole = officeRole
        }

        public var compositeStat: Int { military + administrative + diplomatic + charisma }
    }

    /// 跨国继承权宣称（由联姻、血缘或逊位产生）。
    public struct SuccessionClaim: Codable, Sendable, Equatable, Identifiable {
        public enum Strength: String, Codable, Sendable {
            case strong = "strong" // 强宣称（可直启联统/继承战争）
            case weak   = "weak"   // 弱宣称（敌国幼主/摄政/内乱时可发动）
        }
        public let id: String
        public let claimantFamilyId: Int
        public let claimantNationId: String
        public let targetNationId: String
        public let targetProvinceId: String? // nil 表示王位总宣称
        public let strength: Strength
        public let createdYear: Int
        public let expiresYear: Int
        public let originNote: String

        public init(id: String, claimantFamilyId: Int, claimantNationId: String, targetNationId: String, targetProvinceId: String? = nil, strength: Strength, createdYear: Int, expiresYear: Int, originNote: String) {
            self.id = id; self.claimantFamilyId = claimantFamilyId; self.claimantNationId = claimantNationId
            self.targetNationId = targetNationId; self.targetProvinceId = targetProvinceId
            self.strength = strength; self.createdYear = createdYear; self.expiresYear = expiresYear
            self.originNote = originNote
        }

        public func canPressWar(currentYear: Int, targetInRegencyOrCrisis: Bool) -> Bool {
            guard currentYear <= expiresYear, claimantNationId != targetNationId else { return false }
            return strength == .strong || targetInRegencyOrCrisis
        }
    }

    /// 家族迁徙轨线节点（对标并超越 FMS v2「家族史册 · 迁徙路线图」）。
    public struct MigrationStop: Codable, Sendable, Equatable {
        public enum Kind: String, Codable, Sendable {
            case origin      = "origin"      // 龙兴发迹
            case enfeoffment = "enfeoffment" // 开府分封
            case relocation  = "relocation"  // 迁都南渡
            case exile       = "exile"       // 失国流亡
            case restoration = "restoration" // 光复还都
        }
        public let year: Int
        public let provinceId: String
        public let placeName: String
        public let nationName: String
        public let x: Float
        public let y: Float
        public let kind: Kind
        public let note: String

        public init(year: Int, provinceId: String, placeName: String, nationName: String, x: Float, y: Float, kind: Kind, note: String) {
            self.year = year; self.provinceId = provinceId; self.placeName = placeName
            self.nationName = nationName; self.x = x; self.y = y; self.kind = kind; self.note = note
        }
    }

    public enum CoupRiskLevel: String, Codable, Sendable, Equatable {
        case stable
        case restless
        case coupWarning
        case mutinyImminent
    }

    public struct FamilyPowerReport: Sendable, Equatable {
        public let familyId: Int
        public let generals: Int
        public let admirals: Int
        public let airMarshals: Int
        public let ministers: Int
        public let powerScore: Double
        public let powerShare: Double // 0...1 占全国军政实权比例
        public let loyalty: Double    // 0...100
        public let coupRisk: CoupRiskLevel
    }

    /// 按指定继承法确定性遴选法定继承人（排除现任君主与已故成员）。
    public static func selectHeir(
        currentRulerId: Int,
        members: [LineageMember],
        law: SuccessionLaw
    ) -> LineageMember? {
        let alive = members.filter { $0.alive && $0.id != currentRulerId }
        guard !alive.isEmpty else { return nil }

        let children = alive.filter { $0.fatherId == currentRulerId || $0.motherId == currentRulerId }
        switch law {
        case .agnaticPrimogeniture:
            let pool = children.filter { $0.gender == 0 && $0.isLegitimate }
            let fallback1 = pool.isEmpty ? children.filter { $0.gender == 0 } : pool
            let fallback2 = fallback1.isEmpty ? alive.filter { $0.gender == 0 } : fallback1
            let finalPool = fallback2.isEmpty ? alive : fallback2
            return finalPool.min { a, b in
                if a.isLegitimate != b.isLegitimate { return a.isLegitimate }
                if a.generation != b.generation { return a.generation < b.generation }
                if a.birthYear != b.birthYear { return a.birthYear < b.birthYear }
                return a.id < b.id
            }

        case .cognaticPrimogeniture:
            let pool = children.filter(\.isLegitimate)
            let finalPool = pool.isEmpty ? (children.isEmpty ? alive : children) : pool
            return finalPool.min { a, b in
                if a.isLegitimate != b.isLegitimate { return a.isLegitimate }
                if a.birthYear != b.birthYear { return a.birthYear < b.birthYear }
                return a.id < b.id
            }

        case .seniority:
            return alive.min { a, b in
                if a.generation != b.generation { return a.generation < b.generation }
                if a.birthYear != b.birthYear { return a.birthYear < b.birthYear }
                return a.id < b.id
            }

        case .electiveCourt, .meritFaction:
            return alive.max { a, b in
                let sa = a.compositeStat + (a.isLegitimate && law == .electiveCourt ? 20 : 0)
                let sb = b.compositeStat + (b.isLegitimate && law == .electiveCourt ? 20 : 0)
                if sa != sb { return sa < sb }
                return a.id > b.id
            }
        }
    }

    /// 跨国联姻达成时生成双向/单向继承权宣称（默认有效 45 年）。
    public static func createMarriageClaim(
        fromFamilyId: Int,
        fromNationId: String,
        targetNationId: String,
        targetNationName: String,
        currentYear: Int,
        isDirectRoyalHeir: Bool
    ) -> SuccessionClaim {
        SuccessionClaim(
            id: "claim-\(fromFamilyId)-\(targetNationId)-\(currentYear)",
            claimantFamilyId: fromFamilyId,
            claimantNationId: fromNationId,
            targetNationId: targetNationId,
            targetProvinceId: nil,
            strength: isDirectRoyalHeir ? .strong : .weak,
            createdYear: currentYear,
            expiresYear: currentYear + 45,
            originNote: "因与\(targetNationName)王室联姻而取得\(isDirectRoyalHeir ? "强" : "弱")继承宣称"
        )
    }

    /// 评估全国各世家/军政派系的军政实权占比与尾大不掉兵变风险。
    public static func evaluatePowerBalance(
        members: [LineageMember],
        loyaltyByFamily: [Int: Double],
        rulingFamilyId: Int
    ) -> [FamilyPowerReport] {
        struct Tally { var gen = 0, adm = 0, air = 0, min = 0, score = 0.0 }
        var map = [Int: Tally]()
        for m in members where m.alive {
            var t = map[m.familyId] ?? Tally()
            t.score += 1.0
            switch m.officeRole {
            case "general":     t.gen += 1; t.score += 8.0 + Double(m.military) * 0.06
            case "admiral":     t.adm += 1; t.score += 7.0 + Double(m.military) * 0.05
            case "air_marshal": t.air += 1; t.score += 7.0 + Double(m.military) * 0.05
            case "chancellor":  t.min += 1; t.score += 9.0 + Double(m.administrative) * 0.06
            case "governor":    t.min += 1; t.score += 5.0
            default: break
            }
            map[m.familyId] = t
        }
        let total = max(1.0, map.values.reduce(0.0) { $0 + $1.score })
        return map.keys.sorted().map { fid in
            let t = map[fid]!
            let share = t.score / total
            let loy = max(0, min(100, loyaltyByFamily[fid] ?? (fid == rulingFamilyId ? 85 : 55)))
            let risk: CoupRiskLevel
            if fid == rulingFamilyId {
                risk = .stable
            } else if share >= 0.52 && loy < 25 && (t.gen + t.adm + t.air) >= 2 {
                risk = .mutinyImminent
            } else if share >= 0.42 && loy < 38 {
                risk = .coupWarning
            } else if share >= 0.30 && loy < 48 {
                risk = .restless
            } else {
                risk = .stable
            }
            return FamilyPowerReport(
                familyId: fid,
                generals: t.gen, admirals: t.adm, airMarshals: t.air, ministers: t.min,
                powerScore: t.score, powerShare: share, loyalty: loy, coupRisk: risk
            )
        }
    }

    /// 追加迁徙轨线节点（自动去重连续同州驻留，保留最多 32 个关键历史节点）。
    public static func appendMigrationStop(_ trail: inout [MigrationStop], stop: MigrationStop, maxStops: Int = 32) {
        if let last = trail.last, last.provinceId == stop.provinceId && last.kind == stop.kind {
            return
        }
        trail.append(stop)
        if trail.count > maxStops {
            // 始终保留第 0 个龙兴发迹地，裁掉次早节点
            trail.remove(at: 1)
        }
    }

    // MARK: - v38.5.6 App 模式家族与军政派系实权月度监控桥（100% 确定性，零影响 Golden Tests）

    /// 每月（及开局第 1 日）评估各国门阀/军政派系实权占比、继承法与尾大不掉预警，写入 `r.regimes.factionPower`。
    public static func monthlyBridgeTick(_ r: JS, soa: WorldSoA) {
        guard UnitKinds.enabled, !r.regimes.isNull, r.regimes.enabled.isTruthy else { return }
        let day = r.world.day.asInt
        guard day == 1 || day % 30 == 0 || r.regimes.factionPower.isNull else { return }

        let era = HistoricalEra.current(r)
        let isModern = era.isModernEra
        let year = HistoricalEra.displayYear(r)

        // 统计各国当前实控州数
        var provCountByNation = [String: Int]()
        for pi in 0..<soa.provinceCount {
            let ci = Int(soa.provController[pi])
            if ci >= 0 && ci < soa.nationCount {
                provCountByNation[soa.nationIds[ci], default: 0] += 1
            }
        }

        // 收集在世人物与家族映射
        var membersByNation = [String: [LineageMember]]()
        if !r.kin.isNull && !r.kin.persons.isNull {
            let stateNationById: [Int: String] = {
                var m = [Int: String]()
                for n in r.world.nations.asArray {
                    let sid = n.stateId.safeOptionalInt ?? 0
                    if sid > 0 { m[sid] = n.fieldString("id") }
                }
                return m
            }()
            for key in r.kin.persons.objectKeys.sorted() {
                let p = r.kin.persons[key]
                guard p.isAlive.isTruthy else { continue }
                let sid = p.stateId.safeOptionalInt ?? 0
                let nid = stateNationById[sid] ?? p.nationId.optionalString ?? ""
                guard !nid.isEmpty else { continue }
                let fid = p.familyId.safeOptionalInt ?? 0
                guard fid > 0 else { continue }
                let pid = p.id.safeOptionalInt ?? 0
                var officeRole: String? = nil
                if !p.roles.isNull && p.roles.isArray {
                    for role in p.roles.asArray where role.endTime.isNull {
                        let rt = role.roleType.optionalString ?? ""
                        if rt.contains("general") || rt.contains("army") { officeRole = "general"; break }
                        if rt.contains("admiral") || rt.contains("fleet") { officeRole = "admiral"; break }
                        if rt.contains("leader") || rt.contains("chancellor") || rt.contains("minister") { officeRole = "chancellor"; break }
                        if rt.contains("governor") { officeRole = "governor"; break }
                    }
                }
                let sk = p.base
                membersByNation[nid, default: []].append(LineageMember(
                    id: pid,
                    familyId: fid,
                    name: p.identity.name.optionalString ?? "",
                    gender: p.gender.safeOptionalInt ?? 0,
                    generation: p.generation.safeOptionalInt ?? 1,
                    fatherId: p.fatherId.safeOptionalInt,
                    motherId: p.motherId.safeOptionalInt,
                    isLegitimate: true,
                    birthYear: year - max(18, min(75, p.age.safeOptionalInt ?? 32)),
                    alive: true,
                    military: Int(sk.military.optionalNumber ?? 50),
                    administrative: Int(sk.administrative.optionalNumber ?? 50),
                    diplomatic: Int(sk.diplomatic.optionalNumber ?? 50),
                    charisma: Int(sk.charisma.optionalNumber ?? 50),
                    officeRole: officeRole
                ))
            }
        }

        let powerObj = JS.object()
        for n in r.world.nations.asArray {
            let nid = n.fieldString("id")
            guard (provCountByNation[nid] ?? 0) > 0 else { continue }
            let polity = n.polity.optionalString ?? "Kingdom"
            let law: SuccessionLaw = (isModern || polity == "Republic" || polity == "Federation") ? .meritFaction : .agnaticPrimogeniture
            let rulingFam = People.rulingFamilyId(r, nid)
            let members = membersByNation[nid] ?? []
            var loyaltyMap = [Int: Double]()
            if !r.kin.isNull && !r.kin.families.isNull {
                for m in members {
                    if loyaltyMap[m.familyId] == nil {
                        let fam = r.kin.families[String(m.familyId)]
                        let loy = fam.loyalty.optionalNumber ?? (m.familyId == rulingFam ? 85.0 : 58.0)
                        loyaltyMap[m.familyId] = loy
                    }
                }
            }
            let reports = evaluatePowerBalance(members: members, loyaltyByFamily: loyaltyMap, rulingFamilyId: rulingFam)
            let top = reports.max { a, b in
                if abs(a.powerShare - b.powerShare) > 1e-6 { return a.powerShare < b.powerShare }
                return a.familyId > b.familyId
            }
            let worstRisk: CoupRiskLevel = reports.contains { $0.coupRisk == .mutinyImminent } ? .mutinyImminent
                : (reports.contains { $0.coupRisk == .coupWarning } ? .coupWarning
                   : (reports.contains { $0.coupRisk == .restless } ? .restless : .stable))

            // 古代/火器时代尾大不掉时温和施压国运（绝不在近现代史实剧本乱刷杂牌分裂政权）
            if !isModern && (worstRisk == .coupWarning || worstRisk == .mutinyImminent),
               !r.destiny.isNull && !r.destiny.nations[nid].isNull {
                let curDest = r.destiny.nations[nid].destiny.optionalNumber ?? 50.0
                let delta = worstRisk == .mutinyImminent ? 1.2 : 0.5
                r.destiny.nations[nid].destiny = JS(max(15.0, curDest - delta))
            }

            let rec = JS.object()
            rec.rulingFamilyId = JS(rulingFam)
            rec.topFamilyId = JS(top?.familyId ?? rulingFam)
            rec.topShare = JS(((top?.powerShare ?? 1.0) * 1000.0).rounded() / 1000.0)
            rec.coupRisk = JS(worstRisk.rawValue)
            rec.successionLaw = JS(law.rawValue)
            rec.familyCount = JS(reports.count)
            powerObj[nid] = rec
        }
        r.regimes.factionPower = powerObj
    }
}
