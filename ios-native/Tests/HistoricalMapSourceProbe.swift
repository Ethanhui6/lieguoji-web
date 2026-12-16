// 用 LieguojiCore 模块编译本文件与 App/ScenarioSnapshotCache.swift，传入 -D HISTORICAL_MAP_SOURCE_PROBE。
// 第一个参数是 ios-native/Resources 目录。无需 UIKit 或设备端存档。
import Foundation
import LieguojiCore

@main struct HistoricalMapSourceProbe {
    static func main() throws {
        let fm = FileManager.default
        let scratch = fm.temporaryDirectory.appendingPathComponent("lgj-map-source-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: scratch) }

        let atlasA = scratch.appendingPathComponent("AtlasA", isDirectory: true)
        let atlasB = scratch.appendingPathComponent("AtlasB", isDirectory: true)
        let hdDir = scratch.appendingPathComponent("HDMeshes", isDirectory: true)

        func writeFile(_ url: URL, body: String, mtime: Date) throws {
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(body.utf8).write(to: url, options: .atomic)
            try fm.setAttributes([.modificationDate: mtime], ofItemAtPath: url.path)
        }

        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        let t1 = Date(timeIntervalSince1970: 1_700_000_120)

        let layers = ["1914.json", "1914_additions.json"]
        let prior = ScenarioMapInputIdentity.boundaryDigest(atlas: atlasA, files: layers)
        try writeFile(atlasA.appendingPathComponent("History/1914_additions.json"), body: "Algiers", mtime: t0)
        let updated = ScenarioMapInputIdentity.boundaryDigest(atlas: atlasA, files: layers)
        precondition(prior != updated)
        try writeFile(atlasA.appendingPathComponent("History/1914_additions.json"), body: "Iceland", mtime: t0)
        precondition(updated != ScenarioMapInputIdentity.boundaryDigest(atlas: atlasA, files: layers))

        for name in GISAtlasFingerprint.atlasFiles {
            try writeFile(atlasA.appendingPathComponent(name), body: "v1-\(name)", mtime: t0)
            try writeFile(atlasB.appendingPathComponent(name), body: "v1-\(name)", mtime: t0)
        }
        for rel in GISAtlasFingerprint.tierFiles(for: "60k") + GISAtlasFingerprint.tierFiles(for: "120k") {
            try writeFile(hdDir.appendingPathComponent(rel), body: "mesh-\(rel)", mtime: t0)
        }

        // 1. 验证 GISAtlasFingerprint 覆盖全部 5 项底图/政区文件（含 atlas_core_v2.lgg2 与 admin_atlas_v1.lga1）及 60K/120K 网格包
        let fpBase20k = GISAtlasFingerprint.compute(atlasDirectory: atlasA, hdMeshDirectory: hdDir, tierRaw: "20k", packVersion: 17, schemaVersion: 2)
        let fpBase20kAgain = GISAtlasFingerprint.compute(atlasDirectory: atlasA, hdMeshDirectory: hdDir, tierRaw: "20k", packVersion: 17, schemaVersion: 2)
        precondition(fpBase20k == fpBase20kAgain, "identical inputs must yield identical fingerprint")

        let fpBase60k = GISAtlasFingerprint.compute(atlasDirectory: atlasA, hdMeshDirectory: hdDir, tierRaw: "60k", packVersion: 17, schemaVersion: 2)
        let fpBase120k = GISAtlasFingerprint.compute(atlasDirectory: atlasA, hdMeshDirectory: hdDir, tierRaw: "120k", packVersion: 17, schemaVersion: 2)
        precondition(fpBase20k != fpBase60k && fpBase60k != fpBase120k && fpBase20k != fpBase120k, "different tiers must produce distinct fingerprints")

        // 切换图集目录（如从内置切换至热更目录）即使文件大小/时间相同也要失效
        let fpOtherAtlasDir = GISAtlasFingerprint.compute(atlasDirectory: atlasB, hdMeshDirectory: hdDir, tierRaw: "20k", packVersion: 17, schemaVersion: 2)
        precondition(fpOtherAtlasDir != fpBase20k, "switching atlas directory must invalidate fingerprint")

        // schemaVersion / packVersion 变更必须失效
        let fpOtherSchema = GISAtlasFingerprint.compute(atlasDirectory: atlasA, hdMeshDirectory: hdDir, tierRaw: "20k", packVersion: 17, schemaVersion: 3)
        let fpOtherPack = GISAtlasFingerprint.compute(atlasDirectory: atlasA, hdMeshDirectory: hdDir, tierRaw: "20k", packVersion: 18, schemaVersion: 2)
        precondition(fpOtherSchema != fpBase20k && fpOtherPack != fpBase20k, "packVersion/schemaVersion change must invalidate fingerprint")

        // 单独修改 atlas_core_v2.lgg2 与 admin_atlas_v1.lga1 均必须使指纹失效
        try writeFile(atlasA.appendingPathComponent("atlas_core_v2.lgg2"), body: "v2-core-topology", mtime: t1)
        let fpAfterCoreV2 = GISAtlasFingerprint.compute(atlasDirectory: atlasA, hdMeshDirectory: hdDir, tierRaw: "20k", packVersion: 17, schemaVersion: 2)
        precondition(fpAfterCoreV2 != fpBase20k, "atlas_core_v2.lgg2 change must invalidate GIS fingerprint")

        try writeFile(atlasA.appendingPathComponent("admin_atlas_v1.lga1"), body: "v2-admin-topology", mtime: t1)
        let fpAfterAdminV1 = GISAtlasFingerprint.compute(atlasDirectory: atlasA, hdMeshDirectory: hdDir, tierRaw: "20k", packVersion: 17, schemaVersion: 2)
        precondition(fpAfterAdminV1 != fpAfterCoreV2, "admin_atlas_v1.lga1 change must invalidate GIS fingerprint")

        // 仅改 60K 网格文件时，60K 失效而 20K 不受影响
        try writeFile(hdDir.appendingPathComponent("60k/doc60k.bin"), body: "mesh-60k-v2", mtime: t1)
        let fp60kUpdated = GISAtlasFingerprint.compute(atlasDirectory: atlasA, hdMeshDirectory: hdDir, tierRaw: "60k", packVersion: 17, schemaVersion: 2)
        let fp20kUnchanged = GISAtlasFingerprint.compute(atlasDirectory: atlasA, hdMeshDirectory: hdDir, tierRaw: "20k", packVersion: 17, schemaVersion: 2)
        precondition(fp60kUpdated != fpBase60k && fp20kUnchanged == fpAfterAdminV1, "60k mesh change must invalidate 60k without breaking 20k")
        print("PASS GISAtlasFingerprint tracks atlas_core_v2.lgg2, admin_atlas_v1.lga1, legacy bins, HDMeshes, atlas dir & versions")

        // 2. 验证 GISAtlasFingerprintCache 避免列表刷新反复 stat，且 invalidate 后重新计算
        func indexed(_ digest: String) -> String {
            GISAtlasFingerprint.compute(atlasDirectory: atlasA, hdMeshDirectory: hdDir, tierRaw: "20k",
                packVersion: 17, schemaVersion: 2, installedHashes: ["AtlasA/atlas_core_v2.lgg2": digest])
        }
        precondition(indexed("first") != indexed("second"), "same-size, same-mtime replacement with new content")
        for tier in ["60k", "120k"] {
            func fingerprint() -> String {
                GISAtlasFingerprint.compute(atlasDirectory: atlasA, hdMeshDirectory: hdDir, tierRaw: tier,
                    packVersion: 17, schemaVersion: 2)
            }
            for file in GISAtlasFingerprint.tierFiles(for: tier) {
                let before = fingerprint()
                try writeFile(hdDir.appendingPathComponent(file), body: "edited-" + file, mtime: t1)
                precondition(before != fingerprint(), file)
            }
        }
        print("PASS same-metadata pack replacement and every 60K/120K geometry file")

        let cache = GISAtlasFingerprintCache()
        var computations = 0
        var currentVer = 17
        var first = ""
        for _ in 0..<50 {
            let v = cache.fingerprint(forTierRaw: "20k") { _ in
                computations += 1
                return GISAtlasFingerprint.compute(atlasDirectory: atlasA, hdMeshDirectory: hdDir, tierRaw: "20k", packVersion: currentVer, schemaVersion: 2)
            }
            if first.isEmpty { first = v }
            precondition(v == first, "cached fingerprint must remain stable across repeated list refreshes")
        }
        precondition(computations == 1, "50 repeated lookups for same tier must only stat once")

        let cached60k = cache.fingerprint(forTierRaw: "60k") { _ in
            computations += 1
            return GISAtlasFingerprint.compute(atlasDirectory: atlasA, hdMeshDirectory: hdDir, tierRaw: "60k", packVersion: currentVer, schemaVersion: 2)
        }
        precondition(cached60k != first && computations == 2, "distinct tiers must cache independently")

        currentVer = 18
        cache.invalidate()
        let refreshed = cache.fingerprint(forTierRaw: "20k") { _ in
            computations += 1
            return GISAtlasFingerprint.compute(atlasDirectory: atlasA, hdMeshDirectory: hdDir, tierRaw: "20k", packVersion: currentVer, schemaVersion: 2)
        }
        precondition(refreshed != first && computations == 3, "invalidate() must force recomputation on next lookup")
        print("PASS GISAtlasFingerprintCache avoids per-item repeated stat and invalidates cleanly")

        cache.invalidate(installedHashes: ["test": "old"])
        let afterRace = cache.fingerprint(forTierRaw: "20k") { hashes in
            if hashes["test"] == "old" { cache.invalidate(installedHashes: ["test": "new"]) }
            return hashes["test"]!
        }
        precondition(afterRace == "new", "a concurrent mount must discard the stale computation")
        print("PASS mount during fingerprint computation")

        for tier in MapResolutionTier.allCases {
            precondition(ScenarioMapInputIdentity.tier(forMeshCellCount: tier.expectedCells) == tier)
        }
        precondition(ScenarioMapInputIdentity.tier(forMeshCellCount: 44_999) == .standard20K)
        precondition(ScenarioMapInputIdentity.tier(forMeshCellCount: 45_000) == .high60K)
        precondition(ScenarioMapInputIdentity.tier(forMeshCellCount: 89_999) == .high60K)
        precondition(ScenarioMapInputIdentity.tier(forMeshCellCount: 90_000) == .ultra120K)

        let resources = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        ContentPackRuntime.registerDirectory(resources.appendingPathComponent("ContentPacks"))
        let all = HistoricalScenarios.allScenarios
        precondition(all.contains { $0.id == "china_1931" } && all.contains { $0.id == "sui_tang_618" })
        func identity(_ sc: HistoricalScenario, tier: MapResolutionTier = .standard20K,
                      detail: String = "fine", fp: String = fpBase20k) -> ScenarioMapInputIdentity {
            ScenarioMapInputIdentity(scenario: sc, tier: tier, granularity: detail, gisFingerprint: fp)
        }
        func snapshot(_ input: ScenarioMapInputIdentity, route: String = "historical") -> String {
            input.snapshotSeed(schemaVersion: "test", contentPackFingerprint: "cp1",
                               route: route, control: "historical", rebel: "historical", relations: "normal")
        }
        var keys = Set<String>()
        for var sc in all {
            sc.provinceGranularity = nil
            let base = identity(sc)
            precondition(base == identity(sc))
            precondition(keys.insert(base.mapKey).inserted)
            precondition(snapshot(base) != snapshot(base, route: "sandbox"))
            func changed(_ candidate: ScenarioMapInputIdentity) {
                precondition(candidate.thumbnailKey(width: 512) != base.thumbnailKey(width: 512))
                precondition(snapshot(candidate) != snapshot(base))
            }
            changed(identity(sc, tier: .high60K))
            changed(identity(sc, tier: .ultra120K))
            changed(identity(sc, detail: "standard"))
            changed(identity(sc, fp: fpAfterCoreV2))
            changed(identity(sc, fp: fpAfterAdminV1))
            func edit(_ apply: (inout HistoricalScenario) -> Void) {
                var edited = sc
                apply(&edited)
                changed(identity(edited))
            }
            edit { $0.region = sc.region == .china ? .huaxia : .china }
            edit { $0.isOfficial = false }
            edit { $0.year += 1 }
            edit { $0.startDay = (sc.startDay ?? 1) + 1 }
            edit { $0.chronologyVersion = (sc.chronologyVersion ?? 0) + 1 }
            edit { $0.provinceCount += 1 }
            edit { $0.customHeightsBase64 = "AQIDBA==" }
            edit { $0.customOwnerGridBase64 = "AAECAw==" }
            edit { $0.customProvinceCells = [1, 2, 2] }
            edit { $0.nations[0].capitalLon += 0.00001 }
            edit { $0.nations[0].color += "1" }
            edit { $0.nations[0].anchors.append(HistoricalAnchor(lon: 119.1, lat: 36, provinceName: "州")) }
            var authored = sc
            authored.customProvinceCells = [1, 2, 2]
            let custom = identity(authored)
            authored.customProvinceCells = [1, 2, 1]
            precondition(identity(authored) != custom)
            authored.provinceGranularity = "standard"
            precondition(identity(authored, detail: "fine") == identity(authored, detail: "ultraFine"))
        }
        print("PASS", keys.count, "real scenarios, tier boundaries, map edits and snapshot settings")
    }
}
