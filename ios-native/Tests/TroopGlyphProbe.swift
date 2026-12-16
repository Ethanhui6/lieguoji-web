#if TROOP_GLYPH_PROBE
import Foundation

@main
enum TroopGlyphProbe {
    static func main() {
        var cache = TroopGlyphCache<Int>()
        var original = [String: Int]()
        var oldMisses = 0, newMisses = 0, oldWorst = 0, newWorst = 0
        // Same input in both runs. Sixteen out of 240 visible armies get
        // new counts each day. The rest retain their displayed strength.
        for frame in 0..<360 {
            var before = 0, after = 0
            for unit in 0..<240 {
                let value = unit < 224 ? 10000 + unit : 11000 + unit + frame * 16
                let text = String(value)
                if original[text] == nil {
                    before += 1
                    if original.count > 512 { original.removeAll(keepingCapacity: true) }
                    original[text] = value
                }
                if let old = cache.lookup(text) {
                    precondition(old == value)
                } else {
                    after += 1
                    cache.store(text, value)
                }
                precondition(cache.count <= 512)
            }
            if frame > 0 {
                oldWorst = max(oldWorst, before)
                newWorst = max(newWorst, after)
                oldMisses += before
                newMisses += after
            }
        }
        precondition(newMisses < oldMisses && newWorst < oldWorst)
        let generation = cache.generation
        cache.removeAll(keepingCapacity: true)
        precondition(generation != cache.generation)
        precondition(cache.lookup("10000") == nil && cache.count == 0)
        var tiny = TroopGlyphCache<Int>(capacity: 1)
        tiny.store("甲", 1)
        tiny.store("甲", 2)
        precondition(tiny.lookup("甲") == 2)
        tiny.store("乙", 3)
        precondition(tiny.lookup("甲") == nil && tiny.lookup("乙") == 3)
        print("240 × 359, misses \(oldMisses) -> \(newMisses), peak \(oldWorst) -> \(newWorst)")
    }
}
#endif
