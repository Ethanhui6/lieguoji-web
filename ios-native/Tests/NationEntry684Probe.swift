import Foundation

@main enum NationEntry684Probe {
    @MainActor static func main() {
        let entry = NationEntry()
        let world = UUID(), first = UUID(), second = UUID()
        let a = NationEntry.Identity(world: world, epoch: 2, nation: 1, nationID: "a")
        let b = NationEntry.Identity(world: world, epoch: 2, nation: 2, nationID: "b")
        func camera(touch: Double = 1, moving: Bool = false, point: UUID? = nil, zoom: UUID? = nil) -> NationEntry.Camera {
            .init(touch: touch, interacting: moving, province: nil, nation: nil, point: point,
                  pan: nil, spotlight: nil, zoom: zoom, orientation: nil)
        }

        entry.begin(page: first, identity: a, camera: camera())
        precondition(!entry.acceptsReading(page: first, current: a))
        precondition(entry.settle(page: first, current: a, camera: camera(), overview: true) == .highlightAndCenter)
        precondition(entry.settle(page: first, current: a, camera: camera(), overview: true) == .ignore)
        precondition(entry.acceptsReading(page: first, current: a))
        entry.begin(page: second, identity: b, camera: camera())
        precondition(entry.leave(page: first) == nil)
        precondition(!entry.acceptsReading(page: first, current: a))
        precondition(entry.leave(page: second) == b)
        precondition(entry.settle(page: second, current: b, camera: camera(), overview: true) == .ignore)

        entry.begin(page: first, identity: a, camera: camera())
        entry.begin(page: second, identity: a, camera: camera())
        precondition(entry.settle(page: first, current: a, camera: camera(), overview: true) == .ignore)
        precondition(entry.settle(page: second, current: a, camera: camera(), overview: false) == .highlight)
        precondition(entry.leave(page: first) == nil && !entry.acceptsReading(page: first, current: a))
        precondition(entry.acceptsReading(page: second, current: a))

        for changed in [b, .init(world: UUID(), epoch: 2, nation: 1, nationID: "a"),
                        .init(world: world, epoch: 3, nation: 1, nationID: "a"),
                        .init(world: world, epoch: 2, nation: 1, nationID: "new")] {
            entry.begin(page: first, identity: a, camera: camera())
            precondition(entry.settle(page: first, current: changed, camera: camera(), overview: true) == .ignore)
            precondition(!entry.acceptsReading(page: first, current: changed))
        }
        for next in [camera(touch: 2), camera(moving: true), camera(point: UUID()), camera(zoom: UUID())] {
            entry.begin(page: first, identity: a, camera: camera())
            precondition(entry.settle(page: first, current: a, camera: next, overview: true) == .highlight)
            precondition(entry.acceptsReading(page: first, current: a))
        }
        print("PASS nation entry, cancellation, handoff, same country, world, identity, gestures and explicit camera")
    }
}
