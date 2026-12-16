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
        let wen = Role("jin_632", "姬重耳")
        let cheng = Role("chu_632", "熊恽")
        let ziyu = Role("chu_632", "成得臣", leader: false)
        let xian = Role("jin_632", "先轸", leader: false)
        let mu = Role("qin_632", "嬴任好")
        let zheng = Role("zheng_632", "姬捷")
        let zhuang = Role("chu_632", "熊侣")
        let hua = Role("song_632", "华元", leader: false)
        let john = Role("usa_1962", "约翰·肯尼迪")
        let nikita = Role("ussr_1962", "尼基塔·赫鲁晓夫")
        let emperor = Role("france", "拿破仑·波拿巴")
        let han = Role("han_liu", "刘邦")
        let chu = Role("xichu", "项羽")
        let general = Role("han_liu", "韩信", leader: false)
        return [
            "cq632_retreat_three_she": [wen, cheng, ziyu, xian, Role("jin_632", "狐偃", leader: false)],
            "v652_cq_chengpu": [wen, cheng, ziyu, Role("song_632", "子王臣"),
                Role("qi_632", "国归父", leader: false), Role("qi_632", "崔夭", leader: false), Role("qin_632", "小子憖", leader: false)],
            "v652_cq_song_relief": [wen, cheng, ziyu],
            "cq632_jiantu_alliance": [wen, zheng, Role("zheng_632", "子人九", leader: false)],
            "v652_cq_xinzheng": [wen, mu, zheng],
            "v3885_cq_zhuzhiwu_zheng": [wen, mu, zheng, Role("zheng_632", "烛之武", leader: false)],
            "v3885_cq_qingyuan_five_armies": [wen, Role("jin_632", "赵衰", leader: false)],
            "v652_cq_qin_expedition": [mu, Role("qin_632", "蹇叔", leader: false), Role("qin_632", "孟明视", leader: false)],
            "cq632_qin_xiao_ambush": [Role("jin_632", "姬欢"), mu, xian, Role("zheng_632", "弦高", leader: false)],
            "v3885_cq_qin_western_hegemony": [mu, Role("qin_632", "由余", leader: false)],
            "cq632_chu_zhuang_reforms": [zhuang],
            "v652_cq_chu_zheng": [zhuang],
            "v652_cq_zheng_peace": [zhuang, Role("chu_632", "潘尪", leader: false)],
            "v3885_cq_battle_of_bi": [zhuang, Role("jin_632", "荀林父", leader: false), Role("jin_632", "先縠", leader: false)],
            "v652_cq_song_broker": [hua, Role("jin_632", "栾书", leader: false), Role("chu_632", "子重", leader: false)],
            "v3885_cq_song_mibing_conference": [hua, Role("jin_632", "士燮", leader: false),
                Role("chu_632", "公子罢", leader: false), Role("chu_632", "许偃", leader: false)],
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

    private static let earlyRoles: [String: [Role]] = {
        let king = Role("wei", "魏圉"), prince = Role("wei", "魏无忌", leader: false)
        let guardCommander = Role("wei", "晋鄙", leader: false)
        let emperor = Role("han_133", "刘彻"), weiQing = Role("han_133", "卫青", leader: false)
        let huo = Role("han_133", "霍去病", leader: false)
        return [
            "changping_260bce": [Role("zhao", "赵丹"), Role("qin", "王龁", leader: false), Role("zhao", "廉颇", leader: false), Role("zhao", "赵括", leader: false)],
            "changping_starve_260bce": [Role("qin", "白起", leader: false), Role("zhao", "赵括", leader: false)],
            "handan_rescue_257bce": [king, prince, guardCommander, Role("zhao", "赵胜", leader: false)],
            "xinlingjun_qiefu_257bce": [king, prince, guardCommander, Role("wei", "朱亥", leader: false), Role("wei", "侯嬴", leader: false)],
            "handan_siege_relief_257bce": [prince, Role("chu", "黄歇", leader: false), Role("zhao", "赵胜", leader: false)],
            "v39_zg_xunling_coalition": [king, prince],
            "five_states_hezhong_247bce": [king, prince],
            "hezhong_hanguguan_247bce": [prince, Role("qin", "蒙骜", leader: false)],
            "v652_hw_mayi": [emperor, Role("xiongnu_133", "军臣"), Role("han_133", "韩安国", leader: false), Role("han_133", "王恢", leader: false)],
            "hw133_wei_qing_henan": [emperor, weiQing, Role("han_133", "李息", leader: false)],
            "hw133_huo_qubing_hexi": [emperor, huo],
            "v3885_hw_mobei_campaign": [emperor, weiQing, huo],
            "hw133_zhang_qian_silkroad": [emperor, Role("han_133", "张骞", leader: false)],
            "hw133_nanyue_campaign": [emperor, Role("han_133", "杨仆", leader: false), Role("han_133", "路博德", leader: false), Role("nanyue_133", "吕嘉", leader: false)],
            "v3885_hw_salt_iron_monopoly": [emperor, Role("han_133", "桑弘羊", leader: false)],
            "hw133_luntai_edict": [emperor, Role("han_133", "桑弘羊", leader: false)],
            "v3885_hw_wiman_joseon": [emperor, Role("han_133", "杨仆", leader: false)]
        ]
    }()

    private static let modernRoles: [String: [Role]] = {
        let qing = "qing_1894", japan = "japan_1894"
        let mission = [Role(qing, "李鸿章", leader: false), Role(qing, "李经方", leader: false),
                       Role(japan, "伊藤博文", leader: false), Role(japan, "陆奥宗光", leader: false)]
        let emperor = Role(qing, "爱新觉罗·载湉")
        return [
            "jw650_pyongyang_1894": [Role(qing, "左宝贵", leader: false)],
            "jw1894_yellow_sea_battle": [Role(qing, "丁汝昌", leader: false), Role(qing, "邓世昌", leader: false),
                                         Role(japan, "伊东祐亨", leader: false)],
            "jw650_shimonoseki_talks": mission,
            "v3885_jw_shimonoseki_taiwan": mission,
            "v3885_jw_li_lobanov_treaty": [Role(qing, "李鸿章", leader: false)],
            "jw1894_wuxu_modernization": [emperor],
            "jw650_wuxu_coup": [emperor],
            "odawara_hojo_1564": [Role("hojo", "北条氏政"), Role("uesugi", "长尾景虎")],
            "kyoto_joraku_1568": [Role("oda", "织田信长")]
        ]
    }()

    /// Keep the participation log and event eligibility on the same versioned cast.
    private static func cast(_ r: JS, scenario: String, eventID: String) -> [Role] {
        let revision = r.regimes["historyRevision"].safeOptionalInt ?? 0
        let ancient = scenario == "zhanguo_260bce" || scenario == "hanwu_133bce"
        let defaults = ancient && revision >= 643 ? earlyRoles[eventID] : roles[eventID]
        return (revision >= 650 ? (modernRoles[eventID] ?? defaults) : defaults) ?? []
    }

    /// Freeze the identity before any accession, death or change of allegiance.
    /// An allusion in the story text and a generated namesake are not evidence.
    static func record(_ r: JS, event: HistoricalEvents.EventSpec, choice: String,
                       manual: Bool, historical: Bool) {
        guard let scenario = r.regimes.historicalScenarioId.optionalString,
              event.scenarioIds.contains(scenario), !choice.isEmpty, !event.title.isEmpty,
              let day = r.world.day.safeOptionalInt, day >= 0 else { return }
        for role in cast(r, scenario: scenario, eventID: event.id) {
            guard let nid = HistoricalEvents.nationId(r, specId: role.state),
                  let sid = r.people.nations[nid].id.safeOptionalInt, sid > 0 else { continue }
            func matches(_ p: JS) -> Bool {
                p.stateId.safeOptionalInt == sid && p.isAlive.isTruthy &&
                    p.identity.name.optionalString == role.name &&
                    (p.identity.mode.optionalString == "historical-roster" || p.source.optionalString == "historical-roster")
            }
            let person: JS
            if role.isLeader {
                guard let current = HistoricalTransitions.leader(r, nid), matches(current) else { continue }
                person = current
            } else {
                let candidates = r.kin.persons.objectValues.lazy.filter(matches).prefix(2)
                guard candidates.count == 1, let only = candidates.first else { continue }
                person = only
            }
            guard let pid = person.id.safeOptionalInt, pid > 0, People.person(r, pid) === person else { continue }
            let previous = person["historyEpisodes"].asArray
            guard !previous.contains(where: { $0.id.optionalString == event.id }) else { continue }
            let line = JS.object()
            line.id = JS(event.id)
            line.title = JS(String(event.title.prefix(128)))
            line.day = JS(day)
            line["choice"] = JS(String(choice.prefix(256)))
            line["historical"] = JS(historical)
            line["manual"] = JS(manual)
            person["historyEpisodes"] = .array(Array(previous.suffix(7)) + [line])
        }
    }

    static func reason(_ r: JS, for event: HistoricalEvents.EventSpec) -> String? {
        if r.regimes.historicalScenarioId.optionalString == "wudai_936", event.scenarioIds.contains("wudai_936") {
            return HistoricalWudai.reason(r, event: event.id)
        }
        let revised = (r.regimes["historyRevision"].safeOptionalInt ?? 0) >= 650
        if !revised && (event.id.hasPrefix("v650_jp_") || event.id.hasPrefix("jw650_")) {
            return "保留旧档中的人物和战况，不补发新剧本事件。"
        }
        if revised, let reason = HistoricalSengoku650.reason(r, event.id) { return reason }
        if event.id == "v652_hw_mayi", (r.regimes["historyRevision"].safeOptionalInt ?? 0) < 643 {
            return "旧存档保留汉匈原有战况，不再补发马邑之谋。"
        }
        if event.id.hasPrefix("v652_cq_"), (r.regimes["historyRevision"].safeOptionalInt ?? 0) < 643 {
            return "旧存档保留原有战况，不追加春秋战事。"
        }
        guard (r.regimes["historyRevision"].safeOptionalInt ?? 0) >= 624,
              let scenario = r.regimes.historicalScenarioId.optionalString,
              event.scenarioIds.contains(scenario) else { return nil }
        if scenario == "chunqiu_632bce", (r.regimes["historyRevision"].safeOptionalInt ?? 0) < 643 { return nil }
        if event.id == "cq632_wu_yue_rivalry" {
            // 檇李已在城濮后 136 年。没有足够资料补齐吴越的全部世系，保留本局实际继承者。
            for state in ["wu_632", "yue_632"] {
                guard let nid = HistoricalEvents.nationId(r, specId: state),
                      let current = HistoricalTransitions.leader(r, nid),
                      let first = r.chronicle.leaders[nid].asArray.first,
                      let key = first.id.optionalString,
                      let original = r.sovereignty.reigns[key].safeOptionalInt,
                      current.id.safeOptionalInt != original else { return "吴、越尚未完成世代交替。" }
            }
        }
        if let reason = HistoricalDiplomacy.turnBlocked(r, event: event.id) { return reason }
        for role in cast(r, scenario: scenario, eventID: event.id) {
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
