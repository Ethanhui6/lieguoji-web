import Foundation

/// Compile with Render/{PalaceMesh,CulturalTowns,WaterfrontMesh,ModernHarbourMesh,
/// ModernHarbours,SettlementArt}.swift. The same dispatch constructs the Metal buffers.
@main enum SettlementArtProbe {
    static func main() {
        var ids = Set(0...15), wards = Set<Int>(), shores = Set<Int>()
        for style in 0...15 {
            for alternate in [false,true] {
                ids.insert(SettlementArt.centre(style, alternate: alternate))
                if style != 3 {
                    let ward = SettlementArt.ward(style, alternate: alternate)
                    precondition(wards.insert(ward).inserted)
                }
                for sea in [false,true] {
                    let id = SettlementArt.quay(style, sea: sea, lake: false, alternate: alternate)
                    shores.insert(id)
                    if style == 2 {
                        precondition(id == SettlementArt.modern + (sea ? 0 : 2) + (alternate ? 1 : 0))
                        precondition(SettlementArt.quay(2, sea: true, lake: true, alternate: alternate) == SettlementArt.modern + 1)
                    } else {
                        precondition(id < SettlementArt.modern || id >= SettlementArt.historic)
                    }
                }
            }
        }
        ids.formUnion(wards)
        ids.formUnion(shores)
        precondition(wards.count == 30 && shores.count == 14 && ids == Set(0..<SettlementArt.count))
        var bytes = 0
        for id in ids.sorted() {
            var previous = 0
            for detail in [false,true] {
                let mesh = SettlementArt.mesh(id, detail: detail)
                precondition(mesh.count.isMultiple(of: 3) && mesh.count > previous, "Mesh \(id) detail \(detail)")
                previous = mesh.count
                bytes += mesh.count * MemoryLayout<PalaceMesh.Vertex>.stride
                for v in mesh {
                    for i in 0...3 { precondition(v.site[i].isFinite && v.paint[i].isFinite) }
                }
                if wards.contains(id) {
                    let radius: Float = id < SettlementArt.wards + SettlementArt.wardCount ? 4.79 : 5.46
                    for v in mesh {
                        precondition(hypot(v.site.x,v.site.y) <= radius, "Ward radius changed for \(id)")
                        precondition(max(abs(v.site.x),abs(v.site.y)) <= 4.16)
                    }
                }
                if id >= SettlementArt.centres {
                    for v in mesh {
                        let p = v.site
                        precondition(abs(p.x) <= 2.961 && abs(p.y) <= 2.961 && p.z < 2.35)
                        if p.z > 0.05 && p.z < 0.47 { precondition(abs(p.x) > 0.17 && abs(p.y) > 0.14) }
                    }
                    precondition(mesh.contains { $0.site.w > 0.5 })
                    continue
                }
                guard id >= SettlementArt.historic else { continue }
                let sea = (id - SettlementArt.historic) % 2 == 1
                precondition(mesh.count / 3 <= (detail ? 850 : 350), "Quay \(id) \(mesh.count / 3)")
                precondition(mesh.contains { $0.site.w > 0.5 })
                precondition(mesh.contains { $0.site.y > 1 } == sea)
                for v in mesh {
                    let p = v.site
                    precondition(p.z >= 0 && p.z < 1.8 && p.y >= -1.451)
                    precondition(abs(p.x) <= (sea ? 1.62 : 1.38))
                    if p.y > 0.00001 { precondition(sea && p.y <= 1.101 && abs(p.x) <= 0.35) }
                    if p.y < -1.12 { precondition(abs(p.x) < 0.23) }
                    if abs(p.x) < 0.165 && p.y < 0 { precondition(p.z <= 0.125) }
                }
            }
        }
        print(ids.count,"models x 2 levels,",wards.count,"wards,",shores.count,"quays,",bytes,"bytes before paving")
    }
}
