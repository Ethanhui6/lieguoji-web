"""Run the real mouth, shelf and ribbon code without a UIKit or Metal build.

The test world has no regional coastline overlay. Keep the production basin
classifier and omit only its optional atlas lookup and non-map metadata.
"""
import os
from pathlib import Path
import subprocess
import sys
import tempfile

sys.dont_write_bytecode = True
from check_map_render import symbol

ROOT = Path(__file__).resolve().parents[1]
GEO = ROOT / "Core/Sources/LieguojiCore/02_GeographyGIS"


def read(path):
    return path.read_text(encoding="utf-8-sig")


def source():
    world = read(GEO / "WorldMap.swift")
    layers = read(GEO / "MapLayers.swift")
    water = read(GEO / "InlandWater.swift")
    # LakeShelf uses the production quay clearance, not the policy's HUD layout.
    policy = read(ROOT / "Render/CombatLayerPolicy.swift")
    quay = next(line for line in policy.splitlines() if "static let harbourCornerProtectionRadius:" in line)
    shelf = read(ROOT / "Render/LakeShelf.swift").replace("import LieguojiCore", "")
    probe = read(ROOT / "Tests/RiverMouthProbe.swift").replace("import LieguojiCore", "")
    fixture = "let sample = try fixture(map.meta)"
    if probe.count(fixture) != 1:
        raise ValueError("RiverMouthProbe must supply one coastal fixture")
    # Record early contacts only in the instrumented test binary. Keep the
    # app's mouth mesh and all its search/clearance decisions untouched.
    mouth = read(GEO / "RiverMouth.swift")
    mouth = mouth.replace("public private(set) var tips", """
    var earlyArms = [SIMD2<Float>: (contact: SIMD2<Float>, sea: Int, remaining: Int)]()
    public private(set) var tips""")
    mouth = mouth.replace("result.tips.insert(cap)", """
            if i < last { result.earlyArms[cap] = (hit.p, hit.water, (last-i)/12) }
            result.tips.insert(cap)""")
    report = "precondition(mouths.focus != nil)"
    if probe.count(report) != 1:
        raise ValueError("Missing world outlet assertions")
    probe = probe.replace(report, report + """
        precondition(mouths.earlyArms.count == 2)
        precondition(Set(mouths.earlyArms.values.map { $0.sea }) == [2309,4095])
        for (tip, arm) in mouths.earlyArms.sorted(by: { $0.key.x < $1.key.x }) {
            precondition(mouths.tips.contains(tip) && !map.isLand(arm.sea) && !lakes.contains(arm.sea))
            // Both saved caps are the midpoint of a land/sea edge. The
            // picker's half-open polygon rule assigns one to the dry side.
            // Verify the surveyed midpoint and sample both sides instead.
            let edge = map.edges.first { e in
                guard Int(e.a) == arm.sea || Int(e.b) == arm.sea else { return false }
                return hypot((e.x1+e.x2)*0.5-tip.x,(e.y1+e.y2)*0.5-tip.y) <= 0.0002
            }!
            let dry = Int(edge.a) == arm.sea ? Int(edge.b) : Int(edge.a)
            precondition(map.isLand(dry) && arm.remaining == 5)
            let a = SIMD2(edge.x1,edge.y1), b = SIMD2(edge.x2,edge.y2)
            let direction = (b-a)/hypot(b.x-a.x,b.y-a.y)
            var normal = SIMD2(-direction.y,direction.x)
            let toSea = SIMD2(map.sites[2*arm.sea],map.sites[2*arm.sea+1])-tip
            if toSea.x*normal.x + toSea.y*normal.y < 0 { normal = -normal }
            for point in [arm.contact,tip] {
                let wet = point + normal * Float(0.002), land = point - normal * Float(0.002)
                precondition(picker.cell(atX: wet.x, y: wet.y) == arm.sea)
                precondition(picker.cell(atX: land.x, y: land.y) == dry)
            }
            print("PASS 731 contact", arm.contact, "tip", tip, "sea cell", arm.sea, "tail", arm.remaining)
        }""")
    closed = symbol(water, "private static func closedCells(")
    closed = (closed[:closed.index("        if let coast = displayCoast {")] +
              closed[closed.index("        return (0..<n).filter { !map.isLand"):])
    closed = closed.replace(", displayCoast: RegionalCoastline?", "")
    mesh = layers[layers.index("public struct ColoredMesh:"):layers.index("    mutating func washTriangle(")]
    ribbon = layers[layers.index("    private struct RiverSection {"):layers.index("    public static let lineWidth:")]
    return "\n".join([
        """import Foundation
public struct CityRoad: Sendable {}
public struct WorldMeta: Codable, Sendable {
    public struct Province: Codable, Sendable { let nation: Int }
    public struct City: Codable, Sendable { let x, y: Float }
    var provinces: [Province]
    var cities: [City]
}
enum MapResolutionTier { case ultra120K; var expectedCells: Int { 120000 } }
""",
        symbol(world, "public struct WorldMap:"),
        symbol(world, "struct ByteReader {"),
        read(GEO / "UniformGrid2D.swift"),
        symbol(read(GEO / "MapGeometry.swift"), "public struct CellPicker:"),
        symbol(read(GEO / "MapPalette.swift"), "public struct RGB:"),
        "enum InlandWater {", closed,
        """    static func lakeCells(_ map: WorldMap) -> [Int] { closedCells(map) }
    static func displayLakeCells(_ map: WorldMap) -> [Int] { closedCells(map) }
}""",
        mesh, "}", "enum MapLayers {", ribbon, "}",
        mouth,
        "enum CombatLayerPolicy {", quay, "}",
        read(ROOT / "Render/ShoreCornerSmoother.swift"), shelf,
        probe.replace(fixture, fixture + "\n        checkShelf(sample)"),
        """
func checkShelf(_ original: WorldMap) {
    var map = original
    map.meta.cities = []
    let shelf = LakeShelf.mesh(map)
    precondition(shelf == LakeShelf.mesh(map) && shelf.inkMask == 3)
    precondition(shelf.vertices.count <= LakeShelf.budget(for: map.cellCount))
    let corner = shelf.vertices.filter { $0.x == 2 && $0.y == 2 }
    precondition(!corner.isEmpty && corner.allSatisfy { $0.z < -2 })
    precondition(corner.contains { $0.w > 0 } && corner.contains { $0.w < 0 })
    map.meta.cities = [.init(x: 2, y: 2)]
    let covered = LakeShelf.mesh(map).vertices.filter { $0.x == 2 && $0.y == 2 }
    precondition(!covered.isEmpty && covered.allSatisfy { $0.z == 0 })
    map.meta.cities = []
    map.rivers = RiverMouthProbe.strip(SIMD2(1.3,2), SIMD2(2,2))
    precondition(LakeShelf.mesh(map).vertices.filter { $0.x == 2 && $0.y == 2 }.allSatisfy { $0.z == 0 })
    print("PASS 731 paired lake corners, shared beach, town and river exclusions")
}
""",
    ])


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="lgj-731-") as directory:
        file = Path(directory) / "Probe.swift"
        file.write_text(source(), encoding="utf-8")
        binary = Path(directory) / ("probe.exe" if os.name == "nt" else "probe")
        subprocess.run(["swiftc", "-swift-version", "5", "-parse-as-library", file, "-o", binary], check=True)
        subprocess.run([binary, ROOT / "Resources/World"], check=True)
