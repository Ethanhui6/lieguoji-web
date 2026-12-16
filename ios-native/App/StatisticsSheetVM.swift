import Foundation
#if canImport(SwiftUI)
import Observation

/// 仅持有统计榜单当前发布键，供界面按需观测。
@Observable
@MainActor final class StatisticsSheetVM {
    private(set) var published: StatisticsRead.Publication? = nil
    init() {}
}
#else
@MainActor final class StatisticsSheetVM {
    private(set) var published: StatisticsRead.Publication? = nil
    init() {}
}
#endif

extension StatisticsSheetVM {
    /// 仅当发布键变化时写入，避免重复发布引发无谓刷新。
    @discardableResult
    func publish(_ key: StatisticsRead.Publication) -> Bool {
        guard published != key else { return false }
        published = key
        return true
    }
}
