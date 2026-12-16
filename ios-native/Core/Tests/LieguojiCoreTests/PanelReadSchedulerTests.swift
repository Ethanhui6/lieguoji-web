import Foundation
import XCTest
@testable import LieguojiCore

final class PanelReadSchedulerTests: XCTestCase {
    private typealias Queue = PanelReadScheduler<String>
    private struct RegistrationTimeout: Error {}

    private func wait(_ queue: Queue, _ count: Int) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while queue.waiterCount != count {
            if ContinuousClock.now > deadline {
                queue.invalidate()
                throw RegistrationTimeout()
            }
            await Task.yield()
        }
    }

    private func read(_ key: String, on queue: Queue, prefetch: Bool = false) -> Task<Data?, Never> {
        let session = queue.session
        return Task {
            await PanelReadIntent.$isPrefetch.withValue(prefetch) {
                await queue.read(key: key, request: key, session: session) {}
            }
        }
    }

    func testPromoteSharedReadAndCancelOnlyOneSubscriber() async throws {
        let queue = Queue()
        let first = read("nation", on: queue, prefetch: true)
        try await wait(queue, 1)
        XCTAssertNil(queue.takeNext(visibleOnly: true))
        let visible = read("nation", on: queue)
        try await wait(queue, 2)
        let job = try XCTUnwrap(queue.takeNext(visibleOnly: true))
        XCTAssertEqual(job.key, "nation")
        first.cancel()
        let canceled = await first.value
        XCTAssertNil(canceled)
        let joined = read("nation", on: queue)
        try await wait(queue, 2)
        XCTAssertNil(queue.takeNext())
        let reply = Data("today".utf8)
        queue.complete(job, value: reply)
        let a = await visible.value, b = await joined.value
        XCTAssertEqual(a, reply)
        XCTAssertEqual(b, reply)
        XCTAssertEqual(queue.waiterCount, 0)
    }

    func testVisibleJobsPrecedePrefetchAndCancelledWorkIsNotRun() async throws {
        let queue = Queue()
        let unseen = read("old-province", on: queue, prefetch: true)
        try await wait(queue, 1)
        let warm = read("finance", on: queue, prefetch: true)
        try await wait(queue, 2)
        let visible = read("province", on: queue)
        try await wait(queue, 3)
        let other = read("diplomacy", on: queue)
        try await wait(queue, 4)
        unseen.cancel()
        let removed = await unseen.value
        XCTAssertNil(removed)
        for (expected, task) in [("province", visible), ("diplomacy", other), ("finance", warm)] {
            if expected == "finance" { XCTAssertNil(queue.takeNext(visibleOnly: true)) }
            let job = try XCTUnwrap(queue.takeNext())
            XCTAssertEqual(job.request, expected)
            queue.complete(job, value: Data(expected.utf8))
            let received = await task.value
            XCTAssertEqual(received, Data(expected.utf8))
        }
        XCTAssertNil(queue.takeNext())
    }

    func testWorldReplacementRejectsLateRegistrationAndCompletion() async throws {
        let queue = Queue()
        let oldSession = queue.session
        let old = read("same-key", on: queue)
        try await wait(queue, 1)
        let abandoned = try XCTUnwrap(queue.takeNext())
        let cold = read("never-started", on: queue)
        try await wait(queue, 2)
        queue.invalidate()
        let a = await old.value, b = await cold.value
        XCTAssertNil(a)
        XCTAssertNil(b)
        let stale = await queue.read(key: "stale", request: "old world", session: oldSession) {
            XCTFail("A different world's request reached the engine")
        }
        XCTAssertNil(stale)
        let fresh = read("same-key", on: queue)
        try await wait(queue, 1)
        let job = try XCTUnwrap(queue.takeNext())
        queue.complete(abandoned, value: Data("old".utf8))
        XCTAssertEqual(queue.waiterCount, 1)
        queue.complete(job, value: Data("new".utf8))
        let value = await fresh.value
        XCTAssertEqual(value, Data("new".utf8))
    }

    func testUnclaimedReadUsesCacheEpochFollowingAcceptedStep() async throws {
        let cache = EngineReadCache()
        let queue = Queue()
        let key = "nation"
        let before = cache.currentEpoch
        XCTAssertEqual(cache.probe(key), .miss)
        let task = read(key, on: queue)
        try await wait(queue, 1)
        cache.invalidate()
        XCTAssertFalse(cache.store(key, data: Data("yesterday".utf8), expectedEpoch: before))
        let job = try XCTUnwrap(queue.takeNext())
        let bytes = Data("today".utf8)
        XCTAssertTrue(cache.store(key, data: bytes, expectedEpoch: cache.currentEpoch))
        queue.complete(job, value: bytes)
        let result = await task.value
        XCTAssertEqual(result, bytes)
        XCTAssertEqual(cache.probe(key), .hit(bytes))
        cache.setEnabled(false)
        XCTAssertEqual(cache.probe(key), .disabled)
        cache.setEnabled(true)
        XCTAssertEqual(cache.probe(key), .miss)
    }

    func testCancellationRacingRegistrationAndInvalidationLeavesNoWaiters() async {
        let queue = Queue()
        for round in 0..<32 {
            let tasks = (0..<32).map { read("k-\($0 % 4)", on: queue, prefetch: $0.isMultiple(of: 2)) }
            if round.isMultiple(of: 2) { await Task.yield() }
            for i in tasks.indices where i.isMultiple(of: 3) { tasks[i].cancel() }
            queue.invalidate()
            for task in tasks {
                let value = await task.value
                XCTAssertNil(value)
            }
            XCTAssertEqual(queue.waiterCount, 0)
            XCTAssertNil(queue.takeNext())
        }
    }
}
