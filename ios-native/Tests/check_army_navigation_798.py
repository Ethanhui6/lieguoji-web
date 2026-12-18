"""在无 UIKit 环境编译 GameView 的真实入栈和返回方法，检查军队重排与换局。"""
from pathlib import Path
import os
import subprocess
import sys
import tempfile

sys.dont_write_bytecode = True
from check_map_render import symbol

app = Path(__file__).resolve().parents[1] / "App"
game = (app / "GameView.swift").read_text(encoding="utf-8")
source = (app / "PanelDeparture.swift").read_text(encoding="utf-8") + r"""
enum Panel: Equatable { case army(Int), fleet(Int), military }
struct GameFeel { static let shared = GameFeel(); func scrollOpen() {} }
struct TrailPage {
    var panel: Panel, height: Int, world: UUID, epoch: Int, unitID: String?
}
struct Unit { let id: String }
struct Position { let index: Int }
final class Harness {
    var worldID = UUID(), worldEpoch = 0
    var selectedArmyId: String? = "A", selectedFleetId: String?
    var selectedArmy: Int? = 1, selectedFleet: Int?
    var panel: Panel? = .army(1)
    var trail = [TrailPage](), sheetDetent = 52, backward = false
    var model: Harness { self }
    var controller: Harness { self }
    var roster = ["A", "B"]
    var located: Int?
    var message: String?
    static let highDetent = 89
    static func isModalFullTab(_ p: Panel) -> Bool { false }
    func switchPage(to: Panel, changes: () -> Void) { changes() }
    func army(_ i: Int) -> Unit? { roster.indices.contains(i) ? Unit(id: roster[i]) : nil }
    func fleet(_ i: Int) -> Unit? { army(i) }
    func resolveArmy(id: String, fallback: Int?) -> Position? {
        roster.firstIndex(of: id).map { Position(index: $0) }
    }
    func resolveFleet(id: String, fallback: Int?) -> Position? { resolveArmy(id: id, fallback: fallback) }
    func locate(army: Int) { located = army }
    func locateFleet(id: String) { located = roster.firstIndex(of: id) }
    func say(_ text: String) { message = text }
""" + symbol(game, "private func open(_ next: Panel)") + symbol(game, "private func back()") + r"""
    func test(fleet: Bool) {
        // A 原在下标 1，重排后移到 0，B 占用下标 1。
        let page: (Int) -> Panel = fleet ? Panel.fleet : Panel.army
        panel = page(1)
        if fleet { selectedFleetId = "A"; selectedFleet = 1 }
        open(page(0))
        precondition(trail.isEmpty)
        open(page(1))
        precondition(trail.count == 1 && trail[0].unitID == "A")
        if fleet { selectedFleetId = "B" } else { selectedArmyId = "B" }
        sheetDetent = 89
        back()
        precondition(trail.isEmpty && panel == page(0) && located == 0 && sheetDetent == 52)
        precondition((fleet ? selectedFleetId : selectedArmyId) == "A")
        open(.military)
        roster.removeFirst()
        located = nil
        back()
        precondition(panel == .military && trail.isEmpty && located == nil && message != nil)
        open(page(0))
        worldEpoch += 1
        back()
        precondition(trail.isEmpty && panel == page(0) && located == nil)
    }
}
Harness().test(fleet: false)
Harness().test(fleet: true)
print("PASS reused index, same unit, back to live index, original height, removal and world change")
"""

if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as work:
        file = Path(work) / "main.swift"
        output = Path(work) / ("navigation.exe" if os.name == "nt" else "navigation")
        file.write_text(source, encoding="utf-8")
        subprocess.run(["swiftc", "-swift-version", "5", str(file), "-o", str(output)], check=True)
        subprocess.run([str(output)], check=True)
