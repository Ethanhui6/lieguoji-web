import Foundation

/// A named episode needs its actual participants. Changing a leader does not
/// cancel the whole country's subsequent diplomatic or economic history.
enum HistoricalParticipants {
    private struct Role {
        let state: String
        let name: String
        let isLeader: Bool
        init(_ state: String, _ name: String, leader: Bool = true) {
            self.state = state
            self.name = name
            self.isLeader = leader
        }
    }

    private static let roles: [String: [Role]] = {
        let john = Role("usa_1962", "约翰·肯尼迪")
        let nikita = Role("ussr_1962", "尼基塔·赫鲁晓夫")
        let emperor = Role("france", "拿破仑·波拿巴")
        let han = Role("han_liu", "刘邦")
        let chu = Role("xichu", "项羽")
        let general = Role("han_liu", "韩信", leader: false)
        return [
            "xian_incident_1936": [Role("roc", "蒋中正"), Role("northeast", "张学良")],
            "china_protracted_war_1938": [Role("cpc", "毛泽东")],
            "zaoyi_zhang_zizhong_1940": [Role("roc", "张自忠", leader: false)],
            "v39_cb_u2_photos_excomm": [john],
            "cb1962_quarantine_blockade": [john],
            "cb1962_black_saturday_deal": [john, nikita],
            "cb1962_public_response": [john, nikita],
            "v39_cb_degaulle_force_de_frappe": [Role("france_1962", "夏尔·戴高乐"), Role("wger_1962", "康拉德·阿登纳")],
            "niemen_crossing_1812": [emperor],
            "borodino_1812": [emperor],
            "maloyaroslavets_1812": [emperor],
            "dresden_1813": [emperor],
            "v39_ch_01_dengtan": [han, general, Role("han_liu", "萧何", leader: false)],
            "v39_ch_05_pengcheng": [chu, han],
            "v39_ch_08_jingxing": [general],
            "v39_ch_14_honggou_treaty": [han, chu],
            "v39_ch_15_gaixia_ambush": [han, chu],
            "v39_ch_18_han_empire_founding": [han]
        ]
    }()

    static func reason(_ r: JS, for event: HistoricalEvents.EventSpec) -> String? {
        guard (r.regimes["historyRevision"].safeOptionalInt ?? 0) >= 624,
              let checks = roles[event.id],
              let scenario = r.regimes.historicalScenarioId.optionalString,
              event.scenarioIds.contains(scenario) else { return nil }
        for role in checks {
            guard let nid = HistoricalEvents.nationId(r, specId: role.state),
                  let sid = r.people.nations[nid].id.safeOptionalInt, sid > 0 else {
                return role.name + "所属的势力已不在场。"
            }
            if role.isLeader {
                guard let p = HistoricalTransitions.leader(r, nid), p.stateId.safeOptionalInt == sid,
                      p.identity.name.optionalString == role.name else {
                    return role.name + "已不在任。"
                }
            } else if !r.kin.persons.objectValues.contains(where: { p in
                p.stateId.safeOptionalInt == sid && p.isAlive.isTruthy && p.identity.name.optionalString == role.name
            }) {
                return role.name + "已不在这一方的在世人物中。"
            }
        }
        return nil
    }
}
