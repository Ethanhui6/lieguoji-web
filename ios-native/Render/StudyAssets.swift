import UIKit
import Metal

/// A second, small pool shared by all visible copies of a model in this renderer.
/// The resident atlas stays intact. Keep a fallback during the entire asynchronous
/// read and return to it atomically on evictions. All mutable state is render-side.
final class StudyAssets {
    struct Buffers {
        let vertices: MTLBuffer
        let normals: MTLBuffer
        let indices: MTLBuffer
        let count: Int
        var byteLength: Int { vertices.length + normals.length + indices.length }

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
            guard let v = upload(geometry.vertices),
                  let n = upload(geometry.normals),
                  let i = upload(geometry.indices) else { return nil }
            vertices = v
            normals = n
            indices = i
            count = geometry.indices.count
        }

        func draw(_ encoder: MTLRenderCommandEncoder, instances: Int) {
            encoder.setVertexBuffer(vertices,offset:0,index:0)
            encoder.setVertexBuffer(normals,offset:0,index:1)
            encoder.drawIndexedPrimitives(type:.triangle,indexCount:count,indexType:.uint16,
                                          indexBuffer:indices,indexBufferOffset:0,instanceCount:instances)
        }
    }

    static let memoryBudgetBytes = 2048 * 1024
    private let queue = DispatchQueue(label:"lgj.studies",qos:.utility)
    // Cleared on every frame. A bundled or uploaded file alone is not a draw.
    private var submitted: UInt64 = 0
    func record(_ kind: StudyKind) { submitted |= UInt64(1) << UInt64(kind.rawValue) }
    func drew(_ kind: StudyKind) -> Bool { (submitted & (UInt64(1) << UInt64(kind.rawValue))) != 0 }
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
                    var cachedLastUsed = [StudyKind: Int]()
                    var cachedBytes = [StudyKind: Int]()
                    for (cachedKind, entry) in self.draws {
                        cachedLastUsed[cachedKind] = self.residency.lastUsed(cachedKind)
                        cachedBytes[cachedKind] = entry.byteLength
                    }
                    guard let victims = StudyResidency.lruEvictions(
                        cachedLastUsed: cachedLastUsed,
                        cachedBytes: cachedBytes,
                        activeMask: self.submitted,
                        incomingKind: kind,
                        incomingBytes: buffers.byteLength,
                        budget: Self.memoryBudgetBytes
                    ) else { return }
                    for victim in victims {
                        self.draws[victim] = nil
                        self.pending[victim] = nil
                        self.residency.evict(victim)
                    }
                    self.draws[kind] = buffers
                    self.onReady?()
                }
            }
        }
        return draws[kind]
    }
}
