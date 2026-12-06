import Foundation

/// v20.0.0（M1-05）引擎核心纯数据指令与快照边界契约：
/// 将 `LieguojiCore` 与上层 UI（SwiftUI / 未来跨端或 Dart FFI 壳层）及远程计算服之间的交互收紧为
/// 强类型、可序列化、零平台依赖的值对象协议（`EngineCommand` / `EngineSnapshot`）。
public enum EngineCommand: Codable, Equatable, Sendable {
    case health
    case worldInfo
    case step(days: Int, slim: Bool = false, binary: Bool = false)
    case state(slim: Bool = false, binary: Bool = false)
    case orderArmy(armyId: String, provinceIndex: Int, retreat: Bool = false)
    case fleetOrder(fleetId: String, provinceIndex: Int?)
    case declareWar(attacker: Int, defender: Int)
    case makePeace(nationA: Int, nationB: Int)
    case queryProvince(index: Int)
    case queryNation(index: Int)
    case queryDiplomacy(index: Int)
    case queryChronicle(category: String)
    case resolveHistoricalEvent(eventId: String, choiceIndex: Int)
    case loadExternalEvents(packJSON: String)
    case loadExternalScenarios(packJSON: String)
    case validateEventsCatalog
    case searchEncyclopedia(query: String, kind: String? = nil, limit: Int = 30)
    case raw(call: String, argsJSON: String)
}

/// 引擎对外只读快照（纯值对象，不含任何 `JS` 或 UI 引用，可直接跨线程 / 跨进程 / C-ABI 传递）。
public struct EngineSnapshot: Sendable {
    public let ok: Bool
    public let reason: String
    public let worldId: String
    public let day: Int
    public let state: GameState?
    public let rawPayload: Data?
    public let text: String?

    public init(
        ok: Bool,
        reason: String = "",
        worldId: String = "",
        day: Int = 0,
        state: GameState? = nil,
        rawPayload: Data? = nil,
        text: String? = nil
    ) {
        self.ok = ok
        self.reason = reason
        self.worldId = worldId
        self.day = day
        self.state = state
        self.rawPayload = rawPayload
        self.text = text
    }

    public func encodedJSON() -> Data? {
        if let state { return try? JSONEncoder().encode(state) }
        return rawPayload
    }

    public func encodedBinary() -> Data? {
        if let state { return BinaryStateWire.encode(state) }
        return rawPayload
    }
}

/// 纯 JSON 字节流边界回包（供未来 FFI / C-ABI / HTTP 网关无侵入直连）。
public struct EngineBoundaryEnvelope: Codable, Equatable, Sendable {
    public let ok: Bool
    public let reason: String
    public let worldId: String
    public let day: Int
    public let text: String?
    public let state: GameState?
    public let payloadBase64: String?

    public init(from snapshot: EngineSnapshot) {
        self.ok = snapshot.ok
        self.reason = snapshot.reason
        self.worldId = snapshot.worldId
        self.day = snapshot.day
        self.text = snapshot.text
        self.state = snapshot.state
        self.payloadBase64 = snapshot.state == nil ? snapshot.rawPayload?.base64EncodedString() : nil
    }
}

public extension EngineService {
    /// 获取当前世界的强类型纯值快照（零 JSON 编解码往返）。
    func snapshot(includeLabels: Bool = false, slim: Bool = false) -> EngineSnapshot {
        guard let e = engine else {
            return EngineSnapshot(ok: false, reason: "世界尚未载入。")
        }
        let gs = e.gameState(includeLabels: includeLabels, slim: slim)
        return EngineSnapshot(
            ok: true,
            reason: "",
            worldId: currentWorldId,
            day: gs.day,
            state: gs
        )
    }

    /// 强类型指令分发入口：本地 SwiftUI 壳层与远程计算服共用同一语义边界。
    func dispatch(_ command: EngineCommand) -> EngineSnapshot {
        func mapReply(_ reply: Reply, decodeGameState: Bool = false, isBinary: Bool = false) -> EngineSnapshot {
            var gs: GameState? = nil
            if decodeGameState, reply.ok, let d = reply.data, !isBinary {
                gs = try? JSONDecoder().decode(GameState.self, from: d)
            }
            return EngineSnapshot(
                ok: reply.ok,
                reason: reply.reason,
                worldId: currentWorldId,
                day: currentDay,
                state: gs,
                rawPayload: reply.data,
                text: reply.text
            )
        }

        switch command {
        case .health:
            return mapReply(handle("health", [:]))
        case .worldInfo:
            return mapReply(handle("worldInfo", [:]))
        case let .step(days, slim, binary):
            guard let e = engine else {
                return EngineSnapshot(ok: false, reason: "世界尚未载入。")
            }
            let clamped = max(1, min(365, days))
            e.advance(days: clamped)
            if !binary && !slim {
                let gs = e.gameState(includeLabels: false, slim: false)
                return EngineSnapshot(ok: true, worldId: currentWorldId, day: gs.day, state: gs)
            }
            let reply = handle("state", ["slim": slim, "binary": binary])
            return mapReply(reply, decodeGameState: !binary, isBinary: binary)
        case let .state(slim, binary):
            guard let e = engine else {
                return EngineSnapshot(ok: false, reason: "世界尚未载入。")
            }
            if !binary && !slim {
                let gs = e.gameState(includeLabels: true, slim: false)
                return EngineSnapshot(ok: true, worldId: currentWorldId, day: gs.day, state: gs)
            }
            let reply = handle("state", ["slim": slim, "binary": binary])
            return mapReply(reply, decodeGameState: !binary, isBinary: binary)
        case let .orderArmy(armyId, provinceIndex, retreat):
            let call = retreat ? "retreat" : "order"
            let reply = handle(call, ["armyId": armyId, "province": provinceIndex, "withoutState": true])
            return EngineSnapshot(
                ok: reply.ok,
                reason: reply.reason,
                worldId: currentWorldId,
                day: currentDay,
                state: reply.ok ? engine?.gameState(includeLabels: false, slim: false) : nil
            )
        case let .fleetOrder(fleetId, provinceIndex):
            var args: [String: Any] = ["id": fleetId, "withoutState": true]
            if let p = provinceIndex { args["province"] = p }
            let reply = handle("fleetOrder", args)
            return EngineSnapshot(
                ok: reply.ok,
                reason: reply.reason,
                worldId: currentWorldId,
                day: currentDay,
                state: reply.ok ? engine?.gameState(includeLabels: false, slim: false) : nil
            )
        case let .declareWar(attacker, defender):
            let reply = handle("politics", ["declare": true, "a": attacker, "b": defender, "withoutState": true])
            return EngineSnapshot(
                ok: reply.ok,
                reason: reply.reason,
                worldId: currentWorldId,
                day: currentDay,
                state: reply.ok ? engine?.gameState(includeLabels: false, slim: false) : nil
            )
        case let .makePeace(nationA, nationB):
            let reply = handle("politics", ["declare": false, "a": nationA, "b": nationB, "withoutState": true])
            return EngineSnapshot(
                ok: reply.ok,
                reason: reply.reason,
                worldId: currentWorldId,
                day: currentDay,
                state: reply.ok ? engine?.gameState(includeLabels: false, slim: false) : nil
            )
        case let .queryProvince(index):
            return mapReply(handle("province", ["index": index]))
        case let .queryNation(index):
            return mapReply(handle("nationInfo", ["index": index]))
        case let .queryDiplomacy(index):
            return mapReply(handle("diplomacyInfo", ["index": index]))
        case let .queryChronicle(category):
            return mapReply(handle("chronicle", ["category": category]))
        case let .resolveHistoricalEvent(eventId, choiceIndex):
            let reply = handle("resolveHistoricalEvent", ["eventId": eventId, "choiceIndex": choiceIndex, "withoutState": true])
            return EngineSnapshot(
                ok: reply.ok,
                reason: reply.reason,
                worldId: currentWorldId,
                day: currentDay,
                state: reply.ok ? engine?.gameState(includeLabels: false, slim: false) : nil
            )
        case let .loadExternalEvents(packJSON):
            return mapReply(handle("loadExternalEvents", [:], payload: Data(packJSON.utf8)))
        case let .loadExternalScenarios(packJSON):
            return mapReply(handle("loadExternalScenarios", [:], payload: Data(packJSON.utf8)))
        case .validateEventsCatalog:
            return mapReply(handle("validateEventsCatalog", [:]))
        case let .searchEncyclopedia(query, kind, limit):
            var args: [String: Any] = ["query": query, "limit": limit]
            if let kind { args["kind"] = kind }
            return mapReply(handle("searchEncyclopedia", args))
        case let .raw(call, argsJSON):
            let parsed = (try? JSONSerialization.jsonObject(with: Data(argsJSON.utf8))) as? [String: Any] ?? [:]
            return mapReply(handle(call, parsed))
        }
    }

    /// 纯字节进出边界（输入 `EngineCommand` JSON，输出 `EngineBoundaryEnvelope` JSON），
    /// 供未来多端 / Dart FFI / 独立进程无缝接入。
    func dispatchJSON(_ commandJSON: Data) -> Data {
        guard let cmd = try? JSONDecoder().decode(EngineCommand.self, from: commandJSON) else {
            let bad = EngineBoundaryEnvelope(from: EngineSnapshot(ok: false, reason: "无法解析 EngineCommand JSON。"))
            return (try? JSONEncoder().encode(bad)) ?? Data("{\"ok\":false}".utf8)
        }
        let env = EngineBoundaryEnvelope(from: dispatch(cmd))
        return (try? JSONEncoder().encode(env)) ?? Data("{\"ok\":false}".utf8)
    }
}
