/// Fixed-size cache for formatted troop counts. Repeated labels stay hot while
/// changing troop counts replace individual old entries, never the entire atlas.
struct TroopGlyphCache<Value> {
    private struct Slot {
        let key: String
        var value: Value
        var used: Bool
    }

    private let capacity: Int
    private var indices: [String: Int] = [:]
    private var slots: [Slot] = []
    private var hand = 0
    private(set) var generation: UInt64 = 0

    init(capacity: Int = 512) {
        precondition(capacity > 0)
        self.capacity = capacity
        indices.reserveCapacity(capacity)
        slots.reserveCapacity(capacity)
    }

    var count: Int { slots.count }

    mutating func removeAll(keepingCapacity: Bool) {
        indices.removeAll(keepingCapacity: keepingCapacity)
        slots.removeAll(keepingCapacity: keepingCapacity)
        hand = 0
        generation &+= 1
    }

    mutating func lookup(_ key: String) -> Value? {
        guard let i = indices[key] else { return nil }
        slots[i].used = true
        return slots[i].value
    }

    mutating func store(_ key: String, _ value: Value) {
        if let i = indices[key] {
            slots[i].value = value
            slots[i].used = true
            return
        }
        let slot = Slot(key: key, value: value, used: false)
        if slots.count < capacity {
            indices[key] = slots.count
            slots.append(slot)
            return
        }
        // Second chance, bounded to avoid scanning the entire cache even on
        // the first miss after a long battle at constant troop strength.
        for _ in 0..<min(capacity, 8) {
            if !slots[hand].used { break }
            slots[hand].used = false
            hand = (hand + 1) % capacity
        }
        indices.removeValue(forKey: slots[hand].key)
        slots[hand] = slot
        indices[key] = hand
        hand = (hand + 1) % capacity
    }
}
