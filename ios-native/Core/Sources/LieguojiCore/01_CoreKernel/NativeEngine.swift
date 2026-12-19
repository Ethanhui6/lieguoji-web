import Foundation

/// The Swift engine of a running world: the web run (JSValue model) and its static geometry
/// (src/native-bridge/native-statics.ts), advanced by `Session`. Saves hold the run and the
/// statics, so a world reloads without replaying its journal.
public final class NativeEngine {
    public static let saveFormat = "lieguoji-native-game-2"
    public static let compactMagic: [UInt8] = [0x4C, 0x47, 0x43, 0x32] // "LGC2"
    public static let staticsMagic: [UInt8] = [0x4C, 0x47, 0x53, 0x54] // "LGST"
    public private(set) var run: JS
    /// The original province battle arrows (presentation state, kept between days).
    let battleArrows = BattleArrows()
    private(set) var statics: JS
    /// v14.0.0：已解码静态几何缓存对象（RAM LRU 跨 open 零重复解码 TravelGraph / restJSON / labelGrid！）。
    public final class DecodedStatics: @unchecked Sendable {
        public let graph: TravelGraph
        public let statics: JS
        public let labelGrid: (cellsX: Int, points: [Double], cells: [Int])?
        public init(graph: TravelGraph, statics: JS, labelGrid: (cellsX: Int, points: [Double], cells: [Int])?) {
            self.graph = graph; self.statics = statics; self.labelGrid = labelGrid
        }
    }
    /// v13.0.0：直接持有的二进制行军图（避免 LGC2 编解码再绕道 48 MB Base64 JSON）。
    var travelGraph: TravelGraph?
    /// Built on the first manual deployment. Travel indices differ from the visible map's cell IDs.
    var deploymentCells: [[Int32]]?
    /// v38.7.5：进程内直传的已解码地图对象（跳过 `adopt` 阶段 8–24MB JSON/Base64 往返）。
    public var directMap: WorldMap?
    /// v38.8.0：复用单实例 `JSONEncoder`，消除每帧 `state()` 重复构造编码器开销。
    let stateJSONEncoder = JSONEncoder()
    private var cachedStaticsHash: String?
    /// v25.0.0：LZ4 压缩态静态几何块缓存（云端 LGST v2 / 本机含图 LGST v3，仅 ~4–5MB RAM，将自动存盘耗时直降 80%+ 且零 66MB JSON 峰值！）。
    private var cachedComputeStaticsCompressed: (data: Data, isCompressed: Bool)?
    private var cachedFullStaticsRaw: Data?
    private var cachedFullStaticsCompressed: (data: Data, isCompressed: Bool)?
    private var cachedFullStaticsFnv64: UInt64?
    private var cachedStaticsRestJSON: Data?
    private var cachedStaticsMapJSON: Data?
    /// 同一游戏日复用国力与科技，不把上一日结算带入下一日或跨存档。
    var nationTechCache: (key: Int, rows: [String: (milTech: Int, navTech: Int, ic: Int, airPower: Int, doctrine: String, compositePower: Double, quality: Double, techSig: UInt64)])?
    /// 统帅、政体按日取值，静止军团仍按实际展示内容复用。
    var nationDisplayCache: (key: Int, rows: [String: (culture: String?, polity: String?, styleId: String, isRepublican: Bool, warGodText: String?, activeCmd: Regimes.ActiveCommander?, dispSig: UInt64)], branchLabels: [String: String])?
    /// 路线几何与速度分开，载入新世界时连同地图一起失效。
    var pathContractCache = RouteGeometryCache()
    // 同一路段内也会推进。完整行程含 offset、起止点及路径，nodes 在 Swift 中按写时复制共享。
    struct RouteNoteKey: Equatable {
        let travel: ArmyTravel
        let baseSpeed, unitSpeed, secondsPerTick: Double
        let retreating: Bool
    }
    var routeNoteCache: [String: MarchEstimate] = [:]
    var viewCityCache: (count: Int, cityIndex: [String: Int], cityProvIdx: ContiguousArray<Int32>)?
    var viewScProvCache: (count: Int, scProvIdx: ContiguousArray<Int32>)?
    var viewPortCache: (count: Int, firstId: String, byId: [String: Naval.Port])?
    /// v25.0.0 / v28.0.0 / v29.0.0 / v30.0.0：驻防静止军团视图静态键（按国真实内容指纹 `nationViewSig` 取代 3/5 日周期键，命中率由 ~53% 跃升至 ~98%+！）+ 数值增量修补缓存项。
    struct ArmyViewStaticKey: Equatable {
        let cell: Int
        let packedStatic: UInt64
        let nationViewSig: UInt64
        let nationIdx: Int
        let landDays: Int
        let cmdPersonId: Int
        let cmdMilitary: Int
        let grpBonus: Int
        let name: String
        let status: String
        let travelStatus: String
        let unitKey: String
        let orderDec: String
        let autoReason: String
        let reviewDays: Int
        let missionStr: String
        let branchStr: String
        let formation: String
        let fieldOrder: String
        let bannerKind: String
        let bannerName: String
        let cmdName: String
        let grpName: String
        let grpComp: String
    }
    struct ArmyViewCacheEntry {
        // 旧行程释放后地址可以被新行程复用。弱引用不持有旧路线，同时能区分同一地址的两条记录。
        weak var travelRecord: JS?
        let key: ArmyViewStaticKey
        var row: GameState.Army
        let point: (Double, Double)
        let unitPow: Double
        let nationQual: Double
        var rawSupplyLow: Bool
    }
    var armyViewCache: [String: ArmyViewCacheEntry] = [:]
    /// The statics' label grid as arrays (NativeView.labels; v14.0.0 同时保存 cellsX 以支持 LGST v2 二进制 labelGrid).
    var labelGridCache: (cellsX: Int, points: [Double], cells: [Int])?
    /// v38.9.2：惰性 Base64 编码缓冲——建图首帧阶段不生成 24MB+ Base64 字符串，仅在存盘/重算气候/读取 `mapJSON` 时按需物化。
    private var deferredMapBinary: Data?
    private var deferredMapMeta: JS?
    private var hasMapData: Bool { !statics.map.isNull || (deferredMapBinary != nil && deferredMapMeta != nil) }
    private func materializeStaticsMapIfNeeded() {
        guard statics.map.isNull, let bin = deferredMapBinary, let meta = deferredMapMeta else { return }
        let obj = JS.object()
        obj.bin = JS(bin.base64EncodedString())
        obj.meta = meta
        statics.map = obj
        deferredMapBinary = nil
        deferredMapMeta = nil
    }
    func attachBuiltMap(
        directMap: WorldMap?,
        labelGrid: (cellsX: Int, points: [Double], cells: [Int])?,
        rawMapBinary: Data?,
        rawMapMeta: JS?
    ) {
        self.directMap = directMap
        if let map = directMap, let graph = travelGraph {
            self.directMap?.cityRoads = graph.cityRoads(for: map, scale: run.scale.asNumber)
        }
        if let labelGrid { self.labelGridCache = labelGrid }
        if let rawMapBinary, let rawMapMeta, statics.map.isNull {
            self.deferredMapBinary = rawMapBinary
            self.deferredMapMeta = rawMapMeta
        }
        invalidateStaticsCache()
    }

    private func invalidateStaticsCache() {
        self.cachedStaticsHash = nil
        self.cachedComputeStaticsCompressed = nil
        self.cachedFullStaticsRaw = nil
        self.cachedFullStaticsCompressed = nil
        self.cachedFullStaticsFnv64 = nil
        self.cachedStaticsRestJSON = nil
        self.cachedStaticsMapJSON = nil
    }
    /// v15.0.0：按国家增量缓存国名框与曲线中轴线（疆域易主时仅重算发生边界变化的 1–2 国，消除 60 国全图 BFS 重算！）。
    var nationLabelCache: (fit: Bool, cellsCount: Int, byGroup: [Int: (sig: UInt64, boxes: [JS])])?
    /// v26.0.0：引擎级无锁国界线色缓存（消除 gameState 每帧 60 次全局 NSLock 加解锁）。
    var engineLineColorCache: [String: String] = [:]
    /// 同盟图：每个同盟用过的墨色序号（只供显示，不入存档）。同一局里同盟颜色不因别的同盟解散或成立而改变。
    var allianceInk = [String: Int]()
    /// v38.5.7：省际宏观平滑样条寻路内核（按当前局懒建，亚 0.05ms 省际双向 A* + 绕堡阻力）。
    private var cachedMacroSpline: (provCount: Int, kernel: SplineMovementKernel)?

    public static func isCompactComputeFormat(_ data: Data) -> Bool {
        guard data.count >= 12 else { return false }
        let s = data.startIndex
        return data[s] == compactMagic[0] && data[s + 1] == compactMagic[1]
            && data[s + 2] == compactMagic[2] && data[s + 3] == compactMagic[3]
    }

    public static func isV4SaveFormat(_ data: Data) -> Bool {
        SaveFormatV4.isLGC4(data)
    }

    /// v38.5.7：获取或懒建当前局的省际宏观 `SplineMovementKernel`（仅 80–2,400 州级节点，比 120K 网格小 50–400 倍）。
    public func macroSplineKernel(soa preSoA: WorldSoA? = nil) -> SplineMovementKernel {
        let soa = preSoA ?? WorldSoA.shared(for: run)
        if let hit = cachedMacroSpline, hit.provCount == soa.provinceCount {
            return hit.kernel
        }
        let provs = run.world.provinces.asArray
        let pCount = min(provs.count, soa.provinceCount)
        var nodes = [SplineMovementKernel.NodeInput]()
        nodes.reserveCapacity(pCount)
        for pi in 0..<pCount {
            let p = provs[pi]
            let elev = p.elevation.optionalNumber ?? 35.0
            let isMtn = elev >= 70.0 || p.terrain.optionalString == "mountain"
            let tMult: Float = isMtn ? 0.58 : (elev >= 55.0 ? 0.78 : 1.0)
            nodes.append(.init(
                x: Float(p.center.x.asNumber),
                y: Float(p.center.y.asNumber),
                isSea: false,
                baseTerrainMult: tMult
            ))
        }
        var edges = [SplineMovementKernel.EdgeInput]()
        edges.reserveCapacity(pCount * 5)
        for pi in 0..<pCount {
            let start = Int(soa.adjOffsets[pi]), end = Int(soa.adjOffsets[pi + 1])
            let ax = nodes[pi].x, ay = nodes[pi].y
            let pRiver = provs[pi].hasRiver.isTruthy || (provs[pi].riverBonus.optionalNumber ?? 0) > 0
            for eIdx in start..<end {
                let nb = Int(soa.adjList[eIdx])
                guard nb > pi && nb < pCount else { continue }
                let bx = nodes[nb].x, by = nodes[nb].y
                let nRiver = provs[nb].hasRiver.isTruthy || (provs[nb].riverBonus.optionalNumber ?? 0) > 0
                edges.append(.init(
                    from: pi,
                    to: nb,
                    gateX: (ax + bx) * 0.5,
                    gateY: (ay + by) * 0.5,
                    hasMajorRiver: pRiver && nRiver,
                    isSeaCrossing: false
                ))
            }
        }
        let kernel = SplineMovementKernel(nodes: nodes, edges: edges)
        cachedMacroSpline = (pCount, kernel)
        return kernel
    }

    /// Catalogs shared by every world: native character traits, family naming by culture and the
    /// opening cultures (Resources/Catalog, Resources/World/cultures.json).
    public static func loadCatalogs(traits: Data, nobleCultures: Data, cultures: Data) throws {
        let t = try JS.parse(traits)
        People.loadTraits(t); Nobility.traitList = t.asArray
        Nobility.cultures = try JS.parse(nobleCultures)
        Founding.cultures = try JSONDecoder().decode([Opening.Culture].self, from: cultures)
    }

    /// `{run, statics}` from the web bridge (nativeWorld) or a save of this format (raw JSON or v16.9.0 `LGJ v3` LZ4 compressed), OR v13/v14 `LGC2` compact binary envelope.
    public init(
        world rawData: Data,
        requirePlayableMap: Bool = false,
        staticsResolver: ((String) -> Data?)? = nil,
        onStaticsDecoded: ((String, Data) -> Void)? = nil,
        decodedStaticsResolver: ((String) -> DecodedStatics?)? = nil,
        onStaticsParsed: ((String, DecodedStatics) -> Void)? = nil
    ) throws {
        let data = WireCodec.decompressIfNeeded(rawData)
        guard !data.isEmpty else { throw NativeEngineError.message("存档数据损坏或解压失败。") }
        var localV4: (hash: String, raw: Data)?
        if SaveFormatV4.isLGC4(data) {
            let parsed = try Self.decodeV4Envelope(
                data,
                staticsResolver: staticsResolver,
                onStaticsDecoded: onStaticsDecoded,
                decodedStaticsResolver: decodedStaticsResolver,
                onStaticsParsed: onStaticsParsed
            )
            self.run = parsed.run
            self.statics = parsed.statics
            self.travelGraph = parsed.graph
            self.labelGridCache = parsed.labelGrid
            self.cachedStaticsHash = parsed.hash.isEmpty ? nil : parsed.hash
            if requirePlayableMap, let raw = parsed.fullStaticsRaw, !parsed.hash.isEmpty {
                localV4 = (parsed.hash, raw)
            }
        } else if Self.isCompactComputeFormat(data) {
            let parsed = try Self.decodeCompactEnvelope(
                data,
                staticsResolver: staticsResolver,
                onStaticsDecoded: onStaticsDecoded,
                decodedStaticsResolver: decodedStaticsResolver,
                onStaticsParsed: onStaticsParsed
            )
            self.run = parsed.run
            self.statics = parsed.statics
            self.travelGraph = parsed.graph
            self.labelGridCache = parsed.labelGrid
            self.cachedStaticsHash = parsed.hash.isEmpty ? nil : parsed.hash
            self.cachedFullStaticsCompressed = parsed.fullStaticsCompressed
        } else {
            let o = try JS.parse(data)
            if !o.format.isNull && o.format.asString != Self.saveFormat { throw NativeEngineError.message("这不是列国纪存档。") }
            run = o.run; statics = o.statics
        }
        try Self.validateRun(run)
        if requirePlayableMap {
            // The compute-only envelope can legitimately omit the display map.
            // A local resume needs to decode it before changing global bindings.
            guard let base64 = statics.map.bin.optionalString, !base64.isEmpty,
                  let bytes = Data(base64Encoded: base64) else {
                throw NativeEngineError.message("存档缺少可用地图，请选用带地图的完整存档。")
            }
            do {
                let metadata = try JSONDecoder().decode(WorldMeta.self, from: statics.map.meta.jsonData())
                directMap = try WorldMap(binary: bytes, meta: metadata)
            } catch {
                throw NativeEngineError.message("存档的地图或州郡资料损坏，未切换世界。")
            }
        }
        BattleNoticeJournal.restore(run)
        try install()
        // The first local autosave must verify the external bytes. Preserve
        // the exact decoded LGST v3, including its original JSON encoding.
        // install() can upgrade pre-lake maps and invalidate the old key.
        if let localV4, localV4.hash == computeStaticsHash {
            cachedFullStaticsRaw = localV4.raw
        }
    }
    /// A run whose statics are already installed (module tests).
    init(run: JS) { self.run = run; statics = .object() }
    /// 纯 Swift 建好的新世界（NativeCreation.generate）。
    public convenience init(created world: NativeCreation.World) throws {
        try self.init(
            created: world.run,
            statics: world.statics,
            travelGraph: world.travelGraph,
            directMap: world.directWorldMap,
            labelGrid: world.labelGrid,
            rawMapBinary: world.rawMapBinary,
            rawMapMeta: world.rawMapMeta
        )
    }
    /// 建新世界：Swift 刚生成的整局与静态几何（NativeCreation）。
    init(
        created run: JS,
        statics: JS,
        travelGraph: TravelGraph? = nil,
        directMap: WorldMap? = nil,
        labelGrid: (cellsX: Int, points: [Double], cells: [Int])? = nil,
        rawMapBinary: Data? = nil,
        rawMapMeta: JS? = nil
    ) throws {
        self.run = run; self.statics = statics
        self.travelGraph = travelGraph
        self.directMap = directMap
        self.labelGridCache = labelGrid
        if statics.map.isNull, let rawMapBinary, let rawMapMeta {
            self.deferredMapBinary = rawMapBinary
            self.deferredMapMeta = rawMapMeta
        }
        try install()
    }
    /// v38.9.2：复用建世期已实例化的 `prebuiltEngine` 时，在主宿主 Actor 接管前重新绑定全局引擎表与行军图桥接。
    public func reinstallGlobals() throws {
        try install()
    }
    /// Missing bands identify a legacy map. A present but unreadable value
    /// cannot safely fall back while keeping the archive's terrain hash.
    private static func landformSource(_ statics: JS) throws -> String? {
        let key = statics.landformBandsV1
        if key.isNull { return nil }
        guard let source = key.optionalString else {
            throw NativeEngineError.message("存档的地形行军分级损坏，未切换世界。")
        }
        return source
    }

    func install() throws {
        var graph: TravelGraph
        if let g = travelGraph {
            graph = g
        } else {
            guard let bytes = Data(base64Encoded: statics.travel.asString) else { throw NativeEngineError.message("行军图数据损坏。") }
            graph = try TravelGraph(data: bytes)
        }
        var changed = try graph.installLandforms(Self.landformSource(statics))
        // Full local archives from before 445 carry a display map but no
        // collision mesh. Derive it without editing a decoded cache entry.
        // The next compute-only snapshot must carry exactly the same mesh.
        let lakeData = statics.lakeBarrierV1
        if !lakeData.isNull {
            guard let encoded = lakeData.optionalString, let scale = run.scale.optionalNumber,
                  scale.isFinite, scale > 0 else {
                throw NativeEngineError.message("存档的湖泊资料或地图比例损坏，未切换世界。")
            }
            if graph.lakeSource != encoded || graph.lakeScale != scale {
                let water = try LakeBarrier(encoded: encoded)
                graph.installLakes(water, scale: scale, source: encoded)
                changed = true
            }
        } else if let map = directMap, let scale = run.scale.optionalNumber, scale.isFinite, scale > 0 {
            let water = LakeBarrier(map)
            if let encoded = water.encoded {
                let local = JS.object()
                for (key, value) in statics.objectEntries { local[key] = value }
                local.lakeBarrierV1 = JS(encoded)
                statics = local
                graph.installLakes(water, scale: scale, source: encoded)
                changed = true
            }
        }
        // Finish all fallible decoding before touching the active world's global hooks.
        let diplomacy = Data(statics.diplomacy.json.utf8)
        let decodedDiplomacy = try JSONDecoder().decode(DiplomacyStatic.self, from: diplomacy)
        let navalFacts = statics.sea.isNull ? nil : Naval.Sea(statics.sea)
        if let navalFacts { graph.restrictLakeBoarding(navalFacts) }
        self.travelGraph = graph
        if changed {
            cachedStaticsHash = nil
            cachedComputeStaticsCompressed = nil
            cachedFullStaticsRaw = nil
            cachedFullStaticsCompressed = nil
            cachedFullStaticsFnv64 = nil
            cachedStaticsRestJSON = nil
        }
        if let map = directMap {
            directMap?.cityRoads = graph.cityRoads(for: map, scale: run.scale.asNumber)
        }
        UnitKinds.enabled = false
        DeclarationEngine.temper = nil; DeclarationEngine.pact = nil; DeclarationEngine.opinionBias = nil; DeclarationEngine.stance = nil; ArmyAutonomy.temper = nil
        deploymentCells = nil
        Armies.bridge = ForceBridge(graph: graph)
        Armies.homeCells = [:]; for (k, v) in statics.homeCells.objectEntries { Armies.homeCells[k] = v.asInt }
        CombatReader.borders = statics.borders.asArray.map { $0.asArray.map(\.asInt) }
        War26.ports = statics.seaPorts.asArray.map { ($0[0].asString, $0[1].asInt) }
        Session.engine = DeclarationEngine(statics: decodedDiplomacy)
        ArmyOrders.cache = nil
        Naval.sea = navalFacts; Naval.cellsCache = nil
        RunWindow.afterOccupation = nil
    }
    /// The world map (`{bin, meta}` of the bridge) the statics carry, as JSON.
    public var mapJSON: Data? {
        materializeStaticsMapIfNeeded()
        return statics.map.isNull ? nil : statics.map.jsonData(reserveCapacity: 1_048_576)
    }
    /// 重算气候：同一片陆地按新的气候重画生物群系、群系色与河流（网页 engine.ts reclimate）；国家与规则不动。
    /// 新地图写回静态几何（存档带新地图），返回 `{bin, meta}` JSON。
    public func reclimate(_ x: CreationMap.Inputs, precipitation: Double, temperatureOffset: Double, north: Double, south: Double) throws -> Data {
        materializeStaticsMapIfNeeded()
        guard !statics.map.isNull, let bin = Data(base64Encoded: statics.map.bin.asString) else { throw NativeEngineError.message("这局没有地图数据，无法重算气候。") }
        let meta = statics.map.meta
        let old = try WorldMap(binary: bin, meta: try JSONDecoder().decode(WorldMeta.self, from: meta.jsonData(reserveCapacity: 65_536)))
        Climate.precipitationInput = precipitation; Climate.temperatureOffset = temperatureOffset; Climate.north = north; Climate.south = south
        let built = CreationMap.build(x, run: run, elevations: old.elevation.map(Int.init), seed: meta.seed.optionalString ?? "", template: meta.template.optionalString ?? "")
        let map = JS.object(); map.bin = built.map.bin; map.meta = meta
        // A decoded archive may be shared by more than one open world.
        // Keep its original map and the existing lake and terrain data intact.
        let bytes = map.jsonData(reserveCapacity: 1_048_576)
        let local = JS.object()
        for (key, value) in statics.objectEntries { local[key] = value }
        local.map = map
        local.reclimatedMapHashV1 = JS(String(SaveFormatV4.fnv64(bytes), radix: 16))
        statics = local
        deferredMapBinary = nil
        deferredMapMeta = nil
        directMap = nil
        invalidateStaticsCache()
        cachedStaticsMapJSON = bytes
        return bytes
    }
    /// Whole days.
    public func advance(days: Int) {
        advance(days: days, yieldAfterDay: { false })
    }

    /// The engine owner polls only between complete days. A blocking event
    /// takes precedence, and a one-day or finished batch needs no poll.
    func advance(days: Int, yieldAfterDay: () -> Bool) {
        let count = max(1, days)
        // v13.0.0/v24.0.0：App 规则中大地图（≥100 州对齐 120 ticks/帧，120 的严格整除因子），
        // 本机与云端共享同一确定性步长，单日窗口/行军/寻路批次开销立降 50%+；非 App 金标准测试完全不受影响。
        if UnitKinds.enabled && !run.regimes.isNull && run.regimes.enabled.isTruthy && !run.frameLoop.isNull {
            let provs = run.world.provinces.length
            let targetTicks: Double = provs >= 100 ? 120 : (provs >= 60 ? 60 : (run.frameLoop.ticks.optionalNumber ?? 30))
            if run.frameLoop.ticks.optionalNumber != targetTicks {
                run.frameLoop.ticks = JS(targetTicks)
            }
        }
        for day in 0..<count {
            if HistoricalEvents.hasBlockingPendingEvent(run) { break }
            Session.advance(run, ticks: 120)
            Regimes.day(run)
            if HistoricalEvents.hasBlockingPendingEvent(run) { break }
            if day + 1 < count && yieldAfterDay() { break }
        }
    }
    public func save() -> Data {
        // 紧凑 LGC2 实例不含 Base64 statics.travel，保留地图时输出完整 LGST v3，云端无图实例输出 LGST v2
        if statics.travel.isNull && travelGraph != nil {
            return hasMapData ? saveFullCompact() : saveForCompute()
        }
        materializeStaticsMapIfNeeded()
        if statics.labelGrid.isNull, let lg = labelGridCache {
            statics.labelGrid = CreationMap.labelGridJS(from: lg)
        }
        let o = JS.object(); o.format = JS(Self.saveFormat); o.run = BattleNoticeJournal.archived(run); o.statics = statics
        return o.jsonData(reserveCapacity: 4_194_304)
    }

    /// v16.9.0/v25.0.0 极速缓存静态块本机压缩存档（`LGC2` + `LGST v3`）：
    /// - 首次保存将 `travelGraph` + `restJSON` + 二进制 `labelGrid` + `statics.map` 打包为 `LGST v3` 并仅压缩一次缓存（~4–5MB RAM）；
    /// - 后续每次自动存盘与暂停存盘仅序列化压缩 `run`（~1MB -> ~10ms），彻底告别 66MB 全量静态几何重复序列化与 LZ4 压缩卡顿；
    /// - `NativeEngine.init(world:)` 与 `replaceRun` 100% 透明兼容旧版 JSON / `LGJ v3` / `LGC2 v2` / `LGC2 v3`！
    public func saveCompressed() -> Data {
        if statics.travel.isNull && travelGraph != nil && !hasMapData {
            return saveForCompute()
        }
        #if canImport(ObjectiveC)
        return autoreleasepool {
            return saveFullCompact()
        }
        #else
        return saveFullCompact()
        #endif
    }

    /// v33.0.0 阶段 A3 离 Actor 异步压包快照：
    /// 在主引擎序列化 `run` 与（仅首次冷保存）`statics` 原始字节后即可立即释放 Actor，
    /// 将耗时的 LZ4 压缩与 `LGC2` 拼包放到 `.utility` 后台线程执行；输出与 `saveCompressed()` 逐字节完全一致。
    public struct CompactSaveSnapshot: Sendable {
        public let hashBytes: [UInt8]
        public let rawRun: Data
        public let cachedStatics: Data?
        public let cachedStaticsCompressed: Bool
        public let rawStatics: Data?
    }

    /// 捕获完整本地压缩存档（`LGC2` + `LGST v3`）所需原始字节；无地图的纯云端精简实例返回 `nil`。
    public func captureCompactSaveSnapshot() -> CompactSaveSnapshot? {
        if statics.travel.isNull && travelGraph != nil && !hasMapData {
            return nil
        }
        let hash = computeStaticsHash
        let hashBytes = Array(hash.utf8)
        let rawRun = BattleNoticeJournal.archived(run).jsonData(reserveCapacity: 1_048_576)
        if let hit = cachedFullStaticsCompressed {
            return CompactSaveSnapshot(
                hashBytes: hashBytes,
                rawRun: rawRun,
                cachedStatics: hit.data,
                cachedStaticsCompressed: hit.isCompressed,
                rawStatics: nil
            )
        }
        let rawStatics = cachedFullStaticsRaw ?? encodeStaticsBlob(includeMap: true)
        return CompactSaveSnapshot(
            hashBytes: hashBytes,
            rawRun: rawRun,
            cachedStatics: nil,
            cachedStaticsCompressed: false,
            rawStatics: rawStatics
        )
    }

    /// 纯值离 Actor 完成 LZ4 压缩与 `LGC2` 拼包（可在任意后台线程安全并发执行）。
    public static func finalizeCompactSave(_ snap: CompactSaveSnapshot) -> (archive: Data, freshStatics: (data: Data, isCompressed: Bool)?) {
        let compRun = WireCodec.compress(snap.rawRun)
        let runIsComp = WireCodec.isCompressed(compRun)
        let compStaticsData: Data
        let staticsIsComp: Bool
        let freshStatics: (data: Data, isCompressed: Bool)?
        if let cached = snap.cachedStatics {
            compStaticsData = cached
            staticsIsComp = snap.cachedStaticsCompressed
            freshStatics = nil
        } else {
            let comp = WireCodec.compress(snap.rawStatics ?? Data())
            let isComp = WireCodec.isCompressed(comp)
            compStaticsData = comp
            staticsIsComp = isComp
            freshStatics = (comp, isComp)
        }
        var flags: UInt8 = 0x01 // hasStatics
        if runIsComp { flags |= 0x02 }
        if staticsIsComp { flags |= 0x04 }

        var out = Data(capacity: 16 + snap.hashBytes.count + compRun.count + compStaticsData.count)
        out.append(contentsOf: Self.compactMagic)
        out.append(1) // version
        out.append(flags)
        Self.appendU16LE(&out, UInt16(min(65535, snap.hashBytes.count)))
        out.append(contentsOf: snap.hashBytes.prefix(65535))
        Self.appendU32LE(&out, UInt32(compRun.count))
        out.append(compRun)
        Self.appendU32LE(&out, UInt32(compStaticsData.count))
        out.append(compStaticsData)
        return (out, freshStatics)
    }

    /// 仅当静态几何指纹仍吻合（未中途 `reclimate`）时回填后台首帧压好的静态块缓存，供后续保存零成本复用。
    public func installCachedFullStaticsCompressed(data: Data, isCompressed: Bool, forHash hashBytes: [UInt8]) {
        guard cachedFullStaticsCompressed == nil else { return }
        guard Array(computeStaticsHash.utf8) == hashBytes else { return }
        cachedFullStaticsCompressed = (data, isCompressed)
        cachedFullStaticsFnv64 = nil
    }

    /// v38.5.7 `SaveFormatV4`（`LGC4`）增量异步存盘快照：
    /// 自动存档仅落盘压缩后的动态运行态（`< 400 KB`），静态几何 `LGST v3` 按 `staticsHash` 一次落盘终身复用；
    /// 手动导出（`embedStatics: true`）自动内嵌静态块保证单文件 `.lgj` 跨设备可携。
    public struct V4SaveSnapshot: Sendable {
        public let header: SaveFormatV4.SaveHeader
        public let rawRun: Data
        public let rawStaticsForDiskOrEmbed: Data?
        public let precompressedStatics: (data: Data, isCompressed: Bool, fnv64: UInt64)?
        public let embedStatics: Bool
    }

    public func captureV4SaveSnapshot(
        title: String = "",
        scenarioId: String = "",
        dateText: String = "",
        isAutosave: Bool = false,
        embedStatics: Bool = true,
        staticsAlreadyOnDisk: Bool = false
    ) -> V4SaveSnapshot? {
        if statics.travel.isNull && travelGraph != nil && !hasMapData {
            return nil
        }
        let hash = computeStaticsHash
        let rawRun = BattleNoticeJournal.archived(run).jsonData(reserveCapacity: 1_048_576)
        let worldId = run.world.custom.id.optionalString ?? run.id.optionalString ?? run.world.custom.seed.optionalString ?? hash
        let resolvedScenario = scenarioId.isEmpty ? (run.regimes.scenarioId.optionalString ?? "") : scenarioId
        let day = run.world.day.asInt
        let nCount = run.world.nations.asArray.reduce(0) { $0 + ($1.isEliminated.isTruthy ? 0 : 1) }
        let pCount = run.world.provinces.length
        let aCount = run.world.armies.asArray.reduce(0) { $0 + ($1.fieldNumber("troops") > 0 && $1.fieldString("status") != "destroyed" ? 1 : 0) }
        let fCount = run.navy.fleets.asArray.reduce(0) { $0 + ($1.ships.asInt > 0 && $1.status.asString != "lost" ? 1 : 0) }
        let header = SaveFormatV4.SaveHeader(
            worldId: worldId,
            title: title.isEmpty ? (resolvedScenario.isEmpty ? "架空世界" : resolvedScenario) : title,
            scenarioId: resolvedScenario,
            dateText: dateText.isEmpty ? "第 \(day) 日" : dateText,
            staticsHash: hash,
            day: day,
            nationCount: nCount,
            provinceCount: pCount,
            armyCount: aCount,
            fleetCount: fCount,
            isAutosave: isAutosave,
            hasEmbeddedStatics: embedStatics,
            hasThumbnail: false
        )
        let needStaticsBytes = embedStatics || !staticsAlreadyOnDisk
        var rawStatics: Data? = nil
        var preComp: (data: Data, isCompressed: Bool, fnv64: UInt64)? = nil
        if needStaticsBytes {
            if embedStatics {
                if let hit = cachedFullStaticsCompressed {
                    let sum: UInt64
                    if let cachedSum = cachedFullStaticsFnv64 {
                        sum = cachedSum
                    } else {
                        let dec = cachedFullStaticsRaw ?? (hit.isCompressed ? WireCodec.decompressIfNeeded(hit.data) : hit.data)
                        sum = SaveFormatV4.fnv64(dec)
                        cachedFullStaticsFnv64 = sum
                    }
                    preComp = (hit.data, hit.isCompressed, sum)
                } else {
                    let raw = cachedFullStaticsRaw ?? encodeStaticsBlob(includeMap: true)
                    let sum = cachedFullStaticsFnv64 ?? SaveFormatV4.fnv64(raw)
                    let comp = WireCodec.compress(raw)
                    let isComp = WireCodec.isCompressed(comp)
                    cachedFullStaticsRaw = raw
                    cachedFullStaticsCompressed = (comp, isComp)
                    cachedFullStaticsFnv64 = sum
                    preComp = (comp, isComp, sum)
                }
            } else {
                // v39.1.4 增量自动存盘免预压缩：仅导出外置静态原文并缓存，绝不对 4.2MB 静态块空跑 LZ4 与 FNV64！
                if let cachedRaw = cachedFullStaticsRaw {
                    rawStatics = cachedRaw
                } else if let hit = cachedFullStaticsCompressed {
                    let dec = hit.isCompressed ? WireCodec.decompressIfNeeded(hit.data) : hit.data
                    cachedFullStaticsRaw = dec
                    rawStatics = dec
                } else {
                    let raw = encodeStaticsBlob(includeMap: true)
                    cachedFullStaticsRaw = raw
                    rawStatics = raw
                }
            }
        }
        return V4SaveSnapshot(
            header: header,
            rawRun: rawRun,
            rawStaticsForDiskOrEmbed: rawStatics,
            precompressedStatics: preComp,
            embedStatics: embedStatics
        )
    }

    public static func finalizeV4Save(
        _ snap: V4SaveSnapshot,
        thumbnail: Data? = nil
    ) throws -> (archive: Data, staticsHash: String, externalStaticsBlob: Data?) {
        let embedded = snap.embedStatics ? snap.rawStaticsForDiskOrEmbed : nil
        let external = snap.embedStatics ? nil : snap.rawStaticsForDiskOrEmbed
        let archive = try SaveFormatV4.encode(
            header: snap.header,
            dynamicPayload: snap.rawRun,
            staticsPayload: embedded,
            precompressedStatics: snap.embedStatics ? snap.precompressedStatics : nil,
            thumbnail: thumbnail
        )
        return (archive, snap.header.staticsHash, external)
    }

    /// 同步产出 `SaveFormatV4`（`LGC4`）存档（带 FNV-64 完整性校验与极速无解压头）。
    public func saveV4(
        title: String = "",
        scenarioId: String = "",
        dateText: String = "",
        isAutosave: Bool = false,
        embedStatics: Bool = true,
        thumbnail: Data? = nil
    ) throws -> (archive: Data, staticsHash: String, externalStaticsBlob: Data?) {
        guard let snap = captureV4SaveSnapshot(
            title: title,
            scenarioId: scenarioId,
            dateText: dateText,
            isAutosave: isAutosave,
            embedStatics: embedStatics,
            staticsAlreadyOnDisk: false
        ) else {
            throw NativeEngineError.message("当前引擎不含完整本机地图，无法生成 LGC4 存档。")
        }
        return try Self.finalizeV4Save(snap, thumbnail: thumbnail)
    }

    /// v25.0.0/v33.0.0 含完整地图的 `LGC2` + `LGST v3` 极速本地存档（与异步快照路径单一数据源、逐字节一致）。
    private func saveFullCompact() -> Data {
        guard let snap = captureCompactSaveSnapshot() else { return saveForCompute() }
        let res = Self.finalizeCompactSave(snap)
        if let fresh = res.freshStatics {
            installCachedFullStaticsCompressed(data: fresh.data, isCompressed: fresh.isCompressed, forHash: snap.hashBytes)
        }
        return res.archive
    }

    /// v13.0.0 静态几何内容指纹（FNV1a-128，32 位十六进制）：用于云服 `statics-cache` 内容寻址，重连/同图上传直省 90%+ 流量。
    public var computeStaticsHash: String {
        if let cached = cachedStaticsHash { return cached }
        var h1: UInt64 = 0xcbf29ce484222325
        var h2: UInt64 = 0x84222325cbf29ce4
        @inline(__always) func mix(_ v: UInt64) {
            h1 ^= v; h1 &*= 0x100000001b3
            h2 ^= v &+ 0x9e3779b97f4a7c15; h2 &*= 0x100000001b3
        }
        if let g = travelGraph {
            mix(UInt64(g.ids.count))
            mix(UInt64(g.linkTo.count))
            mix(UInt64(g.mountain.count))
            mix(UInt64(g.faceBiomes.count))
            let strideC = max(1, g.ids.count / 256)
            var i = 0
            while i < g.ids.count {
                mix(UInt64(bitPattern: Int64(g.ids[i])))
                mix(UInt64(bitPattern: Int64(g.provinces[i])))
                mix(UInt64(Float(g.centers[i].x).bitPattern))
                mix(UInt64(Float(g.centers[i].y).bitPattern))
                i += strideC
            }
            let strideB = max(1, g.faceBiomes.count / 256)
            var b = 0
            while b < g.faceBiomes.count {
                mix(UInt64(g.faceBiomes[b]))
                b += strideB
            }
        }
        // A single saddle can change the chosen route. Hash every packed
        // band, not a stride sample. Absent on classic saves, preserving keys.
        if let bands = statics.landformBandsV1.optionalString {
            mix(0x4c464231)
            mix(UInt64(bands.utf8.count))
            for byte in bands.utf8 { mix(UInt64(byte)) }
        }
        if let lakes = statics.lakeBarrierV1.optionalString {
            mix(0x4c4b4231)
            mix(run.scale.asNumber.bitPattern)
            mix(UInt64(lakes.utf8.count))
            for byte in lakes.utf8 { mix(UInt64(byte)) }
        }
        // The travel graph stays fixed across climate edits. Separate the
        // on-disk map and reject late background saves of the old climate.
        if let revision = statics.reclimatedMapHashV1.optionalString {
            mix(0x434c4d31)
            for byte in revision.utf8 { mix(UInt64(byte)) }
        }
        mix(UInt64(statics.borders.length))
        mix(UInt64(statics.seaPorts.length))
        mix(UInt64(statics.homeCells.objectEntries.count))
        if let lg = labelGridCache {
            mix(UInt64(lg.cellsX))
            mix(UInt64(lg.cells.count))
        } else if !statics.labelGrid.isNull {
            mix(UInt64(statics.labelGrid.cellsX.asInt))
            mix(UInt64(statics.labelGrid.cells.length))
        }
        let hex = String(format: "%016llx%016llx", h1, h2)
        cachedStaticsHash = hex
        return hex
    }

    /// v14.0.0/v25.0.0：将静态几何打包为二进制 `LGST v2`（云端无图）或 `LGST v3`（本机含图）块。
    public func encodeStaticsBlob() -> Data {
        encodeStaticsBlob(includeMap: false)
    }
    private func encodeStaticsBlob(includeMap: Bool) -> Data {
        let travelBytes: Data
        if let g = travelGraph {
            travelBytes = includeMap ? g.encodeCompactV3() : g.encodeCompactV2()
        } else if let raw = Data(base64Encoded: statics.travel.asString), let g = try? TravelGraph(data: raw) {
            self.travelGraph = g
            travelBytes = includeMap ? g.encodeCompactV3() : g.encodeCompactV2()
        } else {
            travelBytes = Data()
        }
        // 提取 labelGrid 转为二进制（零 JSON 序列化/解析开销）
        let lgTuple: (cellsX: Int, points: [Double], cells: [Int])?
        if let cached = labelGridCache {
            lgTuple = cached
        } else if !statics.labelGrid.isNull {
            let grid = statics.labelGrid
            let built = (grid.cellsX.asInt, grid.points.asArray.map(\.asNumber), grid.cells.asArray.map(\.asInt))
            labelGridCache = built
            lgTuple = built
        } else {
            lgTuple = nil
        }
        let restJSON: Data
        if let hitRest = cachedStaticsRestJSON {
            restJSON = hitRest
        } else {
            let rest = JS.object()
            for (k, v) in statics.objectEntries where k != "map" && k != "travel" && k != "labelGrid" {
                rest[k] = v
            }
            let built = rest.jsonData(reserveCapacity: 262_144)
            cachedStaticsRestJSON = built
            restJSON = built
        }
        let mapData: Data
        if includeMap {
            if let hitMap = cachedStaticsMapJSON {
                mapData = hitMap
            } else {
                materializeStaticsMapIfNeeded()
                let built = !statics.map.isNull ? statics.map.jsonData(reserveCapacity: 1_048_576) : Data()
                cachedStaticsMapJSON = built
                mapData = built
            }
        } else {
            mapData = Data()
        }
        let lgCap = lgTuple.map { 12 + $0.points.count * 4 + $0.cells.count * 4 } ?? 12
        let mapCap = includeMap ? (4 + mapData.count) : 0
        let totalLen = 13 + travelBytes.count + restJSON.count + lgCap + mapCap
        var out = Data(count: totalLen)
        out.withUnsafeMutableBytes { rawBuf in
            guard let ptr = rawBuf.baseAddress else { return }
            var off = 0
            @inline(__always) func putU32(_ v: UInt32) {
                ptr.storeBytes(of: v.littleEndian, toByteOffset: off, as: UInt32.self); off &+= 4
            }
            @inline(__always) func copyData(_ d: Data) {
                if !d.isEmpty {
                    d.withUnsafeBytes { sb in
                        if let sbBase = sb.baseAddress {
                            ptr.advanced(by: off).copyMemory(from: sbBase, byteCount: d.count)
                        }
                    }
                    off &+= d.count
                }
            }
            ptr.storeBytes(of: Self.staticsMagic[0], toByteOffset: 0, as: UInt8.self)
            ptr.storeBytes(of: Self.staticsMagic[1], toByteOffset: 1, as: UInt8.self)
            ptr.storeBytes(of: Self.staticsMagic[2], toByteOffset: 2, as: UInt8.self)
            ptr.storeBytes(of: Self.staticsMagic[3], toByteOffset: 3, as: UInt8.self)
            ptr.storeBytes(of: UInt8(includeMap ? 3 : 2), toByteOffset: 4, as: UInt8.self)
            off = 5
            putU32(UInt32(travelBytes.count))
            copyData(travelBytes)
            putU32(UInt32(restJSON.count))
            copyData(restJSON)
            if let lg = lgTuple {
                putU32(UInt32(max(0, lg.cellsX)))
                putU32(UInt32(lg.points.count))
                putU32(UInt32(lg.cells.count))
                for p in lg.points { putU32(Float(p.isFinite ? p : 0).bitPattern) }
                for c in lg.cells { putU32(UInt32(bitPattern: Int32(clamping: c))) }
            } else {
                putU32(0); putU32(0); putU32(0)
            }
            if includeMap {
                putU32(UInt32(mapData.count))
                copyData(mapData)
            }
        }
        return out
    }

    /// v13.0.0/v25.0.0 全二进制云端计算封包（`LGC2` + 复用缓存 `LGST v2`）：
    /// - 剔除 `statics.map` + 彻底消除 `48 MB` Base64 JSON `statics.travel`，改用 Float32 v2 行军图 + 分块 LZ4 压缩；
    /// - 835 州超大图冷上传从 **65.8 MB → ~9–11 MB**，服务端解析从 **1.75s → < 350ms**！
    public func saveForCompute() -> Data {
        let hash = computeStaticsHash
        let hashBytes = Array(hash.utf8)
        let rawRun = BattleNoticeJournal.archived(run).jsonData(reserveCapacity: 1_048_576)
        let compRun = WireCodec.compress(rawRun)
        let runIsComp = WireCodec.isCompressed(compRun)
        let compStaticsEntry: (data: Data, isCompressed: Bool)
        if let hit = cachedComputeStaticsCompressed {
            compStaticsEntry = hit
        } else {
            let rawStatics = encodeStaticsBlob(includeMap: false)
            let comp = WireCodec.compress(rawStatics)
            let entry = (comp, WireCodec.isCompressed(comp))
            cachedComputeStaticsCompressed = entry
            compStaticsEntry = entry
        }

        var flags: UInt8 = 0x01 // hasStatics
        if runIsComp { flags |= 0x02 }
        if compStaticsEntry.isCompressed { flags |= 0x04 }

        var out = Data(capacity: 16 + hashBytes.count + compRun.count + compStaticsEntry.data.count)
        out.append(contentsOf: Self.compactMagic)
        out.append(1) // version
        out.append(flags)
        Self.appendU16LE(&out, UInt16(min(65535, hashBytes.count)))
        out.append(contentsOf: hashBytes.prefix(65535))
        Self.appendU32LE(&out, UInt32(compRun.count))
        out.append(compRun)
        Self.appendU32LE(&out, UInt32(compStaticsEntry.data.count))
        out.append(compStaticsEntry.data)
        return out
    }

    /// v13.0.0 纯运行态增量封包（`LGC2` run-only）：当云服 `hasStatics(hash)` 命中时，仅上传压缩后的 `run`（**~1.8 MB**，较旧版 65.8 MB 暴降 35×！）。
    public func saveRunOnlyForCompute(staticsHash: String? = nil) -> Data {
        let hash = staticsHash ?? computeStaticsHash
        let hashBytes = Array(hash.utf8)
        let rawRun = BattleNoticeJournal.archived(run).jsonData(reserveCapacity: 2_097_152)
        let compRun = WireCodec.compress(rawRun)
        let runIsComp = WireCodec.isCompressed(compRun)
        let flags: UInt8 = runIsComp ? 0x02 : 0x00

        var out = Data(capacity: 12 + hashBytes.count + compRun.count)
        out.append(contentsOf: Self.compactMagic)
        out.append(1) // version
        out.append(flags)
        Self.appendU16LE(&out, UInt16(min(65535, hashBytes.count)))
        out.append(contentsOf: hashBytes.prefix(65535))
        Self.appendU32LE(&out, UInt32(compRun.count))
        out.append(compRun)
        return out
    }

    // Only require fields shared by the original JSON bridge and native saves.
    // Optional campaign state may be absent in earlier versions.
    private static func validateRun(_ value: JS) throws {
        let world = value.world
        guard let day = world.day.optionalNumber, day.isFinite, day >= 0,
              world.nations.isArray, world.provinces.isArray, world.armies.isArray else {
            throw NativeEngineError.message("存档缺少有效的日期、国家、州郡或军团记录，无法载入。")
        }
    }

    /// 从远程返回的世界数据（JSON、`LGJ v3` LZ4 或 `LGC2`）仅更新当前本机引擎的 `run` 状态，完好保留本机高精渲染底图 `statics.map`！
    public func replaceRun(fromRemoteSave rawData: Data) throws {
        let data = WireCodec.decompressIfNeeded(rawData)
        guard !data.isEmpty else { throw NativeEngineError.message("远程存档解压失败。") }
        let candidate: JS
        if SaveFormatV4.isLGC4(data) {
            let decoded = try SaveFormatV4.decode(data)
            candidate = try JS.parse(decoded.dynamicPayload)
        } else if Self.isCompactComputeFormat(data) {
            candidate = try Self.extractRunFromCompactEnvelope(data)
        } else {
            let o = try JS.parse(data)
            guard !o.run.isNull else { throw NativeEngineError.message("远程存档缺少运行态。") }
            candidate = o.run
        }
        try Self.validateRun(candidate)
        // A different world can have the same number of provinces. Never
        // graft its run onto the local travel graph during reconnection.
        let incoming = candidate.world, current = run.world
        let matchingWorld = [(incoming.custom.id, current.custom.id), (incoming.id, current.id),
                             (incoming.custom.seed, current.custom.seed)].allSatisfy { pair in
            guard let left = pair.0.optionalString, !left.isEmpty,
                  let right = pair.1.optionalString, !right.isEmpty else { return true }
            return left == right
        }
        guard matchingWorld, incoming.provinces.length == current.provinces.length,
              zip(incoming.provinces.asArray, current.provinces.asArray).allSatisfy({
                  $0.0.id.optionalString == $0.1.id.optionalString
              }) else {
            throw NativeEngineError.message("远程存档的州郡与本机地图不匹配。")
        }
        BattleNoticeJournal.restore(candidate)
        self.run = candidate
        self.nationTechCache = nil
        self.nationDisplayCache = nil
        self.pathContractCache = RouteGeometryCache()
        self.routeNoteCache.removeAll(keepingCapacity: true)
        self.armyViewCache.removeAll(keepingCapacity: true)
        self.nationLabelCache = nil
        ArmyOrders.cache = nil
        Naval.cellsCache = nil
        Armies.spaceCache = [:]
    }

    private static func appendU16LE(_ out: inout Data, _ v: UInt16) {
        var le = v.littleEndian
        withUnsafeBytes(of: &le) { out.append(contentsOf: $0) }
    }
    private static func appendU32LE(_ out: inout Data, _ v: UInt32) {
        var le = v.littleEndian
        withUnsafeBytes(of: &le) { out.append(contentsOf: $0) }
    }
    private static func readU16LE(_ data: Data, at offset: Int) throws -> UInt16 {
        guard offset >= 0, offset <= data.count - 2 else { throw NativeEngineError.message("计算封包头损坏。") }
        let v = data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: UInt16.self) }
        return UInt16(littleEndian: v)
    }
    private static func readU32LE(_ data: Data, at offset: Int) throws -> UInt32 {
        guard offset >= 0, offset <= data.count - 4 else { throw NativeEngineError.message("计算封包长度损坏。") }
        let v = data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self) }
        return UInt32(littleEndian: v)
    }

    private static func extractRunFromCompactEnvelope(_ data: Data) throws -> JS {
        guard data.count >= 12 else { throw NativeEngineError.message("LGC2 封包过短。") }
        let s = data.startIndex
        let version = data[s + 4]
        guard version == 1 else { throw NativeEngineError.message("不支持的 LGC2 版本：\(version)") }
        let flags = data[s + 5]
        let hashLen = Int(try readU16LE(data, at: 6))
        guard hashLen >= 0, hashLen <= data.count - 12 else { throw NativeEngineError.message("LGC2 指纹长度异常。") }
        let runLenOff = 8 + hashLen
        let runLen = Int(try readU32LE(data, at: runLenOff))
        let runStart = runLenOff + 4
        guard runLen >= 0, runLen <= data.count - runStart else { throw NativeEngineError.message("LGC2 运行态截断。") }
        let rawRunSlice = data.subdata(in: (s + runStart)..<(s + runStart + runLen))
        let runBytes = (flags & 0x02) != 0 ? WireCodec.decompressIfNeeded(rawRunSlice) : rawRunSlice
        return try JS.parse(runBytes)
    }

    private static func decodeCompactEnvelope(
        _ data: Data,
        staticsResolver: ((String) -> Data?)?,
        onStaticsDecoded: ((String, Data) -> Void)?,
        decodedStaticsResolver: ((String) -> DecodedStatics?)?,
        onStaticsParsed: ((String, DecodedStatics) -> Void)?
    ) throws -> (run: JS, statics: JS, graph: TravelGraph, labelGrid: (cellsX: Int, points: [Double], cells: [Int])?, hash: String, fullStaticsCompressed: (data: Data, isCompressed: Bool)?) {
        guard data.count >= 12 else { throw NativeEngineError.message("LGC2 封包过短。") }
        let s = data.startIndex
        let version = data[s + 4]
        guard version == 1 else { throw NativeEngineError.message("不支持的 LGC2 版本：\(version)") }
        let flags = data[s + 5]
        let hashLen = Int(try readU16LE(data, at: 6))
        guard 8 + hashLen + 4 <= data.count else { throw NativeEngineError.message("LGC2 指纹越界。") }
        let hash = hashLen > 0 ? String(decoding: data[(s + 8)..<(s + 8 + hashLen)], as: UTF8.self) : ""
        let runLenOff = 8 + hashLen
        let runLen = Int(try readU32LE(data, at: runLenOff))
        let runStart = runLenOff + 4
        guard runStart + runLen <= data.count else { throw NativeEngineError.message("LGC2 运行态截断。") }
        let rawRunSlice = data.subdata(in: (s + runStart)..<(s + runStart + runLen))
        let runBytes = (flags & 0x02) != 0 ? WireCodec.decompressIfNeeded(rawRunSlice) : rawRunSlice
        let runObj = try JS.parse(runBytes)

        // v14.0.0：若 RAM 命中已解码的 DecodedStatics，彻底跳过 TravelGraph + restJSON + labelGrid 解析！
        if !hash.isEmpty, (flags & 0x01) == 0, let hit = decodedStaticsResolver?(hash) {
            return (runObj, hit.statics, hit.graph, hit.labelGrid, hash, nil)
        }

        let rawStaticsBlob: Data
        var rawStWireSlice: (data: Data, isCompressed: Bool)? = nil
        if (flags & 0x01) != 0 {
            let stLenOff = runStart + runLen
            let stLen = Int(try readU32LE(data, at: stLenOff))
            let stStart = stLenOff + 4
            guard stStart + stLen <= data.count else { throw NativeEngineError.message("LGC2 静态几何截断。") }
            let stSlice = data.subdata(in: (s + stStart)..<(s + stStart + stLen))
            let stComp = (flags & 0x04) != 0
            rawStWireSlice = (stSlice, stComp)
            rawStaticsBlob = stComp ? WireCodec.decompressIfNeeded(stSlice) : stSlice
            if !hash.isEmpty && !rawStaticsBlob.isEmpty {
                onStaticsDecoded?(hash, rawStaticsBlob)
            }
            if !hash.isEmpty, let hit = decodedStaticsResolver?(hash) {
                return (runObj, hit.statics, hit.graph, hit.labelGrid, hash, nil)
            }
        } else {
            guard !hash.isEmpty, let cached = staticsResolver?(hash), !cached.isEmpty else {
                throw NativeEngineError.message("statics_miss:\(hash)")
            }
            rawStaticsBlob = cached
        }

        // 解码 LGST 二进制静态块（同时兼容 v1 JSON labelGrid、v2 二进制 labelGrid 与 v3 含图本机存档！）
        guard rawStaticsBlob.count >= 13 else { throw NativeEngineError.message("LGST 静态块损坏。") }
        let bs = rawStaticsBlob.startIndex
        let lgstVer = rawStaticsBlob[bs + 4]
        guard rawStaticsBlob[bs] == staticsMagic[0], rawStaticsBlob[bs + 1] == staticsMagic[1],
              rawStaticsBlob[bs + 2] == staticsMagic[2], rawStaticsBlob[bs + 3] == staticsMagic[3],
              (lgstVer == 1 || lgstVer == 2 || lgstVer == 3) else {
            throw NativeEngineError.message("LGST 魔数或版本无效。")
        }
        let travelLen = Int(try readU32LE(rawStaticsBlob, at: 5))
        let travelStart = 9
        guard travelStart + travelLen + 4 <= rawStaticsBlob.count else { throw NativeEngineError.message("LGST 行军图截断。") }
        let travelBytes = rawStaticsBlob.subdata(in: (bs + travelStart)..<(bs + travelStart + travelLen))
        let restLenOff = travelStart + travelLen
        let restLen = Int(try readU32LE(rawStaticsBlob, at: restLenOff))
        let restStart = restLenOff + 4
        guard restStart + restLen <= rawStaticsBlob.count else { throw NativeEngineError.message("LGST 元数据截断。") }
        let restJSON = rawStaticsBlob.subdata(in: (bs + restStart)..<(bs + restStart + restLen))

        var graph = try TravelGraph(data: travelBytes)
        let staticsObj = try JS.parse(restJSON)
        try graph.installLandforms(Self.landformSource(staticsObj))
        var labelGrid: (cellsX: Int, points: [Double], cells: [Int])? = nil
        if lgstVer == 2 || lgstVer == 3 {
            let lgOff = restStart + restLen
            var tailOff = lgOff
            if lgOff + 12 <= rawStaticsBlob.count {
                let cellsX = Int(try readU32LE(rawStaticsBlob, at: lgOff))
                let ptCount = Int(try readU32LE(rawStaticsBlob, at: lgOff + 4))
                let cellCount = Int(try readU32LE(rawStaticsBlob, at: lgOff + 8))
                let dataOff = lgOff + 12
                let needBytes = ptCount * 4 + cellCount * 4
                tailOff = dataOff
                if cellsX > 0 && ptCount > 0 && cellCount > 0 && dataOff + needBytes <= rawStaticsBlob.count {
                    var pts = [Double]()
                    var cls = [Int]()
                    pts.reserveCapacity(ptCount)
                    cls.reserveCapacity(cellCount)
                    rawStaticsBlob.withUnsafeBytes { buf in
                        var pOff = dataOff
                        for _ in 0..<ptCount {
                            let bits = UInt32(littleEndian: buf.loadUnaligned(fromByteOffset: pOff, as: UInt32.self))
                            pts.append(Double(Float(bitPattern: bits)))
                            pOff += 4
                        }
                        for _ in 0..<cellCount {
                            let bits = UInt32(littleEndian: buf.loadUnaligned(fromByteOffset: pOff, as: UInt32.self))
                            cls.append(Int(Int32(bitPattern: bits)))
                            pOff += 4
                        }
                    }
                    labelGrid = (cellsX, pts, cls)
                    tailOff = dataOff + needBytes
                }
            }
            if lgstVer == 3 && tailOff + 4 <= rawStaticsBlob.count {
                let mapLen = Int(try readU32LE(rawStaticsBlob, at: tailOff))
                let mapStart = tailOff + 4
                if mapLen > 0 && mapStart + mapLen <= rawStaticsBlob.count {
                    let mapSlice = rawStaticsBlob.subdata(in: (bs + mapStart)..<(bs + mapStart + mapLen))
                    staticsObj.map = try JS.parse(mapSlice)
                }
            }
        } else if !staticsObj.labelGrid.isNull {
            let g = staticsObj.labelGrid
            labelGrid = (g.cellsX.asInt, g.points.asArray.map(\.asNumber), g.cells.asArray.map(\.asInt))
        }
        if !hash.isEmpty {
            onStaticsParsed?(hash, DecodedStatics(graph: graph, statics: staticsObj, labelGrid: labelGrid))
        }
        let cachedFull = (lgstVer == 3) ? rawStWireSlice : nil
        return (runObj, staticsObj, graph, labelGrid, hash, cachedFull)
    }

    /// v38.5.7：解码 `SaveFormatV4`（`LGC4`）增量/自包含存档（内置 FNV-64 防坏档校验 + 外部 `world_static_<hash>.lgc4` 复用）。
    private static func decodeV4Envelope(
        _ data: Data,
        staticsResolver: ((String) -> Data?)?,
        onStaticsDecoded: ((String, Data) -> Void)?,
        decodedStaticsResolver: ((String) -> DecodedStatics?)?,
        onStaticsParsed: ((String, DecodedStatics) -> Void)?
    ) throws -> (run: JS, statics: JS, graph: TravelGraph, labelGrid: (cellsX: Int, points: [Double], cells: [Int])?, hash: String, fullStaticsRaw: Data?) {
        let decoded = try SaveFormatV4.decode(data)
        let hash = decoded.header.staticsHash
        let runObj = try JS.parse(decoded.dynamicPayload)

        // The sampled graph hash does not cover the entire display map.
        // Only an incremental save may borrow a previously parsed world.
        if decoded.staticsPayload == nil, !hash.isEmpty, let hit = decodedStaticsResolver?(hash) {
            return (runObj, hit.statics, hit.graph, hit.labelGrid, hash, nil)
        }

        let rawStaticsBlob: Data
        if let embedded = decoded.staticsPayload, !embedded.isEmpty {
            rawStaticsBlob = embedded
            if !hash.isEmpty { onStaticsDecoded?(hash, rawStaticsBlob) }
        } else if !hash.isEmpty, let cached = staticsResolver?(hash), !cached.isEmpty {
            rawStaticsBlob = WireCodec.decompressIfNeeded(cached)
        } else {
            throw NativeEngineError.message("statics_miss:\(hash)")
        }

        // 复用 LGST v1/v2/v3 静态几何块解码
        guard rawStaticsBlob.count >= 13 else { throw NativeEngineError.message("LGST 静态块损坏。") }
        let bs = rawStaticsBlob.startIndex
        let lgstVer = rawStaticsBlob[bs + 4]
        guard rawStaticsBlob[bs] == staticsMagic[0], rawStaticsBlob[bs + 1] == staticsMagic[1],
              rawStaticsBlob[bs + 2] == staticsMagic[2], rawStaticsBlob[bs + 3] == staticsMagic[3],
              (lgstVer == 1 || lgstVer == 2 || lgstVer == 3) else {
            throw NativeEngineError.message("LGST 魔数或版本无效。")
        }
        let travelLen = Int(try readU32LE(rawStaticsBlob, at: 5))
        let travelStart = 9
        guard travelStart + travelLen + 4 <= rawStaticsBlob.count else { throw NativeEngineError.message("LGST 行军图截断。") }
        let travelBytes = rawStaticsBlob.subdata(in: (bs + travelStart)..<(bs + travelStart + travelLen))
        let restLenOff = travelStart + travelLen
        let restLen = Int(try readU32LE(rawStaticsBlob, at: restLenOff))
        let restStart = restLenOff + 4
        guard restStart + restLen <= rawStaticsBlob.count else { throw NativeEngineError.message("LGST 元数据截断。") }
        let restJSON = rawStaticsBlob.subdata(in: (bs + restStart)..<(bs + restStart + restLen))

        var graph = try TravelGraph(data: travelBytes)
        let staticsObj = try JS.parse(restJSON)
        try graph.installLandforms(Self.landformSource(staticsObj))
        var fullStaticsRaw: Data?
        var labelGrid: (cellsX: Int, points: [Double], cells: [Int])? = nil
        if lgstVer == 2 || lgstVer == 3 {
            let lgOff = restStart + restLen
            var tailOff = lgOff
            if lgOff + 12 <= rawStaticsBlob.count {
                let cellsX = Int(try readU32LE(rawStaticsBlob, at: lgOff))
                let ptCount = Int(try readU32LE(rawStaticsBlob, at: lgOff + 4))
                let cellCount = Int(try readU32LE(rawStaticsBlob, at: lgOff + 8))
                let dataOff = lgOff + 12
                let needBytes = ptCount * 4 + cellCount * 4
                tailOff = dataOff
                if cellsX > 0 && ptCount > 0 && cellCount > 0 && dataOff + needBytes <= rawStaticsBlob.count {
                    var pts = [Double](); var cls = [Int]()
                    pts.reserveCapacity(ptCount); cls.reserveCapacity(cellCount)
                    rawStaticsBlob.withUnsafeBytes { buf in
                        var pOff = dataOff
                        for _ in 0..<ptCount {
                            let bits = UInt32(littleEndian: buf.loadUnaligned(fromByteOffset: pOff, as: UInt32.self))
                            pts.append(Double(Float(bitPattern: bits)))
                            pOff += 4
                        }
                        for _ in 0..<cellCount {
                            let bits = UInt32(littleEndian: buf.loadUnaligned(fromByteOffset: pOff, as: UInt32.self))
                            cls.append(Int(Int32(bitPattern: bits)))
                            pOff += 4
                        }
                    }
                    labelGrid = (cellsX, pts, cls)
                    tailOff = dataOff + needBytes
                }
            }
            if lgstVer == 3 && tailOff + 4 <= rawStaticsBlob.count {
                let mapLen = Int(try readU32LE(rawStaticsBlob, at: tailOff))
                let mapStart = tailOff + 4
                if mapLen > 0 && mapStart + mapLen <= rawStaticsBlob.count {
                    let mapSlice = rawStaticsBlob.subdata(in: (bs + mapStart)..<(bs + mapStart + mapLen))
                    staticsObj.map = try JS.parse(mapSlice)
                    if mapStart + mapLen == rawStaticsBlob.count { fullStaticsRaw = rawStaticsBlob }
                }
            }
        } else if !staticsObj.labelGrid.isNull {
            let g = staticsObj.labelGrid
            labelGrid = (g.cellsX.asInt, g.points.asArray.map(\.asNumber), g.cells.asArray.map(\.asInt))
        }
        if !hash.isEmpty {
            onStaticsParsed?(hash, DecodedStatics(graph: graph, statics: staticsObj, labelGrid: labelGrid))
        }
        return (runObj, staticsObj, graph, labelGrid, hash, fullStaticsRaw)
    }
}

public enum NativeEngineError: LocalizedError {
    case message(String)
    public var errorDescription: String? { if case .message(let m) = self { return m }; return nil }
}
