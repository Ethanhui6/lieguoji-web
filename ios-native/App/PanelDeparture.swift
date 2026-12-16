import Foundation

/// The outgoing native sheet remains visible until UIKit calls onDismiss.
/// Only the selection it left with may be retired at that point.
struct PanelDeparture {
    struct Unit {
        let index: Int?
        let id: String?

        func owns(_ current: Unit) -> Bool {
            guard current.index != nil || current.id != nil else { return false }
            if let id, !id.isEmpty { return current.id == id }
            return current.id == id && current.index == index
        }
    }

    let world: UUID
    let epoch: Int
    let province: Int?
    let army: Unit
    let fleet: Unit

    func cleanup(current: PanelDeparture, marching: Bool, sailing: Bool)
        -> (province: Bool, army: Bool, fleet: Bool) {
        guard world == current.world, epoch == current.epoch else { return (false, false, false) }
        return (province != nil && province == current.province,
                !marching && army.owns(current.army), !sailing && fleet.owns(current.fleet))
    }
}
