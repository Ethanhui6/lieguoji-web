import UIKit
import Metal

/// A second, small pool shared by all visible copies of a model in this renderer.
/// The resident atlas stays intact. Keep a fallback during the entire asynchronous
/// read and return to it atomically on evictions. All mutable state is render-side.
final class StudyAssets {
    struct Buffers {
        let vertices: MTLBuffer
        let indices: MTLBuffer
        let count: Int

        init?(kind: StudyKind, device: MTLDevice, current: () -> Bool) {
            guard let url = Bundle.main.url(forResource:kind.name,withExtension:"lgm",subdirectory:"Art/Studies"),
                  let data = try? Data(contentsOf:url,options:.mappedIfSafe),
                  let geometry = StudyGeometry(data,kind:kind), current() else { return nil }
            func upload<T>(_ values: [T]) -> MTLBuffer? {
                values.withUnsafeBytes { raw in
                    guard let base = raw.baseAddress else { return nil }
                    return device.makeBuffer(bytes:base,length:raw.count,options:.storageModeShared)
                }
            }
            guard let v = upload(geometry.vertices), let i = upload(geometry.indices) else { return nil }
            vertices = v
            indices = i
            count = geometry.indices.count
        }

        func draw(_ encoder: MTLRenderCommandEncoder, instances: Int) {
            encoder.setVertexBuffer(vertices,offset:0,index:0)
            encoder.drawIndexedPrimitives(type:.triangle,indexCount:count,indexType:.uint16,
                                          indexBuffer:indices,indexBufferOffset:0,instanceCount:instances)
        }
    }

    private let queue = DispatchQueue(label:"lgj.studies",qos:.utility)
    // Cleared on every frame. A bundled or uploaded file alone is not a draw.
    private var submitted: UInt32 = 0
    func record(_ kind: StudyKind) { submitted |= 1 << kind.rawValue }
    func drew(_ kind: StudyKind) -> Bool { (submitted & (1 << kind.rawValue)) != 0 }
    private var residency = StudyResidency()
    private var draws = [StudyKind:Buffers]()
    // The render side is the sole owner. Dropping a visit also cancels its
    // queued read without touching renderer state from the worker thread.
    private final class Visit {}
    private var pending = [StudyKind:Visit]()
    private var memoryObserver: NSObjectProtocol?
    var onReady: (() -> Void)?

    init() {
        memoryObserver = NotificationCenter.default.addObserver(forName:UIApplication.didReceiveMemoryWarningNotification,
                                                                 object:nil,queue:.main) { [weak self] _ in
            self?.invalidate(pressure:true)
            self?.onReady?()
        }
    }

    deinit {
        if let memoryObserver { NotificationCenter.default.removeObserver(memoryObserver) }
    }

    func invalidate(pressure: Bool = false) {
        submitted = 0
        residency.purge(pressure:pressure)
        pending.removeAll()
        draws.removeAll()
    }

    func beginFrame(scale: Double, enabled: Bool) {
        submitted = 0
        residency.beginFrame(scale:scale,enabled:enabled)
        if !draws.isEmpty || !pending.isEmpty {
            for kind in StudyKind.allCases where !residency.contains(kind) {
                pending[kind] = nil
                draws[kind] = nil
            }
        }
    }

    func detail(_ kind: StudyKind, device: MTLDevice) -> Buffers? {
        if let ticket = residency.visit(kind) {
            let visit = Visit()
            pending[kind] = visit
            queue.async { [weak self, weak visit] in
                guard visit != nil else { return }
                let buffers = Buffers(kind:kind,device:device,current:{ visit != nil })
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.residency.accepts(kind,ticket:ticket) else { return }
                    self.pending[kind] = nil
                    guard let buffers else { return }
                    let used = self.draws.values.reduce(0) { $0 + $1.vertices.length + $1.indices.length }
                    guard used + buffers.vertices.length + buffers.indices.length <= 1536*1024 else { return }
                    self.draws[kind] = buffers
                    self.onReady?()
                }
            }
        }
        return draws[kind]
    }
}
