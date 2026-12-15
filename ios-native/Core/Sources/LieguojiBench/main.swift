import Foundation
import LieguojiCore
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// v20.0.0（M1-01）/ v21.0.0（M2-03）离线确定性性能基准 & 多剧本平衡审计 CLI：
/// 1. 性能基准模式（默认）：量化 `LieguojiCore` 在真实世界档下的 `ms/day`、状态序列化耗时与分段热点剖析；
/// 2. 剧本平衡审计模式（`--audit-scenarios`）：对官方历史剧本执行全量建世、真实行政锚点体检与 N 天确定性推演平衡报告。
///
/// 用法：
///   swift run -c release --package-path ios-native/Core LieguojiBench [--days 120] [--world-path <path>] [--mode json|native|binary]
///   swift run -c release --package-path ios-native/Core LieguojiBench --audit-scenarios [--days 90] [--scenarios china_1931,ww2_europe_1939,sanguo_208,sengoku_1560]
struct BenchConfig {
    var days: Int = 120
    var worldPath: String? = nil
    var resourcesPath: String? = nil
    var mode: String = "json"
    var auditScenarios: Bool = false
    var benchCreate: Bool = false
    var tier: MapResolutionTier = .standard20K
    var hotpackRoot: String? = nil
    var granularity: AuthoredProvinceTopology.ProvinceGranularity = .ultraFine
    var maxRssMB: Int = 0
    var maxCreateSec: Double = 0
    var scenariosExplicit: Bool = false
    var scenarioIds: [String] = ["china_1931", "ww2_europe_1939", "sanguo_208", "sengoku_1560"]
}

#if os(Linux)
@_silgen_name("malloc_trim")
private func linuxMallocTrim(_ pad: UInt) -> Int32
#endif

private func trimAllocatorBetweenBenchCases() {
    #if os(Linux)
    _ = linuxMallocTrim(0)
    #endif
}

func peakMemoryMB() -> Int {
    #if os(Linux)
    if let status = try? String(contentsOfFile: "/proc/self/status", encoding: .utf8) {
        for line in status.split(separator: "\n") where line.hasPrefix("VmHWM:") {
            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            if parts.count >= 2, let kb = Int(parts[1]) {
                return (kb + 511) / 1024
            }
        }
    }
    return 0
    #elseif canImport(Darwin)
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size) / 4
    let kr = withUnsafeMutablePointer(to: &info) { ptr in
        ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
            task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
        }
    }
    guard kr == KERN_SUCCESS else { return 0 }
    return Int(info.phys_footprint / (1024 * 1024))
    #else
    return 0
    #endif
}

func parseArgs(_ argv: [String]) -> BenchConfig {
    var cfg = BenchConfig()
    var i = 1
    while i < argv.count {
        switch argv[i] {
        case "--days":
            if i + 1 < argv.count, let v = Int(argv[i + 1]) { cfg.days = max(1, min(3650, v)); i += 1 }
        case "--world-path":
            if i + 1 < argv.count { cfg.worldPath = argv[i + 1]; i += 1 }
        case "--resources":
            if i + 1 < argv.count { cfg.resourcesPath = argv[i + 1]; i += 1 }
        case "--mode":
            if i + 1 < argv.count { cfg.mode = argv[i + 1]; i += 1 }
        case "--audit-scenarios":
            cfg.auditScenarios = true
        case "--bench-create":
            cfg.benchCreate = true
        case "--tier":
            if i + 1 < argv.count, let t = MapResolutionTier(rawValue: argv[i + 1].lowercased()) {
                cfg.tier = t
                i += 1
            }
        case "--hotpack-root":
            if i + 1 < argv.count { cfg.hotpackRoot = argv[i + 1]; i += 1 }
        case "--granularity":
            if i + 1 < argv.count {
                let raw = argv[i + 1].lowercased()
                if raw == "standard" { cfg.granularity = .standard }
                else if raw == "fine" { cfg.granularity = .fine }
                else if raw == "ultra" || raw == "ultrafine" || raw == "ultra_fine" { cfg.granularity = .ultraFine }
                i += 1
            }
        case "--max-rss-mb":
            if i + 1 < argv.count, let v = Int(argv[i + 1]) { cfg.maxRssMB = max(0, v); i += 1 }
        case "--max-create-sec":
            if i + 1 < argv.count, let v = Double(argv[i + 1]) { cfg.maxCreateSec = max(0, v); i += 1 }
        case "--scenarios":
            if i + 1 < argv.count {
                cfg.scenariosExplicit = true
                let raw = argv[i + 1]
                if raw == "all" {
                    cfg.scenarioIds = HistoricalScenarios.allScenarios.filter(\.isOfficial).map(\.id)
                } else {
                    cfg.scenarioIds = raw.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                }
                i += 1
            }
        default:
            break
        }
        i += 1
    }
    return cfg
}

func resolveDefaultPaths() -> (resources: URL, world: URL) {
    let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    let candidates = [
        cwd.appendingPathComponent("ios-native"),
        cwd.deletingLastPathComponent(),
        cwd
    ]
    for base in candidates {
        let res = base.appendingPathComponent("Resources")
        let world = base.appendingPathComponent("Core/Tests/LieguojiCoreTests/Golden/big-world.json")
        if FileManager.default.fileExists(atPath: res.path) && FileManager.default.fileExists(atPath: world.path) {
            return (res, world)
        }
    }
    return (
        cwd.appendingPathComponent("ios-native/Resources"),
        cwd.appendingPathComponent("ios-native/Core/Tests/LieguojiCoreTests/Golden/big-world.json")
    )
}

func loadCreationInputs(resources: URL) throws -> CreationMap.Inputs {
    try NativeEngine.loadCatalogs(
        traits: Data(contentsOf: resources.appendingPathComponent("Catalog/traits.json")),
        nobleCultures: Data(contentsOf: resources.appendingPathComponent("Catalog/noble-cultures.json")),
        cultures: Data(contentsOf: resources.appendingPathComponent("World/cultures.json"))
    )
    try OpeningGovernment.loadResources(Data(contentsOf: resources.appendingPathComponent("Catalog/biome-resources.json")))
    let atlasDir = resources.appendingPathComponent("HistoricalAtlas")
    HistoricalBasemaps.registerDefaultAtlasDirectory(atlasDir)
    HistoricalBasemaps.loadAtlasDirectory(atlasDir)
    let worldDir = resources.appendingPathComponent("World")
    return CreationMap.Inputs(
        base: try WorldMap.load(directory: worldDir),
        grid: try TerrainGraph(data: Data(contentsOf: worldDir.appendingPathComponent("grid20k.bin"))),
        edges: try CreationMap.GridEdges(data: Data(contentsOf: worldDir.appendingPathComponent("edges20k.bin"))),
        document: try TerrainDocument(data: Data(contentsOf: worldDir.appendingPathComponent("doc20k.bin")))
    )
}

// The command-line executable does not carry the iOS application's bundle.
// Load the actual atlas under --resources and fail if an official frame is missing.
private func withBenchmarkMap<T>(_ scenario: HistoricalScenario?, inputs: CreationMap.Inputs,
                                 resources: URL, run: () throws -> T) throws -> T {
    guard let scenario, scenario.usesRegionalCoastline else { return try run() }
    let atlas = resources.appendingPathComponent("HistoricalAtlas")
    guard let field = RegionalPlayfield.prepare(scenario, document: inputs.document, atlas: atlas) else {
        throw NSError(domain: "LieguojiBench", code: 1, userInfo: [
            NSLocalizedDescriptionKey: "Missing regional map for \(scenario.id) in \(atlas.path)"
        ])
    }
    print("BENCH_MAP case=\(scenario.id) region=\(field.projection.region.rawValue) cells=\(field.heights.count)")
    return try field.withMap(run)
}

func runScenarioAudit(cfg: BenchConfig, resources: URL) throws {
    let inputs = try loadCreationInputs(resources: resources)
    let dag = HistoricalEvents.validateCatalog()
    print(String(
        format: "EVENT_DAG_AUDIT total=%d situation=%d causal=%d chronicle=%d maxDepth=%d errors=%d warnings=%d",
        dag.totalEvents, dag.situationCount, dag.causalCount, dag.chronicleCount,
        dag.maxDagDepth, dag.errors.count, dag.warnings.count
    ))
    for id in cfg.scenarioIds {
        guard let sc = HistoricalScenarios.scenario(id: id) else {
            fputs("LieguojiBench: unknown scenario '\(id)'\n", stderr)
            continue
        }
        let t0 = Date()
        let report = try withBenchmarkMap(sc, inputs: inputs, resources: resources) {
            try ScenarioBalanceAuditor.audit(
                scenario: sc,
                days: cfg.days,
                seed: "ci-audit-\(id)",
                route: "historical",
                inputs: inputs
            )
        }
        let wallMs = Date().timeIntervalSince(t0) * 1000.0
        print(String(format: "%@ wallMs=%.1f", report.summaryLine, wallMs))
    }
}

func currentMemoryMB() -> Int {
    #if os(Linux)
    if let status = try? String(contentsOfFile: "/proc/self/status", encoding: .utf8) {
        for line in status.split(separator: "\n") where line.hasPrefix("VmRSS:") {
            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            if parts.count >= 2, let kb = Int(parts[1]) {
                return (kb + 511) / 1024
            }
        }
    }
    return 0
    #else
    return peakMemoryMB()
    #endif
}

func runCreateBench(cfg: BenchConfig, resources: URL) throws {
    try NativeEngine.loadCatalogs(
        traits: Data(contentsOf: resources.appendingPathComponent("Catalog/traits.json")),
        nobleCultures: Data(contentsOf: resources.appendingPathComponent("Catalog/noble-cultures.json")),
        cultures: Data(contentsOf: resources.appendingPathComponent("World/cultures.json"))
    )
    try OpeningGovernment.loadResources(Data(contentsOf: resources.appendingPathComponent("Catalog/biome-resources.json")))
    let atlasDir = resources.appendingPathComponent("HistoricalAtlas")
    HistoricalBasemaps.registerDefaultAtlasDirectory(atlasDir)
    HistoricalBasemaps.loadAtlasDirectory(atlasDir, forTier: cfg.tier)
    let hotpackURL = cfg.hotpackRoot.map { URL(fileURLWithPath: $0, isDirectory: true) }
    if let hp = hotpackURL {
        let hdDir = hp.appendingPathComponent("HDMeshes", isDirectory: true)
        if FileManager.default.fileExists(atPath: hdDir.path) {
            HistoricalBasemaps.loadAtlasDirectory(hdDir, forTier: cfg.tier)
        }
    }
    let worldDir = resources.appendingPathComponent("World")
    let tLoad0 = Date()
    let loaded = try MeshCatalog.loadInputs(tier: cfg.tier, hotPackRoot: hotpackURL, bundleWorldURL: worldDir)
    let loadMs = Date().timeIntervalSince(tLoad0) * 1000.0
    if loaded.actualTier != cfg.tier {
        fputs("LieguojiBench: requested tier '\(cfg.tier.rawValue)' unavailable at hotpack-root '\(cfg.hotpackRoot ?? "<nil>")' (got '\(loaded.actualTier.rawValue)')\n", stderr)
        exit(1)
    }
    let inputs = loaded.inputs
    print(String(format: "BENCH_CREATE_INPUTS tier=%@ cells=%d loadMs=%.1f peakMB=%d",
                 cfg.tier.rawValue, inputs.document.points.count, loadMs, peakMemoryMB()))

    var failed = false
    let scenarios = cfg.scenariosExplicit ? cfg.scenarioIds : ["china_1931", "ww2_europe_1939"]

    func measureCase(label: String, options: NativeCreation.Options) throws {
        Session.releaseWorldGlobals()
        trimAllocatorBetweenBenchCases()
        var stageStarts: [(String, Date)] = []
        let t0 = Date()
        var provCount = 0
        var gridTag = "nil"
        var createSec = 0.0
        var prepMs = 0.0
        do {
            let world = try withBenchmarkMap(options.historicalScenario, inputs: inputs, resources: resources) {
                try NativeCreation.generate(
                    options,
                    inputs: inputs,
                    worldId: "bench-\(label)",
                    runId: "fms-bench-\(label)",
                    climate: CreationClimateConfig(
                        north: options.north,
                        south: options.south,
                        precipitationInput: options.precipitation,
                        temperatureOffset: options.temperatureOffset
                    ),
                    cancelFlag: nil,
                    topologyProvider: EmptyScenarioTopologyProvider(),
                    deferStaticsEncoding: true,
                    stageProgress: { p in stageStarts.append((p.code, Date())) }
                )
            }
            let createEnd = Date()
            createSec = createEnd.timeIntervalSince(t0)
            provCount = world.cityCount
            gridTag = world.directWorldMap?.meta.grid ?? "nil"
            if let sc = options.historicalScenario, sc.usesRegionalCoastline,
               world.directWorldMap?.meta.regionalMapRegion != sc.region {
                fputs("FAIL: \(label) did not use its regional map\n", stderr)
                failed = true
            }
            let tPrep0 = Date()
            if let dm = world.directWorldMap {
                _ = try MapLayers.prepare(dm, cancelFlag: nil)
            }
            prepMs = Date().timeIntervalSince(tPrep0) * 1000.0
        }
        Session.releaseWorldGlobals()
        trimAllocatorBetweenBenchCases()
        let createEnd = t0.addingTimeInterval(createSec)
        var stageSummary: [String] = []
        for idx in stageStarts.indices {
            let nextT = (idx + 1 < stageStarts.count) ? stageStarts[idx + 1].1 : createEnd
            let ms = nextT.timeIntervalSince(stageStarts[idx].1) * 1000.0
            stageSummary.append(String(format: "%@=%.0fms", stageStarts[idx].0, ms))
        }
        let rss = peakMemoryMB()
        let cur = currentMemoryMB()
        print(String(
            format: "BENCH_CREATE case=%@ tier=%@ cells=%d provinces=%d grid=%@ createSec=%.3f prepareMs=%.1f curMB=%d peakMB=%d stages=[%@]",
            label, cfg.tier.rawValue, inputs.document.points.count, provCount,
            gridTag, createSec, prepMs, cur, rss,
            stageSummary.joined(separator: ",")
        ))
        fflush(stdout)
        if cfg.maxCreateSec > 0 && createSec > cfg.maxCreateSec {
            fputs("FAIL: \(label) createSec=\(String(format: "%.3f", createSec))s exceeded limit \(cfg.maxCreateSec)s\n", stderr)
            failed = true
        }
        if cfg.maxRssMB > 0 && rss > cfg.maxRssMB {
            fputs("FAIL: \(label) peakMB=\(rss)MB exceeded limit \(cfg.maxRssMB)MB\n", stderr)
            failed = true
        }
    }

    for id in scenarios {
        guard let sc = HistoricalScenarios.scenario(id: id) else {
            fputs("LieguojiBench: unknown scenario '\(id)'\n", stderr)
            failed = true
            continue
        }
        var opt = NativeCreation.Options(seed: "ci-bench-\(id)", template: "continents", count: sc.nations.count, cityCount: sc.provinceCount)
        opt.organicBorders = true
        opt.realisticGeography = true
        opt.historicalScenario = sc
        opt.provinceGranularity = cfg.granularity
        try measureCase(label: id, options: opt)
    }

    // 随机架空图代表性压测（120K: 40 国 / 1040 州；60K: 24 国 / 560 州；20K: 12 国 / 160 州）
    let sandboxNations = cfg.tier == .ultra120K ? 40 : (cfg.tier == .high60K ? 24 : 12)
    let sandboxProvs = cfg.tier == .ultra120K ? 1040 : (cfg.tier == .high60K ? 560 : 160)
    var sandboxOpt = NativeCreation.Options(seed: "20261207", template: "continents", count: sandboxNations, cityCount: sandboxProvs)
    sandboxOpt.organicBorders = true
    sandboxOpt.realisticGeography = true
    try measureCase(label: "sandbox_continents", options: sandboxOpt)

    // 协作取消响应校验：预取消后必须毫秒级抛出 CancellationError
    let cf = CancellationFlag()
    cf.cancel()
    let tCancel0 = Date()
    do {
        _ = try NativeCreation.generate(sandboxOpt, inputs: inputs, worldId: "cancel", runId: "fms-cancel", cancelFlag: cf, deferStaticsEncoding: true)
        fputs("FAIL: cancelled generation unexpectedly succeeded\n", stderr)
        failed = true
    } catch is CancellationError {
        let cancelMs = Date().timeIntervalSince(tCancel0) * 1000.0
        print(String(format: "BENCH_CANCEL tier=%@ abortMs=%.2f", cfg.tier.rawValue, cancelMs))
    }

    if failed { exit(1) }
}

func main() {
    let cfg = parseArgs(CommandLine.arguments)
    let defaults = resolveDefaultPaths()
    let resources = cfg.resourcesPath.map { URL(fileURLWithPath: $0) } ?? defaults.resources
    let worldURL = cfg.worldPath.map { URL(fileURLWithPath: $0) } ?? defaults.world

    do {
        if cfg.benchCreate {
            try runCreateBench(cfg: cfg, resources: resources)
            return
        }
        if cfg.auditScenarios {
            try runScenarioAudit(cfg: cfg, resources: resources)
            return
        }
        try NativeEngine.loadCatalogs(
            traits: Data(contentsOf: resources.appendingPathComponent("Catalog/traits.json")),
            nobleCultures: Data(contentsOf: resources.appendingPathComponent("Catalog/noble-cultures.json")),
            cultures: Data(contentsOf: resources.appendingPathComponent("World/cultures.json"))
        )
        let worldData = try Data(contentsOf: worldURL)
        let tOpen0 = Date()
        let engine = try NativeEngine(world: worldData)
        engine.enableAppRules()
        let openMs = Date().timeIntervalSince(tOpen0) * 1000.0

        var lastState = engine.gameState(includeLabels: false, slim: false)
        var owners = lastState.owners
        var changes = 0
        var totalPayloadBytes = 0

        Profile.reset()
        Profile.enabled = true
        let tStart = Date()
        for _ in 0..<cfg.days {
            Profile.measure("bench.advance") { engine.advance(days: 1) }
            switch cfg.mode {
            case "native":
                let gs = Profile.measure("bench.gameState") { engine.gameState(includeLabels: false, slim: false) }
                lastState = gs
            case "binary":
                let gs = Profile.measure("bench.gameState") { engine.gameState(includeLabels: false, slim: true) }
                let b = Profile.measure("bench.bin") { BinaryStateWire.encode(gs) }
                totalPayloadBytes += b.count
                lastState = gs
            default:
                let gs = Profile.measure("bench.gameState") { engine.gameState(includeLabels: false, slim: false) }
                let b = Profile.measure("bench.json") { (try? JSONEncoder().encode(gs)) ?? Data() }
                totalPayloadBytes += b.count
                lastState = gs
            }
            let now = lastState.owners
            if now.count == owners.count {
                for i in 0..<now.count where now[i] != owners[i] { changes += 1 }
            }
            owners = now
        }
        let elapsed = Date().timeIntervalSince(tStart)
        let msPerDay = (elapsed / Double(cfg.days)) * 1000.0

        print(String(
            format: "LIEGUOJI_BENCH mode=%@ open=%.1fms days=%d provs=%d armies=%d wars=%d changes=%d total=%.3fs ms/day=%.2f avgBytes=%d",
            cfg.mode, openMs, cfg.days, lastState.owners.count, lastState.armies.count, lastState.wars.count, changes,
            elapsed, msPerDay, totalPayloadBytes / max(1, cfg.days)
        ))
        // v38.5.7 实测 SaveFormatV4（LGC4）增量秒存与全量导出耗时/体积
        if let incStart = Optional(Date()),
           let inc = try? engine.saveV4(isAutosave: true, embedStatics: false) {
            let incMs = Date().timeIntervalSince(incStart) * 1000.0
            let tHdr = Date()
            _ = try? SaveFormatV4.readHeaderOnly(inc.archive, includeThumbnail: false)
            let hdrMs = Date().timeIntervalSince(tHdr) * 1000.0
            let tFull = Date()
            let full = try? engine.saveV4(isAutosave: false, embedStatics: true)
            let fullMs = Date().timeIntervalSince(tFull) * 1000.0
            print(String(
                format: "LGC4_BENCH incBytes=%d incMs=%.2f fullBytes=%d fullMs=%.2f headerMs=%.3f",
                inc.archive.count, incMs, full?.archive.count ?? 0, fullMs, hdrMs
            ))
        }
        print("--- TOP 20 PHASES ---")
        for line in Profile.report.split(separator: "\n").prefix(20) {
            print("  \(line)")
        }
    } catch {
        fputs("LieguojiBench error: \(error.localizedDescription)\n", stderr)
        exit(1)
    }
}

main()
