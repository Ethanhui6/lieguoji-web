"""Run the game's capture, GPU-instance and frame-request logic without UIKit or a GPU.

Run with Python 3 and swiftc on PATH. Pass --before e06bd317 to replay the old loop too.
"""
from pathlib import Path
import argparse
import re
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]


def section(text, first, after):
    start = text.index(first)
    return text[start:text.index(after, start)]


def block(text, header):
    start = text.index(header)
    depth = 0
    for i in range(text.index("{", start), len(text)):
        depth += int(text[i] == "{") - int(text[i] == "}")
        if not depth:
            return text[start:i + 1]
    raise ValueError(header)


def source(ref):
    def read(name):
        path = "ios-native/" + name + ".swift"
        if not ref:
            return (ROOT / path).read_text(encoding="utf-8")
        return subprocess.check_output(["git", "show", ref + ":" + path], cwd=ROOT, encoding="utf-8")

    model = read("App/GameModel+SimulationAndEffects")
    effects = read("Render/MapEffects")
    gpu = read("Render/MapRenderer+EffectsAndOverlays")
    renderer = read("Render/MapRenderer")
    view = read("Render/MapView")
    status = read("Render/BattleFeedback")
    fixture = read("Tests/MapFrameDemandProbe")
    # These are the actual production branches. Only the camera, clock, state input,
    # GPU allocation and frame sinks are fixtures. No generated files enter the tree.
    parts = [
        read("Render/CombatReadability") if "CombatReadability." in gpu else "",
        read("Core/Sources/LieguojiCore/02_GeographyGIS/MapCamera"),
        read("Render/BattleViewport").replace("import LieguojiCore", ""),
        read("Render/MapFrameDemand"),
        read("Render/SpringCameraKinematics") if not ref else "",
        read("Render/MapGestureMotion").replace("import LieguojiCore", "") if "MapPanMotion" in view else "",
        "var now = 10.0",
        section(fixture, "final class CADisplayLink", "    func run(").replace(
            "func CACurrentMediaTime() -> Double { 1 }", "func CACurrentMediaTime() -> Double { now }"),
        block(view, "private func stopMotion("),
        section(view, "private func stopFrameLink(", "private func startLink("),
        section(view, "private func contentDemand(", "// MARK: SwiftUI"),
        """func run(_ n: Int) {
            for _ in 0..<n {
                guard let l = link, l.valid else { break }
                callbacks += 1
                step(l)
            }
        }}""",
        """extension FrameFixture.Surface {
            var gestureReadout: FrameFixture.Surface? { nil }
            func interrupt() {}
        }""" if "renderer?.gestureReadout?.interrupt()" in view and "gestureReadout" not in fixture else "",
        "enum BattleFeedback {", block(status, "struct Marker:"), block(status, "struct Presentation {"), "}",
        block(effects, "struct MapEffects:"),
        """final class Controller { var effects = MapEffects() }
        let controller = Controller()
        struct State { var owners: [Int]; var day: Int }
        struct Metadata { let provinces = [SIMD2<Float>(800, 450)] }
        struct Map { let meta = Metadata() }
        func refresh(day: Int, change: Bool, newWorld: Bool = false) {
            let previous: State? = newWorld ? nil : State(owners: [change ? 0 : 1], day: day - 1)
            let state = State(owners: [1], day: day), map = Map()
            func rgb(_ owner: Int) -> (Double, Double, Double) { (1, 0, 0) }
            func cultureOf(_ owner: Int) -> String { "" }
            var e = MapEffects()""",
        section(model, "var flashes = controller.effects" if ref else "let flashTime =", "e.flashes = flashes"),
        """e.flashes = flashes
            controller.effects = e
        }
        final class Renderer {
            var battleViewport = BattleViewport(), gpuFxCount = 0
            var camera = MapCamera(centerX: 800, centerY: 450, scale: 10)
            let lastViewportSize = CGSize(width: 390, height: 844)
            struct Overview { var active = false }
            var portraitOverview = Overview()
            var hasActiveGPUAir = false, drawsWeather = false
            var gpuFxBuffer: Int? = 1
            struct Display {
                var reducedMapFX: Bool?, battleAnimations: Bool?, showWarSmoke: Bool?
                var showSiegeBurn: Bool?, showPortBlockadeFX: Bool?
            }
            var display = Display()""",
        block(renderer, "struct GPUFxInstance {"),
        block(renderer, "var battleVisibility:"),
        block(renderer, "var hasActiveCombatFX:") if "var hasActiveCombatFX:" in renderer else "",
        block(renderer, "var hasActiveGPUFx:"),
        section(gpu, "func setGPUEffects(", "for instance in instances { battleViewport"
                if "func setGPUWarFrame(" in gpu else "if showArrows &&"),
        section(gpu, "for instance in instances { battleViewport", "guard !instances.isEmpty"),
        "}}",
        """let r = Renderer(), f = FrameFixture()
        f.controller.simDaysPerSecond = 1
        refresh(day: 700, change: true)
        let first = controller.effects
        precondition(first.flashes.count == 1)
        r.setGPUEffects(first)
        let initialGPU = r.gpuFxCount
        for day in 701...1065 { now += 0.1; refresh(day: day, change: false) }
        r.setGPUEffects(controller.effects)
        f.renderer?.hasActiveGPUFx = r.hasActiveGPUFx
        f.startLink()
        f.run(240)
        print("365 quiet refreshes, flash records:", controller.effects.flashes.count,
              "GPU instances:", initialGPU, "->", r.gpuFxCount, "callbacks:", f.callbacks, "redraws:", f.draws)""",
    ]
    if ref:
        return "\n".join(parts + ["precondition(f.draws == 240 && f.link != nil)"])
    parts += [
        """precondition(initialGPU == 0 && controller.effects.flashes.isEmpty && f.draws == 0 && f.link == nil)
        let paused = FrameFixture()
        paused.startLink()
        let startCamera = paused.camera
        let finishCamera = MapCamera(centerX:1200, centerY:450, scale:12)
        paused.animation = MapCameraFlight(from:startCamera, to:finishCamera, start:now,
            duration:0.52, zoomAnchor:nil, tabletop:false, viewport:paused.viewport, bounds:paused.bounds)
        paused.renderer?.isAcquiring = true
        for _ in 0..<10 { now += 0.016; paused.run(1) }
        precondition(paused.draws == 0 && paused.camera == startCamera)
        let expected = paused.animation!.sample((1.0/24.0)/paused.animation!.duration,
            viewport:paused.viewport, bounds:paused.bounds)
        paused.renderer?.isAcquiring = false
        now += 0.016
        paused.run(1)
        precondition(paused.draws == 1 && paused.camera == expected)
        for _ in 0..<100 { now += 1.0/60.0; paused.run(1) }
        precondition(paused.animation == nil && paused.camera == finishCamera && paused.settled == 1)
        let held = FrameFixture()
        held.startLink()
        held.renderer?.isAcquiring = true
        held.renderer?.isMotionAnimating = true
        held.run(10)
        precondition(held.draws == 0)
        let manual = startCamera.panned(dx: 12, dy: 0)
        held.pendingCamera = manual
        held.run(1)
        precondition(held.camera == startCamera && held.pendingCamera == manual && held.draws == 0)
        held.renderer?.isAcquiring = false
        held.run(1)
        precondition(held.camera == manual && held.pendingCamera == nil && held.draws == 1)
        held.run(1)
        precondition(held.draws == 2)
        print("PASS 160 ms wait, one bounded step, exact landing, direct touch priority and live motion")
        var live = first
        live.battles.append(.init(key:"contact", x:800, y:450))
        r.setGPUEffects(live)
        precondition(r.gpuFxCount == 1 && r.hasActiveGPUFx)
        f.renderer?.hasActiveGPUFx = r.hasActiveGPUFx
        f.startLink()
        f.run(240)
        precondition(f.draws == 240)
        r.setGPUEffects(first)
        f.renderer?.hasActiveGPUFx = r.hasActiveGPUFx
        f.run(240)
        precondition(f.draws == 241 && f.link == nil)
        let reduced = BattleFeedback.Presentation(visible:true, animations:true, reduceMotion:true,
                                                  smoke:true, fire:true, paused:false)
        precondition(!reduced.animate && reduced.staticContacts && reduced.staticSieges)
        func admitted(_ incoming: MapEffects, seen: Set<String> = [], visible: Bool = true) -> [MapEffects.Flash] {
            let tCA = now, flashCap = 5
            var effects = incoming
            func inView(_ x: Double, _ y: Double) -> Bool { visible }""",
        section(effects, "effects.flashes = []\n            for flash in incoming.flashes {", "effects.blockades = showPort"),
        """return effects.flashes
        }
        final class CaptureLayers {
            final class Layer {
                var removed = false
                func removeFromSuperlayer() { removed = true }
                func addSublayer(_ child: Layer) {}
            }
            struct UIColor { let red, green, blue, alpha: Double }
            let layer = Layer()
            var seen = Set<String>(), seenOrder = [String]()
            var flashLayers = [String: (layer: Layer, x: Double, y: Double)]()
            var timers = [(deadline: Double, remove: () -> Void)]()
            func once(_ id: String, after ttl: Double, remove: @escaping () -> Void) {
                seen.insert(id)
                timers.append((now + ttl, remove))
            }
            func atlasRippleLayer(color: UIColor) -> Layer { Layer() }
            func flashLayer(color: UIColor, culture: String) -> Layer { Layer() }""",
        block(effects, "func clearCaptureLayers()"),
        block(effects, "func markSeenImmediately("),
        """func submit(_ incoming: MapEffects, animated: Bool = true) {
            let tCA = now
            if !animated {""",
        section(effects, "for flash in incoming.flashes where flash.remaining(", "// 玩家关闭战场动画"),
        """return }
            var effects = incoming
            effects.flashes = admitted(incoming, seen:seen)""",
        block(effects, "for f in effects.flashes {"),
        """}}
        let layers = CaptureLayers()
        precondition(admitted(first).isEmpty)
        refresh(day:700, change:true)
        let nextWorld = controller.effects.flashes[0]
        precondition(nextWorld.id == first.flashes[0].id && nextWorld.playbackID != first.flashes[0].playbackID)
        now += 0.02
        refresh(day:700, change:true)
        precondition(controller.effects.flashes == [nextWorld])
        now += 0.14
        refresh(day:1100, change:false)
        precondition(admitted(controller.effects) == [nextWorld])
        precondition(admitted(controller.effects, seen:[nextWorld.playbackID]).isEmpty)
        precondition(admitted(controller.effects, visible:false).isEmpty)
        precondition(abs(nextWorld.remaining(at: now) - 2.04) < 0.00001)
        layers.submit(controller.effects)
        layers.submit(controller.effects)
        precondition(layers.timers.count == 1 && layers.flashLayers.count == 1)
        precondition(abs(layers.timers[0].deadline - (nextWorld.receivedAt + 2.2)) < 0.00001)
        let flag = layers.flashLayers[nextWorld.playbackID]!.layer
        layers.clearCaptureLayers()
        precondition(flag.removed && layers.flashLayers.isEmpty)
        let saved = controller.effects
        refresh(day:700, change:false, newWorld:true)
        precondition(controller.effects.flashes.isEmpty)
        now = nextWorld.receivedAt + 2.2
        precondition(admitted(saved).isEmpty)
        func replay() -> MapEffects.Flash { .init(id:"rf-5-2", x:800,y:450,r:1,g:0,b:0,atlasStyle:true) }
        let oldReplay = replay()
        controller.effects.flashes = [oldReplay]
        precondition(admitted(controller.effects) == [oldReplay])
        layers.submit(controller.effects)
        precondition(layers.timers.count == 2 && abs(layers.timers[1].deadline - (now + 1.15)) < 0.00001)
        layers.submit(controller.effects, animated:false)
        layers.submit(controller.effects)
        precondition(layers.flashLayers.isEmpty && layers.timers.count == 2)
        refresh(day:4, change:false)
        precondition(controller.effects.flashes.isEmpty)
        now += 1.15
        precondition(oldReplay.remaining(at: now) == 0)
        let newReplay = replay()
        precondition(newReplay.playbackID != oldReplay.playbackID)
        controller.effects.flashes = [newReplay]
        precondition(admitted(controller.effects, seen:[oldReplay.playbackID]) == [newReplay])
        layers.submit(controller.effects)
        layers.timers[0].remove()
        layers.timers[1].remove()
        precondition(layers.flashLayers.count == 1 && layers.flashLayers[newReplay.playbackID] != nil)
        layers.timers[2].remove()
        precondition(layers.flashLayers.isEmpty)
        now += 120
        precondition(admitted(controller.effects).isEmpty)
        print("PASS 240 live redraws, 1 tail, static status, coalescing, pause, same-day world and repeat replay")""",
    ]
    return "\n".join(parts)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--before", type=lambda s: s if re.fullmatch("[a-f0-9]{7,40}", s) else parser.error("Invalid baseline"))
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as directory:
        for ref in ([args.before, None] if args.before else [None]):
            print(ref or "current", flush=True)
            path = Path(directory) / "main.swift"
            path.write_text(source(ref), encoding="utf-8")
            exe = path.with_name("probe.exe")
            subprocess.run(["swiftc", "-swift-version", "5", path, "-o", exe], cwd=directory, check=True)
            subprocess.run([exe], cwd=directory, check=True)
