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
with tempfile.TemporaryDirectory(prefix="chart-") as tmp:
    main = Path(tmp)/"main.swift"
    out = Path(tmp)/("map.exe" if os.name == "nt" else "map")
    main.write_text(swift, encoding="utf8")
    subprocess.run([os.getenv("SWIFTC","swiftc"), "-swift-version", "5", str(main), "-o", str(out)], check=True)
    subprocess.run([str(out)], check=True)
