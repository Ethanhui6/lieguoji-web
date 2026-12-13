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

        init?(kind: StudyKind, device: MTLDevice) {
            guard let url = Bundle.main.url(forResource:kind.name,withExtension:"lgm",subdirectory:"Art/Studies"),
                  let data = try? Data(contentsOf:url,options:.mappedIfSafe),
                  let geometry = StudyGeometry(data,kind:kind) else { return nil }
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
    private var submitted: UInt8 = 0
    func record(_ kind: StudyKind) { submitted |= 1 << kind.rawValue }
    func drew(_ kind: StudyKind) -> Bool { (submitted & (1 << kind.rawValue)) != 0 }
    private var residency = StudyResidency()
    private var draws = [StudyKind:Buffers]()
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
        draws.removeAll()
    }

    func beginFrame(scale: Double, enabled: Bool) {
        submitted = 0
        residency.beginFrame(scale:scale,enabled:enabled)
        if !draws.isEmpty {
            for kind in StudyKind.allCases where !residency.contains(kind) {
                draws[kind] = nil
            }
        }
    }

    func detail(_ kind: StudyKind, device: MTLDevice) -> Buffers? {
        if let ticket = residency.visit(kind) {
            queue.async { [weak self] in
                guard self != nil else { return }
                let buffers = Buffers(kind:kind,device:device)
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.residency.accepts(kind,ticket:ticket), let buffers else { return }
                    let used = self.draws.values.reduce(0) { $0 + $1.vertices.length + $1.indices.length }
                    guard used + buffers.vertices.length + buffers.indices.length <= 512*1024 else { return }
                    self.draws[kind] = buffers
                    self.onReady?()
                }
            }
        }
        return draws[kind]
    }
}
