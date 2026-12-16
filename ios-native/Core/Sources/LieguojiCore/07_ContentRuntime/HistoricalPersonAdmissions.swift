import Foundation

extension HistoricalRoster {
    /// 仅按名册中唯一的同姓家族归档，不把官职视为家主身份。
    /// 旧存档没有候选编号时，只在当前国家内查找，不从生效中的 Mod 重新取名册。
    static func notableFamily(_ r: JS, nationId: String, stateId: Int, surname: String, candidate: Int?) -> Int {
        guard stateId > 0, !surname.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return 0 }
        func matches(_ id: Int) -> Bool {
            guard id > 0 else { return false }
            let key = String(id)
            let family = r.kin.families[key]
            return family.id.safeOptionalInt == id && family.stateId.safeOptionalInt == stateId &&
                family.surname.optionalString == surname && r.nobility.families[key].nationId.optionalString == nationId
        }
        if let candidate { return matches(candidate) ? candidate : 0 }
        var found = 0
        for family in r.kin.families.objectValues {
            guard let id = family.id.safeOptionalInt, matches(id) else { continue }
            if found != 0 { return 0 }
            found = id
        }
        return found
    }

    /// 保留开局快照。读旧局或切换 Mod 时不再从当前生效的包补写人物。
    static func queueNotable(_ r: JS, _ spec: JS, nationId: String, stateId: Int) {
        guard let first = spec.earliestYear.safeOptionalInt ?? spec.birthYear.safeOptionalInt else { return }
        if r.regimes.pendingHistoricalPeople.isNull { r.regimes.pendingHistoricalPeople = .array() }
        spec.nationId = JS(nationId)
        spec.stateId = JS(stateId)
        r.regimes.pendingHistoricalPeople.push(spec)
        r.regimes.nextHistoricalPersonYear = JS(min(first, r.regimes.nextHistoricalPersonYear.safeOptionalInt ?? first))
    }

    /// 按年进入本国人才名册，保留玩家任命。无地、灭亡、移籍或已故者均不重建。
    @discardableResult
    public static func admitDueNotables(_ r: JS) -> Int {
        guard let first = r.regimes.nextHistoricalPersonYear.safeOptionalInt,
              HistoricalEra.displayYear(r) >= first, r.regimes.pendingHistoricalPeople.isArray else { return 0 }
        let year = HistoricalEra.displayYear(r)
        var remaining = [JS]()
        var nextYear: Int?
        var added = 0
        for entry in r.regimes.pendingHistoricalPeople.asArray {
            if let end = entry.deathYear.safeOptionalInt, year > end { continue }
            if !eligible(r, entry) {
                remaining.append(entry)
                let due = max(entry.birthYear.safeOptionalInt ?? year, entry.earliestYear.safeOptionalInt ?? year)
                nextYear = min(nextYear ?? due, due)
                continue
            }
            guard let nid = entry.nationId.optionalString, !nid.isEmpty,
                  let sid = entry.stateId.safeOptionalInt, sid > 0, r.people.nations[nid].id.safeOptionalInt == sid,
                  let name = entry.name.optionalString, !name.isEmpty,
                  r.world.nations.asArray.contains(where: { $0.id.optionalString == nid }),
                  r.world.provinces.asArray.contains(where: { $0.controller.optionalString == nid }),
                  !r.kin.persons.objectValues.contains(where: { $0.identity.name.optionalString == name }),
                  !r.people.persons.objectValues.contains(where: { $0.name.optionalString == name }) else { continue }
            let civ = r.civilization.nations[nid]
            let surname = entry.surname.optionalString ?? ""
            let familyId = notableFamily(r, nationId: nid, stateId: sid, surname: surname,
                                         candidate: entry.rosterFamilyId.safeOptionalInt)
            let p = materializePerson(
                r, specJS: entry, nationId: nid, stateId: sid, familyId: familyId,
                culture: civ.cultureId.optionalString ?? "chinese", religion: civ.religionId.optionalString ?? "confucian",
                polity: civ.polity.optionalString ?? "Kingdom"
            )
            if r.chronicle.entries.isArray {
                let ref = JS.object()
                ref.name = JS(name)
                ref.id = p.id.clone()
                People.recordHistory(r, kind: "appointment", text: "\(name)加入\(Vassals.name(r, nid))",
                                     reason: "依本局形势进入人才名册，暂未委任官职。",
                                     nations: [nid], province: nil, people: [ref])
            }
            added += 1
        }
        r.regimes.pendingHistoricalPeople = .array(remaining)
        r.regimes.nextHistoricalPersonYear = nextYear.map { JS($0) } ?? .null
        if added > 0 {
            for book in [r.people, r.kin, r.life] where !book.isNull {
                book.revision = JS((book.revision.optionalNumber ?? 0) + 1)
            }
        }
        return added
    }
}
