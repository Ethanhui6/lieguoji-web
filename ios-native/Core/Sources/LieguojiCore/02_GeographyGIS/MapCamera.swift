import Foundation

/// Orthographic tabletop. Positive headings turn clockwise in screen coordinates.
/// The same transform drives drawing, labels and picking, so a tap always lands on the cell drawn under it.
public struct MapCamera: Equatable, Sendable {
    public var centerX: Double
    public var centerY: Double
    /// Screen points per map unit.
    public var scale: Double
    public private(set) var heading: Double = 0
    public private(set) var pitch: Double = 0
    /// Cos/sin pairs shared with the Metal vertex shader. Never recompute trig per label.
    public private(set) var basis = SIMD4<Double>(1, 0, 1, 0)

    public static func tabletopPitch(at scale: Double) -> Double {
        let t = max(0, min(1, (scale - 6) / 16))
        return (38.0 * Double.pi / 180) * t * t * (3 - 2 * t)
    }

    public func oriented(heading: Double, pitch: Double) -> Self {
        guard heading.isFinite, pitch.isFinite else { return self }
        var next = self
        next.heading = atan2(sin(heading), cos(heading))
        next.pitch = min(Double.pi / 4, max(0, pitch))
        next.basis = SIMD4(cos(next.heading), sin(next.heading), cos(next.pitch), sin(next.pitch))
        return next
    }

    public func screenDelta(_ x: Double, _ y: Double) -> (x: Double, y: Double) {
        ((basis.x * x - basis.y * y) * scale, (basis.y * x + basis.x * y) * basis.z * scale)
    }

    public func worldDelta(_ x: Double, _ y: Double) -> (x: Double, y: Double) {
        let v = y / basis.z
        return ((basis.x * x + basis.y * v) / scale, (basis.x * v - basis.y * x) / scale)
    }

    public func halfExtents(width: Double, height: Double) -> (x: Double, y: Double) {
        let w = width * 0.5 / scale, h = height * 0.5 / (basis.z * scale)
        return (abs(basis.x) * w + abs(basis.y) * h, abs(basis.y) * w + abs(basis.x) * h)
    }

    /// A map rotated relative to the viewport can expose the desk even when its screen bounds cover it.
    public func exposesDesk(map: (width: Double, height: Double), viewport: (width: Double, height: Double)) -> Bool {
        let half = halfExtents(width: viewport.width, height: viewport.height)
        return centerX - half.x < 0 || centerY - half.y < 0
            || centerX + half.x > map.width || centerY + half.y > map.height
    }

    public func screenBounds(map: (Double, Double), viewport: (Double, Double)) -> (minX: Double, minY: Double, maxX: Double, maxY: Double) {
        let mid = toScreen(x: map.0 * 0.5, y: map.1 * 0.5, viewport: viewport)
        let dx = (abs(basis.x) * map.0 + abs(basis.y) * map.1) * scale * 0.5
        let dy = (abs(basis.y) * map.0 + abs(basis.x) * map.1) * scale * basis.z * 0.5
        return (mid.x - dx, mid.y - dy, mid.x + dx, mid.y + dy)
    }

    public init(centerX: Double, centerY: Double, scale: Double) {
        self.centerX = centerX.isFinite ? centerX : 0
        self.centerY = centerY.isFinite ? centerY : 0
        self.scale = (scale.isFinite && scale > 1e-6) ? scale : 1
    }

    public var isValid: Bool { centerX.isFinite && centerY.isFinite && scale.isFinite && scale > 1e-6 }

    public func toScreen(x: Double, y: Double, viewport: (width: Double, height: Double)) -> (x: Double, y: Double) {
        guard x.isFinite, y.isFinite, isValid else { return (viewport.width / 2, viewport.height / 2) }
        let p = screenDelta(x - centerX, y - centerY)
        return (p.x + viewport.width / 2, p.y + viewport.height / 2)
    }
    public func toWorld(x: Double, y: Double, viewport: (width: Double, height: Double)) -> (x: Double, y: Double) {
        guard x.isFinite, y.isFinite, isValid else { return (centerX, centerY) }
        let p = worldDelta(x - viewport.width / 2, y - viewport.height / 2)
        return (p.x + centerX, p.y + centerY)
    }

    /// Whole map visible ("aspect fit" with graceful margin for the scroll rollers & finials) and the closest zoom allowed (about 8 cells across a phone).
    public static func scaleBounds(map: (width: Double, height: Double), viewport: (width: Double, height: Double)) -> ClosedRange<Double> {
        let mw = max(1, map.width.isFinite ? map.width : 1600), mh = max(1, map.height.isFinite ? map.height : 900)
        let vw = max(1, viewport.width.isFinite ? viewport.width : 390), vh = max(1, viewport.height.isFinite ? viewport.height : 844)
        let rawFit = max(1e-4, min(vw / mw, vh / mh))
        let framedFit = max(1e-4, min(vw / (mw * 1.11), vh / (mh * 1.11)))
        return framedFit...(rawFit * 180)
    }
    public static func fit(map: (width: Double, height: Double), viewport: (width: Double, height: Double)) -> MapCamera {
        MapCamera(centerX: map.width / 2, centerY: map.height / 2, scale: scaleBounds(map: map, viewport: viewport).lowerBound)
    }
    /// Covers the viewport (no empty bands on a phone in portrait), which is how the game opens.
    public static func cover(map: (width: Double, height: Double), viewport: (width: Double, height: Double)) -> MapCamera {
        let bounds = scaleBounds(map: map, viewport: viewport)
        let mw = max(1, map.width), mh = max(1, map.height)
        let cover = max(viewport.width / mw, viewport.height / mh)
        let safeCover = cover.isFinite ? cover : bounds.lowerBound
        return MapCamera(centerX: mw / 2, centerY: mh / 2, scale: min(bounds.upperBound, max(bounds.lowerBound, safeCover)))
    }

    /// Moves by a screen delta (finger motion): the map follows the finger.
    public func panned(dx: Double, dy: Double) -> MapCamera {
        guard dx.isFinite, dy.isFinite, isValid else { return self }
        var c = self
        let delta = worldDelta(dx, dy)
        c.centerX -= delta.x
        c.centerY -= delta.y
        return c
    }
    /// Zooms by a factor while the map point under the screen anchor stays under it.
    public func zoomed(by factor: Double, anchorX: Double, anchorY: Double, viewport: (width: Double, height: Double), bounds: ClosedRange<Double>, tabletop: Bool = false, turn: Double = 0) -> MapCamera {
        guard factor.isFinite, factor > 0, anchorX.isFinite, anchorY.isFinite, isValid else { return self }
        let anchor = toWorld(x: anchorX, y: anchorY, viewport: viewport)
        let next = max(1e-4, min(bounds.upperBound, max(bounds.lowerBound, scale * factor)))
        var c = self
        c.scale = next
        if tabletop {
            // Unwind through the transition band so the entire scroll is always north up.
            let newPitch = Self.tabletopPitch(at: next)
            let x = max(0, min(1, (next - 3) / 3))
            let y = max(0, min(1, (scale - 3) / 3))
            let yaw = (heading + (next >= 6 ? turn : 0)) * (x < y ? x / max(y, 1e-8) : 1)
            c = c.oriented(heading: next <= 3 ? 0 : yaw, pitch: newPitch)
        }
        let d = c.worldDelta(anchorX - viewport.width / 2, anchorY - viewport.height / 2)
        c.centerX = anchor.x - d.x
        c.centerY = anchor.y - d.y
        return c
    }
    /// Keeps the map on screen: the centre may not leave the map, and a map smaller than the
    /// viewport stays centred on that axis. Also guards against NaN/Inf so the renderer never blanks out.
    public func clamped(map: (width: Double, height: Double), viewport: (width: Double, height: Double), margin: Double = 0) -> MapCamera {
        let mw = max(1, map.width.isFinite ? map.width : 1600), mh = max(1, map.height.isFinite ? map.height : 900)
        let vw = max(1, viewport.width.isFinite ? viewport.width : 390), vh = max(1, viewport.height.isFinite ? viewport.height : 844)
        let b = Self.scaleBounds(map: (mw, mh), viewport: (vw, vh))
        let safeScale = (scale.isFinite && scale > 1e-6) ? min(b.upperBound, max(b.lowerBound, scale)) : b.lowerBound
        var c = self
        c.scale = safeScale
        var ext = c.halfExtents(width: vw, height: vh)
        if margin.isFinite && margin > 0 {
            // A rotated viewport's bounding box has four corners outside the
            // screen. Inscribe the allowed corner offsets in the usable screen
            // instead, so pulling to any map corner leaves it clear of the HUD.
            // Zero-margin cameras continue to cover the entire viewport.
            // Keep the clearance in screen points on each axis. On a tall
            // phone the top of the scroll can be pulled below a news banner.
            let room = margin * safeScale
            let w = (vw * 0.5 - min(room, 0.40 * vw)) / safeScale
            let h = (vh * 0.5 - min(room, 0.40 * vh)) / (safeScale * c.basis.z)
            let a = abs(c.basis.x), b = abs(c.basis.y)
            let x = a * w + b * h, y = b * w + a * h
            let fit = min(1, w / (a * x + b * y), h / (b * x + a * y))
            ext = (x * fit, y * fit)
        }
        func axis(_ value: Double, _ size: Double, _ half: Double) -> Double {
            let v = value.isFinite ? value : size / 2
            return size <= half * 2 ? size / 2 : min(size - half, max(half, v))
        }
        c.centerX = axis(centerX, mw, ext.x)
        c.centerY = axis(centerY, mh, ext.y)
        return c
    }
    /// 计算在底部抽屉（竖屏）或右侧边栏（横屏）覆盖下，将目标世界坐标精准置于“上方/左侧可视安全区正中央”所需的镜头位置。
    public static func focused(worldX: Double, worldY: Double, scale: Double,
                               viewport: (width: Double, height: Double),
                               bottomFraction: Double = 0, trailingFraction: Double = 0,
                               topInset: Double = 96, leadInset: Double = 58,
                               heading: Double = 0, pitch: Double = 0) -> MapCamera {
        let safeScale = max(1e-4, scale.isFinite ? scale : 1)
        let vw = max(1, viewport.width.isFinite ? viewport.width : 390)
        let vh = max(1, viewport.height.isFinite ? viewport.height : 844)
        let targetX: Double
        if trailingFraction > 0.05 {
            let visibleRight = max(leadInset + 40, vw * (1.0 - min(0.65, trailingFraction)))
            targetX = (leadInset + visibleRight) * 0.5
        } else {
            targetX = vw * 0.5
        }
        let targetY: Double
        if bottomFraction > 0.05 {
            let visibleBottom = max(topInset + 40, vh * (1.0 - min(0.72, bottomFraction)))
            targetY = (topInset + visibleBottom) * 0.5
        } else {
            targetY = vh * 0.5
        }
        var c = MapCamera(centerX: worldX, centerY: worldY, scale: safeScale)
            .oriented(heading: heading, pitch: pitch)
        let delta = c.worldDelta(vw * 0.5 - targetX, vh * 0.5 - targetY)
        c.centerX += delta.x
        c.centerY += delta.y
        return c
    }

    /// 查看都城: the camera that shows a place close up, the place `lift` of the screen's height above
    /// the centre (a page covers the lower part). It always zooms in to at least `closeness` × the
    /// whole-map scale, so the tap is seen even when the camera already looks at the place.
    public static func spotlight(x: Double, y: Double, from current: MapCamera, map: (width: Double, height: Double), viewport: (width: Double, height: Double),
                                 closeness: Double = 10, lift: Double = 0.2) -> MapCamera {
        guard x.isFinite, y.isFinite else { return current.clamped(map: map, viewport: viewport) }
        let b = scaleBounds(map: map, viewport: viewport)
        let baseScale = current.scale.isFinite ? current.scale : b.lowerBound
        let scale = max(1e-4, min(b.upperBound, max(baseScale, b.lowerBound * closeness)))
        return MapCamera(centerX: x, centerY: y + viewport.height * lift / scale, scale: scale).clamped(map: map, viewport: viewport)
    }
    public static func interpolate(_ a: MapCamera, _ b: MapCamera, _ t: Double) -> MapCamera {
        let k = t.isFinite ? min(1, max(0, t)) : 1
        guard a.isValid, b.isValid else { return b.isValid ? b : a }
        // Zoom interpolates in log space so a zoom animation feels uniform.
        let s = a.scale > 0 && b.scale > 0 ? exp(log(a.scale) + (log(b.scale) - log(a.scale)) * k) : b.scale
        if k == 0 { return a }; if k == 1 { return b }
        let delta = atan2(sin(b.heading - a.heading), cos(b.heading - a.heading))
        return MapCamera(centerX: a.centerX + (b.centerX - a.centerX) * k, centerY: a.centerY + (b.centerY - a.centerY) * k, scale: s)
            .oriented(heading: a.heading + delta * k, pitch: a.pitch + (b.pitch - a.pitch) * k)
    }

    /// 抛物线鹰眼飞跃（Parabolic Eagle-Eye Arc）：长距离跳转时先微微拉高视野（展卷），越过山海后再俯冲落定，避免贴地瞬移眩晕。
    public static func arcInterpolate(_ a: MapCamera, _ b: MapCamera, _ t: Double, bounds: ClosedRange<Double>) -> MapCamera {
        var base = interpolate(a, b, t)
        let k = t.isFinite ? min(1, max(0, t)) : 1
        let dist = hypot(b.centerX - a.centerX, b.centerY - a.centerY)
        let minScale = max(1e-4, min(a.scale, b.scale))
        let screenSpan = dist * minScale
        if screenSpan > 260 {
            let dipStrength = min(0.38, (screenSpan - 260) / 1400 * 0.38)
            let arc = 1.0 - dipStrength * sin(.pi * k)
            base.scale = max(bounds.lowerBound, min(bounds.upperBound, base.scale * arc))
        }
        return base
    }
}
