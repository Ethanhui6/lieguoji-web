import Foundation

/// The last verified land approach to a province's first city. The simulation
/// still uses its exact map point. The client picks the matching model entrance.
public enum CityGate: UInt8, Codable, Sendable {
    case north = 1, east, south, west
}

/// 界面所需的推演状态（每步一份）。本机推演时引擎直接把它交给界面，不再经过 JSON；
/// 远程计算时按同名字段编码为 JSON 传输（与旧版字段一致，新旧客户端都能读）。
public struct GameState: Codable, Equatable, Sendable {
    public struct Date: Codable, Equatable, Sendable { public let year: Int; public let month: Int; public let day: Int }
    public struct Nation: Codable, Equatable, Sendable {
        /// Identity (Swift engine): states founded in play extend the opening map's legend.
        public var id: String? = nil; public var name: String? = nil; public var color: String? = nil; public var line: String? = nil
        public var capital: Int? = nil; public var culture: String? = nil; public var polity: String? = nil; public var religion: String? = nil
        public let provinces: Int; public let cities: Int; public let population: Int; public let grain: Double; public let troops: Int; public let gold: Double; public let destiny: Double
        public let enemies: [Int]; public let alive: Bool
        /// v12.0.0 国家装备科技、工业产值、制空权、军事学说与综合国力（让代差在地图与面板处处可见）
        public var milTech: Int? = nil
        public var navTech: Int? = nil
        public var ic: Int? = nil
        public var airPower: Int? = nil
        public var doctrine: String? = nil
        public var compositePower: Double? = nil
    }
    public struct Army: Codable, Equatable, Identifiable, Sendable {
        public let id: String; public let name: String; public let nation: Int; public var troops: Int; public let unit: String; public let status: String; public let travel: String
        public let province: Int; public var supplies: Int; public var morale: Int; public let x: Float; public let y: Float; public let manual: Bool
        public let destination: Int?; public let mission: String?
        /// Moving refers to destination, arrived to province. No gate for old
        /// snapshots, waypoints, hostile objectives or unverified journeys.
        public var cityGate: CityGate? = nil
        /// 玩家关注保留编制，和手动接管相互独立。旧存档缺省视为未关注。
        public var watched: Bool? = nil
        public var reorganizing: Bool? = nil
        /// 军机调度: attacking, supporting (relieving home) or guarding; nil when the army has no war post.
        public var duty: String? = nil
        /// 帅旗: "general" or "ruler" (御驾亲征), the commander's mark and name; nil for other armies.
        public var banner: String? = nil; public var bannerMark: String? = nil; public var commander: String? = nil
        /// 行军路线地形说明与预计抵达天数（正在行军时生成，供军队详情页展示）。
        public var routeNote: String? = nil
        /// Source-backed task explanation, separate from the changing travel estimate.
        public var dispatchNote: String? = nil
        public var full: Int? = nil
        /// 军队职能分部（guard/field/garrison/vanguard/siege）、分部称号与职责、所属集团军、诸兵构成与协同、战神加持摘要。
        public var branch: String? = nil
        public var branchLabel: String? = nil
        public var branchNote: String? = nil
        public var armyGroup: String? = nil
        public var groupBonus: Int? = nil
        public var groupComposition: String? = nil
        public var groupSynergy: String? = nil
        public var warGodAura: String? = nil
        /// 跨海登船运兵状态、两栖抢滩登陆剩余天数与海外补给被封锁标志。
        public var embarked: Bool? = nil
        public var landingDays: Int? = nil
        public var seaSupplyCut: Bool? = nil
        /// v4.2.2 陆军完全体：战阵、战场军令、四阶老兵勋阶、陆海补给状态与补给来源州。
        public var formation: String? = nil
        public var fieldOrder: String? = nil
        public var veterancy: Int? = nil
        public var veterancyLabel: String? = nil
        public var supplyState: String? = nil
        public var supplyOriginProvince: Int? = nil
        /// v5.0 统帅实效：当前执掌野战的主将头衔、武略、特质与真实战场攻防加成百分比。
        public var commanderRole: String? = nil
        public var commanderMilitary: Int? = nil
        public var commanderBonusPct: Int? = nil
        public var commanderTraits: [String]? = nil
        /// v5.2.1 合围断道标志（敌境无友邻陆路且无可用海港，攻防 −22%、耗粮加倍）。
        public var encircled: Bool? = nil
        /// v8.0.0 将领专属战术标签（如「闪电战·装甲穿插」「天炉战法」「大纵深·钳形合围」）。
        public var tacticTag: String? = nil
        /// v12.0.0 军团装备代次（1…6 阶）与有效综合战力（兵力×装备代差×工业×空优×兵种系数，供地图交锋条与详情页直显）。
        public var equipTier: Int? = nil
        public var effectivePower: Double? = nil
        /// v16.4.0 航路参数化本地 120Hz 自主行军合同：
        /// 服务端只在启程/改道时下发一次前方固定折点 `pathPoints`（地图坐标平铺 `[x0,y0,...]`）+ 真实行军速度 `pathSpeed`（地图单位/模拟日）+ 稳定路线指纹 `pathHash`；
        /// 客户端本地沿固定折线 120Hz 丝滑自主推进，彻底告别联网一帧一帧传坐标导致的急停顿挫，同时将行军期移动流量降 ≥80%！
        public var pathHash: UInt32? = nil
        public var pathSpeed: Float? = nil
        public var pathPoints: [Float]? = nil
        /// v39.1.9 AI 战术调试可视化元数据（仅调试开关开启或本机 App 模式按需展示：当前 FSM 状态、目标坐标、连线类型与将领才能）。
        public var aiStateLabel: String? = nil
        public var aiTargetX: Float? = nil
        public var aiTargetY: Float? = nil
        public var aiLineKind: Int? = nil
        public var aiTalent: Int? = nil
        /// Only recent, confirmed land contacts. Absent on old snapshots.
        public var battleFactors: [BattleFactors]? = nil
    }
    /// A fleet at its actual sea point (open-sea worlds) and its naval command.
    /// Actual fleet stores consumed at day settlement. Old senders omit the slip.
    public struct RationSlip: Codable, Equatable, Sendable {
        public let day: Int
        public let portID: String?
        public let portGrain: Double
        public let crewUsed: Double
        public let crewDue: Int
        public let passageID: String?
        public let passengerDue: Int
        public let passengerPaid: Int
    }

    public struct Fleet: Codable, Equatable, Identifiable, Sendable {
        public let id: String; public let name: String; public let nation: Int; public let ships: Int; public let crew: Int; public let food: Int; public let hull: Double
        public let status: String; public let travel: String; public let x: Float; public let y: Float; public let decision: String; public let reason: String; public let port: Int; public let manual: Bool; public let patrol: Bool
        public var watched: Bool? = nil
        public var escorting: Bool? = nil
        public var blockading: Bool? = nil
        public var mission: String? = nil
        public var heavy: Int? = nil
        public var light: Int? = nil
        public var gunboats: Int? = nil
        public var admiral: String? = nil
        public var admiralBonus: Int? = nil
        public var admiralSkill: String? = nil
        public var admiralSkillLabel: String? = nil
        public var admiralSkillNote: String? = nil
        public var experience: Int? = nil
        public var rations: RationSlip? = nil
        public var repairActive: Bool? = nil
        public var dockLevel: Int? = nil
        /// v16.4.0 舰队航路参数化同步字段（与陆军完全一致，实现 120Hz 海上自主航行预测）。
        public var pathHash: UInt32? = nil
        public var pathSpeed: Float? = nil
        public var pathPoints: [Float]? = nil
        /// v39.1.9 海军 AI 战术调试元数据（角色 战/守/运、当前状态、目标坐标、连线类型与军事才能）。
        public var aiStateLabel: String? = nil
        public var aiTargetX: Float? = nil
        public var aiTargetY: Float? = nil
        public var aiLineKind: Int? = nil
        public var aiTalent: Int? = nil
        public var aiRoleTag: String? = nil
    }
    /// Unique unavailable water cells include moorings and inbound reservations.
    /// Only observed stationary fleets appear in berthed. Old frames have no traffic.
    public struct PortTraffic: Codable, Equatable, Sendable {
        public var day: Int
        public var used: Int
        public var capacity: Int
        public var queue: [String]
        public var berthed: [String]
        public var lastArrivalDay: Int?
        public var lastDepartureDay: Int?
        public var blockedReason: String?
    }

    /// A harbour port: its land owner, current occupier and control value.
    public struct Port: Codable, Equatable, Sendable {
        public let province: Int; public let x: Float; public let y: Float; public let owner: Int; public let occupier: Int; public let value: Double
        public var blockaded: Bool? = nil
        public var shipyardLevel: Int? = nil
        /// 本机及 JSON 帧可携带实际等待原因。旧存档和精简流仍可依据军团位置判断。
        public var landingStatus: String? = nil
        public var id: String? = nil
        public var traffic: PortTraffic? = nil
        public init(province: Int, x: Float, y: Float, owner: Int, occupier: Int, value: Double, blockaded: Bool? = nil, shipyardLevel: Int? = nil) {
            self.province = province; self.x = x; self.y = y; self.owner = owner; self.occupier = occupier; self.value = value; self.blockaded = blockaded; self.shipyardLevel = shipyardLevel
        }
    }
    public struct Participant: Codable, Equatable, Sendable { public let nation: Int; public let side: Int }
    public struct Claim: Codable, Equatable, Sendable { public let province: Int; public let nation: Int }
    public struct War: Codable, Equatable, Identifiable, Sendable {
        public let id: Int; public let attacker: Int; public let defender: Int; public let casusBelli: String; public let goal: String; public let startDay: Int; public let participants: [Participant]
        public var claims: [Claim]? = nil
    }
    public struct Siege: Codable, Equatable, Sendable {
        public let province: Int
        public let nation: Int // The city controller, not the besieger.
        public let progress: Double
        /// Local snapshots know who is attacking. Older and compact remote
        /// frames can omit this value. Their controller alone cannot identify a war.
        public var attacker: Int? = nil
    }
    public struct Event: Codable, Equatable, Hashable, Sendable { public let day: Int; public let text: String; public let kind: String; public var province: Int? = nil }
    public let day: Int
    public let date: Date
    public var owners: [Int]
    /// v11 疆域差量对 `[provinceIdx, ownerIdx, ...]`：推流精简帧仅在变化州郡数较少时下发，`owners` 留空以省 65%–80% 流量。
    public var ownersDelta: [Int]? = nil
    public let labels: [WorldMeta.LabelBox]?
    public var nations: [Nation]
    public var armies: [Army]
    public var fleets: [Fleet]? = nil
    /// Fresh per frame, separate from roster caches and static port snapshots.
    /// Absent on old senders and binary streams without a passage extension.
    public struct Passage: Codable, Equatable, Sendable {
        // B09.4 航次簿。缺失的历史信息保持缺失，不能借用现役舰船的状态。
        public struct Entry: Codable, Equatable, Sendable {
            public let stage: String
            public let reason: String?
            public var tick: Int? = nil
            public var fleetId: String? = nil
            public var fleetName: String? = nil
            public var portId: String? = nil
            public var portProvince: Int? = nil
        }
        public var recordedArmyName: String? = nil
        public var lastTick: Int? { history.last(where: { $0.tick != nil })?.tick }
        public var ledgerKey: String {
            if let id, !id.isEmpty { return "voyage/" + id }
            return "legacy/" + armyId
        }
        public func involves(fleet id: String) -> Bool {
            guard !id.isEmpty, self.id?.isEmpty == false else { return false }
            return fleetId == id || history.contains { $0.fleetId == id }
        }
        public func involves(port id: String) -> Bool {
            guard !id.isEmpty, self.id?.isEmpty == false else { return false }
            return originPortId == id || destinationPortId == id || history.contains { $0.portId == id }
        }
        public let id: String?
        public let armyId: String
        public let stage: String
        public let reason: String?
        public let history: [Entry]
        public var originPortId: String?
        public var destinationPortId: String?
        public var originProvince: Int?
        public var plannedProvince: Int?
        public var fleetId: String?
        public var capacity: Int?
        public var loaded: Bool? = nil
    }
    public var passages: [Passage]? = nil
    /// Sunk fleets being rebuilt at their docks (造舰), with the months left.
    public struct Yard: Codable, Equatable, Sendable { public let name: String; public let nation: Int; public let months: Double }
    public var yards: [Yard]? = nil
    public var ports: [Port]? = nil
    /// 要塞: provinces whose city defence is level three or more.
    public var forts: [Int]? = nil
    /// 圣地: each faith's holy province.
    public struct Holy: Codable, Equatable, Sendable { public let religion: String; public let province: Int }
    public var holy: [Holy]? = nil
    /// 已建成天下奇观所在州索引（地图上绘制金顶古阁印记）。
    public var wonders: [Int]? = nil
    /// 已发掘四海古迹所在州索引（地图上绘制古铜青玉星碑）。
    public var ruins: [Int]? = nil
    /// 活跃天时与灾异区域（暴雪/大旱/洪涝/瘟疫/丰年）：驱动地图 GPU 地表效果与大气粒子。
    public struct WeatherZone: Codable, Equatable, Sendable {
        public let province: Int; public let kind: String
        public init(province: Int, kind: String) { self.province = province; self.kind = kind }
    }
    public var weatherZones: [WeatherZone]? = nil
    /// v38.5.5：近现代实体机场航程与预警雷达覆盖快照（驱动地图空军航程圈与雷达扫频渲染；古代自动为 nil）。
    public struct AirbaseOverlay: Codable, Equatable, Sendable {
        public let province: Int
        public let nation: Int
        public let level: Int
        public let radar: Int
        public let aircraft: Int
        public let range: Double
        public let superiority: Double
        public init(province: Int, nation: Int, level: Int, radar: Int, aircraft: Int, range: Double, superiority: Double) {
            self.province = province; self.nation = nation; self.level = level; self.radar = radar
            self.aircraft = aircraft; self.range = range; self.superiority = superiority
        }
    }
    /// v38.5.5：活跃空军出击航线（0=制空拦截，1=近距支援/战术轰炸，2=战略轰炸；驱动地图 GPU 机群掠飞与防空爆闪）。
    public struct AirSortieOverlay: Codable, Equatable, Sendable {
        public let from: Int
        public let to: Int
        public let nation: Int
        public let kind: Int
        public let intensity: Double
        public init(from: Int, to: Int, nation: Int, kind: Int, intensity: Double) {
            self.from = from; self.to = to; self.nation = nation; self.kind = kind; self.intensity = intensity
        }
    }
    public var airbases: [AirbaseOverlay]? = nil
    public var airSorties: [AirSortieOverlay]? = nil
    public let wars: [War]
    public let sieges: [Siege]
    /// Armies in contact (indices into armies), where the battle animation plays.
    public var contacts: [[Int]]? = nil
    /// Province battle arrows: source, target, attacker, defender, start x y, control x y, end x y.
    public var arrows: [[Double]]? = nil
    /// A naval contact keeps its original midpoint, nations, strengths and
    /// endpoints. Columns 10 and 11 optionally identify forces in this frame.
    public var seaBattles: [[Double]]? = nil

    /// One tally per location and pair of nations. A fleet fighting two
    /// opponents on that front contributes its strength only once.
    public struct SeaBattleStrength: Sendable {
        public private(set) var left = 0
        public private(set) var right = 0
        private var counted = Set<Int>()

        public init() {}

        public mutating func add(_ row: [Double]) {
            guard row.count >= 6, let first = Int(exactly: row[4]), let second = Int(exactly: row[5]),
                  first > 0, second > 0 else { return }
            var a = first, b = second
            // Legacy frames have no identity. Equal coordinates or strength
            // alone cannot distinguish two ships from the same ship twice.
            if row.count >= 12, let i = Int(exactly: row[10]), let j = Int(exactly: row[11]),
               i >= 0, j >= 0, i != j {
                if !counted.insert(i).inserted { a = 0 }
                if !counted.insert(j).inserted { b = 0 }
            }
            if row[2] > row[3] { swap(&a, &b) }
            left += min(Int.max - left, a)
            right += min(Int.max - right, b)
        }
    }

    /// A single marker on the map and a single entry under 水师. The slot
    /// numbers from NativeView are valid only in the frame that produced them.
    public struct NavalFront: Identifiable, Sendable {
        public let id: String
        public let first: Int
        public let second: Int
        public private(set) var x = 0.0, y = 0.0
        public private(set) var count = 0
        public private(set) var strength = SeaBattleStrength()
        public private(set) var ends: (Double, Double, Double, Double)?
        private var numbered = Set<Slots>()
        private var matches = Set<Engagement>()
        private var legacy = Set<[Double]>()
        private struct Slots: Hashable, Sendable { let left, right: Int }
        private enum Force: Hashable, Sendable { case army(String), fleet(String) }
        private struct Engagement: Hashable, Sendable { let left, right: Force }

        private init(id: String, first: Int, second: Int) {
            self.id = id
            self.first = first
            self.second = second
        }

        // Match the endpoint too. A merged roster can have a different order
        // from the sender, even when two neighbouring ships share a nation.
        private static func resolve(_ slot: Int, nation: Int, x: Double, y: Double, in state: GameState) -> Force? {
            guard slot >= 0 else { return nil }
            if slot < state.armies.count {
                let a = state.armies[slot]
                guard a.nation == nation, !a.id.isEmpty, a.troops > 0, a.status != "destroyed",
                      a.x == Float(x), a.y == Float(y) else { return nil }
                return .army(a.id)
            }
            let index = slot - state.armies.count
            guard let fleets = state.fleets, fleets.indices.contains(index) else { return nil }
            let f = fleets[index]
            guard f.nation == nation, !f.id.isEmpty, f.ships > 0, f.status != "lost",
                  f.x == Float(x), f.y == Float(y) else { return nil }
            return .fleet(f.id)
        }

        private mutating func add(_ row: [Double], reversed: Bool, state: GameState) {
            let ax = reversed ? 8 : 6, bx = reversed ? 6 : 8
            if row.count >= 12 {
                guard let a = Int(exactly: row[reversed ? 11 : 10]),
                      let b = Int(exactly: row[reversed ? 10 : 11]),
                      a >= 0, b >= 0, a != b,
                      numbered.insert(Slots(left: a, right: b)).inserted else { return }
                if let l = Self.resolve(a, nation: first, x: row[ax], y: row[ax + 1], in: state),
                   let r = Self.resolve(b, nation: second, x: row[bx], y: row[bx + 1], in: state) {
                    matches.insert(Engagement(left: l, right: r))
                }
            } else {
                // Old saves have no roster slots. Count the recorded strengths
                // as supplied and only allow a jump to an unchanged record.
                legacy.insert(row)
            }
            count += 1
            x += (row[0] - x) / Double(count)
            y += (row[1] - y) / Double(count)
            guard first >= 0 else { return }
            if row.count >= 10 && ends == nil {
                ends = (row[ax], row[ax + 1], row[bx], row[bx + 1])
            }
            strength.add(row)
        }

        public static func read(in state: GameState) -> [Self] {
            guard let rows = state.seaBattles, !rows.isEmpty else { return [] }
            var groups = [String: Self]()
            for row in rows {
                guard row.count >= 2, row.prefix(12).allSatisfy(\.isFinite),
                      let tx = Int(exactly: (row[0] / 6).rounded(.towardZero)),
                      let ty = Int(exactly: (row[1] / 6).rounded(.towardZero)) else { continue }
                var key = "s\(tx):\(ty)"
                var a = -1, b = -1
                if row.count >= 4 {
                    guard let na = Int(exactly: row[2]), let nb = Int(exactly: row[3]),
                          na != nb, state.nations.indices.contains(na), state.nations.indices.contains(nb) else { continue }
                    a = na
                    b = nb
                    key += ":\(min(a, b)):\(max(a, b))"
                }
                groups[key, default: Self(id: key, first: min(a,b), second: max(a,b))]
                    .add(row, reversed: a > b, state: state)
            }
            return groups.values.filter { $0.count > 0 }.sorted { $0.id < $1.id }
        }

        public var canWatch: Bool { !matches.isEmpty || !legacy.isEmpty }

        /// Follow a moving pair even across a sector line. A new encounter at
        /// yesterday's position is never enough to identify today's target.
        public func live(in state: GameState) -> Self? {
            var found: Self?
            for front in Self.read(in: state) where first == front.first && second == front.second {
                guard !matches.isDisjoint(with: front.matches)
                        || (id == front.id && !legacy.isDisjoint(with: front.legacy)) else { continue }
                if found != nil { return nil } // front split in two, let the player choose again
                found = front
            }
            return found
        }
    }

    public var events: [Event]

    /// 纪年 (custom): an era name and a shift of the year, display only.
    public var era: String? = nil
    public var yearOffset: Int? = nil
    /// v6.0.0 全球紧张度、历史时代与核打击摘要字段（HOI4 时代机制）。
    public var worldTension: Int? = nil
    public var historicalEra: String? = nil
    public var lastNukeProvince: Int? = nil
    public var lastNukeDay: Int? = nil
    /// v8.0.0 历史剧本推演路线（"historical" 史实路线 / "sandbox" 架空路线）与待批阅历史事件弹窗。
    public var historicalRoute: String? = nil
    public var pendingHistoricalEvent: HistoricalEvents.PendingModal? = nil
    /// v14 LGB2 军团差量推流标志：为 true 时 `armies` 仅携带变动军团，客户端按 ID 合并并移除 `removedArmyIds`。
    public var armyDeltaMode: Bool? = nil
    public var removedArmyIds: [String]? = nil
    /// v38.9.9 军团离场原因环形记录（combat / merged / disbanded / sunk / starved / annexed / rebel / nuke）：
    /// 彻底杜绝军团合编、遣散、断粮或沉船时无提示凭空消失或误播战死爆炸。
    public struct ArmyRemoval: Codable, Equatable, Sendable {
        public let id: String
        public let name: String
        public let nation: Int
        public let unit: String
        public let province: Int
        public let day: Int
        public let reason: String
        public var targetName: String? = nil
        public var targetId: String? = nil
        public var strength: Int? = nil
        public init(id: String, name: String, nation: Int, unit: String, province: Int, day: Int, reason: String, targetName: String? = nil, targetId: String? = nil, strength: Int? = nil) {
            self.strength = strength
            self.id = id; self.name = name; self.nation = nation; self.unit = unit
            self.province = province; self.day = day; self.reason = reason; self.targetName = targetName; self.targetId = targetId
        }
    }
    public var removedArmies: [ArmyRemoval]? = nil
    /// Optional UI evidence. Missing on older and compact network frames. Never a source of orders or losses.
    public var battleNotices: [BattleNotice]? = nil
    /// Persistent, bounded transfer events. Units keep their original identity
    /// and count. A terminal event is included only for a former recipient.
    public var mergeHistory: [ArmyRemoval]? = nil
    public var mergeArchiveThroughDay: Int? = nil
    /// v17 LGB2 舰队差量推流标志：为 true 时 `fleets` 仅携带变动舰队，客户端按 ID 合并并移除 `removedFleetIds`。
    public var fleetDeltaMode: Bool? = nil
    public var removedFleetIds: [String]? = nil
    public var displayYear: Int { date.year + (yearOffset ?? 0) }
    /// 纯净日期文本（永远只显示时间，绝不混入地图名或剧本标题）。
    public var pureDateText: String {
        let y = displayYear
        if y <= 0 {
            let bce = y < 0 ? -y : 1
            return "公元前\(bce)年\(date.month)月\(date.day)日"
        }
        return "\(y)年\(date.month)月\(date.day)日"
    }
    public var dateText: String {
        let y = displayYear
        if let rawEra = era?.trimmingCharacters(in: .whitespacesAndNewlines), !rawEra.isEmpty {
            let mapTitleTokens = [
                "二战", "一战", "冷战", "战国", "三国", "盛唐", "宋金", "拿破仑", "日本战国",
                "欧洲", "亚太", "全球", "世界", "法兰西第一帝国", "风云", "欧陆", "太平洋", "华夏", "列岛"
            ]
            let looksLikeMapName = mapTitleTokens.contains(where: { rawEra.contains($0) })
            if !looksLikeMapName {
                if y <= 0 {
                    let bce = y < 0 ? -y : 1
                    return "\(rawEra)（前\(bce)年）\(date.month)月\(date.day)日"
                }
                if rawEra.hasSuffix("年") || rawEra.hasSuffix("载") { return "\(rawEra)（\(y)年）\(date.month)月\(date.day)日" }
                return "\(rawEra)\(y)年\(date.month)月\(date.day)日"
            }
        }
        return pureDateText
    }
    public var shortDate: String {
        let y = displayYear
        if y <= 0 {
            let bce = y < 0 ? -y : 1
            return "前\(bce)年\(date.month)月"
        }
        return "\(y)年\(date.month)月"
    }
    public func atWar(_ a: Int, _ b: Int) -> Bool { nations.indices.contains(a) && nations[a].enemies.contains(b) }
}
