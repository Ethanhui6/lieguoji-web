import SwiftUI
import UIKit
import CryptoKit
import Darwin
import LieguojiCore

private var gShotCrashFD: Int32 = -1

private func shotSignalHandler(_ sig: Int32) {
    let fd = gShotCrashFD
    if fd >= 0 {
        var header: (UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8) = (
            0x53, 0x49, 0x47, 0x3D, // "SIG="
            UInt8(48 + max(0, min(9, (sig / 10) % 10))),
            UInt8(48 + max(0, min(9, sig % 10))),
            0x0A, 0x0A
        )
        withUnsafePointer(to: &header) { p in _ = Darwin.write(fd, p, 8) }
        var frames: (
            UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?,
            UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?,
            UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?,
            UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?,
            UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?,
            UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?,
            UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?,
            UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?
        ) = (
            nil, nil, nil, nil, nil, nil, nil, nil,
            nil, nil, nil, nil, nil, nil, nil, nil,
            nil, nil, nil, nil, nil, nil, nil, nil,
            nil, nil, nil, nil, nil, nil, nil, nil
        )
        withUnsafeMutablePointer(to: &frames) { p in
            p.withMemoryRebound(to: UnsafeMutableRawPointer?.self, capacity: 32) { raw in
                let n = Darwin.backtrace(raw, 32)
                if n > 0 { Darwin.backtrace_symbols_fd(raw, n, fd) }
            }
        }
        Darwin.fsync(fd)
        Darwin.close(fd)
        gShotCrashFD = -1
    }
    Darwin.signal(sig, SIG_DFL)
    Darwin.raise(sig)
}

/// The CI screenshot tour (launched with LGJ_SHOT=1 in the simulator): it starts a world at war and
/// walks the map and every panel. Each stop leaves a marker file in Documents; the workflow takes
/// the screenshot and deletes the marker, and the tour goes on.
enum ShotTour {
    static let on = ProcessInfo.processInfo.environment["LGJ_SHOT"] == "1"
    private static var dir: URL { FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0] }
    @MainActor static var heldHeraldText: String?
    // Remember an actual bulletin for the same simulation, without replaying its
    // sound, adding a new event or clearing the live queue.
    @MainActor static var lastMapHerald: (world: UUID, item: GameModel.Herald)?
    @MainActor static var cornerNoticeSource = "not-captured"
    @MainActor @Observable final class ScrollCornerPreview {
        var herald: GameModel.Herald?
        @ObservationIgnored var mounted: UUID?
    }
    @MainActor static let scrollCornerPreview = ScrollCornerPreview()
    // Only the simulator tour opts into these panels. No generated orders or battles.
    @MainActor static var inspectionArmy: String?
    @MainActor static var receivedOrders: Int?
    @MainActor static var inspectingRecord = false
    @MainActor static var inspectingPlace = false
    static let inspectEnvoy = Notification.Name("Lieguoji.tour.inspectEnvoy")
    @MainActor static var visibleEnvoy: UUID?
    @MainActor static var openingCamera = [[String: Any]]()

    /// Waits until the workflow has taken the screenshot `name` (or a minute has passed).
    @MainActor static func shoot(_ name: String) async {
        _ = await requestShot(name)
    }

    @MainActor private static func requestShot(_ name: String, optional: Bool = false) async -> Bool {
        guard name == "done" || (!finishingTour && (!optional || !Task.isCancelled)) else { return false }
        let marker = dir.appendingPathComponent("shot-\(name).ready")
        do { try Data(name.utf8).write(to: marker, options: .atomic) }
        catch { return false }
        defer {
            // Discard an optional request if cancelled or the host never consumes it.
            if optional, FileManager.default.fileExists(atPath: marker.path) {
                try? FileManager.default.removeItem(at: marker)
            }
        }
        let start = Date()
        while FileManager.default.fileExists(atPath: marker.path), Date().timeIntervalSince(start) < 60 {
            if Task.isCancelled || (finishingTour && name != "done") { return false }
            try? await Task.sleep(nanoseconds: 200_000_000)
        }
        let acknowledged = !FileManager.default.fileExists(atPath: marker.path)
        if acknowledged && name != "done" { lastAcknowledgedShot = name }
        return acknowledged
    }
    @MainActor private static func settleFlight(_ controller: MapController, after delay: Double) async {
        await wait(delay)
        let deadline = CACurrentMediaTime() + 1.2
        while !Task.isCancelled, controller.cameraInFlight?() == true, CACurrentMediaTime() < deadline {
            await wait(0.016)
        }
    }

    static func wait(_ seconds: Double) async { try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000)) }

    private static var crashTraceInstalled = false
    private static func installCrashTrace() {
        guard on, !crashTraceInstalled else { return }
        crashTraceInstalled = true
        let url = dir.appendingPathComponent("crash-bt.txt")
        if FileManager.default.createFile(atPath: url.path, contents: nil) {
            gShotCrashFD = Darwin.open(url.path, O_WRONLY | O_TRUNC)
            for sig in [SIGSEGV, SIGBUS, SIGILL, SIGABRT, SIGTRAP, SIGFPE] {
                Darwin.signal(sig, shotSignalHandler)
            }
        }
    }

    /// Fixed input for both the real setup sheet and the world opened by the capture tour.
    @MainActor static func foundingOptions() -> GameModel.NewWorld {
        var options = GameModel.NewWorld()
        options.seed = "20261101"
        options.nations = 12
        options.provinces = "140"
        options.relations = "war"
        return options
    }
    @MainActor static var scrollSetup: ((String) -> Void)?

    /// Optional close-ups must correspond to water actually present in the
    /// paused world. An open strait or a decorative dock is never a substitute.
    private static func waterCameras(_ map: WorldMap, _ state: GameState) -> [(String, SIMD2<Float>, Double)] {
        var views = [(String, SIMD2<Float>, Double)]()
        let lakes = InlandWater.lakeCells(map)
        var area: Float = 0, lake: SIMD2<Float>?
        for cell in lakes {
            let begin = Int(map.offsets[cell]), end = Int(map.offsets[cell + 1])
            let p = SIMD2(map.sites[cell*2], map.sites[cell*2 + 1])
            var sum: Float = 0, j = end - 1
            for i in begin..<end {
                let a = SIMD2(map.vertices[j*2], map.vertices[j*2+1]) - p
                let b = SIMD2(map.vertices[i*2], map.vertices[i*2+1]) - p
                sum += a.x*b.y - a.y*b.x
                j = i
            }
            if abs(sum) > area { area = abs(sum); lake = p }
        }
        if let lake { views.append(("20d-lake", lake, 17)) }
        if let mouth = RiverMouth.find(map, lakes: Set(lakes)).focus {
            views.append(("20d-river-mouth", mouth, 23))
        }
        let manifest = PassageManifest(state)
        if let step = state.armies.lazy.compactMap({ manifest.transfer(for: $0) }).first,
           let ramp = HarbourGangway(ship: step.ship, land: step.land, province: step.province,
                                     picker: CellPicker(map: map), map: map) {
            views.append(("20d-gangway", (ramp.ship + ramp.land) * 0.5, 34))
        }
        return views
    }

    /// Check the city while 20e is still on screen. Use the submitted positions,
    /// including the actual spread and selection size, and the normal tap path.
    @MainActor private static func cityContactAudit(_ renderer: MapRenderer) -> [String: Any] {
        guard let frame = renderer.submittedTroops, frame.markers, frame.viewport == renderer.lastViewportSize,
              frame.icon.isFinite, frame.icon > 0 else { return ["status": "no-marker-frame"] }
        let vp = (width: Double(frame.viewport.width), height: Double(frame.viewport.height))
        var visible = [(key: String, point: CGPoint, size: Double)]()
        for item in renderer.lastEvaluatedSprites {
            let s = item.sprite
            guard s.army >= 0, !s.key.isEmpty, s.siege != nil || s.fighting else { continue }
            let p = frame.camera.toScreen(x: Double(item.pos.x), y: Double(item.pos.y), viewport: vp)
            let size = s.selected ? frame.icon * 1.3 : frame.icon
            let x = p.x + Double(item.spread.x) * size, y = p.y + Double(item.spread.y) * size
            guard x >= 0, x <= vp.width, y >= 0, y <= vp.height else { continue }
            visible.append((s.key, CGPoint(x: x, y: y), size))
        }
        var firstHits = 0, tooClose = 0, closest = Double.infinity
        let samples = visible.prefix(64)
        for (i, a) in samples.enumerated() {
            if renderer.renderedArmies(at: a.point).first?.key == a.key { firstHits += 1 }
            for b in samples.dropFirst(i + 1) {
                let d = Double(hypot(a.point.x - b.point.x, a.point.y - b.point.y))
                let normalized = 2 * d / (a.size + b.size)
                closest = min(closest, normalized)
                if normalized < 1 { tooClose += 1 }
            }
        }
        var data: [String: Any] = ["status": samples.isEmpty ? "no-visible-contact" : "sampled",
                                   "visible": visible.count, "sampled": samples.count, "nearestHitMatches": firstHits,
                                   "pairsUnderOneIcon": tooClose, "scale": frame.camera.scale]
        if closest.isFinite { data["minCenterDistanceInIcons"] = closest }
        return data
    }

    /// Inspect the same ridge at three scales. The only inputs are actual generated map cells
    /// and paused army positions. A town with no active front must stay an empty state.
    @MainActor private static func inspectAtlas(_ model: GameModel, show: (Panel?) -> Void) async {
        guard let map = model.map, let state = model.state, map.cellCount > 0,
              !state.owners.isEmpty, !map.meta.provinces.isEmpty else { return }
        let c = model.controller
        let oldMode = model.mapView
        var report: [String: Any] = ["version": 1, "seed": map.meta.seed, "day": state.day,
                                     "cells": map.cellCount, "nations": map.meta.nations.count,
                                     "provinces": map.meta.provinces.count]
        let fingerprint = worldFingerprint(await model.native.save())
        report["worldSHA256"] = fingerprint.archive
        report["contentSHA256"] = fingerprint.content
        report["armies"] = state.armies.count
        report["wars"] = state.wars.count
        report["comparableKey"] = fingerprint.content.isEmpty ? "" : "\(map.meta.seed)|\(map.cellCount)|d\(state.day)|\(fingerprint.content.prefix(12))"
        var positions: [[String: Any]] = []
        func interior(_ x: Float, _ y: Float) -> Bool {
            x > 0.13 * map.width && x < 0.87 * map.width && y > 0.18 * map.height && y < 0.82 * map.height
        }
        var peak = 0, best = -1
        for i in 0..<map.cellCount where map.isLand(i) {
            let value = Int(map.elevation[i]) + (interior(map.sites[2*i], map.sites[2*i+1]) ? 512 : 0)
            if value > best { peak = i; best = value }
        }
        let summit = SIMD2(map.sites[peak*2], map.sites[peak*2+1])
        report["peak"] = [summit.x, summit.y, Float(map.elevation[peak])]
        @MainActor func move(_ p: SIMD2<Float>) async {
            c.fly(x: Double(p.x), y: Double(p.y))
            await settleFlight(c, after: 1.15)
        }
        @MainActor func frame(_ name: String, _ scale: Double) async {
            let meter = HitchMeter()
            let probe = MapRenderer.FrameProbe()
            let prior = MapRenderer.frameProbe
            let startScale = c.cameraScale?().scale
            let thermal = ProcessInfo.processInfo.thermalState.rawValue
            MapRenderer.frameProbe = probe
            meter.start()
            if let current = c.cameraScale?(), current.scale > 0 {
                c.zoom(scale / current.scale)
            }
            await wait(1.15)
            let timing = meter.measure()
            MapRenderer.frameProbe = prior
            await Self.drain(probe)
            if let camera = c.renderer?()?.camera {
                var row: [String: Any] = ["name": name, "x": camera.centerX, "y": camera.centerY,
                                          "scale": camera.scale, "link": timing,
                                          "thermalStart": thermal, "requestedHz": c.play.mapFPS,
                                          "renderer": Self.renderReport(probe)]
                if let startScale { row["fromScale"] = startScale }
                positions.append(row)
            }
            await shoot(name)
        }

        show(nil)
        await wait(0.9)
        model.mapView = .terrain
        await wait(0.8)
        await move(summit)
        await frame("20a-ridge-far", 1.6)
        await frame("20b-ridge-mid", 4.8)
        await frame("20c-ridge-near", 13.0)
        // Find a real bend, preferring a short edge in the focal region.
        var shore = summit
        var nearest = Float.greatestFiniteMagnitude
        for e in map.edges where e.a >= 0 && e.b >= 0 && map.isLand(Int(e.a)) != map.isLand(Int(e.b)) {
            let mid = SIMD2((e.x1 + e.x2) * 0.5, (e.y1 + e.y2) * 0.5)
            let dx = mid.x - map.width * 0.5, dy = mid.y - map.height * 0.5
            let length = abs(e.x2 - e.x1) + abs(e.y2 - e.y1)
            let weight = dx*dx + dy*dy + length * 250
            if weight < nearest { shore = mid; nearest = weight }
        }
        await move(shore)
        await frame("20d-shore", 23)
        model.mapView = .state
        await wait(0.8)
        await frame("20d-shore-political", 23)
        let water = waterCameras(map, state)
        report["waterCameras"] = water.map { $0.0 }
        for (name, point, scale) in water {
            await move(point)
            await frame(name, scale)
        }

        var groups = [Int: Int]()
        for army in state.armies where state.owners.indices.contains(army.province) &&
            map.meta.provinces.indices.contains(army.province) && army.troops > 0 {
            groups[army.province, default: 0] += 1
        }
        let ordered = groups.keys.sorted { a, b in
            let x = groups[a] ?? 0, y = groups[b] ?? 0
            return x == y ? a < b : x > y
        }
        var province = ordered.first ?? 0, score = -1
        for i in ordered {
            let s = ProvinceBattleSnapshot(state: state, province: i)
            guard let f = s.fronts.first else { continue }
            let twoSides = !f.left.present.isEmpty && !f.right.present.isEmpty
            let rank = s.local.count + (twoSides ? 10000 : 0) + (f.contactCount > 0 ? 500 : 0)
            if rank > score { score = rank; province = i }
        }
        let battle = ProvinceBattleSnapshot(state: state, province: province)
        report["province"] = province
        report["fronts"] = battle.fronts.count
        report["battleState"] = "empty"
        report["fleets"] = state.fleets?.count ?? 0
        report["activeArmies"] = state.armies.filter { $0.troops > 0 && $0.status != "destroyed" }.count
        if let f = battle.fronts.first {
            report["battleState"] = f.left.present.isEmpty || f.right.present.isEmpty ? "partial" : "both"
            report["left"] = f.left.present.map(\.troops)
            report["right"] = f.right.present.map(\.troops)
            report["leftTotal"] = f.left.troops
            report["rightTotal"] = f.right.troops
            report["phase"] = String(describing: f.phase)
        }
        if let holy = state.holy?.first,
           let city = map.meta.cities.first(where: { $0.province == holy.province }) {
            await move(SIMD2(city.x, city.y))
            await frame("20f-holy", 8)
            let prior = c.display
            c.display.tabletop = true
            c.display.cityIcons = true
            await frame("20g-holy-near", 34)
            c.display = prior
        }
        let p = map.meta.provinces[province]
        await move(SIMD2(Float(p.x), Float(p.y)))
        await frame("20e-city", 5.5)
        if let renderer = c.renderer?() { report["cityContact"] = cityContactAudit(renderer) }
        report["cameras"] = positions
        for expanded in [false, true] {
            ProvinceSheet.tourBattle = expanded
            show(.province(province))
            await wait(2.2)
            await shoot(expanded ? "21b-roster" : "21a-battle")
            show(nil)
            await wait(0.9)
        }
        let localRecord = await model.provinceInfo(province)
        let hasRecord = !(localRecord?.recentCampaigns ?? []).isEmpty ||
            !battle.events.isEmpty || !battle.removals.isEmpty
        report["hasLocalRecord"] = hasRecord
        if hasRecord {
            inspectingRecord = true
            ProvinceSheet.tourBattle = false
            show(.province(province))
            await wait(2.2)
            await shoot("21c-record")
            show(nil)
            await wait(0.9)
            inspectingRecord = false
        }
        ProvinceSheet.tourBattle = nil
        let place = state.events.reversed().compactMap(\.province).first { map.meta.provinces.indices.contains($0) } ?? province
        inspectingPlace = true
        show(.province(place))
        await wait(2.3)
        await shoot("21d-place-ledger")
        show(nil)
        await wait(0.95)
        inspectingPlace = false

        // Pick a live army in the same frozen world, preferring one with a route.
        let live = state.armies.indices.filter { state.armies[$0].troops > 0 && state.armies[$0].status != "destroyed" }
        if let i = live.first(where: { state.armies[$0].travel == "moving" }) ?? live.first {
            inspectionArmy = state.armies[i].id
            receivedOrders = nil
            show(.army(i))
            for _ in 0..<25 {
                await wait(0.2)
                if receivedOrders != nil { break }
            }
            await wait(0.7)
            report["ordersRead"] = receivedOrders ?? -1
            await shoot("13c-army-orders")
            show(nil)
            await wait(0.7)
            inspectionArmy = nil
            receivedOrders = nil
        }
        if !fieldReport.isEmpty { report["openingFields"] = fieldReport }
        // 43.5.3 / 752: 城池上方战斗层次、三种图幅与部队命中对照记录。
        do {
            let k55: CGFloat = 1.2
            let battle55 = CombatLayerPolicy.battleOffsetY(scale: 5.5, badgeScale: k55, nearCity: true, pairedWithSiege: true)
            let siege55 = CombatLayerPolicy.siegeOffsetY(scale: 5.5, badgeScale: k55, pairedWithBattle: true)
            let battle34 = CombatLayerPolicy.battleOffsetY(scale: 34.0, badgeScale: k55, nearCity: true, pairedWithSiege: true)
            let siege34 = CombatLayerPolicy.siegeOffsetY(scale: 34.0, badgeScale: k55, pairedWithBattle: true)
            let zOrdered = CombatLayerPolicy.LayerZ.groundVector < CombatLayerPolicy.LayerZ.harbourStatus &&
                CombatLayerPolicy.LayerZ.harbourStatus < CombatLayerPolicy.LayerZ.siegeBar &&
                CombatLayerPolicy.LayerZ.siegeBar < CombatLayerPolicy.LayerZ.battleCrest &&
                CombatLayerPolicy.LayerZ.battleCrest < CombatLayerPolicy.LayerZ.transientBurst &&
                CombatLayerPolicy.LayerZ.transientBurst < CombatLayerPolicy.LayerZ.combatCallout &&
                CombatLayerPolicy.LayerZ.combatCallout < CombatLayerPolicy.LayerZ.floatText
            let fitPortrait = Float(min(390.0 / max(1.0, Double(map.width)), 844.0 / max(1.0, Double(map.height))))
            let fitLandscape = Float(min(844.0 / max(1.0, Double(map.width)), 390.0 / max(1.0, Double(map.height))))
            let aspects = [
                CombatLayerPolicy.auditFraming(mode: "portrait", viewport: CGSize(width: 390, height: 844),
                                               mapWidth: map.width, mapHeight: map.height, scale: fitPortrait,
                                               topChrome: 54, bottomChrome: 72, cleanMap: false),
                CombatLayerPolicy.auditFraming(mode: "landscape", viewport: CGSize(width: 844, height: 390),
                                               mapWidth: map.width, mapHeight: map.height, scale: fitLandscape,
                                               topChrome: 47, bottomChrome: 16, cleanMap: false),
                CombatLayerPolicy.auditFraming(mode: "cleanMap", viewport: CGSize(width: 390, height: 844),
                                               mapWidth: map.width, mapHeight: map.height, scale: fitPortrait,
                                               topChrome: 54, bottomChrome: 72, cleanMap: true)
            ]
            var hitChecked = 0, hitInViewport = 0, hitPassed = 0
            if let renderer = c.renderer?() {
                let cam = renderer.camera
                let vp = renderer.lastViewportSize.width > 0 ? renderer.lastViewportSize : CGSize(width: 390, height: 844)
                let markerPx = Float(renderer.mapIconPoints)
                for (idx, entry) in renderer.placedSprites().prefix(16).enumerated() where entry.sprite.army >= 0 {
                    guard let proj = MapAnnotationLayout.projectTroop(
                        spriteIdx: idx, worldX: entry.x, worldY: entry.y,
                        spreadX: 0, spreadY: 0, markerSize: markerPx, camera: cam, viewport: vp
                    ) else { continue }
                    hitChecked += 1
                    if proj.inViewport {
                        hitInViewport += 1
                        let pt = CGPoint(x: CGFloat(proj.sx), y: CGFloat(proj.sy))
                        let crest = CGPoint(x: pt.x, y: pt.y + CombatLayerPolicy.battleOffsetY(
                            scale: cam.scale, badgeScale: CGFloat(max(0.8, min(1.2, cam.scale / 2))),
                            nearCity: true, pairedWithSiege: false))
                        if CombatLayerPolicy.verifyTroopHit(projectedCenter: pt, markerSize: CGFloat(proj.markerSize),
                                                            battleCrestCenter: crest, viewport: vp) {
                            hitPassed += 1
                        }
                    }
                }
            }
            report["scrollCornerNotice"] = cornerNoticeSource
            report["layerAudit"] = [
                "zOrdered": zOrdered,
                "harbourProtectRadius": CombatLayerPolicy.harbourCornerProtectionRadius,
                "battleGapAt5_5": Double(siege55 - battle55),
                "battleGapAt34": Double(siege34 - battle34),
                "flakLiftAt34": Double(CombatLayerPolicy.airFlakLiftPx(scale: 34.0)),
                "threeFrames": aspects.map { [
                    "mode": $0.mode, "safeWidth": $0.safeWidth, "safeHeight": $0.safeHeight,
                    "titleSafeSpan": $0.titleSafeSpan, "paperTopBottom": Double($0.paperTopBottom), "valid": $0.valid
                ] as [String: Any] },
                "troopHit": ["checked": hitChecked, "inViewport": hitInViewport, "passed": hitPassed]
            ] as [String: Any]
        }
        report["openingCamera"] = openingCamera
        report["endDay"] = model.state?.day ?? -1
        if let data = try? JSONSerialization.data(withJSONObject: report, options: [.sortedKeys, .prettyPrinted]) {
            try? data.write(to: dir.appendingPathComponent("visual-review.json"), options: .atomic)
        }
        model.mapView = oldMode
        c.resetRequest = UUID()
        await settleFlight(c, after: 0.9)
    }


    /// Isolated layout probes supplement the real signed-out title shot. No profile is loaded.
    @MainActor private static func captureHeaderLayouts() {
        let cases: [(Int, DynamicTypeSize, CGFloat)] = [
            (320, .large, 2), (360, .large, 3), (390, .large, 3), (430, .accessibility2, 3)
        ]
        for (width, type, density) in cases {
            let row = TitlePlaqueRow(
                showsOffice: true, compact: width < 370, signedIn: true,
                online: true, pending: false, hasBadge: true, compactStatusLabel: "江南东道 · 苏州",
                playerName: "山川远行客 Voyageur 2026", seal: (char: "岳", style: "gold"),
                office: {}, region: {}, account: {}
            )
            .padding(.horizontal, GiltTokens.Space.pageMargin)
            .padding(.vertical, 12)
            .frame(width: CGFloat(width))
            .background(Theme.paper)
            .environment(\.dynamicTypeSize, type)
            let renderer = ImageRenderer(content: row)
            renderer.scale = density
            if let data = renderer.uiImage?.pngData() {
                try? data.write(to: dir.appendingPathComponent("01a-header-\(width).png"), options: .atomic)
            }
        }
    }

    @MainActor static var titleDismissals = 0

    @MainActor private static func closeTitleSheet(_ model: GameModel) async {
        let before = titleDismissals
        model.tourTitle = nil
        let deadline = Date().addingTimeInterval(6)
        while titleDismissals == before, Date() < deadline, !Task.isCancelled { await wait(0.05) }
    }

    /// These markers live on the actual desk and version card, never on the common sheet header.
    /// Keeping weak references lets SwiftUI release the previous tab and its actions normally.
    @MainActor struct HubAnchor: UIViewRepresentable {
        enum Page: String { case palace, download }
        let page: Page
        var onDownloads: (() -> Void)? = nil

        final class Marker: UIView {
            var onDownloads: (() -> Void)?

            var visible: Bool {
                guard let window, window.windowScene?.activationState == .foregroundActive,
                      let sheet = window.rootViewController?.presentedViewController,
                      sheet.presentedViewController == nil, sheet.transitionCoordinator == nil,
                      !sheet.isBeingDismissed, isDescendant(of: sheet.view) else { return false }
                var frame = convert(bounds, to: window).intersection(window.bounds)
                var current: UIView? = self
                while let view = current {
                    if view.isHidden || view.alpha < 0.95 { return false }
                    if view.clipsToBounds { frame = frame.intersection(view.convert(view.bounds, to: window)) }
                    current = view.superview
                }
                return !frame.isNull && frame.width >= 44 && frame.height >= 44
            }
        }
        static weak var desk: Marker?
        static weak var version: Marker?

        func makeUIView(context: Context) -> Marker {
            let marker = Marker()
            marker.isUserInteractionEnabled = false
            return marker
        }
        func sizeThatFits(_ proposal: ProposedViewSize, uiView: Marker, context: Context) -> CGSize? {
            // Match the card's actual bounds. A plain UIView has no intrinsic size.
            guard let width = proposal.width, let height = proposal.height,
                  width.isFinite, height.isFinite else { return nil }
            return CGSize(width: width, height: height)
        }
        func updateUIView(_ marker: Marker, context: Context) {
            marker.onDownloads = onDownloads
            switch page {
            case .palace: Self.desk = marker
            case .download: Self.version = marker
            }
        }
        static func dismantleUIView(_ marker: Marker, coordinator: Void) {
            marker.onDownloads = nil
            if desk === marker { desk = nil }
            if version === marker { version = nil }
        }
    }

    @MainActor private static func captureHub() async {
        for page in [HubAnchor.Page.palace, .download] {
            let name = "01g-" + page.rawValue
            let deadline = Date().addingTimeInterval(8)
            func target() -> HubAnchor.Marker? { page == .palace ? HubAnchor.desk : HubAnchor.version }
            while target()?.visible != true, Date() < deadline, !Task.isCancelled { await wait(0.05) }
            guard let marker = target(), marker.visible, !Task.isCancelled,
                  await requestShot(name), marker.visible else {
                // Keep diagnostic frames separate. A missing required shot must fail the tour gate.
                if !Task.isCancelled { await shoot(name + "-failed") }
                return
            }
            if page == .palace {
                // The same action as the player's “版本下载” tile, inside the same live sheet.
                marker.onDownloads?()
            }
        }
    }

    /// Title, then a new world; the founding is shot while it rises.
    @MainActor static func start(_ model: GameModel) async {
        installCrashTrace()
        await wait(4)
        await shoot("01-title")
        captureHeaderLayouts()
        await captureRegionalAtlases()
        for name in ["worlds", "region"] {
            model.tourTitle = name
            await wait(0.85)
            await shoot("01g-" + name)
            await closeTitleSheet(model)
        }
        model.tourTitle = "palace"
        await captureHub()
        await closeTitleSheet(model)
        model.tourTitle = "settings"
        await wait(0.8)
        await shoot("01b-settings")
        let key = AppAppearanceMode.storageKey
        let saved = UserDefaults.standard.string(forKey: key)
        for style in [AppAppearanceMode.vellum, .atlas] {
            UserDefaults.standard.set(style.rawValue, forKey: key)
            await wait(0.85)
            await shoot("01b-" + style.rawValue)
        }
        UserDefaults.standard.set(saved, forKey: key)
        await wait(0.6)
        model.tourTitle = "new-world"
        await wait(0.8)
        await wait(1.2)
        await shoot("01c-new-world")
        scrollSetup?("setup.scale")
        await wait(0.9)
        await shoot("01e-scale")
        scrollSetup?("setup.end")
        await wait(0.9)
        await shoot("01f-last")
        model.tourTitle = "archive"
        await wait(0.8)
        await shoot("01d-archive")
        model.tourTitle = nil
        await wait(0.4)
        let options = foundingOptions()
        // v38.9.4：拍摄真实加载页右上角「返回标题」安全区与 44×44pt 触控热区几何探针（并移除 WKWebView 对照建图）
        showLoadingChrome = true
        lastLoadingButtonFrame = .zero
        model.prepareLaunch(for: options)
        await wait(0.6)
        await shoot("02-loading-chrome")
        writeLoadingChromeTelemetry()
        showLoadingChrome = false
        // 02-founding and 02b-rise are taken inside the rise itself, while those lines are on screen.
        let previousDamage = NewWorldWarRules.values["damage"] ?? 100
        NewWorldWarRules.set("damage", to: 175)
        defer { NewWorldWarRules.set("damage", to: previousDamage) }
        await model.generate(options)
    }

    /// v38.9.4：仅在拍摄 `02-loading-chrome` 瞬间显露加载顶栏，用于采集真实系统安全区与 44×44pt 热区坐标。
    @MainActor static var showLoadingChrome = false
    @MainActor static var lastLoadingButtonFrame: CGRect = .zero

    @MainActor static func writeLoadingChromeTelemetry() {
        let docDir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory
        let url = docDir.appendingPathComponent("loading-chrome.json")
        let windowScene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        let keyWindow = windowScene?.windows.first(where: \.isKeyWindow) ?? windowScene?.windows.first
        let safeTop = Double(keyWindow?.safeAreaInsets.top ?? 0)
        let f = lastLoadingButtonFrame
        let minY = Double(f.minY)
        let hitW = Double(f.width)
        let hitH = Double(f.height)
        let passed = hitW >= 44 && hitH >= 44 && minY >= safeTop + 4
        let payload: [String: Any] = [
            "version": 1,
            "passed": passed,
            "buttonMinY": (minY * 100).rounded() / 100,
            "safeAreaTop": (safeTop * 100).rounded() / 100,
            "hitWidth": (hitW * 100).rounded() / 100,
            "hitHeight": (hitH * 100).rounded() / 100,
            "deviceName": UIDevice.current.name,
        ]
        if let data = try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys, .prettyPrinted]) {
            try? data.write(to: url)
        }
    }

    /// In the world: let the war run, look at the fronts up close, then open each panel.
    static var capturingScenario = false
    private static var scenarioStage = 0
    private static var scenarioWatchdog: Task<Void, Never>? = nil
    @MainActor private static var finishingTour = false

    @MainActor static func play(_ model: GameModel, show: @escaping (Panel?) -> Void, views: @escaping (Bool) -> Void) async {
        if scenarioStage == -1 {
            await runCapitalTour(model)
            return
        }
        if scenarioStage == 1 {
            await runScenario918Tour(model, show: show)
            return
        }
        if scenarioStage == 2 {
            await runScenarioWW2Tour(model, show: show)
            return
        }
        if scenarioStage >= 3 { return }
        await wait(3)
        await shoot("03-world")
        let savedBase = model.controller.display.landscapeBase
        model.controller.display.landscapeBase = true
        await wait(0.85)
        await shoot("03a-landscape-base")
        model.controller.display.landscapeBase = savedBase
        await wait(0.85)
        // Measure before any wall-clock-driven simulation. A setup with no
        // opening armies still runs the original four-scene check after play.
        let openingPanels = !model.playing && model.state?.armies.isEmpty == false
        if openingPanels {
            await profilePausedPanels(model, show: show, phase: "opening")
            show(nil)
            await wait(0.9)
        }
        await checkWarRules(model)
        await checkColors(model)
        await checkNamePlacement(model)
        await shootWinterReadability(model)
        await captureWinterGround(model)
        await checkAdvanceOwnership(model)
        await checkEarlyHeralds(model)
        // 国名稳定: while the war redraws the borders and the camera stands still, every frame is compared
        // with the one before. A name that dips (hidden or fading) and is back within 45 frames blinked.
        let names = NameWatch(model.controller)
        let owners = model.state?.owners ?? []
        MapLabelsView.namesCreated = 0; MapLabelsView.namesMoved = 0; MapLabelsView.namesFadedIn = 0
        names.start()
        model.play()
        for i in 0..<3 { await wait(12); await shoot("04-war-\(i)") }
        var watch = names.stop()
        watch["provincesChanged"] = zip(owners, model.state?.owners ?? []).filter { $0 != $1 }.count
        watch["created"] = MapLabelsView.namesCreated; watch["moved"] = MapLabelsView.namesMoved; watch["fadedIn"] = MapLabelsView.namesFadedIn
        watch["version"] = 1
        let steady = (watch["frames"] ?? 0) >= 300 && (watch["names"] ?? 0) >= 1 && (watch["blinks"] ?? 99) <= 4
        var report = watch.mapValues { $0 as Any }
        report["passed"] = steady
        report["perNameBlinks"] = names.perNameBlinks
        report["maxSingleNationBlinks"] = names.perNameBlinks.values.max() ?? 0
        report["trackedNames"] = names.perNameBlinks.keys.sorted()
        if let data = try? JSONSerialization.data(withJSONObject: report, options: .sortedKeys) {
            try? data.write(to: dir.appendingPathComponent("name-stability.json"), options: .atomic)
        }
        // 查看都城: the biggest state's 在地图上查看都城 (the camera glides and zooms, the seal ring closes in).
        if let map = model.map, let state = model.state, let top = state.nations.indices.max(by: { state.nations[$0].provinces < state.nations[$1].provinces }),
           map.meta.nations.indices.contains(top), map.meta.cities.indices.contains(map.meta.nations[top].capital) {
            let c = map.meta.cities[map.meta.nations[top].capital]
            model.controller.showPlace(x: Double(c.x), y: Double(c.y))
            await wait(1.3); await shoot("04c-capital-spotlight")
            await wait(2.4)
        }
        // 地图展开: zoomed all the way out, the whole chart is on screen.
        let unrollStart = Date()
        model.controller.unrollRequest = UUID()
        var reached = model.controller.cameraScale?() ?? (scale: 0, fit: 0)
        while unrollStart.timeIntervalSinceNow > -4, !(reached.fit > 0 && reached.scale <= reached.fit * 1.02) {
            await wait(0.10)
            reached = model.controller.cameraScale?() ?? (scale: 0, fit: 0)
        }
        let frame = model.controller.openingFrame
        let arrival = frame.map { $0.presented ? "presented" : "gpu-completed" } ?? "timeout"
        let latency = max(0, ((frame?.timestamp ?? 0) - (model.controller.firstSubmitAt ?? 0)) * 1000)
        let overview = model.controller.renderer?()?.portraitOverview
        let unrolled: [String: Any] = ["version": 1, "scale": reached.scale, "fit": reached.fit,
                                       "portraitOverview": overview?.active ?? false, "nameLimit": overview?.nameLimit ?? 0,
                                       "openingEvidence": arrival, "submitToCallbackMs": latency,
                                       "seconds": -unrollStart.timeIntervalSinceNow,
                                       "passed": reached.fit > 0 && reached.scale <= reached.fit * 1.02]
        if let data = try? JSONSerialization.data(withJSONObject: unrolled, options: .sortedKeys) {
            try? data.write(to: dir.appendingPathComponent("map-unrolled.json"), options: .atomic)
        }
        await shoot("04d-map-unrolled")
        await captureQuickWheel(model, water: true)
        await captureScrollCorner(model)
        model.controller.resetRequest = UUID(); await settleFlight(model.controller, after: 0.8)
        // 战争晕染（墨场）：行军、围城、守军、攻占的演示，逐帧记录与压力测量（App/WashTour.swift）。
        await washTour(model)
        show(nil); await wait(0.4)
        model.pause(saving: false)
        await captureQuickWheel(model)
        // Profile the same paused campaign after the war as well as day zero.
        // Keep the opening report and save intact for comparisons across builds.
        await profilePausedPanels(model, show: show, phase: "afterPlay", supplement: openingPanels)
        show(nil); await wait(0.9)
        views(true); await wait(1.0); await shoot("07-views"); views(false); await wait(0.6)
        let nation = model.state?.nations.indices.max { (model.state?.nations[$0].provinces ?? 0) < (model.state?.nations[$1].provinces ?? 0) } ?? 0
        let liveArmy = model.state?.armies.firstIndex { $0.troops > 0 && $0.status != "destroyed" } ?? 0
        let panels: [(String, Panel)] = [("10-nations", .nations), ("11-nation", .nation(nation)),
                                         ("12-military", .military), ("13-army", .army(liveArmy)), ("14-diplomacy", .diplomacy), ("15-chronicle", .chronicle),
                                         ("16-statistics", .statistics), ("17-edicts", .edicts), ("18-menu", .menu), ("19-province", .province(0))]
        for (name, panel) in panels {
            if case .army = panel, model.state?.armies.isEmpty ?? true { continue }
            show(panel); await wait(1.4); await shoot(name)
            if case .diplomacy = panel {
                // Exercise the same draft as a gift from the list. No dispatch.
                visibleEnvoy = nil
                let world = model.worldID
                NotificationCenter.default.post(name: inspectEnvoy, object: model)
                for _ in 0..<25 {
                    if visibleEnvoy != nil || Task.isCancelled { break }
                    await wait(0.2)
                }
                if let id = visibleEnvoy {
                    await wait(0.55)
                    if visibleEnvoy == id, model.worldID == world {
                        _ = await requestShot("14a-envoy", optional: true)
                    }
                }
                show(nil)
                await wait(0.7)
            }
        }
        await inspectAtlas(model, show: show)
        MilitarySheet.tourFilter = "navy"
        show(nil); await wait(0.5); show(.military); await wait(1.4); await shoot("12b-navy")
        MilitarySheet.tourFilter = nil
        MenuSheet.tourWarRules = true
        show(.menu); await wait(1.4); await shoot("18b-war-rules")
        show(nil)
        MenuSheet.tourWarRules = false
        // The navy: a fleet's page (ships editable) when the world has fleets.
        if !(model.state?.fleets ?? []).isEmpty { show(.fleet(0)); await wait(1.4); await shoot("13b-fleet") }
        NationSheet.tourTab = .court
        show(nil); await wait(0.5); show(.nation(nation)); await wait(1.4); await shoot("11c-court")
        NationSheet.tourTab = .govern
        NationSheet.tourGovernSub = "decrees"
        show(nil); await wait(0.5); show(.nation(nation)); await wait(1.4); await shoot("11d-decrees")
        NationSheet.tourGovernSub = nil
        NationSheet.tourTab = .military
        show(nil); await wait(0.5); show(.nation(nation)); await wait(1.4); await shoot("11e-nation-military")
        NationSheet.tourTab = .diplomacy
        show(nil); await wait(0.5); show(.nation(nation)); await wait(1.4); await shoot("11f-nation-diplomacy")
        NationSheet.tourTab = nil
        show(nil); await wait(0.8)
        model.tourLandscape = true
        if let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first {
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight))
        }
        await wait(1.2); await shoot("30-landscape")
        show(.nation(nation)); await wait(1.6); await shoot("31-landscape-nation")
        show(nil); await wait(0.6)
        model.tourLandscape = false
        if let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first {
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait))
        }
        await wait(1.0)
        show(nil); await wait(1)
        await shootPilotCapitals(model)
        beginCloseupReport()
        if let tang = HistoricalScenarios.scenario(id: "sui_tang_618") {
            capturingScenario = true
            scenarioStage = -1
            scenarioWatchdog?.cancel()
            scenarioWatchdog = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 260_000_000_000)
                guard !Task.isCancelled, scenarioStage < 3 else { return }
                await finishTour(reason: "watchdog")
            }
            model.launchHistoricalScenario(tang)
            return
        }
        await finishTour(reason: "missing-sui-tang")
    }

    /// Pair the full chart with a close-up of its actual upper left corner.
    /// Only request the image once that corner is visibly inside a newer frame.
    @MainActor private static func captureScrollCorner(_ model: GameModel) async {
        cornerNoticeSource = "not-captured"
        let c = model.controller, world = model.worldID
        guard on, !finishingTour, !Task.isCancelled, c.replayCameraReturn == nil,
              c.display.scrollMount ?? c.display.darkEdges,
              let renderer = c.renderer?() else { return }
        let pose = MapCamera(centerX: 0, centerY: 0, scale: 12)
        let before = renderer.frameTime
        defer {
            if let pending = c.replayCameraReturn, pending.world == world, pending.camera == pose {
                c.replayCameraReturn = nil
            }
        }
        c.replayCameraReturn = (world, pose)
        let until = CACurrentMediaTime() + 2.4
        while CACurrentMediaTime() < until {
            await wait(0.10)
            guard !Task.isCancelled, !finishingTour, world == model.worldID, c.renderer?() === renderer else { return }
            let size = renderer.lastViewportSize
            let vp = (width: Double(size.width), height: Double(size.height))
            let camera = renderer.camera
            guard c.replayCameraReturn == nil, renderer.frameTime > before, abs(camera.scale - pose.scale) < 0.01,
                  min(vp.width, vp.height) > 0 else { continue }
            let corner = camera.toScreen(x: 0, y: 0, viewport: vp)
            let y = min(312, vp.height * 0.40)
            let x = min(y, vp.width * 0.40)
            guard abs(corner.x - x) < 1, abs(corner.y - y) < 1 else { continue }
            let recorded = lastMapHerald?.world == world ? lastMapHerald?.item : nil
            let bulletin = model.herald ?? recorded
            let preview = bulletin ?? GameModel.Herald(kind: .peace, text: "两国议和，边境将士撤回各自驻地",
                                                       nations: [], dateText: "巡览演示")
            scrollCornerPreview.herald = preview
            defer {
                if scrollCornerPreview.herald?.id == preview.id {
                    scrollCornerPreview.herald = nil
                    scrollCornerPreview.mounted = nil
                }
            }
            await wait(0.35)
            guard !Task.isCancelled, !finishingTour, world == model.worldID,
                  scrollCornerPreview.mounted == preview.id, c.renderer?() === renderer,
                  renderer.camera == camera, renderer.lastViewportSize == size else { return }
            if await requestShot("04g-scroll-corner", optional: true) {
                cornerNoticeSource = bulletin == nil ? "example" : "campaign"
            }
            return
        }
    }

    /// 只走长按的展示与取消路径。没有挂载实际菜单时不生成合格截图。
    @MainActor private static func captureQuickWheel(_ model: GameModel, water: Bool = false) async {
        let key = "quick.radialFirst"
        let original = UserDefaults.standard.object(forKey: key)
        UserDefaults.standard.set(true, forKey: key)
        defer { UserDefaults.standard.set(original, forKey: key) }
        let controller = model.controller
        let present = water ? controller.presentSeaWheelProbe : controller.presentWheelProbe
        guard present?() == true else { return }
        await wait(0.48)
        if controller.onLongPressDrag != nil { await shoot(water ? "04f-sea-wheel" : "04e-quick-wheel") }
        controller.wheelGesture(.cancelled, .zero)
        await wait(0.35)
    }

    @MainActor private static func waitReveal(_ model: GameModel, timeout: TimeInterval = 12) async {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline && model.controller.reveal < 1 {
            await wait(0.15)
        }
        await wait(1.6)
    }

    /// Simulator-only, paused material samples. Do not advance the game, edit
    /// the climate simulation or label these frames as naturally occurring storms.
    @MainActor private static func inspectCityWeather(_ model: GameModel, city: WorldMeta.City) async {
        guard on, scenarioStage == -1 else { return }
        let c = model.controller
        let before = c.weatherGPUZones
        let world = model.worldID
        for (name,kind) in [("55j-rain-fixture", Float(3)), ("55j-snow-fixture", Float(1))] {
            guard world == model.worldID, scenarioStage == -1 else { break }
            c.weatherGPUZones = [(x:city.x,y:city.y,radius:52,kind:kind)]
            c.weatherRevision &+= 1
            await wait(1.15)
            if world == model.worldID, scenarioStage == -1 { await shoot(name) }
        }
        if world == model.worldID {
            c.weatherGPUZones = before
            c.weatherRevision &+= 1
        }
    }

    /// Optional close-up tour of non-Chinese sculpted capitals in the generated multi-culture world.
    /// Prioritizes Phase 2/3 capitals (up to 5 distinct civilizations, including Slavic) and only shoots
    /// when the sculpted centerpiece was submitted cleanly on screen.
    @MainActor private static func shootPilotCapitals(_ model: GameModel) async {
        guard let map = model.map else { return }
        let c = model.controller
        let old = c.display
        defer { c.display = old }
        c.display.tabletop = true
        c.display.cityIcons = true
        c.display.mapDetail = true
        let slavicCultures: Set<String> = ["slavic", "russian", "polish"]
        let targets: [(String, StudyKind, Set<Int>)] = [
            ("slavic", .onionCathedral, [7]),
            ("japanese", .tenshu, [4]),
            ("korean", .geunjeongjeon, [15]),
            ("indian", .shikhara, [9]),
            ("southeast", .angkor, [13]),
            ("nordic", .nordicHall, [7]),
            ("steppe", .orduPalace, [8]),
            ("tibetan", .potala, [12]),
            ("inca", .andesSun, [10]),
            ("aztec", .teocalli, [11]),
            ("western", .cathedral, [1, 14]),
            ("islamic", .mosque, [5]),
            ("classical", .temple, [6])
        ]
        var captured = 0
        for (tag, kind, styles) in targets {
            guard !Task.isCancelled, captured < 5,
                  let nation = map.meta.nations.first(where: {
                      let isSlavic = slavicCultures.contains($0.culture.lowercased())
                      if kind == .onionCathedral {
                          guard isSlavic else { return false }
                      } else if kind == .nordicHall, isSlavic {
                          return false
                      }
                      return styles.contains(SettlementLayout.style(for: $0.culture)) && map.meta.cities.indices.contains($0.capital)
                  }) else { continue }
            let city = map.meta.cities[nation.capital]
            let point = SIMD2<Float>(city.x, city.y)
            c.display.palaceNight = false
            c.fly(x: Double(city.x), y: Double(city.y))
            await settleFlight(c, after: 1.1)
            if let current = c.cameraScale?(), current.scale > 0 { c.zoom(34 / current.scale) }
            c.face(-0.43)
            let settle = Date().addingTimeInterval(2.5)
            await wait(0.85)
            var ready = false
            while !Task.isCancelled, Date() < settle {
                if let renderer = c.renderer?(),
                   abs(renderer.camera.scale - 34) < 0.35,
                   renderer.camera.pitch > 0.02,
                   renderer.submittedStudy(kind, near: point) {
                    ready = true
                    break
                }
                await wait(0.12)
            }
            guard ready, !Task.isCancelled else { continue }
            _ = await requestShot("55p-capital-\(tag)-day", optional: true)
            c.display.palaceNight = true
            await wait(1.15)
            _ = await requestShot("55p-capital-\(tag)-night", optional: true)
            c.display.palaceNight = false
            captured += 1
        }
    }

    private static let tangStudies: [StudyKind] = [
        .foot, .heavyCavalry, .horseArcher, .westFoot, .islamicFoot,
        .samurai, .archer, .warElephant, .halberdier, .musketeer, .fieldCannon, .steppeIndianFoot,
        .junkWarship, .galleon, .merchantShip, .tank, .battleship, .wharf, .harborPier,
        .islamicBazaar, .classicalForum, .eastAsianKura
    ]
    private static let studies1931: [StudyKind] = [
        .rifleman, .armoredCar, .tank, .battleship, .steamTransport, .harborPier, .industrialStation
    ]
    @MainActor private static var lastAcknowledgedShot = ""
    @MainActor private static var closeupReport: [String: [String: Any]] = [:]
    @MainActor private static var harbourShorelineReceipt: [String: Any] = [:]

    @MainActor private static func beginCloseupReport() {
        let names = tangStudies.map { "55l-" + $0.name } + studies1931.map { "52f-" + $0.name } +
            ["55k-wenzhou", "55k-huzhou", "52a-shanghai", "52b-hong-kong", "52b-nanjing",
             "52c-summit", "52d-army", "52e-fleet"]
        closeupReport = Dictionary(uniqueKeysWithValues: names.map { ($0, ["status": "not-reached"]) })
        saveCloseupReport()
    }

    // Keep the existing opening-world evidence intact. Missing shots are data, never screenshot markers.
    @MainActor private static func saveCloseupReport(reason: String = "running") {
        let url = dir.appendingPathComponent("visual-review.json")
        do {
            guard var report = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any] else { return }
            report["closeups"] = ["stage": scenarioStage, "reason": reason,
                                   "lastAcknowledged": lastAcknowledgedShot, "targets": closeupReport] as [String: Any]
            if !harbourShorelineReceipt.isEmpty { report["harbourShoreline"] = harbourShorelineReceipt }
            try JSONSerialization.data(withJSONObject: report, options: [.sortedKeys, .prettyPrinted])
                .write(to: url, options: .atomic)
        } catch { print("ShotTour: could not append closeups: \(error)") }
    }

    private typealias Point = SIMD2<Float>
    private static func inspectionCamera(_ point: Point, heading: Double = -0.43) -> MapCamera {
        MapCamera(centerX: Double(point.x), centerY: Double(point.y), scale: 34)
            .oriented(heading: heading, pitch: MapCamera.tabletopPitch(at: 34))
    }

    /// Discover *candidates* from this paused world only. A prediction, a file in
    /// the app bundle or another town in the viewport is never evidence of a draw.
    private struct CloseupTargets {
        var models: [StudyKind: [Point]] = [:]
        var land: [Point] = []
        var water: [Point] = []
        var towns: [Int: SettlementLayout.Instance] = [:]
        var hasLayout = false
        var hasSprites = false

        @MainActor init(_ renderer: MapRenderer?) {
            guard let renderer else { return }
            let sprites = renderer.placedSprites()
            hasSprites = !sprites.isEmpty
            for entry in sprites where entry.x.isFinite && entry.y.isFinite {
                let a = entry.sprite, point = Point(entry.x, entry.y)
                let role = UnitArt.role(a.unit)
                let sailing = a.embarked || role == "Fleet" || role == "Transport"
                if !a.crossing && role != "Port" && role != "Merchant" && a.army > -100_000 {
                    if sailing { water.append(point) } else { land.append(point) }
                }
                guard !a.crossing else { continue }
                let nations = renderer.map.meta.nations
                let fallback = nations.indices.contains(a.nation) ? nations[a.nation].culture : ""
                let style = SettlementLayout.style(for: a.culture.isEmpty ? fallback : a.culture)
                let transport = a.embarked || a.unit == "Transport" || (a.unit == "Fleet" && a.passenger != nil)
                let key = FieldMiniatures.choose(style: style, era: renderer.activeEra,
                                                role: transport ? "Transport" : role, unit: a.unit, landing: false)
                if let kind = StudyKind.miniature(for: key, unit: a.unit, era: renderer.activeEra) {
                    models[kind, default: []].append(point)
                }
            }

            guard let layout = renderer.settlementLayout, let labels = renderer.metalLabels else { return }
            hasLayout = true
            var capitals: [Int: Bool] = [:]
            let cities = renderer.map.meta.cities
            for n in renderer.map.meta.nations where cities.indices.contains(n.capital) {
                capitals[n.capital] = renderer.openingStyles.indices.contains(cities[n.capital].province)
            }
            // Query each dry lot in its own small viewport. A single all-map query
            // silently drops all but 64 towns. Do not mutate the live renderer's cache.
            layout.forEachTownFootprint { index, center, _ in
                let candidates = layout.visible(camera: inspectionCamera(center), viewport: (80, 80),
                                                modern: labels.isModernEra, capitals: capitals, previous: [])
                guard let item = candidates.first(where: { $0.city == index }) else { return }
                towns[index] = item
                guard item.detailed else { return }
                if let bank = item.bank, bank.sea, !bank.lake,
                   SettlementArt.quay(item.shape, sea: true, lake: false, alternate: item.alternateQuay) == SettlementArt.coast {
                    models[.wharf, default: []].append(bank.point)
                }
                let plan = renderer.architecture.plan(city: index, era: renderer.activeEra, modern: item.shape == 2,
                    capital: item.shape == 3, waterfront: item.frontageDirection != nil, alternate: item.alternateWard,
                    small: !item.medium, grade: item.grade, mainStreet: item.mainStreet, shore: item.frontageKind)
                let district = renderer.precinctIndex[item.anchor] != nil && layout.firstCity[item.province] == index
                for model in [district ? nil : plan.centre, item.medium ? plan.ward : nil] {
                    if let model, let kind = StudyKind.building(slot: model * 2 + 1) {
                        models[kind, default: []].append(item.center)
                    }
                }
            }
        }
    }

    @MainActor private final class CloseupVisit {
        let controller: MapController
        let world: UUID
        let stage: Int
        var deadline: Date
        var hostUnavailable = false

        init(_ model: GameModel, seconds: Double) {
            controller = model.controller
            world = model.worldID
            stage = scenarioStage
            deadline = Date().addingTimeInterval(seconds)
        }

        var stopReason: String? {
            if Task.isCancelled { return "cancelled" }
            if controller.activeWorldID != world || scenarioStage != stage { return "world-changed" }
            if hostUnavailable { return "host-unavailable" }
            return Date() >= deadline ? "camera-budget" : nil
        }

        func capture(_ name: String, points: [Point], missing: String, kind: StudyKind? = nil,
                     submitted: @MainActor (MapRenderer, Point) -> Bool) async {
            var result: [String: Any] = ["stage": stage, "world": world.uuidString,
                                        "candidates": points.count, "attempts": 0]
            var status = stopReason ?? (controller.renderer?() == nil ? "renderer-unavailable" : missing)
            defer {
                if !finishingTour {
                    result["status"] = status
                    closeupReport[name] = result
                    saveCloseupReport()
                }
            }
            var tried = Set<Point>()
            for point in points where point.x.isFinite && point.y.isFinite {
                if let reason = stopReason { status = reason; return }
                guard let renderer = controller.renderer?() else { status = "renderer-unavailable"; return }
                if tried.count >= 3 { break }
                guard tried.insert(point).inserted else { continue }
                let before = renderer.frameTime
                result["attempts"] = tried.count
                result["point"] = [point.x, point.y]
                result["status"] = "waiting-for-frame"
                closeupReport[name] = result
                status = "camera-timeout"
                // Separate fly and zoom requests share one animation slot. Submit
                // one world-bound pose, then require a newer rendered frame.
                controller.replayCameraReturn = (world, inspectionCamera(point, heading: kind == nil ? 0 : -0.43))
                let settle = Date().addingTimeInterval(tried.count == 1 ? 2.4 : 1.25)
                while Date() < settle {
                    await wait(0.12)
                    if let reason = stopReason { status = reason; return }
                    guard controller.renderer?() === renderer else { status = "renderer-changed"; return }
                    let lens = renderer.camera
                    guard controller.replayCameraReturn == nil, renderer.frameTime > before,
                          abs(lens.scale - 34) < 0.25, lens.pitch > 0.02,
                          hypot(lens.centerX - Double(point.x), lens.centerY - Double(point.y)) < 0.65 else { continue }
                    status = "not-submitted"
                    if let kind, renderer.studies.drew(kind) { status = "not-at-target" }
                    guard submitted(renderer, point) else { continue }
                    result["camera"] = [lens.centerX, lens.centerY, lens.scale, lens.pitch]
                    result["status"] = "awaiting-host"
                    closeupReport[name] = result
                    let sent = Date()
                    let acknowledged = await requestShot(name, optional: true)
                    deadline.addTimeInterval(max(0, Date().timeIntervalSince(sent)))
                    if let reason = stopReason { status = reason; return }
                    status = acknowledged ? "acknowledged" : "host-unavailable"
                    hostUnavailable = !acknowledged
                    return
                }
            }
        }

        func studies(_ kinds: [StudyKind], prefix: String, in targets: CloseupTargets) async {
            for kind in kinds {
                let missing = kind.isMiniature
                    ? (targets.hasSprites ? "no-matching-unit" : "no-sprites")
                    : (targets.hasLayout ? "no-matching-site" : "layout-unavailable")
                await capture(prefix + kind.name, points: targets.models[kind] ?? [], missing: missing, kind: kind) {
                    $0.submittedStudy(kind, near: $1)
                }
            }
        }
    }

    /// A slow simulator can still be rendering the previous heading after the
    /// flight duration. Wait for the requested geometry without issuing a new flight.
    @MainActor private static func waitForCapitalView(_ controller: MapController,
                                                      at target: SIMD2<Float>, heading: Double) async -> Bool {
        let deadline = CACurrentMediaTime() + 4
        await wait(0.85)
        while !Task.isCancelled, !finishingTour, CACurrentMediaTime() < deadline {
            if let renderer = controller.renderer?(),
               renderer.metalLabels?.palaceCenter == target,
               renderer.camera.pitch > 0.02,
               abs(sin((renderer.camera.heading - heading) / 2)) < 0.016,
               renderer.submittedStudy(.gate, near: target),
               renderer.submittedStudy(.imperialHall, near: target) {
                return true
            }
            await wait(0.08)
        }
        return false
    }

    /// Visit an actual historical world. Only acknowledge a viewpoint when the renderer
    /// submitted the palace mesh at the requested capital, never a fallback city icon.
    @MainActor private static func runCapitalTour(_ model: GameModel) async {
        await waitReveal(model)
        model.pause(saving: false)
        let c = model.controller
        let old = c.display
        if let map = model.map,
           let nation = map.meta.nations.first(where: {
               $0.culture == "chinese" && map.meta.cities.indices.contains($0.capital)
           }) {
            let city = map.meta.cities[nation.capital]
            c.display.tabletop = true
            c.display.cityIcons = true
            c.display.mapDetail = true
            c.display.palaceNight = false
            c.fly(x: Double(city.x), y: Double(city.y))
            await wait(1.25)
            if let current = c.cameraScale?(), current.scale > 0 { c.zoom(12 / current.scale) }
            await wait(1.1)
            await shoot("55a-capital-gates")
            if let current = c.cameraScale?(), current.scale > 0 { c.zoom(34 / current.scale) }
            await wait(1.1)
            let angles: [(String, Double)] = [("south", 0), ("west", -.pi/2), ("north", .pi), ("east", .pi/2), ("day", -0.43)]
            let target = SIMD2<Float>(city.x, city.y)
            for (side, heading) in angles {
                guard !Task.isCancelled, !finishingTour else { return }
                c.face(heading)
                if await waitForCapitalView(c, at: target, heading: heading) {
                    await shoot("55b-capital-" + side)
                }
            }
            c.display.palaceNight = true
            await wait(1.35)
            await shoot("55c-capital-night")
            c.display.palaceNight = false
            await inspectCityWeather(model, city:city)
            if let sites = c.renderer?()?.settlementTourSites() {
                for (name, index) in [("55d-town", sites.town), ("55e-town-shore", sites.shore),
                                      ("55g-town-river", sites.river), ("55h-town-medium", sites.medium)] {
                    guard let index, map.meta.cities.indices.contains(index), scenarioStage == -1 else { continue }
                    c.display.palaceNight = false
                    let target = map.meta.cities[index]
                    c.fly(x: Double(target.x), y: Double(target.y))
                    await wait(1.25)
                    if let current = c.cameraScale?(), current.scale > 0 { c.zoom(34 / current.scale) }
                    await wait(1.1)
                    guard let item = c.renderer?()?.drawnSettlements.first(where: { $0.city == index }),
                          item.shape != 3, item.detailed, item.anchor == SIMD2(target.x,target.y) else { continue }
                    if index == sites.shore && item.bank?.sea != true { continue }
                    if index == sites.river && item.bank?.sea != false { continue }
                    if index == sites.medium && !item.medium { continue }
                    if index == sites.town && item.medium { continue }
                    await shoot(name)
                    if index == sites.shore {
                        c.display.palaceNight = true
                        await wait(1.35)
                        await shoot("55f-town-shore-night")
                    }
                }
            }
            guard scenarioStage == -1, !Task.isCancelled else { return }
            let visit = CloseupVisit(model, seconds: 48)
            let targets = CloseupTargets(c.renderer?())
            c.display.palaceNight = false
            for (place, name) in [("温州", "55k-wenzhou"), ("湖州", "55k-huzhou")] {
                let ids = map.meta.cities.indices.filter { map.meta.cities[$0].name == place }
                // displayOnly records a displaced wet anchor. A town already on
                // dry land must be inspected at its rendered centre as well.
                let candidates = ids.compactMap { targets.towns[$0] }.filter { $0.detailed && $0.shape != 3 }
                let missing = !targets.hasLayout ? "layout-unavailable" : (ids.isEmpty ? "city-absent" : "no-detailed-lot")
                await visit.capture(name, points: candidates.map(\.center), missing: missing) { renderer, point in
                    renderer.drawnSettlements.contains { item in
                        guard item.center == point, item.detailed, item.shape != 3,
                              let lot = candidates.first(where: { $0.city == item.city && $0.center == point }),
                              lot.displayOnly == item.displayOnly, lot.anchor == item.anchor,
                              map.meta.cities.indices.contains(item.city) else { return false }
                        let city = map.meta.cities[item.city]
                        return city.name == place && item.anchor == Point(city.x, city.y)
                    }
                }
            }
            await visit.studies(tangStudies, prefix: "55l-", in: targets)
            if scenarioStage == -1, let (a,b) = c.renderer?()?.settlementTourPair(),
               map.meta.cities.indices.contains(a), map.meta.cities.indices.contains(b) {
                let x = map.meta.cities[a], y = map.meta.cities[b]
                c.display.palaceNight = false
                if let lens = c.cameraScale?(), lens.scale > 0 { c.zoom(13 / lens.scale) }
                await wait(1.1)
                for (name, t) in [("55i-pair-first",0.25), ("55i-pair-middle",0.5), ("55i-pair-last",0.75)] {
                    let px = Double(x.x) * (1-t) + Double(y.x) * t
                    let py = Double(x.y) * (1-t) + Double(y.y) * t
                    c.fly(x: px, y: py)
                    await wait(1.25)
                    guard scenarioStage == -1, let renderer = c.renderer?(),
                          abs(renderer.camera.scale - 13) < 0.25,
                          hypot(renderer.camera.centerX-px,renderer.camera.centerY-py) < 1,
                          renderer.drawnSettlements.contains(where: { $0.city == a }),
                          renderer.drawnSettlements.contains(where: { $0.city == b }) else { continue }
                    await shoot(name)
                }
            }
            c.display = old
        }
        guard scenarioStage == -1 else { return }
        if let sc918 = HistoricalScenarios.scenario(id: "china_1931") {
            scenarioStage = 1
            model.launchHistoricalScenario(sc918)
        } else {
            await finishTour(reason: "missing-china-1931")
        }
    }

    /// Optional details of the paused 1931 world. A label or a position in the
    /// simulation cannot certify a model. Check the submitted mesh at the
    /// settled lens, then hold that view until simctl consumes its marker.
    @MainActor private static func inspect918Models(_ model: GameModel) async {
        let c = model.controller
        guard scenarioStage == 1, !Task.isCancelled else { return }
        let visit = CloseupVisit(model, seconds: 38)
        guard visit.stopReason == nil else { return }
        let old = c.display, prior = c.renderer?()?.camera
        defer {
            if c.activeWorldID == visit.world {
                c.display = old
                if let prior, prior.isValid { c.replayCameraReturn = (visit.world, prior) }
            }
        }
        c.display.tabletop = true
        c.display.cityIcons = true
        c.display.palaceNight = false
        c.display.mapDetail = true
        // A far view may not have requested the town layout or the ridge atlas yet.
        if let prior, prior.isValid {
            c.replayCameraReturn = (visit.world, inspectionCamera(Point(Float(prior.centerX), Float(prior.centerY))))
        }
        c.renderer?()?.prepareSettlementLayout()
        let readyBy = Date().addingTimeInterval(3)
        while visit.stopReason == nil, Date() < readyBy,
              c.renderer?()?.settlementLayout == nil || c.renderer?()?.metalLabels == nil { await wait(0.12) }
        guard visit.stopReason == nil else { return }
        let renderer = c.renderer?()
        let targets = CloseupTargets(renderer)
        let cities = model.map?.meta.cities ?? []
        let places: [(SettlementArchitecture.Place, String, StudyKind)] = [
            (.shanghai, "52a-shanghai", .dome), (.hongKong, "52b-hong-kong", .clockTower),
            (.nanjing, "52b-nanjing", .republicanHall)
        ]
        for (place, name, kind) in places {
            let ids = cities.indices.filter { SettlementArchitecture.Place(cities[$0].name) == place }
            let points = ids.compactMap { targets.towns[$0]?.center }
            let missing = !targets.hasLayout ? "layout-unavailable" : (ids.isEmpty ? "city-absent" : "no-visible-lot")
            await visit.capture(name, points: points, missing: missing, kind: kind) { current, point in
                guard current.submittedStudy(kind, near: point),
                      let site = current.drawnSettlements.first(where: { ids.contains($0.city) && $0.center == point }),
                      site.detailed, site.anchor == Point(cities[site.city].x, cities[site.city].y) else { return false }
                if place == .nanjing {
                    return current.activeCityBatches.contains { slot in
                        StudyKind.building(slot: slot) == kind && current.settlementBatches[slot].contains {
                            $0.scene.x == point.x && $0.scene.y == point.y
                        }
                    }
                }
                guard let expected = targets.towns[site.city] else { return false }
                return current.submittedLandmarkQuay(site, expected: expected, place: place)
            }
        }
        guard visit.stopReason == nil else { return }
        renderer?.prepareRidges()
        let ridgeDeadline = Date().addingTimeInterval(2.5)
        while visit.stopReason == nil, renderer?.ridgeBusy == true, Date() < ridgeDeadline {
            await wait(0.12)
        }
        guard visit.stopReason == nil else { return }
        let summit = renderer?.summitFocus()
        await visit.capture("52c-summit", points: [summit].compactMap { $0 }, missing: "no-summit") { current, _ in
            current.submittedSummit()
        }
        for water in [false, true] {
            let points = water ? targets.water : targets.land
            await visit.capture(water ? "52e-fleet" : "52d-army", points: points, missing: "no-matching-unit") { current, point in
                current.tourTarget = point
                return current.submittedFigures(water: water)
            }
        }
        await visit.studies(studies1931, prefix: "52f-", in: targets)
    }

    @MainActor private static func runScenario918Tour(_ model: GameModel, show: @escaping (Panel?) -> Void) async {
        await waitReveal(model)
        await shoot("50-scenario-918")
        model.play()
        await wait(8.0)
        model.pause(saving: false)
        await wait(1.0)
        await shoot("51-scenario-918-war")
        if let map = model.map {
            let focusCity = map.meta.cities.first(where: { $0.name.contains("沈阳") || $0.name.contains("奉天") })
                ?? map.meta.cities.first(where: { $0.name.contains("南京") })
                ?? map.meta.cities.first
            if let c = focusCity {
                model.controller.showPlace(x: Double(c.x), y: Double(c.y))
                await wait(1.6)
                await shoot("52-scenario-918-closeup")
            }
        }
        await inspect918Models(model)
        guard scenarioStage == 1, !Task.isCancelled else { return }
        show(.nation(0)); await wait(1.5); await shoot("53-scenario-918-nation")
        show(nil); await wait(0.5)
        if let scWW2 = HistoricalScenarios.scenario(id: "ww2_europe_1939") {
            scenarioStage = 2
            model.launchHistoricalScenario(scWW2)
            return
        }
        await finishTour(reason: "missing-ww2-europe")
    }

    @MainActor private static func runScenarioWW2Tour(_ model: GameModel, show: @escaping (Panel?) -> Void) async {
        await waitReveal(model)
        await shoot("54-scenario-ww2")
        show(nil); await wait(0.4)
        let c = model.controller, old = c.display
        if let map = model.map, let index = c.renderer?()?.settlementTourSites().shore,
           map.meta.cities.indices.contains(index), scenarioStage == 2 {
            let target = map.meta.cities[index]
            c.display.tabletop = true
            c.display.cityIcons = true
            c.display.palaceNight = false
            c.fly(x: Double(target.x), y: Double(target.y))
            await wait(1.25)
            if let lens = c.cameraScale?(), lens.scale > 0 { c.zoom(34 / lens.scale) }
            await wait(1.1)
            if scenarioStage == 2, let item = c.renderer?()?.drawnSettlements.first(where: { $0.city == index }),
               item.detailed, item.shape == 2, item.bank?.sea == true, item.bank?.lake == false,
               item.anchor == SIMD2(target.x,target.y) {
                harbourShorelineReceipt = [
                    "city": target.name,
                    "index": index,
                    "seaBank": item.bank?.sea ?? false,
                    "lake": item.bank?.lake ?? true,
                    "protectedRadius": Double(CombatLayerPolicy.harbourCornerProtectionRadius),
                    "verified": true
                ]
                await shoot("54a-modern-harbour")
            }
            c.display = old
        }
        await finishTour()
    }

    @MainActor private static func finishTour(reason: String = "completed") async {
        guard !finishingTour else { return }
        finishingTour = true
        saveCloseupReport(reason: reason)
        scenarioStage = 3
        capturingScenario = false
        if reason != "watchdog" { scenarioWatchdog?.cancel() }
        scenarioWatchdog = nil
        await wait(0.3)
        await shoot("done")
    }

    /// Run on the stable title screen, outside the scenario watchdog and
    /// GameView task that can be cancelled during a world transition.
    @MainActor static var drawnAtlasID: String?
    @MainActor private static func captureRegionalAtlases() async {
        guard on, !Task.isCancelled else { return }
        let targets = [
            ("sengoku_1560", "56a-atlas-japan"),
            ("ww2_europe_1939", "56b-atlas-europe"),
            ("modern_2025", "56c-atlas-world")
        ]
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = windows.first(where: { $0.activationState == .foregroundActive }) ?? windows.first,
              let base = scene.windows.first(where: \.isKeyWindow) ?? scene.windows.first else {
            await shoot("56-atlas-window-failed")
            return
        }
        let appearance = AppAppearanceMode(
            rawValue: UserDefaults.standard.string(forKey: AppAppearanceMode.storageKey) ?? ""
        ) ?? .obsidian
        for (id, name) in targets {
            guard !Task.isCancelled else { return }
            guard let scenario = HistoricalScenarios.scenario(id: id), scenario.usesRegionalCoastline else {
                await shoot(name + "-source-failed")
                continue
            }
            // Use the same sheet and Canvas as the live card. Never substitute
            // a thumbnail, a cached image, or a dismissing game window.
            drawnAtlasID = nil
            let page = HistoricalScenarioFullPreviewSheet(scenario: scenario, image: nil, onPlay: {})
                .background(MemorialPaper().ignoresSafeArea())
                .font(Theme.body)
                .environment(\.gameAppearance, appearance)
                .preferredColorScheme(appearance.colorScheme)
            let host = UIHostingController(rootView: page)
            let stage = UIWindow(windowScene: scene)
            stage.frame = scene.coordinateSpace.bounds
            stage.windowLevel = UIWindow.Level(rawValue: base.windowLevel.rawValue + 1)
            stage.rootViewController = host
            stage.isHidden = false
            defer {
                stage.isHidden = true
                stage.rootViewController = nil
                drawnAtlasID = nil
            }
            host.view.layoutIfNeeded()
            // A cold simulator can spend over 30 s in the first GPU
            // submission. Keep this exact window alive until the regional
            // labels and relief have really drawn. Never accept a placeholder.
            let until = CACurrentMediaTime() + 100
            while (drawnAtlasID != id || host.view.window !== stage) &&
                  CACurrentMediaTime() < until && !Task.isCancelled {
                await wait(0.12)
            }
            guard !Task.isCancelled else { return }
            guard drawnAtlasID == id, host.view.window === stage else {
                await shoot(name + "-draw-failed")
                continue
            }
            await wait(0.65)
            await shoot(name)
        }
    }

    @MainActor private static func checkWarRules(_ model: GameModel) async {
        let newWorld = (await model.worldRules())["damage"] ?? -1
        let changed = await model.setWorldRule("damage", 125)
        let live = (await model.worldRules())["damage"] ?? -1
        let reset = await model.setWorldRule("damage", 100)
        let restored = (await model.worldRules())["damage"] ?? -1
        let report = ["newWorld": newWorld, "live": changed == nil ? live : -1, "restored": reset == nil ? restored : -1]
        if let data = try? JSONEncoder().encode(report) {
            try? data.write(to: dir.appendingPathComponent("war-rule-settings.json"), options: .atomic)
        }
    }

    /// Feed chronicle events through the real queue while native play updates the opening map.
    @MainActor private static func checkEarlyHeralds(_ model: GameModel) async {
        guard let startDay = model.state?.day else { return }
        let houseText = "巡览世家篡位", marriageText = "巡览两国联姻"
        let heralds = model.controller.play.showHeralds
        let pauseOnNews = model.controller.play.pauseOnNews
        model.dismissHerald()
        model.controller.play.showHeralds = true
        model.controller.play.pauseOnNews = false
        defer {
            heldHeraldText = nil
            model.pause(saving: false)
            model.dismissHerald()
            model.controller.play.showHeralds = heralds
            model.controller.play.pauseOnNews = pauseOnNews
        }
        model.play()
        func announce(_ text: String) -> Bool {
            guard let current = model.state, let bytes = try? JSONEncoder().encode(current),
                  var snapshot = (try? JSONSerialization.jsonObject(with: bytes)) as? [String: Any],
                  var events = snapshot["events"] as? [[String: Any]] else { return false }
            events.append(["day": current.day, "text": text, "kind": "politics"])
            snapshot["events"] = events
            guard let data = try? JSONSerialization.data(withJSONObject: snapshot),
                  let state = try? JSONDecoder().decode(GameState.self, from: data) else { return false }
            model.apply(state)
            return true
        }
        heldHeraldText = houseText
        guard announce(houseText) else { return }
        await wait(0.5)
        guard model.playing, let house = model.herald, house.kind == .house, house.text == houseText else { return }
        await shoot("41e-herald-house")
        guard model.herald?.id == house.id else { return }
        model.dismissHerald()
        heldHeraldText = marriageText
        guard announce(marriageText) else { return }
        await wait(0.2)
        guard let wedding = model.herald, wedding.kind == .marriage, wedding.text == marriageText,
              announce("巡览朝廷政变") else { return }
        await wait(0.5)
        // The cancelled first banner must not leave two consumers draining the same queue.
        guard model.playing, model.herald?.id == wedding.id, (model.state?.day ?? startDay) > startDay else { return }
        await shoot("41f-herald-marriage")
    }

    /// Real controls and the real Swift engine: fast pause/resume, then queued single steps.
    /// Check every installed reply, and finish only when the paused display matches the engine.
    @MainActor private static func checkAdvanceOwnership(_ model: GameModel) async {
        let traceURL = dir.appendingPathComponent("tour-trace.log")
        var traceLines = [String]()
        func trace(_ msg: String) {
            traceLines.append(String(format: "%.3f %@", Date().timeIntervalSinceReferenceDate, msg))
            try? traceLines.joined(separator: "\n").data(using: .utf8)?.write(to: traceURL, options: .atomic)
        }
        let startDay = model.state?.day ?? 0
        trace("enter startDay=\(startDay) mem=\(CrashBreadcrumb.currentMemoryMB)MB")
        var days = [Int](), backwards = 0, previous = startDay, controls = 0
        model.onAdvanceApplied = { day in
            if day < previous { backwards += 1 }
            previous = day; days.append(day)
        }
        defer { model.onAdvanceApplied = nil }
        if let world = await model.native.save() {
            try? world.write(to: dir.appendingPathComponent("ci-control-world.lgj"), options: .atomic)
        }
        trace("saved-world mem=\(CrashBreadcrumb.currentMemoryMB)MB")
        if let tuning = CloudConfig.shared.tuningData {
            try? tuning.write(to: dir.appendingPathComponent("ci-control-tuning.json"), options: .atomic)
        }
        for iter in 0..<10 {
            trace("loop-\(iter)-play day=\(model.state?.day ?? -1)")
            model.play(); await wait(0.035)
            model.pause(saving: false); model.stepOnce(); model.stepOnce()
            await wait(0.015)
            model.play(); await wait(0.035)
            model.pause(saving: false)
            controls += 6
        }
        trace("loop-done day=\(model.state?.day ?? -1)")
        // These three synchronous controls deterministically cancel play before it can await the
        // queued single step. Its real reply must still reach the paused display.
        let beforeManual = await model.native.localDayForTour() ?? -1
        model.stepOnce(); model.play(); model.pause(saving: false)
        controls += 3
        let manualDeadline = Date().addingTimeInterval(15)
        var manualDrain = false
        while Date() < manualDeadline, !manualDrain {
            await wait(0.15)
            if let day = await model.native.localDayForTour() {
                manualDrain = day > beforeManual && model.state?.day == day
            }
        }
        model.play(); await wait(2); model.pause(saving: false)
        controls += 2
        var authoritative = -1, stable = 0
        let deadline = Date().addingTimeInterval(15)
        while Date() < deadline, stable < 3 {
            await wait(0.15)
            if let day = await model.native.localDayForTour() {
                let matching = model.state?.day == day
                stable = matching && authoritative == day ? stable + 1 : 0
                authoritative = day
            }
        }
        let endDay = model.state?.day ?? -1
        let passed = manualDrain && backwards == 0 && endDay > startDay && stable >= 3 && endDay == authoritative
        let report: [String: Any] = ["version": 2, "passed": passed, "controls": controls, "samples": days.count,
                                     "startDay": startDay, "endDay": endDay, "authoritativeDay": authoritative,
                                     "backwards": backwards, "manualDrain": manualDrain]
        if let data = try? JSONSerialization.data(withJSONObject: report, options: .sortedKeys) {
            try? data.write(to: dir.appendingPathComponent("advance-ownership.json"), options: .atomic)
        }
        await shoot("09-pause-resume")
    }

    private static func worldFingerprint(_ archive: Data?) -> (archive: String, content: String) {
        guard let archive else { return ("", "") }
        let digest = SHA256.hash(data: archive).map { String(format: "%02x", $0) }.joined()
        // The archive digest includes the save time. Compare gameplay content separately.
        guard SaveFormatV4.isLGC4(archive), let decoded = try? SaveFormatV4.decode(archive) else { return (digest, digest) }
        var hash = SHA256()
        hash.update(data: Data(decoded.header.staticsHash.utf8))
        hash.update(data: decoded.dynamicPayload)
        return (digest, hash.finalize().map { String(format: "%02x", $0) }.joined())
    }

    /// Keep one world frozen across all panel measurements. Saving is outside the measured window;
    /// the before/after bytes ensure a background tail or an inspection query did not change it.
    @MainActor private static func profilePausedPanels(_ model: GameModel, show: (Panel?) -> Void,
                                                       phase: String, supplement: Bool = false) async {
        let deadline = Date().addingTimeInterval(15)
        var stable = 0, day = -1
        while Date() < deadline, stable < 3 {
            await wait(0.15)
            let current = await model.native.localDayForTour() ?? -1
            stable = current >= 0 && current == day && model.state?.day == current ? stable + 1 : 0
            day = current
        }
        let frozenKey = model.panelSnapshotKey(tab: "tour")
        let before = await model.native.save()
        if let before {
            let filename = supplement ? "ci-panel-after-play.lgj" : "ci-panel-world.lgj"
            try? before.write(to: dir.appendingPathComponent(filename), options: .atomic)
        }
        let liveArmy = model.state?.armies.firstIndex { $0.troops > 0 && $0.status != "destroyed" }
        let nation = supplement ? (model.state?.nations.firstIndex { $0.alive } ?? 0) : 0
        let scenes: [(String, Panel)] = [("nation", .nation(nation)), ("province", .province(0)),
                                         ("army", .army(liveArmy ?? 0)), ("ranking", .statistics),
                                         ("nations", .nations), ("military", .military),
                                         ("diplomacy", .diplomacy), ("chronicle", .chronicle),
                                         ("menu", .menu), ("edicts", .edicts), ("editor", .editor)]
        var rows = [[String: Any]]()
        let meter = HitchMeter()
        for (name, panel) in scenes {
            if supplement && !["nation", "army", "nations", "military", "menu", "editor"].contains(name) { continue }
            if name == "army", liveArmy == nil { continue }
            meter.start()
            // Prime the display link before the first open so its first callback cannot
            // swallow the entire cold hitch. Measure the same link across all cycles.
            await wait(0.15)
            var starts = [Int](), closes = [Int]()
            var firstInteractiveMs = [Double]()
            var dataFreshnessOK = stable >= 3 && frozenKey.day == day
            for _ in 0..<3 {
                let openingKey = model.panelSnapshotKey(tab: "tour")
                let pausedAtOpen = !model.playing && model.state?.day == day
                starts.append(meter.count)
                meter.beginOpening()
                show(panel)
                await wait(0.8)
                let elapsed = meter.endOpening()
                firstInteractiveMs.append(elapsed ?? -1)
                let openMatches = openingKey == frozenKey && model.panelSnapshotKey(tab: "tour") == frozenKey
                let pausedWhileOpen = !model.playing && model.state?.day == day
                closes.append(meter.count)
                show(nil)
                await wait(0.5)
                let reportedDay = await model.native.localDayForTour()
                let matches = openMatches && model.panelSnapshotKey(tab: "tour") == frozenKey
                let freshness = StatisticsRead.OpeningBudget.CycleFreshness(
                    expectedDay: day, reportedDay: reportedDay,
                    worldMatches: matches && pausedAtOpen && pausedWhileOpen && !model.playing && model.state?.day == day,
                    interactiveOnOpeningFrame: elapsed != nil)
                dataFreshnessOK = dataFreshnessOK && reportedDay != nil && freshness.isValid
            }
            meter.finish()
            let ends = Array(starts.dropFirst()) + [meter.count]
            var row = meter.summary(from: starts[0], to: meter.count).mapValues { $0 as Any }
            row["perCycle"] = zip(starts, ends).map { meter.summary(from: $0.0, to: $0.1) }
            row["open"] = zip(starts, closes).map { meter.summary(from: $0.0, to: $0.1) }
            row["close"] = zip(closes, ends).map { meter.summary(from: $0.0, to: $0.1) }
            // The display-link measures main-thread callbacks. An occluded map
            // intentionally stops drawing and cannot measure the sheet's presentation.
            row["callbackOpen"] = zip(starts, closes).map { meter.pacing(from: $0.0, to: $0.1) }
            row["callbackClose"] = zip(closes, ends).map { meter.pacing(from: $0.0, to: $0.1) }
            row["thermalEnd"] = ProcessInfo.processInfo.thermalState.rawValue
            row["scene"] = name
            row["cycles"] = 3
            row["firstInteractiveMs"] = firstInteractiveMs
            row["dataFreshnessOK"] = dataFreshnessOK
            rows.append(row)
        }
        let after = await model.native.save()
        let engineDay = await model.native.localDayForTour() ?? -1
        // v38.6.2：SaveFormatV4（LGC4）文件头包含真实落盘毫秒时间戳 savedAtUnixMs，
        // 校验冻结世界时比对确定性世界负载（staticsHash / day / dynamicPayload / staticsPayload），消除墙钟差异误报。
        let sameWorld: Bool = {
            guard let b = before, let a = after else { return false }
            if b == a { return true }
            if SaveFormatV4.isLGC4(b), SaveFormatV4.isLGC4(a),
               let db = try? SaveFormatV4.decode(b), let da = try? SaveFormatV4.decode(a) {
                return db.header.day == da.header.day
                    && db.header.staticsHash == da.header.staticsHash
                    && db.dynamicPayload == da.dynamicPayload
                    && db.staticsPayload == da.staticsPayload
            }
            return false
        }()
        let frozen = stable >= 3 && !model.playing && day == engineDay && model.state?.day == day && sameWorld
        let (digest, stateDigest) = worldFingerprint(before)
        let report: [String: Any] = ["version": 2, "phase": phase, "frozen": frozen, "day": day, "endDay": engineDay,
                                     "contentSHA256": stateDigest, "armies": model.state?.armies.count ?? 0,
                                     "worldSHA256": digest, "panels": rows]
        let url = dir.appendingPathComponent("panel-profile.json")
        var combined = report
        if supplement {
            guard let data = try? Data(contentsOf: url),
                  let opening = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
            combined = opening
            combined["afterPlay"] = report
            combined["extendedPanelChecks"] = true
        }
        if let data = try? JSONSerialization.data(withJSONObject: combined, options: .sortedKeys) {
            try? data.write(to: url, options: .atomic)
        }
    }

    /// 国色分明: the smallest colour difference (CIELAB ΔE) between a state and the four states whose
    /// capitals are nearest, and a close-up where the capitals stand densest.
    @MainActor private static func checkColors(_ model: GameModel) async {
        guard let map = model.map else { return }
        let seats: [(nation: Int, x: Double, y: Double, color: String)] = map.meta.nations.enumerated().compactMap { i, n in
            guard map.meta.cities.indices.contains(n.capital) else { return nil }
            let c = map.meta.cities[n.capital]
            return (i, Double(c.x), Double(c.y), n.color)
        }
        var least = 999.0, pair = "", densest: (x: Double, y: Double, spread: Double)?
        for a in seats {
            let near = seats.filter { $0.nation != a.nation }.sorted { hypot($0.x - a.x, $0.y - a.y) < hypot($1.x - a.x, $1.y - a.y) }.prefix(4)
            for b in near {
                let d = NationColors.difference(a.color, b.color)
                if d < least { least = d; pair = "\(a.color) \(b.color)" }
            }
            let spread = near.reduce(0) { $0 + hypot($1.x - a.x, $1.y - a.y) }
            if near.count == 4, densest == nil || spread < densest!.spread { densest = (a.x, a.y, spread) }
        }
        // 同步核对真实陆地接壤国最小色差（基于地图格子邻边，确保紧贴国界的相邻列国绝不撞色）
        var borderPairs = Set<Int>()
        for e in map.edges where e.a >= 0 && e.b >= 0 {
            let ca = Int(e.a), cb = Int(e.b)
            guard map.isLand(ca), map.isLand(cb) else { continue }
            let pa = Int(map.province[ca]), pb = Int(map.province[cb])
            guard pa >= 0, pb >= 0, pa < map.meta.provinces.count, pb < map.meta.provinces.count else { continue }
            let na = map.meta.provinces[pa].nation, nb = map.meta.provinces[pb].nation
            if na >= 0, nb >= 0, na != nb, na < map.meta.nations.count, nb < map.meta.nations.count {
                let lo = min(na, nb), hi = max(na, nb)
                borderPairs.insert(lo * 10_000 + hi)
            }
        }
        var borderLeast = 999.0, borderClosest = ""
        for code in borderPairs {
            let na = code / 10_000, nb = code % 10_000
            let ca = map.meta.nations[na].color, cb = map.meta.nations[nb].color
            let d = NationColors.difference(ca, cb)
            if d < borderLeast { borderLeast = d; borderClosest = "\(ca) \(cb)" }
        }
        let report: [String: Any] = [
            "version": 1,
            "states": seats.count,
            "leastDifference": least,
            "closestPair": pair,
            "borderPairs": borderPairs.count,
            "borderLeastDifference": borderPairs.isEmpty ? least : borderLeast,
            "borderClosestPair": borderClosest,
            "passed": seats.count >= 2 && least >= 15 && (borderPairs.isEmpty || borderLeast >= 20)
        ]
        if let data = try? JSONSerialization.data(withJSONObject: report, options: .sortedKeys) {
            try? data.write(to: dir.appendingPathComponent("color-contrast.json"), options: .atomic)
        }
        if let d = densest {
            model.controller.fly(x: d.x, y: d.y)
            await wait(2.2); await shoot("03b-colors-dense")
            model.controller.resetRequest = UUID(); await settleFlight(model.controller, after: 0.9)
        }
    }

    /// 校验全部国名锚点是否稳居本国领土内部、且倾角端正（≤ 15°）。
    @MainActor private static func checkNamePlacement(_ model: GameModel) async {
        guard let map = model.map else { return }
        let picker = CellPicker(map: map)
        var total = 0, inside = 0, horizontalCount = 0
        var maxAngleDeg = 0.0
        for box in map.meta.labels {
            guard box.nation >= 0, box.nation < map.meta.nations.count else { continue }
            total += 1
            let deg = abs(Double(box.angle ?? 0)) * 180.0 / .pi
            if deg > maxAngleDeg { maxAngleDeg = deg }
            if deg < 0.5 { horizontalCount += 1 }
            if let cell = picker.cell(atX: box.x, y: box.y), map.isLand(cell) {
                let prov = Int(map.province[cell])
                if prov >= 0, prov < map.meta.provinces.count, map.meta.provinces[prov].nation == box.nation {
                    inside += 1
                }
            }
        }
        let ratio = total > 0 ? Double(inside) / Double(total) : 0.0
        let passed = total >= 2 && ratio >= 0.85 && maxAngleDeg <= 15.5
        let report: [String: Any] = [
            "version": 1,
            "total": total,
            "inside": inside,
            "insideRatio": ratio,
            "horizontalCount": horizontalCount,
            "maxAngleDeg": maxAngleDeg,
            "passed": passed
        ]
        if let data = try? JSONSerialization.data(withJSONObject: report, options: .sortedKeys) {
            try? data.write(to: dir.appendingPathComponent("name-placement.json"), options: .atomic)
        }
    }

    @MainActor private static var fieldReport: [String: Any] = [:]

    /// Inspect the actual opening winter before the war starts. A late-season
    /// paused world must never be presented as January by changing only its tint.
    @MainActor private static func captureWinterGround(_ model: GameModel) async {
        fieldReport = [:]
        guard !model.playing, let map = model.map, let day = model.state?.day,
              WorldSeason.of(month: model.hudClock.month) == .winter else { return }
        let c = model.controller
        let oldMode = model.mapView
        model.mapView = .terrain
        await wait(0.5)
        if let current = c.cameraScale?(), current.scale > 0 { c.zoom(11 / current.scale) }
        await settleFlight(c, after: 1.1)
        let deadline = CACurrentMediaTime() + 12
        while c.renderer?()?.cultivatedGround == nil && CACurrentMediaTime() < deadline && !Task.isCancelled {
            await wait(0.15)
        }
        if let renderer = c.renderer?(), renderer.cultivatedGround != nil, renderer.wantsTerrainCover {
            let plots = renderer.landscapePlots
            var selected: SIMD2<Float>?
            var weight: Float = -1
            for site in plots.fields {
                let center = SIMD2(site.x,site.y)
                guard plots.supports[center] == nil else { continue }
                let interior = site.x > 0.13 * map.width && site.x < 0.87 * map.width &&
                               site.y > 0.18 * map.height && site.y < 0.82 * map.height
                let preference: Float = plots.fieldIntakes[center] != nil ? 20 : 0
                let score = preference + site.z + (interior ? 4 : 0)
                if score > weight { selected = center; weight = score }
            }
            if let center = selected {
                c.fly(x: Double(center.x), y: Double(center.y))
                await settleFlight(c, after: 1.15)
                var scales: [Double] = []
                let frames: [(String, Double)] = [("20h-field-far", 4), ("20i-field-mid", 11), ("20j-field-winter", 34)]
                for (name, scale) in frames {
                    guard !Task.isCancelled, model.state?.day == day, let current = c.cameraScale?(), current.scale > 0 else { break }
                    c.zoom(scale / current.scale)
                    await settleFlight(c, after: 1.15)
                    scales.append(renderer.camera.scale)
                    await shoot(name)
                }
                fieldReport = ["day": day, "month": model.hudClock.month, "scales": scales,
                               "site": [center.x, center.y], "irrigated": plots.fieldIntakes[center] != nil]
            }
        }
        model.mapView = oldMode
        c.resetRequest = UUID()
        await settleFlight(c, after: 1.1)
    }

    /// 隆冬政区色块可读性实拍：固定隆冬节气相位（0.0），确认冬季薄霜光影不淹没列国国色。
    @MainActor private static func shootWinterReadability(_ model: GameModel) async {
        let prev = model.controller.seasonPhase
        model.controller.seasonPhase = 0.0
        model.controller.flushSync()
        await wait(0.8)
        await shoot("03c-season-winter")
        model.controller.seasonPhase = prev
        model.controller.flushSync()
        await wait(0.3)
    }

    /// 连续帧对比: samples the state names of every displayed frame (MapLabelsView.nameFrame).
    @MainActor final class NameWatch: NSObject {
        private let controller: MapController
        private var link: CADisplayLink?, frame = 0, blinks = 0, seen = Set<String>()
        private(set) var perNameBlinks = [String: Int]()
        /// Per name: whether it was fully drawn in the last frame, and the frame it last dipped at.
        private var full = [String: Bool](), dipped = [String: Int]()
        init(_ controller: MapController) { self.controller = controller }
        func start() { let l = CADisplayLink(target: self, selector: #selector(tick(_:))); l.add(to: .main, forMode: .common); link = l }
        @objc private func tick(_ l: CADisplayLink) {
            guard let shown = controller.nameFrame?() else { return }
            frame += 1
            var now = [String: Bool]()
            for (key, opacity) in shown {
                let text = String(key.split(separator: "#").first ?? "")
                now[text] = (now[text] ?? false) || opacity >= 0.98
            }
            for text in seen.union(now.keys) {
                let was = full[text] ?? false, isFull = now[text] ?? false
                if was && !isFull { dipped[text] = frame }
                if !was && isFull, let d = dipped[text], frame - d <= 45 {
                    blinks += 1
                    perNameBlinks[text, default: 0] += 1
                }
                full[text] = isFull
            }
            seen.formUnion(now.keys)
        }
        func stop() -> [String: Int] {
            link?.invalidate(); link = nil
            for text in seen where perNameBlinks[text] == nil { perNameBlinks[text] = 0 }
            return ["frames": frame, "names": seen.count, "blinks": blinks]
        }
    }
    /// Main-thread frame gaps on the display link: average, 95th percentile, worst, and how many over
    /// 50 ms (a visible hitch).
    /// Stop accepting new frames before draining. Late work remains attached
    /// to its original capture, never the next camera or wash experiment.
    @MainActor static func drain(_ probe: MapRenderer.FrameProbe) async {
        let deadline = CACurrentMediaTime() + 0.5
        while probe.pendingAcquisitions + probe.pendingGPU + probe.pendingPresentation > 0,
              CACurrentMediaTime() < deadline, !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 8_000_000)
        }
    }

    @MainActor static func renderReport(_ probe: MapRenderer.FrameProbe) -> [String: Any] {
        func distribution(_ values: [Double]) -> [String: Any] {
            FramePacingReport.stats(intervals: values, refreshHz: 0)
        }
        func presentation(_ intervals: [Double]) -> [String: Any] {
            FramePacingReport.stats(intervals: intervals, refreshHz: probe.screenHz)
        }
        // Stages overlap. Do not sum their percentiles. Preserve missing device
        // samples as null, including simulators without a presented timestamp.
        return [
            "drawableWaitMs": distribution(probe.drawableWait),
            "gateMs": distribution(probe.gateMs), "workerQueueMs": distribution(probe.workerQueueMs),
            "commandBufferMs": distribution(probe.commandBufferMs), "nextDrawableMs": distribution(probe.nextDrawableMs),
            "resumeMs": distribution(probe.resumeMs), "combinedRequests": probe.combinedRequests,
            "pendingAcquisitions": probe.pendingAcquisitions, "pendingGPU": probe.pendingGPU,
            "pendingPresentation": probe.pendingPresentation,
            "asyncCommitted": probe.asyncCommitted, "syncCommitted": probe.syncCommitted,
            "attachmentFallbacks": probe.attachmentFallbacks,
            "reliefInLand": probe.reliefInLand, "reliefOverlay": probe.reliefOverlay,
            "lightGrainFrames": probe.lightGrainFrames,
            "seasonalFrames": probe.seasonalFrames, "localWeatherFrames": probe.localWeatherFrames,
            "presentationMoving": presentation(probe.slices.movingMs),
            "presentationStill": presentation(probe.slices.stillMs),
            "presentationTransition": distribution(probe.slices.transitionMs),
            "presentationInterrupted": distribution(probe.slices.interruptedMs),
            "suspensions": probe.segment,
            "cpuDrawToEncodeEndMs": distribution(probe.cpuDraw),
            "encodeMs": distribution(probe.encode), "gpuMs": distribution(probe.gpu),
            "encodeEndToPresentMs": distribution(probe.encodeEndToPresent),
            "gestureToPresentMs": distribution(probe.gestureToPresent),
            "presentation": FramePacingReport.stats(intervals: probe.presented, refreshHz: probe.screenHz),
            // Retain only actual Metal presentations for paired device runs.
            // A simulator or an occluded map may legitimately have none.
            "presentationIntervalsMs": probe.presented.filter { $0.isFinite && $0 > 0 },
            "saturated": probe.saturated, "interactionDeferrals": probe.interactionDeferrals,
            "missingDrawable": probe.missingDrawable,
            "unorderedPresentations": probe.unordered, "thermalEnd": ProcessInfo.processInfo.thermalState.rawValue,
            "lowPowerMode": ProcessInfo.processInfo.isLowPowerModeEnabled
        ]
    }

    @MainActor final class HitchMeter: NSObject {
        private var link: CADisplayLink?, last: CFTimeInterval = 0, gaps: [Double] = []
        func start() {
            gaps = []; last = 0
            let l = CADisplayLink(target: self, selector: #selector(tick(_:))); l.add(to: .main, forMode: .common); link = l
        }
        private var openingStart: CFTimeInterval?
        private var openingElapsed: Double?
        func beginOpening() {
            openingElapsed = nil
            openingStart = CACurrentMediaTime()
        }
        func endOpening() -> Double? {
            openingStart = nil
            return openingElapsed
        }
        @objc private func tick(_ link: CADisplayLink) {
            if let start = openingStart {
                openingElapsed = (CACurrentMediaTime() - start) * 1000
                openingStart = nil
            }
            if last > 0 { gaps.append((link.timestamp - last) * 1000) }
            last = link.timestamp
        }
        func pacing(from start: Int, to end: Int) -> [String: Any] {
            // The callback cadence may be selected by iOS. Do not assign
            // presentation deadlines or a tenfold score to these samples.
            FramePacingReport.stats(intervals: Array(gaps[start..<end]), refreshHz: 0)
        }
        var count: Int { gaps.count }
        func finish() { link?.invalidate(); link = nil }
        func measure() -> [String: Double] {
            finish()
            return summary(from: 0, to: count)
        }
        func summary(from start: Int, to end: Int) -> [String: Double] {
            let s = gaps[start..<end].sorted()
            guard let worst = s.last else { return ["samples": 0] }
            let p95 = s[(s.count * 95 - 1) / 100], p99 = s[(s.count * 99 - 1) / 100], avg = s.reduce(0, +) / Double(s.count)
            return ["samples": Double(s.count), "averageMs": avg, "p95Ms": p95, "p99Ms": p99, "maxMs": worst,
                    "hitches": Double(s.filter { $0 > 50 }.count)]
        }
        func stop() -> String {
            let m = measure()
            guard let avg = m["averageMs"], let p95 = m["p95Ms"], let worst = m["maxMs"], let hitches = m["hitches"] else { return "none" }
            return String(format: "avg%.0fms-p95_%.0fms-max%.0fms-hitches%d", avg, p95, worst, Int(hitches))
        }
    }
    @MainActor private static func shootRulerTraits(_ model: GameModel, nation: Int, show: (Panel?) -> Void) async {
        guard let info = await model.nationInfo(nation) else { return }
        let ruler = info.people?.first { $0.role == "君主" } ?? info.people?.first
        guard let ruler, ruler.key >= 0 else { return }
        var traits = ["船舶大师", "改革家"]
        for name in ruler.traits where !traits.contains(name) && traits.count < 4 { traits.append(name) }
        let skills = ruler.skills.count == 4 ? ruler.skills : [50.0, 50, 50, 50]
        _ = await model.editPerson(ruler.key, skills: skills, traits: traits)
        show(.people(nation))
        await wait(1.8)
        await shoot("11b-nation-traits")
    }
}
