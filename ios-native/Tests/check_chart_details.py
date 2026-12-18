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
with tempfile.TemporaryDirectory(prefix="chart-") as tmp:
    main = Path(tmp)/"main.swift"
    out = Path(tmp)/("map.exe" if os.name == "nt" else "map")
    main.write_text(swift, encoding="utf8")
    subprocess.run([os.getenv("SWIFTC","swiftc"), "-swift-version", "5", str(main), "-o", str(out)], check=True)
    subprocess.run([str(out)], check=True)
