"""Exercise the production portrait policy and check its Metal and UIKit entry points."""
from pathlib import Path
import os
import subprocess
import tempfile

base = Path(__file__).resolve().parents[1]
render = base / "Render"
geometry = base / "Core/Sources/LieguojiCore/02_GeographyGIS"

probe = r"""
import Foundation
let normal = PortraitMapOverview.normal
let phone = (width: 390.0, height: 844.0)
let world = (width: 1600.0, height: 900.0)
func mode(_ zoom: Double, previous: PortraitMapOverview = .normal,
          width: Double = 390, height: Double = 844, inspecting: Bool = false,
          minimal: Bool = false, map: (width: Double, height: Double) = world) -> PortraitMapOverview {
    previous.resolved(width: width, height: height, mapWidth: map.width, mapHeight: map.height,
                      scale: zoom, inspecting: inspecting, minimal: minimal)
}
let fit = MapCamera.fit(map: world, viewport: phone).scale
let far = mode(fit)
precondition(far.active && far.nameLimit == 11 && mode(fit, minimal: true).nameLimit == 5)
precondition(mode(fit, width: 320, height: 568).nameLimit < mode(fit, width: 430, height: 932).nameLimit)
precondition(mode(fit, previous: far, width: 844, height: 390).active)
precondition(mode(fit, previous: far, width: 768, height: 1024).active)
precondition(mode(fit, previous: far, inspecting: true) == normal)
precondition(mode(.nan) == normal && mode(.infinity) == normal && mode(0) == normal)
precondition(mode(fit, width: 0) == normal && mode(fit, height: .infinity) == normal)
for scale in [1.5, 3, 6, 13, 34] { precondition(mode(scale, previous: far) == normal) }
for map in [(width: 480.0, height: 1100.0), (width: 2200.0, height: 950.0),
            (width: 275.0, height: 400.0), world] {
    precondition(mode(MapCamera.fit(map: map, viewport: phone).scale, map: map).active)
}
// The same pinch jitter on either side of the transition must retain its current state.
var zoomingOut = normal, zoomingIn = far
for i in 0..<120 {
    let scale = i.isMultiple(of: 2) ? 0.67 : 0.76
    zoomingOut = mode(scale, previous: zoomingOut)
    zoomingIn = mode(scale, previous: zoomingIn)
    precondition(zoomingOut.stage == .priority && zoomingIn == far)
}
precondition(mode(0.62, previous: zoomingOut) == far && mode(0.82, previous: zoomingIn).stage == .priority)
for mask in 0..<8 {
    let keep = PortraitMapOverview.keepsMarker(selected: mask & 1 != 0, manual: mask & 2 != 0, watched: mask & 4 != 0)
    precondition(keep == (mask != 0))
}
var names = PortraitMapOverview.Names(limit: 2)
let a = CGRect(x: 10, y: 20, width: 55, height: 16)
let b = a.offsetBy(dx: 120, dy: 0)
precondition(!names.place("", bounds: b) && !names.place("empty", bounds: .null))
precondition(names.place("Large", bounds: a))
precondition(!names.place("Large", bounds: b))
precondition(!names.place("Overlap", bounds: a.offsetBy(dx: 49, dy: 0)))
precondition(names.place("Second", bounds: b) && names.full)
precondition(!names.place("Third", bounds: b.offsetBy(dx: 120, dy: 0)))
print("Portrait overview: fit, hysteresis, density, exceptions, markers and name collisions passed")
"""

def read(name):
    return (render / name).read_text(encoding="utf-8-sig")

renderer = read("MapRenderer.swift")
draw = read("MapRenderer+DrawPass.swift")
labels = read("MetalLabelRenderer.swift")
view = read("MapView.swift")
effects = read("MapRenderer+EffectsAndOverlays.swift")
assert renderer.index("isGhost || !showsMarker(a)") < renderer.index("lastEvaluatedSprites.append(")
assert "guard needsArmyPresentation else { return false }" in renderer
assert "submittedTroops = nil" in renderer.split("var portraitOverview =", 1)[1].split("func showsMarker(", 1)[0]
assert "guard portraitOverview.showsHarbours" in effects.split("func renderedHarbour(", 1)[1].split("let detail", 1)[0]
assert "display.seaRoutes && portraitOverview.showsSeaRoutes" in draw
assert 'watched: a.watched == true' in (base / "App/GameModel.swift").read_text(encoding="utf-8-sig")
assert 'watched: f.watched == true' in (base / "App/GameModel.swift").read_text(encoding="utf-8-sig")
assert "projectNationRuns(camera: camera, viewport: viewport)" in labels and "acceptedNations.append(" in labels
assert "tierIndex.visible(scale: showFew ? 1 : portraitOverview.cityScale(scale)" in labels
assert "labels?.portraitOverview = next" in view and "layoutGroup(nations, national: true)" in read("MapOverlayLabels.swift")
assert "controller.boxSelecting" in view.split("private func syncOverview(", 1)[1].split("let next =", 1)[0]
assert "effects.showCombatStatus = !next.active" in view and "let permitSnap = renderer?.portraitOverview.active != true" in view

with tempfile.TemporaryDirectory() as folder:
    main = Path(folder) / "main.swift"
    main.write_text(probe, encoding="utf-8")
    binary = Path(folder) / ("overview.exe" if os.name == "nt" else "overview")
    subprocess.run(["swiftc", str(render / "PortraitMapOverview.swift"), str(geometry / "MapCamera.swift"),
                    str(main), "-o", str(binary)], check=True)
    subprocess.run([str(binary)], check=True)
