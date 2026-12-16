import Foundation

struct PanelBackSession: Equatable {
    private enum Phase: Equatable { case pending, active, rejected }

    private static let maxStartX: CGFloat = 44
    private static let verticalCancelMinDY: CGFloat = 24
    private static let verticalCancelSlope: CGFloat = 2
    private static let minRetainedRatio: CGFloat = 0.5
    private static let epsilon: CGFloat = 1e-6

    private let page: String
    private let subpage: String
    private let width: CGFloat
    private let startX: CGFloat
    private var phase: Phase
    private var currentOffset: CGFloat = 0
    private var maxDX: CGFloat = 0

    init(page: String, subpage: String, width: CGFloat, startX: CGFloat, enabled: Bool, reservedEdge: CGFloat = 0) {
        self.page = page
        self.subpage = subpage
        self.width = width
        let validEdge = reservedEdge.isFinite && reservedEdge >= 0 && reservedEdge <= Self.maxStartX + Self.epsilon
        let validStart = startX.isFinite && validEdge && startX >= reservedEdge - Self.epsilon && startX <= Self.maxStartX + Self.epsilon
        self.startX = validStart ? min(max(startX, 0), Self.maxStartX) : startX
        self.phase = enabled && width.isFinite && width > 0 && validStart ? .pending : .rejected
    }

    mutating func update(page: String, subpage: String, width: CGFloat, enabled: Bool, dx: CGFloat, dy: CGFloat) {
        guard phase != .rejected else { return }
        guard matches(page: page, subpage: subpage, width: width, enabled: enabled), dx.isFinite, dy.isFinite else {
            reject()
            return
        }
        if phase == .pending {
            guard dx != 0 || dy != 0 else { return }
            let initial = PanelGestureIntent.backOffset(startX: startX, dx: dx, dy: dy, width: self.width)
            guard initial.isFinite, initial > 0, !Self.isVerticalCancel(dx: dx, dy: dy) else { reject(); return }
            phase = .active
            currentOffset = initial
            maxDX = dx
            return
        }
        guard !Self.isVerticalCancel(dx: dx, dy: dy) else { reject(); return }
        maxDX = max(maxDX, dx)
        let next = PanelGestureIntent.backOffset(startX: startX, dx: dx, dy: 0, width: self.width)
        currentOffset = next.isFinite && next > 0 ? next : 0
    }

    func offset(page: String, subpage: String, width: CGFloat, enabled: Bool) -> CGFloat {
        phase == .active && matches(page: page, subpage: subpage, width: width, enabled: enabled) ? currentOffset : 0
    }

    func commit(page: String, subpage: String, width: CGFloat, enabled: Bool, dx: CGFloat, dy: CGFloat, predictedX: CGFloat) -> Bool {
        guard phase == .active, matches(page: page, subpage: subpage, width: width, enabled: enabled),
              dx.isFinite, dy.isFinite, predictedX.isFinite, !Self.isVerticalCancel(dx: dx, dy: dy),
              dx > Self.epsilon, !(maxDX > Self.epsilon && dx <= maxDX * Self.minRetainedRatio + Self.epsilon) else {
            return false
        }
        return PanelGestureIntent.shouldGoBack(startX: startX, dx: dx, dy: dy, predictedX: predictedX, width: self.width)
    }

    private mutating func reject() {
        phase = .rejected
        currentOffset = 0
    }

    private func matches(page: String, subpage: String, width: CGFloat, enabled: Bool) -> Bool {
        enabled && page == self.page && subpage == self.subpage
            && width.isFinite && width > 0 && abs(width - self.width) <= Self.epsilon
    }

    private static func isVerticalCancel(dx: CGFloat, dy: CGFloat) -> Bool {
        let absDY = abs(dy)
        return absDY > verticalCancelMinDY + epsilon && absDY > abs(dx) * verticalCancelSlope + epsilon
    }
}
