import Foundation

@main enum PanelDeparture694Probe {
    static func main() {
        let world = UUID()
        func page(_ world: UUID, epoch: Int = 1, province: Int? = 12,
                  army: Int? = 0, id: String? = "first", fleet: String? = "blue") -> PanelDeparture {
            .init(world: world, epoch: epoch, province: province,
                  army: .init(index: army, id: id), fleet: .init(index: 2, id: fleet))
        }
        let departure = page(world)
        func clear(_ now: PanelDeparture, _ march: Bool = false, _ sail: Bool = false) -> (Bool, Bool, Bool) {
            departure.cleanup(current: now, marching: march, sailing: sail)
        }
        precondition(clear(page(world)) == (true, true, true))
        precondition(clear(page(world, army: 9)) == (true, true, true))
        precondition(clear(page(world, army: 0, id: "second")) == (true, false, true))
        precondition(clear(page(world, province: 9, fleet: "gold")) == (false, true, false))
        precondition(clear(page(world), true, true) == (true, false, false))
        precondition(clear(page(world, epoch: 2)) == (false, false, false))
        precondition(clear(page(UUID())) == (false, false, false))
        precondition(clear(page(world, province: nil, army: nil, id: nil)) == (false, false, true))
        let oldSave = page(world, id: nil)
        precondition(!oldSave.cleanup(current: page(world, army: 2, id: nil),
                                     marching: false, sailing: false).army)
        print("PASS dismissal, new selection, reordered units, march, sailing, old saves and world change")
    }
}
