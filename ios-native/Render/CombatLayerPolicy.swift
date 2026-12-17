import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Pure, deterministic visual layering & shoreline protection policy (v43.5.3 / Build 752):
/// 1. Keeps harbour shoreline corners crisp beside piers and berths.
/// 2. Enforces monotonic z-ordering and close-up vertical clearance for battles, sieges, and air flak over cities.
/// 3. Audits portrait, landscape, and clean-map viewport framing plus live troop hit accuracy.
enum CombatLayerPolicy {
    /// World-space protection radius around harbour anchors in `LakeShelf.protectedCorners`
    /// so curved beach/shallows fans do not warp across modern or historical quay banks.
    static let harbourCornerProtectionRadius: Float = 1.85

    /// Monotonic z-positions for `EffectsView` sublayers so lower vectors never cover crests
    /// and crests never cover readable combat callouts or floating text.
    enum LayerZ {
        static let groundVector: CGFloat = 10
        static let harbourStatus: CGFloat = 18
        static let siegeBar: CGFloat = 24
        static let battleCrest: CGFloat = 32
        static let transientBurst: CGFloat = 42
        static let combatCallout: CGFloat = 54
        static let floatText: CGFloat = 64
    }

    private static let liftStartScale: Double = 8.0
    private static let liftFullScale: Double = 34.0
    private static let liftInvSpan: Double = 1.0 / (34.0 - 8.0)

    /// World-space squared threshold (~2.0 map units) to treat a siege and a battle as sharing one city anchor.
    static let sharedCityRadiusSq: Double = 4.0

    @inline(__always)
    private static func smoothstep(_ t: Double) -> Double {
        let clamped = min(max(t, 0.0), 1.0)
        return clamped * clamped * (3.0 - 2.0 * clamped)
    }

    @inline(__always)
    private static func closeProgress(scale: Double) -> Double {
        guard scale.isFinite, scale > liftStartScale else { return 0.0 }
        if scale >= liftFullScale { return 1.0 }
        return smoothstep((scale - liftStartScale) * liftInvSpan)
    }

    /// Screen-space vertical offset (points, negative = upward) applied to a land/naval battle crest.
    /// Keeps the original `-19 * badgeScale` at overview/mid zoom and smoothly lifts clear of 3D city roofs
    /// from 8x to 34x when the battle sits on or beside a besieged/urban site.
    static func battleOffsetY(scale: Double, badgeScale: CGFloat, nearCity: Bool, pairedWithSiege: Bool) -> CGFloat {
        let k = badgeScale.isFinite && badgeScale > 0 ? badgeScale : 1.0
        let base = -19.0 * k
        guard nearCity || pairedWithSiege else { return base }
        let lift = CGFloat(30.0 * closeProgress(scale: scale))
        let pairExtra: CGFloat = pairedWithSiege ? 4.0 * k : 0.0
        return base - lift - pairExtra
    }

    /// Screen-space vertical offset (points, positive = below city base) for a siege progress bar.
    /// Drops neatly below the city/battle anchor whenever paired with an active battle or zoomed into 3D rooftops,
    /// eliminating overlap between siege bars, crossed swords, and city towers.
    static func siegeOffsetY(scale: Double, badgeScale: CGFloat, pairedWithBattle: Bool) -> CGFloat {
        let k = badgeScale.isFinite && badgeScale > 0 ? badgeScale : 1.0
        let close = closeProgress(scale: scale)
        if pairedWithBattle {
            return 16.0 * k + CGFloat(8.0 * close)
        }
        if close <= 0.0001 {
            return -14.0 * k
        }
        // Smoothly transition from upper-rim overview bar (-14*k) to lower city-collar bar (+16*k + 6)
        // as 3D buildings emerge above 8x zoom.
        let low = 16.0 * k + 6.0
        return (-14.0 * k) * CGFloat(1.0 - close) + low * CGFloat(close)
    }

    /// Screen-space upward lift (pixels/points, matching `MapShaders.swift` `gpuAirVertex` `kind == 2`)
    /// so close-up anti-aircraft flak bursts appear in the sky above city roofs rather than over the central keep.
    static func airFlakLiftPx(scale: Double) -> Float {
        Float(26.0 * closeProgress(scale: scale))
    }

    /// Returns true if two world-space coordinates are within the shared-city proximity radius.
    static func sharesCityAnchor(ax: Double, ay: Double, bx: Double, by: Double) -> Bool {
        guard ax.isFinite, ay.isFinite, bx.isFinite, by.isFinite else { return false }
        let dx = ax - bx, dy = ay - by
        return dx * dx + dy * dy <= sharedCityRadiusSq
    }

    struct AspectAudit: Equatable, Sendable {
        let mode: String
        let viewportWidth: Double
        let viewportHeight: Double
        let safeWidth: Double
        let safeHeight: Double
        let titleSafeSpan: Double
        let paperTopBottom: Float
        let valid: Bool
    }

    /// Audits one of the three primary display frames (`portrait`, `landscape`, `cleanMap`)
    /// for safe canvas span, non-overlapping top/bottom bands, and full-canvas release in clean mode.
    static func auditFraming(
        mode: String,
        viewport: CGSize,
        mapWidth: Float,
        mapHeight: Float,
        scale: Float,
        topChrome: CGFloat,
        bottomChrome: CGFloat,
        cleanMap: Bool
    ) -> AspectAudit {
        let chrome = MapHUDLayout(
            mode: cleanMap ? .expandOnly : .visible,
            top: cleanMap ? 0 : topChrome,
            bottom: cleanMap ? 0 : bottomChrome
        )
        var layout = MapAnnotationLayout()
        layout.begin()
        _ = layout.finish(viewport: viewport, chrome: chrome)
        let safe = layout.safeRect
        let safeW = Double(max(0, safe.maxX - safe.minX))
        let safeH = Double(max(0, safe.maxY - safe.minY))

        let rawBands = SIMD4<Float>(18, Float(max(0, Double(viewport.height) - Double(mapHeight * scale)) * 0.5), 14, 1)
        let framing = MapAnnotationLayout.portraitFraming(
            rawBands: rawBands,
            mapWidth: mapWidth,
            mapHeight: mapHeight,
            scale: scale,
            viewport: viewport,
            chrome: chrome
        )
        let titleSpan = Double(framing.titleSafeBottom - framing.titleSafeTop)
        let paperCapOK: Bool = {
            guard viewport.height > viewport.width else { return true }
            let chartH = mapHeight * scale
            let maxAllowed = max(18 * rawBands.w, min(max(rawBands.x * 2.4, 34 * rawBands.w), max(28, chartH * 0.28))) + 0.5
            return framing.bands.y <= maxAllowed
        }()
        let cleanReleaseOK = !cleanMap || (safe.minY == 0 && safe.maxY == Float(viewport.height))
        let valid = safeW >= 180 && safeH >= 160 && titleSpan >= 120 && paperCapOK && cleanReleaseOK

        return AspectAudit(
            mode: mode,
            viewportWidth: Double(viewport.width),
            viewportHeight: Double(viewport.height),
            safeWidth: safeW,
            safeHeight: safeH,
            titleSafeSpan: titleSpan,
            paperTopBottom: framing.bands.y,
            valid: valid
        )
    }

    /// Checks that a projected troop marker remains inside the viewport and is not eclipsed
    /// by a lifted battle crest at close zoom (leaving a clear tappable target around the army).
    static func verifyTroopHit(
        projectedCenter: CGPoint,
        markerSize: CGFloat,
        battleCrestCenter: CGPoint?,
        viewport: CGSize
    ) -> Bool {
        guard projectedCenter.x.isFinite, projectedCenter.y.isFinite,
              markerSize.isFinite, markerSize > 0,
              viewport.width > 0, viewport.height > 0 else { return false }
        let radius = max(11, markerSize * 0.5)
        guard projectedCenter.x >= -radius, projectedCenter.x <= viewport.width + radius,
              projectedCenter.y >= -radius, projectedCenter.y <= viewport.height + radius else {
            return false
        }
        if let crest = battleCrestCenter, crest.x.isFinite, crest.y.isFinite {
            let dist = hypot(Double(crest.x - projectedCenter.x), Double(crest.y - projectedCenter.y))
            return dist >= 16.0
        }
        return true
    }
}
