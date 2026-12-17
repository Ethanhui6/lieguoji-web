import Foundation

/// 43.5.0 (Build 749) 存档级长按收藏（陆地/水域/军团/舰队）、旧档兼容、换世界隔离与失效目标提示探针。
@main
enum QuickBookmark749Probe {
    static func main() {
        var assertions = 0
        testLegacyAndCorruptDecode(assertions: &assertions)
        testLandWaterArmyFleetRoundTrip(assertions: &assertions)
        testArchiveIsolationReloadAndDelete(assertions: &assertions)
        testStaleTargetResolutions(assertions: &assertions)
        print("QuickBookmark749Probe PASSED: \(assertions) assertions verified across legacy saves, land/sea/unit bookmarks, world switch & stale prompts.")
    }

    private static func expect(
        _ condition: @autoclosure () -> Bool,
        _ message: @autoclosure () -> String,
        assertions: inout Int,
        line: UInt = #line
    ) {
        assertions += 1
        if !condition() {
            fatalError("QuickBookmark749Probe FAILED (line \(line)): \(message())")
        }
    }

    /// 兼容旧档：无书签数据、损坏数据、旧版纯地点（index 键无 kind）均可平滑加载并过滤非法槽位。
    private static func testLegacyAndCorruptDecode(assertions: inout Int) {
        expect(QuickWheelReach.decodeBookmarks(from: nil).isEmpty, "nil legacy bookmark data yields empty", assertions: &assertions)
        expect(QuickWheelReach.decodeBookmarks(from: Data()).isEmpty, "empty data yields empty", assertions: &assertions)
        expect(QuickWheelReach.decodeBookmarks(from: Data("{broken".utf8)).isEmpty, "corrupt JSON yields empty safely", assertions: &assertions)

        // 旧版 TheaterBookmarkStore.Slot 格式（只有 index / label / x / y / scale，无 kind）
        let legacyJSON = """
        [
          {"index": 2, "label": "长安城", "x": 420.5, "y": 310.0, "scale": 6.5},
          {"index": 0, "label": "  ", "x": 120.0, "y": 220.0, "scale": 3.0},
          {"index": 2, "label": "重复槽位", "x": 500.0, "y": 500.0, "scale": 4.0},
          {"index": 5, "label": "越界槽位", "x": 100.0, "y": 100.0, "scale": 2.0},
          {"index": 1, "label": "非法缩放", "x": 100.0, "y": 100.0, "scale": 0.0}
        ]
        """
        let migrated = QuickWheelReach.decodeBookmarks(from: Data(legacyJSON.utf8))
        expect(migrated.count == 2, "expected 2 valid migrated slots, got \(migrated.count)", assertions: &assertions)
        expect(migrated[0].slot == 0 && migrated[0].kind == .landPlace && migrated[0].label == "收藏地点", "blank label gets fallback", assertions: &assertions)
        expect(migrated[1].slot == 2 && migrated[1].kind == .landPlace && migrated[1].label == "长安城", "legacy index=2 migrates cleanly", assertions: &assertions)
    }

    /// 陆地、水域、军团、舰队四类长按收藏完整编解码往返与解析。
    private static func testLandWaterArmyFleetRoundTrip(assertions: inout Int) {
        let records: [QuickWheelReach.SavedBookmark] = [
            .init(slot: 0, kind: .landPlace, label: "函谷关", x: 520, y: 360, scale: 8.0, province: 14),
            .init(slot: 1, kind: .waterPlace, label: "东海要冲", x: 1180, y: 490, scale: 5.5),
            .init(slot: 2, kind: .army, label: "关中第一军", x: 512, y: 355, scale: 9.0, unitID: "army-101"),
            .init(slot: 3, kind: .fleet, label: "北洋水师", x: 1140, y: 420, scale: 6.0, unitID: "fleet-77")
        ]
        let encoded = try! JSONEncoder().encode(records)
        let decoded = QuickWheelReach.decodeBookmarks(from: encoded)
        expect(decoded == records, "4-kind bookmark round-trip must match exactly", assertions: &assertions)

        let liveArmies: Set<String> = ["army-101", "army-202"]
        let liveFleets: Set<String> = ["fleet-77"]
        expect(
            QuickWheelReach.resolveBookmark(decoded[0], mapWidth: 1600, mapHeight: 900, provinceCount: 200, liveArmyIDs: liveArmies, liveFleetIDs: liveFleets)
                == .place(x: 520, y: 360, scale: 8.0),
            "valid land place resolves", assertions: &assertions
        )
        expect(
            QuickWheelReach.resolveBookmark(decoded[1], mapWidth: 1600, mapHeight: 900, provinceCount: 200, liveArmyIDs: liveArmies, liveFleetIDs: liveFleets)
                == .place(x: 1180, y: 490, scale: 5.5),
            "valid sea place resolves", assertions: &assertions
        )
        expect(
            QuickWheelReach.resolveBookmark(decoded[2], mapWidth: 1600, mapHeight: 900, provinceCount: 200, liveArmyIDs: liveArmies, liveFleetIDs: liveFleets)
                == .army(unitID: "army-101"),
            "valid army resolves by stable unitID", assertions: &assertions
        )
        expect(
            QuickWheelReach.resolveBookmark(decoded[3], mapWidth: 1600, mapHeight: 900, provinceCount: 200, liveArmyIDs: liveArmies, liveFleetIDs: liveFleets)
                == .fleet(unitID: "fleet-77"),
            "valid fleet resolves by stable unitID", assertions: &assertions
        )
    }

    /// 模拟多存档隔离、切换世界、删除单条收藏、删档清理与重载找回。
    private static func testArchiveIsolationReloadAndDelete(assertions: inout Int) {
        let keyA = QuickWheelReach.bookmarkArchiveKey(archiveID: "save-alpha", branchID: UUID())
        let keyB = QuickWheelReach.bookmarkArchiveKey(archiveID: "save-beta", branchID: UUID())
        let keyNew = QuickWheelReach.bookmarkArchiveKey(archiveID: nil, branchID: UUID())
        expect(keyA == "archive:save-alpha" && keyB == "archive:save-beta" && keyA != keyB, "distinct archives get distinct keys", assertions: &assertions)
        expect(keyNew != nil && keyNew!.hasPrefix("branch:"), "unsaved world falls back to branch key", assertions: &assertions)
        expect(QuickWheelReach.bookmarkArchiveKey(archiveID: "   ", branchID: nil) == nil, "blank key returns nil", assertions: &assertions)

        // 模拟磁盘按存档存储
        var disk = [String: Data]()
        let saveARecords = [
            QuickWheelReach.SavedBookmark(slot: 0, kind: .landPlace, label: "洛阳", x: 600, y: 380, scale: 7.0, province: 12),
            QuickWheelReach.SavedBookmark(slot: 1, kind: .army, label: "虎贲军", x: 610, y: 390, scale: 7.0, unitID: "a-1")
        ]
        let saveBRecords = [
            QuickWheelReach.SavedBookmark(slot: 0, kind: .waterPlace, label: "英吉利海峡", x: 300, y: 240, scale: 6.0)
        ]
        disk[keyA!] = try! JSONEncoder().encode(saveARecords)
        disk[keyB!] = try! JSONEncoder().encode(saveBRecords)

        // 切到 B 世界 -> 只加载 B 的水域收藏，绝不串出 A 的洛阳/虎贲军
        let loadedB = QuickWheelReach.decodeBookmarks(from: disk[keyB!])
        expect(loadedB.count == 1 && loadedB[0].label == "英吉利海峡", "world B sees only world B bookmarks", assertions: &assertions)

        // 切回 A 世界重载 -> 完整找回 A 的 2 条收藏
        var loadedA = QuickWheelReach.decodeBookmarks(from: disk[keyA!])
        expect(loadedA == saveARecords, "reloading world A restores its bookmarks", assertions: &assertions)

        // 在 A 中删除 1 条收藏并重新保存 -> 重载仅余 1 条
        loadedA.removeAll { $0.slot == 1 }
        disk[keyA!] = try! JSONEncoder().encode(loadedA)
        let reloadedA = QuickWheelReach.decodeBookmarks(from: disk[keyA!])
        expect(reloadedA.count == 1 && reloadedA[0].slot == 0, "deleted bookmark stays gone after reload", assertions: &assertions)

        // 删除存档 B -> 清理对应记录
        disk.removeValue(forKey: keyB!)
        expect(QuickWheelReach.decodeBookmarks(from: disk[keyB!]).isEmpty, "deleted archive clears bookmarks", assertions: &assertions)
    }

    /// 核对全部失效目标都返回明确中文提示，绝不静默跳过或错误跳转。
    private static func testStaleTargetResolutions(assertions: inout Int) {
        let deadArmy = QuickWheelReach.SavedBookmark(slot: 0, kind: .army, label: "已覆灭军团", x: 500, y: 400, scale: 6.0, unitID: "army-gone")
        let missingIDArmy = QuickWheelReach.SavedBookmark(slot: 0, kind: .army, label: "缺编号军团", x: 500, y: 400, scale: 6.0, unitID: nil)
        let sunkFleet = QuickWheelReach.SavedBookmark(slot: 1, kind: .fleet, label: "沉没舰队", x: 900, y: 400, scale: 5.0, unitID: "fleet-sunk")
        let oobLand = QuickWheelReach.SavedBookmark(slot: 2, kind: .landPlace, label: "旧图外地点", x: 2400, y: 400, scale: 5.0, province: 10)
        let oobProv = QuickWheelReach.SavedBookmark(slot: 2, kind: .landPlace, label: "越界州郡", x: 400, y: 400, scale: 5.0, province: 999)
        let oobSea = QuickWheelReach.SavedBookmark(slot: 3, kind: .waterPlace, label: "旧图外水域", x: -12, y: 400, scale: 5.0)

        for (name, rec) in [
            ("deadArmy", deadArmy),
            ("missingIDArmy", missingIDArmy),
            ("sunkFleet", sunkFleet),
            ("oobLand", oobLand),
            ("oobProv", oobProv),
            ("oobSea", oobSea)
        ] {
            let res = QuickWheelReach.resolveBookmark(
                rec, mapWidth: 1600, mapHeight: 900, provinceCount: 200,
                liveArmyIDs: ["army-live"], liveFleetIDs: ["fleet-live"]
            )
            if case .unavailable(let reason) = res {
                expect(!reason.isEmpty && reason.count >= 6, "\(name) must return clear Chinese reason, got '\(reason)'", assertions: &assertions)
            } else {
                fatalError("expected .unavailable for \(name), got \(res)")
            }
        }
    }
}
