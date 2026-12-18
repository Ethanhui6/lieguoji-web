"""Project the production badge loop into a CPU-only Swift test, replacing Metal and font calls."""
import os
from pathlib import Path
import subprocess
import tempfile
from check_map_render import symbol


def source(root):
    def read(path):
        return (root / path).read_text(encoding="utf-8-sig")

    render = read("Render/MapRenderer.swift")
    draw = read("Render/MapRenderer+DrawPass.swift")
    labels = read("Render/MetalLabelRenderer.swift")
    if "△" in labels or "emitSummits(" in labels or "showSummits:" in draw:
        raise ValueError("Unnamed summits must read as relief, never as repeated glyphs.")
    start = draw.index("                if stage >= 0.99 && showArmies && showTroopBadges")
    end = draw.index("                ml.drawRegionalLabels", start)
    if "troopBadgeRevision &+= 1" not in symbol(render, "func rebuildArmies("):
        raise ValueError("Interpolated movement must invalidate troop positions.")
    if symbol(labels, "func drawCities(").count("resetCityTextGrid()") != 2:
        raise ValueError("Check the hidden and re-layout paths for city obstacles.")
    roster = render[render.index("    var garrisons: [String: GarrisonRoster.Strength]"):
                    render.index("    private var badgeCacheDirty")]
    geo = "Core/Sources/LieguojiCore/02_GeographyGIS/"
    return "\n".join([
        read(geo + "MapCamera.swift"), read(geo + "MapLODLayout.swift"),
        read("Render/SiegeFormationLayout.swift"), read("Render/SiegeMarker.swift"),
        symbol(read(geo + "MapPalette.swift"), "public struct RGB:"),
        read("Render/MountainClusterPolicy.swift"),
        read("Render/TroopBadgePolicy.swift"), read("Render/TroopBadgeGroups.swift"), read("Render/TroopSummaryLayout.swift"),
        read("Render/MapAnnotationLayout.swift").replace("import LieguojiCore", ""),
        read("Render/TroopGlyphCache.swift"), read("Render/MetalLabelTerrain.swift"), STUBS,
        symbol(labels, "struct TroopBadgeInput {"),
        symbol(labels, "struct TroopFrame:"),
        symbol(labels, "private func resetCityTextGrid(").replace("private func", "func"),
        symbol(labels, "func clearTroopBadges("), symbol(labels, "func beginTroopPass("),
        symbol(labels, "func reserveTroopMarker("),
        symbol(labels, "var combatObstacles:"), symbol(labels, "func reserveUnbadgedSieges("),
        symbol(labels, "func overlapsTroops("),
        symbol(labels, "private struct RegionalRun").replace("private struct", "struct"),
        symbol(labels, "private func visibleRanges(").replace("private func", "func"),
        symbol(labels, "private func drawBuffer("),
        symbol(labels, "func troopGroup(at point:"), symbol(labels, "func drawTroopBadges("),
        "}", FIXTURE, roster, symbol(render, "struct DenseBadge {"),
        symbol(render, "func rebuildBadgeCacheIfNeeded()"),
        symbol(render, "struct TroopProjection {"), "var submittedTroops: TroopProjection?",
        symbol(render, "func recordTroopProjection(viewport:"),
        symbol(render, "func renderedTroopGroup(at point:"),
        START_FRAME,
        draw[start:end].replace(
            "scratchTroopBadges.removeAll(keepingCapacity: true)",
            "projections += 1; scratchTroopBadges.removeAll(keepingCapacity: true)",
            1,
        ),
        "}}", TESTS,
    ])


STUBS = r"""
typealias MTLCommandBuffer = Int
typealias MTLBuffer = [Float]
final class MTLRenderCommandEncoder {
    enum Kind { case triangle }
    var bound = MTLBuffer(), drawn = MTLBuffer()
    func drawPrimitives(type: Kind, vertexStart: Int, vertexCount: Int) {
        precondition(drawn.isEmpty && vertexStart == 0 && vertexCount == bound.count)
        drawn = bound
    }
}
final class MapBufferPool {
    var buffer: MTLBuffer?
    var reads = [Int]()
    func recordRead(in command: Int) { reads.append(command) }
}
struct GlyphEntry { let advanceEm: Float = 0.6 }
struct PassParams { let revealAlpha: Float; let nameScale: Float }
final class MetalLabelRenderer {
    var hasTroopBadges = false, isInteracting = false, accepted = true
    var troopFrame: TroopFrame?
    var siegeMarkerFrame: TroopFrame?
    var annotationFrame: TroopFrame?
    var obstacleRevision: UInt64 = 0
    var geoTextGrid = MapLODLayout.SpatialGrid()
    var troopVertexCount = 0
    var scratchVerts = MTLBuffer()
    var troopGlyphCache = TroopGlyphCache<(entries: [GlyphEntry], widthEm: Float)>()
    var glyphs: [Character: GlyphEntry] = [:]
    let troopPool = MapBufferPool()
    var uploads = 0, rollover = false
    var missing: Character?
    var cityTextGrid = MapLODLayout.SpatialGrid()
    var troopOccupiedGrid = MapLODLayout.SpatialGrid(cellSize: 36)
    var singleBadgeHits: [(rect: CGRect, key: String)] = []
    var aboveLastFrame = Set<String>(), aboveThisFrame = Set<String>()
    var troopLayout = TroopSummaryLayout()
    var revealAlpha: Float = 1
    var log = [Float]()
    func ensureGlyph(_ ch: Character) -> GlyphEntry? {
        if rollover { troopGlyphCache.removeAll(keepingCapacity: true); rollover = false }
        guard ch != missing else { return nil }
        return GlyphEntry()
    }
    func emitPill(worldX: Float, worldY: Float, cxPx: Float, cyPx: Float, wPx: Float, hPx: Float,
                  r: Float, g: Float, b: Float, a: Float) {
        scratchVerts += [worldX, worldY, cxPx, cyPx, wPx, hPx, r, g, b, a]
    }
    func emitGlyphEntries(_ entries: [GlyphEntry], totalAdv: Float, worldX: Float, worldY: Float,
            pxOffsetX: Float, pxOffsetY: Float, fontSizePx: Float, letterSpacingEm: Float,
            fillR: Float, fillG: Float, fillB: Float, alpha: Float, haloStrength: Float) {
        precondition(max(fillR, fillG, fillB) < 0.22 && haloStrength == 0)
        log.append(worldX)
    }
    func bindBuffer(_ buffer: MTLBuffer, encoder: MTLRenderCommandEncoder, uniforms: inout Int,
                    params: inout PassParams) {
        precondition(params.revealAlpha == revealAlpha && params.nameScale == 1)
        encoder.bound = buffer
    }
    func submit(pool: MapBufferPool, encoder: MTLRenderCommandEncoder, commandBuffer: Int,
                uniforms: inout Int, params: inout PassParams) -> Bool {
        guard accepted else { return false }
        uploads += 1
        pool.buffer = scratchVerts
        drawBuffer(scratchVerts, count: scratchVerts.count, pool: pool, encoder: encoder,
                   commandBuffer: commandBuffer, uniforms: &uniforms, params: &params)
        return true
    }
    func allowsRegionalName(at p: CGPoint) -> Bool {
        let x = Float(p.x), y = Float(p.y)
        var drawn = false
        let box = MapLODLayout.ScreenRect(minX: x-1, maxX: x+1, minY: y-1, maxY: y+1)
        visibleRanges([.init(vertices: 0..<6, box: box)]) { _ in drawn = true }
        return drawn
    }
"""

FIXTURE = r"""
final class MapRenderer {
    struct Terrain { var elevation = [44] }
    struct Picker { func cell(atX: Float, y: Float) -> Int? { 0 } }
    var map = Terrain(), settlementPicker: Picker?
    typealias Uniforms = Int
    struct ArmySprite {
        var army: Int, key: String
        var selected = false, fighting = false, retreating = false, embarked = false
        var manual = false, crossing = false, reorganizing = false
        var cityProvince: Int? = 7
        var nation = 1
    }
    let metalLabels: MetalLabelRenderer? = MetalLabelRenderer()
    var viewKey = "military"
    var showArmies = true, showTroopBadges = true, compactArmies = false
    var camera = MapCamera(centerX: 0, centerY: 0, scale: 1.4)
    var lastViewportSize = CGSize(width: 400, height: 500)
    var mapIconPoints: Double = 20, stage = 1.0, reveal = 1.0
    var projections = 0, frameID = 0
    var troopBadgeRevision: UInt64 = 0
    let encoder = MTLRenderCommandEncoder()
    var badgeCacheDirty = true
    var spriteBadgeCache: [DenseBadge?] = []
    var scratchTroopBadges: [MetalLabelRenderer.TroopBadgeInput] = []
    var scratchProjectedTroops: [MapAnnotationLayout.ProjectedTroop] = []
    var armySprites: [ArmySprite] = []
    var lastEvaluatedSprites: [(spriteIdx: Int, sprite: ArmySprite, pos: SIMD2<Float>, spread: SIMD2<Float>)] = []
    func currentVisibleWorldRect(paddingMultiplier: Double) -> CGRect { projections += 1; return .null }
    // Each rendered plate is followed by its track and bar. Sample the actual
    // submitted centre, not a duplicate of the layout's lift/priority logic.
    func pillCenter(_ index: Int) -> CGPoint {
        let v = encoder.drawn, i = index * 30
        let anchor = camera.toScreen(x: Double(v[i]), y: Double(v[i+1]),
                                     viewport: (Double(lastViewportSize.width), Double(lastViewportSize.height)))
        return CGPoint(x: anchor.x + Double(v[i+2]), y: anchor.y + Double(v[i+3]))
    }
    func add(_ a: ArmySprite, x: Float, y: Float = 0) {
        lastEvaluatedSprites.append((armySprites.count, a, SIMD2(x,y), .zero))
        armySprites.append(a)
        troopBadgeTexts[a.key] = "900"
        troopBadgeRatios[a.key] = 0.9
        garrisons[a.key] = .init(count: 900, capacity: 1000)
    }
"""
START_FRAME = r"""
    func frame() {
        frameID += 1
        defer { recordTroopProjection(viewport: lastViewportSize, markers: true, badges: showTroopBadges) }
        let ml = metalLabels!, size = lastViewportSize, buffer = frameID
        encoder.drawn = []
        var u = 0
        ml.hasTroopBadges = false
        ml.log.removeAll()
        scratchProjectedTroops.removeAll(keepingCapacity: true)
        let icon = Float(mapIconPoints)
        for (index, item) in lastEvaluatedSprites.enumerated() where item.sprite.army > -100_000 {
            if let projected = MapAnnotationLayout.projectTroop(
                spriteIdx: index, worldX: item.pos.x, worldY: item.pos.y,
                spreadX: item.spread.x, spreadY: item.spread.y,
                markerSize: item.sprite.selected ? icon * 1.3 : icon, camera: camera, viewport: size) {
                scratchProjectedTroops.append(projected)
            }
        }
"""
TESTS = r"""
var clusters = MapMarkerGroups()
clusters.begin(enabled: true, zoom: 1.4)
clusters.add(0, nation: 2, naval: false, position: .zero)
clusters.add(1, nation: 2, naval: false, position: SIMD2(10,0))
clusters.add(2, nation: 2, naval: true, position: SIMD2(10,0))
clusters.add(3, nation: 1, naval: false, position: SIMD2(10,0))
clusters.add(4, nation: 2, naval: false, position: SIMD2(16,0))
clusters.finish(icon: 18) { String($0) }
precondition(clusters.hidden == [1] && clusters.leaders == [0] && clusters.followers["0"] == ["1"])
precondition(!clusters.needsUpdate(enabled: true, zoom: 1.42))
precondition(clusters.needsUpdate(enabled: true, zoom: 1.7))
clusters.begin(enabled: false, zoom: 1.4)
precondition(clusters.scale == 0 && clusters.followers.isEmpty && clusters.hidden.isEmpty)
let atlas = MapRenderer()
atlas.viewKey = ""
atlas.add(.init(army: 0, key: "ordinary"), x: 0)
atlas.add(.init(army: 1, key: "retreat", retreating: true), x: 15)
atlas.add(.init(army: 2, key: "focus", selected: true), x: -65)
atlas.add(.init(army: 3, key: "fight", fighting: true), x: 65)
atlas.frame()
precondition(atlas.metalLabels!.log == [-65, 65])
atlas.viewKey = "military"
atlas.compactArmies = true
atlas.lastViewportSize = CGSize(width: 844, height: 390)
atlas.frame()
precondition(atlas.metalLabels!.log.count == 4)
atlas.viewKey = ""
atlas.frame()
precondition(atlas.metalLabels!.log == [-65, 65])
let r = MapRenderer(), ml = r.metalLabels!
r.add(.init(army: 0, key: "a"), x: 0)
r.add(.init(army: 1, key: "b"), x: 15)
r.add(.init(army: 2, key: "c", selected: true), x: -65)
r.add(.init(army: 3, key: "d", fighting: true), x: 65)
r.frame()
let tap = CGPoint(x: 200, y: 270)
precondition(ml.log == [-65,65,0])
precondition(r.renderedTroopGroup(at: r.pillCenter(0))?.map(\.key) == ["c"])
precondition(r.renderedTroopGroup(at: r.pillCenter(1))?.map(\.key) == ["d"])
precondition(r.renderedTroopGroup(at: r.pillCenter(2))?.map(\.key) == ["a","b"])
precondition(r.renderedTroopGroup(at: tap)?.map(\.key) == ["a","b"])
precondition(r.renderedTroopGroup(at: CGPoint(x: 200, y: 250)) == nil)
let first = r.encoder.drawn
precondition(!first.isEmpty)
// A warm paper stock remains legible on dark and saturated map colours.
for i in stride(from: 0, to: first.count, by: 30) {
    precondition(first[i+6] > first[i+7] && first[i+7] > first[i+8])
    precondition(first[i+8] >= 0.78 && first[i+9] >= 0.90)
}
for _ in 1..<240 {
    r.frame()
    precondition(r.encoder.drawn == first && ml.log.isEmpty)
    precondition(r.renderedTroopGroup(at: tap)?.map(\.key) == ["a","b"])
    precondition(!ml.allowsRegionalName(at: tap))
}
precondition(ml.uploads == 1 && r.projections == 1 && ml.troopPool.reads == Array(1...240))
r.armySprites.swapAt(0,1)
precondition(r.renderedTroopGroup(at: tap)?.map(\.key) == ["a","b"])
r.armySprites.swapAt(0,1)
let savedLens = r.camera
r.camera = MapCamera(centerX: 56, centerY: 22, scale: 23).oriented(heading: 1.8, pitch: 0.65)
precondition(r.renderedTroopGroup(at: tap)?.map(\.key) == ["a","b"])
r.lastViewportSize.width += 1
precondition(r.renderedTroopGroup(at: tap) == nil)
r.lastViewportSize.width -= 1
r.camera = savedLens
print("PASS submitted badge hit survives a pending camera and rejects resized view")
ml.troopPool.buffer = nil
ml.accepted = false
r.frame()
precondition(r.renderedTroopGroup(at: tap) == nil && ml.allowsRegionalName(at: tap))
ml.accepted = true
r.frame()
precondition(r.encoder.drawn == first && ml.uploads == 2)
r.camera.scale = 2.5
r.frame()
precondition(ml.log == [-65,65,0,15] && r.renderedTroopGroup(at: tap)?.map(\.key) == ["a"])
r.camera.scale = 1.0
r.frame()
precondition(ml.log == [-65,65,0] && r.renderedTroopGroup(at: tap)?.count == 2)
r.compactArmies = true
r.frame()
precondition(r.renderedTroopGroup(at: r.pillCenter(0))?.map(\.key) == ["c"])
precondition(r.renderedTroopGroup(at: r.pillCenter(1))?.map(\.key) == ["d"])
precondition(r.renderedTroopGroup(at: r.pillCenter(2))?.map(\.key) == ["a","b"])
let compact = MapRenderer()
compact.compactArmies = true
compact.camera.scale = 0.7
compact.add(.init(army: 0, key: "retreat", retreating: true), x: 0)
compact.garrisons = [:]
compact.frame()
precondition(compact.renderedTroopGroup(at: compact.pillCenter(0))?.map(\.key) == ["retreat"])
precondition(!TroopBadgePolicy(width: 0, height: 42, scale: 0.5, compact: true, iconPixels: 18).valid)
print("PASS compact portrait priority, retreat, garrison and matching taps")
let ridge = MapRenderer()
for index in 0..<8 {
    ridge.add(.init(army: index, key: "ridge-\(index)"), x: index.isMultiple(of: 2) ? 0 : 9.5,
              y: Float(index / 2) * 36 - 54)
}
ridge.camera.scale = 2.8
ridge.frame()
precondition(ridge.metalLabels!.troopLayout.members.isEmpty)
ridge.settlementPicker = .init()
for step in 0...120 {
    ridge.camera.scale = 2.6 - 0.6 * cos(Double(step) * .pi / 30)
    ridge.frame()
    let renderer = ridge.metalLabels!
    precondition(renderer.log.count == 4 && renderer.troopLayout.collect().count == 4)
    for pair in 0..<4 {
        let keys = ridge.renderedTroopGroup(at: ridge.pillCenter(pair))?.map(\.key)
        precondition(keys == ["ridge-\(2 * pair)", "ridge-\(2 * pair + 1)"])
    }
    if ridge.camera.scale > 3.1 { precondition(renderer.troopLayout.collect(radius: 26).isEmpty) }
}
ridge.camera.scale = 3.26
ridge.frame()
precondition(ridge.metalLabels!.troopLayout.members.isEmpty)
print("PASS mountain pinch 2.0-3.2x: 121 frames, 484 exact group taps, exit at 3.26x")
r.compactArmies = false
r.showTroopBadges = false
r.frame()
precondition(ml.log.isEmpty && r.renderedTroopGroup(at: tap) == nil && ml.allowsRegionalName(at: tap))
r.showTroopBadges = true
r.camera.scale = 1.4
r.frame()
precondition(r.encoder.drawn == first)
// Every invalidation below must immediately paint a new layout, then produce
// identical geometry without another projection or upload on the next request.
func changed(_ mutate: () -> Void) {
    let previous = ml.uploads, projected = r.projections
    mutate()
    r.frame()
    let changed = r.encoder.drawn
    precondition(!changed.isEmpty && !ml.log.isEmpty)
    r.frame()
    precondition(r.encoder.drawn == changed && ml.log.isEmpty)
    precondition(ml.uploads == previous + 1 && r.projections == projected + 1)
}
let upper = CGPoint(x: 200, y: 230)
changed {
    ml.resetCityTextGrid()
    ml.cityTextGrid.insert(.init(minX: 192, maxX: 208, minY: 264, maxY: 276))
}
precondition(r.renderedTroopGroup(at: tap) == nil && r.renderedTroopGroup(at: upper)?.count == 2)
precondition(ml.allowsRegionalName(at: tap) && !ml.allowsRegionalName(at: upper))
changed { ml.resetCityTextGrid() }
precondition(ml.allowsRegionalName(at: tap) && !ml.allowsRegionalName(at: upper))
changed {
    ml.resetCityTextGrid()
    ml.cityTextGrid.insert(.init(minX: 192, maxX: 208, minY: 220, maxY: 237))
}
precondition(!ml.allowsRegionalName(at: tap) && ml.allowsRegionalName(at: upper))
changed { ml.resetCityTextGrid() }
changed { r.troopBadgeColors["a"] = RGB(0.91, 0.53, 0.08) }
precondition(r.encoder.drawn != first)
changed { r.troopBadgeRatios["c"] = 0.2 }
changed { r.troopBadgeTexts["d"] = "4187" }
changed { r.garrisons["a"] = .init(count: 410, capacity: 1000) }
changed { r.garrisons.removeAll() }
precondition(r.renderedTroopGroup(at: tap)?.map(\.key) == ["a"])
changed {
    r.garrisons["a"] = .init(count: 900, capacity: 1000)
    r.garrisons["b"] = .init(count: 900, capacity: 1000)
}
precondition(r.renderedTroopGroup(at: tap)?.count == 2)
changed { r.lastEvaluatedSprites[1].pos.x = 35; r.troopBadgeRevision &+= 1 }
precondition(r.renderedTroopGroup(at: tap)?.map(\.key) == ["a"])
changed { r.lastEvaluatedSprites[1].pos.x = 15; r.troopBadgeRevision &+= 1 }
changed { r.mapIconPoints = 22 }
changed { r.lastViewportSize.width = 412 }
changed { r.camera.centerY = 1 }
changed { r.camera = r.camera.oriented(heading: 0.19, pitch: 0.22) }
precondition(r.renderedTroopGroup(at: r.pillCenter(0))?.map(\.key) == ["c"])
changed { r.lastEvaluatedSprites[2].spread = SIMD2(0.9, -0.6); r.troopBadgeRevision &+= 1 }
precondition(r.renderedTroopGroup(at: r.pillCenter(0))?.map(\.key) == ["c"])
changed { ml.revealAlpha = 0.98 }
changed { ml.isInteracting = true }
changed { ml.isInteracting = false }
changed { ml.troopGlyphCache.removeAll(keepingCapacity: true) }
changed { ml.troopPool.buffer = nil }
// The incomplete pass still draws existing labels, but it must recover the
// missing one when the font becomes available without any further world edit.
ml.missing = "X"
r.troopBadgeTexts["c"] = "X"
r.frame()
precondition(!ml.log.isEmpty && !ml.log.contains(-65))
changed { ml.missing = nil }
ml.rollover = true
r.troopBadgeTexts["d"] = "Y"
r.frame()
precondition(!ml.rollover && r.encoder.drawn.isEmpty && !ml.hasTroopBadges && ml.troopLayout.members.isEmpty)
changed {}
for hidden in 1..<4 {
    switch hidden {
    case 1: r.showArmies = false
    case 2: r.showTroopBadges = false
    default: r.stage = 0.6
    }
    r.frame()
    precondition(r.encoder.drawn.isEmpty && !ml.hasTroopBadges && ml.troopLayout.members.isEmpty)
    precondition(ml.combatObstacles == nil)
    changed { r.lastViewportSize = CGSize(width: 412, height: 500); r.compactArmies = false; r.showArmies = true; r.showTroopBadges = true; r.stage = 1 }
}
let nextWorld = MapRenderer()
nextWorld.add(.init(army: 0, key: "newA"), x: 0)
nextWorld.add(.init(army: 1, key: "newB"), x: 15)
nextWorld.frame()
precondition(nextWorld.renderedTroopGroup(at: tap)?.map(\.key) == ["newA", "newB"])
precondition(nextWorld.metalLabels!.uploads == 1)
do {
    let labels = nextWorld.metalLabels!
    let oldPoint = nextWorld.pillCenter(0)
    nextWorld.showTroopBadges = false
    nextWorld.frame()
    precondition(labels.combatObstacles == nil)
    let icon = Float(nextWorld.mapIconPoints)
    let view = SiegeMarker.View(camera: nextWorld.camera, viewport: nextWorld.lastViewportSize, icon: icon)
    let marker = SiegeMarker.Projection(marker: .init(city: .zero, attacking: true, rank: 0),
                                       position: .zero, selected: false, view: view)
    labels.reserveUnbadgedSieges([marker], camera: view.camera, viewport: view.viewport, icon: icon, revision: 9)
    let origin = CGPoint(x: view.viewport.width / 2, y: view.viewport.height / 2)
    let displaced = CGRect(x: origin.x + CGFloat(marker.offset!.x * icon) - 1, y: origin.y - 1, width: 2, height: 2)
    precondition(labels.combatObstacles?.revision == 9 && labels.overlapsTroops(displaced))
    precondition(labels.troopGroup(at: oldPoint, camera: view.camera, viewport: view.viewport) == nil)
    precondition(!labels.overlapsTroops(CGRect(x: oldPoint.x - 1, y: oldPoint.y - 1, width: 2, height: 2)))
    labels.clearTroopBadges()
    precondition(labels.combatObstacles == nil && !labels.overlapsTroops(displaced))
}
print("PASS 240 static draws and reads / 1 projection pass / 1 upload, city collisions, motion, roster, colors, glyph recovery, hidden and new world")
// Rebuild the same 190-unit scene independently on every reference frame.
// Compare every pill parameter, one aggregate hit and one place-name per frame.
let retained = MapRenderer(), rebuilt = MapRenderer()
for renderer in [retained, rebuilt] {
    renderer.lastViewportSize = CGSize(width: 390, height: 844)
    for i in 0..<190 {
        let pair = i / 2
        let x = Float(pair % 5 - 2) * 54 + Float(i % 2) * 8
        let y = Float(pair / 5 - 9) * 30
        renderer.add(.init(army: i, key: "a\(i)", cityProvince: pair), x: x, y: y)
    }
}
let center = CGPoint(x: 195, y: 442)
for _ in 0..<240 {
    rebuilt.metalLabels!.clearTroopBadges()
    rebuilt.frame()
    retained.frame()
    precondition(!rebuilt.encoder.drawn.isEmpty && retained.encoder.drawn == rebuilt.encoder.drawn)
    let reference = rebuilt.renderedTroopGroup(at: center)?.map(\.key)
    precondition(reference?.count == 2 && retained.renderedTroopGroup(at: center)?.map(\.key) == reference)
    precondition(!retained.metalLabels!.allowsRegionalName(at: center))
}
precondition(retained.projections == 1 && rebuilt.projections == 240)
precondition(retained.metalLabels!.troopPool.reads == rebuilt.metalLabels!.troopPool.reads)
precondition(retained.metalLabels!.uploads == 1 && rebuilt.metalLabels!.uploads == 240)
print("PASS 190 units, 240/240 identical pill submissions, projection passes and simulated uploads 240 -> 1")
let edge = MapRenderer()
edge.add(.init(army: 1, key: "e"), x: -131)
edge.add(.init(army: 2, key: "f"), x: -116)
edge.frame()
precondition(edge.metalLabels!.log == [-131,-116])
precondition(edge.renderedTroopGroup(at: CGPoint(x: 18, y: 270))?.map(\.key) == ["e"])
for index in 0...8 {
    let t = MapRenderer()
    var s = MapRenderer.ArmySprite(army: 0, key: "g")
    switch index {
    case 0: s.manual = true
    case 1: s.fighting = true
    case 2: s.embarked = true
    case 3: s.crossing = true
    case 4: s.retreating = true
    case 5: s.reorganizing = true
    case 6: s.selected = true
    case 7: s.army = -1
    default: s.nation = 3
    }
    t.add(s,x: 0)
    t.add(.init(army: 1, key: "h"), x: 2)
    t.frame()
    precondition(t.metalLabels!.log.count == 2)
    precondition(t.renderedTroopGroup(at: t.pillCenter(0))?.map(\.key) == ["g"])
    precondition(t.renderedTroopGroup(at: t.pillCenter(1))?.map(\.key) == ["h"])
}
print("PASS production badge layout, draw order, failed submission, fallback, zoom, stable IDs, protected units and camera invalidation")
let crowded = MapRenderer()
crowded.add(.init(army: 1, key: "focus", selected: true), x: 0)
crowded.add(.init(army: 2, key: "blank"), x: 0, y: 16)
crowded.troopBadgeTexts["blank"] = ""
crowded.frame()
let badge = crowded.pillCenter(0)
precondition(badge.y < 250 && crowded.metalLabels!.log == [0])
precondition(crowded.renderedTroopGroup(at: badge)?.map(\.key) == ["focus"])
precondition(crowded.renderedTroopGroup(at: CGPoint(x: badge.x + 15, y: badge.y)) == nil)
precondition(crowded.renderedTroopGroup(at: CGPoint(x: badge.x, y: badge.y + 9)) == nil)
crowded.lastEvaluatedSprites[1].pos.y = 60
crowded.troopBadgeRevision &+= 1
crowded.frame()
precondition(crowded.pillCenter(0) == badge)
crowded.armySprites.removeFirst()
precondition(crowded.renderedTroopGroup(at: badge) == nil)
print("PASS projected single and group hits, marker exclusion, stable side and removed units")
let ridges = MetalLabelTerrain(elevation: [86, 75, 72, 78, 23, 23, 23, 23],
    sites: [8,6, 8,5, 9,6, 8,7, 15,6, 15,5, 16,6, 15,7],
    edges: [(0,1), (0,2), (0,3), (0,-1), (4,5), (4,6), (4,7)],
    cells: { $0 }, cancelled: { false })!
var peaks = 0
ridges.visible(x: 8, y: 6, halfWidth: 1, halfHeight: 1) {
    precondition($0.x == 8 && $0.y == 6 && $0.elevation == 86)
    peaks += 1
    return true
}
precondition(peaks == 1)
ridges.visible(x: 15, y: 6, halfWidth: 2, halfHeight: 2) { _ in preconditionFailure() }
precondition(MetalLabelTerrain.summitAlpha(at: 4.8, elevation: 86) == 0)
precondition(MetalLabelTerrain.summitAlpha(at: 7, elevation: 86) > 0)
precondition(MetalLabelTerrain.summitAlpha(at: 7, elevation: 48) == 0)
precondition(MetalLabelTerrain.summitAlpha(at: 13, elevation: 48) == 1)
print("PASS only high local summits at actual sites, zoom ramp and viewport rejection")
"""


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="lgj-troops-") as tmp:
        main = Path(tmp) / "main.swift"
        binary = Path(tmp) / ("probe.exe" if os.name == "nt" else "probe")
        main.write_text(source(Path(__file__).resolve().parents[1]), encoding="utf-8")
        subprocess.run([os.environ.get("SWIFTC", "swiftc"), "-swift-version", "5", str(main), "-o", str(binary)], check=True)
        subprocess.run([str(binary)], check=True)
