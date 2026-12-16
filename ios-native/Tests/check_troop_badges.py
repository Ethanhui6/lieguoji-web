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
    start = draw.index("                if stage >= 0.99 && showArmies && showTroopBadges")
    end = draw.index("                ml.drawRegionalLabels", start)
    geo = "Core/Sources/LieguojiCore/02_GeographyGIS/"
    return "\n".join([
        read(geo + "MapCamera.swift"), read(geo + "MapLODLayout.swift"),
        symbol(read(geo + "MapPalette.swift"), "public struct RGB:"),
        read("Render/TroopBadgeGroups.swift"), read("Render/TroopSummaryLayout.swift"),
        read("Render/TroopGlyphCache.swift"), STUBS,
        symbol(labels, "struct TroopBadgeInput {"),
        symbol(labels, "func troopGroup(at point:"), symbol(labels, "func drawTroopBadges("),
        "}", FIXTURE, symbol(render, "struct DenseBadge {"),
        symbol(render, "func rebuildBadgeCacheIfNeeded()"),
        symbol(render, "func renderedTroopGroup(at point:"),
        START_FRAME, draw[start:end], "}}", TESTS
    ])


STUBS = r"""
typealias MTLCommandBuffer = Int
typealias MTLRenderCommandEncoder = Int
struct GlyphEntry { let advanceEm: Float = 0.6 }
struct PassParams { let revealAlpha: Float; let nameScale: Float }
final class MetalLabelRenderer {
    var hasTroopBadges = false, isInteracting = false, accepted = true
    var badgeCamera: MapCamera?
    var badgeViewport = CGSize.zero
    var scratchVerts: [Int] = []
    var troopGlyphCache = TroopGlyphCache<(entries: [GlyphEntry], widthEm: Float)>()
    var glyphs: [Character: GlyphEntry] = [:]
    let troopPool = 0
    var cityTextGrid = MapLODLayout.SpatialGrid()
    var troopOccupiedGrid = MapLODLayout.SpatialGrid(cellSize: 36)
    var troopLayout = TroopSummaryLayout()
    let revealAlpha: Float = 1
    var log = [Float]()
    func ensureGlyph(_ ch: Character) -> GlyphEntry? { GlyphEntry() }
    func emitPill(worldX: Float, worldY: Float, cxPx: Float, cyPx: Float, wPx: Float, hPx: Float,
                  r: Float, g: Float, b: Float, a: Float) { scratchVerts.append(1) }
    func emitGlyphEntries(_ entries: [GlyphEntry], totalAdv: Float, worldX: Float, worldY: Float,
            pxOffsetX: Float, pxOffsetY: Float, fontSizePx: Float, letterSpacingEm: Float,
            fillR: Float, fillG: Float, fillB: Float, alpha: Float, haloStrength: Float) { log.append(worldX) }
    func submit(pool: Int, encoder: Int, commandBuffer: Int, uniforms: inout Int, params: inout PassParams) -> Bool { accepted }
"""

FIXTURE = r"""
final class MapRenderer {
    typealias Uniforms = Int
    struct ArmySprite {
        var army: Int, key: String
        var selected = false, fighting = false, retreating = false, embarked = false
        var manual = false, crossing = false, reorganizing = false
        var cityProvince: Int? = 7
        var nation = 1
    }
    let metalLabels: MetalLabelRenderer? = MetalLabelRenderer()
    var showArmies = true, showTroopBadges = true, compactArmies = false
    var camera = MapCamera(centerX: 0, centerY: 0, scale: 1.4)
    var lastViewportSize = CGSize(width: 400, height: 500)
    let mapIconPoints: Double = 20, stage = 1.0, reveal = 1.0
    var badgeCacheDirty = true
    var spriteBadgeCache: [DenseBadge?] = []
    var scratchTroopBadges: [MetalLabelRenderer.TroopBadgeInput] = []
    var armySprites: [ArmySprite] = []
    var lastEvaluatedSprites: [(spriteIdx: Int, sprite: ArmySprite, pos: SIMD2<Float>, spread: SIMD2<Float>)] = []
    var troopBadgeTexts = [String:String](), troopBadgeColors = [String:RGB](), troopBadgeRatios = [String:Float]()
    var garrisons = [String:GarrisonRoster.Strength]()
    func currentVisibleWorldRect(paddingMultiplier: Double) -> CGRect { .null }
    func add(_ a: ArmySprite, x: Float, y: Float = 0) {
        lastEvaluatedSprites.append((armySprites.count, a, SIMD2(x,y), .zero))
        armySprites.append(a)
        troopBadgeTexts[a.key] = "900"
        troopBadgeRatios[a.key] = 0.9
        garrisons[a.key] = .init(count: 900, capacity: 1000)
        badgeCacheDirty = true
    }
"""
START_FRAME = r"""
    func frame() {
        let ml = metalLabels!, size = lastViewportSize, encoder = 0, buffer = 0
        var u = 0
        ml.troopOccupiedGrid.clear()
        ml.hasTroopBadges = false
        ml.troopLayout.clear()
        ml.log.removeAll()
"""
TESTS = r"""
let r = MapRenderer(), ml = r.metalLabels!
r.add(.init(army: 0, key: "a"), x: 0)
r.add(.init(army: 1, key: "b"), x: 15)
r.add(.init(army: 2, key: "c", selected: true), x: -65)
r.add(.init(army: 3, key: "d", fighting: true), x: 65)
r.frame()
let tap = CGPoint(x: 200, y: 270)
precondition(ml.log == [-65,65,0])
precondition(r.renderedTroopGroup(at: tap)?.map(\.key) == ["a","b"])
precondition(r.renderedTroopGroup(at: CGPoint(x: 200, y: 250)) == nil)
r.armySprites.swapAt(0,1)
precondition(r.renderedTroopGroup(at: tap)?.map(\.key) == ["a","b"])
r.armySprites.swapAt(0,1)
r.camera.centerX += 0.1
precondition(r.renderedTroopGroup(at: tap) == nil)
r.camera.centerX = 0
ml.accepted = false
r.frame()
precondition(r.renderedTroopGroup(at: tap) == nil)
ml.accepted = true
r.camera.scale = 2.5
r.frame()
precondition(ml.log == [-65,65,0,15] && r.renderedTroopGroup(at: tap) == nil)
r.camera.scale = 1.0
r.frame()
precondition(ml.log == [0] && r.renderedTroopGroup(at: tap)?.count == 2)
r.showTroopBadges = false
r.frame()
precondition(ml.log.isEmpty && r.renderedTroopGroup(at: tap) == nil)
let edge = MapRenderer()
edge.add(.init(army: 1, key: "e"), x: -131)
edge.add(.init(army: 2, key: "f"), x: -116)
edge.frame()
precondition(edge.metalLabels!.log == [-131,-116])
precondition(edge.renderedTroopGroup(at: CGPoint(x: 18, y: 270)) == nil)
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
    precondition(t.metalLabels!.log.count == 2 && t.renderedTroopGroup(at: tap) == nil)
}
print("PASS production badge layout, draw order, failed submission, fallback, zoom, stable IDs, protected units and camera invalidation")
"""


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="lgj-troops-") as tmp:
        main = Path(tmp) / "main.swift"
        binary = Path(tmp) / ("probe.exe" if os.name == "nt" else "probe")
        main.write_text(source(Path(__file__).resolve().parents[1]), encoding="utf-8")
        subprocess.run([os.environ.get("SWIFTC", "swiftc"), "-swift-version", "5", str(main), "-o", str(binary)], check=True)
        subprocess.run([str(binary)], check=True)
