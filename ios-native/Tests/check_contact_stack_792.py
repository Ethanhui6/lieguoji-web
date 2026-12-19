"""Exercise the live contact/slot pass and submitted troop hit tests without Metal."""
import os
from pathlib import Path
import subprocess
import tempfile

from check_map_render import source, symbol, TESTS


def program(root):
    renderer = (root / "Render/MapRenderer.swift").read_text(encoding="utf-8-sig")
    tour = (root / "App/ShotTour.swift").read_text(encoding="utf-8-sig")
    army = symbol(renderer, "func rebuildArmies(")
    stack = army[army.index("        scratchSiegeIndices.removeAll("):
                 army.index("        // Leave the hull")]
    # Compile both passes from production. Capture the ordinary cell offset
    # just before the contact correction for the comparison below.
    split = stack.index("        contactMarkers.resolve(")
    audit = symbol(tour, "@MainActor private static func cityContactAudit(")
    return "\n".join([source(root).removesuffix(TESTS), "typealias MapRenderer = HitFixture",
                      "enum Tour {", audit.replace("@MainActor private static", "static"), "}", FIXTURE,
                      army[army.index("        let baseSize:"):army.index("        let wall =")],
                      stack[:split], "let ordinary = scratchTargetSpreadVec", stack[split:], CASES])


FIXTURE = r"""
typealias Point = SIMD2<Float>
extension HitFixture {
    func layout(_ sprites: [ArmySprite], moving: Set<String> = [], arriving: Set<String> = [],
                walking: Set<String> = []) -> [Point] {
        struct Meta { var isGhost = false }
        struct Groups { var hidden = Set<Int>() }
        struct Walk { var progress: Float = 0.5 }
        let candidates = sprites.indices, markerGroups = Groups(), compactArmies = false
        let evaluatedPos = sprites.map { Point($0.x, $0.y) }
        let evaluatedMoving = sprites.map { moving.contains($0.key) }
        let hasArriving = !arriving.isEmpty, arriving = Dictionary(uniqueKeysWithValues: arriving.map { ($0, true) })
        let cityMarches = Dictionary(uniqueKeysWithValues: walking.map { ($0, Walk()) })
        let metaList = sprites.map { _ in Meta() }
        let frameNow = 0.0, simRate = 0.0, cullRect = CGRect.null
        let cullMinX: Float = 0, cullMaxX: Float = 0, cullMinY: Float = 0, cullMaxY: Float = 0
        func showsMarker(_ sprite: ArmySprite) -> Bool { true }
        var stationarySince = [String: Double]()
        var scratchSiegeIndices = [Int](), siegeProjections = [SiegeMarker.Projection]()
        var siegeView: SiegeMarker.View?, contactMarkers = ContactMarkerLayout()
        var scratchTargetSpreadVec = [Point](), scratchSpreadVec = [Point]()
        var scratchClusterHead = [Int64: Int](), scratchClusterNext = [Int](), scratchClusterScratch = [Int]()
"""

CASES = r"""
        _ = siegeView
        lastEvaluatedSprites = candidates.map { ($0, sprites[$0], evaluatedPos[$0], scratchTargetSpreadVec[$0]) }
        recordTroopProjection(viewport: lastViewportSize, markers: true, badges: false)
        return ordinary
    }

    func centers(_ initial: [Point]? = nil) -> [Point] {
        lastEvaluatedSprites.map { item in
            let s = camera.toScreen(x: Double(item.pos.x), y: Double(item.pos.y), viewport: (402, 874))
            let size = Float(mapIconPoints) * (item.sprite.selected ? 1.3 : 1)
            return Point(Float(s.x), Float(s.y)) + (initial?[item.spriteIdx] ?? item.spread) * size
        }
    }
}

let scene = HitFixture()
scene.lastViewportSize = CGSize(width: 402, height: 874)
let lens = MapCamera(centerX: 1290.13, centerY: 620.60, scale: 5.5)
scene.camera = lens
func unit(_ id: Int, _ x: Double, _ y: Double) -> ArmySprite {
    let p = lens.toWorld(x: x / 3, y: y / 3, viewport: (402, 874))
    return ArmySprite(army: id, x: Float(p.x), y: Float(p.y), unit: "Cavalry", nation: id / 2,
                      selected: false, key: "army-\(id)", tier: 3, fighting: true)
}
func minimum(_ points: [Point]) -> Float {
    var result = Float.infinity
    for i in points.indices {
        for j in 0..<i {
            let d = points[i] - points[j]
            result = min(result, hypot(d.x, d.y))
        }
    }
    return result
}
func checkHits() {
    for (i, p) in scene.centers().enumerated() {
        let key = scene.lastEvaluatedSprites[i].sprite.key
        let tap = CGPoint(x: Double(p.x), y: Double(p.y))
        precondition(scene.renderedArmies(at: tap).first?.key == key)
        let box = CGRect(x: tap.x - 1, y: tap.y - 1, width: 2, height: 2)
        precondition(scene.renderedArmies(in: box) == [key])
    }
}
// Approximate points from 782/20e-city at 3x, not a reconstructed game save.
let four = [unit(0, 687, 1054), unit(1, 701, 1069), unit(2, 687, 1140), unit(3, 710, 1125)]
let old = scene.layout(four)
let before = minimum(scene.centers(old)), after = minimum(scene.centers())
print("20e fixture, minimum separation (pt)", before, "->", after, "icon", scene.mapIconPoints)
precondition(before < 18 && after >= Float(scene.mapIconPoints))
checkHits()
let audit = Tour.cityContactAudit(scene)
precondition(audit["status"] as? String == "sampled" && audit["sampled"] as? Int == 4)
precondition(audit["nearestHitMatches"] as? Int == 4 && audit["pairsUnderOneIcon"] as? Int == 0)
print("PASS live 20e audit", audit)
let separated = scene.lastEvaluatedSprites
for i in old.indices { scene.lastEvaluatedSprites[i].spread = old[i] }
let previous = Tour.cityContactAudit(scene)
precondition((previous["pairsUnderOneIcon"] as? Int ?? 0) > 0)
print("ordinary cell baseline", previous)
scene.lastEvaluatedSprites = separated
// A close tap on the other side of the old anchor should not find a displaced
// fighting unit if the tapped point is outside its actual drawn touch target.
for (i, item) in separated.enumerated() {
    let old = scene.centers([Point](repeating: .zero, count: 4))[i]
    let d = old - scene.centers()[i]
    let tap = old + d * (21 / hypot(d.x, d.y))
    let point = CGPoint(x: Double(tap.x), y: Double(tap.y))
    precondition(!scene.renderedArmies(at: point).contains { $0.key == item.sprite.key })
}
precondition(Tour.cityContactAudit(HitFixture())["status"] as? String == "no-marker-frame")
let town = Point(Float(lens.centerX), Float(lens.centerY))
for kind in 0..<3 {
    for heading in [0.0, 0.67, 1.7, -2.4] {
        scene.camera = lens.oriented(heading: heading, pitch: 0.45)
        for selected in [-1, 0, 2] {
            var group = four
            for i in group.indices {
                group[i].selected = i == selected
                if kind == 1 { group[i].x = four[0].x; group[i].y = four[0].y; group[i].nation = 0 }
                if kind == 2 {
                    group[i].siege = SiegeMarker(city: town, attacking: i < 2, rank: i % 2)
                }
            }
            _ = scene.layout(group)
            checkHits()
            let positions = scene.centers()
            precondition(minimum(positions) > Float(scene.mapIconPoints) * 0.98)
            _ = scene.layout(group.reversed())
            precondition(Array(scene.centers().reversed()) == positions)
        }
    }
}
print("PASS same-side stacks, mixed forces, siege fallback, selection, camera turn, reorder, tap and box")

scene.camera = lens
let pair = [four[0], four[2]]
for mode in 0...8 {
    var group = pair
    if mode == 3 { group[1].crossing = true }
    if mode == 4 { group[1].embarked = true }
    if mode == 5 { group[1].retreating = true }
    if mode == 6 { group[1].army = -1 }
    if mode == 7 { group[1].unit = "Fleet" }
    if mode == 8 { group[1].reorganizing = true }
    let key = group[1].key
    let initial = scene.layout(group, moving: mode == 0 ? [key] : [], arriving: mode == 1 ? [key] : [],
                               walking: mode == 2 ? [key] : [])
    precondition(scene.centers() == scene.centers(initial))
}
var slotted = pair
for i in slotted.indices {
    slotted[i].x = town.x; slotted[i].y = town.y
    slotted[i].siege = SiegeMarker(city: town, attacking: i == 0, rank: 0)
}
_ = scene.layout(slotted)
precondition(scene.centers()[0].x > 270 && scene.centers()[1].x < 130)
checkHits()
print("PASS moving, arrivals, city marches, crossing, embarked, retreat and fleet exclusions, intact city slots")

var solver = ContactMarkerLayout()
var offsets = [Point](repeating: .zero, count: 2)
for i in pair.indices { solver.add(index: i, key: pair[i].key, position: Point(pair[i].x, pair[i].y), selected: false) }
solver.resolve(camera: lens, icon: Float(scene.mapIconPoints), offsets: &offsets)
precondition(offsets != [.zero, .zero])
for i in 0..<240 { precondition(!solver.needsLayout(camera: lens.panned(dx: Double(i), dy: 24))) }
precondition(solver.needsLayout(camera: lens.oriented(heading: 0.2, pitch: 0)))
var zoomed = lens
zoomed.scale *= 1.1
precondition(solver.needsLayout(camera: zoomed))
var last = Point.zero, peak: Float = 0
for step in 0...1400 {
    scene.camera.scale = 1 + Double(step) * 0.005
    _ = scene.layout(pair)
    let p = scene.lastEvaluatedSprites[0].spread * Float(scene.mapIconPoints)
    peak = max(peak, hypot(p.x - last.x, p.y - last.y))
    last = p
}
precondition(peak < 0.2)
print("PASS 240 pans, 1401 zoom samples, maximum correction step (pt)", peak)

// A real same-cell pair pointing against the spiral used to swap sides as
// the two offsets cancelled. Stress both sides of that zoom level.
let spiral = ArmyMapLOD.offset(1)
let opposite = -spiral * (1.1 / hypot(spiral.x, spiral.y))
var opposed = pair
opposed[0].x = 0; opposed[0].y = 0
opposed[1].x = opposite.x; opposed[1].y = opposite.y
last = .zero; peak = 0
for step in 0...2800 {
    scene.camera = MapCamera(centerX: 0, centerY: 0, scale: 1 + Double(step) * 0.005)
    let baseline = scene.layout(opposed)
    precondition(baseline == [.zero, spiral])
    let p = scene.lastEvaluatedSprites[0].spread * Float(scene.mapIconPoints)
    peak = max(peak, hypot(p.x - last.x, p.y - last.y))
    last = p
}
precondition(peak < 0.2)
print("PASS 2801 opposed-spiral zoom samples, maximum correction step (pt)", peak)

// Two columns with sufficient room between rows. The corresponding member
// lies half a roster away after sorting by world X, despite being the only
// neighbor within a token. Include camera turns, pitch, and an outlying unit.
func columns(_ count: Int, slope: Float) -> [ArmySprite] {
    (0..<count).map { i in
        let y = Float(i % (count / 2) - count / 4) * 9
        var sprite = unit(i, 603, 1311)
        sprite.x += (i < count / 2 ? -1.2 : 1.2) + y * slope
        sprite.y += y
        return sprite
    }
}
var checked = 0, hits = 0
for count in [64, 216, 1000] {
    for slope: Float in [0, 0.001] {
        var both = columns(count, slope: slope)
        if slope != 0 { both.append(unit(count, 90000, 1311)) }
        for heading in [0.0, 0.67, 1.57, -2.15] {
            scene.camera = lens.oriented(heading: heading, pitch: 0.5)
            let raw = scene.layout(both)
            let baseline = scene.centers(raw)
            let current = scene.centers()
            for i in 0..<(count / 2) {
                let gap = baseline[i] - baseline[i + count / 2]
                let actual = current[i] - current[i + count / 2]
                precondition(hypot(gap.x, gap.y) < 15 && hypot(actual.x, actual.y) > 29)
                checked += 1
            }
            let report = Tour.cityContactAudit(scene)
            let visible = report["sampled"] as! Int
            precondition(visible >= 2 && report["nearestHitMatches"] as? Int == visible)
            precondition(report["pairsUnderOneIcon"] as? Int == 0)
            hits += visible
            _ = scene.layout(both.reversed())
            precondition(Array(scene.centers().reversed()) == current)
        }
    }
}
print("PASS vertical / inclined columns, separation and reversed roster", checked, "pairs,", hits, "submitted taps")

// Crossing a row boundary, even at a turn through 45 degrees, must preserve
// ordering and produce no step larger than normal pinch/rotation travel.
let rows = columns(64, slope: 0.001)
// At less than half a token between adjacent anchors, recomputing the axis
// after each correction used to swap rows even on a subpixel pinch.
let packed = (0..<216).map { i -> ArmySprite in
    var s = unit(i, 603, 1311)
    s.x = Float(i % 12) * 2.2
    s.y = Float(i / 12) * 2.2
    return s
}
// Joining/leaving at the far edge of the padded frustum cannot change how
// stationary neighbors are separated. Include the former 25/26 cutoff.
var remoteStep: Float = 0
for count in [4, 25, 64] {
    for shared in [false, true] {
        var group = Array(packed.prefix(count))
        if shared {
            for i in group.indices { group[i].x = 0; group[i].y = 0 }
        }
        for heading in [0.0, 0.67, 1.57, -2.15] {
            scene.camera = MapCamera(centerX: 0, centerY: 0, scale: 5.5)
                .oriented(heading: heading, pitch: 0.46)
            _ = scene.layout(group)
            let local = scene.centers()
            for far in [Point(500,100), Point(-500,100), Point(0,500)] {
                var arrival = unit(9999, 603, 1311)
                arrival.x = far.x; arrival.y = far.y
                _ = scene.layout(group + [arrival])
                let changed = scene.centers()
                for i in local.indices {
                    let d = changed[i] - local[i]
                    remoteStep = max(remoteStep, hypot(d.x, d.y))
                }
            }
        }
    }
}
precondition(remoteStep < 0.01)
print("PASS remote join / leave, packed and shared anchors, maximum correction step (pt)", remoteStep)
for group in [rows, packed] {
    var saved = [Point]()
    peak = 0
    for step in 0...600 {
        let z = 4.5 + Double(step) * 0.005
        scene.camera = MapCamera(centerX: 12, centerY: 19, scale: z)
            .oriented(heading: Double(step) * 0.0025, pitch: 0.46)
        _ = scene.layout(group)
        let spreads = scene.lastEvaluatedSprites.map { $0.spread * Float(scene.mapIconPoints) }
        for i in saved.indices {
            let delta = spreads[i] - saved[i]
            peak = max(peak, hypot(delta.x, delta.y))
        }
        saved = spreads
    }
    precondition(peak < 0.25)
    print("PASS", group.count, "units, 601 pinch and turn frames, maximum correction step (pt)", peak)
}

// Measured centres from 812/20e-city at 3x. These are displayed
// coordinates, not reconstructed simulation positions or a saved game.
let cityLens = MapCamera(centerX: 1367.70666503906, centerY: 499.563323974609, scale: 5.5)
let centers812: [(Double, Double)] = [
    (553, 1164), (504, 1305), (530.5, 1306), (568, 1344), (532, 1393), (580, 1382),
    (604, 1425), (598, 1245), (689, 1241), (721, 1283), (700, 1328), (690, 1382)
]
let city812 = Point(Float(cityLens.centerX), Float(cityLens.centerY))
let field812 = centers812.enumerated().map { i, pixel -> ArmySprite in
    let p = cityLens.toWorld(x: pixel.0 / 3, y: pixel.1 / 3, viewport: (402, 874))
    var u = unit(i, 603, 1311)
    u.x = Float(p.x); u.y = Float(p.y); u.nation = i < 7 ? 1 : 2
    return u
}
scene.camera = cityLens
_ = scene.layout(field812)
for i in field812.indices { scene.lastEvaluatedSprites[i].spread = .zero }
let screen812 = Tour.cityContactAudit(scene)
precondition(screen812["pairsUnderOneIcon"] as? Int == 11)
precondition(abs((screen812["minCenterDistanceInIcons"] as! Double) - 0.328) < 0.001)
var mixed812 = field812
for i in [0, 1, 2, 3, 4, 6] {
    mixed812[i].siege = SiegeMarker(city: city812, attacking: i > 2, rank: i % 3)
}
var worstSelection: Float = 0
for (kind, formation) in [("field", field812), ("mixed gate and field", mixed812)] {
    var previous = [Point]()
    var weakest = Double.infinity
    var stepPeak: Float = 0
    for step in 0...1000 {
        scene.camera = MapCamera(centerX: cityLens.centerX, centerY: cityLens.centerY,
                                 scale: 4.5 + Double(step) * 0.005)
            .oriented(heading: Double(step) * 0.0025, pitch: 0.46)
        _ = scene.layout(formation)
        let submitted = scene.centers()
        for i in previous.indices {
            let d = submitted[i] - previous[i]
            stepPeak = max(stepPeak, hypot(d.x, d.y))
        }
        previous = submitted
        weakest = min(weakest, Double(minimum(submitted)) / scene.mapIconPoints)
        if step % 25 != 0 { continue }
        checkHits()
        var selected = formation
        selected[(step / 25) % selected.count].selected = true
        _ = scene.layout(selected)
        checkHits()
        for (i, point) in scene.centers().enumerated() {
            let d = point - submitted[i]
            worstSelection = max(worstSelection, hypot(d.x, d.y))
        }
    }
    scene.camera = cityLens
    _ = scene.layout(formation)
    let result = Tour.cityContactAudit(scene)
    precondition(result["pairsUnderOneIcon"] as? Int == 0 && result["nearestHitMatches"] as? Int == 12)
    precondition(weakest >= 1 && stepPeak < 2 && worstSelection < 0.001)
    print("PASS 812/20e", kind, "gap at 5.5x", result["minCenterDistanceInIcons"]!,
          "1001 pinch/turn frames min gap", weakest, "max step / selection pt", stepPeak, worstSelection)
}
for count in [13, 18, 24, 32, 216] {
    let army = (0..<count).map { i -> ArmySprite in
        var u = unit(i, 603, 1311)
        u.x = city812.x; u.y = city812.y; u.nation = 0
        u.siege = SiegeMarker(city: city812, attacking: false, rank: i)
        return u
    }
    _ = scene.layout(army)
    checkHits()
    let pts = scene.centers()
    let gap = Double(minimum(pts)) / scene.mapIconPoints
    if count <= 32 { precondition(gap >= 1.15) }
    _ = scene.layout(army.reversed())
    precondition(Array(scene.centers().reversed()) == pts)
    print("PASS", count, "defenders, taps, boxes, order, min centre gap", gap)
}

for (n, gap) in [(4, 2.2), (24, 2.2), (216, 2.2), (1000, 2.2), (1000, 30.0)] {
    let names = (0..<n).map { "army-\($0)" }
    let positions = (0..<n).map { Point(Float($0 % 12) * Float(gap), Float($0 / 12) * Float(gap)) }
    var corrections = [Point](repeating: .zero, count: n)
    var times = [Double](), checksum: Float = 0
    var none = [SiegeMarker.Projection]()
    for sample in 0..<501 {
        let start = DispatchTime.now().uptimeNanoseconds
        solver.begin()
        for i in 0..<n {
            corrections[i] = .zero
            solver.add(index: i, key: names[i], position: positions[i], selected: false)
        }
        solver.resolve(camera: lens, icon: 27, offsets: &corrections)
        solver.settle(offsets: &corrections, sieges: [], projections: &none)
        let duration = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6
        checksum += corrections[sample % n].x
        if sample > 0 { times.append(duration) }
    }
    times.sort()
    precondition(checksum.isFinite)
    if gap > 20 { precondition(corrections.allSatisfy { $0 == .zero }) }
    print("CPU marker pass only", n, "contacts, map gap", gap, "median / P95 ms", times[249], times[474], "checksum", checksum)
}
"""

if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="lgj-stack-") as tmp:
        main = Path(tmp) / "main.swift"
        binary = Path(tmp) / ("probe.exe" if os.name == "nt" else "probe")
        main.write_text(program(Path(__file__).resolve().parents[1]), encoding="utf-8")
        subprocess.run([os.environ.get("SWIFTC", "swiftc"), "-swift-version", "5", "-O",
                        str(main), "-o", str(binary)], check=True)
        subprocess.run([str(binary)], check=True)
