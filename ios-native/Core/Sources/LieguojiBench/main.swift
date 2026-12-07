import Foundation
import LieguojiCore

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
    var scenarioIds: [String] = ["china_1931", "ww2_europe_1939", "sanguo_208", "sengoku_1560"]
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
        case "--scenarios":
            if i + 1 < argv.count {
                let raw = argv[i + 1]
                if raw == "all" {
                    cfg.scenarioIds = HistoricalScenarios.officialScenarios.map(\.id)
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
        let report = try ScenarioBalanceAuditor.audit(
            scenario: sc,
            days: cfg.days,
            seed: "ci-audit-\(id)",
            route: "historical",
            inputs: inputs
        )
        let wallMs = Date().timeIntervalSince(t0) * 1000.0
        print(String(format: "%@ wallMs=%.1f", report.summaryLine, wallMs))
    }
}

func main() {
    let cfg = parseArgs(CommandLine.arguments)
    let defaults = resolveDefaultPaths()
    let resources = cfg.resourcesPath.map { URL(fileURLWithPath: $0) } ?? defaults.resources
    let worldURL = cfg.worldPath.map { URL(fileURLWithPath: $0) } ?? defaults.world

    do {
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
