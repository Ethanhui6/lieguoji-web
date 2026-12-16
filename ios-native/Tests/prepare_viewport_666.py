"""Emit a standalone Swift test source in a scratch directory; link it against the game Core."""
from pathlib import Path
import sys
sys.dont_write_bytecode = True
from check_map_render import symbol

root = Path(__file__).resolve().parents[1]
render = root / "Render"
read = lambda file: (render / (file + ".swift")).read_text(encoding="utf-8-sig")
chunk = read("SpatialMeshChunks").replace("import Metal", "").replace("import CoreGraphics", "")
camera = symbol(read("MapRenderer"), "func currentVisibleWorldRect(")
load = (root / "Tests/OrderedDetail655Probe.swift").read_text(encoding="utf-8-sig").split("        let atlasArt =")[0]
assert "let map = built.directWorldMap" in load and "let atlasArt =" not in load
load = load.replace("OrderedDetail655Probe", "Viewport666Probe") + "        verifyMap(map, name: name)\n    }\n}\n"
stubs = """
import Foundation
@testable import LieguojiCore
enum Mode { case storageModeShared, triangle, uint32 }
struct MTLBuffer { let data: Data }
struct MTLDevice {
    func makeBuffer(bytes: UnsafeRawPointer, length: Int, options: Mode) -> MTLBuffer? {
        MTLBuffer(data: Data(bytes: bytes, count: length))
    }
}
final class MTLRenderCommandEncoder {
    var ranges = [Range<Int>]()
    func drawIndexedPrimitives(type: Mode, indexCount n: Int, indexType: Mode, indexBuffer: MTLBuffer, indexBufferOffset o: Int) {
        ranges.append((o / 4)..<(o / 4 + n))
    }
    func drawPrimitives(type: Mode, vertexStart o: Int, vertexCount n: Int) { ranges.append(o..<(o + n)) }
}
struct Bounds {
    let camera: MapCamera
    let lastViewportSize: CGSize
"""
code = [stubs, camera, "}", chunk, load, (root / "Tests/Viewport666Probe.swift").read_text(encoding="utf8")]
Path(sys.argv[1]).write_text("\n".join(code), encoding="utf8")
