import Foundation

struct DrawerResumePolicy: Equatable {
    private struct Intent: Equatable {
        let world: UUID
        let epoch: Int
    }

    private var intent: Intent?

    init() {}

    mutating func hold(world: UUID, epoch: Int) {
        intent = Intent(world: world, epoch: epoch)
    }

    mutating func clear() {
        intent = nil
    }

    func owns(world: UUID, epoch: Int) -> Bool {
        intent == Intent(world: world, epoch: epoch)
    }

    mutating func consume(
        world: UUID,
        epoch: Int,
        pauseOnSheet: Bool,
        replaying: Bool,
        playing: Bool
    ) -> Bool {
        defer { intent = nil }
        return owns(world: world, epoch: epoch)
            && pauseOnSheet
            && !replaying
            && !playing
    }
}
