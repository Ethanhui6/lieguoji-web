import Foundation
import LieguojiCore

/// v20.0.0（M1-01）离线确定性性能基准 CLI：
/// 量化并输出 `LieguojiCore` 在真实世界档下的 `ms/day`、状态序列化耗时与分段热点剖析，
/// 作为所有性能优化的实证门槛，彻底杜绝拍脑袋改优化。
///
/// 用法：
///   swift run -c release --package-path ios-native/Core LieguojiBench [--days 120] [--world-path <path>] [--mode json|native|binary]
struct BenchConfig {
    var days: Int = 120
    var worldPath: String? = nil
    var resourcesPath: String? = nil
    var mode: String = "json"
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

func main() {
    let cfg = parseArgs(CommandLine.arguments)
    let defaults = resolveDefaultPaths()
    let resources = cfg.resourcesPath.map { URL(fileURLWithPath: $0) } ?? defaults.resources
    let worldURL = cfg.worldPath.map { URL(fileURLWithPath: $0) } ?? defaults.world

    do {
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
