import Foundation

@main enum EntityPanelIdentity704Probe {
    @MainActor static func main() {
        let ids = EntityPanelIdentity()
        precondition(ids.armyID == nil && ids.fleetID == nil)
        precondition(ids.setArmy("first") && ids.setFleet("flagship"))
        for _ in 0..<500 {
            precondition(!ids.setArmy("first") && !ids.setFleet("flagship"))
        }
        let stale = ids.armyID
        precondition(ids.setArmy("next") && ids.armyID != stale)
        precondition(ids.fleetID == "flagship" && ids.worldRevision == 0)
        precondition(ids.setFleet(nil) && ids.armyID == "next")
        let world = ids.worldRevision
        ids.changeWorld()
        precondition(ids.worldRevision != world)
        precondition(ids.setArmy(nil) && !ids.setArmy(nil))
        print("PASS independent selection, 500 duplicate assignments, replacement world and dismissal")
    }
}
