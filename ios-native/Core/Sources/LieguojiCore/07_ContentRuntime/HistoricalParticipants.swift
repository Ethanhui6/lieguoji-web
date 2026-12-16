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
            "v3885_cb_berlin_reassurance": [john],
            "v181_free_france_resistance_1941": [Role("france", "夏尔·戴高乐", leader: false)],
            "v39_vc_03_humen_opium": [Role("qing", "林则徐", leader: false)],
            "v39_vc_14_russia_serf_emancipation": [Role("russia", "亚历山大二世")],
            "cb1962_quarantine_blockade": [john],
            "cb1962_black_saturday_deal": [john, nikita],
            "cb1962_public_response": [john, nikita],
            "v39_cb_degaulle_force_de_frappe": [Role("france_1962", "夏尔·戴高乐"), Role("wger_1962", "康拉德·阿登纳")],
            "salamanca_1812": [Role("britain", "阿瑟·韦尔斯利", leader: false)],
            "v642_np_madrid_1812": [Role("britain", "阿瑟·韦尔斯利", leader: false)],
            "vitoria_spain_1813": [Role("britain", "阿瑟·韦尔斯利", leader: false)],
            "sweden_coalition_1813": [Role("sweden", "卡尔·约翰", leader: false)],
            "prussia_liberation_1813": [Role("prussia", "腓特烈·威廉三世")],
            "austria_coalition_1813": [Role("austria", "克莱门斯·梅特涅", leader: false)],
            "niemen_crossing_1812": [emperor],
            "borodino_1812": [emperor],
            "maloyaroslavets_1812": [emperor],
            "dresden_1813": [emperor],
            "v39_ch_01_dengtan": [han, general, Role("han_liu", "萧何", leader: false)],
            "v39_ch_02_chencang": [han, general, Role("yong_qin", "章邯")],
            "v39_ch_03_tianrong_qi": [Role("qi_tian", "田荣")],
            "v642_ch_qi_campaign": [chu, Role("qi_tian", "田荣")],
            "v642_ch_luoyang": [han, chu],
            "v39_ch_05_pengcheng": [chu, han],
            "v39_ch_10_suihe_yingbu": [han, chu, Role("jiujiang", "英布")],
            "v39_ch_17_hengshan_wurui": [han, Role("hengshan", "吴芮")],
            "v39_ch_08_jingxing": [general],
            "v39_ch_14_honggou_treaty": [han, chu],
            "v39_ch_15_gaixia_ambush": [han, chu],
            "v39_ch_18_han_empire_founding": [han]
        ]
    }()

    static func reason(_ r: JS, for event: HistoricalEvents.EventSpec) -> String? {
        guard (r.regimes["historyRevision"].safeOptionalInt ?? 0) >= 624,
              let scenario = r.regimes.historicalScenarioId.optionalString,
              event.scenarioIds.contains(scenario) else { return nil }
        if let reason = HistoricalDiplomacy.turnBlocked(r, event: event.id) { return reason }
        for role in roles[event.id] ?? [] {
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
