import Foundation

/// v21.0.0（M2-03）多剧本自动化平衡与行政拓扑审计引擎（ScenarioBalanceAuditor）：
/// 在真实 `NativeCreation` + `NativeEngine`（含 `HistoricalAtlas` 与全套 App 规则）下，
/// 离线确定性跑完指定天数并量化体检：
/// 1. 行政锚点覆盖率（都城 + 战略要城保留比例）、重名/脏名零容忍核验；
/// 2. 战局活跃度与稳定性（建世耗时、ms/day、参战/存续国数、州郡易手数、在打战争数、已触发历史事件数）；
/// 3. 战后版图洁净度（期末单州内陆孤岛飞地数、最大帝国领土占比与异常崩盘告警）。
public enum ScenarioBalanceAuditor {

    public struct ScenarioBalanceReport: Codable, Equatable, Sendable {
        public let scenarioId: String
        public let scenarioTitle: String
        public let route: String
        public let seed: String
        public let daysSimulated: Int
        public let buildMs: Double
        public let simTotalMs: Double
        public let msPerDay: Double
        public let provinceCount: Int
        public let hardAnchorTotal: Int
        public let hardAnchorPreserved: Int
        public let hardAnchorCoverage: Double
        public let duplicateNameCount: Int
        public let dirtyNameCount: Int
        public let initialNations: Int
        public let survivingNations: Int
        public let openWarsAtEnd: Int
        public let provincesChanged: Int
        public let eventsFiredCount: Int
        public let initialEnclaveCount: Int
        public let endEnclaveCount: Int
        public let largestEmpireShare: Double
        public let splinterRebelCount: Int
        public let butterflyEventsCount: Int
        public let warnings: [String]

        public var summaryLine: String {
            let covPct = Int((hardAnchorCoverage * 100.0).rounded())
            let sharePct = Int((largestEmpireShare * 100.0).rounded())
            let warnText = warnings.isEmpty ? "none" : warnings.joined(separator: ";")
            return String(
                format: "SCENARIO_AUDIT id=%@ provs=%d anchors=%d/%d(%d%%) dup=%d dirty=%d nations=%d->%d wars=%d changed=%d events=%d splinters=%d butterfly=%d enclaves=%d->%d topShare=%d%% build=%.0fms ms/day=%.2f warnings=%@",
                scenarioId, provinceCount, hardAnchorPreserved, hardAnchorTotal, covPct,
                duplicateNameCount, dirtyNameCount, initialNations, survivingNations,
                openWarsAtEnd, provincesChanged, eventsFiredCount,
                splinterRebelCount, butterflyEventsCount,
                initialEnclaveCount, endEnclaveCount, sharePct,
                buildMs, msPerDay, warnText
            )
        }
    }

    /// 统计当前 `run` 中的单州内陆孤岛飞地数量（非单州小国、四周 ≥2 邻州且 0 同国邻州）。
    public static func countLandlockedEnclaves(_ r: JS) -> Int {
        let provinces = r.world.provinces.asArray
        var ownerCounts = [String: Int]()
        var ownerById = [String: String](minimumCapacity: provinces.count)
        for p in provinces {
            let pid = p.id.asString
            let ctrl = p.controller.asString
            ownerById[pid] = ctrl
            ownerCounts[ctrl, default: 0] += 1
        }
        let portIds = Set((Naval.sea?.ports ?? []).map(\.provinceId))
        var count = 0
        for p in provinces {
            let pid = p.id.asString
            let own = p.controller.asString
            guard (ownerCounts[own] ?? 0) > 1, !portIds.contains(pid) else { continue }
            let nbs = p.neighbors.asArray
            if nbs.count < 2 { continue }
            var sameNb = 0
            for nb in nbs {
                if ownerById[nb.asString] == own { sameNb += 1; break }
            }
            if sameNb == 0 { count += 1 }
        }
        return count
    }

    /// 从真实建世后的 `run` 直接体检历史行政拓扑与命名质量。
    public static func auditTopologyFromRun(
        scenario: HistoricalScenario,
        run r: JS,
        width: Double,
        height: Double
    ) -> AuthoredProvinceTopology.TopologyAuditReport {
        let provinces = r.world.provinces.asArray
        let anchors = AuthoredProvinceTopology.projectedAnchors(for: scenario, width: width, height: height, targetProvinceCount: provinces.count)
        let hardAnchors = anchors.filter { $0.tier.rawValue >= AuthoredProvinceTopology.Tier.strategicHub.rawValue }

        var names = [String]()
        names.reserveCapacity(provinces.count)
        var ownerById = [String: String](minimumCapacity: provinces.count)
        var ownerCounts = [String: Int]()
        for p in provinces {
            names.append(p.name.asString)
            let ctrl = p.controller.asString
            ownerById[p.id.asString] = ctrl
            ownerCounts[ctrl, default: 0] += 1
        }
        let nameSet = Set(names)
        var preserved = 0
        for a in hardAnchors where nameSet.contains(a.name) {
            preserved += 1
        }
        var seen = Set<String>()
        var dups = [String]()
        var dirty = [String]()
        for nm in names {
            let hasTrailingDigit = nm.last?.isNumber == true
            if nm.isEmpty || nm.contains("地区") || nm.contains("色区") || (nm.contains("郡") && hasTrailingDigit) {
                dirty.append(nm)
            }
            if !nm.isEmpty && !seen.insert(nm).inserted {
                dups.append(nm)
            }
        }
        let portIds = Set((Naval.sea?.ports ?? []).map(\.provinceId))
        var isolated = 0
        var enclaves = 0
        for p in provinces {
            let nbs = p.neighbors.asArray
            if nbs.isEmpty { isolated += 1; continue }
            let pid = p.id.asString
            let own = p.controller.asString
            // 仅统计多州国家的内陆无港飞地，不误伤单州小国与东普鲁士/旅大/台湾等沿海飞地
            guard (ownerCounts[own] ?? 0) > 1, !portIds.contains(pid) else { continue }
            let sameNb = nbs.filter { ownerById[$0.asString] == own }.count
            if sameNb == 0 && nbs.count >= 2 { enclaves += 1 }
        }
        let cov = hardAnchors.isEmpty ? 1.0 : Double(preserved) / Double(hardAnchors.count)
        return AuthoredProvinceTopology.TopologyAuditReport(
            scenarioId: scenario.id,
            provinceCount: provinces.count,
            hardAnchorTotal: hardAnchors.count,
            hardAnchorPreserved: preserved,
            hardAnchorCoverage: cov,
            duplicateNames: dups,
            dirtyNames: dirty,
            isolatedLandProvinces: isolated,
            enclaveCount: enclaves
        )
    }

    /// 对单个官方历史剧本执行完整「建世 + 拓扑体检 + N 天确定性沙盘推演 + 战局平衡审计」。
    public static func audit(
        scenario: HistoricalScenario,
        days: Int = 90,
        seed: String = "audit-v21",
        route: String = "historical",
        inputs: CreationMap.Inputs
    ) throws -> ScenarioBalanceReport {
        let clampedDays = max(1, min(1825, days))
        var opt = NativeCreation.Options(
            seed: seed,
            template: "continents",
            count: scenario.nations.count,
            cityCount: scenario.provinceCount,
            relations: "historical",
            naming: "historical-names",
            cultures: []
        )
        opt.historicalScenario = scenario
        opt.historicalRoute = route

        let tBuild0 = Date()
        let built = try NativeCreation.generate(
            opt,
            inputs: inputs,
            worldId: "audit-\(scenario.id)",
            runId: "run-audit-\(scenario.id)"
        )
        let engine = try NativeEngine(created: built)
        engine.enableAppRules()
        let buildMs = Date().timeIntervalSince(tBuild0) * 1000.0

        let topo = auditTopologyFromRun(
            scenario: scenario,
            run: engine.run,
            width: inputs.document.width,
            height: inputs.document.height
        )
        let initEnclaves = countLandlockedEnclaves(engine.run)
        let initialState = engine.gameState(includeLabels: false, slim: false)
        let prevOwners = initialState.owners
        let initialNations = Set(prevOwners.filter { $0 >= 0 }).count
        let initialNationIds = Set(engine.run.world.nations.asArray.map { $0.fieldString("id") })

        var provincesChanged = 0
        let tSim0 = Date()
        for _ in 0..<clampedDays {
            engine.advance(days: 1)
            // 在引擎步进中自动消解挂起待确认弹窗（史实分支），保证离线回归无阻塞
            if let pending = HistoricalEvents.pendingModal(engine.run) {
                let histIdx = pending.choices.firstIndex(where: \.isHistorical) ?? 0
                _ = HistoricalEvents.resolveChoice(engine.run, eventId: pending.id, choiceIndex: histIdx)
            }
        }
        let simTotalMs = Date().timeIntervalSince(tSim0) * 1000.0
        let endState = engine.gameState(includeLabels: false, slim: false)
        if endState.owners.count == prevOwners.count {
            for i in 0..<endState.owners.count where endState.owners[i] != prevOwners[i] {
                provincesChanged += 1
            }
        }

        var countByOwner = [Int: Int]()
        for o in endState.owners where o >= 0 {
            countByOwner[o, default: 0] += 1
        }
        let survivingNations = countByOwner.count
        let maxOwned = countByOwner.values.max() ?? 0
        let largestShare = endState.owners.isEmpty ? 0.0 : Double(maxOwned) / Double(endState.owners.count)
        let endEnclaves = countLandlockedEnclaves(engine.run)
        let firedCount = !engine.run.regimes.firedEvents.isNull ? engine.run.regimes.firedEvents.objectKeys.count : 0
        let butterflyCount = (!engine.run.regimes.isNull && !engine.run.regimes.butterflyEvents.isNull) ? engine.run.regimes.butterflyEvents.objectKeys.count : 0
        let eventSpecIds = (!engine.run.regimes.isNull && !engine.run.regimes.historicalSpecIds.isNull) ? Set(engine.run.regimes.historicalSpecIds.objectKeys) : Set<String>()
        let splinterRebels = engine.run.world.nations.asArray.reduce(0) { acc, n in
            let nid = n.fieldString("id")
            if initialNationIds.contains(nid) || eventSpecIds.contains(nid) { return acc }
            return acc + 1
        }

        var warnings = [String]()
        if splinterRebels > 0 && route == "historical" && HistoricalEra.current(engine.run).isModernEra {
            warnings.append("splinter_rebels=\(splinterRebels)")
        }
        if !topo.duplicateNames.isEmpty {
            warnings.append("dup_names=\(topo.duplicateNames.count)")
        }
        if !topo.dirtyNames.isEmpty {
            warnings.append("dirty_names=\(topo.dirtyNames.count)")
        }
        if topo.hardAnchorTotal > 0 && topo.hardAnchorCoverage < 0.70 {
            warnings.append(String(format: "low_anchor_cov=%.0f%%", topo.hardAnchorCoverage * 100.0))
        }
        if initialNations >= 4 && survivingNations <= 1 {
            warnings.append("total_wipeout")
        }
        if initialNations >= 5 && largestShare > 0.90 {
            warnings.append(String(format: "runaway_empire=%.0f%%", largestShare * 100.0))
        }

        return ScenarioBalanceReport(
            scenarioId: scenario.id,
            scenarioTitle: scenario.title,
            route: route,
            seed: seed,
            daysSimulated: clampedDays,
            buildMs: buildMs,
            simTotalMs: simTotalMs,
            msPerDay: simTotalMs / Double(clampedDays),
            provinceCount: topo.provinceCount,
            hardAnchorTotal: topo.hardAnchorTotal,
            hardAnchorPreserved: topo.hardAnchorPreserved,
            hardAnchorCoverage: topo.hardAnchorCoverage,
            duplicateNameCount: topo.duplicateNames.count,
            dirtyNameCount: topo.dirtyNames.count,
            initialNations: initialNations,
            survivingNations: survivingNations,
            openWarsAtEnd: endState.wars.count,
            provincesChanged: provincesChanged,
            eventsFiredCount: firedCount,
            initialEnclaveCount: initEnclaves,
            endEnclaveCount: endEnclaves,
            largestEmpireShare: largestShare,
            splinterRebelCount: splinterRebels,
            butterflyEventsCount: butterflyCount,
            warnings: warnings
        )
    }
}
