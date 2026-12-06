import Foundation

/// Calendar diplomacy on the run state (civilization47-diplomatic-state / civilization47-declaration):
/// the monthly schedule draws each living state's update day; on it the state's pools grow and its
/// monthly steps run; the declaration evaluation is the typed DeclarationEngine fed from the run, and a
/// declared war is registered with its coalition, declaration record, cooldowns and chronicle entry.
public enum DiplomacyBridge {
    static let f = Native.fr
    static let polities = ["Kingdom", "Empire", "Federation", "Republic", "Tribal", "Theocracy"]
    static let polityIndex: [String: Int] = Dictionary(uniqueKeysWithValues: polities.enumerated().map { ($0.element, $0.offset) })
    static let cultures = ["chinese", "japanese", "english", "arab", "roman", "french", "german", "greek", "persian", "slavic", "norse", "indian", "korean", "mongol", "turkic", "egyptian", "spanish", "italian", "vietnamese", "tibetan", "hungarian", "polish", "portuguese", "dutch", "aztec", "inca"]
    static let cultureIndex: [String: Int] = Dictionary(uniqueKeysWithValues: cultures.enumerated().map { ($0.element, $0.offset) })
    /// Wars and losses follow-up after a declaration (reconcileWar26 + reconcileLosses), set by the engine.
    public static var reconcileWarPlans: ((JS) -> Void)?

    static func accumulate(_ pools: JS, _ factor: Double) {
        pools.efficiency = JS(f(factor)); let e = pools.efficiency.asNumber
        pools.power = JS(f(f(pools.power.asNumber) + e)); pools.endWar = JS(f(f(pools.endWar.asNumber) + e)); pools.startWar = JS(f(f(pools.startWar.asNumber) + e))
    }
    static func month(_ r: JS) -> Int { r.life.currentDate.year.asInt * 12 + r.life.currentDate.month.asInt - 1 }
    static func daysInMonth(_ r: JS) -> Int { let d = r.life.currentDate; return DiplomacyCalendar.monthLength(d.year.asInt, d.month.asInt) }
    static func drawDay(_ r: JS) -> Int { 1 + Int((Diplomatic.random(r.nativeDiplomacy) * Double(daysInMonth(r))).rounded(.down)) }

    /// relation46: the pair's diplomatic history, created on first use.
    @discardableResult
    static func relation(_ r: JS, _ a: String, _ b: String) -> JS {
        let s = r.nativeDiplomacy
        if let old = s.relations.asArray.first(where: { $0.a.asString == a && $0.b.asString == b || $0.a.asString == b && $0.b.asString == a }) { return old }
        let unknown = s.nations[a].origin.asString == "explicit-copy" && s.nations[b].origin.asString == "explicit-copy"
        let p = JS.object()
        p.a = JS(a < b ? a : b); p.b = JS(a < b ? b : a); p.history = JS(unknown ? "unknown" : "complete"); p.lastWar = unknown ? .null : JS(-200); p.warCount = unknown ? .null : JS(0); p.endedWarIds = .array()
        s.relations.push(p); Vassals.bump(s)
        return p
    }
    /// reconcileNativeDiplomacy46: each ended war counts once for its pairs (v15.0.0: weak-ref O(1) fast-path immune to ARC address reuse!).
    final class WeakRun { weak var ref: JS?; init(_ r: JS) { self.ref = r } }
    private static var reconciledCache: (weakRun: WeakRun, endedCount: Int, doneIds: Set<Int>)?
    public static func reconcile(_ r: JS) {
        let s = r.nativeDiplomacy
        let campaigns = r.nativeWars.campaigns.asArray
        var endedCount = 0
        for w in campaigns where !w.endedTick.isNull { endedCount += 1 }
        let sameRun = (reconciledCache?.weakRun.ref === r)
        if sameRun, let c = reconciledCache, c.endedCount == endedCount { return }
        var done = sameRun ? reconciledCache!.doneIds : Set<Int>()
        for w in campaigns where !w.endedTick.isNull {
            let wid = w.id.asInt
            if done.contains(wid) { continue }
            for (a, b) in Wars.diplomaticEndPairs(r.nativeWars, w) {
                let p = relation(r, a, b)
                if p.endedWarIds.asArray.contains(where: { $0.asInt == wid }) { continue }
                p.endedWarIds.push(w.id.clone())
                if !p.warCount.isNull { p.warCount = JS(p.warCount.asNumber + 1) }
                p.lastWar = JS(f(r.life.gameTime.asNumber)); Vassals.bump(s)
            }
            done.insert(wid)
        }
        reconciledCache = (WeakRun(r), endedCount, done)
    }
    /// v24.0.0/v25.0.0：单日外交调度惰性缓存（仅在确实进入 `evaluateAlliance`/`evaluateDeclaration` 时按需构建 `DiplomacyWorld`，
    /// 史实路线与永久中立国直接零开销跳过；同日多国唤醒时复用静态快照，任一同盟/宣战/关系变更即自动失效重算，100% 保持逐字节黄金等价！）。
    static var scheduleCacheActive = false
    static var scheduleWorldCache: (weakRun: WeakRun, world: DiplomacyWorld)?
    static func cachedWorld(_ r: JS) -> DiplomacyWorld {
        if let c = scheduleWorldCache, c.weakRun.ref === r {
            var w = c.world
            let s = r.nativeDiplomacy
            let safeRngRaw = s.rng.asNumber
            w.rng = (safeRngRaw.isFinite && safeRngRaw >= Double(Int64.min) && safeRngRaw <= Double(Int64.max)) ? UInt32(truncatingIfNeeded: Int64(safeRngRaw)) : 0
            w.draws = s.draws.asInt
            return w
        }
        let built = world(r)
        if scheduleCacheActive {
            scheduleWorldCache = (WeakRun(r), built)
        }
        return built
    }
    static func updateCachedWorld(_ r: JS, _ w: DiplomacyWorld, mutated: Bool) {
        if mutated {
            scheduleWorldCache = nil
        } else if scheduleCacheActive, scheduleWorldCache?.weakRun.ref === r {
            scheduleWorldCache = (WeakRun(r), w)
        }
    }
    /// advanceDiplomaticSchedule46.
    public static func schedule(_ r: JS, update: (String) -> Void) {
        reconcile(r)
        let s = r.nativeDiplomacy
        if r.world.day.asInt == s.lastDay.asInt { return }
        let m = month(r)
        let soa = WorldSoA.shared(for: r)
        let nCount = soa.nationCount
        let pCtrl = soa.provController
        var liveMask = ContiguousArray<UInt8>(repeating: 0, count: nCount)
        for c in pCtrl {
            let ci = Int(c)
            if ci >= 0 && ci < nCount { liveMask[ci] = 1 }
        }
        let nationsArr = r.world.nations.asArray
        let sNations = s.nations
        if m != s.month.asInt {
            s.month = JS.int(m)
            for (idx, n) in nationsArr.enumerated() where idx < nCount && liveMask[idx] != 0 {
                sNations[n.fieldString("id")].updateDay = JS.int(drawDay(r))
            }
        }
        s.lastDay = r.world.day.clone(); Vassals.bump(s)
        scheduleCacheActive = true
        scheduleWorldCache = nil
        defer { scheduleCacheActive = false; scheduleWorldCache = nil }
        let curDay = r.life.currentDate.day.asInt
        for (idx, n) in nationsArr.enumerated() {
            if idx >= nCount || liveMask[idx] == 0 { continue }
            let id = n.fieldString("id"), d = sNations[id]
            if d.updateDay.asInt > curDay || d.updatedMonth.asInt == m { continue }
            accumulate(d.pools, 20); d.updatedMonth = JS.int(m)
            if var cached = scheduleWorldCache, cached.weakRun.ref === r, cached.world.nations.indices.contains(idx) {
                // 仅更新唤醒国刚增长的 pools（其余国家与关系完全未变）
                cached.world.nations[idx].pools = DiplomacyWorld.Pools(
                    power: d.pools.power.asNumber,
                    startWar: d.pools.startWar.asNumber,
                    endWar: d.pools.endWar.asNumber,
                    efficiency: d.pools.efficiency.asNumber
                )
                scheduleWorldCache = cached
            }
            update(id)
        }
    }

    // MARK: Declarations
    /// diplomacySnapshot: the typed world the declaration engine reads.
    public static func world(_ r: JS) -> DiplomacyWorld {
        let w = r.world, s = r.nativeDiplomacy
        let soa = WorldSoA.shared(for: r)
        let nationsArr = w.nations.asArray
        let nCount = nationsArr.count
        let pCount = soa.provinceCount
        let index = soa.nationIndex
        let provinceIndex = soa.provIndex
        let pCtrl = soa.provController
        // v36.0.0 Stage B2：复用持久化 WorldSoA 国家/州索引与整型归属分桶，零省字符串字典重建！
        var ownedIdxByNation = [[Int]](repeating: [], count: nCount)
        for i in 0..<pCount {
            let ci = Int(pCtrl[i])
            if ci >= 0 && ci < nCount {
                ownedIdxByNation[ci].append(i)
            }
        }
        let alliances = r.alliances.records.asArray
        // v25.0.0/v36.0.0：整型同盟与附庸宗主数组，消除字符串字典查表！
        var allianceIdxByNation = ContiguousArray<Int>(repeating: -1, count: nCount)
        for (ai, rec) in alliances.enumerated() where rec.endedTick.isNull {
            for mem in rec.members.asArray {
                if let mi = index[mem.asString], mi >= 0 && mi < nCount && allianceIdxByNation[mi] < 0 {
                    allianceIdxByNation[mi] = ai
                }
            }
        }
        var overlordIdxByNation = ContiguousArray<Int>(repeating: -1, count: nCount)
        let vassalsArr = r.vassals.records.asArray
        for rec in vassalsArr where rec.endedTick.isNull {
            if let vi = index[rec.fieldString("vassalId")], vi >= 0 && vi < nCount && overlordIdxByNation[vi] < 0,
               let oi = index[rec.fieldString("overlordId")] {
                overlordIdxByNation[vi] = oi
            }
        }
        let start = r.life.startDate
        let cargo = r.transports.cargo.isNull ? [] : r.transports.cargo.asArray.map(\.army)
        // v36.0.0：按国家整型下标单次聚合陆军兵力、舰队船数与战力，零字符串字典堆分配。
        var troopsByIdx = [[Int]](repeating: [], count: nCount)
        var armyPowerByIdx = ContiguousArray<Double>(repeating: 0, count: nCount)
        for a in w.armies.asArray where a.fieldString("status") != "destroyed" {
            guard let ni = index[a.fieldString("nationId")], ni >= 0 && ni < nCount else { continue }
            let tr = a.fieldNumber("troops")
            troopsByIdx[ni].append(a.troops.asInt)
            armyPowerByIdx[ni] = f(armyPowerByIdx[ni] + f(f(max(0, tr)) / f(2000)))
        }
        for a in cargo where a.fieldString("status") != "destroyed" {
            guard let ni = index[a.fieldString("nationId")], ni >= 0 && ni < nCount else { continue }
            let tr = a.fieldNumber("troops")
            troopsByIdx[ni].append(a.troops.asInt)
            armyPowerByIdx[ni] = f(armyPowerByIdx[ni] + f(f(max(0, tr)) / f(2000)))
        }
        var shipsByIdx = [[Int]](repeating: [], count: nCount)
        var navyPowerByIdx = ContiguousArray<Double>(repeating: 0, count: nCount)
        if !r.navy.fleets.isNull {
            for fl in r.navy.fleets.asArray where fl.fieldString("status") != "lost" {
                guard let ni = index[fl.fieldString("nationId")], ni >= 0 && ni < nCount else { continue }
                let sh = fl.fieldNumber("ships")
                shipsByIdx[ni].append(fl.ships.asInt)
                navyPowerByIdx[ni] = f(navyPowerByIdx[ni] + f(f(max(0, min(5, sh))) / f(5)))
            }
        }
        let peopleNations = r.people.nations
        let peoplePersons = r.people.persons
        let dipNations = r.diplomacy.nations
        let civNations = r.civilization.nations
        let upperNations = r.upperCombat.nations
        let sNations = s.nations
        var seenMark = ContiguousArray<Int32>(repeating: -1, count: pCount)
        var nations = [DiplomacyWorld.Nation]()
        nations.reserveCapacity(nCount)
        for ni in 0..<nCount {
            let n = nationsArr[ni]
            let id = n.fieldString("id"), d = sNations[id], leaderId = peopleNations[id].leaderId
            let p = leaderId.isNull ? nil : peoplePersons[leaderId.asInt.description]
            let alliance = allianceIdxByNation[ni]
            let lord = overlordIdxByNation[ni]
            // 实际掌权者 (本作规则): diplomacy is conducted by whoever governs.
            let governing = Regimes.governor(r, id)
            let leader = governing.map { g in
                DiplomacyWorld.Leader(alive: true, traits: (g.traits.isNull ? [] : g.traits.asArray).map { t in DiplomacyWorld.Trait(name: t.asString, bonus: Nobility.trait(t.asString)?.relationshipBonus.optionalNumber ?? 0) }, diplomatic: People.skills(g).diplomatic)
            } ?? p.map { p in
                DiplomacyWorld.Leader(alive: p.alive.optionalBool == true, traits: p.traits.asArray.map { t in DiplomacyWorld.Trait(name: t.asString, bonus: Nobility.trait(t.asString)?.relationshipBonus.optionalNumber ?? 0) }, diplomatic: People.skills(p).diplomatic)
            }
            let ownedList = ownedIdxByNation[ni]
            var orderedIndices = [Int]()
            orderedIndices.reserveCapacity(ownedList.count)
            let mark = Int32(ni)
            let ni32 = Int32(ni)
            let order = upperNations[id].provinceOrder
            if !order.isNull {
                for pidJS in order.asArray {
                    if let pi = provinceIndex[pidJS.asString], pi >= 0 && pi < pCount && pCtrl[pi] == ni32 && seenMark[pi] != mark {
                        seenMark[pi] = mark
                        orderedIndices.append(pi)
                    }
                }
            }
            for pi in ownedList where seenMark[pi] != mark {
                orderedIndices.append(pi)
            }
            let armyP = armyPowerByIdx[ni], navyP = navyPowerByIdx[ni], land = Double(ownedList.count)
            let str = f(f(f(f(navyP + navyP) + f(armyP + armyP)) + f(f(land) * f(5))) + f(1))
            let pools = d.pools
            nations.append(DiplomacyWorld.Nation(id: peopleNations[id].id.asInt, provinces: orderedIndices, overlord: lord, auto: dipNations[id].optionalBool == true,
                                                 expansionism: d.expansionism.asNumber, culture: (cultureIndex[civNations[id].cultureId.asString] ?? -1) + 1,
                                                 polity: polityIndex[upperNations[id].polity.asString] ?? -1, alliance: alliance, leader: leader,
                                                 activeTime: d.activeTime.optionalNumber, passiveTime: d.passiveTime.optionalNumber,
                                                 pools: DiplomacyWorld.Pools(power: pools.power.asNumber, startWar: pools.startWar.asNumber, endWar: pools.endWar.asNumber, efficiency: pools.efficiency.asNumber),
                                                 strength: str,
                                                 troops: troopsByIdx[ni],
                                                 ships: shipsByIdx[ni]))
        }
        let safeRngRaw = s.rng.asNumber
        let safeRng: UInt32 = (safeRngRaw.isFinite && safeRngRaw >= Double(Int64.min) && safeRngRaw <= Double(Int64.max)) ? UInt32(truncatingIfNeeded: Int64(safeRngRaw)) : 0
        let (sovProvRefs, upperProvRefs) = soa.ensureDiplomacyProvRefs(r)
        var cultures = [Int]()
        cultures.reserveCapacity(pCount)
        var connected = [Bool]()
        connected.reserveCapacity(pCount)
        for i in 0..<pCount {
            cultures.append((cultureIndex[sovProvRefs[i].fieldString("mapCultureId")] ?? -1) + 1)
            connected.append(upperProvRefs[i].connected.optionalBool == true)
        }
        return DiplomacyWorld(gameTime: r.life.gameTime.asNumber, originTime: s.originTime.asNumber, secondsPerDay: r.life.secondsPerDay.asNumber,
                              start: DiplomacyWorld.Start(year: start.year.asInt, month: start.month.asInt, day: start.day.asInt), day: w.day.asInt, worldAuto: r.diplomacy.worldAuto.isTruthy,
                              rng: safeRng, draws: s.draws.asInt, nations: nations,
                              cultures: cultures,
                              connected: connected,
                              relations: s.relations.asArray.compactMap { rel -> DiplomacyWorld.Relation? in
                                  guard let ia = index[rel.fieldString("a")], let ib = index[rel.fieldString("b")] else { return nil }
                                  return DiplomacyWorld.Relation(a: ia, b: ib, lastWar: rel.lastWar.optionalNumber, warCount: rel.warCount.safeOptionalInt)
                              },
                              statecraft: w.statecraft.relations.asArray.compactMap { rel -> DiplomacyWorld.Statecraft? in
                                  guard let ia = index[rel.fieldString("a")], let ib = index[rel.fieldString("b")] else { return nil }
                                  return DiplomacyWorld.Statecraft(a: ia, b: ib, war: rel.fieldString("status") == "war", truceUntilDay: rel.truceUntilDay.safeOptionalInt ?? 0)
                              },
                              alliances: alliances.map { DiplomacyWorld.Alliance(ended: !$0.endedTick.isNull, members: $0.members.asArray.compactMap { index[$0.asString] }) },
                              vassals: vassalsArr.filter { $0.endedTick.isNull }.compactMap { v -> [Int]? in
                                  guard let io = index[v.fieldString("overlordId")], let iv = index[v.fieldString("vassalId")] else { return nil }
                                  return [io, iv]
                              })
    }
    /// Pairs the typed evaluation touched for the first time become relation rows, in that order.
    static func mirrorRelations(_ r: JS, _ w: DiplomacyWorld, from known: Int) {
        for p in w.relations.dropFirst(known) { relation(r, r.world.nations[p.a].id.asString, r.world.nations[p.b].id.asString) }
    }
    /// evaluateDeclaration47 for one state on its update day.
    @discardableResult
    public static func evaluateDeclaration(_ r: JS, _ nationId: String, engine: DeclarationEngine) -> JS? {
        // v11.0.0 历史剧本「史实路线」严禁 AI 随机乱宣战（一切重大开战严格由真实历史事件链驱动）
        if UnitKinds.enabled && HistoricalEvents.isHistoricalRoute(r) { return nil }
        // v17.1.0 永久中立国（瑞士等）绝不主动挑起对外战争
        if UnitKinds.enabled && HistoricalEvents.isPermanentNeutral(r, nationId: nationId) { return nil }
        guard let i = r.world.nations.asArray.firstIndex(where: { $0.id.asString == nationId }) else { return nil }
        var w = cachedWorld(r)
        let known = w.relations.count
        let declared = engine.evaluate(&w, nation: i)
        mirrorRelations(r, w, from: known)
        let s = r.nativeDiplomacy
        s.rng = JS(Double(w.rng)); s.draws = JS(w.draws)
        s.nations[nationId].pools.startWar = JS(w.nations[i].pools.startWar)
        if declared == nil {
            updateCachedWorld(r, w, mutated: false)
            return nil
        }
        updateCachedWorld(r, w, mutated: true)
        guard let declared else { return nil }
        // v17.1.0 / v17.5.0 / v18.0.0 真实地缘政治守护：
        // 1) AI 绝不侵犯永久中立国、受冷战 MAD 核威慑制约；
        // 2) 二战欧洲剧本中，周边中小国（匈/罗/保/斯/波罗的海三国/低地三国/北欧/瑞士/伊比利亚等）严禁在沙盒或动态模式下无故趁火打劫围殴波兰或德国！
        if UnitKinds.enabled, declared.defender >= 0 && declared.defender < r.world.nations.length {
            let defId = r.world.nations[declared.defender].id.asString
            if HistoricalEvents.isPermanentNeutral(r, nationId: defId) { return nil }
            if NuclearWarfare.hasMutualNuclearDeterrence(r, a: nationId, b: defId) { return nil }
            if !r.regimes.isNull, let scId = r.regimes.historicalScenarioId.optionalString,
               (scId == "ww2_europe_1939" || scId == "ww2_eve_1936") {
                let year = HistoricalEra.displayYear(r)
                let atkSpec = r.regimes.specByNation.isNull ? "" : (r.regimes.specByNation[nationId].optionalString ?? "")
                let defSpec = r.regimes.specByNation.isNull ? "" : (r.regimes.specByNation[defId].optionalString ?? "")
                let restrainedMinors: Set<String> = [
                    "hungary", "romania", "bulgaria", "slovakia", "lithuania", "latvia", "estonia",
                    "netherlands", "belgium", "luxembourg", "denmark", "norway", "sweden",
                    "switzerland", "spain", "portugal", "ireland", "turkey", "yugoslavia", "greece",
                ]
                if year <= 1941 && restrainedMinors.contains(atkSpec) {
                    return nil
                }
                if year <= 1940 && defSpec == "poland" && atkSpec != "germany" {
                    return nil
                }
            }
        }
        return start(r, declared)
    }
    static func start(_ r: JS, _ d: DeclaredWar) -> JS {
        // The typed declaration names nations by index; goals and records use state numbers.
        let a = r.world.nations[d.attacker].id.asString, b = r.world.nations[d.defender].id.asString
        let attackerId = Wars.stateNumber(r, a), defenderId = Wars.stateNumber(r, b)
        let members = Vassals.buildParticipants(r, attacker: a, defender: b)
        // App 深度外交：共同防御条约伙伴自动出兵协防，且废除交战双方的旧和平条约。
        if UnitKinds.enabled, !r.regimes.isNull, r.regimes.enabled.isTruthy {
            DiplomacyDeep.breakTreatiesOnWar(r, a, b)
            var existingStates = Set(members.asArray.map(\.stateId.asInt))
            let aAlliance = Vassals.allianceOf(r, a)
            var defenseHelpers = [String]()
            for partner in DiplomacyDeep.defensePartners(r, of: b) where partner != a && partner != b && !HistoricalEvents.isPermanentNeutral(r, nationId: partner) {
                let psid = Wars.stateNumber(r, partner)
                guard !existingStates.contains(psid), Vassals.overlord(r, partner) != a,
                      !(aAlliance?.members.asArray.contains { $0.asString == partner } ?? false),
                      !Regimes.atWar(r, partner, b) else { continue }
                let row = JS.object(); row.stateId = JS(psid); row.side = JS(1); row.role = JS(2)
                members.push(row)
                existingStates.insert(psid)
                defenseHelpers.append(Vassals.name(r, partner))
            }
            if !defenseHelpers.isEmpty {
                _ = People.recordHistory(r, kind: "diplomacy",
                                         text: "\(defenseHelpers.joined(separator: "、"))依共同防御条约驰援\(Vassals.name(r, b))",
                                         reason: "\(Vassals.name(r, a))发兵进犯，共同防御缔约国履行协防义务加入防御阵营。",
                                         nations: [a, b], province: nil)
            }
        }
        Vassals.openCoalitionRelations(r, members)
        let goals = JS.array(d.goals.map { g in
            let o = JS.object(); o.id = JS(g.id); o.type = JS(g.type); o.addedBy = JS(attackerId); o.target = JS(defenderId); o.beneficiary = JS(attackerId)
            let scope = JS.object(); scope.provinceIds = .array(g.scope.map { JS($0) }); scope.requiredCount = JS(g.requiredCount); o.scope = scope
            return o
        })
        let war = Wars.register(r, attacker: a, defender: b, goals: goals, members: members)
        let decl = JS.object()
        decl.warId = war.id.clone(); decl.attackerId = JS(attackerId); decl.defenderId = JS(defenderId); decl.casusBelliId = JS(d.casusBelli)
        decl.goals = .array(goals.asArray.enumerated().map { i, g in
            let o = JS.object(); o.id = g.id.clone(); o.type = g.type.clone(); o.addedBy = g.addedBy.clone(); o.target = g.target.clone(); o.beneficiary = g.beneficiary.clone()
            o.primary = JS(i == 0); o.scopeType = JS([3, 4, 11].contains(g.type.asInt) ? 3 : 0); o.scope = g.scope.clone(); o.districtId = JS(0); o.secondaryStateId = JS(0)
            return o
        })
        let s = r.nativeDiplomacy
        s.declarations.push(decl); s.nations[a].activeTime = JS(f(r.life.gameTime.asNumber)); s.nations[b].passiveTime = JS(f(r.life.gameTime.asNumber)); Vassals.bump(s)
        reconcileWarPlans?(r)
        let an = Vassals.name(r, a), bn = Vassals.name(r, b)
        let isModernEra = UnitKinds.enabled && HistoricalEra.current(r).isModernEra
        let cbText = DeclarationText.casusBelli(d.casusBelli)
        let reason = "\(cbText)。\(PeaceBridge.warDetails(r, war))"
        let side0 = members.asArray.filter { $0.side.asInt == 0 }.count, side1 = members.asArray.filter { $0.side.asInt == 1 }.count
        let goal = decl.goals.asArray.first { $0.primary.asBool } ?? decl.goals.asArray.first
        let goalStr = goal.map { PeaceBridge.goalText($0.type.asInt, $0.scope.provinceIds.length) } ?? "未知"
        var text = isModernEra
            ? "【战报公报】\(an)正式向\(bn)递交宣战照会（理由：\(cbText)），战略目标：\(goalStr)"
            : "\(an)以\(cbText)为由对\(bn)宣战，目标：\(goalStr)"
        if side0 > 1 || side1 > 1 { text += "（\(an)方\(side0)国 vs \(bn)方\(side1)国）" }
        let w = r.world, eventId = w.nextEventId.asNumber
        let e = JS.object(); e.id = JS(eventId); e.day = w.day.clone(); e.kind = JS("diplomacy"); e.text = JS(text); e.reason = JS(reason)
        w.nextEventId = JS(eventId + 1); w.events.push(e)
        if w.events.length > 160 { w.events.asArray = Array(w.events.asArray.suffix(160)) }
        for (id, action) in [(a, "宣战"), (b, "应战")] {
            if let policy = w.statecraft.nations.asArray.first(where: { $0.nationId.asString == id }) {
                let decision = JS.object(); decision.day = w.day.clone(); decision.action = JS(action); decision.reason = JS(reason); policy.lastDecision = decision
            }
        }
        People.recordHistory(r, kind: "diplomacy", text: text, reason: reason, nations: members.asArray.map { Wars.nationOf(r.nativeWars, $0.stateId.asInt) }, province: nil, source: eventId)
        return war
    }
}

public typealias DeclarationText = WarText

extension PeaceBridge {
    /// warHistoryDetails47 for an ongoing war.
    static func warDetails(_ r: JS, _ c: JS) -> String {
        let full = historyDetails(r, c)
        // historyDetails ends with the settlement summary; the ongoing form stops after the targets.
        guard let range = full.range(of: "。目标：") else { return full }
        let afterTargets = full[range.upperBound...]
        let groupsStart = full.range(of: "日。")?.upperBound ?? full.startIndex
        let groups = full[groupsStart..<range.lowerBound]
        let targets = afterTargets.components(separatedBy: "。累计军力损失").first ?? String(afterTargets)
        return "\(groups)。目标：\(targets)。部队须实际行军、交锋或登陆。"
    }
}
