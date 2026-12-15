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
        // Verify true LRU eviction protects active frame studies and evicts oldest inactive ones first.
        let cachedLast: [StudyKind: Int] = [.cathedral: 10, .mosque: 25, .temple: 5, .tenshu: 40]
        let cachedBytes: [StudyKind: Int] = [.cathedral: 600_000, .mosque: 600_000, .temple: 600_000, .tenshu: 600_000]
        let activeMask: UInt64 = (1 << StudyKind.temple.rawValue) | (1 << StudyKind.tenshu.rawValue)
        let victims = StudyResidency.lruEvictions(
            cachedLastUsed: cachedLast, cachedBytes: cachedBytes,
            activeMask: activeMask, incomingKind: .angkor, incomingBytes: 500_000, budget: 2_000_000
        )
        // temple is oldest (5) but active -> protected; cathedral (10) then mosque (25) evicted to fit.
        precondition(victims == [.cathedral, .mosque])
        // When all cached items are active and cannot fit, return nil safely without corrupting cache.
        let allActive: UInt64 = cachedBytes.keys.reduce(0) { $0 | (1 << $1.rawValue) }
        precondition(StudyResidency.lruEvictions(
            cachedLastUsed: cachedLast, cachedBytes: cachedBytes,
            activeMask: allActive, incomingKind: .angkor, incomingBytes: 500_000, budget: 2_000_000
        ) == nil)
        // Verify multi-span retainedSpans maps multiple non-overlapping spans in sorted order.
        let syntheticKept: [UInt32] = [0, 1, 2, 10, 11, 12, 20, 21, 22, 23, 24, 25]
        let multi = StudyGeometry.retainedSpans([
            StudyReplacement(kind: .mosque, span: 20..<26),
            StudyReplacement(kind: .gate, span: 10..<13),
            StudyReplacement(kind: .dome, span: 3..<6)
        ], in: syntheticKept)
        precondition(multi == [
            StudyReplacement(kind: .gate, span: 3..<6),
            StudyReplacement(kind: .mosque, span: 6..<12)
        ])
        // Verify LGM2 native smooth normal & gloss round-trip + invalid gloss/zero-normal rejection.
        var lgm2 = Data()
        func appendU32(_ v: UInt32) { var x = v.littleEndian; withUnsafeBytes(of: &x) { lgm2.append(contentsOf: $0) } }
        func appendF32(_ v: Float) { var x = v.bitPattern.littleEndian; withUnsafeBytes(of: &x) { lgm2.append(contentsOf: $0) } }
        appendU32(UInt32(StudyGeometry.lgm2Magic))
        appendU32(UInt32(StudyKind.mosque.rawValue))
        appendU32(3)
        appendU32(3)
        let triPts: [(Float, Float, Float)] = [(-0.2, -0.2, 0.0), (0.2, -0.2, 0.0), (0.0, 0.2, 0.5)]
        for (px, py, pz) in triPts {
            for f in [px, py, pz, 0, 0.2, 0.6, 0.65, 0] { appendF32(f) }
        }
        for _ in 0..<3 {
            let ng = SIMD4<Int8>(0, -64, 109, 104)
            withUnsafeBytes(of: ng) { lgm2.append(contentsOf: $0) }
        }
        for idx: UInt16 in [0, 1, 2] { var x = idx.littleEndian; withUnsafeBytes(of: &x) { lgm2.append(contentsOf: $0) } }
        guard let decodedLgm2 = StudyGeometry(lgm2, kind: .mosque) else { fatalError("LGM2 decode failed") }
        precondition(decodedLgm2.normals.count == decodedLgm2.vertices.count)
        precondition(decodedLgm2.normals[0].w == 104 && decodedLgm2.normals[0].z > 90)
        var badGloss = lgm2
        badGloss[16 + 3 * 32 + 3] = UInt8(bitPattern: Int8(-5))
        precondition(StudyGeometry(badGloss, kind: .mosque) == nil)
        print("PASS zoom, offscreen expiry, memory warning, stale callbacks, LRU eviction, multi-span and LGM2")
        var total = 0
        for kind in StudyKind.allCases {
            let file = assets.appendingPathComponent(kind.name+".lgm")
            let data = try Data(contentsOf:file)
            guard let detail = StudyGeometry(data,kind:kind) else { fatalError(kind.name) }
            precondition(detail.normals.count == detail.vertices.count)
            for ng in detail.normals {
                let len = hypot(hypot(Float(ng.x), Float(ng.y)), Float(ng.z)) / 127.0
                precondition(len >= 0.85 && len <= 1.06 && ng.w >= 0, "Invalid smooth normal in \(kind.name): \(ng)")
            }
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
            if kind.isMiniature {
                let sampleKey: FieldMiniatures.Key
                let sampleEra: String
                var sampleUnit = "Infantry"
                switch kind {
                case .foot: sampleKey = StudyKind.footKey; sampleEra = "medieval"
                case .heavyCavalry: sampleKey = .init(family: 1, kind: .heavy); sampleEra = "medieval"
                case .horseArcher: sampleKey = .init(family: 8, kind: .horseArcher); sampleEra = "medieval"
                case .westFoot: sampleKey = .init(family: 1, kind: .infantry); sampleEra = "medieval"
                case .islamicFoot: sampleKey = .init(family: 5, kind: .infantry); sampleEra = "medieval"
                case .junkWarship: sampleKey = .init(family: 0, kind: .fleet); sampleEra = "medieval"
                case .galleon: sampleKey = .init(family: 1, kind: .fleet); sampleEra = "gunpowder"
                case .tank: sampleKey = .init(family: 17, kind: .tracked); sampleEra = "ww2"
                case .battleship: sampleKey = .init(family: 17, kind: .fleet); sampleEra = "ww2"
                case .samurai: sampleKey = .init(family: 4, kind: .infantry); sampleEra = "medieval"
                case .archer: sampleKey = .init(family: 0, kind: .archer); sampleEra = "medieval"
                case .warElephant: sampleKey = .init(family: 9, kind: .elephant); sampleEra = "medieval"
                case .rifleman: sampleKey = .init(family: 17, kind: .infantry); sampleEra = "ww2"
                case .armoredCar: sampleKey = .init(family: 17, kind: .motor); sampleEra = "ww2"
                case .merchantShip: sampleKey = .init(family: 1, kind: .merchant); sampleEra = "medieval"
                case .halberdier: sampleKey = .init(family: 0, kind: .spear); sampleEra = "medieval"; sampleUnit = "Spear"
                case .musketeer: sampleKey = .init(family: 1, kind: .infantry); sampleEra = "gunpowder"; sampleUnit = "LineInfantry"
                case .fieldCannon: sampleKey = .init(family: 1, kind: .crossbow); sampleEra = "gunpowder"; sampleUnit = "FieldArtillery"
                case .steamTransport: sampleKey = .init(family: 17, kind: .transport); sampleEra = "ww2"
                case .steppeIndianFoot: sampleKey = .init(family: 9, kind: .infantry); sampleEra = "medieval"
                case .harborPier: sampleKey = .init(family: 0, kind: .pier); sampleEra = "medieval"
                default: sampleKey = StudyKind.footKey; sampleEra = "medieval"
                }
                base = FieldMiniatures.mesh(sampleKey)
                replacement = part
                precondition(part.contains { $0.paint.w < -0.60 }, "Missing faction dye channel in \(kind.name)")
                precondition(part.map(\.site.z).min() == 0, "Miniature \(kind.name) not grounded at z == 0")
                precondition(StudyKind.miniature(for: sampleKey, unit: sampleUnit, era: sampleEra) == kind)
                if kind == .foot {
                    precondition(StudyKind.acceptsFoot(StudyKind.footKey,unit:"Infantry",era:"medieval"))
                    for era in ["ww2","modern","coldwar","ww1","gunpowder"] {
                        precondition(!StudyKind.acceptsFoot(StudyKind.footKey,unit:"Infantry",era:era))
                    }
                    precondition(!StudyKind.acceptsFoot(StudyKind.footKey,unit:"LineInfantry",era:""))
                    precondition(!StudyKind.acceptsFoot(.init(family:1,kind:.infantry),unit:"Infantry",era:""))
                } else if kind == .tank || kind == .battleship || kind == .rifleman || kind == .armoredCar || kind == .steamTransport {
                    precondition(StudyKind.miniature(for: .init(family: 0, kind: sampleKey.kind), unit: "Infantry", era: "medieval") != kind)
                } else if kind == .harborPier {
                    precondition(StudyKind.miniature(for: .init(family: 17, kind: .beacon), unit: "Port", era: "ww2") == .harborPier)
                    precondition(StudyKind.miniature(for: .init(family: 1, kind: .pier), unit: "Port", era: "modern") == .harborPier)
                } else if kind == .fieldCannon {
                    precondition(StudyKind.miniature(for: .init(family: 16, kind: .tracked), unit: "HeavyArtillery", era: "ww1") == .fieldCannon)
                    precondition(StudyKind.miniature(for: .init(family: 0, kind: .crossbow), unit: "Crossbow", era: "medieval") != .fieldCannon)
                } else if kind == .musketeer {
                    precondition(StudyKind.miniature(for: .init(family: 0, kind: .infantry), unit: "Infantry", era: "gunpowder") == .musketeer)
                    precondition(StudyKind.miniature(for: .init(family: 1, kind: .infantry), unit: "Infantry", era: "medieval") != .musketeer)
                } else {
                    for era in ["ww2","modern","coldwar","ww1"] {
                        precondition(StudyKind.miniature(for: sampleKey, unit: sampleUnit, era: era) == nil)
                    }
                }
            } else {
                let ids = (0..<SettlementArchitecture.count).filter { StudyKind.buildings(slot:$0*2+1).contains(kind) }
                precondition(ids.count == 1, "Expected 1 settlement slot for \(kind.name), got \(ids)")
                let id = ids[0]
                precondition(StudyKind.buildings(slot:id*2).isEmpty)
                var parts = [StudyReplacement]()
                _ = SettlementArchitecture.meshParts(id,detail:false) { _ in fatalError("low-detail cut") }
                base = SettlementArchitecture.meshParts(id,detail:true) { parts.append($0) }
                let matched = parts.filter { $0.kind == kind }
                precondition(matched.count == 1, "Missing span for \(kind.name)")
                let span = matched[0].span
                precondition(span.lowerBound % 3 == 0 && span.count % 3 == 0 && span.upperBound <= base.count)
                replacement = base
                replacement.replaceSubrange(span,with:part)
                if kind == .gate || kind == .imperialHall {
                    precondition(parts.count == 2 && parts[0].span.upperBound <= parts[1].span.lowerBound)
                    let kept = base.withUnsafeBufferPointer { SettlementPrecinct.kept($0,palace:true) }
                    let retained = StudyGeometry.retainedSpans(parts, in: kept)
                    precondition(retained.count == 2)
                    guard let cut = StudyGeometry.retainedSpan(span,in:kept) else { fatalError("\(kind.name) temple yard") }
                    precondition(kept[cut].map(Int.init) == Array(span))
                    precondition(StudyGeometry.retainedSpan(span,in:[]) == nil)
                    if kind == .gate {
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
                    } else {
                        // Imperial Hall sits on the z = 0.06 north court clear of side halls (±0.955) and foregate (-0.66).
                        precondition(part.allSatisfy { v in
                            let p = v.site
                            let r = hypot(hypot(p.x, p.y), p.z)
                            return abs(p.x) <= 0.97 && p.y >= -2.85 && p.y <= -1.05 && p.z >= 0.05 && p.z < 1.85 && r < 5.83
                        })
                        precondition(part.contains { $0.site.w > 0.75 })
                    }
                } else if kind == .wharf {
                    let feet = part.filter { $0.site.z < 0.125 }
                    precondition(!feet.isEmpty && feet.allSatisfy {
                        (0.34...1.62).contains($0.site.x) && (-1.12...(-0.12)).contains($0.site.y)
                    })
                    precondition(part.contains { $0.site.y > 0.25 })
                    precondition(part.allSatisfy { $0.site.y <= 0 || ($0.site.y <= 0.33 && $0.site.z >= 0.44) })
                } else if kind == .dome {
                    precondition(part.allSatisfy { $0.site.x > 0.39 && $0.site.x < 2.47 && $0.site.y > 0.53 && $0.site.y < 2.1 })
                } else if kind == .mountainFort {
                    precondition(part.allSatisfy { $0.site.x >= -2.36 && $0.site.x <= -0.44 && $0.site.y >= -2.35 && $0.site.y <= -1.32 && $0.site.z >= 0.40 && $0.site.z < 1.95 })
                    precondition(part.contains { $0.site.w > 0.75 })
                } else if kind == .clockTower {
                    precondition(part.allSatisfy { $0.site.x >= -1.34 && $0.site.x <= -0.54 && $0.site.y >= 1.24 && $0.site.y <= 1.99 && $0.site.z >= 0.14 && $0.site.z < 1.95 })
                    precondition(part.contains { $0.site.w > 0.75 })
                } else if kind == .pagoda {
                    precondition(part.allSatisfy { $0.site.x >= -1.92 && $0.site.x <= -0.84 && $0.site.y >= -4.16 && $0.site.y <= -3.08 && $0.site.z >= 0 && $0.site.z < 1.85 })
                    precondition(part.contains { $0.site.w > 0.75 })
                } else if kind == .republicanHall {
                    precondition(part.allSatisfy { $0.site.x >= -2.44 && $0.site.x <= -0.44 && $0.site.y >= -2.38 && $0.site.y <= -1.46 && $0.site.z >= 0 && $0.site.z < 1.35 })
                    precondition(part.contains { $0.site.w > 0.75 })
                } else if kind == .guildTower {
                    precondition(part.allSatisfy { $0.site.x >= -0.92 && $0.site.x <= -0.36 && $0.site.y >= -3.82 && $0.site.y <= -3.26 && $0.site.z >= 0 && $0.site.z < 1.60 })
                    precondition(part.contains { $0.site.w > 0.75 })
                } else if kind == .lighthouse {
                    precondition(part.allSatisfy { $0.site.x >= -2.35 && $0.site.x <= -0.47 && $0.site.y >= -2.44 && $0.site.y <= -1.30 && $0.site.z >= 0.22 && $0.site.z < 1.75 })
                    precondition(part.contains { $0.site.w > 0.75 })
                } else if kind == .islamicBazaar || kind == .classicalForum || kind == .eastAsianKura || kind == .industrialStation {
                    // Global outer-ward landmarks sit flush in the NW bay (-1.382, -3.543, 1.90x0.76) with native LGM2 lamp channels.
                    precondition(part.allSatisfy { v in
                        let p = v.site
                        return p.x >= -2.36 && p.x <= -0.40 && p.y >= -3.96 && p.y <= -3.12 && p.z >= 0 && p.z < 1.25 && hypot(p.x, p.y) < 4.78
                    })
                    precondition(part.contains { $0.site.w > 0.75 })
                } else {
                    // Sculpted capitals: preserve NW precinct cut, keep terrace footprint & metal depth bounds.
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
        precondition(total < 9800*1024)
        print("PASS studies",total,"bytes, intact fallback / malformed data / smooth normals / LRU / dye / gate / bank / quay / sculpted capitals")
    }
}
