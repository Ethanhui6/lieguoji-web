/// The roster can refer to a gate outside the current viewport. A departing
/// column can still occupy its old town after the order has lost that gate.
/// Keep both sets so panning and scaling unrelated towns do not rebuild troops.
struct SettlementArmyDependencies {
    typealias Point = SIMD2<Float>

    private var gates = Set<Int>()
    private var projected = Set<Int>()
    private(set) var usesApproach = false
    // A port without a shift must also be tracked. Adding its first shift
    // changes the miniature even if the army list has stayed the same.
    private var ports: [Point: Point?] = [:]

    var hasGates: Bool { !gates.isEmpty }

    mutating func beginRoster() {
        gates.removeAll(keepingCapacity: true)
    }

    mutating func bindGate(in province: Int) {
        gates.insert(province)
    }

    mutating func beginArmyFrame() {
        projected.removeAll(keepingCapacity: true)
        usesApproach = false
        ports.removeAll(keepingCapacity: true)
    }

    mutating func recordMarch(in province: Int, followsApproach: Bool) {
        projected.insert(province)
        usesApproach = usesApproach || followsApproach
    }

    mutating func recordPort(_ port: Point, offset: Point?) {
        ports.updateValue(offset, forKey: port)
    }

    func portsChanged(to offsets: [Point: Point]) -> Bool {
        for (port, previous) in ports where previous != offsets[port] { return true }
        return false
    }

    func sitesChanged<Site: Equatable>(from old: [Int: Site], to new: [Int: Site]) -> Bool {
        guard !gates.isEmpty || !projected.isEmpty else { return false }
        // Visit only the two visible lists (at most 64 towns each), even
        // when a large world has many more assigned destinations.
        for (province, site) in new where gates.contains(province) || projected.contains(province) {
            if old[province] != site { return true }
        }
        for province in old.keys where new[province] == nil {
            if gates.contains(province) || projected.contains(province) { return true }
        }
        return false
    }
}
