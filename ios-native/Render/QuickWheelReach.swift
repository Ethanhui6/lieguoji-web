import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

public enum QuickWheelReach {
    private static let wheelCount = 6
    private static let wheelRadius = 84.0
    private static let minSwipeDistance = 30.0
    private static let nearCenterThreshold = 12.0
    private static let boundaryEpsilon = 1e-9
    private static let tieEpsilon = 1e-6

    // Screen-space unit vectors clockwise from 12 o'clock (+x right, +y down).
    private static let halfSqrt3 = 3.0.squareRoot() * 0.5
    private static let slotUnitVectors: [(x: Double, y: Double)] = [
        (0.0, -1.0),
        (halfSqrt3, -0.5),
        (halfSqrt3, 0.5),
        (0.0, 1.0),
        (-halfSqrt3, 0.5),
        (-halfSqrt3, -0.5)
    ]

    // Deterministic tie-break: higher on screen first, then clockwise from top.
    private static let tieBreakOrder = [0, 1, 5, 2, 4, 3]

    public static func indices(
        count: Int,
        anchor: CGPoint,
        center: CGPoint,
        favorite: Int?
    ) -> [Int] {
        guard count > 0 else { return [] }
        var order = Array(0..<count)
        guard count == wheelCount,
              let favorite,
              (0..<wheelCount).contains(favorite) else {
            return order
        }

        let anchorX = Double(anchor.x)
        let anchorY = Double(anchor.y)
        let centerX = Double(center.x)
        let centerY = Double(center.y)
        guard anchorX.isFinite, anchorY.isFinite, centerX.isFinite, centerY.isFinite else {
            return order
        }

        let deltaX = centerX - anchorX
        let deltaY = centerY - anchorY
        let shift = hypot(deltaX, deltaY)
        guard deltaX.isFinite, deltaY.isFinite, shift.isFinite else {
            return order
        }

        let targetSlot = shift <= nearCenterThreshold
            ? 0
            : bestReachableSlot(deltaX: deltaX, deltaY: deltaY)

        if targetSlot != favorite {
            order.swapAt(targetSlot, favorite)
        }
        return order
    }

    private static func bestReachableSlot(deltaX: Double, deltaY: Double) -> Int {
        var distances = [Double](repeating: .infinity, count: wheelCount)
        var minDistance = Double.infinity

        for slot in 0..<wheelCount {
            let unit = slotUnitVectors[slot]
            let distance = hypot(deltaX + wheelRadius * unit.x, deltaY + wheelRadius * unit.y)
            if distance.isFinite, distance + boundaryEpsilon >= minSwipeDistance {
                distances[slot] = distance
                if distance < minDistance {
                    minDistance = distance
                }
            }
        }

        guard minDistance.isFinite else { return 0 }
        return tieBreakOrder.first { distances[$0] <= minDistance + tieEpsilon } ?? 0
    }

    // MARK: - Save-scoped quick bookmarks (43.5.0 / Build 749)

    public enum BookmarkKind: String, Codable, Equatable, Sendable {
        case landPlace
        case waterPlace
        case army
        case fleet
    }

    public struct SavedBookmark: Codable, Equatable, Sendable, Identifiable {
        public let slot: Int
        public let kind: BookmarkKind
        public var label: String
        public var x: Double
        public var y: Double
        public var scale: Double
        public var unitID: String?
        public var province: Int?

        public var id: Int { slot }

        public init(
            slot: Int,
            kind: BookmarkKind = .landPlace,
            label: String,
            x: Double,
            y: Double,
            scale: Double,
            unitID: String? = nil,
            province: Int? = nil
        ) {
            self.slot = slot
            self.kind = kind
            self.label = label
            self.x = x
            self.y = y
            self.scale = scale
            self.unitID = unitID
            self.province = province
        }

        private enum CodingKeys: String, CodingKey {
            case slot, index, kind, label, x, y, scale, unitID, province
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            if let s = try c.decodeIfPresent(Int.self, forKey: .slot) {
                slot = s
            } else {
                slot = try c.decode(Int.self, forKey: .index)
            }
            kind = try c.decodeIfPresent(BookmarkKind.self, forKey: .kind) ?? .landPlace
            label = try c.decodeIfPresent(String.self, forKey: .label) ?? ""
            x = try c.decode(Double.self, forKey: .x)
            y = try c.decode(Double.self, forKey: .y)
            scale = try c.decode(Double.self, forKey: .scale)
            unitID = try c.decodeIfPresent(String.self, forKey: .unitID)
            province = try c.decodeIfPresent(Int.self, forKey: .province)
        }

        public func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(slot, forKey: .slot)
            try c.encode(kind, forKey: .kind)
            try c.encode(label, forKey: .label)
            try c.encode(x, forKey: .x)
            try c.encode(y, forKey: .y)
            try c.encode(scale, forKey: .scale)
            try c.encodeIfPresent(unitID, forKey: .unitID)
            try c.encodeIfPresent(province, forKey: .province)
        }
    }

    public enum BookmarkResolution: Equatable, Sendable {
        case place(x: Double, y: Double, scale: Double)
        case army(unitID: String)
        case fleet(unitID: String)
        case unavailable(reason: String)
    }

    public static let maxBookmarkSlots = 4

    /// Deterministic archive identifier for isolating bookmarks per saved world.
    public static func bookmarkArchiveKey(archiveID: String?, branchID: UUID?) -> String? {
        if let archiveID {
            let trimmed = archiveID.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return "archive:" + trimmed }
        }
        if let branchID {
            return "branch:" + branchID.uuidString
        }
        return nil
    }

    /// Filter out malformed, out-of-range, non-finite or duplicate bookmark slots
    /// when loading from a current or legacy save card.
    public static func sanitizeBookmarks(_ records: [SavedBookmark]) -> [SavedBookmark] {
        var seen = Set<Int>()
        var out = [SavedBookmark]()
        out.reserveCapacity(min(records.count, maxBookmarkSlots))
        for raw in records {
            guard (0..<maxBookmarkSlots).contains(raw.slot),
                  seen.insert(raw.slot).inserted,
                  raw.x.isFinite, raw.y.isFinite,
                  raw.scale.isFinite, raw.scale > 0 else { continue }
            let cleanLabel = String(raw.label.trimmingCharacters(in: .whitespacesAndNewlines).prefix(24))
            let fallbackLabel: String
            switch raw.kind {
            case .landPlace: fallbackLabel = "收藏地点"
            case .waterPlace: fallbackLabel = "收藏水域"
            case .army: fallbackLabel = "收藏军团"
            case .fleet: fallbackLabel = "收藏舰队"
            }
            var item = raw
            item.label = cleanLabel.isEmpty ? fallbackLabel : cleanLabel
            if let uid = raw.unitID?.trimmingCharacters(in: .whitespacesAndNewlines), !uid.isEmpty {
                item.unitID = uid
            } else {
                item.unitID = nil
            }
            out.append(item)
        }
        return out.sorted { $0.slot < $1.slot }
    }

    /// Decode either current `SavedBookmark` arrays or legacy `TheaterBookmarkStore.Slot`
    /// arrays (`index` key without `kind`). Nil/corrupt data degrades safely to empty.
    public static func decodeBookmarks(from data: Data?) -> [SavedBookmark] {
        guard let data, !data.isEmpty,
              let raw = try? JSONDecoder().decode([SavedBookmark].self, from: data) else {
            return []
        }
        return sanitizeBookmarks(raw)
    }

    /// Validate a saved bookmark against the live world before jumping or selecting.
    /// Disbanded units, sunk fleets, and out-of-bounds coordinates always return a
    /// clear player-facing Chinese reason rather than silently failing or mis-jumping.
    public static func resolveBookmark(
        _ record: SavedBookmark,
        mapWidth: Double,
        mapHeight: Double,
        provinceCount: Int,
        liveArmyIDs: Set<String>,
        liveFleetIDs: Set<String>
    ) -> BookmarkResolution {
        switch record.kind {
        case .army:
            guard let id = record.unitID, !id.isEmpty else {
                return .unavailable(reason: "该收藏军团缺少有效编号，已失效")
            }
            guard liveArmyIDs.contains(id) else {
                return .unavailable(reason: "该军团已解散或覆灭，无法再定位")
            }
            return .army(unitID: id)
        case .fleet:
            guard let id = record.unitID, !id.isEmpty else {
                return .unavailable(reason: "该收藏舰队缺少有效编号，已失效")
            }
            guard liveFleetIDs.contains(id) else {
                return .unavailable(reason: "该舰队已沉没或撤编，无法再定位")
            }
            return .fleet(unitID: id)
        case .landPlace:
            guard mapWidth.isFinite, mapHeight.isFinite, mapWidth > 0, mapHeight > 0,
                  record.x.isFinite, record.y.isFinite, record.scale.isFinite, record.scale > 0,
                  record.x >= 0, record.x <= mapWidth, record.y >= 0, record.y <= mapHeight else {
                return .unavailable(reason: "该地点超出当前地图范围，已失效")
            }
            if let p = record.province, (p < 0 || p >= provinceCount) {
                return .unavailable(reason: "该州郡已不存在于当前地图，已失效")
            }
            return .place(x: record.x, y: record.y, scale: record.scale)
        case .waterPlace:
            guard mapWidth.isFinite, mapHeight.isFinite, mapWidth > 0, mapHeight > 0,
                  record.x.isFinite, record.y.isFinite, record.scale.isFinite, record.scale > 0,
                  record.x >= 0, record.x <= mapWidth, record.y >= 0, record.y <= mapHeight else {
                return .unavailable(reason: "该水域超出当前地图范围，已失效")
            }
            return .place(x: record.x, y: record.y, scale: record.scale)
        }
    }
}
