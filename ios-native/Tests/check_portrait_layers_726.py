"""Compile the live portrait filters, troop hit tests and harbour projection without UIKit or Metal."""
import os
from pathlib import Path
import subprocess
import tempfile

from check_map_render import symbol

root = Path(__file__).resolve().parents[1]
geo = root / "Core/Sources/LieguojiCore/02_GeographyGIS"


def read(file):
    return (root / "Render" / (file + ".swift")).read_text(encoding="utf-8-sig")


renderer = read("MapRenderer")
effects = read("MapRenderer+EffectsAndOverlays")
draw = read("MapRenderer+DrawPass")
view = read("MapView")
labels = read("MetalLabelRenderer")
layers = (geo / "MapLayers.swift").read_text(encoding="utf-8-sig")
assert "portraitOverview.compactUnits ||" in symbol(renderer, "var usesCompactArmies:")
assert "if !showsMarker(s)" in symbol(renderer, "func setArmies(")
army = symbol(renderer, "func rebuildArmies(")
assert army.index("!showsMarker(a)") < army.index("siegeProjections.append(")
assert army.index("isGhost || !showsMarker(a)") < army.index("lastEvaluatedSprites.append(")
assert 'port: role == "Port"' in army
assert "if unit.port &&" in draw and "if display.cityIcons && portraitOverview.showsHarbours" in draw
assert "recordHarbourProjection(viewport: size, badges: encodedPortBadges, landmarks: encodedPortLandmarks)" in draw
assert "display.seaRoutes && portraitOverview.showsSeaRoutes" in draw
assert "portraitOverview.showsRegionalNames" in labels and "portraitOverview.limitsNames" in labels
assert "renderer.showsMarker($0.sprite)" in view and view.count("renderer?.renderedHarbour(at:") == 2
assert "submittedHarbours = nil" in symbol(renderer, "var portraitOverview =")

program = "\n".join([
    "import Foundation",
    "enum MapLayers {", next(line for line in layers.splitlines() if "static let cityUnit:" in line), "}",
    "enum HarbourPin {", symbol(read("HarbourGangway"), "static func blend(_ scale:"), "}",
    symbol(renderer, "enum HarbourDetail {"),
    read("CityLabelIndex").replace("import LieguojiCore", ""),
    """
    struct ArmySprite {
        let army: Int
        var unit = "Infantry", key = "unit"
        var selected = false, manual = false, watched = false, fighting = false, retreating = false
        var banner = 0
        var siege: Int?
    }
    final class Scene {
        var camera = MapCamera(centerX: 100, centerY: 100, scale: 1.32)
        var lastViewportSize = CGSize(width: 390, height: 844)
        var mapIconPoints = 15.0, showArmies = true, reveal = 1.0
        var portraitOverview = PortraitMapOverview.normal
        var harbourAnchors = [HarbourAnchor]()
        var pierOffsets = [SIMD2<Float>: SIMD2<Float>]()
        var submittedHarbours: HarbourProjection?
        var submittedTroops: TroopProjection?
        struct Display { var cityIcons = true }
        var display = Display()
        var lastEvaluatedSprites: [(sprite: ArmySprite, pos: SIMD2<Float>, spread: SIMD2<Float>)] = []
    """,
    symbol(renderer, "func showsMarker(_ s:"),
    symbol(renderer, "struct TroopProjection {"),
    symbol(renderer, "func recordTroopProjection(viewport:"),
    symbol(renderer, "func renderedArmies(at point:"),
    symbol(effects, "struct HarbourProjection {"),
    symbol(effects, "func recordHarbourProjection(viewport:"),
    symbol(effects, "func renderedHarbour(at point:"),
    "}",
    r"""
    let scene = Scene()
    let stages: [PortraitMapOverview.Stage] = [.overview, .priority, .units, .coast, .normal]
    for width in [390.0, 430.0] {
        let height = width == 390 ? 844.0 : 932.0
        let opening = MapCamera.cover(map: (1600,900), viewport: (width,height))
        precondition(PortraitMapOverview.normal.resolved(width: width, height: height, mapWidth: 1600,
            mapHeight: 900, scale: opening.scale, inspecting: false, minimal: false).stage == .priority)
        for map in [(1600.0, 900.0), (480.0, 1100.0), (275.0, 400.0)] {
            var mode = PortraitMapOverview.normal
            func apply(_ scale: Double, inspect: Bool = false) -> PortraitMapOverview {
                mode.resolved(width: width, height: height, mapWidth: map.0, mapHeight: map.1,
                              scale: scale, inspecting: inspect, minimal: false)
            }
            for direction in [1, -1] {
                var visits = [PortraitMapOverview.Stage]()
                for n in 1...550 {
                    let zoom = Double(direction == 1 ? n : 551 - n) / 100
                    mode = apply(zoom)
                    if visits.last != mode.stage {
                        visits.append(mode.stage)
                        if visits.count > 1 {
                            // Small reversals just after crossing a boundary must not toggle the stage.
                            for _ in 0..<12 {
                                let back = apply(zoom * (direction == 1 ? 0.985 : 1.015))
                                precondition(back == mode)
                            }
                        }
                    }
                    precondition(apply(zoom, inspect: true) == .normal)
                }
                precondition(visits == (direction == 1 ? stages : Array(stages.reversed())))
            }
        }
    }
    let cities = CityLabelIndex([(.capital, 1), (.provinceSeat, 2), (.county, 3)])
    let ship = ArmySprite(army: -1, unit: "Fleet", key: "F")
    let port = ArmySprite(army: -100_004, unit: "Port", key: "port-id/4")
    let merchant = ArmySprite(army: -300_000, unit: "Merchant", key: "m")
    for (i, scale) in [0.25, 0.90, 1.17, 1.32, 1.62].enumerated() {
        scene.portraitOverview = scene.portraitOverview.resolved(width: 390, height: 844,
            mapWidth: 1600, mapHeight: 900, scale: scale, inspecting: false, minimal: false)
        let mode = scene.portraitOverview
        precondition(mode.stage == stages[i] && mode.compactUnits == (i < 4))
        precondition(mode.showsHarbours == (i >= 3) && mode.showsSeaRoutes == (i == 4))
        precondition(mode.showsRegionalNames == (i >= 3) && mode.showsProvinceLines == (i >= 2))
        precondition(mode.limitsNames == (i < 2))
        precondition(cities.visible(scale: mode.cityScale(Float(scale)), selection: 3) == (i == 0 ? [2] : [0,2]))
        precondition(scene.showsMarker(port) == (i >= 3) && scene.showsMarker(merchant) == (i == 4))
        for raw in [ArmySprite(army: 5), ship] {
            precondition(scene.showsMarker(raw) == (i >= 2))
            for key in [\ArmySprite.watched, \ArmySprite.manual, \ArmySprite.selected] {
                var important = raw
                important[keyPath: key] = true
                precondition(scene.showsMarker(important))
            }
            var battle = raw
            battle.fighting = true
            precondition(scene.showsMarker(battle) == (i >= 1))
            var flag = raw
            flag.banner = 1
            precondition(scene.showsMarker(flag) == (i >= (flag.army < 0 ? 2 : 1)))
        }
    }
    let a = HarbourAnchor(id: "4", province: 4, x: 100, y: 100)!
    let b = HarbourAnchor(id: "5", province: 5, x: 150, y: 100)!
    scene.harbourAnchors = [a,b]
    let vp = scene.lastViewportSize
    let center = CGPoint(x: 195, y: 422), other = CGPoint(x: 261, y: 422)
    scene.lastEvaluatedSprites = [(ship, b.point, .zero), (port, a.point, .zero)]
    scene.recordTroopProjection(viewport: vp, markers: true, badges: false)
    scene.recordHarbourProjection(viewport: vp, badges: false, landmarks: false)
    precondition(scene.renderedHarbour(at: center, overLand: false) == nil)
    scene.recordHarbourProjection(viewport: vp, badges: true, landmarks: false)
    scene.camera = scene.camera.panned(dx: 66, dy: 0)
    precondition(scene.renderedHarbour(at: center, overLand: false) == a)
    precondition(scene.renderedHarbour(at: other, overLand: false) == nil)
    precondition(scene.renderedArmies(at: center).isEmpty && scene.renderedArmies(at: other).first?.key == ship.key)
    scene.showArmies = false
    precondition(scene.renderedHarbour(at: center, overLand: false) == nil)
    scene.camera = MapCamera(centerX: 100, centerY: 100, scale: 24)
    scene.pierOffsets[a.point] = SIMD2(2,0)
    scene.recordHarbourProjection(viewport: vp, badges: false, landmarks: true)
    scene.pierOffsets.removeAll()
    precondition(scene.renderedHarbour(at: CGPoint(x: 243, y: 422), overLand: false) == a)
    precondition(scene.renderedHarbour(at: center, overLand: false) == nil)
    scene.portraitOverview = scene.portraitOverview.resolved(width: 390, height: 844,
        mapWidth: 1600, mapHeight: 900, scale: 1.1, inspecting: false, minimal: false)
    precondition(scene.renderedHarbour(at: CGPoint(x: 243, y: 422), overLand: false) == nil)
    print("PASS portrait transitions, selected labels, land/fleet priority, submitted harbour and fleet hits")
    """,
])

with tempfile.TemporaryDirectory() as folder:
    main = Path(folder) / "main.swift"
    binary = Path(folder) / ("layers.exe" if os.name == "nt" else "layers")
    main.write_text(program, encoding="utf-8")
    subprocess.run(["swiftc", "-swift-version", "5", str(geo / "MapCamera.swift"),
                    str(geo / "MapLODLayout.swift"), str(root / "Render/HarbourAnchor.swift"),
                    str(root / "Render/PortraitMapOverview.swift"), str(main), "-o", str(binary)], check=True)
    subprocess.run([str(binary)], check=True)
