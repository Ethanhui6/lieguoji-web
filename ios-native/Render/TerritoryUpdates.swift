/// Hidden maps can accumulate thousands of changes to the same few provinces.
/// Keep first-seen order for the renderer and only the final owner of each.
struct TerritoryUpdates {
    typealias Change = (province: Int, owner: Int)
    private var index = [Int: Int]()
    private var changes = [Change]()

    var isEmpty: Bool { changes.isEmpty }

    mutating func append(_ updates: [Change]) {
        for update in updates {
            if let slot = index[update.province] {
                changes[slot].owner = update.owner
            } else {
                index[update.province] = changes.count
                changes.append(update)
            }
        }
    }

    mutating func take() -> [Change] {
        let result = changes
        changes = []
        index.removeAll(keepingCapacity: true)
        return result
    }
}
