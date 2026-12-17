import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Pure, deterministic map text declutter & cartographic readability policy:
/// 1. Keeps troop & fleet map badges concise (clean numbers without single-char duty/supply prefix spam).
/// 2. Suppresses routine combat/supply text stickers & low-zoom floats so the map stays calm and readable.
/// 3. Ensures coastal/island/narrow nations retain visible nation names via graceful majority fallback.
enum MapClutterPolicy {
    /// Clean map badge text for an army: concise strength figure only (no "征/守/援/集/行/战/退" prefix clutter).
    /// Detailed duty and supply status remain visible in the selection micro-dock and military sheets.
    static func cleanTroopBadge(troops: Int, debugSuffix: String? = nil) -> String {
        let clamped = max(0, troops)
        let base = clamped >= 10_000
            ? String(format: "%.1f万", Double(clamped) / 10_000.0)
            : "\(clamped)"
        if let debugSuffix, !debugSuffix.isEmpty {
            return "\(base) \(debugSuffix)"
        }
        return base
    }

    /// Clean map badge text for a fleet: concise ship count only (no "补粮/夺港/巡航/海战" prefix clutter).
    static func cleanFleetBadge(ships: Int, debugSuffix: String? = nil) -> String {
        let clamped = max(0, ships)
        let base = "\(clamped)艘"
        if let debugSuffix, !debugSuffix.isEmpty {
            return "\(base) \(debugSuffix)"
        }
        return base
    }

    enum CalloutKind: Equatable, Sendable {
        case breakthrough
        case outcome
        case siege
        case retreat
        case contact
        case pressure
    }

    /// Suppresses routine "交锋 / 断粮 / 受围 / 退却 / 城防" text stickers at overview and mid zoom
    /// where GPU swords, siege fire, smoke, and encirclement rings already convey battlefield state cleanly.
    static func shouldShowCallout(kind: CalloutKind, scale: Double) -> Bool {
        guard scale.isFinite, scale > 0 else { return false }
        switch kind {
        case .breakthrough:
            return scale >= 2.2
        case .outcome:
            return scale >= 4.2
        case .siege:
            return scale >= 5.5
        case .pressure:
            return scale >= 8.5
        case .retreat:
            return scale >= 8.5
        case .contact:
            return scale >= 10.5
        }
    }

    /// Tight cap on simultaneous combat text stickers on the map (down from 14).
    static func maxCallouts(scale: Double, highLoad: Bool) -> Int {
        guard scale.isFinite, scale > 0 else { return 0 }
        if scale < 5.5 { return highLoad ? 1 : 2 }
        if scale < 10.0 { return highLoad ? 2 : 3 }
        return highLoad ? 2 : 4
    }

    /// Suppresses routine map floating captions ("断粮溃散", "重整", "整编遣散", etc.) at world overview scale.
    static func shouldShowBattleFloat(scale: Double, activeCount: Int, critical: Bool) -> Bool {
        guard scale.isFinite, scale > 0, activeCount >= 0 else { return false }
        let cap = critical ? 3 : 2
        guard activeCount < cap else { return false }
        return scale >= (critical ? 3.5 : 5.5)
    }

    /// Nation label territorial containment rule:
    /// - Strict pass requires every glyph inside the nation's owned land.
    /// - Relaxed pass accepts coastal/archipelago/narrow nations when at least 55% of glyph centers belong to the nation.
    static func nationTerritoryAccepts(insideCount: Int, totalCount: Int, relaxed: Bool) -> Bool {
        guard totalCount > 0, insideCount > 0, insideCount <= totalCount else { return false }
        if !relaxed { return insideCount == totalCount }
        return insideCount * 100 >= totalCount * 55
    }
}
