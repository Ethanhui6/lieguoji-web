"""Run the production HUD, marker, full-name projection and land ownership checks."""
import os
from pathlib import Path
import subprocess
import tempfile
from check_map_render import symbol

root = Path(__file__).resolve().parents[1]
render = root / "Render"
geo = root / "Core/Sources/LieguojiCore/02_GeographyGIS"
metal = (render / "MetalLabelRenderer.swift").read_text(encoding="utf-8-sig")
draw = (render / "MapRenderer+DrawPass.swift").read_text(encoding="utf-8-sig")
assert draw.index("ml.beginAnnotations(") < draw.index("ml.drawNations(") < draw.index("ml.drawCities(")
assert "cityTextGrid.insert(run.box)" in metal and "guard annotationLayout.allowsNation(box," in metal
assert "MapLayers.stateLabel(n.name, full: false)" in metal and "extraPerGap" not in metal
assert "if projectionDirty { projectNationRuns(" in metal
assert "geoTextGrid.overlaps(box)" in symbol(metal, "func overlapsTroops(")
assert "ml.markUnit(" in draw and "item.sprite.selected || military" in draw

def read(path):
    return path.read_text(encoding="utf-8-sig").replace("import LieguojiCore", "")

source = "\n".join([
    read(render / "MountainClusterPolicy.swift"),
    read(geo / "MapCamera.swift"), read(geo / "MapLODLayout.swift"),
    read(render / "MapAnnotationLayout.swift"), read(render / "PortraitMapOverview.swift"),
    read(render / "CityLabelIndex.swift"), read(render / "MapClutterPolicy.swift"),
    """
struct Picker {
    func cell(atX x: Float, y: Float) -> Int? { x < 0 ? nil : (x <= 12 ? 0 : 1) }
}
struct Map {
    struct Province { var nation: Int }
    struct Meta { var provinces = [Province(nation: 7), Province(nation: 8)] }
    var meta = Meta()
    var elevation = [10, 10], province = [0, 1]
    func isLand(_ i: Int) -> Bool { elevation[i] > 0 }
}
final class TestInk {
    var isInteracting = false
    struct City { var x, y: Float }
    struct Model { var center: SIMD2<Float> }
    var models = [Model](), modelLabels = [SIMD2<Float>: Int](), lakeCenters = [SIMD2<Float>: SIMD2<Float>]()
    var nationMap: Map? = Map(), nationPicker: Picker? = Picker()
    var selectedProvince: Int?, lensBounds: CGRect?
    var cityItems = [City](), tierIndex = CityLabelIndex()
    var cityFrame: Int?, projectionDirty = true
    var annotationLayout = MapAnnotationLayout()
    var portraitOverview = PortraitMapOverview.normal
    var overviewNationIndices = [Int]()
    var nationGrid = MapLODLayout.SpatialGrid()
    var nationRuns = [NationRun](), nationInk = [WorldInk](), acceptedNations = [RegionalRun]()
    """,
    *[symbol(metal, prefix).replace("private ", "") for prefix in [
        "private struct WorldInk {", "private struct NationRun {", "private struct RegionalRun {",
        "private func fitsTerritory(", "private func projectNationRuns("]],
    """
}
typealias Box = MapLODLayout.ScreenRect
let ink = TestInk()
let portrait = CGSize(width: 390, height: 844)
let small = CGSize(width: 360, height: 700)
let wide = CGSize(width: 844, height: 390)
let cam = MapCamera(centerX: 0, centerY: 0, scale: 1)
func rect(_ x: Float, _ y: Float, _ half: Float = 4) -> Box {
    .init(minX: x-half, maxX: x+half, minY: y-half, maxY: y+half)
}
func reset(_ size: CGSize, hud: Bool = true) {
    ink.annotationLayout.begin()
    _ = ink.annotationLayout.finish(viewport: size, chrome: MapHUDLayout(mode: hud ? .visible : .hidden))
}
reset(small)
precondition(ink.annotationLayout.allows(rect(40, 579)))
precondition(!ink.annotationLayout.allows(rect(40, 581)))
reset(wide)
precondition(!ink.annotationLayout.allows(rect(64, 120)))
precondition(ink.annotationLayout.allows(rect(66, 51)))
precondition(!ink.annotationLayout.allows(rect(100, 50)))
reset(portrait)
precondition(!ink.annotationLayout.allows(rect(90, 51)))
precondition(!ink.annotationLayout.allows(rect(90, 783)))
precondition(ink.annotationLayout.allows(rect(90, 782)))
reset(portrait, hud: false)
precondition(ink.annotationLayout.allows(rect(90, 8)))
precondition(!ink.annotationLayout.allows(rect(3, 8)))
let chip = MapHUDLayout(mode: .expandOnly)
precondition(ink.annotationLayout.finish(viewport: portrait, chrome: chip))
precondition(!ink.annotationLayout.allows(rect(330, 28)))
precondition(ink.annotationLayout.allows(rect(50, 28)))
precondition(!ink.annotationLayout.finish(viewport: portrait, chrome: chip))
let dock = MapHUDLayout(mode: .visible, top: 105, bottom: 143)
precondition(ink.annotationLayout.finish(viewport: portrait, chrome: dock))
precondition(!ink.annotationLayout.allows(rect(50, 85)))
precondition(!ink.annotationLayout.allows(rect(314, 710)))
precondition(ink.annotationLayout.allows(rect(90, 690)))
precondition(MapHUDLayout.measured(.nan) == 0 && MapHUDLayout.measured(63.1) == 64)
reset(portrait, hud: false)
let rotated = cam.oriented(heading: 0.71, pitch: 0.24)
let input = Box(minX: -15, maxX: 21, minY: -2, maxY: 5)
let projected = MapAnnotationLayout.screenBounds(input, camera: rotated, viewport: portrait)
for x in [-15.0,21.0] {
    for y in [-2.0,5.0] {
        let p = rotated.toScreen(x: x, y: y, viewport: (390,844))
        precondition(projected.minX < Float(p.x) && projected.maxX > Float(p.x))
        precondition(projected.minY < Float(p.y) && projected.maxY > Float(p.y))
    }
}
ink.nationInk = [.init(box: rect(7, 3), em: 10, minPx: 6)]
precondition(ink.fitsTerritory(7, from: 0) && !ink.fitsTerritory(8, from: 0))
ink.nationInk.append(.init(box: rect(11, 3), em: 10, minPx: 6))
precondition(!ink.fitsTerritory(7, from: 0))
precondition(ink.fitsTerritory(7, from: 0, relaxed: true))
ink.nationInk.append(.init(box: rect(17, 3), em: 10, minPx: 6))
precondition(ink.fitsTerritory(7, from: 0, relaxed: true))
ink.nationInk.removeLast()
ink.nationInk.removeLast()
ink.nationMap?.elevation[0] = 0
precondition(!ink.fitsTerritory(7, from: 0))
func run(_ i: Int, _ text: String, _ start: Int, _ box: Box, _ em: Float = 10) -> TestInk.NationRun {
    .init(index: i, text: text, vertices: start..<(start+6), ink: .init(box: box, em: em, minPx: 6))
}
ink.nationRuns = [
    run(0, "long", 0, rect(-180, 0, 20)), run(0, "short", 6, rect(-180, 0, 7)),
    run(1, "no alias", 12, rect(192, 0)), run(2, "center", 18, rect(0, 0)),
    run(3, "overlap", 24, rect(1, 0)), run(4, "tiny", 30, rect(45, 0), 4),
    run(5, "top", 36, rect(45, -400))]
reset(portrait)
ink.projectNationRuns(camera: cam, viewport: portrait)
precondition(ink.overviewNationIndices == [0,2] && ink.acceptedNations[0].vertices == 6..<12)
for i in 0..<120 {
    ink.annotationLayout.begin()
    ink.annotationLayout.marker(x: i % 2 == 0 ? 197.8 : 198.1, y: 450, size: 20, viewport: portrait, badge: true)
    let changed = ink.annotationLayout.finish(viewport: portrait, chrome: MapHUDLayout())
    precondition(changed == (i == 0))
    ink.projectNationRuns(camera: cam, viewport: portrait)
    precondition(ink.overviewNationIndices == [0, 2])
    precondition(!ink.annotationLayout.allows(rect(198, 450)))
}
reset(portrait, hud: false)
ink.projectNationRuns(camera: cam, viewport: portrait)
precondition(ink.overviewNationIndices == [0,2,5])
let originalRuns = ink.nationRuns
ink.nationRuns = [run(6, "edge", 42, rect(-180, 0, 30), 150)]
ink.projectNationRuns(camera: cam, viewport: portrait)
precondition(ink.overviewNationIndices.isEmpty)
for side in [-1.0, 1.0] {
    for x in stride(from: 182.0, through: 122.0, by: -0.5) {
        ink.nationRuns = [run(6, "edge", 42, rect(Float(side*x), 0, 30), 150)]
        ink.projectNationRuns(camera: cam, viewport: portrait)
        if x >= 165 { precondition(ink.overviewNationIndices.isEmpty) }
        if x <= 150 { precondition(ink.overviewNationIndices == [6]) }
        for title in ink.acceptedNations {
            precondition(ink.annotationLayout.allowsChrome(title.box))
        }
    }
}
print("PASS 242 edge positions, clipped empire hidden and complete name restored")
ink.nationRuns = originalRuns
ink.portraitOverview = .init(stage: .overview, nameLimit: 1)
ink.projectNationRuns(camera: cam, viewport: portrait)
precondition(ink.overviewNationIndices == [0])
// Phone fit: a barely readable long name cannot block its sharper short name.
// Enlarging switches to the full style only once, with hysteresis on reversal.
ink.nationRuns = [run(0, "full", 48, rect(0, 0, 45), 30),
                  run(0, "brief", 54, rect(0, 0, 30), 43)]
func zoom(_ s: Double) -> Int {
    ink.projectNationRuns(camera: MapCamera(centerX: 0, centerY: 0, scale: s), viewport: portrait)
    precondition(ink.acceptedNations.count == 1)
    return ink.acceptedNations[0].vertices.lowerBound
}
precondition(zoom(0.225) == 54)
for i in 0..<120 { precondition(zoom(i.isMultiple(of: 2) ? 0.287 : 0.303) == 54) }
precondition(zoom(0.34) == 48)
for i in 0..<120 { precondition(zoom(i.isMultiple(of: 2) ? 0.287 : 0.303) == 48) }
precondition(zoom(0.25) == 54)
ink.portraitOverview = .normal
ink.isInteracting = true
let tracked = ["齐", "楚", "秦", "燕"]
ink.nationRuns = tracked.indices.map { index in
    let posX: Float = index.isMultiple(of: 2) ? -90 : 90
    let posY: Float = index < 2 ? -120 : 120
    return run(index + 10, tracked[index], 60 + index * 6, rect(posX, posY, 12), 10)
}
var frames = [[MountainClusterPolicy.NationSample]]()
for step in 0...120 {
    let scale = 0.56 + 0.06 * cos(Double(step) * .pi / 30)
    ink.projectNationRuns(camera: MapCamera(centerX: 0, centerY: 0, scale: scale), viewport: portrait)
    precondition(ink.overviewNationIndices == [10, 11, 12, 13] && ink.acceptedNations.count == 4)
    frames.append(ink.acceptedNations.map { accepted in
        let title = ink.nationRuns.first { $0.vertices == accepted.vertices }!
        let box = accepted.box
        return .init(name: title.text, centerX: (box.minX + box.maxX) / 2,
                     centerY: (box.minY + box.maxY) / 2, fontSize: title.ink.em * Float(scale))
    })
}
let stability = MountainClusterPolicy.evaluateMultiNationStability(frames: frames, trackedNames: tracked)
precondition(stability.totalBlinks == 0 && stability.maxJumpPt > 0 && stability.maxJumpPt <= 1)
ink.isInteracting = false
ink.projectNationRuns(camera: MapCamera(centerX: 0, centerY: 0, scale: 0.5), viewport: portrait)
precondition(ink.acceptedNations.isEmpty)
print("PASS 4-nation pinch: blinks=", stability.totalBlinks, "maxJumpPt=", stability.maxJumpPt)
print("PASS HUD/clean map, rotated envelopes, ownership, full and compact title hysteresis, clipping and priority")
"""])
with tempfile.TemporaryDirectory() as tmp:
    main = Path(tmp) / "main.swift"
    main.write_text(source, encoding="utf-8")
    binary = Path(tmp) / ("layout.exe" if os.name == "nt" else "layout")
    subprocess.run(["swiftc", str(main), "-o", str(binary)], check=True)
    subprocess.run([str(binary)], check=True)
