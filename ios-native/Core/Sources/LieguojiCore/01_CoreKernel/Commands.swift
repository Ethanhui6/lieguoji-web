import Foundation

/// The player's commands on the Swift run (culture47-orders applyMilitary47 for armies,
/// civilization47-political-owner applyPoliticalCommand47 for war and peace). Each returns the
/// web's reason text; nothing changes when a command is refused.
extension NativeEngine {
    /// Uses the existing fleet resolver: combat, access and sea routes stay authoritative.
    public func fleetOrder(fleetId: String, provinceIndex: Int?) -> (ok: Bool, reason: String) {
        let action: Naval.Command
        var portId: String? = nil, provinceId: String? = nil
        if let index = provinceIndex {
            guard run.world.provinces.asArray.indices.contains(index),
                  let port = Naval.sea?.ports.first(where: { $0.provinceId == run.world.provinces[index].id.asString }) else {
                return (false, "目标省份没有可用海港。")
            }
            portId = port.id; provinceId = port.provinceId
            action = .sail(port: port.id)
        } else { action = .halt }
        switch Naval.resolve(run, fleetId, action) {
        case .failure(let error): return (false, error.reason)
        case .success(let resolved):
            guard Naval.issue(run, fleetId, action, player: true) else { return (false, "舰队军令未生效。") }
            let row = run.navalAutonomy.fleets[fleetId], order = run.portControl.fleets[fleetId]
            let nation = resolved.fleet.nationId.asString
            if let pid = provinceId, let portId {
                let occ = run.portControl.ports[pid].occupierId.optionalString ?? ""
                let attacking = !occ.isEmpty && occ != nation && RunWindow.atWar(run, nation, occ)
                if !row.isNull {
                    row.assignedPortId = JS(portId)
                    row.decision = JS(attacking ? "attacking" : "manual")
                    row.reason = JS(attacking ? "玩家军令：跨海夺取敌方海港并实施海上封锁。" : "玩家军令：按真实海路驶往目标港口驻泊。")
                }
                if !order.isNull {
                    order.targetId = attacking ? JS(pid) : .null
                    order.active = JS(attacking)
                }
                return (true, attacking ? "舰队已起航，跨海夺取并封锁\(resolved.name)。" : "舰队已按真实海路前往\(resolved.name)。")
            } else {
                if !row.isNull { row.assignedPortId = .null; row.decision = JS("manual"); row.reason = JS("玩家军令：在当前海域下锚待命。") }
                if !order.isNull { order.targetId = .null; order.active = JS(false) }
                return (true, "舰队已在实际位置停止航行。")
            }
        }
    }

    /// A march to a province or a halt (provinceIndex < 0), as a player order: the army comes
    /// under manual control.
    /// `retreat`: the original 防御模式 — move as a retreat (does not seek battle on the way).
    public func order(armyId: String, provinceIndex: Int, retreat: Bool = false) -> (ok: Bool, reason: String) {
        let r = run
        let action: ArmyOrders.Action = provinceIndex < 0 ? .halt : .move(province: provinceIndex, retreat: retreat)
        if provinceIndex >= r.world.provinces.length { return (false, "目标不在当前地图的实际海陆网格中。") }
        if provinceIndex < 0 && r.regimes.passages[armyId].loaded.isTruthy { return holdArmy(armyId) }
        switch ArmyOrders.resolve(r, armyId, action, player: true) {
        case .failure(let e): return (false, e.reason)
        case .success(let value):
            let reason = provinceIndex < 0 ? "在当前位置停止行军，保留这支军队和随身物资。" : "从当前位置前往\(value.name)；途中遇敌、失去通行权或断粮会改变进程。"
            ArmyOrders.issue(r, armyId, action, player: true)
            clearArmyWaypoints(armyId)
            let row = r.armyAutonomy.armies[armyId]
            if !row.isNull {
                row.decision = JS("manual"); row.garrisonId = .null; row.campaignId = .null
                row.targetId = UnitKinds.enabled && r.regimes.enabled.isTruthy && r.world.provinces.asArray.indices.contains(provinceIndex)
                    ? r.world.provinces[provinceIndex].id.clone() : .null
                row.issuedTick = r.clock.tick.clone(); row.nextTick = r.clock.tick.clone(); row.reason = JS("玩家军令生效，自主决策保留手动控制。")
                Vassals.bump(r.armyAutonomy)
            }
            return (true, reason)
        }
    }

    /// declareWar47 (territorial conquest) or settleWar47 type 11 (white peace) between two states.
    public func politics(declare: Bool, _ a: Int, _ b: Int) -> (ok: Bool, reason: String) {
        let r = run, nations = r.world.nations.asArray
        guard nations.indices.contains(a), nations.indices.contains(b), a != b else { return (false, "外交命令无效。") }
        let ida = nations[a].id.asString, idb = nations[b].id.asString
        if declare {
            if Regimes.unconquerable(r, ida) || Regimes.unconquerable(r, idb) { return (false, "无主之地不可征服。") }
            // v17.4.0 玩家强攻永久中立国时自动解除中立锁，令其正常应战与动员（#099）
            if HistoricalEvents.isPermanentNeutral(r, nationId: ida) { HistoricalEvents.setPermanentNeutral(r, nationId: ida, neutral: false) }
            if HistoricalEvents.isPermanentNeutral(r, nationId: idb) { HistoricalEvents.setPermanentNeutral(r, nationId: idb, neutral: false) }
            guard let engine = Session.engine else { return (false, "外交数据尚未载入。") }
            if let refused = DiplomacyBridge.declareWar(r, ida, idb, engine: engine) { return (false, refused) }
            if !r.reigns47.isNull {
                if r.forcedWars47.isNull { r.forcedWars47 = .array() }
                r.forcedWars47.push(r.nativeWars.campaigns.asArray.last!.id.clone())
            }
            War26.reconcileForces(r, [])
            Government.reconcileContinuity(r); DiplomacyBridge.reconcile(r)
            return (true, r.chronicle.entries.asArray.last?.text.optionalString ?? "")
        }
        let s = r.nativeWars
        guard let c = s.campaigns.asArray.first(where: { $0.endedTick.isNull && Wars.coversPair($0, s, ida, idb) }) else { return (false, "两国当前没有可结束的战争。") }
        HistoricalEvents.unlockHistoricalWar(r, a: ida, b: idb)
        _ = PeaceBridge.settle(r, c, reason: 11)
        Government.reconcileContinuity(r); DiplomacyBridge.reconcile(r)
        return (true, r.chronicle.entries.asArray.last?.text.optionalString ?? "")
    }

    /// Province sheet (engine.ts province()).
    public func province(_ index: Int) -> Data? {
        let r = run, w = r.world
        guard w.provinces.asArray.indices.contains(index) else { return nil }
        let p = w.provinces[index], id = p.id.asString
        let stock = w.statecraft.provinces.asArray.first { $0.provinceId.asString == id }
        func nation(_ s: String?) -> Int { s.flatMap { s in w.nations.asArray.firstIndex { $0.id.asString == s } } ?? -1 }
        let o = JS.object()
        o.population = JS(stock?.population.optionalNumber ?? 0); o.grain = JS(stock?.grain.optionalNumber ?? 0)
        o.capacity = JS(r.finance.provinces[id].maxPopulation.optionalNumber ?? 0); o.supply = p.supply.isNull ? JS(0) : p.supply
        o.controller = JS(nation(p.controller.optionalString)); o.owner = JS(nation(p.legalOwner.optionalString ?? p.controller.optionalString))
        // What the engine already weighs for this land: core (near the state's heart: +15% defence),
        // the fortification level, mountain ground and its biomes (combat), local income (governor).
        let d = r.upperCombat.provinces[id], holder = r.upperCombat.nations[p.controller.optionalString ?? ""]
        let distance = d.distance.optionalNumber ?? 2147483647
        o.core = JS(!holder.isNull && distance != 2147483647 && distance <= (holder.coreThreshold.optionalNumber ?? 0))
        o.defense = JS(d.isNull ? 1 : min(10, max(1, d.storedDefense.optionalNumber ?? 1)))
        let land = r.terrainContext.provinces[id]
        o.mountain = JS(land.mountain.isTruthy)
        o.biomes = land.isNull || land.biomes.isNull ? .array() : land.biomes
        o.income = JS(Offices.localIncome(r, id))
        // 总督, 封地世家 and 民心 (the chance this province rises at a rebellion check).
        if let owner = p.controller.optionalString {
            if let g = Offices.holder(r, owner, "Governor", index + 1) {
                o.governor = personView(g, role: "").name; o.governorFit = JS(Offices.suitability(r, owner, "Governor", index + 1))
            }
            if !r.nobility.isNull, let fam = Nobility.holder(r.nobility, id) {
                o.house = JS(NamingCatalog.familyDisplayName(r, familyId: fam, long: false))
            }
            if !r.foundings.isNull, r.foundings.enabled.isTruthy, let chance = Rebellion.provinceChance(r, owner, id) { o.unrest = JS(chance) }
            if let d = Regimes.disasterAt(r, id) { o.disaster = JS(d) }
            let fallout = NuclearWarfare.falloutMonths(r, provinceId: id)
            if fallout > 0 { o.fallout = JS(fallout) }
            // 信仰: this province's own, when it differs from its holder's.
            if let f = Regimes.provinceFaith(r, p), f != r.civilization.nations[owner].religionId.optionalString {
                o.faith = JS(Regimes.creeds[f]?.name ?? f); o.heresy = JS(Regimes.creeds[f]?.heresy == true)
            }
            // 海上封锁: an enemy fleet holds this province's port.
            if !r.portControl.isNull, !r.portControl.ports.isNull, let fleet = r.portControl.ports[id].occupierId.optionalString, fleet != owner, RunWindow.atWar(r, owner, fleet) {
                o.blockade = JS(nation(fleet))
            }
        }
        // 城市防御力 and 占领进度: each siege of this province (resistance left of its maximum).
        if let gSnap = SiegeGarrisonEngine.snapshot(r, provinceId: id) {
            o.garrison = JS(Int(gSnap.troops.rounded()))
            o.garrisonMax = JS(Int(gSnap.maxTroops.rounded()))
            o.consolidationDays = JS(gSnap.consolidationRemainingDays(day: r.world.day.asInt))
        }
        // The campaign book already survives saves. Read only a bounded tail on
        // demand, never scan the whole world every frame or consult live survivors.
        o.reportDay = JS(w.day.asInt)
        let book = r.regimes.campaigns
        if let battle = ArmyLedger.provinceExchange(book, province: id, day: w.day.asInt) {
            o.activeBattle = battle
        }
        if !book.list.isNull {
            var reports = [JS]()
            for c in book.list.asArray.suffix(128).reversed() where c.province.optionalString == id ||
                (c.gateArea.optionalString?.hasPrefix("gate/") == true && c.otherProvince.optionalString == id) {
                guard let end = c.end.safeOptionalInt, let start = c.start.safeOptionalInt,
                      start <= end, end <= w.day.asInt, let title = c.name.optionalString,
                      let peak = c.peak.safeOptionalInt, peak >= 0, !c.armies.isNull else { continue }
                let report = JS.object()
                report.title = JS(title); report.start = JS(start); report.end = JS(end)
                report.peak = JS(peak); report.armies = JS(c.armies.length)
                // Never substitute a surviving formation's current name or count.
                report.participants = .array(c.armies.asArray.prefix(128).compactMap { item -> JS? in
                    guard let key = item.optionalString, !key.isEmpty else { return nil }
                    let part = JS.object(), saved = c.participants[key]
                    part.id = JS(key)
                    if let day = saved.day.safeOptionalInt, (start...end).contains(day) {
                        part.day = JS(day)
                        if let count = saved.strength.safeOptionalInt, count >= 0 { part.strength = JS(count) }
                        if let name = saved.name.optionalString { part.name = JS(name) }
                        if let nation = saved.nationId.optionalString, !nation.isEmpty {
                            part.nationId = JS(nation)
                            if let name = ArmyLedger.reportNationName(saved.nationAtEntry) { part.nationAtEntry = JS(name) }
                            if let raw = saved.contactsAtEntry.optionalArray, !raw.isEmpty {
                                let labels = raw.prefix(ArmyLedger.opponentLimit).compactMap { ArmyLedger.reportNationName($0) }
                                if !labels.isEmpty {
                                    part.contactsAtEntry = .array(labels.map { JS($0) })
                                    if saved.contactIncomplete.isTruthy || labels.count != raw.count {
                                        part.contactIncomplete = JS(true)
                                    } else if !part.nationAtEntry.isNull,
                                              let war = saved.initialWarId.safeOptionalInt, war >= 0,
                                              let role = saved.initialWarRole.optionalString, role == "declaring" || role == "responding" {
                                        part.initialWarId = JS(war); part.initialWarRole = JS(role)
                                    }
                                }
                            }
                        }
                        if c.pairedReports.isTruthy, saved.duels.objectCount > 0 {
                            var duels = [JS]()
                            for foe in saved.duels.objectKeys.prefix(ArmyLedger.duelLimit).sorted() {
                                let row = saved.duels[foe], other = c.participants[foe]
                                guard foe != key, !foe.isEmpty,
                                      let joined = other.day.safeOptionalInt, (start...end).contains(joined),
                                      let nation = other.nationId.optionalString, !nation.isEmpty,
                                      let mine = saved.nationId.optionalString, !mine.isEmpty, nation != mine,
                                      let losses = row.losses.safeOptionalInt, losses >= 0,
                                      let inflicted = row.inflicted.safeOptionalInt, inflicted >= 0 else { continue }
                                let duel = JS.object()
                                duel.id = JS(foe); duel.losses = JS(losses); duel.inflicted = JS(inflicted)
                                if let name = other.name.optionalString, !name.isEmpty, name.utf8.count <= 160 { duel.name = JS(name) }
                                if let title = ArmyLedger.reportNationName(other.nationAtEntry) { duel.nation = JS(title) }
                                duels.append(duel)
                            }
                            if !duels.isEmpty { part.duels = .array(duels) }
                            if saved.duelsTrimmed.isTruthy || duels.count < saved.duels.objectCount { part.duelsTrimmed = JS(true) }
                        }
                        if let path = saved.journey.optionalArray, !path.isEmpty {
                            var points = [JS]()
                            var lastDay = day, lastTick = 0, missing = saved.journeyTrimmed.isTruthy
                            for raw in path.prefix(ArmyLedger.journeyLimit) {
                                guard raw.length == 5, let d = raw[0].safeOptionalInt, d >= lastDay, d <= end,
                                      let tick = raw[1].safeOptionalInt, tick >= lastTick, tick <= r.clock.tick.asInt,
                                      let cell = raw[2].safeOptionalInt, let province = raw[3].safeOptionalInt,
                                      let code = raw[4].safeOptionalInt, let action = ArmyLedger.JourneyState(rawValue: code),
                                      let graph = Armies.bridge?.graph, let index = graph.cell(id: cell),
                                      graph.ids.indices.contains(index), Int(graph.ids[index]) == cell,
                                      graph.provinces.indices.contains(index), Int(graph.provinces[index]) == province,
                                      province < w.provinces.length else {
                                    missing = true
                                    continue
                                }
                                let point = JS.object()
                                point.day = JS(d); point.tick = JS(tick)
                                point.cell = JS(cell); point.province = JS(province)
                                switch action {
                                case .fighting: point.activity = JS("fighting")
                                case .retreating: point.activity = JS("retreating")
                                case .moving: point.activity = JS("moving")
                                case .stopped: point.activity = JS("stopped")
                                case .blocked: point.activity = JS("blocked")
                                case .aboard: point.activity = JS("aboard")
                                }
                                lastDay = d; lastTick = tick
                                points.append(point)
                            }
                            if !points.isEmpty { part.journey = .array(points) }
                            if missing || path.count > ArmyLedger.journeyLimit { part.journeyTrimmed = JS(true) }
                        }
                    }
                    return part
                })
                reports.append(report)
                if reports.count == 3 { break }
            }
            if !reports.isEmpty { o.recentCampaigns = .array(reports) }
        }
        let sieges = r.occupation.isNull || r.occupation.sieges.isNull ? [] : r.occupation.sieges.asArray.filter { $0.provinceId.asString == id }
        o.sieges = .array(sieges.map { s in
            let x = JS.object(); x.nation = JS(nation(s.attacker.optionalString)); x.resistance = JS(s.resistance.optionalNumber ?? 0); x.maximum = JS(s.maximum.optionalNumber ?? 0); return x
        })
        // 地形 and the pace an army marches over it (app rules), from the province's main biome.
        let ratios = land.isNull || land.biomes.isNull ? [] : land.biomes.asArray.map(\.asNumber)
        let main = ratios.indices.max { ratios[$0] < ratios[$1] } ?? 4
        let isMtn = land.mountain.isTruthy
        let tProf = ForceMotion.terrainProfile(biome: main, mountain: isMtn)
        let curSeason = WorldSeason.of(month: r.life.currentDate.month.asInt)
        o.terrain = JS(["海滨", "炎热荒漠", "寒冷荒漠", "稀树草原", "草原", "热带季雨林", "温带森林", "热带雨林", "温带雨林", "针叶林", "苔原", "冰川", "沼泽"][min(12, main)])
        o.pace = JS(UnitKinds.enabled ? tProf.speed : (isMtn ? 0.5 : ForceMotion.terrainSpeed[min(ForceMotion.terrainSpeed.count - 1, main)]))
        o.terrainTax = JS(tProf.tax)
        o.terrainAttrition = JS(tProf.attritionLabel)
        o.terrainDefense = JS(tProf.defenseBonus)
        o.terrainSummary = JS(tProf.summary)
        // 州郡繁盛度、战略定位与当令节气实效（均由真实人口、存粮、总督、港口、围城与灾荒动态算出）
        let popVal = stock?.population.asNumber ?? 0
        let capVal = max(1.0, r.finance.provinces[id].maxPopulation.asNumber)
        let grainVal = stock?.grain.asNumber ?? 0
        let hasPort = !r.portControl.isNull && !r.portControl.ports.isNull && !r.portControl.ports[id].isNull
        let govFit = o.governorFit.optionalNumber ?? 0
        let occupied = o.owner.asInt != o.controller.asInt
        let popScore: Double = min(1.0, popVal / capVal) * 44.0
        let grainScore: Double = min(1.0, grainVal / max(800.0, popVal * 0.25)) * 18.0
        var prosp = Int((popScore + grainScore).rounded())
        if o.core.isTruthy { prosp += 10 }
        if hasPort { prosp += 10 }
        if govFit >= 0.4 { prosp += 14 } else if govFit < 0 { prosp -= 8 }
        if !sieges.isEmpty { prosp -= 26 }
        if occupied { prosp -= 18 }
        if !o.disaster.isNull { prosp -= 22 }
        if !o.blockade.isNull { prosp -= 12 }
        if (o.unrest.optionalNumber ?? 0) >= 35 { prosp -= 10 }
        prosp = max(5, min(100, prosp))
        o.prosperity = JS(prosp)
        o.prosperityLabel = JS(prosp >= 80 ? "殷富繁华" : prosp >= 62 ? "安居乐业" : prosp >= 44 ? "民生尚可" : prosp >= 26 ? "凋敝承创" : "战火残破")
        let role: String = {
            if isMtn || d.manualFortress.isTruthy || (o.defense.optionalNumber ?? 1) >= 3 { return "咽喉雄关" }
            if hasPort { return "通海良港" }
            if (main == 4 || main == 3) && capVal >= 12000 { return "鱼米沃野" }
            if main == 1 || main == 2 || main == 10 || main == 11 || main == 12 { return "边荒险地" }
            if main >= 5 && main <= 9 { return "林莽要冲" }
            return "腹心州郡"
        }()
        o.strategicRole = JS(role)
        o.seasonName = JS(curSeason.fullName)
        let coldLand = isMtn || main == 10 || main == 11 || main == 2
        let sNote: String = {
            switch curSeason {
            case .winter:
                return coldLand ? "隆冬严寒：山原积雪封道，客军粮耗 +45% 并加剧冻伤减员" : "隆冬休兵：本州月税 −10%，敌军粮秣补给吃紧"
            case .spring:
                return "仲春复苏：友军休整补给加快（+25%），雪融水丰"
            case .summer:
                return (main == 1) ? "盛夏酷暑：大漠烈日炙烤，行军补给仍需严密筹措" : "盛夏畅行：官道通畅，正宜行军与大举出征"
            case .autumn:
                return "金秋丰稔：秋收充盈，本州月税增收 +12% 且军粮充足"
            }
        }()
        o.seasonNote = JS(sNote)
        // 特产 (app rules) and its index + strategic bonus for the custom picker & province detail.
        let good = Trade.of(r, id)
        let goodProf = Trade.profiles[min(Trade.profiles.count - 1, max(0, good))]
        o.specialty = JS(goodProf.name); o.specialtyIndex = JS(good)
        o.specialtyTier = JS(goodProf.tier); o.specialtyEffect = JS(goodProf.effectText)
        o.isPort = JS(hasPort)
        o.shipyardLevel = JS(hasPort ? SeaDominion.shipyardLevel(r, provinceId: id) : 0)
        // v4.2.2 州郡五类基建槽（水利 / 商市 / 要塞 / 船坞 / 学院）
        o.infra = .array(WorldDepth.InfraSlot.allCases.map { slot in
            let lvl = slot == .shipyard ? (hasPort ? SeaDominion.shipyardLevel(r, provinceId: id) : 0) : WorldDepth.infraLevel(r, provinceId: id, slot: slot)
            let row = JS.object()
            row.id = JS(slot.rawValue)
            row.label = JS(slot.label)
            row.short = JS(slot.short)
            row.level = JS(lvl)
            row.maxLevel = JS(3)
            row.available = JS(slot != .shipyard || hasPort)
            row.effect = JS(slot.effectNote)
            let nextLvl = lvl + 1
            row.cost = JS(slot == .shipyard ? (lvl == 1 ? 260 : 480) : Int(slot.cost(nextLevel: nextLvl)))
            return row
        })
        if let city = w.cities.asArray.first(where: { $0.provinceId.asString == id }) { o.cityCulture = r.civilization.cities[city.id.asString].cultureId }
        if UnitKinds.enabled && !r.regimes.isNull && r.regimes.enabled.isTruthy {
            o.demographics = Demographics.provinceJS(r, province: p)
            if let lm = HistoricalDepthV176.landmark(in: r, province: p) {
                let lmObj = JS.object()
                lmObj.title = JS(lm.title)
                lmObj.lore = JS(lm.lore)
                lmObj.defensePct = JS(Int(lm.defenseBonusPct.rounded()))
                lmObj.taxPct = JS(Int(lm.taxBonusPct.rounded()))
                lmObj.supplyPct = JS(Int(lm.supplyBonusPct.rounded()))
                o.landmark = lmObj
            }
        }
        // 地利: what this land does to each of the original's arms in battle (Efficiency's terrain
        // tables, the same numbers the volleys use), attacking into it and defending it.
        o.combat = .array([("Infantry", "步兵"), ("Archer", "弓兵"), ("Shield", "盾兵"), ("Cavalry", "骑兵"), ("Elite", "精锐")].map { key, name in
            let x = JS.object(); x.unit = JS(name)
            x.attack = JS(Efficiency.unitModifier(unit: key, attacking: true, ratios: ratios, mountain: land.mountain.isTruthy))
            x.defense = JS(Efficiency.unitModifier(unit: key, attacking: false, ratios: ratios, mountain: land.mountain.isTruthy))
            return x
        })
        return Data(o.json.utf8)
    }

    /// The remaining route of an army or fleet in map units (remainingArmyTravelPoints47 / scale).
    public func route(armyId: String) -> [[Double]] {
        let r = run
        let t = !r.armyPositions.records[armyId].isNull ? r.armyPositions.records[armyId] : r.fleetPositions.records[armyId]
        guard !t.isNull, let bridge = Armies.bridge else { return [] }
        let g = bridge.graph, travel = bridge.travel(t), rawSc = r.scale.asNumber
        let sc = (rawSc.isFinite && rawSc > 1e-6) ? rawSc : 1.0
        var points = [g.location(travel).point]
        if travel.status == .moving {
            func add(_ p: TravelPoint) { if let l = points.last, l.x == p.x && l.y == p.y { return }; points.append(p) }
            if let d = travel.destination, travel.nodes.count == 1 { add(d) }
            else { for leg in travel.leg..<max(travel.leg, travel.nodes.count - 1) { var at = travel; at.leg = leg; if let seg = g.segment(at), !seg.local { if leg != travel.leg || !travel.crossed { add(seg.gate) }; add(seg.end) } } }
        }
        return points.map { [$0.x / sc, $0.y / sc] }
    }
}

extension DiplomacyBridge {
    /// declareWar47: the player's territorial conquest with the web's checks; nil when declared.
    public static func declareWar(_ r: JS, _ attacker: String, _ defender: String, engine: DeclarationEngine) -> String? {
        let nations = r.world.nations.asArray
        guard let ai = nations.firstIndex(where: { $0.id.asString == attacker }), let di = nations.firstIndex(where: { $0.id.asString == defender }) else { return "宣战双方无效或已交战。" }
        var w = world(r)
        // The player is above the truces in app worlds (god mode): only the AI waits them out.
        DiplomacyWorld.ignoreTruce = r.regimes.enabled.isTruthy
        defer { DiplomacyWorld.ignoreTruce = false }
        let known = w.relations.count
        var c = DeclarationEngine.Context(engine: engine, world: w)
        guard let a = c.states.firstIndex(where: { $0.index == ai }), let b = c.states.firstIndex(where: { $0.index == di }),
              !c.states[a].dead, !c.states[b].dead, a != b, !c.atWar(a, b) else { return "宣战双方无效或已交战。" }
        let truce = c.w.truce(c.relation(a, b))
        if truce.blocked { return "停战期尚未结束（\(truce.required) 年规则）。" }
        if c.states[a].vassal || c.w.overlordOf(di) == ai { return "附庸不能自主发动外战，宗主不能向自己的附庸宣战；可先解除关系。" }
        // God mode: a state with no land to contest next to the other may still be sent to war on any other
        // casus belli it holds (annexation, cultural unity, forced conversion, colonisation).
        guard let cb = c.usable(1, a, b) ?? (r.regimes.enabled.isTruthy ? [2, 6, 7, 8, 3].lazy.compactMap({ c.usable($0, a, b) }).first : nil) else { return "两国没有可争夺的相邻土地或外交海域。" }
        let goals = c.goals(cb, a, b)
        if goals.isEmpty { return "没有可执行的陆地或跨海进攻路线。" }
        guard let war = c.start(a, b, cb: cb.id, goals: goals) else {
            // start() declines quietly, except when the two sides cannot face each other
            // (buildParticipants47 throws its own reason).
            let relation = c.w.statecraft.first { [$0.a, $0.b].contains(ai) && [$0.a, $0.b].contains(di) }
            if let relation, !relation.war, !c.w.truce(c.relation(a, b)).blocked, c.claimEntry(a, b) != nil {
                let members = c.sides(attacker: a, defender: b)
                if members.first(where: { $0.state == c.states[a].id })?.side != 0 || members.first(where: { $0.state == c.states[b].id })?.side != 1 { return "主攻与主守不能组成相对战方。" }
            }
            return "没有可执行的陆地或跨海进攻路线。"
        }
        w = c.w
        mirrorRelations(r, w, from: known)
        r.nativeDiplomacy.rng = JS(Double(w.rng)); r.nativeDiplomacy.draws = JS(w.draws)
        _ = start(r, war)
        return nil
    }
}

extension NativeEngine {
    /// v34.0.0 阶段 E2：清空单支军团的排队途经点（下达新直达令、驻停、驻守或交还 AI 时调用）。
    internal func clearArmyWaypoints(_ armyId: String) {
        guard !run.regimes.isNull else { return }
        if !run.regimes.armyWaypoints.isNull {
            run.regimes.armyWaypoints.delete(armyId)
        }
        if !run.regimes.armyWaypointDefend.isNull {
            run.regimes.armyWaypointDefend.delete(armyId)
        }
    }

    /// applyRtsOrder47 (原作 RTSController 即时战略模式): the selected armies of one state move to the
    /// province together — attack mode marches and fights on the way, defend mode moves as a retreat.
    /// Armies of another state, gone, or with no way there are skipped; at least one must move.
    public func rtsOrder(armyIds: [String], nation: Int, province: Int, defend: Bool) -> (ok: Bool, reason: String) {
        let r = run, nations = r.world.nations.asArray
        guard r.world.provinces.asArray.indices.contains(province) else { return (false, "目标行省不存在。") }
        guard nations.indices.contains(nation) else { return (false, "即时战略命令无效。") }
        let state = nations[nation].id.asString
        var moved = 0
        for id in armyIds {
            guard let a = r.world.armies.asArray.first(where: { $0.id.asString == id }), a.nationId.asString == state,
                  a.troops.asNumber > 0, a.status.asString != "destroyed" else { continue }
            let action = ArmyOrders.Action.move(province: province, retreat: defend)
            guard case .success = ArmyOrders.resolve(r, id, action, player: true) else { continue }
            ArmyOrders.issue(r, id, action, player: true)
            clearArmyWaypoints(id)
            let row = r.armyAutonomy.armies[id]
            if !row.isNull {
                row.decision = JS("manual"); row.targetId = .null; row.garrisonId = .null; row.campaignId = .null
                row.issuedTick = r.clock.tick.clone(); row.nextTick = r.clock.tick.clone(); row.reason = JS("即时战略模式：玩家直接指挥。")
            }
            moved += 1
        }
        if moved == 0 { return (false, "选中的军团都无法前往该行省。") }
        Vassals.bump(r.armyAutonomy)
        return (true, "\(moved) 支军团\(defend ? "以防御模式撤往" : "以进攻模式前往")\(r.world.provinces[province].name.asString)。")
    }

    /// v34.0.0 阶段 E2 钢铁雄心级多段途经行军：
    /// - `append == false`：清空旧途经点并立即直奔目标；
    /// - `append == true`：静止军团立即出发，在途/交战军团将目标州郡追加至 `regimes.armyWaypoints` 队列（最多 8 站），抵达前站后由每日推进自动续接下一段迂回路线。
    public func rtsWaypointOrder(armyIds: [String], nation: Int, province: Int, defend: Bool, append: Bool) -> (ok: Bool, reason: String) {
        if !append {
            return rtsOrder(armyIds: armyIds, nation: nation, province: province, defend: defend)
        }
        let r = run, nations = r.world.nations.asArray
        guard r.world.provinces.asArray.indices.contains(province) else { return (false, "目标行省不存在。") }
        guard nations.indices.contains(nation) else { return (false, "即时战略命令无效。") }
        let state = nations[nation].id.asString
        if r.regimes.isNull { r.regimes = JS.object() }
        if r.regimes.armyWaypoints.isNull { r.regimes.armyWaypoints = JS.object() }
        if r.regimes.armyWaypointDefend.isNull { r.regimes.armyWaypointDefend = JS.object() }

        var immediateMoved = 0
        var queuedCount = 0
        var maxQueueLen = 0
        for id in armyIds {
            guard let a = r.world.armies.asArray.first(where: { $0.id.asString == id }), a.nationId.asString == state,
                  a.troops.asNumber > 0, a.status.asString != "destroyed" else { continue }
            let tr = r.armyPositions.records[id]
            let trStatus = tr.status.optionalString ?? "arrived"
            if trStatus == "arrived" || trStatus == "halted" {
                let action = ArmyOrders.Action.move(province: province, retreat: defend)
                guard case .success = ArmyOrders.resolve(r, id, action, player: true) else { continue }
                ArmyOrders.issue(r, id, action, player: true)
                clearArmyWaypoints(id)
                let row = r.armyAutonomy.armies[id]
                if !row.isNull {
                    row.decision = JS("manual"); row.targetId = .null; row.garrisonId = .null; row.campaignId = .null
                    row.issuedTick = r.clock.tick.clone(); row.nextTick = r.clock.tick.clone(); row.reason = JS("多段行军：已启程前往首站。")
                }
                immediateMoved += 1
            } else {
                var queue = r.regimes.armyWaypoints[id].isNull ? [Int]() : r.regimes.armyWaypoints[id].asArray.map(\.asInt)
                if queue.count < 8 && queue.last != province {
                    queue.append(province)
                }
                MotionSmoothingV178.cancelConvergence(r, donorId: id)
                r.regimes.armyWaypoints[id] = .array(queue.map { JS($0) })
                r.regimes.armyWaypointDefend[id] = JS(defend)
                if !r.voyages.manualArmies.asArray.contains(where: { $0.asString == id }) {
                    r.voyages.manualArmies.push(JS(id))
                    Vassals.bump(r.voyages)
                }
                let row = r.armyAutonomy.armies[id]
                if !row.isNull {
                    row.decision = JS("manual"); row.targetId = .null; row.garrisonId = .null; row.campaignId = .null
                    row.issuedTick = r.clock.tick.clone(); row.nextTick = r.clock.tick.clone(); row.reason = JS("多段行军：已编排 \(queue.count) 处后续途经点。")
                }
                queuedCount += 1
                maxQueueLen = max(maxQueueLen, queue.count)
            }
        }
        guard immediateMoved > 0 || queuedCount > 0 else {
            return (false, "选中的军团都无法编排前往该行省的路线。")
        }
        Vassals.bump(r.armyAutonomy)
        let pname = r.world.provinces[province].name.asString
        if queuedCount > 0 && immediateMoved > 0 {
            return (true, "\(immediateMoved) 支军团即刻启程、\(queuedCount) 支军团追加途经点「\(pname)」（待行 \(maxQueueLen) 站）。")
        } else if queuedCount > 0 {
            return (true, "已为 \(queuedCount) 支军团追加途经点「\(pname)」（当前待行 \(maxQueueLen) 站）。")
        }
        return (true, "\(immediateMoved) 支军团已启程前往首站「\(pname)」，续点地图可追加下一段途经点。")
    }

    /// v34.0.0 阶段 E2 钢铁雄心级一键前线展开：
    /// - 进攻态：将选中军团按就近不扎堆原则，均匀分派至敌境接壤前线州郡（跨海无陆界时自动回退至敌方前沿州）；
    /// - 防御态：战时布防己方接敌边防要隘，和平时布防己方邻接异国边境线。
    public func rtsFrontlineAdvance(armyIds: [String], nation: Int, defend: Bool) -> (ok: Bool, reason: String) {
        let r = run, nations = r.world.nations.asArray
        guard nations.indices.contains(nation) else { return (false, "前线展开命令无效。") }
        let state = nations[nation].id.asString
        let provs = r.world.provinces.asArray
        guard !provs.isEmpty else { return (false, "当前世界没有可用州郡。") }
        let controllers = provs.map { $0.controller.asString }
        let provIdxById = RunWindow.provinceIndexById(r)
        let provNeighbors = travelGraph?.provinceNeighbors ?? []

        var enemies = Set<String>()
        for n in nations {
            let nid = n.id.asString
            if nid != state && RunWindow.atWar(r, state, nid) {
                enemies.insert(nid)
            }
        }

        if enemies.isEmpty && !defend {
            return (false, "当前未处于交战状态；切至「防御」模式可一键部署边防前线。")
        }

        var selected: [(id: String, x: Double, y: Double)] = []
        var seenArmy = Set<String>()
        for id in armyIds where seenArmy.insert(id).inserted {
            guard let a = r.world.armies.asArray.first(where: { $0.id.asString == id }),
                  a.nationId.asString == state,
                  a.troops.asNumber > 0,
                  a.status.asString != "destroyed" else { continue }
            var px = 0.0, py = 0.0
            let tr = r.armyPositions.records[id]
            if let ox = tr.origin.x.optionalNumber, let oy = tr.origin.y.optionalNumber {
                px = ox; py = oy
            } else if let pIdx = provIdxById[a.provinceId.asString], provs.indices.contains(pIdx) {
                px = provs[pIdx].center.x.asNumber; py = provs[pIdx].center.y.asNumber
            }
            selected.append((id: id, x: px, y: py))
        }
        guard !selected.isEmpty else { return (false, "没有可调度的己方在编军团。") }
        selected.sort { $0.id < $1.id }

        func provHasNeighborMatching(_ p: Int, _ predicate: (String) -> Bool) -> Bool {
            guard provNeighbors.indices.contains(p) else { return false }
            for nb in provNeighbors[p] where controllers.indices.contains(nb) {
                if predicate(controllers[nb]) { return true }
            }
            return false
        }

        var targets: [Int] = []
        if !enemies.isEmpty {
            if !defend {
                // 进攻前线：优先敌控且与己方/盟友陆地接壤的前沿州
                for p in provs.indices where enemies.contains(controllers[p]) {
                    if provHasNeighborMatching(p, { !$0.isEmpty && RunWindow.access(r, state, $0) }) {
                        targets.append(p)
                    }
                }
                if targets.isEmpty {
                    // 跨海/孤岛敌国：回退至全体敌控州
                    for p in provs.indices where enemies.contains(controllers[p]) {
                        targets.append(p)
                    }
                }
            } else {
                // 防御前线：己方/盟友控制且紧邻敌境的边防州
                for p in provs.indices where !controllers[p].isEmpty && RunWindow.access(r, state, controllers[p]) {
                    if provHasNeighborMatching(p, { enemies.contains($0) }) {
                        targets.append(p)
                    }
                }
                if targets.isEmpty {
                    for p in provs.indices where controllers[p] == state {
                        targets.append(p)
                    }
                }
            }
        } else {
            // 和平边防布防：己方控制且邻接非盟友异国的边界州
            for p in provs.indices where controllers[p] == state {
                if provHasNeighborMatching(p, { !$0.isEmpty && $0 != state && !RunWindow.access(r, state, $0) }) {
                    targets.append(p)
                }
            }
        }

        guard !targets.isEmpty else { return (false, "当前未找到可展开部署的前线要隘。") }

        let targetCoords: [(idx: Int, x: Double, y: Double)] = targets.map { p in
            (p, provs[p].center.x.asNumber, provs[p].center.y.asNumber)
        }
        var assignedLoad = [Int: Int]()
        var usedTargets = Set<Int>()
        var moved = 0

        for sel in selected {
            let ordered = targetCoords.sorted { a, b in
                let la = assignedLoad[a.idx, default: 0]
                let lb = assignedLoad[b.idx, default: 0]
                if la != lb { return la < lb }
                let da = (a.x - sel.x) * (a.x - sel.x) + (a.y - sel.y) * (a.y - sel.y)
                let db = (b.x - sel.x) * (b.x - sel.x) + (b.y - sel.y) * (b.y - sel.y)
                if da != db { return da < db }
                return a.idx < b.idx
            }
            for cand in ordered.prefix(10) {
                let action = ArmyOrders.Action.move(province: cand.idx, retreat: defend)
                guard case .success = ArmyOrders.resolve(r, sel.id, action, player: true) else { continue }
                ArmyOrders.issue(r, sel.id, action, player: true)
                clearArmyWaypoints(sel.id)
                let row = r.armyAutonomy.armies[sel.id]
                if !row.isNull {
                    row.decision = JS("manual"); row.targetId = .null; row.garrisonId = .null; row.campaignId = .null
                    row.issuedTick = r.clock.tick.clone(); row.nextTick = r.clock.tick.clone()
                    row.reason = JS(defend ? "前线展开：玩家部署边防阵线。" : "前线展开：玩家下达战区协同突进。")
                }
                assignedLoad[cand.idx, default: 0] += 1
                usedTargets.insert(cand.idx)
                moved += 1
                break
            }
        }

        guard moved > 0 else { return (false, "选中的军团当前均无法抵达前线要隘。") }
        Vassals.bump(r.armyAutonomy)
        return (true, "前线展开：已分派 \(moved) 支军团协同\(defend ? "布防" : "突进") \(usedTargets.count) 处要隘。")
    }

    /// v16.10.0 即时战略批量驻停：一次性下令框选/战区全部军团就地停止行军并保留玩家手控。
    public func rtsHalt(armyIds: [String], nation: Int) -> (ok: Bool, reason: String) {
        let r = run, nations = r.world.nations.asArray
        guard nations.indices.contains(nation) else { return (false, "即时战略命令无效。") }
        let state = nations[nation].id.asString
        var halted = 0
        for id in armyIds {
            guard let a = r.world.armies.asArray.first(where: { $0.id.asString == id }), a.nationId.asString == state,
                  a.troops.asNumber > 0, a.status.asString != "destroyed" else { continue }
            if CarrierTransit.inService(r,id) {
                guard holdArmy(id).ok else { continue }
            } else if !ArmyOrders.issue(r, id, .halt, player: true) { continue }
            clearArmyWaypoints(id)
            let row = r.armyAutonomy.armies[id]
            if !row.isNull {
                row.decision = JS("manual"); row.targetId = .null; row.garrisonId = .null; row.campaignId = .null
                row.issuedTick = r.clock.tick.clone(); row.nextTick = r.clock.tick.clone(); row.reason = JS("即时战略模式：玩家批量止步驻防。")
            }
            halted += 1
        }
        if halted == 0 { return (false, "选中的军团均无需驻停或已失联。") }
        Vassals.bump(r.armyAutonomy)
        return (true, "已令 \(halted) 支军团就地止步驻防。")
    }

    /// The state's own history: chronicle entries naming it, newest first (with province index for map locate).
    public func nationHistory(_ index: Int, limit: Int = 80) -> Data {
        let r = run
        guard r.world.nations.asArray.indices.contains(index) else { return Data("[]".utf8) }
        let id = r.world.nations[index].id.asString
        var pi = [String: Int]()
        for (i, p) in r.world.provinces.asArray.enumerated() { pi[p.id.asString] = i }
        var capProv: Int?
        if let cid = r.world.nations[index].capitalId.optionalString,
           let city = r.world.cities.asArray.first(where: { $0.id.optionalString == cid }) {
            capProv = pi[city.provinceId.asString]
        }
        let rows = r.chronicle.entries.asArray.reversed().filter { e in !e.nationIds.isNull && e.nationIds.asArray.contains { $0.asString == id } }.prefix(limit)
        return Data(JS.array(rows.map { e in
            let o = JS.object()
            o.day = e.day; o.text = e.text; o.kind = e.kind
            if let reason = e.reason.optionalString, !reason.isEmpty { o.reason = JS(reason) }
            if let pid = e.provinceId.optionalString, let idx = pi[pid] { o.province = JS(idx) }
            else if let capProv { o.province = JS(capProv) }
            return o
        }).json.utf8)
    }

    // MARK: - v6.0.0 HOI4 核武 / 工业动员 / 叛乱模式指令（供 Service.swift 与 UI 调用）

    /// 读取指定国家的时代兵器、工业产能 IC、战争支持度、制空权、全球紧张度与战略核武态势 JSON。
    public func nuclearInfo(_ nation: Int) -> Data? {
        let r = run, nations = r.world.nations.asArray
        guard nations.indices.contains(nation) else { return nil }
        let nid = nations[nation].id.asString
        let status = NuclearWarfare.statusJS(r, nationId: nid)
        return Data(status.json.utf8)
    }
    public func nuclearInfo(nation: Int) -> Data? { nuclearInfo(nation) }

    /// 为指定国家建造一座核反应堆（需解锁核时代、反应堆 < 5 座且国库充裕）。
    public func buildReactor(_ nation: Int) -> (ok: Bool, reason: String) {
        let r = run, nations = r.world.nations.asArray
        guard nations.indices.contains(nation) else { return (false, "国家不存在。") }
        let res = NuclearWarfare.buildReactor(r, nationId: nations[nation].id.asString)
        if res.ok { afterGlobalOrder() }
        return (res.ok, res.text)
    }
    public func buildReactor(nation: Int) -> (ok: Bool, reason: String) { buildReactor(nation) }

    /// 命指定国家向目标州郡实施战略核打击。
    public func nuclearStrike(_ nation: Int, province: Int) -> (ok: Bool, reason: String) {
        let r = run, nations = r.world.nations.asArray
        guard nations.indices.contains(nation) else { return (false, "发起国不存在。") }
        let res = NuclearWarfare.nuclearStrike(r, attackerId: nations[nation].id.asString, provinceIndex: province)
        if res.ok { afterGlobalOrder() }
        return (res.ok, res.text)
    }
    public func nuclearStrike(nation: Int, province: Int) -> (ok: Bool, reason: String) { nuclearStrike(nation, province: province) }

    /// 切换指定国家的工业动员法案：`civilian` / `early` / `war_economy` / `total`。
    public func mobilizeIndustry(_ nation: Int, level: String) -> (ok: Bool, reason: String) {
        let r = run, nations = r.world.nations.asArray
        guard nations.indices.contains(nation) else { return (false, "国家不存在。") }
        let res = NuclearWarfare.setMobilization(r, nationId: nations[nation].id.asString, level: level)
        if res.ok { afterGlobalOrder() }
        return (res.ok, res.text)
    }
    public func mobilizeIndustry(nation: Int, level: String) -> (ok: Bool, reason: String) { mobilizeIndustry(nation, level: level) }

    /// 切换世界叛乱模式：`off`（彻底关闭）/ `historical`（历史克制，保护法理本土）/ `classic`（经典模式）。
    public func setRebelMode(_ mode: String) -> (ok: Bool, reason: String) {
        let normalized = mode.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard ["off", "historical", "classic"].contains(normalized) else {
            return (false, "未知叛乱模式（可选：off / historical / classic）。")
        }
        let r = run
        Regimes.enable(r)
        if r.regimes.world.isNull { r.regimes.world = JS.object() }
        r.regimes.world.rebelMode = JS(normalized)
        r.regimes.world.rebel = JS(normalized == "off" ? 0 : (normalized == "historical" ? 35 : 100))
        let allowRebels = (normalized != "off")
        if !r.foundings.isNull {
            r.foundings.enabled = JS(allowRebels)
            Vassals.bump(r.foundings)
        }
        if !r.nobility.isNull && !r.nobility.settings.isNull {
            r.nobility.settings.allowFamilyRebellion = JS(allowRebels)
            r.nobility.settings.allowCivilWar = JS(allowRebels)
        }
        if !r.vassalManager.isNull {
            r.vassalManager.enabled = JS(allowRebels)
            Vassals.bump(r.vassalManager)
        }
        afterGlobalOrder()
        let label: String
        switch normalized {
        case "off":        label = "已彻底关闭全图叛乱与内战。"
        case "historical": label = "叛乱模式已切换为「历史克制」（本土核心稳固，仅占领地或帝国崩塌时起事）。"
        default:           label = "叛乱模式已切换为「经典模式」。"
        }
        return (true, label)
    }
    public func setRebelMode(mode: String) -> (ok: Bool, reason: String) { setRebelMode(mode) }
}

extension ArmyLedger {
    /// This is a cumulative exchange between two named formations, not the
    /// difference between their establishment and today's headcount. Gate
    /// battles have a separate ledger and must not be added to the city.
    static func provinceExchange(_ book: JS, province: String, day: Int) -> JS? {
        guard !book.isNull, !book.active.isNull, !book.list.isNull,
              let index = book.active[province].safeOptionalInt, index >= 0, index < book.list.length else { return nil }
        let campaign = book.list[index]
        guard campaign.end.isNull, campaign.gateArea.isNull, campaign.province.optionalString == province,
              campaign.pairedReports.isTruthy, !campaign.participants.isNull,
              let start = campaign.start.safeOptionalInt, start >= 0, start <= day else { return nil }
        let members = campaign.participants
        var pairs: [JS] = []
        for key in members.objectKeys.prefix(128) where !key.isEmpty {
            let a = members[key]
            guard let joined = a.day.safeOptionalInt, (start...day).contains(joined),
                  let nation = a.nationId.optionalString, !nation.isEmpty, !a.duels.isNull else { continue }
            for other in a.duels.objectKeys.prefix(duelLimit) where key < other {
                let b = members[other]
                guard !b.isNull, let entry = b.day.safeOptionalInt, (start...day).contains(entry),
                      let opponent = b.nationId.optionalString, !opponent.isEmpty, opponent != nation,
                      !b.duels.isNull else { continue }
                // The per-army journal is bounded. Never count a one-sided
                // row or count both copies of the same exchange.
                let ab = a.duels[other], ba = b.duels[key]
                guard !ab.isNull, !ba.isNull,
                      let left = ab.losses.safeOptionalInt, left >= 0, left == ba.inflicted.safeOptionalInt,
                      let right = ba.losses.safeOptionalInt, right >= 0, right == ab.inflicted.safeOptionalInt else { continue }
                let pair = JS.object()
                pair.first = JS(key); pair.second = JS(other)
                pair.firstNation = JS(nation); pair.secondNation = JS(opponent)
                pair.firstLoss = JS(left); pair.secondLoss = JS(right)
                pairs.append(pair)
            }
        }
        guard !pairs.isEmpty else { return nil }
        let result = JS.object()
        result.start = JS(start); result.day = JS(day); result.pairs = .array(pairs)
        return result
    }
}
