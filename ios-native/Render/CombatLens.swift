import Foundation
import LieguojiCore

/// Persistent combat uses the same projection and priority for Metal and Core Animation.
/// Retain the source snapshot only when a GPU batch is too large to travel with the camera.
struct CombatLens {
    struct Frame {
        var effects: MapEffects
        var encircled: [SIMD2<Float>]
    }

    private static func indices<T>(_ rows: [T], limit: Int, camera: MapCamera?, viewport: CGSize,
                                   margin: CGFloat, at: (T) -> (Double, Double)) -> [Int] {
        guard let camera, camera.isValid else { return [] }
        let size = (width: Double(viewport.width), height: Double(viewport.height))
        return CombatViewportPriority.select(count: rows.count, limit: limit, viewport: viewport,
                                             margin: margin) { index in
            let (x, y) = at(rows[index])
            guard x.isFinite, y.isFinite else { return CGPoint(x: CGFloat.nan, y: CGFloat.nan) }
            let p = camera.toScreen(x: x, y: y, viewport: size)
            return CGPoint(x: p.x, y: p.y)
        }
    }

    static func layers<T>(_ rows: [T], limit: Int, camera: MapCamera?, viewport: CGSize,
                          at: (T) -> (Double, Double)) -> [T] {
        indices(rows, limit: limit, camera: camera, viewport: viewport, margin: 120, at: at).map { rows[$0] }
    }

    // nil keeps a whole, already bounded array. An empty selection means no visible points.
    private struct Selection: Equatable {
        let battles, sieges, blockades, landings, encircled: [Int]?

        init(_ frame: Frame, camera: MapCamera, viewport: CGSize) {
            func choose<T>(_ rows: [T], _ limit: Int, at: (T) -> (Double, Double)) -> [Int]? {
                guard rows.count > limit else { return nil }
                // Reordering the same visible points must not cause another GPU write.
                return CombatLens.indices(rows, limit: limit, camera: camera, viewport: viewport,
                                          margin: 48, at: at).sorted()
            }
            battles = choose(frame.effects.battles, 48) { ($0.x, $0.y) }
            sieges = choose(frame.effects.sieges, 48) { ($0.x, $0.y) }
            blockades = choose(frame.effects.blockades, 32) { ($0.x, $0.y) }
            landings = choose(frame.effects.landings, 24) { ($0.x, $0.y) }
            encircled = choose(frame.encircled, 32) { (Double($0.x), Double($0.y)) }
        }

        var limited: Bool {
            battles != nil || sieges != nil || blockades != nil || landings != nil || encircled != nil
        }

        func materialize(_ frame: Frame) -> Frame {
            var result = frame
            if let battles { result.effects.battles = battles.map { frame.effects.battles[$0] } }
            if let sieges { result.effects.sieges = sieges.map { frame.effects.sieges[$0] } }
            if let blockades { result.effects.blockades = blockades.map { frame.effects.blockades[$0] } }
            if let landings { result.effects.landings = landings.map { frame.effects.landings[$0] } }
            if let encircled { result.encircled = encircled.map { frame.encircled[$0] } }
            return result
        }
    }

    private var source: Frame?
    private var previous: Selection?
    private var lastCamera: MapCamera?
    private var lastSize = CGSize.zero

    mutating func install(_ effects: MapEffects, encircled: [SIMD2<Float>],
                          camera: MapCamera, viewport: CGSize, enabled: Bool) -> Frame {
        self = CombatLens()
        guard enabled else { return Frame(effects: MapEffects(), encircled: []) }
        let frame = Frame(effects: effects, encircled: encircled)
        let selection = Selection(frame, camera: camera, viewport: viewport)
        guard selection.limited else { return frame }
        source = frame
        previous = selection
        lastCamera = camera
        lastSize = viewport
        return selection.materialize(frame)
    }

    mutating func move(camera: MapCamera, viewport: CGSize) -> Frame? {
        guard let source, camera != lastCamera || viewport != lastSize else { return nil }
        lastCamera = camera
        lastSize = viewport
        let selection = Selection(source, camera: camera, viewport: viewport)
        guard selection != previous else { return nil }
        previous = selection
        return selection.materialize(source)
    }
}
