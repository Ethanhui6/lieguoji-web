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

    /// Reusable same-frame troop screen projection shared between label
    /// avoidance (`beginAnnotations`) and troop badge drawing (`beginTroopPass`)
    /// so markers, badges and place names move in lockstep with zero drift.
    struct ProjectedTroop: Equatable, Sendable {
        let spriteIdx: Int
        let sx: Float
        let sy: Float
        let markerSize: Float
        let spreadX: Float
        let spreadY: Float
        let inViewport: Bool
    }

    /// Balanced portrait full-map framing that keeps the chart's original
    /// aspect ratio while trimming oversized top/bottom blank paper slabs and
    /// aligning title clearance between top chrome and bottom dock.
    struct PortraitFraming: Equatable, Sendable {
        let bands: SIMD4<Float>
        let opticalCenterY: Float
        let titleSafeTop: Float
        let titleSafeBottom: Float
    }

    var safeRect: Box { safe }
    var currentHUD: MapHUDLayout { chrome }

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

    /// Check HUD chrome and command-bar masks only (without rejecting against
    /// troop marker cells), suitable for combat float paths and status captions.
    func allowsChrome(_ box: Box, padding p: Float = 0) -> Bool {
        guard box.minX.isFinite, box.maxX.isFinite, box.minY.isFinite, box.maxY.isFinite,
              p.isFinite, box.minX < box.maxX, box.minY < box.maxY else { return false }
        guard safe.minX < safe.maxX, safe.minY < safe.maxY else { return false }
        guard box.minX >= safe.minX + p, box.minY >= safe.minY + p,
              box.maxX <= safe.maxX - p, box.maxY <= safe.maxY - p else { return false }
        for mask in masks {
            if box.minX < mask.maxX + p && mask.minX < box.maxX + p &&
               box.minY < mask.maxY + p && mask.minY < box.maxY + p {
                return false
            }
        }
        return true
    }

    /// Cartographic nation-name placement guard: keeps the country title clear of
    /// top/bottom/side HUD bars while NEVER erasing a sovereign nation's name just
    /// because armies or badges stand inside its territory.
    /// - When `allowEdgeBleed == false` (default): requires the full title inside
    ///   `safe` so an unclipped short name cleanly beats a viewport-clipped long name.
    /// - When `allowEdgeBleed == true`: fallback for wide empires spanning a screen
    ///   border, allowing partial edge bleed as long as the center & >=50% width / >=60% height fit.
    func allowsNation(_ box: Box, padding p: Float = 0, allowEdgeBleed: Bool = false) -> Bool {
        guard box.minX.isFinite, box.maxX.isFinite, box.minY.isFinite, box.maxY.isFinite,
              p.isFinite, box.minX < box.maxX, box.minY < box.maxY else { return false }
        guard safe.minX < safe.maxX, safe.minY < safe.maxY else { return false }
        if !allowEdgeBleed {
            guard box.minX >= safe.minX + p, box.minY >= safe.minY + p,
                  box.maxX <= safe.maxX - p, box.maxY <= safe.maxY - p else { return false }
            for mask in masks {
                if box.minX < mask.maxX && mask.minX < box.maxX &&
                   box.minY < mask.maxY && mask.minY < box.maxY {
                    return false
                }
            }
            return true
        }
        let cx = (box.minX + box.maxX) * 0.5
        let cy = (box.minY + box.maxY) * 0.5
        // Require the title's optical center to lie inside the unobstructed map band.
        guard cx >= safe.minX + p, cx <= safe.maxX - p,
              cy >= safe.minY + p, cy <= safe.maxY - p else { return false }
        let interW = max(0, min(box.maxX, safe.maxX) - max(box.minX, safe.minX))
        let interH = max(0, min(box.maxY, safe.maxY) - max(box.minY, safe.minY))
        let boxW = max(1e-3, box.maxX - box.minX)
        let boxH = max(1e-3, box.maxY - box.minY)
        // At least 50% width and 60% height must remain within the safe map canvas.
        guard interW >= boxW * 0.50, interH >= boxH * 0.60 else { return false }
        for mask in masks {
            // Only reject if the label's vertical center band sits under an explicit HUD mask.
            let midBand = Box(minX: max(box.minX, cx - boxW * 0.30), maxX: min(box.maxX, cx + boxW * 0.30),
                              minY: max(box.minY, cy - boxH * 0.25), maxY: min(box.maxY, cy + boxH * 0.25))
            if midBand.minX < mask.maxX && mask.minX < midBand.maxX &&
               midBand.minY < mask.maxY && mask.minY < midBand.maxY {
                return false
            }
        }
        return true
    }

    /// Verify that a swept battle float path clears the top bar, any newly
    /// appearing command banner, the bottom dock, and landscape side chrome.
    func allowsFloat(_ rect: CGRect, padding p: Float = 2) -> Bool {
        guard !rect.isNull, !rect.isInfinite, !rect.isEmpty,
              rect.minX.isFinite, rect.maxX.isFinite,
              rect.minY.isFinite, rect.maxY.isFinite else { return false }
        let box = Box(minX: Float(rect.minX), maxX: Float(rect.maxX),
                      minY: Float(rect.minY), maxY: Float(rect.maxY))
        return allowsChrome(box, padding: p)
    }

    /// Project a unit's world position + spread once per frame so annotation
    /// reservation and troop badge rendering consume identical screen coordinates.
    static func projectTroop(
        spriteIdx: Int,
        worldX: Float,
        worldY: Float,
        spreadX: Float,
        spreadY: Float,
        markerSize: Float,
        camera: MapCamera,
        viewport: CGSize
    ) -> ProjectedTroop? {
        guard worldX.isFinite, worldY.isFinite, spreadX.isFinite, spreadY.isFinite,
              markerSize.isFinite, markerSize > 0,
              viewport.width.isFinite, viewport.height.isFinite,
              viewport.width > 0, viewport.height > 0, camera.isValid else { return nil }
        let w = Float(viewport.width), h = Float(viewport.height)
        let delta = camera.screenDelta(Double(worldX) - camera.centerX, Double(worldY) - camera.centerY)
        guard delta.x.isFinite, delta.y.isFinite else { return nil }
        let sx = w * 0.5 + Float(delta.x) + spreadX * markerSize
        let sy = h * 0.5 + Float(delta.y) + spreadY * markerSize
        guard sx.isFinite, sy.isFinite else { return nil }
        let half = markerSize * 0.62
        let visible = (sx + half >= 0 && sx - half <= w && sy + half >= 0 && sy - half <= h)
        return ProjectedTroop(
            spriteIdx: spriteIdx,
            sx: sx,
            sy: sy,
            markerSize: markerSize,
            spreadX: spreadX * markerSize,
            spreadY: spreadY * markerSize,
            inViewport: visible
        )
    }

    /// Adaptive troop clustering radius for dense mountain battlefields and
    /// military view: stays compact on open plains and widens smoothly when
    /// many units crowd the viewport so badges stay legible without overlapping.
    static func denseClusterRadius(scale: Double, military: Bool, visibleUnits: Int) -> Float {
        guard scale.isFinite, scale > 0 else { return 24 }
        let base: Float = military ? 26 : 24
        let crowding = max(0, min(1, Float(visibleUnits - 12) / 32))
        let zoomFactor: Float = scale < 3.0 ? 1.0 : (scale < 6.5 ? 0.85 : 0.72)
        return base + crowding * (military ? 12 : 16) * zoomFactor
    }

    /// Cap non-priority individual badge spacing in dense mountain clusters
    /// while always preserving selected and actively fighting priority badges.
    static func mountainBadgePadding(visibleUnits: Int, military: Bool, priority: Int) -> Float {
        if priority >= 2 { return 1 }
        let dense = visibleUnits >= 18
        if priority == 1 { return dense ? 3 : 2 }
        return dense ? (military ? 5 : 6) : 3
    }

    /// Compute balanced portrait folio framing without altering the map's
    /// aspect ratio: caps oversized top/bottom blank paper slabs on tall
    /// portrait screens and reports the optical title safe zone between HUD bars.
    static func portraitFraming(
        rawBands: SIMD4<Float>,
        mapWidth: Float,
        mapHeight: Float,
        scale: Float,
        viewport: CGSize,
        chrome: MapHUDLayout
    ) -> PortraitFraming {
        let w = Float(viewport.width), h = Float(viewport.height)
        guard w.isFinite, h.isFinite, w > 0, h > 0,
              mapWidth.isFinite, mapHeight.isFinite, mapWidth > 0, mapHeight > 0,
              scale.isFinite, scale > 0 else {
            return PortraitFraming(bands: rawBands, opticalCenterY: max(0, h * 0.5),
                                   titleSafeTop: 0, titleSafeBottom: max(0, h))
        }
        let wide = w > h
        let topClear: Float = chrome.visible ? max(wide ? 47 : 48, Float(chrome.top)) : 12
        let bottomBase: Float = chrome.visible && !wide ? (w < 364 ? 116 : 58) : 12
        let bottomClear: Float = chrome.visible ? max(bottomBase, Float(chrome.bottom)) : 12
        let opticalCenterY = (topClear + max(topClear, h - bottomClear)) * 0.5

        var adjusted = rawBands
        if !wide && rawBands.w > 0.001 {
            let chartH = mapHeight * scale
            // Keep a sleek, museum-grade rounded border around the chart instead
            // of oversized top/bottom blank slabs behind the HUD bars.
            let maxPaperY = max(14 * rawBands.w, min(max(rawBands.x * 1.4, 24 * rawBands.w), max(22, chartH * 0.16)))
            if adjusted.y > maxPaperY {
                adjusted.y = maxPaperY
            }
        }
        return PortraitFraming(
            bands: adjusted,
            opticalCenterY: opticalCenterY,
            titleSafeTop: topClear + 4,
            titleSafeBottom: max(topClear + 4, h - bottomClear - 4)
        )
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
