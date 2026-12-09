import Foundation

/// The playable advance of a world (culture47-session advance): within each day the military window
/// runs frame by frame with the family calendar, the political tick and the army orders after each
/// frame; at the day boundary the daily settlement; after every window the political step
/// (advancePolitics47: alliances, vassals, peace, then on a new day the monthly diplomacy schedule,
/// vassal manager, rebellion and families, then the war ledgers, reigns and state traits).
public enum Session {
    /// The declaration engine of the running world (diplomacy statics), set by the engine.
    public static var engine: DeclarationEngine?

    /// advanceFamilyCalendar47.
    static func calendar(_ r: JS, _ tick: Int) {
        let l = r.life
        l.gameTime = JS(Native.fr(Double(tick) / 120 * l.secondsPerDay.asNumber)); l.lastTick = JS(tick)
        if tick % 120 != 0 { return }
        let s = l.startDate, d = DiplomacyCalendar.fromDayNumber(DiplomacyCalendar.dayNumber((s.year.asInt, s.month.asInt, s.day.asInt)) + tick / 120)
        let o = JS.object(); o.year = JS(d.year); o.month = JS(d.month); o.day = JS(d.day); l.currentDate = o
    }
    /// finishPoliticalTick47.
    public static func finishPoliticalTick(_ r: JS) { PeaceBridge.advance(r, monthStart: false); Government.reconcileContinuity(r) }
    /// The real47 afterTick of the military window: calendar, then on a frame boundary the political
    /// tick (not at the day boundary), the army batch and the autonomous naval orders.
    static func afterTick(_ r: JS, _ dailyPending: Bool, _ boundary: Bool) {
        calendar(r, r.clock.tick.asInt)
        if !boundary { return }
        if !dailyPending { Profile.measure("t.finishPolitics") { finishPoliticalTick(r) } }
        Profile.measure("t.orders") { ArmyOrders.issueBatch(r) }
        Profile.measure("t.naval") { Naval.issueAutonomous(r) }
    }
    /// advancePolitics47.
    public static func politics(_ r: JS, dayChanged: Bool) {
        Government.reconcileContinuity(r); Vassals.reconcileAlliances(r); Vassals.reconcileVassals(r)
        PeaceBridge.advance(r, monthStart: dayChanged); Government.reconcileContinuity(r)
        if dayChanged {
            Profile.measure("p.schedule") { DiplomacyBridge.schedule(r) { id in
                if let engine { Profile.measure("ps.diplo") { DiplomacyBridge.evaluateAlliance(r, id, engine: engine); DiplomacyBridge.evaluateDeclaration(r, id, engine: engine) } }
                Profile.measure("ps.rebel") { Rebellion.stateMonth(r, id) }
                if !r.nobility.isNull { Profile.measure("ps.nob") { Nobility.stateMonth(r, id) } }
                if !r.offices47.isNull { Profile.measure("ps.off") { Offices.month(r, id) } }
            } }
            Profile.measure("p.vassals") { Vassals.advanceManager(r) }; Profile.measure("p.rebellion") { Rebellion.advance(r) }
            if !r.nobility.isNull && NativeWorldStore.shared(for: r).shouldRunNobilityToday(r) {
                Profile.measure("p.nobility") { Nobility.advance(r) }
            }
            Wars.reconcileLosses(r)
        }
        Profile.measure("p.records") { DiplomacyBridge.reconcile(r); Government.recordReigns(r); Government.recordStateTraits(r) }
    }
    /// Advance `ticks` world ticks: military windows up to each day boundary, the daily settlement
    /// there, and the political step after every window.
    public static func advance(_ r: JS, ticks: Int) {
        var remaining = ticks
        RunWindow.afterTick = afterTick; Founding.reconcilePorts = Naval.reconcileLandOwners; War26.install(); RebelWar.install(); NobleRevolt.install()
        // issueAutonomousArmyOrders47 with the army batch: only the day is recorded.
        Daily.dailyOrders = { r in if !r.armyBatch.isNull { r.armyAutonomy.lastDay = r.world.day.clone() } }
        while remaining > 0 {
            let take = min(remaining, 120 - r.clock.tick.asInt % 120)
            let out = Profile.measure("window") { RunWindow.advance(r, ticks: take) }
            if out.dailyPending { Profile.measure("daily") { Daily.settle(r) } }
            Profile.measure(out.dailyPending ? "politics.day" : "politics") { politics(r, dayChanged: out.dailyPending) }
            remaining -= take
        }
    }
}

extension Session {
    /// Remove every engine hook (isolated module tests run without them).
    public static func uninstall() {
        RunWindow.afterTick = nil; RunWindow.afterOccupation = nil; Daily.dailyOrders = nil
        DiplomacyBridge.reconcileWarPlans = nil; PeaceBridge.reconcileForces = nil
        Rebellion.onRebel = nil; Rebellion.spawnArmy = nil; Nobility.monthlyChecks = nil
        ContactMotion.amphibiousSpeedMultiplier = nil
        ContactMotion.supplyMobilityMultiplier = nil
        WorldSoA.clearSharedCache()
        NativeWorldStore.clearSharedCache()
        AuthoritativeWorldKernel.clearSharedCache()
        MaritimeTerritory.clearCache()
        TradeRoutes.clearCache()
        Rebellion.clearCache()
        Daily.clearFrameCaches()
        RunWindow.occupyStamp = nil
        Armies.spaceCache.removeAll(keepingCapacity: false)
        ArmyOrders.clearWarPlanCache()
        ArmyAutonomy.troopMemo = nil
        Regimes.gritCache = nil
        SovereignAI.endMonth()
        NationalSpirits.clearCache()
        Offices.clearCache()
        AIProfile.clearCache()
        PortSlotSystem.clearCache()
    }

    /// 释放上一局残留在全局静态表中的强引用世界对象与几何缓存（切世界/取消建图/120K 冷建图前调用，杜绝双份世界峰值叠加）。
    public static func releaseWorldGlobals() {
        uninstall()
        Armies.bridge = nil
        Armies.homeCells.removeAll(keepingCapacity: false)
        Armies.spaceWorld = nil
        ArmyOrders.cache = nil
        CombatReader.borders.removeAll(keepingCapacity: false)
        War26.ports.removeAll(keepingCapacity: false)
        Naval.sea = nil
        Naval.clearCaches()
        Session.engine = nil
        Wars.clearCoreCache()
        WorldSoA.clearTopologyCache()
        ForceMotion.clearSpeedContextCache()
        MapLayers.clearStaticCaches()
    }
}
