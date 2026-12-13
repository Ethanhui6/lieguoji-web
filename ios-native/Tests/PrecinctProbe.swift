import Foundation

/// Compile with the six independent settlement mesh sources, including CulturalTowns.
/// Checks the same index ranges and instances as PrecinctAssets, without a Metal device.
@main enum PrecinctProbe {
    typealias P = SettlementPrecinct
    typealias V = PalaceMesh.Vertex

    static func main() {
        let a = SIMD2<Float>(4.25,0), b = SIMD2<Float>(1,5), c = SIMD2<Float>(5,1)
        let pins = P.index(holy:[a,a,b],wonders:[a,c],ruins:[a,c])
        precondition(pins.count == 3 && pins[a]?.rawValue == 7 && pins[b] == .holy && pins[c]?.rawValue == 6)
        precondition(P.index(holy:[],wonders:[],ruins:[]).isEmpty)

        var layouts = 0
        for raw: UInt8 in 0...7 {
            for style in 0..<16 {
                for modern in [false,true] {
                    var modules = [P.Piece]()
                    P.visit(P.Uses(rawValue:raw),style:style,modern:modern) { modules.append($0) }
                    precondition(modules.count == raw.nonzeroBitCount)
                    precondition(Set(modules).count == modules.count)
                    if raw == 2 { precondition(modules == [modern ? .glassLantern : .observatory]) }
                    if raw & 1 != 0 { precondition(modules.first == P.sanctuary(style: style)) }
                    layouts += 1
                }
            }
        }
        var vertexBytes = 0, indexBytes = 0
        for piece in P.Piece.allCases {
            for palace in [false,true] {
                var previous = 0
                for detail in [false,true] {
                    let mesh = P.mesh(piece,palace:palace,detail:detail)
                    precondition(mesh.count > previous && mesh.count.isMultiple(of:3))
                    previous = mesh.count
                    vertexBytes += mesh.count * MemoryLayout<V>.stride
                    for v in mesh {
                        for i in 0..<4 { precondition(v.site[i].isFinite && v.paint[i].isFinite) }
                        let p = v.site
                        precondition(p.z >= 0 && p.z < 2.35)
                        if palace {
                            precondition(abs(p.x + 3.11) < 0.77 && abs(p.y + 2.56) < 0.63)
                        } else {
                            precondition(p.x > -2.72 && p.y > -2.72 && p.x < -0.18 && p.y < -0.16)
                        }
                        for h in 0..<8 {
                            let angle = Float(h) * Float.pi / 4
                            let x = p.x*cos(angle) - p.y*sin(angle)
                            let y = (p.y*cos(angle) + p.x*sin(angle)) * 0.788 - p.z*1.06*0.616
                            precondition(max(abs(x),abs(y)) <= (palace ? 5.30 : 4.25))
                        }
                    }
                }
            }
        }
        let keys = Array(0..<16) + Array(SettlementArt.centres..<SettlementArt.count)
        var cuts = 0
        for id in keys {
            for detail in [false,true] {
                let original = SettlementArt.mesh(id,detail:detail)
                let kept = original.withUnsafeBufferPointer { P.kept($0,palace:id == 3) }
                precondition(kept.count.isMultiple(of:3) && kept.count > 0 && kept.count < original.count)
                precondition(kept.sorted() == kept && Set(kept).count == kept.count)
                for index in kept {
                    let p = original[Int(index)].site
                    if id == 3 {
                        precondition(p.z <= 0.06 || abs(p.x+3.11) > 0.65 || abs(p.y+2.56) > 0.53, "palace yard obstruction \(p)")
                    } else {
                        precondition(p.z <= 0.028 || p.x >= -0.28 || p.y >= -0.28, "centre \(id) yard obstruction \(p)")
                    }
                }
                cuts += 1
                indexBytes += kept.count * MemoryLayout<UInt32>.stride
            }
        }
        print("combinations",layouts,"trimmed centre ranges",cuts,"modules",P.Piece.allCases.count * 4)
        print("vertex bytes",vertexBytes,"index bytes",indexBytes,"extra static bytes",vertexBytes+indexBytes)
    }
}
