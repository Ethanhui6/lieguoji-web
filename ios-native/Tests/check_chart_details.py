"""Run the native map detail policies without an iOS view or a Metal device."""
from pathlib import Path
import os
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
