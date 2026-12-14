import Foundation

/// swiftc with the settlement and field mesh sources. Arguments are the
/// Art/Studies directory and an optional folder for the desktop mesh viewer.
@main enum StudyGeometryProbe {
    typealias Vertex = PalaceMesh.Vertex

    static func main() throws {
        // Check both piers in both LODs, independently of the optional south gate.
        for detailed in [false,true] {
            var north = [SIMD4<Float>]()
            for vertex in PalaceMesh.make(detail:detailed) {
                let v = vertex.site
                guard v.y < -3, abs(v.z - 0.59) < 0.001 else { continue }
                if abs(abs(v.x) - Float(0.31)) < 0.001 { north.append(v) }
            }
            for sign in [-1 as Float, 1] {
                let edge = north.filter { $0.x * sign > 0 }
                guard let inner = edge.map(\.y).max(), let outer = edge.map(\.y).min() else {
                    fatalError("missing north gate pier")
                }
                precondition(abs(outer + 3.81) < 0.001 && inner <= -3.25 - 0.11)
                print("north gate detail",detailed,"side",sign,"lane clearance",-3.25 - inner)
            }
        }
        let args = CommandLine.arguments
        let assets = URL(fileURLWithPath:args[1],isDirectory:true)
        func export(_ name: String, _ vertices: [Vertex]) throws {
            guard args.count > 2 else { return }
            let file = URL(fileURLWithPath:args[2],isDirectory:true).appendingPathComponent(name+".bin")
            try vertices.withUnsafeBytes { try Data($0).write(to:file,options:.atomic) }
        }
        // Zoom hysteresis, memory pressure, off-screen grace, failed reads and
        // invalidation of queued work must not break the stock geometry.
        var shelf = StudyResidency()
        shelf.beginFrame(scale:21,enabled:true)
        precondition(shelf.visit(.foot) == nil)
        shelf.beginFrame(scale:22,enabled:true)
        let stale = shelf.visit(.gate)!
        shelf.beginFrame(scale:19,enabled:true)
        precondition(shelf.visit(.gate) == nil && shelf.accepts(.gate,ticket:stale))
        shelf.purge(pressure:true)
        shelf.beginFrame(scale:34,enabled:true)
        precondition(shelf.visit(.gate) == nil && !shelf.contains(.gate))
        shelf.beginFrame(scale:17,enabled:true)
        shelf.beginFrame(scale:34,enabled:true)
        let current = shelf.visit(.gate)!
        precondition(current != stale && !shelf.accepts(.gate,ticket:stale))
        for _ in 0..<90 { shelf.beginFrame(scale:30,enabled:true) }
        precondition(shelf.contains(.gate))
        shelf.beginFrame(scale:30,enabled:true)
        precondition(!shelf.contains(.gate))
        _ = shelf.visit(.wharf)
        shelf.beginFrame(scale:30,enabled:false)
        precondition(!shelf.contains(.wharf))
        print("PASS zoom, offscreen expiry, memory warning, stale callbacks and detail switch")
        var total = 0
        for kind in StudyKind.allCases {
            let file = assets.appendingPathComponent(kind.name+".lgm")
            let data = try Data(contentsOf:file)
            guard let detail = StudyGeometry(data,kind:kind) else { fatalError(kind.name) }
            total += detail.byteCount
            precondition(StudyGeometry(data.dropLast(),kind:kind) == nil)
            for offset in [0,4,8,12,16,32,data.count-4] {
                var bad = data
                bad.replaceSubrange(offset..<(offset+4),with:[255,255,255,255])
                precondition(StudyGeometry(bad,kind:kind) == nil)
            }
            let part = detail.indices.map { detail.vertices[Int($0)] }
            let base: [Vertex]
            var replacement: [Vertex]
            if kind == .foot {
                base = FieldMiniatures.mesh(StudyKind.footKey)
                replacement = part
                precondition(part.contains { $0.paint.w < -0.9 })
                precondition(part.map(\.site.z).min() == 0)
                precondition(StudyKind.acceptsFoot(StudyKind.footKey,unit:"Infantry",era:"medieval"))
                for era in ["ww2","modern","coldwar","ww1","gunpowder"] {
                    precondition(!StudyKind.acceptsFoot(StudyKind.footKey,unit:"Infantry",era:era))
                }
                precondition(!StudyKind.acceptsFoot(StudyKind.footKey,unit:"LineInfantry",era:""))
                precondition(!StudyKind.acceptsFoot(.init(family:1,kind:.infantry),unit:"Infantry",era:""))
            } else {
                let ids = (0..<SettlementArchitecture.count).filter { StudyKind.building(slot:$0*2+1) == kind }
                precondition(ids.count == 1)
                let id = ids[0]
                precondition(StudyKind.building(slot:id*2) == nil)
                var spans = [Range<Int>]()
                _ = SettlementArchitecture.mesh(id,detail:false) { _ in fatalError("low-detail cut") }
                base = SettlementArchitecture.mesh(id,detail:true) { spans.append($0) }
                precondition(spans.count == 1)
                let span = spans[0]
                precondition(span.lowerBound % 3 == 0 && span.count % 3 == 0 && span.upperBound <= base.count)
                replacement = base
                replacement.replaceSubrange(span,with:part)
                if kind == .gate {
                    let kept = base.withUnsafeBufferPointer { SettlementPrecinct.kept($0,palace:true) }
                    guard let cut = StudyGeometry.retainedSpan(span,in:kept) else { fatalError("temple yard") }
                    precondition(kept[cut].map(Int.init) == Array(span))
                    precondition(StudyGeometry.retainedSpan(span,in:[]) == nil)
                    // Clip every triangle to the entire lower arch, not just a
                    // sample at ground level, and keep the full street unobstructed.
                    var clearance: Float = 1
                    for i in stride(from:0,to:part.count,by:3) {
                        var left = Float.infinity, right = -Float.infinity
                        for j in 0..<3 {
                            let a = part[i+j].site, b = part[i+(j+1)%3].site
                            if a.z <= 0.57 { left = min(left,a.x); right = max(right,a.x) }
                            if (a.z <= 0.57) != (b.z <= 0.57) {
                                let x = a.x + (b.x-a.x)*(0.57-a.z)/(b.z-a.z)
                                left = min(left,x); right = max(right,x)
                            }
                        }
                        if left <= right { clearance = min(clearance,max(left,-right)) }
                    }
                    print("arch clear half width",clearance,"height 0.57")
                    precondition(clearance >= 0.31)
                } else if kind == .wharf {
                    let feet = part.filter { $0.site.z < 0.125 }
                    precondition(!feet.isEmpty && feet.allSatisfy {
                        (0.34...1.62).contains($0.site.x) && (-1.12...(-0.12)).contains($0.site.y)
                    })
                    precondition(part.contains { $0.site.y > 0.25 })
                    precondition(part.allSatisfy { $0.site.y <= 0 || ($0.site.y <= 0.33 && $0.site.z >= 0.44) })
                } else if kind == .dome {
                    precondition(part.allSatisfy { $0.site.x > 0.39 && $0.site.x < 2.47 && $0.site.y > 0.53 && $0.site.y < 2.1 })
                } else {
                    // Pilot sculpted capitals: preserve NW precinct cut, keep terrace footprint & metal depth bounds.
                    let kept = base.withUnsafeBufferPointer { SettlementPrecinct.kept($0,palace:true) }
                    guard let cut = StudyGeometry.retainedSpan(span,in:kept) else { fatalError("\(kind.name) precinct") }
                    precondition(kept[cut].map(Int.init) == Array(span))
                    precondition(part.allSatisfy { v in
                        let p = v.site
                        let r = hypot(hypot(p.x, p.y), p.z)
                        return abs(p.x) <= 1.24 && p.y >= -2.92 && p.y <= -0.78 && p.z >= 0.18 && p.z < 1.98 && r < 5.83
                    })
                    precondition(part.contains { $0.site.w > 0.75 })
                }
            }
            try export(kind.name+"-old",base)
            try export(kind.name+"-new",replacement)
            print(kind.name,"part faces",part.count/3,"old/new full",base.count/3,replacement.count/3,"bytes",detail.byteCount)
        }
        precondition(total < 2300*1024)
        print("PASS studies",total,"bytes, intact fallback / malformed data / dye / gate / bank / quay / sculpted capitals")
    }
}
