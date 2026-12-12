import Foundation

/// v39.2.1 经世济民 V2 · 模块 2：均势合纵、防两线受敌与理性媾和大外交引擎（Grand Diplomacy AI）。
///
/// 核心职责：
/// 补强列国宏观纵横捭阖的理性与戏剧性，避免 AI 在霸权强邻步步紧逼时仍互相内耗，或深陷三线大战仍死不低头：
/// 1. **霸权威胁识别与合纵连横（Balance-of-Power Coalition Balancing）**：
///    - 扫描全图活跃列强，读取 `DiplomacyDeep.hegemonThreat`，识别对本国威胁最大的超级霸主；
///    - 自动向同样忌惮该霸主、关系不恶且尚未缔约的中大型国家释放善意（`DiplomacyDeep.adjustOpinionMod`），
///      并在信任成熟且共同威胁足够高时促成互不侵犯或防御协定（`DiplomacyDeep.upsertTreaty`），
///      自然演化出「战国合纵」「反霸同盟」等宏大历史格局！
/// 2. **军政联动的次要战线降温与议和信号（Two-Front Détente & Peace Readiness）**：
///    - 读取 `WarOutcomeAssessmentAI` 写入的 `r.regimes.warOutcomeV2[nationId]`；
///    - 当同时交战敌国 ≥ 2 或国家处于危急求和态（`urgent_armistice`）时，主动对 `priorityPeaceEnemyId`
///      释放缓和外交信号并写入 `r.regimes.diplomacyV2[nationId]` 供和谈判定提高停战成功率，真正践行「远交近攻」！
/// 3. **盟友关系常态维系（Alliance Cohesion Maintenance）**：
///    - 对现有防御协定伙伴（`DiplomacyDeep.defensePartners`）定期修好以稳固同盟根基。
public enum GrandDiplomacyAI {

    // MARK: - 1. 外交战略姿态与评估结果模型

    public enum DiplomaticDoctrine: String, Codable, CaseIterable, Sendable {
        case balanceAgainstHegemon = "balance_hegemon" // 合纵抗霸：联合周边强国遏制超级霸权
        case distantAllyNearStrike = "distant_near"    // 远交近攻：拉拢次要邻国集中精力对付主敌
        case seekSeparatePeace = "separate_peace"      // 缓敌止战：深陷多线危局，力促次要方向停战
        case secureTradePeace = "trade_peace"          // 睦邻兴商：和平期广结互不侵犯保障发育

        public var label: String {
            switch self {
            case .balanceAgainstHegemon: return "合纵抗霸"
            case .distantAllyNearStrike: return "远交近攻"
            case .seekSeparatePeace:     return "缓敌止战"
            case .secureTradePeace:      return "睦邻安边"
            }
        }
    }

    public struct DiplomacyDecision: Equatable, Sendable {
        public let nationId: String
        public let monthKey: Int
        public let doctrine: DiplomaticDoctrine
        public let topHegemonId: String?
        public let topHegemonThreat: Int
        public let courtedPartnerId: String?
        public let signedTreatyKind: String?
        public let peaceDetenteTargetId: String?
        public let summaryNote: String
    }

    // MARK: - 2. 月度大外交纵横评估总入口（每国每 3 个月执行一次实质缔约以保持节制）

    public static func evaluateAndAct(
        _ r: JS,
        nationId id: String,
        monthKey: Int,
        atWar: Bool,
        diplomaticSkill: Int,
        provinceCount: Int
    ) -> DiplomacyDecision {
        // 读取军事 AI V2 写回的战局评估与优先议和建议
        let warRec = r.regimes.warOutcomeV2.isNull ? JS.null : r.regimes.warOutcomeV2[id]
        let warAim = warRec.isNull ? "" : (warRec.aim.optionalString ?? "")
        let peaceTarget = warRec.isNull ? nil : warRec.separatePeaceTarget.optionalString
        let activeEnemies = currentEnemyIds(r, nationId: id)

        // 1. 识别天下头号霸权威胁国（排除自身与现有防御盟友）
        let allies = Set(DiplomacyDeep.defensePartners(r, of: id))
        let enemySet = Set(activeEnemies)
        var topHegId: String? = nil
        var topHegName: String = ""
        var topHegThreat = 0

        var aliveNations = [(id: String, name: String, land: Int)]()
        for n in r.world.nations.asArray {
            let nid = n.fieldString("id")
            guard !nid.isEmpty, nid != id else { continue }
            let lc = Regimes.monthLandCount(r, nid)
            guard lc > 0 else { continue }
            aliveNations.append((nid, n.fieldString("name"), lc))
            guard !allies.contains(nid) else { continue }
            let th = DiplomacyDeep.hegemonThreat(r, of: nid)
            let weighted = th + (lc > max(8, Int(Double(provinceCount) * 1.45)) ? 14 : 0)
            if weighted > topHegThreat || (weighted == topHegThreat && Collate.less(nid, topHegId ?? "~")) {
                topHegThreat = weighted
                topHegId = nid
                topHegName = n.fieldString("name")
            }
        }
        aliveNations.sort { Collate.less($0.id, $1.id) }

        // 2. 判定本季外交大战略
        let doctrine: DiplomaticDoctrine
        if activeEnemies.count >= 2 || warAim == "urgent_armistice" || (atWar && peaceTarget != nil) {
            doctrine = .seekSeparatePeace
        } else if topHegId != nil && topHegThreat >= 36 && provinceCount <= 28 {
            doctrine = .balanceAgainstHegemon
        } else if atWar {
            doctrine = .distantAllyNearStrike
        } else {
            doctrine = .secureTradePeace
        }

        // 每 3 个月按国号哈希错峰执行实质外交动作，避免关系刷屏暴涨
        let slot = Int(MilitaryV2.fnv1a64(id) % 3)
        let actionDue = (monthKey % 3 == slot)

        var courtedId: String? = nil
        var courtedName = ""
        var signedKind: String? = nil
        var detenteId: String? = nil

        if actionDue {
            // 动作 A：若处于多线/危局求和态，向次要战线敌国释放温和停战信号
            if doctrine == .seekSeparatePeace, let pt = peaceTarget, enemySet.contains(pt) {
                let delta = 2.0 + MilitaryV2.clamp(Double(diplomaticSkill - 45) * 0.05, 0.0, 2.8)
                DiplomacyDeep.adjustOpinionMod(r, id, pt, delta: delta)
                detenteId = pt
            }

            // 动作 B：在和平邻国与潜在反霸伙伴中挑选最具价值的 1 位拉拢对象
            let maxDefensePacts = diplomaticSkill >= 72 ? 3 : 2
            // 保存下标即可，避免在循环中反复借用、替换含两个字符串的可选元组。
            var bestIndex: Int?
            var bestScore = 8.0
            var bestOpinion = 0
            for (index, cand) in aliveNations.enumerated() {
                guard cand.id != topHegId, !enemySet.contains(cand.id) else { continue }
                // 避免同时拉拢过于弱小或已经签满防御协定的国家
                guard cand.land >= max(2, provinceCount / 5) else { continue }
                let rep = DiplomacyDeep.opinion(r, id, cand.id)
                guard rep.score >= -32 else { continue }

                var sc = Double(rep.score) * 0.65 + min(30.0, Double(cand.land) * 1.3)
                if let heg = topHegId {
                    let candVsHeg = DiplomacyDeep.opinion(r, cand.id, heg).score
                    if candVsHeg < 0 { sc += Double(-candVsHeg) * 0.55 } // 敌之敌即吾友
                }
                if allies.contains(cand.id) {
                    // 仅当现有盟友关系下滑时适度修好维系
                    sc = rep.score < 45 ? (42.0 - Double(rep.score)) : -99.0
                }
                if sc > bestScore {
                    bestIndex = index
                    bestScore = sc
                    bestOpinion = rep.score
                }
            }

            if let bestIndex {
                let pick = aliveNations[bestIndex]
                courtedId = pick.id
                courtedName = pick.name
                let gain = 2.2 + MilitaryV2.clamp(Double(diplomaticSkill - 45) * 0.06, 0.0, 3.2)
                DiplomacyDeep.adjustOpinionMod(r, id, pick.id, delta: gain)

                // 若信任深厚且尚未缔约，克制缔结互不侵犯或合纵防御协定
                if !allies.contains(pick.id) {
                    let hasNap = DiplomacyDeep.hasTreaty(r, id, pick.id, kind: "nonAggression")
                    if doctrine == .balanceAgainstHegemon && allies.count < maxDefensePacts && bestOpinion >= 38 && topHegThreat >= 42 {
                        DiplomacyDeep.upsertTreaty(r, a: id, b: pick.id, kind: "defense", years: 8)
                        signedKind = "defense"
                    } else if !hasNap && bestOpinion >= 14 {
                        DiplomacyDeep.upsertTreaty(r, a: id, b: pick.id, kind: "nonAggression", years: 6)
                        signedKind = "nonAggression"
                    }
                }
            }
        }

        // 持久化本国外交战略快照，供和谈/宣战权重与奏折面板 读取
        if r.regimes.diplomacyV2.isNull { r.regimes.diplomacyV2 = .object() }
        let rec = JS.object()
        rec.monthKey = JS(monthKey)
        rec.doctrine = JS(doctrine.rawValue)
        rec.doctrineLabel = JS(doctrine.label)
        rec.topHegemonId = topHegId.map(JS.init) ?? .null
        rec.topHegemonThreat = JS(topHegThreat)
        rec.preferPeaceWith = (detenteId ?? peaceTarget).map(JS.init) ?? .null
        rec.avoidNewWars = JS(atWar || activeEnemies.count >= 1 || doctrine == .seekSeparatePeace)
        r.regimes.diplomacyV2[id] = rec

        let note: String
        if let sk = signedKind, !courtedName.isEmpty {
            let tLabel = sk == "defense" ? "合纵防御协定" : "互不侵犯盟约"
            note = "奉行「\(doctrine.label)」，与\(courtedName)缔结\(tLabel)"
        } else if doctrine == .balanceAgainstHegemon, !topHegName.isEmpty {
            let tail = courtedName.isEmpty ? "密切戒备" : "，遣使修好\(courtedName)以谋牵制"
            note = "奉行「合纵抗霸」，防备\(topHegName)独大\(tail)"
        } else if doctrine == .seekSeparatePeace {
            note = "战线吃紧，外交转向「缓敌止战」，力争优先平息次要战端"
        } else {
            let tail = courtedName.isEmpty ? "维持四邻平稳" : "，遣使友善往来\(courtedName)"
            note = "奉行「\(doctrine.label)」\(tail)"
        }

        return DiplomacyDecision(
            nationId: id,
            monthKey: monthKey,
            doctrine: doctrine,
            topHegemonId: topHegId,
            topHegemonThreat: topHegThreat,
            courtedPartnerId: courtedId,
            signedTreatyKind: signedKind,
            peaceDetenteTargetId: detenteId,
            summaryNote: note
        )
    }

    private static func currentEnemyIds(_ r: JS, nationId id: String) -> [String] {
        var res = [String]()
        guard !r.world.relations.isNull else { return res }
        for rel in r.world.relations.asArray {
            guard rel.fieldString("status") == "war" || rel.fieldString("type") == "war" else { continue }
            let a = rel.fieldString("a").isEmpty ? rel.fieldString("source") : rel.fieldString("a")
            let b = rel.fieldString("b").isEmpty ? rel.fieldString("target") : rel.fieldString("b")
            if a == id && !b.isEmpty { res.append(b) }
            else if b == id && !a.isEmpty { res.append(a) }
        }
        return Array(Set(res)).sorted(by: Collate.less)
    }
}
