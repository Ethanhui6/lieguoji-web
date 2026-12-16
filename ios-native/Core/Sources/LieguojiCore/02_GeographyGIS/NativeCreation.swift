import Foundation

/// 纯 Swift 建新世界：与网页 src/native-bridge/engine.ts 的 generate(options) + nativeWorld() 逐位相同
/// （Culture47Session.create 的开局段、ENABLE 规则启用、varyPlaceNames、地图与静态几何）。
public enum NativeCreation {
    public struct Options: Sendable {
        public var seed: String, template: String, count: Int, cityCount: Int
        public var relations: String, naming: String, cultures: [String]
        /// 降水（原作的百分比）、气温偏移、纬度上下限；网页 setFmsClimate 的四项。
        public var precipitation: Double = 80, temperatureOffset: Double = 0, north: Double = 0.9, south: Double = -0.9
        /// 自绘地图的高程（每个原作格网格一个）；nil 用模板生成。
        public var heights: [UInt8]? = nil
        /// 手绘州郡的格网归属（每格一个州编号，-1 为海/未划）；nil 时由系统自动按山河划分州郡。
        public var customProvinces: [Int]? = nil
        /// 划定列国：各国首府辖区与每个辖区的所属国（序号）。
        public var layout: (seeds: [Int], owners: [Int])? = nil
        /// 有机自然疆界（移动端新世界默认开启，按山脊河谷阻力分疆；核心单测保持 false 以逐位对照网页基准）。
        public var organicBorders: Bool = false
        /// v17.2.0 真实地质地形与树状流域水系（移动端新世界默认开启；核心黄金单测保持 false 确保逐字节一致）。
        public var realisticGeography: Bool = false
        /// 真实历史剧本（v5.8.0 历史舆图）：非 nil 时按真实世界底图、历史疆域、政体、君主与开局同盟/战事创建世界。
        public var historicalScenario: HistoricalScenario? = nil
        /// v8.0.0 历史剧本推演路线：`"historical"`（严格史实路线与锁盟，默认）或 `"sandbox"`（多分支架空路线）。
        public var historicalRoute: String = "historical"
        /// v16.0.0 钢铁雄心级历史事件抉择控制：`nil` 按路线兼容旧行为，`"decide"` 全部多分支事件由玩家亲手抉择，`"historical"` 按史实自动结算，`"random"` AI 自由分支。
        public var eventControl: String? = nil
        /// v34.0.0 阶段 D2 州郡细分粒度（标准 / 精细 / 钢铁雄心级；默认 `.fine` 与历史版本完全一致）。
        public var provinceGranularity: AuthoredProvinceTopology.ProvinceGranularity = .fine
        public init(seed: String, template: String, count: Int, cityCount: Int, relations: String = "peace", naming: String = "historical-names", cultures: [String] = []) {
            self.seed = seed; self.template = template; self.count = count; self.cityCount = cityCount; self.relations = relations; self.naming = naming; self.cultures = cultures
        }
    }
    public struct World {
        /// nativeWorld() 的 run（无 terrain）与 statics（含 labelGrid、map）。
        public let run: JS, statics: JS
        /// 实际州数（陆地支离破碎时比所选多）。
        public let cityCount: Int
        /// v38.7.5：进程内直传的 `TravelGraph` 与 `WorldMap`（跳过重复 Base64 / JSON 往返，不改变 `.json` 输出）。
        public let travelGraph: TravelGraph?
        public let directWorldMap: WorldMap?
        /// v38.9.2：原生直传 `labelGrid`、惰性 `map` 原始字节与开局战事阶段复用的 `NativeEngine`（零 `.json` 语义变化）。
        public let labelGrid: (cellsX: Int, points: [Double], cells: [Int])?
        public let rawMapBinary: Data?
        public let rawMapMeta: JS?
        public let prebuiltEngine: NativeEngine?
        public init(
            run: JS,
            statics: JS,
            cityCount: Int,
            travelGraph: TravelGraph? = nil,
            directWorldMap: WorldMap? = nil,
            labelGrid: (cellsX: Int, points: [Double], cells: [Int])? = nil,
            rawMapBinary: Data? = nil,
            rawMapMeta: JS? = nil,
            prebuiltEngine: NativeEngine? = nil
        ) {
            self.run = run; self.statics = statics; self.cityCount = cityCount
            self.travelGraph = travelGraph; self.directWorldMap = directWorldMap
            self.labelGrid = labelGrid; self.rawMapBinary = rawMapBinary
            self.rawMapMeta = rawMapMeta; self.prebuiltEngine = prebuiltEngine
        }
        /// `{run, statics}` 的 JSON（与网页 nativeWorld() 逐字节相同；惰性模式下按需物化 `labelGrid` 与 `map.bin`）。
        public var json: String {
            let o = JS.object()
            o.run = run
            if (statics.labelGrid.isNull && labelGrid != nil) || (statics.map.isNull && rawMapBinary != nil && rawMapMeta != nil) {
                let s = JS.object()
                for (k, v) in statics.objectEntries { s[k] = v }
                if s.labelGrid.isNull, let lg = labelGrid { s.labelGrid = CreationMap.labelGridJS(from: lg) }
                if s.map.isNull, let bin = rawMapBinary, let meta = rawMapMeta {
                    let m = JS.object(); m.bin = JS(bin.base64EncodedString()); m.meta = meta
                    s.map = m
                }
                o.statics = s
            } else {
                o.statics = statics
            }
            return o.json
        }
    }
    public enum CreationError: LocalizedError {
        case message(String)
        public var errorDescription: String? { if case .message(let m) = self { return m }; return nil }
    }

    /// v19.0.0 放开历史剧本与高精网州郡上限：不再把各剧本强行限定在僵化小区间，严格按剧本真实区划规模与网格能力自然展开。
    static func raised(_ n: Int, cap: Int = 960) -> Int { min(cap, max(n + 1, Int((Double(n) * 1.15).rounded(.up)))) }
    static func maxProvinces(for pointCount: Int) -> Int {
        if pointCount > 80_000 { return 4800 }
        if pointCount > 25_000 { return 2400 }
        return 960
    }
    static let cultureIds = ["chinese", "japanese", "english", "arab", "roman", "french", "german", "greek", "persian", "slavic", "norse", "indian", "korean", "mongol", "turkic",
                             "egyptian", "spanish", "italian", "vietnamese", "tibetan", "hungarian", "polish", "portuguese", "dutch", "aztec", "inca"]

    /// 建一个新世界。目录（NativeEngine.loadCatalogs、OpeningGovernment.loadResources）须已载入。
    /// `worldId` 为地形文档编号（世界种子），`runId` 为局号（"fms-…"）；`progress` 报告旧版三段，`stageProgress` 报告 v38.9.2 六段细粒度进度。
    public static func generate(
        _ o: Options,
        inputs x: CreationMap.Inputs,
        worldId: String,
        runId: String,
        progress: ((String) -> Void)? = nil,
        climate: CreationClimateConfig? = nil,
        cancelFlag: CancellationFlag? = nil,
        topologyProvider: (any ScenarioTopologyProvider)? = nil,
        deferStaticsEncoding: Bool = false,
        stageProgress: ((CreationProgress) -> Void)? = nil
    ) throws -> World {
        try cancelFlag?.throwIfCancelled()
        if let sc = o.historicalScenario, !(1...250_000).contains(sc.provinceCount) {
            throw CreationError.message("剧本州郡数量超出范围，请在工坊中检查后再试。")
        }
        if o.customProvinces != nil || o.heights != nil {
            try HistoricalScenario.validateProvinceCells(o.customProvinces ?? o.historicalScenario?.customProvinceCells,
                                                         expectedCount: x.document.points.count)
        }
        func create() throws -> World {
            try buildWorld(o, inputs: x, worldId: worldId, runId: runId, progress: progress, climate: climate,
                           cancelFlag: cancelFlag, topologyProvider: topologyProvider,
                           deferStaticsEncoding: deferStaticsEncoding, stageProgress: stageProgress)
        }
        if let sc = o.historicalScenario, o.heights == nil, o.layout == nil, o.customProvinces == nil,
           let map = RegionalPlayfield.prepare(sc, document: x.document, cancelFlag: cancelFlag) {
            return try map.withMap(create)
        }
        return try create()
    }

    private static func buildWorld(
        _ o: Options, inputs x: CreationMap.Inputs, worldId: String, runId: String,
        progress: ((String) -> Void)?, climate: CreationClimateConfig?, cancelFlag: CancellationFlag?,
        topologyProvider: (any ScenarioTopologyProvider)?, deferStaticsEncoding: Bool,
        stageProgress: ((CreationProgress) -> Void)?
    ) throws -> World {
        try cancelFlag?.throwIfCancelled()
        // v25.0.0 跨局确定性修复：建世阶段统一以纯净初始态（UnitKinds.enabled = false）构建基础世界，
        // 避免上一局残留的 `UnitKinds.enabled = true` 污染同种子第二局的初始军队/人物生成！
        let prevUnitKinds = UnitKinds.enabled
        UnitKinds.enabled = false
        defer { UnitKinds.enabled = prevUnitKinds }
        let enabled = cultureIds.filter { o.cultures.isEmpty || o.cultures.contains($0) }
        let doc = x.document
        let provCap = maxProvinces(for: doc.points.count)
        let count: Int
        if let l = o.layout {
            count = l.seeds.count
        } else if let sc = o.historicalScenario {
            count = max(2, min(100, sc.nations.count))
        } else {
            count = max(2, min(100, o.count))
        }
        let baseCityTarget: Int = {
            guard let sc = o.historicalScenario else { return o.cityCount }
            // v19.0.0：严格尊重历史剧本自身真实行政区划与城市数量（不再强行限定于统一区间或武断压扁）；
            // 若剧本自带手工 customProvinceCells 则完全按真实细胞划定；否则按剧本自身 provinceCount（高精网格等比细化不硬封死）。
            let authored = max(sc.nations.count, sc.provinceCount)
            if doc.points.count > 80_000 {
                return Int((Double(authored) * 2.4).rounded())
            } else if doc.points.count > 25_000 {
                return Int((Double(authored) * 1.75).rounded())
            }
            return authored
        }()
        var cityCount = max(count, min(provCap, baseCityTarget))
        let climateCfg = climate ?? CreationClimateConfig(
            north: o.north,
            south: o.south,
            precipitationInput: o.precipitation,
            temperatureOffset: o.temperatureOffset
        )
        if climate == nil {
            Climate.precipitationInput = o.precipitation; Climate.temperatureOffset = o.temperatureOffset; Climate.north = o.north; Climate.south = o.south
        }
        stageProgress?(.terrain)
        let heights: [Int]
        var importedOwnerMask: [Int8]? = nil
        var importedPopDensity: [UInt8]? = nil
        if let drawn = o.heights {
            guard drawn.count == doc.points.count else { throw CreationError.message("自绘地图与原作网格不一致。") }
            guard !drawn.contains(where: { $0 > 100 }) else { throw CreationError.message("自绘地图高程超出 0 到 100 的范围。") }
            heights = drawn.map(Int.init)
            if heights.filter({ $0 >= 20 }).count < count * 4 { throw CreationError.message("陆地太少，请再画一些陆地。") }
        } else if let sc = o.historicalScenario {
            if let custom = try sc.validatedCustomMap(document: doc) {
                heights = custom.heights.map(Int.init)
                importedOwnerMask = custom.ownerMask
                importedPopDensity = custom.popDensity
            } else {
                heights = sc.regionalHeights(document: doc).map(Int.init)
            }
            if heights.filter({ $0 >= 20 }).count < count * 4 { throw CreationError.message("历史底图陆地太少，无法生成该剧本。") }
        } else if o.realisticGeography {
            heights = TerrainGenerator.generateRealistic(graph: x.grid, seed: o.seed, template: o.template).map(Int.init)
        } else { heights = TerrainGenerator.generate(graph: x.grid, seed: o.seed, template: o.template).map(Int.init) }
        // v24.0.0/v34.0.0：历史剧本基于「实际可玩陆地格数 × 战区密度 × 网格分辨率 × 玩家自选粒度（标准/精细/钢铁雄心级）」动态细化行政区划！
        let resolvedGranularity = o.historicalScenario?.provinceGranularity.flatMap(AuthoredProvinceTopology.ProvinceGranularity.init(rawValue:)) ?? o.provinceGranularity
        if let sc = o.historicalScenario {
            let landCellCount = heights.reduce(0) { $0 + ($1 >= 20 ? 1 : 0) }
            let adaptiveTarget = AuthoredProvinceTopology.adaptiveProvinceTarget(
                for: sc,
                playableLandCells: landCellCount,
                meshPoints: doc.points.count,
                granularity: resolvedGranularity
            )
            let healthyMax = min(provCap, max(count * 2, landCellCount / 6))
            if resolvedGranularity == .standard {
                cityCount = max(count * 2, min(healthyMax, adaptiveTarget))
            } else {
                cityCount = max(count, min(healthyMax, max(cityCount, adaptiveTarget)))
            }
        }
        try cancelFlag?.throwIfCancelled()
        progress?("people")
        stageProgress?(.partition)
        // Wave 2 离线固定省界拓扑协议预留（Wave 1 默认返回 nil，走运行时分州路径）
        _ = o.historicalScenario.flatMap { topologyProvider?.cellAssignment(for: $0.id, cellCount: doc.points.count) }
        // 陆地太碎（岛屿、湖泊）放不下所选州数时，州数按网页的步长增加直到放得下；历史剧本重试上限 2 次并透出结构化失败码。
        var found: OpeningResult?
        // App 新世界（organicBorders == true）清理极小孤立礁石，避免 80 城模板被 1%–3% 边角微岛占掉名额（手绘自定布局/手绘州郡、历史底图与网页基准测试保持原地形不变）。
        var effectiveHeights = (o.historicalScenario == nil && o.layout == nil && o.customProvinces == nil && o.organicBorders) ? Regions.cleanTinyIslets(doc, elevations: heights, cities: cityCount) : heights
        // v38.7.6：历史剧本按真实 WGS-84 干支流与内陆湖盆温和下切河谷高程（严格锁死海岸线 >= 20，赋予山影浮雕真实谷地立体感）。
        if let sc = o.historicalScenario, sc.region != .custom, sc.customHeightsBase64 == nil {
            HistoricalGeography.carveRiverValleys(region: sc.region, elevations: &effectiveHeights, graph: x.grid)
        }
        try cancelFlag?.throwIfCancelled()
        // v38.7.5：整局建世仅计算一次 `Climate.surface`，跨分州、州郡地理与面群系 100% 无损复用（逐位等价）。
        var cachedSurface: Climate.Surface? = Climate.surface(doc, elevations: effectiveHeights, config: climateCfg)
        try cancelFlag?.throwIfCancelled()
        let hasCustomProvinces = o.customProvinces != nil || o.historicalScenario?.customProvinceCells != nil
        // v38.9.2：将历史剧本 GIS 掩膜读取/20K 上采样与测地线回落掩膜提升到重试循环外，避免重试时重复 O(N) 构建。
        var precomputedScenarioGIS: HistoricalBasemaps.BakedScenarioGIS? = nil
        if let sc = o.historicalScenario, o.layout == nil, importedOwnerMask == nil, !hasCustomProvinces,
           (HistoricalBasemaps.bakedHeights(region: sc.region, expectedCount: doc.points.count) != nil
               || HistoricalBasemaps.bakedHeights(region: sc.region, expectedCount: 19_928) != nil) {
            if let direct = HistoricalBasemaps.bakedScenarioGIS(id: sc.id, expectedCount: doc.points.count),
               direct.ownerMask.count == doc.points.count,
               direct.nationCount == sc.nations.count {
                precomputedScenarioGIS = direct
            } else if doc.points.count != 19_928,
                      let up = HistoricalBasemaps.upsampleScenarioGISFrom20K(
                        id: sc.id,
                        region: sc.region,
                        points: doc.points,
                        targetElevations: effectiveHeights,
                        width: doc.width,
                        height: doc.height,
                        cancelFlag: cancelFlag
                      ),
                      up.ownerMask.count == doc.points.count,
                      up.nationCount == sc.nations.count {
                precomputedScenarioGIS = up
            }
            try cancelFlag?.throwIfCancelled()
        }
        var precomputedSynthMask: [Int8]? = nil
        if let sc = o.historicalScenario, o.layout == nil, importedOwnerMask == nil, precomputedScenarioGIS == nil,
           !hasCustomProvinces, sc.region != .custom, !sc.nations.isEmpty, sc.nations.count <= 120 {
            let m = AuthoredProvinceTopology.synthesizeAnchorOwnerMask(
                for: sc, document: doc, elevations: effectiveHeights
            )
            if m.count == doc.points.count { precomputedSynthMask = m }
            try cancelFlag?.throwIfCancelled()
        }
        var retryCount = 0
        let maxHistoricalRetries = 2
        var lastTravelFailure: CreationGeography.TravelBuildFailure? = nil
        while found == nil {
            try cancelFlag?.throwIfCancelled()
            if retryCount > 0 { stageProgress?(.partition) }
            found = try openingWithNames(
                o, doc: doc, heights: effectiveHeights, count: count, cityCount: cityCount,
                enabled: enabled, worldId: worldId, runId: runId,
                surface: cachedSurface!,
                importedOwnerMask: importedOwnerMask, importedPopDensity: importedPopDensity,
                precomputedScenarioGIS: precomputedScenarioGIS,
                precomputedSynthMask: precomputedSynthMask,
                climateConfig: climateCfg,
                cancelFlag: cancelFlag,
                stageProgress: stageProgress,
                lastFailure: &lastTravelFailure
            )
            if found == nil {
                try cancelFlag?.throwIfCancelled()
                if o.historicalScenario != nil && retryCount >= maxHistoricalRetries {
                    let reason = lastTravelFailure?.rawValue ?? "partition_failed"
                    throw CreationError.message("当前舆图精度下无法完成州郡与路网划分（\(reason)），建议降低舆图精度后重试。")
                }
                if o.layout != nil || hasCustomProvinces || cityCount >= provCap { throw CreationError.message("这片陆地放不下 \(cityCount) 个州郡，请编辑陆地或减少州郡。") }
                retryCount += 1
                cityCount = raised(cityCount, cap: provCap)
            }
        }
        let r: JS
        var travelOpt: CreationGeography.Graph?
        var seaOpt: SeaGraph?
        var historicalProvinceNames: [String]?
        var historicalPopDensities: [UInt8]?
        let wastelandCells: [Bool]?
        var sharedCellProvinces: [Int]
        do {
            guard let unpacked = found else {
                throw CreationError.message("无法生成有效世界地图。")
            }
            r = unpacked.run
            travelOpt = unpacked.travel
            seaOpt = unpacked.sea
            historicalProvinceNames = unpacked.provinceNames
            historicalPopDensities = unpacked.popDensities
            wastelandCells = unpacked.wastelandCells
            sharedCellProvinces = unpacked.cellProvinces
        }
        found = nil
        precomputedScenarioGIS = nil
        precomputedSynthMask = nil
        try cancelFlag?.throwIfCancelled()
        progress?("armies")
        stageProgress?(.forces)
        // Compute the actual lake mesh once, before assigning founding positions.
        // A later rebuild for the map could use a different hydro pack.
        var procHydrology: Climate.Hydrology? = nil
        var cachedGridClimate: (temperature: [Int8], precipitation: [UInt8])? = nil
        let preparedRivers: [Float]?
        if let sc = o.historicalScenario, sc.region != .custom {
            preparedRivers = HistoricalGeography.buildRiverMesh(region: sc.region, elevations: effectiveHeights, graph: x.grid)
        } else if o.realisticGeography {
            // v17.2.0 架空/自绘世界真实树状水系：Priority-Flood + Strahler 支流 + 文化江河命名 + 冲积肥沃度与渡河天险
            let hU8 = effectiveHeights.map { UInt8(min(100, max(0, $0))) }
            let gridClimate = Climate.grid(hU8, x.grid.cellsX, x.grid.cellsY, config: climateCfg)
            cachedGridClimate = gridClimate
            let hydro = Climate.realisticHydrology(
                points: x.grid.points,
                neighbors: x.grid.neighbors,
                elevations: effectiveHeights,
                precipitation: gridClimate.precipitation,
                width: x.grid.width,
                height: x.grid.height
            )
            procHydrology = hydro
            preparedRivers = CreationMap.buildRealisticRivers(x, elevations: effectiveHeights, hydrology: hydro)
        } else {
            preparedRivers = nil
        }
        try cancelFlag?.throwIfCancelled()
        let useNativeWater = o.organicBorders || o.realisticGeography || o.historicalScenario != nil
            || o.heights != nil || o.layout != nil || o.customProvinces != nil
        let lakeBarrier: LakeBarrier?
        if useNativeWater, let travel = travelOpt {
            var terrain = x.base
            terrain.elevation = effectiveHeights.map { Int16(clamping: $0) }
            // The base is a mesh template. Its own rivers belong to a different world.
            let lakes = LakeBarrier(terrain, rivers: preparedRivers ?? [])
            lakeBarrier = lakes
            if let scenario = o.historicalScenario, scenario.region != .custom, let names = historicalProvinceNames {
                try placeHistoricalCities(r, scenario: scenario, names: names, map: terrain, owners: sharedCellProvinces,
                                         travel: travel, lakes: lakes, cancelFlag: cancelFlag)
            }
            travelOpt = try settleLakeSeats(r, map: terrain, owners: sharedCellProvinces, travel: travel,
                                            lakes: lakes, cancelFlag: cancelFlag)
        } else {
            // Keep nativeWorld() byte-compatible for the original web rules.
            lakeBarrier = nil
        }
        try cancelFlag?.throwIfCancelled()
        positionOpeningArmies(r, doc: doc, heights: effectiveHeights, travel: travelOpt!)
        let rawFaceBiomes = CreationForces.faceBiomes(doc, elevations: effectiveHeights, ids: cachedSurface!.ids)
        let preFaceBiomesU8 = rawFaceBiomes.map { UInt8($0) }
        CreationForces.attach(r, doc, elevations: effectiveHeights, sea: seaOpt!, faceBiomes: rawFaceBiomes, method: "capital-neighbor-v2", cancelFlag: cancelFlag)
        cachedSurface = nil
        try cancelFlag?.throwIfCancelled()
        CreationPolitics.attach(r)
        r.id = JS(runId); r.world.custom.id = JS(runId)
        let statics: JS
        var builtTravelGraph: TravelGraph?
        var prebuiltEngine: NativeEngine? = nil
        if let sc = o.historicalScenario {
            // v6.0.0 CRITICAL: 先执行历史覆写与史实名臣名将注入（不提前采样回放第 0 帧），
            // 再启用规则、构建静态几何与开局同盟/战事，最后重置并采样真实历史第 0 帧与构建地图！
            HistoricalScenarios.applyOverrides(
                run: r,
                scenario: sc,
                provinceNames: historicalProvinceNames ?? [],
                popDensities: historicalPopDensities,
                engine: nil,
                travel: travelOpt!
            )
            historicalProvinceNames = nil
            historicalPopDensities = nil
            let savedOffices = r.offices47.isNull ? nil : r.offices47.clone()
            CreationRules.enable(r)
            if let savedOffices {
                r.offices47 = savedOffices
            }
            if !r.regimes.isNull { r.regimes.replay = .null }
            do {
                let builtStatics = CreationStatics.buildWithBinary(
                    r, doc, elevations: effectiveHeights, sea: seaOpt!, travel: travelOpt!,
                    wastelandCells: wastelandCells, precomputedCellProvinces: sharedCellProvinces,
                    precomputedFaceBiomes: preFaceBiomesU8,
                    encodeTravelBase64: !deferStaticsEncoding
                )
                statics = builtStatics.statics
                if let encoded = lakeBarrier?.encoded { statics.lakeBarrierV1 = JS(encoded) }
                builtTravelGraph = try? TravelGraph(data: builtStatics.travelBinary)
                if let lakeBarrier {
                    builtTravelGraph?.installLakes(lakeBarrier, scale: r.scale.asNumber, source: statics.lakeBarrierV1.optionalString)
                }
                if deferStaticsEncoding && builtTravelGraph == nil {
                    statics.travel = JS(builtStatics.travelBinary.base64EncodedString())
                }
            }
            // v38.9.4：立即释放 120K 临时路网字典与海格字典，避免与后续外交部署/地图装配峰值叠加。
            travelOpt = nil
            seaOpt = nil
            var warEngine: DeclarationEngine? = nil
            if !sc.openingWars.isEmpty || o.relations == "war" {
                prebuiltEngine = try NativeEngine(created: r, statics: statics, travelGraph: builtTravelGraph)
                War26.install()
                warEngine = Session.engine
            } else {
                // v38.4.0/v38.6.0 根治跨剧本残留污染：即使开局无既成战事（如 china_1931 / ww2_eve_1936），
                // 也必须在 applyDiplomacy（部署驻沪第十九路军/中央教导总队与海军前沿集结）前先挂载本局真实 TravelGraph/bridge、homeCells 与 sea，
                // 彻底杜绝冷启动 Armies.bridge == nil 或切剧本时误用上一局 TravelGraph 导致第三舰队首航路径污染与多核/单核分叉！
                if let graph = builtTravelGraph {
                    Armies.bridge = ForceBridge(graph: graph)
                }
                ArmyOrders.cache = nil
                Armies.homeCells = [:]
                for (k, v) in statics.homeCells.objectEntries { Armies.homeCells[k] = v.asInt }
                CombatReader.borders = statics.borders.asArray.map { $0.asArray.map(\.asInt) }
                War26.ports = statics.seaPorts.asArray.map { ($0[0].asString, $0[1].asInt) }
                Naval.sea = statics.sea.isNull ? nil : Naval.Sea(statics.sea)
                Naval.cellsCache = nil
            }
            HistoricalScenarios.applyDiplomacy(run: r, scenario: sc, engine: warEngine, route: o.historicalRoute)
            if !r.regimes.isNull {
                // v16.0.0：支持独立事件主导权（decide 亲手抉择 / historical 史实自动 / random 自由演义），未显式传入时保持旧测试兼容。
                if let ec = o.eventControl, ["decide", "historical", "random"].contains(ec) {
                    r.regimes.eventControl = JS(ec)
                    r.regimes.playerInteractiveEvents = JS(ec == "decide")
                } else {
                    r.regimes.playerInteractiveEvents = JS(o.historicalRoute == "sandbox")
                }
            }
            if o.relations == "war" && sc.openingWars.isEmpty, let engine = warEngine {
                CreationPolitics.openingWars(r, engine: engine)
            }
            Shipyards.remember(r)
            if !r.regimes.isNull {
                r.regimes.replay = .null
                ReplayEngine.capture(r, force: true)
            }
        } else {
            historicalProvinceNames = nil
            historicalPopDensities = nil
            do {
                let builtStatics = CreationStatics.buildWithBinary(
                    r, doc, elevations: effectiveHeights, sea: seaOpt!, travel: travelOpt!,
                    precomputedCellProvinces: sharedCellProvinces,
                    precomputedFaceBiomes: preFaceBiomesU8,
                    encodeTravelBase64: !deferStaticsEncoding
                )
                statics = builtStatics.statics
                if let encoded = lakeBarrier?.encoded { statics.lakeBarrierV1 = JS(encoded) }
                builtTravelGraph = try? TravelGraph(data: builtStatics.travelBinary)
                if let lakeBarrier {
                    builtTravelGraph?.installLakes(lakeBarrier, scale: r.scale.asNumber, source: statics.lakeBarrierV1.optionalString)
                }
                if deferStaticsEncoding && builtTravelGraph == nil {
                    statics.travel = JS(builtStatics.travelBinary.base64EncodedString())
                }
            }
            travelOpt = nil
            seaOpt = nil
            if o.relations == "war" {
                prebuiltEngine = try NativeEngine(created: r, statics: statics, travelGraph: builtTravelGraph)
                War26.install()
                guard let engine = Session.engine else { throw CreationError.message("外交数据尚未载入。") }
                CreationPolitics.openingWars(r, engine: engine)
            }
            CreationRules.enable(r)
            CreationNames.vary(r, seed: o.seed)
        }
        try cancelFlag?.throwIfCancelled()
        progress?("map")
        stageProgress?(.layers)
        if let sc = o.historicalScenario, sc.region != .custom {
            let riverMap = HistoricalGeography.riverProvinces(
                region: sc.region,
                provinces: r.world.provinces.asArray,
                scale: r.scale.asNumber,
                width: doc.width,
                height: doc.height
            )
            for (pid, rName) in riverMap {
                if !r.terrainContext.isNull && !r.terrainContext.provinces[pid].isNull {
                    r.terrainContext.provinces[pid].hasMajorRiver = JS(true)
                    r.terrainContext.provinces[pid].riverName = JS(rName)
                }
                if !r.upperCombat.isNull && !r.upperCombat.provinces[pid].isNull {
                    let cur = r.upperCombat.provinces[pid].storedDefense.optionalNumber ?? 1.0
                    // v38.5.0 修复：大河渡河防御增益封顶 3.0，但绝不压低已筑成的高级历史要塞（如马奇诺 Lv.9 / 齐格菲 Lv.6）！
                    r.upperCombat.provinces[pid].storedDefense = JS(max(cur, min(3.0, cur + 0.35)))
                }
            }
        } else if let hydro = procHydrology {
            let provs = r.world.provinces.asArray
            var cultureByProvId = [String: String]()
            for c in r.world.cities.asArray {
                let cpid = c.provinceId.asString
                if cultureByProvId[cpid] == nil,
                   let cid = c.id.optionalString,
                   let cult = r.civilization.cities[cid].cultureId.optionalString {
                    cultureByProvId[cpid] = cult
                }
            }
            let riverNames = CreationMap.nameRealisticRivers(
                hydrology: hydro,
                graph: x.grid,
                provinces: provs,
                cultureOfProvince: { pid in cultureByProvId[pid] ?? "chinese" },
                scale: r.scale.asNumber,
                seed: o.seed
            )
            // 记录江河名册至 world.custom.rivers（供地图注记与州郡详情调用）
            var riverRecords = [JS]()
            for br in hydro.branches where !br.isTributary || br.strahlerOrder >= 2 {
                guard let name = riverNames[br.id], !br.cells.isEmpty else { continue }
                let mid = br.cells[br.cells.count / 2]
                guard mid >= 0 && mid < x.grid.points.count else { continue }
                let rec = JS.object()
                rec.id = JS(br.id)
                rec.name = JS(name)
                rec.order = JS(br.strahlerOrder)
                rec.isTributary = JS(br.isTributary)
                rec.x = JS(x.grid.points[mid].0)
                rec.y = JS(x.grid.points[mid].1)
                riverRecords.append(rec)
            }
            r.world.custom.rivers = .array(riverRecords)

            // 识别大河沿线州郡：复用已算好的 sharedCellProvinces，赋予冲积肥沃度与渡河天险防御加成
            let cellProv = sharedCellProvinces
            var provRiverOrder = [Int: (order: Int, branchId: Int)]()
            for (c, pidx) in cellProv.enumerated() where pidx >= 0 && pidx < provs.count && c < hydro.strahler.count {
                let ord = Int(hydro.strahler[c])
                let bid = c < hydro.riverIdByCell.count ? hydro.riverIdByCell[c] : 0
                if ord >= 2 && bid > 0 {
                    if let old = provRiverOrder[pidx] {
                        if ord > old.order { provRiverOrder[pidx] = (ord, bid) }
                    } else {
                        provRiverOrder[pidx] = (ord, bid)
                    }
                }
            }
            var scProvIndex = [String: JS]()
            for sp in r.world.statecraft.provinces.asArray { scProvIndex[sp.provinceId.asString] = sp }
            for (pidx, info) in provRiverOrder {
                let pid = provs[pidx].id.asString
                let rName = riverNames[info.branchId] ?? "大川"
                if !r.terrainContext.isNull && !r.terrainContext.provinces[pid].isNull {
                    r.terrainContext.provinces[pid].hasMajorRiver = JS(true)
                    r.terrainContext.provinces[pid].riverName = JS(rName)
                    r.terrainContext.provinces[pid].riverOrder = JS(info.order)
                }
                if !r.upperCombat.isNull && !r.upperCombat.provinces[pid].isNull {
                    let cur = r.upperCombat.provinces[pid].storedDefense.optionalNumber ?? 1.0
                    let addDef = info.order >= 3 ? 0.36 : 0.24
                    r.upperCombat.provinces[pid].storedDefense = JS(max(cur, min(3.0, cur + addDef)))
                }
                if let sp = scProvIndex[pid] {
                    let fertMul = info.order >= 3 ? 1.24 : 1.15
                    let pop = (sp.population.asNumber * fertMul).rounded(.down)
                    let grain = (sp.grain.asNumber * (fertMul + 0.06)).rounded(.down)
                    sp.population = JS(max(100, pop))
                    sp.grain = JS(max(1000, grain))
                }
            }
        }
        try cancelFlag?.throwIfCancelled()
        let wantFitLabels = o.organicBorders || o.realisticGeography || o.historicalScenario != nil
            || o.heights != nil || o.layout != nil || o.customProvinces != nil || deferStaticsEncoding
        let map = CreationMap.buildWithDirect(
            x, run: r, elevations: effectiveHeights, seed: o.seed, template: o.template,
            historicalRegion: o.historicalScenario?.region,
            wastelandCells: wastelandCells,
            realisticHydrology: procHydrology,
            precomputedRivers: preparedRivers,
            precomputedCellProvinces: sharedCellProvinces,
            precomputedGrid: cachedGridClimate,
            climateConfig: climateCfg,
            wantDirectWorldMap: true,
            deferBase64: deferStaticsEncoding,
            fitLabels: wantFitLabels
        )
        sharedCellProvinces.removeAll(keepingCapacity: false)
        procHydrology = nil
        cachedGridClimate = nil
        try cancelFlag?.throwIfCancelled()
        if deferStaticsEncoding && map.worldMap != nil {
            let compactLG = CreationMap.compactLabelGrid(x.grid, elevations: effectiveHeights, cells: map.cells)
            prebuiltEngine?.attachBuiltMap(directMap: map.worldMap, labelGrid: compactLG, rawMapBinary: map.rawBinary, rawMapMeta: map.metaJS)
            return World(
                run: r,
                statics: statics,
                cityCount: r.world.provinces.length,
                travelGraph: builtTravelGraph,
                directWorldMap: map.worldMap,
                labelGrid: compactLG,
                rawMapBinary: map.rawBinary,
                rawMapMeta: map.metaJS,
                prebuiltEngine: prebuiltEngine
            )
        }
        statics.labelGrid = CreationMap.labelGrid(x.grid, elevations: effectiveHeights, cells: map.cells)
        statics.map = map.map
        prebuiltEngine?.attachBuiltMap(directMap: map.worldMap, labelGrid: nil, rawMapBinary: nil, rawMapMeta: nil)
        return World(run: r, statics: statics, cityCount: r.world.provinces.length, travelGraph: builtTravelGraph, directWorldMap: map.worldMap, prebuiltEngine: prebuiltEngine)
    }

    /// createCivilizationWorld47 + attachGovernment47（含开局军队位置）。nil：这片陆地放不下 `cityCount` 个州。
    static func opening(_ o: Options, doc: TerrainDocument, heights: [Int], count: Int, cityCount: Int, enabled: [String], worldId: String, runId: String) throws -> (run: JS, travel: CreationGeography.Graph, sea: SeaGraph)? {
        var ignoredFailure: CreationGeography.TravelBuildFailure? = nil
        guard let res = try openingWithNames(o, doc: doc, heights: heights, count: count, cityCount: cityCount, enabled: enabled, worldId: worldId, runId: runId, lastFailure: &ignoredFailure) else { return nil }
        positionOpeningArmies(res.run, doc: doc, heights: heights, travel: res.travel)
        return (res.run, res.travel, res.sea)
    }

    /// This is a founding decision, never a repair applied to a live army or a
    /// loaded save. The graph uses scaled coordinates, the water and pick meshes
    /// do not. Check both the exact target and its Float32 map representation.
    @discardableResult
    static func settleLakeSeats(_ run: JS, map: WorldMap, owners: [Int],
                                travel originalGraph: CreationGeography.Graph, lakes: LakeBarrier,
                                cancelFlag: CancellationFlag? = nil) throws -> CreationGeography.Graph {
        guard !lakes.isEmpty else { return originalGraph }
        var travel = originalGraph
        let provinces = run.world.provinces.asArray, scale = run.scale.asNumber
        guard scale.isFinite, scale > 0, map.cellCount == owners.count else {
            throw CreationError.message("湖岸坐标与当前地图不一致，请重新生成。")
        }
        func world(_ p: TravelPoint) -> TravelPoint { TravelPoint(x: p.x / scale, y: p.y / scale) }
        func rendered(_ p: TravelPoint) -> TravelPoint {
            TravelPoint(x: Double(Float(p.x)), y: Double(Float(p.y)))
        }
        var picker: CellPicker?
        for (i, city) in run.world.cities.asArray.enumerated() {
            if i.isMultiple(of: 128) { try cancelFlag?.throwIfCancelled() }
            let original = TravelPoint(x: city.position.x.asNumber, y: city.position.y.asNumber)
            let p = world(original)
            guard lakes.contains(p) || lakes.contains(rendered(p)) else { continue }
            guard provinces.indices.contains(i), travel.byProvince.indices.contains(i),
                  city.provinceId.asString == provinces[i].id.asString,
                  let initial = CreationGeography.locate(travel, original, province: i), initial.land else {
                throw CreationError.message("无法核对「\(city.name.asString)」的湖岸归属，请检查州郡划分。")
            }
            if picker == nil { picker = CellPicker(map: map) }
            func dry(_ q: TravelPoint) -> Bool {
                let point = world(q)
                guard !lakes.contains(point), !lakes.contains(rendered(point)),
                      let c = picker?.cell(atX: Float(point.x), y: Float(point.y)) else { return false }
                return map.isLand(c) && owners[c] == i
            }
            // A city at a wet face's dry edge is usable only if a real gate
            // leads to a dry land node. Don't invent a bridge to its centroid.
            func hasApproach(_ face: CreationGeography.Cell, _ q: TravelPoint) -> Bool {
                let at = world(q)
                var hasLandLink = false
                for link in face.links {
                    guard let other = travel.cells[link.to], other.land else { continue }
                    hasLandLink = true
                    let gate = world(link.gate), next = world(other.center)
                    if !lakes.contains(next), !lakes.blocks(at, gate), !lakes.blocks(gate, next) { return true }
                }
                // An isolated island may legitimately have no land approach.
                return !hasLandLink
            }
            // Prefer a dry face centre. Search the original connected group
            // only, never another province or a component beyond a sea link.
            var queue = [initial], seen: Set<Int> = [initial.id]
            var head = 0
            while head < queue.count {
                let cell = queue[head]
                head += 1
                for link in cell.links {
                    guard let next = travel.cells[link.to], next.land, next.province == i,
                          seen.insert(next.id).inserted else { continue }
                    queue.append(next)
                }
            }
            func distance(_ q: TravelPoint) -> Double { hypot(q.x - original.x, q.y - original.y) }
            var chosen: TravelPoint?
            var best = Double.infinity
            for face in queue {
                let q = face.center, d = distance(q)
                guard d < best, dry(q), hasApproach(face, q) else { continue }
                chosen = q
                best = d
            }
            // An extremely narrow bank may have no dry centroid. Test rays
            // towards vertices and shared gates in that case. Keep the same
            // containing face and nearest-node identity used by travel.bin.
            if chosen == nil {
                for face in queue {
                    for tip in face.polygon + face.links.map(\.gate) {
                        let dx = tip.x - face.center.x, dy = tip.y - face.center.y
                        for t in [0.35, 0.60, 0.80, 0.92, 0.98] {
                            let q = TravelPoint(x: face.center.x + dx * t, y: face.center.y + dy * t)
                            let d = distance(q)
                            guard d < best, dry(q), CreationGeography.inside(face, q), hasApproach(face, q) else { continue }
                            let radius = hypot(q.x - face.center.x, q.y - face.center.y)
                            guard travel.byProvince[i].allSatisfy({ id in
                                guard id != face.id, let other = travel.cells[id] else { return true }
                                return hypot(q.x - other.center.x, q.y - other.center.y) > radius + 0.001
                            }) else { continue }
                            chosen = q
                            best = d
                        }
                    }
                }
            }
            // At the tip of an island the terrain triangles and the selectable
            // shore can disagree. If both centroids are wet, try moving BOTH
            // nodes towards their existing dry gate. Never open a new edge.
            if chosen == nil, queue.count == 2, travel.byProvince[i].count == 2,
               let revised = dryIslandPair(queue, in: travel, scale: scale, lakes: lakes, dry: dry) {
                travel = revised
                chosen = queue.compactMap { revised.cells[$0.id]?.center }.min { distance($0) < distance($1) }
            }
            guard let q = chosen else {
                throw CreationError.message("「\(city.name.asString)」所在州郡缺少可达的湖岸城址，请调整州郡数或地图精度后重试。原地图未改动。")
            }
            city.position = Creation.point(q.x, q.y, 1)
            city.label = Creation.point(q.x, q.y, 1)
            provinces[i].center = Creation.point(q.x, q.y, 1)
            provinces[i].label = Creation.point(q.x, q.y, 1)
        }
        return travel
    }

    private static func dryIslandPair(_ pair: [CreationGeography.Cell], in graph: CreationGeography.Graph,
                                      scale: Double, lakes: LakeBarrier, dry: (TravelPoint) -> Bool) -> CreationGeography.Graph? {
        func world(_ p: TravelPoint) -> TravelPoint { TravelPoint(x: p.x / scale, y: p.y / scale) }
        func foot(_ face: CreationGeography.Cell, _ other: CreationGeography.Cell) -> TravelPoint? {
            let land = face.links.filter { graph.cells[$0.to]?.land == true }
            guard lakes.contains(world(face.center)), land.count == 1, let link = land.first, link.to == other.id,
                  let reverse = other.links.first(where: { $0.to == face.id }), reverse.gate == link.gate,
                  dry(link.gate) else { return nil }
            let gate = link.gate
            for t in [0.5, 0.25, 0.125, 0.0625, 0.03125] {
                let p = TravelPoint(x: gate.x + (face.center.x - gate.x) * t,
                                    y: gate.y + (face.center.y - gate.y) * t)
                guard dry(p), CreationGeography.inside(face, p),
                      !lakes.blocks(world(gate), world(p)) else { continue }
                return p
            }
            return nil
        }
        let a = pair[0], b = pair[1]
        guard let left = foot(a, b), let right = foot(b, a), left != right else { return nil }
        let moved = [a.id: left, b.id: right]
        // Recalculate both directions, including the sea neighbours. Copy touched
        // cells so that a later failure cannot partly mutate the supplied graph.
        var cells = graph.cells
        for id in Set([a.id, b.id] + (a.links + b.links).map(\.to)).sorted() {
            guard let old = graph.cells[id] else { return nil }
            let p = moved[id] ?? old.center
            let cell = CreationGeography.Cell(id: id, face: old.face, land: old.land, province: old.province,
                                              center: p, polygon: old.polygon)
            for edge in old.links {
                guard moved[id] != nil || moved[edge.to] != nil else { cell.links.append(edge); continue }
                guard let end = moved[edge.to] ?? graph.cells[edge.to]?.center else { return nil }
                let first = jsHypot(p.x - edge.gate.x, p.y - edge.gate.y)
                let last = jsHypot(end.x - edge.gate.x, end.y - edge.gate.y)
                cell.links.append(.init(to: edge.to, gate: edge.gate, distance: first + last, toGate: first))
            }
            cells[id] = cell
        }
        return .init(order: graph.order, cells: cells, byProvince: graph.byProvince)
    }

    private static func placeHistoricalCities(_ run: JS, scenario: HistoricalScenario, names: [String],
                                              map: WorldMap, owners: [Int], travel: CreationGeography.Graph,
                                              lakes: LakeBarrier, cancelFlag: CancellationFlag?) throws {
        let cities = run.world.cities.asArray, provinces = run.world.provinces.asArray
        let scale = run.scale.asNumber, width = Double(map.width), height = Double(map.height)
        guard names.count == cities.count, provinces.count == cities.count, scale > 0, map.cellCount == owners.count else { return }
        let picker = CellPicker(map: map)
        let anchors = AuthoredProvinceTopology.projectedAnchors(for: scenario, width: width, height: height, targetProvinceCount: names.count)
        func resolved(_ name: String) -> String {
            EraCityNameResolver.resolve(NamingCatalog.sanitizeMapCityName(name), year: scenario.year)
        }
        let hubs = Dictionary(grouping: anchors, by: { resolved($0.name) })
        let gazetteer = Dictionary(grouping: HistoricalBasemaps.globalCities(), by: { resolved($0.n) })
        let regionalCapitals = RegionalPlayfield.current == nil ? Set<String>() :
            Set(run.world.nations.asArray.map { $0.capitalId.asString })
        let scenarioPins = scenario.nations.map { nation in
            var coordinates = [resolved(nation.capitalName): (nation.capitalLon, nation.capitalLat)]
            for anchor in nation.anchors {
                let key = resolved(anchor.provinceName)
                if coordinates[key] == nil { coordinates[key] = (anchor.lon, anchor.lat) }
            }
            return coordinates
        }
        var sites = [[Int]](repeating: [], count: cities.count)
        for cell in owners.indices where sites.indices.contains(owners[cell]) && map.isLand(cell) {
            sites[owners[cell]].append(cell)
        }
        for (index, city) in cities.enumerated() where !sites[index].isEmpty {
            if index.isMultiple(of: 64) { try cancelFlag?.throwIfCancelled() }
            let origin = TravelPoint(x: city.position.x.asNumber, y: city.position.y.asNumber)
            guard let first = CreationGeography.locate(travel, origin, province: index), first.land else { continue }
            let name = resolved(names[index])
            let owner = Int(provinces[index].controller.asString.dropFirst(2)) ?? -1
            let center = HistoricalBasemaps.unproject(x: origin.x / scale, y: origin.y / scale,
                                                      region: scenario.region, width: width, height: height)
            func distance(_ lon: Double, _ lat: Double) -> Double { hypot(lon - center.lon, lat - center.lat) }
            func coordinate() -> (Double, Double)? {
                if scenarioPins.indices.contains(owner), let coordinate = scenarioPins[owner][name] { return coordinate }
                if let hub = hubs[name]?.first(where: { $0.ownerIndex == owner || $0.ownerIndex < 0 && distance($0.lon, $0.lat) <= 3.5 }) {
                    return (hub.lon, hub.lat)
                }
                guard let entry = gazetteer[name]?.min(by: { distance($0.lon, $0.lat) < distance($1.lon, $1.lat) }),
                      distance(entry.lon, entry.lat) <= 3.5 else { return nil }
                return (entry.lon, entry.lat)
            }
            let target: TravelPoint
            if let (lon, lat) = coordinate() {
                let projected = HistoricalBasemaps.project(lon: lon, lat: lat, region: scenario.region, width: width, height: height)
                target = TravelPoint(x: projected.x, y: projected.y)
            } else {
                target = TravelPoint(x: origin.x / scale, y: origin.y / scale)
                if let cell = picker.cell(atX: Float(target.x), y: Float(target.y)), owners[cell] == index,
                   map.isLand(cell), !lakes.contains(target) { continue }
            }
            var component: Set<Int> = [first.id]
            var queue = [first], head = 0
            while head < queue.count {
                for link in queue[head].links {
                    guard let next = travel.cells[link.to], next.land, next.province == index, component.insert(next.id).inserted else { continue }
                    queue.append(next)
                }
                head += 1
            }
            // A lake can leave a dry-looking triangle detached from the
            // district. The travel graph chooses the nearest face centre,
            // which need not be the face that contains the drawn capital.
            let isCapital = regionalCapitals.contains(city.id.asString)
            var reachable = Set<Int>()
            var shoreGroup = [Int: Int]()
            if isCapital && !lakes.isEmpty {
                func world(_ p: TravelPoint) -> TravelPoint { TravelPoint(x: p.x / scale, y: p.y / scale) }
                var seen = Set<Int>()
                var connected = Set<Int>()
                for face in queue where !seen.contains(face.id) && !lakes.contains(world(face.center)) {
                    var group = [face], pos = 0
                    seen.insert(face.id)
                    while pos < group.count {
                        let current = group[pos]
                        pos += 1
                        for edge in current.links {
                            guard component.contains(edge.to), !seen.contains(edge.to),
                                  let next = travel.cells[edge.to],
                                  !lakes.blocks(world(current.center), world(edge.gate)),
                                  !lakes.blocks(world(edge.gate), world(next.center)) else { continue }
                            group.append(next)
                            seen.insert(edge.to)
                        }
                    }
                    for member in group { shoreGroup[member.id] = face.id }
                    if group.count > reachable.count { reachable = Set(group.map(\.id)) }
                    // A river or lake may separate the capital from the largest
                    // group of faces. A smaller group is just as usable when
                    // it has a dry gate to the surrounding land network.
                    if group.contains(where: { cell in
                        cell.links.contains { edge in
                            guard let next = travel.cells[edge.to], next.province != index else { return false }
                            // A coastal group with a dry approach to a shore gate
                            // can serve an island seat. This adds no sea/land edges.
                            if !next.land {
                                return group.count > 1 && !lakes.blocks(world(cell.center), world(edge.gate))
                            }
                            return !lakes.blocks(world(cell.center), world(edge.gate)) &&
                                !lakes.blocks(world(edge.gate), world(next.center))
                        }
                    }) { connected.formUnion(group.map(\.id)) }
                }
                if !connected.isEmpty { reachable = connected }
            }
            func valid(_ point: TravelPoint) -> Bool {
                let rendered = TravelPoint(x: Double(Float(point.x)), y: Double(Float(point.y)))
                guard let cell = picker.cell(atX: Float(point.x), y: Float(point.y)), owners[cell] == index, map.isLand(cell),
                      !lakes.contains(point), !lakes.contains(rendered),
                      let face = CreationGeography.locate(travel, TravelPoint(x: point.x * scale, y: point.y * scale), province: index),
                      component.contains(face.id) else { return false }
                if !reachable.isEmpty {
                    guard reachable.contains(face.id) else { return false }
                    var nearest = face
                    var distance = Double.infinity
                    for id in travel.byProvince[index] {
                        guard let candidate = travel.cells[id] else { continue }
                        let d = hypot(candidate.center.x - point.x * scale, candidate.center.y - point.y * scale)
                        if d < distance { nearest = candidate; distance = d }
                    }
                    guard reachable.contains(nearest.id), shoreGroup[nearest.id] == shoreGroup[face.id],
                          !lakes.blocks(point, TravelPoint(x: nearest.center.x / scale, y: nearest.center.y / scale)) else { return false }
                }
                guard !lakes.blocks(point, TravelPoint(x: face.center.x / scale, y: face.center.y / scale)) else { return false }
                if isCapital, let field = RegionalPlayfield.current {
                    for p in [point, rendered] {
                        guard let ll = field.projection.coordinates(x: p.x, y: p.y, width: width, height: height),
                              field.coast.surface(lon: ll.lon, lat: ll.lat) == .land else { return false }
                    }
                }
                return true
            }
            var bestPoint: TravelPoint?
            var bestDistance = Double.infinity
            func consider(_ point: TravelPoint) {
                let delta = hypot(target.x - point.x, target.y - point.y)
                if delta < bestDistance && valid(point) { bestPoint = point; bestDistance = delta }
            }
            consider(target)
            if bestPoint == nil {
                for cell in sites[index] {
                    consider(TravelPoint(x: Double(map.sites[2 * cell]), y: Double(map.sites[2 * cell + 1])))
                }
            }
            if bestPoint == nil {
                for face in queue { consider(TravelPoint(x: face.center.x / scale, y: face.center.y / scale)) }
            }
            if bestPoint == nil {
                for face in queue {
                    for vertex in face.polygon {
                        for fraction in [0.45, 0.75, 0.95] {
                            consider(TravelPoint(x: (face.center.x + (vertex.x - face.center.x) * fraction) / scale,
                                                 y: (face.center.y + (vertex.y - face.center.y) * fraction) / scale))
                        }
                    }
                }
            }
            // Clipped shore triangles and a province's selectable cells can
            // disagree near an edge. Try the closest point just inside each
            // reachable edge before accepting a distant cell centre.
            if isCapital, let field = RegionalPlayfield.current, bestDistance > 0.001 {
                func refine(_ point: TravelPoint) {
                    guard hypot(target.x - point.x, target.y - point.y) < bestDistance,
                          let ll = field.projection.coordinates(x: point.x, y: point.y, width: width, height: height),
                          field.coast.surface(lon: ll.lon, lat: ll.lat) == .land else { return }
                    consider(point)
                }
                if let safe = bestPoint {
                    for step in 1..<16 {
                        let t = Double(step) / 16
                        refine(TravelPoint(x: target.x + (safe.x - target.x) * t,
                                           y: target.y + (safe.y - target.y) * t))
                    }
                }
                let tx = target.x * scale, ty = target.y * scale
                for face in queue where reachable.isEmpty || reachable.contains(face.id) {
                    // At a winding shore the closest polygon edge may have
                    // no dry route. Sample toward each nearby dry centroid.
                    for fraction in [0.03125, 0.0625, 0.125, 0.25, 0.5, 0.75] {
                        refine(TravelPoint(x: target.x + (face.center.x / scale - target.x) * fraction,
                                           y: target.y + (face.center.y / scale - target.y) * fraction))
                    }
                    guard var a = face.polygon.last else { continue }
                    for b in face.polygon {
                        let dx = b.x - a.x, dy = b.y - a.y
                        let ratio = ((tx - a.x) * dx + (ty - a.y) * dy) / max(dx * dx + dy * dy, 1e-12)
                        let t = min(1.0, max(0.0, ratio))
                        let x = a.x + dx * t, y = a.y + dy * t
                        a = b
                        guard hypot(tx - x, ty - y) < bestDistance * scale else { continue }
                        for inset in [0.015, 0.25] {
                            refine(TravelPoint(x: (x + (face.center.x - x) * inset) / scale,
                                               y: (y + (face.center.y - y) * inset) / scale))
                        }
                    }
                }
                // Keep every trial on a verified dry approach. A trial that
                // fails cannot replace the last safe, reachable capital.
                if let safe = bestPoint {
                    var low = 0.0, high = 1.0
                    for _ in 0..<9 {
                        let t = (low + high) / 2, before = bestDistance
                        refine(TravelPoint(x: target.x + (safe.x - target.x) * t,
                                           y: target.y + (safe.y - target.y) * t))
                        if bestDistance < before { high = t } else { low = t }
                    }
                }
            }
            if let chosen = bestPoint {
                city.position = Creation.point(chosen.x, chosen.y, scale)
                city.label = Creation.point(chosen.x, chosen.y, scale)
            }
        }
    }

    private typealias OpeningResult = (run: JS, travel: CreationGeography.Graph, sea: SeaGraph, provinceNames: [String]?,
                                       popDensities: [UInt8]?, wastelandCells: [Bool]?, cellProvinces: [Int])

    private static func openingWithNames(
        _ o: Options,
        doc: TerrainDocument,
        heights: [Int],
        count: Int,
        cityCount: Int,
        enabled: [String],
        worldId: String,
        runId: String,
        surface knownSurface: Climate.Surface? = nil,
        importedOwnerMask: [Int8]? = nil,
        importedPopDensity: [UInt8]? = nil,
        precomputedScenarioGIS: HistoricalBasemaps.BakedScenarioGIS? = nil,
        precomputedSynthMask: [Int8]? = nil,
        climateConfig: CreationClimateConfig? = nil,
        cancelFlag: CancellationFlag? = nil,
        stageProgress: ((CreationProgress) -> Void)? = nil,
        lastFailure: inout CreationGeography.TravelBuildFailure?
    ) throws -> OpeningResult? {
        try cancelFlag?.throwIfCancelled()
        let surface = knownSurface ?? Climate.surface(doc, elevations: heights, config: climateConfig)
        var regions: [Regions.Region]
        let partFaces: [Regions.Face]
        var layout: (seeds: [Int], owners: [Int])
        let admin = o.historicalScenario.flatMap {
            AdminContourAtlas.sampleAdminUnitIds(region: $0.region, points: doc.points, width: doc.width, height: doc.height)
        }
        var anchoredNames: [String?]?
        var historicalProvinceNames: [String]? = nil
        var historicalPopDensities: [UInt8]? = nil
        var wastelandCells: [Bool]? = nil

        let customCells = o.customProvinces ?? o.historicalScenario?.customProvinceCells
        if let customCells {
            guard let customPart = Regions.fromCellAssignment(doc, elevations: heights, cellProvinces: customCells,
                                                              surface: surface, cancelFlag: cancelFlag) else {
                try cancelFlag?.throwIfCancelled()
                throw CreationError.message("手绘州界未能在陆地上形成州郡，请检查州界或改用自动划分。")
            }
            regions = customPart.regions
            partFaces = customPart.faces
            let effCount = max(2, min(count, regions.count))
            if let l = o.layout {
                layout = l
            } else if let sc = o.historicalScenario {
                let built = HistoricalScenarios.buildLayout(scenario: sc, regions: regions, width: doc.width, height: doc.height)
                layout = (built.seeds, built.owners)
                historicalProvinceNames = built.provinceNames
            } else {
                layout = o.organicBorders ? Opening.organicLayout(regions, count: effCount, seed: o.seed) : Opening.layout(regions, count: effCount)
            }
        } else if let sc = o.historicalScenario, o.layout == nil, let mask = importedOwnerMask {
            guard mask.count == doc.points.count,
                  let borderPart = Regions.partitionWithinBordersWithFaces(
                    doc, elevations: heights, ownerMask: mask, cities: cityCount,
                    surface: surface,
                    historicalRegion: sc.region, popDensity: importedPopDensity,
                    authoredAnchors: AuthoredProvinceTopology.projectedAnchors(for: sc, width: doc.width, height: doc.height),
                    adminUnitIds: admin?.unitIds,
                    cancelFlag: cancelFlag
                  ) else {
                // Retry this imported boundary at the next province count. Never
                // substitute an unrelated historical or synthesized border.
                try cancelFlag?.throwIfCancelled()
                return nil
            }
            // v18.0.0 外部导入舆图（MapChart / PNG / GeoJSON / SVG）真实按导入边界切分州郡与归属，不再丢弃导入地图！
            regions = borderPart.regions
            partFaces = borderPart.faces
            if mask.contains(-2) {
                wastelandCells = mask.map { $0 == -2 }
            }
            var lockedOwners = borderPart.owners
            let seeds = HistoricalScenarios.pickSeedsForLockedOwners(
                scenario: sc,
                regions: regions,
                owners: &lockedOwners,
                width: doc.width,
                height: doc.height
            )
            layout = (seeds, lockedOwners)
            anchoredNames = borderPart.anchoredNames
            if let popArr = importedPopDensity {
                var densities = [UInt8]()
                densities.reserveCapacity(regions.count)
                for reg in regions {
                    var sum = 0, cnt = 0
                    var seenVerts = Set<Int>()
                    for fi in reg.members where fi >= 0 && fi < borderPart.faces.count {
                        for v in borderPart.faces[fi].source where v >= 0 && v < popArr.count && seenVerts.insert(v).inserted {
                            let d = Int(popArr[v])
                            if d > 0 { sum += d; cnt += 1 }
                        }
                    }
                    densities.append(UInt8(cnt > 0 ? max(10, min(255, (sum + cnt / 2) / cnt)) : 90))
                }
                historicalPopDensities = densities
            }
        } else if let sc = o.historicalScenario,
                  o.layout == nil,
                  let gis = precomputedScenarioGIS ?? (
                    (HistoricalBasemaps.bakedHeights(region: sc.region, expectedCount: doc.points.count) != nil
                        || HistoricalBasemaps.bakedHeights(region: sc.region, expectedCount: 19_928) != nil)
                    ? (HistoricalBasemaps.bakedScenarioGIS(id: sc.id, expectedCount: doc.points.count)
                        .flatMap { ($0.ownerMask.count == doc.points.count && $0.nationCount == sc.nations.count) ? $0 : nil }
                        ?? (doc.points.count != 19_928
                            ? HistoricalBasemaps.upsampleScenarioGISFrom20K(
                                id: sc.id,
                                region: sc.region,
                                points: doc.points,
                                targetElevations: heights,
                                width: doc.width,
                                height: doc.height,
                                cancelFlag: cancelFlag
                            )
                            : nil))
                    : nil
                  ),
                  gis.ownerMask.count == doc.points.count,
                  gis.nationCount == sc.nations.count,
                  let borderPart = Regions.partitionWithinBordersWithFaces(
                    doc, elevations: heights, ownerMask: gis.ownerMask, cities: cityCount,
                    surface: surface,
                    historicalRegion: sc.region, popDensity: gis.popDensity,
                    authoredAnchors: AuthoredProvinceTopology.projectedAnchors(for: sc, width: doc.width, height: doc.height, targetProvinceCount: cityCount),
                    adminUnitIds: admin?.unitIds,
                    cancelFlag: cancelFlag
                  ) {
            regions = borderPart.regions
            partFaces = borderPart.faces
            if gis.ownerMask.contains(-2) {
                wastelandCells = gis.ownerMask.map { $0 == -2 }
            }
            var lockedOwners = borderPart.owners
            let seeds = HistoricalScenarios.pickSeedsForLockedOwners(
                scenario: sc,
                regions: regions,
                owners: &lockedOwners,
                width: doc.width,
                height: doc.height
            )
            layout = (seeds, lockedOwners)
            anchoredNames = borderPart.anchoredNames
            // 按每个州郡所属三角面的源网格顶点计算真实人口/工业密度均值（10...255）
            var densities = [UInt8]()
            densities.reserveCapacity(regions.count)
            let popArr = gis.popDensity
            for reg in regions {
                var sum = 0
                var cnt = 0
                var seenVerts = Set<Int>()
                for fi in reg.members where fi >= 0 && fi < borderPart.faces.count {
                    for v in borderPart.faces[fi].source where v >= 0 && v < popArr.count && seenVerts.insert(v).inserted {
                        let d = Int(popArr[v])
                        if d > 0 {
                            sum += d
                            cnt += 1
                        }
                    }
                }
                let avg = cnt > 0 ? max(10, min(255, (sum + cnt / 2) / cnt)) : 80
                densities.append(UInt8(avg))
            }
            historicalPopDensities = densities
        } else if let sc = o.historicalScenario,
                  o.layout == nil,
                  sc.region != .custom,
                  !sc.nations.isEmpty,
                  sc.nations.count <= 120,
                  let synthMask = precomputedSynthMask ?? {
                      let m = AuthoredProvinceTopology.synthesizeAnchorOwnerMask(
                          for: sc, document: doc, elevations: heights
                      )
                      return m.count == doc.points.count ? m : nil
                  }(),
                  let borderPart = Regions.partitionWithinBordersWithFaces(
                      doc, elevations: heights, ownerMask: synthMask, cities: {
                          let playable = synthMask.reduce(0) { $0 + ($1 >= 0 ? 1 : 0) }
                          let gran = sc.provinceGranularity.flatMap(AuthoredProvinceTopology.ProvinceGranularity.init(rawValue:)) ?? o.provinceGranularity
                          let dyn = AuthoredProvinceTopology.adaptiveProvinceTarget(for: sc, playableLandCells: max(120, playable), meshPoints: doc.points.count, granularity: gran)
                          return max(sc.nations.count * 2, min(cityCount, dyn))
                      }(),
                      surface: surface,
                      historicalRegion: sc.region,
                      authoredAnchors: AuthoredProvinceTopology.projectedAnchors(for: sc, width: doc.width, height: doc.height, targetProvinceCount: cityCount),
                      adminUnitIds: admin?.unitIds,
                      cancelFlag: cancelFlag
                  ) {
            // v24.0.0：全资料片与工坊历史剧本接入「地貌/山脉/大河/跨海阻隔测地线真实国界 + 无人区(-2) + HoI4级动态细致分州」！
            regions = borderPart.regions
            partFaces = borderPart.faces
            if synthMask.contains(-2) {
                wastelandCells = synthMask.map { $0 == -2 }
            }
            var lockedOwners = borderPart.owners
            let seeds = HistoricalScenarios.pickSeedsForLockedOwners(
                scenario: sc,
                regions: regions,
                owners: &lockedOwners,
                width: doc.width,
                height: doc.height
            )
            layout = (seeds, lockedOwners)
            anchoredNames = borderPart.anchoredNames
        } else {
            guard let part = Regions.partition(doc, elevations: heights, cities: cityCount, surface: surface, balanceAreas: o.layout == nil && (o.organicBorders || o.historicalScenario != nil), cancelFlag: cancelFlag) else { return nil }
            regions = part.regions
            partFaces = part.faces
            let effCount = max(2, min(count, regions.count))
            if let l = o.layout {
                layout = l
            } else if let sc = o.historicalScenario {
                let built = HistoricalScenarios.buildLayout(scenario: sc, regions: regions, width: doc.width, height: doc.height)
                layout = (built.seeds, built.owners)
                historicalProvinceNames = built.provinceNames
            } else {
                layout = o.organicBorders ? Opening.organicLayout(regions, count: effCount, seed: o.seed) : Opening.layout(regions, count: effCount)
            }
        }
        if let l = o.layout, l.owners.count != regions.count || l.seeds.contains(where: { $0 < 0 || $0 >= regions.count }) { throw CreationError.message("国家领土布局无效，原稿未改动。") }
        func restoreSelectableCells(_ cells: inout [Int]) {
            if let scenario = o.historicalScenario, scenario.region != .custom, customCells == nil, anchoredNames != nil {
                var counts = [Int](repeating: 0, count: regions.count)
                for owner in cells where counts.indices.contains(owner) { counts[owner] += 1 }
                let nationMask = importedOwnerMask ?? precomputedScenarioGIS?.ownerMask ?? precomputedSynthMask
                for province in regions.indices where counts[province] == 0 {
                    let region = regions[province]
                    let nation = layout.owners[province]
                    var bestCell: Int?, best = Double.infinity
                    for member in region.members {
                        for cell in partFaces[member].source where cells.indices.contains(cell) && heights[cell] >= 20 {
                            let donor = cells[cell]
                            guard counts.indices.contains(donor), counts[donor] > 1,
                                  layout.owners[donor] == nation || nationMask?[cell] == Int8(exactly: nation) else { continue }
                            let point = doc.points[cell]
                            let distance = hypot(point.0 - region.center.0, point.1 - region.center.1)
                            if distance < best { bestCell = cell; best = distance }
                        }
                    }
                    if let cell = bestCell {
                        counts[cells[cell]] -= 1
                        cells[cell] = province
                        counts[province] += 1
                    }
                }
            }
        }
        // A region centre can be hundreds of kilometres away from a real seat
        // on a small world map. Resolve the same playable cells used by the
        // picker first. A capital may move within its own nation only.
        var regionalCells: [Int]?
        if let field = RegionalPlayfield.current, let sc = o.historicalScenario,
           field.scenarioID == sc.id, anchoredNames != nil, customCells == nil, o.layout == nil {
            var coverage = CreationStatics.cellProvinces(doc, elevations: heights, regions: regions,
                                                          wastelandCells: wastelandCells, faces: partFaces)
            restoreSelectableCells(&coverage)
            var counts = [Int](repeating: 0, count: regions.count)
            for c in coverage where counts.indices.contains(c) { counts[c] += 1 }
            let reserved = Set(field.capitalCells.values)
            for nation in layout.seeds.indices {
                guard let site = field.capitalCells[nation], coverage.indices.contains(site),
                      sc.nations.indices.contains(nation), heights[site] >= 20 else { continue }
                let p = coverage[site]
                guard layout.owners.indices.contains(p) else { continue }
                if layout.owners[p] == nation { layout.seeds[nation] = p }
                let cap = sc.nations[nation]
                guard importedOwnerMask == nil, field.geography?.ownerMask[site] == Int8(exactly: nation),
                      field.coast.surface(lon: cap.capitalLon, lat: cap.capitalLat) == .land,
                      let projected = field.projection.point(lon: cap.capitalLon, lat: cap.capitalLat,
                                                              width: doc.width, height: doc.height) else { continue }
                let point = TravelPoint(x: projected.x, y: projected.y)
                func containsSeat(_ index: Int) -> Bool {
                    regions[index].members.contains { m in
                        CreationGeography.contains(partFaces[m].ring.map { TravelPoint(x: $0.x, y: $0.y) }, point)
                    }
                }
                // The selectable mesh uses nearest sites. Travel uses clipped
                // triangles, which need not have that site among their vertices.
                // Accept only an actual containing land face of the same nation.
                guard !containsSeat(p), let match = regions.indices.first(where: {
                    layout.owners[$0] == nation && containsSeat($0)
                }) else { continue }
                let oldOwner = layout.owners[p]
                guard oldOwner == nation || (field.scenarioID == "zhanguo_260bce" && cap.id == "chu") else { continue }
                if counts[p] == 1 {
                    // Prefer a spare corner of the same country. When only
                    // one point exists for two domestic districts, give that
                    // point to the actual capital. Never increase the number
                    // of districts without a selectable point.
                    let corners = regions[p].members.flatMap { partFaces[$0].source }
                    let spare = corners.filter { i in
                        let donor = coverage[i]
                        return !reserved.contains(i) && heights[i] >= 20 &&
                            counts.indices.contains(donor) && counts[donor] > 1 &&
                            layout.owners[donor] == oldOwner && field.geography?.ownerMask[i] == Int8(exactly: oldOwner)
                    }.min { a, b in
                        let c = regions[p].center
                        return hypot(doc.points[a].0 - c.0, doc.points[a].1 - c.1) <
                            hypot(doc.points[b].0 - c.0, doc.points[b].1 - c.1)
                    }
                    if let spare {
                        counts[coverage[spare]] -= 1
                        counts[p] += 1
                        coverage[spare] = p
                    } else if oldOwner != nation || counts[match] != 0 { continue }
                }
                counts[p] -= 1
                counts[match] += 1
                coverage[site] = match
                layout.seeds[nation] = match
            }
            // A small border province can have land triangles but no selectable
            // site at this resolution. Assign the capital before naming and
            // building travel, using only dry cells already owned by its nation.
            for nation in layout.seeds.indices where sc.nations.indices.contains(nation) {
                let original = layout.seeds[nation]
                guard counts.indices.contains(original), counts[original] == 0 else { continue }
                let seat = sc.nations[nation]
                guard let target = field.projection.point(lon: seat.capitalLon, lat: seat.capitalLat,
                                                          width: doc.width, height: doc.height) else { continue }
                var best = Double.infinity
                for cell in coverage.indices where heights[cell] >= 20 {
                    let candidate = coverage[cell]
                    guard layout.owners.indices.contains(candidate), layout.owners[candidate] == nation else { continue }
                    let p = doc.points[cell]
                    let d = hypot(p.0 - target.x, p.1 - target.y)
                    if d < best {
                        best = d
                        layout.seeds[nation] = candidate
                    }
                }
            }
            if importedOwnerMask == nil {
                Regions.alignCapitalFaces(&regions, faces: partFaces, coverage: &coverage,
                                          field: field, scenario: sc, seeds: &layout.seeds, owners: layout.owners, doc: doc)
            }
            regionalCells = coverage
        }
        let preferredCultures = o.historicalScenario?.nations.map(\.culture)
        guard let r = Creation.base(regions: regions, seeds: layout.seeds, owners: layout.owners, width: doc.width, height: doc.height, worldId: worldId, runId: runId,
                                    relations: "peace", mode: o.naming == "culture-generated" ? "culture-generated" : "historical-names", enabled: enabled, cultures: Founding.cultures, preferredCultures: preferredCultures)
        else { throw CreationError.message("新世界国家、城市或关系配置无效。") }
        Creation.attachFamilies(r); Creation.attachOrigins(r); Creation.attachNobility(r)
        r.reigns47 = .object(); r.stateTraits47 = .object()
        // attachGovernment47。
        let scale = r.scale.asNumber
        let g = OpeningGovernment.provinceGeography(doc, elevations: heights, provinces: r.world.provinces.asArray, scale: scale, surface: surface)
        OpeningGovernment.attach(r, terrain: g.terrain, cells: g.cells, combat: g.combat, skipFoundingArmies: o.historicalScenario != nil)
        try cancelFlag?.throwIfCancelled()
        stageProgress?(.travel)
        let provinces = r.world.provinces.asArray
        let sea = SeaGraph(doc, elevations: heights, provinces: provinces, blockedRegion: o.historicalScenario?.region, cancelFlag: cancelFlag)
        try cancelFlag?.throwIfCancelled()
        var preFaceProvince = [Int](repeating: -1, count: partFaces.count)
        for (ri, reg) in regions.enumerated() {
            for fi in reg.members where fi >= 0 && fi < preFaceProvince.count {
                preFaceProvince[fi] = ri
            }
        }
        let travel: CreationGeography.Graph
        switch CreationGeography.buildTravelDetailed(doc, elevations: heights, provinces: provinces, sea: sea, allowWasteland: wastelandCells != nil, precomputedFaces: partFaces, precomputedFaceProvince: preFaceProvince, cancelFlag: cancelFlag) {
        case .success(let g):
            travel = g
        case .failure(.cancelled):
            throw CancellationError()
        case .failure(let reason):
            lastFailure = reason
            return nil
        }
        try cancelFlag?.throwIfCancelled()
        var cells = regionalCells ?? CreationStatics.cellProvinces(doc, elevations: heights, provinces: provinces, scale: scale,
                                                   wastelandCells: wastelandCells, precomputedTravel: travel)
        if regionalCells == nil { restoreSelectableCells(&cells) }
        if let scenario = o.historicalScenario, let anchoredNames {
            historicalProvinceNames = HistoricalScenarios.assignProvinceNames(
                scenario: scenario, regions: regions, owners: layout.owners, seeds: layout.seeds,
                width: doc.width, height: doc.height, anchoredNames: anchoredNames,
                adminUnitIds: admin?.unitIds, adminNames: admin?.names, cellProvinces: cells
            )
        }
        return (r, travel, sea, historicalProvinceNames, historicalPopDensities, wastelandCells, cells)
    }

    private static func positionOpeningArmies(_ r: JS, doc: TerrainDocument, heights: [Int], travel: CreationGeography.Graph) {
        let binding = CreationGeography.binding(doc, elevations: heights, provinces: r.world.provinces.asArray)
        let positions = CreationGeography.armyPositions(r, graph: travel, binding: binding)
        // 政府段各字段按网页的顺序排在整局末尾。
        let staged: [(String, JS)] = [("units", r.units), ("tactics", r.tactics), ("terrainContext", r.terrainContext), ("upperCombat", r.upperCombat), ("finance", r.finance),
                                      ("economy", r.economy), ("destiny", r.destiny), ("armyPositions", positions), ("governmentOpening", r.governmentOpening)]
        for (k, _) in staged { r.delete(k) }
        for (k, v) in staged { r[k] = v }
    }
}
