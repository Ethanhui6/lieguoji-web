"""Compile the actual relief scheduler against small, deterministic road networks.

This complements the engine tests, which also exercise the campaign locks and
real save format. Only the heap extraction count is instrumented.
"""
from pathlib import Path
import os
import subprocess
import sys
import tempfile

sys.dont_write_bytecode = True
from check_map_render import symbol

CORE = Path(__file__).resolve().parents[1] / "Core" / "Sources" / "LieguojiCore"


def source():
    def read(module):
        return (CORE / (module + ".swift")).read_text(encoding="utf-8-sig")

    battle = read("03_Warfare/ArmyOrders")
    travel = read("03_Warfare/Travel")
    council = read("06_GrandStrategyAI/WarCouncil")
    director = read("06_GrandStrategyAI/UnifiedMilitaryDirector")
    heap = symbol(travel, "struct MinHeap {").replace("let top = (c[0], i[0])", "pops += 1\n        let top = (c[0], i[0])")
    parts = [
        "import Foundation\nvar pops = 0", symbol(travel, "func jsHypot("), heap,
        read("06_GrandStrategyAI/ManualHandoffPolicy"),
        "enum UnifiedMilitaryDirector {",
        next(line for line in director.splitlines() if "static let hysteresisRatio:" in line), "}",
        "public enum WarCouncil {", symbol(council, "public struct Force:"),
        symbol(council, "public struct Post:"), symbol(council, "public enum Duty:"),
        symbol(council, "static func distance("), symbol(council, "public static func assign("),
        symbol(council, "static func assign("), "}",
        "enum ArmyOrders {", symbol(battle, "struct Geography {"),
        """struct CouncilContext {
            var provIds: [String], provControllers: [String], provCenters: [(x: Double, y: Double)]
            var provNeighbors: [[Int]], provMountain: [Bool], provDefense: [Double], geo: Geography
            var nationIndex = ["home":0, "neutral":1, "enemy":2]
            var accessBits: ContiguousArray<UInt64> = [1, 2, 4]
            let wordStride = 1, nationCount = 3""",
        symbol(council, "func hasAccess("), "}", symbol(council, "static func reliefCosts("),
        next(line for line in battle.splitlines() if "enum LandCampaignReview {" in line),
        symbol(battle, "static func reviewLandCampaign("), "}", CHECKS,
    ]
    return "\n".join(parts)


CHECKS = r"""
typealias Force = WarCouncil.Force
typealias Context = ArmyOrders.CouncilContext
let post = WarCouncil.Post(province: 0, x: 0, y: 0, feature: 0, need: 1250)
func force(_ id: String, _ p: Int, _ x: Double, troops: Double = 1600, sea: Bool = false,
           bound: Bool = false, movable: Bool = true) -> Force {
    Force(id: id, troops: troops, x: x, y: 0, feature: sea ? 1 : 0, target: bound ? 0 : nil,
          movable: movable, province: p, still: !bound)
}
func context(_ roads: [[Int]], _ x: [Double]) -> Context {
    let geo = ArmyOrders.Geography(cellFeature: [], coasts: [], provinceFeature: [:], landNeighbors: roads)
    return Context(provIds: roads.indices.map { "p\($0)" }, provControllers: Array(repeating: "home", count: roads.count),
                   provCenters: x.map { ($0, 0) }, provNeighbors: [], provMountain: Array(repeating: false, count: roads.count),
                   provDefense: Array(repeating: 1, count: roads.count), geo: geo)
}
func assign(_ c: Context, _ units: [Force]) -> [String: WarCouncil.Duty] {
    WarCouncil.assign(forces: units, defend: [post], hold: [], holdBudget: 0, attack: [], reliefCosts: { target, free in
        ArmyOrders.reliefCosts(nation: "home", enemies: ["enemy"], context: c, post: target, forces: free)
    })
}
let near = force("near", 1, 1), reserve = force("reserve", 3, 6), island = force("island", 5, 0.1, sea: true)
let second = WarCouncil.Post(province: 4, x: 100, y: 0, feature: 0, need: 1250)
let gathering = Force(id: "gathering", troops: 1600, x: 1, y: 0, feature: 0, target: 4,
                      movable: true, province: 1, still: false, pledged: true, rallyPost: 3)
let fronts = WarCouncil.assign(forces: [gathering, reserve], defend: [], hold: [], holdBudget: 0,
                               attack: [post, second], reliefCosts: nil, rallyGoals: [0,4])
precondition(fronts == ["reserve":.attack(0), "gathering":.attack(4)])
let depleted = WarCouncil.assign(forces: [near, reserve], defend: [], hold: [post], holdBudget: 1600,
                                 attack: [second], reliefCosts: nil, restAt: ["near":1])
precondition(depleted == ["reserve":.hold(0), "near":.hold(1)])
var c = context([[2,3,4],[2],[0,1],[0],[0],[]], [0,1,0.5,6,100,0.1])
c.provControllers[2] = "neutral"
precondition(assign(c, [island, near, reserve]) == ["reserve":.defend(0)])
precondition(assign(c, [reserve, near, island]) == ["reserve":.defend(0)])
let weak = force("small", 3, 6, troops: 300)
precondition(assign(c, [island, weak, force("cut",1,1,bound:true)]).isEmpty)
precondition(assign(c, [weak, force("ship",5,0.1,sea:true,bound:true)]) == ["ship":.defend(0)])
precondition(assign(c, [reserve, force("engaged",0,0,bound:true,movable:false)]) == ["engaged":.defend(0)])
c.geo.landNeighbors = [[2,3,4],[2,4],[0,1],[0],[0,1],[]]
precondition(assign(c, [near, reserve]) == ["reserve":.defend(0)])
c.accessBits[0] = 3
precondition(assign(c, [near, reserve]) == ["near":.defend(0)])
let review = ArmyOrders.reviewLandCampaign
precondition(review("reinforce", false, false, true) == .keep)
precondition(review("reinforce", false, true, false) == .markFriendly)
precondition(review("reinforce", true, false, true) == .lostRelief)
precondition(review("assault", false, false, true) == .keep)
precondition(review("assault", false, false, false) == .neutral)
let n = 800
var roads = [[Int]](repeating: [], count: n)
for i in 1..<n { roads[i].append(i-1); roads[i-1].append(i) }
var chain = context(roads, (0..<n).map { Double($0) })
let group = (0..<120).map { force("u\($0)", 1, 1) }
pops = 0
precondition(assign(chain, group).count == 1 && pops == 2)
let short = pops
chain.provControllers[2] = "neutral"
pops = 0
precondition(assign(chain, (0..<120).map { force("v\($0)", 799, 799) }).isEmpty && pops == 3)
print("PASS 720 access, detour, arrivals, blockade, history. 800 provinces / 120 units. Heap pops \(short) nearby, \(pops) closed.")
print("PASS 730 active rally and resting reserves.")
"""

if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="lgj-720-") as directory:
        probe = Path(directory) / "main.swift"
        probe.write_text(source(), encoding="utf-8")
        binary = Path(directory) / ("probe.exe" if os.name == "nt" else "probe")
        subprocess.run(["swiftc", "-swift-version", "5", probe, "-o", binary], check=True)
        subprocess.run([binary], check=True)
