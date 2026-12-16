import Foundation
import Metal

/// 透明图层保持原顶点顺序。索引还没准备好、视野较大或 GPU 缓冲不足时沿用全量绘制。
final class OrderedDetailPass {
    private let count: Int
    private var tiles: OrderedDetailTiles?
    private var coverage = CGRect.null
    private var useFullLayer = false
    private var selected: [UInt32] = []
    private let pool = MapBufferPool()

    init?(vertices: [Float], range: Range<Int>, primitive: Int, width: Float, height: Float) {
        guard range.lowerBound >= 0, range.upperBound <= vertices.count / 6, range.count >= 384 else { return nil }
        count = range.count
        // 切换世界或重新编辑地形会直接换掉本对象，旧索引不会交给新顶点。
        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard self != nil else { return }
            let index = OrderedDetailTiles(vertices: vertices, range: range, primitive: primitive, width: width, height: height)
            DispatchQueue.main.async { [weak self] in self?.tiles = index }
        }
    }

    init?(shore: [SIMD4<Float>], width: Float, height: Float) {
        guard shore.count >= 384, let index = OrderedDetailTiles(shore: shore, width: width, height: height) else { return nil }
        count = shore.count
        tiles = index
    }

    /// 已绑定以本段首顶点为起点的顶点缓冲。true 也包含此视口确实没有图元。
    func draw(visible: CGRect, count expected: Int, device: MTLDevice, encoder: MTLRenderCommandEncoder,
              command: MTLCommandBuffer) -> Bool {
        guard expected == count, !visible.isNull, !visible.isEmpty, let tiles else { return false }
        if !coverage.contains(visible) || coverage.width > visible.width * 2 || coverage.height > visible.height * 2 {
            coverage = .null
            // 额外准备一圈，连续轻移时不需要重新查询或上传。
            let expanded = visible.insetBy(dx: -0.18 * visible.width, dy: -0.18 * visible.height)
            useFullLayer = !tiles.indices(in: expanded, into: &selected) || selected.count >= count
            if useFullLayer {
                coverage = expanded
                return false
            }
            if !selected.isEmpty {
                let length = selected.count * MemoryLayout<UInt32>.stride
                let made = pool.write(device: device, length: length, capacity: (length + 4095) & ~4095) { buffer in
                    selected.withUnsafeBytes { bytes in
                        if let base = bytes.baseAddress { buffer.contents().copyMemory(from: base, byteCount: length) }
                    }
                }
                guard made != nil else { return false }
            }
            coverage = expanded
        }
        guard !useFullLayer else { return false }
        guard !selected.isEmpty else { return true }
        guard let indices = pool.buffer else { return false }
        encoder.drawIndexedPrimitives(type: .triangle, indexCount: selected.count, indexType: .uint32,
                                      indexBuffer: indices, indexBufferOffset: 0)
        pool.recordRead(in: command)
        return true
    }
}
