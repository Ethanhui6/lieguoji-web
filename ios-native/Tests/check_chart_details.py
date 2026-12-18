"""Run the native map detail policies without an iOS view or a Metal device."""
from pathlib import Path
import os
import re
import subprocess
import tempfile

ios = Path(__file__).resolve().parents[1]
def render(name):
    return (ios / "Render" / name).read_text(encoding="utf8")

terrain = render("ForestEdge.swift")
start = terrain.index("enum GroundPatch:")
end = terrain.index("\n}", start) + 2
ground = terrain[start:end]
ground = ground[:ground.index("    init?(_ map:")] + ground[ground.index("    static func drySand"):]
forest = terrain[terrain.index("enum ForestEdge {"):]
ground += "\nenum ForestEdge { typealias V = SIMD3<Float>\n" + forest[forest.index("    static func mesh()"):forest.index("\n}")+2]
shader = render("MapShaders.swift")
assert "a.w == -7.0" in shader and "in.finish.y == -7.0" in shader
# The original 1:4 roller's metal collar is 7.4% down from each end.
# Check symmetric endpoints, continuous joins and a fixed physical width.
assert "min(0.72*r,0.40*total)" in shader and "dist-endSpan) / (2.56*r)" in shader
assert "0.18 + 0.64*mirrorY" in shader and "1.0-along : along, center" in shader
assert "mix(ground,pigment,wet)" in shader and "smoothstep(0.46,0.915,t)" in shader
for r in (3.0, 7.7, 14, 18, 26, 67.2, 84):
    for h in (r/0.054, r*25, r*50, r*175):
        total = h + 1.9*r
        end = min(0.72*r, 0.40*total)
        def shaft(y):
            d = min(y,total-y)
            if d < end:
                u = 0.18*d/end
            else:
                section = (d-end)/(2.56*r)
                grain = 0.18 + 0.64*(1-abs(section % 2-1))
                t = min(1, abs(y-total/2)/r)
                u = 0.5 + (grain-0.5)*t*t*(3-2*t)
            return 1-u if y > total/2 else u
        assert abs(shaft(0.296*r)-0.074) < 1e-6 and abs(shaft(total-0.296*r)-0.926) < 1e-6
        assert abs(shaft(end)-0.18) < 1e-6 and abs(shaft(total-end)-0.82) < 1e-6
        # Mirroring reverses the grain at the ends of the plain wooden section.
        # No interior sample may repeat a brass collar or jump at a tile join.
        assert abs(shaft(end+1.28*r)-0.50) < 1e-6
        assert abs(shaft(end+2.56*r)-0.82) < 1e-6
        samples = [shaft(end + (total-2*end)*i/4096) for i in range(4097)]
        assert min(samples) >= 0.179999 and max(samples) <= 0.820001
        assert all(abs(x+y-1) < 1e-6 for x,y in zip(samples,reversed(samples)))
        assert max(abs(x-y) for x,y in zip(samples,samples[1:])) < 0.75*total/(4096*r)
print("PASS 28 roller aspect ratios, grain scale, collar positions and symmetric cap joins")

# Read the actual zoom endpoints and ink weight. The paired lake material must
# come in as its heavy outline fades. Bare edges and sea shallows keep their ramps.
strand = re.search(r"float lakeStrandCoverage\(float scale\)\s*\{\s*return smoothstep\(([\d.]+),\s*([\d.]+), scale\);", shader)
line = re.search(r"hasLakeBand \? ([\d.]+)\*lakeStrandCoverage\(u.scale\) : 0.25\*focus", shader)
assert strand and line and "tidal ? smoothstep(3.8,13.0,in.scale) : lakeStrandCoverage(in.scale)" in shader
assert "bool hasLakeBand = u.pad3 == 1.0 || u.pad3 == 3.0;" in shader
low, high = map(float, strand.groups())
fade = float(line.group(1))
assert 3.8 <= low < high <= 8.4 and 0.75 <= fade <= 0.80
def strand_weights(scale):
    t = min(1, max(0, (scale-low)/(high-low)))
    body = t*t*(3-2*t)
    return body, 1-fade*body
previous = strand_weights(0)
for step in range(1, 3401):
    body, ink = strand_weights(step/100)
    assert 0 <= body-previous[0] < 0.004 and 0 <= previous[1]-ink < 0.004
    assert body+ink >= 1 and ink >= 0.19
    previous = body, ink
assert 0.28 < strand_weights(5.5)[0] < 0.35
assert "drawRelief && highland > 0.42" in shader and "1.0 - smoothstep(0.20, 0.42, highland)" in shader
print("PASS 3400 lake zoom steps, fallback ink, tidal and lowland transitions")

swift = """
import Foundation
enum PalaceMesh { struct Vertex { var site: SIMD4<Float>; var paint: SIMD4<Float> } }
""" + ground + """
func density(_ cover: SIMD2<UInt8>, ridge: Bool = false) -> Int {
    (0..<256).compactMap { n in
        GroundPatch.dune.placement(.zero, biome:1, roll:UInt32(n)<<8, phase:0, cover:cover, onRidge:ridge)
    }.count
}
precondition(!GroundPatch.drySand(red:138, green:166, blue:99))
precondition(GroundPatch.drySand(red:196, green:174, blue:141))
precondition(density([0,6]) == 0 && density([3,6]) == 0 && density([6,6], ridge:true) == 0)
precondition((1..<60).contains(density([6,6])))
let mesh = GroundPatch.dune.mesh()
precondition(mesh.count == 72 && mesh.allSatisfy { $0.site.w == -7 && hypot($0.site.x,$0.site.y) <= GroundPatch.dune.radius })
precondition(mesh.contains { $0.site.z == 0.16 } && mesh.allSatisfy { (0...0.16).contains($0.site.z) })
print("PASS dry contiguous terrain, no ridge/green outliers, 24 sand triangles, eligible samples", density([6,6]))
"""
palette = (ios/"Core/Sources/LieguojiCore/02_GeographyGIS/MapPalette.swift").read_text(encoding="utf8")
ink = render("Ink.swift")
assert "mix(float3(w.y),colours[o.nation].rgb,look.stateAlpha)" in ink
assert "mapMineralDye(" in ink and "mapMineralDye(in.color.rgb, u)" in shader
assert shader.count("mapSeasonFinish(") == 2 and ink.count("mapSeasonFinish(") == 1
finish = shader[shader.index("static float3 mapSeasonFinish"):shader.index("fragment float4 landFragment")]
assert all(token in finish for token in ("u.seasonWeights", "inMoonlightHalf", "weatherShadow", "meltingSnow"))
assert ink.index("if (outAlpha < 0.004)") < ink.index("reliefAtlas.sample")
draw = render("MapRenderer+DrawPass.swift")
for index in (7,8,10):
    assert f"[[texture({index})]]" in ink and f", index: {index})" in draw
assert "MapPalette.srgbToLinear(color.r)" in ink and "setVertexBuffer(colours, offset: 0, index: 6)" in ink
swift += "\nenum Dye {\n" + "\n".join(x for x in palette.splitlines() if any(
    token in x for token in ("public static let stateAlpha:", "public static func heightGray(", "public static func srgbToLinear(", "public static func linearToSrgb("))) + """
}
var cases = 0
for h in Int16(20)...100 {
    let gray = Dye.heightGray(h)
    for channel in 0...255 {
        let value = Dye.srgbToLinear(Float(channel)/255)
        let target = Dye.linearToSrgb(gray + (value-gray)*Dye.stateAlpha)
        let mixed = gray*(1-Dye.stateAlpha) + value*Dye.stateAlpha
        let actual: Float = mixed <= 0.0031308 ? 12.92*mixed : 1.055*powf(max(0,mixed),1/2.4)-0.055
        precondition(abs(target-actual)<0.00001)
        cases += 1
    }
}
print("PASS height and sRGB channel mixing for political ink", cases)
"""
from check_map_render import symbol
motion = render("MapRenderer.swift").replace("private ", "")
swift += "\ntypealias CFTimeInterval = Double\n" + symbol(motion, "struct TrajectoryClock {")
assert "layerPose: metalLabels == nil ? pinnedFrameTime : nil" in draw
swift += "\n" + symbol(render("MarchGait.swift"), "enum MarchFrame {")
swift += """
do {
    var previous = 1.0
    var old = 1.0
    var jump = 0.0
    for i in 1...240 {
        let now = 1 + Double(i) * 0.060
        let pose = now - (i.isMultiple(of: 2) ? 0.051 : 0.049)
        let legacy = now - pose < 0.050 ? pose : now
        jump = max(jump, legacy-old)
        old = legacy
        let current = MarchFrame.timestamp(now: now, previous: previous, layerPose: nil)
        precondition(abs(current-previous-0.060) < 1e-9)
        previous = current
    }
    precondition(jump > 0.108)
    precondition(MarchFrame.timestamp(now: 1.02,previous: 1,layerPose: 1.01) == 1.01)
    for pose: Double in [0.99,1.03,.nan,.infinity] {
        precondition(MarchFrame.timestamp(now: 1.02,previous: 1,layerPose: pose) == 1.02)
    }
    precondition(MarchFrame.timestamp(now: 1.2,previous: 1,layerPose: 1.01) == 1.2)
    precondition(MarchFrame.timestamp(now: 0.99,previous: 1,layerPose: nil) == 1)
    print("PASS 240 frames alternating 49/51 ms waits, longest legacy stride", jump, "new 0.060 + UIKit alignment")
}
"""
swift += "\nstruct Track {\n" + "\n".join(symbol(motion, key) for key in (
    "struct TrajectorySample {", "static func pruneTrajectory(", "func sampleTrajectory("))
swift += """
}
var clock = TrajectoryClock()
var then: Double = -1
for i in 0..<1200 {
    let frame = Double(i)/60
    let delay: Double = i % 60 < 30 ? 0.06 : 0.28
    let t = clock.advance(frame,delay:delay)
    precondition(t >= then && t <= frame)
    if i > 0 { precondition(t-then < 0.021) }
    precondition(clock.advance(frame - 0.003, delay: delay) == t)
    then = t
}
var history = (0...24).map { Track.TrajectorySample(t:Double($0)/120,pos:SIMD2(Float($0),0)) }
Track.pruneTrajectory(&history, sampledThrough:0.04)
precondition(history.first!.t < 0.04 && history.count > 15 && history.last!.pos.x == 24)
let bends: [Track.TrajectorySample] = [
    .init(t:0,pos:[0,0]), .init(t:1,pos:[10,7]), .init(t:2,pos:[20,7]), .init(t:3,pos:[30,-2]),
    .init(t:4,pos:[15,-2])]
let track = Track()
for k in 0..<4000 {
    let i = k / 1000
    let p = track.sampleTrajectory(bends,at:Double(k)/1000).pos
    for axis in 0...1 {
        let a = bends[i].pos[axis], b = bends[i+1].pos[axis]
        precondition(p[axis] >= min(a,b)-0.00001 && p[axis] <= max(a,b)+0.00001)
    }
}
print("PASS 1200 jitter changes, burst history, 4000 turn/stop/reverse samples")
"""
# Compare the two closed intervals where paper texture is provably irrelevant.
assert "abs(k.noise) * 1.141" in ink and "max(soft,1.0/4.2)" in ink
outside = inside = 0
for retreat in range(101):
    threshold = 0.38 + 0.34*retreat/100
    soft = 0.062 * (1 + 0.30*retreat/100)
    for n in range(1001):
        amount = n / 1000
        if amount + 0.265*1.141 + 0.00001 < threshold - 1.15*soft:
            assert amount + 0.265*1.14 < threshold - 1.15*soft
            outside += 1
        elif amount - (0.265*1.141 + 0.00001) >= threshold + max(soft, 1/4.2):
            assert (amount-0.265*1.14-threshold)*4.2 >= 1
            inside += 1
assert outside and inside
print("PASS ink noise bounds", outside, inside)
swift += "\n" + render("FormationCandidates.swift") + """
var candidates = FormationCandidates()
var positions = [SIMD2<Float>]()
for i in 0..<4000 { positions.append(SIMD2(Float(i%100),Float(i/100))) }
var retained = 0
for camera in 0...99 {
    let r = CGRect(x: camera-5, y: 10, width: 10, height: 12)
    let keep: (Int)->Bool = { $0 == 0 || $0 == 3999 || $0 == 219 }
    candidates.prepare(positions, rect:r, keep:keep)
    let expected = positions.indices.filter { i in
        let p = positions[i]
        return keep(i) || (p.x >= Float(r.minX) && p.x <= Float(r.maxX) && p.y >= 10 && p.y <= 22)
    }
    precondition(Array(candidates) == expected)
    retained += candidates.count
}
candidates.prepare(positions,rect:.null) { _ in false }
precondition(Array(candidates) == Array(positions.indices))
candidates.prepare([],rect:.null) { _ in true }
precondition(candidates.isEmpty)
print("PASS formation pan, protected IDs, full view and empty roster", retained, "of 400000")
"""
with tempfile.TemporaryDirectory(prefix="chart-") as tmp:
    main = Path(tmp)/"main.swift"
    out = Path(tmp)/("map.exe" if os.name == "nt" else "map")
    main.write_text(swift, encoding="utf8")
    subprocess.run([os.getenv("SWIFTC","swiftc"), "-swift-version", "5", str(main), "-o", str(out)], check=True)
    subprocess.run([str(out)], check=True)
