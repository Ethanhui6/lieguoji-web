import Foundation

/// 纯 Swift 交互取图协调状态机（主线程独占，无线程、无共享状态、无 UI/Metal 依赖）。
/// 边界：仅管理单在途取图、请求合并、代次作废与最多一次空帧补画；不取图、不渲染、不阻塞。
struct InteractiveRenderPacer: Sendable {
    struct Ticket: Equatable, Sendable {
        fileprivate let ownerID: UUID
        fileprivate let id: UInt64
        fileprivate let generation: UInt64
    }

    enum Action: Equatable, Sendable { case draw, retry, discard }

    private let ownerID: UUID
    private var generation: UInt64 = 0
    private var nextTicketID: UInt64 = 0
    private var activeTicket: Ticket?
    // A finger can land after an ordinary map update started acquiring.
    // Timing belongs to this wait, never to the ticket echoed by the worker.
    private var gestureStart: Double?
    private var hasPendingRequest = false
    private var consecutiveEmptyCount = 0

    var isAcquiring: Bool { activeTicket != nil }
    init() { ownerID = UUID() }

    /// Absorb redraws before UIKit schedules another draw(in:). Never create a
    /// ticket here. A retry is the last chance to present an idle gesture, so
    /// leave new input on that path with UIKit even if this attempt fails.
    mutating func joinCurrentFrame() -> Bool {
        guard let activeTicket, activeTicket.generation == generation,
              consecutiveEmptyCount == 0 else { return false }
        hasPendingRequest = true
        return true
    }

    /// 无在途任务时签发新票；已有在途任务时记录合并并返回 nil，始终最多单个进行中的取图。
    mutating func request(interactiveAt now: Double? = nil) -> Ticket? {
        if activeTicket != nil {
            hasPendingRequest = true
            return nil
        }
        nextTicketID &+= 1
        let ticket = Ticket(ownerID: ownerID, id: nextTicketID, generation: generation)
        gestureStart = now?.isFinite == true ? now : nil
        activeTicket = ticket
        hasPendingRequest = false
        return ticket
    }

    /// Only a changed camera pose counts. Ordinary view invalidations and
    /// coalesced refreshes must not promote an idle ticket on their own.
    mutating func notePendingGesture(at time: Double) {
        guard gestureStart == nil, time.isFinite, activeTicket?.generation == generation else { return }
        gestureStart = time
    }

    mutating func clearGestureWait() { gestureStart = nil }

    /// 主线程尚未收到取图结果时，已完成帧的统计看不到这段等待。
    /// 合并手势不重置起点，换局或回调完成后立刻失效。
    func delayingGesture(at now: Double) -> Bool {
        guard activeTicket?.generation == generation else { return false }
        return Self.delayingGesture(since: gestureStart, at: now)
    }

    static func delayingGesture(since start: Double?, at now: Double) -> Bool {
        guard let start, start.isFinite, now.isFinite else { return false }
        return now - start >= 0.075
    }

    /// 冻结、换局或画布变化时作废待回任务与此前合并；不抢占在途任务，也不提前释放 isAcquiring。
    mutating func invalidate() {
        generation &+= 1
        gestureStart = nil
        hasPendingRequest = false
        consecutiveEmptyCount = 0
    }

    /// 结算取图结果：无关旧票或重复回调直接丢弃且不改状态；隐身丢弃含合并的全部请求；
    /// 已作废仅在作废后另有合并且可见时 .retry；有效可用则 .draw 并吸收合并；连续第二次空结果停止。
    /// 返回 .retry 时不会自动持有新任务，由调用方下一次异步 request() 发起。
    mutating func finish(_ ticket: Ticket, available: Bool, visible: Bool) -> Action {
        guard activeTicket == ticket else { return .discard }
        let hadPendingRequest = hasPendingRequest
        activeTicket = nil
        gestureStart = nil
        hasPendingRequest = false
        guard visible else {
            consecutiveEmptyCount = 0
            return .discard
        }
        if ticket.generation != generation {
            return hadPendingRequest ? .retry : .discard
        }
        if available {
            consecutiveEmptyCount = 0
            return .draw
        }
        guard consecutiveEmptyCount == 0 else {
            // 本轮已用完一次补画，下一次外部输入获得独立的预算。
            consecutiveEmptyCount = 0
            return .discard
        }
        consecutiveEmptyCount = 1
        return .retry
    }
}
