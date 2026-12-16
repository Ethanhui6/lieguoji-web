import Foundation

/// Army combat inputs from the run state (civilization47-combat makeReader47, as the window exporter
/// derives them): unit, command, military leader (war commander → marshal → ruler), base, destiny and
/// the leader's enemy modifier, province defence and core defence, polity, treasury, attack/defence,
/// protruding border (province-border54), state traits, terrain and the harbour blockade multiplier.
public enum CombatReader {
    /// v38.5.1 解析州郡实战防御等级：`manualFortress` 保底 Lv.3，绝不压低 Lv.4–10 高级历史要塞（如马奇诺 Lv.9）。
    public static func effectiveProvinceDefense(_ defense: JS?) -> Double {
        guard let d = defense, !d.isNull else { return 1.0 }
        let stored = d.storedDefense.asNumber
        let clampedStored = min(10, max(1, f(stored.isFinite ? stored : 1.0)))
        return !d.locked.isTruthy && d.manualSet.isTruthy && d.manualFortress.isTruthy ? max(3, clampedStored) : clampedStored
    }

    static let f = Native.fr
    /// Owner province index of each outside border cell of every province (province-border54).
    public static var borders = [[Int]]()
    static let unitSpeeds: [String: Double] = {
        var s = ["Infantry": 1.0, "Archer": 0.95, "Shield": 0.9, "Cavalry": 1.2, "Elite": 1.05]
        for k in UnitKinds.kinds where s[k.key] == nil { s[k.key] = k.speed }
        return s
    }()
    static let polityCombat: [String: (attack: Double, defense: Double)] = [
        "Kingdom": (1, Native.fr(1.05)), "Empire": (Native.fr(1.05), 1), "Federation": (1, 1), "Republic": (1, 1), "Tribal": (Native.fr(1.05), Native.fr(0.95)), "Theocracy": (1, 1),
    ]
    /// v20.0.0 突出部判定：支持复用 `WorldSoA` 纯 Int32 缓存；无 SoA 时亦单次提升 `provs` 数组引用避免每条边界重复 5 级 JS 动态查表。
    public static func protruding(_ r: JS, _ index: Int, soa: WorldSoA? = nil) -> Bool {
        if let soa { return soa.isProtruding(index) }
        guard borders.indices.contains(index), index >= 0 else { return false }
        let provs = r.world.provinces.asArray
        let pCount = provs.count
        guard index < pCount else { return false }
        let row = borders[index]
        guard !row.isEmpty else { return false }
        let owner = provs[index].fieldString("controller")
        var foreign = 0
        for i in row where i >= 0 && i < pCount && provs[i].fieldString("controller") != owner { foreign += 1 }
        return f(f(Double(foreign)) / f(Double(row.count))) > 0.5
    }
    static func militaryLeaderSkill(_ r: JS, _ nation: String, enemy: String?) -> Double? {
        if !r.offices47.isNull {
            if let enemy, !r.people.nations[enemy].isNull, let c = Offices.holder(r, nation, "WarCommander", r.people.nations[enemy].id.asInt) { return People.skills(c).military }
            if let m = Offices.holder(r, nation, "Marshal", Offices.stateId(r, nation)) { return People.skills(m).military }
        }
        return nil
    }
    static func blockaded(_ r: JS, _ p: JS) -> Bool {
        let port = r.portControl.ports[p.id.asString]
        if port.isNull { return false }
        guard let land = port.landOwnerId.optionalString, let occupier = port.occupierId.optionalString,
              land == p.controller.asString, land != occupier else { return false }
        return r.world.nations.asArray.contains { $0.id.optionalString == land } && r.world.nations.asArray.contains { $0.id.optionalString == occupier }
    }
    /// inputsAt: the army as if standing in province `index` (nil: at sea).
    public static func inputs(_ r: JS, _ a: JS, _ index: Int?) -> MilitaryState.Combat {
        var ctx: ArmyTactics.SupplyContext? = nil
        return inputs(r, a, index, supplyCtx: &ctx)
    }
    /// v14.0.0 / v20.0.0：支持调用方（`RunWindow.occupy` / `RunWindow.volley`）复用同一份 `WorldSoA` 与 `SupplyContext`，消除重复 BFS、关系表扫描与突出部 JS 遍历！
    public static func inputs(_ r: JS, _ a: JS, _ index: Int?, supplyCtx sharedSupply: inout ArmyTactics.SupplyContext?, soa: WorldSoA? = nil) -> MilitaryState.Combat {
        inputs(r, a, index, supplyCtx: &sharedSupply, soa: soa, relief: nil)
    }

    static func inputs(_ r: JS, _ a: JS, _ index: Int?, supplyCtx sharedSupply: inout ArmyTactics.SupplyContext?,
                       soa: WorldSoA? = nil, relief: [String: Int]?,
                       observe: ((BattleFactors.Local) -> Void)? = nil) -> MilitaryState.Combat {
        let nation = a.nationId.asString, state = r.upperCombat.nations[nation], snapshot = r.combatPersonnel.armies[a.id.asString], base = r.upperCombat.armies[a.id.asString]
        let p: JS? = index.flatMap { ($0 >= 0 && $0 < r.world.provinces.length) ? r.world.provinces[$0] : nil }
        let owner = p.map { r.upperCombat.nations[$0.controller.asString] }, defense = p.map { r.upperCombat.provinces[$0.id.asString] }
        let attacking = p.map { $0.controller.asString != nation } ?? true
        let traits = Set(state.traits.asArray.map(\.asString)), politics = polityCombat[state.polity.asString] ?? (1, 1)
        let land = p.map { r.terrainContext.provinces[$0.id.asString] }
        let leaderId = r.people.nations[nation].leaderId
        let leader = Regimes.governor(r, nation) ?? (leaderId.isNull ? nil : People.person(r, leaderId.asInt))
        let enemy: String?
        if attacking, let pCtrl = p?.controller.optionalString {
            enemy = pCtrl
        } else if let soa, let nIdx = soa.nationIndex[nation] {
            let foes = soa.enemyIds(of: nIdx)
            enemy = (foes.count == 1 && Offices.stateId(r, foes[0]) > 0) ? foes[0] : nil
        } else {
            let wars = Offices.wars(r, nation)
            enemy = wars.count == 1 ? wars[0].enemy : nil
        }
        let official = militaryLeaderSkill(r, nation, enemy: enemy) ?? leader.map { People.skills($0).military } ?? 50
        var provinceDefense = effectiveProvinceDefense(defense)
        var biomes = land.map { $0.biomes.isNull ? [] : $0.biomes.asArray.map(\.asNumber) } ?? []
        // 本作规则：天然地形守险（山地/沼泽/深林）为守军提供温和而真实的城防与据险修正，平畴则更利于攻防展开。
        if UnitKinds.enabled, !r.regimes.isNull, r.regimes.enabled.isTruthy, let land {
            var main = 4
            if !biomes.isEmpty {
                var bestIdx = 0
                var bestVal = biomes[0].isFinite ? biomes[0] : -1.0
                for i in 1..<biomes.count {
                    let v = biomes[i].isFinite ? biomes[i] : -1.0
                    if v > bestVal { bestVal = v; bestIdx = i }
                }
                main = bestIdx
            }
            let bonus = ForceMotion.terrainProfile(biome: main, mountain: land.mountain.isTruthy).defenseBonus
            // 仅将天然地利温和叠加到防御修正（最大 ±20%），与兵种地形表协同发挥战略纵深
            let factor = 1.0 + (bonus - 1.0) * 0.65
            provinceDefense = min(10, max(0.85, f(provinceDefense * f(factor))))
            // v17.2.0/v39.0.9 大河天堑强渡修正：守军据江固守获城防加成，同时攻方强渡大江大河承受真实渡河折损（−22%/−14%，随军科工程架桥缓解）
            let hasMajorRiverFlag = land.hasMajorRiver.isTruthy || (p?.hasRiver.isTruthy == true)
            if hasMajorRiverFlag {
                let ord = land.riverOrder.safeOptionalInt ?? (land.hasMajorRiver.isTruthy ? 3 : 2)
                let rawRiverBonus = ord >= 3 ? 0.20 : 0.13
                let milTech = WorldDepth.techLevel(r, nation: nation, branch: .military)
                let bridgeMitigation = attacking ? min(0.08, Double(max(0, milTech - 2)) * 0.02) : 0.0
                let effBonus = max(0.06, rawRiverBonus - bridgeMitigation)
                provinceDefense = min(10, f(provinceDefense * f(1.0 + effBonus)))
            }
        }
        var coreDefense = 1.0
        if let o = owner, let d = defense, d.distance.asNumber != 2147483647, d.distance.asNumber <= o.coreThreshold.asNumber {
            coreDefense = o.traits.asArray.contains { $0.asString == "CoreDefense" } ? f(1.5) : f(1.15)
        }
        var isMountain = land.map { $0.mountain.isTruthy } ?? false
        // 本作规则：接敌格实际地貌参与战斗地形修正（70% 接敌格实测地貌 + 30% 全省地形分布），
        // 让骑兵/弓兵/盾兵在同一州内的林地、平原或山口交锋时真实体现局部地形优劣；网页黄金测试保持原全省统计。
        if UnitKinds.enabled, !r.regimes.isNull, r.regimes.enabled.isTruthy, let index, let bridge = Armies.bridge {
            let rec = r.armyPositions.records[a.id.asString]
            if !rec.isNull, rec.nodes.length > 0 {
                let g = bridge.graph
                let tr = bridge.travel(rec)
                if !tr.nodes.isEmpty {
                    let loc = g.location(tr)
                    if g.provinces.indices.contains(loc.cell), Int(g.provinces[loc.cell]) == index, g.faces.indices.contains(loc.cell) {
                        let faceIdx = Int(g.faces[loc.cell])
                        if g.faceBiomes.indices.contains(faceIdx) {
                            let bi = Int(g.faceBiomes[faceIdx])
                            if bi >= 1 && bi < 13 {
                                var mixed = [Double](repeating: 0, count: max(13, biomes.count))
                                for i in biomes.indices { mixed[i] = biomes[i] * 0.3 }
                                mixed[bi] += 0.7
                                biomes = mixed
                                if bi == 11 || bi == 12 { isMountain = true }
                            }
                        }
                    }
                }
            }
        }
        var dmgArmy = snapshot.damageToArmy.asNumber
        var dmgProv = snapshot.damageToProvince.asNumber
        var polAtk = politics.attack
        var polDef = politics.defense
        // 本作规则：五部军制与专属战场被动、战区集团军与诸兵合击、战神谱活将光环＋专属兵法特技（不影响网页逐字节黄金测试）
        if UnitKinds.enabled, !r.regimes.isNull, r.regimes.enabled.isTruthy {
            let aid = a.id.asString
            let unitKey = r.units[aid].optionalString ?? "Infantry"
            let branch = Regimes.armyBranch(r, armyId: aid, unitKey: unitKey)
            polAtk = f(polAtk * f(branch.attackFactor))
            polDef = f(polDef * f(branch.defenseFactor))
            dmgProv = f(dmgProv * f(branch.siegeFactor))
            // 五部专属战场被动
            switch branch {
            case .guardCorps:
                // 护驾死战：京畿或本土核心作战防御再 +12%
                if let cap = Rebellion.capitalProvince(r, nation),
                   let pObj = p,
                   (pObj.id.asString == cap || pObj.neighbors.asArray.contains { $0.asString == cap }) {
                    polDef = f(polDef * f(1.12))
                }
            case .garrison:
                // 深沟高垒：本土守御防御再 +10%
                if !attacking && p != nil { polDef = f(polDef * f(1.10)) }
            case .vanguard:
                // 疾袭冲阵：主动出击进攻再 +6%
                if attacking { polAtk = f(polAtk * f(1.06)) }
            case .siege:
                // 重炮破城：对高防要塞围城破防再 +15%
                if attacking && provinceDefense >= 2 { dmgProv = f(dmgProv * f(1.15)) }
            case .field:
                break
            }
            if let grp = Regimes.armyGroup(r, armyId: aid), grp.totalBonusPct > 0 {
                // 野战主力「中坚会战」在集团军内再享 +4% 协同放大
                let extra = branch == .field ? 4 : 0
                let gf = f(1.0 + Double(grp.totalBonusPct + extra) / 100.0)
                polAtk = f(polAtk * gf)
                polDef = f(polDef * gf)
            }
            if let wg = Regimes.warGodAura(r, nationId: nation) {
                let atkPct = wg.tier.attackPct + wg.skill.attackPct
                let defPct = wg.tier.defensePct + wg.skill.defensePct
                let sgePct = wg.tier.siegePct + wg.skill.siegePct
                if atkPct > 0 { polAtk = f(polAtk * f(1.0 + atkPct / 100.0)) }
                if defPct > 0 { polDef = f(polDef * f(1.0 + defPct / 100.0)) }
                if sgePct > 0 { dmgProv = f(dmgProv * f(1.0 + sgePct / 100.0)) }
            }
            if let cultDoc = CultureDoctrines.forNation(r, nation), cultDoc.siegeBonus != 0 {
                dmgProv = f(dmgProv * f(1.0 + cultDoc.siegeBonus / 100.0))
            }
            // v16.6.0 两栖抢滩登陆罚值与量化舰炮岸轰火力支援（按主力舰队规模/重舰占比与海域制海权平滑缩放，0~1.0）
            var offshorePower = 0.0
            if attacking, let bridge = Armies.bridge {
                let rec = r.armyPositions.records[aid]
                if !rec.isNull, rec.nodes.length > 0 {
                    let tr = bridge.travel(rec)
                    if !tr.nodes.isEmpty {
                        let pt = bridge.graph.location(tr).point
                        offshorePower = MaritimeWarfare.navalSupportPower(r, nation: nation, at: (pt.x, pt.y))
                    }
                }
            }
            if !r.regimes.landingDays.isNull, (r.regimes.landingDays[aid].optionalNumber ?? 0) > 0, attacking {
                // 海港功能①：无港强行抢滩承受 −45% 登陆罚值（0.55）；满编主力舰队岸轰掩护可压降至 −8%（0.92）并附加 +35% 破城轰击
                let landingMul = 0.55 + offshorePower * 0.37
                polAtk = f(polAtk * f(landingMul))
                if offshorePower > 0.05 { dmgProv = f(dmgProv * f(1.0 + offshorePower * 0.35)) }
            } else if offshorePower > 0.05, attacking, let pObj = p, let sea = Naval.sea,
                      sea.ports.contains(where: { $0.provinceId == pObj.id.asString }) {
                polAtk = f(polAtk * f(1.0 + offshorePower * 0.18))
                dmgProv = f(dmgProv * f(1.0 + offshorePower * 0.35))
            }
            var factors = BattleFactors.Local()
            // 海港功能②：海外补给线遭敌舰封锁或无港孤悬切断：攻防各降 16%
            if !r.regimes.seaSupplyCut.isNull, r.regimes.seaSupplyCut[aid].isTruthy {
                factors.seaSupply = f(0.84)
                polAtk = f(polAtk * factors.seaSupply)
                polDef = f(polDef * factors.seaSupply)
            }
            // v39.0.9 真实大河强渡进攻折损（大江 ≥3 级河 −22%、支流 −14%，工程军科最高缓解 +12%）
            if attacking, let land, (land.hasMajorRiver.isTruthy || (p?.hasRiver.isTruthy == true)) {
                let ord = land.riverOrder.safeOptionalInt ?? (land.hasMajorRiver.isTruthy ? 3 : 2)
                let basePen = ord >= 3 ? 0.22 : 0.14
                let milLvlNow = WorldDepth.techLevel(r, nation: nation, branch: .military)
                let engMit = min(0.12, Double(max(0, milLvlNow - 2)) * 0.025)
                let riverMul = max(0.76, 1.0 - max(0.04, basePen - engMit))
                factors.river = f(riverMul)
                polAtk = f(polAtk * factors.river)
            }
            // v14.0.0/v25.0.0/v39.0.9 跨军团复用单次 SupplyContext + WorldSoA，并按合围断供阶段递增战力折损（−15% → −40%）
            var supply = sharedSupply ?? ArmyTactics.SupplyContext(r, soa: soa, space: Armies.space(r))
            defer { sharedSupply = supply }
            let encDaysNow = !r.regimes.encircledDays.isNull ? (r.regimes.encircledDays[aid].safeOptionalInt ?? 0) : 0
            if encDaysNow > 0 || ArmyTactics.isEncircled(r, army: a, provinceIndex: index, ctx: &supply) {
                let stage = CombatWidth.encirclementStage(days: max(1, encDaysNow))
                let encMul: Double = stage >= 4 ? 0.60 : (stage == 3 ? 0.70 : (stage == 2 ? 0.78 : 0.85))
                factors.isolation = f(encMul)
                polAtk = f(polAtk * factors.isolation)
                polDef = f(polDef * factors.isolation)
            }
            // 真实士气杠杆：高昂士气（≥80）激发至高 +12% 突击锐气；士气崩塌（<35）导致至多 −25% 战力溃散
            let rawMorale = a.morale.optionalNumber ?? 80.0
            let moraleVal = max(0.0, min(100.0, rawMorale.isFinite ? rawMorale : 80.0))
            if moraleVal >= 80.0 {
                let mf = f(1.0 + ((moraleVal - 80.0) / 20.0) * 0.12)
                polAtk = f(polAtk * mf)
            } else if moraleVal < 35.0 {
                let mf = f(0.75 + (moraleVal / 35.0) * 0.25)
                polAtk = f(polAtk * mf)
                polDef = f(polDef * mf)
            }
            // 天时天气联动：暴雪（-14%）与暴雨洪涝（-12%）显著迟滞进攻锋芒
            if let pObj = p, let dis = Regimes.disasterAt(r, pObj.id.asString), attacking {
                if dis == "snow" { polAtk = f(polAtk * f(0.86)) }
                else if dis == "flood" || dis == "storm" { polAtk = f(polAtk * f(0.88)) }
            }
            // v4.2.2 陆军完全体：战阵、战场军令、四阶老兵勋阶、陆海补给状态、军备科技与良马战略特产真实接入攻防与破城公式
            let form = ArmyTactics.formation(r, armyId: aid)
            let fldOrder = ArmyTactics.fieldOrder(r, armyId: aid)
            let vet = ArmyTactics.veterancyInfo(r, armyId: aid, nationId: nation)
            let sup = ArmyTactics.supplyStatus(r, army: a, provinceIndex: index, ctx: &supply, includeReason: false)
            let role = UnitKinds.byKey[unitKey]?.role
            var formAtk = form.attackFactor
            if form == .wedge && (role == .cavalry || role == .heavy || role == .horseArcher) { formAtk += 0.06 }
            polAtk = f(polAtk * f(formAtk))
            polDef = f(polDef * f(form.defenseFactor * fldOrder.defenseFactor))
            dmgProv = f(dmgProv * f(form.siegeFactor))
            if vet.combatPct > 0 {
                let vf = f(1.0 + Double(vet.combatPct) / 100.0)
                polAtk = f(polAtk * vf)
                polDef = f(polDef * vf)
            }
            if sup.state != .full {
                let sf = f(sup.state.combatFactor)
                factors.supply = sf
                factors.supplyCut = sup.state == .cut
                polAtk = f(polAtk * sf)
                polDef = f(polDef * sf)
            }
            observe?(factors)
            let milLvl = WorldDepth.techLevel(r, nation: nation, branch: .military)
            if milLvl > 1 {
                let tf = f(1.0 + Double(milLvl - 1) * 0.05)
                polAtk = f(polAtk * tf)
                polDef = f(polDef * tf)
                dmgProv = f(dmgProv * f(1.0 + Double(milLvl - 1) * 0.06))
            }
            // v16.10.0 时代重炮与机械化要塞破防加成（火器/一战/二战/现代攻打高防要塞享真实炮火破垒增效）
            if attacking && provinceDefense >= 2.0 {
                let fortBreach = WorldDepth.eraArtilleryFortBreach(r, attacker: nation, provinceDefense: provinceDefense)
                if fortBreach > 1.001 { dmgProv = f(dmgProv * f(fortBreach)) }
            }
            // 战略特产「良马」(索引 3) 额外强化骑兵系进攻 +15%
            if (role == .cavalry || role == .heavy || role == .horseArcher), Trade.holdings(r, nation)[3, default: 0] > 0 {
                polAtk = f(polAtk * f(1.15))
            }
            // v11.0.0 单军团直属历史名将 + 军事学说攻城加成真实施效（不再全国平均化！）
            let activeDoc = MilitaryDoctrines.doctrine(r, nationId: nation)
            if activeDoc.siegeBonusPct != 0 {
                dmgProv = f(dmgProv * f(max(0.70, 1.0 + activeDoc.siegeBonusPct / 100.0)))
            }
            if let armyCmd = MilitaryDoctrines.commander(r, armyId: aid) {
                let milDelta = Double(armyCmd.military - 72) * 0.0085
                let cmdMul = f(max(0.85, min(1.38, 1.0 + milDelta)))
                let offMul = f(max(0.88, min(1.28, 1.0 + milDelta * 0.7)))
                polAtk = f(polAtk * (attacking ? cmdMul : offMul))
                polDef = f(polDef * (attacking ? offMul : cmdMul))
                if armyCmd.tacticTag.contains("闪电") || armyCmd.tacticTag.contains("突破") {
                    if attacking { polAtk = f(polAtk * f(1.08)); dmgProv = f(dmgProv * f(1.12)) }
                } else if armyCmd.tacticTag.contains("防") || armyCmd.tacticTag.contains("天炉") || armyCmd.tacticTag.contains("坚守") {
                    if !attacking { polDef = f(polDef * f(1.10)) }
                }
            } else if let cmd = Regimes.activeCommander(r, nation: nation, enemy: enemy) {
                if cmd.combatBonusPct != 0 {
                    let cf = f(max(0.60, 1.0 + Double(cmd.combatBonusPct) / 100.0))
                    polAtk = f(polAtk * cf)
                    polDef = f(polDef * cf)
                }
                if cmd.siegeBonusPct != 0 {
                    let sf = f(max(0.70, 1.0 + Double(cmd.siegeBonusPct) / 100.0))
                    dmgProv = f(dmgProv * sf)
                }
            }
            // v17.1.0 真实二战/现代制空权战场密接支援与战争支持度韧性（结合山地/密林隐蔽折减）
            if let enemyId = enemy, !enemyId.isEmpty {
                let eraNow = HistoricalEra.current(r)
                if eraNow.isModernAirEra {
                    let terrainKey = isMountain ? "mountain" : (p?.terrain.optionalString ?? "plain")
                    let globalAirMul = NuclearWarfare.airSuperiorityBonus(r, attacker: nation, victim: enemyId, terrain: terrainKey)
                    let localAirMul = p.map { AirForceKernel.localAirSuperiorityBonus(r, nationId: nation, enemyId: enemyId, at: $0, terrain: terrainKey) } ?? 1.0
                    let rawAirMul = (abs(localAirMul - 1.0) > 0.005) ? (globalAirMul * 0.45 + localAirMul * 0.55) : globalAirMul
                    let clampedAir = max(0.82, min(1.28, rawAirMul.isFinite ? rawAirMul : 1.0))
                    if attacking {
                        polAtk = f(polAtk * f(clampedAir))
                        if clampedAir > 1.02 {
                            dmgProv = f(dmgProv * f(min(1.20, 1.0 + (clampedAir - 1.0) * 0.65)))
                        }
                    } else if clampedAir < 0.98 {
                        // 丧失制空权时防线同样受敌机俯冲压制
                        polDef = f(polDef * f(max(0.88, clampedAir)))
                    }
                }
                let ws = NuclearWarfare.warSupport(r, nationId: nation)
                if ws >= 78.0 {
                    polDef = f(polDef * f(1.06))
                } else if ws <= 22.0 {
                    polAtk = f(polAtk * f(0.92))
                    polDef = f(polDef * f(0.92))
                }
            }
            // v18.1.0 十二维国家精神实装接入：进攻/防御/破城倍率 + 敌方城防抵抗韧性（如 1931 东北不抵抗令导致城防速溃、全民族抗战显著强化守城韧性）
            let mySpirit = NationalSpirits.aggregate(r, nationId: nation)
            if mySpirit.attackPct != 0 {
                polAtk = f(polAtk * f(max(0.40, 1.0 + mySpirit.attackPct / 100.0)))
            }
            if mySpirit.defensePct != 0 {
                polDef = f(polDef * f(max(0.35, 1.0 + mySpirit.defensePct / 100.0)))
            }
            if !attacking && p != nil && mySpirit.garrisonDefensePct != 0 {
                polDef = f(polDef * f(max(0.45, 1.0 + mySpirit.garrisonDefensePct / 100.0)))
            }
            if mySpirit.siegeMult != 1.0 {
                dmgProv = f(dmgProv * f(mySpirit.siegeMult))
            }
            if attacking, let enemyId = enemy, !enemyId.isEmpty {
                let enemySpirit = NationalSpirits.aggregate(r, nationId: enemyId)
                if enemySpirit.fortResistMult != 1.0 {
                    dmgProv = f(dmgProv / f(max(0.32, enemySpirit.fortResistMult)))
                }
                if enemySpirit.garrisonDefensePct != 0 {
                    dmgProv = f(dmgProv / f(max(0.45, 1.0 + enemySpirit.garrisonDefensePct / 100.0)))
                }
            }
            if let pObj = p, let index, r.occupation.sieges.length > 0,
               (relief ?? SiegeGarrisonEngine.reliefColumns(r, soa: supply.soa))[aid] == index {
                let reliefMod = SiegeGarrisonEngine.reliefBattleCombatMultiplier(
                    r,
                    provinceId: pObj.fieldString("id"),
                    provinceController: pObj.fieldString("controller"),
                    armyNation: nation
                )
                if reliefMod.attackMult != 1.0 { polAtk = f(polAtk * f(reliefMod.attackMult)) }
                if reliefMod.defenseMult != 1.0 { polDef = f(polDef * f(reliefMod.defenseMult)) }
            }
            // 数值安全夹紧：杜绝极端多层 Buff 叠加产生 NaN / Inf 或零战力异常
            polAtk = f(max(0.25, min(6.0, polAtk.isFinite ? polAtk : 1.0)))
            polDef = f(max(0.25, min(6.0, polDef.isFinite ? polDef : 1.0)))
            dmgProv = f(max(0.10, min(14.0, dmgProv.isFinite ? dmgProv : 1.0)))
            dmgArmy = f(max(0.10, min(12.0, dmgArmy.isFinite ? dmgArmy : 1.0)))
        }
        let input = Efficiency.Input(unit: r.units[a.id.asString].asString, command: snapshot.command.asString, official: official, base: base.base.asNumber, destiny: state.destiny.asNumber,
                                     leaderModifier: r.combatPersonnel.nations[nation].leader.modifier.asNumber, provinceDefense: provinceDefense, coreDefense: coreDefense,
                                     politicalAttack: polAtk, politicalDefense: polDef, goldBattleModifier: r.finance.nations[nation].goldBattleModifier.asNumber,
                                     attacking: attacking, sameNation: p != nil && !attacking, protruding: index.map { protruding(r, $0, soa: soa) } ?? false,
                                     wellTrained: traits.contains("WellTrained"), homelandDefense: traits.contains("HomelandDefense"), conqueror: traits.contains("Conqueror"),
                                     biomes: biomes, mountain: isMountain)
        let multiplier = p.map { attacking && (soa?.isAtWar(nation, $0.controller.asString) ?? (Wars.relation(r, nation, $0.controller.asString)?.status.asString == "war")) && blockaded(r, $0) ? 2 : 1 } ?? 1
        return MilitaryState.Combat(input: input, damageToArmy: dmgArmy, damageToProvince: dmgProv, multiplier: multiplier)
    }
    static func unitSpeed(_ key: String) -> Double { unitSpeeds[key] ?? 1 }
}

extension MilitaryState.Combat {
    public init(input: Efficiency.Input, damageToArmy: Double, damageToProvince: Double, multiplier: Int) {
        self.input = input; self.damageToArmy = damageToArmy; self.damageToProvince = damageToProvince; self.multiplier = multiplier
    }
}
