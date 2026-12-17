// Run alongside LakeShelf and ShoreCornerSmoother. Pass Resources and a verified 120K pack.
import Foundation
import LieguojiCore

@main enum AtlasShore721Probe {
    static func main() throws {
        let args = CommandLine.arguments
        let resources = URL(fileURLWithPath: args[1], isDirectory: true)
        let atlas = resources.appendingPathComponent("HistoricalAtlas")
        let pack = URL(fileURLWithPath: args[2], isDirectory: true)
        let data = try MeshCatalog.loadInputs(tier: .ultra120K, hotPackRoot: pack,
                                              bundleWorldURL: resources.appendingPathComponent("World"))
        precondition(data.actualTier == .ultra120K)
        let inputs = data.inputs
        var failed = [String]()
        for id in ["sengoku_1560", "ww2_europe_1939", "coldwar_1950"] {
            guard let sc = HistoricalScenarios.scenario(id: id),
                  let field = RegionalPlayfield.prepare(sc, document: inputs.document, atlas: atlas) else {
                fatalError("Missing regional map for \(id)")
            }
            var map = inputs.base
            map.elevation = field.heights.map { Int16($0) }
            precondition(map.cellCount == MapResolutionTier.ultra120K.expectedCells)
            let edges = map.edges.lazy.filter { e in
                e.a >= 0 && e.b >= 0 && map.isLand(Int(e.a)) != map.isLand(Int(e.b))
            }.count
            let mesh = LakeShelf.mesh(map)
            let vertices = mesh.vertices
            let lakes = Set(InlandWater.displayLakeCells(map))
            let lakeEdges = map.edges.lazy.filter { e in
                e.a >= 0 && e.b >= 0 && map.isLand(Int(e.a)) != map.isLand(Int(e.b)) &&
                    (lakes.contains(Int(e.a)) || lakes.contains(Int(e.b)))
            }.count
            let report = "\(id) cells \(map.cellCount) sea edges \(edges - lakeEdges) lake edges \(lakeEdges) vertices \(vertices.count) mask \(mesh.inkMask)\n"
            FileHandle.standardOutput.write(Data(report.utf8))
            precondition(!vertices.isEmpty && vertices.count <= LakeShelf.budget(for: map.cellCount))
            precondition(vertices.count.isMultiple(of: 3) && vertices.allSatisfy {
                $0.x.isFinite && $0.y.isFinite && $0.z.isFinite && $0.w.isFinite
            })
            if !mesh.sea || !mesh.lakes || !vertices.contains(where: { $0.w >= 3 }) || !vertices.contains(where: { $0.w <= -3 }) { failed.append(id) }
            precondition(mesh == LakeShelf.mesh(map))
        }
        precondition(failed.isEmpty, "Missing sea shores in \(failed)")
    }
}
