"""Run production drawable coordination with stand-ins for queues, views and render targets."""
import os
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1] / "Render"
source = (root / "InteractiveRenderSurface.swift").read_text(encoding="utf8")
source = source[source.index("extension MapRenderer"): ]
source = source.replace("DispatchQueue", "TestQueue").replace(".private", ".gpuPrivate")
stubs = r"""
import Foundation
var gestureTime: Double?
func CACurrentMediaTime() -> Double { gestureTime ?? ProcessInfo.processInfo.systemUptime }
func autoreleasepool(_ body: () -> Void) { body() }
enum PerfLog { static let stages = Trace() }
class Trace { func recordGPUBackpressure() {} }
class TestQueue {
    enum QoS { case userInteractive }
    static var work = [() -> Void](), deliveries = [() -> Void]()
    static let main = TestQueue(label: "main", qos: .userInteractive)
    static var busy = false
    init(label: String, qos: QoS) {}
    func async(_ body: @escaping () -> Void) {
        if self === Self.main { Self.deliveries.append(body) } else { Self.work.append(body) }
    }
    static func advance() {
        precondition(work.count == 1 && deliveries.isEmpty)
        busy = true
        work.removeFirst()()
        busy = false
        precondition(deliveries.count == 1)
        deliveries.removeFirst()()
    }
}
enum MTLPixelFormat { case bgra8Unorm, depth16Unorm }
enum State { case foregroundActive, background }
class UIWindow { var windowScene: Scene? = Scene() }
class Scene { var activationState = State.foregroundActive }
class MTKView {
    var layer: AnyObject = CAMetalLayer()
    var depthStencilPixelFormat = MTLPixelFormat.depth16Unorm
    var colorPixelFormat = MTLPixelFormat.bgra8Unorm
    var sampleCount = 2, autoResizeDrawable = true, presentsWithTransaction = false
    var contentScaleFactor: CGFloat = 2
    var bounds = CGRect(x: 0, y: 0, width: 310, height: 600)
    var drawableSize = CGSize.zero { didSet { (layer as! CAMetalLayer).size = drawableSize } }
    var device: Device? = Device()
    var clearColor = "paper"
    var window: UIWindow? = UIWindow()
    weak var delegate: MapRenderer?
    var wakes = 0
    func setNeedsDisplay() { wakes += 1 }
}
class MTLTexture {
    var width: Int, height: Int, pixelFormat: MTLPixelFormat
    var sampleCount = 1
    init(_ w: Int, _ h: Int, _ f: MTLPixelFormat = .bgra8Unorm) {
        width = w; height = h; pixelFormat = f
    }
}
class CAMetalDrawable {
    let texture: MTLTexture
    init(_ size: CGSize) { texture = MTLTexture(Int(size.width), Int(size.height)) }
}
class CAMetalLayer {
    var fail = false, reads = 0
    var size = CGSize.zero
    func nextDrawable() -> CAMetalDrawable? {
        precondition(TestQueue.busy)
        reads += 1
        return fail ? nil : CAMetalDrawable(size)
    }
}
class Queue {
    func makeCommandBuffer() -> Int? { precondition(TestQueue.busy); return 1 }
}
class MTLTextureDescriptor: MTLTexture {
    enum Kind { case type2D, type2DMultisample }
    enum Usage { case renderTarget }
    enum Storage { case memoryless, gpuPrivate }
    var textureType = Kind.type2D, usage = Usage.renderTarget, storageMode = Storage.gpuPrivate
    static func texture2DDescriptor(pixelFormat: MTLPixelFormat, width: Int, height: Int, mipmapped: Bool) -> MTLTextureDescriptor {
        MTLTextureDescriptor(width, height, pixelFormat)
    }
}
class Device {
    var fail = false, allocations = 0
    func makeTexture(descriptor: MTLTextureDescriptor) -> MTLTexture? {
        precondition(!TestQueue.busy)
        allocations += 1
        return fail ? nil : descriptor
    }
}
class Attachment {
    var texture: MTLTexture?, resolveTexture: MTLTexture?
    enum Store { case multisampleResolve, store }
    enum Load { case clear }
    var storeAction = Store.store, loadAction = Load.clear
    var clearColor = ""
}
class MTLRenderPassDescriptor {
    var colorAttachments: [Attachment?] = [Attachment()]
    var depthAttachment = Attachment()
}
class MapRenderer {
    let surface = InteractiveRenderSurface()
    class FrameProbe {
        var attachmentFallbacks = 0, combinedRequests = 0, pendingAcquisitions = 0, saturated = 0, interactionDeferrals = 0, missingDrawable = 0
        var gateMs = [Double](), workerQueueMs = [Double](), commandBufferMs = [Double]()
        var nextDrawableMs = [Double](), resumeMs = [Double]()
    }
    let submissions = FrameSubmissionGate()
    let queue = Queue()
    var released = false, draws = 0, camera = 0, lastCamera = -1
    weak var captureView: MTKView?
    var captureRequest: UUID?
    var confirmedCapture: (id: UUID, camera: Int)?
    func encodeFrame(in view: MTKView, pass: MTLRenderPassDescriptor, drawable: CAMetalDrawable, buffer: Int,
                     probe: FrameProbe?, started: Double, wait: Double, backgroundWait: Double) {
        precondition(!TestQueue.busy && probe?.pendingAcquisitions == 0)
        let depth = pass.depthAttachment.texture!, color = pass.colorAttachments[0]!
        precondition(depth.width == drawable.texture.width && depth.height == drawable.texture.height)
        precondition(depth.pixelFormat == .depth16Unorm && color.clearColor == view.clearColor)
        precondition(depth.sampleCount == view.sampleCount && color.texture?.sampleCount == view.sampleCount)
        if view.sampleCount == 2 {
            precondition(color.storeAction == .multisampleResolve && color.resolveTexture === drawable.texture)
        } else {
            precondition(color.storeAction == .store && color.texture === drawable.texture)
        }
        lastCamera = camera
        draws += 1
        submissions.finish()
    }
}
"""
controller = (root / "MapController.swift").read_text(encoding="utf8")
decision = controller[controller.index("    func deferLocalPrefetch("):]
decision = decision[:decision.index("\n    }") + 6]
energy = (root / "Energy.swift").read_text(encoding="utf8")
stubs += energy[energy.index("struct MapFramePacing {"):energy.index("enum Energy {")]
stubs += r"""
@MainActor final class InputPolicy {
    var syncWorldID: UUID?, activeWorldID = UUID()
    var syncOwner: AnyObject?, renderer: (() -> MapRenderer?)?
    var framePacing = MapFramePacing()
    var isInteracting = true, sheetOpen = false, modalOpen = false, drifting = false
    var revealClock: Double?, reveal = 1.0
""" + decision + "\n}\n"
checks = r"""
@main enum Check {
    @MainActor static func main() async {
        let owner = MapRenderer(), screen = MTKView()
        owner.captureView = screen
        screen.delegate = owner
        let id = UUID()
        let pending = Task { @MainActor in await owner.currentCaptureWindow(id: id) }
        while owner.captureRequest == nil { await Task.yield() }
        owner.confirmedCapture = (id, owner.camera)
        owner.camera += 1
        for _ in 0..<100 where screen.wakes < 2 { try? await Task.sleep(nanoseconds: 2_000_000) }
        precondition(screen.wakes == 2 && owner.confirmedCapture == nil)
        owner.confirmedCapture = (id, owner.camera)
        let confirmed = await pending.value
        precondition(confirmed === screen.window && owner.captureRequest == nil)
        let rotated = Task { @MainActor in await owner.currentCaptureWindow(id: UUID()) }
        while owner.captureRequest == nil { await Task.yield() }
        screen.bounds.size.width += 1
        let wrongSize = await rotated.value
        precondition(wrongSize == nil && owner.captureRequest == nil)
        let stopped = Task { @MainActor in await owner.currentCaptureWindow(id: UUID()) }
        while owner.captureRequest == nil { await Task.yield() }
        stopped.cancel()
        let cancelled = await stopped.value
        precondition(cancelled == nil && owner.captureRequest == nil)
        print("PASS capture rejects stale camera, rotation and cancellation")
        for samples in [1, 2] {
            let view = MTKView(), renderer = MapRenderer()
            let surface = renderer.surface
            view.sampleCount = samples
            view.delegate = renderer
            var visible = true
            let full = view.bounds
            view.bounds = .zero
            var pendingCamera: Int?
            precondition(!surface.samplesBeforeEncoding)
            surface.configure(view, beforeEncoding: {
                if let pendingCamera { renderer.camera = pendingCamera }
                pendingCamera = nil
            }) { visible }
            precondition(surface.samplesBeforeEncoding && view.drawableSize == .zero)
            view.bounds = full
            surface.resizeIfIdle(view)
            precondition(view.drawableSize.width == 620)
            let probe = MapRenderer.FrameProbe()
            let layer = view.layer as! CAMetalLayer
            @MainActor func request() { precondition(surface.request(in: view, renderer: renderer, probe: probe)) }
            for n in 1...500 { renderer.camera = n; request() }
            precondition(layer.reads == 0 && probe.pendingAcquisitions == 1 && probe.combinedRequests == 499)
            TestQueue.advance()
            precondition(renderer.lastCamera == 500 && renderer.draws == 1)
            request(); TestQueue.advance()
            precondition(view.device!.allocations == samples)
            request()
            surface.invalidate()
            view.bounds.size.width = 600
            surface.resizeIfIdle(view)
            precondition(view.drawableSize.width == 620)
            request()
            TestQueue.advance()
            precondition(view.wakes == 1 && renderer.draws == 2)
            request(); TestQueue.advance()
            precondition(renderer.draws == 3 && view.drawableSize.width == 1200)
            request(); visible = false; surface.invalidate(release: true); TestQueue.advance()
            request()
            precondition(TestQueue.work.isEmpty && renderer.draws == 3)
            visible = true
            request()
            view.window?.windowScene?.activationState = .background
            TestQueue.advance()
            precondition(renderer.draws == 3)
            view.window?.windowScene?.activationState = .foregroundActive
            layer.fail = true
            request(); TestQueue.advance(); request(); TestQueue.advance()
            precondition(view.wakes == 2 && probe.missingDrawable == 2)
            layer.fail = false
            request(); TestQueue.advance()
            precondition(renderer.draws == 4)
            request()
            view.presentsWithTransaction = true
            request()
            TestQueue.advance()
            precondition(renderer.draws == 4 && view.wakes == 3)
            precondition(!surface.request(in: view, renderer: renderer, probe: probe))
            precondition(TestQueue.work.isEmpty)
            view.presentsWithTransaction = false
            surface.didEncode(false, in: view)
            surface.didEncode(false, in: view)
            precondition(view.wakes == 4)
            surface.didEncode(true, in: view)
            surface.didEncode(false, in: view)
            precondition(view.wakes == 5)
            let gate = renderer.submissions
            let policy = InputPolicy()
            policy.syncOwner = renderer
            policy.renderer = { renderer }
            policy.syncWorldID = policy.activeWorldID
            @MainActor func defers(_ time: Double) -> Bool {
                gestureTime = time
                return policy.deferLocalPrefetch(speed: 16, remote: false)
            }
            precondition(gate.begin() && gate.begin() && gate.begin())
            let previousReads = layer.reads
            for step in 1...120 {
                gestureTime = 2 + Double(step - 1) * 0.0005
                pendingCamera = 1000 + step
                precondition(surface.request(in: view, renderer: renderer, probe: probe, interactive: true))
            }
            precondition(surface.isAwaitingFrame && TestQueue.work.isEmpty && layer.reads == previousReads)
            precondition(!surface.joinCurrentFrame(in: view))
            precondition(!defers(2.074) && defers(2.076), "gate retries lost the first gesture")
            precondition(!policy.deferLocalPrefetch(speed: 16, remote: true))
            precondition(!policy.deferLocalPrefetch(speed: 0, remote: false))
            precondition(probe.interactionDeferrals == 120 && probe.pendingAcquisitions == 0)
            precondition(!gate.finish() && surface.isAwaitingFrame && pendingCamera == 1120)
            precondition(defers(2.08))
            precondition(gate.finish() && gate.consumeWake() && !surface.isAwaitingFrame)
            precondition(!gate.consumeWake() && defers(2.09))
            request()
            precondition(defers(2.10) && surface.joinCurrentFrame(in: view))
            TestQueue.advance()
            precondition(!defers(2.11) && pendingCamera == nil && renderer.lastCamera == 1120)

            // A regular redraw filled the queue first. Only time spent after
            // the changed pose counts, even when a normal draw takes over.
            precondition(gate.begin() && gate.begin())
            gestureTime = 3
            request()
            precondition(surface.isAwaitingFrame && !defers(3.2))
            pendingCamera = 1150
            surface.notePendingGesture()
            gestureTime = 3.24
            pendingCamera = 1151
            surface.notePendingGesture()
            request()
            precondition(!defers(3.25) && gate.finish() && gate.consumeWake())
            request()
            precondition(!defers(3.274) && defers(3.276), "gate time lost on ordinary acquisition")
            TestQueue.advance()
            precondition(!defers(3.3) && renderer.lastCamera == 1151 && pendingCamera == nil)

            // Cancellation must leave the GPU wake intact. A replacement
            // world and an inline UIKit draw must not inherit the wait.
            precondition(gate.begin())
            request()
            surface.notePendingGesture()
            precondition(defers(3.38))
            surface.clearGestureWait()
            precondition(surface.isAwaitingFrame && !defers(3.48))
            surface.notePendingGesture()
            precondition(!defers(3.54) && defers(3.56))
            surface.invalidate()
            precondition(!surface.isAwaitingFrame && !defers(3.65))
            request()
            precondition(!defers(3.75))
            surface.notePendingGesture()
            precondition(defers(3.83))
            view.presentsWithTransaction = true
            precondition(!surface.request(in: view, renderer: renderer, probe: probe))
            precondition(surface.isAwaitingFrame && !defers(3.84))
            view.presentsWithTransaction = false
            precondition(gate.finish() && gate.consumeWake() && !gate.finish())
            precondition(TestQueue.work.isEmpty && probe.pendingAcquisitions == 0)
            print("PASS \(samples)x gate: 120 retries, ordinary takeover, 74/76ms, cancellation and inline fallback")

            gestureTime = 4
            request()
            gestureTime = 4.1
            precondition(!policy.deferLocalPrefetch(speed: 16, remote: false))
            surface.notePendingGesture()
            gestureTime = 4.16
            surface.notePendingGesture()
            precondition(!policy.deferLocalPrefetch(speed: 16, remote: false))
            gestureTime = 4.18
            precondition(policy.deferLocalPrefetch(speed: 16, remote: false))
            precondition(!policy.deferLocalPrefetch(speed: 16, remote: true))
            surface.clearGestureWait()
            precondition(!policy.deferLocalPrefetch(speed: 16, remote: false))
            TestQueue.advance()
            gestureTime = 5
            precondition(surface.request(in: view, renderer: renderer, probe: probe, interactive: true))
            pendingCamera = 1200
            precondition(surface.isAwaitingFrame)
            gestureTime = 5.06
            precondition(!policy.deferLocalPrefetch(speed: 16, remote: false))
            gestureTime = 5.25
            precondition(policy.deferLocalPrefetch(speed: 16, remote: false))
            precondition(!policy.deferLocalPrefetch(speed: 16, remote: true))
            precondition(!policy.deferLocalPrefetch(speed: 0, remote: false))
            policy.isInteracting = false
            precondition(!policy.deferLocalPrefetch(speed: 16, remote: false))
            policy.isInteracting = true
            policy.syncWorldID = UUID()
            precondition(!policy.deferLocalPrefetch(speed: 16, remote: false))
            policy.syncWorldID = policy.activeWorldID
            policy.revealClock = 0
            precondition(!policy.deferLocalPrefetch(speed: 16, remote: false))
            policy.revealClock = nil
            TestQueue.advance()
            precondition(!policy.deferLocalPrefetch(speed: 16, remote: false))
            gestureTime = nil
            precondition(pendingCamera == nil && renderer.lastCamera == 1200 && !surface.isAwaitingFrame)
            precondition(!gate.finish() && !gate.consumeWake())
            surface.invalidate(release: true)
            view.device!.fail = true
            request(); TestQueue.advance()
            precondition(probe.attachmentFallbacks == 1 && !surface.samplesBeforeEncoding)
            precondition(view.autoResizeDrawable && !surface.request(in: view, renderer: renderer, probe: probe))
            precondition(renderer.submissions.begin() && renderer.submissions.begin() && renderer.submissions.begin())
            precondition(!renderer.submissions.begin())
            precondition(probe.pendingAcquisitions == 0 && TestQueue.work.isEmpty && TestQueue.deliveries.isEmpty)
        }
        print("PASS async acquire, latest camera, 1x/2x pass, reuse, rotation, freeze, background, retry, fallback, 120 merged camera updates, two moving slots and three stationary slots")
    }
}
"""
with tempfile.TemporaryDirectory(prefix="lgj-surface-") as tmp:
    swift = Path(tmp) / "Surface.swift"
    exe = Path(tmp) / ("probe.exe" if os.name == "nt" else "probe")
    swift.write_text(stubs + "\n" + source + "\n" + checks, encoding="utf8")
    subprocess.run([os.environ.get("SWIFTC", "swiftc"), "-swift-version", "5", "-parse-as-library",
                    str(root / "InteractiveRenderPacer.swift"), str(root / "FrameSubmissionGate.swift"),
                    str(swift), "-o", str(exe)], check=True)
    subprocess.run([str(exe)], check=True)
