import Foundation

/// Province sieges and capture (war47-occupation advanceOwnedTacticsOccupation47): hostile armies
/// standing on enemy land open a siege at the province's resistance capacity; each due army strikes
/// the resistance (defenders repair it); at zero the strongest besieger takes the province. With the
/// web's empty-town rule a province with no defending army is taken on arrival.
public struct OccupationWorld: Codable, Sendable, Equatable {
    public struct Army: Codable, Sendable, Equatable {
        public var id: String; public var nation: Int; public var province: Int; public var status: String
        /// Province combat values (civilization47-combat province reader) and the blockade multiplier.
        public var efficiency: Double; public var damageToProvince: Double; public var multiplier: Int
    }
    public struct Siege: Codable, Sendable, Equatable {
        public var province: Int; public var controller: Int; public var attacker: Int
        public var maximum: Double; public var resistance: Double; public var started: Int; public var pulse: Int
    }
    public var tick: Int
    public var nationIds: [String]
    public var owners: [Int]
    public var wars: [[Int]]
    public var armies: [Army]
    public var sieges: [Siege]
    public var capacity: [Double]
    public var unopposed: String

    public func atWar(_ a: Int, _ b: Int) -> Bool { a != b && wars.contains { $0[0] == a && $0[1] == b || $0[0] == b && $0[1] == a } }

    /// One pass over every province. Returns the captures in order (province, capturing army or nil).
    public mutating func advance(due: Set<String>) -> [(province: Int, army: String?)] {
        // reconcileOccupation: drop sieges whose province changed hands or whose war ended.
        sieges = sieges.filter { owners.indices.contains($0.province) && owners[$0.province] == $0.controller && atWar($0.attacker, $0.controller) }
        var local = [Int: [Int]]()
        for (i, a) in armies.enumerated() where a.province >= 0 && a.status != "retreating" { local[a.province, default: []].append(i) }
        var captures = [(province: Int, army: String?)]()
        let f = Native.fr
        for p in owners.indices {
            let group = local[p] ?? []
            var k = sieges.firstIndex { $0.province == p }
            if k == nil && !group.contains(where: { atWar(armies[$0].nation, owners[p]) }) { continue }
            // forcesFromGroup: the strongest hostile nation (ties by nation id) against the defenders.
            var powers = [Int: Double](), order = [Int]()
            for i in group {
                let a = armies[i], e = a.efficiency * Double(a.multiplier)
                if a.nation != owners[p] && atWar(a.nation, owners[p]) { if powers[a.nation] == nil { order.append(a.nation) }; powers[a.nation, default: 0] += e }
            }
            let rank = order.sorted { x, y in powers[x]! != powers[y]! ? powers[x]! > powers[y]! : Collate.less(nationIds[x], nationIds[y]) }
            let attacker = rank.first
            if attacker == nil && k == nil { continue }
            let attackers = group.filter { armies[$0].nation == attacker }
            let defenders = group.filter { attacker != nil && armies[$0].nation != attacker && atWar(armies[$0].nation, attacker!) }
            let immediate = unopposed == "takeover" && !attackers.isEmpty && defenders.isEmpty
            if k == nil, let attacker {
                let m = capacity[p]
                sieges.append(Siege(province: p, controller: owners[p], attacker: attacker, maximum: m, resistance: m, started: tick, pulse: tick))
                k = sieges.count - 1
            }
            guard let s = k else { continue }
            if let attacker { sieges[s].attacker = attacker }
            var conqueror: Int? = immediate ? attacker : nil
            var captor: String? = immediate ? attackers.map { armies[$0].id }.sorted(by: Collate.less).first : nil
            if immediate { sieges[s].resistance = 0 }
            else {
                for i in group.filter({ due.contains(armies[$0].id) }).sorted(by: { Collate.less(armies[$0].id, armies[$1].id) }) {
                    let a = armies[i]
                    let base = f(a.damageToProvince * a.efficiency), damage = a.multiplier == 2 ? f(f(base) * 2) : base
                    if a.nation == owners[p] { sieges[s].resistance = min(sieges[s].maximum, sieges[s].resistance + damage) }
                    else if atWar(a.nation, owners[p]) { sieges[s].attacker = a.nation; sieges[s].resistance = max(0, sieges[s].resistance - damage) }
                    sieges[s].pulse = tick
                    if sieges[s].resistance == 0 { conqueror = a.nation; captor = a.id; break }
                }
            }
            if sieges[s].resistance == 0, let next = conqueror {
                owners[p] = next
                captures.append((p, captor))
                sieges.remove(at: s)
            } else if attacker == nil && sieges[s].resistance == sieges[s].maximum {
                sieges.remove(at: s)
            }
        }
        return captures
    }
}

/// v39.0.2 零飞地盟军占领归属解析器（仅在 App 规则启用时生效，零影响经典 Golden 测试）：
/// 1. 优先归还同阵营参战的法理原主 / 战前原主（如川军、桂军、八路军收复沦陷城池直接归还法理主权方）；
/// 2. 附庸 / 傀儡国在其法理核心与历史宣称区之外的占领自动移交参战宗主国（如伪满洲国打入关内归日本，避免伪满长蛇乱占全图）；
/// 3. 接壤防飞地：若攻城方不与目标州接壤且非独立跨海登陆，移交紧邻目标州的参战盟友（主战国 > 宗主 > 累计围城贡献 > 接壤州数）；
/// 4. 远征助战规则：若攻城方为次要参战盟友、未以自身法理核心接壤，而同阵营主战国正直接接壤目标州，则移交受助主战国；
/// 5. 多国共同围城时按累计围城伤害（而非军队编号字典序尾刀）判定归属。
public enum OccupationBeneficiary {
    public enum Reason: String, Sendable, Equatable {
        case direct
        case legalRestoration
        case overlordFromVassal
        case adjacentAlly
        case assistedWarLeader
        case highestSiegeContribution
    }

    public struct Resolution: Sendable, Equatable {
        public let beneficiary: String
        public let reason: Reason
        public init(beneficiary: String, reason: Reason) {
            self.beneficiary = beneficiary
            self.reason = reason
        }
    }

    public struct Context: Sendable {
        public let provinceId: String
        public let oldController: String
        public let legalOwner: String?
        public let initialWarOwner: String?
        public let captor: String
        public let aliveNations: Set<String>
        /// 与攻城方同侧对抗 `oldController` 的参战友军集合（含攻城方自身、宗主、附庸、同盟及共同交战国）。
        public let coBelligerents: Set<String>
        /// 本场战争与攻城方同侧的主战国（战起国/受助盟主）。
        public let primaryWarLeaders: Set<String>
        /// 任意国家 -> 其宗主国（若无则不在字典中）。
        public let overlordOf: [String: String]
        /// 附庸国可保留占领权的历史宣称州 ID 集合（如伪满仅保留东北与热河）。
        public let vassalClaimPids: [String: Set<String>]
        /// 与目标州陆路接壤的各国控制州数。
        public let adjacentCounts: [String: Int]
        /// 与目标州陆路接壤且该邻州为自身法理核心的国家集合。
        public let adjacentCoreHolders: Set<String>
        /// 攻城方是否为独立跨海登陆（近期下船或实控目标州海港）。
        public let isIndependentSeaLanding: Bool
        /// 本次围城各国累计造成的城防伤害。
        public let siegeContributions: [String: Double]

        public init(
            provinceId: String,
            oldController: String,
            legalOwner: String?,
            initialWarOwner: String?,
            captor: String,
            aliveNations: Set<String>,
            coBelligerents: Set<String>,
            primaryWarLeaders: Set<String>,
            overlordOf: [String: String],
            vassalClaimPids: [String: Set<String>] = [:],
            adjacentCounts: [String: Int],
            adjacentCoreHolders: Set<String>,
            isIndependentSeaLanding: Bool,
            siegeContributions: [String: Double] = [:]
        ) {
            self.provinceId = provinceId
            self.oldController = oldController
            self.legalOwner = legalOwner
            self.initialWarOwner = initialWarOwner
            self.captor = captor
            self.aliveNations = aliveNations
            self.coBelligerents = coBelligerents
            self.primaryWarLeaders = primaryWarLeaders
            self.overlordOf = overlordOf
            self.vassalClaimPids = vassalClaimPids
            self.adjacentCounts = adjacentCounts
            self.adjacentCoreHolders = adjacentCoreHolders
            self.isIndependentSeaLanding = isIndependentSeaLanding
            self.siegeContributions = siegeContributions
        }
    }

    private static func isEligibleAlly(_ id: String?, _ ctx: Context) -> String? {
        guard let id, !id.isEmpty, id != ctx.oldController,
              ctx.aliveNations.contains(id), ctx.coBelligerents.contains(id) else { return nil }
        return id
    }

    private static func isVassalOutsideOwnCore(_ id: String, _ ctx: Context) -> String? {
        guard let lord = isEligibleAlly(ctx.overlordOf[id], ctx) else { return nil }
        if ctx.legalOwner == id || ctx.initialWarOwner == id { return nil }
        if ctx.vassalClaimPids[id]?.contains(ctx.provinceId) == true { return nil }
        return lord
    }

    public static func resolve(_ ctx: Context) -> Resolution {
        // 1. 优先归还同阵营参战的法理原主 / 战前原主（解放故土零飞地）
        if let legal = isEligibleAlly(ctx.legalOwner, ctx) {
            if legal == ctx.captor { return Resolution(beneficiary: ctx.captor, reason: .direct) }
            return Resolution(beneficiary: legal, reason: .legalRestoration)
        }
        if let preWar = isEligibleAlly(ctx.initialWarOwner, ctx) {
            if preWar == ctx.captor { return Resolution(beneficiary: ctx.captor, reason: .direct) }
            return Resolution(beneficiary: preWar, reason: .legalRestoration)
        }

        // 2. 附庸 / 傀儡国在自身核心与宣称区外作战 -> 占领权移交参战宗主国
        var candidate = ctx.captor
        var reason: Reason = .direct
        if let lord = isVassalOutsideOwnCore(ctx.captor, ctx) {
            candidate = lord
            reason = .overlordFromVassal
        }

        // 收集所有与目标州陆路接壤的同侧友军（若某接壤友军本身是区外附庸，则映射为其宗主）
        var adjAllyWeights = [String: Int]()
        for (nid, cnt) in ctx.adjacentCounts where cnt > 0 && nid != ctx.oldController {
            guard isEligibleAlly(nid, ctx) != nil else { continue }
            let eff = isVassalOutsideOwnCore(nid, ctx) ?? nid
            adjAllyWeights[eff, default: 0] += cnt
        }

        let candidateAdjacent = (adjAllyWeights[candidate] ?? 0) > 0
        let otherAdjAllies = adjAllyWeights.keys.filter { $0 != candidate }

        func pickBestAlly(_ pool: [String]) -> String? {
            pool.sorted { a, b in
                let pa = ctx.primaryWarLeaders.contains(a) ? 1 : 0
                let pb = ctx.primaryWarLeaders.contains(b) ? 1 : 0
                if pa != pb { return pa > pb }
                let la = (ctx.overlordOf[ctx.captor] == a) ? 1 : 0
                let lb = (ctx.overlordOf[ctx.captor] == b) ? 1 : 0
                if la != lb { return la > lb }
                let ca = ctx.siegeContributions[a] ?? 0
                let cb = ctx.siegeContributions[b] ?? 0
                if abs(ca - cb) > 1e-6 { return ca > cb }
                let na = adjAllyWeights[a] ?? 0
                let nb = adjAllyWeights[b] ?? 0
                if na != nb { return na > nb }
                return Collate.less(a, b)
            }.first
        }

        // 3. 防飞地接壤规则：攻城方不接壤且非独立跨海登陆 -> 移交紧邻的受助友军
        if !candidateAdjacent && !ctx.isIndependentSeaLanding && !otherAdjAllies.isEmpty {
            if let best = pickBestAlly(otherAdjAllies) {
                let r: Reason = ctx.primaryWarLeaders.contains(best) ? .assistedWarLeader : .adjacentAlly
                return Resolution(beneficiary: best, reason: r)
            }
        }

        // 4. 远征助战规则：次要盟友远离自身法理本土，且同侧主战国直接接壤 -> 归属受助主战国
        if !ctx.primaryWarLeaders.contains(candidate)
            && !ctx.adjacentCoreHolders.contains(candidate)
            && !ctx.isIndependentSeaLanding {
            let adjLeaders = otherAdjAllies.filter {
                ctx.primaryWarLeaders.contains($0) && ctx.overlordOf[$0] != candidate
            }
            if let leader = pickBestAlly(adjLeaders) {
                return Resolution(beneficiary: leader, reason: .assistedWarLeader)
            }
        }

        // 5. 多国共同围城按累计围城伤害决胜（杜绝小队尾刀窃城）
        if ctx.siegeContributions.count >= 2 {
            var effContrib = [String: Double]()
            for (nid, dmg) in ctx.siegeContributions where dmg > 0 && isEligibleAlly(nid, ctx) != nil {
                let eff = isVassalOutsideOwnCore(nid, ctx) ?? nid
                effContrib[eff, default: 0] += dmg
            }
            let candContrib = effContrib[candidate] ?? 0
            let peerPool = effContrib.keys.filter { nid in
                guard nid != candidate else { return false }
                if candidateAdjacent { return (adjAllyWeights[nid] ?? 0) > 0 }
                return true
            }
            if let topPeer = peerPool.sorted(by: { a, b in
                let da = effContrib[a] ?? 0, db = effContrib[b] ?? 0
                return abs(da - db) > 1e-6 ? da > db : Collate.less(a, b)
            }).first, (effContrib[topPeer] ?? 0) > candContrib * 1.15 {
                // 不抢走独立接壤主战国的占领权（除非对方同样是主战国）
                if !ctx.primaryWarLeaders.contains(candidate) || ctx.primaryWarLeaders.contains(topPeer) {
                    return Resolution(beneficiary: topPeer, reason: .highestSiegeContribution)
                }
            }
        }

        return Resolution(beneficiary: candidate, reason: reason)
    }

    static func resolveForRun(
        _ r: JS,
        province p: JS,
        provinceId pid: String,
        oldController old: String,
        captorNation: String,
        captorArmyId: String?,
        siege: JS,
        provinces: [JS],
        provIndex: [String: Int],
        soa: WorldSoA
    ) -> Resolution {
        var aliveNations = Set<String>()
        aliveNations.reserveCapacity(r.world.nations.length)
        for pr in provinces {
            let c = pr.fieldString("controller")
            if !c.isEmpty { aliveNations.insert(c) }
        }

        var overlordOf = [String: String]()
        if !r.vassals.isNull, !r.vassals.records.isNull {
            for rec in r.vassals.records.asArray where rec.endedTick.isNull {
                let v = rec.vassalId.optionalString ?? ""
                let l = rec.overlordId.optionalString ?? ""
                if !v.isEmpty && !l.isEmpty { overlordOf[v] = l }
            }
        }

        var coBelligerents: Set<String> = [captorNation]
        var primaryLeaders = Set<String>()
        var initialWarOwner: String? = nil

        if !r.nativeWars.isNull, !r.nativeWars.campaigns.isNull {
            let s = r.nativeWars
            let pNum = Wars.provinceNumber(s, pid)
            for c in s.campaigns.asArray where c.endedTick.isNull && Wars.coversPair(c, s, captorNation, old) {
                let members = c.coalition.isNull ? c.participants.asArray : c.coalition.members.asArray
                var captorSide: Int? = nil
                var sideByNation = [String: (side: Int, primary: Bool)]()
                for m in members {
                    let st = m.stateId.asInt
                    let nid = Wars.nationOf(s, st)
                    guard !nid.isEmpty else { continue }
                    let side = m.side.asInt
                    let primary = !m.has("isPrimary") || m.isPrimary.asBool
                    sideByNation[nid] = (side, primary)
                    if nid == captorNation { captorSide = side }
                }
                if let cs = captorSide {
                    for (nid, info) in sideByNation where info.side == cs && !soa.isAtWar(captorNation, nid) {
                        coBelligerents.insert(nid)
                        if info.primary { primaryLeaders.insert(nid) }
                    }
                }
                if initialWarOwner == nil && pNum > 0 {
                    for pair in c.initialOwners.asArray where pair[0].asInt == pNum {
                        let initNid = Wars.nationOf(s, pair[1].asInt)
                        if !initNid.isEmpty && initNid != old { initialWarOwner = initNid }
                        break
                    }
                }
            }
        }

        // 补充同盟 / 宗藩 / 共同对 old 交战且互有军通的友军
        for nid in aliveNations where nid != old && !coBelligerents.contains(nid) {
            guard soa.isAtWar(nid, old) && !soa.isAtWar(captorNation, nid) else { continue }
            let kin = overlordOf[captorNation] == nid
                || overlordOf[nid] == captorNation
                || (overlordOf[captorNation] != nil && overlordOf[captorNation] == overlordOf[nid])
            if kin || Alliances.areAllies(r, captorNation, nid) || RunWindow.access(r, captorNation, nid) {
                coBelligerents.insert(nid)
            }
        }

        var vassalClaims = [String: Set<String>]()
        if !r.regimes.isNull, !r.regimes.vassalClaims.isNull {
            for (vid, arr) in r.regimes.vassalClaims.objectEntries {
                let set = Set(arr.asArray.compactMap(\.optionalString))
                if !set.isEmpty { vassalClaims[vid] = set }
            }
        }

        var adjacentCounts = [String: Int]()
        var adjacentCoreHolders = Set<String>()
        for nb in p.neighbors.asArray {
            let nPid = nb.asString
            guard let ni = provIndex[nPid], ni >= 0, ni < provinces.count else { continue }
            let np = provinces[ni]
            let nc = np.fieldString("controller")
            guard !nc.isEmpty else { continue }
            adjacentCounts[nc, default: 0] += 1
            let nl = np.legalOwner.optionalString ?? nc
            if nl == nc { adjacentCoreHolders.insert(nc) }
        }

        // 判断是否为独立跨海登陆（港口已由攻城方/其宗主控制，或攻城军团刚刚跨海登岸）
        let promotedLord = overlordOf[captorNation]
        var isSeaLanding = false
        if let aid = captorArmyId, !r.regimes.isNull, !r.regimes.landingDays.isNull {
            if (r.regimes.landingDays[aid].optionalNumber ?? 0) > 0 { isSeaLanding = true }
        }
        if !isSeaLanding, !r.portControl.isNull, !r.portControl.ports.isNull {
            let pc = r.portControl.ports[pid]
            if let portOcc = pc.occupierId.optionalString,
               (portOcc == captorNation || (promotedLord != nil && portOcc == promotedLord)) {
                isSeaLanding = true
            }
        }

        var contrib = [String: Double]()
        if !siege.contrib.isNull {
            for (nid, v) in siege.contrib.objectEntries {
                if let d = v.optionalNumber, d.isFinite && d > 0 { contrib[nid] = d }
            }
        }

        let ctx = Context(
            provinceId: pid,
            oldController: old,
            legalOwner: p.legalOwner.optionalString,
            initialWarOwner: initialWarOwner,
            captor: captorNation,
            aliveNations: aliveNations,
            coBelligerents: coBelligerents,
            primaryWarLeaders: primaryLeaders,
            overlordOf: overlordOf,
            vassalClaimPids: vassalClaims,
            adjacentCounts: adjacentCounts,
            adjacentCoreHolders: adjacentCoreHolders,
            isIndependentSeaLanding: isSeaLanding,
            siegeContributions: contrib
        )
        return resolve(ctx)
    }
}
