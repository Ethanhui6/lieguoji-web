import Foundation
import simd
import LieguojiCore

/// v38.1.6 后台双缓冲渲染预处理管线（RenderPrepPipeline）：
/// 将战略商路流光、后勤补给断链连线与海疆/合围渲染包从 `@MainActor` 彻底卸载到高优先级后台队列，
/// 主线程 VSync 仅需 O(1) 读取已就绪的不可变 `RenderFramePacket` 并直写三缓冲 Metal 槽位。
final class RenderPrepPipeline: @unchecked Sendable {

    struct StrategicFlowInput: Sendable {
        struct RouteArc: Sendable {
            let ax: Float
            let ay: Float
            let bx: Float
            let by: Float
            let isSea: Bool
            let disrupted: Bool
        }
        let key: String
        let mapWidth: Float
        let routes: [RouteArc]
        let supplyCuts: [(ax: Float, ay: Float, bx: Float, by: Float)]
    }

    struct PreparedFlowPacket: Sendable {
        let key: String
        let vertices: [Float]
        let prepMs: Double
    }

    private let lock = NSLock()
    private let queue = DispatchQueue(label: "com.lieguoji.render-prep", qos: .userInitiated)
    private var latestKey: String = ""
    private var latestPacket: PreparedFlowPacket?

    /// 异步构建实体海陆商路（鎏金海运航线 / 赭金陆路丝道）与补给断链（朱砂警示虚线）的 8-float SDF 网格，零阻塞主线程。
    func scheduleFlowPrep(_ input: StrategicFlowInput, completion: @escaping @MainActor (PreparedFlowPacket) -> Void) {
        lock.lock()
        if input.key == latestKey {
            let hit = latestPacket
            lock.unlock()
            if let hit {
                Task { @MainActor in completion(hit) }
            }
            return
        }
        latestKey = input.key
        lock.unlock()

        let expectedKey = input.key
        queue.async { [weak self] in
            let t0 = CFAbsoluteTimeGetCurrent()
            let verts = Self.tessellateStrategicFlows(input)
            let ms = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
            PerfLog.stages.record(.renderPrep, ms: ms)
            let packet = PreparedFlowPacket(key: expectedKey, vertices: verts, prepMs: ms)
            guard let self else { return }
            self.lock.lock()
            let stillCurrent = (self.latestKey == expectedKey)
            if stillCurrent { self.latestPacket = packet }
            self.lock.unlock()
            if stillCurrent {
                Task { @MainActor in completion(packet) }
            }
        }
    }

    func reset() {
        lock.lock()
        latestKey = ""
        latestPacket = nil
        lock.unlock()
    }

    /// 纯值无锁曲线网格生成器（8-float stride `BorderRibbonMesh`）：
    /// - 畅通远洋海路：柔金青弧线；畅通陆路商道：暖赭金弧线；
    /// - 遭破交/封锁商路或合围断补给线：朱砂警戒虚线。
    static func tessellateStrategicFlows(_ input: StrategicFlowInput) -> [Float] {
        guard !input.routes.isEmpty || !input.supplyCuts.isEmpty else { return [] }
        var mesh = MapLayers.BorderRibbonMesh()
        let baseW = max(Float(0.75), input.mapWidth * 0.00125)
        let seaGold = RGB(0.84, 0.68, 0.28)
        let landOchre = RGB(0.74, 0.52, 0.24)
        let warnRed = RGB(0.82, 0.22, 0.18)

        @inline(__always)
        func appendDashedArc(ax: Float, ay: Float, bx: Float, by: Float, bend: Float, width: Float, color: RGB, alpha: Float, dashed: Bool) {
            let dx = bx - ax, dy = by - ay
            let dist = hypot(dx, dy)
            guard dist > 4.0 else { return }
            let mx = (ax + bx) * 0.5 - dy * bend
            let my = (ay + by) * 0.5 + dx * bend
            let steps = min(20, max(6, Int(dist / 22.0)))
            var pts = [Float]()
            pts.reserveCapacity((steps + 1) * 2)
            for i in 0...steps {
                let t = Float(i) / Float(steps)
                let omt = 1 - t
                let x = omt * omt * ax + 2 * omt * t * mx + t * t * bx
                let y = omt * omt * ay + 2 * omt * t * my + t * t * by
                pts.append(x); pts.append(y)
            }
            if dashed {
                var i = 0
                while i + 3 < pts.count {
                    mesh.strokePolyline([pts[i], pts[i + 1], pts[i + 2], pts[i + 3]], width: width, color, alpha: alpha)
                    i += 4
                }
            } else {
                mesh.strokePolyline(pts, width: width, color, alpha: alpha)
            }
        }

        for r in input.routes.prefix(48) {
            let col = r.disrupted ? warnRed : (r.isSea ? seaGold : landOchre)
            appendDashedArc(
                ax: r.ax, ay: r.ay, bx: r.bx, by: r.by,
                bend: r.isSea ? 0.14 : 0.07,
                width: r.isSea ? baseW * 1.15 : baseW * 0.90,
                color: col,
                alpha: r.disrupted ? 0.85 : 0.72,
                dashed: r.disrupted || r.isSea
            )
        }

        for cut in input.supplyCuts.prefix(32) {
            appendDashedArc(
                ax: cut.ax, ay: cut.ay, bx: cut.bx, by: cut.by,
                bend: 0.05,
                width: baseW * 1.25,
                color: warnRed,
                alpha: 0.92,
                dashed: true
            )
        }
        return mesh.vertices
    }
}
