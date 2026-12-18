import Foundation

extension NativeEngine {
    /// 推进时的精简帧不为全军计算行程。抽屉只读选中部队的现有路线，不寻路、不生成全图快照。
    public func selectedMarchNote(for army: GameState.Army, day: Int) -> String? {
        let r = run
        guard UnitKinds.enabled, r.regimes.enabled.isTruthy, day == r.world.day.asInt,
              !army.id.isEmpty, army.troops > 0, army.travel == "moving",
              army.status != "fighting", army.status != "destroyed",
              army.embarked != true, army.province >= 0,
              let dest = army.destination, dest >= 0, let bridge = Armies.bridge else { return nil }
        let id = army.id
        let record = r.armyPositions.records[id]
        guard record.fieldString("status") == "moving" else { return nil }
        let g = bridge.graph, tr = bridge.travel(record)
        guard let last = tr.nodes.last, g.provinces.indices.contains(last),
              Int(g.provinces[last]) == dest else { return nil }
        let location = g.location(tr)
        let scale = r.scale.asNumber
        guard g.provinces.indices.contains(location.cell), Int(g.provinces[location.cell]) == army.province,
              scale.isFinite, scale > 1e-6,
              Float(location.point.x / scale) == army.x, Float(location.point.y / scale) == army.y else { return nil }

        // 主界面可能仍停在改令前的帧。身份、位置、去向、接管人或撤退状态改变时丢弃旧请求。
        let soa = WorldSoA.shared(for: r)
        guard soa.provIds.indices.contains(army.province), soa.provIds.indices.contains(dest),
              let live = r.world.armies.asArray.first(where: { $0.fieldString("id") == id }),
              live.fieldNumber("troops") > 0, live.fieldString("status") == army.status,
              soa.nationIndex[live.fieldString("nationId")] == army.nation,
              (r.units.optFieldString(id) ?? "Infantry") == army.unit,
              r.voyages.manualArmies.asArray.contains(where: { $0.asString == id }) == army.manual else { return nil }
        let speed = ForceMotion.effectiveAppUnitSpeed(
            r, armyId: id, nationId: live.fieldString("nationId"), unitKey: army.unit,
            provinceId: soa.provIds[army.province], provinceIndex: army.province,
            soa: soa, speedCtx: ForceMotion.NationSpeedContext.cached(r, soa: soa)
        )
        let key = RouteNoteKey(travel: tr, baseSpeed: r.forceSpeed.armies[id].optFieldNumber("base") ?? 0,
                               unitSpeed: speed, secondsPerTick: r.forceClock.secondsPerTick.optionalNumber ?? 0.05,
                               retreating: army.status == "retreating")
        let estimate = MarchEstimate.read(key, graph: g, previous: routeNoteCache[id])
        if routeNoteCache.count >= 2048 && routeNoteCache[id] == nil {
            routeNoteCache.removeAll(keepingCapacity: true)
        }
        routeNoteCache[id] = estimate
        return estimate?.note
    }
}
