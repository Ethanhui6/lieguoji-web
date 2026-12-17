import Foundation
import LieguojiCore

/// Measured in view points. Visibility and control sizes are independent of the
/// map camera, including while a pinch is waiting for its next drawable.
struct MapHUDLayout: Equatable {
    enum Mode { case visible, expandOnly, hidden }
    var mode: Mode = .visible
    var top: CGFloat = 0
    var bottom: CGFloat = 0
    var visible: Bool { mode == .visible }

    static func measured(_ extent: CGFloat) -> CGFloat {
        extent.isFinite && extent > 0 ? ceil(extent) : 0
    }
}

/// All coordinates are in view points. Avoid snapping an actual map anchor to the
/// occupancy grid. Only the bounds used to reject a lower-priority label expand.
struct MapAnnotationLayout {
    typealias Box = MapLODLayout.ScreenRect
    private(set) var masks: [Box] = []
    private(set) var markers: [Box] = []
    private var pending: [Box] = []
    private var occupied = MapLODLayout.SpatialGrid(cellSize: 40)
    private var safe = Box(minX: 0, maxX: 0, minY: 0, maxY: 0)
    private var viewport = CGSize.zero
    private var chrome = MapHUDLayout()

    mutating func begin() {
        pending.removeAll(keepingCapacity: true)
    }

    mutating func marker(x: Float, y: Float, size: Float, viewport: CGSize, badge: Bool) {
        let w = Float(viewport.width), h = Float(viewport.height)
        guard x.isFinite, y.isFinite, size.isFinite, size > 0 else { return }
        let half = size * 0.62
        guard x + half >= 0, x - half <= w, y + half >= 0, y - half <= h else { return }
        // Accumulate sub-point movement in the same cell. Headroom is included
        // on both sides because the badge can flip above near a bottom control.
        let px = (x / 6).rounded() * 6, py = (y / 6).rounded() * 6
        let hw = (badge ? max(23, half) : half) + 3
        let hh = (badge ? half + 19 : half) + 3
        pending.append(.init(minX: px - hw, maxX: px + hw, minY: py - hh, maxY: py + hh))
    }

    mutating func finish(viewport size: CGSize, chrome next: MapHUDLayout) -> Bool {
        guard size != viewport || next != chrome || pending != markers else { return false }
        viewport = size
        chrome = next
        let hud = next.visible
        swap(&markers, &pending)
        masks.removeAll(keepingCapacity: true)
        let w = Float(size.width), h = Float(size.height)
        let wide = w > h
        let left: Float = hud && wide ? 62 : 0
        let top: Float = hud ? max(wide ? 47 : 48, Float(next.top)) : 0
        let standard: Float = hud && !wide ? (w < 364 ? 116 : 58) : 0
        let bottom = max(standard, Float(next.bottom))
        safe = .init(minX: left, maxX: w, minY: top, maxY: h - bottom)
        if top > 0 { masks.append(.init(minX: 0, maxX: w, minY: 0, maxY: top)) }
        if left > 0 { masks.append(.init(minX: 0, maxX: left, minY: 0, maxY: h)) }
        if bottom > 0 { masks.append(.init(minX: 0, maxX: w, minY: h-bottom, maxY: h)) }
        occupied.clear()
        if next.mode == .expandOnly {
            // The rest of the top edge is available in clean-map mode.
            let expand = Box(minX: max(0, w - 94), maxX: w, minY: 0, maxY: 54)
            masks.append(expand)
            occupied.insert(expand)
        }
        for box in markers { occupied.insert(box) }
        return true
    }

    func allows(_ box: Box, padding p: Float = 0) -> Bool {
        box.minX >= safe.minX + p && box.minY >= safe.minY + p &&
        box.maxX <= safe.maxX - p && box.maxY <= safe.maxY - p &&
        box.minX < box.maxX && box.minY < box.maxY && !occupied.overlaps(box)
    }

    /// Only switch to the catalog's compact title for a meaningful increase in
    /// legibility. Different entry/exit thresholds keep a pinching hand steady.
    static func prefersBrief(title: Float, brief: Float, hadBrief: Bool) -> Bool {
        title < (hadBrief ? 9.4 : 8.3) && brief >= title * 1.10
    }

    /// A rotated envelope encloses all glyphs, including both lines. Never
    /// intersect it with the screen before testing whether the entire run fits.
    static func screenBounds(_ box: Box, camera: MapCamera, viewport: CGSize) -> Box {
        let scale = Float(camera.scale), b = SIMD4<Float>(camera.basis)
        let x = (box.minX + box.maxX) * 0.5 - Float(camera.centerX)
        let y = (box.minY + box.maxY) * 0.5 - Float(camera.centerY)
        let cx = Float(viewport.width) * 0.5 + (b.x*x - b.y*y)*scale
        let cy = Float(viewport.height) * 0.5 + (b.y*x + b.x*y)*scale*b.z
        let dx = (box.maxX - box.minX) * 0.5 * scale
        let dy = (box.maxY - box.minY) * 0.5 * scale
        let w = abs(b.x*dx) + abs(b.y*dy) + 1.5
        let h = (abs(b.y*dx) + abs(b.x*dy)) * abs(b.z) + 1.5
        return .init(minX: cx-w, maxX: cx+w, minY: cy-h, maxY: cy+h)
    }
}
