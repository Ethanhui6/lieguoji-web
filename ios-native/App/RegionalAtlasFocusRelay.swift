import Foundation

/// 地理细图与势力缩略图共用的投影空间视角快照（坐标位于 `RegionalProjection` 归一化平面：`x ∈ [0, aspect]`、`y ∈ [0, 1]`）。
struct RegionalAtlasCameraFocus: Equatable, Sendable {
    /// 当前视口正中央对应的投影坐标 `(qx, qy)`。
    var point: CGPoint
    /// 投影纵轴 `1.0` 单位当前占用的屏幕点数（`scale`）。
    var pixelsPerUnit: CGFloat
    /// 区域投影长宽比（`width / height`）。
    var aspect: CGFloat
    /// 外部视图主动回写焦点时递增的令牌，避免被动上报形成循环更新。
    var syncToken: UInt64 = 0
}

/// The political preview only reads the camera on a mode switch. Keeping
/// local samples out of the parent view's state avoids rebuilding its sheets
/// and preview tree on every pinch. External requests still use SwiftUI State.
final class RegionalAtlasFocusRelay {
    private(set) var latest: RegionalAtlasCameraFocus?

    func record(_ focus: RegionalAtlasCameraFocus) {
        guard focus.syncToken >= (latest?.syncToken ?? 0),
              focus.pixelsPerUnit.isFinite, focus.pixelsPerUnit > 0,
              focus.aspect.isFinite, focus.aspect > 0,
              focus.point.x.isFinite, focus.point.y.isFinite else { return }
        latest = focus
    }
}

/// A drag simultaneous with a pinch keeps reporting translation from its
/// original touch. Rebase the remaining finger once instead of applying the
/// entire old drag again to the new, already zoomed camera.
struct AtlasDragBaseline {
    private var origin: CGSize? = .zero
    mutating func beginPinch() { origin = nil }
    mutating func adjusted(_ value: CGSize) -> CGSize {
        guard value.width.isFinite, value.height.isFinite else { return .zero }
        guard let origin else { self.origin = value; return .zero }
        return CGSize(width: value.width - origin.width, height: value.height - origin.height)
    }
}
