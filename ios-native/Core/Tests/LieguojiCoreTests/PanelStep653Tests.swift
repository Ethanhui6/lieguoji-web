import Foundation
import XCTest
@testable import LieguojiCore

final class PanelStep653Tests: XCTestCase {
    private typealias Queue = PanelReadScheduler<String>

    override func tearDown() {
        Session.releaseWorldGlobals()
        UnitKinds.enabled = false
        DeclarationEngine.temper = nil
        DeclarationEngine.pact = nil
        DeclarationEngine.opinionBias = nil
        DeclarationEngine.stance = nil
        ArmyAutonomy.temper = nil
        super.tearDown()
    }

    private func start() throws -> (NativeEngine, EngineService) {
        Session.releaseWorldGlobals()
        let tests = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let resources = tests.deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Resources")
        func read(_ path: String) throws -> Data { try Data(contentsOf: resources.appendingPathComponent(path)) }
        try NativeEngine.loadCatalogs(traits: read("Catalog/traits.json"),
                                      nobleCultures: read("Catalog/noble-cultures.json"),
                                      cultures: read("World/cultures.json"))
        let engine = try NativeEngine(world: Data(contentsOf: tests.appendingPathComponent("Golden/bridge-world.json")))
        engine.enableAppRules()
        let service = EngineService()
        _ = service.adopt(engine)
        return (engine, service)
    }

    func testPartialBatchResumesToTheSameCompletedDay() throws {
        let (engine, service) = try start()
        let day = engine.run.world.day.asInt, tick = engine.run.clock.tick.asInt
        let total = 6
        var checks = 0
        let first = try XCTUnwrap(service.stepState(days: total) {
            checks += 1
            return checks == 2
        })
        XCTAssertEqual(checks, 2)
        XCTAssertEqual(first.day, day + 2)
        XCTAssertEqual(service.currentDay, first.day)
        XCTAssertEqual(engine.run.clock.tick.asInt, tick + 240)
        let full = engine.gameState(includeLabels: false)
        XCTAssertEqual(first.date, full.date)
        XCTAssertEqual(first.owners, full.owners)
        XCTAssertEqual(first.mergeHistory, full.mergeHistory)
        XCTAssertEqual(first.ports, full.ports)
        XCTAssertEqual(first.forts, full.forts)

        let remaining = total - (first.day - day)
        let resumed = try XCTUnwrap(service.stepState(days: remaining) {
            checks += 1
            return false
        })
        XCTAssertEqual(checks, total - 1)
        XCTAssertEqual(resumed.day, day + total)
        XCTAssertEqual(engine.run.clock.tick.asInt, tick + total * 120)
        let snapshot = engine.run.jsonData(reserveCapacity: 1_048_576)
        // Install each world in turn. The global simulation tables have one owner.
        let (control, uninterrupted) = try start()
        let original: (Int) -> GameState? = uninterrupted.stepState(days:)
        let expected = try XCTUnwrap(original(total))
        XCTAssertEqual(expected.day, resumed.day)
        XCTAssertEqual(expected.date, resumed.date)
        XCTAssertEqual(expected.owners, resumed.owners)
        XCTAssertEqual(expected.mergeHistory, resumed.mergeHistory)
        XCTAssertEqual(expected.mergeArchiveThroughDay, resumed.mergeArchiveThroughDay)
        XCTAssertEqual(expected.ports, resumed.ports)
        XCTAssertEqual(expected.forts, resumed.forts)
        XCTAssertEqual(control.run.jsonData(reserveCapacity: 1_048_576), snapshot)
    }

    func testBlockingEventWinsBeforePanelPollAndNoPollAfterLastDay() throws {
        let (engine, service) = try start()
        let r = engine.run, day = r.world.day.asInt
        var checks = 0
        func poll() -> Bool { checks += 1; return true }
        XCTAssertEqual(service.stepState(days: 1, yieldAfterDay: poll)?.day, day + 1)
        XCTAssertEqual(service.stepState(days: 0, yieldAfterDay: poll)?.day, day + 2)
        r.regimes.historicalScenarioId = JS("wudai_936")
        r.regimes.pendingEvent = .null
        let event = JS.object()
        event.id = JS("queued-panel-check")
        event.resolved = JS(false)
        r.regimes.eventQueue = .array([event])
        XCTAssertFalse(HistoricalEvents.hasBlockingPendingEvent(r))
        // Regimes.day promotes the queued decision at the first day boundary.
        XCTAssertEqual(service.stepState(days: 4, yieldAfterDay: poll)?.day, day + 3)
        XCTAssertTrue(HistoricalEvents.hasBlockingPendingEvent(r))
        XCTAssertEqual(r.regimes.pendingEvent.id.asString, event.id.asString)
        XCTAssertEqual(service.stepState(days: 4, yieldAfterDay: poll)?.day, day + 3)
        let advance: (Int) -> Void = engine.advance(days:)
        advance(3)
        XCTAssertEqual(r.world.day.asInt, day + 3)
        service.releaseEngine()
        XCTAssertNil(service.stepState(days: 3, yieldAfterDay: poll))
        XCTAssertEqual(checks, 0)
    }

    private func read(_ queue: Queue, prefetch: Bool) -> Task<Data?, Never> {
        let generation = queue.session
        return Task {
            await queue.read(key: "nation:0", request: "nationInfo", session: generation, prefetch: prefetch) {}
        }
    }

    private func waitForReaders(_ count: Int, in queue: Queue) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while queue.waiterCount != count {
            if ContinuousClock.now > deadline { throw CancellationError() }
            await Task.yield()
        }
    }

    func testOnlyUnclaimedVisibleReadersInterruptLocalPlayback() async throws {
        let queue = Queue()
        defer { queue.invalidate() }
        let (engine, service) = try start()
        let day = engine.run.world.day.asInt
        let warm = read(queue, prefetch: true)
        try await waitForReaders(1, in: queue)
        XCTAssertFalse(queue.hasWaitingVisible)
        func play() -> Int? {
            service.stepState(days: 3) { queue.hasWaitingVisible }?.day
        }
        XCTAssertEqual(play(), day + 3)
        let cancelled = read(queue, prefetch: false)
        try await waitForReaders(2, in: queue)
        XCTAssertTrue(queue.hasWaitingVisible)
        cancelled.cancel()
        let discarded = await cancelled.value
        XCTAssertNil(discarded)
        XCTAssertFalse(queue.hasWaitingVisible)
        XCTAssertEqual(play(), day + 6)

        let visible = read(queue, prefetch: false)
        try await waitForReaders(2, in: queue)
        XCTAssertEqual(play(), day + 7)
        XCTAssertTrue(queue.hasWaitingVisible)
        let claimed = try XCTUnwrap(queue.takeNext(visibleOnly: true))
        XCTAssertFalse(queue.hasWaitingVisible)
        let joined = read(queue, prefetch: false)
        try await waitForReaders(3, in: queue)
        XCTAssertFalse(queue.hasWaitingVisible)
        let reply = try XCTUnwrap(engine.nationInfo(0))
        queue.complete(claimed, value: reply)
        for reader in [warm, visible, joined] {
            let data = await reader.value
            XCTAssertEqual(data, reply)
        }
        XCTAssertNil(queue.takeNext())
        let stale = read(queue, prefetch: false)
        try await waitForReaders(1, in: queue)
        queue.invalidate()
        let rejected = await stale.value
        XCTAssertNil(rejected)
        XCTAssertFalse(queue.hasWaitingVisible)
    }
}
