import Foundation
#if canImport(SwiftUI)
import Observation
#endif

// 43.0.5 实体面板细粒度观测标识：由各自宿主独立持有，仅在对应标识实际变更时触发观测。
#if canImport(SwiftUI)
@Observable
@MainActor
final class EntityPanelIdentity {
    private(set) var armyID: String? = nil
    private(set) var fleetID: String? = nil
    private(set) var worldRevision: UInt64 = 0

    init() {}
}
#else
@MainActor
final class EntityPanelIdentity {
    private(set) var armyID: String? = nil
    private(set) var fleetID: String? = nil
    private(set) var worldRevision: UInt64 = 0

    init() {}
}
#endif

extension EntityPanelIdentity {
    @discardableResult
    func setArmy(_ id: String?) -> Bool {
        guard armyID != id else { return false }
        armyID = id
        return true
    }

    @discardableResult
    func setFleet(_ id: String?) -> Bool {
        guard fleetID != id else { return false }
        fleetID = id
        return true
    }

    func changeWorld() {
        worldRevision &+= 1
    }
}
