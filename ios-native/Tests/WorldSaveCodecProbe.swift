// Link LieguojiCore, StorageInventory.swift, WorldSaveStore.swift and WorldSaveCodec.swift.
// Pass ios-native/Resources. Use a fresh temporary slot and only self-contained saves.
import Foundation
import LieguojiCore

@main enum WorldSaveCodecProbe {
    static func main() throws {
        let resources = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        func read(_ name: String) throws -> Data { try Data(contentsOf: resources.appendingPathComponent(name)) }
        try NativeEngine.loadCatalogs(traits: read("Catalog/traits.json"),
                                      nobleCultures: read("Catalog/noble-cultures.json"), cultures: read("World/cultures.json"))
        try OpeningGovernment.loadResources(read("Catalog/biome-resources.json"))
        let source = try MeshCatalog.loadInputs(tier: .standard20K, hotPackRoot: nil,
                                                bundleWorldURL: resources.appendingPathComponent("World"))
        let options = NativeCreation.Options(seed: "587420", template: "continents", count: 8, cityCount: 80)
        let world = try NativeCreation.generate(options, inputs: source.inputs, worldId: "save-probe", runId: "save-probe")
        let engine = try NativeEngine(created: world)
        let full = engine.saveCompressed()
        precondition(NativeEngine.isCompactComputeFormat(full))
        try WorldSaveCodec.validate(full)
        try WorldSaveCodec.validate((Data([0]) + full).dropFirst())
        for broken in [full.prefix(12), full.dropLast(), full.prefix(full.count / 2)] {
            precondition((try? WorldSaveCodec.validate(broken)) == nil)
        }
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("save-codec-" + UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let backup = root.appendingPathComponent("backup.lgj")
        let primary = root.appendingPathComponent("world.lgj")
        let index = root.appendingPathComponent("world.json")
        try WorldSaveStore.write(full, to: backup)
        try WorldSaveStore.write(full.dropLast(), to: primary)
        engine.advance(days: 1)
        let next = try engine.saveV4(embedStatics: true).archive
        try WorldSaveStore.commit(next, to: primary, index: (index, Data("{}".utf8)),
                                  backup: backup, validate: WorldSaveCodec.validate)
        let saved = try WorldSaveStore.data(backup)
        let current = try WorldSaveStore.data(primary)
        precondition(saved == full && current == next)
        _ = try NativeEngine(world: saved, requirePlayableMap: true)
        _ = try NativeEngine(world: current, requirePlayableMap: true)
        print("PASS compact archive, truncated primary quarantined, old and new maps playable")
    }
}
