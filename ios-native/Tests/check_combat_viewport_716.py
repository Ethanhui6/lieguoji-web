"""Exercise production combat selection, instance packing and static labels without UIKit."""
from pathlib import Path
import subprocess
import sys
import tempfile

sys.dont_write_bytecode = True
from check_flash_656 import block, section

base = Path(__file__).resolve().parents[1]
render = base / "Render"


def read(name):
    return (render / (name + ".swift")).read_text(encoding="utf-8-sig").replace("import LieguojiCore", "")


feedback = read("BattleFeedback")
effects = read("MapEffects")
renderer = read("MapRenderer")
gpu = read("MapRenderer+EffectsAndOverlays")

source = [
    "import Foundation\nfunc CACurrentMediaTime() -> Double { 50 }",
    "enum BattleFeedback {", block(feedback, "struct Presentation {"), block(feedback, "struct Marker:"), "}",
    block(effects, "struct MapEffects:"),
    read("CombatLens"), read("BattleViewport"), read("BattleArrowSelection"), read("CombatOverview"),
    """final class Renderer {
        struct Display {
            var showWarSmoke: Bool?, showSiegeBurn: Bool?, showPortBlockadeFX: Bool?
        }
        var display = Display()
        var battleViewport = BattleViewport()
        var gpuFxCount = 0
    """,
    block(renderer, "struct GPUFxInstance {"),
    section(gpu, "func setGPUEffects(", "guard !instances.isEmpty"),
    "}}",
    """func markers(_ incoming: MapEffects, animated: [MapEffects.Battle],
                    policy: BattleFeedback.Presentation) -> [BattleFeedback.Marker] {
        let battleLayers = Dictionary(uniqueKeysWithValues: animated.map { ($0.key, true) })
    """,
    section(effects[effects.index("private func prepareCombatMarkers("):],
            "let now = CACurrentMediaTime()", "combatMarkers = marks"),
    "return marks }",
    r"""
    let viewport = CGSize(width: 200, height: 400)
    let origin = MapCamera(centerX: 100, centerY: 200, scale: 1)
    let remote = MapCamera(centerX: 1100, centerY: 200, scale: 1)
    let empty = MapCamera(centerX: 800, centerY: 200, scale: 1)
    func arrow(_ i: Int, _ x: Double, _ y: Double) -> MapEffects.Arrow {
        MapEffects.Arrow(key:String(i), sx:x-90, sy:y, cx:x-45, cy:y, ex:x, ey:y,
                         shallow:(0.1,0.2,0.3), deep:(0.2,0.3,0.4))
    }
    let farLines = (0..<40).map { arrow($0,1100,Double($0*10)) }
    let localLines = (0..<36).map { arrow($0+50,120,Double($0*10+20)) }
    var arrows = BattleArrowSelection()
    let routes = farLines+localLines
    let here = arrows.update(routes,camera:origin,viewport:viewport,military:false,changed:true,settled:true)!
    precondition(here.count == 5 && here.allSatisfy { $0.ex == 120 })
    precondition(arrows.update(routes,camera:origin,viewport:viewport,military:false,changed:false,settled:true) == nil)
    let there = arrows.update(routes,camera:remote,viewport:viewport,military:false,changed:false,settled:true)!
    precondition(there.count == 5 && there.allSatisfy { $0.ex == 1100 })
    let detailRoutes = arrows.update(routes,camera:origin,viewport:viewport,military:true,changed:false,settled:true)!
    precondition(detailRoutes.count == 14)
    precondition(arrows.update([],camera:origin,viewport:viewport,military:true,changed:true,settled:true) == [])
    let fought = [arrow(1,120,200),arrow(2,120,280)]
    var focused = BattleArrowSelection()
    let normal = focused.update(fought,camera:origin,viewport:viewport,military:false,changed:true,settled:true)!
    precondition(normal.count == 2)
    let order: [SIMD2<Float>] = [SIMD2(100,165),SIMD2(100,235)]
    let protected = focused.update(fought,camera:origin,viewport:viewport,military:false,changed:false,settled:true,protecting:order)!
    precondition(protected.map { $0.key } == ["2"])
    precondition(focused.update(fought,camera:origin,viewport:viewport,military:false,changed:false,settled:true,protecting:order) == nil)
    precondition(focused.update(fought,camera:origin,viewport:viewport,military:false,changed:false,settled:true) == normal)
    let long = Array(repeating: SIMD2<Float>(270,165), count: 4096) + order
    precondition(BattleArrowSelection.visible(fought,camera:origin,viewport:viewport,military:false,protecting:long).count == 1)
    print("PASS priority for selected route, stationary camera, dismissal and unchanged orders")
    print("PASS 76 front arrows, crowded targets, pan and military view")
    var world = MapEffects()
    var rings = [SIMD2<Float>]()
    func add(_ key: String, _ x: Double, _ y: Double) {
        world.battles.append(.init(key:key, x:x, y:y))
        world.sieges.append(.init(key:key, x:x, y:y, progress:0.5, r:1, g:0, b:0))
        world.blockades.append(.init(key:key, x:x, y:y, r:1, g:0, b:0))
        world.landings.append(.init(key:key, x:x, y:y, fx:x, fy:y, hasFire:false, r:1, g:0, b:0))
        rings.append(SIMD2(Float(x),Float(y)))
    }
    // Off-screen rows used to take all the instance slots. The 120 pt fringe
    // is closer to the centre than the visible corner and used to win on CA too.
    for i in 0..<70 { add("remote-\(i)", 1100, 200) }
    for i in 0..<50 { add("fringe-\(i)", -1, 200) }
    add("broken", .nan, 200)
    add("corner", 200, 400)
    add("centre", 100, 200)
    add("left", 90, 200)
    add("right", 110, 200)
    let layers = CombatLens.layers(world.battles, limit:8, camera:origin, viewport:viewport) { ($0.x, $0.y) }
    precondition(layers.map(\.key) == ["centre","left","right","corner","fringe-0","fringe-1","fringe-2","fringe-3"])
    var lens = CombatLens()
    let first = lens.install(world, encircled:rings, camera:origin, viewport:viewport, enabled:true)
    precondition(first.effects.battles.count == 48 && first.effects.sieges.count == 48)
    precondition(first.effects.blockades.count == 32 && first.effects.landings.count == 24 && first.encircled.count == 32)
    for keys in [first.effects.battles.map(\.key), first.effects.sieges.map(\.key),
                 first.effects.blockades.map(\.key), first.effects.landings.map(\.key)] {
        precondition(keys.suffix(4).elementsEqual(["corner","centre","left","right"]))
    }
    precondition(first.encircled.contains(SIMD2(200,400)))
    let renderer = Renderer()
    renderer.battleViewport.includeArrow(SIMD2(0,200),SIMD2(400,200),SIMD2(1100,200))
    renderer.setGPUEffects(first.effects, encircledPoints:first.encircled)
    precondition(renderer.gpuFxCount == 184)
    precondition(renderer.battleViewport.visible(origin, size:viewport).effects)
    for _ in 0..<240 { precondition(lens.move(camera:origin, viewport:viewport) == nil) }
    var slight = origin
    slight.centerX += 0.25
    precondition(lens.move(camera:slight, viewport:viewport) == nil)
    let none = lens.move(camera:empty, viewport:viewport)!
    renderer.setGPUEffects(none.effects, encircledPoints:none.encircled)
    let visibility = renderer.battleViewport.visible(empty, size:viewport)
    precondition(renderer.gpuFxCount == 0 && !visibility.effects && visibility.arrows)
    let far = lens.move(camera:remote, viewport:viewport)!
    precondition(far.effects.battles.map(\.key) == (0..<48).map { "remote-\($0)" })
    var rotated = origin.oriented(heading:.pi / 2, pitch:.pi / 5)
    rotated.centerX = 395
    let turned = lens.move(camera:rotated, viewport:viewport)!
    precondition(!turned.effects.battles.contains { $0.key == "corner" })
    let wide = lens.move(camera:rotated, viewport:CGSize(width:460,height:400))!
    precondition(wide.effects.battles.contains { $0.key == "corner" })
    let suppressed = lens.install(world, encircled:rings, camera:origin, viewport:viewport, enabled:false)
    precondition(suppressed.effects.battles.isEmpty && suppressed.encircled.isEmpty)
    precondition(lens.move(camera:remote, viewport:viewport) == nil)
    let beforeLayout = lens.install(world, encircled:rings, camera:origin, viewport:.zero, enabled:true)
    precondition(beforeLayout.effects.battles.isEmpty && lens.move(camera:origin, viewport:viewport) != nil)
    let small = MapEffects(battles:[.init(key:"live", x:1100, y:200)])
    let local = lens.install(small, encircled:[], camera:origin, viewport:viewport, enabled:true)
    renderer.setGPUEffects(local.effects)
    precondition(!renderer.battleViewport.visible(origin, size:viewport).effects)
    precondition(lens.move(camera:remote, viewport:viewport) == nil)
    precondition(renderer.battleViewport.visible(remote, size:viewport).effects)

    // Eight animated readings cannot consume every static fallback slot.
    var crowded = MapEffects()
    for i in 0..<8 {
        crowded.battles.append(.init(key:"b\(i)", x:100, y:200, closeTitle:"接战 \(i)"))
    }
    crowded.battles.append(.init(key:"sea", x:105, y:210))
    let close = MapCamera(centerX:100, centerY:200, scale:6)
    let playing = BattleFeedback.Presentation(visible:true, animations:true, reduceMotion:false,
                                             smoke:true, fire:true, paused:false)
    let chosen = CombatLens.layers(crowded.battles, limit:8, camera:close, viewport:viewport) { ($0.x, $0.y) }
    let marks = markers(crowded, animated:chosen, policy:playing)
    precondition(marks.count == 9 && marks.first?.title == "海战" && marks.first?.minimumScale == 0)
    precondition(marks.last?.minimumScale == 6)
    var overview = CombatOverview()
    for camera in [origin, close] {
        overview.arrange(marks, camera:camera, viewport:viewport, enabled:true, highLoad:true, now:51)
        precondition(overview.labels.contains { $0.title == "海战" })
    }
    let city = BattleFeedback.Marker(key:"c", x:100, y:200, title:"城防余 57%", role:.siege)
    let melee = BattleFeedback.Marker(key:"m", x:100, y:200, title:"士气", role:.contact)
    let detail = MapCamera(centerX:100, centerY:200, scale:34)
    let radius = CombatReadability.cityClearance(scale:detail.scale)
    for hot in [true, false] {
        for size in [CGSize(width:390, height:844), CGSize(width:844, height:390)] {
            let walls = CGRect(x:size.width/2-radius, y:size.height/2-radius, width:radius*2, height:radius*2)
            overview.arrange([melee,city], camera:detail, viewport:size, enabled:true, highLoad:hot,
                             now:51, cityClearance:radius)
            precondition(overview.labels.count == 2)
            precondition(overview.labels.allSatisfy { !walls.intersects($0.rect) })
            precondition(!overview.labels[0].rect.intersects(overview.labels[1].rect))
        }
    }
    let retreat = (0..<6).map { i in
        BattleFeedback.Marker(key:"r" + String(i), x:100 + Double(i), y:200, title:"退却", role:.retreat)
    }
    overview.arrange(retreat, camera:close, viewport:viewport, enabled:true, highLoad:false, now:51)
    precondition(overview.labels.count == 1)
    overview.arrange(retreat, camera:origin, viewport:viewport, enabled:true, highLoad:false, now:51)
    precondition(overview.labels.isEmpty)
    overview.arrange([city], camera:close, viewport:viewport, enabled:true, highLoad:false, now:51) { _ in true }
    precondition(overview.labels.isEmpty)
    let path = BattleFloatLayout.path(width:96, stagger:0)!
    let moved = path.offsetBy(dx:100, dy:160)
    precondition(moved.contains(CGPoint(x:150,y:104)) && moved.contains(CGPoint(x:50,y:151)))
    precondition(BattleFloatLayout.visible(moved, viewport:viewport, scale:2))
    precondition(!BattleFloatLayout.visible(path.offsetBy(dx:150, dy:160), viewport:viewport, scale:3))
    precondition(!BattleFloatLayout.visible(moved, viewport:viewport, scale:0.8))
    precondition(!BattleFloatLayout.visible(moved, viewport:viewport, scale:6))
    precondition(BattleFloatLayout.path(width:137, stagger:0) == nil)
    let reduced = BattleFeedback.Presentation(visible:true, animations:true, reduceMotion:true,
                                             smoke:true, fire:true, paused:true)
    precondition(markers(crowded, animated:chosen, policy:reduced).allSatisfy { $0.minimumScale == 0 })
    let hidden = BattleFeedback.Presentation(visible:false, animations:true, reduceMotion:false,
                                            smoke:true, fire:true, paused:false)
    precondition(markers(crowded, animated:chosen, policy:hidden).isEmpty)
    print("PASS visible-first CA and Metal, 184-instance cap, pan, resize, rotation, stable uploads, static cues and motion policy")
    """,
]

with tempfile.TemporaryDirectory() as tmp:
    main = Path(tmp) / "main.swift"
    main.write_text("\n".join(source), encoding="utf-8")
    exe = Path(tmp) / "viewport716.exe"
    subprocess.run(["swiftc", "-swift-version", "5",
                    base / "Core/Sources/LieguojiCore/02_GeographyGIS/MapCamera.swift",
                    render / "CombatReadability.swift", render / "CombatViewportPriority.swift", render / "CombatMarkerLayout.swift",
                    render / "ScaleAdaptiveCombatBudget.swift", main, "-o", exe], cwd=tmp, check=True)
    subprocess.run([exe], cwd=tmp, check=True)
