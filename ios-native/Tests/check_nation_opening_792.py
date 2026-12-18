"""用实际 Swift 名册、国家数据和编辑页标识验证开页与切换。UI 时延需在 iOS 复测。"""
from pathlib import Path
import subprocess
import sys
import tempfile

sys.dont_write_bytecode = True
from check_map_render import symbol

ROOT = Path(__file__).resolve().parents[1]
APP = ROOT / "App"
CORE = ROOT / "Core/Sources/LieguojiCore"


def program():
    world = (APP / "WorldSheets.swift").read_text(encoding="utf-8")
    nation = (APP / "NationSheet.swift").read_text(encoding="utf-8")
    army = symbol((APP / "ArmySheets.swift").read_text(encoding="utf-8"), "struct ArmySheet: View {")
    military = (APP / "MilitaryOverview.swift").read_text(encoding="utf-8")
    readings = (APP / "PanelReadings.swift").read_text(encoding="utf-8")
    state = (CORE / "01_CoreKernel/GameState.swift").read_text(encoding="utf-8")
    meta = (CORE / "02_GeographyGIS/WorldMap.swift").read_text(encoding="utf-8")

    # 两页各保留一个弹窗入口。族谱关闭后刷新，其他操作不触发这次额外读取。
    body = nation[nation.index("    var body: some View {"):nation.index("    @ViewBuilder private func editorContent")]
    assert body.count(".sheet(") == 1 and ".sheet(item: $editor, onDismiss:" in body
    dismiss = body.split(".sheet(item: $editor, onDismiss:", 1)[1].split("}) { choice", 1)[0]
    assert dismiss.index("guard treeWasPresented") < dismiss.index("treeWasPresented = false") < dismiss.index("await reload()")
    assert army.count(".sheet(") == 1 and ".sheet(item: $armyEditor)" in army
    assert "armyEditor = .merge" in army and "armyEditor = .rename" in army
    assert "if state.passages?.isEmpty == false" in army and "if state.mergeHistory?.isEmpty == false" in army
    operations = symbol(army, "@ViewBuilder private func editorContent(")
    merge, rename = operations.split("case .rename:")
    assert 'act("mergeArmy"' in merge and "Self.canMerge" in merge and "mergeTargetId: p.id" in merge
    assert 'act("renameArmy"' in rename and "!trimmed.isEmpty" in rename and "trimmed != a.name" in rename
    assert "if showBody {" in body and "item: $confirmNukeProvince" in body
    content = symbol(nation, "@ViewBuilder private func editorContent(")
    assert ".onAppear { treeWasPresented = true }" in content
    for case, view in [("family", "FamilyTreeSheet"), ("appoint", "AppointSheet"), ("person", "PersonEditor"),
                       ("diplomacy", "pickSheet"), ("number", "NumberEditSheet"),
                       ("party", "PartyEditSheet"), ("house", "createHouse"),
                       ("enthrone", "EnthroneSheet"), ("breakdown", "NationBreakdownSheet")]:
        assert f"editor = .{case}" in nation
        assert view in content.split(f"case .{case}", 1)[1].split("\n        case .", 1)[0]
    roster = symbol(world, "struct NationsSheet: View")
    assert "Text(row.name)" in roster and roster.count("resolvedNationName(") == 1
    assert roster.index("if sortBy == .power") < roster.index("LocalizationEngine.lexicon(")
    assert "model.worldID == world, model.worldEpoch == epoch" in roster
    assert "live.nations[i].id == s.id" in roster

    def line(marker):
        return next(x for x in nation.splitlines() if x.strip().startswith(marker))

    return "\n".join([
        "import Foundation", "struct GameState {",
        symbol(state, "public struct Nation: Codable, Equatable, Sendable {"),
        "var nations: [Nation] }", "struct WorldMeta {",
        symbol(meta, "public struct Nation: Codable, Sendable {"),
        "var nations: [Nation] }", "struct WorldMap { var meta: WorldMeta }",
        "enum MilitaryOverview {", symbol(military, "static func resolvedNationName("), "}",
        symbol(readings, "final class PanelReading<"),
        symbol(world, "struct NationRosterSource: Equatable {"),
        symbol(world, "final class NationRosterRanking {"),
        "extension NationRosterRanking { var orderCount: Int { orders.count } }",
        "enum GameModel { struct PostInfo {} }",
        "enum NationInfo { struct Person { let key: Int } }",
        "enum Detail {", line("struct TreePick:"), line("struct AppointTarget:"), line("struct NumberEdit:"),
        symbol(army, "private enum ArmyEditor: String, Identifiable {"),
        line("struct PartyEdit:"), symbol(nation, "enum Pick: String, Identifiable {"),
        symbol(nation, "private enum Editor: Identifiable {"), PROBE,
    ])


PROBE = r"""
    static func checkEditors() {
        let first = NumberEdit(title: "兵力", unit: "人", value: 100) { _ in nil }
        let second = NumberEdit(title: "人口", unit: "人", value: 200) { _ in nil }
        let editors: [Editor] = [.appoint(AppointTarget(office: "Governor:2")),
            .appoint(AppointTarget(office: "Governor:3")), .person(.init(key: 2)),
            .diplomacy(.gift), .diplomacy(.war), .number(first), .number(second),
            .party(.init(id: 2, name: "甲", seats: 4)), .house, .enthrone, .breakdown,
            .family(TreePick(id: "2", name: "甲")), .family(TreePick(id: "3", name: "甲"))]
        precondition(ArmyEditor.merge.id != ArmyEditor.rename.id)
        precondition(Set(editors.map(\.id)).count == editors.count)
        precondition(editors[5].id == Editor.number(first).id)
    }
}
Detail.checkEditors()
typealias Ranking = NationRosterRanking
func nation(_ name: String?, _ alive: Bool, _ provinces: Int, _ troops: Int, _ power: Double?) -> GameState.Nation {
    GameState.Nation(name: name, provinces: provinces, cities: 0, population: 0, grain: 0,
                     troops: troops, gold: 0, destiny: 0, enemies: [], alive: alive, compositePower: power)
}
func metadata(_ name: String) -> WorldMeta.Nation {
    .init(id: name, name: name, color: "", line: "", capital: 0, culture: "", polity: "", religion: "")
}
var game = GameState(nations: [
    nation("  Alpha \n", true, 1, 100, 242), nation(nil, true, 2, 50, nil),
    nation("故国", false, 3, 80, 700), nation(" \n", true, 4, 40, 600),
    nation("北国", true, 5, 0, 0)])
var map = WorldMap(meta: WorldMeta(nations: ["甲", " 南国 ", "乙", " "].map(metadata)))
var world = UUID(), epoch = 1, year = 1500, offset = 0, era = "medieval", language = "en_US"
let cache = PanelReading<Ranking.Source, Ranking>()
var builds = 0, resolutions = 0
func current() -> Ranking {
    let source = Ranking.Source(world: world, epoch: epoch, year: year, yearOffset: offset,
        era: era, localeID: language, roster: .init(nations: game.nations, metadata: map.meta.nations))
    return cache.read(source) { builds += 1; return Ranking(source) }
}
func rows(_ metric: Ranking.Metric = .power, _ living: Bool = true, _ search: String = "") -> [Ranking.Row] {
    current().rows(metric: metric, livingOnly: living, search: search) { i in
        resolutions += 1
        return MilitaryOverview.resolvedNationName(i, state: game, map: map)
    }
}
precondition(current().aliveCount == 4)
precondition(rows().map(\.name) == ["Alpha", "南国", "北国"])
precondition(rows().map(\.metric) == [242, 242, 0] && resolutions == 4)
precondition(rows(.power, true, "  aLPha \n").map(\.id) == [0])
precondition(rows(.power, true, "国").map(\.id) == [1, 4] && resolutions == 4)
precondition(rows(.provinces, false, "国").map(\.id) == [4, 2, 1])
precondition(rows(.troops, false, "国").map(\.id) == [2, 1, 4] && resolutions == 5)
precondition(rows(.troops, true, "国").map(\.id) == [1, 4])
for n in 0..<12 { precondition(rows(.power, true, "国\(n)").isEmpty) }
precondition(rows(.power, true, String(repeating: "国", count: 150)).isEmpty)
precondition(rows(.power, false, "国").map(\.id) == [2, 1, 4])
precondition(rows(.troops, false).map(\.id) == [0, 2, 1, 4])
for _ in 0..<3 {
    for metric: Ranking.Metric in [.power, .troops, .provinces] {
        for living in [true, false] {
            for query in ["", "国", "南国", " ALP ", "无结果"] {
                _ = rows(metric, living, query)
            }
        }
    }
}
precondition(builds == 1 && resolutions == 5 && current().orderCount == 6)
print("PASS 90 filter/sort switches, one source, \(resolutions) name lookups, \(current().orderCount) orders")
game.nations[0].name = "新国"
precondition(rows().first?.name == "新国" && builds == 2)
game.nations[4].compositePower = 999
precondition(rows().first?.id == 4 && builds == 3)
map.meta.nations[1] = metadata("换图")
precondition(rows().last?.name == "换图" && builds == 4)
game.nations[1] = nation("亡国", false, 1, 1, 1)
precondition(rows().map(\.id) == [4, 0] && current().aliveCount == 3 && builds == 5)
precondition(rows(.troops).first?.id == 0)
game.nations[4] = nation("北国", true, 5, 250, 999)
precondition(rows(.troops).first?.id == 4 && builds == 6)
world = UUID(); _ = rows(); precondition(builds == 7)
epoch += 1; _ = rows(); precondition(builds == 8)
year += 1; _ = rows(); precondition(builds == 9)
offset += 1; _ = rows(); precondition(builds == 10)
era = "modern"; _ = rows(); precondition(builds == 11)
language = "zh_CN"; _ = rows(); precondition(builds == 12)
game.nations = []
precondition(rows().isEmpty && current().aliveCount == 0 && builds == 13)
print("PASS same-day changes, map fallback, save, era, locale and editor identities")
"""


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as folder:
        src = Path(folder) / "main.swift"
        src.write_text(program(), encoding="utf-8")
        exe = Path(folder) / "nation792.exe"
        subprocess.run(["swiftc", "-swift-version", "5", src, "-o", exe], cwd=folder, check=True)
        subprocess.run([exe], cwd=folder, check=True)
