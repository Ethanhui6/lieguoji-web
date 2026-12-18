"""Exercise the real panel owner and nation return callbacks with Swift on a non-UIKit host."""
from pathlib import Path
import subprocess
import tempfile

APP = Path(__file__).resolve().parents[1] / "App"


def block(text, marker):
    start = text.index(marker)
    depth = 0
    for index in range(text.index("{", start), len(text)):
        depth += int(text[index] == "{") - int(text[index] == "}")
        if depth == 0:
            return text[start:index + 1]
    raise ValueError(marker)


def program():
    views = (APP / "GameView.swift").read_text(encoding="utf-8")
    nation = (APP / "NationSheet.swift").read_text(encoding="utf-8")
    stores = (APP / "ObservableStores.swift").read_text(encoding="utf-8")
    # The native view tree cannot run here. Check the two injection sites, and
    # keep the existing inline controls wherever the outer back row is absent.
    assert views.count(r".environment(\.panelSubPage, subPageStore)") == 2
    assert "subPageStore.clear()" not in views
    host = block(views, "private struct GamePortraitSheetHost: View")
    assert "subPageStore.portraitSubpage(for: active.id, hasBack: hasBack)" in host
    assert nation.count("if !(hasBackBar && panelSubPage != nil)") == 2
    assert ".onChange(of: section)" in nation
    disappear = block(nation, ".onDisappear {")
    release = next(line for line in disappear.splitlines() if "panelSubPage?.clear(" in line)
    panel = views[views.index("enum Panel:"):views.index("/// The name on the back row")] + "}"
    return "\n".join([
        "import Foundation\nimport Observation\nstruct ProvinceBattleFocus: Equatable {}",
        panel,
        block(stores, "@MainActor\n@Observable\nfinal class PanelSubPageStore"),
        # Supply value bindings and immediate animation completion. The actual tab
        # classifier, panel ID mapping and all back actions come from NationSheet.
        """@propertyWrapper final class State<T> {
            var wrappedValue: T
            var projectedValue: State<T> { self }
            init(wrappedValue: T) { self.wrappedValue = wrappedValue }
        }
        enum Motion { case tap, fade }
        func withAnimation(_ motion: Motion, _ changes: () -> Void) { changes() }
        @MainActor final class Sheet {""",
        block(nation, "enum Focus {"),
        block(nation, "enum Tab:"),
        block(nation, "enum OverviewSub:"),
        block(nation, "enum CustomPane:"),
        """let nation: Int
        let focus: Focus?
        var panelSubPage: PanelSubPageStore?
        let subPageOwner = UUID()
        @State var tab: Tab = .overview
        @State var overviewSub: OverviewSub? = nil
        @State var governSub = "decrees"
        @State var customPane: CustomPane? = nil
        init(_ nation: Int, _ store: PanelSubPageStore, focus: Focus? = nil) {
            self.nation = nation; self.panelSubPage = store; self.focus = focus
        }
        func appear() { attachSubPageBar(displayedSection(canCustomize:true)) }
        func change(alive: Bool = true) { syncSubPageBar(displayedSection(canCustomize:alive)) }
        func leave() {""", release, "}",
        block(nation, "private enum DisplayedSection:"),
        block(nation, "private func displayedSection("),
        block(nation, "private func attachSubPageBar("),
        block(nation, "private func syncSubPageBar("),
        """}
        extension Sheet.OverviewSub: CaseIterable {}
        @main enum Probe {
            @MainActor final class Hits { var count = 0 }

            // Observation invalidates a subscription once. Re-arm after each real change.
            @MainActor static func watch(_ store: PanelSubPageStore, hasBack: Bool = false,
                                         eager: Bool = false) -> Hits {
                let hits = Hits()
                let page = Panel.nation(1).id
                withObservationTracking {
                    let shown = eager
                        ? (store.panelID == page ? store : nil)
                        : store.portraitSubpage(for: page, hasBack: hasBack)
                    _ = shown?.onBack
                    _ = shown?.gestureID
                } onChange: {
                    MainActor.assumeIsolated { hits.count += 1 }
                }
                return hits
            }

            @MainActor static func testPortraitObservation() {
                let bar = PanelSubPageStore()
                let a = Sheet(1, bar)
                let eager = watch(bar, eager: true)
                let root = watch(bar)
                let stacked = watch(bar, hasBack: true)
                a.appear()
                precondition(eager.count == 1 && root.count == 0 && stacked.count == 1)
                print("PASS root registration notifications", eager.count, "->", root.count)
                let token = bar.gestureID
                let nextTab = watch(bar, hasBack: true)
                a.tab = .military; a.change()
                precondition(nextTab.count == 1 && token != bar.gestureID && root.count == 0)
                a.leave()
                precondition(root.count == 0 && bar.panelID == nil && bar.gestureID.isEmpty)
                a.tab = .overview; a.appear()
                a.overviewSub = .profile; a.change()
                precondition(root.count == 1)
                let page = Panel.nation(1).id
                precondition(bar.portraitSubpage(for: page, hasBack: false) === bar)
                precondition(bar.portraitSubpage(for: Panel.nation(2).id, hasBack: true) == nil)
                let returning = watch(bar)
                bar.onBack!(); a.change()
                precondition(returning.count == 1 && !bar.isActive && a.overviewSub == nil)
                let reenter = watch(bar)
                a.overviewSub = .profile; a.change()
                precondition(reenter.count == 1)
                let detach = watch(bar)
                a.leave()
                precondition(detach.count == 1 && !bar.isActive && bar.panelID == nil)
            }

            @MainActor static func main() {
                testPortraitObservation()
                let bar = PanelSubPageStore()
                let a = Sheet(1, bar)
                a.appear()
                precondition(!bar.isActive && bar.panelID == Panel.nation(1).id)
                var previous = bar.gestureID
                for sub in Sheet.OverviewSub.allCases {
                    a.overviewSub = sub; a.change()
                    precondition(bar.isActive && bar.parentTitle == "概览" && bar.title == sub.title)
                    precondition(previous != bar.gestureID)
                    let oldAction = bar.onBack!
                    oldAction()
                    precondition(a.overviewSub == nil)
                    a.overviewSub = sub
                    oldAction()
                    precondition(a.overviewSub == sub, "A second completion cannot pop twice")
                    a.overviewSub = nil; a.change()
                    precondition(!bar.isActive && bar.title.isEmpty)
                    previous = bar.gestureID
                }
                a.tab = .govern; a.governSub = "custom"; a.change()
                precondition(previous != bar.gestureID && !bar.isActive)
                for pane in Sheet.CustomPane.allCases {
                    a.customPane = pane; a.change()
                    precondition(bar.title == pane.rawValue && bar.parentTitle == "定制总览")
                    bar.onBack!()
                    precondition(a.customPane == nil && a.tab == .govern && a.governSub == "custom")
                    a.change()
                    precondition(!bar.isActive)
                }
                a.customPane = .polity; a.change()
                let stalePane = bar.onBack!
                a.governSub = "history"; a.change()
                precondition(!bar.isActive)
                a.governSub = "custom"; a.change(alive:false)
                precondition(!bar.isActive)
                a.change()
                stalePane()
                precondition(a.customPane == .polity)
                a.tab = .court; a.change()
                precondition(!bar.isActive)
                a.tab = .overview; a.overviewSub = .profile; a.change()
                let staleA = bar.onBack!
                let b = Sheet(2, bar)
                b.overviewSub = .profile; b.appear()
                let bToken = bar.gestureID
                a.change(); a.leave(); staleA()
                precondition(bar.panelID == Panel.nation(2).id && bar.gestureID == bToken && bar.isActive)
                precondition(a.overviewSub == .profile && b.overviewSub == .profile)
                let staleB = bar.onBack!
                let rotated = Sheet(2, bar)
                rotated.overviewSub = .profile; rotated.appear()
                b.leave(); staleB()
                precondition(bar.isActive && b.overviewSub == .profile && rotated.overviewSub == .profile)
                let dismissed = bar.onBack!
                rotated.leave()
                precondition(!bar.isActive && bar.panelID == nil && bar.gestureID.isEmpty)
                let reopened = Sheet(2, bar)
                reopened.overviewSub = .profile; reopened.appear()
                dismissed()
                precondition(rotated.overviewSub == .profile && reopened.overviewSub == .profile)
                bar.onBack!()
                precondition(reopened.overviewSub == nil)
                for (focus, panel) in [(Sheet.Focus.people, Panel.people(2)), (.wars, .nationWars(2)), (.talks, .nationTalks(2))] {
                    let child = Sheet(2, bar, focus:focus)
                    child.overviewSub = .profile; child.appear()
                    precondition(bar.panelID == panel.id && !bar.isActive)
                    child.leave()
                }
                print("PASS", Sheet.OverviewSub.allCases.count, "overview pages,", Sheet.CustomPane.allCases.count,
                      "custom categories, root, focused pages, switching nations, rotation, close and reopen")
            }
        }""",
    ])


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as directory:
        path = Path(directory) / "PanelReturn.swift"
        path.write_text(program(), encoding="utf-8")
        exe = path.with_name("probe.exe")
        subprocess.run(["swiftc", "-parse-as-library", "-swift-version", "5", path, "-o", exe], cwd=directory, check=True)
        subprocess.run([exe], cwd=directory, check=True)
