import Foundation

/// Offline native simulation. Run one process per scenario with a testable core.
/// ArmyRetarget658Probe <Resources directory> <output directory> <scenario ID>
/// ArmyRetarget658Probe --summary <scenario-trace.jsonl>
/// The calendar anniversary is inclusive. The opening frame is a reference, not an army-day.
/// The stream contains each surviving army and its newly accepted order receipts, plus
/// the evidence needed to separate an ordinary change of mind from an emergency.
@testable import LieguojiCore

@main enum ArmyRetarget658Probe {
  static func failure(_ text: String) -> Error {
    NSError(domain: "orders658", code: 1, userInfo: [NSLocalizedDescriptionKey: text])
  }
  static func main() throws {
    let args = CommandLine.arguments
    if args.count == 3 && args[1] == "--summary" {
      try summarize(args[2])
      return
    }
    guard args.count == 4 else {
      throw failure("ArmyRetarget658Probe Resources output-directory scenario-id")
    }
    let base = URL(fileURLWithPath: args[1], isDirectory: true)
    let out = URL(fileURLWithPath: args[2], isDirectory: true)
    let atlas = base.appendingPathComponent("HistoricalAtlas")
    let id = args[3]
    ContentPackRuntime.registerDirectory(base.appendingPathComponent("ContentPacks"))
    HistoricalBasemaps.registerDefaultAtlasDirectory(atlas)
    HistoricalBasemaps.loadAtlasDirectory(atlas)
    _ = AdminContourAtlas.register(url: atlas.appendingPathComponent("admin_atlas_v1.lga1"))
    func read(_ p: String) throws -> Data { try Data(contentsOf: base.appendingPathComponent(p)) }
    try NativeEngine.loadCatalogs(
      traits: read("Catalog/traits.json"), nobleCultures: read("Catalog/noble-cultures.json"),
      cultures: read("World/cultures.json"))
    try OpeningGovernment.loadResources(read("Catalog/biome-resources.json"))
    let x = try MeshCatalog.loadInputs(
      tier: .standard20K, hotPackRoot: nil, bundleWorldURL: base.appendingPathComponent("World"))
    guard let sc = HistoricalScenarios.scenario(id: id),
      let field = RegionalPlayfield.prepare(sc, document: x.inputs.document, atlas: atlas)
    else { throw failure("bad scenario \(id)") }
    var opt = NativeCreation.Options(
      seed: "real-\(id)", template: "continents", count: sc.nations.count,
      cityCount: sc.provinceCount, relations: "historical")
    opt.historicalScenario = sc
    opt.historicalRoute = "historical"
    opt.eventControl = "historical"
    opt.realisticGeography = true
    opt.organicBorders = true
    opt.provinceGranularity = .ultraFine
    let game = try field.withMap {
      try NativeCreation.generate(
        opt, inputs: x.inputs, worldId: id, runId: "regional",
        topologyProvider: EmptyScenarioTopologyProvider(), deferStaticsEncoding: true)
    }
    let engine: NativeEngine
    if let ready = game.prebuiltEngine {
      try ready.reinstallGlobals()
      engine = ready
    } else {
      engine = try NativeEngine(created: game)
    }
    engine.enableAppRules()
    guard let map = engine.directMap, map.meta.regionalMapRegion == sc.region,
      map.cellCount == 19928
    else { throw failure("bad map") }
    let service = EngineService()
    _ = service.adopt(engine)
    let start = service.currentDay

    let initial = engine.gameState(includeLabels: false, slim: true)
    let anniversary = (initial.date.year + 1, initial.date.month, initial.date.day)
    try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
    let run = engine.run
    let provinces = Dictionary(
      uniqueKeysWithValues: run.world.provinces.asArray.enumerated().map { ($1.id.asString, $0) })
    let path = out.appendingPathComponent(id + "-trace.jsonl")
    guard !FileManager.default.fileExists(atPath: path.path) else {
      throw failure("Choose a new output directory for each run.")
    }
    try Data().write(to: path)
    let output = try FileHandle(forWritingTo: path)
    defer { try? output.close() }
    let meta: [[String: Any]] = map.meta.provinces.enumerated().map { i, p in
      ["i": i, "id": p.id, "n": p.name, "x": p.x, "y": p.y]
    }
    let names = map.meta.nations.map { $0.name }
    let table: [String: Any] = [
      "provinces": meta, "nations": names, "id": id, "cells": map.cellCount, "seed": "real-\(id)",
    ]
    try output.write(contentsOf: JSONSerialization.data(withJSONObject: table) + Data([10]))
    var oldReceipts = [String: [JS]]()
    var clip = 0
    var recordCount = 0
    var armyDays = 0
    var elapsed = 0
    for d in 0...367 {
      let frame: GameState
      if d == 0 {
        frame = initial
      } else if let advanced = service.stepState(days: 1) {
        frame = advanced
      } else {
        throw failure("Missing frame on day \(d)")
      }
      guard frame.day == start + d else { throw failure("Unexpected pause on day \(d)") }
      elapsed = d
      if d > 0 { armyDays += frame.armies.count }
      var armies = [[String: Any]]()
      var orders = [[String: Any]]()
      let recs = run.armyAutonomy.armies
      let raw = run.armyPositions.records
      let locks = run.regimes.cmdLock
      let combatants = Set((frame.contacts ?? []).flatMap { $0 })
      for (i, a) in frame.armies.enumerated() {
        let r = recs[a.id]
        let t = raw[a.id]
        let lock = locks[a.id]
        let history = r.orderReceipts.asArray
        let prior = oldReceipts[a.id] ?? []
        // Receipts are retained reference objects in a rotating array of six.
        // A refusal or a scheduled review does not append a receipt.
        let recent = history.filter { this in !prior.contains(where: { $0 === this }) }
        if recent.count == 6 { clip += 1 }
        recordCount += recent.count
        for e in recent {
          let q = provinces[e.targetId.optionalString ?? ""] ?? -1
          var entry: [String: Any] = [
            "id": a.id, "d": e.day.asInt - start, "t": e.tick.asInt, "src": e.source.asString,
            "kind": e.action.asString, "q": q,
          ]
          entry["from"] = e.from.optionalString ?? ""
          entry["to"] = e.to.optionalString ?? ""
          entry["why"] = e.reason.optionalString ?? ""
          orders.append(entry)
        }
        oldReceipts[a.id] = history
        var row: [String: Any] = [
          "id": a.id, "n": a.nation, "p": a.province, "x": a.x, "y": a.y, "status": a.status,
          "tr": a.travel, "dest": a.destination ?? -1, "manual": a.manual, "strength": a.troops,
          "sup": a.supplies, "mor": a.morale,
        ]
        row["hash"] = a.pathHash ?? 0
        row["speed"] = a.pathSpeed ?? 0
        row["duty"] = a.duty ?? ""
        row["battle"] = combatants.contains(i)
        row["sea"] = a.embarked == true || (a.landingDays ?? 0) > 0
        row["group"] = a.reorganizing == true
        row["tail"] = Array((a.pathPoints ?? []).suffix(2))
        row["leg"] = t.leg.asInt
        row["total"] = t.nodes.length
        row["off"] = t.offset.asNumber
        row["tgt"] = provinces[r.targetId.optionalString ?? ""] ?? -1
        row["issued"] = r.issuedTick.safeOptionalInt ?? -1
        row["next"] = r.nextTick.safeOptionalInt ?? -1
        row["decision"] = r.decision.optionalString ?? ""
        row["reason"] = r.reason.optionalString ?? ""
        row["lock"] = lock.t.safeOptionalInt ?? -1
        row["until"] = lock.u.safeOptionalInt ?? -1
        row["rank"] = lock.a.safeOptionalInt ?? -1
        row["score"] = lock.s.optionalNumber ?? 0
        row["watched"] = a.watched == true
        row["cut"] = a.seaSupplyCut == true
        row["enc"] = a.encircled == true
        row["encDays"] = run.regimes.encircledDays[a.id].safeOptionalInt ?? 0
        row["routeNote"] = a.routeNote ?? ""
        row["dispatchNote"] = a.dispatchNote ?? ""
        row["rejected"] = r.lastRejection.tick.safeOptionalInt ?? -1
        let co = run.regimes.campaignOrders[a.id]
        row["co"] = provinces[co.targetId.optionalString ?? ""] ?? -1
        row["coDay"] = co.day.safeOptionalInt ?? -1
        row["coUntil"] = co.untilDay.safeOptionalInt ?? -1
        row["coSea"] = co.amphibious.isTruthy
        row["coRole"] = co.role.optionalString ?? ""
        row["coFails"] = co.fails.safeOptionalInt ?? -1
        row["campaign"] = r.campaignId.safeOptionalInt ?? -1
        row["lastRejectQ"] = provinces[r.lastRejection.targetId.optionalString ?? ""] ?? -1
        row["loopUntil"] = r.loopUntil.safeOptionalInt ?? -1
        row["stateLockUntilTick"] = r.stateLockUntilTick.safeOptionalInt ?? -1
        row["idleBlocked"] = r.homeBlockedAt.safeOptionalInt ?? -1
        if !recent.isEmpty, let e = recent.last, let q = provinces[e.targetId.optionalString ?? ""],
          let b = Armies.bridge, b.graph.targets.indices.contains(q)
        {
          let tr = b.travel(t)
          let tar = b.graph.targets[q]
          row["originDistance"] = hypot(tar.x - tr.origin.x, tar.y - tr.origin.y)
          row["originTouch"] = EncounterGeometry.touching(tar, tr.origin)
          row["currentTouch"] = EncounterGeometry.touching(tar, b.graph.location(tr).point)
        }
        armies.append(row)
      }
      let sieges = frame.sieges.map { [$0.province, $0.attacker ?? -1, $0.nation] }
      let row: [String: Any] = [
        "d": d, "date": [frame.date.year, frame.date.month, frame.date.day],
        "tick": run.clock.tick.asInt, "orders": orders, "army": armies, "own": frame.owners,
        "s": sieges, "en": frame.nations.map { $0.enemies },
      ]
      try output.write(contentsOf: JSONSerialization.data(withJSONObject: row) + Data([10]))
      if (frame.date.year, frame.date.month, frame.date.day) >= anniversary {
        print(
          id, "days", elapsed, "army-days", armyDays, "orders", recordCount,
          "possible clipped histories", clip)
        guard clip == 0 else { throw failure("Receipt history may be incomplete") }
        return
      }
    }
    throw failure("Missing calendar anniversary")
  }

  // Reduce exactly the same captured receipts after each run. No order or delay is injected.
  private struct Order: Decodable {
    let id, src, kind, from, to, why: String
    let t, d, q: Int
  }
  private struct Force: Decodable {
    let id, status, tr, decision: String
    let n, p, dest, tgt, co, coFails, coUntil, leg, total, sup, rank, lock: Int
    let hash: UInt32
    let x, y, off: Double
    let battle, manual, group, sea: Bool
    let originTouch, currentTouch: Bool?
  }
  private struct Snapshot: Decodable {
    let d: Int
    let date, own: [Int]
    let s: [[Int]]
    let army: [Force]
    let orders: [Order]
  }
  private static func summarize(_ input: String) throws {
    let bytes = try Data(contentsOf: URL(fileURLWithPath: input), options: .mappedIfSafe)
    let decoder = JSONDecoder()
    var totals = [String: Int]()
    func count(_ key: String, _ n: Int = 1) { totals[key, default: 0] += n }
    var previous = [String: Force]()
    var previousOwners = [Int]()
    var trail = [String: [Order]]()
    var opening = [Int]()
    var closing = [Int]()
    var expected = 0
    for line in bytes.split(separator: 10).dropFirst() {
      let frame = try decoder.decode(Snapshot.self, from: Data(line))
      guard frame.d == expected else { throw failure("Missing day \(expected)") }
      expected += 1
      let byID = Dictionary(uniqueKeysWithValues: frame.army.map { ($0.id, $0) })
      defer {
        previous = byID
        previousOwners = frame.own
      }
      if frame.d == 0 {
        opening = frame.date
        continue
      }
      closing = frame.date
      count("days")
      count("armyDays", frame.army.count)
      let issued = Dictionary(grouping: frame.orders, by: \.id)
      for a in frame.army {
        if a.sup <= 0 {
          count("noSuppliesDays")
          count("noSupplies." + a.status)
        }
        if let prior = previous[a.id], prior.tr == "moving", a.co >= 0, a.co == prior.co,
          prior.dest == a.co, prior.tgt != prior.dest, a.coUntil >= frame.d - 1,
          a.coFails > max(0, prior.coFails)
        {
          count("reviewFailureCandidates")
        }
        if a.manual { count("manualDays") }
        if a.tr == "blocked" { count("blockedDays") }
        guard a.tr == "moving" else { continue }
        count("movingDays")
        if a.dest >= 0 && a.dest != a.tgt {
          count("differentTargetsDays")
          if a.co == a.dest { count("campaignDifferentDays") }
        }
        guard let b = previous[a.id], b.tr == "moving", a.dest == b.dest, b.hash == a.hash,
          issued[a.id] == nil, hypot(a.x - b.x, a.y - b.y) <= 0.01, a.leg == b.leg,
          abs(a.off - b.off) <= 0.0001
        else { continue }
        count("stillMovingDays")
        if [a, b].allSatisfy({
          $0.status == "idle" && !$0.manual && !$0.group && !$0.sea && !$0.battle
        }) {
          count("unexplainedStillDays")
        }
      }
      for (id, orders) in issued {
        guard let a = byID[id] else { throw failure("Missing army \(id)") }
        let before = previous[id]
        count("orders", orders.count)
        guard orders.count < 6 else { throw failure("Receipt history may be incomplete") }
        if orders.count > 1 {
          count("multipleOrdersDays")
          // Autonomous review runs before the world day increments. Daily coordination
          // can then take over at the same tick, with a different receipt day.
          for (first, second) in zip(orders, orders.dropFirst()) where first.t == second.t {
            count("sameTickPairs")
            if first.d != second.d { count("sameTickAcrossDay") }
            if first.q >= 0 && first.q == second.q { count("sameTickDuplicateTarget") }
            count("sameTick." + first.kind + "." + second.src + "." + second.kind)
          }
        }
        if orders.last?.kind == "move" && a.tr == "arrived" {
          count("arrivedAtOrderFrame")
          if a.originTouch == true && a.currentTouch == true && a.total == 1 {
            count("alreadyThere")
          }
        }
        for o in orders {
          let ownerChange = [before?.dest ?? -1, o.q].contains { q in
            previousOwners.indices.contains(q) && frame.own.indices.contains(q)
              && previousOwners[q] != frame.own[q]
          }
          // Use the same observable facts in both builds. A revised explanation alone
          // must not turn a previously unlabelled order into a new rescue.
          let friendly = frame.own.indices.contains(o.q) && frame.own[o.q] == a.n
          let emergency = o.src == "coordination" && a.lock == o.q && a.rank == 4
          let rescue =
            o.kind == "move"
            && ((friendly && (emergency || a.decision == "supporting"))
              || o.why.contains("驰援") || o.why.contains("赶往受援"))
          let returning = o.kind == "move" && friendly && a.decision == "guarding"
          let threat =
            o.why.contains("当前省有敌军") || o.why.contains("夺回失地")
            || frame.s.contains { $0.count == 3 && $0[2] == a.n && ($0[0] == a.p || $0[0] == o.q) }
          let empty = a.sup <= 0 || before?.sup == 0 || o.why.contains("兵疲粮尽")
          if rescue {
            count("rescueOrders")
            if a.tr == "moving" && a.originTouch == false && o.q == a.dest {
              count("movingRescueOrders")
            }
          }
          if returning { count("guardOrders") }
          if emergency { count("emergencyOrders") }
          if o.src == "player" { count("playerOrders") }
          if o.kind == "retreat" {
            count("retreatOrders")
            if empty { count("supplyRetreatOrders") }
          }
          if !o.from.isEmpty && !o.to.isEmpty && o.from != o.to {
            count("retargets")
            let why: String
            if o.src == "player" || a.manual {
              why = "manual"
            } else if o.kind == "merge" {
              why = "merge"
            } else if ownerChange {
              why = "owner"
            } else if empty {
              why = "supplies"
            } else if o.kind == "retreat" {
              why = "retreat"
            } else if rescue || emergency {
              why = "rescue"
            } else if threat {
              why = "threat"
            } else if returning {
              why = "guard"
            } else {
              why = "other"
            }
            count("retarget." + why)
          }
          var recent = trail[id] ?? []
          if recent.count == 2 {
            let first = recent[0]
            let second = recent[1]
            if [first, second, o].allSatisfy({ $0.kind == "move" && $0.q >= 0 && !$0.to.isEmpty }),
              first.q == o.q, second.q != o.q, second.from == first.to, o.from == second.to
            {
              count("aba")
              if o.t - first.t <= 120 * 14 { count("aba14") }
            }
            recent.removeFirst()
          }
          recent.append(o)
          trail[id] = recent
        }
      }
    }
    guard closing.count == 3, opening.count == 3, closing[0] == opening[0] + 1,
      closing[1...] == opening[1...]
    else { throw failure("Incomplete calendar year") }
    let result = try JSONSerialization.data(
      withJSONObject: totals, options: [.prettyPrinted, .sortedKeys])
    print(String(decoding: result, as: UTF8.self))
  }
}
