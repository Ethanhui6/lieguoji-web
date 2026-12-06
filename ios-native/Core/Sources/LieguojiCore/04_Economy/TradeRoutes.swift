import Foundation

/// v38.0.9：实体海陆商路、战略海峡通行税与战时破交袭扰引擎。
/// - 将抽象的「特产贸易比例」升级为具象的陆路商道（丝路/内陆商队）与远洋海运航线；
/// - 航线穿越 18 大战略海峡时，和平控制国可按航线货值征收海峡通行税（马六甲、直布罗陀、苏伊士、博斯普鲁斯、台湾海峡、对马海峡等成为真实经济咽喉）；
/// - 敌国执行「破交袭扰（raid）」或「封锁敌港（blockade）」的舰队会实质截断海上商路并掠获 35% 破交战利品！
public enum TradeRoutes {

    public enum RouteKind: String, Codable, Sendable {
        case land = "land"
        case sea = "sea"

        public var label: String {
            self == .sea ? "远洋海路" : "陆上商道"
        }
    }

    public struct PhysicalRoute: Sendable, Equatable {
        public let id: String
        public let fromNationId: String
        public let toNationId: String
        public let fromNationName: String
        public let toNationName: String
        public let kind: RouteKind
        public let originName: String
        public let destinationName: String
        public let goods: [String]
        public let grossValue: Double
        public let straitTollsPaid: Double
        public let raidedLoss: Double
        public let netValue: Double
        public let transitStraits: [String]
        public let statusLabel: String
    }

    public struct NationTradeNetwork: Sendable, Equatable {
        public let nationId: String
        public let routes: [PhysicalRoute]
        public let landRouteIncome: Double
        public let seaRouteIncome: Double
        public let straitTollIncome: Double
        public let raidingPrizeIncome: Double
        public let raidedLoss: Double
        public let activeSeaRoutes: Int
        public let activeLandRoutes: Int

        public var netMonthlyTradeGold: Double {
            max(0, landRouteIncome + seaRouteIncome + straitTollIncome + raidingPrizeIncome)
        }
    }

    public struct WorldTradeSnapshot: Sendable {
        public let day: Int
        public let networks: [String: NationTradeNetwork]
        public let routes: [PhysicalRoute]
    }

    private final class CacheBox: @unchecked Sendable {
        private let lock = NSLock()
        private var runId: ObjectIdentifier?
        private var day: Int = -1
        private var sig: Int = -1
        private var snapshot: WorldTradeSnapshot?

        func get(runId: ObjectIdentifier, day: Int, sig: Int) -> WorldTradeSnapshot? {
            lock.lock(); defer { lock.unlock() }
            if self.runId == runId && self.day == day && self.sig == sig { return snapshot }
            return nil
        }

        func set(runId: ObjectIdentifier, day: Int, sig: Int, snapshot: WorldTradeSnapshot) {
            lock.lock()
            self.runId = runId
            self.day = day
            self.sig = sig
            self.snapshot = snapshot
            lock.unlock()
        }

        func clear() {
            lock.lock()
            runId = nil
            day = -1
            sig = -1
            snapshot = nil
            lock.unlock()
        }
    }

    private static let cache = CacheBox()

    public static func clearCache() {
        cache.clear()
    }

    /// 评估当前世界的完整实体海陆商路网、海峡过路费与战时舰队破交战果（确定性、按日缓存）。
    public static func evaluate(_ r: JS) -> WorldTradeSnapshot {
        let day = Int(r.world.day.optionalNumber ?? 0)
        let fleets = Naval.fleets(r)
        let nations = r.world.nations.asArray
        let sig = nations.count &* 97 &+ fleets.count &* 31 &+ r.world.statecraft.relations.length
        let rid = ObjectIdentifier(r)
        if let hit = cache.get(runId: rid, day: day, sig: sig) {
            return hit
        }

        let maritime = MaritimeTerritory.evaluate(r)
        let provinces = r.world.provinces.asArray

        // 1. 预建国家名、首府/主港坐标、邻国集合、交战表与各州特产
        var nationName = [String: String]()
        var nationLandCount = [String: Int]()
        var provOwner = [String: String]()
        var provByNation = [String: [JS]]()
        var nationGoods = [String: Set<Int>]()
        let customSpec = (!r.regimes.isNull && !r.regimes.specialty.isNull) ? r.regimes.specialty : JS.null
        let terrProvs = r.terrainContext.isNull ? JS.null : r.terrainContext.provinces

        for n in nations {
            nationName[n.id.asString] = n.name.optionalString ?? n.id.asString
        }
        for p in provinces {
            let pid = p.id.asString
            let own = p.controller.optionalString ?? ""
            guard !own.isEmpty else { continue }
            provOwner[pid] = own
            nationLandCount[own, default: 0] += 1
            provByNation[own, default: []].append(p)
            let g = Trade.ofFast(provinceId: pid, customSpec: customSpec, terrProvs: terrProvs)
            nationGoods[own, default: []].insert(g)
        }

        // 各国贸易枢纽点（优先沿海港口州，否则都城/首州）
        var hubPoint = [String: (name: String, x: Double, y: Double, isPort: Bool)]()
        var portProvinces = Set<String>()
        if let sea = Naval.sea {
            for pt in sea.ports { portProvinces.insert(pt.provinceId) }
        }
        for (nid, list) in provByNation {
            guard !list.isEmpty else { continue }
            let portPick = list.first(where: { portProvinces.contains($0.id.asString) })
            let pick = portPick ?? list[0]
            hubPoint[nid] = (
                name: pick.name.optionalString ?? (nationName[nid] ?? nid),
                x: pick.center.x.optionalNumber ?? 500,
                y: pick.center.y.optionalNumber ?? 300,
                isPort: portPick != nil
            )
        }

        // 交战关系与陆上邻国
        var warEnemies = [String: Set<String>]()
        for rel in r.world.statecraft.relations.asArray where rel.status.optionalString == "war" {
            let a = rel.a.asString, b = rel.b.asString
            warEnemies[a, default: []].insert(b)
            warEnemies[b, default: []].insert(a)
        }
        var landNeighbors = [String: Set<String>]()
        for p in provinces {
            guard let own = provOwner[p.id.asString], !own.isEmpty else { continue }
            for nb in p.neighbors.asArray {
                if let o = provOwner[nb.asString], !o.isEmpty, o != own {
                    landNeighbors[own, default: []].insert(o)
                }
            }
        }

        // 统计各国破交/封锁舰队实力
        var raiderPower = [String: Double]()
        for fl in fleets where fl.status.asString != "lost" && fl.ships.asInt > 0 {
            let nid = fl.nationId.asString
            let meta = MaritimeWarfare.fleetMeta(r, fleet: fl)
            if meta.mission == .raid || meta.mission == .blockade {
                let mult = meta.mission == .raid ? 1.35 : 1.05
                raiderPower[nid, default: 0] += Double(fl.ships.asInt) * mult * (1.0 + meta.gunboatShare * 0.45)
            }
        }

        // 筛选全球最具活力的商贸海港强国（供跨海远洋商路配对）
        let livingIds = nations.map(\.id.asString).filter { (nationLandCount[$0] ?? 0) > 0 }.sorted()
        let majorMaritimeIds = livingIds
            .filter { (maritime.nations[$0]?.unblockedPorts ?? 0) > 0 || (hubPoint[$0]?.isPort ?? false) }
            .sorted { a, b in
                let pa = (maritime.nations[a]?.unblockedPorts ?? 0) * 3 + (nationLandCount[a] ?? 0)
                let pb = (maritime.nations[b]?.unblockedPorts ?? 0) * 3 + (nationLandCount[b] ?? 0)
                return pa != pb ? pa > pb : a < b
            }

        let era = HistoricalEra.current(r)
        let eraTradeScale: Double
        switch era {
        case .antiquity: eraTradeScale = 0.85
        case .medieval: eraTradeScale = 1.00
        case .gunpowder: eraTradeScale = 1.25
        case .ww1: eraTradeScale = 1.45
        case .ww2: eraTradeScale = 1.55
        case .modern: eraTradeScale = 1.85
        }

        // 2. 为每对互不交战的贸易伙伴构建实体陆路或海运商线（无向去重，每国最多 5 条主商路）
        var pairSeen = Set<String>()
        var nationRoutes = [String: [PhysicalRoute]]()
        var allRoutes = [PhysicalRoute]()
        var landIncome = [String: Double]()
        var seaIncome = [String: Double]()
        var tollIncome = [String: Double]()
        var raidIncome = [String: Double]()
        var raidLoss = [String: Double]()

        func pointToSegmentDist(_ px: Double, _ py: Double, _ ax: Double, _ ay: Double, _ bx: Double, _ by: Double) -> Double {
            let vx = bx - ax, vy = by - ay
            let lenSq = vx * vx + vy * vy
            if lenSq <= 1e-6 { return hypot(px - ax, py - ay) }
            let t = max(0.0, min(1.0, ((px - ax) * vx + (py - ay) * vy) / lenSq))
            return hypot(px - (ax + t * vx), py - (ay + t * vy))
        }

        for a in livingIds {
            guard let hubA = hubPoint[a] else { continue }
            let foesA = warEnemies[a] ?? []
            var candidates = [String]()
            // 优先陆邻与盟约国
            for nb in (landNeighbors[a] ?? []).sorted() where !foesA.contains(nb) {
                candidates.append(nb)
            }
            // 若本国有海港，追加前 4 个不交战的海外港口强国建立远洋商路
            if hubA.isPort || (maritime.nations[a]?.unblockedPorts ?? 0) > 0 {
                var addedSea = 0
                for b in majorMaritimeIds where b != a && !foesA.contains(b) && !candidates.contains(b) {
                    candidates.append(b)
                    addedSea += 1
                    if addedSea >= 4 { break }
                }
            }

            for b in candidates.prefix(6) {
                let lo = min(a, b), hi = max(a, b)
                let pairKey = "\(lo)|\(hi)"
                guard pairSeen.insert(pairKey).inserted else { continue }
                guard let hubB = hubPoint[b] else { continue }
                if (nationRoutes[a]?.count ?? 0) >= 5 && (nationRoutes[b]?.count ?? 0) >= 5 { continue }

                let isLandNeighbor = landNeighbors[a]?.contains(b) ?? false
                let bothHavePorts = (hubA.isPort || (maritime.nations[a]?.totalPorts ?? 0) > 0)
                    && (hubB.isPort || (maritime.nations[b]?.totalPorts ?? 0) > 0)
                let kind: RouteKind = (!isLandNeighbor && bothHavePorts) ? .sea : (bothHavePorts && hypot(hubA.x - hubB.x, hubA.y - hubB.y) > 160 ? .sea : .land)

                // 计算互补特产货值
                let goodsA = nationGoods[a] ?? []
                let goodsB = nationGoods[b] ?? []
                let diffAB = goodsA.subtracting(goodsB)
                let diffBA = goodsB.subtracting(goodsA)
                let combinedDiff = diffAB.union(diffBA).sorted()
                var goodWeight = 1.6
                var goodNames = [String]()
                for gIdx in combinedDiff.prefix(4) where Trade.profiles.indices.contains(gIdx) {
                    goodWeight += Trade.profiles[gIdx].weight
                    goodNames.append(Trade.profiles[gIdx].name)
                }
                if goodNames.isEmpty { goodNames = ["百货互市"] }

                let sizeBonus = min(2.4, 0.75 + Double((nationLandCount[a] ?? 1) + (nationLandCount[b] ?? 1)) * 0.045)
                let hasTreaty = DiplomacyDeep.hasTreaty(r, a, b, kind: "trade")
                let treatyMult = hasTreaty ? 1.32 : 1.0
                let seaPremium = (kind == .sea) ? 1.35 : 1.0
                let gross = (goodWeight * 6.5 * sizeBonus * treatyMult * seaPremium * eraTradeScale).rounded()

                // 检测航线穿越的战略海峡及通行税/敌国封锁
                var crossedStraits = [String]()
                var straitTolls = 0.0
                var straitEnemyBlock = false
                if kind == .sea {
                    for st in maritime.straits {
                        let d = pointToSegmentDist(st.x, st.y, hubA.x, hubA.y, hubB.x, hubB.y)
                        if d <= 95.0 {
                            crossedStraits.append(st.name)
                            if let ctrl = st.controllerId, ctrl != a, ctrl != b {
                                if (warEnemies[a]?.contains(ctrl) ?? false) || (warEnemies[b]?.contains(ctrl) ?? false) {
                                    straitEnemyBlock = true
                                } else {
                                    let toll = (gross * st.tollRate).rounded()
                                    straitTolls += toll
                                    tollIncome[ctrl, default: 0] += toll
                                }
                            } else if st.blockaded {
                                straitEnemyBlock = true
                            }
                        }
                    }
                }

                // 战时海上破交袭扰与港口封锁折损
                var raided = 0.0
                var status = "畅通"
                if kind == .sea {
                    let blkA = Double(maritime.nations[a]?.blockadedPct ?? 0) / 100.0
                    let blkB = Double(maritime.nations[b]?.blockadedPct ?? 0) / 100.0
                    let portBlk = max(blkA, blkB)

                    // 收集两端国家所有交战敌方的破交舰队
                    let hostileSet = (warEnemies[a] ?? []).union(warEnemies[b] ?? [])
                    var totalRaider = 0.0
                    var topRaider: String?
                    var topRaiderPow = 0.0
                    for foe in hostileSet {
                        let pwr = raiderPower[foe] ?? 0
                        if pwr > 0 {
                            totalRaider += pwr
                            if pwr > topRaiderPow { topRaiderPow = pwr; topRaider = foe }
                        }
                    }
                    let escortControl = Double((maritime.nations[a]?.seaControlPct ?? 50) + (maritime.nations[b]?.seaControlPct ?? 50)) / 200.0
                    let raidRatio = totalRaider > 0 ? min(0.75, (totalRaider / max(8.0, totalRaider + escortControl * 24.0)) * 0.82) : 0
                    let totalDisrupt = min(0.92, max(straitEnemyBlock ? 0.85 : 0.0, max(portBlk * 0.78, raidRatio)))

                    if totalDisrupt > 0.05 {
                        raided = (gross * totalDisrupt).rounded()
                        raidLoss[a, default: 0] += raided * 0.5
                        raidLoss[b, default: 0] += raided * 0.5
                        if let raider = topRaider {
                            // 破交舰队劫获被截断贸易额的 35% 充实己方军费
                            raidIncome[raider, default: 0] += (raided * 0.35).rounded()
                        }
                        status = totalDisrupt >= 0.70 ? "封锁断航" : "破交袭扰"
                    } else if straitTolls > 0 {
                        status = "海峡课税"
                    }
                }

                let net = max(0, gross - straitTolls - raided)
                let route = PhysicalRoute(
                    id: pairKey,
                    fromNationId: a,
                    toNationId: b,
                    fromNationName: nationName[a] ?? a,
                    toNationName: nationName[b] ?? b,
                    kind: kind,
                    originName: hubA.name,
                    destinationName: hubB.name,
                    goods: goodNames,
                    grossValue: gross,
                    straitTollsPaid: straitTolls,
                    raidedLoss: raided,
                    netValue: net,
                    transitStraits: crossedStraits,
                    statusLabel: status
                )
                allRoutes.append(route)
                nationRoutes[a, default: []].append(route)
                nationRoutes[b, default: []].append(route)
                let shareEach = net * 0.52
                if kind == .sea {
                    seaIncome[a, default: 0] += shareEach
                    seaIncome[b, default: 0] += shareEach
                } else {
                    landIncome[a, default: 0] += shareEach
                    landIncome[b, default: 0] += shareEach
                }
            }
        }

        // 3. 汇总各国网络视图
        var networks = [String: NationTradeNetwork]()
        networks.reserveCapacity(nations.count)
        for n in nations {
            let nid = n.id.asString
            let list = (nationRoutes[nid] ?? []).sorted { $0.netValue != $1.netValue ? $0.netValue > $1.netValue : $0.id < $1.id }
            let seaCnt = list.filter { $0.kind == .sea }.count
            let landCnt = list.filter { $0.kind == .land }.count
            networks[nid] = NationTradeNetwork(
                nationId: nid,
                routes: list,
                landRouteIncome: (landIncome[nid] ?? 0).rounded(),
                seaRouteIncome: (seaIncome[nid] ?? 0).rounded(),
                straitTollIncome: (tollIncome[nid] ?? 0).rounded(),
                raidingPrizeIncome: (raidIncome[nid] ?? 0).rounded(),
                raidedLoss: (raidLoss[nid] ?? 0).rounded(),
                activeSeaRoutes: seaCnt,
                activeLandRoutes: landCnt
            )
        }

        let snap = WorldTradeSnapshot(day: day, networks: networks, routes: allRoutes)
        cache.set(runId: rid, day: day, sig: sig, snapshot: snap)
        return snap
    }
}
