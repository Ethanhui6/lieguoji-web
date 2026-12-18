"""编译首屏加载条件和详情回执判断。真实绘制与首次点击时间由 iOS 巡览另测。"""
from pathlib import Path
import subprocess
import sys
import tempfile

sys.dont_write_bytecode = True
from check_map_render import symbol

APP = Path(__file__).resolve().parents[1] / "App"


def read(name):
    return (APP / (name + ".swift")).read_text(encoding="utf-8")


def program():
    nation = symbol(read("NationSheet"), "struct NationSheet: View")
    body = nation.split("    var body: some View {", 1)[1].split("    @ViewBuilder private func editorContent", 1)[0]
    assert body.index("NationTabs(") < body.index("quickActions(state:") < body.index("if showBody {")
    assert "if tab == .overview, overviewSub == nil" in body
    actions = symbol(nation, "private func quickActions(")
    for label in ["国力", "都城", "划疆", "放兵"]:
        assert f'title: "{label}"' in actions
    assert actions.count("isCurrent(), owner == readKey.owner") == 4
    assert "NationLiveSeat.resolve(nation: nation, state: current, map: currentMap) == capital" in actions
    overview = symbol(nation, "@ViewBuilder private func overviewTab(")
    assert overview.index("overviewLead(") < overview.index("NationCommandDeckView(")
    assert overview.index("ViewBoundary { overviewBrief(") < overview.index("await loadSupplement(request)")
    assert "$0.section == .spirits ? nil : $0" in body
    assert "reading.key.mayDisplay(" in symbol(nation, "private var shownReading:")

    sheets = read("ArmySheets")
    army = symbol(sheets, "struct ArmySheet: View")
    body = army.split("    var body: some View {\n        let resolved:", 1)[1].split("    @ViewBuilder private func editorContent", 1)[0]
    assert body.index("primaryOrders(") < body.index("orderHistory(") < body.index("if drawerSettled {")
    assert '.id("army-dispatch")' in body and "mergeAvailable.read" not in body
    for detail in ["commandGrid", "readinessCard", "tactics"]:
        assert body.index("if drawerSettled {") < body.index("ViewBoundary { " + detail + "(")
    grid = symbol(army, "private func commandGrid(")
    assert "mergeAvailable.read(roster)" in grid and "Self.canMerge(" in grid
    explanation = symbol(sheets, "@MainActor private struct OrderExplanation: View")
    assert "if expanded { details." in explanation and "ShotTour.inspectionArmy" in explanation
    assert "key.accepts(" in explanation and "response.key == key, response.day <= receiveDay" in explanation
    deck = read("NationCommandDeckView")
    assert "key.accepts(" in deck and "response.key == request, response.day <= day" in deck
    return "\n".join([
        read("NationPageRead"),
        "enum UnitOrderLedger {", symbol(read("UnitOrderLedger"), "struct Session: Equatable"), "}",
        "struct UnitOrderReading: Equatable { let id: String; let target: Int }",
        "struct ArmyService {}",
        symbol(sheets, "struct ArmyRecordScope: Hashable"),
        MODEL,
        "@main enum FirstPanel {",
        symbol(read("StatisticsRead"), "static func shouldMountDeferredSection("),
        symbol(explanation, "private struct Observation: Equatable"),
        symbol(explanation, "private struct Refresh: Equatable"),
        symbol(deck, "private struct FinanceRequest: Equatable"),
        PROBE,
    ])


# 只替换服务边界。下令后变更部队或世界的情形都在 await 期间触发。
MODEL = """
@MainActor final class GameModel {
    enum Phase { case playing, menu }
    var phase = Phase.playing, replayActive = false
    var worldID = UUID(), worldEpoch = 1, army = "甲"
    var onRead: () -> Void = {}
    func resolveArmy(id: String, fallback: Int?) -> String? {
        precondition(fallback == nil)
        return army == id ? id : nil
    }
    func armyRecord(_ id: String) async -> ArmyService? {
        await Task.yield()
        onRead()
        return ArmyService()
    }
}
"""

PROBE = """
    @MainActor static func main() async {
        precondition(!shouldMountDeferredSection(settled: false, reducedMotion: false))
        precondition(shouldMountDeferredSection(settled: false, reducedMotion: false, interacting: true))
        precondition(shouldMountDeferredSection(settled: false, reducedMotion: true))
        precondition(shouldMountDeferredSection(settled: true, reducedMotion: false))
        let world = UUID()
        func finance(_ id: String = "齐", epoch: Int = 1, edit: UInt64 = 0, attempt: UInt64 = 0) -> FinanceRequest {
            let owner = NationPageRead.Owner(world: world, epoch: epoch, revision: 2,
                                             nation: 4, nationID: id, editRevision: edit)
            return FinanceRequest(owner: owner, period: 1000, attempt: attempt)
        }
        let start = 15002
        let current = finance()
        precondition(current.accepts(current: current, started: start, finished: start + 1, cancelled: false))
        for key in [finance("鲁"), finance(epoch: 2), finance(edit: 1), finance(attempt: 1)] {
            precondition(!current.accepts(current: key, started: start, finished: start, cancelled: false))
        }
        for end in [start - 1, 15015] {
            precondition(!current.accepts(current: current, started: start, finished: end, cancelled: false))
        }
        precondition(!current.accepts(current: current, started: start, finished: start, cancelled: true))
        print("PASS first open, interaction, reduced motion, same-slot nation, edit, retry and date changes")

        let reading = UnitOrderReading(id: "甲", target: 9)
        let observed = Observation(session: .init(world: world, epoch: 1), reading: reading, nation: 4, active: true)
        let key = Refresh(observation: observed, edit: 1, period: 1000, attempt: 0)
        precondition(key.accepts(day: start + 1, requestedDay: start, edit: 1, nation: 4, reading: reading))
        for next in [UnitOrderReading(id: "乙", target: 9), UnitOrderReading(id: "甲", target: 8)] {
            precondition(!key.accepts(day: start, requestedDay: start, edit: 1, nation: 4, reading: next))
        }
        precondition(!key.accepts(day: start, requestedDay: start, edit: 1, nation: 3, reading: reading))
        precondition(!key.accepts(day: start, requestedDay: start, edit: 2, nation: 4, reading: reading))
        for end in [start - 1, 15015] {
            precondition(!key.accepts(day: end, requestedDay: start, edit: 1, nation: 4, reading: reading))
        }
        for change in 0...5 {
            let model = GameModel()
            let scope = ArmyRecordScope(model, "甲")
            model.onRead = {
                switch change {
                case 1: model.army = "乙"
                case 2: model.worldID = UUID()
                case 3: model.worldEpoch += 1
                case 4: model.replayActive = true
                case 5: model.phase = .menu
                default: break
                }
            }
            var received = false
            await scope.load(model) { _ in received = true }
            model.onRead = {}
            precondition(received == (change == 0))
        }
        print("PASS delayed orders, unit replacement, target, allegiance, world, epoch, replay and exit")
    }
}
"""

if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as folder:
        source = Path(folder) / "FirstPanel.swift"
        source.write_text(program(), encoding="utf-8")
        executable = Path(folder) / "FirstPanel.exe"
        subprocess.run(["swiftc", "-swift-version", "5", "-parse-as-library", source, "-o", executable],
                       cwd=folder, check=True)
        subprocess.run([executable], cwd=folder, check=True)
