import XCTest
import Foundation
@testable import LieguojiCore

/// v38.5.1（Phase 2.1）底层像素地图、水系侵蚀与 3D 晕渲、AoH3 省际样条行军内核、
/// 不可变三缓冲快照环、`LGC4` 增量二进制存档、国名 4 种排布与高级要塞实战防御验证套件。
final class V385Phase2KernelTests: XCTestCase {

    // MARK: - 1. PixelMapAtlas (38.5.1): Brushes, Claim, Delete-Merge, 50-Step Undo/Redo, LGPX Codec

    func testPixelMapAtlasEditingUndoRedoAndBinaryRoundTrip() throws {
        var atlas = PixelMapAtlas(width: 128, height: 64, worldWidth: 1600, worldHeight: 800, tileSize: 32, defaultElevation: 8)
        XCTAssertEqual(atlas.tilesX, 4)
        XCTAssertEqual(atlas.tilesY, 2)
        XCTAssertLessThan(atlas.estimatedMemoryBytes, 64 * 1024)
        atlas.clearAllDirty()
        XCTAssertFalse(atlas.hasDirtyTiles)

        var history = PixelMapHistory(maxSteps: 50)

        // 1) 抬升一座岛屿（自动从海洋转为无主陆地）
        let raisePatch = atlas.paintHeight(centerX: 40, centerY: 32, radius: 14, strength: 45, mode: .raise)
        XCTAssertFalse(raisePatch.isEmpty)
        history.record(raisePatch)
        XCTAssertTrue(atlas.hasDirtyTiles)
        let dirty1 = atlas.consumeDirtyTiles()
        XCTAssertFalse(dirty1.isEmpty)
        XCTAssertFalse(atlas.hasDirtyTiles)
        XCTAssertEqual(atlas.provinceIds[atlas.pixelIndex(x: 40, y: 32)], PixelMapAtlas.unownedLandProvince)

        // 2) 一键「划为行省」0 号省
        let claimPatch = atlas.claimUnownedRegion(seedX: 40, seedY: 32, as: 0)
        XCTAssertGreaterThan(claimPatch.changes.count, 50)
        history.record(claimPatch)
        XCTAssertEqual(atlas.provinceIds[atlas.pixelIndex(x: 40, y: 32)], 0)

        // 3) 涂刷 1 号省与 2 号省，再删除 1 号省自动并入邻省
        history.record(atlas.paintProvince(centerX: 44, centerY: 32, radius: 6, provinceId: 1))
        history.record(atlas.paintProvince(centerX: 48, centerY: 32, radius: 4, provinceId: 2))
        let mergePatch = atlas.deleteAndMergeProvince(1)
        XCTAssertFalse(mergePatch.isEmpty)
        history.record(mergePatch)
        XCTAssertFalse(atlas.provinceIds.contains(1), "删除 1 号省后不应残留 1 号省像素")

        // 4) 统计与邻接表验证
        let (stats, adj) = atlas.extractStatsAndAdjacency()
        XCTAssertNotNil(stats[0])
        XCTAssertNotNil(stats[2])
        XCTAssertTrue(adj[0]?.contains(2) == true, "合并后 0 号省与 2 号省应直接接壤")
        XCTAssertEqual(atlas.countLandComponents(minSize: 5), 1)

        // 5) 撤销删除 → 1 号省完整复原；重做 → 再次消失
        let undone = history.undo(on: &atlas)
        XCTAssertNotNil(undone)
        XCTAssertTrue(atlas.provinceIds.contains(1))
        let redone = history.redo(on: &atlas)
        XCTAssertNotNil(redone)
        XCTAssertFalse(atlas.provinceIds.contains(1))

        // 6) LGPX 二进制编解码无损往返 + 篡改校验捕获
        let encoded = atlas.encodeBinary()
        let decoded = try PixelMapAtlas.decodeBinary(encoded)
        XCTAssertEqual(decoded.width, atlas.width)
        XCTAssertEqual(decoded.height, atlas.height)
        XCTAssertEqual(decoded.provinceIds, atlas.provinceIds)
        XCTAssertEqual(decoded.elevations, atlas.elevations)

        var corrupted = encoded
        corrupted[corrupted.count - 1] ^= 0xFF
        XCTAssertThrowsError(try PixelMapAtlas.decodeBinary(corrupted))
    }

    func testPixelMapAtlasAspectPresetsAndMemoryBudget() {
        let d21 = PixelMapAtlas.AspectPreset.ultrawide21x9.dimensions(baseWidth: 1680)
        XCTAssertEqual(d21.width, 1680)
        XCTAssertEqual(d21.height, 720)
        // 2048×1024 5B/px ≈ 10.5 MB，远低于计划表 32 MB 红线
        let big = PixelMapAtlas(width: 2048, height: 1024)
        XCTAssertLessThan(big.estimatedMemoryBytes, 12 * 1024 * 1024)
    }

    // MARK: - 2. PixelHydrology (38.5.2): Tectonic Plates, Priority-Flood, Erosion, Hillshade & Contours

    func testPixelHydrologyDeterminismErosionAndCoastPreservation() {
        let h1 = PixelHydrology.generateTectonicHeights(width: 96, height: 54, seed: "v385-plates", plateCount: 9)
        let h2 = PixelHydrology.generateTectonicHeights(width: 96, height: 54, seed: "v385-plates", plateCount: 9)
        XCTAssertEqual(h1, h2, "同种子板块大陆生成必须 100% 确定性一致")

        var atlas = PixelMapAtlas(width: 96, height: 54)
        atlas.elevations = h1
        let landBefore = atlas.elevations.reduce(0) { $0 + ($1 >= PixelMapAtlas.seaLevel ? 1 : 0) }
        XCTAssertGreaterThan(landBefore, 200, "板块大陆模板应产生可观陆地面积")
        XCTAssertLessThan(landBefore, 96 * 54 - 200, "板块大陆模板四周应保有真实海洋")

        let hydro = PixelHydrology.erodeInland(atlas: &atlas, iterations: 2)
        let landAfter = atlas.elevations.reduce(0) { $0 + ($1 >= PixelMapAtlas.seaLevel ? 1 : 0) }
        XCTAssertEqual(landAfter, landBefore, "内陆侵蚀必须严格保护原始海岸线，不得淹没陆地像素")
        XCTAssertGreaterThan(hydro.maxAccumulation, 10, "Priority-Flood + D8 应汇聚出有效上游流域")
        XCTAssertTrue(atlas.riverFlow.contains(where: { $0 > 0 }), "应生成非零像素河道流量层")

        var style = PixelHydrology.ReliefStyle()
        style.showContours = true
        let rgba = PixelHydrology.bakeHillshadeRGBA(elevations: atlas.elevations, width: 96, height: 54, style: style)
        XCTAssertEqual(rgba.count, 96 * 54 * 4)
        let rgbaRepeat = PixelHydrology.bakeHillshadeRGBA(elevations: atlas.elevations, width: 96, height: 54, style: style)
        XCTAssertEqual(rgba, rgbaRepeat, "3D 晕渲与等高线烘焙必须确定性一致")
    }

    // MARK: - 3. SplineMovementKernel (38.5.3): <=64B Slot, Maginot Bypass, Spline Smoothness

    func testSplineMovementKernelSlotSizeFortressBypassAndAdvance() throws {
        // 单军状态槽严格 <= 64 字节
        XCTAssertLessThanOrEqual(MemoryLayout<SplineMovementKernel.ArmyMotionSlot>.stride, 64)

        // 构造经典「马奇诺正面 vs 低地阿登侧翼」拓扑：
        // 0(德军出发) --[直达 1(马奇诺 Lv.9)]--> 4(巴黎)
        // 0(德军出发) --> 2(比利时) --> 3(阿登/色当) --> 4(巴黎)
        let nodes = [
            SplineMovementKernel.NodeInput(x: 100, y: 50), // 0: 德国
            SplineMovementKernel.NodeInput(x: 50, y: 50),  // 1: 斯特拉斯堡/马奇诺
            SplineMovementKernel.NodeInput(x: 80, y: 20),  // 2: 比利时
            SplineMovementKernel.NodeInput(x: 35, y: 22),  // 3: 色当
            SplineMovementKernel.NodeInput(x: 0, y: 50),   // 4: 巴黎
        ]
        let edges = [
            SplineMovementKernel.EdgeInput(from: 0, to: 1, gateX: 75, gateY: 50),
            SplineMovementKernel.EdgeInput(from: 1, to: 4, gateX: 25, gateY: 50),
            SplineMovementKernel.EdgeInput(from: 0, to: 2, gateX: 92, gateY: 34),
            SplineMovementKernel.EdgeInput(from: 2, to: 3, gateX: 58, gateY: 18),
            SplineMovementKernel.EdgeInput(from: 3, to: 4, gateX: 16, gateY: 36),
        ]
        let kernel = SplineMovementKernel(nodes: nodes, edges: edges)
        let ws = SplineMovementKernel.Workspace()

        // 无要塞时走最短直线 0 -> 1 -> 4
        let direct = try XCTUnwrap(kernel.findPath(from: 0, to: 4, modifiers: .init(allowCode: [1, 1, 1, 1, 1]), workspace: ws))
        XCTAssertEqual(direct.nodes, [0, 1, 4])

        // 1 号州筑成 Lv.9 马奇诺要塞时，自动绕行 0 -> 2 -> 3 -> 4！
        let bypass = try XCTUnwrap(kernel.findPath(from: 0, to: 4, modifiers: .init(allowCode: [1, 9, 1, 1, 1]), workspace: ws))
        XCTAssertEqual(bypass.nodes, [0, 2, 3, 4], "Lv.9 马奇诺要塞正面必须引导省际寻路自动绕道低地/阿登")

        // 连续样条端点精确贴合
        let pStart = kernel.sampleEdge(from: 0, to: 2, progress: 0)
        let pEnd = kernel.sampleEdge(from: 0, to: 2, progress: 1)
        XCTAssertEqual(pStart.x, 100, accuracy: 1e-4)
        XCTAssertEqual(pEnd.x, 80, accuracy: 1e-4)

        // Catmull-Rom 折线平滑保留首尾端点且点数增加
        let spline = kernel.bakeRouteSpline(bypass.nodes, subdivisionsPerLeg: 2)
        XCTAssertGreaterThan(spline.count, bypass.nodes.count * 2)
        XCTAssertEqual(spline[0], 100, accuracy: 1e-4)
        XCTAssertEqual(spline[spline.count - 2], 0, accuracy: 1e-4)

        // 推进 ArmyMotionSlot 直至抵达终点
        let firstEdge = try XCTUnwrap(kernel.findEdge(from: 0, to: 2))
        var slot = SplineMovementKernel.ArmyMotionSlot(
            armyIdHash: 42,
            fromNode: 0,
            toNode: 2,
            routeOffset: 0,
            routeLength: Int16(bypass.nodes.count),
            routeStep: 0,
            progress: 0,
            speed: 50,
            edgeLength: kernel.edgeArcLength[firstEdge],
            flags: 1
        )
        SplineMovementKernel.advanceSlot(&slot, dtDays: 10.0, routeNodes: bypass.nodes, kernel: kernel)
        XCTAssertFalse(slot.isMoving)
        XCTAssertEqual(slot.fromNode, 4)
        XCTAssertEqual(slot.progress, 1.0, accuracy: 1e-4)
    }

    // MARK: - 4. RenderSnapshotRing (38.5.5): Triple-Buffer Coalescing & Monotonic Generations

    func testRenderSnapshotRingTripleBufferCoalescing() throws {
        let ring = RenderSnapshotRing<CompactWorldSnapshot>()
        XCTAssertNil(ring.readIfNewer(after: 0))

        func makeSnap(_ day: Int) -> CompactWorldSnapshot {
            CompactWorldSnapshot(
                day: day, year: 1939, month: 9, dayOfMonth: day,
                ownersHash: UInt64(day), ownerDiffs: [], armies: [], fleets: []
            )
        }
        let g1 = ring.publish(makeSnap(1))
        let g2 = ring.publish(makeSnap(2))
        let g3 = ring.publish(makeSnap(3))
        let g4 = ring.publish(makeSnap(4))
        XCTAssertEqual([g1, g2, g3, g4], [1, 2, 3, 4])

        // 连续发布 4 帧未消费 → 应折叠 3 帧，读端直接 O(1) 拿到最新第 4 帧
        let read1 = try XCTUnwrap(ring.readIfNewer(after: 0))
        XCTAssertEqual(read1.generation, 4)
        XCTAssertEqual(read1.snapshot.day, 4)
        XCTAssertNil(ring.readIfNewer(after: 4), "无新帧时应返回 nil 避免冗余重绘")

        let st = ring.stats
        XCTAssertEqual(st.published, 4)
        XCTAssertEqual(st.consumed, 1)
        XCTAssertEqual(st.coalesced, 3)
    }

    // MARK: - 5. SaveFormatV4 (38.5.7): Incremental LGC4, Fast Header-Only Read, Checksum

    func testSaveFormatV4EncodeDecodeHeaderOnlyAndIntegrity() throws {
        let header = SaveFormatV4.SaveHeader(
            worldId: "w-1939",
            title: "二战欧陆 · 1939",
            scenarioId: "ww2_europe_1939",
            dateText: "1939年9月1日",
            staticsHash: "0123456789abcdef0123456789abcdef",
            day: 42,
            nationCount: 28,
            provinceCount: 540,
            armyCount: 196,
            fleetCount: 24,
            savedAtUnixMs: 1_760_000_000_000,
            isAutosave: true
        )
        let dyn = Data(repeating: 0x5A, count: 8192)
        let thumb = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])

        let blob = try SaveFormatV4.encode(header: header, dynamicPayload: dyn, staticsPayload: nil, thumbnail: thumb)
        XCTAssertTrue(SaveFormatV4.isLGC4(blob))
        // LZ4 压缩后重复载荷应大幅缩小，且 WireCodec 不重复压缩 LGC4
        XCTAssertLessThan(blob.count, dyn.count / 2)
        XCTAssertEqual(WireCodec.compress(blob), blob, "WireCodec 应对 LGC4 零拷贝透传")

        let fast = try SaveFormatV4.readHeaderOnly(blob, includeThumbnail: true)
        XCTAssertEqual(fast.header.title, "二战欧陆 · 1939")
        XCTAssertEqual(fast.header.day, 42)
        XCTAssertTrue(fast.header.hasThumbnail)
        XCTAssertFalse(fast.header.hasEmbeddedStatics)
        XCTAssertEqual(fast.thumbnail, thumb)

        let full = try SaveFormatV4.decode(blob)
        XCTAssertEqual(full.dynamicPayload, dyn)
        XCTAssertNil(full.staticsPayload)

        var bad = blob
        bad[bad.count - 3] ^= 0x7F
        XCTAssertThrowsError(try SaveFormatV4.decode(bad))
    }

    // MARK: - 6. NationLabelLayout (38.5.6): 4 FMS v2 Modes + Dual-Line Splitting

    func testNationLabelFourLayoutModes() {
        XCTAssertEqual(MapLODLayout.splitDualLine("大日本帝国"), ["大日本", "帝国"])
        XCTAssertEqual(MapLODLayout.splitDualLine("中华民国"), ["中华", "民国"])
        XCTAssertEqual(MapLODLayout.splitDualLine("大唐"), ["大唐"])

        for mode in MapLODLayout.NationLabelLayout.allCases {
            let lines = MapLODLayout.buildNationLabelLines(
                text: "法兰西第三共和",
                centerX: 400, centerY: 300,
                angle: 0.12,
                worldEm: 18,
                spineX0: 320, spineY0: 310,
                spineX1: 400, spineY1: 288,
                spineX2: 480, spineY2: 310,
                layout: mode
            )
            if mode == .dualLine {
                XCTAssertEqual(lines.count, 2, "长国名在直线双行模式下应折为两行")
                XCTAssertLessThan(lines[0].y1, lines[1].y1, "第一行应位于第二行上方")
            } else {
                XCTAssertEqual(lines.count, 1)
                if mode == .horizontal {
                    XCTAssertEqual(lines[0].y0, lines[0].y2, accuracy: 1e-4)
                } else if mode == .arch {
                    XCTAssertLessThan(lines[0].y1, lines[0].y0, "腹地弧形拱顶应向上弯曲")
                }
            }
        }
    }

    // MARK: - 7. CombatReader Lv.4-10 Fortress Preservation + Protocol v42

    func testManualFortressDoesNotDowngradeLv9MaginotInCombatReader() throws {
        // 验证 protocolRevision 已同步升级至 42 / build 258
        XCTAssertGreaterThanOrEqual(EngineProtocolVersion.protocolRevision, 42)
        XCTAssertGreaterThanOrEqual(EngineProtocolVersion.serverEngineBuild, 258)

        let lv9Row = JS.object()
        lv9Row.storedDefense = JS(9.0)
        lv9Row.locked = JS(false)
        lv9Row.manualSet = JS(true)
        lv9Row.manualFortress = JS(true)
        XCTAssertEqual(CombatReader.effectiveProvinceDefense(lv9Row), 9.0, accuracy: 0.01, "manualFortress 开启时 Lv.9 马奇诺实战城防必须维持 9.0，严禁被压成 3.0")

        // 黄金测试兼容：stored <= 3 且 manualFortress = true 仍保底返回 3.0
        let lv2Row = JS.object()
        lv2Row.storedDefense = JS(2.0)
        lv2Row.locked = JS(false)
        lv2Row.manualSet = JS(true)
        lv2Row.manualFortress = JS(true)
        XCTAssertEqual(CombatReader.effectiveProvinceDefense(lv2Row), 3.0, accuracy: 0.01)

        // 超过上限封顶 10.0
        let lv12Row = JS.object()
        lv12Row.storedDefense = JS(12.0)
        lv12Row.locked = JS(false)
        lv12Row.manualSet = JS(false)
        lv12Row.manualFortress = JS(false)
        XCTAssertEqual(CombatReader.effectiveProvinceDefense(lv12Row), 10.0, accuracy: 0.01)
    }
}
