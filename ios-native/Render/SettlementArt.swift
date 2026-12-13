import Foundation

/// One lookup for both levels of detail. Only the wings, never an entire copy
/// of the town centre, are added for a medium settlement.
enum SettlementArt {
    static let river = 16, coast = 17
    static let wards = coast + 1, wardCount = 15
    static let modern = wards + 2 * wardCount
    static let historic = modern + 4
    static let centres = historic + 4 * 2
    static let count = centres + 3

    /// PalacePlacement.offset.w is 0 for waterfronts and 1 for a regular
    /// hillside placement. For the original Chinese town, bits 0 and 1 of
    /// (w - 1) quarter-turn the west courtyard and east workshops separately.
    /// Mix distant bits of the permanent city seed, avoiding its low bits
    /// already used for orientation. No mesh, archive key or save ID changes.
    static func townLayout(_ shape: Int, variation: UInt32) -> Float {
        guard shape == 0 else { return 1 }
        let lots = ((variation >> 9) ^ (variation >> 30)) & 3
        return Float(1 + lots)
    }

    static func centre(_ style: Int, alternate: Bool) -> Int {
        guard alternate else { return style }
        switch style {
        case 1: return centres
        case 2: return centres + 1
        case 14: return centres + 2
        default: return style
        }
    }

    static func ward(_ style: Int, alternate: Bool) -> Int {
        precondition((0..<16).contains(style) && style != 3)
        return wards + (style > 3 ? style - 1 : style) + (alternate ? wardCount : 0)
    }

    static func quay(_ style: Int, sea: Bool, lake: Bool, alternate: Bool) -> Int {
        if style == 2 {
            // An enclosed basin may have a local passenger pier, never a seaport crane.
            return modern + (sea ? 0 : 2) + (alternate || lake ? 1 : 0)
        }
        // Keep the open market and timber hoist in the mix for trading towns.
        if alternate && !lake && style != 3 { return sea ? coast : river }
        let family: Int
        switch style {
        case 0, 3, 4, 13, 15: family = 0 // covered landing
        case 1, 7, 14: family = 1       // gabled warehouses
        case 5, 8, 9: family = 2        // domed trading house
        default: family = 3             // stepped stone quay
        }
        return historic + family * 2 + (sea ? 1 : 0)
    }

    static func mesh(_ id: Int, detail: Bool) -> [PalaceMesh.Vertex] {
        switch id {
        case 0...2: return PalaceMesh.town(variant: id, detail: detail)
        case 3: return PalaceMesh.make(detail: detail)
        case 4...15: return PalaceMesh.culturalTown(variant: id, detail: detail)
        case river, coast: return PalaceMesh.waterfront(sea: id == coast, detail: detail)
        case wards..<modern:
            let index = (id - wards) % wardCount
            let style = index >= 3 ? index + 1 : index
            return id < wards + wardCount ? PalaceMesh.outerWard(variant: style, detail: detail)
                                          : PalaceMesh.alternateWard(variant: style, detail: detail)
        case modern..<historic: return PalaceMesh.modernQuay(kind: id - modern, detail: detail)
        case historic..<centres:
            let index = id - historic
            return PalaceMesh.historicalQuay(kind: index / 2, sea: index % 2 == 1, detail: detail)
        case centres..<count:
            return PalaceMesh.alternateCentre(variant: [1,2,14][id-centres], detail: detail)
        default: preconditionFailure("Invalid settlement mesh")
        }
    }
}
