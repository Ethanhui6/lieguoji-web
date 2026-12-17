import Foundation
import LieguojiCore

@main
struct HarbourLayer752Probe {
    private static var checks = 0

    private static func expect(_ condition: Bool, _ message: String) {
        checks += 1
        precondition(condition, "FAIL [\(checks)]: \(message)")
    }

    static func main() {
        // 1. Harbour shoreline protection radius constant & finiteness.
        do {
            let radius = CombatLayerPolicy.harbourCornerProtectionRadius
            expect(radius.isFinite && radius >= 1.6 && radius <= 2.4,
                   "harbour protection radius covers quay corners without over-flattening coastline")
        }

        // 2. Monotonic LayerZ ordering across all 7 combat & HUD-underlay tiers.
        do {
            let zValues: [CGFloat] = [
                CombatLayerPolicy.LayerZ.groundVector,
                CombatLayerPolicy.LayerZ.harbourStatus,
                CombatLayerPolicy.LayerZ.siegeBar,
                CombatLayerPolicy.LayerZ.battleCrest,
                CombatLayerPolicy.LayerZ.transientBurst,
                CombatLayerPolicy.LayerZ.combatCallout,
                CombatLayerPolicy.LayerZ.floatText
            ]
            for i in 1..<zValues.count {
                expect(zValues[i] > zValues[i - 1], "LayerZ[\(i)] must strictly exceed LayerZ[\(i - 1)]")
            }
        }

        // 3. City-above battle/siege/flak layering across 200 zoom samples (0.5x -> 40x) + non-finite guard.
        do {
            var prevBattleY = CombatLayerPolicy.battleOffsetY(scale: 0.5, badgeScale: 1.2, nearCity: true, pairedWithSiege: true)
            var prevFlak = CombatLayerPolicy.airFlakLiftPx(scale: 0.5)
            expect(prevFlak == 0, "no flak lift below 8x")

            for step in 0...200 {
                let scale = 0.5 + Double(step) * 0.2
                let k = CGFloat(max(0.8, min(1.2, scale / 2.0)))
                let battlePaired = CombatLayerPolicy.battleOffsetY(scale: scale, badgeScale: k, nearCity: true, pairedWithSiege: true)
                let siegePaired = CombatLayerPolicy.siegeOffsetY(scale: scale, badgeScale: k, pairedWithBattle: true)
                let gap = siegePaired - battlePaired
                expect(gap >= 28.0, "battle crest & siege bar must stay cleanly separated (gap=\(gap) at scale=\(scale))")

                let battleFixed = CombatLayerPolicy.battleOffsetY(scale: scale, badgeScale: 1.2, nearCity: true, pairedWithSiege: true)
                expect(battleFixed <= prevBattleY + 1e-4, "city battle lift must be monotonically upward with zoom")
                prevBattleY = battleFixed

                let flak = CombatLayerPolicy.airFlakLiftPx(scale: scale)
                expect(flak >= prevFlak - 1e-4 && flak <= 26.0001, "flak lift monotonic and bounded [0, 26]")
                prevFlak = flak

                // Standalone siege bar transitions smoothly below rooftops at close zoom (>= 24x).
                let siegeSolo = CombatLayerPolicy.siegeOffsetY(scale: scale, badgeScale: k, pairedWithBattle: false)
                if scale <= 8.0 {
                    expect(abs(siegeSolo - (-14.0 * k)) < 1e-4, "overview standalone siege keeps original rim offset")
                } else if scale >= 34.0 {
                    expect(siegeSolo >= 16.0 * k, "close-up standalone siege clears 3D rooftops downward")
                }
            }

            expect(abs(CombatLayerPolicy.airFlakLiftPx(scale: 34.0) - 26.0) < 1e-4, "flak lift reaches 26pt cap at 34x")
            expect(CombatLayerPolicy.airFlakLiftPx(scale: .nan) == 0, "NaN scale returns 0 flak lift")
            expect(CombatLayerPolicy.airFlakLiftPx(scale: .infinity) == 0, "Inf scale returns 0 flak lift")
            expect(CombatLayerPolicy.battleOffsetY(scale: .nan, badgeScale: .nan, nearCity: true, pairedWithSiege: false) == -19.0,
                   "NaN battleOffsetY falls back safely")
            expect(CombatLayerPolicy.sharesCityAnchor(ax: 100, ay: 50, bx: 101.2, by: 51.2), "nearby battle & siege share city anchor")
            expect(!CombatLayerPolicy.sharesCityAnchor(ax: 100, ay: 50, bx: 105, by: 50), "distant battle does not share city anchor")
            expect(!CombatLayerPolicy.sharesCityAnchor(ax: .nan, ay: 50, bx: 100, by: 50), "NaN coordinate never shares anchor")
        }

        // 4. Three viewport aspect frames: portrait, landscape, and cleanMap.
        do {
            let mapW: Float = 960, mapH: Float = 540
            let cases: [(String, CGSize, Bool)] = [
                ("portrait", CGSize(width: 390, height: 844), false),
                ("portrait-pro", CGSize(width: 430, height: 932), false),
                ("landscape", CGSize(width: 844, height: 390), false),
                ("landscape-wide", CGSize(width: 932, height: 430), false),
                ("cleanMap", CGSize(width: 390, height: 844), true),
                ("cleanMap-landscape", CGSize(width: 844, height: 390), true)
            ]
            for (name, vp, clean) in cases {
                let fit = Float(min(Double(vp.width) / Double(mapW), Double(vp.height) / Double(mapH)))
                let audit = CombatLayerPolicy.auditFraming(
                    mode: name, viewport: vp, mapWidth: mapW, mapHeight: mapH, scale: fit,
                    topChrome: 54, bottomChrome: 72, cleanMap: clean
                )
                expect(audit.valid, "aspect audit failed for \(name): \(audit)")
                if clean {
                    expect(audit.safeHeight == Double(vp.height), "cleanMap releases full vertical height")
                } else {
                    expect(audit.safeHeight < Double(vp.height), "HUD mode reserves top/bottom chrome clearance")
                }
            }
        }

        // 5. Troop hit accuracy across dense battlefield & portrait/landscape/cleanMap viewports.
        do {
            let camera = MapCamera(centerX: 480, centerY: 270, scale: 14.0)
            let viewports = [CGSize(width: 390, height: 844), CGSize(width: 844, height: 390)]
            let k = CGFloat(max(0.8, min(1.2, camera.scale / 2.0)))
            let liftY = CombatLayerPolicy.battleOffsetY(scale: camera.scale, badgeScale: k, nearCity: true, pairedWithSiege: true)
            for vp in viewports {
                var layout = TroopSummaryLayout()
                _ = layout.begin(scale: 1.5)
                var placedGroupRect = CGRect.zero
                for i in 0..<24 {
                    let wx = Float(470 + (i % 6) * 4)
                    let wy = Float(262 + (i / 6) * 4)
                    let proj = MapAnnotationLayout.projectTroop(
                        spriteIdx: i, worldX: wx, worldY: wy, spreadX: 0, spreadY: 0,
                        markerSize: 28, camera: camera, viewport: vp
                    )
                    expect(proj != nil, "valid troop projection at index \(i)")
                    if let p = proj, p.inViewport {
                        let center = CGPoint(x: CGFloat(p.sx), y: CGFloat(p.sy))
                        let crest = CGPoint(x: center.x, y: center.y + liftY)
                        expect(CombatLayerPolicy.verifyTroopHit(projectedCenter: center, markerSize: CGFloat(p.markerSize),
                                                                battleCrestCenter: crest, viewport: vp),
                               "lifted city battle crest keeps army marker tappable")
                        // Exact screen match check against camera.toScreen.
                        let direct = camera.toScreen(x: Double(wx), y: Double(wy), viewport: (Double(vp.width), Double(vp.height)))
                        expect(abs(Double(p.sx) - direct.x) < 0.5 && abs(Double(p.sy) - direct.y) < 0.5,
                               "projected troop hit matches camera.toScreen within 0.5pt")
                    }
                    if i < 4 {
                        layout.add(.init(index: i, nation: 1, province: 10, x: Float(100 + i * 3), y: 200, count: 5000, capacity: 5000))
                    }
                }
                let groups = layout.collect(radius: 24)
                expect(groups.count == 1 && groups[0].members.count == 4, "grouped troop cluster collected")
                placedGroupRect = CGRect(x: 92, y: 190, width: 46, height: 20)
                layout.placed(groups[0], rect: placedGroupRect, ids: ["a0", "a1", "a2", "a3"])
                expect(layout.hit(at: CGPoint(x: 110, y: 200)) == ["a0", "a1", "a2", "a3"], "summary hit returns exact group")
                expect(layout.hit(at: CGPoint(x: 20, y: 20)) == nil, "miss outside rect returns nil")
            }
        }

        print("PASS HarbourLayer752Probe (\(checks) assertions: harbour-radius, LayerZ, city-battle-flak-lift, 3-frames, troop-hit)")
    }
}
