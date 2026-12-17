import Foundation

/// Dense mountain cluster radius & multi-nation pinch stability policy (v43.6.0 / Build 759).
/// - Dynamically widens same-faction troop grouping radius in dense mountain theaters so
///   adjacent mountain brigades merge cleanly instead of forming an unreadable picket fence.
/// - Stabilizes multi-nation title visibility & anchor jitter across continuous pinch gestures
///   using dual-threshold hysteresis and per-nation sticky visibility windows.
enum MountainClusterPolicy {
    struct ClusterConfig: Equatable, Sendable {
        let radius: Float
        let denseMountain: Bool
        let mergeActive: Bool
    }

    /// Computes dynamic troop badge clustering radius & hysteresis state.
    /// - `scale`: current camera scale.
    /// - `wasMerging`: previous frame's merge state (hysteresis prevents thrashing on pinch boundary).
    /// - `visibleUnits`: count of visible units in the current viewport.
    /// - `mountainShare`: fraction [0, 1] of visible units standing on mountain/highland terrain (or rough density ratio).
    /// - `militaryView`: whether the player enabled military overlay (slightly tighter radius to preserve tactical detail).
    static func clusterConfig(
        scale: Double,
        wasMerging: Bool,
        visibleUnits: Int,
        mountainShare: Float,
        militaryView: Bool
    ) -> ClusterConfig {
        guard scale.isFinite, scale > 0 else {
            return ClusterConfig(radius: 24, denseMountain: false, mergeActive: false)
        }
        let clampedMountain = max(0, min(1, mountainShare.isFinite ? mountainShare : 0))
        let denseMountain = clampedMountain >= 0.35 && visibleUnits >= 8
        // Extend merge ceiling slightly in dense mountain fronts so 2.0x–3.2x highland battles stay tidy,
        // with clean hysteresis (enter vs exit) so pinch gestures never flicker.
        let baseExit: Double = denseMountain ? 3.25 : 2.12
        let baseEnter: Double = denseMountain ? 2.85 : 1.85
        let threshold = wasMerging ? baseExit : baseEnter
        let active = scale < threshold
        guard active else {
            return ClusterConfig(radius: 24, denseMountain: denseMountain, mergeActive: false)
        }
        // Base radius 24pt; expand up to 38pt in dense mountain pockets and zoom-outs, tightened slightly in military view.
        let zoomBoost: Float = scale < 1.2 ? 6.0 : (scale < 2.0 ? 3.0 : 0.0)
        let mountainBoost: Float = denseMountain ? (6.0 + clampedMountain * 8.0) : 0.0
        let densityBoost: Float = visibleUnits >= 24 ? 4.0 : (visibleUnits >= 14 ? 2.0 : 0.0)
        let rawRadius = 24.0 + zoomBoost + mountainBoost + densityBoost
        let adjusted = militaryView ? rawRadius * 0.82 : rawRadius
        return ClusterConfig(
            radius: max(20, min(42, adjusted)),
            denseMountain: denseMountain,
            mergeActive: true
        )
    }

    struct NationSample: Equatable, Sendable {
        let name: String
        let centerX: Float
        let centerY: Float
        let fontSize: Float
    }

    struct MultiNationStabilityReport: Equatable, Sendable {
        let trackedNations: Int
        let totalBlinks: Int
        let maxJumpPt: Float
        let maxSingleNationBlinks: Int
        var isStable: Bool { totalBlinks <= 4 && maxSingleNationBlinks <= 2 && maxJumpPt <= 48 }
    }

    /// Evaluates multi-nation title continuity across a sequence of continuous pinch/pan frames.
    /// Counts disappearance-reappearance blinks and single-frame center jumps for every tracked nation.
    static func evaluateMultiNationStability(
        frames: [[NationSample]],
        trackedNames: [String]
    ) -> MultiNationStabilityReport {
        guard !frames.isEmpty, !trackedNames.isEmpty else {
            return MultiNationStabilityReport(trackedNations: 0, totalBlinks: 0, maxJumpPt: 0, maxSingleNationBlinks: 0)
        }
        var totalBlinks = 0
        var maxSingleBlinks = 0
        var maxJump: Float = 0

        for target in trackedNames {
            var seenOnce = false
            var wasVisible = false
            var lastPos: SIMD2<Float>?
            var blinks = 0
            for frame in frames {
                if let sample = frame.first(where: { $0.name == target }) {
                    let pos = SIMD2(sample.centerX, sample.centerY)
                    if seenOnce && !wasVisible {
                        blinks += 1
                    }
                    if wasVisible, let prev = lastPos {
                        let dist = hypot(pos.x - prev.x, pos.y - prev.y)
                        if dist.isFinite && dist > maxJump { maxJump = dist }
                    }
                    seenOnce = true
                    wasVisible = true
                    lastPos = pos
                } else {
                    wasVisible = false
                }
            }
            totalBlinks += blinks
            if blinks > maxSingleBlinks { maxSingleBlinks = blinks }
        }
        return MultiNationStabilityReport(
            trackedNations: trackedNames.count,
            totalBlinks: totalBlinks,
            maxJumpPt: maxJump,
            maxSingleNationBlinks: maxSingleBlinks
        )
    }

    /// Per-nation sticky priority boost during active pinch/zoom so already-visible major
    /// nation titles retain their slot against transient marginal competitors.
    static func pinchMinPixelThreshold(baseMinPx: Float, wasVisible: Bool, interacting: Bool) -> Float {
        guard baseMinPx.isFinite, baseMinPx > 0 else { return 0 }
        if !wasVisible { return baseMinPx }
        return baseMinPx * (interacting ? 0.82 : 0.86)
    }
}
