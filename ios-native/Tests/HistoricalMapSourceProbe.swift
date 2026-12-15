// 从 ios-native/ 下运行：
// swiftc -parse-as-library -D HISTORICAL_MAP_SOURCE_PROBE App/ScenarioSnapshotCache.swift Tests/HistoricalMapSourceProbe.swift -o /tmp/historical-map-source-probe && /tmp/historical-map-source-probe
import Foundation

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
        let cache = GISAtlasFingerprintCache()
        var currentVer = 17
        var first = ""
        for _ in 0..<50 {
            let v = cache.fingerprint(forTierRaw: "20k") {
                GISAtlasFingerprint.compute(atlasDirectory: atlasA, hdMeshDirectory: hdDir, tierRaw: "20k", packVersion: currentVer, schemaVersion: 2)
            }
            if first.isEmpty { first = v }
            precondition(v == first, "cached fingerprint must remain stable across repeated list refreshes")
        }
        precondition(cache.computeCount == 1, "50 repeated lookups for same tier must only stat once")

        let cached60k = cache.fingerprint(forTierRaw: "60k") {
            GISAtlasFingerprint.compute(atlasDirectory: atlasA, hdMeshDirectory: hdDir, tierRaw: "60k", packVersion: currentVer, schemaVersion: 2)
        }
        precondition(cached60k != first && cache.computeCount == 2, "distinct tiers must cache independently")

        currentVer = 18
        cache.invalidate()
        let refreshed = cache.fingerprint(forTierRaw: "20k") {
            GISAtlasFingerprint.compute(atlasDirectory: atlasA, hdMeshDirectory: hdDir, tierRaw: "20k", packVersion: currentVer, schemaVersion: 2)
        }
        precondition(refreshed != first && cache.computeCount == 3, "invalidate() must force recomputation on next lookup")
        print("PASS GISAtlasFingerprintCache avoids per-item repeated stat and invalidates cleanly")

        // 3. 验证实际网格单元数到档位映射边界
        precondition(ScenarioMapInputIdentity.tierRaw(forMeshCellCount: 19_928) == "20k")
        precondition(ScenarioMapInputIdentity.tierRaw(forMeshCellCount: 44_999) == "20k")
        precondition(ScenarioMapInputIdentity.tierRaw(forMeshCellCount: 45_000) == "60k")
        precondition(ScenarioMapInputIdentity.tierRaw(forMeshCellCount: 60_000) == "60k")
        precondition(ScenarioMapInputIdentity.tierRaw(forMeshCellCount: 90_000) == "120k")
        precondition(ScenarioMapInputIdentity.tierRaw(forMeshCellCount: 120_000) == "120k")
        print("PASS tierRaw(forMeshCellCount:) maps 20k/60k/120k boundaries accurately")

        // 4. 验证缩略图与快照共用的 ScenarioMapInputIdentity 在同名剧本换底图、切档位、切粒度、改 customProvinceCells 或热更后全部失效
        let baseAnchor = ScenarioMapInputIdentity.AnchorInput(lon: 116.4, lat: 39.9, provinceName: "幽州", weight: 1.0)
        let baseNation = ScenarioMapInputIdentity.NationInput(id: "qin", color: "#B93A32", capitalLon: 108.9, capitalLat: 34.3, anchors: [baseAnchor])

        func makeIdentity(
            region: String = "huaxia",
            tier: String = "20k",
            gran: String = "fine",
            gisFP: String = fpAfterAdminV1,
            provinceCount: Int = 180,
            year: Int = -260,
            chronology: Int? = 1,
            heights: String? = nil,
            provinceCells: [Int]? = nil,
            ownerGrid: String? = nil,
            nations: [ScenarioMapInputIdentity.NationInput]? = nil
        ) -> ScenarioMapInputIdentity {
            let ns = nations ?? [baseNation]
            return ScenarioMapInputIdentity.make(
                scenarioId: "warring_states_260bc",
                regionRaw: region,
                effectiveTierRaw: tier,
                provinceGranularity: gran,
                gisFingerprint: gisFP,
                nationCount: ns.count,
                provinceCount: provinceCount,
                year: year,
                eraName: "战国七雄",
                chronologyVersion: chronology,
                eraOverride: nil,
                customHeightsBase64: heights,
                customProvinceCells: provinceCells,
                customOwnerGridBase64: ownerGrid,
                customOwnerGridW: ownerGrid == nil ? nil : 64,
                customOwnerGridH: ownerGrid == nil ? nil : 32,
                customOverlayRealDEM: true,
                nations: ns
            )
        }

        let idBase = makeIdentity()
        let idSame = makeIdentity()
        precondition(idBase == idSame && idBase.thumbnailKey(width: 512) == idSame.thumbnailKey(width: 512))
        precondition(
            idBase.snapshotSeed(schemaVersion: "v42_1_4_b613", contentPackFingerprint: "cp1", route: "historical", control: "historical", rebel: "historical", relations: "normal")
            == idSame.snapshotSeed(schemaVersion: "v42_1_4_b613", contentPackFingerprint: "cp1", route: "historical", control: "historical", rebel: "historical", relations: "normal")
        )

        func assertBothInvalidated(_ other: ScenarioMapInputIdentity, _ label: String) {
            precondition(other != idBase, "\(label) must change ScenarioMapInputIdentity")
            precondition(other.thumbnailKey(width: 512) != idBase.thumbnailKey(width: 512), "\(label) must invalidate thumbnailKey")
            let sA = idBase.snapshotSeed(schemaVersion: "v42_1_4_b613", contentPackFingerprint: "cp1", route: "historical", control: "historical", rebel: "historical", relations: "normal")
            let sB = other.snapshotSeed(schemaVersion: "v42_1_4_b613", contentPackFingerprint: "cp1", route: "historical", control: "historical", rebel: "historical", relations: "normal")
            precondition(sA != sB, "\(label) must invalidate snapshotSeed")
        }

        assertBothInvalidated(makeIdentity(region: "china"), "same-id region switch")
        assertBothInvalidated(makeIdentity(tier: "60k"), "mesh tier switch")
        assertBothInvalidated(makeIdentity(gran: "hoi"), "province granularity switch")
        assertBothInvalidated(makeIdentity(gisFP: fpBase20k), "active GIS atlas fingerprint change")
        assertBothInvalidated(makeIdentity(provinceCount: 240), "same-id provinceCount change")
        assertBothInvalidated(makeIdentity(year: -221), "same-id year change")
        assertBothInvalidated(makeIdentity(chronology: 2), "same-id chronologyVersion change")
        assertBothInvalidated(makeIdentity(heights: "AQIDBA=="), "customHeightsBase64 change")
        assertBothInvalidated(makeIdentity(ownerGrid: "AAECAw=="), "customOwnerGridBase64 change")

        let idCustomProv1 = makeIdentity(provinceCells: [0, 0, 1, 1, 2])
        let idCustomProv2 = makeIdentity(provinceCells: [0, 0, 1, 2, 2])
        assertBothInvalidated(idCustomProv1, "adding customProvinceCells")
        precondition(idCustomProv1.thumbnailKey(width: 512) != idCustomProv2.thumbnailKey(width: 512), "editing a single cell in customProvinceCells must invalidate thumbnailKey")

        let shiftedAnchor = ScenarioMapInputIdentity.AnchorInput(lon: 117.1, lat: 39.9, provinceName: "幽州", weight: 1.0)
        let nationShiftedAnchor = ScenarioMapInputIdentity.NationInput(id: "qin", color: "#B93A32", capitalLon: 108.9, capitalLat: 34.3, anchors: [shiftedAnchor])
        assertBothInvalidated(makeIdentity(nations: [nationShiftedAnchor]), "same-id nation anchor shift")

        let nationRecolored = ScenarioMapInputIdentity.NationInput(id: "qin", color: "#2F5E8E", capitalLon: 108.9, capitalLat: 34.3, anchors: [baseAnchor])
        assertBothInvalidated(makeIdentity(nations: [nationRecolored]), "same-id nation recolor")

        print("PASS ScenarioMapInputIdentity unifies thumbnail & snapshot invalidation across basemap, tier, granularity, GIS pack, customProvinceCells & same-id edits")
    }
}
