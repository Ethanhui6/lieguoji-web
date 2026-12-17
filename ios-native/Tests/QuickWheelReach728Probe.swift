import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

@main
enum QuickWheelReach728Probe {
    private struct Scenario {
        let name: String
        let anchor: CGPoint
        let center: CGPoint
        let expectedSlot: Int
    }

    static func main() {
        var checks = 0

        func expect(_ condition: Bool, _ message: String) {
            guard condition else {
                print("FAIL: \(message)")
                exit(1)
            }
            checks += 1
        }

        func verifySwap(
            _ result: [Int],
            expectedSlot: Int,
            favorite: Int,
            context: String
        ) {
            expect(result.count == 6, "\(context): count != 6")
            expect(Set(result) == Set(0..<6), "\(context): not a permutation of 0..<6")
            expect(result[expectedSlot] == favorite, "\(context): slot \(expectedSlot) expected \(favorite), got \(result[expectedSlot])")
            expect(result[favorite] == expectedSlot, "\(context): slot \(favorite) expected \(expectedSlot), got \(result[favorite])")
            let changed = (0..<6).filter { result[$0] != $0 }
            if expectedSlot == favorite {
                expect(changed.isEmpty, "\(context): expected no swap, changed \(changed)")
            } else {
                expect(
                    changed.count == 2 && Set(changed) == Set([expectedSlot, favorite]),
                    "\(context): expected swap of [\(expectedSlot), \(favorite)], changed \(changed)"
                )
            }
        }

        let identity = [0, 1, 2, 3, 4, 5]

        // 1. Unmoved & near-anchor -> slot 0 (top)
        let unmovedScenarios = [
            Scenario(name: "unmoved-exact", anchor: CGPoint(x: 200, y: 400), center: CGPoint(x: 200, y: 400), expectedSlot: 0),
            Scenario(name: "near-anchor", anchor: CGPoint(x: 200, y: 400), center: CGPoint(x: 204, y: 394), expectedSlot: 0)
        ]

        // 2. Four corners (corner reach & <30pt under-finger skip)
        let cornerScenarios = [
            Scenario(name: "top-left", anchor: CGPoint(x: 24, y: 70), center: CGPoint(x: 120, y: 170), expectedSlot: 5),
            Scenario(name: "top-left-skip-5", anchor: CGPoint(x: 60, y: 110), center: CGPoint(x: 120, y: 170), expectedSlot: 0),
            Scenario(name: "top-right", anchor: CGPoint(x: 366, y: 70), center: CGPoint(x: 270, y: 170), expectedSlot: 1),
            Scenario(name: "top-right-skip-1", anchor: CGPoint(x: 330, y: 110), center: CGPoint(x: 270, y: 170), expectedSlot: 0),
            Scenario(name: "bottom-right", anchor: CGPoint(x: 366, y: 774), center: CGPoint(x: 270, y: 674), expectedSlot: 2),
            Scenario(name: "bottom-right-skip-2", anchor: CGPoint(x: 330, y: 734), center: CGPoint(x: 270, y: 674), expectedSlot: 3),
            Scenario(name: "bottom-left", anchor: CGPoint(x: 24, y: 774), center: CGPoint(x: 120, y: 674), expectedSlot: 4),
            Scenario(name: "bottom-left-skip-4", anchor: CGPoint(x: 60, y: 734), center: CGPoint(x: 120, y: 674), expectedSlot: 3)
        ]

        // 3. Safe areas (exact 30pt boundary, <30pt skip, deterministic tie-breaks)
        let safeAreaScenarios = [
            Scenario(name: "safe-top-exact-30pt", anchor: CGPoint(x: 200, y: 60), center: CGPoint(x: 200, y: 114), expectedSlot: 0),
            Scenario(name: "safe-top-skip-0-tie", anchor: CGPoint(x: 200, y: 60), center: CGPoint(x: 200, y: 115), expectedSlot: 1),
            Scenario(name: "safe-top-deep", anchor: CGPoint(x: 200, y: 40), center: CGPoint(x: 200, y: 160), expectedSlot: 0),
            Scenario(name: "safe-bottom-mild", anchor: CGPoint(x: 200, y: 740), center: CGPoint(x: 200, y: 700), expectedSlot: 3),
            Scenario(name: "safe-bottom-skip-3-tie", anchor: CGPoint(x: 200, y: 790), center: CGPoint(x: 200, y: 700), expectedSlot: 2),
            Scenario(name: "safe-left-tie", anchor: CGPoint(x: 20, y: 400), center: CGPoint(x: 110, y: 400), expectedSlot: 5),
            Scenario(name: "safe-right-tie", anchor: CGPoint(x: 370, y: 400), center: CGPoint(x: 280, y: 400), expectedSlot: 1)
        ]

        let allScenarios = unmovedScenarios + cornerScenarios + safeAreaScenarios

        // 4. All scenarios x nil favorite + all 6 favorites + repeatability
        for scenario in allScenarios {
            let noFav = QuickWheelReach.indices(
                count: 6,
                anchor: scenario.anchor,
                center: scenario.center,
                favorite: nil
            )
            expect(noFav == identity, "\(scenario.name): nil favorite changed order \(noFav)")

            var placedFavorites = Set<Int>()
            for favorite in 0..<6 {
                let first = QuickWheelReach.indices(
                    count: 6,
                    anchor: scenario.anchor,
                    center: scenario.center,
                    favorite: favorite
                )
                let second = QuickWheelReach.indices(
                    count: 6,
                    anchor: scenario.anchor,
                    center: scenario.center,
                    favorite: favorite
                )
                expect(first == second, "\(scenario.name)/fav=\(favorite): non-deterministic")
                verifySwap(first, expectedSlot: scenario.expectedSlot, favorite: favorite, context: "\(scenario.name)/fav=\(favorite)")
                placedFavorites.insert(first[scenario.expectedSlot])
            }
            expect(placedFavorites == Set(0..<6), "\(scenario.name): favorites did not cover 0..<6")
        }

        // 5. Full 6-slot x 6-favorite matrix
        let sixSlotScenarios = [
            Scenario(name: "slot-0", anchor: CGPoint(x: 200, y: 400), center: CGPoint(x: 200, y: 400), expectedSlot: 0),
            Scenario(name: "slot-1", anchor: CGPoint(x: 366, y: 70), center: CGPoint(x: 270, y: 170), expectedSlot: 1),
            Scenario(name: "slot-2", anchor: CGPoint(x: 366, y: 774), center: CGPoint(x: 270, y: 674), expectedSlot: 2),
            Scenario(name: "slot-3", anchor: CGPoint(x: 200, y: 740), center: CGPoint(x: 200, y: 700), expectedSlot: 3),
            Scenario(name: "slot-4", anchor: CGPoint(x: 24, y: 774), center: CGPoint(x: 120, y: 674), expectedSlot: 4),
            Scenario(name: "slot-5", anchor: CGPoint(x: 24, y: 70), center: CGPoint(x: 120, y: 170), expectedSlot: 5)
        ]
        for favorite in 0..<6 {
            var hitSlots = Set<Int>()
            for scenario in sixSlotScenarios {
                let order = QuickWheelReach.indices(
                    count: 6,
                    anchor: scenario.anchor,
                    center: scenario.center,
                    favorite: favorite
                )
                verifySwap(order, expectedSlot: scenario.expectedSlot, favorite: favorite, context: "matrix-\(scenario.name)/fav=\(favorite)")
                if let slot = order.firstIndex(of: favorite) {
                    hitSlots.insert(slot)
                }
            }
            expect(hitSlots == Set(0..<6), "matrix/fav=\(favorite): did not cover all 6 slots \(hitSlots)")
        }

        // 6. Screen-size independence (translation invariance)
        let baseAnchor = CGPoint(x: 24, y: 774)
        let baseCenter = CGPoint(x: 120, y: 674)
        let baseOrder = QuickWheelReach.indices(count: 6, anchor: baseAnchor, center: baseCenter, favorite: 2)
        for offset in [(0.0, 0.0), (-900.0, -1200.0), (2400.5, 1800.25)] {
            let shifted = QuickWheelReach.indices(
                count: 6,
                anchor: CGPoint(x: Double(baseAnchor.x) + offset.0, y: Double(baseAnchor.y) + offset.1),
                center: CGPoint(x: Double(baseCenter.x) + offset.0, y: Double(baseCenter.y) + offset.1),
                favorite: 2
            )
            expect(shifted == baseOrder, "translation invariance failed for offset \(offset)")
        }

        // 7. Invalid inputs (counts, out-of-range favorites, non-finite coordinates)
        for negCount in [-1, -6, -100] {
            let res = QuickWheelReach.indices(count: negCount, anchor: .zero, center: .zero, favorite: 0)
            expect(res.isEmpty, "negative count \(negCount) expected empty, got \(res)")
        }
        expect(
            QuickWheelReach.indices(count: 0, anchor: .zero, center: .zero, favorite: 0).isEmpty,
            "count 0 expected empty"
        )
        for otherCount in [1, 2, 5, 7, 10] {
            let res = QuickWheelReach.indices(
                count: otherCount,
                anchor: CGPoint(x: 24, y: 70),
                center: CGPoint(x: 120, y: 170),
                favorite: 0
            )
            expect(res == Array(0..<otherCount), "count \(otherCount) should remain unchanged, got \(res)")
        }
        for badFav in [Int.min, -1, 6, 99, Int.max] {
            let res = QuickWheelReach.indices(
                count: 6,
                anchor: CGPoint(x: 24, y: 70),
                center: CGPoint(x: 120, y: 170),
                favorite: badFav
            )
            expect(res == identity, "invalid favorite \(badFav) should keep identity, got \(res)")
        }
        let nonFiniteCases: [(CGPoint, CGPoint)] = [
            (CGPoint(x: CGFloat.nan, y: 100), CGPoint(x: 100, y: 100)),
            (CGPoint(x: 100, y: CGFloat.infinity), CGPoint(x: 100, y: 100)),
            (CGPoint(x: 100, y: 100), CGPoint(x: -CGFloat.infinity, y: 100)),
            (CGPoint(x: 100, y: 100), CGPoint(x: 100, y: CGFloat.nan)),
            (CGPoint(x: CGFloat.greatestFiniteMagnitude, y: 0), CGPoint(x: -CGFloat.greatestFiniteMagnitude, y: 0))
        ]
        for (idx, pair) in nonFiniteCases.enumerated() {
            let res = QuickWheelReach.indices(count: 6, anchor: pair.0, center: pair.1, favorite: 2)
            expect(res == identity, "non-finite case \(idx) should keep identity, got \(res)")
        }

        print("QuickWheelReach728Probe PASS (\(checks) checks)")
    }
}
