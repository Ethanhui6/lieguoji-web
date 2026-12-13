import Foundation
import Metal

extension Notification.Name {
    static let settlementDetailChanged = Notification.Name("lgj.settlementDetailChanged")
}

/// Tiny per-view detail cache. Only visible close-up centres request a buffer.
/// A negative hit is retained until an install notification, never polled per frame.
final class SettlementTrim {
    private var draws: [Int:MTLBuffer] = [:]
    private var requested: Set<Int> = []
    private var revision = 0
    var onReady: (() -> Void)?
    private var observer: NSObjectProtocol?
    private let worker = DispatchQueue(label:"lgj.trim",qos:.utility)
    init() {
        observer = NotificationCenter.default.addObserver(forName:.settlementDetailChanged, object:nil,queue:.main) {
            [weak self] _ in
            self?.invalidate()
            self?.onReady?()
        }
    }
    deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }
    func invalidate() {
        revision &+= 1
        requested.removeAll()
        draws.removeAll()
    }
    func detail(_ slot: Int, device: MTLDevice) -> MTLBuffer? {
        guard slot % 2 == 1, slot < 32 || (120...125).contains(slot) else { return nil }
        if let buffer = draws[slot] { return buffer }
        guard requested.insert(slot).inserted else { return nil }
        let token = revision, shape = slot / 2
        worker.async { [weak self] in
            guard self != nil, let edition = SettlementEdition.catalog.first(where: {
                $0.parts.contains(where:{ $0.shape == shape })
            }), let data = SettlementArchive.live.installed(edition),
                let trim = edition.geometry(data,shape:shape) else { return }
            let buffer = trim.withUnsafeBytes { raw -> MTLBuffer? in
                guard let p = raw.baseAddress else { return nil }
                return device.makeBuffer(bytes:p,length:raw.count,options:.storageModeShared)
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.revision == token else { return }
                self.draws[slot] = buffer
                if buffer != nil { self.onReady?() }
            }
        }
        return nil
    }
}
