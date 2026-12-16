"""Exercise the actual near/far contact caption and layout without UIKit."""
from pathlib import Path
import subprocess
import tempfile

base = Path(__file__).resolve().parents[1]
render = base / "Render"
feedback = (render / "BattleFeedback.swift").read_text(encoding="utf8")
start = feedback.index("    struct Marker: Equatable {")
end = feedback.index("\n    }", start) + 6
marker = "import Foundation\nenum BattleFeedback {\n" + feedback[start:end] + "\n}\n"
overview = (render / "CombatOverview.swift").read_text(encoding="utf8").replace("import LieguojiCore", "")
probe = r"""
var left = FrontStrength(), right = FrontStrength()
left.add(troops: 100, morale: 40, previous: 112)
left.add(troops: 300, morale: 80, previous: 310)
right.add(troops: 300, morale: 50, previous: 306)
precondition(left.morale == 70 && left.decrease == 22 && right.morale == 50)
func line(_ side: FrontStrength, _ displayed: Bool, _ a: String = "甲", _ b: String = "乙") -> String? {
    FrontStrength.caption(left: left, right: side, leftName: a, rightName: b, showDecrease: displayed)
}
let title = line(right, true)!
precondition(title.contains("70") && title.contains("50") && title.contains("28"))
precondition(line(right, false)?.contains("28") == false)
precondition(line(right, true, "同名国", "同名国") == nil)
precondition(line(right, true, "长安军", "长安府") != nil)
var unknown = FrontStrength()
unknown.add(troops: 11, morale: 61, previous: nil)
precondition(unknown.decrease == nil && line(unknown, true) == line(unknown, false))
var bad = FrontStrength()
bad.add(troops: 100, morale: -1, previous: 100)
precondition(bad.morale == nil && line(bad, false) == nil)
var large = FrontStrength()
large.add(troops: Int.max, morale: 90, previous: Int.max)
large.add(troops: 1, morale: 10, previous: 1)
precondition(large.decrease == nil)
let near = MapCamera(centerX: 80, centerY: 50, scale: 8)
let far = MapCamera(centerX: 80, centerY: 50, scale: 1)
var contact = BattleFeedback.Marker(key: "front", x: 80, y: 50, title: "交锋",
    minimumScale: BattleFeedback.Marker.contactDetailScale, role: .contact, closeTitle: title)
var overview = CombatOverview()
func read(_ camera: MapCamera, width: Double = 390, enabled: Bool = true) -> String? {
    overview.arrange([contact], camera: camera, viewport: CGSize(width: width, height: 844),
                     enabled: enabled, highLoad: false, now: 5000)
    return overview.labels.first?.title
}
precondition(read(near) == title && read(far) == nil && read(near, enabled: false) == nil)
precondition(read(near, width: 108) == "交锋")
contact.minimumScale = 0
precondition(read(far) == "交锋" && read(near) == title)
print("PASS weighted morale, confirmed net decrease, incomplete data, names, pause, hidden, zoom and narrow screen")
"""
with tempfile.TemporaryDirectory() as tmp:
    src = Path(tmp) / "main.swift"
    src.write_text(marker + overview + probe, encoding="utf8")
    exe = Path(tmp) / "contacts.exe"
    subprocess.run(["swiftc", "-swift-version", "5",
                    base / "Core/Sources/LieguojiCore/02_GeographyGIS/MapCamera.swift",
                    render / "CombatMarkerLayout.swift", render / "ScaleAdaptiveCombatBudget.swift",
                    render / "FrontStrength.swift", src, "-o", exe], check=True, cwd=tmp)
    subprocess.run([exe], check=True, cwd=tmp)
