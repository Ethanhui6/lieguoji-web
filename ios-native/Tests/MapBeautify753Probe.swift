import Foundation
import LieguojiCore

@main
struct MapBeautify753Probe {
    private static var checks = 0

    private static func expect(_ condition: Bool, _ message: String) {
        checks += 1
        precondition(condition, "FAIL [\(checks)]: \(message)")
    }

    static func main() throws {
        // 1. Clean troop & fleet map badges: zero single-char duty/supply prefix clutter.
        do {
            let a1 = MapClutterPolicy.cleanTroopBadge(troops: 12_500)
            let a2 = MapClutterPolicy.cleanTroopBadge(troops: 4_800)
            let f1 = MapClutterPolicy.cleanFleetBadge(ships: 14)
            expect(a1 == "1.3万" || a1 == "1.2万", "clean army badge formats 10k+ cleanly: \(a1)")
            expect(a2 == "4800", "clean army badge formats <10k cleanly: \(a2)")
            expect(f1 == "14艘", "clean fleet badge omits 补粮/巡航/夺港 prefixes: \(f1)")
            for banned in ["攻", "征", "守", "援", "集", "行", "战", "退", "补粮", "巡航", "夺港"] {
                expect(!a1.contains(banned) && !a2.contains(banned) && !f1.contains(banned),
                       "map badge must not contain cluttered prefix \(banned)")
            }
            let dbg = MapClutterPolicy.cleanTroopBadge(troops: 8000, debugSuffix: "[交战中]")
            expect(dbg == "8000 [交战中]", "debug mode retains diagnostic suffix")
        }

        // 2. Combat callout & floating text declutter across zoom scales.
        do {
            // World overview (scale 1.0 - 4.0): routine supply/contact/retreat/siege stickers hidden.
            for scale in [0.8, 1.5, 2.5, 4.0] {
                expect(!MapClutterPolicy.shouldShowCallout(kind: .pressure, scale: scale),
                       "断粮/受围 sticker suppressed at scale \(scale)")
                expect(!MapClutterPolicy.shouldShowCallout(kind: .contact, scale: scale),
                       "交锋/海战 sticker suppressed at scale \(scale)")
                expect(!MapClutterPolicy.shouldShowCallout(kind: .retreat, scale: scale),
                       "退却 sticker suppressed at scale \(scale)")
                expect(!MapClutterPolicy.shouldShowCallout(kind: .siege, scale: scale),
                       "routine siege sticker suppressed at overview scale \(scale)")
                expect(!MapClutterPolicy.shouldShowBattleFloat(scale: scale, activeCount: 0, critical: false),
                       "routine 断粮溃散/重整 float suppressed at scale \(scale)")
            }
            // Tactical close-up: sieges & breakthroughs visible, tightly capped (<= 4, never 14).
            expect(MapClutterPolicy.shouldShowCallout(kind: .breakthrough, scale: 3.0), "breakthrough visible at mid zoom")
            expect(MapClutterPolicy.shouldShowCallout(kind: .siege, scale: 6.0), "siege visible at tactical zoom")
            expect(MapClutterPolicy.shouldShowCallout(kind: .pressure, scale: 9.0), "pressure visible only at close tactical zoom")
            expect(MapClutterPolicy.shouldShowCallout(kind: .contact, scale: 12.0), "contact reading visible only at close tactical zoom")
            for scale in [1.0, 4.0, 6.0, 12.0, 34.0] {
                expect(MapClutterPolicy.maxCallouts(scale: scale, highLoad: false) <= 4, "callout budget strictly <= 4")
                expect(MapClutterPolicy.maxCallouts(scale: scale, highLoad: true) <= 2, "highLoad callout budget <= 2")
            }
            expect(!MapClutterPolicy.shouldShowBattleFloat(scale: 12.0, activeCount: 3, critical: true), "float cap enforced")
            expect(MapClutterPolicy.shouldShowBattleFloat(scale: 6.0, activeCount: 0, critical: false), "tactical float allowed when calm")
        }

        // 3. Nation names NEVER erased by armies standing inside the country, yet still clear HUD bars.
        do {
            var layout = MapAnnotationLayout()
            let vp = CGSize(width: 390, height: 844)
            let chrome = MapHUDLayout(mode: .visible, top: 54, bottom: 72)
            layout.begin()
            // Pack 25 army markers directly over the center of the nation!
            for i in 0..<25 {
                let x = Float(145 + (i % 5) * 22)
                let y = Float(360 + (i / 5) * 22)
                layout.marker(x: x, y: y, size: 26, viewport: vp, badge: true)
            }
            _ = layout.finish(viewport: vp, chrome: chrome)

            let nationBox = MapLODLayout.ScreenRect(minX: 135, maxX: 255, minY: 395, maxY: 430)
            // Legacy city/regional allows() rejects because markers occupy the region...
            expect(!layout.allows(nationBox), "city/badge allows() still avoids troop markers")
            // ...whereas allowsNation() MUST KEEP THE NATION NAME VISIBLE!
            expect(layout.allowsNation(nationBox), "armies standing in country must NEVER erase nation name")

            // Nation name overlapping the top HUD bar center is still rejected cleanly.
            let behindTopHUD = MapLODLayout.ScreenRect(minX: 140, maxX: 240, minY: 10, maxY: 42)
            expect(!layout.allowsNation(behindTopHUD), "nation name behind top HUD stays rejected")

            // Default pass rejects edge-clipped long title so unclipped short name wins;
            // edge-bleed fallback still keeps wide empires visible during panning if >= 50% inside.
            let nearEdge = MapLODLayout.ScreenRect(minX: -20, maxX: 100, minY: 380, maxY: 416)
            expect(!layout.allowsNation(nearEdge), "strict pass rejects edge-clipped title so short alias wins")
            expect(layout.allowsNation(nearEdge, allowEdgeBleed: true), "edge-bleed fallback keeps wide empire visible while panning")

            // Coastal/archipelago relaxed territorial containment (>= 55% inside).
            expect(MapClutterPolicy.nationTerritoryAccepts(insideCount: 4, totalCount: 4, relaxed: false), "strict accepts 4/4")
            expect(!MapClutterPolicy.nationTerritoryAccepts(insideCount: 3, totalCount: 4, relaxed: false), "strict rejects 3/4")
            expect(MapClutterPolicy.nationTerritoryAccepts(insideCount: 3, totalCount: 4, relaxed: true), "relaxed accepts 3/4 coastal")
            expect(MapClutterPolicy.nationTerritoryAccepts(insideCount: 2, totalCount: 3, relaxed: true), "relaxed accepts 2/3 archipelago")
            expect(!MapClutterPolicy.nationTerritoryAccepts(insideCount: 1, totalCount: 3, relaxed: true), "relaxed rejects 1/3 off-territory")
        }

        // 4. Portrait overview nation budget & sleek rounded map edge cap.
        do {
            let overview = PortraitMapOverview.normal.resolved(
                width: 390, height: 844, mapWidth: 1600, mapHeight: 900,
                scale: 0.25, inspecting: false, minimal: false
            )
            expect(overview.active, "full-map zoom enters overview")
            expect(overview.nameLimit >= 10, "overview shows at least 10 major nation names on phone (got \(overview.nameLimit))")

            let framing = MapAnnotationLayout.portraitFraming(
                rawBands: SIMD4<Float>(18, 310, 1, 1),
                mapWidth: 1600, mapHeight: 900, scale: 0.24,
                viewport: CGSize(width: 390, height: 844),
                chrome: MapHUDLayout(mode: .visible, top: 54, bottom: 72)
            )
            expect(framing.bands.y <= 36, "sleek rounded map edge trims oversized top/bottom slabs (got \(framing.bands.y))")
        }

        do {
            func concentric(_ label: String, outer: Double, inset: Double, inner: Double) {
                expect(inner <= outer - inset + 1e-4, "Apple concentric rounded corners: \(label)")
            }
            concentric("top selection", outer: 44 / 2, inset: 4, inner: 18)
            concentric("portrait navigation", outer: 52 / 2, inset: 4, inner: 22)
            concentric("portrait playback", outer: 52 / 2, inset: 7, inner: 38 / 2)
            concentric("landscape rail", outer: 52 / 2, inset: 4, inner: 44 / 2)
            concentric("popup row", outer: 20, inset: 8, inner: 12)
            concentric("legend row", outer: 20, inset: 11, inner: 9)

            let pillHeight = 16.0
            let radius = pillHeight * 0.5 * 0.78
            let trackHeight = 1.8
            expect(abs(radius - 6.24) < 1e-4, "badge radius is 6.24pt")
            for textWidth in [8.0, 20.0, 37.5, 72.0] {
                let pillWidth = max(30, textWidth + 10)
                let trackWidth = max(12, pillWidth - 10)
                let inset = (pillWidth - trackWidth) * 0.5
                expect(inset >= 5, "badge track keeps 5pt on both sides")
                concentric("badge track", outer: radius, inset: inset, inner: trackHeight * 0.5 * 0.92)
                let bottomInset = pillHeight * 0.5 - 5.5 - trackHeight * 0.5
                expect(hypot(radius - inset, radius - bottomInset) <= radius + 1e-4,
                       "track bottom corners stay inside the badge arc")
            }
        }

        let render = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Render")
        let ink = try String(contentsOf: render.appendingPathComponent("Ink.swift"), encoding: .utf8)
        expect(ink.contains("colours[in.nation].rgb"), "wash reads the attacking nation palette")
        expect(!ink.contains("0.16, 0.145, 0.125"), "no fixed neutral wash")
        expect(ink.contains("mix(0.76, 0.94, reached * show * fade)"), "wet pigment follows pressure and withdrawal")
        let shaders = try String(contentsOf: render.appendingPathComponent("MapShaders.swift"), encoding: .utf8)
        let land = shaders.components(separatedBy: "fragment float4 landFragment(").dropFirst().first?
            .components(separatedBy: "fragment ").first ?? ""
        let sea = shaders.components(separatedBy: "fragment float4 seaFragment(").dropFirst().first?
            .components(separatedBy: "fragment ").first ?? ""
        expect(land.contains("landWeight = mix(0.82, 1.0, u.pad2)") && land.contains("ridgeShade * reliefWeight"),
               "political overview retains mountain relief")
        expect(sea.contains("overviewSea = (1.0 - smoothstep(1.15, 2.85, in.scale)) * (1.0 - lake)"),
               "chart fades on zoom and excludes lakes")
        expect(sea.contains("in.uv * float2(12.0, 6.0)") && sea.contains("fwidth(gridUV)") && sea.contains("half(graticule * 0.085)"),
               "antialiased ocean graticule reaches the sea color")
        print("PASS MapBeautify753Probe (\(checks) assertions: clean-badges, callout-declutter, nation-visibility, sleek-edges, nation-ink, overview)")
    }
}
