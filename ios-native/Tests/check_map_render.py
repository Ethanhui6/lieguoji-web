#!/usr/bin/env python3
"""编译并运行原生地图的纯 Swift 探针。

在仓库任意目录运行 python3 ios-native/Tests/check_map_render.py，或传入 --root 仓库路径。
依赖 PATH 中的 swiftc。只在系统临时目录生成可执行文件，无须安装 UIKit 或 Metal。
检查实际 Swift 符号，不复制旧版算法。真机渲染、触控与 Metal 编译仍需 iOS 验证。
"""
from argparse import ArgumentParser
import os
from pathlib import Path
import re
import subprocess
import tempfile


def symbol(text, declaration):
    """取同一缩进范围的 Swift 声明。若符号消失或重复，不会静默改用旧夹具。"""
    start = re.compile(r"^(?P<indent>[ \t]*)" + re.escape(declaration), re.MULTILINE)
    matches = list(start.finditer(text))
    if len(matches) != 1:
        raise ValueError(f"预期一个 Swift 符号，实际为 {len(matches)} 个。{declaration}")
    match = matches[0]
    end = re.compile("^" + re.escape(match["indent"]) + r"\}[ \t]*$", re.MULTILINE).search(text, match.end())
    if end is None:
        raise ValueError(f"未找到 Swift 声明结束位置。{declaration}")
    return text[match.start():end.end()] + "\n"


def source(root, march_only=False):
    def read(path):
        return (root / path).read_text(encoding="utf-8-sig")

    renderer = read("Render/MapRenderer.swift")
    motion = read("Core/Sources/LieguojiCore/08_SyncProtocol/MotionSmoothingV178.swift")
    layout = read("Render/SettlementLayout.swift")
    march = [
        read("Core/Sources/LieguojiCore/02_GeographyGIS/MapCamera.swift"),
        "\n#if !canImport(Darwin)\ntypealias CFTimeInterval = Double\n#else\nimport CoreFoundation\n#endif\n",
        "enum MotionSmoothingV178 {", symbol(motion, "public enum WeakNetMotion {"), "}",
        symbol(read("Render/PassageManifest.swift"), "struct ShoreTransfer:"),
        symbol(read("Core/Sources/LieguojiCore/01_CoreKernel/GameState.swift"), "public enum CityGate:"),
        "struct SettlementLayout {",
        next(line for line in layout.splitlines() if line.strip().startswith("enum Shore:")),
        symbol(layout, "struct Bank:"), symbol(layout, "struct Instance:"), "}",
        read("Render/MarchGait.swift"),
        symbol(read("Render/SettlementMarch.swift"), "struct SettlementMarch {"),
        symbol(renderer, "struct PathMotionState {"),
        """struct MarchDemandFixture {
            var needsArmyPresentation = true, gateAnimating = false, finishingConfirmedMarch = false
            var simDaysPerSecond = 2.0, lastArrivalTime = 0.0
            var pinnedFrameTime: Double?
            var arriving = [String: PathMotionState.Arrival]()
            var pathMotions = [String: PathMotionState]()
            func CACurrentMediaTime() -> Double { fatalError("missing playback time") }
        """,
        symbol(renderer, "var hasActivePathMotions:"), "}",
    ]
    if march_only:
        return "\n".join(march + [symbol(TESTS, "func testMarchClock()"),
                                    symbol(TESTS, "func testMarchCadence()"),
                                    symbol(TESTS, "func testRouteHandoff()"),
                                    symbol(TESTS, "func testMarchRecovery()"),
                                    symbol(TESTS, "func testLateMarchContact()"),
                                    symbol(TESTS, "func testMultiScreenMarch()"),
                                    symbol(TESTS, "func testInterruptedMarch()"),
                                    "testMarchClock()\ntestMarchCadence()\ntestRouteHandoff()\ntestMarchRecovery()\ntestLateMarchContact()\ntestMultiScreenMarch()\ntestInterruptedMarch()"])

    # 根视图必须在联网响应之前独立发起底图加载，标题页仍负责从其它抽屉恢复检查。
    root_view = read("App/LieguojiApp.swift")
    title = read("App/TitleViews.swift")
    if ".task { await model.loadBackdrop() }" not in root_view or ".task(id: mayCheckRelease)" not in title:
        raise ValueError("缺少独立的开屏底图任务或标题更新复查")
    # 手动检查迁入行宫。标题页只负责空闲时复查，实际显示更新详情后才能给该版本记一次提醒。
    hub = read("App/OnlineHubViews.swift")
    platform = read("App/OnlinePlatform.swift")
    observe = symbol(title, "@MainActor private func observeTitleRelease()")
    refresh = symbol(platform, "func refreshTitleVersion(returned: Bool)")
    if ("await observeTitleRelease()" not in title or "await platform.refreshTitleVersion(" not in observe
            or "presentAvailableUpdate(manual: false)" not in refresh):
        raise ValueError("标题复查必须沿自动提醒路径检查可用版本")
    if ("OnlineHubSheet(platform: platform" not in title
            or "onOpenAppUpdate: { showAppUpdate = true }" not in hub
            or ".sheet(isPresented: $showAppUpdate)" not in hub
            or "HubAppUpdateSheetContainer(platform: platform)" not in hub):
        raise ValueError("标题到行宫的手动版本入口未接通")
    manual = symbol(hub, "private struct HubAppUpdateSheetContainer:")
    record = r"CloudUpdateSheet\(platform: platform\)\s*\.onAppear\s*\{\s*platform\.didShowUpdateSheet\(\)\s*\}"
    if ".sheet(isPresented: $platform.showUpdateSheet)" not in root_view or any(
            not re.search(record, code) for code in (root_view, manual)):
        raise ValueError("自动与手动入口都应在实际展示后记录提醒")
    labels = read("Render/MetalLabelRenderer.swift")
    profiler = read("Render/PerfLog.swift")
    parts = [
        symbol(read("App/GameModel+FoundingAndEvents.swift"), "struct EventReadingState {"),
        symbol(read("App/Engine.swift"), "struct ChronicleEntry:"),
        symbol(read("App/RadialActionWheel.swift"), "enum WheelSelection {"),
        symbol(read("App/PaperUI.swift"), "enum PaperScale {"),
        symbol(read("App/PaperUI.swift"), "struct StatisticsRow:"),
        "#if canImport(FoundationNetworking)\nimport FoundationNetworking\n#endif\n",
        symbol(read("App/OnlinePlatform.swift"), "struct CloudChangelogEntry:"),
        symbol(read("App/OnlinePlatform.swift"), "struct AppUpdateInfo:"),
        symbol(read("App/OnlinePlatform.swift"), "struct PublishedClient:"),
        symbol(read("App/ReleaseNotesSheet.swift"), "enum ReleaseLedger {"),
        symbol(read("Render/MapView.swift"), "struct MapPressAnchor {"),
        *march,
        symbol(renderer, "struct MapArtworkBlend {"),
        read("Render/SeaSurface.swift"),
        symbol(renderer, "struct ScrollMountLayout {"),
        read("Core/Sources/LieguojiCore/02_GeographyGIS/MapLODLayout.swift"),
        symbol(renderer, "enum HarbourDetail {"),
        symbol(read("App/ArmySheets.swift"), "enum UnitMarkInk {"),
        symbol(renderer, "struct AirSortieRenderItem:"),
        symbol(renderer, "struct AirContinuity {"),
        symbol(renderer, "final class SpriteBatchStore<Element> {"),
        symbol(renderer, "struct ArmyMapLOD {"),
        symbol(profiler, "final class FrameStageProfiler:"),
        read("Render/BattleFronts.swift"),
        read("Render/SiegeFormationLayout.swift"),
        read("Render/SiegeMarker.swift"),
        symbol(renderer, "struct ArmySprite:"),
        symbol(renderer, "struct MarchInk {"),
        # 只替代几何点选所需的输入，抽取实际投影、偏移和命中算法。
        """final class HitFixture {
            var showArmies = true
            var reveal: Float = 1
            var camera = MapCamera(centerX: 0, centerY: 0, scale: 1)
            struct MapStub {
                struct Meta { var regionalMapRegion: String? }
                var meta = Meta()
            }
            var map = MapStub()
            var iconScale: Float = 1
            var lastViewportSize = CGSize(width: 428, height: 926)
            var lastEvaluatedSprites: [(spriteIdx: Int, sprite: ArmySprite, pos: SIMD2<Float>, spread: SIMD2<Float>)] = []
        """,
        symbol(renderer, "var regionalIconFactor:"),
        symbol(renderer, "var mapIconPoints:"),
        symbol(renderer, "static func iconZoom("),
        symbol(renderer, "static func iconPoints("),
        symbol(renderer, "struct TroopProjection {"), "var submittedTroops: TroopProjection?",
        symbol(renderer, "func recordTroopProjection(viewport:"),
        symbol(renderer, "func renderedArmies(at point:"),
        symbol(renderer, "func renderedArmies(in rect:"),
        "}", TESTS,
    ]
    return "\n".join(parts)


TESTS = r'''
func testBattleFronts() {
    typealias Unit = BattleFronts.Unit
    let units = [Unit(id: "A", nation: 2, point: SIMD2(3, 3)),
                 Unit(id: "B", nation: 0, point: SIMD2(4, 3)),
                 Unit(id: "C", nation: 1, point: SIMD2(2, 3)),
                 Unit(id: "D", nation: 1, point: SIMD2(3, 3))]
    func unit(_ i: Int) -> Unit? { units.indices.contains(i) ? units[i] : nil }
    let pairs = [[2,0],[1,0],[0,1],[0,8],[0,0],[2,3],[]]
    let initial = BattleFronts(pairs: pairs, previous: [:], unit: unit)
    precondition(initial.contacts.count == 2 && Set(initial.contacts.map(\.key)).count == 2)
    precondition(initial.contacts.allSatisfy { $0.right == 0 })
    precondition(initial.facing["A"]?.opponent == "B")
    let held = BattleFronts(pairs: [[0,3],[0,1]], previous: initial.facing, unit: unit)
    precondition(held.facing["A"]?.opponent == "B")
    let changed = BattleFronts(pairs: [[2,0]], previous: held.facing, unit: unit)
    precondition(changed.facing["A"]?.direction == SIMD2(-1,0))
    precondition(changed.facing["A"]?.midpoint == SIMD2(2.5,3) && changed.facing["B"] == nil)
    let together = BattleFronts(pairs: [[3,0]], previous: [:], unit: unit)
    precondition(together.facing["A"]!.direction == -together.facing["D"]!.direction)
    let turn = BattleFronts.turn(from: SIMD2(1,0), to: SIMD2(-1,0), step: 0.5)
    precondition(abs(turn.x) < 0.001 && abs(turn.y - 1) < 0.001)
    var marching = SIMD2<Float>(1, 0)
    for _ in 0..<90 {
        let next = BattleFronts.turn(from: marching, to: SIMD2(-1, 0), step: 0.08)
        precondition(next.x <= marching.x + 0.00001 && abs(hypot(next.x, next.y) - 1) < 0.0001)
        marching = next
    }
    precondition(marching == SIMD2(-1, 0))
    precondition(BattleFronts(pairs: [], previous: held.facing, unit: unit).facing.isEmpty)
    let p = CGPoint(x: 160, y: 90), screen = CGSize(width: 320, height: 640)
    let protected = CGRect(x: 136, y: 55, width: 48, height: 52)
    let free = BattleFronts.badge(p, scale: 1, detail: true, occupied: [], viewport: screen,
                                  blocked: { protected.intersects($0) })!
    precondition(free != p && !protected.intersects(CGRect(x: free.x-30, y: free.y-43, width: 60, height: 73)))
    let dense = BattleFronts.badge(p, scale: 1, detail: true, occupied: [], viewport: screen, blocked: { _ in true })
    precondition(dense == nil)
    precondition(BattleFronts.badge(p, scale: 1, detail: true, occupied: [], viewport: screen) == p)
    print("PASS battle crest blocked by troop label, crowded fallback, restored original anchor")
    var occupied = [p]
    precondition(BattleFronts.badge(p, scale: 1, detail: false, occupied: occupied, viewport: screen) == nil)
    for _ in 0..<2 {
        let extra = BattleFronts.badge(p, scale: 1, detail: true, occupied: occupied, viewport: screen)!
        precondition(!occupied.contains(extra))
        occupied.append(extra)
    }
    let nextRow = BattleFronts.badge(p, scale: 1, detail: true, occupied: occupied, viewport: screen)!
    precondition(abs(nextRow.y - p.y) >= 73)
    for edge in [CGPoint.zero, CGPoint(x: 320, y: 640)] {
        var placed = [CGPoint]()
        for _ in 0..<3 {
            let spot = BattleFronts.badge(edge, scale: 1, detail: true, occupied: placed, viewport: screen)!
            precondition((30...290).contains(spot.x) && (43...610).contains(spot.y))
            precondition(!placed.contains { abs(spot.x - $0.x) < 60 && abs(spot.y - $0.y) < 73 })
            placed.append(spot)
        }
    }
    precondition(BattleFronts.badge(CGPoint(x: -100, y: 90), scale: 1, detail: true, occupied: [], viewport: screen) == nil)
    print("PASS multi-party fronts, stable opponent selection, changing target and ceasefire")
}
testBattleFronts()

func testSeaSurface() {
    var time = SeaSurface()
    time.tick(10, animate: true)
    time.tick(10.05, animate: true)
    time.tick(42, animate: false)
    precondition(abs(time.time - 0.05) < 1e-8)
    time.tick(.nan, animate: true)
    time.tick(42.02, animate: true)
    precondition(abs(time.time - 0.07) < 1e-8)
    time.tick(80, animate: true)
    precondition(abs(time.time - 0.17) < 1e-8)
    let source = Array(repeating: [18, 33, 47, 255] as [UInt8], count: 77).flatMap { $0 }
    var bytes = source
    precondition(!SeaSurface.pack([0, 1], into: &bytes) && bytes == source)
    let mask = (0...76).flatMap { [UInt8(96), UInt8($0)] }
    precondition(SeaSurface.pack(mask, into: &bytes))
    for i in 0...76 {
        let p = i*4
        precondition(bytes[p...p+2] == source[p...p+2])
        precondition(abs(Double(bytes[p+3])/255 - Double(i)/76) <= 0.5/255)
    }
    let first = bytes
    precondition(!SeaSurface.pack(mask, into: &bytes, lakes: [1]) && bytes == first)
    for lake: UInt8 in [0, 1] {
        precondition(SeaSurface.pack(mask, into: &bytes, lakes: Array(repeating: lake, count: 77)))
        var levels = Set<UInt8>()
        for i in 0...76 {
            let p = i * 4, a = bytes[p+3]
            precondition(bytes[p...p+2] == source[p...p+2])
            precondition(lake == 0 ? a <= 104 : a >= 151)
            precondition(abs(Double(min(a, 255-a))/104 - Double(i)/76) <= 0.5/104)
            levels.insert(a)
        }
        precondition(levels.count == 77)
    }
    print("PASS sea/lake masks, colour preservation, paused clock and resume")
}
testSeaSurface()

func testBlend() {
    var blend = MapArtworkBlend()
    var t = 0.0
    for i in 0...4000 {
        let on = (i / 8) % 2 == 0
        let previous = blend.weight
        let oldTarget = blend.target
        let next = blend.advance(enabled: on, now: t, reducedMotion: false)
        precondition(next >= 0 && next <= 1)
        if oldTarget != blend.target { precondition(next == previous) }
        else { precondition(on ? next >= previous : next <= previous) }
        t += 1.0 / 120
    }
    _ = blend.advance(enabled: true, now: t, reducedMotion: true)
    precondition(blend.advance(enabled: true, now: t + 0.121, reducedMotion: true) == 1)
    _ = blend.advance(enabled: false, now: t + 1, reducedMotion: false)
    precondition(blend.advance(enabled: false, now: t + 1.361, reducedMotion: false) == 0)
    precondition(!blend.animating)
    print("PASS 4001-step map blend, reversal, reduced motion and idle")
}

func testCamera() {
    var checks = 0
    for (w, h) in [(428.0, 926.0), (926, 428), (320, 568), (1112, 834)] {
        let vp = (w, h)
        for size in [(1600.0, 900.0), (6800, 2800), (400, 600)] {
            var cam = MapCamera.cover(map: size, viewport: vp)
            let bounds = MapCamera.scaleBounds(map: size, viewport: vp)
            for n in 0...2000 {
                let a = Double(n) * 0.1
                let x = w / 2 + 20 * sin(a), y = h / 2 + 30 * cos(a)
                let dx = sin(a), dy = cos(a)
                let before = cam.toWorld(x: x, y: y, viewport: vp)
                let press = MapPressAnchor(screen: CGPoint(x:x, y:y), camera:cam, viewport:vp)!
                let drift = cam.toWorld(x:x+11.75, y:y, viewport:vp)
                precondition(abs(press.world.x - drift.x) > 1e-7)
                let moved = cam.panned(dx: dx, dy: dy)
                cam = moved.zoomed(by: 1 + 0.01 * sin(a), anchorX: x + dx, anchorY: y + dy, viewport: vp, bounds: bounds)
                let after = cam.toWorld(x: x + dx, y: y + dy, viewport: vp)
                precondition(abs(before.x - after.x) + abs(before.y - after.y) < 1e-7)
                precondition(press.world == SIMD2(before.x,before.y) && press.screen == CGPoint(x:x, y:y))
                cam = cam.clamped(map: size, viewport: vp, margin: 26)
                precondition(cam.isValid && bounds.contains(cam.scale))
                checks += 1
            }
        }
    }
    let cam = MapCamera(centerX: 1, centerY: 1, scale: 2)
    precondition(MapPressAnchor(screen: .zero, camera: cam, viewport: (0, 1)) == nil)
    precondition(MapPressAnchor(screen: CGPoint(x: CGFloat.nan, y: 3), camera: cam, viewport: (400, 900)) == nil)
    print("PASS touch-down, 11.75pt drift, camera anchor and map bounds", checks)
}

func testProfiler() {
    let profiler = FrameStageProfiler()
    for i in 1...600 {
        profiler.record(.gestureToSubmit, ms: Double(i))
        profiler.record(.gestureToPresent, ms: Double(i + 1))
    }
    profiler.record(.landscapeBake, ms: 2.1)
    profiler.recordGPUBackpressure()
    let table = profiler.reportTable()
    precondition(table.contains(String(format: "gesture_submit\t%.2f\t%.2f\t%.2f", 541.0, 594.0, 599.0)))
    precondition(table.contains(String(format: "gesture_present\t%.2f\t%.2f\t%.2f", 542.0, 595.0, 600.0)))
    precondition(table.contains("gpuBusy=1"))
    print("PASS gesture metrics ring and percentiles")
}

func testLOD() {
    let lod = ArmyMapLOD(fit: 0.2)
    precondition(lod.compact(scale: lod.entry - 0.001, wasCompact: false))
    precondition(!lod.compact(scale: lod.entry + 0.001, wasCompact: false))
    precondition(lod.compact(scale: lod.entry + 0.001, wasCompact: true))
    precondition(!lod.compact(scale: lod.exit + 0.001, wasCompact: true))
    for n in [1,12,60] {
        let offsets = (0..<n).map(ArmyMapLOD.offset)
        precondition(Set(offsets).count == n && offsets.first == .zero)
        precondition(offsets.allSatisfy { hypot($0.x, $0.y) < 1.251 })
    }
    print("PASS independent markers, bounded offsets and detail hysteresis")
}

func testSiegeFlanks() {
    typealias P = SIMD2<Float>
    // Geometry replay of 802's 20e (seed 20261101, day 619). The report
    // recorded the camera and eight contacts, not a copy of their save.
    let lens = MapCamera(centerX: 1207.836669921875, centerY: 608.1533203125, scale: 5.5)
    let city = P(Float(lens.centerX), Float(lens.centerY))
    let probe = HitFixture()
    probe.lastViewportSize = CGSize(width: 402, height: 874)
    var reads = 0, worst: Float = 0
    for (home, away) in [(7, 1), (1, 7), (12, 12), (216, 0)] {
        let count = home + away
        var reference = [P]()
        for step in 0...(count > 24 ? 1 : count) {
            probe.camera = lens.oriented(heading: Double(step) * 0.83, pitch: 0.47)
            let icon = Float(probe.mapIconPoints)
            let view = SiegeMarker.View(camera: probe.camera, viewport: probe.lastViewportSize, icon: icon)
            var centers = [P]()
            probe.lastEvaluatedSprites.removeAll(keepingCapacity: true)
            for i in 0..<count {
                let side = i >= home, selected = i == step - 1
                let rank = side ? i - home : i
                let marker = SiegeMarker(city: city, attacking: side, rank: rank)
                let at = city + P(Float(i % 3) - 1, Float(i % 2))
                let shift = marker.offset(at: at, selected: selected, view: view)!
                let d = probe.camera.screenDelta(Double(at.x - city.x), Double(at.y - city.y))
                let center = P(Float(d.x), Float(d.y)) + shift * (selected ? 1.3 * icon : icon)
                precondition((side ? center.x : -center.x) >= 61 + 0.75 * icon)
                let unit = ArmySprite(army: i, x: at.x, y: at.y, unit: "Cavalry", nation: side ? 1 : 0,
                                      selected: selected, key: "flank-\(i)", siege: marker)
                probe.lastEvaluatedSprites.append((i, unit, at, shift))
                if !reference.isEmpty {
                    let move = center - reference[i]
                    worst = max(worst, hypot(move.x, move.y))
                }
                if count <= 24 {
                    for j in centers.indices {
                        let delta = center - centers[j]
                        let spacing = selected || j == step - 1 ? 1.15 * icon : icon
                        precondition(hypot(delta.x, delta.y) >= spacing - 0.0001)
                    }
                }
                centers.append(center)
            }
            if reference.isEmpty { reference = centers }
            probe.recordTroopProjection(viewport: view.viewport, markers: true, badges: false)
            // A later turn cannot change the targets of the last submitted frame.
            probe.camera = lens.panned(dx: 80, dy: 60)
            for (i, center) in centers.enumerated() {
                let p = CGPoint(x: 201 + CGFloat(center.x), y: 437 + CGFloat(center.y))
                let id = "flank-\(i)"
                precondition(probe.renderedArmies(at: p).first?.key == id)
                let box = CGRect(x: p.x - 0.75, y: p.y - 0.75, width: 1.5, height: 1.5)
                precondition(probe.renderedArmies(in: box) == [id])
                reads += 1
            }
            precondition(probe.renderedArmies(at: CGPoint(x: 201, y: 437)).isEmpty)
        }
    }
    precondition(worst < 0.001)
    print("PASS 20e flank geometry, rotation and selection, 216 stacked,", reads, "taps and boxes, max drift pt", worst)
}

func testHit() {
    let probe = HitFixture()
    let a = ArmySprite(army: 10, x: 0, y: 0, unit: "Infantry", nation: 1, selected: false, key: "A")
    let b = ArmySprite(army: 11, x: 100, y: 0, unit: "Infantry", nation: 1, selected: false, key: "B")
    probe.lastEvaluatedSprites = [(0, a, SIMD2(100, 0), SIMD2(1, 0)), (1, b, .zero, .zero)]
    precondition(probe.renderedArmies(at: CGPoint(x: 215, y: 463)).isEmpty)
    probe.recordTroopProjection(viewport: probe.lastViewportSize, markers: true, badges: true)
    let spread = HitFixture.iconPoints(1, iconScale: 1)
    precondition(probe.renderedArmies(in: CGRect(x: 313 + spread, y: 462, width: 2, height: 2)) == ["A"])
    precondition(probe.renderedArmies(in: CGRect(x: 313, y: 462, width: 2, height: 2)).isEmpty)
    precondition(probe.renderedArmies(at: CGPoint(x: 215, y: 463)).first?.key == "B")
    precondition(probe.renderedArmies(at: CGPoint(x: 322, y: 463)).first?.key == "A")
    precondition(probe.renderedArmies(at: CGPoint(x: 58, y: 80)).isEmpty)
    let still = probe.camera
    probe.camera = MapCamera(centerX: -50, centerY: 0, scale: 23).oriented(heading: 1.8, pitch: 0.7)
    precondition(probe.renderedArmies(at: CGPoint(x: 322, y: 463)).first?.key == "A")
    precondition(probe.renderedArmies(in: CGRect(x: 313 + spread, y: 462, width: 2, height: 2)) == ["A"])
    probe.recordTroopProjection(viewport: probe.lastViewportSize, markers: true, badges: false)
    precondition(probe.renderedArmies(at: CGPoint(x: 322, y: 463)).isEmpty)
    probe.camera = still
    // Same production projection for the selected marker, tap and selection
    // rectangle. Its former anchor must remain available to inspect the city.
    for heading in [0.0, 1.4, -2.1] {
        probe.camera = still.oriented(heading: heading, pitch: 0.5)
        var besieger = a
        besieger.selected = true
        besieger.siege = SiegeMarker(city: .zero, attacking: true, rank: 0)
        let view = SiegeMarker.View(camera: probe.camera, viewport: probe.lastViewportSize, icon: Float(spread))
        let offset = besieger.siege!.offset(at: .zero, selected: true, view: view)!
        probe.lastEvaluatedSprites = [(0, besieger, .zero, offset)]
        probe.recordTroopProjection(viewport: probe.lastViewportSize, markers: true, badges: false)
        let point = CGPoint(x: 214 + Double(offset.x) * spread * 1.3, y: 463)
        precondition(probe.renderedArmies(at: point).map(\.key) == [a.key])
        precondition(probe.renderedArmies(at: CGPoint(x: 214, y: 463)).isEmpty)
        precondition(probe.renderedArmies(in: CGRect(x: point.x - 1, y: point.y - 1, width: 2, height: 2)) == [a.key])
        precondition(probe.renderedArmies(in: CGRect(x: 212, y: 461, width: 4, height: 4)).isEmpty)
    }
    probe.camera = still
    var ship = b
    ship.army = -1
    ship.unit = "Fleet"
    let transfer = ShoreTransfer(ship: .zero, land: SIMD2(-0.6, 3), province: 6, landing: true)
    for heading in [0.0, 1.0, 2.9, -1.4] {
        probe.camera = probe.camera.oriented(heading: heading, pitch: 0.6)
        probe.camera.scale = 23
        let size = HitFixture.iconPoints(23, iconScale: 1)
        let o = transfer.offset(at: .zero, camera: probe.camera, size: size)
        let dx = Double(o.x) * size, dy = Double(o.y) * size
        let coast = probe.camera.screenDelta(-0.6, 3)
        precondition(abs(dx * coast.y - dy * coast.x) < 0.001 && dx * coast.x + dy * coast.y > 0)
        precondition(transfer.offset(at: transfer.land, camera: probe.camera, size: size) == .zero)
        probe.lastEvaluatedSprites = [(0, a, .zero, o), (1, ship, .zero, .zero)]
        probe.recordTroopProjection(viewport: probe.lastViewportSize, markers: true, badges: false)
        precondition(probe.renderedArmies(at: CGPoint(x: 214+dx, y: 463+dy)).first?.key == a.key)
        precondition(probe.renderedArmies(at: CGPoint(x: 214, y: 463)).first?.key == ship.key)
    }
    probe.camera = probe.camera.oriented(heading: 0, pitch: 0)
    probe.lastEvaluatedSprites.removeAll()
    for i in 0..<60 {
        var s = a
        s.key = "test-\(i)"
        s.army = i == 4 ? -1 : i
        s.nation = i % 7
        s.selected = i == 11
        s.fighting = i == 2
        s.embarked = i == 5
        probe.lastEvaluatedSprites.append((i, s, .zero, ArmyMapLOD.offset(i)))
    }
    var port = b
    port.army = -100_000
    probe.lastEvaluatedSprites.append((60, port, .zero, .zero))
    for zoom in [0.2, 0.5, 1, 4, 13, 23] {
        probe.camera.scale = zoom
        probe.recordTroopProjection(viewport: probe.lastViewportSize, markers: true, badges: false)
        let hits = probe.renderedArmies(at: CGPoint(x: 214, y: 463))
        precondition(hits.count == 60 && hits.first?.key == "test-0" && Set(hits.map(\.key)).count == 60)
    }
    probe.showArmies = false
    precondition(probe.renderedArmies(at: CGPoint(x: 215, y: 463)).isEmpty)
    // Verify monotonic army visibility across 5 zoom tiers with zero low-zoom dead zone.
    let zooms = [0.55, 1.2, 2.5, 4.5, 10.0]
    let pts = zooms.map { HitFixture.iconPoints($0, iconScale: 1) }
    for i in 1..<pts.count { precondition(pts[i] > pts[i - 1] + 2.0, "Non-monotonic iconPoints \(pts)") }
    precondition(pts[0] >= 12.0 && pts[1] >= 16.5 && pts[2] >= 20.0 && pts[3] >= 24.5 && pts[4] <= 30.6)
    precondition(HitFixture.iconPoints(23, iconScale: 1) <= 30.6 && HitFixture.iconPoints(.nan, iconScale: 1) >= 12.0)
    print("PASS current interpolated tap positions, 60 mixed units, six zooms, ports, hidden and 5-tier visibility curve")
}

func testPath() {
    // 每段固定长度 5，交替向右、向下。用已知端点与切线检查整条路线，无需旧版实现。
    var point = SIMD2<Float>.zero
    var points = [SIMD2<Float>]()
    var deltas = [SIMD2<Float>]()
    for i in 0..<4096 {
        let delta = i.isMultiple(of: 2) ? SIMD2<Float>(5, 0) : SIMD2<Float>(0, 5)
        point += delta
        points.append(point)
        deltas.append(delta)
    }
    guard var path = PathMotionState(hash: 1, start: .zero, waypoints: points, speedPerSimDay: 7,
                                     anchor: .zero, now: 0) else { fatalError("path") }
    var checks = 0
    for i in points.indices {
        for offset in 1...5 {
            let result = path.sample(atDist: Float(i * 5 + offset))
            precondition(result.pos == points[i] - deltas[i] / 5 * Float(5 - offset))
            precondition(result.tangent == deltas[i] / 5)
            precondition(result.reachedEnd == (i == 4095 && offset == 5))
            checks += 1
        }
    }
    precondition(path.sample(atDist: -10).pos == .zero)
    precondition(path.sample(atDist: 21_000).pos == points.last)
    path.advance(to: 0.08, simDaysPerSec: 8)
    let first = path.localDist
    path.advance(to: 0.4, simDaysPerSec: 8)
    precondition(first > 0 && first == path.localDist)
    print("PASS 4096-turn path, exact vertices, tangent, endpoint and lag guard", checks)
}

func testWheel() {
    for center in [CGPoint(x: 6, y: 5), CGPoint(x: 200, y: 401), CGPoint(x: 420, y: 909)] {
        func index(_ angle: Double, _ length: Double, _ last: Int? = nil) -> Int? {
            let a = angle * .pi / 180
            let p = CGPoint(x: center.x + sin(a) * length, y: center.y - cos(a) * length)
            return WheelSelection.index(point: p, origin: center, count: 6, previous: last)
        }
        for i in 0..<6 {
            let a = Double(i * 60)
            precondition(index(a, 0) == nil && index(a, 17.9, i) == nil)
            precondition(index(a, 80) == i && index(a + 34, 55, i) == i)
            precondition(index(a + 35, 55, i) == (i + 1) % 6)
            precondition(index(a - 35, 55, i) == (i + 5) % 6)
        }
    }
    print("PASS six wheel directions, dead zone, hysteresis and both corners")
}

func testEventReader() {
    var reader = EventReadingState()
    precondition(reader.beginSubmission() == nil)
    reader.replace(with: "report")
    reader.beginReading()
    precondition(reader.isReading && reader.beginSubmission() == nil)
    reader.replace(with: "choice")
    let first = reader.beginSubmission()!
    precondition(!reader.isReading && reader.accepts(first) && reader.beginSubmission() == nil)
    reader.allowRetry()
    let retry = reader.beginSubmission()!
    precondition(!reader.accepts(first) && reader.accepts(retry))
    reader.replace(with: nil)
    reader.replace(with: "choice")
    precondition(!reader.accepts(retry))
    let row = ChronicleEntry(day: 43, text: "纪事", kind: "war", reason: "", nations: [1])
    let many = ChronicleEntry.identified(Array(repeating: row, count: 420))
    let previous = ChronicleEntry.identified(Array(repeating: row, count: 419))
    precondition(Set(many.map(\.id)).count == 420)
    precondition(many.dropFirst().map(\.id) == previous.map(\.id))
    print("PASS event reading, duplicate submission, retry, stale response and 420 chronicle identities")
}

func testScale() {
    for width in [60.0, 150, 307, 480] {
        for i in 0...1000 {
            let x = 7.5 + Double(i) / 1000 * (width - 15)
            let v = PaperScale.value(x:x,width:width,thumb:15,range:-2...3,step:nil)!
            precondition(abs(v - (-2 + Double(i)*0.005)) < 0.000001)
        }
        precondition(PaperScale.value(x:width, width:width, thumb:15, range:1...30, step:4) == 30)
        precondition(PaperScale.value(x:-4, width:width, thumb:15, range:1...30, step:1) == 1)
    }
    precondition(PaperScale.value(x:.nan, width:0, thumb:15, range:0...1, step:nil) == nil)
    print("PASS scale roundtrip 4004, uneven steps and endpoints")
}
func testRoleBatches() {
    let store = SpriteBatchStore<Int>()
    let roles = ["Horse", "0plate", "banner", "0fleetwake", "0stern", "Archer", "Port"]
    for frame in 0..<45 {
        store.begin()
        var reference = [String: [Int]]()
        for i in 0..<(frame * 73) {
            let key = roles[(i + frame) % max(1, frame % (roles.count + 1))]
            reference[key, default: []].append(i)
            store.append(i, role: key)
        }
        for b in store.ordered { precondition(Array(b.data) == (reference[b.role] ?? [])) }
    }
    precondition(store.ordered.map(\.role) == ["0fleetwake","0stern","banner","0plate","Archer","Horse","Port"])
    store.reset()
    precondition(store.ordered.isEmpty)
    print("PASS sprite batches 45 frames, layer order and reset")
}
func testRanks() {
    let rows = (0..<99).map { index in
        StatisticsRow(name: index == 3 || index == 76 ? "长安" : "第\(index)国", nation: index,
                      value: Double(100 - index), text: index == 2 ? "营商 · 42 IC" : "国力", color: nil)
    }
    precondition(StatisticsRow.matches(rows, query: "  ") == nil)
    precondition(StatisticsRow.matches(rows, query: " 长安 ") == [3,76])
    precondition(StatisticsRow.matches(rows, query: "ic") == [2])
    precondition(StatisticsRow.matches(rows, query: "未命中") == [])
    precondition(StatisticsRow.matches([], query: "长安") == [])
    print("PASS rank filter keeps full table positions, supports duplicate names and metrics")
}
func testUpdates() {
    let file = "lieguoji-39.7.3-build372-unsigned.ipa"
    let link = "https://github.com/Ethanhui6/lieguoji-web/releases/download/v39.7.3/" + file
    let digest = "sha256:" + String(repeating: "a", count: 64)
    func read(_ build: Int = 362, name: String = file, url: String = link, sha: String = digest,
              draft: Bool = false, preview: Bool = false) -> AppUpdateInfo? {
        let item = PublishedClient.Asset(name: name, size: 5_000_000, digest: sha, browser_download_url: url)
        return PublishedClient(tag_name: "v39.7.3", draft: draft, prerelease: preview, published_at: "2026-04-01",
                               body: "- 第一条\n\n- 第二条\n\n校验值", assets: [item]).validated(current: "39.6.3", build: build)
    }
    precondition(read()?.hasAppUpdate == true && read()?.releaseNotes == ["第一条", "第二条"])
    precondition(read(372)?.hasAppUpdate == false && read(373)?.hasAppUpdate == false)
    precondition(read(name: "other.ipa") == nil && read(url: link + "/other") == nil && read(sha: "bad") == nil)
    precondition(read(draft: true) == nil && read(preview: true) == nil)
    let now = Date()
    precondition(!PublishedClient.due(last: now, now: now.addingTimeInterval(59), interval: 60))
    precondition(PublishedClient.due(last: now, now: now.addingTimeInterval(60), interval: 60))
    precondition(PublishedClient.due(last: now, now: now.addingTimeInterval(300), interval: 300))
    let next = read()!
    precondition(PublishedClient.shouldPrompt(next, dismissed: 362, shown: nil, manual: false))
    precondition(!PublishedClient.shouldPrompt(next, dismissed: 362, shown: 372, manual: false))
    precondition(!PublishedClient.shouldPrompt(next, dismissed: 372, shown: nil, manual: false))
    precondition(PublishedClient.shouldPrompt(next, dismissed: 372, shown: 372, manual: true))
    precondition(!PublishedClient.shouldPrompt(read(372)!, dismissed: 0, shown: nil, manual: true))
    let local = (63...73).map { (version: "39.\($0 / 10).\($0 % 10)", lines: ["本地"]) }
    let remote = [CloudChangelogEntry(version: "v39.7.3", build: 372, date: nil, lines: ["云端"]),
                  CloudChangelogEntry(version: "39.7.4", build: 373, date: nil, lines: ["新版本"])]
    let all = ReleaseLedger.merge(local: local, cloud: remote)
    precondition(all.count == 12 && all.first?.version == "39.7.4" && all[1].lines == ["本地"])
    precondition(ReleaseLedger.visibleCount(all, installed: "39.7.3") == 11 && all[10].version == "39.6.4")
    print("PASS published-only update, exact asset, digest, refresh windows, ten entries and cloud merge")
}
func testMarchClock() {
    let frame = 1.0 / 60
    let faster = PathMotionState.presentationRate(previous: 2, requested: 180, dt: frame).end
    let slower = PathMotionState.presentationRate(previous: 180, requested: 1, dt: frame).end
    precondition(faster > 2 && faster < 2.2 && slower >= 1 && slower <= 1.2)
    precondition(PathMotionState.presentationRate(previous: 180, requested: 0, dt: frame).end == 0)
    var p = PathMotionState(hash: 1, start: .zero, waypoints: [SIMD2(200, 0)],
                            speedPerSimDay: 1, anchor: .zero, now: 0)!
    var stale = p, duplicates = p, unfiltered = p
    for i in 1...240 {
        let t = Double(i) / 60
        let same = SIMD2<Float>.zero
        if duplicates.anchorChanged(same, at: t) {
            duplicates.confirmAnchor(same, distance: 0, at: t)
        }
        unfiltered.lastServerTime = t
        duplicates.advance(to: t, simDaysPerSec: 2)
        stale.advance(to: t, simDaysPerSec: 2)
        unfiltered.advance(to: t, simDaysPerSec: 2)
        precondition(duplicates.localDist == stale.localDist)
    }
    let held = duplicates.localDist
    precondition(held < 0.7 && unfiltered.localDist > 7.9 && duplicates.displayedSpeed == 0)
    duplicates.confirmAnchor(SIMD2(0,1), distance: 0, at: 4.01)
    precondition(duplicates.lastServerTime == 0)
    precondition(duplicates.anchorChanged(SIMD2(0.002,1), at: 4.02))
    duplicates.confirmAnchor(SIMD2(1,0), distance: 1, at: 4.02)
    duplicates.advance(to: 4.04, simDaysPerSec: 2)
    precondition(duplicates.localDist > held && duplicates.lastServerTime == 4.02)
    precondition(!duplicates.anchorChanged(.zero, at: 3.99))
    print("PASS 240 duplicate anchors at 2x, prior drift", unfiltered.localDist, "bounded drift", held, "resume", duplicates.localDist)
    var stalled = p
    stalled.advance(to: 0.11, simDaysPerSec: 180)
    precondition(stalled.localDist > 0 && stalled.localDist <= 6.001)
    for i in 1...100 { p.acknowledge(Float(i)) }
    precondition(p.localDist == 0)
    p.advance(to: frame, simDaysPerSec: 1)
    let first = p.localDist
    precondition(first > 0 && first < 4 && p.displayedSpeed > 0)
    p.advance(to: frame, simDaysPerSec: 180)
    p.advance(to: 2, simDaysPerSec: 0)
    precondition(p.localDist == first && p.displayedSpeed == 0)
    p.resetClock(12)
    p.advance(to: 12 + frame, simDaysPerSec: 1)
    precondition(p.localDist > first && p.localDist - first < 4)
    let bank = [SIMD2<Float>(0,4), SIMD2(4,4), SIMD2(4,0)]
    var old = PathMotionState(hash: 2, start: .zero, waypoints: bank, speedPerSimDay: 3, anchor: .zero, now: 0)!
    old.localDist = 11
    let seen = old.sample(atDist: old.localDist).pos
    let retreat = PathMotionState.joined(hash: 3, visible: seen, anchor: .zero, waypoints: [SIMD2(-3,0)],
                                         speed: 3, now: 1, overland: true, previous: old)!
    precondition(retreat.confirmedDist == 11 && retreat.sample(atDist: 5).pos == SIMD2(2,4))
    var stop = PathMotionState.Arrival(path: old, visible: seen, target: .zero, scale: 23, now: 0, manualStep: false)!
    precondition(stop.position == seen && stop.arc == 11)
    for i in 1...60 {
        stop.advance(to: Double(i) * frame, playing: true)
        let pt = stop.position
        precondition(pt.x == 4 || pt.y == 4 || pt.x == 0)
    }
    precondition(stop.position == .zero && stop.done)
    precondition(PathMotionState.Arrival(path: old, visible: seen, target: seen, scale: 23, now: 0, manualStep: false) == nil)
    print("PASS march clock, pause, slow-down, stalled frame, retreat and contact around bends; first step", first)
}
testMarchClock()
func testMarchCadence() {
    typealias P = SIMD2<Float>
    let knots = [P(1.25,0), P(1.25,2.75), P(8,2.75), P(8,20)]
    let route = PathMotionState(hash: 715, start: .zero, waypoints: knots,
                                speedPerSimDay: 11, anchor: .zero, now: 0)!
    let site = SettlementLayout.Instance(city: 5, province: 4, anchor: .zero, center: P(0.3,0.1),
                                         factor: 0.8, shape: 3, detailed: true)
    let street = SettlementMarch.Street(gate: .north, palace: true)
    let arrival = PathMotionState.Arrival(path: route, visible: .zero, target: knots.last!,
                                          scale: 23, now: 0, manualStep: false)!
    func onRoad(_ p: P) -> Bool {
        p.y == 0 || p.x == 1.25 || p.y == 2.75 || p.x == 8
    }
    var leaving = SettlementMarch(site: site, nation: 1, gate: .north, arrived: false, now: 0)
    for i in 1...15 {
        leaving.enter(site: site,raw: .zero,arrived: true,closingTail: false,
                      now: Double(i)/60,playing: true,reduced: false)
    }
    let inside = leaving.progress
    precondition(inside > 0.2 && inside < 0.5)
    precondition(leaving.leave(site: site, raw: .zero, waypoints: [P(1,0)]))
    precondition(leaving.progress == inside && leaving.gate == .north)
    for i in 1...40 {
        let before = leaving.progress
        let d = 0.1 * Float(i)
        precondition(leaving.leave(site: site, raw: P(0,-d*site.factor), waypoints: [P(1,0)]))
        precondition(leaving.progress < before && leaving.progress >= 0)
        let offset = leaving.position - (site.center + street.local(leaving.progress)*site.factor)
        precondition(hypot(offset.x,offset.y) < 0.0001)
    }
    for fps in [15,24,30,60,120] {
        let weight = Float(1 - exp(-12 / Double(fps)))
        var spread: P? = nil
        for i in 1...fps {
            spread = MarchFrame.separate(previous: spread,destination: P(1,-1),weight: weight,immediate: false)
            precondition(abs(spread!.x - Float(1-exp(-12*Double(i)/Double(fps)))) < 0.00001)
        }
        precondition(MarchFrame.separate(previous: spread,destination: .zero,weight: weight,immediate: true) == .zero)
    }
    print("PASS interrupted gate approach and newly separated stack, five cadences")
    var reference: (rate: Double, travel: Double, coast: Float)?
    for fps in [120, 60, 30, 24, 15] {
        let dt = 1.0 / Double(fps)
        var path = route, phased = route, silent = route, tail = arrival
        phased.phaseAdjustment = 0.4
        var gait = MarchGait()
        gait.advance(position: .zero, speed: 1.5, dt: dt, damping: 1, walking: true, playing: true, slope: 0)
        var walk = SettlementMarch(site: site, nation: 2, gate: .north, arrived: false, now: 0)
        var rate = 2.0, travel = 0.0, stopped: Float?
        for i in 1...fps {
            let now = Double(i) * dt
            // The same stream of confirmed movement, regardless of screen refresh.
            path.lastServerTime = now
            phased.lastServerTime = now
            path.advance(to: now, simDaysPerSec: 1)
            phased.advance(to: now, simDaysPerSec: 1)
            precondition(abs(path.localDist - Float(11 * now)) < 0.0001)
            precondition(abs(path.displayedSpeed - 11) < 0.001 && onRoad(path.sample(atDist: path.localDist).pos))
            let expected = 11 * (now + 0.4 * (1 - exp(-3.8 * now)) / 3.8)
            precondition(abs(phased.localDist - Float(expected)) < 0.0002)
            silent.advance(to: now, simDaysPerSec: 1)
            if let held = stopped { precondition(held == silent.localDist) }
            if now >= 0.35 { stopped = silent.localDist }
            let timing = PathMotionState.presentationRate(previous: rate, requested: 180, dt: dt)
            rate = timing.end
            travel += timing.mean * dt
            let interval = tail.advance(to: now, playing: true)
            precondition(abs(interval - dt) < 1e-8 && abs(tail.elapsed - min(now, tail.duration)) < 1e-8)
            precondition(onRoad(tail.position))
            gait.advance(position: P(Float(1.5 * now),0), speed: 1.5, dt: dt, damping: 1,
                         walking: true, playing: true, slope: 0)
            walk.enter(site: site, raw: .zero, arrived: true, closingTail: false,
                       now: now, playing: true, reduced: false)
            let along = min(1, Float(now) * 13 / street.length)
            let delta = walk.position - (site.center + street.local(along) * site.factor)
            precondition(abs(walk.progress - along) < 0.00001 && hypot(delta.x,delta.y) < 0.0001)
        }
        precondition(tail.done && tail.position == knots.last! && walk.progress == 1)
        precondition(abs(gait.phase - 12 * 1.5 / 3.3) < 0.001)
        if let old = reference {
            precondition(abs(old.rate - rate) < 1e-8 && abs(old.travel - travel) < 1e-8)
            precondition(abs(old.coast - silent.localDist) < 0.025)
        } else { reference = (rate, travel, silent.localDist) }
    }
    var held = SettlementMarch(site: site, nation: 2, gate: .north, arrived: false, now: 0)
    held.enter(site: site, raw: .zero, arrived: true, closingTail: true, now: 0.06, playing: true, reduced: false)
    held.enter(site: site, raw: .zero, arrived: true, closingTail: false, now: 30, playing: false, reduced: false)
    precondition(held.progress == 0)
    held.enter(site: site, raw: .zero, arrived: true, closingTail: false, now: 30.11, playing: true, reduced: false)
    precondition(abs(held.progress - 13 / (30 * street.length)) < 0.00001)
    var paused = arrival
    precondition(paused.advance(to: 20, playing: false) == 0 && paused.position == .zero)
    precondition(paused.advance(to: 20.11, playing: true) == MarchFrame.step && paused.elapsed == MarchFrame.step)
    precondition(paused.advance(to: .nan, playing: true) == 0 && paused.advance(to: 19, playing: true) == 0)
    precondition(MarchFrame.elapsed(.infinity) == 0 && MarchFrame.elapsed(-1) == 0)
    print("PASS 15/24/30/60/120 Hz route, turns, phase, speed changes, silence, arrival, gate, gait and pause")
}
testMarchCadence()
func testRouteHandoff() {
    let start = SIMD2<Float>(1, 0), anchor = SIMD2<Float>(301, 0)
    let end = SIMD2<Float>(301, 180)
    var p = PathMotionState.joined(hash: 2, visible: start, anchor: anchor, waypoints: [end], speed: 1, now: 0)!
    precondition(p.sample(atDist: 0).pos == start && p.confirmedDist == 300)
    var tail = PathMotionState.Arrival(path: p, visible: start, target: end, scale: 8, now: 0, manualStep: false)!
    precondition(tail.position == start)
    var visited = Set<Int>()
    for i in 1...120 {
        let before = tail.position
        tail.advance(to: Double(i)/120, playing: true)
        let after = tail.position
        precondition(after.x >= before.x && after.y >= before.y)
        precondition(after.y < 0.0001 || abs(after.x - 301) < 0.0001)
        precondition(hypot(after.x-before.x, after.y-before.y) < 7)
        visited.insert(after.y == 0 ? 1 : 2)
    }
    precondition(tail.done && tail.position == end && visited.count == 2)
    let knots: [SIMD2<Float>] = [SIMD2(8,0),SIMD2(8,5),SIMD2(13,5),SIMD2(13,10),SIMD2(18,10)]
    let path = PathMotionState(hash: 12, start: .zero, waypoints: knots, speedPerSimDay: 3, anchor: .zero, now: 1)!
    var contact = PathMotionState.Arrival(path: path, visible: .zero, target: SIMD2(18,11), scale: 23, now: 1, manualStep: false)!
    contact.advance(to: 1.12, playing: true)
    let stop = contact.position
    contact.advance(to: 20, playing: false)
    precondition(contact.position == stop && contact.arc == 28 && contact.length == 29)
    for j in 1...110 {
        contact.advance(to: 20 + Double(j)/120, playing: true)
        let pt = contact.position
        precondition(pt.y == 0 || pt.x == 8 || pt.y == 5 || pt.x == 13 || pt.y == 10 || pt.x == 18)
    }
    precondition(contact.position == SIMD2(18,11))
    let step = ShoreTransfer(ship: SIMD2(851.27277,338.42667), land: SIMD2(850.6637,341.44556), province: 6, landing: true)
    let landed = SIMD2<Float>(852.7485,342.81134)
    let bridge = PathMotionState.landing(step, target: landed, now: 0)!
    var down = PathMotionState.Arrival(path: bridge, visible: step.ship, target: landed, scale: 23, now: 0, manualStep: true)!
    var clearedShore = false
    for i in 1...90 {
        down.advance(to: Double(i)/120, playing: false)
        let p = down.position
        if p.y >= 340.49334 { clearedShore = true }
        else { precondition(p.x <= step.ship.x) }
    }
    precondition(clearedShore && down.position == landed && down.arc > 5.5)
    var single = PathMotionState.Arrival(path: nil, visible: stop, target: end, scale: 8, now: 1, manualStep: true)!
    single.advance(to: 1.01, playing: false)
    precondition(single.position != stop && single.position != end)
    print("PASS projected contact, complete bends, pause, manual step, no cross-corner shortcuts")
    p.advance(to: 0.01, simDaysPerSec: 0)
    precondition(p.localDist == 0)
    for i in 2...31 {
        let before = p.localDist
        p.advance(to: Double(i) / 100, simDaysPerSec: 2, scale: 0.20)
        precondition(p.localDist >= before && p.localDist - before < 40)
    }
    precondition(p.localDist > 290 && p.localDist <= p.confirmedDist)
    p.acknowledge(120)
    p.acknowledge(.nan)
    precondition(p.confirmedDist == 300)
    let old = p.sample(atDist: p.localDist).pos
    let changed = PathMotionState.joined(hash: 3, visible: old, anchor: end, waypoints: [start], speed: 2, now: 2)!
    precondition(changed.sample(atDist: 0).pos == old)
    let bank: [SIMD2<Float>] = [SIMD2(0, 4), SIMD2(4, 4), SIMD2(4, 0)]
    let detour = PathMotionState(hash: 4, start: .zero, waypoints: bank, speedPerSimDay: 2, anchor: .zero, now: 0)!
    let delayed = PathMotionState.joined(hash: 5, visible: .zero, anchor: bank[2], waypoints: [SIMD2(7, 0)],
                                         speed: 2, now: 1, overland: true, previous: detour)!
    precondition(delayed.confirmedDist == 12 && delayed.sample(atDist: 6).pos == SIMD2(2, 4))
    let forward = PathMotionState.joined(hash: 6, visible: SIMD2(1, 4), anchor: bank[0], waypoints: Array(bank.dropFirst()),
                                         speed: 2, now: 2, overland: true, previous: detour)!
    precondition(forward.sample(atDist: forward.localDist).pos == SIMD2(1, 4))
    // A delayed gate can be behind two bends, even if the flag and
    // gate are just four units apart as the crow flies.
    let bent = PathMotionState.joined(hash: 7, visible: SIMD2(4, 1), anchor: bank[0], waypoints: Array(bank.dropFirst()),
                                      speed: 2, now: 3, overland: true, previous: detour)!
    precondition(bent.localDist == 7 && bent.sample(atDist: bent.localDist + 0.5).pos == SIMD2(4, 0.5))
    let drift = PathMotionState.joined(hash: 8, visible: SIMD2(2, 4), anchor: bank[0], waypoints: [SIMD2(4, 4.012), bank[2]],
                                       speed: 2, now: 4, overland: true, previous: detour)!
    precondition(drift.sample(atDist: drift.localDist + 0.1).pos.x > 2)
    let reverse = PathMotionState.joined(hash: 9, visible: SIMD2(2, 4), anchor: bank[0], waypoints: [SIMD2(-4, 4)],
                                         speed: 2, now: 5, overland: true, previous: detour)!
    precondition(reverse.sample(atDist: reverse.localDist + 0.1).pos.x < 2)
    let loop = PathMotionState.joined(hash: 10, visible: SIMD2(2, 4), anchor: bank[0],
                                      waypoints: [.zero, SIMD2(2, 0), SIMD2(2, 4), SIMD2(6, 4)],
                                      speed: 2, now: 6, overland: true, previous: detour)!
    precondition(loop.localDist == 0 && loop.points[1] == bank[0])
    for hz in [15,24,30,60,120] {
        let steps = (1...14).map { i in SIMD2<Float>(Float((i+1)/2), Float(i/2)) }
        var late = PathMotionState(hash: 11, start: .zero, waypoints: steps,
                                   speedPerSimDay: 1, anchor: .zero, now: 0)!
        late.acknowledge(late.totalDist)
        for i in 1...(hz*2) {
            let prior = late.localDist
            late.advance(to: Double(i)/Double(hz), simDaysPerSec: 1, scale: 16)
            let progress = late.localDist - prior
            precondition(progress >= 0 && progress * 16 <= 510 / Float(hz) + 0.001)
            let bends = late.cumDist.filter { $0 > prior + 0.10 && $0 <= late.localDist }
            precondition(bends.count <= 1)
        }
        precondition(late.totalDist - late.localDist < 0.001)
    }
    var returning = PathMotionState(hash: 12, start: .zero,
        waypoints: [SIMD2(10,0),SIMD2(0,0),SIMD2(0,5)], speedPerSimDay: 1, anchor: .zero, now: 0)!
    let ford = SIMD2<Float>(4,0)
    precondition(returning.project(point: ford, near: 2).dist == 4)
    precondition(returning.project(point: ford, near: 10).dist == 16)
    precondition(returning.project(point: ford, near: 14).dist == 16)
    returning.localDist = 14
    returning.acknowledge(14)
    let rejoin = PathMotionState.Arrival(path: returning, visible: SIMD2(6,0), target: ford, scale: 19, now: 0, manualStep: false)!
    precondition(rejoin.arc == 2 && rejoin.direction == 1)
    let retreating = PathMotionState.Arrival(path: returning, visible: SIMD2(6,0), target: SIMD2(7,0), scale: 19, now: 0, manualStep: false)!
    precondition(retreating.arc == 1 && retreating.direction == -1)
    let parallel = PathMotionState(hash: 13, start: .zero, waypoints: [SIMD2(10,0),SIMD2(10,0.1),SIMD2(0,0.1)],
                                   speedPerSimDay: 1, anchor: .zero, now: 0)!
    precondition(parallel.project(point: ford, near: 14).dist == 4)
    print("PASS out-and-back ford, genuine retreat and distinct parallel banks")
    print("PASS zoomed 14-leg correction at 15/24/30/60/120 Hz, bounded extra strides")
    print("PASS delayed 300-unit route, turns, pause, stale progress, arrival and reroute")
}
testRouteHandoff()
func testMarchRecovery() {
    typealias P = SIMD2<Float>
    let gate = P(14, 0), fix = P(6, 0.06), seen = P(10, 0)
    var old = PathMotionState(hash: 1, start: P(0,-5), waypoints: [.zero, gate, P(18,1)],
                              speedPerSimDay: 6, anchor: P(6,0), now: 0)!
    old.localDist = 15
    old.acknowledge(11)
    let turn = PathMotionState.joined(hash: 2, visible: seen, anchor: fix, waypoints: [P(6,5)],
                                      speed: 6, now: 1, overland: true, previous: old)!
    precondition(turn.points[1] == fix && turn.sample(atDist: 0.1).pos.x < seen.x)
    for hz in [15, 24, 30, 60, 120] {
        var held = old
        var repeatPath = PathMotionState(hash: 1, start: .zero, waypoints: [P(100,0)],
                                         speedPerSimDay: 1, anchor: .zero, now: 0)!
        var silent = repeatPath
        for i in 1...hz*4 {
            let t = Double(i) / Double(hz)
            let hash = UInt32(i + 1)
            let end = Float(i % 2)
            held = PathMotionState.joined(hash: hash, visible: seen, anchor: fix, waypoints: [gate, P(18,end)],
                                          speed: 6, now: t + 1, overland: true, previous: held)!
            held.advance(to: t + 1 + 0.5 / Double(hz), simDaysPerSec: 2, scale: 34)
            precondition(held.sample(atDist: held.localDist).pos == seen && !held.needsConfirmedStep)
            repeatPath.advance(to: t, simDaysPerSec: 2, scale: 34)
            silent.advance(to: t, simDaysPerSec: 2, scale: 34)
            let point = repeatPath.sample(atDist: repeatPath.localDist).pos
            repeatPath = PathMotionState.joined(hash: hash, visible: point, anchor: .zero,
                waypoints: [P(100,0), P(100,end)], speed: 1, now: t, overland: true, previous: repeatPath)!
            precondition(repeatPath.lastServerTime == 0 && abs(repeatPath.localDist - silent.localDist) < 0.0001)
        }
        precondition(silent.displayedSpeed == 0 && silent.localDist < 0.36)
        var stop = PathMotionState.Arrival(path: repeatPath, visible: repeatPath.sample(atDist: repeatPath.localDist).pos,
                                           target: .zero, scale: 34, now: 4, manualStep: false)!
        for i in 1...hz { stop.advance(to: 4 + Double(i) / Double(hz), playing: true) }
        precondition(stop.done && stop.position == .zero)

        var late = PathMotionState(hash: 3, start: .zero, waypoints: [P(100,0)],
                                   speedPerSimDay: 1, anchor: .zero, now: 0)!
        late.confirmAnchor(P(40,0), distance: 40, at: 0)
        var demand = MarchDemandFixture()
        var peak: Float = 0
        for i in 1...hz*4 {
            let t = Double(i) / Double(hz)
            demand.pinnedFrameTime = t
            demand.pathMotions["a"] = late
            guard demand.hasActivePathMotions else { break }
            let prior = late.localDist
            late.advance(to: t, simDaysPerSec: demand.simDaysPerSecond, scale: 34)
            demand.finishingConfirmedMarch = late.needsConfirmedStep
            precondition(late.localDist >= prior && late.localDist <= 40)
            peak = max(peak, 34 * (late.localDist - prior))
            if i == hz {
                precondition(demand.finishingConfirmedMarch)
                demand.simDaysPerSecond = 0
                precondition(!demand.hasActivePathMotions)
                late.resetClock(t)
                demand.simDaysPerSecond = 0.002
                precondition(demand.hasActivePathMotions)
            }
        }
        precondition(peak <= 1360 / Float(hz) + 0.001)
        precondition(late.localDist == 40 && !demand.hasActivePathMotions)
        demand.finishingConfirmedMarch = true
        demand.pathMotions.removeAll()
        precondition(!demand.hasActivePathMotions)
        print("PASS march recovery Hz", hz, "held", seen.x, "silent travel", silent.localDist, "peak pt", peak)
    }
}
testMarchRecovery()
func testLateMarchContact() {
    typealias P = SIMD2<Float>
    // Replay the same delayed order through both outcomes: continued
    // movement, or contact at frame seven of a 15 Hz display.
    for (hz, gap) in [(15,40), (24,40), (30,40), (60,40), (120,40), (15,200)] {
        let dt = 1 / Double(hz)
        let distance = Float(gap)
        let target = P(distance,0)
        var path = PathMotionState(hash: 1, start: .zero, waypoints: [P(5000,0)],
                                   speedPerSimDay: 1, anchor: .zero, now: 0)!
        path.confirmAnchor(target, distance: distance, at: 0)
        var stride: Float = 0, contact: Float = 0
        var travelTime = 0.0, stopTime = 0.0
        for i in 1...hz*5 {
            let now = Double(i) * dt
            let prior = path.localDist
            path.advance(to: now, simDaysPerSec: 2, scale: 34)
            precondition(path.localDist >= prior && path.localDist <= distance)
            stride = max(stride, 34 * (path.localDist - prior))
            if i == hz/2 {
                let visible = path.sample(atDist: path.localDist).pos
                var stop = PathMotionState.Arrival(path: path, visible: visible, target: target,
                                                   scale: 34, now: now, manualStep: false)!
                precondition(stop.position == visible)
                for j in 1...hz*3 {
                    let before = stop.position
                    stop.advance(to: now + Double(j) * dt, playing: true)
                    let after = stop.position
                    precondition(after.x >= before.x && after.x <= distance && after.y == 0)
                    contact = max(contact, 34 * (after.x - before.x))
                    if stop.done { stopTime = Double(j) * dt; break }
                }
                precondition(stop.done && stop.position == target && stopTime <= (gap == 200 ? 2.75 : 1.35) + dt)
                if hz == 15 && gap == 40 {
                    // A manual step and a real reversal retain the normal stop.
                    for (destination, manual) in [(target,true), (P.zero,false)] {
                        var other = PathMotionState.Arrival(path: path, visible: visible, target: destination,
                                                           scale: 34, now: now, manualStep: manual)!
                        precondition(other.duration <= 0.85)
                        for j in 1...hz { other.advance(to: now + Double(j) * dt, playing: !manual) }
                        precondition(other.done && other.position == destination)
                    }
                }
            }
            if !path.needsConfirmedStep { travelTime = now; break }
        }
        precondition(path.localDist == distance && travelTime > 0 && stopTime > 0)
        if hz == 15 && gap == 40 { precondition(stride <= 55 && contact <= 56 && travelTime <= 2.7) }
        if hz == 60 {
            precondition(abs(stride - 22.6667) < 0.005 && abs(contact - 21.4687) < 0.005)
            precondition(abs(stopTime - 0.85) < 0.00001)
        }
        if gap == 200 { precondition(travelTime <= 4.3 && stride <= 140 && contact <= 154) }
        print("PASS late march/contact Hz", hz, "gap", gap, "peaks pt", stride, contact, "seconds", travelTime, stopTime)
    }
    var bend = PathMotionState(hash: 2, start: .zero, waypoints: [P(20,0), P(20,20)],
                               speedPerSimDay: 1, anchor: .zero, now: 0)!
    bend.acknowledge(40)
    for i in 1...7 { bend.advance(to: Double(i)/15, simDaysPerSec: 2, scale: 34) }
    let at = bend.sample(atDist: bend.localDist).pos
    var tail = PathMotionState.Arrival(path: bend, visible: at, target: P(20,20), scale: 34,
                                       now: 7.0/15, manualStep: false)!
    tail.advance(to: 2, playing: false)
    precondition(tail.position == at)
    var passedTurn = false
    for i in 1...23 {
        let before = tail.position
        tail.advance(to: 2 + Double(i)/15, playing: true)
        let after = tail.position
        if after.y > 0 { passedTurn = true }
        precondition(after.x == 20 || after.y == 0)
        let along = (after.x - before.x) + (after.y - before.y)
        precondition(along >= 0 && along * 34 <= 56)
    }
    precondition(passedTurn && tail.done && tail.position == P(20,20))
}
testLateMarchContact()
func testMultiScreenMarch() {
    typealias P = SIMD2<Float>
    let slow = 1.0 / 15
    func replay(_ gap: Float, intervals: [Double], contact: Int) -> (peak: Float, stop: Float, time: Double, delay: Double) {
        let turn = gap * 0.25
        let target = P(turn * 2, turn * 2)
        var path = PathMotionState(hash: 1, start: .zero,
            waypoints: [P(turn,0), P(turn,turn), P(2*turn,turn), target],
            speedPerSimDay: 1, anchor: .zero, now: 0)!
        path.confirmAnchor(target, distance: gap, at: 0)
        var peak: Float = 0, stop: Float = 0
        var time = 0.0, delay = 0.0
        func dt(_ frame: Int) -> Double { intervals[min(frame - 1, intervals.count - 1)] }
        for i in 1...720 {
            let prior = path.localDist
            time += dt(i)
            path.advance(to: time, simDaysPerSec: 2, scale: 34)
            let stride = 34 * (path.localDist - prior)
            precondition(stride >= 0 && path.localDist <= gap)
            if gap == 200 && i == 1 { precondition(stride < 38) }
            peak = max(peak, stride)
            if i == contact {
                let visible = path.sample(atDist: path.localDist).pos
                var end = PathMotionState.Arrival(path: path, visible: visible, target: target,
                                                  scale: 34, now: time, manualStep: false)!
                precondition(end.position == visible && end.duration <= 2.75)
                for j in 1...480 {
                    let before = end.position
                    delay += dt(i+j)
                    end.advance(to: time + delay, playing: true)
                    let at = end.position
                    precondition(at.x >= before.x && at.y >= before.y && path.project(point: at).perpErr < 0.001)
                    let distance = (at.x - before.x) + (at.y - before.y)
                    stop = max(stop, distance * 34)
                    if j == 3 {
                        // An interruption must use the last visible point on the road.
                        let order = PathMotionState.joined(hash: 2, visible: at, anchor: target, waypoints: [.zero],
                                                          speed: 1, now: time + delay, overland: true)!
                        precondition(order.sample(atDist: order.localDist).pos == at)
                    }
                    if end.done { break }
                }
                precondition(end.done && end.position == target)
                for (destination, manual) in [(target,true), (P.zero,false)] {
                    let other = PathMotionState.Arrival(path: path, visible: visible, target: destination,
                                                       scale: 34, now: time, manualStep: manual)!
                    precondition(other.duration <= 0.85)
                }
            }
            if !path.needsConfirmedStep { break }
        }
        precondition(abs(path.localDist - gap) < 0.001 && time <= 4.3 && delay > 0)
        return (peak, stop, time, delay)
    }
    var last: (peak: Float, stop: Float, time: Double, delay: Double)?
    for g in 35...205 {
        let trial = replay(Float(g), intervals: [slow], contact: 7)
        if let last {
            precondition(abs(trial.peak - last.peak) < 2 && abs(trial.stop - last.stop) < 2)
            precondition(abs(trial.time - last.time) < 0.07 && abs(trial.delay - last.delay) < 0.07)
        }
        last = trial
    }
    for frame in [1, 2, 4, 7, 15, 25, 36, 42, 50] {
        let result = replay(200, intervals: [slow], contact: frame)
        precondition(result.peak <= 140 && result.stop <= 179)
        if frame == 7 { precondition(result.stop <= 153.2 && result.delay <= 2.801) }
        if frame == 25 { precondition(result.stop <= 137 && result.delay <= 1.94) }
        if frame == 36 { precondition(result.stop <= 135 && result.delay <= 1.201) }
        if frame == 42 { precondition(result.stop <= 134 && result.delay <= 0.87) }
    }
    for hz in [15, 24, 30, 60, 120] {
        for frame in [hz / 2, 5 * hz / 3, 12 * hz / 5, 14 * hz / 5] {
            let result = replay(200, intervals: [1 / Double(hz)], contact: frame)
            let limit = frame == hz / 2 ? 2.75 : (frame < 2 * hz ? 1.96 : frame == 12 * hz / 5 ? 1.22 : 0.86)
            precondition(result.delay <= limit + 1 / Double(hz))
            precondition(result.stop * Float(hz) <= (frame == hz / 2 ? 2299 : 2093))
            print("PASS approach Hz", hz, "frame", frame, "peak pt", result.stop, "seconds", result.delay)
        }
    }
    let normal = 1.0 / 60, fast = 1.0 / 120
    let periods = [slow, normal, fast, 1.0 / 24]
    let mix = Array(repeating: periods, count: 130).flatMap { $0 }
    for cadence in [mix, [0.14, 0.13, 0.15, normal], [0.14, 0.13, 0.15, fast],
                    [slow, slow, slow, normal], [slow, slow, slow, fast], [normal, normal, normal, slow]] {
        let result = replay(200, intervals: cadence, contact: 7)
        precondition(result.peak <= 140 && result.stop <= 169)
    }
    let far = replay(400, intervals: [slow], contact: 7)
    precondition(far.peak <= 280 && far.stop <= 308)
    print("PASS 171 march gaps, nine contact frames, mid-approach reroute, corners, cadence changes and stalls")
}
testMultiScreenMarch()
func testInterruptedMarch() {
    typealias Road = PathMotionState
    typealias P = SIMD2<Float>
    let end = P(200, 0)
    precondition(!Road.needsApproach(from: nil, to: end, scale: 34))
    precondition(!Road.needsApproach(from: .zero, to: P(10,0), scale: 34))
    precondition(Road.needsApproach(from: .zero, to: end, scale: 34))
    let origin = Road(hash: 1, start: .zero, waypoints: [P(500, 0)],
                      speedPerSimDay: 1, anchor: .zero, now: 0)!
    for hz in [15, 24, 30, 60, 120] {
        let dt = 1 / Double(hz)
        for gap: Float in [40, 200] {
            let target = P(gap, 0)
            var path = origin
            path.confirmAnchor(target, distance: gap, at: 0)
            var restarted = path
            var priorStride: Float = 0, peak: Float = 0, worstJoin: Float = 0
            var stopTime = 0.0, samples = 0
            // Include contact before the first drawable, every frame of the
            // approach, the braking phase and the last fraction of a point.
            for i in 0...hz*5 {
                let now = Double(i) * dt
                let visible = path.sample(atDist: path.localDist).pos
                let repeated = restarted.sample(atDist: restarted.localDist).pos
                precondition(abs(repeated.x - visible.x) < 0.002 && repeated.y == 0)
                if !path.needsConfirmedStep { break }
                guard var tail = Road.Arrival(path: path, visible: visible, target: target,
                                               scale: 34, now: now, manualStep: false) else {
                    precondition(gap - visible.x <= 0.001)
                    break
                }
                precondition(tail.position == visible)
                stopTime = max(stopTime, tail.duration)
                var last = priorStride
                for j in 1...3*hz {
                    let before = tail.position
                    tail.advance(to: now + Double(j) * dt, playing: true)
                    let point = tail.position
                    let stride = (point.x - before.x) * 34
                    precondition(stride >= 0 && point.y == 0 && point.x <= gap + 0.0001)
                    if j == 1 { worstJoin = max(worstJoin, abs(stride - last)) }
                    precondition(abs(stride - last) <= 740 / Float(hz))
                    peak = max(peak, stride)
                    last = stride
                    if tail.done { break }
                }
                precondition(tail.done && tail.position == target)
                samples += 1
                // A rolling window may arrive on every single frame. It
                // must not take ownership of the frame clock or reset pace.
                let next = Double(i + 1) * dt
                restarted = Road.joined(hash: UInt32(i+2), visible: repeated, anchor: target,
                    waypoints: [P(500, Float(i % 2))], speed: 1, now: next,
                    overland: true, previous: restarted)!
                precondition(restarted.lastServerTime == 0)
                restarted.advance(to: next, simDaysPerSec: 2, scale: 34)
                path.advance(to: next, simDaysPerSec: 2, scale: 34)
                priorStride = 34 * (path.localDist - visible.x)
            }
            precondition(samples >= hz && Double(samples) * dt <= (gap == 200 ? 4.3 : 2.7))
            precondition(worstJoin * Float(hz) < 365)
            precondition(peak * Float(hz) < (gap == 200 ? 2721 : 1380))
            precondition(stopTime <= (gap == 200 ? 2.75 : 1.35))
            print("PASS full contact sweep", hz, gap, samples, "peak", peak, "join", worstJoin, "stop", stopTime)
        }

        // A new target while the battle is forming must not replace the
        // remaining turns with a chord. Pausing must preserve this same arc.
        let turns = [P(50,0), P(50,50), P(100,50), P(100,100)]
        var road = Road(hash: 2, start: .zero, waypoints: turns,
                        speedPerSimDay: 1, anchor: .zero, now: 0)!
        road.acknowledge(200)
        var approach = Road.Arrival(path: road, visible: .zero, target: turns.last!,
                                    scale: 34, now: 0, manualStep: false)!
        var straight = Road.Arrival(path: nil, visible: .zero, target: end,
                                    scale: 34, now: 0, manualStep: false)!
        var t = 0.0
        for i in 1...hz*4 {
            let before = approach.position, from = straight.position
            if i == hz / 2 {
                t += 60
                approach.advance(to: t, playing: false)
                straight.advance(to: t, playing: false)
                precondition(approach.position == before && straight.position == from)
            }
            t += dt
            if i <= hz {
                let change = Float(i % 2)
                let resume = approach.remainingRoute!
                let next = Road.Arrival(path: nil, visible: before, target: P(100,99+change),
                                        scale: 34, now: t, manualStep: false, previous: approach)!
                precondition(next.position == before && resume.sample(atDist: resume.localDist).pos == before)
                approach = next
                straight = Road.Arrival(path: nil, visible: from, target: P(199+change,0),
                                        scale: 34, now: t, manualStep: false, previous: straight)!
            }
            approach.advance(to: t, playing: true)
            straight.advance(to: t, playing: true)
            let p = approach.position, q = straight.position
            precondition(road.project(point: p).perpErr < 0.001 && p.x >= before.x && p.y >= before.y)
            precondition(q.x >= from.x && q.y == 0)
            if i == hz { precondition(p.x + p.y > 30 && q.x > 30) }
        }
        precondition(approach.done && approach.position == approach.target)
        precondition(straight.done && straight.position == straight.target)
    }
    print("PASS same-frame route updates, moving contact, pause, unpathed correction and exact turns")
}
testInterruptedMarch()

func testArrivalAndOffscreenContact() {
    typealias Unit = BattleFronts.Unit
    let units = [Unit(id: "A", nation: 0, point: SIMD2(5, 5)),
                 Unit(id: "B", nation: 1, point: SIMD2(6, 5)),
                 Unit(id: "C", nation: 2, point: SIMD2(3, 5)),
                 Unit(id: "D", nation: 3, point: SIMD2(5, 7))]
    let single = BattleFronts(pairs: [[0, 1]], previous: [:]) { units[$0] }
    precondition(single.facing["A"]!.ready { $0 == "B" } == nil)
    precondition(single.facing["A"]!.ready { _ in false }?.direction == SIMD2(1, 0))
    for pairs in [[[0, 1], [0, 2]], [[3, 0], [2, 0], [0, 1]], [[0, 1], [0, 2], [0, 3]]] {
        let frame = BattleFronts(pairs: pairs, previous: single.facing) { units[$0] }
        let facing = frame.facing["A"]!
        let ready = facing.ready { $0 == "B" }
        precondition(ready?.opponent == "C" && ready?.direction == SIMD2(-1, 0))
        precondition(ready?.midpoint == SIMD2(4, 5))
        precondition(facing.ready { _ in true } == nil)
        precondition(facing.ready { _ in false }?.opponent == "B")
        var arrived = [String]()
        facing.forEachReady(excluding: { $0 == "B" }) { arrived.append($0.opponent) }
        precondition(arrived.sorted() == (pairs.count == 2 ? ["C"] : ["C", "D"]))
        let held = facing.ready(preferred: ready?.opponent) { _ in false }
        precondition(held?.opponent == "C" && held?.direction == SIMD2(-1, 0))
        precondition(facing.ready(preferred: "C") { $0 == "C" }?.opponent == "B")
        let overlap = BattleFronts(pairs: [[0,1],[0,2]], previous: frame.facing) {
            $0 == 2 ? Unit(id: "C", nation: 2, point: units[0].point) : units[$0]
        }
        precondition(overlap.facing["A"]!.ready(preferred: "C") { _ in false }?.direction == SIMD2(-1, 0))
    }
    precondition(single.facing["A"]!.ready(preferred: "C") { _ in false }?.opponent == "B")
    let west = SIMD2<Float>(-1,0)
    for fps in [20, 60, 120] {
        var dir = SIMD2<Float>(1,0)
        for _ in 0..<fps {
            let next = BattleFronts.combatTurn(from: dir, to: west, elapsed: 1 / Double(fps), immediate: false)
            precondition(next.x <= dir.x + 0.00001 && next.x * dir.x + next.y * dir.y > 0.84)
            dir = next
        }
        precondition(dir == west)
    }
    precondition(BattleFronts.combatTurn(from: -west, to: west, elapsed: 0, immediate: true) == west)

    // No new simulation frame between pans. Hidden starts neither consume
    // the visible budget nor replay when the camera reaches them.
    var ink = MarchInk()
    ink.beginContacts()
    for i in 1...30 {
        ink.track("left\(i)", against: "right\(i)", at: SIMD2(Float(10 * i), 5), onset: true)
    }
    ink.track("A", against: "C", at: SIMD2(4, 5), onset: true)
    ink.projectContacts(now: 0, scale: 14, paused: false) { $0.x < 8 }
    precondition(ink.blooms.count == 1 && ink.animating(at: 0))
    ink.projectContacts(now: 0.1, scale: 14, paused: false) { $0.x >= 10 }
    precondition(ink.blooms.count == 24 && !ink.animating(at: 0.1))
    ink.projectContacts(now: 0.2, scale: 14, paused: true) { $0.x < 8 }
    ink.compose(now: 0.2, scale: 14, atlas: false, dark: false)
    precondition(ink.blooms.count == 1 && !ink.animating(at: 0.2))
    precondition(!ink.vertices.isEmpty && ink.vertices[0] == 4 && ink.vertices[1] == 5)
    ink.beginContacts()
    ink.projectContacts(now: 0.2, scale: 14, paused: true) { _ in true }
    precondition(!ink.active)
    print("PASS arriving rival fallback, visible contact budget and quiet camera return")
}
testArrivalAndOffscreenContact()

func testContactImprint() {
    var ink = MarchInk()
    let first = SIMD2<Float>(5, 8), last = SIMD2<Float>(9, 8), nearby = SIMD2<Float>(9.5, 8)
    ink.beginContacts()
    ink.track("A", against: "B", at: first, onset: false)
    ink.track("B", against: "A", at: first, onset: true)
    ink.projectContacts(now: 1, scale: 14, paused: false) { _ in true }
    precondition(ink.blooms.count == 1 && ink.blooms[0].time == 1)
    ink.beginContacts()
    ink.track("B", against: "A", at: last, onset: false)
    ink.projectContacts(now: 1.1, scale: 14, paused: false) { _ in true }
    precondition(ink.blooms.contains { $0.point == first && $0.time == 1 && $0.pair == nil })
    precondition(ink.blooms.contains { $0.point == last && $0.pair != nil })
    ink.beginContacts()
    ink.track("A", against: "C", at: nearby, onset: false)
    ink.projectContacts(now: 1.2, scale: 14, paused: false) { _ in true }
    precondition(ink.blooms.contains { $0.point == last && $0.released == 1.2 })
    precondition(ink.blooms.contains { $0.point == nearby && $0.time == 1.2 && $0.released == nil })
    func strength(_ time: Double) -> Float {
        ink.compose(now: time, scale: 14, atlas: false, dark: false)
        precondition(ink.vertices[0] == last.x && ink.vertices[1] == last.y)
        return ink.vertices[5]
    }
    let end = strength(1.2)
    precondition(end > 0 && strength(1.25) == end && strength(1.42) < end)
    ink.compose(now: 1.6, scale: 14, atlas: false, dark: false)
    precondition(!ink.blooms.contains { $0.point == last })
    ink.beginContacts()
    ink.track("A", against: "D", at: first, onset: true)
    ink.projectContacts(now: 2.1, scale: 14, paused: true) { _ in true }
    ink.compose(now: 2.1, scale: 14, atlas: false, dark: false)
    precondition(ink.blooms.count == 1 && !ink.animating(at: 2.1))
    print("PASS simultaneous contact onset, fixed impact, nearby handoff, release hold and paused restore")
}
testContactImprint()

func testMarchInk() {
    var trail = MarchInk()
    let frame = CGRect(x: 20, y: 40, width: 12, height: 15)
    for i in 0..<24 {
        for j in 0...10 {
            trail.sample("far\(i)", point: SIMD2(Float(j * 2), Float(100 + i * 4)), now: Double(j) * 0.04,
                         scale: 2, moving: true, controlled: true, contact: false)
        }
    }
    trail.compose(now: 0.41, scale: 2, atlas: false, dark: false)
    let before = trail.vertices
    precondition(before.count == 24 * 10 * 12 * 6 && trail.animating(at: 0.41))
    trail.compose(now: 0.41, scale: 2, atlas: false, dark: false, visible: frame)
    precondition(trail.vertices.isEmpty && !trail.animating(at: 0.41) && trail.trails.count == 24)
    trail.compose(now: 0.41, scale: 2, atlas: false, dark: false)
    precondition(before == trail.vertices)
    trail.compose(now: 1.6, scale: 2, atlas: false, dark: false, visible: frame)
    precondition(!trail.active && trail.vertices.isEmpty)
    for x: Float in [10, 40, 44] {
        trail.sample("cross", point: SIMD2(x, 50), now: Double(x) / 400, scale: 2,
                     moving: true, controlled: true, contact: false)
    }
    trail.compose(now: 0.2, scale: 2, atlas: false, dark: false)
    let crossing = Array(trail.vertices.suffix(72))
    trail.compose(now: 0.2, scale: 2, atlas: false, dark: false, visible: frame)
    precondition(trail.vertices == crossing && crossing.count == 72 && trail.animating(at: 0.2))
    print("PASS 24 offscreen trails, 2880 -> 0 vertices, no idle repaint, reentry, crossing and expiry")
    var front = MarchInk()
    let middle = SIMD2<Float>(5, 8)
    front.engage("a", against: "b", at: middle, now: 0, scale: 14, onset: true)
    front.engage("b", against: "a", at: middle, now: 0, scale: 14, onset: true)
    front.engage("c", against: "a", at: SIMD2(5.5, 8), now: 0, scale: 14, onset: true)
    front.finishContacts(now: 0, paused: false)
    front.compose(now: 0, scale: 14, atlas: false, dark: false)
    let impact = front.vertices[5]
    precondition(front.blooms.count == 1 && front.animating(at: 0))
    front.compose(now: 2, scale: 14, atlas: false, dark: false)
    let held = front.vertices[5]
    precondition(held > 0 && held < impact && !front.animating(at: 2))
    front.finishContacts(now: 2, paused: false)
    front.compose(now: 2.2, scale: 14, atlas: false, dark: false)
    precondition(front.vertices[5] < held && front.vertices[0] == 5 && front.vertices[1] == 8)
    front.compose(now: 2.4, scale: 14, atlas: false, dark: false)
    precondition(!front.active && front.vertices.isEmpty)
    front.engage("a", against: "b", at: middle, now: 3, scale: 14, onset: false)
    front.finishContacts(now: 3, paused: true)
    front.compose(now: 3, scale: 14, atlas: false, dark: false)
    precondition(front.vertices[5] == held)
    front.finishContacts(now: 3, paused: true)
    precondition(!front.active)
    var ink = MarchInk()
    ink.sample("ai", point: .zero, now: 0, scale: 4, moving: true, controlled: false, contact: false)
    precondition(!ink.active)
    for i in 0...120 {
        let now = Double(i) / 120
        let point = SIMD2<Float>(Float(i) * 0.07, Float(i) * 0.04)
        ink.sample("manual", point: point, now: now, scale: 4, moving: true, controlled: true, contact: i == 120)
        precondition(ink.trails["manual"]!.marks.last!.point == point)
    }
    ink.sample("other", point: SIMD2(8,5), now: 1, scale: 4, moving: false, controlled: false, contact: true)
    precondition(ink.blooms.count == 1)
    ink.compose(now: 1, scale: 4, atlas: false, dark: true)
    precondition(!ink.vertices.isEmpty && ink.vertices.count % 18 == 0)
    ink.compose(now: 2.01, scale: 4, atlas: true, dark: false)
    precondition(!ink.active && ink.vertices.isEmpty)
    for i in 0...120 {
        for id in 0..<128 {
            ink.sample("u\(id)", point: SIMD2(Float(i), Float(id * 32)), now: 3 + Double(i)/120,
                       scale: 2, moving: true, controlled: true, contact: i == 0)
        }
    }
    precondition(ink.blooms.count == 24 && ink.trails.count == 24)
    precondition(ink.trails.values.allSatisfy { $0.marks.count <= 24 })
    ink.compose(now: 4, scale: 2, atlas: true, dark: false)
    precondition(ink.vertices.allSatisfy(\.isFinite) && ink.vertices.count <= 24 * (23 * 12 + 24 * 9) * 6)
    ink.sample("u0", point: SIMD2(5000,900), now: 4.001, scale: 2, moving: true, controlled: true, contact: false)
    precondition(ink.trails["u0"]!.marks.count == 1)
    ink.compose(now: 6, scale: 2, atlas: false, dark: false)
    precondition(!ink.active && ink.vertices.isEmpty)
    print("PASS 120 Hz linked trail, grouped contact, bounded marks, discontinuity and fade")
}
testMarchInk()

func testFlightContinuity() {
    let live = (0..<18).map { i in
        AirSortieRenderItem(nation: i, from: .zero, to: SIMD2(Float(i + 2), 4),
                            color: .zero, kind: 1, intensity: 1, phase: Float(i))
    }
    var clock = AirContinuity()
    clock.update(live + live)
    clock.tick(2, playing: true)
    clock.tick(2.05, playing: true)
    let t = clock.time
    for i in 1...100 { clock.tick(3 + Double(i), playing: false) }
    precondition(clock.time == t && clock.tracks.count == 18)
    clock.update(Array(live.reversed()))
    precondition(clock.tracks.count == 18 && clock.tracks.allSatisfy { $0.expires == nil })
    clock.update(Array(live.dropFirst()))
    precondition(clock.tracks.count == 18 && clock.tracks.last?.expires != nil)
    clock.update(live)
    precondition(clock.tracks.count == 18 && clock.tracks.last?.expires == nil)
    clock.update([])
    precondition(clock.active && clock.tracks.count == 18)
    precondition(clock.tracks.allSatisfy { $0.expires != nil })
    let more = live.map { i -> AirSortieRenderItem in
        var v = i; v.nation += 23; return v
    }
    clock.update(more)
    precondition(clock.tracks.count == 36 && clock.tracks.filter { $0.expires == nil }.count == 18)
    clock.update([])
    for i in 1...11 { clock.tick(103 + Double(i) * 0.1, playing: true); clock.update([]) }
    precondition(!clock.active && clock.tracks.isEmpty)
    print("PASS 18 air routes, reorder, duplicates, pause, disappearance, resumption and expiry")
}
testFlightContinuity()
func testWaterfrontLabels() {
    typealias L = MapLODLayout
    typealias P = SIMD2<Float>
    let origin = P(195, 420), half = P(2.96, 2.66), slope = P(0.025, -0.04)
    let rail = L.ScreenRect(minX: 312, maxX: 380, minY: 340, maxY: 510)
    var count = 0
    for zoom: Float in [13, 23, 34] {
        for angle in 0..<8 {
            let camera = MapCamera(centerX: 0, centerY: 0, scale: Double(zoom))
                .oriented(heading: Double(angle) * .pi / 4, pitch: MapCamera.tabletopPitch(at: Double(zoom)))
            let basis = SIMD4<Float>(camera.basis)
            for n in [P(1,0), P(0,1), P(-1,0), P(0,-1), P(0.8,0.6)] {
                let turn = abs(n.x) > abs(n.y) ? P(0, n.x > 0 ? -1 : 1) : P(n.y > 0 ? 1 : -1, 0)
                let bank = (offset: n * 4.9, outward: n, sea: true, factor: Float(1),
                            start: P(-turn.y, turn.x) * 2.9, bend: n * 3.72)
                let site = L.SettlementFootprint(center: origin, half: half, turn: turn, grade: slope,
                                                 height: 2.35, scale: zoom, basis: basis, landing: bank)!
                let mouth = site.waterfront!
                for i in 0..<8 {
                    let dx = i & 1 == 0 ? half.x : -half.x, dy = i & 2 == 0 ? half.y : -half.y
                    let d = P(turn.x * dx - turn.y * dy, turn.y * dx + turn.x * dy)
                    let z: Float = slope.x * d.x + slope.y * d.y + (i < 4 ? 0 : 2.35)
                    let screen = camera.screenDelta(Double(d.x), Double(d.y))
                    let x = origin.x + Float(screen.x), y = origin.y + Float(screen.y) - z * basis.w * zoom
                    precondition(x >= site.district.minX - 0.001 && x <= site.district.maxX + 0.001)
                    precondition(y >= site.district.minY - 0.001 && y <= site.district.maxY + 0.001)
                }
                let tip = camera.screenDelta(Double(n.x * 6), Double(n.y * 6))
                let x = origin.x + Float(tip.x), y = origin.y + Float(tip.y)
                precondition(x >= mouth.minX - 0.001 && x <= mouth.maxX + 0.001)
                precondition(y >= mouth.minY - 0.001 && y <= mouth.maxY + 0.001)
                for selected in [true, false] {
                    let city = L.CityCandidate(id: 4, screenX: origin.x, screenY: origin.y, textWidthPx: 28,
                        textHeightPx: 13, emblemRadiusPx: 4, tier: .county, priority: 3,
                        forceShow: selected, settlement: site)
                    func place(_ preferred: Int) -> [L.PlacedLabel] {
                        L.placeLabels(candidates: [city], preoccupied: [rail], viewportWidth: 390, viewportHeight: 844,
                            lod: .l4Tactical, clearancePx: 6.5, preferredAnchors: [4: preferred])
                    }
                    let result = place(3)
                    precondition(result.count == 1)
                    let mark = result[0]
                    precondition(![mouth, site.district, rail].contains { $0.intersects(mark.rect) })
                    precondition(place(mark.anchorIndex) == result)
                    if n == P(1,0) && angle == 0 {
                        precondition(hypot(mark.offsetX, mark.offsetY) < 4.5 * zoom)
                        if zoom >= 23 { precondition(abs(mark.offsetX) < 0.01 && mark.offsetY > 0) }
                    }
                    count += 1
                }
            }
        }
    }
    // A padded culling range may still contain a town that has left the viewport.
    for x: Float in [-60, 5] {
        let edge = L.SettlementFootprint(center: P(x, 420), half: half, turn: P(1, 0), grade: .zero,
                                         height: 2, scale: 13, basis: SIMD4(1, 0, 1, 0))!
        let town = L.CityCandidate(id: 1, screenX: x, screenY: 420, textWidthPx: 28, textHeightPx: 13,
            emblemRadiusPx: 4, tier: .county, priority: 3, forceShow: true, settlement: edge)
        let labels = L.placeLabels(candidates: [town], preoccupied: [], viewportWidth: 390,
                                   viewportHeight: 844, lod: .l4Tactical)
        precondition(labels.count == (x < 0 ? 0 : 1))
    }
    print("PASS nearby harbour labels, rotated lots, pitched roofs, dock and control clearance", count)
}
testWaterfrontLabels()

func testHarbours() {
    var prev: Float = 0
    for i in 0...1600 {
        let level = HarbourDetail.opacity(at: Double(i) / 100)
        precondition(level >= prev && level <= 1 && level - prev < 0.024)
        prev = level
    }
    precondition(prev == 1 && HarbourDetail.opacity(at: .nan) == 0)
    typealias L = MapLODLayout
    // A previously sticky label must move away on lens insertion,
    // including when its province is selected. Coordinates in points.
    for (vw,vh) in [(320,693),(390,844),(402,874),(430,932),(844,390)] {
        let w=Float(vw), h=Float(vh)
        for height: Float in [48,96,126] {
            let rail=L.ScreenRect(minX:w-71,maxX:w-17,minY:(h-height)/2-5,maxY:(h+height)/2+5)
            for selected in [false,true] {
                let town=L.CityCandidate(id:2,screenX:w-111,screenY:h/2,textWidthPx:36,textHeightPx:14,
                    emblemRadiusPx:36,tier:.provinceSeat,priority:5,forceShow:selected)
                let placed=L.placeLabels(candidates:[town],preoccupied:[rail],viewportWidth:w,viewportHeight:h,
                    lod:.l4Tactical, clearancePx:6.5,preferredAnchors:[2:2],stickyIds:[2])
                precondition(placed.count==1 && !rail.intersects(placed[0].rect))
            }
        }
    }
    print("PASS active lens, 30 regular/selected labels in portrait and landscape")
    let unit: Float = 0.23 / (240.0 / 1600.0)
    let anchor = SIMD2<Float>(200, 420)
    var samples = 0
    for zoom: Float in [2.7, 4.8, 5.5, 8, 13, 23] {
        let k = HarbourDetail.landmarkScale(zoom)
        precondition(k >= 2.6 && k <= 4.2)
        func feature(_ x: Float, _ y: Float, _ radius: Float) -> L.ScreenRect {
            HarbourDetail.footprint(anchor: anchor, offset: SIMD2(x, y) * unit, radius: radius * unit, magnification: k)
        }
        let fort = feature(2.75, -2.55, 2.30), holy = feature(-2.75, -2.55, 2.35)
        let port = feature(0, 0, 2.15), wonder = feature(0, -5.30, 2.50), ruin = feature(2.55, 2.45, 2)
        precondition(holy.minX < 200 && holy.maxX < 200 && fort.minX > 200)
        for features in [[holy, fort], [port], [fort, holy, port, wonder, ruin]] {
            let bounds = L.ScreenRect(minX: features.map { $0.minX }.min()!, maxX: features.map { $0.maxX }.max()!,
                                      minY: features.map { $0.minY }.min()!, maxY: features.map { $0.maxY }.max()!)
            for width: Float in [21, 88] {
                for selected in [false, true] {
                    func layout(_ active: Bool, _ preferred: Int) -> [L.PlacedLabel] {
                        let city = L.CityCandidate(id: 7, screenX: 200, screenY: 420, textWidthPx: width, textHeightPx: 13,
                            emblemRadiusPx: L.adaptiveEmblemRadiusPx(tier: .provinceSeat, scale: zoom), tier: .provinceSeat,
                            priority: 10, forceShow: selected, landmarkBounds: active ? bounds : nil)
                        return L.placeLabels(candidates: [city], preoccupied: active ? features : [], viewportWidth: 390,
                            viewportHeight: 844, lod: .l4Tactical, clearancePx: 6.5, preferredAnchors: [7: preferred], stickyIds: [7])
                    }
                    let baseline = layout(false, 0)[0]
                    precondition(features.contains { baseline.rect.intersects($0) })
                    let result = layout(true, 0)
                    precondition(result.count == 1 && !features.contains { result[0].rect.intersects($0) })
                    precondition(layout(true, result[0].anchorIndex) == result)
                    samples += 1
                }
            }
        }
    }
    // 固定同一城心连续推近、退回，中间有小幅平移。比较相邻帧的实际排字方位。
    var lastAnchor = 0
    for frame in 0...4060 {
        let zoom = 2.7 + Float(min(frame, 4060 - frame)) / 100
        let k = HarbourDetail.landmarkScale(zoom)
        let current = anchor + SIMD2<Float>(Float(frame % 100) / 10, -Float(frame % 100) / 20)
        let east = HarbourDetail.footprint(anchor: current, offset: SIMD2(2.75, -2.55) * unit, radius: 2.30 * unit, magnification: k)
        let west = HarbourDetail.footprint(anchor: current, offset: SIMD2(-2.75, -2.55) * unit, radius: 2.35 * unit, magnification: k)
        let occupied = L.ScreenRect(minX: west.minX, maxX: east.maxX, minY: west.minY, maxY: west.maxY)
        let city = L.CityCandidate(id: 7, screenX: current.x, screenY: current.y, textWidthPx: 25, textHeightPx: 13,
            emblemRadiusPx: L.adaptiveEmblemRadiusPx(tier: .provinceSeat, scale: zoom), tier: .provinceSeat,
            priority: 10, landmarkBounds: occupied)
        let positions = L.placeLabels(candidates: [city], preoccupied: [east, west], viewportWidth: 390,
                                      viewportHeight: 844, lod: .l4Tactical, clearancePx: 6.5,
                                      preferredAnchors: [7: lastAnchor], stickyIds: [7])
        precondition(positions.count == 1 && !positions[0].rect.intersects(east) && !positions[0].rect.intersects(west))
        precondition(frame == 0 || lastAnchor == positions[0].anchorIndex)
        lastAnchor = positions[0].anchorIndex
    }
    for light in [false, true] {
        let field = light ? SIMD3<Double>(repeating: 1) : SIMD3<Double>(0.094, 0.098, 0.110)
        func lightness(_ v: SIMD3<Double>) -> Double {
            func transform(_ x: Double) -> Double { x > 0.04045 ? pow((x + 0.055) / 1.055, 2.4) : x / 12.92 }
            return 0.05 + 0.2126 * transform(v.x) + 0.7152 * transform(v.y) + 0.0722 * transform(v.z)
        }
        let l = lightness(field)
        for i in 0..<512 {
            let original = SIMD3<Double>(Double(i % 8), Double(i / 8 % 8), Double(i / 64)) / 7
            let adjusted = UnitMarkInk.adjusted(original, on: field)
            let m = lightness(adjusted)
            precondition(max(l, m) / min(l, m) >= 4.5)
            let before = lightness(original)
            if max(l, before) / min(l, before) >= 4.5 { precondition(original == adjusted) }
        }
    }
    print("PASS harbour fade and landmark clearance, retained labels and stable anchors", samples, "plus 4061 zoom steps and 1024 unit tints")
}
testHarbours()
func testFolio() {
    typealias Paper = ScrollMountLayout
    let cloth = SIMD2<Float>(841,1870)
    for frame in [SIMD2<Float>(320,568),SIMD2(430,932),SIMD2(360,884),SIMD2(844,390),SIMD2(1024,1366)] {
        let crop = Paper.backingCrop(viewport: frame, texture: cloth)
        precondition(max(crop.x,crop.y) == 1 && min(crop.x,crop.y) > 0)
        let factor = (crop*cloth)/frame
        precondition(abs(factor.x - factor.y) < 0.00001)
    }
    precondition(Paper.backingCrop(viewport: cloth, texture: .zero) == .zero)
    print("PASS 5 aspect-safe stationary silk backings and missing-texture fallback")
    for vp: (width: Double, height: Double) in [(390,844),(844,390),(320,568),(1024,1366)] {
        let screen = SIMD2(Float(vp.width), Float(vp.height))
        for shape: (width: Double, height: Double) in [(1600,900),(2048,1024),(320,320),(650,1300)] {
            let w = Float(shape.width), h = Float(shape.height)
            let fit = MapCamera.fit(map: shape, viewport: vp)
            func paper(_ pose: MapCamera, _ decorated: Bool = true) -> SIMD4<Float> {
                Paper.bands(width: w, height: h, camera: pose, viewport: screen, decorated: decorated)
            }
            let full = paper(fit)
            let chart = SIMD2(w,h)*Float(fit.scale)
            let roll = Paper.rollerWidth(chart:chart, viewport:screen)
            precondition(roll > 0 && roll <= 26)
            precondition(chart.x + roll*2 <= screen.x && chart.y + 1.9*roll <= screen.y)
            let outside = (screen - SIMD2(w,h) * Float(fit.scale)) * 0.5 - SIMD2(full.x,full.y)
            precondition(abs(outside.x - 5.5) < 0.001 && abs(outside.y - 5.5) < 0.001)
            precondition(full.z == 1 && full.w == 1 && paper(fit,false).z == 0)
            var last: Float = 1
            for i in 1...400 {
                var pose = fit
                pose.scale = Double(i) * max(vp.width / shape.width, vp.height / shape.height) / 200
                let leaf = paper(pose)
                let margin = Paper.margin(width: w, height: h, scale: pose.scale, viewport: vp, decorated: true)
                precondition(leaf.x >= 0 && leaf.y >= 0 && leaf.z >= 0 && leaf.z <= last && last - leaf.z < 0.01)
                let room = min(312, vp.height * 0.4)
                precondition(margin >= 0 && margin * pose.scale <= room + 0.001)
                if i >= 345 { precondition(leaf == .zero && abs(margin * pose.scale - room) < 0.001) }
                last = leaf.z
            }
            precondition(Paper.margin(width:w, height:h, scale:0, viewport:vp, decorated:true) == 0)
            for decorated in [false, true] {
                for close in [6.0, 12, 34] {
                    let zoom = min(close, MapCamera.scaleBounds(map: shape, viewport: vp).upperBound)
                    let margin = Paper.margin(width:w, height:h, scale:zoom, viewport:vp, decorated:decorated)
                    for x in [0.0,shape.width] {
                        for y in [0.0,shape.height] {
                            let request = MapCamera(centerX:x, centerY:y, scale:zoom)
                                .oriented(heading:0, pitch:MapCamera.tabletopPitch(at:zoom))
                            let corner = request.clamped(map:shape, viewport:vp, margin:margin)
                            let p = corner.toScreen(x:x, y:y, viewport:vp)
                            precondition(min(p.x, vp.width-p.x, p.y, vp.height-p.y) >= 96)
                            if decorated && vp.height >= 800 && vp.width < vp.height &&
                               zoom >= 1.72 * max(vp.width / shape.width, vp.height / shape.height) {
                                // 792: a live treaty banner covered the joint at y = 172.
                                precondition(min(p.y, vp.height - p.y) >= 311.99)
                            }
                            precondition(corner == corner.clamped(map:shape, viewport:vp, margin:margin))
                            let w0 = corner.toWorld(x:p.x, y:p.y, viewport:vp)
                            precondition(hypot(w0.x-x,w0.y-y) < 1e-6)
                        }
                    }
                    let r = Double(Paper.rollerWidth(chart:SIMD2(w,h)*Float(zoom), viewport:screen))
                    let edge = MapCamera(centerX:0,centerY:0,scale:zoom).clamped(map:shape,viewport:vp,margin:margin)
                    let mount = paper(edge,decorated)
                    precondition(mount.z == (decorated ? 1 : 0) && r <= 84.001 && r > 0)
                    if zoom >= 6 * max(vp.width/shape.width,vp.height/shape.height) {
                        precondition(r >= 67 && r < margin * zoom)
                    }
                    let anchor = Paper.zoomAnchor(x:-r/zoom, y:0, width:w, height:h, scale:zoom, viewport:screen, decorated:decorated)
                    precondition(decorated ? anchor == .zero : anchor == nil)
                    precondition(Paper.zoomAnchor(x:-(r+12)/zoom, y:0, width:w, height:h, scale:zoom, viewport:screen, decorated:decorated) == nil)
                }
            }
            for pose in [fit, fit.oriented(heading: 0.63, pitch: 0.55).panned(dx: 11, dy: -9)] {
                let leaf = paper(pose)
                for x in [0.0, vp.width] {
                    for y in [0.0, vp.height] {
                        let corner = pose.toWorld(x: x, y: y, viewport: vp)
                        precondition(max(-corner.x, corner.x-shape.width) * pose.scale <= Double(leaf.x)+5.501)
                        precondition(max(-corner.y, corner.y-shape.height) * pose.scale <= Double(leaf.y)+5.501)
                    }
                }
                for xy in [(-0.01,0.0), (0,-0.01), (shape.width+0.01,0), (0,shape.height+0.01), (shape.width/2,shape.height/2)] {
                    let p = pose.toScreen(x: xy.0, y: xy.1, viewport: vp)
                    let anchor = MapPressAnchor(screen: CGPoint(x: p.x, y: p.y), camera: pose, viewport: vp)!
                    let inside = Paper.contains(x: anchor.world.x, y: anchor.world.y, width: w, height: h)
                    precondition(inside == (xy.0 == shape.width/2))
                }
            }
            precondition(!Paper.contains(x: shape.width, y: 0, width: w, height: h))
            precondition(!Paper.contains(x: 0, y: shape.height, width: w, height: h))
            precondition(!Paper.contains(x: .nan, y: 0, width: w, height: h))
            precondition(Paper.bands(width: .nan, height: h, camera: fit, viewport: screen, decorated: true) == .zero)
        }
    }
    print("PASS 6400 folio zoom samples, 384 corner landings, roller double taps and paper hit exclusion")
}
testFolio()
testUpdates()
testRanks()
testRoleBatches()
testScale()
testEventReader()
testWheel()
testBlend()
testCamera()
testProfiler()
testLOD()
testSiegeFlanks()
testHit()
testPath()
'''


def main():
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path)
    parser.add_argument("--swiftc", default=os.environ.get("SWIFTC", "swiftc"))
    parser.add_argument("--march-only", action="store_true", help="仅检查行军时钟、改令与接战收步")
    options = parser.parse_args()
    if options.root:
        base = options.root.resolve()
        root = base if (base / "Render").is_dir() else base / "ios-native"
    else:
        candidates = list(Path(__file__).resolve().parents) + [Path.cwd(), *Path.cwd().parents]
        root = next((d for p in candidates for d in (p, p / "ios-native") if (d / "Render/MapRenderer.swift").exists()), None)
    if not root or not (root / "Render/MapRenderer.swift").exists():
        parser.error("请用 --root 指定仓库目录")
    with tempfile.TemporaryDirectory(prefix="lgj-map-check-") as temp:
        file = Path(temp) / "main.swift"
        binary = Path(temp) / ("map-probe.exe" if os.name == "nt" else "map-probe")
        file.write_text(source(root, march_only=options.march_only), encoding="utf-8")
        subprocess.run([options.swiftc, "-swift-version", "5", "-O", str(file), "-o", str(binary)], check=True)
        subprocess.run([str(binary)], check=True)


if __name__ == "__main__":
    main()
