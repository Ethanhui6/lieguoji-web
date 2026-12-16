import Foundation

/// One instance per game view. Sliding pages can coexist, even for the same
/// country. Only the most recently presented page may change the live map.
@MainActor final class NationEntry {
    struct Identity: Equatable {
        let world: UUID
        let epoch: Int
        let nation: Int
        let nationID: String?
    }

    struct Camera: Equatable {
        let touch: Double
        let interacting: Bool
        let province: UUID?
        let nation: UUID?
        let point: UUID?
        let pan: UUID?
        let spotlight: UUID?
        let zoom: UUID?
        let orientation: UUID?
    }

    enum Arrival { case ignore, highlight, highlightAndCenter }

    private var page: UUID?
    private var identity: Identity?
    private var pending: Camera?

    func begin(page: UUID, identity: Identity, camera: Camera) {
        self.page = page
        self.identity = identity
        pending = camera
    }

    func settle(page: UUID, current: Identity, camera: Camera, overview: Bool) -> Arrival {
        guard self.page == page, identity == current, let initial = pending else { return .ignore }
        pending = nil
        return overview && !camera.interacting && initial == camera ? .highlightAndCenter : .highlight
    }

    func acceptsReading(page: UUID, current: Identity) -> Bool {
        self.page == page && identity == current && pending == nil
    }

    func leave(page: UUID) -> Identity? {
        guard self.page == page else { return nil }
        let departing = identity
        self.page = nil
        identity = nil
        pending = nil
        return departing
    }
}
