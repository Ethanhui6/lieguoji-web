import Foundation
@testable import LieguojiCore

/// Compiled with the real mesh builder and a counting encoder by prepare_viewport_666.py.
extension Viewport666Probe {
    static func verifyMap(_ map: WorldMap, name: String) {
        var samples = [(CGRect, Range<Int>)]()
        for i in 0..<15 {
            let j = i * 3
            samples.append((CGRect(x: i * 2, y: 1, width: 2, height: 1), j..<(j + 3)))
        }
        let edges = ViewportBackingCachePlanner(tiles: samples)
        for n in 0...3600 {
            let r = CGRect(x: Double(n) / 100.0, y: 0, width: 4, height: 2)
            let got = edges.visibleRanges(in: r).flatMap { Array($0) }
            let want = samples.filter { $0.0.intersects(r) }.flatMap { Array($0.1) }
            precondition(got == want)
        }
        precondition(edges.visibleRanges(in: .null).isEmpty && edges.visibleRanges(in: .infinite).isEmpty)
        func check(_ ok: Bool, line: Int = #line) {
            guard !ok else { return }
            say("FAIL \(name) at generated line \(line)")
            fatalError()
        }
        say("MAP \(name) cells=\(map.cellCount)")
        let device = MTLDevice()
        let cell = CellMesh(map: map)
        let land = ChunkedIndexMesh.build(device: device, positions: cell.positions, indices: cell.indices,
                                          mapWidth: map.width, mapHeight: map.height)!
        say("MESH land=\(land.count)")
        let mountains = MountainRelief(map)
        let planner = ViewportBackingCachePlanner(tiles: mountains.tiles.map { ($0.bounds, $0.range) })
        let mouths = RiverMouth.find(map, lakes: Set(InlandWater.displayLakeCells(map)))
        let rivers = MapLayers.stylizedRiverMesh(from: map.rivers, outlets: mouths.tips)
        let relief = MapLayers.relief(map).vertices

        typealias Draw = (MTLRenderCommandEncoder, CGRect) -> Void
        var layers = [(String, [SpatialChunkRange], Draw)]()
        // Check the actual sorted upload against every chunk's extents. A
        // disjoint chunk therefore cannot contain even a crossing triangle.
        func verify(_ chunks: [SpatialChunkRange], _ xy: (Int) -> (Float,Float)) {
            guard chunks.count > 1 else { return }
            var end = 0
            for c in chunks {
                check(c.offset == end && c.count.isMultiple(of: 3))
                end += c.count
                for i in c.offset..<end {
                    let (x,y) = xy(i)
                    check(x >= c.minX && x <= c.maxX && y >= c.minY && y <= c.maxY)
                }
            }
        }
        land.buffer.data.withUnsafeBytes { data in
            let indices = data.bindMemory(to: UInt32.self)
            verify(land.chunks) { i in
                let p = Int(indices[i]) * 2
                return (cell.positions[p],cell.positions[p+1])
            }
        }
        layers.append(("land", land.chunks, { e, rect in land.draw(encoder: e, visibleRect: rect, cull: true) }))
        for (label,vertices,stride) in [("rivers",rivers,4),("relief",relief,6)] where !vertices.isEmpty {
            let v = ChunkedVertexLayer.build(device: device, vertices: vertices, stride: stride,
                                            vertsPerPrimitive: 3, mapWidth: map.width, mapHeight: map.height)!
            v.buffer.data.withUnsafeBytes { data in
                let floats = data.bindMemory(to: Float.self)
                verify(v.chunks) { i in (floats[i*stride],floats[i*stride+1]) }
            }
            layers.append((label,v.chunks,{ e, rect in v.draw(encoder:e,visibleRect:rect,cull:true) }))
        }
        say("MESH verified layer count \(layers.count) ridges=\(mountains.tiles.count)")
        let encoder = MTLRenderCommandEncoder()
        let sizes = [CGSize(width:390,height:844),CGSize(width:844,height:390)]
        for scale in [4.8,13.0,34.0] {
            var old = 0, new = 0, draws = 0, merged = 0
            let before = planner.candidateRebuilds
            for i in 0..<300 {
                let group = i / 30, step = Double(min(24,i % 30)) / 24
                let x = Double(map.width) * (0.05 + 0.1 * Double(group)) + 120 * (step-0.5)/scale
                let y = Double(map.height) * (0.5 + 0.32 * sin(Double(group)*1.82)) + 50 * (step-0.5)/scale
                let cam = MapCamera(centerX:x,centerY:y,scale:scale)
                    .oriented(heading: group.isMultiple(of: 2) ? 0 : step * 0.65,
                              pitch: group.isMultiple(of: 3) ? 0 : MapCamera.tabletopPitch(at:scale))
                let b = Bounds(camera:cam,lastViewportSize:sizes[(group / 2) % 2])
                let screen = b.currentVisibleWorldRect(includeMarkerMargin:false)
                let tight = b.currentVisibleWorldRect(paddingMultiplier:1.08,includeMarkerMargin:false)
                let padded = b.currentVisibleWorldRect(paddingMultiplier:1.08)
                func encloses(_ a: CGRect, _ b: CGRect) -> Bool {
                    a.minX <= b.minX && a.minY <= b.minY && a.maxX >= b.maxX && a.maxY >= b.maxY
                }
                check(encloses(padded,tight) && encloses(tight,screen))
                for (_,chunks,draw) in layers {
                    encoder.ranges.removeAll(keepingCapacity:true)
                    draw(encoder,padded)
                    old += encoder.ranges.reduce(0) { $0 + $1.count }
                    encoder.ranges.removeAll(keepingCapacity:true)
                    draw(encoder,tight)
                    new += encoder.ranges.reduce(0) { $0 + $1.count }
                    for c in chunks {
                        if encoder.ranges.contains(where: { $0.lowerBound <= c.offset && $0.upperBound >= c.offset + c.count }) { continue }
                        check(Double(c.maxX) < screen.minX || Double(c.minX) > screen.maxX ||
                                     Double(c.maxY) < screen.minY || Double(c.minY) > screen.maxY)
                    }
                }
                let selected = mountains.tiles.filter { $0.bounds.intersects(screen) }
                let actual = planner.visibleRanges(in:screen)
                draws += selected.count
                merged += actual.count
                var n = 0
                for r in actual {
                    var cursor = r.lowerBound
                    while cursor < r.upperBound {
                        check(n < selected.count && selected[n].range.lowerBound == cursor)
                        cursor = selected[n].range.upperBound
                        n += 1
                    }
                    check(cursor == r.upperBound)
                }
                check(n == selected.count)
            }
            check(new <= old && merged <= draws)
            say("PASS \(name) scale=\(scale) frames=300 layers=\(layers.count) vertices=\(old)->\(new) ridgeCalls=\(draws)->\(merged) candidates=\(planner.candidateRebuilds-before)")
        }
    }
}
