import UIKit
import MetalKit

extension MapRenderer {
    /// Confirm a new frame from this exact view after hiding the controls.
    /// GPU completion on the simulator is only a proxy for presentation.
    @MainActor func currentCaptureWindow(id: UUID) async -> UIWindow? {
        guard !released, let view = captureView, view.delegate === self,
              let window = view.window, window.windowScene?.activationState == .foregroundActive else { return nil }
        let pixels = view.drawableSize
        let bounds = view.bounds.size
        captureRequest = id
        confirmedCapture = nil
        defer {
            if captureRequest == id { captureRequest = nil; confirmedCapture = nil }
        }
        view.setNeedsDisplay()
        let until = CACurrentMediaTime() + 2
        while CACurrentMediaTime() < until, !Task.isCancelled, !released, captureRequest == id,
              view.window === window, view.delegate === self, view.bounds.size == bounds,
              view.drawableSize == pixels, window.windowScene?.activationState == .foregroundActive {
            if let confirmed = confirmedCapture, confirmed.id == id {
                if camera == confirmed.camera { return window }
                confirmedCapture = nil
                view.setNeedsDisplay()
            }
            try? await Task.sleep(nanoseconds: 16_000_000)
        }
        return nil
    }
}

/// Own only the attachments that MTKView normally supplies implicitly. The
/// scene and all view state stay on the main thread. One acquisition per layer.
final class InteractiveRenderSurface {
    private let worker = DispatchQueue(label: "lieguoji.map.acquire", qos: .userInteractive)
    private var pacer = InteractiveRenderPacer()
    private weak var blockedGate: FrameSubmissionGate?
    // A rejected submission owns no drawable ticket. Keep the original input
    // time through the queued wake, until an acquisition takes over.
    private var blockedGestureStart: Double?
    /// Only a configured async path can sample input immediately before encoding.
    @MainActor var samplesBeforeEncoding: Bool { enabled && beforeEncoding != nil }
    @MainActor var isAwaitingFrame: Bool {
        pacer.isAcquiring || blockedGate?.awaitingCapacity == true
    }
    @MainActor func delayingGesture(at now: Double) -> Bool {
        guard enabled else { return false }
        if blockedGate != nil {
            return InteractiveRenderPacer.delayingGesture(since: blockedGestureStart, at: now)
        }
        return pacer.delayingGesture(at: now)
    }
    @MainActor func notePendingGesture() {
        guard samplesBeforeEncoding else { return }
        if pacer.isAcquiring {
            pacer.notePendingGesture(at: CACurrentMediaTime())
        } else if blockedGestureStart == nil, blockedGate?.awaitingCapacity == true {
            blockedGestureStart = CACurrentMediaTime()
        }
    }
    @MainActor func clearGestureWait() {
        blockedGestureStart = nil
        pacer.clearGestureWait()
    }

    /// The worker has not read the camera or scene yet. An outstanding GPU
    /// capacity wait alone has no drawable callback and must keep its wake.
    @MainActor func joinCurrentFrame(in view: MTKView) -> Bool {
        guard samplesBeforeEncoding, pacer.isAcquiring, !view.presentsWithTransaction,
              view.drawableSize == Self.pixelSize(view) else { return false }
        return pacer.joinCurrentFrame()
    }
    private var depth: MTLTexture?
    private var multisample: MTLTexture?
    private var enabled = false
    private var retriedEncoding = false
    private var resumeAfter = 0.0

    @MainActor func didEncode(_ submitted: Bool, in view: MTKView) {
        if submitted {
            retriedEncoding = false
        } else if !retriedEncoding {
            retriedEncoding = true
            view.setNeedsDisplay()
        }
    }
    private var canPresent: (() -> Bool)?

    private var beforeEncoding: (@MainActor () -> Void)?

    @MainActor func configure(_ view: MTKView, beforeEncoding: @escaping @MainActor () -> Void,
                              allowed: @escaping () -> Bool) {
        self.beforeEncoding = beforeEncoding
        guard view.layer is CAMetalLayer, view.depthStencilPixelFormat == .depth16Unorm,
              view.colorPixelFormat == .bgra8Unorm, [1, 2].contains(view.sampleCount) else { return }
        canPresent = allowed
        enabled = true
        view.autoResizeDrawable = false
        resizeIfIdle(view)
    }

    // A view may be born at zero size. Do not depend on draw(in:) being
    // called before the first valid layout, or resize during nextDrawable().
    @MainActor func resizeIfIdle(_ view: MTKView) {
        guard enabled, !pacer.isAcquiring else { return }
        let size = Self.pixelSize(view)
        guard size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0,
              view.drawableSize != size else { return }
        view.drawableSize = size
    }

    func invalidate(release: Bool = false) {
        pacer.invalidate()
        blockedGate = nil
        blockedGestureStart = nil
        retriedEncoding = false
        if release {
            depth = nil
            multisample = nil
        }
    }

    @MainActor private func active(_ view: MTKView, renderer: MapRenderer) -> Bool {
        guard enabled, !renderer.released,
              view.delegate === renderer, view.window != nil,
              view.window?.windowScene?.activationState == .foregroundActive,
              canPresent?() == true else { return false }
        return true
    }

    @MainActor private static func pixelSize(_ view: MTKView) -> CGSize {
        let area = view.bounds.size
        let scale = view.contentScaleFactor
        return CGSize(width: (area.width * scale).rounded(), height: (area.height * scale).rounded())
    }

    /// False selects the ordinary MTKView path for the entire frame. No
    /// synchronous acquisition is allowed while the worker owns a ticket.
    @MainActor func request(in view: MTKView, renderer: MapRenderer, probe: MapRenderer.FrameProbe?,
                            interactive: Bool = false) -> Bool {
        if !enabled, resumeAfter > 0, CACurrentMediaTime() >= resumeAfter {
            resumeAfter = 0
            enabled = true
            view.autoResizeDrawable = false
        }
        guard enabled else { return false }
        guard active(view, renderer: renderer), let layer = view.layer as? CAMetalLayer else { return true }
        let desired = Self.pixelSize(view)
        guard desired.width > 0, desired.height > 0 else { return true }
        if view.presentsWithTransaction && !pacer.isAcquiring {
            blockedGestureStart = nil
            resizeIfIdle(view)
            return false
        }
        let gateStart = CACurrentMediaTime()
        let gate = renderer.submissions
        let previous = blockedGate === gate ? blockedGestureStart : nil
        let gestureStart = previous ?? (interactive ? gateStart : nil)
        guard let ticket = pacer.request(interactiveAt: gestureStart) else {
            probe?.combinedRequests += 1
            return true
        }
        guard gate.begin(interactive: interactive) else {
            _ = pacer.finish(ticket, available: false, visible: false)
            // No drawable or command buffer belongs to this request. Leave
            // pending input untouched until the GPU frees enough capacity.
            blockedGate = gate
            blockedGestureStart = gestureStart
            PerfLog.stages.recordGPUBackpressure()
            if interactive { probe?.interactionDeferrals += 1 }
            else { probe?.saturated += 1 }
            return true
        }
        blockedGate = nil
        blockedGestureStart = nil
        if view.drawableSize != desired { view.drawableSize = desired }
        let queued = CACurrentMediaTime()
        probe?.gateMs.append((queued - gateStart) * 1000)
        probe?.pendingAcquisitions += 1
        let commandQueue = renderer.queue
        worker.async { [weak self, weak renderer, weak view] in
            autoreleasepool {
                let began = CACurrentMediaTime()
                let buffer = commandQueue.makeCommandBuffer()
                let bufferReady = CACurrentMediaTime()
                let drawable = buffer == nil ? nil : layer.nextDrawable()
                let acquired = CACurrentMediaTime()
                DispatchQueue.main.async { [weak self, weak renderer, weak view] in
                    let resumed = CACurrentMediaTime()
                    probe?.pendingAcquisitions -= 1
                    probe?.workerQueueMs.append((began - queued) * 1000)
                    probe?.commandBufferMs.append((bufferReady - began) * 1000)
                    probe?.nextDrawableMs.append((acquired - bufferReady) * 1000)
                    probe?.resumeMs.append((resumed - acquired) * 1000)
                    guard let self, let renderer, let view else { gate.finish(); return }
                    let active = self.active(view, renderer: renderer) && view.layer === layer
                    let changed = Self.pixelSize(view) != desired || view.drawableSize != desired
                    let fits = drawable.map { CGFloat($0.texture.width) == desired.width &&
                        CGFloat($0.texture.height) == desired.height } ?? false
                    let inline = view.presentsWithTransaction
                    let ready = buffer != nil && fits && !changed && !inline
                    let action = self.pacer.finish(ticket, available: ready, visible: active)
                    guard action == .draw, let drawable, let buffer else {
                        gate.finish()
                        if !ready && !changed && !inline { probe?.missingDrawable += 1 }
                        if active && (changed || inline || action == .retry) { view.setNeedsDisplay() }
                        return
                    }
                    guard let pass = self.makePass(view: view, drawable: drawable) else {
                        // Do not downgrade sampling or silently render without depth.
                        gate.finish()
                        probe?.attachmentFallbacks += 1
                        self.enabled = false
                        self.resumeAfter = CACurrentMediaTime() + 2
                        self.invalidate(release: true)
                        view.autoResizeDrawable = true
                        view.setNeedsDisplay()
                        return
                    }
                    // Only the live owner of a matching, usable drawable takes
                    // the latest touch. Resize/discard/retry leave it pending.
                    self.beforeEncoding?()
                    let resourceWait = acquired - began
                    renderer.encodeFrame(in: view, pass: pass, drawable: drawable, buffer: buffer,
                                         probe: probe, started: resumed, wait: resourceWait,
                                         backgroundWait: resourceWait)
                }
            }
        }
        return true
    }

    @MainActor private func makePass(view: MTKView, drawable: CAMetalDrawable) -> MTLRenderPassDescriptor? {
        let texture = drawable.texture
        let samples = view.sampleCount
        guard let device = view.device, texture.pixelFormat == view.colorPixelFormat else { return nil }
        func target(_ prior: MTLTexture?, _ format: MTLPixelFormat) -> MTLTexture? {
            if let prior, prior.width == texture.width, prior.height == texture.height,
               prior.sampleCount == samples, prior.pixelFormat == format { return prior }
            let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: texture.width,
                                                              height: texture.height, mipmapped: false)
            desc.textureType = samples > 1 ? .type2DMultisample : .type2D
            desc.sampleCount = samples
            desc.usage = .renderTarget
            #if !targetEnvironment(simulator)
            desc.storageMode = .memoryless
            if let temporary = device.makeTexture(descriptor: desc) { return temporary }
            #endif
            desc.storageMode = .private
            return device.makeTexture(descriptor: desc)
        }
        depth = target(depth, view.depthStencilPixelFormat)
        guard let depth else { return nil }
        let pass = MTLRenderPassDescriptor()
        pass.depthAttachment.texture = depth
        guard let color = pass.colorAttachments[0] else { return nil }
        color.clearColor = view.clearColor
        color.loadAction = .clear
        if samples > 1 {
            multisample = target(multisample, view.colorPixelFormat)
            guard let multisample else { return nil }
            color.texture = multisample
            color.resolveTexture = texture
            color.storeAction = .multisampleResolve
        } else {
            color.texture = texture
            color.storeAction = .store
        }
        return pass
    }
}
