import XCTest
@testable import LieguojiCore
final class FrameStatisticsTests: XCTestCase {
    func testRefreshRateAndOutliers() {
        var stats = FrameStatistics()
        for _ in 0..<200 { stats.record(seconds: 1.0 / 120) }
        XCTAssertEqual(stats.averageMilliseconds, 1000.0 / 120, accuracy: 0.001)
        XCTAssertEqual(stats.onePercentLow, 120, accuracy: 0.001)
        stats.record(seconds: 0.1)
        XCTAssertLessThan(stats.onePercentLow, 30)
    }
    func testRollingOrderAndQuantileBoundaries() {
        var stats = FrameStatistics()
        for index in 1...313 { stats.record(seconds: Double(index) / 1000) }
        XCTAssertEqual(stats.samples, (74...313).map { Double($0) / 1000 })
        XCTAssertEqual(stats.summary().p95MS, 301, accuracy: 0.0001)
        XCTAssertEqual(stats.summary().p99MS, 311, accuracy: 0.0001)
        stats = FrameStatistics()
        [0.049, 0.050, 0.051, .infinity, .nan].forEach { stats.record(seconds: $0) }
        XCTAssertEqual(stats.summary().over50, 1)
    }
    func testBoundedAndInvalidSamples() {
        var stats = FrameStatistics()
        stats.record(seconds: .nan); stats.record(seconds: -1)
        XCTAssertEqual(stats.averageMilliseconds, 0)
        for _ in 0..<300 { stats.record(seconds: 0.01) }
        XCTAssertEqual(stats.samples.count, 240)
    }
}
