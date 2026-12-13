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
            let vertices = LakeShelf.mesh(map)
            precondition(vertices == LakeShelf.mesh(map))
            precondition(vertices.count <= LakeShelf.maxVertices && vertices.count.isMultiple(of:3))
            var land = 0, water = 0
            for i in stride(from:0,to:vertices.count,by:3) {
                let a = vertices[i], b = vertices[i+1], c = vertices[i+2]
                let p = (a+b+c)/3
                let cell = picker.cell(atX:p.x,y:p.y)!
                precondition(p.z > 0 && p.z < 1 && abs(p.w) >= 1 && abs(p.w) <= 2)
                if p.w > 0 {
                    precondition(lakes.contains(cell) && !map.isLand(cell))
                    water += 1
                } else {
                    precondition(map.isLand(cell))
                    land += 1
                }
            }
            if !lakes.isEmpty { precondition(land > 0 && water > 0) }
            var dry = map
            dry.elevation = Array(repeating:30,count:map.cellCount)
            precondition(LakeShelf.mesh(dry).isEmpty)
            print(file,"lake cells",lakes.count,"land/water triangles",land,water,"bytes",vertices.count*16)
            count += water
        }
        precondition(count > 0)
    }
}
