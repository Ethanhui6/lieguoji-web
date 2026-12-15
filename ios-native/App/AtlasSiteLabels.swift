import Foundation

/// 区域舆图都城与据点铭牌的纯几何避让排版器。
///
/// 保持原四向（右、左、上、下）优先，四向均不可用时再依次尝试四个紧贴点位的斜向候选
/// （右上、左上、右下、左下）。返回不含外扩边距的文字原始矩形；判定越界与遮挡时统一使用
/// 水平 2pt、垂直 1pt 的外扩矩形。
enum AtlasSiteLabels {
    // Return the text frame. The extra 2 × 1 inset belongs to its paper background.
    static func placement(at dot: CGPoint, extent: CGSize, in viewport: CGRect, occupied: [CGRect], selected: Bool = false) -> CGRect? {
        let w = extent.width, h = extent.height
        guard dot.x.isFinite, dot.y.isFinite, w.isFinite, h.isFinite, w > 0, h > 0,
              viewport.size.width >= w + 4, viewport.size.height >= h + 2,
              !viewport.isInfinite, !viewport.isNull,
              viewport.minX.isFinite, viewport.maxX.isFinite,
              viewport.minY.isFinite, viewport.maxY.isFinite else { return nil }

        // Preserve right, left, above and below first. Only crowded labels
        // need the four diagonals. Keep a gap even between two paper edges.
        for i in 0..<8 {
            let dx: CGFloat, dy: CGFloat
            switch i {
            case 0: (dx, dy) = (6, -h / 2)
            case 1: (dx, dy) = (-w - 6, -h / 2)
            case 2: (dx, dy) = (-w / 2, -h - 6)
            case 3: (dx, dy) = (-w / 2, 6)
            case 4: (dx, dy) = (6, -h - 5)
            case 5: (dx, dy) = (-w - 6, -h - 5)
            case 6: (dx, dy) = (6, 5)
            default: (dx, dy) = (-w - 6, 5)
            }
            // The selected ring is wider than a normal dot. Preserve it
            // without making labels on neighbouring towns float farther away.
            let extra: CGFloat = selected ? 5 : 0
            let x = dot.x + dx + ((i == 2 || i == 3) ? 0 : (dx < 0 ? -extra : extra))
            let y = dot.y + dy + (i < 2 ? 0 : (dy < 0 ? -extra : extra))
            let text = CGRect(x: x, y: y, width: w, height: h)
            let pad = text.insetBy(dx: -2, dy: -1)
            guard pad.minX.isFinite, pad.maxX.isFinite, pad.minY.isFinite, pad.maxY.isFinite,
                  viewport.contains(pad) else { continue }
            let overlaps = occupied.contains { box in
                guard box.size.width > 0, box.size.height > 0, !box.isNull else { return false }
                return box.minX <= pad.maxX && box.maxX >= pad.minX
                    && box.minY <= pad.maxY && box.maxY >= pad.minY
            }
            if !overlaps { return text }
        }
        return nil
    }
}
