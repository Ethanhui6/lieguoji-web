"""核对上海河岸、香港海岸和高精度码头。使用生产 Swift 的组批和验收代码，Metal 资源状态由夹具控制。"""
from pathlib import Path
import subprocess
import sys
import tempfile

sys.dont_write_bytecode = True
from check_map_render import symbol

RENDER = Path(__file__).resolve().parents[1] / "Render"


def source(name):
    return (RENDER / (name + ".swift")).read_text(encoding="utf-8")


def renderer():
    code = source("MapRenderer+Settlements")
    build = symbol(code, "private func prepareCityBatches(")
    placement = build[build.index("let rotation = item.quarterTurn"):build.index("if !shownPrecincts.isEmpty")]
    quay = build[build.index("if let bank = item.bank {"):build.index("let laneBase = PalaceAssets.firstLane")]
    return "\n".join([
        "final class Frame {",
        "typealias Site = SettlementLayout.Instance",
        "struct Entry { let place: SettlementArchitecture.Place }",
        "struct Index { var sites: [Entry] }",
        "enum Job: Hashable { case city(Int) }",
        "struct PalaceAssets {",
        symbol(source("SettlementBatchGrowth"), "struct Placement: Equatable"),
        "var unavailable: Int?; func hasMesh(_ slot: Int) -> Bool { slot != unavailable } }",
        "var palaceAssets: PalaceAssets? = PalaceAssets()",
        "var drawnSettlements = [Site](), activeCityBatches = [Int]()",
        "var settlementBatches = Array(repeating: [PalaceAssets.Placement](), count: SettlementArchitecture.count * 2)",
        "var pendingCityDetails = Set<Job>(), architecture = Index(sites: [])",
        symbol(code, "private func queueBuilding("),
        symbol(code, "func submittedTown("),
        symbol(code, "func submittedLandmarkQuay("),
        "init(_ item: Site, place: SettlementArchitecture.Place, model: SettlementArchitecture.Model) {",
        "drawnSettlements = [item]",
        "architecture.sites = Array(repeating: Entry(place: .ordinary), count: item.city + 1)",
        "architecture.sites[item.city] = Entry(place: place)",
        placement,
        "queueBuilding(model.id * 2 + (item.detailed ? 1 : 0), placement)",
        quay, "}", "}", "}",
    ])


def fixture():
    layout = source("SettlementLayout")
    arch = source("SettlementArchitecture")
    return "\n".join([
        "import Foundation",
        "enum SettlementLayout {",
        layout[layout.index("    enum Shore:"):layout.index("    static func style(for")],
        layout[layout.index("    struct Instance:"):layout.index("        var half:")], "}", "}",
        source("SettlementArt").split("    static func mesh(")[0], "}",
        arch[arch.index("enum SettlementArchitecture {"):arch.index("    struct Index:")], "}",
        renderer(), PROBE,
    ])


PROBE = """
typealias Site = SettlementLayout.Instance
typealias P = SIMD2<Float>
func lot(_ shore: SettlementLayout.Shore, detailed: Bool = true, medium: Bool = true) -> Site {
    let bank = SettlementLayout.Bank(point: P(1003.2654,556.9112), outward: P(-0.17939708,-0.9837767),
        sea: shore == .sea, distance: 4.3143783, lake: shore == .lake)
    return Site(city: 207, province: 207, anchor: P(1005.90393,556.9338), center: P(1004.03937,561.1556),
                factor: 0.6849521, shape: 2, detailed: detailed, bank: bank, medium: medium,
                alternateQuay: true, frontageDirection: bank.outward, frontageKind: bank.shore)
}
let site = lot(.river)
func verify(_ actual: Site, _ expected: Site, _ place: SettlementArchitecture.Place,
            _ model: SettlementArchitecture.Model) -> Bool {
    Frame(actual, place: place, model: model).submittedLandmarkQuay(actual, expected: expected, place: place)
}
precondition(verify(site, site, .shanghai, .bund))
precondition(verify(lot(.sea), lot(.sea), .hongKong, .victoria))
precondition(verify(lot(.sea), lot(.sea), .shanghai, .bund))
precondition(!verify(lot(.sea), site, .shanghai, .bund))
precondition(!verify(site, site, .hongKong, .victoria))
precondition(!verify(site, site, .shanghai, .victoria))
for invalid in [lot(.lake), lot(.river, detailed: false), lot(.river, medium: false)] {
    precondition(!verify(invalid, invalid, .shanghai, .bund))
}
let frame = Frame(site, place: .shanghai, model: .bund)
func accepted() -> Bool { frame.submittedLandmarkQuay(site, expected: site, place: .shanghai) }
precondition(accepted())
for slot in frame.activeCityBatches {
    frame.pendingCityDetails.insert(.city(slot))
    precondition(!accepted())
    frame.pendingCityDetails.removeAll()
    frame.palaceAssets?.unavailable = slot
    precondition(!accepted())
    frame.palaceAssets?.unavailable = nil
    let row = frame.settlementBatches[slot][0]
    frame.settlementBatches[slot][0].scene.x += 1
    precondition(!accepted())
    frame.settlementBatches[slot][0] = row
    if row.offset.w == 0 {
        frame.settlementBatches[slot][0].offset.x += 0.5
        precondition(!accepted())
        frame.settlementBatches[slot][0] = row
        frame.settlementBatches[slot][0].scene.w *= 0.9
        precondition(!accepted())
        frame.settlementBatches[slot][0] = row
    }
}
precondition(accepted())
print("PASS Shanghai river and coastal layouts, Hong Kong sea only, wrong kit, LOD, lake, pending, evicted and misplaced draws")
"""


if __name__ == "__main__":
    tour = (RENDER.parent / "App/ShotTour.swift").read_text(encoding="utf-8")
    capture = symbol(tour, "func capture(_ name: String, points:")
    assert capture.index("renderer.frameTime > before") < capture.index("guard submitted(renderer, point)") < capture.index("await requestShot(")
    inspect = tour.split("func inspect918Models(", 1)[1].split("renderer?.prepareRidges()", 1)[0]
    for gate in ["current.submittedStudy(kind, near: point)", "ids.contains($0.city) && $0.center == point",
                 "site.anchor == Point(cities[site.city].x, cities[site.city].y)", "let expected = targets.towns[site.city]",
                 "current.submittedLandmarkQuay(site, expected: expected, place: place)"]:
        assert gate in inspect, gate
    with tempfile.TemporaryDirectory() as folder:
        main = Path(folder) / "main.swift"
        main.write_text(fixture(), encoding="utf-8")
        exe = Path(folder) / "landmarks.exe"
        subprocess.run(["swiftc", "-swift-version", "5", main, "-o", exe], cwd=folder, check=True)
        subprocess.run([exe], cwd=folder, check=True)
