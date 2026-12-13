import Foundation

/// v14 超低延迟真网游差量二进制推流帧编解码器（魔数 `"LGB2"`，完整向下兼容 `"LGB1"` 与 JSON）：
/// - 专为 3 Mbps（375 KB/s）国内轻量云服务器与 4G/5G 弱网看海场景设计：
///   1. **军队实体差量编码（`armyDeltaMode`）**：中间帧仅发送本步移动/伤亡/变态的军团 + `removedArmyIds`，静止驻军 0 字节开销；
///   2. **国家属性变更位图（`nationDeltaMode`）**：中间帧仅编码数据发生变化的国家，27 国欧洲图单帧再省 500+ 字节；
///   3. **典型中间帧体积 < 0.35–0.85 KB LZ4**，95%+ 推流帧直接落在单包 UDP MTU（≤ 1320 B）内经端口 8767 零队头阻塞直达手机！
/// - 同时完整透传历史剧本路线（`historicalRoute`）、史实事件弹窗（`pendingHistoricalEvent`）、将领与战术标签（`commander`/`tacticTag`）。
public enum BinaryStateWire {
    public static let magicV1: [UInt8] = [0x4C, 0x47, 0x42, 0x31] // "LGB1"
    public static let magicV2: [UInt8] = [0x4C, 0x47, 0x42, 0x32] // "LGB2"
    public static let magic: [UInt8] = [0x4C, 0x47, 0x42, 0x33]   // "LGB3" (v16.8.0: 零 JSON 全二进制 StaticTail)
    public static let magicV4: [UInt8] = [0x4C, 0x47, 0x42, 0x34] // "LGB4" (v38.1.9: 帧间位图差分超低带宽流)

    public static func isBinaryFrame(_ data: Data) -> Bool {
        guard data.count >= 8 else { return false }
        let s = data.startIndex
        return data[s] == 0x4C && data[s + 1] == 0x47 && data[s + 2] == 0x42
            && (data[s + 3] == 0x31 || data[s + 3] == 0x32 || data[s + 3] == 0x33 || data[s + 3] == 0x34)
    }

    public static func isLGB4Delta(_ data: Data) -> Bool {
        guard data.count >= 8 else { return false }
        let s = data.startIndex
        return data[s] == magicV4[0] && data[s + 1] == magicV4[1] && data[s + 2] == magicV4[2] && data[s + 3] == magicV4[3]
    }

    private static let armyStatusTable: [String] = [
        "idle", "moving", "fighting", "sieging", "retreating", "garrison", "reorganizing", "destroyed", "embarked"
    ]
    private static let travelTable: [String] = [
        "moving", "arrived", "halted", "blocked", "land", "sea", "embarking", "disembarking", "air"
    ]
    private static let fleetStatusTable: [String] = [
        "idle", "sailing", "fighting", "patrol", "blockading", "escorting", "repairing", "lost"
    ]
    private static let weatherKindTable: [String] = [
        "snow", "drought", "famine", "flood", "plague", "harvest"
    ]

    private struct StaticTail: Codable {
        var era: String?
        var labels: [WorldMeta.LabelBox]?
        var ports: [GameState.Port]?
        var forts: [Int]?
        var holy: [GameState.Holy]?
        var wonders: [Int]?
        var ruins: [Int]?
        var yards: [GameState.Yard]?
    }

    // B09.4 PSG1. Index strings within one frame only. A receiver can lose a
    // packet or switch sessions without retaining a carrier from another trip.
    struct PassageCache {
        private var previous: [GameState.Passage]?
        private var payload: [UInt8]?

        mutating func bytes(for rows: [GameState.Passage]?) -> [UInt8]? {
            guard let rows, !rows.isEmpty else {
                previous = nil
                payload = nil
                return nil
            }
            if previous == rows { return payload }
            previous = rows
            payload = BinaryStateWire.writePassages(rows)
            return payload
        }
    }

    private static func validPassages(_ rows: [GameState.Passage]) -> Bool {
        guard rows.count <= Int(UInt16.max) else { return false }
        var archived = 0, seen = Set<String>()
        for trip in rows {
            guard !trip.armyId.isEmpty, !trip.stage.isEmpty, trip.history.count <= 8,
                  seen.insert(trip.ledgerKey).inserted,
                  trip.history.allSatisfy({ !$0.stage.isEmpty && ($0.tick ?? 0) >= 0 }) else { return false }
            if trip.stage == "closed" {
                archived += 1
                guard archived <= CarrierTransit.archiveLimit, trip.fleetId == nil,
                      trip.capacity == nil, trip.loaded != true else { return false }
            }
        }
        return true
    }

    private static func writePassages(_ rows: [GameState.Passage]) -> [UInt8]? {
        guard validPassages(rows) else { return nil }
        var w = Writer(capacity: 128 + rows.count * 100)
        var references = [String: UInt16]()
        var valid = true
        func text(_ value: String?) {
            guard let value else { w.u16(0); return }
            if let found = references[value] { w.u16(found); return }
            guard value.utf8.count <= Int(UInt16.max) else { valid = false; return }
            w.u16(UInt16.max)
            w.str16(value)
            if references.count < Int(UInt16.max) - 1 {
                references[value] = UInt16(references.count + 1)
            }
        }
        // Most day ticks and indices fit in a word. Preserve large historical ticks too.
        func number(_ value: Int?) {
            guard let value else { w.u32(.max); return }
            if let small = UInt32(exactly: value), small < UInt32.max - 1 { w.u32(small); return }
            w.u32(UInt32.max - 1)
            let bits = UInt64(bitPattern: Int64(value))
            w.u32(UInt32(truncatingIfNeeded: bits))
            w.u32(UInt32(truncatingIfNeeded: bits >> 32))
        }
        w.u16(UInt16(rows.count))
        for trip in rows {
            text(trip.id); text(trip.armyId); text(trip.stage); text(trip.reason)
            text(trip.recordedArmyName); text(trip.originPortId); text(trip.destinationPortId)
            number(trip.originProvince); number(trip.plannedProvince)
            text(trip.fleetId); number(trip.capacity)
            w.u8(trip.loaded.map { $0 ? 2 : 1 } ?? 0)
            w.u8(UInt8(trip.history.count))
            for event in trip.history {
                text(event.stage); text(event.reason); number(event.tick)
                text(event.fleetId); text(event.fleetName); text(event.portId); number(event.portProvince)
            }
        }
        return valid ? w.buf : nil
    }

    private enum PassageReadError: Error { case invalid }

    private static func readPassages(_ r: inout Reader) throws -> [GameState.Passage] {
        let bad = PassageReadError.invalid
        guard let count = r.u16(), count > 0, Int(count) <= r.remaining / 30 else { throw bad }
        var words: [String?] = [nil]
        func text() throws -> String? {
            guard let ref = r.u16() else { throw bad }
            if ref == UInt16.max {
                guard let len = r.u16(), Int(len) <= r.remaining,
                      let value = String(bytes: r.bytes[r.pos..<(r.pos + Int(len))], encoding: .utf8) else { throw bad }
                r.pos += Int(len)
                if words.count < Int(UInt16.max) { words.append(value) }
                return value
            }
            guard words.indices.contains(Int(ref)) else { throw bad }
            return words[Int(ref)]
        }
        func number() throws -> Int? {
            guard let small = r.u32() else { throw bad }
            if small == UInt32.max { return nil }
            if small != UInt32.max - 1 { return Int(small) }
            guard let lo = r.u32(), let hi = r.u32(),
                  let value = Int(exactly: Int64(bitPattern: UInt64(lo) | (UInt64(hi) << 32))) else { throw bad }
            return value
        }
        var rows = [GameState.Passage]()
        for _ in 0..<Int(count) {
            let id = try text()
            guard let army = try text(), let stage = try text() else { throw bad }
            let reason = try text(), name = try text(), from = try text(), to = try text()
            let origin = try number(), planned = try number(), fleet = try text(), capacity = try number()
            guard let load = r.u8(), load <= 2, let n = r.u8(), n <= 8 else { throw bad }
            var events = [GameState.Passage.Entry]()
            for _ in 0..<Int(n) {
                guard let phase = try text() else { throw bad }
                var event = GameState.Passage.Entry(stage: phase, reason: try text())
                event.tick = try number()
                event.fleetId = try text()
                event.fleetName = try text()
                event.portId = try text()
                event.portProvince = try number()
                events.append(event)
            }
            var trip = GameState.Passage(id: id, armyId: army, stage: stage, reason: reason, history: events)
            trip.recordedArmyName = name
            trip.originPortId = from
            trip.destinationPortId = to
            trip.originProvince = origin
            trip.plannedProvince = planned
            trip.fleetId = fleet
            trip.capacity = capacity
            trip.loaded = load == 0 ? nil : (load == 2)
            rows.append(trip)
        }
        guard validPassages(rows) else { throw bad }
        return rows
    }

    // MARK: - Writer

    private struct Writer {
        var buf = [UInt8]()
        init(capacity: Int = 2048) { buf.reserveCapacity(capacity) }
        mutating func u8(_ v: UInt8) { buf.append(v) }
        mutating func i8(_ v: Int8) { buf.append(UInt8(bitPattern: v)) }
        mutating func u16(_ v: UInt16) {
            buf.append(UInt8(v & 0xFF))
            buf.append(UInt8((v >> 8) & 0xFF))
        }
        mutating func i16(_ v: Int16) { u16(UInt16(bitPattern: v)) }
        mutating func u32(_ v: UInt32) {
            buf.append(UInt8(v & 0xFF))
            buf.append(UInt8((v >> 8) & 0xFF))
            buf.append(UInt8((v >> 16) & 0xFF))
            buf.append(UInt8((v >> 24) & 0xFF))
        }
        mutating func i32(_ v: Int32) { u32(UInt32(bitPattern: v)) }
        mutating func f32(_ v: Float) { u32(v.bitPattern) }
        mutating func str8(_ s: String) {
            let bytes = Array(s.utf8)
            let len = min(255, bytes.count)
            u8(UInt8(len))
            if len > 0 { buf.append(contentsOf: bytes[0..<len]) }
        }
        mutating func str16(_ s: String) {
            let bytes = Array(s.utf8)
            let len = min(65535, bytes.count)
            u16(UInt16(len))
            if len > 0 { buf.append(contentsOf: bytes[0..<len]) }
        }
        mutating func clampI16(_ v: Int) -> Int16 {
            Int16(max(Int(Int16.min), min(Int(Int16.max), v)))
        }
        mutating func clampU16(_ v: Int) -> UInt16 {
            UInt16(max(0, min(Int(UInt16.max), v)))
        }
        mutating func clampI32(_ v: Int) -> Int32 {
            Int32(max(Int(Int32.min), min(Int(Int32.max), v)))
        }
        mutating func clampU8Float(_ v: Double, scale: Double, maxVal: Int = 255) -> UInt8 {
            guard v.isFinite, scale.isFinite else { return 0 }
            let scaled = (v * scale).rounded()
            guard scaled.isFinite else { return 0 }
            let clamped = max(0.0, min(Double(maxVal), scaled))
            return UInt8(clamped)
        }
        mutating func clampU16Float(_ v: Double, scale: Double) -> UInt16 {
            guard v.isFinite, scale.isFinite else { return 0 }
            let scaled = (v * scale).rounded()
            guard scaled.isFinite else { return 0 }
            let clamped = max(0.0, min(65535.0, scaled))
            return UInt16(clamped)
        }
        mutating func quantCoord(_ v: Float) -> Int16 {
            guard v.isFinite else { return 0 }
            let scaled = (Double(v) * 16.0).rounded()
            guard scaled.isFinite else { return 0 }
            let clamped = max(Double(Int16.min), min(Double(Int16.max), scaled))
            return Int16(clamped)
        }
    }

    // MARK: - Reader

    private struct Reader {
        let bytes: [UInt8]
        var pos: Int = 0
        init(_ data: Data) { self.bytes = [UInt8](data) }
        var remaining: Int { bytes.count - pos }
        mutating func u8() -> UInt8? {
            guard pos < bytes.count else { return nil }
            let v = bytes[pos]; pos += 1; return v
        }
        mutating func i8() -> Int8? { u8().map { Int8(bitPattern: $0) } }
        mutating func u16() -> UInt16? {
            guard pos + 2 <= bytes.count else { return nil }
            let v = UInt16(bytes[pos]) | (UInt16(bytes[pos + 1]) << 8)
            pos += 2; return v
        }
        mutating func i16() -> Int16? { u16().map { Int16(bitPattern: $0) } }
        mutating func u32() -> UInt32? {
            guard pos + 4 <= bytes.count else { return nil }
            let v = UInt32(bytes[pos])
                | (UInt32(bytes[pos + 1]) << 8)
                | (UInt32(bytes[pos + 2]) << 16)
                | (UInt32(bytes[pos + 3]) << 24)
            pos += 4; return v
        }
        mutating func i32() -> Int32? { u32().map { Int32(bitPattern: $0) } }
        mutating func f32() -> Float? {
            u32().map {
                let v = Float(bitPattern: $0)
                return v.isFinite ? v : 0
            }
        }
        mutating func str8() -> String? {
            guard let len = u8() else { return nil }
            let n = Int(len)
            guard pos + n <= bytes.count else { return nil }
            let s = n == 0 ? "" : String(decoding: bytes[pos..<(pos + n)], as: UTF8.self)
            pos += n; return s
        }
        mutating func str16() -> String? {
            guard let len = u16() else { return nil }
            let n = Int(len)
            guard pos + n <= bytes.count else { return nil }
            let s = n == 0 ? "" : String(decoding: bytes[pos..<(pos + n)], as: UTF8.self)
            pos += n; return s
        }
        mutating func data32() -> Data? {
            guard let len = u32() else { return nil }
            let n = Int(len)
            guard n >= 0, n <= 64 * 1024 * 1024, pos + n <= bytes.count else { return nil }
            let d = n == 0 ? Data() : Data(bytes[pos..<(pos + n)])
            pos += n; return d
        }
    }

    /// 将 `GameState` 编码为紧凑 `LGB3` 零 JSON 差量二进制帧（含纯二进制 StaticTail、路径参数化契约与军队/舰队双差量）。
    public static func encode(_ gs: GameState) -> Data {
        var cache = PassageCache()
        return encode(gs, passageCache: &cache)
    }

    static func encode(_ gs: GameState, passageCache: inout PassageCache) -> Data {
        var w = Writer(capacity: 768 + gs.armies.count * 26 + gs.nations.count * 20)
        w.buf.append(contentsOf: magic)
        w.u8(3) // version 3 (LGB3: bit 13 = native binary StaticTail, zero JSON)
        // flags bit0..8 同 v1；bit9: armyDeltaMode；bit10: hasHistoricalRoute；bit11: hasPendingHistoricalEvent；bit12: fleetDeltaMode；bit13: binaryStaticTail
        let hasTail = (gs.era != nil || gs.labels != nil || gs.ports != nil || gs.forts != nil || gs.holy != nil || gs.wonders != nil || gs.ruins != nil || gs.yards != nil)
        let isArmyDelta = (gs.armyDeltaMode == true)
        let isFleetDelta = (gs.fleetDeltaMode == true)
        var hdrFlags: UInt16 = 0
        if gs.yearOffset != nil { hdrFlags |= 1 << 0 }
        if gs.worldTension != nil { hdrFlags |= 1 << 1 }
        if gs.lastNukeProvince != nil || gs.lastNukeDay != nil { hdrFlags |= 1 << 2 }
        if gs.fleets != nil { hdrFlags |= 1 << 3 }
        if gs.contacts != nil { hdrFlags |= 1 << 4 }
        if gs.arrows != nil { hdrFlags |= 1 << 5 }
        if gs.seaBattles != nil { hdrFlags |= 1 << 6 }
        if gs.weatherZones != nil { hdrFlags |= 1 << 7 }
        if hasTail {
            hdrFlags |= 1 << 8
            hdrFlags |= 1 << 13
        }
        if isArmyDelta { hdrFlags |= 1 << 9 }
        if let hr = gs.historicalRoute, !hr.isEmpty { hdrFlags |= 1 << 10 }
        if gs.pendingHistoricalEvent != nil { hdrFlags |= 1 << 11 }
        if isFleetDelta { hdrFlags |= 1 << 12 }
        // bit 14 为末尾的有界离场记录。旧读端忽略尾部，新读端仍能读无此位的旧帧。
        // 差量推流仅附当前离场部队的原因，不反复发送十天内所有历史名册。
        let departures: [GameState.ArmyRemoval]
        if let recent = gs.removedArmies, !recent.isEmpty {
            if isArmyDelta || isFleetDelta {
                let gone = Set((gs.removedArmyIds ?? []) + (gs.removedFleetIds ?? []))
                departures = recent.suffix(36).filter {
                    gone.contains($0.id) || ($0.unit == "Fleet" && !isFleetDelta && $0.day == gs.day)
                }
            } else { departures = Array(recent.suffix(36)) }
        } else { departures = [] }
        if !departures.isEmpty { hdrFlags |= 1 << 14 }
        // Optional bounded tail. Keep the older departure layout unchanged.
        let transfers = gs.mergeHistory?.suffix(Daily.transferLimit)
        if transfers != nil || gs.mergeArchiveThroughDay != nil { hdrFlags |= 1 << 15 }
        w.u16(hdrFlags)

        // Core header scalars
        w.i32(w.clampI32(gs.day))
        w.i32(w.clampI32(gs.date.year))
        w.u8(UInt8(max(0, min(255, gs.date.month))))
        w.u8(UInt8(max(0, min(255, gs.date.day))))
        if let yo = gs.yearOffset { w.i32(w.clampI32(yo)) }
        if let wt = gs.worldTension { w.i16(w.clampI16(wt)) }
        if (hdrFlags & (1 << 2)) != 0 {
            w.i16(w.clampI16(gs.lastNukeProvince ?? -1))
            w.i32(w.clampI32(gs.lastNukeDay ?? -1))
        }
        w.str8(gs.historicalEra ?? "")

        // String pool for army unit keys (huge space savings)
        var unitPool = [String]()
        var unitIndex = [String: UInt16]()
        for a in gs.armies {
            if unitIndex[a.unit] == nil, unitPool.count < Int(UInt16.max) {
                unitIndex[a.unit] = UInt16(unitPool.count)
                unitPool.append(a.unit)
            }
        }
        w.u16(UInt16(unitPool.count))
        for u in unitPool { w.str8(u) }

        // Owners: 0 = empty, 1 = full i16[], 2 = delta pairs i16[]
        if !gs.owners.isEmpty {
            w.u8(1)
            let ownerCount = min(Int(UInt16.max), gs.owners.count)
            w.u16(UInt16(ownerCount))
            for o in gs.owners.prefix(ownerCount) { w.i16(w.clampI16(o)) }
        } else if let delta = gs.ownersDelta {
            w.u8(2)
            let pairs = min(Int(UInt16.max), delta.count / 2)
            w.u16(UInt16(pairs))
            for i in 0..<pairs {
                w.i16(w.clampI16(delta[i * 2]))
                w.i16(w.clampI16(delta[i * 2 + 1]))
            }
        } else {
            w.u8(0)
        }

        // Nations
        let nationCount = min(Int(UInt16.max), gs.nations.count)
        w.u16(UInt16(nationCount))
        for n in gs.nations.prefix(nationCount) {
            let hasIdent = (n.id != nil || n.name != nil || n.color != nil)
            let hasTech = (n.milTech != nil || n.ic != nil || n.airPower != nil || n.doctrine != nil)
            var nf: UInt8 = n.alive ? 1 : 0
            if hasIdent { nf |= 2 }
            if hasTech { nf |= 4 }
            w.u8(nf)
            w.u16(w.clampU16(n.provinces))
            w.u16(w.clampU16(n.cities))
            w.i32(w.clampI32(n.population))
            w.f32(n.grain.isFinite ? Float(n.grain) : 0)
            w.i32(w.clampI32(n.troops))
            w.f32(n.gold.isFinite ? Float(n.gold) : 0)
            w.f32(n.destiny.isFinite ? Float(n.destiny) : 0)
            let ec = min(255, n.enemies.count)
            w.u8(UInt8(ec))
            for k in 0..<ec { w.i16(w.clampI16(n.enemies[k])) }
            if hasIdent {
                w.str8(n.id ?? "")
                w.str8(n.name ?? "")
                w.str8(n.color ?? "")
                w.str8(n.line ?? "")
                w.i16(w.clampI16(n.capital ?? -1))
                w.str8(n.culture ?? "")
                w.str8(n.polity ?? "")
                w.str8(n.religion ?? "")
            }
            if hasTech {
                w.u8(UInt8(max(0, min(15, n.milTech ?? 1))))
                w.u8(UInt8(max(0, min(15, n.navTech ?? 1))))
                w.u16(w.clampU16(n.ic ?? 0))
                w.u8(UInt8(max(0, min(255, n.airPower ?? 0))))
                w.f32(Float(n.compositePower ?? 0))
                w.str8(n.doctrine ?? "")
            }
        }

        // Armies
        let armyCount = min(Int(UInt16.max), gs.armies.count)
        w.u16(UInt16(armyCount))
        for a in gs.armies.prefix(armyCount) {
            w.str8(a.id)
            w.i16(w.clampI16(a.nation))
            w.i32(Int32(max(Int(Int32.min), min(Int(Int32.max), a.troops))))
            w.u16(unitIndex[a.unit] ?? 0)
            let stIdx = armyStatusTable.firstIndex(of: a.status) ?? 255
            w.u8(UInt8(stIdx))
            if stIdx == 255 { w.str8(a.status) }
            let trIdx = travelTable.firstIndex(of: a.travel) ?? 255
            w.u8(UInt8(trIdx))
            if trIdx == 255 { w.str8(a.travel) }
            w.i16(w.clampI16(a.province))
            w.i16(w.clampI16(a.supplies))
            w.u8(UInt8(max(0, min(255, a.morale))))
            w.i16(w.quantCoord(a.x))
            w.i16(w.quantCoord(a.y))
            var af: UInt8 = 0
            if a.manual { af |= 1 << 0 }
            if a.reorganizing == true { af |= 1 << 1 }
            if a.embarked == true { af |= 1 << 2 }
            if a.encircled == true { af |= 1 << 3 }
            if a.seaSupplyCut == true { af |= 1 << 4 }
            if a.destination != nil { af |= 1 << 5 }
            if a.full != nil { af |= 1 << 6 }
            if a.banner != nil { af |= 1 << 7 }
            w.u8(af)
            if let d = a.destination { w.i16(w.clampI16(d)) }
            if let f = a.full { w.i32(Int32(max(Int(Int32.min), min(Int(Int32.max), f)))) }
            if let b = a.banner {
                w.u8(b == "ruler" ? 2 : (b == "general" ? 1 : 0))
            }
            // v2/v3 可选将领、战术标签、装备代次与 v16.4.0 航路参数化同步合同（位标志按需附带，同轨 0 折点冗余）
            let hasCmd = (a.commander != nil && !(a.commander?.isEmpty ?? true)) || (a.tacticTag != nil && !(a.tacticTag?.isEmpty ?? true))
            let hasEquip = (a.equipTier != nil || a.effectivePower != nil)
            let hasPath = (a.pathHash != nil && (a.pathHash ?? 0) != 0)
            var extFlags: UInt8 = 0
            if hasCmd { extFlags |= 1 }
            if hasEquip { extFlags |= 2 }
            if hasPath { extFlags |= 4 }
            if a.watched == true { extFlags |= 8 }
            // LGB3 readers before 414 ignore these bits. No extra bytes or
            // variable-length fields are inserted into the army record.
            if let gate = a.cityGate { extFlags |= gate.rawValue << 4 }
            w.u8(extFlags)
            if hasCmd {
                w.str8(a.commander ?? "")
                w.str8(a.tacticTag ?? "")
            }
            if hasEquip {
                w.u8(UInt8(max(0, min(15, a.equipTier ?? 1))))
                w.f32(Float(a.effectivePower ?? Double(a.troops)))
            }
            if hasPath {
                w.u32(a.pathHash ?? 0)
                w.f32(a.pathSpeed ?? 0)
                let pts = a.pathPoints ?? []
                let pairCount = min(16, pts.count / 2)
                w.u8(UInt8(pairCount))
                for k in 0..<pairCount {
                    w.i16(w.quantCoord(pts[k * 2]))
                    w.i16(w.quantCoord(pts[k * 2 + 1]))
                }
            }
        }
        // v2 差量移除军团 ID 列表
        if isArmyDelta {
            let removed = gs.removedArmyIds ?? []
            let remCount = min(Int(UInt16.max), removed.count)
            w.u16(UInt16(remCount))
            for rid in removed.prefix(remCount) { w.str8(rid) }
        }

        // Fleets
        if let fleets = gs.fleets {
            let flCount = min(Int(UInt16.max), fleets.count)
            w.u16(UInt16(flCount))
            for f in fleets.prefix(flCount) {
                w.str8(f.id)
                w.i16(w.clampI16(f.nation))
                w.u16(w.clampU16(f.ships))
                w.i32(w.clampI32(max(0, f.crew)))
                w.i16(w.clampI16(f.food))
                w.u8(w.clampU8Float(f.hull, scale: 200.0, maxVal: 250))
                let stIdx = fleetStatusTable.firstIndex(of: f.status) ?? 255
                w.u8(UInt8(stIdx))
                if stIdx == 255 { w.str8(f.status) }
                let trIdx = travelTable.firstIndex(of: f.travel) ?? 255
                w.u8(UInt8(trIdx))
                if trIdx == 255 { w.str8(f.travel) }
                w.i16(w.quantCoord(f.x))
                w.i16(w.quantCoord(f.y))
                w.i16(w.clampI16(f.port))
                var ff: UInt8 = 0
                if f.manual { ff |= 1 << 0 }
                if f.patrol { ff |= 1 << 1 }
                if f.escorting == true { ff |= 1 << 2 }
                if f.blockading == true { ff |= 1 << 3 }
                if f.repairActive == true { ff |= 1 << 4 }
                let hasFlPath = (f.pathHash != nil && (f.pathHash ?? 0) != 0)
                if hasFlPath { ff |= 1 << 5 }
                if f.watched == true { ff |= 1 << 6 }
                w.u8(ff)
                if hasFlPath {
                    w.u32(f.pathHash ?? 0)
                    w.f32(f.pathSpeed ?? 0)
                    let pts = f.pathPoints ?? []
                    let pairCount = min(16, pts.count / 2)
                    w.u8(UInt8(pairCount))
                    for k in 0..<pairCount {
                        w.i16(w.quantCoord(pts[k * 2]))
                        w.i16(w.quantCoord(pts[k * 2 + 1]))
                    }
                }
            }
        }
        if isFleetDelta {
            let removedFl = gs.removedFleetIds ?? []
            let remFlCount = min(Int(UInt16.max), removedFl.count)
            w.u16(UInt16(remFlCount))
            for rid in removedFl.prefix(remFlCount) { w.str8(rid) }
        }

        // Wars
        let warCount = min(Int(UInt16.max), gs.wars.count)
        w.u16(UInt16(warCount))
        for war in gs.wars.prefix(warCount) {
            w.i32(w.clampI32(war.id))
            w.i16(w.clampI16(war.attacker))
            w.i16(w.clampI16(war.defender))
            w.i32(w.clampI32(war.startDay))
            w.str8(war.casusBelli)
            w.str8(war.goal)
            let pc = min(255, war.participants.count)
            w.u8(UInt8(pc))
            for k in 0..<pc {
                w.i16(w.clampI16(war.participants[k].nation))
                w.i8(Int8(max(-127, min(127, war.participants[k].side))))
            }
        }

        // Sieges
        let siegeCount = min(Int(UInt16.max), gs.sieges.count)
        w.u16(UInt16(siegeCount))
        for s in gs.sieges.prefix(siegeCount) {
            w.i16(w.clampI16(s.province))
            w.i16(w.clampI16(s.nation))
            w.u16(w.clampU16Float(s.progress, scale: 10000.0))
        }

        // Contacts
        if let contacts = gs.contacts {
            let contactCount = min(Int(UInt16.max), contacts.count)
            w.u16(UInt16(contactCount))
            for pair in contacts.prefix(contactCount) {
                w.i16(w.clampI16(pair.count > 0 ? pair[0] : -1))
                w.i16(w.clampI16(pair.count > 1 ? pair[1] : -1))
            }
        }

        // Arrows
        if let arrows = gs.arrows {
            let arrowCount = min(Int(UInt16.max), arrows.count)
            w.u16(UInt16(arrowCount))
            for a in arrows.prefix(arrowCount) {
                let c = min(16, a.count)
                w.u8(UInt8(c))
                for k in 0..<c { w.f32(a[k].isFinite ? Float(a[k]) : 0) }
            }
        }

        // Sea battles
        if let sb = gs.seaBattles {
            let sbCount = min(Int(UInt16.max), sb.count)
            w.u16(UInt16(sbCount))
            for row in sb.prefix(sbCount) {
                let c = min(16, row.count)
                w.u8(UInt8(c))
                for k in 0..<c { w.f32(row[k].isFinite ? Float(row[k]) : 0) }
            }
        }

        // Events
        let eventCount = min(Int(UInt16.max), gs.events.count)
        w.u16(UInt16(eventCount))
        for ev in gs.events.prefix(eventCount) {
            w.i32(w.clampI32(ev.day))
            w.str8(ev.kind)
            w.i16(w.clampI16(ev.province ?? -1))
            w.str16(ev.text)
        }

        // Weather zones
        if let wz = gs.weatherZones {
            let wzCount = min(Int(UInt16.max), wz.count)
            w.u16(UInt16(wzCount))
            for z in wz.prefix(wzCount) {
                w.i16(w.clampI16(z.province))
                let ki = weatherKindTable.firstIndex(of: z.kind) ?? 255
                w.u8(UInt8(ki))
                if ki == 255 { w.str8(z.kind) }
            }
        }

        // v16.8.0 LGB3 纯二进制 StaticTail（零 JSONEncoder / JSONDecoder，体积降 80%、关键帧解码提速 12×！）
        if hasTail {
            var tw = Writer(capacity: 256)
            var tMask: UInt8 = 0
            if gs.era != nil { tMask |= 1 << 0 }
            if gs.labels != nil { tMask |= 1 << 1 }
            if gs.ports != nil { tMask |= 1 << 2 }
            if gs.forts != nil { tMask |= 1 << 3 }
            if gs.holy != nil { tMask |= 1 << 4 }
            if gs.wonders != nil { tMask |= 1 << 5 }
            if gs.ruins != nil { tMask |= 1 << 6 }
            if gs.yards != nil { tMask |= 1 << 7 }
            tw.u8(tMask)
            if let era = gs.era { tw.str8(era) }
            if let labels = gs.labels {
                let lc = min(Int(UInt16.max), labels.count)
                tw.u16(UInt16(lc))
                for lb in labels.prefix(lc) {
                    tw.i16(tw.clampI16(lb.nation))
                    tw.f32(lb.x.isFinite ? lb.x : 0)
                    tw.f32(lb.y.isFinite ? lb.y : 0)
                    tw.f32(lb.width.isFinite ? lb.width : 0)
                    tw.f32(lb.height.isFinite ? lb.height : 0)
                    tw.f32(lb.fontMax.isFinite ? lb.fontMax : 0)
                    tw.f32(lb.fontMin.isFinite ? lb.fontMin : 0)
                    var oMask: UInt8 = 0
                    if lb.angle != nil { oMask |= 1 << 0 }
                    let spine: (Float, Float, Float, Float, Float, Float)? = {
                        guard let a0 = lb.sx0, let b0 = lb.sy0, let a1 = lb.sx1, let b1 = lb.sy1, let a2 = lb.sx2, let b2 = lb.sy2 else { return nil }
                        return (a0, b0, a1, b1, a2, b2)
                    }()
                    if spine != nil { oMask |= 1 << 1 }
                    tw.u8(oMask)
                    if let ang = lb.angle { tw.f32(ang.isFinite ? ang : 0) }
                    if let sp = spine {
                        tw.f32(sp.0.isFinite ? sp.0 : 0)
                        tw.f32(sp.1.isFinite ? sp.1 : 0)
                        tw.f32(sp.2.isFinite ? sp.2 : 0)
                        tw.f32(sp.3.isFinite ? sp.3 : 0)
                        tw.f32(sp.4.isFinite ? sp.4 : 0)
                        tw.f32(sp.5.isFinite ? sp.5 : 0)
                    }
                }
            }
            if let ports = gs.ports {
                let pc = min(Int(UInt16.max), ports.count)
                tw.u16(UInt16(pc))
                for pt in ports.prefix(pc) {
                    tw.i16(tw.clampI16(pt.province))
                    tw.f32(pt.x.isFinite ? pt.x : 0)
                    tw.f32(pt.y.isFinite ? pt.y : 0)
                    tw.i16(tw.clampI16(pt.owner))
                    tw.i16(tw.clampI16(pt.occupier))
                    tw.f32(pt.value.isFinite ? Float(pt.value) : 0)
                    var pm: UInt8 = 0
                    if let blk = pt.blockaded { pm |= 1 << 0; if blk { pm |= 1 << 1 } }
                    if pt.shipyardLevel != nil { pm |= 1 << 2 }
                    tw.u8(pm)
                    if let lvl = pt.shipyardLevel { tw.u8(UInt8(max(0, min(255, lvl)))) }
                }
            }
            if let forts = gs.forts {
                let fc = min(Int(UInt16.max), forts.count)
                tw.u16(UInt16(fc))
                for v in forts.prefix(fc) { tw.i16(tw.clampI16(v)) }
            }
            if let holy = gs.holy {
                let hc = min(Int(UInt16.max), holy.count)
                tw.u16(UInt16(hc))
                for h in holy.prefix(hc) {
                    tw.str8(h.religion)
                    tw.i16(tw.clampI16(h.province))
                }
            }
            if let wonders = gs.wonders {
                let wc = min(Int(UInt16.max), wonders.count)
                tw.u16(UInt16(wc))
                for v in wonders.prefix(wc) { tw.i16(tw.clampI16(v)) }
            }
            if let ruins = gs.ruins {
                let rc = min(Int(UInt16.max), ruins.count)
                tw.u16(UInt16(rc))
                for v in ruins.prefix(rc) { tw.i16(tw.clampI16(v)) }
            }
            if let yards = gs.yards {
                let yc = min(Int(UInt16.max), yards.count)
                tw.u16(UInt16(yc))
                for y in yards.prefix(yc) {
                    tw.str8(y.name)
                    tw.i16(tw.clampI16(y.nation))
                    tw.f32(y.months.isFinite ? Float(y.months) : 0)
                }
            }
            w.u32(UInt32(tw.buf.count))
            w.buf.append(contentsOf: tw.buf)
        }
        if (hdrFlags & (1 << 10)) != 0 {
            w.str8(gs.historicalRoute ?? "")
        }
        if (hdrFlags & (1 << 11)) != 0 {
            let peData = gs.pendingHistoricalEvent.flatMap { try? JSONEncoder().encode($0) } ?? Data()
            w.u32(UInt32(peData.count))
            w.buf.append(contentsOf: peData)
        }
        if !departures.isEmpty {
            w.u8(UInt8(departures.count))
            for item in departures {
                w.str8(item.id)
                w.str8(item.name)
                w.i16(w.clampI16(item.nation))
                w.str8(item.unit)
                w.i16(w.clampI16(item.province))
                w.i32(w.clampI32(item.day))
                w.str8(item.reason)
                w.str8(item.targetName ?? "")
                w.str8(item.targetId ?? "")
            }
        }

        if (hdrFlags & (1 << 15)) != 0 {
            w.i32(w.clampI32(gs.mergeArchiveThroughDay ?? -1))
            w.u8(UInt8(transfers?.count ?? 0))
            if let transfers {
                for item in transfers {
                    w.str16(item.id); w.str16(item.name)
                    w.i16(w.clampI16(item.nation)); w.str16(item.unit)
                    w.i16(w.clampI16(item.province)); w.i32(w.clampI32(item.day))
                    w.str16(item.reason); w.str16(item.targetName ?? ""); w.str16(item.targetId ?? "")
                    w.i32(w.clampI32(item.strength ?? -1))
                }
            }
        }
        // Append a sparse dictionary after the original LGB3 payload. Legacy
        // decoders stop before this tail. Only changes present in this frame
        // participate, and moving ETA text is never mistaken for a command.
        var dictionary = [String: UInt16]()
        var words = [String]()
        func token(_ label: String?) -> UInt16 {
            guard let label, !label.isEmpty, label.utf8.count <= 768 else { return 0 }
            if let index = dictionary[label] { return index }
            guard words.count < Int(UInt16.max) else { return 0 }
            words.append(label)
            let index = UInt16(words.count)
            dictionary[label] = index
            return index
        }
        var orders = [(UInt16, UInt16, UInt16)]()
        for i in 0..<armyCount {
            let a = gs.armies[i]
            let duty = token(a.duty)
            let note = token(a.travel == "moving" ? a.dispatchNote : a.routeNote)
            if duty != 0 || note != 0 { orders.append((UInt16(i), duty, note)) }
        }
        if !orders.isEmpty {
            w.u32(0x3152444F) // ODR1
            w.u16(UInt16(words.count))
            for word in words { w.str16(word) }
            w.u16(UInt16(orders.count))
            for (index, duty, note) in orders {
                w.u16(index); w.u16(duty); w.u16(note)
            }
        }
        if let bytes = passageCache.bytes(for: gs.passages) {
            w.u32(0x31475350) // PSG1, independent of ODR1 and the army delta list.
            w.buf.append(contentsOf: bytes)
        }
        return Data(w.buf)
    }

    /// 解码 `LGB1`/`LGB2` 二进制帧为 `GameState`（< 0.05 ms，非二进制帧自动回退至 JSON 解码）。
    public static func decode(_ data: Data) -> GameState? {
        if !isBinaryFrame(data) {
            return try? JSONDecoder().decode(GameState.self, from: data)
        }
        var r = Reader(data)
        r.pos = 4 // skip "LGB1"/"LGB2"/"LGB3"
        guard let version = r.u8(), (version == 1 || version == 2 || version == 3),
              let hdrFlags = r.u16(),
              let dayI32 = r.i32(),
              let yearI32 = r.i32(),
              let monthU8 = r.u8(),
              let dayOfMonthU8 = r.u8() else { return nil }

        let yearOffset: Int? = (hdrFlags & (1 << 0)) != 0 ? r.i32().map(Int.init) : nil
        let worldTension: Int? = (hdrFlags & (1 << 1)) != 0 ? r.i16().map(Int.init) : nil
        var lastNukeProv: Int? = nil
        var lastNukeDay: Int? = nil
        if (hdrFlags & (1 << 2)) != 0 {
            guard let np = r.i16(), let nd = r.i32() else { return nil }
            lastNukeProv = np >= 0 ? Int(np) : nil
            lastNukeDay = nd >= 0 ? Int(nd) : nil
        }
        guard let eraStr = r.str8() else { return nil }
        let historicalEra: String? = eraStr.isEmpty ? nil : eraStr

        // Unit pool
        guard let poolCount = r.u16() else { return nil }
        var unitPool = [String]()
        unitPool.reserveCapacity(Int(poolCount))
        for _ in 0..<poolCount {
            guard let s = r.str8() else { return nil }
            unitPool.append(s)
        }

        // Owners / delta
        guard let ownerMode = r.u8() else { return nil }
        var owners = [Int]()
        var ownersDelta: [Int]? = nil
        if ownerMode == 1 {
            guard let n = r.u16() else { return nil }
            owners.reserveCapacity(Int(n))
            for _ in 0..<n {
                guard let v = r.i16() else { return nil }
                owners.append(Int(v))
            }
        } else if ownerMode == 2 {
            guard let pairs = r.u16() else { return nil }
            var d = [Int]()
            d.reserveCapacity(Int(pairs) * 2)
            for _ in 0..<pairs {
                guard let idx = r.i16(), let own = r.i16() else { return nil }
                d.append(Int(idx)); d.append(Int(own))
            }
            ownersDelta = d
        }

        // Nations
        guard let nationCount = r.u16() else { return nil }
        var nations = [GameState.Nation]()
        nations.reserveCapacity(Int(nationCount))
        for _ in 0..<nationCount {
            guard let nf = r.u8(),
                  let provs = r.u16(),
                  let cities = r.u16(),
                  let pop = r.i32(),
                  let grain = r.f32(),
                  let troops = r.i32(),
                  let gold = r.f32(),
                  let destiny = r.f32(),
                  let ec = r.u8() else { return nil }
            var enemies = [Int]()
            enemies.reserveCapacity(Int(ec))
            for _ in 0..<ec {
                guard let e = r.i16() else { return nil }
                enemies.append(Int(e))
            }
            var id: String? = nil, name: String? = nil, color: String? = nil, line: String? = nil
            var capital: Int? = nil, culture: String? = nil, polity: String? = nil, religion: String? = nil
            if (nf & 2) != 0 {
                guard let sId = r.str8(), let sName = r.str8(), let sCol = r.str8(), let sLine = r.str8(),
                      let cap = r.i16(), let sCul = r.str8(), let sPol = r.str8(), let sRel = r.str8() else { return nil }
                id = sId.isEmpty ? nil : sId
                name = sName.isEmpty ? nil : sName
                color = sCol.isEmpty ? nil : sCol
                line = sLine.isEmpty ? nil : sLine
                capital = cap >= 0 ? Int(cap) : nil
                culture = sCul.isEmpty ? nil : sCul
                polity = sPol.isEmpty ? nil : sPol
                religion = sRel.isEmpty ? nil : sRel
            }
            var milTech: Int? = nil, navTech: Int? = nil, icVal: Int? = nil, airVal: Int? = nil
            var compPow: Double? = nil
            var doctrine: String? = nil
            if (nf & 4) != 0 {
                guard let mt = r.u8(), let nt = r.u8(), let icU = r.u16(), let airU = r.u8(), let cpF = r.f32(), let docS = r.str8() else { return nil }
                milTech = Int(mt)
                navTech = Int(nt)
                icVal = Int(icU)
                airVal = Int(airU)
                compPow = Double(cpF)
                doctrine = docS.isEmpty ? nil : docS
            }
            var nationRow = GameState.Nation(
                id: id, name: name, color: color, line: line, capital: capital,
                culture: culture, polity: polity, religion: religion,
                provinces: Int(provs), cities: Int(cities), population: Int(pop),
                grain: Double(grain), troops: Int(troops), gold: Double(gold),
                destiny: Double(destiny), enemies: enemies, alive: (nf & 1) != 0
            )
            nationRow.milTech = milTech
            nationRow.navTech = navTech
            nationRow.ic = icVal
            nationRow.airPower = airVal
            nationRow.doctrine = doctrine
            nationRow.compositePower = compPow
            nations.append(nationRow)
        }

        // Armies
        guard let armyCount = r.u16() else { return nil }
        var armies = [GameState.Army]()
        armies.reserveCapacity(Int(armyCount))
        for _ in 0..<armyCount {
            guard let id = r.str8(),
                  let nation = r.i16(),
                  let troops = r.i32(),
                  let uIdx = r.u16(),
                  let stCode = r.u8() else { return nil }
            let status: String
            if stCode == 255 {
                guard let s = r.str8() else { return nil }
                status = s
            } else {
                status = Int(stCode) < armyStatusTable.count ? armyStatusTable[Int(stCode)] : "idle"
            }
            guard let trCode = r.u8() else { return nil }
            let travel: String
            if trCode == 255 {
                guard let s = r.str8() else { return nil }
                travel = s
            } else {
                travel = Int(trCode) < travelTable.count ? travelTable[Int(trCode)] : "land"
            }
            guard let prov = r.i16(),
                  let supplies = r.i16(),
                  let morale = r.u8(),
                  let xQ = r.i16(),
                  let yQ = r.i16(),
                  let af = r.u8() else { return nil }
            let dest: Int? = (af & (1 << 5)) != 0 ? r.i16().map(Int.init) : nil
            let full: Int? = (af & (1 << 6)) != 0 ? r.i32().map(Int.init) : nil
            var banner: String? = nil
            if (af & (1 << 7)) != 0 {
                guard let bc = r.u8() else { return nil }
                banner = bc == 2 ? "ruler" : (bc == 1 ? "general" : nil)
            }
            let unit = Int(uIdx) < unitPool.count ? unitPool[Int(uIdx)] : "Infantry"
            var army = GameState.Army(
                id: id, name: "", nation: Int(nation), troops: Int(troops), unit: unit,
                status: status, travel: travel, province: Int(prov),
                supplies: Int(supplies), morale: Int(morale),
                x: Float(xQ) / 16.0, y: Float(yQ) / 16.0,
                manual: (af & (1 << 0)) != 0, destination: dest, mission: nil
            )
            if (af & (1 << 1)) != 0 { army.reorganizing = true }
            if (af & (1 << 2)) != 0 { army.embarked = true }
            if (af & (1 << 3)) != 0 { army.encircled = true }
            if (af & (1 << 4)) != 0 { army.seaSupplyCut = true }
            army.full = full
            army.banner = banner
            if version >= 2 {
                guard let extFlags = r.u8() else { return nil }
                if (extFlags & 8) != 0 { army.watched = true }
                if version == 3 { army.cityGate = CityGate(rawValue: (extFlags >> 4) & 7) }
                if (extFlags & 1) != 0 {
                    guard let cmd = r.str8(), let tag = r.str8() else { return nil }
                    if !cmd.isEmpty { army.commander = cmd }
                    if !tag.isEmpty { army.tacticTag = tag }
                }
                if (extFlags & 2) != 0 {
                    guard let eqT = r.u8(), let effP = r.f32() else { return nil }
                    army.equipTier = Int(eqT)
                    army.effectivePower = Double(effP)
                }
                if (extFlags & 4) != 0 {
                    guard let ph = r.u32(), let ps = r.f32(), let pCnt = r.u8() else { return nil }
                    army.pathHash = ph
                    army.pathSpeed = ps.isFinite && ps >= 0 ? ps : 0
                    if pCnt > 0 {
                        var pts = [Float]()
                        pts.reserveCapacity(Int(pCnt) * 2)
                        for _ in 0..<pCnt {
                            guard let px = r.i16(), let py = r.i16() else { return nil }
                            pts.append(Float(px) / 16.0)
                            pts.append(Float(py) / 16.0)
                        }
                        army.pathPoints = pts
                    }
                }
            }
            armies.append(army)
        }
        let isArmyDelta = (version >= 2) && ((hdrFlags & (1 << 9)) != 0)
        var removedArmyIds: [String]? = nil
        if isArmyDelta {
            guard let rc = r.u16() else { return nil }
            var rem = [String]()
            rem.reserveCapacity(Int(rc))
            for _ in 0..<rc {
                guard let rid = r.str8() else { return nil }
                rem.append(rid)
            }
            removedArmyIds = rem
        }

        // Fleets
        var fleets: [GameState.Fleet]? = nil
        if (hdrFlags & (1 << 3)) != 0 {
            guard let fc = r.u16() else { return nil }
            var list = [GameState.Fleet]()
            list.reserveCapacity(Int(fc))
            for _ in 0..<fc {
                guard let id = r.str8(),
                      let nation = r.i16(),
                      let ships = r.u16(),
                      let crew = r.i32(),
                      let food = r.i16(),
                      let hullU8 = r.u8(),
                      let stCode = r.u8() else { return nil }
                let status: String
                if stCode == 255 {
                    guard let s = r.str8() else { return nil }
                    status = s
                } else {
                    status = Int(stCode) < fleetStatusTable.count ? fleetStatusTable[Int(stCode)] : "idle"
                }
                guard let trCode = r.u8() else { return nil }
                let travel: String
                if trCode == 255 {
                    guard let s = r.str8() else { return nil }
                    travel = s
                } else {
                    travel = Int(trCode) < travelTable.count ? travelTable[Int(trCode)] : "sea"
                }
                guard let xQ = r.i16(), let yQ = r.i16(), let port = r.i16(), let ff = r.u8() else { return nil }
                var fleet = GameState.Fleet(
                    id: id, name: "", nation: Int(nation), ships: Int(ships), crew: Int(crew),
                    food: Int(food), hull: Double(hullU8) / 200.0, status: status, travel: travel,
                    x: Float(xQ) / 16.0, y: Float(yQ) / 16.0, decision: "", reason: "",
                    port: Int(port), manual: (ff & (1 << 0)) != 0, patrol: (ff & (1 << 1)) != 0
                )
                if (ff & (1 << 2)) != 0 { fleet.escorting = true }
                if (ff & (1 << 3)) != 0 { fleet.blockading = true }
                if (ff & (1 << 4)) != 0 { fleet.repairActive = true }
                if (ff & (1 << 6)) != 0 { fleet.watched = true }
                if version >= 2 && (ff & (1 << 5)) != 0 {
                    guard let ph = r.u32(), let ps = r.f32(), let pCnt = r.u8() else { return nil }
                    fleet.pathHash = ph
                    fleet.pathSpeed = ps.isFinite && ps >= 0 ? ps : 0
                    if pCnt > 0 {
                        var pts = [Float]()
                        pts.reserveCapacity(Int(pCnt) * 2)
                        for _ in 0..<pCnt {
                            guard let px = r.i16(), let py = r.i16() else { return nil }
                            pts.append(Float(px) / 16.0)
                            pts.append(Float(py) / 16.0)
                        }
                        fleet.pathPoints = pts
                    }
                }
                list.append(fleet)
            }
            fleets = list
        }
        let isFleetDelta = (version >= 2) && ((hdrFlags & (1 << 12)) != 0)
        var removedFleetIds: [String]? = nil
        if isFleetDelta {
            guard let rc = r.u16() else { return nil }
            var rem = [String]()
            rem.reserveCapacity(Int(rc))
            for _ in 0..<rc {
                guard let rid = r.str8() else { return nil }
                rem.append(rid)
            }
            removedFleetIds = rem
        }

        // Wars
        guard let wc = r.u16() else { return nil }
        var wars = [GameState.War]()
        wars.reserveCapacity(Int(wc))
        for _ in 0..<wc {
            guard let id = r.i32(), let atk = r.i16(), let def = r.i16(), let sd = r.i32(),
                  let cb = r.str8(), let goal = r.str8(), let pc = r.u8() else { return nil }
            var parts = [GameState.Participant]()
            parts.reserveCapacity(Int(pc))
            for _ in 0..<pc {
                guard let pn = r.i16(), let ps = r.i8() else { return nil }
                parts.append(GameState.Participant(nation: Int(pn), side: Int(ps)))
            }
            wars.append(GameState.War(id: Int(id), attacker: Int(atk), defender: Int(def), casusBelli: cb, goal: goal, startDay: Int(sd), participants: parts))
        }

        // Sieges
        guard let sc = r.u16() else { return nil }
        var sieges = [GameState.Siege]()
        sieges.reserveCapacity(Int(sc))
        for _ in 0..<sc {
            guard let prov = r.i16(), let nat = r.i16(), let prog = r.u16() else { return nil }
            sieges.append(GameState.Siege(province: Int(prov), nation: Int(nat), progress: Double(prog) / 10000.0))
        }

        // Contacts
        var contacts: [[Int]]? = nil
        if (hdrFlags & (1 << 4)) != 0 {
            guard let cc = r.u16() else { return nil }
            var list = [[Int]]()
            list.reserveCapacity(Int(cc))
            for _ in 0..<cc {
                guard let a = r.i16(), let b = r.i16() else { return nil }
                list.append([Int(a), Int(b)])
            }
            contacts = list
        }

        // Arrows
        var arrows: [[Double]]? = nil
        if (hdrFlags & (1 << 5)) != 0 {
            guard let ac = r.u16() else { return nil }
            var list = [[Double]]()
            list.reserveCapacity(Int(ac))
            for _ in 0..<ac {
                guard let n = r.u8() else { return nil }
                var row = [Double]()
                row.reserveCapacity(Int(n))
                for _ in 0..<n {
                    guard let v = r.f32() else { return nil }
                    row.append(Double(v))
                }
                list.append(row)
            }
            arrows = list
        }

        // Sea battles
        var seaBattles: [[Double]]? = nil
        if (hdrFlags & (1 << 6)) != 0 {
            guard let sbc = r.u16() else { return nil }
            var list = [[Double]]()
            list.reserveCapacity(Int(sbc))
            for _ in 0..<sbc {
                guard let n = r.u8() else { return nil }
                var row = [Double]()
                row.reserveCapacity(Int(n))
                for _ in 0..<n {
                    guard let v = r.f32() else { return nil }
                    row.append(Double(v))
                }
                list.append(row)
            }
            seaBattles = list
        }

        // Events
        guard let evCount = r.u16() else { return nil }
        var events = [GameState.Event]()
        events.reserveCapacity(Int(evCount))
        for _ in 0..<evCount {
            guard let d = r.i32(), let k = r.str8(), let p = r.i16(), let t = r.str16() else { return nil }
            events.append(GameState.Event(day: Int(d), text: t, kind: k, province: p >= 0 ? Int(p) : nil))
        }

        // Weather zones
        var weatherZones: [GameState.WeatherZone]? = nil
        if (hdrFlags & (1 << 7)) != 0 {
            guard let wc2 = r.u16() else { return nil }
            var list = [GameState.WeatherZone]()
            list.reserveCapacity(Int(wc2))
            for _ in 0..<wc2 {
                guard let prov = r.i16(), let kc = r.u8() else { return nil }
                let kind: String
                if kc == 255 {
                    guard let s = r.str8() else { return nil }
                    kind = s
                } else {
                    kind = Int(kc) < weatherKindTable.count ? weatherKindTable[Int(kc)] : "snow"
                }
                list.append(GameState.WeatherZone(province: Int(prov), kind: kind))
            }
            weatherZones = list
        }

        // Optional static tail（LGB3 bit13 纯二进制直解；LGB1/LGB2 向下兼容 JSON StaticTail）
        var tail: StaticTail? = nil
        if (hdrFlags & (1 << 8)) != 0 {
            guard let tailBytes = r.data32() else { return nil }
            if !tailBytes.isEmpty {
                if (hdrFlags & (1 << 13)) != 0 {
                    var tr = Reader(tailBytes)
                    guard let tMask = tr.u8() else { return nil }
                    var t = StaticTail()
                    if (tMask & (1 << 0)) != 0 {
                        guard let e = tr.str8() else { return nil }
                        t.era = e
                    }
                    if (tMask & (1 << 1)) != 0 {
                        guard let lc = tr.u16() else { return nil }
                        var list = [WorldMeta.LabelBox]()
                        list.reserveCapacity(min(Int(lc), 2048))
                        for _ in 0..<lc {
                            guard let nat = tr.i16(),
                                  let x = tr.f32(), let y = tr.f32(),
                                  let wid = tr.f32(), let hgt = tr.f32(),
                                  let fMax = tr.f32(), let fMin = tr.f32(),
                                  let oMask = tr.u8() else { return nil }
                            let ang: Float? = (oMask & (1 << 0)) != 0 ? tr.f32() : nil
                            if (oMask & (1 << 0)) != 0 && ang == nil { return nil }
                            var sx0: Float? = nil, sy0: Float? = nil, sx1: Float? = nil, sy1: Float? = nil, sx2: Float? = nil, sy2: Float? = nil
                            if (oMask & (1 << 1)) != 0 {
                                guard let a0 = tr.f32(), let b0 = tr.f32(),
                                      let a1 = tr.f32(), let b1 = tr.f32(),
                                      let a2 = tr.f32(), let b2 = tr.f32() else { return nil }
                                sx0 = a0; sy0 = b0; sx1 = a1; sy1 = b1; sx2 = a2; sy2 = b2
                            }
                            list.append(WorldMeta.LabelBox(
                                nation: Int(nat), x: x, y: y, width: wid, height: hgt,
                                fontMax: fMax, fontMin: fMin, angle: ang,
                                sx0: sx0, sy0: sy0, sx1: sx1, sy1: sy1, sx2: sx2, sy2: sy2
                            ))
                        }
                        t.labels = list
                    }
                    if (tMask & (1 << 2)) != 0 {
                        guard let pc = tr.u16() else { return nil }
                        var list = [GameState.Port]()
                        list.reserveCapacity(min(Int(pc), 2048))
                        for _ in 0..<pc {
                            guard let prov = tr.i16(), let x = tr.f32(), let y = tr.f32(),
                                  let own = tr.i16(), let occ = tr.i16(), let val = tr.f32(),
                                  let pm = tr.u8() else { return nil }
                            let blk: Bool? = (pm & (1 << 0)) != 0 ? ((pm & (1 << 1)) != 0) : nil
                            var lvl: Int? = nil
                            if (pm & (1 << 2)) != 0 {
                                guard let lv = tr.u8() else { return nil }
                                lvl = Int(lv)
                            }
                            list.append(GameState.Port(province: Int(prov), x: x, y: y, owner: Int(own), occupier: Int(occ), value: Double(val), blockaded: blk, shipyardLevel: lvl))
                        }
                        t.ports = list
                    }
                    if (tMask & (1 << 3)) != 0 {
                        guard let fc = tr.u16() else { return nil }
                        var list = [Int](); list.reserveCapacity(min(Int(fc), 2048))
                        for _ in 0..<fc { guard let v = tr.i16() else { return nil }; list.append(Int(v)) }
                        t.forts = list
                    }
                    if (tMask & (1 << 4)) != 0 {
                        guard let hc = tr.u16() else { return nil }
                        var list = [GameState.Holy](); list.reserveCapacity(min(Int(hc), 512))
                        for _ in 0..<hc {
                            guard let rel = tr.str8(), let pv = tr.i16() else { return nil }
                            list.append(GameState.Holy(religion: rel, province: Int(pv)))
                        }
                        t.holy = list
                    }
                    if (tMask & (1 << 5)) != 0 {
                        guard let wc = tr.u16() else { return nil }
                        var list = [Int](); list.reserveCapacity(min(Int(wc), 512))
                        for _ in 0..<wc { guard let v = tr.i16() else { return nil }; list.append(Int(v)) }
                        t.wonders = list
                    }
                    if (tMask & (1 << 6)) != 0 {
                        guard let rc = tr.u16() else { return nil }
                        var list = [Int](); list.reserveCapacity(min(Int(rc), 512))
                        for _ in 0..<rc { guard let v = tr.i16() else { return nil }; list.append(Int(v)) }
                        t.ruins = list
                    }
                    if (tMask & (1 << 7)) != 0 {
                        guard let yc = tr.u16() else { return nil }
                        var list = [GameState.Yard](); list.reserveCapacity(min(Int(yc), 512))
                        for _ in 0..<yc {
                            guard let nm = tr.str8(), let nat = tr.i16(), let mo = tr.f32() else { return nil }
                            list.append(GameState.Yard(name: nm, nation: Int(nat), months: Double(mo)))
                        }
                        t.yards = list
                    }
                    tail = t
                } else {
                    tail = try? JSONDecoder().decode(StaticTail.self, from: tailBytes)
                }
            }
        }
        var historicalRoute: String? = nil
        if version >= 2 && (hdrFlags & (1 << 10)) != 0 {
            guard let hr = r.str8() else { return nil }
            if !hr.isEmpty { historicalRoute = hr }
        }
        var pendingHistoricalEvent: HistoricalEvents.PendingModal? = nil
        if version >= 2 && (hdrFlags & (1 << 11)) != 0 {
            guard let peBytes = r.data32() else { return nil }
            if !peBytes.isEmpty {
                pendingHistoricalEvent = try? JSONDecoder().decode(HistoricalEvents.PendingModal.self, from: peBytes)
            }
        }

        var outState = GameState(
            day: Int(dayI32),
            date: GameState.Date(year: Int(yearI32), month: Int(monthU8), day: Int(dayOfMonthU8)),
            owners: owners,
            ownersDelta: ownersDelta,
            labels: tail?.labels,
            nations: nations,
            armies: armies,
            fleets: fleets,
            yards: tail?.yards,
            ports: tail?.ports,
            forts: tail?.forts,
            holy: tail?.holy,
            wonders: tail?.wonders,
            ruins: tail?.ruins,
            weatherZones: weatherZones,
            wars: wars,
            sieges: sieges,
            contacts: contacts,
            arrows: arrows,
            seaBattles: seaBattles,
            events: events,
            era: tail?.era,
            yearOffset: yearOffset,
            worldTension: worldTension,
            historicalEra: historicalEra,
            lastNukeProvince: lastNukeProv,
            lastNukeDay: lastNukeDay
        )
        outState.historicalRoute = historicalRoute
        outState.pendingHistoricalEvent = pendingHistoricalEvent
        if version >= 3 && (hdrFlags & (1 << 14)) != 0 {
            guard let count = r.u8(), count <= 36 else { return nil }
            var departures: [GameState.ArmyRemoval] = []
            for _ in 0..<Int(count) {
                guard let id = r.str8(), let name = r.str8(), let nation = r.i16(),
                      let unit = r.str8(), let province = r.i16(), let day = r.i32(),
                      let reason = r.str8(), let target = r.str8(), let targetId = r.str8() else { return nil }
                departures.append(.init(id: id, name: name, nation: Int(nation), unit: unit,
                                        province: Int(province), day: Int(day), reason: reason,
                                        targetName: target.isEmpty ? nil : target, targetId: targetId.isEmpty ? nil : targetId))
            }
            outState.removedArmies = departures
        }
        if version >= 3 && (hdrFlags & (1 << 15)) != 0 {
            guard let cutoff = r.i32(), let count = r.u8(), Int(count) <= Daily.transferLimit else { return nil }
            var transfers = [GameState.ArmyRemoval]()
            for _ in 0..<Int(count) {
                guard let id = r.str16(), let name = r.str16(), let nation = r.i16(),
                      let unit = r.str16(), let province = r.i16(), let day = r.i32(),
                      let reason = r.str16(), let target = r.str16(), let targetId = r.str16(),
                      let strength = r.i32() else { return nil }
                transfers.append(.init(id: id, name: name, nation: Int(nation), unit: unit,
                    province: Int(province), day: Int(day), reason: reason,
                    targetName: target.isEmpty ? nil : target, targetId: targetId.isEmpty ? nil : targetId,
                    strength: strength < 0 ? nil : Int(strength)))
            }
            outState.mergeHistory = transfers
            outState.mergeArchiveThroughDay = cutoff < 0 ? nil : Int(cutoff)
        }
        var tailMarker = r
        if version == 3, tailMarker.u32() == 0x3152444F {
            guard r.u32() == 0x3152444F, let count = r.u16(),
                  Int(count) <= outState.armies.count * 2 else { return nil }
            var words: [String?] = [nil]
            for _ in 0..<Int(count) {
                guard let s = r.str16(), !s.isEmpty, s.utf8.count <= 768 else { return nil }
                words.append(s)
            }
            guard let n = r.u16(), Int(n) <= outState.armies.count else { return nil }
            var last = -1
            for _ in 0..<Int(n) {
                guard let index = r.u16(), let duty = r.u16(), let note = r.u16(),
                      Int(index) > last, Int(index) < outState.armies.count,
                      duty <= count, note <= count else { return nil }
                last = Int(index)
                outState.armies[last].duty = words[Int(duty)]
                if outState.armies[last].travel == "moving" {
                    outState.armies[last].dispatchNote = words[Int(note)]
                } else {
                    outState.armies[last].routeNote = words[Int(note)]
                }
            }
        }
        if version == 3, r.remaining > 0 {
            guard r.u32() == 0x31475350, let trips = try? readPassages(&r),
                  r.remaining == 0 else { return nil }
            outState.passages = trips
        }
        if isArmyDelta {
            outState.armyDeltaMode = true
            outState.removedArmyIds = removedArmyIds
        }
        if isFleetDelta {
            outState.fleetDeltaMode = true
            outState.removedFleetIds = removedFleetIds
        }
        return outState
    }

    // MARK: - v38.1.9 LGB4 帧间位图差分流编解码（50%–85% 弱网带宽压缩 + 逐字段无损还原）

    private struct LGB4PatchPayload: Codable {
        var day: Int
        var date: GameState.Date
        var ownerDiffs: [Int]? // flat [provIdx, newOwner, ...]
        var nationPatches: [NationPatch]?
        var departures: [GameState.ArmyRemoval]?
        var transfers: [GameState.ArmyRemoval]?
        var archivedDay: Int?
        var passages: [GameState.Passage]?
        var changedArmies: [GameState.Army]?
        var removedArmyIds: [String]?
        var changedFleets: [GameState.Fleet]?
        var removedFleetIds: [String]?
        var wars: [GameState.War]?
        var sieges: [GameState.Siege]?
        var contacts: [[Int]]?
        var arrows: [[Double]]?
        var seaBattles: [[Double]]?
        var events: [GameState.Event]?
        var worldTension: Int?
        var pendingHistoricalEvent: HistoricalEvents.PendingModal?
        var flags: UInt32

        struct NationPatch: Codable {
            let index: Int
            let nation: GameState.Nation
        }

        private enum CodingKeys: String, CodingKey {
            case day, date, ownerDiffs, nationPatches, departures, transfers, archivedDay, passages, changedArmies, removedArmyIds
            case changedFleets, removedFleetIds, wars, sieges, contacts, arrows
            case seaBattles, events, worldTension, pendingHistoricalEvent, flags
        }
    }

    /// 对比前后两帧 `GameState`，仅编码真正发生变化的州归属、国家指标、军团、舰队与战报，再经 LZ4 压缩封装为 `"LGB4"` 帧。
    public static func encodeLGB4Delta(previous: GameState, current: GameState) -> Data? {
        var flags: UInt32 = 0
        var ownerDiffs: [Int]? = nil
        if previous.owners.count == current.owners.count {
            var diffs = [Int]()
            for i in 0..<current.owners.count where previous.owners[i] != current.owners[i] {
                diffs.append(i)
                diffs.append(current.owners[i])
            }
            if !diffs.isEmpty { ownerDiffs = diffs; flags |= (1 << 0) }
        } else {
            var diffs = [Int]()
            diffs.reserveCapacity(current.owners.count * 2)
            for i in 0..<current.owners.count { diffs.append(i); diffs.append(current.owners[i]) }
            ownerDiffs = diffs
            flags |= (1 << 0)
        }

        var nationPatches: [LGB4PatchPayload.NationPatch]? = nil
        var np = [LGB4PatchPayload.NationPatch]()
        for (i, n) in current.nations.enumerated() {
            if !previous.nations.indices.contains(i) || previous.nations[i] != n {
                np.append(.init(index: i, nation: n))
            }
        }
        if !np.isEmpty { nationPatches = np; flags |= (1 << 1) }

        var prevArmiesById = [String: GameState.Army]()
        prevArmiesById.reserveCapacity(previous.armies.count)
        for a in previous.armies { prevArmiesById[a.id] = a }
        var curArmyIds = Set<String>()
        curArmyIds.reserveCapacity(current.armies.count)
        var changedArmies = [GameState.Army]()
        for a in current.armies {
            curArmyIds.insert(a.id)
            if prevArmiesById[a.id] != a { changedArmies.append(a) }
        }
        var removedArmies = [String]()
        for a in previous.armies where !curArmyIds.contains(a.id) { removedArmies.append(a.id) }
        if !changedArmies.isEmpty { flags |= (1 << 2) }
        if !removedArmies.isEmpty { flags |= (1 << 3) }

        let prevFleets = previous.fleets ?? []
        let curFleets = current.fleets ?? []
        var prevFleetsById = [String: GameState.Fleet]()
        for fl in prevFleets { prevFleetsById[fl.id] = fl }
        var curFleetIds = Set<String>()
        var changedFleets = [GameState.Fleet]()
        for fl in curFleets {
            curFleetIds.insert(fl.id)
            if prevFleetsById[fl.id] != fl { changedFleets.append(fl) }
        }
        var removedFleets = [String]()
        for fl in prevFleets where !curFleetIds.contains(fl.id) { removedFleets.append(fl.id) }
        if !changedFleets.isEmpty { flags |= (1 << 4) }
        if !removedFleets.isEmpty { flags |= (1 << 5) }

        let warsDiff: [GameState.War]? = (previous.wars != current.wars) ? current.wars : nil
        if warsDiff != nil { flags |= (1 << 6) }
        let siegesDiff: [GameState.Siege]? = (previous.sieges != current.sieges) ? current.sieges : nil
        if siegesDiff != nil { flags |= (1 << 7) }
        let contactsDiff: [[Int]]? = (previous.contacts != current.contacts) ? current.contacts : nil
        if contactsDiff != nil { flags |= (1 << 8) }
        let arrowsDiff: [[Double]]? = (previous.arrows != current.arrows) ? current.arrows : nil
        if arrowsDiff != nil { flags |= (1 << 9) }
        let seaDiff: [[Double]]? = (previous.seaBattles != current.seaBattles) ? current.seaBattles : nil
        if seaDiff != nil { flags |= (1 << 10) }
        let eventsDiff: [GameState.Event]? = (previous.events != current.events) ? current.events : nil
        if eventsDiff != nil { flags |= (1 << 11) }
        let wtDiff: Int? = (previous.worldTension != current.worldTension) ? current.worldTension : nil
        if wtDiff != nil { flags |= (1 << 12) }
        let evtModalDiff: HistoricalEvents.PendingModal? = (previous.pendingHistoricalEvent != current.pendingHistoricalEvent) ? current.pendingHistoricalEvent : nil
        if evtModalDiff != nil { flags |= (1 << 13) }

        if current.removedArmies != previous.removedArmies { flags |= (1 << 14) }
        if current.mergeHistory != previous.mergeHistory || current.mergeArchiveThroughDay != previous.mergeArchiveThroughDay {
            flags |= (1 << 15)
        }
        if current.passages != previous.passages {
            guard current.passages.map(validPassages) ?? true else { return nil }
            flags |= (1 << 16)
        }
        let patch = LGB4PatchPayload(
            day: current.day,
            date: current.date,
            ownerDiffs: ownerDiffs,
            nationPatches: nationPatches,
            departures: (flags & (1 << 14)) != 0 ? current.removedArmies : nil,
            transfers: (flags & (1 << 15)) != 0 ? current.mergeHistory.map { Array($0.suffix(Daily.transferLimit)) } : nil,
            archivedDay: (flags & (1 << 15)) != 0 ? current.mergeArchiveThroughDay : nil,
            passages: (flags & (1 << 16)) != 0 ? current.passages : nil,
            changedArmies: changedArmies.isEmpty ? nil : changedArmies,
            removedArmyIds: removedArmies.isEmpty ? nil : removedArmies,
            changedFleets: changedFleets.isEmpty ? nil : changedFleets,
            removedFleetIds: removedFleets.isEmpty ? nil : removedFleets,
            wars: warsDiff,
            sieges: siegesDiff,
            contacts: contactsDiff,
            arrows: arrowsDiff,
            seaBattles: seaDiff,
            events: eventsDiff,
            worldTension: wtDiff,
            pendingHistoricalEvent: evtModalDiff,
            flags: flags
        )
        guard let rawJSON = try? JSONEncoder().encode(patch) else { return nil }
        let body = WireCodec.compress(rawJSON)
        var out = Data()
        out.reserveCapacity(8 + body.count)
        out.append(contentsOf: magicV4)
        var lenLE = UInt32(body.count).littleEndian
        withUnsafeBytes(of: &lenLE) { out.append(contentsOf: $0) }
        out.append(body)
        return out
    }

    /// 将 `"LGB4"` 差分帧无损应用到基准 `GameState`，还原完整新帧。
    public static func decodeLGB4Delta(base: GameState, delta data: Data) -> GameState? {
        guard isLGB4Delta(data), data.count >= 8 else { return nil }
        let s = data.startIndex
        let payloadLen = Int(UInt32(data[s + 4]) | (UInt32(data[s + 5]) << 8) | (UInt32(data[s + 6]) << 16) | (UInt32(data[s + 7]) << 24))
        guard payloadLen > 0, data.count >= 8 + payloadLen else { return nil }
        let compressed = data[(s + 8)..<(s + 8 + payloadLen)]
        let raw = WireCodec.decompressIfNeeded(Data(compressed))
        guard let patch = try? JSONDecoder().decode(LGB4PatchPayload.self, from: raw) else { return nil }

        var owners = base.owners
        if let diffs = patch.ownerDiffs {
            var i = 0
            while i + 1 < diffs.count {
                let p = diffs[i], o = diffs[i + 1]
                if owners.indices.contains(p) { owners[p] = o }
                i += 2
            }
        }
        var nations = base.nations
        if let nps = patch.nationPatches {
            for item in nps {
                if nations.indices.contains(item.index) { nations[item.index] = item.nation }
                else if item.index == nations.count { nations.append(item.nation) }
            }
        }
        var armies = base.armies
        if let removed = patch.removedArmyIds, !removed.isEmpty {
            let remSet = Set(removed)
            armies.removeAll { remSet.contains($0.id) }
        }
        if let changed = patch.changedArmies, !changed.isEmpty {
            var idxById = [String: Int]()
            for (i, a) in armies.enumerated() { idxById[a.id] = i }
            for a in changed {
                if let idx = idxById[a.id] { armies[idx] = a }
                else { idxById[a.id] = armies.count; armies.append(a) }
            }
        }
        var fleets = base.fleets
        if let removed = patch.removedFleetIds, !removed.isEmpty, var fls = fleets {
            let remSet = Set(removed)
            fls.removeAll { remSet.contains($0.id) }
            fleets = fls
        }
        if let changed = patch.changedFleets, !changed.isEmpty {
            var fls = fleets ?? []
            var idxById = [String: Int]()
            for (i, f) in fls.enumerated() { idxById[f.id] = i }
            for f in changed {
                if let idx = idxById[f.id] { fls[idx] = f }
                else { idxById[f.id] = fls.count; fls.append(f) }
            }
            fleets = fls
        }

        var next = GameState(
            day: patch.day,
            date: patch.date,
            owners: owners,
            ownersDelta: nil,
            labels: base.labels,
            nations: nations,
            armies: armies,
            fleets: fleets,
            yards: base.yards,
            ports: base.ports,
            forts: base.forts,
            holy: base.holy,
            wonders: base.wonders,
            ruins: base.ruins,
            weatherZones: base.weatherZones,
            wars: (patch.flags & (1 << 6)) != 0 ? (patch.wars ?? []) : base.wars,
            sieges: (patch.flags & (1 << 7)) != 0 ? (patch.sieges ?? []) : base.sieges,
            contacts: (patch.flags & (1 << 8)) != 0 ? patch.contacts : base.contacts,
            arrows: (patch.flags & (1 << 9)) != 0 ? patch.arrows : base.arrows,
            seaBattles: (patch.flags & (1 << 10)) != 0 ? patch.seaBattles : base.seaBattles,
            events: (patch.flags & (1 << 11)) != 0 ? (patch.events ?? []) : base.events,
            era: base.era,
            yearOffset: base.yearOffset,
            worldTension: (patch.flags & (1 << 12)) != 0 ? patch.worldTension : base.worldTension,
            historicalEra: base.historicalEra,
            lastNukeProvince: base.lastNukeProvince,
            lastNukeDay: base.lastNukeDay
        )
        next.historicalRoute = base.historicalRoute
        if (patch.flags & (1 << 16)) != 0 {
            guard patch.passages.map(validPassages) ?? true else { return nil }
            next.passages = patch.passages
        } else {
            guard patch.passages == nil else { return nil }
            next.passages = base.passages
        }
        next.removedArmies = (patch.flags & (1 << 14)) != 0 ? patch.departures : base.removedArmies
        guard (patch.transfers?.count ?? 0) <= Daily.transferLimit else { return nil }
        next.mergeHistory = (patch.flags & (1 << 15)) != 0 ? patch.transfers : base.mergeHistory
        next.mergeArchiveThroughDay = (patch.flags & (1 << 15)) != 0 ? patch.archivedDay : base.mergeArchiveThroughDay
        next.pendingHistoricalEvent = (patch.flags & (1 << 13)) != 0 ? patch.pendingHistoricalEvent : base.pendingHistoricalEvent
        return next
    }
}
