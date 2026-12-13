import Foundation
import LieguojiCore

@main enum LakeShelfProbe {
    static func main() throws {
        let root = URL(fileURLWithPath:CommandLine.arguments[1])
        func read(_ p: String) throws -> Data { try Data(contentsOf:root.appendingPathComponent(p)) }
        try NativeEngine.loadCatalogs(traits:read("Catalog/traits.json"),
            nobleCultures:read("Catalog/noble-cultures.json"),cultures:read("World/cultures.json"))
        var count = 0
        for file in CommandLine.arguments.dropFirst(2) {
            let game = try NativeEngine(world:Data(contentsOf:URL(fileURLWithPath:file)),requirePlayableMap:true)
            let map = game.directMap!
            let lakes = Set(InlandWater.lakeCells(map)), picker = CellPicker(map:map)
            let mesh = LakeShelf.mesh(map), vertices = mesh.vertices
            precondition(mesh == LakeShelf.mesh(map))
            precondition(vertices.count <= LakeShelf.maxVertices && vertices.count.isMultiple(of:3))
            var land = 0, water = 0, sea = 0, beach = 0
            var shared = [SIMD4<Float>:Int]()
            func key(_ a: SIMD4<Float>, _ b: SIMD4<Float>) -> SIMD4<Float> {
                a.x < b.x || (a.x == b.x && a.y < b.y)
                    ? SIMD4(a.x,a.y,b.x,b.y) : SIMD4(b.x,b.y,a.x,a.y)
            }
            for i in stride(from:0,to:vertices.count,by:3) {
                let a = vertices[i], b = vertices[i+1], c = vertices[i+2]
                let p = (a+b+c)/3
                let cell = picker.cell(atX:p.x,y:p.y)!
                precondition(p.z > 0 && p.z < 1)
                let tidal = abs(p.w) > 2.5
                let grade = abs(p.w) - (tidal ? 3 : 1)
                precondition(grade >= 0 && grade <= 1)
                if a.z == 0 && b.z == 0 {
                    // Both sides use identical coordinates at their common edge.
                    shared[key(a,b),default:0] += p.w > 0 ? 1 : -1
                }
                if tidal {
                    if p.w > 0 {
                        precondition(!lakes.contains(cell) && !map.isLand(cell))
                        sea += 1
                    } else {
                        precondition(map.isLand(cell))
                        beach += 1
                    }
                } else if p.w > 0 {
                    precondition(lakes.contains(cell) && !map.isLand(cell))
                    water += 1
                } else {
                    precondition(map.isLand(cell))
                    land += 1
                }
            }
            if mesh.lakes { precondition(land > 0 && water > 0) }
            if mesh.sea { precondition(beach > 0 && sea > 0) }
            if mesh.sea && (mesh.lakes || lakes.isEmpty) {
                precondition(shared.values.allSatisfy { $0 == 0 })
            }
            var dry = map
            dry.elevation = Array(repeating:30,count:map.cellCount)
            precondition(LakeShelf.mesh(dry).vertices.isEmpty)
            var ocean = map
            for i in lakes { ocean.elevation[i] = 30 }
            let seaOnly = LakeShelf.mesh(ocean)
            precondition(!seaOnly.lakes && seaOnly.vertices.allSatisfy { abs($0.w) >= 3 })
            if mesh.sea { precondition(seaOnly.sea) }
            print(file,"lake dry/wet",land,water,"sea dry/wet",beach,sea,"edges",shared.count,
                  "unpaired",shared.values.filter { $0 != 0 }.count,"ink",mesh.inkMask,"bytes",vertices.count*16)
            count += sea
        }
        precondition(count > 0)
    }
}
